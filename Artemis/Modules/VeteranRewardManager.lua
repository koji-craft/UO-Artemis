----------------------------------------------------------------
-- Artemis Veteran Reward Manager & Hybrid Browser
-- File: Modules/VeteranRewardManager.lua
--
-- 100% Lua via Artemis.UI (Zero extra XML files!).
-- Features:
--   1. Intercepts Veteran Reward server gumps:
--        452 (VeteranRewardMain: login prompt -> auto-upgrades to 453)
--        403 (SixMonthsReward: 6-month prompt -> auto-upgrades to 453)
--        453 (VeteranRewardCategories: main category & item browser)
--   2. Parks the live server gump in memory (ToShow = 0) instead of
--      sending Cancel on right-click / close, keeping the session alive
--      so the player can reopen it at any time from SettingsMenu!
--   3. Hybrid Plan B + Plan A 1-Click Switch:
--        Plan B: Modern 2-pane Artemis browser with large crisp text,
--                category filter, bilingual JP/EN keyword search, and
--                UO TileArt item icons.
--        Plan A: Instant 0ms / zero-packet switch to the authentic
--                original server GenericGump via 1 button click.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.VeteranReward = Artemis.VeteranReward or {}

local VRM = Artemis.VeteranReward
VeteranRewardManager = VRM

----------------------------------------------------------------
-- 1. Constants & Runtime State
----------------------------------------------------------------
VRM.WindowName       = "ArtemisVeteranRewardWindow"
VRM.NoticeWindowName = "ArtemisVetRewardNoticeWindow"

VRM.WIN_W = 824
VRM.WIN_H = 532

VRM.NOTICE_W = 468
VRM.NOTICE_H = 224

VRM.GUMP_MAIN       = 452
VRM.GUMP_CATEGORIES = 453
VRM.GUMP_CONFIRM    = 454
VRM.GUMP_SIX_MONTHS = 403

VRM.SCALE_CHOICES = { 0.70, 0.80, 0.90, 1.00 }
VRM.DEFAULT_SCALE = 1.00

VRM.CAT_SLOTS  = 10
VRM.ITEM_SLOTS = 7

VRM.CONFIG_FILE             = "logs/artemis_vetreward.dat"
VRM._GlobalFileLoaded       = false
VRM._PerCharFileMap         = VRM._PerCharFileMap or {}
VRM._PerCharOrder           = VRM._PerCharOrder or {}
VRM._CharSettingsLoaded     = false
VRM._SyncedCharKey          = nil
VRM._DisplayStyleCached     = nil
VRM._CachedStyleCharKey     = nil
VRM._UserSetStyleInSession  = nil
VRM._AutoShowCached         = nil
VRM._CachedAutoCharKey      = nil
VRM._UserSetAutoInSession   = nil
VRM._CachedScale            = nil
VRM._CachedScaleCharKey     = nil
VRM._UserSetScaleInSession  = nil
VRM._UpgradedPromptWins     = VRM._UpgradedPromptWins or {}
VRM._PendingPromptPress     = VRM._PendingPromptPress or {}
VRM._Pending403DialogTicks  = 0
VRM._UserApprovedPrompt     = false
VRM._StandardSessionActive  = false
VRM._UserParkedInSession    = false
VRM._ParkedHintShown        = false
VRM._IconScratch            = VRM._IconScratch or {}

VRM.ViewMode             = "standard" -- "standard" (Plan A / Original: Default) | "custom" (Plan B)
VRM.InitialPromptHandled = false
VRM.HasParkedReward      = false
VRM.EverReceivedInSession = false
VRM.PendingOpenCustom    = false
VRM.WaitingConfirmResult = false
VRM.WaitingConfirmSince  = 0

-- Parsed Gump 453 Model
VRM.HeaderStatusText     = ""
VRM.Categories           = {}
VRM.SavedCategories      = {}
VRM.Items                = {}
VRM.FilteredItems        = {}
VRM.ActiveCatIndex       = 1
VRM.CatPage              = 1
VRM.ItemPage             = 1
VRM.SearchQuery          = ""
VRM._LastEditText        = nil
VRM._LastParseSig        = ""
VRM._RescanTicks         = 0
VRM._PendingSubCatLabel  = nil

-- Control button references in the current raw Gump 453
VRM.CancelBtnWin         = nil
VRM.BackBtnWin           = nil
VRM.CatPrevBtnWin        = nil
VRM.CatNextBtnWin        = nil
VRM.ItemPrevBtnWin       = nil
VRM.ItemNextBtnWin       = nil

----------------------------------------------------------------
-- 2. 4-Tier Precision UO TileArt Icon & Bilingual Search Resolver
--    Tier 1a: EXACT_TID_REWARD_MAP (O(1) Cliloc ID -> exact tileId & hueId)
--    Tier 1b: TidToItemTileId (Direct UO 3-band Item-Name Cliloc formula)
--    Tier 1c: Lazy one-time LocalizedStrings.uop GetStringFromTid reverse map
--    Tier 2 : Specificity-ordered bilingual JP/EN item & shard-shield rules
--    Tier 3 : Category-appropriate fallback sprite
----------------------------------------------------------------

-- Exact Official Veteran Reward Cliloc IDs -> { tile, hue, extra }
local EXACT_TID_REWARD_MAP = {
	-- Dye Tubs
	[1006008] = { tile = 4011,  hue = 0,    extra = "special dye tub スペシャル染め桶 特殊染め桶" },
	[1006047] = { tile = 4011,  hue = 0,    extra = "furniture dye tub 家具染め桶" },
	[1006052] = { tile = 4011,  hue = 0,    extra = "leather dye tub 革染め桶 レザー染め桶" },
	[1049740] = { tile = 4011,  hue = 0,    extra = "runebook dye tub ルーンブック染め桶" },
	[1049741] = { tile = 4011,  hue = 0,    extra = "statuette dye tub スタチュー染め桶 彫像染め桶" },
	[1080399] = { tile = 4011,  hue = 0,    extra = "metallic cloth dye tub メタリック布染め桶" },
	[1150067] = { tile = 4011,  hue = 2500, extra = "metallic leather dye tub メタリック革染め桶" },
	[1153495] = { tile = 4011,  hue = 2500, extra = "metallic dye tub メタリック染め桶" },

	-- Cloaks, Robes, Dresses & Gargish Robes (Exact RewardSystem.cs hues)
	-- Bronze (0x0972 = 2418)
	[1006009] = { tile = 5397,  hue = 2418, extra = "bronze cloak ブロンズ クローク マント" },
	[1041286] = { tile = 5397,  hue = 2418, extra = "bronze cloak ブロンズ クローク マント" },
	[1006010] = { tile = 7939,  hue = 2418, extra = "bronze robe ブロンズ ローブ" },
	[1041287] = { tile = 7939,  hue = 2418, extra = "bronze robe ブロンズ ローブ" },
	[1080366] = { tile = 7937,  hue = 2418, extra = "bronze plain dress ブロンズ プレーンドレス ドレス" },
	[1113874] = { tile = 16386, hue = 2418, extra = "bronze gargish fancy robe ブロンズ ガーゴイル ファンシーローブ" },
	[1113875] = { tile = 16384, hue = 2418, extra = "bronze gargish robe ブロンズ ガーゴイル ローブ" },
	-- Copper (0x096D = 2413)
	[1006011] = { tile = 5397,  hue = 2413, extra = "copper cloak カッパー 銅 クローク マント" },
	[1041288] = { tile = 5397,  hue = 2413, extra = "copper cloak カッパー 銅 クローク マント" },
	[1006012] = { tile = 7939,  hue = 2413, extra = "copper robe カッパー 銅 ローブ" },
	[1041289] = { tile = 7939,  hue = 2413, extra = "copper robe カッパー 銅 ローブ" },
	[1080367] = { tile = 7937,  hue = 2413, extra = "copper plain dress カッパー 銅 ドレス" },
	[1113876] = { tile = 16386, hue = 2413, extra = "copper gargish fancy robe カッパー ガーゴイル ファンシーローブ" },
	[1113877] = { tile = 16384, hue = 2413, extra = "copper gargish robe カッパー ガーゴイル ローブ" },
	-- Agapite (0x0979 = 2425)
	[1006013] = { tile = 5397,  hue = 2425, extra = "agapite cloak アガパイト クローク マント" },
	[1041290] = { tile = 5397,  hue = 2425, extra = "agapite cloak アガパイト クローク マント" },
	[1006014] = { tile = 7939,  hue = 2425, extra = "agapite robe アガパイト ローブ" },
	[1041291] = { tile = 7939,  hue = 2425, extra = "agapite robe アガパイト ローブ" },
	[1080368] = { tile = 7937,  hue = 2425, extra = "agapite plain dress アガパイト ドレス" },
	[1113878] = { tile = 16386, hue = 2425, extra = "agapite gargish fancy robe アガパイト ガーゴイル ファンシーローブ" },
	[1113879] = { tile = 16384, hue = 2425, extra = "agapite gargish robe アガパイト ガーゴイル ローブ" },
	-- Golden (0x08A5 = 2213)
	[1006015] = { tile = 5397,  hue = 2213, extra = "golden cloak ゴールド 金 クローク マント" },
	[1041292] = { tile = 5397,  hue = 2213, extra = "golden cloak ゴールド 金 クローク マント" },
	[1006016] = { tile = 7939,  hue = 2213, extra = "golden robe ゴールド 金 ローブ" },
	[1041293] = { tile = 7939,  hue = 2213, extra = "golden robe ゴールド 金 ローブ" },
	[1080369] = { tile = 7937,  hue = 2213, extra = "golden plain dress ゴールド 金 ドレス" },
	[1113880] = { tile = 16386, hue = 2213, extra = "golden gargish fancy robe ゴールド ガーゴイル ファンシーローブ" },
	[1113881] = { tile = 16384, hue = 2213, extra = "golden gargish robe ゴールド ガーゴイル ローブ" },
	-- Verite (0x089F = 2207)
	[1006017] = { tile = 5397,  hue = 2207, extra = "verite cloak ヴェライト クローク マント" },
	[1041294] = { tile = 5397,  hue = 2207, extra = "verite cloak ヴェライト クローク マント" },
	[1006018] = { tile = 7939,  hue = 2207, extra = "verite robe ヴェライト ローブ" },
	[1041295] = { tile = 7939,  hue = 2207, extra = "verite robe ヴェライト ローブ" },
	[1080370] = { tile = 7937,  hue = 2207, extra = "verite plain dress ヴェライト ドレス" },
	[1113882] = { tile = 16386, hue = 2207, extra = "verite gargish fancy robe ヴェライト ガーゴイル ファンシーローブ" },
	[1113883] = { tile = 16384, hue = 2207, extra = "verite gargish robe ヴェライト ガーゴイル ローブ" },
	-- Valorite (0x08AB = 2219)
	[1006020] = { tile = 5397,  hue = 2219, extra = "valorite cloak ヴァロライト クローク マント" },
	[1041296] = { tile = 5397,  hue = 2219, extra = "valorite cloak ヴァロライト クローク マント" },
	[1006021] = { tile = 7939,  hue = 2219, extra = "valorite robe ヴァロライト ローブ" },
	[1041297] = { tile = 7939,  hue = 2219, extra = "valorite robe ヴァロライト ローブ" },
	[1080371] = { tile = 7937,  hue = 2219, extra = "valorite plain dress ヴァロライト ドレス" },
	[1113884] = { tile = 16386, hue = 2219, extra = "valorite gargish fancy robe ヴァロライト ガーゴイル ファンシーローブ" },
	[1113885] = { tile = 16384, hue = 2219, extra = "valorite gargish robe ヴァロライト ガーゴイル ローブ" },
	-- Dark Gray (0x0497 = 1175)
	[1049725] = { tile = 5397,  hue = 1175, extra = "dark gray cloak ダークグレイ ダークグレー クローク" },
	[1049757] = { tile = 5397,  hue = 1175, extra = "dark gray cloak ダークグレイ ダークグレー クローク" },
	[1049726] = { tile = 7939,  hue = 1175, extra = "dark gray robe ダークグレイ ダークグレー ローブ" },
	[1049756] = { tile = 7939,  hue = 1175, extra = "dark gray robe ダークグレイ ダークグレー ローブ" },
	[1080374] = { tile = 7937,  hue = 1175, extra = "dark gray plain dress ダークグレイ ドレス" },
	[1113886] = { tile = 16386, hue = 1175, extra = "dark gray gargish fancy robe ダークグレイ ガーゴイル ファンシーローブ" },
	[1113887] = { tile = 16384, hue = 1175, extra = "dark gray gargish robe ダークグレイ ガーゴイル ローブ" },
	-- Ice Green (0x047F = 1151)
	[1049727] = { tile = 5397,  hue = 1151, extra = "ice green cloak アイスグリーン クローク" },
	[1049759] = { tile = 5397,  hue = 1151, extra = "ice green cloak アイスグリーン クローク" },
	[1049728] = { tile = 7939,  hue = 1151, extra = "ice green robe アイスグリーン ローブ" },
	[1049758] = { tile = 7939,  hue = 1151, extra = "ice green robe アイスグリーン ローブ" },
	[1080372] = { tile = 7937,  hue = 1151, extra = "ice green plain dress アイスグリーン ドレス" },
	[1113888] = { tile = 16386, hue = 1151, extra = "ice green gargish fancy robe アイスグリーン ガーゴイル ファンシーローブ" },
	[1113889] = { tile = 16384, hue = 1151, extra = "ice green gargish robe アイスグリーン ガーゴイル ローブ" },
	-- Ice Blue (0x0482 = 1154)
	[1049729] = { tile = 5397,  hue = 1154, extra = "ice blue cloak アイスブルー クローク" },
	[1049761] = { tile = 5397,  hue = 1154, extra = "ice blue cloak アイスブルー クローク" },
	[1049730] = { tile = 7939,  hue = 1154, extra = "ice blue robe アイスブルー ローブ" },
	[1049760] = { tile = 7939,  hue = 1154, extra = "ice blue robe アイスブルー ローブ" },
	[1080373] = { tile = 7937,  hue = 1154, extra = "ice blue plain dress アイスブルー ドレス" },
	[1113890] = { tile = 16386, hue = 1154, extra = "ice blue gargish fancy robe アイスブルー ガーゴイル ファンシーローブ" },
	[1113891] = { tile = 16384, hue = 1154, extra = "ice blue gargish robe アイスブルー ガーゴイル ローブ" },
	-- Jet Black (0x0001 = 1)
	[1049731] = { tile = 5397,  hue = 1,    extra = "jet black cloak ジェットブラック 黒 クローク" },
	[1049763] = { tile = 5397,  hue = 1,    extra = "jet black cloak ジェットブラック 黒 クローク" },
	[1049732] = { tile = 7939,  hue = 1,    extra = "jet black robe ジェットブラック 黒 ローブ" },
	[1049762] = { tile = 7939,  hue = 1,    extra = "jet black robe ジェットブラック 黒 ローブ" },
	[1080377] = { tile = 7937,  hue = 1,    extra = "jet black plain dress ジェットブラック 黒 ドレス" },
	[1113892] = { tile = 16386, hue = 1,    extra = "jet black gargish fancy robe ジェットブラック ガーゴイル ファンシーローブ" },
	[1113893] = { tile = 16384, hue = 1,    extra = "jet black gargish robe ジェットブラック ガーゴイル ローブ" },
	-- Ice White (0x047E = 1150)
	[1049733] = { tile = 5397,  hue = 1150, extra = "ice white cloak アイスホワイト 白 クローク" },
	[1049765] = { tile = 5397,  hue = 1150, extra = "ice white cloak アイスホワイト 白 クローク" },
	[1049734] = { tile = 7939,  hue = 1150, extra = "ice white robe アイスホワイト 白 ローブ" },
	[1049764] = { tile = 7939,  hue = 1150, extra = "ice white robe アイスホワイト 白 ローブ" },
	[1080376] = { tile = 7937,  hue = 1150, extra = "ice white plain dress アイスホワイト 白 ドレス" },
	[1113894] = { tile = 16386, hue = 1150, extra = "ice white gargish fancy robe アイスホワイト ガーゴイル ファンシーローブ" },
	[1113895] = { tile = 16384, hue = 1150, extra = "ice white gargish robe アイスホワイト ガーゴイル ローブ" },
	-- Fire (0x0489 = 1161)
	[1049735] = { tile = 5397,  hue = 1161, extra = "fire cloak ファイア 炎 クローク" },
	[1049767] = { tile = 5397,  hue = 1161, extra = "fire cloak ファイア 炎 クローク" },
	[1049736] = { tile = 7939,  hue = 1161, extra = "fire robe ファイア 炎 ローブ" },
	[1049766] = { tile = 7939,  hue = 1161, extra = "fire robe ファイア 炎 ローブ" },
	[1080375] = { tile = 7937,  hue = 1161, extra = "fire plain dress ファイア 炎 ドレス" },
	[1113896] = { tile = 16386, hue = 1161, extra = "fire gargish fancy robe ファイア ガーゴイル ファンシーローブ" },
	[1113897] = { tile = 16384, hue = 1161, extra = "fire gargish robe ファイア ガーゴイル ローブ" },
	-- Pink (0x0490 = 1168)
	[1080382] = { tile = 5397,  hue = 1168, extra = "pink cloak ピンク クローク" },
	[1080380] = { tile = 7939,  hue = 1168, extra = "pink robe ピンク ローブ" },
	[1080378] = { tile = 7937,  hue = 1168, extra = "pink plain dress ピンク ドレス" },
	[1113898] = { tile = 16386, hue = 1168, extra = "pink gargish fancy robe ピンク ガーゴイル ファンシーローブ" },
	[1113899] = { tile = 16384, hue = 1168, extra = "pink gargish robe ピンク ガーゴイル ローブ" },
	-- Crimson (0x0485 = 1157)
	[1080383] = { tile = 5397,  hue = 1157, extra = "crimson cloak クリムゾン 深紅 クローク" },
	[1080381] = { tile = 7939,  hue = 1157, extra = "crimson robe クリムゾン 深紅 ローブ" },
	[1080379] = { tile = 7937,  hue = 1157, extra = "crimson plain dress クリムゾン 深紅 ドレス" },
	[1113900] = { tile = 16386, hue = 1157, extra = "crimson gargish fancy robe クリムゾン ガーゴイル ファンシーローブ" },
	[1113901] = { tile = 16384, hue = 1157, extra = "crimson gargish robe クリムゾン ガーゴイル ローブ" },
	-- Forest Green (0x04A9 = 1193)
	[1113902] = { tile = 5397,  hue = 1193, extra = "forest green cloak フォレストグリーン 深緑 クローク" },
	[1113903] = { tile = 7939,  hue = 1193, extra = "forest green robe フォレストグリーン 深緑 ローブ" },
	[1113904] = { tile = 7937,  hue = 1193, extra = "forest green plain dress フォレストグリーン 深緑 ドレス" },
	[1113905] = { tile = 16386, hue = 1193, extra = "forest green gargish fancy robe フォレストグリーン ガーゴイル ファンシーローブ" },
	[1113906] = { tile = 16384, hue = 1193, extra = "forest green gargish robe フォレストグリーン ガーゴイル ローブ" },
	-- Royal Blue (0x0538 = 1336)
	[1113910] = { tile = 5397,  hue = 1336, extra = "royal blue cloak ロイヤルブルー クローク" },
	[1113911] = { tile = 7939,  hue = 1336, extra = "royal blue robe ロイヤルブルー ローブ" },
	[1113912] = { tile = 7937,  hue = 1336, extra = "royal blue plain dress ロイヤルブルー ドレス" },
	[1113913] = { tile = 16386, hue = 1336, extra = "royal blue gargish fancy robe ロイヤルブルー ガーゴイル ファンシーローブ" },
	[1113914] = { tile = 16384, hue = 1336, extra = "royal blue gargish robe ロイヤルブルー ガーゴイル ローブ" },

	-- Miscellaneous / Utility Rewards (その他)
	[1076155] = { tile = 13043, hue = 0,    extra = "red soulstone レッドソウルストーン スキル保存" },
	[1076158] = { tile = 13048, hue = 0,    extra = "weapon engraving tool 武器刻印ツール" },
	[1080523] = { tile = 2474,  hue = 71,   extra = "commodity deed box 商品引換ボックス コモディティ" },
	[1080524] = { tile = 2474,  hue = 71,   extra = "commodity deed box 商品引換ボックス コモディティ" },
	[1113814] = { tile = 17094, hue = 0,    extra = "ethereal retouching tool レタッチツール エセリアル" },
	[1076156] = { tile = 16571, hue = 0,    extra = "house-to-house teleporter ハウス間テレポーター 転送" },
	[1113917] = { tile = 16571, hue = 0,    extra = "house-to-house teleporter ハウス間テレポーター 転送" },
	[1114916] = { tile = 16571, hue = 0,    extra = "house-to-house teleporter ハウス間テレポーター 転送" },
	[1113945] = { tile = 18059, hue = 0,    extra = "crystal portal クリスタルの転送台 クリスタルポータル ムーンゲート" },
	[1150074] = { tile = 18058, hue = 2601, extra = "corrupted crystal portal 背徳のクリスタル転送台 ダンジョン転送" },
	[1113953] = { tile = 3705,  hue = 2958, extra = "allegiance pouch chaos order banner 忠誠のポーチ バナー" },
	[1113954] = { tile = 3705,  hue = 2958, extra = "allegiance pouch chaos order banner 忠誠のポーチ バナー" },
	[1123603] = { tile = 39579, hue = 0,    extra = "coral the owl コーラル フクロウ タウンクライヤー" },
	[1151769] = { tile = 4230,  hue = 2575, extra = "bracelet of binding 結合のブレスレット バインディング" },
	[1098160] = { tile = 19288, hue = 0,    extra = "seed box 種箱 シードボックス 園芸" },
	[1098161] = { tile = 19288, hue = 0,    extra = "seed box 種箱 シードボックス 園芸" },
	[1156371] = { tile = 39960, hue = 0,    extra = "auction safe オークション金庫 金庫" },
	[1156431] = { tile = 39960, hue = 0,    extra = "auction safe オークション金庫 金庫" },
	[1158880] = { tile = 41482, hue = 0,    extra = "embroidery tool 刺繍ツール 刺しゅうツール" },

	-- Ethereal Mounts (エセリアル騎乗生物)
	[1006019] = { tile = 8413,  hue = 0,    extra = "ethereal horse エセリアル ホース 馬 騎乗" },
	[1041298] = { tile = 8413,  hue = 0,    extra = "ethereal horse エセリアル ホース 馬 騎乗" },
	[1006050] = { tile = 8501,  hue = 0,    extra = "ethereal ostard エセリアル オスタード 騎乗" },
	[1041299] = { tile = 8501,  hue = 0,    extra = "ethereal ostard エセリアル オスタード 騎乗" },
	[1006051] = { tile = 8438,  hue = 0,    extra = "ethereal llama エセリアル ラマ 騎乗" },
	[1041300] = { tile = 8438,  hue = 0,    extra = "ethereal llama エセリアル ラマ 騎乗" },
	[1049745] = { tile = 9678,  hue = 0,    extra = "ethereal unicorn エセリアル ユニコーン 騎乗" },
	[1049746] = { tile = 9632,  hue = 0,    extra = "ethereal ki-rin kirin エセリアル キリン 麒麟 騎乗" },
	[1049747] = { tile = 9749,  hue = 0,    extra = "ethereal ridgeback エセリアル リッジバック 騎乗" },
	[1049748] = { tile = 9743,  hue = 0,    extra = "ethereal beetle エセリアル ビートル 甲虫 騎乗" },
	[1049749] = { tile = 9753,  hue = 0,    extra = "ethereal swamp dragon エセリアル スワンプドラゴン 騎乗" },
	[1074816] = { tile = 11676, hue = 0,    extra = "charger of the fallen チャージャー 骸骨馬 騎乗" },
	[1075187] = { tile = 11676, hue = 0,    extra = "charger of the fallen チャージャー 骸骨馬 騎乗" },
	[1076159] = { tile = 8417,  hue = 0,    extra = "rideable polar bear シロクマ 白熊 ポーラーベア 騎乗" },
	[1080386] = { tile = 11670, hue = 0,    extra = "ethereal cu sidhe エセリアル クーシー 騎乗" },
	[1113813] = { tile = 10090, hue = 0,    extra = "ethereal hiryu エセリアル ヒリュウ 飛竜 騎乗" },
	[1113812] = { tile = 11669, hue = 0,    extra = "ethereal reptalon エセリアル レプタロン 騎乗" },
	[1113908] = { tile = 11669, hue = 0,    extra = "ethereal reptalon エセリアル レプタロン 騎乗" },
	[1150006] = { tile = 18168, hue = 0,    extra = "ethereal boura エセリアル ボウラ 騎乗" },
	[1154589] = { tile = 38980, hue = 0,    extra = "ethereal tiger エセリアル タイガー 虎 騎乗" },
	[1155723] = { tile = 16381, hue = 0,    extra = "ethereal ancient hell hound エセリアル エンシェントヘルハウンド 騎乗" },
	[1157081] = { tile = 40406, hue = 0,    extra = "ethereal tarantula エセリアル タランチュラ 蜘蛛 騎乗" },
	[1157214] = { tile = 40501, hue = 0,    extra = "ethereal lasher エセリアル ラッシャー ユニコーン 騎乗" },
	[1157995] = { tile = 40976, hue = 0,    extra = "ethereal serpentine dragon エセリアル サーペンタインドラゴン 騎乗" },
	[1159423] = { tile = 42324, hue = 0,    extra = "ethereal war boar エセリアル ウォーボア 猪 騎乗" },

	-- Monster Statuettes (スタチュー)
	[1006024] = { tile = 8410,  hue = 0,    extra = "crocodile statuette クロコダイル ワニ 像 スタチュー" },
	[1041249] = { tile = 8410,  hue = 0,    extra = "crocodile statuette クロコダイル ワニ 像 スタチュー" },
	[1006025] = { tile = 8403,  hue = 0,    extra = "daemon statuette デーモン 像 スタチュー" },
	[1041250] = { tile = 8403,  hue = 0,    extra = "daemon statuette デーモン 像 スタチュー" },
	[1006026] = { tile = 8406,  hue = 0,    extra = "dragon statuette ドラゴン 竜 像 スタチュー" },
	[1041251] = { tile = 8406,  hue = 0,    extra = "dragon statuette ドラゴン 竜 像 スタチュー" },
	[1006027] = { tile = 8407,  hue = 0,    extra = "earth elemental statuette アースエレメンタル 土エレ 像" },
	[1041252] = { tile = 8407,  hue = 0,    extra = "earth elemental statuette アースエレメンタル 土エレ 像" },
	[1006028] = { tile = 8408,  hue = 0,    extra = "ettin statuette エティン 像 スタチュー" },
	[1041253] = { tile = 8408,  hue = 0,    extra = "ettin statuette エティン 像 スタチュー" },
	[1006029] = { tile = 8409,  hue = 0,    extra = "gargoyle statuette ガーゴイル 像 スタチュー" },
	[1041254] = { tile = 8409,  hue = 0,    extra = "gargoyle statuette ガーゴイル 像 スタチュー" },
	[1006030] = { tile = 8437,  hue = 0,    extra = "gorilla statuette ゴリラ 像 スタチュー" },
	[1041255] = { tile = 8437,  hue = 0,    extra = "gorilla statuette ゴリラ 像 スタチュー" },
	[1006031] = { tile = 8440,  hue = 0,    extra = "lich statuette リッチ 像 スタチュー" },
	[1041256] = { tile = 8440,  hue = 0,    extra = "lich statuette リッチ 像 スタチュー" },
	[1006032] = { tile = 8414,  hue = 0,    extra = "lizardman statuette リザードマン 像 スタチュー" },
	[1041257] = { tile = 8414,  hue = 0,    extra = "lizardman statuette リザードマン 像 スタチュー" },
	[1006033] = { tile = 8415,  hue = 0,    extra = "ogre statuette オーガ 像 スタチュー" },
	[1041258] = { tile = 8415,  hue = 0,    extra = "ogre statuette オーガ 像 スタチュー" },
	[1006034] = { tile = 8416,  hue = 0,    extra = "orc statuette オーク 像 スタチュー" },
	[1041259] = { tile = 8416,  hue = 0,    extra = "orc statuette オーク 像 スタチュー" },
	[1006035] = { tile = 8419,  hue = 0,    extra = "ratman statuette ラットマン 像 スタチュー" },
	[1041260] = { tile = 8419,  hue = 0,    extra = "ratman statuette ラットマン 像 スタチュー" },
	[1006036] = { tile = 8423,  hue = 0,    extra = "skeleton statuette スケルトン 骸骨 像 スタチュー" },
	[1041261] = { tile = 8423,  hue = 0,    extra = "skeleton statuette スケルトン 骸骨 像 スタチュー" },
	[1006037] = { tile = 8425,  hue = 0,    extra = "troll statuette トロル トロール 像 スタチュー" },
	[1041262] = { tile = 8425,  hue = 0,    extra = "troll statuette トロル トロール 像 スタチュー" },
	[1006038] = { tile = 8451,  hue = 0,    extra = "cow statuette 牛 カウ 像 スタチュー" },
	[1041263] = { tile = 8451,  hue = 0,    extra = "cow statuette 牛 カウ 像 スタチュー" },
	[1006039] = { tile = 8428,  hue = 0,    extra = "zombie statuette ゾンビ 像 スタチュー" },
	[1041264] = { tile = 8428,  hue = 0,    extra = "zombie statuette ゾンビ 像 スタチュー" },
	[1006040] = { tile = 8438,  hue = 0,    extra = "llama statuette ラマ 像 スタチュー" },
	[1041265] = { tile = 8438,  hue = 0,    extra = "llama statuette ラマ 像 スタチュー" },
	[1049742] = { tile = 8499,  hue = 0,    extra = "ophidian statuette オフィディアン 像 スタチュー" },
	[1049743] = { tile = 8442,  hue = 0,    extra = "reaper statuette リーパー 像 スタチュー" },
	[1049744] = { tile = 8441,  hue = 0,    extra = "mongbat statuette モングバット 像 スタチュー" },
	[1049768] = { tile = 8436,  hue = 0,    extra = "gazer statuette ゲイザー 像 スタチュー" },
	[1049769] = { tile = 8435,  hue = 0,    extra = "fire elemental statuette ファイアエレメンタル 火エレ 像" },
	[1049770] = { tile = 8482,  hue = 0,    extra = "wolf statuette ウルフ 狼 像 スタチュー" },
	[1080520] = { tile = 9659,  hue = 0,    extra = "harrower statuette ハロウワー 像 スタチュー" },
	[1080521] = { tile = 9616,  hue = 0,    extra = "efreet statuette イフリート 像 スタチュー" },
	[1113800] = { tile = 8492,  hue = 0,    extra = "terathan matriarch statuette テラサン マトリアーク 像" },
	[1113801] = { tile = 17063, hue = 0,    extra = "fire ant statuette ファイアアント 火蟻 像" },
	[1096928] = { tile = 18056, hue = 0,    extra = "black cat statuette 黒猫 ブラックキャット 像" },
	[1097968] = { tile = 19096, hue = 0,    extra = "santa statuette サンタ 像" },
	[1029747] = { tile = 9747,  hue = 0,    extra = "plague beast statuette プレイグビースト 像" },
	[1031651] = { tile = 11651, hue = 0,    extra = "dread horn statuette ドレッドホーン 像" },
	[1153592] = { tile = 19462, hue = 0,    extra = "virtuebane statuette ヴァーチューベイン 像" },
	[1153593] = { tile = 19463, hue = 0,    extra = "navrey night-eyes statuette ナヴレイ 蜘蛛 像" },
	[1153594] = { tile = 19464, hue = 0,    extra = "exodus statuette エクソダス 像" },
	[1155745] = { tile = 9781,  hue = 0,    extra = "platinum dragon statuette プラチナドラゴン 像" },
	[1155746] = { tile = 9775,  hue = 0,    extra = "flesh renderer statuette フレッシュレンダラー 像" },
	[1155747] = { tile = 9760,  hue = 0,    extra = "crystal elemental statuette クリスタルエレメンタル 像" },
	[1155748] = { tile = 9778,  hue = 0,    extra = "dark father statuette ダークファーザー 像" },
	[1156367] = { tile = 38984, hue = 0,    extra = "dragon turtle statuette ドラゴンタートル 亀 像" },
	[1157078] = { tile = 40429, hue = 0,    extra = "t-rex statuette ティラノサウルス 恐竜 像" },
	[1157079] = { tile = 40420, hue = 0,    extra = "zipactriotl statuette ジパクトリオトル 像" },
	[1157080] = { tile = 40374, hue = 0,    extra = "myrmidex queen statuette マーミデックス クイーン 像" },
	[1157991] = { tile = 40780, hue = 0,    extra = "stratos statuette ストラトス 風 タイタン 像" },
	[1157992] = { tile = 40777, hue = 0,    extra = "hydros statuette ハイドロス 水 タイタン 像" },
	[1157993] = { tile = 40781, hue = 0,    extra = "pyros statuette パイロス 炎 タイタン 像" },
	[1157994] = { tile = 40865, hue = 0,    extra = "lithos statuette リソス 大地 タイタン 像" },
	[1158875] = { tile = 41584, hue = 0,    extra = "krampus statuette クランプス 像" },
	[1158876] = { tile = 41585, hue = 0,    extra = "krampus minion statuette クランプス ミニオン 像" },
	[1158877] = { tile = 41414, hue = 0,    extra = "khal ankur statuette カル・アンクール 像" },
	[1159417] = { tile = 8449,  hue = 0,    extra = "pig statuette 豚 ピッグ 像" },
	[1159418] = { tile = 9600,  hue = 0,    extra = "goat statuette ヤギ ゴート 像" },
	[1159419] = { tile = 9607,  hue = 0,    extra = "ice fiend statuette アイスフィーンド 像" },

	-- House Add-Ons & Power Tools (調度品)
	[1006048] = { tile = 5550,  hue = 0,    extra = "banner deed バナー 旗 調度品" },
	[1006049] = { tile = 4341,  hue = 0,    extra = "flaming head stone face 炎の頭 ストーンフェイス 調度品" },
	[1049737] = { tile = 5484,  hue = 0,    extra = "decorative shield 壁掛け盾 デコレーティブシールド 調度品" },
	[1049738] = { tile = 6659,  hue = 0,    extra = "hanging skeleton 吊るされた骸骨 ハンギングスケルトン 調度品" },
	[1049739] = { tile = 4,     hue = 0,    extra = "stone ankh 石のアンク ストーンアンク 調度品" },
	[1062692] = { tile = 8960,  hue = 0,    extra = "contest mini house ミニハウス 調度品" },
	[1072216] = { tile = 8960,  hue = 0,    extra = "contest mini house ミニハウス 調度品" },
	[1076157] = { tile = 3725,  hue = 0,    extra = "cannon 大砲 キャノン 調度品" },
	[1076188] = { tile = 13040, hue = 2959, extra = "jade character statue maker 翡翠 キャラクター像 彫像メーカー" },
	[1076189] = { tile = 13040, hue = 2963, extra = "marble character statue maker 大理石 キャラクター像 彫像メーカー" },
	[1076190] = { tile = 13040, hue = 2967, extra = "bronze character statue maker ブロンズ キャラクター像 彫像メーカー" },
	[1080384] = { tile = 4070,  hue = 0,    extra = "bloody pentagram 血のペンタグラム 魔法陣 調度品" },
	[1080397] = { tile = 7576,  hue = 0,    extra = "ankh of sacrifice 献身のアンク 蘇生 調度品" },
	[1080407] = { tile = 7695,  hue = 0,    extra = "potted cactus 鉢植えサボテン サボテン 調度品" },
	[1080409] = { tile = 12396, hue = 0,    extra = "minotaur statue ミノタウロス 彫像 調度品" },
	[1080527] = { tile = 3633,  hue = 0,    extra = "reward brazier 火鉢 かがり火 調度品" },
	[1080548] = { tile = 6787,  hue = 0,    extra = "mining cart トロッコ 鉱山カート 鉱石 調度品" },
	[1080549] = { tile = 5510,  hue = 0,    extra = "wall banner ウォールバナー 壁掛け旗 調度品" },
	[1080550] = { tile = 3670,  hue = 0,    extra = "tree stump 切り株 丸太 調度品" },
	[1123504] = { tile = 39480, hue = 0,    extra = "sewing machine ミシン 裁縫 パワーツール 調度品" },
	[1123577] = { tile = 39553, hue = 0,    extra = "smithing press 鍛冶プレス 鍛冶 パワーツール 調度品" },
	[1125529] = { tile = 41491, hue = 0,    extra = "tinker bench 細工ベンチ 細工台 パワーツール 調度品" },
	[1150120] = { tile = 18189, hue = 0,    extra = "skull rug スカルラグ 髑髏 絨毯 カーペット 調度品" },
	[1150121] = { tile = 18252, hue = 0,    extra = "rose rug ローズラグ 薔薇 絨毯 カーペット 調度品" },
	[1150122] = { tile = 18282, hue = 0,    extra = "dolphin rug ドルフィンラグ イルカ 絨毯 カーペット 調度品" },
	[1151835] = { tile = 19092, hue = 0,    extra = "sheep statue 羊の像 シープ 羊毛 調度品" },
	[1153491] = { tile = 19435, hue = 0,    extra = "garden shed ガーデンシェッド 庭の小屋 収納 調度品" },
	[1153535] = { tile = 19447, hue = 0,    extra = "davies locker デイビーズのロッカー 宝の地図 SOS 調度品" },
	[1154582] = { tile = 18212, hue = 0,    extra = "lighthouse 灯台 ライトハウス 船 調度品" },
	[1154583] = { tile = 20362, hue = 0,    extra = "gadgetry table ガジェットテーブル 細工 調度品" },
	[1156369] = { tile = 39962, hue = 0,    extra = "spinning lathe 旋盤 大工 パワーツール 調度品" },
	[1156370] = { tile = 39982, hue = 0,    extra = "fletching station bow stringer 弓弦台 弓作成 パワーツール 調度品" },
	[1157070] = { tile = 40323, hue = 0,    extra = "alchemy station 錬金ステーション 錬金台 パワーツール 調度品" },
	[1157071] = { tile = 40344, hue = 0,    extra = "bbq smoker バーベキュースモーカー 燻製器 調理 パワーツール 調度品" },
	[1157989] = { tile = 40945, hue = 0,    extra = "writing desk ライティングデスク 書写机 パワーツール 調度品" },
	[1157996] = { tile = 40985, hue = 0,    extra = "koi pond 鯉の池 コイ 池 調度品" },
	[1158860] = { tile = 41592, hue = 0,    extra = "repair bench 修理ベンチ 修理台 調度品" },
	[1158881] = { tile = 41208, hue = 0,    extra = "water wheel 水車 ウォーターホイール 調度品" },
}

