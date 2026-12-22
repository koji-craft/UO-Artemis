----------------------------------------------------------------
-- UO-CAH Reference Static Dictionary for Animal Lore & Selection
-- File: Config/PetLoreCAHData.lua
--
-- Snapshot Reference: UO-CAH (uo-cah.com), 2026-12 (Publish 124)
-- Pure constant tables loaded once at boot (zero per-frame GC allocation).
----------------------------------------------------------------

Artemis = Artemis or {}

local CAH = {
	SnapshotDate    = "2026-12",
	SnapshotYearJP  = "2026年12月",
	PublishRef      = "Publish 124",
	SourceLabel     = "UO-CAH (uo-cah.com)",
	CreditBadgeText = "参照: UO-CAH 2026-12時点",
	CreditFullDesc  = "※非公式ファンサイト UO-CAH (uo-cah.com) の 2026年12月（Publish 124）時点取得データに基づくレア色・模様・野生個体値強度を同時表示します。",
}

----------------------------------------------------------------
-- 1. Species Alias Lookup (JP / EN -> Canonical Species Key)
----------------------------------------------------------------
CAH.SpeciesAliases = {
	-- Cu Sidhe
	["cu sidhe"]              = "cu sidhe",
	["クーシー"]               = "cu sidhe",
	["クー・シー"]             = "cu sidhe",
	-- Nightmare
	["nightmare"]             = "nightmare",
	["ナイトメア"]             = "nightmare",
	-- Hiryu / Lesser Hiryu
	["hiryu"]                 = "hiryu",
	["ヒリュウ"]               = "hiryu",
	["飛竜"]                   = "hiryu",
	["lesser hiryu"]          = "lesser hiryu",
	["レッサーヒリュウ"]       = "lesser hiryu",
	-- Greater Dragon / Dragon / Drake / Wyrms
	["greater dragon"]        = "greater dragon",
	["グレータードラゴン"]     = "greater dragon",
	["dragon"]                = "dragon",
	["ドラゴン"]               = "dragon",
	["drake"]                 = "drake",
	["ドレイク"]               = "drake",
	["white wyrm"]            = "white wyrm",
	["ホワイトワーム"]         = "white wyrm",
	["白竜"]                   = "white wyrm",
	["shadow wyrm"]           = "shadow wyrm",
	["シャドウワーム"]         = "shadow wyrm",
	["frost dragon"]          = "frost dragon",
	["フロストドラゴン"]       = "frost dragon",
	["serpentine dragon"]     = "serpentine dragon",
	["サーペンタインドラゴン"] = "serpentine dragon",
	-- Beetles & Insects
	["rune beetle"]           = "rune beetle",
	["ルーンビートル"]         = "rune beetle",
	["fire beetle"]           = "fire beetle",
	["ファイアビートル"]       = "fire beetle",
	["giant beetle"]          = "giant beetle",
	["ジャイアントビートル"]   = "giant beetle",
	["iron beetle"]           = "iron beetle",
	["アイアンビートル"]       = "iron beetle",
	["deathwatch beetle"]     = "deathwatch beetle",
	["デスウォッチビートル"]   = "deathwatch beetle",
	["frost mite"]            = "frost mite",
	["フロストマイト"]         = "frost mite",
	-- Reptalon / Kitsune / Kirin / Unicorn / Gaman
	["reptalon"]              = "reptalon",
	["レプタロン"]             = "reptalon",
	["bake kitsune"]          = "bake kitsune",
	["bake-kitsune"]          = "bake kitsune",
	["バケキツネ"]             = "bake kitsune",
	["化け狐"]                 = "bake kitsune",
	["ki-rin"]                = "kirin",
	["kirin"]                 = "kirin",
	["キリン"]                 = "kirin",
	["麒麟"]                   = "kirin",
	["unicorn"]               = "unicorn",
	["ユニコーン"]             = "unicorn",
	["gaman"]                 = "gaman",
	["ガマン"]                 = "gaman",
	-- Modern High-Value Tamables (Triton, Crab, Tiger, Ram, Boura, Dinosaurs)
	["triton"]                = "triton",
	["トリトン"]               = "triton",
	["coconut crab"]          = "coconut crab",
	["ココナッツクラブ"]       = "coconut crab",
	["ossein ram"]            = "ossein ram",
	["オッセインラム"]         = "ossein ram",
	["sabre-toothed tiger"]   = "sabre-toothed tiger",
	["サーベルタイガー"]       = "sabre-toothed tiger",
	["high plains boura"]     = "high plains boura",
	["ハイプレインボウラ"]     = "high plains boura",
	["ruddy boura"]           = "ruddy boura",
	["lowland boura"]         = "lowland boura",
	["najasaurus"]            = "najasaurus",
	["ナジャサウルス"]         = "najasaurus",
	["dimetrosaur"]           = "dimetrosaur",
	["ディメトロサウルス"]     = "dimetrosaur",
	["gallusaurus"]           = "gallusaurus",
	["ガルサウルス"]           = "gallusaurus",
	["triceratops"]           = "triceratops",
	["トリケラトプス"]         = "triceratops",
	["phoenix"]               = "phoenix",
	["フェニックス"]           = "phoenix",
	["dread spider"]          = "dread spider",
	["ドレッドスパイダー"]     = "dread spider",
	["frost spider"]          = "frost spider",
	["フロストスパイダー"]     = "frost spider",
	["frenzied ostard"]       = "frenzied ostard",
	["フレンジードオスタード"] = "frenzied ostard",
	["hell hound"]            = "hell hound",
	["ヘルハウンド"]           = "hell hound",
	["predator hellcat"]      = "predator hellcat",
	["プレデターヘルキャット"] = "predator hellcat",
}

-- Fallback BodyId -> Species Key (resolves species even when pet has a custom player-given name!)
CAH.BodyToSpecies = {
	[277]  = "cu sidhe",
	[116]  = "nightmare",
	[177]  = "nightmare",
	[178]  = "nightmare",
	[179]  = "nightmare",
	[243]  = "hiryu",
	[276]  = "reptalon",
	[1169] = "reptalon",
	[242]  = "rune beetle",
	[169]  = "fire beetle",
	[791]  = "giant beetle",
	[246]  = "bake kitsune",
	[248]  = "gaman",
	[132]  = "kirin",
	[122]  = "unicorn",
	[49]   = "white wyrm",
	[180]  = "white wyrm",
	[106]  = "shadow wyrm",
	[103]  = "serpentine dragon",
	[1412] = "frost mite",
	[1413] = "ossein ram",
	[1424] = "triton",
	[1514] = "coconut crab",
	[1285] = "sabre-toothed tiger",
	[1287] = "sabre-toothed tiger",
	[715]  = "high plains boura",
	[218]  = "frenzied ostard",
	[60]   = "drake",
	[61]   = "drake",
	[11]   = "dread spider",
	[20]   = "frost spider",
	[98]   = "hell hound",
	[127]  = "predator hellcat",
	[1289] = "najasaurus",
	[1286] = "dimetrosaur",
	[1292] = "gallusaurus",
	[1284] = "triceratops",
}

-- Fallback TileArt Icon per species when 3D portrait is unavailable
CAH.SpeciesTileArt = {
	["cu sidhe"]            = 11670,
	["nightmare"]           = 8481,
	["hiryu"]               = 10090,
	["lesser hiryu"]        = 10090,
	["greater dragon"]      = 8406,
	["dragon"]              = 8406,
	["drake"]               = 8406,
	["white wyrm"]          = 8406,
	["shadow wyrm"]         = 8406,
	["frost dragon"]        = 8406,
	["serpentine dragon"]   = 8406,
	["rune beetle"]         = 10095,
	["fire beetle"]         = 9743,
	["giant beetle"]        = 9743,
	["iron beetle"]         = 9743,
	["deathwatch beetle"]   = 10085,
	["frost mite"]          = 9743,
	["reptalon"]            = 11669,
	["bake kitsune"]        = 10083,
	["kirin"]               = 9632,
	["unicorn"]             = 9678,
	["gaman"]               = 10088,
	["triton"]              = 8415,
	["coconut crab"]        = 9743,
	["ossein ram"]          = 8456,
	["sabre-toothed tiger"] = 8473,
	["high plains boura"]   = 18168,
	["frenzied ostard"]     = 8503,
	["najasaurus"]          = 8406,
	["dimetrosaur"]         = 8406,
	["gallusaurus"]         = 8503,
	["triceratops"]         = 18168,
	["phoenix"]             = 8474,
	["dread spider"]        = 9668,
	["frost spider"]        = 9668,
	["hell hound"]          = 8479,
	["predator hellcat"]    = 8473,
	-- General / Wild Animals & Common Tameables (BUG-261: UO official figurine TileArt IDs)
	["brown bear"]          = 8399,
	["black bear"]          = 8472,
	["grizzly bear"]        = 8478,
	["polar bear"]          = 8417,
	["timber wolf"]         = 8482,
	["grey wolf"]           = 8482,
	["white wolf"]          = 8482,
	["dire wolf"]           = 8482,
	["greater mongbat"]     = 8441,
	["mongbat"]             = 8441,
	["cat"]                 = 8475,
	["panther"]             = 8473,
	["cougar"]              = 8473,
	["dog"]                 = 8476,
	["eagle"]               = 8477,
	["llama"]               = 8438,
	["gorilla"]             = 8437,
	["pig"]                 = 8449,
	["boar"]                = 8449,
	["giant rat"]           = 8483,
	["rat"]                 = 8483,
	["slime"]               = 8424,
	["great hart"]          = 8404,
	["hind"]                = 8405,
	["cow"]                 = 8451,
	["bull"]                = 8431,
	["sheep"]               = 8427,
	["goat"]                = 8456,
	["mountain goat"]       = 8456,
	["rabbit"]              = 8485,
	["chicken"]             = 8401,
	["snake"]               = 8444,
	["giant serpent"]       = 8444,
	["alligator"]           = 8410,
	["horse"]               = 8413,
	-- Modern Mounts, Dragons & Pub 118.2 ~ Pub 124 Event Pets
	["clydesdale"]          = 8413,
	["palomino"]            = 8413,
	["war horse"]           = 8413,
	["pack horse"]          = 8413,
	["dread warhorse"]      = 8481,
	["fire steed"]          = 8481,
	["silver steed"]        = 8413,
	["shadowmane"]          = 8481,
	["lasher"]              = 9678,
	["windrunner"]          = 8503,
	["eowmu"]               = 8503,
	["vollem"]              = 11669,
	["wild tiger"]          = 8473,
	["moldering ursine"]    = 8478,
	["flame of kindlehart"] = 8474,
	["spritelight forager"] = 8404,
	["bane dragon"]         = 8406,
	["platinum drake"]      = 8406,
	["crimson drake"]       = 8406,
	["cold drake"]          = 8406,
	["stygian drake"]       = 8406,
	["swamp dragon"]        = 8406,
	["dragon turtle hatchling"] = 8406,
	["dragon wolf"]         = 8482,
	["umbrascale hatchling"]= 8406,
	["juvenile umbrascale"] = 8406,
	["umbrascale ascendant"]= 8406,
	["juvenile manticore"]  = 8473,
	["archaeosaurus"]       = 8406,
	["saurosaurus"]         = 8406,
	["raptor"]              = 8503,
	["myrmidex drone"]      = 9743,
	["myrmidex larvae"]     = 9743,
	["trapdoor spider"]     = 9668,
	["blood fox"]           = 8482,
}

----------------------------------------------------------------
-- 2. Body / Coat / Pattern Variants by Species & BodyId
----------------------------------------------------------------
CAH.BodyVariants = {
	["nightmare"] = {
		[116] = "短毛・標準たてがみ (Original Shorthair #116)",
		[177] = "長毛・フルたてがみ (Longhair Full Mane #177)",
		[178] = "短毛・派生A (Shorthair Variant A #178)",
		[179] = "短毛・派生B (Shorthair Variant B #179)",
	},
	["greater dragon"] = {
		[12]  = "灰色系ボディ (Grey Dragon #12)",
		[59]  = "赤色系ボディ (Red Dragon #59)",
	},
	["dragon"] = {
		[12]  = "灰色系ボディ (Grey Dragon #12)",
		[59]  = "赤色系ボディ (Red Dragon #59)",
	},
	["drake"] = {
		[60]  = "褐色系ボディ (Brown Drake #60)",
		[61]  = "赤色系ボディ (Red Drake #61)",
	},
	["white wyrm"] = {
		[49]  = "竜型・鱗模様 (Scaled Wyrm #49)",
		[180] = "純白 Wyrm 型 (Pure White Wyrm #180)",
	},
	["cu sidhe"] = {
		[277] = "Cu Sidhe 標準毛並み (#277)",
	},
	["hiryu"] = {
		[243] = "Hiryu 標準体型 (#243)",
	},
	["reptalon"] = {
		[276]  = "Reptalon 標準体型 (#276)",
		[1169] = "Reptalon 標準体型 (#1169)",
	},
	["sabre-toothed tiger"] = {
		[1285] = "明色縞模様・オス型 (Light Stripes #1285)",
		[1287] = "暗色縞模様・メス型 (Dark Stripes #1287)",
	},
}

