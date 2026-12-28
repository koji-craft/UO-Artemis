----------------------------------------------------------------
-- Artemis Module: Custom Runebook & Runic Atlas UI (High-Res Open-Book Edition)
-- File: Modules/RunebookManager.lua
--
-- Maps a high-contrast, full-row clickable layout onto bespoke 760x500 (1:1 scale)
-- 32-bit BGRA top-down open-book bindings (artemis_book_runebook / artemis_book_atlas)
-- for BOTH Runebook (GumpID 89) and Runic Atlas (GumpID 498 / Custom Server Gump):
--   1. Distinct visual identity: Saddle-brown brass leather for Runebook (map watermark)
--      vs. Royal midnight-indigo gold filigree leather for Runic Atlas (arcane watermark).
--   2. Uses <Window inherits="ArtemisCardTemplate"> + <Label> instead of C++ <Button>
--      so C++ button state transitions NEVER scramble or overwrite facet text colors!
--   3. Full-row clickable destination rows (01..08 on Left Page, 09..16 on Right Page).
--      Clicking anywhere on the destination name text, number, or gem selects the rune!
--      Double-clicking anywhere on a row immediately travels using the checked default method.
--   4. High-contrast selection & hover highlight (deep navy + gold border + luminous gold text).
--   5. Antique parchment Coordinate Plaque, 5 stacked Management rows, framed Travel Plaque
--      with 4 tactile travel buttons + persistent default-check toggles, 3D Position Lock Pin, and 3D Close button.
--   6. Automatic detection of Runic Atlas with page navigation ([◀ 前頁] 1/3 [次頁 ▶]).
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.RunebookManager = Artemis.RunebookManager or {}

local RB = Artemis.RunebookManager
local UI = Artemis.UI

RB.RUNEBOOK_WIN = "ArtemisRunebookWindow"
RB.ATLAS_WIN    = "ArtemisRunicAtlasWindow"

RB.BOOK_SCALE    = 1.0
RB.BOOK_W        = 760
RB.BOOK_H        = 500
RB.SCALE_CHOICES = { 0.70, 0.80, 0.90, 1.00, 1.10, 1.20 }
RB.SCALE_KEY     = "Artemis_Runebook_Scale"
RB._CachedScale  = nil

RB.GEO = {
	runebook = {
		tex              = "artemis_book_runebook",
		lx               = 92,
		lw               = 254,
		rx               = 414,
		rw               = 254,
		hdrY             = 42,
		div1Y            = 66,
		rowY0            = 72,
		rowStep          = 23,
		rowH             = 22,
		div2Y            = 260,
		lowY             = 268,
		coordW           = 104,
		bannerY          = 410,
		posLockKey       = "ArtemisRunebook_PosLocked",
		defaultTravelKey = "ArtemisRunebook_DefaultTravelIdx",
	},
	atlas = {
		tex              = "artemis_book_atlas",
		lx               = 72,
		lw               = 272,
		rx               = 402,
		rw               = 274,
		hdrY             = 49,
		div1Y            = 73,
		rowY0            = 78,
		rowStep          = 22,
		rowH             = 21,
		div2Y            = 258,
		lowY             = 265,
		coordW           = 114,
		bannerY          = 408,
		posLockKey       = "ArtemisAtlas_PosLocked",
		defaultTravelKey = "ArtemisAtlas_DefaultTravelIdx",
	},
}

RB.TRAVEL_ACTIONS = {
	{
		idx        = 1,
		key        = "RECALL_SPELL",
		label      = "Recall (詠唱)",
		shortLabel = "Recall詠唱",
		tooltip    = "魔法詠唱で選択中のルーンへリコールします。",
	},
	{
		idx        = 2,
		key        = "RECALL_CHARGE",
		label      = "Recall (チャージ)",
		shortLabel = "Recallチャージ",
		tooltip    = "チャージを消費して選択中のルーンへリコールします。",
	},
	{
		idx        = 3,
		key        = "GATE_TRAVEL",
		label      = "Gate Travel",
		shortLabel = "Gate Travel",
		tooltip    = "選択中のルーンへムーンゲートを開きます（Magery 66.0以上）。",
	},
	{
		idx        = 4,
		key        = "SACRED_JOURNEY",
		label      = "Sacred Journey",
		shortLabel = "Sacred Journey",
		tooltip    = "騎士道のSacred Journeyで選択中のルーンへ移動します（Chivalry 15.0以上）。",
	},
}

RB.TRAVEL_BY_KEY = {}
for _, act in ipairs(RB.TRAVEL_ACTIONS) do
	RB.TRAVEL_BY_KEY[act.key] = act
end

RB.RowMeta   = RB.RowMeta or {}
RB.CheckMeta = RB.CheckMeta or {}

----------------------------------------------------------------
-- Gem Coordinates in "Legacy_Buttons" Texture (17x17)
-- x = 426 (Normal), 455 (Lit / Selected / Hovered), 486 (Disabled)
----------------------------------------------------------------
RB.GemY = {
	default   = 113, -- Blue/Silver gem
	purple    = 141, -- Trammel
	yellow    = 169, -- Gold
	turquoise = 199, -- Felucca
	gray      = 227, -- Malas
	green     = 256, -- Tokuno
	brown     = 285, -- Ter Mur / Eodon
}

----------------------------------------------------------------
-- High-Contrast Parchment Facet Color Palette & Gem Mapping
----------------------------------------------------------------
RB.FacetPalette = {
	trammel = {
		key  = "trammel",
		name = "トランメル",
		text = { r = 90,  g = 0,   b = 160 },
		gemY = RB.GemY.purple,
	},
	felucca = {
		key  = "felucca",
		name = "フェルッカ",
		text = { r = 0,   g = 90,  b = 95 },
		gemY = RB.GemY.turquoise,
	},
	felucca_red = {
		key  = "felucca",
		name = "フェルッカ",
		text = { r = 145, g = 15,  b = 15 },
		gemY = RB.GemY.turquoise,
	},
	malas = {
		key  = "malas",
		name = "マラス",
		text = { r = 65,  g = 30,  b = 0 },
		gemY = RB.GemY.gray,
	},
	tokuno = {
		key  = "tokuno",
		name = "徳之諸島",
		text = { r = 0,   g = 100, b = 15 },
		gemY = RB.GemY.green,
	},
	termur = {
		key  = "termur",
		name = "テルマー",
		text = { r = 0,   g = 75,  b = 190 },
		gemY = RB.GemY.brown,
	},
	unknown = {
		key  = "unknown",
		name = "",
		text = { r = 35,  g = 18,  b = 5 },
		gemY = RB.GemY.default,
	},
}

local function GetFacetFromRunebookHue(hue)
	hue = tonumber(hue) or 0
	if hue == 10 then
		return RB.FacetPalette.trammel
	elseif hue == 81 then
		return RB.FacetPalette.felucca
	elseif hue == 1102 then
		return RB.FacetPalette.malas
	elseif hue == 1154 then
		return RB.FacetPalette.tokuno
	elseif hue == 1645 then
		return RB.FacetPalette.termur
	end
	return RB.FacetPalette.unknown
end

local function IsAtlasSelectedHighlightRGB(r, g, b)
	r = tonumber(r) or 0
	g = tonumber(g) or 0
	b = tonumber(b) or 0
	return (r >= 115 and g <= 56 and b <= 45 and r > (g * 2.2))
end

local function GetFacetFromAtlasRGB(r, g, b)
	r = tonumber(r) or 0
	g = tonumber(g) or 0
	b = tonumber(b) or 0

	if IsAtlasSelectedHighlightRGB(r, g, b) then
		return nil
	end

	-- 1. Felucca Teal / Turquoise (e.g. r=10, g=90, b=90 or r=32, g=128, b=128)
	if g >= 40 and b >= 40 and r < (g - 20) and math.abs(g - b) <= 45 then
		return RB.FacetPalette.felucca
	-- 2. Tokuno Forest Green (e.g. r=0, g=50, b=0 or r=16, g=112, b=16)
	elseif g >= 35 and g > (r + 20) and g > (b + 20) then
		return RB.FacetPalette.tokuno
	-- 3. Ter Mur Cobalt / Sky Blue (e.g. r=0, g=109, b=219 or r=32, g=128, b=223)
	elseif b >= 130 and g >= 55 and r < 60 and b > (g + 35) then
		return RB.FacetPalette.termur
	-- 4. Trammel Purple / Deep Blue (e.g. r=73, g=0, b=146 or r=32, g=32, b=223)
	elseif (b >= 95 and r >= 40 and g < 60) or (b >= 90 and b > (g + 30) and r <= 125) then
		return RB.FacetPalette.trammel
	-- 5. Malas Gray / Brown / Umber (e.g. r=107, g=107, b=107 or r=146, g=73, b=0)
	elseif (math.abs(r - g) <= 18 and math.abs(g - b) <= 18 and r >= 35 and r <= 180)
		or (r >= 55 and g >= 25 and b < 45)
	then
		return RB.FacetPalette.malas
	end
	return nil
end

----------------------------------------------------------------
-- State Containers for Runebook & Runic Atlas
----------------------------------------------------------------
RB.RunebookState = {
	isAtlas                 = false,
	winName                 = RB.RUNEBOOK_WIN,
	defaultX                = 200,
	defaultY                = 140,
	rawWindowName           = nil,
	rbData                  = nil,
	bookObjectId            = 0,
	chargesCur              = 0,
	chargesMax              = 0,
	chargesText             = "残り: 0 / 0",
	selectedSlot            = nil,
	pendingMoveSlot         = nil,
	defaultTravelKey        = nil,
	lastActionKey           = nil,
	waitingForTextEntry     = false,
	pendingReopen           = nil,
	queuedActionAfterReopen = nil,
	expectRefreshUntil      = 0,
	slots                   = {},
	actionButtons           = {},
}

RB.AtlasState = {
	isAtlas                 = true,
	winName                 = RB.ATLAS_WIN,
	defaultX                = 120,
	defaultY                = 140,
	rawWindowName           = nil,
	gumpID                  = 498,
	bookObjectId            = 0,
	chargesText             = "残り: 0 / 0",
	coordsText              = "",
	facetText               = "",
	pageSpread              = 1,
	selectedSlot            = nil,
	selectingSlot           = nil,
	serverSelectedSlot      = nil,
	defaultTravelKey        = nil,
	pendingActionKey        = nil,
	lastActionKey           = nil,
	waitingForSelectSync    = false,
	waitingForTextEntry     = false,
	pendingReopen           = nil,
	queuedActionAfterReopen = nil,
	queuedPageAfterReopen   = nil,
	expectRefreshUntil      = 0,
	lastSignature           = "",
	slots                   = {},
	actionButtons           = {},
}

----------------------------------------------------------------
-- Helper Functions & Book Item ObjectID Resolution
----------------------------------------------------------------
RB.KnownItemTypes        = RB.KnownItemTypes or {}
RB.LastHoveredRunebookId = RB.LastHoveredRunebookId or 0
RB.LastHoveredAtlasId    = RB.LastHoveredAtlasId or 0
RB.LastHoveredItemId     = RB.LastHoveredItemId or 0
RB.LastHoveredItemTime   = RB.LastHoveredItemTime or 0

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

local function IsPlayerSerial(objId)
	objId = SafeToNumber(objId, 0)
	if objId <= 0 then
		return false
	end
	local pid = (WindowData and WindowData.PlayerStatus and SafeToNumber(WindowData.PlayerStatus.PlayerId, 0)) or 0
	return (pid > 0 and objId == pid)
end

local function CacheKnownItemType(objId, oType)
	if not objId or objId <= 0 or not oType or oType <= 0 then return end
	if not RB.KnownItemTypes[objId] then
		if (RB._KnownItemTypesCount or 0) >= 512 then
			RB.KnownItemTypes = {}
			RB._KnownItemTypesCount = 0
		end
		RB._KnownItemTypesCount = (RB._KnownItemTypesCount or 0) + 1
	end
	RB.KnownItemTypes[objId] = oType
end

function RB.GetItemObjectType(objId)
	objId = SafeToNumber(objId, 0)
	if objId <= 0 or IsPlayerSerial(objId) then
		return 0
	end
	if RB.KnownItemTypes[objId] and RB.KnownItemTypes[objId] > 0 then
		return RB.KnownItemTypes[objId]
	end
	if WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objId] then
		local oType = SafeToNumber(WindowData.ObjectInfo[objId].objectType, 0)
		if oType > 0 then
			CacheKnownItemType(objId, oType)
			return oType
		end
	end
	-- BUG-576 (ML-08): Check O(1) ObjectInfo / EnsureObjectInfo BEFORE scanning all open containers
	local wasRegistered = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objId] ~= nil)
	if ContainerWindow and ContainerWindow.EnsureObjectInfo then
		local ok, info = pcall(ContainerWindow.EnsureObjectInfo, objId, false)
		local oType = (ok and info and SafeToNumber(info.objectType, 0)) or 0
		if not wasRegistered and UnregisterWindowData and WindowData and WindowData.ObjectInfo then
			if not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(objId) then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objId)
			end
		end
		if oType > 0 then
			CacheKnownItemType(objId, oType)
			return oType
		end
	elseif WindowData and WindowData.ObjectInfo and RegisterWindowData then
		if not wasRegistered then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objId)
		end
		local info = WindowData.ObjectInfo[objId]
		local oType = (info and SafeToNumber(info.objectType, 0)) or 0
		if not wasRegistered and UnregisterWindowData then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objId)
		end
		if oType > 0 then
			CacheKnownItemType(objId, oType)
			return oType
		end
	end
	if WindowData and WindowData.ContainerWindow then
		for _, cData in pairs(WindowData.ContainerWindow) do
			if type(cData) == "table" and type(cData.ContainedItems) == "table" then
				local numItems = SafeToNumber(cData.numItems, 0)
				for i = 1, numItems do
					local item = cData.ContainedItems[i]
					if item and SafeToNumber(item.objectId, 0) == objId then
						local oType = SafeToNumber(item.objectType, 0)
						if oType > 0 then
							CacheKnownItemType(objId, oType)
							return oType
						end
					end
				end
			end
		end
	end
	return 0
end

function RB.ClassifyBookItem(objId)
	objId = SafeToNumber(objId, 0)
	if objId <= 0 or IsPlayerSerial(objId) then
		return nil
	end
	local oType = RB.GetItemObjectType(objId)
	if oType == 39958 or oType == 39959 then
		return "atlas"
	elseif oType == 8901 then
		return "runebook"
	elseif oType > 0 then
		return "other"
	end

	local wasPropReg = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objId] ~= nil)
	if not wasPropReg and WindowData and WindowData.ItemProperties and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ItemProperties.Type, objId)
	end
	local function cleanupProp()
		if not wasPropReg and UnregisterWindowData and WindowData and WindowData.ItemProperties then
			local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(objId))
			if WindowData.ItemProperties.CurrentHover ~= objId and not isPinned then
				pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objId)
			end
		end
	end
	local props = ItemProperties and ItemProperties.GetObjectPropertiesArray and ItemProperties.GetObjectPropertiesArray(objId, "RB_ClassifyBook")
	if props and props.PropertiesList then
		for i = 1, #props.PropertiesList do
			local tid = props.PropertiesTids and SafeToNumber(props.PropertiesTids[i], 0) or 0
			if tid == 1156443 or tid == 1070966 or tid == 1153540 then
				CacheKnownItemType(objId, 39958)
				cleanupProp()
				return "atlas"
			elseif tid == 1041267 or tid == 1028901 then
				CacheKnownItemType(objId, 8901)
				cleanupProp()
				return "runebook"
			end
			local rawW = props.PropertiesList[i]
			if rawW and rawW ~= L"" then
				local s = string.lower(Artemis.S(rawW) or "")
				if string.find(s, "runic atlas", 1, true) or string.find(s, "ルニックアトラス", 1, true) then
					CacheKnownItemType(objId, 39958)
					cleanupProp()
					return "atlas"
				elseif string.find(s, "runebook", 1, true) or string.find(s, "ルーンブック", 1, true) then
					CacheKnownItemType(objId, 8901)
					cleanupProp()
					return "runebook"
				end
			end
		end
	end
	cleanupProp()
	return nil
end

function RB.IsBookItemId(objId, isAtlas)
	local kind = RB.ClassifyBookItem(objId)
	if isAtlas then
		return (kind == "atlas")
	else
		return (kind == "runebook")
	end
end

function RB.IsIncompatibleBookItemId(objId, isAtlas)
	local kind = RB.ClassifyBookItem(objId)
	if kind == nil then
		return false
	end
	if isAtlas then
		return (kind ~= "atlas")
	else
		return (kind ~= "runebook")
	end
end

function RB.OnItemHovered(itemId, titleW)
	itemId = SafeToNumber(itemId, 0)
	if itemId <= 0 or IsPlayerSerial(itemId) then
		return
	end
	RB.LastHoveredItemId   = itemId
	RB.LastHoveredItemTime = (Interface and Interface.TimeSinceLogin) or 0
	local kind = RB.ClassifyBookItem(itemId)
	if kind == "runebook" then
		RB.LastHoveredRunebookId = itemId
	elseif kind == "atlas" then
		RB.LastHoveredAtlasId = itemId
	end
end

function RB.OnBookItemUsed(itemId)
	itemId = SafeToNumber(itemId, 0)
	if itemId <= 0 or IsPlayerSerial(itemId) then
		return
	end
	local now = (Interface and Interface.TimeSinceLogin) or 0
	RB.LastUsedItemId   = itemId
	RB.LastUsedItemTime = now
	local kind = RB.ClassifyBookItem(itemId)
	if kind == "runebook" then
		RB.LastUsedRunebookId   = itemId
		RB.LastUsedRunebookTime = now
		RB.LastUsedAtlasTime    = -999
	elseif kind == "atlas" then
		RB.LastUsedAtlasId      = itemId
		RB.LastUsedAtlasTime    = now
		RB.LastUsedRunebookTime = -999
	else
		-- BUG-238: Preserve explicit typed book timestamp set by ExecuteRuneCast / caller for the same itemId within 1.5s
		local keepAtlas = (RB.LastUsedAtlasId == itemId and (now - (RB.LastUsedAtlasTime or -999)) <= 1.5)
		local keepRunebook = (RB.LastUsedRunebookId == itemId and (now - (RB.LastUsedRunebookTime or -999)) <= 1.5)
		if not keepAtlas and not keepRunebook then
			-- Clear stale typed book timestamps so locked-down ground books never inherit a previous backpack book's serial
			RB.LastUsedRunebookTime = -999
			RB.LastUsedAtlasTime    = -999
		end
	end
end

function RB.ResolveBookObjectId(state)
	if not state then
		return 0
	end
	local now = (Interface and Interface.TimeSinceLogin) or 0

	-- 1. Keep current bookObjectId if already verified for this exact book type
	local currentId = SafeToNumber(state.bookObjectId, 0)
	if currentId > 0 and RB.IsBookItemId(currentId, state.isAtlas) then
		return currentId
	end

	-- 2. Check verified book/atlas candidates (strictly matching Runebook vs Runic Atlas)
	local recentTypedUsed = state.isAtlas
		and (((now - (RB.LastUsedAtlasTime or -999)) <= 6.0) and SafeToNumber(RB.LastUsedAtlasId, 0) or 0)
		or (((now - (RB.LastUsedRunebookTime or -999)) <= 6.0) and SafeToNumber(RB.LastUsedRunebookId, 0) or 0)

	local candidates = {
		(not state.isAtlas and state.rbData and SafeToNumber(state.rbData.objectID, 0)) or 0,
		recentTypedUsed,
		state.isAtlas and SafeToNumber(RB.LastHoveredAtlasId, 0) or SafeToNumber(RB.LastHoveredRunebookId, 0),
		Interface and SafeToNumber(Interface.LastItem, 0) or 0,
		(WindowData and WindowData.ItemProperties and SafeToNumber(WindowData.ItemProperties.CurrentHover, 0)) or 0,
		SafeToNumber(RB.LastHoveredItemId, 0),
	}
	for _, cand in ipairs(candidates) do
		cand = SafeToNumber(cand, 0)
		if cand > 0 and RB.IsBookItemId(cand, state.isAtlas) then
			state.bookObjectId = cand
			return cand
		end
	end

	-- 3. Fallback ONLY for locked-down ground books or uncached sub-bag books whose ObjectInfo is not in any open container
	--    (never accept a known Runebook serial for an Atlas or vice versa, and never steal a random backpack book!)
	if recentTypedUsed > 0 and not IsPlayerSerial(recentTypedUsed) and not RB.IsIncompatibleBookItemId(recentTypedUsed, state.isAtlas) then
		state.bookObjectId = recentTypedUsed
		return recentTypedUsed
	end
	if currentId > 0 and not IsPlayerSerial(currentId) and not RB.IsIncompatibleBookItemId(currentId, state.isAtlas) then
		return currentId
	end
	if (now - (RB.LastUsedItemTime or -999)) <= 5.0 then
		local usedCand = SafeToNumber(RB.LastUsedItemId, 0)
		if usedCand > 0 and not IsPlayerSerial(usedCand) and not RB.IsIncompatibleBookItemId(usedCand, state.isAtlas) then
			state.bookObjectId = usedCand
			return usedCand
		end
	end

	return 0
end

