----------------------------------------------------------------
-- Artemis Treasure Hunt Navi (トレハンナビ)
-- File: Modules/TreasureHuntNavi.lua
--
-- Features:
-- 1. Single Action ID 5750 (ActionsWindow "utility" + Hotbar live Alert,
--    rich status tooltip, and 7-item right-click context menu).
-- 2. Dual-Mode HUD built 100% with Artemis.UI:
--    - Compact Mode (580x92px): Power, Selected Map, List Toggle,
--      Best Teleport Route Cycler (#1/#2/#3), 1-Click Travel
--      ([Recall][Gate][騎士道][発言] + Home [帰還R][帰還G][帰還J]),
--      [地図表示], and large [⛏ 掘る] button.
--    - Expanded List Mode (580x396px): Facet filter pills, scan/marker
--      toolbar, fixed 6-row pool (RowPool[1..6], zero ScrollWindow!),
--      step scrollbar ([▲]/thumb/[▼] + mouse wheel), page bar, and
--      1-click/drag [★ ホットバー登録].
-- 3. Native RunebookManager (RB.RunebookState / RB.AtlasState) structured
--    rune capture + automated Runic Atlas 3-spread scanner + 1-click travel.
-- 4. 9-Device TeleportDB + GetLandZone(facet, x, y) landmass reachability.
-- 5. Davies' Locker GenericGump coordinate capture + ContainerManager
--    non-destructive map slot highlight + 3-category ground tile markers.
----------------------------------------------------------------

Artemis = Artemis or {}
TreasureHuntNavi = {}
Artemis.TreasureHuntNavi = TreasureHuntNavi

local THN = TreasureHuntNavi
local W = function(s)
	if Artemis and Artemis.W then
		return Artemis.W(tostring(s or ""))
	end
	return StringToWString(tostring(s or ""))
end
local S = function(ws)
	if Artemis and Artemis.S then
		return Artemis.S(ws or L"")
	end
	if type(ws) == "wstring" then
		return WStringToString(ws)
	end
	return tostring(ws or "")
end

----------------------------------------------------------------
-- 1. Constants, Action ID & Window Dimensions
----------------------------------------------------------------
THN.ACTION_ID          = 5750
THN.ICON_ID            = 890070
THN.MARKER_ICON_ID     = 890040
THN.COMMAND_W          = L"script TreasureHuntNavi.ToggleWindow()"

THN.WIN_NAME           = "TreasureHuntNaviWindow"
THN.SET_WIN_NAME       = "TreasureHuntNaviSettingsWindow"
THN.EVENT_WIN          = "TreasureHuntNaviEventListener"
THN.PROBE_WIN          = "TreasureHuntNaviPlayerProbe"
THN.OVERLAY_WIN        = "TreasureHuntNaviMarkerOverlay"
THN.GROUND_FX_WIN      = "TreasureHuntNaviGroundEffect"

THN.WIN_W              = 580
THN.COMPACT_H          = 92
THN.EXPANDED_H         = 396
THN.SET_W              = 500
THN.SET_H              = 446

THN.ROWS_PER_PAGE      = 6
THN.MAX_SAVED_MAPS     = 120
THN.MAX_SAVED_KNOWN    = 160
THN.MAX_SAVED_RUNES    = 240
THN.MAX_SAVED_MARKERS  = 96
THN.MAX_OVERLAY_POOL   = 96
THN.ARRIVAL_DIST       = 8
THN.DIG_RANGE_DIST     = 4

THN.SCALE_CHOICES      = { 0.70, 0.80, 0.90, 1.00, 1.10, 1.25, 1.40 }

-- Context Menu Return Codes (Hotbar / HUD right-click)
THN.CTX_TOGGLE_ENABLED   = 57501
THN.CTX_TOGGLE_WINDOW    = 57502
THN.CTX_TOGGLE_LIST      = 57503
THN.CTX_SCAN_BAGS        = 57504
THN.CTX_SCAN_RUNES       = 57505
THN.CTX_TOGGLE_PARCHMENT = 57506
THN.CTX_CLEAR_MARKERS    = 57507
THN.CTX_OPEN_SETTINGS    = 57508
THN.CTX_HOME_PICK_BASE   = 57600 -- 57601..57840 for selecting Home Rune

-- Item Object Types
THN.MAP_ITEM_TYPES = {
	[5355]  = "tmap", -- 0x14EB Treasure Map (rolled)
	[5356]  = "tmap", -- 0x14EC Treasure Map (unrolled)
	[5357]  = "sos",  -- 0x14ED SOS / Waterstained SOS
	[5358]  = "sos",  -- 0x14EE SOS
	[2463]  = "mib",  -- 0x099F Message in a Bottle
}

THN.RUNEBOOK_TYPES = {
	[8901]  = "runebook", -- 0x22C5 Runebook
	[3643]  = "runebook", -- Legacy Runebook graphic
	[39958] = "atlas",    -- 0x9C16 Runic Atlas
	[39959] = "atlas",    -- 0x9C17 Runic Atlas (flipped)
}

THN.DIG_TOOL_TYPES = {
	[3897] = true, -- 0x0F39 Shovel
	[3718] = true, -- 0x0E86 Pickaxe
	[3717] = true, -- 0x0E85 Pickaxe
}

THN.FACET_DEFS = {
	[0] = { id = 0, code = "Fel",    short = "Fel",    jp = "フェルッカ", color = { r = 255, g = 115, b = 115 } },
	[1] = { id = 1, code = "Tram",   short = "Tram",   jp = "トランメル", color = { r = 110, g = 205, b = 255 } },
	[2] = { id = 2, code = "Ilsh",   short = "Ilsh",   jp = "イルシェナ", color = { r = 135, g = 235, b = 155 } },
	[3] = { id = 3, code = "Malas",  short = "Malas",  jp = "マラス",     color = { r = 205, g = 155, b = 255 } },
	[4] = { id = 4, code = "Tokuno", short = "徳之島", jp = "徳之諸島",   color = { r = 255, g = 215, b = 110 } },
	[5] = { id = 5, code = "TerMur", short = "Ter/Eo", jp = "テルマー",   color = { r = 255, g = 160, b = 95  } },
	[6] = { id = 6, code = "Eodon",  short = "Eodon",  jp = "イオドーン", color = { r = 105, g = 235, b = 190 } },
}

THN.FACET_TABS = {
	{ key = "all", label = "全",     x = 8,   w = 70 },
	{ key = "0",   label = "Fel",    x = 82,  w = 70 },
	{ key = "1",   label = "Tram",   x = 156, w = 78 },
	{ key = "2",   label = "Ilsh",   x = 238, w = 74 },
	{ key = "3",   label = "Malas",  x = 316, w = 80 },
	{ key = "4",   label = "徳之島", x = 400, w = 84 },
	{ key = "5",   label = "Ter/Eo", x = 488, w = 84 },
}

THN.DEVICE_GROUPS = {
	{ key = "moongate",    label = "ムーンゲート",   short = "MG" },
	{ key = "crystal",     label = "クリスタル転送", short = "転送台" },
	{ key = "shrine",      label = "徳の神殿",       short = "神殿" },
	{ key = "mint",        label = "街ミント転送",   short = "Mint" },
	{ key = "dungeon_pad", label = "ダンジョン転送", short = "DG転送" },
	{ key = "umbra_inn",   label = "アンブラ宿屋",   short = "宿屋" },
	{ key = "moonglow",    label = "ムーン石柱",     short = "石柱" },
	{ key = "eodon",       label = "イオドーン門",   short = "Eodon" },
	{ key = "jawbone",     label = "スネーク顎骨",   short = "顎骨" },
}

----------------------------------------------------------------
-- 2. Complete 9-Device Teleport Database
----------------------------------------------------------------
THN.TeleportDB = {
	-- 1. Public Moongates
	{ group = "moongate", facet = 0, x = 4467, y = 1283, name = "MG:ムーングロウ(Fel)" },
	{ group = "moongate", facet = 0, x = 1336, y = 1997, name = "MG:ブリテイン(Fel)" },
	{ group = "moongate", facet = 0, x = 1499, y = 3771, name = "MG:ジェローム(Fel)" },
	{ group = "moongate", facet = 0, x = 771,  y = 752,  name = "MG:ユー(Fel)" },
	{ group = "moongate", facet = 0, x = 2701, y = 692,  name = "MG:ミノック(Fel)" },
	{ group = "moongate", facet = 0, x = 1828, y = 2948, name = "MG:トリンシック(Fel)" },
	{ group = "moongate", facet = 0, x = 643,  y = 2067, name = "MG:スカラブレイ(Fel)" },
	{ group = "moongate", facet = 0, x = 3563, y = 2139, name = "MG:マジンシア(Fel)" },
	{ group = "moongate", facet = 0, x = 2711, y = 2234, name = "MG:バッカニアーズ(Fel)" },

	{ group = "moongate", facet = 1, x = 4467, y = 1283, name = "MG:ムーングロウ(Tram)" },
	{ group = "moongate", facet = 1, x = 1336, y = 1997, name = "MG:ブリテイン(Tram)" },
	{ group = "moongate", facet = 1, x = 1499, y = 3771, name = "MG:ジェローム(Tram)" },
	{ group = "moongate", facet = 1, x = 771,  y = 752,  name = "MG:ユー(Tram)" },
	{ group = "moongate", facet = 1, x = 2701, y = 692,  name = "MG:ミノック(Tram)" },
	{ group = "moongate", facet = 1, x = 1828, y = 2948, name = "MG:トリンシック(Tram)" },
	{ group = "moongate", facet = 1, x = 643,  y = 2067, name = "MG:スカラブレイ(Tram)" },
	{ group = "moongate", facet = 1, x = 3563, y = 2139, name = "MG:マジンシア(Tram)" },
	{ group = "moongate", facet = 1, x = 3450, y = 2677, name = "MG:ニューヘイブン(Tram)" },
	{ group = "moongate", facet = 1, x = 2711, y = 2234, name = "MG:バッカニアーズ(Tram)" },

	{ group = "moongate", facet = 2, x = 1215, y = 467,  name = "MG:慈悲(Ilsh)" },
	{ group = "moongate", facet = 2, x = 722,  y = 1366, name = "MG:誠実(Ilsh)" },
	{ group = "moongate", facet = 2, x = 744,  y = 724,  name = "MG:名誉(Ilsh)" },
	{ group = "moongate", facet = 2, x = 287,  y = 1016, name = "MG:謙虚(Ilsh)" },
	{ group = "moongate", facet = 2, x = 987,  y = 1011, name = "MG:正義(Ilsh)" },
	{ group = "moongate", facet = 2, x = 1174, y = 1286, name = "MG:献身(Ilsh)" },
	{ group = "moongate", facet = 2, x = 1532, y = 1340, name = "MG:霊性(Ilsh)" },
	{ group = "moongate", facet = 2, x = 528,  y = 216,  name = "MG:武勇(Ilsh)" },
	{ group = "moongate", facet = 2, x = 1721, y = 218,  name = "MG:カオス(Ilsh)" },

	{ group = "moongate", facet = 3, x = 1015, y = 527,  name = "MG:ルナ(Malas)" },
	{ group = "moongate", facet = 3, x = 1997, y = 1386, name = "MG:アンブラ(Malas)" },

	{ group = "moongate", facet = 4, x = 1169, y = 998,  name = "MG:イサム島(徳之島)" },
	{ group = "moongate", facet = 4, x = 802,  y = 1204, name = "MG:マコト島(徳之島)" },
	{ group = "moongate", facet = 4, x = 270,  y = 628,  name = "MG:ホマレ島(徳之島)" },

	{ group = "moongate", facet = 5, x = 850,  y = 3526, name = "MG:ロイヤルシティ(Ter)" },
	{ group = "moongate", facet = 5, x = 926,  y = 3989, name = "MG:ホーリーシティ(Ter)" },

	-- 2 & 4. Crystal Portal — City Banks / Mints (speech command)
	{ group = "mint", facet = 1, x = 1434, y = 1699, name = "転送:ブリテイン銀行(Tram)", speech = "britain mint" },
	{ group = "mint", facet = 1, x = 4471, y = 1177, name = "転送:ムーングロウ銀行(Tram)", speech = "moonglow mint" },
	{ group = "mint", facet = 1, x = 2502, y = 552,  name = "転送:ミノック銀行(Tram)", speech = "minoc mint" },
	{ group = "mint", facet = 1, x = 2899, y = 676,  name = "転送:べスパー銀行(Tram)", speech = "vesper mint" },
	{ group = "mint", facet = 1, x = 1823, y = 2821, name = "転送:トリンシック銀行(Tram)", speech = "trinsic mint" },
	{ group = "mint", facet = 1, x = 595,  y = 2152, name = "転送:スカラブレイ銀行(Tram)", speech = "skara mint" },
	{ group = "mint", facet = 1, x = 652,  y = 820,  name = "転送:ユー銀行(Tram)", speech = "yew mint" },
	{ group = "mint", facet = 1, x = 1417, y = 3821, name = "転送:ジェローム銀行(Tram)", speech = "jhelom mint" },
	{ group = "mint", facet = 1, x = 3770, y = 1308, name = "転送:ニュジェルム銀行(Tram)", speech = "nujelm mint" },
	{ group = "mint", facet = 1, x = 3500, y = 2571, name = "転送:ヘイブン銀行(Tram)", speech = "haven mint" },
	{ group = "mint", facet = 1, x = 2724, y = 2192, name = "転送:バッカニアーズ銀行(Tram)", speech = "bucs mint" },
	{ group = "mint", facet = 1, x = 3728, y = 2164, name = "転送:マジンシア銀行(Tram)", speech = "magincia mint" },
	{ group = "mint", facet = 1, x = 5272, y = 3995, name = "転送:デルシア銀行(Tram)", speech = "delucia mint" },
	{ group = "mint", facet = 1, x = 5675, y = 3143, name = "転送:パプア銀行(Tram)", speech = "papua mint" },
	{ group = "mint", facet = 3, x = 989,  y = 520,  name = "転送:ルナ銀行(Malas)", speech = "luna mint" },
	{ group = "mint", facet = 3, x = 2047, y = 1343, name = "転送:アンブラ銀行(Malas)", speech = "umbra mint" },
	{ group = "mint", facet = 4, x = 736,  y = 1255, name = "転送:ゼント銀行(徳之島)", speech = "zento mint" },
	{ group = "mint", facet = 5, x = 851,  y = 3440, name = "転送:ロイヤル銀行(Ter)", speech = "royal mint" },

	{ group = "crystal", facet = 0, x = 1434, y = 1699, name = "転送:ブリテイン銀行(Fel)", speech = "britain mint" },
	{ group = "crystal", facet = 0, x = 2899, y = 676,  name = "転送:べスパー銀行(Fel)", speech = "vesper mint" },
	{ group = "crystal", facet = 0, x = 2502, y = 552,  name = "転送:ミノック銀行(Fel)", speech = "minoc mint" },
	{ group = "crystal", facet = 0, x = 1823, y = 2821, name = "転送:トリンシック銀行(Fel)", speech = "trinsic mint" },
	{ group = "crystal", facet = 0, x = 595,  y = 2152, name = "転送:スカラブレイ銀行(Fel)", speech = "skara mint" },
	{ group = "crystal", facet = 0, x = 652,  y = 820,  name = "転送:ユー銀行(Fel)", speech = "yew mint" },
	{ group = "crystal", facet = 0, x = 1417, y = 3821, name = "転送:ジェローム銀行(Fel)", speech = "jhelom mint" },
	{ group = "crystal", facet = 0, x = 3770, y = 1308, name = "転送:ニュジェルム銀行(Fel)", speech = "nujelm mint" },
	{ group = "crystal", facet = 0, x = 3680, y = 2518, name = "転送:オクロ銀行(Fel)", speech = "ocllo mint" },
	{ group = "crystal", facet = 0, x = 5272, y = 3995, name = "転送:デルシア銀行(Fel)", speech = "delucia mint" },
	{ group = "crystal", facet = 0, x = 5675, y = 3143, name = "転送:パプア銀行(Fel)", speech = "papua mint" },

	-- 5. Crystal Portal — Dungeon Entrances
	{ group = "dungeon_pad", facet = 1, x = 2498, y = 921,  name = "DG転送:コブトス(Tram)", speech = "dungeon covetous" },
	{ group = "dungeon_pad", facet = 1, x = 4111, y = 434,  name = "DG転送:デシート(Tram)", speech = "dungeon deceit" },
	{ group = "dungeon_pad", facet = 1, x = 1301, y = 1080, name = "DG転送:デスパイス(Tram)", speech = "dungeon despise" },
	{ group = "dungeon_pad", facet = 1, x = 1176, y = 2637, name = "DG転送:デスタード(Tram)", speech = "dungeon destard" },
	{ group = "dungeon_pad", facet = 1, x = 4721, y = 3824, name = "DG転送:ヒスロス(Tram)", speech = "dungeon hythloth" },
	{ group = "dungeon_pad", facet = 1, x = 511,  y = 1565, name = "DG転送:シェイム(Tram)", speech = "dungeon shame" },
	{ group = "dungeon_pad", facet = 1, x = 2043, y = 238,  name = "DG転送:ロング(Tram)", speech = "dungeon wrong" },
	{ group = "dungeon_pad", facet = 1, x = 2923, y = 3409, name = "DG転送:ファイア(Tram)", speech = "dungeon fire" },
	{ group = "dungeon_pad", facet = 1, x = 1999, y = 81,   name = "DG転送:アイス(Tram)", speech = "dungeon ice" },
	{ group = "dungeon_pad", facet = 1, x = 5451, y = 3143, name = "DG転送:テラサン(Tram)", speech = "dungeon terathan" },
	{ group = "dungeon_pad", facet = 3, x = 2368, y = 1267, name = "DG転送:ドゥーム(Malas)", speech = "dungeon doom" },
	{ group = "dungeon_pad", facet = 4, x = 172,  y = 200,  name = "DG転送:ヨモツ坑道(徳之島)", speech = "dungeon yomotsu" },
	{ group = "dungeon_pad", facet = 4, x = 973,  y = 442,  name = "DG転送:ファンダンサー(徳之島)", speech = "dungeon fandancer" },

	{ group = "dungeon_pad", facet = 0, x = 2498, y = 921,  name = "DG転送:コブトス(Fel)", speech = "dungeon covetous" },
	{ group = "dungeon_pad", facet = 0, x = 4111, y = 434,  name = "DG転送:デシート(Fel)", speech = "dungeon deceit" },
	{ group = "dungeon_pad", facet = 0, x = 1301, y = 1080, name = "DG転送:デスパイス(Fel)", speech = "dungeon despise" },
	{ group = "dungeon_pad", facet = 0, x = 1176, y = 2637, name = "DG転送:デスタード(Fel)", speech = "dungeon destard" },
	{ group = "dungeon_pad", facet = 0, x = 4721, y = 3824, name = "DG転送:ヒスロス(Fel)", speech = "dungeon hythloth" },
	{ group = "dungeon_pad", facet = 0, x = 511,  y = 1565, name = "DG転送:シェイム(Fel)", speech = "dungeon shame" },
	{ group = "dungeon_pad", facet = 0, x = 2043, y = 238,  name = "DG転送:ロング(Fel)", speech = "dungeon wrong" },
	{ group = "dungeon_pad", facet = 0, x = 2923, y = 3409, name = "DG転送:ファイア(Fel)", speech = "dungeon fire" },
	{ group = "dungeon_pad", facet = 0, x = 1999, y = 81,   name = "DG転送:アイス(Fel)", speech = "dungeon ice" },

	-- 3. Virtue Shrines
	{ group = "shrine", facet = 1, x = 1858, y = 875,  name = "神殿:慈悲(Tram)" },
	{ group = "shrine", facet = 1, x = 4209, y = 564,  name = "神殿:誠実(Tram)" },
	{ group = "shrine", facet = 1, x = 1727, y = 3528, name = "神殿:名誉(Tram)" },
	{ group = "shrine", facet = 1, x = 4274, y = 3697, name = "神殿:謙虚(Tram)" },
	{ group = "shrine", facet = 1, x = 1301, y = 634,  name = "神殿:正義(Tram)" },
	{ group = "shrine", facet = 1, x = 3355, y = 290,  name = "神殿:献身(Tram)" },
	{ group = "shrine", facet = 1, x = 1600, y = 2490, name = "神殿:霊性(Tram)" },
	{ group = "shrine", facet = 1, x = 2492, y = 3931, name = "神殿:武勇(Tram)" },
	{ group = "shrine", facet = 0, x = 1858, y = 875,  name = "神殿:慈悲(Fel)" },
	{ group = "shrine", facet = 0, x = 4209, y = 564,  name = "神殿:誠実(Fel)" },
	{ group = "shrine", facet = 0, x = 1727, y = 3528, name = "神殿:名誉(Fel)" },
	{ group = "shrine", facet = 0, x = 4274, y = 3697, name = "神殿:謙虚(Fel)" },
	{ group = "shrine", facet = 0, x = 1301, y = 634,  name = "神殿:正義(Fel)" },
	{ group = "shrine", facet = 0, x = 3355, y = 290,  name = "神殿:献身(Fel)" },
	{ group = "shrine", facet = 0, x = 1600, y = 2490, name = "神殿:霊性(Fel)" },
	{ group = "shrine", facet = 0, x = 2492, y = 3931, name = "神殿:武勇(Fel)" },

	-- 6. Umbra Inn Teleporter
	{ group = "umbra_inn", facet = 3, x = 1988, y = 1324, name = "宿屋転送:アンブラ(Malas)" },

	-- 7. Moonglow Island Teleporters
	{ group = "moonglow", facet = 1, x = 4407, y = 1045, name = "石柱:ムーングロウ北(Tram)" },
	{ group = "moonglow", facet = 1, x = 4551, y = 1480, name = "石柱:ムーングロウ南(Tram)" },
	{ group = "moonglow", facet = 0, x = 4407, y = 1045, name = "石柱:ムーングロウ北(Fel)" },
	{ group = "moonglow", facet = 0, x = 4551, y = 1480, name = "石柱:ムーングロウ南(Fel)" },

	-- 8. Valley of Eodon Moongate & Sundial / Tribes
	{ group = "eodon", facet = 5, x = 719,  y = 1863, name = "MG:イオドーン中央ゲート" },
	{ group = "eodon", facet = 5, x = 515,  y = 2138, name = "転送:ジェフリー野営地(Eodon)" },
	{ group = "eodon", facet = 5, x = 342,  y = 1831, name = "部族:クラック族(Eodon)" },
	{ group = "eodon", facet = 5, x = 204,  y = 1480, name = "部族:バラブ族(Eodon)" },
	{ group = "eodon", facet = 5, x = 682,  y = 2095, name = "部族:ジュカリ族(Eodon)" },
	{ group = "eodon", facet = 5, x = 688,  y = 1718, name = "部族:バラコ族(Eodon)" },
	{ group = "eodon", facet = 5, x = 408,  y = 1612, name = "部族:ウラリ族(Eodon)" },
	{ group = "eodon", facet = 5, x = 182,  y = 1791, name = "部族:サkhra族(Eodon)" },

	-- 9. Serpent's Jawbone (Lost Lands / T2A)
	{ group = "jawbone", facet = 1, x = 5730, y = 3206, name = "顎骨:パプア(Tram)" },
	{ group = "jawbone", facet = 1, x = 5228, y = 3978, name = "顎骨:デルシア(Tram)" },
	{ group = "jawbone", facet = 1, x = 5422, y = 2667, name = "顎骨:砂漠オアシス(Tram)" },
	{ group = "jawbone", facet = 1, x = 5955, y = 1420, name = "顎骨:ロストランド北(Tram)" },
	{ group = "jawbone", facet = 0, x = 5730, y = 3206, name = "顎骨:パプア(Fel)" },
	{ group = "jawbone", facet = 0, x = 5228, y = 3978, name = "顎骨:デルシア(Fel)" },
}

----------------------------------------------------------------
-- 3. Runtime State & Settings
----------------------------------------------------------------
THN.Settings = {
	Enabled          = true,
	WindowOpen       = false,
	Expanded         = false,
	Locked           = false,
	Scale            = 1.00,
	FacetFilter      = "all",
	AutoParchment    = true,
	ShowGroundMarker = true,
	CatThunt         = true,
	CatNest          = true,
	CatFish          = true,
	SlotHighlight    = true,
	PreferCharge     = true,
	WorldRoutePins   = true,
	Devices = {
		moongate    = true,
		crystal     = true,
		shrine      = true,
		mint        = true,
		dungeon_pad = true,
		umbra_inn   = true,
		moonglow    = true,
		eodon       = true,
		jawbone     = true,
	},
	HomeRune = nil, -- { bookId, bookType, slot, spread, facet, x, y, name }
}

THN.MapEntries        = {} -- Array of { uid, itemId, parentId, kind, level, facet, isEodon, x, y, completed, label, source }
THN.MapByItemId       = {} -- [itemId] = entry
THN.KnownMapDB        = {} -- [key] = { facet, x, y, level, ts } / array
THN.ScannedRunes      = {} -- Array of { bookId, bookType, bookName, slot, spread, facet, x, y, name, charges }
THN.GroundMarkers     = {} -- Array of { cat, facet, x, y, label, color, ts }

THN.SelectedUid       = nil
THN.CurrentPage       = 1
THN.FilteredCache     = {}
THN.RouteCandidates   = {} -- Top 3 route candidates for selected entry
THN.SelectedRouteIdx  = 1
THN.StatusText        = "待機中"

-- Async Book Scan & Travel Queue
THN.BookScanQueue     = {}
THN.ActiveAtlasScan   = nil -- { bookId, spread, slotIdx, waitTimer }
THN.ScanTimer         = 0
THN.PendingTravel     = nil -- { bookId, bookType, slot, spread, actionKey, expireAt }
THN.PendingDigChecks  = {}  -- Array of { itemId, triggerAt }
THN.PendingDigMapId   = nil
THN.PendingDigExpire  = 0

-- Camera Zoom Probe & Overlay Pool
THN.ProbeAttachedId   = nil
THN.PixelsPerTileHalf = 22.0 -- Standard 1.0x UO isometric half-tile width (44x22 diamond)
THN.OverlayCreatedCnt = 0
THN.WorldPinCreated   = 0
THN.FastAccum         = 0
THN.PulsePhase        = 0

-- UI Control References
THN.ControlsBuilt     = false
THN.SetControlsBuilt  = false
THN.RowPool           = {}

----------------------------------------------------------------
-- 4. Coordinate, Landmass & Direction Engine
----------------------------------------------------------------
function THN.IsEodonCoords(facet, x, y)
	facet = tonumber(facet) or 0
	x     = tonumber(x) or 0
	y     = tonumber(y) or 0
	if facet == 6 then return true end
	return (facet == 5 and x >= 20 and x <= 1120 and y >= 1320 and y <= 2480)
end

function THN.NormalizeServerFacet(facet)
	facet = tonumber(facet) or 0
	if facet == 6 then return 5 end
	return facet
end

function THN.GetFacetShort(facet, x, y)
	if THN.IsEodonCoords(facet, x, y) then
		return "Eodon", THN.FACET_DEFS[6].color
	end
	local def = THN.FACET_DEFS[tonumber(facet) or 0] or THN.FACET_DEFS[1]
	return def.short, def.color
end

-- Walkable Landmass Classification to Prevent Cross-Ocean False Nearest Matches
function THN.GetLandZone(facet, x, y)
	local sf = THN.NormalizeServerFacet(facet)
	x = tonumber(x) or 0
	y = tonumber(y) or 0

	if sf == 0 or sf == 1 then
		if x >= 5120 then
			if y >= 2304 then
				return "lostlands"
			end
			return "dungeon_region"
		end
		if x >= 4230 and x <= 4780 and y >= 760 and y <= 1535 then
			return "moonglow_isle"
		end
		if x >= 3350 and x <= 3850 and y >= 2360 and y <= 2960 then
			return "haven_ocllo_isle"
		end
		if x >= 3630 and x <= 3845 and y >= 2015 and y <= 2315 then
			return "magincia_isle"
		end
		if x >= 2550 and x <= 2920 and y >= 2050 and y <= 2360 then
			return "bucs_den_isle"
		end
		if x >= 1050 and x <= 1540 and y >= 3550 and y <= 4080 then
			return "jhelom_isle"
		end
		if x >= 3450 and x <= 3835 and y >= 1000 and y <= 1435 then
			return "nujelm_isle"
		end
		if x >= 520 and x <= 735 and y >= 2090 and y <= 2315 then
			return "skara_isle"
		end
		if x >= 4480 and x <= 4840 and y >= 3520 and y <= 4040 then
			return "avatar_fire_isle"
		end
		if x >= 3880 and x <= 4430 and y >= 220 and y <= 760 then
			return "dagger_ice_isle"
		end
		return "britannia_main"
	elseif sf == 2 then
		return "ilshenar_main"
	elseif sf == 3 then
		return "malas_main"
	elseif sf == 4 then
		if x >= 830 and y <= 1120 then
			return "tokuno_isamu"
		elseif x >= 590 and y > 1120 then
			return "tokuno_makoto"
		elseif x < 620 and y <= 980 then
			return "tokuno_homare"
		end
		return "tokuno_other"
	elseif sf == 5 then
		if THN.IsEodonCoords(5, x, y) then
			return "eodon_valley"
		end
		if x >= 200 and x <= 1280 and y >= 2750 and y <= 4095 then
			return "termur_main"
		end
		return "termur_abyss"
	end
	return "unknown"
end

function THN.ComputeDirection(x1, y1, x2, y2)
	local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
	local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
	local dist = math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
	if dist <= 1 then
		return "到着", 0
	end
	local deg = math.deg(math.atan2(dy, dx))
	if deg < 0 then deg = deg + 360 end
	local dirs = { "東", "南東", "南", "南西", "西", "北西", "北", "北東" }
	local idx = (math.floor((deg + 22.5) / 45) % 8) + 1
	return dirs[idx] or "北", dist
end

function THN.ParseSextantString(str, facet)
	if type(str) ~= "string" or str == "" then return nil, nil end
	local clean = str
	-- First check direct (X, Y) coordinate pattern e.g. (1423, 1688) or Location: (1423, 1688)
	local dx, dy = string.match(clean, "%((%d+)%s*,%s*(%d+)%)")
	if dx and dy then
		local nx, ny = tonumber(dx), tonumber(dy)
		if nx and ny and nx > 0 and ny > 0 and nx < 7168 and ny < 4096 then
			return nx, ny
		end
	end

	-- Parse Sextant: "12o 34'N, 56o 78'E" or "12° 34'S 56° 78'W" or "12.34 N 56.78 E"
	local d1, m1, ns, d2, m2, ew = string.match(clean, "(%d+)[^%d]+(%d+)[^%a]*([NSns])[^%d]+(%d+)[^%d]+(%d+)[^%a]*([EWew])")
	if d1 and m1 and ns and d2 and m2 and ew then
		local latDeg  = tonumber(d1) or 0
		local latMin  = tonumber(m1) or 0
		local longDeg = tonumber(d2) or 0
		local longMin = tonumber(m2) or 0
		local latDir  = string.upper(ns)
		local longDir = string.upper(ew)
		local sf = THN.NormalizeServerFacet(facet or 1)

		local cx, cy = 1323, 1624
		local maxX, maxY = 5120, 4096
		local absLat  = latDeg + (latMin / 60.0)
		local absLong = longDeg + (longMin / 60.0)
		if latDir == "N" then absLat = 360.0 - absLat end
		if longDir == "W" then absLong = 360.0 - absLong end

		local rx = cx + ((absLong * maxX) / 360.0)
		local ry = cy + ((absLat * maxY) / 360.0)
		if rx < 0 then rx = rx + maxX end
		if rx >= maxX then rx = rx - maxX end
		if ry < 0 then ry = ry + maxY end
		if ry >= maxY then ry = ry - maxY end
		return math.floor(rx + 0.5), math.floor(ry + 0.5)
	end
	return nil, nil
end

----------------------------------------------------------------
-- 5. Safe Chunked Persistence (<= 110 ASCII chars per key!)
----------------------------------------------------------------
local function SaveNum(k, v)
	if Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber(k, tonumber(v) or 0)
	end
end
local function LoadNum(k, def)
	if Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local v = Artemis.DataStore.LoadNumber(k, def)
		if v ~= nil then return v end
	end
	return def
end
local function SaveBool(k, v)
	if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean(k, v == true)
	end
end
local function LoadBool(k, def)
	if Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		local v = Artemis.DataStore.LoadBoolean(k, def)
		if v ~= nil then return v end
	end
	return def
end
local function SaveStr(k, v)
	if Artemis.DataStore and Artemis.DataStore.SaveString then
		local s = tostring(v or "")
		if #s > 110 then s = string.sub(s, 1, 110) end
		Artemis.DataStore.SaveString(k, s)
	end
end
local function LoadStr(k, def)
	if Artemis.DataStore and Artemis.DataStore.LoadString then
		local v = Artemis.DataStore.LoadString(k, def)
		if v ~= nil then return v end
	end
	return def
end
local function SaveWStr(k, wv)
	if Artemis.DataStore and Artemis.DataStore.SaveWString then
		local ws = (type(wv) == "wstring") and wv or W(tostring(wv or ""))
		if wstring and wstring.len and wstring.sub and wstring.len(ws) > 28 then
			ws = wstring.sub(ws, 1, 28)
		end
		Artemis.DataStore.SaveWString(k, ws)
	end
end
local function LoadWStr(k, defW)
	if Artemis.DataStore and Artemis.DataStore.LoadWString then
		local v = Artemis.DataStore.LoadWString(k, defW or L"")
		if v ~= nil then return v end
	end
	return defW or L""
end

function THN.SaveAllSettings()
	local st = THN.Settings
	SaveBool("Artemis_THN_Enabled",          st.Enabled)
	SaveBool("Artemis_THN_WinOpen",          st.WindowOpen)
	SaveBool("Artemis_THN_Expanded",         st.Expanded)
	SaveBool("Artemis_THN_Locked",           st.Locked)
	SaveNum("Artemis_THN_ScalePct",          math.floor((st.Scale or 1.0) * 100 + 0.5))
	SaveStr("Artemis_THN_FacetFilter",       st.FacetFilter or "all")
	SaveBool("Artemis_THN_AutoParchment",    st.AutoParchment)
	SaveBool("Artemis_THN_ShowGroundMarker", st.ShowGroundMarker)
	SaveBool("Artemis_THN_CatThunt",         st.CatThunt)
	SaveBool("Artemis_THN_CatNest",          st.CatNest)
	SaveBool("Artemis_THN_CatFish",          st.CatFish)
	SaveBool("Artemis_THN_SlotHighlight",    st.SlotHighlight)
	SaveBool("Artemis_THN_PreferCharge",     st.PreferCharge)
	SaveBool("Artemis_THN_WorldRoutePins",   st.WorldRoutePins)

	for _, dg in ipairs(THN.DEVICE_GROUPS) do
		SaveBool("Artemis_THN_Dev_" .. dg.key, st.Devices[dg.key] ~= false)
	end

	if st.HomeRune and st.HomeRune.bookId then
		local hr = st.HomeRune
		SaveStr("Artemis_THN_Home", string.format("%d|%s|%d|%d|%d|%d|%d",
			tonumber(hr.bookId) or 0,
			tostring(hr.bookType or "runebook"),
			tonumber(hr.slot) or 1,
			tonumber(hr.spread) or 1,
			tonumber(hr.facet) or 1,
			tonumber(hr.x) or 0,
			tonumber(hr.y) or 0))
		SaveWStr("Artemis_THN_HomeName", W(hr.name or "帰還ルーン"))
	else
		SaveStr("Artemis_THN_Home", "")
	end
end

function THN.SavePersistentData()
	-- 1. Save MapEntries (up to MAX_SAVED_MAPS, ASCII <= 90 chars per row)
	local mCnt = math.min(#THN.MapEntries, THN.MAX_SAVED_MAPS)
	SaveNum("Artemis_THN_MCnt", mCnt)
	for i = 1, mCnt do
		local e = THN.MapEntries[i]
		SaveStr("Artemis_THN_M_" .. i, string.format("%d|%d|%s|%d|%d|%d|%d|%d|%d",
			tonumber(e.itemId) or 0,
			tonumber(e.parentId) or 0,
			tostring(e.kind or "tmap"),
			tonumber(e.level) or 0,
			tonumber(e.facet) or 1,
			e.isEodon and 1 or 0,
			tonumber(e.x) or -1,
			tonumber(e.y) or -1,
			e.completed and 1 or 0))
		SaveWStr("Artemis_THN_ML_" .. i, W(e.label or ""))
	end

	-- 2. Save ScannedRunes (up to MAX_SAVED_RUNES)
	local rCnt = math.min(#THN.ScannedRunes, THN.MAX_SAVED_RUNES)
	SaveNum("Artemis_THN_RCnt", rCnt)
	for i = 1, rCnt do
		local r = THN.ScannedRunes[i]
		SaveStr("Artemis_THN_R_" .. i, string.format("%d|%s|%d|%d|%d|%d|%d|%d",
			tonumber(r.bookId) or 0,
			(r.bookType == "atlas") and "a" or "r",
			tonumber(r.slot) or 1,
			tonumber(r.spread) or 1,
			tonumber(r.facet) or 1,
			tonumber(r.x) or 0,
			tonumber(r.y) or 0,
			tonumber(r.charges) or 0))
		SaveWStr("Artemis_THN_RN_" .. i, W(r.name or ""))
		SaveWStr("Artemis_THN_RB_" .. i, W(r.bookName or ""))
	end

	-- 3. Save GroundMarkers (up to MAX_SAVED_MARKERS)
	local gCnt = math.min(#THN.GroundMarkers, THN.MAX_OVERLAY_POOL)
	SaveNum("Artemis_THN_GCnt", gCnt)
	for i = 1, gCnt do
		local g = THN.GroundMarkers[i]
		SaveStr("Artemis_THN_G_" .. i, string.format("%s|%d|%d|%d",
			tostring(g.cat or "thunt"),
			tonumber(g.facet) or 1,
			tonumber(g.x) or 0,
			tonumber(g.y) or 0))
		SaveWStr("Artemis_THN_GL_" .. i, W(g.label or ""))
	end
end

function THN.LoadAllSettingsAndData()
	local st = THN.Settings
	st.Enabled          = LoadBool("Artemis_THN_Enabled", true)
	st.WindowOpen       = LoadBool("Artemis_THN_WinOpen", false)
	st.Expanded         = LoadBool("Artemis_THN_Expanded", false)
	st.Locked           = LoadBool("Artemis_THN_Locked", false)
	local pct           = LoadNum("Artemis_THN_ScalePct", 100)
	st.Scale            = math.max(0.70, math.min(1.40, (tonumber(pct) or 100) / 100.0))
	st.FacetFilter      = LoadStr("Artemis_THN_FacetFilter", "all")
	st.AutoParchment    = LoadBool("Artemis_THN_AutoParchment", true)
	st.ShowGroundMarker = LoadBool("Artemis_THN_ShowGroundMarker", true)
	st.CatThunt         = LoadBool("Artemis_THN_CatThunt", true)
	st.CatNest          = LoadBool("Artemis_THN_CatNest", true)
	st.CatFish          = LoadBool("Artemis_THN_CatFish", true)
	st.SlotHighlight    = LoadBool("Artemis_THN_SlotHighlight", true)
	st.PreferCharge     = LoadBool("Artemis_THN_PreferCharge", true)
	st.WorldRoutePins   = LoadBool("Artemis_THN_WorldRoutePins", true)

	for _, dg in ipairs(THN.DEVICE_GROUPS) do
		st.Devices[dg.key] = LoadBool("Artemis_THN_Dev_" .. dg.key, true)
	end

	local homeRaw = LoadStr("Artemis_THN_Home", "")
	if homeRaw and homeRaw ~= "" then
		local bid, btype, sl, sp, fc, hx, hy = string.match(homeRaw, "^(%-?%d+)|([^|]+)|(%d+)|(%d+)|(%d+)|(%d+)|(%d+)$")
		if bid and tonumber(bid) and tonumber(bid) > 0 then
			local hNameW = LoadWStr("Artemis_THN_HomeName", L"")
			st.HomeRune = {
				bookId   = tonumber(bid),
				bookType = btype,
				slot     = tonumber(sl) or 1,
				spread   = tonumber(sp) or 1,
				facet    = tonumber(fc) or 1,
				x        = tonumber(hx) or 0,
				y        = tonumber(hy) or 0,
				name     = (hNameW ~= L"") and S(hNameW) or "帰還ルーン",
			}
		end
	end

	-- Load MapEntries
	THN.MapEntries = {}
	THN.MapByItemId = {}
	local mCnt = math.min(THN.MAX_SAVED_MAPS, math.max(0, tonumber(LoadNum("Artemis_THN_MCnt", 0)) or 0))
	for i = 1, mCnt do
		local raw = LoadStr("Artemis_THN_M_" .. i, "")
		local iid, pid, knd, lvl, fc, eod, mx, my, cmp = string.match(raw, "^(%-?%d+)|(%-?%d+)|([^|]+)|(%d+)|(%d+)|(%d+)|(%-?%d+)|(%-?%d+)|(%d+)$")
		if iid then
			local numId = tonumber(iid) or 0
			local nx, ny = tonumber(mx), tonumber(my)
			local lblW = LoadWStr("Artemis_THN_ML_" .. i, L"")
			local uid = (numId > 0) and ("item_" .. numId) or ("locker_" .. i .. "_" .. (nx or 0) .. "_" .. (ny or 0))
			local entry = {
				uid       = uid,
				itemId    = numId,
				parentId  = tonumber(pid) or 0,
				kind      = knd or "tmap",
				level     = tonumber(lvl) or 0,
				facet     = tonumber(fc) or 1,
				isEodon   = (tonumber(eod) == 1),
				x         = (nx and nx >= 0) and nx or nil,
				y         = (ny and ny >= 0) and ny or nil,
				completed = (tonumber(cmp) == 1),
				label     = (lblW ~= L"") and S(lblW) or "",
				source    = (numId > 0) and "bag" or "locker",
			}
			table.insert(THN.MapEntries, entry)
			if numId > 0 then
				THN.MapByItemId[numId] = entry
			end
		end
	end
	if #THN.MapEntries > 0 and not THN.SelectedUid then
		THN.SelectedUid = THN.MapEntries[1].uid
	end

	-- Load ScannedRunes
	THN.ScannedRunes = {}
	local rCnt = math.min(THN.MAX_SAVED_RUNES, math.max(0, tonumber(LoadNum("Artemis_THN_RCnt", 0)) or 0))
	for i = 1, rCnt do
		local raw = LoadStr("Artemis_THN_R_" .. i, "")
		local bid, bt, sl, sp, fc, rx, ry, chg = string.match(raw, "^(%-?%d+)|([ar])|(%d+)|(%d+)|(%d+)|(%d+)|(%d+)|(%d+)$")
		if bid then
			local rnW = LoadWStr("Artemis_THN_RN_" .. i, L"")
			local rbW = LoadWStr("Artemis_THN_RB_" .. i, L"")
			table.insert(THN.ScannedRunes, {
				bookId   = tonumber(bid) or 0,
				bookType = (bt == "a") and "atlas" or "runebook",
				bookName = (rbW ~= L"") and S(rbW) or ((bt == "a") and "アトラス" or "RB"),
				slot     = tonumber(sl) or 1,
				spread   = tonumber(sp) or 1,
				facet    = tonumber(fc) or 1,
				x        = tonumber(rx) or 0,
				y        = tonumber(ry) or 0,
				charges  = tonumber(chg) or 0,
				name     = (rnW ~= L"") and S(rnW) or ("Rune #" .. tostring(sl)),
			})
		end
	end

	-- Load GroundMarkers
	THN.GroundMarkers = {}
	local gCnt = math.min(THN.MAX_OVERLAY_POOL, math.max(0, tonumber(LoadNum("Artemis_THN_GCnt", 0)) or 0))
	for i = 1, gCnt do
		local raw = LoadStr("Artemis_THN_G_" .. i, "")
		local cat, fc, gx, gy = string.match(raw, "^([^|]+)|(%d+)|(%d+)|(%d+)$")
		if cat then
			local glW = LoadWStr("Artemis_THN_GL_" .. i, L"")
			table.insert(THN.GroundMarkers, {
				cat   = cat,
				facet = tonumber(fc) or 1,
				x     = tonumber(gx) or 0,
				y     = tonumber(gy) or 0,
				label = (glW ~= L"") and S(glW) or "",
			})
		end
	end
end

----------------------------------------------------------------
-- 6. Nearest Route Engine (Runes + 9-Device TeleportDB + Landmass)
----------------------------------------------------------------
function THN.GetSelectedEntry()
	if THN.SelectedUid then
		for _, e in ipairs(THN.MapEntries) do
			if e.uid == THN.SelectedUid then
				return e
			end
		end
	end
	if #THN.FilteredCache > 0 then
		THN.SelectedUid = THN.FilteredCache[1].uid
		return THN.FilteredCache[1]
	end
	if #THN.MapEntries > 0 then
		THN.SelectedUid = THN.MapEntries[1].uid
		return THN.MapEntries[1]
	end
	return nil
end

function THN.RecomputeRouteCandidates()
	THN.RouteCandidates = {}
	local entry = THN.GetSelectedEntry()
	if not entry or not entry.x or not entry.y then
		THN.SelectedRouteIdx = 1
		return
	end

	local targetFacet = THN.NormalizeServerFacet(entry.facet or 1)
	local tx, ty = tonumber(entry.x) or 0, tonumber(entry.y) or 0
	local targetZone = THN.GetLandZone(targetFacet, tx, ty)
	local candidates = {}

	-- 1. Evaluate Scanned Runebooks & Runic Atlases
	for _, r in ipairs(THN.ScannedRunes) do
		local rf = THN.NormalizeServerFacet(r.facet or 1)
		if rf == targetFacet and (tonumber(r.x) or 0) > 0 and (tonumber(r.y) or 0) > 0 then
			local rZone = THN.GetLandZone(rf, r.x, r.y)
			local dirStr, dist = THN.ComputeDirection(tx, ty, r.x, r.y)
			-- Reverse: direction FROM rune TO treasure!
			local toDir, toDist = THN.ComputeDirection(r.x, r.y, tx, ty)
			local sameLand = (rZone == targetZone)
			local score = toDist + (sameLand and 0 or 12000)
			local prefix = (r.bookType == "atlas") and "AT" or "RB"
			table.insert(candidates, {
				kind      = "rune",
				score     = score,
				sameLand  = sameLand,
				dist      = toDist,
				dir       = toDir,
				facet     = rf,
				x         = r.x,
				y         = r.y,
				bookId    = r.bookId,
				bookType  = r.bookType,
				bookName  = r.bookName,
				slot      = r.slot,
				spread    = r.spread,
				charges   = r.charges or 0,
				name      = r.name,
				summary   = string.format("[%s] %s #%d (%s)", prefix, tostring(r.bookName or "Book"), tonumber(r.slot) or 1, tostring(r.name or "")),
			})
		end
	end

	-- 2. Evaluate Enabled Public / Speech Teleport Devices
	for _, dev in ipairs(THN.TeleportDB) do
		if THN.Settings.Devices[dev.group] ~= false and dev.facet == targetFacet then
			local dZone = THN.GetLandZone(dev.facet, dev.x, dev.y)
			local toDir, toDist = THN.ComputeDirection(dev.x, dev.y, tx, ty)
			local sameLand = (dZone == targetZone)
			local score = toDist + (sameLand and 12 or 12500) -- Slight preference for direct rune at identical distance
			table.insert(candidates, {
				kind     = "device",
				group    = dev.group,
				score    = score,
				sameLand = sameLand,
				dist     = toDist,
				dir      = toDir,
				facet    = dev.facet,
				x        = dev.x,
				y        = dev.y,
				speech   = dev.speech,
				name     = dev.name,
				summary  = dev.name,
			})
		end
	end

	table.sort(candidates, function(a, b)
		if a.score ~= b.score then
			return a.score < b.score
		end
		return (a.dist or 9999) < (b.dist or 9999)
	end)

	for i = 1, math.min(3, #candidates) do
		THN.RouteCandidates[i] = candidates[i]
	end
	if THN.SelectedRouteIdx > #THN.RouteCandidates then
		THN.SelectedRouteIdx = 1
	end
	if THN.SelectedRouteIdx < 1 then
		THN.SelectedRouteIdx = 1
	end
end

----------------------------------------------------------------
-- 7. Item Properties, Bag Map Scanner & Container Slot Coloring
----------------------------------------------------------------
local function GetItemPropertiesLines(itemId)
	itemId = tonumber(itemId) or 0
	if itemId <= 0 or not WindowData or not WindowData.ItemProperties then
		return nil, nil
	end
	local registered = false
	if not WindowData.ItemProperties[itemId] and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ItemProperties.Type, itemId)
		registered = true
	end
	local prop = WindowData.ItemProperties[itemId]
	local lines = {}
	local tids  = {}
	if prop then
		if prop.PropertiesList then
			for i = 1, #prop.PropertiesList do
				if prop.PropertiesList[i] then
					lines[#lines + 1] = S(prop.PropertiesList[i])
				end
			end
		end
		if prop.PropertiesTids then
			for i = 1, #prop.PropertiesTids do
				tids[tonumber(prop.PropertiesTids[i]) or 0] = true
			end
		end
	end
	if registered and UnregisterWindowData then
		pcall(UnregisterWindowData, WindowData.ItemProperties.Type, itemId)
	end
	return lines, tids
end

local function DetectMapFacetFromText(fullText, tids)
	local low = string.lower(fullText or "")
	if tids then
		if tids[1156262] then return 5, true end -- Eodon
		if tids[1041502] or tids[1012001] then return 0, false end -- Felucca
		if tids[1041503] or tids[1012000] then return 1, false end -- Trammel
		if tids[1060847] or tids[1012002] then return 2, false end -- Ilshenar
		if tids[1060643] or tids[1060642] then return 3, false end -- Malas
		if tids[1063258] then return 4, false end -- Tokuno
		if tids[1112178] or tids[1113347] then return 5, false end -- Ter Mur
	end
	if string.find(low, "eodon") or string.find(fullText, "イオドーン") then
		return 5, true
	elseif string.find(low, "felucca") or string.find(fullText, "フェルッカ") then
		return 0, false
	elseif string.find(low, "trammel") or string.find(fullText, "トランメル") then
		return 1, false
	elseif string.find(low, "ilshenar") or string.find(fullText, "イルシェナ") then
		return 2, false
	elseif string.find(low, "malas") or string.find(fullText, "マラス") then
		return 3, false
	elseif string.find(low, "tokuno") or string.find(fullText, "徳之") then
		return 4, false
	elseif string.find(low, "ter mur") or string.find(low, "termur") or string.find(fullText, "テルマー") then
		return 5, false
	end
	return 1, false
end

local function DetectMapLevelAndKind(objType, fullText, tids)
	local baseKind = THN.MAP_ITEM_TYPES[objType] or "tmap"
	local low = string.lower(fullText or "")
	local completed = false
	if (tids and tids[1041507]) or string.find(low, "completed by") or string.find(fullText, "完了") or string.find(fullText, "発掘済") then
		completed = true
	end

	-- Dragon / Raptor Nest
	if string.find(low, "nest") or string.find(fullText, "竜の巣") or string.find(fullText, "ドラゴンの巣") or string.find(fullText, "ラプターの巣") then
		return "nest", 0, completed
	end
	if baseKind == "sos" or baseKind == "mib" or string.find(low, "sos") or string.find(fullText, "難破船") or string.find(fullText, "ボトル") then
		local ancient = (string.find(low, "ancient") or string.find(fullText, "古代")) and 2 or 1
		return "sos", ancient, completed
	end

	-- Modern UO Treasure Map Tiers (Stash=1, Supply=2, Cache=3, Hoard=4, Trove=5) & Classic Levels 1..7
	local lvl = 0
	local numMatch = string.match(low, "level%s*(%d)") or string.match(fullText, "レベル%s*(%d)")
	if numMatch then
		lvl = tonumber(numMatch) or 0
	elseif string.find(low, "trove") or string.find(fullText, "トローブ") or (tids and (tids[1158978] or tids[1063452])) then
		lvl = 5
	elseif string.find(low, "hoard") or string.find(fullText, "ホード") or (tids and (tids[1158977] or tids[1041515])) then
		lvl = 4
	elseif string.find(low, "cache") or string.find(fullText, "キャッシュ") or (tids and (tids[1158976] or tids[1041514])) then
		lvl = 3
	elseif string.find(low, "supply") or string.find(fullText, "サプライ") or (tids and (tids[1158975] or tids[1041513])) then
		lvl = 2
	elseif string.find(low, "stash") or string.find(fullText, "スタッシュ") or (tids and (tids[1158974] or tids[1041511] or tids[1041512])) then
		lvl = 1
	else
		lvl = 1
	end
	return "tmap", lvl, completed
end

function THN.InspectAndUpsertMapItem(itemId, objType, parentId)
	itemId  = tonumber(itemId) or 0
	objType = tonumber(objType) or 0
	if itemId <= 0 or not THN.MAP_ITEM_TYPES[objType] then
		return nil
	end

	local lines, tids = GetItemPropertiesLines(itemId)
	if not lines or #lines == 0 then
		return THN.MapByItemId[itemId]
	end

	local fullText = table.concat(lines, " / ")
	local kind, level, completed = DetectMapLevelAndKind(objType, fullText, tids)
	local facet, isEodon = DetectMapFacetFromText(fullText, tids)

	local mx, my = nil, nil
	for _, ln in ipairs(lines) do
		local px, py = THN.ParseSextantString(ln, facet)
		if px and py then
			mx, my = px, py
			break
		end
	end
	if mx and my and THN.IsEodonCoords(facet, mx, my) then
		isEodon = true
	end

	local existing = THN.MapByItemId[itemId]
	if existing then
		existing.parentId  = (tonumber(parentId) and tonumber(parentId) > 0) and tonumber(parentId) or existing.parentId
		existing.kind      = kind
		existing.level     = level
		existing.facet     = facet
		existing.isEodon   = isEodon
		existing.completed = completed
		if mx and my then
			existing.x = mx
			existing.y = my
		end
		if lines[1] and lines[1] ~= "" then
			existing.label = lines[1]
		end
		return existing
	else
		local entry = {
			uid       = "item_" .. tostring(itemId),
			itemId    = itemId,
			parentId  = tonumber(parentId) or 0,
			kind      = kind,
			level     = level,
			facet     = facet,
			isEodon   = isEodon,
			x         = mx,
			y         = my,
			completed = completed,
			label     = lines[1] or "宝の地図",
			source    = "bag",
		}
		table.insert(THN.MapEntries, entry)
		THN.MapByItemId[itemId] = entry
		if not THN.SelectedUid then
			THN.SelectedUid = entry.uid
		end
		return entry
	end
end

function THN.ScanContainerRecursive(containerId, visited)
	containerId = tonumber(containerId) or 0
	if containerId <= 0 or visited[containerId] then return 0 end
	visited[containerId] = true

	local found = 0
	local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[containerId]
	if not cData or not cData.ContainedItems then
		return 0
	end
	local numItems = tonumber(cData.numItems) or #cData.ContainedItems
	for i = 1, numItems do
		local item = cData.ContainedItems[i]
		local iid = item and tonumber(item.objectId) or 0
		if iid > 0 then
			local regObj = false
			if WindowData.ObjectInfo and not WindowData.ObjectInfo[iid] and RegisterWindowData then
				pcall(RegisterWindowData, WindowData.ObjectInfo.Type, iid)
				regObj = true
			end
			local oInfo = WindowData.ObjectInfo and WindowData.ObjectInfo[iid]
			local oType = oInfo and tonumber(oInfo.objectType) or 0
			if THN.MAP_ITEM_TYPES[oType] then
				if THN.InspectAndUpsertMapItem(iid, oType, containerId) then
					found = found + 1
				end
			end
			-- Also check if this item is an already-opened sub-container
			if WindowData.ContainerWindow and WindowData.ContainerWindow[iid] then
				found = found + THN.ScanContainerRecursive(iid, visited)
			end
			if regObj and UnregisterWindowData then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, iid)
			end
		end
	end
	return found
end

function THN.ScanBagsForMaps(silent)
	local visited = {}
	local totalFound = 0
	local bpId = 0
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
		local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
		bpId = bpSlot and tonumber(bpSlot.objectId) or 0
	end
	if bpId > 0 then
		totalFound = totalFound + THN.ScanContainerRecursive(bpId, visited)
	end
	if WindowData and WindowData.ContainerWindow then
		for cid, _ in pairs(WindowData.ContainerWindow) do
			if type(cid) == "number" and cid > 0 and not visited[cid] then
				totalFound = totalFound + THN.ScanContainerRecursive(cid, visited)
			end
		end
	end

	THN.RecomputeRouteCandidates()
	THN.SavePersistentData()
	THN.StatusText = string.format("袋スキャン完了: %d枚検出", totalFound)
	THN.RefreshUI()
	THN.RefreshOpenContainers()
end

-- Non-Destructive Slot Visual Evaluation for ContainerManager.lua (Obeys GEMINI.md Rule 5!)
function THN.GetContainerItemStyle(itemId, objectType)
	if not THN.Settings.Enabled or not THN.Settings.SlotHighlight then
		return nil
	end
	itemId     = tonumber(itemId) or 0
	objectType = tonumber(objectType) or 0
	if itemId <= 0 then return nil end

	local entry = THN.MapByItemId[itemId]
	if not entry and objectType > 0 and THN.MAP_ITEM_TYPES[objectType] then
		entry = THN.InspectAndUpsertMapItem(itemId, objectType, 0)
	end
	if not entry then return nil end

	if entry.completed then
		return {
			state       = "completed",
			tint        = { r = 135, g = 135, b = 135 },
			borderColor = { r = 115, g = 120, b = 130 },
			bgColor     = { r = 24,  g = 26,  b = 30, a = 0.40 },
			badge       = "済",
		}
	end

	local pl = WindowData and WindowData.PlayerLocation
	local isNear = false
	if pl and entry.x and entry.y and THN.NormalizeServerFacet(pl.facet) == THN.NormalizeServerFacet(entry.facet) then
		local _, dist = THN.ComputeDirection(pl.x, pl.y, entry.x, entry.y)
		if dist <= THN.ARRIVAL_DIST then
			isNear = true
		end
	end

	local isSelected = (THN.SelectedUid == entry.uid)
	local badgeTxt = ""
	if entry.kind == "nest" then
		badgeTxt = "巣"
	elseif entry.kind == "sos" then
		badgeTxt = "SOS"
	elseif (tonumber(entry.level) or 0) > 0 then
		badgeTxt = "Lv" .. tostring(entry.level)
	end

	if isNear then
		return {
			state       = "near",
			tint        = { r = 255, g = 245, b = 95 },
			borderColor = { r = 90,  g = 250, b = 155 },
			bgColor     = { r = 25,  g = 85,  b = 50, a = 0.45 },
			badge       = badgeTxt,
		}
	elseif isSelected then
		return {
			state       = "selected",
			tint        = { r = 255, g = 225, b = 85 },
			borderColor = { r = 255, g = 215, b = 65 },
			bgColor     = { r = 85,  g = 65,  b = 14, a = 0.42 },
			badge       = badgeTxt,
		}
	else
		return {
			state       = "active",
			tint        = { r = 255, g = 215, b = 0 },
			borderColor = { r = 215, g = 175, b = 55 },
			bgColor     = { r = 65,  g = 50,  b = 12, a = 0.28 },
			badge       = badgeTxt,
		}
	end
end

function THN.RefreshOpenContainers()
	if not ContainerWindow or not WindowData or not WindowData.ContainerWindow then
		return
	end
	for cid, _ in pairs(WindowData.ContainerWindow) do
		if type(cid) == "number" and cid > 0 and DoesWindowNameExist("ContainerWindow_" .. cid) then
			if ContainerWindow.UpdateContents then
				pcall(ContainerWindow.UpdateContents, cid, true)
			end
		end
	end
end

----------------------------------------------------------------
-- 8. RunebookManager Native Integration & Auto-Scan
----------------------------------------------------------------
function THN.UpsertScannedRune(rec)
	if not rec or not rec.bookId or (tonumber(rec.x) or 0) <= 0 then return false end
	for i, existing in ipairs(THN.ScannedRunes) do
		if existing.bookId == rec.bookId and existing.slot == rec.slot and (existing.spread or 1) == (rec.spread or 1) then
			THN.ScannedRunes[i] = rec
			return true
		end
	end
	if #THN.ScannedRunes < THN.MAX_SAVED_RUNES then
		table.insert(THN.ScannedRunes, rec)
		return true
	end
	return false
end

function THN.GetBookDisplayName(bookId, fallback)
	bookId = tonumber(bookId) or 0
	if bookId <= 0 then return fallback or "Book" end
	local lines = GetItemPropertiesLines(bookId)
	if lines and #lines > 0 then
		-- Usually custom book name is on the last or first property line
		for i = #lines, 1, -1 do
			local ln = lines[i]
			if ln and ln ~= "" and not string.find(string.lower(ln), "charges:") and not string.find(ln, "チャージ") and not string.find(string.lower(ln), "weight:") and not string.find(ln, "重量") and not string.find(string.lower(ln), "blessed") and not string.find(ln, "ブレス") then
				return ln
			end
		end
		return lines[1]
	end
	return fallback or ("Book#" .. tostring(bookId % 1000))
end

-- Hook called automatically whenever RunebookManager opens/updates a Runebook
local function ResolveBookSlotFacetId(facetField, fallbackFacet)
	if type(facetField) == "number" then
		return facetField
	elseif type(facetField) == "table" and type(facetField.key) == "string" then
		local k = string.lower(facetField.key)
		if k == "felucca" then return 0
		elseif k == "trammel" then return 1
		elseif k == "ilshenar" then return 2
		elseif k == "malas" then return 3
		elseif k == "tokuno" then return 4
		elseif k == "termur" or k == "eodon" then return 5
		end
	end
	return tonumber(fallbackFacet) or 1
end

function THN.OnRunebookStateUpdated(state)
	if not state or not state.bookObjectId or not state.slots then return end
	local bookId   = tonumber(state.bookObjectId) or 0
	if bookId <= 0 then return end
	local bookName = THN.GetBookDisplayName(bookId, "RB")
	local charges  = tonumber(state.chargesCur) or 0
	local added    = 0

	for idx = 1, 16 do
		local sl = state.slots[idx]
		if sl and not sl.isEmpty then
			local facet = ResolveBookSlotFacetId(sl.facet, 1)
			local coordStr = sl.coordsW and S(sl.coordsW) or ""
			local rx, ry = THN.ParseSextantString(coordStr, facet)
			if rx and ry then
				THN.UpsertScannedRune({
					bookId   = bookId,
					bookType = "runebook",
					bookName = bookName,
					slot     = idx,
					spread   = 1,
					facet    = facet,
					x        = rx,
					y        = ry,
					charges  = charges,
					name     = (sl.nameW and sl.nameW ~= L"") and S(sl.nameW) or ("Rune #" .. idx),
				})
				added = added + 1
			end
		end
	end

	-- Execute queued 1-click travel if waiting for this Runebook!
	if THN.PendingTravel and THN.PendingTravel.bookId == bookId and THN.PendingTravel.bookType == "runebook" then
		local req = THN.PendingTravel
		THN.PendingTravel = nil
		local RB = Artemis.RunebookManager
		if RB and RB.OnActionClicked then
			state.selectedSlot = req.slot
			if state.rawWindowName and LegacyRunebook and LegacyRunebook.selectRuneType then
				LegacyRunebook.selectRuneType[state.rawWindowName] = req.slot
				LegacyRunebook.CurrentSelection = req.slot
			end
			pcall(RB.OnActionClicked, state, req.actionKey)
			THN.StatusText = string.format("移動実行: %s #%d", bookName, req.slot)
		end
	end

	if added > 0 then
		THN.RecomputeRouteCandidates()
		THN.SavePersistentData()
		THN.RefreshUI()
	end
end

-- Hook called automatically whenever RunebookManager updates a Runic Atlas
function THN.OnAtlasStateUpdated(aState)
	if not aState or not aState.bookObjectId or not aState.slots then return end
	local bookId   = tonumber(aState.bookObjectId) or 0
	if bookId <= 0 then return end
	local spread   = tonumber(aState.pageSpread) or 1
	local bookName = THN.GetBookDisplayName(bookId, "アトラス")
	local charges  = tonumber(string.match(tostring(aState.chargesText or ""), "(%d+)")) or 0

	local coordStr = (type(aState.coordsText) == "wstring") and S(aState.coordsText) or tostring(aState.coordsText or "")
	local selIdx = tonumber(aState.serverSelectedSlot) or tonumber(aState.selectedSlot)
	if selIdx and selIdx >= 1 and selIdx <= 16 and coordStr ~= "" then
		local sl = aState.slots[selIdx]
		if sl and not sl.isEmpty then
			local facet = ResolveBookSlotFacetId(sl.facet, 1)
			if aState.facetText and aState.facetText ~= "" then
				local df, _ = DetectMapFacetFromText(tostring(aState.facetText), nil)
				facet = df
			end
			local rx, ry = THN.ParseSextantString(coordStr, facet)
			if rx and ry then
				THN.UpsertScannedRune({
					bookId   = bookId,
					bookType = "atlas",
					bookName = bookName,
					slot     = selIdx,
					spread   = spread,
					facet    = facet,
					x        = rx,
					y        = ry,
					charges  = charges,
					name     = (sl.nameW and sl.nameW ~= L"") and S(sl.nameW) or ("Rune #" .. selIdx),
				})
			end
		end
	end

	-- Execute queued 1-click travel if waiting for this Runic Atlas!
	if THN.PendingTravel and THN.PendingTravel.bookId == bookId and THN.PendingTravel.bookType == "atlas" then
		local req = THN.PendingTravel
		local RB = Artemis.RunebookManager
		if RB then
			if spread ~= req.spread and RB.OnPageButtonClicked then
				local pageKey = (req.spread > spread) and "NEXT_PAGE" or "PREV_PAGE"
				pcall(RB.OnPageButtonClicked, aState, pageKey)
				return
			end
			if aState.serverSelectedSlot ~= req.slot and RB.OnRuneRowClicked then
				pcall(RB.OnRuneRowClicked, aState, req.slot)
				return
			end
			THN.PendingTravel = nil
			if RB.OnActionClicked then
				pcall(RB.OnActionClicked, aState, req.actionKey)
				THN.StatusText = string.format("移動実行: %s P%d#%d", bookName, req.spread, req.slot)
			end
		end
	end

	THN.RecomputeRouteCandidates()
	THN.RefreshUI()
end

function THN.ScanRunesInBackpack()
	THN.BookScanQueue = {}
	THN.ActiveAtlasScan = nil

	local bpId = 0
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
		local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
		bpId = bpSlot and tonumber(bpSlot.objectId) or 0
	end
	local cData = (bpId > 0) and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId]
	if cData and cData.ContainedItems then
		local numItems = tonumber(cData.numItems) or #cData.ContainedItems
		for i = 1, numItems do
			local item = cData.ContainedItems[i]
			local iid = item and tonumber(item.objectId) or 0
			if iid > 0 then
				local regObj = false
				if WindowData.ObjectInfo and not WindowData.ObjectInfo[iid] and RegisterWindowData then
					pcall(RegisterWindowData, WindowData.ObjectInfo.Type, iid)
					regObj = true
				end
				local oInfo = WindowData.ObjectInfo and WindowData.ObjectInfo[iid]
				local oType = oInfo and tonumber(oInfo.objectType) or 0
				local bKind = THN.RUNEBOOK_TYPES[oType]
				if bKind then
					table.insert(THN.BookScanQueue, { bookId = iid, bookType = bKind })
				end
				if regObj and UnregisterWindowData then
					pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, iid)
				end
			end
		end
	end

	if #THN.BookScanQueue == 0 then
		THN.StatusText = "バックパック内にRB/アトラスなし"
		THN.RefreshUI()
		return
	end

	THN.ScanTimer = 0.05
	THN.StatusText = string.format("ルーン読込開始 (%d冊)...", #THN.BookScanQueue)
	THN.RefreshUI()
end

function THN.StepBookScan(dt)
	if #THN.BookScanQueue == 0 and not THN.ActiveAtlasScan then
		return
	end
	THN.ScanTimer = (THN.ScanTimer or 0) - dt
	if THN.ScanTimer > 0 then return end

	local RB = Artemis.RunebookManager
	if THN.ActiveAtlasScan then
		local scan = THN.ActiveAtlasScan
		local aState = RB and RB.AtlasState
		if not aState or aState.bookObjectId ~= scan.bookId then
			THN.ActiveAtlasScan = nil
			THN.ScanTimer = 0.25
			return
		end
		-- Find next non-empty slot on current spread
		while scan.slotIdx <= 16 do
			local sl = aState.slots and aState.slots[scan.slotIdx]
			local targetSlot = scan.slotIdx
			scan.slotIdx = scan.slotIdx + 1
			if sl and not sl.isEmpty then
				if RB.OnRuneRowClicked then
					pcall(RB.OnRuneRowClicked, aState, targetSlot)
				end
				THN.ScanTimer = 0.34
				return
			end
		end
		-- Advance to next spread (1..3)
		if (tonumber(aState.pageSpread) or 1) < 3 and RB.OnPageButtonClicked then
			scan.slotIdx = 1
			pcall(RB.OnPageButtonClicked, aState, "NEXT_PAGE")
			THN.ScanTimer = 0.40
			return
		else
			THN.ActiveAtlasScan = nil
			THN.SavePersistentData()
			THN.ScanTimer = 0.30
			if #THN.BookScanQueue == 0 then
				THN.StatusText = string.format("ルーン読込完了 (%d地点)", #THN.ScannedRunes)
				THN.RecomputeRouteCandidates()
				THN.RefreshUI()
			end
			return
		end
	end

	local nextBook = table.remove(THN.BookScanQueue, 1)
	if nextBook and UserActionUseItem then
		pcall(UserActionUseItem, nextBook.bookId, false)
		if nextBook.bookType == "atlas" then
			THN.ActiveAtlasScan = { bookId = nextBook.bookId, slotIdx = 1 }
			THN.ScanTimer = 0.45
		else
			THN.ScanTimer = 0.45
			if #THN.BookScanQueue == 0 then
				THN.StatusText = string.format("ルーン読込中 (%d地点)", #THN.ScannedRunes)
			end
		end
	end
end

----------------------------------------------------------------
-- 9. Travel, Speech, Home Return, Map Sync & 1-Click Digging
----------------------------------------------------------------
function THN.ExecuteBookTravelRecord(rec, mode)
	if not rec or not rec.bookId then return end
	local actionKey = "RECALL_SPELL"
	if mode == "gate" then
		actionKey = "GATE_TRAVEL"
	elseif mode == "chiv" then
		actionKey = "SACRED_JOURNEY"
	elseif mode == "recall" then
		if THN.Settings.PreferCharge and rec.bookType == "runebook" and (tonumber(rec.charges) or 0) > 0 then
			actionKey = "RECALL_CHARGE"
		else
			actionKey = "RECALL_SPELL"
		end
	end

	local RB = Artemis.RunebookManager
	if rec.bookType == "runebook" and RB and RB.RunebookState and RB.RunebookState.bookObjectId == rec.bookId and DoesWindowNameExist("ArtemisRunebookWindow") and WindowGetShowing("ArtemisRunebookWindow") then
		RB.RunebookState.selectedSlot = rec.slot
		if RB.RunebookState.rawWindowName and LegacyRunebook and LegacyRunebook.selectRuneType then
			LegacyRunebook.selectRuneType[RB.RunebookState.rawWindowName] = rec.slot
			LegacyRunebook.CurrentSelection = rec.slot
		end
		pcall(RB.OnActionClicked, RB.RunebookState, actionKey)
		THN.StatusText = string.format("移動実行: %s #%d", tostring(rec.bookName or "RB"), rec.slot)
		THN.RefreshUI()
		return
	elseif rec.bookType == "atlas" and RB and RB.AtlasState and RB.AtlasState.bookObjectId == rec.bookId and DoesWindowNameExist("ArtemisAtlasWindow") and WindowGetShowing("ArtemisAtlasWindow") then
		local aState = RB.AtlasState
		if (tonumber(aState.pageSpread) or 1) == (tonumber(rec.spread) or 1) and aState.serverSelectedSlot == rec.slot then
			pcall(RB.OnActionClicked, aState, actionKey)
			THN.StatusText = string.format("移動実行: %s #%d", tostring(rec.bookName or "AT"), rec.slot)
			THN.RefreshUI()
			return
		end
	end

	THN.PendingTravel = {
		bookId    = rec.bookId,
		bookType  = rec.bookType or "runebook",
		slot      = tonumber(rec.slot) or 1,
		spread    = tonumber(rec.spread) or 1,
		actionKey = actionKey,
		expireAt  = 4.0,
	}
	if UserActionUseItem then
		pcall(UserActionUseItem, rec.bookId, false)
		THN.StatusText = "ブック展開 ➔ 自動詠唱待機..."
		THN.RefreshUI()
	end
end

function THN.ExecuteRouteTravel(mode)
	local cand = THN.RouteCandidates[THN.SelectedRouteIdx]
	if not cand then
		THN.StatusText = "推奨ルートがありません"
		THN.RefreshUI()
		return
	end

	if mode == "say" then
		if cand.speech and SendChat then
			local ch = (ChatSettings and ChatSettings.Channels and ChatSettings.Channels[SystemData.ChatLogFilters.SAY] and ChatSettings.Channels[SystemData.ChatLogFilters.SAY].serverCmd) or L"/s"
			pcall(SendChat, ch, W(cand.speech))
			THN.StatusText = "発言: " .. cand.speech
		else
			THN.StatusText = "この候補は発言転送ではありません"
		end
		THN.RefreshUI()
		return
	end

	if cand.kind == "rune" then
		THN.ExecuteBookTravelRecord(cand, mode)
	elseif cand.speech and SendChat then
		local ch = (ChatSettings and ChatSettings.Channels and ChatSettings.Channels[SystemData.ChatLogFilters.SAY] and ChatSettings.Channels[SystemData.ChatLogFilters.SAY].serverCmd) or L"/s"
		pcall(SendChat, ch, W(cand.speech))
		THN.StatusText = "発言転送: " .. cand.speech
		THN.RefreshUI()
	else
		THN.CenterWorldMapOnEntry(THN.GetSelectedEntry(), true)
		THN.StatusText = "設備位置をワールドマップに表示"
		THN.RefreshUI()
	end
end

function THN.ExecuteHomeReturn(mode)
	local hr = THN.Settings.HomeRune
	if not hr or not hr.bookId then
		THN.StatusText = "[設定]で帰還ルーンを選択してください"
		THN.OpenSettingsWindow()
		return
	end
	THN.ExecuteBookTravelRecord(hr, mode)
end

function THN.CenterWorldMapOnEntry(entry, forceOpenMap)
	if not entry then return end
	if entry.itemId and entry.itemId > 0 and (forceOpenMap or THN.Settings.AutoParchment) and UserActionUseItem then
		pcall(UserActionUseItem, entry.itemId, false)
	end
	if entry.x and entry.y and MapWindow then
		if forceOpenMap and MapWindow.ActivateMap and (not DoesWindowNameExist("MapWindow") or not WindowGetShowing("MapWindow")) then
			pcall(MapWindow.ActivateMap)
		end
		local sf = THN.NormalizeServerFacet(entry.facet or 1)
		local area = entry.isEodon and 16 or 0
		if MapWindow.SetNavTarget then
			pcall(MapWindow.SetNavTarget, entry.x, entry.y, sf, string.format("宝(%d,%d)", entry.x, entry.y))
		end
		if MapWindow.JumpToLocation and DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") then
			pcall(MapWindow.JumpToLocation, entry.x, entry.y, sf, area)
		end
	end
end

function THN.ExecuteDig(entry)
	entry = entry or THN.GetSelectedEntry()
	if not entry then
		THN.StatusText = "掘る地図が選択されていません"
		THN.RefreshUI()
		return
	end
	if entry.itemId and entry.itemId > 0 then
		-- If inside an unopened sub-bag, open parent container first
		local bpId = 0
		if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
			local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
			bpId = bpSlot and tonumber(bpSlot.objectId) or 0
		end
		if entry.parentId and entry.parentId > 0 and entry.parentId ~= bpId then
			local subOpen = DoesWindowNameExist("ContainerWindow_" .. entry.parentId) and WindowGetShowing("ContainerWindow_" .. entry.parentId)
			if not subOpen and UserActionUseItem then
				pcall(UserActionUseItem, entry.parentId, false)
				THN.StatusText = "収納袋を開きました。もう一度[掘る]を押してください"
				THN.RefreshUI()
				return
			end
		end

		THN.PendingDigMapId  = entry.itemId
		THN.PendingDigExpire = 6.0
		if ContextMenu and ContextMenu.RequestContextAction then
			pcall(ContextMenu.RequestContextAction, entry.itemId, 305)
			THN.StatusText = "発掘アクション実行!"
		else
			-- Fallback: find shovel/pickaxe and use it
			local toolId = THN.FindDigToolInBackpack()
			if toolId and UserActionUseItem then
				pcall(UserActionUseItem, toolId, false)
				THN.StatusText = "シャベル起動 ➔ 地図自動ターゲット待機"
			end
		end
		table.insert(THN.PendingDigChecks, { itemId = entry.itemId, delay = 2.0 })
		table.insert(THN.PendingDigChecks, { itemId = entry.itemId, delay = 6.5 })
		THN.RefreshUI()
	else
		THN.StatusText = "ロッカー座標データです（地図アイテムを取り出してください）"
		THN.RefreshUI()
	end
end

function THN.FindDigToolInBackpack()
	local bpId = 0
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
		local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
		bpId = bpSlot and tonumber(bpSlot.objectId) or 0
	end
	local cData = (bpId > 0) and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId]
	if not cData or not cData.ContainedItems then return nil end
	local numItems = tonumber(cData.numItems) or #cData.ContainedItems
	for i = 1, numItems do
		local iid = cData.ContainedItems[i] and tonumber(cData.ContainedItems[i].objectId) or 0
		if iid > 0 and WindowData.ObjectInfo and WindowData.ObjectInfo[iid] then
			local ot = tonumber(WindowData.ObjectInfo[iid].objectType) or 0
			if THN.DIG_TOOL_TYPES[ot] then
				return iid
			end
		end
	end
	return nil
end

----------------------------------------------------------------
-- 10. Davies' Locker GenericGump & Journal / System Text Capture
----------------------------------------------------------------
function THN.OnOtherGumpArrived(gumpID, data)
	if not THN.Settings.Enabled or not data then return end
	-- Detect Davies' Locker via TID 1153534 or sextant rows in LabelsText
	local isLocker = false
	if data.Labels then
		for _, lbl in pairs(data.Labels) do
			if lbl and tonumber(lbl.tid) == 1153534 then
				isLocker = true
				break
			end
		end
	end
	if not isLocker and data.LabelsText then
		for _, ws in pairs(data.LabelsText) do
			local txt = S(ws)
			if string.find(string.lower(txt), "davies") or string.find(txt, "デイビーズ") then
				isLocker = true
				break
			end
		end
	end
	if not isLocker or not data.LabelsText then return end

	local added = 0
	local curFacet, curEodon, curLevel = 1, false, 1
	for _, ws in pairs(data.LabelsText) do
		local txt = S(ws)
		if txt and txt ~= "" then
			local fc, eod = DetectMapFacetFromText(txt, nil)
			if string.find(string.lower(txt), "felucca") or string.find(string.lower(txt), "trammel") or string.find(string.lower(txt), "ilshenar") or string.find(string.lower(txt), "malas") or string.find(string.lower(txt), "tokuno") or string.find(string.lower(txt), "ter mur") or string.find(string.lower(txt), "eodon") or string.find(txt, "フェルッカ") or string.find(txt, "トランメル") or string.find(txt, "イルシェナ") or string.find(txt, "マラス") or string.find(txt, "徳之") or string.find(txt, "テルマー") or string.find(txt, "イオドーン") then
				curFacet, curEodon = fc, eod
			end
			local _, lvl = DetectMapLevelAndKind(5355, txt, nil)
			if lvl and lvl > 0 and (string.find(string.lower(txt), "stash") or string.find(string.lower(txt), "supply") or string.find(string.lower(txt), "cache") or string.find(string.lower(txt), "hoard") or string.find(string.lower(txt), "trove") or string.find(string.lower(txt), "level")) then
				curLevel = lvl
			end
			local lx, ly = THN.ParseSextantString(txt, curFacet)
			if lx and ly then
				local dup = false
				for _, ex in ipairs(THN.MapEntries) do
					if ex.x == lx and ex.y == ly and THN.NormalizeServerFacet(ex.facet) == THN.NormalizeServerFacet(curFacet) then
						dup = true
						break
					end
				end
				if not dup and #THN.MapEntries < THN.MAX_SAVED_MAPS then
					local uid = string.format("locker_%d_%d_%d", curFacet, lx, ly)
					table.insert(THN.MapEntries, {
						uid       = uid,
						itemId    = 0,
						parentId  = 0,
						kind      = "tmap",
						level     = curLevel,
						facet     = curFacet,
						isEodon   = curEodon or THN.IsEodonCoords(curFacet, lx, ly),
						x         = lx,
						y         = ly,
						completed = false,
						label     = "ロッカー登録地図",
						source    = "locker",
					})
					added = added + 1
				end
			end
		end
	end

	if added > 0 then
		THN.StatusText = string.format("デイビーズロッカーから%d件取得", added)
		THN.RecomputeRouteCandidates()
		THN.SavePersistentData()
		THN.RefreshUI()
	end
end

function THN.OnGenericGumpButtonClicked(gumpId, windowName)
	-- Schedule quick bag rescan when extracting a map from Davies' Locker
	table.insert(THN.PendingDigChecks, { itemId = -1, delay = 0.8 })
end

function THN.AddGroundMarker(cat, facet, x, y, label)
	x = tonumber(x) or 0
	y = tonumber(y) or 0
	facet = THN.NormalizeServerFacet(facet or 1)
	if x <= 0 or y <= 0 then return end
	for i, m in ipairs(THN.GroundMarkers) do
		if m.facet == facet and m.x == x and m.y == y then
			m.cat   = cat
			m.label = label or m.label
			return
		end
	end
	if #THN.GroundMarkers >= THN.MAX_OVERLAY_POOL then
		table.remove(THN.GroundMarkers, 1)
	end
	table.insert(THN.GroundMarkers, {
		cat   = cat or "thunt",
		facet = facet,
		x     = x,
		y     = y,
		label = label or "",
	})
	THN.SavePersistentData()
end

function THN.ClearGroundMarkers()
	THN.GroundMarkers = {}
	THN.SavePersistentData()
	THN.StatusText = "地面マーカーを消去しました"
	THN.RefreshUI()
end

function THN.OnTargetCursor()
	if THN.PendingDigMapId and THN.PendingDigExpire > 0 and HandleSingleLeftClkTarget then
		local targetMapId = THN.PendingDigMapId
		THN.PendingDigMapId  = nil
		THN.PendingDigExpire = 0
		pcall(HandleSingleLeftClkTarget, targetMapId)
	end
end

function THN.OnTextArrived()
	if not THN.Settings.Enabled then return end
	local tid = tonumber(SystemData and SystemData.TextID) or 0
	local rawW = SystemData and SystemData.Text
	local txt = rawW and S(rawW) or ""
	local pl = WindowData and WindowData.PlayerLocation
	local px = pl and tonumber(pl.x) or 0
	local py = pl and tonumber(pl.y) or 0
	local pf = pl and tonumber(pl.facet) or 1

	-- 1. Completed map message (1041507) or treasure chest unearthed (503030 / 503172)
	if tid == 1041507 or tid == 503030 then
		local sel = THN.GetSelectedEntry()
		if sel then
			sel.completed = true
			THN.StatusText = "発掘完了! (済マーク付与)"
			THN.SavePersistentData()
			THN.RefreshUI()
			THN.RefreshOpenContainers()
		end
	elseif tid == 503172 or tid == 503173 then
		if px > 0 and py > 0 then
			THN.AddGroundMarker("nest", pf, px, py, "★発見!")
		end
	elseif tid >= 1153589 and tid <= 1153592 then
		if px > 0 and py > 0 then
			THN.AddGroundMarker("nest", pf, px, py, "巣探索")
		end
	elseif tid == 503168 or tid == 503169 or (tid >= 503018 and tid <= 503020) then
		if px > 0 and py > 0 then
			THN.AddGroundMarker("thunt", pf, px, py, "探索済")
		end
	elseif tid == 500970 or tid == 503170 or (string.find(txt, "SOS") or string.find(txt, "釣り")) then
		if px > 0 and py > 0 and tid == 500970 then
			THN.AddGroundMarker("fishing", pf, px, py, "魚影なし")
		end
	end

	-- 2. Parse explicit coordinate readout in chat/overhead (e.g. Spyglass / Sextant / Map decode "* 座標はおよそ ... *")
	if txt ~= "" and (string.find(txt, "°") or string.find(txt, "'") or string.find(txt, "座標")) then
		local cx, cy = THN.ParseSextantString(txt, pf)
		if cx and cy then
			local sel = THN.GetSelectedEntry()
			if sel and (not sel.x or not sel.y) then
				sel.x = cx
				sel.y = cy
				sel.isEodon = THN.IsEodonCoords(sel.facet, cx, cy)
				THN.RecomputeRouteCandidates()
				THN.SavePersistentData()
				THN.CenterWorldMapOnEntry(sel, false)
				THN.StatusText = string.format("座標記録: (%d, %d)", cx, cy)
				THN.RefreshUI()
			end
		end
	end
end

----------------------------------------------------------------
-- 11. Isometric Ground Markers & World Map Candidate Pins
----------------------------------------------------------------
function THN.UpdateCameraProbeAndMarkers(dt)
	THN.PulsePhase = (THN.PulsePhase + dt * 3.2) % (math.pi * 2)

	local showAny = THN.Settings.Enabled and THN.Settings.ShowGroundMarker
	local pl = WindowData and WindowData.PlayerLocation
	local ps = WindowData and WindowData.PlayerStatus
	local playerId = ps and tonumber(ps.PlayerId) or 0
	local px = pl and tonumber(pl.x) or 0
	local py = pl and tonumber(pl.y) or 0
	local pf = pl and THN.NormalizeServerFacet(pl.facet) or -1

	if DoesWindowNameExist(THN.PROBE_WIN) and playerId > 0 and THN.ProbeAttachedId ~= playerId and AttachWindowToWorldObject then
		pcall(AttachWindowToWorldObject, playerId, THN.PROBE_WIN)
		THN.ProbeAttachedId = playerId
	end

	local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
	local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local centerX = (sw * 0.5) / uiScale
	local centerY = (sh * 0.5) / uiScale

	if DoesWindowNameExist(THN.PROBE_WIN) then
		local prX, prY = WindowGetScreenPosition(THN.PROBE_WIN)
		if prX and prY and prX > 10 and prY > 10 and prX < sw - 10 and prY < sh - 10 then
			centerX = prX / uiScale
			centerY = (prY / uiScale) + 22
		end
	end

	-- 1. Active Selected Destination Beacon
	if DoesWindowNameExist(THN.GROUND_FX_WIN) then
		local sel = showAny and THN.GetSelectedEntry() or nil
		local catOk = sel and ((sel.kind == "nest" and THN.Settings.CatNest) or (sel.kind == "sos" and THN.Settings.CatFish) or (sel.kind ~= "nest" and sel.kind ~= "sos" and THN.Settings.CatThunt))
		if sel and catOk and not sel.completed and sel.x and sel.y and THN.NormalizeServerFacet(sel.facet) == pf and px > 0 then
			local dx = sel.x - px
			local dy = sel.y - py
			if math.abs(dx) <= 28 and math.abs(dy) <= 28 then
				local halfW = THN.PixelsPerTileHalf
				local halfH = halfW * 0.5
				local sx = centerX + (dx - dy) * halfW
				local sy = centerY + (dx + dy) * halfH
				WindowClearAnchors(THN.GROUND_FX_WIN)
				WindowAddAnchor(THN.GROUND_FX_WIN, "topleft", "Root", "center", math.floor(sx + 0.5), math.floor(sy - 12 + 0.5))

				local pulse = 0.72 + 0.28 * math.sin(THN.PulsePhase)
				if DoesWindowNameExist(THN.GROUND_FX_WIN .. "TileOutline") then
					WindowSetTintColor(THN.GROUND_FX_WIN .. "TileOutline", 255, 220, 65)
					WindowSetAlpha(THN.GROUND_FX_WIN .. "TileOutline", pulse)
				end
				if DoesWindowNameExist(THN.GROUND_FX_WIN .. "TileInner") then
					WindowSetTintColor(THN.GROUND_FX_WIN .. "TileInner", 95, 245, 165)
					WindowSetAlpha(THN.GROUND_FX_WIN .. "TileInner", pulse * 0.9)
				end
				if DoesWindowNameExist(THN.GROUND_FX_WIN .. "BadgeBg") then
					WindowSetTintColor(THN.GROUND_FX_WIN .. "BadgeBg", 10, 15, 24)
					WindowSetAlpha(THN.GROUND_FX_WIN .. "BadgeBg", 0.86)
				end
				local dirStr, dist = THN.ComputeDirection(px, py, sel.x, sel.y)
				if DoesWindowNameExist(THN.GROUND_FX_WIN .. "Label") then
					local head = (dist <= THN.DIG_RANGE_DIST) and "★発掘ポイント到着!" or string.format("★宝地点 (%s %dm)", dirStr, dist)
					LabelSetText(THN.GROUND_FX_WIN .. "Label", W(head))
				end
				if DoesWindowNameExist(THN.GROUND_FX_WIN .. "CoordLabel") then
					LabelSetText(THN.GROUND_FX_WIN .. "CoordLabel", W(string.format("(%d, %d)", sel.x, sel.y)))
				end
				WindowSetShowing(THN.GROUND_FX_WIN, true)
			else
				WindowSetShowing(THN.GROUND_FX_WIN, false)
			end
		else
			WindowSetShowing(THN.GROUND_FX_WIN, false)
		end
	end

	-- 2. 3-Category Ground Tile Markers
	if DoesWindowNameExist(THN.OVERLAY_WIN) then
		local used = 0
		if showAny and px > 0 then
			local halfW = THN.PixelsPerTileHalf
			local halfH = halfW * 0.5
			for i = 1, #THN.GroundMarkers do
				local m = THN.GroundMarkers[i]
				local catAllowed = (m.cat == "nest" and THN.Settings.CatNest)
					or (m.cat == "fishing" and THN.Settings.CatFish)
					or (m.cat ~= "nest" and m.cat ~= "fishing" and THN.Settings.CatThunt)
				if catAllowed and m.facet == pf then
					local dx = m.x - px
					local dy = m.y - py
					if math.abs(dx) <= 22 and math.abs(dy) <= 22 and used < THN.MAX_OVERLAY_POOL then
						used = used + 1
						local mWin = THN.OVERLAY_WIN .. "Marker" .. used
						if used > THN.OverlayCreatedCnt then
							if not DoesWindowNameExist(mWin) then
								CreateWindowFromTemplate(mWin, "TreasureHuntNaviMarkerTemplate", THN.OVERLAY_WIN)
							end
							THN.OverlayCreatedCnt = used
						end
						local sx = centerX + (dx - dy) * halfW
						local sy = centerY + (dx + dy) * halfH
						WindowClearAnchors(mWin)
						WindowAddAnchor(mWin, "topleft", THN.OVERLAY_WIN, "center", math.floor(sx + 0.5), math.floor(sy + 0.5))
						local cr, cg, cb = 255, 215, 75
						if m.cat == "nest" then
							cr, cg, cb = 115, 240, 140
						elseif m.cat == "fishing" then
							cr, cg, cb = 100, 205, 255
						end
						if DoesWindowNameExist(mWin .. "Tile") then
							WindowSetTintColor(mWin .. "Tile", cr, cg, cb)
							WindowSetAlpha(mWin .. "Tile", 0.85)
						end
						if DoesWindowNameExist(mWin .. "Label") then
							LabelSetText(mWin .. "Label", W(m.label or ""))
							LabelSetTextColor(mWin .. "Label", cr, cg, cb)
						end
						WindowSetShowing(mWin, true)
					end
				end
			end
		end
		for i = used + 1, THN.OverlayCreatedCnt do
			local mWin = THN.OVERLAY_WIN .. "Marker" .. i
			if DoesWindowNameExist(mWin) and WindowGetShowing(mWin) then
				WindowSetShowing(mWin, false)
			end
		end
	end

	-- 3. World Map Top-3 Route Candidate Pins (on MapImage when MapWindow is open)
	THN.UpdateWorldMapRoutePins()
end

function THN.UpdateWorldMapRoutePins()
	local mapOpen = THN.Settings.Enabled and THN.Settings.WorldRoutePins and DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") and DoesWindowNameExist("MapImage")
	local sel = mapOpen and THN.GetSelectedEntry() or nil
	local used = 0
	if sel and sel.x and sel.y and #THN.RouteCandidates > 0 and UOGetWorldPosToRadar then
		local rFacet = (UOGetRadarFacet and UOGetRadarFacet()) or (MapWindow and MapWindow.CurrentFacet) or 0
		if rFacet == THN.NormalizeServerFacet(sel.facet) then
			for i = 1, math.min(3, #THN.RouteCandidates) do
				local c = THN.RouteCandidates[i]
				local rx, ry = UOGetWorldPosToRadar(c.x, c.y)
				if rx and ry and rx > 0 and ry > 0 then
					used = used + 1
					local pWin = "TreasureHuntNaviWorldPin" .. used
					if used > THN.WorldPinCreated then
						if not DoesWindowNameExist(pWin) then
							CreateWindowFromTemplate(pWin, "TreasureHuntNaviWorldRoutePinTemplate", "MapImage")
						end
						THN.WorldPinCreated = used
					end
					WindowClearAnchors(pWin)
					WindowAddAnchor(pWin, "topleft", "MapImage", "top", rx, ry - 4)
					local isPicked = (i == THN.SelectedRouteIdx)
					local cr, cg, cb = isPicked and 95 or 180, isPicked and 245 or 215, isPicked and 165 or 255
					if DoesWindowNameExist(pWin .. "Dot") then
						WindowSetTintColor(pWin .. "Dot", cr, cg, cb)
					end
					if DoesWindowNameExist(pWin .. "Bg") then
						WindowSetTintColor(pWin .. "Bg", 10, 15, 24)
						WindowSetAlpha(pWin .. "Bg", 0.85)
					end
					if DoesWindowNameExist(pWin .. "Label") then
						LabelSetText(pWin .. "Label", W(string.format("候補%d (%dm)", i, c.dist or 0)))
						LabelSetTextColor(pWin .. "Label", cr, cg, cb)
					end
					WindowSetShowing(pWin, true)
				end
			end
		end
	end
	for i = used + 1, THN.WorldPinCreated do
		local pWin = "TreasureHuntNaviWorldPin" .. i
		if DoesWindowNameExist(pWin) and WindowGetShowing(pWin) then
			WindowSetShowing(pWin, false)
		end
	end
end

----------------------------------------------------------------
-- 12. Action 5750 Registration, Hotbar Highlight & Context Menu
----------------------------------------------------------------
function THN.RegisterActionData()
	if not ActionsWindow or not ActionsWindow.ActionData then return end
	local speechCmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 56
	ActionsWindow.ActionData[THN.ACTION_ID] = {
		type           = speechCmdType,
		inActionWindow = true,
		iconId         = THN.ICON_ID,
		nameTid        = nil,
		detailTid      = nil,
		nameString     = W("トレハンナビ"),
		detailString   = W("宝の地図・竜の巣・SOSの一覧管理、ルーン/転送台からの最短経路案内、1クリック発掘・帰還を行う統合ナビを開閉します。"),
		searchKeywords = "treasure hunt navi map sos nest トレハン 宝の地図 宝探し 竜の巣 釣り ナビ",
		callback       = THN.COMMAND_W,
	}
	if ActionsWindow.Groups then
		local function ensureInGroup(grpIdx)
			local grp = ActionsWindow.Groups[grpIdx]
			if grp and type(grp.index) == "table" then
				for _, id in ipairs(grp.index) do
					if id == THN.ACTION_ID then
						return
					end
				end
				table.insert(grp.index, 1, THN.ACTION_ID)
			end
		end
		ensureInGroup(15)
	end
end

function THN.DragToHotbar()
	THN.RegisterActionData()
	if DragSlotSetActionMouseClickData and SystemData and SystemData.UserAction then
		pcall(DragSlotSetActionMouseClickData, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, THN.ACTION_ID, THN.ICON_ID)
	end
end

function THN.SpawnDedicatedHotbar()
	THN.RegisterActionData()
	if HotbarSystem and HotbarSystem.SpawnNewHotbar then
		local newId = HotbarSystem.SpawnNewHotbar(nil, 1)
		if newId and newId > 0 then
			local barName = "Hotbar" .. tostring(newId)
			if Interface and Interface.SaveBoolean then
				Interface.SaveBoolean(barName .. "_IsBlockbar", false)
			end
			if Artemis.HotbarManager and Artemis.HotbarManager.ApplyHotbarLayout then
				Artemis.HotbarManager.ApplyHotbarLayout(newId, 1, false)
			end
			if HotbarCreateNewAction and SystemData and SystemData.UserAction then
				pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, THN.ACTION_ID, THN.ICON_ID, newId, 1)
			end
			if UserActionSpeechSetText then
				pcall(UserActionSpeechSetText, newId, 1, 0, THN.COMMAND_W)
			end
			if Hotbar and Hotbar.SetHotbarItem then
				pcall(Hotbar.SetHotbarItem, newId, 1)
			end
			THN.SyncHotbarHighlights()
			THN.StatusText = "専用1枠ホットバーを生成しました!"
			THN.RefreshUI()
			return
		end
	end
	THN.DragToHotbar()
end

function THN.GetActionTooltipWStrings()
	local stateTxt = THN.Settings.Enabled and "● 有効 (ON)" or "○ 無効 (OFF)"
	local sel = THN.GetSelectedEntry()
	local selLine = "選択中の地図: なし"
	if sel then
		local fShort = THN.GetFacetShort(sel.facet, sel.x, sel.y)
		if sel.x and sel.y then
			selLine = string.format("選択中: %s (%d, %d)", fShort, sel.x, sel.y)
		else
			selLine = string.format("選択中: %s (座標未解析)", fShort)
		end
	end
	local routeLine = "最短候補: なし"
	local cand = THN.RouteCandidates[THN.SelectedRouteIdx]
	if cand then
		routeLine = string.format("最短候補: %s ➔ %s %dm", cand.summary, cand.dir, cand.dist)
	end
	local body = string.format(
		"状態: %s  |  登録地図: %d枚  |  登録ルーン: %d個\n%s\n%s\n\n[左クリック/キー]: トレハンナビ HUD 開閉\n[右クリック]: トレハン操作・設定メニュー",
		stateTxt, #THN.MapEntries, #THN.ScannedRunes, selLine, routeLine
	)
	return W("◆ トレハンナビ (Treasure Hunt Navi)"), W(body)
end

function THN.ShowSlotTooltip(windowName, slotWindow, bindingText)
	if not ItemProperties or not ItemProperties.SetActiveItem then return false end
	local titleW, bodyW = THN.GetActionTooltipWStrings()
	if bindingText and bindingText ~= L"" then
		bodyW = bodyW .. L"\n" .. bindingText
	end
	ItemProperties.SetActiveItem({
		windowName = windowName or slotWindow or "ActionsWindow",
		itemId     = THN.ACTION_ID,
		detail     = ItemProperties.DETAIL_LONG,
		itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
		title      = titleW,
		body       = bodyW,
	})
	return true
end

function THN.OpenContextMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	if ContextMenu.CleanUp then ContextMenu.CleanUp() end

	local enLabel = THN.Settings.Enabled and "✓ トレハンナビ有効 (ON)" or "○ トレハンナビ有効 (OFF)"
	local winLabel = (DoesWindowNameExist(THN.WIN_NAME) and WindowGetShowing(THN.WIN_NAME)) and "ナビウィンドウを隠す" or "ナビウィンドウを開く"
	local listLabel = THN.Settings.Expanded and "コンパクト表示へ切替" or "地図一覧を展開表示"
	local parchLabel = THN.Settings.AutoParchment and "✓ 羊皮紙マップ自動連動: ON" or "○ 羊皮紙マップ自動連動: OFF"

	ContextMenu.CreateLuaContextMenuItemWithString(W(enLabel), 0, THN.CTX_TOGGLE_ENABLED, 0, THN.Settings.Enabled == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W(winLabel), 0, THN.CTX_TOGGLE_WINDOW, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W(listLabel), 0, THN.CTX_TOGGLE_LIST, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("バッグ内の地図を一括スキャン"), 0, THN.CTX_SCAN_BAGS, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("バックパックのルーンブック読込"), 0, THN.CTX_SCAN_RUNES, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W(parchLabel), 0, THN.CTX_TOGGLE_PARCHMENT, 0, THN.Settings.AutoParchment == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W("地面マーカーをすべて消去"), 0, THN.CTX_CLEAR_MARKERS, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ 詳細設定を開く..."), 0, THN.CTX_OPEN_SETTINGS, 0, false)
	ContextMenu.ActivateLuaContextMenu(THN.OnContextMenuSelection)
end

function THN.AppendSlotContextMenu(param)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	param = param or 0
	local enLabel = THN.Settings.Enabled and "★ トレハンナビ有効 (現在: ON)" or "★ トレハンナビ有効 (現在: OFF)"
	local parchLabel = THN.Settings.AutoParchment and "★ 羊皮紙マップ連動 (現在: ON)" or "★ 羊皮紙マップ連動 (現在: OFF)"
	ContextMenu.CreateLuaContextMenuItemWithString(W(enLabel), 0, THN.CTX_TOGGLE_ENABLED, param, THN.Settings.Enabled == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ ナビ HUD を開く / 隠す"), 0, THN.CTX_TOGGLE_WINDOW, param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 地図一覧の展開 / コンパクト切替"), 0, THN.CTX_TOGGLE_LIST, param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ バッグ内の地図を一括スキャン"), 0, THN.CTX_SCAN_BAGS, param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ バックパックのルーンブック読込"), 0, THN.CTX_SCAN_RUNES, param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W(parchLabel), 0, THN.CTX_TOGGLE_PARCHMENT, param, THN.Settings.AutoParchment == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 地面マーカーを消去"), 0, THN.CTX_CLEAR_MARKERS, param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ トレハン詳細設定を開く..."), 0, THN.CTX_OPEN_SETTINGS, param, false)
end

function THN.HandleContextMenuReturnCode(returnCode, param)
	return THN.HandleContextMenuCode(returnCode)
end

function THN.OnSOSCoordsParsed(sosId, x, y, facet)
	x = tonumber(x)
	y = tonumber(y)
	if not x or not y then return end
	sosId = tonumber(sosId) or 0
	local fc = tonumber(facet) or 1
	if sosId > 0 and THN.MapByItemId[sosId] then
		local e = THN.MapByItemId[sosId]
		e.x     = x
		e.y     = y
		e.facet = fc
	else
		local uid = (sosId > 0) and ("item_" .. sosId) or string.format("sos_%d_%d_%d", fc, x, y)
		local entry = {
			uid       = uid,
			itemId    = sosId,
			parentId  = 0,
			kind      = "sos",
			level     = 1,
			facet     = fc,
			isEodon   = false,
			x         = x,
			y         = y,
			completed = false,
			label     = "SOSメッセージ",
			source    = "sos",
		}
		table.insert(THN.MapEntries, entry)
		if sosId > 0 then
			THN.MapByItemId[sosId] = entry
		end
		THN.SelectedUid = entry.uid
	end
	THN.RecomputeRouteCandidates()
	THN.SavePersistentData()
	THN.RefreshUI()
end

function THN.OnCourseMapOpened(mapId)
	if not THN.Settings.Enabled then return end
	mapId = tonumber(mapId) or 0
	if mapId <= 0 then return end
	local entry = THN.InspectAndUpsertMapItem(mapId, 5356, 0)
	if entry then
		THN.SelectedUid = entry.uid
		THN.RecomputeRouteCandidates()
		THN.SavePersistentData()
		THN.RefreshUI()
	end
end

function THN.HandleContextMenuCode(returnCode)
	returnCode = tonumber(returnCode) or 0
	if returnCode == THN.CTX_TOGGLE_ENABLED then
		THN.SetEnabled(not THN.Settings.Enabled)
		return true
	elseif returnCode == THN.CTX_TOGGLE_WINDOW then
		THN.ToggleWindow()
		return true
	elseif returnCode == THN.CTX_TOGGLE_LIST then
		if not DoesWindowNameExist(THN.WIN_NAME) or not WindowGetShowing(THN.WIN_NAME) then
			THN.ShowWindow()
		end
		THN.SetExpanded(not THN.Settings.Expanded)
		return true
	elseif returnCode == THN.CTX_SCAN_BAGS then
		THN.ScanBagsForMaps(false)
		return true
	elseif returnCode == THN.CTX_SCAN_RUNES then
		THN.ScanRunesInBackpack()
		return true
	elseif returnCode == THN.CTX_TOGGLE_PARCHMENT then
		THN.Settings.AutoParchment = not THN.Settings.AutoParchment
		THN.SaveAllSettings()
		THN.RefreshUI()
		return true
	elseif returnCode == THN.CTX_CLEAR_MARKERS then
		THN.ClearGroundMarkers()
		return true
	elseif returnCode == THN.CTX_OPEN_SETTINGS then
		THN.OpenSettingsWindow()
		return true
	elseif returnCode > THN.CTX_HOME_PICK_BASE and returnCode <= THN.CTX_HOME_PICK_BASE + THN.MAX_SAVED_RUNES then
		local rIdx = returnCode - THN.CTX_HOME_PICK_BASE
		local r = THN.ScannedRunes[rIdx]
		if r then
			THN.Settings.HomeRune = {
				bookId   = r.bookId,
				bookType = r.bookType,
				bookName = r.bookName,
				slot     = r.slot,
				spread   = r.spread or 1,
				facet    = r.facet,
				x        = r.x,
				y        = r.y,
				charges  = r.charges,
				name     = string.format("%s #%d (%s)", tostring(r.bookName or "RB"), tonumber(r.slot) or 1, tostring(r.name or "")),
			}
			THN.SaveAllSettings()
			THN.StatusText = "帰還ルーンを設定しました"
			THN.RefreshSettingsUI()
			THN.RefreshUI()
		end
		return true
	end
	return false
end

function THN.OnContextMenuSelection(returnCode, param)
	THN.HandleContextMenuCode(returnCode)
end

----------------------------------------------------------------
-- 13. Dual-Mode HUD Construction & Refresh (Artemis.UI)
----------------------------------------------------------------
function THN.BuildWindow()
	local UI = Artemis.UI
	if not UI then return end
	if DoesWindowNameExist(THN.WIN_NAME) and THN.ControlsBuilt then
		return
	end

	local initH = THN.Settings.Expanded and THN.EXPANDED_H or THN.COMPACT_H
	UI.CreateWindow(THN.WIN_NAME, {
		width        = THN.WIN_W,
		height       = initH,
		x            = 280,
		y            = 120,
		movable      = not THN.Settings.Locked,
		savePos      = true,
		layer        = "default",
		accent       = { r = 245, g = 195, b = 65, a = 1.0 },
		onRClick     = function() THN.OpenContextMenu() end,
		onMouseWheel = function(_, x, y, delta) THN.OnWindowMouseWheel(x, y, delta) end,
	})

	-- ============================================================
	-- ROW 1: Header Bar (y = 6, h = 24) — Exact Non-Overlapping Bounds!
	--   8..68 (60) | 72..318 (246) | 322..418 (96) | 422..450 (28) | 454..498 (44) | 502..546 (44) | 550..572 (22)
	-- ============================================================
	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnPower", {
		text      = "● ON",
		x         = 8,
		y         = 6,
		width     = 60,
		height    = 24,
		fontScale = 0.76,
		style     = "success",
		tooltip   = "トレハンナビ全体の有効(ON) / 無効(OFF) を切り替えます。",
		onClick   = function()
			THN.SetEnabled(not THN.Settings.Enabled)
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnSelectedMap", {
		text      = "地図未選択 (袋スキャンで読込)",
		x         = 72,
		y         = 6,
		width     = 246,
		height    = 24,
		fontScale = 0.74,
		style     = "ghost",
		tooltip   = "左クリック: 次の地図へ切替 / 右クリック: クイックメニュー",
		onClick   = function()
			THN.SelectNextEntry(1)
		end,
		onRClick  = function()
			THN.OpenContextMenu()
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnToggleList", {
		text      = "▼ 一覧(0)",
		x         = 322,
		y         = 6,
		width     = 96,
		height    = 24,
		fontScale = 0.74,
		style     = "primary",
		tooltip   = "コンパクト表示 ⇔ 地図一覧(6行ページ送り)表示を切り替えます。",
		onClick   = function()
			THN.SetExpanded(not THN.Settings.Expanded)
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnHotbarTop", {
		text      = "★",
		x         = 422,
		y         = 6,
		width     = 28,
		height    = 24,
		fontScale = 0.78,
		style     = "default",
		tooltip   = "左クリック: トレハンナビ専用の1枠ホットバーを生成 / 右クリック: カーソルに掴んで既存ホットバーへ登録",
		onClick   = function()
			THN.SpawnDedicatedHotbar()
		end,
		onRClick  = function()
			THN.DragToHotbar()
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnSettings", {
		text      = "設定",
		x         = 454,
		y         = 6,
		width     = 44,
		height    = 24,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "9種転送設備のON/OFF・帰還ルーン・地面マーカー・表示倍率の設定を開きます。",
		onClick   = function()
			THN.OpenSettingsWindow()
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnLock", {
		text      = "固定",
		x         = 502,
		y         = 6,
		width     = 44,
		height    = 24,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "ウィンドウ位置の固定(ロック) / 解除を切り替えます。",
		onClick   = function()
			THN.Settings.Locked = not THN.Settings.Locked
			if DoesWindowNameExist(THN.WIN_NAME) then
				WindowSetMovable(THN.WIN_NAME, not THN.Settings.Locked)
			end
			if UI.Windows and UI.Windows[THN.WIN_NAME] then
				UI.Windows[THN.WIN_NAME].movable = not THN.Settings.Locked
			end
			THN.SaveAllSettings()
			THN.RefreshUI()
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnClose", {
		text      = "×",
		x         = 550,
		y         = 6,
		width     = 22,
		height    = 24,
		fontScale = 0.78,
		style     = "danger",
		tooltip   = "トレハンナビ HUD を閉じます（バックグラウンド監視は継続可能）。",
		onClick   = function()
			THN.HideWindow()
		end,
	})

	-- ============================================================
	-- ROW 2: Action Band (y = 35..85)
	--   Sub-row A (y=35, h=23): BtnRouteSelect (x=8, w=474)
	--   Sub-row B (y=61, h=24): Recall(62) Gate(54) 騎士道(62) 発言(50) | 帰還R(48) 帰還G(48) 帰還J(48) 地図表示(67)
	--   Right Span (x=488, y=35, w=84, h=50): [⛏ 掘る]
	-- ============================================================
	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnRouteSelect", {
		text      = "推奨ルート: [ルーン読込]または[袋スキャン]を実行してください",
		x         = 8,
		y         = 35,
		width     = 474,
		height    = 23,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "左クリック: 第1候補 ➔ 第2候補 ➔ 第3候補 を切り替え / 右クリック: ワールドマップで地点確認",
		onClick   = function()
			if #THN.RouteCandidates > 1 then
				THN.SelectedRouteIdx = (THN.SelectedRouteIdx % #THN.RouteCandidates) + 1
				THN.RefreshUI()
			else
				THN.CenterWorldMapOnEntry(THN.GetSelectedEntry(), true)
			end
		end,
		onRClick  = function()
			THN.CenterWorldMapOnEntry(THN.GetSelectedEntry(), true)
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnRecall", {
		text      = "Recall",
		x         = 8,
		y         = 61,
		width     = 62,
		height    = 24,
		fontScale = 0.74,
		style     = "primary",
		tooltip   = "選択中の最寄りルーンへリコール（または転送台発言）を実行します。",
		onClick   = function() THN.ExecuteRouteTravel("recall") end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnGate", {
		text      = "Gate",
		x         = 74,
		y         = 61,
		width     = 54,
		height    = 24,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "選択中の最寄りルーンへゲートトラベルを実行します。",
		onClick   = function() THN.ExecuteRouteTravel("gate") end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnChiv", {
		text      = "騎士道",
		x         = 132,
		y         = 61,
		width     = 62,
		height    = 24,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "選択中の最寄りルーンへ聖なる旅（Sacred Journey）を実行します。",
		onClick   = function() THN.ExecuteRouteTravel("chiv") end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnSay", {
		text      = "発言",
		x         = 198,
		y         = 61,
		width     = 50,
		height    = 24,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "クリスタル転送台用の合言葉（<city> mint / dungeon <name>）を発言します。",
		onClick   = function() THN.ExecuteRouteTravel("say") end,
	})

	UI.CreateDivider(THN.WIN_NAME, THN.WIN_NAME .. "ActSep", {
		x      = 253,
		y      = 63,
		width  = 1,
		height = 20,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnHomeR", {
		text      = "帰還R",
		x         = 259,
		y         = 61,
		width     = 48,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		tooltip   = "登録した帰還ルーン（自宅・拠点）へリコールで戻ります。",
		onClick   = function() THN.ExecuteHomeReturn("recall") end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnHomeG", {
		text      = "帰還G",
		x         = 311,
		y         = 61,
		width     = 48,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		tooltip   = "登録した帰還ルーンへゲートを開きます。",
		onClick   = function() THN.ExecuteHomeReturn("gate") end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnHomeJ", {
		text      = "帰還J",
		x         = 363,
		y         = 61,
		width     = 48,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		tooltip   = "登録した帰還ルーンへ騎士道（聖なる旅）で戻ります。",
		onClick   = function() THN.ExecuteHomeReturn("chiv") end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnOpenMap", {
		text      = "地図表示",
		x         = 415,
		y         = 61,
		width     = 67,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		tooltip   = "選択中の宝の地図を開き、ワールドマップのナビ目標(★)へ連動表示します。",
		onClick   = function()
			THN.CenterWorldMapOnEntry(THN.GetSelectedEntry(), true)
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnDig", {
		text      = "⛏ 掘る",
		x         = 488,
		y         = 35,
		width     = 84,
		height    = 50,
		fontScale = 0.84,
		style     = "primary",
		tooltip   = "選択中の宝の地図で発掘（コンテキスト305 / シャベル連動）を実行します。",
		onClick   = function()
			THN.ExecuteDig(THN.GetSelectedEntry())
		end,
	})

	-- ============================================================
	-- EXPANDED MODE CONTROLS (y = 92..396)
	-- ============================================================
	UI.CreateDivider(THN.WIN_NAME, THN.WIN_NAME .. "ExpDiv", {
		x      = 8,
		y      = 92,
		width  = THN.WIN_W - 16,
		height = 1,
	})

	-- Row 3: Facet Filter Pills (y = 97, h = 24)
	for _, ft in ipairs(THN.FACET_TABS) do
		local fKey = ft.key
		UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "TabFacet_" .. fKey, {
			text      = ft.label .. "(0)",
			x         = ft.x,
			y         = 97,
			width     = ft.w,
			height    = 24,
			fontScale = 0.70,
			style     = "default",
			tooltip   = ft.label .. " ファセットの地図で絞り込みます。",
			onClick   = function()
				THN.Settings.FacetFilter = fKey
				THN.CurrentPage = 1
				THN.SaveAllSettings()
				THN.RefreshUI()
			end,
		})
	end

	-- Row 4: Toolbar (y = 125, h = 24)
	--   8..104(96) | 109..205(96) | 210..308(98) | 313..411(98) | 416..488(72) | 493..572(79)
	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnScanBags", {
		text      = "袋スキャン",
		x         = 8,
		y         = 125,
		width     = 96,
		height    = 24,
		fontScale = 0.74,
		style     = "primary",
		tooltip   = "バックパックおよび開いている小袋の中の宝の地図・竜の巣・SOSを一括スキャンします。",
		onClick   = function() THN.ScanBagsForMaps(false) end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnScanRunes", {
		text      = "ルーン読込",
		x         = 109,
		y         = 125,
		width     = 96,
		height    = 24,
		fontScale = 0.74,
		style     = "primary",
		tooltip   = "バックパック内のルーンブック・ルニックアトラスを順番に開いて全ルーン座標を自動記憶します。",
		onClick   = function() THN.ScanRunesInBackpack() end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnToggleParchment", {
		text      = "羊皮紙:ON",
		x         = 210,
		y         = 125,
		width     = 98,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		tooltip   = "一覧から地図を選択した際に羊皮紙マップガンプも自動で開くかどうかを切り替えます。",
		onClick   = function()
			THN.Settings.AutoParchment = not THN.Settings.AutoParchment
			THN.SaveAllSettings()
			THN.RefreshUI()
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnToggleMarkers", {
		text      = "地面印:ON",
		x         = 313,
		y         = 125,
		width     = 98,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		tooltip   = "フィールド上の宝地点ビーコンおよび探索タイルマーカーの表示 ON/OFF を切り替えます。",
		onClick   = function()
			THN.Settings.ShowGroundMarker = not THN.Settings.ShowGroundMarker
			THN.SaveAllSettings()
			THN.RefreshUI()
		end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnClearMarkers", {
		text      = "印消去",
		x         = 416,
		y         = 125,
		width     = 72,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		tooltip   = "記録されている地面タイルマーカーをすべて消去します。",
		onClick   = function() THN.ClearGroundMarkers() end,
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnPurgeDone", {
		text      = "完了整理",
		x         = 493,
		y         = 125,
		width     = 79,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		tooltip   = "発掘完了(済)およびカバンから無くなった地図を一覧から一括整理します。",
		onClick   = function() THN.PurgeCompletedMaps() end,
	})

	-- Row 5: Fixed 6-Row Pool Card (x = 8, y = 154, w = 564, h = 202) — Zero ScrollWindow!
	local card = UI.CreateCard(THN.WIN_NAME, THN.WIN_NAME .. "ListCard", {
		x      = 8,
		y      = 154,
		width  = 564,
		height = 202,
	})

	THN.RowPool = {}
	for i = 1, THN.ROWS_PER_PAGE do
		local ry = 4 + (i - 1) * 32
		local rBase = card .. "Row" .. i
		CreateWindowFromTemplate(rBase, "TreasureHuntNaviRowContainerTemplate", card)
		WindowSetDimensions(rBase, 530, 30)
		UI.Anchor(rBase, "topleft", card, "topleft", 4, ry)

		UI.CreateButton(rBase, rBase .. "BtnSelect", {
			text      = "",
			x         = 0,
			y         = 0,
			width     = 382,
			height    = 30,
			fontScale = 0.75,
			align     = "left",
			style     = "ghost",
			onClick   = function() THN.OnRowSelectClicked(i) end,
		})

		UI.CreateButton(rBase, rBase .. "BtnMap", {
			text      = "地図",
			x         = 386,
			y         = 3,
			width     = 48,
			height    = 24,
			fontScale = 0.73,
			style     = "default",
			tooltip   = "この宝の地図を開き、ワールドマップの中心へ連動します。",
			onClick   = function() THN.OnRowMapClicked(i) end,
		})

		UI.CreateButton(rBase, rBase .. "BtnDig", {
			text      = "掘る",
			x         = 438,
			y         = 3,
			width     = 48,
			height    = 24,
			fontScale = 0.73,
			style     = "primary",
			tooltip   = "この地図で発掘を実行します。",
			onClick   = function() THN.OnRowDigClicked(i) end,
		})

		UI.CreateButton(rBase, rBase .. "BtnDel", {
			text      = "×",
			x         = 490,
			y         = 3,
			width     = 36,
			height    = 24,
			fontScale = 0.76,
			style     = "danger",
			tooltip   = "このエントリを一覧から除外します。",
			onClick   = function() THN.OnRowDeleteClicked(i) end,
		})

		THN.RowPool[i] = rBase
	end

	-- Empty List Hint Label inside ListCard
	UI.CreateLabel(card, card .. "EmptyLbl", {
		text      = "地図がありません。[袋スキャン] を押すかデイビーズロッカーを開くと自動登録されます。",
		x         = 14,
		y         = 88,
		width     = 510,
		height    = 24,
		align     = "center",
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 165, g = 180, b = 205 },
	})

	-- Step-Scroll Column on Right Edge of ListCard (x = 538, w = 22)
	UI.CreateButton(card, card .. "BtnScrollUp", {
		text      = "▲",
		x         = 538,
		y         = 4,
		width     = 22,
		height    = 24,
		fontScale = 0.70,
		style     = "default",
		tooltip   = "前のページへスクロール",
		onClick   = function() THN.StepPage(-1) end,
	})

	CreateWindowFromTemplate(card .. "SbTrack", "ArtemisSolidRectTemplate", card)
	WindowSetDimensions(card .. "SbTrack", 10, 142)
	UI.Anchor(card .. "SbTrack", "topleft", card, "topleft", 544, 30)
	WindowSetTintColor(card .. "SbTrack", 18, 25, 38)
	WindowSetAlpha(card .. "SbTrack", 0.90)

	CreateWindowFromTemplate(card .. "SbThumb", "ArtemisLineTemplate", card)
	WindowSetDimensions(card .. "SbThumb", 10, 142)
	UI.Anchor(card .. "SbThumb", "topleft", card, "topleft", 544, 30)
	WindowSetTintColor(card .. "SbThumb", 95, 165, 245)
	WindowSetAlpha(card .. "SbThumb", 0.92)

	UI.CreateButton(card, card .. "BtnScrollDown", {
		text      = "▼",
		x         = 538,
		y         = 174,
		width     = 22,
		height    = 24,
		fontScale = 0.70,
		style     = "default",
		tooltip   = "次のページへスクロール",
		onClick   = function() THN.StepPage(1) end,
	})

	-- Row 6: Footer Page & Status Bar (y = 362, h = 24)
	--   8..136(128) | 140..296(156) | 300..364(64) | 368..504(136) | 508..572(64)
	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnSpawnHotbar", {
		text      = "★ ホットバー登録",
		x         = 8,
		y         = 362,
		width     = 128,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		tooltip   = "左クリック: 専用1枠ホットバーを生成 / 右クリック: カーソルに掴んで既存ホットバーへ配置",
		onClick   = function() THN.SpawnDedicatedHotbar() end,
		onRClick  = function() THN.DragToHotbar() end,
	})

	UI.CreateLabel(THN.WIN_NAME, THN.WIN_NAME .. "LblFooterStatus", {
		text      = "待機中",
		x         = 140,
		y         = 365,
		width     = 156,
		height    = 20,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 175, g = 210, b = 245 },
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnPrevPage", {
		text      = "◀ 前頁",
		x         = 300,
		y         = 362,
		width     = 64,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		onClick   = function() THN.StepPage(-1) end,
	})

	UI.CreateLabel(THN.WIN_NAME, THN.WIN_NAME .. "LblPageInfo", {
		text      = "1 / 1頁 (0枚)",
		x         = 368,
		y         = 365,
		width     = 136,
		height    = 20,
		align     = "center",
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 230, g = 236, b = 245 },
	})

	UI.CreateButton(THN.WIN_NAME, THN.WIN_NAME .. "BtnNextPage", {
		text      = "次頁 ▶",
		x         = 508,
		y         = 362,
		width     = 64,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		onClick   = function() THN.StepPage(1) end,
	})

	THN.ControlsBuilt = true
	THN.ApplyScale()
	THN.ApplyExpandedLayout()
	THN.RefreshUI()