CAH.GenericBodyNames = {
	[12]   = "Dragon (Grey #12)",
	[49]   = "White Wyrm (Scaled #49)",
	[59]   = "Dragon (Red #59)",
	[60]   = "Drake (Brown #60)",
	[61]   = "Drake (Red #61)",
	[103]  = "Serpentine Dragon (#103)",
	[106]  = "Shadow Wyrm (#106)",
	[116]  = "Nightmare 短毛 (#116)",
	[122]  = "Unicorn (#122)",
	[132]  = "Ki-Rin (#132)",
	[169]  = "Fire Beetle (#169)",
	[177]  = "Nightmare 長毛 (#177)",
	[178]  = "Nightmare 短毛A (#178)",
	[179]  = "Nightmare 短毛B (#179)",
	[180]  = "White Wyrm 純白 (#180)",
	[210]  = "Desert Ostard (#210)",
	[218]  = "Frenzied Ostard (#218)",
	[219]  = "Forest Ostard (#219)",
	[242]  = "Rune Beetle (#242)",
	[243]  = "Hiryu (#243)",
	[246]  = "Bake Kitsune (#246)",
	[248]  = "Gaman (#248)",
	[276]  = "Reptalon (#276)",
	[277]  = "Cu Sidhe (#277)",
	[715]  = "High Plains Boura (#715)",
	[791]  = "Giant Beetle (#791)",
	[1169] = "Reptalon (#1169)",
	[1285] = "Sabre-Toothed Tiger 明色 (#1285)",
	[1287] = "Sabre-Toothed Tiger 暗色 (#1287)",
	[1412] = "Frost Mite (#1412)",
	[1413] = "Ossein Ram (#1413)",
	[1424] = "Triton (#1424)",
	[1514] = "Coconut Crab (#1514)",
}

----------------------------------------------------------------
-- 3. Species-Specific Hue Rarity & Spawn Odds (UO-CAH Reference)
--    rarityTier: "Common" | "Uncommon" | "Rare" | "Ultra Rare"
----------------------------------------------------------------
CAH.SpeciesHues = {
	["cu sidhe"] = {
		[0]    = { name = "Original (通常色)",           tier = "Common",     odds = "約 84.6% (6/7)" },
		[2426] = { name = "Agapite (アガパイト・ローズ)", tier = "Uncommon",   odds = "約 2.1% (1/47)" },
		[2218] = { name = "Bronze (ブロンズ)",           tier = "Uncommon",   odds = "約 2.1% (1/47)" },
		[2419] = { name = "Dull Copper (ダルカッパー)",   tier = "Uncommon",   odds = "約 2.1% (1/47)" },
		[2406] = { name = "Grey / Shadow (シャドウ灰)",  tier = "Uncommon",   odds = "約 2.1% (1/47)" },
		[1301] = { name = "Echo Blue (エコーブルー)",    tier = "Uncommon",   odds = "約 2.1% (1/47)" },
		[2220] = { name = "Valorite (ヴァロライト青)",   tier = "Uncommon",   odds = "約 2.1% (1/47)" },
		[1154] = { name = "Ice Blue (アイスブルー)",     tier = "Rare",       odds = "約 0.22% (1/456)" },
		[1201] = { name = "Pink (ピンク)",               tier = "Rare",       odds = "約 0.22% (1/456)" },
		[1652] = { name = "Red (レッド)",                tier = "Rare",       odds = "約 0.22% (1/456)" },
		[1109] = { name = "Black (ブラック)",            tier = "Rare",       odds = "約 0.22% (1/456)" },
		[2213] = { name = "Gold (ゴールド)",             tier = "Rare",       odds = "約 0.22% (1/456)" },
		[2425] = { name = "Deep Agapite (濃アガパイト)", tier = "Rare",       odds = "約 0.22%" },
		[1161] = { name = "Blaze (ブレイズ炎色)",        tier = "Ultra Rare", odds = "約 0.004% (1/23,301)" },
	},
	["hiryu"] = {
		[0]    = { name = "Original (通常色)",              tier = "Common",     odds = "約 58.3%" },
		[2425] = { name = "Agapite (アガパイト)",           tier = "Uncommon",   odds = "約 4.1%" },
		[1284] = { name = "Teal Blue (ティール青緑)",       tier = "Uncommon",   odds = "約 4.1%" },
		[1426] = { name = "Emerald Green (エメラルド緑)",   tier = "Uncommon",   odds = "約 4.1%" },
		[1427] = { name = "Forest Green (フォレスト緑)",    tier = "Uncommon",   odds = "約 4.1%" },
		[1236] = { name = "Royal Blue (ロイヤルブルー)",    tier = "Uncommon",   odds = "約 4.1%" },
		[1355] = { name = "Olive Green (オリーブ緑)",       tier = "Uncommon",   odds = "約 4.1%" },
		[2213] = { name = "Gold (ゴールド)",                tier = "Rare",       odds = "約 1.1%" },
		[1154] = { name = "Ice Blue (アイスブルー)",        tier = "Rare",       odds = "約 1.1%" },
		[1151] = { name = "Cyan / Glacial (シアン氷色)",    tier = "Rare",       odds = "約 0.8%" },
		[1175] = { name = "Charcoal Dark (ダークグレー)",   tier = "Rare",       odds = "約 0.8%" },
		[1153] = { name = "Pure White (ピュアホワイト)",    tier = "Ultra Rare", odds = "極低確率" },
		[1109] = { name = "Shadow Black (シャドウ黒)",      tier = "Ultra Rare", odds = "極低確率" },
		[1157] = { name = "Crimson Red (真紅)",             tier = "Ultra Rare", odds = "極低確率" },
	},
	["nightmare"] = {
		[0]    = { name = "Standard (標準ダーク)",                  tier = "Common",     odds = "標準スポーン" },
		[1107] = { name = "Ash Black (アッシュ黒)",                 tier = "Common",     odds = "標準系" },
		[1108] = { name = "Obsidian Grey (オブシディアン)",         tier = "Common",     odds = "標準系" },
		[1109] = { name = "Jet Black (ジェットブラック)",           tier = "Uncommon",   odds = "標準系" },
		[1175] = { name = "Pure Midnight (濃黒)",                   tier = "Rare",       odds = "低確率" },
		[1910] = { name = "Shiny / Void (シャイニー・ヴォイド)",     tier = "Uncommon",   odds = "Pub 118.1 拡張色" },
		[2764] = { name = "Shogun (ショーグン)",                    tier = "Uncommon",   odds = "Pub 118.1 拡張色" },
		[1194] = { name = "Bloodwood (ブラッドウッド)",             tier = "Rare",       odds = "Pub 118.1 レア色" },
		[2768] = { name = "Decay / Shattered Sanctum (ディケイ)",   tier = "Rare",       odds = "Pub 118.1 極レア" },
		[2753] = { name = "Demonic Forces (デモニック)",            tier = "Ultra Rare", odds = "Pub 118.1 超レア" },
		[1171] = { name = "Enchanted Origin (エンチャンテッド)",    tier = "Ultra Rare", odds = "Pub 118.1 幻レア" },
	},
	["clydesdale"] = {
		[0]    = { name = "Original (通常色)",                      tier = "Common",     odds = "高確率 (Very Common)" },
		[2761] = { name = "Clydesdale Coat A (#2761)",              tier = "Common",     odds = "標準 (Common)" },
		[2763] = { name = "Clydesdale Coat B (#2763)",              tier = "Common",     odds = "標準 (Common)" },
		[2500] = { name = "Ash Grey (#2500)",                       tier = "Uncommon",   odds = "やや稀 (Uncommon)" },
		[2678] = { name = "Dapple Variant (#2678)",                 tier = "Uncommon",   odds = "やや稀 (Uncommon)" },
		[2120] = { name = "Chestnut Variant (#2120)",               tier = "Uncommon",   odds = "やや稀 (Uncommon)" },
		[2659] = { name = "Rare Clydesdale (#2659)",                tier = "Rare",       odds = "低確率 (Rare)" },
		[2605] = { name = "Clydesdale Uber Rare (#2605)",           tier = "Ultra Rare", odds = "超低確率 (Uber / Very Rare)" },
	},
	["umbrascale hatchling"] = {
		[2587] = { name = "Frost-Accent White (#2587)",             tier = "Common",     odds = "均等確率 (Pub 121)" },
		[2781] = { name = "Twilight Orchid (#2781)",                tier = "Common",     odds = "均等確率 (Pub 121)" },
		[2783] = { name = "Umbrascale Purple (#2783)",              tier = "Common",     odds = "均等確率 (Pub 121)" },
		[2784] = { name = "Umbrascale Blue (#2784)",                tier = "Common",     odds = "均等確率 (Pub 121)" },
		[2785] = { name = "Umbrascale Red (#2785)",                 tier = "Common",     odds = "均等確率 (Pub 121)" },
	},
	["juvenile umbrascale"] = {
		[0]    = { name = "Original (通常色)",                      tier = "Common",     odds = "Pub 121 卵孵化" },
		[1157] = { name = "Dark Red / Maroon (#1157)",              tier = "Uncommon",   odds = "Pub 121 卵孵化" },
		[1194] = { name = "Bloodwood (#1194)",                      tier = "Rare",       odds = "Pub 121 卵孵化" },
		[1755] = { name = "Gargoyle Skin (#1755)",                  tier = "Uncommon",   odds = "Pub 121 卵孵化" },
		[2118] = { name = "Leather Red (#2118)",                    tier = "Uncommon",   odds = "Pub 121 卵孵化" },
		[2206] = { name = "Daemon Bone Red (#2206)",                tier = "Uncommon",   odds = "Pub 121 卵孵化" },
		[2715] = { name = "Blue Grey (#2715)",                      tier = "Uncommon",   odds = "Pub 121 卵孵化" },
		[2749] = { name = "Crimson Umbrascale (#2749)",             tier = "Rare",       odds = "Pub 121 卵孵化" },
		[2764] = { name = "Shogun (#2764)",                         tier = "Rare",       odds = "Pub 121 卵孵化" },
		[2767] = { name = "Manticore Blue Green (#2767)",           tier = "Rare",       odds = "Pub 121 卵孵化" },
		[2768] = { name = "Decayed Moss (#2768)",                   tier = "Rare",       odds = "Pub 121 卵孵化" },
		[2772] = { name = "Royal Red (#2772)",                      tier = "Rare",       odds = "Pub 121 卵孵化" },
		[2775] = { name = "Shadowy Void / Tenebris (#2775)",        tier = "Ultra Rare", odds = "Pub 121 超レア" },
		[2781] = { name = "Twilight Orchid (#2781)",                tier = "Rare",       odds = "Pub 121 卵孵化" },
		[2783] = { name = "Umbrascale Purple (#2783)",              tier = "Rare",       odds = "Pub 121 卵孵化" },
		[2784] = { name = "Umbrascale Blue (#2784)",                tier = "Rare",       odds = "Pub 121 卵孵化" },
		[2785] = { name = "Umbrascale Red (#2785)",                 tier = "Rare",       odds = "Pub 121 卵孵化" },
	},
	["spritelight forager"] = {
		[0]    = { name = "Original (通常色)",                      tier = "Common",     odds = "均等確率 (Pub 123)" },
		[2071] = { name = "Spritelight Uber-Rare (#2071)",          tier = "Ultra Rare", odds = "Pub 123 超低確率 (Uber Rare)" },
	},
	["white wyrm"] = {
		[0]    = { name = "Pure White / Scaled (標準白)",   tier = "Common",     odds = "標準スポーン" },
		[1153] = { name = "Glacial White (純白 #1153)",     tier = "Rare",       odds = "低確率" },
	},
}

CAH.GlobalHues = {
	[1150] = { name = "Ice White (アイスホワイト)",       tier = "Rare" },
	[1151] = { name = "Frostwood / Glacial (氷青)",       tier = "Rare" },
	[1152] = { name = "Glacial Ice (グレイシャル)",       tier = "Rare" },
	[1153] = { name = "Pure White (ピュアホワイト)",      tier = "Rare" },
	[1154] = { name = "Ice Blue (アイスブルー)",          tier = "Rare" },
	[1157] = { name = "Blood / Crimson Red (真紅)",       tier = "Rare" },
	[1161] = { name = "Blaze (ブレイズ炎色)",             tier = "Ultra Rare" },
	[1171] = { name = "Enchanted Origin (エンチャンテッド)", tier = "Ultra Rare" },
	[1175] = { name = "Abyssal Charcoal (濃黒灰)",        tier = "Rare" },
	[1193] = { name = "Heartwood Green (ハートウッド緑)", tier = "Rare" },
	[1194] = { name = "Bloodwood Red (ブラッドウッド赤)", tier = "Rare" },
	[1266] = { name = "Royal Sapphire (サファイア青)",    tier = "Rare" },
	[1281] = { name = "Paragon Gold (パラゴン金)",        tier = "Special" },
	[1910] = { name = "Shadow / Void (ヴォイド暗色)",     tier = "Rare" },
	[2071] = { name = "Spritelight Rare (#2071)",         tier = "Ultra Rare" },
	[2075] = { name = "Void Glow (深淵色)",               tier = "Ultra Rare" },
	[2213] = { name = "Valor Gold (ゴールド)",            tier = "Rare" },
	[2219] = { name = "Valorite (ヴァロライト)",          tier = "Uncommon" },
	[2220] = { name = "Valorite Deep (濃ヴァロライト)",   tier = "Uncommon" },
	[2406] = { name = "Shadow Iron (シャドウアイアン)",   tier = "Uncommon" },
	[2413] = { name = "Copper (カッパー)",                tier = "Uncommon" },
	[2418] = { name = "Bronze (ブロンズ)",                tier = "Uncommon" },
	[2419] = { name = "Dull Copper (ダルカッパー)",       tier = "Uncommon" },
	[2425] = { name = "Agapite (アガパイト)",             tier = "Uncommon" },
	[2426] = { name = "Rose Agapite (ローズアガパイト)",  tier = "Uncommon" },
	[2605] = { name = "Clydesdale Uber Rare (#2605)",     tier = "Ultra Rare" },
	[2659] = { name = "Rare Clydesdale (#2659)",          tier = "Rare" },
	[2753] = { name = "Demonic Forces (デモニック)",      tier = "Ultra Rare" },
	[2764] = { name = "Shogun (ショーグン)",              tier = "Rare" },
	[2767] = { name = "Manticore Blue Green (#2767)",     tier = "Rare" },
	[2768] = { name = "Decay / Shattered Sanctum (#2768)", tier = "Rare" },
	[2772] = { name = "Royal Red (#2772)",                tier = "Rare" },
	[2775] = { name = "Shadowy Void / Tenebris (#2775)",  tier = "Ultra Rare" },
	[2781] = { name = "Twilight Orchid (#2781)",          tier = "Rare" },
	[2783] = { name = "Umbrascale Purple (#2783)",        tier = "Rare" },
	[2784] = { name = "Umbrascale Blue (#2784)",          tier = "Rare" },
	[2785] = { name = "Umbrascale Red (#2785)",           tier = "Rare" },
}

