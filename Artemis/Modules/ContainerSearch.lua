----------------------------------------------------------------
-- Artemis Vendor-Search-Style Container Search Module (BUG-268)
-- File: Modules/ContainerSearch.lua
--
-- Features:
-- 1. Zero-duplicate OPL sharing with ContainerFilter (CF.GetParsedItem & async 8/50ms queue)
-- 2. Structured per-item index cache (O(N) numeric evaluation, <1ms re-filter)
-- 3. VendorSearch-aligned criteria:
--    - Space-separated AND keyword search (Item Name + full OPL text, JP/EN)
--    - 15 Equipment Slots (Ring, Bracelet, Earrings/Glasses, Talisman, Weapon, Shield, Armor, Clothing)
--    - 8 State & Exclusion filters (3-state Gargoyle/Elf, No Cursed/Antique/Unrepairable/Brittle, Unimbued, AF/Legendary)
--    - 27 Equipment/Accessory numerical properties (min >= N, AND)
--    - All 58 Official UO Skills (up to 3 AND, min >= N up to +60 for ASH) + 12 Slayers (Super & key Lesser)
--    - 11 Official Talisman Craft Skills (Bonus / Exceptional Bonus 1-30%, AND/OR, TID 1072394/1072395 direct)
-- 4. 6 persistent search presets (Interface.SaveString)
-- 5. Single Container / All Open Containers scope toggle
-- 6. Container slot highlight (emerald/cyan + HIT badge) & unmatched dimming
--    (takes priority over Loot Filter while active; instant revert on Clear)
-- 7. Fixed 6-row pooled Hit Results list (Zero-Destroy) with hover OPL tooltip & click raise+pulse
-- 8. Full 7-theme auto-tracking & full JP/EN localization
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ContainerSearch = Artemis.ContainerSearch or {}
local CS = Artemis.ContainerSearch

CS.WIN_NAME        = "ArtemisContainerSearchWindow"
CS.MAX_PRESETS     = 6
CS.MAX_ACTIVE_CHIPS = 6
CS.MAX_SKILL_COND  = 3
CS.HIT_ROWS        = 6

CS.ScopeMode         = "single" -- "single" | "all" | "jewelry"
CS.JEWELRY_BOX_CID   = -9001
CS.TargetContainerId = 0
CS.ActiveTab         = 1        -- 1: Slot & Excludes, 2: Properties, 3: Skills & Slayers, 4: Talisman Craft
CS.ActiveSkillCat    = 1        -- 1..7 (All 7 Official UO Scroll Book categories)
CS.HitPage           = 1

CS.IndexCache        = {} -- [objectId] = { oplCount, fullTextLow, slotKey, propValues, skillValues, slayers, flags, summaryText }
CS.Hits              = {} -- { { containerId, containerName, objectId, name, summary, slotKey } }
CS.HitCountByCid     = {} -- [containerId] = count
CS.PendingCount      = 0
CS.TimedOutCount     = 0
CS.Presets           = {} -- array up to CS.MAX_PRESETS

CS.PulseObjectId     = 0
CS.PulseContainerId  = 0
CS.PulseExpireAt     = 0
CS.PulsePhase        = false
CS.PulseAccum        = 0

CS._LastPolledKw     = ""
CS._KwDebounceAt     = 0
CS._DirtyRescan      = false
CS._RescanAfter      = 0
CS._StallWatchAt     = 0
CS.UIControls        = nil

----------------------------------------------------------------
-- 0. Helpers (UTF-8 / Locale / Toast)
----------------------------------------------------------------
local function W(s)
	if type(s) == "wstring" then return s end
	if Artemis and Artemis.W then return Artemis.W(tostring(s or "")) end
	return StringToWString(tostring(s or ""))
end

local function S(ws)
	if type(ws) == "string" then return ws end
	if Artemis and Artemis.S then return Artemis.S(ws) end
	if type(ws) == "wstring" and WStringToString then return WStringToString(ws) or "" end
	return tostring(ws or "")
end

local function IsEn()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function TrimStr(s)
	return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"))
end

local function NowSec()
	return (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or (Interface and tonumber(Interface.TimeSinceLogin))
		or 0
end

local function NotifyToast(jp, en)
	local msg = IsEn() and (en or jp) or jp
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, W(msg), 68, true)
	end
end

local function NewEmptyQuery()
	return {
		keyword        = "",
		slot           = "any",
		gargoyle       = "any", -- "any" | "exclude" | "only"
		elf            = "any", -- "any" | "exclude" | "only"
		noCursed       = false,
		noAntique      = false,
		noUnrepairable = false,
		noBrittle      = false,
		unimbuedOnly   = false,
		artifactOnly   = false,
		props          = {},    -- [propKey] = minVal
		skills         = {},    -- { { key = "sk:4", minVal = 10 }, ... }
		slayers        = {},    -- [slayKey] = true
		imbueGrpExcl   = true,  -- Auto-exclude conflicting UO Imbuing Skill Bonus group (1..5)
		talismanCraft  = {
			skill    = nil,     -- nil (inactive) | "any" | one of the 11 craft keys
			bonusOn  = true,    -- Success Bonus (TID 1072394)
			bonusMin = 20,      -- 1..30%
			hqOn     = false,   -- Exceptional Bonus (TID 1072395)
			hqMin    = 20,      -- 1..30%
			mode     = "and",   -- "and" | "or" when both bonusOn and hqOn are enabled
		},
	}
end

CS.Query = CS.Query or NewEmptyQuery()

----------------------------------------------------------------
-- 1. Catalog Definitions (Aligned 1:1 with VendorSearchManager)
----------------------------------------------------------------
CS.SLOTS_DEF = {
	{ key = "any",      jp = "指定なし",         en = "Any Slot" },
	{ key = "ring",     jp = "指輪",             en = "Ring" },
	{ key = "bracelet", jp = "ブレス",           en = "Bracelet" },
	{ key = "earrings", jp = "耳飾り・眼鏡",     en = "Earrings/Glass" },
	{ key = "talisman", jp = "タリスマン",       en = "Talisman" },
	{ key = "weapon",   jp = "武器",             en = "Weapon" },
	{ key = "shield",   jp = "盾",               en = "Shield" },
	{ key = "head",     jp = "頭",               en = "Head" },
	{ key = "neck",     jp = "首",               en = "Neck" },
	{ key = "chest",    jp = "胴",               en = "Chest" },
	{ key = "arms",     jp = "腕",               en = "Arms" },
	{ key = "hands",    jp = "手",               en = "Hands" },
	{ key = "legs",     jp = "脚",               en = "Legs" },
	{ key = "feet",     jp = "足",               en = "Feet" },
	{ key = "clothing", jp = "マント・帯・衣類", en = "Cloak/Clothing" },
}

CS.SLOT_MAP = {}
for i = 1, #CS.SLOTS_DEF do
	CS.SLOT_MAP[CS.SLOTS_DEF[i].key] = CS.SLOTS_DEF[i]
end

-- 27 Properties (26 VendorSearch CORE_PROPS + Total Resist = 9 rows x 3 cols)
CS.PROPS_DEF = {
	-- Casting / Magic
	{ key = "fc",        jp = "ファストキャスト(FC)", en = "FC",          chipJp = "FC",     chipEn = "FC",    def = 1,   step = 1,  min = 1, max = 4   },
	{ key = "fcr",       jp = "キャストリカバリ(CR)", en = "CR (FCR)",    chipJp = "CR",     chipEn = "FCR",   def = 3,   step = 1,  min = 1, max = 6   },
	{ key = "lmc",       jp = "マナコスト(LMC)",      en = "LMC",         chipJp = "LMC",    chipEn = "LMC",   def = 8,   step = 1,  min = 1, max = 40  },
	{ key = "lrc",       jp = "秘薬コスト(LRC)",      en = "LRC",         chipJp = "LRC",    chipEn = "LRC",   def = 20,  step = 5,  min = 1, max = 100 },
	{ key = "sdi",       jp = "魔法ダメ",      en = "Spell Dmg",   chipJp = "魔ダメ", chipEn = "SDI",   def = 15,  step = 3,  min = 1, max = 100 },
	{ key = "cf",        jp = "詠唱集中",      en = "Cast Focus",  chipJp = "集中",   chipEn = "CF",    def = 4,   step = 1,  min = 1, max = 12  },
	-- Combat / Physical
	{ key = "hci",       jp = "命中増加",      en = "Hit Chance",  chipJp = "命中",   chipEn = "HCI",   def = 15,  step = 5,  min = 1, max = 45  },
	{ key = "dci",       jp = "回避増加",      en = "Def Chance",  chipJp = "回避",   chipEn = "DCI",   def = 15,  step = 5,  min = 1, max = 45  },
	{ key = "di",        jp = "武器ダメ",      en = "Damage Inc",  chipJp = "武ダメ", chipEn = "DI",    def = 25,  step = 5,  min = 1, max = 100 },
	{ key = "ssi",       jp = "速度増加",      en = "Swing Speed", chipJp = "速度",   chipEn = "SSI",   def = 10,  step = 5,  min = 5, max = 60  },
	{ key = "ep",        jp = "POT強化",       en = "Enhance Pot", chipJp = "POT",    chipEn = "EP",    def = 25,  step = 5,  min = 5, max = 55  },
	{ key = "luck",      jp = "幸運 (Luck)",   en = "Luck",        chipJp = "幸運",   chipEn = "Luck",  def = 100, step = 20, min = 1, max = 500 },
	-- Stats & Regen
	{ key = "str",       jp = "STR+",          en = "STR+",        chipJp = "STR",    chipEn = "STR",   def = 8,   step = 1,  min = 1, max = 20  },
	{ key = "dex",       jp = "DEX+",          en = "DEX+",        chipJp = "DEX",    chipEn = "DEX",   def = 8,   step = 1,  min = 1, max = 20  },
	{ key = "int",       jp = "INT+",          en = "INT+",        chipJp = "INT",    chipEn = "INT",   def = 8,   step = 1,  min = 1, max = 20  },
	{ key = "hpi",       jp = "HP+",           en = "HP+",         chipJp = "HP+",    chipEn = "HP+",   def = 5,   step = 1,  min = 1, max = 25  },
	{ key = "si",        jp = "スタミナ+",     en = "Stam+",       chipJp = "スタ+",  chipEn = "Stam+", def = 8,   step = 1,  min = 1, max = 25  },
	{ key = "mi",        jp = "マナ+",         en = "Mana+",       chipJp = "マナ+",  chipEn = "Mana+", def = 8,   step = 1,  min = 1, max = 25  },
	{ key = "hpr",       jp = "HP回復",        en = "HP Regen",    chipJp = "HP回",   chipEn = "HPR",   def = 2,   step = 1,  min = 1, max = 18  },
	{ key = "sr",        jp = "スタ回復",      en = "Stam Regen",  chipJp = "ス回",   chipEn = "SR",    def = 3,   step = 1,  min = 1, max = 24  },
	{ key = "mr",        jp = "マナ回復",      en = "Mana Regen",  chipJp = "マ回",   chipEn = "MR",    def = 3,   step = 1,  min = 1, max = 18  },
	-- Resists
	{ key = "res_phys",  jp = "物理抵抗",      en = "Phys Res",    chipJp = "物理",   chipEn = "Phys",  def = 15,  step = 1,  min = 1, max = 40  },
	{ key = "res_fire",  jp = "炎抵抗",        en = "Fire Res",    chipJp = "炎抵",   chipEn = "Fire",  def = 15,  step = 1,  min = 1, max = 40  },
	{ key = "res_cold",  jp = "冷気抵抗",      en = "Cold Res",    chipJp = "冷抵",   chipEn = "Cold",  def = 15,  step = 1,  min = 1, max = 40  },
	{ key = "res_poi",   jp = "毒抵抗",        en = "Poison Res",  chipJp = "毒抵",   chipEn = "Poi",   def = 15,  step = 1,  min = 1, max = 40  },
	{ key = "res_ene",   jp = "エネ抵抗",      en = "Energy Res",  chipJp = "エネ",   chipEn = "Ene",   def = 15,  step = 1,  min = 1, max = 40  },
	{ key = "total_res", jp = "抵抗合計",      en = "Total Res",   chipJp = "抵計",   chipEn = "TRes",  def = 60,  step = 5,  min = 10, max = 150 },
}

CS.PROP_MAP = {}
for i = 1, #CS.PROPS_DEF do
	CS.PROP_MAP[CS.PROPS_DEF[i].key] = CS.PROPS_DEF[i]
end

-- All 7 Official UO Scroll Book / SkillsWindow categories (58 Skills total)
CS.SKILL_CATS = {
	{ id = 1, jp = "戦闘",   en = "Combat" },
	{ id = 2, jp = "魔法",   en = "Magic"  },
	{ id = 3, jp = "生産",   en = "Trade"  },
	{ id = 4, jp = "野生",   en = "Wild"   },
	{ id = 5, jp = "シーフ", en = "Thief"  },
	{ id = 6, jp = "バード", en = "Bard"   },
	{ id = 7, jp = "その他", en = "Misc"   },
}

