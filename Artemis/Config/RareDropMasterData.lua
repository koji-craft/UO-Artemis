----------------------------------------------------------------
-- Artemis Rare Drop Alert — Master Dictionary Data (BUG-492 / R-01-602)
-- File: Config/RareDropMasterData.lua
--
-- Single source of truth for built-in rare drop targets.
-- Stored as opt-out by ID in Modules/RareDropAlert.lua so adding new entries
-- in future UI updates automatically enables them for all users.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.RareDropMasterData = Artemis.RareDropMasterData or {}

local MD = Artemis.RareDropMasterData

MD.Version = 1

-- Each entry fields:
--   id                   : stable unique key (used for opt-out persistence)
--   name                 : Japanese / display label
--   enName               : English label
--   category             : "drop" | "psc120" | "mask" | "mastery3"
--   nameAny              : list of lowercase substrings (matches if ANY hits name/line1)
--   nameAllGroups        : list of AND-keyword groups (matches if ANY group has ALL keywords in name/line1)
--   requirePowerScroll120: true => must be a 120 Power Scroll (excludes 105/110/115 & Transcendence/Alacrity)
--   skillAny             : list of lowercase substrings required in OPL/name (for PSC 120)
--   oplAllGroups         : list of OR-groups; EVERY group must match at least one OPL line (supports excludeSub)
--   requireVolume3       : true => OPL must contain Volume III / ボリュームIII / ボリュームⅢ / Volume 3
MD.Entries = {
	{
		id       = "wintertide_steed",
		name     = "Wintertide Steed",
		enName   = "Wintertide Steed",
		category = "drop",
		nameAny  = { "wintertide steed", "ウィンタータイド" },
	},
	{
		id            = "enchantress_cameo",
		name          = "Enchantress' Cameo",
		enName        = "Enchantress' Cameo",
		category      = "drop",
		nameAny       = { "enchantress' cameo", "enchantress's cameo", "enchantress cameo" },
		nameAllGroups = {
			{ "エンチャントレス", "カメオ" },
		},
	},
	{
		id       = "dragon_skull",
		name     = "Dragon Skull",
		enName   = "Dragon Skull",
		category = "drop",
		nameAny  = { "dragon skull", "ドラゴンスカル", "ドラゴンの頭蓋骨" },
	},
	{
		id                    = "psc_tactics_120",
		name                  = "パワースクロール 120 (戦術 / Tactics)",
		enName                = "Power Scroll 120 (Tactics)",
		category              = "psc120",
		requirePowerScroll120 = true,
		skillAny              = { "tactics", "戦術" },
	},
	{
		id                    = "psc_resist_120",
		name                  = "パワースクロール 120 (魔法抵抗 / Resisting Spells)",
		enName                = "Power Scroll 120 (Resisting Spells)",
		category              = "psc120",
		requirePowerScroll120 = true,
		skillAny              = { "resisting spells", "magic resistance", "魔法抵抗" },
	},
	{
		id                    = "psc_anatomy_120",
		name                  = "パワースクロール 120 (解剖学 / Anatomy)",
		enName                = "Power Scroll 120 (Anatomy)",
		category              = "psc120",
		requirePowerScroll120 = true,
		skillAny              = { "anatomy", "解剖学" },
	},
	{
		id                    = "psc_parrying_120",
		name                  = "パワースクロール 120 (受け流し / Parrying)",
		enName                = "Power Scroll 120 (Parrying)",
		category              = "psc120",
		requirePowerScroll120 = true,
		skillAny              = { "parrying", "受け流し" },
	},
	{
		id       = "armor_of_fortune",
		name     = "フォーチュンアーマー (Armor of Fortune)",
		enName   = "Armor of Fortune",
		category = "drop",
		nameAny  = { "armor of fortune", "フォーチュンアーマー", "幸運の鎧" },
	},
	{
		id            = "leurocian_mempo",
		name          = "Leurocian's Mempo Of Fortune",
		enName        = "Leurocian's Mempo Of Fortune",
		category      = "drop",
		nameAny       = { "leurocian's mempo of fortune", "幸運メンポ" },
		nameAllGroups = {
			{ "leurocian", "mempo" },
			{ "ルロシアン", "メンポ" },
		},
	},
	{
		id           = "travesty_mask_mage",
		name         = "トラベスティの仮面 (魔法・EI)",
		enName       = "Mark of Travesty (Magery / Eval Int)",
		category     = "mask",
		nameAny      = { "mark of travesty", "トラベスティの仮面", "トラベスティのマスク", "トラベスティーのマスク" },
		oplAllGroups = {
			{ any = { "magery", "魔法" }, exclude = { "魔法抵抗" } },
			{ any = { "evaluating intelligence", "eval int", "知性評価", "評価知力" } },
		},
	},
	{
		id           = "travesty_mask_tamer",
		name         = "トラベスティの仮面 (調教・ロア)",
		enName       = "Mark of Travesty (Taming / Lore)",
		category     = "mask",
		nameAny      = { "mark of travesty", "トラベスティの仮面", "トラベスティのマスク", "トラベスティーのマスク" },
		oplAllGroups = {
			{ any = { "animal taming", "動物調教" } },
			{ any = { "animal lore", "動物学" } },
		},
	},
	{
		id           = "travesty_mask_ninja",
		name         = "トラベスティの仮面 (忍術・ステルス)",
		enName       = "Mark of Travesty (Ninjitsu / Stealth)",
		category     = "mask",
		nameAny      = { "mark of travesty", "トラベスティの仮面", "トラベスティのマスク", "トラベスティーのマスク" },
		oplAllGroups = {
			{ any = { "ninjitsu", "忍術" } },
			{ any = { "stealth", "隠密", "ステルス" } },
		},
	},
	{
		id           = "travesty_mask_necro",
		name         = "トラベスティの仮面 (霊話・霊媒)",
		enName       = "Mark of Travesty (Spirit Speak / Necro)",
		category     = "mask",
		nameAny      = { "mark of travesty", "トラベスティの仮面", "トラベスティのマスク", "トラベスティーのマスク" },
		oplAllGroups = {
			{ any = { "spirit speak", "霊話" } },
			{ any = { "necromancy", "霊媒", "ネクロマンシー" } },
		},
	},
	{
		id       = "orc_skin_belt",
		name     = "オークスキンベルト (Orc Skin Belt)",
		enName   = "Orc Skin Belt",
		category = "drop",
		nameAny  = { "orc skin belt", "orcskin belt", "オークスキンベルト" },
	},
	{
		id             = "mastery_swords_v3",
		name           = "剣術マスタリーの手引き (ボリュームIII)",
		enName         = "Swordsmanship Mastery Primer (Vol. III)",
		category       = "mastery3",
		nameAny        = { "剣術マスタリーの手引き", "剣術マスタリー" },
		nameAllGroups  = {
			{ "swordsmanship", "primer" },
			{ "swordsmanship", "mastery" },
		},
		requireVolume3 = true,
	},
	{
		id             = "mastery_bushido_v3",
		name           = "武士道マスタリーの手引き (ボリュームIII)",
		enName         = "Bushido Mastery Primer (Vol. III)",
		category       = "mastery3",
		nameAny        = { "武士道マスタリーの手引き", "武士道マスタリー" },
		nameAllGroups  = {
			{ "bushido", "primer" },
			{ "bushido", "mastery" },
		},
		requireVolume3 = true,
	},
}