----------------------------------------------------------------
-- 4. Wild Spawn Min/Max Ranges & Base Slot Metadata (UO-CAH)
--    tameHalveHits / tameHalveStats: true if UO halves wild Hits/Stats upon taming
----------------------------------------------------------------
CAH.WildRanges = {
	["cu sidhe"] = {
		labelJP = "Cu Sidhe", shortJP = "Cu Sidhe", cat = "mount", baseSlots = 3, maxSlots = 5, minTaming = 101.1,
		tameHalveHits = true, tameHalveStats = true,
		colorGuide = "通常色(84.6%) / Agapite・青・銅等6色(各2.1%) / Ice・黒・金・赤・桃(各0.22%) / Blaze(0.004%)",
		hits = { 1000, 1200 }, stam = { 150, 170 }, mana = { 250, 290 },
		str  = { 1200, 1225 }, dex  = { 150, 170 }, int  = { 250, 285 },
		phys = { 50, 65 }, fire = { 25, 45 }, cold = { 70, 85 }, pois = { 30, 50 }, ener = { 70, 85 },
	},
	["greater dragon"] = {
		labelJP = "Greater Dragon", shortJP = "Greater Dragon", cat = "dragon", baseSlots = 4, maxSlots = 5, minTaming = 104.7,
		tameHalveHits = true, tameHalveStats = true,
		colorGuide = "体型2種: 赤色系ボディ(#59) / 灰色・褐色系ボディ(#12) ※テイム時HP・STR半減",
		hits = { 1000, 2000 }, stam = { 105, 145 }, mana = { 475, 675 },
		str  = { 1025, 1425 }, dex  = { 81, 148 }, int  = { 475, 675 },
		phys = { 60, 85 }, fire = { 65, 90 }, cold = { 40, 55 }, pois = { 40, 60 }, ener = { 50, 75 },
	},
	["nightmare"] = {
		labelJP = "Nightmare", shortJP = "Nightmare", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 95.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "毛並み4種(#116/#177長毛/#178/#179) / Pub 118.1 拡張色: Void(#1910)・Shogun・Bloodwood・Decay・Demonic・Enchanted(#1171)",
		hits = { 298, 315 }, stam = { 86, 105 }, mana = { 86, 125 },
		str  = { 496, 525 }, dex  = { 86, 105 }, int  = { 86, 125 },
		phys = { 55, 65 }, fire = { 30, 40 }, cold = { 30, 40 }, pois = { 30, 40 }, ener = { 20, 30 },
	},
	["rune beetle"] = {
		labelJP = "Rune Beetle", shortJP = "Rune Beetle", cat = "insect", baseSlots = 3, maxSlots = 5, minTaming = 93.9,
		tameHalveHits = true, tameHalveStats = false,
		colorGuide = "標準色スポーン（固有能力: Rune Corruption・毒撃・魔法） ※テイム時HP半減",
		hits = { 310, 360 }, stam = { 121, 170 }, mana = { 375, 450 },
		str  = { 401, 460 }, dex  = { 121, 170 }, int  = { 376, 450 },
		phys = { 40, 65 }, fire = { 35, 50 }, cold = { 35, 50 }, pois = { 75, 95 }, ener = { 40, 60 },
	},
	["triton"] = {
		labelJP = "Triton", shortJP = "Triton", cat = "dragon", baseSlots = 2, maxSlots = 5, minTaming = 102.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "海神の像より召喚（標準青緑色 / イベント特殊色個体あり・高水準初期2スロット）",
		hits = { 390, 440 }, stam = { 150, 180 }, mana = { 150, 200 },
		str  = { 580, 640 }, dex  = { 150, 180 }, int  = { 150, 200 },
		phys = { 65, 75 }, fire = { 40, 50 }, cold = { 70, 80 }, pois = { 55, 65 }, ener = { 50, 60 },
	},
	["hiryu"] = {
		labelJP = "Hiryu", shortJP = "Hiryu", cat = "dragon", baseSlots = 4, maxSlots = 5, minTaming = 98.7,
		tameHalveHits = true, tameHalveStats = true,
		colorGuide = "通常色(58.3%) / 緑・青緑・青・Agapite(各4.1%) / 金・Ice・Cyan(約1%) / 純白・黒・真紅(極稀)",
		hits = { 900, 1100 }, stam = { 170, 270 }, mana = { 60, 65 },
		str  = { 1200, 1410 }, dex  = { 170, 270 }, int  = { 300, 325 },
		phys = { 55, 70 }, fire = { 70, 90 }, cold = { 15, 25 }, pois = { 40, 50 }, ener = { 40, 50 },
	},
	["lesser hiryu"] = {
		labelJP = "Lesser Hiryu", shortJP = "Lesser Hiryu", cat = "dragon", baseSlots = 3, maxSlots = 5, minTaming = 98.7,
		tameHalveHits = true, tameHalveStats = true,
		colorGuide = "通常色 / 緑・青・金等の派生カラーあり ※テイム時HP・STR半減",
		hits = { 300, 380 }, stam = { 170, 270 }, mana = { 60, 65 },
		str  = { 400, 510 }, dex  = { 170, 270 }, int  = { 300, 325 },
		phys = { 45, 55 }, fire = { 60, 80 }, cold = { 5, 15 }, pois = { 30, 40 }, ener = { 30, 40 },
	},
	["reptalon"] = {
		labelJP = "Reptalon", shortJP = "Reptalon", cat = "dragon", baseSlots = 4, maxSlots = 5, minTaming = 101.1,
		tameHalveHits = true, tameHalveStats = true,
		colorGuide = "標準漆黒ボディ（騎乗可能・ブレス＆落馬攻撃） ※テイム時HP・STR半減",
		hits = { 825, 1025 }, stam = { 152, 169 }, mana = { 251, 289 },
		str  = { 1001, 1025 }, dex  = { 152, 169 }, int  = { 251, 289 },
		phys = { 50, 65 }, fire = { 35, 45 }, cold = { 35, 45 }, pois = { 50, 65 }, ener = { 70, 85 },
	},
	["frost mite"] = {
		labelJP = "Frost Mite", shortJP = "Frost Mite", cat = "insect", baseSlots = 1, maxSlots = 5, minTaming = 102.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "氷青甲殻ボディ（初期1スロット・冷気100%打撃・冷気オーラ）",
		hits = { 600, 650 }, stam = { 150, 200 }, mana = { 15, 30 },
		str  = { 1000, 1050 }, dex  = { 150, 200 }, int  = { 15, 30 },
		phys = { 50, 60 }, fire = { 15, 25 }, cold = { 85, 95 }, pois = { 45, 55 }, ener = { 40, 50 },
	},
	["white wyrm"] = {
		labelJP = "White Wyrm", shortJP = "White Wyrm", cat = "dragon", baseSlots = 3, maxSlots = 5, minTaming = 96.3,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "体型2種: 鱗竜型(#49) / 純白 Wyrm 型(#180・レア純白#1153個体あり)",
		hits = { 433, 456 }, stam = { 101, 130 }, mana = { 386, 425 },
		str  = { 721, 760 }, dex  = { 101, 130 }, int  = { 386, 425 },
		phys = { 55, 70 }, fire = { 15, 25 }, cold = { 80, 90 }, pois = { 40, 50 }, ener = { 40, 50 },
	},
	["shadow wyrm"] = {
		labelJP = "Shadow Wyrm", shortJP = "Shadow Wyrm", cat = "dragon", baseSlots = 5, maxSlots = 5, minTaming = 106.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "漆黒 Wyrm 型(#106・初期5スロット)",
		hits = { 560, 600 }, stam = { 43, 62 }, mana = { 488, 620 },
		str  = { 898, 1030 }, dex  = { 43, 62 }, int  = { 488, 620 },
		phys = { 65, 75 }, fire = { 50, 60 }, cold = { 45, 55 }, pois = { 20, 30 }, ener = { 50, 60 },
	},
	["frost dragon"] = {
		labelJP = "Frost Dragon", shortJP = "Frost Dragon", cat = "dragon", baseSlots = 5, maxSlots = 5, minTaming = 104.7,
		tameHalveHits = true, tameHalveStats = true,
		colorGuide = "氷竜カラー（初期5スロット・高冷気抵抗） ※テイム時HP・STR半減",
		hits = { 1200, 1600 }, stam = { 110, 145 }, mana = { 500, 680 },
		str  = { 1100, 1400 }, dex  = { 90, 140 }, int  = { 500, 680 },
		phys = { 65, 85 }, fire = { 25, 45 }, cold = { 75, 95 }, pois = { 45, 60 }, ener = { 50, 70 },
	},
	["dragon"] = {
		labelJP = "Dragon", shortJP = "Dragon", cat = "dragon", baseSlots = 2, maxSlots = 5, minTaming = 93.9,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "体型2種: 赤色系ボディ(#59) / 灰色系ボディ(#12)（初期2スロットから5スロ育成可）",
		hits = { 478, 495 }, stam = { 86, 105 }, mana = { 436, 475 },
		str  = { 796, 825 }, dex  = { 86, 105 }, int  = { 436, 475 },
		phys = { 55, 65 }, fire = { 60, 70 }, cold = { 30, 40 }, pois = { 25, 35 }, ener = { 35, 45 },
	},
	["drake"] = {
		labelJP = "Drake", shortJP = "Drake", cat = "dragon", baseSlots = 2, maxSlots = 5, minTaming = 84.3,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "体型2種: 褐色系(#60) / 赤色系(#61)（Cold Drake / Platinum Drake 派生あり）",
		hits = { 241, 258 }, stam = { 43, 62 }, mana = { 101, 140 },
		str  = { 401, 430 }, dex  = { 133, 152 }, int  = { 101, 140 },
		phys = { 45, 50 }, fire = { 50, 60 }, cold = { 40, 50 }, pois = { 20, 30 }, ener = { 30, 40 },
	},
	["phoenix"] = {
		labelJP = "Phoenix", shortJP = "Phoenix", cat = "dragon", baseSlots = 4, maxSlots = 5, minTaming = 95.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "真紅炎色ボディ（炎オーラ・飛行魔法型・初期4スロット）",
		hits = { 340, 400 }, stam = { 150, 200 }, mana = { 500, 650 },
		str  = { 504, 650 }, dex  = { 202, 300 }, int  = { 504, 700 },
		phys = { 45, 55 }, fire = { 60, 70 }, cold = { 0, 5 }, pois = { 25, 35 }, ener = { 40, 50 },
	},
	["najasaurus"] = {
		labelJP = "Najasaurus", shortJP = "Najasaurus", cat = "insect", baseSlots = 2, maxSlots = 5, minTaming = 102.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Eodon 恐竜（初期2スロット・毒抵抗100%・猛毒能力・縞模様個体差あり）",
		hits = { 720, 825 }, stam = { 150, 175 }, mana = { 130, 160 },
		str  = { 360, 440 }, dex  = { 150, 175 }, int  = { 130, 160 },
		phys = { 45, 55 }, fire = { 35, 45 }, cold = { 35, 45 }, pois = { 100, 100 }, ener = { 35, 45 },
	},
	["dimetrosaur"] = {
		labelJP = "Dimetrosaur", shortJP = "Dimetrosaur", cat = "insect", baseSlots = 3, maxSlots = 5, minTaming = 102.0,
		tameHalveHits = true, tameHalveStats = false,
		colorGuide = "Eodon 背帆竜（初期3スロット・出血＆落馬攻撃） ※テイム時HP半減",
		hits = { 1050, 1200 }, stam = { 150, 175 }, mana = { 110, 150 },
		str  = { 680, 770 }, dex  = { 150, 175 }, int  = { 110, 150 },
		phys = { 60, 70 }, fire = { 50, 60 }, cold = { 35, 45 }, pois = { 45, 55 }, ener = { 40, 50 },
	},
	["gallusaurus"] = {
		labelJP = "Gallusaurus", shortJP = "Gallusaurus", cat = "insect", baseSlots = 3, maxSlots = 5, minTaming = 102.0,
		tameHalveHits = true, tameHalveStats = false,
		colorGuide = "Eodon 羽毛竜（初期3スロット・武士道＆連続攻撃） ※テイム時HP半減",
		hits = { 950, 1100 }, stam = { 160, 190 }, mana = { 150, 200 },
		str  = { 640, 730 }, dex  = { 160, 190 }, int  = { 150, 200 },
		phys = { 55, 65 }, fire = { 40, 50 }, cold = { 40, 50 }, pois = { 50, 60 }, ener = { 40, 50 },
	},
	["triceratops"] = {
		labelJP = "Triceratops", shortJP = "Triceratops", cat = "insect", baseSlots = 3, maxSlots = 5, minTaming = 104.0,
		tameHalveHits = true, tameHalveStats = false,
		colorGuide = "Eodon 角竜（初期3スロット・高物理抵抗） ※テイム時HP半減",
		hits = { 1100, 1250 }, stam = { 140, 165 }, mana = { 110, 140 },
		str  = { 850, 950 }, dex  = { 140, 165 }, int  = { 110, 140 },
		phys = { 65, 75 }, fire = { 40, 50 }, cold = { 40, 50 }, pois = { 50, 60 }, ener = { 40, 50 },
	},
	["sabre-toothed tiger"] = {
		labelJP = "Sabre-Toothed Tiger", shortJP = "Sabre-Toothed Tiger", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 95.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "模様2種: 明色縞模様・オス型(#1285) / 暗色縞模様・メス型(#1287)（騎乗可・初期2スロ）",
		hits = { 320, 365 }, stam = { 140, 165 }, mana = { 135, 165 },
		str  = { 515, 560 }, dex  = { 140, 165 }, int  = { 135, 165 },
		phys = { 55, 65 }, fire = { 35, 45 }, cold = { 40, 55 }, pois = { 35, 50 }, ener = { 35, 55 },
	},
	["ossein ram"] = {
		labelJP = "Ossein Ram", shortJP = "Ossein Ram", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 96.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "骨格大角羊（騎乗可・飛びかかり攻撃・初期2スロット）",
		hits = { 350, 420 }, stam = { 130, 160 }, mana = { 100, 140 },
		str  = { 480, 550 }, dex  = { 130, 160 }, int  = { 100, 140 },
		phys = { 60, 70 }, fire = { 35, 45 }, cold = { 65, 75 }, pois = { 65, 75 }, ener = { 45, 55 },
	},
	["coconut crab"] = {
		labelJP = "Coconut Crab", shortJP = "Coconut Crab", cat = "insect", baseSlots = 1, maxSlots = 5, minTaming = 72.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "初期1スロット（5スロまで育成可・海戦/陸上人気の高コスパ種）",
		hits = { 220, 260 }, stam = { 110, 135 }, mana = { 40, 70 },
		str  = { 320, 370 }, dex  = { 110, 135 }, int  = { 40, 70 },
		phys = { 55, 65 }, fire = { 30, 40 }, cold = { 45, 55 }, pois = { 45, 55 }, ener = { 35, 45 },
	},
	["high plains boura"] = {
		labelJP = "High Plains Boura", shortJP = "High Plains Boura", cat = "insect", baseSlots = 3, maxSlots = 5, minTaming = 95.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Ter Mur 高地種（高物理抵抗・尻尾攻撃・初期3スロット）",
		hits = { 550, 650 }, stam = { 95, 115 }, mana = { 40, 60 },
		str  = { 600, 720 }, dex  = { 95, 115 }, int  = { 40, 60 },
		phys = { 65, 75 }, fire = { 35, 45 }, cold = { 50, 60 }, pois = { 45, 55 }, ener = { 35, 45 },
	},
	["bake kitsune"] = {
		labelJP = "Bake Kitsune", shortJP = "Bake Kitsune", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 80.7,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "徳之島九尾狐（初期2スロット・高魔法＆高炎抵抗）",
		hits = { 301, 350 }, stam = { 126, 145 }, mana = { 376, 475 },
		str  = { 171, 220 }, dex  = { 126, 145 }, int  = { 376, 475 },
		phys = { 40, 60 }, fire = { 70, 90 }, cold = { 40, 60 }, pois = { 40, 60 }, ener = { 40, 60 },
	},
	["unicorn"] = {
		labelJP = "Unicorn", shortJP = "Unicorn", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 95.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "純白一角獣（女性キャラ騎乗可・解毒能力・初期2スロット）",
		hits = { 191, 210 }, stam = { 191, 210 }, mana = { 251, 290 },
		str  = { 296, 325 }, dex  = { 96, 115 }, int  = { 186, 225 },
		phys = { 55, 65 }, fire = { 25, 40 }, cold = { 25, 40 }, pois = { 55, 65 }, ener = { 25, 40 },
	},
	["kirin"] = {
		labelJP = "Ki-Rin", shortJP = "Ki-Rin", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 95.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "東洋霊獣（男性キャラ騎乗可・魔法能力・初期2スロット）",
		hits = { 191, 210 }, stam = { 191, 210 }, mana = { 251, 290 },
		str  = { 296, 325 }, dex  = { 96, 115 }, int  = { 186, 225 },
		phys = { 55, 65 }, fire = { 35, 45 }, cold = { 25, 35 }, pois = { 25, 35 }, ener = { 25, 35 },
	},
	["fire beetle"] = {
		labelJP = "Fire Beetle", shortJP = "Fire Beetle", cat = "insect", baseSlots = 1, maxSlots = 5, minTaming = 93.9,
		tameHalveHits = true, tameHalveStats = true,
		colorGuide = "溶鉱炉虫（騎乗可・移動炉機能・初期1スロット） ※テイム時HP・STR半減",
		hits = { 200, 200 }, stam = { 100, 100 }, mana = { 500, 500 },
		str  = { 300, 300 }, dex  = { 100, 100 }, int  = { 500, 500 },
		phys = { 40, 40 }, fire = { 70, 75 }, cold = { 10, 10 }, pois = { 30, 30 }, ener = { 30, 30 },
	},
	["giant beetle"] = {
		labelJP = "Giant Beetle", shortJP = "Giant Beetle", cat = "insect", baseSlots = 3, maxSlots = 5, minTaming = 29.1,
		tameHalveHits = true, tameHalveStats = true,
		colorGuide = "荷虫（騎乗＋1600ストーン積載バッグ・青甲殻・初期3スロット） ※テイム時HP・STR半減",
		hits = { 200, 200 }, stam = { 100, 100 }, mana = { 500, 500 },
		str  = { 300, 300 }, dex  = { 100, 100 }, int  = { 500, 500 },
		phys = { 40, 40 }, fire = { 20, 30 }, cold = { 20, 30 }, pois = { 20, 30 }, ener = { 20, 30 },
	},
	-- ================================================================
	-- Extended UO-CAH Publish 97~118+ Tamable Catalog (Drakes, Mounts, Eodon, ML/SA/HS)
	-- ================================================================
	["bane dragon"] = {
		labelJP = "Bane Dragon", shortJP = "Bane Dragon", cat = "dragon", baseSlots = 3, maxSlots = 5, minTaming = 107.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "黒甲殻騎乗竜（騎乗可・初期3スロット・要黒晶石餌付け）",
		hits = { 590, 650 }, stam = { 95, 130 }, mana = { 110, 160 },
		str  = { 500, 550 }, dex  = { 95, 130 }, int  = { 110, 160 },
		phys = { 60, 70 }, fire = { 40, 50 }, cold = { 20, 50 }, pois = { 50, 60 }, ener = { 20, 40 },
	},
	["platinum drake"] = {
		labelJP = "Platinum Drake", shortJP = "Platinum Drake", cat = "dragon", baseSlots = 2, maxSlots = 5, minTaming = 84.3,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "白銀〜金属光沢個体（全属性バランス抵抗・初期2スロット）",
		hits = { 350, 420 }, stam = { 110, 140 }, mana = { 150, 220 },
		str  = { 430, 500 }, dex  = { 120, 150 }, int  = { 150, 220 },
		phys = { 50, 60 }, fire = { 45, 55 }, cold = { 45, 55 }, pois = { 45, 55 }, ener = { 45, 55 },
	},
	["crimson drake"] = {
		labelJP = "Crimson Drake", shortJP = "Crimson Drake", cat = "dragon", baseSlots = 2, maxSlots = 5, minTaming = 85.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "真紅系個体（炎・毒・物理派生個体あり・初期2スロット）",
		hits = { 250, 300 }, stam = { 110, 145 }, mana = { 110, 150 },
		str  = { 410, 460 }, dex  = { 130, 155 }, int  = { 110, 150 },
		phys = { 45, 55 }, fire = { 55, 70 }, cold = { 35, 45 }, pois = { 30, 45 }, ener = { 35, 45 },
	},
	["cold drake"] = {
		labelJP = "Cold Drake", shortJP = "Cold Drake", cat = "dragon", baseSlots = 3, maxSlots = 5, minTaming = 96.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "氷青個体（冷気ブレス・高冷気抵抗・初期3スロット）",
		hits = { 410, 470 }, stam = { 110, 145 }, mana = { 150, 200 },
		str  = { 610, 670 }, dex  = { 110, 145 }, int  = { 150, 200 },
		phys = { 50, 65 }, fire = { 25, 35 }, cold = { 75, 85 }, pois = { 40, 50 }, ener = { 40, 50 },
	},
	["dragon turtle hatchling"] = {
		labelJP = "Dragon Turtle Hatchling", shortJP = "Dragon Turtle Hatchling", cat = "dragon", baseSlots = 4, maxSlots = 5, minTaming = 104.0,
		tameHalveHits = true, tameHalveStats = false,
		colorGuide = "Eodon 海竜亀の幼体（高HP・高物理抵抗・初期4スロット） ※テイム時HP半減",
		hits = { 900, 1100 }, stam = { 130, 160 }, mana = { 150, 220 },
		str  = { 650, 750 }, dex  = { 130, 160 }, int  = { 150, 220 },
		phys = { 65, 75 }, fire = { 50, 60 }, cold = { 45, 55 }, pois = { 45, 55 }, ener = { 45, 55 },
	},
	["dragon wolf"] = {
		labelJP = "Dragon Wolf", shortJP = "Dragon Wolf", cat = "dragon", baseSlots = 3, maxSlots = 5, minTaming = 98.7,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "竜狼（群れ本能・初期3スロットから5スロ育成可）",
		hits = { 420, 480 }, stam = { 140, 175 }, mana = { 120, 170 },
		str  = { 540, 620 }, dex  = { 140, 175 }, int  = { 120, 170 },
		phys = { 55, 65 }, fire = { 55, 65 }, cold = { 35, 45 }, pois = { 35, 45 }, ener = { 40, 50 },
	},
	["swamp dragon"] = {
		labelJP = "Swamp Dragon", shortJP = "Swamp Dragon", cat = "mount", baseSlots = 1, maxSlots = 5, minTaming = 93.9,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "湿地竜（Barding 装甲装着で被ダメ軽減・騎乗可・初期1スロット）",
		hits = { 121, 180 }, stam = { 66, 85 }, mana = { 61, 100 },
		str  = { 201, 300 }, dex  = { 66, 85 }, int  = { 61, 100 },
		phys = { 35, 40 }, fire = { 20, 30 }, cold = { 20, 40 }, pois = { 20, 30 }, ener = { 30, 40 },
	},
	["dread warhorse"] = {
		labelJP = "Dread Warhorse", shortJP = "Dread Warhorse", cat = "mount", baseSlots = 3, maxSlots = 5, minTaming = 104.7,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "漆黒冥馬（騎乗可・魔法＆ブレス系・初期3スロット）",
		hits = { 500, 560 }, stam = { 105, 130 }, mana = { 250, 300 },
		str  = { 520, 580 }, dex  = { 105, 130 }, int  = { 250, 300 },
		phys = { 65, 75 }, fire = { 20, 40 }, cold = { 60, 70 }, pois = { 55, 65 }, ener = { 45, 55 },
	},
	["fire steed"] = {
		labelJP = "Fire Steed", shortJP = "Fire Steed", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 106.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "炎馬（騎乗可・群れ本能・高炎抵抗・初期2スロット）",
		hits = { 226, 240 }, stam = { 91, 120 }, mana = { 291, 300 },
		str  = { 376, 400 }, dex  = { 91, 120 }, int  = { 291, 300 },
		phys = { 30, 40 }, fire = { 70, 80 }, cold = { 20, 30 }, pois = { 30, 40 }, ener = { 30, 40 },
	},
	["silver steed"] = {
		labelJP = "Silver Steed", shortJP = "Silver Steed", cat = "mount", baseSlots = 1, maxSlots = 5, minTaming = 103.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "白銀馬（騎乗可・初期1スロット）",
		hits = { 226, 240 }, stam = { 91, 120 }, mana = { 291, 300 },
		str  = { 376, 400 }, dex  = { 91, 120 }, int  = { 291, 300 },
		phys = { 30, 40 }, fire = { 30, 40 }, cold = { 50, 60 }, pois = { 30, 40 }, ener = { 30, 40 },
	},
	["wild tiger"] = {
		labelJP = "Wild Tiger", shortJP = "Wild Tiger", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 98.7,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Eodon 野生虎（通常橙色 / 白色 White / 黒色 Black・騎乗可）",
		hits = { 330, 390 }, stam = { 145, 175 }, mana = { 120, 160 },
		str  = { 510, 580 }, dex  = { 145, 175 }, int  = { 120, 160 },
		phys = { 55, 65 }, fire = { 35, 45 }, cold = { 40, 50 }, pois = { 40, 50 }, ener = { 35, 45 },
	},
	["lasher"] = {
		labelJP = "Lasher", shortJP = "Lasher", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 95.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "一角幻獣馬（騎乗可・初期2スロットから5スロ育成可）",
		hits = { 350, 400 }, stam = { 140, 170 }, mana = { 150, 200 },
		str  = { 480, 540 }, dex  = { 140, 170 }, int  = { 150, 200 },
		phys = { 55, 65 }, fire = { 35, 45 }, cold = { 45, 55 }, pois = { 45, 55 }, ener = { 45, 55 },
	},
	["windrunner"] = {
		labelJP = "Windrunner", shortJP = "Windrunner", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 95.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "嘴竜騎乗獣（騎乗可・初期2スロットから5スロ育成可）",
		hits = { 340, 390 }, stam = { 150, 180 }, mana = { 120, 160 },
		str  = { 460, 520 }, dex  = { 150, 180 }, int  = { 120, 160 },
		phys = { 50, 60 }, fire = { 35, 45 }, cold = { 45, 55 }, pois = { 40, 50 }, ener = { 45, 55 },
	},
	["eowmu"] = {
		labelJP = "Eowmu", shortJP = "Eowmu", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 95.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "大型走鳥騎乗獣（騎乗可・初期2スロットから5スロ育成可）",
		hits = { 340, 390 }, stam = { 150, 180 }, mana = { 120, 160 },
		str  = { 460, 520 }, dex  = { 150, 180 }, int  = { 120, 160 },
		phys = { 50, 60 }, fire = { 35, 45 }, cold = { 45, 55 }, pois = { 40, 50 }, ener = { 45, 55 },
	},
	["palomino"] = {
		labelJP = "Palomino", shortJP = "Palomino", cat = "mount", baseSlots = 1, maxSlots = 5, minTaming = 29.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "黄金たてがみ馬（騎乗可・初期1スロット）",
		hits = { 150, 200 }, stam = { 100, 130 }, mana = { 40, 70 },
		str  = { 250, 320 }, dex  = { 100, 130 }, int  = { 40, 70 },
		phys = { 35, 45 }, fire = { 25, 35 }, cold = { 25, 35 }, pois = { 25, 35 }, ener = { 25, 35 },
	},
	["clydesdale"] = {
		labelJP = "Clydesdale", shortJP = "Clydesdale", cat = "mount", baseSlots = 1, maxSlots = 5, minTaming = 94.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Pub 120 魔法重挽馬（騎乗可・固有 Last Stand 持ち・初期1スロ→最大5スロ / レア色 #2659・超レア #2605）",
		hits = { 151, 200 }, stam = { 131, 150 }, mana = { 101, 150 },
		str  = { 302, 420 }, dex  = { 131, 185 }, int  = { 101, 150 },
		phys = { 40, 50 }, fire = { 35, 45 }, cold = { 30, 40 }, pois = { 30, 40 }, ener = { 30, 40 },
	},
	["vollem"] = {
		labelJP = "Vollem", shortJP = "Vollem", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 0.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "機械結晶獣（結晶から孵化・テイム値0でも制御可・ブレス持ち・初期2スロ）",
		hits = { 295, 315 }, stam = { 85, 105 }, mana = { 85, 125 },
		str  = { 495, 525 }, dex  = { 85, 105 }, int  = { 85, 125 },
		phys = { 55, 65 }, fire = { 30, 40 }, cold = { 30, 40 }, pois = { 30, 40 }, ener = { 20, 30 },
	},
	["iron beetle"] = {
		labelJP = "Iron Beetle", shortJP = "Iron Beetle", cat = "insect", baseSlots = 4, maxSlots = 5, minTaming = 71.1,
		tameHalveHits = true, tameHalveStats = true,
		colorGuide = "採掘甲虫（自動鉱石採掘能力・高物理抵抗・初期4スロット） ※テイム時HP・STR半減",
		hits = { 770, 890 }, stam = { 65, 75 }, mana = { 35, 50 },
		str  = { 760, 890 }, dex  = { 65, 75 }, int  = { 35, 50 },
		phys = { 55, 65 }, fire = { 20, 30 }, cold = { 20, 30 }, pois = { 30, 40 }, ener = { 45, 55 },
	},
	["deathwatch beetle"] = {
		labelJP = "Deathwatch Beetle", shortJP = "Deathwatch Beetle", cat = "insect", baseSlots = 1, maxSlots = 5, minTaming = 41.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "徳之島甲虫（初期1スロット・装甲貫通・毒撃）",
		hits = { 121, 145 }, stam = { 56, 75 }, mana = { 21, 40 },
		str  = { 136, 160 }, dex  = { 56, 75 }, int  = { 21, 40 },
		phys = { 35, 40 }, fire = { 15, 30 }, cold = { 15, 30 }, pois = { 50, 80 }, ener = { 20, 35 },
	},
	["archaeosaurus"] = {
		labelJP = "Archaeosaurus", shortJP = "Archaeosaurus", cat = "insect", baseSlots = 2, maxSlots = 5, minTaming = 98.7,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Eodon 恐竜（初期2スロット・高機動力）",
		hits = { 520, 620 }, stam = { 150, 180 }, mana = { 110, 150 },
		str  = { 520, 600 }, dex  = { 150, 180 }, int  = { 110, 150 },
		phys = { 50, 60 }, fire = { 35, 45 }, cold = { 35, 45 }, pois = { 45, 55 }, ener = { 35, 45 },
	},
	["saurosaurus"] = {
		labelJP = "Saurosaurus", shortJP = "Saurosaurus", cat = "insect", baseSlots = 3, maxSlots = 5, minTaming = 103.0,
		tameHalveHits = true, tameHalveStats = false,
		colorGuide = "Eodon 重装恐竜（初期3スロット・高物理耐久） ※テイム時HP半減",
		hits = { 1050, 1200 }, stam = { 135, 160 }, mana = { 110, 145 },
		str  = { 780, 880 }, dex  = { 135, 160 }, int  = { 110, 145 },
		phys = { 65, 75 }, fire = { 40, 50 }, cold = { 40, 50 }, pois = { 45, 55 }, ener = { 40, 50 },
	},
	["myrmidex larvae"] = {
		labelJP = "Myrmidex Larvae", shortJP = "Myrmidex Larvae", cat = "insect", baseSlots = 1, maxSlots = 5, minTaming = 78.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Eodon 蟻族幼体（初期1スロットから5スロ育成可）",
		hits = { 260, 320 }, stam = { 110, 135 }, mana = { 60, 90 },
		str  = { 300, 360 }, dex  = { 110, 135 }, int  = { 60, 90 },
		phys = { 40, 50 }, fire = { 25, 35 }, cold = { 25, 35 }, pois = { 65, 80 }, ener = { 30, 40 },
	},
	["myrmidex drone"] = {
		labelJP = "Myrmidex Drone", shortJP = "Myrmidex Drone", cat = "insect", baseSlots = 2, maxSlots = 5, minTaming = 93.9,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Eodon 蟻族兵（初期2スロットから5スロ育成可）",
		hits = { 400, 470 }, stam = { 130, 160 }, mana = { 80, 120 },
		str  = { 480, 550 }, dex  = { 130, 160 }, int  = { 80, 120 },
		phys = { 50, 60 }, fire = { 30, 40 }, cold = { 30, 40 }, pois = { 70, 85 }, ener = { 35, 45 },
	},
	["trapdoor spider"] = {
		labelJP = "Trapdoor Spider", shortJP = "Trapdoor Spider", cat = "insect", baseSlots = 2, maxSlots = 5, minTaming = 85.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "潜伏毒蜘蛛（クモ類群れ本能・高毒抵抗・初期2スロット）",
		hits = { 300, 360 }, stam = { 130, 160 }, mana = { 80, 120 },
		str  = { 380, 440 }, dex  = { 130, 160 }, int  = { 80, 120 },
		phys = { 45, 55 }, fire = { 30, 40 }, cold = { 35, 45 }, pois = { 80, 95 }, ener = { 35, 45 },
	},
	["raptor"] = {
		labelJP = "Raptor", shortJP = "Raptor", cat = "insect", baseSlots = 2, maxSlots = 5, minTaming = 107.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Ter Mur 猛禽恐竜（群れ本能・初期2スロット）",
		hits = { 340, 400 }, stam = { 130, 155 }, mana = { 100, 150 },
		str  = { 400, 475 }, dex  = { 130, 155 }, int  = { 100, 150 },
		phys = { 45, 50 }, fire = { 50, 60 }, cold = { 40, 50 }, pois = { 20, 30 }, ener = { 30, 40 },
	},
	["blood fox"] = {
		labelJP = "Blood Fox", shortJP = "Blood Fox", cat = "animal", baseSlots = 1, maxSlots = 5, minTaming = 71.1,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "深紅狐（初期1スロットから5スロ育成可）",
		hits = { 180, 230 }, stam = { 120, 150 }, mana = { 80, 120 },
		str  = { 240, 300 }, dex  = { 120, 150 }, int  = { 80, 120 },
		phys = { 40, 50 }, fire = { 40, 55 }, cold = { 30, 40 }, pois = { 35, 45 }, ener = { 35, 45 },
	},
	-- Publish 118.2 ~ Publish 124 Modern Event & Bestiary Additions (UO-CAH 2026-12)
	["umbrascale hatchling"] = {
		labelJP = "Umbrascale Hatchling", shortJP = "Umbrascale Hatchling", cat = "dragon", baseSlots = 1, maxSlots = 3, minTaming = 84.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Pub 121 竜の卵孵化（初期1スロ→最大3スロ・炎100%・各色均等確率 #2781/#2783/#2784/#2785/#2587）",
		hits = { 185, 185 }, stam = { 150, 150 }, mana = { 200, 200 },
		str  = { 250, 250 }, dex  = { 165, 165 }, int  = { 200, 200 },
		phys = { 55, 55 }, fire = { 65, 65 }, cold = { 30, 30 }, pois = { 25, 25 }, ener = { 50, 50 },
	},
	["juvenile umbrascale"] = {
		labelJP = "Juvenile Umbrascale", shortJP = "Juvenile Umbrascale", cat = "dragon", baseSlots = 3, maxSlots = 5, minTaming = 94.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Pub 121 成熟卵孵化（騎乗可・固有包帯・炎50/エ50・初期3スロ→最大5スロ / Tenebris #2775 超レア）",
		hits = { 450, 450 }, stam = { 150, 150 }, mana = { 300, 300 },
		str  = { 760, 760 }, dex  = { 165, 165 }, int  = { 300, 300 },
		phys = { 60, 60 }, fire = { 60, 60 }, cold = { 50, 50 }, pois = { 50, 50 }, ener = { 50, 50 },
	},
	["umbrascale ascendant"] = {
		labelJP = "Umbrascale Ascendant", shortJP = "Umbrascale Ascendant", cat = "dragon", baseSlots = 4, maxSlots = 5, minTaming = 105.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Pub 121 上位アンブラスケイル（竜の巣マップ出現・初期4〜5スロ→最大5スロ）",
		hits = { 458, 499 }, stam = { 99, 108 }, mana = { 388, 520 },
		str  = { 858, 990 }, dex  = { 99, 108 }, int  = { 388, 520 },
		phys = { 65, 75 }, fire = { 50, 60 }, cold = { 45, 55 }, pois = { 25, 35 }, ener = { 50, 60 },
	},
	["moldering ursine"] = {
		labelJP = "Moldering Ursine", shortJP = "Moldering Ursine", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 96.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Pub 118.2 Shattered Sanctum 騎乗熊（騎乗可・熊群れ本能・初期2スロ→最大5スロ）",
		hits = { 400, 400 }, stam = { 150, 150 }, mana = { 200, 200 },
		str  = { 500, 500 }, dex  = { 165, 165 }, int  = { 200, 200 },
		phys = { 65, 65 }, fire = { 40, 40 }, cold = { 55, 55 }, pois = { 40, 40 }, ener = { 55, 55 },
	},
	["shadowmane"] = {
		labelJP = "Shadowmane", shortJP = "Shadowmane", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 94.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Pub 120 Riftborne 騎乗獣（騎乗可・高抵抗計280・初期2スロ→最大5スロ）",
		hits = { 240, 240 }, stam = { 150, 150 }, mana = { 300, 300 },
		str  = { 240, 240 }, dex  = { 180, 180 }, int  = { 300, 300 },
		phys = { 65, 65 }, fire = { 60, 60 }, cold = { 55, 55 }, pois = { 50, 50 }, ener = { 50, 50 },
	},
	["flame of kindlehart"] = {
		labelJP = "Flame of Kindlehart", shortJP = "Flame of Kindlehart", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 88.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Pub 122 Kindlehart 炎獣（高炎抵抗90%・初期2スロ→最大5スロ）",
		hits = { 410, 410 }, stam = { 150, 150 }, mana = { 300, 300 },
		str  = { 460, 460 }, dex  = { 180, 180 }, int  = { 300, 300 },
		phys = { 60, 60 }, fire = { 90, 90 }, cold = { 30, 30 }, pois = { 40, 40 }, ener = { 50, 50 },
	},
	["spritelight forager"] = {
		labelJP = "Spritelight Forager", shortJP = "Spritelight Forager", cat = "mount", baseSlots = 2, maxSlots = 5, minTaming = 88.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "Pub 123 Spritelight 騎乗獣（高毒抵抗90%・初期2スロ→最大5スロ / #2071 のみ超レア）",
		hits = { 410, 410 }, stam = { 150, 150 }, mana = { 300, 300 },
		str  = { 460, 460 }, dex  = { 180, 180 }, int  = { 300, 300 },
		phys = { 60, 60 }, fire = { 40, 40 }, cold = { 30, 30 }, pois = { 90, 90 }, ener = { 50, 50 },
	},
	["juvenile manticore"] = {
		labelJP = "Juvenile Manticore", shortJP = "Juvenile Manticore", cat = "dragon", baseSlots = 3, maxSlots = 5, minTaming = 102.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "高抵抗マンティコア幼体（初期抵抗計290〜345・初期3スロ→最大5スロ）",
		hits = { 451, 525 }, stam = { 151, 180 }, mana = { 301, 350 },
		str  = { 551, 600 }, dex  = { 151, 180 }, int  = { 301, 350 },
		phys = { 60, 75 }, fire = { 55, 65 }, cold = { 55, 65 }, pois = { 60, 70 }, ener = { 60, 70 },
	},
	["stygian drake"] = {
		labelJP = "Stygian Drake", shortJP = "Stygian Drake", cat = "dragon", baseSlots = 4, maxSlots = 5, minTaming = 102.0,
		tameHalveHits = false, tameHalveStats = false,
		colorGuide = "ステジアンドレイク（初期4スロ→最大5スロ・カラーチャート対応）",
		hits = { 478, 495 }, stam = { 88, 108 }, mana = { 436, 475 },
		str  = { 796, 825 }, dex  = { 88, 108 }, int  = { 436, 475 },
		phys = { 55, 65 }, fire = { 60, 70 }, cold = { 35, 45 }, pois = { 25, 35 }, ener = { 60, 70 },
	},
}