end

function THN.OnWindowMouseWheel(x, y, delta)
	if not THN.Settings.Expanded then return end
	local d = tonumber(delta) or 0
	if d > 0 then
		THN.StepPage(-1)
	elseif d < 0 then
		THN.StepPage(1)
	end
end

function THN.ApplyScale()
	local UI = Artemis.UI
	if not DoesWindowNameExist(THN.WIN_NAME) then return end
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local eff = (THN.Settings.Scale or 1.0) * uiScale
	if UI and UI.SetWindowScale then
		UI.SetWindowScale(THN.WIN_NAME, eff, true)
	else
		WindowSetScale(THN.WIN_NAME, eff)
	end
	if DoesWindowNameExist(THN.SET_WIN_NAME) then
		if UI and UI.SetWindowScale then
			UI.SetWindowScale(THN.SET_WIN_NAME, uiScale, true)
		else
			WindowSetScale(THN.SET_WIN_NAME, uiScale)
		end
	end
end

function THN.ApplyExpandedLayout()
	local UI = Artemis.UI
	if not DoesWindowNameExist(THN.WIN_NAME) then return end
	local exp = (THN.Settings.Expanded == true)
	local targetH = exp and THN.EXPANDED_H or THN.COMPACT_H

	WindowSetDimensions(THN.WIN_NAME, THN.WIN_W, targetH)
	if UI and UI.Windows and UI.Windows[THN.WIN_NAME] then
		UI.Windows[THN.WIN_NAME].height = targetH
	end

	local expChildren = {
		THN.WIN_NAME .. "ExpDiv",
		THN.WIN_NAME .. "BtnScanBags",
		THN.WIN_NAME .. "BtnScanRunes",
		THN.WIN_NAME .. "BtnToggleParchment",
		THN.WIN_NAME .. "BtnToggleMarkers",
		THN.WIN_NAME .. "BtnClearMarkers",
		THN.WIN_NAME .. "BtnPurgeDone",
		THN.WIN_NAME .. "ListCard",
		THN.WIN_NAME .. "BtnSpawnHotbar",
		THN.WIN_NAME .. "LblFooterStatus",
		THN.WIN_NAME .. "BtnPrevPage",
		THN.WIN_NAME .. "LblPageInfo",
		THN.WIN_NAME .. "BtnNextPage",
	}
	for _, ft in ipairs(THN.FACET_TABS) do
		table.insert(expChildren, THN.WIN_NAME .. "TabFacet_" .. ft.key)
	end
	for _, cname in ipairs(expChildren) do
		if DoesWindowNameExist(cname) then
			WindowSetShowing(cname, exp)
		end
	end