-- All 58 Official UO Skills (sk:1..33 preserved for 100% preset backward compatibility; sk:34..58 added)
CS.SKILLS_DEF = {
	-- Cat 1: 戦闘 / Combat (11)
	{ key = "sk:1",  cat = 1, imbueGrp = 1,   sheetTid = 1002151, jp = "剣術",         en = "Swordsmanship", pats = { "swordsmanship", "剣術" } },
	{ key = "sk:2",  cat = 1, imbueGrp = 1,   sheetTid = 1002073, jp = "槍術",         en = "Fencing",       pats = { "fencing", "槍術" } },
	{ key = "sk:3",  cat = 1, imbueGrp = 1,   sheetTid = 1002102, jp = "棍術",         en = "Mace Fighting", pats = { "mace fighting", "棍術" } },
	{ key = "sk:27", cat = 1, imbueGrp = 5,   sheetTid = 1002029, jp = "弓術",         en = "Archery",       pats = { "archery", "弓術" } },
	{ key = "sk:30", cat = 1, imbueGrp = 5,   sheetTid = 1044117, jp = "投擲",         en = "Throwing",      pats = { "throwing", "投擲" } },
	{ key = "sk:6",  cat = 1, imbueGrp = 2,   sheetTid = 1002169, jp = "格闘",         en = "Wrestling",     pats = { "wrestling", "格闘" } },
	{ key = "sk:12", cat = 1, imbueGrp = 3,   sheetTid = 1002118, jp = "受け流し",     en = "Parrying",      pats = { "parrying", "受け流し", "盾", "盾術" } },
	{ key = "sk:7",  cat = 1, imbueGrp = 2,   sheetTid = 1017321, jp = "戦術",         en = "Tactics",       pats = { "tactics", "戦術" } },
	{ key = "sk:18", cat = 1, imbueGrp = 4,   sheetTid = 1002004, jp = "解剖学",       en = "Anatomy",       pats = { "anatomy", "解剖学" } },
	{ key = "sk:24", cat = 1, imbueGrp = 5,   sheetTid = 1002082, jp = "治療",         en = "Healing",       pats = { "healing", "治療" } },
	{ key = "sk:16", cat = 1, imbueGrp = 3,   sheetTid = 1044110, jp = "集中",         en = "Focus",         pats = { "focus", "集中" } },
	-- Cat 2: 魔法 / Magic (12)
	{ key = "sk:4",  cat = 2, imbueGrp = 1,   sheetTid = 1002106, jp = "魔法",         en = "Magery",        pats = { "magery", "魔法" } },
	{ key = "sk:19", cat = 2, imbueGrp = 4,   sheetTid = 1044076, altTid = 1002070, jp = "評価",         en = "Eval INT",      pats = { "evaluating intelligence", "evaluating int", "eval int", "知性評価", "評価" } },
	{ key = "sk:13", cat = 2, imbueGrp = 3,   sheetTid = 1044106, jp = "瞑想",         en = "Meditation",    pats = { "meditation", "瞑想" } },
	{ key = "sk:25", cat = 2, imbueGrp = 5,   sheetTid = 1044086, altTid = 1002108, jp = "耐性",         en = "Resist Spells", pats = { "resisting spells", "magic resistance", "resistance", "魔法抵抗", "耐性" } },
	{ key = "sk:21", cat = 2, imbueGrp = 4,   sheetTid = 1044109, jp = "霊媒",         en = "Necromancy",    pats = { "necromancy", "霊媒", "ネクロマンシー" } },
	{ key = "sk:10", cat = 2, imbueGrp = 2,   sheetTid = 1002140, jp = "霊話",         en = "Spirit Speak",  pats = { "spirit speak", "霊話" } },
	{ key = "sk:23", cat = 2, imbueGrp = 4,   sheetTid = 1044115, jp = "神秘",         en = "Mysticism",     pats = { "mysticism", "神秘", "神秘呪文" } },
	{ key = "sk:28", cat = 2, imbueGrp = 5,   sheetTid = 1044111, jp = "騎士道",       en = "Chivalry",      pats = { "chivalry", "騎士道" } },
	{ key = "sk:22", cat = 2, imbueGrp = 4,   sheetTid = 1044112, jp = "武士道",       en = "Bushido",       pats = { "bushido", "武士道" } },
	{ key = "sk:29", cat = 2, imbueGrp = 5,   sheetTid = 1044113, jp = "忍術",         en = "Ninjitsu",      pats = { "ninjitsu", "忍術" } },
	{ key = "sk:34", cat = 2, imbueGrp = nil, sheetTid = 1044114, jp = "織成呪文",     en = "Spellweaving",  pats = { "spellweaving", "織成呪文", "織成" } },
	{ key = "sk:35", cat = 2, imbueGrp = nil, sheetTid = 1044116, jp = "練成",         en = "Imbuing",       pats = { "imbuing", "練成", "錬成" } },
	-- Cat 3: 生産 / Trade (12)
	{ key = "sk:36", cat = 3, imbueGrp = nil, sheetTid = 1044067, altTid = 1002047, jp = "鍛冶",         en = "Blacksmithy",   pats = { "blacksmithy", "blacksmithing", "鍛冶" } },
	{ key = "sk:37", cat = 3, imbueGrp = nil, sheetTid = 1044094, altTid = 1002155, jp = "裁縫",         en = "Tailoring",     pats = { "tailoring", "裁縫" } },
	{ key = "sk:38", cat = 3, imbueGrp = nil, sheetTid = 1044097, altTid = 1002162, jp = "細工",         en = "Tinkering",     pats = { "tinkering", "細工" } },
	{ key = "sk:39", cat = 3, imbueGrp = nil, sheetTid = 1044071, altTid = 1002054, jp = "大工",         en = "Carpentry",     pats = { "carpentry", "大工" } },
	{ key = "sk:40", cat = 3, imbueGrp = nil, sheetTid = 1044068, altTid = 1002049, jp = "弓矢作成",     en = "Fletching",     pats = { "fletching", "bowcraft/fletching", "bowcrafting", "弓矢作成", "弓矢工" } },
	{ key = "sk:41", cat = 3, imbueGrp = nil, sheetTid = 1044060, altTid = 1002000, jp = "錬金術",       en = "Alchemy",       pats = { "alchemy", "錬金術", "錬金" } },
	{ key = "sk:42", cat = 3, imbueGrp = nil, sheetTid = 1044083, altTid = 1002090, jp = "書写",         en = "Inscription",   pats = { "inscription", "書写" } },
	{ key = "sk:43", cat = 3, imbueGrp = nil, sheetTid = 1044073, altTid = 1002063, jp = "料理",         en = "Cooking",       pats = { "cooking", "料理", "調理" } },
	{ key = "sk:44", cat = 3, imbueGrp = nil, sheetTid = 1044072, altTid = 1002057, jp = "地図作成",     en = "Cartography",   pats = { "cartography", "地図作成", "測量" } },
	{ key = "sk:45", cat = 3, imbueGrp = nil, sheetTid = 1044064, altTid = 1002009, jp = "武器学",       en = "Arms Lore",     pats = { "arms lore", "武器学" } },
	{ key = "sk:31", cat = 3, imbueGrp = nil, sheetTid = 1002100, jp = "伐採",         en = "Lumberjacking", pats = { "lumberjacking", "伐採" } },
	{ key = "sk:33", cat = 3, imbueGrp = nil, sheetTid = 1002111, jp = "採掘",         en = "Mining",        pats = { "mining", "採掘" } },
	-- Cat 4: 野生 / Wild (7)
	{ key = "sk:8",  cat = 4, imbueGrp = 2,   sheetTid = 1002010, jp = "調教",         en = "Animal Taming", pats = { "animal taming", "taming", "調教", "テイム", "動物調教" } },
	{ key = "sk:14", cat = 4, imbueGrp = 3,   sheetTid = 1002007, jp = "動物学",       en = "Animal Lore",   pats = { "animal lore", "動物学" } },
	{ key = "sk:20", cat = 4, imbueGrp = 4,   sheetTid = 1002167, jp = "獣医学",       en = "Veterinary",    pats = { "veterinary", "獣医学" } },
	{ key = "sk:46", cat = 4, imbueGrp = nil, sheetTid = 1002076, altTid = 1044078, jp = "釣り",         en = "Fishing",       pats = { "fishing", "釣り" } },
	{ key = "sk:47", cat = 4, imbueGrp = nil, sheetTid = 1002165, altTid = 1044098, jp = "追跡",         en = "Tracking",      pats = { "tracking", "追跡" } },
	{ key = "sk:48", cat = 4, imbueGrp = nil, sheetTid = 1002085, altTid = 1044080, jp = "牧羊",         en = "Herding",       pats = { "herding", "牧羊" } },
	{ key = "sk:49", cat = 4, imbueGrp = nil, sheetTid = 1002053, altTid = 1044070, jp = "キャンプ",     en = "Camping",       pats = { "camping", "キャンプ" } },
	-- Cat 5: シーフ / Thief (8)
	{ key = "sk:11", cat = 5, imbueGrp = 3,   sheetTid = 1044107, jp = "隠密",         en = "Stealth",       pats = { "stealth", "隠密", "ステルス" } },
	{ key = "sk:17", cat = 5, imbueGrp = 4,   sheetTid = 1002142, jp = "窃盗",         en = "Stealing",      pats = { "stealing", "窃盗" } },
	{ key = "sk:32", cat = 5, imbueGrp = nil, sheetTid = 1002138, jp = "詮索",         en = "Snooping",      pats = { "snooping", "詮索" } },
	{ key = "sk:50", cat = 5, imbueGrp = nil, sheetTid = 1002088, altTid = 1044081, jp = "隠蔽",         en = "Hiding",        pats = { "hiding", "隠蔽", "ハイディング" } },
	{ key = "sk:51", cat = 5, imbueGrp = nil, sheetTid = 1002065, altTid = 1044074, jp = "探知",         en = "Detect Hidden", pats = { "detecting hidden", "detect hidden", "探知" } },
	{ key = "sk:52", cat = 5, imbueGrp = nil, sheetTid = 1002097, altTid = 1044084, jp = "開錠",         en = "Lockpicking",   pats = { "lockpicking", "開錠", "鍵開け" } },
	{ key = "sk:53", cat = 5, imbueGrp = nil, sheetTid = 1044108, jp = "罠解除",       en = "Remove Trap",   pats = { "remove trap", "罠解除" } },
	{ key = "sk:54", cat = 5, imbueGrp = nil, sheetTid = 1002122, altTid = 1044090, jp = "毒",           en = "Poisoning",     pats = { "poisoning", "毒" } },
	-- Cat 6: バード / Bard (4)
	{ key = "sk:5",  cat = 6, imbueGrp = 1,   sheetTid = 1002116, jp = "音楽",         en = "Musicianship",  pats = { "musicianship", "音楽" } },
	{ key = "sk:9",  cat = 6, imbueGrp = 2,   sheetTid = 1002125, jp = "扇動",         en = "Provocation",   pats = { "provocation", "扇動" } },
	{ key = "sk:26", cat = 6, imbueGrp = 5,   sheetTid = 1002120, jp = "沈静化",       en = "Peacemaking",   pats = { "peacemaking", "沈静化" } },
	{ key = "sk:15", cat = 6, imbueGrp = 3,   sheetTid = 1044075, jp = "不調和",       en = "Discordance",   pats = { "discordance", "不調和", "不協和音" } },
	-- Cat 7: その他 / Misc (4)
	{ key = "sk:55", cat = 7, imbueGrp = nil, sheetTid = 1002094, altTid = 1044063, jp = "アイテム鑑定", en = "Item ID",       pats = { "item identification", "item id", "アイテム鑑定", "鑑定" } },
	{ key = "sk:56", cat = 7, imbueGrp = nil, sheetTid = 1002078, altTid = 1044079, jp = "検死",         en = "Forensic Eval", pats = { "forensic evaluation", "forensic eval", "検死" } },
	{ key = "sk:57", cat = 7, imbueGrp = nil, sheetTid = 1002160, altTid = 1044096, jp = "味見",         en = "Taste ID",      pats = { "taste identification", "taste id", "味見" } },
	{ key = "sk:58", cat = 7, imbueGrp = nil, sheetTid = 1002046, altTid = 1044066, jp = "物乞い",       en = "Begging",       pats = { "begging", "物乞い" } },
}

-- BUG-391: O(1) exact-match skill lookup table (eliminates "魔法抵抗" -> "魔法", "毒抵抗" -> "毒", "詠唱集中" -> "集中" false hits)
CS.SKILL_PAT_LOOKUP = {}
CS._LocalizedSkillPatsSynced = false

local function NormalizeSkillLookupKey(raw)
	if type(raw) ~= "string" or raw == "" then return "" end
	local s = string.gsub(string.gsub(raw, "：", ":"), "＋", "+")
	s = string.gsub(s, "[:%+]+%s*$", "")
	s = TrimStr(s)
	s = string.gsub(s, "%s+", " ")
	return string.lower(s)
end

local function RegisterSkillPat(patStr, skKey)
	local norm = NormalizeSkillLookupKey(patStr)
	if norm ~= "" and not CS.SKILL_PAT_LOOKUP[norm] then
		CS.SKILL_PAT_LOOKUP[norm] = skKey
	end
end

function CS.SyncLocalizedSkillPatterns()
	if CS._LocalizedSkillPatsSynced or not GetStringFromTid then return end
	CS._LocalizedSkillPatsSynced = true
	for i = 1, #CS.SKILLS_DEF do
		local sd = CS.SKILLS_DEF[i]
		for _, tid in ipairs({ sd.sheetTid, sd.altTid }) do
			if tid then
				local ok, wVal = pcall(GetStringFromTid, tid)
				if ok and wVal and wVal ~= L"" then
					local str = S(wVal)
					if str and str ~= "" then
						RegisterSkillPat(str, sd.key)
						-- Also index EN / JP halves if Cliloc uses "English [日本語]" format
						local enPart, jpPart = string.match(str, "^(.-)%s*%[(.-)%]$")
						if enPart and enPart ~= "" then RegisterSkillPat(enPart, sd.key) end
						if jpPart and jpPart ~= "" then RegisterSkillPat(jpPart, sd.key) end
					end
				end
			end
		end
	end
end

function CS.MatchSkillKey(rawName)
	if not rawName or rawName == "" then return nil end
	if not CS._LocalizedSkillPatsSynced and GetStringFromTid then
		CS.SyncLocalizedSkillPatterns()
	end
	local norm = NormalizeSkillLookupKey(rawName)
	if norm == "" then return nil end
	return CS.SKILL_PAT_LOOKUP[norm]
end

