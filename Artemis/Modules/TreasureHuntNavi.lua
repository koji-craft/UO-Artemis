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

----------------------------------------------------------------
-- 1. Constants, Action ID & Window Dimensions
----------------------------------------------------------------
THN.ACTION_ID          = 5750
THN.DIG_ACTION_ID      = 5753
THN.ICON_ID            = 890070
THN.MARKER_ICON_ID     = 890040
THN.COMMAND_W          = L"script TreasureHuntNavi.ToggleWindow()"
THN.DIG_COMMAND_W      = L"script TreasureHuntNavi.OnDigButtonClicked()"

THN.WIN_NAME           = "TreasureHuntNaviWindow"
THN.SET_WIN_NAME       = "TreasureHuntNaviSettingsWindow"
THN.EVENT_WIN          = "TreasureHuntNaviEventListener"
THN.PROBE_WIN          = "TreasureHuntNaviPlayerProbe"
THN.OVERLAY_WIN        = "TreasureHuntNaviMarkerOverlay"
THN.GROUND_FX_WIN      = "TreasureHuntNaviGroundEffect"

THN.WIN_W              = 820
THN.WIN_H              = 454
THN.HEADER_H           = 28
THN.SET_W              = 820
THN.SET_H              = 492
THN.LOG_VISIBLE_ROWS   = 8
THN.MAX_SCAN_LOGS      = 250

THN.ROWS_PER_PAGE      = 5
THN.MAX_SAVED_MAPS     = 120
THN.MAX_SAVED_KNOWN    = 200
THN.MAX_SAVED_RUNES    = 240
THN.MAX_SAVED_MARKERS  = 96
THN.MAX_OVERLAY_POOL   = 96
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