-- Direct UO 3-Band Item-Name Cliloc <-> TileArt ID conversion
local function TidToItemTileId(tid)
	local n = tonumber(tid) or 0
	if n >= 1020000 and n <= 1036383 then
		return n - 1020000
	elseif n >= 1095256 and n <= 1111639 then
		return n - 1078872
	elseif n >= 1116792 and n <= 1149559 then
		return n - 1084024
	end
	return 0
end

local function TileIdToItemTid(tileId)
	if tileId >= 0 and tileId <= 16383 then
		return 1020000 + tileId
	elseif tileId >= 16384 and tileId <= 32767 then
		return 1078872 + tileId
	elseif tileId >= 32768 and tileId <= 65535 then
		return 1084024 + tileId
	end
	return 0
end

-- Candidate TileArt IDs for lazy one-time LocalizedStrings.uop reverse lookup via GetStringFromTid
local RUNTIME_LOCALIZED_CANDIDATES = {
	-- Misc & Utility
	{ tile = 13043, hue = 0 }, { tile = 13048, hue = 0 }, { tile = 2474, hue = 71 },
	{ tile = 17094, hue = 0 }, { tile = 16571, hue = 0 }, { tile = 18059, hue = 0 },
	{ tile = 18058, hue = 2601 }, { tile = 39579, hue = 0 }, { tile = 19288, hue = 0 },
	{ tile = 39960, hue = 0 }, { tile = 41482, hue = 0 }, { tile = 43091, hue = 0 },
	{ tile = 42783, hue = 0 }, { tile = 42785, hue = 0 }, { tile = 44810, hue = 0 },
	{ tile = 44826, hue = 0 }, { tile = 43057, hue = 0 }, { tile = 3705, hue = 2958 },
	-- Newer Add-Ons & Power Tools
	{ tile = 39480, hue = 0 }, { tile = 39553, hue = 0 }, { tile = 39962, hue = 0 },
	{ tile = 39982, hue = 0 }, { tile = 40323, hue = 0 }, { tile = 40344, hue = 0 },
	{ tile = 40945, hue = 0 }, { tile = 40985, hue = 0 }, { tile = 41208, hue = 0 },
	{ tile = 41491, hue = 0 }, { tile = 41592, hue = 0 }, { tile = 42314, hue = 0 },
	{ tile = 42788, hue = 0 }, { tile = 42789, hue = 0 }, { tile = 42815, hue = 0 },
	{ tile = 43037, hue = 0 }, { tile = 43059, hue = 0 }, { tile = 43083, hue = 0 },
	{ tile = 44105, hue = 0 }, { tile = 44148, hue = 0 }, { tile = 44833, hue = 0 },
	{ tile = 44854, hue = 0 }, { tile = 45272, hue = 0 }, { tile = 45352, hue = 0 },
	{ tile = 45799, hue = 0 }, { tile = 45823, hue = 0 }, { tile = 45930, hue = 0 },
	{ tile = 18212, hue = 0 }, { tile = 19435, hue = 0 }, { tile = 19447, hue = 0 },
	{ tile = 20362, hue = 0 }, { tile = 19092, hue = 0 },
	-- Newer Mounts & Statuettes
	{ tile = 16381, hue = 0 }, { tile = 18168, hue = 0 }, { tile = 38980, hue = 0 },
	{ tile = 38984, hue = 0 }, { tile = 40374, hue = 0 }, { tile = 40406, hue = 0 },
	{ tile = 40420, hue = 0 }, { tile = 40429, hue = 0 }, { tile = 40501, hue = 0 },
	{ tile = 40710, hue = 0 }, { tile = 40712, hue = 0 }, { tile = 40716, hue = 0 },
	{ tile = 40717, hue = 0 }, { tile = 40777, hue = 0 }, { tile = 40780, hue = 0 },
	{ tile = 40781, hue = 0 }, { tile = 40865, hue = 0 }, { tile = 40976, hue = 0 },
	{ tile = 41414, hue = 0 }, { tile = 41584, hue = 0 }, { tile = 41585, hue = 0 },
	{ tile = 41781, hue = 0 }, { tile = 42324, hue = 0 }, { tile = 45745, hue = 0 },
	{ tile = 45747, hue = 0 }, { tile = 45949, hue = 0 }, { tile = 45963, hue = 0 },
	{ tile = 46079, hue = 0 },
	-- All 27 Shard Transfer Shields (25472..25498)
	{ tile = 25472, hue = 0 }, { tile = 25473, hue = 0 }, { tile = 25474, hue = 0 },
	{ tile = 25475, hue = 0 }, { tile = 25476, hue = 0 }, { tile = 25477, hue = 0 },
	{ tile = 25478, hue = 0 }, { tile = 25479, hue = 0 }, { tile = 25480, hue = 0 },
	{ tile = 25481, hue = 0 }, { tile = 25482, hue = 0 }, { tile = 25483, hue = 0 },
	{ tile = 25484, hue = 0 }, { tile = 25485, hue = 0 }, { tile = 25486, hue = 0 },
	{ tile = 25487, hue = 0 }, { tile = 25488, hue = 0 }, { tile = 25489, hue = 0 },
	{ tile = 25490, hue = 0 }, { tile = 25491, hue = 0 }, { tile = 25492, hue = 0 },
	{ tile = 25493, hue = 0 }, { tile = 25494, hue = 0 }, { tile = 25495, hue = 0 },
	{ tile = 25496, hue = 0 }, { tile = 25497, hue = 0 }, { tile = 25498, hue = 0 },
}

local _RuntimeLocalizedTileMap = nil

local function NormalizeLookupName(s)
	if not s or s == "" then
		return ""
	end
	local out = string.lower(tostring(s))
	out = string.gsub(out, "^%s+", "")
	out = string.gsub(out, "%s+$", "")
	out = string.gsub(out, "^the%s+", "")
	out = string.gsub(out, "^an%s+", "")
	out = string.gsub(out, "^a%s+", "")
	out = string.gsub(out, "%s+", " ")
	return out
end

local function EnsureRuntimeLocalizedTileMap()
	if _RuntimeLocalizedTileMap ~= nil then
		return _RuntimeLocalizedTileMap
	end
	_RuntimeLocalizedTileMap = {}
	if not GetStringFromTid or not Artemis or not Artemis.S then
		return _RuntimeLocalizedTileMap
	end
	for _, cand in ipairs(RUNTIME_LOCALIZED_CANDIDATES) do
		local itemTid = TileIdToItemTid(cand.tile)
		if itemTid > 0 then
			local ok, ws = pcall(GetStringFromTid, itemTid)
			if ok and ws and type(ws) == "wstring" and ws ~= L"" then
				local utf8 = Artemis.S(ws)
				local key  = NormalizeLookupName(utf8)
				if key ~= "" and string.len(key) >= 4 and not _RuntimeLocalizedTileMap[key] then
					_RuntimeLocalizedTileMap[key] = cand
				end
			end
		end
	end
	return _RuntimeLocalizedTileMap
end