-- Category Definitions for Multi-Page Species Picker
CAH.SpeciesCategories = {
	{ key = "all",    label = "すべて" },
	{ key = "dragon", label = "主力・竜系" },
	{ key = "mount",  label = "騎乗・幻獣" },
	{ key = "insect", label = "虫・恐竜・特殊" },
	{ key = "animal", label = "動物・鳥・一般" },
}

-- Explicit category overrides for the initial 28 species in WildRanges
local BASE_CATEGORY_MAP = {
	["cu sidhe"]            = "mount",
	["greater dragon"]      = "dragon",
	["nightmare"]           = "mount",
	["rune beetle"]         = "insect",
	["triton"]              = "dragon",
	["hiryu"]               = "mount",
	["lesser hiryu"]        = "mount",
	["reptalon"]            = "mount",
	["frost mite"]          = "insect",
	["white wyrm"]          = "dragon",
	["shadow wyrm"]         = "dragon",
	["frost dragon"]        = "dragon",
	["dragon"]              = "dragon",
	["drake"]               = "dragon",
	["phoenix"]             = "dragon",
	["najasaurus"]          = "insect",
	["dimetrosaur"]         = "insect",
	["gallusaurus"]         = "insect",
	["triceratops"]         = "insect",
	["sabre-toothed tiger"] = "mount",
	["ossein ram"]          = "mount",
	["coconut crab"]        = "insect",
	["high plains boura"]   = "insect",
	["bake kitsune"]        = "mount",
	["unicorn"]             = "mount",
	["kirin"]               = "mount",
	["fire beetle"]         = "insect",
	["giant beetle"]        = "insect",
}