CS.SKILL_MAP = {}
CS.IMBUE_GRP_SKILLS = { {}, {}, {}, {}, {} }
CS.IMBUE_GRP_SUMMARY_JP = {}
CS.IMBUE_GRP_SUMMARY_EN = {}
for i = 1, #CS.SKILLS_DEF do
	local sd = CS.SKILLS_DEF[i]
	CS.SKILL_MAP[sd.key] = sd
	if sd.pats then
		for pIdx = 1, #sd.pats do
			RegisterSkillPat(sd.pats[pIdx], sd.key)
		end
	end
	RegisterSkillPat(sd.jp, sd.key)
	RegisterSkillPat(sd.en, sd.key)
	if sd.imbueGrp and CS.IMBUE_GRP_SKILLS[sd.imbueGrp] then
		local gList = CS.IMBUE_GRP_SKILLS[sd.imbueGrp]
		gList[#gList + 1] = sd
	end
end
for g = 1, 5 do
	local jpNames, enNames = {}, {}
	for i = 1, #CS.IMBUE_GRP_SKILLS[g] do
		jpNames[i] = CS.IMBUE_GRP_SKILLS[g][i].jp
		enNames[i] = CS.IMBUE_GRP_SKILLS[g][i].en
	end
	CS.IMBUE_GRP_SUMMARY_JP[g] = table.concat(jpNames, " / ")
	CS.IMBUE_GRP_SUMMARY_EN[g] = table.concat(enNames, " / ")
end

CS.SLAYERS_DEF = {
	{ key = "demon",     jp = "★悪魔族特効", en = "★Demon",     pats = { "demon slayer", "daemon", "悪魔族特効", "悪魔特効" } },
	{ key = "undead",    jp = "★不死族特効", en = "★Undead",    pats = { "undead slayer", "silver", "アンデッド特効", "不死族特効", "銀" } },
	{ key = "elemental", jp = "★エレ特効",   en = "★Elemental", pats = { "elemental slayer", "エレメンタル特効" } },
	{ key = "repond",    jp = "★亜人種特効", en = "★Repond",    pats = { "repond slayer", "亜人種特効", "亜人特効" } },
	{ key = "reptile",   jp = "★爬虫類特効", en = "★Reptile",   pats = { "reptile slayer", "reptilian", "爬虫類特効" } },
	{ key = "arachnid",  jp = "★鋏角類特効", en = "★Arachnid",  pats = { "arachnid slayer", "鋏角類特効", "クモ特効", "蜘蛛" } },
	{ key = "fey",       jp = "★妖精族特効", en = "★Fey",       pats = { "fey slayer", "妖精族特効", "妖精特効" } },
	{ key = "dragon",    jp = "ドラゴン特効", en = "Dragon",      pats = { "dragon slayer", "ドラゴン特効", "竜特効" } },
	{ key = "mage",      jp = "メイジ特効",   en = "Mage",        pats = { "mage slayer", "メイジ特効" } },
	{ key = "gargoyle",  jp = "ガゴ特効",     en = "Gargoyle",    pats = { "gargoyle slayer", "ガーゴイル特効" } },
	{ key = "orc",       jp = "オーク特効",   en = "Orc",         pats = { "orc slayer", "オーク特効" } },
	{ key = "ogre",      jp = "オーガ特効",   en = "Ogre",        pats = { "ogre slayer", "オーガ特効" } },
}

CS.SLAYER_MAP = {}
for i = 1, #CS.SLAYERS_DEF do
	CS.SLAYER_MAP[CS.SLAYERS_DEF[i].key] = CS.SLAYERS_DEF[i]
end

-- 11 Official UO Talisman Craft Skills + "Any Craft" (BUG-392: 3 rows x 4 cols in Tab 4)
CS.TALISMAN_CRAFTS_DEF = {
	{ key = "alchemy",      jp = "錬金術",          en = "Alchemy",      shortJp = "錬金", shortEn = "Alch",   tid = 1044060 },
	{ key = "blacksmithy",  jp = "鍛冶",            en = "Blacksmith",   shortJp = "鍛冶", shortEn = "Smith",  tid = 1044067 },
	{ key = "fletching",    jp = "弓矢工",          en = "Fletching",    shortJp = "弓工", shortEn = "Fletch", tid = 1044068 },
	{ key = "carpentry",    jp = "大工",            en = "Carpentry",    shortJp = "大工", shortEn = "Carp",   tid = 1044071 },
	{ key = "cartography",  jp = "測量",            en = "Cartography",  shortJp = "測量", shortEn = "Carto",  tid = 1044072 },
	{ key = "cooking",      jp = "調理",            en = "Cooking",      shortJp = "調理", shortEn = "Cook",   tid = 1044073 },
	{ key = "inscription",  jp = "書写",            en = "Inscription",  shortJp = "書写", shortEn = "Insc",   tid = 1044083 },
	{ key = "tailoring",    jp = "裁縫",            en = "Tailoring",    shortJp = "裁縫", shortEn = "Tailor", tid = 1044094 },
	{ key = "tinkering",    jp = "細工",            en = "Tinkering",    shortJp = "細工", shortEn = "Tinker", tid = 1044097 },
	{ key = "masonry",      jp = "石工",            en = "Masonry",      shortJp = "石工", shortEn = "Mason",  tid = 1072392 },
	{ key = "glassblowing", jp = "ガラス細工",      en = "Glassblowing", shortJp = "硝子", shortEn = "Glass",  tid = 1072393 },
	{ key = "any",          jp = "全種 (いずれか)", en = "Any Craft",    shortJp = "生産", shortEn = "Craft",  tid = 0       },
}

CS.TALISMAN_CRAFT_MAP = {}
for i = 1, #CS.TALISMAN_CRAFTS_DEF do
	CS.TALISMAN_CRAFT_MAP[CS.TALISMAN_CRAFTS_DEF[i].key] = CS.TALISMAN_CRAFTS_DEF[i]
end

local function FormatTalismanCraftShort(tc, en)
	if not tc or not tc.skill then return nil end
	local cd = CS.TALISMAN_CRAFT_MAP[tc.skill]
	if not cd then return nil end
	local nm = en and cd.shortEn or cd.shortJp
	local b = tonumber(tc.bonus) or 0
	local h = tonumber(tc.hq) or 0
	if b > 0 and h > 0 then
		return en and string.format("%s B%d%% HQ%d%%", nm, b, h) or string.format("%sB%d%% HQ%d%%", nm, b, h)
	elseif b > 0 then
		return en and string.format("%s B%d%%", nm, b) or string.format("%sB%d%%", nm, b)
	elseif h > 0 then
		return en and string.format("%s HQ%d%%", nm, h) or string.format("%sHQ%d%%", nm, h)
	end
	return nm
end

----------------------------------------------------------------
-- 2. Structured Item Index Builder (1-Time Parse per OPL)
----------------------------------------------------------------
local function HasAnySub(text, list)
	if not list then return false end
	for i = 1, #list do
		if string.find(text, list[i], 1, true) then
			return true
		end
	end
	return false
end

-- BUG-348: Word-boundary match for ASCII English tokens so short words like
-- "ring", "do", "cap", "hat", "arms", "legs", "obi" never false-match substrings
-- ("ringmail", "earrings", "shadow", "cape", "hatchet", "mobile", etc.).
local function HasAnyWord(text, list)
	if not list then return false end
	for i = 1, #list do
		if string.find(text, "%f[%a]" .. list[i] .. "%f[%A]") then
			return true
		end
	end
	return false
end

local function MatchSlotEntry(text, entry)
	if not entry then return false end
	if entry.words and HasAnyWord(text, entry.words) then
		return true
	end
	if entry.pats and HasAnySub(text, entry.pats) then
		return true
	end
	return false
end

-- BUG-348: Ordered slot patterns (earrings/bracelet/talisman/shield/clothing/armor parts
-- evaluated BEFORE "ring" so Ringmail armor & Earrings can never be misclassified as Ring).
local SLOT_PATTERNS_ORDERED = {
	{
		key   = "earrings",
		words = { "earring", "earrings", "glasses", "spectacles", "goggles" },
		pats  = { "イヤリング", "耳飾り", "眼鏡", "ゴーグル" },
	},
	{
		key   = "bracelet",
		words = { "bracelet", "bracelets" },
		pats  = { "ブレスレット", "腕輪" },
	},
	{
		key   = "talisman",
		words = { "talisman" },
		pats  = { "タリスマン", "お守り" },
	},
	{
		key   = "shield",
		words = { "shield", "buckler", "aegis" },
		pats  = { "盾", "バックラー", "シールド" },
	},
	{
		key   = "clothing",
		words = { "cloak", "robe", "shroud", "sash", "apron", "cape", "surcoat", "kimono", "obi", "shirt", "quiver" },
		pats  = { "jester suit", "wing armor", "マント", "ローブ", "サッシュ", "エプロン", "ケープ", "帯", "着物", "羽織", "シャツ", "矢筒" },
	},
	{
		key   = "hands",
		words = { "gloves", "glove", "gauntlets", "gauntlet", "kote" },
		pats  = { "手袋", "グローブ", "ガントレット", "小手" },
	},
	{
		key   = "arms",
		words = { "arms", "sleeves", "sleeve", "sode", "vambraces" },
		pats  = { "アーム", "スリーブ", "袖", "腕当て" },
	},
	{
		key   = "legs",
		words = { "leggings", "legs", "kilt", "skirt", "trousers", "pants", "haidate", "suneate", "greaves" },
		pats  = { "レギンス", "キルト", "スカート", "パンツ", "佩楯", "脛当て", "脚当て" },
	},
	{
		key   = "feet",
		words = { "boots", "shoes", "sandals", "waraji", "tabi", "talons" },
		pats  = { "ブーツ", "シューズ", "サンダル", "草鞋", "足袋", "靴" },
	},
	{
		key   = "neck",
		words = { "gorget", "collar", "mempo", "necklace", "beads" },
		pats  = { "ゴルゲット", "メンポ", "首当て", "ネックレス" },
	},
	{
		key   = "head",
		words = { "helm", "helmet", "bascinet", "coif", "cap", "hat", "circlet", "crown", "bandana", "hood", "mask", "kasa", "kabuto", "jingasa", "tricorne" },
		pats  = { "兜", "ヘルム", "帽子", "キャップ", "クラウン", "サークレット", "マスク", "フード", "頭巾" },
	},
	{
		key   = "chest",
		words = { "tunic", "breastplate", "chest", "hauberk", "doublet", "vest", "bustier", "corset", "do", "ringmail", "chainmail", "platemail", "cuirass" },
		pats  = { "platemail do", "leather do", "studded do", "チュニック", "胸甲", "胴", "ベスト", "ダブレット", "リングメイル", "メイル", "鎧" },
	},
}

local SLOT_PAT_EARRINGS = SLOT_PATTERNS_ORDERED[1]
local SLOT_PAT_BRACELET = SLOT_PATTERNS_ORDERED[2]

local function DetectSlotKey(nameLow, fullTextLow, catKey)
	-- Step 1: Definitive categories from Appraise / DetectEquipCategory
	if catKey == "shield" then return "shield" end
	if catKey == "weapon" or catKey == "weapon_1h" or catKey == "weapon_2h" then return "weapon" end
	if catKey == "talisman" then return "talisman" end

	-- Step 2: Match earrings / bracelet / talisman / shield / clothing / all armor slots BEFORE ring
	for i = 1, #SLOT_PATTERNS_ORDERED do
		if MatchSlotEntry(nameLow, SLOT_PATTERNS_ORDERED[i]) then
			return SLOT_PATTERNS_ORDERED[i].key
		end
	end

	-- Step 3: Ring detection (strict word boundary for English "ring"; double-guard for katakana "リング")
	if string.find(nameLow, "指輪", 1, true)
		or string.find(nameLow, "%f[%a]ring%f[%A]")
		or (string.find(nameLow, "リング", 1, true)
			and catKey ~= "armor"
			and not string.find(fullTextLow, "耐久度", 1, true)
			and not string.find(fullTextLow, "durability", 1, true))
	then
		return "ring"
	end

	-- Step 4: Category fallbacks
	if catKey == "jewelry" then
		if MatchSlotEntry(fullTextLow, SLOT_PAT_BRACELET) then return "bracelet" end
		if MatchSlotEntry(fullTextLow, SLOT_PAT_EARRINGS) then return "earrings" end
		return "ring"
	end
	if catKey == "armor" then
		return "chest"
	end
	return "other"
end

local function BuildSummaryText(propValues, slotKey, en, talismanCraft)
	local parts = {}
	local tcTag = FormatTalismanCraftShort(talismanCraft, en)
	if tcTag then
		parts[#parts + 1] = tcTag
	else
		local slotDef = CS.SLOT_MAP[slotKey]
		if slotDef and slotKey ~= "any" then
			parts[#parts + 1] = en and slotDef.en or slotDef.jp
		end
	end
	local order = { "fc", "fcr", "lmc", "lrc", "sdi", "hci", "dci", "ssi", "di", "luck", "total_res" }
	for i = 1, #order do
		local k = order[i]
		local v = propValues[k]
		if v and v > 0 then
			local pd = CS.PROP_MAP[k]
			local tag = pd and (en and pd.chipEn or pd.chipJp) or k
			parts[#parts + 1] = tag .. tostring(v)
			if #parts >= 5 then break end
		end
	end
	return table.concat(parts, " ")
end

local function GetOrBuildIndex(parsed)
	if not parsed or not parsed.objectId then return nil end
	local oid = parsed.objectId
	local idx = CS.IndexCache[oid]
	if idx and idx.oplCount == parsed.oplCount then
		return idx
	end

	local lines = parsed.lines or {}
	local linesLow = parsed.linesLow or {}
	local fullTextLow = table.concat(linesLow, "\n")
	local ar = parsed.appraiseRes
	local catKey = (ar and ar.catKey) or "other"
	local slotKey = DetectSlotKey(parsed.nameLow or "", fullTextLow, catKey)
	if slotKey == "other" and parsed.talismanCraft ~= nil then
		slotKey = "talisman"
	end

	local propValues = {}
	local skillValues = {}
	if ar then
		if type(ar.props) == "table" then
			for i = 1, #ar.props do
				local p = ar.props[i]
				if p and p.ruleKey and (tonumber(p.val) or 0) > 0 then
					local cur = propValues[p.ruleKey] or 0
					if p.val > cur then propValues[p.ruleKey] = p.val end
				elseif p and not p.ruleKey and (tonumber(p.val) or 0) > 0 and p.label then
					local skKey = CS.MatchSkillKey(tostring(p.label))
					if skKey then
						local cur = skillValues[skKey] or 0
						if p.val > cur then skillValues[skKey] = p.val end
					end
				end
			end
		end
		if type(ar.resists) == "table" then
			if (ar.resists.phys or 0) > 0 then propValues.res_phys = ar.resists.phys end
			if (ar.resists.fire or 0) > 0 then propValues.res_fire = ar.resists.fire end
			if (ar.resists.cold or 0) > 0 then propValues.res_cold = ar.resists.cold end
			if (ar.resists.poi  or 0) > 0 then propValues.res_poi  = ar.resists.poi  end
			if (ar.resists.ene  or 0) > 0 then propValues.res_ene  = ar.resists.ene  end
		end
		if (tonumber(ar.totalResist) or 0) > 0 then
			propValues.total_res = tonumber(ar.totalResist) or 0
		end
	end

	-- Direct skill scan fallback (catches +1..+60 skills including Ancient Smithy Hammers; O(1) exact hash match)
	for i = 2, #lines do
		local raw = lines[i]
		-- Normalize full-width plus/colon safely before ASCII Lua pattern match (never put UTF-8 bytes in [...])
		local norm = string.gsub(string.gsub(raw, "＋", "+"), "：", ":")
		local skName, skValStr = string.match(norm, "^(.-)%s*:?%s*%+(%d+)%s*$")
		local skVal = tonumber(skValStr) or 0
		if skName and skVal >= 1 and skVal <= 60 then
			local skKey = CS.MatchSkillKey(skName)
			if skKey then
				local cur = skillValues[skKey] or 0
				if skVal > cur then skillValues[skKey] = skVal end
			end
		end
	end

	-- Slayers
	local slayers = {}
	for i = 2, #linesLow do
		local ln = linesLow[i]
		if string.find(ln, "slayer", 1, true) or string.find(ln, "特効", 1, true) or ln == "silver" or ln == "銀" then
			for sIdx = 1, #CS.SLAYERS_DEF do
				local sd = CS.SLAYERS_DEF[sIdx]
				if HasAnySub(ln, sd.pats) then
					slayers[sd.key] = true
				end
			end
		end
	end

	-- Race & negative/rarity flags
	local isGargoyleOnly = string.find(fullTextLow, "gargoyles only", 1, true) ~= nil or string.find(fullTextLow, "ガーゴイル専用", 1, true) ~= nil
	local isElfOnly      = string.find(fullTextLow, "elves only", 1, true) ~= nil or string.find(fullTextLow, "エルフ専用", 1, true) ~= nil
	local isCursed       = false
	local isAntique      = false
	local isUnrepairable = false
	local isBrittle      = false
	if ar and type(ar.negTags) == "table" then
		for i = 1, #ar.negTags do
			local t = ar.negTags[i]
			if t == "呪い" then isCursed = true
			elseif t == "短命" then isAntique = true
			elseif t == "修理不可" then isUnrepairable = true
			elseif t == "補強不可" then isBrittle = true end
		end
	end
	for i = 2, #linesLow do
		local ln = linesLow[i]
		if ln == "cursed" or ln == "呪い" or string.find(ln, "呪われた", 1, true) then isCursed = true end
		if ln == "antique" or string.find(ln, "短命", 1, true) or string.find(ln, "アンティーク", 1, true) then isAntique = true end
		if string.find(ln, "cannot be repaired", 1, true) or string.find(ln, "修理不可", 1, true) then isUnrepairable = true end
		if ln == "brittle" or string.find(ln, "補強不可", 1, true) then isBrittle = true end
	end

	local isImbued   = (ar and ar.isImbued == true) or (string.find(fullTextLow, "imbued", 1, true) ~= nil) or (string.find(fullTextLow, "錬成済", 1, true) ~= nil)
	local isArtifact = (parsed.dropArtifact == true) or (parsed.hasHighLootTier == true) or (ar and (ar.isArtifact == true or ar.grade == "SS" or ar.grade == "S" or ar.grade == "MYTHIC" or ar.grade == "LEGENDARY")) or false

	idx = {
		oplCount       = parsed.oplCount,
		name           = parsed.name or "",
		fullTextLow    = fullTextLow,
		slotKey        = slotKey,
		propValues     = propValues,
		skillValues    = skillValues,
		slayers        = slayers,
		isGargoyleOnly = isGargoyleOnly,
		isElfOnly      = isElfOnly,
		isCursed       = isCursed,
		isAntique      = isAntique,
		isUnrepairable = isUnrepairable,
		isBrittle      = isBrittle,
		isImbued       = isImbued,
		isArtifact     = isArtifact,
		talismanCraft  = parsed.talismanCraft,
		summaryJp      = BuildSummaryText(propValues, slotKey, false, parsed.talismanCraft),
		summaryEn      = BuildSummaryText(propValues, slotKey, true, parsed.talismanCraft),
	}
	CS.IndexCache[oid] = idx
	return idx
end

function CS.EvictItemIndex(objectId)
	if objectId then
		CS.IndexCache[objectId] = nil
	end
end

----------------------------------------------------------------
-- 3. Criteria Matching Engine (O(1) per criterion)
----------------------------------------------------------------
function CS.HasActiveCriteria(q)
	q = q or CS.Query
	if not q then return false end
	if TrimStr(q.keyword or "") ~= "" then return true end
	if (q.slot or "any") ~= "any" then return true end
	if (q.gargoyle or "any") ~= "any" then return true end
	if (q.elf or "any") ~= "any" then return true end
	if q.noCursed or q.noAntique or q.noUnrepairable or q.noBrittle then return true end
	if q.unimbuedOnly or q.artifactOnly then return true end
	if type(q.props) == "table" and next(q.props) ~= nil then return true end
	if type(q.skills) == "table" and #q.skills > 0 then return true end
	if type(q.slayers) == "table" and next(q.slayers) ~= nil then return true end
	if type(q.talismanCraft) == "table" and q.talismanCraft.skill and q.talismanCraft.skill ~= "" then return true end
	return false
end

function CS.IsActiveForContainer(containerId)
	if not CS.HasActiveCriteria() then return false end
	containerId = tonumber(containerId) or 0
	if containerId == 0 then return false end
	if CS.ScopeMode == "jewelry" then
		return containerId == CS.JEWELRY_BOX_CID
	end
	if CS.ScopeMode == "all" then
		return containerId ~= CS.JEWELRY_BOX_CID
	end
	return containerId == (tonumber(CS.TargetContainerId) or 0)
end

local function MatchesQuery(idx, q)
	if not idx or not q then return false end

	-- 1. Slot filter
	if q.slot and q.slot ~= "any" then
		if idx.slotKey ~= q.slot then return false end
	end

	-- 2. Race 3-state & negative/rarity exclusions
	if q.gargoyle == "exclude" and idx.isGargoyleOnly then return false end
	if q.gargoyle == "only" and not idx.isGargoyleOnly then return false end
	if q.elf == "exclude" and idx.isElfOnly then return false end
	if q.elf == "only" and not idx.isElfOnly then return false end
	if q.noCursed and idx.isCursed then return false end
	if q.noAntique and idx.isAntique then return false end
	if q.noUnrepairable and idx.isUnrepairable then return false end
	if q.noBrittle and idx.isBrittle then return false end
	if q.unimbuedOnly and idx.isImbued then return false end
	if q.artifactOnly and not idx.isArtifact then return false end

	-- 3. Numerical Properties (AND)
	if type(q.props) == "table" then
		for pKey, minVal in pairs(q.props) do
			local req = tonumber(minVal) or 0
			if req > 0 then
				local got = tonumber(idx.propValues[pKey]) or 0
				if got < req then return false end
			end
		end
	end

	-- 4. Skills (AND) + UO Imbuing Same-Group Auto-Exclusion (O(1) prebuilt group table)
	if type(q.skills) == "table" and #q.skills > 0 then
		local exclSameGrp = (q.imbueGrpExcl ~= false)
		for i = 1, #q.skills do
			local sc = q.skills[i]
			if sc and sc.key then
				local req = tonumber(sc.minVal)
				if req == nil then req = 10 end
				if req > 0 then
					local got = tonumber(idx.skillValues[sc.key]) or 0
					if got < req then return false end
				end
				if exclSameGrp then
					local sd = CS.SKILL_MAP[sc.key]
					local grp = sd and sd.imbueGrp
					local peers = grp and CS.IMBUE_GRP_SKILLS[grp]
					if peers then
						for pIdx = 1, #peers do
							local pKey = peers[pIdx].key
							if pKey ~= sc.key and (tonumber(idx.skillValues[pKey]) or 0) > 0 then
								return false
							end
						end
					end
				end
			end
		end
	end

	-- 5. Slayers (AND)
	if type(q.slayers) == "table" then
		for sKey, enabled in pairs(q.slayers) do
			if enabled and not idx.slayers[sKey] then
				return false
			end
		end
	end

	-- 5b. Talisman Craft Bonus (BUG-392: 11 official craft skills, TID 1072394/1072395)
	local tcQ = q.talismanCraft
	if type(tcQ) == "table" and tcQ.skill and tcQ.skill ~= "" then
		local tcItem = idx.talismanCraft
		if not tcItem or type(tcItem.bySkill) ~= "table" then
			return false
		end
		local wantBonus = (tcQ.bonusOn == true)
		local wantHq    = (tcQ.hqOn == true)
		local minB      = math.max(1, math.min(30, tonumber(tcQ.bonusMin) or 1))
		local minH      = math.max(1, math.min(30, tonumber(tcQ.hqMin) or 1))
		local useOr     = (tcQ.mode == "or")

		local function EntryMatches(ent)
			if not ent then return false end
			local bVal = tonumber(ent.bonus) or 0
			local hVal = tonumber(ent.hq) or 0
			if wantBonus and wantHq then
				if useOr then
					return (bVal >= minB) or (hVal >= minH)
				else
					return (bVal >= minB) and (hVal >= minH)
				end
			elseif wantBonus then
				return bVal >= minB
			elseif wantHq then
				return hVal >= minH
			else
				return (bVal >= 1) or (hVal >= 1)
			end
		end

		if tcQ.skill == "any" then
			local matchedAny = false
			for _, ent in pairs(tcItem.bySkill) do
				if EntryMatches(ent) then
					matchedAny = true
					break
				end
			end
			if not matchedAny then return false end
		else
			if not EntryMatches(tcItem.bySkill[tcQ.skill]) then
				return false
			end
		end
	end

	-- 6. Keyword space-separated AND (handles ASCII space & fullwidth Japanese space)
	local kwRaw = TrimStr(q.keyword or "")
	if kwRaw ~= "" then
		local normalized = string.gsub(string.lower(kwRaw), "　", " ")
		for tok in string.gmatch(normalized, "%S+") do
			if not string.find(idx.fullTextLow, tok, 1, true) then
				return false
			end
		end
	end

	return true
end

-- Public slot evaluation called by ContainerManager (takes priority over ContainerFilter when active)
function CS.EvaluateSlot(containerId, objectId, itemInfo)
	if not CS.IsActiveForContainer(containerId) then
		return nil
	end
	objectId = tonumber(objectId) or 0
	if objectId == 0 then return nil end

	local CF = Artemis and Artemis.ContainerFilter
	if not CF or not CF.GetParsedItem then return nil end

	local parsed, isPending = CF.GetParsedItem(objectId, itemInfo, containerId, true)
	if isPending or not parsed then
		return {
			pending = true,
			matched = false,
			dimmed  = false,
		}
	end

	local idx = GetOrBuildIndex(parsed)
	if MatchesQuery(idx, CS.Query) then
		local now = NowSec()
		local isPulsing = (CS.PulseObjectId == objectId and now < (CS.PulseExpireAt or 0))
		if isPulsing and CS.PulsePhase then
			return {
				pending = false,
				matched = true,
				dimmed  = false,
				isSearchHit = true,
				r = 255, g = 242, b = 92,
				badgeW  = W("HIT"),
			}
		end
		return {
			pending = false,
			matched = true,
			dimmed  = false,
			isSearchHit = true,
			r = 34, g = 232, b = 196,
			badgeW  = W("HIT"),
		}
	end

	return {
		pending = false,
		matched = false,
		dimmed  = true,
		isSearchHit = false,
	}
end

-- Public single-object evaluation for Jewelry Box 50-slot overlay (shares ContainerFilter OPL cache)
function CS.EvaluateJewelryObject(objectId)
	if CS.ScopeMode ~= "jewelry" or not CS.HasActiveCriteria() then
		return nil
	end
	objectId = tonumber(objectId) or 0
	if objectId == 0 then return nil end

	local CF = Artemis and Artemis.ContainerFilter
	if not CF or not CF.GetParsedItem then return nil end

	local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
	local parsed, isPending = CF.GetParsedItem(objectId, oInfo, CS.JEWELRY_BOX_CID, true)
	if isPending or not parsed then
		return { pending = true, matched = false, dimmed = false }
	end
	if parsed.oplTimedOut then
		return { pending = false, timedOut = true, matched = false, dimmed = false }
	end

	local idx = GetOrBuildIndex(parsed)
	if MatchesQuery(idx, CS.Query) then
		return { pending = false, matched = true, dimmed = false }
	end
	return { pending = false, matched = false, dimmed = true }
end

function CS.GetHitCountForContainer(containerId)
	return tonumber(CS.HitCountByCid[tonumber(containerId) or 0]) or 0
end

function CS.GetSummaryTooltip(containerId, isEn)
	containerId = tonumber(containerId) or 0
	local active = CS.IsActiveForContainer(containerId)
	local cnt = CS.GetHitCountForContainer(containerId)
	if isEn then
		if active then
			return string.format("Container Search: ACTIVE (%d hit%s)", cnt, cnt == 1 and "" or "s"),
				"Left-click: Open Container Search\nRight-click: Clear search criteria immediately"
		end
		return "Container Search",
			"Left-click: Open Container Search for this container\nRight-click: Open Container Search"
	end
	if active then
		return string.format("コンテナ検索: 検索中（一致 %d件）", cnt),
			"・左クリック: コンテナ検索ウィンドウを開く\n・右クリック: 検索条件を即クリア（ルートフィルターへ復帰）"
	end
	return "コンテナ検索",
		"・左クリック: このコンテナを対象にコンテナ検索を開く\n・右クリック: コンテナ検索ウィンドウを開く"
end

----------------------------------------------------------------
-- 4. Container Scan, Hit List Rebuild & Focus Pulse
----------------------------------------------------------------
local function GetContainerDisplayName(cid)
	cid = tonumber(cid) or 0
	if cid == 0 then return "" end
	if ContainerWindow and ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(cid) then
		return IsEn() and "Backpack" or "バックパック"
	end
	if ContainerWindow and ContainerWindow.PlayerBank and ContainerWindow.PlayerBank == cid then
		return IsEn() and "Bank Box" or "銀行"
	end
	local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
	if cData and cData.containerName and cData.containerName ~= L"" then
		local nm = TrimStr(S(cData.containerName))
		if nm ~= "" then return nm end
	end
	local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[cid]
	if oInfo and oInfo.name and oInfo.name ~= L"" then
		local nm = TrimStr(S(oInfo.name))
		if nm ~= "" then return nm end
	end
	return (IsEn() and "Bag #" or "箱 #") .. tostring(cid % 10000)
end

local function CollectTargetContainers()
	local list = {}
	if not ContainerWindow or not ContainerWindow.OpenContainers then
		return list
	end
	if CS.ScopeMode == "all" then
		for cid, _ in pairs(ContainerWindow.OpenContainers) do
			if DoesWindowNameExist("ContainerWindow_" .. tostring(cid)) then
				list[#list + 1] = cid
			end
		end
		table.sort(list)
	else
		-- BUG-349: Never auto-fallback to another open container (e.g. player backpack)
		-- when the targeted container has been closed or is unset.
		local tid = tonumber(CS.TargetContainerId) or 0
		if tid > 0 and ContainerWindow.OpenContainers[tid] and DoesWindowNameExist("ContainerWindow_" .. tostring(tid)) then
			list[1] = tid
		end
	end
	return list
end

function CS.ReevaluateHits(refreshContainers)
	CS.Hits          = {}
	CS.HitCountByCid = {}
	CS.PendingCount  = 0
	CS.TimedOutCount = 0

	if not CS.HasActiveCriteria() then
		if refreshContainers and ContainerWindow and ContainerWindow.RefreshAllFilteredContainers then
			pcall(ContainerWindow.RefreshAllFilteredContainers)
		end
		if Artemis and Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.RefreshOverlay then
			pcall(Artemis.JewelryBoxFilter.RefreshOverlay)
		end
		if CS.RefreshWindowUI then CS.RefreshWindowUI() end
		return
	end

	local CF = Artemis and Artemis.ContainerFilter
	if not CF or not CF.GetParsedItem then return end

	local en = IsEn()

	if CS.ScopeMode == "jewelry" then
		local JBF = Artemis and Artemis.JewelryBoxFilter
		local jItems = (JBF and JBF.GetSearchItems and JBF.GetSearchItems()) or {}
		local jHits = 0
		for i = 1, #jItems do
			local ent = jItems[i]
			local oid = ent and tonumber(ent.objectId) or 0
			local pNum = (ent and tonumber(ent.pageNum)) or 1
			if oid > 0 then
				local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
				local parsed, isPending = CF.GetParsedItem(oid, oInfo, CS.JEWELRY_BOX_CID, true)
				if isPending or not parsed then
					CS.PendingCount = CS.PendingCount + 1
				else
					if parsed.oplTimedOut then
						CS.TimedOutCount = CS.TimedOutCount + 1
					end
					local idx = GetOrBuildIndex(parsed)
					if MatchesQuery(idx, CS.Query) then
						jHits = jHits + 1
						CS.Hits[#CS.Hits + 1] = {
							containerId   = CS.JEWELRY_BOX_CID,
							containerName = en and ("P" .. tostring(pNum)) or (tostring(pNum) .. "頁"),
							pageNum       = pNum,
							objectId      = oid,
							name          = idx.name ~= "" and idx.name or (oInfo and TrimStr(S(oInfo.name)) or ("#" .. tostring(oid))),
							summary       = en and idx.summaryEn or idx.summaryJp,
							slotKey       = idx.slotKey,
						}
					end
				end
			end
		end
		CS.HitCountByCid[CS.JEWELRY_BOX_CID] = jHits
	else
		local cids = CollectTargetContainers()
		for ci = 1, #cids do
			local cid = cids[ci]
			local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
			local cName = GetContainerDisplayName(cid)
			local cidHits = 0
			if cData and cData.ContainedItems then
				local maxK = math.max(tonumber(cData.numItems) or 0, #cData.ContainedItems)
				local seenOid = {}
				for k = 1, maxK do
					local ent = cData.ContainedItems[k]
					local oid = ent and tonumber(ent.objectId) or 0
					if oid > 0 and not seenOid[oid] then
						seenOid[oid] = true
						local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
						local parsed, isPending = CF.GetParsedItem(oid, oInfo, cid, true)
						if isPending or not parsed then
							CS.PendingCount = CS.PendingCount + 1
						else
							if parsed.oplTimedOut then
								CS.TimedOutCount = CS.TimedOutCount + 1
							end
							local idx = GetOrBuildIndex(parsed)
							if MatchesQuery(idx, CS.Query) then
								cidHits = cidHits + 1
								CS.Hits[#CS.Hits + 1] = {
									containerId   = cid,
									containerName = cName,
									objectId      = oid,
									name          = idx.name ~= "" and idx.name or (oInfo and TrimStr(S(oInfo.name)) or ("#" .. tostring(oid))),
									summary       = en and idx.summaryEn or idx.summaryJp,
									slotKey       = idx.slotKey,
								}
							end
						end
					end
				end
			end
			CS.HitCountByCid[cid] = cidHits
		end
	end

	local totalPages = math.max(1, math.ceil(#CS.Hits / CS.HIT_ROWS))
	if CS.HitPage > totalPages then CS.HitPage = totalPages end
	if CS.HitPage < 1 then CS.HitPage = 1 end

	if refreshContainers and ContainerWindow and ContainerWindow.RefreshAllFilteredContainers then
		pcall(ContainerWindow.RefreshAllFilteredContainers)
	end
	if Artemis and Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.RefreshOverlay then
		pcall(Artemis.JewelryBoxFilter.RefreshOverlay)
	end
	if CS.RefreshWindowUI then CS.RefreshWindowUI() end
end

function CS.OnOplArrived(cid)
	if not CS.HasActiveCriteria() then return end
	if CS.IsActiveForContainer(cid) then
		CS._DirtyRescan = true
		CS._RescanAfter = NowSec() + 0.06
	end
end

-- [BUG-321] Auto-rescan when hover/background OPL recovers a previously timed-out item inside active scope
function CS.OnItemOplRefreshed(objectId)
	objectId = tonumber(objectId) or 0
	if objectId == 0 then return end
	CS.EvictItemIndex(objectId)
	if not CS.HasActiveCriteria() then return end

	local matchedScope = false
	if CS.ScopeMode == "jewelry" then
		local JBF = Artemis and Artemis.JewelryBoxFilter
		local jItems = (JBF and JBF.GetSearchItems and JBF.GetSearchItems()) or {}
		for i = 1, #jItems do
			if jItems[i] and tonumber(jItems[i].objectId) == objectId then
				matchedScope = true
				break
			end
		end
	else
		local cids = CollectTargetContainers()
		for ci = 1, #cids do
			local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cids[ci]]
			if cData and cData.ContainedItems then
				local maxK = math.max(tonumber(cData.numItems) or 0, #cData.ContainedItems)
				for k = 1, maxK do
					local ent = cData.ContainedItems[k]
					if ent and tonumber(ent.objectId) == objectId then
						matchedScope = true
						break
					end
				end
			end
			if matchedScope then break end
		end
	end

	if matchedScope then
		CS._DirtyRescan = true
		CS._RefreshContainersOnRescan = true
		CS._RescanAfter = NowSec() + 0.05
	end
end

-- UTF-8 safe visual-width truncation (ASCII = 1 col, multibyte/full-width = 2 cols)
local function TruncateUtf8Cols(str, maxCols)
	str = tostring(str or "")
	if str == "" then return "" end
	local len = #str
	local cols = 0
	local i = 1
	local lastFitEnd = 0
	local ellFitEnd = 0
	local ellLimit = math.max(1, maxCols - 2)
	while i <= len do
		local b = string.byte(str, i)
		local charLen, w
		if b < 128 then
			charLen, w = 1, 1
		elseif b < 224 then
			charLen, w = 2, 2
		elseif b < 240 then
			charLen, w = 3, 2
		else
			charLen, w = 4, 2
		end
		local nextEnd = math.min(len, i + charLen - 1)
		cols = cols + w
		if cols <= ellLimit then
			ellFitEnd = nextEnd
		end
		if cols <= maxCols then
			lastFitEnd = nextEnd
		else
			if ellFitEnd > 0 then
				return string.sub(str, 1, ellFitEnd) .. ".."
			end
			return string.sub(str, 1, lastFitEnd) .. ".."
		end
		i = nextEnd + 1
	end
	return str
end

function CS.OnOplBatchDone(forceRescan)
	if not CS._DirtyRescan and not (forceRescan and CS.HasActiveCriteria() and (CS.PendingCount or 0) > 0) then
		return
	end
	CS._DirtyRescan = false
	CS._StallWatchAt = 0
	CS.ReevaluateHits(forceRescan == true)
	-- Refresh target container headers so hit-count badges update
	if ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.UpdateHeaderControls then
		for cid, _ in pairs(ContainerWindow.OpenContainers) do
			local winName = "ContainerWindow_" .. tostring(cid)
			if DoesWindowNameExist(winName) then
				local w, _ = WindowGetDimensions(winName)
				if w and w > 0 then
					pcall(ContainerWindow.UpdateHeaderControls, cid, w)
				end
			end
		end
	end
end

function CS.OnContainerClosed(containerId)
	containerId = tonumber(containerId) or 0
	if containerId == 0 then return end
	CS.HitCountByCid[containerId] = nil
	if CS.PulseContainerId == containerId then
		CS.PulseObjectId    = 0
		CS.PulseContainerId = 0
		CS.PulseExpireAt    = 0
	end
	local wasTarget = (CS.TargetContainerId == containerId)
	if wasTarget then
		CS.TargetContainerId = 0
	end

	-- BUG-349: When the targeted bag in "single" mode closes, never transfer the filter
	-- onto another open container (such as the player's backpack).
	if CS.ScopeMode == "single" then
		if wasTarget then
			local winOpen = DoesWindowNameExist(CS.WIN_NAME) and WindowGetShowing(CS.WIN_NAME)
			CS._DirtyRescan = false
			CS._StallWatchAt = 0
			if not winOpen and CS.HasActiveCriteria() then
				CS.ClearCriteria()
			else
				CS.Hits          = {}
				CS.HitCountByCid = {}
				CS.PendingCount  = 0
				CS.TimedOutCount = 0
				if CS.RefreshWindowUI then
					CS.RefreshWindowUI()
				end
			end
		end
		return
	end

	if CS.ScopeMode == "all" and CS.HasActiveCriteria() then
		CS.ReevaluateHits(false)
	end
end

function CS.FocusHitItem(containerId, objectId, pageNum)
	containerId = tonumber(containerId) or 0
	objectId    = tonumber(objectId) or 0
	if containerId == 0 or objectId == 0 then return end
	if containerId == CS.JEWELRY_BOX_CID then
		if Artemis and Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.JumpToPageAndPulse then
			Artemis.JewelryBoxFilter.JumpToPageAndPulse(tonumber(pageNum) or 1, objectId)
		end
		return
	end
	local winName = "ContainerWindow_" .. tostring(containerId)
	if DoesWindowNameExist(winName) then
		-- Raise container window cleanly to the front (ContainerWindow has no OnHidden close handler)
		WindowSetShowing(winName, false)
		WindowSetShowing(winName, true)
	end
	CS.PulseObjectId    = objectId
	CS.PulseContainerId = containerId
	CS.PulseExpireAt    = NowSec() + 1.50
	CS.PulsePhase       = true
	CS.PulseAccum       = 0
	if ContainerWindow and ContainerWindow.RefreshContainerFilterVisuals then
		pcall(ContainerWindow.RefreshContainerFilterVisuals, containerId)
	end
end

----------------------------------------------------------------
-- 5. Presets Persistence (Up to 6 Presets via Interface.SaveString)
----------------------------------------------------------------
local function SanitizeToken(str)
	str = tostring(str or "")
	str = string.gsub(str, "[\r\n|;,=]", " ")
	return TrimStr(str)
end

local function SerializePreset(p)
	local propsParts = {}
	for k, v in pairs(p.props or {}) do
		if (tonumber(v) or 0) > 0 then
			propsParts[#propsParts + 1] = tostring(k) .. ":" .. tostring(math.floor(tonumber(v) or 0))
		end
	end
	table.sort(propsParts)

	local skillParts = {}
	for i = 1, #(p.skills or {}) do
		local sc = p.skills[i]
		if sc and sc.key then
			skillParts[#skillParts + 1] = tostring(sc.key) .. "@" .. tostring(math.floor(tonumber(sc.minVal) or 1))
		end
	end

	local slayParts = {}
	for k, v in pairs(p.slayers or {}) do
		if v then slayParts[#slayParts + 1] = tostring(k) end
	end
	table.sort(slayParts)

	local flags = table.concat({
		p.noCursed and "1" or "0",
		p.noAntique and "1" or "0",
		p.noUnrepairable and "1" or "0",
		p.noBrittle and "1" or "0",
		p.unimbuedOnly and "1" or "0",
		p.artifactOnly and "1" or "0",
		(p.imbueGrpExcl == false) and "0" or "1",
	}, "")

	local tcStr = ""
	if type(p.talismanCraft) == "table" and p.talismanCraft.skill and p.talismanCraft.skill ~= "" then
		local tc = p.talismanCraft
		tcStr = table.concat({
			tostring(tc.skill),
			tc.bonusOn and "1" or "0",
			tostring(math.max(1, math.min(30, math.floor(tonumber(tc.bonusMin) or 20)))),
			tc.hqOn and "1" or "0",
			tostring(math.max(1, math.min(30, math.floor(tonumber(tc.hqMin) or 20)))),
			(tc.mode == "or") and "or" or "and",
		}, ",")
	end

	return table.concat({
		SanitizeToken(p.name),
		SanitizeToken(p.keyword),
		tostring(p.slot or "any"),
		tostring(p.gargoyle or "any"),
		tostring(p.elf or "any"),
		flags,
		table.concat(propsParts, ","),
		table.concat(skillParts, ","),
		table.concat(slayParts, ","),
		tcStr,
	}, "|")
end

local function DeserializePreset(line)
	if type(line) ~= "string" or line == "" then return nil end
	local f = {}
	local start = 1
	for i = 1, 10 do
		local pos = string.find(line, "|", start, true)
		if pos then
			f[i] = string.sub(line, start, pos - 1)
			start = pos + 1
		else
			f[i] = string.sub(line, start)
			start = #line + 1
		end
	end
	local name = TrimStr(f[1] or "")
	if name == "" then return nil end

	local fl = f[6] or "000000"
	local props = {}
	if f[7] and f[7] ~= "" then
		for item in string.gmatch(f[7], "[^,]+") do
			local pk, pv = string.match(item, "^([^:]+):(%d+)$")
			if pk and pv and CS.PROP_MAP[pk] then
				props[pk] = tonumber(pv)
			end
		end
	end
	local skills = {}
	if f[8] and f[8] ~= "" then
		for item in string.gmatch(f[8], "[^,]+") do
			local sk, sv = string.match(item, "^([^@]+)@(%d+)$")
			if sk and sv and CS.SKILL_MAP[sk] and #skills < CS.MAX_SKILL_COND then
				skills[#skills + 1] = { key = sk, minVal = tonumber(sv) }
			end
		end
	end
	local slayers = {}
	if f[9] and f[9] ~= "" then
		for item in string.gmatch(f[9], "[^,]+") do
			if CS.SLAYER_MAP[item] then
				slayers[item] = true
			end
		end
	end
	local talismanCraft = {
		skill    = nil,
		bonusOn  = true,
		bonusMin = 20,
		hqOn     = false,
		hqMin    = 20,
		mode     = "and",
	}
	if f[10] and f[10] ~= "" then
		local tSk, tBon, tBMin, tHon, tHMin, tMode = string.match(f[10], "^([^,]+),([01]),(%d+),([01]),(%d+),([a-z]+)$")
		if tSk and CS.TALISMAN_CRAFT_MAP[tSk] then
			talismanCraft.skill    = tSk
			talismanCraft.bonusOn  = (tBon == "1")
			talismanCraft.bonusMin = math.max(1, math.min(30, tonumber(tBMin) or 20))
			talismanCraft.hqOn     = (tHon == "1")
			talismanCraft.hqMin    = math.max(1, math.min(30, tonumber(tHMin) or 20))
			talismanCraft.mode     = (tMode == "or") and "or" or "and"
		end
	end

	return {
		name           = name,
		keyword        = f[2] or "",
		slot           = (f[3] and CS.SLOT_MAP[f[3]]) and f[3] or "any",
		gargoyle       = (f[4] == "exclude" or f[4] == "only") and f[4] or "any",
		elf            = (f[5] == "exclude" or f[5] == "only") and f[5] or "any",
		noCursed       = string.sub(fl, 1, 1) == "1",
		noAntique      = string.sub(fl, 2, 2) == "1",
		noUnrepairable = string.sub(fl, 3, 3) == "1",
		noBrittle      = string.sub(fl, 4, 4) == "1",
		unimbuedOnly   = string.sub(fl, 5, 5) == "1",
		artifactOnly   = string.sub(fl, 6, 6) == "1",
		imbueGrpExcl   = string.sub(fl, 7, 7) ~= "0",
		props          = props,
		skills         = skills,
		slayers        = slayers,
		talismanCraft  = talismanCraft,
	}
end

function CS.SavePresets()
	if not Interface or not Interface.SaveString then return end
	local rows = {}
	for i = 1, math.min(CS.MAX_PRESETS, #CS.Presets) do
		rows[#rows + 1] = SerializePreset(CS.Presets[i])
	end
	Interface.SaveString("Artemis_ContainerSearch_Presets_v1", table.concat(rows, ";"))
end

function CS.LoadPresets()
	CS.Presets = {}
	if not Interface or not Interface.LoadString then return end
	local raw = Interface.LoadString("Artemis_ContainerSearch_Presets_v1", "")
	if type(raw) ~= "string" or raw == "" then return end
	for rec in string.gmatch(raw, "[^;]+") do
		if #CS.Presets >= CS.MAX_PRESETS then break end
		local p = DeserializePreset(rec)
		if p then
			CS.Presets[#CS.Presets + 1] = p
		end
	end
end

local function BuildAutoPresetName(q)
	local en = IsEn()
	local parts = {}
	if q.slot and q.slot ~= "any" and CS.SLOT_MAP[q.slot] then
		parts[#parts + 1] = en and CS.SLOT_MAP[q.slot].en or CS.SLOT_MAP[q.slot].jp
	end
	if TrimStr(q.keyword or "") ~= "" then
		parts[#parts + 1] = TrimStr(q.keyword)
	end
	for i = 1, #CS.PROPS_DEF do
		local pd = CS.PROPS_DEF[i]
		local v = q.props and q.props[pd.key]
		if v and v > 0 then
			parts[#parts + 1] = (en and pd.chipEn or pd.chipJp) .. tostring(v)
			if #parts >= 3 then break end
		end
	end
	if #parts < 3 and q.skills and #q.skills > 0 then
		local sd = CS.SKILL_MAP[q.skills[1].key]
		if sd then
			parts[#parts + 1] = (en and sd.en or sd.jp) .. tostring(q.skills[1].minVal or 10)
		end
	end
	if #parts < 3 and q.slayers then
		for k, v in pairs(q.slayers) do
			if v and CS.SLAYER_MAP[k] then
				parts[#parts + 1] = en and CS.SLAYER_MAP[k].en or CS.SLAYER_MAP[k].jp
				break
			end
		end
	end
	if #parts < 3 and type(q.talismanCraft) == "table" and q.talismanCraft.skill and CS.TALISMAN_CRAFT_MAP[q.talismanCraft.skill] then
		local tc = q.talismanCraft
		local cd = CS.TALISMAN_CRAFT_MAP[tc.skill]
		local nm = en and cd.shortEn or cd.shortJp
		if tc.bonusOn and tc.hqOn then
			parts[#parts + 1] = nm .. "B" .. tostring(tc.bonusMin or 20) .. "/HQ" .. tostring(tc.hqMin or 20)
		elseif tc.bonusOn then
			parts[#parts + 1] = nm .. "B" .. tostring(tc.bonusMin or 20)
		elseif tc.hqOn then
			parts[#parts + 1] = nm .. "HQ" .. tostring(tc.hqMin or 20)
		else
			parts[#parts + 1] = nm
		end
	end
	if #parts == 0 then
		return (en and "Preset " or "条件") .. tostring(#CS.Presets + 1)
	end
	local s = table.concat(parts, " ")
	if #s > 24 then s = string.sub(s, 1, 24) end
	return s
end

function CS.SaveCurrentAsPreset()
	if not CS.HasActiveCriteria() then
		NotifyToast("保存する検索条件が設定されていません。", "Set at least one search filter before saving a preset.")
		return false
	end
	local q = CS.Query
	local name = BuildAutoPresetName(q)
	local copyProps = {}
	for k, v in pairs(q.props or {}) do copyProps[k] = v end
	local copySkills = {}
	for i = 1, #(q.skills or {}) do
		copySkills[i] = { key = q.skills[i].key, minVal = q.skills[i].minVal }
	end
	local copySlayers = {}
	for k, v in pairs(q.slayers or {}) do copySlayers[k] = v end
	local srcTc = type(q.talismanCraft) == "table" and q.talismanCraft or {}
	local copyTc = {
		skill    = srcTc.skill,
		bonusOn  = srcTc.bonusOn == true,
		bonusMin = tonumber(srcTc.bonusMin) or 20,
		hqOn     = srcTc.hqOn == true,
		hqMin    = tonumber(srcTc.hqMin) or 20,
		mode     = (srcTc.mode == "or") and "or" or "and",
	}

	local entry = {
		name           = name,
		keyword        = q.keyword or "",
		slot           = q.slot or "any",
		gargoyle       = q.gargoyle or "any",
		elf            = q.elf or "any",
		noCursed       = q.noCursed == true,
		noAntique      = q.noAntique == true,
		noUnrepairable = q.noUnrepairable == true,
		noBrittle      = q.noBrittle == true,
		unimbuedOnly   = q.unimbuedOnly == true,
		artifactOnly   = q.artifactOnly == true,
		imbueGrpExcl   = q.imbueGrpExcl ~= false,
		props          = copyProps,
		skills         = copySkills,
		slayers        = copySlayers,
		talismanCraft  = copyTc,
	}

	-- Overwrite if same name exists
	for i = 1, #CS.Presets do
		if CS.Presets[i].name == name then
			CS.Presets[i] = entry
			CS.SavePresets()
			if CS.RefreshWindowUI then CS.RefreshWindowUI() end
			NotifyToast("プリセット「" .. name .. "」を上書き保存しました。", "Updated preset: " .. name)
			return true
		end
	end

	if #CS.Presets >= CS.MAX_PRESETS then
		NotifyToast("プリセット上限（" .. tostring(CS.MAX_PRESETS) .. "件）です。不要なプリセットを右クリックで削除してください。",
			"Preset limit (" .. tostring(CS.MAX_PRESETS) .. ") reached. Right-click a preset to delete it.")
		return false
	end
	CS.Presets[#CS.Presets + 1] = entry
	CS.SavePresets()
	if CS.RefreshWindowUI then CS.RefreshWindowUI() end
	NotifyToast("プリセット「" .. name .. "」を保存しました。", "Saved preset: " .. name)
	return true
end

function CS.ApplyPreset(idx)
	local p = CS.Presets[idx]
	if not p then return end
	local copyProps = {}
	for k, v in pairs(p.props or {}) do copyProps[k] = v end
	local copySkills = {}
	for i = 1, #(p.skills or {}) do
		copySkills[i] = { key = p.skills[i].key, minVal = p.skills[i].minVal }
	end
	local copySlayers = {}
	for k, v in pairs(p.slayers or {}) do copySlayers[k] = v end
	local pTc = type(p.talismanCraft) == "table" and p.talismanCraft or {}
	local copyTc = {
		skill    = pTc.skill,
		bonusOn  = (pTc.bonusOn == nil) and true or (pTc.bonusOn == true),
		bonusMin = tonumber(pTc.bonusMin) or 20,
		hqOn     = pTc.hqOn == true,
		hqMin    = tonumber(pTc.hqMin) or 20,
		mode     = (pTc.mode == "or") and "or" or "and",
	}

	CS.Query = {
		keyword        = p.keyword or "",
		slot           = p.slot or "any",
		gargoyle       = p.gargoyle or "any",
		elf            = p.elf or "any",
		noCursed       = p.noCursed == true,
		noAntique      = p.noAntique == true,
		noUnrepairable = p.noUnrepairable == true,
		noBrittle      = p.noBrittle == true,
		unimbuedOnly   = p.unimbuedOnly == true,
		artifactOnly   = p.artifactOnly == true,
		imbueGrpExcl   = p.imbueGrpExcl ~= false,
		props          = copyProps,
		skills         = copySkills,
		slayers        = copySlayers,
		talismanCraft  = copyTc,
	}
	CS._LastPolledKw = CS.Query.keyword
	if CS.UIControls and CS.UIControls.edtKw and Artemis.UI and Artemis.UI.SetEditBoxText then
		Artemis.UI.SetEditBoxText(CS.UIControls.edtKw, CS.Query.keyword)
	end
	CS.HitPage = 1
	CS.ReevaluateHits(true)
end

function CS.DeletePreset(idx)
	local p = CS.Presets[idx]
	if not p then return end
	local nm = p.name or ""
	table.remove(CS.Presets, idx)
	CS.SavePresets()
	if CS.RefreshWindowUI then CS.RefreshWindowUI() end
	NotifyToast("プリセット「" .. nm .. "」を削除しました。", "Deleted preset: " .. nm)
end

function CS.ClearCriteria()
	CS.Query         = NewEmptyQuery()
	CS._LastPolledKw = ""
	CS._KwDebounceAt = 0
	CS.HitPage       = 1
	CS.PulseObjectId = 0
	CS.PulseExpireAt = 0
	if CS.UIControls and CS.UIControls.edtKw and Artemis.UI and Artemis.UI.SetEditBoxText then
		Artemis.UI.SetEditBoxText(CS.UIControls.edtKw, "")
	end
	CS.ReevaluateHits(true)
end

----------------------------------------------------------------
-- 6. Modern Flat UI (660 x 672, All 7 Themes & JP/EN)
----------------------------------------------------------------
local function BuildActiveChipList()
	local q = CS.Query
	local en = IsEn()
	local list = {}

	local kw = TrimStr(q.keyword or "")
	if kw ~= "" then
		list[#list + 1] = {
			label = "\"" .. (#kw > 12 and (string.sub(kw, 1, 10) .. "..") or kw) .. "\" ×",
			remove = function()
				q.keyword = ""
				CS._LastPolledKw = ""
				if CS.UIControls and CS.UIControls.edtKw and Artemis.UI then
					Artemis.UI.SetEditBoxText(CS.UIControls.edtKw, "")
				end
			end,
		}
	end
	if q.slot and q.slot ~= "any" and CS.SLOT_MAP[q.slot] then
		local sd = CS.SLOT_MAP[q.slot]
		list[#list + 1] = {
			label  = (en and sd.en or sd.jp) .. " ×",
			remove = function() q.slot = "any" end,
		}
	end
	if q.gargoyle == "exclude" then
		list[#list + 1] = { label = (en and "No Garg" or "ガゴ除外") .. " ×", remove = function() q.gargoyle = "any" end }
	elseif q.gargoyle == "only" then
		list[#list + 1] = { label = (en and "Garg Only" or "ガゴ専用") .. " ×", remove = function() q.gargoyle = "any" end }
	end
	if q.elf == "exclude" then
		list[#list + 1] = { label = (en and "No Elf" or "エルフ除外") .. " ×", remove = function() q.elf = "any" end }
	elseif q.elf == "only" then
		list[#list + 1] = { label = (en and "Elf Only" or "エルフ専用") .. " ×", remove = function() q.elf = "any" end }
	end
	if q.noCursed then list[#list + 1] = { label = (en and "No Cursed" or "カース除外") .. " ×", remove = function() q.noCursed = false end } end
	if q.noAntique then list[#list + 1] = { label = (en and "No Antique" or "短命除外") .. " ×", remove = function() q.noAntique = false end } end
	if q.noUnrepairable then list[#list + 1] = { label = (en and "No Unrep" or "修理不可除") .. " ×", remove = function() q.noUnrepairable = false end } end
	if q.noBrittle then list[#list + 1] = { label = (en and "No Brittle" or "補強不可除") .. " ×", remove = function() q.noBrittle = false end } end
	if q.unimbuedOnly then list[#list + 1] = { label = (en and "Unimbued" or "未錬成のみ") .. " ×", remove = function() q.unimbuedOnly = false end } end
	if q.artifactOnly then list[#list + 1] = { label = (en and "AF/Leg" or "AF・伝説級") .. " ×", remove = function() q.artifactOnly = false end } end

	for i = 1, #CS.PROPS_DEF do
		local pd = CS.PROPS_DEF[i]
		local v = q.props and q.props[pd.key]
		if v and v > 0 then
			list[#list + 1] = {
				label  = (en and pd.chipEn or pd.chipJp) .. ">=" .. tostring(v) .. " ×",
				remove = function() q.props[pd.key] = nil end,
			}
		end
	end
	for i = 1, #(q.skills or {}) do
		local sc = q.skills[i]
		local sd = sc and CS.SKILL_MAP[sc.key]
		if sd then
			local idxCap = i
			local mv = tonumber(sc.minVal)
			if mv == nil then mv = 10 end
			local chipTxt
			if mv <= 0 and sd.imbueGrp and q.imbueGrpExcl ~= false then
				chipTxt = (en and sd.en or sd.jp) .. "(G" .. tostring(sd.imbueGrp) .. (en and "Ex)" or "除)") .. " ×"
			else
				chipTxt = (en and sd.en or sd.jp) .. "+" .. tostring(mv) .. " ×"
			end
			list[#list + 1] = {
				label  = chipTxt,
				remove = function() table.remove(q.skills, idxCap) end,
			}
		end
	end
	for i = 1, #CS.SLAYERS_DEF do
		local sd = CS.SLAYERS_DEF[i]
		if q.slayers and q.slayers[sd.key] then
			list[#list + 1] = {
				label  = (en and sd.en or sd.jp) .. " ×",
				remove = function() q.slayers[sd.key] = nil end,
			}
		end
	end
	if type(q.talismanCraft) == "table" and q.talismanCraft.skill and CS.TALISMAN_CRAFT_MAP[q.talismanCraft.skill] then
		local tc = q.talismanCraft
		local cd = CS.TALISMAN_CRAFT_MAP[tc.skill]
		local nm = en and cd.shortEn or cd.shortJp
		local condTxt
		if tc.bonusOn and tc.hqOn then
			local sep = (tc.mode == "or") and "|" or "&"
			condTxt = nm .. " B" .. tostring(tc.bonusMin or 20) .. sep .. "HQ" .. tostring(tc.hqMin or 20)
		elseif tc.bonusOn then
			condTxt = nm .. " B>=" .. tostring(tc.bonusMin or 20) .. "%"
		elseif tc.hqOn then
			condTxt = nm .. " HQ>=" .. tostring(tc.hqMin or 20) .. "%"
		else
			condTxt = nm .. (en and " Craft" or " 生産")
		end
		list[#list + 1] = {
			label  = condTxt .. " ×",
			remove = function() q.talismanCraft.skill = nil end,
		}
	end
	return list
end

local function GetSkillsForCat(catId)
	local res = {}
	for i = 1, #CS.SKILLS_DEF do
		if CS.SKILLS_DEF[i].cat == catId then
			res[#res + 1] = CS.SKILLS_DEF[i]
		end
	end
	return res
end

local function FindSkillInQuery(skKey)
	for i = 1, #(CS.Query.skills or {}) do
		if CS.Query.skills[i].key == skKey then
			return i
		end
	end
	return nil
end

local function FindSkillGroupInQuery(grp, excludeKey)
	if not grp then return nil, nil end
	for i = 1, #(CS.Query.skills or {}) do
		local sc = CS.Query.skills[i]
		if sc and sc.key ~= excludeKey then
			local sd = CS.SKILL_MAP[sc.key]
			if sd and sd.imbueGrp == grp then
				return i, sd
			end
		end
	end
	return nil, nil
end

local function EnsureSearchWindow()
	local UI = Artemis and Artemis.UI
	if not UI then return false end
	local win = CS.WIN_NAME
	if DoesWindowNameExist(win) and CS.UIControls then return true end

	local W_WIN = 660
	local H_WIN = 672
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
	CS.UIControls = ui
	ui.tab1Elems = {}
	ui.tab2Elems = {}
	ui.tab3Elems = {}
	ui.tab4Elems = {}

	local function regTab(tIdx, name)
		if tIdx == 1 then ui.tab1Elems[#ui.tab1Elems + 1] = name
		elseif tIdx == 2 then ui.tab2Elems[#ui.tab2Elems + 1] = name
		elseif tIdx == 3 then ui.tab3Elems[#ui.tab3Elems + 1] = name
		elseif tIdx == 4 then ui.tab4Elems[#ui.tab4Elems + 1] = name end
		return name
	end

	-- ============================================================
	-- Header Row (y = 8..34)
	-- ============================================================
	ui.lblTitle = UI.CreateLabel(win, win .. "Title", {
		x = 14, y = 10, width = 128, height = 22,
		font = "UO_DefaultText", fontScale = 0.84,
		color = { r = 248, g = 232, b = 178 },
		text = "コンテナ検索",
	})
	ui.btnScope = UI.CreateButton(win, win .. "BtnScope", {
		x = 146, y = 8, width = 204, height = 24,
		text = "範囲: この箱のみ", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.74,
		tooltip = "検索対象を「この箱のみ」と「開いている全コンテナ横断」で切り替えます",
		onClick = function()
			local jbfOpen = (Artemis and Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.IsOpen and Artemis.JewelryBoxFilter.IsOpen()) == true
			if CS.ScopeMode == "single" then
				CS.ScopeMode = "all"
			elseif CS.ScopeMode == "all" then
				CS.ScopeMode = jbfOpen and "jewelry" or "single"
			else
				CS.ScopeMode = "single"
			end
			CS.HitPage = 1
			CS.ReevaluateHits(true)
		end,
	})
	ui.lblStatus = UI.CreateLabel(win, win .. "Status", {
		x = 356, y = 11, width = 158, height = 20,
		font = "UO_DefaultText", fontScale = 0.78,
		color = { r = 110, g = 232, b = 204 },
		text = "一致: 0件",
	})
	ui.btnClear = UI.CreateButton(win, win .. "BtnClear", {
		x = 520, y = 8, width = 96, height = 24,
		text = "条件クリア", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.76,
		tooltip = "すべての検索条件をクリアし、元のルートフィルター表示へ戻します",
		onClick = function() CS.ClearCriteria() end,
	})
	ui.btnClose = UI.CreateButton(win, win .. "BtnClose", {
		x = W_WIN - 34, y = 8, width = 24, height = 24,
		text = "X", style = "danger", noStripe = true,
		tooltip = "コンテナ検索ウィンドウを閉じます（設定中の検索条件は維持されます）",
		onClick = function() CS.CloseWindow() end,
	})

	-- ============================================================
	-- Card 1: Keyword & Presets (y = 38..122)
	-- ============================================================
	UI.CreateCard(win, win .. "CardTop", {
		x = 12, y = 38, width = 636, height = 84, noStripe = true,
	})
	ui.lblKw = UI.CreateLabel(win, win .. "LblKw", {
		x = 22, y = 49, width = 78, height = 18,
		font = "UO_DefaultText", fontScale = 0.78,
		text = "キーワード:",
	})
	ui.edtKw = UI.CreateEditBox(win, win .. "EdtKw", {
		x = 102, y = 46, width = 310, height = 24, text = "",
		template = "ArtemisCrispEditBoxTemplate", font = "UO_Chat_UMEGOTHIC_13pt",
		onEnter = function(txt)
			CS.Query.keyword = TrimStr(txt or "")
			CS._LastPolledKw = CS.Query.keyword
			CS._KwDebounceAt = 0
			CS.HitPage = 1
			if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ClearTimedOutCache then
				Artemis.ContainerFilter.ClearTimedOutCache()
			end
			CS.ReevaluateHits(true)
		end,
	})
	ui.btnSearchNow = UI.CreateButton(win, win .. "BtnSearch", {
		x = 418, y = 46, width = 54, height = 24,
		text = "検索", style = "primary", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.76,
		tooltip = "入力したキーワードと条件で即座に検索を実行します（未取得アイテムがあれば強制再読込）",
		onClick = function()
			if ui.edtKw then
				CS.Query.keyword = TrimStr(S(UI.GetEditBoxText(ui.edtKw)))
				CS._LastPolledKw = CS.Query.keyword
				CS._KwDebounceAt = 0
			end
			CS.HitPage = 1
			if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ClearTimedOutCache then
				Artemis.ContainerFilter.ClearTimedOutCache()
			end
			CS.ReevaluateHits(true)
		end,
	})
	ui.btnSavePreset = UI.CreateButton(win, win .. "BtnSavePreset", {
		x = 478, y = 46, width = 158, height = 24,
		text = "+ プリセット保存", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.76,
		tooltip = "現在の検索条件をプリセットとして永続保存します（最大6件）",
		onClick = function() CS.SaveCurrentAsPreset() end,
	})

	ui.lblPreset = UI.CreateLabel(win, win .. "LblPreset", {
		x = 22, y = 79, width = 78, height = 18,
		font = "UO_DefaultText", fontScale = 0.78,
		text = "プリセット:",
	})
	ui.presetBtns = {}
	for i = 1, CS.MAX_PRESETS do
		local pIdx = i
		ui.presetBtns[i] = UI.CreateButton(win, win .. "Preset" .. i, {
			x = 102 + (i - 1) * 90, y = 76, width = 86, height = 22,
			text = "", style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.72,
			tooltip = "左クリック: このプリセットを適用 / 右クリック: 削除",
			onClick  = function() CS.ApplyPreset(pIdx) end,
			onRClick = function() CS.DeletePreset(pIdx) end,
		})
		WindowSetShowing(ui.presetBtns[i], false)
	end
	ui.lblPresetEmpty = UI.CreateLabel(win, win .. "PresetEmpty", {
		x = 104, y = 79, width = 530, height = 18,
		font = "UO_DefaultText", fontScale = 0.74,
		color = { r = 148, g = 160, b = 178 },
		text = "（未登録 — 条件を選んで「+ プリセット保存」でワンクリック呼出）",
	})

	-- ============================================================
	-- Active Criteria Chips Strip (y = 126..156)
	-- ============================================================
	UI.CreateCard(win, win .. "CardChips", {
		x = 12, y = 126, width = 636, height = 30, noStripe = true,
	})
	ui.activeChips = {}
	ui._activeChipHandlers = {}
	for i = 1, CS.MAX_ACTIVE_CHIPS do
		local cIdx = i
		ui.activeChips[i] = UI.CreateButton(win, win .. "ActChip" .. i, {
			x = 18 + (i - 1) * 102, y = 130, width = 98, height = 22,
			text = "", style = "primary", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.72,
			tooltip = "クリックでこの条件を個別解除します",
			onClick = function()
				local fn = ui._activeChipHandlers[cIdx]
				if fn then
					fn()
					CS.HitPage = 1
					CS.ReevaluateHits(true)
				end
			end,
		})
		WindowSetShowing(ui.activeChips[i], false)
	end
	ui.lblChipEmpty = UI.CreateLabel(win, win .. "ChipEmpty", {
		x = 22, y = 132, width = 616, height = 18,
		font = "UO_DefaultText", fontScale = 0.74,
		color = { r = 148, g = 160, b = 178 },
		text = "条件未設定（キーワード入力または下のタブから条件を選択してください）",
	})

	-- ============================================================
	-- Tab Bar (y = 160..186, 4 Tabs aligned to CardBody 636px)
	-- ============================================================
	local tabDefs = {
		{ id = 1, jp = "① 基本・部位",     tip = "装備部位・種族制限・地雷除外・レア条件を設定します" },
		{ id = 2, jp = "② 装備プロパ",     tip = "FC / CR / LMC / 抵抗など27項目の下限値を AND 指定します" },
		{ id = 3, jp = "③ スキル・特効",   tip = "スキルボーナス（全58種・最大3件 AND）と特効（Slayer）を指定します" },
		{ id = 4, jp = "④ タリスマン生産", tip = "生産系タリスマン11種の「作成成功率」「高品質ボーナス」を％指定で絞り込みます" },
	}
	ui.tabBtns = {}
	for i = 1, 4 do
		local td = tabDefs[i]
		ui.tabBtns[i] = UI.CreateButton(win, win .. "Tab" .. i, {
			x = 12 + (i - 1) * 160, y = 160, width = 156, height = 26,
			text = td.jp, style = (i == 1) and "primary" or "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.75,
			tooltip = td.tip,
			onClick = function()
				CS.ActiveTab = td.id
				CS.RefreshWindowUI()
			end,
		})
	end

	-- ============================================================
	-- Card 2: Tab Content Area (y = 190..466, height = 276)
	-- ============================================================
	UI.CreateCard(win, win .. "CardBody", {
		x = 12, y = 190, width = 636, height = 276, noStripe = true,
	})

	-- --- Tab 1: Slots & Excludes ---
	ui.lblSlotSec = regTab(1, UI.CreateLabel(win, win .. "LblSlotSec", {
		x = 22, y = 198, width = 610, height = 18,
		font = "UO_DefaultText", fontScale = 0.80,
		color = { r = 135, g = 212, b = 255 },
		text = "装備部位（1つ選択・再クリックで解除）",
	}))
	ui.slotBtns = {}
	for i = 1, #CS.SLOTS_DEF do
		local sd = CS.SLOTS_DEF[i]
		local col = (i - 1) % 5
		local row = math.floor((i - 1) / 5)
		ui.slotBtns[sd.key] = regTab(1, UI.CreateButton(win, win .. "Slot_" .. sd.key, {
			x = 22 + col * 124, y = 220 + row * 28, width = 118, height = 24,
			text = sd.jp, style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.76,
			tooltip = "装備部位を絞り込みます（クリックで切替）",
			onClick = function()
				if CS.Query.slot == sd.key and sd.key ~= "any" then
					CS.Query.slot = "any"
				else
					CS.Query.slot = sd.key
				end
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end,
		}))
	end

	ui.lblExSec = regTab(1, UI.CreateLabel(win, win .. "LblExSec", {
		x = 22, y = 314, width = 610, height = 18,
		font = "UO_DefaultText", fontScale = 0.80,
		color = { r = 135, g = 212, b = 255 },
		text = "種族・地雷除外・レア条件",
	}))

	local function Cycle3State(cur)
		if cur == "any" then return "exclude"
		elseif cur == "exclude" then return "only"
		else return "any" end
	end

	local exclDefs = {
		{ key = "gargoyle",       tip = "ガーゴイル専用装備の扱い（すべて → 除外 → 専用）を切替えます",
		  onClick = function() CS.Query.gargoyle = Cycle3State(CS.Query.gargoyle) end },
		{ key = "elf",            tip = "エルフ専用装備の扱い（すべて → 除外 → 専用）を切替えます",
		  onClick = function() CS.Query.elf = Cycle3State(CS.Query.elf) end },
		{ key = "noCursed",       tip = "呪い（Cursed）アイテムを検索結果から除外します",
		  onClick = function() CS.Query.noCursed = not CS.Query.noCursed end },
		{ key = "noAntique",      tip = "短命（Antique）アイテムを検索結果から除外します",
		  onClick = function() CS.Query.noAntique = not CS.Query.noAntique end },
		{ key = "noUnrepairable", tip = "修理不可（Cannot be repaired）アイテムを除外します",
		  onClick = function() CS.Query.noUnrepairable = not CS.Query.noUnrepairable end },
		{ key = "noBrittle",      tip = "補強不可（Brittle）アイテムを除外します",
		  onClick = function() CS.Query.noBrittle = not CS.Query.noBrittle end },
		{ key = "unimbuedOnly",   tip = "錬成済み（Imbued）を除き、未錬成アイテムのみ表示します",
		  onClick = function() CS.Query.unimbuedOnly = not CS.Query.unimbuedOnly end },
		{ key = "artifactOnly",   tip = "アーティファクト・伝説級・神話級のみ表示します",
		  onClick = function() CS.Query.artifactOnly = not CS.Query.artifactOnly end },
	}
	ui.exclBtns = {}
	for i = 1, #exclDefs do
		local ed = exclDefs[i]
		local col = (i - 1) % 4
		local row = math.floor((i - 1) / 4)
		ui.exclBtns[ed.key] = regTab(1, UI.CreateButton(win, win .. "Excl_" .. ed.key, {
			x = 22 + col * 154, y = 338 + row * 32, width = 148, height = 26,
			text = "", style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.76,
			tooltip = ed.tip,
			onClick = function()
				ed.onClick()
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end,
		}))
	end

	ui.lblTab1Note = regTab(1, UI.CreateLabel(win, win .. "Tab1Note", {
		x = 22, y = 414, width = 612, height = 38,
		font = "UO_DefaultText", fontScale = 0.74,
		color = { r = 132, g = 218, b = 178 },
		text = "※ すべての条件は AND 判定です。検索条件が有効な間はルートフィルターより優先され、条件クリアで即座に元の表示へ復帰します。",
	}))

	-- --- Tab 2: 27 Numerical Properties (9 rows x 3 cols) ---
	ui.propCtrls = {}
	for i = 1, #CS.PROPS_DEF do
		local pd = CS.PROPS_DEF[i]
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		local bx = 22 + col * 206
		local by = 200 + row * 28
		local btnMain = regTab(2, UI.CreateButton(win, win .. "Prop_" .. pd.key, {
			x = bx, y = by, width = 152, height = 24,
			text = pd.jp, style = "default", noStripe = true, align = "left", labelX = 8,
			font = "UO_DefaultText", fontScale = 0.74,
			tooltip = "クリックでこのプロパティ条件を ON / OFF 切替します",
			onClick = function()
				if CS.Query.props[pd.key] then
					CS.Query.props[pd.key] = nil
				else
					CS.Query.props[pd.key] = pd.def
				end
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end,
		}))
		local btnMinus = regTab(2, UI.CreateButton(win, win .. "PropM_" .. pd.key, {
			x = bx + 154, y = by, width = 22, height = 24,
			text = "-", style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.78,
			tooltip = "最小値を下げます（最小未満で解除）",
			onClick = function()
				local cur = CS.Query.props[pd.key]
				if not cur then return end
				local nxt = cur - pd.step
				if nxt < pd.min then
					CS.Query.props[pd.key] = nil
				else
					CS.Query.props[pd.key] = nxt
				end
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end,
		}))
		local btnPlus = regTab(2, UI.CreateButton(win, win .. "PropP_" .. pd.key, {
			x = bx + 178, y = by, width = 22, height = 24,
			text = "+", style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.78,
			tooltip = "最小値を上げます（未選択時は既定値で ON）",
			onClick = function()
				local cur = CS.Query.props[pd.key]
				if not cur then
					CS.Query.props[pd.key] = pd.def
				else
					CS.Query.props[pd.key] = math.min(pd.max, cur + pd.step)
				end
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end,
		}))
		ui.propCtrls[pd.key] = { main = btnMain, minus = btnMinus, plus = btnPlus }
	end

	-- --- Tab 3: Skills (max 3 AND, 6 Official Scroll Book Categories + Imbuing Group Auto-Exclude) & 12 Slayers ---
	ui.lblSkSec = regTab(3, UI.CreateLabel(win, win .. "LblSkSec", {
		x = 22, y = 193, width = 220, height = 18,
		font = "UO_DefaultText", fontScale = 0.78,
		color = { r = 135, g = 212, b = 255 },
		text = "スキル条件（最大3件 AND）",
	}))
	ui.btnImbueGrpExcl = regTab(3, UI.CreateButton(win, win .. "BtnImbueGrpExcl", {
		x = 414, y = 191, width = 224, height = 21,
		text = "✓ 錬成同グループ自動除外: ON", style = "primary", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.72,
		tooltip = "ON時：同じ錬成グループ(G1〜G5)のスキル同時選択を自動入替で防止し、検索結果からも同グループの別スキルが付いた装備を自動除外します（下限を0にすると錬成ベース探し用「同グループ除外のみ」も可能）",
		onClick = function()
			local nextOn = not (CS.Query.imbueGrpExcl ~= false)
			CS.Query.imbueGrpExcl = nextOn
			if nextOn then
				-- Deduplicate any existing same-group skills in query (keep earliest per group)
				local seenGrp = {}
				local removed = 0
				local i = 1
				while i <= #(CS.Query.skills or {}) do
					local sd = CS.SKILL_MAP[CS.Query.skills[i].key]
					local g = sd and sd.imbueGrp
					if g and seenGrp[g] then
						table.remove(CS.Query.skills, i)
						removed = removed + 1
					else
						if g then seenGrp[g] = true end
						i = i + 1
					end
				end
				if removed > 0 then
					NotifyToast("同じ錬成グループの重複スキル " .. tostring(removed) .. "件を自動解除しました。",
						"Auto-removed " .. tostring(removed) .. " duplicate Imbuing group skill(s).")
				end
			else
				-- Clamp minVal 0 back to 1 when same-group exclusion is turned OFF
				for i = 1, #(CS.Query.skills or {}) do
					if (tonumber(CS.Query.skills[i].minVal) or 0) <= 0 then
						CS.Query.skills[i].minVal = 1
					end
				end
			end
			CS.HitPage = 1
			CS.ReevaluateHits(true)
		end,
	}))

	-- 7 Official Scroll Book skill category buttons (full width: 22..634, 84px each, gap 4px)
	ui.skCatBtns = {}
	for i = 1, #CS.SKILL_CATS do
		local sc = CS.SKILL_CATS[i]
		ui.skCatBtns[i] = regTab(3, UI.CreateButton(win, win .. "SkCat" .. i, {
			x = 22 + (i - 1) * 88, y = 215, width = 84, height = 22,
			text = sc.jp, style = (i == 1) and "primary" or "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.74,
			tooltip = "UO公式スクロールブック準拠の全58スキル（7カテゴリ）を切り替えます",
			onClick = function()
				CS.ActiveSkillCat = sc.id
				CS.RefreshWindowUI()
			end,
		}))
	end

	-- 12 pooled skill picker buttons (3 rows x 4 cols, y = 241..311)
	ui.skPickBtns = {}
	ui._skPickKeys = {}
	for i = 1, 12 do
		local slotIdx = i
		local col = (i - 1) % 4
		local row = math.floor((i - 1) / 4)
		ui.skPickBtns[i] = regTab(3, UI.CreateButton(win, win .. "SkPick" .. i, {
			x = 22 + col * 154, y = 241 + row * 24, width = 148, height = 22,
			text = "", style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.72,
			tooltip = "クリックでこのスキルを条件へ追加／解除します（既定 +10以上）",
			onClick = function()
				local skKey = ui._skPickKeys[slotIdx]
				if not skKey then return end
				local sd = CS.SKILL_MAP[skKey]
				local exIdx = FindSkillInQuery(skKey)
				if exIdx then
					table.remove(CS.Query.skills, exIdx)
				else
					if CS.Query.imbueGrpExcl ~= false and sd and sd.imbueGrp then
						local grpIdx, prevSd = FindSkillGroupInQuery(sd.imbueGrp, skKey)
						if grpIdx and prevSd then
							local keepMin = CS.Query.skills[grpIdx].minVal
							if keepMin == nil then keepMin = 10 end
							CS.Query.skills[grpIdx] = { key = skKey, minVal = keepMin }
							NotifyToast(
								"錬成グループ" .. tostring(sd.imbueGrp) .. "重複のため「" .. prevSd.jp .. "」を自動除外し「" .. sd.jp .. "」へ切替えました。",
								"Imbuing Group " .. tostring(sd.imbueGrp) .. " conflict: replaced " .. prevSd.en .. " with " .. sd.en .. "."
							)
							CS.HitPage = 1
							CS.ReevaluateHits(true)
							return
						end
					end
					if #CS.Query.skills >= CS.MAX_SKILL_COND then
						NotifyToast("スキル条件は最大3件まで指定できます。", "Up to 3 skill conditions can be active.")
						return
					end
					CS.Query.skills[#CS.Query.skills + 1] = { key = skKey, minVal = 10 }
				end
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end,
		}))
	end

	-- 3 active skill adjuster slots (y = 316)
	ui.skActiveSlots = {}
	for i = 1, CS.MAX_SKILL_COND do
		local aIdx = i
		local ax = 22 + (i - 1) * 206
		local lblBtn = regTab(3, UI.CreateButton(win, win .. "SkAct" .. i, {
			x = ax, y = 316, width = 152, height = 23,
			text = "", style = "primary", noStripe = true, align = "left", labelX = 8,
			font = "UO_DefaultText", fontScale = 0.72,
			tooltip = "クリックでこのスキル条件を解除します",
			onClick = function()
				if CS.Query.skills[aIdx] then
					table.remove(CS.Query.skills, aIdx)
					CS.HitPage = 1
					CS.ReevaluateHits(true)
				end
			end,
		}))
		local mBtn = regTab(3, UI.CreateButton(win, win .. "SkActM" .. i, {
			x = ax + 154, y = 316, width = 22, height = 23,
			text = "-", style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.78,
			tooltip = "スキル下限値を -1 します（錬成同Grp除外ON時は 0 = 同グループ他スキル除外のみ／錬成ベース探し可）",
			onClick = function()
				local sc = CS.Query.skills[aIdx]
				if sc then
					local sd = CS.SKILL_MAP[sc.key]
					local minFloor = (CS.Query.imbueGrpExcl ~= false and sd and sd.imbueGrp) and 0 or 1
					local cur = tonumber(sc.minVal)
					if cur == nil then cur = 10 end
					sc.minVal = math.max(minFloor, cur - 1)
					CS.HitPage = 1
					CS.ReevaluateHits(true)
				end
			end,
		}))
		local pBtn = regTab(3, UI.CreateButton(win, win .. "SkActP" .. i, {
			x = ax + 178, y = 316, width = 22, height = 23,
			text = "+", style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.78,
			tooltip = "スキル下限値を +1 します",
			onClick = function()
				local sc = CS.Query.skills[aIdx]
				if sc then
					local cur = tonumber(sc.minVal)
					if cur == nil then cur = 10 end
					sc.minVal = math.min(60, cur + 1)
					CS.HitPage = 1
					CS.ReevaluateHits(true)
				end
			end,
		}))
		ui.skActiveSlots[i] = { main = lblBtn, minus = mBtn, plus = pBtn }
	end
	ui.lblSkEmpty = regTab(3, UI.CreateLabel(win, win .. "SkEmpty", {
		x = 24, y = 319, width = 612, height = 18,
		font = "UO_DefaultText", fontScale = 0.70,
		color = { r = 148, g = 160, b = 178 },
		text = "（選択中スキルなし — 上から選択 / 錬成同Grp除外ON時は下限 0 で同グループ除外のみ検索可）",
	}))

	ui.lblSlaySec = regTab(3, UI.CreateLabel(win, win .. "LblSlaySec", {
		x = 22, y = 345, width = 600, height = 18,
		font = "UO_DefaultText", fontScale = 0.78,
		color = { r = 135, g = 212, b = 255 },
		text = "特効 (Slayer)",
	}))
	ui.slayBtns = {}
	for i = 1, #CS.SLAYERS_DEF do
		local sd = CS.SLAYERS_DEF[i]
		local col = (i - 1) % 4
		local row = math.floor((i - 1) / 4)
		ui.slayBtns[sd.key] = regTab(3, UI.CreateButton(win, win .. "Slay_" .. sd.key, {
			x = 22 + col * 154, y = 366 + row * 26, width = 148, height = 23,
			text = sd.jp, style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.74,
			tooltip = "この特効（Slayer）を条件に追加／解除します",
			onClick = function()
				if CS.Query.slayers[sd.key] then
					CS.Query.slayers[sd.key] = nil
				else
					CS.Query.slayers[sd.key] = true
				end
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end,
		}))
	end

	-- --- Tab 4: Talisman Craft Bonus (BUG-392: 11 Official Crafts, 1-30% Bonus / Exceptional HQ) ---
	local function EnsureTalismanQuery()
		if type(CS.Query.talismanCraft) ~= "table" then
			CS.Query.talismanCraft = { skill = nil, bonusOn = true, bonusMin = 20, hqOn = false, hqMin = 20, mode = "and" }
		end
		return CS.Query.talismanCraft
	end

	ui.lblTcSec1 = regTab(4, UI.CreateLabel(win, win .. "LblTcSec1", {
		x = 22, y = 198, width = 616, height = 18,
		font = "UO_DefaultText", fontScale = 0.80,
		color = { r = 135, g = 212, b = 255 },
		text = "タリスマン生産種別（11種＋全種・クリックで選択／再クリックで解除）",
	}))
	ui.tcCraftBtns = {}
	for i = 1, #CS.TALISMAN_CRAFTS_DEF do
		local cd = CS.TALISMAN_CRAFTS_DEF[i]
		local col = (i - 1) % 4
		local row = math.floor((i - 1) / 4)
		ui.tcCraftBtns[cd.key] = regTab(4, UI.CreateButton(win, win .. "TcCraft_" .. cd.key, {
			x = 22 + col * 155, y = 220 + row * 26, width = 149, height = 23,
			text = cd.jp, style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.74,
			tooltip = "この生産種別のタリスマンで絞り込みます（再クリックで解除）",
			onClick = function()
				local tc = EnsureTalismanQuery()
				if tc.skill == cd.key then
					tc.skill = nil
				else
					tc.skill = cd.key
				end
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end,
		}))
	end

	ui.lblTcSec2 = regTab(4, UI.CreateLabel(win, win .. "LblTcSec2", {
		x = 22, y = 304, width = 616, height = 18,
		font = "UO_DefaultText", fontScale = 0.80,
		color = { r = 135, g = 212, b = 255 },
		text = "ボーナス種別 ＆ 最低%指定（1%〜30%）",
	}))

	local function StepTalismanBonus(isHq, delta)
		local tc = EnsureTalismanQuery()
		if not tc.skill then tc.skill = "any" end
		if isHq then
			tc.hqOn = true
			tc.hqMin = math.max(1, math.min(30, (tonumber(tc.hqMin) or 20) + delta))
		else
			tc.bonusOn = true
			tc.bonusMin = math.max(1, math.min(30, (tonumber(tc.bonusMin) or 20) + delta))
		end
		CS.HitPage = 1
		CS.ReevaluateHits(true)
	end

	ui.btnTcBonusToggle = regTab(4, UI.CreateButton(win, win .. "BtnTcBonusToggle", {
		x = 22, y = 326, width = 232, height = 25,
		text = "作成成功率: ON (>= 20%)", style = "primary", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.75,
		tooltip = "作成成功率ボーナス（Bonus: N%）の条件を ON / OFF します",
		onClick = function()
			local tc = EnsureTalismanQuery()
			if not tc.skill then tc.skill = "any" end
			tc.bonusOn = not tc.bonusOn
			CS.HitPage = 1
			CS.ReevaluateHits(true)
		end,
	}))
	local tcSteps = {
		{ tag = "M5", lbl = "-5", delta = -5, x = 260 },
		{ tag = "M1", lbl = "-1", delta = -1, x = 308 },
		{ tag = "P1", lbl = "+1", delta = 1,  x = 356 },
		{ tag = "P5", lbl = "+5", delta = 5,  x = 404 },
	}
	for sIdx = 1, #tcSteps do
		local st = tcSteps[sIdx]
		regTab(4, UI.CreateButton(win, win .. "BtnTcBonus" .. st.tag, {
			x = st.x, y = 326, width = 44, height = 25,
			text = st.lbl, style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.74,
			tooltip = "作成成功率ボーナスの最低%を増減します（1〜30%）",
			onClick = function() StepTalismanBonus(false, st.delta) end,
		}))
		regTab(4, UI.CreateButton(win, win .. "BtnTcHq" .. st.tag, {
			x = st.x, y = 356, width = 44, height = 25,
			text = st.lbl, style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.74,
			tooltip = "高品質ボーナスの最低%を増減します（1〜30%）",
			onClick = function() StepTalismanBonus(true, st.delta) end,
		}))
	end

	ui.btnTcHqToggle = regTab(4, UI.CreateButton(win, win .. "BtnTcHqToggle", {
		x = 22, y = 356, width = 232, height = 25,
		text = "高品質ボーナス: OFF (20%)", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.75,
		tooltip = "高品質ボーナス（Exceptional Bonus: N%）の条件を ON / OFF します",
		onClick = function()
			local tc = EnsureTalismanQuery()
			if not tc.skill then tc.skill = "any" end
			tc.hqOn = not tc.hqOn
			CS.HitPage = 1
			CS.ReevaluateHits(true)
		end,
	}))

	ui.btnTcMode = regTab(4, UI.CreateButton(win, win .. "BtnTcMode", {
		x = 460, y = 326, width = 176, height = 25,
		text = "両方判定: AND", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.74,
		tooltip = "作成成功率と高品質の両方がONのときの判定方式を AND（両方満たす）/ OR（いずれか）で切り替えます",
		onClick = function()
			local tc = EnsureTalismanQuery()
			tc.mode = (tc.mode == "or") and "and" or "or"
			CS.HitPage = 1
			CS.ReevaluateHits(true)
		end,
	}))
	ui.btnTcClear = regTab(4, UI.CreateButton(win, win .. "BtnTcClear", {
		x = 460, y = 356, width = 176, height = 25,
		text = "生産条件をクリア", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.74,
		tooltip = "タリスマン生産タブの条件のみを解除します（他のタブ条件は維持）",
		onClick = function()
			local tc = EnsureTalismanQuery()
			tc.skill = nil
			CS.HitPage = 1
			CS.ReevaluateHits(true)
		end,
	}))

	ui.lblTcPreset = regTab(4, UI.CreateLabel(win, win .. "LblTcPreset", {
		x = 22, y = 394, width = 124, height = 20,
		font = "UO_DefaultText", fontScale = 0.76,
		color = { r = 248, g = 232, b = 178 },
		text = "クイック強度:",
	}))
	local tcQuickDefs = {
		{ val = 1,  jp = "1%+ (有無確認)", en = "1%+ (Any)",   x = 152 },
		{ val = 20, jp = "20%+ (実用)",    en = "20%+ (Good)", x = 274 },
		{ val = 25, jp = "25%+ (良品)",    en = "25%+ (High)", x = 396 },
		{ val = 30, jp = "30% (理論上限)", en = "30% (MAX)",   x = 518 },
	}
	ui.tcQuickBtns = {}
	for qIdx = 1, #tcQuickDefs do
		local qd = tcQuickDefs[qIdx]
		ui.tcQuickBtns[qIdx] = regTab(4, UI.CreateButton(win, win .. "BtnTcQuick_" .. qd.val, {
			x = qd.x, y = 390, width = 116, height = 25,
			text = qd.jp, style = "default", noStripe = true,
			font = "UO_DefaultText", fontScale = 0.72,
			tooltip = "有効なボーナス下限を一括で設定します（未選択時は全種で即時検索）",
			onClick = function()
				local tc = EnsureTalismanQuery()
				if not tc.skill then tc.skill = "any" end
				if not tc.bonusOn and not tc.hqOn then tc.bonusOn = true end
				if tc.bonusOn then tc.bonusMin = qd.val end
				if tc.hqOn then tc.hqMin = qd.val end
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end,
		}))
	end
	ui._tcQuickDefs = tcQuickDefs

	ui.lblTcNote = regTab(4, UI.CreateLabel(win, win .. "LblTcNote", {
		x = 22, y = 424, width = 616, height = 34,
		font = "UO_DefaultText", fontScale = 0.72,
		color = { r = 148, g = 160, b = 178 },
		text = "OPLのTID直読(1072394/1072395)で日英共通判定します。弓の「遠距離ボーナス(Velocity)」は自動除外されます。",
	}))

	-- ============================================================
	-- Card 3: Fixed 6-Row Pooled Hit Results List (y = 472..660)
	-- ============================================================
	UI.CreateCard(win, win .. "CardHits", {
		x = 12, y = 472, width = 636, height = 188, noStripe = true,
	})
	ui.lblHitsHeader = UI.CreateLabel(win, win .. "HitsHeader", {
		x = 22, y = 479, width = 446, height = 18,
		font = "UO_DefaultText", fontScale = 0.78,
		color = { r = 248, g = 232, b = 178 },
		text = "検索結果（クリックで該当コンテナ前面化＆点滅 / ホバーで性能表示）",
	})
	ui.btnPrevPage = UI.CreateButton(win, win .. "BtnPrev", {
		x = 474, y = 476, width = 32, height = 22,
		text = "<", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "前のページを表示します",
		onClick = function()
			if CS.HitPage > 1 then
				CS.HitPage = CS.HitPage - 1
				CS.RefreshWindowUI()
			end
		end,
	})
	ui.lblPage = UI.CreateLabel(win, win .. "LblPage", {
		x = 510, y = 479, width = 94, height = 18,
		font = "UO_DefaultText", fontScale = 0.76, align = "center",
		text = "1 / 1",
	})
	ui.btnNextPage = UI.CreateButton(win, win .. "BtnNext", {
		x = 608, y = 476, width = 32, height = 22,
		text = ">", style = "default", noStripe = true,
		font = "UO_DefaultText", fontScale = 0.78,
		tooltip = "次のページを表示します",
		onClick = function()
			local totalPages = math.max(1, math.ceil(#CS.Hits / CS.HIT_ROWS))
			if CS.HitPage < totalPages then
				CS.HitPage = CS.HitPage + 1
				CS.RefreshWindowUI()
			end
		end,
	})

	ui.hitRowBtns = {}
	ui._hitRowItems = {}
	for i = 1, CS.HIT_ROWS do
		local rIdx = i
		ui.hitRowBtns[i] = UI.CreateButton(win, win .. "HitRow" .. i, {
			x = 20, y = 504 + (i - 1) * 25, width = 620, height = 23,
			text = "", style = "default", flatNav = true, noStripe = true, align = "left", labelX = 10,
			font = "UO_DefaultText", fontScale = 0.76,
			onClick = function()
				local h = ui._hitRowItems[rIdx]
				if h then
					CS.FocusHitItem(h.containerId, h.objectId, h.pageNum)
				end
			end,
			onHover = function(btnName)
				local h = ui._hitRowItems[rIdx]
				if h and h.objectId and ItemProperties and ItemProperties.SetActiveItem then
					ItemProperties.SetActiveItem({
						windowName = btnName,
						itemId     = h.objectId,
						itemType   = WindowData.ItemProperties.TYPE_ITEM,
						detail     = ItemProperties.DETAIL_LONG,
					})
				end
			end,
			onHoverEnd = function()
				if ItemProperties and ItemProperties.ClearMouseOverItem then
					ItemProperties.ClearMouseOverItem()
				end
			end,
		})
		WindowSetShowing(ui.hitRowBtns[i], false)
	end

	ui.lblHitsEmpty = UI.CreateLabel(win, win .. "HitsEmpty", {
		x = 26, y = 552, width = 608, height = 22,
		font = "UO_DefaultText", fontScale = 0.78,
		color = { r = 148, g = 160, b = 178 },
		text = "条件を設定すると一致アイテムがここに一覧表示されます。",
	})

	return true
end

function CS.RefreshWindowUI()
	local UI = Artemis and Artemis.UI
	local ui = CS.UIControls
	if not UI or not ui or not DoesWindowNameExist(CS.WIN_NAME) then return end
	local en = IsEn()
	local q = CS.Query
	local active = CS.HasActiveCriteria()

	-- Header
	local scopeTxt
	if CS.ScopeMode == "jewelry" then
		local JBF = Artemis and Artemis.JewelryBoxFilter
		local st = (JBF and JBF.GetStatusInfo and JBF.GetStatusInfo()) or { isOpen = false }
		if not st.isOpen then
			scopeTxt = en and "Scope: Jewelry Box (Closed)" or "範囲: 宝石箱 (閉)"
		elseif st.isFullScanned then
			local totN = (st.totalItems and st.totalItems > 0) and st.totalItems or st.cachedItems
			scopeTxt = en
				and string.format("Scope: Jewelry Box (%dP/%d)", st.totalPages or 1, totN or 0)
				or  string.format("範囲: 宝石箱 (全%d頁/%d)", st.totalPages or 1, totN or 0)
		else
			scopeTxt = en
				and string.format("Scope: Jewelry Box (%d/%dP)", st.curPage or 1, st.totalPages or 1)
				or  string.format("範囲: 宝石箱 (%d/%d頁)", st.curPage or 1, st.totalPages or 1)
		end
	elseif CS.ScopeMode == "all" then
		scopeTxt = en and "Scope: All Open Bags" or "範囲: 開いている全コンテナ"
	else
		local tid = tonumber(CS.TargetContainerId) or 0
		local isTargetOpen = (tid > 0 and ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[tid] ~= nil and DoesWindowNameExist("ContainerWindow_" .. tostring(tid)))
		if isTargetOpen then
			local cName = GetContainerDisplayName(tid)
			cName = TruncateUtf8Cols(cName, 20)
			scopeTxt = (en and "Scope: " or "範囲: ") .. (cName ~= "" and cName or (en and "This Bag" or "この箱のみ"))
		else
			scopeTxt = en and "Scope: None" or "範囲: なし"
		end
	end
	UI.SetButtonStyle(ui.btnScope, (CS.ScopeMode == "all" or CS.ScopeMode == "jewelry") and "primary" or "default", scopeTxt)

	local stTxt
	if not active then
		stTxt = en and "Idle (No Filter)" or "待機中（条件なし）"
	elseif CS.PendingCount > 0 then
		stTxt = en
			and string.format("Hits: %d (Loading %d..)", #CS.Hits, CS.PendingCount)
			or  string.format("一致: %d件 (読込中 %d..)", #CS.Hits, CS.PendingCount)
	elseif (CS.TimedOutCount or 0) > 0 then
		stTxt = en
			and string.format("Hits: %d (%d unread - click Search)", #CS.Hits, CS.TimedOutCount)
			or  string.format("一致: %d件 (未取得 %d件・検索で再読込)", #CS.Hits, CS.TimedOutCount)
	else
		stTxt = en
			and string.format("Hits: %d", #CS.Hits)
			or  string.format("一致: %d件", #CS.Hits)
	end
	if DoesWindowNameExist(ui.lblStatus) then LabelSetText(ui.lblStatus, W(stTxt)) end

	-- Presets
	local nPre = #CS.Presets
	WindowSetShowing(ui.lblPresetEmpty, nPre == 0)
	for i = 1, CS.MAX_PRESETS do
		local p = CS.Presets[i]
		local btn = ui.presetBtns[i]
		WindowSetShowing(btn, p ~= nil)
		if p then
			local disp = TruncateUtf8Cols(p.name or "", 14)
			UI.SetButtonStyle(btn, "default", disp)
			if UI.Buttons[btn] then
				UI.Buttons[btn].tooltip = (p.name or "") .. (en and "\nLeft-click: Apply / Right-click: Delete" or "\n左クリック: 条件を適用 / 右クリック: 削除")
			end
		end
	end

	-- Active Criteria Chips
	local chips = BuildActiveChipList()
	WindowSetShowing(ui.lblChipEmpty, #chips == 0)
	ui._activeChipHandlers = {}
	for i = 1, CS.MAX_ACTIVE_CHIPS do
		local btn = ui.activeChips[i]
		local ch = chips[i]
		WindowSetShowing(btn, ch ~= nil)
		if ch then
			local lbl = ch.label
			if i == CS.MAX_ACTIVE_CHIPS and #chips > CS.MAX_ACTIVE_CHIPS then
				lbl = string.format("+%d more", #chips - CS.MAX_ACTIVE_CHIPS + 1)
				ui._activeChipHandlers[i] = nil
			else
				ui._activeChipHandlers[i] = ch.remove
			end
			UI.SetButtonStyle(btn, "primary", lbl)
		end
	end

	-- Tabs
	local tabLabels = {
		en and "1. Slot & Excl"    or "① 基本・部位",
		en and "2. Properties"     or "② 装備プロパ",
		en and "3. Skill/Slayer"   or "③ スキル・特効",
		en and "4. Talisman Craft" or "④ タリスマン生産",
	}
	for i = 1, 4 do
		UI.SetButtonStyle(ui.tabBtns[i], (CS.ActiveTab == i) and "primary" or "default", tabLabels[i])
	end

	-- Show/hide tab groups
	for _, nm in ipairs(ui.tab1Elems) do WindowSetShowing(nm, CS.ActiveTab == 1) end
	for _, nm in ipairs(ui.tab2Elems) do WindowSetShowing(nm, CS.ActiveTab == 2) end
	for _, nm in ipairs(ui.tab3Elems) do WindowSetShowing(nm, CS.ActiveTab == 3) end
	for _, nm in ipairs(ui.tab4Elems) do WindowSetShowing(nm, CS.ActiveTab == 4) end

	-- Refresh Tab 1
	if CS.ActiveTab == 1 then
		for i = 1, #CS.SLOTS_DEF do
			local sd = CS.SLOTS_DEF[i]
			local isSel = (q.slot == sd.key)
			UI.SetButtonStyle(ui.slotBtns[sd.key], (isSel and sd.key ~= "any") and "primary" or "default", en and sd.en or sd.jp)
		end
		local gTxt = q.gargoyle == "exclude" and (en and "Gargoyle: Exclude" or "ガゴ: 除外")
			or (q.gargoyle == "only" and (en and "Gargoyle: Only" or "ガゴ: 専用")
			or (en and "Gargoyle: Any" or "ガゴ: すべて"))
		local eTxt = q.elf == "exclude" and (en and "Elf: Exclude" or "エルフ: 除外")
			or (q.elf == "only" and (en and "Elf: Only" or "エルフ: 専用")
			or (en and "Elf: Any" or "エルフ: すべて"))
		UI.SetButtonStyle(ui.exclBtns.gargoyle,       q.gargoyle ~= "any" and "primary" or "default", gTxt)
		UI.SetButtonStyle(ui.exclBtns.elf,            q.elf ~= "any" and "primary" or "default",      eTxt)
		UI.SetButtonStyle(ui.exclBtns.noCursed,       q.noCursed and "primary" or "default",          en and "Exclude Cursed" or "カース除外")
		UI.SetButtonStyle(ui.exclBtns.noAntique,      q.noAntique and "primary" or "default",         en and "Exclude Antique" or "短命除外")
		UI.SetButtonStyle(ui.exclBtns.noUnrepairable, q.noUnrepairable and "primary" or "default",    en and "Exclude Unrepairable" or "修理不可除外")
		UI.SetButtonStyle(ui.exclBtns.noBrittle,      q.noBrittle and "primary" or "default",         en and "Exclude Brittle" or "補強不可除外")
		UI.SetButtonStyle(ui.exclBtns.unimbuedOnly,   q.unimbuedOnly and "primary" or "default",      en and "Unimbued Only" or "未錬成のみ")
		UI.SetButtonStyle(ui.exclBtns.artifactOnly,   q.artifactOnly and "primary" or "default",      en and "AF / Legendary" or "AF・伝説級のみ")
	end

	-- Refresh Tab 2
	if CS.ActiveTab == 2 then
		for i = 1, #CS.PROPS_DEF do
			local pd = CS.PROPS_DEF[i]
			local ctrl = ui.propCtrls[pd.key]
			local curV = q.props and q.props[pd.key]
			if curV and curV > 0 then
				UI.SetButtonStyle(ctrl.main, "primary", (en and pd.chipEn or pd.chipJp) .. " >= " .. tostring(curV))
			else
				UI.SetButtonStyle(ctrl.main, "default", en and pd.en or pd.jp)
			end
		end
	end

	-- Refresh Tab 3
	if CS.ActiveTab == 3 then
		local exclOn = (q.imbueGrpExcl ~= false)
		if ui.btnImbueGrpExcl then
			local exclTxt = exclOn
				and (en and "✓ Imbue Same-Grp Excl: ON" or "✓ 錬成同グループ自動除外: ON")
				or  (en and "Imbue Same-Grp Excl: OFF"  or "錬成同グループ自動除外: OFF")
			UI.SetButtonStyle(ui.btnImbueGrpExcl, exclOn and "primary" or "default", exclTxt)
		end
		for i = 1, #CS.SKILL_CATS do
			local sc = CS.SKILL_CATS[i]
			UI.SetButtonStyle(ui.skCatBtns[i], (CS.ActiveSkillCat == sc.id) and "primary" or "default", en and sc.en or sc.jp)
		end
		local catSkills = GetSkillsForCat(CS.ActiveSkillCat)
		ui._skPickKeys = {}
		for i = 1, 12 do
			local sd = catSkills[i]
			local btn = ui.skPickBtns[i]
			WindowSetShowing(btn, sd ~= nil)
			if sd then
				ui._skPickKeys[i] = sd.key
				local isSel = (FindSkillInQuery(sd.key) ~= nil)
				local conflictSd = nil
				if not isSel and exclOn and sd.imbueGrp then
					local _, prevSd = FindSkillGroupInQuery(sd.imbueGrp, sd.key)
					conflictSd = prevSd
				end
				local baseName = en and sd.en or sd.jp
				local grpTag = sd.imbueGrp and (" [G" .. tostring(sd.imbueGrp) .. "]") or ""
				local dispTxt
				local btnStyle
				if isSel then
					dispTxt  = "✓ " .. baseName .. grpTag
					btnStyle = "primary"
				elseif conflictSd then
					dispTxt  = "× " .. baseName .. grpTag
					btnStyle = "ghost"
				else
					dispTxt  = baseName .. grpTag
					btnStyle = "default"
				end
				UI.SetButtonStyle(btn, btnStyle, dispTxt)
				if UI.Buttons and UI.Buttons[btn] then
					if sd.imbueGrp then
						local grpMembers = en and CS.IMBUE_GRP_SUMMARY_EN[sd.imbueGrp] or CS.IMBUE_GRP_SUMMARY_JP[sd.imbueGrp]
						if conflictSd then
							UI.Buttons[btn].tooltip = en
								and ("Same Imbuing Group " .. tostring(sd.imbueGrp) .. " as selected [" .. conflictSd.en .. "] — auto-excluded in search results. Click to replace with " .. sd.en .. ".\nGroup " .. tostring(sd.imbueGrp) .. ": " .. grpMembers)
								or  ("選択中「" .. conflictSd.jp .. "」と同じ錬成グループ" .. tostring(sd.imbueGrp) .. "のため検索結果から自動除外中（クリックで「" .. sd.jp .. "」へ自動切替）\nグループ" .. tostring(sd.imbueGrp) .. ": " .. grpMembers)
						else
							UI.Buttons[btn].tooltip = en
								and ("Click to toggle skill filter (default +10). Imbuing Group " .. tostring(sd.imbueGrp) .. ": " .. grpMembers)
								or  ("クリックで条件追加／解除（既定 +10以上）\n錬成グループ" .. tostring(sd.imbueGrp) .. ": " .. grpMembers)
						end
					else
						UI.Buttons[btn].tooltip = en
							and "Click to toggle skill filter (default +10). Non-imbuing skill bonus."
							or  "クリックで条件追加／解除（既定 +10以上・錬成グループ対象外スキル）"
					end
				end
			end
		end
		local nSk = #(q.skills or {})
		WindowSetShowing(ui.lblSkEmpty, nSk == 0)
		for i = 1, CS.MAX_SKILL_COND do
			local sc = q.skills[i]
			local slot = ui.skActiveSlots[i]
			local show = (sc ~= nil)
			WindowSetShowing(slot.main,  show)
			WindowSetShowing(slot.minus, show)
			WindowSetShowing(slot.plus,  show)
			if show then
				local sd = CS.SKILL_MAP[sc.key]
				local nm = sd and (en and sd.en or sd.jp) or sc.key
				local mv = tonumber(sc.minVal)
				if mv == nil then mv = 10 end
				local slotTxt
				if mv <= 0 and sd and sd.imbueGrp and exclOn then
					slotTxt = nm .. (en and (" (G" .. tostring(sd.imbueGrp) .. " Free) ×") or (" (G" .. tostring(sd.imbueGrp) .. "除外のみ) ×"))
				else
					slotTxt = nm .. " >= " .. tostring(mv) .. " ×"
				end
				UI.SetButtonStyle(slot.main, "primary", slotTxt)
			end
		end
		for i = 1, #CS.SLAYERS_DEF do
			local sd = CS.SLAYERS_DEF[i]
			local isSel = (q.slayers and q.slayers[sd.key] == true)
			UI.SetButtonStyle(ui.slayBtns[sd.key], isSel and "primary" or "default", en and sd.en or sd.jp)
		end
	end

	-- Refresh Tab 4 (Talisman Craft Bonus)
	if CS.ActiveTab == 4 then
		local tc = type(q.talismanCraft) == "table" and q.talismanCraft or { skill = nil, bonusOn = true, bonusMin = 20, hqOn = false, hqMin = 20, mode = "and" }
		if DoesWindowNameExist(ui.lblTcSec1) then
			LabelSetText(ui.lblTcSec1, W(en
				and "Talisman Craft Skill (11 types + Any, click to toggle)"
				or  "タリスマン生産種別（11種＋全種・クリックで選択／再クリックで解除）"))
		end
		if DoesWindowNameExist(ui.lblTcSec2) then
			LabelSetText(ui.lblTcSec2, W(en
				and "Bonus Type & Minimum % (1% - 30%)"
				or  "ボーナス種別 ＆ 最低%指定（1%〜30%）"))
		end
		if DoesWindowNameExist(ui.lblTcPreset) then
			LabelSetText(ui.lblTcPreset, W(en and "Quick Min %:" or "クイック強度:"))
		end
		if DoesWindowNameExist(ui.lblTcNote) then
			LabelSetText(ui.lblTcNote, W(en
				and "Uses OPL TIDs (1072394/1072395) for JP/EN accuracy. Bow Velocity is automatically excluded."
				or  "OPLのTID直読(1072394/1072395)で日英共通判定します。弓の「遠距離ボーナス(Velocity)」は自動除外されます。"))
		end
		for i = 1, #CS.TALISMAN_CRAFTS_DEF do
			local cd = CS.TALISMAN_CRAFTS_DEF[i]
			local isSel = (tc.skill == cd.key)
			UI.SetButtonStyle(ui.tcCraftBtns[cd.key], isSel and "primary" or "default", en and cd.en or cd.jp)
		end
		local bMin = math.max(1, math.min(30, tonumber(tc.bonusMin) or 20))
		local hMin = math.max(1, math.min(30, tonumber(tc.hqMin) or 20))
		local bTxt = tc.bonusOn
			and (en and string.format("Success Bonus: ON (>= %d%%)", bMin) or string.format("作成成功率: ON (>= %d%%)", bMin))
			or  (en and string.format("Success Bonus: OFF (%d%%)", bMin)   or string.format("作成成功率: OFF (%d%%)", bMin))
		local hTxt = tc.hqOn
			and (en and string.format("Exceptional HQ: ON (>= %d%%)", hMin) or string.format("高品質ボーナス: ON (>= %d%%)", hMin))
			or  (en and string.format("Exceptional HQ: OFF (%d%%)", hMin)   or string.format("高品質ボーナス: OFF (%d%%)", hMin))
		UI.SetButtonStyle(ui.btnTcBonusToggle, tc.bonusOn and "primary" or "default", bTxt)
		UI.SetButtonStyle(ui.btnTcHqToggle,    tc.hqOn    and "primary" or "default", hTxt)

		local isOr = (tc.mode == "or")
		local modeTxt = isOr
			and (en and "Both Mode: OR (Either)" or "両方判定: OR (いずれか)")
			or  (en and "Both Mode: AND (Both)"  or "両方判定: AND (両方)")
		UI.SetButtonStyle(ui.btnTcMode, (tc.bonusOn and tc.hqOn) and "primary" or "default", modeTxt)
		UI.SetButtonStyle(ui.btnTcClear, tc.skill and "default" or "ghost", en and "Clear Craft Filter" or "生産条件をクリア")

		for qIdx = 1, #(ui._tcQuickDefs or {}) do
			local qd = ui._tcQuickDefs[qIdx]
			local activeQ = (tc.skill ~= nil)
				and ((not tc.bonusOn or bMin == qd.val) and (not tc.hqOn or hMin == qd.val) and (tc.bonusOn or tc.hqOn))
			UI.SetButtonStyle(ui.tcQuickBtns[qIdx], activeQ and "primary" or "default", en and qd.en or qd.jp)
		end
	end

	-- Refresh Hit List (Fixed 6-row pool)
	local totalHits = #CS.Hits
	local totalPages = math.max(1, math.ceil(totalHits / CS.HIT_ROWS))
	if CS.HitPage > totalPages then CS.HitPage = totalPages end
	if DoesWindowNameExist(ui.lblPage) then LabelSetText(ui.lblPage, W(tostring(CS.HitPage) .. " / " .. tostring(totalPages))) end

	ui._hitRowItems = {}
	if not active then
		WindowSetShowing(ui.lblHitsEmpty, true)
		if DoesWindowNameExist(ui.lblHitsEmpty) then
			LabelSetText(ui.lblHitsEmpty, W(en and "Set any search criteria above to highlight matching items." or "条件を設定すると一致アイテムがここに一覧表示されます。"))
		end
		for i = 1, CS.HIT_ROWS do WindowSetShowing(ui.hitRowBtns[i], false) end
	elseif totalHits == 0 then
		WindowSetShowing(ui.lblHitsEmpty, true)
		if CS.PendingCount > 0 then
			if DoesWindowNameExist(ui.lblHitsEmpty) then
				LabelSetText(ui.lblHitsEmpty, W(en and "Reading item properties..." or "アイテムのプロパティを読み込み中です..."))
			end
		else
			if DoesWindowNameExist(ui.lblHitsEmpty) then
				LabelSetText(ui.lblHitsEmpty, W(en and "No matching items found." or "条件に一致するアイテムは見つかりませんでした。"))
			end
		end
		for i = 1, CS.HIT_ROWS do WindowSetShowing(ui.hitRowBtns[i], false) end
	else
		WindowSetShowing(ui.lblHitsEmpty, false)
		local startIdx = (CS.HitPage - 1) * CS.HIT_ROWS + 1
		for i = 1, CS.HIT_ROWS do
			local h = CS.Hits[startIdx + i - 1]
			local btn = ui.hitRowBtns[i]
			WindowSetShowing(btn, h ~= nil)
			if h then
				ui._hitRowItems[i] = h
				if h.containerId == CS.JEWELRY_BOX_CID then
					local pgTag = en and string.format("[P%d] ", h.pageNum or 1) or string.format("[%d頁] ", h.pageNum or 1)
					local nm = TruncateUtf8Cols(h.name or "", 28)
					local sum = (h.summary and h.summary ~= "") and ("  |  " .. h.summary) or ""
					UI.SetButtonStyle(btn, "default", pgTag .. nm .. sum)
				else
					local nm = TruncateUtf8Cols(h.name or "", 30)
					local sum = (h.summary and h.summary ~= "") and ("  |  " .. h.summary) or ""
					local bag = "  [" .. (h.containerName or "") .. "]"
					UI.SetButtonStyle(btn, "default", nm .. sum .. bag)
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 7. Open / Close / FastTick (Zero-Cost Idle)
----------------------------------------------------------------
function CS.OpenForContainer(containerId)
	containerId = tonumber(containerId) or 0
	if containerId > 0 then
		CS.TargetContainerId = containerId
		if CS.ScopeMode == "jewelry" then
			CS.ScopeMode = "single"
		end
	end
	if not EnsureSearchWindow() then return end
	WindowSetShowing(CS.WIN_NAME, true)
	if CS.UIControls and CS.UIControls.edtKw and Artemis.UI then
		Artemis.UI.SetEditBoxText(CS.UIControls.edtKw, CS.Query.keyword or "")
		CS._LastPolledKw = CS.Query.keyword or ""
	end
	if CS.HasActiveCriteria() then
		CS.ReevaluateHits(true)
	else
		CS.RefreshWindowUI()
	end
end

function CS.OpenForJewelryBox()
	if DoesWindowNameExist(CS.WIN_NAME) and WindowGetShowing(CS.WIN_NAME) and CS.ScopeMode == "jewelry" then
		CS.CloseWindow()
		return
	end
	CS.ScopeMode = "jewelry"
	CS.HitPage = 1
	if not EnsureSearchWindow() then return end
	WindowSetShowing(CS.WIN_NAME, true)
	if CS.UIControls and CS.UIControls.edtKw and Artemis.UI then
		Artemis.UI.SetEditBoxText(CS.UIControls.edtKw, CS.Query.keyword or "")
		CS._LastPolledKw = CS.Query.keyword or ""
	end
	CS.ReevaluateHits(true)
end

function CS.OnJewelryBoxClosed()
	if CS.PulseContainerId == CS.JEWELRY_BOX_CID then
		CS.PulseObjectId    = 0
		CS.PulseContainerId = 0
		CS.PulseExpireAt    = 0
	end
	if CS.ScopeMode == "jewelry" and CS.RefreshWindowUI then
		CS.RefreshWindowUI()
	end
end

function CS.ToggleForContainer(containerId)
	containerId = tonumber(containerId) or 0
	if DoesWindowNameExist(CS.WIN_NAME) and WindowGetShowing(CS.WIN_NAME) then
		-- Close ONLY when clicking 🔍 on the exact same already-focused container; otherwise switch to clicked container
		if containerId > 0 and (CS.ScopeMode ~= "single" or CS.TargetContainerId ~= containerId) then
			CS.OpenForContainer(containerId)
			return
		end
		CS.CloseWindow()
	else
		CS.OpenForContainer(containerId)
	end
end

function CS.CloseWindow()
	if Artemis.UI and Artemis.UI.BlurWindowEditBoxes then
		Artemis.UI.BlurWindowEditBoxes(CS.WIN_NAME)
	end
	if DoesWindowNameExist(CS.WIN_NAME) then
		WindowSetShowing(CS.WIN_NAME, false)
	end
end

function CS.OnFastTick(dt)
	local now = NowSec()
	local winOpen = DoesWindowNameExist(CS.WIN_NAME) and WindowGetShowing(CS.WIN_NAME)
	local jbfPending = (CS.ScopeMode == "jewelry")
		and (Artemis and Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.IsOpen and Artemis.JewelryBoxFilter.IsOpen() == true)
		and ((CS.PendingCount or 0) > 0)

	-- 0.00ms Idle early exit when window closed, no pulse, no pending rescan, and no Jewelry Box pending OPL
	if not winOpen and not jbfPending and CS.PulseObjectId == 0 and not CS._DirtyRescan then
		return
	end

	-- 1. Live keyword editbox debounce (0.15s) only while search window is open
	if winOpen and CS.UIControls and CS.UIControls.edtKw and Artemis.UI then
		local curTxt = TrimStr(S(Artemis.UI.GetEditBoxText(CS.UIControls.edtKw)))
		if curTxt ~= CS._LastPolledKw then
			CS._LastPolledKw = curTxt
			CS._KwDebounceAt = now + 0.15
		elseif CS._KwDebounceAt > 0 and now >= CS._KwDebounceAt then
			CS._KwDebounceAt = 0
			if CS.Query.keyword ~= curTxt then
				CS.Query.keyword = curTxt
				CS.HitPage = 1
				CS.ReevaluateHits(true)
			end
		end
	end

	-- 2. Throttled OPL arrival rescan
	if CS._DirtyRescan and now >= (CS._RescanAfter or 0) then
		CS._DirtyRescan = false
		local doRefreshCont = (CS._RefreshContainersOnRescan == true)
		CS._RefreshContainersOnRescan = false
		CS._StallWatchAt = 0
		CS.ReevaluateHits(doRefreshCont)
	end

	-- 2b. OPL queue-drain watchdog: if PendingCount > 0 while CF queue & pending map are empty for 0.5s, force one sync
	if (winOpen or jbfPending) and (CS.PendingCount or 0) > 0 and not CS._DirtyRescan then
		local CF = Artemis and Artemis.ContainerFilter
		local cfIdle = (not CF) or (
			(CF.OplQueueHead or 1) > (CF.OplQueueTail or 0)
			and next(CF.PendingRegOpl or {}) == nil
		)
		if cfIdle then
			if (CS._StallWatchAt or 0) <= 0 then
				CS._StallWatchAt = now + 0.5
			elseif now >= CS._StallWatchAt then
				CS._StallWatchAt = 0
				CS.ReevaluateHits(true)
			end
		else
			CS._StallWatchAt = 0
		end
	else
		CS._StallWatchAt = 0
	end

	-- 3. 1.5s Pulse highlight on focused hit slot
	if CS.PulseObjectId ~= 0 then
		if now >= (CS.PulseExpireAt or 0) then
			local cid = CS.PulseContainerId
			CS.PulseObjectId    = 0
			CS.PulseContainerId = 0
			CS.PulseExpireAt    = 0
			CS.PulsePhase       = false
			if cid == CS.JEWELRY_BOX_CID then
				if Artemis and Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.RefreshOverlay then
					pcall(Artemis.JewelryBoxFilter.RefreshOverlay)
				end
			elseif cid > 0 and ContainerWindow and ContainerWindow.RefreshContainerFilterVisuals then
				pcall(ContainerWindow.RefreshContainerFilterVisuals, cid)
			end
		else
			CS.PulseAccum = (CS.PulseAccum or 0) + (tonumber(dt) or 0.05)
			if CS.PulseAccum >= 0.18 then
				CS.PulseAccum = 0
				CS.PulsePhase = not CS.PulsePhase
				if CS.PulseContainerId == CS.JEWELRY_BOX_CID then
					if Artemis and Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.RefreshOverlay then
						pcall(Artemis.JewelryBoxFilter.RefreshOverlay)
					end
				elseif CS.PulseContainerId > 0 and ContainerWindow and ContainerWindow.RefreshContainerFilterVisuals then
					pcall(ContainerWindow.RefreshContainerFilterVisuals, CS.PulseContainerId)
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 8. Module Lifecycle
----------------------------------------------------------------
function CS.Initialize()
	CS.LoadPresets()
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("ContainerSearchFast", "fast", CS.OnFastTick)
	end
end

function CS.Shutdown()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("ContainerSearchFast")
	end
	CS.PulseObjectId = 0
	CS.PulseExpireAt = 0
	CS.IndexCache    = {}
	CS.CloseWindow()
end