-- Specificity-Ordered Bilingual JP/EN Item Rules (Most specific compound names FIRST!)
local REWARD_ITEM_RULES = {
	-- ================================================================
	-- A. Miscellaneous / Utility Rewards (その他)
	-- ================================================================
	{ keys = { "red soulstone", "レッドソウルストーン", "赤ソウルストーン", "赤いソウルストーン" }, tile = 13043, hue = 0, extra = "red soulstone レッドソウルストーン スキル保存" },
	{ keys = { "blue soulstone", "ブルーソウルストーン", "青ソウルストーン" },                       tile = 10972, hue = 0, extra = "blue soulstone ブルーソウルストーン スキル保存" },
	{ keys = { "soulstone fragment", "ソウルストーンフラグメント", "ソウルストーンの破片" },         tile = 10913, hue = 0, extra = "soulstone fragment ソウルストーン 破片" },
	{ keys = { "soulstone", "ソウルストーン" },                                                     tile = 10899, hue = 0, extra = "soulstone ソウルストーン スキル保存" },
	{ keys = { "weapon engraving", "武器刻印ツール", "武器刻印" },                                  tile = 13048, hue = 0, extra = "weapon engraving tool 武器刻印ツール 刻印" },
	{ keys = { "armor engraving", "防具刻印ツール", "防具刻印" },                                   tile = 13048, hue = 0, extra = "armor engraving tool 防具刻印ツール 刻印" },
	{ keys = { "spellbook engraving", "スペルブック刻印" },                                         tile = 13048, hue = 0, extra = "spellbook engraving 刻印ツール" },
	{ keys = { "commodity deed box", "商品引換ボックス", "商品引換箱", "コモディティ" },            tile = 2474,  hue = 71, extra = "commodity deed box 商品引換ボックス コモディティ 証書箱" },
	{ keys = { "retouching tool", "レタッチツール", "レタッチ" },                                   tile = 17094, hue = 0, extra = "ethereal retouching tool レタッチツール エセリアル 透明化" },
	{ keys = { "house-to-house teleporter", "house teleporter", "ハウス間テレポーター", "ハウステレポーター" }, tile = 16571, hue = 0, extra = "house-to-house teleporter ハウス間テレポーター 転送" },
	{ keys = { "corrupted crystal portal", "背徳のクリスタル転送台", "コラプトクリスタルポータル", "汚染されたクリスタル" }, tile = 18058, hue = 2601, extra = "corrupted crystal portal 背徳のクリスタル転送台 ダンジョン転送" },
	{ keys = { "crystal portal", "クリスタルの転送台", "クリスタル転送台", "クリスタルポータル" },  tile = 18059, hue = 0, extra = "crystal portal クリスタルの転送台 ムーンゲート 銀行転送" },
	{ keys = { "coral the owl", "コーラル・ザ・オウル", "フクロウのコーラル", "コーラル" },         tile = 39579, hue = 0, extra = "coral the owl コーラル フクロウ タウンクライヤー" },
	{ keys = { "group bracelet of binding", "greater bracelet of binding", "グループ結合", "上位結合のブレスレット" }, tile = 4230, hue = 2575, extra = "group bracelet of binding 結合のブレスレット" },
	{ keys = { "bracelet of binding", "結合のブレスレット", "バインディングのブレスレット", "バインディングブレスレット" }, tile = 4230, hue = 2575, extra = "bracelet of binding 結合のブレスレット 転送" },
	{ keys = { "auction safe", "オークション金庫", "オークションセーフ" },                          tile = 39960, hue = 0, extra = "auction safe オークション金庫 金庫 ベンダー" },
	{ keys = { "seed box", "種の箱", "種箱", "シードボックス" },                                    tile = 19288, hue = 0, extra = "seed box 種箱 シードボックス 植物 園芸" },
	{ keys = { "embroidery tool", "刺繍ツール", "刺しゅうツール", "刺繍道具" },                     tile = 41482, hue = 0, extra = "embroidery tool 刺繍ツール 布 銘入れ" },
	{ keys = { "pilfering protection", "chalice of pilfering", "盗難防止の聖杯", "聖杯" },          tile = 43091, hue = 0, extra = "chalice of pilfering protection 盗難防止の聖杯 窃盗防止" },
	{ keys = { "bg's fishing pole", "fishing pole", "釣竿", "釣り竿" },                             tile = 3519,  hue = 0, extra = "bg's fishing pole 釣竿 釣り竿 釣り" },
	{ keys = { "runebook strap", "ルーンブックストラップ", "ルーンブック・ストラップ" },            tile = 42783, hue = 0, extra = "runebook strap ルーンブックストラップ ブレス" },
	{ keys = { "spellbook strap", "スペルブックストラップ", "スペルブック・ストラップ", "呪文書ストラップ" }, tile = 42785, hue = 0, extra = "spellbook strap スペルブックストラップ ブレス" },
	{ keys = { "gardening shears", "園芸バサミ", "園芸ばさみ", "剪定バサミ", "剪定ばさみ" },        tile = 44810, hue = 0, extra = "enchanted gardening shears 魔法の園芸バサミ 植物" },
	{ keys = { "guild flag", "ギルドフラッグ", "ギルドの旗", "ギルド旗" },                          tile = 43589, hue = 0, extra = "guild flag ギルドフラッグ ギルド旗" },
	{ keys = { "allegiance pouch", "忠誠のポーチ", "カオスバナー", "オーダーバナー", "chaos banner", "order banner" }, tile = 3705, hue = 2958, extra = "allegiance pouch 忠誠のポーチ オーダー カオス バナー" },
	{ keys = { "hildebrandt shield", "ヒルデブラントの盾", "ヒルデブラントシールド" },              tile = 44826, hue = 0, extra = "hildebrandt shield ヒルデブラントの盾 盾" },

	-- ================================================================
	-- B. Dye Tubs & Dye Cabinet (染め桶) — BEFORE Runebook/Leather/Statue!
	-- ================================================================
	{ keys = { "dye cabinet", "染色キャビネット", "染めキャビネット", "ダイキャビネット" },         tile = 45352, hue = 0,    extra = "dye cabinet 染色キャビネット 染め桶 全て" },
	{ keys = { "metallic leather dye", "メタリック革染め桶", "メタリックレザー染め桶" },            tile = 4011,  hue = 2500, extra = "metallic leather dye tub メタリック革染め桶" },
	{ keys = { "metallic cloth dye", "メタリック布染め桶", "メタリッククロス染め桶" },              tile = 4011,  hue = 0,    extra = "metallic cloth dye tub メタリック布染め桶" },
	{ keys = { "metallic dye", "メタリック染め桶", "メタリックダイタブ" },                          tile = 4011,  hue = 2500, extra = "metallic dye tub メタリック染め桶" },
	{ keys = { "runebook dye", "ルーンブック染め桶", "ルーンブック染桶", "ルーンブックダイタブ" },  tile = 4011,  hue = 0,    extra = "runebook dye tub ルーンブック染め桶" },
	{ keys = { "statuette dye", "スタチュー染め桶", "彫像染め桶", "スタチューダイタブ" },           tile = 4011,  hue = 0,    extra = "statuette dye tub スタチュー染め桶 彫像染め桶" },
	{ keys = { "leather dye", "革染め桶", "レザー染め桶", "レザーダイタブ" },                       tile = 4011,  hue = 0,    extra = "leather dye tub 革染め桶 レザー染め桶" },
	{ keys = { "furniture dye", "家具染め桶", "ファニチャーダイタブ" },                             tile = 4011,  hue = 0,    extra = "furniture dye tub 家具染め桶" },
	{ keys = { "special dye", "スペシャル染め桶", "特殊染め桶", "スペシャルダイタブ" },             tile = 4011,  hue = 0,    extra = "special dye tub スペシャル染め桶 特殊染め桶" },
	{ keys = { "dye tub", "dyetub", "染め桶", "染桶", "染色桶", "ダイタブ" },                       tile = 4011,  hue = 0,    extra = "dye tub 染め桶 染桶 染色" },

	-- ================================================================
	-- C. Shard Transfer Shields & Wall Shields (シールド — Individual 27 Shards!)
	-- ================================================================
	{ keys = { "asuka shield", "飛鳥の盾", "アスカの盾", "飛鳥シールド" },                          tile = 25474, hue = 0, extra = "asuka shield 飛鳥 盾 シールド シャード" },
	{ keys = { "hokuto shield", "北斗の盾", "ホクトの盾", "北斗シールド" },                         tile = 25484, hue = 0, extra = "hokuto shield 北斗 盾 シールド シャード" },
	{ keys = { "izumo shield", "出雲の盾", "イズモの盾", "出雲シールド" },                          tile = 25485, hue = 0, extra = "izumo shield 出雲 盾 シールド シャード" },
	{ keys = { "mizuho shield", "瑞穂の盾", "ミズホの盾", "瑞穂シールド" },                         tile = 25488, hue = 0, extra = "mizuho shield 瑞穂 盾 シールド シャード" },
	{ keys = { "mugen shield", "無限の盾", "ムゲンの盾", "無限シールド" },                          tile = 25489, hue = 0, extra = "mugen shield 無限 盾 シールド シャード" },
	{ keys = { "sakura shield", "桜の盾", "サクラの盾", "桜シールド" },                             tile = 25494, hue = 0, extra = "sakura shield 桜 サクラ 盾 シールド シャード" },
	{ keys = { "wakoku shield", "倭国の盾", "ワコクの盾", "倭国シールド" },                         tile = 25497, hue = 0, extra = "wakoku shield 倭国 盾 シールド シャード" },
	{ keys = { "yamato shield", "大和の盾", "ヤマトの盾", "大和シールド" },                         tile = 25498, hue = 0, extra = "yamato shield 大和 盾 シールド シャード" },
	{ keys = { "legends shield", "レジェンズの盾", "レジェンドの盾" },                              tile = 25472, hue = 0, extra = "legends shield レジェンズ 盾 シールド" },
	{ keys = { "arirang shield", "アリランの盾" },                                                  tile = 25473, hue = 0, extra = "arirang shield アリラン 盾 シールド" },
	{ keys = { "atlantic shield", "アトランティックの盾" },                                         tile = 25475, hue = 0, extra = "atlantic shield アトランティック 盾 シールド" },
	{ keys = { "baja shield", "バハの盾" },                                                         tile = 25476, hue = 0, extra = "baja shield バハ 盾 シールド" },
	{ keys = { "balhae shield", "발해", "バルヘの盾", "渤海の盾" },                                 tile = 25477, hue = 0, extra = "balhae shield 渤海 盾 シールド" },
	{ keys = { "catskills shield", "キャッツキルズの盾", "キャッツキルの盾" },                      tile = 25478, hue = 0, extra = "catskills shield キャッツキルズ 盾 シールド" },
	{ keys = { "chesapeake shield", "チェサピークの盾" },                                           tile = 25479, hue = 0, extra = "chesapeake shield チェサピーク 盾 シールド" },
	{ keys = { "drachenfels shield", "ドラッヘンフェルスの盾" },                                    tile = 25480, hue = 0, extra = "drachenfels shield ドラッヘンフェルス 盾 シールド" },
	{ keys = { "europa shield", "エウロパの盾", "ヨーロッパの盾" },                                 tile = 25481, hue = 0, extra = "europa shield エウロパ 盾 シールド" },
	{ keys = { "formosa shield", "フォルモサの盾" },                                                tile = 25482, hue = 0, extra = "formosa shield フォルモサ 盾 シールド" },
	{ keys = { "great lakes shield", "グレートレイクスの盾" },                                      tile = 25483, hue = 0, extra = "great lakes shield グレートレイクス 盾 シールド" },
	{ keys = { "lake austin shield", "レイクオースティンの盾" },                                    tile = 25486, hue = 0, extra = "lake austin shield レイクオースティン 盾 シールド" },
	{ keys = { "lake superior shield", "レイクスペリオルの盾" },                                    tile = 25487, hue = 0, extra = "lake superior shield レイクスペリオル 盾 シールド" },
	{ keys = { "napa valley shield", "ナパバレーの盾", "ナパヴァレーの盾" },                        tile = 25490, hue = 0, extra = "napa valley shield ナパバレー 盾 シールド" },
	{ keys = { "oceania shield", "オセアニアの盾" },                                                tile = 25491, hue = 0, extra = "oceania shield オセアニア 盾 シールド" },
	{ keys = { "origin shield", "オリジンの盾" },                                                   tile = 25492, hue = 0, extra = "origin shield オリジン 盾 シールド" },
	{ keys = { "pacific shield", "パシフィックの盾" },                                              tile = 25493, hue = 0, extra = "pacific shield パシフィック 盾 シールド" },
	{ keys = { "siege perilous shield", "シージペリラスの盾", "シージの盾" },                       tile = 25495, hue = 0, extra = "siege perilous shield シージペリラス 盾 シールド" },
	{ keys = { "sonoma shield", "ソノマの盾" },                                                     tile = 25496, hue = 0, extra = "sonoma shield ソノマ 盾 シールド" },
	{ keys = { "decorative shield", "壁掛け盾", "装飾用の盾", "デコレーティブシールド" },           tile = 5484,  hue = 0, extra = "decorative shield 壁掛け盾 装飾用の盾" },

	-- ================================================================
	-- D. Ethereal Mounts (エセリアル騎乗生物) — BEFORE Statuettes so "Serpentine Dragon" / "Polar Bear" match accurately!
	-- ================================================================
	{ keys = { "serpentine dragon", "サーペンタインドラゴン", "サーペンタイン" },                   tile = 40976, hue = 0, extra = "ethereal serpentine dragon エセリアル サーペンタインドラゴン 騎乗" },
	{ keys = { "ancient hell hound", "エンシェントヘルハウンド", "ヘルハウンド" },                  tile = 16381, hue = 0, extra = "ethereal ancient hell hound エセリアル ヘルハウンド 騎乗" },
	{ keys = { "charger of the fallen", "チャージャー・オブ・ザ・フォールン", "チャージャー" },     tile = 11676, hue = 0, extra = "charger of the fallen チャージャー 騎乗" },
	{ keys = { "skeletal dragon", "スケルタルドラゴン", "骨竜" },                                   tile = 45747, hue = 0, extra = "ethereal skeletal dragon スケルタルドラゴン 騎乗" },
	{ keys = { "umbrascale", "アンブラスケイル" },                                                  tile = 40976, hue = 0, extra = "ethereal umbrascale dragon アンブラスケイル 騎乗" },
	{ keys = { "coconut crab", "ココナッツクラブ", "ヤシガニ" },                                    tile = 41781, hue = 0, extra = "ethereal coconut crab ココナッツクラブ ヤシガニ 騎乗" },
	{ keys = { "war boar", "ウォーボア", "軍猪", "イノシシ" },                                      tile = 42324, hue = 0, extra = "ethereal war boar ウォーボア 騎乗" },
	{ keys = { "frost mite", "フロストマイト" },                                                    tile = 40717, hue = 0, extra = "ethereal frost mite フロストマイト 騎乗" },
	{ keys = { "lasher", "ラッシャー" },                                                            tile = 40501, hue = 0, extra = "ethereal lasher ラッシャー 騎乗" },
	{ keys = { "tarantula", "タランチュラ" },                                                       tile = 40406, hue = 0, extra = "ethereal tarantula タランチュラ 蜘蛛 騎乗" },
	{ keys = { "tiger", "タイガー", "エセリアル虎" },                                               tile = 38980, hue = 0, extra = "ethereal tiger タイガー 虎 騎乗" },
	{ keys = { "boura", "ボウラ" },                                                                 tile = 18168, hue = 0, extra = "ethereal boura ボウラ 騎乗" },
	{ keys = { "reptalon", "レプタロン" },                                                          tile = 11669, hue = 0, extra = "ethereal reptalon レプタロン 騎乗" },
	{ keys = { "cu sidhe", "クーシー", "クー・シー" },                                              tile = 11670, hue = 0, extra = "ethereal cu sidhe クーシー 騎乗" },
	{ keys = { "hiryu", "ヒリュウ", "飛竜" },                                                       tile = 10090, hue = 0, extra = "ethereal hiryu ヒリュウ 飛竜 騎乗" },
	{ keys = { "polar bear", "ポーラーベア", "シロクマ", "白熊" },                                  tile = 8417,  hue = 0, extra = "rideable polar bear シロクマ 白熊 騎乗" },
	{ keys = { "swamp dragon", "スワンプドラゴン", "スワンプ" },                                    tile = 9753,  hue = 0, extra = "ethereal swamp dragon スワンプドラゴン 騎乗" },
	{ keys = { "ridgeback", "リッジバック" },                                                       tile = 9749,  hue = 0, extra = "ethereal ridgeback リッジバック 騎乗" },
	{ keys = { "beetle", "ビートル" },                                                              tile = 9743,  hue = 0, extra = "ethereal beetle ビートル 甲虫 騎乗" },
	{ keys = { "unicorn", "ユニコーン" },                                                           tile = 9678,  hue = 0, extra = "ethereal unicorn ユニコーン 騎乗" },
	{ keys = { "ki-rin", "kirin", "キリン", "麒麟" },                                               tile = 9632,  hue = 0, extra = "ethereal ki-rin kirin キリン 麒麟 騎乗" },
	{ keys = { "ostard", "オスタード" },                                                            tile = 8501,  hue = 0, extra = "ethereal ostard オスタード 騎乗" },
	{ keys = { "ethereal horse", "エセリアルホース", "エセリアル ホース", "エセリアル馬" },         tile = 8413,  hue = 0, extra = "ethereal horse エセリアルホース 馬 騎乗" },
	{ keys = { "ethereal llama", "エセリアルラマ", "エセリアル ラマ" },                             tile = 8438,  hue = 0, extra = "ethereal llama エセリアルラマ 騎乗" },

	-- ================================================================
	-- E. House Add-Ons, Power Tools & Trees (調度品)
	-- ================================================================
	{ keys = { "jade statue maker", "翡翠の彫像", "ジェイドスタチューメーカー", "翡翠のキャラクター" }, tile = 13040, hue = 2959, extra = "jade character statue maker 翡翠 彫像" },
	{ keys = { "marble statue maker", "大理石の彫像", "マーブルスタチューメーカー", "大理石のキャラクター" }, tile = 13040, hue = 2963, extra = "marble character statue maker 大理石 彫像" },
	{ keys = { "bronze statue maker", "ブロンズの彫像", "青銅の彫像", "ブロンズスタチューメーカー" }, tile = 13040, hue = 2967, extra = "bronze character statue maker ブロンズ 彫像" },
	{ keys = { "statue maker", "character statue", "スタチューメーカー", "キャラクター像" },        tile = 13040, hue = 0,    extra = "character statue maker キャラクター像" },
	{ keys = { "sewing machine", "ミシン", "ソーイングマシン" },                                    tile = 39480, hue = 0, extra = "sewing machine ミシン 裁縫 パワーツール" },
	{ keys = { "smithing press", "鍛冶プレス", "スミシングプレス" },                                tile = 39553, hue = 0, extra = "smithing press 鍛冶プレス パワーツール" },
	{ keys = { "spinning lathe", "旋盤", "スピニングレース" },                                      tile = 39962, hue = 0, extra = "spinning lathe 旋盤 大工 パワーツール" },
	{ keys = { "fletching station", "bow stringer", "弓弦台", "フレッチング", "ボウストリンガー" }, tile = 39982, hue = 0, extra = "fletching station bow stringer 弓作成 パワーツール" },
	{ keys = { "alchemy station", "錬金ステーション", "アルケミーステーション", "錬金台" },         tile = 40323, hue = 0, extra = "alchemy station 錬金ステーション パワーツール" },
	{ keys = { "bbq smoker", "バーベキュースモーカー", "スモーカー", "燻製器" },                    tile = 40344, hue = 0, extra = "bbq smoker スモーカー 調理 パワーツール" },
	{ keys = { "writing desk", "ライティングデスク", "書写机", "書斎机" },                          tile = 40945, hue = 0, extra = "writing desk ライティングデスク 書写 パワーツール" },
	{ keys = { "tinker bench", "細工ベンチ", "ティンカーベンチ", "細工台" },                        tile = 41491, hue = 0, extra = "tinker bench 細工ベンチ パワーツール" },
	{ keys = { "repair bench", "修理ベンチ", "リペアベンチ", "修理台" },                            tile = 41592, hue = 0, extra = "repair bench 修理ベンチ 修理台" },
	{ keys = { "glass kiln", "annealer", "ガラス窯", "キルン", "焼きなまし" },                      tile = 42815, hue = 0, extra = "glass kiln ガラス窯 パワーツール" },
	{ keys = { "map charter", "cartography table", "マップチャーター", "地図作成台", "製図台" },    tile = 43059, hue = 0, extra = "map charter 地図作成 パワーツール" },
	{ keys = { "sculpting tool", "彫刻ツール", "スカルプティング" },                                tile = 20731, hue = 0, extra = "enchanted sculpting tool 彫刻 パワーツール" },
	{ keys = { "autoloom", "auto loom", "自動織機", "オートルーム" },                               tile = 43037, hue = 0, extra = "autoloom 自動織機 織機" },
	{ keys = { "granite cart", "花崗岩カート", "グラナイトカート", "石材カート" },                  tile = 42314, hue = 0, extra = "enchanted granite cart 花崗岩 石材" },
	{ keys = { "mining cart", "ore cart", "鉱山カート", "トロッコ", "マイニングカート" },           tile = 6787,  hue = 0, extra = "mining cart トロッコ 鉱石 インゴット" },
	{ keys = { "gargish totem", "totem of essence", "ガーゴイルのトーテム", "エッセンストーテム", "トーテム" }, tile = 42789, hue = 0, extra = "gargish totem of essence トーテム 練成素材" },
	{ keys = { "salvage station", "サルベージステーション", "解体台", "サルベージ" },               tile = 44105, hue = 0, extra = "salvage station サルベージ 解体" },
	{ keys = { "potion vat", "ポーションバット", "ポーション樽", "薬液槽" },                        tile = 43083, hue = 0, extra = "potion vat ポーション樽" },
	{ keys = { "refinement generator", "リファインメントジェネレーター", "改良ジェネレーター", "精錬ジェネレーター" }, tile = 44148, hue = 0, extra = "refinement generator 改良 精錬" },
	{ keys = { "refinement cabinet", "リファインメントキャビネット", "改良キャビネット", "防具改良" }, tile = 45799, hue = 0, extra = "armor refinement cabinet 防具改良 キャビネット" },
	{ keys = { "angler's stand", "angler stand", "釣り師の屋台", "アングラーズスタンド", "魚屋" },  tile = 45930, hue = 0, extra = "master angler's stand 釣り 餌" },
	{ keys = { "greenhouse", "グリーンハウス", "温室" },                                            tile = 44833, hue = 0, extra = "enchanted greenhouse 温室 植物" },
	{ keys = { "garden shed", "ガーデンシェッド", "庭の小屋", "物置小屋" },                         tile = 19435, hue = 0, extra = "garden shed ガーデンシェッド 収納" },
	{ keys = { "zen garden", "枯山水", "ゼンガーデン", "禅の庭" },                                  tile = 45272, hue = 0, extra = "zen garden 枯山水 庭園" },
	{ keys = { "ship battle lagoon", "海戦ラグーン", "バトルラグーン", "ラグーン" },                tile = 45823, hue = 0, extra = "ship battle lagoon 海戦ラグーン 船" },
	{ keys = { "lava pool", "溶岩プール", "溶岩池", "ラヴァプール" },                               tile = 44854, hue = 0, extra = "decorative lava pool 溶岩池" },
	{ keys = { "koi pond", "鯉の池", "コイポンド" },                                                tile = 40985, hue = 0, extra = "koi pond 鯉の池" },
	{ keys = { "water wheel", "watermill", "水車", "ウォーターホイール" },                          tile = 41208, hue = 0, extra = "water wheel 水車" },
	{ keys = { "davies", "デイビーズ", "ロッカー" },                                                tile = 19447, hue = 0, extra = "davies locker デイビーズのロッカー 宝の地図 SOS" },
	{ keys = { "gadgetry table", "ガジェットテーブル", "ガジェット台" },                            tile = 20362, hue = 0, extra = "gadgetry table ガジェットテーブル" },
	{ keys = { "lighthouse", "灯台", "ライトハウス" },                                              tile = 18212, hue = 0, extra = "lighthouse 灯台 船保護" },
	{ keys = { "ankh of sacrifice", "献身のアンク", "犠牲のアンク" },                               tile = 7576,  hue = 0, extra = "ankh of sacrifice 献身のアンク 自己蘇生" },
	{ keys = { "stone ankh", "石のアンク", "ストーンアンク" },                                      tile = 4,     hue = 0, extra = "stone ankh 石のアンク" },
	{ keys = { "ankh", "アンク" },                                                                  tile = 4,     hue = 0, extra = "ankh アンク" },
	{ keys = { "skull rug", "スカルラグ", "ドクロの敷物", "髑髏の絨毯" },                           tile = 18189, hue = 0, extra = "skull rug スカルラグ 宝の地図" },
	{ keys = { "rose rug", "ローズラグ", "バラの敷物", "薔薇の絨毯" },                              tile = 18252, hue = 0, extra = "rose rug ローズラグ 種" },
	{ keys = { "dolphin rug", "ドルフィンラグ", "イルカの敷物", "イルカの絨毯" },                   tile = 18282, hue = 0, extra = "dolphin rug ドルフィンラグ SOS" },
	{ keys = { "cinnamon rug", "シナモンラグ" },                                                    tile = 2755,  hue = 0, extra = "cinnamon fancy rug 絨毯" },
	{ keys = { "blue fancy rug", "ブルーファンシーラグ" },                                          tile = 2733,  hue = 0, extra = "blue fancy rug 絨毯" },
	{ keys = { "golden carpet", "ゴールデンカーペット" },                                           tile = 2778,  hue = 0, extra = "golden carpet 絨毯" },
	{ keys = { "pink fancy rug", "ピンクファンシーラグ" },                                          tile = 2799,  hue = 0, extra = "pink fancy rug 絨毯" },
	{ keys = { "red fountain", "赤い噴水", "血の噴水", "bloody fountain" },                         tile = 5946,  hue = 38, extra = "red bloody fountain 噴水" },
	{ keys = { "fountain", "噴水" },                                                                tile = 5946,  hue = 0, extra = "stone fountain 噴水" },
	{ keys = { "bloody pentagram", "pentagram", "血のペンタグラム", "ペンタグラム", "五芒星" },     tile = 4070,  hue = 0, extra = "bloody pentagram ペンタグラム" },
	{ keys = { "minotaur statue", "ミノタウロス像", "ミノタウロス" },                               tile = 12396, hue = 0, extra = "minotaur statue ミノタウロス" },
	{ keys = { "sheep statue", "羊の像", "羊スタチュー", "シープスタチュー" },                      tile = 19092, hue = 0, extra = "sheep statue 羊の像 羊毛" },
	{ keys = { "hanging skeleton", "吊るされた骸骨", "壁掛け骸骨", "ハンギングスケルトン" },        tile = 6659,  hue = 0, extra = "hanging skeleton 吊るされた骸骨" },
	{ keys = { "flaming head", "flaming skull", "stone face", "炎の頭", "燃える頭", "ストーンフェイス" }, tile = 4341, hue = 0, extra = "flaming head 炎の頭" },
	{ keys = { "potted cactus", "cactus", "鉢植えサボテン", "サボテン" },                           tile = 7695,  hue = 0, extra = "potted cactus サボテン" },
	{ keys = { "tree stump", "stump", "切り株" },                                                   tile = 3670,  hue = 0, extra = "tree stump 切り株 丸太" },
	{ keys = { "catapult", "カタパルト", "投石機" },                                                tile = 5711,  hue = 0, extra = "decorative catapult カタパルト 投石機" },
	{ keys = { "cannon", "大砲", "キャノン" },                                                      tile = 3725,  hue = 0, extra = "cannon 大砲 キャノン" },
	{ keys = { "brazier", "火鉢", "かがり火", "ブラジア" },                                         tile = 3633,  hue = 0, extra = "reward brazier 火鉢 かがり火" },
	{ keys = { "mini house", "minihouse", "ミニハウス" },                                           tile = 8960,  hue = 0, extra = "contest mini house ミニハウス" },
	{ keys = { "wall banner", "ウォールバナー", "壁掛けバナー" },                                   tile = 5510,  hue = 0, extra = "wall banner ウォールバナー" },
	{ keys = { "banner", "バナー" },                                                                tile = 5550,  hue = 0, extra = "banner バナー 旗" },
	{ keys = { "cherry blossom", "cherry tree", "桜の木", "チェリーブロッサム" },                   tile = 9334,  hue = 0, extra = "cherry blossom tree 桜の木 庭木" },
	{ keys = { "apple tree", "リンゴの木", "林檎の木" },                                            tile = 3476,  hue = 0, extra = "apple tree リンゴの木 庭木" },
	{ keys = { "peach tree", "桃の木" },                                                            tile = 3484,  hue = 0, extra = "peach tree 桃の木 庭木" },
	{ keys = { "yew tree", "ユーの木", "イチイの木" },                                              tile = 42788, hue = 0, extra = "mini yew tree ユーの木" },
	{ keys = { "soulforge", "ソウルフォージ" },                                                     tile = 16998, hue = 0, extra = "soulforge ソウルフォージ 練成" },
	{ keys = { "forge", "フォージ", "炉" },                                                         tile = 4017,  hue = 0, extra = "forge フォージ 炉" },
	{ keys = { "anvil", "アンビル", "金床" },                                                       tile = 4015,  hue = 0, extra = "anvil アンビル 金床" },

	-- ================================================================
	-- F. Monster Statuettes (スタチュー — All 65+ Specific Statuettes!)
	-- ================================================================
	{ keys = { "stratos", "ストラトス" },                                                           tile = 40780, hue = 0, extra = "stratos statuette ストラトス 風 タイタン スタチュー" },
	{ keys = { "hydros", "ハイドロス" },                                                            tile = 40777, hue = 0, extra = "hydros statuette ハイドロス 水 タイタン スタチュー" },
	{ keys = { "pyros", "パイロス" },                                                               tile = 40781, hue = 0, extra = "pyros statuette パイロス 炎 タイタン スタチュー" },
	{ keys = { "lithos", "リソス" },                                                                tile = 40865, hue = 0, extra = "lithos statuette リソス 大地 タイタン スタチュー" },
	{ keys = { "platinum dragon", "プラチナドラゴン", "白金竜" },                                   tile = 9781,  hue = 0, extra = "platinum dragon statuette プラチナドラゴン スタチュー" },
	{ keys = { "crimson dragon", "クリムゾンドラゴン", "紅竜" },                                    tile = 40710, hue = 0, extra = "crimson dragon statuette クリムゾンドラゴン スタチュー" },
	{ keys = { "dragon turtle", "ドラゴンタートル" },                                               tile = 38984, hue = 0, extra = "dragon turtle statuette ドラゴンタートル スタチュー" },
	{ keys = { "black gate daemon", "black gate", "ブラックゲート" },                               tile = 9605,  hue = 0, extra = "black gate daemon statuette ブラックゲート スタチュー" },
	{ keys = { "ice fiend", "アイスフィーンド" },                                                   tile = 9607,  hue = 0, extra = "ice fiend statuette アイスフィーンド スタチュー" },
	{ keys = { "fire elemental", "ファイアエレメンタル", "ファイアーエレメンタル", "火エレ" },      tile = 8435,  hue = 0, extra = "fire elemental statuette ファイアエレメンタル スタチュー" },
	{ keys = { "earth elemental", "アースエレメンタル", "土エレ" },                                 tile = 8407,  hue = 0, extra = "earth elemental statuette アースエレメンタル スタチュー" },
	{ keys = { "crystal elemental", "クリスタルエレメンタル" },                                     tile = 9760,  hue = 0, extra = "crystal elemental statuette クリスタルエレメンタル スタチュー" },
	{ keys = { "snow elemental", "スノーエレメンタル", "雪エレ" },                                  tile = 9692,  hue = 0, extra = "snow elemental statuette スノーエレメンタル スタチュー" },
	{ keys = { "fire ant", "ファイアアント", "ファイアーアント", "火蟻" },                          tile = 17063, hue = 0, extra = "fire ant statuette ファイアアント スタチュー" },
	{ keys = { "fire clydesdale", "clydesdale", "クライズデール" },                                 tile = 45949, hue = 0, extra = "fire clydesdale statuette クライズデール スタチュー" },
	{ keys = { "riftbreaker", "リフトブレイカー", "オートマトン" },                                 tile = 46079, hue = 0, extra = "riftbreaker automaton statuette リフトブレイカー スタチュー" },
	{ keys = { "victor blackthorn", "blackthorn", "ブラックソーン" },                               tile = 9721,  hue = 0, extra = "victor blackthorn statuette ブラックソーン スタチュー" },
	{ keys = { "krampus minion", "クランプスミニオン", "クランプスの手下" },                        tile = 41585, hue = 0, extra = "krampus minion statuette クランプスミニオン スタチュー" },
	{ keys = { "krampus", "クランプス" },                                                           tile = 41584, hue = 0, extra = "krampus statuette クランプス スタチュー" },
	{ keys = { "khal ankur", "カル・アンクール", "カルアンクール" },                                tile = 41414, hue = 0, extra = "khal ankur statuette カルアンクール スタチュー" },
	{ keys = { "myrmidex", "マーミデックス" },                                                      tile = 40374, hue = 0, extra = "myrmidex queen statuette マーミデックス スタチュー" },
	{ keys = { "zipactriotl", "ジパクトリオトル" },                                                 tile = 40420, hue = 0, extra = "zipactriotl statuette ジパクトリオトル スタチュー" },
	{ keys = { "t-rex", "trex", "tyrannosaur", "ティラノ", "tレックス" },                           tile = 40429, hue = 0, extra = "t-rex statuette ティラノサウルス スタチュー" },
	{ keys = { "virtuebane", "ヴァーチューベイン", "バーチューベイン" },                            tile = 19462, hue = 0, extra = "virtuebane statuette ヴァーチューベイン スタチュー" },
	{ keys = { "navrey", "ナヴレイ", "ナブレイ" },                                                  tile = 19463, hue = 0, extra = "navrey night-eyes statuette ナヴレイ スタチュー" },
	{ keys = { "exodus", "エクソダス" },                                                            tile = 19464, hue = 0, extra = "exodus statuette エクソダス スタチュー" },
	{ keys = { "flesh renderer", "フレッシュレンダラー" },                                          tile = 9775,  hue = 0, extra = "flesh renderer statuette フレッシュレンダラー スタチュー" },
	{ keys = { "dark father", "demon knight", "ダークファーザー", "デーモンナイト" },               tile = 9778,  hue = 0, extra = "dark father statuette ダークファーザー スタチュー" },
	{ keys = { "plague beast", "プレイグビースト" },                                                tile = 9747,  hue = 0, extra = "plague beast statuette プレイグビースト スタチュー" },
	{ keys = { "dread horn", "ドレッドホーン" },                                                    tile = 11651, hue = 0, extra = "dread horn statuette ドレッドホーン スタチュー" },
	{ keys = { "lady of the snow", "レディ・オブ・ザ・スノー", "雪女" },                            tile = 10092, hue = 0, extra = "lady of the snow statuette 雪女 スタチュー" },
	{ keys = { "terathan", "テラサン" },                                                            tile = 8492,  hue = 0, extra = "terathan matriarch statuette テラサン スタチュー" },
	{ keys = { "harrower", "ハロウワー", "ハロウアー" },                                            tile = 9659,  hue = 0, extra = "harrower statuette ハロウワー スタチュー" },
	{ keys = { "efreet", "イフリート" },                                                            tile = 9616,  hue = 0, extra = "efreet statuette イフリート スタチュー" },
	{ keys = { "evil mage", "エビルメイジ", "イービルメイジ" },                                     tile = 9610,  hue = 0, extra = "evil mage statuette エビルメイジ スタチュー" },
	{ keys = { "rotting corpse", "ロッティングコープス" },                                          tile = 9656,  hue = 0, extra = "rotting corpse statuette ロッティングコープス スタチュー" },
	{ keys = { "sand vortex", "サンドヴォルテックス", "サンドボルテックス" },                       tile = 9750,  hue = 0, extra = "sand vortex statuette サンドヴォルテックス スタチュー" },
	{ keys = { "ossein ram", "ossien ram", "オッセインラム" },                                      tile = 40716, hue = 0, extra = "ossein ram statuette オッセインラム スタチュー" },
	{ keys = { "black cat", "黒猫", "ブラックキャット" },                                           tile = 18056, hue = 0, extra = "black cat statuette 黒猫 スタチュー" },
	{ keys = { "saint nicholas", "santa", "サンタ" },                                               tile = 19096, hue = 0, extra = "santa statuette サンタ スタチュー" },
	{ keys = { "moloch", "モロク", "モロック" },                                                    tile = 9742,  hue = 0, extra = "moloch statuette モロック スタチュー" },
	{ keys = { "sphinx", "スフィンクス" },                                                          tile = 9752,  hue = 0, extra = "sphinx statuette スフィンクス スタチュー" },
	{ keys = { "manticore", "マンティコア" },                                                       tile = 45745, hue = 0, extra = "manticore statuette マンティコア スタチュー" },
	{ keys = { "nightmare", "ナイトメア" },                                                         tile = 9628,  hue = 0, extra = "nightmare statuette ナイトメア スタチュー" },
	{ keys = { "mummy", "マミー", "ミイラ" },                                                       tile = 9639,  hue = 0, extra = "mummy statuette マミー ミイラ スタチュー" },
	{ keys = { "pixie", "ピクシー", "妖精" },                                                       tile = 9654,  hue = 0, extra = "pixie statuette ピクシー スタチュー" },
	{ keys = { "lion", "ライオン" },                                                                tile = 40712, hue = 0, extra = "lion statuette ライオン スタチュー" },
	{ keys = { "crocodile", "alligator", "クロコダイル", "ワニ" },                                  tile = 8410,  hue = 0, extra = "crocodile statuette クロコダイル ワニ スタチュー" },
	{ keys = { "ophidian", "オフィディアン" },                                                      tile = 8499,  hue = 0, extra = "ophidian statuette オフィディアン スタチュー" },
	{ keys = { "reaper", "リーパー" },                                                              tile = 8442,  hue = 0, extra = "reaper statuette リーパー スタチュー" },
	{ keys = { "mongbat", "モングバット" },                                                         tile = 8441,  hue = 0, extra = "mongbat statuette モングバット スタチュー" },
	{ keys = { "gazer", "ゲイザー" },                                                               tile = 8436,  hue = 0, extra = "gazer statuette ゲイザー スタチュー" },
	{ keys = { "wolf", "ウルフ", "狼" },                                                            tile = 8482,  hue = 0, extra = "wolf statuette ウルフ 狼 スタチュー" },
	{ keys = { "lizardman", "リザードマン" },                                                       tile = 8414,  hue = 0, extra = "lizardman statuette リザードマン スタチュー" },
	{ keys = { "ratman", "ラットマン" },                                                            tile = 8419,  hue = 0, extra = "ratman statuette ラットマン スタチュー" },
	{ keys = { "skeleton", "スケルトン" },                                                          tile = 8423,  hue = 0, extra = "skeleton statuette スケルトン スタチュー" },
	{ keys = { "zombie", "ゾンビ" },                                                                tile = 8428,  hue = 0, extra = "zombie statuette ゾンビ スタチュー" },
	{ keys = { "gorilla", "ゴリラ" },                                                               tile = 8437,  hue = 0, extra = "gorilla statuette ゴリラ スタチュー" },
	{ keys = { "ettin", "エティン" },                                                               tile = 8408,  hue = 0, extra = "ettin statuette エティン スタチュー" },
	{ keys = { "ogre", "オーガ" },                                                                  tile = 8415,  hue = 0, extra = "ogre statuette オーガ スタチュー" },
	{ keys = { "troll", "トロル", "トロール" },                                                     tile = 8425,  hue = 0, extra = "troll statuette トロル スタチュー" },
	{ keys = { "lich", "リッチ" },                                                                  tile = 8440,  hue = 0, extra = "lich statuette リッチ スタチュー" },
	{ keys = { "daemon", "demon", "デーモン" },                                                     tile = 8403,  hue = 0, extra = "daemon statuette デーモン スタチュー" },
	{ keys = { "dragon", "ドラゴン" },                                                              tile = 8406,  hue = 0, extra = "dragon statuette ドラゴン スタチュー" },
	{ keys = { "orc", "オーク" },                                                                   tile = 8416,  hue = 0, extra = "orc statuette オーク スタチュー" },
	{ keys = { "goat", "ヤギ", "ゴート" },                                                          tile = 9600,  hue = 0, extra = "goat statuette ヤギ スタチュー" },
	{ keys = { "pig", "ピッグ", "豚" },                                                             tile = 8449,  hue = 0, extra = "pig statuette 豚 スタチュー" },
	{ keys = { "cow", "カウ", "牛" },                                                               tile = 8451,  hue = 0, extra = "cow statuette 牛 スタチュー" },
	{ keys = { "llama", "ラマ" },                                                                   tile = 8438,  hue = 0, extra = "llama ラマ" },
	{ keys = { "horse", "ホース", "馬" },                                                           tile = 8413,  hue = 0, extra = "horse ホース 馬" },

	-- ================================================================
	-- G. Cloaks, Robes, Dresses & Gargish Robes (クローク・ローブ — Hue-Eligible!)
	-- ================================================================
	{ keys = { "gargish fancy robe", "ガーゴイルファンシーローブ", "ガーゴイル用ファンシーローブ", "ファンシーローブ" }, tile = 16386, isClothing = true, extra = "gargish fancy robe ガーゴイル ファンシーローブ 衣装" },
	{ keys = { "gargish robe", "ガーゴイルローブ", "ガーゴイル用ローブ" },                          tile = 16384, isClothing = true, extra = "gargish robe ガーゴイルローブ 衣装" },
	{ keys = { "gargoyle", "ガーゴイル" },                                                          tile = 8409,  hue = 0, extra = "gargoyle statuette ガーゴイル スタチュー" },
	{ keys = { "hooded shroud", "shroud", "シュラウド" },                                           tile = 9860,  isClothing = true, extra = "hooded shroud シュラウド ローブ 衣装" },
	{ keys = { "plain dress", "dress", "プレーンドレス", "ドレス" },                                tile = 7937,  isClothing = true, extra = "plain dress ドレス 衣装 服" },
	{ keys = { "cloak", "クローク", "マント" },                                                     tile = 5397,  isClothing = true, extra = "cloak クローク マント 衣装 服" },
	{ keys = { "robe", "ローブ" },                                                                  tile = 7939,  isClothing = true, extra = "robe ローブ 衣装 服" },
	{ keys = { "sandal", "サンダル" },                                                              tile = 5901,  isClothing = true, extra = "sandals サンダル 靴" },
	{ keys = { "sash", "サッシュ" },                                                                tile = 5441,  isClothing = true, extra = "sash サッシュ 帯" },

	-- ================================================================
	-- H. Generic Shield / Statuette / Mount / Add-On Tail Rules
	-- ================================================================
	{ keys = { "shield", "シールド", "盾" },                                                        tile = 5484,  hue = 0, extra = "shield シールド 盾 壁掛け" },
	{ keys = { "statuette", "statue", "スタチュー", "彫像", " 像" },                                tile = 4646,  hue = 0, extra = "statuette スタチュー モンスター 彫像 像" },
	{ keys = { "ethereal", "エセリアル", "騎乗" },                                                  tile = 8413,  hue = 0, extra = "ethereal mount エセリアル 騎乗 乗り物" },
	{ keys = { "add-on", "addon", "deed", "アドオン", "証書" },                                     tile = 5360,  hue = 0, extra = "house add-on deed ハウスアドオン 証書 調度品" },
}