local function FindFallbackBookForReopen(isAtlas)
	local bpId = (ContainerWindow and SafeToNumber(ContainerWindow.PlayerBackpack, 0)) or 0
	if bpId <= 0 and WindowData and WindowData.PlayerStatus and WindowData.Paperdoll then
		local pid = SafeToNumber(WindowData.PlayerStatus.PlayerId, 0)
		if pid > 0 and WindowData.Paperdoll[pid] then
			bpId = SafeToNumber(WindowData.Paperdoll[pid].backpackId, 0)
		end
	end

	local function ScanContainerForBook(cData)
		if type(cData) ~= "table" or type(cData.ContainedItems) ~= "table" then
			return 0
		end
		local numItems = SafeToNumber(cData.numItems, 0)
		for i = 1, numItems do
			local item = cData.ContainedItems[i]
			if item then
				local itemObjId = SafeToNumber(item.objectId, 0)
				local oType     = (itemObjId > 0 and RB.GetItemObjectType) and RB.GetItemObjectType(itemObjId) or SafeToNumber(item.objectType, 0)
				if itemObjId > 0 and oType > 0 then
					RB.KnownItemTypes[itemObjId] = oType
					if isAtlas and (oType == 39958 or oType == 39959) then
						return itemObjId
					elseif not isAtlas and oType == 8901 then
						return itemObjId
					end
				end
			end
		end
		return 0
	end

	if WindowData and WindowData.ContainerWindow then
		if bpId > 0 and WindowData.ContainerWindow[bpId] then
			local foundId = ScanContainerForBook(WindowData.ContainerWindow[bpId])
			if foundId > 0 then return foundId end
		end
		for cId, cData in pairs(WindowData.ContainerWindow) do
			if cId ~= bpId and type(cData) == "table" then
				local foundId = ScanContainerForBook(cData)
				if foundId > 0 then return foundId end
			end
		end
	end

	if UserActionGetId then
		for hId = 1, 12 do
			for sIdx = 1, 12 do
				local ok, actId = pcall(UserActionGetId, hId, sIdx, 0)
				actId = ok and SafeToNumber(actId, 0) or 0
				if actId > 0 and RB.IsBookItemId(actId, isAtlas) then
					return actId
				end
			end
		end
	end
	return 0
end

function RB.TryUseBookItem(state, forceImmediate)
	if not state or not UserActionUseItem then
		return false
	end
	local now = (Interface and Interface.TimeSinceLogin) or 0
	if not forceImmediate and (now - (state.lastUseAttemptTime or -10)) < 0.25 then
		return false
	end
	local bookObjId = RB.ResolveBookObjectId(state)
	if (not bookObjId or bookObjId <= 0) and state.pendingReopen then
		bookObjId = FindFallbackBookForReopen(state.isAtlas)
	end
	if bookObjId and bookObjId > 0 and not IsPlayerSerial(bookObjId) then
		state.lastUseAttemptTime = now
		if Interface then
			Interface.LastItem = bookObjId
		end
		pcall(UserActionUseItem, bookObjId, false)
		return true
	end
	return false
end

function RB.ScheduleBookReopen(state, delaySec)
	if not state then
		return
	end
	local now = (Interface and Interface.TimeSinceLogin) or 0
	local waitSec = tonumber(delaySec) or 0.20
	state.expectRefreshUntil = math.max(state.expectRefreshUntil or 0, now + 8.0)
	state.pendingReopen = {
		nextAttemptTime = now + waitSec,
		attempts        = 0,
		maxAttempts     = 6,
	}
end

function RB.OnTextEntryOpened(senderObjId, gumpObjId)
	local now = (Interface and Interface.TimeSinceLogin) or 0
	local validObjId = SafeToNumber(senderObjId, 0)
	if validObjId <= 0 then
		validObjId = SafeToNumber(gumpObjId, 0)
	end
	for _, state in ipairs({ RB.RunebookState, RB.AtlasState }) do
		if state and ((DoesWindowNameExist(state.winName) and WindowGetShowing(state.winName)) or state.waitingForTextEntry or (state.expectRefreshUntil or 0) > now) then
			state.waitingForTextEntry = true
			state.expectRefreshUntil  = math.max(state.expectRefreshUntil or 0, now + 30.0)
			if (not state.bookObjectId or state.bookObjectId <= 0) and validObjId > 0 and RB.IsBookItemId(validObjId, state.isAtlas) then
				state.bookObjectId = validObjId
			end
		end
	end
end

function RB.OnTextEntryClosed(senderObjId, gumpObjId, wasSubmitted)
	local now = (Interface and Interface.TimeSinceLogin) or 0
	local validObjId = SafeToNumber(senderObjId, 0)
	if validObjId <= 0 then
		validObjId = SafeToNumber(gumpObjId, 0)
	end
	for _, state in ipairs({ RB.RunebookState, RB.AtlasState }) do
		if state and ((DoesWindowNameExist(state.winName) and WindowGetShowing(state.winName)) or state.waitingForTextEntry) then
			state.waitingForTextEntry = false
			if (not state.bookObjectId or state.bookObjectId <= 0) and validObjId > 0 and RB.IsBookItemId(validObjId, state.isAtlas) then
				state.bookObjectId = validObjId
			end
			state.expectRefreshUntil = math.max(state.expectRefreshUntil or 0, now + 8.0)
			local delaySec = 0.15
			if wasSubmitted then
				delaySec = (state.lastActionKey == "RENAME_RUNE") and 0.35 or 0.22
				-- [BUG-555] Immediately invalidate & schedule delayed OPL re-probe for renamed Runebook / Runic Atlas
				if state.lastActionKey == "RENAME_BOOK" and ContainerWindow then
					local renamedBookId = RB.ResolveBookObjectId(state)
					if (not renamedBookId or renamedBookId <= 0) and validObjId > 0 and RB.IsBookItemId(validObjId, state.isAtlas) then
						renamedBookId = validObjId
					end
					if ContainerWindow.InvalidateBookTitleCache then
						pcall(ContainerWindow.InvalidateBookTitleCache, renamedBookId, true)
					end
					if ContainerWindow.ScheduleBookTitleReprobe then
						pcall(ContainerWindow.ScheduleBookTitleReprobe, renamedBookId, 0.75)
					end
				end
			end
			RB.ScheduleBookReopen(state, delaySec)
		end
	end
end
local function GetTempSkillValue(serverSkillId)
	if not WindowData or not WindowData.SkillDynamicData then
		return 0
	end
	if not WindowData.SkillDynamicData[serverSkillId] and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.SkillDynamicData.Type, serverSkillId)
	end
	local s = WindowData.SkillDynamicData[serverSkillId]
	return (s and tonumber(s.TempSkillValue)) or 0
end

local function CleanWString(wstr)
	if not wstr or type(wstr) ~= "wstring" then
		return L""
	end
	if GenericGump and GenericGump.DecodeUtf8WString then
		local decoded = GenericGump.DecodeUtf8WString(wstr)
		if decoded then
			wstr = decoded
		end
	end
	wstr = wstring.gsub(wstr, L"<[^>]+>", L"")
	wstr = wstring.gsub(wstr, L"^%s+", L"")
	wstr = wstring.gsub(wstr, L"%s+$", L"")
	return wstr
end

local function SetGemIcon(gemWin, gemY, stateType)
	if not gemWin or not DoesWindowNameExist(gemWin) then
		return
	end
	local texX = 426
	if stateType == "lit" then
		texX = 455
	elseif stateType == "disabled" then
		texX = 486
	end
	local texY = tonumber(gemY) or RB.GemY.default
	DynamicImageSetTextureDimensions(gemWin, 17, 17)
	WindowSetDimensions(gemWin, 17, 17)
	DynamicImageSetTexture(gemWin, "Legacy_Buttons", texX, texY)
	DynamicImageSetTextureScale(gemWin, 1.0)
end

-- [BUG-091] Move raw Runic Atlas off-screen (-5000, -5000) with alpha=0 BEFORE Show so Frame-0 never flashes in-viewport
function RB.StageRawAtlasOffscreen(rawWin)
	if not rawWin or rawWin == "" or not DoesWindowNameExist(rawWin) then
		return
	end
	WindowSetAlpha(rawWin, 0.0)
	WindowSetFontAlpha(rawWin, 0.0)
	WindowClearAnchors(rawWin)
	WindowAddAnchor(rawWin, "topleft", "Root", "topleft", -5000, -5000)
	if WindowForceProcessAnchors then
		pcall(WindowForceProcessAnchors, rawWin)
	end
	if not WindowGetShowing(rawWin) then
		WindowSetShowing(rawWin, true)
	end
end

local function HideRawGumpWindow(rawWin, gumpId)
	if not rawWin or rawWin == "" or not DoesWindowNameExist(rawWin) then
		return
	end
	WindowSetAlpha(rawWin, 0.0)
	WindowSetFontAlpha(rawWin, 0.0)
	if DoesWindowNameExist(rawWin .. "Book") then
		WindowSetShowing(rawWin .. "Book", false)
	end
	if DoesWindowNameExist(rawWin .. "Chrome") then
		WindowSetShowing(rawWin .. "Chrome", false)
	end
	WindowClearAnchors(rawWin)
	WindowAddAnchor(rawWin, "topleft", "Root", "topleft", -5000, -5000)
	if WindowForceProcessAnchors then
		pcall(WindowForceProcessAnchors, rawWin)
	end
	WindowSetShowing(rawWin, false)
	-- [BUG-091] Sync GumpsParsing.ToShow[gid] = 0 so GumpsParsing.ShowHide() never fights HideRawGumpWindow
	local gid = tonumber(gumpId) or (WindowGetId and tonumber(WindowGetId(rawWin))) or 0
	if gid > 0 and GumpsParsing and GumpsParsing.ToShow then
		GumpsParsing.ToShow[gid] = 0
	end
end

local function PressRawGumpButton(rawWin, btnWin)
	if not btnWin or btnWin == "" or not DoesWindowNameExist(btnWin) then
		return false
	end
	if not GenericGumpOnClicked then
		return false
	end
	-- Match GumpsParsing.PressButton: resolve Gump ID from top-level rawWin FIRST, then btnWin, then GetTopmostDialog
	local gumpId = 0
	if rawWin and rawWin ~= "" and DoesWindowNameExist(rawWin) and WindowGetId then
		gumpId = WindowGetId(rawWin) or 0
	end
	if (not gumpId or gumpId == 0) and WindowGetId then
		gumpId = WindowGetId(btnWin) or 0
	end
	if (not gumpId or gumpId == 0) and WindowUtils and WindowUtils.GetTopmostDialog and WindowGetId then
		local topWin = WindowUtils.GetTopmostDialog(btnWin)
		if topWin and topWin ~= "" and DoesWindowNameExist(topWin) then
			gumpId = WindowGetId(topWin) or 0
		end
	end
	if gumpId and gumpId ~= 0 then
		if GenericGump and GenericGump.NoteProgrammaticClick then
			GenericGump.NoteProgrammaticClick()
		elseif GenericGump then
			GenericGump._LastClickAt = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		end
		pcall(GenericGumpOnClicked, gumpId, btnWin)
		return true
	end
	return false
end

local function FormatCoordsTwoLineW(coordsW)
	if not coordsW or coordsW == L"" then
		return L"---"
	end
	local withNewline = wstring.gsub(coordsW, L",%s*", L",\n")
	return withNewline
end

----------------------------------------------------------------
-- Interactive Book Row / Button Widget (3-Layer Architecture)
-- Layer 1 (Back):   rowName .. "Box" (ArtemisCardTemplate, handleinput=false)
--                   Draws the gold-bordered dark navy highlight bar via alpha ONLY
--                   (never toggling WindowSetShowing, so Z-order never jumps above text!)
-- Layer 2 (Middle): rowName .. "Gem" + rowName .. "Txt" (ArtemisLabelLeftTemplate)
--                   Direct children of parentWin (NOT children of <Button>!),
--                   so C++ Button state machine NEVER overwrites facet text colors!
-- Layer 3 (Front):  rowName (ArtemisFlatButtonTemplate, layer="popup", handleinput="true")
--                   100% transparent hit-test button overlay that reliably captures
--                   left-click, double-click, right-click, and mouseover!
----------------------------------------------------------------
local TRANSPARENT_COLOR = { r = 0, g = 0, b = 0, a = 0.0 }

----------------------------------------------------------------
-- Pure-White Parchment Surface Builders (Zero mobileBar Gray Stripes!)
----------------------------------------------------------------
local function CreateParchmentCard(parent, name, opts)
	opts = opts or {}
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisParchmentCardTemplate", parent)
	end
	WindowSetDimensions(name, tonumber(opts.width) or 100, tonumber(opts.height) or 30)

	local bgCol     = opts.bg     or TRANSPARENT_COLOR
	local borderCol = opts.border or TRANSPARENT_COLOR
	UI.ApplyStyle(name .. "BG", bgCol)
	UI.ApplyStyle(name .. "Border", borderCol)

	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	UI.Cards[name] = {
		name            = name,
		parentWindow    = parent,
		bg              = bgCol,
		border          = borderCol,
		hasCustomBg     = true,
		hasCustomBorder = true,
		isParchment     = true,
		tooltip         = opts.tooltip,
		onClick         = opts.onClick,
		onDblClick      = opts.onDblClick,
		onRClick        = opts.onRClick,
		onHover         = opts.onHover,
		onHoverEnd      = opts.onHoverEnd,
	}
	local needsInput = (opts.handleInput == true)
		or (opts.onClick ~= nil)
		or (opts.onDblClick ~= nil)
		or (opts.onRClick ~= nil)
		or (opts.onHover ~= nil)
		or (opts.tooltip ~= nil and opts.tooltip ~= "")
	if WindowSetHandleInput then
		WindowSetHandleInput(name, needsInput)
	end
	return name
end

local function CreateParchmentDivider(parent, name, opts)
	opts = opts or {}
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisParchmentLineTemplate", parent)
	end
	WindowSetDimensions(name, tonumber(opts.width) or 200, tonumber(opts.height) or 1)
	UI.ApplyStyle(name, opts.color or { r = 150, g = 112, b = 65, a = 0.52 })
	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)
	return name
end

local function CreateParchmentIconButton(parent, name, opts)
	opts = opts or {}
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisParchmentIconButtonTemplate", parent)
	end
	local w      = tonumber(opts.width) or 21
	local h      = tonumber(opts.height) or 21
	local iconSz = tonumber(opts.iconSize) or 15
	local srcSz  = tonumber(opts.iconSourceSize) or 64
	WindowSetDimensions(name, w, h)

	if DoesWindowNameExist(name .. "Label") then
		LabelSetText(name .. "Label", L"")
		WindowSetShowing(name .. "Label", false)
	end

	local iconElem = name .. "Icon"
	if DoesWindowNameExist(iconElem) then
		WindowSetDimensions(iconElem, iconSz, iconSz)
		DynamicImageSetTextureDimensions(iconElem, srcSz, srcSz)
		DynamicImageSetTextureScale(iconElem, 1.0)
		if opts.icon and opts.icon ~= "" then
			DynamicImageSetTexture(iconElem, opts.icon, 0, 0)
			WindowSetShowing(iconElem, true)
		else
			WindowSetShowing(iconElem, false)
		end
		local ic = opts.iconColor or { r = 255, g = 255, b = 255, a = 1.0 }
		WindowSetTintColor(iconElem, ic.r or 255, ic.g or 255, ic.b or 255)
		WindowSetAlpha(iconElem, ic.a or 1.0)
	end

	local bg     = opts.bg     or { r = 98,  g = 68,  b = 38, a = 0.86 }
	local border = opts.border or { r = 182, g = 138, b = 68, a = 0.92 }
	UI.ApplyStyle(name .. "BG", bg)
	UI.ApplyStyle(name .. "Border", border)

	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	UI.Buttons[name] = {
		name            = name,
		icon            = opts.icon,
		iconSize        = iconSz,
		iconSourceSize  = srcSz,
		style           = opts.style or "default",
		bg              = bg,
		border          = border,
		hasCustomBg     = true,
		hasCustomBorder = true,
		isParchment     = true,
		hoverBg         = opts.hoverBg,
		hoverBorder     = opts.hoverBorder,
		tooltip         = opts.tooltip,
		onMouseDown     = opts.onMouseDown,
		onClick         = opts.onClick,
		onDblClick      = opts.onDblClick,
		onRClick        = opts.onRClick,
		onHover         = opts.onHover,
		onHoverEnd      = opts.onHoverEnd,
	}
	return name
end

RB.HoveredRow = RB.HoveredRow or {}

local function IsMouseInsideWidget(elemName, padPx)
	if not elemName or not DoesWindowNameExist(elemName) then
		return false
	end
	if not SystemData or not SystemData.MousePosition then
		return false
	end
	local mx = tonumber(SystemData.MousePosition.x)
	local my = tonumber(SystemData.MousePosition.y)
	if not mx or not my then
		return false
	end
	local sx, sy = WindowGetScreenPosition(elemName)
	local bw, bh = WindowGetDimensions(elemName)
	local sc = (WindowGetScale and tonumber(WindowGetScale(elemName))) or 1.0
	if not sx or not sy or not bw or not bh or bw <= 0 or bh <= 0 or sc <= 0 then
		return false
	end
	local pad = tonumber(padPx) or 0
	return (mx >= (sx - pad) and mx <= (sx + bw * sc + pad) and my >= (sy - pad) and my <= (sy + bh * sc + pad))
end

local function ApplyRowTextColorIfChanged(rMeta, lblWin, col, alpha)
	if not DoesWindowNameExist(lblWin) then return end
	local r = (col and col.r) or 38
	local g = (col and col.g) or 18
	local b = (col and col.b) or 2
	local a = tonumber(alpha) or 1.0
	local last = rMeta._lastTxtCol
	if not last or last.r ~= r or last.g ~= g or last.b ~= b then
		UI.ApplyTextColor(lblWin, { r = r, g = g, b = b })
		rMeta._lastTxtCol = { r = r, g = g, b = b }
	end
	if rMeta._lastTxtAlpha ~= a then
		WindowSetFontAlpha(lblWin, a)
		rMeta._lastTxtAlpha = a
	end
end

local function ApplyRowVisualState(rowName, isHovered)
	if not rowName or not DoesWindowNameExist(rowName) then
		return
	end
	local rMeta = RB.RowMeta[rowName]
	if not rMeta then
		return
	end

	local boxWin    = rowName .. "Box"
	local borderWin = boxWin .. "Border"
	local bgWin     = boxWin .. "BG"
	local lblWin    = rowName .. "Txt"
	local gemWin    = rowName .. "Gem"

	-- Always keep the hit-test button's own BG/Border/Label 100% invisible
	if DoesWindowNameExist(rowName .. "BG") then
		WindowSetAlpha(rowName .. "BG", 0.0)
		WindowSetShowing(rowName .. "BG", false)
	end
	if DoesWindowNameExist(rowName .. "Border") then
		WindowSetAlpha(rowName .. "Border", 0.0)
		WindowSetShowing(rowName .. "Border", false)
	end

	if not rMeta.enabled then
		if DoesWindowNameExist(borderWin) then
			if rMeta.disabledShowBox then
				UI.ApplyStyle(borderWin, rMeta.disabledBorder or { r = 158, g = 128, b = 88, a = 0.36 })
			else
				UI.ApplyStyle(borderWin, TRANSPARENT_COLOR)
			end
		end
		if DoesWindowNameExist(bgWin) then
			if rMeta.disabledShowBox then
				UI.ApplyStyle(bgWin, rMeta.disabledBg or { r = 226, g = 210, b = 182, a = 0.25 })
			else
				UI.ApplyStyle(bgWin, TRANSPARENT_COLOR)
			end
		end
		ApplyRowTextColorIfChanged(rMeta, lblWin, rMeta.disabledTextColor or { r = 128, g = 102, b = 72 }, rMeta.disabledAlpha or 0.78)
		if DoesWindowNameExist(gemWin) then
			SetGemIcon(gemWin, rMeta.gemY or RB.GemY.default, "disabled")
		end
		return
	end

	if rMeta.selected then
		local selBorder = (isHovered and rMeta.selHoverBorder) or rMeta.selBorder or { r = 168, g = 106, b = 28, a = 0.86 }
		local selBg     = rMeta.selBg     or { r = 228, g = 182, b = 88, a = 0.44 }
		local selTxt    = rMeta.selText   or rMeta.textColor or { r = 38, g = 18, b = 2 }
		if DoesWindowNameExist(borderWin) then
			UI.ApplyStyle(borderWin, selBorder)
		end
		if DoesWindowNameExist(bgWin) then
			UI.ApplyStyle(bgWin, selBg)
		end
		ApplyRowTextColorIfChanged(rMeta, lblWin, selTxt, 1.0)
		if DoesWindowNameExist(gemWin) then
			SetGemIcon(gemWin, rMeta.gemY or RB.GemY.default, "lit")
		end
		return
	end

	if isHovered then
		local hovBorder = rMeta.hoverBorder or { r = 178, g = 122, b = 42,  a = 0.72 }
		local hovBg     = rMeta.hoverBg     or { r = 240, g = 206, b = 128, a = 0.38 }
		local hovTxt    = rMeta.hoverText   or rMeta.textColor or { r = 38, g = 18, b = 2 }
		if DoesWindowNameExist(borderWin) then
			UI.ApplyStyle(borderWin, hovBorder)
		end
		if DoesWindowNameExist(bgWin) then
			UI.ApplyStyle(bgWin, hovBg)
		end
		ApplyRowTextColorIfChanged(rMeta, lblWin, hovTxt, 1.0)
		if DoesWindowNameExist(gemWin) then
			SetGemIcon(gemWin, rMeta.gemY or RB.GemY.default, "lit")
		end
		return
	end

	-- Normal (unselected, unhovered) state
	if rMeta.showBox then
		if DoesWindowNameExist(borderWin) then
			UI.ApplyStyle(borderWin, rMeta.border or { r = 158, g = 114, b = 54, a = 0.74 })
		end
		if DoesWindowNameExist(bgWin) then
			UI.ApplyStyle(bgWin, rMeta.bg or { r = 244, g = 228, b = 194, a = 0.60 })
		end
	else
		if DoesWindowNameExist(borderWin) then
			UI.ApplyStyle(borderWin, TRANSPARENT_COLOR)
		end
		if DoesWindowNameExist(bgWin) then
			UI.ApplyStyle(bgWin, TRANSPARENT_COLOR)
		end
	end

	ApplyRowTextColorIfChanged(rMeta, lblWin, rMeta.textColor or { r = 38, g = 18, b = 2 }, 1.0)
	if DoesWindowNameExist(gemWin) then
		SetGemIcon(gemWin, rMeta.gemY or RB.GemY.default, "normal")
	end
