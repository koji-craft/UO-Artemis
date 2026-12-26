----------------------------------------------------------------
-- Artemis Treasure Hunt Navi (トレハン地図ナビ)
-- File: Modules/TreasureHuntNavi.lua
--
-- Faithful rebuild of Onion's TreasureHunt module styled with the
-- UO_Artemis theme (Artemis.UI), preserving all registered item
-- names, messages, TeleportDB destinations, and menu placements:
-- 1. Draggable Top Window Header Bar + Lock Button on Main Window.
-- 2. Verbatim Onion Menu Row, Status/Home Row, 2-Line Dig Banner,
--    3-Line Nearest Teleport Guide Bar ([Recall][Gate][Journey][Say]),
--    and List Control Bar.
-- 3. Page-Switched 5-Row Map List (zero ScrollWindow/Scrollbar) with
--    [◀ 前頁] [1 / N 頁] [次頁 ▶] + mouse wheel page turn.
-- 4. Verbatim 820x368 Settings Window with 9 Teleport Device toggles
--    and Runebook / Runic Atlas coordinate scanner & manager.
-- 5. Full integration with Artemis.RunebookManager, MapManager,
--    ContainerManager, GenericGumpBridge, HotbarSystem, & ActionsWindow.
----------------------------------------------------------------

Artemis = Artemis or {}
TreasureHuntNavi = {}
Artemis.TreasureHuntNavi = TreasureHuntNavi

local THN = TreasureHuntNavi

local function W(s)
	if Artemis and Artemis.W then
		return Artemis.W(tostring(s or ""))
	end
	return StringToWString(tostring(s or ""))
end

-- Lossless UTF-16 WString -> Normalized UTF-8 Converter (Matches Onion TreasureHunt.WToUTF8)
function THN.WToUTF8(wstr)
	if not wstr then
		return ""
	end
	if type(wstr) == "string" then
		return wstr
	end
	if type(wstr) ~= "wstring" then
		return tostring(wstr)
	end
	if GenericGump and GenericGump.DecodeUtf8WString then
		local okDec, decW = pcall(GenericGump.DecodeUtf8WString, wstr)
		if okDec and decW then
			wstr = decW
		end
	end
	if WindowUtils and WindowUtils.translateMarkup then
		local okClean, cleanW = pcall(WindowUtils.translateMarkup, wstr)
		if okClean and cleanW then
			wstr = cleanW
		end
	end

	local len = wstring and wstring.len and wstring.len(wstr) or 0
	if not len or len <= 0 then
		return ""
	end

	local chars = {}
	for i = 1, len do
		local cp = wstring.byte(wstr, i)
		if cp and cp > 0 then
			if cp >= 0xFF10 and cp <= 0xFF19 then
				cp = cp - 0xFF10 + 0x30
			elseif cp >= 0xFF21 and cp <= 0xFF3A then
				cp = cp - 0xFF21 + 0x41
			elseif cp >= 0xFF41 and cp <= 0xFF5A then
				cp = cp - 0xFF41 + 0x61
			elseif cp == 0xFF0C or cp == 0x3001 or cp == 0x30FB then
				cp = 0x2C
			elseif cp == 0xFF08 then
				cp = 0x28
			elseif cp == 0xFF09 then
				cp = 0x29
			elseif cp == 0xFF1A then
				cp = 0x3A
			elseif cp == 0x00B0 or cp == 0x00BA or cp == 0x309C or cp == 0x2218 then
				cp = 0x6F
			elseif cp == 0x2032 or cp == 0x2019 or cp == 0x2018 or cp == 0x00B4 or cp == 0xFF07 then
				cp = 0x27
			elseif cp == 0x3000 then
				cp = 0x20
			end

			if cp < 0x80 then
				chars[#chars + 1] = string.char(cp)
			elseif cp < 0x800 then
				local b1 = 0xC0 + math.floor(cp / 64)
				local b2 = 0x80 + (cp % 64)
				chars[#chars + 1] = string.char(b1, b2)
			elseif cp < 0x10000 then
				local b1 = 0xE0 + math.floor(cp / 4096)
				local b2 = 0x80 + (math.floor(cp / 64) % 64)
				local b3 = 0x80 + (cp % 64)
				chars[#chars + 1] = string.char(b1, b2, b3)
			end
		end
	end
	return table.concat(chars)
end

local S = THN.WToUTF8

-- BUG-024: Hoisted to top utilities so all functions (including THN.IsHomeRuneName) share lexical visibility
local function TrimStr(s)
	s = tostring(s or "")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

----------------------------------------------------------------
-- 1. Constants, Action ID & Window Dimensions
----------------------------------------------------------------
THN.ACTION_ID          = 5750
THN.DIG_ACTION_ID      = 5759
THN.ICON_ID            = 890070
THN.MARKER_ICON_ID     = 890040
THN.COMMAND_W          = L"script TreasureHuntNavi.ToggleWindow()"
THN.DIG_COMMAND_W      = L"script TreasureHuntNavi.OnDigButtonClicked()"

THN.WIN_NAME           = "TreasureHuntNaviWindow"
THN.SET_WIN_NAME       = "TreasureHuntNaviSettingsWindow"
THN.EVENT_WIN          = "TreasureHuntNaviEventListener"
THN.DIG_CLICK_WIN      = "TreasureHuntNaviDigClickListener"
THN.PROBE_WIN          = "TreasureHuntNaviPlayerProbe"
THN.OVERLAY_WIN        = "TreasureHuntNaviMarkerOverlay"
THN.GROUND_FX_WIN      = "TreasureHuntNaviGroundEffect"
THN.RUNWAY_WIN         = "TreasureHuntNaviRunwayOverlay"
THN.RUNWAY_PAIRS       = 7
THN.RUNWAY_HIDE_DIST   = 5
THN.RUNWAY_SPREAD_TAN  = 0.21255656 -- tan(12 deg) => 24 deg total forward flare
THN.RUNWAY_COLORS      = {
	green   = { r = 52,  g = 245, b = 154, jp = "ネオン緑", en = "Neon Green" },
	cyan    = { r = 34,  g = 230, b = 255, jp = "ネオン青", en = "Neon Cyan" },
	magenta = { r = 255, g = 77,  b = 255, jp = "ネオン桃", en = "Neon Pink" },
}
THN.RUNWAY_COLOR_ORDER = { "green", "cyan", "magenta" }

THN.WIN_W              = 560
THN.WIN_H              = 430
THN.HEADER_H           = 24
THN.SET_W              = 500
THN.SET_H_COLLAPSED    = 232
THN.SET_H_EXPANDED     = 314
THN.SET_H              = THN.SET_H_COLLAPSED
THN.MIN_SCALE          = 0.60
THN.MAX_SCALE          = 1.00
THN.SettingsLogExpanded = false
THN.FONT_SCALE         = {
	title      = 0.80,
	bannerMain = 0.78,
	section    = 0.76,
	button     = 0.74,
	body       = 0.74,
	sub        = 0.72,
	dense      = 0.70,
	micro      = 0.68,
}
THN.LOG_VISIBLE_ROWS   = 4
THN.MAX_SCAN_LOGS      = 250

THN.ROWS_PER_PAGE      = 10
THN.MAX_SAVED_MAPS     = 120
THN.MAX_SAVED_KNOWN    = 200
THN.MAX_SAVED_RUNES    = 240
THN.MAX_SAVED_MARKERS        = 270
THN.GROUND_MARKER_TTL_SEC    = 180.0
THN.GROUND_MARKER_FADE_SEC   = 10.0
THN.MAX_OVERLAY_POOL   = 256
THN.ARRIVAL_DIST       = 8
THN.DIG_RANGE_DIST     = 4
THN.NEST_RANGE_DIST    = 3

-- Context Menu Return Codes
THN.CTX_TOGGLE_ENABLED   = 57501
THN.CTX_TOGGLE_WINDOW    = 57502
THN.CTX_SCAN_BAGS        = 57503
THN.CTX_SCAN_RUNES       = 57504
THN.CTX_TOGGLE_PARCHMENT = 57505
THN.CTX_TOGGLE_MARKERS   = 57506
THN.CTX_CLEAR_MARKERS    = 57507
THN.CTX_OPEN_SETTINGS    = 57508
THN.CTX_SPAWN_HOTBAR     = 57509
THN.CTX_CLEAR_HOME       = 57510
THN.CTX_HOME_PICK_BASE   = 57600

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

-- BUG-508: Removed 3998 (0x0F9E = Scissors!) which caused dig button to target map with scissors
THN.DIG_TOOL_TYPES = {
	[3897] = true, -- 0x0F39 Shovel
	[3898] = true, -- 0x0F3A Shovel
	[3717] = true, -- 0x0E85 Pickaxe
	[3718] = true, -- 0x0E86 Pickaxe
}

----------------------------------------------------------------
-- 2. Verbatim Facet Names, Device Definitions & TeleportDB
----------------------------------------------------------------
THN.FacetNamesJP = {
	[0] = "フェルッカ",
	[1] = "トランメル",
	[2] = "イルシェナー",
	[3] = "マラス",
	[4] = "徳之諸島",
	[5] = "テルマー",
}

THN.ShortFacetNames = {
	[0] = "Felucca",
	[1] = "Trammel",
	[2] = "Ilshenar",
	[3] = "Malas",
	[4] = "Tokuno",
	[5] = "TerMur",
}

-- Official UO Treasure Map Name TIDs -> Map Level (Verified against LocalizedStrings.uop)
THN.MapNameTids = {
	[1041510] = 1, [1041511] = 2, [1041512] = 3, [1041513] = 4, [1041514] = 5, [1041515] = 6, [1063452] = 7,
	[1041516] = 1, [1041517] = 2, [1041518] = 3, [1041519] = 4, [1041520] = 5, [1041521] = 6, [1063453] = 7,
	[1158975] = 1, [1158976] = 2, [1158977] = 3, [1158978] = 4, [1158979] = 5,
	[1158980] = 1, [1158981] = 2, [1158982] = 3, [1158983] = 4, [1158984] = 5,
	[1159071] = 1, [1159072] = 2, [1159073] = 3, [1159074] = 4, [1159075] = 5,
	[1164830] = 1, [1164831] = 2,
}
-- BUG-025 / BUG-503: Official UO Tattered (Undecoded) Map Name Cliloc TIDs ONLY
-- (Never include facet/attribute TIDs 1041505/1041506/1060851/1115646 that remain after decoding!)
THN.TatteredMapTids = {
	[1041510] = true, [1041511] = true, [1041512] = true, [1041513] = true, [1041514] = true, [1041515] = true, [1063452] = true,
	[1158975] = true, [1158976] = true, [1158977] = true, [1158978] = true, [1158979] = true,
	[1164830] = true,
}
-- BUG-503: Official UO Decoded Map Name Cliloc TIDs (authoritative decoded state when title has no tattered text)
THN.DecodedMapNameTids = {
	[1041516] = true, [1041517] = true, [1041518] = true, [1041519] = true, [1041520] = true, [1041521] = true, [1063453] = true,
	[1158980] = true, [1158981] = true, [1158982] = true, [1158983] = true, [1158984] = true,
	[1159071] = true, [1159072] = true, [1159073] = true, [1159074] = true, [1159075] = true,
	[1164831] = true,
}
THN.TID_COMPLETED  = 1041507 -- "completed by ~1_val~" ("発掘者: ...")
THN.TID_DECODED_BY = 0       -- Note: 1041506 is "for somewhere in Felucca", NOT decoded-by

THN.FacetTidToId = {
	[1012001] = 0, -- Felucca
	[1041502] = 0, -- for somewhere in Felucca (tmap)
	[1041506] = 0, -- Felucca (tmap facet line)
	[1012000] = 1, -- Trammel
	[1041503] = 1, -- for somewhere in Trammel (tmap)
	[1041505] = 1, -- Trammel (tmap facet line)
	[1012002] = 2, -- Ilshenar
	[1060850] = 2, -- for somewhere in Ilshenar (tmap; BUG-503 fixed from Malas)
	[1060643] = 3, -- Malas
	[1060851] = 3, -- for somewhere in Malas (tmap)
	[1063258] = 4, -- Tokuno Islands
	[1115645] = 4, -- for somewhere in Tokuno (tmap)
	[1112178] = 5, -- Ter Mur
	[1115646] = 5, -- for somewhere in Ter Mur (tmap; BUG-503 fixed from Tokuno)
	[1156280] = 5, -- Ter Mur (Davies' Locker HTML TID)
	[1156262] = 5, -- Valley of Eodon
	[1156281] = 5, -- Valley of Eodon (alt TID)
	[1158985] = 5, -- Eodon (Official Treasure Map facet TID)
}
THN.EodonTids = {
	[1156262] = true,
	[1156281] = true,
	[1158985] = true,
}

-- Verbatim 9 Teleport Device Categories (Matches Onion Settings Window 3x3 Grid)
THN.DeviceOrder = {
	{ key = "moongate",  label = "ムーンゲート",           short = "ムーンゲート" },
	{ key = "crystal",   label = "クリスタルの転送台",     short = "クリスタル台" },
	{ key = "corrupted", label = "背徳のクリスタル転送台", short = "背徳転送台"   },
	{ key = "ankh",      label = "Ankh Of Devotion",       short = "Ankh神殿"     },
	{ key = "moonstone", label = "ムーンストーンクリスタル", short = "ムーンストーン" },
	{ key = "jawbone",   label = "ヘビの顎骨",             short = "ヘビの顎骨"   },
	{ key = "ossuary",   label = "納骨石",                 short = "納骨石"       },
	{ key = "runebook",  label = "ルーンブック",           short = "ルーンブック" },
	{ key = "atlas",     label = "ルニックアトラス",       short = "アトラス"     },
}

THN.DeviceShortNames = {}
for _, d in ipairs(THN.DeviceOrder) do
	THN.DeviceShortNames[d.key] = d.short
end

-- Verbatim Comprehensive Teleport Destinations Database across Facets 0..5 (135 entries)
THN.TeleportDB = {
	-- ============================================================
	-- Facet 1: Trammel (トランメル)
	-- ============================================================
	-- 1. Public Moongates (Trammel)
	{ facet = 1, dev = "moongate", name = "ブリテインMG",       x = 1336, y = 1997 },
	{ facet = 1, dev = "moongate", name = "ニューヘイブンMG",   x = 3450, y = 2677 },
	{ facet = 1, dev = "moongate", name = "ジェロームMG",       x = 1499, y = 3771 },
	{ facet = 1, dev = "moongate", name = "マジンシアMG",       x = 3563, y = 2139 },
	{ facet = 1, dev = "moongate", name = "ミノックMG",         x = 2701, y = 692  },
	{ facet = 1, dev = "moongate", name = "ムーングロウMG",     x = 4467, y = 1283 },
	{ facet = 1, dev = "moongate", name = "スカラブレイMG",     x = 643,  y = 2067 },
	{ facet = 1, dev = "moongate", name = "トリンシックMG",     x = 1828, y = 2948 },
	{ facet = 1, dev = "moongate", name = "ユーMG",             x = 771,  y = 752  },

	-- 2. Crystal Portal (Trammel Banks & Moongates)
	{ facet = 1, dev = "crystal",  name = "ブリテイン銀行",     x = 1434, y = 1699, cmd = "britain mint"     },
	{ facet = 1, dev = "crystal",  name = "バッカニアーズ銀行", x = 2724, y = 2192, cmd = "bucs mint"        },
	{ facet = 1, dev = "crystal",  name = "コーブ銀行",         x = 2238, y = 1195, cmd = "cove mint"        },
	{ facet = 1, dev = "crystal",  name = "デルシア銀行(T2A)",  x = 5274, y = 3991, cmd = "delucia mint"     },
	{ facet = 1, dev = "crystal",  name = "ヘイブン銀行",       x = 3499, y = 2571, cmd = "haven mint"       },
	{ facet = 1, dev = "crystal",  name = "ジェローム銀行",     x = 1417, y = 3821, cmd = "jhelom mint"      },
	{ facet = 1, dev = "crystal",  name = "マジンシア銀行",     x = 3728, y = 2164, cmd = "magincia mint"    },
	{ facet = 1, dev = "crystal",  name = "ミノック銀行",       x = 2504, y = 560,  cmd = "minoc mint"       },
	{ facet = 1, dev = "crystal",  name = "ムーングロウ銀行",   x = 4471, y = 1177, cmd = "moonglow mint"    },
	{ facet = 1, dev = "crystal",  name = "ニュジェルム銀行",   x = 3770, y = 1308, cmd = "nujelm mint"      },
	{ facet = 1, dev = "crystal",  name = "パプア銀行(T2A)",    x = 5675, y = 3144, cmd = "papua mint"       },
	{ facet = 1, dev = "crystal",  name = "サーペンツ銀行",     x = 2895, y = 3479, cmd = "serpent mint"     },
	{ facet = 1, dev = "crystal",  name = "スカラブレイ銀行",   x = 596,  y = 2158, cmd = "skara mint"       },
	{ facet = 1, dev = "crystal",  name = "トリンシック銀行",   x = 1823, y = 2821, cmd = "trinsic mint"     },
	{ facet = 1, dev = "crystal",  name = "ベスパー銀行",       x = 2899, y = 676,  cmd = "vesper mint"      },
	{ facet = 1, dev = "crystal",  name = "ユー銀行",           x = 642,  y = 855,  cmd = "yew mint"         },
	{ facet = 1, dev = "crystal",  name = "ブリテインMG",       x = 1336, y = 1997, cmd = "britain moongate" },
	{ facet = 1, dev = "crystal",  name = "ヘイブンMG",         x = 3450, y = 2677, cmd = "haven moongate"   },
	{ facet = 1, dev = "crystal",  name = "ジェロームMG",       x = 1499, y = 3771, cmd = "jhelom moongate"  },
	{ facet = 1, dev = "crystal",  name = "マジンシアMG",       x = 3563, y = 2139, cmd = "magincia moongate"},
	{ facet = 1, dev = "crystal",  name = "ミノックMG",         x = 2701, y = 692,  cmd = "minoc moongate"   },
	{ facet = 1, dev = "crystal",  name = "ムーングロウMG",     x = 4467, y = 1283, cmd = "moonglow moongate"},
	{ facet = 1, dev = "crystal",  name = "スカラブレイMG",     x = 643,  y = 2067, cmd = "skara moongate"   },
	{ facet = 1, dev = "crystal",  name = "トリンシックMG",     x = 1828, y = 2948, cmd = "trinsic moongate" },
	{ facet = 1, dev = "crystal",  name = "ユーMG",             x = 771,  y = 752,  cmd = "yew moongate"     },

	-- 3. Corrupted Crystal Portal (Trammel Exterior Dungeon Entrances)
	{ facet = 1, dev = "corrupted", name = "ブライトグローブ入口", x = 587,  y = 1638, cmd = "dungeon grove"     },
	{ facet = 1, dev = "corrupted", name = "コブトス入口",         x = 2498, y = 917,  cmd = "dungeon covetous"  },
	{ facet = 1, dev = "corrupted", name = "デシート入口",         x = 4112, y = 430,  cmd = "dungeon deceit"    },
	{ facet = 1, dev = "corrupted", name = "デスパイズ入口",       x = 1299, y = 1077, cmd = "dungeon despise"   },
	{ facet = 1, dev = "corrupted", name = "デスタード入口",       x = 1176, y = 2635, cmd = "dungeon destard"   },
	{ facet = 1, dev = "corrupted", name = "アイス入口",           x = 1995, y = 81,   cmd = "dungeon ice"       },
	{ facet = 1, dev = "corrupted", name = "ファイア入口(T2A)",    x = 5754, y = 2908, cmd = "dungeon fire"      },
	{ facet = 1, dev = "corrupted", name = "ヒスロス入口",         x = 4720, y = 3814, cmd = "dungeon hythloth"  },
	{ facet = 1, dev = "corrupted", name = "オーク洞窟入口",       x = 1010, y = 1428, cmd = "dungeon orc"       },
	{ facet = 1, dev = "corrupted", name = "ペインテッドケイブ",   x = 1710, y = 3006, cmd = "dungeon caves"     },
	{ facet = 1, dev = "corrupted", name = "パロキシズムス(T2A)",  x = 5578, y = 3019, cmd = "dungeon palace"    },
	{ facet = 1, dev = "corrupted", name = "プリズムオブライト",   x = 3785, y = 1101, cmd = "dungeon prism"     },
	{ facet = 1, dev = "corrupted", name = "サンクチュアリ入口",   x = 769,  y = 1645, cmd = "dungeon sanctuary" },
	{ facet = 1, dev = "corrupted", name = "シェイム入口",         x = 512,  y = 1558, cmd = "dungeon shame"     },
	{ facet = 1, dev = "corrupted", name = "ロング入口",           x = 2040, y = 216,  cmd = "dungeon wrong"     },
	{ facet = 1, dev = "corrupted", name = "アンダーワールド入口", x = 4194, y = 3260, cmd = "dungeon underworld"},

	-- 4. Ankh of Devotion (Trammel Virtue Shrines)
	{ facet = 1, dev = "ankh", name = "慈悲の神殿(Compassion)",   x = 1858, y = 875  },
	{ facet = 1, dev = "ankh", name = "誠実の神殿(Honesty)",      x = 4209, y = 563  },
	{ facet = 1, dev = "ankh", name = "名誉の神殿(Honor)",        x = 1727, y = 3528 },
	{ facet = 1, dev = "ankh", name = "謙譲の神殿(Humility)",     x = 4274, y = 3697 },
	{ facet = 1, dev = "ankh", name = "正義の神殿(Justice)",      x = 1301, y = 634  },
	{ facet = 1, dev = "ankh", name = "献身の神殿(Sacrifice)",    x = 3355, y = 290  },
	{ facet = 1, dev = "ankh", name = "霊性の神殿(Spirituality)", x = 1606, y = 2490 },
	{ facet = 1, dev = "ankh", name = "武勇の神殿(Valor)",        x = 2492, y = 3931 },
	{ facet = 1, dev = "ankh", name = "カオスの神殿(Chaos)",      x = 1456, y = 844  },

	-- 7. Ossuary / Bone Stone (Trammel Graveyards)
	{ facet = 1, dev = "ossuary", name = "ブリテイン墓地",   x = 1367, y = 1474 },
	{ facet = 1, dev = "ossuary", name = "ユー墓地",         x = 724,  y = 1119 },
	{ facet = 1, dev = "ossuary", name = "ベスパー墓地",     x = 2749, y = 858  },
	{ facet = 1, dev = "ossuary", name = "ムーングロウ墓地", x = 4543, y = 1318 },
	{ facet = 1, dev = "ossuary", name = "ジェローム墓地",   x = 1284, y = 3733 },
	{ facet = 1, dev = "ossuary", name = "コーブ墓地",       x = 2436, y = 1100 },
	{ facet = 1, dev = "ossuary", name = "ニュジェルム墓地", x = 3527, y = 1141 },

	-- ============================================================
	-- Facet 0: Felucca (フェルッカ)
	-- ============================================================
	-- 1. Public Moongates (Felucca)
	{ facet = 0, dev = "moongate", name = "ブリテインMG(Fel)",     x = 1336, y = 1997 },
	{ facet = 0, dev = "moongate", name = "バッカニアーズMG(Fel)", x = 2711, y = 2234 },
	{ facet = 0, dev = "moongate", name = "ジェロームMG(Fel)",     x = 1499, y = 3771 },
	{ facet = 0, dev = "moongate", name = "マジンシアMG(Fel)",     x = 3563, y = 2139 },
	{ facet = 0, dev = "moongate", name = "ミノックMG(Fel)",       x = 2701, y = 692  },
	{ facet = 0, dev = "moongate", name = "ムーングロウMG(Fel)",   x = 4467, y = 1283 },
	{ facet = 0, dev = "moongate", name = "スカラブレイMG(Fel)",   x = 643,  y = 2067 },
	{ facet = 0, dev = "moongate", name = "トリンシックMG(Fel)",   x = 1828, y = 2948 },
	{ facet = 0, dev = "moongate", name = "ユーMG(Fel)",           x = 771,  y = 752  },

	-- 2. Crystal Portal (Felucca Banks & Moongates)
	{ facet = 0, dev = "crystal",  name = "ブリテイン銀行(Fel)",     x = 1434, y = 1699, cmd = "fel britain mint"     },
	{ facet = 0, dev = "crystal",  name = "バッカニアーズ銀行(Fel)", x = 2724, y = 2192, cmd = "fel bucs mint"        },
	{ facet = 0, dev = "crystal",  name = "コーブ銀行(Fel)",         x = 2238, y = 1195, cmd = "fel cove mint"        },
	{ facet = 0, dev = "crystal",  name = "オクロ銀行(Fel)",         x = 3687, y = 2523, cmd = "fel ocllo mint"       },
	{ facet = 0, dev = "crystal",  name = "ジェローム銀行(Fel)",     x = 1417, y = 3821, cmd = "fel jhelom mint"      },
	{ facet = 0, dev = "crystal",  name = "マジンシア銀行(Fel)",     x = 3728, y = 2164, cmd = "fel magincia mint"    },
	{ facet = 0, dev = "crystal",  name = "ミノック銀行(Fel)",       x = 2504, y = 560,  cmd = "fel minoc mint"       },
	{ facet = 0, dev = "crystal",  name = "ムーングロウ銀行(Fel)",   x = 4471, y = 1177, cmd = "fel moonglow mint"    },
	{ facet = 0, dev = "crystal",  name = "ニュジェルム銀行(Fel)",   x = 3770, y = 1308, cmd = "fel nujelm mint"      },
	{ facet = 0, dev = "crystal",  name = "サーペンツ銀行(Fel)",     x = 2895, y = 3479, cmd = "fel serpent mint"     },
	{ facet = 0, dev = "crystal",  name = "スカラブレイ銀行(Fel)",   x = 596,  y = 2158, cmd = "fel skara mint"       },
	{ facet = 0, dev = "crystal",  name = "トリンシック銀行(Fel)",   x = 1823, y = 2821, cmd = "fel trinsic mint"     },
	{ facet = 0, dev = "crystal",  name = "ベスパー銀行(Fel)",       x = 2899, y = 676,  cmd = "fel vesper mint"      },
	{ facet = 0, dev = "crystal",  name = "ユー銀行(Fel)",           x = 642,  y = 855,  cmd = "fel yew mint"         },
	{ facet = 0, dev = "crystal",  name = "ブリテインMG(Fel)",       x = 1336, y = 1997, cmd = "fel britain moongate" },
	{ facet = 0, dev = "crystal",  name = "バッカニアーズMG(Fel)",   x = 2711, y = 2234, cmd = "fel bucs moongate"    },
	{ facet = 0, dev = "crystal",  name = "ジェロームMG(Fel)",       x = 1499, y = 3771, cmd = "fel jhelom moongate"  },
	{ facet = 0, dev = "crystal",  name = "マジンシアMG(Fel)",       x = 3563, y = 2139, cmd = "fel magincia moongate"},
	{ facet = 0, dev = "crystal",  name = "ミノックMG(Fel)",         x = 2701, y = 692,  cmd = "fel minoc moongate"   },
	{ facet = 0, dev = "crystal",  name = "ムーングロウMG(Fel)",     x = 4467, y = 1283, cmd = "fel moonglow moongate"},
	{ facet = 0, dev = "crystal",  name = "スカラブレイMG(Fel)",     x = 643,  y = 2067, cmd = "fel skara moongate"   },
	{ facet = 0, dev = "crystal",  name = "トリンシックMG(Fel)",     x = 1828, y = 2948, cmd = "fel trinsic moongate" },
	{ facet = 0, dev = "crystal",  name = "ユーMG(Fel)",             x = 771,  y = 752,  cmd = "fel yew moongate"     },

	-- 3. Corrupted Crystal Portal (Felucca Exterior Dungeon Entrances)
	{ facet = 0, dev = "corrupted", name = "ブライトグローブ(Fel)",   x = 587,  y = 1638, cmd = "fel dungeon grove"     },
	{ facet = 0, dev = "corrupted", name = "コブトス入口(Fel)",       x = 2498, y = 917,  cmd = "fel dungeon covetous"  },
	{ facet = 0, dev = "corrupted", name = "デシート入口(Fel)",       x = 4112, y = 430,  cmd = "fel dungeon deceit"    },
	{ facet = 0, dev = "corrupted", name = "デスパイズ入口(Fel)",     x = 1299, y = 1077, cmd = "fel dungeon despise"   },
	{ facet = 0, dev = "corrupted", name = "デスタード入口(Fel)",     x = 1176, y = 2635, cmd = "fel dungeon destard"   },
	{ facet = 0, dev = "corrupted", name = "アイス入口(Fel)",         x = 1995, y = 81,   cmd = "fel dungeon ice"       },
	{ facet = 0, dev = "corrupted", name = "ファイア入口(Fel/T2A)",   x = 5754, y = 2908, cmd = "fel dungeon fire"      },
	{ facet = 0, dev = "corrupted", name = "ヒスロス入口(Fel)",       x = 4720, y = 3814, cmd = "fel dungeon hythloth"  },
	{ facet = 0, dev = "corrupted", name = "オーク洞窟入口(Fel)",     x = 1010, y = 1428, cmd = "fel dungeon orc"       },
	{ facet = 0, dev = "corrupted", name = "ペインテッドケイブ(Fel)", x = 1710, y = 3006, cmd = "fel dungeon caves"     },
	{ facet = 0, dev = "corrupted", name = "プリズム入口(Fel)",       x = 3785, y = 1101, cmd = "fel dungeon prism"     },
	{ facet = 0, dev = "corrupted", name = "サンクチュアリ(Fel)",     x = 769,  y = 1645, cmd = "fel dungeon sanctuary" },
	{ facet = 0, dev = "corrupted", name = "シェイム入口(Fel)",       x = 512,  y = 1558, cmd = "fel dungeon shame"     },
	{ facet = 0, dev = "corrupted", name = "ロング入口(Fel)",         x = 2040, y = 216,  cmd = "fel dungeon wrong"     },

	-- 4. Ankh of Devotion (Felucca Virtue Shrines)
	{ facet = 0, dev = "ankh", name = "慈悲の神殿(Fel)",   x = 1858, y = 875  },
	{ facet = 0, dev = "ankh", name = "誠実の神殿(Fel)",   x = 4209, y = 563  },
	{ facet = 0, dev = "ankh", name = "名誉の神殿(Fel)",   x = 1727, y = 3528 },
	{ facet = 0, dev = "ankh", name = "謙譲の神殿(Fel)",   x = 4274, y = 3697 },
	{ facet = 0, dev = "ankh", name = "正義の神殿(Fel)",   x = 1301, y = 634  },
	{ facet = 0, dev = "ankh", name = "献身の神殿(Fel)",   x = 3355, y = 290  },
	{ facet = 0, dev = "ankh", name = "霊性の神殿(Fel)",   x = 1606, y = 2490 },
	{ facet = 0, dev = "ankh", name = "武勇の神殿(Fel)",   x = 2492, y = 3931 },
	{ facet = 0, dev = "ankh", name = "カオスの神殿(Fel)", x = 1456, y = 844  },

	-- 7. Ossuary / Bone Stone (Felucca Graveyards)
	{ facet = 0, dev = "ossuary", name = "ブリテイン墓地(Fel)",   x = 1367, y = 1474 },
	{ facet = 0, dev = "ossuary", name = "ユー墓地(Fel)",         x = 724,  y = 1119 },
	{ facet = 0, dev = "ossuary", name = "ベスパー墓地(Fel)",     x = 2749, y = 858  },
	{ facet = 0, dev = "ossuary", name = "ムーングロウ墓地(Fel)", x = 4543, y = 1318 },
	{ facet = 0, dev = "ossuary", name = "ジェローム墓地(Fel)",   x = 1284, y = 3733 },
	{ facet = 0, dev = "ossuary", name = "コーブ墓地(Fel)",       x = 2436, y = 1100 },
	{ facet = 0, dev = "ossuary", name = "ニュジェルム墓地(Fel)", x = 3527, y = 1141 },

	-- ============================================================
	-- Facet 2: Ilshenar (イルシェナー)
	-- ============================================================
	-- 1. Public Moongates (Ilshenar)
	{ facet = 2, dev = "moongate", name = "慈悲MG(Compassion)",   x = 1215, y = 467  },
	{ facet = 2, dev = "moongate", name = "誠実MG(Honesty)",      x = 722,  y = 1366 },
	{ facet = 2, dev = "moongate", name = "名誉MG(Honor)",        x = 744,  y = 724  },
	{ facet = 2, dev = "moongate", name = "謙譲MG(Humility)",     x = 281,  y = 1016 },
	{ facet = 2, dev = "moongate", name = "正義MG(Justice)",      x = 987,  y = 1011 },
	{ facet = 2, dev = "moongate", name = "献身MG(Sacrifice)",    x = 1174, y = 1286 },
	{ facet = 2, dev = "moongate", name = "霊性MG(Spirituality)", x = 1532, y = 1340 },
	{ facet = 2, dev = "moongate", name = "武勇MG(Valor)",        x = 528,  y = 216  },
	{ facet = 2, dev = "moongate", name = "カオスMG(Chaos)",      x = 1721, y = 218  },

	-- 2. Crystal Portal (Ilshenar Gypsy Bank & Moongates)
	{ facet = 2, dev = "crystal",  name = "イルシェナー銀行(ジプシー)", x = 1226, y = 553,  cmd = "ilshenar mint"         },
	{ facet = 2, dev = "crystal",  name = "慈悲MG",                     x = 1215, y = 467,  cmd = "compassion moongate"   },
	{ facet = 2, dev = "crystal",  name = "誠実MG",                     x = 722,  y = 1366, cmd = "honesty moongate"      },
	{ facet = 2, dev = "crystal",  name = "名誉MG",                     x = 744,  y = 724,  cmd = "honor moongate"        },
	{ facet = 2, dev = "crystal",  name = "謙譲MG",                     x = 281,  y = 1016, cmd = "humility moongate"     },
	{ facet = 2, dev = "crystal",  name = "正義MG",                     x = 987,  y = 1011, cmd = "justice moongate"      },
	{ facet = 2, dev = "crystal",  name = "献身MG",                     x = 1174, y = 1286, cmd = "sacrifice moongate"    },
	{ facet = 2, dev = "crystal",  name = "霊性MG",                     x = 1532, y = 1340, cmd = "spirituality moongate" },
	{ facet = 2, dev = "crystal",  name = "武勇MG",                     x = 528,  y = 216,  cmd = "valor moongate"        },
	{ facet = 2, dev = "crystal",  name = "カオスMG",                   x = 1721, y = 218,  cmd = "chaos moongate"        },

	-- 4. Ankh of Devotion (Ilshenar Shrines)
	{ facet = 2, dev = "ankh", name = "慈悲の神殿(Ilsh)",   x = 1215, y = 467  },
	{ facet = 2, dev = "ankh", name = "誠実の神殿(Ilsh)",   x = 722,  y = 1366 },
	{ facet = 2, dev = "ankh", name = "名誉の神殿(Ilsh)",   x = 744,  y = 724  },
	{ facet = 2, dev = "ankh", name = "謙譲の神殿(Ilsh)",   x = 281,  y = 1016 },
	{ facet = 2, dev = "ankh", name = "正義の神殿(Ilsh)",   x = 987,  y = 1011 },
	{ facet = 2, dev = "ankh", name = "献身の神殿(Ilsh)",   x = 1174, y = 1286 },
	{ facet = 2, dev = "ankh", name = "霊性の神殿(Ilsh)",   x = 1532, y = 1340 },
	{ facet = 2, dev = "ankh", name = "武勇の神殿(Ilsh)",   x = 528,  y = 216  },
	{ facet = 2, dev = "ankh", name = "カオスの神殿(Ilsh)", x = 1747, y = 236  },

	-- 6. Serpent's Jawbone (ヘビの顎骨: Ilshenar 17 Teleport Destinations)
	{ facet = 2, dev = "jawbone", name = "レイクシャー(Lakeshire)",          x = 1204, y = 1127 },
	{ facet = 2, dev = "jawbone", name = "ラットフォート(The Rat Fort)",     x = 647,  y = 821  },
	{ facet = 2, dev = "jawbone", name = "レグ・ヴォロム(Reg Volom)",        x = 1363, y = 1073 },
	{ facet = 2, dev = "jawbone", name = "ツインオークス酒場(Twin Oaks)",    x = 1558, y = 1048 },
	{ facet = 2, dev = "jawbone", name = "オアシス(The Oasis)",              x = 994,  y = 620  },
	{ facet = 2, dev = "jawbone", name = "ブラッドダンジョン入口(Blood)",    x = 1745, y = 1238 },
	{ facet = 2, dev = "jawbone", name = "サイクロプス入口(Cyclops)",        x = 904,  y = 1361 },
	{ facet = 2, dev = "jawbone", name = "エクソダス入口(Exodus)",           x = 828,  y = 778  },
	{ facet = 2, dev = "jawbone", name = "キリンパッセージ(Ki-Rin)",         x = 351,  y = 1428 },
	{ facet = 2, dev = "jawbone", name = "カーノーの峠(Pass of Karnaugh)",   x = 1061, y = 309  },
	{ facet = 2, dev = "jawbone", name = "ラットケイブ(The Rat Cave)",       x = 639,  y = 814  },
	{ facet = 2, dev = "jawbone", name = "テロート・スキタス(Terort Skitas)", x = 549, y = 455  },
	{ facet = 2, dev = "jawbone", name = "ツイステッドウィールド(Twisted)",  x = 1450, y = 1471 },
	{ facet = 2, dev = "jawbone", name = "ウィスプダンジョン入口(Wisp)",     x = 652,  y = 1300 },
	{ facet = 2, dev = "jawbone", name = "グウェノの記念碑(Gwenno's)",       x = 752,  y = 494  },
	{ facet = 2, dev = "jawbone", name = "砂漠のジプシーキャンプ(Gypsy)",    x = 1608, y = 547  },
	{ facet = 2, dev = "jawbone", name = "ロックダンジョン入口(Rock)",       x = 1788, y = 570  },

	-- ============================================================
	-- Facet 3: Malas (マラス)
	-- ============================================================
	-- 1. Public Moongates (Malas)
	{ facet = 3, dev = "moongate", name = "ルナMG(Luna)",     x = 1015, y = 527  },
	{ facet = 3, dev = "moongate", name = "アンブラMG(Umbra)", x = 1997, y = 1386 },

	-- 2. Crystal Portal (Malas Banks & Moongates)
	{ facet = 3, dev = "crystal",  name = "ルナ銀行",         x = 989,  y = 520,  cmd = "luna mint"      },
	{ facet = 3, dev = "crystal",  name = "アンブラ銀行",     x = 2048, y = 1343, cmd = "umbra mint"     },
	{ facet = 3, dev = "crystal",  name = "ルナMG",           x = 1015, y = 527,  cmd = "luna moongate"  },
	{ facet = 3, dev = "crystal",  name = "アンブラMG",       x = 1997, y = 1386, cmd = "umbra moongate" },

	-- 3. Corrupted Crystal Portal (Malas Dungeons)
	{ facet = 3, dev = "corrupted", name = "ラビリンス入口",    x = 1733, y = 971,  cmd = "dungeon labyrinth" },
	{ facet = 3, dev = "corrupted", name = "ドゥーム入口",      x = 2355, y = 1268, cmd = "dungeon doom"      },
	{ facet = 3, dev = "corrupted", name = "ベドラム(アンブラ)", x = 2066, y = 1373, cmd = "dungeon bedlam"   },

	-- 7. Ossuary / Bone Stone (Malas)
	{ facet = 3, dev = "ossuary", name = "アンブラ墓地", x = 2020, y = 1301 },

	-- ============================================================
	-- Facet 4: Tokuno Islands (徳之諸島)
	-- ============================================================
	-- 1. Public Moongates (Tokuno)
	{ facet = 4, dev = "moongate", name = "イサム島MG", x = 1169, y = 998  },
	{ facet = 4, dev = "moongate", name = "マコト島MG", x = 802,  y = 1204 },
	{ facet = 4, dev = "moongate", name = "ホマレ島MG", x = 270,  y = 628  },

	-- 2. Crystal Portal (Tokuno Bank & Moongates)
	{ facet = 4, dev = "crystal",  name = "ゼント銀行(マコト島)", x = 741,  y = 1261, cmd = "zento mint"      },
	{ facet = 4, dev = "crystal",  name = "イサム島MG",           x = 1169, y = 998,  cmd = "isamu moongate"  },
	{ facet = 4, dev = "crystal",  name = "マコト島MG",           x = 802,  y = 1204, cmd = "makoto moongate" },
	{ facet = 4, dev = "crystal",  name = "ホマレ島MG",           x = 270,  y = 628,  cmd = "homare moongate" },

	-- 3. Corrupted Crystal Portal (Tokuno Dungeons)
	{ facet = 4, dev = "corrupted", name = "ファンダンサー道場(イサム島)", x = 981,  y = 201, cmd = "dungeon fandancer" },
	{ facet = 4, dev = "corrupted", name = "シタデル入口(イサム島)",       x = 1342, y = 769, cmd = "dungeon citadel"   },
	{ facet = 4, dev = "corrupted", name = "ヨモツ坑道入口(ホマレ島)",     x = 260,  y = 783, cmd = "dungeon mines"     },

	-- 4. Ankh of Devotion (Tokuno Shrines)
	{ facet = 4, dev = "ankh", name = "イサムの神殿(イサム島)", x = 1048, y = 506  },
	{ facet = 4, dev = "ankh", name = "マコトの神殿(マコト島)", x = 717,  y = 1159 },
	{ facet = 4, dev = "ankh", name = "ホマレの神殿(ホマレ島)", x = 296,  y = 711  },

	-- ============================================================
	-- Facet 5: Ter Mur & Valley of Eodon (テルマー・イオドーン)
	-- ============================================================
	-- 1. Public Moongates (Ter Mur / Eodon)
	{ facet = 5, dev = "moongate", name = "ロイヤルシティMG", x = 852, y = 3526 },
	{ facet = 5, dev = "moongate", name = "イオドーンMG",     x = 719, y = 1863 },

	-- 2. Crystal Portal (Ter Mur / Eodon)
	{ facet = 5, dev = "crystal",  name = "ロイヤルシティ銀行", x = 851, y = 3440, cmd = "termur mint"     },
	{ facet = 5, dev = "crystal",  name = "ロイヤルシティMG",   x = 852, y = 3526, cmd = "termur moongate" },
	{ facet = 5, dev = "crystal",  name = "イオドーンMG",       x = 719, y = 1863, cmd = "eodon moongate"  },

	-- 3. Corrupted Crystal Portal (Ter Mur)
	{ facet = 5, dev = "corrupted", name = "アビス入口(聖都)", x = 997, y = 3843, cmd = "dungeon abyss" },

	-- 5. Moonstone Crystal (ムーンストーンクリスタル: Valley of Eodon 12 Destinations - numbered 1..12)
	{ facet = 5, dev = "moonstone", name = "1.Eodonムーンゲート",         x = 719, y = 1863 },
	{ facet = 5, dev = "moonstone", name = "2.Barako族の村(バラコ)",      x = 644, y = 1705 },
	{ facet = 5, dev = "moonstone", name = "3.Jukari族の村(ジュカリ)",    x = 684, y = 2053 },
	{ facet = 5, dev = "moonstone", name = "4.Kurak族の村(クラック)",     x = 412, y = 1994 },
	{ facet = 5, dev = "moonstone", name = "5.Sakkhra族の村(サックラー)", x = 510, y = 1464 },
	{ facet = 5, dev = "moonstone", name = "6.Urali族の村(ウラリ)",       x = 996, y = 1741 },
	{ facet = 5, dev = "moonstone", name = "7.Barrab族の村(バラブ)",      x = 241, y = 1810 },
	{ facet = 5, dev = "moonstone", name = "8.シャドウガード",            x = 920, y = 1580 },
	{ facet = 5, dev = "moonstone", name = "9.グレートエイプの洞窟",      x = 731, y = 1608 },
	{ facet = 5, dev = "moonstone", name = "10.The Volcano(大火山)",      x = 860, y = 2010 },
	{ facet = 5, dev = "moonstone", name = "11.ドラゴンタートル",         x = 451, y = 1696 },
	{ facet = 5, dev = "moonstone", name = "12.ブリタニア居留地",         x = 251, y = 1746 },
}

----------------------------------------------------------------
-- 3. Runtime State & Persistent Settings
----------------------------------------------------------------
THN.Initialized          = false
THN.MainBuilt            = false
THN.SettingsBuilt        = false

THN.Settings = {
	Enabled         = false, -- Matches Onion default OFF until started or persisted
	WindowOpen      = false,
	Locked          = false,
	ShowCourseMap   = true,
	MarkerEnabled   = true,
	SlotHighlight   = true,
	RunwayGuideEnabled = true,
	RunwayGuideColor   = "green",
	HomeRuneKey     = "",
	Devices         = {
		moongate  = true,
		crystal   = true,
		corrupted = true,
		ankh      = true,
		moonstone = true,
		jawbone   = true,
		ossuary   = true,
		runebook  = true,
		atlas     = true,
	},
}

THN.MapEntries           = {} -- Ordered array of registered map entries
THN.MapById              = {} -- [itemId] -> entry
THN.KnownCoords          = {} -- ["typeKey|facet|lvl"] -> { x, y, facet }
THN.RuneEntries          = {} -- Array of scanned Runebook/Atlas runes
THN.GroundMarkers        = {} -- Array of { x, y, z, facet, kind, step, label }
THN.OverlayPool          = {} -- Reusable marker child windows
THN.RunwayDots           = {} -- Reusable neon runway guide dot sprites (lazy-created)
THN.RunwayVisible        = false
THN.RunwayLastColorKey   = nil
THN.WorldRoutePins       = {} -- Reusable pins on MapWindow

THN.SelectedMapId        = nil
THN.CurrentPage          = 1
THN.CandidateIndex       = 1
THN.CurrentCandidates    = {}

THN.Clock                = 0
THN.DismissedMapIds      = {}
THN.KnownCoords          = {}
THN.AutoQueryMapQueue    = {}
THN.LastAutoQueryTime    = -999
THN.PendingQueryMapId    = 0
THN.PendingQueryTime     = -999
THN.OpenMainMapAfterQuery = 0
THN.SuppressCourseMapTime = -999
THN.LastOpenedMapId      = 0
THN.PropsRetryCount      = 0
THN.HooksInstalled       = false

THN.RuneScanMode         = false
THN.AtlasAutoScan        = nil
THN.PendingCast          = nil
THN.PendingLocker        = nil -- { x, y, facet, isEodon, level, desc, expireAt }
THN.PendingDigMapId      = nil
THN.PendingDigExpire     = 0
THN.PendingDigChecks     = {}
THN.LastOpenMapCheck     = nil

THN.ProbeAttachedId      = nil
THN.PixelsPerHalfTile    = 22.0
THN.LastProbeMeasure     = 0
THN.MarkerAccum          = 0
THN.FastAccum            = 0
THN.GlowAccum            = 0

THN.MainCtrls            = {}
THN.SettingsCtrls        = {}
THN.RowPool              = {}

----------------------------------------------------------------
-- 4. ASCII Chunked Persistence (Zero Binary Corruption Risk)
----------------------------------------------------------------
local function EscapeField(str)
	str = tostring(str or "")
	return (str:gsub("([^%w%-_%.])", function(c)
		return string.format("%%%02X", string.byte(c))
	end))
end

local function UnescapeField(str)
	str = tostring(str or "")
	return (str:gsub("%%(%x%x)", function(h)
		return string.char(tonumber(h, 16) or 32)
	end))
end

-- CRITICAL (BUG-004): UOSA C++ Interface.SaveString silently truncates <StringVar> at 120 bytes!
-- Always keep chunkSize <= 100 bytes so UTF-8/ASCII payloads NEVER get sliced mid-record.
local function SaveChunkedString(prefix, fullStr)
	if not (Interface and Interface.SaveString and Interface.SaveNumber) then return end
	fullStr = tostring(fullStr or "")
	local chunkSize = 100
	local totalLen  = #fullStr
	local count     = (totalLen == 0) and 0 or math.ceil(totalLen / chunkSize)
	local prevCount = tonumber(Interface.LoadNumber and Interface.LoadNumber(prefix .. "_Cnt", 0) or 0) or 0
	Interface.SaveNumber(prefix .. "_Cnt", count)
	for i = 1, count do
		local s = (i - 1) * chunkSize + 1
		local e = math.min(i * chunkSize, totalLen)
		Interface.SaveString(prefix .. "_" .. i, fullStr:sub(s, e))
	end
	for i = count + 1, prevCount do
		Interface.SaveString(prefix .. "_" .. i, "")
	end
end

local function LoadChunkedString(prefix)
	if not (Interface and Interface.LoadString and Interface.LoadNumber) then return "" end
	local count = tonumber(Interface.LoadNumber(prefix .. "_Cnt", 0)) or 0
	if count <= 0 or count > 500 then return "" end
	local parts = {}
	for i = 1, count do
		parts[i] = tostring(Interface.LoadString(prefix .. "_" .. i, "") or "")
	end
	return table.concat(parts, "")
end

local function DeleteChunkedString(prefix)
	if not Interface then return end
	local prevCount = tonumber(Interface.LoadNumber and Interface.LoadNumber(prefix .. "_Cnt", 0) or 0) or 0
	if prevCount > 500 then prevCount = 500 end
	if Interface.DeleteSetting then
		for i = 1, prevCount do
			pcall(Interface.DeleteSetting, prefix .. "_" .. i)
		end
		pcall(Interface.DeleteSetting, prefix .. "_Cnt")
	else
		if Interface.SaveString then
			for i = 1, prevCount do
				Interface.SaveString(prefix .. "_" .. i, "")
			end
		end
		if Interface.SaveNumber then
			Interface.SaveNumber(prefix .. "_Cnt", 0)
		end
	end
end

local function IsExcludedNonMapTitle(titleStr)
	if not titleStr or titleStr == "" then return false end
	local low = tostring(titleStr):lower()
	if low:find("decryption cypher", 1, true)
		or low:find("davies' locker", 1, true)
		or low:find("davies locker", 1, true)
		or low:find("blank map", 1, true)
		or low:find("local map", 1, true)
		or low:find("city map", 1, true)
		or low:find("world map", 1, true)
		or low:find("sea chart", 1, true)
		or low:find("runic atlas", 1, true)
		or low:find("runebook", 1, true)
		or low:find("shovel", 1, true)
		or low:find("pickaxe", 1, true)
		or low:find("spyglass", 1, true)
		or low:find("sextant", 1, true)
		or low:find("dragon egg", 1, true)
		or titleStr:find("デイビーズのロッカー", 1, true)
		or titleStr:find("白紙の地図", 1, true)
		or titleStr:find("街の地図", 1, true)
		or titleStr:find("世界地図", 1, true)
		or titleStr:find("海図", 1, true)
		or titleStr:find("ルーンブック", 1, true)
		or titleStr:find("ルニックアトラス", 1, true)
		or titleStr:find("シャベル", 1, true)
		or titleStr:find("ツルハシ", 1, true)
		or titleStr:find("望遠鏡", 1, true)
		or titleStr:find("六分儀", 1, true)
		or titleStr:find("ドラゴンの卵", 1, true)
		or titleStr:find("解読できる", 1, true)
	then
		return true
	end
	return false
end

local function SplitByChar(str, sep)
	local out = {}
	if not str or str == "" then return out end
	local pos = 1
	while true do
		local idx = string.find(str, sep, pos, true)
		if not idx then
			out[#out + 1] = string.sub(str, pos)
			break
		end
		out[#out + 1] = string.sub(str, pos, idx - 1)
		pos = idx + 1
	end
	return out
end

function THN.SaveAllSettings()
	if not (Interface and Interface.SaveBoolean) then return end
	-- BUG-236: Always start in OFF state on login; THN_Enabled is intentionally kept false and never restored to ON
	Interface.SaveBoolean("THN_Enabled",       false)
	Interface.SaveBoolean("THN_WinOpen",       THN.Settings.WindowOpen == true)
	Interface.SaveBoolean("THN_Locked",        THN.Settings.Locked == true)
	Interface.SaveBoolean("THN_ShowCourseMap", THN.Settings.ShowCourseMap == true)
	Interface.SaveBoolean("THN_MarkerEnabled", THN.Settings.MarkerEnabled == true)
	Interface.SaveBoolean("THN_SlotHighlight", THN.Settings.SlotHighlight == true)
	Interface.SaveBoolean("THN_RunwayGuide",   THN.Settings.RunwayGuideEnabled ~= false)
	if Interface.SaveString then
		Interface.SaveString("THN_HomeRuneKey", EscapeField(THN.Settings.HomeRuneKey or ""))
		Interface.SaveString("THN_RunwayColor", tostring(THN.Settings.RunwayGuideColor or "green"))
	end
	if Interface.SaveNumber then
		Interface.SaveNumber("THN_MainScale", tonumber(THN.Settings.MainScale) or 1.0)
		Interface.SaveNumber("THN_SetScale",  tonumber(THN.Settings.SetScale)  or 1.0)
	end
	for _, dev in ipairs(THN.DeviceOrder) do
		Interface.SaveBoolean("THN_Dev_" .. dev.key, THN.Settings.Devices[dev.key] ~= false)
	end
end

function THN.SavePersistentData()
	-- 1. MapEntries
	local mRows = {}
	local mCount = math.min(#THN.MapEntries, THN.MAX_SAVED_MAPS)
	for i = 1, mCount do
		local e = THN.MapEntries[i]
		if e and e.id then
			mRows[#mRows + 1] = table.concat({
				tostring(tonumber(e.id) or 0),
				tostring(tonumber(e.objectType) or 5356),
				EscapeField(e.kind or "tmap"),
				EscapeField(e.title or ""),
				tostring(tonumber(e.level) or 0),
				tostring(tonumber(e.facet) or -1),
				tostring(tonumber(e.x) or -1),
				tostring(tonumber(e.y) or -1),
				e.completed and "1" or "0",
				e.isEodon and "1" or "0",
				e.rawFacetKnown and "1" or "0",
				EscapeField(e.completedBy or ""),
			}, "|")
		end
	end
	SaveChunkedString("THN_MapsV3", table.concat(mRows, ";"))

	-- 2. KnownCoords (learned coords per map item ID)
	local kRows = {}
	local kAdded = 0
	if type(THN.KnownCoords) == "table" then
		for id, kc in pairs(THN.KnownCoords) do
			if kAdded >= THN.MAX_SAVED_KNOWN then break end
			local nid = tonumber(id)
			if nid and nid > 0 and kc and kc.x and kc.y then
				kAdded = kAdded + 1
				kRows[kAdded] = table.concat({
					tostring(nid),
					tostring(tonumber(kc.x) or 0),
					tostring(tonumber(kc.y) or 0),
					tostring(tonumber(kc.facet) or 1),
					kc.isEodon and "1" or "0",
				}, "|")
			end
		end
	end
	SaveChunkedString("THN_KnownV3", table.concat(kRows, ";"))

	-- 3. RuneEntries
	local rRows = {}
	local rCount = math.min(#THN.RuneEntries, THN.MAX_SAVED_RUNES)
	for i = 1, rCount do
		local r = THN.RuneEntries[i]
		if r and r.x and r.y and r.facet ~= nil then
			rRows[#rRows + 1] = table.concat({
				tostring(tonumber(r.bookId) or 0),
				EscapeField(r.bookType or "runebook"),
				EscapeField(r.bookName or ""),
				tostring(tonumber(r.pageSpread) or 1),
				tostring(tonumber(r.slotIndex) or 1),
				EscapeField(r.name or ""),
				tostring(tonumber(r.facet) or 1),
				tostring(tonumber(r.x) or 0),
				tostring(tonumber(r.y) or 0),
				tostring(tonumber(r.t2aX) or -1),
				tostring(tonumber(r.t2aY) or -1),
				EscapeField(r.bookKey or ""),
			}, "|")
		end
	end
	SaveChunkedString("THN_RunesV3", table.concat(rRows, ";"))

	-- BUG-241: Purge legacy V2 chunks and record V3 migration flag so cleared (0-entry) lists never resurrect stale V2 data
	DeleteChunkedString("THN_MapsV2")
	DeleteChunkedString("THN_KnownV2")
	DeleteChunkedString("THN_RunesV2")
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("THN_V3Migrated", true)
	end

	-- 4. GroundMarkers are session-only (BUG-042: auto-cleared on logout/login; purge any legacy saved chunks)
	DeleteChunkedString("THN_MarksV3")
	DeleteChunkedString("THN_MarksV2")

	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("THN_SelectedMapId", tonumber(THN.SelectedMapId) or 0)
	end
end

function THN.LoadAllSettingsAndData()
	-- BUG-236: Force OFF on every login regardless of previous session state (zero background scan/polling on login)
	THN.Settings.Enabled = false
	if Interface and Interface.LoadBoolean then
		THN.Settings.WindowOpen    = Interface.LoadBoolean("THN_WinOpen", false)
		THN.Settings.Locked        = Interface.LoadBoolean("THN_Locked", false)
		THN.Settings.ShowCourseMap = Interface.LoadBoolean("THN_ShowCourseMap", true)
		THN.Settings.MarkerEnabled = Interface.LoadBoolean("THN_MarkerEnabled", true)
		THN.Settings.SlotHighlight = Interface.LoadBoolean("THN_SlotHighlight", true)
		THN.Settings.RunwayGuideEnabled = Interface.LoadBoolean("THN_RunwayGuide", true)
		for _, dev in ipairs(THN.DeviceOrder) do
			THN.Settings.Devices[dev.key] = Interface.LoadBoolean("THN_Dev_" .. dev.key, true)
		end
	end
	if Interface and Interface.LoadString then
		THN.Settings.HomeRuneKey = UnescapeField(Interface.LoadString("THN_HomeRuneKey", "") or "")
		local rCol = tostring(Interface.LoadString("THN_RunwayColor", "green") or "green")
		if THN.RUNWAY_COLORS[rCol] then
			THN.Settings.RunwayGuideColor = rCol
		else
			THN.Settings.RunwayGuideColor = "green"
		end
	end
	if Interface and Interface.LoadNumber then
		local ms = tonumber(Interface.LoadNumber("THN_MainScale", 1.0)) or 1.0
		local ss = tonumber(Interface.LoadNumber("THN_SetScale",  1.0)) or 1.0
		THN.Settings.MainScale = math.max(THN.MIN_SCALE, math.min(THN.MAX_SCALE, ms))
		THN.Settings.SetScale  = math.max(THN.MIN_SCALE, math.min(THN.MAX_SCALE, ss))
	end

	-- BUG-241: Block V2 fallback once V3 migration has been saved so intentionally cleared (0-entry) data never resurrects
	local v3Migrated = (Interface and Interface.LoadBoolean and Interface.LoadBoolean("THN_V3Migrated", false)) == true
	local hasAnyV3   = false

	-- 1. Load KnownCoords (V3 100-byte chunks preferred; V2 fallback only before V3 migration)
	THN.KnownCoords = {}
	local kRaw = LoadChunkedString("THN_KnownV3")
	if kRaw ~= "" then hasAnyV3 = true end
	local kFromV2 = false
	if kRaw == "" and not v3Migrated then
		kRaw = LoadChunkedString("THN_KnownV2")
		kFromV2 = (kRaw ~= "")
	end
	for _, rec in ipairs(SplitByChar(kRaw, ";")) do
		local f = SplitByChar(rec, "|")
		local kid = tonumber(f[1])
		local kx  = tonumber(f[2])
		local ky  = tonumber(f[3])
		local kf  = tonumber(f[4])
		if #f >= 5 and kid and kid > 0 and kx and ky and kf and kf >= 0 and kf <= 5 and kx >= 10 and ky >= 10 and kx <= 7168 and ky <= 4096 then
			local ke = (f[5] == "1")
			if not (ke and kf == 5 and ky >= 2480) then
				THN.KnownCoords[kid] = {
					x       = kx,
					y       = ky,
					facet   = kf,
					isEodon = ke,
				}
			end
		end
	end

	-- 2. Load MapEntries (V3 preferred; V2 fallback only before V3 migration)
	THN.MapEntries = {}
	THN.MapById    = {}
	local mRaw = LoadChunkedString("THN_MapsV3")
	if mRaw ~= "" then hasAnyV3 = true end
	local mFromV2 = false
	if mRaw == "" and not v3Migrated then
		mRaw = LoadChunkedString("THN_MapsV2")
		mFromV2 = (mRaw ~= "")
	end
	for _, rec in ipairs(SplitByChar(mRaw, ";")) do
		local f = SplitByChar(rec, "|")
		local id = tonumber(f[1])
		if #f >= 11 and id and id > 0 then
			local facet = tonumber(f[6])
			local mx    = tonumber(f[7])
			local my    = tonumber(f[8])
			local kind  = UnescapeField(f[3] or "tmap")
			local title = UnescapeField(f[4] or "宝の地図")
			-- BUG-006: Auto-purge previously saved non-map items (e.g. Decryption Cypher)
			if not IsExcludedNonMapTitle(title) then
				local isEo = (f[10] == "1")
				-- BUG-007: Never treat "ぼろぼろ"/"tattered" as Eodon! Only explicit Eodon name or facet5 y<2400.
				if title:find("イオドーン", 1, true) or title:lower():find("eodon", 1, true) then
					isEo = true
				end
				local cleanFacet = (facet and facet >= 0 and facet <= 5) and facet or (isEo and 5 or (kind == "nest" and 5 or 1))
				-- Reject corrupted tiny coordinates (e.g. V2 truncation producing x=1, y=1)
				if mx and my and (mx < 10 or my < 10 or mx > 7168 or my > 4096) then
					mx = nil
					my = nil
				end
				if isEo and cleanFacet == 5 and my and my >= 2480 then
					mx = nil
					my = nil
					THN.KnownCoords[id] = nil
				end
				local entry = {
					id            = id,
					objectType    = tonumber(f[2]) or 5356,
					kind          = kind,
					title         = title,
					level         = tonumber(f[5]) or 0,
					facet         = cleanFacet,
					x             = (mx and mx >= 10) and mx or nil,
					y             = (my and my >= 10) and my or nil,
					completed     = (f[9] == "1"),
					isEodon       = isEo,
					rawFacetKnown = (f[11] == "1") or isEo or (facet ~= nil and facet >= 0 and facet <= 5),
					completedBy   = (f[12] and f[12] ~= "") and UnescapeField(f[12]) or nil,
				}
				if entry.x and entry.y then
					THN.KnownCoords[id] = {
						x       = entry.x,
						y       = entry.y,
						facet   = entry.facet,
						isEodon = entry.isEodon,
					}
				end
				THN.MapEntries[#THN.MapEntries + 1] = entry
				THN.MapById[id] = entry
			else
				THN.KnownCoords[id] = nil
			end
		end
	end

	-- 3. Load RuneEntries (V3 preferred; V2 fallback only before V3 migration)
	THN.RuneEntries = {}
	local rRaw = LoadChunkedString("THN_RunesV3")
	if rRaw ~= "" then hasAnyV3 = true end
	local rFromV2 = false
	if rRaw == "" and not v3Migrated then
		rRaw = LoadChunkedString("THN_RunesV2")
		rFromV2 = (rRaw ~= "")
	end
	for _, rec in ipairs(SplitByChar(rRaw, ";")) do
		local f = SplitByChar(rec, "|")
		local rx = tonumber(f[8])
		local ry = tonumber(f[9])
		local rf = tonumber(f[7])
		local tx = tonumber(f[10])
		local ty = tonumber(f[11])
		if tx and tx < 0 then tx = nil end
		if ty and ty < 0 then ty = nil end
		if #f >= 11 and rx and ry and rf and rf >= 0 and rf <= 5 and rx >= 0 and ry >= 0 and rx <= 7168 and ry <= 4096 then
			THN.RuneEntries[#THN.RuneEntries + 1] = {
				bookId     = tonumber(f[1]) or 0,
				bookType   = UnescapeField(f[2] or "runebook"),
				bookName   = UnescapeField(f[3] or ""),
				pageSpread = tonumber(f[4]) or 1,
				slotIndex  = tonumber(f[5]) or 1,
				name       = UnescapeField(f[6] or ""),
				facet      = rf,
				x          = rx,
				y          = ry,
				t2aX       = tx,
				t2aY       = ty,
				bookKey    = (f[12] and f[12] ~= "") and UnescapeField(f[12]) or nil,
			}
		end
	end

	-- 4. GroundMarkers are session-only (BUG-042: always start clean & purge any legacy saved chunks)
	THN.GroundMarkers = {}
	THN.DigAttemptSeq = 0
	DeleteChunkedString("THN_MarksV3")
	DeleteChunkedString("THN_MarksV2")
	if kFromV2 or mFromV2 or rFromV2 or (hasAnyV3 and not v3Migrated) then
		THN._NeedsV3Resave = true
	end

	local selId = Interface and Interface.LoadNumber and tonumber(Interface.LoadNumber("THN_SelectedMapId", 0)) or 0
	if selId and selId > 0 and THN.MapById[selId] then
		THN.SelectedMapId = selId
	else
		THN.SelectedMapId = THN.MapEntries[1] and THN.MapEntries[1].id or nil
	end
	THN.EnsureValidPage(true)
end

----------------------------------------------------------------
-- 5. Player Position, Sextant Conversion & Landmass Reachability
----------------------------------------------------------------
function THN.GetPlayerPos()
	local pp = WindowData and WindowData.PlayerLocation
	if pp and pp.x and pp.y then
		return tonumber(pp.x) or 0, tonumber(pp.y) or 0, tonumber(pp.z) or 0, tonumber(pp.facet) or 0
	end
	return 0, 0, 0, 0
end

function THN.IsEodonEntry(entry)
	if not entry then return false end
	if entry.isEodon == true then return true end
	if entry.y and entry.y > 0 and entry.y < 2480 and (entry.facet == 5 or entry.facet == nil) then
		return true
	end
	local t = tostring(entry.title or "")
	if t ~= "" then
		local low = t:lower()
		if t:find("イオドーン", 1, true)
			or low:find("eodon", 1, true)
		then
			return true
		end
	end
	return false
end

function THN.IsCoordValidForEntry(entry, x, y, facet)
	local nx = tonumber(x)
	local ny = tonumber(y)
	if not nx or not ny or nx <= 0 or ny <= 0 then
		return false
	end
	if entry and THN.IsEodonEntry(entry) then
		local f = tonumber(facet)
		if f == nil then f = tonumber(entry.facet) end
		-- Valley of Eodon exists strictly inside Facet 5, y < 2480 (TerMur Mainland is y >= 2480)
		if (f ~= nil and f ~= 5) or ny >= 2480 then
			return false
		end
	end
	return true
end

function THN.GetEntryFacetDisplayName(entry)
	if not entry then return "トランメル" end
	if THN.IsEodonEntry(entry) then
		return "イオドーン"
	end
	local f = tonumber(entry.facet)
	if f ~= nil and THN.FacetNamesJP[f] then
		return THN.FacetNamesJP[f]
	end
	local _, _, _, pFacet = THN.GetPlayerPos()
	return THN.FacetNamesJP[pFacet or 1] or "トランメル"
end

function THN.GetEntryShortFacetName(entry)
	if not entry then return "Trammel" end
	if THN.IsEodonEntry(entry) then
		return "Eodon"
	end
	local f = tonumber(entry.facet)
	if f ~= nil and THN.ShortFacetNames[f] then
		return THN.ShortFacetNames[f]
	end
	local _, _, _, pFacet = THN.GetPlayerPos()
	return THN.ShortFacetNames[pFacet or 1] or "Trammel"
end

function THN.GetCurrentFacetDisplayName(facet, x, y)
	if facet == 5 then
		if y and y > 0 and y < 2480 then
			return "イオドーン"
		end
		return "テルマー"
	end
	return THN.FacetNamesJP[facet or 0] or "フェルッカ"
end

function THN.GetDirectionString(dx, dy)
	if dx == 0 and dy == 0 then return "足元" end
	-- UO compass (North = -y, East = +x)
	local angle = math.deg(math.atan2(dy, dx))
	if angle >= -22.5 and angle < 22.5 then
		return "東"
	elseif angle >= 22.5 and angle < 67.5 then
		return "南東"
	elseif angle >= 67.5 and angle < 112.5 then
		return "南"
	elseif angle >= 112.5 and angle < 157.5 then
		return "南西"
	elseif angle >= -67.5 and angle < -22.5 then
		return "北東"
	elseif angle >= -112.5 and angle < -67.5 then
		return "北"
	elseif angle >= -157.5 and angle < -112.5 then
		return "北西"
	else
		return "西"
	end
end

function THN.SextantToXY(degLat, minLat, ns, degLon, minLon, ew, facet, isApproxDegreeOnly)
	degLat = tonumber(degLat) or 0
	minLat = tonumber(minLat) or 0
	degLon = tonumber(degLon) or 0
	minLon = tonumber(minLon) or 0
	ns     = tostring(ns or "N"):upper()
	ew     = tostring(ew or "E"):upper()
	facet  = tonumber(facet) or 1

	if MapCommon and MapCommon.ConvertToXYMinutes then
		local latVal  = isApproxDegreeOnly and (degLat + 0.30) or (degLat + (minLat / 100.0))
		local longVal = isApproxDegreeOnly and (degLon + 0.30) or (degLon + (minLon / 100.0))
		local latDirW  = (ns == "S") and L"S" or L"N"
		local longDirW = (ew == "E") and L"E" or L"W"
		local ok, cx, cy = pcall(MapCommon.ConvertToXYMinutes, latVal, longVal, latDirW, longDirW, facet, 1)
		if ok and cx and cy and cx >= 0 and cy >= 0 then
			return math.floor(cx + 0.5), math.floor(cy + 0.5)
		end
	end

	local centerX, centerY, wrapX, wrapY = 1323, 1624, 5120, 4096
	local latTotal = isApproxDegreeOnly and (degLat + 0.5) or (degLat + (minLat / 60.0))
	local lonTotal = isApproxDegreeOnly and (degLon + 0.5) or (degLon + (minLon / 60.0))
	local dy = (latTotal * wrapY) / 360.0
	local dx = (lonTotal * wrapX) / 360.0
	local y = (ns == "N") and (centerY - dy) or (centerY + dy)
	local x = (ew == "W") and (centerX - dx) or (centerX + dx)
	x = math.floor(x + 0.5) % wrapX
	y = math.floor(y + 0.5) % wrapY
	return x, y
end

-- BUG-504: Human-readable UO Sextant coordinate formatter (e.g. "22N 9E") using MapCommon.ConvertToMinutesXY
function THN.FormatSextantShort(x, y, facet)
	local nx = tonumber(x)
	local ny = tonumber(y)
	if not nx or not ny then return "" end
	local f = tonumber(facet) or 1
	local minutesX, minutesY
	if MapCommon and MapCommon.ConvertToMinutesXY then
		local ok, mx, my = pcall(MapCommon.ConvertToMinutesXY, nx, ny, f)
		if ok and mx and my then
			minutesX, minutesY = mx, my
		end
	end
	if not minutesX or not minutesY then
		-- Pure Lua fallback matching MapCommon (Britannia default center 1323,1624 / Lost Lands 5936,3112)
		local cx, cy = 1323, 1624
		if (f == 0 or f == 1) and nx >= 5120 and ny >= 2304 then
			cx, cy = 5936, 3112
		end
		minutesX = 21600 * (nx - cx) / 5120
		minutesY = 21600 * (ny - cy) / 4096
		if minutesX > 10800 then minutesX = minutesX - 21600 end
		if minutesX <= -10800 then minutesX = minutesX + 21600 end
		if minutesY > 10800 then minutesY = minutesY - 21600 end
		if minutesY <= -10800 then minutesY = minutesY + 21600 end
	end
	local latDir  = (minutesY < 0) and "N" or "S"
	local longDir = (minutesX < 0) and "W" or "E"
	local degLat  = math.floor(math.abs(minutesY) / 60)
	local degLon  = math.floor(math.abs(minutesX) / 60)
	return string.format("%d%s %d%s", degLat, latDir, degLon, longDir)
end

function THN.ParseCoordsFromString(text, defaultFacet)
	if not text or text == "" then return nil, nil end
	local s = (type(text) == "wstring") and THN.WToUTF8(text) or tostring(text)
	if s == "" then return nil, nil end

	-- Ignore durability / charge ratios like "10 / 10" or "255/255"
	if s:match("%d+%s*/%s*%d+") then
		return nil, nil
	end

	-- Normalize Japanese compass words & degree/prime symbols (matching Onion ParseCoordsFromString)
	local norm = s
	norm = norm:gsub("°", "o"):gsub("º", "o"):gsub("゜", "o")
	norm = norm:gsub("′", "'"):gsub("’", "'"):gsub("‘", "'"):gsub("´", "'")
	norm = norm:gsub("北緯%s*(%d+)[^%d]*(%d*)", "%1o %2'N ")
	norm = norm:gsub("南緯%s*(%d+)[^%d]*(%d*)", "%1o %2'S ")
	norm = norm:gsub("東経%s*(%d+)[^%d]*(%d*)", "%1o %2'E ")
	norm = norm:gsub("西経%s*(%d+)[^%d]*(%d*)", "%1o %2'W ")
	norm = norm:gsub("(%d+)%s*北", "%1N")
	norm = norm:gsub("(%d+)%s*南", "%1S")
	norm = norm:gsub("(%d+)%s*東", "%1E")
	norm = norm:gsub("(%d+)%s*西", "%1W")

	local f = tonumber(defaultFacet) or 1

	-- 1. Standard degree + minute Sextant format e.g. "104o 22'N, 31o 45'W"
	local dLat, mLat, ns, dLon, mLon, ew = norm:match("(%d+)%s*[o°º]?%s+(%d+)%s*'?%s*([NnSs])[,%s]+(%d+)%s*[o°º]?%s+(%d+)%s*'?%s*([EeWw])")
	if not dLat then
		dLat, mLat, ns, dLon, mLon, ew = norm:match("(%d+)[^%d]+(%d+)%s*'*%s*([NnSs])[^%d]+(%d+)[^%d]+(%d+)%s*'*%s*([EeWw])")
	end
	if dLat and mLat and ns and dLon and mLon and ew then
		return THN.SextantToXY(dLat, mLat, ns, dLon, mLon, ew, f, false)
	end

	-- 2. Degree-only approximate Sextant format (Dragon's Nest: "* 座標はおよそ 14S 9E と記録した *")
	local adLat, ans, adLon, aew = norm:match("(%d+)%s*[o°º]?%s*([NnSs])[,%s]+(%d+)%s*[o°º]?%s*([EeWw])")
	if adLat and ans and adLon and aew then
		return THN.SextantToXY(adLat, 30, ans, adLon, 30, aew, f, true)
	end

	-- 3. Direct "(X, Y)", "X: 1234 Y: 2345", "1234, 2345", or "(1234 2345)" coordinate pair
	local x1, y1 = norm:match("[Xx]%s*[:=]%s*(%d+)%s*[,%s/|-]*[Yy]%s*[:=]%s*(%d+)")
	if not x1 then
		x1, y1 = norm:match("%(%s*(%d%d+)%s*[,%s%-]+%s*(%d%d+)%s*%)")
	end
	if not x1 then
		x1, y1 = norm:match("(%d%d%d+)%s*,%s*(%d%d%d+)")
	end
	if x1 and y1 then
		local nx, ny = tonumber(x1), tonumber(y1)
		if nx and ny and nx >= 1 and nx <= 7168 and ny >= 1 and ny <= 4096 then
			return nx, ny
		end
	end
	return nil, nil
end

-- Verbatim Landmass / Basin Classification from Onion
function THN.GetLandZone(facet, x, y)
	facet = tonumber(facet) or 1
	x     = tonumber(x) or 0
	y     = tonumber(y) or 0

	if facet == 0 or facet == 1 then
		if x >= 5120 and x <= 6143 and y >= 2304 and y <= 4095 then
			return "T2A", "ロストランド(T2A)"
		end
		if x >= 3800 and x <= 4480 and y >= 180 and y <= 780 then
			return "DAGGER_ISLE", "ダガー島(アイス島)"
		end
		if x >= 4200 and x <= 4820 and y > 780 and y <= 1560 then
			return "MOONGLOW_ISLE", "ムーングロウ島"
		end
		if x >= 3440 and x <= 3900 and y >= 1000 and y <= 1460 then
			return "NUJELM_ISLE", "ニュジェルム島"
		end
		if x >= 3480 and x <= 3860 and y >= 2000 and y <= 2320 then
			return "MAGINCIA_ISLE", "マジンシア島"
		end
		if x >= 3300 and x <= 3860 and y > 2320 and y <= 3000 then
			return "HAVEN_ISLE", (facet == 0) and "オクロ島" or "ヘイブン島"
		end
		if x >= 2540 and x <= 2900 and y >= 1940 and y <= 2400 then
			return "BUCS_ISLE", "バッカニアーズ島"
		end
		if x >= 4120 and x <= 4860 and y >= 3100 and y <= 4060 then
			return "FIRE_ISLE", "ファイア島(ヒスロス島)"
		end
		if x >= 2740 and x <= 3150 and y >= 3240 and y <= 3660 then
			return "SERPENT_ISLE", "サーペンツホールド島"
		end
		if x >= 2380 and x <= 2580 and y >= 3840 and y <= 4020 then
			return "VALOR_ISLE", "武勇の神殿島"
		end
		if x >= 1050 and x <= 1250 and y >= 3340 and y <= 3720 then
			return "JHELOM_NORTH", "北ジェローム島"
		end
		if x >= 1250 and x <= 1560 and y >= 3540 and y <= 4060 then
			return "JHELOM_MAIN", "ジェローム本島"
		end
		if x >= 520 and x <= 700 and y >= 2100 and y <= 2300 then
			return "SKARA_ISLE", "スカラブレイ島"
		end
		return "MAINLAND", "ブリタニア本土"
	end

	if facet == 2 then
		if x <= 820 and y <= 580 then
			return "ILSH_VALOR", "武勇・ソーサラー盆地"
		elseif x > 820 and y <= 660 then
			return "ILSH_CHAOS_NORTH", "慈悲・カオス・砂漠盆地"
		elseif x <= 1020 and y > 580 and y <= 1220 then
			return "ILSH_HONOR_HUMILITY", "名誉・謙譲・ミスタス盆地"
		elseif x <= 1050 and y > 1220 then
			return "ILSH_HONESTY_SOUTH", "誠実・ウィスプ・南部盆地"
		else
			return "ILSH_SACRIFICE_SPIRIT", "献身・霊性・レイクシャイア盆地"
		end
	end

	if facet == 3 then
		if x >= 2050 and y <= 420 then
			return "MALAS_GRIMSWIND", "グリムズウィンド半島"
		elseif y < 820 then
			return "MALAS_NORTH", "マラス北部(ルナ側)"
		else
			return "MALAS_SOUTH", "マラス南部(アンブラ側)"
		end
	end

	if facet == 4 then
		if x >= 580 and x <= 900 and y >= 1040 and y <= 1400 then
			return "TOKUNO_MAKOTO", "マコト島"
		elseif x < 820 and y < 1080 then
			return "TOKUNO_HOMARE", "ホマレ島"
		else
			return "TOKUNO_ISAMU", "イサム島"
		end
	end

	if facet == 5 then
		if y < 2480 then
			return "EODON", "イオドーンの谷"
		else
			return "TERMUR_MAIN", "テルマー本土"
		end
	end

	return "MAINLAND", ""
end

-- Verbatim Reachability & Detour Route Calculator from Onion
function THN.CalcTeleportRoute(targetFacet, targetX, targetY, targetZone, spot)
	if not spot or spot.facet ~= targetFacet then
		return nil
	end

	local spotZone, spotZoneJP = THN.GetLandZone(spot.facet, spot.x, spot.y)
	local dx = targetX - spot.x
	local dy = targetY - spot.y
	local directDist  = math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
	local dirFromSpot = THN.GetDirectionString(dx, dy)
	local effDist     = directDist
	local note        = nil

	if targetFacet == 0 or targetFacet == 1 then
		if targetZone ~= spotZone then
			if (targetZone == "JHELOM_NORTH" and spotZone == "JHELOM_MAIN") then
				local d1 = math.sqrt((1408 - spot.x)^2 + (3824 - spot.y)^2)
				local d2 = math.sqrt((targetX - 1149)^2 + (targetY - 3687)^2)
				effDist     = math.floor(d1 + d2 + 25 + 0.5)
				dirFromSpot = THN.GetDirectionString(targetX - 1149, targetY - 3687)
				note        = "※北ジェローム転送パッド経由"
			elseif (targetZone == "SKARA_ISLE" and spotZone == "MAINLAND" and spot.x <= 900 and spot.y >= 1900 and spot.y <= 2350)
				or (targetZone == "MAINLAND" and spotZone == "SKARA_ISLE" and targetX <= 900 and targetY >= 1900 and targetY <= 2350)
			then
				effDist = directDist + 110
				note    = "※スカラブレイ渡し舟経由"
			else
				return nil
			end
		elseif targetZone == "MAINLAND" then
			if (spot.x < 1630 and targetX > 1720 and (spot.y < 1480 or targetY < 1480))
				or (spot.x > 1720 and targetX < 1630 and (spot.y < 1480 or targetY < 1480))
			then
				effDist = directDist + 320
				note    = "※山脈迂回あり"
			end
		end
	elseif targetFacet == 2 then
		if targetZone ~= spotZone then
			effDist = directDist + 480
			note    = "※別盆地(山脈通路経由)"
		end
	elseif targetFacet == 3 then
		if targetZone == spotZone then
			effDist = directDist
		elseif (targetZone == "MALAS_GRIMSWIND" and spotZone == "MALAS_NORTH")
			or (targetZone == "MALAS_NORTH" and spotZone == "MALAS_GRIMSWIND")
		then
			local d1 = math.sqrt((2103 - spot.x)^2 + (399 - spot.y)^2)
			local d2 = math.sqrt((targetX - 2103)^2 + (targetY - 399)^2)
			effDist = math.floor(d1 + d2 + 0.5)
			note    = "※吊り橋(2103,399)経由"
		else
			local d1 = math.sqrt((973 - spot.x)^2 + (811 - spot.y)^2)
			local d2 = math.sqrt((targetX - 973)^2 + (targetY - 811)^2)
			effDist     = math.floor(d1 + d2 + 0.5)
			dirFromSpot = THN.GetDirectionString(targetX - 973, targetY - 811)
			note        = "※中央の橋(973,811)経由"
		end
	elseif targetFacet == 4 then
		if targetZone ~= spotZone then
			return nil
		end
	elseif targetFacet == 5 then
		if targetZone ~= spotZone then
			return nil
		end
	end

	return {
		spot        = spot,
		dev         = spot.dev,
		devShort    = spot.devShort or THN.DeviceShortNames[spot.dev] or spot.dev,
		name        = spot.name,
		x           = spot.x,
		y           = spot.y,
		facet       = spot.facet,
		cmd         = spot.cmd,
		rune        = spot.rune,
		directDist  = directDist,
		effDist     = effDist,
		dirFromSpot = dirFromSpot,
		note        = note,
		zoneJP      = spotZoneJP,
	}
end

function THN.FindNearestTeleports(entry, maxCount)
	maxCount = maxCount or 3
	if not entry or not entry.x or not entry.y or entry.facet == nil then
		return {}, ""
	end

	local targetFacet = tonumber(entry.facet) or 1
	local targetX     = tonumber(entry.x) or 0
	local targetY     = tonumber(entry.y) or 0
	local targetZone, targetZoneJP = THN.GetLandZone(targetFacet, targetX, targetY)
	local devs = THN.Settings.Devices or {}
	local candidates = {}

	-- 1. Built-in TeleportDB devices
	for _, spot in ipairs(THN.TeleportDB) do
		if spot.facet == targetFacet and devs[spot.dev] ~= false then
			local route = THN.CalcTeleportRoute(targetFacet, targetX, targetY, targetZone, spot)
			if route then
				candidates[#candidates + 1] = route
			end
		end
	end

	-- 2. Scanned Runebook / Runic Atlas runes
	if THN.RefreshBackpackBooksCache then
		THN.RefreshBackpackBooksCache()
	end
	local hasCarriedRuneOnFacet = false
	for _, r in ipairs(THN.RuneEntries) do
		local bType = (r.bookType == "atlas") and "atlas" or "runebook"
		if r.facet == targetFacet and devs[bType] ~= false then
			if THN.IsRuneInBackpack and THN.IsRuneInBackpack(r) then
				hasCarriedRuneOnFacet = true
				break
			end
		end
	end

	for _, r in ipairs(THN.RuneEntries) do
		local bType = (r.bookType == "atlas") and "atlas" or "runebook"
		if r.facet == targetFacet and devs[bType] ~= false then
			local inBackpack = (THN.IsRuneInBackpack and THN.IsRuneInBackpack(r)) or false
			if not hasCarriedRuneOnFacet or inBackpack then
				local baseTag = (bType == "atlas") and "ルニックアトラス" or "ルーンブック"
				local bName   = tostring(r.bookName or "")
				if (bName == "" or bName == baseTag) and r.bookId and r.bookId > 0 and THN.BookNamesById and THN.BookNamesById[r.bookId] then
					bName      = THN.BookNamesById[r.bookId]
					r.bookName = bName
				end

				local posStr
				if bType == "atlas" then
					local sIdx    = tonumber(r.slotIndex) or 1
					local sideTag = (sIdx <= 8) and ("左" .. tostring(sIdx)) or ("右" .. tostring(sIdx - 8))
					local pSpread = tonumber(r.pageSpread) or 1
					posStr = (pSpread > 1) and string.format("P%d%s", pSpread, sideTag) or sideTag
				else
					posStr = string.format("#%d", tonumber(r.slotIndex) or 1)
				end

				local bShort
				if bName ~= "" and bName ~= baseTag then
					bShort = string.format("%s:%s(%s)", baseTag, bName, posStr)
				else
					bShort = string.format("%s(%s)", baseTag, posStr)
				end

				local candX = r.x
				local candY = r.y
				if targetZone == "T2A" and (targetFacet == 0 or targetFacet == 1) and r.t2aX and r.t2aY then
					candX = r.t2aX
					candY = r.t2aY
				end

				local spot = {
					facet    = r.facet,
					dev      = bType,
					devShort = bShort,
					name     = (r.name ~= "" and r.name) or string.format("ルーン#%d", tonumber(r.slotIndex) or 1),
					x        = candX,
					y        = candY,
					rune     = r,
				}
				local route = THN.CalcTeleportRoute(targetFacet, targetX, targetY, targetZone, spot)
				if route then
					candidates[#candidates + 1] = route
				end
			end
		end
	end

	table.sort(candidates, function(a, b)
		if a.effDist ~= b.effDist then
			return a.effDist < b.effDist
		end
		-- Prefer personal runes when distance is tied
		local aIsRune = (a.rune ~= nil) and 1 or 0
		local bIsRune = (b.rune ~= nil) and 1 or 0
		if aIsRune ~= bIsRune then
			return aIsRune > bIsRune
		end
		return tostring(a.name) < tostring(b.name)
	end)

	-- Deduplicate identical coordinates (keep highest priority route at same x,y)
	local unique = {}
	local seenXY = {}
	for _, c in ipairs(candidates) do
		local xyKey = string.format("%d:%d:%s", c.x, c.y, c.rune and "R" or "D")
		if not seenXY[xyKey] then
			seenXY[xyKey] = true
			unique[#unique + 1] = c
			if #unique >= maxCount then
				break
			end
		end
	end

	return unique, targetZoneJP
end

function THN.RecomputeRouteCandidates()
	local sel = THN.GetSelectedEntry()
	if not THN.Settings.Enabled or not sel or not sel.x or not sel.y or sel.facet == nil then
		THN.CurrentCandidates = {}
		THN.CurrentZoneJP     = sel and select(2, THN.GetLandZone(sel.facet or 1, sel.x or 0, sel.y or 0)) or ""
		THN.CandidateIndex    = 1
		return
	end
	local cands, zoneJP = THN.FindNearestTeleports(sel, 3)
	THN.CurrentCandidates = cands
	THN.CurrentZoneJP     = zoneJP or ""
	if THN.CandidateIndex < 1 or THN.CandidateIndex > math.max(1, #cands) then
		THN.CandidateIndex = 1
	end
end

----------------------------------------------------------------
-- 6. Home Rune Resolution & 1-Click Travel / Say Execution
----------------------------------------------------------------
function THN.MakeRuneKey(r)
	if not r then return "" end
	local bId = tonumber(r.bookId) or 0
	if bId > 0 then
		return string.format("%d:%d:%d", bId, tonumber(r.pageSpread) or 1, tonumber(r.slotIndex) or 1)
	end
	return string.format("%s:%s:%d:%d", tostring(r.bookType or "runebook"), tostring(r.bookName or ""), tonumber(r.pageSpread) or 1, tonumber(r.slotIndex) or 1)
end

function THN.IsHomeRuneName(name)
	local nm = TrimStr(tostring(name or ""))
	return nm:lower() == "home"
end

function THN.GetHomeRune()
	-- 1. Last scanned "HOME" rune key (must still match HOME name to exclude legacy manual picks)
	if THN.Settings.HomeRuneKey and THN.Settings.HomeRuneKey ~= "" then
		for _, r in ipairs(THN.RuneEntries) do
			if THN.IsHomeRuneName(r.name) then
				local legacyKey = string.format("%d:%d:%d", tonumber(r.bookId) or 0, tonumber(r.pageSpread) or 1, tonumber(r.slotIndex) or 1)
				if THN.MakeRuneKey(r) == THN.Settings.HomeRuneKey or legacyKey == THN.Settings.HomeRuneKey then
					return r
				end
			end
		end
	end
	-- 2. Fallback: last scanned rune whose trimmed name is exactly "HOME" (case-insensitive)
	for i = #THN.RuneEntries, 1, -1 do
		local r = THN.RuneEntries[i]
		if r and THN.IsHomeRuneName(r.name) then
			return r
		end
	end
	return nil
end

function THN.FormatHomeRuneStatus()
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local hr = THN.GetHomeRune()
	if not hr then
		return isEn
			and "Not set (Scan a rune named \"HOME\")"
			or "未登録(ルーンブック/アトラスに「HOME」で有効)"
	end
	local bookDesc
	if hr.bookType == "atlas" then
		local sideSlot = tonumber(hr.slotIndex) or 1
		local sideStr
		if isEn then
			sideStr = (sideSlot <= 8) and ("L" .. tostring(sideSlot)) or ("R" .. tostring(sideSlot - 8))
		else
			sideStr = (sideSlot <= 8) and ("左" .. tostring(sideSlot)) or ("右" .. tostring(sideSlot - 8))
		end
		local pSpread  = tonumber(hr.pageSpread) or 1
		if pSpread > 1 then
			sideStr = string.format("P%d%s", pSpread, sideStr)
		end
		local bName = (hr.bookName and hr.bookName ~= "") and hr.bookName or (isEn and "Runic Atlas" or "ルニックアトラス")
		bookDesc = string.format("%s(%s)", bName, sideStr)
	else
		local bName = (hr.bookName and hr.bookName ~= "") and hr.bookName or (isEn and "Runebook" or "ルーンブック")
		bookDesc = string.format("%s(#%d)", bName, tonumber(hr.slotIndex) or 1)
	end
	if isEn then
		return string.format("Registered [%s] \"%s\"", bookDesc, tostring(hr.name or "HOME"))
	end
	return string.format("登録済 [%s]「%s」", bookDesc, tostring(hr.name or "HOME"))
end

function THN.NotifyChat(msg)
	local fullW = W("[トレハンナビ] " .. tostring(msg or ""))
	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
	if WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, fullW, sysFilter)
	elseif TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", sysFilter, fullW)
	end
end

function THN.SendSpeechText(cmdStr)
	cmdStr = tostring(cmdStr or "")
	if cmdStr == "" then return end
	if SendChat and ChatSettings and ChatSettings.Channels and GameData and GameData.ChatData then
		local sayChan = GameData.ChatData.SAY or 1
		local chInfo  = ChatSettings.Channels[sayChan]
		local slash   = (chInfo and chInfo.serverCmd) or L"/say"
		pcall(SendChat, slash, W(" " .. cmdStr))
		return
	end
	if GameData and GameData.ChatData then
		GameData.ChatData.text = W(cmdStr)
		if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.SEND_CHAT_TEXT then
			pcall(BroadcastEvent, SystemData.Events.SEND_CHAT_TEXT)
		end
	end
end

local function GetPlayerTempSkill(skillId)
	if not WindowData or not WindowData.SkillDynamicData then return 0 end
	if not WindowData.SkillDynamicData[skillId] and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.SkillDynamicData.Type, skillId)
	end
	local s = WindowData.SkillDynamicData[skillId]
	return (s and tonumber(s.TempSkillValue)) or 0
end

local function ResolveEffectiveRecallKey(actionKey, state)
	if actionKey ~= "RECALL_SPELL" then
		return actionKey
	end
	local hasMageryData = (WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData[25] ~= nil)
	local magery = GetPlayerTempSkill(25)
	-- Trust explicit Recall button if Magery >= 20.0 or if SkillDynamicData[25] is not loaded yet
	if (not hasMageryData) or magery >= 200 then
		return "RECALL_SPELL"
	end
	if state and (tonumber(state.chargesCur) or 0) > 0 then
		if (not state.isAtlas) or (state.actionButtons and state.actionButtons["RECALL_CHARGE"]) then
			return "RECALL_CHARGE"
		end
	end
	if GetPlayerTempSkill(51) >= 150 then
		return "SACRED_JOURNEY"
	end
	return "RECALL_SPELL"
end

-- BUG-035: Rune name normalization & spread slot verification (Fail-Closed)
local function NormalizeRuneName(raw)
	if not raw then return "" end
	local s = (type(raw) == "wstring") and S(raw) or tostring(raw)
	s = s:gsub("<[^>]+>", "")
	s = TrimStr(s)
	return s:lower()
end

local function FindRuneSlotOnSpread(state, preferredSlot, expectedName)
	if not state or type(state.slots) ~= "table" then return nil end
	local expNorm = NormalizeRuneName(expectedName)
	local pref = tonumber(preferredSlot) or 0
	if expNorm == "" then
		local ps = pref >= 1 and state.slots[pref] or nil
		if ps and not ps.isEmpty then return pref end
		return nil
	end
	-- 1. Check preferredSlot first
	if pref >= 1 and state.slots[pref] and not state.slots[pref].isEmpty then
		if NormalizeRuneName(state.slots[pref].nameW) == expNorm then
			return pref
		end
	end
	-- 2. Otherwise search 1..16 on current spread for exact name match (resilient to rune reordering)
	local matchedIdx = nil
	for i = 1, 16 do
		local sl = state.slots[i]
		if sl and not sl.isEmpty and NormalizeRuneName(sl.nameW) == expNorm then
			matchedIdx = i
			break
		end
	end
	return matchedIdx
end

local function ClearRunebookManagerQueues(RB)
	if not RB then return end
	for _, st in ipairs({ RB.AtlasState, RB.RunebookState }) do
		if st then
			st.queuedPageAfterReopen   = nil
			st.queuedSelectAfterReopen = nil
			st.queuedActionAfterReopen = nil
			st.pendingActionKey        = nil
			st.pendingReopen           = nil
			-- BUG-229: Reset stale-gump & sync flags so freshly opened books are never skipped
			st.staleRawWin             = nil
			st.staleRawSig             = nil
			st.staleIgnoreUntil        = 0
			st.waitingForSelectSync    = false
			st.waitingForPageSync      = false
		end
	end
end

-- Drive Artemis.RunebookManager (or LegacyRunebook fallback) to cast Recall / Gate / Sacred Journey
function THN.ExecuteRuneCast(rune, actionKey)
	if not rune then
		THN.NotifyChat("対象のルーンが見つかりません。[設定] からルーン読取を実行してください。")
		return
	end

	local RB           = Artemis and Artemis.RunebookManager
	local isAtlas      = (rune.bookType == "atlas")
	local bookId       = tonumber(rune.bookId) or 0
	local targetSpread = tonumber(rune.pageSpread) or 1
	local targetSlot   = tonumber(rune.slotIndex) or 1

	-- BUG-035: Clear stale queued actions in RunebookManager so they never collide with PendingCast
	ClearRunebookManagerQueues(RB)

	-- Pre-register Magery(25) & Chivalry(51) so skill checks are ready
	GetPlayerTempSkill(25)
	GetPlayerTempSkill(51)

	local origBookId = bookId
	THN.RefreshBackpackBooksCache(true)

	local now = THN.Clock or 0
	-- BUG-038 Priority 1: Check already-open Runebook / Runic Atlas FIRST before any ownership fallback!
	local openState = RB and (isAtlas and RB.AtlasState or RB.RunebookState) or nil
	local openBookId = openState and THN.ResolveBookIdFromState(openState, isAtlas) or 0
	local openHasRaw = openState and openState.rawWindowName and DoesWindowNameExist(openState.rawWindowName)
	local sameOpenBook = false
	if openHasRaw then
		if origBookId > 0 and openBookId == origBookId then
			sameOpenBook = true
			bookId = origBookId
		elseif origBookId > 0 and openBookId <= 0 then
			-- BUG-238: Rescue already-open uncached/sub-bag/house book when openBookId == 0
			local matchedOnSpread = (FindRuneSlotOnSpread(openState, targetSlot, rune.name) ~= nil)
			local matchedRecent = (isAtlas and ((RB and RB.LastUsedAtlasId == origBookId) or THN.LastUsedAtlasId == origBookId))
				or ((not isAtlas) and ((RB and RB.LastUsedRunebookId == origBookId) or THN.LastUsedBookId == origBookId))
			if matchedOnSpread or matchedRecent then
				sameOpenBook = true
				bookId = origBookId
			end
		elseif origBookId <= 0 and FindRuneSlotOnSpread(openState, targetSlot, rune.name) ~= nil then
			sameOpenBook = true
			if openBookId > 0 then bookId = openBookId end
		end
	end

	-- BUG-038 Priority 2 & 3: Ownership resolution when book is not already open
	if not sameOpenBook then
		if origBookId > 0 then
			local inCache = (THN.BackpackBookIds and THN.BackpackBookIds[origBookId] ~= nil)
			local hasItem = (DoesPlayerHaveItem and DoesPlayerHaveItem(origBookId) == true)
			if inCache or hasItem then
				bookId = origBookId
			elseif IsValidObject and IsValidObject(origBookId) == true and DoesPlayerHaveItem and DoesPlayerHaveItem(origBookId) == false then
				-- Confirmed NOT in player's inventory (e.g. stored in bank/house) -> strict name lookup first,
				-- BUG-229: allow locked-down house book within 2 tiles of player as origBookId!
				local foundId = THN.FindBookIdInBackpack and THN.FindBookIdInBackpack(isAtlas and "atlas" or "runebook", rune.bookName) or 0
				if foundId > 0 then
					bookId      = foundId
					rune.bookId = foundId
				else
					local nearDist = -1
					if GetDistanceFromPlayer then
						local okD, rawD = pcall(GetDistanceFromPlayer, origBookId)
						if okD and tonumber(rawD) then nearDist = tonumber(rawD) end
					end
					if nearDist >= 0 and nearDist <= 2 then
						bookId = origBookId
					else
						bookId = 0
					end
				end
			else
				-- Possibly inside an unopened sub-bag after login: try name lookup, else preserve exact origBookId serial!
				local foundId = THN.FindBookIdInBackpack and THN.FindBookIdInBackpack(isAtlas and "atlas" or "runebook", rune.bookName) or 0
				if foundId > 0 then
					bookId      = foundId
					rune.bookId = foundId
				else
					bookId = origBookId
				end
			end
		else
			local foundId = THN.FindBookIdInBackpack and THN.FindBookIdInBackpack(isAtlas and "atlas" or "runebook", rune.bookName) or 0
			bookId = (foundId > 0) and foundId or 0
			if bookId > 0 then rune.bookId = bookId end
		end
	end

	if RB and sameOpenBook then
		local st = openState
		local isVisibleOpen = (st and st.winName and DoesWindowNameExist(st.winName) and WindowGetShowing(st.winName)) == true

		if sameOpenBook then
			if not isAtlas then
				-- Normal Runebook: verify rune name matches before casting!
				local matchedSlot = FindRuneSlotOnSpread(st, targetSlot, rune.name)
				if not matchedSlot then
					THN.NotifyChat(string.format("「%s」がルーンブック内に見つからないため転送を中止しました。再度ルーン読取を実行してください。", tostring(rune.name or "")))
					return
				end
				local effAction = ResolveEffectiveRecallKey(actionKey, st)
				if LegacyRunebook and LegacyRunebook.selectRuneType then
					LegacyRunebook.selectRuneType[st.rawWindowName] = matchedSlot
					LegacyRunebook.CurrentSelection = matchedSlot
				end
				st.selectedSlot = matchedSlot
				THN.PendingCast = nil
				if not isVisibleOpen and THN.ArmSilentBookSuppress then
					THN.ArmSilentBookSuppress(false, 0.45)
				end
				pcall(RB.OnActionClicked, st, effAction)
				return
			else
				-- Runic Atlas: delegate through Fail-Closed StepPendingCast state machine!
				local atStart = (st.actionButtons and st.actionButtons["PREV_PAGE"] == nil) or false
				THN.PendingCast = {
					rune            = rune,
					bookId          = bookId,
					actionKey       = actionKey,
					silentBook      = (not isVisibleOpen),
					syncedStart     = atStart,
					spreadIdx       = atStart and 1 or nil,
					searchMode      = false,
					searchPagesLeft = 0,
					waitAction      = nil,
					fromRawWin      = nil,
					fromSpreadSig   = nil,
					fromUpdateSeq   = nil,
					actionSentAt    = 0,
					selectAttempts  = 0,
					retryCount      = 0,
					rawUseRetried   = false,
					reopenCount     = 0,
					gumpReady       = true,
					gumpState       = st,
					nextStepAt      = now,
					expireAt        = 12.0,
				}
				THN.StepPendingCast(0)
				return
			end
		end
	end

	-- Book is not currently open: queue Fail-Closed PendingCast and open the book
	if bookId > 0 then
		-- BUG-238: Only clear lastSignature when no other book gump is currently open (avoid false re-parse of old book)
		if openState and not openHasRaw then
			openState.lastSignature = ""
		end
		THN.PendingCast = {
			rune            = rune,
			bookId          = bookId,
			actionKey       = actionKey,
			silentBook      = true,
			syncedStart     = false,
			spreadIdx       = nil,
			searchMode      = false,
			searchPagesLeft = 0,
			waitAction      = "open",
			fromRawWin      = openHasRaw and openState.rawWindowName or nil,
			fromSpreadSig   = nil,
			fromUpdateSeq   = (RB and isAtlas and RB.AtlasState and RB.AtlasState.updateSeq) or nil,
			actionSentAt    = now,
			selectAttempts  = 0,
			retryCount      = 0,
			rawUseRetried   = false,
			reopenCount     = 0,
			gumpReady       = false,
			gumpState       = nil,
			nextStepAt      = now + 0.08,
			expireAt        = 12.0,
		}
		THN.TrackItemUseForBooks(bookId)
		-- BUG-229: Explicitly record known book type/id even if WindowData.ObjectInfo[bookId] is uncached (sub-bag / house book)
		local rbNow = (Interface and Interface.TimeSinceLogin) or 0
		if isAtlas then
			THN.LastUsedAtlasId   = bookId
			THN.LastUsedAtlasTime = now
			THN.LastUsedBookTime  = -999
			if RB then
				RB.LastUsedItemId       = bookId
				RB.LastUsedItemTime     = rbNow
				RB.LastUsedAtlasId      = bookId
				RB.LastUsedAtlasTime    = rbNow
				RB.LastUsedRunebookTime = -999
			end
		else
			THN.LastUsedBookId    = bookId
			THN.LastUsedBookTime  = now
			THN.LastUsedAtlasTime = -999
			if RB then
				RB.LastUsedItemId       = bookId
				RB.LastUsedItemTime     = rbNow
				RB.LastUsedRunebookId   = bookId
				RB.LastUsedRunebookTime = rbNow
				RB.LastUsedAtlasTime    = -999
			end
		end
		local rawUse = THN._OrigUserActionUseItem or UserActionUseItem
		if rawUse then
			pcall(rawUse, bookId, false)
			THN.NotifyChat(string.format("「%s」へ移動しています...", tostring(rune.name or "")))
		end
	else
		THN.NotifyChat(string.format("「%s」の本がバックパックに見つからないため転送を中止しました。本を所持した状態で再度ルーン読取を実行してください。", tostring(rune.name or "")))
	end
end

function THN.GetActiveCandidate()
	local cands = THN.CurrentCandidates or {}
	if #cands == 0 then return nil end
	local idx = math.max(1, math.min(#cands, tonumber(THN.CandidateIndex) or 1))
	return cands[idx], idx
end

function THN.OnRecallClicked()
	local cand = THN.GetActiveCandidate()
	if not cand or not cand.rune then
		THN.NotifyChat("現在選択中の転送候補はルーンではありません（転送装置またはSayコマンドをご利用ください）。")
		return
	end
	THN.RunwayPaused = false
	THN.ExecuteRuneCast(cand.rune, "RECALL_SPELL")
end

function THN.OnGateClicked()
	local cand = THN.GetActiveCandidate()
	if not cand or not cand.rune then
		THN.NotifyChat("現在選択中の転送候補はルーンではありません。")
		return
	end
	THN.RunwayPaused = false
	THN.ExecuteRuneCast(cand.rune, "GATE_TRAVEL")
end

function THN.OnJourneyClicked()
	local cand = THN.GetActiveCandidate()
	if not cand or not cand.rune then
		THN.NotifyChat("現在選択中の転送候補はルーンではありません。")
		return
	end
	THN.RunwayPaused = false
	THN.ExecuteRuneCast(cand.rune, "SACRED_JOURNEY")
end

function THN.OnSayClicked()
	local cand = THN.GetActiveCandidate()
	if not cand or not cand.cmd or cand.cmd == "" then
		THN.NotifyChat("現在選択中の転送候補には音声コマンドがありません。")
		return
	end
	THN.RunwayPaused = false
	THN.SendSpeechText(cand.cmd)
end

function THN.OnHomeTravelClicked(actionKey)
	local hr = THN.GetHomeRune()
	if not hr then
		local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		THN.NotifyChat(isEn
			and "Home rune not found. Scan a Runebook or Runic Atlas containing a rune named \"HOME\"."
			or "自宅ルーンが見つかりません。ルーンブックまたはルニックアトラスに「HOME」の名前のルーンを登録して読み取ってください。")
		return
	end
	-- BUG-036: Pause runway guide when returning home
	THN.RunwayPaused = true
	if THN.HideRunwayGuide then THN.HideRunwayGuide(true) end
	THN.ExecuteRuneCast(hr, actionKey)
end

----------------------------------------------------------------
-- 7. Runebook & Runic Atlas Scanner (Supports Artemis.RunebookManager & LegacyRunebook)
----------------------------------------------------------------
THN.BookNamesById           = THN.BookNamesById           or {}
THN.BackpackBookIds         = THN.BackpackBookIds         or {}
THN.AtlasSlotFacetCache     = THN.AtlasSlotFacetCache     or {}
THN.FinishedAtlasBooks       = THN.FinishedAtlasBooks      or {}
THN.LastAnnouncedRunebookSig = ""
THN.LastAnnouncedRunebookWin = ""
THN.LastAnnouncedRunebookAt  = -999
THN.LastPolledRunebookSig    = ""
THN.LastUsedBookId          = 0
THN.LastUsedBookName        = ""
THN.LastUsedBookTime        = -999
THN.LastUsedAtlasId         = 0
THN.LastUsedAtlasName       = ""
THN.LastUsedAtlasTime       = -999
THN.LastUsedItemId          = 0
THN.LastUsedItemTime        = -999
THN.LastLoggedUseId         = 0
THN.LastLoggedUseTime       = -999
THN.ScanStatus              = nil

-- Scrollable Scan Reading Log Ring Buffer (bounded at THN.MAX_SCAN_LOGS)
THN.ScanLogs                = THN.ScanLogs or {}
THN.LogScrollOffset         = THN.LogScrollOffset or 0
THN.LogAutoFollow           = (THN.LogAutoFollow ~= false)

local SCAN_LOG_COLORS = {
	info     = { r = 205, g = 222, b = 242 },
	step     = { r = 130, g = 228, b = 255 },
	ok       = { r = 140, g = 248, b = 175 },
	complete = { r = 255, g = 225, b = 95  },
	warn     = { r = 255, g = 178, b = 105 },
	muted    = { r = 165, g = 182, b = 204 },
}

local function FormatLogTimestamp()
	local sec = math.max(0, math.floor(tonumber(THN.Clock) or tonumber(Interface and Interface.TimeSinceLogin) or 0))
	local m = math.floor(sec / 60) % 100
	local s = sec % 60
	return string.format("%02d:%02d", m, s)
end

function THN.AddScanLog(level, msg, skipRefresh)
	local text = tostring(msg or "")
	if text == "" then return end
	THN.ScanLogs = THN.ScanLogs or {}
	local entry = {
		level = level or "info",
		time  = FormatLogTimestamp(),
		text  = text,
	}
	if #THN.ScanLogs >= (THN.MAX_SCAN_LOGS or 250) then
		table.remove(THN.ScanLogs, 1)
		if (THN.LogScrollOffset or 0) > 0 then
			THN.LogScrollOffset = THN.LogScrollOffset - 1
		end
	end
	THN.ScanLogs[#THN.ScanLogs + 1] = entry
	if THN.LogAutoFollow ~= false then
		THN.LogScrollOffset = math.max(0, #THN.ScanLogs - (THN.LOG_VISIBLE_ROWS or 8))
	end
	if not skipRefresh and THN.SettingsBuilt and DoesWindowNameExist(THN.SET_WIN_NAME) and THN.RefreshSettingsLogUI then
		pcall(THN.RefreshSettingsLogUI)
	end
end

function THN.ClearScanLogs()
	THN.ScanLogs        = {}
	THN.LogScrollOffset = 0
	THN.LogAutoFollow   = true
	THN.AddScanLog("muted", "ログを消去しました。[ルーン読取:開始] を押して本を開くと詳細な読み取り履歴が表示されます。", true)
	if THN.SettingsBuilt and DoesWindowNameExist(THN.SET_WIN_NAME) and THN.RefreshSettingsLogUI then
		pcall(THN.RefreshSettingsLogUI)
	end
end

function THN.ScrollScanLog(deltaLines)
	deltaLines = tonumber(deltaLines) or 0
	local total   = #(THN.ScanLogs or {})
	local visRows = THN.LOG_VISIBLE_ROWS or 8
	local maxOff  = math.max(0, total - visRows)
	local curOff  = tonumber(THN.LogScrollOffset) or 0
	local newOff  = math.max(0, math.min(maxOff, curOff + deltaLines))
	THN.LogScrollOffset = newOff
	THN.LogAutoFollow   = (newOff >= maxOff)
	if THN.SettingsBuilt and DoesWindowNameExist(THN.SET_WIN_NAME) and THN.RefreshSettingsLogUI then
		pcall(THN.RefreshSettingsLogUI)
	end
end

function THN.ScrollScanLogToRatio(ratio)
	ratio = math.max(0.0, math.min(1.0, tonumber(ratio) or 0.0))
	local total   = #(THN.ScanLogs or {})
	local visRows = THN.LOG_VISIBLE_ROWS or 8
	local maxOff  = math.max(0, total - visRows)
	local newOff  = math.floor(maxOff * ratio + 0.5)
	THN.LogScrollOffset = math.max(0, math.min(maxOff, newOff))
	THN.LogAutoFollow   = (THN.LogScrollOffset >= maxOff)
	if THN.SettingsBuilt and DoesWindowNameExist(THN.SET_WIN_NAME) and THN.RefreshSettingsLogUI then
		pcall(THN.RefreshSettingsLogUI)
	end
end

function THN.OnSettingsMouseWheel(_, _, delta)
	delta = tonumber(delta) or 0
	if delta > 0 then
		THN.ScrollScanLog(-3)
	elseif delta < 0 then
		THN.ScrollScanLog(3)
	end
end

function THN.SetScanStatus(mode, title, line1, line2)
	THN.ScanStatus = {
		mode  = mode or "idle",
		title = tostring(title or ""),
		line1 = tostring(line1 or ""),
		line2 = tostring(line2 or ""),
		at    = THN.Clock or 0,
	}
	if THN.SettingsBuilt and DoesWindowNameExist(THN.SET_WIN_NAME) and THN.RefreshSettingsUI then
		pcall(THN.RefreshSettingsUI)
	end
end

local function HasT2AKeyword(str)
	if not str or str == "" then return false end
	local s   = tostring(str)
	local low = s:lower()
	return (low:find("t2a", 1, true) ~= nil)
		or (s:find("ロストランド", 1, true) ~= nil)
		or (low:find("lost land", 1, true) ~= nil)
		or (s:find("デルシア", 1, true) ~= nil)
		or (low:find("delucia", 1, true) ~= nil)
		or (s:find("パプア", 1, true) ~= nil)
		or (low:find("papua", 1, true) ~= nil)
end

local function ParseFacetKeyword(str)
	if not str or str == "" then return nil end
	local s   = tostring(str)
	local low = s:lower()
	if s:find("フェルッカ", 1, true) or low:find("felucca", 1, true) then return 0 end
	if s:find("トランメル", 1, true) or low:find("trammel", 1, true) then return 1 end
	if s:find("イルシェナー", 1, true) or low:find("ilshenar", 1, true) then return 2 end
	if s:find("マラス", 1, true) or low:find("malas", 1, true) then return 3 end
	if s:find("徳之", 1, true) or s:find("トクノ", 1, true) or low:find("tokuno", 1, true) then return 4 end
	if s:find("テルマー", 1, true) or s:find("イオドーン", 1, true) or low:find("ter mur", 1, true) or low:find("eodon", 1, true) then return 5 end
	return nil
end

function THN.RunebookHueToFacet(hue, runeName, bookName)
	local runeF = ParseFacetKeyword(runeName)
	local h     = tonumber(hue)
	if h == 81 then
		return 0 -- Felucca
	elseif h == 10 then
		return (runeF == 2) and 2 or 1 -- Trammel (server Hue 10; Ilshenar shares hue 10 only when explicitly named)
	elseif h == 1102 then
		return 3 -- Malas (server Hue 1102)
	elseif h == 1154 then
		return 4 -- Tokuno
	elseif h == 1645 then
		return 5 -- Ter Mur / Eodon
	end
	if runeF ~= nil then
		return runeF
	end
	local bookF = ParseFacetKeyword(bookName)
	if bookF ~= nil then
		return bookF
	end
	return 1
end

function THN.ClassifyAtlasRGBToFacet(r, g, b)
	r = tonumber(r)
	g = tonumber(g)
	b = tonumber(b)
	if not r or not g or not b then
		return nil, false
	end
	-- Selected crimson/orange-red highlight in Runic Atlas Gump 498
	if r >= 115 and g <= 56 and b <= 45 and r > (g * 2.2) then
		return nil, true
	end
	if (r <= 15 and g <= 15 and b <= 15) or (r >= 235 and g >= 235 and b >= 235) then
		return nil, false
	end
	if g >= 40 and b >= 40 and r < (g - 20) and math.abs(g - b) <= 45 then
		return 0, false -- Felucca Teal
	elseif g >= 35 and g > (r + 20) and g > (b + 20) then
		return 4, false -- Tokuno Green
	elseif b >= 130 and g >= 55 and r < 60 and b > (g + 35) then
		return 5, false -- Ter Mur Sky Blue
	elseif (b >= 95 and r >= 40 and g < 60) or (b >= 90 and b > (g + 30) and r <= 125) then
		return 1, false -- Trammel Purple/Blue
	elseif (math.abs(r - g) <= 18 and math.abs(g - b) <= 18 and r >= 35 and r <= 180)
		or (r >= 55 and g >= 25 and b < 45)
	then
		return 3, false -- Malas Gray/Brown
	end
	return nil, false
end

function THN.NormalizeSextantString(str)
	if not str or str == "" then
		return ""
	end
	local s = (type(str) == "wstring") and THN.WToUTF8(str) or tostring(str)
	local norm = s:gsub("<[^>]+>", "")
	norm = norm:gsub("\194\176", "o ") -- UTF-8 '°' (U+00B0)
	norm = norm:gsub("\194\186", "o ") -- UTF-8 'º' (U+00BA)
	norm = norm:gsub("度", "o ")
	norm = norm:gsub("゜", "o ")
	norm = norm:gsub("分", "'")
	norm = norm:gsub("’", "'")
	norm = norm:gsub("‘", "'")
	norm = norm:gsub("′", "'")
	if norm:find("北", 1, true) or norm:find("南", 1, true) or norm:find("東", 1, true) or norm:find("西", 1, true) then
		norm = norm:gsub("北緯", "N ")
		norm = norm:gsub("南緯", "S ")
		norm = norm:gsub("東経", "E ")
		norm = norm:gsub("西経", "W ")
		norm = norm:gsub("北", "N")
		norm = norm:gsub("南", "S")
		norm = norm:gsub("東", "E")
		norm = norm:gsub("西", "W")
	end
	return TrimStr(norm)
end

function THN.ParseSextantComponents(str)
	if not str or str == "" then
		return nil
	end
	local raw = (type(str) == "wstring") and THN.WToUTF8(str) or tostring(str)
	if raw:find("%d+%s*/%s*%d+") then
		return nil
	end
	local norm = THN.NormalizeSextantString(raw)
	if norm == "" then
		return nil
	end
	-- 1. Both latitude & longitude have degrees + minutes: e.g. "14o 32'S, 55o 12'E"
	local d1, m1, dir1, d2, m2, dir2 = norm:match("(%d+)%s*[oO%.%:]+%s*(%d+)%s*'*%s*([NnSs])[,%s]+(%d+)%s*[oO%.%:]+%s*(%d+)%s*'*%s*([EeWw])")
	if d1 and m1 and dir1 and d2 and m2 and dir2 then
		return tonumber(d1), tonumber(m1), dir1:upper(), tonumber(d2), tonumber(m2), dir2:upper()
	end
	-- 2. Latitude has degrees only (minutes == 0), longitude has degrees + minutes: e.g. "14o S, 55o 12'E"
	d1, dir1, d2, m2, dir2 = norm:match("(%d+)%s*[oO%.%:]+%s*'*%s*([NnSs])[,%s]+(%d+)%s*[oO%.%:]+%s*(%d+)%s*'*%s*([EeWw])")
	if d1 and dir1 and d2 and m2 and dir2 then
		return tonumber(d1), 0, dir1:upper(), tonumber(d2), tonumber(m2), dir2:upper()
	end
	-- 3. Latitude has degrees + minutes, longitude has degrees only (minutes == 0): e.g. "14o 32'S, 55o E"
	d1, m1, dir1, d2, dir2 = norm:match("(%d+)%s*[oO%.%:]+%s*(%d+)%s*'*%s*([NnSs])[,%s]+(%d+)%s*[oO%.%:]+%s*'*%s*([EeWw])")
	if d1 and m1 and dir1 and d2 and dir2 then
		return tonumber(d1), tonumber(m1), dir1:upper(), tonumber(d2), 0, dir2:upper()
	end
	-- 4. Both latitude & longitude have degrees only (minutes == 0): e.g. "14o S, 55o E"
	d1, dir1, d2, dir2 = norm:match("(%d+)%s*[oO%.%:]+%s*'*%s*([NnSs])[,%s]+(%d+)%s*[oO%.%:]+%s*'*%s*([EeWw])")
	if d1 and dir1 and d2 and dir2 then
		return tonumber(d1), 0, dir1:upper(), tonumber(d2), 0, dir2:upper()
	end
	return nil
end

function THN.ConvertRuneSextantToXY(coordStr, facet, runeName, bookName)
	coordStr = TrimStr(coordStr)
	if coordStr == "" then
		return nil, nil, nil, nil
	end
	local f = tonumber(facet) or 1
	local d1, m1, dir1, d2, m2, dir2 = THN.ParseSextantComponents(coordStr)

	local x, y       = nil, nil
	local t2aX, t2aY = nil, nil

	if d1 and m1 and dir1 and d2 and m2 and dir2 then
		x, y = THN.SextantToXY(d1, m1, dir1, d2, m2, dir2, f, false)

		-- Also compute Lost Lands (T2A) inverse coordinates on Felucca/Trammel
		if f == 0 or f == 1 then
			local absLat   = d1 + (m1 / 60.0)
			local absLong  = d2 + (m2 / 60.0)
			local signLat  = (dir1 == "N") and -absLat or absLat
			local signLong = (dir2 == "W") and -absLong or absLong
			local candTX   = math.floor(6144 + (signLong * 5120.0 / 360.0) + 0.5)
			local candTY   = math.floor(3112 + (signLat  * 4096.0 / 360.0) + 0.5)
			if candTX >= 5120 and candTX <= 6143 and candTY >= 2304 and candTY <= 4095 then
				t2aX = candTX
				t2aY = candTY
			end
		end
	else
		x, y = THN.ParseCoordsFromString(coordStr, f)
	end

	if t2aX and t2aY and (HasT2AKeyword(runeName) or HasT2AKeyword(bookName)) then
		x = t2aX
		y = t2aY
	end

	return x, y, t2aX, t2aY
end

local BOOK_TITLE_IGNORE_TIDS = {
	[1038021] = true, -- blessed
	[1072788] = true, -- weight
	[1072789] = true, -- weight
	[1061119] = true, -- charges
	[1061120] = true, -- max charges
	[1060636] = true, -- exceptional
	[1050043] = true, -- crafted by
	[1153540] = true, -- rune count / max
	[1076228] = true, -- insured
}

-- BUG-576 (ML-01/ML-02): Safe immediate release helpers for temporary ObjectInfo & ItemProperties registrations
local function SafeReleaseTempObjInfo(itemId, wasObjReg)
	if not wasObjReg and itemId and itemId > 0 and UnregisterWindowData and WindowData and WindowData.ObjectInfo then
		if not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(itemId) then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, itemId)
		end
	end
end

local function SafeReleaseTempItemProps(itemId, wasPropReg)
	if not wasPropReg and itemId and itemId > 0 and UnregisterWindowData and WindowData and WindowData.ItemProperties then
		local isHover  = (WindowData.ItemProperties.CurrentHover == itemId)
		local isPinned = (THN.IsPinnedOplMap and THN.IsPinnedOplMap(itemId))
			or (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(itemId))
		if not isHover and not isPinned then
			pcall(UnregisterWindowData, WindowData.ItemProperties.Type, itemId)
		end
	end
end

function THN.GetBookItemTitle(bookId, fallbackTitle)
	local defaultLbl = tostring(fallbackTitle or "ルーンブック")
	bookId = tonumber(bookId) or 0
	if bookId <= 0 then
		return defaultLbl
	end
	THN.BookNamesById = THN.BookNamesById or {}

	local wasObjReg  = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[bookId] ~= nil)
	local wasPropReg = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[bookId] ~= nil)
	if WindowData and RegisterWindowData then
		if WindowData.ObjectInfo and not wasObjReg then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, bookId)
		end
		if WindowData.ItemProperties and not wasPropReg then
			pcall(RegisterWindowData, WindowData.ItemProperties.Type, bookId)
		end
	end

	local ignoreTids = BOOK_TITLE_IGNORE_TIDS

	local props = ItemProperties and ItemProperties.GetObjectPropertiesArray and ItemProperties.GetObjectPropertiesArray(bookId, "THN_GetBookItemTitle")
	local pList = props and props.PropertiesList
	if not pList and ItemProperties and ItemProperties.GetObjectProperties then
		local ok, arr = pcall(ItemProperties.GetObjectProperties, bookId, nil, "THN_GetBookItemTitle")
		if ok and type(arr) == "table" then
			pList = arr
		end
	end

	local resolved = nil
	if type(pList) == "table" then
		for i = 1, #pList do
			local tid   = (props and props.PropertiesTids and tonumber(props.PropertiesTids[i])) or 0
			local lineW = pList[i]
			if lineW and not ignoreTids[tid] then
				local s = TrimStr(THN.WToUTF8(lineW):gsub("<[^>]+>", ""))
				s = s:gsub("^ルニックアトラス[%s:：%-]*", "")
				s = s:gsub("^ルーンブック[%s:：%-]*", "")
				s = s:gsub("^[Aa]%s+[Rr]unic%s+[Aa]tlas[%s:：%-]*", "")
				s = s:gsub("^[Rr]unic%s+[Aa]tlas[%s:：%-]*", "")
				s = s:gsub("^[Aa]%s+[Rr]unebook[%s:：%-]*", "")
				s = s:gsub("^[Rr]unebook[%s:：%-]*", "")
				s = TrimStr(s)
				local low = s:lower()
				if s ~= ""
					and s ~= "ルーンブック"
					and s ~= "ルニックアトラス"
					and low ~= "runebook"
					and low ~= "a runebook"
					and low ~= "runic atlas"
					and low ~= "a runic atlas"
					and low ~= "blessed"
					and low ~= "insured"
					and low ~= "exceptional"
					and not s:find("^ブレス")
					and not s:find("^祝福")
					and not s:find("^保険")
					and not s:find("^高品質")
					and not s:find("^重量")
					and not low:find("^weight")
					and not s:find("チャージ")
					and not low:find("charge")
					and not s:find("作成者")
					and not low:find("crafted by")
					and not s:find("^%d+%s*/%s*%d+$")
				then
					THN.BookNamesById[bookId] = s
					resolved = s
					break
				end
			end
		end
	end

	SafeReleaseTempObjInfo(bookId, wasObjReg)
	SafeReleaseTempItemProps(bookId, wasPropReg)
	return resolved or THN.BookNamesById[bookId] or defaultLbl
end

function THN.ClassifyBookOrAtlasObject(itemId)
	itemId = tonumber(itemId) or 0
	if itemId <= 0 then return false, false end

	if THN.BackpackBookIds and THN.BackpackBookIds[itemId] then
		local cachedType = THN.BackpackBookIds[itemId]
		if cachedType == "atlas" then
			return true, false
		elseif cachedType == "runebook" then
			return false, true
		end
	end

	-- BUG-576 (ML-01/ML-02): Check ObjectInfo FIRST; never register ItemProperties for non-book items!
	local wasObjReg = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId] ~= nil)
	if not wasObjReg and WindowData and WindowData.ObjectInfo and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, itemId)
	end
	local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
	local oType = oInfo and tonumber(oInfo.objectType) or 0
	SafeReleaseTempObjInfo(itemId, wasObjReg)
	if oType == 39958 or oType == 39959 then
		return true, false
	elseif oType == 8901 then
		return false, true
	elseif oType > 0 then
		return false, false
	end

	local RB = Artemis and Artemis.RunebookManager
	if RB and RB.ClassifyBookItem then
		local rbKind = RB.ClassifyBookItem(itemId)
		if rbKind == "atlas" then
			return true, false
		elseif rbKind == "runebook" then
			return false, true
		elseif rbKind == "other" then
			return false, false
		end
	elseif RB and RB.GetItemObjectType then
		local rbType = tonumber(RB.GetItemObjectType(itemId)) or 0
		if rbType == 39958 or rbType == 39959 then
			return true, false
		elseif rbType == 8901 then
			return false, true
		elseif rbType > 0 then
			return false, false
		end
	end

	local wasPropReg = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[itemId] ~= nil)
	if not wasPropReg and WindowData and WindowData.ItemProperties and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ItemProperties.Type, itemId)
	end
	local isAtlasRes, isBookRes = false, false
	local props = ItemProperties and ItemProperties.GetObjectPropertiesArray and ItemProperties.GetObjectPropertiesArray(itemId, "THN_ClassifyBook")
	if props and props.PropertiesList then
		for i = 1, #props.PropertiesList do
			local tid = props.PropertiesTids and tonumber(props.PropertiesTids[i]) or 0
			if tid == 1156443 or tid == 1070966 or tid == 1153540 then
				isAtlasRes = true
				break
			elseif tid == 1041267 or tid == 1028901 then
				isBookRes = true
				break
			end
			local s = THN.WToUTF8(props.PropertiesList[i]):lower()
			if s:find("runic atlas", 1, true) or s:find("ルニックアトラス", 1, true) then
				isAtlasRes = true
				break
			elseif s:find("runebook", 1, true) or s:find("ルーンブック", 1, true) then
				isBookRes = true
				break
			end
		end
	end
	SafeReleaseTempItemProps(itemId, wasPropReg)
	return isAtlasRes, isBookRes
end

local function IsInvalidAtlasRuneName(s)
	s = TrimStr(tostring(s or ""):gsub("<[^>]+>", ""))
	if s == "" then return true end
	local low = s:lower()
	if low == "empty"
		or low == "nowhere"
		or s == "空"
		or s == "空き"
		or s:find("本の名前変更", 1, true)
		or s:find("書名変更", 1, true)
		or low:find("rename book", 1, true)
		or s:find("ルーンの名前変更", 1, true)
		or s:find("名前を変更", 1, true)
		or low:find("rename rune", 1, true)
		or s:find("デフォルト", 1, true)
		or low:find("set default", 1, true)
		or s:find("ルーンの取り外し", 1, true)
		or s:find("ルーンを取る", 1, true)
		or low:find("drop rune", 1, true)
		or s == "上へ" or s:find("上へ移動", 1, true) or low == "move up"
		or s == "下へ" or s:find("下へ移動", 1, true) or low == "move down"
		or s == "リコール" or s:find("^リコール%s*[%(（]") or low == "recall" or low:find("^recall%s*[%(（]")
		or s == "ゲートトラベル" or low:find("^gate travel")
		or s == "神聖な旅" or low:find("^sacred journey")
	then
		return true
	end
	return false
end

local function IsValidSextantCoordsText(cText)
	cText = TrimStr(tostring(cText or ""):gsub("<[^>]+>", ""))
	if cText == "" then return false end
	if cText:lower() == "nowhere" then return false end
	if THN.ParseSextantComponents(cText) ~= nil then
		return true
	end
	local px, py = THN.ParseCoordsFromString(cText, 1)
	return (px ~= nil and py ~= nil)
end

local function BuildAtlasSpreadSig(state)
	if not state or type(state.slots) ~= "table" then
		return "", 0
	end
	local parts = {}
	local nonEmpty = 0
	for i = 1, 16 do
		local sl = state.slots[i]
		if sl and not sl.isEmpty then
			local nm = TrimStr(S(sl.nameW or L""):gsub("<[^>]+>", ""))
			if not IsInvalidAtlasRuneName(nm) then
				nonEmpty = nonEmpty + 1
				parts[#parts + 1] = tostring(i) .. ":" .. nm
			end
		end
	end
	return table.concat(parts, "|"), nonEmpty
end

function THN.TrackItemUseForBooks(itemId)
	itemId = tonumber(itemId) or 0
	if itemId <= 0 then return end
	local now = THN.Clock or 0
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 and itemId == pid then return end

	-- BUG-502: Manual book use clears any lingering post-cast silent suppression immediately
	if not THN.PendingCast and THN.ClearSilentBookSuppress then
		THN.ClearSilentBookSuppress()
	end

	local isDuplicateHook = (itemId == (THN.LastLoggedUseId or 0)) and ((now - (THN.LastLoggedUseTime or -999)) <= 0.18)
	THN.LastLoggedUseId   = itemId
	THN.LastLoggedUseTime = now

	THN.LastUsedItemId   = itemId
	THN.LastUsedItemTime = now

	local RB = Artemis and Artemis.RunebookManager
	if RB and RB.OnBookItemUsed then
		pcall(RB.OnBookItemUsed, itemId)
	end

	local isAtlas, isBook = THN.ClassifyBookOrAtlasObject(itemId)
	if isAtlas then
		THN.LastUsedAtlasId   = itemId
		THN.LastUsedAtlasTime = now
		THN.LastUsedAtlasName = THN.GetBookItemTitle(itemId, "ルニックアトラス")
		THN.LastUsedBookTime  = -999
		-- Allow re-scanning or switching directly to another Runic Atlas without restarting scan mode!
		if THN.FinishedAtlasBooks then
			THN.FinishedAtlasBooks["id:" .. tostring(itemId)] = nil
		end
		if THN.AtlasAutoScan and (tonumber(THN.AtlasAutoScan.bookId) or 0) ~= itemId then
			THN.AtlasAutoScan = nil
		end
		if THN.RuneScanMode and not isDuplicateHook then
			THN.LogAutoFollow = true
			THN.AddScanLog("step", string.format("[操作検知] ルニックアトラス「%s」を開きました (ID:%d)", tostring(THN.LastUsedAtlasName or "ルニックアトラス"), itemId))
		end
	elseif isBook then
		THN.LastUsedBookId           = itemId
		THN.LastUsedBookTime         = now
		THN.LastUsedBookName         = THN.GetBookItemTitle(itemId, "ルーンブック")
		THN.LastUsedAtlasTime        = -999
		THN.LastAnnouncedRunebookSig = ""
		THN.LastPolledRunebookSig    = ""
		-- Cancel any active Runic Atlas scan immediately when a Runebook is opened!
		THN.AtlasAutoScan            = nil
		if THN.RuneScanMode and not isDuplicateHook then
			THN.LogAutoFollow = true
			THN.AddScanLog("step", string.format("[操作検知] ルーンブック「%s」を開きました (ID:%d)", tostring(THN.LastUsedBookName or "ルーンブック"), itemId))
		end
	else
		-- Clear stale backpack book/atlas timestamps so locked-down floor books never inherit an earlier book's ID
		THN.LastUsedBookTime         = -999
		THN.LastUsedAtlasTime        = -999
		THN.LastAnnouncedRunebookSig = ""
		THN.LastPolledRunebookSig    = ""
	end
end

-- BUG-038: Normalize book titles for strict matching across prefix/spacing/case variations
local function NormalizeBookTitle(raw)
	local s = TrimStr(raw or "")
	if s == "" then return "" end
	s = s:gsub("^ルニックアトラス%s*[:：%-]?%s*", "")
	s = s:gsub("^ルーンブック%s*[:：%-]?%s*", "")
	local low = s:lower()
	low = low:gsub("^runic%s+atlas%s*[:%-]?%s*", "")
	low = low:gsub("^runebook%s*[:%-]?%s*", "")
	low = TrimStr(low)
	if low == "ルニックアトラス" or low == "ルーンブック" or low == "runic atlas" or low == "runebook" then
		return ""
	end
	return low
end

local function ResolveItemObjectTypeSafe(objId)
	objId = tonumber(objId) or 0
	if objId <= 0 then return 0 end
	local RB = Artemis and Artemis.RunebookManager
	if RB and RB.KnownItemTypes and tonumber(RB.KnownItemTypes[objId]) and tonumber(RB.KnownItemTypes[objId]) > 0 then
		return tonumber(RB.KnownItemTypes[objId])
	end
	local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objId]
	if oInfo and tonumber(oInfo.objectType) and tonumber(oInfo.objectType) > 0 then
		return tonumber(oInfo.objectType)
	end
	if ContainerWindow and ContainerWindow.EnsureObjectInfo then
		local okE, inf = pcall(ContainerWindow.EnsureObjectInfo, objId, false)
		if okE and inf and tonumber(inf.objectType) and tonumber(inf.objectType) > 0 then
			return tonumber(inf.objectType)
		end
	end
	if WindowData and WindowData.ObjectInfo and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objId)
		local inf2 = WindowData.ObjectInfo[objId]
		local ot = (inf2 and tonumber(inf2.objectType)) or 0
		if ot > 0 and RB and RB.KnownItemTypes then
			RB.KnownItemTypes[objId] = ot
		end
		if UnregisterWindowData then
			local canUnreg = (not ContainerWindow) or (not ContainerWindow.CanUnregisterObjectInfo) or ContainerWindow.CanUnregisterObjectInfo(objId)
			if canUnreg then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objId)
			end
		end
		return ot
	end
	return 0
end

-- BUG-038: Read objectType from WindowData.ObjectInfo (NOT ContainedItems[i].objectType) + recursive backpack scan
function THN.RefreshBackpackBooksCache(force)
	local now = THN.Clock or 0
	if not force and THN._LastBookBagScan and (now - THN._LastBookBagScan) < 1.0 then
		return
	end
	THN._LastBookBagScan = now
	THN.BackpackBookIds  = {}

	local bpId = THN.GetPlayerBackpackId and THN.GetPlayerBackpackId() or 0
	if bpId > 0 and WindowData and WindowData.ContainerWindow and not WindowData.ContainerWindow[bpId] and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ContainerWindow.Type, bpId)
	end

	local visited = {}
	local queue   = {}
	local function enqueueCont(cid)
		cid = tonumber(cid) or 0
		if cid > 0 and not visited[cid] then
			visited[cid] = true
			queue[#queue + 1] = cid
		end
	end

	if bpId > 0 then enqueueCont(bpId) end
	if WindowData and type(WindowData.ContainerWindow) == "table" then
		for cId, _ in pairs(WindowData.ContainerWindow) do
			local n = tonumber(cId) or 0
			if n > 0 and n ~= bpId then
				local inBp = (ContainerWindow and ContainerWindow.IsInPlayerBackpackHierarchy
					and ContainerWindow.IsInPlayerBackpackHierarchy(n)) == true
				local owned = (DoesPlayerHaveItem and DoesPlayerHaveItem(n) == true)
				if inBp or owned then
					enqueueCont(n)
				end
			end
		end
	end

	local qIdx = 1
	while qIdx <= #queue do
		local cId = queue[qIdx]
		qIdx = qIdx + 1
		local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cId]
		if type(cData) == "table" and type(cData.ContainedItems) == "table" then
			local numItems = tonumber(cData.numItems) or #cData.ContainedItems
			for i = 1, numItems do
				local item  = cData.ContainedItems[i]
				local objId = item and tonumber(item.objectId) or 0
				if objId > 0 then
					local oType = ResolveItemObjectTypeSafe(objId)
					if oType == 8901 or oType == 39958 or oType == 39959 then
						local bType = (oType == 8901) and "runebook" or "atlas"
						THN.BackpackBookIds[objId] = bType
						THN.GetBookItemTitle(objId, (bType == "atlas") and "ルニックアトラス" or "ルーンブック")
					elseif WindowData.ContainerWindow[objId] and not visited[objId] then
						enqueueCont(objId)
					end
				end
			end
		end
	end
end

function THN.IsRuneInBackpack(r)
	if not r then return false end
	local bId = tonumber(r.bookId) or 0
	if bId > 0 then
		if THN.BackpackBookIds and THN.BackpackBookIds[bId] then
			return true
		end
		if DoesPlayerHaveItem and DoesPlayerHaveItem(bId) == true then
			return true
		end
	end
	return false
end

-- BUG-035 & BUG-038: Strict book lookup with normalized title & live OPL refresh (never blindly returns a different book!)
function THN.FindBookIdInBackpack(bookType, bookName)
	local cacheEmpty = (next(THN.BackpackBookIds or {}) == nil)
	THN.RefreshBackpackBooksCache(cacheEmpty)
	local targetNorm = NormalizeBookTitle(bookName)
	local isGeneric  = (targetNorm == "")
	local sameTypeIds = {}
	for objId, bType in pairs(THN.BackpackBookIds or {}) do
		if bType == bookType then
			sameTypeIds[#sameTypeIds + 1] = objId
			if not isGeneric then
				local cachedTitle = THN.BookNamesById[objId]
				local candNorm = NormalizeBookTitle(cachedTitle)
				if candNorm == "" then
					cachedTitle = THN.GetBookItemTitle(objId, (bType == "atlas") and "ルニックアトラス" or "ルーンブック")
					candNorm = NormalizeBookTitle(cachedTitle)
				end
				if candNorm ~= "" and candNorm == targetNorm then
					return objId
				end
			end
		end
	end
	-- Only allow unnamed fallback when there is strictly 1 book of this type in backpack
	if isGeneric and #sameTypeIds == 1 then
		return sameTypeIds[1]
	end
	return 0
end

function THN.ResolveBookIdFromState(state, isAtlas)
	if not state then return 0 end
	local now = THN.Clock or 0
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local RB  = Artemis and Artemis.RunebookManager

	local function IsIncompatibleCandidate(cand)
		cand = tonumber(cand) or 0
		if cand <= 0 or cand == pid then
			return true
		end
		local cIsAtlas, cIsBook = THN.ClassifyBookOrAtlasObject(cand)
		if isAtlas and cIsBook then
			return true
		elseif (not isAtlas) and cIsAtlas then
			return true
		end
		if RB and RB.IsIncompatibleBookItemId and RB.IsIncompatibleBookItemId(cand, isAtlas) then
			return true
		end
		return false
	end

	local function IsVerifiedMatch(cand)
		cand = tonumber(cand) or 0
		if cand <= 0 or cand == pid then
			return false
		end
		local cIsAtlas, cIsBook = THN.ClassifyBookOrAtlasObject(cand)
		if isAtlas and cIsAtlas then
			return true
		elseif (not isAtlas) and cIsBook then
			return true
		end
		if RB and RB.IsBookItemId and RB.IsBookItemId(cand, isAtlas) then
			return true
		end
		return false
	end

	-- Prioritize a freshly double-clicked book/atlas (within 4.5s) so opening a 2nd book never inherits the 1st book's ID!
	local recentDirectUsed = isAtlas
		and (((now - (THN.LastUsedAtlasTime or -999)) <= 4.5) and THN.LastUsedAtlasId or 0)
		or (((now - (THN.LastUsedBookTime or -999)) <= 4.5) and THN.LastUsedBookId or 0)

	local candidates = {
		recentDirectUsed,
		(not isAtlas and state.rbData and tonumber(state.rbData.objectID)) or 0,
		tonumber(state.bookObjectId) or 0,
		tonumber(state.bookId) or 0,
		isAtlas and (((now - (THN.LastUsedAtlasTime or -999)) <= 18.0) and THN.LastUsedAtlasId or 0)
			or (((now - (THN.LastUsedBookTime or -999)) <= 18.0) and THN.LastUsedBookId or 0),
	}

	-- 1. First pass: strictly verified Runebook vs Runic Atlas serials
	for _, cand in ipairs(candidates) do
		if IsVerifiedMatch(cand) then
			return tonumber(cand)
		end
	end

	-- 2. Second pass: ask RunebookManager (rejecting any opposite-type or non-book item)
	if RB and RB.ResolveBookObjectId then
		local ok, resolved = pcall(RB.ResolveBookObjectId, state)
		resolved = (ok and tonumber(resolved)) or 0
		if resolved > 0 and not IsIncompatibleCandidate(resolved) then
			return resolved
		end
	end

	-- 3. Third pass: accept state candidate ONLY if not known to be opposite/non-book type
	for _, cand in ipairs(candidates) do
		cand = tonumber(cand) or 0
		if cand > 0 and not IsIncompatibleCandidate(cand) then
			return cand
		end
	end

	-- 4. Fallback ONLY for locked-down house floor books whose ObjectInfo wasn't cached in a container yet
	if (now - (THN.LastUsedItemTime or -999)) <= 4.5 and THN.LastUsedItemId > 0 and not IsIncompatibleCandidate(THN.LastUsedItemId) then
		if isAtlas then
			THN.LastUsedAtlasId   = THN.LastUsedItemId
			THN.LastUsedAtlasTime = now
		else
			THN.LastUsedBookId   = THN.LastUsedItemId
			THN.LastUsedBookTime = now
		end
		return THN.LastUsedItemId
	end

	return 0
end

local function IsSameScannedBook(ex, bookId, bookType, bookName, bookKey)
	if tostring(ex.bookType or "runebook") ~= bookType then
		return false
	end
	local exId = tonumber(ex.bookId) or 0
	if bookId > 0 and exId > 0 then
		return exId == bookId
	end
	-- Match bookId == 0 entries by bookKey first (even when unnamed!), or by non-generic custom book title
	if bookId == 0 and exId == 0 then
		local k1 = tostring(ex.bookKey or "")
		local k2 = tostring(bookKey or "")
		if k1 ~= "" and k2 ~= "" and k1 == k2 then
			return true
		end
		local b1 = TrimStr(tostring(ex.bookName or ""))
		local b2 = TrimStr(tostring(bookName or ""))
		if b1 ~= "" and b2 ~= "" and b1 ~= "ルニックアトラス" and b1 ~= "ルーンブック" and b1 == b2 then
			return true
		end
	end
	return false
end

function THN.UpsertScannedRunes(bookId, bookType, bookName, pageSpread, newRunes, bookKey)
	bookId     = tonumber(bookId) or 0
	pageSpread = tonumber(pageSpread) or 1
	bookType   = (bookType == "atlas") and "atlas" or "runebook"
	bookName   = TrimStr(bookName)
	if bookName == "" then
		bookName = (bookType == "atlas") and "ルニックアトラス" or "ルーンブック"
	end
	local normKey = (bookKey and tostring(bookKey) ~= "") and tostring(bookKey) or nil
	if type(newRunes) ~= "table" then return 0 end

	for i = #THN.RuneEntries, 1, -1 do
		local ex = THN.RuneEntries[i]
		if IsSameScannedBook(ex, bookId, bookType, bookName, normKey) then
			if bookType == "runebook" or tonumber(ex.pageSpread) == pageSpread then
				table.remove(THN.RuneEntries, i)
			elseif bookId > 0 and (tonumber(ex.bookId) or 0) == 0 then
				ex.bookId   = bookId
				ex.bookName = bookName
				if normKey then ex.bookKey = normKey end
			end
		end
	end

	local added = 0
	local homeKeyChanged = false
	for _, nr in ipairs(newRunes) do
		if nr.x and nr.y and nr.facet ~= nil then
			local entry = {
				bookId     = bookId,
				bookKey    = normKey,
				bookType   = bookType,
				bookName   = bookName,
				pageSpread = pageSpread,
				slotIndex  = tonumber(nr.slotIndex) or 1,
				name       = TrimStr(nr.name or ""),
				facet      = tonumber(nr.facet) or 1,
				x          = tonumber(nr.x) or 0,
				y          = tonumber(nr.y) or 0,
				t2aX       = nr.t2aX and tonumber(nr.t2aX) or nil,
				t2aY       = nr.t2aY and tonumber(nr.t2aY) or nil,
				rawCoords  = nr.rawCoords,
			}
			THN.RuneEntries[#THN.RuneEntries + 1] = entry
			if THN.IsHomeRuneName(entry.name) then
				THN.Settings.HomeRuneKey = THN.MakeRuneKey(entry)
				homeKeyChanged = true
			end
			added = added + 1
		end
	end

	if homeKeyChanged then
		THN.SaveAllSettings()
	end
	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()
	return added
end

local function ResolveFacetFromTextOrColor(facetText, colorTbl, runeName, bookName)
	local kwF = ParseFacetKeyword(facetText) or ParseFacetKeyword(runeName)
	if kwF ~= nil then return kwF end

	if type(colorTbl) == "table" then
		local cf, _ = THN.ClassifyAtlasRGBToFacet(colorTbl.r, colorTbl.g, colorTbl.b)
		if cf ~= nil then return cf end
	end

	local bkF = ParseFacetKeyword(bookName)
	if bkF ~= nil then return bkF end
	return 1
end

-- Direct fallback scanner for LegacyRunebook.knownWindows (in case a Runebook was already open)
function THN.ScanOpenLegacyRunebooks(silent, fromPoll)
	if not LegacyRunebook or type(LegacyRunebook.knownWindows) ~= "table" then
		return 0
	end
	local total = 0
	for _, rbSelf in pairs(LegacyRunebook.knownWindows) do
		if type(rbSelf) == "table" and type(rbSelf.stringData) == "table" then
			local fakeState = {
				isAtlas       = false,
				rawWindowName = rbSelf.windowName,
				rbData        = rbSelf,
				bookObjectId  = tonumber(rbSelf.objectID) or 0,
				slots         = {},
			}
			local activeCount = 0
			local sawEmpty    = false
			local hasGap      = false
			for i = 1, 16 do
				local rawNameW = rbSelf.stringData[2 + i] or L"Empty"
				if GenericGump and GenericGump.DecodeUtf8WString and type(rawNameW) == "wstring" then
					rawNameW = GenericGump.DecodeUtf8WString(rawNameW) or rawNameW
				end
				local nameS   = TrimStr(THN.WToUTF8(rawNameW):gsub("<[^>]+>", ""))
				local isEmpty = IsInvalidAtlasRuneName(nameS)
				local coordsW = rbSelf.stringData[23 + i] or L""
				if GenericGump and GenericGump.DecodeUtf8WString and type(coordsW) == "wstring" then
					coordsW = GenericGump.DecodeUtf8WString(coordsW) or coordsW
				end
				if isEmpty then
					sawEmpty = true
				else
					activeCount = activeCount + 1
					if sawEmpty then
						hasGap = true
					end
					if (not coordsW or coordsW == L"") and hasGap and rbSelf.stringData[23 + activeCount] then
						coordsW = rbSelf.stringData[23 + activeCount]
						if GenericGump and GenericGump.DecodeUtf8WString and type(coordsW) == "wstring" then
							coordsW = GenericGump.DecodeUtf8WString(coordsW) or coordsW
						end
					end
				end
				fakeState.slots[i] = {
					index   = i,
					nameW   = rawNameW,
					isEmpty = isEmpty,
					hue     = rbSelf.textHueData and rbSelf.textHueData[i] or 10,
					coordsW = coordsW,
				}
			end
			THN.OnRunebookStateUpdated(fakeState, silent, fromPoll)
			total = total + 1
		end
	end
	return total
end

-- Called automatically by Modules/RunebookManager.lua whenever a Runebook is opened/updated
function THN.OnRunebookStateUpdated(state, silent, fromPoll)
	if not state or not state.slots then return end
	if THN.RuneScanMode and THN.AtlasAutoScan then
		THN.AtlasAutoScan = nil
	end
	THN.RefreshBackpackBooksCache()
	local bookId = THN.ResolveBookIdFromState(state, false)

	-- 1. Arm pending travel cast to fire on next tick (after LegacyRunebook.Initialize finishes in C++)
	if THN.PendingCast and THN.PendingCast.rune and THN.PendingCast.rune.bookType ~= "atlas" then
		local pc = THN.PendingCast
		local now = THN.Clock or 0
		local reqBookId = tonumber(pc.rune.bookId) or 0
		local idOk = (reqBookId <= 0 or bookId <= 0 or reqBookId == bookId)
		-- BUG-229: Rescue waitAction=="open" when an uncached book opened containing the exact target rune name
		if not idOk and pc.waitAction == "open" and (now - (pc.actionSentAt or 0)) <= 4.0 then
			if FindRuneSlotOnSpread(state, pc.rune.slotIndex, pc.rune.name) ~= nil then
				idOk = true
			end
		end
		if idOk then
			-- BUG-246: Never push pc.nextStepAt forward on per-frame callbacks once already armed!
			if pc.gumpReady then
				pc.gumpState = state
			else
				pc.waitAction = nil
				pc.gumpReady  = true
				pc.gumpState  = state
				pc.nextStepAt = now + 0.08
			end
		end
	end

	-- 2. Scan all 16 slots when RuneScanMode is ON (or update already-known books)
	local bTitle = TrimStr(S(state.bookTitleW or L""))
	if bTitle == "" then
		bTitle = THN.GetBookItemTitle(bookId, "ルーンブック")
	end
	if (bTitle == "" or bTitle == "ルーンブック")
		and THN.LastUsedBookName ~= ""
		and ((THN.Clock or 0) - (THN.LastUsedBookTime or -999)) <= 15.0
	then
		bTitle = THN.LastUsedBookName
	end

	local rbSpreadSig, nonEmptySlots = BuildAtlasSpreadSig(state)
	local bookKey = (bookId > 0)
		and ("id:" .. tostring(bookId))
		or ("rb:" .. bTitle .. ":" .. rbSpreadSig)

	local isKnownBook = false
	for _, r in ipairs(THN.RuneEntries) do
		if IsSameScannedBook(r, bookId, "runebook", bTitle, bookKey) then
			isKnownBook = true
			break
		end
	end
	if not THN.RuneScanMode and not isKnownBook then
		return
	end

	local rawWinTag = tostring(state.rawWindowName or "")
	local fullRbSig = string.format("%d|%s|%s|%s", bookId, rawWinTag, bTitle, rbSpreadSig)
	if fromPoll and THN.LastPolledRunebookSig == fullRbSig then
		return
	end
	THN.LastPolledRunebookSig = fullRbSig

	local parsed      = {}
	local slotLogs    = {}
	local skippedList = {}
	local totalSlots  = 0
	for idx = 1, 16 do
		local sl = state.slots[idx]
		if sl and not sl.isEmpty then
			local rName   = TrimStr(S(sl.nameW or L""):gsub("<[^>]+>", ""))
			local coordsS = TrimStr(S(sl.coordsW or L""):gsub("<[^>]+>", ""))
			local lowName = rName:lower()
			if rName ~= "" and lowName ~= "empty" and lowName ~= "nowhere" and rName ~= "空" and rName ~= "空き" then
				totalSlots = totalSlots + 1
				if IsValidSextantCoordsText(coordsS) then
					local facet
					if sl.hue and tonumber(sl.hue) and tonumber(sl.hue) > 0 then
						facet = THN.RunebookHueToFacet(sl.hue, rName, bTitle)
					else
						local fName = (sl.facet and sl.facet.name) or ""
						facet = ResolveFacetFromTextOrColor(fName, sl.facet and sl.facet.text, rName, bTitle)
					end
					local rx, ry, tx, ty = THN.ConvertRuneSextantToXY(coordsS, facet, rName, bTitle)
					if rx and ry then
						local fNameJP = THN.FacetNamesJP[facet] or "?"
						parsed[#parsed + 1] = {
							slotIndex = idx,
							name      = rName,
							facet     = facet,
							x         = rx,
							y         = ry,
							t2aX      = tx,
							t2aY      = ty,
							rawCoords = coordsS,
						}
						slotLogs[#slotLogs + 1] = {
							level = "ok",
							msg   = string.format("  ✓ #%02d 「%s」 -> %s (%d, %d)  [%s]", idx, rName, fNameJP, rx, ry, coordsS),
						}
					else
						skippedList[#skippedList + 1] = string.format("#%02d「%s」", idx, rName)
						slotLogs[#slotLogs + 1] = {
							level = "warn",
							msg   = string.format("  [対象外] #%02d 「%s」 -> 座標変換不可 (%s)", idx, rName, coordsS),
						}
					end
				else
					skippedList[#skippedList + 1] = string.format("#%02d「%s」", idx, rName)
					slotLogs[#slotLogs + 1] = {
						level = "warn",
						msg   = string.format("  [対象外] #%02d 「%s」 -> 六分儀対象外/ダンジョン等 (%s)", idx, rName, coordsS ~= "" and coordsS or "座標なし"),
					}
				end
			end
		end
	end

	local idLabel = (bookId > 0) and tostring(bookId) or "地面/未キャッシュ"
	local now     = THN.Clock or 0
	local totalDisp = (totalSlots > 0) and totalSlots or nonEmptySlots
	local skipCnt   = #skippedList
	if #parsed > 0 then
		local cnt = THN.UpsertScannedRunes(bookId, "runebook", bTitle, 1, parsed, bookKey)
		local sig = string.format("%d:%s:%d:%s", bookId, bTitle, cnt, rbSpreadSig)
		local isSameFrameDup = (THN.LastAnnouncedRunebookSig == sig)
			and (THN.LastAnnouncedRunebookWin == rawWinTag)
			and ((now - (THN.LastAnnouncedRunebookAt or -999)) < 0.25)
		local shouldAnnounce = (not isSameFrameDup)
			and ((not fromPoll) or (THN.LastAnnouncedRunebookSig ~= sig))
		if THN.RuneScanMode and not silent and shouldAnnounce then
			THN.LastAnnouncedRunebookSig = sig
			THN.LastAnnouncedRunebookWin = rawWinTag
			THN.LastAnnouncedRunebookAt  = now
			THN.LogAutoFollow            = true
			THN.AddScanLog("step", string.format("▶ [ルーンブック読取] 「%s」 (ID:%s / 登録ルーン:%d箇所)", bTitle, idLabel, totalDisp), true)
			for _, lg in ipairs(slotLogs) do
				THN.AddScanLog(lg.level, lg.msg, true)
			end
			if skipCnt > 0 then
				local skipJoined = table.concat(skippedList, ", ")
				THN.AddScanLog("warn", string.format("  [対象外内訳] %s (六分儀対象外/ダンジョン等はUO仕様上座標なし)", skipJoined), true)
				THN.AddScanLog("complete", string.format("★ ルーンブック「%s」読取完了: %d / %d 箇所記憶 (対象外 %d 箇所: ダンジョン等・UO仕様 / 累計 %d個)", bTitle, cnt, totalDisp, skipCnt, #THN.RuneEntries), true)
				THN.SetScanStatus(
					"complete",
					string.format("★ 「%s」 %d / %d 箇所記憶 (対象外 %d 箇所: ダンジョン等・UO仕様)", bTitle, cnt, totalDisp, skipCnt),
					string.format("対象外: %s (累計 %d 個記憶中)", skipJoined, #THN.RuneEntries),
					string.format("現在合計 %d 個のルーン座標を記憶しています。", #THN.RuneEntries)
				)
				THN.NotifyChat(string.format("▶ ルーンブック「%s」の読み取り場所一覧 (%d / %d箇所記憶・対象外%d箇所):", bTitle, cnt, totalDisp, skipCnt))
				for _, p in ipairs(parsed) do
					THN.NotifyChat(string.format("  #%02d 「%s」 -> %s (%d, %d)", p.slotIndex, p.name, THN.FacetNamesJP[p.facet] or "?", p.x, p.y))
				end
				THN.NotifyChat(string.format("  [対象外] %s (ダンジョン等・UO仕様上座標なし)", skipJoined))
				THN.NotifyChat(string.format("★ルーンブック「%s」: %d / %d 箇所記憶 (対象外 %d 箇所・累計 %d 個)", bTitle, cnt, totalDisp, skipCnt, #THN.RuneEntries))
			else
				THN.AddScanLog("complete", string.format("★ ルーンブック「%s」読取完了: %d / %d 箇所記憶 (累計 %d個)", bTitle, cnt, totalDisp, #THN.RuneEntries), true)
				THN.SetScanStatus(
					"complete",
					string.format("★ ルーンブック「%s」から %d / %d 箇所のルーン座標を読み取りました！", bTitle, cnt, totalDisp),
					"読み取った全場所の一覧を下のログおよびチャット欄に表示しました。",
					string.format("現在合計 %d 個のルーン座標を記憶しています。", #THN.RuneEntries)
				)
				THN.NotifyChat(string.format("▶ ルーンブック「%s」の読み取り場所一覧 (%d箇所):", bTitle, cnt))
				for _, p in ipairs(parsed) do
					THN.NotifyChat(string.format("  #%02d 「%s」 -> %s (%d, %d)", p.slotIndex, p.name, THN.FacetNamesJP[p.facet] or "?", p.x, p.y))
				end
				THN.NotifyChat(string.format("★ルーンブック「%s」から %d / %d 箇所のルーン座標を読み取りました！（合計 %d 個記憶中）", bTitle, cnt, totalDisp, #THN.RuneEntries))
			end
		end
		THN.RefreshUI()
		THN.RefreshSettingsUI()
	elseif THN.RuneScanMode and not silent and not fromPoll then
		THN.LogAutoFollow = true
		THN.AddScanLog("step", string.format("▶ [ルーンブック読取] 「%s」 (ID:%s / ルーン枠:%d箇所)", bTitle, idLabel, totalDisp), true)
		for _, lg in ipairs(slotLogs) do
			THN.AddScanLog(lg.level, lg.msg, true)
		end
		THN.AddScanLog("warn", string.format("[!] ルーンブック「%s」: 有効なルーン座標が0個でした", bTitle), true)
		THN.NotifyChat(string.format("[!] ルーンブック「%s」には有効なルーン座標がありませんでした (0個)。", bTitle))
		THN.SetScanStatus(
			"reading",
			string.format("ルーンブック「%s」には有効なルーンが入っていませんでした (0個)", bTitle),
			"ルーンが入っている別のルーンブックまたはルニックアトラスを開いてください。",
			""
		)
	end
end

-- Called automatically by Modules/RunebookManager.lua whenever a Runic Atlas is opened/updated
function THN.OnAtlasStateUpdated(state)
	if not state or not state.slots then return end
	THN.RefreshBackpackBooksCache()

	local RB     = Artemis and Artemis.RunebookManager
	local bookId = THN.ResolveBookIdFromState(state, true)
	local bTitle = TrimStr(S(state.bookTitleW or L""))
	if bTitle == "" then
		bTitle = THN.GetBookItemTitle(bookId, "ルニックアトラス")
	end
	if (bTitle == "" or bTitle == "ルニックアトラス")
		and THN.LastUsedAtlasName ~= ""
		and ((THN.Clock or 0) - (THN.LastUsedAtlasTime or -999)) <= 18.0
	then
		bTitle = THN.LastUsedAtlasName
	end

	local spreadSig, nonEmptyCount = BuildAtlasSpreadSig(state)
	local bookKey = (bookId > 0)
		and ("id:" .. tostring(bookId))
		or ("sig:" .. bTitle .. ":" .. spreadSig)

	-- BUG-240: Only reset an active AtlasAutoScan if the user genuinely opened a DIFFERENT atlas within 3.5s
	-- (never silently drop the active scan due to transient hover / Interface.LastItem ID drift!)
	local nowClk = THN.Clock or 0
	local scan = THN.AtlasAutoScan
	if scan then
		if bookId > 0 and (scan.bookId or 0) > 0 and scan.bookId ~= bookId then
			local usedDifferentAtlasRecently = ((nowClk - (THN.LastUsedAtlasTime or -999)) <= 3.5)
				and ((tonumber(THN.LastUsedAtlasId) or 0) > 0)
				and (tonumber(THN.LastUsedAtlasId) ~= scan.bookId)
			if usedDifferentAtlasRecently then
				THN.AtlasAutoScan = nil
				scan = nil
			else
				bookId  = scan.bookId
				bookKey = scan.bookKey
			end
		elseif (scan.bookId or 0) <= 0 and bookId > 0 then
			scan.bookId  = bookId
			scan.bookKey = bookKey
		elseif (scan.bookId or 0) <= 0 and bookId <= 0 then
			-- Only reset when user explicitly used another Atlas or Runebook after scan started (never on unrelated item use)
			local usedNewAtlas = ((THN.LastUsedAtlasTime or -999) > ((scan.startedAt or 0) + 0.05))
			local usedNewBook  = ((THN.LastUsedBookTime or -999) > ((scan.startedAt or 0) + 0.05))
			if usedNewAtlas or usedNewBook then
				THN.AtlasAutoScan = nil
				scan = nil
			else
				bookKey = scan.bookKey
			end
		end
	end

	-- Synchronize spread index & page-turn state with active AtlasAutoScan if running
	if scan and scan.bookKey == bookKey then
		if bTitle ~= "" and bTitle ~= "ルニックアトラス" then
			scan.bookName = bTitle
		end
		-- BUG-015 & BUG-240: Shorten stale guard from 1.25s -> 0.90s so RunebookManager's 1.25s release callback is accepted
		if scan.waitingPageTurn and scan.pageTurnFromRawWin and state.rawWindowName == scan.pageTurnFromRawWin
			and scan.pageTurnFromSig and spreadSig == scan.pageTurnFromSig
			and (nowClk - (scan.pageTurnAt or 0)) < 0.90
		then
			return
		end
		if scan.phase == "rewind" then
			local hasPrev      = (state.actionButtons and state.actionButtons["PREV_PAGE"] ~= nil)
			local effRewindSig = (spreadSig ~= "") and spreadSig or ("__EMPTY__:" .. tostring(nonEmptyCount))
			-- BUG-243: While waiting for StepBookScan cooldown before pressing PREV_PAGE (waitingPageTurn == false),
			-- do NOT reset cooldown/lastProgressAt or spam logs on per-frame OnAtlasStateUpdated callbacks!
			if not scan.waitingPageTurn then
				if hasPrev then
					return
				end
				scan.phase              = "scan"
				scan.spreadIdx          = 1
				scan.nextSlot           = 1
				scan.waitingSlot        = nil
				scan.rewindSameCount    = 0
				scan.cooldown           = 0.14
				scan.lastProgressAt     = nowClk
				scan.watchdogRecaptured = false
				scan.seenSpreads        = {}
				if nonEmptyCount > 0 and spreadSig ~= "" then
					scan.seenSpreads[spreadSig] = 1
				end
				state.pageSpread        = 1
				THN.AddScanLog("step", string.format("▶ 1ページ目の先頭に到達 (ルーン枠:%d箇所) -> 左1から順番に読み取り開始", nonEmptyCount))
			else
				scan.waitingPageTurn    = false
				scan.pageTurnFromRawWin = nil
				scan.pageTurnFromSig    = nil
				scan.pageTurnAttempts   = 0
				scan.waitElapsed        = 0
				scan.lastProgressAt     = nowClk
				scan.watchdogRecaptured = false
				local sameAsPrev = (scan.lastRewindSig ~= nil and scan.lastRewindSig == effRewindSig)
				-- BUG-242 & BUG-243: Never abort rewind on the very first sameAsPrev while PREV_PAGE still exists; retry up to 3x!
				if hasPrev and sameAsPrev then
					scan.rewindSameCount = (scan.rewindSameCount or 0) + 1
					if scan.rewindSameCount < 3 and (scan.rewindClicks or 0) < 6 then
						scan.cooldown = 0.35
						THN.AddScanLog("info", string.format("<< 前頁応答が未反映のため再押下します (#%d)...", scan.rewindSameCount))
						return
					end
				elseif hasPrev and not sameAsPrev then
					scan.rewindSameCount = 0
					if (scan.rewindClicks or 0) < 6 then
						scan.lastRewindSig = effRewindSig
						scan.cooldown      = 0.20
						THN.AddScanLog("info", "<< 前のページへ移動しました — さらに1ページ目まで戻しています...")
						return
					end
				end
				scan.phase           = "scan"
				scan.spreadIdx       = 1
				scan.nextSlot        = 1
				scan.waitingSlot     = nil
				scan.rewindSameCount = 0
				scan.cooldown        = 0.14
				scan.seenSpreads     = {}
				if nonEmptyCount > 0 and spreadSig ~= "" then
					scan.seenSpreads[spreadSig] = 1
				end
				state.pageSpread     = 1
				THN.AddScanLog("step", string.format("▶ 1ページ目の先頭に到達 (ルーン枠:%d箇所) -> 左1から順番に読み取り開始", nonEmptyCount))
			end
		elseif scan.phase == "scan" then
			if scan.waitingPageTurn then
				scan.waitingPageTurn    = false
				scan.pageTurnFromRawWin = nil
				scan.pageTurnFromSig    = nil
				scan.pageTurnAttempts   = 0
				scan.waitElapsed        = 0
				scan.lastProgressAt     = nowClk
				scan.watchdogRecaptured = false
				scan.missingBtnRetries  = 0
				scan.seenSpreads      = scan.seenSpreads or {}
				if nonEmptyCount > 0 and spreadSig ~= "" then
					if scan.seenSpreads[spreadSig] then
						-- Server wrapped around to an already-scanned page -> stop immediately so we never double-count!
						scan.wrapDetected = true
						state.pageSpread  = scan.seenSpreads[spreadSig]
						THN.AddScanLog("info", ">> 既読ページへの折返しを検出 -> 全ページ走査完了")
						return
					end
					scan.seenSpreads[spreadSig] = scan.spreadIdx or 1
				end
				THN.AddScanLog("step", string.format("▶ %dページ目を表示 (非空スロット:%d箇所)", scan.spreadIdx or 1, nonEmptyCount))
			end
			state.pageSpread = scan.spreadIdx or 1
		end
	end

	local curSpread = tonumber(state.pageSpread) or 1

	-- 1. BUG-035 / BUG-229: Multi-layer Stale guard for PendingCast on Runic Atlas
	if THN.PendingCast and THN.PendingCast.rune and THN.PendingCast.rune.bookType == "atlas" then
		local pc = THN.PendingCast
		local now = THN.Clock or 0
		local reqBookId = tonumber(pc.rune.bookId) or 0
		local idOk = (reqBookId <= 0 or bookId <= 0 or reqBookId == bookId)
		-- BUG-229: Rescue waitAction=="open" if target rune is present OR a fresh atlas gump just arrived
		if not idOk and pc.waitAction == "open" and (now - (pc.actionSentAt or 0)) <= 4.0 then
			local freshSeq = (pc.fromUpdateSeq == nil or (state.updateSeq ~= nil and state.updateSeq ~= pc.fromUpdateSeq))
			if freshSeq or FindRuneSlotOnSpread(state, pc.rune.slotIndex, pc.rune.name) ~= nil then
				idOk = true
			end
		end
		if idOk then
			-- BUG-246: Never push pc.nextStepAt forward on per-frame GumpsParsing callbacks once already armed!
			if pc.gumpReady then
				pc.gumpState = state
				return
			end
			-- Reject stale gump callbacks matching the pre-click rawWin / updateSeq / spreadSig
			-- BUG-238 & BUG-244: Restrict sameRawAndSig/spreadSig rejection strictly to page turns (select_slot never changes spreadSig!)
			if pc.waitAction and pc.waitAction ~= "open" then
				local sameSeq = (pc.fromUpdateSeq ~= nil and state.updateSeq ~= nil and state.updateSeq == pc.fromUpdateSeq)
				if sameSeq then
					return
				end
				if pc.waitAction == "rewind" or pc.waitAction == "turn_page" then
					local sameRawAndSig = (pc.fromRawWin ~= nil and state.rawWindowName == pc.fromRawWin
						and pc.fromSpreadSig ~= nil and spreadSig == pc.fromSpreadSig
						and (now - (pc.actionSentAt or 0)) < 0.90)
					if sameRawAndSig or (pc.fromSpreadSig ~= nil and spreadSig == pc.fromSpreadSig and (now - (pc.actionSentAt or 0)) < 0.90) then
						return
					end
				elseif pc.waitAction == "select_slot" then
					local selNorm  = NormalizeRuneName(state.serverSelNameW)
					local expNorm  = NormalizeRuneName(pc.rune and pc.rune.name)
					local targetId = tonumber(pc.selectTargetSlot) or tonumber(pc.rune and pc.rune.slotIndex) or 0
					local nameMatched = (selNorm ~= "" and expNorm ~= "" and selNorm == expNorm)
					local slotMatched = (targetId > 0 and tonumber(state.serverSelectedSlot) == targetId)
					if not nameMatched and not slotMatched and (now - (pc.actionSentAt or 0)) < 0.35 then
						return
					end
				end
			elseif pc.waitAction == "open" then
				if pc.fromUpdateSeq ~= nil and state.updateSeq ~= nil and state.updateSeq == pc.fromUpdateSeq then
					return
				end
			end

			-- Update independent spread counter when a genuine new page arrives
			local wasOpen = (pc.waitAction == "open")
			if pc.waitAction == "turn_page" and pc.turnDir then
				if pc.spreadIdx then
					pc.spreadIdx = pc.spreadIdx + ((pc.turnDir == "NEXT_PAGE") and 1 or -1)
					if pc.spreadIdx < 1 then pc.spreadIdx = 1 end
					if pc.spreadIdx > 3 then pc.spreadIdx = 3 end
				end
				pc.turnDir = nil
			end

			pc.waitAction       = nil
			pc.selectTargetSlot = nil
			pc.fromRawWin       = nil
			pc.fromSpreadSig    = nil
			pc.fromUpdateSeq    = nil
			pc.gumpReady        = true
			pc.gumpState        = state
			pc.nextStepAt       = now + (wasOpen and 0.15 or 0.10)
			return
		end
	end

	-- 2. Cache unselected slot facet colors on this spread & retroactively refine any already-recorded slot
	THN.AtlasSlotFacetCache[bookKey] = THN.AtlasSlotFacetCache[bookKey] or {}
	THN.AtlasSlotFacetCache[bookKey][curSpread] = THN.AtlasSlotFacetCache[bookKey][curSpread] or {}
	local spreadCache = THN.AtlasSlotFacetCache[bookKey][curSpread]
	local facetRefined = false

	for i = 1, 16 do
		local sl = state.slots[i]
		if sl and not sl.isEmpty then
			local slName = TrimStr(S(sl.nameW or L""):gsub("<[^>]+>", ""))
			if not IsInvalidAtlasRuneName(slName) then
				local cf, isSelHi = THN.ClassifyAtlasRGBToFacet(sl.rawR, sl.rawG, sl.rawB)
				if not isSelHi and cf ~= nil then
					spreadCache[i] = cf
					for _, ex in ipairs(THN.RuneEntries) do
						if IsSameScannedBook(ex, bookId, "atlas", bTitle, bookKey)
							and tonumber(ex.pageSpread) == curSpread
							and tonumber(ex.slotIndex) == i
							and ex.facet ~= cf
							and ParseFacetKeyword(ex.name) == nil
						then
							ex.facet = cf
							if ex.rawCoords and ex.rawCoords ~= "" then
								local nrx, nry, ntx, nty = THN.ConvertRuneSextantToXY(ex.rawCoords, cf, ex.name, bTitle)
								if nrx and nry then
									ex.x    = nrx
									ex.y    = nry
									ex.t2aX = ntx
									ex.t2aY = nty
								end
							end
							facetRefined = true
						end
					end
				end
			end
		end
	end

	-- 3. Start automated 3-spread Runic Atlas scan when RuneScanMode is ON (before recording so old entries are cleanly reset once)
	if THN.RuneScanMode and not THN.AtlasAutoScan and not THN.FinishedAtlasBooks[bookKey] then
		local hasPrev = (state.actionButtons and state.actionButtons["PREV_PAGE"] ~= nil)
		local hasNext = (state.actionButtons and state.actionButtons["NEXT_PAGE"] ~= nil)
		local idLabel = (bookId > 0) and tostring(bookId) or "地面/未キャッシュ"

		if nonEmptyCount > 0 or hasPrev or hasNext then
			THN.LogAutoFollow = true
			for i = #THN.RuneEntries, 1, -1 do
				if IsSameScannedBook(THN.RuneEntries[i], bookId, "atlas", bTitle, bookKey) then
					table.remove(THN.RuneEntries, i)
				end
			end

			local needRewind = hasPrev
			local initSeen   = {}
			if not needRewind then
				state.pageSpread = 1
				curSpread        = 1
				if nonEmptyCount > 0 and spreadSig ~= "" then
					initSeen[spreadSig] = 1
				end
			end

			THN.AtlasAutoScan = {
				bookId             = bookId,
				bookKey            = bookKey,
				bookName           = bTitle,
				startedAt          = nowClk,
				lastProgressAt     = nowClk,
				watchdogRecaptured = false,
				nilRawElapsed      = 0,
				nilRawRecaptureTried = false,
				missingBtnRetries  = 0,
				phase              = needRewind and "rewind" or "scan",
				spreadIdx          = 1,
				nextSlot           = 1,
				waitingSlot        = nil,
				waitingPageTurn    = false,
				pageTurnDir        = nil,
				pageTurnAttempts   = 0,
				attempts           = 0,
				waitElapsed        = 0,
				rewindClicks       = 0,
				rewindSameCount    = 0,
				lastRewindSig      = needRewind and ((spreadSig ~= "") and spreadSig or ("__EMPTY__:" .. tostring(nonEmptyCount))) or nil,
				seenSpreads        = initSeen,
				wrapDetected       = false,
				cooldown           = needRewind and 0.28 or 0.14,
			}
			scan = THN.AtlasAutoScan

			THN.AddScanLog(
				"step",
				string.format(
					"▶ [アトラス読取開始] 「%s」 (ID:%s / 現頁枠:%d箇所 / 前頁:%s / 次頁:%s)",
					bTitle,
					idLabel,
					nonEmptyCount,
					hasPrev and "有" or "無",
					hasNext and "有" or "無"
				),
				true
			)
			THN.SetScanStatus(
				"reading",
				string.format("★ ルニックアトラス「%s」の自動読み取りを開始しました...", bTitle),
				needRewind
					and "開いたタイミングで最初のページ(1ページ目)の先頭へ戻してから読み取ります..."
					or "1ページ目の先頭(左1)から順番に全ルーンを自動選択して座標を読み取ります...",
				"完了メッセージが出るまでそのまま数秒お待ちください。"
			)
			if needRewind then
				-- BUG-242: Delegate initial PREV_PAGE press to StepBookScan after 0.28s cooldown to avoid 0.00s post-open delay collision
				THN.NotifyChat(string.format("★ルニックアトラス「%s」の自動読み取りを開始 — まず最初のページ(1ページ目)の先頭へ戻しています...", bTitle))
				scan.waitingPageTurn = false
				scan.rewindSameCount = 0
				scan.cooldown        = 0.28
				return
			else
				THN.NotifyChat(string.format("★ルニックアトラス「%s」の自動読み取りを開始しました（1ページ目の先頭から順番に読み取ります）...", bTitle))
			end
		else
			THN.LogAutoFollow = true
			THN.AddScanLog("warn", string.format("[!] ルニックアトラス「%s」 (ID:%s): ルーンが0個でした", bTitle, idLabel), true)
			THN.SetScanStatus(
				"reading",
				string.format("ルニックアトラス「%s」にはルーンが入っていませんでした (0個)", bTitle),
				"ルーンが入っている別のルニックアトラスまたはルーンブックを開いてください。",
				""
			)
		end
	end

	-- 4. Record currently selected slot coordinates whenever an Atlas updates
	--    During an active AtlasAutoScan, strictly enforce sequential top-to-bottom order starting from Slot 1 (左1) on Page 1!
	local selSlotIdx = tonumber(state.serverSelectedSlot)
	local allowRecordNow = true
	if scan and scan.bookKey == bookKey then
		if scan.phase ~= "scan" then
			allowRecordNow = false
		else
			local firstUnrecordedSlot = nil
			for k = 1, 16 do
				local kSl = state.slots[k]
				if kSl and not kSl.isEmpty and kSl.btnWin then
					local kName = TrimStr(S(kSl.nameW or L""):gsub("<[^>]+>", ""))
					if not IsInvalidAtlasRuneName(kName) then
						local kRecKey = tostring(curSpread) .. ":" .. tostring(k)
						if not (scan.recordedSlots and scan.recordedSlots[kRecKey]) then
							firstUnrecordedSlot = k
							break
						end
					end
				end
			end
			allowRecordNow = (scan.waitingSlot == selSlotIdx)
				or (firstUnrecordedSlot ~= nil and firstUnrecordedSlot == selSlotIdx)
		end
	end

	if allowRecordNow and selSlotIdx and state.slots[selSlotIdx] and not state.slots[selSlotIdx].isEmpty then
		local selSlot       = state.slots[selSlotIdx]
		local rName         = TrimStr(S(selSlot.nameW or L""):gsub("<[^>]+>", ""))
		local cText         = TrimStr(tostring(state.coordsText or S(selSlot.coordsW or L"")):gsub("<[^>]+>", ""))
		local serverSelName = TrimStr(S(state.serverSelNameW or L""):gsub("<[^>]+>", ""))

		-- Ensure the displayed coordinates truly belong to THIS slot on THIS spread (never stale coords from Page 1!)
		-- BUG-015: When waitingSlot == nil (auto-capture), strictly require red highlight on this spread
		local confirmedOnThisSpread = (selSlot.isSelectedHighlight == true)
			or (scan and scan.waitingSlot == selSlotIdx and (serverSelName == "" or serverSelName == rName))

		local lowCoord = cText:lower()
		local isNonSextantMsg = (lowCoord == "nowhere")
			or (lowCoord:find("i cannot tell where i am", 1, true) ~= nil)
			or (cText:find("現在位置が分かりません", 1, true) ~= nil)
			or (cText:find("現在位置がわかりません", 1, true) ~= nil)
			or (cText:find("どこにいるか", 1, true) ~= nil)

		if not IsInvalidAtlasRuneName(rName) and isNonSextantMsg and confirmedOnThisSpread and scan and scan.bookKey == bookKey then
			local recKey = tostring(curSpread) .. ":" .. tostring(selSlotIdx)
			scan.recordedSlots = scan.recordedSlots or {}
			if not scan.recordedSlots[recKey] then
				scan.recordedSlots[recKey] = true
				scan.skippedList = scan.skippedList or {}
				local sideTag = (selSlotIdx <= 8) and ("左" .. tostring(selSlotIdx)) or ("右" .. tostring(selSlotIdx - 8))
				scan.skippedList[#scan.skippedList + 1] = string.format("P%d-%s「%s」", curSpread, sideTag, rName)
				THN.AddScanLog("warn", string.format("  [対象外] P%d-%s 「%s」 -> 六分儀対象外/ダンジョン等 (%s)", curSpread, sideTag, rName, cText))
			end
			if scan.waitingSlot == selSlotIdx then
				scan.waitingSlot        = nil
				scan.attempts           = 0
				scan.waitElapsed        = 0
				scan.lastProgressAt     = nowClk
				scan.watchdogRecaptured = false
				scan.missingBtnRetries  = 0
				scan.cooldown           = 0.12
			end
		elseif not IsInvalidAtlasRuneName(rName) and IsValidSextantCoordsText(cText) and confirmedOnThisSpread then
			local cachedF = spreadCache[selSlotIdx]
			local explicitF = ParseFacetKeyword(rName)
			local facet
			if explicitF ~= nil then
				facet = explicitF
			elseif cachedF ~= nil then
				facet = cachedF
			else
				facet = ResolveFacetFromTextOrColor(state.facetText, state.serverSelFacetColor or (selSlot.facet and selSlot.facet.text), rName, bTitle)
			end

			local rx, ry, tx, ty = THN.ConvertRuneSextantToXY(cText, facet, rName, bTitle)
			if rx and ry then
				local updated = false
				local updatedEntry = nil
				for _, ex in ipairs(THN.RuneEntries) do
					if IsSameScannedBook(ex, bookId, "atlas", bTitle, bookKey)
						and tonumber(ex.pageSpread) == curSpread
						and tonumber(ex.slotIndex) == selSlotIdx
					then
						if bookId > 0 then ex.bookId = bookId end
						ex.bookKey   = bookKey
						ex.bookName  = bTitle
						ex.name      = rName
						ex.facet     = facet
						ex.x         = rx
						ex.y         = ry
						ex.t2aX      = tx
						ex.t2aY      = ty
						ex.rawCoords = cText
						updated      = true
						updatedEntry = ex
						break
					end
				end

				if not updated and (THN.RuneScanMode or THN.AtlasAutoScan) then
					local newEntry = {
						bookId     = bookId,
						bookKey    = bookKey,
						bookType   = "atlas",
						bookName   = bTitle,
						pageSpread = curSpread,
						slotIndex  = selSlotIdx,
						name       = rName,
						facet      = facet,
						x          = rx,
						y          = ry,
						t2aX       = tx,
						t2aY       = ty,
						rawCoords  = cText,
					}
					THN.RuneEntries[#THN.RuneEntries + 1] = newEntry
					updated      = true
					updatedEntry = newEntry
				end

				if updated then
					if updatedEntry and THN.IsHomeRuneName(updatedEntry.name) then
						THN.Settings.HomeRuneKey = THN.MakeRuneKey(updatedEntry)
						THN.SaveAllSettings()
					end
					THN.SavePersistentData()
					THN.RecomputeRouteCandidates()
				end

				if scan and scan.bookKey == bookKey and scan.phase == "scan" then
					scan.recordedSlots = scan.recordedSlots or {}
					local recKey = tostring(curSpread) .. ":" .. tostring(selSlotIdx)
					local firstRecord = not scan.recordedSlots[recKey]
					scan.recordedSlots[recKey] = true
					if scan.nextSlot == selSlotIdx then
						scan.nextSlot = selSlotIdx + 1
					end
					if scan.waitingSlot == selSlotIdx then
						scan.waitingSlot = nil
						scan.attempts    = 0
						scan.waitElapsed = 0
					end
					scan.lastProgressAt     = nowClk
					scan.watchdogRecaptured = false
					scan.missingBtnRetries  = 0
					scan.cooldown           = 0.20
					local sideTag = (selSlotIdx <= 8) and ("左" .. tostring(selSlotIdx)) or ("右" .. tostring(selSlotIdx - 8))
					local fNameJP = THN.FacetNamesJP[facet] or "?"
					if firstRecord then
						THN.AddScanLog(
							"ok",
							string.format("  ✓ P%d-%s 「%s」 -> %s (%d, %d)  [%s]", curSpread, sideTag, rName, fNameJP, rx, ry, cText),
							true
						)
						THN.NotifyChat(
							string.format("  [アトラス P%d-%s] 「%s」 -> %s (%d, %d)", curSpread, sideTag, rName, fNameJP, rx, ry)
						)
					end
					THN.SetScanStatus(
						"reading",
						string.format("★ 読み取り中: ルニックアトラス「%s」 (%dページ目 %s: %s)", bTitle, curSpread, sideTag, rName),
						string.format("座標 (%d, %d) [%s] を記憶しました — 続けて自動読み取り中...", rx, ry, fNameJP),
						"全ページの読み取りが完了するまで本を閉じずにお待ちください。"
					)
				end

				THN.RefreshUI()
				THN.RefreshSettingsUI()
				return
			end
		end
	end

	if facetRefined then
		THN.SavePersistentData()
		THN.RecomputeRouteCandidates()
		THN.RefreshUI()
		THN.RefreshSettingsUI()
	end
end

local function FinishActiveAtlasScan(scan)
	if not scan then return end
	local totalForBook = 0
	for _, r in ipairs(THN.RuneEntries) do
		if IsSameScannedBook(r, scan.bookId or 0, "atlas", scan.bookName or "", scan.bookKey) then
			totalForBook = totalForBook + 1
		end
	end
	if scan.bookKey and scan.bookKey ~= "" then
		THN.FinishedAtlasBooks[scan.bookKey] = true
	end
	THN.AtlasAutoScan = nil
	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()
	local bNameStr  = tostring(scan.bookName or "ルニックアトラス")
	local aSkipList = scan.skippedList or {}
	local aSkipCnt  = #aSkipList
	local aTotal    = totalForBook + aSkipCnt
	if aSkipCnt > 0 then
		local skipJoined = table.concat(aSkipList, ", ")
		THN.AddScanLog("warn", string.format("  [対象外内訳] %s (六分儀対象外/ダンジョン等はUO仕様上座標なし)", skipJoined), true)
		THN.AddScanLog("complete", string.format("★ ルニックアトラス「%s」読取完了: %d / %d 箇所記憶 (対象外 %d 箇所: ダンジョン等・UO仕様 / 累計 %d個)", bNameStr, totalForBook, aTotal, aSkipCnt, #THN.RuneEntries), true)
		THN.SetScanStatus(
			"complete",
			string.format("★ 「%s」 %d / %d 箇所記憶 (対象外 %d 箇所: ダンジョン等・UO仕様)", bNameStr, totalForBook, aTotal, aSkipCnt),
			string.format("対象外: %s (累計 %d 個記憶中)", skipJoined, #THN.RuneEntries),
			string.format("現在合計 %d 個のルーン座標を記憶しています。", #THN.RuneEntries)
		)
		THN.NotifyChat(string.format("★ルニックアトラス「%s」読取完了: %d / %d 箇所記憶 (対象外 %d 箇所: %s / 合計 %d 個)", bNameStr, totalForBook, aTotal, aSkipCnt, skipJoined, #THN.RuneEntries))
	else
		THN.AddScanLog("complete", string.format("★ ルニックアトラス「%s」全ページ読取完了: %d個記憶 (累計 %d個)", bNameStr, totalForBook, #THN.RuneEntries), true)
		THN.SetScanStatus(
			"complete",
			string.format("★ ルニックアトラス「%s」の全ページ読み取り完了！ (%d箇所記憶)", bNameStr, totalForBook),
			"読み取りが完了しました！続けて別の本を開くか、[★ルーン読取中:終了] を押してください。",
			string.format("現在合計 %d 個のルーン座標を記憶しています。", #THN.RuneEntries)
		)
		THN.NotifyChat(string.format("★ルニックアトラス「%s」の全ページ読み取り完了！ (%d箇所記憶 / 合計 %d 個)", bNameStr, totalForBook, #THN.RuneEntries))
	end
	THN.RefreshUI()
	THN.RefreshSettingsUI()
end

-- BUG-238: Helper to live-recapture active Runic Atlas gump when state.rawWindowName became nil/stale
local function TryRecaptureLiveAtlasForCast(RB, ignoreRawWin)
	if not RB or not RB.FindActiveRunicAtlas or not RB.OnRunicAtlasUpdated then
		return nil
	end
	local foundWin, foundId, foundData = RB.FindActiveRunicAtlas()
	if not foundWin or foundWin == "" or not DoesWindowNameExist(foundWin) then
		return nil
	end
	if ignoreRawWin and foundWin == ignoreRawWin then
		return nil
	end
	if RB.AtlasState then
		RB.AtlasState.staleIgnoreUntil = 0
		RB.AtlasState.staleRawWin      = nil
		RB.AtlasState.staleRawSig      = nil
		RB.AtlasState.lastSignature    = ""
	end
	pcall(RB.OnRunicAtlasUpdated, foundId, foundData, foundWin)
	local st = RB.AtlasState
	if st and st.rawWindowName and DoesWindowNameExist(st.rawWindowName) and st.slots and next(st.slots) ~= nil then
		return st
	end
	return nil
end

-- BUG-238: Helper to safely resend rawUse for a book after UO object delay or transient gump loss
local function SendRawBookUseForCast(RB, bookId, isAtlas, now)
	bookId = tonumber(bookId) or 0
	if bookId <= 0 then return false end
	THN.TrackItemUseForBooks(bookId)
	local rbNow = (Interface and Interface.TimeSinceLogin) or 0
	if isAtlas then
		THN.LastUsedAtlasId   = bookId
		THN.LastUsedAtlasTime = now
		THN.LastUsedBookTime  = -999
		if RB then
			RB.LastUsedItemId       = bookId
			RB.LastUsedItemTime     = rbNow
			RB.LastUsedAtlasId      = bookId
			RB.LastUsedAtlasTime    = rbNow
			RB.LastUsedRunebookTime = -999
		end
	else
		THN.LastUsedBookId    = bookId
		THN.LastUsedBookTime  = now
		THN.LastUsedAtlasTime = -999
		if RB then
			RB.LastUsedItemId       = bookId
			RB.LastUsedItemTime     = rbNow
			RB.LastUsedRunebookId   = bookId
			RB.LastUsedRunebookTime = rbNow
			RB.LastUsedAtlasTime    = -999
		end
	end
	local rawUse = THN._OrigUserActionUseItem or UserActionUseItem
	if rawUse then
		pcall(rawUse, bookId, false)
		return true
	end
	return false
end

-- BUG-502: Silent Runebook / Runic Atlas suppression API for THN quick-travel casts
THN.SilentBookSuppress = THN.SilentBookSuppress or nil

function THN.ArmSilentBookSuppress(isAtlas, durationSec)
	local now = THN.Clock or 0
	THN.SilentBookSuppress = {
		isAtlas = (isAtlas == true),
		untilAt = now + (tonumber(durationSec) or 0.45),
	}
end

function THN.ClearSilentBookSuppress()
	THN.SilentBookSuppress = nil
end

function THN.IsSilentBookCastActive(isAtlas)
	local wantAtlas = (isAtlas == true)
	local pc = THN.PendingCast
	if pc and pc.silentBook == true then
		local pcIsAtlas = (pc.rune and pc.rune.bookType == "atlas") or false
		if pcIsAtlas == wantAtlas then
			return true
		end
	end
	local sup = THN.SilentBookSuppress
	if sup then
		local now = THN.Clock or 0
		if now < (sup.untilAt or 0) then
			if (sup.isAtlas == true) == wantAtlas then
				return true
			end
		else
			THN.SilentBookSuppress = nil
		end
	end
	return false
end

-- BUG-035 & BUG-238: Fail-Closed PendingCast state machine (never casts without rune name + server selection verification!)
function THN.StepPendingCast(dt)
	local pc = THN.PendingCast
	if not pc then return end

	local RB   = Artemis and Artemis.RunebookManager
	local rune = pc.rune
	local isAtlas = (rune and rune.bookType == "atlas") or false

	-- BUG-502: Unified abort helper that closes any hidden raw gump left open during silent travel
	local function AbortPendingCast(msg)
		local wasSilent = (pc and pc.silentBook == true)
		THN.PendingCast = nil
		if wasSilent then
			THN.ArmSilentBookSuppress(isAtlas, 0.45)
			local stClose = RB and (isAtlas and RB.AtlasState or RB.RunebookState) or nil
			if stClose and RB.CloseBook then
				pcall(RB.CloseBook, stClose)
			end
		end
		if msg and msg ~= "" then
			THN.NotifyChat(msg)
		end
	end

	pc.expireAt = (pc.expireAt or 0) - dt
	if pc.expireAt <= 0 then
		local stDiag = RB and (isAtlas and RB.AtlasState or RB.RunebookState) or nil
		local hasRawDiag = (stDiag and stDiag.rawWindowName and DoesWindowNameExist(stDiag.rawWindowName)) and "yes" or "no"
		local diagTag = string.format("(%s/rdy:%s/sp:%s/raw:%s)",
			tostring(pc.waitAction or "none"),
			pc.gumpReady and "1" or "0",
			tostring(pc.spreadIdx or "?"),
			hasRawDiag)
		AbortPendingCast(string.format("「%s」への転送がタイムアウトしたため安全中止しました。 %s", tostring(rune and rune.name or ""), diagTag))
		return
	end

	local now = THN.Clock or 0
	if not RB then return end

	if not rune then
		AbortPendingCast(nil)
		return
	end

	-- Timeout retry guard & BUG-229/BUG-238 waitAction=="open" recovery + object-delay rawUse auto-retry
	if not pc.gumpReady then
		local waitElapsed = now - (pc.actionSentAt or 0)
		if pc.waitAction == "open" then
			if waitElapsed >= 0.45 then
				local stOpen = isAtlas and RB.AtlasState or RB.RunebookState
				if stOpen and stOpen.rawWindowName and DoesWindowNameExist(stOpen.rawWindowName)
					and stOpen.slots and next(stOpen.slots) ~= nil then
					local isOldRaw = (pc.fromRawWin ~= nil and stOpen.rawWindowName == pc.fromRawWin
						and pc.fromUpdateSeq ~= nil and stOpen.updateSeq == pc.fromUpdateSeq)
					local readyToPromote = (not isOldRaw) and ((not isAtlas)
						or (pc.fromUpdateSeq == nil or stOpen.updateSeq ~= pc.fromUpdateSeq)
						or (pc.silentBook == true)
						or (stOpen.winName and DoesWindowNameExist(stOpen.winName) and WindowGetShowing(stOpen.winName)))
					if readyToPromote then
						pc.waitAction = nil
						pc.fromRawWin = nil
						pc.gumpReady  = true
						pc.gumpState  = stOpen
						pc.nextStepAt = now + 0.12
					end
				end
			end
			-- BUG-238: After 1.35s without open response, try live atlas recapture first, then 1x automatic rawUse retry (UO object delay recovery)
			if not pc.gumpReady and waitElapsed >= 1.35 and not pc.rawUseRetried then
				local bid = tonumber(pc.bookId) or tonumber(rune.bookId) or 0
				local recaptured = isAtlas and TryRecaptureLiveAtlasForCast(RB, pc.fromRawWin) or nil
				if recaptured then
					pc.waitAction = nil
					pc.fromRawWin = nil
					pc.gumpReady  = true
					pc.gumpState  = recaptured
					pc.nextStepAt = now + 0.12
				elseif bid > 0 then
					pc.rawUseRetried = true
					pc.actionSentAt  = now
					SendRawBookUseForCast(RB, bid, isAtlas, now)
				end
			end
		elseif isAtlas and pc.waitAction and pc.waitAction ~= "open" and waitElapsed >= 1.35 then
			-- BUG-238: Always bump actionSentAt to prevent per-frame retryCount burst, and live-recapture if rawWindowName is nil
			pc.actionSentAt = now
			pc.retryCount   = (pc.retryCount or 0) + 1
			if pc.retryCount > 2 then
				AbortPendingCast(string.format("「%s」のアトラス応答が確認できなかったため転送を中止しました。", tostring(rune.name or "")))
				return
			end
			local stRetry = RB.AtlasState
			if not (stRetry and stRetry.rawWindowName and DoesWindowNameExist(stRetry.rawWindowName)) then
				stRetry = TryRecaptureLiveAtlasForCast(RB, nil)
			end
			if stRetry and stRetry.rawWindowName and DoesWindowNameExist(stRetry.rawWindowName) then
				pc.waitAction = nil
				pc.gumpReady  = true
				pc.gumpState  = stRetry
				pc.nextStepAt = now
			end
		end
		if not pc.gumpReady then
			return
		end
	end

	if now < (pc.nextStepAt or 0) then
		return
	end

	local state = pc.gumpState or (isAtlas and RB.AtlasState or RB.RunebookState)
	if not state or not state.rawWindowName or not DoesWindowNameExist(state.rawWindowName) then
		-- BUG-238: Eliminate 12s silent freeze when gumpReady==true and rawWindowName became nil/rebuilding
		if isAtlas then
			local recaptured = TryRecaptureLiveAtlasForCast(RB, nil)
			if recaptured then
				state        = recaptured
				pc.gumpState = recaptured
			end
		end
		if not state or not state.rawWindowName or not DoesWindowNameExist(state.rawWindowName) then
			pc.gumpReady = false
			pc.gumpState = nil
			local bid = tonumber(pc.bookId) or tonumber(rune.bookId) or 0
			if (pc.reopenCount or 0) < 1 and bid > 0 then
				pc.reopenCount   = (pc.reopenCount or 0) + 1
				pc.waitAction    = "open"
				pc.fromRawWin    = nil
				pc.fromUpdateSeq = (isAtlas and RB.AtlasState and RB.AtlasState.updateSeq) or nil
				pc.actionSentAt  = now
				pc.nextStepAt    = now + 0.18
				SendRawBookUseForCast(RB, bid, isAtlas, now)
			end
			return
		end
	end

	-- Consume gumpReady BEFORE clicking so each server gump triggers at most 1 action
	pc.gumpReady = false
	pc.gumpState = nil

	local targetSlot = tonumber(rune.slotIndex) or 1
	local actKey     = ResolveEffectiveRecallKey(pc.actionKey, state)

	-- Normal Runebook: verify rune name on spread before casting
	if not isAtlas then
		local matchedSlot = FindRuneSlotOnSpread(state, targetSlot, rune.name)
		if not matchedSlot then
			AbortPendingCast(string.format("「%s」がルーンブック内に見つからないため転送を中止しました。再度ルーン読取を実行してください。", tostring(rune.name or "")))
			return
		end
		if LegacyRunebook and LegacyRunebook.selectRuneType then
			LegacyRunebook.selectRuneType[state.rawWindowName] = matchedSlot
			LegacyRunebook.CurrentSelection = matchedSlot
		end
		state.selectedSlot = matchedSlot
		local wasSilent = (pc.silentBook == true)
		THN.PendingCast = nil
		if wasSilent then
			THN.ArmSilentBookSuppress(false, 0.45)
		end
		if RB.OnActionClicked then
			pcall(RB.OnActionClicked, state, actKey)
		end
		return
	end

	-- Runic Atlas Fail-Closed state machine
	local curSpreadSig = BuildAtlasSpreadSig(state)
	local targetSpread = tonumber(rune.pageSpread) or 1

	-- Step 1: Anchor to Page 1 (PREV_PAGE == nil)
	if not pc.syncedStart then
		if state.actionButtons and state.actionButtons["PREV_PAGE"] ~= nil then
			pc.waitAction    = "rewind"
			pc.fromRawWin    = state.rawWindowName
			pc.fromSpreadSig = curSpreadSig
			pc.fromUpdateSeq = state.updateSeq
			pc.actionSentAt  = now
			if RB.OnPageButtonClicked then
				pcall(RB.OnPageButtonClicked, state, "PREV_PAGE")
			end
			return
		else
			pc.syncedStart   = true
			pc.spreadIdx     = 1
			state.pageSpread = 1
		end
	end

	local curSpread = tonumber(pc.spreadIdx) or tonumber(state.pageSpread) or 1

	-- Step 2: Advance to targetSpread (unless already searching across pages)
	if not pc.searchMode and curSpread ~= targetSpread then
		local pageDir = (curSpread < targetSpread) and "NEXT_PAGE" or "PREV_PAGE"
		if state.actionButtons and state.actionButtons[pageDir] ~= nil then
			pc.waitAction    = "turn_page"
			pc.turnDir       = pageDir
			pc.fromRawWin    = state.rawWindowName
			pc.fromSpreadSig = curSpreadSig
			pc.fromUpdateSeq = state.updateSeq
			pc.actionSentAt  = now
			if RB.OnPageButtonClicked then
				pcall(RB.OnPageButtonClicked, state, pageDir)
			end
			return
		end
	end

	-- Step 3: Rune name verification gate (never cast by slot number alone!)
	local matchedSlot = FindRuneSlotOnSpread(state, targetSlot, rune.name)
	if not matchedSlot then
		if not pc.searchMode then
			-- Start cross-page search (handles moved/shifted runes)
			pc.searchMode      = true
			pc.searchPagesLeft = 2
		end
		if (pc.searchPagesLeft or 0) > 0 and state.actionButtons and state.actionButtons["NEXT_PAGE"] ~= nil then
			pc.searchPagesLeft = pc.searchPagesLeft - 1
			pc.waitAction      = "turn_page"
			pc.turnDir         = "NEXT_PAGE"
			pc.fromRawWin      = state.rawWindowName
			pc.fromSpreadSig   = curSpreadSig
			pc.fromUpdateSeq   = state.updateSeq
			pc.actionSentAt    = now
			if RB.OnPageButtonClicked then
				pcall(RB.OnPageButtonClicked, state, "NEXT_PAGE")
			end
			return
		end
		-- Fail-Closed: abort safely rather than recalling to the wrong spot!
		AbortPendingCast(string.format("「%s」がアトラス内に見つからないため転送を中止しました。再度ルーン読取を実行してください。", tostring(rune.name or "")))
		return
	end

	-- Step 4: Verify server selection on matchedSlot (BUG-229 & BUG-244: accept authoritative serverSelNameW exact match)
	local slotObj = state.slots and state.slots[matchedSlot]
	local expNorm = NormalizeRuneName(rune.name)
	local selNameNorm = NormalizeRuneName(state.serverSelNameW)
	local isConfirmedSelected = (
		(tonumber(state.serverSelectedSlot) == matchedSlot)
		and (
			(slotObj and slotObj.isSelectedHighlight == true)
			or (state.serverSelectedByHighlight == true)
			or (selNameNorm ~= "" and selNameNorm == expNorm)
		)
	) or (
		selNameNorm ~= "" and selNameNorm == expNorm
		and (tonumber(state.serverSelectedSlot) == matchedSlot or tonumber(state.selectedSlot) == matchedSlot)
	)

	if not isConfirmedSelected then
		pc.selectAttempts = (pc.selectAttempts or 0) + 1
		if pc.selectAttempts > 3 then
			AbortPendingCast(string.format("「%s」の選択確定ができなかったため転送を中止しました。", tostring(rune.name or "")))
			return
		end
		pc.waitAction       = "select_slot"
		pc.selectTargetSlot = matchedSlot
		pc.fromRawWin       = state.rawWindowName
		pc.fromSpreadSig    = curSpreadSig
		pc.fromUpdateSeq    = state.updateSeq
		pc.actionSentAt     = now
		if RB.OnRuneRowClicked then
			pcall(RB.OnRuneRowClicked, state, matchedSlot, true)
		end
		return
	end

	-- Step 5: Final 4-point assertion before casting!
	local btnWin = state.actionButtons and state.actionButtons[actKey]
	if not btnWin or not DoesWindowNameExist(btnWin) then
		AbortPendingCast(string.format("「%s」の移動ボタンが見つからないため転送を中止しました。", tostring(rune.name or "")))
		return
	end

	local wasSilent = (pc.silentBook == true)
	THN.PendingCast = nil
	if wasSilent then
		THN.ArmSilentBookSuppress(true, 0.45)
	end
	if RB.OnActionClicked then
		pcall(RB.OnActionClicked, state, actKey)
	end
end

function THN.StepBookScan(dt)
	THN.StepPendingCast(dt)

	local scan = THN.AtlasAutoScan
	if not scan then return end
	if not THN.RuneScanMode then
		THN.AtlasAutoScan = nil
		return
	end

	if scan.wrapDetected then
		FinishActiveAtlasScan(scan)
		return
	end

	local RB = Artemis and Artemis.RunebookManager
	local st = RB and RB.AtlasState
	if not st then return end

	-- If Atlas window was closed by user before finishing, abort cleanly
	local atlasUiShown = DoesWindowNameExist(st.winName or "") and WindowGetShowing(st.winName or "")
	if not atlasUiShown and (not st.rawWindowName or not DoesWindowNameExist(st.rawWindowName)) then
		scan.closedGrace = (scan.closedGrace or 0) + dt
		if scan.closedGrace > 2.5 then
			THN.AtlasAutoScan = nil
			THN.AddScanLog("warn", "[!] ルニックアトラスが閉じられたため自動読み取りを中断しました", true)
			THN.SetScanStatus(
				"reading",
				"ルニックアトラスが閉じられたため、自動読み取りを中断しました。",
				"続きから読み取る場合は、もう一度ルニックアトラスを開いてください。",
				""
			)
		end
		return
	end
	scan.closedGrace = 0

	-- BUG-240: Eliminate permanent deadlock when st.rawWindowName == nil (live recapture + bounded timeout + progress watchdog)
	local nowScan = THN.Clock or 0
	if not st.rawWindowName or not DoesWindowNameExist(st.rawWindowName) then
		scan.nilRawElapsed = (scan.nilRawElapsed or 0) + dt
		-- BUG-242: Wait 1.45s (> RunebookManager's 1.25s staleIgnoreUntil) before forced recapture so old page is never re-parsed early
		if scan.nilRawElapsed >= 1.45 and not scan.nilRawRecaptureTried then
			scan.nilRawRecaptureTried = true
			local recaptured = TryRecaptureLiveAtlasForCast(RB, nil)
			if recaptured then
				st = recaptured
				scan.nilRawElapsed        = 0
				scan.nilRawRecaptureTried = false
			end
		end
		if not st.rawWindowName or not DoesWindowNameExist(st.rawWindowName) then
			if scan.nilRawElapsed > 2.8 and (scan.waitingPageTurn or scan.waitingSlot) then
				if scan.waitingPageTurn then
					scan.waitingPageTurn = false
					scan.waitElapsed     = 0
					scan.lastProgressAt  = nowScan
					if scan.phase == "scan" then
						THN.AddScanLog("warn", "[!] 次ページ応答タイムアウトのため走査を完了します", true)
						FinishActiveAtlasScan(scan)
						return
					else
						scan.phase       = "scan"
						scan.spreadIdx   = 1
						scan.nextSlot    = 1
						scan.cooldown    = 0.15
					end
				elseif scan.waitingSlot then
					local sideTag = (scan.waitingSlot <= 8) and ("左" .. tostring(scan.waitingSlot)) or ("右" .. tostring(scan.waitingSlot - 8))
					THN.AddScanLog("warn", string.format("  [!] P%d-%s 生ガンプ応答タイムアウトのためスキップ", scan.spreadIdx or 1, sideTag))
					scan.waitingSlot    = nil
					scan.attempts       = 0
					scan.waitElapsed    = 0
					scan.lastProgressAt = nowScan
					TryRecaptureLiveAtlasForCast(RB, nil)
				end
			end
			if scan.nilRawElapsed > 5.0 then
				THN.AddScanLog("warn", "[!] ルニックアトラスの生ガンプ応答が復旧しないため走査を安全終了します", true)
				FinishActiveAtlasScan(scan)
				return
			end
			return
		end
	end
	scan.nilRawElapsed        = 0
	scan.nilRawRecaptureTried = false

	-- BUG-240: Progress watchdog (8.0s stall -> 1x live recapture; 12.0s stall -> log diagnostic state & finish safely)
	local stallSec = nowScan - (scan.lastProgressAt or scan.startedAt or nowScan)
	if stallSec >= 8.0 and not scan.watchdogRecaptured then
		scan.watchdogRecaptured = true
		THN.AddScanLog("warn", string.format("[!] 走査が %.1f秒停滞したためアトラスを再捕捉します (phase:%s / P%d / next:%d / wait:%s)",
			stallSec, tostring(scan.phase or "?"), scan.spreadIdx or 1, scan.nextSlot or 1, tostring(scan.waitingSlot or "-")))
		local recaptured = TryRecaptureLiveAtlasForCast(RB, nil)
		if recaptured then
			st = recaptured
		end
	elseif stallSec >= 12.0 then
		THN.AddScanLog("warn", string.format("[!] 走査が 12秒間無進展のため安全完了します (phase:%s / P%d / next:%d / wait:%s)",
			tostring(scan.phase or "?"), scan.spreadIdx or 1, scan.nextSlot or 1, tostring(scan.waitingSlot or "-")), true)
		FinishActiveAtlasScan(scan)
		return
	end

	-- Handle waiting for a page turn (PREV_PAGE rewind or NEXT_PAGE advance)
	if scan.waitingPageTurn then
		scan.waitElapsed = (scan.waitElapsed or 0) + dt
		if scan.waitElapsed >= 1.35 then
			local dirKey = scan.pageTurnDir or "NEXT_PAGE"
			-- BUG-242: Allow up to 3 page-turn retries during rewind so we never abort on a mid-book page
			local maxPageAttempts = (scan.phase == "rewind") and 3 or 2
			if (scan.pageTurnAttempts or 1) < maxPageAttempts and st.actionButtons and st.actionButtons[dirKey] and DoesWindowNameExist(st.actionButtons[dirKey]) then
				scan.pageTurnAttempts = (scan.pageTurnAttempts or 1) + 1
				scan.waitElapsed      = 0
				scan.cooldown         = 0.40
				THN.AddScanLog("info", string.format("<< ページ切替を再試行中 (%s #%d)...", dirKey == "PREV_PAGE" and "前頁" or "次頁", scan.pageTurnAttempts))
				pcall(RB.OnPageButtonClicked, st, dirKey)
				return
			else
				scan.waitingPageTurn  = false
				scan.pageTurnAttempts = 0
				scan.waitElapsed      = 0
				if scan.phase == "rewind" then
					scan.phase       = "scan"
					scan.spreadIdx   = 1
					scan.nextSlot    = 1
					st.pageSpread    = 1
				else
					THN.AddScanLog("info", "→ これ以上のページ更新がないため最終ページとして完了します", true)
					FinishActiveAtlasScan(scan)
					return
				end
			end
		else
			return
		end
	end

	-- Keep pageSpread synchronized with our deterministic scanner spreadIdx
	if scan.phase == "scan" then
		st.pageSpread = scan.spreadIdx or 1
	end

	-- Handle timeout/retry if rawWindowName IS present but waitingSlot still hasn't resolved
	if scan.waitingSlot then
		scan.waitElapsed = (scan.waitElapsed or 0) + dt
		local wSlot = st.slots and st.slots[scan.waitingSlot]
		local stCText = tostring(st.coordsText or "")
		local stCLow  = stCText:lower()
		local stIsNonSex = (stCLow == "nowhere")
			or (stCLow:find("i cannot tell where i am", 1, true) ~= nil)
			or (stCText:find("現在位置が分かりません", 1, true) ~= nil)
			or (stCText:find("現在位置がわかりません", 1, true) ~= nil)
			or (stCText:find("どこにいるか", 1, true) ~= nil)
		if tonumber(st.serverSelectedSlot) == scan.waitingSlot and (IsValidSextantCoordsText(st.coordsText) or stIsNonSex) then
			THN.OnAtlasStateUpdated(st)
			if scan.waitingSlot == nil then
				return
			end
		end
		if scan.waitElapsed >= 1.15 then
			if (scan.attempts or 1) < 2 and wSlot and not wSlot.isEmpty and wSlot.btnWin and DoesWindowNameExist(wSlot.btnWin) then
				scan.attempts    = (scan.attempts or 1) + 1
				scan.waitElapsed = 0
				scan.cooldown    = 0.35
				-- BUG-240: Pass forcePress=true so retry is never silently skipped if serverSelectedSlot == waitingSlot
				pcall(RB.OnRuneRowClicked, st, scan.waitingSlot, true)
				return
			else
				local wName   = wSlot and TrimStr(S(wSlot.nameW or L""):gsub("<[^>]+>", "")) or "?"
				local sideTag = (scan.waitingSlot <= 8) and ("左" .. tostring(scan.waitingSlot)) or ("右" .. tostring(scan.waitingSlot - 8))
				THN.AddScanLog("warn", string.format("  [!] P%d-%s 「%s」 座標応答なしのためスキップ", scan.spreadIdx or 1, sideTag, wName))
				scan.waitingSlot        = nil
				scan.attempts           = 0
				scan.waitElapsed        = 0
				scan.lastProgressAt     = nowScan
				scan.watchdogRecaptured = false
			end
		else
			return
		end
	end

	scan.cooldown = (scan.cooldown or 0) - dt
	if scan.cooldown > 0 then return end

	-- Phase 0: Rewind to Page 1 if PREV_PAGE dog-ear exists
	if scan.phase == "rewind" then
		local prevBtn = st.actionButtons and st.actionButtons["PREV_PAGE"]
		if prevBtn and DoesWindowNameExist(prevBtn) and (scan.rewindClicks or 0) < 6 then
			local curSig, curCnt = BuildAtlasSpreadSig(st)
			scan.lastRewindSig      = (curSig ~= "") and curSig or ("__EMPTY__:" .. tostring(curCnt))
			scan.rewindClicks       = (scan.rewindClicks or 0) + 1
			scan.waitingPageTurn    = true
			scan.pageTurnFromRawWin = st.rawWindowName
			scan.pageTurnFromSig    = curSig
			scan.pageTurnAt         = THN.Clock or 0
			scan.pageTurnDir        = "PREV_PAGE"
			scan.pageTurnAttempts   = 1
			scan.waitElapsed        = 0
			scan.cooldown           = 0.36
			THN.AddScanLog("info", string.format("<< 1ページ目の先頭へ戻るため前ページを押下 (#%d)...", scan.rewindClicks))
			pcall(RB.OnPageButtonClicked, st, "PREV_PAGE")
			return
		else
			scan.phase       = "scan"
			scan.spreadIdx   = 1
			scan.nextSlot    = 1
			scan.waitingSlot = nil
			st.pageSpread    = 1
			local curSig, curCnt = BuildAtlasSpreadSig(st)
			scan.seenSpreads = {}
			if curCnt > 0 and curSig ~= "" then
				scan.seenSpreads[curSig] = 1
			end
		end
	end

	-- Phase 1: Click each valid non-empty slot 1..16 on current spread
	while scan.nextSlot <= 16 do
		local sl = st.slots and st.slots[scan.nextSlot]
		local rName = sl and TrimStr(S(sl.nameW or L""):gsub("<[^>]+>", "")) or ""
		if sl and not sl.isEmpty and not IsInvalidAtlasRuneName(rName) and sl.btnWin then
			local targetSlot = scan.nextSlot
			local recKey     = tostring(scan.spreadIdx or 1) .. ":" .. tostring(targetSlot)

			-- If this slot is ALREADY red-highlighted on this spread with valid coordinates, record directly without extra server click!
			if sl.isSelectedHighlight and tonumber(st.serverSelectedSlot) == targetSlot and IsValidSextantCoordsText(st.coordsText) then
				scan.nextSlot    = targetSlot + 1
				scan.waitingSlot = targetSlot
				if not (scan.recordedSlots and scan.recordedSlots[recKey]) then
					THN.OnAtlasStateUpdated(st)
				end
				scan.waitingSlot = nil
				scan.cooldown    = 0.08
				return
			end

			if not DoesWindowNameExist(sl.btnWin) then
				-- BUG-240: Bounded retry + live recapture instead of infinite spin when sl.btnWin vanished
				scan.missingBtnRetries = (scan.missingBtnRetries or 0) + 1
				if scan.missingBtnRetries <= 2 then
					TryRecaptureLiveAtlasForCast(RB, nil)
					scan.cooldown = 0.25
					return
				elseif scan.missingBtnRetries < 4 then
					scan.cooldown = 0.25
					return
				else
					local sideTag = (targetSlot <= 8) and ("左" .. tostring(targetSlot)) or ("右" .. tostring(targetSlot - 8))
					THN.AddScanLog("warn", string.format("  [!] P%d-%s 「%s」 ボタン未検出のためスキップ", scan.spreadIdx or 1, sideTag, rName))
					scan.missingBtnRetries  = 0
					scan.nextSlot           = targetSlot + 1
					scan.lastProgressAt     = nowScan
					scan.watchdogRecaptured = false
					scan.cooldown           = 0.12
					return
				end
			end
			scan.missingBtnRetries = 0

			scan.nextSlot    = targetSlot + 1
			scan.waitingSlot = targetSlot
			scan.attempts    = 1
			scan.waitElapsed = 0
			scan.cooldown    = 0.32
			pcall(RB.OnRuneRowClicked, st, targetSlot)
			return
		else
			scan.nextSlot = scan.nextSlot + 1
		end
	end

	-- Phase 2: Finished all non-empty slots on current spread -> turn NEXT_PAGE if available
	local nextBtn = st.actionButtons and st.actionButtons["NEXT_PAGE"]
	local hasNextPage = (nextBtn ~= nil and DoesWindowNameExist(nextBtn))
	if hasNextPage and (scan.spreadIdx or 1) < 3 then
		local curSig = BuildAtlasSpreadSig(st)
		scan.spreadIdx          = (scan.spreadIdx or 1) + 1
		scan.nextSlot           = 1
		scan.waitingSlot        = nil
		scan.waitingPageTurn    = true
		scan.pageTurnFromRawWin = st.rawWindowName
		scan.pageTurnFromSig    = curSig
		scan.pageTurnAt         = THN.Clock or 0
		scan.pageTurnDir        = "NEXT_PAGE"
		scan.pageTurnAttempts   = 1
		scan.waitElapsed        = 0
		scan.lastProgressAt     = nowScan
		scan.watchdogRecaptured = false
		scan.cooldown           = 0.45
		THN.AddScanLog("step", string.format("→ %dページ目の読取完了 -> 次ページボタン押下 (%dページ目へ移動中...)", scan.spreadIdx - 1, scan.spreadIdx), true)
		pcall(RB.OnPageButtonClicked, st, "NEXT_PAGE")
		THN.SetScanStatus(
			"reading",
			string.format("★ ルニックアトラス「%s」 %dページ目の読取完了 → %dページ目へ移動中...", tostring(scan.bookName or "ルニックアトラス"), scan.spreadIdx - 1, scan.spreadIdx),
			"ページを自動でめくって残りのルーンを読み取っています...",
			""
		)
	else
		FinishActiveAtlasScan(scan)
	end
end

----------------------------------------------------------------
-- 8. Bag Map / Dragon Nest / SOS / Davies' Locker Detection
----------------------------------------------------------------
function THN.GetPlayerBackpackId()
	if ContainerWindow and ContainerWindow.PlayerBackpack and tonumber(ContainerWindow.PlayerBackpack) and tonumber(ContainerWindow.PlayerBackpack) > 0 then
		return tonumber(ContainerWindow.PlayerBackpack)
	end
	local eqSlot = (EquipmentData and EquipmentData.EQPOS_BACKPACK) or 21
	if WindowData and WindowData.PlayerEquipmentSlot then
		if not WindowData.PlayerEquipmentSlot[eqSlot] and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, eqSlot)
		end
		local eq = WindowData.PlayerEquipmentSlot[eqSlot]
		if eq and tonumber(eq.objectId) and tonumber(eq.objectId) > 0 then
			return tonumber(eq.objectId)
		end
	end
	return 0
end

local function CleanPropertyString(wsOrStr)
	if not wsOrStr then return "" end
	local s = THN.WToUTF8(wsOrStr)
	s = s:gsub("<[^>]+>", "")
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	return s
end

local function IsTatteredText(str)
	if not str or str == "" then return false end
	local s   = tostring(str)
	local low = s:lower()
	return (s:find("ぼろぼろ", 1, true) ~= nil)
		or (s:find("解読不能", 1, true) ~= nil)
		or (low:find("tattered", 1, true) ~= nil)
		or (low:find("unreadable", 1, true) ~= nil)
end

-- BUG-025: 6-tier Dragon's Nest size parser (longest-first to avoid "大型" shadowing "超大型")
local function ParseDragonNestSize(str)
	if not str or str == "" then return nil, nil, nil end
	local s   = tostring(str)
	local low = s:lower()
	if s:find("超巨大", 1, true) or low:find("super massive", 1, true) then
		return 6, "超巨大", "Super"
	elseif s:find("極大", 1, true) or low:find("massive", 1, true) or low:find("major", 1, true) or low:find("colossal", 1, true) then
		return 5, "極大", "Mass"
	elseif s:find("超大型", 1, true) or low:find("grand", 1, true) then
		return 4, "超大型", "Grand"
	elseif s:find("大型", 1, true) or low:find("greater", 1, true) or low:find("large", 1, true) then
		return 3, "大型", "Great"
	elseif s:find("中型", 1, true) or low:find("medium", 1, true) then
		return 3, "中型", "Med"
	elseif s:find("小型", 1, true) or low:find("lesser", 1, true) or low:find("small", 1, true) then
		return 2, "小型", "Less"
	elseif s:find("ひな", 1, true) or low:find("fledgling", 1, true) then
		return 1, "ひな", "Fledg"
	elseif s:find("微小", 1, true) or low:find("minor", 1, true) or low:find("tiny", 1, true) then
		return 1, "微小", "Minor"
	end
	local dynSize = s:match("^A?([^の]+)の竜の巣")
	if dynSize and dynSize ~= "" and #dynSize <= 12 then
		return nil, dynSize, dynSize
	end
	return nil, nil, nil
end

local function ParseMapLevelFromText(str)
	if not str or str == "" then return nil end
	local low = str:lower()
	local lv = tonumber(str:match("レベル%s*(%d+)"))
		or tonumber(low:match("level%s*(%d+)"))
		or tonumber(low:match("lv%.?%s*(%d+)"))
	if lv and lv > 0 then return lv end

	-- BUG-026: Pub105 Treasure Map tier names (used in Davies' Locker rows)
	if str:find("埋蔵品", 1, true) or low:find("trove", 1, true) then
		return 5
	elseif str:find("秘蔵品", 1, true) or low:find("hoard", 1, true) then
		return 4
	elseif str:find("貯蔵品", 1, true) or low:find("cache", 1, true) then
		return 3
	elseif str:find("配給品", 1, true) or low:find("supply", 1, true) then
		return 2
	elseif str:find("へそくり", 1, true) or low:find("stash", 1, true) then
		return 1
	end

	local nestLv = ParseDragonNestSize(str)
	if nestLv then return nestLv end
	return nil
end

function THN.IsEntryTattered(entry)
	if not entry then return false end
	-- BUG-248: Judge undecoded state strictly from item OPL/TID/title (never clear tattered just because locker provided coords!)
	if entry.kind == "sos" then return false end
	if entry.tattered ~= nil then return entry.tattered == true end
	return IsTatteredText(entry.title)
end

function THN.FormatLevelBadge(entry, isEn)
	if not entry then return "" end
	if entry.kind == "nest" then
		local _, jpSize, enSize = ParseDragonNestSize(entry.title)
		if jpSize then
			return "[" .. (isEn and enSize or jpSize) .. "]"
		end
		local lv = tonumber(entry.level) or 0
		if lv > 0 then
			return string.format("[Lv%d]", lv)
		end
		return isEn and "[Nest]" or "[竜]"
	elseif entry.kind == "sos" then
		return "[SOS]"
	end
	local lv = tonumber(entry.level) or 0
	if lv > 0 then
		return string.format("[Lv%d]", lv)
	end
	return "[Lv?]"
end

function THN.FormatDisplayTitle(entry, isEn)
	if not entry then
		return isEn and "Treasure Map" or "宝の地図"
	end
	local raw = tostring(entry.title or "")
	if raw == "" then
		return (entry.kind == "nest" and (isEn and "Dragon's Nest Map" or "竜の巣の地図"))
			or (entry.kind == "sos" and (isEn and "SOS Bottle" or "SOSボトル"))
			or (isEn and "Treasure Map" or "宝の地図")
	end

	local disp = raw
	if entry.kind == "nest" then
		-- Strip official Cliloc typo leading "A" before Japanese characters (e.g. "A極大の竜の巣...")
		if disp:sub(1, 1) == "A" and disp:byte(2) and disp:byte(2) >= 128 then
			disp = disp:sub(2)
		end
		-- Strip redundant leading JP size prefix already shown in left badge column
		local jpPrefixes = { "超巨大の", "超大型の", "極大の", "大型の", "中型の", "小型の", "ひなの", "微小の" }
		for i = 1, #jpPrefixes do
			local pref = jpPrefixes[i]
			if disp:sub(1, #pref) == pref then
				disp = disp:sub(#pref + 1)
				break
			end
		end
		-- Strip redundant EN size prefix if present
		disp = disp:gsub("^[Aa]%s+[Ss]uper%s+[Mm]assive%s+", "")
		disp = disp:gsub("^[Aa]%s+[Ff]ledgling%s+", "")
		disp = disp:gsub("^[Aa]%s+[Ll]esser%s+", "")
		disp = disp:gsub("^[Aa]%s+[Gg]reater%s+", "")
		disp = disp:gsub("^[Aa]%s+[Gg]rand%s+", "")
		disp = disp:gsub("^[Aa]%s+[Mm]assive%s+", "")
	else
		-- Strip redundant trailing "(レベルN)" / "（レベルN）" / "(Level N)" / "[LvN]"
		disp = disp:gsub("%s*%(%s*レベル%s*%d+%s*%)%s*$", "")
		disp = disp:gsub("%s*（%s*レベル%s*%d+%s*）%s*$", "")
		disp = disp:gsub("%s*%(%s*[Ll][Ee][Vv][Ee][Ll]%s*%d+%s*%)%s*$", "")
		disp = disp:gsub("%s*%[%s*[Ll][Vv]%s*%d+%s*%]%s*$", "")
	end

	disp = TrimStr(disp)
	return (disp ~= "") and disp or raw
end

local function ParseFacetFromText(str)
	if not str or str == "" then return nil, false end
	local low = str:lower()
	if str:find("イオドーン", 1, true) or low:find("eodon", 1, true) then
		return 5, true
	elseif str:find("テルマー", 1, true) or low:find("ter mur", 1, true) or low:find("termur", 1, true) then
		return 5, false
	elseif str:find("徳之諸島", 1, true) or str:find("トクノ", 1, true) or low:find("tokuno", 1, true) then
		return 4, false
	elseif str:find("マラス", 1, true) or low:find("malas", 1, true) then
		return 3, false
	elseif str:find("イルシェナー", 1, true) or low:find("ilshenar", 1, true) then
		return 2, false
	elseif str:find("トランメル", 1, true) or low:find("trammel", 1, true) then
		return 1, false
	elseif str:find("フェルッカ", 1, true) or low:find("felucca", 1, true) then
		return 0, false
	end
	return nil, false
end

local function MatchMapKeywords(str)
	if not str or str == "" then return nil end
	if IsExcludedNonMapTitle(str) then return nil end
	local low = str:lower()
	local hasNestWord = (str:find("竜の巣", 1, true) ~= nil)
		or (str:find("ドラゴンの巣", 1, true) ~= nil)
		or (low:find("dragon nest", 1, true) ~= nil)
		or (low:find("dragon's nest", 1, true) ~= nil)
	if hasNestWord then
		-- BUG-006: Require title to actually be a Nest Map/Treasure (never Decryption Cypher, Dragon Egg, etc.)
		if str:find("地図", 1, true) or str:find("示す宝", 1, true) or low:find("map", 1, true) or low:find("treasure", 1, true) then
			return "nest"
		end
	end
	if str:find("宝の地図", 1, true)
		or str:find("埋蔵品", 1, true)
		or str:find("配給品", 1, true)
		or str:find("隠し財宝", 1, true)
		or low:find("treasure map", 1, true)
	then
		return "tmap"
	end
	if str:find("SOS", 1, true)
		or str:find("難破船", 1, true)
		or str:find("メッセージボトル", 1, true)
		or low:find("waterstained sos", 1, true)
		or low:find("message in a bottle", 1, true)
	then
		return "sos"
	end
	return nil
end

function THN.ClassifyMapItemFromProps(objectId, objectType)
	objectId   = tonumber(objectId) or 0
	objectType = tonumber(objectType) or 0
	if objectId <= 0 then return nil end

	-- 1. Ensure ObjectInfo is registered & check graphic type + item name (BUG-576: release temp registrations on all exits)
	local wasObjReg  = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId] ~= nil)
	local wasPropReg = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objectId] ~= nil)
	local function cleanupTemp()
		SafeReleaseTempObjInfo(objectId, wasObjReg)
		SafeReleaseTempItemProps(objectId, wasPropReg)
	end
	local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
	if not objInfo and RegisterWindowData and WindowData and WindowData.ObjectInfo then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
		objInfo = WindowData.ObjectInfo[objectId]
	end
	if objInfo and tonumber(objInfo.objectType) and tonumber(objInfo.objectType) > 0 then
		objectType = tonumber(objInfo.objectType)
	end

	local kind        = THN.MAP_ITEM_TYPES[objectType]
	local hasNestText = false
	local hasTMapMark = (kind == "tmap")
	local title       = ""
	local level       = 0
	local completed   = false
	local tattered    = false
	local facet       = nil
	local isEodon     = false
	local px, py      = nil, nil

	if objInfo and objInfo.name and objInfo.name ~= L"" then
		local objName = CleanPropertyString(objInfo.name)
		if objName ~= "" then
			title = objName
			local kw = MatchMapKeywords(objName)
			if kw == "nest" then
				kind        = "nest"
				hasNestText = true
			elseif kw == "tmap" then
				kind        = "tmap"
				hasTMapMark = true
			elseif kw == "sos" then
				kind = "sos"
			end
			if IsExcludedNonMapTitle(objName) then
				cleanupTemp()
				return nil
			end
			if IsTatteredText(objName) then
				tattered = true
			end
			if objName:find("イオドーン", 1, true) or objName:lower():find("eodon", 1, true) then
				isEodon = true
			end
			local npf, npfEo = ParseFacetFromText(objName)
			if npf ~= nil then
				facet = npf
				if npfEo then isEodon = true end
			end
		end
	end

	-- 2. Query official UOSA ItemPropertiesArray (TIDs + Params + PropertiesList)
	local propsData = nil
	if ItemProperties and ItemProperties.GetObjectPropertiesArray then
		local ok, res = pcall(ItemProperties.GetObjectPropertiesArray, objectId, "TreasureHuntNavi.Classify")
		if ok and type(res) == "table" then
			propsData = res
		end
	end
	if not propsData and WindowData and WindowData.ItemProperties then
		if not WindowData.ItemProperties[objectId] and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
		end
		propsData = WindowData.ItemProperties[objectId]
	end

	local hasFullProps      = false
	local hasDecodedNameTid = false
	if propsData and type(propsData.PropertiesTids) == "table" then
		for i = 1, #propsData.PropertiesTids do
			local tid = tonumber(propsData.PropertiesTids[i])
			if tid then
				hasFullProps = true
				if THN.TatteredMapTids and THN.TatteredMapTids[tid] then
					tattered = true
				end
				if THN.DecodedMapNameTids and THN.DecodedMapNameTids[tid] then
					hasDecodedNameTid = true
				end
				if THN.MapNameTids[tid] then
					if not hasNestText then
						kind = "tmap"
					end
					hasTMapMark = true
					level = THN.MapNameTids[tid]
				elseif tid == THN.TID_COMPLETED then
					completed = true
					if not kind then kind = "tmap" end
				elseif tid == THN.TID_DECODED_BY then
					if not kind then kind = "tmap" end
				elseif THN.FacetTidToId[tid] ~= nil then
					facet = THN.FacetTidToId[tid]
					if THN.EodonTids[tid] then isEodon = true end
				elseif GetStringFromTid then
					local okT, tW = pcall(GetStringFromTid, tid)
					if okT and tW then
						local tStr = CleanPropertyString(tW)
						local tf, tfEo = ParseFacetFromText(tStr)
						if tf ~= nil then
							facet = tf
							if tfEo then isEodon = true end
						end
					end
				end
			end
		end
	end

	-- 2b. Scan PropertiesTidsParams for parameterized facet TIDs (e.g. "#1012000", "#1112178", "#1156262") or facet strings
	local function InspectTidParamValue(val, depth)
		if not val or (depth or 0) > 3 then return end
		if type(val) == "table" then
			for _, subVal in pairs(val) do
				InspectTidParamValue(subVal, (depth or 0) + 1)
			end
			return
		end
		local pStr = CleanPropertyString(val)
		if pStr == "" then return end
		for numStr in pStr:gmatch("#(%d+)") do
			local pTid = tonumber(numStr)
			if pTid then
				if THN.FacetTidToId[pTid] ~= nil then
					facet = THN.FacetTidToId[pTid]
					if THN.EodonTids[pTid] then isEodon = true end
				elseif GetStringFromTid then
					local okP, pw = pcall(GetStringFromTid, pTid)
					if okP and pw then
						local resolved = CleanPropertyString(pw)
						local rf, rfEo = ParseFacetFromText(resolved)
						if rf ~= nil then
							facet = rf
							if rfEo then isEodon = true end
						end
					end
				end
			end
		end
		local pf, pfEo = ParseFacetFromText(pStr)
		if pf ~= nil then
			facet = pf
			if pfEo then isEodon = true end
		end
	end
	if propsData and type(propsData.PropertiesTidsParams) == "table" then
		InspectTidParamValue(propsData.PropertiesTidsParams, 0)
	end

	local propLines = nil
	if propsData and type(propsData.PropertiesList) == "table" and #propsData.PropertiesList > 0 then
		propLines = propsData.PropertiesList
	elseif ItemProperties and ItemProperties.GetObjectProperties then
		local ok, list = pcall(ItemProperties.GetObjectProperties, objectId, nil, "TreasureHuntNavi.ClassifyList")
		if ok and type(list) == "table" and #list > 0 then
			propLines = list
		end
	end

	local completedBy = nil
	local firstPropTitle = ""
	if propLines then
		hasFullProps = true
		local firstLine = CleanPropertyString(propLines[1])
		firstPropTitle = firstLine
		if firstLine ~= "" then
			title = firstLine
			if IsExcludedNonMapTitle(firstLine) then
				cleanupTemp()
				return nil
			end
			local kw1 = MatchMapKeywords(firstLine)
			if kw1 == "nest" then
				kind        = "nest"
				hasNestText = true
			elseif kw1 == "tmap" and not hasNestText then
				kind        = "tmap"
				hasTMapMark = true
			elseif kw1 == "sos" then
				kind = "sos"
			end
		end
		for i = 1, #propLines do
			local line = CleanPropertyString(propLines[i])
			if line ~= "" then
				local low = line:lower()
				-- BUG-006: Reject non-map tools (Decryption Cypher has "チャージ:" / "解読できる")
				if line:find("解読できる", 1, true)
					or line:find("チャージ:", 1, true)
					or line:find("チャージ :", 1, true)
					or low:find("charges:", 1, true)
					or low:find("decryption cypher", 1, true)
				then
					cleanupTemp()
					return nil
				end

				-- CRITICAL: Never match plain "完了" (decoded by is "解読完了"). Extract digger name!
				if line:find("発掘者", 1, true) or line:find("発掘済", 1, true) or low:find("completed by", 1, true) then
					completed = true
					local who = line:match("発掘者%s*[:：]%s*(.+)$") or line:match("[Cc]ompleted%s+by%s+(.+)$")
					if who and who ~= "" then
						completedBy = who
					end
				end

				if IsTatteredText(line) then
					tattered = true
				end
				-- BUG-007: Never treat "ぼろぼろ"/"tattered" as Eodon!
				if line:find("イオドーン", 1, true) or low:find("eodon", 1, true) then
					isEodon = true
				end

				local pf, pfEodon = ParseFacetFromText(line)
				if pf ~= nil then
					facet = pf
					if pfEodon then isEodon = true end
				end

				local plv = ParseMapLevelFromText(line)
				if plv and (level == 0 or i == 1) then
					level = plv
				end

				if not px or not py then
					local cx, cy = THN.ParseCoordsFromString(line, facet or 1)
					if cx and cy then
						px, py = cx, cy
					end
				end
			end
		end
	end

	-- BUG-503: Authoritative decoded name TID (e.g. 1164831) clears tattered when line 1 has no tattered text
	if hasDecodedNameTid and (firstPropTitle == "" or not IsTatteredText(firstPropTitle)) then
		tattered = false
	end

	if not hasNestText and hasTMapMark and kind == "nest" then
		kind = "tmap"
	end
	-- BUG-006: Once full OPL is loaded, require a positive map signal so blank maps/local maps/liquor bottles (2463/5355-5358) are rejected
	if hasFullProps and not hasTMapMark and not hasNestText and kind ~= "sos" then
		cleanupTemp()
		return nil
	end
	if not kind then
		cleanupTemp()
		return nil
	end

	if kind == "mib" then
		kind = "sos"
	end
	if title == "" then
		title = (kind == "nest" and "竜の巣の地図")
			or (kind == "sos" and "SOSボトル")
			or "宝の地図"
	end
	if level == 0 then
		local tlv = ParseMapLevelFromText(title)
		level = tlv or 1
	end

	local rawFacetKnown = (facet ~= nil)
	if isEodon then
		facet = 5
		rawFacetKnown = true
	elseif kind == "nest" and facet == nil and hasFullProps then
		-- Only default Dragon's Nest to Ter Mur (5) after full OPL confirms no other facet
		facet = 5
		rawFacetKnown = true
	end
	if facet == 5 and py and py > 0 and py < 2480 then
		isEodon = true
	end

	cleanupTemp()
	return {
		id                = objectId,
		objectType        = objectType,
		kind              = kind,
		title             = title,
		level             = level,
		facet             = facet,
		rawFacetKnown     = rawFacetKnown,
		x                 = px,
		y                 = py,
		completed         = completed,
		completedBy       = completedBy,
		tattered          = tattered,
		isEodon           = isEodon,
		needsPropsRefresh = (not hasFullProps),
	}
end

THN.PendingLockers = THN.PendingLockers or {}

local function TryApplyPendingLockerToEntry(entry, isNewItem)
	if not entry or (entry.x and entry.y) or entry.completed then
		return false
	end
	if (not THN.PendingLockers or #THN.PendingLockers == 0) and THN.PendingLocker then
		THN.PendingLockers = { THN.PendingLocker }
	end
	if not THN.PendingLockers or #THN.PendingLockers == 0 then
		return false
	end

	for idx = 1, #THN.PendingLockers do
		local pl = THN.PendingLockers[idx]
		if pl and pl.x and pl.y then
			local existedBefore = (pl.knownBeforeIds ~= nil and pl.knownBeforeIds[entry.id] == true)
			if not existedBefore then
				local facetMatch = (pl.facet == nil)
					or (not entry.rawFacetKnown)
					or (pl.facet == entry.facet)
				-- BUG-026: Allow match when OPL has not arrived yet (not rawFacetKnown or needsPropsRefresh)
				local eodonMatch = (pl.facet ~= 5)
					or (not entry.rawFacetKnown)
					or (entry.needsPropsRefresh == true)
					or ((pl.isEodon == true) == (entry.isEodon == true))
				local levelMatch = (not pl.level or pl.level == 0)
					or (entry.needsPropsRefresh == true)
					or (not entry.level or entry.level == 0)
					or (pl.level == entry.level)
				if facetMatch and eodonMatch and levelMatch and THN.IsCoordValidForEntry(entry, pl.x, pl.y, pl.facet) then
					entry.x = pl.x
					entry.y = pl.y
					if pl.facet ~= nil then
						entry.facet         = pl.facet
						entry.rawFacetKnown = true
					end
					if pl.isEodon or (entry.facet == 5 and entry.y and entry.y < 2480) then
						entry.isEodon       = true
						entry.facet         = 5
						entry.rawFacetKnown = true
					end
					-- BUG-248: Do NOT overwrite entry.tattered = false here; locker maps can be withdrawn while still undecoded!
					THN.KnownCoords[entry.id] = {
						x       = entry.x,
						y       = entry.y,
						facet   = entry.facet or 1,
						isEodon = entry.isEodon,
					}
					table.remove(THN.PendingLockers, idx)
					THN.PendingLocker = THN.PendingLockers[1]
					return true
				end
			end
		end
	end
	return false
end

function THN.InspectAndUpsertMapItem(objectId, objectType, allowDismissed)
	objectId = tonumber(objectId) or 0
	if objectId <= 0 then return nil end
	if not allowDismissed and THN.DismissedMapIds and THN.DismissedMapIds[objectId] then
		return nil
	end
	if allowDismissed and THN.DismissedMapIds then
		THN.DismissedMapIds[objectId] = nil
	end

	local info = THN.ClassifyMapItemFromProps(objectId, objectType)
	if not info then return nil end

	-- Restore previously learned coordinates if stored in KnownCoords
	if THN.KnownCoords and THN.KnownCoords[info.id] then
		local kc = THN.KnownCoords[info.id]
		if (not info.x or not info.y) and kc.x and kc.y then
			info.x = kc.x
			info.y = kc.y
		end
		if not info.rawFacetKnown and kc.facet ~= nil then
			info.facet         = kc.facet
			info.rawFacetKnown = true
		end
		if kc.isEodon then
			info.isEodon = true
			info.facet   = 5
		end
	end

	local existing = THN.MapById[info.id]
	if existing then
		if info.objectType and info.objectType > 0 then
			existing.objectType = info.objectType
		end
		existing.kind = info.kind or existing.kind
		if info.title and info.title ~= "" and (not info.needsPropsRefresh or not existing.title or existing.title == "" or existing.title == "宝の地図") then
			existing.title = info.title
		end
		if info.level and info.level > 0 then
			existing.level = info.level
		end
		if info.rawFacetKnown or existing.facet == nil or not existing.rawFacetKnown then
			if info.facet ~= nil then
				existing.facet = info.facet
			end
			if info.rawFacetKnown then
				existing.rawFacetKnown = true
			end
		end
		if info.isEodon then
			existing.isEodon       = true
			existing.facet         = 5
			existing.rawFacetKnown = true
		end
		if info.x and info.y then
			existing.x = info.x
			existing.y = info.y
			THN.KnownCoords[existing.id] = {
				x       = existing.x,
				y       = existing.y,
				facet   = existing.facet,
				isEodon = existing.isEodon,
			}
		end
		if not info.needsPropsRefresh then
			existing.completed   = info.completed
			existing.completedBy = info.completedBy
			existing.tattered    = info.tattered
		end
		existing.needsPropsRefresh = info.needsPropsRefresh
		-- BUG-026: Also apply pending Davies' Locker coords when OPL arrives on an already-registered entry
		if not existing.x or not existing.y then
			TryApplyPendingLockerToEntry(existing, false)
		end
		return existing
	end

	-- Check if a Davies' Locker withdrawal was pending
	if not info.x or not info.y then
		TryApplyPendingLockerToEntry(info, true)
	end

	-- Fallback facet to player's current facet or Trammel (1), matching Onion (NEVER nil / "不明")
	if info.facet == nil then
		local _, _, _, pFacet = THN.GetPlayerPos()
		info.facet = tonumber(pFacet) or 1
	end
	if info.x and info.y then
		THN.KnownCoords[info.id] = {
			x       = info.x,
			y       = info.y,
			facet   = info.facet,
			isEodon = info.isEodon,
		}
	end

	THN.MapEntries[#THN.MapEntries + 1] = info
	THN.MapById[info.id] = info
	if not THN.SelectedMapId or not THN.MapById[THN.SelectedMapId] then
		THN.SelectedMapId = info.id
	end
	return info
end

function THN.QueueMapForCoordQuery(mapId)
	mapId = tonumber(mapId) or 0
	if mapId <= 0 then return end
	THN.AutoQueryMapQueue = THN.AutoQueryMapQueue or {}
	for _, qid in ipairs(THN.AutoQueryMapQueue) do
		if qid == mapId then
			return
		end
	end
	THN.AutoQueryMapQueue[#THN.AutoQueryMapQueue + 1] = mapId
end

local function CollectContainerItemsRecursive(containerId, visited, outIds, pendingState)
	containerId = tonumber(containerId) or 0
	if containerId <= 0 or visited[containerId] then return end
	visited[containerId] = true

	local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[containerId]
	if not cData and RegisterWindowData and WindowData and WindowData.ContainerWindow then
		pcall(RegisterWindowData, WindowData.ContainerWindow.Type, containerId)
		cData = WindowData.ContainerWindow[containerId]
	end
	if not cData or not cData.ContainedItems then
		pendingState.needsFollowUp = true
		return
	end
	if pendingState.bpId and containerId == pendingState.bpId then
		pendingState.bpLoaded = true
	end

	local n = tonumber(cData.numItems) or #cData.ContainedItems
	for i = 1, n do
		local it  = cData.ContainedItems[i]
		local oid = it and tonumber(it.objectId) or 0
		if oid > 0 then
			outIds[#outIds + 1] = oid
			-- Traverse any loaded or open sub-containers recursively
			if (WindowData.ContainerWindow and WindowData.ContainerWindow[oid])
				or (ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[oid])
			then
				CollectContainerItemsRecursive(oid, visited, outIds, pendingState)
			end
		end
	end
end

local function CleanupPrunedMapState(mapId)
	mapId = tonumber(mapId) or 0
	if mapId <= 0 then return end
	if THN.ClearPendingDigChecksForMap then
		THN.ClearPendingDigChecksForMap(mapId)
	end
	if THN.PendingDigMapId == mapId then
		THN.PendingDigMapId  = nil
		THN.PendingDigExpire = 0
	end
	if THN.PendingQueryMapId == mapId then
		THN.PendingQueryMapId = 0
	end
	if THN.LastOpenedMapId == mapId then
		THN.LastOpenedMapId = 0
	end
	if THN.ActiveCourseMapId == mapId then
		THN.ActiveCourseMapId = 0
	end
	if THN.AutoQueryMapQueue then
		for qi = #THN.AutoQueryMapQueue, 1, -1 do
			if THN.AutoQueryMapQueue[qi] == mapId then
				table.remove(THN.AutoQueryMapQueue, qi)
			end
		end
	end
	if THN.PendingGroundDig and THN.PendingGroundDig.mapId == mapId then
		THN.PendingGroundDig = nil
	end
	if THN.StandaloneDigWatch and THN.StandaloneDigWatch.mapId == mapId then
		THN.StandaloneDigWatch = nil
	end
	if THN.PinnedOplMapIds and THN.PinnedOplMapIds[mapId] then
		THN.PinnedOplMapIds[mapId] = nil
		if UnregisterWindowData and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover ~= mapId then
			pcall(UnregisterWindowData, WindowData.ItemProperties.Type, mapId)
		end
	end
	local cmWin = "CourseMapWindow" .. tostring(mapId)
	if DoesWindowNameExist(cmWin) then
		pcall(WindowSetShowing, cmWin, false)
	end
end

function THN.ScanBagsForMaps(silent, autoQueryMissing, pruneMissing)
	local itemIds      = {}
	local visited      = {}
	local seenItem     = {}
	local bpId         = THN.GetPlayerBackpackId()
	local pendingState = { needsFollowUp = false, bpId = bpId, bpLoaded = false }
	local prevMapIds   = {}
	for _, e in ipairs(THN.MapEntries or {}) do
		if e and e.id then prevMapIds[e.id] = true end
	end
	local prevSelectedId = THN.SelectedMapId

	-- 1. Player's Main Backpack (even if closed)
	if bpId > 0 then
		CollectContainerItemsRecursive(bpId, visited, itemIds, pendingState)
	end

	-- 2. [BUG-059] Only open containers inside the player's own backpack hierarchy (never trash barrels, bank, or house chests!)
	if ContainerWindow and ContainerWindow.OpenContainers then
		for cid, _ in pairs(ContainerWindow.OpenContainers) do
			local nCid = tonumber(cid) or 0
			if nCid > 0 then
				local inPlayerBp = (nCid == bpId)
					or (ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(nCid) == true)
					or (DoesPlayerHaveItem and DoesPlayerHaveItem(nCid) == true)
				if inPlayerBp then
					CollectContainerItemsRecursive(nCid, visited, itemIds, pendingState)
				end
			end
		end
	end

	-- 3. Inspect every item directly without pre-filtering by objectType!
	local foundCount = 0
	local addedCount = 0
	for _, oid in ipairs(itemIds) do
		if not seenItem[oid] then
			seenItem[oid] = true
			local wasPresent = (prevMapIds[oid] == true)
			local entry = THN.InspectAndUpsertMapItem(oid, 0, false)
			if entry then
				foundCount = foundCount + 1
				if not wasPresent then
					addedCount = addedCount + 1
				end
				if entry.needsPropsRefresh then
					pendingState.needsFollowUp = true
				end
				if autoQueryMissing and not entry.completed and entry.kind == "nest" and (not entry.x or not entry.y) then
					THN.QueueMapForCoordQuery(entry.id)
				end
			end
		end
	end

	-- 4. [BUG-059] Prune excluded non-map items & discarded / moved-out maps safely
	local draggedId = (DragWindow and DragWindow.CurrentItem and tonumber(DragWindow.CurrentItem.itemId)) or 0
	local removedCount = 0
	local selectedPruned = false
	for i = #THN.MapEntries, 1, -1 do
		local e = THN.MapEntries[i]
		if e then
			local isExcluded = IsExcludedNonMapTitle(e.title)
			local isDragged  = (draggedId > 0 and draggedId == e.id)
			local playerHas  = (DoesPlayerHaveItem and DoesPlayerHaveItem(e.id) == true) or false
			local shouldPrune = false

			if isExcluded then
				shouldPrune = true
			elseif pruneMissing == true and pendingState.bpLoaded == true then
				-- Explicit [袋スキャン]: remove any map no longer carried in backpack hierarchy (keeps KnownCoords for unopened pouches)
				if not seenItem[e.id] and not playerHas and not isDragged then
					shouldPrune = true
				end
			else
				-- Passive / silent scan: only remove confirmed non-carried maps (protects unopened pouches)
				local confirmedNotOwned = (IsValidObject and IsValidObject(e.id) == true) and (DoesPlayerHaveItem and DoesPlayerHaveItem(e.id) == false)
				if confirmedNotOwned and not seenItem[e.id] and not isDragged then
					shouldPrune = true
				end
			end

			if shouldPrune then
				THN.MapById[e.id] = nil
				if isExcluded and THN.KnownCoords then
					THN.KnownCoords[e.id] = nil
				end
				table.remove(THN.MapEntries, i)
				CleanupPrunedMapState(e.id)
				removedCount = removedCount + 1
				if e.id == prevSelectedId then
					selectedPruned = true
				end
			end
		end
	end

	-- Clean up navigation / beacon / runway visuals if selected map was removed or no maps remain
	if selectedPruned or #THN.MapEntries == 0 then
		THN.CandidateIndex = 1
		THN.RunwayPaused   = true
		if THN.HideRunwayGuide then THN.HideRunwayGuide(true) end
		if DoesWindowNameExist(THN.GROUND_FX_WIN) then
			WindowSetShowing(THN.GROUND_FX_WIN, false)
		end
		if THN.ClearWorldMapNavigation then
			pcall(THN.ClearWorldMapNavigation)
		end
		if #THN.MapEntries == 0 and #(THN.GroundMarkers or {}) > 0 then
			THN.ClearGroundMarkers(true)
		end
	end

	-- 5. Schedule follow-up OPL refresh passes (up to 8 retries at 0.25s intervals) until server properties arrive
	if pendingState.needsFollowUp then
		if not THN._FollowUpScanQueued and (THN.PropsRetryCount or 0) < 8 then
			THN._FollowUpScanQueued = true
			THN.PropsRetryCount     = (THN.PropsRetryCount or 0) + 1
			THN.PendingDigChecks[#THN.PendingDigChecks + 1] = {
				itemId       = -2,
				delay        = 0.25,
				autoQuery    = (autoQueryMissing == true),
				pruneMissing = (pruneMissing == true),
			}
		end
	else
		THN.PropsRetryCount = 0
	end

	THN.EnsureValidSelection()
	THN.EnsureValidPage(selectedPruned)
	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()
	THN.RefreshUI()
	THN.RefreshOpenContainers()

	if not silent then
		local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		if isEn then
			THN.NotifyChat(string.format("Scanned backpack & open pouches (%d maps: +%d added / -%d removed).", foundCount, addedCount, removedCount))
		else
			THN.NotifyChat(string.format("開いているバッグ/小袋をスキャンしました（所持 %d枚：+%d件追加 / -%d件削除）。", foundCount, addedCount, removedCount))
		end
	end
	return foundCount, addedCount, removedCount
end

-- Verbatim Onion [袋スキャン] handler: clears dismissed IDs, auto-enables, scans bags, and auto-queries Dragon's Nest coords
function THN.OnScanButtonClicked()
	THN.DismissedMapIds = {}
	THN.PropsRetryCount = 0
	-- BUG-007, BUG-030 & BUG-059: Force C++ OPL reopen only for maps currently carried by the player
	if ItemProperties then
		local reopenedAny = false
		for _, e in ipairs(THN.MapEntries or {}) do
			if e and e.id and (not DoesPlayerHaveItem or DoesPlayerHaveItem(e.id) == true) then
				if ItemProperties.InvalidateObjectPropsCache then
					pcall(ItemProperties.InvalidateObjectPropsCache, e.id, "reopen")
					reopenedAny = true
				elseif ItemProperties.CachedObjectProps then
					ItemProperties.CachedObjectProps[e.id] = nil
				end
			end
		end
		if reopenedAny then
			THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = -1, delay = 0.45 }
		end
	end

	if not THN.Settings.Enabled then
		THN.SetEnabled(true, true)
	end

	local count, added, removed = THN.ScanBagsForMaps(true, true, true)

	-- Immediately trigger the first queued Dragon's Nest coordinate query inside the click event
	if THN.AutoQueryMapQueue and #THN.AutoQueryMapQueue > 0 and UserActionUseItem then
		local cursorBusy = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
		if not cursorBusy then
			while #THN.AutoQueryMapQueue > 0 do
				local nextMapId = table.remove(THN.AutoQueryMapQueue, 1)
				local e = THN.MapById[nextMapId]
				if e and not e.completed and (not e.x or not e.y) then
					THN.LastAutoQueryTime     = THN.Clock or 0
					THN.PendingQueryMapId     = nextMapId
					THN.PendingQueryTime      = THN.Clock or 0
					THN.SuppressCourseMapTime = (THN.Clock or 0) + 4.0
					pcall(UserActionUseItem, nextMapId, false)
					break
				end
			end
		end
	end

	THN.RefreshUI()
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	if isEn then
		THN.NotifyChat(string.format("Scanned backpack & open pouches (%d maps: +%d added / -%d removed).", count or 0, added or 0, removed or 0))
	else
		THN.NotifyChat(string.format("開いているバッグ/小袋をスキャンしました（所持 %d枚：+%d件追加 / -%d件削除）。", count or 0, added or 0, removed or 0))
	end
end

-- CourseMap (Treasure Map Parchment) Opened Hook from Modules/MapManager.lua
function THN.ClosePreviousCourseMap(exceptMapId)
	local prevId = tonumber(THN.ActiveCourseMapId) or 0
	if prevId > 0 and prevId ~= (tonumber(exceptMapId) or 0) then
		local prevWin = "CourseMapWindow" .. tostring(prevId)
		if DoesWindowNameExist(prevWin) then
			pcall(DestroyWindow, prevWin)
		end
	end
	if exceptMapId and tonumber(exceptMapId) and tonumber(exceptMapId) > 0 then
		THN.ActiveCourseMapId = tonumber(exceptMapId)
	end
end

function THN.OnCourseMapOpened(mapId)
	mapId = tonumber(mapId) or 0
	if mapId <= 0 then return end

	local isSuppressed = ((THN.Clock or 0) <= (THN.SuppressCourseMapTime or -999))
	if not isSuppressed then
		THN.LastOpenedMapId = mapId
		THN.ClosePreviousCourseMap(mapId)
	end

	local entry = THN.MapById[mapId]
	if not entry then
		entry = THN.InspectAndUpsertMapItem(mapId, 5356, true)
	end
	-- BUG-248: Opening CourseMapWindow parchment proves the map is decoded on server; clear tattered & schedule OPL title refresh
	if entry and THN.IsEntryTattered(entry) then
		entry.tattered = false
		if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
			pcall(ItemProperties.InvalidateObjectPropsCache, mapId, "reopen")
		end
		THN.PendingDigChecks = THN.PendingDigChecks or {}
		THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = mapId, delay = 0.45 }
	end

	-- BUG-009 #1: Display "#<idx> [Facet]" on parchment header so user never confuses two maps
	local cmTitleLbl = "CourseMapWindow" .. tostring(mapId) .. "TitleLbl"
	if entry and DoesWindowNameExist(cmTitleLbl) then
		local mapIdx = 0
		for idx, e in ipairs(THN.MapEntries) do
			if e.id == entry.id then mapIdx = idx; break end
		end
		local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		local fName = isEn and THN.GetEntryShortFacetName(entry) or THN.GetEntryFacetDisplayName(entry)
		local hdrTxt = (mapIdx > 0) and string.format("#%d [%s]", mapIdx, fName) or string.format("[%s]", fName)
		if Artemis.UI and Artemis.UI.SetText then
			Artemis.UI.SetText(cmTitleLbl, hdrTxt)
		else
			LabelSetText(cmTitleLbl, W(hdrTxt))
		end
	end

	-- Extract pin world coordinates from CourseMapData if exposed by UOSA engine
	local mapPts = WindowData and WindowData.CourseMapData and WindowData.CourseMapData[mapId]
	if entry and mapPts then
		local wx = tonumber(mapPts.worldX or mapPts.x or (mapPts.points and mapPts.points[1] and mapPts.points[1].x))
		local wy = tonumber(mapPts.worldY or mapPts.y or (mapPts.points and mapPts.points[1] and mapPts.points[1].y))
		if wx and wy and wx > 0 and wy > 0 then
			entry.x = math.floor(wx + 0.5)
			entry.y = math.floor(wy + 0.5)
			if entry.facet == 5 and entry.y < 2480 then
				entry.isEodon = true
			end
			THN.KnownCoords[entry.id] = {
				x       = entry.x,
				y       = entry.y,
				facet   = entry.facet,
				isEodon = entry.isEodon,
			}
		end
	end

	-- Hide parchment gump when auto-querying OR when [☐宝の地図も開く] is unchecked and coordinates are known
	if isSuppressed or (THN.Settings.Enabled and not THN.Settings.ShowCourseMap and entry and entry.x and entry.y) then
		local cmWin = "CourseMapWindow" .. tostring(mapId)
		if DoesWindowNameExist(cmWin) then
			WindowSetShowing(cmWin, false)
		elseif DoesWindowNameExist("CourseMapWindow") then
			WindowSetShowing("CourseMapWindow", false)
		end
	elseif entry and not entry.completed and (not entry.x or not entry.y) then
		-- Guide user to set coordinates on World Map via Ctrl+LeftClick or Right-Click (matches Onion)
		THN.SelectedMapId = entry.id
		if THN.OpenWorldMapForFacet then
			THN.OpenWorldMapForFacet(entry.facet, entry)
		end
		local mapIdx = 1
		for idx, e in ipairs(THN.MapEntries) do
			if e.id == entry.id then mapIdx = idx; break end
		end
		THN.NotifyChat(string.format("地図 #%d (%s) を開きました。全体マップ上で宝の場所を Ctrl+左クリック（または右クリック）すると座標を登録できます。", mapIdx, THN.GetEntryFacetDisplayName(entry)))
	end

	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()
	THN.RefreshUI()
	THN.RefreshOpenContainers()
end

-- SOS Coordinate Hook from Bridge/GenericGumpBridge.lua
function THN.OnSOSCoordsParsed(sosId, x, y, facet)
	sosId = tonumber(sosId) or 0
	if sosId <= 0 or not x or not y then return end
	local entry = THN.MapById[sosId] or THN.InspectAndUpsertMapItem(sosId, 5357, true)
	if entry then
		entry.x             = math.floor(tonumber(x) + 0.5)
		entry.y             = math.floor(tonumber(y) + 0.5)
		entry.facet         = tonumber(facet) or entry.facet or 1
		entry.rawFacetKnown = true
		THN.KnownCoords[entry.id] = {
			x       = entry.x,
			y       = entry.y,
			facet   = entry.facet,
			isEodon = entry.isEodon,
		}
		THN.SelectedMapId = entry.id
		THN.SavePersistentData()
		THN.RecomputeRouteCandidates()
		THN.RefreshUI()
		THN.RefreshOpenContainers()
	end
end

-- Davies' Locker GenericGump Parser & Withdrawal Button Tracker
THN.LockerRowsByGump = {}

function THN.OnOtherGumpArrived(gumpId, gumpData)
	if not gumpId or type(gumpData) ~= "table" or type(gumpData.Labels) ~= "table" then return end
	if GumpsParsing and GumpsParsing.IsPassthroughGump and GumpsParsing.IsPassthroughGump(gumpId, gumpData) then
		return
	end

	local allLabels = {}
	for idx, lbl in pairs(gumpData.Labels) do
		if type(lbl) == "table" then
			local txt = ""
			local numTid = tonumber(lbl.tid)
			if numTid and numTid > 0 and GetStringFromTid then
				-- BUG-594: Always use GenericGump.SafeReplaceTokens to prevent C++ unhandled exceptions on nil/malformed tidParms
				local rawW = nil
				if GenericGump and GenericGump.SafeReplaceTokens then
					rawW = GenericGump.SafeReplaceTokens(numTid, lbl.tidParms)
				else
					local okT, baseW = pcall(GetStringFromTid, numTid)
					if okT and type(baseW) == "wstring" and baseW ~= L"" then
						rawW = baseW
					end
				end
				if rawW then
					txt = THN.WToUTF8(rawW)
				end
			elseif lbl.text then
				txt = THN.WToUTF8(lbl.text)
			end
			txt = txt:gsub("<[^>]+>", ""):gsub("^%s+", ""):gsub("%s+$", "")
			if txt ~= "" then
				allLabels[#allLabels + 1] = {
					idx     = idx,
					text    = txt,
					tid     = numTid,
					winName = lbl.windowName,
				}
			end
		end
	end

	local rows = {}
	for _, item in ipairs(allLabels) do
		local lx, ly = THN.ParseCoordsFromString(item.text, 1)
		if lx and ly then
			rows[#rows + 1] = {
				labelIdx = item.idx,
				text     = item.text,
				x        = lx,
				y        = ly,
				winName  = item.winName,
			}
		end
	end
	if #rows > 0 then
		THN.LockerRowsByGump[gumpId] = {
			rows      = rows,
			allLabels = allLabels,
			gumpData  = gumpData,
		}
	end
end

local function GetGumpWidgetLogicalY(winName, scale)
	if not winName or winName == "" then return nil end
	local posWin = string.gsub(winName, "ChildLabel$", "")
	if not DoesWindowNameExist(posWin) then
		posWin = winName
	end
	if not DoesWindowNameExist(posWin) then return nil end
	if WindowGetAnchor then
		local okA, _, _, _, _, ay = pcall(WindowGetAnchor, posWin, 1)
		if okA and tonumber(ay) and tonumber(ay) ~= 0 then
			return tonumber(ay)
		end
	end
	if WindowGetOffsetFromParent then
		local okO, _, oy = pcall(WindowGetOffsetFromParent, posWin)
		if okO and tonumber(oy) and tonumber(oy) ~= 0 then
			return tonumber(oy)
		end
	end
	if WindowGetScreenPosition then
		local okS, _, sy = pcall(WindowGetScreenPosition, posWin)
		if okS and tonumber(sy) then
			local sc = (scale and scale > 0) and scale or 1.0
			return tonumber(sy) / sc
		end
	end
	return nil
end

local function CollectLiveGumpLabels(gumpId, topWin, scale)
	local out = {}
	local byPos = {}

	local function UpsertLabel(winName, txt, tid, preferLive)
		txt = TrimStr(tostring(txt or ""):gsub("<[^>]+>", ""))
		if txt == "" then return end
		local posWin = winName and string.gsub(winName, "ChildLabel$", "") or ""
		local ly = (winName and winName ~= "") and GetGumpWidgetLogicalY(winName, scale) or nil
		if posWin ~= "" and byPos[posWin] then
			local ex = byPos[posWin]
			if preferLive then
				ex.text = txt
			end
			if tid and not ex.tid then ex.tid = tid end
			if ly and not ex.y then ex.y = ly end
			return
		end
		local item = {
			text    = txt,
			tid     = tid,
			winName = (posWin ~= "" and posWin) or winName,
			y       = ly,
		}
		out[#out + 1] = item
		if posWin ~= "" then
			byPos[posWin] = item
		end
	end

	-- 1. Live rendered child widgets first (includes FixDaviesLockerEodonLabels "イオドーン" rewrites & page turns!)
	if topWin and topWin ~= "" and GenericGump and GenericGump.LabelsByWindow and type(GenericGump.LabelsByWindow[topWin]) == "table" then
		for _, tv in ipairs(GenericGump.LabelsByWindow[topWin]) do
			local wn = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			if wn and wn ~= "" then
				local lblWin = DoesWindowNameExist(wn .. "ChildLabel") and (wn .. "ChildLabel") or wn
				if DoesWindowNameExist(lblWin) and LabelGetText then
					local okL, rawW = pcall(LabelGetText, lblWin)
					if okL and rawW then
						UpsertLabel(wn, THN.WToUTF8(rawW), nil, true)
					end
				end
			end
		end
	end

	-- 2. GumpData.Gumps[gumpId].Labels (supplies official Cliloc TIDs & fallback texts)
	local gData = (gumpId and GumpData and GumpData.Gumps) and GumpData.Gumps[gumpId] or nil
	if gData and type(gData.Labels) == "table" then
		for _, lbl in pairs(gData.Labels) do
			if type(lbl) == "table" then
				local txt = ""
				if lbl.tid and tonumber(lbl.tid) and tonumber(lbl.tid) > 0 and GetStringFromTid then
					local okT, rawW = pcall(function()
						return lbl.tidParms and ReplaceTokens(GetStringFromTid(lbl.tid), lbl.tidParms) or GetStringFromTid(lbl.tid)
					end)
					if okT and rawW then txt = THN.WToUTF8(rawW) end
				elseif lbl.text then
					txt = THN.WToUTF8(lbl.text)
				end
				UpsertLabel(lbl.windowName, txt, tonumber(lbl.tid), false)
			end
		end
	end

	-- 3. Fallback to cached LockerRowsByGump[gumpId] if still empty
	if #out == 0 and gumpId and THN.LockerRowsByGump[gumpId] and THN.LockerRowsByGump[gumpId].allLabels then
		for _, lb in ipairs(THN.LockerRowsByGump[gumpId].allLabels) do
			UpsertLabel(lb.winName, lb.text, lb.tid, false)
		end
	end

	return out
end

local function SnapshotKnownMapIds()
	local snap = {}
	if THN.MapById then
		for id, _ in pairs(THN.MapById) do
			snap[id] = true
		end
	end
	if WindowData and WindowData.ContainerWindow then
		local bpId = THN.GetPlayerBackpackId and THN.GetPlayerBackpackId() or 0
		local cIds = {}
		if bpId and bpId > 0 then cIds[bpId] = true end
		if ContainerWindow and ContainerWindow.OpenContainers then
			for cid, _ in pairs(ContainerWindow.OpenContainers) do
				cIds[cid] = true
			end
		end
		for cid, _ in pairs(cIds) do
			local cData = WindowData.ContainerWindow[cid]
			if cData and type(cData.ContainedItems) == "table" then
				for _, item in pairs(cData.ContainedItems) do
					local oid = item and tonumber(item.objectId)
					if oid and oid > 0 then
						snap[oid] = true
					end
				end
			end
		end
	end
	return snap
end

function THN.OnGenericGumpButtonClicked(gumpId, buttonWindowName, topWin)
	if not buttonWindowName or not DoesWindowNameExist(buttonWindowName) then
		return
	end
	if (not topWin or topWin == "") and WindowUtils and WindowUtils.GetTopmostDialog then
		topWin = WindowUtils.GetTopmostDialog(buttonWindowName)
	end
	if (not gumpId or gumpId == 0) and topWin and topWin ~= "" then
		if GenericGump and GenericGump.GumpsList and GenericGump.GumpsList[topWin] then
			gumpId = tonumber(GenericGump.GumpsList[topWin]) or 0
		end
		if (not gumpId or gumpId == 0) and DoesWindowNameExist(topWin) then
			gumpId = WindowGetId(topWin)
		end
	end

	local scale = (InterfaceCore and tonumber(InterfaceCore.scale) and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local btnY = GetGumpWidgetLogicalY(buttonWindowName, scale)
	if not btnY then return end

	local allLabels = CollectLiveGumpLabels(gumpId, topWin, scale)
	if #allLabels == 0 then return end

	-- Find closest sextant coordinate label on the clicked row (logical Y <= 28)
	local bestRow, bestDy = nil, 9999
	for _, lb in ipairs(allLabels) do
		if lb.y then
			local lx, ly = THN.ParseCoordsFromString(lb.text, 1)
			if lx and ly then
				local dy = math.abs(lb.y - btnY)
				if dy < bestDy and dy <= 28 then
					bestDy  = dy
					bestRow = { text = lb.text, x = lx, y = ly, rowY = lb.y }
				end
			end
		end
	end
	if not bestRow then return end

	-- Scan all sibling cells on the same row (logical Y <= 22) for Facet, Eodon, and Pub105 Level
	local rowFacet, rowEodon, rowLevel = nil, false, nil
	for _, lb in ipairs(allLabels) do
		if lb.y and math.abs(lb.y - bestRow.rowY) <= 22 then
			if lb.tid and THN.FacetTidToId[lb.tid] ~= nil then
				rowFacet = THN.FacetTidToId[lb.tid]
				if THN.EodonTids[lb.tid] then rowEodon = true end
			end
			local pf, pfEo = ParseFacetFromText(lb.text)
			if pf ~= nil then
				rowFacet = pf
				if pfEo then rowEodon = true end
			end
			local plv = ParseMapLevelFromText(lb.text)
			if plv then rowLevel = plv end
		end
	end

	local rx, ry = THN.ParseCoordsFromString(bestRow.text, rowFacet or 1)
	if rx and ry then
		bestRow.x, bestRow.y = rx, ry
	end
	if rowFacet == 5 and bestRow.y and bestRow.y < 2480 then
		rowEodon = true
	end

	local entry = {
		x              = bestRow.x,
		y              = bestRow.y,
		facet          = rowFacet,
		isEodon        = rowEodon,
		level          = rowLevel,
		desc           = string.format("%d, %d", bestRow.x, bestRow.y),
		knownBeforeIds = SnapshotKnownMapIds(),
		expireAt       = 20.0,
	}
	THN.PendingLockers = THN.PendingLockers or {}
	THN.PendingLockers[#THN.PendingLockers + 1] = entry
	while #THN.PendingLockers > 8 do
		table.remove(THN.PendingLockers, 1)
	end
	THN.PendingLocker = THN.PendingLockers[1]

	-- Schedule multi-stage follow-up scans (0.45s / 1.20s / 2.40s) to absorb item + OPL arrival latency
	THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = -1, delay = 0.45 }
	THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = -1, delay = 1.20 }
	THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = -1, delay = 2.40 }
	THN.RefreshUI()
end

----------------------------------------------------------------
-- 9. Container Slot Highlight (Used by Modules/ContainerManager.lua)
----------------------------------------------------------------
function THN.RefreshOpenContainers()
	if ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.UpdateContents then
		for cid, _ in pairs(ContainerWindow.OpenContainers) do
			pcall(ContainerWindow.UpdateContents, cid, true)
		end
	end
end

function THN.GetContainerItemStyle(objectId, objectType)
	if not THN.Settings.Enabled or not THN.Settings.SlotHighlight then
		return nil
	end
	objectId = tonumber(objectId) or 0
	if objectId <= 0 then return nil end

	local entry = THN.MapById[objectId]
	if not entry and THN.MAP_ITEM_TYPES[tonumber(objectType) or 0]
		and (not DoesPlayerHaveItem or DoesPlayerHaveItem(objectId) == true)
	then
		entry = THN.InspectAndUpsertMapItem(objectId, objectType)
	end
	if not entry then return nil end

	if entry.completed then
		return {
			state       = "completed",
			badge       = "済",
			borderColor = { r = 135, g = 135, b = 145 },
			bgColor     = { r = 30,  g = 30,  b = 36  },
			tint        = { r = 140, g = 140, b = 145 },
		}
	end

	local px, py, _, pFacet = THN.GetPlayerPos()
	if entry.x and entry.y and entry.facet == pFacet then
		local dist = math.max(math.abs(entry.x - px), math.abs(entry.y - py))
		if dist <= THN.ARRIVAL_DIST then
			return {
				state       = "arrived",
				badge       = "着",
				borderColor = { r = 80,  g = 255, b = 145 },
				bgColor     = { r = 16,  g = 52,  b = 32  },
				tint        = { r = 110, g = 255, b = 155 },
			}
		end
	end

	local badgeStr = (entry.kind == "nest" and "巣")
		or (entry.kind == "sos" and "SOS")
		or (entry.level and entry.level > 0 and ("L" .. tostring(entry.level)))
		or "未"
	return {
		state       = "active",
		badge       = badgeStr,
		borderColor = { r = 255, g = 215, b = 45 },
		bgColor     = { r = 56,  g = 44,  b = 12 },
		tint        = { r = 255, g = 215, b = 40 },
	}
end

----------------------------------------------------------------
-- 10. Dig Execution, Ground Tile Markers & World Map Pin
----------------------------------------------------------------
-- BUG-027: Detect shovel/pickaxe dig tools while excluding Prospector's Tool
function THN.IsDigToolItem(objectId, objectType)
	local oid = tonumber(objectId) or 0
	local ot  = tonumber(objectType) or 0
	local nameStr = ""

	if oid > 0 then
		local needUnreg = false
		if WindowData and WindowData.ObjectInfo and not WindowData.ObjectInfo[oid] and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
			needUnreg = true
		end
		local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
		if oInfo then
			if ot == 0 then
				ot = tonumber(oInfo.objectType) or 0
			end
			if oInfo.name and oInfo.name ~= L"" then
				nameStr = (Artemis and Artemis.S and Artemis.S(oInfo.name)) or WStringToString(oInfo.name) or ""
			end
		end
		if needUnreg and UnregisterWindowData then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
		end

		if nameStr == "" and ItemProperties and ItemProperties.GetObjectProperties then
			local okP, props = pcall(ItemProperties.GetObjectProperties, oid, nil, "THN_DigTool")
			if okP and type(props) == "table" and props[1] then
				nameStr = (Artemis and Artemis.S and Artemis.S(props[1])) or WStringToString(props[1]) or ""
			end
		end
	end

	-- BUG-508: Explicitly exclude Scissors (0x0F9E / 0x0F9F) regardless of name lookup
	if ot == 3998 or ot == 3999 then
		return false
	end

	if nameStr ~= "" then
		local low = string.lower(nameStr)
		if string.find(nameStr, "プロスペクター", 1, true)
			or string.find(low, "prospector", 1, true)
			or string.find(nameStr, "ハサミ", 1, true)
			or string.find(nameStr, "はさみ", 1, true)
			or string.find(low, "scissors", 1, true)
		then
			return false
		end
		if THN.DIG_TOOL_TYPES[ot] then
			return true
		end
		if string.find(nameStr, "ツルハシ", 1, true)
			or string.find(nameStr, "つるはし", 1, true)
			or string.find(nameStr, "シャベル", 1, true)
			or string.find(nameStr, "スコップ", 1, true)
			or string.find(low, "pickaxe", 1, true)
			or string.find(low, "shovel", 1, true)
		then
			return true
		end
		return false
	end

	return (ot > 0 and THN.DIG_TOOL_TYPES[ot] == true)
end

function THN.FindDigToolInBackpack()
	local bpId = THN.GetPlayerBackpackId()

	-- 1. Main backpack
	if bpId > 0 and WindowData and WindowData.ContainerWindow then
		local cData = WindowData.ContainerWindow[bpId]
		if cData and cData.ContainedItems then
			for i = 1, tonumber(cData.numItems) or #cData.ContainedItems do
				local it = cData.ContainedItems[i]
				local oid = it and tonumber(it.objectId) or 0
				if oid > 0 then
					local oInfo = WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
					local ot = (oInfo and tonumber(oInfo.objectType)) or tonumber(it.objectType) or 0
					if THN.IsDigToolItem(oid, ot) then
						return oid
					end
				end
			end
		end

		-- 2. Open sub-containers inside player's backpack hierarchy
		for cid, subData in pairs(WindowData.ContainerWindow) do
			if type(cid) == "number" and cid ~= bpId and type(subData) == "table" and subData.ContainedItems then
				local inBp = (ContainerWindow and ContainerWindow.IsInPlayerBackpackHierarchy
					and ContainerWindow.IsInPlayerBackpackHierarchy(cid)) == true
				if inBp then
					for i = 1, tonumber(subData.numItems) or #subData.ContainedItems do
						local it = subData.ContainedItems[i]
						local oid = it and tonumber(it.objectId) or 0
						if oid > 0 then
							local oInfo = WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
							local ot = (oInfo and tonumber(oInfo.objectType)) or tonumber(it.objectType) or 0
							if THN.IsDigToolItem(oid, ot) then
								return oid
							end
						end
					end
				end
			end
		end
	end

	-- 3. Equipped hands (Paperdoll)
	local playerId = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId) or 0
	if playerId > 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll[playerId] then
		local pd = WindowData.Paperdoll[playerId]
		local nSlots = tonumber(pd.numSlots) or #pd
		for i = 1, nSlots do
			local slot = pd[i]
			local oid = slot and tonumber(slot.slotId) or 0
			if oid > 0 and THN.IsDigToolItem(oid, 0) then
				return oid
			end
		end
	end

	return nil
end

-- BUG-027: Find an eligible treasure/nest map within maxDist tiles when Navi is ON.
-- Returns nil when Navi is OFF, on another facet/subworld, or > maxDist away (never interferes with normal mining).
function THN.GetFieldDigTargetEntry(maxDist)
	if not THN.Settings or not THN.Settings.Enabled then
		return nil, nil
	end
	maxDist = tonumber(maxDist) or 30
	local px, py, _, pFacet = THN.GetPlayerPos()
	if px == 0 and py == 0 then
		return nil, nil
	end
	local pIsEodon = (pFacet == 5 and py < 2480)

	local function checkEntry(entry)
		if not entry or not entry.id or entry.completed then return nil end
		if entry.kind == "sos" then return nil end
		if THN.IsEntryTattered and THN.IsEntryTattered(entry) then return nil end
		local ex, ey = tonumber(entry.x), tonumber(entry.y)
		if not ex or not ey or ex <= 0 or ey <= 0 then return nil end
		local ef = tonumber(entry.facet)
		if ef ~= nil and ef ~= pFacet then return nil end
		if pFacet == 5 then
			local eIsEodon = (THN.IsEodonEntry and THN.IsEodonEntry(entry)) == true
			if eIsEodon ~= pIsEodon then return nil end
		end
		local dist = math.max(math.abs(ex - px), math.abs(ey - py))
		if dist <= maxDist then
			return dist
		end
		return nil
	end

	-- Priority 1: Currently selected map
	local sel = THN.GetSelectedEntry and THN.GetSelectedEntry() or nil
	local selDist = checkEntry(sel)
	if sel and selDist ~= nil then
		return sel, selDist
	end

	-- Priority 2: Nearest eligible map within maxDist (auto-select it)
	local bestEntry, bestDist = nil, nil
	for _, entry in ipairs(THN.MapEntries or {}) do
		local d = checkEntry(entry)
		if d ~= nil and (bestDist == nil or d < bestDist) then
			bestEntry = entry
			bestDist  = d
		end
	end
	if bestEntry then
		THN.SelectedMapId = bestEntry.id
		if DoesWindowNameExist(THN.WIN_NAME) and WindowGetShowing(THN.WIN_NAME) and THN.RefreshUI then
			THN.RefreshUI()
		end
		return bestEntry, bestDist
	end
	return nil, nil
end

-- BUG-027 / BUG-508: Auto-target the map on the 1st tool cursor ONCE, leaving the 2nd ground cursor to the user.
function THN.TryConsumeAutoTargetMap(fromCursorEvent)
	local p = THN.PendingAutoTargetMap
	if not p then return false end
	local now = THN.Clock or 0
	if now >= (p.expireAt or 0) then
		THN.PendingAutoTargetMap = nil
		return false
	end
	local hasCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	if p.waitFresh then
		if fromCursorEvent or not hasCursor then
			p.waitFresh = false
		else
			return false
		end
	end
	if hasCursor then
		local mapId = p.mapId
		THN.PendingAutoTargetMap = nil
		if mapId and mapId > 0 and HandleSingleLeftClkTarget then
			pcall(HandleSingleLeftClkTarget, mapId)
		end
		return true
	end
	return false
end

function THN.ArmAutoTargetMap(mapId, waitForFreshEvent)
	local id = tonumber(mapId) or 0
	if id <= 0 then return end
	local now = THN.Clock or 0
	THN.PendingAutoTargetMap = {
		mapId     = id,
		armedAt   = now,
		expireAt  = now + 2.5,
		waitFresh = (waitForFreshEvent == true),
	}
	if not waitForFreshEvent then
		THN.TryConsumeAutoTargetMap(false)
	end
end

-- BUG-027: Hooked from Core/Boot.lua Interface.ItemUseRequest (hotkey A / bag double-click)
function THN.OnDigToolItemUsed(usedId)
	if not THN.Settings or not THN.Settings.Enabled then return end
	local now = THN.Clock or (Interface and Interface.TimeSinceLogin) or 0
	if now < (THN._SuppressNextToolHookUntil or 0) then return end
	if THN.PendingAutoTargetMap then return end
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then return end
	if not THN.IsDigToolItem(usedId, 0) then return end

	local entry = THN.GetFieldDigTargetEntry(30)
	if not entry then return end

	THN.PendingDigMapId  = entry.id
	THN.PendingDigExpire = 15.0
	THN.ArmAutoTargetMap(entry.id)
	THN.ArmPendingGroundDig((entry.kind == "nest") and "nest" or "treasure", entry.id)
	if THN.ScheduleCompletedOplProbe then
		THN.ScheduleCompletedOplProbe(entry.id, { 3.0, 5.5, 8.5, 12.0, 16.0, 21.0 })
	end

	local mapIdx = 1
	for i, e in ipairs(THN.MapEntries or {}) do
		if e.id == entry.id then mapIdx = i; break end
	end
	THN.NotifyChat(string.format("地図 #%d を自動選択しました — 掘る場所の地面をクリックしてください。", mapIdx))
end

-- BUG-027: Hooked from Modules/Hotbar.lua Hotbar.UseSlot (mouse click on pickaxe/shovel slot)
function THN.TryInterceptHotbarDigSlot(hotbarId, slot)
	if not THN.Settings or not THN.Settings.Enabled then return false end
	if not UserActionGetType or not UserActionGetId or not SystemData or not SystemData.UserAction then
		return false
	end
	local actType = UserActionGetType(hotbarId, slot, 0)
	local preferredToolId = nil
	if actType == SystemData.UserAction.TYPE_USE_ITEM then
		local actId = tonumber((UserActionGetId(hotbarId, slot, 0))) or 0
		if actId <= 0 or not THN.IsDigToolItem(actId, 0) then
			return false
		end
		preferredToolId = actId
	elseif actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
		local objType = tonumber((UserActionGetId(hotbarId, slot, 0))) or 0
		if objType <= 0 or not THN.IsDigToolItem(0, objType) then
			return false
		end
		preferredToolId = THN.FindDigToolInBackpack()
	else
		return false
	end

	local entry = THN.GetFieldDigTargetEntry(30)
	if not entry then
		return false
	end

	THN.ExecuteDigForEntry(entry, preferredToolId)
	return true
end

function THN.RecordGroundMarker(x, y, z, facet, kind, labelText, isCenter, skipSave)
	x     = tonumber(x) or 0
	y     = tonumber(y) or 0
	z     = tonumber(z) or 0
	facet = tonumber(facet) or 1
	local now = THN.Clock or 0
	local exp = now + (THN.GROUND_MARKER_TTL_SEC or 180.0)

	for _, m in ipairs(THN.GroundMarkers) do
		if m.x == x and m.y == y and m.facet == facet then
			m.kind      = kind or m.kind
			m.createdAt = now
			m.expireAt  = exp
			if isCenter or (labelText and labelText ~= "") then
				m.label    = labelText or m.label
				m.isCenter = true
			end
			if not skipSave and THN.NotifySettingsMenuRefresh then
				THN.NotifySettingsMenuRefresh()
			end
			return
		end
	end
	local stepNo = #THN.GroundMarkers + 1
	THN.GroundMarkers[stepNo] = {
		x         = x,
		y         = y,
		z         = z,
		facet     = facet,
		kind      = kind or "treasure",
		step      = stepNo,
		label     = labelText or "",
		isCenter  = (isCenter == true),
		createdAt = now,
		expireAt  = exp,
	}
	while #THN.GroundMarkers > (THN.MAX_SAVED_MARKERS or 270) do
		table.remove(THN.GroundMarkers, 1)
	end
	if not skipSave then
		if THN.NotifySettingsMenuRefresh then
			THN.NotifySettingsMenuRefresh()
		end
	end
end

-- BUG-232: Auto-prune ground dig markers older than 180s (manual ClearGroundMarkers preserved; green target beacon unaffected)
function THN.PruneExpiredGroundMarkers()
	local list = THN.GroundMarkers
	if not list or #list == 0 then return 0 end
	local now = THN.Clock or 0
	local removed = 0
	for i = #list, 1, -1 do
		local m = list[i]
		if m and m.expireAt and now >= m.expireAt then
			table.remove(list, i)
			removed = removed + 1
		end
	end
	if removed > 0 then
		if #list == 0 then
			THN.DigAttemptSeq          = 0
			THN.LastVisibleMarkerCount = 0
			for i = 1, #(THN.OverlayPool or {}) do
				local mWin = THN.OverlayPool[i]
				if mWin and DoesWindowNameExist(mWin) then
					WindowSetShowing(mWin, false)
				end
			end
			if DoesWindowNameExist(THN.OVERLAY_WIN) then
				WindowSetShowing(THN.OVERLAY_WIN, false)
			end
		end
		if not (Interface and Interface.IsShuttingDown) then
			if THN.RefreshUI then pcall(THN.RefreshUI) end
			if THN.NotifySettingsMenuRefresh then THN.NotifySettingsMenuRefresh() end
		end
	end
	return removed
end

-- BUG-040: Unified public API for 9-tile dig ground markers & live SettingsMenu sync
function THN.NotifySettingsMenuRefresh()
	if DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") and Artemis and Artemis.SettingsMenu then
		local fn = Artemis.SettingsMenu.RefreshCurrentCategory or Artemis.SettingsMenu.RefreshUI
		if fn then
			pcall(fn)
		end
	end
end

function THN.GetMarkerEnabled()
	return (THN.Settings and THN.Settings.MarkerEnabled == true) or false
end

function THN.SetMarkerEnabled(val)
	if not THN.Settings then return end
	local on = (val == true)
	THN.Settings.MarkerEnabled = on
	if not on then
		THN.PendingGroundDig       = nil
		THN.LastVisibleMarkerCount = 0
		if DoesWindowNameExist(THN.OVERLAY_WIN) then
			WindowSetShowing(THN.OVERLAY_WIN, false)
		end
		if DoesWindowNameExist(THN.GROUND_FX_WIN) then
			WindowSetShowing(THN.GROUND_FX_WIN, false)
		end
	end
	THN.SaveAllSettings()
	THN.RefreshUI()
	THN.NotifySettingsMenuRefresh()
end

function THN.GetGroundMarkerCount()
	if THN.PruneExpiredGroundMarkers then THN.PruneExpiredGroundMarkers() end
	local total = #(THN.GroundMarkers or {})
	local vis   = (THN.Settings and THN.Settings.MarkerEnabled == true) and (tonumber(THN.LastVisibleMarkerCount) or 0) or 0
	local attempts = 0
	for _, m in ipairs(THN.GroundMarkers or {}) do
		if m.isCenter == true or (m.label ~= nil and m.label ~= "") then
			attempts = attempts + 1
		end
	end
	return total, vis, attempts
end

function THN.ClearGroundMarkers(silent)
	local prevCount = #(THN.GroundMarkers or {})
	THN.GroundMarkers          = {}
	THN.DigAttemptSeq          = 0
	THN.PendingGroundDig       = nil
	THN.StandaloneDigWatch     = nil
	THN.LastVisibleMarkerCount = 0
	for i = 1, #(THN.OverlayPool or {}) do
		local mWin = THN.OverlayPool[i]
		if mWin and DoesWindowNameExist(mWin) then
			WindowSetShowing(mWin, false)
		end
	end
	if DoesWindowNameExist(THN.OVERLAY_WIN) then
		WindowSetShowing(THN.OVERLAY_WIN, false)
	end
	if not (Interface and Interface.IsShuttingDown) then
		THN.RefreshUI()
		THN.NotifySettingsMenuRefresh()
	end
	if not silent and THN.NotifyChat then
		if prevCount > 0 then
			THN.NotifyChat(string.format("発掘(9マス) 地面マーク %d 個をすべて消去しました。", prevCount))
		else
			THN.NotifyChat("消去対象の発掘(9マス) 地面マークはありません。")
		end
	end
end

-- BUG-039: Record 3x3 (9 tiles) isometric dig footprint centered on clicked world tile (cx, cy)
function THN.RecordDigAreaMarkers(cx, cy, z, facet, kind)
	cx    = tonumber(cx) or 0
	cy    = tonumber(cy) or 0
	z     = tonumber(z) or 0
	facet = tonumber(facet) or 1
	if cx <= 0 or cy <= 0 then return end

	THN.DigAttemptSeq = (THN.DigAttemptSeq or 0) + 1
	local centerLbl = (kind == "nest")
		and string.format("巣%d", THN.DigAttemptSeq)
		or string.format("#%d", THN.DigAttemptSeq)

	for dy = -1, 1 do
		for dx = -1, 1 do
			local isCtr = (dx == 0 and dy == 0)
			THN.RecordGroundMarker(cx + dx, cy + dy, z, facet, kind or "treasure", isCtr and centerLbl or "", isCtr, true)
		end
	end
	THN.RefreshUI()
	THN.NotifySettingsMenuRefresh()
end

-- BUG-039 / BUG-040 / BUG-041: Arm 2nd-cursor ground-click capture across all 3 dig paths (independent of Navi Enabled)
function THN.ArmPendingGroundDig(kind, mapId)
	if not THN.Settings or THN.Settings.MarkerEnabled ~= true then
		return
	end
	if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.UpdateCameraAndTileMetrics then
		pcall(Artemis.FieldEffect.UpdateCameraAndTileMetrics, 0.05)
	end
	local now = THN.Clock or 0
	local hasCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	THN.PendingGroundDig = {
		kind            = kind or "treasure",
		mapId           = tonumber(mapId) or THN.PendingDigMapId,
		armedAt         = now,
		expireAt        = now + 20.0,
		sawGroundCursor = (not THN.PendingAutoTargetMap) and hasCursor,
		candidate       = nil,
	}
end

function THN.CommitPendingGroundDig()
	local pg = THN.PendingGroundDig
	if not pg or not pg.candidate then return false end
	local cand = pg.candidate
	THN.PendingGroundDig = nil
	THN.RecordDigAreaMarkers(cand.x, cand.y, cand.z, cand.facet, pg.kind)
	return true
end

function THN.OnDigGroundLButtonUp()
	local pg = THN.PendingGroundDig
	if not pg then return end
	-- Ignore 1st cursor (still waiting to auto-target map)
	if THN.PendingAutoTargetMap then return end
	if pg.candidate then return end

	local now = THN.Clock or 0
	local hasCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	if not (pg.sawGroundCursor or hasCursor) then
		return
	end

	-- Ignore clicks over UI windows (only capture world viewport clicks)
	local overWin = SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name
	if overWin and overWin ~= "" and overWin ~= "Root" and overWin ~= "WorldWindow" and overWin ~= "ResizeWindow" then
		return
	end

	local physX = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)
	local physY = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	if not physX or not physY then return end

	local px, py, pz, pFacet = THN.GetPlayerPos()
	if px == 0 and py == 0 then return end

	local tx, ty = px, py
	if Artemis and Artemis.Camera and Artemis.Camera.ScreenPhysToWorldTile then
		local okT, wx, wy = pcall(Artemis.Camera.ScreenPhysToWorldTile, physX, physY, px, py)
		if okT and wx and wy and wx > 0 and wy > 0 then
			tx, ty = wx, wy
		end
	end

	pg.candidate = {
		x         = tx,
		y         = ty,
		z         = pz,
		facet     = pFacet,
		clickedAt = now,
		commitAt  = now + 0.55,
	}
	-- BUG-044 Layer 2: Lock zoom probe only during actual shovel/pickaxe dig animation (with HWM baseline transfer)
	if Artemis and Artemis.Camera and Artemis.Camera.LockZoomForAnimation then
		pcall(Artemis.Camera.LockZoomForAnimation, 3.2, true)
	end
end

-- BUG-030: Purge remaining pending OPL probes for a map once completed is confirmed
function THN.ClearPendingDigChecksForMap(mapId)
	local id = tonumber(mapId) or 0
	if id <= 0 or not THN.PendingDigChecks then return end
	for i = #THN.PendingDigChecks, 1, -1 do
		local chk = THN.PendingDigChecks[i]
		if chk and chk.itemId == id and chk.verifyCompleted then
			table.remove(THN.PendingDigChecks, i)
		end
	end
end

-- BUG-036 & BUG-037: Unified completion handler (pauses runway/beacon, clears old waypoint, refreshes hover tooltip)
function THN.OnMapCompleted(entry, diggerName)
	if not entry or not entry.id then return end
	entry.completed = true
	if diggerName and diggerName ~= "" then
		entry.completedBy = diggerName
	end
	THN.ClearPendingDigChecksForMap(entry.id)
	if THN.PendingDigMapId == entry.id then
		THN.PendingDigMapId = nil
	end

	-- Pause runway guide & ground beacon until the user explicitly moves on to the next map
	THN.RunwayPaused = true
	if THN.HideRunwayGuide then THN.HideRunwayGuide(true) end
	if DoesWindowNameExist(THN.GROUND_FX_WIN) then
		WindowSetShowing(THN.GROUND_FX_WIN, false)
	end
	if THN.ClearWorldMapNavigation then
		pcall(THN.ClearWorldMapNavigation)
	end
	-- BUG-043: Auto-clear 3x3 dig ground markers upon treasure/nest discovery
	if #(THN.GroundMarkers or {}) > 0 or THN.PendingGroundDig ~= nil then
		THN.ClearGroundMarkers(true)
	end

	THN.AutoAdvanceNextUncompleted()
	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()
	THN.RefreshUI()
	THN.RefreshOpenContainers()
	if Artemis and Artemis.CombatVignetteAndCompass and Artemis.CombatVignetteAndCompass.EvaluateCompassNow then
		pcall(Artemis.CombatVignetteAndCompass.EvaluateCompassNow)
	end

	-- BUG-037: If user is currently hovering this map, refresh its tooltip live
	if WindowData and WindowData.ItemProperties and tonumber(WindowData.ItemProperties.CurrentHover) == entry.id
		and ItemProperties and ItemProperties.UpdateItemPropertiesData
	then
		pcall(ItemProperties.UpdateItemPropertiesData, false)
	end
end

-- BUG-030 & BUG-036: Schedule staged C++ OPL reopen + verify probes (extended to 21s)
function THN.ScheduleCompletedOplProbe(mapId, delays)
	local id = tonumber(mapId) or 0
	if id <= 0 then return end
	local entry = THN.MapById and THN.MapById[id]
	if not entry or entry.completed then return end
	THN.PendingDigChecks = THN.PendingDigChecks or {}
	local list = (type(delays) == "table" and #delays > 0) and delays or { 3.0, 5.5, 8.5, 12.0, 16.0, 21.0 }
	for _, d in ipairs(list) do
		local delayVal = tonumber(d) or 3.0
		local dup = false
		for _, ex in ipairs(THN.PendingDigChecks) do
			if ex.itemId == id and ex.verifyCompleted and math.abs((ex.delay or 0) - delayVal) < 0.30 then
				dup = true
				break
			end
		end
		if not dup then
			THN.PendingDigChecks[#THN.PendingDigChecks + 1] = {
				itemId          = id,
				delay           = delayVal,
				verifyCompleted = true,
				phase           = "reopen",
			}
		end
	end
end

local function ExtractCompletedByName(propsData)
	if type(propsData) ~= "table" or type(propsData.PropertiesList) ~= "table" then return nil end
	for i = 1, #propsData.PropertiesList do
		local w = propsData.PropertiesList[i]
		if w and w ~= L"" then
			local s = THN.WToUTF8(w)
			if s ~= "" then
				local jpName = s:match("発掘者%s*[:：]%s*(.+)$")
				if jpName and TrimStr(jpName) ~= "" then return TrimStr(jpName) end
				local enName = s:match("[Cc]ompleted%s+[Bb]y%s*[:：]?%s*(.+)$")
				if enName and TrimStr(enName) ~= "" then return TrimStr(enName) end
			end
		end
	end
	return nil
end

-- [BUG-050] Pinned OPL registry for nearby uncompleted treasure maps (prevents UnregisterWindowData drop)
THN.PinnedOplMapIds = THN.PinnedOplMapIds or {}

function THN.IsPinnedOplMap(objectId)
	local id = tonumber(objectId) or 0
	return id > 0 and THN.PinnedOplMapIds and THN.PinnedOplMapIds[id] == true
end

function THN.SyncPinnedOplMaps(wantSet)
	THN.PinnedOplMapIds = THN.PinnedOplMapIds or {}
	if not WindowData or not WindowData.ItemProperties then return end
	-- Unpin maps no longer in range / completed / dropped
	for id, _ in pairs(THN.PinnedOplMapIds) do
		if not wantSet or not wantSet[id] then
			THN.PinnedOplMapIds[id] = nil
			if UnregisterWindowData and WindowData.ItemProperties.CurrentHover ~= id then
				pcall(UnregisterWindowData, WindowData.ItemProperties.Type, id)
			end
		end
	end
	-- Pin newly in-range uncompleted maps
	if wantSet then
		for id, _ in pairs(wantSet) do
			if not THN.PinnedOplMapIds[id] then
				THN.PinnedOplMapIds[id] = true
				if RegisterWindowData and not WindowData.ItemProperties[id] then
					pcall(RegisterWindowData, WindowData.ItemProperties.Type, id)
				end
			end
		end
	end
end

-- [BUG-050] Non-OPL 3-layer fallback when Treasure Sand, world treasure chest, or opened ground chest is observed
local TREASURE_OBJ_KEYWORDS = {
	"treasure chest", "treasure sand", "stash", "supply", "cache", "hoard", "trove",
	"dragon's nest", "dragon nest", "creature bones",
	"宝箱", "宝の箱", "配給品", "貯蔵品", "秘蔵品", "埋蔵品", "へそくり", "竜の巣", "ドラゴンの巣", "クリーチャーの骨",
}

local function MatchesTreasureObjectText(wstr)
	if not wstr or wstr == L"" then return false end
	local s = THN.WToUTF8(wstr)
	if s == "" then return false end
	local low = s:lower()
	for i = 1, #TREASURE_OBJ_KEYWORDS do
		local kw = TREASURE_OBJ_KEYWORDS[i]
		if s:find(kw, 1, true) or low:find(kw, 1, true) then
			return true
		end
	end
	return false
end

function THN.FindNearestUncompletedMap(maxDist)
	local px, py, _, pFacet = THN.GetPlayerPos()
	local pIsEodon = (pFacet == 5 and py > 0 and py < 2480)
	local bestEntry, bestDist = nil, (maxDist or 16) + 1
	for _, e in ipairs(THN.MapEntries or {}) do
		if e and not e.completed and e.x and e.y and e.facet == pFacet
			and (pFacet ~= 5 or THN.IsEodonEntry(e) == pIsEodon)
			and (not DoesPlayerHaveItem or DoesPlayerHaveItem(e.id) == true)
		then
			local d = math.max(math.abs(e.x - px), math.abs(e.y - py))
			if d <= (maxDist or 16) and d < bestDist then
				bestDist = d
				bestEntry = e
			end
		end
	end
	return bestEntry, bestDist
end

function THN.OnNearbyTreasureObjectObserved(objId, source, nameW, propsData)
	local id = tonumber(objId) or 0
	if id <= 0 then return end
	if THN.MapById and THN.MapById[id] then return end
	if DoesPlayerHaveItem and DoesPlayerHaveItem(id) == true then return end

	local now = THN.Clock or 0
	local recentDig = (now - (THN._LastDigActionAt or -9999)) <= 180.0
	local nearEntry = THN.FindNearestUncompletedMap(16)
	local hasActiveDigMarkers = (#(THN.GroundMarkers or {}) > 0) or (THN.PendingGroundDig ~= nil) or (THN.StandaloneDigWatch ~= nil)
	if not nearEntry and not (recentDig and hasActiveDigMarkers) then
		return
	end

	-- Verify object matches Treasure Sand, treasure chest keywords, or opened chest container right after dig
	local matched = (source == "treasure_sand")
	if not matched and source == "container_opened" then
		matched = (nearEntry ~= nil) or recentDig
	end
	if not matched and nameW and MatchesTreasureObjectText(nameW) then
		matched = true
	end
	if not matched and type(propsData) == "table" and type(propsData.PropertiesList) == "table" then
		for i = 1, math.min(4, #propsData.PropertiesList) do
			if MatchesTreasureObjectText(propsData.PropertiesList[i]) then
				matched = true
				break
			end
		end
	end
	if not matched then return end

	-- Throttle per objectId to avoid repeated work
	THN._ObservedTreasureObjAt = THN._ObservedTreasureObjAt or {}
	if (now - (THN._ObservedTreasureObjAt[id] or -999)) < 1.5 then
		return
	end
	THN._ObservedTreasureObjAt[id] = now

	-- Immediately clear 3x3 dig ground markers & pause runway/beacon
	if #(THN.GroundMarkers or {}) > 0 or THN.PendingGroundDig ~= nil then
		THN.ClearGroundMarkers(true)
	end
	THN.RunwayPaused = true
	if THN.HideRunwayGuide then
		THN.HideRunwayGuide(true)
	end
	if DoesWindowNameExist(THN.GROUND_FX_WIN) then
		WindowSetShowing(THN.GROUND_FX_WIN, false)
	end

	-- Schedule OPL verification for nearby uncompleted map; if Treasure Sand / chest opened right after dig, mark completed directly
	if nearEntry and not nearEntry.completed then
		if (source == "treasure_sand" and recentDig) or source == "container_opened" then
			THN.OnMapCompleted(nearEntry, nil)
		else
			THN.ScheduleCompletedOplProbe(nearEntry.id, { 0.05, 1.0, 2.5 })
		end
	elseif THN.StandaloneDigWatch then
		THN.StandaloneDigWatch = nil
	end
end

-- BUG-030, BUG-037 & BUG-050: Immediate sync when live OPL arrives (supports Navi ON + Standalone Navi OFF)
function THN.OnLiveObjectPropsObserved(objectId, propsData)
	local id = tonumber(objectId) or 0
	if id <= 0 or type(propsData) ~= "table" then return end
	local entry = THN.MapById and THN.MapById[id]
	local isStandalone = (THN.StandaloneDigWatch and THN.StandaloneDigWatch.mapId == id)
	if not entry and not isStandalone then return end

	-- BUG-248 / BUG-503: Immediately flip undecoded -> decoded & update title when live OPL arrives without tattered TID/text
	if entry and entry.kind ~= "sos" and (entry.tattered == true or IsTatteredText(entry.title)) then
		local hasValidOpl       = false
		local stillTattered     = false
		local hasDecodedNameTid = false
		local firstLineTitle    = nil
		if type(propsData.PropertiesTids) == "table" and #propsData.PropertiesTids > 0 then
			hasValidOpl = true
			for i = 1, #propsData.PropertiesTids do
				local tid = tonumber(propsData.PropertiesTids[i])
				if tid then
					if THN.TatteredMapTids and THN.TatteredMapTids[tid] ~= nil then
						stillTattered = true
					end
					if THN.DecodedMapNameTids and THN.DecodedMapNameTids[tid] ~= nil then
						hasDecodedNameTid = true
					end
				end
			end
		end
		if type(propsData.PropertiesList) == "table" and #propsData.PropertiesList > 0 then
			hasValidOpl = true
			for i = 1, #propsData.PropertiesList do
				local w = propsData.PropertiesList[i]
				if w and w ~= L"" then
					local s = TrimStr(THN.WToUTF8(w))
					if s ~= "" then
						if not firstLineTitle then
							firstLineTitle = s
						end
						if IsTatteredText(s) then
							stillTattered = true
						end
					end
				end
			end
		end
		if hasDecodedNameTid and (not firstLineTitle or not IsTatteredText(firstLineTitle)) then
			stillTattered = false
		end
		if hasValidOpl and not stillTattered then
			entry.tattered = false
			if firstLineTitle and firstLineTitle ~= "" and not IsTatteredText(firstLineTitle) then
				entry.title = firstLineTitle
			end
			THN.SavePersistentData()
			THN.RefreshUI()
			THN.RefreshOpenContainers()
		end
	end

	local foundCompleted = false
	if type(propsData.PropertiesTids) == "table" then
		for i = 1, #propsData.PropertiesTids do
			if tonumber(propsData.PropertiesTids[i]) == 1041507 then
				foundCompleted = true
				break
			end
		end
	end
	if not foundCompleted and type(propsData.PropertiesList) == "table" then
		for i = 1, #propsData.PropertiesList do
			local w = propsData.PropertiesList[i]
			if w and w ~= L"" then
				local s = THN.WToUTF8(w)
				if s ~= "" then
					local low = s:lower()
					if s:find("発掘者", 1, true) or low:find("completed by", 1, true) then
						foundCompleted = true
						break
					end
				end
			end
		end
	end
	if not foundCompleted then return end

	-- Unpin completed map from OPL pin registry
	if THN.PinnedOplMapIds and THN.PinnedOplMapIds[id] then
		THN.PinnedOplMapIds[id] = nil
	end

	if isStandalone then
		THN.StandaloneDigWatch = nil
		if #(THN.GroundMarkers or {}) > 0 or THN.PendingGroundDig ~= nil then
			THN.ClearGroundMarkers(true)
		end
	end

	if not entry then return end

	local digger = ExtractCompletedByName(propsData)
	if entry.completed then
		if digger and digger ~= "" and entry.completedBy ~= digger then
			entry.completedBy = digger
			THN.SavePersistentData()
		end
		return
	end

	THN.OnMapCompleted(entry, digger)
end

function THN.ExecuteDigForEntry(entry, preferredToolId)
	if not entry or not entry.id then return end
	local px, py, pz, pFacet = THN.GetPlayerPos()

	if entry.kind == "sos" then
		local toolId = THN.FindDigToolInBackpack()
		THN.PendingDigMapId  = entry.id
		THN.PendingDigExpire = 15.0
		THN.RecordGroundMarker(px, py, pz, pFacet, "sos", string.format("釣%d", #THN.GroundMarkers + 1))
		if UserActionUseItem then
			pcall(UserActionUseItem, entry.id, false)
		end
		return
	end

	-- BUG-027 / BUG-508: Resolve a real shovel/pickaxe first, launch Dragon's Nest directly via tool+auto-target,
	-- and guard normal Treasure Maps with strict TID/keyword match (fallbackCode=nil) + 0.8s no-cursor safety fallback.
	local prefId = preferredToolId and tonumber(preferredToolId) or 0
	if prefId > 0 and not THN.IsDigToolItem(prefId, 0) then
		prefId = 0
	end
	local resolvedToolId = (prefId > 0 and prefId) or THN.FindDigToolInBackpack()

	THN.PendingDigFallback = nil
	THN.PendingDigMapId    = entry.id
	THN.PendingDigExpire   = 15.0
	local mKind = (entry.kind == "nest") and "nest" or "treasure"
	-- BUG-039: Record 3x3 markers on actual 2nd-cursor ground click (not prematurely at player feet)
	THN.ArmPendingGroundDig(mKind, entry.id)
	THN.ScheduleCompletedOplProbe(entry.id, { 3.0, 5.5, 8.5, 12.0, 16.0, 21.0 })

	local mapIdx = 1
	for i, e in ipairs(THN.MapEntries) do
		if e.id == entry.id then mapIdx = i; break end
	end

	local function notifyNoDigTool()
		THN.PendingDigFallback = nil
		THN.PendingGroundDig   = nil
		THN.PendingDigMapId    = nil
		THN.PendingDigExpire   = 0
		THN.NotifyChat("バックパックまたは装備に掘りツール（シャベル／ツルハシ）が見つかりません。")
		THN.RefreshUI()
	end

	local function notifyDigStarted()
		if entry.x and entry.y and entry.facet == pFacet then
			local dx = entry.x - px
			local dy = entry.y - py
			local dist = math.max(math.abs(dx), math.abs(dy))
			if dist > THN.DIG_RANGE_DIST and dist < 9000 then
				local sexStr = THN.FormatSextantShort(entry.x, entry.y, entry.facet)
				THN.NotifyChat(string.format("地図 #%d の発掘を開始しました（※目標 (%s) まであと %dマス [%s] あります！4マス以内まで近づいて緑マークの地面をクリックしてください）。", mapIdx, sexStr, dist, THN.GetDirectionString(dx, dy)))
			else
				THN.NotifyChat(string.format("地図 #%d を選択しました！出たカーソルで画面上の緑マークの地面をクリックしてください！", mapIdx))
			end
		else
			THN.NotifyChat(string.format("地図 #%d の発掘カーソルを起動しました。地面をクリックしてください！", mapIdx))
		end
	end

	local function useDigToolDirectly(toolId)
		local tid = (toolId and tonumber(toolId) and tonumber(toolId) > 0 and tonumber(toolId))
			or THN.FindDigToolInBackpack()
		if tid and UserActionUseItem then
			local cursorAlreadyOpen = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) == true
			THN._SuppressNextToolHookUntil = (THN.Clock or 0) + 0.5
			THN.ArmAutoTargetMap(entry.id, cursorAlreadyOpen)
			pcall(UserActionUseItem, tid, false)
			return true
		end
		return false
	end

	local fallbackAttempted = false
	local function fallbackToolDig()
		if fallbackAttempted then return end
		fallbackAttempted = true
		THN.PendingDigFallback = nil
		if useDigToolDirectly(resolvedToolId) then
			return
		end
		notifyNoDigTool()
	end

	-- Dragon's Nest ("nest"): prioritize direct tool use + auto-target map for instant, reliable ground cursor
	if entry.kind == "nest" then
		if resolvedToolId and useDigToolDirectly(resolvedToolId) then
			notifyDigStarted()
			THN.RefreshUI()
			return
		end
		if ContextMenu and ContextMenu.RequestContextActionByTid then
			pcall(
				ContextMenu.RequestContextActionByTid,
				entry.id,
				{ [3006148] = true },
				{ "財宝を掘", "宝を掘", "掘る", "dig for treasure", "dig up treasure" }, -- loc-skip:opl-match
				nil,
				notifyNoDigTool,
				{
					onMatched = function()
						notifyDigStarted()
					end,
				}
			)
			THN.RefreshUI()
			return
		end
		notifyNoDigTool()
		return
	end

	-- Normal Treasure Maps: request server ContextMenu without blind fallbackCode=305 + 0.8s safety fallback
	if ContextMenu and ContextMenu.RequestContextActionByTid then
		local notified = false
		pcall(
			ContextMenu.RequestContextActionByTid,
			entry.id,
			{ [3006148] = true },
			{ "財宝を掘", "宝を掘", "掘る", "dig for treasure", "dig up treasure" }, -- loc-skip:opl-match
			nil,
			fallbackToolDig,
			{
				onMatched = function()
					if not notified then
						notified = true
						notifyDigStarted()
					end
					local alreadyHasCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) == true
					if not alreadyHasCursor then
						THN.PendingDigFallback = {
							mapId     = entry.id,
							triggerAt = (THN.Clock or 0) + 0.8,
							run       = fallbackToolDig,
						}
					end
				end,
			}
		)
		if resolvedToolId then
			notified = true
			notifyDigStarted()
		end
	else
		if not useDigToolDirectly(resolvedToolId) then
			notifyNoDigTool()
			return
		end
		notifyDigStarted()
	end
	THN.RefreshUI()
end

function THN.OnDigButtonClicked()
	if not THN.Settings.Enabled then
		THN.SetEnabled(true)
		return
	end
	local sel = THN.GetSelectedEntry()
	if not sel then
		THN.OnScanButtonClicked()
		return
	end
	if not sel.x or not sel.y then
		if sel.kind == "nest" and UserActionUseItem then
			THN.PendingQueryMapId     = sel.id
			THN.PendingQueryTime      = THN.Clock or 0
			THN.OpenMainMapAfterQuery = sel.id
			THN.SuppressCourseMapTime = (THN.Clock or 0) + 4.0
			pcall(UserActionUseItem, sel.id, false)
		else
			if THN.OpenWorldMapForFacet then
				THN.OpenWorldMapForFacet(sel.facet, sel)
			end
			if UserActionUseItem then
				pcall(UserActionUseItem, sel.id, false)
			end
		end
		return
	end
	THN.ExecuteDigForEntry(sel)
end

-- BUG-503: Deduplicated OPL re-fetch scheduler after decoding maps (nest / direct dblclick)
local function QueueDecodeOplCheck(itemId, delaySec)
	local id = tonumber(itemId) or 0
	if id <= 0 then return end
	THN.PendingDigChecks = THN.PendingDigChecks or {}
	local d = tonumber(delaySec) or 0.65
	for i = 1, #THN.PendingDigChecks do
		local c = THN.PendingDigChecks[i]
		if c and c.itemId == id and not c.verifyCompleted and math.abs((tonumber(c.delay) or 0) - d) < 0.25 then
			return
		end
	end
	THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = id, delay = d }
end

-- Parses overhead / system coordinate messages (e.g. "* 座標はおよそ 14S 9E と記録した *")
function THN.HandleRecordedCoordText(txtW, explicitSourceId)
	if not txtW then return false end
	local txt = THN.WToUTF8(txtW)
	if txt == "" then return false end
	local low = txt:lower()

	if not (txt:find("座標はおよそ", 1, true)
		or txt:find("と記録した", 1, true)
		or low:find("location is roughly", 1, true)
		or low:find("approximate coordinates", 1, true))
	then
		return false
	end

	-- BUG-006: Deduplicate identical coordinate message within 0.5s (TEXT_ARRIVED + OverheadText double-fire)
	local nowClk = THN.Clock or 0
	if THN._LastCoordMsgText == txt and (nowClk - (THN._LastCoordMsgClock or -999)) < 0.50 then
		return false
	end
	THN._LastCoordMsgText  = txt
	THN._LastCoordMsgClock = nowClk

	local targetEntry = nil
	local srcId = tonumber(explicitSourceId) or (SystemData and tonumber(SystemData.TextSourceID)) or 0
	if srcId > 0 and THN.MapById[srcId] then
		targetEntry = THN.MapById[srcId]
	end
	if not targetEntry and (THN.PendingQueryMapId or 0) > 0 and ((THN.Clock or 0) - (THN.PendingQueryTime or -999)) <= 8.0 then
		targetEntry = THN.MapById[THN.PendingQueryMapId]
	end
	if not targetEntry and (THN.LastUsedMapId or 0) > 0 and ((THN.Clock or 0) - (THN.LastUsedMapTime or -999)) <= 8.0 then
		local um = THN.MapById[THN.LastUsedMapId]
		if um and um.kind == "nest" and not um.completed then
			targetEntry = um
		end
	end
	if not targetEntry and (THN.LastOpenedMapId or 0) > 0 then
		local lm = THN.MapById[THN.LastOpenedMapId]
		if lm and lm.kind == "nest" and not lm.completed then
			targetEntry = lm
		end
	end
	if not targetEntry then
		local sel = THN.GetSelectedEntry()
		if sel and sel.kind == "nest" and not sel.completed and ((not sel.x or not sel.y) or THN.IsEntryTattered(sel)) then
			targetEntry = sel
		end
	end
	if not targetEntry then
		return false
	end

	local useFacet = targetEntry.facet or ((targetEntry.kind == "nest") and 5 or 1)
	local nx, ny = THN.ParseCoordsFromString(txt, useFacet)
	if not nx or not ny then
		return false
	end
	if not THN.IsCoordValidForEntry(targetEntry, nx, ny, useFacet) then
		return false
	end

	targetEntry.x             = nx
	targetEntry.y             = ny
	targetEntry.facet         = useFacet
	targetEntry.rawFacetKnown = true
	-- BUG-503: Recorded-coordinate message proves Dragon's Nest map is decoded; clear tattered & refresh OPL title
	targetEntry.tattered      = false
	if targetEntry.facet == 5 and ny < 2480 then
		targetEntry.isEodon = true
	end
	if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
		pcall(ItemProperties.InvalidateObjectPropsCache, targetEntry.id, "reopen")
	end
	QueueDecodeOplCheck(targetEntry.id, 0.55)
	THN.KnownCoords = THN.KnownCoords or {}
	THN.KnownCoords[targetEntry.id] = {
		x       = nx,
		y       = ny,
		facet   = targetEntry.facet,
		isEodon = targetEntry.isEodon,
	}
	if THN.PendingQueryMapId == targetEntry.id then
		THN.PendingQueryMapId = 0
	end

	local openAfter = (THN.OpenMainMapAfterQuery == targetEntry.id)
	if openAfter then
		THN.OpenMainMapAfterQuery = 0
	end

	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()
	if openAfter and THN.ShowOnMainMapWindow then
		THN.ShowOnMainMapWindow(targetEntry, THN.GetActiveCandidate())
	end
	THN.RefreshUI()
	THN.RefreshOpenContainers()
	return true
end

-- BUG-043: Lightweight OPL completion check (TID 1041507 / "発掘者" / "completed by") without mutating MapEntries
function THN.HasCompletedOplOnItem(itemId)
	local id = tonumber(itemId) or 0
	if id <= 0 then return false end
	local ip = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[id]
	if not ip then return false end
	if type(ip.PropertiesTids) == "table" then
		for _, tid in ipairs(ip.PropertiesTids) do
			if tonumber(tid) == 1041507 then
				return true
			end
		end
	end
	if type(ip.PropertiesList) == "table" then
		for _, wLine in ipairs(ip.PropertiesList) do
			local line = THN.WToUTF8(wLine)
			if line ~= "" then
				local lowLine = line:lower()
				if line:find("発掘者", 1, true) or lowLine:find("completed by", 1, true) then
					return true
				end
			end
		end
	end
	return false
end

-- BUG-043: Resolve candidate treasure map serial for standalone / Navi-OFF dig monitoring
local function ResolveDigPromptMapId(selE)
	local candidates = {
		THN.PendingDigMapId,
		ContextMenu and ContextMenu.objectId,
		WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover,
		selE and selE.id,
	}
	for _, rawId in ipairs(candidates) do
		local id = tonumber(rawId) or 0
		if id > 0 then
			if THN.MapById and THN.MapById[id] then
				return id
			end
			local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
			local ot = oInfo and tonumber(oInfo.objectType) or 0
			if ot == 5355 or ot == 5356 then
				return id
			end
		end
	end
	return (selE and tonumber(selE.id)) or (tonumber(THN.PendingDigMapId) or 0)
end

-- BUG-043: Unified dig prompt / empty-dig / discovery text handler (called from OnTextArrived & OverheadText hook)
function THN.HandleDigDiscoveryText(txtW, srcId, tid, channelId)
	if not txtW then return end
	local ch = tonumber(channelId) or 0
	-- Ignore player chat channels (Party=4, Guild=9, Alliance=10, Custom=11) to prevent false clears
	if ch == 4 or ch == 9 or ch == 10 or ch == 11 then
		return
	end
	local txt = THN.WToUTF8(txtW)
	if txt == "" then return end
	local low = txt:lower()
	local nTid = tonumber(tid) or 0

	-- Deduplicate identical text arriving via both TEXT_ARRIVED and OverheadText within 0.5s
	local now = THN.Clock or 0
	local dedupKey = tostring(nTid) .. "|" .. txt
	if THN._LastDigTextKey == dedupKey and (now - (THN._LastDigTextTime or -999)) < 0.5 then
		return
	end
	THN._LastDigTextKey  = dedupKey
	THN._LastDigTextTime = now

	-- 1B. BUG-039 / BUG-043 / BUG-050 / BUG-508: Direct map right-click / shovel prompt arms 3x3 ground-click capture & OPL watch
	if nTid == 503033
		or txt:find("どこを掘り返しますか", 1, true)
		or txt:find("どこを掘りますか", 1, true)
		or low:find("where do you wish to dig", 1, true)
	then
		THN.PendingDigFallback = nil
		THN._LastDigActionAt = now
		local selE  = THN.GetSelectedEntry and THN.GetSelectedEntry() or nil
		local mapId = ResolveDigPromptMapId(selE)
		THN.ArmPendingGroundDig((selE and selE.kind == "nest") and "nest" or "treasure", mapId)
		if mapId and mapId > 0 then
			local regEntry = THN.MapById and THN.MapById[mapId]
			if regEntry then
				if not regEntry.completed then
					THN.ScheduleCompletedOplProbe(mapId, { 3.0, 5.5, 8.5, 12.0, 16.0, 21.0 })
				end
			elseif not THN.HasCompletedOplOnItem(mapId) then
				-- Standalone Navi-OFF watch for silent treasure chest OPL completion (TID 1041507)
				THN.StandaloneDigWatch = {
					mapId       = mapId,
					expireAt    = now + 25.0,
					nextProbeAt = now + 3.0,
					phase       = "reopen",
				}
			end
		end
	end

	-- Cancel pending 3x3 candidate if server rejected the target tile (too far / LOS / invalid / already digging)
	if THN.PendingGroundDig and THN.PendingGroundDig.candidate then
		if nTid == 503034 or nTid == 503036 or nTid == 503037 or nTid == 503038 or nTid == 503039 or nTid == 503029
			or txt:find("遠すぎ", 1, true)
			or txt:find("視界が遮", 1, true)
			or txt:find("掘ることができません", 1, true)
			or txt:find("そこは掘れ", 1, true)
			or txt:find("掘れません", 1, true)
			or txt:find("すでに掘って", 1, true)
			or low:find("too far", 1, true)
			or low:find("cannot be seen", 1, true)
			or low:find("cannot dig", 1, true)
			or low:find("already digging", 1, true)
		then
			THN.PendingGroundDig = nil
		end
	end

	-- 2. Strict classification: AlreadyDug / EmptyDig / Failure-Interruption / Real Discovery (BUG-007, BUG-036, BUG-039, BUG-043, BUG-050)
	local isAlreadyDug = (nTid == 503020 or nTid == 503028 or nTid == 503014)
		or txt:find("すでに財宝を掘り出", 1, true)
		or txt:find("すでに見つかっています", 1, true)
		or low:find("already been dug", 1, true)
		or low:find("already been found", 1, true)

	local isDigEmpty = (nTid == 503032 or nTid == 503035)
		or txt:find("出来なかった", 1, true)
		or txt:find("できなかった", 1, true)
		or txt:find("見つけることは出来なかった", 1, true)
		or txt:find("見つけることはできなかった", 1, true)
		or txt:find("ここにはなかった", 1, true)
		or txt:find("見つかりませんでした", 1, true)
		or low:find("fail to find", 1, true)
		or low:find("dig and dig", 1, true)

	if isDigEmpty and THN.PendingGroundDig and THN.PendingGroundDig.candidate then
		THN.CommitPendingGroundDig()
	end

	local isDigFailure = (not isAlreadyDug) and (
		isDigEmpty
		or nTid == 503021 -- Found location but chest not yet dug up
		or nTid == 503022 or nTid == 503026 or nTid == 503027 -- Obstructed
		or nTid == 503023 or nTid == 503024 or nTid == 503030 -- Interrupted / stopped
		or nTid == 503025 -- Chest vanished, dig again (prevents false hit on "掘り出し")
		or nTid == 503016 -- Only original decoder can dig (prevents false hit on "掘り起こ")
		or txt:find("邪魔", 1, true)
		or txt:find("中止", 1, true)
		or txt:find("中断", 1, true)
		or txt:find("再度掘り出", 1, true)
		or txt:find("消えました", 1, true)
		or txt:find("掘り起こしをすることが出来", 1, true)
		or txt:find("クエスト", 1, true)
		or txt:find("できませんでした", 1, true)
		or txt:find("失敗", 1, true)
		or txt:find("必要", 1, true)
		or txt:find("タウンクライヤー", 1, true)
		or low:find("quest", 1, true)
		or low:find("town crier", 1, true)
		or low:find("cannot", 1, true)
		or low:find("fail", 1, true)
		or low:find("keeping it from being dug up", 1, true)
		or low:find("must be", 1, true)
		or low:find("already digging", 1, true)
	)

	local isDiscoveryText = (not isAlreadyDug) and (not isDigFailure) and (
		txt:find("宝箱を掘り出", 1, true)
		or txt:find("宝を掘り当て", 1, true)
		or txt:find("発掘しました", 1, true)
		or txt:find("宝箱を見つけ", 1, true)
		or txt:find("財宝を見つけ", 1, true)
		or txt:find("宝を発見", 1, true)
		or txt:find("財宝を発見", 1, true)
		or txt:find("宝箱を発見", 1, true)
		or txt:find("宝を見つけ", 1, true)
		or txt:find("掘り起こ", 1, true)
		or txt:find("掘り出し", 1, true)
		or txt:find("財宝を掘り出", 1, true)
		or txt:find("宝箱が地面から", 1, true)
		or txt:find("宝箱が現れ", 1, true)
		or txt:find("地面から現れ", 1, true)
		or txt:find("トレジャーチェスト", 1, true)
		or txt:find("巣を発見", 1, true)
		or txt:find("巣を見つけ", 1, true)
		or txt:find("巣を掘り", 1, true)
		or txt:find("竜の巣を発見", 1, true)
		or txt:find("竜の巣を掘り", 1, true)
		or txt:find("ドラゴンの巣を発見", 1, true)
		or txt:find("ドラゴンの巣を掘り", 1, true)
		or txt:find("巣が現れ", 1, true)
		or txt:find("巣が地面から", 1, true)
		or low:find("you have found the treasure", 1, true)
		or low:find("you dig up a treasure chest", 1, true)
		or low:find("you have dug up", 1, true)
		or low:find("dig up a", 1, true)
		or low:find("uncover", 1, true)
		or low:find("chest appears", 1, true)
		or low:find("rises from the ground", 1, true)
		or low:find("treasure chest", 1, true)
		or low:find("found the nest", 1, true)
		or low:find("discovered the nest", 1, true)
		or low:find("uncovered a dragon", 1, true)
		or low:find("nest appears", 1, true)
	)

	-- BUG-044 Layer 2: Shorten dig animation lock tail once dig result arrives so manual zoom resumes immediately
	if (isAlreadyDug or isDigEmpty or isDigFailure or isDiscoveryText) then
		THN.PendingDigFallback = nil
	end
	if (isDigEmpty or isDigFailure or isDiscoveryText)
		and Artemis and Artemis.Camera and Artemis.Camera.CapAnimationLockTail
	then
		pcall(Artemis.Camera.CapAnimationLockTail, 0.55, true)
	end

	-- BUG-043 & BUG-050: Auto-clear 3x3 dig ground markers & pause runway/beacon on confirmed discovery
	if isDiscoveryText then
		if #(THN.GroundMarkers or {}) > 0 or THN.PendingGroundDig ~= nil then
			THN.ClearGroundMarkers(true)
		end
		THN.RunwayPaused = true
		if THN.HideRunwayGuide then
			THN.HideRunwayGuide(true)
		end
		if DoesWindowNameExist(THN.GROUND_FX_WIN) then
			WindowSetShowing(THN.GROUND_FX_WIN, false)
		end
	end

	-- [BUG-050] Chest interaction messages right after digging (lockpick / locked / trap disarm) also clear & verify nearby map
	local isChestInteractAfterDig = (not isDigFailure) and ((now - (THN._LastDigActionAt or -9999)) <= 180.0) and (
		nTid == 502076 -- Lock quickly yields
		or txt:find("鍵を開け", 1, true)
		or txt:find("錠が外れ", 1, true)
		or txt:find("鍵がかかって", 1, true)
		or txt:find("罠を解除", 1, true)
		or low:find("lock quickly yields", 1, true)
		or low:find("appears to be locked", 1, true)
		or low:find("disarm the trap", 1, true)
	)
	if isChestInteractAfterDig then
		local nearE = THN.FindNearestUncompletedMap(16)
		if nearE then
			if #(THN.GroundMarkers or {}) > 0 or THN.PendingGroundDig ~= nil then
				THN.ClearGroundMarkers(true)
			end
			THN.RunwayPaused = true
			if THN.HideRunwayGuide then
				THN.HideRunwayGuide(true)
			end
			if DoesWindowNameExist(THN.GROUND_FX_WIN) then
				WindowSetShowing(THN.GROUND_FX_WIN, false)
			end
			THN.ScheduleCompletedOplProbe(nearE.id, { 0.05, 1.0, 2.5 })
		end
	end

	if isAlreadyDug or isDiscoveryText then
		local probedAny = false
		if THN.PendingDigMapId and THN.MapById[THN.PendingDigMapId] and not THN.MapById[THN.PendingDigMapId].completed then
			THN.ScheduleCompletedOplProbe(THN.PendingDigMapId, { 0.35, 1.5, 3.2 })
			probedAny = true
		end
		if not probedAny then
			local px, py, _, pFacet = THN.GetPlayerPos()
			for _, e in ipairs(THN.MapEntries or {}) do
				if e and not e.completed and e.x and e.y and e.facet == pFacet then
					local d = math.max(math.abs(e.x - px), math.abs(e.y - py))
					if d <= 12 then
						THN.ScheduleCompletedOplProbe(e.id, { 0.35, 1.5, 3.2 })
					end
				end
			end
		end
	end
end

function THN.OnTextArrived()
	local txtW = SystemData and SystemData.Text
	if not txtW then return end
	local srcId = SystemData and SystemData.TextSourceID
	-- 1. Dragon's Nest / Map coordinate message ("* 座標はおよそ ... と記録した *")
	THN.HandleRecordedCoordText(txtW, srcId)
	-- 2. Dig prompt / empty-dig / discovery handling
	THN.HandleDigDiscoveryText(txtW, srcId, SystemData and SystemData.TextID, SystemData and SystemData.TextChannelID)
end

function THN.OnTargetCursor()
	local hasCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	if hasCursor and THN.PendingDigFallback then
		THN.PendingDigFallback = nil
	end
	-- BUG-027 / BUG-508: Auto-target the map ONCE on the 1st tool cursor so the user only clicks the ground
	local consumedMap = THN.TryConsumeAutoTargetMap and THN.TryConsumeAutoTargetMap(true) or false
	-- BUG-039: Mark 2nd ground target cursor active for 3x3 click capture
	if not consumedMap and not THN.PendingAutoTargetMap and THN.PendingGroundDig then
		if hasCursor then
			THN.PendingGroundDig.sawGroundCursor = true
		end
	end
	-- Target cursor appeared for digging; keep PendingDigMapId alive (BUG-041: do not lock camera zoom)
	if THN.PendingDigMapId then
		THN.PendingDigExpire = 15.0
	end
end

function THN.UpdateCameraProbeAndMarkers(dt)
	THN.GlowAccum = (THN.GlowAccum or 0) + dt

	local overlayWin = THN.OVERLAY_WIN
	local fxWin      = THN.GROUND_FX_WIN
	if not DoesWindowNameExist(overlayWin) then return end

	-- BUG-232: Auto-prune 180s-expired dig ground markers before visibility check
	if THN.PruneExpiredGroundMarkers then THN.PruneExpiredGroundMarkers() end

	-- BUG-040: Decouple 9-tile dig ground markers from Navi main power (Enabled)
	local markerOn    = (THN.Settings and THN.Settings.MarkerEnabled == true)
	local showMarkers = markerOn and (THN.GroundMarkers and #THN.GroundMarkers > 0)
	local showBeacon  = (THN.Settings and THN.Settings.Enabled == true) and markerOn

	if not showMarkers and not showBeacon then
		THN.LastVisibleMarkerCount = 0
		WindowSetShowing(overlayWin, false)
		if DoesWindowNameExist(fxWin) then
			WindowSetShowing(fxWin, false)
		end
		return
	end

	local px, py, _, pFacet = THN.GetPlayerPos()
	if px == 0 and py == 0 then
		THN.LastVisibleMarkerCount = 0
		WindowSetShowing(overlayWin, false)
		if DoesWindowNameExist(fxWin) then WindowSetShowing(fxWin, false) end
		return
	end

	-- Attach 1x1 probe to player mobile if needed for compatibility
	local playerId = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId) or 0
	if playerId > 0 and THN.ProbeAttachedId ~= playerId and DoesWindowNameExist(THN.PROBE_WIN) and AttachWindowToWorldObject then
		pcall(AttachWindowToWorldObject, playerId, THN.PROBE_WIN)
		THN.ProbeAttachedId = playerId
	end

	-- Use Unified Artemis.Camera (Viewport-anchored standing tile center + real-time CameraZoom)
	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	if uiScale <= 0 then uiScale = 1.0 end
	local centerX, centerY = 960 / uiScale, (540 / uiScale) + 22.0
	local halfTile = THN.PixelsPerHalfTile or 22.0

	if Artemis and Artemis.Camera and Artemis.Camera.GetFootCenterUICoords then
		local fx, fy, th = Artemis.Camera.GetFootCenterUICoords()
		if fx and fy and th and th > 4 then
			centerX  = fx
			centerY  = fy
			halfTile = th
			THN.PixelsPerHalfTile = th
		end
	elseif THN.ProbeAttachedId and DoesWindowNameExist(THN.PROBE_WIN) then
		local sx, sy = WindowGetScreenPosition(THN.PROBE_WIN)
		if sx and sy and (sx > 10 or sy > 10) then
			centerX = sx / uiScale
			centerY = sy / uiScale + 22
		end
	end

	-- BUG-041: 1:1 (45-deg) diamond geometry + zoom scaling (DIG-4 static markers use 0.90 fill ratio)
	local ISO_MARKER_FILL = 44.0 / 64.0
	local DIG4_FILL       = 0.90
	local tileSize        = math.max(28, math.floor(((halfTile * 2.0) / ISO_MARKER_FILL) * 0.5 + 0.5) * 2)
	local digTileSize     = math.max(24, math.floor(((halfTile * 2.0) / DIG4_FILL) * 0.5 + 0.5) * 2)
	local winW            = math.max(88, digTileSize)
	local winH            = digTileSize
	local cullPad         = math.max(120, tileSize)

	if showMarkers then
		WindowSetShowing(overlayWin, true)
		local vpW = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x) or 1920) / uiScale
		local vpH = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y) or 1080) / uiScale
		local nowClk  = THN.Clock or 0
		local fadeSec = THN.GROUND_MARKER_FADE_SEC or 10.0
		local usedCount = 0

		for _, m in ipairs(THN.GroundMarkers) do
			if m.facet == pFacet then
				local dx = m.x - px
				local dy = m.y - py
				if math.abs(dx) <= 28 and math.abs(dy) <= 28 then
					local scrX = centerX + (dx - dy) * halfTile - (winW * 0.5)
					local scrY = centerY + (dx + dy) * halfTile - (winH * 0.5)
					if scrX >= -cullPad and scrX <= (vpW + cullPad) and scrY >= -cullPad and scrY <= (vpH + cullPad) then
						usedCount = usedCount + 1
						if usedCount <= THN.MAX_OVERLAY_POOL then
							local mWin = THN.OverlayPool[usedCount]
							if not mWin then
								mWin = overlayWin .. "Pool" .. tostring(usedCount)
								if not DoesWindowNameExist(mWin) then
									CreateWindowFromTemplate(mWin, "TreasureHuntNaviMarkerTemplate", overlayWin)
								end
								THN.OverlayPool[usedCount] = mWin
							end
							WindowSetDimensions(mWin, winW, winH)
							WindowClearAnchors(mWin)
							WindowAddAnchor(mWin, "topleft", overlayWin, "topleft", math.floor(scrX + 0.5), math.floor(scrY + 0.5))
							local fadeA = 1.0
							if m.expireAt then
								local rem = m.expireAt - nowClk
								if rem < fadeSec then
									fadeA = math.max(0.0, math.min(1.0, rem / fadeSec))
								end
							end
							local isCtr = (m.isCenter == true) or (m.label ~= nil and m.label ~= "")
							local tileWin = mWin .. "Tile"
							if DoesWindowNameExist(tileWin) then
								WindowSetDimensions(tileWin, digTileSize, digTileSize)
								if isCtr then
									DynamicImageSetTexture(tileWin, "ui_dig4_center", 0, 0)
									DynamicImageSetTextureDimensions(tileWin, 64, 64)
									DynamicImageSetTextureScale(tileWin, 1.0)
									WindowSetTintColor(tileWin, 255, 255, 255)
									WindowSetAlpha(tileWin, 0.95 * fadeA)
								else
									DynamicImageSetTexture(tileWin, "ui_dig4_outer", 0, 0)
									DynamicImageSetTextureDimensions(tileWin, 64, 64)
									DynamicImageSetTextureScale(tileWin, 1.0)
									if m.kind == "nest" then
										WindowSetTintColor(tileWin, 255, 145, 70)
									else
										WindowSetTintColor(tileWin, 72, 212, 255)
									end
									WindowSetAlpha(tileWin, 0.92 * fadeA)
								end
							end
							if DoesWindowNameExist(mWin .. "Label") then
								if isCtr and m.label and m.label ~= "" then
									WindowSetScale(mWin .. "Label", THN.FONT_SCALE.dense)
									LabelSetText(mWin .. "Label", W(m.label))
									WindowSetAlpha(mWin .. "Label", fadeA)
									WindowSetShowing(mWin .. "Label", true)
								else
									LabelSetText(mWin .. "Label", L"")
									WindowSetShowing(mWin .. "Label", false)
								end
							end
							WindowSetShowing(mWin, true)
						end
					end
				end
			end
		end

		THN.LastVisibleMarkerCount = math.min(usedCount, THN.MAX_OVERLAY_POOL)
		for i = usedCount + 1, #THN.OverlayPool do
			local mWin = THN.OverlayPool[i]
			if mWin and DoesWindowNameExist(mWin) then
				WindowSetShowing(mWin, false)
			end
		end
	else
		THN.LastVisibleMarkerCount = 0
		WindowSetShowing(overlayWin, false)
	end

	-- Render bright green beacon on the active selected map's target tile when within 32 tiles (BUG-041: 1:1 & zoom-scaled)
	if DoesWindowNameExist(fxWin) then
		if showBeacon then
			local sel = THN.GetSelectedEntry()
			local selOwned = (not DoesPlayerHaveItem) or (sel and sel.id and DoesPlayerHaveItem(sel.id) == true)
			local selSameSub = sel and (pFacet ~= 5 or THN.IsEodonEntry(sel) == (py > 0 and py < 2480))
			if (not THN.RunwayPaused) and sel and not sel.completed and selOwned and selSameSub and sel.x and sel.y and sel.facet == pFacet then
				local dx = sel.x - px
				local dy = sel.y - py
				local dist = math.max(math.abs(dx), math.abs(dy))
				if dist <= 32 then
					local fxW = math.max(188, tileSize)
					local fxH = math.max(120, tileSize + 84)
					local innerSize = math.max(18, math.floor((tileSize * 0.62) * 0.5 + 0.5) * 2)
					local scrX = math.floor(centerX + (dx - dy) * halfTile - (fxW * 0.5) + 0.5)
					local scrY = math.floor(centerY + (dx + dy) * halfTile - (fxH * 0.5) + 0.5)
					THN._BeaconCache = THN._BeaconCache or {}
					local bc = THN._BeaconCache
					if bc.fxW ~= fxW or bc.fxH ~= fxH then
						bc.fxW = fxW; bc.fxH = fxH
						WindowSetDimensions(fxWin, fxW, fxH)
					end
					if bc.scrX ~= scrX or bc.scrY ~= scrY then
						bc.scrX = scrX; bc.scrY = scrY
						WindowClearAnchors(fxWin)
						WindowAddAnchor(fxWin, "topleft", "Root", "topleft", scrX, scrY)
					end
					local pulse = 0.72 + 0.28 * math.sin((THN.GlowAccum or 0) * 5.0)
					local pulseQ = math.floor(pulse * 250 + 0.5)
					if bc.pulseQ ~= pulseQ then
						bc.pulseQ = pulseQ
						WindowSetAlpha(fxWin, pulse)
					end
					if bc.tileSize ~= tileSize or not bc.texInit then
						bc.tileSize = tileSize
						bc.texInit  = true
						local outWin = fxWin .. "TileOutline"
						if DoesWindowNameExist(outWin) then
							WindowSetDimensions(outWin, tileSize, tileSize)
							DynamicImageSetTexture(outWin, "ui_iso_tile_marker", 0, 0)
							DynamicImageSetTextureDimensions(outWin, 64, 64)
							DynamicImageSetTextureScale(outWin, 1.0)
							WindowSetTintColor(outWin, 70, 255, 130)
						end
						local inWin = fxWin .. "TileInner"
						if DoesWindowNameExist(inWin) then
							WindowSetDimensions(inWin, innerSize, innerSize)
							DynamicImageSetTexture(inWin, "ui_iso_tile_marker", 0, 0)
							DynamicImageSetTextureDimensions(inWin, 64, 64)
							DynamicImageSetTextureScale(inWin, 1.0)
							WindowSetTintColor(inWin, 255, 235, 80)
						end
						if DoesWindowNameExist(fxWin .. "BadgeBg") then
							local badgeY = math.max(2, math.floor((fxH - tileSize) * 0.5) - 40)
							WindowClearAnchors(fxWin .. "BadgeBg")
							WindowAddAnchor(fxWin .. "BadgeBg", "top", fxWin, "top", 0, badgeY)
							WindowSetTintColor(fxWin .. "BadgeBg", 14, 24, 20)
							WindowSetAlpha(fxWin .. "BadgeBg", 0.86)
						end
					end
					local isEnHud = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
					if bc.dist ~= dist or bc.isEnHud ~= isEnHud then
						bc.dist    = dist
						bc.isEnHud = isEnHud
						if DoesWindowNameExist(fxWin .. "Label") then
							WindowSetScale(fxWin .. "Label", THN.FONT_SCALE.body)
							local headTxt = (dist == 0)
								and (isEnHud and "★DIG HERE! (0 steps)" or "★ここを掘る！(0歩)")
								or (isEnHud and string.format("★Target: %d steps", dist) or string.format("★宝地点 あと%d歩", dist))
							LabelSetText(fxWin .. "Label", W(headTxt))
						end
					end
					if bc.selX ~= sel.x or bc.selY ~= sel.y or bc.selFacet ~= sel.facet then
						bc.selX     = sel.x
						bc.selY     = sel.y
						bc.selFacet = sel.facet
						if DoesWindowNameExist(fxWin .. "CoordLabel") then
							WindowSetScale(fxWin .. "CoordLabel", THN.FONT_SCALE.dense)
							LabelSetText(fxWin .. "CoordLabel", W(THN.FormatSextantShort(sel.x, sel.y, sel.facet)))
						end
					end
					if not bc.shown then
						bc.shown = true
						WindowSetShowing(fxWin, true)
					end
				else
					if THN._BeaconCache then THN._BeaconCache.shown = false end
					WindowSetShowing(fxWin, false)
				end
			else
				if THN._BeaconCache then THN._BeaconCache.shown = false end
				WindowSetShowing(fxWin, false)
			end
		else
			if THN._BeaconCache then THN._BeaconCache.shown = false end
			WindowSetShowing(fxWin, false)
		end
	end
end

function THN.HideRunwayGuide(force)
	local winShown = DoesWindowNameExist(THN.RUNWAY_WIN) and WindowGetShowing(THN.RUNWAY_WIN)
	if not force and not THN.RunwayVisible and not winShown then return end
	THN.RunwayVisible = false
	if DoesWindowNameExist(THN.RUNWAY_WIN) then
		WindowSetShowing(THN.RUNWAY_WIN, false)
	end
end

function THN.EnsureRunwayDotPool()
	local rWin = THN.RUNWAY_WIN
	if not DoesWindowNameExist(rWin) then
		pcall(CreateWindow, rWin, true)
	end
	if not DoesWindowNameExist(rWin) then return false end
	local totalDots = (THN.RUNWAY_PAIRS or 7) * 2
	if #THN.RunwayDots >= totalDots then return true end
	for i = #THN.RunwayDots + 1, totalDots do
		local dWin = rWin .. "Dot" .. tostring(i)
		if not DoesWindowNameExist(dWin) then
			CreateWindowFromTemplate(dWin, "TreasureHuntNaviRunwayDotTemplate", rWin)
		end
		if DoesWindowNameExist(dWin) then
			DynamicImageSetTexture(dWin, "ui_neon_guide_dot", 0, 0)
			if DynamicImageSetTextureDimensions then
				DynamicImageSetTextureDimensions(dWin, 64, 64)
			end
			WindowSetHandleInput(dWin, false)
			THN.RunwayDots[i] = dWin
		end
	end
	THN.RunwayLastColorKey = nil
	return (#THN.RunwayDots >= totalDots)
end

function THN.UpdateRunwayGuide(dt)
	if not THN.Settings.Enabled or THN.Settings.RunwayGuideEnabled == false or THN.RunwayPaused == true then
		THN.HideRunwayGuide()
		return
	end

	local sel = THN.GetSelectedEntry()
	if not sel or sel.completed or not sel.x or not sel.y then
		THN.HideRunwayGuide()
		return
	end
	if DoesPlayerHaveItem and sel.id and DoesPlayerHaveItem(sel.id) ~= true then
		THN.HideRunwayGuide()
		return
	end

	local px, py, _, pFacet = THN.GetPlayerPos()
	if (px == 0 and py == 0) or sel.facet ~= pFacet then
		THN.HideRunwayGuide()
		return
	end
	if pFacet == 5 and THN.IsEodonEntry(sel) ~= (py > 0 and py < 2480) then
		THN.HideRunwayGuide()
		return
	end

	local rawCheb = math.max(math.abs(sel.x - px), math.abs(sel.y - py))
	if rawCheb <= (THN.RUNWAY_HIDE_DIST or 5) then
		THN.HideRunwayGuide()
		return
	end

	-- Unified navigation bearing (uses A* sea route + world wrap while player is at sea; exact planar vector inland)
	local dx = sel.x - px
	local dy = sel.y - py
	local chebDist = rawCheb
	local srp = Artemis and Artemis.SeaRoutePlanner or nil
	if srp and srp.ResolveNavVector then
		local rdx, rdy, rdist, rwrap, isSea = srp.ResolveNavVector(px, py, sel.x, sel.y, pFacet)
		if (isSea or rwrap) and (rdx ~= 0 or rdy ~= 0) then
			dx = rdx
			dy = rdy
			chebDist = rdist or rawCheb
		end
	end

	if not THN.EnsureRunwayDotPool() then
		return
	end

	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	if uiScale <= 0 then uiScale = 1.0 end
	local centerX, centerY = 960 / uiScale, (540 / uiScale) + 22.0
	local halfTile = THN.PixelsPerHalfTile or 22.0
	if Artemis and Artemis.Camera and Artemis.Camera.GetFootCenterUICoords then
		local fx, fy, th = Artemis.Camera.GetFootCenterUICoords()
		if fx and fy and th and th > 4 then
			centerX  = fx
			centerY  = fy
			halfTile = th
			THN.PixelsPerHalfTile = th
		end
	end

	local rWin = THN.RUNWAY_WIN
	if not THN.RunwayVisible then
		WindowSetShowing(rWin, true)
		THN.RunwayVisible = true
	end

	local colorKey = tostring(THN.Settings.RunwayGuideColor or "green")
	local colDef = THN.RUNWAY_COLORS[colorKey] or THN.RUNWAY_COLORS.green
	local totalDots = (THN.RUNWAY_PAIRS or 7) * 2
	if THN.RunwayLastColorKey ~= colorKey then
		THN.RunwayLastColorKey = colorKey
		for i = 1, totalDots do
			local dWin = THN.RunwayDots[i]
			if dWin and DoesWindowNameExist(dWin) then
				WindowSetTintColor(dWin, colDef.r, colDef.g, colDef.b)
			end
		end
	end

	-- Snap target vector to UO 8-direction isometric grid (scrX = dx - dy, scrY = dx + dy)
	local rawAng = math.atan2(dx + dy, dx - dy)
	local snapIdx = math.floor((rawAng / (math.pi * 0.25)) + 0.5)
	local ang = snapIdx * (math.pi * 0.25)
	local ux = math.cos(ang)
	local uy = math.sin(ang)
	local perpX = -uy
	local perpY = ux

	local zoomScale = halfTile / 22.0
	if zoomScale < 0.65 then zoomScale = 0.65 elseif zoomScale > 1.50 then zoomScale = 1.50 end

	local distNorm = math.min(1.0, chebDist / 100.0)
	local backLen  = 40.0 * zoomScale
	local frontLen = (115.0 + distNorm * 85.0) * zoomScale
	local totalSpan = backLen + frontLen
	local baseHalfW = 30.0 * zoomScale
	local spreadTan = THN.RUNWAY_SPREAD_TAN or 0.21255656

	local tNow = THN.GlowAccum or 0
	local pairsCount = THN.RUNWAY_PAIRS or 7
	local rabbitPos = (tNow * 1.15) % 1.0

	for i = 1, pairsCount do
		local phase = (((i - 1) / pairsCount) + tNow * 0.55) % 1.0
		local along = -backLen + phase * totalSpan
		local flareDist = math.max(0.0, along + backLen * 0.50)
		local localHW = baseHalfW + flareDist * spreadTan

		local fadeIn = math.min(1.0, phase * 4.2)
		local fadeOut = math.min(1.0, (1.0 - phase) * 3.5)
		local cVal = math.cos((phase - rabbitPos) * math.pi * 2.0)
		local rabbit = (0.5 + 0.5 * cVal)
		rabbit = rabbit * rabbit * rabbit
		local alpha = fadeIn * fadeOut * (0.46 + rabbit * 0.52)

		local sz = math.floor(((14.0 + phase * 6.0) + rabbit * 6.0) * zoomScale + 0.5)
		local halfSz = sz * 0.5

		local lx = math.floor(centerX + (ux * along - perpX * localHW) - halfSz + 0.5)
		local ly = math.floor(centerY + (uy * along - perpY * localHW) - halfSz + 0.5)
		local rx = math.floor(centerX + (ux * along + perpX * localHW) - halfSz + 0.5)
		local ry = math.floor(centerY + (uy * along + perpY * localHW) - halfSz + 0.5)

		local lWin = THN.RunwayDots[i * 2 - 1]
		if lWin and DoesWindowNameExist(lWin) then
			WindowSetDimensions(lWin, sz, sz)
			WindowClearAnchors(lWin)
			WindowAddAnchor(lWin, "topleft", rWin, "topleft", lx, ly)
			WindowSetAlpha(lWin, alpha)
		end
		local rDot = THN.RunwayDots[i * 2]
		if rDot and DoesWindowNameExist(rDot) then
			WindowSetDimensions(rDot, sz, sz)
			WindowClearAnchors(rDot)
			WindowAddAnchor(rDot, "topleft", rWin, "topleft", rx, ry)
			WindowSetAlpha(rDot, alpha)
		end
	end
end

function THN.OpenWorldMapForFacet(facet, entry)
	local f = tonumber(facet)
	if f == nil and entry then
		f = tonumber(entry.facet)
	end
	if f == nil then
		local _, _, _, pf = THN.GetPlayerPos()
		f = tonumber(pf) or 1
	end
	local isEodon = entry and THN.IsEodonEntry(entry) or false
	local area = 0
	if isEodon and MapWindow and MapWindow.EODON_MAIN_AREA then
		f    = 5
		area = MapWindow.EODON_MAIN_AREA
	end

	if MapWindow and MapWindow.ActivateMap then
		pcall(MapWindow.ActivateMap)
		if MapWindow.ClearNavTarget then
			pcall(MapWindow.ClearNavTarget)
		end
		if MapCommon and MapCommon.ChangeMap then
			pcall(MapCommon.ChangeMap, f, area)
		end
	else
		if not DoesWindowNameExist("MapWindow") then
			pcall(CreateWindow, "MapWindow", true)
		else
			WindowSetShowing("MapWindow", true)
		end
	end
end

function THN.ShowOnMainMapWindow(entry, cand)
	if not entry or not entry.x or not entry.y then return end
	local f = tonumber(entry.facet)
	if f == nil then
		local _, _, _, pf = THN.GetPlayerPos()
		f = tonumber(pf) or 1
	end
	local isEodon = THN.IsEodonEntry(entry)
	local area = nil
	if isEodon and MapWindow and MapWindow.EODON_MAIN_AREA and (tonumber(entry.y) or 0) < 2480 then
		f    = 5
		area = MapWindow.EODON_MAIN_AREA
	end

	local mapIdx = 1
	for i, e in ipairs(THN.MapEntries) do
		if e.id == entry.id then mapIdx = i; break end
	end
	local sexLabel = THN.FormatSextantShort(entry.x, entry.y, f)
	local navLabel = string.format("宝#%d(%s)", mapIdx, sexLabel)

	local navSet = false
	if MapWindow and MapWindow.ActivateMap then
		pcall(MapWindow.ActivateMap)
		if MapWindow.JumpToLocation then
			local ok = pcall(MapWindow.JumpToLocation, entry.x, entry.y, f, area, navLabel)
			if ok then navSet = true end
		elseif UOCenterRadarOnLocation then
			local cx = cand and math.floor((entry.x + cand.x) * 0.5 + 0.5) or entry.x
			local cy = cand and math.floor((entry.y + cand.y) * 0.5 + 0.5) or entry.y
			pcall(UOCenterRadarOnLocation, cx, cy, f, area or 0, false)
		end
	elseif MapWindow and MapWindow.CenterOnPlayer ~= nil then
		if not DoesWindowNameExist("MapWindow") then
			pcall(CreateWindow, "MapWindow", true)
		else
			WindowSetShowing("MapWindow", true)
		end
		if UOCenterRadarOnLocation then
			local cx = cand and math.floor((entry.x + cand.x) * 0.5 + 0.5) or entry.x
			local cy = cand and math.floor((entry.y + cand.y) * 0.5 + 0.5) or entry.y
			pcall(UOCenterRadarOnLocation, cx, cy, f, area or 0, false)
		end
	end

	if UOCreateUserWaypoint and MapCommon and MapCommon.WaypointCustomType then
		local wpLabel = string.format("★宝#%d(%s)", mapIdx, sexLabel)
		if THN.LastWaypointId and UODeleteUserWaypoint then
			pcall(UODeleteUserWaypoint, THN.LastWaypointId)
		end
		local ok, wpId = pcall(UOCreateUserWaypoint, MapCommon.WaypointCustomType, entry.x, entry.y, f, W(wpLabel) .. L"_ICON_100010_SCALE_0.75")
		if ok and wpId then
			THN.LastWaypointId = wpId
			navSet = true
			if MapCommon.UpdateWaypoints then
				pcall(MapCommon.UpdateWaypoints, MapCommon.ActiveView)
			end
		end
	end

	-- BUG-507: Remember which map entry owns the World Map pin / purple compass
	if navSet then
		THN.LastNavMapId = entry.id
		THN.LastNavCoord = {
			x     = tonumber(entry.x),
			y     = tonumber(entry.y),
			facet = f,
		}
	end
end

THN.FocusOnWorldMap = THN.ShowOnMainMapWindow

-- BUG-506 / BUG-507: Clear World Map NavTarget (purple compass) & THN user waypoint pin cleanly
function THN.ClearWorldMapNavigation()
	if MapWindow and MapWindow.ClearNavTarget then
		pcall(MapWindow.ClearNavTarget)
	end
	if THN.LastWaypointId then
		if UODeleteUserWaypoint then
			pcall(UODeleteUserWaypoint, THN.LastWaypointId)
		end
		THN.LastWaypointId = nil
		if MapCommon and MapCommon.UpdateWaypoints then
			pcall(MapCommon.UpdateWaypoints, MapCommon.ActiveView)
		end
	end
	THN.LastNavMapId = nil
	THN.LastNavCoord = nil
	if Artemis and Artemis.CombatVignetteAndCompass and Artemis.CombatVignetteAndCompass.EvaluateCompassNow then
		pcall(Artemis.CombatVignetteAndCompass.EvaluateCompassNow)
	end
end

-- BUG-507: Clear World Map pin & purple compass only when matching the deleted/completed map entry
-- (preserves unrelated manual pins placed directly by the user on World Map)
function THN.ClearWorldMapNavigationIfMatching(entry)
	local nt = (MapWindow and type(MapWindow.NavTarget) == "table") and MapWindow.NavTarget or nil
	local ntName = nt and tostring(nt.name or "") or ""
	local isThnPin = (ntName ~= "" and string.find(ntName, "宝#", 1, true) ~= nil)
	local ntx = nt and tonumber(nt.x) or nil
	local nty = nt and tonumber(nt.y) or nil
	local ntf = nt and tonumber(nt.facet) or nil

	local function IsNavTargetMatchingLastTracked()
		if not nt then return true end
		if isThnPin then return true end
		local lc = THN.LastNavCoord
		if lc and ntx and nty and lc.x and lc.y then
			local facetOk = (ntf == nil) or (lc.facet == nil) or (ntf == tonumber(lc.facet))
			if facetOk and math.abs(ntx - lc.x) <= 4 and math.abs(nty - lc.y) <= 4 then
				return true
			end
		end
		return false
	end

	local function ClearOnlyTrackedWaypoint()
		if THN.LastWaypointId then
			if UODeleteUserWaypoint then
				pcall(UODeleteUserWaypoint, THN.LastWaypointId)
			end
			THN.LastWaypointId = nil
			if MapCommon and MapCommon.UpdateWaypoints then
				pcall(MapCommon.UpdateWaypoints, MapCommon.ActiveView)
			end
		end
		THN.LastNavMapId = nil
		THN.LastNavCoord = nil
	end

	-- 1. Map ID match (covers Dragon's Nest coordinate rounding differences reliably)
	if entry and entry.id ~= nil and THN.LastNavMapId ~= nil and THN.LastNavMapId == entry.id then
		if IsNavTargetMatchingLastTracked() then
			THN.ClearWorldMapNavigation()
			return true
		else
			ClearOnlyTrackedWaypoint()
			return false
		end
	end

	-- 2. Coordinate / THN pin match (covers post-/reloadui sessions where LastNavMapId was reset)
	if entry and nt and ntx and nty and entry.x and entry.y then
		local ex = tonumber(entry.x)
		local ey = tonumber(entry.y)
		local ef = tonumber(entry.facet)
		local facetOk = (ntf == nil) or (ef == nil) or (ntf == ef)
		if ex and ey and facetOk then
			local tol = isThnPin and 24 or 4
			if math.abs(ntx - ex) <= tol and math.abs(nty - ey) <= tol then
				THN.ClearWorldMapNavigation()
				return true
			end
		end
	end

	-- 3. Fallback when all Navi maps are gone
	if #(THN.MapEntries or {}) == 0 then
		if isThnPin then
			THN.ClearWorldMapNavigation()
			return true
		elseif THN.LastNavMapId ~= nil then
			if IsNavTargetMatchingLastTracked() then
				THN.ClearWorldMapNavigation()
				return true
			else
				ClearOnlyTrackedWaypoint()
				return false
			end
		end
	end

	return false
end

function THN.GetCandidateMapForWorldPin(worldFacet)
	local sel, selIdx = THN.GetSelectedEntry()
	if sel and not sel.completed and (not sel.x or not sel.y) then
		return sel, selIdx
	end
	if (THN.LastOpenedMapId or 0) > 0 then
		for idx, e in ipairs(THN.MapEntries) do
			if e.id == THN.LastOpenedMapId and not e.completed and (not e.x or not e.y) then
				return e, idx
			end
		end
	end
	for idx, e in ipairs(THN.MapEntries) do
		if not e.completed and (not e.x or not e.y) and (worldFacet == nil or e.facet == worldFacet) then
			return e, idx
		end
	end
	if sel and not sel.completed then
		return sel, selIdx
	end
	return nil, 0
end

function THN.AssignMapCoordsFromWorldMap(mapId, worldX, worldY, facet)
	local entry = mapId and THN.MapById[tonumber(mapId) or 0]
	if not entry then return end
	local wx = math.floor((tonumber(worldX) or 0) + 0.5)
	local wy = math.floor((tonumber(worldY) or 0) + 0.5)
	if wx <= 0 or wy <= 0 then return end

	local useFacet = tonumber(facet)
	if useFacet == nil then
		useFacet = entry.facet or 1
	end
	if THN.IsEodonEntry(entry) and (useFacet ~= 5 or wy >= 2480) then
		THN.NotifyChat("この地図は【イオドーン】の宝の地図です。全体マップを「イオドーンの谷」に切り替えてから座標を登録してください。")
		return
	end
	entry.x             = wx
	entry.y             = wy
	entry.facet         = useFacet
	entry.rawFacetKnown = true
	if useFacet == 5 and wy < 2400 then
		entry.isEodon = true
	end

	THN.KnownCoords = THN.KnownCoords or {}
	THN.KnownCoords[entry.id] = {
		x       = wx,
		y       = wy,
		facet   = useFacet,
		isEodon = entry.isEodon,
	}
	THN.SelectedMapId  = entry.id
	THN.CandidateIndex = 1

	local mapIdx = 1
	for i, e in ipairs(THN.MapEntries) do
		if e.id == entry.id then mapIdx = i; break end
	end

	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()
	THN.ShowOnMainMapWindow(entry, THN.GetActiveCandidate())
	THN.RefreshUI()
	THN.RefreshOpenContainers()
	THN.NotifyChat(string.format("地図 #%d (%s) の宝座標を (%s) に登録しました！", mapIdx, THN.GetEntryFacetDisplayName(entry), THN.FormatSextantShort(wx, wy, useFacet)))
end

-- Verbatim Onion Row Left-Click Selection Handler
function THN.OnRowSelectClicked(rowIdx)
	local row   = THN.RowPool and THN.RowPool[rowIdx]
	local entry = row and row.entry
	if not entry then return end

	if not THN.Settings.Enabled then
		THN.SetEnabled(true, true)
	end

	THN.RunwayPaused   = false
	THN.SelectedMapId  = entry.id
	THN.CandidateIndex = 1
	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()
	THN.RefreshUI()
	THN.RefreshOpenContainers()

	-- If a target cursor (e.g. shovel) is active, target this map item directly
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true and HandleSingleLeftClkTarget then
		pcall(HandleSingleLeftClkTarget, entry.id)
		return
	end
	-- [BUG-053] Row click is selection-only; opening the World Map / parchment is delegated to the explicit [開] button (OnRowOpenClicked).
end

-- Verbatim Onion Row [開く] Button Handler
function THN.OnRowOpenClicked(rowIdx)
	local row   = THN.RowPool and THN.RowPool[rowIdx]
	local entry = row and row.entry
	if not entry then return end

	if not THN.Settings.Enabled then
		THN.SetEnabled(true, true)
	end

	-- Auto-heal corrupted coordinates (e.g. TerMur Mainland y>=2480 stuck on an Eodon map)
	if entry.x and entry.y and not THN.IsCoordValidForEntry(entry, entry.x, entry.y, entry.facet) then
		entry.x = nil
		entry.y = nil
		if THN.KnownCoords then
			THN.KnownCoords[entry.id] = nil
		end
	end

	THN.RunwayPaused   = false
	THN.SelectedMapId  = entry.id
	THN.CandidateIndex = 1
	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()

	local wasTattered = THN.IsEntryTattered(entry)
	if entry.x and entry.y then
		THN.ShowOnMainMapWindow(entry, THN.GetActiveCandidate())
		-- BUG-248: Allow decoding undecoded locker maps via [Open] even when ShowCourseMap is OFF, and schedule OPL refresh
		if (THN.Settings.ShowCourseMap or wasTattered) and UserActionUseItem then
			THN.ClosePreviousCourseMap(entry.id)
			pcall(UserActionUseItem, entry.id, false)
			if wasTattered then
				if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
					pcall(ItemProperties.InvalidateObjectPropsCache, entry.id, "reopen")
				end
				THN.PendingDigChecks = THN.PendingDigChecks or {}
				THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = entry.id, delay = 0.60 }
			end
		else
			local cwName = "CourseMapWindow" .. tostring(entry.id)
			if DoesWindowNameExist(cwName) then
				WindowSetShowing(cwName, false)
			end
		end
	elseif entry.kind == "nest" and UserActionUseItem then
		THN.PendingQueryMapId     = entry.id
		THN.PendingQueryTime      = THN.Clock or 0
		THN.OpenMainMapAfterQuery = entry.id
		THN.SuppressCourseMapTime = (THN.Clock or 0) + 4.0
		pcall(UserActionUseItem, entry.id, false)
		if wasTattered then
			if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
				pcall(ItemProperties.InvalidateObjectPropsCache, entry.id, "reopen")
			end
			QueueDecodeOplCheck(entry.id, 0.75)
			QueueDecodeOplCheck(entry.id, 1.80)
		end
	else
		THN.OpenWorldMapForFacet(entry.facet, entry)
		if UserActionUseItem then
			pcall(UserActionUseItem, entry.id, false)
			if wasTattered then
				if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
					pcall(ItemProperties.InvalidateObjectPropsCache, entry.id, "reopen")
				end
				THN.PendingDigChecks = THN.PendingDigChecks or {}
				THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = entry.id, delay = 0.60 }
			end
		end
	end

	THN.RefreshUI()
	THN.RefreshOpenContainers()
end

function THN.InstallHooks()
	if THN.HooksInstalled then return end
	THN.HooksInstalled = true

	-- 1. Hook OverheadText.ShowOverheadText so Dragon's Nest coords & overhead dig discovery messages are always captured
	-- BUG-576 (ML-01): Preserve true originals on _G so /reloadui never chains stale closures
	if OverheadText and type(OverheadText.ShowOverheadText) == "function" and not THN._OrigShowOverheadText then
		local origShow = _G._ArtemisTHNOrig_ShowOverheadText or OverheadText.ShowOverheadText
		_G._ArtemisTHNOrig_ShowOverheadText = origShow
		THN._OrigShowOverheadText = origShow
		OverheadText.ShowOverheadText = function(...)
			if SystemData and SystemData.Text then
				pcall(THN.HandleRecordedCoordText, SystemData.Text, SystemData.TextSourceID)
				pcall(THN.HandleDigDiscoveryText, SystemData.Text, SystemData.TextSourceID, SystemData.TextID, SystemData.TextChannelID)
			end
			return origShow(...)
		end
	end

	-- 1b. Hook UserActionUseItem so double-clicking a Runebook or Runic Atlas records its item serial & custom title
	if type(UserActionUseItem) == "function" and not THN._OrigUserActionUseItem then
		local origUse = _G._ArtemisTHNOrig_UserActionUseItem or UserActionUseItem
		_G._ArtemisTHNOrig_UserActionUseItem = origUse
		THN._OrigUserActionUseItem = origUse
		UserActionUseItem = function(itemId, ...)
			local nid = tonumber(itemId) or 0
			if nid > 0 and THN.MapById and THN.MapById[nid] then
				THN.LastUsedMapId   = nid
				THN.LastUsedMapTime = THN.Clock or 0
				local usedEntry = THN.MapById[nid]
				if usedEntry and THN.IsEntryTattered and THN.IsEntryTattered(usedEntry) then
					if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
						pcall(ItemProperties.InvalidateObjectPropsCache, nid, "reopen")
					end
					QueueDecodeOplCheck(nid, 0.75)
					QueueDecodeOplCheck(nid, 1.80)
				end
			end
			pcall(THN.TrackItemUseForBooks, itemId)
			return origUse(itemId, ...)
		end
	end

	-- 2. Hook MapWindow Ctrl+LeftClick & Right-Click ContextMenu for assigning coordinates to unset Treasure Maps
	if MapWindow then
		if type(MapWindow.MapOnLButtonDown) == "function" and not THN._OrigMapOnLButtonDown then
			local origLDown = _G._ArtemisTHNOrig_MapOnLButtonDown or MapWindow.MapOnLButtonDown
			_G._ArtemisTHNOrig_MapOnLButtonDown = origLDown
			THN._OrigMapOnLButtonDown = origLDown
			MapWindow.MapOnLButtonDown = function(flags, x, y, ...)
				local numFlags = tonumber(flags) or 0
				local isCtrl = (SystemData and SystemData.ButtonFlags and SystemData.ButtonFlags.CONTROL and numFlags == SystemData.ButtonFlags.CONTROL)
					or (math.floor(numFlags / 8) % 2 == 1)
				if isCtrl and x and y and UOGetRadarPosToWorld then
					local scale = (DoesWindowNameExist("MapWindow") and WindowGetScale("MapWindow")) or 1.0
					local wx, wy = UOGetRadarPosToWorld(x / scale, y / scale, false)
					local facet  = (UOGetRadarFacet and UOGetRadarFacet()) or (MapWindow.CurrentFacet or 0)
					if wx and wy then
						local candMap = THN.GetCandidateMapForWorldPin(facet)
						if candMap then
							THN.AssignMapCoordsFromWorldMap(candMap.id, wx, wy, facet)
							return
						end
					end
				end
				return origLDown(flags, x, y, ...)
			end
		end

		if type(MapWindow.MapOnRButtonUp) == "function" and not THN._OrigMapOnRButtonUp then
			local origRUp = _G._ArtemisTHNOrig_MapOnRButtonUp or MapWindow.MapOnRButtonUp
			_G._ArtemisTHNOrig_MapOnRButtonUp = origRUp
			THN._OrigMapOnRButtonUp = origRUp
			MapWindow.MapOnRButtonUp = function(flags, x, y, ...)
				if x and y and UOGetRadarPosToWorld and ContextMenu and type(ContextMenu.ActivateLuaContextMenu) == "function" then
					local scale = (DoesWindowNameExist("MapWindow") and WindowGetScale("MapWindow")) or 1.0
					local rwx, rwy = UOGetRadarPosToWorld(x / scale, y / scale, false)
					local facet    = (UOGetRadarFacet and UOGetRadarFacet()) or (MapWindow.CurrentFacet or 0)
					local wx       = math.floor((tonumber(rwx) or 0) + 0.5)
					local wy       = math.floor((tonumber(rwy) or 0) + 0.5)
					local candMap, candIdx = THN.GetCandidateMapForWorldPin(facet)
					if candMap and wx > 0 and wy > 0 then
						local origActivate = ContextMenu.ActivateLuaContextMenu
						ContextMenu.ActivateLuaContextMenu = function(cb, ...)
							ContextMenu.ActivateLuaContextMenu = origActivate
							ContextMenu.CreateLuaContextMenuItemWithString(
								W(string.format("★宝の地図 #%d にこの座標を登録 (%s)", candIdx, THN.FormatSextantShort(wx, wy, facet))),
								0,
								"thn_assign_pin",
								{ mapId = candMap.id, x = wx, y = wy, facet = facet },
								false
							)
							if type(cb) == "function" then
								local wrappedCb = function(code, param)
									if code == "thn_assign_pin" and param then
										THN.AssignMapCoordsFromWorldMap(param.mapId, param.x, param.y, param.facet)
										return
									end
									return cb(code, param)
								end
								return origActivate(wrappedCb, ...)
							end
							return origActivate(cb, ...)
						end
						local okCall, res = pcall(origRUp, flags, x, y, ...)
						ContextMenu.ActivateLuaContextMenu = origActivate
						if okCall then return res end
						return
					end
				end
				return origRUp(flags, x, y, ...)
			end
		end
	end
end

----------------------------------------------------------------
-- 11. Selection & Page-Switching Management (5 Rows / Page)
----------------------------------------------------------------
function THN.GetSelectedEntry()
	if THN.SelectedMapId and THN.MapById[THN.SelectedMapId] then
		for idx, e in ipairs(THN.MapEntries) do
			if e.id == THN.SelectedMapId then
				return e, idx
			end
		end
	end
	if THN.MapEntries[1] then
		THN.SelectedMapId = THN.MapEntries[1].id
		return THN.MapEntries[1], 1
	end
	return nil, 0
end

function THN.EnsureValidSelection()
	if THN.SelectedMapId and THN.MapById[THN.SelectedMapId] then
		return
	end
	for _, e in ipairs(THN.MapEntries) do
		if not e.completed then
			THN.SelectedMapId = e.id
			return
		end
	end
	THN.SelectedMapId = THN.MapEntries[1] and THN.MapEntries[1].id or nil
end

function THN.AutoAdvanceNextUncompleted()
	-- Prefer an uncompleted map currently owned in backpack
	for _, e in ipairs(THN.MapEntries) do
		if not e.completed and (not DoesPlayerHaveItem or DoesPlayerHaveItem(e.id) == true) then
			THN.SelectedMapId = e.id
			THN.EnsureValidPage(true)
			return
		end
	end
	for _, e in ipairs(THN.MapEntries) do
		if not e.completed then
			THN.SelectedMapId = e.id
			THN.EnsureValidPage(true)
			return
		end
	end
end

function THN.GetTotalPages()
	local total = #THN.MapEntries
	if total <= 0 then return 1 end
	return math.ceil(total / THN.ROWS_PER_PAGE)
end

function THN.EnsureValidPage(jumpToSelected)
	local totalPages = THN.GetTotalPages()
	if jumpToSelected and THN.SelectedMapId then
		for idx, e in ipairs(THN.MapEntries) do
			if e.id == THN.SelectedMapId then
				THN.CurrentPage = math.ceil(idx / THN.ROWS_PER_PAGE)
				break
			end
		end
	end
	local p = tonumber(THN.CurrentPage) or 1
	if p < 1 then p = 1 end
	if p > totalPages then p = totalPages end
	THN.CurrentPage = p
end

function THN.OnPrevPageClicked()
	if THN.CurrentPage > 1 then
		THN.CurrentPage = THN.CurrentPage - 1
		THN.RefreshUI()
	end
end

function THN.OnNextPageClicked()
	local totalPages = THN.GetTotalPages()
	if THN.CurrentPage < totalPages then
		THN.CurrentPage = THN.CurrentPage + 1
		THN.RefreshUI()
	end
end

function THN.OnListMouseWheel(x, y, delta)
	delta = tonumber(delta) or 0
	if delta > 0 then
		THN.OnPrevPageClicked()
	elseif delta < 0 then
		THN.OnNextPageClicked()
	end
end

----------------------------------------------------------------
-- 12. Action Registration & Hotbar Quick-Register / Context Menu
----------------------------------------------------------------
function THN.IsTreasureHuntSlot(hotbarId, itemIndex, subIndex)
	subIndex = subIndex or 0
	if not (UserActionGetId or UserActionGetIconId or UserActionSpeechGetText) then return false end
	local actId = 0
	if UserActionGetId then
		local okA, rawActId = pcall(UserActionGetId, hotbarId, itemIndex, subIndex)
		actId = (okA and tonumber(rawActId)) or 0
	end
	if actId == THN.ACTION_ID or actId == THN.DIG_ACTION_ID then
		if UserActionSpeechGetText then
			local okSp, spW = pcall(UserActionSpeechGetText, hotbarId, itemIndex, subIndex)
			if okSp and spW and spW ~= L"" then
				local sp = THN.WToUTF8(spW)
				if not sp:find("TreasureHuntNavi", 1, true) then
					return false, 0
				end
			end
		end
		return true, actId
	end
	local iconId = 0
	if UserActionGetIconId then
		local okI, rawIconId = pcall(UserActionGetIconId, hotbarId, itemIndex, subIndex)
		iconId = (okI and tonumber(rawIconId)) or 0
	end
	if iconId == THN.ICON_ID then
		return true, THN.ACTION_ID
	end
	if UserActionSpeechGetText then
		local ok, spW = pcall(UserActionSpeechGetText, hotbarId, itemIndex, subIndex)
		if ok and spW and spW ~= L"" then
			local sp = THN.WToUTF8(spW)
			if sp:find("TreasureHuntNavi", 1, true) then
				if sp:find("OnDigButtonClicked", 1, true) then
					return true, THN.DIG_ACTION_ID
				end
				return true, THN.ACTION_ID
			end
		end
	end
	return false, 0
end

function THN.RegisterActionData()
	if not (ActionsWindow and ActionsWindow.ActionData) then return end
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local spType = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 57

	ActionsWindow.ActionData[THN.ACTION_ID] = {
		type           = spType,
		iconId         = THN.ICON_ID,
		inActionWindow = true,
		nameString     = W(isEn and "[Treasure] Toggle Treasure Hunt Navi" or "[トレハン] トレハン地図ナビ開閉"),
		detailString   = W(isEn and "Toggle the Treasure Hunt Navi window. Can be dragged onto any hotbar." or "トレハン地図ナビ画面の表示/非表示を切り替えます。ホットバーへのドラッグ登録にも対応しています。"),
		callback       = THN.COMMAND_W,
		command        = THN.COMMAND_W,
		searchKeywords = "treasure hunt navi map トレハン 地図 ナビ 宝",
	}
	ActionsWindow.ActionData[THN.DIG_ACTION_ID] = {
		type           = spType,
		iconId         = THN.ICON_ID,
		inActionWindow = true,
		nameString     = W(isEn and "[Treasure] Dig Selected Map / Nest" or "[トレハン] 現在地の宝・竜の巣を掘る"),
		detailString   = W(isEn and "Dig the selected treasure map or inspect Dragon's Nest in one click." or "選択中の宝の地図または竜の巣の発掘・調査をワンクリックで実行します。"),
		callback       = THN.DIG_COMMAND_W,
		command        = THN.DIG_COMMAND_W,
		searchKeywords = "treasure dig nest 掘る 宝 竜の巣",
	}

	if ActionsWindow.Groups then
		local targetGrp = ActionsWindow.Groups[16] or ActionsWindow.Groups[15]
		if not targetGrp then
			for _, grp in ipairs(ActionsWindow.Groups) do
				if type(grp) == "table" and type(grp.index) == "table" then
					targetGrp = grp
				end
			end
		end
		if targetGrp and type(targetGrp.index) == "table" then
			local hasMain, hasDig = false, false
			for _, id in ipairs(targetGrp.index) do
				if id == THN.ACTION_ID then hasMain = true end
				if id == THN.DIG_ACTION_ID then hasDig = true end
			end
			if not hasMain then targetGrp.index[#targetGrp.index + 1] = THN.ACTION_ID end
			if not hasDig then targetGrp.index[#targetGrp.index + 1] = THN.DIG_ACTION_ID end
		end
	end
	if ActionsWindow.RebuildLookupCache then
		pcall(ActionsWindow.RebuildLookupCache)
	end
end

function THN.DragOrSpawnHotbar()
	THN.RegisterActionData()
	local d = ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[THN.ACTION_ID]
	if ActionsWindow and ActionsWindow.SpawnFloatingBlockbar and d then
		pcall(ActionsWindow.SpawnFloatingBlockbar, THN.ACTION_ID, d)
		THN.NotifyChat("トレハン地図ナビの1枠ホットバーを作成しました。")
	elseif DragSlotSetActionMouseClickData and SystemData and SystemData.UserAction then
		pcall(DragSlotSetActionMouseClickData, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, THN.ACTION_ID, THN.ICON_ID)
	end
end

function THN.PopulateContextMenuItems()
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(THN.Settings.Enabled and "★ 起動中:ON → 停止(OFF)にする" or "☆ 停止中:OFF → 起動(ON)にする"),
		0, THN.CTX_TOGGLE_ENABLED, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((DoesWindowNameExist(THN.WIN_NAME) and WindowGetShowing(THN.WIN_NAME)) and "◆ トレハン地図ナビ画面を閉じる" or "◆ トレハン地図ナビ画面を開く"),
		0, THN.CTX_TOGGLE_WINDOW, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ 袋スキャンを実行"), 0, THN.CTX_SCAN_BAGS, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(THN.RuneScanMode and "★ ルーン読取モード終了" or "◆ ルーン読取モード開始"),
		0, THN.CTX_SCAN_RUNES, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(THN.Settings.ShowCourseMap and "✓ 宝の地図も開く: ON" or "□ 宝の地図も開く: OFF"),
		0, THN.CTX_TOGGLE_PARCHMENT, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(THN.Settings.MarkerEnabled and "✓ 地面マーク表示: ON" or "□ 地面マーク表示: OFF"),
		0, THN.CTX_TOGGLE_MARKERS, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ 地面マークを全消去"), 0, THN.CTX_CLEAR_MARKERS, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ 設定・ルーン読取画面を開く"), 0, THN.CTX_OPEN_SETTINGS, 0, false)
end

function THN.OpenHeaderContextMenu()
	if not (ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString and ContextMenu.ActivateLuaContextMenu) then
		return
	end
	ContextMenu.CleanUp()
	THN.PopulateContextMenuItems()
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 1枠ホットバーを生成"), 0, THN.CTX_SPAWN_HOTBAR, 0, false)
	ContextMenu.ActivateLuaContextMenu(THN.OnContextMenuSelected)
end

function THN.AppendSlotContextMenu(param)
	if not (ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString) then
		return
	end
	THN.PopulateContextMenuItems()
end

function THN.ShowSlotTooltip(windowName, slotWin, bindingText)
	if not (ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties) then return end
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local totalMaps = #THN.MapEntries
	local doneMaps  = 0
	for _, e in ipairs(THN.MapEntries) do
		if e.completed then doneMaps = doneMaps + 1 end
	end
	local activeMaps = totalMaps - doneMaps
	local stLine = THN.Settings.Enabled
		and (isEn and "Status: Active (ON)" or "状態: 起動中:ON")
		or (isEn and "Status: Paused (OFF)" or "状態: 停止中:OFF")
	local mapLine = isEn
		and string.format("Maps: %d total (Active %d / Done %d)", totalMaps, activeMaps, doneMaps)
		or string.format("登録地図: 全 %d 枚 (未発掘 %d / 掘出済 %d)", totalMaps, activeMaps, doneMaps)
	local runeLine = isEn
		and string.format("Saved Runes: %d", #THN.RuneEntries)
		or string.format("記憶ルーン: %d 個", #THN.RuneEntries)
	local selEntry, selIdx = THN.GetSelectedEntry()
	local selLine
	if selEntry then
		local fName = isEn and THN.GetEntryShortFacetName(selEntry) or THN.GetEntryFacetDisplayName(selEntry)
		local cStr  = (selEntry.x and selEntry.y) and string.format("%s(%s)", fName, THN.FormatSextantShort(selEntry.x, selEntry.y, selEntry.facet)) or (isEn and string.format("%s(Unset)", fName) or string.format("%s(座標未設定)", fName))
		selLine = isEn
			and string.format("Selected: #%d %s %s", selIdx, tostring(selEntry.title or "Treasure Map"), cStr)
			or string.format("選択中: #%d %s %s", selIdx, tostring(selEntry.title or "宝の地図"), cStr)
	else
		selLine = isEn
			and "Left-click: Toggle Navi | Right-click: Quick Menu"
			or "選択中: なし（左クリックでナビ画面を開閉 / 右クリックでメニュー）"
	end

	local lines = {
		W(isEn and "★ Treasure Hunt Navi" or "★ トレハン地図ナビ"),
		W(stLine),
		W(mapLine),
		W(runeLine),
		W(selLine),
	}
	local lineColors = {
		{ r = 255, g = 215, b = 65 },
		THN.Settings.Enabled and { r = 110, g = 255, b = 160 } or { r = 190, g = 200, b = 215 },
		{ r = 215, g = 230, b = 245 },
		{ r = 215, g = 230, b = 245 },
		{ r = 180, g = 215, b = 240 },
	}
	if bindingText and bindingText ~= L"" then
		lines[#lines + 1] = bindingText
		lineColors[#lineColors + 1] = { r = 255, g = 230, b = 120 }
	end

	ItemProperties.SetActiveItem({
		windowName = slotWin or windowName,
		itemId     = THN.ACTION_ID,
		itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
		detail     = ItemProperties.DETAIL_LONG,
		title      = L"",
		lines      = lines,
		lineColors = lineColors,
	})
end

function THN.HandleContextMenuReturnCode(returnCode, param)
	if returnCode == THN.CTX_TOGGLE_ENABLED then
		THN.SetEnabled(not THN.Settings.Enabled)
		return true
	elseif returnCode == THN.CTX_TOGGLE_WINDOW then
		THN.ToggleWindow()
		return true
	elseif returnCode == THN.CTX_SCAN_BAGS then
		THN.OnScanButtonClicked()
		return true
	elseif returnCode == THN.CTX_SCAN_RUNES then
		THN.ToggleRuneScanMode()
		return true
	elseif returnCode == THN.CTX_TOGGLE_PARCHMENT then
		THN.Settings.ShowCourseMap = not THN.Settings.ShowCourseMap
		THN.SaveAllSettings()
		THN.RefreshUI()
		return true
	elseif returnCode == THN.CTX_TOGGLE_MARKERS then
		THN.SetMarkerEnabled(not THN.GetMarkerEnabled())
		return true
	elseif returnCode == THN.CTX_CLEAR_MARKERS then
		THN.ClearGroundMarkers(true)
		return true
	elseif returnCode == THN.CTX_OPEN_SETTINGS then
		THN.OpenSettingsWindow()
		return true
	elseif returnCode == THN.CTX_SPAWN_HOTBAR then
		THN.DragOrSpawnHotbar()
		return true
	end
	return false
end

function THN.OnContextMenuSelected(returnCode, param)
	THN.HandleContextMenuReturnCode(returnCode, param)
end

----------------------------------------------------------------
-- 13. UI Construction: Main Window (820 x 454px, Artemis Theme)
--     - Crisp anti-aliased UO_DefaultText across all controls
--     - Top Draggable Window Frame Header (y=0..28) + Lock Button
--     - Verbatim Onion Menu & Controls Placement (shifted +28px)
--     - Page-Switched 5-Row Map List + Page Bar (zero Scrollbar)
----------------------------------------------------------------
local FONT_CRISP = "UO_DefaultText"

local function SetFittedLabel(lblName, textStr, maxWidthPx, baseScale, colorTbl, fontSpec)
	if not lblName or not DoesWindowNameExist(lblName) then return end
	local UI = Artemis.UI
	local sc = baseScale or (THN.FONT_SCALE and THN.FONT_SCALE.body) or 0.76
	local fSpec = fontSpec or FONT_CRISP
	local fitted = tostring(textStr or "")
	if UI and UI.FitTextToWidth then
		fitted = UI.FitTextToWidth(fitted, fSpec, sc, maxWidthPx)
	end
	if UI and UI.SetText then
		UI.SetText(lblName, fitted, colorTbl)
	else
		LabelSetText(lblName, W(fitted))
		if colorTbl then
			LabelSetTextColor(lblName, colorTbl.r or 255, colorTbl.g or 255, colorTbl.b or 255)
		end
	end
end

local function StyleToggleBtn(btnName, isOn, onStyle, offStyle, labelStr)
	if not btnName or not DoesWindowNameExist(btnName) then return end
	local UI = Artemis.UI
	local targetStyle = isOn and (onStyle or "primary") or (offStyle or "ghost")
	if UI and UI.Buttons and UI.Buttons[btnName] then
		UI.Buttons[btnName].textColor = nil
	end
	if UI and UI.SetButtonStyle then
		UI.SetButtonStyle(btnName, targetStyle, labelStr)
	elseif labelStr ~= nil and UI and UI.SetButtonText then
		UI.SetButtonText(btnName, labelStr)
	end
end

local function SetButtonVisualEnabled(btnName, isEnabled, activeStyle)
	if not btnName or not DoesWindowNameExist(btnName) then return end
	local UI = Artemis.UI
	if not UI then return end
	if UI.Buttons and UI.Buttons[btnName] then
		UI.Buttons[btnName].textColor = isEnabled and nil or { r = 112, g = 122, b = 138 }
	end
	if UI.SetButtonStyle then
		UI.SetButtonStyle(btnName, isEnabled and (activeStyle or "ghost") or "ghost")
	end
end

local function SetCardBackground(cardName, col, alpha)
	if not cardName or not DoesWindowNameExist(cardName) then return end
	local UI = Artemis.UI
	local rawTbl = {
		r = (col and col.r) or 20,
		g = (col and col.g) or 25,
		b = (col and col.b) or 34,
		a = alpha or (col and col.a) or 0.96,
	}
	local useTbl = (UI and UI.ResolveSurfaceColor and UI.ResolveSurfaceColor(cardName, rawTbl, nil, false)) or rawTbl
	if UI and UI.Cards and UI.Cards[cardName] then
		UI.Cards[cardName].rawBg       = rawTbl
		UI.Cards[cardName].bg          = useTbl
		UI.Cards[cardName].hasCustomBg = true
	end
	if UI and UI.ApplyStyle and DoesWindowNameExist(cardName .. "BG") then
		UI.ApplyStyle(cardName .. "BG", useTbl)
	elseif DoesWindowNameExist(cardName .. "BG") then
		WindowSetTintColor(cardName .. "BG", useTbl.r, useTbl.g, useTbl.b)
		WindowSetAlpha(cardName .. "BG", useTbl.a)
	end
	if UI and UI.Labels and UI.ApplyTextColor then
		local c = THN.MainCtrls
		local targets = { cardName .. "MainLabel", cardName .. "SubLabel" }
		if c and cardName == c.digCard then
			if c.lblHeroDistBadge then targets[#targets + 1] = c.lblHeroDistBadge end
			if c.teleLine1 then targets[#targets + 1] = c.teleLine1 end
			if c.teleLine2 then targets[#targets + 1] = c.teleLine2 end
		end
		for _, subLbl in ipairs(targets) do
			local lMeta = UI.Labels[subLbl]
			if lMeta and lMeta.baseColor and DoesWindowNameExist(subLbl) then
				UI.ApplyTextColor(subLbl, lMeta.baseColor)
			end
		end
	end
end

local function SetRowSelectButtonVisual(btnName, bgCol, borderCol, hoverBgCol, hoverBorderCol)
	if not btnName or not DoesWindowNameExist(btnName) then return end
	local UI = Artemis.UI
	local useBg     = (UI and UI.ResolveSurfaceColor and UI.ResolveSurfaceColor(btnName, bgCol, nil, false)) or bgCol
	local useBorder = (UI and UI.ResolveSurfaceColor and UI.ResolveSurfaceColor(btnName, borderCol, nil, true)) or borderCol
	local useHovBg  = (UI and UI.ResolveSurfaceColor and UI.ResolveSurfaceColor(btnName, hoverBgCol or bgCol, nil, false)) or hoverBgCol or useBg
	local useHovBdr = (UI and UI.ResolveSurfaceColor and UI.ResolveSurfaceColor(btnName, hoverBorderCol or borderCol, nil, true)) or hoverBorderCol or useBorder
	if UI and UI.Buttons and UI.Buttons[btnName] then
		local meta = UI.Buttons[btnName]
		meta.rawBg           = bgCol
		meta.rawBorder       = borderCol
		meta.rawHoverBg      = hoverBgCol or bgCol
		meta.rawHoverBorder  = hoverBorderCol or borderCol
		meta.bg              = useBg
		meta.border          = useBorder
		meta.hasCustomBg     = true
		meta.hasCustomBorder = true
		meta.hoverBg         = useHovBg
		meta.hoverBorder     = useHovBdr
	end
	if UI and UI.ApplyStyle then
		if DoesWindowNameExist(btnName .. "BG") then
			UI.ApplyStyle(btnName .. "BG", useBg)
		end
		if DoesWindowNameExist(btnName .. "Border") then
			UI.ApplyStyle(btnName .. "Border", useBorder)
		end
	end
end

local function UpdateCheckVisual(chkLblName, isChecked)
	if not chkLblName or not DoesWindowNameExist(chkLblName) then return end
	local UI = Artemis.UI
	local glyph = isChecked and "☑" or "☐"
	local col   = isChecked and { r = 150, g = 255, b = 215 } or { r = 155, g = 170, b = 190 }
	if UI and UI.SetText then
		UI.SetText(chkLblName, glyph, col)
	else
		LabelSetText(chkLblName, W(glyph))
		LabelSetTextColor(chkLblName, col.r, col.g, col.b)
	end
end

function THN.ApplyWindowLockVisuals()
	local UI = Artemis.UI
	local T  = Artemis.Theme
	local c  = THN.MainCtrls
	local win = THN.WIN_NAME
	if not DoesWindowNameExist(win) then return end

	local isLocked = (THN.Settings.Locked == true)
	-- Allow dragging whenever THN's own lock button is unlocked, even if global UILock is ON
	if UI and UI.Windows and UI.Windows[win] then
		UI.Windows[win].movable    = not isLocked
		UI.Windows[win].ignoreLock = not isLocked
	end
	WindowSetMovable(win, not isLocked)

	if c.btnLock and DoesWindowNameExist(c.btnLock) then
		local lockCol = isLocked
			and { r = 245, g = 185, b = 55, a = 1.0 }
			or { r = 185, g = 205, b = 228, a = 1.0 }
		if UI and UI.UpdateIconButton then
			UI.UpdateIconButton(c.btnLock, {
				icon      = isLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
				iconColor = lockCol,
				style     = isLocked and "active" or "ghost",
				tooltip   = isLocked
					and "現在: 位置ロック固定中\nクリックでロックを解除してウィンドウを移動可能にします。"
					or "現在: 移動可能\nクリックで現在の位置にロック固定します。",
			})
		end
	end
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	if c.lblLockState and DoesWindowNameExist(c.lblLockState) then
		local tc = isLocked
			and { r = 245, g = 195, b = 65 }
			or ((T and T.Colors and T.Colors.TextSecondary) or { r = 185, g = 205, b = 225 })
		SetFittedLabel(c.lblLockState, isLocked and (isEn and "Locked" or "固定中") or (isEn and "Movable" or "移動可"), 50, THN.FONT_SCALE.dense, tc)
	end
	if c.lblHeaderHint and DoesWindowNameExist(c.lblHeaderHint) then
		local hc = (T and T.Colors and T.Colors.TextPrimary) or { r = 230, g = 238, b = 248 }
		SetFittedLabel(
			c.lblHeaderHint,
			isEn and "Treasure Hunt Navi" or "トレハン地図ナビ",
			220, THN.FONT_SCALE.bannerMain, hc
		)
	end
end

function THN.ToggleWindowLock()
	THN.Settings.Locked = not THN.Settings.Locked
	if DoesWindowNameExist(THN.WIN_NAME) and Artemis.UI and Artemis.UI.SaveWindowPos then
		pcall(Artemis.UI.SaveWindowPos, THN.WIN_NAME)
	end
	THN.SaveAllSettings()
	THN.ApplyWindowLockVisuals()
end

----------------------------------------------------------------
-- 13B. Corner Resize Engine (60% - 100%, Both Windows) & Spell Icon Badges
----------------------------------------------------------------
function THN.GetWindowScale(which)
	local raw = (which == "set") and THN.Settings.SetScale or THN.Settings.MainScale
	local s = tonumber(raw) or 1.0
	if s < THN.MIN_SCALE then s = THN.MIN_SCALE end
	if s > THN.MAX_SCALE then s = THN.MAX_SCALE end
	return s
end

function THN.ApplyWindowScale(which, clampPos)
	local UI = Artemis.UI
	local win = (which == "set") and THN.SET_WIN_NAME or THN.WIN_NAME
	if not UI or not DoesWindowNameExist(win) then return end
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local eff = THN.GetWindowScale(which) * uiScale
	if UI.SetWindowScale then
		UI.SetWindowScale(win, eff, true)
	else
		WindowSetScale(win, eff)
	end
	if clampPos and Artemis.ControlBar and Artemis.ControlBar.ClampWindowToScreen then
		pcall(Artemis.ControlBar.ClampWindowToScreen, win)
	end
end

function THN.SetWindowScale(which, newScale, save)
	local s = tonumber(newScale) or 1.0
	if s < THN.MIN_SCALE then s = THN.MIN_SCALE end
	if s > THN.MAX_SCALE then s = THN.MAX_SCALE end
	s = math.floor(s * 100 + 0.5) / 100.0
	if which == "set" then
		THN.Settings.SetScale = s
	else
		THN.Settings.MainScale = s
	end
	THN.ApplyWindowScale(which, true)
	if save then
		THN.SaveAllSettings()
	end
end

function THN.StartInteractiveResize(which)
	local UI  = Artemis.UI
	local win = (which == "set") and THN.SET_WIN_NAME or THN.WIN_NAME
	if not UI or not DoesWindowNameExist(win) or not WindowGetScreenPosition then return end
	local sx, sy = WindowGetScreenPosition(win)
	if not sx or not sy then return end

	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", math.floor(sx / uiScale + 0.5), math.floor(sy / uiScale + 0.5))

	local baseW = (which == "set") and THN.SET_W or THN.WIN_W
	local baseH = (which == "set")
		and (THN.SettingsLogExpanded and THN.SET_H_EXPANDED or THN.SET_H_COLLAPSED)
		or THN.WIN_H
	local curS = THN.GetWindowScale(which)
	local mx = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or (sx + baseW * curS * uiScale)
	local my = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or (sy + baseH * curS * uiScale)

	THN._ResizeState = {
		which      = which,
		win        = win,
		baseW      = baseW,
		baseH      = baseH,
		startMX    = mx,
		startMY    = my,
		startScale = curS,
		liveScale  = curS,
		uiScale    = uiScale,
	}

	if DoesWindowNameExist(THN.EVENT_WIN) and SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(THN.EVENT_WIN, SystemData.Events.L_BUTTON_UP_PROCESSED)
		WindowRegisterEventHandler(THN.EVENT_WIN, SystemData.Events.L_BUTTON_UP_PROCESSED, "TreasureHuntNavi.OnGlobalResizeMouseUp")
	end
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("THNResizeDrag", "frame", THN.OnResizeDragTick)
	end
end

function THN.OnResizeDragTick()
	local rs = THN._ResizeState
	local UI = Artemis.UI
	if not rs or not UI or not DoesWindowNameExist(rs.win) or not WindowGetShowing(rs.win) then
		THN.OnGlobalResizeMouseUp()
		return
	end
	local mx = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)
	local my = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	if not mx or not my then return end

	local dxScale = (mx - rs.startMX) / math.max(100, rs.baseW * rs.uiScale)
	local dyScale = (my - rs.startMY) / math.max(100, rs.baseH * rs.uiScale)
	local delta   = (math.abs(dxScale) >= math.abs(dyScale)) and dxScale or dyScale
	local nextS   = math.max(THN.MIN_SCALE, math.min(THN.MAX_SCALE, rs.startScale + delta))
	nextS = math.floor(nextS * 100 + 0.5) / 100.0

	if math.abs(nextS - rs.liveScale) >= 0.01 then
		rs.liveScale = nextS
		local eff = nextS * rs.uiScale
		if UI.SetWindowScale then
			UI.SetWindowScale(rs.win, eff, false)
		else
			WindowSetScale(rs.win, eff)
		end
	end
end

function THN.OnGlobalResizeMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("THNResizeDrag")
	end
	if DoesWindowNameExist(THN.EVENT_WIN) and SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(THN.EVENT_WIN, SystemData.Events.L_BUTTON_UP_PROCESSED)
	end
	local rs = THN._ResizeState
	THN._ResizeState = nil
	if rs and rs.liveScale then
		THN.SetWindowScale(rs.which, rs.liveScale, true)
		if Artemis.UI and Artemis.UI.SaveWindowPos and DoesWindowNameExist(rs.win) then
			pcall(Artemis.UI.SaveWindowPos, rs.win)
		end
	end
end

local function ResolveSpellIconId(serverSpellId, fallbackIconId)
	if WindowData and WindowData.SpellsCSV then
		for _, sp in pairs(WindowData.SpellsCSV) do
			if type(sp) == "table" and tonumber(sp.ServerId) == serverSpellId and tonumber(sp.IconId) and tonumber(sp.IconId) > 0 then
				return tonumber(sp.IconId)
			end
		end
	end
	return fallbackIconId
end

local function AttachActionIconBadge(btnName, iconId, badgeChar, badgeColor)
	if not btnName or not DoesWindowNameExist(btnName) then return nil end
	local UI = Artemis.UI
	local hasIcon = false
	local imgName = btnName .. "SpellIcon"
	if iconId and iconId > 0 and GetIconData then
		local okI, tex, tx, ty = pcall(GetIconData, iconId)
		if okI and tex and tex ~= "" then
			if not DoesWindowNameExist(imgName) then
				pcall(CreateWindowFromTemplate, imgName, "ArtemisIconImageTemplate", btnName)
			end
			if DoesWindowNameExist(imgName) then
				WindowSetDimensions(imgName, 20, 20)
				WindowClearAnchors(imgName)
				WindowAddAnchor(imgName, "topleft", btnName, "topleft", 3, 4)
				WindowSetHandleInput(imgName, false)
				DynamicImageSetTextureDimensions(imgName, 64, 64)
				DynamicImageSetTexture(imgName, tex, tx or 0, ty or 0)
				DynamicImageSetTextureScale(imgName, 20 / 64.0)
				hasIcon = true
			end
		end
	end
	if DoesWindowNameExist(btnName .. "Label") then
		WindowSetShowing(btnName .. "Label", false)
	end
	local bCol = badgeColor or { r = 255, g = 240, b = 150 }
	local badgeLbl = UI.CreateLabel(btnName, btnName .. "BadgeChar", {
		x         = hasIcon and 19 or 0,
		y         = hasIcon and 8 or 5,
		width     = hasIcon and 15 or 36,
		height    = 16,
		align     = "center",
		text      = badgeChar,
		fontScale = hasIcon and 0.72 or 0.78,
		color     = bCol,
	})
	return hasIcon and imgName or nil, badgeLbl
end

local function SetIconActionEnabled(btnName, iconWin, badgeLbl, isEnabled)
	SetButtonVisualEnabled(btnName, isEnabled, "primary")
	if iconWin and DoesWindowNameExist(iconWin) then
		WindowSetAlpha(iconWin, isEnabled and 0.96 or 0.28)
	end
	if badgeLbl and DoesWindowNameExist(badgeLbl) then
		WindowSetAlpha(badgeLbl, isEnabled and 1.0 or 0.40)
	end
end

function THN.BuildMainWindow()
	if THN.MainBuilt and DoesWindowNameExist(THN.WIN_NAME) then return end
	local UI = Artemis.UI
	local T  = Artemis.Theme
	if not UI then return end

	if DoesWindowNameExist(THN.WIN_NAME) then
		DestroyWindow(THN.WIN_NAME)
	end

	local FS   = THN.FONT_SCALE
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local win  = THN.WIN_NAME
	UI.CreateWindow(win, {
		width        = THN.WIN_W,
		height       = THN.WIN_H,
		x            = 140,
		y            = 110,
		layer        = "default",
		movable      = not THN.Settings.Locked,
		ignoreLock   = not THN.Settings.Locked,
		savePos      = true,
		showAccent   = true,
		visible      = false,
		onMouseWheel = function(_, mx, my, delta)
			THN.OnListMouseWheel(mx, my, delta)
		end,
	})

	local c = {}
	THN.MainCtrls = c

	-- ============================================================
	-- [Row 0] Integrated Single-Row Header (y = 0..24)
	--   Lock | Power | Title | Home R/G/J | Settings | Close (NO ★HB)
	-- ============================================================
	local hdrCol = (T and T.Colors and T.Colors.BgHeader) or { r = 20, g = 26, b = 36 }
	c.headerBg = UI.CreateRect(win, win .. "TopHeaderBg", {
		layer  = "background",
		x      = 2,
		y      = 2,
		width  = THN.WIN_W - 4,
		height = 22,
		color  = { r = hdrCol.r, g = hdrCol.g, b = hdrCol.b, a = 0.96 },
	})

	c.btnLock = UI.CreateIconButton(win, win .. "BtnLock", {
		x              = 6,
		y              = 3,
		width          = 20,
		height         = 18,
		icon           = THN.Settings.Locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
		iconSize       = 13,
		iconSourceSize = 64,
		style          = "ghost",
		tooltip        = isEn
			and "Toggle window position lock.\nWhen unlocked, drag the top bar to move."
			or "ウィンドウの位置ロック切替\n解除(移動可)にすると上部バーをドラッグして自由に移動できます。",
		onClick        = function() THN.ToggleWindowLock() end,
	})

	c.btnPower = UI.CreateButton(win, win .. "PowerToggleBtn", {
		x         = 28,
		y         = 3,
		width     = 54,
		height    = 18,
		labelY    = 1,
		noStripe  = true,
		text      = "○ OFF",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Toggle Treasure Hunt & Dragon's Nest navigation ON / OFF."
			or "トレハン・竜の巣ナビ全体の起動(ON) / 停止(OFF)を切り替えます。",
		onClick   = function() THN.SetEnabled(not THN.Settings.Enabled) end,
	})

	c.lblHeaderHint = UI.CreateLabel(win, win .. "LblHeaderHint", {
		x         = 88,
		y         = 4,
		width     = 220,
		height    = 17,
		text      = isEn and "Treasure Hunt Navi" or "トレハン地図ナビ",
		fontScale = FS.bannerMain,
		color     = (T and T.Colors and T.Colors.TextPrimary) or { r = 230, g = 238, b = 248 },
	})

	c.lblHome = UI.CreateLabel(win, win .. "HomeLabel", {
		x         = 310,
		y         = 5,
		width     = 44,
		height    = 16,
		text      = "HOME",
		align     = "right",
		fontScale = FS.dense,
		color     = (T and T.Colors and T.Colors.TextSecondary) or { r = 195, g = 210, b = 225 },
	})

	c.btnHomeR = UI.CreateButton(win, win .. "HomeRBtn", {
		x         = 356,
		y         = 3,
		width     = 28,
		height    = 18,
		labelY    = 1,
		noStripe  = true,
		text      = "R",
		style     = "ghost",
		fontScale = FS.sub,
		tooltip   = isEn
			and "Recall to Home\nEnabled when a rune named \"HOME\" exists in a Runebook or Runic Atlas."
			or "自宅へ Recall (リコール)\nルーンブックまたはルニックアトラスに「HOME」があると有効になります\n※複数ある場合は最後に読み取ったHOMEが有効",
		onClick   = function() THN.OnHomeTravelClicked("RECALL_SPELL") end,
	})

	c.btnHomeG = UI.CreateButton(win, win .. "HomeGBtn", {
		x         = 386,
		y         = 3,
		width     = 28,
		height    = 18,
		labelY    = 1,
		noStripe  = true,
		text      = "G",
		style     = "ghost",
		fontScale = FS.sub,
		tooltip   = isEn
			and "Gate Travel to Home\nEnabled when a rune named \"HOME\" exists in a Runebook or Runic Atlas."
			or "自宅へ Gate Travel (ゲートトラベル)\nルーンブックまたはルニックアトラスに「HOME」があると有効になります\n※複数ある場合は最後に読み取ったHOMEが有効",
		onClick   = function() THN.OnHomeTravelClicked("GATE_TRAVEL") end,
	})

	c.btnHomeJ = UI.CreateButton(win, win .. "HomeJBtn", {
		x         = 416,
		y         = 3,
		width     = 28,
		height    = 18,
		labelY    = 1,
		noStripe  = true,
		text      = "J",
		style     = "ghost",
		fontScale = FS.sub,
		tooltip   = isEn
			and "Sacred Journey to Home\nEnabled when a rune named \"HOME\" exists in a Runebook or Runic Atlas."
			or "自宅へ Sacred Journey (騎士道ジャンプ)\nルーンブックまたはルニックアトラスに「HOME」があると有効になります\n※複数ある場合は最後に読み取ったHOMEが有効",
		onClick   = function() THN.OnHomeTravelClicked("SACRED_JOURNEY") end,
	})

	local sepCol = (T and T.Colors and T.Colors.Border) or { r = 70, g = 88, b = 112 }
	UI.CreateRect(win, win .. "HeaderSep", {
		layer  = "overlay",
		x      = 449,
		y      = 5,
		width  = 1,
		height = 14,
		color  = { r = sepCol.r, g = sepCol.g, b = sepCol.b, a = 0.65 },
	})

	c.btnSettings = UI.CreateButton(win, win .. "SettingsBtn", {
		x         = 456,
		y         = 3,
		width     = 72,
		height    = 18,
		labelY    = 1,
		noStripe  = true,
		text      = isEn and "Config" or "設定",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Open/close Settings & Runebook/Atlas coordinate scanner.\nRight-click: Quick action menu."
			or "転送装置・ルーン読取・方向ガイド設定を開閉します。\n右クリック: クイック操作メニューを開く",
		onClick   = function() THN.ToggleSettings() end,
		onRClick  = function() THN.OpenHeaderContextMenu() end,
	})

	c.btnHeaderClose = UI.CreateButton(win, win .. "HeaderCloseBtn", {
		x             = 532,
		y             = 3,
		width         = 22,
		height        = 18,
		labelY        = 1,
		noStripe      = true,
		isCloseButton = true,
		text          = "×",
		style         = "danger",
		fontScale     = FS.sub,
		tooltip       = isEn and "Close Treasure Hunt Navi" or "トレハン地図ナビを閉じます",
		onClick       = function() THN.HideWindow() end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", { x = 4, y = 25, width = THN.WIN_W - 8, height = 1 })

	-- ============================================================
	-- [Row 1] Clean Hero Card (y = 28, x = 8, w = 544, h = 72)
	--   Left 3px Accent Bar + Target/DistBadge + 2-Line Route Guide
	--   Right 2x2 Spell Icon Buttons (R / G / J / S, 36x28px)
	-- ============================================================
	c.arrivalGlow = UI.CreateRect(win, win .. "ArrivalGlow", {
		layer  = "background",
		x      = 6,
		y      = 26,
		width  = 548,
		height = 76,
		color  = { r = 80, g = 255, b = 140, a = 0.0 },
	})
	WindowSetShowing(c.arrivalGlow, false)

	c.digCard = UI.CreateCard(win, win .. "DigCard", {
		x           = 8,
		y           = 28,
		width       = 544,
		height      = 72,
		handleInput = true,
	})

	c.heroAccentBar = UI.CreateRect(c.digCard, c.digCard .. "AccentBar", {
		layer  = "overlay",
		x      = 0,
		y      = 0,
		width  = 3,
		height = 72,
		color  = { r = 245, g = 185, b = 55, a = 0.96 },
	})

	local focusBg = (T and T.Colors and T.Colors.BgInput) or { r = 14, g = 18, b = 26 }
	c.digHeaderHit = UI.CreateCard(c.digCard, c.digCard .. "HeaderHit", {
		x       = 6,
		y       = 2,
		width   = 450,
		height  = 21,
		bg      = { r = focusBg.r, g = focusBg.g, b = focusBg.b, a = 0.01 },
		border  = { r = 0, g = 0, b = 0, a = 0.0 },
		tooltip = isEn
			and "Click to dig/inspect the selected map (or enable Navi if OFF)."
			or "クリックで選択中の宝の地図の発掘・竜の巣調査を実行します。\n停止中(OFF)の場合はクリックで起動(ON)します。",
		onClick = function() THN.OnDigButtonClicked() end,
	})

	c.digMainLabel = UI.CreateLabel(c.digHeaderHit, c.digCard .. "MainLabel", {
		x         = 2,
		y         = 2,
		width     = 364,
		height    = 18,
		text      = isEn and "Treasure Hunt Navi is OFF" or "トレハン地図ナビは現在 OFF です",
		align     = "left",
		fontScale = FS.bannerMain,
		color     = { r = 240, g = 244, b = 250 },
	})

	c.lblHeroDistBadge = UI.CreateLabel(c.digHeaderHit, c.digCard .. "DistBadge", {
		x         = 368,
		y         = 2,
		width     = 80,
		height    = 18,
		text      = "",
		align     = "right",
		fontScale = FS.sub,
		color     = { r = 110, g = 255, b = 155 },
	})

	c.teleFocusCard = UI.CreateCard(c.digCard, c.digCard .. "FocusCard", {
		x       = 6,
		y       = 24,
		width   = 450,
		height  = 44,
		bg      = { r = focusBg.r, g = focusBg.g, b = focusBg.b, a = 0.01 },
		border  = { r = 0, g = 0, b = 0, a = 0.0 },
		tooltip = isEn
			and "Left-click: Cycle nearest routes (1 -> 2 -> 3) & show on World Map\nRight-click: Focus treasure location on World Map"
			or "左クリック: 最寄り候補 ① → ② → ③ を切り替え ＆ 全体マップに位置を表示\n右クリック: 全体マップで宝地点をピン表示",
		onClick = function()
			if #THN.CurrentCandidates > 1 then
				THN.CandidateIndex = (THN.CandidateIndex % #THN.CurrentCandidates) + 1
			end
			local sel  = THN.GetSelectedEntry()
			local cand = THN.GetActiveCandidate()
			if sel and sel.x and sel.y then
				THN.FocusOnWorldMap(sel, cand)
			end
			THN.RefreshUI()
		end,
		onRClick = function()
			local sel  = THN.GetSelectedEntry()
			local cand = THN.GetActiveCandidate()
			if sel and sel.x and sel.y then
				THN.FocusOnWorldMap(sel, cand)
			end
		end,
	})

	c.teleLine1 = UI.CreateLabel(c.teleFocusCard, c.teleFocusCard .. "MainLabel", {
		x         = 2,
		y         = 2,
		width     = 446,
		height    = 17,
		text      = "",
		fontScale = FS.body,
		color     = { r = 255, g = 225, b = 95 },
	})
	c.teleLine2 = UI.CreateLabel(c.teleFocusCard, c.teleFocusCard .. "SubLabel", {
		x         = 2,
		y         = 22,
		width     = 446,
		height    = 16,
		text      = "",
		fontScale = FS.dense,
		color     = { r = 185, g = 222, b = 242 },
	})

	-- Right 2x2 Compact Spell Icon Buttons (36 x 28 px)
	c.btnRecall = UI.CreateButton(c.digCard, c.digCard .. "RecallBtn", {
		x         = 462,
		y         = 6,
		width     = 36,
		height    = 28,
		noStripe  = true,
		text      = "R",
		style     = "primary",
		fontScale = FS.sub,
		tooltip   = isEn
			and "Recall [R]\nCast Recall to the selected nearest rune."
			or "Recall (リコール) [R]\n選択中の最寄りルーンへリコール移動します。",
		onClick   = function() THN.OnRecallClicked() end,
	})
	c.btnGate = UI.CreateButton(c.digCard, c.digCard .. "GateBtn", {
		x         = 502,
		y         = 6,
		width     = 36,
		height    = 28,
		noStripe  = true,
		text      = "G",
		style     = "ghost",
		fontScale = FS.sub,
		tooltip   = isEn
			and "Gate Travel [G]\nCast Gate Travel to the selected nearest rune."
			or "Gate Travel (ゲート) [G]\n選択中の最寄りルーンへゲートを開きます。",
		onClick   = function() THN.OnGateClicked() end,
	})
	c.btnJourney = UI.CreateButton(c.digCard, c.digCard .. "JourneyBtn", {
		x         = 462,
		y         = 38,
		width     = 36,
		height    = 28,
		noStripe  = true,
		text      = "J",
		style     = "ghost",
		fontScale = FS.sub,
		tooltip   = isEn
			and "Sacred Journey [J]\nCast Sacred Journey (Chivalry) to the selected nearest rune."
			or "Sacred Journey (騎士道) [J]\n選択中の最寄りルーンへ騎士道ジャンプで移動します。",
		onClick   = function() THN.OnJourneyClicked() end,
	})
	c.btnSay = UI.CreateButton(c.digCard, c.digCard .. "SayBtn", {
		x         = 502,
		y         = 38,
		width     = 36,
		height    = 28,
		noStripe  = true,
		text      = "S",
		style     = "ghost",
		fontScale = FS.sub,
		tooltip   = isEn
			and "Say Teleport Command [S]\nSpeak the Crystal Portal / Corrupted Crystal Portal command."
			or "転送コマンド発言 (Say) [S]\nクリスタル転送台・背徳のクリスタル転送台のコマンドを自動発言します。",
		onClick   = function() THN.OnSayClicked() end,
	})

	c.iconRecall,  c.badgeRecall  = AttachActionIconBadge(c.btnRecall,  ResolveSpellIconId(32,  2031),  "R", { r = 135, g = 235, b = 255 })
	c.iconGate,    c.badgeGate    = AttachActionIconBadge(c.btnGate,    ResolveSpellIconId(52,  2051),  "G", { r = 175, g = 225, b = 255 })
	c.iconJourney, c.badgeJourney = AttachActionIconBadge(c.btnJourney, ResolveSpellIconId(210, 20745), "J", { r = 255, g = 230, b = 125 })
	c.iconSay,     c.badgeSay     = AttachActionIconBadge(c.btnSay,     5000,                           "S", { r = 145, g = 250, b = 195 })

	-- ============================================================
	-- [Row 2] Context List Toolbar (y = 104, h = 22)
	-- ============================================================
	c.lblPageSummary = UI.CreateLabel(win, win .. "PageLabel", {
		x         = 10,
		y         = 107,
		width     = 178,
		height    = 16,
		text      = isEn and "Maps 0 (0 / 0)" or "地図 0 (未0 / 済0)",
		fontScale = FS.sub,
		color     = (T and T.Colors and T.Colors.TextPrimary) or { r = 230, g = 238, b = 248 },
	})

	c.btnScan = UI.CreateButton(win, win .. "ScanBtn", {
		x         = 192,
		y         = 104,
		width     = 66,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = isEn and "Scan" or "袋スキャン",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Scan backpack & open pouches for Treasure Maps, Dragon's Nests, and SOS bottles."
			or "バックパックおよび開いている小袋内の宝の地図・竜の巣・SOSを一括スキャンします。",
		onClick   = function() THN.OnScanButtonClicked() end,
	})

	c.btnCourseMap = UI.CreateButton(win, win .. "CourseMapToggleBtn", {
		x         = 261,
		y         = 104,
		width     = 64,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = isEn and "☑Map" or "☑羊皮紙",
		style     = "primary",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Also open the native parchment map when clicking [Open]."
			or "地図を [開] で表示した際、全体地図と一緒に宝の地図(羊皮紙ウィンドウ)も開くか切り替えます。",
		onClick   = function()
			THN.Settings.ShowCourseMap = not THN.Settings.ShowCourseMap
			THN.SaveAllSettings()
			THN.RefreshUI()
		end,
	})

	c.btnMarker = UI.CreateButton(win, win .. "MarkerToggleBtn", {
		x         = 328,
		y         = 104,
		width     = 50,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = isEn and "Mk:ON" or "印:ON",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Toggle ground tile markers for treasure & search steps ON / OFF."
			or "フィールド地面への宝地点・探索印マーカー表示のON/OFFを切り替えます。",
		onClick   = function()
			THN.SetMarkerEnabled(not THN.GetMarkerEnabled())
		end,
	})

	c.btnGridClear = UI.CreateButton(win, win .. "GridClearBtn", {
		x         = 381,
		y         = 104,
		width     = 52,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = isEn and "Clr:0" or "印消:0",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Clear all recorded ground dig markers."
			or "地面に記録した発掘印マーカーをすべて消去します。",
		onClick   = function()
			THN.ClearGroundMarkers(true)
		end,
	})

	c.btnClearDone = UI.CreateButton(win, win .. "ClearBtn", {
		x         = 436,
		y         = 104,
		width     = 58,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = isEn and "ClrDone" or "済削除",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Remove all completed maps from the list (items stay in bag)."
			or "一覧から発掘完了済み(掘出済)の地図のみを一括削除します。",
		onClick   = function()
			THN.DismissedMapIds = THN.DismissedMapIds or {}
			local removedEntries = {}
			for i = #THN.MapEntries, 1, -1 do
				local e = THN.MapEntries[i]
				if e.completed then
					THN.DismissedMapIds[e.id] = true
					THN.MapById[e.id]         = nil
					table.remove(THN.MapEntries, i)
					removedEntries[#removedEntries + 1] = e
				end
			end
			if THN.ClearWorldMapNavigationIfMatching then
				for _, re in ipairs(removedEntries) do
					pcall(THN.ClearWorldMapNavigationIfMatching, re)
				end
			end
			if #(THN.MapEntries or {}) == 0 then
				if THN.HideRunwayGuide then
					THN.HideRunwayGuide(true)
				end
				if DoesWindowNameExist(THN.GROUND_FX_WIN) then
					WindowSetShowing(THN.GROUND_FX_WIN, false)
				end
			end
			THN.EnsureValidSelection()
			THN.EnsureValidPage(true)
			THN.SavePersistentData()
			THN.RecomputeRouteCandidates()
			THN.RefreshUI()
			THN.RefreshOpenContainers()
			if Artemis and Artemis.CombatVignetteAndCompass and Artemis.CombatVignetteAndCompass.EvaluateCompassNow then
				pcall(Artemis.CombatVignetteAndCompass.EvaluateCompassNow)
			end
		end,
	})

	c.btnClearAll = UI.CreateButton(win, win .. "ClearAllBtn", {
		x         = 497,
		y         = 104,
		width     = 55,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = isEn and "ClrAll" or "全消",
		style     = "danger",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Clear all maps from the Navi list and map pins (actual items are untouched)."
			or "登録地図一覧と地図のピンをすべてクリアします（実際のアイテムは消えません）。",
		onClick   = function()
			THN.DismissedMapIds = THN.DismissedMapIds or {}
			for _, e in ipairs(THN.MapEntries) do
				if e and e.id then
					THN.DismissedMapIds[e.id] = true
				end
			end
			THN.MapEntries        = {}
			THN.MapById           = {}
			THN.AutoQueryMapQueue = {}
			THN.PendingQueryMapId = 0
			THN.SelectedMapId     = nil
			THN.CurrentPage       = 1
			if THN.ClearWorldMapNavigation then
				pcall(THN.ClearWorldMapNavigation)
			end
			if THN.HideRunwayGuide then
				THN.HideRunwayGuide(true)
			end
			if DoesWindowNameExist(THN.GROUND_FX_WIN) then
				WindowSetShowing(THN.GROUND_FX_WIN, false)
			end
			THN.SavePersistentData()
			THN.RecomputeRouteCandidates()
			THN.RefreshUI()
			THN.RefreshOpenContainers()
		end,
	})

	-- ============================================================
	-- [Row 3] Frameless Flat 10-Row Map List (y = 130, w = 544, h = 268; BUG-500)
	-- ============================================================
	c.listCard = UI.CreateCard(win, win .. "ListCard", {
		x           = 8,
		y           = 130,
		width       = 544,
		height      = 268,
		handleInput = true,
	})

	c.lblEmptyList = UI.CreateLabel(c.listCard, c.listCard .. "EmptyLabel", {
		x         = 12,
		y         = 125,
		width     = 520,
		height    = 18,
		text      = isEn
			and "No maps registered. Click [Scan] or withdraw from Davies' Locker."
			or "登録された地図はありません。[袋スキャン] かロッカーから取出してください。",
		align     = "center",
		fontScale = FS.sub,
		color     = (T and T.Colors and T.Colors.TextSecondary) or { r = 175, g = 190, b = 210 },
	})

	THN.RowPool = {}
	for r = 1, THN.ROWS_PER_PAGE do
		local ry     = 3 + (r - 1) * 26
		local rowIdx = r
		local rBase  = c.listCard .. "Row" .. tostring(r)

		local selBtnName = rBase .. "SelectBtn"
		if not DoesWindowNameExist(selBtnName) then
			CreateWindowFromTemplate(selBtnName, "TreasureHuntNaviRowSelectBtnTemplate", c.listCard)
		end
		local selBtn = UI.CreateButton(c.listCard, selBtnName, {
			x          = 2,
			y          = ry,
			width      = 452,
			height     = 24,
			noStripe   = true,
			text       = "",
			style      = "ghost",
			onClick    = function()
				THN.OnRowSelectClicked(rowIdx)
			end,
			onRClick   = function()
				local entry = THN.RowPool[rowIdx] and THN.RowPool[rowIdx].entry
				if entry then
					THN.SelectedMapId  = entry.id
					THN.CandidateIndex = 1
					THN.SavePersistentData()
					THN.RecomputeRouteCandidates()
					if entry.x and entry.y then
						THN.ShowOnMainMapWindow(entry, THN.GetActiveCandidate())
					else
						THN.OpenWorldMapForFacet(entry.facet, entry)
					end
					THN.RefreshUI()
				end
			end,
			onHover    = function()
				local entry = THN.RowPool[rowIdx] and THN.RowPool[rowIdx].entry
				if entry and entry.id and ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties then
					ItemProperties.SetActiveItem({
						windowName = selBtnName,
						itemId     = entry.id,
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
		if DoesWindowNameExist(selBtn .. "Label") then
			WindowSetShowing(selBtn .. "Label", false)
		end

		local navBar = UI.CreateRect(selBtn, selBtn .. "NavBar", {
			layer  = "overlay",
			x      = 0,
			y      = 2,
			width  = 3,
			height = 20,
			color  = { r = 95, g = 195, b = 255, a = 0.96 },
		})
		WindowSetShowing(navBar, false)

		local lblBadge = UI.CreateLabel(selBtn, selBtn .. "Badge", {
			x         = 6,
			y         = 4,
			width     = 34,
			height    = 16,
			text      = "#1",
			fontScale = FS.sub,
			color     = { r = 255, g = 215, b = 60 },
		})
		local lblLevel = UI.CreateLabel(selBtn, selBtn .. "Level", {
			x         = 41,
			y         = 4,
			width     = 46,
			height    = 16,
			text      = "",
			align     = "center",
			fontScale = FS.dense,
			color     = { r = 135, g = 220, b = 255 },
		})
		local lblTitle = UI.CreateLabel(selBtn, selBtn .. "Title", {
			x         = 89,
			y         = 4,
			width     = 178,
			height    = 16,
			text      = "",
			fontScale = FS.sub,
			color     = { r = 240, g = 244, b = 250 },
		})
		local lblCoords = UI.CreateLabel(selBtn, selBtn .. "Coords", {
			x         = 269,
			y         = 4,
			width     = 66,
			height    = 16,
			text      = "",
			fontScale = FS.dense,
			color     = { r = 185, g = 220, b = 245 },
		})
		local lblStatus = UI.CreateLabel(selBtn, selBtn .. "Status", {
			x         = 337,
			y         = 4,
			width     = 112,
			height    = 16,
			text      = "",
			align     = "right",
			fontScale = FS.dense,
			color     = { r = 200, g = 212, b = 228 },
		})

		local btnOpen = UI.CreateButton(c.listCard, rBase .. "OpenBtn", {
			x         = 456,
			y         = ry + 1,
			width     = 28,
			height    = 22,
			labelY    = 3,
			noStripe  = true,
			text      = isEn and "Op" or "開",
			style     = "ghost",
			fontScale = FS.dense,
			tooltip   = isEn
				and "Select this map and focus it on World Map (also opens parchment if checked)."
				or "この地図を選択して全体地図に表示します（[☑羊皮紙] がONの時は羊皮紙の地図も開きます）。",
			onClick   = function()
				THN.OnRowOpenClicked(rowIdx)
			end,
		})

		local btnDig = UI.CreateButton(c.listCard, rBase .. "DigRowBtn", {
			x         = 486,
			y         = ry + 1,
			width     = 28,
			height    = 22,
			labelY    = 3,
			noStripe  = true,
			text      = isEn and "Dg" or "掘",
			style     = "primary",
			fontScale = FS.dense,
			tooltip   = isEn
				and "Select this map and dig (or inspect Dragon's Nest)."
				or "この地図を選択して発掘（竜の巣の場合は調査）を実行します。",
			onClick   = function()
				local entry = THN.RowPool[rowIdx] and THN.RowPool[rowIdx].entry
				if entry then
					if not THN.Settings.Enabled then
						THN.SetEnabled(true, true)
					end
					THN.SelectedMapId  = entry.id
					THN.CandidateIndex = 1
					THN.SavePersistentData()
					THN.RecomputeRouteCandidates()
					THN.ExecuteDigForEntry(entry)
					THN.RefreshUI()
				end
			end,
		})

		local btnDel = UI.CreateButton(c.listCard, rBase .. "DelRowBtn", {
			x           = 516,
			y           = ry + 1,
			width       = 22,
			height      = 22,
			labelY      = 3,
			noStripe    = true,
			text        = "×",
			style       = "ghost",
			hoverBg     = { r = 175, g = 45, b = 45, a = 0.90 },
			hoverBorder = { r = 225, g = 85, b = 85, a = 0.96 },
			fontScale   = FS.dense,
			tooltip     = isEn
				and "Remove this map and its map pin from the Navi list (bag item is untouched)."
				or "この地図と対応する地図ピンをナビ一覧から削除します（バッグ内の地図本体は消えません）。",
			onClick     = function()
				local entry = THN.RowPool[rowIdx] and THN.RowPool[rowIdx].entry
				if entry then
					THN.DismissedMapIds = THN.DismissedMapIds or {}
					THN.DismissedMapIds[entry.id] = true
					local cwName = "CourseMapWindow" .. tostring(entry.id)
					if DoesWindowNameExist(cwName) then
						WindowSetShowing(cwName, false)
					end
					for idx, e in ipairs(THN.MapEntries) do
						if e.id == entry.id then
							table.remove(THN.MapEntries, idx)
							break
						end
					end
					THN.MapById[entry.id] = nil
					if THN.ClearWorldMapNavigationIfMatching then
						pcall(THN.ClearWorldMapNavigationIfMatching, entry)
					end
					if #(THN.MapEntries or {}) == 0 then
						if THN.HideRunwayGuide then
							THN.HideRunwayGuide(true)
						end
						if DoesWindowNameExist(THN.GROUND_FX_WIN) then
							WindowSetShowing(THN.GROUND_FX_WIN, false)
						end
					end
					THN.EnsureValidSelection()
					THN.EnsureValidPage(false)
					THN.SavePersistentData()
					THN.RecomputeRouteCandidates()
					THN.RefreshUI()
					THN.RefreshOpenContainers()
					if Artemis and Artemis.CombatVignetteAndCompass and Artemis.CombatVignetteAndCompass.EvaluateCompassNow then
						pcall(Artemis.CombatVignetteAndCompass.EvaluateCompassNow)
					end
				end
			end,
		})

		local rowDiv = nil
		if r < THN.ROWS_PER_PAGE then
			rowDiv = UI.CreateRect(c.listCard, rBase .. "Div", {
				layer  = "background",
				x      = 6,
				y      = ry + 25,
				width  = 532,
				height = 1,
				color  = { r = sepCol.r, g = sepCol.g, b = sepCol.b, a = 0.30 },
			})
			WindowSetShowing(rowDiv, false)
		end

		WindowSetShowing(selBtn, false)
		WindowSetShowing(btnOpen, false)
		WindowSetShowing(btnDig, false)
		WindowSetShowing(btnDel, false)

		THN.RowPool[r] = {
			selBtn    = selBtn,
			navBar    = navBar,
			lblBadge  = lblBadge,
			lblLevel  = lblLevel,
			lblTitle  = lblTitle,
			lblCoords = lblCoords,
			lblStatus = lblStatus,
			btnOpen   = btnOpen,
			btnDig    = btnDig,
			btnDel    = btnDel,
			rowDiv    = rowDiv,
			entry     = nil,
		}
	end

	-- ============================================================
	-- [Row 4] Slim Page Bar (y = 404; BUG-500: 10-row layout, removed non-functional corner grip)
	-- ============================================================
	c.btnPrevPage = UI.CreateButton(win, win .. "PrevPageBtn", {
		x         = 184,
		y         = 404,
		width     = 58,
		height    = 20,
		labelY    = 2,
		noStripe  = true,
		text      = isEn and "◀ Prev" or "◀ 前",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Show previous page (mouse wheel over list also flips pages)."
			or "前のページを表示します（一覧上でマウスホイール回転でも切替可能）",
		onClick   = function() THN.OnPrevPageClicked() end,
	})

	c.lblPageNum = UI.CreateLabel(win, win .. "PageNumLabel", {
		x         = 246,
		y         = 406,
		width     = 68,
		height    = 16,
		text      = "1 / 1",
		align     = "center",
		fontScale = FS.sub,
		color     = (T and T.Colors and T.Colors.TextPrimary) or { r = 232, g = 240, b = 250 },
	})

	c.btnNextPage = UI.CreateButton(win, win .. "NextPageBtn", {
		x         = 318,
		y         = 404,
		width     = 58,
		height    = 20,
		labelY    = 2,
		noStripe  = true,
		text      = isEn and "Next ▶" or "次 ▶",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Show next page (mouse wheel over list also flips pages)."
			or "次のページを表示します（一覧上でマウスホイール回転でも切替可能）",
		onClick   = function() THN.OnNextPageClicked() end,
	})

	THN.MainBuilt = true
	THN.ApplyWindowLockVisuals()
	THN.ApplyWindowScale("main", false)
end

----------------------------------------------------------------
-- 14. UI Construction: Compact Settings Window (500 x 210 / 292px)
----------------------------------------------------------------
function THN.ApplySettingsWindowLayout()
	if not THN.SettingsBuilt or not DoesWindowNameExist(THN.SET_WIN_NAME) then return end
	local UI   = Artemis.UI
	local sc   = THN.SettingsCtrls
	local win  = THN.SET_WIN_NAME
	local exp  = (THN.SettingsLogExpanded == true)
	local newH = exp and THN.SET_H_EXPANDED or THN.SET_H_COLLAPSED
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	THN.SET_H = newH
	WindowSetDimensions(win, THN.SET_W, newH)
	if DoesWindowNameExist(win .. "BG") then
		WindowSetDimensions(win .. "BG", THN.SET_W, newH)
	end
	if DoesWindowNameExist(win .. "Border") then
		WindowSetDimensions(win .. "Border", THN.SET_W, newH)
	end
	if sc and sc.logBox and DoesWindowNameExist(sc.logBox) then
		WindowSetShowing(sc.logBox, exp)
	end

	local footY = exp and 266 or 184
	if UI and UI.Anchor and sc then
		if sc.lblRunwayGuide then UI.Anchor(sc.lblRunwayGuide, "topleft", win, "topleft", 10, footY + 4) end
		if sc.btnRunwayToggle then UI.Anchor(sc.btnRunwayToggle, "topleft", win, "topleft", 80, footY) end
		local rcX = { 124, 176, 228 }
		for idx, cKey in ipairs(THN.RUNWAY_COLOR_ORDER) do
			local cBtn = sc.runwayColorBtns and sc.runwayColorBtns[cKey]
			if cBtn then
				UI.Anchor(cBtn, "topleft", win, "topleft", rcX[idx], footY)
			end
		end
		if sc.btnFooterClose then UI.Anchor(sc.btnFooterClose, "topleft", win, "topleft", 428, footY) end
	end

	if sc and sc.btnLogToggle and UI and UI.SetButtonText then
		UI.SetButtonText(sc.btnLogToggle, exp and (isEn and "Log ▲" or "ログ ▲") or (isEn and "Log ▼" or "ログ ▼"))
	end
end

function THN.BuildSettingsWindow()
	if THN.SettingsBuilt and DoesWindowNameExist(THN.SET_WIN_NAME) then return end
	local UI = Artemis.UI
	local T  = Artemis.Theme
	if not UI then return end

	if DoesWindowNameExist(THN.SET_WIN_NAME) then
		DestroyWindow(THN.SET_WIN_NAME)
	end

	local FS   = THN.FONT_SCALE
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local win  = THN.SET_WIN_NAME
	local initH = THN.SettingsLogExpanded and THN.SET_H_EXPANDED or THN.SET_H_COLLAPSED
	THN.SET_H = initH
	UI.CreateWindow(win, {
		width        = THN.SET_W,
		height       = initH,
		x            = 180,
		y            = 160,
		layer        = "popup",
		movable      = true,
		ignoreLock   = true,
		savePos      = true,
		showAccent   = true,
		visible      = false,
		onMouseWheel = function(_, mx, my, delta)
			THN.OnSettingsMouseWheel(mx, my, delta)
		end,
	})

	local sc = {}
	THN.SettingsCtrls = sc

	sc.lblTitle = UI.CreateLabel(win, win .. "Title", {
		x         = 12,
		y         = 5,
		width     = 452,
		height    = 18,
		text      = isEn and "★ Treasure Hunt Settings & Runes" or "★ トレハン設定・ルーン管理",
		fontScale = FS.title,
		color     = { r = 255, g = 215, b = 0 },
	})

	sc.btnClose = UI.CreateButton(win, win .. "CloseBtn", {
		x             = 472,
		y             = 3,
		width         = 22,
		height        = 18,
		labelY        = 1,
		noStripe      = true,
		isCloseButton = true,
		text          = "×",
		style         = "danger",
		fontScale     = FS.sub,
		tooltip       = isEn and "Close settings window" or "設定画面を閉じます",
		onClick       = function() THN.HideSettingsWindow() end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", { x = 4, y = 25, width = THN.SET_W - 8, height = 1 })

	sc.lblDevSection = UI.CreateLabel(win, win .. "DevSectionLabel", {
		x         = 10,
		y         = 29,
		width     = 480,
		height    = 16,
		text      = isEn and "■ Travel Devices & Books" or "■ 転送装置・本",
		fontScale = FS.section,
		color     = { r = 135, g = 220, b = 255 },
	})

	sc.devBtns = {}
	sc.devChks = {}
	sc.devBars = {}
	local colX = { 10, 174, 338 }
	local rowY = { 46, 70, 94 }
	for idx, dev in ipairs(THN.DeviceOrder) do
		local cIdx = ((idx - 1) % 3) + 1
		local rIdx = math.floor((idx - 1) / 3) + 1
		local dKey = dev.key
		local dLbl = dev.label
		local btn = UI.CreateButton(win, win .. "DevBtn_" .. dKey, {
			x         = colX[cIdx],
			y         = rowY[rIdx],
			width     = 152,
			height    = 22,
			noStripe  = true,
			text      = dLbl,
			align     = "left",
			labelX    = 24,
			labelY    = 3,
			style     = "ghost",
			fontScale = FS.dense,
			tooltip   = isEn
				and string.format("Include [%s] in nearest route search.\nOnly checked items are used for routing.", dLbl)
				or string.format("「%s」を最寄り転送先の検索対象に含めるか切り替えます。\n※選択中の項目のみ最寄りルート検索に使用されます。", dLbl),
			onClick   = function()
				THN.Settings.Devices[dKey] = not (THN.Settings.Devices[dKey] ~= false)
				THN.SaveAllSettings()
				THN.RecomputeRouteCandidates()
				THN.RefreshSettingsUI()
				THN.RefreshUI()
			end,
		})
		local bar = UI.CreateRect(btn, btn .. "AccentBar", {
			layer  = "overlay",
			x      = 0,
			y      = 2,
			width  = 3,
			height = 18,
			color  = { r = 70, g = 205, b = 255, a = 0.96 },
		})
		local chk = UI.CreateLabel(btn, btn .. "Chk", {
			x         = 5,
			y         = 3,
			width     = 18,
			height    = 16,
			align     = "center",
			text      = "☑",
			fontScale = FS.sub,
			color     = { r = 150, g = 255, b = 215 },
		})
		sc.devBtns[dKey] = btn
		sc.devChks[dKey] = chk
		sc.devBars[dKey] = bar
	end

	-- 2-Row Dedicated HOME Status (Top) & Rune Management Bar (Bottom) (y = 122, x = 10, w = 480, h = 52; BUG-499 / BUG-501)
	sc.runeBarCard = UI.CreateCard(win, win .. "RuneBarCard", {
		x           = 10,
		y           = 122,
		width       = 480,
		height      = 52,
		handleInput = true,
	})

	sc.lblHomeStatus = UI.CreateLabel(sc.runeBarCard, win .. "HomeStatusLabel", {
		x         = 8,
		y         = 4,
		width     = 464,
		height    = 17,
		align     = "left",
		text      = "HOME: " .. THN.FormatHomeRuneStatus(),
		fontScale = FS.dense,
		color     = { r = 255, g = 215, b = 95 },
	})

	sc.runeBarSep = UI.CreateDivider(sc.runeBarCard, win .. "RuneBarSep", {
		x      = 6,
		y      = 23,
		width  = 468,
		height = 1,
	})

	sc.btnRuneScan = UI.CreateButton(sc.runeBarCard, win .. "RuneScanBtn", {
		x         = 6,
		y         = 26,
		width     = 82,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = isEn and "Scan:Start" or "読取:開始",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Turn ON, then simply open any Runebook or Runic Atlas to auto-record all rune coordinates."
			or "ONにして本を開くだけで全ルーン座標を自動記憶します。\n（ONにすると下の読取ログが自動展開されます）",
		onClick   = function() THN.ToggleRuneScanMode() end,
	})

	sc.btnRuneClear = UI.CreateButton(sc.runeBarCard, win .. "RuneClearBtn", {
		x           = 92,
		y           = 26,
		width       = 82,
		height      = 22,
		labelY      = 3,
		noStripe    = true,
		text        = isEn and "Clear(0)" or "消去(0)",
		style       = "ghost",
		hoverBg     = { r = 175, g = 45, b = 45, a = 0.88 },
		hoverBorder = { r = 225, g = 85, b = 85, a = 0.96 },
		fontScale   = FS.dense,
		tooltip     = isEn
			and "Erase all saved rune coordinate data."
			or "記憶済みのすべてのルーン座標データを消去します。",
		onClick     = function()
			local prevCnt = #THN.RuneEntries
			THN.RuneEntries              = {}
			THN.Settings.HomeRuneKey     = ""
			THN.AtlasAutoScan            = nil
			THN.AtlasSlotFacetCache      = {}
			THN.FinishedAtlasBooks       = {}
			THN.LastAnnouncedRunebookSig = ""
			THN.LastPolledRunebookSig    = ""
			THN.AddScanLog("warn", string.format("記憶していたルーン座標データ（%d個）をすべて消去しました。", prevCnt), true)
			THN.SaveAllSettings()
			THN.SavePersistentData()
			THN.RecomputeRouteCandidates()
			THN.RefreshSettingsUI()
			THN.RefreshUI()
			THN.NotifyChat(string.format("記憶していたルーン座標データ（%d個）をすべて消去しました。", prevCnt))
		end,
	})

	sc.btnLogToggle = UI.CreateButton(sc.runeBarCard, win .. "LogToggleBtn", {
		x         = 178,
		y         = 26,
		width     = 64,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = isEn and "Log ▼" or "ログ ▼",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Expand or collapse the rune scan log panel."
			or "ルーン読み取りログ枠の開閉（折りたたみ）を切り替えます。",
		onClick   = function()
			THN.SettingsLogExpanded = not THN.SettingsLogExpanded
			THN.ApplySettingsWindowLayout()
			THN.RefreshSettingsUI()
		end,
	})

	sc.lblRuneStatus = UI.CreateLabel(sc.runeBarCard, win .. "RuneStatusLabel", {
		x         = 248,
		y         = 29,
		width     = 224,
		height    = 16,
		align     = "right",
		text      = isEn and "Saved Runes: 0" or "記憶済ルーン: 0個",
		fontScale = FS.dense,
		color     = (T and T.Colors and T.Colors.TextSecondary) or { r = 185, g = 212, b = 238 },
	})

	-- Collapsible 4-Row Reading Log Box (y = 180, x = 10, w = 480, h = 78)
	sc.logBox = UI.CreateCard(win, win .. "LogBox", {
		x           = 10,
		y           = 180,
		width       = 480,
		height      = 78,
		handleInput = true,
		bg          = { r = 12, g = 16, b = 24, a = 0.96 },
		border      = { r = 46, g = 66, b = 94, a = 0.94 },
		tooltip     = isEn
			and "Rune scan log (use mouse wheel or ▲▼ scrollbar to browse)."
			or "ルーン読み取りログ（マウスホイールまたは右の ▲▼ バーでスクロールできます）",
	})

	sc.lblLogHeader = UI.CreateLabel(sc.logBox, sc.logBox .. "HeaderLabel", {
		x         = 8,
		y         = 3,
		width     = 390,
		height    = 14,
		text      = isEn and "Scan Log (0)" or "読取ログ (0件)",
		fontScale = FS.micro,
		color     = { r = 165, g = 188, b = 215 },
	})

	sc.btnLogClear = UI.CreateButton(sc.logBox, sc.logBox .. "LogClearBtn", {
		x         = 410,
		y         = 2,
		width     = 44,
		height    = 15,
		labelY    = 0,
		noStripe  = true,
		text      = isEn and "Clr" or "消去",
		style     = "ghost",
		fontScale = FS.micro,
		tooltip   = isEn
			and "Clear the scan log below (saved rune coordinates remain intact)."
			or "読み取りログ履歴をクリアします（記憶済みのルーン座標は消えません）。",
		onClick   = function() THN.ClearScanLogs() end,
	})

	sc.logRows = {}
	for i = 1, THN.LOG_VISIBLE_ROWS do
		sc.logRows[i] = UI.CreateLabel(sc.logBox, sc.logBox .. "Row" .. tostring(i), {
			x         = 8,
			y         = 18 + (i - 1) * 14,
			width     = 446,
			height    = 14,
			text      = "",
			fontScale = FS.micro,
			color     = { r = 205, g = 222, b = 242 },
		})
	end

	sc.btnLogUp = UI.CreateButton(sc.logBox, sc.logBox .. "ScrollUpBtn", {
		x         = 458,
		y         = 18,
		width     = 18,
		height    = 14,
		labelY    = 0,
		noStripe  = true,
		text      = "▲",
		style     = "ghost",
		fontScale = FS.micro,
		tooltip   = isEn and "Scroll log up (Right-click: Page Up)" or "ログを上へスクロール (右クリックで1ページ上へ)",
		onClick   = function() THN.ScrollScanLog(-2) end,
		onRClick  = function() THN.ScrollScanLog(-(THN.LOG_VISIBLE_ROWS or 4)) end,
	})

	sc.logScrollTrack = UI.CreateCard(sc.logBox, sc.logBox .. "ScrollTrack", {
		x       = 458,
		y       = 33,
		width   = 18,
		height  = 28,
		bg      = { r = 8, g = 11, b = 17, a = 0.96 },
		border  = { r = 38, g = 52, b = 74, a = 0.92 },
		tooltip = isEn and "Click to jump log position (mouse wheel also scrolls)." or "クリックした位置へスクロールします（マウスホイールでもスクロール可能）",
		onClick = function(cardName, _, _, localY)
			local trackH = 28
			local relY = tonumber(localY)
			if SystemData and SystemData.MousePosition and WindowGetScreenPosition and DoesWindowNameExist(cardName) then
				local _, sy = WindowGetScreenPosition(cardName)
				local _, dh = WindowGetDimensions(cardName)
				local scFactor = (WindowGetScale and WindowGetScale(cardName)) or 1.0
				if sy and dh and dh > 0 then
					local screenH = dh * ((scFactor > 0) and scFactor or 1.0)
					local mRel = (tonumber(SystemData.MousePosition.y) or sy) - sy
					relY = (mRel / math.max(1, screenH)) * trackH
				end
			end
			local ratio = ((relY or 0) - 4) / math.max(1, trackH - 8)
			THN.ScrollScanLogToRatio(ratio)
		end,
	})

	sc.logScrollThumb = UI.CreateCard(sc.logScrollTrack, sc.logBox .. "ScrollThumb", {
		x      = 2,
		y      = 2,
		width  = 14,
		height = 24,
		bg     = { r = 64,  g = 162, b = 232, a = 0.92 },
		border = { r = 125, g = 215, b = 255, a = 0.96 },
	})

	sc.btnLogDown = UI.CreateButton(sc.logBox, sc.logBox .. "ScrollDownBtn", {
		x         = 458,
		y         = 62,
		width     = 18,
		height    = 14,
		labelY    = 0,
		noStripe  = true,
		text      = "▼",
		style     = "ghost",
		fontScale = FS.micro,
		tooltip   = isEn and "Scroll log down (Right-click: Jump to latest)" or "ログを下へスクロール (右クリックで最新行へ移動)",
		onClick   = function() THN.ScrollScanLog(2) end,
		onRClick  = function() THN.ScrollScanLog(9999) end,
	})

	-- Unified Footer Row (y = 184 collapsed / 266 expanded)
	local footY = THN.SettingsLogExpanded and 266 or 184
	sc.lblRunwayGuide = UI.CreateLabel(win, win .. "RunwayGuideLabel", {
		x         = 10,
		y         = footY + 4,
		width     = 68,
		height    = 16,
		text      = isEn and "Runway" or "方向ガイド",
		fontScale = FS.sub,
		color     = { r = 135, g = 220, b = 255 },
	})

	sc.btnRunwayToggle = UI.CreateButton(win, win .. "RunwayToggleBtn", {
		x         = 80,
		y         = footY,
		width     = 40,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = "ON",
		style     = "primary",
		fontScale = FS.dense,
		tooltip   = isEn
			and "Toggle the 8-direction neon runway guide toward the selected map.\n*Auto-hides within 5 tiles."
			or "自キャラを挟み込んで宝の方角を示すネオン方向ガイドの表示をON/OFFします。\n※5タイル以内で自動消灯します。",
		onClick   = function()
			THN.Settings.RunwayGuideEnabled = (THN.Settings.RunwayGuideEnabled == false)
			if not THN.Settings.RunwayGuideEnabled then
				THN.HideRunwayGuide()
			end
			THN.SaveAllSettings()
			THN.RefreshSettingsUI()
		end,
	})

	sc.runwayColorBtns = {}
	local rcX = { 124, 176, 228 }
	local shortColorLabels = {
		green   = { jp = "緑", en = "Grn" },
		cyan    = { jp = "青", en = "Cyn" },
		magenta = { jp = "桃", en = "Pnk" },
	}
	for idx, cKey in ipairs(THN.RUNWAY_COLOR_ORDER) do
		local cDef = THN.RUNWAY_COLORS[cKey]
		local keyCap = cKey
		local scLbl = shortColorLabels[cKey]
		local lblTxt = isEn and scLbl.en or scLbl.jp
		local cBtn = UI.CreateButton(win, win .. "RunwayCol_" .. keyCap, {
			x         = rcX[idx],
			y         = footY,
			width     = 48,
			height    = 22,
			align     = "left",
			labelX    = 21,
			labelY    = 3,
			noStripe  = true,
			text      = lblTxt,
			style     = "ghost",
			fontScale = FS.dense,
			tooltip   = isEn
				and string.format("Set the neon runway guide color to %s.", cDef.en)
				or string.format("ネオン方向ガイドの色を「%s」に切り替えます。", cDef.jp),
			onClick   = function()
				THN.Settings.RunwayGuideColor = keyCap
				THN.RunwayLastColorKey = nil
				THN.SaveAllSettings()
				THN.RefreshSettingsUI()
			end,
		})
		UI.CreateRect(cBtn, cBtn .. "SwatchBorder", {
			layer  = "overlay",
			x      = 6,
			y      = 5,
			width  = 11,
			height = 11,
			color  = { r = 18, g = 22, b = 28, a = 0.96 },
		})
		UI.CreateRect(cBtn, cBtn .. "SwatchFill", {
			layer  = "overlay",
			x      = 7,
			y      = 6,
			width  = 9,
			height = 9,
			color  = { r = cDef.r, g = cDef.g, b = cDef.b, a = 1.0 },
		})
		sc.runwayColorBtns[keyCap] = cBtn
	end

	sc.btnFooterClose = UI.CreateButton(win, win .. "FooterCloseBtn", {
		x         = 428,
		y         = footY,
		width     = 62,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = isEn and "Close" or "閉じる",
		style     = "ghost",
		fontScale = FS.dense,
		tooltip   = isEn and "Close settings window" or "設定画面を閉じます",
		onClick   = function() THN.HideSettingsWindow() end,
	})

	THN.SettingsBuilt = true
	THN.ApplySettingsWindowLayout()
	THN.ApplyWindowScale("set", false)
end

----------------------------------------------------------------
-- 15. Refresh Logic (Main Window & Settings Window)
----------------------------------------------------------------
function THN.RefreshSettingsLogUI()
	if not THN.SettingsBuilt or not DoesWindowNameExist(THN.SET_WIN_NAME) then return end
	local UI   = Artemis.UI
	local FS   = THN.FONT_SCALE
	local sc   = THN.SettingsCtrls
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	if not sc or not sc.logRows then return end

	THN.ScanLogs = THN.ScanLogs or {}
	if #THN.ScanLogs == 0 then
		THN.AddScanLog(
			"muted",
			string.format(
				"待機中（現在 %d 個のルーンを記憶中）— [読取:開始] を押して本を開いてください。",
				#(THN.RuneEntries or {})
			),
			true
		)
	end

	local total   = #THN.ScanLogs
	local visRows = THN.LOG_VISIBLE_ROWS or 4
	local maxOff  = math.max(0, total - visRows)

	if THN.LogAutoFollow ~= false then
		THN.LogScrollOffset = maxOff
	else
		THN.LogScrollOffset = math.max(0, math.min(maxOff, tonumber(THN.LogScrollOffset) or 0))
		if THN.LogScrollOffset >= maxOff then
			THN.LogAutoFollow = true
		end
	end
	local off = THN.LogScrollOffset

	if sc.lblLogHeader then
		local hdrStr = isEn
			and string.format("Scan Log (%d)", total)
			or string.format("読取ログ (%d件)", total)
		SetFittedLabel(sc.lblLogHeader, hdrStr, 390, FS.micro, { r = 165, g = 188, b = 215 })
	end

	for i = 1, visRows do
		local lbl = sc.logRows[i]
		if lbl then
			local entry = THN.ScanLogs[off + i]
			if entry then
				local col = SCAN_LOG_COLORS[entry.level] or SCAN_LOG_COLORS.info
				local lineTxt = string.format("[%s] %s", tostring(entry.time or "--:--"), tostring(entry.text or ""))
				SetFittedLabel(lbl, lineTxt, 444, FS.micro, col)
			else
				SetFittedLabel(lbl, "", 444, FS.micro, SCAN_LOG_COLORS.muted)
			end
		end
	end

	-- Update compact proportional scrollbar thumb (trackH=28, innerH=24)
	if sc.logScrollThumb and sc.logScrollTrack and DoesWindowNameExist(sc.logScrollThumb) then
		local innerH = 24
		local thumbH = innerH
		local thumbY = 2
		if maxOff > 0 and total > 0 then
			thumbH = math.max(8, math.floor(innerH * (visRows / total) + 0.5))
			thumbY = 2 + math.floor((innerH - thumbH) * (off / maxOff) + 0.5)
		end
		WindowSetDimensions(sc.logScrollThumb, 14, thumbH)
		if UI and UI.Anchor then
			UI.Anchor(sc.logScrollThumb, "topleft", sc.logScrollTrack, "topleft", 2, thumbY)
		end
	end

	SetButtonVisualEnabled(sc.btnLogUp,   off > 0,      "ghost")
	SetButtonVisualEnabled(sc.btnLogDown, off < maxOff, "ghost")
end

function THN.RefreshSettingsUI()
	if not THN.SettingsBuilt or not DoesWindowNameExist(THN.SET_WIN_NAME) then return end
	local UI   = Artemis.UI
	local FS   = THN.FONT_SCALE
	local sc   = THN.SettingsCtrls
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	for _, dev in ipairs(THN.DeviceOrder) do
		local btn = sc.devBtns and sc.devBtns[dev.key]
		local chk = sc.devChks and sc.devChks[dev.key]
		local bar = sc.devBars and sc.devBars[dev.key]
		if btn then
			local on = (THN.Settings.Devices[dev.key] ~= false)
			StyleToggleBtn(btn, on, "active", "ghost", dev.label)
			UpdateCheckVisual(chk, on)
			if bar and DoesWindowNameExist(bar) then
				WindowSetShowing(bar, on)
			end
		end
	end

	if sc.btnRuneScan then
		StyleToggleBtn(
			sc.btnRuneScan,
			THN.RuneScanMode,
			"primary",
			"ghost",
			THN.RuneScanMode
				and (isEn and "★Stop Scan" or "★読取中")
				or (isEn and "Scan:Start" or "読取:開始")
		)
	end

	if sc.btnRuneClear and UI and UI.SetButtonText then
		UI.SetButtonText(sc.btnRuneClear, isEn and string.format("Clear(%d)", #THN.RuneEntries) or string.format("消去(%d)", #THN.RuneEntries))
		if UI.Buttons and UI.Buttons[sc.btnRuneClear] then
			if #THN.RuneEntries == 0 then
				UI.Buttons[sc.btnRuneClear].tooltip = isEn
					and "No saved runes yet.\nClick [Scan:Start] and open a Runebook or Runic Atlas."
					or "記憶済みのルーンはありません。\n[読取:開始] を押してからルーンブックまたはルニックアトラスを開いてください。"
			else
				local tipLines = {
					isEn
						and string.format("Erase all saved rune coordinate data (%d runes).", #THN.RuneEntries)
						or string.format("記憶済みのすべてのルーン座標データ（%d個）を消去します。", #THN.RuneEntries),
					isEn and "--- Saved Runes Preview ---" or "--- 記憶中のルーン抜粋 ---",
				}
				local limit = math.min(10, #THN.RuneEntries)
				for i = 1, limit do
					local r = THN.RuneEntries[i]
					if r then
						local bType  = (r.bookType == "atlas") and (isEn and "Atlas" or "アトラス") or (isEn and "Book" or "ルーンブック")
						local rawBn  = tostring(r.bookName or r.bookTitle or "")
						local bTitle = (rawBn ~= "" and rawBn ~= "ルーンブック" and rawBn ~= "ルニックアトラス") and (":" .. rawBn) or ""
						local fShort = isEn and (THN.ShortFacetNames[r.facet] or "?") or (THN.FacetNamesJP[r.facet] or THN.ShortFacetNames[r.facet] or "?")
						local rSex   = THN.FormatSextantShort(r.x, r.y, r.facet)
						tipLines[#tipLines + 1] = string.format("・[%s%s] %s (%s %s)", bType, bTitle, tostring(r.name or "Rune"), fShort, rSex)
					end
				end
				if #THN.RuneEntries > limit then
					tipLines[#tipLines + 1] = isEn and string.format("...and %d more", #THN.RuneEntries - limit) or string.format("...他 %d 個", #THN.RuneEntries - limit)
				end
				UI.Buttons[sc.btnRuneClear].tooltip = table.concat(tipLines, "\n")
			end
		end
	end

	local T       = Artemis and Artemis.Theme
	local isLight = (T and T.IsLightTheme and T.IsLightTheme()) == true
	if sc.lblRuneStatus then
		if THN.RuneScanMode then
			local stStr = isEn
				and string.format("● Scanning (%d runes)", #THN.RuneEntries)
				or string.format("● 読取中 (%d個)", #THN.RuneEntries)
			local scanCol = isLight and { r = 18, g = 132, b = 68 } or { r = 110, g = 255, b = 155 }
			SetFittedLabel(sc.lblRuneStatus, stStr, 224, FS.dense, scanCol)
		else
			local cnt = #THN.RuneEntries
			local stStr = isEn
				and string.format("Saved Runes: %d", cnt)
				or string.format("記憶済ルーン: %d個", cnt)
			local idleCol = isLight and { r = 52, g = 74, b = 98 } or { r = 185, g = 212, b = 238 }
			SetFittedLabel(sc.lblRuneStatus, stStr, 224, FS.dense, idleCol)
		end
	end

	-- BUG-499: Always-visible dedicated HOME registration status row (never overwritten by scan mode)
	if sc.lblHomeStatus then
		local hr = THN.GetHomeRune()
		local homeStr = "HOME: " .. THN.FormatHomeRuneStatus()
		local homeCol
		if hr then
			homeCol = isLight and { r = 22, g = 125, b = 68 } or { r = 125, g = 240, b = 175 }
		else
			homeCol = isLight and { r = 176, g = 96, b = 14 } or { r = 255, g = 212, b = 95 }
		end
		SetFittedLabel(sc.lblHomeStatus, homeStr, 464, FS.dense, homeCol)
	end

	local rOn = (THN.Settings.RunwayGuideEnabled ~= false)
	if sc.btnRunwayToggle then
		StyleToggleBtn(sc.btnRunwayToggle, rOn, "primary", "ghost", rOn and "ON" or "OFF")
	end
	local activeCol = tostring(THN.Settings.RunwayGuideColor or "green")
	local shortColorLabels = {
		green   = { jp = "緑", en = "Grn" },
		cyan    = { jp = "青", en = "Cyn" },
		magenta = { jp = "桃", en = "Pnk" },
	}
	if sc.runwayColorBtns then
		for _, cKey in ipairs(THN.RUNWAY_COLOR_ORDER) do
			local cBtn = sc.runwayColorBtns[cKey]
			local scLbl = shortColorLabels[cKey]
			if cBtn and scLbl then
				local isSel  = (activeCol == cKey)
				local lblTxt = isEn and scLbl.en or scLbl.jp
				StyleToggleBtn(cBtn, isSel, "primary", "ghost", lblTxt)
			end
		end
	end

	THN.RefreshSettingsLogUI()
end

function THN.RefreshUI()
	if not THN.MainBuilt or not DoesWindowNameExist(THN.WIN_NAME) then return end
	local UI   = Artemis.UI
	local T    = Artemis.Theme
	local FS   = THN.FONT_SCALE
	local c    = THN.MainCtrls
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	THN.EnsureValidSelection()
	THN.EnsureValidPage(false)
	THN.RecomputeRouteCandidates()

	local enabled    = (THN.Settings.Enabled == true)
	local markerOn   = (THN.Settings.MarkerEnabled == true)
	local showCMap   = (THN.Settings.ShowCourseMap == true)
	local setWinOpen = DoesWindowNameExist(THN.SET_WIN_NAME) and WindowGetShowing(THN.SET_WIN_NAME)

	-- 1. Header & Context Toolbar Buttons
	StyleToggleBtn(c.btnPower, enabled, "primary", "ghost", enabled and "● ON" or "○ OFF")
	StyleToggleBtn(c.btnMarker, markerOn, "primary", "ghost", markerOn and (isEn and "Mk:ON" or "印:ON") or (isEn and "Mk:OFF" or "印:OFF"))

	local mCount = #THN.GroundMarkers
	if UI and UI.SetButtonText then
		UI.SetButtonText(c.btnGridClear, isEn and string.format("Clr:%d", mCount) or string.format("印消:%d", mCount))
	end

	StyleToggleBtn(c.btnCourseMap, showCMap, "primary", "ghost", showCMap and (isEn and "☑Map" or "☑羊皮紙") or (isEn and "☐Map" or "☐羊皮紙"))

	StyleToggleBtn(
		c.btnSettings,
		(THN.RuneScanMode or setWinOpen),
		"primary",
		"ghost",
		(THN.RuneScanMode or setWinOpen) and (isEn and "★Config" or "★設定") or (isEn and "Config" or "設定")
	)

	-- Count active / completed maps
	local totalMaps = #THN.MapEntries
	local doneMaps  = 0
	for _, e in ipairs(THN.MapEntries) do
		if e.completed then doneMaps = doneMaps + 1 end
	end
	local activeMaps = totalMaps - doneMaps

	local hasHome = (THN.GetHomeRune() ~= nil)
	StyleToggleBtn(c.btnHomeR, hasHome, "primary", "ghost")
	StyleToggleBtn(c.btnHomeG, hasHome, "primary", "ghost")
	StyleToggleBtn(c.btnHomeJ, hasHome, "primary", "ghost")

	-- 2. Clean Hero Card (Target Title + Dist Badge + 2-Line Route Guide)
	local selEntry, selIdx = THN.GetSelectedEntry()
	local px, py, _, pFacet = THN.GetPlayerPos()
	local showGlow = false
	local defaultCardBg = (T and T.Colors and T.Colors.BgCard) or { r = 20, g = 25, b = 34 }
	local selLvTag = selEntry and (THN.FormatLevelBadge(selEntry, isEn) .. " ") or ""
	local sameSubWorld = selEntry
		and (selEntry.facet == pFacet)
		and (pFacet ~= 5 or THN.IsEodonEntry(selEntry) == (py > 0 and py < 2400))

	local accentCol = { r = 135, g = 165, b = 205 }
	local badgeText = ""
	local badgeCol  = { r = 185, g = 215, b = 240 }

	if not enabled then
		SetFittedLabel(c.digMainLabel, isEn and "Navi is OFF — Click here or [○ OFF] to enable" or "ナビ停止中 — クリックで起動(ON)", 362, FS.bannerMain, { r = 240, g = 244, b = 250 })
		badgeText = "OFF"
		badgeCol  = { r = 165, g = 175, b = 190 }
		SetCardBackground(c.digCard, defaultCardBg, 0.96)
	elseif not selEntry then
		accentCol = { r = 245, g = 185, b = 55 }
		SetFittedLabel(c.digMainLabel, isEn and "No maps — Click [Scan] or withdraw from Locker" or "登録地図なし — [袋スキャン] かロッカーから取出", 362, FS.bannerMain, { r = 255, g = 220, b = 95 })
		badgeText = isEn and "Empty" or "0枚"
		badgeCol  = { r = 255, g = 215, b = 85 }
		SetCardBackground(c.digCard, defaultCardBg, 0.96)
	elseif selEntry.completed then
		accentCol = { r = 95, g = 220, b = 150 }
		SetFittedLabel(c.digMainLabel, string.format("#%d %s%s — %s", selIdx, selLvTag, THN.FormatDisplayTitle(selEntry, isEn), THN.GetEntryFacetDisplayName(selEntry)), 362, FS.bannerMain, { r = 165, g = 235, b = 190 })
		badgeText = isEn and "Done" or "掘出済"
		badgeCol  = { r = 135, g = 235, b = 175 }
		SetCardBackground(c.digCard, { r = 22, g = 34, b = 28 }, 0.96)
	elseif THN.IsEntryTattered(selEntry) then
		accentCol = { r = 245, g = 165, b = 85 }
		SetFittedLabel(c.digMainLabel, string.format("#%d %s%s — %s", selIdx, selLvTag, THN.FormatDisplayTitle(selEntry, isEn), THN.GetEntryFacetDisplayName(selEntry)), 362, FS.bannerMain, { r = 255, g = 215, b = 110 })
		badgeText = isEn and "Undecoded" or "未解読"
		badgeCol  = { r = 255, g = 175, b = 95 }
		SetCardBackground(c.digCard, { r = 36, g = 28, b = 16 }, 0.96)
	elseif not selEntry.x or not selEntry.y then
		accentCol = { r = 245, g = 195, b = 65 }
		SetFittedLabel(c.digMainLabel, string.format("#%d %s%s — %s", selIdx, selLvTag, THN.FormatDisplayTitle(selEntry, isEn), THN.GetEntryFacetDisplayName(selEntry)), 362, FS.bannerMain, { r = 255, g = 215, b = 85 })
		badgeText = isEn and "No Coords" or "座標なし"
		badgeCol  = { r = 255, g = 215, b = 85 }
		SetCardBackground(c.digCard, { r = 36, g = 30, b = 16 }, 0.96)
	elseif not sameSubWorld then
		accentCol = { r = 245, g = 140, b = 65 }
		local mapFName = THN.GetEntryFacetDisplayName(selEntry)
		SetFittedLabel(c.digMainLabel, string.format("#%d %s%s — %s", selIdx, selLvTag, THN.FormatDisplayTitle(selEntry, isEn), mapFName), 362, FS.bannerMain, { r = 255, g = 195, b = 110 })
		badgeText = isEn and "Other World" or "別ファセット"
		badgeCol  = { r = 255, g = 165, b = 85 }
		SetCardBackground(c.digCard, { r = 40, g = 24, b = 16 }, 0.96)
	else
		local dx   = selEntry.x - px
		local dy   = selEntry.y - py
		local dist = math.max(math.abs(dx), math.abs(dy))
		local digRange = (selEntry.kind == "nest") and THN.NEST_RANGE_DIST or THN.DIG_RANGE_DIST
		local mapFName = THN.GetEntryFacetDisplayName(selEntry)

		SetFittedLabel(c.digMainLabel, string.format("#%d %s%s — %s", selIdx, selLvTag, THN.FormatDisplayTitle(selEntry, isEn), mapFName), 362, FS.bannerMain, { r = 242, g = 246, b = 252 })
		if dist <= digRange then
			showGlow  = true
			accentCol = { r = 65, g = 245, b = 135 }
			badgeText = (selEntry.kind == "nest")
				and (isEn and "★In Range" or "★調査圏内")
				or (isEn and "★Dig Now!" or "★発掘圏内")
			badgeCol  = { r = 110, g = 255, b = 155 }
			SetCardBackground(c.digCard, { r = 14, g = 52, b = 30 }, 0.96)
		elseif dist <= 25 then
			accentCol = { r = 130, g = 235, b = 120 }
			local dirStr = THN.GetDirectionString(dx, dy)
			badgeText = isEn and string.format("%s %d", dirStr, dist) or string.format("%s %d歩", dirStr, dist)
			badgeCol  = { r = 255, g = 230, b = 95 }
			SetCardBackground(c.digCard, { r = 24, g = 38, b = 26 }, 0.96)
		else
			accentCol = { r = 85, g = 185, b = 255 }
			local dirStr = THN.GetDirectionString(dx, dy)
			badgeText = isEn and string.format("%s %d", dirStr, dist) or string.format("%s %d歩", dirStr, dist)
			badgeCol  = { r = 135, g = 225, b = 255 }
			SetCardBackground(c.digCard, defaultCardBg, 0.96)
		end
	end

	if c.lblHeroDistBadge then
		SetFittedLabel(c.lblHeroDistBadge, badgeText, 80, FS.sub, badgeCol)
	end
	if c.heroAccentBar and DoesWindowNameExist(c.heroAccentBar) then
		WindowSetTintColor(c.heroAccentBar, accentCol.r, accentCol.g, accentCol.b)
	end
	if c.arrivalGlow and DoesWindowNameExist(c.arrivalGlow) then
		WindowSetShowing(c.arrivalGlow, showGlow)
		if showGlow then WindowSetAlpha(c.arrivalGlow, 0.45) end
	end

	-- 3. 2-Line Nearest Teleport Guide (w = 446px)
	local cands = THN.CurrentCandidates or {}
	local activeCand, activeCIdx = THN.GetActiveCandidate()
	local circNums = { "①", "②", "③" }
	local txtMainCol = { r = 242, g = 246, b = 252 }
	local txtSubCol  = { r = 185, g = 205, b = 228 }

	if not selEntry then
		SetFittedLabel(c.teleLine1, isEn and "No map selected" or "地図が選択されていません", 444, FS.body, txtMainCol)
		SetFittedLabel(c.teleLine2, isEn and "Click [Scan] or withdraw a map from Davies' Locker." or "[袋スキャン] またはロッカー取出で最寄りルートを自動計算します", 444, FS.dense, txtSubCol)
	elseif not selEntry.x or not selEntry.y then
		SetFittedLabel(c.teleLine1, isEn and "Coordinates not set yet" or "座標が未設定です", 444, FS.body, txtMainCol)
		SetFittedLabel(c.teleLine2, isEn and "Click [Op], then Ctrl+Click on World Map to set coords." or "[開] で地図を開き全体マップを Ctrl+左クリックで座標登録できます", 444, FS.dense, txtSubCol)
	elseif not enabled then
		local previewCands, previewZone = THN.FindNearestTeleports(selEntry, 3)
		if #previewCands > 0 then
			local c1 = previewCands[1]
			local fName = THN.GetEntryFacetDisplayName(selEntry)
			local selSex = THN.FormatSextantShort(selEntry.x, selEntry.y, selEntry.facet)
			local c1Sex  = THN.FormatSextantShort(c1.x, c1.y, c1.facet or selEntry.facet)
			SetFittedLabel(c.teleLine1, string.format("① [%s] %s — %sへ %d歩", c1.devShort, c1.name, c1.dirFromSpot, c1.effDist), 444, FS.body, txtMainCol)
			SetFittedLabel(c.teleLine2, string.format("%s ｜ 座標(%s) ｜ 転送先(%s)から%sへ%d歩", previewZone or fName, selSex, c1Sex, c1.dirFromSpot, c1.directDist), 444, FS.dense, txtSubCol)
		else
			SetFittedLabel(c.teleLine1, isEn and "Click [○ OFF] above to start Navi" or "上部の [○ OFF] でナビを起動してください", 444, FS.body, txtMainCol)
			SetFittedLabel(c.teleLine2, isEn and "Configure travel devices & scan runes in [Config]." or "[設定] で転送装置やルーン読取を行えます", 444, FS.dense, txtSubCol)
		end
	elseif #cands == 0 then
		local fName = THN.GetEntryFacetDisplayName(selEntry)
		local _, zJP = THN.GetLandZone(selEntry.facet or 1, selEntry.x, selEntry.y)
		local selSex = THN.FormatSextantShort(selEntry.x, selEntry.y, selEntry.facet)
		SetFittedLabel(c.teleLine1, isEn and "No reachable travel point found" or "徒歩で到達可能な転送先が見つかりません", 444, FS.body, txtMainCol)
		SetFittedLabel(c.teleLine2, string.format("%s (%s) — [設定] で転送装置を追加してください", zJP ~= "" and zJP or fName, selSex), 444, FS.dense, txtSubCol)
	else
		local fName = THN.GetEntryFacetDisplayName(selEntry)
		local cPrimary = activeCand or cands[1]
		local pNum = circNums[activeCIdx or 1] or "①"
		local selSex = THN.FormatSextantShort(selEntry.x, selEntry.y, selEntry.facet)
		local cpSex  = THN.FormatSextantShort(cPrimary.x, cPrimary.y, cPrimary.facet or selEntry.facet)
		SetFittedLabel(c.teleLine1, string.format("%s [%s] %s — %sへ %d歩", pNum, cPrimary.devShort, cPrimary.name, cPrimary.dirFromSpot, cPrimary.effDist), 444, FS.body, txtMainCol)
		local noteStr = cPrimary.note and (" " .. cPrimary.note) or ""
		SetFittedLabel(c.teleLine2, string.format("%s ｜ 座標(%s) ｜ 転送先(%s)から%sへ%d歩%s", THN.CurrentZoneJP ~= "" and THN.CurrentZoneJP or fName, selSex, cpSex, cPrimary.dirFromSpot, cPrimary.directDist, noteStr), 444, FS.dense, txtSubCol)
	end

	local canRune = (activeCand ~= nil and activeCand.rune ~= nil)
	local canSay  = (activeCand ~= nil and activeCand.cmd ~= nil and activeCand.cmd ~= "")
	SetIconActionEnabled(c.btnRecall,  c.iconRecall,  c.badgeRecall,  canRune)
	SetIconActionEnabled(c.btnGate,    c.iconGate,    c.badgeGate,    canRune)
	SetIconActionEnabled(c.btnJourney, c.iconJourney, c.badgeJourney, canRune)
	SetIconActionEnabled(c.btnSay,     c.iconSay,     c.badgeSay,     canSay)

	-- 4. List Summary
	if THN.PendingLocker then
		SetFittedLabel(c.lblPageSummary, isEn and "Locker pending -> Scan" or "ロッカー待機中 → 袋スキャン", 178, FS.sub, { r = 110, g = 240, b = 255 })
	else
		local sumStr = isEn
			and string.format("Maps %d (%d / %d)", totalMaps, activeMaps, doneMaps)
			or string.format("地図 %d (未%d / 済%d)", totalMaps, activeMaps, doneMaps)
		SetFittedLabel(c.lblPageSummary, sumStr, 178, FS.sub, txtSubCol)
	end
	WindowSetShowing(c.lblEmptyList, totalMaps == 0)

	local totalPages = THN.GetTotalPages()
	local curPage    = THN.CurrentPage
	local startIdx   = (curPage - 1) * THN.ROWS_PER_PAGE + 1

	for r = 1, THN.ROWS_PER_PAGE do
		local row   = THN.RowPool[r]
		local eIdx  = startIdx + r - 1
		local entry = THN.MapEntries[eIdx]
		row.entry   = entry

		if not entry then
			WindowSetShowing(row.selBtn, false)
			WindowSetShowing(row.btnOpen, false)
			WindowSetShowing(row.btnDig, false)
			WindowSetShowing(row.btnDel, false)
			if row.rowDiv then WindowSetShowing(row.rowDiv, false) end
		else
			WindowSetShowing(row.selBtn, true)
			WindowSetShowing(row.btnOpen, true)
			WindowSetShowing(row.btnDig, true)
			WindowSetShowing(row.btnDel, true)
			if row.rowDiv then WindowSetShowing(row.rowDiv, true) end

			local isSel = (entry.id == THN.SelectedMapId)
			local rowSameSubWorld = (entry.facet == pFacet)
				and (pFacet ~= 5 or THN.IsEodonEntry(entry) == (py > 0 and py < 2400))
			local rowDist = (entry.x and entry.y) and math.max(math.abs(entry.x - px), math.abs(entry.y - py)) or nil
			local isArrived = enabled and (not entry.completed) and (rowDist ~= nil) and rowSameSubWorld and (rowDist <= THN.ARRIVAL_DIST)

			if row.navBar and DoesWindowNameExist(row.navBar) then
				WindowSetShowing(row.navBar, isSel or isArrived)
				if isArrived then
					WindowSetTintColor(row.navBar, 90, 245, 145)
				else
					WindowSetTintColor(row.navBar, 95, 195, 255)
				end
			end

			-- Frameless flat row visuals (transparent borders; subtle hover & left 3px NavBar)
			if isSel then
				SetRowSelectButtonVisual(
					row.selBtn,
					{ r = 36,  g = 64,  b = 98,  a = 0.88 },
					{ r = 0,   g = 0,   b = 0,   a = 0.0  },
					{ r = 46,  g = 78,  b = 118, a = 0.94 },
					{ r = 0,   g = 0,   b = 0,   a = 0.0  }
				)
			elseif isArrived then
				SetRowSelectButtonVisual(
					row.selBtn,
					{ r = 64,  g = 52,  b = 14,  a = 0.86 },
					{ r = 0,   g = 0,   b = 0,   a = 0.0  },
					{ r = 80,  g = 66,  b = 18,  a = 0.92 },
					{ r = 0,   g = 0,   b = 0,   a = 0.0  }
				)
			elseif entry.completed then
				SetRowSelectButtonVisual(
					row.selBtn,
					{ r = 18, g = 20, b = 26, a = 0.25 },
					{ r = 0,  g = 0,  b = 0,  a = 0.0  },
					{ r = 28, g = 32, b = 42, a = 0.65 },
					{ r = 0,  g = 0,  b = 0,  a = 0.0  }
				)
			else
				SetRowSelectButtonVisual(
					row.selBtn,
					{ r = 20, g = 26, b = 36, a = 0.08 },
					{ r = 0,  g = 0,  b = 0,  a = 0.0  },
					{ r = 30, g = 44, b = 66, a = 0.72 },
					{ r = 0,  g = 0,  b = 0,  a = 0.0  }
				)
			end

			local badgeTxt = isSel and string.format("★#%d", eIdx) or string.format("#%d", eIdx)
			local badgeCol = entry.completed
				and { r = 145, g = 150, b = 160 }
				or (isSel and { r = 135, g = 235, b = 255 } or { r = 255, g = 215, b = 55 })
			SetFittedLabel(row.lblBadge, badgeTxt, 34, FS.sub, badgeCol)

			local lvTxt = THN.FormatLevelBadge(entry, isEn)
			local lvCol
			if entry.completed then
				lvCol = { r = 145, g = 150, b = 160 }
			elseif entry.kind == "nest" then
				lvCol = isSel and { r = 255, g = 230, b = 120 } or { r = 255, g = 195, b = 85 }
			else
				lvCol = isSel and { r = 145, g = 238, b = 255 } or { r = 125, g = 210, b = 250 }
			end
			if row.lblLevel then
				SetFittedLabel(row.lblLevel, lvTxt, 46, FS.dense, lvCol)
			end

			local titleCol = entry.completed
				and { r = 150, g = 155, b = 165 }
				or (isSel and { r = 255, g = 248, b = 200 } or { r = 236, g = 242, b = 248 })
			SetFittedLabel(row.lblTitle, THN.FormatDisplayTitle(entry, isEn), 178, FS.sub, titleCol)

			local fName = THN.GetEntryFacetDisplayName(entry)
			local coordCol = entry.completed
				and { r = 140, g = 145, b = 155 }
				or (isSel and { r = 205, g = 240, b = 255 } or { r = 185, g = 222, b = 248 })
			SetFittedLabel(row.lblCoords, fName, 66, FS.dense, coordCol)

			local stStr, stCol
			local rowSex = (entry.x and entry.y) and THN.FormatSextantShort(entry.x, entry.y, entry.facet) or ""
			if entry.completed then
				stStr = isEn and "Done" or "掘出済"
				stCol = { r = 145, g = 150, b = 160 }
			elseif entry.kind == "sos" then
				if entry.x and entry.y then
					stStr = isEn and string.format("XY(%s)", rowSex) or string.format("座標(%s)", rowSex)
					stCol = isArrived and { r = 90, g = 255, b = 135 } or { r = 115, g = 235, b = 180 }
				else
					stStr = isEn and "Unread" or "未開封"
					stCol = { r = 255, g = 220, b = 95 }
				end
			elseif THN.IsEntryTattered(entry) then
				if entry.x and entry.y then
					stStr = isEn and string.format("Undec(%s)", rowSex) or string.format("未解読(%s)", rowSex)
				else
					stStr = isEn and "Undecoded" or "未解読"
				end
				stCol = { r = 255, g = 165, b = 95 }
			elseif entry.x and entry.y then
				stStr = isEn and string.format("Decoded(%s)", rowSex) or string.format("解読済(%s)", rowSex)
				stCol = isArrived and { r = 90, g = 255, b = 135 } or { r = 115, g = 235, b = 180 }
			else
				stStr = isEn and "Decoded(NoXY)" or "解読済(座標なし)"
				stCol = { r = 255, g = 220, b = 95 }
			end
			SetFittedLabel(row.lblStatus, stStr, 112, FS.dense, stCol)
		end
	end

	-- 5. Page-Switching Controls
	SetFittedLabel(c.lblPageNum, string.format("%d / %d", curPage, totalPages), 68, FS.sub, txtSubCol)
	SetButtonVisualEnabled(c.btnPrevPage, curPage > 1, "ghost")
	SetButtonVisualEnabled(c.btnNextPage, curPage < totalPages, "ghost")
end
----------------------------------------------------------------
-- 16. Public Window / Mode Controls & Lifecycle Hooks
----------------------------------------------------------------
function THN.SetEnabled(flag, silent)
	THN.Settings.Enabled = (flag == true)
	if not THN.Settings.Enabled then
		THN.AutoQueryMapQueue = {}
		THN.PendingQueryMapId = 0
		THN._FollowUpScanQueued = false
		THN._NearMapId = nil
		THN._NearOplAccum = 0
		-- BUG-236: Purge queued full-bag scans (-1 / -2) and immediately release pinned OPL maps when turning OFF
		if THN.PendingDigChecks and #THN.PendingDigChecks > 0 then
			for i = #THN.PendingDigChecks, 1, -1 do
				local chk = THN.PendingDigChecks[i]
				if chk and (chk.itemId == -1 or chk.itemId == -2) then
					table.remove(THN.PendingDigChecks, i)
				end
			end
		end
		if THN.SyncPinnedOplMaps then
			THN.SyncPinnedOplMaps({})
		end
		if THN.HideRunwayGuide then THN.HideRunwayGuide(true) end
		if DoesWindowNameExist(THN.GROUND_FX_WIN) then
			WindowSetShowing(THN.GROUND_FX_WIN, false)
		end
	else
		THN.RunwayPaused = false
	end
	THN.SaveAllSettings()
	if THN.Settings.Enabled and #THN.MapEntries == 0 then
		THN.ScanBagsForMaps(true, false)
	end
	THN.RecomputeRouteCandidates()
	THN.RefreshUI()
	THN.RefreshOpenContainers()
	THN.SyncHotbarHighlights()
	if not silent then
		if THN.Settings.Enabled then
			THN.NotifyChat("トレハン地図ナビを【起動:ON】にしました。")
		else
			THN.NotifyChat("トレハン地図ナビを【停止:OFF】にしました。")
		end
	end
end

function THN.ToggleRuneScanMode()
	THN.RuneScanMode             = not THN.RuneScanMode
	THN.AtlasAutoScan            = nil
	THN.FinishedAtlasBooks       = {}
	THN.LastAnnouncedRunebookSig = ""
	THN.LastPolledRunebookSig    = ""

	if not THN.RuneScanMode then
		THN.AddScanLog("info", string.format("■ ルーン読み取りモードを終了しました（現在 %d 個のルーン座標を記憶中）", #THN.RuneEntries), true)
		THN.SetScanStatus(
			"idle",
			string.format("■ 読み取りメッセージ: ルーン読み取りを終了しました（合計 %d 個記憶中）", #THN.RuneEntries),
			"新しく本を読み取る時は上の [ルーン読取:開始] を押してから本を開いてください。",
			"記憶したルーンはナビ画面の [Recall] [Gate] [Journey] や自宅 [R][G][J] からワンクリックで使用できます。"
		)
		THN.NotifyChat(string.format("ルーン読み取りを【終了】しました（現在 %d 個のルーン座標を記憶中）。", #THN.RuneEntries))
	else
		THN.Settings.Devices.runebook = true
		THN.Settings.Devices.atlas    = true
		THN.SaveAllSettings()
		pcall(THN.RefreshBackpackBooksCache, true)
		THN.LogAutoFollow = true
		THN.SettingsLogExpanded = true
		if THN.ApplySettingsWindowLayout then
			pcall(THN.ApplySettingsWindowLayout)
		end
		THN.AddScanLog("complete", "★ ルーン読み取りモードを開始しました — ルーンブックまたはルニックアトラスを開いてください", true)

		THN.SetScanStatus(
			"reading",
			"★ 【ルーン読取モード実行中！】 今すぐ本をダブルクリックして開いてください",
			"・ルーンブック: 開くだけで16箇所すべて一括読み取り完了！",
			"・ルニックアトラス: 開くだけで1ページ目から全ページ自動クリック読み取りします"
		)
		THN.NotifyChat("★ルーン読み取りを【開始】しました！ルーンブックまたはルニックアトラスを開いてください。")

		-- If a Runebook or Runic Atlas is already open right now, scan whichever one is open (never both at once!)
		local RB = Artemis and Artemis.RunebookManager
		local scannedAny = false
		if RB then
			local atState = RB.AtlasState
			local rbState = RB.RunebookState
			local atOpen = atState and (
				(atState.rawWindowName and atState.rawWindowName ~= "" and DoesWindowNameExist(atState.rawWindowName))
				or (atState.winName and atState.winName ~= "" and DoesWindowNameExist(atState.winName) and WindowGetShowing(atState.winName))
			)
			local rbOpen = rbState and (
				(rbState.rawWindowName and rbState.rawWindowName ~= "" and DoesWindowNameExist(rbState.rawWindowName))
				or (rbState.winName and rbState.winName ~= "" and DoesWindowNameExist(rbState.winName) and WindowGetShowing(rbState.winName))
			)
			if atOpen and (not rbOpen or (THN.LastUsedAtlasTime or -999) >= (THN.LastUsedBookTime or -999)) then
				pcall(THN.OnAtlasStateUpdated, atState)
				scannedAny = true
			elseif rbOpen then
				pcall(THN.OnRunebookStateUpdated, rbState)
				scannedAny = true
			end
		end
		if not scannedAny then
			pcall(THN.ScanOpenLegacyRunebooks, false)
		end
	end

	THN.RecomputeRouteCandidates()
	THN.RefreshSettingsUI()
	THN.RefreshUI()
end

function THN.ShowWindow()
	THN.BuildMainWindow()
	THN.Settings.WindowOpen = true
	THN.SaveAllSettings()
	if DoesWindowNameExist(THN.WIN_NAME) then
		WindowSetShowing(THN.WIN_NAME, true)
		THN.ApplyWindowLockVisuals()
		if THN.ApplyWindowScale then THN.ApplyWindowScale("main", true) end
	end
	-- BUG-236: Never auto-scan backpack or schedule delayed bag scan while Navi is OFF
	if THN.Settings.Enabled then
		if #THN.MapEntries == 0 then
			THN.ScanBagsForMaps(true, false)
		else
			THN.RefreshUI()
			-- BUG-007: Schedule a 1.0s silent OPL re-verify so stale completed flags auto-heal
			THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = -1, delay = 1.0 }
		end
	else
		THN.RefreshUI()
	end
	THN.SyncHotbarHighlights()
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

function THN.OpenSettingsWindow()
	THN.BuildSettingsWindow()
	if DoesWindowNameExist(THN.SET_WIN_NAME) then
		if THN.ApplySettingsWindowLayout then THN.ApplySettingsWindowLayout() end
		WindowSetShowing(THN.SET_WIN_NAME, true)
		if THN.ApplyWindowScale then THN.ApplyWindowScale("set", true) end
	end
	THN.RefreshSettingsUI()
	THN.RefreshUI()
end

function THN.HideSettingsWindow()
	if DoesWindowNameExist(THN.SET_WIN_NAME) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			pcall(Artemis.UI.SaveWindowPos, THN.SET_WIN_NAME)
		end
		WindowSetShowing(THN.SET_WIN_NAME, false)
	end
	THN.RefreshUI()
end

function THN.ToggleSettings()
	if DoesWindowNameExist(THN.SET_WIN_NAME) and WindowGetShowing(THN.SET_WIN_NAME) then
		THN.HideSettingsWindow()
	else
		THN.OpenSettingsWindow()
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
			if HotbarSystem.SetSlotAlert then
				HotbarSystem.SetSlotAlert(element, false)
			elseif DoesWindowNameExist(element .. "Alert") then
				WindowSetShowing(element .. "Alert", false)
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
		title = "トレハン地図ナビ",
		order = 28,
	}, {
		{
			key       = "Enabled",
			label     = "① トレハン地図ナビを起動(ON)にする",
			shortDesc = "経路案内・地面マーカー・バッグ内地図強調の全体ON/OFF",
			desc      = "ONにすると宝の地図・竜の巣・SOSの座標解析、最寄り転送先案内、地面マーカー表示、バッグ内の地図色強調を行います。",
			type      = "boolean",
			default   = false,
			onChange  = function(val) THN.SetEnabled(val == true) end,
		},
		{
			key       = "MarkerEnabled",
			label     = "② 地面タイルマーカー表示 (マーク:ON)",
			shortDesc = "宝地点の緑タイル印および掘った箇所の番号印を表示",
			desc      = "目的地の地面タイルと発掘試行箇所にクリックスルーのアイソメトリック印を表示します。",
			type      = "boolean",
			default   = true,
			onChange  = function(val)
				THN.SetMarkerEnabled(val == true)
			end,
		},
		{
			key       = "ShowCourseMap",
			label     = "③ 宝の地図も開く",
			shortDesc = "地図ダブルクリック時にUO標準の地図ウィンドウも表示",
			desc      = "OFFにすると、座標取得済みの宝の地図を開いた際に標準の羊皮紙ウィンドウを自動で閉じます。",
			type      = "boolean",
			default   = true,
			onChange  = function(val)
				THN.Settings.ShowCourseMap = (val == true)
				THN.SaveAllSettings()
				THN.RefreshUI()
			end,
		},
	})
end

function THN.ApplyTheme()
	local UI = Artemis and Artemis.UI
	if THN.MainBuilt and DoesWindowNameExist(THN.WIN_NAME) then
		if UI and UI.RefreshWindowButtonColors then
			UI.RefreshWindowButtonColors(THN.WIN_NAME, true)
		end
		THN.ApplyWindowLockVisuals()
		THN.RefreshUI()
	end
	if THN.SettingsBuilt and DoesWindowNameExist(THN.SET_WIN_NAME) then
		if UI and UI.RefreshWindowButtonColors then
			UI.RefreshWindowButtonColors(THN.SET_WIN_NAME, true)
		end
		THN.RefreshSettingsUI()
	end
end

function THN.Initialize()
	if THN.Initialized then return end
	THN.Initialized = true

	THN.LoadAllSettingsAndData()
	THN.RegisterSettingsSchema()
	THN.RegisterActionData()
	THN.InstallHooks()
	if Artemis and Artemis.Theme and Artemis.Theme.RegisterListener then
		Artemis.Theme.RegisterListener("TreasureHuntNavi", THN.ApplyTheme)
	end

	for _, xWin in ipairs({ THN.EVENT_WIN, THN.DIG_CLICK_WIN, THN.PROBE_WIN, THN.OVERLAY_WIN, THN.GROUND_FX_WIN, THN.RUNWAY_WIN }) do
		if not DoesWindowNameExist(xWin) then
			pcall(CreateWindow, xWin, true)
		end
	end
	THN.ClearGroundMarkers(true)
	if DoesWindowNameExist(THN.DIG_CLICK_WIN) and SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowRegisterEventHandler(THN.DIG_CLICK_WIN, SystemData.Events.L_BUTTON_UP_PROCESSED, "TreasureHuntNavi.OnDigGroundLButtonUp")
	end
	if DoesWindowNameExist(THN.GROUND_FX_WIN) then
		WindowSetShowing(THN.GROUND_FX_WIN, false)
	end
	if DoesWindowNameExist(THN.RUNWAY_WIN) then
		WindowSetShowing(THN.RUNWAY_WIN, false)
	end
	if DoesWindowNameExist(THN.EVENT_WIN) and SystemData and SystemData.Events then
		if SystemData.Events.TEXT_ARRIVED then
			WindowRegisterEventHandler(THN.EVENT_WIN, SystemData.Events.TEXT_ARRIVED, "TreasureHuntNavi.OnTextArrived")
		end
		if SystemData.Events.TARGET_CURSOR then
			WindowRegisterEventHandler(THN.EVENT_WIN, SystemData.Events.TARGET_CURSOR, "TreasureHuntNavi.OnTargetCursor")
		end
	end

	THN.RecomputeRouteCandidates()
	if THN.Settings.WindowOpen then
		THN.ShowWindow()
	end
end

function THN.OnCharacterSettingsReady()
	THN.LoadAllSettingsAndData()
	-- BUG-236: Keep OFF on login and do NOT schedule automatic bag/OPL scans
	THN.Settings.Enabled = false
	if THN._NeedsV3Resave then
		THN._NeedsV3Resave = nil
		THN.SavePersistentData()
	end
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
	THN.Clock = (THN.Clock or 0) + dt

	-- Ensure late-loaded globals (MapWindow / OverheadText / UserActionUseItem) are hooked even if loaded after THN
	if (not THN._OrigMapOnLButtonDown and MapWindow and type(MapWindow.MapOnLButtonDown) == "function")
		or (not THN._OrigShowOverheadText and OverheadText and type(OverheadText.ShowOverheadText) == "function")
		or (not THN._OrigUserActionUseItem and type(UserActionUseItem) == "function")
	then
		THN.HooksInstalled = false
		THN.InstallHooks()
	end

	-- BUG-236: Zero-overhead (0.00ms) idle fast-path when Navi is OFF and no manual/standalone work is active
	if not THN.Settings.Enabled then
		local hasActiveWork = (THN.PendingCast ~= nil)
			or (THN.AtlasAutoScan ~= nil)
			or (THN.RuneScanMode == true)
			or (THN.PendingGroundDig ~= nil)
			or (THN.StandaloneDigWatch ~= nil)
			or (THN.GroundMarkers and #THN.GroundMarkers > 0)
			or (THN.PendingDigChecks and #THN.PendingDigChecks > 0)
			or (THN.PendingLockers and #THN.PendingLockers > 0)
			or (THN.PendingLocker ~= nil)
			or (THN.PendingAutoTargetMap ~= nil)
			or (THN.PendingDigFallback ~= nil)
			or ((THN.PendingQueryMapId or 0) ~= 0)
			or ((THN.PendingDigExpire or 0) > 0)
			or (THN.PinnedOplMapIds ~= nil and next(THN.PinnedOplMapIds) ~= nil)
		if not hasActiveWork then
			return
		end
	end

	-- 1. Step async Runic Atlas scanner & pending cast timeout (+ safety poll for open Runebooks during RuneScanMode)
	THN.StepBookScan(dt)
	if THN.RuneScanMode and not THN.AtlasAutoScan then
		THN.RuneScanPollAccum = (THN.RuneScanPollAccum or 0) + dt
		if THN.RuneScanPollAccum >= 0.35 then
			THN.RuneScanPollAccum = 0
			local RB = Artemis and Artemis.RunebookManager
			if RB and RB.RunebookState and RB.RunebookState.winName and DoesWindowNameExist(RB.RunebookState.winName) and WindowGetShowing(RB.RunebookState.winName) then
				THN.OnRunebookStateUpdated(RB.RunebookState, false, true)
			else
				THN.ScanOpenLegacyRunebooks(false, true)
			end
		end
	else
		THN.RuneScanPollAccum = 0
	end

	-- 2. Step automatic Dragon's Nest / overhead coordinate query queue (BUG-006: wait for PendingQueryMapId == 0!)
	if THN.Settings.Enabled and THN.AutoQueryMapQueue and #THN.AutoQueryMapQueue > 0 then
		if (THN.PendingQueryMapId or 0) == 0 and THN.Clock >= (THN.AutoQueryNextTime or 0) then
			local hasCursor = WindowData and WindowData.Cursor and WindowData.Cursor.target == true
			if not hasCursor and UserActionUseItem then
				local nextMapId = table.remove(THN.AutoQueryMapQueue, 1)
				local qEntry = nextMapId and THN.MapById[nextMapId] or nil
				if qEntry and not qEntry.completed and (not qEntry.x or not qEntry.y) then
					THN.PendingQueryMapId   = nextMapId
					THN.PendingQueryTime    = THN.Clock
					THN.SuppressCourseMapTime = THN.Clock + 4.0
					pcall(UserActionUseItem, nextMapId, false)
					THN.AutoQueryNextTime   = THN.Clock + 1.25
				else
					THN.AutoQueryNextTime   = THN.Clock + 0.05
				end
			else
				THN.AutoQueryNextTime = THN.Clock + 0.50
			end
		end
	end
	if (THN.PendingQueryMapId or 0) ~= 0 and (THN.Clock - (THN.PendingQueryTime or 0)) > 4.0 then
		THN.PendingQueryMapId = 0
	end

	-- 3. Expire pending locker / dig timers
	if THN.PendingLockers and #THN.PendingLockers > 0 then
		local expiredAny = false
		for i = #THN.PendingLockers, 1, -1 do
			local pl = THN.PendingLockers[i]
			pl.expireAt = (pl.expireAt or 0) - dt
			if pl.expireAt <= 0 then
				table.remove(THN.PendingLockers, i)
				expiredAny = true
			end
		end
		THN.PendingLocker = THN.PendingLockers[1]
		if expiredAny then
			THN.RefreshUI()
		end
	elseif THN.PendingLocker then
		THN.PendingLocker.expireAt = (THN.PendingLocker.expireAt or 0) - dt
		if THN.PendingLocker.expireAt <= 0 then
			THN.PendingLocker = nil
			THN.RefreshUI()
		end
	end
	if THN.PendingAutoTargetMap and THN.TryConsumeAutoTargetMap then
		THN.TryConsumeAutoTargetMap(false)
	end
	if THN.PendingDigFallback then
		local fb = THN.PendingDigFallback
		local hasCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
		if hasCursor then
			THN.PendingDigFallback = nil
		elseif (THN.Clock or 0) >= (fb.triggerAt or 0) then
			THN.PendingDigFallback = nil
			if type(fb.run) == "function" then
				pcall(fb.run)
			end
		end
	end
	if THN.PendingGroundDig then
		local pg = THN.PendingGroundDig
		local hasCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
		if not THN.PendingAutoTargetMap and hasCursor then
			pg.sawGroundCursor = true
		end
		if pg.candidate then
			if (THN.Clock or 0) >= (pg.candidate.commitAt or 0) then
				THN.CommitPendingGroundDig()
			end
		elseif pg.sawGroundCursor and not hasCursor then
			-- Cursor closed without world click (ESC / Right-click cancel) -> drop after brief grace
			pg.cancelAt = pg.cancelAt or ((THN.Clock or 0) + 0.75)
			if (THN.Clock or 0) >= pg.cancelAt then
				THN.PendingGroundDig = nil
			end
		elseif (THN.Clock or 0) >= (pg.expireAt or 0) then
			THN.PendingGroundDig = nil
		end
	end
	if THN.PendingDigExpire and THN.PendingDigExpire > 0 then
		THN.PendingDigExpire = THN.PendingDigExpire - dt
		if THN.PendingDigExpire <= 0 then
			THN.PendingDigMapId = nil
		end
	end

	-- 4. Process delayed post-dig / post-locker / OPL follow-up checks
	if #THN.PendingDigChecks > 0 then
		for i = #THN.PendingDigChecks, 1, -1 do
			local chk = THN.PendingDigChecks[i]
			chk.delay = (chk.delay or 0) - dt
			if chk.delay <= 0 then
				table.remove(THN.PendingDigChecks, i)
				if chk.itemId == -2 then
					THN._FollowUpScanQueued = false
					-- BUG-236: Never trigger delayed full-bag scans once Navi is OFF
					if THN.Settings.Enabled then
						THN.ScanBagsForMaps(true, chk.autoQuery == true, chk.pruneMissing == true)
					end
				elseif chk.itemId == -1 then
					if THN.Settings.Enabled then
						THN.ScanBagsForMaps(true, false)
					end
				elseif chk.itemId and chk.itemId > 0 then
					local curEntry = THN.MapById and THN.MapById[chk.itemId]
					if chk.verifyCompleted and curEntry and curEntry.completed then
						-- Already confirmed completed; skip redundant reopen/verify
					elseif chk.verifyCompleted and chk.phase == "reopen" then
						-- Step A: Force C++ WindowData.ItemProperties reopen (internally touches the map)
						-- [BUG-050] Inspect already-arrived live OPL BEFORE calling reopen so delayed packets are never discarded
						local preLive = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[chk.itemId]
						if preLive then
							THN.OnLiveObjectPropsObserved(chk.itemId, preLive)
						end
						if curEntry and curEntry.completed then
							-- Already completed via live OPL
						else
							if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
								pcall(ItemProperties.InvalidateObjectPropsCache, chk.itemId, "reopen")
							elseif WindowData and WindowData.ItemProperties then
								if UnregisterWindowData and WindowData.ItemProperties[chk.itemId] then
									pcall(UnregisterWindowData, WindowData.ItemProperties.Type, chk.itemId)
								end
								if RegisterWindowData then
									pcall(RegisterWindowData, WindowData.ItemProperties.Type, chk.itemId)
								end
							end
							THN.PendingDigChecks[#THN.PendingDigChecks + 1] = {
								itemId          = chk.itemId,
								delay           = 0.35,
								verifyCompleted = true,
								phase           = "verify",
							}
						end
					else
						-- Step B: Verify freshly fetched OPL for TID 1041507 ("Completed by")
						local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[chk.itemId]
						local ot = oInfo and tonumber(oInfo.objectType) or 5356
						local prevDone = curEntry and curEntry.completed
						local updated = THN.InspectAndUpsertMapItem(chk.itemId, ot)
						if chk.verifyCompleted and updated and updated.completed and not prevDone then
							local liveIp = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[chk.itemId]
							local digger = ExtractCompletedByName(liveIp) or updated.completedBy
							THN.OnMapCompleted(updated, digger)
						end
						THN.RefreshUI()
						THN.RefreshOpenContainers()
					end
				end
			end
		end
	end

	-- 4A. BUG-043: Standalone Navi-OFF lightweight OPL completion watch for silent treasure chest spawns
	if THN.StandaloneDigWatch then
		local sw  = THN.StandaloneDigWatch
		local now = THN.Clock or 0
		if (not sw.mapId or sw.mapId <= 0)
			or now >= (sw.expireAt or 0)
			or (#(THN.GroundMarkers or {}) == 0 and THN.PendingGroundDig == nil)
		then
			THN.StandaloneDigWatch = nil
		elseif now >= (sw.nextProbeAt or 0) then
			if sw.phase == "reopen" then
				-- [BUG-050] Check live OPL before reopen
				if THN.HasCompletedOplOnItem(sw.mapId) then
					THN.StandaloneDigWatch = nil
					THN.ClearGroundMarkers(true)
				else
					if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
						pcall(ItemProperties.InvalidateObjectPropsCache, sw.mapId, "reopen")
					elseif WindowData and WindowData.ItemProperties then
						if UnregisterWindowData and WindowData.ItemProperties[sw.mapId] then
							pcall(UnregisterWindowData, WindowData.ItemProperties.Type, sw.mapId)
						end
						if RegisterWindowData then
							pcall(RegisterWindowData, WindowData.ItemProperties.Type, sw.mapId)
						end
					end
					sw.phase       = "verify"
					sw.nextProbeAt = now + 0.35
				end
			else
				if THN.HasCompletedOplOnItem(sw.mapId) then
					THN.ClearGroundMarkers(true)
				else
					sw.phase       = "reopen"
					sw.nextProbeAt = now + 2.5
				end
			end
		end
	end

	-- 4B. BUG-036, BUG-050, BUG-236 & BUG-576: Throttle OPL pin / DoesPlayerHaveItem pass to 0.25s with reused buffers
	local needOplPinPass = (THN.Settings.Enabled == true)
		or (THN.PendingDigMapId and THN.PendingDigMapId > 0 and (THN.PendingDigExpire or 0) > 0)
		or (THN.StandaloneDigWatch ~= nil)
		or (THN.PinnedOplMapIds ~= nil and next(THN.PinnedOplMapIds) ~= nil)
	if needOplPinPass then
		THN._OplPinAccum = (THN._OplPinAccum or 0.25) + dt
		if THN._OplPinAccum >= 0.25 then
			local pinDt = THN._OplPinAccum
			THN._OplPinAccum = 0
			local px, py, _, pFacet = THN.GetPlayerPos()
			local pIsEodon = (pFacet == 5 and py > 0 and py < 2480)
			THN._WantPinnedBuf = THN._WantPinnedBuf or {}
			THN._NearIdsBuf    = THN._NearIdsBuf    or {}
			local wantPinned = THN._WantPinnedBuf
			local nearIds    = THN._NearIdsBuf
			for k in pairs(wantPinned) do wantPinned[k] = nil end
			for i = #nearIds, 1, -1 do nearIds[i] = nil end
			if THN.Settings.Enabled then
				for _, e in ipairs(THN.MapEntries or {}) do
					if e and not e.completed and e.x and e.y and e.facet == pFacet
						and (pFacet ~= 5 or THN.IsEodonEntry(e) == pIsEodon)
						and (not DoesPlayerHaveItem or DoesPlayerHaveItem(e.id) == true)
					then
						local d = math.max(math.abs(e.x - px), math.abs(e.y - py))
						if d <= 20 then
							wantPinned[e.id] = true
							nearIds[#nearIds + 1] = e.id
						elseif d <= 24 and THN.PinnedOplMapIds and THN.PinnedOplMapIds[e.id] then
							-- Hysteresis (20 -> 24 tiles) to avoid churn while kiting guardians
							wantPinned[e.id] = true
						end
					end
				end
			end
			if THN.PendingDigMapId and THN.PendingDigMapId > 0 and (THN.PendingDigExpire or 0) > 0 then
				local pe = THN.MapById and THN.MapById[THN.PendingDigMapId]
				if not pe or not pe.completed then
					wantPinned[THN.PendingDigMapId] = true
				end
			end
			if THN.StandaloneDigWatch and THN.StandaloneDigWatch.mapId and THN.StandaloneDigWatch.mapId > 0 then
				wantPinned[THN.StandaloneDigWatch.mapId] = true
			end
			THN.SyncPinnedOplMaps(wantPinned)

			if #nearIds > 0 then
				THN._NearMapId = nearIds[1]
				THN._NearOplAccum = (THN._NearOplAccum or 0) + pinDt
				if THN._NearOplAccum >= 2.5 then
					THN._NearOplAccum = 0
					for i = 1, #nearIds do
						local nid = nearIds[i]
						local liveIp = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[nid]
						if liveIp then
							THN.OnLiveObjectPropsObserved(nid, liveIp)
						end
						local ne = THN.MapById and THN.MapById[nid]
						if ne and not ne.completed then
							THN.ScheduleCompletedOplProbe(nid, { 0.05 })
						end
					end
				end
			else
				if THN._NearMapId then
					local leftId = THN._NearMapId
					THN._NearMapId = nil
					THN._NearOplAccum = 0
					local le = THN.MapById and THN.MapById[leftId]
					if le and not le.completed then
						THN.ScheduleCompletedOplProbe(leftId, { 0.15, 1.5 })
					end
				end
			end
		end
	else
		THN._OplPinAccum = 0.25
	end

	-- 5. Update isometric ground markers, beacon & neon runway direction guide (BUG-236: skip when OFF & no markers)
	if THN.Settings.Enabled or (THN.GroundMarkers and #THN.GroundMarkers > 0) or THN.PendingGroundDig ~= nil then
		THN.UpdateCameraProbeAndMarkers(dt)
		THN.UpdateRunwayGuide(dt)
	end

	-- 6. Periodic distance label refresh (~2Hz when Navi is ON and window is visible; BUG-236: skip while OFF)
	if THN.Settings.Enabled then
		THN.FastAccum = (THN.FastAccum or 0) + dt
		if THN.FastAccum >= 0.50 then
			THN.FastAccum = 0
			if DoesWindowNameExist(THN.WIN_NAME) and WindowGetShowing(THN.WIN_NAME) then
				THN.RefreshUI()
			end
			THN.SyncHotbarHighlights()
		end
	else
		THN.FastAccum = 0
	end
end

function THN.Shutdown()
	if DoesWindowNameExist(THN.WIN_NAME) and Artemis.UI and Artemis.UI.SaveWindowPos then
		pcall(Artemis.UI.SaveWindowPos, THN.WIN_NAME)
	end
	if DoesWindowNameExist(THN.SET_WIN_NAME) and Artemis.UI and Artemis.UI.SaveWindowPos then
		pcall(Artemis.UI.SaveWindowPos, THN.SET_WIN_NAME)
	end
	if THN.ProbeAttachedId and DoesWindowNameExist(THN.PROBE_WIN) and DetachWindowFromWorldObject then
		pcall(DetachWindowFromWorldObject, THN.ProbeAttachedId, THN.PROBE_WIN)
		THN.ProbeAttachedId = nil
	end
	-- BUG-576 (ML-01): Restore all 4 global hooks on shutdown so /reloadui never pins stale THN closures
	if THN._OrigShowOverheadText and OverheadText then
		OverheadText.ShowOverheadText = THN._OrigShowOverheadText
		THN._OrigShowOverheadText = nil
	end
	if THN._OrigUserActionUseItem then
		UserActionUseItem = THN._OrigUserActionUseItem
		THN._OrigUserActionUseItem = nil
	end
	if THN._OrigMapOnLButtonDown and MapWindow then
		MapWindow.MapOnLButtonDown = THN._OrigMapOnLButtonDown
		THN._OrigMapOnLButtonDown = nil
	end
	if THN._OrigMapOnRButtonUp and MapWindow then
		MapWindow.MapOnRButtonUp = THN._OrigMapOnRButtonUp
		THN._OrigMapOnRButtonUp = nil
	end
	THN.HooksInstalled = false
	THN.ClearGroundMarkers(true)
	THN.SaveAllSettings()
	THN.SavePersistentData()
end