-- Official Veteran Reward Clothing Hues (RewardSystem.cs — applied ONLY to clothing items so statuette pedestals never get dyed!)
local CLOTHING_HUE_RULES = {
	{ keys = { "ice green", "アイスグリーン", "氷緑" },                    hue = 1151 },
	{ keys = { "ice blue", "アイスブルー", "氷青" },                      hue = 1154 },
	{ keys = { "ice white", "アイスホワイト", "氷白" },                   hue = 1150 },
	{ keys = { "dark gray", "dark grey", "ダークグレイ", "ダークグレー", "暗灰" }, hue = 1175 },
	{ keys = { "jet black", "ジェットブラック", "漆黒", "ブラック", "黒" }, hue = 1 },
	{ keys = { "forest green", "green forest", "フォレストグリーン", "深緑" }, hue = 1193 },
	{ keys = { "royal blue", "ロイヤルブルー", "濃青" },                  hue = 1336 },
	{ keys = { "dull copper", "ダルカッパー" },                           hue = 2419 },
	{ keys = { "bronze", "ブロンズ", "青銅" },                            hue = 2418 },
	{ keys = { "copper", "カッパー", "銅" },                              hue = 2413 },
	{ keys = { "agapite", "アガパイト" },                                 hue = 2425 },
	{ keys = { "golden", "gold", "ゴールド", "金" },                      hue = 2213 },
	{ keys = { "verite", "ヴェライト", "ベライト" },                      hue = 2207 },
	{ keys = { "valorite", "ヴァロライト", "バロライト" },                hue = 2219 },
	{ keys = { "shadow", "シャドウ" },                                    hue = 2406 },
	{ keys = { "crimson", "クリムゾン", "深紅", "紅" },                   hue = 1157 },
	{ keys = { "pink", "ピンク", "桃" },                                  hue = 1168 },
	{ keys = { "fire", "blaze", "ファイア", "ファイアー", "炎" },         hue = 1161 },
}

--Shard-name -> Shield TileID map when active category is Shields ("飛鳥" / "Asuka" without the word "Shield")
local SHARD_SHIELD_NAME_RULES = {
	{ keys = { "asuka", "飛鳥", "アスカ" },               tile = 25474 },
	{ keys = { "hokuto", "北斗", "ホクト" },              tile = 25484 },
	{ keys = { "izumo", "出雲", "イズモ" },               tile = 25485 },
	{ keys = { "mizuho", "瑞穂", "ミズホ" },              tile = 25488 },
	{ keys = { "mugen", "無限", "ムゲン" },               tile = 25489 },
	{ keys = { "sakura", "桜", "サクラ" },                tile = 25494 },
	{ keys = { "wakoku", "倭国", "ワコク" },              tile = 25497 },
	{ keys = { "yamato", "大和", "ヤマト" },              tile = 25498 },
	{ keys = { "legends", "レジェンズ", "レジェンド" },   tile = 25472 },
	{ keys = { "arirang", "アリラン" },                   tile = 25473 },
	{ keys = { "atlantic", "アトランティック" },          tile = 25475 },
	{ keys = { "baja", "バハ" },                          tile = 25476 },
	{ keys = { "balhae", "渤海", "バルヘ" },              tile = 25477 },
	{ keys = { "catskills", "キャッツキル" },             tile = 25478 },
	{ keys = { "chesapeake", "チェサピーク" },            tile = 25479 },
	{ keys = { "drachenfels", "ドラッヘンフェルス" },     tile = 25480 },
	{ keys = { "europa", "エウロパ", "ヨーロッパ" },      tile = 25481 },
	{ keys = { "formosa", "フォルモサ" },                 tile = 25482 },
	{ keys = { "great lakes", "グレートレイクス" },       tile = 25483 },
	{ keys = { "lake austin", "レイクオースティン" },     tile = 25486 },
	{ keys = { "lake superior", "レイクスペリオル" },     tile = 25487 },
	{ keys = { "napa valley", "ナパバレー", "ナパ" },     tile = 25490 },
	{ keys = { "oceania", "オセアニア" },                 tile = 25491 },
	{ keys = { "origin", "オリジン" },                    tile = 25492 },
	{ keys = { "pacific", "パシフィック" },               tile = 25493 },
	{ keys = { "siege perilous", "シージ" },              tile = 25495 },
	{ keys = { "sonoma", "ソノマ" },                      tile = 25496 },
}

-- Exact Veteran Reward category titles (JP / EN) — NEVER match substrings inside individual item names!
local EXACT_CATEGORY_TITLES = {
	-- Japanese official & shard category titles
	["クローク・ローブ"]       = true,
	["クロークとローブ"]       = true,
	["クローク＆ローブ"]       = true,
	["クローク/ローブ"]        = true,
	["マント・ローブ"]         = true,
	["マントとローブ"]         = true,
	["マント＆ローブ"]         = true,
	["ローブ・クローク"]       = true,
	["ローブとクローク"]       = true,
	["ローブとマント"]         = true,
	["衣類"]                   = true,
	["衣装"]                   = true,
	["服飾"]                   = true,
	["スタチュー"]             = true,
	["モンスタースタチュー"]   = true,
	["モンスター・スタチュー"] = true,
	["彫像"]                   = true,
	["モンスター彫像"]         = true,
	["像"]                     = true,
	["エセリアル騎乗生物"]     = true,
	["エセリアル"]             = true,
	["騎乗生物"]               = true,
	["乗り物"]                 = true,
	["染め桶"]                 = true,
	["染桶"]                   = true,
	["染色桶"]                 = true,
	["調度品"]                 = true,
	["ハウスアドオン"]         = true,
	["ハウス・アドオン"]       = true,
	["家具"]                   = true,
	["家具・調度品"]           = true,
	["アドオン"]               = true,
	["その他"]                 = true,
	["雑多"]                   = true,
	["その他報奨"]             = true,
	["その他の報奨"]           = true,
	["その他褒賞"]             = true,
	["その他の褒賞"]           = true,
	["シールド"]               = true,
	["盾"]                     = true,
	["壁掛け盾"]               = true,
	["モンスター"]             = true,
	["褒賞カテゴリ"]           = true,
	["報奨カテゴリ"]           = true,

	-- English official & shard category titles (lowercased)
	["cloaks and robes"]       = true,
	["cloaks & robes"]         = true,
	["robes and cloaks"]       = true,
	["monster statuettes"]     = true,
	["statuettes"]             = true,
	["statues"]                = true,
	["ethereal mounts"]        = true,
	["mounts"]                 = true,
	["ethereals"]              = true,
	["dye tubs"]               = true,
	["house add-ons"]          = true,
	["house addons"]           = true,
	["furnishings"]            = true,
	["furniture"]              = true,
	["miscellaneous"]          = true,
	["misc"]                   = true,
	["other"]                  = true,
	["shields"]                = true,
	["wall shields"]           = true,
}

local function ResolveCategoryFallbackTile(catLow)
	if not catLow or catLow == "" then
		return 3649
	end
	if string.find(catLow, "スタチュー", 1, true) or string.find(catLow, "彫像", 1, true) or string.find(catLow, "statue", 1, true) then
		return 4646
	elseif string.find(catLow, "エセリアル", 1, true) or string.find(catLow, "騎乗", 1, true) or string.find(catLow, "ethereal", 1, true) or string.find(catLow, "mount", 1, true) then
		return 8413
	elseif string.find(catLow, "染め桶", 1, true) or string.find(catLow, "染桶", 1, true) or string.find(catLow, "染色", 1, true) or string.find(catLow, "dye", 1, true) then
		return 4011
	elseif string.find(catLow, "クローク", 1, true) or string.find(catLow, "マント", 1, true) or string.find(catLow, "ローブ", 1, true) or string.find(catLow, "cloak", 1, true) or string.find(catLow, "robe", 1, true) then
		return 5397
	elseif string.find(catLow, "シールド", 1, true) or string.find(catLow, "盾", 1, true) or string.find(catLow, "shield", 1, true) then
		return 5484
	elseif string.find(catLow, "調度品", 1, true) or string.find(catLow, "アドオン", 1, true) or string.find(catLow, "家具", 1, true) or string.find(catLow, "add-on", 1, true) or string.find(catLow, "addon", 1, true) or string.find(catLow, "furni", 1, true) then
		return 5360
	end
	return 3649
end

local function ResolveRewardMetaAndIcon(nameUtf8, catNameUtf8, tid)
	local rawName  = tostring(nameUtf8 or "")
	local rawCat   = tostring(catNameUtf8 or "")
	local nameLow  = string.lower(rawName)
	local catLow   = string.lower(rawCat)
	local combined = nameLow .. " " .. catLow

	local tileId     = 0
	local hueId      = 0
	local isClothing = false
	local blobParts  = { combined }

	-- Tier 1a: Exact Official Cliloc ID (O(1))
	local nTid = tonumber(tid) or 0
	if nTid > 0 then
		local exactEntry = EXACT_TID_REWARD_MAP[nTid]
		if exactEntry then
			tileId = exactEntry.tile or 0
			hueId  = exactEntry.hue or 0
			if exactEntry.extra then
				table.insert(blobParts, exactEntry.extra)
			end
		else
			-- Tier 1b: Direct UO 3-Band Item-Name Cliloc Formula (O(1))
			local directTile = TidToItemTileId(nTid)
			if directTile > 0 then
				tileId = directTile
			end
		end
	end

	-- Tier 1c: Runtime LocalizedStrings.uop exact item-name reverse lookup (O(1))
	if tileId == 0 then
		local rtMap = EnsureRuntimeLocalizedTileMap()
		local normKey = NormalizeLookupName(rawName)
		if normKey ~= "" and rtMap[normKey] then
			tileId = rtMap[normKey].tile or 0
			hueId  = rtMap[normKey].hue or 0
		end
	end

	-- Special handling when inside Shields category (or item contains shield/盾): match individual shard shields first!
	local isShieldContext = string.find(catLow, "シールド", 1, true) or string.find(catLow, "盾", 1, true) or string.find(catLow, "shield", 1, true)
		or string.find(nameLow, "シールド", 1, true) or string.find(nameLow, "盾", 1, true) or string.find(nameLow, "shield", 1, true)
	if tileId == 0 and isShieldContext then
		for _, sRule in ipairs(SHARD_SHIELD_NAME_RULES) do
			for _, kw in ipairs(sRule.keys) do
				if string.find(nameLow, kw, 1, true) then
					tileId = sRule.tile
					table.insert(blobParts, "shield シールド 盾 シャード転送盾")
					break
				end
			end
			if tileId > 0 then break end
		end
	end

	-- Tier 2: Specificity-Ordered Bilingual JP/EN Item Rules + Search Synonym Enrichment
	for _, rule in ipairs(REWARD_ITEM_RULES) do
		local matchedName = false
		for _, kw in ipairs(rule.keys) do
			if string.find(nameLow, kw, 1, true) then
				matchedName = true
				break
			end
		end
		if matchedName then
			if rule.extra then
				table.insert(blobParts, rule.extra)
			end
			if tileId == 0 and rule.tile then
				tileId     = rule.tile
				isClothing = (rule.isClothing == true)
				if rule.hue and rule.hue > 0 then
					hueId = rule.hue
				end
			elseif rule.isClothing then
				isClothing = true
			end
		end
	end

	-- Apply Clothing Hue Rules ONLY to Clothing items (prevents dyeing statuette stone pedestals!)
	local isClothingCat = string.find(catLow, "クローク", 1, true) or string.find(catLow, "マント", 1, true)
		or string.find(catLow, "ローブ", 1, true) or string.find(catLow, "衣装", 1, true)
		or string.find(catLow, "cloak", 1, true) or string.find(catLow, "robe", 1, true)
	if hueId == 0 and (isClothing or isClothingCat) then
		for _, hRule in ipairs(CLOTHING_HUE_RULES) do
			for _, kw in ipairs(hRule.keys) do
				if string.find(nameLow, kw, 1, true) then
					hueId = hRule.hue
					break
				end
			end
			if hueId > 0 then break end
		end
	end

	-- Tier 3: Category-Appropriate Fallback Sprite
	if tileId == 0 then
		tileId = ResolveCategoryFallbackTile(catLow)
	end

	return tileId, hueId, table.concat(blobParts, " ")
end

----------------------------------------------------------------
-- 3. Persistent Settings (DisplayStyle, AutoShowOnLogin & Scale)
--    Character-Creation Initial Defaults:
--      AutoShowOnLogin = true ("ON (有効)")
--      DisplayStyle    = "original" ("✓ オリジナル")
--    Per-character dual persistence:
--      1. Artemis.DataStore / Interface UIVariables (per-character)
--      2. logs/artemis_vetreward.dat keyed by PlayerId ("AVR|CHR|<pid>|...")
--         so tick-0 login gumps resolve per-character without ever
--         polluting newly created characters!
----------------------------------------------------------------
local function NormalizeDisplayStyle(raw)
	if type(raw) == "string" then
		local low = string.lower(string.gsub(raw, "^%s*(.-)%s*$", "%1"))
		if low == "artemis" or low == "custom" then
			return "artemis"
		end
		if low == "original" or low == "standard" or low == "default" then
			return "original"
		end
	end
	return "original" -- Character creation / initial default: Original ("✓ オリジナル")
end

local function NormalizeScale(raw)
	local v = tonumber(raw)
	if not v or v <= 0 then
		return VRM.DEFAULT_SCALE
	end
	if v > 2.0 then
		v = v / 100.0
	end
	local best = VRM.DEFAULT_SCALE
	local bestDiff = 999
	for _, sc in ipairs(VRM.SCALE_CHOICES) do
		local d = math.abs(v - sc)
		if d < bestDiff then
			bestDiff = d
			best = sc
		end
	end
	return best
end

local function GetActiveCharKey()
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 then
		return tostring(math.floor(pid))
	end
	return nil
end

local function UpsertPerCharFileRecord(charKey, style, autoShow, scalePct)
	if not charKey or charKey == "" then
		return
	end
	local rec = VRM._PerCharFileMap[charKey]
	if not rec then
		rec = {}
		VRM._PerCharFileMap[charKey] = rec
		table.insert(VRM._PerCharOrder, charKey)
		while #VRM._PerCharOrder > 40 do
			local oldest = table.remove(VRM._PerCharOrder, 1)
			if oldest and oldest ~= charKey then
				VRM._PerCharFileMap[oldest] = nil
			end
		end
	end
	if style == "original" or style == "artemis" then
		rec.style = style
	end
	if type(autoShow) == "boolean" then
		rec.auto = autoShow
	end
	if tonumber(scalePct) and tonumber(scalePct) > 0 then
		rec.pct = math.floor(tonumber(scalePct) + 0.5)
	end
end

local function LoadGlobalConfigFile()
	if VRM._GlobalFileLoaded then
		return
	end
	VRM._GlobalFileLoaded = true
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return
	end

	local logName = "ArtemisVetCfgReader"
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, 128)
	if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
	pcall(TextLogLoadFromFile, logName, VRM.CONFIG_FILE)

	local okNum, count = pcall(TextLogGetNumEntries, logName)
	if okNum and type(count) == "number" and count > 0 then
		for i = 0, count - 1 do
			local okEntry, _, _, textW = pcall(TextLogGetEntry, logName, i)
			if okEntry and textW and textW ~= L"" then
				local rawLine = WStringToString(textW) or ""
				local pos = string.find(rawLine, "AVR|CHR|", 1, true)
				if pos then
					local payload = string.gsub(string.sub(rawLine, pos + 8), "[\r\n%s]+$", "")
					local fPid, fStyle, fAuto, fScale = string.match(payload, "^([^|]+)|([^|]+)|([^|]+)|?([^|]*)$")
					if fPid and fPid ~= "" then
						local parsedStyle = (fStyle and fStyle ~= "") and NormalizeDisplayStyle(fStyle) or nil
						local parsedAuto  = nil
						if fAuto == "0" or fAuto == "false" then
							parsedAuto = false
						elseif fAuto == "1" or fAuto == "true" then
							parsedAuto = true
						end
						local parsedPct = nil
						if fScale and fScale ~= "" and tonumber(fScale) then
							parsedPct = math.floor(NormalizeScale(tonumber(fScale)) * 100 + 0.5)
						end
						UpsertPerCharFileRecord(fPid, parsedStyle, parsedAuto, parsedPct)
					end
				end
			end
		end
	end

	pcall(TextLogDestroy, logName)
end

local function SaveGlobalConfigFile()
	local charKey = GetActiveCharKey()
	if charKey then
		local curStyle = VRM.GetDisplayStyle()
		local curAuto  = VRM.GetAutoShowOnLogin()
		local curPct   = math.floor((VRM.GetWindowScale() * 100) + 0.5)
		UpsertPerCharFileRecord(charKey, curStyle, curAuto, curPct)
	end

	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	if #VRM._PerCharOrder == 0 then
		return false
	end

	local logName = "ArtemisVetCfgWriter"
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, 128)
	if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
	if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
	if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
	if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
	if TextLogClear then pcall(TextLogClear, logName) end
	pcall(TextLogSetIncrementalSaving, logName, true, VRM.CONFIG_FILE)

	pcall(TextLogAddEntry, logName, 1, StringToWString("AVR|RESET|2"))
	for _, cKey in ipairs(VRM._PerCharOrder) do
		local rec = VRM._PerCharFileMap[cKey]
		if rec then
			local rStyle = (rec.style == "artemis") and "artemis" or "original"
			local rAuto  = (rec.auto == false) and 0 or 1
			local rPct   = tonumber(rec.pct) or math.floor(VRM.DEFAULT_SCALE * 100 + 0.5)
			local cfgLine = string.format("AVR|CHR|%s|%s|%d|%d", cKey, rStyle, rAuto, rPct)
			pcall(TextLogAddEntry, logName, 1, StringToWString(cfgLine))
		end
	end
	pcall(TextLogDestroy, logName)
	return true
end

function VRM.GetDisplayStyle()
	if VRM._UserSetStyleInSession == "original" or VRM._UserSetStyleInSession == "artemis" then
		return VRM._UserSetStyleInSession
	end
	LoadGlobalConfigFile()
	local charKey = GetActiveCharKey()
	if (VRM._DisplayStyleCached == "original" or VRM._DisplayStyleCached == "artemis")
		and VRM._CachedStyleCharKey == charKey
		and (charKey ~= nil or VRM._CharSettingsLoaded) then
		return VRM._DisplayStyleCached
	end

	local val = nil
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadString then
		val = Artemis.DataStore.LoadString("VetReward_DisplayStyle", nil)
	end
	if (not val or val == "") and Interface and Interface.LoadString then
		val = Interface.LoadString("Artemis_VetRewardDisplayStyle", nil)
	end
	if (not val or val == "") and charKey and VRM._PerCharFileMap[charKey] then
		val = VRM._PerCharFileMap[charKey].style
	end

	local resolved = NormalizeDisplayStyle(val)
	if (val and val ~= "") or (charKey ~= nil and VRM._CharSettingsLoaded) then
		VRM._DisplayStyleCached = resolved
		VRM._CachedStyleCharKey = charKey
	end
	return resolved
