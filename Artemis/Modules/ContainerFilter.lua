----------------------------------------------------------------
-- Artemis Appraisal-Linked Container & Loot Filter Engine (v2 / BUG-061)
-- File: Modules/ContainerFilter.lua
--
-- Features:
--   1. Unified Appraisal Engine linkage (shares Modules/EntertainmentHub.lua
--      AppraiseFromLines — zero duplicate OPL parsing).
--   2. Simple 1-screen modern flat settings UI (all 7 themes, JP/EN):
--      - Section 1: Equipment & Accessory Appraisal Rank thresholds + Imbue Base
--      - Section 2: Guaranteed Drops (5 checkboxes)
--      - Section 3: 2 Keyword Learning Lists (Highlight KW / Exclude Dim)
--                   with manual input + [Target Add] + chip removal
--      - Section 4: Scope (Corpse / World Chest / Player Bag) + Safe Dimming
--                   + Loot Container Tooltip Hint toggle
--   3. Safe Dimming 6-tier priority (unknown first-seen event items stay 100%
--      normal visibility — neither glaring nor dimmed).
--   4. Alt + Right-Click instant learning mini-menu (zero conflict with fast
--      right-click loot or Shift + Right-click UO context menu).
--   5. Zero-leak throttled async OPL queue (8 items / 50ms FastTick + immediate
--      UnregisterWindowData) & bounded O(1) revision-keyed cache (max 512).
--
-- IMPORTANT:
--   All Japanese / non-ASCII strings MUST go through Artemis.W(...).
--   Never use L"...", StringToWString, or towstring on non-ASCII literals.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ContainerFilter = Artemis.ContainerFilter or {}

local CF = Artemis.ContainerFilter

CF.WIN_NAME         = "ArtemisContainerFilterWindow"
CF.QUICK_MENU_NAME  = "ArtemisContainerFilterQuickMenu"
CF.TARGET_EVT_WIN   = "ArtemisContainerFilterTargetEvt"
CF.MAX_CACHE_SIZE   = 512
CF.MAX_INFLIGHT_OPL = 10
CF.OPL_TICK_BUDGET  = 4
CF.OPL_TIMEOUT_SEC  = 3.0
CF.OPL_MAX_RETRIES  = 2
CF.FALLBACK_TTL_SEC = 6.0

local function W(s)
	if type(s) == "wstring" then return s end
	if Artemis and Artemis.W then return Artemis.W(tostring(s or "")) end
	return StringToWString(tostring(s or ""))
end

local function S(ws)
	if type(ws) == "string" then return ws end
	if not ws then return "" end
	if Artemis and Artemis.S then return Artemis.S(ws) end
	if WStringToString then
		local ok, res = pcall(WStringToString, ws)
		if ok and type(res) == "string" then return res end
	end
	return tostring(ws)
end