end

local function SetHoveredRow(winName, nextRowName)
	if not winName then return end
	local prev = RB.HoveredRow[winName]
	if prev == nextRowName then return end
	RB.HoveredRow[winName] = nextRowName
	if prev and DoesWindowNameExist(prev) then
		ApplyRowVisualState(prev, false)
	end
	if nextRowName and DoesWindowNameExist(nextRowName) then
		ApplyRowVisualState(nextRowName, true)
	end
end

local function SyncBookRowHover(state)
	if not state or not state.winName then return end
	local winName = state.winName
	if not DoesWindowNameExist(winName) or not WindowGetShowing(winName) then
		if RB.HoveredRow[winName] then
			SetHoveredRow(winName, nil)
		end
		return
	end
	if (WindowGetMoving and WindowGetMoving(winName))
		or (DoesWindowNameExist("ContextMenu") and WindowGetShowing("ContextMenu"))
	then
		SetHoveredRow(winName, nil)
		return
	end
	if not IsMouseInsideWidget(winName, 2) then
		SetHoveredRow(winName, nil)
		return
	end

	local hitRow = nil
	for i = 1, 16 do
		local rowName = winName .. "RuneRow" .. tostring(i)
		local rMeta = RB.RowMeta[rowName]
		if rMeta and rMeta.enabled and IsMouseInsideWidget(rowName, 0) then
			hitRow = rowName
			break
		end
	end
	SetHoveredRow(winName, hitRow)
end

local function CreateParchmentRow(parentWin, rowName, cfg)
	local rx     = tonumber(cfg.x) or 0
	local ry     = tonumber(cfg.y) or 0
	local w      = tonumber(cfg.width) or 140
	local h      = tonumber(cfg.height) or 22
	local sc     = tonumber(cfg.fontScale) or 0.92
	local hasGem = (cfg.hasGem ~= false)
	local align  = cfg.align or (hasGem and "left" or "center")

	RB.RowMeta[rowName] = {
		parentWin         = parentWin,
		isRuneRow         = (cfg.isRuneRow == true),
		enabled           = true,
		selected          = false,
		showBox           = (cfg.showBox == true),
		disabledShowBox   = (cfg.disabledShowBox == true),
		gemY              = cfg.gemY or RB.GemY.default,
		bg                = cfg.bg,
		border            = cfg.border,
		textColor         = cfg.textColor or { r = 38, g = 18, b = 2 },
		hoverBg           = cfg.hoverBg or { r = 240, g = 206, b = 128, a = 0.38 },
		hoverBorder       = cfg.hoverBorder or { r = 178, g = 122, b = 42, a = 0.72 },
		hoverText         = cfg.hoverText,
		selBg             = cfg.selBg or { r = 228, g = 182, b = 88, a = 0.44 },
		selBorder         = cfg.selBorder or { r = 168, g = 106, b = 28, a = 0.86 },
		selHoverBorder    = cfg.selHoverBorder,
		selText           = cfg.selText,
		disabledBg        = cfg.disabledBg,
		disabledBorder    = cfg.disabledBorder,
		disabledTextColor = cfg.disabledTextColor or { r = 128, g = 102, b = 72 },
		disabledAlpha     = cfg.disabledAlpha or 0.78,
		userClick         = cfg.onClick,
		userDblClick      = cfg.onDblClick,
		userRClick        = cfg.onRClick,
	}

	-- Layer 1 (Back): Pure-White Parchment Highlight Card on parentWin (zero gray stripes!)
	local boxWin = rowName .. "Box"
	CreateParchmentCard(parentWin, boxWin, {
		x      = rx,
		y      = ry,
		width  = w,
		height = h,
		bg     = TRANSPARENT_COLOR,
		border = TRANSPARENT_COLOR,
	})

	-- Layer 2 (Overlay inside boxWin): Gem & Label as direct children of boxWin (layer="overlay", guaranteed above boxWin Border/BG in layer="background")
	if hasGem then
		local gemWin = rowName .. "Gem"
		if not DoesWindowNameExist(gemWin) then
			CreateWindowFromTemplate(gemWin, "ArtemisBookGemTemplate", boxWin)
		end
		WindowClearAnchors(gemWin)
		local gy = math.max(1, math.floor((h - 17) * 0.5))
		WindowAddAnchor(gemWin, "topleft", boxWin, "topleft", 2, gy)
		SetGemIcon(gemWin, cfg.gemY or RB.GemY.default, "normal")
	end

	local lx = hasGem and 22 or 2
	local lw = hasGem and math.max(20, w - 24) or math.max(16, w - 4)
	local ly = math.max(1, math.floor((h - 19) * 0.5))

	UI.CreateLabel(boxWin, rowName .. "Txt", {
		text       = cfg.text or "",
		x          = lx,
		y          = ly,
		relativeTo = boxWin,
		width      = lw,
		height     = h - 2,
		font       = cfg.font or "UO_DefaultText",
		fontScale  = sc,
		align      = align,
		wordWrap   = false,
		color      = cfg.textColor or { r = 20, g = 10, b = 0 },
	})

	-- Layer 3 (Front): 100% Transparent Hit-Test <Button> (ArtemisFlatButtonTemplate, layer="popup")
	UI.CreateButton(parentWin, rowName, {
		text        = "",
		x           = rx,
		y           = ry,
		width       = w,
		height      = h,
		bg          = TRANSPARENT_COLOR,
		border      = TRANSPARENT_COLOR,
		hoverBg     = TRANSPARENT_COLOR,
		hoverBorder = TRANSPARENT_COLOR,
		tooltip     = cfg.tooltip,
		onClick     = function()
			local rm = RB.RowMeta[rowName]
			if rm and rm.enabled and type(rm.userClick) == "function" then
				rm.userClick()
			end
		end,
		onDblClick  = function()
			local rm = RB.RowMeta[rowName]
			if rm and rm.enabled then
				if type(rm.userDblClick) == "function" then
					rm.userDblClick()
				elseif type(rm.userClick) == "function" then
					rm.userClick()
				end
			end
		end,
		onRClick    = function()
			local rm = RB.RowMeta[rowName]
			if rm and type(rm.userRClick) == "function" then
				rm.userRClick()
			end
		end,
		onHover     = function()
			local rm = RB.RowMeta[rowName]
			if rm and rm.isRuneRow then
				if rm.enabled then
					SetHoveredRow(parentWin, rowName)
				end
			else
				ApplyRowVisualState(rowName, true)
			end
		end,
		onHoverEnd  = function()
			local rm = RB.RowMeta[rowName]
			if rm and rm.isRuneRow then
				-- Guard against spurious C++ OnMouseOverEnd while cursor is still inside this row
				if DoesWindowNameExist(parentWin) and WindowGetShowing(parentWin)
					and not (WindowGetMoving and WindowGetMoving(parentWin))
					and IsMouseInsideWidget(rowName, 0)
				then
					return
				end
				if RB.HoveredRow[parentWin] == rowName then
					SetHoveredRow(parentWin, nil)
				end
			else
				ApplyRowVisualState(rowName, false)
			end
		end,
	})

	if DoesWindowNameExist(rowName .. "BGStripe") then
		DestroyWindow(rowName .. "BGStripe")
	end
	if DoesWindowNameExist(rowName .. "Icon") then
		DestroyWindow(rowName .. "Icon")
	end
	if DoesWindowNameExist(rowName .. "BG") then
		DestroyWindow(rowName .. "BG")
	end
	if DoesWindowNameExist(rowName .. "Border") then
		DestroyWindow(rowName .. "Border")
	end
	if DoesWindowNameExist(rowName .. "Label") then
		DestroyWindow(rowName .. "Label")
	end
	if DoesWindowNameExist(rowName .. "Strike") then
		DestroyWindow(rowName .. "Strike")
	end

	ApplyRowVisualState(rowName, false)
	return rowName
end

local function SetParchmentRowEnabled(rowName, enabled, gemY)
	local rMeta = RB.RowMeta[rowName]
	if not rMeta then
		return
	end
	rMeta.enabled = (enabled == true)
	if gemY then
		rMeta.gemY = gemY
	end
	ApplyRowVisualState(rowName, false)
end

local function ApplyCheckBoxVisualState(chkName, isHovered)
	if not chkName or not DoesWindowNameExist(chkName) then
		return
	end
	local cMeta = RB.CheckMeta[chkName]
	if not cMeta then
		return
	end

	local boxWin    = chkName .. "Box"
	local borderWin = boxWin .. "Border"
	local bgWin     = boxWin .. "BG"
	local markWin   = chkName .. "Mark"

	if DoesWindowNameExist(chkName .. "BG") then
		WindowSetAlpha(chkName .. "BG", 0.0)
		WindowSetShowing(chkName .. "BG", false)
	end
	if DoesWindowNameExist(chkName .. "Border") then
		WindowSetAlpha(chkName .. "Border", 0.0)
		WindowSetShowing(chkName .. "Border", false)
	end

	if cMeta.checked then
		local bdr = isHovered and { r = 252, g = 208, b = 82,  a = 1.00 } or { r = 236, g = 182, b = 46,  a = 0.98 }
		local bg  = isHovered and { r = 128, g = 74,  b = 18,  a = 0.97 } or { r = 102, g = 56,  b = 12,  a = 0.94 }
		if DoesWindowNameExist(borderWin) then
			UI.ApplyStyle(borderWin, bdr)
		end
		if DoesWindowNameExist(bgWin) then
			UI.ApplyStyle(bgWin, bg)
		end
		if DoesWindowNameExist(markWin) then
			WindowSetShowing(markWin, true)
			UI.ApplyTextColor(markWin, { r = 255, g = 238, b = 148 })
			WindowSetFontAlpha(markWin, 1.0)
		end
	else
		local bdr = isHovered and { r = 188, g = 122, b = 28,  a = 0.96 } or { r = 152, g = 106, b = 44,  a = 0.82 }
		local bg  = isHovered and { r = 246, g = 218, b = 152, a = 0.90 } or { r = 250, g = 240, b = 216, a = 0.80 }
		if DoesWindowNameExist(borderWin) then
			UI.ApplyStyle(borderWin, bdr)
		end
		if DoesWindowNameExist(bgWin) then
			UI.ApplyStyle(bgWin, bg)
		end
		if DoesWindowNameExist(markWin) then
			WindowSetShowing(markWin, false)
		end
	end
end

local function CreateParchmentCheckBox(parentWin, chkName, cfg)
	local cx = tonumber(cfg.x) or 0
	local cy = tonumber(cfg.y) or 0
	local w  = tonumber(cfg.width) or 24
	local h  = tonumber(cfg.height) or 24

	RB.CheckMeta[chkName] = {
		checked   = (cfg.checked == true),
		userClick = cfg.onClick,
		userRClick = cfg.onRClick,
	}

	local boxWin = chkName .. "Box"
	CreateParchmentCard(parentWin, boxWin, {
		x      = cx,
		y      = cy,
		width  = w,
		height = h,
		bg     = { r = 250, g = 240, b = 216, a = 0.80 },
		border = { r = 152, g = 106, b = 44,  a = 0.82 },
	})

	UI.CreateLabel(boxWin, chkName .. "Mark", {
		text       = "✓",
		x          = 0,
		y          = 1,
		relativeTo = boxWin,
		width      = w,
		height     = h - 2,
		font       = "UO_DefaultText",
		fontScale  = 0.96,
		align      = "center",
		wordWrap   = false,
		color      = { r = 255, g = 238, b = 148 },
	})

	UI.CreateButton(parentWin, chkName, {
		text        = "",
		x           = cx,
		y           = cy,
		width       = w,
		height      = h,
		bg          = TRANSPARENT_COLOR,
		border      = TRANSPARENT_COLOR,
		hoverBg     = TRANSPARENT_COLOR,
		hoverBorder = TRANSPARENT_COLOR,
		tooltip     = cfg.tooltip,
		onClick     = function()
			local cm = RB.CheckMeta[chkName]
			if cm and type(cm.userClick) == "function" then
				cm.userClick()
			end
		end,
		onRClick    = function()
			local cm = RB.CheckMeta[chkName]
			if cm and type(cm.userRClick) == "function" then
				cm.userRClick()
			end
		end,
		onHover     = function()
			ApplyCheckBoxVisualState(chkName, true)
		end,
		onHoverEnd  = function()
			ApplyCheckBoxVisualState(chkName, false)
		end,
	})

	if DoesWindowNameExist(chkName .. "BG") then
		DestroyWindow(chkName .. "BG")
	end
	if DoesWindowNameExist(chkName .. "Border") then
		DestroyWindow(chkName .. "Border")
	end
	if DoesWindowNameExist(chkName .. "Label") then
		DestroyWindow(chkName .. "Label")
	end
	if DoesWindowNameExist(chkName .. "Strike") then
		DestroyWindow(chkName .. "Strike")
	end

	ApplyCheckBoxVisualState(chkName, false)
	return chkName
end

local function SetParchmentCheckBoxChecked(chkName, isChecked, tooltipText)
	local cMeta = RB.CheckMeta[chkName]
	if not cMeta then
		return
	end
	cMeta.checked = (isChecked == true)
	if tooltipText ~= nil and UI.Buttons and UI.Buttons[chkName] then
		UI.Buttons[chkName].tooltip = tooltipText
	end
	ApplyCheckBoxVisualState(chkName, false)
end

----------------------------------------------------------------
-- Per-Book Default Travel Method Helpers (Persistent)
----------------------------------------------------------------
function RB.GetTravelActionMeta(actKey)
	return (actKey and RB.TRAVEL_BY_KEY[actKey]) or RB.TRAVEL_ACTIONS[1]
end

function RB.GetDefaultTravelAction(state)
	if not state then
		return "RECALL_SPELL"
	end
	if state.defaultTravelKey and RB.TRAVEL_BY_KEY[state.defaultTravelKey] then
		return state.defaultTravelKey
	end

	local geo = state.isAtlas and RB.GEO.atlas or RB.GEO.runebook
	local savedIdx = nil
	if Interface and Interface.LoadNumber then
		savedIdx = tonumber(Interface.LoadNumber(geo.defaultTravelKey, 1))
	end
	if (not savedIdx or savedIdx < 1) and type(UIVariables) == "table" and type(UIVariables.Numbers) == "table" then
		savedIdx = tonumber(UIVariables.Numbers[geo.defaultTravelKey])
	end

	local entry = (savedIdx and RB.TRAVEL_ACTIONS[savedIdx]) or RB.TRAVEL_ACTIONS[1]
	state.defaultTravelKey = entry.key
	return entry.key
end

function RB.SetDefaultTravelAction(state, actKey)
	if not state then
		return
	end
	local entry = RB.TRAVEL_BY_KEY[actKey]
	if not entry then
		return
	end
	state.defaultTravelKey = entry.key

	local geo = state.isAtlas and RB.GEO.atlas or RB.GEO.runebook
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(geo.defaultTravelKey, entry.idx)
	elseif type(UIVariables) == "table" then
		UIVariables.Numbers = UIVariables.Numbers or {}
		UIVariables.Numbers[geo.defaultTravelKey] = entry.idx
	end

	if DoesWindowNameExist(state.winName) then
		RB.RenderBookWindow(state)
	end
end

function RB.IsTravelActionUsable(state, actKey)
	if not state or not actKey then
		return false
	end
	if state.isAtlas then
		if state.rawWindowName and DoesWindowNameExist(state.rawWindowName) then
			local bWin = state.actionButtons and state.actionButtons[actKey]
			return (bWin ~= nil and DoesWindowNameExist(bWin))
		end
		return true
	end

	local sel = state.selectedSlot
	local slot = sel and state.slots and state.slots[sel] or nil
	if not slot or slot.isEmpty then
		return false
	end
	if actKey == "RECALL_CHARGE" then
		return ((tonumber(state.chargesCur) or 0) > 0)
	elseif actKey == "GATE_TRAVEL" then
		local hasData = (WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData[25] ~= nil)
		return (not hasData) or (GetTempSkillValue(25) >= 660)
	elseif actKey == "SACRED_JOURNEY" then
		local hasData = (WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData[51] ~= nil)
		return (not hasData) or (GetTempSkillValue(51) >= 150)
	end
	return true
end

----------------------------------------------------------------
-- Per-Book Independent Position Lock Helpers
----------------------------------------------------------------
function RB.IsBookPosLocked(state)
	if not state or not Interface or not Interface.LoadBoolean then
		return false
	end
	local geo = state.isAtlas and RB.GEO.atlas or RB.GEO.runebook
	return Interface.LoadBoolean(geo.posLockKey, false) == true
end

function RB.SyncBookPosLock(state)
	if not state or not state.winName or not DoesWindowNameExist(state.winName) then
		return
	end
	local winName  = state.winName
	local isLocked = RB.IsBookPosLocked(state)
	WindowSetMovable(winName, not isLocked)
	if UI.Windows and UI.Windows[winName] then
		UI.Windows[winName].movable = (not isLocked)
	end
	local lockBtn = winName .. "BtnPosLock"
	if DoesWindowNameExist(lockBtn) then
		local bgCol     = isLocked and { r = 136, g = 82,  b = 22, a = 0.90 } or { r = 98,  g = 68,  b = 38, a = 0.86 }
		local borderCol = isLocked and { r = 232, g = 180, b = 58, a = 0.96 } or { r = 182, g = 138, b = 68, a = 0.92 }
		local hovBg     = isLocked and { r = 158, g = 98,  b = 28, a = 0.96 } or { r = 122, g = 86,  b = 46, a = 0.94 }
		local hovBorder = isLocked and { r = 248, g = 202, b = 82, a = 1.00 } or { r = 218, g = 170, b = 78, a = 0.98 }
		UI.UpdateIconButton(lockBtn, {
			icon    = isLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
			bg      = bgCol,
			border  = borderCol,
			tooltip = isLocked and "位置固定 ON (ドラッグ移動・Ctrl+ホイール拡大縮小をロック中 / クリックで解除)" or "位置固定 OFF (クリックで現在の表示位置を固定 / Ctrl+ホイールで倍率変更可)",
		})
		if UI.Buttons and UI.Buttons[lockBtn] then
			UI.Buttons[lockBtn].hoverBg     = hovBg
			UI.Buttons[lockBtn].hoverBorder = hovBorder
		end
	end
end

function RB.ToggleBookPosLock(state)
	if not state or not Interface or not Interface.SaveBoolean then
		return
	end
	local geo = state.isAtlas and RB.GEO.atlas or RB.GEO.runebook
	local nextLocked = not RB.IsBookPosLocked(state)
	Interface.SaveBoolean(geo.posLockKey, nextLocked)
	RB.SyncBookPosLock(state)
end

----------------------------------------------------------------
-- BUG-352: Runebook / Runic Atlas Display Scale (Ctrl+MouseWheel)
----------------------------------------------------------------
function RB.GetWindowScale()
	if RB._CachedScale and RB._CachedScale >= 0.70 and RB._CachedScale <= 1.20 then
		return RB._CachedScale
	end
	local sc = 1.0
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		sc = tonumber(Artemis.DataStore.LoadNumber(RB.SCALE_KEY, 1.0)) or 1.0
	elseif Interface and Interface.LoadNumber then
		sc = tonumber(Interface.LoadNumber(RB.SCALE_KEY, 1.0)) or 1.0
	end
	sc = math.max(0.70, math.min(1.20, sc))
	RB._CachedScale = sc
	return sc
end

function RB.ApplyBookScale(winName, forceRefresh)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	local uiScale  = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local effScale = RB.GetWindowScale() * uiScale
	if UI and UI.SetWindowScale then
		UI.SetWindowScale(winName, effScale, forceRefresh == true)
	else
		WindowSetScale(winName, effScale)
	end
	if forceRefresh and not (Artemis and Artemis.UILock) and WindowGetScreenPosition then
		local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 0
		local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 0
		if sw > 100 and sh > 100 then
			local sx, sy = WindowGetScreenPosition(winName)
			if sx and sy then
				local pw = RB.BOOK_W * effScale
				local ph = RB.BOOK_H * effScale
				local nx = math.max(0, math.min(sx, math.max(0, sw - pw)))
				local ny = math.max(0, math.min(sy, math.max(0, sh - ph)))
				if math.abs(nx - sx) >= 1 or math.abs(ny - sy) >= 1 then
					UI.Anchor(winName, "topleft", "Root", "topleft", math.floor(nx / uiScale + 0.5), math.floor(ny / uiScale + 0.5))
				end
			end
		end
	end
end

function RB.SetWindowScale(newScale)
	local sc = tonumber(newScale)
	if not sc then return end
	sc = math.max(0.70, math.min(1.20, math.floor(sc * 100 + 0.5) / 100))
	if math.abs(RB.GetWindowScale() - sc) < 0.005 then
		return
	end
	RB._CachedScale = sc
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		pcall(Artemis.DataStore.SaveNumber, RB.SCALE_KEY, sc)
	end
	if Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, RB.SCALE_KEY, sc)
	end
	if Tooltips and Tooltips.ClearTooltip then
		pcall(Tooltips.ClearTooltip)
	end
	RB.ApplyBookScale(RB.RUNEBOOK_WIN, true)
	RB.ApplyBookScale(RB.ATLAS_WIN, true)
end