-- Official English Name, Slot, Category & Internal Alias Metadata for All Built-in CreaturesDB Tamables
CAH.CreatureJPInfo = {
	["lowland boura"]         = { short = "Lowland Boura",         label = "Lowland Boura",         slots = 2, cat = "insect", aliases = { "ローランドボウラ" } },
	["ruddy boura"]           = { short = "Ruddy Boura",           label = "Ruddy Boura",           slots = 2, cat = "insect", aliases = { "ラディボウラ" } },
	["slith"]                 = { short = "Slith",                 label = "Slith",                 slots = 2, cat = "insect", aliases = { "スリス" } },
	["stone slith"]           = { short = "Stone Slith",           label = "Stone Slith",           slots = 2, cat = "insect", aliases = { "ストーンスリス" } },
	["skree"]                 = { short = "Skree",                 label = "Skree",                 slots = 4, cat = "dragon", aliases = { "スクリー" } },
	["battle chicken lizard"] = { short = "Battle Chicken Lizard", label = "Battle Chicken Lizard", slots = 1, cat = "insect", aliases = { "バトルチキンリザード", "バトルチキン" } },
	["chicken lizard"]        = { short = "Chicken Lizard",        label = "Chicken Lizard",        slots = 1, cat = "insect", aliases = { "チキンリザード" } },
	["frenzied ostard"]       = { short = "Frenzied Ostard",       label = "Frenzied Ostard",       slots = 1, cat = "mount",  aliases = { "フレンジードオスタード", "獰猛なオスタード" } },
	["forest ostard"]         = { short = "Forest Ostard",         label = "Forest Ostard",         slots = 1, cat = "mount",  aliases = { "フォレストオスタード" } },
	["desert ostard"]         = { short = "Desert Ostard",         label = "Desert Ostard",         slots = 1, cat = "mount",  aliases = { "デザートオスタード" } },
	["savage ridgeback"]      = { short = "Savage Ridgeback",      label = "Savage Ridgeback",      slots = 1, cat = "mount",  aliases = { "サベージリッジバック" } },
	["ridgeback"]             = { short = "Ridgeback",             label = "Ridgeback",             slots = 1, cat = "mount",  aliases = { "リッジバック" } },
	["ridable llama"]         = { short = "Ridable Llama",         label = "Ridable Llama",         slots = 1, cat = "mount",  aliases = { "乗用ラマ", "ライダブルラマ" } },
	["llama"]                 = { short = "Llama",                 label = "Llama",                 slots = 1, cat = "mount",  aliases = { "ラマ" } },
	["pack horse"]            = { short = "Pack Horse",            label = "Pack Horse",            slots = 1, cat = "mount",  aliases = { "荷馬", "パックホース" } },
	["pack llama"]            = { short = "Pack Llama",            label = "Pack Llama",            slots = 1, cat = "mount",  aliases = { "荷ラマ", "パックラマ" } },
	["war horse"]             = { short = "War Horse",             label = "War Horse",             slots = 1, cat = "mount",  aliases = { "軍馬", "ウォーホース" } },
	["horse"]                 = { short = "Horse",                 label = "Horse",                 slots = 1, cat = "mount",  aliases = { "馬", "ホース" } },
	["frost spider"]          = { short = "Frost Spider",          label = "Frost Spider",          slots = 1, cat = "insect", aliases = { "フロストスパイダー", "氷蜘蛛" } },
	["wolf spider"]           = { short = "Wolf Spider",           label = "Wolf Spider",           slots = 1, cat = "insect", aliases = { "ウルフスパイダー" } },
	["giant spider"]          = { short = "Giant Spider",          label = "Giant Spider",          slots = 1, cat = "insect", aliases = { "ジャイアントスパイダー", "大蜘蛛" } },
	["scorpion"]              = { short = "Scorpion",              label = "Scorpion",              slots = 1, cat = "insect", aliases = { "サソリ", "スコーピオン" } },
	["giant ice worm"]        = { short = "Giant Ice Worm",        label = "Giant Ice Worm",        slots = 1, cat = "insect", aliases = { "ジャイアントアイスワーム", "アイスワーム" } },
	["lava lizard"]           = { short = "Lava Lizard",           label = "Lava Lizard",           slots = 1, cat = "insect", aliases = { "ラヴァリザード", "溶岩トカゲ" } },
	["giant toad"]            = { short = "Giant Toad",            label = "Giant Toad",            slots = 1, cat = "insect", aliases = { "ジャイアントトード", "大ガマ" } },
	["bullfrog"]              = { short = "Bullfrog",              label = "Bullfrog",              slots = 1, cat = "insect", aliases = { "ブルフロッグ", "ウシガエル" } },
	["snake"]                 = { short = "Snake",                 label = "Snake",                 slots = 1, cat = "insect", aliases = { "ヘビ", "蛇", "スネーク" } },
	["alligator"]             = { short = "Alligator",             label = "Alligator",             slots = 1, cat = "insect", aliases = { "アリゲーター", "ワニ" } },
	["slime"]                 = { short = "Slime",                 label = "Slime",                 slots = 1, cat = "insect", aliases = { "スライム" } },
	["jwilson"]               = { short = "Jwilson",               label = "Jwilson",               slots = 1, cat = "insect", aliases = { "ジェイウィルソン" } },
	["skittering hopper"]     = { short = "Skittering Hopper",     label = "Skittering Hopper",     slots = 1, cat = "insect", aliases = { "スキタリングホッパー" } },
	["imp"]                   = { short = "Imp",                   label = "Imp",                   slots = 2, cat = "insect", aliases = { "インプ" } },
	["greater mongbat"]       = { short = "Greater Mongbat",       label = "Greater Mongbat",       slots = 1, cat = "insect", aliases = { "グレーターモングバット" } },
	["mongbat"]               = { short = "Mongbat",               label = "Mongbat",               slots = 1, cat = "insect", aliases = { "モングバット" } },
	["gaman"]                 = { short = "Gaman",                 label = "Gaman",                 slots = 1, cat = "animal", aliases = { "ガマン" } },
	["predator hellcat"]      = { short = "Predator Hellcat",      label = "Predator Hellcat",      slots = 2, cat = "animal", aliases = { "プレデターヘルキャット" } },
	["hellcat"]               = { short = "Hellcat",               label = "Hellcat",               slots = 2, cat = "animal", aliases = { "ヘルキャット" } },
	["hell hound"]            = { short = "Hell Hound",            label = "Hell Hound",            slots = 2, cat = "animal", aliases = { "ヘルハウンド" } },
	["dire wolf"]             = { short = "Dire Wolf",             label = "Dire Wolf",             slots = 1, cat = "animal", aliases = { "ダイアウルフ" } },
	["white wolf"]            = { short = "White Wolf",            label = "White Wolf",            slots = 1, cat = "animal", aliases = { "ホワイトウルフ", "白狼" } },
	["grey wolf"]             = { short = "Grey Wolf",             label = "Grey Wolf",             slots = 1, cat = "animal", aliases = { "グレイウルフ", "灰色狼" } },
	["timber wolf"]           = { short = "Timber Wolf",           label = "Timber Wolf",           slots = 1, cat = "animal", aliases = { "ティンバーウルフ", "森林狼" } },
	["grizzly bear"]          = { short = "Grizzly Bear",          label = "Grizzly Bear",          slots = 1, cat = "animal", aliases = { "グリズリーベア", "ハイイログマ" } },
	["polar bear"]            = { short = "Polar Bear",            label = "Polar Bear",            slots = 1, cat = "animal", aliases = { "ポーラーベア", "ホッキョクグマ", "白熊" } },
	["brown bear"]            = { short = "Brown Bear",            label = "Brown Bear",            slots = 1, cat = "animal", aliases = { "ブラウンベア", "ヒグマ" } },
	["black bear"]            = { short = "Black Bear",            label = "Black Bear",            slots = 1, cat = "animal", aliases = { "ブラックベア", "ツキノワグマ", "黒熊" } },
	["snow leopard"]          = { short = "Snow Leopard",          label = "Snow Leopard",          slots = 1, cat = "animal", aliases = { "スノーレパード", "ユキヒョウ" } },
	["panther"]               = { short = "Panther",               label = "Panther",               slots = 1, cat = "animal", aliases = { "パンサー", "黒豹" } },
	["cougar"]                = { short = "Cougar",                label = "Cougar",                slots = 1, cat = "animal", aliases = { "クーガー", "ピューマ" } },
	["great hart"]            = { short = "Great Hart",            label = "Great Hart",            slots = 1, cat = "animal", aliases = { "グレートハート", "雄鹿" } },
	["hind"]                  = { short = "Hind",                  label = "Hind",                  slots = 1, cat = "animal", aliases = { "ハインド", "雌鹿" } },
	["bull"]                  = { short = "Bull",                  label = "Bull",                  slots = 1, cat = "animal", aliases = { "ブル", "雄牛" } },
	["cow"]                   = { short = "Cow",                   label = "Cow",                   slots = 1, cat = "animal", aliases = { "ウシ", "牛", "カウ" } },
	["boar"]                  = { short = "Boar",                  label = "Boar",                  slots = 1, cat = "animal", aliases = { "イノシシ", "猪", "ボア" } },
	["pig"]                   = { short = "Pig",                   label = "Pig",                   slots = 1, cat = "animal", aliases = { "ブタ", "豚", "ピッグ" } },
	["goat"]                  = { short = "Goat",                  label = "Goat",                  slots = 1, cat = "animal", aliases = { "ヤギ", "山羊", "ゴート" } },
	["mountain goat"]         = { short = "Mountain Goat",         label = "Mountain Goat",         slots = 1, cat = "animal", aliases = { "マウンテンゴート", "岩山羊" } },
	["sheep"]                 = { short = "Sheep",                 label = "Sheep",                 slots = 1, cat = "animal", aliases = { "ヒツジ", "羊", "シープ" } },
	["walrus"]                = { short = "Walrus",                label = "Walrus",                slots = 1, cat = "animal", aliases = { "セイウチ", "ウォルラス" } },
	["gorilla"]               = { short = "Gorilla",               label = "Gorilla",               slots = 1, cat = "animal", aliases = { "ゴリラ" } },
	["ferret"]                = { short = "Ferret",                label = "Ferret",                slots = 1, cat = "animal", aliases = { "フェレット" } },
	["squirrel"]              = { short = "Squirrel",              label = "Squirrel",              slots = 1, cat = "animal", aliases = { "リス", "スクイレル" } },
	["eagle"]                 = { short = "Eagle",                 label = "Eagle",                 slots = 1, cat = "animal", aliases = { "イーグル", "鷲", "ワシ" } },
	["tropical bird"]         = { short = "Tropical Bird",         label = "Tropical Bird",         slots = 1, cat = "animal", aliases = { "トロピカルバード" } },
	["bird"]                  = { short = "Bird",                  label = "Bird",                  slots = 1, cat = "animal", aliases = { "小鳥", "バード" } },
	["chicken"]               = { short = "Chicken",               label = "Chicken",               slots = 1, cat = "animal", aliases = { "ニワトリ", "鶏", "チキン" } },
	["cat"]                   = { short = "Cat",                   label = "Cat",                   slots = 1, cat = "animal", aliases = { "ネコ", "猫", "キャット" } },
	["dog"]                   = { short = "Dog",                   label = "Dog",                   slots = 1, cat = "animal", aliases = { "イヌ", "犬", "ドッグ" } },
	["jack rabbit"]           = { short = "Jack Rabbit",           label = "Jack Rabbit",           slots = 1, cat = "animal", aliases = { "ジャックラビット", "野ウサギ" } },
	["rabbit"]                = { short = "Rabbit",                label = "Rabbit",                slots = 1, cat = "animal", aliases = { "ウサギ", "兎", "ラビット" } },
	["giant rat"]             = { short = "Giant Rat",             label = "Giant Rat",             slots = 1, cat = "animal", aliases = { "ジャイアントラット", "大ネズミ" } },
	["sewer rat"]             = { short = "Sewer Rat",             label = "Sewer Rat",             slots = 1, cat = "animal", aliases = { "下水ネズミ", "スーワーラット" } },
	["rat"]                   = { short = "Rat",                   label = "Rat",                   slots = 1, cat = "animal", aliases = { "ネズミ", "ラット" } },
}