end

function VRM.GetAutoShowOnLogin()
	if type(VRM._UserSetAutoInSession) == "boolean" then
		return VRM._UserSetAutoInSession
	end
	LoadGlobalConfigFile()
	local charKey = GetActiveCharKey()
	if type(VRM._AutoShowCached) == "boolean"
		and VRM._CachedAutoCharKey == charKey
		and (charKey ~= nil or VRM._CharSettingsLoaded) then
		return VRM._AutoShowCached
	end

	local val = nil
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		val = Artemis.DataStore.LoadBoolean("VetReward_AutoShow", nil)
	end
	if val == nil and Interface and Interface.LoadBoolean then
		val = Interface.LoadBoolean("Artemis_VetRewardAutoShow", nil)
	end
	if val == nil and charKey and VRM._PerCharFileMap[charKey] and type(VRM._PerCharFileMap[charKey].auto) == "boolean" then
		val = VRM._PerCharFileMap[charKey].auto
	end

	local hasExplicit = (val ~= nil)
	if val == nil then
		val = true -- Character creation / initial default: ON (有効)
	end
	local resolved = (val == true)
	if hasExplicit or (charKey ~= nil and VRM._CharSettingsLoaded) then
		VRM._AutoShowCached    = resolved
		VRM._CachedAutoCharKey = charKey
	end
	return resolved
end

function VRM.SetAutoShowOnLogin(val)
	LoadGlobalConfigFile()
	local b = (val == true)
	VRM._UserSetAutoInSession = b
	VRM._AutoShowCached       = b
	VRM._CachedAutoCharKey    = GetActiveCharKey()
	if Interface and Interface.SaveBoolean then
		pcall(Interface.SaveBoolean, "Artemis_VetRewardAutoShow", b)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		pcall(Artemis.DataStore.SaveBoolean, "VetReward_AutoShow", b)
	end
	SaveGlobalConfigFile()
	if DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName) then
		VRM.RefreshUI()
	end
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI and DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function VRM.GetWindowScale()
	if type(VRM._UserSetScaleInSession) == "number" and VRM._UserSetScaleInSession > 0 then
		return VRM._UserSetScaleInSession
	end
	LoadGlobalConfigFile()
	local charKey = GetActiveCharKey()
	if type(VRM._CachedScale) == "number" and VRM._CachedScale > 0
		and VRM._CachedScaleCharKey == charKey
		and (charKey ~= nil or VRM._CharSettingsLoaded) then
		return VRM._CachedScale
	end

	local loaded = nil
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		loaded = Artemis.DataStore.LoadNumber("VetReward_WindowScale", nil)
	end
	if loaded == nil and Interface and Interface.LoadNumber then
		loaded = Interface.LoadNumber("Artemis_VetRewardScalePct", nil)
	end
	if loaded == nil and charKey and VRM._PerCharFileMap[charKey] and VRM._PerCharFileMap[charKey].pct then
		loaded = VRM._PerCharFileMap[charKey].pct
	end

	local resolved = NormalizeScale(loaded)
	if loaded ~= nil or (charKey ~= nil and VRM._CharSettingsLoaded) then
		VRM._CachedScale        = resolved
		VRM._CachedScaleCharKey = charKey
	end
	return resolved
end

function VRM.GetEffectiveWindowScale(userScale)
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local desired = (tonumber(userScale) or VRM.GetWindowScale()) * uiScale
	if (not Artemis or Artemis.ClampToScreen ~= false) and SystemData and SystemData.screenResolution then
		local sw = tonumber(SystemData.screenResolution.x) or 0
		local sh = tonumber(SystemData.screenResolution.y) or 0
		if sw > 240 and sh > 200 then
			local fitW = (sw - 12) / VRM.WIN_W
			local fitH = (sh - 12) / VRM.WIN_H
			desired = math.max(0.50, math.min(desired, fitW, fitH))
		end
	end
	return desired
end

function VRM.ApplyScale(force)
	local win = VRM.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local eff = VRM.GetEffectiveWindowScale(VRM.GetWindowScale())
	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, eff, force == true)
	end
	for r = 1, VRM.ITEM_SLOTS do
		local sp = win .. "ItemRow" .. tostring(r) .. "Sprite"
		if DoesWindowNameExist(sp) then
			WindowSetScale(sp, eff)
		end
	end
end

function VRM.SetWindowScaleChoice(scVal)
	LoadGlobalConfigFile()
	local norm = NormalizeScale(scVal)
	VRM._UserSetScaleInSession = norm
	VRM._CachedScale           = norm
	VRM._CachedScaleCharKey    = GetActiveCharKey()
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		pcall(Artemis.DataStore.SaveNumber, "VetReward_WindowScale", norm)
	end
	if Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, "Artemis_VetRewardScalePct", math.floor(norm * 100 + 0.5))
	end
	SaveGlobalConfigFile()
	VRM.ApplyScale(true)
	VRM.RefreshUI()
end

----------------------------------------------------------------
-- 4. Gump Helper Utilities (UTF-8 Safe, Multi-Page Safe)
----------------------------------------------------------------
local function PrintSystemNotice(msgUtf8)
	if not msgUtf8 or msgUtf8 == "" then
		return
	end
	if TextLogAddEntry and SystemData and SystemData.ChatLogFilters then
		pcall(TextLogAddEntry, "Chat", SystemData.ChatLogFilters.SYSTEM, Artemis.W(msgUtf8))
	end
end

local function RefreshSettingsMenuIfOpen()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI and DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

local function GetRawGumpEntry(gumpTypeId)
	if not GumpData or not GumpData.Gumps then
		return nil, nil
	end
	local data = GumpData.Gumps[gumpTypeId]
	if type(data) ~= "table" then
		return nil, nil
	end
	local wName = data.windowName
	if wName and wName ~= "" and DoesWindowNameExist(wName) then
		return data, wName
	end
	return nil, nil
end

function VRM.GetActiveRewardGumpInfo()
	local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if d453 and w453 then
		return VRM.GUMP_CATEGORIES, d453, w453
	end
	local d452, w452 = GetRawGumpEntry(VRM.GUMP_MAIN)
	if d452 and w452 then
		return VRM.GUMP_MAIN, d452, w452
	end
	local d403, w403 = GetRawGumpEntry(VRM.GUMP_SIX_MONTHS)
	if d403 and w403 then
		return VRM.GUMP_SIX_MONTHS, d403, w403
	end
	return nil, nil, nil
end

function VRM.HasActiveParkedGump()
	local gid = VRM.GetActiveRewardGumpInfo()
	if gid ~= nil then
		VRM.HasParkedReward = true
		return true
	end
	VRM.HasParkedReward = false
	return false
end

local function ResolveGumpTypeFromWindow(anyWinName)
	if not anyWinName or anyWinName == "" then
		return nil, nil
	end
	local topWin = anyWinName
	if WindowUtils and WindowUtils.GetTopmostDialog then
		local resolved = WindowUtils.GetTopmostDialog(anyWinName)
		if resolved and resolved ~= "" then
			topWin = resolved
		end
	end
	if GenericGump and GenericGump.GumpsList and GenericGump.GumpsList[topWin] then
		return GenericGump.GumpsList[topWin], topWin
	end
	-- Fallback walk up parent chain
	if WindowGetParent then
		local cur = anyWinName
		local guard = 0
		while cur and cur ~= "" and cur ~= "Root" and guard < 10 do
			guard = guard + 1
			if GenericGump and GenericGump.GumpsList and GenericGump.GumpsList[cur] then
				return GenericGump.GumpsList[cur], cur
			end
			cur = WindowGetParent(cur)
		end
	end
	-- Direct scan of Veteran Reward slots in GumpData.Gumps
	if GumpData and GumpData.Gumps then
		for _, checkId in ipairs({ VRM.GUMP_CATEGORIES, VRM.GUMP_MAIN, VRM.GUMP_SIX_MONTHS, VRM.GUMP_CONFIRM }) do
			local gd = GumpData.Gumps[checkId]
			if gd and gd.windowName and (gd.windowName == topWin or gd.windowName == anyWinName) then
				return checkId, gd.windowName
			end
		end
	end
	return nil, topWin
end

local function HideRawGumpSilently(gumpID, rawWin)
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
	-- Ensure the raw gump is on-screen (in case any previous anchor was off-screen)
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

local function TryAutoUpgradePromptGump(gumpID, data)
	if type(data) ~= "table" then
		return false
	end
	local rawWin = data.windowName
	if not rawWin or rawWin == "" or not DoesWindowNameExist(rawWin) then
		return false
	end
	if VRM._UpgradedPromptWins[rawWin] then
		return true
	end
	-- Do not double-send OK on 403 if 453 is already loaded or 452 already requested it
	local _, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if w453 then
		VRM._UpgradedPromptWins[rawWin] = true
		return true
	end
	if data.Buttons and data.Buttons[1] and DoesWindowNameExist(data.Buttons[1]) then
		VRM._UpgradedPromptWins[rawWin] = true
		VRM._PendingPromptPress[gumpID] = nil
		if GumpsParsing and GumpsParsing.PressButton then
			pcall(GumpsParsing.PressButton, gumpID, 1)
		else
			PressRawButtonByWin(rawWin, data.Buttons[1])
		end
		return true
	end
	VRM._PendingPromptPress[gumpID] = (VRM._PendingPromptPress[gumpID] or 0) + 1
	return false
end

----------------------------------------------------------------
-- 5. Gump 453 Structure Parser (Supports 2-Column & Multi-Page)
----------------------------------------------------------------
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
	wstr = wstring.gsub(wstr, L"<[Bb][Rr]%s*/?>", L" ")
	wstr = wstring.gsub(wstr, L"<[^>]+>", L"")
	wstr = wstring.gsub(wstr, L"%s+", L" ")
	wstr = wstring.gsub(wstr, L"^%s+", L"")
	wstr = wstring.gsub(wstr, L"%s+$", L"")
	if wstr == L"" then
		return ""
	end
	if Artemis.S then
		return Artemis.S(wstr)
	end
	return WStringToString(wstr) or ""
end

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
	local visited = {}
	local cur = baseWin
	local guard = 0
	while cur and cur ~= "" and cur ~= rawWin and cur ~= "Root" and not visited[cur] and guard < 12 do
		visited[cur] = true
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

	-- Only use screen position fallback when rawWin is actually visible on-screen
	-- (hidden windows can report (0,0) for unlaid-out children -> bogus negative offsets)
	if not gotAnchor and WindowGetScreenPosition and rawWin and DoesWindowNameExist(rawWin) then
		if not WindowGetShowing or WindowGetShowing(rawWin) then
			local sx, sy = WindowGetScreenPosition(baseWin)
			local rx, ry = WindowGetScreenPosition(rawWin)
			local sc = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
			if sx and sy and rx and ry and (sx ~= 0 or sy ~= 0) then
				sumX = (sx - rx) / sc
				sumY = (sy - ry) / sc
			end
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

local function ClassifyControlKeyword(textUtf8)
	if not textUtf8 or textUtf8 == "" then
		return nil
	end
	local low = string.lower(textUtf8)
	local trimmed = string.gsub(low, "^%s*(.-)%s*$", "%1")
	if trimmed == "cancel" or trimmed == "close" or trimmed == "exit"
		or trimmed == "キャンセル" or trimmed == "取消" or trimmed == "閉じる" or trimmed == "終了" then
		return "CANCEL"
	end
	if trimmed == "back" or trimmed == "return" or trimmed == "main menu" or trimmed == "categories" or trimmed == "category"
		or trimmed == "戻る" or trimmed == "前へ戻る" or trimmed == "カテゴリへ戻る" or trimmed == "メインメニュー" then
		return "BACK"
	end
	if trimmed == "next" or trimmed == "next page" or trimmed == "more"
		or trimmed == "次へ" or trimmed == "次のページ" or trimmed == "次ページ" then
		return "NEXT"
	end
	if trimmed == "previous" or trimmed == "prev" or trimmed == "previous page"
		or trimmed == "前へ" or trimmed == "前のページ" or trimmed == "前ページ" then
		return "PREV"
	end
	if trimmed == "ok" or trimmed == "okay" or trimmed == "confirm" then
		return "OK"
	end
	return nil
end

-- Explicit program title / status-counter / static-caption sentences (NEVER paired with buttons)
local function IsExplicitBannerOrHeading(textUtf8)
	if not textUtf8 or textUtf8 == "" then
		return true, false
	end
	local trimmed = string.gsub(textUtf8, "^%s*(.-)%s*$", "%1")
	local low = string.lower(trimmed)
	if low == "categories" or low == "items" or low == "rewards"
		or trimmed == "カテゴリ" or trimmed == "カテゴリー" or trimmed == "アイテム"
		or trimmed == "報奨" or trimmed == "年次褒賞" or trimmed == "長期報奨" then
		return true, false
	end
	if low == "veteran reward" or low == "veteran rewards"
		or string.find(low, "veteran reward", 1, true)
		or string.find(trimmed, "長期報奨プログラム", 1, true)
		or string.find(trimmed, "年次褒賞プログラム", 1, true)
		or string.find(low, "you have ", 1, true)
		or string.find(low, "choose a ", 1, true)
		or string.find(low, "select a ", 1, true)
		or string.find(low, "your current ", 1, true)
		or string.find(low, "reward items available", 1, true)
		or string.find(trimmed, "選択できます", 1, true)
		or string.find(trimmed, "選んでください", 1, true)
		or string.find(trimmed, "受け取ることができ", 1, true) then
		return true, true
	end
	return false, false
end

local function NormalizeCategoryKey(textUtf8)
	if not textUtf8 or textUtf8 == "" then
		return ""
	end
	local s = string.gsub(textUtf8, "^[%s・▶▸%-]+", "")
	s = string.gsub(s, "[%s]+$", "")
	return string.lower(s)
end

local function IsExactCategoryTitle(textUtf8)
	local key = NormalizeCategoryKey(textUtf8)
	if key == "" then
		return false
	end
	if EXACT_CATEGORY_TITLES[key] then
		return true
	end
	-- Year-based shard category titles (anchored start & end so item names never match)
	if string.match(key, "^%d+%s*year%s*rewards?$")
		or string.match(key, "^%d+st%s+year$")
		or string.match(key, "^%d+nd%s+year$")
		or string.match(key, "^%d+rd%s+year$")
		or string.match(key, "^%d+th%s+year$")
		or string.match(key, "^%d+st%s+year%s+rewards?$")
		or string.match(key, "^%d+nd%s+year%s+rewards?$")
		or string.match(key, "^%d+rd%s+year%s+rewards?$")
		or string.match(key, "^%d+th%s+year%s+rewards?$")
		or string.match(key, "^year%s+%d+$")
		or string.match(key, "^第?%d+年目の?[褒報]奨$")
		or string.match(key, "^第?%d+年[褒報]奨$")
		or string.match(key, "^第?%d+年目?$") then
		return true
	end
	return false
end

local function LooksLikeIndividualRewardItem(textUtf8)
	if not textUtf8 or textUtf8 == "" then
		return false
	end
	if IsExactCategoryTitle(textUtf8) then
		return false
	end
	local low = string.lower(textUtf8)
	if string.find(textUtf8, " 像", 1, true)
		or string.find(low, "statuette", 1, true)
		or string.find(low, "ethereal ", 1, true)
		or string.find(textUtf8, "エセリアル ", 1, true)
		or string.find(low, " dye tub", 1, true)
		or string.find(low, " cloak", 1, true)
		or string.find(low, " robe", 1, true)
		or string.find(low, " dress", 1, true) then
		return true
	end
	return false
end

local CATEGORY_DOMAIN_HINTS = {
	{
		catKeys  = { "スタチュー", "モンスタースタチュー", "彫像", "statuette", "statues" },
		itemKeys = { " 像", "statuette", "statue", "スタチュー", "彫像" },
	},
	{
		catKeys  = { "エセリアル", "騎乗", "ethereal", "mounts" },
		itemKeys = { "エセリアル", "ethereal", "ホース", "オスタード", "ラマ", "キリン", "ユニコーン", "クーシー", "ヒリュウ", "レプタロン", "ボウラ", "ビートル" },
	},
	{
		catKeys  = { "染め桶", "染桶", "染色桶", "dye tubs" },
		itemKeys = { "染め桶", "染桶", "タブ", "dye tub" },
	},
	{
		catKeys  = { "クローク", "マント", "ローブ", "衣類", "衣装", "cloak", "robe" },
		itemKeys = { "クローク", "マント", "ローブ", "ドレス", "シュラウド", "サンダル", "サッシュ", "cloak", "robe", "dress", "shroud", "sandals", "sash" },
	},
	{
		catKeys  = { "シールド", "盾", "shield" },
		itemKeys = { "シールド", "盾", "shield" },
	},
	{
		catKeys  = { "調度品", "ハウスアドオン", "アドオン", "家具", "add-on", "addon", "furnishings", "furniture" },
		itemKeys = { "アドオン", "証書", "アンク", "フォージ", "アンビル", "ツリー", "大砲", "ロッカー", "add-on", "addon", "deed", "ankh", "forge", "anvil", "tree", "cannon" },
	},
}