end

function THN.BuildEntryDisplayText(entry, idxNum, isSelected)
	local prefix = isSelected and "▶ " or "  "
	local tag = "[Lv1]"
	if entry.kind == "nest" then
		tag = "[竜の巣]"
	elseif entry.kind == "sos" then
		tag = (entry.level == 2) and "[古代SOS]" or "[SOS]"
	elseif (tonumber(entry.level) or 0) > 0 then
		tag = string.format("[Lv%d]", entry.level)
	end
	if entry.completed then
		tag = "[済]"
	end

	local fShort = THN.GetFacetShort(entry.facet, entry.x, entry.y)
	local coordPart = "(未解析)"
	local distPart  = ""
	if entry.x and entry.y then
		coordPart = string.format("(%d,%d)", entry.x, entry.y)
		local pl = WindowData and WindowData.PlayerLocation
		if pl and pl.x and pl.y and THN.NormalizeServerFacet(pl.facet) == THN.NormalizeServerFacet(entry.facet) then
			local dirStr, dist = THN.ComputeDirection(pl.x, pl.y, entry.x, entry.y)
			if dist <= 1 then
				distPart = " [到着!]"
			else
				distPart = string.format(" %s%dm", dirStr, dist)
			end
		end
	end
	return string.format("%s#%d %s %s %s%s", prefix, idxNum, tag, fShort, coordPart, distPart)