-- Extra Japanese/English aliases for newly added WildRanges species
local EXTRA_SPECIES_ALIASES = {
	["ベインドラゴン"] = "bane dragon",
	["プラチナドレイク"] = "platinum drake", ["プラチナムドレイク"] = "platinum drake",
	["クリムゾンドレイク"] = "crimson drake",
	["コールドドレイク"] = "cold drake",
	["ドラゴンタートル"] = "dragon turtle hatchling",
	["ドラゴンウルフ"] = "dragon wolf",
	["スワンプドラゴン"] = "swamp dragon", ["armored swamp dragon"] = "swamp dragon",
	["ドレッドウォーホース"] = "dread warhorse",
	["ファイアスティード"] = "fire steed",
	["シルバースティード"] = "silver steed",
	["ワイルドタイガー"] = "wild tiger", ["ホワイトタイガー"] = "wild tiger", ["ブラックタイガー"] = "wild tiger",
	["ラッシャー"] = "lasher",
	["ウィンドランナー"] = "windrunner",
	["イオウム"] = "eowmu",
	["パロミノ"] = "palomino",
	["クライズデール"] = "clydesdale",
	["ヴォレム"] = "vollem",
	["アイアンビートル"] = "iron beetle",
	["デスウォッチビートル"] = "deathwatch beetle",
	["アーケオサウルス"] = "archaeosaurus",
	["サウロサウルス"] = "saurosaurus",
	["ミルミデックス"] = "myrmidex drone",
	["トタテグモ"] = "trapdoor spider", ["トラップドアスパイダー"] = "trapdoor spider",
	["ラプター"] = "raptor",
	["ブラッドフォックス"] = "blood fox",
	["アンブラスケイル幼竜"] = "umbrascale hatchling", ["アンブラスケイルハッチリング"] = "umbrascale hatchling",
	["ジュブナイルアンブラスケイル"] = "juvenile umbrascale", ["アンブラスケイル"] = "juvenile umbrascale",
	["アンブラスケイルアセンダント"] = "umbrascale ascendant",
	["モルダリングアーサイン"] = "moldering ursine",
	["シャドウメイン"] = "shadowmane",
	["フレイムオブキンドルハート"] = "flame of kindlehart", ["キンドルハート"] = "flame of kindlehart",
	["スプライトライトフォレジャー"] = "spritelight forager", ["スプライトライト"] = "spritelight forager",
	["ジュブナイルマンティコア"] = "juvenile manticore", ["マンティコア"] = "juvenile manticore",
	["スティジアンドレイク"] = "stygian drake", ["ステジアンドレイク"] = "stygian drake",
}
for al, sk in pairs(EXTRA_SPECIES_ALIASES) do
	CAH.SpeciesAliases[al] = sk