local function InferActiveCategoryIndex(cats, items)
	if type(cats) ~= "table" or #cats <= 1 or type(items) ~= "table" or #items == 0 then
		return nil
	end
	local sampleCount = math.min(#items, 24)
	local bestCatIdx  = nil
	local bestHits    = 0

	for cIdx, cat in ipairs(cats) do
		local cLow = NormalizeCategoryKey(cat.name)
		for _, domain in ipairs(CATEGORY_DOMAIN_HINTS) do
			local catMatched = false
			for _, ck in ipairs(domain.catKeys) do
				if string.find(cLow, ck, 1, true) then
					catMatched = true
					break
				end
			end
			if catMatched then
				local hits = 0
				for i = 1, sampleCount do
					local itName = string.lower(tostring(items[i].name or ""))
					for _, ik in ipairs(domain.itemKeys) do
						if string.find(itName, ik, 1, true) or string.find(tostring(items[i].name or ""), ik, 1, true) then
							hits = hits + 1
							break
						end
					end
				end
				if hits > bestHits then
					bestHits   = hits
					bestCatIdx = cIdx
				end
				break
			end
		end
	end

	if bestCatIdx and bestHits >= math.max(2, math.ceil(sampleCount * 0.35)) then
		return bestCatIdx
	end
	return nil
end

function VRM.ParseGump453(data)
	if type(data) ~= "table" then
		data = GumpData and GumpData.Gumps and GumpData.Gumps[VRM.GUMP_CATEGORIES]
	end
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return false
	end

	local rawWin = data.windowName
	local gumpW, gumpH = 540, 440
	if WindowGetDimensions then
		local rw, rh = WindowGetDimensions(rawWin)
		if rw and rw > 80 then gumpW = rw end
		if rh and rh > 80 then gumpH = rh end
	end

	local ordMap = (GenericGump and GenericGump.WidgetOrderByWindow and GenericGump.WidgetOrderByWindow[rawWin]) or nil
	local sigParts = { rawWin }

	-- 1. Collect all visible labels in deterministic packet creation order (deduplicating ChildLabel wrappers)
	local labelDataByBaseWin = {}
	local sortedLabelKeys    = {}
	if type(data.Labels) == "table" then
		for lKey, lData in pairs(data.Labels) do
			if type(lData) == "table" and lData.windowName and lData.windowName ~= "" then
				local baseW = string.gsub(lData.windowName, "ChildLabel$", "")
				if not labelDataByBaseWin[baseW] then
					labelDataByBaseWin[baseW] = lData
				elseif (tonumber(labelDataByBaseWin[baseW].tid) or 0) <= 0 and (tonumber(lData.tid) or 0) > 0 then
					labelDataByBaseWin[baseW] = lData
				end
				table.insert(sortedLabelKeys, { k = tonumber(lKey) or 99999, lData = lData })
			end
		end
		table.sort(sortedLabelKeys, function(a, b) return a.k < b.k end)
	end

	local visLabels     = {}
	local seenBaseLabel = {}
	local function addLabelCandidate(wName, fallbackData)
		if not wName or wName == "" then
			return
		end
		local baseW = string.gsub(wName, "ChildLabel$", "")
		if seenBaseLabel[baseW] then
			return
		end
		local checkWin = DoesWindowNameExist(baseW) and baseW or wName
		if not IsVisibleOnActiveGumpPage(checkWin, rawWin) then
			return
		end
		seenBaseLabel[baseW] = true

		local lInfo = labelDataByBaseWin[baseW] or fallbackData or { windowName = wName }
		local txt   = ExtractLabelTextUtf8(lInfo)
		if txt == "" and lInfo.windowName ~= wName then
			txt = ExtractLabelTextUtf8({ windowName = wName })
		end
		if txt == "" then
			return
		end

		local lx, ly, lw, lh = GetGumpRelativeCoords(checkWin, rawWin)
		local seqIdx = #visLabels + 1
		local pktSeq = ordMap and (ordMap[wName] or ordMap[baseW]) or nil
		local isExplicitSkip, isBannerMsg = IsExplicitBannerOrHeading(txt)

		local occ = 1
		if not isExplicitSkip then
			for prevIdx = 1, #visLabels do
				local prev = visLabels[prevIdx]
				if not prev.isExplicitSkip and math.abs(prev.x - lx) <= 8 and math.abs(prev.y - ly) <= 8 then
					occ = occ + 1
				end
			end
		end

		local labelTid = tonumber(lInfo.tid) or (fallbackData and tonumber(fallbackData.tid)) or 0

		table.insert(visLabels, {
			seq            = seqIdx,
			pktSeq         = pktSeq,
			occ            = occ,
			win            = checkWin,
			text           = txt,
			tid            = labelTid,
			x              = lx,
			y              = ly,
			w              = lw,
			h              = lh,
			isExplicitSkip = isExplicitSkip,
			isBannerMsg    = isBannerMsg,
			used           = false,
		})
		table.insert(sigParts, string.format("L:%d,%d:%s", math.floor(lx), math.floor(ly), txt))
	end

	if GenericGump and GenericGump.LabelsByWindow and type(GenericGump.LabelsByWindow[rawWin]) == "table" then
		for _, tv in ipairs(GenericGump.LabelsByWindow[rawWin]) do
			local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			addLabelCandidate(wName, nil)
		end
	end
	for _, entry in ipairs(sortedLabelKeys) do
		addLabelCandidate(entry.lData.windowName, entry.lData)
	end

	local totalLabels = math.max(1, #visLabels)
	for _, vl in ipairs(visLabels) do
		vl.normSeq = vl.seq / totalLabels
	end

	-- 2. Collect all visible buttons in deterministic packet creation order
	local visButtons  = {}
	local seenBtnWins = {}
	local replyBtnIdxByWin = {}
	local sortedBtnKeys    = {}

	if type(data.Buttons) == "table" then
		for bIdx, btnWin in pairs(data.Buttons) do
			if type(btnWin) == "string" and btnWin ~= "" then
				local nIdx = tonumber(bIdx) or 99999
				replyBtnIdxByWin[btnWin] = nIdx
				table.insert(sortedBtnKeys, { k = nIdx, win = btnWin })
			end
		end
		table.sort(sortedBtnKeys, function(a, b) return a.k < b.k end)
	end

	local function addBtnEntry(btnWin)
		if not btnWin or btnWin == "" or seenBtnWins[btnWin] then
			return
		end
		if not IsVisibleOnActiveGumpPage(btnWin, rawWin) then
			return
		end
		seenBtnWins[btnWin] = true
		local bx, by, bw, bh = GetGumpRelativeCoords(btnWin, rawWin)
		local ownText = ""
		if ButtonGetText then
			local ok, bt = pcall(ButtonGetText, btnWin)
			if ok and bt and bt ~= L"" then
				ownText = CleanGumpWString(bt)
			end
		end
		if ownText == "" and DoesWindowNameExist(btnWin .. "Label") and LabelGetText then
			local bl = LabelGetText(btnWin .. "Label")
			if bl and bl ~= L"" then
				ownText = CleanGumpWString(bl)
			end
		end

		local occ = 1
		for prevIdx = 1, #visButtons do
			local prev = visButtons[prevIdx]
			if math.abs(prev.x - bx) <= 8 and math.abs(prev.y - by) <= 8 then
				occ = occ + 1
			end
		end

		local seqIdx = #visButtons + 1
		table.insert(visButtons, {
			seq     = seqIdx,
			idx     = replyBtnIdxByWin[btnWin] or (1000 + seqIdx),
			pktSeq  = ordMap and ordMap[btnWin] or nil,
			occ     = occ,
			win     = btnWin,
			x       = bx,
			y       = by,
			w       = bw,
			h       = bh,
			ownText = ownText,
		})
		table.insert(sigParts, string.format("B:%d,%d,%d", math.floor(bx), math.floor(by), math.floor(bw)))
	end

	if GenericGump and GenericGump.ButtonsByWindow and type(GenericGump.ButtonsByWindow[rawWin]) == "table" then
		for _, btnWin in ipairs(GenericGump.ButtonsByWindow[rawWin]) do
			addBtnEntry(btnWin)
		end
	end
	for _, entry in ipairs(sortedBtnKeys) do
		addBtnEntry(entry.win)
	end

	local totalBtns = math.max(1, #visButtons)
	for _, vb in ipairs(visButtons) do
		vb.normSeq = vb.seq / totalBtns
	end

	VRM._LastParseSig = table.concat(sigParts, "|")

	-- 3. Exact 1:1 Button-to-Label Pairing (Packet-Stream & Multi-Page Safe, Zero Adjacent-Column Stealing!)
	VRM.CancelBtnWin   = nil
	VRM.BackBtnWin     = nil
	VRM.CatPrevBtnWin  = nil
	VRM.CatNextBtnWin  = nil
	VRM.ItemPrevBtnWin = nil
	VRM.ItemNextBtnWin = nil

	local actionRows    = {}
	local unlabeledBtns = {}

	local function hasInterveningButtonOnRow(btn, lbl, dx)
		for _, ob in ipairs(visButtons) do
			if ob ~= btn and math.abs(ob.y - btn.y) <= 12 then
				if dx >= 0 then
					if ob.x > (btn.x + 8) and ob.x <= (lbl.x + 4) then
						return true
					end
				else
					if ob.x < (btn.x - 8) and ob.x >= (lbl.x - 4) then
						return true
					end
				end
			end
		end
		return false
	end

	for _, btn in ipairs(visButtons) do
		local matchedText = btn.ownText
		local matchedLbl  = nil

		if matchedText == "" then
			local bestScore = 9999999
			local btnMidY   = btn.y + math.max(8, math.min(btn.h, 28) * 0.5)

			for _, lbl in ipairs(visLabels) do
				if not lbl.used and not lbl.isExplicitSkip then
					local lblMidY  = lbl.y + math.max(8, ((lbl.h > 0 and math.min(lbl.h, 28)) or 16) * 0.5)
					local dy       = math.abs(lblMidY - btnMidY)
					local topDy    = math.abs(lbl.y - btn.y)
					local vertDiff = math.min(dy, topDy)
					local dx       = lbl.x - btn.x

					if vertDiff <= 16 and dx >= -16 and dx <= 88 and not hasInterveningButtonOnRow(btn, lbl, dx) then
						local pktDiff = (btn.pktSeq and lbl.pktSeq) and math.abs(lbl.pktSeq - btn.pktSeq) or nil
						local streamPenalty
						if pktDiff ~= nil then
							if pktDiff <= 2 then
								streamPenalty = pktDiff * 2
							else
								streamPenalty = 250 + math.min(pktDiff * 25, 6000) + math.abs((btn.occ or 1) - (lbl.occ or 1)) * 1500
							end
						else
							streamPenalty = math.abs((btn.occ or 1) - (lbl.occ or 1)) * 3000 + math.abs((btn.normSeq or 0) - (lbl.normSeq or 0)) * 400
						end
						local idealDx = (dx >= 0) and math.abs(dx - 30) or (math.abs(dx) + 28)
						local score   = streamPenalty + vertDiff * 8 + idealDx
						if score < bestScore then
							bestScore  = score
							matchedLbl = lbl
						end
					end
				end
			end

			if matchedLbl then
				matchedLbl.used = true
				matchedText = matchedLbl.text
			end
		end

		local ctrlKind = ClassifyControlKeyword(matchedText)
		if ctrlKind == "CANCEL" then
			VRM.CancelBtnWin = btn.win
		elseif ctrlKind == "BACK" then
			VRM.BackBtnWin = btn.win
		elseif ctrlKind == "PREV" then
			table.insert(unlabeledBtns, { btn = btn, hint = "PREV" })
		elseif ctrlKind == "NEXT" then
			table.insert(unlabeledBtns, { btn = btn, hint = "NEXT" })
		elseif matchedText ~= "" and ctrlKind ~= "OK" then
			table.insert(actionRows, {
				btn     = btn,
				seq     = btn.seq,
				occ     = btn.occ or 1,
				text    = matchedText,
				tid     = (matchedLbl and matchedLbl.tid) or 0,
				subText = "",
				x       = btn.x,
				y       = btn.y,
			})
		else
			table.insert(unlabeledBtns, { btn = btn, hint = nil })
		end
	end

	-- 4. Build HeaderStatusText ONLY from genuine banner/title labels (NEVER paired items or categories!)
	local bannerTexts = {}
	for _, lbl in ipairs(visLabels) do
		if lbl.isBannerMsg then
			table.insert(bannerTexts, { y = lbl.y, x = lbl.x, text = lbl.text })
		elseif not lbl.used and not lbl.isExplicitSkip and lbl.y >= 0 and lbl.y < 36 and lbl.w > (gumpW * 0.45) then
			if not IsExactCategoryTitle(lbl.text) and ClassifyControlKeyword(lbl.text) == nil then
				local hasBtnOnRow = false
				for _, b in ipairs(visButtons) do
					if math.abs(b.y - lbl.y) <= 14 then
						hasBtnOnRow = true
						break
					end
				end
				if not hasBtnOnRow then
					table.insert(bannerTexts, { y = lbl.y, x = lbl.x, text = lbl.text })
					lbl.used = true
				end
			end
		end
	end

	table.sort(bannerTexts, function(a, b)
		if math.abs(a.y - b.y) > 4 then
			return a.y < b.y
		end
		return a.x < b.x
	end)
	if #bannerTexts > 0 then
		local joined = {}
		local seenB  = {}
		for _, bt in ipairs(bannerTexts) do
			if not seenB[bt.text] then
				seenB[bt.text] = true
				table.insert(joined, bt.text)
			end
		end
		VRM.HeaderStatusText = table.concat(joined, "  |  ")
	elseif VRM.HeaderStatusText == "" then
		VRM.HeaderStatusText = "未受取の年次褒賞（長期報奨）があります ― カテゴリとアイテムを選択してください"
	end

	-- 5. Separate Categories vs Reward Items across all UO Gump 453 Layouts:
	--    Layout A (Modern Official Broadsword/OSI): Top Multi-Column Category Band + Lower Multi-Column Item Grid
	--    Layout B (Classic RunUO / ServUO):         Page 1 Category Menu -> Page 2+ Items + BACK ("Main Menu")
	--    Layout C (Custom Shard Left Sidebar):      Narrow Left Category Column + Right Item Column
	local topCatSeeds = {}
	local minSeedY, maxSeedY = 99999, -99999
	local minSeedX, maxSeedX = 99999, -99999

	for _, r in ipairs(actionRows) do
		if r.y >= 16 and r.y <= 175 and IsExactCategoryTitle(r.text) then
			table.insert(topCatSeeds, r)
			if r.y < minSeedY then minSeedY = r.y end
			if r.y > maxSeedY then maxSeedY = r.y end
			if r.x < minSeedX then minSeedX = r.x end
			if r.x > maxSeedX then maxSeedX = r.x end
		end
	end
	for _, lbl in ipairs(visLabels) do
		if not lbl.used and not lbl.isExplicitSkip and lbl.y >= 16 and lbl.y <= 175 and IsExactCategoryTitle(lbl.text) then
			table.insert(topCatSeeds, lbl)
			if lbl.y < minSeedY then minSeedY = lbl.y end
			if lbl.y > maxSeedY then maxSeedY = lbl.y end
			if lbl.x < minSeedX then minSeedX = lbl.x end
			if lbl.x > maxSeedX then maxSeedX = lbl.x end
		end
	end

	local rowsBelowSeedBand = 0
	if #topCatSeeds >= 1 then
		for _, r in ipairs(actionRows) do
			if r.y > (maxSeedY + 14) and not IsExactCategoryTitle(r.text) then
				rowsBelowSeedBand = rowsBelowSeedBand + 1
			end
		end
	end

	local isTopCategoryBand = (#topCatSeeds >= 1) and (rowsBelowSeedBand > 0 or (#topCatSeeds >= 2 and (maxSeedX - minSeedX) >= 75))
	local catBandMinY = isTopCategoryBand and (minSeedY - 12) or -1
	local catBandMaxY = isTopCategoryBand and (maxSeedY + 12) or -1

	-- Check if a custom shard uses a genuine narrow Left-Sidebar Category column (zero individual items in left col)
	local minActX, maxActX = 99999, -99999
	for _, r in ipairs(actionRows) do
		if r.x < minActX then minActX = r.x end
		if r.x > maxActX then maxActX = r.x end
	end
	local isLeftSidebarLayout = false
	local sidebarSplitX = gumpW * 0.36
	if not isTopCategoryBand and VRM.BackBtnWin == nil and #actionRows >= 3 and (maxActX - minActX) >= 120 then
		sidebarSplitX = math.min(minActX + 115, (minActX + maxActX) * 0.45)
		local leftCount, rightCount = 0, 0
		local leftCatMatches, rightCatMatches = 0, 0
		local leftHasItem = false
		for _, r in ipairs(actionRows) do
			if r.x < sidebarSplitX then
				leftCount = leftCount + 1
				if IsExactCategoryTitle(r.text) then leftCatMatches = leftCatMatches + 1 end
				if LooksLikeIndividualRewardItem(r.text) then leftHasItem = true end
			else
				rightCount = rightCount + 1
				if IsExactCategoryTitle(r.text) then rightCatMatches = rightCatMatches + 1 end
			end
		end
		if leftCount >= 1 and leftCount <= 12 and rightCount >= 1 and not leftHasItem and leftCatMatches >= 1 and rightCatMatches == 0 then
			isLeftSidebarLayout = true
		end
	end

	local newCats  = {}
	local newItems = {}
	local maxItemOcc = 1

	-- Restore live btnWin for an unbuttoned active category only if that button still exists in the SAME rawWin
	local savedLiveBtnByCatKey = {}
	if type(VRM.SavedCategories) == "table" then
		for _, sc in ipairs(VRM.SavedCategories) do
			if sc.name and sc.btnWin and DoesWindowNameExist(sc.btnWin) then
				savedLiveBtnByCatKey[NormalizeCategoryKey(sc.name)] = sc.btnWin
			end
		end
	end

	if isTopCategoryBand then
		local seenCatKeys = {}
		local rawBandCats = {}

		for _, r in ipairs(actionRows) do
			if r.y <= catBandMaxY then
				local cKey = NormalizeCategoryKey(r.text)
				if cKey ~= "" and not seenCatKeys[cKey] then
					seenCatKeys[cKey] = true
					table.insert(rawBandCats, {
						name             = r.text,
						btnWin           = r.btn.win,
						btnIdx           = r.btn.idx,
						x                = r.x,
						y                = r.y,
						occ              = r.occ or 1,
						seq              = r.seq or 1,
						isActiveOnServer = false,
					})
				end
			else
				if (r.occ or 1) > maxItemOcc then maxItemOcc = r.occ end
				table.insert(newItems, {
					name    = r.text,
					tid     = r.tid or 0,
					subText = "",
					btnWin  = r.btn.win,
					btnIdx  = r.btn.idx,
					x       = r.x,
					y       = r.y,
					occ     = r.occ or 1,
					seq     = r.seq or 1,
				})
			end
		end

		-- Also capture any unpaired category label in the Top Category Band (e.g. currently selected category with button omitted!)
		for _, lbl in ipairs(visLabels) do
			if not lbl.used and not lbl.isExplicitSkip and lbl.y >= catBandMinY and lbl.y <= catBandMaxY then
				if ClassifyControlKeyword(lbl.text) == nil and not LooksLikeIndividualRewardItem(lbl.text) then
					local cKey = NormalizeCategoryKey(lbl.text)
					if cKey ~= "" and not seenCatKeys[cKey] then
						seenCatKeys[cKey] = true
						lbl.used = true
						-- Align x to theoretical button position (~30px left of label) so grid sorting matches buttoned cells
						table.insert(rawBandCats, {
							name             = lbl.text,
							btnWin           = savedLiveBtnByCatKey[cKey],
							btnIdx           = 0,
							x                = math.max(0, lbl.x - 30),
							y                = lbl.y,
							occ              = lbl.occ or 1,
							seq              = lbl.seq or 1,
							isActiveOnServer = true,
						})
					end
				end
			end
		end

		-- Sort Top-Band categories in natural reading order: page(occ) -> row(y±10) -> col(x)
		table.sort(rawBandCats, function(a, b)
			if (a.occ or 1) ~= (b.occ or 1) then
				return (a.occ or 1) < (b.occ or 1)
			end
			if math.abs(a.y - b.y) > 10 then
				return a.y < b.y
			end
			return a.x < b.x
		end)

		-- Sort Multi-Column items by (occ, seq) so server-defined column groups stay intact without zig-zagging
		table.sort(newItems, function(a, b)
			if (a.occ or 1) ~= (b.occ or 1) then
				return (a.occ or 1) < (b.occ or 1)
			end
			return (a.seq or 1) < (b.seq or 1)
		end)

		newCats = rawBandCats
		if #newCats > 0 then
			VRM.SavedCategories = newCats
		end
	elseif isLeftSidebarLayout then
		for _, r in ipairs(actionRows) do
			if r.x < sidebarSplitX then
				table.insert(newCats, {
					name   = r.text,
					btnWin = r.btn.win,
					btnIdx = r.btn.idx,
					x      = r.x,
					y      = r.y,
					occ    = r.occ or 1,
					seq    = r.seq or 1,
				})
			else
				if (r.occ or 1) > maxItemOcc then maxItemOcc = r.occ end
				table.insert(newItems, {
					name    = r.text,
					tid     = r.tid or 0,
					subText = "",
					btnWin  = r.btn.win,
					btnIdx  = r.btn.idx,
					x       = r.x,
					y       = r.y,
					occ     = r.occ or 1,
					seq     = r.seq or 1,
				})
			end
		end
		if #newCats > 0 then
			VRM.SavedCategories = newCats
		end
	else
		-- Classic / Multi-Page Mode (e.g. ServUO RewardChoiceGump: Page 1 = Categories, Page 2+ = Items + BACK)
		local exactCatRows  = {}
		local otherItemRows = {}
		for _, r in ipairs(actionRows) do
			if IsExactCategoryTitle(r.text) then
				table.insert(exactCatRows, r)
			else
				table.insert(otherItemRows, r)
			end
		end

		if #exactCatRows > 0 and #otherItemRows > 0 then
			-- Both Page 1 categories and Page 2+ items are present in rawWin simultaneously
			for _, r in ipairs(exactCatRows) do
				table.insert(newCats, {
					name   = r.text,
					btnWin = r.btn.win,
					btnIdx = r.btn.idx,
					x      = r.x,
					y      = r.y,
					occ    = r.occ or 1,
					seq    = r.seq or 1,
				})
			end
			VRM.SavedCategories = newCats
			for _, r in ipairs(otherItemRows) do
				if (r.occ or 1) > maxItemOcc then maxItemOcc = r.occ end
				table.insert(newItems, {
					name    = r.text,
					tid     = r.tid or 0,
					subText = "",
					btnWin  = r.btn.win,
					btnIdx  = r.btn.idx,
					x       = r.x,
					y       = r.y,
					occ     = r.occ or 1,
					seq     = r.seq or 1,
				})
			end
		elseif VRM.BackBtnWin ~= nil then
			-- Currently on an Items sub-page (with "Main Menu" / BACK button)
			newCats = (#VRM.SavedCategories > 0) and VRM.SavedCategories or {
				{ name = VRM._PendingSubCatLabel or "選択中カテゴリ", btnWin = nil, isVirtual = true }
			}
			for _, r in ipairs(actionRows) do
				if (r.occ or 1) > maxItemOcc then maxItemOcc = r.occ end
				table.insert(newItems, {
					name    = r.text,
					tid     = r.tid or 0,
					subText = "",
					btnWin  = r.btn.win,
					btnIdx  = r.btn.idx,
					x       = r.x,
					y       = r.y,
					occ     = r.occ or 1,
					seq     = r.seq or 1,
				})
			end
		elseif #actionRows > 0 and #exactCatRows >= math.ceil(#actionRows * 0.5) then
			-- Pure Category Menu Page (Page 1 of Classic RewardChoiceGump)
			for _, r in ipairs(actionRows) do
				table.insert(newCats, {
					name   = r.text,
					btnWin = r.btn.win,
					btnIdx = r.btn.idx,
					x      = r.x,
					y      = r.y,
					occ    = r.occ or 1,
					seq    = r.seq or 1,
				})
			end
			VRM.SavedCategories = newCats
			for _, c in ipairs(newCats) do
				table.insert(newItems, {
					name          = c.name,
					tid           = 0,
					subText       = "カテゴリを開いて褒賞一覧を表示",
					btnWin        = c.btnWin,
					btnIdx        = c.btnIdx,
					isCatShortcut = true,
					y             = c.y,
				})
			end
		else
			newCats = (#VRM.SavedCategories > 0) and VRM.SavedCategories or {
				{ name = "すべての褒賞項目", btnWin = nil, isVirtual = true }
			}
			for _, r in ipairs(actionRows) do
				if (r.occ or 1) > maxItemOcc then maxItemOcc = r.occ end
				table.insert(newItems, {
					name    = r.text,
					tid     = r.tid or 0,
					subText = "",
					btnWin  = r.btn.win,
					btnIdx  = r.btn.idx,
					x       = r.x,
					y       = r.y,
					occ     = r.occ or 1,
					seq     = r.seq or 1,
				})
			end
		end
	end

	-- 6. Classify Unlabeled Graphic Buttons (Bottom Cancel vs Category Band Arrows vs Server Item Arrows)
	local catNavBtns  = {}
	local itemNavBtns = {}
	for _, ub in ipairs(unlabeledBtns) do
		local b = ub.btn
		local isCatArrow = (isTopCategoryBand and b.y <= (catBandMaxY + 14))
			or (isLeftSidebarLayout and b.x < sidebarSplitX)
		if ub.hint == "PREV" then
			if isCatArrow then VRM.CatPrevBtnWin = b.win
			elseif maxItemOcc <= 1 then VRM.ItemPrevBtnWin = b.win end
		elseif ub.hint == "NEXT" then
			if isCatArrow then VRM.CatNextBtnWin = b.win
			elseif maxItemOcc <= 1 then VRM.ItemNextBtnWin = b.win end
		else
			if not VRM.CancelBtnWin and b.w >= 46 and b.y >= (gumpH - 68) then
				VRM.CancelBtnWin = b.win
			elseif b.w <= 44 then
				if isCatArrow then
					table.insert(catNavBtns, b)
				elseif maxItemOcc <= 1 then
					table.insert(itemNavBtns, b)
				end
			end
		end
	end

	local function assignPrevNextPair(list, isCatSide)
		if #list == 0 then return end
		table.sort(list, function(a, b) return a.x < b.x end)
		if #list >= 2 then
			if isCatSide then
				VRM.CatPrevBtnWin = VRM.CatPrevBtnWin or list[1].win
				VRM.CatNextBtnWin = VRM.CatNextBtnWin or list[#list].win
			else
				VRM.ItemPrevBtnWin = VRM.ItemPrevBtnWin or list[1].win
				VRM.ItemNextBtnWin = VRM.ItemNextBtnWin or list[#list].win
			end
		elseif #list == 1 then
			local only = list[1]
			local midRef = isLeftSidebarLayout and (sidebarSplitX * 0.5) or (gumpW * 0.5)
			if only.x < midRef then
				if isCatSide then VRM.CatPrevBtnWin = VRM.CatPrevBtnWin or only.win
				else VRM.ItemPrevBtnWin = VRM.ItemPrevBtnWin or only.win end
			else
				if isCatSide then VRM.CatNextBtnWin = VRM.CatNextBtnWin or only.win
				else VRM.ItemNextBtnWin = VRM.ItemNextBtnWin or only.win end
			end
		end
	end
	assignPrevNextPair(catNavBtns, true)
	assignPrevNextPair(itemNavBtns, false)

	if #newCats == 0 then
		newCats = { { name = "褒賞カテゴリ", btnWin = nil, isVirtual = true } }
	end

	VRM.Categories = newCats

	-- 7. Determine Active Category Index (1: User-clicked category, 2: Server-unbuttoned active tab, 3: Item-domain inference)
	local resolvedActiveIdx = nil
	if VRM._PendingSubCatLabel then
		local wantKey = NormalizeCategoryKey(VRM._PendingSubCatLabel)
		for idx, c in ipairs(VRM.Categories) do
			if NormalizeCategoryKey(c.name) == wantKey then
				resolvedActiveIdx = idx
				break
			end
		end
	end
	if not resolvedActiveIdx then
		for idx, c in ipairs(VRM.Categories) do
			if c.isActiveOnServer then
				resolvedActiveIdx = idx
				break
			end
		end
	end
	if not resolvedActiveIdx then
		resolvedActiveIdx = InferActiveCategoryIndex(VRM.Categories, newItems)
	end
	if resolvedActiveIdx then
		VRM.ActiveCatIndex = resolvedActiveIdx
	elseif VRM.ActiveCatIndex < 1 or VRM.ActiveCatIndex > #VRM.Categories then
		VRM.ActiveCatIndex = 1
	end

	local activeCatName = (VRM.Categories[VRM.ActiveCatIndex] and VRM.Categories[VRM.ActiveCatIndex].name) or ""

	for _, it in ipairs(newItems) do
		local tileId, hueId, searchBlob = ResolveRewardMetaAndIcon(it.name, (it.subText ~= "" and it.subText or activeCatName), it.tid)
		it.tileId     = tileId
		it.hueId      = hueId
		it.searchBlob = searchBlob
		if it.subText == "" and activeCatName ~= "" and not it.isCatShortcut then
			it.subText = "カテゴリ: " .. activeCatName
		end
	end

	VRM.Items = newItems
	VRM.RebuildFilteredItems(false)
	return true
end

function VRM.RebuildFilteredItems(resetPage)
	local q = string.lower(tostring(VRM.SearchQuery or ""))
	q = string.gsub(q, "^%s*(.-)%s*$", "%1")

	local out = {}
	if q == "" then
		for _, it in ipairs(VRM.Items) do
			table.insert(out, it)
		end
	else
		-- Support space-separated AND tokens in search box
		local tokens = {}
		for tok in string.gmatch(q, "%S+") do
			table.insert(tokens, tok)
		end
		for _, it in ipairs(VRM.Items) do
			local hay = it.searchBlob or string.lower(tostring(it.name or ""))
			local okAll = true
			for _, tok in ipairs(tokens) do
				if not string.find(hay, tok, 1, true) then
					okAll = false
					break
				end
			end
			if okAll then
				table.insert(out, it)
			end
		end
	end

	VRM.FilteredItems = out
	local maxPages = math.max(1, math.ceil(#out / VRM.ITEM_SLOTS))
	if resetPage or VRM.ItemPage > maxPages or VRM.ItemPage < 1 then
		VRM.ItemPage = 1
	end
end

----------------------------------------------------------------
-- 6. Session Protection, Parking & Display Style Switching
--    ("artemis" Custom Browser <-> "original" Standard Gump)
----------------------------------------------------------------
function VRM.DestroySixMonthsDialog()
	if DoesWindowNameExist("6MonthsRewardDialog") then
		pcall(DestroyWindow, "6MonthsRewardDialog")
	end
	if UO_StandardDialog and UO_StandardDialog.DialogData then
		UO_StandardDialog.DialogData["6MonthsRewardDialog"] = nil
	end
end

function VRM.ShowOriginalSixMonthsDialog()
	local d403, w403 = GetRawGumpEntry(VRM.GUMP_SIX_MONTHS)
	if not d403 or not w403 then
		return false
	end

	VRM.DestroySixMonthsDialog()
	HideRawGumpSilently(VRM.GUMP_SIX_MONTHS, w403)

	if UO_StandardDialog and UO_StandardDialog.CreateDialog and GetStringFromTid then
		local okBtn = {
			textTid  = UO_StandardDialog.TID_OKAY or 1011036,
			callback = function()
				VRM._UserApprovedPrompt    = true
				VRM._StandardSessionActive = true
				VRM.ViewMode               = "standard"
				if GumpsParsing and GumpsParsing.PressButton then
					GumpsParsing.PressButton(VRM.GUMP_SIX_MONTHS, 1)
				end
			end,
		}
		local cancelBtn = {
			textTid  = UO_StandardDialog.TID_CANCEL or 1011012,
			callback = function()
				VRM.ParkGump(true)
			end,
		}
		local rawTidBody = GetStringFromTid(1076664)
		local body = (WindowUtils and WindowUtils.translateMarkup and rawTidBody)
			and WindowUtils.translateMarkup(rawTidBody)
			or (rawTidBody or Artemis.W("未受取の長期報奨アイテムがあります。今すぐ受け取りますか？"))

		UO_StandardDialog.CreateDialog({
			windowName = "6MonthsReward",
			body       = body,
			buttons    = { okBtn, cancelBtn },
		})
		if DoesWindowNameExist("6MonthsRewardDialog") and WindowGetDimensions then
			local dw = WindowGetDimensions("6MonthsRewardDialog")
			if dw and dw > 0 then
				WindowSetDimensions("6MonthsRewardDialog", dw, 230)
			end
		end
		return true
	end

	-- Fallback if UO_StandardDialog is unavailable: show raw 403 window directly
	return ShowRawGumpInFront(VRM.GUMP_SIX_MONTHS, w403)
end

local function IsAnyOriginalRewardVisible()
	if DoesWindowNameExist("6MonthsRewardDialog") and WindowGetShowing("6MonthsRewardDialog") then
		return true
	end
	for _, gid in ipairs({ VRM.GUMP_MAIN, VRM.GUMP_CATEGORIES, VRM.GUMP_SIX_MONTHS }) do
		local _, rWin = GetRawGumpEntry(gid)
		if rWin and DoesWindowNameExist(rWin) and WindowGetShowing(rWin) then
			return true
		end
	end
	return false
end

function VRM.ParkGump(showChatHint)
	local UI = Artemis.UI
	if DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName) then
		if UI and UI.BlurWindowEditBoxes then
			UI.BlurWindowEditBoxes(VRM.WindowName)
		end
		if UI and UI.SaveWindowPos then
			UI.SaveWindowPos(VRM.WindowName)
		end
		WindowSetShowing(VRM.WindowName, false)
	end

	for _, gid in ipairs({ VRM.GUMP_CATEGORIES, VRM.GUMP_MAIN, VRM.GUMP_SIX_MONTHS }) do
		local _, rWin = GetRawGumpEntry(gid)
		HideRawGumpSilently(gid, rWin)
	end

	VRM.DestroySixMonthsDialog()
	VRM._Pending403DialogTicks = 0
	VRM._UserApprovedPrompt    = false
	VRM._StandardSessionActive = false
	VRM._UserParkedInSession   = true
	VRM.PendingOpenCustom      = false
	VRM.ViewMode               = (VRM.GetDisplayStyle() == "original") and "standard" or "custom"
	VRM.HasActiveParkedGump()

	if showChatHint and VRM.HasParkedReward and not VRM._ParkedHintShown then
		-- BUG-323: Keep parked reward state silently without printing system chat notice
		VRM._ParkedHintShown = true
	end
	RefreshSettingsMenuIfOpen()
end

function VRM.OpenOriginalRewardWindow(showSwitchNotice)
	local UI = Artemis.UI
	if DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName) then
		if UI and UI.BlurWindowEditBoxes then
			UI.BlurWindowEditBoxes(VRM.WindowName)
		end
		if UI and UI.SaveWindowPos then
			UI.SaveWindowPos(VRM.WindowName)
		end
		WindowSetShowing(VRM.WindowName, false)
	end

	-- Priority 1: Original Gump 452 (Yes/No acquisition prompt) if still unpressed!
	local d452, w452 = GetRawGumpEntry(VRM.GUMP_MAIN)
	if d452 and w452 then
		VRM.DestroySixMonthsDialog()
		local _, w403 = GetRawGumpEntry(VRM.GUMP_SIX_MONTHS)
		HideRawGumpSilently(VRM.GUMP_SIX_MONTHS, w403)
		VRM.ViewMode               = "standard"
		VRM._StandardSessionActive = true
		ShowRawGumpInFront(VRM.GUMP_MAIN, w452)
		if showSwitchNotice then
			PrintSystemNotice("[Artemis] 標準ガンプ（オリジナル画面）に切り替えました。右クリックまたは Cancel で閉じても破棄されず、設定画面から再度開けます。")
		end
		return true
	end

	-- Priority 2: Original Gump 453 (Category & Item selection menu)
	local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if d453 and w453 then
		VRM.DestroySixMonthsDialog()
		VRM.ViewMode               = "standard"
		VRM._StandardSessionActive = true
		ShowRawGumpInFront(VRM.GUMP_CATEGORIES, w453)
		if showSwitchNotice then
			PrintSystemNotice("[Artemis] 標準ガンプ（オリジナル画面）に切り替えました。右クリックまたは Cancel で閉じても破棄されず、設定画面から再度開けます。")
		end
		return true
	end

	-- Priority 3: Original Gump 403 (6-Month / Milestone Yes/No dialog)
	local d403, w403 = GetRawGumpEntry(VRM.GUMP_SIX_MONTHS)
	if d403 and w403 then
		VRM.ViewMode               = "standard"
		VRM._StandardSessionActive = true
		VRM.ShowOriginalSixMonthsDialog()
		if showSwitchNotice then
			PrintSystemNotice("[Artemis] 標準ガンプ（オリジナル確認画面）を表示しました。")
		end
		return true
	end

	VRM.ShowNoRewardNotice()
	return false
end

function VRM.SwitchToStandardGump()
	VRM.OpenOriginalRewardWindow(true)
end

function VRM.OpenCustomWindow()
	VRM.EnsureWindowBuilt()
	if not DoesWindowNameExist(VRM.WindowName) then
		return
	end

	VRM.DestroySixMonthsDialog()
	VRM._Pending403DialogTicks = 0

	local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if d453 and w453 then
		HideRawGumpSilently(VRM.GUMP_CATEGORIES, w453)
		VRM.ParseGump453(d453)
	end
	for _, gid in ipairs({ VRM.GUMP_MAIN, VRM.GUMP_SIX_MONTHS }) do
		local _, rWin = GetRawGumpEntry(gid)
		HideRawGumpSilently(gid, rWin)
	end

	VRM.ViewMode               = "custom"
	VRM._StandardSessionActive = false
	WindowSetShowing(VRM.WindowName, true)
	VRM.ApplyScale(true)
	VRM.RefreshUI()
end

function VRM.OpenCustomModeBrowser()
	local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if d453 and w453 then
		VRM.OpenCustomWindow()
		return true
	end

	-- Check if 452 or 403 is parked and upgrade it to 453 immediately
	for _, gid in ipairs({ VRM.GUMP_MAIN, VRM.GUMP_SIX_MONTHS }) do
		local dPrompt, wPrompt = GetRawGumpEntry(gid)
		if dPrompt and wPrompt then
			VRM.DestroySixMonthsDialog()
			HideRawGumpSilently(gid, wPrompt)
			VRM.PendingOpenCustom = true
			VRM.ViewMode          = "custom"
			VRM._UpgradedPromptWins[wPrompt] = nil -- allow explicit press if needed
			local pressed = TryAutoUpgradePromptGump(gid, dPrompt)
			if not pressed then
				-- Fallback: open standard prompt directly so user is never stuck
				VRM.ViewMode = "standard"
				if gid == VRM.GUMP_SIX_MONTHS then
					VRM.ShowOriginalSixMonthsDialog()
				else
					ShowRawGumpInFront(gid, wPrompt)
				end
			end
			return true
		end
	end

	VRM.ShowNoRewardNotice()
	return false
end

function VRM.SetDisplayStyle(style)
	LoadGlobalConfigFile()
	local norm = NormalizeDisplayStyle(style)
	VRM._UserSetStyleInSession = norm
	VRM._DisplayStyleCached    = norm
	VRM._CachedStyleCharKey    = GetActiveCharKey()

	if Interface and Interface.SaveString then
		pcall(Interface.SaveString, "Artemis_VetRewardDisplayStyle", norm)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
		pcall(Artemis.DataStore.SaveString, "VetReward_DisplayStyle", norm)
	end
	SaveGlobalConfigFile()

	local isCustomOpen = DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName)
	local isOrigOpen   = IsAnyOriginalRewardVisible()

	if norm == "original" then
		VRM.PendingOpenCustom = false
		VRM.ViewMode          = "standard"
		if isCustomOpen then
			VRM.OpenOriginalRewardWindow(false)
		end
	else
		VRM._Pending403DialogTicks = 0
		VRM.ViewMode               = "custom"
		if isOrigOpen then
			VRM.OpenCustomModeBrowser()
		end
	end

	if DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName) then
		VRM.RefreshUI()
	end
	RefreshSettingsMenuIfOpen()
end

function VRM.OnCharacterSettingsReady(fromEvent)
	if fromEvent then
		VRM._CharSettingsLoaded = true
	end
	VRM._DisplayStyleCached = nil
	VRM._AutoShowCached     = nil
	VRM._CachedScale        = nil

	local style    = VRM.GetDisplayStyle()
	local autoShow = VRM.GetAutoShowOnLogin()
	VRM.GetWindowScale()

	if not VRM.PendingOpenCustom and not (DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName)) then
		VRM.ViewMode = (style == "original") and "standard" or "custom"
	end

	-- Sync existing character's explicit UIVariables into per-character tick-0 file map (never writes for brand-new characters with no explicit setting)
	local charKey = GetActiveCharKey()
	if charKey and VRM._SyncedCharKey ~= charKey and VRM._CharSettingsLoaded then
		VRM._SyncedCharKey = charKey
		local expStyle = (Artemis and Artemis.DataStore and Artemis.DataStore.LoadString and Artemis.DataStore.LoadString("VetReward_DisplayStyle", nil))
			or (Interface and Interface.LoadString and Interface.LoadString("Artemis_VetRewardDisplayStyle", nil))
		local expAuto  = nil
		if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
			expAuto = Artemis.DataStore.LoadBoolean("VetReward_AutoShow", nil)
		end
		if expAuto == nil and Interface and Interface.LoadBoolean then
			expAuto = Interface.LoadBoolean("Artemis_VetRewardAutoShow", nil)
		end
		if (expStyle and expStyle ~= "") or expAuto ~= nil then
			SaveGlobalConfigFile()
		end
	end

	-- Reconcile any login gump (452 / 403) that arrived at tick 0 before UIVariables finished loading
	if not VRM._UserApprovedPrompt and not VRM._UserParkedInSession and not VRM.PendingOpenCustom then
		local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
		local d452, w452 = GetRawGumpEntry(VRM.GUMP_MAIN)
		local d403, w403 = GetRawGumpEntry(VRM.GUMP_SIX_MONTHS)
		if not (d453 and w453) and ((d452 and w452) or (d403 and w403)) then
			if style == "artemis" then
				VRM._Pending403DialogTicks = 0
				VRM._StandardSessionActive = false
				VRM.InitialPromptHandled   = false
				VRM.DestroySixMonthsDialog()
				if d452 and w452 then
					HideRawGumpSilently(VRM.GUMP_MAIN, w452)
					TryAutoUpgradePromptGump(VRM.GUMP_MAIN, d452)
				elseif d403 and w403 then
					HideRawGumpSilently(VRM.GUMP_SIX_MONTHS, w403)
					TryAutoUpgradePromptGump(VRM.GUMP_SIX_MONTHS, d403)
				end
			elseif not autoShow then
				VRM._Pending403DialogTicks = 0
				VRM._StandardSessionActive = false
				VRM.InitialPromptHandled   = true
				VRM.DestroySixMonthsDialog()
				if w452 then HideRawGumpSilently(VRM.GUMP_MAIN, w452) end
				if w403 then HideRawGumpSilently(VRM.GUMP_SIX_MONTHS, w403) end
			end
		end
	end

	if DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName) then
		VRM.RefreshUI()
	end
	RefreshSettingsMenuIfOpen()
end

function VRM.OpenRewardBrowser()
	if DoesWindowNameExist(VRM.NoticeWindowName) and WindowGetShowing(VRM.NoticeWindowName) then
		WindowSetShowing(VRM.NoticeWindowName, false)
	end

	if VRM.GetDisplayStyle() == "original" then
		return VRM.OpenOriginalRewardWindow(false)
	end
	return VRM.OpenCustomModeBrowser()
end

----------------------------------------------------------------
-- 7. Bridge Interceptors (Called from Bridge/GenericGumpBridge.lua)
----------------------------------------------------------------
function VRM.OnGumpArrived(gumpID, data)
	if gumpID == VRM.GUMP_MAIN or gumpID == VRM.GUMP_SIX_MONTHS then
		VRM.HasParkedReward       = true
		VRM.EverReceivedInSession = true

		-- "original" mode: DO NOT auto-press Button 1 (OK)!
		-- Show the authentic original Yes/No acquisition screen at login (when AutoShowOnLogin == true),
		-- or park it unpressed in memory (when AutoShowOnLogin == false).
		if VRM.GetDisplayStyle() == "original" and not VRM.PendingOpenCustom then
			VRM.ViewMode = "standard"
			if gumpID == VRM.GUMP_MAIN then
				VRM._Pending403DialogTicks = 0
				VRM.DestroySixMonthsDialog()
				local _, w403 = GetRawGumpEntry(VRM.GUMP_SIX_MONTHS)
				HideRawGumpSilently(VRM.GUMP_SIX_MONTHS, w403)

				if not VRM.InitialPromptHandled then
					VRM.InitialPromptHandled = true
					if VRM.GetAutoShowOnLogin() then
						VRM._StandardSessionActive = true
						ShowRawGumpInFront(VRM.GUMP_MAIN, data and data.windowName)
					else
						HideRawGumpSilently(VRM.GUMP_MAIN, data and data.windowName)
					end
				elseif VRM._StandardSessionActive then
					ShowRawGumpInFront(VRM.GUMP_MAIN, data and data.windowName)
				else
					HideRawGumpSilently(VRM.GUMP_MAIN, data and data.windowName)
				end
			else
				-- Gump 403 (SixMonthsReward): raw gump is hidden in Default UI (show = 0);
				-- defer 3 fast-ticks (~0.1s) so if Gump 452 arrives in the same login burst, 452 takes priority cleanly.
				HideRawGumpSilently(VRM.GUMP_SIX_MONTHS, data and data.windowName)
				local d452, w452 = GetRawGumpEntry(VRM.GUMP_MAIN)
				local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
				if not (d452 and w452) and not (d453 and w453) and not VRM.InitialPromptHandled then
					VRM._Pending403DialogTicks = 3
				end
			end
			RefreshSettingsMenuIfOpen()
			return
		end

		-- "artemis" mode: hide raw Yes/No prompt and auto-upgrade once to fetch Gump 453 in background
		VRM._Pending403DialogTicks = 0
		VRM.DestroySixMonthsDialog()
		HideRawGumpSilently(gumpID, data and data.windowName)
		TryAutoUpgradePromptGump(gumpID, data)
		RefreshSettingsMenuIfOpen()
		return
	end

	if gumpID == VRM.GUMP_CATEGORIES then
		VRM.HasParkedReward        = true
		VRM.EverReceivedInSession  = true
		VRM._RescanTicks           = 2
		VRM._Pending403DialogTicks = 0
		VRM.DestroySixMonthsDialog()

		local wasWaitingConfirm = VRM.WaitingConfirmResult
		VRM.WaitingConfirmResult = false

		-- "original" mode (or manual Plan A view): display original Gump 453 directly!
		if (VRM.GetDisplayStyle() == "original" or VRM.ViewMode == "standard") and not VRM.PendingOpenCustom then
			VRM.ViewMode = "standard"
			VRM.ParseGump453(data)

			local shouldShow = VRM._UserApprovedPrompt
				or VRM._StandardSessionActive
				or wasWaitingConfirm
				or (not VRM.InitialPromptHandled and VRM.GetAutoShowOnLogin())

			VRM._UserApprovedPrompt  = false
			VRM.InitialPromptHandled = true

			if shouldShow then
				VRM._StandardSessionActive = true
				ShowRawGumpInFront(VRM.GUMP_CATEGORIES, data and data.windowName)
			else
				HideRawGumpSilently(VRM.GUMP_CATEGORIES, data and data.windowName)
			end
			RefreshSettingsMenuIfOpen()
			return
		end

		HideRawGumpSilently(VRM.GUMP_CATEGORIES, data and data.windowName)
		VRM.ParseGump453(data)

		local isCustomOpen = DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName)

		if VRM.PendingOpenCustom or wasWaitingConfirm or isCustomOpen then
			VRM.PendingOpenCustom    = false
			VRM.InitialPromptHandled = true
			VRM.OpenCustomWindow()
		elseif not VRM.InitialPromptHandled then
			VRM.InitialPromptHandled = true
			if VRM.GetAutoShowOnLogin() then
				VRM.OpenCustomWindow()
			else
				-- AutoShow is OFF: stay silently parked in background!
				HideRawGumpSilently(VRM.GUMP_CATEGORIES, data and data.windowName)
			end
		end

		RefreshSettingsMenuIfOpen()
	end
end

function VRM.OnOtherGumpArrived(gumpID, data)
	-- Ensure final confirmation gump (454: GUMP_VR_CONFIRM) or dye/statue sub-gump appears cleanly in front!
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if gumpID == VRM.GUMP_CONFIRM or (VRM.WaitingConfirmResult and (now - (VRM.WaitingConfirmSince or 0)) <= 12.0) then
		if GumpsParsing and GumpsParsing.ToShow then
			GumpsParsing.ToShow[gumpID] = 1
		end
		local cWin = type(data) == "table" and data.windowName or nil
		if cWin and cWin ~= "" and DoesWindowNameExist(cWin) then
			ShowRawGumpInFront(gumpID, cWin)
		end
	end
end

function VRM.InterceptRClick(clickedWin)
	local gid = ResolveGumpTypeFromWindow(clickedWin)
	if gid == VRM.GUMP_CATEGORIES or gid == VRM.GUMP_MAIN or gid == VRM.GUMP_SIX_MONTHS then
		-- Park instead of sending right-click Cancel packet to server!
		VRM.ParkGump(true)
		return true
	end
	return false
end

function VRM.InterceptButtonClick(clickedWin)
	if not clickedWin or clickedWin == "" then
		return false
	end
	local gid = ResolveGumpTypeFromWindow(clickedWin)
	if gid == VRM.GUMP_MAIN or gid == VRM.GUMP_SIX_MONTHS then
		local gd = GumpData and GumpData.Gumps and GumpData.Gumps[gid]
		if gd and gd.Buttons and gd.Buttons[2] == clickedWin then
			VRM.ParkGump(true)
			return true
		end
		local bTxt = ""
		if ButtonGetText then
			local ok, w = pcall(ButtonGetText, clickedWin)
			if ok and w and w ~= L"" then bTxt = CleanGumpWString(w) end
		end
		if ClassifyControlKeyword(bTxt) == "CANCEL" then
			VRM.ParkGump(true)
			return true
		end
		-- User clicked OKAY / YES on the original Yes/No acquisition screen!
		VRM._UserApprovedPrompt    = true
		VRM._StandardSessionActive = true
		VRM.ViewMode               = "standard"
		return false
	end

	if gid == VRM.GUMP_CATEGORIES then
		if VRM.CancelBtnWin and clickedWin == VRM.CancelBtnWin then
			VRM.ParkGump(true)
			return true
		end
		-- Double-check button text in case standard gump was refreshed before ParseGump453 ran
		local bTxt = ""
		if ButtonGetText then
			local ok, w = pcall(ButtonGetText, clickedWin)
			if ok and w and w ~= L"" then bTxt = CleanGumpWString(w) end
		end
		if ClassifyControlKeyword(bTxt) == "CANCEL" then
			VRM.ParkGump(true)
			return true
		end
		-- If a page-switch button was clicked inside Plan A, trigger a background re-parse on next tick
		VRM._RescanTicks = 2
	end
	return false
end

function VRM.OnGumpTick()
	-- 0. Once PlayerId becomes available after login, sync character-scoped settings once
	local curCharKey = GetActiveCharKey()
	if curCharKey and VRM._SyncedCharKey ~= curCharKey and VRM._CharSettingsLoaded then
		VRM.OnCharacterSettingsReady(false)
	end

	-- 1. Retry pending Button 1 auto-upgrade on 452 / 403 (ONLY in "artemis" mode or explicit PendingOpenCustom)
	if VRM._PendingPromptPress then
		for gid, tries in pairs(VRM._PendingPromptPress) do
			if VRM.GetDisplayStyle() == "original" and not VRM.PendingOpenCustom then
				VRM._PendingPromptPress[gid] = nil
			else
				local gd, rWin = GetRawGumpEntry(gid)
				if not gd or not rWin or tries > 20 then
					VRM._PendingPromptPress[gid] = nil
				else
					TryAutoUpgradePromptGump(gid, gd)
				end
			end
		end
	end

	-- 1b. Deferred Gump 403 original Yes/No dialog (if Gump 452 did not arrive in the same login burst)
	if (VRM._Pending403DialogTicks or 0) > 0 then
		VRM._Pending403DialogTicks = VRM._Pending403DialogTicks - 1
		if VRM._Pending403DialogTicks == 0 then
			local d452, w452 = GetRawGumpEntry(VRM.GUMP_MAIN)
			local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
			local d403, w403 = GetRawGumpEntry(VRM.GUMP_SIX_MONTHS)
			if d403 and w403 and not (d452 and w452) and not (d453 and w453)
				and not VRM.InitialPromptHandled and VRM.GetDisplayStyle() == "original" then
				VRM.InitialPromptHandled = true
				if VRM.GetAutoShowOnLogin() then
					VRM._StandardSessionActive = true
					VRM.ShowOriginalSixMonthsDialog()
				end
			end
		end
	end

	local isCustomOpen = DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName)

	-- 2. Post-arrival / post-click rescan once GenericGump.FixGarbledLabels has decoded UTF-8 tokens
	if (VRM._RescanTicks or 0) > 0 then
		VRM._RescanTicks = VRM._RescanTicks - 1
		if VRM._RescanTicks == 0 then
			local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
			if d453 and w453 then
				local oldSig = VRM._LastParseSig
				VRM.ParseGump453(d453)
				if isCustomOpen and VRM._LastParseSig ~= oldSig then
					VRM.RefreshUI()
				end
			end
		end
	end

	-- 3. Realtime incremental search dirty-check ONLY while Plan B window is visible (0.00ms when closed!)
	if isCustomOpen and Artemis.UI and Artemis.UI.GetEditBoxText then
		local boxName = VRM.WindowName .. "SearchBox"
		if DoesWindowNameExist(boxName .. "Input") then
			local wTxt = Artemis.UI.GetEditBoxText(boxName)
			local sTxt = (wTxt and Artemis.S and Artemis.S(wTxt)) or ""
			if sTxt ~= VRM._LastEditText then
				VRM._LastEditText = sTxt
				VRM.SearchQuery   = sTxt
				VRM.RebuildFilteredItems(true)
				VRM.RefreshUI()
			end
		end
	end

	-- 4. Expire stale WaitingConfirmResult flag if server didn't respond within 15s
	if VRM.WaitingConfirmResult then
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		if (now - (VRM.WaitingConfirmSince or 0)) > 15.0 then
			VRM.WaitingConfirmResult = false
		end
	end