----------------------------------------------------------------
-- Build the Open-Book Window (High-Res 760x500 Layout for Runebook & Atlas)
----------------------------------------------------------------
function RB.EnsureBookWindow(state)
	local winName = state.winName
	local geo     = state.isAtlas and RB.GEO.atlas or RB.GEO.runebook

	if DoesWindowNameExist(winName) then
		if DoesWindowNameExist(winName .. "LeftParchDiv1")
			and DoesWindowNameExist(winName .. "BtnPosLock")
			and DoesWindowNameExist(winName .. "Chk_RECALL_SPELL")
		then
			return winName
		end
		DestroyWindow(winName)
	end

	local initLocked = RB.IsBookPosLocked(state)

	UI.CreateWindow({
		name       = winName,
		x          = state.defaultX,
		y          = state.defaultY,
		width      = RB.BOOK_W,
		height     = RB.BOOK_H,
		movable    = not initLocked,
		ignoreLock = true,
		visible    = false,
		savePos    = true,
		showAccent = false,
		bg            = { r = 0, g = 0, b = 0, a = 0.0 },
		border        = { r = 0, g = 0, b = 0, a = 0.0 },
		accent        = { r = 0, g = 0, b = 0, a = 0.0 },
		isScaleLocked = function()
			return RB.IsBookPosLocked(state)
		end,
		onCtrlWheel   = function(_, _, _, delta)
			local nextScale = UI.StepChoiceValue(RB.GetWindowScale(), RB.SCALE_CHOICES, delta)
			if nextScale then
				RB.SetWindowScale(nextScale)
			end
		end,
		onRClick      = function()
			RB.CloseBook(state)
		end,
	})

	-- Hide the rectangular frame of ArtemisWindowTemplate so ONLY the open book shows
	if DoesWindowNameExist(winName .. "Border") then
		WindowSetAlpha(winName .. "Border", 0.0)
		WindowSetShowing(winName .. "Border", false)
	end
	if DoesWindowNameExist(winName .. "BG") then
		WindowSetAlpha(winName .. "BG", 0.0)
		WindowSetShowing(winName .. "BG", false)
	end
	if DoesWindowNameExist(winName .. "Accent") then
		WindowSetAlpha(winName .. "Accent", 0.0)
		WindowSetShowing(winName .. "Accent", false)
	end

	-- 1. High-Resolution 760x500 (1:1 Scale) Open-Book Parchment Background Image
	local bgWin = winName .. "BookBG"
	if not DoesWindowNameExist(bgWin) then
		CreateWindowFromTemplate(bgWin, "ArtemisBookBgTemplate", winName)
	end
	WindowClearAnchors(bgWin)
	WindowAddAnchor(bgWin, "topleft", winName, "topleft", 0, 0)
	DynamicImageSetTextureDimensions(bgWin, RB.BOOK_W, RB.BOOK_H)
	WindowSetDimensions(bgWin, RB.BOOK_W, RB.BOOK_H)
	DynamicImageSetTexture(bgWin, geo.tex, 0, 0)
	DynamicImageSetTextureScale(bgWin, RB.BOOK_SCALE)
	WindowSetShowing(bgWin, true)
	WindowSetTintColor(bgWin, 255, 255, 255)

	-- Warm Sepia Ink Ruling Dividers on Left & Right Parchment Pages
	local divColor = { r = 152, g = 114, b = 66, a = 0.50 }
	CreateParchmentDivider(winName, winName .. "LeftParchDiv1",  { x = geo.lx, y = geo.div1Y, width = geo.lw, height = 1, color = divColor })
	CreateParchmentDivider(winName, winName .. "RightParchDiv1", { x = geo.rx, y = geo.div1Y, width = geo.rw, height = 1, color = divColor })
	CreateParchmentDivider(winName, winName .. "LeftParchDiv2",  { x = geo.lx, y = geo.div2Y, width = geo.lw, height = 1, color = divColor })
	CreateParchmentDivider(winName, winName .. "RightParchDiv2", { x = geo.rx, y = geo.div2Y, width = geo.rw, height = 1, color = divColor })

	-- 2. Left Page Top Header: Book Type & Charges
	UI.CreateLabel(winName, winName .. "ChargesLabel", {
		text      = "残り: 0 / 0",
		x         = geo.lx + 2,
		y         = geo.hdrY + 1,
		width     = geo.lw - 4,
		height    = 22,
		font      = "UO_DefaultText",
		fontScale = 0.94,
		align     = "left",
		color     = { r = 42, g = 20, b = 4 },
	})

	-- 3. Right Page Top Header: Rename Book + Atlas Page Controls + 3D PosLock + 3D Close Button
	CreateParchmentRow(winName, winName .. "BtnRenameBook", {
		text        = "書名変更",
		x           = geo.rx,
		y           = geo.hdrY,
		width       = state.isAtlas and 86 or 94,
		height      = 21,
		fontScale   = 0.88,
		showBox     = false,
		gemY        = RB.GemY.default,
		textColor   = { r = 42, g = 20, b = 4 },
		hoverText   = { r = 24, g = 8,  b = 0 },
		tooltip     = state.isAtlas and "ルニックアトラスの名前を変更します。" or "ルーンブックの名前を変更します。",
		onClick     = function()
			RB.OnActionClicked(state, "RENAME_BOOK")
		end,
		onRClick    = function()
			RB.CloseBook(state)
		end,
	})

	if state.isAtlas then
		CreateParchmentRow(winName, winName .. "BtnPrevPage", {
			text              = "◀ 前頁",
			x                 = geo.rx + 88,
			y                 = geo.hdrY,
			width             = 48,
			height            = 21,
			hasGem            = false,
			showBox           = true,
			disabledShowBox   = true,
			fontScale         = 0.82,
			bg                = { r = 232, g = 208, b = 164, a = 0.68 },
			border            = { r = 156, g = 112, b = 50,  a = 0.82 },
			hoverBg           = { r = 238, g = 196, b = 108, a = 0.85 },
			hoverBorder       = { r = 172, g = 108, b = 24,  a = 0.92 },
			textColor         = { r = 48,  g = 22,  b = 4 },
			hoverText         = { r = 24,  g = 8,   b = 0 },
			disabledBg        = { r = 226, g = 210, b = 182, a = 0.25 },
			disabledBorder    = { r = 158, g = 128, b = 88,  a = 0.35 },
			disabledTextColor = { r = 138, g = 114, b = 84 },
			tooltip           = "前の見開きページ（前の16ルーン）へ戻ります。",
			onClick           = function()
				RB.OnPageButtonClicked(state, "PREV_PAGE")
			end,
			onRClick          = function()
				RB.CloseBook(state)
			end,
		})

		UI.CreateLabel(winName, winName .. "PageIndicator", {
			text      = "1 / 3",
			x         = geo.rx + 137,
			y         = geo.hdrY + 1,
			width     = 38,
			height    = 20,
			font      = "UO_DefaultText",
			fontScale = 0.88,
			align     = "center",
			color     = { r = 42, g = 20, b = 4 },
		})

		CreateParchmentRow(winName, winName .. "BtnNextPage", {
			text              = "次頁 ▶",
			x                 = geo.rx + 176,
			y                 = geo.hdrY,
			width             = 48,
			height            = 21,
			hasGem            = false,
			showBox           = true,
			disabledShowBox   = true,
			fontScale         = 0.82,
			bg                = { r = 232, g = 208, b = 164, a = 0.68 },
			border            = { r = 156, g = 112, b = 50,  a = 0.82 },
			hoverBg           = { r = 238, g = 196, b = 108, a = 0.85 },
			hoverBorder       = { r = 172, g = 108, b = 24,  a = 0.92 },
			textColor         = { r = 48,  g = 22,  b = 4 },
			hoverText         = { r = 24,  g = 8,   b = 0 },
			disabledBg        = { r = 226, g = 210, b = 182, a = 0.25 },
			disabledBorder    = { r = 158, g = 128, b = 88,  a = 0.35 },
			disabledTextColor = { r = 138, g = 114, b = 84 },
			tooltip           = "次の見開きページ（次の16ルーン）へ進みます。",
			onClick           = function()
				RB.OnPageButtonClicked(state, "NEXT_PAGE")
			end,
			onRClick          = function()
				RB.CloseBook(state)
			end,
		})
	end

	CreateParchmentIconButton(winName, winName .. "BtnPosLock", {
		icon        = initLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
		x           = geo.rx + geo.rw - 44,
		y           = geo.hdrY,
		width       = 21,
		height      = 21,
		iconSize    = 15,
		bg          = initLocked and { r = 136, g = 82,  b = 22, a = 0.90 } or { r = 98,  g = 68,  b = 38, a = 0.86 },
		border      = initLocked and { r = 232, g = 180, b = 58, a = 0.96 } or { r = 182, g = 138, b = 68, a = 0.92 },
		hoverBg     = initLocked and { r = 158, g = 98,  b = 28, a = 0.96 } or { r = 122, g = 86,  b = 46, a = 0.94 },
		hoverBorder = initLocked and { r = 248, g = 202, b = 82, a = 1.00 } or { r = 218, g = 170, b = 78, a = 0.98 },
		tooltip     = initLocked and "位置固定 ON (クリックでドラッグ移動を許可)" or "位置固定 OFF (クリックで現在の表示位置に固定)",
		onClick     = function()
			RB.ToggleBookPosLock(state)
		end,
		onRClick    = function()
			RB.CloseBook(state)
		end,
	})

	CreateParchmentIconButton(winName, winName .. "BtnClose", {
		icon        = "ui_icon_sysmon_close",
		x           = geo.rx + geo.rw - 21,
		y           = geo.hdrY,
		width       = 21,
		height      = 21,
		iconSize    = 15,
		style       = "danger",
		bg          = { r = 148, g = 46,  b = 36,  a = 0.86 },
		border      = { r = 198, g = 126, b = 88,  a = 0.92 },
		hoverBg     = { r = 182, g = 52,  b = 38,  a = 0.95 },
		hoverBorder = { r = 238, g = 178, b = 124, a = 1.00 },
		tooltip     = "閉じます（本の上で右クリックでも閉じられます）。",
		onClick     = function()
			RB.CloseBook(state)
		end,
		onRClick    = function()
			RB.CloseBook(state)
		end,
	})

	-- 4. 16 Full-Row Clickable Destination Rows (Symmetrically Aligned on Left & Right Pages!)
	for i = 1, 16 do
		local isRight   = (i > 8)
		local rowIdx    = isRight and (i - 9) or (i - 1)
		local rx        = isRight and geo.rx or geo.lx
		local ry        = geo.rowY0 + rowIdx * geo.rowStep
		local rw        = isRight and geo.rw or geo.lw
		local rh        = geo.rowH
		local rowName   = winName .. "RuneRow" .. tostring(i)
		local slotIndex = i

		CreateParchmentRow(winName, rowName, {
			text              = string.format("%02d. Empty", i),
			x                 = rx,
			y                 = ry,
			width             = rw,
			height            = rh,
			fontScale         = 0.94,
			showBox           = false,
			isRuneRow         = true,
			gemY              = RB.GemY.default,
			textColor         = { r = 42,  g = 20,  b = 4 },
			hoverBg           = { r = 82,  g = 152, b = 228, a = 0.32 },
			hoverBorder       = { r = 42,  g = 108, b = 192, a = 0.88 },
			selHoverBorder    = { r = 42,  g = 108, b = 192, a = 0.96 },
			disabledTextColor = { r = 142, g = 118, b = 88 },
			disabledAlpha     = 0.65,
			onClick           = function()
				RB.OnRuneRowClicked(state, slotIndex)
			end,
			onDblClick        = function()
				RB.OnRuneRowDoubleClicked(state, slotIndex)
			end,
			onRClick          = function()
				RB.CloseBook(state)
			end,
		})
	end

	-- 5. Left Page Lower-Left: Luminous Warm Vellum Coordinate Plaque
	local coordsCard = winName .. "CoordsPlaqueCard"
	CreateParchmentCard(winName, coordsCard, {
		x      = geo.lx,
		y      = geo.lowY,
		width  = geo.coordW,
		height = 115,
		bg     = { r = 248, g = 238, b = 214, a = 0.64 },
		border = { r = 152, g = 108, b = 48,  a = 0.72 },
	})

	UI.CreateLabel(coordsCard, winName .. "CoordsHdrLabel", {
		text       = "現在選択の座標",
		x          = 1,
		y          = 6,
		relativeTo = coordsCard,
		width      = geo.coordW - 2,
		height     = 18,
		font       = "UO_DefaultText",
		fontScale  = state.isAtlas and 0.76 or 0.70,
		align      = "center",
		wordWrap   = false,
		color      = { r = 86, g = 52, b = 16 },
	})

	UI.CreateLabel(coordsCard, winName .. "SelectedCoordsLabel", {
		text       = "---",
		x          = 3,
		y          = 30,
		relativeTo = coordsCard,
		width      = geo.coordW - 6,
		height     = 48,
		font       = "UO_DefaultText",
		fontScale  = 0.88,
		align      = "center",
		wordWrap   = true,
		color      = { r = 28, g = 12, b = 0 },
	})

	UI.CreateLabel(coordsCard, winName .. "SelectedFacetLabel", {
		text       = "",
		x          = 2,
		y          = 86,
		relativeTo = coordsCard,
		width      = geo.coordW - 4,
		height     = 22,
		font       = "UO_DefaultText",
		fontScale  = 0.86,
		align      = "center",
		wordWrap   = false,
		color      = { r = 90, g = 0, b = 160 },
	})

	-- 6. Left Page Lower-Right: 5 Stacked Management Buttons
	local manageX = geo.lx + geo.coordW + 5
	local manageW = geo.lw - geo.coordW - 5
	local manageActions = {
		{ key = "SET_DEFAULT", label = "デフォルトに設定", tooltip = "選択中のルーンをデフォルト指定にします。" },
		{ key = "RENAME_RUNE", label = "ルーン名変更",     tooltip = "選択中のルーンの名前を変更します。" },
		{ key = "MOVE_UP",     label = "▲ 上へ移動",       tooltip = "選択中のルーンを1つ上へ移動します。" },
		{ key = "MOVE_DOWN",   label = "▼ 下へ移動",       tooltip = "選択中のルーンを1つ下へ移動します。" },
		{ key = "DROP_RUNE",   label = "ルーンを取る",     tooltip = "選択中のルーンを本から取り出します。" },
	}
	for idx, act in ipairs(manageActions) do
		local by = geo.lowY + (idx - 1) * 23
		CreateParchmentRow(winName, winName .. "Act_" .. act.key, {
			text              = act.label,
			x                 = manageX,
			y                 = by,
			width             = manageW,
			height            = 22,
			fontScale         = 0.85,
			showBox           = false,
			gemY              = RB.GemY.default,
			textColor         = { r = 32,  g = 14,  b = 2 },
			hoverText         = { r = 20,  g = 6,   b = 0 },
			disabledTextColor = { r = 112, g = 86,  b = 56 },
			disabledAlpha     = 0.84,
			tooltip           = act.tooltip,
			onClick           = function()
				RB.OnActionClicked(state, act.key)
			end,
			onRClick          = function()
				RB.CloseBook(state)
			end,
		})
	end

	-- 7. Left Page Bottom Strip: Warm Antique Ribbon Banner (Zero Black Tape!)
	CreateParchmentCard(winName, winName .. "SelectedBannerCard", {
		x      = geo.lx,
		y      = geo.bannerY,
		width  = geo.lw,
		height = 25,
		bg     = { r = 246, g = 230, b = 192, a = 0.76 },
		border = { r = 156, g = 110, b = 46,  a = 0.82 },
	})

	UI.CreateLabel(winName .. "SelectedBannerCard", winName .. "SelectedNameLabel", {
		text       = "選択中: ---",
		x          = 6,
		y          = 4,
		relativeTo = winName .. "SelectedBannerCard",
		width      = geo.lw - 12,
		height     = 20,
		font       = "UO_DefaultText",
		fontScale  = 0.84,
		align      = "left",
		wordWrap   = false,
		color      = { r = 32, g = 14, b = 2 },
	})

	-- 8. Right Page Lower Travel Plaque + Default Travel Checkboxes + 4 Tactile Travel Buttons
	local travelH    = (geo.bannerY + 25) - geo.lowY
	local travelCard = winName .. "TravelPlaqueCard"
	CreateParchmentCard(winName, travelCard, {
		x      = geo.rx,
		y      = geo.lowY,
		width  = geo.rw,
		height = travelH,
		bg     = { r = 248, g = 238, b = 214, a = 0.46 },
		border = { r = 152, g = 108, b = 48,  a = 0.66 },
	})

	UI.CreateLabel(travelCard, winName .. "TravelHdrLabel", {
		text       = "移動アクション [Wクリック: Recall詠唱]",
		x          = 4,
		y          = 5,
		relativeTo = travelCard,
		width      = geo.rw - 8,
		height     = 18,
		font       = "UO_DefaultText",
		fontScale  = 0.74,
		align      = "center",
		wordWrap   = false,
		color      = { r = 82, g = 48, b = 14 },
	})

	local initDefKey = RB.GetDefaultTravelAction(state)
	for idx, act in ipairs(RB.TRAVEL_ACTIONS) do
		local by    = geo.lowY + 26 + (idx - 1) * 34
		local isDef = (act.key == initDefKey)
		local actKey = act.key

		CreateParchmentCheckBox(winName, winName .. "Chk_" .. actKey, {
			x        = geo.rx + 8,
			y        = by + 2,
			width    = 24,
			height   = 24,
			checked  = isDef,
			tooltip  = isDef
				and ("✓ デフォルト移動方式に設定中（移動先のダブルクリックで " .. act.label .. " を実行）")
				or ("クリックして「" .. act.label .. "」をデフォルト移動方式に設定（移動先のダブルクリック時に使用）"),
			onClick  = function()
				RB.SetDefaultTravelAction(state, actKey)
			end,
			onRClick = function()
				RB.CloseBook(state)
			end,
		})

		CreateParchmentRow(winName, winName .. "Act_" .. actKey, {
			text              = act.label,
			x                 = geo.rx + 36,
			y                 = by,
			width             = geo.rw - 44,
			height            = 28,
			fontScale         = 0.90,
			showBox           = true,
			disabledShowBox   = true,
			bg                = { r = 250, g = 238, b = 210, a = 0.82 },
			border            = { r = 152, g = 106, b = 44,  a = 0.84 },
			hoverBg           = { r = 242, g = 204, b = 116, a = 0.90 },
			hoverBorder       = { r = 172, g = 104, b = 20,  a = 0.96 },
			disabledBg        = { r = 236, g = 226, b = 204, a = 0.52 },
			disabledBorder    = { r = 164, g = 136, b = 96,  a = 0.48 },
			gemY              = isDef and RB.GemY.yellow or RB.GemY.default,
			textColor         = { r = 28,  g = 12,  b = 0 },
			hoverText         = { r = 18,  g = 6,   b = 0 },
			disabledTextColor = { r = 108, g = 84,  b = 54 },
			disabledAlpha     = 0.88,
			tooltip           = act.tooltip,
			onClick           = function()
				RB.OnActionClicked(state, actKey)
			end,
			onRClick          = function()
				RB.CloseBook(state)
			end,
		})
	end

	RB.ApplyBookScale(winName, true)
	return winName
end

----------------------------------------------------------------
-- Render / Refresh Visual State of the Open-Book Window
----------------------------------------------------------------
-- BUG-502: Suppress custom book window rendering during TreasureHuntNavi silent travel casts
local function IsSilentBookSuppressed(state)
	if not state then return false end
	local THN = Artemis and Artemis.TreasureHuntNavi
	if THN and THN.IsSilentBookCastActive then
		return THN.IsSilentBookCastActive(state.isAtlas == true) == true
	end
	return false
end