local function IsEn()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function TrimStr(str)
	return (tostring(str or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function NotifyToast(msgJP, msgEN)
	local txt = IsEn() and (msgEN or msgJP) or msgJP
	if Artemis and Artemis.Toast and Artemis.Toast.Show then
		pcall(Artemis.Toast.Show, txt)
	elseif PrintWStringToChatWindow then
		pcall(PrintWStringToChatWindow, W("[Artemis] " .. txt), SystemData.ChatLogFilters.SYSTEM)
	end
end

----------------------------------------------------------------
-- 1. State, Defaults & V2 Persistence (CF_V2_* — no legacy clash)
----------------------------------------------------------------
CF.Enabled            = true
CF.DimUnmatched       = true
CF.SafeDimming        = true
CF.ShowTooltipHint    = true
CF.ApplyToCorpse      = true
CF.ApplyToWorldChest  = true
CF.ApplyToPlayerBag   = false
CF.ApplyToSubBags     = false -- legacy alias synced with ApplyToPlayerBag
CF.ApplyToSecure      = false -- BUG-455: house secures / lockdowns (default OFF)

CF.EquipMinGrade      = "S"         -- "OFF" | "SS" | "S" | "A"
CF.JewelryMinRank     = "S"         -- "OFF" | "SS" | "S" | "A"
CF.HighlightImbueBase = true

CF.Drops = {
	artifact  = true,
	scrolls   = true,
	maps      = true,
	dragon    = true,
	stealable = true,
}

CF.HighlightKeywords  = CF.HighlightKeywords or {}
CF.ExcludeKeywords    = CF.ExcludeKeywords or {}
CF.ContainerOverrides = CF.ContainerOverrides or {}
CF.ConfigRevision     = CF.ConfigRevision or 1

-- Bounded O(1) caches & zero-leak async OPL queue
CF.EvalCache          = CF.EvalCache or {}
CF.EvalCacheCount     = CF.EvalCacheCount or 0
CF.ParsedCache        = CF.ParsedCache or {}
CF.ParsedCacheCount   = CF.ParsedCacheCount or 0
CF.OplQueueList       = CF.OplQueueList or {}
CF.OplQueueHead       = CF.OplQueueHead or 1
CF.OplQueueTail       = CF.OplQueueTail or 0
CF.OplQueueMap        = CF.OplQueueMap or {}
CF.PendingRegOpl      = CF.PendingRegOpl or {}
CF.DirtyContainers    = CF.DirtyContainers or {}
CF._TargetAddMode     = nil
CF._QuickMenuState    = nil
CF.UIControls         = CF.UIControls or {}

local EQUIP_GRADE_VAL  = { OFF = 99, SS = 4, S = 3, A = 2, B = 1, C = 0 }
local JEWEL_RANK_VAL   = { OFF = 99, SS = 4, S = 3, A = 2, B = 1, C = 0 }
local LEGACY_GRADE_MAP = { MYTHIC = "SS", LEGENDARY = "S", HIGH = "A", MID = "B", LOW = "C" }

local function SerializeWordList(list)
	local out = {}
	for i = 1, #(list or {}) do
		local w = TrimStr(list[i]):gsub("\n", " "):gsub("|", "/")
		if w ~= "" then out[#out + 1] = w end
	end
	return table.concat(out, "|")
end

local function DeserializeWordList(raw)
	local out, seen = {}, {}
	local s = tostring(raw or "")
	if s == "" then return out end
	for tok in string.gmatch(s, "([^|]+)") do
		local w = TrimStr(tok)
		local low = string.lower(w)
		if w ~= "" and not seen[low] then
			seen[low] = true
			out[#out + 1] = w
		end
	end
	return out
end

function CF.SaveSettings()
	local DS = Artemis and Artemis.DataStore
	if not DS then return end
	if DS.SaveBoolean then
		DS.SaveBoolean("CF_V2_Enabled",            CF.Enabled == true)
		DS.SaveBoolean("CF_V2_DimUnmatched",       CF.DimUnmatched == true)
		DS.SaveBoolean("CF_V2_SafeDimming",        CF.SafeDimming == true)
		DS.SaveBoolean("CF_V2_ShowTooltipHint",    CF.ShowTooltipHint == true)
		DS.SaveBoolean("CF_V2_ApplyToCorpse",      CF.ApplyToCorpse == true)
		DS.SaveBoolean("CF_V2_ApplyToWorldChest",  CF.ApplyToWorldChest == true)
		DS.SaveBoolean("CF_V2_ApplyToPlayerBag",   CF.ApplyToPlayerBag == true)
		DS.SaveBoolean("CF_V2_ApplyToSecure",      CF.ApplyToSecure == true)
		DS.SaveBoolean("CF_V2_HighlightImbueBase", CF.HighlightImbueBase == true)
		DS.SaveBoolean("CF_V2_Drop_artifact",      CF.Drops.artifact == true)
		DS.SaveBoolean("CF_V2_Drop_scrolls",       CF.Drops.scrolls == true)
		DS.SaveBoolean("CF_V2_Drop_maps",          CF.Drops.maps == true)
		DS.SaveBoolean("CF_V2_Drop_dragon",        CF.Drops.dragon == true)
		DS.SaveBoolean("CF_V2_Drop_stealable",     CF.Drops.stealable == true)
	end
	if DS.SaveString then
		DS.SaveString("CF_V2_EquipMinGrade",  tostring(CF.EquipMinGrade or "S"))
		DS.SaveString("CF_V2_JewelryMinRank", tostring(CF.JewelryMinRank or "S"))
		DS.SaveString("CF_V2_HighlightWords", SerializeWordList(CF.HighlightKeywords))
		DS.SaveString("CF_V2_ExcludeWords",   SerializeWordList(CF.ExcludeKeywords))
	end
end

function CF.LoadSettings()
	local DS = Artemis and Artemis.DataStore
	if not DS then return end
	if DS.LoadBoolean then
		CF.Enabled            = DS.LoadBoolean("CF_V2_Enabled", true)
		CF.DimUnmatched       = DS.LoadBoolean("CF_V2_DimUnmatched", true)
		CF.SafeDimming        = DS.LoadBoolean("CF_V2_SafeDimming", true)
		CF.ShowTooltipHint    = DS.LoadBoolean("CF_V2_ShowTooltipHint", true)
		CF.ApplyToCorpse      = DS.LoadBoolean("CF_V2_ApplyToCorpse", true)
		CF.ApplyToWorldChest  = DS.LoadBoolean("CF_V2_ApplyToWorldChest", true)
		CF.ApplyToPlayerBag   = DS.LoadBoolean("CF_V2_ApplyToPlayerBag", false)
		CF.ApplyToSubBags     = CF.ApplyToPlayerBag
		CF.ApplyToSecure      = DS.LoadBoolean("CF_V2_ApplyToSecure", false)
		CF.HighlightImbueBase = DS.LoadBoolean("CF_V2_HighlightImbueBase", true)
		CF.Drops.artifact     = DS.LoadBoolean("CF_V2_Drop_artifact", true)
		CF.Drops.scrolls      = DS.LoadBoolean("CF_V2_Drop_scrolls", true)
		CF.Drops.maps         = DS.LoadBoolean("CF_V2_Drop_maps", true)
		CF.Drops.dragon       = DS.LoadBoolean("CF_V2_Drop_dragon", true)
		CF.Drops.stealable    = DS.LoadBoolean("CF_V2_Drop_stealable", true)
	end
	if DS.LoadString then
		local eg = DS.LoadString("CF_V2_EquipMinGrade", "S")
		if LEGACY_GRADE_MAP[eg] then eg = LEGACY_GRADE_MAP[eg] end
		CF.EquipMinGrade = EQUIP_GRADE_VAL[eg] and eg or "S"
		local jr = DS.LoadString("CF_V2_JewelryMinRank", "S")
		CF.JewelryMinRank = JEWEL_RANK_VAL[jr] and jr or "S"
		CF.HighlightKeywords = DeserializeWordList(DS.LoadString("CF_V2_HighlightWords", ""))
		CF.ExcludeKeywords   = DeserializeWordList(DS.LoadString("CF_V2_ExcludeWords", ""))
	end
end

function CF.BumpRevisionAndRefresh()
	CF.ConfigRevision = (CF.ConfigRevision or 1) + 1
	CF.EvalCache      = {}
	CF.EvalCacheCount = 0
	CF.SaveSettings()
	if ContainerWindow and ContainerWindow.RefreshAllFilteredContainers then
		pcall(ContainerWindow.RefreshAllFilteredContainers)
	end
	if DoesWindowNameExist(CF.WIN_NAME) and WindowGetShowing(CF.WIN_NAME) then
		CF.RefreshWindowUI()
	end
end

----------------------------------------------------------------
-- 2. Keyword Normalization & Learning API
----------------------------------------------------------------
function CF.NormalizeItemKeyword(rawName)
	local s = TrimStr(S(rawName))
	if s == "" then return "" end
	-- Strip leading [KW] / [除外] / [済] badges
	s = s:gsub("^%[[^%]]+%]%s*", "")
	-- Strip leading numeric stack prefix (e.g. "25 ", "1,000 ", "2個 ")
	s = s:gsub("^[%d,]+%s+", "")
	s = s:gsub("^[%d,]+個%s*", "")
	-- Strip trailing "(...)" quantity or charge hints only if empty after strip is avoided
	s = TrimStr(s)
	return s
end

local function IndexOfKeyword(list, kw)
	local target = string.lower(TrimStr(kw))
	if target == "" then return nil end
	for i = 1, #(list or {}) do
		if string.lower(list[i]) == target then return i end
	end
	return nil
end

local function MatchesAnyKeyword(list, nameLow, linesLow)
	if not list or #list == 0 then return nil end
	for i = 1, #list do
		local kw = string.lower(list[i])
		if kw ~= "" then
			if nameLow and string.find(nameLow, kw, 1, true) then
				return list[i]
			end
			if linesLow then
				for l = 1, #linesLow do
					if string.find(linesLow[l], kw, 1, true) then
						return list[i]
					end
				end
			end
		end
	end
	return nil
end

function CF.GetItemKeywordState(itemName, linesLow)
	local norm = CF.NormalizeItemKeyword(itemName)
	local low  = string.lower(norm)
	local ex   = MatchesAnyKeyword(CF.ExcludeKeywords, low, linesLow)
	if ex then return "exclude", ex end
	local hi   = MatchesAnyKeyword(CF.HighlightKeywords, low, linesLow)
	if hi then return "highlight", hi end
	return "none", nil
end

function CF.AddHighlightKeyword(rawName, silent)
	local kw = CF.NormalizeItemKeyword(rawName)
	if kw == "" then return false end
	-- Remove from exclude if present
	local exIdx = IndexOfKeyword(CF.ExcludeKeywords, kw)
	if exIdx then table.remove(CF.ExcludeKeywords, exIdx) end
	if not IndexOfKeyword(CF.HighlightKeywords, kw) then
		CF.HighlightKeywords[#CF.HighlightKeywords + 1] = kw
	end
	CF.BumpRevisionAndRefresh()
	if not silent then
		NotifyToast("★ 強調ワードへ登録しました: " .. kw, "Added to Highlight list: " .. kw)
	end
	return true
end

function CF.RemoveHighlightKeyword(kw, silent)
	local idx = IndexOfKeyword(CF.HighlightKeywords, kw)
	if not idx then return false end
	local removed = table.remove(CF.HighlightKeywords, idx)
	CF.BumpRevisionAndRefresh()
	if not silent then
		NotifyToast("★ 強調ワードから削除しました: " .. removed, "Removed from Highlight list: " .. removed)
	end
	return true
end

function CF.AddExcludeKeyword(rawName, silent)
	local kw = CF.NormalizeItemKeyword(rawName)
	if kw == "" then return false end
	-- Remove from highlight if present
	local hiIdx = IndexOfKeyword(CF.HighlightKeywords, kw)
	if hiIdx then table.remove(CF.HighlightKeywords, hiIdx) end
	if not IndexOfKeyword(CF.ExcludeKeywords, kw) then
		CF.ExcludeKeywords[#CF.ExcludeKeywords + 1] = kw
	end
	CF.BumpRevisionAndRefresh()
	if not silent then
		NotifyToast("● 除外(暗転)ワードへ登録しました: " .. kw, "Added to Exclude (Dim) list: " .. kw)
	end
	return true
end

function CF.RemoveExcludeKeyword(kw, silent)
	local idx = IndexOfKeyword(CF.ExcludeKeywords, kw)
	if not idx then return false end
	local removed = table.remove(CF.ExcludeKeywords, idx)
	CF.BumpRevisionAndRefresh()
	if not silent then
		NotifyToast("除外ワードから削除しました: " .. removed, "Removed from Exclude list: " .. removed)
	end
	return true
end

----------------------------------------------------------------
-- 3. Guaranteed Drop & Common Junk Classifiers (Safe Dimming)
----------------------------------------------------------------
local DROP_ARTIFACT_KWS = {
	"artifact rarity", "artifact level",
	"アーティファクト強度", "アーティファクトレベル", "アーティファクト レベル",
}
-- BUG-457: Random loot intensity tiers (kept separate for ContainerSearch artifactOnly & isJunk compatibility;
-- Loot Filter delegates them to Section 1 appraisal rank instead of unconditional [AF] highlight)
local DROP_HIGH_TIER_KWS = {
	"legendary artifact", "major artifact", "greater artifact", "minor artifact",
	"mythic artifact",
	"伝説級", "神話級",
	"上級アーティファクト", "中級アーティファクト",
	"アーティファクト（上級）", "アーティファクト（中級）",
	"アーティファクト (上級)", "アーティファクト (中級)",
	"アーティファクト(上級)", "アーティファクト(中級)",
}
local DROP_SCROLL_KWS = {
	"power scroll", "scroll of transcendence", "scroll of alacrity", "mastery primer",
	"パワースクロール", "超越のスクロール", "活性のスクロール", "マスタリー入門書", "マスタリーの書",
}
local DROP_MAP_KWS = {
	"treasure map", "dragon's nest", "dragon nest", "message in a bottle", "a tattered",
	"宝の地図", "竜の巣", "ドラゴンの巣", "ボトル入りメッセージ", "s.o.s",
}
local DROP_DRAGON_KWS = {
	"dragon egg", "umbrascale", "dragon's egg", "scale of the",
	"竜の卵", "ドラゴンの卵", "アンブラスケイル", "隠し宝箱",
}
local DROP_STEALABLE_KWS = {
	"stealable", "rarity:", "tokuno", "peerless", "artifact",
	"秘宝", "盗みレア", "希少度", "トクノ",
}

-- Known common junk items (safe to dim under Safe Dimming). Gold Coin (3821) is NEVER in this list!
local COMMON_JUNK_KWS = {
	"bandage", "arrow", "crossbow bolt", "bolt", "feather", "shaft",
	"cut up leather", "leather", "hides", "bone", "bones", "rib", "skull",
	"lesser heal", "heal potion", "greater heal", "lesser cure", "cure potion", "greater cure",
	"refresh potion", "total refresh", "agility potion", "strength potion", "night sight",
	"explosion potion", "poison potion", "deadly poison",
	"black pearl", "bloodmoss", "garlic", "ginseng", "mandrake root", "nightshade", "spider's silk", "sulfurous ash",
	"batwing", "daemon blood", "grave dust", "nox crystal", "pig iron",
	"amber", "amethyst", "citrine", "diamond", "emerald", "ruby", "sapphire", "star sapphire", "tourmaline",
	"blank scroll", "scroll", "reagent", "ingot", "ore", "board", "log", "cloth", "wool", "yarn", "spool",
	"empty bottle", "lockpick", "torch", "candle", "oil cloth", "kindling", "meat", "fish steak", "bread", "cheese", "apple", "pear",
	"包帯", "矢", "ボルト", "羽根", "皮", "革", "骨", "ポーション", "秘薬",
	"ブラックパール", "ブラッドモス", "ガーリック", "ジンセン", "マンドレイク", "ナイトシェイド", "スパイダーシルク", "サルファラスアッシュ",
	"バットウィング", "デーモンブラッド", "グレイブダスト", "ノックスクリスタル", "ピッグアイアン",
	"宝石", "アメジスト", "シトリン", "ダイアモンド", "ダイヤモンド", "エメラルド", "ルビー", "サファイア", "トルマリン", "アンバー",
	"空のスクロール", "スクロール", "インゴット", "鉱石", "板", "丸太", "布", "羊毛", "空き瓶", "ロックピック", "たいまつ", "ろうそく", "肉", "魚", "パン",
}

local function ContainsAny(linesLow, kws)
	for i = 1, #linesLow do
		local ln = linesLow[i]
		for k = 1, #kws do
			if string.find(ln, kws[k], 1, true) then return true end
		end
	end
	return false
end

local function IsGoldCoin(nameLow, objType)
	if tonumber(objType) == 3821 then return true end
	if nameLow and (string.find(nameLow, "gold coin", 1, true) or string.find(nameLow, "ゴールド", 1, true)) then
		return true
	end
	return false
end

local function IsProtectedOplObject(objectId)
	if WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover == objectId then
		return true
	end
	if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.IsPinnedOplMap and Artemis.TreasureHuntNavi.IsPinnedOplMap(objectId) then
		return true
	end
	return false
end

local function GetLiveOrCachedPropData(objectId)
	local live = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objectId]
	if live and type(live.PropertiesList) == "table" and #live.PropertiesList > 0 then
		return live
	end
	local cacheTbl = ItemProperties and ItemProperties.CachedObjectProps
	local cached = cacheTbl and cacheTbl[objectId]
	if type(cached) == "table" then
		local inner = (type(cached.data) == "table") and cached.data or cached
		if type(inner.PropertiesList) == "table" and #inner.PropertiesList > 0 then
			return inner
		end
	end
	return nil
end

local function SafeUnregisterFilterOpl(objectId)
	if not CF.PendingRegOpl[objectId] then return end
	CF.PendingRegOpl[objectId] = nil
	if IsProtectedOplObject(objectId) then return end
	if UnregisterWindowData and WindowData and WindowData.ItemProperties then
		pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
	end
end

local function EvictIfOverCap(tbl, countField)
	if (CF[countField] or 0) <= CF.MAX_CACHE_SIZE then return end
	-- Simple bounded eviction: drop oldest half to keep memory strictly bounded
	local arr = {}
	for k, v in pairs(tbl) do
		arr[#arr + 1] = { k = k, t = (type(v) == "table" and tonumber(v.lastSeen)) or 0 }
	end
	table.sort(arr, function(a, b) return a.t < b.t end)
	local toDrop = math.floor(#arr / 2)
	for i = 1, toDrop do
		local dropKey = arr[i].k
		tbl[dropKey] = nil
		if countField == "ParsedCacheCount" and Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.EvictItemIndex then
			Artemis.ContainerSearch.EvictItemIndex(dropKey)
		end
	end
	CF[countField] = #arr - toDrop
end

local function StoreFallbackParsedItem(objectId, now)
	local existing = CF.ParsedCache[objectId]
	if existing and (existing.oplCount or 0) > 0 and not existing.oplTimedOut then
		return existing
	end
	local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
	local rawName = (oInfo and oInfo.name and TrimStr(S(oInfo.name))) or ""
	local nameLow = string.lower(rawName)
	local objType = (oInfo and tonumber(oInfo.objectType)) or 0
	local lines    = (rawName ~= "") and { rawName } or {}
	local linesLow = (nameLow ~= "") and { nameLow } or {}
	local parsed = {
		objectId         = objectId,
		oplCount         = 0,
		oplTimedOut      = true,
		fallbackExpireAt = (now or 0) + (CF.FALLBACK_TTL_SEC or 6.0),
		name             = rawName,
		nameLow          = nameLow,
		lines            = lines,
		linesLow         = linesLow,
		objType          = objType,
		isGold           = IsGoldCoin(nameLow, objType),
		isEquip          = false,
		appraiseRes      = nil,
		dropArtifact     = false,
		hasHighLootTier  = false,
		dropScroll       = ContainsAny(linesLow, DROP_SCROLL_KWS),
		dropMap          = ContainsAny(linesLow, DROP_MAP_KWS),
		dropDragon       = ContainsAny(linesLow, DROP_DRAGON_KWS),
		dropStealable    = false,
		isJunk           = false,
		lastSeen         = now or 0,
	}
	if not CF.ParsedCache[objectId] then
		CF.ParsedCacheCount = (CF.ParsedCacheCount or 0) + 1
	end
	CF.ParsedCache[objectId] = parsed
	EvictIfOverCap(CF.ParsedCache, "ParsedCacheCount")
	return parsed
end

----------------------------------------------------------------
-- 3b. Talisman Craft Bonus Extractor (BUG-392: 2-Layer Hybrid)
--   Layer 1: OPL TID direct lookup via PropertiesTidsParams
--            1072394 (~1_NAME~ Bonus: ~2_val~%)
--            1072395 (~1_NAME~ Exceptional Bonus: ~2_val~%)
--            1151214 / 1151215 (Set-bonus totals)
--            Explicitly ignores 1072793 (Bow Velocity / 遠距離ボーナス).
--   Layer 2: Strict 11-craft whitelist OPL text fallback
--   Non-talismans return nil (0 bytes cache overhead).
----------------------------------------------------------------
local TALISMAN_CRAFT_BY_TID = {
	[1044060] = "alchemy",      [1002000] = "alchemy",
	[1044067] = "blacksmithy",  [1002047] = "blacksmithy",
	[1044068] = "fletching",    [1002049] = "fletching",
	[1044071] = "carpentry",    [1002054] = "carpentry",
	[1044072] = "cartography",  [1002057] = "cartography",
	[1044073] = "cooking",      [1002063] = "cooking",
	[1044083] = "inscription",  [1002090] = "inscription",
	[1044094] = "tailoring",    [1002155] = "tailoring",
	[1044097] = "tinkering",    [1002162] = "tinkering",
	[1072392] = "masonry",
	[1072393] = "glassblowing",
}

local TALISMAN_CRAFT_BY_NAME = {
	["alchemy"] = "alchemy", ["錬金術"] = "alchemy",
	["blacksmithy"] = "blacksmithy", ["blacksmithing"] = "blacksmithy", ["鍛冶"] = "blacksmithy",
	["fletching"] = "fletching", ["bowcraft"] = "fletching", ["bowcrafting"] = "fletching",
	["bowcraft/fletching"] = "fletching", ["弓矢工"] = "fletching", ["弓細工"] = "fletching",
	["carpentry"] = "carpentry", ["大工"] = "carpentry",
	["cartography"] = "cartography", ["測量"] = "cartography", ["地図作成"] = "cartography",
	["cooking"] = "cooking", ["調理"] = "cooking", ["料理"] = "cooking",
	["inscription"] = "inscription", ["書写"] = "inscription",
	["tailoring"] = "tailoring", ["裁縫"] = "tailoring",
	["tinkering"] = "tinkering", ["細工"] = "tinkering",
	["masonry"] = "masonry", ["石工"] = "masonry",
	["glassblowing"] = "glassblowing", ["ガラス細工"] = "glassblowing",
}

local function ResolveTalismanCraftKey(rawToken)
	if rawToken == nil then return nil end
	local s = TrimStr(S(rawToken))
	if s == "" then return nil end
	if string.sub(s, 1, 1) == "#" then
		local tid = tonumber(string.sub(s, 2))
		if tid and TALISMAN_CRAFT_BY_TID[tid] then
			return TALISMAN_CRAFT_BY_TID[tid]
		end
	end
	local numTid = tonumber(s)
	if numTid and TALISMAN_CRAFT_BY_TID[numTid] then
		return TALISMAN_CRAFT_BY_TID[numTid]
	end
	local low = string.lower(s)
	if TALISMAN_CRAFT_BY_NAME[low] then
		return TALISMAN_CRAFT_BY_NAME[low]
	end
	local head = TrimStr(string.gsub(low, "%s*%[.*%]%s*$", ""))
	if head ~= "" and TALISMAN_CRAFT_BY_NAME[head] then
		return TALISMAN_CRAFT_BY_NAME[head]
	end
	local inner = TrimStr(string.match(low, "%[(.-)%]") or "")
	if inner ~= "" and TALISMAN_CRAFT_BY_NAME[inner] then
		return TALISMAN_CRAFT_BY_NAME[inner]
	end
	return nil
end

local function RecordTalismanCraft(res, craftKey, isHq, pct)
	if not craftKey or not pct or pct < 1 or pct > 100 then return res end
	if not res then
		res = { skill = craftKey, bonus = 0, hq = 0, bySkill = {} }
	end
	local entry = res.bySkill[craftKey]
	if not entry then
		entry = { bonus = 0, hq = 0 }
		res.bySkill[craftKey] = entry
	end
	if isHq then
		if pct > entry.hq then entry.hq = pct end
	else
		if pct > entry.bonus then entry.bonus = pct end
	end
	local curTop = res.bySkill[res.skill]
	local curSum = curTop and ((curTop.bonus or 0) + (curTop.hq or 0)) or 0
	local newSum = (entry.bonus or 0) + (entry.hq or 0)
	if newSum > curSum then
		res.skill = craftKey
		res.bonus = entry.bonus or 0
		res.hq    = entry.hq or 0
	elseif craftKey == res.skill then
		res.bonus = entry.bonus or 0
		res.hq    = entry.hq or 0
	end
	return res
end

local function ExtractTalismanCraft(propData, lines)
	local res = nil
	-- Layer 1: Direct PropertiesTidsParams lookup (O(1) TID match, locale-independent)
	local params = propData and propData.PropertiesTidsParams
	if type(params) == "table" and #params > 0 then
		for i = 1, #params do
			local pStr = S(params[i])
			if string.sub(pStr, 1, 1) == "@" then
				local tidNum = tonumber(string.sub(pStr, 2))
				if tidNum == 1072394 or tidNum == 1151214 or tidNum == 1072395 or tidNum == 1151215 then
					local isHq = (tidNum == 1072395 or tidNum == 1151215)
					local cKey = ResolveTalismanCraftKey(params[i + 1])
					local valRaw = string.gsub(S(params[i + 2]), "[^%d]", "")
					local pct = tonumber(valRaw) or 0
					if cKey and pct >= 1 and pct <= 100 then
						res = RecordTalismanCraft(res, cKey, isHq, pct)
					end
				end
			end
		end
	end
	-- Layer 2: Strict 11-craft whitelist OPL text fallback (if TID params unavailable)
	if not res and type(lines) == "table" then
		for i = 2, #lines do
			local ln = lines[i]
			if ln and ln ~= "" then
				local low = string.lower(ln)
				if string.find(low, "bonus", 1, true) or string.find(ln, "ボーナス", 1, true) then
					local norm = string.gsub(string.gsub(ln, "：", ":"), "％", "%")
					local normLow = string.lower(norm)
					local skRaw, valStr = string.match(norm, "^(.-)%s*高品質ボーナス%s*:?%s*(%d+)%s*%%")
					local isHq = false
					if skRaw and valStr then
						isHq = true
					else
						skRaw, valStr = string.match(normLow, "^(.-)%s+exceptional%s+bonus%s*:?%s*(%d+)%s*%%")
						if skRaw and valStr then
							isHq = true
						else
							skRaw, valStr = string.match(norm, "^(.-)%s*ボーナス%s*:?%s*(%d+)%s*%%")
							if not (skRaw and valStr) then
								skRaw, valStr = string.match(normLow, "^(.-)%s+bonus%s*:?%s*(%d+)%s*%%")
							end
						end
					end
					if skRaw and valStr then
						local cKey = ResolveTalismanCraftKey(skRaw)
						local pct = tonumber(valStr) or 0
						if cKey and pct >= 1 and pct <= 100 then
							res = RecordTalismanCraft(res, cKey, isHq, pct)
						end
					end
				end
			end
		end
	end
	return res
end

local function ParseItemPropertiesOnce(objectId, itemInfo, overridePropData)
	local propData = overridePropData or GetLiveOrCachedPropData(objectId)
	if not propData or type(propData.PropertiesList) ~= "table" or #propData.PropertiesList == 0 then
		return nil
	end

	local lines = {}
	local linesLow = {}
	for i = 1, #propData.PropertiesList do
		local rawProp = propData.PropertiesList[i]
		if rawProp ~= nil then
			if type(rawProp) == "wstring" and WindowUtils and WindowUtils.translateMarkup then
				local okTr, trW = pcall(WindowUtils.translateMarkup, rawProp)
				if okTr and trW ~= nil then
					rawProp = trW
				end
			end
			local s = S(rawProp)
			if s ~= "" then
				-- Strip any residual <BASEFONT ...> / HTML markup tags and split embedded newlines
				s = string.gsub(s, "<[^>]+>", "")
				s = string.gsub(s, "\r\n", "\n")
				s = string.gsub(s, "\r", "\n")
				for part in string.gmatch(s, "[^\n]+") do
					local clean = TrimStr(part)
					if clean ~= "" then
						lines[#lines + 1]       = clean
						linesLow[#linesLow + 1] = string.lower(clean)
					end
				end
			end
		end
	end
	if #lines == 0 then return nil end

	local objType = (itemInfo and tonumber(itemInfo.objectType))
		or (WindowData.ObjectInfo and WindowData.ObjectInfo[objectId] and tonumber(WindowData.ObjectInfo[objectId].objectType))
		or 0
	local hueId = (itemInfo and tonumber(itemInfo.hueId)) or 0

	-- Share EntertainmentHub's Appraisal Engine directly (zero duplicate logic!)
	local appraiseRes = nil
	local Ent = Artemis and (Artemis.Entertainment or Artemis.EntertainmentHub)
	local hasAppraiser = (Ent ~= nil and Ent.AppraiseFromLines ~= nil)
	if hasAppraiser then
		local okA, resA = pcall(Ent.AppraiseFromLines, lines, objectId, objType, hueId)
		if okA and resA then appraiseRes = resA end
	end

	local nameLow = linesLow[1] or ""
	local isGold  = IsGoldCoin(nameLow, objType)
	local isEquip = appraiseRes and (
		appraiseRes.catKey == "weapon"
		or appraiseRes.catKey == "weapon_1h"
		or appraiseRes.catKey == "weapon_2h"
		or appraiseRes.catKey == "armor"
		or appraiseRes.catKey == "shield"
		or appraiseRes.catKey == "jewelry"
	) or false

	-- Drop flags (BUG-487: exclude shard-bound-only random magic items from [AF]; delegate them to appraisal rank)
	local dropArtifact    = ContainsAny(linesLow, DROP_ARTIFACT_KWS) or (appraiseRes and appraiseRes.isArtifact == true) or false
	local hasHighLootTier = ContainsAny(linesLow, DROP_HIGH_TIER_KWS)
	local dropScroll      = ContainsAny(linesLow, DROP_SCROLL_KWS)
	local dropMap         = ContainsAny(linesLow, DROP_MAP_KWS)
	local dropDragon      = ContainsAny(linesLow, DROP_DRAGON_KWS)
	local dropStealable   = ContainsAny(linesLow, DROP_STEALABLE_KWS)

	local isJunk = (not isGold) and (not dropArtifact) and (not hasHighLootTier) and (not dropScroll) and (not dropMap) and (not dropDragon) and (
		(isEquip and ((appraiseRes and appraiseRes.propCount or 0) == 0))
		or ContainsAny(linesLow, COMMON_JUNK_KWS)
	)

	local talismanCraft = ExtractTalismanCraft(propData, lines)

	local parsed = {
		objectId      = objectId,
		oplCount      = #propData.PropertiesList,
		name          = lines[1],
		nameLow       = nameLow,
		lines         = lines,
		linesLow      = linesLow,
		objType       = objType,
		isGold        = isGold,
		isEquip       = isEquip,
		appraiseRes   = appraiseRes,
		appraised     = hasAppraiser,
		dropArtifact    = dropArtifact,
		hasHighLootTier = hasHighLootTier,
		dropScroll    = dropScroll,
		dropMap       = dropMap,
		dropDragon    = dropDragon,
		dropStealable = dropStealable,
		isJunk        = isJunk,
		talismanCraft = talismanCraft,
		lastSeen      = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0,
	}

	if not CF.ParsedCache[objectId] then
		CF.ParsedCacheCount = (CF.ParsedCacheCount or 0) + 1
	end
	CF.ParsedCache[objectId] = parsed
	EvictIfOverCap(CF.ParsedCache, "ParsedCacheCount")
	return parsed
end

----------------------------------------------------------------
-- 4. Container Scope & 6-Tier Safe Dimming Evaluation
----------------------------------------------------------------
function CF.ShouldFilterContainer(containerId)
	containerId = tonumber(containerId) or 0
	if containerId == 0 then return false end

	if CF.ContainerOverrides[containerId] ~= nil then
		return CF.ContainerOverrides[containerId] == true
	end
	if not CF.Enabled then return false end

	-- Bank & nested bank sub-containers are always excluded unless explicitly overridden (BUG-612)
	if ContainerWindow and ((ContainerWindow.IsPlayerBankContainer and ContainerWindow.IsPlayerBankContainer(containerId))
		or (ContainerWindow.IsInPlayerBankHierarchy and ContainerWindow.IsInPlayerBankHierarchy(containerId)))
	then
		return false
	end
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BANK then
		local bankSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BANK]
		if bankSlot and bankSlot.objectId == containerId then return false end
	end

	local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[containerId]
	if cData and cData.isCorpse then
		return CF.ApplyToCorpse == true
	end

	local isPlayerBag = (ContainerWindow and ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(containerId) == true)
		or (ContainerWindow and ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(containerId) == true)
		or (DoesPlayerHaveItem and DoesPlayerHaveItem(containerId) == true)
	if isPlayerBag then
		return CF.ApplyToPlayerBag == true
	end
	-- BUG-322: Never auto-dim Player Vendor / Mobile-owned containers as world chests (explicit ContainerSearch still works)
	if ContainerWindow and ContainerWindow.IsVendorOrMobileContainer and ContainerWindow.IsVendorOrMobileContainer(containerId, cData) then
		return false
	end
	-- BUG-324 / BUG-455: House secure / lockdown containers & nested sub-bags (default OFF; opt-in via CF.ApplyToSecure)
	-- (Explicit manual override in CF.ContainerOverrides and ContainerSearch still work 100%; fast-loot hint/button protection stays unchanged)
	if ContainerWindow and ContainerWindow.IsContainerSecuredOrProtected then
		local isProt, hasOpl, isDragonNest = ContainerWindow.IsContainerSecuredOrProtected(containerId)
		if isProt then
			return CF.ApplyToSecure == true
		end
		if isDragonNest then
			return CF.ApplyToWorldChest == true
		end
		if not hasOpl then
			-- Fail-safe until container/parent OPL arrives; watch & auto-refresh once genuine world chest is confirmed
			if ContainerWindow.WatchContainerProtOpl then
				ContainerWindow.WatchContainerProtOpl(containerId)
			end
			return false
		end
	end
	return CF.ApplyToWorldChest == true
end

-- Returns true ONLY for loot containers (Corpses / Treasure Chests / Dragon's Nests) — NEVER player backpack, bank, or house secures
function CF.IsLootContainerForHint(containerId)
	if not CF.ShowTooltipHint then return false end
	containerId = tonumber(containerId) or 0
	if containerId == 0 then return false end
	if not CF.ShouldFilterContainer(containerId) then return false end

	if ContainerWindow and ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(containerId) then
		return false
	end
	if ContainerWindow and ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(containerId) then
		return false
	end
	if ContainerWindow and ((ContainerWindow.IsPlayerBankContainer and ContainerWindow.IsPlayerBankContainer(containerId))
		or (ContainerWindow.IsInPlayerBankHierarchy and ContainerWindow.IsInPlayerBankHierarchy(containerId))
		or (ContainerWindow.PlayerBank and ContainerWindow.PlayerBank == containerId))
	then
		return false
	end
	if DoesPlayerHaveItem and DoesPlayerHaveItem(containerId) == true then
		return false
	end
	if ContainerWindow and ContainerWindow.IsContainerSecuredOrProtected then
		local isProt = ContainerWindow.IsContainerSecuredOrProtected(containerId)
		if isProt then return false end
	end
	return true
end

local function EnqueueItemOpl(containerId, objectId)
	if not objectId or objectId == 0 then return end
	if CF.PendingRegOpl[objectId] then
		if type(CF.PendingRegOpl[objectId]) == "table" and containerId and containerId ~= 0 then
			CF.PendingRegOpl[objectId].cid = containerId
		end
		CF.OplQueueMap[objectId] = containerId
		return
	end
	if CF.OplQueueMap[objectId] then
		CF.OplQueueMap[objectId] = containerId
		return
	end
	CF.OplQueueMap[objectId] = containerId
	CF.OplQueueTail = CF.OplQueueTail + 1
	CF.OplQueueList[CF.OplQueueTail] = objectId
end

-- [BUG-268] Public shared zero-leak OPL cache & queue API for ContainerSearch (100% shared cache, zero duplicate parsing)
function CF.RequestItemOpl(objectId, containerId)
	EnqueueItemOpl(tonumber(containerId) or 0, tonumber(objectId) or 0)
end

function CF.GetParsedItem(objectId, itemInfo, containerId, enqueueIfMissing)
	objectId = tonumber(objectId) or 0
	if objectId == 0 then return nil, false end

	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local propData = GetLiveOrCachedPropData(objectId)
	local oplCount = (propData and propData.PropertiesList and #propData.PropertiesList) or 0

	local parsed = CF.ParsedCache[objectId]
	local Ent = Artemis and (Artemis.Entertainment or Artemis.EntertainmentHub)
	local needAppraise = (parsed ~= nil and parsed.appraised == false and Ent ~= nil and Ent.AppraiseFromLines ~= nil)
	if oplCount > 0 and (not parsed or parsed.oplTimedOut or parsed.oplCount ~= oplCount or needAppraise) then
		local okP, resP = pcall(ParseItemPropertiesOnce, objectId, itemInfo, propData)
		CF.OplQueueMap[objectId] = nil
		SafeUnregisterFilterOpl(objectId)
		parsed = okP and resP or nil
	elseif parsed and parsed.oplTimedOut and now >= (parsed.fallbackExpireAt or 0) then
		CF.ParsedCache[objectId] = nil
		CF.EvalCache[objectId] = nil
		CF.ParsedCacheCount = math.max(0, (CF.ParsedCacheCount or 1) - 1)
		if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.EvictItemIndex then
			Artemis.ContainerSearch.EvictItemIndex(objectId)
		end
		parsed = nil
	end

	if not parsed then
		if enqueueIfMissing ~= false then
			EnqueueItemOpl(tonumber(containerId) or 0, objectId)
		end
		return nil, true
	end

	parsed.lastSeen = now
	return parsed, false
end

local function ShortJewelryBadge(bestLabel, rank)
	local rk = tostring(rank or "S")
	if rk == "B" or rk == "C" then
		return IsEn() and ("Rank" .. rk) or ("評価" .. rk)
	end
	if IsEn() then
		if bestLabel == "対人" then return "PvP" .. rk end
		if bestLabel == "戦士" then return "War" .. rk end
		if bestLabel == "メイジ・テイマー" then return "MT" .. rk end
		if bestLabel == "バード" then return "Brd" .. rk end
		if bestLabel == "窃盗(+20)" then return "Stl" .. rk end
		if bestLabel == "幸運" then return "Lck" .. rk end
		if bestLabel == "命中盾" then return "HCI" .. rk end
		if bestLabel == "メイジ" then return "Mag" .. rk end
		if bestLabel == "テイマー" then return "Tam" .. rk end
		return "Acc" .. rk
	end
	if bestLabel == "対人" then return "対人" .. rk end
	if bestLabel == "戦士" then return "戦士" .. rk end
	if bestLabel == "メイジ・テイマー" then return "魔テ" .. rk end
	if bestLabel == "バード" then return "詩" .. rk end
	if bestLabel == "窃盗(+20)" then return "盗" .. rk end
	if bestLabel == "幸運" then return "幸" .. rk end
	if bestLabel == "命中盾" then return "命中" .. rk end
	if bestLabel == "メイジ" then return "メ" .. rk end
	if bestLabel == "テイマー" then return "テ" .. rk end
	return "飾" .. rk
end

local function StoreEval(objectId, res)
	res.lastSeen = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	if res.oplTimedOut == nil then
		local p = CF.ParsedCache[objectId]
		res.oplTimedOut = (p ~= nil and p.oplTimedOut == true)
	end
	if not CF.EvalCache[objectId] then
		CF.EvalCacheCount = (CF.EvalCacheCount or 0) + 1
	end
	CF.EvalCache[objectId] = res
	EvictIfOverCap(CF.EvalCache, "EvalCacheCount")
	return res
end

function CF.EvaluateSlot(containerId, objectId, itemInfo)
	if not objectId or objectId == 0 or not CF.ShouldFilterContainer(containerId) then
		return nil
	end

	local now      = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local propData = GetLiveOrCachedPropData(objectId)
	local oplCount = (propData and propData.PropertiesList and #propData.PropertiesList) or 0

	local parsed = CF.ParsedCache[objectId]
	local Ent = Artemis and (Artemis.Entertainment or Artemis.EntertainmentHub)
	local needAppraise = (parsed ~= nil and parsed.appraised == false and Ent ~= nil and Ent.AppraiseFromLines ~= nil)
	if oplCount > 0 and (not parsed or parsed.oplTimedOut or parsed.oplCount ~= oplCount or needAppraise) then
		local okP, resP = pcall(ParseItemPropertiesOnce, objectId, itemInfo, propData)
		CF.OplQueueMap[objectId] = nil
		CF.EvalCache[objectId] = nil
		SafeUnregisterFilterOpl(objectId)
		parsed = okP and resP or nil
	elseif parsed and parsed.oplTimedOut and now >= (parsed.fallbackExpireAt or 0) then
		-- BUG-324: Expire timed-out fallback cache just like GetParsedItem so slots never lock permanently without highlight
		CF.ParsedCache[objectId] = nil
		CF.EvalCache[objectId] = nil
		CF.ParsedCacheCount = math.max(0, (CF.ParsedCacheCount or 1) - 1)
		if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.EvictItemIndex then
			Artemis.ContainerSearch.EvictItemIndex(objectId)
		end
		parsed = nil
	end

	local cached = CF.EvalCache[objectId]
	if cached and cached.rev == CF.ConfigRevision then
		if not cached.oplTimedOut and (oplCount == 0 or cached.oplCount == oplCount) then
			return cached
		elseif cached.oplTimedOut and parsed and parsed.oplTimedOut and now < (parsed.fallbackExpireAt or 0) then
			return cached
		end
	end

	if not parsed then
		EnqueueItemOpl(containerId, objectId)
		return {
			rev      = CF.ConfigRevision,
			oplCount = 0,
			pending  = true,
			matched  = false,
			dimmed   = false,
		}
	end

	parsed.lastSeen = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local rev = CF.ConfigRevision

	-- Priority 1: Exclude (Force Dim) Keyword — overrides everything
	local exKw = MatchesAnyKeyword(CF.ExcludeKeywords, parsed.nameLow, parsed.linesLow)
	if exKw then
		return StoreEval(objectId, {
			rev         = rev,
			oplCount    = parsed.oplCount,
			pending     = false,
			matched     = false,
			dimmed      = true,
			excluded    = true,
			badgeW      = W(IsEn() and "DIM" or "除外"),
			appraiseRes = parsed.appraiseRes,
		})
	end

	-- Priority 2: ★ Highlight Keyword (Crimson Red KW)
	local hiKw = MatchesAnyKeyword(CF.HighlightKeywords, parsed.nameLow, parsed.linesLow)
	if hiKw then
		return StoreEval(objectId, {
			rev         = rev,
			oplCount    = parsed.oplCount,
			pending     = false,
			matched     = true,
			dimmed      = false,
			highlighted = true,
			r = 255, g = 91, b = 110,
			badgeW      = W("KW"),
			appraiseRes = parsed.appraiseRes,
		})
	end

	-- Priority 3: Guaranteed Drops (5 checkboxes)
	if CF.Drops.maps and parsed.dropMap then
		return StoreEval(objectId, {
			rev = rev, oplCount = parsed.oplCount, pending = false, matched = true, dimmed = false,
			r = 44, g = 232, b = 216, badgeW = W("MAP"), appraiseRes = parsed.appraiseRes,
		})
	end
	if CF.Drops.scrolls and parsed.dropScroll then
		return StoreEval(objectId, {
			rev = rev, oplCount = parsed.oplCount, pending = false, matched = true, dimmed = false,
			r = 255, g = 104, b = 196, badgeW = W("SCR"), appraiseRes = parsed.appraiseRes,
		})
	end
	if CF.Drops.dragon and parsed.dropDragon then
		return StoreEval(objectId, {
			rev = rev, oplCount = parsed.oplCount, pending = false, matched = true, dimmed = false,
			r = 200, g = 118, b = 255, badgeW = W("NEST"), appraiseRes = parsed.appraiseRes,
		})
	end
	local isCursedEq = (parsed.appraiseRes and parsed.appraiseRes.isCursedEquip == true)
	if CF.Drops.artifact and parsed.dropArtifact and not isCursedEq then
		return StoreEval(objectId, {
			rev = rev, oplCount = parsed.oplCount, pending = false, matched = true, dimmed = false,
			r = 255, g = 212, b = 52, badgeW = W("AF"), appraiseRes = parsed.appraiseRes,
		})
	end
	if CF.Drops.stealable and parsed.dropStealable and not isCursedEq then
		return StoreEval(objectId, {
			rev = rev, oplCount = parsed.oplCount, pending = false, matched = true, dimmed = false,
			r = 104, g = 184, b = 255, badgeW = W("RARE"), appraiseRes = parsed.appraiseRes,
		})
	end

	-- Priority 4: Equipment Appraisal (Weapon / Armor / Shield / Accessory)
	if parsed.isEquip and parsed.appraiseRes then
		local ar = parsed.appraiseRes
		if ar.isCursedEquip then
			return StoreEval(objectId, {
				rev = rev, oplCount = parsed.oplCount, pending = false, matched = false,
				dimmed = (CF.DimUnmatched == true), appraiseRes = ar,
			})
		end
		if ar.catKey == "jewelry" then
			local ce = ar.customEval
			if CF.HighlightImbueBase and ce and ce.isBase then
				return StoreEval(objectId, {
					rev = rev, oplCount = parsed.oplCount, pending = false, matched = true, dimmed = false,
					r = 255, g = 212, b = 52, badgeW = W("BASE"), appraiseRes = ar,
				})
			end
			local reqJ = JEWEL_RANK_VAL[CF.JewelryMinRank or "S"] or 3
			local gotJ = (ce and JEWEL_RANK_VAL[ce.bestRank or "C"]) or 0
			if reqJ < 99 and gotJ >= reqJ then
				return StoreEval(objectId, {
					rev = rev, oplCount = parsed.oplCount, pending = false, matched = true, dimmed = false,
					r = 56, g = 216, b = 255, badgeW = W(ShortJewelryBadge(ce.bestLabel, ce.bestRank)), appraiseRes = ar,
				})
			end
			-- Low-rank accessory -> Dim
			return StoreEval(objectId, {
				rev = rev, oplCount = parsed.oplCount, pending = false, matched = false,
				dimmed = (CF.DimUnmatched == true), appraiseRes = ar,
			})
		else
			local reqE = EQUIP_GRADE_VAL[CF.EquipMinGrade or "S"] or 3
			local ce = ar.customEval
			local effGrade = (ce and ce.bestRank) or ar.grade or "C"
			local gotE = EQUIP_GRADE_VAL[effGrade] or 0
			if reqE < 99 and gotE >= reqE then
				local r, g, b, bd
				if effGrade == "SS" then
					r, g, b = 255, 212, 52
				elseif effGrade == "S" then
					r, g, b = 255, 138, 36
				else
					r, g, b = 56, 216, 255
				end
				if effGrade == "B" or effGrade == "C" then
					bd = IsEn() and ("Rank" .. effGrade) or ("評価" .. effGrade)
				else
					bd = (ce and ce.bestLabel) and ShortJewelryBadge(ce.bestLabel, effGrade) or tostring(effGrade)
				end
				return StoreEval(objectId, {
					rev = rev, oplCount = parsed.oplCount, pending = false, matched = true, dimmed = false,
					r = r, g = g, b = b, badgeW = W(bd), appraiseRes = ar,
				})
			end
			-- Low-rank weapon/armor/shield -> Dim
			return StoreEval(objectId, {
				rev = rev, oplCount = parsed.oplCount, pending = false, matched = false,
				dimmed = (CF.DimUnmatched == true), appraiseRes = ar,
			})
		end
	end

	-- Priority 5: Known common junk -> Dim (Gold Coin stays normal!)
	if parsed.isGold then
		return StoreEval(objectId, {
			rev = rev, oplCount = parsed.oplCount, pending = false, matched = false, dimmed = false, protected = true,
		})
	end
	if parsed.isJunk then
		return StoreEval(objectId, {
			rev = rev, oplCount = parsed.oplCount, pending = false, matched = false,
			dimmed = (CF.DimUnmatched == true),
		})
	end

	-- Priority 6: Unknown / First-Seen Event Item -> Safe Dimming protects at 100% normal brightness!
	return StoreEval(objectId, {
		rev       = rev,
		oplCount  = parsed.oplCount,
		pending   = false,
		matched   = false,
		dimmed    = (CF.DimUnmatched == true) and (CF.SafeDimming ~= true),
		protected = (CF.SafeDimming == true),
	})
end

function CF.ToggleContainerOverride(containerId)
	containerId = tonumber(containerId) or 0
	if containerId == 0 then return end
	local cur = CF.ShouldFilterContainer(containerId)
	CF.ContainerOverrides[containerId] = not cur
	CF.BumpRevisionAndRefresh()
end

-- BUG-575 (ML-06): Purge per-container filter override when transient/corpse containers close
function CF.ClearContainerOverride(containerId)
	if containerId and CF.ContainerOverrides then
		CF.ContainerOverrides[containerId] = nil
	end
end

function CF.ToggleDimUnmatched()
	CF.DimUnmatched = not CF.DimUnmatched
	CF.BumpRevisionAndRefresh()
end

function CF.GetSummaryTooltip(containerId, isEn)
	local active = CF.ShouldFilterContainer(containerId)
	local hiCnt  = #(CF.HighlightKeywords or {})
	local exCnt  = #(CF.ExcludeKeywords or {})
	if isEn then
		local st = active and (CF.SafeDimming and "ON (Safe Dim)" or "ON (Full Dim)") or "OFF (This Bag)"
		local title = string.format("Loot Filter: %s | Hi %d / Dim %d", st, hiCnt, exCnt)
		local body  = "Left-click: Toggle filter for this container\nRight-click: Open Loot Filter Settings\nAlt + Right-click on any item: Instant Dim / Highlight learn"
		return title, body
	end
	local st = active and (CF.SafeDimming and "ON（安全減光）" or "ON（通常減光）") or "OFF（この袋は無効）"
	local title = string.format("ルートフィルター: %s｜強調 %d件 / 除外 %d件", st, hiCnt, exCnt)
	local body  = "・左クリック: この袋のフィルター適用を切替\n・右クリック: ルートフィルター設定を開く\n・アイテム上で Alt+右クリック: 暗くする・★強調を即学習"
	return title, body
end

-- [BUG-321] Clear timed-out fallback cache entries so Search button can force clean re-fetch
function CF.ClearTimedOutCache(targetObjectIds)
	local cleared = 0
	if type(targetObjectIds) == "table" then
		for oid, _ in pairs(targetObjectIds) do
			local p = CF.ParsedCache[oid]
			if p and p.oplTimedOut then
				CF.ParsedCache[oid] = nil
				CF.EvalCache[oid] = nil
				CF.ParsedCacheCount = math.max(0, (CF.ParsedCacheCount or 1) - 1)
				if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.EvictItemIndex then
					Artemis.ContainerSearch.EvictItemIndex(oid)
				end
				cleared = cleared + 1
			end
		end
	else
		for oid, p in pairs(CF.ParsedCache) do
			if p and p.oplTimedOut then
				CF.ParsedCache[oid] = nil
				CF.EvalCache[oid] = nil
				CF.ParsedCacheCount = math.max(0, (CF.ParsedCacheCount or 1) - 1)
				if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.EvictItemIndex then
					Artemis.ContainerSearch.EvictItemIndex(oid)
				end
				cleared = cleared + 1
			end
		end
	end
	return cleared
end

-- [BUG-321] Auto-recover timed-out/unparsed items immediately when hover/background OPL arrives
function CF.NotifyLiveOplArrived(objectId, livePropData)
	objectId = tonumber(objectId) or 0
	if objectId == 0 then return false end
	local propData = (type(livePropData) == "table" and type(livePropData.PropertiesList) == "table" and #livePropData.PropertiesList > 0)
		and livePropData
		or GetLiveOrCachedPropData(objectId)
	if not propData then return false end
	local oplCount = (propData.PropertiesList and #propData.PropertiesList) or 0
	if oplCount <= 0 then return false end

	local existing = CF.ParsedCache[objectId]
	if existing and not existing.oplTimedOut and existing.oplCount == oplCount then
		return false
	end

	CF.OplQueueMap[objectId] = nil
	SafeUnregisterFilterOpl(objectId)
	local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
	local okP, resP = pcall(ParseItemPropertiesOnce, objectId, oInfo, propData)
	if not okP or not resP then
		return false
	end
	CF.EvalCache[objectId] = nil
	-- BUG-324: Immediately redraw open container's Loot Filter visuals (SCR/AF/etc.) when hover/live OPL recovers an item
	if ContainerWindow and ContainerWindow.RefreshContainerFilterVisuals and ContainerWindow.OpenContainers then
		local refreshedCid = 0
		if ContainerWindow.ResolveParentContainerId then
			local pCid = tonumber(ContainerWindow.ResolveParentContainerId(objectId)) or 0
			if pCid > 0 and ContainerWindow.OpenContainers[pCid] then
				refreshedCid = pCid
				pcall(ContainerWindow.RefreshContainerFilterVisuals, pCid)
			end
		end
		if refreshedCid == 0 then
			for openCid, _ in pairs(ContainerWindow.OpenContainers) do
				local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[openCid]
				if cData and cData.ContainedItems then
					local maxK = math.max(tonumber(cData.numItems) or 0, #cData.ContainedItems)
					for k = 1, maxK do
						local ent = cData.ContainedItems[k]
						if ent and tonumber(ent.objectId) == objectId then
							pcall(ContainerWindow.RefreshContainerFilterVisuals, openCid)
							refreshedCid = openCid
							break
						end
					end
				end
				if refreshedCid ~= 0 then break end
			end
		end
	end
	if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.OnItemOplRefreshed then
		pcall(Artemis.ContainerSearch.OnItemOplRefreshed, objectId)
	end
	if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.OnItemOplReady then
		pcall(Artemis.RareDropAlert.OnItemOplReady, 0, objectId, propData)
	end
	return true
end

----------------------------------------------------------------
-- 5. Throttled Zero-Leak Async OPL Queue & Periodic TTL Sweep
----------------------------------------------------------------
function CF.ProcessOplQueue()
	if CF.OplQueueHead > CF.OplQueueTail and next(CF.PendingRegOpl) == nil and next(CF.DirtyContainers) == nil then
		return
	end

	local now          = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local maxInFlight  = CF.MAX_INFLIGHT_OPL or 10
	local budget       = CF.OPL_TICK_BUDGET  or 4
	local timeoutSec   = CF.OPL_TIMEOUT_SEC  or 3.0
	local maxRetries   = CF.OPL_MAX_RETRIES  or 2
	local anyZeroCidDirty = false
	local inFlightCount   = 0

	-- Pass 1: Collect completed in-flight OPLs and pace-retry expired ones within budget
	for oid, entry in pairs(CF.PendingRegOpl) do
		local expAt   = (type(entry) == "table" and entry.expAt) or tonumber(entry) or 0
		local retries = (type(entry) == "table" and entry.retries) or 0
		local cid     = (type(entry) == "table" and entry.cid) or CF.OplQueueMap[oid] or 0
		local propData = GetLiveOrCachedPropData(oid)
		if propData then
			local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
			local okP, resP = pcall(ParseItemPropertiesOnce, oid, objInfo, propData)
			if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.OnItemOplReady then
				pcall(Artemis.RareDropAlert.OnItemOplReady, cid, oid, propData)
			end
			CF.OplQueueMap[oid] = nil
			SafeUnregisterFilterOpl(oid)
			if not okP or not resP then
				StoreFallbackParsedItem(oid, now)
			end
			CF.EvalCache[oid] = nil
			if cid and cid ~= 0 then
				CF.DirtyContainers[cid] = true
			else
				anyZeroCidDirty = true
			end
		elseif now > expAt then
			if retries < maxRetries and RegisterWindowData and WindowData and WindowData.ItemProperties then
				if budget > 0 then
					if not IsProtectedOplObject(oid) and UnregisterWindowData then
						pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
					end
					pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
					budget = budget - 1
					if type(entry) == "table" then
						entry.retries = retries + 1
						entry.expAt   = now + timeoutSec
						entry.cid     = cid
					else
						CF.PendingRegOpl[oid] = { expAt = now + timeoutSec, retries = 1, cid = cid }
					end
				end
				inFlightCount = inFlightCount + 1
			else
				if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.OnItemOplReady then
					pcall(Artemis.RareDropAlert.OnItemOplReady, cid, oid, nil, true)
				end
				CF.OplQueueMap[oid] = nil
				SafeUnregisterFilterOpl(oid)
				StoreFallbackParsedItem(oid, now)
				CF.EvalCache[oid] = nil
				if cid and cid ~= 0 then
					CF.DirtyContainers[cid] = true
				else
					anyZeroCidDirty = true
				end
			end
		else
			inFlightCount = inFlightCount + 1
		end
	end

	-- Pass 2: Drain queued OPLs using sliding window (cache hits parse immediately; new requests obey MAX_INFLIGHT_OPL & budget)
	local cachedParseBudget = 16
	while CF.OplQueueHead <= CF.OplQueueTail do
		local oid = CF.OplQueueList[CF.OplQueueHead]
		if not oid or oid == 0 then
			CF.OplQueueList[CF.OplQueueHead] = nil
			CF.OplQueueHead = CF.OplQueueHead + 1
		elseif CF.PendingRegOpl[oid] then
			CF.OplQueueList[CF.OplQueueHead] = nil
			CF.OplQueueHead = CF.OplQueueHead + 1
		else
			local cid = CF.OplQueueMap[oid] or 0
			local propData = GetLiveOrCachedPropData(oid)
			if propData then
				CF.OplQueueList[CF.OplQueueHead] = nil
				CF.OplQueueHead = CF.OplQueueHead + 1
				local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
				local okP, resP = pcall(ParseItemPropertiesOnce, oid, objInfo, propData)
				CF.OplQueueMap[oid] = nil
				SafeUnregisterFilterOpl(oid)
				if not okP or not resP then
					StoreFallbackParsedItem(oid, now)
				end
				CF.EvalCache[oid] = nil
				if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.OnItemOplReady then
					pcall(Artemis.RareDropAlert.OnItemOplReady, cid, oid, propData)
				end
				if cid ~= 0 then
					CF.DirtyContainers[cid] = true
				else
					anyZeroCidDirty = true
				end
				cachedParseBudget = cachedParseBudget - 1
				if cachedParseBudget <= 0 then
					break
				end
			else
				-- Requires a new network OPL registration: enforce sliding window cap & per-tick budget
				if budget <= 0 or inFlightCount >= maxInFlight then
					break
				end
				CF.OplQueueList[CF.OplQueueHead] = nil
				CF.OplQueueHead = CF.OplQueueHead + 1
				if RegisterWindowData and WindowData and WindowData.ItemProperties then
					pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
					CF.PendingRegOpl[oid] = { expAt = now + timeoutSec, retries = 0, cid = cid }
					budget = budget - 1
					inFlightCount = inFlightCount + 1
				else
					CF.OplQueueMap[oid] = nil
					StoreFallbackParsedItem(oid, now)
					CF.EvalCache[oid] = nil
					if cid ~= 0 then
						CF.DirtyContainers[cid] = true
					else
						anyZeroCidDirty = true
					end
				end
			end
		end
	end
	if CF.OplQueueHead > CF.OplQueueTail then
		CF.OplQueueHead = 1
		CF.OplQueueTail = 0
		CF.OplQueueList = {}
	end

	local anyDirty = anyZeroCidDirty
	local jbfCid = (Artemis and Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.VIRTUAL_CID) or -9001
	for cid, _ in pairs(CF.DirtyContainers) do
		CF.DirtyContainers[cid] = nil
		anyDirty = true
		if cid == jbfCid then
			if Artemis and Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.OnOplUpdated then
				pcall(Artemis.JewelryBoxFilter.OnOplUpdated)
			end
		elseif ContainerWindow and ContainerWindow.RefreshContainerFilterVisuals then
			pcall(ContainerWindow.RefreshContainerFilterVisuals, cid)
		end
		if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.OnOplArrived then
			pcall(Artemis.ContainerSearch.OnOplArrived, cid)
		end
	end
	if anyDirty and Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.OnOplBatchDone then
		pcall(Artemis.ContainerSearch.OnOplBatchDone, anyZeroCidDirty)
	end
end

function CF.SweepStaleCaches()
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local expiredTimedOut = nil
	for oid, p in pairs(CF.ParsedCache) do
		if not p or (now - (p.lastSeen or 0)) > 180 then
			CF.ParsedCache[oid] = nil
			CF.EvalCache[oid] = nil
			CF.ParsedCacheCount = math.max(0, (CF.ParsedCacheCount or 1) - 1)
			if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.EvictItemIndex then
				Artemis.ContainerSearch.EvictItemIndex(oid)
			end
		elseif p.oplTimedOut and now >= (p.fallbackExpireAt or 0) then
			CF.ParsedCache[oid] = nil
			CF.EvalCache[oid] = nil
			CF.ParsedCacheCount = math.max(0, (CF.ParsedCacheCount or 1) - 1)
			if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.EvictItemIndex then
				Artemis.ContainerSearch.EvictItemIndex(oid)
			end
			if not expiredTimedOut then expiredTimedOut = {} end
			expiredTimedOut[oid] = true
		end
	end
	-- BUG-324: Auto re-enqueue expired timed-out items still visible inside open filtered containers
	if expiredTimedOut and ContainerWindow and ContainerWindow.OpenContainers then
		for openCid, _ in pairs(ContainerWindow.OpenContainers) do
			if CF.ShouldFilterContainer(openCid) then
				local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[openCid]
				if cData and cData.ContainedItems then
					local maxK = math.max(tonumber(cData.numItems) or 0, #cData.ContainedItems)
					for k = 1, maxK do
						local ent = cData.ContainedItems[k]
						local oid = ent and tonumber(ent.objectId) or 0
						if oid > 0 and expiredTimedOut[oid] then
							EnqueueItemOpl(openCid, oid)
						end
					end
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 6. Alt + Right-Click Instant Learning Mini-Menu
----------------------------------------------------------------
function CF.CloseQuickMenu()
	CF._QuickMenuState = nil
	if DoesWindowNameExist(CF.QUICK_MENU_NAME) then
		WindowSetShowing(CF.QUICK_MENU_NAME, false)
	end
end

local function EnsureQuickMenuWindow()
	local UI = Artemis and Artemis.UI
	if not UI then return false end
	local win = CF.QUICK_MENU_NAME
	if DoesWindowNameExist(win) then return true end

	UI.CreateWindow({
		name       = win,
		width      = 274,
		height     = 94,
		point      = "topleft",
		x          = 300,
		y          = 300,
		visible    = false,
		movable    = false,
		savePos    = false,
		layer      = "popup",
		showAccent = true,
	})
	CF._QuickLblTitle = UI.CreateLabel(win, win .. "Title", {
		x = 10, y = 6, width = 230, height = 18,
		font = "UO_Chat_UMEGOTHIC_11pt", fontScale = 0.86,
		color = { r = 248, g = 224, b = 132 },
		text = "",
	})
	UI.CreateButton(win, win .. "BtnClose", {
		x = 246, y = 4, width = 22, height = 20,
		text = "X", style = "danger", noStripe = true,
		tooltip = "ミニメニューを閉じる",
		onClick = function() CF.CloseQuickMenu() end,
	})
	CF._QuickBtn1 = UI.CreateButton(win, win .. "Btn1", {
		x = 10, y = 28, width = 254, height = 26,
		text = "", style = "default", noStripe = true, align = "left", labelX = 10,
		font = "UO_Chat_UMEGOTHIC_11pt", fontScale = 0.88,
		tooltip = "このアイテムのルートフィルター学習状態を即座に更新します",
		onClick = function()
			local st = CF._QuickMenuState
			if st and st.act1 then st.act1() end
			CF.CloseQuickMenu()
		end,
	})
	CF._QuickBtn2 = UI.CreateButton(win, win .. "Btn2", {
		x = 10, y = 58, width = 254, height = 26,
		text = "", style = "default", noStripe = true, align = "left", labelX = 10,
		font = "UO_Chat_UMEGOTHIC_11pt", fontScale = 0.88,
		tooltip = "このアイテムのルートフィルター学習状態を即座に更新します",
		onClick = function()
			local st = CF._QuickMenuState
			if st and st.act2 then st.act2() end
			CF.CloseQuickMenu()
		end,
	})
	return true
end

function CF.OpenQuickLearnMenu(containerId, objectId, rawItemName)
	local kw = CF.NormalizeItemKeyword(rawItemName)
	if kw == "" and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId] then
		kw = CF.NormalizeItemKeyword(WindowData.ObjectInfo[objectId].name)
	end
	if kw == "" then
		local parsed = CF.ParsedCache[objectId]
		if parsed and parsed.name then kw = CF.NormalizeItemKeyword(parsed.name) end
	end
	if kw == "" then
		NotifyToast("アイテム名を取得できませんでした。少し待ってから再試行してください。", "Could not read item name yet.")
		return
	end
	if not EnsureQuickMenuWindow() then return end

	local UI = Artemis.UI
	local win = CF.QUICK_MENU_NAME
	local state, matchedKw = CF.GetItemKeywordState(kw)
	local en = IsEn()

	local shortNm = kw
	if #shortNm > 26 then shortNm = string.sub(shortNm, 1, 24) .. ".." end
	UI.SetText(CF._QuickLblTitle, (en and "Learn: " or "対象: ") .. shortNm, { r = 248, g = 224, b = 132 })

	local act1, act2
	if state == "exclude" then
		UI.SetButtonStyle(CF._QuickBtn1, "primary", en and "✕ Remove from Exclude (Restore)" or "✕ 除外を解除する（通常表示へ戻す）")
		UI.SetButtonStyle(CF._QuickBtn2, "danger",  en and "★ Switch to Highlight List" or "★ 強調リストへ切り替える")
		act1 = function() CF.RemoveExcludeKeyword(matchedKw or kw) end
		act2 = function() CF.AddHighlightKeyword(kw) end
	elseif state == "highlight" then
		UI.SetButtonStyle(CF._QuickBtn1, "primary", en and "✕ Remove from Highlight" or "✕ 強調を解除する")
		UI.SetButtonStyle(CF._QuickBtn2, "default", en and "● Switch to Exclude (Dim)" or "● 暗くする（除外）へ切り替える")
		act1 = function() CF.RemoveHighlightKeyword(matchedKw or kw) end
		act2 = function() CF.AddExcludeKeyword(kw) end
	else
		UI.SetButtonStyle(CF._QuickBtn1, "default", en and "● Dim this item (Add to Exclude)" or "● このアイテムを暗くする（除外へ追加）")
		UI.SetButtonStyle(CF._QuickBtn2, "danger",  en and "★ Highlight this item (Add KW)" or "★ このアイテムを強調する（強調へ追加）")
		act1 = function() CF.AddExcludeKeyword(kw) end
		act2 = function() CF.AddHighlightKeyword(kw) end
	end
	CF._QuickMenuState = { kw = kw, act1 = act1, act2 = act2 }

	local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local mx = (SystemData and SystemData.MousePosition and SystemData.MousePosition.x or 400) / scale
	local my = (SystemData and SystemData.MousePosition and SystemData.MousePosition.y or 300) / scale
	local sw = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x or 1280) / scale
	local sh = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y or 720) / scale
	local px = math.max(8, math.min(sw - 282, math.floor(mx + 12)))
	local py = math.max(8, math.min(sh - 102, math.floor(my + 8)))

	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", px, py)
	WindowSetShowing(win, true)
end

----------------------------------------------------------------
-- 7. Target-Click Keyword Addition (🎯 指定で追加)
----------------------------------------------------------------
function CF.OnTargetAddReceived()
	local mode = CF._TargetAddMode
	if not mode then return end
	CF._TargetAddMode = nil
	local tid = SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId) or 0
	if tid <= 0 then return end

	local nm = ""
	if WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[tid] and WindowData.ObjectInfo[tid].name then
		nm = S(WindowData.ObjectInfo[tid].name)
	end
	if nm == "" and ItemProperties and ItemProperties.GetObjectProperties then
		local ok, list = pcall(ItemProperties.GetObjectProperties, tid, nil, "ContainerFilter.TargetAdd")
		if ok and type(list) == "table" and list[1] then nm = S(list[1]) end
	end
	if nm == "" then
		NotifyToast("対象アイテム名を取得できませんでした。", "Could not read target item name.")
		return
	end
	if mode == "highlight" then
		CF.AddHighlightKeyword(nm)
	else
		CF.AddExcludeKeyword(nm)
	end
end

function CF.StartTargetAddKeyword(mode)
	CF._TargetAddMode = mode
	if not DoesWindowNameExist(CF.TARGET_EVT_WIN) then
		CreateWindowFromTemplate(CF.TARGET_EVT_WIN, "ArtemisSolidRectTemplate", "Root")
		WindowSetShowing(CF.TARGET_EVT_WIN, false)
		WindowRegisterEventHandler(CF.TARGET_EVT_WIN, SystemData.Events.TARGET_SEND_ID_CLIENT, "Artemis.ContainerFilter.OnTargetAddReceived")
	end
	if RequestTargetInfo then
		pcall(RequestTargetInfo)
		if mode == "highlight" then
			NotifyToast("★ 強調リストへ追加するアイテムをクリックしてください。", "Click an item to add to the Highlight list.")
		else
			NotifyToast("● 除外(暗転)リストへ追加するアイテムをクリックしてください。", "Click an item to add to the Exclude (Dim) list.")
		end
	end
end

----------------------------------------------------------------
-- 8. Simple 1-Screen Modern Flat Settings Window (BUG-061 Mock)
----------------------------------------------------------------
local MAX_CHIPS_PER_LIST = 6

local function EnsureSettingsWindow()
	local UI = Artemis and Artemis.UI
	if not UI then return false end
	local win = CF.WIN_NAME
	if DoesWindowNameExist(win) then return true end

	local W_WIN, H_WIN = 604, 628
	UI.CreateWindow({
		name       = win,
		width      = W_WIN,
		height     = H_WIN,
		point      = "center",
		x          = 0,
		y          = 0,
		visible    = false,
		movable    = true,
		savePos    = true,
		showAccent = true,
	})

	local ui = {}
	CF.UIControls = ui

	-- Header
	ui.lblTitle = UI.CreateLabel(win, win .. "Title", {
		x = 14, y = 10, width = 396, height = 22,
		font = "UO_DefaultText", fontScale = 0.88,
		color = { r = 248, g = 232, b = 178 },
		text = "ルートフィルター設定",
	})
	ui.btnMaster = UI.CreateButton(win, win .. "BtnMaster", {
		x = 438, y = 8, width = 122, height = 24,
		text = "フィルター: ON", style = "success", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "ルートフィルター全体の ON / OFF を切り替えます",
		onClick = function()
			CF.Enabled = not CF.Enabled
			CF.BumpRevisionAndRefresh()
		end,
	})
	ui.btnClose = UI.CreateButton(win, win .. "BtnClose", {
		x = W_WIN - 34, y = 8, width = 24, height = 24,
		text = "X", style = "danger", noStripe = true,
		tooltip = "設定ウィンドウを閉じます",
		onClick = function() CF.CloseWindow() end,
	})

	-- ============================================================
	-- Section 1: 鑑定ランク基準（装備の自動ハイライト）
	-- ============================================================
	UI.CreateCard(win, win .. "CardSec1", {
		x = 12, y = 40, width = 580, height = 116, noStripe = true,
	})
	ui.lblSec1 = UI.CreateLabel(win, win .. "Sec1", {
		x = 22, y = 46, width = 556, height = 18,
		font = "UO_DefaultText", fontScale = 0.82,
		color = { r = 135, g = 212, b = 255 },
		text = "① 鑑定ランク基準（装備の自動ハイライト）",
	})
	local y = 68
	ui.lblEqCap = UI.CreateLabel(win, win .. "EqCap", {
		x = 24, y = y + 3, width = 88, height = 18,
		font = "UO_DefaultText", fontScale = 0.78,
		text = "武器・防具",
	})
	local eqChoices = {
		{ id = "OFF", lbl = "OFF",   bw = 104 },
		{ id = "SS",  lbl = "SSのみ", bw = 104 },
		{ id = "S",   lbl = "S以上",  bw = 104 },
		{ id = "A",   lbl = "A以上",  bw = 104 },
	}
	ui.eqBtns = {}
	local bx = 118
	for i = 1, #eqChoices do
		local c = eqChoices[i]
		ui.eqBtns[c.id] = UI.CreateButton(win, win .. "Eq_" .. c.id, {
			x = bx, y = y, width = c.bw, height = 24,
			text = c.lbl, style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.78,
			tooltip = "武器・防具をハイライトする最低鑑定ランクを設定します",
			onClick = function()
				CF.EquipMinGrade = c.id
				CF.BumpRevisionAndRefresh()
			end,
		})
		bx = bx + c.bw + 6
	end

	y = 96
	ui.lblJwCap = UI.CreateLabel(win, win .. "JwCap", {
		x = 24, y = y + 3, width = 88, height = 18,
		font = "UO_DefaultText", fontScale = 0.78,
		text = "アクセサリ",
	})
	local jwChoices = {
		{ id = "OFF", lbl = "OFF" },
		{ id = "SS",  lbl = "SSのみ" },
		{ id = "S",   lbl = "S以上" },
		{ id = "A",   lbl = "A以上" },
	}
	ui.jwBtns = {}
	bx = 118
	for i = 1, #jwChoices do
		local c = jwChoices[i]
		local bw = 104
		ui.jwBtns[c.id] = UI.CreateButton(win, win .. "Jw_" .. c.id, {
			x = bx, y = y, width = bw, height = 24,
			text = c.lbl, style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.78,
			tooltip = "アクセサリ（職別・対人評価）をハイライトする最低ランクを設定します",
			onClick = function()
				CF.JewelryMinRank = c.id
				CF.BumpRevisionAndRefresh()
			end,
		})
		bx = bx + bw + 6
	end

	y = 124
	ui.btnImbueBase = UI.CreateButton(win, win .. "ChkImbueBase", {
		x = 22, y = y, width = 560, height = 24,
		text = "[✓] 錬成ベース（アクセ SSI 10%・上限超え天然素材）を常に強調",
		style = "default", flatNav = true, noStripe = true, align = "left", labelX = 12,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "未錬成の速度10%アクセや上限超え天然素材を常に金枠 [BASE] で強調します",
		onClick = function()
			CF.HighlightImbueBase = not CF.HighlightImbueBase
			CF.BumpRevisionAndRefresh()
		end,
	})

	-- ============================================================
	-- Section 2: 確定ドロップ（5項目チェック）
	-- ============================================================
	UI.CreateCard(win, win .. "CardSec2", {
		x = 12, y = 164, width = 580, height = 106, noStripe = true,
	})
	ui.lblSec2 = UI.CreateLabel(win, win .. "Sec2", {
		x = 22, y = 170, width = 556, height = 18,
		font = "UO_DefaultText", fontScale = 0.82,
		color = { r = 135, g = 212, b = 255 },
		text = "② 確定ドロップ（5項目チェック）",
	})
	y = 192
	local dropDefs = {
		{ key = "artifact",  lbl = "固有 AF",                    tip = "固有アーティファクト（AF強度・AFレベル付き）を金枠 [AF] で強調します（ランダム伝説級・シャード帰属のみのマジック品は①の鑑定ランクで判定）" },
		{ key = "scrolls",   lbl = "パワスク・超越・チラシ",     tip = "パワースクロール・超越・活性・マスタリー入門書を桃枠 [SCR] で強調します" },
		{ key = "maps",      lbl = "宝の地図・竜の巣・SOS",      tip = "宝の地図・竜の巣の地図・SOSボトルを水色枠 [MAP] で強調します" },
		{ key = "dragon",    lbl = "竜の卵・アンブラ・DH",       tip = "竜の卵・アンブラスケイル・DH隠し宝箱ドロップを紫枠 [NEST] で強調します" },
		{ key = "stealable", lbl = "盗みレア・秘宝アイテム",     tip = "町盗みレア・秘宝アイテムを青枠 [RARE] で強調します" },
	}
	ui.dropBtns = {}
	for i = 1, #dropDefs do
		local d = dropDefs[i]
		local colIdx = (i - 1) % 2
		local rowIdx = math.floor((i - 1) / 2)
		ui.dropBtns[d.key] = UI.CreateButton(win, win .. "Drop_" .. d.key, {
			x = 22 + colIdx * 282, y = y + rowIdx * 24, width = 276, height = 22,
			text = "[✓] " .. d.lbl, style = "default", flatNav = true, noStripe = true, align = "left", labelX = 12,
			font = "UO_DefaultText", fontScale = 0.78,
			tooltip = d.tip,
			onClick = function()
				CF.Drops[d.key] = not CF.Drops[d.key]
				CF.BumpRevisionAndRefresh()
			end,
		})
	end

	-- ============================================================
	-- Section 3: キーワード学習リスト（★強調 / ●除外）
	-- ============================================================
	UI.CreateCard(win, win .. "CardSec3", {
		x = 12, y = 278, width = 580, height = 178, noStripe = true,
	})
	ui.lblSec3 = UI.CreateLabel(win, win .. "Sec3", {
		x = 22, y = 284, width = 556, height = 18,
		font = "UO_DefaultText", fontScale = 0.82,
		color = { r = 135, g = 212, b = 255 },
		text = "③ キーワード学習リスト（Alt+右クリックでも自動追記）",
	})

	-- 3A: Highlight List
	y = 306
	ui.lblHiTitle = UI.CreateLabel(win, win .. "HiTitle", {
		x = 22, y = y + 3, width = 178, height = 18,
		font = "UO_DefaultText", fontScale = 0.78,
		color = { r = 255, g = 110, b = 128 },
		text = "★ 強調ワード（赤枠 KW）",
	})
	ui.edtHi = UI.CreateEditBox(win, win .. "EdtHi", {
		x = 204, y = y, width = 148, height = 22, text = "",
		template = "ArtemisCrispEditBoxTemplate", font = "UO_Chat_UMEGOTHIC_13pt",
	})
	ui.btnHiAdd = UI.CreateButton(win, win .. "BtnHiAdd", {
		x = 356, y = y, width = 48, height = 22,
		text = "追加", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.76,
		tooltip = "入力欄の文字を ★強調ワードへ追加します",
		onClick = function()
			if ui.edtHi then
				local txt = S(UI.GetEditBoxText(ui.edtHi))
				if CF.AddHighlightKeyword(txt) then
					UI.SetEditBoxText(ui.edtHi, "")
				end
			end
		end,
	})
	ui.btnHiTarget = UI.CreateButton(win, win .. "BtnHiTgt", {
		x = 408, y = y, width = 114, height = 22,
		text = "+ 指定で追加", style = "primary", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.76,
		tooltip = "ゲーム内のアイテムをターゲット指定して ★強調ワードへ登録します",
		onClick = function() CF.StartTargetAddKeyword("highlight") end,
	})
	ui.btnHiClear = UI.CreateButton(win, win .. "BtnHiClr", {
		x = 526, y = y, width = 56, height = 22,
		text = "全消去", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.74,
		tooltip = "★強調ワードをすべて削除します",
		onClick = function()
			CF.HighlightKeywords = {}
			CF.BumpRevisionAndRefresh()
		end,
	})

	y = 332
	ui.hiChips = {}
	for i = 1, MAX_CHIPS_PER_LIST do
		local cIdx = (i - 1) % 3
		local rIdx = math.floor((i - 1) / 3)
		ui.hiChips[i] = UI.CreateButton(win, win .. "HiChip" .. i, {
			x = 22 + cIdx * 188, y = y + rIdx * 23, width = 182, height = 21,
			text = "", style = "danger", noStripe = true, align = "left", labelX = 6,
			font = "UO_DefaultText", fontScale = 0.74,
			tooltip = "クリックでこの強調ワードを削除します",
			onClick = function()
				local kw = CF.HighlightKeywords[i]
				if kw then CF.RemoveHighlightKeyword(kw) end
			end,
		})
	end
	ui.lblHiEmpty = UI.CreateLabel(win, win .. "HiEmpty", {
		x = 26, y = y + 2, width = 548, height = 18,
		font = "UO_DefaultText", fontScale = 0.76,
		color = { r = 148, g = 160, b = 178 },
		text = "（未登録 — アイテム上で Alt+右クリック または + 指定で追加）",
	})

	-- 3B: Exclude List
	y = 382
	ui.lblExTitle = UI.CreateLabel(win, win .. "ExTitle", {
		x = 22, y = y + 3, width = 178, height = 18,
		font = "UO_DefaultText", fontScale = 0.78,
		color = { r = 180, g = 192, b = 210 },
		text = "● 暗くする・除外ワード",
	})
	ui.edtEx = UI.CreateEditBox(win, win .. "EdtEx", {
		x = 204, y = y, width = 148, height = 22, text = "",
		template = "ArtemisCrispEditBoxTemplate", font = "UO_Chat_UMEGOTHIC_13pt",
	})
	ui.btnExAdd = UI.CreateButton(win, win .. "BtnExAdd", {
		x = 356, y = y, width = 48, height = 22,
		text = "追加", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.76,
		tooltip = "入力欄の文字を ●除外(暗転)ワードへ追加します",
		onClick = function()
			if ui.edtEx then
				local txt = S(UI.GetEditBoxText(ui.edtEx))
				if CF.AddExcludeKeyword(txt) then
					UI.SetEditBoxText(ui.edtEx, "")
				end
			end
		end,
	})
	ui.btnExTarget = UI.CreateButton(win, win .. "BtnExTgt", {
		x = 408, y = y, width = 114, height = 22,
		text = "+ 指定で追加", style = "primary", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.76,
		tooltip = "ゲーム内のアイテムをターゲット指定して ●除外(暗転)ワードへ登録します",
		onClick = function() CF.StartTargetAddKeyword("exclude") end,
	})
	ui.btnExClear = UI.CreateButton(win, win .. "BtnExClr", {
		x = 526, y = y, width = 56, height = 22,
		text = "全消去", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.74,
		tooltip = "●除外ワードをすべて削除します",
		onClick = function()
			CF.ExcludeKeywords = {}
			CF.BumpRevisionAndRefresh()
		end,
	})

	y = 408
	ui.exChips = {}
	for i = 1, MAX_CHIPS_PER_LIST do
		local cIdx = (i - 1) % 3
		local rIdx = math.floor((i - 1) / 3)
		ui.exChips[i] = UI.CreateButton(win, win .. "ExChip" .. i, {
			x = 22 + cIdx * 188, y = y + rIdx * 23, width = 182, height = 21,
			text = "", style = "default", noStripe = true, align = "left", labelX = 6,
			font = "UO_DefaultText", fontScale = 0.74,
			tooltip = "クリックでこの除外ワードを削除します",
			onClick = function()
				local kw = CF.ExcludeKeywords[i]
				if kw then CF.RemoveExcludeKeyword(kw) end
			end,
		})
	end
	ui.lblExEmpty = UI.CreateLabel(win, win .. "ExEmpty", {
		x = 26, y = y + 2, width = 548, height = 18,
		font = "UO_DefaultText", fontScale = 0.76,
		color = { r = 148, g = 160, b = 178 },
		text = "（未登録 — 煩わしい定例イベント品上で Alt+右クリック して除外登録）",
	})

	-- ============================================================
	-- Section 4: 適用対象 ＆ 安全減光ルール
	-- ============================================================
	UI.CreateCard(win, win .. "CardSec4", {
		x = 12, y = 464, width = 580, height = 130, noStripe = true,
	})
	ui.lblSec4 = UI.CreateLabel(win, win .. "Sec4", {
		x = 22, y = 470, width = 556, height = 18,
		font = "UO_DefaultText", fontScale = 0.82,
		color = { r = 135, g = 212, b = 255 },
		text = "④ 適用対象 ＆ 安全減光ルール",
	})
	y = 492
	ui.btnScopeCorpse = UI.CreateButton(win, win .. "ScopeCorpse", {
		x = 22, y = y, width = 276, height = 22,
		text = "[✓] 死体", style = "default", flatNav = true, noStripe = true, align = "left", labelX = 12,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "死体コンテナにルートフィルターを適用します（既定 ON）",
		onClick = function()
			CF.ApplyToCorpse = not CF.ApplyToCorpse
			CF.BumpRevisionAndRefresh()
		end,
	})
	ui.btnScopeChest = UI.CreateButton(win, win .. "ScopeChest", {
		x = 306, y = y, width = 276, height = 22,
		text = "[✓] 宝箱・竜の巣", style = "default", flatNav = true, noStripe = true, align = "left", labelX = 12,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "トレハン宝箱・DH隠し宝箱・竜の巣・街箱に適用します（既定 ON）",
		onClick = function()
			CF.ApplyToWorldChest = not CF.ApplyToWorldChest
			CF.BumpRevisionAndRefresh()
		end,
	})
	y = 517
	ui.btnScopeBag = UI.CreateButton(win, win .. "ScopeBag", {
		x = 22, y = y, width = 276, height = 22,
		text = "[ ] 自分の鞄", style = "default", flatNav = true, noStripe = true, align = "left", labelX = 12,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "自分のバックパック・小袋にも適用します（既定 OFF）",
		onClick = function()
			CF.ApplyToPlayerBag = not CF.ApplyToPlayerBag
			CF.ApplyToSubBags   = CF.ApplyToPlayerBag
			CF.BumpRevisionAndRefresh()
		end,
	})
	ui.btnScopeSecure = UI.CreateButton(win, win .. "ScopeSecure", {
		x = 306, y = y, width = 276, height = 22,
		text = "[ ] 家のセキュア・ロックダウン", style = "default", flatNav = true, noStripe = true, align = "left", labelX = 12,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "家のセキュア・ロックダウン箱（中の小袋含む）にもルートフィルターを適用します（既定 OFF／高速ルート保護は維持）",
		onClick = function()
			CF.ApplyToSecure = not CF.ApplyToSecure
			CF.BumpRevisionAndRefresh()
		end,
	})

	y = 543
	ui.btnSafeDim = UI.CreateButton(win, win .. "ChkSafeDim", {
		x = 22, y = y, width = 560, height = 22,
		text = "[✓] 安全減光モード（未知の初見イベント品は暗転しない）",
		style = "default", flatNav = true, noStripe = true, align = "left", labelX = 12,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "ON時は低ランク装備・雑品・除外登録品のみ暗転し、未知のイベント品は100%通常表示で保護します",
		onClick = function()
			CF.SafeDimming = not CF.SafeDimming
			CF.BumpRevisionAndRefresh()
		end,
	})

	y = 567
	ui.btnTipHint = UI.CreateButton(win, win .. "ChkTipHint", {
		x = 22, y = y, width = 560, height = 22,
		text = "[✓] 死体・宝箱のツールチップ末尾に操作ヒントを1行表示",
		style = "default", flatNav = true, noStripe = true, align = "left", labelX = 12,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "死体・宝箱・竜の巣のアイテムツールチップ末尾に [Alt+右クリック: 暗くする / ★強調] を1行表示します（自バッグでは非表示）",
		onClick = function()
			CF.ShowTooltipHint = not CF.ShowTooltipHint
			CF.SaveSettings()
			CF.RefreshWindowUI()
		end,
	})

	ui.lblFooterNote = UI.CreateLabel(win, win .. "FooterNote", {
		x = 16, y = 600, width = 572, height = 20,
		font = "UO_DefaultText", fontScale = 0.74,
		color = { r = 132, g = 218, b = 178 },
		text = "※ 通常右クリック＝高速ルート / Shift+右＝標準メニュー / Alt+右＝暗くする・★強調",
	})

	return true
end

function CF.RefreshWindowUI()
	local UI = Artemis and Artemis.UI
	local ui = CF.UIControls
	if not UI or not ui or not DoesWindowNameExist(CF.WIN_NAME) then return end
	local en = IsEn()

	UI.SetButtonStyle(ui.btnMaster, CF.Enabled and "success" or "default",
		CF.Enabled and (en and "Filter: ON" or "フィルター: ON") or (en and "Filter: OFF" or "フィルター: OFF"))

	for id, btn in pairs(ui.eqBtns or {}) do
		local active = (CF.EquipMinGrade == id)
		local lbl = id
		if id == "SS" then lbl = en and "SS Only" or "SSのみ"
		elseif id == "S" then lbl = en and "S+" or "S以上"
		elseif id == "A" then lbl = en and "A+" or "A以上" end
		UI.SetButtonStyle(btn, active and "primary" or "default", lbl)
	end
	for id, btn in pairs(ui.jwBtns or {}) do
		local active = (CF.JewelryMinRank == id)
		local lbl = id
		if id == "SS" then lbl = en and "SS Only" or "SSのみ"
		elseif id == "S" then lbl = en and "S+" or "S以上"
		elseif id == "A" then lbl = en and "A+" or "A以上" end
		UI.SetButtonStyle(btn, active and "primary" or "default", lbl)
	end

	-- BUG-069: Calm flatNav checkboxes (no full-blue flood) with crisp [✓] / [ ]
	local function ChkPrefix(b) return b and "[✓] " or "[ ] " end
	UI.SetButtonStyle(ui.btnImbueBase, CF.HighlightImbueBase and "primary" or "default",
		ChkPrefix(CF.HighlightImbueBase) .. (en and "Always highlight Imbue Base (SSI 10% / Over-cap natural)" or "錬成ベース（アクセ SSI 10%・上限超え天然素材）を常に強調"))

	local dropLabels = {
		artifact  = en and "Unique Artifacts" or "固有 AF",
		scrolls   = en and "Power Scrolls / SoT / Primers" or "パワスク・超越・チラシ",
		maps      = en and "Treasure Maps / Dragon Nests / SOS" or "宝の地図・竜の巣・SOS",
		dragon    = en and "Dragon Eggs / Umbrascale / DH" or "竜の卵・アンブラ・DH",
		stealable = en and "Stealable Rares / Treasures" or "盗みレア・秘宝アイテム",
	}
	for k, btn in pairs(ui.dropBtns or {}) do
		local on = (CF.Drops[k] == true)
		UI.SetButtonStyle(btn, on and "primary" or "default", ChkPrefix(on) .. dropLabels[k])
	end

	-- Highlight chips
	local nHi = #(CF.HighlightKeywords or {})
	WindowSetShowing(ui.lblHiEmpty, nHi == 0)
	for i = 1, MAX_CHIPS_PER_LIST do
		local kw = CF.HighlightKeywords[i]
		local btn = ui.hiChips[i]
		WindowSetShowing(btn, kw ~= nil)
		if kw then
			local disp = (#kw > 18) and (string.sub(kw, 1, 16) .. "..") or kw
			if i == MAX_CHIPS_PER_LIST and nHi > MAX_CHIPS_PER_LIST then
				disp = string.format("+%d more", nHi - MAX_CHIPS_PER_LIST + 1)
			end
			UI.SetButtonStyle(btn, "danger", disp .. " ×")
		end
	end

	-- Exclude chips
	local nEx = #(CF.ExcludeKeywords or {})
	WindowSetShowing(ui.lblExEmpty, nEx == 0)
	for i = 1, MAX_CHIPS_PER_LIST do
		local kw = CF.ExcludeKeywords[i]
		local btn = ui.exChips[i]
		WindowSetShowing(btn, kw ~= nil)
		if kw then
			local disp = (#kw > 18) and (string.sub(kw, 1, 16) .. "..") or kw
			if i == MAX_CHIPS_PER_LIST and nEx > MAX_CHIPS_PER_LIST then
				disp = string.format("+%d more", nEx - MAX_CHIPS_PER_LIST + 1)
			end
			UI.SetButtonStyle(btn, "default", disp .. " ×")
		end
	end

	UI.SetButtonStyle(ui.btnScopeCorpse, CF.ApplyToCorpse and "primary" or "default", ChkPrefix(CF.ApplyToCorpse) .. (en and "Corpses" or "死体"))
	UI.SetButtonStyle(ui.btnScopeChest,  CF.ApplyToWorldChest and "primary" or "default", ChkPrefix(CF.ApplyToWorldChest) .. (en and "Chests & Nests" or "宝箱・竜の巣"))
	UI.SetButtonStyle(ui.btnScopeBag,    CF.ApplyToPlayerBag and "primary" or "default", ChkPrefix(CF.ApplyToPlayerBag) .. (en and "My Backpack" or "自分の鞄"))
	UI.SetButtonStyle(ui.btnScopeSecure, CF.ApplyToSecure and "primary" or "default", ChkPrefix(CF.ApplyToSecure) .. (en and "House Secures / Lockdowns" or "家のセキュア・ロックダウン"))
	UI.SetButtonStyle(ui.btnSafeDim,     CF.SafeDimming and "primary" or "default", ChkPrefix(CF.SafeDimming) .. (en and "Safe Dimming (Keep unknown event items 100% visible)" or "安全減光モード（未知の初見イベント品は暗転しない）"))
	UI.SetButtonStyle(ui.btnTipHint,     CF.ShowTooltipHint and "primary" or "default", ChkPrefix(CF.ShowTooltipHint) .. (en and "Show 1-line Alt+Right-click hint on Corpse/Chest tooltips" or "死体・宝箱のツールチップ末尾に操作ヒントを1行表示"))
end

function CF.OpenWindow()
	if not EnsureSettingsWindow() then return end
	WindowSetShowing(CF.WIN_NAME, true)
	CF.RefreshWindowUI()
end

function CF.CloseWindow()
	if Artemis.UI and Artemis.UI.BlurWindowEditBoxes then
		Artemis.UI.BlurWindowEditBoxes(CF.WIN_NAME)
	end
	if DoesWindowNameExist(CF.WIN_NAME) then
		WindowSetShowing(CF.WIN_NAME, false)
	end
	CF.CloseQuickMenu()
end

function CF.ToggleWindow()
	if DoesWindowNameExist(CF.WIN_NAME) and WindowGetShowing(CF.WIN_NAME) then
		CF.CloseWindow()
	else
		CF.OpenWindow()
	end
end

----------------------------------------------------------------
-- 9. Module Lifecycle (Boot / Shutdown)
----------------------------------------------------------------
function CF.Initialize()
	CF.LoadSettings()
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("ContainerFilterOPL",   "fast", CF.ProcessOplQueue)
		Artemis.Scheduler.Register("ContainerFilterSweep", "slow", CF.SweepStaleCaches)
	end
end

function CF.Shutdown()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("ContainerFilterOPL")
		Artemis.Scheduler.Unregister("ContainerFilterSweep")
	end
	for oid, _ in pairs(CF.PendingRegOpl) do
		SafeUnregisterFilterOpl(oid)
	end
	CF.PendingRegOpl = {}
	CF.CloseWindow()
end