end

----------------------------------------------------------------
-- 8. Interactive Actions inside Plan B Custom Browser
----------------------------------------------------------------
function VRM.OnClickCategory(catIdx)
	local cat = VRM.Categories[catIdx]
	if not cat then
		return
	end
	VRM.ActiveCatIndex      = catIdx
	VRM._PendingSubCatLabel = cat.name
	VRM.ItemPage            = 1

	local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if not d453 or not w453 then
		VRM.RefreshUI()
		return
	end

	if cat.btnWin and DoesWindowNameExist(cat.btnWin) then
		PressRawButtonByWin(w453, cat.btnWin)
		-- Local page switch in GenericGump happens immediately; server response (if any) arrives asynchronously
		VRM.ParseGump453(d453)
		VRM._RescanTicks = 2
	elseif cat.isActiveOnServer then
		-- Already the active category on the server gump (button omitted by server on active tab)
		VRM.RebuildFilteredItems(true)
	elseif VRM.BackBtnWin and DoesWindowNameExist(VRM.BackBtnWin) then
		-- Multi-page classic gump: return to Page 1 first, then click target category if available
		PressRawButtonByWin(w453, VRM.BackBtnWin)
		VRM.ParseGump453(d453)
		for idx, c in ipairs(VRM.Categories) do
			if NormalizeCategoryKey(c.name) == NormalizeCategoryKey(cat.name) and c.btnWin and DoesWindowNameExist(c.btnWin) then
				VRM.ActiveCatIndex = idx
				PressRawButtonByWin(w453, c.btnWin)
				VRM.ParseGump453(d453)
				break
			end
		end
		VRM._RescanTicks = 2
	end
	VRM.RefreshUI()
end

function VRM.OnClickServerBack()
	local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if d453 and w453 and VRM.BackBtnWin and DoesWindowNameExist(VRM.BackBtnWin) then
		VRM._PendingSubCatLabel = nil
		PressRawButtonByWin(w453, VRM.BackBtnWin)
		VRM.ParseGump453(d453)
		VRM._RescanTicks = 2
		VRM.RefreshUI()
	end
end

function VRM.OnClickSelectRewardItem(itemEntry)
	if not itemEntry then
		return
	end
	local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if not d453 or not w453 then
		VRM.ShowNoRewardNotice()
		return
	end
	if not itemEntry.btnWin or not DoesWindowNameExist(itemEntry.btnWin) then
		VRM.ParseGump453(d453)
		VRM.RefreshUI()
		return
	end

	-- If this row is a 1-column category shortcut, open that category inside Plan B!
	if itemEntry.isCatShortcut then
		for idx, c in ipairs(VRM.Categories) do
			if c.btnWin == itemEntry.btnWin or c.name == itemEntry.name then
				VRM.OnClickCategory(idx)
				return
			end
		end
		PressRawButtonByWin(w453, itemEntry.btnWin)
		VRM.ParseGump453(d453)
		VRM._RescanTicks = 2
		VRM.RefreshUI()
		return
	end

	-- Real reward item selection: hide Plan B so the server's final confirmation gump (454 etc.) appears cleanly in front!
	local UI = Artemis.UI
	if DoesWindowNameExist(VRM.WindowName) and WindowGetShowing(VRM.WindowName) then
		if UI and UI.BlurWindowEditBoxes then
			UI.BlurWindowEditBoxes(VRM.WindowName)
		end
		if UI and UI.SaveWindowPos then
			UI.SaveWindowPos(VRM.WindowName)
		end
		WindowSetShowing(VRM.WindowName, false)
	end

	VRM.WaitingConfirmResult = true
	VRM.WaitingConfirmSince  = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	PressRawButtonByWin(w453, itemEntry.btnWin)
end

function VRM.StepCatPage(delta)
	local totalCats = #VRM.Categories
	local maxPages  = math.max(1, math.ceil(totalCats / VRM.CAT_SLOTS))
	local nextPage  = VRM.CatPage + delta
	if nextPage >= 1 and nextPage <= maxPages then
		VRM.CatPage = nextPage
		VRM.RefreshUI()
		return
	end
	-- If at edge and server gump has native category prev/next arrows, press them!
	local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if d453 and w453 then
		local arrowWin = (delta < 0) and VRM.CatPrevBtnWin or VRM.CatNextBtnWin
		if arrowWin and DoesWindowNameExist(arrowWin) then
			PressRawButtonByWin(w453, arrowWin)
			VRM.ParseGump453(d453)
			VRM._RescanTicks = 2
			VRM.RefreshUI()
		end
	end
end

function VRM.StepItemPage(delta)
	local totalItems = #VRM.FilteredItems
	local maxPages   = math.max(1, math.ceil(totalItems / VRM.ITEM_SLOTS))
	local nextPage   = VRM.ItemPage + delta
	if nextPage >= 1 and nextPage <= maxPages then
		VRM.ItemPage = nextPage
		VRM.RefreshUI()
		return
	end
	-- If at edge and server gump has native item prev/next arrows, press them!
	local d453, w453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
	if d453 and w453 then
		local arrowWin = (delta < 0) and VRM.ItemPrevBtnWin or VRM.ItemNextBtnWin
		if arrowWin and DoesWindowNameExist(arrowWin) then
			PressRawButtonByWin(w453, arrowWin)
			VRM.ItemPage = 1
			VRM.ParseGump453(d453)
			VRM._RescanTicks = 2
			VRM.RefreshUI()
		end
	end
end

function VRM.ClearSearch()
	VRM.SearchQuery   = ""
	VRM._LastEditText = ""
	if Artemis.UI and Artemis.UI.SetEditBoxText and DoesWindowNameExist(VRM.WindowName .. "SearchBox") then
		Artemis.UI.SetEditBoxText(VRM.WindowName .. "SearchBox", "")
	end
	VRM.RebuildFilteredItems(true)
	VRM.RefreshUI()
end

----------------------------------------------------------------
-- 9. Guidance Dialog When No Parked Reward Gump Exists
----------------------------------------------------------------
function VRM.ShowNoRewardNotice()
	local UI = Artemis.UI
	if not UI then return end

	local nWin = VRM.NoticeWindowName
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	if not DoesWindowNameExist(nWin) then
		UI.CreateWindow({
			name     = nWin,
			width    = VRM.NOTICE_W,
			height   = VRM.NOTICE_H,
			point    = "center",
			x        = 0,
			y        = 0,
			layer    = "popup",
			visible  = false,
			movable  = true,
			savePos  = false,
			onRClick = function()
				WindowSetShowing(nWin, false)
			end,
		})

		UI.CreateLabel(nWin, nWin .. "Title", {
			text      = "年次褒賞（長期報奨）のご案内",
			x         = 16,
			y         = 10,
			width     = VRM.NOTICE_W - 60,
			height    = 22,
			fontScale = 0.88,
			wordWrap  = false,
			color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
		})

		UI.CreateButton(nWin, nWin .. "BtnX", {
			text    = "X",
			x       = VRM.NOTICE_W - 38,
			y       = 8,
			width   = 26,
			height  = 22,
			style   = "danger",
			onClick = function()
				WindowSetShowing(nWin, false)
			end,
		})

		UI.CreateDivider(nWin, nWin .. "Div", {
			x      = 14,
			y      = 36,
			width  = VRM.NOTICE_W - 28,
			height = 1,
		})

		UI.CreateCard(nWin, nWin .. "BodyCard", {
			x      = 14,
			y      = 44,
			width  = VRM.NOTICE_W - 28,
			height = 132,
		})

		UI.CreateLabel(nWin, nWin .. "BodyLbl", {
			text      = "",
			x         = 24,
			y         = 52,
			width     = VRM.NOTICE_W - 48,
			height    = 118,
			font      = "UO_Chat_UMEGOTHIC_13pt",
			fontScale = 0.92,
			wordWrap  = true,
			color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
		})

		UI.CreateButton(nWin, nWin .. "BtnOk", {
			text      = "閉じる (OK)",
			x         = math.floor((VRM.NOTICE_W - 132) * 0.5),
			y         = 185,
			width     = 132,
			height    = 28,
			fontScale = 0.84,
			style     = "primary",
			onClick   = function()
				WindowSetShowing(nWin, false)
			end,
		})
	end

	local msg
	if VRM.EverReceivedInSession then
		msg = "現在保持中の年次褒賞ガンプはありません。\n\n・今回のログイン中に褒賞の受け取りが完了したか、サーバー側からガンプが閉じられています。\n・残りの受取枠がある場合は、一度再ログインするとサーバーから再取得されます。"
	else
		msg = "現在、待機中の年次褒賞（長期報奨）データはありません。\n\n① このアカウントに未受取の褒賞枠がない場合、サーバーから褒賞ガンプは送信されません。\n② UIリロード直後の場合は、一度キャラクター選択へ再ログインすると再取得されます。"
	end

	UI.SetText(nWin .. "Title", "年次褒賞（長期報奨）のご案内", theme.TextAccent)
	UI.SetText(nWin .. "BodyLbl", msg, theme.TextPrimary)
	WindowSetShowing(nWin, true)
	PrintSystemNotice("[Artemis] 現在待機中の年次褒賞ガンプはありません（未受取枠がないか、UI再読込後で未受信の状態です）。")