end
for bKey, bCat in pairs(BASE_CATEGORY_MAP) do
	if CAH.WildRanges[bKey] and not CAH.WildRanges[bKey].cat then
		CAH.WildRanges[bKey].cat = bCat
	end
end

-- Preferred display order for top-tier / popular tamables (CreaturesDB & remaining species auto-append in clean order)
local PRIORITY_SPECIES_ORDER = {
	-- Page 1: Flagship Endgame Pets & Dragons
	"cu sidhe",           "greater dragon",      "nightmare",          "rune beetle",
	"triton",             "juvenile umbrascale", "umbrascale ascendant","umbrascale hatchling",
	"hiryu",              "lesser hiryu",        "reptalon",           "frost mite",
	"white wyrm",         "shadow wyrm",         "frost dragon",       "bane dragon",
	"juvenile manticore", "stygian drake",       "dragon",             "platinum drake",
	"cold drake",         "crimson drake",       "drake",              "phoenix",
	"dragon turtle hatchling", "dragon wolf",    "skree",              "najasaurus",
	"dimetrosaur",        "gallusaurus",         "triceratops",        "saurosaurus",
	"archaeosaurus",
	-- Page 2: Mounts, Mystic Beasts & Beetles/Arachnids
	"clydesdale",         "spritelight forager", "flame of kindlehart","shadowmane",
	"moldering ursine",   "sabre-toothed tiger", "wild tiger",         "ossein ram",
	"lasher",             "windrunner",          "eowmu",              "dread warhorse",
	"fire steed",         "silver steed",        "swamp dragon",       "bake kitsune",
	"unicorn",            "kirin",               "vollem",             "palomino",
	"frenzied ostard",    "forest ostard",       "desert ostard",      "savage ridgeback",
	"ridgeback",          "ridable llama",       "war horse",          "horse",
	"pack horse",         "pack llama",          "fire beetle",        "giant beetle",
	-- Page 3+: Specialized Beetles, Bouras, Spiders, Reptiles & Classic Animals
	"iron beetle",        "deathwatch beetle",   "coconut crab",       "high plains boura",
	"lowland boura",      "ruddy boura",         "raptor",             "myrmidex drone",
	"myrmidex larvae",    "trapdoor spider",     "frost spider",       "wolf spider",
	"giant spider",       "scorpion",            "giant ice worm",     "slith",
	"stone slith",        "battle chicken lizard","chicken lizard",    "blood fox",
	"predator hellcat",   "hellcat",             "hell hound",         "imp",
	"dire wolf",          "white wolf",          "grey wolf",          "timber wolf",
}

CAH.SelectableSpecies = {}
CAH._ByCategoryCache  = nil
CAH._CatalogMerged    = false
CAH._PrelimBuilt      = false
CAH._SortedAliases    = nil

local function ParseDBRangePair(val)
	if not val then
		return nil
	end
	local s = (type(val) == "wstring") and ((Artemis.S and Artemis.S(val)) or WStringToString(val) or "") or tostring(val)
	s = string.gsub(s, ",", ".")
	local a, b = string.match(s, "(%-?%d+%.?%d*)%s*%-%s*(%-?%d+%.?%d*)")
	if a and b then
		return { math.floor(tonumber(a) or 0), math.floor(tonumber(b) or 0) }
	end
	local one = tonumber(string.match(s, "(%-?%d+%.?%d*)"))
	if one then
		local v = math.floor(one)
		return { v, v }
	end
	return nil
end

local SPECIAL_ENGLISH_NAMES = {
	["kirin"]  = "Ki-Rin",
	["ki-rin"] = "Ki-Rin",
}

function CAH.FormatEnglishSpeciesName(rawKey)
	if type(rawKey) ~= "string" or rawKey == "" then
		return ""
	end
	local low = string.lower(rawKey)
	if SPECIAL_ENGLISH_NAMES[low] then
		return SPECIAL_ENGLISH_NAMES[low]
	end
	local formatted = string.gsub(low, "([%a])([%a']*)", function(first, rest)
		return string.upper(first) .. rest
	end)
	return formatted
end

function CAH.EnsureCatalogMerged()
	local hasDB = (type(CreaturesDB) == "table")
	if CAH._CatalogMerged then
		return
	end
	if not hasDB and CAH._PrelimBuilt then
		return
	end
	if hasDB then
		CAH._CatalogMerged = true
	else
		CAH._PrelimBuilt = true
	end

	-- Merge all built-in CreaturesDB tamable species (read-only from Source/CreaturesDB.lua!)
	if hasDB then
		for dbKey, rec in pairs(CreaturesDB) do
			if type(dbKey) == "string" and type(rec) == "table" and type(rec.tamable) == "number" then
				local lowKey = string.lower(dbKey)
				if lowKey ~= "hell hound - red" and lowKey ~= "zombie" then
					local mappedKey = CAH.SpeciesAliases[lowKey] or lowKey
					if not CAH.WildRanges[mappedKey] then
						local jpMeta = CAH.CreatureJPInfo[lowKey]
						local enFallback = CAH.FormatEnglishSpeciesName(lowKey)
						local dispEN = (jpMeta and jpMeta.label) or enFallback
						local shrtEN = (jpMeta and jpMeta.short) or enFallback
						local catTag = (jpMeta and jpMeta.cat) or "animal"
						local bSlots = (jpMeta and jpMeta.slots) or 1
						local isHalf = (rec.halfstat == true)
						CAH.WildRanges[lowKey] = {
							labelJP        = dispEN,
							shortJP        = shrtEN,
							cat            = catTag,
							baseSlots      = bSlots,
							maxSlots       = 5,
							minTaming      = tonumber(rec.tamable) or 0.0,
							tameHalveHits  = isHalf,
							tameHalveStats = isHalf,
							colorGuide     = string.format("標準スポーン種（初期%dスロット → 最大5スロ育成可%s）", bSlots, isHalf and " / テイム時ステ半減" or ""),
							hits           = ParseDBRangePair(rec.hits)     or { 50, 100 },
							stam           = ParseDBRangePair(rec.stamina)  or { 50, 100 },
							mana           = ParseDBRangePair(rec.mana)     or { 0, 50 },
							str            = ParseDBRangePair(rec.str)      or { 50, 100 },
							dex            = ParseDBRangePair(rec.dex)      or { 50, 100 },
							int            = ParseDBRangePair(rec.int)      or { 10, 50 },
							phys           = ParseDBRangePair(rec.physical) or { 15, 25 },
							fire           = ParseDBRangePair(rec.fire)     or { 0, 15 },
							cold           = ParseDBRangePair(rec.cold)     or { 0, 15 },
							pois           = ParseDBRangePair(rec.poison)   or { 0, 15 },
							ener           = ParseDBRangePair(rec.energy)   or { 0, 15 },
						}
						CAH.SpeciesAliases[lowKey] = lowKey
						if jpMeta and type(jpMeta.aliases) == "table" then
							for _, jpAl in ipairs(jpMeta.aliases) do
								CAH.SpeciesAliases[string.lower(jpAl)] = lowKey
							end
						end
					end
				end
			end
		end
	end

	-- Also register CreatureJPInfo aliases even if CreaturesDB wasn't loaded yet
	for cKey, jpMeta in pairs(CAH.CreatureJPInfo) do
		if CAH.WildRanges[cKey] and type(jpMeta.aliases) == "table" then
			for _, jpAl in ipairs(jpMeta.aliases) do
				CAH.SpeciesAliases[string.lower(jpAl)] = cKey
			end
		end
	end

	-- Build ordered SelectableSpecies + per-category lists (O(1) cached)
	local allList = {}
	local byCat = {
		all    = allList,
		dragon = {},
		mount  = {},
		insect = {},
		animal = {},
	}
	local added = {}
	local function pushSpecies(spKey)
		if not spKey or added[spKey] or not CAH.WildRanges[spKey] then
			return
		end
		added[spKey] = true
		table.insert(allList, spKey)
		local c = CAH.WildRanges[spKey].cat or "animal"
		if not byCat[c] then
			byCat[c] = {}
		end
		table.insert(byCat[c], spKey)
	end

	for _, pk in ipairs(PRIORITY_SPECIES_ORDER) do
		pushSpecies(pk)
	end

	local remaining = {}
	for k, _ in pairs(CAH.WildRanges) do
		if not added[k] then
			table.insert(remaining, k)
		end
	end
	table.sort(remaining, function(a, b)
		local ta = tonumber(CAH.WildRanges[a].minTaming) or 0
		local tb = tonumber(CAH.WildRanges[b].minTaming) or 0
		if math.abs(ta - tb) > 0.05 then
			return ta > tb
		end
		return a < b
	end)
	for _, rk in ipairs(remaining) do
		pushSpecies(rk)
	end

	CAH.SelectableSpecies = allList
	CAH._ByCategoryCache  = byCat
	CAH._SortedAliases    = nil -- invalidate alias cache once so newly merged JP/EN aliases are sorted