end

function THN.RebuildFilteredList()
	THN.FilteredCache = {}
	local counts = { all = 0, ["0"] = 0, ["1"] = 0, ["2"] = 0, ["3"] = 0, ["4"] = 0, ["5"] = 0 }
	local filter = THN.Settings.FacetFilter or "all"

	for _, e in ipairs(THN.MapEntries) do
		counts.all = counts.all + 1
		local fk = tostring(THN.NormalizeServerFacet(e.facet or 1))
		if counts[fk] ~= nil then
			counts[fk] = counts[fk] + 1
		end
		if filter == "all" or filter == fk then
			table.insert(THN.FilteredCache, e)
		end
	end
	return counts
end

function THN.RefreshUI()
	local UI = Artemis.UI
	if not UI or not DoesWindowNameExist(THN.WIN_NAME) or not THN.ControlsBuilt then
		return
	end

	local counts = THN.RebuildFilteredList()
	local totalAll = counts.all or 0
	local totalFiltered = #THN.FilteredCache
	local totalPages = math.max(1, math.ceil(totalFiltered / THN.ROWS_PER_PAGE))
	if THN.CurrentPage > totalPages then THN.CurrentPage = totalPages end
	if THN.CurrentPage < 1 then THN.CurrentPage = 1 end

	-- 1. Header Buttons
	UI.SetButtonText(THN.WIN_NAME .. "BtnPower", THN.Settings.Enabled and "● ON" or "○ OFF")
	UI.SetButtonStyle(THN.WIN_NAME .. "BtnPower", THN.Settings.Enabled and "success" or "default")

	local sel = THN.GetSelectedEntry()
	if sel then
		local selTxt = THN.BuildEntryDisplayText(sel, 1, false)
		selTxt = string.gsub(selTxt, "^%s*#%d+%s*", "")
		if UI.FitTextToWidth then
			selTxt = UI.FitTextToWidth(selTxt, nil, 0.74, 236)
		end
		UI.SetButtonText(THN.WIN_NAME .. "BtnSelectedMap", selTxt)
	else
		UI.SetButtonText(THN.WIN_NAME .. "BtnSelectedMap", "地図未選択 ([袋スキャン]で読込)")
	end

	local toggleTxt = string.format("%s 一覧(%d)", THN.Settings.Expanded and "▲" or "▼", totalAll)
	UI.SetButtonText(THN.WIN_NAME .. "BtnToggleList", toggleTxt)
	UI.SetButtonStyle(THN.WIN_NAME .. "BtnToggleList", THN.Settings.Expanded and "primary" or "default")

	UI.SetButtonText(THN.WIN_NAME .. "BtnLock", THN.Settings.Locked and "解除" or "固定")
	UI.SetButtonStyle(THN.WIN_NAME .. "BtnLock", THN.Settings.Locked and "primary" or "default")

	-- 2. Route Select & Dig Button
	local cand = THN.RouteCandidates[THN.SelectedRouteIdx]
	local routeTxt = "推奨ルート: 最寄りルーン未登録 ([ルーン読込]を実行)"
	if not sel then
		routeTxt = "推奨ルート: 宝の地図を選択してください"
	elseif not sel.x or not sel.y then
		routeTxt = "推奨ルート: [地図表示]で一度地図を開くと座標を取得します"
	elseif cand then
		routeTxt = string.format("推奨%d/%d: %s ➔ %s %dm",
			THN.SelectedRouteIdx, #THN.RouteCandidates, cand.summary, cand.dir, cand.dist)
	end
	if UI.FitTextToWidth then
		routeTxt = UI.FitTextToWidth(routeTxt, nil, 0.74, 464)
	end
	UI.SetButtonText(THN.WIN_NAME .. "BtnRouteSelect", routeTxt)

	local pl = WindowData and WindowData.PlayerLocation
	local nearDig = false
	if sel and not sel.completed and sel.x and sel.y and pl and THN.NormalizeServerFacet(pl.facet) == THN.NormalizeServerFacet(sel.facet) then
		local _, d = THN.ComputeDirection(pl.x, pl.y, sel.x, sel.y)
		nearDig = (d <= THN.DIG_RANGE_DIST)
	end
	UI.SetButtonText(THN.WIN_NAME .. "BtnDig", nearDig and "★掘る!" or "⛏ 掘る")
	UI.SetButtonStyle(THN.WIN_NAME .. "BtnDig", nearDig and "success" or "primary")

	local hasHome = (THN.Settings.HomeRune and THN.Settings.HomeRune.bookId) ~= nil
	UI.SetButtonStyle(THN.WIN_NAME .. "BtnHomeR", hasHome and "primary" or "default")

	-- 3. Expanded Mode Facet Pills, Toolbar, 6-Row Pool & Scrollbar
	if THN.Settings.Expanded then
		for _, ft in ipairs(THN.FACET_TABS) do
			local bName = THN.WIN_NAME .. "TabFacet_" .. ft.key
			local c = counts[ft.key] or 0
			local pillTxt = string.format("%s(%d)", ft.label, c)
			if UI.FitTextToWidth then
				pillTxt = UI.FitTextToWidth(pillTxt, nil, 0.70, ft.w - 8)
			end
			UI.SetButtonText(bName, pillTxt)
			UI.SetButtonStyle(bName, (THN.Settings.FacetFilter == ft.key) and "primary" or "default")
		end

		UI.SetButtonText(THN.WIN_NAME .. "BtnToggleParchment", THN.Settings.AutoParchment and "羊皮紙:ON" or "羊皮紙:OFF")
		UI.SetButtonStyle(THN.WIN_NAME .. "BtnToggleParchment", THN.Settings.AutoParchment and "primary" or "default")

		UI.SetButtonText(THN.WIN_NAME .. "BtnToggleMarkers", THN.Settings.ShowGroundMarker and "地面印:ON" or "地面印:OFF")
		UI.SetButtonStyle(THN.WIN_NAME .. "BtnToggleMarkers", THN.Settings.ShowGroundMarker and "success" or "default")

		local card = THN.WIN_NAME .. "ListCard"
		if DoesWindowNameExist(card .. "EmptyLbl") then
			WindowSetShowing(card .. "EmptyLbl", totalFiltered == 0)
		end

		local startIdx = (THN.CurrentPage - 1) * THN.ROWS_PER_PAGE + 1
		for slot = 1, THN.ROWS_PER_PAGE do
			local rBase = THN.RowPool[slot]
			local dataIdx = startIdx + slot - 1
			local entry = THN.FilteredCache[dataIdx]
			if rBase and DoesWindowNameExist(rBase) then
				if entry then
					WindowSetShowing(rBase, true)
					local isSel = (entry.uid == THN.SelectedUid)
					local rowTxt = THN.BuildEntryDisplayText(entry, dataIdx, isSel)
					if UI.FitTextToWidth then
						rowTxt = UI.FitTextToWidth(rowTxt, nil, 0.75, 372)
					end
					UI.SetButtonText(rBase .. "BtnSelect", rowTxt)
					UI.SetButtonStyle(rBase .. "BtnSelect", isSel and "primary" or "ghost")
				else
					WindowSetShowing(rBase, false)
				end
			end
		end

		-- Step Scrollbar Thumb Position & Height
		if DoesWindowNameExist(card .. "SbThumb") then
			local trackH = 142
			local thumbH = math.max(22, math.floor(trackH / totalPages + 0.5))
			local maxOff = math.max(0, trackH - thumbH)
			local offY   = (totalPages > 1) and math.floor(((THN.CurrentPage - 1) / (totalPages - 1)) * maxOff + 0.5) or 0
			WindowSetDimensions(card .. "SbThumb", 10, thumbH)
			UI.Anchor(card .. "SbThumb", "topleft", card, "topleft", 544, 30 + offY)
		end

		local footerMsg = string.format("%s (RB:%d)", tostring(THN.StatusText or "待機中"), #THN.ScannedRunes)
		if UI.FitTextToWidth then
			footerMsg = UI.FitTextToWidth(footerMsg, nil, 0.72, 152)
		end
		UI.SetText(THN.WIN_NAME .. "LblFooterStatus", footerMsg)

		local pageMsg = string.format("%d / %d頁 (%d枚)", THN.CurrentPage, totalPages, totalFiltered)
		if UI.FitTextToWidth then
			pageMsg = UI.FitTextToWidth(pageMsg, nil, 0.72, 132)
		end
		UI.SetText(THN.WIN_NAME .. "LblPageInfo", pageMsg)
	end
end

function THN.StepPage(delta)
	local totalPages = math.max(1, math.ceil(#THN.FilteredCache / THN.ROWS_PER_PAGE))
	THN.CurrentPage = math.max(1, math.min(totalPages, THN.CurrentPage + (tonumber(delta) or 0)))
	THN.RefreshUI()
end

function THN.SelectNextEntry(step)
	if #THN.FilteredCache == 0 then
		THN.RebuildFilteredList()
	end
	local list = (#THN.FilteredCache > 0) and THN.FilteredCache or THN.MapEntries
	if #list == 0 then return end
	local curIdx = 1
	for i, e in ipairs(list) do
		if e.uid == THN.SelectedUid then
			curIdx = i
			break
		end
	end
	local nextIdx = ((curIdx - 1 + (step or 1)) % #list) + 1
	THN.SelectEntry(list[nextIdx], false)
end

function THN.SelectEntry(entry, fromListClick)
	if not entry then return end
	THN.SelectedUid = entry.uid
	THN.SelectedRouteIdx = 1
	THN.RecomputeRouteCandidates()
	THN.CenterWorldMapOnEntry(entry, fromListClick and THN.Settings.AutoParchment)
	THN.RefreshUI()
	THN.RefreshOpenContainers()
end

function THN.GetRowEntry(slotIdx)
	local startIdx = (THN.CurrentPage - 1) * THN.ROWS_PER_PAGE + 1
	return THN.FilteredCache[startIdx + slotIdx - 1]
end

function THN.OnRowSelectClicked(slotIdx)
	local entry = THN.GetRowEntry(slotIdx)
	if entry then
		THN.SelectEntry(entry, true)
	end
end

function THN.OnRowMapClicked(slotIdx)
	local entry = THN.GetRowEntry(slotIdx)
	if entry then
		THN.SelectedUid = entry.uid
		THN.RecomputeRouteCandidates()
		THN.CenterWorldMapOnEntry(entry, true)
		THN.RefreshUI()
	end
end

function THN.OnRowDigClicked(slotIdx)
	local entry = THN.GetRowEntry(slotIdx)
	if entry then
		THN.SelectedUid = entry.uid
		THN.RecomputeRouteCandidates()
		THN.ExecuteDig(entry)
	end
end

function THN.OnRowDeleteClicked(slotIdx)
	local entry = THN.GetRowEntry(slotIdx)
	if not entry then return end
	for i = #THN.MapEntries, 1, -1 do
		if THN.MapEntries[i].uid == entry.uid then
			if entry.itemId and entry.itemId > 0 then
				THN.MapByItemId[entry.itemId] = nil
			end
			table.remove(THN.MapEntries, i)
			break
		end
	end
	if THN.SelectedUid == entry.uid then
		THN.SelectedUid = THN.MapEntries[1] and THN.MapEntries[1].uid or nil
	end
	THN.RecomputeRouteCandidates()
	THN.SavePersistentData()
	THN.RefreshUI()
	THN.RefreshOpenContainers()
end

function THN.PurgeCompletedMaps()
	local removed = 0
	for i = #THN.MapEntries, 1, -1 do
		local e = THN.MapEntries[i]
		if e.completed then
			if e.itemId and e.itemId > 0 then
				THN.MapByItemId[e.itemId] = nil
			end
			table.remove(THN.MapEntries, i)
			removed = removed + 1
		end
	end
	if not THN.GetSelectedEntry() then
		THN.SelectedUid = THN.MapEntries[1] and THN.MapEntries[1].uid or nil
	end
	THN.RecomputeRouteCandidates()
	THN.SavePersistentData()
	THN.StatusText = string.format("完了地図を%d枚整理しました", removed)
	THN.RefreshUI()
	THN.RefreshOpenContainers()
end

----------------------------------------------------------------
-- 14. Settings Sub-Window (TreasureHuntNaviSettingsWindow)
----------------------------------------------------------------
function THN.BuildSettingsWindow()
	local UI = Artemis.UI
	if not UI then return end
	if DoesWindowNameExist(THN.SET_WIN_NAME) and THN.SetControlsBuilt then
		return
	end

	UI.CreateWindow(THN.SET_WIN_NAME, {
		width   = THN.SET_W,
		height  = THN.SET_H,
		x       = 360,
		y       = 160,
		movable = true,
		savePos = true,
		layer   = "popup",
		accent  = { r = 245, g = 195, b = 65, a = 1.0 },
		visible = false,
	})

	UI.CreateLabel(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "Title", {
		text      = "◆ トレハンナビ 詳細設定",
		x         = 12,
		y         = 7,
		width     = 340,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = { r = 255, g = 220, b = 95 },
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnCloseTop", {
		text      = "×",
		x         = 466,
		y         = 5,
		width     = 24,
		height    = 22,
		fontScale = 0.78,
		style     = "danger",
		onClick   = function() WindowSetShowing(THN.SET_WIN_NAME, false) end,
	})

	-- Section 1: 9 Teleport Device Toggles (3x3 Grid: x = 12, 174, 336, w = 152, h = 24)
	UI.CreateLabel(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "Sec1Lbl", {
		text      = "① 経路探索に含める転送設備（9種別 ON/OFF）",
		x         = 12,
		y         = 36,
		width     = 460,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 165, g = 215, b = 255 },
	})

	for idx, dg in ipairs(THN.DEVICE_GROUPS) do
		local col = (idx - 1) % 3
		local row = math.floor((idx - 1) / 3)
		local bx = 12 + col * 162
		local by = 60 + row * 28
		local dKey = dg.key
		UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnDev_" .. dKey, {
			text      = "✓ " .. dg.label,
			x         = bx,
			y         = by,
			width     = 152,
			height    = 24,
			fontScale = 0.73,
			style     = "primary",
			onClick   = function()
				THN.Settings.Devices[dKey] = not (THN.Settings.Devices[dKey] ~= false)
				THN.RecomputeRouteCandidates()
				THN.SaveAllSettings()
				THN.RefreshSettingsUI()
				THN.RefreshUI()
			end,
		})
	end

	UI.CreateDivider(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "Div1", {
		x      = 12,
		y      = 152,
		width  = THN.SET_W - 24,
		height = 1,
	})

	-- Section 2: Home Rune & Recall Mode & Bag Highlight
	UI.CreateLabel(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "Sec2Lbl", {
		text      = "② 帰還ルーン（Home Rune）＆ リコール優先方式",
		x         = 12,
		y         = 160,
		width     = 460,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 165, g = 215, b = 255 },
	})

	UI.CreateLabel(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "LblHomeRune", {
		text      = "現在: 未設定",
		x         = 12,
		y         = 186,
		width     = 302,
		height    = 22,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 235, g = 240, b = 248 },
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnPickHome", {
		text      = "ルーン選択",
		x         = 320,
		y         = 183,
		width     = 104,
		height    = 24,
		fontScale = 0.74,
		style     = "primary",
		tooltip   = "読み込み済みのルーン一覧から帰還用ルーンを選択します。",
		onClick   = function() THN.OpenHomeRunePickerMenu() end,
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnClearHome", {
		text      = "解除",
		x         = 430,
		y         = 183,
		width     = 58,
		height    = 24,
		fontScale = 0.74,
		style     = "default",
		onClick   = function()
			THN.Settings.HomeRune = nil
			THN.SaveAllSettings()
			THN.RefreshSettingsUI()
			THN.RefreshUI()
		end,
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnPreferCharge", {
		text      = "RBチャージ優先",
		x         = 12,
		y         = 214,
		width     = 152,
		height    = 24,
		fontScale = 0.73,
		style     = "primary",
		onClick   = function()
			THN.Settings.PreferCharge = true
			THN.SaveAllSettings()
			THN.RefreshSettingsUI()
		end,
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnPreferSpell", {
		text      = "呪文リコール優先",
		x         = 174,
		y         = 214,
		width     = 152,
		height    = 24,
		fontScale = 0.73,
		style     = "default",
		onClick   = function()
			THN.Settings.PreferCharge = false
			THN.SaveAllSettings()
			THN.RefreshSettingsUI()
		end,
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnSlotColor", {
		text      = "鞄の色強調: ON",
		x         = 336,
		y         = 214,
		width     = 152,
		height    = 24,
		fontScale = 0.73,
		style     = "success",
		onClick   = function()
			THN.Settings.SlotHighlight = not THN.Settings.SlotHighlight
			THN.SaveAllSettings()
			THN.RefreshSettingsUI()
			THN.RefreshOpenContainers()
		end,
	})

	UI.CreateDivider(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "Div2", {
		x      = 12,
		y      = 248,
		width  = THN.SET_W - 24,
		height = 1,
	})

	-- Section 3: 3-Category Ground Markers & Database Maintenance
	UI.CreateLabel(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "Sec3Lbl", {
		text      = "③ 地面タイルマーカー種別 ＆ データ整理",
		x         = 12,
		y         = 256,
		width     = 460,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 165, g = 215, b = 255 },
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnCatThunt", {
		text      = "✓ 宝の地図印",
		x         = 12,
		y         = 280,
		width     = 152,
		height    = 24,
		fontScale = 0.73,
		style     = "primary",
		onClick   = function()
			THN.Settings.CatThunt = not THN.Settings.CatThunt
			THN.SaveAllSettings()
			THN.RefreshSettingsUI()
		end,
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnCatNest", {
		text      = "✓ 竜の巣印",
		x         = 174,
		y         = 280,
		width     = 152,
		height    = 24,
		fontScale = 0.73,
		style     = "primary",
		onClick   = function()
			THN.Settings.CatNest = not THN.Settings.CatNest
			THN.SaveAllSettings()
			THN.RefreshSettingsUI()
		end,
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnCatFish", {
		text      = "✓ SOS・釣り印",
		x         = 336,
		y         = 280,
		width     = 152,
		height    = 24,
		fontScale = 0.73,
		style     = "primary",
		onClick   = function()
			THN.Settings.CatFish = not THN.Settings.CatFish
			THN.SaveAllSettings()
			THN.RefreshSettingsUI()
		end,
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnWorldPins", {
		text      = "✓ マップ候補ピン",
		x         = 12,
		y         = 310,
		width     = 152,
		height    = 24,
		fontScale = 0.73,
		style     = "primary",
		onClick   = function()
			THN.Settings.WorldRoutePins = not THN.Settings.WorldRoutePins
			THN.SaveAllSettings()
			THN.RefreshSettingsUI()
		end,
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnClearRunes", {
		text      = "登録ルーン消去",
		x         = 174,
		y         = 310,
		width     = 152,
		height    = 24,
		fontScale = 0.73,
		style     = "danger",
		onClick   = function()
			THN.ScannedRunes = {}
			THN.RecomputeRouteCandidates()
			THN.SavePersistentData()
			THN.StatusText = "登録ルーンを全消去しました"
			THN.RefreshSettingsUI()
			THN.RefreshUI()
		end,
	})

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnClearAllMaps", {
		text      = "地図一覧全消去",
		x         = 336,
		y         = 310,
		width     = 152,
		height    = 24,
		fontScale = 0.73,
		style     = "danger",
		onClick   = function()
			THN.MapEntries  = {}
			THN.MapByItemId = {}
			THN.SelectedUid = nil
			THN.RecomputeRouteCandidates()
			THN.SavePersistentData()
			THN.StatusText = "地図一覧を全消去しました"
			THN.RefreshSettingsUI()
			THN.RefreshUI()
			THN.RefreshOpenContainers()
		end,
	})

	UI.CreateDivider(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "Div3", {
		x      = 12,
		y      = 344,
		width  = THN.SET_W - 24,
		height = 1,
	})

	-- Section 4: Window Scale (70% .. 140%) — 7 buttons: 12 + (i-1)*68, w=64
	UI.CreateLabel(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "Sec4Lbl", {
		text      = "④ ナビウィンドウ表示倍率 (70% 〜 140%)",
		x         = 12,
		y         = 352,
		width     = 460,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 165, g = 215, b = 255 },
	})

	for idx, sc in ipairs(THN.SCALE_CHOICES) do
		local pct = math.floor(sc * 100 + 0.5)
		local bx = 12 + (idx - 1) * 68
		UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnScale_" .. pct, {
			text      = tostring(pct) .. "%",
			x         = bx,
			y         = 376,
			width     = 64,
			height    = 24,
			fontScale = 0.73,
			style     = "default",
			onClick   = function()
				THN.Settings.Scale = sc
				THN.SaveAllSettings()
				THN.ApplyScale()
				THN.RefreshSettingsUI()
				THN.RefreshUI()
			end,
		})
	end

	UI.CreateButton(THN.SET_WIN_NAME, THN.SET_WIN_NAME .. "BtnSetDone", {
		text      = "設定を閉じる",
		x         = 180,
		y         = 410,
		width     = 140,
		height    = 26,
		fontScale = 0.78,
		style     = "primary",
		onClick   = function() WindowSetShowing(THN.SET_WIN_NAME, false) end,
	})

	THN.SetControlsBuilt = true
	THN.ApplyScale()
	THN.RefreshSettingsUI()