end

----------------------------------------------------------------
-- 10. Plan B Custom Browser Construction & Rendering
----------------------------------------------------------------
function VRM.EnsureWindowBuilt()
	local win = VRM.WindowName
	if DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	if not UI then
		return
	end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local winW  = VRM.WIN_W
	local winH  = VRM.WIN_H

	UI.CreateWindow({
		name     = win,
		width    = winW,
		height   = winH,
		point    = "center",
		x        = 0,
		y        = 0,
		visible  = false,
		movable  = true,
		savePos  = true,
		onShown  = function()
			VRM.ApplyScale(true)
			VRM.RefreshUI()
		end,
		onRClick = function()
			-- Right-clicking Plan B parks the gump safely without sending Cancel to server!
			VRM.ParkGump(true)
		end,
		onMouseWheel = function(_, x, _, delta)
			local d = tonumber(delta) or 0
			if d == 0 then return end
			local step = (d > 0) and -1 or 1
			local sc = VRM.GetEffectiveWindowScale(VRM.GetWindowScale())
			local localX = (tonumber(x) or 400) / (sc > 0 and sc or 1.0)
			if localX < 252 then
				VRM.StepCatPage(step)
			else
				VRM.StepItemPage(step)
			end
		end,
	})

	-- 1. Header Bar (Title, Scale Buttons, [標準ガンプで開く], [×])
	UI.CreateLabel(win, win .. "TitleLbl", {
		text      = "年次褒賞（長期報奨）セレクター",
		x         = 16,
		y         = 9,
		width     = 268,
		height    = 22,
		fontScale = 0.88,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateLabel(win, win .. "ScaleLbl", {
		text      = "倍率:",
		x         = 286,
		y         = 11,
		width     = 44,
		height    = 18,
		fontScale = 0.73,
		align     = "right",
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	local curScale = VRM.GetWindowScale()
	local sBtnX = 334
	for idx, scVal in ipairs(VRM.SCALE_CHOICES) do
		local pct    = math.floor(scVal * 100 + 0.5)
		local btnW   = (pct >= 100) and 44 or 38
		local scCopy = scVal
		UI.CreateButton(win, win .. "BtnScale" .. tostring(idx), {
			text      = string.format("%d%%", pct),
			x         = sBtnX,
			y         = 8,
			width     = btnW,
			height    = 22,
			fontScale = 0.76,
			style     = (math.abs(curScale - scVal) < 0.01) and "primary" or "default",
			tooltip   = string.format("年次褒賞ウィンドウの表示倍率を %d%% に切り替えます。", pct),
			onClick   = function()
				VRM.SetWindowScaleChoice(scCopy)
			end,
		})
		sBtnX = sBtnX + btnW + 3
	end

	UI.CreateButton(win, win .. "BtnSwitchStd", {
		text      = "標準ガンプ（オリジナル画面）で開く",
		x         = 512,
		y         = 7,
		width     = 268,
		height    = 24,
		fontScale = 0.80,
		style     = "warning",
		tooltip   = "【ワンクリック標準ガンプ切替（通信ラグ 0ms）】\n裏で保持している UO オリジナルの年次褒賞ガンプ画面へそのまま切り替えます。\n※オリジナル画面側で右クリックや Cancel を押しても破棄されず、ログイン中は設定画面からいつでも再度開けます。",
		onClick   = function()
			VRM.SwitchToStandardGump()
		end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text      = "X",
		x         = winW - 38,
		y         = 7,
		width     = 26,
		height    = 24,
		style     = "danger",
		tooltip   = "画面を閉じてバックグラウンド待機にします（サーバーへ Cancel は送らないため、設定画面から何度でも開き直せます）。",
		onClick   = function()
			VRM.ParkGump(true)
		end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", {
		x      = 12,
		y      = 37,
		width  = winW - 24,
		height = 1,
	})

	-- 2. Status Banner & Realtime Keyword Search Bar
	UI.CreateCard(win, win .. "StatusCard", {
		x      = 12,
		y      = 43,
		width  = 454,
		height = 34,
	})

	UI.CreateLabel(win, win .. "StatusBadgeLbl", {
		text      = "",
		x         = 22,
		y         = 51,
		width     = 434,
		height    = 20,
		font      = "UO_Chat_UMEGOTHIC_13pt",
		fontScale = 0.88,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
	})

	UI.CreateCard(win, win .. "SearchCard", {
		x      = 472,
		y      = 43,
		width  = 340,
		height = 34,
	})

	UI.CreateLabel(win, win .. "SearchLbl", {
		text      = "検索:",
		x         = 480,
		y         = 51,
		width     = 44,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateEditBox(win, win .. "SearchBox", {
		x        = 522,
		y        = 47,
		width    = 226,
		height   = 26,
		text     = "",
		template = "ArtemisCrispEditBoxTemplate",
		font     = "UO_Chat_UMEGOTHIC_13pt",
		onEnter  = function(wText)
			local s = (wText and Artemis.S and Artemis.S(wText)) or ""
			VRM._LastEditText = s
			VRM.SearchQuery   = s
			VRM.RebuildFilteredItems(true)
			VRM.RefreshUI()
		end,
		onEscape = function()
			VRM.ClearSearch()
		end,
	})

	UI.CreateButton(win, win .. "BtnClearSearch", {
		text      = "クリア",
		x         = 754,
		y         = 47,
		width     = 52,
		height    = 26,
		fontScale = 0.76,
		style     = "default",
		tooltip   = "検索キーワードをクリアして全件表示に戻します（例: エセリアル / 染め桶 / スタチュー / ポータル）。",
		onClick   = function()
			VRM.ClearSearch()
		end,
	})

	-- 3. Left Pane: Categories (10 Pooled Buttons + Pager)
	UI.CreateCard(win, win .. "CatPaneCard", {
		x      = 12,
		y      = 83,
		width  = 236,
		height = 407,
	})

	UI.CreateLabel(win, win .. "CatHeaderLbl", {
		text      = "■ カテゴリ一覧",
		x         = 22,
		y         = 90,
		width     = 146,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(win, win .. "BtnServerBack", {
		text      = "◀ 戻る",
		x         = 170,
		y         = 88,
		width     = 70,
		height    = 22,
		fontScale = 0.75,
		style     = "warning",
		tooltip   = "上位のカテゴリ一覧ページへ戻ります。",
		onClick   = function()
			VRM.OnClickServerBack()
		end,
	})
	WindowSetShowing(win .. "BtnServerBack", false)

	UI.CreateDivider(win, win .. "CatHeaderDiv", {
		x      = 20,
		y      = 113,
		width  = 220,
		height = 1,
	})

	for i = 1, VRM.CAT_SLOTS do
		local slotIdx = i
		local cBtn = win .. "CatBtn" .. tostring(i)
		UI.CreateButton(win, cBtn, {
			text      = "",
			x         = 20,
			y         = 119 + (i - 1) * 33,
			width     = 220,
			height    = 30,
			align     = "left",
			font      = "UO_Chat_UMEGOTHIC_15pt",
			fontScale = 0.88,
			style     = "default",
			onClick   = function()
				local realIdx = (VRM.CatPage - 1) * VRM.CAT_SLOTS + slotIdx
				VRM.OnClickCategory(realIdx)
			end,
		})
	end

	UI.CreateButton(win, win .. "BtnCatPrev", {
		text      = "◀ 前",
		x         = 20,
		y         = 456,
		width     = 54,
		height    = 26,
		fontScale = 0.76,
		style     = "default",
		onClick   = function()
			VRM.StepCatPage(-1)
		end,
	})

	UI.CreateLabel(win, win .. "CatPageLbl", {
		text      = "1 / 1",
		x         = 76,
		y         = 460,
		width     = 108,
		height    = 18,
		align     = "center",
		fontScale = 0.74,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	UI.CreateButton(win, win .. "BtnCatNext", {
		text      = "次 ▶",
		x         = 186,
		y         = 456,
		width     = 54,
		height    = 26,
		fontScale = 0.76,
		style     = "default",
		onClick   = function()
			VRM.StepCatPage(1)
		end,
	})

	-- 4. Right Pane: Reward Items (7 Pooled Cards + TileArt Sprite + Pager)
	UI.CreateCard(win, win .. "ItemPaneCard", {
		x      = 256,
		y      = 83,
		width  = 556,
		height = 407,
	})

	UI.CreateLabel(win, win .. "ItemHeaderLbl", {
		text      = "■ 褒賞アイテム一覧",
		x         = 268,
		y         = 90,
		width     = 448,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(win, win .. "BtnRescan", {
		text      = "再読込",
		x         = 724,
		y         = 88,
		width     = 80,
		height    = 22,
		fontScale = 0.75,
		style     = "default",
		tooltip   = "裏で保持しているサーバーガンプの表示内容を再スキャンして最新状態に更新します。",
		onClick   = function()
			local d453 = GetRawGumpEntry(VRM.GUMP_CATEGORIES)
			if d453 then
				VRM.ParseGump453(d453)
			end
			VRM.RefreshUI()
		end,
	})

	UI.CreateDivider(win, win .. "ItemHeaderDiv", {
		x      = 264,
		y      = 113,
		width  = 540,
		height = 1,
	})

	for r = 1, VRM.ITEM_SLOTS do
		local rowSlot = r
		local rp      = win .. "ItemRow" .. tostring(r)
		local ry      = 119 + (r - 1) * 48

		UI.CreateCard(win, rp .. "Card", {
			x      = 264,
			y      = ry,
			width  = 540,
			height = 44,
		})

		UI.CreateCard(win, rp .. "IconBox", {
			x      = 270,
			y      = ry + 3,
			width  = 38,
			height = 38,
			bg     = theme.SlotOccupiedBG or { r = 14, g = 18, b = 26, a = 0.94 },
			border = theme.SlotOccupiedBorder or { r = 58, g = 74, b = 98, a = 0.92 },
		})

		CreateWindowFromTemplate(rp .. "Sprite", "ArtemisItemSpriteTemplate", win)
		UI.Anchor(rp .. "Sprite", "center", rp .. "IconBox", "center", 0, 0)

		UI.CreateLabel(win, rp .. "NameLbl", {
			text      = "",
			x         = 316,
			y         = ry + 5,
			width     = 368,
			height    = 20,
			font      = "UO_Chat_UMEGOTHIC_15pt",
			fontScale = 0.90,
			wordWrap  = false,
			color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
		})

		UI.CreateLabel(win, rp .. "SubLbl", {
			text      = "",
			x         = 316,
			y         = ry + 25,
			width     = 368,
			height    = 16,
			font      = "UO_Chat_UMEGOTHIC_13pt",
			fontScale = 0.80,
			wordWrap  = false,
			color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
		})

		UI.CreateButton(win, rp .. "SelectBtn", {
			text      = "選択する",
			x         = 692,
			y         = ry + 7,
			width     = 104,
			height    = 30,
			fontScale = 0.82,
			style     = "primary",
			onClick   = function()
				local itemIdx = (VRM.ItemPage - 1) * VRM.ITEM_SLOTS + rowSlot
				VRM.OnClickSelectRewardItem(VRM.FilteredItems[itemIdx])
			end,
		})
	end

	UI.CreateLabel(win, win .. "EmptyGuideLbl", {
		text      = "",
		x         = 276,
		y         = 236,
		width     = 516,
		height    = 72,
		align     = "center",
		font      = "UO_Chat_UMEGOTHIC_15pt",
		fontScale = 0.88,
		wordWrap  = true,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})
	WindowSetShowing(win .. "EmptyGuideLbl", false)

	UI.CreateButton(win, win .. "BtnItemPrev", {
		text      = "◀ 前頁",
		x         = 264,
		y         = 456,
		width     = 68,
		height    = 26,
		fontScale = 0.78,
		style     = "default",
		onClick   = function()
			VRM.StepItemPage(-1)
		end,
	})

	UI.CreateLabel(win, win .. "ItemPageLbl", {
		text      = "1 / 1 ページ",
		x         = 340,
		y         = 460,
		width     = 388,
		height    = 18,
		align     = "center",
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	UI.CreateButton(win, win .. "BtnItemNext", {
		text      = "次頁 ▶",
		x         = 736,
		y         = 456,
		width     = 68,
		height    = 26,
		fontScale = 0.78,
		style     = "default",
		onClick   = function()
			VRM.StepItemPage(1)
		end,
	})

	-- 5. Footer Guidance & Quick Synced Auto-Show Toggle
	UI.CreateLabel(win, win .. "FooterNoteLbl", {
		text      = "※ ×ボタンや右クリックで閉じても、ログイン中は「設定 ➔ ゲーム操作・安全設定」からいつでも再度開けます",
		x         = 16,
		y         = 502,
		width     = 598,
		height    = 20,
		font      = "UO_Chat_UMEGOTHIC_13pt",
		fontScale = 0.82,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	UI.CreateButton(win, win .. "BtnAutoShowToggle", {
		text      = "ログイン自動表示: ON",
		x         = 620,
		y         = 498,
		width     = 192,
		height    = 24,
		fontScale = 0.76,
		style     = "success",
		tooltip   = "ワールド入場（ログイン）時に未受取の年次褒賞がある場合の自動表示 ON / OFF を切り替えます。\n※OFF にしても裏でガンプ権利は保持されるため、設定画面からいつでも開けます。",
		onClick   = function()
			VRM.SetAutoShowOnLogin(not VRM.GetAutoShowOnLogin())
		end,
	})
end

function VRM.RefreshUI()
	local win = VRM.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	if not UI then
		return
	end
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	-- 1. Header & Scale Buttons
	UI.SetText(win .. "TitleLbl", "年次褒賞（長期報奨）セレクター", theme.TextAccent)
	UI.SetText(win .. "ScaleLbl", "倍率:", theme.TextSecondary)
	local curScale = VRM.GetWindowScale()
	for idx, scVal in ipairs(VRM.SCALE_CHOICES) do
		local sBtn = win .. "BtnScale" .. tostring(idx)
		if DoesWindowNameExist(sBtn) then
			local pct   = math.floor(scVal * 100 + 0.5)
			local isSel = (math.abs(curScale - scVal) < 0.01)
			UI.SetButtonStyle(sBtn, isSel and "primary" or "default", string.format("%d%%", pct))
		end
	end
	UI.SetButtonStyle(win .. "BtnSwitchStd", "warning", "標準ガンプ（オリジナル画面）で開く")

	-- 2. Status Banner & Search Clear Button
	local statusLine = VRM.HeaderStatusText ~= "" and VRM.HeaderStatusText or "未受取の年次褒賞があります ― カテゴリとアイテムを選択してください"
	local fitStatus  = UI.FitTextToWidth and UI.FitTextToWidth(statusLine, "UO_Chat_UMEGOTHIC_13pt", 0.88, 432, "..") or statusLine
	UI.SetText(win .. "StatusBadgeLbl", fitStatus, theme.TextPrimary)
	if UI.SetCardTooltip then
		UI.SetCardTooltip(win .. "StatusCard", statusLine)
	end
	local hasQuery = (VRM.SearchQuery and VRM.SearchQuery ~= "")
	UI.SetButtonStyle(win .. "BtnClearSearch", hasQuery and "warning" or "default", "クリア")

	-- 3. Left Pane Categories
	UI.SetText(win .. "CatHeaderLbl", "■ カテゴリ一覧", theme.TextAccent)
	local hasBack = (VRM.BackBtnWin ~= nil and DoesWindowNameExist(VRM.BackBtnWin))
	WindowSetShowing(win .. "BtnServerBack", hasBack)

	local totalCats   = #VRM.Categories
	local maxCatPages = math.max(1, math.ceil(totalCats / VRM.CAT_SLOTS))
	if VRM.CatPage > maxCatPages then VRM.CatPage = maxCatPages end

	for i = 1, VRM.CAT_SLOTS do
		local cBtn    = win .. "CatBtn" .. tostring(i)
		local realIdx = (VRM.CatPage - 1) * VRM.CAT_SLOTS + i
		local cat     = VRM.Categories[realIdx]
		if not cat then
			WindowSetShowing(cBtn, false)
		else
			WindowSetShowing(cBtn, true)
			local isSel   = (realIdx == VRM.ActiveCatIndex)
			local prefix  = isSel and "▶ " or "・"
			local rawLbl  = prefix .. tostring(cat.name or "")
			local dispLbl = UI.FitTextToWidth and UI.FitTextToWidth(rawLbl, "UO_Chat_UMEGOTHIC_15pt", 0.88, 206, "..") or rawLbl
			UI.SetButtonStyle(cBtn, isSel and "primary" or "default", dispLbl)
			if UI.Buttons[cBtn] then
				UI.Buttons[cBtn].tooltip = "【カテゴリ】 " .. tostring(cat.name or "")
			end
		end
	end

	local canCatPrev = (VRM.CatPage > 1) or (VRM.CatPrevBtnWin ~= nil and DoesWindowNameExist(VRM.CatPrevBtnWin))
	local canCatNext = (VRM.CatPage < maxCatPages) or (VRM.CatNextBtnWin ~= nil and DoesWindowNameExist(VRM.CatNextBtnWin))
	UI.SetButtonStyle(win .. "BtnCatPrev", canCatPrev and "primary" or "default", "◀ 前")
	UI.SetButtonStyle(win .. "BtnCatNext", canCatNext and "primary" or "default", "次 ▶")
	UI.SetText(win .. "CatPageLbl", string.format("%d / %d (%d種)", VRM.CatPage, maxCatPages, totalCats), theme.TextSecondary)

	-- 4. Right Pane Reward Items
	local activeCat   = VRM.Categories[VRM.ActiveCatIndex]
	local activeTitle = (activeCat and activeCat.name) or "すべて"
	local totalItems  = #VRM.FilteredItems
	local maxItemPages = math.max(1, math.ceil(totalItems / VRM.ITEM_SLOTS))
	if VRM.ItemPage > maxItemPages then VRM.ItemPage = maxItemPages end

	local headerStr = hasQuery
		and string.format("■ 検索結果: \"%s\" (%d 件ヒット)", VRM.SearchQuery, totalItems)
		or string.format("■ 褒賞アイテム一覧 ― %s (%d 件)", activeTitle, totalItems)
	local fitHdr = UI.FitTextToWidth and UI.FitTextToWidth(headerStr, nil, 0.80, 444, "..") or headerStr
	UI.SetText(win .. "ItemHeaderLbl", fitHdr, theme.TextAccent)

	if totalItems == 0 then
		WindowSetShowing(win .. "EmptyGuideLbl", true)
		local emptyMsg = hasQuery
			and "条件に一致する褒賞アイテムがこのカテゴリ内に見つかりませんでした。\n左側の別カテゴリを選択するか、検索ボックスの［クリア］を押してください。"
			or "このカテゴリに現在選択可能な褒賞アイテムはありません。\n左側の「カテゴリ一覧」から別のカテゴリを選択してください。"
		UI.SetText(win .. "EmptyGuideLbl", emptyMsg, theme.TextSecondary)
	else
		WindowSetShowing(win .. "EmptyGuideLbl", false)
	end

	for r = 1, VRM.ITEM_SLOTS do
		local rp      = win .. "ItemRow" .. tostring(r)
		local itemIdx = (VRM.ItemPage - 1) * VRM.ITEM_SLOTS + r
		local item    = VRM.FilteredItems[itemIdx]

		if not item then
			if UI.SetCardTooltip then
				UI.SetCardTooltip(rp .. "Card", nil)
			end
			WindowSetShowing(rp .. "Card", false)
			WindowSetShowing(rp .. "IconBox", false)
			WindowSetShowing(rp .. "Sprite", false)
			WindowSetShowing(rp .. "NameLbl", false)
			WindowSetShowing(rp .. "SubLbl", false)
			WindowSetShowing(rp .. "SelectBtn", false)
		else
			WindowSetShowing(rp .. "Card", true)
			WindowSetShowing(rp .. "IconBox", true)
			WindowSetShowing(rp .. "NameLbl", true)
			WindowSetShowing(rp .. "SubLbl", true)
			WindowSetShowing(rp .. "SelectBtn", true)

			local rowBg  = ((r % 2) == 1) and (theme.RowOddBG or { r = 18, g = 24, b = 34 }) or (theme.RowEvenBG or { r = 15, g = 20, b = 30 })
			local rowBdr = theme.CardBorder or { r = 42, g = 56, b = 78 }
			UI.ApplyStyle(rp .. "CardBG", { r = rowBg.r, g = rowBg.g, b = rowBg.b, a = 0.90 })
			UI.ApplyStyle(rp .. "CardBorder", { r = rowBdr.r, g = rowBdr.g, b = rowBdr.b, a = 0.88 })
			if UI.Cards[rp .. "Card"] then
				UI.Cards[rp .. "Card"].bg     = { r = rowBg.r, g = rowBg.g, b = rowBg.b, a = 0.90 }
				UI.Cards[rp .. "Card"].border = { r = rowBdr.r, g = rowBdr.g, b = rowBdr.b, a = 0.88 }
			end

			local dispName = UI.FitTextToWidth and UI.FitTextToWidth(item.name or "", "UO_Chat_UMEGOTHIC_15pt", 0.90, 364, "..") or (item.name or "")
			local subStr   = item.subText or ""
			if not item.isCatShortcut then
				subStr = (subStr ~= "" and (subStr .. "  |  ") or "") .. "押下後に最終確認ガンプが表示されます"
			end
			local dispSub  = UI.FitTextToWidth and UI.FitTextToWidth(subStr, "UO_Chat_UMEGOTHIC_13pt", 0.80, 364, "..") or subStr

			UI.SetText(rp .. "NameLbl", dispName, theme.TextPrimary)
			UI.SetText(rp .. "SubLbl", dispSub, theme.TextSecondary)

			local tipText = "【" .. tostring(item.name or "") .. "】\n"
				.. (item.isCatShortcut
					and "クリックするとこのカテゴリの褒賞アイテム一覧を開きます。"
					or "［選択する］を押すと、サーバーの最終確認ガンプ（外観プレビュー＆ Yes/No 確認）が開きます。\n※ここを押しただけでは即座に消費されませんのでご安心ください。")
			if UI.SetCardTooltip then
				UI.SetCardTooltip(rp .. "Card", tipText)
			end

			if item.isCatShortcut then
				UI.SetButtonStyle(rp .. "SelectBtn", "default", "開く ▶")
			else
				UI.SetButtonStyle(rp .. "SelectBtn", "primary", "選択する")
			end
			if UI.Buttons[rp .. "SelectBtn"] then
				UI.Buttons[rp .. "SelectBtn"].tooltip = tipText
			end

			-- Render UO TileArt icon via EquipmentData.UpdateItemIcon (respecting TileArtCache & Hue blackout rules)
			if EquipmentData and EquipmentData.UpdateItemIcon and (tonumber(item.tileId) or 0) > 0 then
				WindowSetShowing(rp .. "Sprite", true)
				local sc = VRM._IconScratch
				sc.objectType = tonumber(item.tileId) or 3649
				sc.hueId      = tonumber(item.hueId) or 0
				sc.quantity   = nil
				sc.iconName   = nil
				sc.iconScale  = nil
				sc.newWidth   = nil
				sc.newHeight  = nil
				sc.hue        = nil
				pcall(EquipmentData.UpdateItemIcon, rp .. "Sprite", sc)
				local eff = VRM.GetEffectiveWindowScale(VRM.GetWindowScale())
				WindowSetScale(rp .. "Sprite", eff)
			else
				WindowSetShowing(rp .. "Sprite", false)
			end
		end
	end

	local canItemPrev = (VRM.ItemPage > 1) or (VRM.ItemPrevBtnWin ~= nil and DoesWindowNameExist(VRM.ItemPrevBtnWin))
	local canItemNext = (VRM.ItemPage < maxItemPages) or (VRM.ItemNextBtnWin ~= nil and DoesWindowNameExist(VRM.ItemNextBtnWin))
	UI.SetButtonStyle(win .. "BtnItemPrev", canItemPrev and "primary" or "default", "◀ 前頁")
	UI.SetButtonStyle(win .. "BtnItemNext", canItemNext and "primary" or "default", "次頁 ▶")

	UI.SetText(
		win .. "ItemPageLbl",
		string.format("%d / %d ページ （全 %d 件）", VRM.ItemPage, maxItemPages, totalItems),
		theme.TextSecondary
	)

	-- 5. Footer Auto-Show Sync Button
	UI.SetText(
		win .. "FooterNoteLbl",
		"※ ×ボタンや右クリックで閉じても、ログイン中は「設定 ➔ ゲーム操作・安全設定」からいつでも再度開けます",
		theme.TextSecondary
	)
	local autoOn = VRM.GetAutoShowOnLogin()
	UI.SetButtonStyle(
		win .. "BtnAutoShowToggle",
		autoOn and "success" or "default",
		autoOn and "ログイン自動表示: ON" or "ログイン自動表示: OFF"
	)
end

function VRM.ApplyTheme()
	if DoesWindowNameExist(VRM.WindowName) then
		VRM.RefreshUI()
	end
	if DoesWindowNameExist(VRM.NoticeWindowName) and WindowGetShowing(VRM.NoticeWindowName) then
		local theme = (Artemis.Config and Artemis.Config.Theme) or {}
		if Artemis.UI then
			Artemis.UI.SetText(VRM.NoticeWindowName .. "Title", "年次褒賞（長期報奨）のご案内", theme.TextAccent)
		end
	end
end

function VRM.Initialize()
	-- Warm up saved preferences (lazy window construction: 0 C++ widgets allocated on login until needed!)
	local initStyle = VRM.GetDisplayStyle()
	VRM.ViewMode    = (initStyle == "original") and "standard" or "custom"
	VRM.GetAutoShowOnLogin()
	VRM.GetWindowScale()

	if Artemis.Theme and Artemis.Theme.Listeners then
		Artemis.Theme.Listeners["VeteranRewardManager"] = VRM.ApplyTheme
	end

	-- In case a reward gump arrived before boot completed, check GumpData.Gumps once
	if GumpData and GumpData.Gumps then
		for _, gid in ipairs({ VRM.GUMP_MAIN, VRM.GUMP_SIX_MONTHS, VRM.GUMP_CATEGORIES }) do
			if GumpData.Gumps[gid] then
				VRM.OnGumpArrived(gid, GumpData.Gumps[gid])
			end
		end
	end
end

function VRM.Shutdown()
	if DoesWindowNameExist(VRM.WindowName) and Artemis.UI and Artemis.UI.SaveWindowPos then
		Artemis.UI.SaveWindowPos(VRM.WindowName)
	end
end