function RB.RenderBookWindow(state)
	if IsSilentBookSuppressed(state) then
		if state and state.winName and DoesWindowNameExist(state.winName) then
			WindowSetShowing(state.winName, false)
		end
		return
	end
	local winName = RB.EnsureBookWindow(state)
	if not DoesWindowNameExist(winName) then
		return
	end

	RB.SyncBookPosLock(state)
	RB.ApplyBookScale(winName, false)

	-- Re-assert warm parchment plaque surfaces so global gump themes never darken them
	UI.ApplyStyle(winName .. "CoordsPlaqueCardBG",       { r = 248, g = 238, b = 214, a = 0.64 })
	UI.ApplyStyle(winName .. "CoordsPlaqueCardBorder",   { r = 152, g = 108, b = 48,  a = 0.72 })
	UI.ApplyStyle(winName .. "SelectedBannerCardBG",     { r = 246, g = 230, b = 192, a = 0.76 })
	UI.ApplyStyle(winName .. "SelectedBannerCardBorder", { r = 156, g = 110, b = 46,  a = 0.82 })
	UI.ApplyStyle(winName .. "TravelPlaqueCardBG",       { r = 248, g = 238, b = 214, a = 0.46 })
	UI.ApplyStyle(winName .. "TravelPlaqueCardBorder",   { r = 152, g = 108, b = 48,  a = 0.66 })

	-- 1. Header Charges
	local prefix = state.isAtlas and "アトラス  " or "ルーンブック  "
	if state.chargesText and state.chargesText ~= "" then
		UI.SetText(winName .. "ChargesLabel", prefix .. state.chargesText, { r = 42, g = 20, b = 4 })
	else
		UI.SetText(winName .. "ChargesLabel", string.format("%s残り: %d / %d", prefix, state.chargesCur or 0, state.chargesMax or 0), { r = 42, g = 20, b = 4 })
	end

	-- 2. Atlas Page Turn Buttons
	if state.isAtlas then
		local hasPrev = (state.actionButtons["PREV_PAGE"] ~= nil)
		local hasNext = (state.actionButtons["NEXT_PAGE"] ~= nil)
		SetParchmentRowEnabled(winName .. "BtnPrevPage", hasPrev, RB.GemY.default)
		SetParchmentRowEnabled(winName .. "BtnNextPage", hasNext, RB.GemY.default)
		UI.SetText(winName .. "PageIndicator", string.format("%d / 3", state.pageSpread or 1), { r = 42, g = 20, b = 4 })
	end

	local baseIndexOffset = state.isAtlas and (((state.pageSpread or 1) - 1) * 16) or 0
	local selSlot  = state.selectedSlot
	local defKey   = RB.GetDefaultTravelAction(state)
	local defMeta  = RB.GetTravelActionMeta(defKey)
	local rowTip   = "クリック: ルーン選択 / ダブルクリック: " .. defMeta.label .. " で移動"

	if DoesWindowNameExist(winName .. "TravelHdrLabel") then
		UI.SetText(winName .. "TravelHdrLabel", "移動アクション [Wクリック: " .. defMeta.shortLabel .. "]", { r = 82, g = 48, b = 14 })
	end

	-- 3. Render 16 Rune Rows on Left & Right Pages (preserve active hover highlight across re-renders)
	for i = 1, 16 do
		local slot    = state.slots[i]
		local rowName = winName .. "RuneRow" .. tostring(i)
		local dispNum = baseIndexOffset + i
		local rMeta   = RB.RowMeta[rowName]
		local isHov   = (RB.HoveredRow[winName] == rowName)

		if not slot or slot.isEmpty then
			local emptyLabel = Artemis.W(string.format("%02d. Empty", dispNum))
			LabelSetText(rowName .. "Txt", emptyLabel)
			if rMeta then
				rMeta.enabled      = false
				rMeta.selected     = false
				rMeta.gemY         = RB.GemY.default
				rMeta._lastTxtCol  = nil
			end
			if isHov then
				RB.HoveredRow[winName] = nil
			end
			if UI.Buttons and UI.Buttons[rowName] then
				UI.Buttons[rowName].tooltip = nil
			end
			ApplyRowVisualState(rowName, false)
		else
			local isSelected = (selSlot == i)
			local facet      = slot.facet or RB.FacetPalette.unknown
			local prefixW    = isSelected and Artemis.W(string.format("▶ %02d. ", dispNum)) or Artemis.W(string.format("%02d. ", dispNum))
			local fullW      = prefixW .. (slot.nameW or L"")

			LabelSetText(rowName .. "Txt", fullW)
			if rMeta then
				rMeta.enabled      = true
				rMeta.selected     = isSelected
				rMeta.gemY         = facet.gemY or RB.GemY.purple
				rMeta.textColor    = facet.text or { r = 42, g = 20, b = 4 }
				rMeta._lastTxtCol  = nil
			end
			if UI.Buttons and UI.Buttons[rowName] then
				UI.Buttons[rowName].tooltip = rowTip
			end
			ApplyRowVisualState(rowName, isHov)
		end
	end

	-- 4. Selected Rune Info (Coordinates Plaque, Facet Label, Bottom Selected Name Banner)
	local activeSlot = selSlot and state.slots[selSlot] or nil
	if activeSlot and not activeSlot.isEmpty then
		local dispNum = baseIndexOffset + selSlot
		local selHeaderW = Artemis.W(string.format("選択中: %02d. ", dispNum)) .. (activeSlot.nameW or L"")
		LabelSetText(winName .. "SelectedNameLabel", selHeaderW)
		UI.ApplyTextColor(winName .. "SelectedNameLabel", { r = 32, g = 14, b = 2 })

		local fName = (activeSlot.facet and activeSlot.facet.name ~= "" and activeSlot.facet.name) or state.facetText or ""
		if fName ~= "" then
			UI.SetText(winName .. "SelectedFacetLabel", "[" .. fName .. "]", (activeSlot.facet and activeSlot.facet.text) or { r = 90, g = 0, b = 160 })
		else
			UI.SetText(winName .. "SelectedFacetLabel", "", { r = 90, g = 0, b = 160 })
		end

		local cW = activeSlot.coordsW
		if (not cW or cW == L"") and state.coordsText and state.coordsText ~= "" then
			cW = Artemis.W(state.coordsText)
		end
		if cW and cW ~= L"" then
			LabelSetText(winName .. "SelectedCoordsLabel", FormatCoordsTwoLineW(cW))
			UI.ApplyTextColor(winName .. "SelectedCoordsLabel", { r = 28, g = 12, b = 0 })
		else
			UI.SetText(winName .. "SelectedCoordsLabel", "---", { r = 112, g = 84, b = 52 })
		end
	else
		if state.isAtlas and ((state.serverSelNameW and state.serverSelNameW ~= L"") or (state.coordsText and state.coordsText ~= "")) then
			if state.serverSelNameW and state.serverSelNameW ~= L"" then
				LabelSetText(winName .. "SelectedNameLabel", Artemis.W("選択中: ") .. state.serverSelNameW)
			else
				UI.SetText(winName .. "SelectedNameLabel", "選択中: デフォルト指定", { r = 32, g = 14, b = 2 })
			end
			UI.ApplyTextColor(winName .. "SelectedNameLabel", { r = 32, g = 14, b = 2 })
			if state.coordsText and state.coordsText ~= "" then
				LabelSetText(winName .. "SelectedCoordsLabel", FormatCoordsTwoLineW(Artemis.W(state.coordsText)))
				UI.ApplyTextColor(winName .. "SelectedCoordsLabel", { r = 28, g = 12, b = 0 })
			else
				UI.SetText(winName .. "SelectedCoordsLabel", "---", { r = 112, g = 84, b = 52 })
			end
			if state.facetText and state.facetText ~= "" then
				UI.SetText(winName .. "SelectedFacetLabel", "[" .. state.facetText .. "]", state.serverSelFacetColor or { r = 90, g = 0, b = 160 })
			else
				UI.SetText(winName .. "SelectedFacetLabel", "", { r = 90, g = 0, b = 160 })
			end
		else
			UI.SetText(winName .. "SelectedNameLabel", "選択中: 宛先行をクリックしてください", { r = 98, g = 68, b = 34 })
			UI.SetText(winName .. "SelectedCoordsLabel", "---", { r = 112, g = 84, b = 52 })
			UI.SetText(winName .. "SelectedFacetLabel", "", { r = 90, g = 0, b = 160 })
		end
	end

	-- 5. Update Default Travel Checkboxes & Enable / Disable Action Buttons
	local mageryTemp   = GetTempSkillValue(25)
	local chivalryTemp = GetTempSkillValue(51)

	local travelEnabledMap
	if state.isAtlas then
		travelEnabledMap = {
			RECALL_SPELL   = (state.actionButtons["RECALL_SPELL"] ~= nil),
			RECALL_CHARGE  = (state.actionButtons["RECALL_CHARGE"] ~= nil),
			GATE_TRAVEL    = (state.actionButtons["GATE_TRAVEL"] ~= nil),
			SACRED_JOURNEY = (state.actionButtons["SACRED_JOURNEY"] ~= nil),
		}
		SetParchmentRowEnabled(winName .. "BtnRenameBook",   state.actionButtons["RENAME_BOOK"] ~= nil, RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_SET_DEFAULT", state.actionButtons["SET_DEFAULT"] ~= nil, RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_RENAME_RUNE", state.actionButtons["RENAME_RUNE"] ~= nil, RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_MOVE_UP",     state.actionButtons["MOVE_UP"] ~= nil,     RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_MOVE_DOWN",   state.actionButtons["MOVE_DOWN"] ~= nil,   RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_DROP_RUNE",   state.actionButtons["DROP_RUNE"] ~= nil,   RB.GemY.default)
	else
		local hasRune    = (activeSlot ~= nil and not activeSlot.isEmpty)
		local hasCharges = ((tonumber(state.chargesCur) or 0) > 0)
		travelEnabledMap = {
			RECALL_SPELL   = hasRune,
			RECALL_CHARGE  = (hasRune and hasCharges),
			GATE_TRAVEL    = (hasRune and (mageryTemp >= 660)),
			SACRED_JOURNEY = (hasRune and (chivalryTemp >= 150)),
		}
		SetParchmentRowEnabled(winName .. "BtnRenameBook",   true,    RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_SET_DEFAULT", hasRune, RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_RENAME_RUNE", hasRune, RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_MOVE_UP",     hasRune, RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_MOVE_DOWN",   hasRune, RB.GemY.default)
		SetParchmentRowEnabled(winName .. "Act_DROP_RUNE",   hasRune, RB.GemY.default)
	end

	for _, act in ipairs(RB.TRAVEL_ACTIONS) do
		local isDef  = (act.key == defKey)
		local chkWin = winName .. "Chk_" .. act.key
		local actWin = winName .. "Act_" .. act.key
		local chkTip = isDef
			and ("✓ デフォルト移動方式に設定中（移動先のダブルクリックで " .. act.label .. " を実行）")
			or ("クリックして「" .. act.label .. "」をデフォルト移動方式に設定（移動先のダブルクリック時に使用）")

		SetParchmentCheckBoxChecked(chkWin, isDef, chkTip)

		local rMeta = RB.RowMeta[actWin]
		if rMeta then
			if isDef then
				rMeta.bg     = { r = 248, g = 226, b = 168, a = 0.90 }
				rMeta.border = { r = 186, g = 118, b = 24,  a = 0.95 }
			else
				rMeta.bg     = { r = 250, g = 238, b = 210, a = 0.82 }
				rMeta.border = { r = 152, g = 106, b = 44,  a = 0.84 }
			end
		end
		if UI.Buttons and UI.Buttons[actWin] then
			UI.Buttons[actWin].tooltip = isDef
				and (act.tooltip .. " [現在: 移動先Wクリック時のデフォルト]")
				or act.tooltip
		end
		SetParchmentRowEnabled(actWin, travelEnabledMap[act.key] == true, isDef and RB.GemY.yellow or RB.GemY.default)
	end

	-- [BUG-091] Flush anchors before initial Show so lazily-built children never flash at (0,0) on Frame-0
	if WindowForceProcessAnchors then
		pcall(WindowForceProcessAnchors, winName)
	end
	WindowSetShowing(winName, true)
end

----------------------------------------------------------------
-- 1. Runebook (GumpID 89) Handler
----------------------------------------------------------------
function RB.OpenRunebook(rbSelf)
	if not rbSelf or not rbSelf.windowName then
		return
	end

	-- Clean up any superseded LEGACY_Runebook_GUMP windows so stale Runebooks never linger in knownWindows
	if LegacyRunebook and type(LegacyRunebook.knownWindows) == "table" then
		local staleWins = {}
		for kWin, kSelf in pairs(LegacyRunebook.knownWindows) do
			if kWin ~= rbSelf.windowName then
				if type(kSelf) == "table" then
					kSelf.broadcastHasBeenSent = true
				end
				table.insert(staleWins, kWin)
			end
		end
		for _, oldWin in ipairs(staleWins) do
			if LegacyRunebook.DestroyWindow then
				pcall(LegacyRunebook.DestroyWindow, oldWin)
			end
		end
	end

	-- Close any open Runic Atlas window so Runebook and Runic Atlas never overlap or collide
	if RB.AtlasState and not RB.AtlasState.waitingForTextEntry then
		local atlasShown = (RB.AtlasState.winName and DoesWindowNameExist(RB.AtlasState.winName) and WindowGetShowing(RB.AtlasState.winName))
			or (RB.AtlasState.rawWindowName and DoesWindowNameExist(RB.AtlasState.rawWindowName))
		if atlasShown then
			RB.CloseBook(RB.AtlasState)
		end
	end

	local now = (Interface and Interface.TimeSinceLogin) or 0
	local state = RB.RunebookState
	local recentUsedRb = ((now - (RB.LastUsedRunebookTime or -999)) <= 5.0) and SafeToNumber(RB.LastUsedRunebookId, 0) or 0
	local recentUsedAny = ((now - (RB.LastUsedItemTime or -999)) <= 4.5) and SafeToNumber(RB.LastUsedItemId, 0) or 0
	local switchedToNewRb = (recentUsedRb > 0 and recentUsedRb ~= SafeToNumber(state.bookObjectId, 0))
		or (recentUsedRb <= 0 and recentUsedAny > 0 and not RB.IsIncompatibleBookItemId(recentUsedAny, false) and recentUsedAny ~= SafeToNumber(state.bookObjectId, 0))
	local isRefreshCycle = (not switchedToNewRb)
		and (state.waitingForTextEntry or state.pendingReopen ~= nil or now < (state.expectRefreshUntil or 0))

	state.rawWindowName       = rbSelf.windowName
	state.rbData              = rbSelf
	state.pendingReopen       = nil
	state.waitingForTextEntry = false
	state.expectRefreshUntil  = 0

	if not isRefreshCycle or not state.bookObjectId or state.bookObjectId <= 0 or not RB.IsBookItemId(state.bookObjectId, false) then
		state.bookObjectId = 0
		local freshCandidates = {
			SafeToNumber(rbSelf.objectID, 0),
			recentUsedRb,
			SafeToNumber(RB.LastHoveredRunebookId, 0),
			Interface and SafeToNumber(Interface.LastItem, 0) or 0,
			(WindowData and WindowData.ItemProperties and SafeToNumber(WindowData.ItemProperties.CurrentHover, 0)) or 0,
			SafeToNumber(RB.LastHoveredItemId, 0),
		}
		for _, cand in ipairs(freshCandidates) do
			if cand and cand > 0 and RB.IsBookItemId(cand, false) then
				state.bookObjectId = cand
				break
			end
		end
		if not state.bookObjectId or state.bookObjectId <= 0 then
			RB.ResolveBookObjectId(state)
		end
	end
	state.bookId = state.bookObjectId

	local curC = rbSelf.stringData and rbSelf.stringData[19] or L"0"
	local maxC = rbSelf.stringData and rbSelf.stringData[20] or L"0"
	state.chargesCur  = tonumber(WStringToString(curC)) or 0
	state.chargesMax  = tonumber(WStringToString(maxC)) or 0
	state.chargesText = string.format("残り: %d / %d", state.chargesCur, state.chargesMax)

	state.slots = {}
	local firstValidSlot = nil
	local activeCount    = 0
	local sawEmpty       = false
	local hasGap         = false

	for i = 1, 16 do
		local rawNameW   = (rbSelf.stringData and rbSelf.stringData[2 + i]) or L"Empty"
		local cleanNameW = CleanWString(rawNameW)
		local utf8Name   = string.gsub(Artemis.S(cleanNameW) or "", "^%s*(.-)%s*$", "%1")
		local lowName    = string.lower(utf8Name)
		local isEmpty    = (utf8Name == "" or lowName == "empty" or lowName == "nowhere" or utf8Name == "空" or utf8Name == "空き")
		local hue        = (rbSelf.textHueData and rbSelf.textHueData[i]) or 0
		local facet      = GetFacetFromRunebookHue(hue)
		local coordsW    = (rbSelf.stringData and rbSelf.stringData[23 + i]) or L""
		coordsW          = CleanWString(coordsW)

		if isEmpty then
			sawEmpty = true
		else
			activeCount = activeCount + 1
			if sawEmpty then
				hasGap = true
			end
			if coordsW == L"" and hasGap and rbSelf.stringData and rbSelf.stringData[23 + activeCount] then
				coordsW = CleanWString(rbSelf.stringData[23 + activeCount])
			end
		end

		state.slots[i] = {
			index   = i,
			nameW   = cleanNameW,
			isEmpty = isEmpty,
			hue     = hue,
			facet   = facet,
			coordsW = coordsW,
		}
		if not isEmpty and not firstValidSlot then
			firstValidSlot = i
		end
	end

	local sel = state.pendingMoveSlot or LegacyRunebook.PendingMoveSelection or state.selectedSlot or firstValidSlot
	state.pendingMoveSlot = nil
	LegacyRunebook.PendingMoveSelection = nil

	if not sel or not state.slots[sel] or state.slots[sel].isEmpty then
		sel = firstValidSlot
	end
	state.selectedSlot = sel
	if sel and LegacyRunebook and LegacyRunebook.selectRuneType then
		LegacyRunebook.selectRuneType[rbSelf.windowName] = sel
		LegacyRunebook.CurrentSelection = sel
	end

	local isSilent = IsSilentBookSuppressed(state)
	if not isSilent then
		RB.RenderBookWindow(state)
	elseif DoesWindowNameExist(state.winName) then
		WindowSetShowing(state.winName, false)
	end
	if isSilent or (DoesWindowNameExist(state.winName) and WindowGetShowing(state.winName)) then
		HideRawGumpWindow(rbSelf.windowName)
	end
	if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnRunebookStateUpdated then
		pcall(Artemis.TreasureHuntNavi.OnRunebookStateUpdated, state)
	end
end

function RB.OnLegacyRunebookClosed(rawWindowName)
	local state = RB.RunebookState
	if state.rawWindowName == rawWindowName then
		if Interface.TimeSinceLogin and Interface.TimeSinceLogin < (state.expectRefreshUntil or 0) then
			return
		end
		state.rawWindowName = nil
		state.rbData = nil
		if DoesWindowNameExist(state.winName) then
			WindowSetShowing(state.winName, false)
		end
	end
end

----------------------------------------------------------------
-- 2. Runic Atlas Detector & Parser (Supports GumpID 498 & Any Custom Server GumpID)
----------------------------------------------------------------
local function GetChildOffset(childWin, parentWin)
	if not childWin or not DoesWindowNameExist(childWin) then
		return 0, 0
	end
	-- GenericGumpItem buttons/labels have no XML anchors (ax==0, ay==0).
	-- Always prefer laid-out screen-position delta (sx - px) / scale first!
	if WindowGetScreenPosition and parentWin and DoesWindowNameExist(parentWin) then
		local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local sx, sy = WindowGetScreenPosition(childWin)
		local px, py = WindowGetScreenPosition(parentWin)
		if sx and sy and px and py then
			local dx = (sx - px) / scale
			local dy = (sy - py) / scale
			if (dx > 0.5 or dy > 0.5) and dx >= -20 and dx <= 1200 and dy >= -20 and dy <= 1200 then
				return dx, dy
			end
		end
	end
	if WindowGetAnchor then
		local ok, _, _, _, ax, ay = pcall(WindowGetAnchor, childWin, 1)
		if ok and ax ~= nil and ay ~= nil and ((tonumber(ax) or 0) > 0 or (tonumber(ay) or 0) > 0) then
			return tonumber(ax) or 0, tonumber(ay) or 0
		end
	end
	if WindowGetOffsetFromParent then
		local ok, ox, oy = pcall(WindowGetOffsetFromParent, childWin)
		if ok and ox ~= nil and oy ~= nil and ((tonumber(ox) or 0) > 0 or (tonumber(oy) or 0) > 0) then
			return tonumber(ox) or 0, tonumber(oy) or 0
		end
	end
	return 0, 0
end

local function IsEmptyRuneLabelW(txtW, tid)
	tid = tonumber(tid) or 0
	if tid == 1011297 or tid == 1062722 then
		return true
	end
	if not txtW or txtW == L"" then
		return true
	end
	local s = string.gsub(Artemis.S(txtW) or "", "^%s*(.-)%s*$", "%1")
	if s == "" then
		return true
	end
	local low = string.lower(s)
	return (low == "empty" or low == "nowhere" or s == "空" or s == "空き")
end

local function IsSextantCoordLabelW(txtW)
	if not txtW or txtW == L"" then
		return false, false
	end
	local s = string.gsub(Artemis.S(txtW) or "", "^%s*(.-)%s*$", "%1")
	if s == "" then
		return false, false
	end
	local low = string.lower(s)
	if low == "nowhere"
		or string.find(low, "i cannot tell where i am", 1, true)
		or string.find(s, "現在位置が分かりません", 1, true)
		or string.find(s, "現在位置がわかりません", 1, true)
		or string.find(s, "どこにいるか", 1, true)
	then
		return false, true
	end
	if string.find(s, "%d+%s*/%s*%d+") then
		return false, false
	end
	local norm = (GenericGump and GenericGump.WStringToAsciiNormalized and GenericGump.WStringToAsciiNormalized(txtW)) or s
	norm = string.gsub(norm, "\194\176", "o ")
	norm = string.gsub(norm, "\194\186", "o ")
	norm = string.gsub(norm, "度", "o ")
	norm = string.gsub(norm, "゜", "o ")
	norm = string.gsub(norm, "分", "'")
	norm = string.gsub(norm, "’", "'")
	norm = string.gsub(norm, "′", "'")
	-- Match both standard (14o 32'S, 55o 12'E) and 0-minute-omitted (14o S, 55o 12'E / 14o S, 55o E) Sextant formats
	if string.find(norm, "%d+%s*[oO%.%:]+%s*%d*%s*'*%s*[nNsS]%s*[,%s]+%s*%d+%s*[oO%.%:]+%s*%d*%s*'*%s*[eEwW]") then
		return true, false
	end
	return false, false
end

local function ClassifyAtlasActionLabel(txtW, tid)
	tid = tonumber(tid) or 0
	if tid == 1011299 then return "RENAME_BOOK" end
	if tid == 1011300 then return "SET_DEFAULT" end
	if tid == 1011298 then return "DROP_RUNE" end
	if tid == 1165802 then return "RENAME_RUNE" end
	if tid == 1165803 then return "MOVE_UP" end
	if tid == 1165804 then return "MOVE_DOWN" end
	if tid == 1077595 then return "RECALL_SPELL" end
	if tid == 1077594 then return "RECALL_CHARGE" end
	if tid == 1062723 then return "GATE_TRAVEL" end
	if tid == 1062724 then return "SACRED_JOURNEY" end

	if not txtW or txtW == L"" then
		return nil
	end
	local s = string.gsub(Artemis.S(txtW) or "", "^%s*(.-)%s*$", "%1")
	local low = string.lower(s)

	local tidMap = {
		{ tid = 1011299, key = "RENAME_BOOK" },
		{ tid = 1011300, key = "SET_DEFAULT" },
		{ tid = 1011298, key = "DROP_RUNE" },
		{ tid = 1165802, key = "RENAME_RUNE" },
		{ tid = 1165803, key = "MOVE_UP" },
		{ tid = 1165804, key = "MOVE_DOWN" },
		{ tid = 1077595, key = "RECALL_SPELL" },
		{ tid = 1077594, key = "RECALL_CHARGE" },
		{ tid = 1062723, key = "GATE_TRAVEL" },
		{ tid = 1062724, key = "SACRED_JOURNEY" },
	}
	for _, entry in ipairs(tidMap) do
		local tStr = GetStringFromTid and GetStringFromTid(entry.tid)
		if tStr and tStr ~= L"" and CleanWString(tStr) == txtW then
			return entry.key
		end
	end

	if string.find(low, "rename book", 1, true)
		or string.find(s, "本の名前変更", 1, true)
		or string.find(s, "本の名前を変更", 1, true)
		or string.find(s, "ブックの名前", 1, true)
		or string.find(s, "書名変更", 1, true)
	then
		return "RENAME_BOOK"
	elseif string.find(low, "move up", 1, true)
		or string.find(s, "上へ移動", 1, true)
		or s == "上へ"
	then
		return "MOVE_UP"
	elseif string.find(low, "move down", 1, true)
		or string.find(s, "下へ移動", 1, true)
		or s == "下へ"
	then
		return "MOVE_DOWN"
	elseif string.find(low, "rename rune", 1, true)
		or string.find(s, "ルーンの名前変更", 1, true)
		or string.find(s, "名前を変更", 1, true)
	then
		return "RENAME_RUNE"
	elseif string.find(low, "drop rune", 1, true)
		or string.find(s, "ルーンの取り外し", 1, true)
		or string.find(s, "ルーンを取る", 1, true)
	then
		return "DROP_RUNE"
	elseif string.find(low, "set default", 1, true)
		or low == "default"
		or string.find(s, "デフォルト", 1, true)
	then
		return "SET_DEFAULT"
	elseif string.find(low, "sacred journey", 1, true)
		or s == "神聖な旅"
		or string.find(s, "^神聖な旅%s*[%(（]")
	then
		return "SACRED_JOURNEY"
	elseif string.find(low, "gate travel", 1, true)
		or s == "ゲートトラベル"
		or string.find(s, "^ゲートトラベル%s*[%(（]")
	then
		return "GATE_TRAVEL"
	elseif low == "recall" or string.find(low, "^recall%s*[%(（]")
		or s == "リコール" or string.find(s, "^リコール%s*[%(（]")
	then
		if string.find(low, "charge", 1, true) or string.find(s, "チャージ", 1, true) then
			return "RECALL_CHARGE"
		else
			return "RECALL_SPELL"
		end
	end

	return nil
end

-- Check if a top-level GenericGump window is a Runic Atlas
local function IsRunicAtlasWindow(topWin, gumpID, gumpData)
	if not topWin or topWin == "" or not DoesWindowNameExist(topWin) then
		return false
	end
	if string.find(topWin, "LEGACY_Runebook", 1, true)
		or string.find(topWin, "ArtemisRunebook", 1, true)
		or string.find(topWin, "ArtemisRunicAtlas", 1, true)
		or string.find(topWin, "CourseMap", 1, true)
	then
		return false
	end
	local numGumpId = tonumber(gumpID) or 0
	if numGumpId == 89 or numGumpId == 9311 then
		return false
	end
	if GumpsParsing and GumpsParsing.IsPassthroughGump and GumpsParsing.IsPassthroughGump(numGumpId, gumpData) then
		return false
	end
	if numGumpId == 498 then
		return true
	end
	-- BUG-609: O(1) recognition for previously verified EA custom-ID Runic Atlas (works even on Frame 0)
	if numGumpId ~= 0 and GumpsParsing and GumpsParsing.KnownManagedGumpIds and GumpsParsing.KnownManagedGumpIds[numGumpId] == "RunicAtlas" then
		return true
	end
	if GenericGump and GenericGump.GumpsList then
		local listedId = tonumber(GenericGump.GumpsList[topWin]) or 0
		if listedId == 498 or (listedId ~= 0 and GumpsParsing and GumpsParsing.KnownManagedGumpIds and GumpsParsing.KnownManagedGumpIds[listedId] == "RunicAtlas") then
			return true
		end
	end

	-- Custom-shard non-498 Runic Atlas fallback: require >=18 buttons (16 rune gems + management/spell buttons)
	local btnCount = 0
	if GenericGump and GenericGump.ButtonsByWindow and GenericGump.ButtonsByWindow[topWin] then
		btnCount = #GenericGump.ButtonsByWindow[topWin]
	end
	if btnCount == 0 and gumpData and gumpData.Buttons then
		for _ in pairs(gumpData.Buttons) do
			btnCount = btnCount + 1
		end
	end
	if btnCount < 18 then
		return false
	end

	-- BUG-576 (PB-09): Negative cache for unrelated large gumps (Crafting, BOD, VendorSearch, etc.)
	local lblCount = (GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[topWin] and #GenericGump.LabelsByWindow[topWin]) or 0
	RB._NonAtlasCache = RB._NonAtlasCache or {}
	local neg = RB._NonAtlasCache[topWin]
	if neg and neg.btnCount == btnCount and neg.lblCount == lblCount and neg.gumpId == numGumpId then
		return false
	end

	local matchScore = 0
	if gumpData and gumpData.Labels then
		for _, lData in pairs(gumpData.Labels) do
			local tid = type(lData) == "table" and tonumber(lData.tid) or 0
			if tid == 1061632 or tid == 1061837 then
				matchScore = matchScore + 3
			elseif tid == 1011299 or tid == 1011298 or tid == 1011300 or tid == 1077594 or tid == 1077595 or tid == 1165802 or tid == 1165803 then
				matchScore = matchScore + 2
			end
		end
	end

	local hasAnyLabelText = false
	if GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[topWin] then
		for _, tv in ipairs(GenericGump.LabelsByWindow[topWin]) do
			local wn = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			local lw = (wn and GenericGump.ResolveSafeLabelWindow) and GenericGump.ResolveSafeLabelWindow(wn) or nil
			if lw and LabelGetText then
				local okL, rawW = pcall(LabelGetText, lw)
				local txtW = (okL and type(rawW) == "wstring") and CleanWString(rawW) or L""
				if txtW ~= L"" then
					hasAnyLabelText = true
					local act = ClassifyAtlasActionLabel(txtW, nil)
					if act == "RENAME_BOOK" or act == "DROP_RUNE" or act == "MOVE_UP" or act == "MOVE_DOWN" or act == "RENAME_RUNE" or act == "RECALL_SPELL" or act == "RECALL_CHARGE" or act == "SACRED_JOURNEY" then
						matchScore = matchScore + 1
					end
				end
			end
		end
	end

	if matchScore >= 3 then
		RB._NonAtlasCache[topWin] = nil
		if numGumpId ~= 0 and GumpsParsing and GumpsParsing.MarkManagedGump then
			GumpsParsing.MarkManagedGump(numGumpId, "RunicAtlas")
		end
		return true
	end
	-- BUG-609: Only negative-cache once at least one label string has actually populated (never poison on Frame 0)
	if hasAnyLabelText then
		-- Lazy purge of closed windows from negative cache
		for k, _ in pairs(RB._NonAtlasCache) do
			if not DoesWindowNameExist(k) then
				RB._NonAtlasCache[k] = nil
			end
		end
		RB._NonAtlasCache[topWin] = { btnCount = btnCount, lblCount = lblCount, gumpId = numGumpId }
	end
	return false
end
RB.IsRunicAtlasWindow = IsRunicAtlasWindow

-- Discover any active Runic Atlas GenericGump window across GumpData.Gumps AND GenericGump.LabelsByWindow
function RB.FindActiveRunicAtlas()
	-- 1. Check GumpData.Gumps[498] first
	if GumpData and GumpData.Gumps and GumpData.Gumps[498] then
		local gd = GumpData.Gumps[498]
		local w = gd.windowName
		if (not w or w == "" or not DoesWindowNameExist(w)) then
			local rawChild = (gd.Labels and gd.Labels[1] and gd.Labels[1].windowName)
				or (gd.Images and gd.Images[1] and gd.Images[1].windowName)
			if rawChild and rawChild ~= "" and DoesWindowNameExist(rawChild) then
				w = (WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(rawChild)) or rawChild
			end
		elseif WindowUtils and WindowUtils.GetTopmostDialog then
			w = WindowUtils.GetTopmostDialog(w) or w
		end
		if w and w ~= "" and DoesWindowNameExist(w) then
			gd.windowName = w
			return w, 498, gd
		end
	end

	-- 2. Check all entries in GumpData.Gumps (in case the server uses a custom GumpID for Runic Atlas)
	if GumpData and GumpData.Gumps then
		for gId, gd in pairs(GumpData.Gumps) do
			if type(gd) == "table" then
				local w = gd.windowName
				if (not w or w == "" or not DoesWindowNameExist(w)) then
					local rawChild = (gd.Labels and gd.Labels[1] and gd.Labels[1].windowName)
						or (gd.Images and gd.Images[1] and gd.Images[1].windowName)
					if rawChild and rawChild ~= "" and DoesWindowNameExist(rawChild) then
						w = (WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(rawChild)) or rawChild
					end
				elseif WindowUtils and WindowUtils.GetTopmostDialog then
					w = WindowUtils.GetTopmostDialog(w) or w
				end
				if w and w ~= "" and DoesWindowNameExist(w) and IsRunicAtlasWindow(w, gId, gd) then
					gd.windowName = w
					return w, gId, gd
				end
			end
		end
	end

	-- 3. Check GenericGump.LabelsByWindow directly (never default unknown gId to 498!)
	if GenericGump and GenericGump.LabelsByWindow then
		for topWin, _ in pairs(GenericGump.LabelsByWindow) do
			local resolvedWin = (WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(topWin)) or topWin
			if resolvedWin and resolvedWin ~= "" and DoesWindowNameExist(resolvedWin) then
				local gId = (GenericGump.GumpsList and GenericGump.GumpsList[resolvedWin]) or WindowGetId(resolvedWin) or 0
				local gd  = (gId ~= 0 and GumpData and GumpData.Gumps and GumpData.Gumps[gId]) or nil
				if IsRunicAtlasWindow(resolvedWin, gId, gd) then
					return resolvedWin, (gId ~= 0 and gId or 498), gd
				end
			end
		end
	end

	-- 4. Also discover any top-level GenericGump windows from KnownButtonWindows
	if GenericGump and GenericGump.KnownButtonWindows and WindowUtils and WindowUtils.GetTopmostDialog then
		local checkedDialogs = {}
		for btnWin, _ in pairs(GenericGump.KnownButtonWindows) do
			if not DoesWindowNameExist(btnWin) then
				GenericGump.KnownButtonWindows[btnWin] = nil
			else
				local topWin = WindowUtils.GetTopmostDialog(btnWin)
				if topWin and topWin ~= "" and not checkedDialogs[topWin] and DoesWindowNameExist(topWin) then
					checkedDialogs[topWin] = true
					local gId = (GenericGump.GumpsList and GenericGump.GumpsList[topWin]) or WindowGetId(topWin) or 0
					local gd  = (gId ~= 0 and GumpData and GumpData.Gumps and GumpData.Gumps[gId]) or nil
					if IsRunicAtlasWindow(topWin, gId, gd) then
						return topWin, (gId ~= 0 and gId or 498), gd
					end
				end
			end
		end
	end

	return nil, nil, nil
end

local function IsGumpChildVisible(winName)
	if not winName or winName == "" or not DoesWindowNameExist(winName) then
		return false
	end
	if WindowGetShowing then
		local ok, vis = pcall(WindowGetShowing, winName)
		if ok and vis == false then
			return false
		end
	end
	return true
end

function RB.ComputeAtlasSignature(atlasWin)
	if not atlasWin or atlasWin == "" or not DoesWindowNameExist(atlasWin) then
		return ""
	end
	local sigParts = { atlasWin }
	if GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[atlasWin] then
		for _, tv in ipairs(GenericGump.LabelsByWindow[atlasWin]) do
			local wn = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			if wn and DoesWindowNameExist(wn) and IsGumpChildVisible(wn) then
				local lw = DoesWindowNameExist(wn .. "ChildLabel") and (wn .. "ChildLabel") or wn
				local t  = LabelGetText(lw)
				if t and t ~= L"" then
					table.insert(sigParts, Artemis.S(CleanWString(t)))
				end
			end
		end
	end
	if GenericGump and GenericGump.ButtonsByWindow and GenericGump.ButtonsByWindow[atlasWin] then
		local bList = GenericGump.ButtonsByWindow[atlasWin]
		local visBtns = {}
		for _, bw in ipairs(bList) do
			if bw and DoesWindowNameExist(bw) and IsGumpChildVisible(bw) then
				table.insert(visBtns, bw)
			end
		end
		table.insert(sigParts, "B" .. tostring(#visBtns) .. "/" .. tostring(#bList))
		if visBtns[1] then
			local bx1, by1 = GetChildOffset(visBtns[1], atlasWin)
			table.insert(sigParts, string.format("%s@%d,%d", tostring(visBtns[1]), math.floor(bx1), math.floor(by1)))
		end
		if visBtns[#visBtns] then
			local bxN, byN = GetChildOffset(visBtns[#visBtns], atlasWin)
			table.insert(sigParts, string.format("%s@%d,%d", tostring(visBtns[#visBtns]), math.floor(bxN), math.floor(byN)))
		end
	end
	return table.concat(sigParts, "|")
end

function RB.OnRunicAtlasUpdated(gumpID, gumpData, explicitRawWin)
	if GenericGump and GenericGump.FixGarbledLabels then
		pcall(GenericGump.FixGarbledLabels)
	end

	local rawWin = explicitRawWin or (gumpData and gumpData.windowName)
	if rawWin and rawWin ~= "" and WindowUtils and WindowUtils.GetTopmostDialog then
		rawWin = WindowUtils.GetTopmostDialog(rawWin) or rawWin
	end
	if not rawWin or rawWin == "" or not DoesWindowNameExist(rawWin) then
		local foundWin, foundId, foundData = RB.FindActiveRunicAtlas()
		rawWin   = foundWin
		gumpID   = foundId or gumpID
		gumpData = foundData or gumpData
	end
	if not rawWin or rawWin == "" or not DoesWindowNameExist(rawWin) then
		return
	end
	local regGid = tonumber(gumpID)
		or (GenericGump and GenericGump.GumpsList and tonumber(GenericGump.GumpsList[rawWin]))
		or (WindowGetId and tonumber(WindowGetId(rawWin)))
		or 0
	if regGid ~= 0 and GumpsParsing and GumpsParsing.MarkManagedGump then
		GumpsParsing.MarkManagedGump(regGid, "RunicAtlas")
	end

	-- [BUG-091] Stage rawWin off-screen (-5000, -5000) with alpha=0 BEFORE Show so UOSA C++ computes relative child positions invisibly
	RB.StageRawAtlasOffscreen(rawWin)

	local now = (Interface and Interface.TimeSinceLogin) or 0
	local state = RB.AtlasState

	-- BUG-015: Ignore stale rawWin with unchanged signature briefly after clicking page/row/action button
	if state.staleIgnoreUntil and now < state.staleIgnoreUntil and state.staleRawWin and rawWin == state.staleRawWin then
		local curSig = RB.ComputeAtlasSignature(rawWin)
		if curSig == state.staleRawSig then
			if DoesWindowNameExist(state.winName) and WindowGetShowing(state.winName) then
				HideRawGumpWindow(rawWin)
			end
			return
		end
	end
	state.staleRawWin      = nil
	state.staleRawSig      = nil
	state.staleIgnoreUntil = 0

	-- 1. Collect all unique visible labels & buttons in rawWin FIRST and verify C++ layout readiness BEFORE mutating state!
	local function GatherGumpWidgets(requireVisible)
		local lMap   = {}
		local lList  = {}
		local bSeen  = {}
		local bList  = {}
		local bMaxY  = 0

		local function AddLabelCandidate(wName, tid)
			if not wName or wName == "" or wName == rawWin then return end
			local posWin = string.gsub(wName, "ChildLabel$", "")
			if not DoesWindowNameExist(posWin) then
				posWin = wName
			end
			if not DoesWindowNameExist(posWin) or posWin == rawWin then
				return
			end
			if requireVisible and not IsGumpChildVisible(posWin) then
				return
			end
			local lblWin = DoesWindowNameExist(posWin .. "ChildLabel") and (posWin .. "ChildLabel") or wName
			if not DoesWindowNameExist(lblWin) or lblWin == rawWin then
				return
			end

			local existing = lMap[posWin]
			if existing then
				if tid and not existing.tid then
					existing.tid = tid
				end
				return
			end

			local lx, ly   = GetChildOffset(posWin, rawWin)
			local rawTxt   = LabelGetText(lblWin) or L""
			local cleanTxt = CleanWString(rawTxt)
			local r, g, b  = 45, 25, 10
			if LabelGetTextColor then
				local ok, cr, cg, cb = pcall(LabelGetTextColor, lblWin)
				if ok and cr then
					r, g, b = cr, cg, cb
				end
			end

			local entry = {
				posWin = posWin,
				lblWin = lblWin,
				x      = lx,
				y      = ly,
				textW  = cleanTxt,
				r      = r,
				g      = g,
				b      = b,
				tid    = tid,
				paired = false,
			}
			lMap[posWin] = entry
			table.insert(lList, entry)
		end

		if GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[rawWin] then
			for idx, tv in ipairs(GenericGump.LabelsByWindow[rawWin]) do
				local wn     = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
				local lEntry = gumpData and gumpData.Labels and gumpData.Labels[idx]
				local tid    = (type(lEntry) == "table" and lEntry.tid) or nil
				if wn and wn ~= rawWin then
					AddLabelCandidate(wn, tid)
				end
			end
		end
		if GenericGump and GenericGump.KnownLabelWindows and WindowUtils and WindowUtils.GetTopmostDialog then
			for lblWin, _ in pairs(GenericGump.KnownLabelWindows) do
				if not DoesWindowNameExist(lblWin) then
					GenericGump.KnownLabelWindows[lblWin] = nil
				elseif WindowUtils.GetTopmostDialog(lblWin) == rawWin then
					AddLabelCandidate(lblWin, nil)
				end
			end
		end
		if gumpData and gumpData.Labels then
			for _, lData in pairs(gumpData.Labels) do
				if type(lData) == "table" and lData.windowName and lData.windowName ~= rawWin then
					AddLabelCandidate(lData.windowName, lData.tid)
				end
			end
		end

		local function AddButtonCandidate(bWin)
			if not bWin or bWin == "" or bWin == rawWin or bSeen[bWin] or not DoesWindowNameExist(bWin) then
				return
			end
			if requireVisible and not IsGumpChildVisible(bWin) then
				return
			end
			bSeen[bWin] = true
			local bx, by = GetChildOffset(bWin, rawWin)
			if by > bMaxY then
				bMaxY = by
			end
			table.insert(bList, {
				btnWin = bWin,
				x      = bx,
				y      = by,
			})
		end

		if GenericGump and GenericGump.ButtonsByWindow and GenericGump.ButtonsByWindow[rawWin] then
			for _, bWin in ipairs(GenericGump.ButtonsByWindow[rawWin]) do
				if type(bWin) == "string" then
					AddButtonCandidate(bWin)
				end
			end
		end
		if GenericGump and GenericGump.KnownButtonWindows and WindowUtils and WindowUtils.GetTopmostDialog then
			for bWin, _ in pairs(GenericGump.KnownButtonWindows) do
				if not DoesWindowNameExist(bWin) then
					GenericGump.KnownButtonWindows[bWin] = nil
				elseif WindowUtils.GetTopmostDialog(bWin) == rawWin then
					AddButtonCandidate(bWin)
				end
			end
		end
		if gumpData and gumpData.Buttons then
			for _, bWin in pairs(gumpData.Buttons) do
				if type(bWin) == "string" then
					AddButtonCandidate(bWin)
				end
			end
		end

		return lList, bList, bMaxY
	end

	local labelList, btnList, maxBtnY = GatherGumpWidgets(true)
	if #btnList == 0 then
		labelList, btnList, maxBtnY = GatherGumpWidgets(false)
	end

	-- PRE-LAYOUT GUARD:
	-- On Frame 0 (inside GumpsParsing.MainParsingCheck before ShowHide/C++ layout pass), GenericGumpItem
	-- children still report (x=0, y=0). Do NOT move rawWin off-screen or overwrite state/signature yet —
	-- let C++ complete layout on this frame (invisible at alpha=0) and parse cleanly on the next FastTick!
	if #btnList == 0 or maxBtnY < 44 then
		state.lastSignature = ""
		return
	end

	-- Close any open Runebook window so Runebook and Runic Atlas never overlap or collide
	if RB.RunebookState and not RB.RunebookState.waitingForTextEntry then
		local rbShown = (RB.RunebookState.winName and DoesWindowNameExist(RB.RunebookState.winName) and WindowGetShowing(RB.RunebookState.winName))
			or (RB.RunebookState.rawWindowName and DoesWindowNameExist(RB.RunebookState.rawWindowName))
		if rbShown then
			RB.CloseBook(RB.RunebookState)
		end
	end

	-- Detect if the user just double-clicked a DIFFERENT Runic Atlas item!
	local recentUsedAtlas = ((now - (RB.LastUsedAtlasTime or -999)) <= 4.5) and SafeToNumber(RB.LastUsedAtlasId, 0) or 0
	local recentUsedAny   = ((now - (RB.LastUsedItemTime or -999)) <= 4.5) and SafeToNumber(RB.LastUsedItemId, 0) or 0
	local switchedToNewBook = (recentUsedAtlas > 0 and recentUsedAtlas ~= SafeToNumber(state.bookObjectId, 0))
		or (recentUsedAtlas <= 0 and recentUsedAny > 0 and not RB.IsIncompatibleBookItemId(recentUsedAny, true) and recentUsedAny ~= SafeToNumber(state.bookObjectId, 0))
	if switchedToNewBook then
		state.bookObjectId         = (recentUsedAtlas > 0) and recentUsedAtlas or recentUsedAny
		state.pageSpread           = 1
		state.selectedSlot         = nil
		state.selectingSlot        = nil
		state.serverSelectedSlot   = nil
		state.waitingForSelectSync = false
		state.waitingForPageSync   = false
		state.expectRefreshUntil   = 0
		state.selFacetByName       = {}
	end

	local isRefreshCycle = (not switchedToNewBook)
		and (state.waitingForTextEntry or state.pendingReopen ~= nil or state.waitingForSelectSync or state.waitingForPageSync or now < (state.expectRefreshUntil or 0))

	if not isRefreshCycle then
		state.selectingSlot      = nil
		state.serverSelectedSlot = nil
	end

	state.rawWindowName       = rawWin
	state.gumpID              = gumpID or 498
	state.pendingReopen       = nil
	state.waitingForTextEntry = false
	state.waitingForPageSync  = false
	state.expectRefreshUntil  = 0

	-- BUG-240: During a same-book refresh cycle (slot select / page turn), keep existing bookObjectId
	-- even if RB.IsBookItemId(state.bookObjectId, true) is false (locked-down house atlas / uncached sub-bag atlas)!
	local keepExistingRefreshId = isRefreshCycle and (SafeToNumber(state.bookObjectId, 0) > 0)
	if not keepExistingRefreshId and (not isRefreshCycle or not state.bookObjectId or state.bookObjectId <= 0 or not RB.IsBookItemId(state.bookObjectId, true)) then
		if not isRefreshCycle then
			state.bookObjectId = 0
		end
		local noActiveId = (not state.bookObjectId or state.bookObjectId <= 0)
		local freshCandidates = {
			(gumpData and SafeToNumber(gumpData.objectID, 0)) or 0,
			recentUsedAtlas,
			-- Only fall back to hover / Interface.LastItem candidates if we don't already have an active open Atlas ID,
			-- so moving the mouse over another Atlas or clicking another item never hijacks the open book's ID!
			noActiveId and SafeToNumber(RB.LastHoveredAtlasId, 0) or 0,
			noActiveId and (Interface and SafeToNumber(Interface.LastItem, 0) or 0) or 0,
			noActiveId and ((WindowData and WindowData.ItemProperties and SafeToNumber(WindowData.ItemProperties.CurrentHover, 0)) or 0) or 0,
			noActiveId and SafeToNumber(RB.LastHoveredItemId, 0) or 0,
		}
		for _, cand in ipairs(freshCandidates) do
			if cand and cand > 0 and RB.IsBookItemId(cand, true) then
				state.bookObjectId = cand
				break
			end
		end
		if not state.bookObjectId or state.bookObjectId <= 0 then
			RB.ResolveBookObjectId(state)
		end
	end
	state.bookId = state.bookObjectId

	-- Pre-scan labels for the Sextant coordinate line (or "Nowhere" placeholder) so upper 16 rune rows
	-- and lower action buttons are separated cleanly even when a page has < 8 runes in a column!
	local preCoordsW = L""
	local coordLblY  = nil
	for _, lbl in ipairs(labelList) do
		if lbl.textW ~= L"" then
			local isCoord, isNowhere = IsSextantCoordLabelW(lbl.textW)
			if isCoord then
				preCoordsW   = lbl.textW
				lbl.isCoords = true
				if lbl.y and lbl.y > 0 then
					coordLblY = lbl.y
				end
				break
			elseif isNowhere and not coordLblY then
				if preCoordsW == L"" then
					preCoordsW = lbl.textW
				end
				lbl.isCoords = true
				if lbl.y and lbl.y > 0 then
					coordLblY = lbl.y
				end
			end
		end
	end
	local splitY = (coordLblY and coordLblY > 80) and (coordLblY - 6) or 192

	-- Compute dynamic horizontal spine midpoint (midX) across all body buttons (y = 44..340)
	local midX = 195
	local minBodyX, maxBodyX = 9999, 0
	for _, b in ipairs(btnList) do
		if b.y >= 44 and b.y <= 340 then
			if b.x < minBodyX then minBodyX = b.x end
			if b.x > maxBodyX then maxBodyX = b.x end
		end
	end
	if maxBodyX > minBodyX + 80 then
		midX = math.max(150, math.min(210, (minBodyX + maxBodyX) * 0.5))
	end

	-- 3. Separate Header Buttons (y < 44) from Left/Right Body Buttons (y >= 44)
	local actionButtons = {}
	local leftBodyBtns  = {}
	local rightBodyBtns = {}

	local function FindClosestRowLabel(bx, by, maxDx)
		local best      = nil
		local bestScore = 99999
		local isRightCol = (bx >= midX)
		for _, lbl in ipairs(labelList) do
			if not lbl.paired and not lbl.isCoords and ((lbl.x >= midX) == isRightCol) then
				local dy = math.abs(lbl.y - by)
				local dx = lbl.x - bx
				if dy <= 16 and dx >= -8 and dx <= (maxDx or 75) then
					local score = dy * 10 + math.abs(dx)
					if score < bestScore then
						bestScore = score
						best = lbl
					end
				end
			end
		end
		return best
	end

	local headerBtns = {}
	for _, b in ipairs(btnList) do
		if b.y < 44 then
			table.insert(headerBtns, b)
		else
			if b.x < midX then
				table.insert(leftBodyBtns, b)
			else
				table.insert(rightBodyBtns, b)
			end
		end
	end

	-- R-01-99: Match RENAME_BOOK from the label side first without a <235 cap (server places Rename Book at x ~ 240..265).
	-- Keep b.x >= 50 so top-left PREV_PAGE is protected; dy<=18 and dx in [-16, 75] prevents stealing far-right NEXT_PAGE.
	local usedHeaderBtns = {}
	for _, lbl in ipairs(labelList) do
		if not lbl.paired and not lbl.isCoords and lbl.y < 52 then
			local actKey = ClassifyAtlasActionLabel(lbl.textW, lbl.tid)
			if actKey == "RENAME_BOOK" then
				local bestBtn   = nil
				local bestScore = 99999
				for _, b in ipairs(headerBtns) do
					if not usedHeaderBtns[b.btnWin] and b.x >= 50 then
						local dy = math.abs(lbl.y - b.y)
						local dx = lbl.x - b.x
						if dy <= 18 and dx >= -16 and dx <= 75 then
							local score = dy * 10 + math.abs(dx)
							if score < bestScore then
								bestScore = score
								bestBtn   = b
							end
						end
					end
				end
				if bestBtn then
					lbl.paired = true
					actionButtons["RENAME_BOOK"]   = bestBtn.btnWin
					usedHeaderBtns[bestBtn.btnWin] = true
				end
				break
			end
		end
	end

	-- R-01-99: Select leftmost PREV_PAGE and rightmost NEXT_PAGE from remaining header buttons (never blindly overwrite!)
	local rawW = 0
	if rawWin and DoesWindowNameExist(rawWin) and WindowGetDimensions then
		local rw = WindowGetDimensions(rawWin)
		rawW = tonumber(rw) or 0
	end
	local nextMinX = actionButtons["RENAME_BOOK"]
		and math.max(235, maxBodyX + 25)
		or math.max(280, maxBodyX + 55, (rawW >= 320) and (rawW - 115) or 0)

	local bestPrevBtn, bestPrevX = nil, 99999
	local bestNextBtn, bestNextX = nil, -99999
	for _, b in ipairs(headerBtns) do
		if not usedHeaderBtns[b.btnWin] then
			if b.x >= 0 and b.x <= 85 and b.x < bestPrevX then
				bestPrevX   = b.x
				bestPrevBtn = b
			elseif b.x >= nextMinX and b.x > bestNextX then
				bestNextX   = b.x
				bestNextBtn = b
			end
		end
	end
	if bestPrevBtn then
		actionButtons["PREV_PAGE"]       = bestPrevBtn.btnWin
		usedHeaderBtns[bestPrevBtn.btnWin] = true
	end
	if bestNextBtn then
		actionButtons["NEXT_PAGE"]       = bestNextBtn.btnWin
		usedHeaderBtns[bestNextBtn.btnWin] = true
	end
	if not actionButtons["RENAME_BOOK"] then
		for _, b in ipairs(headerBtns) do
			if not usedHeaderBtns[b.btnWin] and b.x > 85 and b.x < nextMinX then
				actionButtons["RENAME_BOOK"] = b.btnWin
				usedHeaderBtns[b.btnWin]     = true
				break
			end
		end
	end

	table.sort(leftBodyBtns, function(a, b) return a.y < b.y end)
	table.sort(rightBodyBtns, function(a, b) return a.y < b.y end)

	local leftRuneBtns    = {}
	local leftActionBtns  = {}
	local rightRuneBtns   = {}
	local rightActionBtns = {}

	-- Split Upper Rune Buttons (y < splitY & non-action label) from Bottom Action Buttons (y >= splitY or bottom action label)
	for _, b in ipairs(leftBodyBtns) do
		local probeLbl = FindClosestRowLabel(b.x, b.y, 82)
		local probeAct = probeLbl and ClassifyAtlasActionLabel(probeLbl.textW, probeLbl.tid) or nil
		if b.y >= splitY or (b.y >= 184 and probeAct ~= nil) or #leftRuneBtns >= 8 then
			table.insert(leftActionBtns, b)
		else
			table.insert(leftRuneBtns, b)
		end
	end

	for _, b in ipairs(rightBodyBtns) do
		local probeLbl = FindClosestRowLabel(b.x, b.y, 82)
		local probeAct = probeLbl and ClassifyAtlasActionLabel(probeLbl.textW, probeLbl.tid) or nil
		if b.y >= splitY or (b.y >= 184 and probeAct ~= nil) or #rightRuneBtns >= 8 then
			table.insert(rightActionBtns, b)
		else
			table.insert(rightRuneBtns, b)
		end
	end

	-- Pair Left Bottom Action Buttons (Fallback: 1=SET_DEFAULT, 2=DROP_RUNE, 3=RENAME_RUNE)
	local leftFallbackOrder = { "SET_DEFAULT", "DROP_RUNE", "RENAME_RUNE" }
	for idx, b in ipairs(leftActionBtns) do
		local lbl    = FindClosestRowLabel(b.x, b.y, 85)
		local actKey = lbl and ClassifyAtlasActionLabel(lbl.textW, lbl.tid) or nil
		if lbl then lbl.paired = true end
		if not actKey then
			actKey = leftFallbackOrder[idx]
		end
		if actKey then
			actionButtons[actKey] = b.btnWin
		end
	end

	-- Pair Right Bottom Action Buttons (Fallback: 1=MOVE_UP, 2=MOVE_DOWN, then match spells by label)
	for idx, b in ipairs(rightActionBtns) do
		local lbl    = FindClosestRowLabel(b.x, b.y, 85)
		local actKey = lbl and ClassifyAtlasActionLabel(lbl.textW, lbl.tid) or nil
		if lbl then lbl.paired = true end
		if not actKey then
			if idx == 1 then
				actKey = "MOVE_UP"
			elseif idx == 2 then
				actKey = "MOVE_DOWN"
			end
		end
		if actKey then
			actionButtons[actKey] = b.btnWin
		end
	end

	-- Only infer pageSpread from missing PREV_PAGE/NEXT_PAGE if one of them is actually absent;
	-- BUG-240: Preserve pageSpread == 2 on 2-page atlases (PREV_PAGE present, NEXT_PAGE absent after 1->2 advance).
	if not actionButtons["PREV_PAGE"] and actionButtons["NEXT_PAGE"] then
		state.pageSpread = 1
	elseif actionButtons["PREV_PAGE"] and not actionButtons["NEXT_PAGE"] then
		if not state.pageSpread or state.pageSpread <= 1 then
			state.pageSpread = 3
		end
	elseif not state.pageSpread or state.pageSpread < 1 or state.pageSpread > 3 then
		state.pageSpread = 1
	end

	-- Pair the 16 Rune Buttons (1..8 Left, 9..16 Right) with their Labels
	state.slotFacetCache = state.slotFacetCache or {}
	local spreadKeyPrefix = tostring(state.bookObjectId or 0) .. ":" .. tostring(state.pageSpread or 1) .. ":"
	local highlightedSlot = nil
	local slots = {}
	for i = 1, 16 do
		local b = (i <= 8) and leftRuneBtns[i] or rightRuneBtns[i - 8]
		if b then
			local lbl = FindClosestRowLabel(b.x, b.y, 80)
			if lbl then
				lbl.paired = true
			end
			local nameW   = (lbl and lbl.textW) or L""
			local isEmpty = IsEmptyRuneLabelW(nameW, lbl and lbl.tid)
				or (lbl ~= nil and ClassifyAtlasActionLabel(nameW, lbl.tid) ~= nil)
			if isEmpty then
				slots[i] = {
					index               = i,
					btnWin              = nil,
					nameW               = L"Empty",
					isEmpty             = true,
					facet               = RB.FacetPalette.unknown,
					isSelectedHighlight = false,
				}
			else
				local isSelHi = (lbl ~= nil and IsAtlasSelectedHighlightRGB(lbl.r, lbl.g, lbl.b))
				if isSelHi and not highlightedSlot then
					highlightedSlot = i
				end
				local nameStr = Artemis.S(nameW)
				local cKey    = spreadKeyPrefix .. tostring(i) .. ":" .. nameStr
				local facet   = lbl and GetFacetFromAtlasRGB(lbl.r, lbl.g, lbl.b) or nil
				if facet then
					state.slotFacetCache[cKey] = facet
					state.selFacetByName = state.selFacetByName or {}
					if nameStr ~= "" then
						state.selFacetByName[nameStr] = facet
					end
				elseif isSelHi and state.slotFacetCache[cKey] then
					facet = state.slotFacetCache[cKey]
				end
				facet = facet or RB.FacetPalette.unknown
				slots[i] = {
					index               = i,
					btnWin              = b.btnWin,
					nameW               = nameW,
					isEmpty             = false,
					facet               = facet,
					rawR                = lbl and lbl.r or nil,
					rawG                = lbl and lbl.g or nil,
					rawB                = lbl and lbl.b or nil,
					isSelectedHighlight = isSelHi,
				}
			end
		else
			slots[i] = {
				index               = i,
				btnWin              = nil,
				nameW               = L"Empty",
				isEmpty             = true,
				facet               = RB.FacetPalette.unknown,
				isSelectedHighlight = false,
			}
		end
	end

	-- Collect Unpaired Labels (Charges at top-left, Coords at mid-left, Selected Rune Name at bottom-left)
	local lastLeftRuneY = (#leftRuneBtns > 0) and leftRuneBtns[#leftRuneBtns].y or 180
	local firstLeftActY = (#leftActionBtns > 0) and leftActionBtns[1].y or 215
	local lastLeftActY  = (#leftActionBtns > 0) and leftActionBtns[#leftActionBtns].y or 275

	local headerLabels = {}
	local coordsW      = preCoordsW
	local selNameLbl   = nil

	for _, lbl in ipairs(labelList) do
		if not lbl.paired and lbl.textW ~= L"" then
			if lbl.y < 44 and lbl.x < midX and not lbl.isCoords then
				table.insert(headerLabels, lbl)
			elseif coordsW == L""
				and lbl.x < midX
				and lbl.y > (lastLeftRuneY + 4)
				and lbl.y < (firstLeftActY - 4)
				and not IsEmptyRuneLabelW(lbl.textW, lbl.tid)
				and ClassifyAtlasActionLabel(lbl.textW, lbl.tid) == nil
			then
				local isC, _ = IsSextantCoordLabelW(lbl.textW)
				if isC then
					coordsW = lbl.textW
				end
			elseif lbl.x < midX
				and lbl.y > math.max(splitY + 18, lastLeftActY + 6)
				and not lbl.isCoords
				and not IsEmptyRuneLabelW(lbl.textW, lbl.tid)
				and ClassifyAtlasActionLabel(lbl.textW, lbl.tid) == nil
			then
				selNameLbl = lbl
			end
		end
	end

	table.sort(headerLabels, function(a, b) return a.x < b.x end)
	local chargesParts = {}
	for _, hl in ipairs(headerLabels) do
		table.insert(chargesParts, Artemis.S(hl.textW))
	end
	local rawHeaderStr = table.concat(chargesParts, " ")
	local curChg, maxChg = string.match(rawHeaderStr, "(%d+)%s*/%s*(%d+)")
	local chargesText
	if curChg and maxChg then
		chargesText = string.format("残り: %s / %s", curChg, maxChg)
	elseif rawHeaderStr ~= "" then
		chargesText = rawHeaderStr
	else
		chargesText = "残り: -- / --"
	end

	local serverSelNameW = (selNameLbl and not IsEmptyRuneLabelW(selNameLbl.textW, selNameLbl.tid)) and selNameLbl.textW or L""
	local serverSelFacet = selNameLbl and GetFacetFromAtlasRGB(selNameLbl.r, selNameLbl.g, selNameLbl.b) or nil

	-- BUG-035: Fail-Closed serverSelectedSlot confirmation (never guess on empty label or cross-page duplicate)
	state.serverSelectedByHighlight = (highlightedSlot ~= nil)
	if highlightedSlot then
		state.serverSelectedSlot = highlightedSlot
		state.selectingSlot      = nil
		if not state.selectedSlot then
			state.selectedSlot = highlightedSlot
		end
	elseif state.waitingForSelectSync and state.selectingSlot then
		local candIdx  = state.selectingSlot
		state.selectingSlot = nil
		local candSlot = slots[candIdx]
		if candSlot and not candSlot.isEmpty and serverSelNameW ~= L"" and candSlot.nameW == serverSelNameW then
			state.serverSelectedSlot = candIdx
		end
	end

	if serverSelNameW ~= L"" then
		local matchCount = 0
		local firstMatch = nil
		for i = 1, 16 do
			if slots[i] and not slots[i].isEmpty and slots[i].nameW == serverSelNameW then
				matchCount = matchCount + 1
				if not firstMatch then
					firstMatch = i
				end
			end
		end
		if not state.selectedSlot and firstMatch then
			state.selectedSlot = firstMatch
		end
		-- BUG-244: Preserve serverSelectedSlot across 2nd-frame GumpsParsing re-parses when serverSelNameW uniquely matches
		if not state.serverSelectedSlot then
			if matchCount == 1 and firstMatch then
				state.serverSelectedSlot = firstMatch
			elseif matchCount > 1 and state.selectedSlot and slots[state.selectedSlot]
				and not slots[state.selectedSlot].isEmpty and slots[state.selectedSlot].nameW == serverSelNameW then
				state.serverSelectedSlot = state.selectedSlot
			end
		end
	end

	if state.serverSelectedSlot and slots[state.serverSelectedSlot] and slots[state.serverSelectedSlot].facet == RB.FacetPalette.unknown and serverSelFacet then
		slots[state.serverSelectedSlot].facet = serverSelFacet
	elseif not serverSelFacet then
		if state.serverSelectedSlot and slots[state.serverSelectedSlot] and slots[state.serverSelectedSlot].facet and slots[state.serverSelectedSlot].facet ~= RB.FacetPalette.unknown then
			serverSelFacet = slots[state.serverSelectedSlot].facet
		elseif serverSelNameW ~= L"" and state.selFacetByName then
			serverSelFacet = state.selFacetByName[Artemis.S(serverSelNameW)]
		end
	end

	state.bookId              = state.bookObjectId
	state.slots               = slots
	state.actionButtons       = actionButtons
	state.chargesText         = chargesText
	state.coordsText          = Artemis.S(coordsW)
	state.serverSelNameW      = serverSelNameW
	state.serverSelFacetColor = serverSelFacet and serverSelFacet.text or nil
	state.facetText           = (serverSelFacet and serverSelFacet.name) or ""
	state.updateSeq           = (state.updateSeq or 0) + 1

	if state.serverSelectedSlot and state.slots[state.serverSelectedSlot] and not state.slots[state.serverSelectedSlot].isEmpty then
		state.slots[state.serverSelectedSlot].coordsW = coordsW
	elseif state.selectedSlot and state.slots[state.selectedSlot] and not state.slots[state.selectedSlot].isEmpty and serverSelNameW == state.slots[state.selectedSlot].nameW then
		state.slots[state.selectedSlot].coordsW = coordsW
	end

	local isSilent = IsSilentBookSuppressed(state)
	if not isSilent then
		RB.RenderBookWindow(state)
	elseif DoesWindowNameExist(state.winName) then
		WindowSetShowing(state.winName, false)
	end
	if isSilent or (DoesWindowNameExist(state.winName) and WindowGetShowing(state.winName)) then
		HideRawGumpWindow(rawWin, gumpID)
	end
	-- BUG-035: Compute signature AFTER HideRawGumpWindow so staleRawSig matches OnFastTick 100%
	state.lastSignature = RB.ComputeAtlasSignature(rawWin)
	if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnAtlasStateUpdated then
		pcall(Artemis.TreasureHuntNavi.OnAtlasStateUpdated, state)
	end
end

----------------------------------------------------------------
-- 3. User Interaction Handlers (Row Click, Page Turn, Actions)
----------------------------------------------------------------
function RB.OnRuneRowClicked(state, slotIndex, forcePress)
	local slot = state.slots and state.slots[slotIndex]
	if not slot or slot.isEmpty then
		return
	end

	state.selectedSlot = slotIndex

	if state.isAtlas then
		RB.RenderBookWindow(state)
		if state.rawWindowName and DoesWindowNameExist(state.rawWindowName) then
			if not forcePress and state.serverSelectedSlot == slotIndex then
				return
			end
			if slot.btnWin and DoesWindowNameExist(slot.btnWin) then
				local rawWin = state.rawWindowName
				local nowClk = (Interface and Interface.TimeSinceLogin) or 0
				state.staleRawWin          = rawWin
				state.staleRawSig          = (state.lastSignature and state.lastSignature ~= "") and state.lastSignature or RB.ComputeAtlasSignature(rawWin)
				state.staleIgnoreUntil     = nowClk + 1.25
				state.selectingSlot        = slotIndex
				state.serverSelectedSlot   = nil
				state.expectRefreshUntil   = nowClk + 2.5
				state.waitingForSelectSync = true
				state.rawWindowName        = nil
				state.lastSignature        = ""
				PressRawGumpButton(rawWin, slot.btnWin)
				return
			end
		elseif state.waitingForSelectSync and state.selectingSlot == slotIndex then
			return
		end
		state.selectingSlot        = slotIndex
		state.serverSelectedSlot   = nil
		state.queuedSelectAfterReopen = slotIndex
		RB.ScheduleBookReopen(state, 0.35)
		RB.TryUseBookItem(state, false)
	else
		if state.rawWindowName and DoesWindowNameExist(state.rawWindowName) and LegacyRunebook then
			LegacyRunebook.selectRuneType[state.rawWindowName] = slotIndex
			LegacyRunebook.CurrentSelection = slotIndex
		elseif not state.rawWindowName or not DoesWindowNameExist(state.rawWindowName) then
			RB.ScheduleBookReopen(state, 0.35)
			RB.TryUseBookItem(state, false)
		end
		RB.RenderBookWindow(state)
	end
end

function RB.OnRuneRowDoubleClicked(state, slotIndex)
	local slot = state.slots and state.slots[slotIndex]
	if not slot or slot.isEmpty then
		return
	end

	state.selectedSlot = slotIndex
	local travelKey = RB.GetDefaultTravelAction(state)
	local now = (Interface and Interface.TimeSinceLogin) or 0

	if state.isAtlas then
		if state.rawWindowName and DoesWindowNameExist(state.rawWindowName) and state.serverSelectedSlot == slotIndex then
			RB.RenderBookWindow(state)
			RB.OnActionClicked(state, travelKey)
			return
		end

		if state.waitingForSelectSync and state.selectingSlot == slotIndex then
			state.pendingActionKey   = travelKey
			state.expectRefreshUntil = math.max(state.expectRefreshUntil or 0, now + 2.5)
			RB.RenderBookWindow(state)
			return
		end

		if slot.btnWin and DoesWindowNameExist(slot.btnWin) and state.rawWindowName and DoesWindowNameExist(state.rawWindowName) then
			local rawWin = state.rawWindowName
			state.staleRawWin          = rawWin
			state.staleRawSig          = (state.lastSignature and state.lastSignature ~= "") and state.lastSignature or RB.ComputeAtlasSignature(rawWin)
			state.staleIgnoreUntil     = now + 1.25
			state.selectingSlot        = slotIndex
			state.serverSelectedSlot   = nil
			state.pendingActionKey     = travelKey
			state.waitingForSelectSync = true
			state.expectRefreshUntil   = now + 2.5
			state.rawWindowName        = nil
			state.lastSignature        = ""
			RB.RenderBookWindow(state)
			PressRawGumpButton(rawWin, slot.btnWin)
		else
			state.selectingSlot           = slotIndex
			state.serverSelectedSlot      = nil
			state.queuedSelectAfterReopen = slotIndex
			state.queuedActionAfterReopen = travelKey
			RB.RenderBookWindow(state)
			RB.ScheduleBookReopen(state, 0.35)
			RB.TryUseBookItem(state, false)
		end
	else
		if not RB.IsTravelActionUsable(state, travelKey) then
			RB.RenderBookWindow(state)
			return
		end
		if state.rawWindowName and DoesWindowNameExist(state.rawWindowName) and LegacyRunebook then
			LegacyRunebook.selectRuneType[state.rawWindowName] = slotIndex
			LegacyRunebook.CurrentSelection = slotIndex
		end
		RB.OnActionClicked(state, travelKey)
	end
end

function RB.OnPageButtonClicked(state, pageActionKey)
	if not state.isAtlas then
		return
	end
	local btnWin = state.actionButtons and state.actionButtons[pageActionKey]
	if not state.rawWindowName or not DoesWindowNameExist(state.rawWindowName) or not btnWin or not DoesWindowNameExist(btnWin) then
		state.queuedPageAfterReopen = pageActionKey
		RB.ScheduleBookReopen(state, 0.35)
		RB.TryUseBookItem(state, false)
		return
	end

	if pageActionKey == "PREV_PAGE" then
		local cur = state.pageSpread or 1
		state.pageSpread = (cur > 1) and (cur - 1) or 3
	elseif pageActionKey == "NEXT_PAGE" then
		local cur = state.pageSpread or 1
		state.pageSpread = (cur < 3) and (cur + 1) or 1
	end
	local rawWin = state.rawWindowName
	local nowClk = (Interface and Interface.TimeSinceLogin) or 0
	state.staleRawWin          = rawWin
	state.staleRawSig          = (state.lastSignature and state.lastSignature ~= "") and state.lastSignature or RB.ComputeAtlasSignature(rawWin)
	state.staleIgnoreUntil     = nowClk + 1.25
	state.selectedSlot         = nil
	state.selectingSlot        = nil
	state.serverSelectedSlot   = nil
	state.pendingActionKey     = nil
	state.waitingForSelectSync = false
	state.waitingForPageSync   = true
	state.expectRefreshUntil   = nowClk + 2.5
	state.rawWindowName        = nil
	state.lastSignature        = ""

	PressRawGumpButton(rawWin, btnWin)
end

function RB.OnActionClicked(state, actKey)
	local now = (Interface and Interface.TimeSinceLogin) or 0
	state.lastActionKey = actKey

	if state.isAtlas then
		if not state.rawWindowName or not DoesWindowNameExist(state.rawWindowName) then
			state.queuedActionAfterReopen = actKey
			RB.ScheduleBookReopen(state, 0.35)
			RB.TryUseBookItem(state, false)
			return
		end
		local btnWin = state.actionButtons and state.actionButtons[actKey]
		if not btnWin or not DoesWindowNameExist(btnWin) then
			return
		end

		if GameData and GameData.UseRequests then
			if actKey == "RECALL_SPELL" or actKey == "RECALL_CHARGE" then
				GameData.UseRequests.UseSpellcast = 32
				if Interface and Interface.SpellUseRequest then pcall(Interface.SpellUseRequest) end
			elseif actKey == "GATE_TRAVEL" then
				GameData.UseRequests.UseSpellcast = 52
				if Interface and Interface.SpellUseRequest then pcall(Interface.SpellUseRequest) end
			elseif actKey == "SACRED_JOURNEY" then
				GameData.UseRequests.UseSpellcast = 210
				if Interface and Interface.SpellUseRequest then pcall(Interface.SpellUseRequest) end
			end
		end

		if actKey == "RENAME_BOOK" or actKey == "RENAME_RUNE" then
			state.waitingForTextEntry = true
			state.expectRefreshUntil  = now + 15.0
		elseif actKey == "MOVE_UP" or actKey == "MOVE_DOWN" or actKey == "SET_DEFAULT" then
			state.expectRefreshUntil = now + 3.5
			if actKey == "MOVE_UP" and state.selectedSlot and state.selectedSlot > 1 then
				state.selectedSlot       = state.selectedSlot - 1
				state.serverSelectedSlot = state.selectedSlot
			elseif actKey == "MOVE_DOWN" and state.selectedSlot and state.selectedSlot < 16 then
				state.selectedSlot       = state.selectedSlot + 1
				state.serverSelectedSlot = state.selectedSlot
			elseif actKey == "SET_DEFAULT" then
				RB.ScheduleBookReopen(state, 0.45)
			end
		else
			state.expectRefreshUntil = 0
		end

		local rawWin = state.rawWindowName
		state.staleRawWin      = rawWin
		state.staleRawSig      = (state.lastSignature and state.lastSignature ~= "") and state.lastSignature or RB.ComputeAtlasSignature(rawWin)
		state.staleIgnoreUntil = now + 1.25
		state.rawWindowName    = nil
		state.lastSignature    = ""
		PressRawGumpButton(rawWin, btnWin)

		if actKey == "RECALL_SPELL" or actKey == "RECALL_CHARGE" or actKey == "GATE_TRAVEL" or actKey == "SACRED_JOURNEY" or actKey == "DROP_RUNE" then
			state.selectingSlot      = nil
			state.serverSelectedSlot = nil
			WindowSetShowing(state.winName, false)
		end
	else
		local sel = state.selectedSlot
		if actKey ~= "RENAME_BOOK" then
			if not sel or not state.slots[sel] or state.slots[sel].isEmpty then
				return
			end
		end

		if (actKey == "RECALL_SPELL" or actKey == "RECALL_CHARGE" or actKey == "GATE_TRAVEL" or actKey == "SACRED_JOURNEY")
			and not RB.IsTravelActionUsable(state, actKey)
		then
			return
		end

		local rbData = state.rbData
		if not rbData or not state.rawWindowName or not DoesWindowNameExist(state.rawWindowName) then
			state.queuedActionAfterReopen = actKey
			RB.ScheduleBookReopen(state, 0.35)
			RB.TryUseBookItem(state, false)
			return
		end

		if actKey ~= "RENAME_BOOK" then
			LegacyRunebook.selectRuneType[rbData.windowName] = sel
			LegacyRunebook.CurrentSelection = sel
		end

		local mapToLegacyNum = {
			RENAME_BOOK    = 1,
			DROP_RUNE      = 2,
			RECALL_CHARGE  = 3,
			RECALL_SPELL   = 4,
			GATE_TRAVEL    = 5,
			SACRED_JOURNEY = 6,
			SET_DEFAULT    = 7,
			RENAME_RUNE    = 8,
			MOVE_UP        = 9,
			MOVE_DOWN      = 10,
		}
		local btnNum = mapToLegacyNum[actKey]
		if not btnNum then
			return
		end

		if actKey == "DROP_RUNE" and UO_StandardDialog and UO_StandardDialog.CreateDialog then
			local okayButton = {
				textTid  = UO_StandardDialog.TID_OKAY,
				callback = function()
					state.expectRefreshUntil = 0
					state.rawWindowName      = nil
					LegacyRunebook.SendServerButtonInfo(btnNum, rbData)
					WindowSetShowing(state.winName, false)
				end,
			}
			local cancelButton = { textTid = UO_StandardDialog.TID_CANCEL }
			UO_StandardDialog.CreateDialog({
				windowName = "ArtemisDropRuneConfirm",
				title      = GetStringFromTid(1011298),
				body       = GetStringFromTid(1155404),
				buttons    = { okayButton, cancelButton },
			})
			return
		end

		if actKey == "RENAME_BOOK" or actKey == "RENAME_RUNE" then
			state.pendingMoveSlot     = sel
			state.waitingForTextEntry = true
			state.expectRefreshUntil  = now + 15.0
		elseif actKey == "MOVE_UP" and sel then
			state.pendingMoveSlot    = math.max(1, sel - 1)
			state.expectRefreshUntil = now + 3.5
		elseif actKey == "MOVE_DOWN" and sel then
			local numActive = LegacyRunebook.NumActiveRunes and LegacyRunebook.NumActiveRunes[rbData.windowName] or 16
			state.pendingMoveSlot    = math.min(numActive, sel + 1)
			state.expectRefreshUntil = now + 3.5
		elseif actKey == "SET_DEFAULT" then
			state.pendingMoveSlot    = sel
			state.expectRefreshUntil = now + 4.0
			RB.ScheduleBookReopen(state, 0.40)
		else
			state.expectRefreshUntil = 0
		end

		state.rawWindowName = nil
		LegacyRunebook.SendServerButtonInfo(btnNum, rbData)

		if state.expectRefreshUntil == 0 then
			WindowSetShowing(state.winName, false)
		end
	end
end

function RB.CloseBook(state)
	if not state then return end
	state.expectRefreshUntil      = 0
	state.pendingActionKey        = nil
	state.selectingSlot           = nil
	state.serverSelectedSlot      = nil
	state.waitingForSelectSync    = false
	state.waitingForPageSync      = false
	state.waitingForTextEntry     = false
	state.pendingReopen           = nil
	state.queuedSelectAfterReopen = nil
	state.queuedActionAfterReopen = nil
	state.queuedPageAfterReopen   = nil
	-- BUG-242: Fully clear book ID, action buttons, slots, and coordinate strings on close so old book state never leaks into next book
	state.bookObjectId            = 0
	state.bookId                  = 0
	state.actionButtons           = {}
	state.slots                   = {}
	state.serverSelNameW          = L""
	state.coordsText              = ""

	if state.isAtlas then
		local rawWin = state.rawWindowName
		state.rawWindowName    = nil
		state.lastSignature    = ""
		state.staleRawWin      = nil
		state.staleRawSig      = nil
		state.staleIgnoreUntil = 0
		state.selFacetByName   = {}
		state.pageSpread       = 1
		state.selectedSlot     = nil
		if rawWin and DoesWindowNameExist(rawWin) then
			local gumpId = WindowGetId(rawWin)
			if gumpId and gumpId ~= 0 and GenericGumpOnRClicked then
				pcall(GenericGumpOnRClicked, gumpId)
			end
			if DoesWindowNameExist(rawWin) then
				pcall(DestroyWindow, rawWin)
			end
		end
	else
		local rawWin = state.rawWindowName
		local rbData = state.rbData or (rawWin and LegacyRunebook and LegacyRunebook.knownWindows and LegacyRunebook.knownWindows[rawWin]) or nil
		state.rawWindowName = nil
		state.rbData        = nil
		if rbData and not rbData.broadcastHasBeenSent and UO_GenericGump and UO_GenericGump.broadcastButtonPress then
			pcall(UO_GenericGump.broadcastButtonPress, 0, rbData)
			rbData.broadcastHasBeenSent = true
		end
		if rawWin and DoesWindowNameExist(rawWin) and LegacyRunebook and LegacyRunebook.DestroyWindow then
			pcall(LegacyRunebook.DestroyWindow, rawWin)
		end
	end

	if DoesWindowNameExist(state.winName) then
		SetHoveredRow(state.winName, nil)
		WindowSetShowing(state.winName, false)
	end
end

----------------------------------------------------------------
-- 4. FastTick Synchronization & Lifecycle Monitor
----------------------------------------------------------------
local function ProcessPendingReopen(state, now)
	if not state or not state.pendingReopen then
		return
	end
	if not DoesWindowNameExist(state.winName) or not WindowGetShowing(state.winName) then
		state.pendingReopen = nil
		return
	end
	if SingleLineTextEntry and SingleLineTextEntry.IsAnyOpen and SingleLineTextEntry.IsAnyOpen() then
		state.pendingReopen.nextAttemptTime = now + 0.25
		state.expectRefreshUntil = math.max(state.expectRefreshUntil or 0, now + 5.0)
		return
	end
	if state.rawWindowName and DoesWindowNameExist(state.rawWindowName) then
		state.pendingReopen = nil
		return
	end

	state.expectRefreshUntil = math.max(state.expectRefreshUntil or 0, now + 4.5)
	if now >= (state.pendingReopen.nextAttemptTime or 0) then
		state.pendingReopen.attempts = (state.pendingReopen.attempts or 0) + 1
		RB.TryUseBookItem(state, true)
		if state.pendingReopen.attempts >= (state.pendingReopen.maxAttempts or 6) then
			state.pendingReopen = nil
		else
			state.pendingReopen.nextAttemptTime = now + 0.55
		end
	end
end

function RB.OnFastTick()
	local now = (Interface and Interface.TimeSinceLogin) or 0

	if WindowData and WindowData.ItemProperties then
		local curHover = SafeToNumber(WindowData.ItemProperties.CurrentHover, 0)
		if curHover > 0 and WindowData.ItemProperties.CurrentType == WindowData.ItemProperties.TYPE_ITEM then
			RB.OnItemHovered(curHover, nil)
		end
	end

	if SingleLineTextEntry and SingleLineTextEntry.IsAnyOpen and SingleLineTextEntry.IsAnyOpen() then
		if RB.RunebookState and ((RB.RunebookState.expectRefreshUntil or 0) > 0 or RB.RunebookState.waitingForTextEntry) then
			RB.RunebookState.expectRefreshUntil = math.max(RB.RunebookState.expectRefreshUntil or 0, now + 5.0)
		end
		if RB.AtlasState and ((RB.AtlasState.expectRefreshUntil or 0) > 0 or RB.AtlasState.waitingForTextEntry) then
			RB.AtlasState.expectRefreshUntil = math.max(RB.AtlasState.expectRefreshUntil or 0, now + 5.0)
		end
	end

	-- 1. Check Runebook (GumpID 89)
	local rbState = RB.RunebookState
	ProcessPendingReopen(rbState, now)
	local isSilentRb = IsSilentBookSuppressed(rbState)
	if isSilentRb then
		if rbState.rawWindowName and DoesWindowNameExist(rbState.rawWindowName) then
			HideRawGumpWindow(rbState.rawWindowName)
		end
		if DoesWindowNameExist(rbState.winName) and WindowGetShowing(rbState.winName) then
			WindowSetShowing(rbState.winName, false)
		end
	elseif DoesWindowNameExist(rbState.winName) and WindowGetShowing(rbState.winName) then
		if rbState.rawWindowName and DoesWindowNameExist(rbState.rawWindowName) then
			HideRawGumpWindow(rbState.rawWindowName)
			if rbState.queuedActionAfterReopen then
				local nextAct = rbState.queuedActionAfterReopen
				rbState.queuedActionAfterReopen = nil
				RB.OnActionClicked(rbState, nextAct)
			end
		elseif not rbState.pendingReopen and now >= (rbState.expectRefreshUntil or 0) then
			rbState.rawWindowName       = nil
			rbState.rbData              = nil
			rbState.waitingForTextEntry = false
			WindowSetShowing(rbState.winName, false)
		end
	end

	-- 2. Check Runic Atlas (GumpID 498 or Custom Server GumpID)
	local atlasWin, atlasGumpId, atlasGump = RB.FindActiveRunicAtlas()
	local aState = RB.AtlasState

	if atlasWin and atlasWin ~= "" and DoesWindowNameExist(atlasWin) then
		if GenericGump and GenericGump.HasPendingLabels and GenericGump.FixGarbledLabels then
			pcall(GenericGump.FixGarbledLabels)
		end
		local sig = RB.ComputeAtlasSignature(atlasWin)
		local isSilentAtlas = IsSilentBookSuppressed(aState)
		local isStaleSameGump = (aState.staleIgnoreUntil ~= nil and now < aState.staleIgnoreUntil
			and aState.staleRawWin == atlasWin and sig == aState.staleRawSig)
		if isStaleSameGump then
			if isSilentAtlas or (DoesWindowNameExist(aState.winName) and WindowGetShowing(aState.winName)) then
				HideRawGumpWindow(atlasWin, atlasGumpId)
			end
		else
			if aState.staleRawWin then
				aState.staleRawWin      = nil
				aState.staleRawSig      = nil
				aState.staleIgnoreUntil = 0
			end
			local renameBtnDead = aState.actionButtons and aState.actionButtons["RENAME_BOOK"] and not DoesWindowNameExist(aState.actionButtons["RENAME_BOOK"])
			local needShowWin   = (not isSilentAtlas) and (not DoesWindowNameExist(aState.winName) or not WindowGetShowing(aState.winName))
			if sig ~= aState.lastSignature or aState.rawWindowName ~= atlasWin or renameBtnDead or needShowWin then
				RB.OnRunicAtlasUpdated(atlasGumpId, atlasGump, atlasWin)
			elseif isSilentAtlas or (DoesWindowNameExist(aState.winName) and WindowGetShowing(aState.winName)) then
				HideRawGumpWindow(atlasWin, atlasGumpId)
			end
		end

		if aState.rawWindowName and DoesWindowNameExist(aState.rawWindowName) then
			if aState.waitingForSelectSync then
				aState.waitingForSelectSync = false
				if aState.pendingActionKey then
					local pendKey = aState.pendingActionKey
					aState.pendingActionKey = nil
					RB.OnActionClicked(aState, pendKey)
				end
			elseif aState.queuedPageAfterReopen then
				local nextPage = aState.queuedPageAfterReopen
				aState.queuedPageAfterReopen = nil
				RB.OnPageButtonClicked(aState, nextPage)
			elseif aState.queuedSelectAfterReopen then
				local nextSlot = aState.queuedSelectAfterReopen
				local nextAct  = aState.queuedActionAfterReopen
				aState.queuedSelectAfterReopen = nil
				aState.queuedActionAfterReopen = nil
				if nextAct then
					RB.OnRuneRowDoubleClicked(aState, nextSlot)
				else
					RB.OnRuneRowClicked(aState, nextSlot)
				end
			elseif aState.queuedActionAfterReopen then
				local nextAct = aState.queuedActionAfterReopen
				aState.queuedActionAfterReopen = nil
				RB.OnActionClicked(aState, nextAct)
			end
		end
	else
		aState.rawWindowName    = nil
		aState.lastSignature    = ""
		aState.staleRawWin      = nil
		aState.staleRawSig      = nil
		aState.staleIgnoreUntil = 0
		ProcessPendingReopen(aState, now)
		if DoesWindowNameExist(aState.winName) and WindowGetShowing(aState.winName) then
			if not aState.pendingReopen and now >= (aState.expectRefreshUntil or 0) then
				aState.pageSpread          = 1
				aState.selectedSlot        = nil
				aState.selectingSlot       = nil
				aState.serverSelectedSlot  = nil
				aState.waitingForTextEntry = false
				WindowSetShowing(aState.winName, false)
			end
		end
	end

	-- 3. [BUG-589] Keep active rune row hover highlight strictly synchronized with mouse coordinates (0.00ms when hidden/outside)
	SyncBookRowHover(rbState)
	SyncBookRowHover(aState)
end

function RB.Initialize()
	-- Lazy-build: ArtemisRunebookWindow and ArtemisRunicAtlasWindow (760x500 open-book UIs
	-- with ~400 C++ child widgets) are built on demand inside RB.RenderBookWindow -> RB.EnsureBookWindow
	-- when the player actually opens a Runebook or Runic Atlas!
	if Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("RunebookManagerSync", "fast", RB.OnFastTick)
	end
end
