----------------------------------------------------------------
-- Artemis Pooled Ctrl+Shift Object Handles (v2 Optimized)
-- File: Modules/ObjectHandle.lua
--
-- Overrides Source/ObjectHandle.lua (preserved untouched as Default UI baseline).
-- Key Capabilities & Optimizations:
--   1. Dynamic Grow-Only Handle Pool (Initial 24 slots, lazy-grows up to 150;
--      ZERO DestroyWindow churn even in 100+ corpse Champion Spawns)
--   2. Streamlined Hollow-Frame Single-Layer Plate + Single Outlined Font
--      (UO_Default_Outline_Text) + Per-Slot Dirty-State Cache & Text-Width Cache
--   3. 100% UI Theme Immunity + High-Transparency Sheer Charcoal Plate
--      (Default 30% single-layer background alpha = 70% see-through; 100% crisp text)
--   4. Priority & Distance Cap (Unopened Corpses & Closest Objects First)
--   5. 2-Phase Screen-Space Overlap Cascade (Vertical unstacking of same-tile
--      and adjacent horizontal overlaps with 100% clickability via 2x2 Anchor)
--   6. Opened Corpse Tracking with Live "✓" Checkmark (or Auto-Hide option)
--   7. O(1) Right-Click Session Ignore List + 1-Click Reset
--   8. Pin Mode (Persistent Display) & Theme-Immune Floating Quick Filter Bar
----------------------------------------------------------------

ObjectHandleWindow = {}
ObjectHandle       = {}

ObjectHandleWindow.INITIAL_POOL = 24
ObjectHandleWindow.MAX_POOL     = 150
ObjectHandleWindow.PLATE_H      = 24
ObjectHandleWindow.MIN_W        = 104
ObjectHandleWindow.MAX_W        = 340

ObjectHandleWindow.Active              = false
ObjectHandleWindow.EngineHeld          = false
ObjectHandleWindow.Pinned              = false
ObjectHandleWindow.PoolInitialized     = false
ObjectHandleWindow.EventsRegistered    = false
ObjectHandleWindow.AllocatedCount      = 0
ObjectHandleWindow.FreeSlots           = {}
ObjectHandleWindow.SlotPool            = {}
ObjectHandleWindow.ActiveSlots         = {}
ObjectHandleWindow.ActiveCount         = 0
ObjectHandleWindow.HandleMeta          = {}
ObjectHandleWindow.hasWindow           = {}
ObjectHandleWindow.ObjectsData         = {}
ObjectHandleWindow.ReverseObjectLookUp = {}
ObjectHandleWindow.LastSnapshot        = nil

-- Preferences (Theme-independent field overlay defaults)
ObjectHandleWindow.ObjectHandleScale = 0.85   -- 85%
ObjectHandleWindow.ObjectHandleAlpha = 1.00   -- Root stays 1.0 so text never fades!
ObjectHandleWindow.BgAlphaPct        = 75     -- BUG-151: 75% opaque dark plate (25% transparent; readable even when stacked)
ObjectHandleWindow.MaxHandles        = 64     -- Cap simultaneous handles (32..150)
ObjectHandleWindow.CascadeEnabled    = true   -- Auto vertical unstacking
ObjectHandleWindow.CorpseOpenedMode  = "check" -- "check" | "hide" | "normal"
ObjectHandleWindow.EmptyContainerMode = "hide" -- "hide" | "dim" | "normal" (0 Items confirmed world containers)
ObjectHandleWindow.ContainersOnly    = false   -- QuickBar [箱] filter mode
ObjectHandleWindow.KeywordFilterOnly = false   -- BUG-566: Exclusive 3-slot keyword filter mode
ObjectHandleWindow.ActiveKeywordSlot = 1       -- BUG-566: Active slot (1..3)
ObjectHandleWindow.KEYWORD_SLOT_COUNT = 3
ObjectHandleWindow.KeywordPresets    = {
	[1] = { name = "", raw = "", includes = {}, excludes = {} },
	[2] = { name = "", raw = "", includes = {}, excludes = {} },
	[3] = { name = "", raw = "", includes = {}, excludes = {} },
}
ObjectHandleWindow.KeywordEditorName      = "ArtemisObjHandleKeywordWindow"
ObjectHandleWindow.KeywordEditorOpen      = false
ObjectHandleWindow.KeywordEditorSlot      = 1
ObjectHandleWindow.KeywordEditorDrafts    = nil
ObjectHandleWindow.KeywordEditorLastRaw   = nil
ObjectHandleWindow.KeywordEditorPollTimer = 0
ObjectHandleWindow.RightClickIgnore  = true   -- Remember R-clicked handles as ignored
ObjectHandleWindow.QuickBarMode      = "auto" -- "auto" | "always" | "off"
ObjectHandleWindow.QuickBarLocked    = false

-- Session tracking maps (O(1) lookup, auto-pruned)
ObjectHandleWindow.OpenedCorpses       = {}
ObjectHandleWindow.OpenedCorpseCount   = 0
ObjectHandleWindow.OpenedContainers    = {}
ObjectHandleWindow.ContainerOplCache   = {}
ObjectHandleWindow.ContainerOplCount   = 0
ObjectHandleWindow.PendingContainerOpl = {}
ObjectHandleWindow.PendingOplCount     = 0
ObjectHandleWindow.PendingOplTimer     = 0
ObjectHandleWindow.IgnoredIds          = {}
ObjectHandleWindow.IgnoredCount        = 0
-- BUG-300: Lightweight TTL-capped ground non-mobile cache (180s TTL, max 128 entries)
ObjectHandleWindow.RecentGroundObjects = {}
ObjectHandleWindow.RecentGroundCount   = 0
ObjectHandleWindow.RECENT_GROUND_TTL   = 180.0
ObjectHandleWindow.RECENT_GROUND_MAX   = 128

-- Width & Cascade & Deferred Scavenger state
ObjectHandleWindow.NameWidthCache     = {}
ObjectHandleWindow.NameWidthCount     = 0
ObjectHandleWindow.CascadePending     = false
ObjectHandleWindow.CascadeDelayTimer  = 0
ObjectHandleWindow.CascadeTrackTimer  = 0
ObjectHandleWindow.LastAnchorProbeX   = -9999
ObjectHandleWindow.LastAnchorProbeY   = -9999
ObjectHandleWindow.PendingScavengeIds = nil
ObjectHandleWindow.ScavengeDelayTimer = 0

ObjectHandleWindow.grayColor         = { r = 172, g = 172, b = 172 }
ObjectHandleWindow.whiteColor        = { r = 255, g = 255, b = 255 }
ObjectHandleWindow.WindowShiftOffset = 15
ObjectHandleWindow.mouseOverId       = 0
ObjectHandleWindow.REFRESH_DELAY     = 0.15
ObjectHandleWindow.RefreshTimer      = 0
ObjectHandleWindow.CurrentFilter     = ""
ObjectHandleWindow.ItemsOnly         = false
ObjectHandleWindow.LostItemsOnly     = false
ObjectHandleWindow.ForceIgnore       = nil
ObjectHandleWindow.lastItem          = 0
ObjectHandleWindow.cooldown          = 0

ObjectHandleWindow.QuickBarName = "ArtemisObjHandleBar"

ObjectHandleWindow.Notoriety = {
	NONE         = 1,
	INNOCENT     = 2,
	FRIEND       = 3,
	CANATTACK    = 4,
	CRIMINAL     = 5,
	ENEMY        = 6,
	MURDERER     = 7,
	INVULNERABLE = 8,
}

-- High-contrast fixed notoriety palette (100% immune to UI Gump Themes)
ObjectHandleWindow.TextColors = {
	[1] = { r = 226, g = 232, b = 240 }, -- NONE
	[2] = { r = 98,  g = 198, b = 255 }, -- INNOCENT (Blue)
	[3] = { r = 74,  g = 236, b = 92  }, -- FRIEND (Green)
	[4] = { r = 208, g = 216, b = 226 }, -- CANATTACK (Grey)
	[5] = { r = 192, g = 200, b = 212 }, -- CRIMINAL (Grey)
	[6] = { r = 255, g = 154, b = 56  }, -- ENEMY (Orange)
	[7] = { r = 255, g = 98,  b = 98  }, -- MURDERER (Red)
	[8] = { r = 252, g = 212, b = 52  }, -- INVULNERABLE (Yellow)
}

-- Fixed neutral charcoal surfaces (never tinted by beige/crimson/etc. themes)
local PLATE_BG_NORMAL   = { r = 14, g = 16, b = 20 }
local PLATE_BG_HOVER    = { r = 34, g = 44, b = 58 }
local BAR_BG_COLOR      = { r = 16, g = 19, b = 24, a = 0.60 }
local BAR_BORDER_COLOR  = { r = 78, g = 90, b = 108, a = 0.80 }
local BAR_BTN_NORMAL_BG = { r = 24, g = 29, b = 38, a = 0.68 }
local BAR_BTN_NORMAL_BD = { r = 72, g = 84, b = 102, a = 0.82 }
local BAR_BTN_ACTIVE_BG = { r = 22, g = 78, b = 126, a = 0.96 }
local BAR_BTN_ACTIVE_BD = { r = 76, g = 194, b = 255, a = 1.00 }
local BAR_BTN_PIN_BG    = { r = 116, g = 68, b = 14, a = 0.96 }
local BAR_BTN_PIN_BD    = { r = 250, g = 192, b = 46, a = 1.00 }
local BAR_BTN_WARN_BG   = { r = 92, g = 32, b = 42, a = 0.94 }
local BAR_BTN_WARN_BD   = { r = 236, g = 104, b = 116, a = 0.96 }

-- Reusable scratch buffers for zero-GC priority filtering & cascade sorting
local scratchCandIdx      = {}
local scratchCandScore    = {}
local scratchCandCorpse   = {}
local scratchCandLost     = {}
local scratchCandContKind = {}
local scratchCandContCnt  = {}
local scratchCandContLock = {}
local scratchOrder        = {}
local scratchPlacedL      = {}
local scratchPlacedR      = {}
local scratchPlacedT      = {}
local scratchPlacedB      = {}
local scratchCellCounts   = {}

local CORPSE_PATTERNS_W = nil
local CHECK_PREFIX_W    = nil
local TREASURE_SAND_W   = nil

-- Ground/Town/Dungeon Container ObjectTypes (Boxes, Crates, Chests, Barrels, Baskets, Bags, Furniture Drawers)
local CONTAINER_OBJTYPES = {
	[2472] = true, [2473] = true, [2474] = true, [2475] = true, [2476] = true, [2477] = true,
	[3644] = true, [3645] = true, [3646] = true, [3647] = true, [3648] = true, [3649] = true,
	[3650] = true, [3651] = true, [3701] = true, [3702] = true, [3703] = true, [3705] = true,
	[3706] = true, [3708] = true, [3709] = true, [3710] = true, [3711] = true, [3712] = true,
	[4014] = true, [6464] = true, [9434] = true, [9435] = true, [9909] = true,
	[10256] = true, [10257] = true,
}
for tid = 2604, 2623 do CONTAINER_OBJTYPES[tid] = true end
for tid = 2637, 2644 do CONTAINER_OBJTYPES[tid] = true end
for tid = 2713, 2718 do CONTAINER_OBJTYPES[tid] = true end