end

function THN.OpenHomeRunePickerMenu()
	if #THN.ScannedRunes == 0 then
		THN.StatusText = "先に[ルーン読込]またはRBを開いてください"
		THN.RefreshUI()
		return
	end
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	if ContextMenu.CleanUp then ContextMenu.CleanUp() end

	local limit = math.min(48, #THN.ScannedRunes)
	for i = 1, limit do
		local r = THN.ScannedRunes[i]
		local fShort = THN.GetFacetShort(r.facet, r.x, r.y)
		local lbl = string.format("%s #%d: %s [%s]", tostring(r.bookName or "RB"), tonumber(r.slot) or 1, tostring(r.name or ""), fShort)
		ContextMenu.CreateLuaContextMenuItemWithString(W(lbl), 0, THN.CTX_HOME_PICK_BASE + i, 0, false)
	end
	ContextMenu.ActivateLuaContextMenu(THN.OnContextMenuSelection)
end

function THN.RefreshSettingsUI()
	local UI = Artemis.UI
	if not UI or not DoesWindowNameExist(THN.SET_WIN_NAME) or not THN.SetControlsBuilt then
		return
	end

	for _, dg in ipairs(THN.DEVICE_GROUPS) do
		local on = (THN.Settings.Devices[dg.key] ~= false)
		local bName = THN.SET_WIN_NAME .. "BtnDev_" .. dg.key
		UI.SetButtonText(bName, (on and "✓ " or "○ ") .. dg.label)
		UI.SetButtonStyle(bName, on and "primary" or "default")
	end

	local hr = THN.Settings.HomeRune
	local hrTxt = hr and ("現在: " .. tostring(hr.name or "帰還ルーン")) or "現在: 未設定（[ルーン選択]で指定）"
	if UI.FitTextToWidth then
		hrTxt = UI.FitTextToWidth(hrTxt, nil, 0.74, 296)
	end
	UI.SetText(THN.SET_WIN_NAME .. "LblHomeRune", hrTxt)

	UI.SetButtonStyle(THN.SET_WIN_NAME .. "BtnPreferCharge", THN.Settings.PreferCharge and "primary" or "default")
	UI.SetButtonStyle(THN.SET_WIN_NAME .. "BtnPreferSpell", (not THN.Settings.PreferCharge) and "primary" or "default")

	UI.SetButtonText(THN.SET_WIN_NAME .. "BtnSlotColor", THN.Settings.SlotHighlight and "鞄の色強調: ON" or "鞄の色強調: OFF")
	UI.SetButtonStyle(THN.SET_WIN_NAME .. "BtnSlotColor", THN.Settings.SlotHighlight and "success" or "default")

	UI.SetButtonText(THN.SET_WIN_NAME .. "BtnCatThunt", (THN.Settings.CatThunt and "✓ " or "○ ") .. "宝の地図印")
	UI.SetButtonStyle(THN.SET_WIN_NAME .. "BtnCatThunt", THN.Settings.CatThunt and "primary" or "default")

	UI.SetButtonText(THN.SET_WIN_NAME .. "BtnCatNest", (THN.Settings.CatNest and "✓ " or "○ ") .. "竜の巣印")
	UI.SetButtonStyle(THN.SET_WIN_NAME .. "BtnCatNest", THN.Settings.CatNest and "primary" or "default")

	UI.SetButtonText(THN.SET_WIN_NAME .. "BtnCatFish", (THN.Settings.CatFish and "✓ " or "○ ") .. "SOS・釣り印")
	UI.SetButtonStyle(THN.SET_WIN_NAME .. "BtnCatFish", THN.Settings.CatFish and "primary" or "default")

	UI.SetButtonText(THN.SET_WIN_NAME .. "BtnWorldPins", (THN.Settings.WorldRoutePins and "✓ " or "○ ") .. "マップ候補ピン")
	UI.SetButtonStyle(THN.SET_WIN_NAME .. "BtnWorldPins", THN.Settings.WorldRoutePins and "primary" or "default")

	local curPct = math.floor((THN.Settings.Scale or 1.0) * 100 + 0.5)
	for _, sc in ipairs(THN.SCALE_CHOICES) do
		local pct = math.floor(sc * 100 + 0.5)
		UI.SetButtonStyle(THN.SET_WIN_NAME .. "BtnScale_" .. pct, (math.abs(curPct - pct) <= 2) and "primary" or "default")
	end
end

function THN.OpenSettingsWindow()
	THN.BuildSettingsWindow()
	if DoesWindowNameExist(THN.SET_WIN_NAME) then
		WindowSetShowing(THN.SET_WIN_NAME, true)
		THN.RefreshSettingsUI()
	end
end

----------------------------------------------------------------
-- 15. Public Lifecycle & Window Controls
----------------------------------------------------------------
function THN.SetEnabled(flag)
	THN.Settings.Enabled = (flag == true)
	THN.SaveAllSettings()
	THN.SyncHotbarHighlights()
	THN.RefreshUI()
	THN.RefreshOpenContainers()
end

function THN.SetExpanded(flag)
	THN.Settings.Expanded = (flag == true)
	THN.SaveAllSettings()
	THN.ApplyExpandedLayout()
	THN.RefreshUI()
end

function THN.ShowWindow()
	THN.BuildWindow()
	if DoesWindowNameExist(THN.WIN_NAME) then
		THN.Settings.WindowOpen = true
		WindowSetShowing(THN.WIN_NAME, true)
		THN.SaveAllSettings()
		THN.ApplyScale()
		THN.ApplyExpandedLayout()
		THN.RefreshUI()
		THN.SyncHotbarHighlights()
	end
end

function THN.HideWindow()
	THN.Settings.WindowOpen = false
	if DoesWindowNameExist(THN.WIN_NAME) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			pcall(Artemis.UI.SaveWindowPos, THN.WIN_NAME)
		end
		WindowSetShowing(THN.WIN_NAME, false)
	end
	THN.SaveAllSettings()
	THN.SyncHotbarHighlights()
end

function THN.ToggleWindow()
	if DoesWindowNameExist(THN.WIN_NAME) and WindowGetShowing(THN.WIN_NAME) then
		THN.HideWindow()
	else
		THN.ShowWindow()
	end
end

function THN.SyncHotbarHighlights()
	if not HotbarSystem or not HotbarSystem.SpecialActions then return end
	local slots = HotbarSystem.SpecialActions[THN.ACTION_ID]
	if type(slots) ~= "table" then return end
	local winVisible = DoesWindowNameExist(THN.WIN_NAME) and WindowGetShowing(THN.WIN_NAME)
	local active = THN.Settings.Enabled and winVisible
	for element, _ in pairs(slots) do
		if element and DoesWindowNameExist(element) then
			if DoesWindowNameExist(element .. "Alert") then
				WindowSetShowing(element .. "Alert", active == true)
			end
			if HotbarSystem.SetSlotFilter then
				if active then
					HotbarSystem.SetSlotFilter(element, "thn_active", true, { priority = 14, r = 245, g = 195, b = 55, alpha = 0.22 })
				else
					HotbarSystem.SetSlotFilter(element, "thn_active", false)
				end
			end
		end
	end
end

function THN.RegisterSettingsSchema()
	if not (Artemis and Artemis.Settings and Artemis.Settings.RegisterModule) then
		return
	end
	Artemis.Settings.RegisterModule("TreasureHuntNavi", {
		title = "トレハンナビ (宝の地図 / 巣 / SOS)",
		order = 28,
	}, {
		{
			key       = "Enabled",
			label     = "① トレハンナビ機能を有効にする",
			shortDesc = "経路案内・地面マーカー・鞄内地図ハイライトの全体ON/OFF",
			desc      = "ONにすると宝の地図・ドラゴンの巣・SOSの座標解析、ルーンブック/転送台からの最短経路案内、地面マーカー描画を行います。",
			type      = "boolean",
			default   = true,
			onChange  = function(val) THN.SetEnabled(val == true) end,
		},
		{
			key       = "SlotHighlight",
			label     = "② バッグ内の宝の地図スロット色強調",
			shortDesc = "未完了=金枠・到着圏内=エメラルド・発掘済=グレー表示",
			desc      = "コンテナ内の宝の地図・SOSを状態別にハイライト表示し、レベルバッジ（Lv1〜Lv5/巣/済）を重ねて視認性を高めます。",
			type      = "boolean",
			default   = true,
			onChange  = function(val)
				THN.Settings.SlotHighlight = (val == true)
				THN.SaveAllSettings()
				THN.RefreshOpenContainers()
			end,
		},
		{
			key       = "ShowGroundMarker",
			label     = "③ フィールド上の地面タイルマーカー表示",
			shortDesc = "宝地点ビーコンおよび探索ステップマーカーをクリックスルー表示",
			desc      = "目的地周辺の地面にクリックスルー（操作非干渉）のアイソメトリック・タイルマーカーと距離バッジを表示します。",
			type      = "boolean",
			default   = true,
			onChange  = function(val)
				THN.Settings.ShowGroundMarker = (val == true)
				THN.SaveAllSettings()
				THN.RefreshUI()
			end,
		},
	})
end

function THN.Initialize()
	if THN.Initialized then return end
	THN.Initialized = true

	THN.LoadAllSettingsAndData()
	THN.RegisterSettingsSchema()
	THN.RegisterActionData()

	-- Create XML helper windows safely
	for _, xWin in ipairs({ THN.EVENT_WIN, THN.PROBE_WIN, THN.OVERLAY_WIN, THN.GROUND_FX_WIN }) do
		if not DoesWindowNameExist(xWin) then
			pcall(CreateWindow, xWin, true)
		end
	end
	if DoesWindowNameExist(THN.GROUND_FX_WIN) then
		WindowSetShowing(THN.GROUND_FX_WIN, false)
	end
	if DoesWindowNameExist(THN.EVENT_WIN) then
		if SystemData and SystemData.Events then
			if SystemData.Events.TEXT_ARRIVED then
				WindowRegisterEventHandler(THN.EVENT_WIN, SystemData.Events.TEXT_ARRIVED, "TreasureHuntNavi.OnTextArrived")
			end
			if SystemData.Events.TARGET_CURSOR then
				WindowRegisterEventHandler(THN.EVENT_WIN, SystemData.Events.TARGET_CURSOR, "TreasureHuntNavi.OnTargetCursor")
			end
		end
	end

	THN.RecomputeRouteCandidates()
	if THN.Settings.WindowOpen then
		THN.ShowWindow()
	end
end

function THN.OnCharacterSettingsReady()
	THN.LoadAllSettingsAndData()
	THN.RecomputeRouteCandidates()
	if THN.Settings.WindowOpen then
		THN.ShowWindow()
	elseif DoesWindowNameExist(THN.WIN_NAME) then
		WindowSetShowing(THN.WIN_NAME, false)
	end
	THN.SyncHotbarHighlights()
end

function THN.Update(dt)
	dt = tonumber(dt) or 0.016
	if not THN.Initialized then return end

	-- 1. Step async Runebook/Atlas scanner
	THN.StepBookScan(dt)

	-- 2. Expire pending travel / dig target cursor timers
	if THN.PendingTravel then
		THN.PendingTravel.expireAt = (THN.PendingTravel.expireAt or 0) - dt
		if THN.PendingTravel.expireAt <= 0 then
			THN.PendingTravel = nil
		end
	end
	if THN.PendingDigExpire and THN.PendingDigExpire > 0 then
		THN.PendingDigExpire = THN.PendingDigExpire - dt
		if THN.PendingDigExpire <= 0 then
			THN.PendingDigMapId = nil
		end
	end

	-- 3. Process delayed post-dig / post-locker checks
	if #THN.PendingDigChecks > 0 then
		for i = #THN.PendingDigChecks, 1, -1 do
			local chk = THN.PendingDigChecks[i]
			chk.delay = (chk.delay or 0) - dt
			if chk.delay <= 0 then
				table.remove(THN.PendingDigChecks, i)
				if chk.itemId == -1 then
					THN.ScanBagsForMaps(true)
				elseif chk.itemId and chk.itemId > 0 then
					local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[chk.itemId]
					local ot = oInfo and tonumber(oInfo.objectType) or 5356
					THN.InspectAndUpsertMapItem(chk.itemId, ot, 0)
					THN.RefreshUI()
					THN.RefreshOpenContainers()
				end
			end
		end
	end

	-- 4. Update isometric ground markers & beacon (~30Hz smooth projection)
	THN.UpdateCameraProbeAndMarkers(dt)

	-- 5. Periodic distance label refresh (~2Hz when HUD is visible)
	THN.FastAccum = (THN.FastAccum or 0) + dt
	if THN.FastAccum >= 0.50 then
		THN.FastAccum = 0
		if DoesWindowNameExist(THN.WIN_NAME) and WindowGetShowing(THN.WIN_NAME) then
			THN.RefreshUI()
		end
		THN.SyncHotbarHighlights()
	end
end

function THN.Shutdown()
	if DoesWindowNameExist(THN.WIN_NAME) and Artemis.UI and Artemis.UI.SaveWindowPos then
		pcall(Artemis.UI.SaveWindowPos, THN.WIN_NAME)
	end
	if THN.ProbeAttachedId and DoesWindowNameExist(THN.PROBE_WIN) and DetachWindowFromWorldObject then
		pcall(DetachWindowFromWorldObject, THN.ProbeAttachedId, THN.PROBE_WIN)
		THN.ProbeAttachedId = nil
	end
	THN.SaveAllSettings()
	THN.SavePersistentData()
end