end

function CAH.GetSelectableSpeciesList(catKey)
	CAH.EnsureCatalogMerged()
	local cat = (type(catKey) == "string" and catKey ~= "") and catKey or "all"
	if CAH._ByCategoryCache and CAH._ByCategoryCache[cat] then
		return CAH._ByCategoryCache[cat]
	end
	return CAH.SelectableSpecies
end

local function GetSortedAliases()
	CAH.EnsureCatalogMerged()
	if CAH._SortedAliases then
		return CAH._SortedAliases
	end
	local list = {}
	for alias, key in pairs(CAH.SpeciesAliases) do
		table.insert(list, { alias = alias, key = key, len = string.len(alias) })
	end
	table.sort(list, function(a, b)
		if a.len ~= b.len then
			return a.len > b.len
		end
		return a.alias < b.alias
	end)
	CAH._SortedAliases = list
	return list
end

----------------------------------------------------------------
-- 5. Pure Lookup Helpers (Zero Allocations in Hot Loops)
----------------------------------------------------------------
function CAH.NormalizeCreatureName(rawName)
	if type(rawName) ~= "string" or rawName == "" then
		return ""
	end
	local s = string.lower(rawName)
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

function CAH.ResolveSpeciesKey(rawName, bodyId, curSlots, maxHits)
	CAH.EnsureCatalogMerged()
	local norm = CAH.NormalizeCreatureName(rawName)
	if norm ~= "" then
		if CAH.SpeciesAliases[norm] then
			return CAH.SpeciesAliases[norm]
		end
		if CAH.WildRanges[norm] then
			return norm
		end
		local sorted = GetSortedAliases()
		for i = 1, #sorted do
			local rec = sorted[i]
			if rec.len >= 3 and string.find(norm, rec.alias, 1, true) then
				return rec.key
			end
		end
		if CreaturesDB and CreaturesDB[norm] then
			return norm
		end
	end

	bodyId = tonumber(bodyId) or 0
	if bodyId == 12 or bodyId == 59 then
		local sl = tonumber(curSlots) or 0
		local mh = tonumber(maxHits) or 0
		if sl >= 4 or mh >= 500 then
			return "greater dragon"
		end
		return "dragon"
	end
	if bodyId > 0 and CAH.BodyToSpecies[bodyId] then
		return CAH.BodyToSpecies[bodyId]
	end
	return nil
end

function CAH.GetSpeciesDisplayName(speciesKey)
	if not speciesKey or speciesKey == "" then
		return nil
	end
	CAH.EnsureCatalogMerged()
	local wr = CAH.WildRanges[speciesKey]
	if wr and wr.labelJP then
		return wr.labelJP
	end
	if CreaturesDB and CreaturesDB[speciesKey] then
		return CAH.FormatEnglishSpeciesName(speciesKey)
	end
	return CAH.FormatEnglishSpeciesName(speciesKey)
end

function CAH.GetSpeciesShortName(speciesKey)
	if not speciesKey or speciesKey == "" then
		return nil
	end
	CAH.EnsureCatalogMerged()
	local wr = CAH.WildRanges[speciesKey]
	if wr then
		return wr.shortJP or wr.labelJP
	end
	return CAH.FormatEnglishSpeciesName(speciesKey)
end

function CAH.GetSpeciesColorGuide(speciesKey)
	if not speciesKey or speciesKey == "" then
		return nil
	end
	CAH.EnsureCatalogMerged()
	local wr = CAH.WildRanges[speciesKey]
	if wr and wr.colorGuide then
		return wr.colorGuide
	end
	return nil
end

function CAH.BuildSpeciesTooltip(speciesKey)
	local lines = {}
	if speciesKey and speciesKey ~= "" then
		local wr = CAH.GetWildRangeTable(speciesKey)
		if wr then
			table.insert(lines, "【参照種族: " .. tostring(wr.labelJP or speciesKey) .. "】")
			if wr.baseSlots then
				local halveNote = (wr.tameHalveHits or wr.tameHalveStats) and " / テイム時ステ半減種" or " / テイム時半減なし"
				table.insert(lines, string.format("・初期スロット: %d → 最大 %d  |  標準要テイム: %.1f%s",
					tonumber(wr.baseSlots) or 1, tonumber(wr.maxSlots) or 5, tonumber(wr.minTaming) or 0, halveNote))
			end
			if wr.hits and wr.str and wr.dex and wr.int then
				table.insert(lines, string.format("・野生ステ範囲: HP %d~%d / STR %d~%d / DEX %d~%d / INT %d~%d",
					wr.hits[1], wr.hits[2], wr.str[1], wr.str[2], wr.dex[1], wr.dex[2], wr.int[1], wr.int[2]))
			end
			if wr.phys and wr.fire and wr.cold and wr.pois and wr.ener then
				table.insert(lines, string.format("・野生抵抗範囲: 物%d~%d / 炎%d~%d / 冷%d~%d / 毒%d~%d / エ%d~%d",
					wr.phys[1], wr.phys[2], wr.fire[1], wr.fire[2], wr.cold[1], wr.cold[2], wr.pois[1], wr.pois[2], wr.ener[1], wr.ener[2]))
			end
			if wr.colorGuide then
				table.insert(lines, "・カラー/体型傾向: " .. wr.colorGuide)
			end
		end
		local sh = CAH.SpeciesHues[speciesKey]
		if type(sh) == "table" then
			table.insert(lines, "・主なカラー出現率 (UO-CAH):")
			local hueIds = {}
			for hId, _ in pairs(sh) do
				table.insert(hueIds, hId)
			end
			table.sort(hueIds)
			for _, hId in ipairs(hueIds) do
				local info = sh[hId]
				if info then
					local hTag = (hId > 0) and string.format("Hue #%d", hId) or "通常色"
					table.insert(lines, string.format("   - %s (%s): %s [%s]", tostring(info.name), hTag, tostring(info.odds or ""), tostring(info.tier or "Common")))
				end
			end
		end
		table.insert(lines, "")
	end
	table.insert(lines, CAH.CreditFullDesc)
	return table.concat(lines, "\n")
end

function CAH.LookupAppearanceInfo(speciesKey, bodyId, hueId)
	bodyId = tonumber(bodyId) or 0
	hueId  = tonumber(hueId) or 0

	-- 1. Body / Coat Pattern Name
	local bodyDesc = nil
	if speciesKey and CAH.BodyVariants[speciesKey] and CAH.BodyVariants[speciesKey][bodyId] then
		bodyDesc = CAH.BodyVariants[speciesKey][bodyId]
	elseif bodyId > 0 and CAH.GenericBodyNames[bodyId] then
		bodyDesc = CAH.GenericBodyNames[bodyId]
	elseif bodyId > 0 then
		bodyDesc = "標準体型 (Body #" .. tostring(bodyId) .. ")"
	else
		bodyDesc = "体型未取得"
	end

	-- 2. Hue Common Name, Rarity Tier & Spawn Odds
	local hueEntry = nil
	if speciesKey and CAH.SpeciesHues[speciesKey] then
		hueEntry = CAH.SpeciesHues[speciesKey][hueId]
	end
	if not hueEntry and hueId > 0 then
		hueEntry = CAH.GlobalHues[hueId]
	end

	local colorName, tier, odds, isKnownHue
	if hueEntry then
		colorName  = hueEntry.name
		tier       = hueEntry.tier or "Common"
		odds       = hueEntry.odds or (hueId > 0 and "特殊スポーン色" or "標準")
		isKnownHue = true
	elseif hueId == 0 then
		colorName  = "通常色 (Original Hue #0)"
		tier       = "Common"
		odds       = "標準"
		isKnownHue = true
	else
		colorName  = "未登録特殊カラー (Hue #" .. tostring(hueId) .. ")"
		tier       = "Rare"
		odds       = "辞書未登録の特殊色"
		isKnownHue = false
	end

	return bodyDesc, colorName, tier, odds, isKnownHue
end

CAH._DBFallbackCache = {}

function CAH.GetWildRangeTable(speciesKey)
	if not speciesKey or speciesKey == "" then
		return nil
	end
	CAH.EnsureCatalogMerged()
	if CAH.WildRanges[speciesKey] then
		return CAH.WildRanges[speciesKey]
	end
	if CAH._DBFallbackCache[speciesKey] ~= nil then
		return CAH._DBFallbackCache[speciesKey] or nil
	end
	if CreaturesDB and CreaturesDB[speciesKey] then
		local db = CreaturesDB[speciesKey]
		local built = {
			labelJP = CAH.FormatEnglishSpeciesName(speciesKey),
			hits    = ParseDBRangePair(db.hits),
			stam    = ParseDBRangePair(db.stamina),
			mana    = ParseDBRangePair(db.mana),
			str     = ParseDBRangePair(db.str),
			dex     = ParseDBRangePair(db.dex),
			int     = ParseDBRangePair(db.int),
			phys    = ParseDBRangePair(db.physical),
			fire    = ParseDBRangePair(db.fire),
			cold    = ParseDBRangePair(db.cold),
			pois    = ParseDBRangePair(db.poison),
			ener    = ParseDBRangePair(db.energy),
		}
		CAH._DBFallbackCache[speciesKey] = built
		return built
	end
	CAH._DBFallbackCache[speciesKey] = false
	return nil
end

-- Computes UO-CAH style Wild Spawn Intensity % (0.0% .. 100.0%) and effective min/max per stat
function CAH.EvaluateWildIntensity(speciesKey, loreModel)
	local wr = CAH.GetWildRangeTable(speciesKey)
	if not wr or type(loreModel) ~= "table" then
		return nil, nil, false
	end

	local maxHits = tonumber(loreModel.hitsMax) or 0
	local strVal  = tonumber(loreModel.str) or 0
	local curSlot = tonumber(loreModel.slotsCur) or 0
	local baseSl  = tonumber(wr.baseSlots) or 0

	-- Detect post-tame stat halving (e.g. tamed Cu Sidhe has 500..600 HP vs wild 1000..1200 HP)
	local hitsScale = 1.0
	local statScale = 1.0
	if wr.tameHalveHits and wr.hits and maxHits > 0 and maxHits < (wr.hits[1] * 0.85) then
		hitsScale = 0.5
	end
	if wr.tameHalveStats and wr.str and strVal > 0 and strVal < (wr.str[1] * 0.85) then
		statScale = 0.5
	end

	local isHalvedTame = (hitsScale < 1.0 or statScale < 1.0)
	local isTrainedBeyondWild = (baseSl > 0 and curSlot > baseSl)

	local eff = {
		hits = wr.hits and { math.floor(wr.hits[1] * hitsScale + 0.5), math.floor(wr.hits[2] * hitsScale + 0.5) } or nil,
		stam = wr.stam and { math.floor(wr.stam[1] * statScale + 0.5), math.floor(wr.stam[2] * statScale + 0.5) } or nil,
		mana = wr.mana and { math.floor(wr.mana[1] * statScale + 0.5), math.floor(wr.mana[2] * statScale + 0.5) } or nil,
		str  = wr.str  and { math.floor(wr.str[1]  * statScale + 0.5), math.floor(wr.str[2]  * statScale + 0.5) } or nil,
		dex  = wr.dex  and { math.floor(wr.dex[1]  * statScale + 0.5), math.floor(wr.dex[2]  * statScale + 0.5) } or nil,
		int  = wr.int  and { math.floor(wr.int[1]  * statScale + 0.5), math.floor(wr.int[2]  * statScale + 0.5) } or nil,
		phys = wr.phys,
		fire = wr.fire,
		cold = wr.cold,
		pois = wr.pois,
		ener = wr.ener,
		minTaming = wr.minTaming,
		baseSlots = wr.baseSlots,
		maxSlots  = wr.maxSlots,
	}

	-- Weighted UO-CAH intensity formula: Hits*3.0, Stam/Mana*0.5, STR/DEX/INT*0.5, Resists*3.0
	local minPts, maxPts, curPts = 0, 0, 0
	local function addMetric(val, pair, weight)
		val = tonumber(val)
		if not val or val <= 0 or not pair or not pair[1] or not pair[2] or pair[2] <= 0 then
			return
		end
		minPts = minPts + (pair[1] * weight)
		maxPts = maxPts + (pair[2] * weight)
		curPts = curPts + (val * weight)
		if val > pair[2] + 5 then
			isTrainedBeyondWild = true
		end
	end

	addMetric(loreModel.hitsMax, eff.hits, 3.0)
	addMetric(loreModel.stamMax, eff.stam, 0.5)
	addMetric(loreModel.manaMax, eff.mana, 0.5)
	addMetric(loreModel.str,     eff.str,  0.5)
	addMetric(loreModel.dex,     eff.dex,  0.5)
	addMetric(loreModel.int,     eff.int,  0.5)
	addMetric(loreModel.resPhys, eff.phys, 3.0)
	addMetric(loreModel.resFire, eff.fire, 3.0)
	addMetric(loreModel.resCold, eff.cold, 3.0)
	addMetric(loreModel.resPois, eff.pois, 3.0)
	addMetric(loreModel.resEner, eff.ener, 3.0)

	local pct = nil
	if maxPts > minPts then
		pct = ((curPts - minPts) / (maxPts - minPts)) * 100.0
		if pct < 0 then pct = 0 end
		if pct > 150 then pct = 150 end
	elseif maxPts > 0 then
		pct = 100.0
	end

	return pct, eff, isTrainedBeyondWild, isHalvedTame
end

Artemis.PetLoreCAH = CAH