-- Special High-Value World Containers (Treasure Hunt Chests, Publish 121 DH Hidden Chests, Dragon's Nests, Paragon, SOS)
local SPECIAL_CHEST_KEYWORDS = {
	"treasure chest", "paragon chest", "waterlogged", "sunken",
	"hidden chest", "dragon's nest", "dragon nest", "umbrascale", "creature bones",
	"stash", "supply", "cache", "hoard", "trove",
	"宝箱", "宝の箱", "埋蔵品", "財宝", "配給品", "貯蔵品", "秘蔵品", "へそくり", "パラゴン", "引き揚げ", "水浸し",
	"隠し宝箱", "隠しチェスト", "竜の巣", "ドラゴンの巣", "アンブラスケイル", "クリーチャーの骨",
}

-- Standard Town/Dungeon Containers (Stealable spawn boxes, crates, barrels, baskets, chests, bags)
local WORLD_CONTAINER_KEYWORDS = {
	"wooden box", "metal box", "wooden chest", "metal chest", "strongbox",
	"small crate", "medium crate", "large crate", "crate",
	"barrel", "keg", "basket", "bushel", "hamper", "pouch", "backpack", "bag",
	"armoire", "chest of drawers", "dresser",
	"木箱", "金属箱", "チェスト", "小箱", "木枠箱", "クレート",
	"樽", "小樽", "バスケット", "かご", "ポーチ", "バックパック", "袋", "タンス", "衣装戸棚",
}

local NON_CONTAINER_EXCLUDE = {
	"barrel staves", "barrel hoops", "barrel tap", "barrel lid", "barrel sponge",
	"potion keg", "樽の板", "樽のタガ", "樽の蓋", "樽の栓", "ポーション樽",
}

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then return Artemis.W(tostring(str or "")) end
	return StringToWString(tostring(str or ""))
end

local function W_Raw(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W_Raw then return Artemis.W_Raw(tostring(str or "")) end
	if Artemis and Artemis.UTF8 and Artemis.UTF8.ToWString then
		return Artemis.UTF8.ToWString(tostring(str or ""))
	end
	return W(str)
end

local function S(ws)
	if type(ws) == "string" then return ws end
	if Artemis and Artemis.S then return Artemis.S(ws) end
	if Artemis and Artemis.UTF8 and Artemis.UTF8.FromWString then
		return Artemis.UTF8.FromWString(ws)
	end
	return tostring(ws or "")
end

local function IsEnglishLocale()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local KW_BTN_LABELS  = { "指定1", "指定2", "指定3" }
local KW_SLOT_LABELS = { "スロット 1", "スロット 2", "スロット 3" }

local function TrimKeywordToken(str)
	if type(str) ~= "string" or str == "" then return "" end
	local s = str
	while true do
		local nextS = string.gsub(s, "^[%s\t]+", "")
		nextS = string.gsub(nextS, "[%s\t]+$", "")
		nextS = string.gsub(nextS, "^\227\128\128+", "")
		nextS = string.gsub(nextS, "\227\128\128+$", "")
		if nextS == s then break end
		s = nextS
	end
	return s
end

local function EncodeUtf8Ascii(str)
	if type(str) ~= "string" or str == "" then return "" end
	return (string.gsub(str, "([^%w%-%._~ ,])", function(c)
		return string.format("%%%02X", string.byte(c))
	end))
end

local function DecodeUtf8Ascii(str)
	if type(str) ~= "string" or str == "" then return "" end
	return (string.gsub(str, "%%(%x%x)", function(hex)
		return string.char(tonumber(hex, 16) or 32)
	end))
end

local function GetPrefStore()
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
		return Artemis.DataStore
	end
	return Interface
end

-- BUG-566: Parse comma / ideographic comma / semicolon / newline expression (preserving spaces inside phrases)
function ObjectHandleWindow.ParseKeywordExpression(rawStr)
	local includes = {}
	local excludes = {}
	if type(rawStr) ~= "string" or rawStr == "" then
		return includes, excludes
	end
	local norm = string.gsub(rawStr, "\r\n", "\n")
	norm = string.gsub(norm, "\r", "\n")
	norm = string.gsub(norm, "\227\128\129", "\n") -- Full-width Japanese reading comma
	norm = string.gsub(norm, "\239\188\140", "\n") -- Full-width comma
	norm = string.gsub(norm, "\239\188\155", "\n") -- Full-width semicolon
	norm = string.gsub(norm, "[,;]", "\n")

	local seenInc = {}
	local seenExc = {}
	for part in string.gmatch(norm, "[^\n]+") do
		local tok = TrimKeywordToken(part)
		if tok ~= "" then
			local isExclude = false
			if string.sub(tok, 1, 1) == "-" then
				isExclude = true
				tok = TrimKeywordToken(string.sub(tok, 2))
			elseif string.sub(tok, 1, 3) == "\239\188\141" then
				isExclude = true
				tok = TrimKeywordToken(string.sub(tok, 4))
			end
			if tok ~= "" then
				local low = string.lower(tok)
				if isExclude then
					if not seenExc[low] then
						seenExc[low] = true
						excludes[#excludes + 1] = low
					end
				else
					if not seenInc[low] then
						seenInc[low] = true
						includes[#includes + 1] = low
					end
				end
			end
		end
	end
	return includes, excludes
end

function ObjectHandleWindow.EnsureKeywordPresetsTable()
	if type(ObjectHandleWindow.KeywordPresets) ~= "table" then
		ObjectHandleWindow.KeywordPresets = {}
	end
	for i = 1, (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) do
		local p = ObjectHandleWindow.KeywordPresets[i]
		if type(p) ~= "table" then
			ObjectHandleWindow.KeywordPresets[i] = { name = "", raw = "", includes = {}, excludes = {} }
		else
			p.name     = tostring(p.name or "")
			p.raw      = tostring(p.raw or "")
			p.includes = type(p.includes) == "table" and p.includes or {}
			p.excludes = type(p.excludes) == "table" and p.excludes or {}
		end
	end
end

function ObjectHandleWindow.HasKeywordInSlot(slotIdx)
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local idx = math.max(1, math.min(ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3, tonumber(slotIdx) or ObjectHandleWindow.ActiveKeywordSlot or 1))
	local p = ObjectHandleWindow.KeywordPresets[idx]
	if not p then return false end
	return ((#p.includes) + (#p.excludes)) > 0
end

-- Zero-GC matcher: supports UTF-8 string or wstring, case-insensitive ASCII + Japanese substring, NOT > OR priority
function ObjectHandleWindow.MatchesKeywordSlot(nameStrOrW, slotIdx, objectId, isCorpse)
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local idx = math.max(1, math.min(ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3, tonumber(slotIdx) or ObjectHandleWindow.ActiveKeywordSlot or 1))
	local p = ObjectHandleWindow.KeywordPresets[idx]
	if not p then return false end

	local inc  = p.includes
	local exc  = p.excludes
	local incN = #inc
	local excN = #exc
	if incN == 0 and excN == 0 then
		return false
	end

	local rawStr = ""
	local nameW  = nil
	if type(nameStrOrW) == "wstring" then
		nameW = nameStrOrW
		if Artemis and Artemis.RepairUtf8MojibakeW then
			nameW = Artemis.RepairUtf8MojibakeW(nameW)
		end
		rawStr = S(nameW)
	elseif type(nameStrOrW) == "string" then
		rawStr = nameStrOrW
	end
	if rawStr == "" then
		return false
	end
	local lowStr = string.lower(rawStr)

	local jaLow = nil
	if nameW and Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.ResolveForFilter then
		local jaW = Artemis.MonsterNameReplacer.ResolveForFilter(nameW, objectId, isCorpse)
		if jaW and jaW ~= L"" then
			local jaS = S(jaW)
			if jaS ~= "" and jaS ~= rawStr then
				jaLow = string.lower(jaS)
			end
		end
	end

	for i = 1, excN do
		local pat = exc[i]
		if string.find(lowStr, pat, 1, true) or (jaLow and string.find(jaLow, pat, 1, true)) then
			return false
		end
	end

	if incN == 0 then
		return true
	end

	for i = 1, incN do
		local pat = inc[i]
		if string.find(lowStr, pat, 1, true) or (jaLow and string.find(jaLow, pat, 1, true)) then
			return true
		end
	end
	return false
end

function ObjectHandleWindow.GetKeywordSlotPreview(slotIdx, maxLen)
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local idx = math.max(1, math.min(ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3, tonumber(slotIdx) or 1))
	local p = ObjectHandleWindow.KeywordPresets[idx]
	if not p then return "" end
	local parts = {}
	for i = 1, #p.includes do
		parts[#parts + 1] = p.includes[i]
	end
	for i = 1, #p.excludes do
		parts[#parts + 1] = "-" .. p.excludes[i]
	end
	local s = table.concat(parts, ", ")
	local cap = tonumber(maxLen) or 48
	if #s > cap then
		local cut = cap
		while cut > 1 do
			local b = string.byte(s, cut)
			if b < 128 or b >= 192 then
				if b >= 192 then cut = cut - 1 end
				break
			end
			cut = cut - 1
		end
		s = string.sub(s, 1, math.max(1, cut)) .. "..."
	end
	return s
end

function ObjectHandleWindow.GetKeywordSummaryText()
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local regCount = 0
	for i = 1, (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) do
		if ObjectHandleWindow.HasKeywordInSlot(i) then
			regCount = regCount + 1
		end
	end
	if regCount == 0 then
		return "未登録（3スロットに複数キーワードを保存可能）"
	end
	if ObjectHandleWindow.KeywordFilterOnly then
		local slotIdx = ObjectHandleWindow.ActiveKeywordSlot or 1
		local prev = ObjectHandleWindow.GetKeywordSlotPreview(slotIdx, 36)
		if IsEnglishLocale() then
			return string.format("Active: Slot %d [%s]", slotIdx, prev)
		end
		return string.format("使用中: スロット%d [%s]", slotIdx, prev)
	end
	if IsEnglishLocale() then
		return string.format("%d/3 slots configured (OFF)", regCount)
	end
	return string.format("3スロット中 %d件登録済み（現在OFF）", regCount)
end

function ObjectHandleWindow.SaveKeywordPreferences()
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local store = GetPrefStore()
	if not store then return end
	if store.SaveBoolean then
		store.SaveBoolean("Artemis_ObjHandleKwOnly", ObjectHandleWindow.KeywordFilterOnly == true)
	end
	if store.SaveNumber then
		store.SaveNumber("Artemis_ObjHandleKwSlot", tonumber(ObjectHandleWindow.ActiveKeywordSlot) or 1)
	end
	if store.SaveString then
		for i = 1, (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) do
			local p = ObjectHandleWindow.KeywordPresets[i]
			local encName = EncodeUtf8Ascii(p.name or "")
			local encRaw  = EncodeUtf8Ascii(p.raw or "")
			local chunkA  = string.sub(encRaw, 1, 460)
			local chunkB  = (#encRaw > 460) and string.sub(encRaw, 461, 920) or ""
			store.SaveString("Artemis_ObjHandleKwName_" .. i, encName)
			store.SaveString("Artemis_ObjHandleKwRawA_" .. i, chunkA)
			store.SaveString("Artemis_ObjHandleKwRawB_" .. i, chunkB)
		end
	end
end

function ObjectHandleWindow.LoadKeywordPreferences()
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local store = GetPrefStore()
	if not store then return end
	if store.LoadNumber then
		local sl = math.floor((tonumber(store.LoadNumber("Artemis_ObjHandleKwSlot", 1)) or 1) + 0.5)
		if sl < 1 or sl > (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) then sl = 1 end
		ObjectHandleWindow.ActiveKeywordSlot = sl
	end
	if store.LoadString then
		for i = 1, (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) do
			local encName = store.LoadString("Artemis_ObjHandleKwName_" .. i, "") or ""
			local chunkA  = store.LoadString("Artemis_ObjHandleKwRawA_" .. i, "") or ""
			local chunkB  = store.LoadString("Artemis_ObjHandleKwRawB_" .. i, "") or ""
			local nameStr = TrimKeywordToken(DecodeUtf8Ascii(encName))
			local rawStr  = DecodeUtf8Ascii(chunkA .. chunkB)
			local inc, exc = ObjectHandleWindow.ParseKeywordExpression(rawStr)
			ObjectHandleWindow.KeywordPresets[i] = {
				name     = nameStr,
				raw      = rawStr,
				includes = inc,
				excludes = exc,
			}
		end
	end
	if store.LoadBoolean then
		local kwOnly = (store.LoadBoolean("Artemis_ObjHandleKwOnly", false) == true)
		if kwOnly and not ObjectHandleWindow.HasKeywordInSlot(ObjectHandleWindow.ActiveKeywordSlot) then
			kwOnly = false
		end
		ObjectHandleWindow.KeywordFilterOnly = kwOnly
		if kwOnly then
			ObjectHandleWindow.ContainersOnly = false
		end
	end
end

function ObjectHandleWindow.SaveKeywordSlot(slotIdx, slotName, rawText, applyNow)
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local idx = math.max(1, math.min(ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3, tonumber(slotIdx) or 1))
	local cleanName = TrimKeywordToken(tostring(slotName or ""))
	local cleanRaw  = tostring(rawText or "")
	local inc, exc  = ObjectHandleWindow.ParseKeywordExpression(cleanRaw)
	ObjectHandleWindow.KeywordPresets[idx] = {
		name     = cleanName,
		raw      = cleanRaw,
		includes = inc,
		excludes = exc,
	}
	if applyNow then
		ObjectHandleWindow.ActiveKeywordSlot = idx
		if (#inc + #exc) > 0 then
			ObjectHandleWindow.SaveKeywordPreferences()
			ObjectHandleWindow.SetFilterPreset("custom" .. tostring(idx))
		else
			ObjectHandleWindow.KeywordFilterOnly = false
			ObjectHandleWindow.SaveKeywordPreferences()
			ObjectHandleWindow.SetFilterPreset("all")
		end
	else
		if ObjectHandleWindow.KeywordFilterOnly and ObjectHandleWindow.ActiveKeywordSlot == idx and (#inc + #exc) == 0 then
			ObjectHandleWindow.KeywordFilterOnly = false
		end
		ObjectHandleWindow.SaveKeywordPreferences()
		if ObjectHandleWindow.KeywordFilterOnly and ObjectHandleWindow.ActiveKeywordSlot == idx
			and (ObjectHandleWindow.Active or ObjectHandleWindow.Pinned) and ObjectHandleWindow.LastSnapshot then
			ObjectHandleWindow.RebuildFromLastSnapshot()
		end
		ObjectHandleWindow.RefreshQuickBar()
		if Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI
			and DoesWindowNameExist("ArtemisSettingsWindow") and WindowGetShowing("ArtemisSettingsWindow") then
			pcall(Artemis.SettingsMenu.RefreshUI)
		end
	end
end

local function NowSec()
	if Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime) then
		return tonumber(Artemis.Scheduler.TotalTime)
	end
	if Interface and tonumber(Interface.TimeSinceLogin) then
		return tonumber(Interface.TimeSinceLogin)
	end
	return 0
end

local function EnsureStaticWStrings()
	if not CORPSE_PATTERNS_W then
		CORPSE_PATTERNS_W = {
			W("corpse"),
			W("bones"),
			W("remains"),
			W("遺体"),
			W("死体"),
			W("亡骸"),
			W("骨"),
		}
	end
	if not CHECK_PREFIX_W then
		CHECK_PREFIX_W = W("✓ ")
	end
	if not TREASURE_SAND_W then
		TREASURE_SAND_W = W("Treasure Sand")
	end
end

----------------------------------------------------------------
-- 1. Corpse & Ignore Detection (O(1) Maps + Safe Pruning)
----------------------------------------------------------------
local function IsCorpseObject(objectId, nameW)
	if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId] then
		if WindowData.ContainerWindow[objectId].isCorpse == true then
			return true
		end
	end
	if ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[objectId] then
		if ContainerWindow.OpenContainers[objectId].isCorpse == true then
			return true
		end
	end
	if not nameW or nameW == L"" then
		return false
	end
	EnsureStaticWStrings()
	local lowerW = wstring.lower(nameW)
	for i = 1, #CORPSE_PATTERNS_W do
		if wstring.find(lowerW, CORPSE_PATTERNS_W[i], 1, true) then
			return true
		end
	end
	return false
end
ObjectHandleWindow.IsCorpseObject = IsCorpseObject

local function IsCorpseAlreadyOpened(objectId)
	if not objectId or objectId == 0 then return false end
	local exp = ObjectHandleWindow.OpenedCorpses[objectId]
	if exp then
		if NowSec() <= exp then
			return true
		end
		ObjectHandleWindow.OpenedCorpses[objectId] = nil
		ObjectHandleWindow.OpenedCorpseCount = math.max(0, ObjectHandleWindow.OpenedCorpseCount - 1)
	end
	if ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[objectId] then
		if ContainerWindow.OpenContainers[objectId].isCorpse == true then
			ObjectHandleWindow.OpenedCorpses[objectId] = NowSec() + 2700
			return true
		end
	end
	return false
end

local function PruneExpiredMap(mapTbl)
	local now = NowSec()
	local count = 0
	for id, expAt in pairs(mapTbl) do
		if now > (tonumber(expAt) or 0) then
			mapTbl[id] = nil
		else
			count = count + 1
		end
	end
	return count
end

local function IsObjectIgnored(objectId)
	local exp = ObjectHandleWindow.IgnoredIds[objectId]
	if exp then
		if NowSec() <= exp then
			return true
		end
		ObjectHandleWindow.IgnoredIds[objectId] = nil
		ObjectHandleWindow.IgnoredCount = math.max(0, ObjectHandleWindow.IgnoredCount - 1)
	end
	local list = ContainerWindow and ContainerWindow.IgnoreItems
	if type(list) == "table" and #list > 0 then
		for idx = 1, #list do
			if list[idx] and list[idx].id == objectId then
				ObjectHandleWindow.IgnoredIds[objectId] = NowSec() + 1800
				return true
			end
		end
	end
	return false
end

local function CheckLostItem(objectId, cachedLostTid)
	if not cachedLostTid or cachedLostTid == L"" then
		return false
	end
	if not ItemProperties or not ItemProperties.GetObjectProperties then
		return false
	end
	local props = ItemProperties.GetObjectProperties(objectId, nil, "Object Handle - check lost item")
	if type(props) ~= "table" then
		return false
	end
	for idx = 1, #props do
		if props[idx] and wstring.lower(props[idx]) == cachedLostTid then
			return true
		end
	end
	return false
end

local function SafeUnregisterPendingOpl(objectId)
	if not objectId or objectId == 0 then return end
	if ObjectHandleWindow.PendingContainerOpl[objectId] then
		ObjectHandleWindow.PendingContainerOpl[objectId] = nil
		ObjectHandleWindow.PendingOplCount = math.max(0, (ObjectHandleWindow.PendingOplCount or 1) - 1)
		if WindowData and WindowData.ItemProperties and UnregisterWindowData then
			local isHov = (WindowData.ItemProperties.CurrentHover == objectId) or (ObjectHandleWindow.mouseOverId == objectId)
			if not isHov then
				pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
			end
		end
	end
end

local function ClearAllPendingContainerOpl()
	for oid, _ in pairs(ObjectHandleWindow.PendingContainerOpl) do
		SafeUnregisterPendingOpl(oid)
	end
	ObjectHandleWindow.PendingContainerOpl = {}
	ObjectHandleWindow.PendingOplCount     = 0
end

local function ClassifyWorldContainer(objectId, nameW)
	local rawS = (nameW and nameW ~= L"") and ((Artemis and Artemis.S and Artemis.S(nameW)) or tostring(nameW)) or ""
	local lowS = string.lower(rawS)

	for i = 1, #NON_CONTAINER_EXCLUDE do
		if string.find(lowS, NON_CONTAINER_EXCLUDE[i], 1, true) then
			return nil
		end
	end

	-- 1. High-value Special Containers (Treasure Chests, Publish 121 DH Hidden Chests, Dragon's Nests, Paragon, SOS)
	for i = 1, #SPECIAL_CHEST_KEYWORDS do
		if string.find(lowS, SPECIAL_CHEST_KEYWORDS[i], 1, true) then
			return "special_chest"
		end
	end

	-- 2. Inspect ObjectType if already cached in WindowData.ObjectInfo
	local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
	local objType = objInfo and tonumber(objInfo.objectType) or 0
	if objType > 0 and objType ~= 8198 and CONTAINER_OBJTYPES[objType] then
		return "world_container"
	end

	-- 3. Inspect ContainerWindow cache if previously opened
	if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId] then
		if WindowData.ContainerWindow[objectId].isCorpse ~= true then
			return "world_container"
		end
	end

	-- 4. Name keyword fallback for Town / Dungeon Containers
	for i = 1, #WORLD_CONTAINER_KEYWORDS do
		if string.find(lowS, WORLD_CONTAINER_KEYWORDS[i], 1, true) then
			return "world_container"
		end
	end

	return nil
end
ObjectHandleWindow.ClassifyWorldContainer = ClassifyWorldContainer

-- BUG-300: O(1) ground non-mobile recorder (180s TTL, max 128 entries, zero idle overhead)
function ObjectHandleWindow.RecordGroundObject(objectId, nameW)
	objectId = tonumber(objectId) or 0
	if objectId <= 0 then return end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if objectId == playerId then return end
	if IsMobile and IsMobile(objectId) then return end
	if DoesPlayerHaveItem and DoesPlayerHaveItem(objectId) then return end

	local now = NowSec()
	local cache = ObjectHandleWindow.RecentGroundObjects
	local prev = cache[objectId]
	local resolvedNameW = (nameW and nameW ~= L"") and nameW or (prev and prev.nameW) or nil
	local contKind = ClassifyWorldContainer(objectId, resolvedNameW)
	if not prev then
		ObjectHandleWindow.RecentGroundCount = (ObjectHandleWindow.RecentGroundCount or 0) + 1
	end
	cache[objectId] = {
		nameW    = resolvedNameW,
		contKind = contKind,
		seenAt   = now,
	}

	local maxCap = ObjectHandleWindow.RECENT_GROUND_MAX or 128
	if (ObjectHandleWindow.RecentGroundCount or 0) > maxCap then
		local ttl = ObjectHandleWindow.RECENT_GROUND_TTL or 180.0
		local cnt = 0
		local oldestId = nil
		local oldestAt = 1e30
		for id, entry in pairs(cache) do
			local st = (entry and tonumber(entry.seenAt)) or 0
			if (now - st) > ttl or (IsValidObject and not IsValidObject(id)) then
				cache[id] = nil
			else
				cnt = cnt + 1
				if st < oldestAt then
					oldestAt = st
					oldestId = id
				end
			end
		end
		while cnt > maxCap and oldestId ~= nil do
			cache[oldestId] = nil
			cnt = cnt - 1
			oldestId = nil
			oldestAt = 1e30
			for id, entry in pairs(cache) do
				local st = (entry and tonumber(entry.seenAt)) or 0
				if st < oldestAt then
					oldestAt = st
					oldestId = id
				end
			end
		end
		ObjectHandleWindow.RecentGroundCount = cnt
	end
end
-- Returns: itemCount (number or nil), isLockedOrTrapped (bool), isReady (bool)
local function InspectGroundContainerOPL(objectId, allowAsyncRegister)
	if not objectId or objectId == 0 then
		return nil, false, true
	end
	local now = NowSec()

	-- 1. Live open ContainerWindow is immediately authoritative
	if ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[objectId]
		and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
		and WindowData.ContainerWindow[objectId].numItems ~= nil then
		local liveCnt = tonumber(WindowData.ContainerWindow[objectId].numItems) or 0
		ObjectHandleWindow.ContainerOplCache[objectId] = {
			count  = liveCnt,
			locked = false,
			opened = true,
			exp    = now + 60.0,
		}
		SafeUnregisterPendingOpl(objectId)
		return liveCnt, false, true
	end

	-- 2. Recent TTL cache (avoids repeated RegisterWindowData on rapid Ctrl+Shift taps)
	local cached = ObjectHandleWindow.ContainerOplCache[objectId]
	if cached and now <= (cached.exp or 0) then
		return cached.count, cached.locked == true, true
	end

	-- 3. Inspect WindowData.ItemProperties if present
	if WindowData and WindowData.ItemProperties then
		local data = WindowData.ItemProperties[objectId]
		if data and data.PropertiesTids and #data.PropertiesTids > 0 then
			local contCnt  = nil
			local isLocked = false
			local params   = data.PropertiesTidsParams
			if params then
				for i = 1, #params do
					local pStr = (params[i] ~= nil) and tostring(params[i]) or ""
					if string.sub(pStr, 1, 1) == "@" then
						local tidNum = tonumber(string.sub(pStr, 2))
						if tidNum == 1072241 or tidNum == 1073839 or tidNum == 1073840 or tidNum == 1073841 then
							local rawCnt = params[i + 1]
							if rawCnt ~= nil then
								local numVal = tonumber(tostring(rawCnt))
								if numVal ~= nil then
									contCnt = numVal
								end
							end
						elseif tidNum == 1042971 or tidNum == 501747 or tidNum == 1010018 then
							isLocked = true
						end
					end
				end
			end

			local propsList = data.PropertiesList
			if propsList then
				for i = 1, #propsList do
					local lineW = propsList[i]
					if lineW then
						local lineS = string.lower((Artemis and Artemis.S and Artemis.S(lineW)) or tostring(lineW))
						if string.find(lineS, "locked", 1, true) or string.find(lineS, "trap", 1, true)
							or string.find(lineS, "鍵", 1, true) or string.find(lineS, "施錠", 1, true)
							or string.find(lineS, "罠", 1, true) then
							isLocked = true
						end
						if contCnt == nil then
							local mEn = string.match(lineS, "contents:%s*(%d+)%s*/%s*%d+%s*item")
								or string.match(lineS, "(%d+)%s*item")
							local mJp = string.match(lineS, "中身:%s*(%d+)%s*/%s*%d+%s*個")
								or string.match(lineS, "アイテム%s*(%d+)%s*個")
							local nStr = mEn or mJp
							if nStr then
								contCnt = tonumber(nStr)
							end
						end
					end
				end
			end

			if ObjectHandleWindow.ContainerOplCount >= 320 then
				ObjectHandleWindow.ContainerOplCache = {}
				ObjectHandleWindow.ContainerOplCount = 0
			end
			if not ObjectHandleWindow.ContainerOplCache[objectId] then
				ObjectHandleWindow.ContainerOplCount = (ObjectHandleWindow.ContainerOplCount or 0) + 1
			end
			ObjectHandleWindow.ContainerOplCache[objectId] = {
				count  = contCnt,
				locked = isLocked,
				opened = (ObjectHandleWindow.OpenedContainers[objectId] ~= nil),
				exp    = now + 4.0,
			}
			SafeUnregisterPendingOpl(objectId)
			return contCnt, isLocked, true
		end

		-- Queue lightweight async OPL fetch (polled ~0.05s later in UpdateActive, then immediately unregistered!)
		if allowAsyncRegister and RegisterWindowData and not ObjectHandleWindow.PendingContainerOpl[objectId] then
			if (ObjectHandleWindow.PendingOplCount or 0) < 36 then
				local ok = pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
				if ok then
					ObjectHandleWindow.PendingContainerOpl[objectId] = now + 0.75
					ObjectHandleWindow.PendingOplCount = (ObjectHandleWindow.PendingOplCount or 0) + 1
				end
			end
		end
	end

	-- 4. Fallback to cached WindowData.ContainerWindow if previously opened
	if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
		and WindowData.ContainerWindow[objectId].numItems ~= nil then
		return tonumber(WindowData.ContainerWindow[objectId].numItems), false, true
	end

	return nil, false, false
end

----------------------------------------------------------------
-- 2. Dynamic Grow-Only Slot Pool (Zero DestroyWindow Churn)
----------------------------------------------------------------
local function AllocateOnePoolSlot()
	if ObjectHandleWindow.AllocatedCount >= ObjectHandleWindow.MAX_POOL then
		return nil
	end
	local idx        = ObjectHandleWindow.AllocatedCount + 1
	local winName    = "ArtemisObjHandle_" .. idx
	local anchorName = "ArtemisObjHandleAnchor_" .. idx

	if not DoesWindowNameExist(anchorName) then
		pcall(CreateWindowFromTemplate, anchorName, "ObjectHandleAnchorTemplate", "Root")
	end
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ObjectHandleWindow", "Root")
	end
	if not DoesWindowNameExist(winName) or not DoesWindowNameExist(anchorName) then
		return nil
	end

	ObjectHandleWindow.AllocatedCount = idx
	WindowSetShowing(anchorName, false)
	WindowSetShowing(winName, false)
	WindowSetAlpha(winName, 1.0)

	local slot = {
		slotIdx        = idx,
		winName        = winName,
		anchorName     = anchorName,
		objectId       = 0,
		isMobile       = false,
		isCorpse       = false,
		isOpenedCorpse = false,
		isLost         = false,
		contKind       = nil,
		contItemCount  = nil,
		contLocked     = false,
		notoIdx        = 1,
		rawNameW       = L"",
		displayW       = L"",
		plateW         = ObjectHandleWindow.MIN_W,
		lastPlateW     = -1,
		lastScale      = -1,
		lastStyleKey   = "",
		offsetX        = 0,
		offsetY        = 0,
		lastOffX       = 99999,
		lastOffY       = 99999,
		initX          = 0,
		initY          = 0,
	}
	ObjectHandleWindow.SlotPool[idx] = slot
	ObjectHandleWindow.FreeSlots[#ObjectHandleWindow.FreeSlots + 1] = idx
	return slot
end

local MEASURE_LBL_NAME = "ArtemisObjHandleMeasure"

local function EnsureMeasureLabel()
	if not DoesWindowNameExist(MEASURE_LBL_NAME) then
		pcall(CreateWindowFromTemplate, MEASURE_LBL_NAME, "ObjectHandleMeasureTemplate", "Root")
		if DoesWindowNameExist(MEASURE_LBL_NAME) then
			WindowSetScale(MEASURE_LBL_NAME, 1.0)
			WindowSetDimensions(MEASURE_LBL_NAME, 640, 28)
			WindowSetShowing(MEASURE_LBL_NAME, false)
		end
	end
end

local function EstimateWideTextWidth(dispW)
	if not dispW or dispW == L"" then
		return 84
	end
	if wstring and wstring.len and wstring.byte then
		local n = wstring.len(dispW)
		local px = 0
		for i = 1, n do
			local code = tonumber(wstring.byte(dispW, i)) or 0
			if code <= 127 then
				px = px + 8
			else
				px = px + 15
			end
		end
		return math.max(64, px)
	end
	return 140
end

local function MeasureHandlePlateWidth(dispW)
	local cached = ObjectHandleWindow.NameWidthCache[dispW]
	if cached then
		return cached
	end

	EnsureMeasureLabel()
	local textW = 0
	if DoesWindowNameExist(MEASURE_LBL_NAME) and LabelGetTextDimensions then
		WindowSetShowing(MEASURE_LBL_NAME, true)
		WindowSetScale(MEASURE_LBL_NAME, 1.0)
		WindowSetDimensions(MEASURE_LBL_NAME, 640, 28)
		LabelSetText(MEASURE_LBL_NAME, dispW)
		local lx, _ = LabelGetTextDimensions(MEASURE_LBL_NAME)
		textW = tonumber(lx) or 0
		LabelSetText(MEASURE_LBL_NAME, L"")
		WindowSetShowing(MEASURE_LBL_NAME, false)
	end
	if textW <= 2 then
		textW = EstimateWideTextWidth(dispW)
	end

	local plateW = math.max(ObjectHandleWindow.MIN_W, math.min(ObjectHandleWindow.MAX_W, math.ceil(textW) + 26))
	if (plateW % 2) ~= 0 then
		plateW = plateW + 1
	end

	if ObjectHandleWindow.NameWidthCount >= 256 then
		ObjectHandleWindow.NameWidthCache = {}
		ObjectHandleWindow.NameWidthCount = 0
	end
	ObjectHandleWindow.NameWidthCache[dispW] = plateW
	ObjectHandleWindow.NameWidthCount = ObjectHandleWindow.NameWidthCount + 1
	return plateW
end

local function EnsurePoolWarm()
	if ObjectHandleWindow.PoolInitialized then
		return
	end
	EnsureMeasureLabel()
	for _ = 1, ObjectHandleWindow.INITIAL_POOL do
		AllocateOnePoolSlot()
	end
	ObjectHandleWindow.PoolInitialized = true
end

local function AcquireSlot()
	EnsurePoolWarm()
	local nFree = #ObjectHandleWindow.FreeSlots
	if nFree == 0 then
		AllocateOnePoolSlot()
		nFree = #ObjectHandleWindow.FreeSlots
	end
	if nFree == 0 then
		return nil
	end
	local idx = ObjectHandleWindow.FreeSlots[nFree]
	ObjectHandleWindow.FreeSlots[nFree] = nil
	return ObjectHandleWindow.SlotPool[idx]
end

----------------------------------------------------------------
-- 3. Theme-Immune Styling & Cached Dimensions
----------------------------------------------------------------
local function ResolveCategoryColors(slot)
	if slot.isMobile then
		if Interface and slot.objectId == Interface.CurrentHonor then
			return { r = 196, g = 114, b = 255 }, { r = 152, g = 82, b = 226 }, { r = 232, g = 188, b = 255 }, "H"
		end
		local notoIdx = slot.notoIdx or 1
		local txt = ObjectHandleWindow.TextColors[notoIdx] or ObjectHandleWindow.TextColors[1]
		return txt, txt, txt, "M" .. tostring(notoIdx)
	elseif slot.contKind == "special_chest" then
		if ObjectHandleWindow.OpenedContainers[slot.objectId] and ObjectHandleWindow.CorpseOpenedMode == "check" then
			return { r = 196, g = 114, b = 255 }, { r = 142, g = 78, b = 198 }, { r = 224, g = 196, b = 255 }, "SCO"
		end
		return { r = 255, g = 88, b = 224 }, { r = 208, g = 68, b = 186 }, { r = 255, g = 228, b = 114 }, "SC"
	elseif slot.isCorpse then
		if slot.isOpenedCorpse and ObjectHandleWindow.CorpseOpenedMode == "check" then
			return { r = 74, g = 212, b = 138 }, { r = 56, g = 136, b = 96 }, { r = 176, g = 226, b = 194 }, "CO"
		end
		return { r = 246, g = 186, b = 52 }, { r = 182, g = 132, b = 38 }, { r = 255, g = 230, b = 142 }, "CU"
	elseif slot.contKind == "world_container" then
		if slot.contItemCount == 0 and not slot.contLocked then
			if ObjectHandleWindow.EmptyContainerMode == "dim" then
				return { r = 74, g = 84, b = 98 }, { r = 58, g = 66, b = 78 }, { r = 118, g = 128, b = 144 }, "CE"
			end
			return { r = 104, g = 152, b = 188 }, { r = 78, g = 96, b = 116 }, { r = 192, g = 212, b = 228 }, "CN"
		elseif slot.contLocked or (slot.contItemCount and slot.contItemCount >= 1) then
			return { r = 38, g = 228, b = 255 }, { r = 28, g = 168, b = 204 }, { r = 152, g = 246, b = 255 }, "CA"
		end
		return { r = 82, g = 196, b = 242 }, { r = 64, g = 144, b = 188 }, { r = 205, g = 238, b = 255 }, "CP"
	elseif slot.isLost then
		return { r = 74, g = 232, b = 142 }, { r = 46, g = 168, b = 98 }, { r = 166, g = 252, b = 200 }, "L"
	else
		return { r = 114, g = 172, b = 224 }, { r = 82, g = 92, b = 108 }, { r = 238, g = 242, b = 248 }, "I"
	end
end

local function ApplyHandleStyle(slot, isHovered, forceApply)
	if not slot or not slot.winName or not DoesWindowNameExist(slot.winName) then
		return
	end
	local accentCol, borderCol, textCol, catCode = ResolveCategoryColors(slot)
	local alphaPct = ObjectHandleWindow.BgAlphaPct or 75
	local styleKey = string.format("%s:%d:%d", catCode, isHovered and 1 or 0, alphaPct)

	if not forceApply and slot.lastStyleKey == styleKey then
		return
	end
	slot.lastStyleKey = styleKey

	local win     = slot.winName
	local baseA   = math.max(0.15, math.min(0.95, alphaPct / 100.0))
	local bgCol   = isHovered and PLATE_BG_HOVER or PLATE_BG_NORMAL
	if not isHovered and catCode == "SC" then
		bgCol = { r = 28, g = 12, b = 34 }
	end
	local bgAlpha = isHovered and math.min(0.96, baseA + 0.18) or baseA
	if not isHovered and catCode == "CE" then
		bgAlpha = math.max(0.25, baseA * 0.65)
	end

	-- Hide any legacy perimeter sub-nodes if an older XML template remained cached in memory
	if DoesWindowNameExist(win .. "BorderTop") then
		WindowSetShowing(win .. "BorderTop", false)
	end
	if DoesWindowNameExist(win .. "BorderBottom") then
		WindowSetShowing(win .. "BorderBottom", false)
	end
	if DoesWindowNameExist(win .. "BorderRight") then
		WindowSetShowing(win .. "BorderRight", false)
	end
	if DoesWindowNameExist(win .. "Border") then
		WindowSetShowing(win .. "Border", false)
	end

	if DoesWindowNameExist(win .. "BG") then
		WindowSetTintColor(win .. "BG", bgCol.r, bgCol.g, bgCol.b)
		WindowSetAlpha(win .. "BG", bgAlpha)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetTintColor(win .. "Accent", accentCol.r or 114, accentCol.g or 172, accentCol.b or 224)
		local accAlpha = isHovered and 1.0 or ((catCode == "CE") and 0.45 or math.min(0.92, baseA + 0.44))
		WindowSetAlpha(win .. "Accent", accAlpha)
	end
	if DoesWindowNameExist(win .. "Name") then
		LabelSetTextColor(win .. "Name", textCol.r or 238, textCol.g or 242, textCol.b or 248)
		WindowSetAlpha(win .. "Name", (not isHovered and catCode == "CE") and 0.62 or 1.0)
	end
end

local function UpdateSlotTextAndWidth(slot)
	local winName = slot.winName
	local nameLbl = winName .. "Name"
	EnsureStaticWStrings()

	local dispW = slot.rawNameW or L""
	if Artemis and Artemis.RepairUtf8MojibakeW then
		dispW = Artemis.RepairUtf8MojibakeW(dispW)
	end
	if (slot.isMobile or slot.isCorpse) and Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.Resolve then
		dispW = Artemis.MonsterNameReplacer.Resolve(dispW, slot.objectId, "objhandle", slot.isCorpse)
	end
	if slot.isCorpse and slot.isOpenedCorpse and ObjectHandleWindow.CorpseOpenedMode == "check" then
		dispW = CHECK_PREFIX_W .. dispW
	elseif slot.contKind and ObjectHandleWindow.OpenedContainers[slot.objectId] and ObjectHandleWindow.CorpseOpenedMode == "check" then
		dispW = CHECK_PREFIX_W .. dispW
	end

	if slot.contKind == "world_container" or slot.contKind == "special_chest" then
		if slot.contLocked and (slot.contItemCount == nil or slot.contItemCount == 0) then
			dispW = dispW .. W(" [鍵]")
		elseif slot.contItemCount ~= nil and slot.contItemCount >= 1 then
			dispW = dispW .. W(string.format(" [%d]", slot.contItemCount))
		elseif slot.contKind == "world_container" and slot.contItemCount == 0 and ObjectHandleWindow.EmptyContainerMode ~= "hide" then
			dispW = dispW .. W(" [空]")
		end
	end
	slot.displayW = dispW

	local plateW = MeasureHandlePlateWidth(dispW)
	slot.plateW  = plateW

	local targetSc = ObjectHandleWindow.ObjectHandleScale or 0.85
	if slot.lastScale ~= targetSc then
		slot.lastScale = targetSc
		WindowSetScale(winName, targetSc)
	end

	if slot.lastPlateW ~= plateW then
		slot.lastPlateW = plateW
		local plateH = ObjectHandleWindow.PLATE_H
		WindowSetDimensions(winName, plateW, plateH)
		if DoesWindowNameExist(winName .. "BG") then
			WindowClearAnchors(winName .. "BG")
			WindowAddAnchor(winName .. "BG", "topleft", winName, "topleft", 3, 0)
			WindowAddAnchor(winName .. "BG", "bottomright", winName, "bottomright", 0, 0)
		end
		if DoesWindowNameExist(winName .. "Accent") then
			WindowClearAnchors(winName .. "Accent")
			WindowAddAnchor(winName .. "Accent", "topleft", winName, "topleft", 0, 0)
			WindowAddAnchor(winName .. "Accent", "bottomleft", winName, "bottomleft", 0, 0)
		end
		if DoesWindowNameExist(nameLbl) then
			WindowClearAnchors(nameLbl)
			WindowAddAnchor(nameLbl, "topleft", winName, "topleft", 5, 2)
			WindowSetDimensions(nameLbl, math.max(20, plateW - 8), 20)
		end
	end

	-- Set text AFTER resizing & scaling so UOSA's C++ textRenderer centers glyphs inside the final width
	if DoesWindowNameExist(nameLbl) then
		LabelSetText(nameLbl, L"")
		LabelSetText(nameLbl, dispW)
	end
end
ObjectHandleWindow.UpdateSlotTextAndWidth = UpdateSlotTextAndWidth

local function GetRootScale()
	local rs = nil
	if WindowGetScale and DoesWindowNameExist and DoesWindowNameExist("Root") then
		rs = tonumber(WindowGetScale("Root"))
	end
	if not rs or rs <= 0.1 then
		rs = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	end
	if rs <= 0.1 then rs = 1.0 end
	return rs
end

-- BUG-150: Distance-prioritized symmetric near-neighbor candidates (zero allocation).
-- Max displacement is strictly bounded to ±2 rows vertically and ±stepX (<=48px) horizontally.
-- Eliminates bottom-to-top 12-row domino drift while separating stacked items cleanly.
local CASCADE_CAND_X = { 0,  0,  0, -1,  1,  0,  0, -1,  1, -1,  1 }
local CASCADE_CAND_Y = { 0, -1,  1,  0,  0, -2,  2, -1, -1,  1,  1 }
local CASCADE_CAND_N = #CASCADE_CAND_X

-- Phase A Frame-0 symmetric vertical bucketing (0, -1, +1, -2, +2, max ±2 rows)
local PHASE_A_OFF_Y  = { 0, -1,  1, -2,  2 }

local function ApplySlotAnchorOffset(slot, offX, offY, forceAnchor)
	offX = math.floor((tonumber(offX) or 0) + 0.5)
	offY = math.floor((tonumber(offY) or 0) + 0.5)
	slot.offsetX = offX
	slot.offsetY = offY
	if not forceAnchor and slot.lastOffX == offX and slot.lastOffY == offY then
		return
	end
	slot.lastOffX = offX
	slot.lastOffY = offY
	-- Both winName and anchorName are parented to "Root", so UOSA ProcessAnchors
	-- scales (offX, offY) by Root scale (rootScale).
	WindowClearAnchors(slot.winName)
	WindowAddAnchor(slot.winName, "center", slot.anchorName, "center", offX, offY)
end

----------------------------------------------------------------
-- 4. 2-Phase Screen-Space Bounded Near-Neighbor De-Overlap
----------------------------------------------------------------
function ObjectHandleWindow.ResolveCascadeOffsets(useLiveScreenPos)
	local n = ObjectHandleWindow.ActiveCount
	if n <= 0 then return end

	if not ObjectHandleWindow.CascadeEnabled or n == 1 then
		for i = 1, n do
			local s = ObjectHandleWindow.ActiveSlots[i]
			if s then
				ApplySlotAnchorOffset(s, 0, 0, false)
			end
		end
		return
	end

	-- Coordinate system: Root-UI pixels (screenPx / rootScale), matching WindowAddAnchor offset space 1:1
	local rootScale = GetRootScale()
	local ohScale   = math.max(0.5, tonumber(ObjectHandleWindow.ObjectHandleScale) or 0.85)
	local scaleRat  = ohScale / rootScale
	local stepY     = math.max(12, math.floor((ObjectHandleWindow.PLATE_H * scaleRat) + 2 + 0.5))
	local stepX     = math.max(24, math.min(48, math.floor((42 * scaleRat) + 0.5)))
	local openedMap = ObjectHandleWindow.OpenedContainers

	for i = 1, n do
		scratchOrder[i] = i
		local s = ObjectHandleWindow.ActiveSlots[i]
		local bx, by = s.initX or 0, s.initY or 0
		if useLiveScreenPos and DoesWindowNameExist(s.anchorName) and WindowGetScreenPosition then
			local sx, sy = WindowGetScreenPosition(s.anchorName)
			if sx and sy and (sx ~= 0 or sy ~= 0) then
				bx = sx / rootScale
				by = sy / rootScale
			end
		end
		s._sortX = bx
		s._sortY = by
		-- BUG-150: Importance-first priority so chests/corpses/mobs always claim (0, 0) first
		s._prio = (s.contKind == "special_chest" and not openedMap[s.objectId] and 4)
			or (((s.isCorpse and not s.isOpenedCorpse) or (s.contKind == "world_container" and (s.contLocked or (s.contItemCount and s.contItemCount >= 1)))) and 3)
			or (s.isMobile and 2)
			or 1
	end
	for i = n + 1, #scratchOrder do
		scratchOrder[i] = nil
	end

	table.sort(scratchOrder, function(a, b)
		local sa = ObjectHandleWindow.ActiveSlots[a]
		local sb = ObjectHandleWindow.ActiveSlots[b]
		if sa._prio ~= sb._prio then
			return sa._prio > sb._prio
		end
		local dy = (sa._sortY or 0) - (sb._sortY or 0)
		if math.abs(dy) > 3 then
			return (sa._sortY or 0) < (sb._sortY or 0)
		end
		local dx = (sa._sortX or 0) - (sb._sortX or 0)
		if math.abs(dx) > 2 then
			return (sa._sortX or 0) < (sb._sortX or 0)
		end
		return (sa.objectId or 0) < (sb.objectId or 0)
	end)

	local placedCount = 0
	for k = 1, n do
		local s = ObjectHandleWindow.ActiveSlots[scratchOrder[k]]
		local baseX = s._sortX or 0
		local baseY = s._sortY or 0
		local halfW = ((s.plateW or 140) * scaleRat) * 0.50 + 2
		local halfH = ((ObjectHandleWindow.PLATE_H * scaleRat) + 2) * 0.50

		local chosenOffX = 0
		local chosenOffY = 0

		if baseX ~= 0 or baseY ~= 0 then
			local bestOverlap = 1e18
			for c = 1, CASCADE_CAND_N do
				local candOffX = CASCADE_CAND_X[c] * stepX
				local candOffY = CASCADE_CAND_Y[c] * stepY
				local cx = baseX + candOffX
				local cy = baseY + candOffY
				local l  = cx - halfW
				local r  = cx + halfW
				local t  = cy - halfH
				local b  = cy + halfH

				local overlapArea = 0
				for p = 1, placedCount do
					local ox = math.min(r, scratchPlacedR[p]) - math.max(l, scratchPlacedL[p])
					if ox > 0 then
						local oy = math.min(b, scratchPlacedB[p]) - math.max(t, scratchPlacedT[p])
						if oy > 0 then
							overlapArea = overlapArea + (ox * oy)
							if overlapArea >= bestOverlap then
								break
							end
						end
					end
				end

				if overlapArea == 0 then
					chosenOffX = candOffX
					chosenOffY = candOffY
					break
				elseif overlapArea < bestOverlap then
					bestOverlap = overlapArea
					chosenOffX  = candOffX
					chosenOffY  = candOffY
				end
			end

			placedCount = placedCount + 1
			scratchPlacedL[placedCount] = (baseX + chosenOffX) - halfW
			scratchPlacedR[placedCount] = (baseX + chosenOffX) + halfW
			scratchPlacedT[placedCount] = (baseY + chosenOffY) - halfH
			scratchPlacedB[placedCount] = (baseY + chosenOffY) + halfH
		end

		ApplySlotAnchorOffset(s, chosenOffX, chosenOffY, false)
	end
end

----------------------------------------------------------------
-- 5. Theme-Immune Floating Quick Filter & Pin Mini-Bar
----------------------------------------------------------------
local function StyleBarButtonFixed(btnName, mode, labelText)
	local UI = Artemis and Artemis.UI
	if not UI or not DoesWindowNameExist(btnName) then return end

	local bg = BAR_BTN_NORMAL_BG
	local bd = BAR_BTN_NORMAL_BD
	local tc = { r = 214, g = 224, b = 238 }

	if mode == "active" then
		bg = BAR_BTN_ACTIVE_BG
		bd = BAR_BTN_ACTIVE_BD
		tc = { r = 248, g = 252, b = 255 }
	elseif mode == "pin" then
		bg = BAR_BTN_PIN_BG
		bd = BAR_BTN_PIN_BD
		tc = { r = 255, g = 238, b = 178 }
	elseif mode == "warn" then
		bg = BAR_BTN_WARN_BG
		bd = BAR_BTN_WARN_BD
		tc = { r = 255, g = 220, b = 224 }
	end

	local meta = UI.Buttons and UI.Buttons[btnName]
	if meta then
		meta.bg              = bg
		meta.border          = bd
		meta.textColor       = tc
		meta.hasCustomBg     = true
		meta.hasCustomBorder = true
	end
	UI.ApplyStyle(btnName .. "BG", bg)
	UI.ApplyStyle(btnName .. "Border", bd)
	if DoesWindowNameExist(btnName .. "BGStripe") then
		WindowSetShowing(btnName .. "BGStripe", false)
	end
	if labelText ~= nil and DoesWindowNameExist(btnName .. "Label") then
		LabelSetText(btnName .. "Label", W(labelText))
	end
	if DoesWindowNameExist(btnName .. "Label") then
		LabelSetTextColor(btnName .. "Label", tc.r, tc.g, tc.b)
	end
end

function ObjectHandleWindow.UpdateQuickBarVisibility()
	-- BUG-379: Always sync ControlBar toggle button even when QuickBarMode == "off"
	if Artemis and Artemis.ControlBar and Artemis.ControlBar.UpdateObjHandleVisual then
		Artemis.ControlBar.UpdateObjHandleVisual()
	end
	local bar = ObjectHandleWindow.QuickBarName
	if not DoesWindowNameExist(bar) then
		if ObjectHandleWindow.QuickBarMode == "off" then
			return
		end
		if ObjectHandleWindow.QuickBarMode == "always" or ObjectHandleWindow.Active or ObjectHandleWindow.Pinned then
			ObjectHandleWindow.EnsureQuickBarCreated()
		else
			return
		end
	end
	if not DoesWindowNameExist(bar) then return end

	local shouldShow = false
	if ObjectHandleWindow.QuickBarMode == "always" then
		shouldShow = true
	elseif ObjectHandleWindow.QuickBarMode == "auto" then
		shouldShow = (ObjectHandleWindow.Active == true) or (ObjectHandleWindow.Pinned == true)
	end

	if WindowGetShowing(bar) ~= shouldShow then
		WindowSetShowing(bar, shouldShow)
	end
	if shouldShow then
		ObjectHandleWindow.RefreshQuickBar()
	end
end

function ObjectHandleWindow.RefreshQuickBar()
	local bar = ObjectHandleWindow.QuickBarName
	if not DoesWindowNameExist(bar) then return end

	local UI = Artemis and Artemis.UI
	if UI then
		UI.ApplyStyle(bar .. "BG", BAR_BG_COLOR)
		UI.ApplyStyle(bar .. "Border", BAR_BORDER_COLOR)
		if DoesWindowNameExist(bar .. "BGStripe") then
			WindowSetShowing(bar .. "BGStripe", false)
		end
		if DoesWindowNameExist(bar .. "Accent") then
			WindowSetShowing(bar .. "Accent", false)
		end
		if UI.Windows and UI.Windows[bar] then
			UI.Windows[bar].movable = (not ObjectHandleWindow.QuickBarLocked)
		end
		WindowSetMovable(bar, not ObjectHandleWindow.QuickBarLocked)
	end

	local flt = (SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter) or {}
	local cur = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions and tonumber(SystemData.Settings.GameOptions.objectHandleFilter)) or 0
	if ObjectHandleWindow.ItemsOnly then
		cur = (flt.eItemsOnlyFilter ~= nil) and flt.eItemsOnlyFilter or 5
	end

	local fDynamic = (flt.eDynamicFilter ~= nil)   and flt.eDynamicFilter   or 0
	local fCorpse  = (flt.eCorpseFilter ~= nil)    and flt.eCorpseFilter    or 1
	local fNPC     = (flt.eNPCFilter ~= nil)       and flt.eNPCFilter       or 2
	local fMobile  = (flt.eMobileFilter ~= nil)    and flt.eMobileFilter    or 4
	local fItems   = (flt.eItemsOnlyFilter ~= nil) and flt.eItemsOnlyFilter or 5
	local isContOnly = (ObjectHandleWindow.ContainersOnly == true)
	local isKwOnly   = (ObjectHandleWindow.KeywordFilterOnly == true)
	local activeSlot = math.max(1, math.min(ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3, tonumber(ObjectHandleWindow.ActiveKeywordSlot) or 1))
	local kwBtnLabel = KW_BTN_LABELS[activeSlot] or "指定1"

	StyleBarButtonFixed(bar .. "BtnPin",     ObjectHandleWindow.Pinned and "pin" or "normal", ObjectHandleWindow.Pinned and "📌固定" or "固定")
	StyleBarButtonFixed(bar .. "BtnAll",     (not isContOnly and not isKwOnly and cur == fDynamic) and "active" or "normal", "全")
	StyleBarButtonFixed(bar .. "BtnCorpse",  (not isContOnly and not isKwOnly and cur == fCorpse)  and "active" or "normal", "死体")
	StyleBarButtonFixed(bar .. "BtnBox",     (isContOnly and not isKwOnly) and "active" or "normal", "箱")
	StyleBarButtonFixed(bar .. "BtnMobile",  (not isContOnly and not isKwOnly and cur == fMobile)  and "active" or "normal", "モバ")
	StyleBarButtonFixed(bar .. "BtnItems",   (not isContOnly and not isKwOnly and cur == fItems)   and "active" or "normal", "物")
	StyleBarButtonFixed(bar .. "BtnNPC",     (not isContOnly and not isKwOnly and cur == fNPC)     and "active" or "normal", "NPC")
	StyleBarButtonFixed(bar .. "BtnCustom",  isKwOnly and "active" or "normal", kwBtnLabel)
	StyleBarButtonFixed(bar .. "BtnCascade", ObjectHandleWindow.CascadeEnabled and "active" or "normal", "整列")

	local ignCnt = ObjectHandleWindow.GetIgnoredCount()
	local ignTxt = (ignCnt > 0) and string.format("除%d", math.min(99, ignCnt)) or "除0"
	StyleBarButtonFixed(bar .. "BtnIgnore",  (ignCnt > 0) and "warn" or "normal", ignTxt)
	StyleBarButtonFixed(bar .. "BtnMenu",    "normal", "≡")
	if Artemis and Artemis.ControlBar and Artemis.ControlBar.UpdateObjHandleVisual then
		Artemis.ControlBar.UpdateObjHandleVisual()
	end
end

function ObjectHandleWindow.OnQuickBarCustomClick()
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local maxSlots = ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3
	local curSlot  = math.max(1, math.min(maxSlots, tonumber(ObjectHandleWindow.ActiveKeywordSlot) or 1))

	if not ObjectHandleWindow.KeywordFilterOnly then
		if ObjectHandleWindow.HasKeywordInSlot(curSlot) then
			ObjectHandleWindow.SetFilterPreset("custom" .. tostring(curSlot))
			return
		end
		for s = 1, maxSlots do
			if ObjectHandleWindow.HasKeywordInSlot(s) then
				ObjectHandleWindow.SetFilterPreset("custom" .. tostring(s))
				return
			end
		end
		ObjectHandleWindow.OpenKeywordEditor(curSlot)
	else
		for step = 1, maxSlots - 1 do
			local cand = ((curSlot - 1 + step) % maxSlots) + 1
			if ObjectHandleWindow.HasKeywordInSlot(cand) then
				ObjectHandleWindow.SetFilterPreset("custom" .. tostring(cand))
				return
			end
		end
		ObjectHandleWindow.OpenKeywordEditor(curSlot)
	end
end

function ObjectHandleWindow.BuildCustomButtonTooltipW()
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local idx = math.max(1, math.min(ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3, tonumber(ObjectHandleWindow.ActiveKeywordSlot) or 1))
	local p = ObjectHandleWindow.KeywordPresets[idx]
	local slotLabelW = W(KW_SLOT_LABELS[idx] or "スロット 1")
	if p and p.name ~= "" then
		slotLabelW = slotLabelW .. W_Raw(" [" .. p.name .. "]")
	end
	local bodyW = W("対象フィルタ: キーワード指定") .. W_Raw(" (") .. slotLabelW .. W_Raw(")\n")
	if ObjectHandleWindow.HasKeywordInSlot(idx) then
		local prev = ObjectHandleWindow.GetKeywordSlotPreview(idx, 120)
		bodyW = bodyW .. W_Raw(prev) .. W_Raw("\n")
	else
		bodyW = bodyW .. W("未登録（クリックでキーワード設定を開く）") .. W_Raw("\n")
	end
	bodyW = bodyW .. W("左クリック: ON / スロット切替 | 右クリック: キーワード編集")
	return bodyW
end

function ObjectHandleWindow.EnsureQuickBarCreated()
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local bar = ObjectHandleWindow.QuickBarName
	if DoesWindowNameExist(bar) then return end

	local barW = 408
	local barH = 26

	UI.CreateWindow({
		name       = bar,
		width      = barW,
		height     = barH,
		point      = "top",
		relativeTo = "Root",
		x          = 0,
		y          = 56,
		visible    = false,
		movable    = not ObjectHandleWindow.QuickBarLocked,
		ignoreLock = true,
		savePos    = true,
		showAccent = false,
		bg         = BAR_BG_COLOR,
		border     = BAR_BORDER_COLOR,
		onRClick   = function()
			ObjectHandleWindow.OpenQuickContextMenu()
		end,
	})

	local x = 4
	local function AddBarBtn(suffix, w, text, tip, onClickFn, onRClickFn, onHoverFn)
		local bName = bar .. suffix
		UI.CreateButton(bar, bName, {
			text       = text,
			x          = x,
			y          = 3,
			width      = w,
			height     = 20,
			fontScale  = 0.72,
			bg         = BAR_BTN_NORMAL_BG,
			border     = BAR_BTN_NORMAL_BD,
			hoverBg    = { r = 46, g = 58, b = 78, a = 0.96 },
			hoverBorder = { r = 112, g = 188, b = 248, a = 1.0 },
			textColor  = { r = 226, g = 234, b = 246 },
			tooltip    = tip,
			onClick    = onClickFn,
			onHover    = onHoverFn,
			onRClick   = onRClickFn or function()
				ObjectHandleWindow.OpenQuickContextMenu()
			end,
		})
		x = x + w + 2
	end

	AddBarBtn("BtnPin", 46, "固定", "【ピン留め固定表示】\nONにすると Ctrl+Shift を離しても現在のオブジェクトハンドルを画面上に維持します。", function()
		ObjectHandleWindow.TogglePin()
	end)
	AddBarBtn("BtnAll", 28, "全", "対象フィルタ: すべて表示 (空箱0 Itemsは設定に応じて除外)", function()
		ObjectHandleWindow.SetFilterPreset("all")
	end)
	AddBarBtn("BtnCorpse", 38, "死体", "対象フィルタ: 死体のみ表示", function()
		ObjectHandleWindow.SetFilterPreset("corpse")
	end)
	AddBarBtn("BtnBox", 28, "箱", "対象フィルタ: コンテナのみ表示\n(トレハン箱・DH隠し箱・竜の巣・中身入り/鍵付き設置箱のみ抽出。空箱0 Itemsは自動除外)", function()
		ObjectHandleWindow.SetFilterPreset("containers")
	end)
	AddBarBtn("BtnMobile", 38, "モバ", "対象フィルタ: モバイルのみ表示", function()
		ObjectHandleWindow.SetFilterPreset("mobile")
	end)
	AddBarBtn("BtnItems", 28, "物", "対象フィルタ: 地面アイテムのみ表示", function()
		ObjectHandleWindow.SetFilterPreset("items")
	end)
	AddBarBtn("BtnNPC", 36, "NPC", "対象フィルタ: NPCのみ表示", function()
		ObjectHandleWindow.SetFilterPreset("npc")
	end)
	AddBarBtn("BtnCustom", 42, "指定1", "対象フィルタ: キーワード指定（左クリック: ON/切替 | 右クリック: 編集）", function()
		ObjectHandleWindow.OnQuickBarCustomClick()
	end, function()
		ObjectHandleWindow.OpenKeywordEditor(ObjectHandleWindow.ActiveKeywordSlot)
	end, function(btnName)
		local bodyW = ObjectHandleWindow.BuildCustomButtonTooltipW()
		if ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties then
			ItemProperties.SetActiveItem({
				windowName = btnName,
				itemId     = 998002,
				itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
				detail     = ItemProperties.DETAIL_LONG,
				title      = L"",
				body       = bodyW,
			})
		elseif Tooltips and Tooltips.CreateTextOnlyTooltip then
			Tooltips.CreateTextOnlyTooltip(btnName, bodyW)
			Tooltips.Finalize()
			Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
		end
	end)
	AddBarBtn("BtnCascade", 38, "整列", "【重なり自動縦ずらし】\n同じマスや横並びで重なるハンドルを自動で段違いに展開します。", function()
		ObjectHandleWindow.SetCascadeEnabled(not ObjectHandleWindow.CascadeEnabled)
	end)
	AddBarBtn("BtnIgnore", 38, "除0", "【一時除外リスト解除】\n右クリックで除外したオブジェクト記憶をすべて解除して再表示します。", function()
		ObjectHandleWindow.ClearIgnoredObjects(true)
	end)
	AddBarBtn("BtnMenu", 22, "≡", "オブジェクトハンドル詳細メニューを開く（右クリックでも開閉）", function()
		ObjectHandleWindow.OpenQuickContextMenu()
	end)

	ObjectHandleWindow.RefreshQuickBar()
end

----------------------------------------------------------------
-- 5b. Keyword Filter Editor Popup (3-Slot, Theme-Aware, JP/EN)
----------------------------------------------------------------
function ObjectHandleWindow.UpdateKeywordEditorLiveCount(rawOverride)
	local win = ObjectHandleWindow.KeywordEditorName
	if not DoesWindowNameExist(win .. "CountLbl") then return end
	local rawStr = rawOverride
	if rawStr == nil and DoesWindowNameExist(win .. "KwEditInput") and TextEditBoxGetText then
		rawStr = S(TextEditBoxGetText(win .. "KwEditInput"))
	end
	local inc, exc = ObjectHandleWindow.ParseKeywordExpression(tostring(rawStr or ""))
	if IsEnglishLocale() then
		LabelSetText(win .. "CountLbl", W_Raw(string.format("Match: %d / Exclude: %d", #inc, #exc)))
	else
		LabelSetText(win .. "CountLbl", W(string.format("対象: %d件 / 除外: %d件", #inc, #exc)))
	end
end

function ObjectHandleWindow.FlushKeywordEditorDraft()
	local win = ObjectHandleWindow.KeywordEditorName
	if not DoesWindowNameExist(win) or not ObjectHandleWindow.KeywordEditorDrafts then return end
	local s = ObjectHandleWindow.KeywordEditorSlot or 1
	local nameStr = ""
	local rawStr  = ""
	if DoesWindowNameExist(win .. "NameEditInput") and TextEditBoxGetText then
		nameStr = S(TextEditBoxGetText(win .. "NameEditInput"))
	end
	if DoesWindowNameExist(win .. "KwEditInput") and TextEditBoxGetText then
		rawStr = S(TextEditBoxGetText(win .. "KwEditInput"))
	end
	ObjectHandleWindow.KeywordEditorDrafts[s] = { name = nameStr, raw = rawStr }
end

function ObjectHandleWindow.RefreshKeywordEditorUI()
	local win = ObjectHandleWindow.KeywordEditorName
	if not DoesWindowNameExist(win) then return end
	local UI = Artemis and Artemis.UI
	local theme = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local curSlot = math.max(1, math.min(ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3, tonumber(ObjectHandleWindow.KeywordEditorSlot) or 1))
	ObjectHandleWindow.EnsureKeywordPresetsTable()

	if DoesWindowNameExist(win .. "Title") then
		LabelSetText(win .. "Title", W("オブジェクトハンドル キーワードフィルタ編集"))
	end
	if DoesWindowNameExist(win .. "NameLbl") then
		LabelSetText(win .. "NameLbl", W("スロット名 (任意):"))
	end
	if DoesWindowNameExist(win .. "KwLbl") then
		LabelSetText(win .. "KwLbl", W("キーワード (OR一致 / -除外):"))
	end
	if DoesWindowNameExist(win .. "GuideLbl") then
		LabelSetText(win .. "GuideLbl", W("カンマ(,) / 読点(、) / 改行で複数指定（OR）・先頭「-」で除外（NOT）"))
	end
	if DoesWindowNameExist(win .. "BtnApplyLabel") then LabelSetText(win .. "BtnApplyLabel", W("保存して適用")) end
	if DoesWindowNameExist(win .. "BtnSaveLabel")  then LabelSetText(win .. "BtnSaveLabel",  W("保存のみ")) end
	if DoesWindowNameExist(win .. "BtnClearLabel") then LabelSetText(win .. "BtnClearLabel", W("クリア")) end
	if DoesWindowNameExist(win .. "BtnCloseLabel") then LabelSetText(win .. "BtnCloseLabel", W("閉じる")) end

	for i = 1, (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) do
		local bName = win .. "SlotBtn" .. i
		local draft = ObjectHandleWindow.KeywordEditorDrafts and ObjectHandleWindow.KeywordEditorDrafts[i]
		local p     = ObjectHandleWindow.KeywordPresets[i]
		local nm    = TrimKeywordToken((draft and draft.name) or (p and p.name) or "")
		local rw    = (draft and draft.raw) or (p and p.raw) or ""
		local inc, exc = ObjectHandleWindow.ParseKeywordExpression(rw)
		local cnt   = #inc + #exc
		local lblW  = W(KW_SLOT_LABELS[i] or "スロット 1")
		if nm ~= "" then
			local shortNm = (#nm > 12) and (string.sub(nm, 1, 12) .. "..") or nm
			lblW = lblW .. W_Raw(": " .. shortNm)
		elseif cnt > 0 then
			lblW = lblW .. W_Raw(" (" .. tostring(cnt) .. ")")
		end
		if DoesWindowNameExist(bName .. "Label") then
			LabelSetText(bName .. "Label", lblW)
		end
		if UI and UI.Buttons and UI.Buttons[bName] then
			local isSel = (i == curSlot)
			local meta = UI.Buttons[bName]
			meta.btnStyle = isSel and "primary" or "default"
			local bg  = isSel and (theme.BtnPrimaryBG     or { r = 24, g = 88, b = 148, a = 0.96 }) or (theme.BtnBG     or { r = 30, g = 38, b = 52, a = 0.92 })
			local bdr = isSel and (theme.BtnPrimaryBorder or { r = 76, g = 194, b = 255, a = 1.0 }) or (theme.BtnBorder or { r = 64, g = 82, b = 108, a = 0.92 })
			meta.bg = bg
			meta.border = bdr
			UI.ApplyStyle(bName .. "BG", bg)
			UI.ApplyStyle(bName .. "Border", bdr)
			if UI.ApplyButtonTextColor then
				UI.ApplyButtonTextColor(bName, meta, false, nil, false)
			end
		end
	end

	ObjectHandleWindow.UpdateKeywordEditorLiveCount()
end

function ObjectHandleWindow.LoadSlotIntoKeywordEditor(slotIdx)
	local win = ObjectHandleWindow.KeywordEditorName
	if not DoesWindowNameExist(win) then return end
	local idx = math.max(1, math.min(ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3, tonumber(slotIdx) or 1))
	ObjectHandleWindow.KeywordEditorSlot = idx
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local draft = ObjectHandleWindow.KeywordEditorDrafts and ObjectHandleWindow.KeywordEditorDrafts[idx]
	local p     = ObjectHandleWindow.KeywordPresets[idx]
	local nm    = (draft and draft.name) or (p and p.name) or ""
	local rw    = (draft and draft.raw) or (p and p.raw) or ""
	if DoesWindowNameExist(win .. "NameEditInput") and TextEditBoxSetText then
		TextEditBoxSetText(win .. "NameEditInput", W_Raw(nm))
	end
	if DoesWindowNameExist(win .. "KwEditInput") and TextEditBoxSetText then
		TextEditBoxSetText(win .. "KwEditInput", W_Raw(rw))
	end
	ObjectHandleWindow.KeywordEditorLastRaw = rw
	ObjectHandleWindow.RefreshKeywordEditorUI()
	ObjectHandleWindow.UpdateKeywordEditorLiveCount(rw)
end

function ObjectHandleWindow.CloseKeywordEditor()
	local win = ObjectHandleWindow.KeywordEditorName
	if Artemis and Artemis.UI and Artemis.UI.BlurAllEditBoxes then
		pcall(Artemis.UI.BlurAllEditBoxes, true)
	end
	ObjectHandleWindow.KeywordEditorOpen   = false
	ObjectHandleWindow.KeywordEditorDrafts = nil
	if DoesWindowNameExist(win) then
		WindowSetShowing(win, false)
	end
end

function ObjectHandleWindow.EnsureKeywordEditorCreated()
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local win = ObjectHandleWindow.KeywordEditorName
	if DoesWindowNameExist(win) then return end

	local winW = 440
	local winH = 310

	UI.CreateWindow({
		name       = win,
		width      = winW,
		height     = winH,
		point      = "center",
		relativeTo = "Root",
		x          = 0,
		y          = -20,
		visible    = false,
		movable    = true,
		savePos    = true,
		showAccent = true,
	})

	UI.CreateLabel(win, win .. "Title", {
		text      = "オブジェクトハンドル キーワードフィルタ編集",
		x         = 14,
		y         = 10,
		width     = winW - 56,
		height    = 22,
		font      = "UO_Chat_UMEGOTHIC_14pt",
		fontScale = 0.96,
	})

	UI.CreateButton(win, win .. "CloseX", {
		text      = "×",
		x         = winW - 34,
		y         = 8,
		width     = 24,
		height    = 22,
		fontScale = 0.86,
		noStripe  = true,
		btnStyle  = "danger",
		tooltip   = "ウィンドウを閉じる",
		onClick   = function()
			ObjectHandleWindow.CloseKeywordEditor()
		end,
	})

	UI.CreateDivider(win, win .. "DivTop", {
		x = 12, y = 35, width = winW - 24, height = 1,
	})

	-- 3 Slot Selector Buttons
	local slotW = 134
	local slotGap = 7
	for i = 1, (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) do
		local sx = 14 + (i - 1) * (slotW + slotGap)
		UI.CreateButton(win, win .. "SlotBtn" .. i, {
			text      = KW_SLOT_LABELS[i] or "スロット 1",
			x         = sx,
			y         = 44,
			width     = slotW,
			height    = 24,
			fontScale = 0.80,
			noStripe  = true,
			tooltip   = "編集するプリセットスロットを切り替え（最大3スロット保存可能）",
			onClick   = function()
				ObjectHandleWindow.FlushKeywordEditorDraft()
				ObjectHandleWindow.LoadSlotIntoKeywordEditor(i)
			end,
		})
	end

	-- Slot Name input
	UI.CreateLabel(win, win .. "NameLbl", {
		text      = "スロット名 (任意):",
		x         = 14,
		y         = 80,
		width     = 134,
		height    = 20,
		fontScale = 0.84,
	})

	UI.CreateEditBox(win, win .. "NameEdit", {
		template = "ArtemisCrispEditBoxTemplate",
		x        = 150,
		y        = 76,
		width    = winW - 164,
		height   = 26,
		onEscape = function()
			if Artemis and Artemis.UI and Artemis.UI.BlurAllEditBoxes then
				Artemis.UI.BlurAllEditBoxes(true)
			end
		end,
	})

	-- Keyword header + live count
	UI.CreateLabel(win, win .. "KwLbl", {
		text      = "キーワード (OR一致 / -除外):",
		x         = 14,
		y         = 110,
		width     = 226,
		height    = 20,
		fontScale = 0.84,
	})

	UI.CreateLabel(win, win .. "CountLbl", {
		text      = "対象: 0件 / 除外: 0件",
		x         = 242,
		y         = 110,
		width     = winW - 256,
		height    = 20,
		align     = "right",
		fontScale = 0.82,
		role      = "accent",
	})

	UI.CreateLabel(win, win .. "GuideLbl", {
		text      = "カンマ(,) / 読点(、) / 改行で複数指定（OR）・先頭「-」で除外（NOT）",
		x         = 14,
		y         = 130,
		width     = winW - 28,
		height    = 18,
		fontScale = 0.76,
		role      = "muted",
	})

	UI.CreateEditBox(win, win .. "KwEdit", {
		template = "ArtemisMultilineMonoEditBoxTemplate",
		x        = 14,
		y        = 150,
		width    = winW - 28,
		height   = 106,
		onEscape = function()
			if Artemis and Artemis.UI and Artemis.UI.BlurAllEditBoxes then
				Artemis.UI.BlurAllEditBoxes(true)
			end
		end,
	})

	-- Bottom action bar
	UI.CreateButton(win, win .. "BtnApply", {
		text      = "保存して適用",
		x         = 14,
		y         = 268,
		width     = 136,
		height    = 28,
		fontScale = 0.84,
		noStripe  = true,
		btnStyle  = "primary",
		tooltip   = "このスロットを保存し、即座にキーワードフィルタをONにしてハンドルへ反映します",
		onClick   = function()
			ObjectHandleWindow.FlushKeywordEditorDraft()
			local s = ObjectHandleWindow.KeywordEditorSlot or 1
			local d = ObjectHandleWindow.KeywordEditorDrafts and ObjectHandleWindow.KeywordEditorDrafts[s]
			ObjectHandleWindow.SaveKeywordSlot(s, d and d.name or "", d and d.raw or "", true)
			ObjectHandleWindow.CloseKeywordEditor()
		end,
	})

	UI.CreateButton(win, win .. "BtnSave", {
		text      = "保存のみ",
		x         = 156,
		y         = 268,
		width     = 96,
		height    = 28,
		fontScale = 0.84,
		noStripe  = true,
		tooltip   = "フィルタ状態を変えずにこのスロットの設定だけ保存します",
		onClick   = function()
			ObjectHandleWindow.FlushKeywordEditorDraft()
			local s = ObjectHandleWindow.KeywordEditorSlot or 1
			local d = ObjectHandleWindow.KeywordEditorDrafts and ObjectHandleWindow.KeywordEditorDrafts[s]
			ObjectHandleWindow.SaveKeywordSlot(s, d and d.name or "", d and d.raw or "", false)
			ObjectHandleWindow.RefreshKeywordEditorUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnClear", {
		text      = "クリア",
		x         = 258,
		y         = 268,
		width     = 80,
		height    = 28,
		fontScale = 0.84,
		noStripe  = true,
		btnStyle  = "danger",
		tooltip   = "このスロットの名前とキーワード入力欄を空にします",
		onClick   = function()
			local s = ObjectHandleWindow.KeywordEditorSlot or 1
			if ObjectHandleWindow.KeywordEditorDrafts then
				ObjectHandleWindow.KeywordEditorDrafts[s] = { name = "", raw = "" }
			end
			if DoesWindowNameExist(win .. "NameEditInput") and TextEditBoxSetText then
				TextEditBoxSetText(win .. "NameEditInput", L"")
			end
			if DoesWindowNameExist(win .. "KwEditInput") and TextEditBoxSetText then
				TextEditBoxSetText(win .. "KwEditInput", L"")
			end
			ObjectHandleWindow.KeywordEditorLastRaw = ""
			ObjectHandleWindow.RefreshKeywordEditorUI()
			ObjectHandleWindow.UpdateKeywordEditorLiveCount("")
		end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text      = "閉じる",
		x         = 344,
		y         = 268,
		width     = 82,
		height    = 28,
		fontScale = 0.84,
		noStripe  = true,
		tooltip   = "キーワード編集ウィンドウを閉じます",
		onClick   = function()
			ObjectHandleWindow.CloseKeywordEditor()
		end,
	})

	if UI.ApplyThemeToAll then
		pcall(UI.ApplyThemeToAll)
	end
end

function ObjectHandleWindow.OpenKeywordEditor(slotIdx)
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	ObjectHandleWindow.EnsureKeywordEditorCreated()
	local win = ObjectHandleWindow.KeywordEditorName
	if not DoesWindowNameExist(win) then return end

	ObjectHandleWindow.KeywordEditorDrafts = {}
	for i = 1, (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) do
		local p = ObjectHandleWindow.KeywordPresets[i]
		ObjectHandleWindow.KeywordEditorDrafts[i] = {
			name = (p and p.name) or "",
			raw  = (p and p.raw) or "",
		}
	end
	local targetSlot = math.max(1, math.min(ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3, tonumber(slotIdx) or ObjectHandleWindow.ActiveKeywordSlot or 1))
	ObjectHandleWindow.KeywordEditorOpen      = true
	ObjectHandleWindow.KeywordEditorPollTimer = 0
	WindowSetShowing(win, true)
	ObjectHandleWindow.LoadSlotIntoKeywordEditor(targetSlot)
end

----------------------------------------------------------------
-- 6. Settings, Quick Actions & Context Menu API
----------------------------------------------------------------
function ObjectHandleWindow.LoadSavedPreferences()
	if not Interface then return end
	if Interface.LoadNumber then
		local sc = tonumber(Interface.LoadNumber("Artemis_ObjectHandleScalePct", 85)) or 85
		if sc < 65 or sc > 125 then sc = 85 end
		ObjectHandleWindow.ObjectHandleScale = sc / 100.0

		local bgA = tonumber(Interface.LoadNumber("Artemis_ObjectHandleBgAlphaV3", 75)) or 75
		if bgA < 15 or bgA > 95 then bgA = 75 end
		ObjectHandleWindow.BgAlphaPct = bgA

		local maxH = tonumber(Interface.LoadNumber("Artemis_ObjectHandleMaxCount", 64)) or 64
		if maxH < 16 or maxH > 150 then maxH = 64 end
		ObjectHandleWindow.MaxHandles = maxH
	end
	if Interface.LoadBoolean then
		ObjectHandleWindow.CascadeEnabled   = (Interface.LoadBoolean("Artemis_ObjectHandleCascade", true) ~= false)
		ObjectHandleWindow.RightClickIgnore = (Interface.LoadBoolean("Artemis_ObjectHandleRClickIgnore", true) ~= false)
		ObjectHandleWindow.QuickBarLocked   = (Interface.LoadBoolean("Artemis_ObjectHandleQuickBarLock", false) == true)
		ObjectHandleWindow.ContainersOnly   = (Interface.LoadBoolean("Artemis_ObjectHandleContOnly", false) == true)
	end
	if Interface.LoadString then
		local cMode = Interface.LoadString("Artemis_ObjectHandleCorpseMode", "check")
		if cMode == "check" or cMode == "hide" or cMode == "normal" then
			ObjectHandleWindow.CorpseOpenedMode = cMode
		else
			ObjectHandleWindow.CorpseOpenedMode = "check"
		end
		local eMode = Interface.LoadString("Artemis_ObjectHandleEmptyBoxMode", "hide")
		if eMode == "hide" or eMode == "dim" or eMode == "normal" then
			ObjectHandleWindow.EmptyContainerMode = eMode
		else
			ObjectHandleWindow.EmptyContainerMode = "hide"
		end
		local bMode = Interface.LoadString("Artemis_ObjectHandleQuickBarMode", "auto")
		if bMode == "auto" or bMode == "always" or bMode == "off" then
			ObjectHandleWindow.QuickBarMode = bMode
		else
			ObjectHandleWindow.QuickBarMode = "auto"
		end
	end
	ObjectHandleWindow.LoadKeywordPreferences()
end

function ObjectHandleWindow.SetScalePct(pct)
	local cleanPct = math.max(65, math.min(125, math.floor((tonumber(pct) or 85) + 0.5)))
	ObjectHandleWindow.ObjectHandleScale = cleanPct / 100.0
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_ObjectHandleScalePct", cleanPct)
	end
	for i = 1, ObjectHandleWindow.ActiveCount do
		local slot = ObjectHandleWindow.ActiveSlots[i]
		if slot and DoesWindowNameExist(slot.winName) then
			slot.lastScale = -1
			UpdateSlotTextAndWidth(slot)
		end
	end
	ObjectHandleWindow.ResolveCascadeOffsets(true)
end

function ObjectHandleWindow.GetScalePct()
	return math.floor((tonumber(ObjectHandleWindow.ObjectHandleScale) or 0.85) * 100 + 0.5)
end

function ObjectHandleWindow.SetBgAlphaPct(pct)
	local clean = math.max(15, math.min(95, math.floor((tonumber(pct) or 75) + 0.5)))
	ObjectHandleWindow.BgAlphaPct = clean
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_ObjectHandleBgAlphaV3", clean)
	end
	for i = 1, ObjectHandleWindow.ActiveCount do
		local slot = ObjectHandleWindow.ActiveSlots[i]
		if slot then
			ApplyHandleStyle(slot, ObjectHandleWindow.mouseOverId == slot.objectId, true)
		end
	end
end

function ObjectHandleWindow.GetBgAlphaPct()
	return tonumber(ObjectHandleWindow.BgAlphaPct) or 75
end

function ObjectHandleWindow.SetMaxHandles(cnt)
	local clean = math.max(16, math.min(150, math.floor((tonumber(cnt) or 64) + 0.5)))
	ObjectHandleWindow.MaxHandles = clean
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_ObjectHandleMaxCount", clean)
	end
	if ObjectHandleWindow.Active and ObjectHandleWindow.LastSnapshot then
		ObjectHandleWindow.RebuildFromLastSnapshot()
	end
end

function ObjectHandleWindow.GetMaxHandles()
	return tonumber(ObjectHandleWindow.MaxHandles) or 64
end

function ObjectHandleWindow.SetCascadeEnabled(flag)
	ObjectHandleWindow.CascadeEnabled = (flag == true)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_ObjectHandleCascade", ObjectHandleWindow.CascadeEnabled)
	end
	ObjectHandleWindow.ResolveCascadeOffsets(true)
	ObjectHandleWindow.RefreshQuickBar()
end

function ObjectHandleWindow.GetCascadeEnabled()
	return ObjectHandleWindow.CascadeEnabled == true
end

function ObjectHandleWindow.SetCorpseOpenedMode(mode)
	if mode ~= "check" and mode ~= "hide" and mode ~= "normal" then
		mode = "check"
	end
	ObjectHandleWindow.CorpseOpenedMode = mode
	if Interface and Interface.SaveString then
		Interface.SaveString("Artemis_ObjectHandleCorpseMode", mode)
	end
	if ObjectHandleWindow.Active then
		if ObjectHandleWindow.LastSnapshot then
			ObjectHandleWindow.RebuildFromLastSnapshot()
		else
			for i = ObjectHandleWindow.ActiveCount, 1, -1 do
				local slot = ObjectHandleWindow.ActiveSlots[i]
				if slot and slot.isCorpse then
					slot.isOpenedCorpse = IsCorpseAlreadyOpened(slot.objectId)
					if slot.isOpenedCorpse and mode == "hide" then
						ObjectHandle.DestroyObjectWindow(slot.objectId)
					else
						UpdateSlotTextAndWidth(slot)
						ApplyHandleStyle(slot, ObjectHandleWindow.mouseOverId == slot.objectId, true)
					end
				end
			end
			ObjectHandleWindow.ResolveCascadeOffsets(true)
		end
	end
end

function ObjectHandleWindow.GetCorpseOpenedMode()
	return ObjectHandleWindow.CorpseOpenedMode or "check"
end

function ObjectHandleWindow.SetEmptyContainerMode(mode)
	if mode ~= "hide" and mode ~= "dim" and mode ~= "normal" then
		mode = "hide"
	end
	ObjectHandleWindow.EmptyContainerMode = mode
	if Interface and Interface.SaveString then
		Interface.SaveString("Artemis_ObjectHandleEmptyBoxMode", mode)
	end
	if (ObjectHandleWindow.Active or ObjectHandleWindow.Pinned) and ObjectHandleWindow.LastSnapshot then
		ObjectHandleWindow.RebuildFromLastSnapshot()
	end
	ObjectHandleWindow.RefreshQuickBar()
	if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.RefreshWindowIfOpen then
		pcall(Artemis.ContainerFilter.RefreshWindowIfOpen)
	end
end

function ObjectHandleWindow.GetEmptyContainerMode()
	return ObjectHandleWindow.EmptyContainerMode or "hide"
end

function ObjectHandleWindow.NotifyContainerState(containerId, numItems, isCorpse)
	containerId = tonumber(containerId) or 0
	if containerId <= 0 then return end
	local now = NowSec()
	-- BUG-578 (ML-15): Prune expired OpenedContainers entries so map stays bounded
	if not ObjectHandleWindow.OpenedContainers[containerId] then
		ObjectHandleWindow.OpenedContainerCount = (ObjectHandleWindow.OpenedContainerCount or 0) + 1
		if ObjectHandleWindow.OpenedContainerCount > 240 then
			ObjectHandleWindow.OpenedContainerCount = PruneExpiredMap(ObjectHandleWindow.OpenedContainers)
			if ObjectHandleWindow.OpenedContainerCount > 512 then
				ObjectHandleWindow.OpenedContainers = {}
				ObjectHandleWindow.OpenedContainerCount = 0
			end
		end
	end
	ObjectHandleWindow.OpenedContainers[containerId] = now + 2700
	if isCorpse then
		ObjectHandleWindow.MarkCorpseOpened(containerId)
		return
	end
	if numItems ~= nil then
		local cnt = tonumber(numItems) or 0
		ObjectHandleWindow.ContainerOplCache[containerId] = {
			count  = cnt,
			locked = false,
			opened = true,
			exp    = now + 180.0,
		}
		local slot = ObjectHandleWindow.HandleMeta[containerId]
		if slot and slot.contKind then
			slot.contItemCount = cnt
			slot.contLocked    = false
			if cnt == 0 and ObjectHandleWindow.EmptyContainerMode == "hide" then
				ObjectHandle.DestroyObjectWindow(containerId)
				if ObjectHandleWindow.ActiveCount > 1 and ObjectHandleWindow.CascadeEnabled then
					ObjectHandleWindow.ResolveCascadeOffsets(true)
				end
			else
				UpdateSlotTextAndWidth(slot)
				ApplyHandleStyle(slot, ObjectHandleWindow.mouseOverId == containerId, true)
				if ObjectHandleWindow.ActiveCount > 1 and ObjectHandleWindow.CascadeEnabled then
					ObjectHandleWindow.ResolveCascadeOffsets(true)
				end
			end
		end
	end
end

function ObjectHandleWindow.SetRightClickIgnore(flag)
	ObjectHandleWindow.RightClickIgnore = (flag == true)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_ObjectHandleRClickIgnore", ObjectHandleWindow.RightClickIgnore)
	end
	ObjectHandleWindow.RefreshQuickBar()
end

function ObjectHandleWindow.GetRightClickIgnore()
	return ObjectHandleWindow.RightClickIgnore == true
end

function ObjectHandleWindow.SetQuickBarMode(mode)
	if mode ~= "auto" and mode ~= "always" and mode ~= "off" then
		mode = "auto"
	end
	ObjectHandleWindow.QuickBarMode = mode
	if Interface and Interface.SaveString then
		Interface.SaveString("Artemis_ObjectHandleQuickBarMode", mode)
	end
	ObjectHandleWindow.UpdateQuickBarVisibility()
end

function ObjectHandleWindow.GetQuickBarMode()
	return ObjectHandleWindow.QuickBarMode or "auto"
end

function ObjectHandleWindow.SetQuickBarLocked(flag)
	ObjectHandleWindow.QuickBarLocked = (flag == true)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_ObjectHandleQuickBarLock", ObjectHandleWindow.QuickBarLocked)
	end
	ObjectHandleWindow.RefreshQuickBar()
end

function ObjectHandleWindow.MarkCorpseOpened(corpseId)
	corpseId = tonumber(corpseId) or 0
	if corpseId <= 0 then return end

	if not ObjectHandleWindow.OpenedCorpses[corpseId] then
		ObjectHandleWindow.OpenedCorpseCount = ObjectHandleWindow.OpenedCorpseCount + 1
		if ObjectHandleWindow.OpenedCorpseCount > 220 then
			ObjectHandleWindow.OpenedCorpseCount = PruneExpiredMap(ObjectHandleWindow.OpenedCorpses)
		end
	end
	ObjectHandleWindow.OpenedCorpses[corpseId] = NowSec() + 2700

	local slot = ObjectHandleWindow.HandleMeta[corpseId]
	if slot then
		slot.isCorpse       = true
		slot.isOpenedCorpse = true
		if ObjectHandleWindow.CorpseOpenedMode == "hide" then
			ObjectHandle.DestroyObjectWindow(corpseId)
		else
			UpdateSlotTextAndWidth(slot)
			ApplyHandleStyle(slot, ObjectHandleWindow.mouseOverId == corpseId, true)
			ObjectHandleWindow.ResolveCascadeOffsets(true)
		end
	end
end

function ObjectHandleWindow.AddIgnoredObject(objectId)
	objectId = tonumber(objectId) or 0
	if objectId <= 0 then return end
	if not ObjectHandleWindow.IgnoredIds[objectId] then
		ObjectHandleWindow.IgnoredCount = ObjectHandleWindow.IgnoredCount + 1
		if ObjectHandleWindow.IgnoredCount > 240 then
			ObjectHandleWindow.IgnoredCount = PruneExpiredMap(ObjectHandleWindow.IgnoredIds)
		end
	end
	ObjectHandleWindow.IgnoredIds[objectId] = NowSec() + 1800
	ObjectHandleWindow.RefreshQuickBar()
end

function ObjectHandleWindow.GetIgnoredCount()
	local n = PruneExpiredMap(ObjectHandleWindow.IgnoredIds)
	ObjectHandleWindow.IgnoredCount = n
	local cList = ContainerWindow and ContainerWindow.IgnoreItems
	if type(cList) == "table" then
		for i = 1, #cList do
			local cid = cList[i] and cList[i].id
			if cid and not ObjectHandleWindow.IgnoredIds[cid] then
				n = n + 1
			end
		end
	end
	return n
end

function ObjectHandleWindow.ClearIgnoredObjects(rebuildNow)
	ObjectHandleWindow.IgnoredIds   = {}
	ObjectHandleWindow.IgnoredCount = 0
	if ContainerWindow then
		ContainerWindow.IgnoreItems = {}
	end
	ObjectHandleWindow.RefreshQuickBar()
	if rebuildNow and (ObjectHandleWindow.Active or ObjectHandleWindow.Pinned) and ObjectHandleWindow.LastSnapshot then
		ObjectHandleWindow.RebuildFromLastSnapshot()
	end
end

function ObjectHandleWindow.ClearOpenedCorpses()
	ObjectHandleWindow.OpenedCorpses     = {}
	ObjectHandleWindow.OpenedCorpseCount = 0
	for i = 1, ObjectHandleWindow.ActiveCount do
		local slot = ObjectHandleWindow.ActiveSlots[i]
		if slot and slot.isCorpse and slot.isOpenedCorpse then
			slot.isOpenedCorpse = false
			UpdateSlotTextAndWidth(slot)
			ApplyHandleStyle(slot, ObjectHandleWindow.mouseOverId == slot.objectId, true)
		end
	end
end

function ObjectHandleWindow.TogglePin()
	ObjectHandleWindow.Pinned = not ObjectHandleWindow.Pinned
	if ObjectHandleWindow.Pinned then
		if not ObjectHandleWindow.Active and ObjectHandleWindow.LastSnapshot then
			ObjectHandleWindow.RebuildFromLastSnapshot()
		end
		-- BUG-379: Guide the user when toggled ON with no active handles cached yet
		if (tonumber(ObjectHandleWindow.ActiveCount) or 0) == 0 then
			if WindowUtils and WindowUtils.SendOverheadText then
				pcall(WindowUtils.SendOverheadText, W("ハンドル固定 ON（Ctrl+Shift を 1 回押すと周囲を取得して固定維持します）"), 1152, true)
			end
		end
	else
		if not ObjectHandleWindow.EngineHeld then
			ObjectHandleWindow.ForceCloseAllHandles()
		end
	end
	ObjectHandleWindow.UpdateQuickBarVisibility()
end

function ObjectHandleWindow.SetFilterPreset(presetKey)
	local flt = (SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter) or {}
	local fDynamic = (flt.eDynamicFilter ~= nil)   and flt.eDynamicFilter   or 0
	local fCorpse  = (flt.eCorpseFilter ~= nil)    and flt.eCorpseFilter    or 1
	local fNPC     = (flt.eNPCFilter ~= nil)       and flt.eNPCFilter       or 2
	local fVendor  = (flt.eNPCVendorFilter ~= nil) and flt.eNPCVendorFilter or 3
	local fMobile  = (flt.eMobileFilter ~= nil)    and flt.eMobileFilter    or 4
	local fItems   = (flt.eItemsOnlyFilter ~= nil) and flt.eItemsOnlyFilter or 5
	local fLost    = (flt.eLostItemsOnlyFilter ~= nil) and flt.eLostItemsOnlyFilter or 6

	local targetVal  = fDynamic
	local isContOnly = false
	local isKwOnly   = false
	if presetKey == "custom" or presetKey == "custom1" or presetKey == "custom2" or presetKey == "custom3" then
		targetVal = fDynamic
		isKwOnly  = true
		if presetKey == "custom1" then
			ObjectHandleWindow.ActiveKeywordSlot = 1
		elseif presetKey == "custom2" then
			ObjectHandleWindow.ActiveKeywordSlot = 2
		elseif presetKey == "custom3" then
			ObjectHandleWindow.ActiveKeywordSlot = 3
		end
	elseif presetKey == "containers" then
		targetVal  = fDynamic
		isContOnly = true
	elseif presetKey == "corpse" then
		targetVal = fCorpse
	elseif presetKey == "mobile" then
		targetVal = fMobile
	elseif presetKey == "items" then
		targetVal = fItems
	elseif presetKey == "npc" then
		targetVal = fNPC
	elseif presetKey == "vendor" then
		targetVal = fVendor
	elseif presetKey == "lost" then
		targetVal = fLost
	elseif type(presetKey) == "number" then
		targetVal = presetKey
	end

	ObjectHandleWindow.ContainersOnly    = isContOnly
	ObjectHandleWindow.KeywordFilterOnly = isKwOnly
	ObjectHandleWindow.ItemsOnly         = false
	ObjectHandleWindow.LostItemsOnly     = false
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_ObjectHandleContOnly", isContOnly)
	end
	ObjectHandleWindow.SaveKeywordPreferences()

	if SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
		SystemData.Settings.GameOptions.objectHandleFilter = targetVal
		if UserSettingsChanged then
			pcall(UserSettingsChanged)
		end
	end

	if (ObjectHandleWindow.Active or ObjectHandleWindow.Pinned) and ObjectHandleWindow.LastSnapshot then
		ObjectHandleWindow.RebuildFromLastSnapshot()
	end
	ObjectHandleWindow.RefreshQuickBar()
	if Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI
		and DoesWindowNameExist("ArtemisSettingsWindow") and WindowGetShowing("ArtemisSettingsWindow") then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function ObjectHandleWindow.CycleFilterPreset()
	local flt = (SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter) or {}
	local cur = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions and tonumber(SystemData.Settings.GameOptions.objectHandleFilter)) or 0
	local fDynamic = (flt.eDynamicFilter ~= nil)   and flt.eDynamicFilter   or 0
	local fCorpse  = (flt.eCorpseFilter ~= nil)    and flt.eCorpseFilter    or 1
	local fMobile  = (flt.eMobileFilter ~= nil)    and flt.eMobileFilter    or 4
	local fItems   = (flt.eItemsOnlyFilter ~= nil) and flt.eItemsOnlyFilter or 5

	local nextPreset, label = "corpse", "死体のみ"
	if ObjectHandleWindow.ContainersOnly then
		nextPreset, label = fItems, "アイテムのみ"
	elseif cur == fDynamic then
		nextPreset, label = "corpse", "死体のみ"
	elseif cur == fCorpse then
		nextPreset, label = "containers", "コンテナのみ (空箱除外)"
	elseif cur == fItems then
		nextPreset, label = fMobile, "モバイルのみ"
	else
		nextPreset, label = fDynamic, "すべて"
	end

	ObjectHandleWindow.SetFilterPreset(nextPreset)
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, W("ハンドル対象: " .. label), 1152, true)
	end
end

function ObjectHandleWindow.OpenQuickContextMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()

	local flt = (SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter) or {}
	local curFlt = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions and tonumber(SystemData.Settings.GameOptions.objectHandleFilter)) or 0
	local fDynamic = (flt.eDynamicFilter ~= nil)   and flt.eDynamicFilter   or 0
	local fCorpse  = (flt.eCorpseFilter ~= nil)    and flt.eCorpseFilter    or 1
	local fMobile  = (flt.eMobileFilter ~= nil)    and flt.eMobileFilter    or 4
	local fItems   = (flt.eItemsOnlyFilter ~= nil) and flt.eItemsOnlyFilter or 5
	local fNPC     = (flt.eNPCFilter ~= nil)       and flt.eNPCFilter       or 2
	local isContOnly = (ObjectHandleWindow.ContainersOnly == true)
	local isKwOnly   = (ObjectHandleWindow.KeywordFilterOnly == true)
	local activeSlot = tonumber(ObjectHandleWindow.ActiveKeywordSlot) or 1

	ContextMenu.CreateLuaContextMenuItemWithString(W("★ コンテナ・戦利品フィルター設定を開く..."), 0, "open_cont_flt", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ キーワードフィルタを編集 (3スロット)..."), 0, "open_kw_editor", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(L"", 0, "sep0", nil, false)

	ContextMenu.CreateLuaContextMenuItemWithString(W("ピン留め固定表示 (Ctrl+Shift離しても維持)"), 0, "toggle_pin", nil, ObjectHandleWindow.Pinned == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W("重なり自動縦ずらし展開 (カスケード)"), 0, "toggle_cascade", nil, ObjectHandleWindow.CascadeEnabled == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W("右クリックした対象を一時除外記憶"), 0, "toggle_rclick_ignore", nil, ObjectHandleWindow.RightClickIgnore == true)

	ContextMenu.CreateLuaContextMenuItemWithString(L"", 0, "sep1", nil, false)

	ObjectHandleWindow.EnsureKeywordPresetsTable()
	local filterSub = {
		{ str = W("すべて表示"),                     flags = 0, returnCode = "flt_all",    pressed = (not isContOnly and not isKwOnly and curFlt == fDynamic) },
		{ str = W("死体のみ"),                       flags = 0, returnCode = "flt_corpse", pressed = (not isContOnly and not isKwOnly and curFlt == fCorpse)  },
		{ str = W("箱・コンテナのみ (宝箱/竜の巣/設置箱)"), flags = 0, returnCode = "flt_cont",   pressed = (isContOnly and not isKwOnly) },
		{ str = W("モバイルのみ"),                   flags = 0, returnCode = "flt_mobile", pressed = (not isContOnly and not isKwOnly and curFlt == fMobile)  },
		{ str = W("アイテムのみ"),                   flags = 0, returnCode = "flt_items",  pressed = (not isContOnly and not isKwOnly and curFlt == fItems)   },
		{ str = W("NPCのみ"),                        flags = 0, returnCode = "flt_npc",    pressed = (not isContOnly and not isKwOnly and curFlt == fNPC)     },
	}
	for s = 1, (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) do
		local p = ObjectHandleWindow.KeywordPresets[s]
		local entryW = W(KW_BTN_LABELS[s] or "指定1")
		if p and p.name ~= "" then
			entryW = entryW .. W_Raw(" [" .. p.name .. "]")
		elseif ObjectHandleWindow.HasKeywordInSlot(s) then
			entryW = entryW .. W_Raw(" [" .. ObjectHandleWindow.GetKeywordSlotPreview(s, 22) .. "]")
		else
			entryW = entryW .. W(" (未設定)")
		end
		filterSub[#filterSub + 1] = {
			str        = entryW,
			flags      = 0,
			returnCode = "flt_custom" .. tostring(s),
			pressed    = (isKwOnly and activeSlot == s),
		}
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("表示対象フィルタ"), 0, "sub_flt", nil, false, filterSub)

	local eMode = ObjectHandleWindow.EmptyContainerMode or "hide"
	local emptySub = {
		{ str = W("0 Items確定の空箱を自動非表示 (標準)"), flags = 0, returnCode = "empty_hide",   pressed = (eMode == "hide")   },
		{ str = W("空箱を暗く減光して表示 ([空])"),        flags = 0, returnCode = "empty_dim",    pressed = (eMode == "dim")    },
		{ str = W("通常表示 (空箱も区別しない)"),          flags = 0, returnCode = "empty_normal", pressed = (eMode == "normal") },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("空箱 (0 Items) の表示"), 0, "sub_empty", nil, false, emptySub)

	local cMode = ObjectHandleWindow.CorpseOpenedMode or "check"
	local corpseSub = {
		{ str = W("✓ チェックマークを付ける (標準)"), flags = 0, returnCode = "corpse_check",  pressed = (cMode == "check")  },
		{ str = W("開封済みの死体を自動非表示"),      flags = 0, returnCode = "corpse_hide",   pressed = (cMode == "hide")   },
		{ str = W("通常表示 (区別しない)"),           flags = 0, returnCode = "corpse_normal", pressed = (cMode == "normal") },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("開封済み死体の表示"), 0, "sub_corpse", nil, false, corpseSub)

	local curA = ObjectHandleWindow.GetBgAlphaPct()
	local alphaSub = {
		{ str = W("30% (クリア半透明)"),     flags = 0, returnCode = "alpha_30", pressed = (math.abs(curA - 30) <= 5) },
		{ str = W("50% (半透明)"),           flags = 0, returnCode = "alpha_50", pressed = (math.abs(curA - 50) <= 5) },
		{ str = W("75% (標準・視認重視)"),   flags = 0, returnCode = "alpha_75", pressed = (math.abs(curA - 75) <= 5) },
		{ str = W("85% (濃色)"),             flags = 0, returnCode = "alpha_85", pressed = (math.abs(curA - 85) <= 5) },
		{ str = W("95% (ほぼ不透明)"),       flags = 0, returnCode = "alpha_95", pressed = (math.abs(curA - 95) <= 5) },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("ハンドル背景の不透明度"), 0, "sub_alpha", nil, false, alphaSub)

	-- BUG-066: Add Display Scale (75..115%) & Max Simultaneous Handles (32..150) submenus
	local curSc = ObjectHandleWindow.GetScalePct()
	local scaleSub = {
		{ str = W("75% (小型)"),      flags = 0, returnCode = "scale_75",  pressed = (math.abs(curSc - 75) <= 4)  },
		{ str = W("85% (標準)"),      flags = 0, returnCode = "scale_85",  pressed = (math.abs(curSc - 85) <= 4)  },
		{ str = W("95% (やや大きめ)"),flags = 0, returnCode = "scale_95",  pressed = (math.abs(curSc - 95) <= 4)  },
		{ str = W("105% (大きめ)"),   flags = 0, returnCode = "scale_105", pressed = (math.abs(curSc - 105) <= 4) },
		{ str = W("115% (特大)"),     flags = 0, returnCode = "scale_115", pressed = (math.abs(curSc - 115) <= 4) },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W(string.format("ハンドルの表示倍率 (%d%%)", curSc)), 0, "sub_scale", nil, false, scaleSub)

	local curMaxH = ObjectHandleWindow.GetMaxHandles()
	local maxHSub = {
		{ str = W("32件 (超軽量)"), flags = 0, returnCode = "maxh_32",  pressed = (curMaxH == 32)  },
		{ str = W("48件 (軽量)"),   flags = 0, returnCode = "maxh_48",  pressed = (curMaxH == 48)  },
		{ str = W("64件 (標準)"),   flags = 0, returnCode = "maxh_64",  pressed = (curMaxH == 64)  },
		{ str = W("96件 (多め)"),   flags = 0, returnCode = "maxh_96",  pressed = (curMaxH == 96)  },
		{ str = W("120件 (広域)"),  flags = 0, returnCode = "maxh_120", pressed = (curMaxH == 120) },
		{ str = W("150件 (最大)"),  flags = 0, returnCode = "maxh_150", pressed = (curMaxH == 150) },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W(string.format("最大同時表示数 (%d件)", curMaxH)), 0, "sub_maxh", nil, false, maxHSub)

	local bMode = ObjectHandleWindow.GetQuickBarMode()
	local barSub = {
		{ str = W("ハンドル表示に連動 (標準)"), flags = 0, returnCode = "bar_auto",   pressed = (bMode == "auto")   },
		{ str = W("常時画面に表示"),            flags = 0, returnCode = "bar_always", pressed = (bMode == "always") },
		{ str = W("ミニバーを非表示"),          flags = 0, returnCode = "bar_off",    pressed = (bMode == "off")    },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("クイックバーの表示モード"), 0, "sub_bar", nil, false, barSub)

	ContextMenu.CreateLuaContextMenuItemWithString(W("クイックバーの位置をロック"), 0, "toggle_bar_lock", nil, ObjectHandleWindow.QuickBarLocked == true)

	ContextMenu.CreateLuaContextMenuItemWithString(L"", 0, "sep2", nil, false)
	local ignCnt = ObjectHandleWindow.GetIgnoredCount()
	ContextMenu.CreateLuaContextMenuItemWithString(W(string.format("一時除外リストを全解除 (%d件)", ignCnt)), 0, "clear_ignore", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("開封済み死体のチェック記録をリセット"), 0, "clear_corpses", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("✎ モンスター名 日本語辞書管理..."), 0, "open_mnr", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("表示中の全ハンドルを閉じる"), 0, "close_all", nil, false)

	ContextMenu.ActivateLuaContextMenu(function(code)
		if code == "open_cont_flt" then
			if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleWindow then
				Artemis.ContainerFilter.ToggleWindow()
			end
		elseif code == "open_kw_editor" then
			ObjectHandleWindow.OpenKeywordEditor(ObjectHandleWindow.ActiveKeywordSlot)
		elseif code == "flt_custom1" or code == "flt_custom2" or code == "flt_custom3" then
			local sIdx = tonumber(string.sub(code, 11)) or 1
			if ObjectHandleWindow.HasKeywordInSlot(sIdx) then
				ObjectHandleWindow.SetFilterPreset("custom" .. tostring(sIdx))
			else
				ObjectHandleWindow.OpenKeywordEditor(sIdx)
			end
		elseif code == "open_mnr" then
			if Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.OpenWindow then
				Artemis.MonsterNameReplacer.OpenWindow()
			end
		elseif code == "toggle_pin" then
			ObjectHandleWindow.TogglePin()
		elseif code == "toggle_cascade" then
			ObjectHandleWindow.SetCascadeEnabled(not ObjectHandleWindow.CascadeEnabled)
		elseif code == "toggle_rclick_ignore" then
			ObjectHandleWindow.SetRightClickIgnore(not ObjectHandleWindow.RightClickIgnore)
		elseif code == "flt_all" then
			ObjectHandleWindow.SetFilterPreset("all")
		elseif code == "flt_corpse" then
			ObjectHandleWindow.SetFilterPreset("corpse")
		elseif code == "flt_cont" then
			ObjectHandleWindow.SetFilterPreset("containers")
		elseif type(code) == "string" and string.find(code, "^scale_") then
			ObjectHandleWindow.SetScalePct(tonumber(string.sub(code, 7)) or 85)
		elseif type(code) == "string" and string.find(code, "^maxh_") then
			ObjectHandleWindow.SetMaxHandles(tonumber(string.sub(code, 6)) or 64)
		elseif code == "flt_mobile" then
			ObjectHandleWindow.SetFilterPreset("mobile")
		elseif code == "flt_items" then
			ObjectHandleWindow.SetFilterPreset("items")
		elseif code == "flt_npc" then
			ObjectHandleWindow.SetFilterPreset("npc")
		elseif code == "empty_hide" then
			ObjectHandleWindow.SetEmptyContainerMode("hide")
		elseif code == "empty_dim" then
			ObjectHandleWindow.SetEmptyContainerMode("dim")
		elseif code == "empty_normal" then
			ObjectHandleWindow.SetEmptyContainerMode("normal")
		elseif code == "corpse_check" then
			ObjectHandleWindow.SetCorpseOpenedMode("check")
		elseif code == "corpse_hide" then
			ObjectHandleWindow.SetCorpseOpenedMode("hide")
		elseif code == "corpse_normal" then
			ObjectHandleWindow.SetCorpseOpenedMode("normal")
		elseif code == "alpha_30" then
			ObjectHandleWindow.SetBgAlphaPct(30)
		elseif code == "alpha_50" then
			ObjectHandleWindow.SetBgAlphaPct(50)
		elseif code == "alpha_75" then
			ObjectHandleWindow.SetBgAlphaPct(75)
		elseif code == "alpha_85" then
			ObjectHandleWindow.SetBgAlphaPct(85)
		elseif code == "alpha_95" then
			ObjectHandleWindow.SetBgAlphaPct(95)
		elseif code == "bar_auto" then
			ObjectHandleWindow.SetQuickBarMode("auto")
		elseif code == "bar_always" then
			ObjectHandleWindow.SetQuickBarMode("always")
		elseif code == "bar_off" then
			ObjectHandleWindow.SetQuickBarMode("off")
		elseif code == "toggle_bar_lock" then
			ObjectHandleWindow.SetQuickBarLocked(not ObjectHandleWindow.QuickBarLocked)
		elseif code == "clear_ignore" then
			ObjectHandleWindow.ClearIgnoredObjects(true)
		elseif code == "clear_corpses" then
			ObjectHandleWindow.ClearOpenedCorpses()
		elseif code == "close_all" then
			ObjectHandleWindow.Pinned = false
			ObjectHandleWindow.ForceCloseAllHandles()
		end
	end)
end

-- QuickBar & field plates stay theme-immune; Keyword Editor Popup follows all 7 UI themes
function ObjectHandleWindow.ApplyTheme()
	if DoesWindowNameExist(ObjectHandleWindow.QuickBarName) then
		ObjectHandleWindow.RefreshQuickBar()
	end
	if DoesWindowNameExist(ObjectHandleWindow.KeywordEditorName) then
		ObjectHandleWindow.RefreshKeywordEditorUI()
	end
end

function ObjectHandleWindow.RefreshLanguageUI()
	if DoesWindowNameExist(ObjectHandleWindow.QuickBarName) then
		ObjectHandleWindow.RefreshQuickBar()
	end
	if DoesWindowNameExist(ObjectHandleWindow.KeywordEditorName) then
		ObjectHandleWindow.RefreshKeywordEditorUI()
	end
end

----------------------------------------------------------------
-- 7. Initialization & Handle Lifecycle
----------------------------------------------------------------
function ObjectHandleWindow.Initialize()
	ObjectHandleWindow.LoadSavedPreferences()
	EnsureStaticWStrings()
	EnsurePoolWarm()

	if not ObjectHandleWindow.EventsRegistered then
		WindowRegisterEventHandler("Root", SystemData.Events.CREATE_OBJECT_HANDLES, "ObjectHandleWindow.CreateObjectHandles")
		WindowRegisterEventHandler("Root", SystemData.Events.DESTROY_OBJECT_HANDLES, "ObjectHandleWindow.DestroyObjectHandles")
		ObjectHandleWindow.EventsRegistered = true
	end

	-- Upgrade legacy Actions.* hooks so Hotbar/Macro actions use v2 features seamlessly
	if Actions then
		Actions.ObjectHandleContextMenu = ObjectHandleWindow.OpenQuickContextMenu
		Actions.ToggleObjectHandlePin   = ObjectHandleWindow.TogglePin
		Actions.CycleObjectHandleFilter = ObjectHandleWindow.CycleFilterPreset
		local origClearIgnore = Actions.ClearIgnoreList
		Actions.ClearIgnoreList = function()
			ObjectHandleWindow.ClearIgnoredObjects(true)
			if origClearIgnore then
				pcall(origClearIgnore)
			end
		end
	end

	if ObjectHandleWindow.QuickBarMode == "always" then
		ObjectHandleWindow.EnsureQuickBarCreated()
		ObjectHandleWindow.UpdateQuickBarVisibility()
	end
end

function ObjectHandleWindow.retrieveObjectsData(objectsData)
	if not objectsData or not WindowData or not WindowData.ObjectHandle then
		return false
	end
	objectsData.Names     = WindowData.ObjectHandle.Names
	objectsData.ObjectId  = WindowData.ObjectHandle.ObjectId
	objectsData.XPos      = WindowData.ObjectHandle.XPos
	objectsData.YPos      = WindowData.ObjectHandle.YPos
	objectsData.IsMobile  = WindowData.ObjectHandle.IsMobile
	objectsData.Notoriety = WindowData.ObjectHandle.Notoriety
	return (objectsData.ObjectId ~= nil)
end

local function SaveSnapshot(objectsData)
	if type(objectsData) ~= "table" or type(objectsData.ObjectId) ~= "table" then
		return
	end
	local n = #objectsData.ObjectId
	if n <= 0 then return end
	local snap = ObjectHandleWindow.LastSnapshot
	if not snap then
		snap = { ObjectId = {}, Names = {}, XPos = {}, YPos = {}, IsMobile = {}, Notoriety = {}, count = 0 }
		ObjectHandleWindow.LastSnapshot = snap
	end
	for i = 1, n do
		snap.ObjectId[i]  = objectsData.ObjectId[i]
		snap.Names[i]     = objectsData.Names and objectsData.Names[i]
		snap.XPos[i]      = objectsData.XPos and objectsData.XPos[i]
		snap.YPos[i]      = objectsData.YPos and objectsData.YPos[i]
		snap.IsMobile[i]  = objectsData.IsMobile and objectsData.IsMobile[i]
		snap.Notoriety[i] = objectsData.Notoriety and objectsData.Notoriety[i]
	end
	for i = n + 1, snap.count do
		snap.ObjectId[i]  = nil
		snap.Names[i]     = nil
		snap.XPos[i]      = nil
		snap.YPos[i]      = nil
		snap.IsMobile[i]  = nil
		snap.Notoriety[i] = nil
	end
	snap.count = n
end

local function MatchesTextFilter(nameW, fltTokens, objectId, isCorpse)
	if not fltTokens then
		return true
	end
	if not nameW or nameW == L"" then
		return false
	end
	local lowerName = wstring.lower(nameW)
	for i = 1, #fltTokens do
		if wstring.find(lowerName, fltTokens[i], 1, true) then
			return true
		end
	end
	if Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.ResolveForFilter then
		local jaW = Artemis.MonsterNameReplacer.ResolveForFilter(nameW, objectId, isCorpse)
		if jaW and jaW ~= L"" then
			local lowerJa = wstring.lower(jaW)
			for i = 1, #fltTokens do
				if wstring.find(lowerJa, fltTokens[i], 1, true) then
					return true
				end
			end
		end
	end
	return false
end
ObjectHandleWindow.MatchesTextFilter = MatchesTextFilter

local function BuildTextFilterTokens()
	local flt = ObjectHandleWindow.CurrentFilter
	if not flt or flt == "" or flt == L"" then
		return nil
	end
	local fltW = W(flt)
	local tokens = {}
	for token in wstring.gmatch(fltW, L"[^|]+") do
		tokens[#tokens + 1] = wstring.lower(token)
	end
	return (#tokens > 0) and tokens or nil
end

local function SafeUnregisterObjectInfo(objectId)
	if not WindowData or not WindowData.ObjectInfo then return end
	if not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(objectId) then
		UnregisterWindowData(WindowData.ObjectInfo.Type, objectId)
	end
end

local function SpawnSingleHandle(objectId, nameW, isMob, notoRaw, tableIdx, isCorpse, isLost, initX, initY, initOffY, contKind, contItemCount, contLocked)
	local slot = AcquireSlot()
	if not slot then
		return nil
	end

	local winName    = slot.winName
	local anchorName = slot.anchorName
	local isOpened   = isCorpse and IsCorpseAlreadyOpened(objectId) or false

	local cleanNameW = nameW or L""
	if Artemis and Artemis.RepairUtf8MojibakeW then
		cleanNameW = Artemis.RepairUtf8MojibakeW(cleanNameW)
	end

	slot.objectId       = objectId
	slot.isMobile       = (isMob == true)
	slot.isCorpse       = (isCorpse == true)
	slot.isOpenedCorpse = isOpened
	slot.isLost         = (isLost == true)
	slot.contKind       = contKind
	slot.contItemCount  = contItemCount
	slot.contLocked     = (contLocked == true)
	slot.notoIdx        = (tonumber(notoRaw) or 0) + 1
	slot.rawNameW       = cleanNameW
	slot.initX          = tonumber(initX) or 0
	slot.initY          = tonumber(initY) or 0

	ObjectHandleWindow.HandleMeta[objectId]          = slot
	ObjectHandleWindow.hasWindow[objectId]           = true
	ObjectHandleWindow.ReverseObjectLookUp[objectId] = tableIdx or 1
	ObjectHandleWindow.ActiveCount                   = ObjectHandleWindow.ActiveCount + 1
	ObjectHandleWindow.ActiveSlots[ObjectHandleWindow.ActiveCount] = slot
	if slot.isMobile and Artemis and Artemis.DataStore and Artemis.DataStore.RecordMobileMeta then
		Artemis.DataStore.RecordMobileMeta(objectId, cleanNameW, notoRaw)
	end

	WindowSetId(winName, objectId)
	AttachWindowToWorldObject(objectId, anchorName)
	ApplySlotAnchorOffset(slot, 0, initOffY or 0, true)
	WindowSetShowing(anchorName, true)
	WindowSetShowing(winName, true)

	UpdateSlotTextAndWidth(slot)
	ApplyHandleStyle(slot, false, false)
	return slot
end

local function PopulateHandlesFromData(objectsData, queueScavenger)
	if type(objectsData) ~= "table" or type(objectsData.ObjectId) ~= "table" or type(objectsData.Names) ~= "table" then
		return
	end

	EnsureStaticWStrings()

	local fltEnum          = SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter
	local activeFilter     = SystemData and SystemData.Settings and SystemData.Settings.GameOptions and SystemData.Settings.GameOptions.objectHandleFilter
	local isCorpseOnly     = fltEnum and activeFilter == fltEnum.eCorpseFilter
	local isMobileOnly     = fltEnum and (activeFilter == fltEnum.eMobileFilter or activeFilter == fltEnum.eNPCFilter or activeFilter == fltEnum.eNPCVendorFilter)
	local isItemsOnly      = ObjectHandleWindow.ItemsOnly or (fltEnum and activeFilter == fltEnum.eItemsOnlyFilter)
	local isLostItemsOnly  = ObjectHandleWindow.LostItemsOnly or (fltEnum and activeFilter == fltEnum.eLostItemsOnlyFilter)
	local isContainersOnly = (ObjectHandleWindow.ContainersOnly == true)
	local isKeywordOnly    = (ObjectHandleWindow.KeywordFilterOnly == true)
	local activeKwSlot     = ObjectHandleWindow.ActiveKeywordSlot or 1
	local emptyMode        = ObjectHandleWindow.EmptyContainerMode or "hide"
	local playerId         = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	local fltTokens        = BuildTextFilterTokens()
	local lostTidLower     = isLostItemsOnly and GetStringFromTid and wstring.lower(GetStringFromTid(1151520) or L"") or nil
	local hideOpened       = (ObjectHandleWindow.CorpseOpenedMode == "hide")

	local totalCount = #objectsData.ObjectId
	local validCount = 0
	local scavengeIds = (queueScavenger and Artemis and Artemis.Agents and Artemis.Agents.IsScavengerEnabled and Artemis.Agents.IsScavengerEnabled()) and {} or nil

	for i = 1, totalCount do
		local objectId = objectsData.ObjectId[i]
		local nameW    = objectsData.Names[i]
		local isMob    = (objectsData.IsMobile and objectsData.IsMobile[i]) == true

		-- BUG-300: Record all ground non-mobile objects regardless of active ObjectHandle filter
		if objectId and objectId ~= 0 and (not isMob) and objectId ~= playerId and nameW ~= TREASURE_SAND_W then
			if (not DoesPlayerHaveItem) or (not DoesPlayerHaveItem(objectId)) then
				ObjectHandleWindow.RecordGroundObject(objectId, nameW)
			end
		end

		if objectId and objectId ~= 0 and not ObjectHandleWindow.hasWindow[objectId] then
			if scavengeIds and not isMob then
				scavengeIds[#scavengeIds + 1] = objectId
			end

			local skip = false
			if nameW == TREASURE_SAND_W then
				-- [BUG-050] Notify TreasureHuntNavi when Treasure Sand spawns on the ground
				if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnNearbyTreasureObjectObserved then
					pcall(Artemis.TreasureHuntNavi.OnNearbyTreasureObjectObserved, objectId, "treasure_sand", nameW, nil)
				end
				skip = true
			elseif objectId == playerId or not nameW or nameW == L"" then
				skip = true
			elseif IsValidObject and not IsValidObject(objectId) then
				skip = true
			elseif not isMob and DoesPlayerHaveItem and DoesPlayerHaveItem(objectId) then
				skip = true
			elseif IsObjectIgnored(objectId) then
				skip = true
			elseif fltTokens and not MatchesTextFilter(nameW, fltTokens, objectId, not isMob and IsCorpseObject(objectId, nameW)) then
				skip = true
			elseif isKeywordOnly and not ObjectHandleWindow.MatchesKeywordSlot(nameW, activeKwSlot, objectId, not isMob and IsCorpseObject(objectId, nameW)) then
				skip = true
			end

			local isCorpse   = false
			local isLost     = false
			local contKind   = nil
			local contCnt    = nil
			local contLocked = false
			local oplReady   = false

			if not skip then
				if isMobileOnly and not isMob then
					skip = true
				elseif isContainersOnly and isMob then
					skip = true
				elseif not isMob then
					-- Classify special chests (Treasure / DH Hidden / Dragon's Nest Creature Bones) BEFORE IsCorpseObject
					contKind = ClassifyWorldContainer(objectId, nameW)
					if contKind == "special_chest" then
						-- [BUG-050] Notify TreasureHuntNavi when a nearby treasure chest / dragon nest appears
						if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnNearbyTreasureObjectObserved then
							pcall(Artemis.TreasureHuntNavi.OnNearbyTreasureObjectObserved, objectId, "object_handle_chest", nameW, nil)
						end
					else
						isCorpse = IsCorpseObject(objectId, nameW)
						if isCorpse then
							contKind = nil
						end
					end

					if isContainersOnly and contKind ~= "special_chest" and contKind ~= "world_container" then
						skip = true
					elseif isCorpseOnly and not isCorpse then
						skip = true
					elseif isItemsOnly and isCorpse then
						skip = true
					elseif isCorpse and hideOpened and IsCorpseAlreadyOpened(objectId) then
						skip = true
					end

					if not skip and (contKind == "world_container" or contKind == "special_chest") then
						contCnt, contLocked, oplReady = InspectGroundContainerOPL(objectId, true)
						if contKind == "world_container" then
							if oplReady and contCnt == 0 and not contLocked and emptyMode == "hide" then
								skip = true
							end
						elseif contKind == "special_chest" then
							local openedVal = ObjectHandleWindow.OpenedContainers[objectId]
							local wasOpened = (openedVal == true) or (type(openedVal) == "number" and openedVal > NowSec())
							if wasOpened and hideOpened then
								skip = true
							elseif wasOpened and oplReady and contCnt == 0 and not contLocked and emptyMode == "hide" then
								skip = true
							end
						end
					end
				elseif isCorpseOnly or isItemsOnly or isLostItemsOnly or isContainersOnly then
					skip = true
				end
			end

			if not skip and isLostItemsOnly then
				isLost = CheckLostItem(objectId, lostTidLower)
				if not isLost then
					skip = true
				end
			end

			if not skip then
				validCount = validCount + 1
				scratchCandIdx[validCount]      = i
				scratchCandCorpse[validCount]   = isCorpse
				scratchCandLost[validCount]     = isLost
				scratchCandContKind[validCount] = contKind
				scratchCandContCnt[validCount]  = contCnt
				scratchCandContLock[validCount] = contLocked

				local dist = (GetDistanceFromPlayer and tonumber(GetDistanceFromPlayer(objectId))) or 12
				if dist < 0 then dist = 24 end
				local prio = 1400
				if contKind == "special_chest" then
					prio = ObjectHandleWindow.OpenedContainers[objectId] and 950 or 3250
				elseif isCorpse then
					prio = IsCorpseAlreadyOpened(objectId) and 900 or 3000
				elseif contKind == "world_container" then
					if contLocked or (contCnt and contCnt >= 1) then
						prio = 2750
					elseif contCnt == 0 then
						prio = 550
					else
						prio = 1650
					end
				elseif isLost then
					prio = 2500
				elseif isMob then
					prio = 2000
				end
				scratchCandScore[validCount] = prio - (dist * 25)
			else
				SafeUnregisterPendingOpl(objectId)
				SafeUnregisterObjectInfo(objectId)
			end
		end
	end

	-- Cap simultaneous active handles to MaxHandles, prioritizing closest & unopened corpses/chests
	local maxAllowed = math.max(0, (ObjectHandleWindow.MaxHandles or 64) - ObjectHandleWindow.ActiveCount)
	local spawnCount = math.min(validCount, maxAllowed)

	for k = 1, validCount do
		scratchOrder[k] = k
	end
	for k = validCount + 1, #scratchOrder do
		scratchOrder[k] = nil
	end
	if validCount > spawnCount and spawnCount > 0 then
		table.sort(scratchOrder, function(a, b)
			return scratchCandScore[a] > scratchCandScore[b]
		end)
	end

	-- Phase A: Immediate Frame-0 Cell Bucketing (BUG-150: symmetric ±2 rows max, no upward jump)
	for k, _ in pairs(scratchCellCounts) do
		scratchCellCounts[k] = nil
	end
	local rootScale = GetRootScale()
	local ohScale   = math.max(0.5, tonumber(ObjectHandleWindow.ObjectHandleScale) or 0.85)
	local stepInit  = math.max(12, math.floor((ObjectHandleWindow.PLATE_H * (ohScale / rootScale)) + 2 + 0.5))

	for k = 1, spawnCount do
		local cPos     = scratchOrder[k]
		local i        = scratchCandIdx[cPos]
		local objectId = objectsData.ObjectId[i]
		local nameW    = objectsData.Names[i]
		local isMob    = (objectsData.IsMobile and objectsData.IsMobile[i]) == true
		local notoRaw  = (objectsData.Notoriety and objectsData.Notoriety[i]) or 0
		local rx       = (objectsData.XPos and tonumber(objectsData.XPos[i])) or 0
		local ry       = (objectsData.YPos and tonumber(objectsData.YPos[i])) or 0
		local uiX      = (rx ~= 0) and (rx / rootScale) or 0
		local uiY      = (ry ~= 0) and (ry / rootScale) or 0

		local initOffY = 0
		if ObjectHandleWindow.CascadeEnabled and (rx ~= 0 or ry ~= 0) then
			local cellKey = math.floor(uiX / 76) * 10000 + math.floor(uiY / 22)
			local stk     = scratchCellCounts[cellKey] or 0
			scratchCellCounts[cellKey] = stk + 1
			if stk > 0 then
				initOffY = PHASE_A_OFF_Y[(stk % 5) + 1] * stepInit
			end
		end

		SpawnSingleHandle(
			objectId, nameW, isMob, notoRaw, i,
			scratchCandCorpse[cPos], scratchCandLost[cPos],
			uiX, uiY, initOffY,
			scratchCandContKind[cPos], scratchCandContCnt[cPos], scratchCandContLock[cPos]
		)
	end

	for k = spawnCount + 1, validCount do
		local i = scratchCandIdx[scratchOrder[k]]
		if objectsData.ObjectId[i] then
			SafeUnregisterPendingOpl(objectsData.ObjectId[i])
			SafeUnregisterObjectInfo(objectsData.ObjectId[i])
		end
	end

	-- Schedule Phase B exact screen-space AABB de-overlap 1 tick later once C++ updates anchor positions
	if ObjectHandleWindow.ActiveCount > 1 and ObjectHandleWindow.CascadeEnabled then
		ObjectHandleWindow.CascadePending    = true
		ObjectHandleWindow.CascadeDelayTimer = 0.03
	end

	-- Defer Scavenger ground check by 0.05s so handle creation frame stays ultra-fast
	if scavengeIds and #scavengeIds > 0 then
		ObjectHandleWindow.PendingScavengeIds = scavengeIds
		ObjectHandleWindow.ScavengeDelayTimer = 0.05
	end
end

function ObjectHandleWindow.CreateObjectHandles()
	ObjectHandleWindow.EngineHeld = true
	ObjectHandleWindow.Active     = true

	local objectsData = ObjectHandleWindow.ObjectsData
	if type(objectsData) ~= "table" then
		objectsData = {}
		ObjectHandleWindow.ObjectsData = objectsData
	end
	if not ObjectHandleWindow.retrieveObjectsData(objectsData) then
		ObjectHandleWindow.UpdateQuickBarVisibility()
		return
	end

	-- BUG-301: Notify FieldEffectManager BEFORE handle filters so DH chest spotlights work under any filter
	if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OnDetectHiddenObjectsObserved then
		pcall(Artemis.FieldEffect.OnDetectHiddenObjectsObserved, objectsData)
	end

	SaveSnapshot(objectsData)
	PopulateHandlesFromData(objectsData, true)
	ObjectHandleWindow.UpdateQuickBarVisibility()
end

function ObjectHandleWindow.RebuildFromLastSnapshot()
	local snap = ObjectHandleWindow.LastSnapshot
	if not snap or (snap.count or 0) <= 0 then
		return
	end
	local keepPin  = ObjectHandleWindow.Pinned
	local keepHeld = ObjectHandleWindow.EngineHeld
	ObjectHandleWindow.ForceCloseAllHandles(true)
	ObjectHandleWindow.Pinned     = keepPin
	ObjectHandleWindow.EngineHeld = keepHeld
	ObjectHandleWindow.Active     = true
	PopulateHandlesFromData(snap, false)
	ObjectHandleWindow.UpdateQuickBarVisibility()
end

function ObjectHandleWindow.CreateSingle(objectId, name, noto, isMobile)
	if not objectId or ObjectHandleWindow.hasWindow[objectId] then
		return
	end
	local filterEnum   = SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter
	local activeFilter = SystemData and SystemData.Settings and SystemData.Settings.GameOptions and SystemData.Settings.GameOptions.objectHandleFilter
	if (ObjectHandleWindow.ItemsOnly or (filterEnum and activeFilter == filterEnum.eItemsOnlyFilter)) and isMobile then
		return
	end
	if ObjectHandleWindow.ContainersOnly and isMobile then
		return
	end
	local nameW      = W(name or "")
	local isMob      = (isMobile == true)
	local contKind   = (not isMob) and ClassifyWorldContainer(objectId, nameW) or nil
	local isCorpse   = (not isMob and contKind ~= "special_chest") and IsCorpseObject(objectId, nameW) or false
	if isCorpse then contKind = nil end

	if ObjectHandleWindow.KeywordFilterOnly
		and not ObjectHandleWindow.MatchesKeywordSlot(nameW, ObjectHandleWindow.ActiveKeywordSlot, objectId, isCorpse) then
		return
	end
	if ObjectHandleWindow.ContainersOnly and contKind ~= "special_chest" and contKind ~= "world_container" then
		return
	end
	if isCorpse and ObjectHandleWindow.CorpseOpenedMode == "hide" and IsCorpseAlreadyOpened(objectId) then
		return
	end

	local contCnt, contLocked, oplReady = nil, false, false
	if contKind == "world_container" or contKind == "special_chest" then
		contCnt, contLocked, oplReady = InspectGroundContainerOPL(objectId, true)
		if contKind == "world_container" and oplReady and contCnt == 0 and not contLocked and ObjectHandleWindow.EmptyContainerMode == "hide" then
			return
		end
	end

	ObjectHandleWindow.Active = true
	SpawnSingleHandle(objectId, nameW, isMob, noto or 0, 1, isCorpse, false, 0, 0, 0, contKind, contCnt, contLocked)
	if ObjectHandleWindow.ActiveCount > 1 and ObjectHandleWindow.CascadeEnabled then
		ObjectHandleWindow.CascadePending    = true
		ObjectHandleWindow.CascadeDelayTimer = 0.03
	end
	ObjectHandleWindow.UpdateQuickBarVisibility()
end

local function ReleaseSlotAtIndex(activeIdx)
	local slot = ObjectHandleWindow.ActiveSlots[activeIdx]
	if not slot then return end

	local objectId   = slot.objectId
	local winName    = slot.winName
	local anchorName = slot.anchorName

	if DoesWindowNameExist(anchorName) then
		pcall(DetachWindowFromWorldObject, objectId, anchorName)
		WindowSetShowing(anchorName, false)
	end
	if DoesWindowNameExist(winName) then
		WindowSetShowing(winName, false)
		WindowSetId(winName, 0)
	end

	SafeUnregisterPendingOpl(objectId)
	SafeUnregisterObjectInfo(objectId)

	ObjectHandleWindow.HandleMeta[objectId]          = nil
	ObjectHandleWindow.hasWindow[objectId]           = nil
	ObjectHandleWindow.ReverseObjectLookUp[objectId] = nil

	local lastIdx = ObjectHandleWindow.ActiveCount
	if activeIdx ~= lastIdx then
		ObjectHandleWindow.ActiveSlots[activeIdx] = ObjectHandleWindow.ActiveSlots[lastIdx]
	end
	ObjectHandleWindow.ActiveSlots[lastIdx] = nil
	ObjectHandleWindow.ActiveCount = lastIdx - 1

	slot.objectId      = 0
	slot.contKind      = nil
	slot.contItemCount = nil
	slot.contLocked    = false
	ObjectHandleWindow.FreeSlots[#ObjectHandleWindow.FreeSlots + 1] = slot.slotIdx

	if ObjectHandleWindow.mouseOverId == objectId then
		ObjectHandleWindow.mouseOverId = 0
		if ItemProperties and ItemProperties.ClearMouseOverItem then
			ItemProperties.ClearMouseOverItem()
		end
	end
end

function ObjectHandle.DestroyObjectWindow(objectId)
	if not objectId or not ObjectHandleWindow.hasWindow[objectId] then
		return
	end

	local slot = ObjectHandleWindow.HandleMeta[objectId]
	if slot then
		for i = 1, ObjectHandleWindow.ActiveCount do
			if ObjectHandleWindow.ActiveSlots[i] == slot then
				ReleaseSlotAtIndex(i)
				return
			end
		end
	end

	-- Fallback safety if external caller created a legacy window name
	local legacyWin = "ObjectHandleWindow" .. tostring(objectId)
	if DoesWindowNameExist(legacyWin) then
		pcall(DetachWindowFromWorldObject, objectId, legacyWin)
		DestroyWindow(legacyWin)
	end
	SafeUnregisterPendingOpl(objectId)
	ObjectHandleWindow.HandleMeta[objectId]          = nil
	ObjectHandleWindow.hasWindow[objectId]           = nil
	ObjectHandleWindow.ReverseObjectLookUp[objectId] = nil
end

function ObjectHandleWindow.ForceCloseAllHandles(keepQuickBarState)
	ObjectHandleWindow.Active         = false
	ObjectHandleWindow.CascadePending = false
	ClearAllPendingContainerOpl()

	for i = ObjectHandleWindow.ActiveCount, 1, -1 do
		ReleaseSlotAtIndex(i)
	end

	if ObjectHandleWindow.mouseOverId ~= 0 then
		ObjectHandleWindow.mouseOverId = 0
		if ItemProperties and ItemProperties.ClearMouseOverItem then
			ItemProperties.ClearMouseOverItem()
		end
	end
	if not keepQuickBarState then
		ObjectHandleWindow.UpdateQuickBarVisibility()
	end
end

function ObjectHandleWindow.DestroyObjectHandles()
	ObjectHandleWindow.EngineHeld = false

	-- When Pin Mode is active, releasing Ctrl+Shift keeps all handles alive on screen!
	if ObjectHandleWindow.Pinned and ObjectHandleWindow.ActiveCount > 0 then
		ObjectHandleWindow.Active = true
		ObjectHandleWindow.UpdateQuickBarVisibility()
		return
	end

	ObjectHandleWindow.ForceCloseAllHandles(false)
	if WindowData and WindowData.ObjectHandle then
		WindowData.ObjectHandle.ObjectId = {}
	end
end

----------------------------------------------------------------
-- 8. Mouse Interaction Handlers
----------------------------------------------------------------
local function ResolveEventObjectId()
	local active = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if active and DoesWindowNameExist(active) then
		local id = WindowGetId(active)
		if id and id ~= 0 then return id, active end
		local parent = WindowGetParent(active)
		if parent and DoesWindowNameExist(parent) then
			local pid = WindowGetId(parent)
			if pid and pid ~= 0 then return pid, parent end
		end
	end
	if WindowUtils and WindowUtils.GetActiveDialog then
		local dlg = WindowUtils.GetActiveDialog()
		if dlg and DoesWindowNameExist(dlg) then
			local did = WindowGetId(dlg)
			if did and did ~= 0 then return did, dlg end
		end
	end
	return nil, nil
end

function ObjectHandleWindow.OnItemClicked()
	local objectId = ResolveEventObjectId()
	if not objectId or objectId == 0 then return end

	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		HandleSingleLeftClkTarget(objectId)
		return
	end

	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE then
		local slot  = ObjectHandleWindow.HandleMeta[objectId]
		local isMob = (slot and slot.isMobile) or (IsMobile and IsMobile(objectId) == true)
		if not isMob then
			DragSlotSetObjectMouseClickData(objectId, SystemData.DragSource.SOURCETYPE_OBJECT)
		elseif HealthBarManager and HealthBarManager.OnBeginDragHealthBar then
			HealthBarManager.OnBeginDragHealthBar(objectId)
		end
	end
end

function ObjectHandleWindow.OnLButtonUp(flags)
	local objectId = ResolveEventObjectId()
	if not objectId or objectId == 0 then return end

	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		DragSlotDropObjectToObject(objectId)
		return
	end

	HandleSingleLeftClkTarget(objectId)

	-- Fixed Bug: Do NOT spam RequestContextMenu on plain combat left-clicks!
	-- Shift + Left-Click (or Shift + Right-Click) opens NPC/Mobile context menu cleanly.
	local slot  = ObjectHandleWindow.HandleMeta[objectId]
	local isMob = (slot and slot.isMobile) or (IsMobile and IsMobile(objectId) == true)
	if isMob and flags == (SystemData.ButtonFlags and SystemData.ButtonFlags.SHIFT) then
		if TargetWindow then TargetWindow.Context = nil end
		RequestContextMenu(objectId)
	end
end

function ObjectHandleWindow.OnDblClick()
	local objectId = ResolveEventObjectId()
	if not objectId or objectId == 0 then return end

	if IsBanker and IsBanker(objectId) and ContextMenu and ContextMenu.RequestContextAction then
		ContextMenu.RequestContextAction(objectId, ContextMenu.DefaultValues.OpenBankbox)
	elseif IsOldQuestGiver and IsOldQuestGiver(objectId) and ContextMenu and ContextMenu.RequestContextAction then
		ContextMenu.RequestContextAction(objectId, ContextMenu.DefaultValues.NPCTalk)
	else
		UserActionUseItem(objectId, false)
	end

	if ContainerWindow then
		ContainerWindow.OpenedCorpse = objectId
	end
end

function ObjectHandleWindow.OnRButtonUp(flags)
	local objectId = ResolveEventObjectId()
	if not objectId or objectId == 0 then return end

	local slot  = ObjectHandleWindow.HandleMeta[objectId]
	local isMob = (slot and slot.isMobile) or (IsMobile and IsMobile(objectId) == true)
	local bf    = SystemData and SystemData.ButtonFlags

	if bf and flags == bf.SHIFT and isMob then
		if TargetWindow then TargetWindow.Context = nil end
		RequestContextMenu(objectId)
		return
	elseif bf and flags == bf.SHIFT and slot and slot.isCorpse then
		if Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.OpenRegisterDialogForObject then
			Artemis.MonsterNameReplacer.OpenRegisterDialogForObject(objectId, slot.rawNameW)
			return
		end
	end

	if ObjectHandleWindow.RightClickIgnore or (bf and flags == bf.ALT) then
		ObjectHandleWindow.AddIgnoredObject(objectId)
	end

	ObjectHandle.DestroyObjectWindow(objectId)
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	if ObjectHandleWindow.ActiveCount > 1 and ObjectHandleWindow.CascadeEnabled then
		ObjectHandleWindow.ResolveCascadeOffsets(true)
	end
end

function ObjectHandleWindow.OnClickClose()
	ObjectHandleWindow.OnRButtonUp(0)
end

function ObjectHandleWindow.OnRClick()
	local objectId = ResolveEventObjectId()
	if not objectId or objectId == 0 then return end
	local slot  = ObjectHandleWindow.HandleMeta[objectId]
	local isMob = (slot and slot.isMobile) or (IsMobile and IsMobile(objectId) == true)
	if isMob and (not SystemData.DragItem or SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE) and not ObjectHandleWindow.Buy then
		if TargetWindow then TargetWindow.Context = nil end
		RequestContextMenu(objectId)
	end
end

function ObjectHandleWindow.OnMouseOver()
	local objectId, parentWin = ResolveEventObjectId()
	if not objectId or objectId == 0 then return end

	local prevId = ObjectHandleWindow.mouseOverId
	if prevId ~= 0 and prevId ~= objectId and ObjectHandleWindow.HandleMeta[prevId] then
		ApplyHandleStyle(ObjectHandleWindow.HandleMeta[prevId], false, false)
	end

	ObjectHandleWindow.mouseOverId = objectId
	local slot = ObjectHandleWindow.HandleMeta[objectId]
	if slot then
		ApplyHandleStyle(slot, true, false)
	end

	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = parentWin or "ObjectHandleWindow",
			itemId     = objectId,
			itemType   = WindowData.ItemProperties.TYPE_ITEM,
		})
	end
end

function ObjectHandleWindow.OnMouseOverEnd()
	local prevId = ObjectHandleWindow.mouseOverId
	ObjectHandleWindow.mouseOverId = 0
	if prevId ~= 0 and ObjectHandleWindow.HandleMeta[prevId] then
		ApplyHandleStyle(ObjectHandleWindow.HandleMeta[prevId], false, false)
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
end

----------------------------------------------------------------
-- 9. Central Active-Only Maintenance (0.00ms/frame when Idle!)
----------------------------------------------------------------
function ObjectHandleWindow.UpdateActive(timePassed)
	local dt = tonumber(timePassed) or 0

	if ObjectHandleWindow.ForceIgnore then
		ObjectHandleWindow.AddIgnoredObject(ObjectHandleWindow.ForceIgnore)
		ObjectHandle.DestroyObjectWindow(ObjectHandleWindow.ForceIgnore)
		ObjectHandleWindow.ForceIgnore = nil
	end

	-- Deferred Scavenger execution (decoupled from CreateObjectHandles frame)
	if ObjectHandleWindow.PendingScavengeIds then
		ObjectHandleWindow.ScavengeDelayTimer = (ObjectHandleWindow.ScavengeDelayTimer or 0) - dt
		if ObjectHandleWindow.ScavengeDelayTimer <= 0 then
			local ids = ObjectHandleWindow.PendingScavengeIds
			ObjectHandleWindow.PendingScavengeIds = nil
			if Artemis and Artemis.Agents and Artemis.Agents.TryScavengeCandidateList then
				pcall(Artemis.Agents.TryScavengeCandidateList, ids, false)
			end
		end
	end

	-- BUG-566: Live keyword count update only while editor popup is open (0.00ms when closed)
	if ObjectHandleWindow.KeywordEditorOpen then
		local kwWin = ObjectHandleWindow.KeywordEditorName
		if not DoesWindowNameExist(kwWin) or not WindowGetShowing(kwWin) then
			ObjectHandleWindow.KeywordEditorOpen = false
		else
			ObjectHandleWindow.KeywordEditorPollTimer = (ObjectHandleWindow.KeywordEditorPollTimer or 0) + dt
			if ObjectHandleWindow.KeywordEditorPollTimer >= 0.12 then
				ObjectHandleWindow.KeywordEditorPollTimer = 0
				if DoesWindowNameExist(kwWin .. "KwEditInput") and TextEditBoxGetText then
					local curRaw = S(TextEditBoxGetText(kwWin .. "KwEditInput"))
					if curRaw ~= ObjectHandleWindow.KeywordEditorLastRaw then
						ObjectHandleWindow.KeywordEditorLastRaw = curRaw
						ObjectHandleWindow.UpdateKeywordEditorLiveCount(curRaw)
					end
				end
			end
		end
	end

	if not ObjectHandleWindow.Active then
		return
	end

	-- Fast async OPL completion check (0.05s) for ground containers (hides confirmed 0 Items boxes immediately)
	if (ObjectHandleWindow.PendingOplCount or 0) > 0 then
		ObjectHandleWindow.PendingOplTimer = (ObjectHandleWindow.PendingOplTimer or 0) + dt
		if ObjectHandleWindow.PendingOplTimer >= 0.05 then
			ObjectHandleWindow.PendingOplTimer = 0
			local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			local changedAny = false
			local expiredIds = nil
			for oid, expAt in pairs(ObjectHandleWindow.PendingContainerOpl) do
				local cnt, locked, ready = InspectGroundContainerOPL(oid, false)
				if ready then
					local slot = ObjectHandleWindow.HandleMeta[oid]
					if slot then
						slot.contItemCount = cnt
						slot.contLocked    = (locked == true)
						local shouldHide = false
						if slot.contKind == "world_container" and cnt == 0 and not locked and ObjectHandleWindow.EmptyContainerMode == "hide" then
							shouldHide = true
						elseif slot.contKind == "special_chest" and ObjectHandleWindow.OpenedContainers[oid] and cnt == 0 and not locked and ObjectHandleWindow.EmptyContainerMode == "hide" then
							shouldHide = true
						end
						if shouldHide then
							ObjectHandle.DestroyObjectWindow(oid)
						else
							UpdateSlotTextAndWidth(slot)
							ApplyHandleStyle(slot, ObjectHandleWindow.mouseOverId == oid, true)
						end
						changedAny = true
					end
				elseif now > expAt then
					expiredIds = expiredIds or {}
					expiredIds[#expiredIds + 1] = oid
				end
			end
			if expiredIds then
				for k = 1, #expiredIds do
					SafeUnregisterPendingOpl(expiredIds[k])
				end
			end
			if changedAny and ObjectHandleWindow.ActiveCount > 1 and ObjectHandleWindow.CascadeEnabled then
				ObjectHandleWindow.CascadePending    = true
				ObjectHandleWindow.CascadeDelayTimer = 0.02
			end
		end
	end

	-- Phase B exact screen-space cascade resolution once C++ updates attached anchor positions
	if ObjectHandleWindow.CascadePending then
		ObjectHandleWindow.CascadeDelayTimer = (ObjectHandleWindow.CascadeDelayTimer or 0) - dt
		if ObjectHandleWindow.CascadeDelayTimer <= 0 then
			ObjectHandleWindow.CascadePending = false
			ObjectHandleWindow.ResolveCascadeOffsets(true)
			local s1 = ObjectHandleWindow.ActiveSlots[1]
			if s1 and DoesWindowNameExist(s1.anchorName) and WindowGetScreenPosition then
				local px, py = WindowGetScreenPosition(s1.anchorName)
				ObjectHandleWindow.LastAnchorProbeX = px or -9999
				ObjectHandleWindow.LastAnchorProbeY = py or -9999
			end
		end
	elseif ObjectHandleWindow.CascadeEnabled and ObjectHandleWindow.ActiveCount > 1 then
		ObjectHandleWindow.CascadeTrackTimer = (ObjectHandleWindow.CascadeTrackTimer or 0) + dt
		if ObjectHandleWindow.CascadeTrackTimer >= 0.25 then
			ObjectHandleWindow.CascadeTrackTimer = 0
			local s1 = ObjectHandleWindow.ActiveSlots[1]
			if s1 and DoesWindowNameExist(s1.anchorName) and WindowGetScreenPosition then
				local px, py = WindowGetScreenPosition(s1.anchorName)
				if px and py and (math.abs(px - ObjectHandleWindow.LastAnchorProbeX) > 6 or math.abs(py - ObjectHandleWindow.LastAnchorProbeY) > 6) then
					ObjectHandleWindow.LastAnchorProbeX = px
					ObjectHandleWindow.LastAnchorProbeY = py
					ObjectHandleWindow.ResolveCascadeOffsets(true)
				end
			end
		end
	end

	ObjectHandleWindow.RefreshTimer = (ObjectHandleWindow.RefreshTimer or 0) + dt
	if ObjectHandleWindow.RefreshTimer < ObjectHandleWindow.REFRESH_DELAY then
		return
	end
	ObjectHandleWindow.RefreshTimer = 0

	local removedAny = false
	for i = ObjectHandleWindow.ActiveCount, 1, -1 do
		local slot     = ObjectHandleWindow.ActiveSlots[i]
		local objectId = slot and slot.objectId
		if objectId and ((IsValidObject and not IsValidObject(objectId)) or (not slot.isMobile and DoesPlayerHaveItem and DoesPlayerHaveItem(objectId))) then
			ReleaseSlotAtIndex(i)
			removedAny = true
		elseif slot and slot.isCorpse and not slot.isOpenedCorpse and IsCorpseAlreadyOpened(objectId) then
			slot.isOpenedCorpse = true
			if ObjectHandleWindow.CorpseOpenedMode == "hide" then
				ReleaseSlotAtIndex(i)
				removedAny = true
			else
				UpdateSlotTextAndWidth(slot)
				ApplyHandleStyle(slot, ObjectHandleWindow.mouseOverId == objectId, true)
			end
		end
	end

	if removedAny and ObjectHandleWindow.ActiveCount > 1 and ObjectHandleWindow.CascadeEnabled then
		ObjectHandleWindow.ResolveCascadeOffsets(true)
	end
	if ObjectHandleWindow.ActiveCount == 0 and not ObjectHandleWindow.EngineHeld and not ObjectHandleWindow.Pinned then
		ObjectHandleWindow.Active = false
		ObjectHandleWindow.UpdateQuickBarVisibility()
	end
end

function ObjectHandleWindow.OnUpdate(timePassed)
	ObjectHandleWindow.UpdateActive(timePassed)
end

----------------------------------------------------------------
-- BUG-566: Regression Self-Test (Parser / OR+NOT / Blacklist / 3-Slot & Exclusive Mode)
----------------------------------------------------------------
function ObjectHandleWindow.RunKeywordFilterSelfTest()
	local res = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			res.passed = res.passed + 1
			res.checks[#res.checks + 1] = { name = name, ok = true }
		else
			res.failed = res.failed + 1
			res.checks[#res.checks + 1] = { name = name, ok = false }
		end
	end

	-- Save live state
	local origKwOnly   = ObjectHandleWindow.KeywordFilterOnly
	local origContOnly = ObjectHandleWindow.ContainersOnly
	local origActiveSl = ObjectHandleWindow.ActiveKeywordSlot
	local origPresets  = {}
	ObjectHandleWindow.EnsureKeywordPresetsTable()
	for i = 1, (ObjectHandleWindow.KEYWORD_SLOT_COUNT or 3) do
		local p = ObjectHandleWindow.KeywordPresets[i]
		origPresets[i] = { name = p.name, raw = p.raw, includes = p.includes, excludes = p.excludes }
	end
	local origFilterVal = SystemData and SystemData.Settings and SystemData.Settings.GameOptions and SystemData.Settings.GameOptions.objectHandleFilter
	local origDS        = Artemis and Artemis.DataStore

	local okRun, runErr = pcall(function()
		local jpChest  = "\229\174\157\231\174\177"       -- UTF-8: Treasure Chest (JP)
		local jpReag   = "\231\167\152\232\150\172"       -- UTF-8: Reagent (JP)
		local jpComma  = "\227\128\129"                   -- UTF-8: Ideographic comma

		-- Case 1: Multi-delimiter parse preserving spaces inside phrases
		local expr1 = "Ancient Dragon, " .. jpChest .. jpComma .. jpReag .. "\n-Door; -Chair"
		local inc1, exc1 = ObjectHandleWindow.ParseKeywordExpression(expr1)
		assertCheck(
			#inc1 == 3 and inc1[1] == "ancient dragon" and inc1[2] == jpChest and inc1[3] == jpReag
				and #exc1 == 2 and exc1[1] == "door" and exc1[2] == "chair",
			"CASE1_MULTI_DELIMITER_AND_PHRASE_SPACE_PRESERVED"
		)

		-- Case 2: OR match (case-insensitive + JP) & NOT takes precedence over OR
		ObjectHandleWindow.KeywordPresets[1] = { name = "Boss", raw = expr1, includes = inc1, excludes = exc1 }
		assertCheck(
			ObjectHandleWindow.MatchesKeywordSlot("ANCIENT DRAGON", 1) == true
				and ObjectHandleWindow.MatchesKeywordSlot("Golden " .. jpChest, 1) == true
				and ObjectHandleWindow.MatchesKeywordSlot("Blood Moss " .. jpReag, 1) == true
				and ObjectHandleWindow.MatchesKeywordSlot("Ancient Dragon Door", 1) == false
				and ObjectHandleWindow.MatchesKeywordSlot("Orc Captain", 1) == false,
			"CASE2_OR_MATCH_AND_NOT_PRECEDENCE"
		)

		-- Case 3: Exclude-only blacklist mode
		local inc3, exc3 = ObjectHandleWindow.ParseKeywordExpression("-Door, -Chair")
		ObjectHandleWindow.KeywordPresets[2] = { name = "NoJunk", raw = "-Door, -Chair", includes = inc3, excludes = exc3 }
		assertCheck(
			#inc3 == 0 and #exc3 == 2
				and ObjectHandleWindow.MatchesKeywordSlot("Treasure Chest", 2) == true
				and ObjectHandleWindow.MatchesKeywordSlot("Wooden Door", 2) == false
				and ObjectHandleWindow.MatchesKeywordSlot("Fancy Chair", 2) == false,
			"CASE3_EXCLUDE_ONLY_BLACKLIST"
		)

		-- Case 4: 3-slot independent UTF-8 save/load & exclusive preset switching
		local mem = {}
		if Artemis then
			Artemis.DataStore = {
				SaveBoolean = function(k, v) mem[k] = (v == true) end,
				LoadBoolean = function(k, d) if mem[k] == nil then return d end return mem[k] == true end,
				SaveNumber  = function(k, v) mem[k] = tonumber(v) or 0 end,
				LoadNumber  = function(k, d) if mem[k] == nil then return d end return tonumber(mem[k]) end,
				SaveString  = function(k, v)
					local s = string.gsub(tostring(v or ""), "[%z\1-\8\11\12\14-\31\127-\255]", "")
					mem[k] = string.sub(s, 1, 512)
				end,
				LoadString  = function(k, d) if mem[k] == nil then return d end return tostring(mem[k]) end,
			}
		end
		ObjectHandleWindow.SaveKeywordSlot(1, jpChest, expr1, false)
		ObjectHandleWindow.SaveKeywordSlot(2, "SlotTwo", "-Door, -Chair", false)
		ObjectHandleWindow.SaveKeywordSlot(3, "SlotThree", "Paragon", true)
		local activeAfterCustom3 = (ObjectHandleWindow.KeywordFilterOnly == true and ObjectHandleWindow.ActiveKeywordSlot == 3 and ObjectHandleWindow.ContainersOnly == false)

		-- Reload from ASCII-only DataStore mock to verify UTF-8 + newline lossless round-trip
		ObjectHandleWindow.KeywordPresets = {}
		ObjectHandleWindow.LoadKeywordPreferences()
		local roundTripOk = (ObjectHandleWindow.KeywordPresets[1].name == jpChest)
			and (ObjectHandleWindow.KeywordPresets[1].raw == expr1)
			and (ObjectHandleWindow.MatchesKeywordSlot("ANCIENT DRAGON", 1) == true)
			and (ObjectHandleWindow.MatchesKeywordSlot("Paragon Wyrm", 3) == true)
			and (ObjectHandleWindow.KeywordFilterOnly == true and ObjectHandleWindow.ActiveKeywordSlot == 3)

		-- Exclusive deactivation when switching to all / corpse / containers
		ObjectHandleWindow.SetFilterPreset("all")
		local offAfterAll = (ObjectHandleWindow.KeywordFilterOnly == false)
		ObjectHandleWindow.SetFilterPreset("custom2")
		local onAfterCustom2 = (ObjectHandleWindow.KeywordFilterOnly == true and ObjectHandleWindow.ActiveKeywordSlot == 2)
		ObjectHandleWindow.SetFilterPreset("corpse")
		local offAfterCorpse = (ObjectHandleWindow.KeywordFilterOnly == false)
		ObjectHandleWindow.SetFilterPreset("custom1")
		ObjectHandleWindow.SetFilterPreset("containers")
		local offAfterCont = (ObjectHandleWindow.KeywordFilterOnly == false and ObjectHandleWindow.ContainersOnly == true)

		assertCheck(
			activeAfterCustom3 and roundTripOk and offAfterAll and onAfterCustom2 and offAfterCorpse and offAfterCont,
			"CASE4_THREE_SLOT_UTF8_ROUNDTRIP_AND_EXCLUSIVE_RESET"
		)
	end)

	-- Restore live state unconditionally
	if Artemis then Artemis.DataStore = origDS end
	ObjectHandleWindow.KeywordFilterOnly = origKwOnly
	ObjectHandleWindow.ContainersOnly    = origContOnly
	ObjectHandleWindow.ActiveKeywordSlot = origActiveSl
	ObjectHandleWindow.KeywordPresets    = origPresets
	if SystemData and SystemData.Settings and SystemData.Settings.GameOptions and origFilterVal ~= nil then
		SystemData.Settings.GameOptions.objectHandleFilter = origFilterVal
	end
	ObjectHandleWindow.RefreshQuickBar()

	if not okRun then
		res.failed = res.failed + 1
		res.checks[#res.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false }
	end
	return res
end