THN.DIG_TOOL_TYPES = {
	[3998] = true, -- 0x0F9E Shovel (alt)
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

-- Official UO Treasure Map Name TIDs -> Map Level (Classic + Publish 105+ Cache/Supply/Stash/Hoard/Trove)
THN.MapNameTids = {
	[1041510] = 1, [1041511] = 2, [1041512] = 3, [1041513] = 4, [1041514] = 5, [1041515] = 6, [1063452] = 7,
	[1041516] = 1, [1041517] = 2, [1041518] = 3, [1041519] = 4, [1041520] = 5, [1041521] = 6, [1063453] = 7,
	[1158975] = 1, [1158976] = 2, [1158977] = 3, [1158978] = 4, [1158979] = 5,
	[1158980] = 1, [1158981] = 2, [1158982] = 3, [1158983] = 4, [1158984] = 5,
	[1158985] = 1, [1158986] = 2, [1158987] = 3, [1158988] = 4, [1158989] = 5,
	[1158990] = 1, [1158991] = 2, [1158992] = 3, [1158993] = 4, [1158994] = 5,
	[1158995] = 1, [1158996] = 2, [1158997] = 3, [1158998] = 4, [1158999] = 5,
	[1159000] = 1, [1159001] = 2, [1159002] = 3, [1159003] = 4, [1159004] = 5,
	[1159005] = 1, [1159006] = 2, [1159007] = 3, [1159008] = 4, [1159009] = 5,
}
THN.TID_COMPLETED  = 1041507 -- "completed by ~1_val~" ("発掘者: ...")
THN.TID_DECODED_BY = 1041506 -- "decoded by ~1_val~" ("解読完了: ..." — NOT completed!)

THN.FacetTidToId = {
	[1012001] = 0, -- Felucca
	[1012000] = 1, -- Trammel
	[1012002] = 2, -- Ilshenar
	[1060643] = 3, -- Malas
	[1063258] = 4, -- Tokuno Islands
	[1112178] = 5, -- Ter Mur
	[1156280] = 5, -- Ter Mur (Davies' Locker HTML TID)
	[1156262] = 5, -- Valley of Eodon
	[1156281] = 5, -- Valley of Eodon (alt TID)
}
THN.EodonTids = {
	[1156262] = true,
	[1156281] = true,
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
	{ facet = 1, dev = "ankh", name = "正直の神殿(Honesty)",      x = 4209, y = 563  },
	{ facet = 1, dev = "ankh", name = "名誉の神殿(Honor)",        x = 1727, y = 3528 },
	{ facet = 1, dev = "ankh", name = "謙虚の神殿(Humility)",     x = 4274, y = 3697 },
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
	{ facet = 0, dev = "ankh", name = "正直の神殿(Fel)",   x = 4209, y = 563  },
	{ facet = 0, dev = "ankh", name = "名誉の神殿(Fel)",   x = 1727, y = 3528 },
	{ facet = 0, dev = "ankh", name = "謙虚の神殿(Fel)",   x = 4274, y = 3697 },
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
	{ facet = 2, dev = "moongate", name = "正直MG(Honesty)",      x = 722,  y = 1366 },
	{ facet = 2, dev = "moongate", name = "名誉MG(Honor)",        x = 744,  y = 724  },
	{ facet = 2, dev = "moongate", name = "謙虚MG(Humility)",     x = 281,  y = 1016 },
	{ facet = 2, dev = "moongate", name = "正義MG(Justice)",      x = 987,  y = 1011 },
	{ facet = 2, dev = "moongate", name = "献身MG(Sacrifice)",    x = 1174, y = 1286 },
	{ facet = 2, dev = "moongate", name = "霊性MG(Spirituality)", x = 1532, y = 1340 },
	{ facet = 2, dev = "moongate", name = "武勇MG(Valor)",        x = 528,  y = 216  },
	{ facet = 2, dev = "moongate", name = "カオスMG(Chaos)",      x = 1721, y = 218  },

	-- 2. Crystal Portal (Ilshenar Gypsy Bank & Moongates)
	{ facet = 2, dev = "crystal",  name = "イルシェナー銀行(ジプシー)", x = 1226, y = 553,  cmd = "ilshenar mint"         },
	{ facet = 2, dev = "crystal",  name = "慈悲MG",                     x = 1215, y = 467,  cmd = "compassion moongate"   },
	{ facet = 2, dev = "crystal",  name = "正直MG",                     x = 722,  y = 1366, cmd = "honesty moongate"      },
	{ facet = 2, dev = "crystal",  name = "名誉MG",                     x = 744,  y = 724,  cmd = "honor moongate"        },
	{ facet = 2, dev = "crystal",  name = "謙虚MG",                     x = 281,  y = 1016, cmd = "humility moongate"     },
	{ facet = 2, dev = "crystal",  name = "正義MG",                     x = 987,  y = 1011, cmd = "justice moongate"      },
	{ facet = 2, dev = "crystal",  name = "献身MG",                     x = 1174, y = 1286, cmd = "sacrifice moongate"    },
	{ facet = 2, dev = "crystal",  name = "霊性MG",                     x = 1532, y = 1340, cmd = "spirituality moongate" },
	{ facet = 2, dev = "crystal",  name = "武勇MG",                     x = 528,  y = 216,  cmd = "valor moongate"        },
	{ facet = 2, dev = "crystal",  name = "カオスMG",                   x = 1721, y = 218,  cmd = "chaos moongate"        },

	-- 4. Ankh of Devotion (Ilshenar Shrines)
	{ facet = 2, dev = "ankh", name = "慈悲の神殿(Ilsh)",   x = 1215, y = 467  },
	{ facet = 2, dev = "ankh", name = "正直の神殿(Ilsh)",   x = 722,  y = 1366 },
	{ facet = 2, dev = "ankh", name = "名誉の神殿(Ilsh)",   x = 744,  y = 724  },
	{ facet = 2, dev = "ankh", name = "謙虚の神殿(Ilsh)",   x = 281,  y = 1016 },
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

local function SaveChunkedString(prefix, fullStr)
	if not (Interface and Interface.SaveString and Interface.SaveNumber) then return end
	fullStr = tostring(fullStr or "")
	local chunkSize = 700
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
	if count <= 0 or count > 200 then return "" end
	local parts = {}
	for i = 1, count do
		parts[i] = tostring(Interface.LoadString(prefix .. "_" .. i, "") or "")
	end
	return table.concat(parts, "")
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
	Interface.SaveBoolean("THN_Enabled",       THN.Settings.Enabled == true)
	Interface.SaveBoolean("THN_WinOpen",       THN.Settings.WindowOpen == true)
	Interface.SaveBoolean("THN_Locked",        THN.Settings.Locked == true)
	Interface.SaveBoolean("THN_ShowCourseMap", THN.Settings.ShowCourseMap == true)
	Interface.SaveBoolean("THN_MarkerEnabled", THN.Settings.MarkerEnabled == true)
	Interface.SaveBoolean("THN_SlotHighlight", THN.Settings.SlotHighlight == true)
	if Interface.SaveString then
		Interface.SaveString("THN_HomeRuneKey", EscapeField(THN.Settings.HomeRuneKey or ""))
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
			}, "|")
		end
	end
	SaveChunkedString("THN_MapsV2", table.concat(mRows, ";"))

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
	SaveChunkedString("THN_KnownV2", table.concat(kRows, ";"))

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
	SaveChunkedString("THN_RunesV2", table.concat(rRows, ";"))

	-- 4. GroundMarkers
	local gRows = {}
	local gCount = math.min(#THN.GroundMarkers, THN.MAX_SAVED_MARKERS)
	for i = 1, gCount do
		local m = THN.GroundMarkers[i]
		if m and m.x and m.y then
			gRows[#gRows + 1] = table.concat({
				tostring(tonumber(m.x) or 0),
				tostring(tonumber(m.y) or 0),
				tostring(tonumber(m.z) or 0),
				tostring(tonumber(m.facet) or 1),
				EscapeField(m.kind or "treasure"),
				tostring(tonumber(m.step) or i),
				EscapeField(m.label or ""),
			}, "|")
		end
	end
	SaveChunkedString("THN_MarksV2", table.concat(gRows, ";"))

	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("THN_SelectedMapId", tonumber(THN.SelectedMapId) or 0)
	end
end

function THN.LoadAllSettingsAndData()
	if Interface and Interface.LoadBoolean then
		THN.Settings.Enabled       = Interface.LoadBoolean("THN_Enabled", false)
		THN.Settings.WindowOpen    = Interface.LoadBoolean("THN_WinOpen", false)
		THN.Settings.Locked        = Interface.LoadBoolean("THN_Locked", false)
		THN.Settings.ShowCourseMap = Interface.LoadBoolean("THN_ShowCourseMap", true)
		THN.Settings.MarkerEnabled = Interface.LoadBoolean("THN_MarkerEnabled", true)
		THN.Settings.SlotHighlight = Interface.LoadBoolean("THN_SlotHighlight", true)
		for _, dev in ipairs(THN.DeviceOrder) do
			THN.Settings.Devices[dev.key] = Interface.LoadBoolean("THN_Dev_" .. dev.key, true)
		end
	end
	if Interface and Interface.LoadString then
		THN.Settings.HomeRuneKey = UnescapeField(Interface.LoadString("THN_HomeRuneKey", "") or "")
	end

	-- 1. Load KnownCoords
	THN.KnownCoords = {}
	local kRaw = LoadChunkedString("THN_KnownV2")
	for _, rec in ipairs(SplitByChar(kRaw, ";")) do
		local f = SplitByChar(rec, "|")
		local kid = tonumber(f[1])
		local kx  = tonumber(f[2])
		local ky  = tonumber(f[3])
		if kid and kid > 0 and kx and ky then
			THN.KnownCoords[kid] = {
				x       = kx,
				y       = ky,
				facet   = tonumber(f[4]) or 1,
				isEodon = (f[5] == "1"),
			}
		end
	end

	-- 2. Load MapEntries
	THN.MapEntries = {}
	THN.MapById    = {}
	local mRaw = LoadChunkedString("THN_MapsV2")
	for _, rec in ipairs(SplitByChar(mRaw, ";")) do
		local f = SplitByChar(rec, "|")
		local id = tonumber(f[1])
		if id and id > 0 then
			local facet = tonumber(f[6])
			local mx    = tonumber(f[7])
			local my    = tonumber(f[8])
			local kind  = UnescapeField(f[3] or "tmap")
			local title = UnescapeField(f[4] or "宝の地図")
			local isEo  = (f[10] == "1")
			if title:find("ぼろぼろ", 1, true) or title:find("イオドーン", 1, true) or title:lower():find("tattered", 1, true) then
				isEo = true
			end
			local cleanFacet = (facet and facet >= 0) and facet or (isEo and 5 or (kind == "nest" and 5 or 1))
			local entry = {
				id            = id,
				objectType    = tonumber(f[2]) or 5356,
				kind          = kind,
				title         = title,
				level         = tonumber(f[5]) or 0,
				facet         = cleanFacet,
				x             = (mx and mx >= 0) and mx or nil,
				y             = (my and my >= 0) and my or nil,
				completed     = (f[9] == "1"),
				isEodon       = isEo,
				rawFacetKnown = (f[11] == "1") or isEo or (facet ~= nil and facet >= 0),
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
		end
	end

	-- 3. Load RuneEntries
	THN.RuneEntries = {}
	local rRaw = LoadChunkedString("THN_RunesV2")
	for _, rec in ipairs(SplitByChar(rRaw, ";")) do
		local f = SplitByChar(rec, "|")
		local rx = tonumber(f[8])
		local ry = tonumber(f[9])
		local tx = tonumber(f[10])
		local ty = tonumber(f[11])
		if tx and tx < 0 then tx = nil end
		if ty and ty < 0 then ty = nil end
		if rx and ry and rx > 0 and ry > 0 then
			THN.RuneEntries[#THN.RuneEntries + 1] = {
				bookId     = tonumber(f[1]) or 0,
				bookType   = UnescapeField(f[2] or "runebook"),
				bookName   = UnescapeField(f[3] or ""),
				pageSpread = tonumber(f[4]) or 1,
				slotIndex  = tonumber(f[5]) or 1,
				name       = UnescapeField(f[6] or ""),
				facet      = tonumber(f[7]) or 1,
				x          = rx,
				y          = ry,
				t2aX       = tx,
				t2aY       = ty,
				bookKey    = (f[12] and f[12] ~= "") and UnescapeField(f[12]) or nil,
			}
		end
	end

	-- 4. Load GroundMarkers
	THN.GroundMarkers = {}
	local gRaw = LoadChunkedString("THN_MarksV2")
	for _, rec in ipairs(SplitByChar(gRaw, ";")) do
		local f = SplitByChar(rec, "|")
		local gx = tonumber(f[1])
		local gy = tonumber(f[2])
		if gx and gy then
			THN.GroundMarkers[#THN.GroundMarkers + 1] = {
				x     = gx,
				y     = gy,
				z     = tonumber(f[3]) or 0,
				facet = tonumber(f[4]) or 1,
				kind  = UnescapeField(f[5] or "treasure"),
				step  = tonumber(f[6]) or (#THN.GroundMarkers + 1),
				label = UnescapeField(f[7] or ""),
			}
		end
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
	if entry.y and entry.y > 0 and entry.y < 2400 and (entry.facet == 5 or entry.facet == nil) then
		return true
	end
	local t = tostring(entry.title or "")
	if t ~= "" then
		local low = t:lower()
		if t:find("ぼろぼろ", 1, true)
			or t:find("イオドーン", 1, true)
			or low:find("tattered", 1, true)
			or low:find("eodon", 1, true)
		then
			return true
		end
	end
	return false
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
		if y and y > 0 and y < 2400 then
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
			return "ILSH_HONOR_HUMILITY", "名誉・謙虚・ミスタス盆地"
		elseif x <= 1050 and y > 1220 then
			return "ILSH_HONESTY_SOUTH", "正直・ウィスプ・南部盆地"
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
		if y < 2400 then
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

function THN.GetHomeRune()
	-- 1. Explicit user-picked Home Rune key
	if THN.Settings.HomeRuneKey and THN.Settings.HomeRuneKey ~= "" then
		for _, r in ipairs(THN.RuneEntries) do
			local legacyKey = string.format("%d:%d:%d", tonumber(r.bookId) or 0, tonumber(r.pageSpread) or 1, tonumber(r.slotIndex) or 1)
			if THN.MakeRuneKey(r) == THN.Settings.HomeRuneKey or legacyKey == THN.Settings.HomeRuneKey then
				return r
			end
		end
	end
	-- 2. Auto-detect rune named "自宅", "家", or "home"
	for _, r in ipairs(THN.RuneEntries) do
		local nm  = tostring(r.name or "")
		local low = nm:lower()
		if nm:find("自宅", 1, true) or nm:find("家", 1, true) or low:find("home", 1, true) or low:find("house", 1, true) then
			return r
		end
	end
	return nil
end

function THN.FormatHomeRuneStatus()
	local hr = THN.GetHomeRune()
	if not hr then
		return "未登録(「自宅」「家」「Home」で自動認識)"
	end
	local bookDesc
	if hr.bookType == "atlas" then
		local sideSlot = tonumber(hr.slotIndex) or 1
		local sideStr  = (sideSlot <= 8) and ("左" .. tostring(sideSlot)) or ("右" .. tostring(sideSlot - 8))
		local pSpread  = tonumber(hr.pageSpread) or 1
		if pSpread > 1 then
			sideStr = string.format("P%d%s", pSpread, sideStr)
		end
		local bName    = (hr.bookName and hr.bookName ~= "") and hr.bookName or "ルニックアトラス"
		bookDesc = string.format("%s(%s)", bName, sideStr)
	else
		local bName = (hr.bookName and hr.bookName ~= "") and hr.bookName or "ルーンブック"
		bookDesc = string.format("%s(#%d)", bName, tonumber(hr.slotIndex) or 1)
	end
	return string.format("登録済 [%s]「%s」", bookDesc, tostring(hr.name or "自宅"))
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
	local magery = GetPlayerTempSkill(25)
	if magery >= 200 then
		return "RECALL_SPELL"
	end
	if state then
		if state.isAtlas and state.actionButtons and state.actionButtons["RECALL_CHARGE"] then
			return "RECALL_CHARGE"
		elseif not state.isAtlas and (tonumber(state.chargesCur) or 0) > 0 then
			return "RECALL_CHARGE"
		end
	end
	if GetPlayerTempSkill(51) >= 150 then
		return "SACRED_JOURNEY"
	end
	return "RECALL_SPELL"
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

	if bookId <= 0 and THN.FindBookIdInBackpack then
		local foundId = THN.FindBookIdInBackpack(isAtlas and "atlas" or "runebook", rune.bookName)
		if foundId and foundId > 0 then
			bookId      = foundId
			rune.bookId = foundId
		end
	end

	if RB then
		local st      = isAtlas and RB.AtlasState or RB.RunebookState
		local stBook  = st and THN.ResolveBookIdFromState(st, isAtlas) or 0
		local sameOpenBook = st
			and st.rawWindowName
			and DoesWindowNameExist(st.rawWindowName)
			and ((bookId > 0 and stBook == bookId) or (bookId <= 0 and stBook <= 0))

		if sameOpenBook then
			local effAction = ResolveEffectiveRecallKey(actionKey, st)
			if not isAtlas then
				if LegacyRunebook and LegacyRunebook.selectRuneType then
					LegacyRunebook.selectRuneType[st.rawWindowName] = targetSlot
					LegacyRunebook.CurrentSelection = targetSlot
				end
				st.selectedSlot = targetSlot
				THN.PendingCast = nil
				pcall(RB.OnActionClicked, st, effAction)
				return
			else
				local curSpread = tonumber(st.pageSpread) or 1
				if curSpread == targetSpread then
					if tonumber(st.serverSelectedSlot) == targetSlot then
						THN.PendingCast = nil
						pcall(RB.OnActionClicked, st, effAction)
						return
					else
						THN.PendingCast = {
							rune        = rune,
							actionKey   = actionKey,
							syncedStart = true,
							lastClickAt = THN.Clock or 0,
							expireAt    = 8.0,
						}
						pcall(RB.OnRuneRowClicked, st, targetSlot)
						return
					end
				else
					THN.PendingCast = {
						rune        = rune,
						actionKey   = actionKey,
						syncedStart = (st.actionButtons and st.actionButtons["PREV_PAGE"] == nil) or false,
						lastClickAt = THN.Clock or 0,
						expireAt    = 10.0,
					}
					local pageDir = (curSpread > targetSpread and st.actionButtons and st.actionButtons["PREV_PAGE"])
						and "PREV_PAGE"
						or "NEXT_PAGE"
					pcall(RB.OnPageButtonClicked, st, pageDir)
					return
				end
			end
		end
	end

	-- Book is not currently open: queue cast and open the Runebook / Runic Atlas automatically
	if bookId > 0 then
		THN.PendingCast = {
			rune        = rune,
			actionKey   = actionKey,
			syncedStart = false,
			lastClickAt = 0,
			expireAt    = 10.0,
		}
		THN.TrackItemUseForBooks(bookId)
		local rawUse = THN._OrigUserActionUseItem or UserActionUseItem
		if rawUse then
			pcall(rawUse, bookId, false)
			THN.NotifyChat(string.format("「%s」へ移動するため本を開いています...", tostring(rune.name or "")))
		end
	else
		THN.NotifyChat("本のアイテムIDが未特定です。バッグ内の本を一度開いて読み取ってください。")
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
	THN.ExecuteRuneCast(cand.rune, "RECALL_SPELL")
end

function THN.OnGateClicked()
	local cand = THN.GetActiveCandidate()
	if not cand or not cand.rune then
		THN.NotifyChat("現在選択中の転送候補はルーンではありません。")
		return
	end
	THN.ExecuteRuneCast(cand.rune, "GATE_TRAVEL")
end

function THN.OnJourneyClicked()
	local cand = THN.GetActiveCandidate()
	if not cand or not cand.rune then
		THN.NotifyChat("現在選択中の転送候補はルーンではありません。")
		return
	end
	THN.ExecuteRuneCast(cand.rune, "SACRED_JOURNEY")
end

function THN.OnSayClicked()
	local cand = THN.GetActiveCandidate()
	if not cand or not cand.cmd or cand.cmd == "" then
		THN.NotifyChat("現在選択中の転送候補には音声コマンドがありません。")
		return
	end
	THN.SendSpeechText(cand.cmd)
end

function THN.OnHomeTravelClicked(actionKey)
	local hr = THN.GetHomeRune()
	if not hr then
		THN.NotifyChat("自宅ルーンが未設定です。「自宅」「家」「Home」を含むルーンを読み取るか、[R][G][J]を右クリックして選択してください。")
		return
	end
	THN.ExecuteRuneCast(hr, actionKey)
end

function THN.OnHomeButtonRClicked()
	if not (ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString and ContextMenu.ActivateLuaContextMenu) then
		return
	end
	ContextMenu.CleanUp()
	local curHome = THN.GetHomeRune()
	local curKey  = curHome and THN.MakeRuneKey(curHome) or ""
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("◆ 自宅ルーン解除 (自動認識に戻す)"),
		(THN.Settings.HomeRuneKey == "") and 1 or 0,
		THN.CTX_CLEAR_HOME,
		0,
		false
	)
	local maxShow = math.min(#THN.RuneEntries, 40)
	for i = 1, maxShow do
		local r = THN.RuneEntries[i]
		local rKey = THN.MakeRuneKey(r)
		local mark = (rKey == curKey) and "★ " or "   "
		local fName = THN.FacetNamesJP[r.facet or 1] or ""
		local lbl = string.format("%s%s (%s %d,%d)", mark, tostring(r.name or "ルーン"), fName, r.x or 0, r.y or 0)
		ContextMenu.CreateLuaContextMenuItemWithString(W(lbl), 0, THN.CTX_HOME_PICK_BASE + i, i, false)
	end
	ContextMenu.ActivateLuaContextMenu(THN.OnContextMenuSelected)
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

local function TrimStr(s)
	s = tostring(s or "")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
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
		return runeF or 1 -- Trammel
	elseif h == 1102 then
		return runeF or 3 -- Malas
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

function THN.GetBookItemTitle(bookId, fallbackTitle)
	local defaultLbl = tostring(fallbackTitle or "ルーンブック")
	bookId = tonumber(bookId) or 0
	if bookId <= 0 then
		return defaultLbl
	end
	THN.BookNamesById = THN.BookNamesById or {}

	if WindowData and RegisterWindowData then
		if WindowData.ObjectInfo and not WindowData.ObjectInfo[bookId] then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, bookId)
		end
		if WindowData.ItemProperties and not WindowData.ItemProperties[bookId] then
			pcall(RegisterWindowData, WindowData.ItemProperties.Type, bookId)
		end
	end

	local ignoreTids = {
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

	local props = ItemProperties and ItemProperties.GetObjectPropertiesArray and ItemProperties.GetObjectPropertiesArray(bookId, "THN_GetBookItemTitle")
	local pList = props and props.PropertiesList
	if not pList and ItemProperties and ItemProperties.GetObjectProperties then
		local ok, arr = pcall(ItemProperties.GetObjectProperties, bookId, nil, "THN_GetBookItemTitle")
		if ok and type(arr) == "table" then
			pList = arr
		end
	end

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
					return s
				end
			end
		end
	end

	return THN.BookNamesById[bookId] or defaultLbl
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

	if WindowData and RegisterWindowData then
		if WindowData.ObjectInfo and not WindowData.ObjectInfo[itemId] then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, itemId)
		end
		if WindowData.ItemProperties and not WindowData.ItemProperties[itemId] then
			pcall(RegisterWindowData, WindowData.ItemProperties.Type, itemId)
		end
	end
	local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
	local oType = oInfo and tonumber(oInfo.objectType) or 0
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

	local props = ItemProperties and ItemProperties.GetObjectPropertiesArray and ItemProperties.GetObjectPropertiesArray(itemId, "THN_ClassifyBook")
	if props and props.PropertiesList then
		for i = 1, #props.PropertiesList do
			local tid = props.PropertiesTids and tonumber(props.PropertiesTids[i]) or 0
			if tid == 1156443 or tid == 1070966 or tid == 1153540 then
				return true, false
			elseif tid == 1041267 or tid == 1028901 then
				return false, true
			end
			local s = THN.WToUTF8(props.PropertiesList[i]):lower()
			if s:find("runic atlas", 1, true) or s:find("ルニックアトラス", 1, true) then
				return true, false
			elseif s:find("runebook", 1, true) or s:find("ルーンブック", 1, true) then
				return false, true
			end
		end
	end
	return false, false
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

function THN.RefreshBackpackBooksCache(force)
	local now = THN.Clock or 0
	if not force and THN._LastBookBagScan and (now - THN._LastBookBagScan) < 1.0 then
		return
	end
	THN._LastBookBagScan = now
	THN.BackpackBookIds  = {}

	local bpId = THN.GetPlayerBackpackId and THN.GetPlayerBackpackId() or 0
	local contMap = {}
	if bpId > 0 then contMap[bpId] = true end
	if ContainerWindow and type(ContainerWindow.OpenContainers) == "table" then
		for cId, _ in pairs(ContainerWindow.OpenContainers) do
			local n = tonumber(cId)
			if n and n > 0 then contMap[n] = true end
		end
	end
	if WindowData and type(WindowData.ContainerWindow) == "table" then
		for cId, cData in pairs(WindowData.ContainerWindow) do
			if contMap[tonumber(cId) or 0] and type(cData) == "table" and type(cData.ContainedItems) == "table" then
				local numItems = tonumber(cData.numItems) or #cData.ContainedItems
				for i = 1, numItems do
					local item  = cData.ContainedItems[i]
					local objId = item and tonumber(item.objectId) or 0
					local oType = item and tonumber(item.objectType) or 0
					if objId > 0 and (oType == 8901 or oType == 39958 or oType == 39959) then
						local bType = (oType == 8901) and "runebook" or "atlas"
						THN.BackpackBookIds[objId] = bType
						THN.GetBookItemTitle(objId, (bType == "atlas") and "ルニックアトラス" or "ルーンブック")
					end
				end
			end
		end
	end
end

function THN.IsRuneInBackpack(r)
	if not r then return false end
	local bId = tonumber(r.bookId) or 0
	if bId > 0 and THN.BackpackBookIds and THN.BackpackBookIds[bId] then
		return true
	end
	return false
end

function THN.FindBookIdInBackpack(bookType, bookName)
	THN.RefreshBackpackBooksCache()
	local targetName = TrimStr(bookName)
	local fallbackId = 0
	for objId, bType in pairs(THN.BackpackBookIds or {}) do
		if bType == bookType then
			if fallbackId == 0 then fallbackId = objId end
			if targetName ~= "" and THN.BookNamesById[objId] == targetName then
				return objId
			end
		end
	end
	return fallbackId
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
	for _, nr in ipairs(newRunes) do
		if nr.x and nr.y and nr.facet ~= nil then
			THN.RuneEntries[#THN.RuneEntries + 1] = {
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
			added = added + 1
		end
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

	-- 1. Handle pending travel cast first if queued
	if THN.PendingCast and THN.PendingCast.rune and THN.PendingCast.rune.bookType ~= "atlas" then
		local reqBookId = tonumber(THN.PendingCast.rune.bookId) or 0
		if reqBookId <= 0 or bookId <= 0 or reqBookId == bookId then
			local actKey  = ResolveEffectiveRecallKey(THN.PendingCast.actionKey, state)
			local slotIdx = tonumber(THN.PendingCast.rune.slotIndex) or 1
			THN.PendingCast = nil
			if state.rawWindowName and DoesWindowNameExist(state.rawWindowName) and LegacyRunebook and LegacyRunebook.selectRuneType then
				LegacyRunebook.selectRuneType[state.rawWindowName] = slotIdx
				LegacyRunebook.CurrentSelection = slotIdx
			end
			state.selectedSlot = slotIdx
			if Artemis.RunebookManager and Artemis.RunebookManager.OnActionClicked then
				pcall(Artemis.RunebookManager.OnActionClicked, state, actKey)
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

	local parsed   = {}
	local slotLogs = {}
	for idx = 1, 16 do
		local sl = state.slots[idx]
		if sl and not sl.isEmpty then
			local rName   = TrimStr(S(sl.nameW or L""):gsub("<[^>]+>", ""))
			local coordsS = TrimStr(S(sl.coordsW or L""):gsub("<[^>]+>", ""))
			if not IsInvalidAtlasRuneName(rName) then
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
						slotLogs[#slotLogs + 1] = {
							level = "warn",
							msg   = string.format("  ⚠ #%02d 「%s」 -> 座標変換不可 (%s)", idx, rName, coordsS),
						}
					end
				else
					slotLogs[#slotLogs + 1] = {
						level = "warn",
						msg   = string.format("  ⚠ #%02d 「%s」 -> 六分儀対象外/ダンジョン等 (%s)", idx, rName, coordsS ~= "" and coordsS or "座標なし"),
					}
				end
			end
		end
	end

	local idLabel = (bookId > 0) and tostring(bookId) or "地面/未キャッシュ"
	local now     = THN.Clock or 0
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
			THN.AddScanLog("step", string.format("▶ [ルーンブック読取] 「%s」 (ID:%s / 登録ルーン:%d箇所)", bTitle, idLabel, nonEmptySlots), true)
			for _, lg in ipairs(slotLogs) do
				THN.AddScanLog(lg.level, lg.msg, true)
			end
			THN.AddScanLog("complete", string.format("★ ルーンブック「%s」読取完了: %d箇所記憶 (累計 %d個)", bTitle, cnt, #THN.RuneEntries), true)
			THN.SetScanStatus(
				"complete",
				string.format("★ ルーンブック「%s」から %d 箇所のルーン座標を読み取りました！", bTitle, cnt),
				"読み取った全場所の一覧を下のログおよびチャット欄に表示しました。",
				string.format("現在合計 %d 個のルーン座標を記憶しています。", #THN.RuneEntries)
			)
			THN.NotifyChat(string.format("▶ ルーンブック「%s」の読み取り場所一覧 (%d箇所):", bTitle, cnt))
			for _, p in ipairs(parsed) do
				THN.NotifyChat(string.format("  #%02d 「%s」 -> %s (%d, %d)", p.slotIndex, p.name, THN.FacetNamesJP[p.facet] or "?", p.x, p.y))
			end
			THN.NotifyChat(string.format("★ルーンブック「%s」から %d 箇所のルーン座標を読み取りました！（合計 %d 個記憶中）", bTitle, cnt, #THN.RuneEntries))
		end
		THN.RefreshUI()
		THN.RefreshSettingsUI()
	elseif THN.RuneScanMode and not silent and not fromPoll then
		THN.LogAutoFollow = true
		THN.AddScanLog("step", string.format("▶ [ルーンブック読取] 「%s」 (ID:%s / ルーン枠:%d箇所)", bTitle, idLabel, nonEmptySlots), true)
		for _, lg in ipairs(slotLogs) do
			THN.AddScanLog(lg.level, lg.msg, true)
		end
		THN.AddScanLog("warn", string.format("⚠ ルーンブック「%s」: 有効なルーン座標が0個でした", bTitle), true)
		THN.NotifyChat(string.format("⚠ ルーンブック「%s」には有効なルーン座標がありませんでした (0個)。", bTitle))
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

	-- If an active scan belongs to a DIFFERENT Runic Atlas that was just replaced, reset so the new Atlas scans cleanly!
	local scan = THN.AtlasAutoScan
	if scan then
		if bookId > 0 and (scan.bookId or 0) > 0 and scan.bookId ~= bookId then
			THN.AtlasAutoScan = nil
			scan = nil
		elseif (scan.bookId or 0) <= 0 and bookId > 0 then
			scan.bookId  = bookId
			scan.bookKey = bookKey
		elseif (scan.bookId or 0) <= 0 and bookId <= 0 then
			-- Keep same scan session across page turns unless user clicked a new world item after scan started
			if (THN.LastUsedItemTime or -999) > ((scan.startedAt or 0) + 0.05) then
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
		if scan.phase == "rewind" then
			scan.waitingPageTurn  = false
			scan.pageTurnAttempts = 0
			scan.waitElapsed      = 0
			local hasPrev    = (state.actionButtons and state.actionButtons["PREV_PAGE"] ~= nil)
			local sameAsPrev = (spreadSig ~= "" and scan.lastRewindSig ~= nil and scan.lastRewindSig == spreadSig)
			if not hasPrev or sameAsPrev or (scan.rewindClicks or 0) >= 4 then
				scan.phase        = "scan"
				scan.spreadIdx    = 1
				scan.nextSlot     = 1
				scan.waitingSlot  = nil
				scan.cooldown     = 0.14
				scan.seenSpreads  = {}
				if nonEmptyCount > 0 and spreadSig ~= "" then
					scan.seenSpreads[spreadSig] = 1
				end
				state.pageSpread  = 1
				THN.AddScanLog("step", string.format("▶ 1ページ目の先頭に到達 (ルーン枠:%d箇所) -> 左1から順番に読み取り開始", nonEmptyCount))
			else
				scan.lastRewindSig = (spreadSig ~= "") and spreadSig or nil
				scan.cooldown      = 0.15
				THN.AddScanLog("info", "<< 前のページへ移動しました — さらに1ページ目まで戻しています...")
				return
			end
		elseif scan.phase == "scan" then
			if scan.waitingPageTurn then
				scan.waitingPageTurn  = false
				scan.pageTurnAttempts = 0
				scan.waitElapsed      = 0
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

	-- 1. Handle pending travel cast on Runic Atlas
	if THN.PendingCast and THN.PendingCast.rune and THN.PendingCast.rune.bookType == "atlas" then
		local reqBookId = tonumber(THN.PendingCast.rune.bookId) or 0
		if reqBookId <= 0 or bookId <= 0 or reqBookId == bookId then
			local targetSpread = tonumber(THN.PendingCast.rune.pageSpread) or 1
			local targetSlot   = tonumber(THN.PendingCast.rune.slotIndex) or 1
			local actKey       = ResolveEffectiveRecallKey(THN.PendingCast.actionKey, state)
			local now          = THN.Clock or 0

			-- Ensure pageSpread is anchored to Page 1 if opened mid-book
			if not THN.PendingCast.syncedStart then
				if state.actionButtons and state.actionButtons["PREV_PAGE"] ~= nil then
					if (now - (THN.PendingCast.lastClickAt or 0)) >= 0.30 and RB and RB.OnPageButtonClicked then
						THN.PendingCast.lastClickAt = now
						pcall(RB.OnPageButtonClicked, state, "PREV_PAGE")
					end
					return
				else
					THN.PendingCast.syncedStart = true
					state.pageSpread = 1
					curSpread        = 1
				end
			end

			if curSpread ~= targetSpread then
				local pageDir = (curSpread < targetSpread) and "NEXT_PAGE" or "PREV_PAGE"
				if (now - (THN.PendingCast.lastClickAt or 0)) >= 0.30 and RB and RB.OnPageButtonClicked then
					THN.PendingCast.lastClickAt = now
					pcall(RB.OnPageButtonClicked, state, pageDir)
				end
				return
			elseif tonumber(state.serverSelectedSlot) ~= targetSlot then
				if (now - (THN.PendingCast.lastClickAt or 0)) >= 0.30 and RB and RB.OnRuneRowClicked then
					THN.PendingCast.lastClickAt = now
					pcall(RB.OnRuneRowClicked, state, targetSlot)
				end
				return
			else
				THN.PendingCast = nil
				if RB and RB.OnActionClicked then
					pcall(RB.OnActionClicked, state, actKey)
				end
				return
			end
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
				bookId           = bookId,
				bookKey          = bookKey,
				bookName         = bTitle,
				startedAt        = THN.Clock or 0,
				phase            = needRewind and "rewind" or "scan",
				spreadIdx        = 1,
				nextSlot         = 1,
				waitingSlot      = nil,
				waitingPageTurn  = false,
				pageTurnDir      = nil,
				pageTurnAttempts = 0,
				attempts         = 0,
				waitElapsed      = 0,
				rewindClicks     = 0,
				lastRewindSig    = (needRewind and spreadSig ~= "") and spreadSig or nil,
				seenSpreads      = initSeen,
				wrapDetected     = false,
				cooldown         = 0.14,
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
				THN.NotifyChat(string.format("★ルニックアトラス「%s」の自動読み取りを開始 — まず最初のページ(1ページ目)の先頭へ戻しています...", bTitle))
				local prevBtn = state.actionButtons and state.actionButtons["PREV_PAGE"]
				if prevBtn and DoesWindowNameExist(prevBtn) and RB and RB.OnPageButtonClicked then
					scan.rewindClicks     = 1
					scan.waitingPageTurn  = true
					scan.pageTurnDir      = "PREV_PAGE"
					scan.pageTurnAttempts = 1
					scan.waitElapsed      = 0
					scan.cooldown         = 0.36
					THN.AddScanLog("info", "<< 1ページ目の先頭へ戻るため前ページを押下 (#1)...")
					pcall(RB.OnPageButtonClicked, state, "PREV_PAGE")
				end
				return
			else
				THN.NotifyChat(string.format("★ルニックアトラス「%s」の自動読み取りを開始しました（1ページ目の先頭から順番に読み取ります）...", bTitle))
			end
		else
			THN.LogAutoFollow = true
			THN.AddScanLog("warn", string.format("⚠ ルニックアトラス「%s」 (ID:%s): ルーンが0個でした", bTitle, idLabel), true)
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
		local confirmedOnThisSpread = (selSlot.isSelectedHighlight == true)
			or (serverSelName ~= "" and serverSelName == rName)
			or (serverSelName == "" and scan and scan.waitingSlot == selSlotIdx)

		if not IsInvalidAtlasRuneName(rName) and IsValidSextantCoordsText(cText) and confirmedOnThisSpread then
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
						break
					end
				end

				if not updated and (THN.RuneScanMode or THN.AtlasAutoScan) then
					THN.RuneEntries[#THN.RuneEntries + 1] = {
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
					updated = true
				end

				if updated then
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
					scan.cooldown = 0.20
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
	local bNameStr = tostring(scan.bookName or "ルニックアトラス")
	THN.AddScanLog("complete", string.format("★ ルニックアトラス「%s」全ページ読取完了: %d個記憶 (累計 %d個)", bNameStr, totalForBook, #THN.RuneEntries), true)
	THN.SetScanStatus(
		"complete",
		string.format("★ ルニックアトラス「%s」の全ページ読み取り完了！ (%d箇所記憶)", bNameStr, totalForBook),
		"読み取りが完了しました！続けて別の本を開くか、[★ルーン読取中:終了] を押してください。",
		string.format("現在合計 %d 個のルーン座標を記憶しています。", #THN.RuneEntries)
	)
	THN.NotifyChat(string.format("★ルニックアトラス「%s」の全ページ読み取り完了！ (%d箇所記憶 / 合計 %d 個)", bNameStr, totalForBook, #THN.RuneEntries))
	THN.RefreshUI()
	THN.RefreshSettingsUI()
end

function THN.StepBookScan(dt)
	if THN.PendingCast then
		THN.PendingCast.expireAt = (THN.PendingCast.expireAt or 0) - dt
		if THN.PendingCast.expireAt <= 0 then
			THN.PendingCast = nil
		end
	end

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
			THN.AddScanLog("warn", "⚠ ルニックアトラスが閉じられたため自動読み取りを中断しました", true)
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

	-- Wait while rawWindowName is nil (waiting for UO server gump response)
	if not st.rawWindowName or not DoesWindowNameExist(st.rawWindowName) then
		if scan.waitingSlot or scan.waitingPageTurn then
			scan.waitElapsed = (scan.waitElapsed or 0) + dt
			if scan.waitElapsed > 2.8 then
				if scan.waitingPageTurn then
					scan.waitingPageTurn = false
					if scan.phase == "scan" then
						THN.AddScanLog("warn", "⚠ 次ページ応答タイムアウトのため走査を完了します", true)
						FinishActiveAtlasScan(scan)
						return
					end
				end
				scan.waitingSlot = nil
				scan.waitElapsed = 0
			end
		end
		return
	end

	-- Handle waiting for a page turn (PREV_PAGE rewind or NEXT_PAGE advance)
	if scan.waitingPageTurn then
		scan.waitElapsed = (scan.waitElapsed or 0) + dt
		if scan.waitElapsed >= 1.35 then
			local dirKey = scan.pageTurnDir or "NEXT_PAGE"
			if (scan.pageTurnAttempts or 1) < 2 and st.actionButtons and st.actionButtons[dirKey] and DoesWindowNameExist(st.actionButtons[dirKey]) then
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
		if tonumber(st.serverSelectedSlot) == scan.waitingSlot and IsValidSextantCoordsText(st.coordsText) then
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
				pcall(RB.OnRuneRowClicked, st, scan.waitingSlot)
				return
			else
				local wName   = wSlot and TrimStr(S(wSlot.nameW or L""):gsub("<[^>]+>", "")) or "?"
				local sideTag = (scan.waitingSlot <= 8) and ("左" .. tostring(scan.waitingSlot)) or ("右" .. tostring(scan.waitingSlot - 8))
				THN.AddScanLog("warn", string.format("  ⚠ P%d-%s 「%s」 座標応答なしのためスキップ", scan.spreadIdx or 1, sideTag, wName))
				scan.waitingSlot = nil
				scan.attempts    = 0
				scan.waitElapsed = 0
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
		if prevBtn and DoesWindowNameExist(prevBtn) and (scan.rewindClicks or 0) < 4 then
			scan.rewindClicks     = (scan.rewindClicks or 0) + 1
			scan.waitingPageTurn  = true
			scan.pageTurnDir      = "PREV_PAGE"
			scan.pageTurnAttempts = 1
			scan.waitElapsed      = 0
			scan.cooldown         = 0.36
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
				-- Wait briefly for button widget initialization rather than skipping or reopening
				scan.cooldown = 0.15
				return
			end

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
		scan.spreadIdx        = (scan.spreadIdx or 1) + 1
		scan.nextSlot         = 1
		scan.waitingSlot      = nil
		scan.waitingPageTurn  = true
		scan.pageTurnDir      = "NEXT_PAGE"
		scan.pageTurnAttempts = 1
		scan.waitElapsed      = 0
		scan.cooldown         = 0.45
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

local function ParseMapLevelFromText(str)
	if not str or str == "" then return nil end
	local low = str:lower()
	local lv = tonumber(str:match("レベル%s*(%d+)"))
		or tonumber(low:match("level%s*(%d+)"))
		or tonumber(low:match("lv%.?%s*(%d+)"))
	if lv and lv > 0 then return lv end

	-- Dragon's Nest size / tier names
	if str:find("極大", 1, true) or low:find("major", 1, true) or low:find("colossal", 1, true) then
		return 5
	elseif str:find("大型", 1, true) or low:find("grand", 1, true) or low:find("large", 1, true) then
		return 4
	elseif str:find("中型", 1, true) or low:find("greater", 1, true) or low:find("medium", 1, true) then
		return 3
	elseif str:find("小型", 1, true) or low:find("lesser", 1, true) or low:find("small", 1, true) then
		return 2
	elseif str:find("微小", 1, true) or low:find("minor", 1, true) or low:find("tiny", 1, true) then
		return 1
	end
	return nil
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
	local low = str:lower()
	if str:find("竜の巣", 1, true)
		or str:find("ドラゴンの巣", 1, true)
		or low:find("dragon nest", 1, true)
		or low:find("dragon's nest", 1, true)
		or low:find("decryption cypher", 1, true)
	then
		return "nest"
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

	-- 1. Ensure ObjectInfo is registered & check graphic type + item name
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
			if objName:find("ぼろぼろ", 1, true) or objName:find("イオドーン", 1, true) or objName:lower():find("tattered", 1, true) or objName:lower():find("eodon", 1, true) then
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

	local hasFullProps = false
	if propsData and type(propsData.PropertiesTids) == "table" then
		for i = 1, #propsData.PropertiesTids do
			local tid = tonumber(propsData.PropertiesTids[i])
			if tid then
				hasFullProps = true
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

	if propLines then
		hasFullProps = true
		local firstLine = CleanPropertyString(propLines[1])
		if firstLine ~= "" then
			title = firstLine
		end
		for i = 1, #propLines do
			local line = CleanPropertyString(propLines[i])
			if line ~= "" then
				local low = line:lower()
				local kw  = MatchMapKeywords(line)
				if kw == "nest" then
					kind        = "nest"
					hasNestText = true
				elseif kw == "tmap" and not hasNestText then
					kind        = "tmap"
					hasTMapMark = true
				elseif kw == "sos" and not kind then
					kind = "sos"
				end

				-- CRITICAL: Never match plain "完了" because TID 1041506 ("decoded by") is "解読完了"!
				if line:find("発掘者", 1, true) or line:find("発掘済", 1, true) or low:find("completed by", 1, true) then
					completed = true
				end

				if line:find("ぼろぼろ", 1, true) or line:find("イオドーン", 1, true) or low:find("tattered", 1, true) or low:find("eodon", 1, true) then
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

	if not hasNestText and hasTMapMark and kind == "nest" then
		kind = "tmap"
	end
	if not kind then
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
	elseif kind == "nest" and facet == nil then
		-- Dragon's Nest maps belong to Ter Mur / Eodon (facet 5), matching Onion
		facet = 5
		rawFacetKnown = true
	end
	if facet == 5 and py and py > 0 and py < 2400 then
		isEodon = true
	end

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
		isEodon           = isEodon,
		needsPropsRefresh = (not hasFullProps),
	}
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
		existing.completed         = info.completed
		existing.needsPropsRefresh = info.needsPropsRefresh
		return existing
	end

	-- Check if a Davies' Locker withdrawal was pending
	if THN.PendingLocker and (not info.x or not info.y) then
		local pl = THN.PendingLocker
		local facetMatch = (pl.facet == nil) or (not info.rawFacetKnown) or (pl.facet == info.facet)
		local levelMatch = (not pl.level or pl.level == 0) or (info.needsPropsRefresh) or (pl.level == info.level)
		if facetMatch and levelMatch then
			info.x = pl.x
			info.y = pl.y
			if pl.facet ~= nil then
				info.facet         = pl.facet
				info.rawFacetKnown = true
			end
			if pl.isEodon or (info.facet == 5 and info.y and info.y < 2400) then
				info.isEodon = true
				info.facet   = 5
			end
			THN.KnownCoords[info.id] = {
				x       = info.x,
				y       = info.y,
				facet   = info.facet or 1,
				isEodon = info.isEodon,
			}
			THN.PendingLocker = nil
		end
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

function THN.ScanBagsForMaps(silent, autoQueryMissing)
	local itemIds      = {}
	local visited      = {}
	local seenItem     = {}
	local pendingState = { needsFollowUp = false }

	-- 1. Player's Main Backpack (even if closed)
	local bpId = THN.GetPlayerBackpackId()
	if bpId > 0 then
		CollectContainerItemsRecursive(bpId, visited, itemIds, pendingState)
	end

	-- 2. All currently open ContainerWindows (sub-bags, pouches, chests, etc.)
	if ContainerWindow and ContainerWindow.OpenContainers then
		for cid, _ in pairs(ContainerWindow.OpenContainers) do
			CollectContainerItemsRecursive(tonumber(cid) or 0, visited, itemIds, pendingState)
		end
	end

	-- 3. Inspect every item directly without pre-filtering by objectType!
	local foundCount = 0
	for _, oid in ipairs(itemIds) do
		if not seenItem[oid] then
			seenItem[oid] = true
			local entry = THN.InspectAndUpsertMapItem(oid, 0, false)
			if entry then
				foundCount = foundCount + 1
				if entry.needsPropsRefresh then
					pendingState.needsFollowUp = true
				end
				if autoQueryMissing and not entry.completed and entry.kind == "nest" and (not entry.x or not entry.y) then
					THN.QueueMapForCoordQuery(entry.id)
				end
			end
		end
	end

	-- 4. Prune ghost unlinked entries that are no longer in any open container and have no coordinates (matches Onion)
	if #itemIds > 0 then
		for i = #THN.MapEntries, 1, -1 do
			local e = THN.MapEntries[i]
			if e and not e.completed and (not e.x or not e.y) and not seenItem[e.id] then
				THN.MapById[e.id] = nil
				table.remove(THN.MapEntries, i)
			end
		end
	end

	-- 5. Schedule follow-up OPL refresh passes (up to 8 retries at 0.25s intervals) until server properties arrive
	if pendingState.needsFollowUp then
		if not THN._FollowUpScanQueued and (THN.PropsRetryCount or 0) < 8 then
			THN._FollowUpScanQueued = true
			THN.PropsRetryCount     = (THN.PropsRetryCount or 0) + 1
			THN.PendingDigChecks[#THN.PendingDigChecks + 1] = {
				itemId    = -2,
				delay     = 0.25,
				autoQuery = (autoQueryMissing == true),
			}
		end
	else
		THN.PropsRetryCount = 0
	end

	THN.EnsureValidSelection()
	THN.EnsureValidPage(false)
	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()
	THN.RefreshUI()
	THN.RefreshOpenContainers()

	if not silent then
		THN.NotifyChat(string.format("開いているバッグ/小袋をスキャンしました（地図 %d枚を検出・座標取得＆色分け適用）。", foundCount))
	end
	return foundCount
end

-- Verbatim Onion [袋スキャン] handler: clears dismissed IDs, auto-enables, scans bags, and auto-queries Dragon's Nest coords
function THN.OnScanButtonClicked()
	THN.DismissedMapIds = {}
	THN.PropsRetryCount = 0

	if not THN.Settings.Enabled then
		THN.SetEnabled(true, true)
	end

	local count = THN.ScanBagsForMaps(true, true)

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
	THN.NotifyChat(string.format("開いているバッグ/小袋をスキャンしました（地図 %d枚を検出・座標取得＆色分け適用）。", count))
end

-- CourseMap (Treasure Map Parchment) Opened Hook from Modules/MapManager.lua
function THN.OnCourseMapOpened(mapId)
	mapId = tonumber(mapId) or 0
	if mapId <= 0 then return end

	local isSuppressed = ((THN.Clock or 0) <= (THN.SuppressCourseMapTime or -999))
	if not isSuppressed then
		THN.LastOpenedMapId = mapId
	end

	local entry = THN.MapById[mapId]
	if not entry then
		entry = THN.InspectAndUpsertMapItem(mapId, 5356, true)
	end

	-- Extract pin world coordinates from CourseMapData if exposed by UOSA engine
	local mapPts = WindowData and WindowData.CourseMapData and WindowData.CourseMapData[mapId]
	if entry and mapPts then
		local wx = tonumber(mapPts.worldX or mapPts.x or (mapPts.points and mapPts.points[1] and mapPts.points[1].x))
		local wy = tonumber(mapPts.worldY or mapPts.y or (mapPts.points and mapPts.points[1] and mapPts.points[1].y))
		if wx and wy and wx > 0 and wy > 0 then
			entry.x = math.floor(wx + 0.5)
			entry.y = math.floor(wy + 0.5)
			if entry.facet == 5 and entry.y < 2400 then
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

	local allLabels = {}
	for idx, lbl in pairs(gumpData.Labels) do
		local txt = ""
		if lbl.tid and tonumber(lbl.tid) and tonumber(lbl.tid) > 0 and GetStringFromTid then
			local rawW = lbl.tidParms and ReplaceTokens(GetStringFromTid(lbl.tid), lbl.tidParms) or GetStringFromTid(lbl.tid)
			txt = THN.WToUTF8(rawW)
		elseif lbl.text then
			txt = THN.WToUTF8(lbl.text)
		end
		txt = txt:gsub("<[^>]+>", ""):gsub("^%s+", ""):gsub("%s+$", "")
		if txt ~= "" then
			allLabels[#allLabels + 1] = {
				idx     = idx,
				text    = txt,
				tid     = tonumber(lbl.tid),
				winName = lbl.windowName,
			}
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

function THN.OnGenericGumpButtonClicked(gumpId, buttonWindowName)
	local locker = gumpId and THN.LockerRowsByGump[gumpId]
	if not locker or not buttonWindowName or not DoesWindowNameExist(buttonWindowName) then
		return
	end
	local _, btnY = WindowGetScreenPosition(buttonWindowName)
	local bestRow, bestDy = nil, 9999
	for _, r in ipairs(locker.rows) do
		if r.winName and DoesWindowNameExist(r.winName) then
			local _, ly = WindowGetScreenPosition(r.winName)
			local dy = math.abs((ly or 0) - (btnY or 0))
			if dy < bestDy and dy <= 28 then
				bestDy  = dy
				bestRow = r
			end
		end
	end
	if bestRow then
		local rowFacet, rowEodon, rowLevel = nil, false, nil
		if locker.allLabels and bestRow.winName and DoesWindowNameExist(bestRow.winName) then
			local _, rowY = WindowGetScreenPosition(bestRow.winName)
			for _, lb in ipairs(locker.allLabels) do
				if lb.winName and DoesWindowNameExist(lb.winName) then
					local _, lby = WindowGetScreenPosition(lb.winName)
					if math.abs((lby or 0) - (rowY or 0)) <= 12 then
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
			end
			if rowFacet ~= nil then
				local rx, ry = THN.ParseCoordsFromString(bestRow.text, rowFacet)
				if rx and ry then
					bestRow.x, bestRow.y = rx, ry
				end
			end
		end
		if rowFacet == 5 and bestRow.y and bestRow.y < 2400 then
			rowEodon = true
		end
		THN.PendingLocker = {
			x        = bestRow.x,
			y        = bestRow.y,
			facet    = rowFacet,
			isEodon  = rowEodon,
			level    = rowLevel,
			desc     = string.format("%d, %d", bestRow.x, bestRow.y),
			expireAt = 12.0,
		}
		THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = -1, delay = 0.85 }
		THN.RefreshUI()
	end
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
	if not entry and THN.MAP_ITEM_TYPES[tonumber(objectType) or 0] then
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
function THN.FindDigToolInBackpack()
	local bpId = THN.GetPlayerBackpackId()
	if bpId <= 0 then return nil end

	local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId]
	if cData and cData.ContainedItems then
		for i = 1, tonumber(cData.numItems) or #cData.ContainedItems do
			local it = cData.ContainedItems[i]
			local oid = it and tonumber(it.objectId) or 0
			if oid > 0 then
				local oInfo = WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
				local ot = (oInfo and tonumber(oInfo.objectType)) or tonumber(it.objectType) or 0
				if THN.DIG_TOOL_TYPES[ot] then
					return oid
				end
			end
		end
	end
	return nil
end

function THN.RecordGroundMarker(x, y, z, facet, kind, labelText)
	x     = tonumber(x) or 0
	y     = tonumber(y) or 0
	z     = tonumber(z) or 0
	facet = tonumber(facet) or 1

	for _, m in ipairs(THN.GroundMarkers) do
		if m.x == x and m.y == y and m.facet == facet then
			m.kind  = kind or m.kind
			m.label = labelText or m.label
			return
		end
	end
	local stepNo = #THN.GroundMarkers + 1
	THN.GroundMarkers[stepNo] = {
		x     = x,
		y     = y,
		z     = z,
		facet = facet,
		kind  = kind or "treasure",
		step  = stepNo,
		label = labelText or tostring(stepNo),
	}
	if #THN.GroundMarkers > THN.MAX_SAVED_MARKERS then
		table.remove(THN.GroundMarkers, 1)
	end
	THN.SavePersistentData()
end

function THN.ExecuteDigForEntry(entry)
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

	-- Request ContextMenu "Dig For Treasure" (Action ID 305) directly on the Map / Dragon's Nest!
	-- Action 305 selects the map on the server and directly opens the ground target cursor ("どこを掘り返しますか？").
	THN.PendingDigMapId  = entry.id
	THN.PendingDigExpire = 15.0
	local mKind  = (entry.kind == "nest") and "nest" or "treasure"
	local mLabel = (entry.kind == "nest") and string.format("巣%d", #THN.GroundMarkers + 1) or tostring(#THN.GroundMarkers + 1)
	THN.RecordGroundMarker(px, py, pz, pFacet, mKind, mLabel)

	if ContextMenu and ContextMenu.RequestContextAction then
		pcall(ContextMenu.RequestContextAction, entry.id, 305)
	else
		local toolId = THN.FindDigToolInBackpack()
		if toolId and UserActionUseItem then
			pcall(UserActionUseItem, toolId, false)
		elseif UserActionUseItem then
			pcall(UserActionUseItem, entry.id, false)
		end
	end

	local mapIdx = 1
	for i, e in ipairs(THN.MapEntries) do
		if e.id == entry.id then mapIdx = i; break end
	end
	if entry.x and entry.y and entry.facet == pFacet then
		local dx = entry.x - px
		local dy = entry.y - py
		local dist = math.max(math.abs(dx), math.abs(dy))
		if dist > THN.DIG_RANGE_DIST and dist < 9000 then
			THN.NotifyChat(string.format("地図 #%d の発掘を開始しました（※目標 (%d, %d) まであと %dマス [%s] あります！4マス以内まで近づいて緑マークの地面をクリックしてください）。", mapIdx, entry.x, entry.y, dist, THN.GetDirectionString(dx, dy)))
		else
			THN.NotifyChat(string.format("地図 #%d を選択しました！出たカーソルで画面上の緑マークの地面をクリックしてください！", mapIdx))
		end
	else
		THN.NotifyChat(string.format("地図 #%d の発掘カーソルを起動しました。地面をクリックしてください！", mapIdx))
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

	local targetEntry = nil
	local srcId = tonumber(explicitSourceId) or (SystemData and tonumber(SystemData.TextSourceID)) or 0
	if srcId > 0 and THN.MapById[srcId] then
		targetEntry = THN.MapById[srcId]
	end
	if not targetEntry and (THN.PendingQueryMapId or 0) > 0 and ((THN.Clock or 0) - (THN.PendingQueryTime or -999)) <= 8.0 then
		targetEntry = THN.MapById[THN.PendingQueryMapId]
	end
	if not targetEntry and (THN.LastOpenedMapId or 0) > 0 then
		local lm = THN.MapById[THN.LastOpenedMapId]
		if lm and not lm.completed then
			targetEntry = lm
		end
	end
	if not targetEntry then
		local sel = THN.GetSelectedEntry()
		if sel and sel.kind == "nest" and not sel.completed and (not sel.x or not sel.y) then
			targetEntry = sel
		end
	end
	if not targetEntry then
		for _, e in ipairs(THN.MapEntries) do
			if e.kind == "nest" and not e.completed and (not e.x or not e.y) then
				targetEntry = e
				break
			end
		end
	end
	if not targetEntry then
		for _, e in ipairs(THN.MapEntries) do
			if not e.completed and (not e.x or not e.y) then
				targetEntry = e
				break
			end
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

	targetEntry.x             = nx
	targetEntry.y             = ny
	targetEntry.facet         = useFacet
	targetEntry.rawFacetKnown = true
	if targetEntry.facet == 5 and ny < 2400 then
		targetEntry.isEodon = true
	end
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

function THN.OnTextArrived()
	local txtW = SystemData and SystemData.Text
	if not txtW then return end
	local txt = THN.WToUTF8(txtW)
	if txt == "" then return end
	local low = txt:lower()

	-- 1. Dragon's Nest / Map coordinate message ("* 座標はおよそ ... と記録した *")
	THN.HandleRecordedCoordText(txtW, SystemData and SystemData.TextSourceID)

	-- 2. Detect treasure chest dug up or dragon nest discovered
	if txt:find("宝箱を掘り出", 1, true)
		or txt:find("宝を掘り当て", 1, true)
		or txt:find("巣を発見", 1, true)
		or low:find("you have found the treasure", 1, true)
		or low:find("you dig up a treasure chest", 1, true)
	then
		local targetId = THN.PendingDigMapId or THN.SelectedMapId
		local entry = targetId and THN.MapById[targetId]
		if entry then
			entry.completed = true
			THN.PendingDigChecks[#THN.PendingDigChecks + 1] = { itemId = entry.id, delay = 1.0 }
			THN.AutoAdvanceNextUncompleted()
			THN.SavePersistentData()
			THN.RecomputeRouteCandidates()
			THN.RefreshUI()
			THN.RefreshOpenContainers()
		end
	end
end

function THN.OnTargetCursor()
	-- Target cursor appeared for digging; keep PendingDigMapId alive
	if THN.PendingDigMapId then
		THN.PendingDigExpire = 15.0
	end
end

function THN.UpdateCameraProbeAndMarkers(dt)
	THN.GlowAccum = (THN.GlowAccum or 0) + dt

	local overlayWin = THN.OVERLAY_WIN
	local fxWin      = THN.GROUND_FX_WIN
	if not DoesWindowNameExist(overlayWin) then return end

	if not THN.Settings.Enabled or not THN.Settings.MarkerEnabled then
		WindowSetShowing(overlayWin, false)
		if DoesWindowNameExist(fxWin) then
			WindowSetShowing(fxWin, false)
		end
		return
	end

	local px, py, _, pFacet = THN.GetPlayerPos()
	if px == 0 and py == 0 then
		WindowSetShowing(overlayWin, false)
		if DoesWindowNameExist(fxWin) then WindowSetShowing(fxWin, false) end
		return
	end

	-- Attach 1x1 probe to player mobile if needed to get exact screen center
	local playerId = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId) or 0
	if playerId > 0 and THN.ProbeAttachedId ~= playerId and DoesWindowNameExist(THN.PROBE_WIN) and AttachWindowToWorldObject then
		pcall(AttachWindowToWorldObject, playerId, THN.PROBE_WIN)
		THN.ProbeAttachedId = playerId
	end

	local uiScale = InterfaceCore and InterfaceCore.scale or 1.0
	local centerX, centerY = 960 / uiScale, 540 / uiScale
	if THN.ProbeAttachedId and DoesWindowNameExist(THN.PROBE_WIN) then
		local sx, sy = WindowGetScreenPosition(THN.PROBE_WIN)
		if sx and sy and (sx > 10 or sy > 10) then
			centerX = sx / uiScale
			centerY = sy / uiScale + 22
		end
	end

	local halfTile = THN.PixelsPerHalfTile or 22.0
	WindowSetShowing(overlayWin, true)

	-- Render recorded step markers within 28 tiles on current facet
	local usedCount = 0
	for _, m in ipairs(THN.GroundMarkers) do
		if m.facet == pFacet then
			local dx = m.x - px
			local dy = m.y - py
			if math.abs(dx) <= 28 and math.abs(dy) <= 28 then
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
					local scrX = centerX + (dx - dy) * halfTile - 34
					local scrY = centerY + (dx + dy) * (halfTile * 0.5) - 12
					WindowClearAnchors(mWin)
					WindowAddAnchor(mWin, "topleft", overlayWin, "topleft", math.floor(scrX + 0.5), math.floor(scrY + 0.5))
					if DoesWindowNameExist(mWin .. "Tile") then
						if m.kind == "nest" then
							WindowSetTintColor(mWin .. "Tile", 255, 140, 60)
						else
							WindowSetTintColor(mWin .. "Tile", 90, 220, 255)
						end
					end
					if DoesWindowNameExist(mWin .. "Label") then
						LabelSetText(mWin .. "Label", W(m.label or tostring(m.step or "")))
					end
					WindowSetShowing(mWin, true)
				end
			end
		end
	end

	for i = usedCount + 1, #THN.OverlayPool do
		local mWin = THN.OverlayPool[i]
		if mWin and DoesWindowNameExist(mWin) then
			WindowSetShowing(mWin, false)
		end
	end

	-- Render bright green beacon on the active selected map's target tile when within 32 tiles
	local sel = THN.GetSelectedEntry()
	if DoesWindowNameExist(fxWin) then
		if sel and not sel.completed and sel.x and sel.y and sel.facet == pFacet then
			local dx = sel.x - px
			local dy = sel.y - py
			local dist = math.max(math.abs(dx), math.abs(dy))
			if dist <= 32 then
				local scrX = centerX + (dx - dy) * halfTile - 90
				local scrY = centerY + (dx + dy) * (halfTile * 0.5) - 60
				WindowClearAnchors(fxWin)
				WindowAddAnchor(fxWin, "topleft", "Root", "topleft", math.floor(scrX + 0.5), math.floor(scrY + 0.5))
				local pulse = 0.72 + 0.28 * math.sin((THN.GlowAccum or 0) * 5.0)
				WindowSetAlpha(fxWin, pulse)
				if DoesWindowNameExist(fxWin .. "TileOutline") then
					WindowSetTintColor(fxWin .. "TileOutline", 70, 255, 130)
				end
				if DoesWindowNameExist(fxWin .. "TileInner") then
					WindowSetTintColor(fxWin .. "TileInner", 255, 235, 80)
				end
				if DoesWindowNameExist(fxWin .. "BadgeBg") then
					WindowSetTintColor(fxWin .. "BadgeBg", 14, 24, 20)
					WindowSetAlpha(fxWin .. "BadgeBg", 0.86)
				end
				if DoesWindowNameExist(fxWin .. "Label") then
					local headTxt = (dist == 0) and "★ここを掘る！(0歩)" or string.format("★宝地点 あと%d歩", dist)
					LabelSetText(fxWin .. "Label", W(headTxt))
				end
				if DoesWindowNameExist(fxWin .. "CoordLabel") then
					LabelSetText(fxWin .. "CoordLabel", W(string.format("(%d, %d)", sel.x, sel.y)))
				end
				WindowSetShowing(fxWin, true)
			else
				WindowSetShowing(fxWin, false)
			end
		else
			WindowSetShowing(fxWin, false)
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
	if isEodon and MapWindow and MapWindow.EODON_MAIN_AREA then
		f    = 5
		area = MapWindow.EODON_MAIN_AREA
	end

	local mapIdx = 1
	for i, e in ipairs(THN.MapEntries) do
		if e.id == entry.id then mapIdx = i; break end
	end
	local navLabel = string.format("宝#%d(%d,%d)", mapIdx, entry.x, entry.y)

	if MapWindow and MapWindow.ActivateMap then
		pcall(MapWindow.ActivateMap)
		if MapWindow.JumpToLocation then
			pcall(MapWindow.JumpToLocation, entry.x, entry.y, f, area, navLabel)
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
		local wpLabel = string.format("★宝#%d(%d,%d)", mapIdx, entry.x, entry.y)
		if THN.LastWaypointId and UODeleteUserWaypoint then
			pcall(UODeleteUserWaypoint, THN.LastWaypointId)
		end
		local ok, wpId = pcall(UOCreateUserWaypoint, MapCommon.WaypointCustomType, entry.x, entry.y, f, W(wpLabel) .. L"_ICON_100010_SCALE_0.75")
		if ok and wpId then
			THN.LastWaypointId = wpId
			if MapCommon.UpdateWaypoints then
				pcall(MapCommon.UpdateWaypoints, MapCommon.ActiveView)
			end
		end
	end
end

THN.FocusOnWorldMap = THN.ShowOnMainMapWindow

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
	entry.x             = wx
	entry.y             = wy
	entry.facet         = useFacet
	entry.rawFacetKnown = true
	entry.isEodon       = (useFacet == 5 and wy < 2400)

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
	THN.NotifyChat(string.format("地図 #%d (%s) の宝座標を (%d, %d) に登録しました！", mapIdx, THN.GetEntryFacetDisplayName(entry), wx, wy))
end

-- Verbatim Onion Row Left-Click Selection Handler
function THN.OnRowSelectClicked(rowIdx)
	local row   = THN.RowPool and THN.RowPool[rowIdx]
	local entry = row and row.entry
	if not entry then return end

	if not THN.Settings.Enabled then
		THN.SetEnabled(true, true)
	end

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

	if entry.x and entry.y then
		THN.ShowOnMainMapWindow(entry, THN.GetActiveCandidate())
	else
		if entry.kind == "nest" and UserActionUseItem then
			THN.PendingQueryMapId     = entry.id
			THN.PendingQueryTime      = THN.Clock or 0
			THN.OpenMainMapAfterQuery = entry.id
			THN.SuppressCourseMapTime = (THN.Clock or 0) + 4.0
			pcall(UserActionUseItem, entry.id, false)
		else
			THN.OpenWorldMapForFacet(entry.facet, entry)
			if THN.Settings.ShowCourseMap and UserActionUseItem then
				pcall(UserActionUseItem, entry.id, false)
			end
		end
	end
end

-- Verbatim Onion Row [開く] Button Handler
function THN.OnRowOpenClicked(rowIdx)
	local row   = THN.RowPool and THN.RowPool[rowIdx]
	local entry = row and row.entry
	if not entry then return end

	if not THN.Settings.Enabled then
		THN.SetEnabled(true, true)
	end

	THN.SelectedMapId  = entry.id
	THN.CandidateIndex = 1
	THN.SavePersistentData()
	THN.RecomputeRouteCandidates()

	if entry.x and entry.y then
		THN.ShowOnMainMapWindow(entry, THN.GetActiveCandidate())
		if THN.Settings.ShowCourseMap and UserActionUseItem then
			pcall(UserActionUseItem, entry.id, false)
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
	else
		THN.OpenWorldMapForFacet(entry.facet, entry)
		if UserActionUseItem then
			pcall(UserActionUseItem, entry.id, false)
		end
	end

	THN.RefreshUI()
	THN.RefreshOpenContainers()
end

function THN.InstallHooks()
	if THN.HooksInstalled then return end
	THN.HooksInstalled = true

	-- 1. Hook OverheadText.ShowOverheadText so Dragon's Nest "* 座標はおよそ ... と記録した *" is always captured
	if OverheadText and type(OverheadText.ShowOverheadText) == "function" and not THN._OrigShowOverheadText then
		THN._OrigShowOverheadText = OverheadText.ShowOverheadText
		OverheadText.ShowOverheadText = function(...)
			if SystemData and SystemData.Text then
				pcall(THN.HandleRecordedCoordText, SystemData.Text, SystemData.TextSourceID)
			end
			return THN._OrigShowOverheadText(...)
		end
	end

	-- 1b. Hook UserActionUseItem so double-clicking a Runebook or Runic Atlas records its item serial & custom title
	if type(UserActionUseItem) == "function" and not THN._OrigUserActionUseItem then
		THN._OrigUserActionUseItem = UserActionUseItem
		UserActionUseItem = function(itemId, ...)
			pcall(THN.TrackItemUseForBooks, itemId)
			return THN._OrigUserActionUseItem(itemId, ...)
		end
	end

	-- 2. Hook MapWindow Ctrl+LeftClick & Right-Click ContextMenu for assigning coordinates to unset Treasure Maps
	if MapWindow then
		if type(MapWindow.MapOnLButtonDown) == "function" and not THN._OrigMapOnLButtonDown then
			THN._OrigMapOnLButtonDown = MapWindow.MapOnLButtonDown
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
				return THN._OrigMapOnLButtonDown(flags, x, y, ...)
			end
		end

		if type(MapWindow.MapOnRButtonUp) == "function" and not THN._OrigMapOnRButtonUp then
			THN._OrigMapOnRButtonUp = MapWindow.MapOnRButtonUp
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
								W(string.format("★宝の地図 #%d にこの座標を登録 (%d, %d)", candIdx, wx, wy)),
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
						local okCall, res = pcall(THN._OrigMapOnRButtonUp, flags, x, y, ...)
						ContextMenu.ActivateLuaContextMenu = origActivate
						if okCall then return res end
						return
					end
				end
				return THN._OrigMapOnRButtonUp(flags, x, y, ...)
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
function THN.RegisterActionData()
	if not (ActionsWindow and ActionsWindow.ActionData) then return end

	ActionsWindow.ActionData[THN.ACTION_ID] = {
		type         = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 57,
		iconId       = THN.ICON_ID,
		nameString   = W("[トレハン] トレハン地図ナビ開閉"),
		detailString = W("トレハン地図ナビ画面の表示/非表示を切り替えます。ホットバーへのドラッグ登録にも対応しています。"),
		command      = THN.COMMAND_W,
		category     = "utility",
	}
	ActionsWindow.ActionData[THN.DIG_ACTION_ID] = {
		type         = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 57,
		iconId       = THN.ICON_ID,
		nameString   = W("[トレハン] 現在地の宝・竜の巣を掘る"),
		detailString = W("選択中の宝の地図または竜の巣の発掘・調査をワンクリックで実行します。"),
		command      = THN.DIG_COMMAND_W,
		category     = "utility",
	}

	if ActionsWindow.Groups then
		for _, grp in ipairs(ActionsWindow.Groups) do
			if grp.name == "utility" and type(grp.index) == "table" then
				local hasMain, hasDig = false, false
				for _, id in ipairs(grp.index) do
					if id == THN.ACTION_ID then hasMain = true end
					if id == THN.DIG_ACTION_ID then hasDig = true end
				end
				if not hasMain then grp.index[#grp.index + 1] = THN.ACTION_ID end
				if not hasDig then grp.index[#grp.index + 1] = THN.DIG_ACTION_ID end
				break
			end
		end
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
	if not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
	local totalMaps = #THN.MapEntries
	local doneMaps  = 0
	for _, e in ipairs(THN.MapEntries) do
		if e.completed then doneMaps = doneMaps + 1 end
	end
	local activeMaps = totalMaps - doneMaps
	local stLine = THN.Settings.Enabled and "状態: 起動中:ON" or "状態: 停止中:OFF"
	local mapLine = string.format("登録地図: 全 %d 枚 (未発掘 %d / 掘出済 %d) ｜ 記憶ルーン: %d 個", totalMaps, activeMaps, doneMaps, #THN.RuneEntries)
	local selEntry, selIdx = THN.GetSelectedEntry()
	local selLine = selEntry
		and string.format("選択中: #%d %s %s", selIdx, tostring(selEntry.title or "宝の地図"), (selEntry.x and selEntry.y) and string.format("%s(%d,%d)", THN.GetEntryFacetDisplayName(selEntry), selEntry.x, selEntry.y) or string.format("%s(座標未設定)", THN.GetEntryFacetDisplayName(selEntry)))
		or "選択中: なし（左クリックでナビ画面を開閉 / 右クリックでメニュー）"

	Tooltips.CreateTextOnlyTooltip(slotWin or windowName, nil)
	Tooltips.SetTooltipText(1, 1, W("★ トレハン地図ナビ"))
	Tooltips.SetTooltipColor(1, 1, 255, 215, 65)
	Tooltips.SetTooltipText(2, 1, W(stLine))
	if THN.Settings.Enabled then
		Tooltips.SetTooltipColor(2, 1, 110, 255, 160)
	else
		Tooltips.SetTooltipColor(2, 1, 190, 200, 215)
	end
	Tooltips.SetTooltipText(3, 1, W(mapLine))
	Tooltips.SetTooltipColor(3, 1, 215, 230, 245)
	Tooltips.SetTooltipText(4, 1, W(selLine))
	Tooltips.SetTooltipColor(4, 1, 180, 215, 240)
	if bindingText and bindingText ~= L"" then
		Tooltips.SetTooltipText(5, 1, bindingText)
		Tooltips.SetTooltipColor(5, 1, 255, 230, 120)
	end
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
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
		THN.Settings.MarkerEnabled = not THN.Settings.MarkerEnabled
		THN.SaveAllSettings()
		THN.RefreshUI()
		return true
	elseif returnCode == THN.CTX_CLEAR_MARKERS then
		THN.GroundMarkers = {}
		THN.SavePersistentData()
		THN.RefreshUI()
		return true
	elseif returnCode == THN.CTX_OPEN_SETTINGS then
		THN.OpenSettingsWindow()
		return true
	elseif returnCode == THN.CTX_SPAWN_HOTBAR then
		THN.DragOrSpawnHotbar()
		return true
	elseif returnCode == THN.CTX_CLEAR_HOME then
		THN.Settings.HomeRuneKey = ""
		THN.SaveAllSettings()
		THN.RefreshUI()
		THN.RefreshSettingsUI()
		return true
	elseif type(returnCode) == "number" and returnCode > THN.CTX_HOME_PICK_BASE and returnCode <= THN.CTX_HOME_PICK_BASE + THN.MAX_SAVED_RUNES + 50 then
		local rIdx = returnCode - THN.CTX_HOME_PICK_BASE
		local r = THN.RuneEntries[rIdx]
		if r then
			THN.Settings.HomeRuneKey = THN.MakeRuneKey(r)
			THN.SaveAllSettings()
			THN.NotifyChat(string.format("自宅ルーンを「%s」に設定しました。", tostring(r.name or "自宅")))
			THN.RefreshUI()
			THN.RefreshSettingsUI()
		end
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
	local sc = baseScale or 0.86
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
	local cTbl = {
		r = (col and col.r) or 20,
		g = (col and col.g) or 25,
		b = (col and col.b) or 34,
		a = alpha or (col and col.a) or 0.96,
	}
	if UI and UI.Cards and UI.Cards[cardName] then
		UI.Cards[cardName].bg = cTbl
	end
	if UI and UI.ApplyStyle and DoesWindowNameExist(cardName .. "BG") then
		UI.ApplyStyle(cardName .. "BG", cTbl)
	elseif DoesWindowNameExist(cardName .. "BG") then
		WindowSetTintColor(cardName .. "BG", cTbl.r, cTbl.g, cTbl.b)
		WindowSetAlpha(cardName .. "BG", cTbl.a)
	end
end

local function SetRowSelectButtonVisual(btnName, bgCol, borderCol, hoverBgCol, hoverBorderCol)
	if not btnName or not DoesWindowNameExist(btnName) then return end
	local UI = Artemis.UI
	if UI and UI.Buttons and UI.Buttons[btnName] then
		local meta = UI.Buttons[btnName]
		meta.bg              = bgCol
		meta.border          = borderCol
		meta.hasCustomBg     = true
		meta.hasCustomBorder = true
		meta.hoverBg         = hoverBgCol or bgCol
		meta.hoverBorder     = hoverBorderCol or borderCol
	end
	if UI and UI.ApplyStyle then
		if DoesWindowNameExist(btnName .. "BG") then
			UI.ApplyStyle(btnName .. "BG", bgCol)
		end
		if DoesWindowNameExist(btnName .. "Border") then
			UI.ApplyStyle(btnName .. "Border", borderCol)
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
	if c.lblLockState and DoesWindowNameExist(c.lblLockState) then
		local tc = isLocked
			and { r = 245, g = 195, b = 65 }
			or ((T and T.Colors and T.Colors.TextSecondary) or { r = 185, g = 205, b = 225 })
		SetFittedLabel(c.lblLockState, isLocked and "固定中" or "移動可", 52, 0.84, tc)
	end
	if c.lblHeaderHint and DoesWindowNameExist(c.lblHeaderHint) then
		local hc = (T and T.Colors and T.Colors.TextPrimary) or { r = 230, g = 238, b = 248 }
		SetFittedLabel(
			c.lblHeaderHint,
			isLocked and "トレハン地図ナビ [位置ロック固定中]" or "トレハン地図ナビ [上部バーをドラッグで移動]",
			606, 0.86, hc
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

function THN.BuildMainWindow()
	if THN.MainBuilt and DoesWindowNameExist(THN.WIN_NAME) then return end
	local UI = Artemis.UI
	local T  = Artemis.Theme
	if not UI then return end

	if DoesWindowNameExist(THN.WIN_NAME) then
		DestroyWindow(THN.WIN_NAME)
	end

	local win = THN.WIN_NAME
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
	-- [Row 0] Added Draggable Window Frame Header Bar (y = 0..28)
	-- ============================================================
	local hdrCol = (T and T.Colors and T.Colors.BgHeader) or { r = 20, g = 26, b = 36 }
	c.headerBg = UI.CreateRect(win, win .. "TopHeaderBg", {
		layer  = "background",
		x      = 2,
		y      = 3,
		width  = THN.WIN_W - 4,
		height = 25,
		color  = { r = hdrCol.r, g = hdrCol.g, b = hdrCol.b, a = 0.96 },
	})

	c.btnLock = UI.CreateIconButton(win, win .. "BtnLock", {
		x              = 8,
		y              = 4,
		width          = 22,
		height         = 20,
		icon           = THN.Settings.Locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
		iconSize       = 14,
		iconSourceSize = 64,
		style          = "ghost",
		tooltip        = "ウィンドウの位置ロック切替\n解除(移動可)にするとヘッダーをドラッグして自由に移動できます。",
		onClick        = function() THN.ToggleWindowLock() end,
	})

	c.lblLockState = UI.CreateLabel(win, win .. "LblLockState", {
		x         = 34,
		y         = 6,
		width     = 54,
		height    = 18,
		text      = "移動可",
		fontScale = 0.84,
		color     = (T and T.Colors and T.Colors.TextSecondary) or { r = 185, g = 205, b = 225 },
	})

	c.lblHeaderHint = UI.CreateLabel(win, win .. "LblHeaderHint", {
		x         = 94,
		y         = 6,
		width     = 610,
		height    = 18,
		text      = "トレハン地図ナビ [上部バーをドラッグで移動]",
		fontScale = 0.86,
		color     = (T and T.Colors and T.Colors.TextPrimary) or { r = 230, g = 238, b = 248 },
	})

	c.btnHotbarTop = UI.CreateButton(win, win .. "BtnHotbarTop", {
		x         = 712,
		y         = 4,
		width     = 72,
		height    = 20,
		labelY    = 2,
		text      = "★HB登録",
		style     = "ghost",
		fontScale = 0.84,
		tooltip   = "左クリック: トレハン地図ナビの1枠ホットバーを生成\n右クリック: クイック操作メニューを開く",
		onClick   = function() THN.DragOrSpawnHotbar() end,
		onRClick  = function() THN.OpenHeaderContextMenu() end,
	})

	c.btnHeaderClose = UI.CreateButton(win, win .. "HeaderCloseBtn", {
		x         = 788,
		y         = 4,
		width     = 24,
		height    = 20,
		labelY    = 2,
		text      = "×",
		style     = "danger",
		fontScale = 0.88,
		tooltip   = "トレハン地図ナビを閉じます",
		onClick   = function() THN.HideWindow() end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", { x = 6, y = 28, width = THN.WIN_W - 12, height = 1 })

	-- ============================================================
	-- [Row 1] Verbatim Onion Menu Row (y = 36, h = 24)
	-- ============================================================
	c.lblMenuTitle = UI.CreateLabel(win, win .. "Title", {
		x         = 12,
		y         = 39,
		width     = 160,
		height    = 20,
		text      = "★ トレハン地図ナビ",
		fontScale = 0.90,
		color     = { r = 255, g = 215, b = 0 },
	})

	c.btnPower = UI.CreateButton(win, win .. "PowerToggleBtn", {
		x         = 174,
		y         = 36,
		width     = 98,
		height    = 24,
		labelY    = 4,
		text      = "停止中:OFF",
		style     = "ghost",
		fontScale = 0.86,
		tooltip   = "トレハン・竜の巣ナビ全体の起動(ON) / 停止(OFF)を切り替えます。",
		onClick   = function() THN.SetEnabled(not THN.Settings.Enabled) end,
	})

	c.btnMarker = UI.CreateButton(win, win .. "MarkerToggleBtn", {
		x         = 275,
		y         = 36,
		width     = 98,
		height    = 24,
		labelY    = 4,
		text      = "マーク:OFF",
		style     = "ghost",
		fontScale = 0.86,
		tooltip   = "フィールド地面への宝地点・探索印マーカー表示のON/OFFを切り替えます。",
		onClick   = function()
			THN.Settings.MarkerEnabled = not THN.Settings.MarkerEnabled
			THN.SaveAllSettings()
			THN.RefreshUI()
		end,
	})

	c.btnGridClear = UI.CreateButton(win, win .. "GridClearBtn", {
		x         = 376,
		y         = 36,
		width     = 86,
		height    = 24,
		labelY    = 4,
		text      = "マーク消",
		style     = "ghost",
		fontScale = 0.86,
		tooltip   = "地面に記録した発掘印マーカーをすべて消去します。",
		onClick   = function()
			THN.GroundMarkers = {}
			THN.SavePersistentData()
			THN.RefreshUI()
		end,
	})

	c.btnCourseMap = UI.CreateButton(win, win .. "CourseMapToggleBtn", {
		x         = 465,
		y         = 36,
		width     = 150,
		height    = 24,
		labelY    = 4,
		text      = "☑宝の地図も開く",
		style     = "primary",
		fontScale = 0.84,
		tooltip   = "地図を [開く] で表示した際、全体地図と一緒に宝の地図(羊皮紙ウィンドウ)も開くか切り替えます。",
		onClick   = function()
			THN.Settings.ShowCourseMap = not THN.Settings.ShowCourseMap
			THN.SaveAllSettings()
			THN.RefreshUI()
		end,
	})

	c.btnScan = UI.CreateButton(win, win .. "ScanBtn", {
		x         = 618,
		y         = 36,
		width     = 92,
		height    = 24,
		labelY    = 4,
		text      = "袋スキャン",
		style     = "ghost",
		fontScale = 0.86,
		tooltip   = "バックパックおよび開いている小袋内の宝の地図・竜の巣・SOSを一括スキャンし、座標取得＆色分けを適用します。",
		onClick   = function() THN.OnScanButtonClicked() end,
	})

	c.btnSettings = UI.CreateButton(win, win .. "SettingsBtn", {
		x         = 713,
		y         = 36,
		width     = 66,
		height    = 24,
		labelY    = 4,
		text      = "設定",
		style     = "ghost",
		fontScale = 0.86,
		tooltip   = "使用する転送装置の選択・ルーンブック/アトラス読み取り設定画面を開閉します。",
		onClick   = function() THN.ToggleSettings() end,
	})

	c.btnMenuClose = UI.CreateButton(win, win .. "MenuCloseBtn", {
		x         = 784,
		y         = 36,
		width     = 24,
		height    = 24,
		labelY    = 4,
		text      = "×",
		style     = "danger",
		fontScale = 0.90,
		tooltip   = "トレハン地図ナビを閉じます",
		onClick   = function() THN.HideWindow() end,
	})

	-- ============================================================
	-- [Row 2] Verbatim Onion Status & Home Row (y = 64, h = 24)
	-- ============================================================
	c.lblInfo = UI.CreateLabel(win, win .. "InfoText", {
		x         = 12,
		y         = 67,
		width     = 626,
		height    = 20,
		text      = "状態: 【停止中:OFF】 (バッグ内の地図チェック・ナビ・自動選択は停止中)",
		fontScale = 0.86,
		color     = (T and T.Colors and T.Colors.TextSecondary) or { r = 195, g = 210, b = 228 },
	})

	c.lblHome = UI.CreateLabel(win, win .. "HomeLabel", {
		x         = 642,
		y         = 67,
		width     = 52,
		height    = 20,
		text      = "自宅:",
		align     = "right",
		fontScale = 0.86,
		color     = (T and T.Colors and T.Colors.TextSecondary) or { r = 195, g = 210, b = 225 },
	})

	c.btnHomeR = UI.CreateButton(win, win .. "HomeRBtn", {
		x         = 700,
		y         = 63,
		width     = 34,
		height    = 24,
		labelY    = 4,
		text      = "R",
		style     = "ghost",
		fontScale = 0.90,
		tooltip   = "自宅ルーンへ Recall (リコール)\n右クリック: 記憶済みルーン一覧から自宅ルーンを指定",
		onClick   = function() THN.OnHomeTravelClicked("RECALL_SPELL") end,
		onRClick  = function() THN.OnHomeButtonRClicked() end,
	})

	c.btnHomeG = UI.CreateButton(win, win .. "HomeGBtn", {
		x         = 737,
		y         = 63,
		width     = 34,
		height    = 24,
		labelY    = 4,
		text      = "G",
		style     = "ghost",
		fontScale = 0.90,
		tooltip   = "自宅ルーンへ Gate Travel (ゲートトラベル)\n右クリック: 記憶済みルーン一覧から自宅ルーンを指定",
		onClick   = function() THN.OnHomeTravelClicked("GATE_TRAVEL") end,
		onRClick  = function() THN.OnHomeButtonRClicked() end,
	})

	c.btnHomeJ = UI.CreateButton(win, win .. "HomeJBtn", {
		x         = 774,
		y         = 63,
		width     = 34,
		height    = 24,
		labelY    = 4,
		text      = "J",
		style     = "ghost",
		fontScale = 0.90,
		tooltip   = "自宅ルーンへ Sacred Journey (騎士道ジャンプ)\n右クリック: 記憶済みルーン一覧から自宅ルーンを指定",
		onClick   = function() THN.OnHomeTravelClicked("SACRED_JOURNEY") end,
		onRClick  = function() THN.OnHomeButtonRClicked() end,
	})

	-- ============================================================
	-- [Row 3] Verbatim Onion 2-Line Dig Banner (y = 90, w = 796, h = 52)
	-- ============================================================
	c.arrivalGlow = UI.CreateRect(win, win .. "ArrivalGlow", {
		layer  = "background",
		x      = 10,
		y      = 88,
		width  = 800,
		height = 56,
		color  = { r = 80, g = 255, b = 140, a = 0.0 },
	})
	WindowSetShowing(c.arrivalGlow, false)

	c.digCard = UI.CreateCard(win, win .. "DigCard", {
		x       = 12,
		y       = 90,
		width   = 796,
		height  = 52,
		tooltip = "クリックで選択中の宝の地図の発掘・竜の巣調査を実行します。\n停止中(OFF)の場合はクリックで起動(ON)します。",
		onClick = function() THN.OnDigButtonClicked() end,
	})

	c.digMainLabel = UI.CreateLabel(c.digCard, c.digCard .. "MainLabel", {
		x         = 8,
		y         = 6,
		width     = 780,
		height    = 22,
		text      = "■ トレハン・竜の巣ナビは現在 【停止中:OFF】 です",
		align     = "center",
		fontScale = 0.94,
		color     = { r = 240, g = 244, b = 250 },
	})

	c.digSubLabel = UI.CreateLabel(c.digCard, c.digCard .. "SubLabel", {
		x         = 8,
		y         = 29,
		width     = 780,
		height    = 20,
		text      = "ここをクリック（または上部の [停止中:OFF]）で起動(ON)します",
		align     = "center",
		fontScale = 0.86,
		color     = { r = 195, g = 212, b = 232 },
	})

	-- ============================================================
	-- [Row 4] Verbatim Onion 3-Line Nearest Teleport Guide Bar (y = 148, w = 796, h = 68)
	-- ============================================================
	c.teleBar = UI.CreateCard(win, win .. "TeleportBar", {
		x      = 12,
		y      = 148,
		width  = 796,
		height = 68,
	})

	local focusBg = (T and T.Colors and T.Colors.BgInput) or { r = 14, g = 18, b = 26 }
	c.teleFocusCard = UI.CreateCard(c.teleBar, c.teleBar .. "FocusCard", {
		x       = 2,
		y       = 2,
		width   = 540,
		height  = 64,
		bg      = { r = focusBg.r, g = focusBg.g, b = focusBg.b, a = 0.94 },
		tooltip = "左クリック: 最寄り候補 ① → ② → ③ を切り替え ＆ 全体マップに位置を表示\n右クリック: 全体マップで宝地点をピン表示",
		onClick = function()
			if #THN.CurrentCandidates > 1 then
				THN.CandidateIndex = (THN.CandidateIndex % #THN.CurrentCandidates) + 1
			end
			local sel = THN.GetSelectedEntry()
			local cand = THN.GetActiveCandidate()
			if sel and sel.x and sel.y then
				THN.FocusOnWorldMap(sel, cand)
			end
			THN.RefreshUI()
		end,
		onRClick = function()
			local sel = THN.GetSelectedEntry()
			local cand = THN.GetActiveCandidate()
			if sel and sel.x and sel.y then
				THN.FocusOnWorldMap(sel, cand)
			end
		end,
	})

	c.teleLine1 = UI.CreateLabel(c.teleFocusCard, c.teleFocusCard .. "MainLabel", {
		x         = 6,
		y         = 4,
		width     = 528,
		height    = 19,
		text      = "",
		fontScale = 0.85,
		color     = { r = 255, g = 225, b = 95 },
	})
	c.teleLine2 = UI.CreateLabel(c.teleFocusCard, c.teleFocusCard .. "SubLabel", {
		x         = 6,
		y         = 24,
		width     = 528,
		height    = 19,
		text      = "",
		fontScale = 0.84,
		color     = { r = 205, g = 224, b = 242 },
	})
	c.teleLine3 = UI.CreateLabel(c.teleFocusCard, c.teleFocusCard .. "ThirdLabel", {
		x         = 6,
		y         = 44,
		width     = 528,
		height    = 19,
		text      = "",
		fontScale = 0.84,
		color     = { r = 165, g = 235, b = 212 },
	})

	c.btnRecall = UI.CreateButton(c.teleBar, c.teleBar .. "RecallBtn", {
		x         = 546,
		y         = 17,
		width     = 64,
		height    = 34,
		labelY    = 9,
		text      = "Recall",
		style     = "primary",
		fontScale = 0.88,
		tooltip   = "選択中の最寄りルーンへ Recall (リコール) で移動します。",
		onClick   = function() THN.OnRecallClicked() end,
	})
	c.btnGate = UI.CreateButton(c.teleBar, c.teleBar .. "GateBtn", {
		x         = 614,
		y         = 17,
		width     = 52,
		height    = 34,
		labelY    = 9,
		text      = "Gate",
		style     = "ghost",
		fontScale = 0.88,
		tooltip   = "選択中の最寄りルーンへ Gate Travel (ゲート) を開きます。",
		onClick   = function() THN.OnGateClicked() end,
	})
	c.btnJourney = UI.CreateButton(c.teleBar, c.teleBar .. "JourneyBtn", {
		x         = 670,
		y         = 17,
		width     = 72,
		height    = 34,
		labelY    = 9,
		text      = "Journey",
		style     = "ghost",
		fontScale = 0.88,
		tooltip   = "選択中の最寄りルーンへ Sacred Journey (騎士道) で移動します。",
		onClick   = function() THN.OnJourneyClicked() end,
	})
	c.btnSay = UI.CreateButton(c.teleBar, c.teleBar .. "SayBtn", {
		x         = 746,
		y         = 17,
		width     = 44,
		height    = 34,
		labelY    = 9,
		text      = "Say",
		style     = "ghost",
		fontScale = 0.88,
		tooltip   = "クリスタル転送台・背徳のクリスタル転送台の転送コマンドを自動発言します。",
		onClick   = function() THN.OnSayClicked() end,
	})

	-- ============================================================
	-- [Row 5] Verbatim Onion List Control Bar (y = 222, h = 24)
	-- ============================================================
	c.lblPageSummary = UI.CreateLabel(win, win .. "PageLabel", {
		x         = 14,
		y         = 225,
		width     = 500,
		height    = 20,
		text      = "登録地図一覧: 全 0 枚 (未発掘 0 枚 / 掘出済 0 枚)",
		fontScale = 0.86,
		color     = (T and T.Colors and T.Colors.TextPrimary) or { r = 230, g = 238, b = 248 },
	})

	c.btnClearDone = UI.CreateButton(win, win .. "ClearBtn", {
		x         = 522,
		y         = 222,
		width     = 96,
		height    = 24,
		labelY    = 4,
		text      = "済を削除",
		style     = "ghost",
		fontScale = 0.86,
		tooltip   = "一覧から発掘完了済み(掘出済)の地図のみを一括削除します。",
		onClick   = function()
			THN.DismissedMapIds = THN.DismissedMapIds or {}
			for i = #THN.MapEntries, 1, -1 do
				local e = THN.MapEntries[i]
				if e.completed then
					THN.DismissedMapIds[e.id] = true
					THN.MapById[e.id]         = nil
					table.remove(THN.MapEntries, i)
				end
			end
			THN.EnsureValidSelection()
			THN.EnsureValidPage(true)
			THN.SavePersistentData()
			THN.RecomputeRouteCandidates()
			THN.RefreshUI()
			THN.RefreshOpenContainers()
		end,
	})

	c.btnClearAll = UI.CreateButton(win, win .. "ClearAllBtn", {
		x         = 624,
		y         = 222,
		width     = 94,
		height    = 24,
		labelY    = 4,
		text      = "全クリア",
		style     = "danger",
		fontScale = 0.86,
		tooltip   = "登録地図一覧をすべてクリアします（実際のアイテムは消えません）。",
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
			THN.SavePersistentData()
			THN.RecomputeRouteCandidates()
			THN.RefreshUI()
			THN.RefreshOpenContainers()
		end,
	})

	c.btnFooterClose = UI.CreateButton(win, win .. "FooterCloseBtn", {
		x         = 724,
		y         = 222,
		width     = 84,
		height    = 24,
		labelY    = 4,
		text      = "閉じる",
		style     = "ghost",
		fontScale = 0.86,
		tooltip   = "トレハン地図ナビを閉じます",
		onClick   = function() THN.HideWindow() end,
	})

	-- ============================================================
	-- [Row 6] Page-Switched 5-Row Map List Card (y = 250, w = 796, h = 166)
	--         Direct child of win + real <Button layer="popup"> rows!
	-- ============================================================
	c.listCard = UI.CreateCard(win, win .. "ListCard", {
		x           = 12,
		y           = 250,
		width       = 796,
		height      = 166,
		handleInput = true,
	})

	c.lblEmptyList = UI.CreateLabel(c.listCard, c.listCard .. "EmptyLabel", {
		x         = 16,
		y         = 74,
		width     = 764,
		height    = 22,
		text      = "登録された宝の地図はありません。[袋スキャン] を押すかロッカーから地図を取り出してください。",
		align     = "center",
		fontScale = 0.88,
		color     = (T and T.Colors and T.Colors.TextSecondary) or { r = 175, g = 190, b = 210 },
	})

	THN.RowPool = {}
	for r = 1, THN.ROWS_PER_PAGE do
		local ry     = 4 + (r - 1) * 32
		local rowIdx = r
		local rBase  = c.listCard .. "Row" .. tostring(r)

		local selBtnName = rBase .. "SelectBtn"
		if not DoesWindowNameExist(selBtnName) then
			CreateWindowFromTemplate(selBtnName, "TreasureHuntNaviRowSelectBtnTemplate", c.listCard)
		end
		local selBtn = UI.CreateButton(c.listCard, selBtnName, {
			x          = 4,
			y          = ry,
			width      = 598,
			height     = 28,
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

		local lblBadge = UI.CreateLabel(selBtn, selBtn .. "Badge", {
			x         = 6,
			y         = 6,
			width     = 46,
			height    = 20,
			text      = "#1",
			fontScale = 0.86,
			color     = { r = 255, g = 215, b = 60 },
		})
		local lblTitle = UI.CreateLabel(selBtn, selBtn .. "Title", {
			x         = 54,
			y         = 6,
			width     = 302,
			height    = 20,
			text      = "",
			fontScale = 0.86,
			color     = { r = 240, g = 244, b = 250 },
		})
		local lblCoords = UI.CreateLabel(selBtn, selBtn .. "Coords", {
			x         = 358,
			y         = 6,
			width     = 148,
			height    = 20,
			text      = "",
			fontScale = 0.84,
			color     = { r = 185, g = 220, b = 245 },
		})
		local lblStatus = UI.CreateLabel(selBtn, selBtn .. "Status", {
			x         = 508,
			y         = 6,
			width     = 84,
			height    = 20,
			text      = "",
			align     = "right",
			fontScale = 0.82,
			color     = { r = 200, g = 212, b = 228 },
		})

		local btnOpen = UI.CreateButton(c.listCard, rBase .. "OpenBtn", {
			x         = 606,
			y         = ry + 1,
			width     = 58,
			height    = 26,
			labelY    = 5,
			text      = "開く",
			style     = "ghost",
			fontScale = 0.88,
			tooltip   = "この地図を選択して全体地図に表示します（[☑宝の地図も開く] がONの時は羊皮紙の地図も開きます）。",
			onClick   = function()
				THN.OnRowOpenClicked(rowIdx)
			end,
		})

		local btnDig = UI.CreateButton(c.listCard, rBase .. "DigRowBtn", {
			x         = 668,
			y         = ry + 1,
			width     = 58,
			height    = 26,
			labelY    = 5,
			text      = "掘る",
			style     = "primary",
			fontScale = 0.88,
			tooltip   = "この地図を選択して発掘（竜の巣の場合は調査）を実行します。",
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
			x         = 730,
			y         = ry + 1,
			width     = 58,
			height    = 26,
			labelY    = 5,
			text      = "削除",
			style     = "danger",
			fontScale = 0.88,
			tooltip   = "この地図をナビ一覧から削除します（バッグ内の地図本体は消えません）。",
			onClick   = function()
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
					THN.EnsureValidSelection()
					THN.EnsureValidPage(false)
					THN.SavePersistentData()
					THN.RecomputeRouteCandidates()
					THN.RefreshUI()
					THN.RefreshOpenContainers()
				end
			end,
		})

		THN.RowPool[r] = {
			selBtn    = selBtn,
			lblBadge  = lblBadge,
			lblTitle  = lblTitle,
			lblCoords = lblCoords,
			lblStatus = lblStatus,
			btnOpen   = btnOpen,
			btnDig    = btnDig,
			btnDel    = btnDel,
			entry     = nil,
		}
	end

	-- ============================================================
	-- [Row 7] Dedicated Page-Switching Bar (y = 421, h = 26)
	-- ============================================================
	c.btnPrevPage = UI.CreateButton(win, win .. "PrevPageBtn", {
		x         = 262,
		y         = 421,
		width     = 96,
		height    = 26,
		labelY    = 5,
		text      = "◀ 前頁",
		style     = "ghost",
		fontScale = 0.88,
		tooltip   = "前のページを表示します（一覧上でマウスホイール回転でも切替可能）",
		onClick   = function() THN.OnPrevPageClicked() end,
	})

	c.lblPageNum = UI.CreateLabel(win, win .. "PageNumLabel", {
		x         = 364,
		y         = 426,
		width     = 92,
		height    = 20,
		text      = "1 / 1 頁",
		align     = "center",
		fontScale = 0.88,
		color     = (T and T.Colors and T.Colors.TextPrimary) or { r = 232, g = 240, b = 250 },
	})

	c.btnNextPage = UI.CreateButton(win, win .. "NextPageBtn", {
		x         = 462,
		y         = 421,
		width     = 96,
		height    = 26,
		labelY    = 5,
		text      = "次頁 ▶",
		style     = "ghost",
		fontScale = 0.88,
		tooltip   = "次のページを表示します（一覧上でマウスホイール回転でも切替可能）",
		onClick   = function() THN.OnNextPageClicked() end,
	})

	THN.MainBuilt = true
	THN.ApplyWindowLockVisuals()
end

----------------------------------------------------------------
-- 14. UI Construction: Verbatim Settings Window (820 x 368px)
----------------------------------------------------------------
function THN.BuildSettingsWindow()
	if THN.SettingsBuilt and DoesWindowNameExist(THN.SET_WIN_NAME) then return end
	local UI = Artemis.UI
	local T  = Artemis.Theme
	if not UI then return end

	if DoesWindowNameExist(THN.SET_WIN_NAME) then
		DestroyWindow(THN.SET_WIN_NAME)
	end

	local win = THN.SET_WIN_NAME
	UI.CreateWindow(win, {
		width        = THN.SET_W,
		height       = THN.SET_H,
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
		x         = 16,
		y         = 10,
		width     = 640,
		height    = 24,
		text      = "★ トレハン地図ナビ 設定・ルーン読取",
		fontScale = 0.94,
		color     = { r = 255, g = 215, b = 0 },
	})

	sc.btnClose = UI.CreateButton(win, win .. "CloseBtn", {
		x         = 786,
		y         = 8,
		width     = 24,
		height    = 22,
		labelY    = 3,
		text      = "×",
		style     = "danger",
		fontScale = 0.90,
		tooltip   = "設定画面を閉じます",
		onClick   = function() THN.HideSettingsWindow() end,
	})

	sc.lblDevSection = UI.CreateLabel(win, win .. "DevSectionLabel", {
		x         = 16,
		y         = 42,
		width     = 788,
		height    = 20,
		text      = "■ 使用する転送装置・本の選択 (チェック☑が入っている装置のみ最寄り検索に使用)",
		fontScale = 0.88,
		color     = { r = 135, g = 220, b = 255 },
	})

	sc.devBtns = {}
	sc.devChks = {}
	local colX = { 16, 281, 546 }
	local rowY = { 66, 100, 134 }
	for idx, dev in ipairs(THN.DeviceOrder) do
		local cIdx = ((idx - 1) % 3) + 1
		local rIdx = math.floor((idx - 1) / 3) + 1
		local dKey = dev.key
		local dLbl = dev.label
		local btn = UI.CreateButton(win, win .. "DevBtn_" .. dKey, {
			x         = colX[cIdx],
			y         = rowY[rIdx],
			width     = 258,
			height    = 28,
			text      = dLbl,
			align     = "left",
			labelX    = 33,
			labelY    = 6,
			style     = "primary",
			fontScale = 0.90,
			tooltip   = string.format("「%s」を最寄り転送先の検索対象に含めるか切り替えます。", dLbl),
			onClick   = function()
				THN.Settings.Devices[dKey] = not (THN.Settings.Devices[dKey] ~= false)
				THN.SaveAllSettings()
				THN.RecomputeRouteCandidates()
				THN.RefreshSettingsUI()
				THN.RefreshUI()
			end,
		})
		local chk = UI.CreateLabel(btn, btn .. "Chk", {
			x         = 6,
			y         = 6,
			width     = 24,
			height    = 20,
			align     = "center",
			text      = "☑",
			fontScale = 0.90,
			color     = { r = 150, g = 255, b = 215 },
		})
		sc.devBtns[dKey] = btn
		sc.devChks[dKey] = chk
	end

	sc.lblRuneSection = UI.CreateLabel(win, win .. "RuneSectionLabel", {
		x         = 16,
		y         = 172,
		width     = 788,
		height    = 20,
		text      = "■ ルーンブック・ルニックアトラス 座標読み取り・管理",
		fontScale = 0.88,
		color     = { r = 135, g = 220, b = 255 },
	})

	sc.btnRuneScan = UI.CreateButton(win, win .. "RuneScanBtn", {
		x         = 16,
		y         = 196,
		width     = 196,
		height    = 28,
		labelY    = 6,
		text      = "ルーン読取:開始",
		style     = "ghost",
		fontScale = 0.88,
		tooltip   = "ONにしてからルーンブックまたはルニックアトラスを開くと、登録された全ルーンの座標を自動記憶します。",
		onClick   = function() THN.ToggleRuneScanMode() end,
	})

	sc.btnRuneClear = UI.CreateButton(win, win .. "RuneClearBtn", {
		x         = 220,
		y         = 196,
		width     = 176,
		height    = 28,
		labelY    = 6,
		text      = "ルーン消去(0)",
		style     = "danger",
		fontScale = 0.88,
		tooltip   = "記憶済みのすべてのルーン座標データを消去します。",
		onClick   = function()
			local prevCnt = #THN.RuneEntries
			THN.RuneEntries              = {}
			THN.Settings.HomeRuneKey     = ""
			THN.AtlasAutoScan            = nil
			THN.AtlasSlotFacetCache      = {}
			THN.FinishedAtlasBooks       = {}
			THN.LastAnnouncedRunebookSig = ""
			THN.LastPolledRunebookSig    = ""
			THN.AddScanLog("warn", string.format("記憶していたルーン座標データ（%d個）をすべて消去しました。", prevCnt), true)
			THN.SetScanStatus(
				"idle",
				string.format("■ 読み取りメッセージ: 記憶していたルーン座標（%d個）を消去しました", prevCnt),
				"新しく記憶させる場合は上の [ルーン読取:開始] を押してから本を開いてください。",
				"記憶したルーンはログアウト後も自動保存され、ナビ画面の移動ボタンからワンクリックで使用できます。"
			)
			THN.SaveAllSettings()
			THN.SavePersistentData()
			THN.RecomputeRouteCandidates()
			THN.RefreshSettingsUI()
			THN.RefreshUI()
			THN.NotifyChat(string.format("記憶していたルーン座標データ（%d個）をすべて消去しました。", prevCnt))
		end,
	})

	sc.lblRuneGuide = UI.CreateLabel(win, win .. "RuneGuideLabel", {
		x         = 404,
		y         = 202,
		width     = 400,
		height    = 20,
		text      = "※読取開始を押して本を開くだけで自動記憶",
		fontScale = 0.86,
		color     = (T and T.Colors and T.Colors.TextSecondary) or { r = 195, g = 210, b = 228 },
	})

	sc.msgBox = UI.CreateCard(win, win .. "MsgBox", {
		x      = 16,
		y      = 232,
		width  = 788,
		height = 50,
	})

	sc.msgTitle = UI.CreateLabel(sc.msgBox, sc.msgBox .. "TitleLabel", {
		x         = 10,
		y         = 5,
		width     = 676,
		height    = 20,
		text      = "■ 読み取りメッセージ: 【待機中】",
		fontScale = 0.88,
		color     = { r = 255, g = 220, b = 90 },
	})
	sc.msgLine3 = UI.CreateLabel(sc.msgBox, sc.msgBox .. "Line3Label", {
		x         = 10,
		y         = 26,
		width     = 676,
		height    = 20,
		text      = "記憶中のルーン: 合計 0 個  |  自宅ルーン(R/G/J): 未登録(「自宅」「家」「Home」で自動認識)",
		fontScale = 0.86,
		color     = { r = 255, g = 215, b = 95 },
	})
	sc.btnLogClear = UI.CreateButton(sc.msgBox, sc.msgBox .. "LogClearBtn", {
		x         = 694,
		y         = 11,
		width     = 84,
		height    = 28,
		labelY    = 6,
		text      = "ログ消去",
		style     = "ghost",
		fontScale = 0.85,
		tooltip   = "下の読み取りログ履歴をクリアします（記憶済みのルーン座標は消えません）。",
		onClick   = function()
			THN.ClearScanLogs()
		end,
	})

	-- Scrollable Multi-Line Reading Log Panel (8 pooled rows + vertical scrollbar)
	sc.logBox = UI.CreateCard(win, win .. "LogBox", {
		x           = 16,
		y           = 286,
		width       = 788,
		height      = 164,
		handleInput = true,
		bg          = { r = 12, g = 16, b = 24, a = 0.96 },
		border      = { r = 46, g = 66, b = 94, a = 0.94 },
	})

	sc.logRows = {}
	for i = 1, THN.LOG_VISIBLE_ROWS do
		sc.logRows[i] = UI.CreateLabel(sc.logBox, sc.logBox .. "Row" .. tostring(i), {
			x         = 10,
			y         = 6 + (i - 1) * 19,
			width     = 746,
			height    = 18,
			text      = "",
			fontScale = 0.82,
			color     = { r = 205, g = 222, b = 242 },
		})
	end

	sc.btnLogUp = UI.CreateButton(sc.logBox, sc.logBox .. "ScrollUpBtn", {
		x         = 762,
		y         = 4,
		width     = 22,
		height    = 20,
		labelY    = 2,
		text      = "▲",
		style     = "ghost",
		fontScale = 0.78,
		tooltip   = "ログを上へスクロール (右クリックで1ページ上へ)",
		onClick   = function() THN.ScrollScanLog(-2) end,
		onRClick  = function() THN.ScrollScanLog(-(THN.LOG_VISIBLE_ROWS or 8)) end,
	})

	sc.logScrollTrack = UI.CreateCard(sc.logBox, sc.logBox .. "ScrollTrack", {
		x       = 762,
		y       = 26,
		width   = 22,
		height  = 112,
		bg      = { r = 8, g = 11, b = 17, a = 0.96 },
		border  = { r = 38, g = 52, b = 74, a = 0.92 },
		tooltip = "クリックした位置へスクロールします（マウスホイールでもスクロール可能）",
		onClick = function(cardName, _, _, localY)
			local trackH = 112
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
			local ratio = ((relY or 0) - 8) / math.max(1, trackH - 16)
			THN.ScrollScanLogToRatio(ratio)
		end,
	})

	sc.logScrollThumb = UI.CreateCard(sc.logScrollTrack, sc.logBox .. "ScrollThumb", {
		x      = 2,
		y      = 2,
		width  = 18,
		height = 108,
		bg     = { r = 64,  g = 162, b = 232, a = 0.92 },
		border = { r = 125, g = 215, b = 255, a = 0.96 },
	})

	sc.btnLogDown = UI.CreateButton(sc.logBox, sc.logBox .. "ScrollDownBtn", {
		x         = 762,
		y         = 140,
		width     = 22,
		height    = 20,
		labelY    = 2,
		text      = "▼",
		style     = "ghost",
		fontScale = 0.78,
		tooltip   = "ログを下へスクロール (右クリックで最新行へ移動)",
		onClick   = function() THN.ScrollScanLog(2) end,
		onRClick  = function() THN.ScrollScanLog(9999) end,
	})

	sc.lblLogRange = UI.CreateLabel(win, win .. "LogRangeLabel", {
		x         = 16,
		y         = 459,
		width     = 668,
		height    = 20,
		text      = "読み取りログ: 0 行  (マウスホイールまたは右の ▲▼ スクロールバーで履歴確認)",
		fontScale = 0.83,
		color     = (T and T.Colors and T.Colors.TextSecondary) or { r = 180, g = 198, b = 220 },
	})

	sc.btnFooterClose = UI.CreateButton(win, win .. "FooterCloseBtn", {
		x         = 696,
		y         = 456,
		width     = 108,
		height    = 26,
		labelY    = 5,
		text      = "閉じる",
		style     = "ghost",
		fontScale = 0.88,
		tooltip   = "設定画面を閉じます",
		onClick   = function() THN.HideSettingsWindow() end,
	})

	THN.SettingsBuilt = true
end

----------------------------------------------------------------
-- 15. Refresh Logic (Main Window & Settings Window)
----------------------------------------------------------------
function THN.RefreshSettingsLogUI()
	if not THN.SettingsBuilt or not DoesWindowNameExist(THN.SET_WIN_NAME) then return end
	local UI = Artemis.UI
	local sc = THN.SettingsCtrls
	if not sc or not sc.logRows then return end

	THN.ScanLogs = THN.ScanLogs or {}
	if #THN.ScanLogs == 0 then
		THN.AddScanLog(
			"muted",
			string.format(
				"待機中（現在 %d 個のルーンを記憶中）— [ルーン読取:開始] を押して本を開くと詳細な読み取りログが表示されます。",
				#(THN.RuneEntries or {})
			),
			true
		)
	end

	local total   = #THN.ScanLogs
	local visRows = THN.LOG_VISIBLE_ROWS or 8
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

	for i = 1, visRows do
		local lbl   = sc.logRows[i]
		local entry = THN.ScanLogs[off + i]
		if lbl then
			if entry then
				local col = SCAN_LOG_COLORS[entry.level] or SCAN_LOG_COLORS.info
				local lineTxt = string.format("[%s] %s", tostring(entry.time or "--:--"), tostring(entry.text or ""))
				SetFittedLabel(lbl, lineTxt, 744, 0.82, col)
			else
				SetFittedLabel(lbl, "", 744, 0.82, SCAN_LOG_COLORS.muted)
			end
		end
	end

	-- Update proportional scrollbar thumb & arrow button states
	if sc.logScrollThumb and sc.logScrollTrack and DoesWindowNameExist(sc.logScrollThumb) then
		local innerH = 108
		local thumbH = innerH
		local thumbY = 2
		if maxOff > 0 and total > 0 then
			thumbH = math.max(18, math.floor(innerH * (visRows / total) + 0.5))
			thumbY = 2 + math.floor((innerH - thumbH) * (off / maxOff) + 0.5)
		end
		WindowSetDimensions(sc.logScrollThumb, 18, thumbH)
		if UI and UI.Anchor then
			UI.Anchor(sc.logScrollThumb, "topleft", sc.logScrollTrack, "topleft", 2, thumbY)
		end
	end

	SetButtonVisualEnabled(sc.btnLogUp,   off > 0,      "ghost")
	SetButtonVisualEnabled(sc.btnLogDown, off < maxOff, "ghost")

	if sc.lblLogRange then
		local firstLine = (total > 0) and (off + 1) or 0
		local lastLine  = math.min(total, off + visRows)
		local followTag = (THN.LogAutoFollow ~= false) and "自動追従:ON" or "過去ログ閲覧中(▼右クリックで最新へ)"
		SetFittedLabel(
			sc.lblLogRange,
			string.format("読み取りログ: %d - %d / 全 %d 行  [%s]  (ホイールまたは ▲▼ バーでスクロール)", firstLine, lastLine, total, followTag),
			664,
			0.82,
			(THN.LogAutoFollow ~= false)
				and { r = 175, g = 196, b = 220 }
				or { r = 125, g = 225, b = 255 }
		)
	end
end

function THN.RefreshSettingsUI()
	if not THN.SettingsBuilt or not DoesWindowNameExist(THN.SET_WIN_NAME) then return end
	local UI = Artemis.UI
	local sc = THN.SettingsCtrls

	for _, dev in ipairs(THN.DeviceOrder) do
		local btn = sc.devBtns and sc.devBtns[dev.key]
		local chk = sc.devChks and sc.devChks[dev.key]
		if btn then
			local on = (THN.Settings.Devices[dev.key] ~= false)
			StyleToggleBtn(btn, on, "primary", "ghost", dev.label)
			UpdateCheckVisual(chk, on)
		end
	end

	if sc.btnRuneScan then
		StyleToggleBtn(
			sc.btnRuneScan,
			THN.RuneScanMode,
			"primary",
			"ghost",
			THN.RuneScanMode and "★ルーン読取中:終了" or "ルーン読取:開始"
		)
	end

	if sc.btnRuneClear and UI and UI.SetButtonText then
		UI.SetButtonText(sc.btnRuneClear, string.format("ルーン消去(%d)", #THN.RuneEntries))
		if UI.Buttons and UI.Buttons[sc.btnRuneClear] then
			if #THN.RuneEntries == 0 then
				UI.Buttons[sc.btnRuneClear].tooltip = "記憶済みのルーンはありません。\n[ルーン読取:開始] を押してからルーンブックまたはルニックアトラスを開いてください。"
			else
				local tipLines = {
					string.format("記憶済みのすべてのルーン座標データ（%d個）を消去します。", #THN.RuneEntries),
					"--- 記憶中のルーン抜粋 ---",
				}
				local limit = math.min(10, #THN.RuneEntries)
				for i = 1, limit do
					local r = THN.RuneEntries[i]
					if r then
						local bType  = (r.bookType == "atlas") and "アトラス" or "ルーンブック"
						local rawBn  = tostring(r.bookName or r.bookTitle or "")
						local bTitle = (rawBn ~= "" and rawBn ~= "ルーンブック" and rawBn ~= "ルニックアトラス") and (":" .. rawBn) or ""
						local fShort = THN.FacetNamesJP[r.facet] or THN.ShortFacetNames[r.facet] or "?"
						tipLines[#tipLines + 1] = string.format("・[%s%s] %s (%s %d,%d)", bType, bTitle, tostring(r.name or "ルーン"), fShort, tonumber(r.x) or 0, tonumber(r.y) or 0)
					end
				end
				if #THN.RuneEntries > limit then
					tipLines[#tipLines + 1] = string.format("...他 %d 個", #THN.RuneEntries - limit)
				end
				UI.Buttons[sc.btnRuneClear].tooltip = table.concat(tipLines, "\n")
			end
		end
	end

	local st = THN.ScanStatus
	if THN.RuneScanMode then
		if st and (st.mode == "reading" or st.mode == "complete") and st.title and st.title ~= "" then
			local titleCol = (st.mode == "complete")
				and { r = 110, g = 255, b = 155 }
				or { r = 120, g = 235, b = 255 }
			SetFittedLabel(sc.msgTitle, st.title, 672, 0.88, titleCol)
		else
			SetFittedLabel(sc.msgTitle, "★ 【ルーン読取モード実行中！】 今すぐ本をダブルクリックして開いてください", 672, 0.88, { r = 110, g = 255, b = 150 })
		end
	else
		if st and st.title and st.title ~= "" then
			local titleCol = (st.mode == "complete")
				and { r = 135, g = 245, b = 170 }
				or { r = 255, g = 220, b = 90 }
			SetFittedLabel(sc.msgTitle, st.title, 672, 0.88, titleCol)
		else
			SetFittedLabel(sc.msgTitle, "■ 読み取りメッセージ: 【待機中】", 672, 0.88, { r = 255, g = 220, b = 90 })
		end
	end

	local line3Str = string.format("記憶中のルーン: 合計 %d 個  |  自宅ルーン(R/G/J): %s", #THN.RuneEntries, THN.FormatHomeRuneStatus())
	SetFittedLabel(sc.msgLine3, line3Str, 672, 0.86, { r = 255, g = 215, b = 95 })

	THN.RefreshSettingsLogUI()
end

function THN.RefreshUI()
	if not THN.MainBuilt or not DoesWindowNameExist(THN.WIN_NAME) then return end
	local UI = Artemis.UI
	local T  = Artemis.Theme
	local c  = THN.MainCtrls

	THN.EnsureValidSelection()
	THN.EnsureValidPage(false)
	THN.RecomputeRouteCandidates()

	local enabled    = (THN.Settings.Enabled == true)
	local markerOn   = (THN.Settings.MarkerEnabled == true)
	local showCMap   = (THN.Settings.ShowCourseMap == true)
	local setWinOpen = DoesWindowNameExist(THN.SET_WIN_NAME) and WindowGetShowing(THN.SET_WIN_NAME)

	-- 1. Menu Row Buttons
	StyleToggleBtn(c.btnPower, enabled, "primary", "ghost", enabled and "起動中:ON" or "停止中:OFF")
	StyleToggleBtn(c.btnMarker, enabled and markerOn, "primary", "ghost", markerOn and "マーク:ON" or "マーク:OFF")

	local mCount = #THN.GroundMarkers
	if UI and UI.SetButtonText then
		UI.SetButtonText(c.btnGridClear, mCount > 0 and string.format("印消:%d", mCount) or "マーク消")
	end

	StyleToggleBtn(c.btnCourseMap, showCMap, "primary", "ghost", showCMap and "☑宝の地図も開く" or "☐宝の地図も開く")

	StyleToggleBtn(
		c.btnSettings,
		(THN.RuneScanMode or setWinOpen),
		"primary",
		"ghost",
		(THN.RuneScanMode or setWinOpen) and "★設定" or "設定"
	)

	-- Count active / completed maps
	local totalMaps = #THN.MapEntries
	local doneMaps  = 0
	for _, e in ipairs(THN.MapEntries) do
		if e.completed then doneMaps = doneMaps + 1 end
	end
	local activeMaps = totalMaps - doneMaps

	-- 2. Status & Home Row
	if not enabled then
		SetFittedLabel(c.lblInfo, "状態: 【停止中:OFF】 (バッグ内の地図チェック・ナビ・自動選択は停止中)", 622, 0.86, { r = 195, g = 210, b = 228 })
	elseif THN.PendingLocker then
		SetFittedLabel(c.lblInfo, string.format("ロッカー取出待機 (%s) → 小袋を開けるか [袋スキャン] で登録", tostring(THN.PendingLocker.desc or "")), 622, 0.86, { r = 110, g = 240, b = 255 })
	else
		SetFittedLabel(c.lblInfo, string.format("未発掘: %d枚 (金色) / 掘出済: %d枚 (グレイ) ｜ 掘った印: %d箇所", activeMaps, doneMaps, mCount), 622, 0.86, { r = 255, g = 225, b = 115 })
	end

	local hasHome = (THN.GetHomeRune() ~= nil)
	StyleToggleBtn(c.btnHomeR, hasHome, "primary", "ghost")
	StyleToggleBtn(c.btnHomeG, hasHome, "primary", "ghost")
	StyleToggleBtn(c.btnHomeJ, hasHome, "primary", "ghost")

	-- 3. Big 2-Line Dig Banner
	local selEntry, selIdx = THN.GetSelectedEntry()
	local px, py, _, pFacet = THN.GetPlayerPos()
	local showGlow = false
	local defaultCardBg = (T and T.Colors and T.Colors.BgCard) or { r = 20, g = 25, b = 34 }
	local selLvTag = (selEntry and selEntry.level and selEntry.level > 0) and string.format("[Lv%d] ", selEntry.level) or ""
	local sameSubWorld = selEntry
		and (selEntry.facet == pFacet)
		and (pFacet ~= 5 or THN.IsEodonEntry(selEntry) == (py > 0 and py < 2400))

	if not enabled then
		SetFittedLabel(c.digMainLabel, "■ トレハン・竜の巣ナビは現在 【停止中:OFF】 です", 776, 0.94, { r = 240, g = 244, b = 250 })
		SetFittedLabel(c.digSubLabel, "ここをクリック（または上部の [停止中:OFF]）で起動(ON)します", 776, 0.86, { r = 195, g = 212, b = 232 })
		SetCardBackground(c.digCard, defaultCardBg, 0.96)
	elseif not selEntry then
		SetFittedLabel(c.digMainLabel, "登録地図がありません — [袋スキャン] またはロッカーから取出してください", 776, 0.94, { r = 255, g = 220, b = 95 })
		SetFittedLabel(c.digSubLabel, "デイビーズのロッカーの青いボタンを押して取り出すと座標ごと自動登録されます", 776, 0.86, { r = 195, g = 212, b = 232 })
		SetCardBackground(c.digCard, defaultCardBg, 0.96)
	elseif selEntry.completed then
		SetFittedLabel(c.digMainLabel, string.format("✓ #%d は発掘完了済みです！", selIdx), 776, 0.94, { r = 165, g = 235, b = 190 })
		SetFittedLabel(c.digSubLabel, "次の未発掘地図を下の一覧から選択するか、[済を削除] で整理できます", 776, 0.86, { r = 185, g = 200, b = 218 })
		SetCardBackground(c.digCard, { r = 22, g = 34, b = 28 }, 0.96)
	elseif not selEntry.x or not selEntry.y then
		local mapFName = THN.GetEntryFacetDisplayName(selEntry)
		if selEntry.kind == "nest" then
			SetFittedLabel(c.digMainLabel, string.format("▲ 選択中: #%d %s%s — クリックまたは [袋スキャン] で座標を取得します", selIdx, selLvTag, selEntry.title or mapFName), 776, 0.94, { r = 255, g = 215, b = 85 })
			SetFittedLabel(c.digSubLabel, "※竜の巣の宝の地図をダブルクリックすると頭上テキストから座標が自動記録されます", 776, 0.86, { r = 200, g = 215, b = 232 })
		else
			SetFittedLabel(c.digMainLabel, string.format("▲ 選択中: #%d %s%s (座標未設定) — ここをクリックで地図を開きます", selIdx, selLvTag, mapFName), 776, 0.94, { r = 255, g = 215, b = 85 })
			SetFittedLabel(c.digSubLabel, "※全体マップ上でピン位置を Ctrl+左クリック（またはロッカーから取出）すると座標が登録されます", 776, 0.86, { r = 200, g = 215, b = 232 })
		end
		SetCardBackground(c.digCard, { r = 36, g = 30, b = 16 }, 0.96)
	elseif not sameSubWorld then
		local mapFName = THN.GetEntryFacetDisplayName(selEntry)
		local curFName = THN.GetCurrentFacetDisplayName(pFacet, px, py)
		SetFittedLabel(c.digMainLabel, string.format("▲ 選択中: #%d %s【%s】 (%d, %d) — 別のエリア/ファセットです", selIdx, selLvTag, mapFName, selEntry.x, selEntry.y), 776, 0.94, { r = 255, g = 175, b = 85 })
		SetFittedLabel(c.digSubLabel, string.format("現在地は【%s】です。下の最寄り転送案内を使って【%s】へ移動してください", curFName, mapFName), 776, 0.86, { r = 212, g = 222, b = 236 })
		SetCardBackground(c.digCard, { r = 40, g = 24, b = 16 }, 0.96)
	else
		local dx   = selEntry.x - px
		local dy   = selEntry.y - py
		local dist = math.max(math.abs(dx), math.abs(dy))
		local digRange = (selEntry.kind == "nest") and THN.NEST_RANGE_DIST or THN.DIG_RANGE_DIST
		local actWord  = (selEntry.kind == "nest") and "竜の巣を調査" or "宝を掘る"

		if dist <= digRange then
			showGlow = true
			local mTxt
			if selEntry.kind == "nest" then
				mTxt = (dist == 0)
					and "★ 巣の中心に到着 (0歩)！ ここをクリックで足元の竜の巣を調査 ★"
					or string.format("★ 到着圏内 (%d歩)！ ここをクリックで竜の巣を調査 ★", dist)
			else
				mTxt = (dist == 0)
					and "★ ドンピシャ到着 (0歩)！ ここをクリックで宝を掘る ★"
					or string.format("★ 発掘圏内 (%d歩)！ ここをクリックで現在地の宝を掘る ★", dist)
			end
			SetFittedLabel(c.digMainLabel, mTxt, 776, 0.94, { r = 110, g = 255, b = 155 })
			SetFittedLabel(c.digSubLabel, string.format("#%d %s (%d, %d) — そのまま足元をターゲットしてください！", selIdx, selEntry.title, selEntry.x, selEntry.y), 776, 0.86, { r = 225, g = 255, b = 230 })
			SetCardBackground(c.digCard, { r = 14, g = 52, b = 30 }, 0.96)
		elseif dist <= 25 then
			local dirStr = THN.GetDirectionString(dx, dy)
			SetFittedLabel(c.digMainLabel, string.format("あと少し！ 目的地まで 【%s】 へ あと %d 歩 (クリックで%s)", dirStr, dist, actWord), 776, 0.94, { r = 255, g = 230, b = 95 })
			SetFittedLabel(c.digSubLabel, string.format("現在地(%d, %d) → 目的地(%d, %d) ｜ 緑色の地面タイル印が目印です", px, py, selEntry.x, selEntry.y), 776, 0.86, { r = 205, g = 238, b = 225 })
			SetCardBackground(c.digCard, { r = 24, g = 38, b = 26 }, 0.96)
		else
			local dirStr = THN.GetDirectionString(dx, dy)
			SetFittedLabel(c.digMainLabel, string.format("選択中の目的地: #%d %s%s(%d, %d) — 【%s】へ %d 歩", selIdx, selLvTag, THN.GetEntryFacetDisplayName(selEntry), selEntry.x, selEntry.y, dirStr, dist), 776, 0.94, { r = 240, g = 245, b = 252 })
			SetFittedLabel(c.digSubLabel, "下の転送案内バーから最寄りのルーン移動または転送装置コマンドを使えます", 776, 0.86, { r = 195, g = 212, b = 232 })
			SetCardBackground(c.digCard, defaultCardBg, 0.96)
		end
	end

	if c.arrivalGlow and DoesWindowNameExist(c.arrivalGlow) then
		WindowSetShowing(c.arrivalGlow, showGlow)
		if showGlow then
			WindowSetAlpha(c.arrivalGlow, 0.45)
		end
	end

	-- 4. Verbatim 3-Line Nearest Teleport Guide Bar
	local cands = THN.CurrentCandidates or {}
	local activeCand, activeCIdx = THN.GetActiveCandidate()
	local circNums = { "①", "②", "③" }

	if not selEntry then
		SetFittedLabel(c.teleLine1, "最寄り転送案内: 地図が選択されていません", 524, 0.85)
		SetFittedLabel(c.teleLine2, "[袋スキャン] またはロッカーから宝の地図を取り出すと自動計算します", 524, 0.84)
		SetFittedLabel(c.teleLine3, "", 524, 0.84)
	elseif not selEntry.x or not selEntry.y then
		local fName = THN.GetEntryFacetDisplayName(selEntry)
		SetFittedLabel(c.teleLine1, string.format("★#%d(%s) 最寄り転送案内: 座標が未設定です", selIdx, fName), 524, 0.85)
		SetFittedLabel(c.teleLine2, "一覧の [開く] で地図を開き、全体マップ上で Ctrl+左クリックすると最寄り転送先を計算します", 524, 0.84)
		SetFittedLabel(c.teleLine3, "※デイビーズのロッカーから取り出した地図は開かずに座標ごと自動登録されます", 524, 0.84)
	elseif not enabled then
		local previewCands, previewZone = THN.FindNearestTeleports(selEntry, 3)
		if #previewCands > 0 then
			local c1 = previewCands[1]
			local c2 = previewCands[2]
			local fName = THN.GetEntryFacetDisplayName(selEntry)
			SetFittedLabel(c.teleLine1, string.format("★#%d(%s) 最寄り①: [%s] %s (%sへ%d歩)", selIdx, fName, c1.devShort, c1.name, c1.dirFromSpot, c1.effDist), 524, 0.85)
			if c2 then
				SetFittedLabel(c.teleLine2, string.format("次点②: [%s] %s (%sへ%d歩)", c2.devShort, c2.name, c2.dirFromSpot, c2.effDist), 524, 0.84)
			else
				SetFittedLabel(c.teleLine2, "次点②: (該当なし)", 524, 0.84)
			end
			local noteStr = c1.note and (" " .. c1.note) or ""
			SetFittedLabel(c.teleLine3, string.format("エリア: %s ｜ 転送先①(%d,%d)から【%s】へ %d 歩%s", previewZone or fName, c1.x, c1.y, c1.dirFromSpot, c1.directDist, noteStr), 524, 0.84)
		else
			SetFittedLabel(c.teleLine1, "現在 【停止中:OFF】 です — 上部の [停止中:OFF] でナビを起動します", 524, 0.85)
			SetFittedLabel(c.teleLine2, "[設定] から使用する転送装置やルーンブックの読み取りを行えます", 524, 0.84)
			SetFittedLabel(c.teleLine3, "", 524, 0.84)
		end
	elseif #cands == 0 then
		local fName = THN.GetEntryFacetDisplayName(selEntry)
		local _, zJP = THN.GetLandZone(selEntry.facet or 1, selEntry.x, selEntry.y)
		SetFittedLabel(c.teleLine1, string.format("★#%d(%s) 徒歩で到達可能な転送先が見つかりません", selIdx, fName), 524, 0.85)
		SetFittedLabel(c.teleLine2, string.format("エリア: %s (%d, %d) — 離島または未チェック装置の可能性があります", zJP ~= "" and zJP or fName, selEntry.x, selEntry.y), 524, 0.84)
		SetFittedLabel(c.teleLine3, "[設定] で使用する転送装置を増やすか、該当エリアのルーンを読み取ってください", 524, 0.84)
	else
		local fName = THN.GetEntryFacetDisplayName(selEntry)
		local cPrimary = activeCand or cands[1]
		local pNum = circNums[activeCIdx or 1] or "①"
		SetFittedLabel(c.teleLine1, string.format("★#%d(%s) 最寄り%s: [%s] %s (%sへ%d歩)", selIdx, fName, pNum, cPrimary.devShort, cPrimary.name, cPrimary.dirFromSpot, cPrimary.effDist), 524, 0.85)

		local nextIdx = ((activeCIdx or 1) % #cands) + 1
		if #cands >= 2 and cands[nextIdx] then
			local cNext = cands[nextIdx]
			local nNum  = circNums[nextIdx] or "②"
			SetFittedLabel(c.teleLine2, string.format("次点%s: [%s] %s (%sへ%d歩)", nNum, cNext.devShort, cNext.name, cNext.dirFromSpot, cNext.effDist), 524, 0.84)
		else
			SetFittedLabel(c.teleLine2, "次点②: (他の候補なし)", 524, 0.84)
		end

		local noteStr = cPrimary.note and (" " .. cPrimary.note) or ""
		SetFittedLabel(c.teleLine3, string.format("エリア: %s ｜ 転送先%s(%d,%d)から【%s】へ %d 歩%s", THN.CurrentZoneJP ~= "" and THN.CurrentZoneJP or fName, pNum, cPrimary.x, cPrimary.y, cPrimary.dirFromSpot, cPrimary.directDist, noteStr), 524, 0.84)
	end

	local canRune = (activeCand ~= nil and activeCand.rune ~= nil)
	local canSay  = (activeCand ~= nil and activeCand.cmd ~= nil and activeCand.cmd ~= "")
	SetButtonVisualEnabled(c.btnRecall,  canRune, "primary")
	SetButtonVisualEnabled(c.btnGate,    canRune, "primary")
	SetButtonVisualEnabled(c.btnJourney, canRune, "primary")
	SetButtonVisualEnabled(c.btnSay,     canSay,  "primary")

	-- 5. List Summary & Page-Switched 5-Row Pool
	SetFittedLabel(c.lblPageSummary, string.format("登録地図一覧: 全 %d 枚 (未発掘 %d 枚 / 掘出済 %d 枚)", totalMaps, activeMaps, doneMaps), 496, 0.86)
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
		else
			WindowSetShowing(row.selBtn, true)
			WindowSetShowing(row.btnOpen, true)
			WindowSetShowing(row.btnDig, true)
			WindowSetShowing(row.btnDel, true)

			local isSel = (entry.id == THN.SelectedMapId)
			local rowSameSubWorld = (entry.facet == pFacet)
				and (pFacet ~= 5 or THN.IsEodonEntry(entry) == (py > 0 and py < 2400))
			local digRange = (entry.kind == "nest") and THN.NEST_RANGE_DIST or THN.DIG_RANGE_DIST
			local rowDist = (entry.x and entry.y) and math.max(math.abs(entry.x - px), math.abs(entry.y - py)) or nil
			local isArrived = enabled and (not entry.completed) and (rowDist ~= nil) and rowSameSubWorld and (rowDist <= THN.ARRIVAL_DIST)

			-- Row clickable button background & border highlight (Onion cyan-blue selection)
			if isSel then
				SetRowSelectButtonVisual(
					row.selBtn,
					{ r = 42,  g = 74,  b = 112, a = 0.98 },
					{ r = 115, g = 215, b = 255, a = 1.00 },
					{ r = 54,  g = 92,  b = 136, a = 1.00 },
					{ r = 160, g = 235, b = 255, a = 1.00 }
				)
			elseif isArrived then
				SetRowSelectButtonVisual(
					row.selBtn,
					{ r = 76,  g = 62,  b = 14,  a = 0.96 },
					{ r = 255, g = 215, b = 65,  a = 0.98 },
					{ r = 94,  g = 78,  b = 20,  a = 0.98 },
					{ r = 255, g = 235, b = 110, a = 1.00 }
				)
			elseif entry.completed then
				SetRowSelectButtonVisual(
					row.selBtn,
					{ r = 20, g = 22, b = 28,  a = 0.90 },
					{ r = 52, g = 58, b = 70,  a = 0.88 },
					{ r = 30, g = 34, b = 44,  a = 0.94 },
					{ r = 82, g = 92, b = 110, a = 0.94 }
				)
			else
				SetRowSelectButtonVisual(
					row.selBtn,
					{ r = 20, g = 26,  b = 38,  a = 0.94 },
					{ r = 56, g = 74,  b = 102, a = 0.92 },
					{ r = 32, g = 48,  b = 74,  a = 0.96 },
					{ r = 95, g = 175, b = 235, a = 0.98 }
				)
			end

			-- Badge (#1, #2, ...)
			local badgeTxt = isSel and string.format("★#%d", eIdx) or string.format("#%d", eIdx)
			local badgeCol = entry.completed
				and { r = 145, g = 150, b = 160 }
				or (isSel and { r = 135, g = 235, b = 255 } or { r = 255, g = 215, b = 55 })
			SetFittedLabel(row.lblBadge, badgeTxt, 44, 0.86, badgeCol)

			-- Verbatim UO Item Title
			local titleCol = entry.completed
				and { r = 150, g = 155, b = 165 }
				or (isSel and { r = 255, g = 248, b = 200 } or { r = 236, g = 242, b = 248 })
			SetFittedLabel(row.lblTitle, entry.title or "宝の地図", 298, 0.86, titleCol)

			-- Facet & Coords
			local fName = THN.GetEntryFacetDisplayName(entry)
			local coordStr = (entry.x and entry.y) and string.format("%s(%d,%d)", fName, entry.x, entry.y) or fName
			local coordCol = entry.completed
				and { r = 140, g = 145, b = 155 }
				or (isSel and { r = 205, g = 240, b = 255 } or { r = 185, g = 222, b = 248 })
			SetFittedLabel(row.lblCoords, coordStr, 146, 0.84, coordCol)

			-- Status Column (exact Onion strings — never "未取得")
			local stStr, stCol
			if entry.completed then
				stStr = "掘出済"
				stCol = { r = 145, g = 150, b = 160 }
			elseif not enabled then
				stStr = "停止中"
				stCol = { r = 185, g = 195, b = 210 }
			elseif entry.x and entry.y then
				if not rowSameSubWorld then
					stStr = THN.GetEntryShortFacetName(entry)
					stCol = { r = 185, g = 215, b = 245 }
				elseif rowDist <= digRange then
					stStr = string.format("★掘削可 %dm", rowDist)
					stCol = { r = 90, g = 255, b = 135 }
				elseif rowDist <= THN.ARRIVAL_DIST then
					stStr = string.format("▲あと%dm", rowDist)
					stCol = { r = 255, g = 225, b = 95 }
				else
					local dx = entry.x - px
					local dy = entry.y - py
					stStr = string.format("%dm %s", rowDist, THN.GetDirectionString(dx, dy))
					stCol = { r = 220, g = 238, b = 252 }
				end
			else
				if not rowSameSubWorld then
					stStr = THN.GetEntryShortFacetName(entry)
					stCol = { r = 185, g = 215, b = 245 }
				else
					stStr = "未設定"
					stCol = { r = 255, g = 210, b = 95 }
				end
			end
			SetFittedLabel(row.lblStatus, stStr, 82, 0.82, stCol)
		end
	end

	-- 6. Page-Switching Controls
	SetFittedLabel(c.lblPageNum, string.format("%d / %d 頁", curPage, totalPages), 88, 0.88)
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
		THN.RefreshBackpackBooksCache(true)
		THN.LogAutoFollow = true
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
				THN.OnAtlasStateUpdated(atState)
				scannedAny = true
			elseif rbOpen then
				THN.OnRunebookStateUpdated(rbState)
				scannedAny = true
			end
		end
		if not scannedAny then
			THN.ScanOpenLegacyRunebooks(false)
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
	end
	if #THN.MapEntries == 0 then
		THN.ScanBagsForMaps(true, false)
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
		WindowSetShowing(THN.SET_WIN_NAME, true)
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
				THN.Settings.MarkerEnabled = (val == true)
				THN.SaveAllSettings()
				THN.RefreshUI()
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

function THN.Initialize()
	if THN.Initialized then return end
	THN.Initialized = true

	THN.LoadAllSettingsAndData()
	THN.RegisterSettingsSchema()
	THN.RegisterActionData()
	THN.InstallHooks()

	for _, xWin in ipairs({ THN.EVENT_WIN, THN.PROBE_WIN, THN.OVERLAY_WIN, THN.GROUND_FX_WIN }) do
		if not DoesWindowNameExist(xWin) then
			pcall(CreateWindow, xWin, true)
		end
	end
	if DoesWindowNameExist(THN.GROUND_FX_WIN) then
		WindowSetShowing(THN.GROUND_FX_WIN, false)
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

	-- 2. Step automatic Dragon's Nest / overhead coordinate query queue (1.25s spacing like Onion)
	if THN.Settings.Enabled and THN.AutoQueryMapQueue and #THN.AutoQueryMapQueue > 0 then
		if THN.Clock >= (THN.AutoQueryNextTime or 0) then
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
	if THN.PendingLocker then
		THN.PendingLocker.expireAt = (THN.PendingLocker.expireAt or 0) - dt
		if THN.PendingLocker.expireAt <= 0 then
			THN.PendingLocker = nil
			THN.RefreshUI()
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
					THN.ScanBagsForMaps(true, chk.autoQuery == true)
				elseif chk.itemId == -1 then
					THN.ScanBagsForMaps(true, false)
				elseif chk.itemId and chk.itemId > 0 then
					local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[chk.itemId]
					local ot = oInfo and tonumber(oInfo.objectType) or 5356
					THN.InspectAndUpsertMapItem(chk.itemId, ot)
					THN.RefreshUI()
					THN.RefreshOpenContainers()
				end
			end
		end
	end

	-- 5. Update isometric ground markers & beacon
	THN.UpdateCameraProbeAndMarkers(dt)

	-- 6. Periodic distance label refresh (~2Hz when window is visible)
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
	if DoesWindowNameExist(THN.SET_WIN_NAME) and Artemis.UI and Artemis.UI.SaveWindowPos then
		pcall(Artemis.UI.SaveWindowPos, THN.SET_WIN_NAME)
	end
	if THN.ProbeAttachedId and DoesWindowNameExist(THN.PROBE_WIN) and DetachWindowFromWorldObject then
		pcall(DetachWindowFromWorldObject, THN.ProbeAttachedId, THN.PROBE_WIN)
		THN.ProbeAttachedId = nil
	end
	THN.SaveAllSettings()
	THN.SavePersistentData()
end
