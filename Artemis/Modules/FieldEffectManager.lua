----------------------------------------------------------------
-- Artemis Unified Camera, Tile Projection, Overhead & Field Effect Engine
-- File: Modules/FieldEffectManager.lua
--
-- Features:
--   1. Unified 3D Camera Zoom & Isometric Tile Projection Core (Artemis.Camera):
--      - Real-time 3D CameraZoom (9.0..26.0) & tileHalfUI measurement via
--        invisible 2x2 probe window (ArtemisCameraZoomProbe)
--      - Motion / Digging / Bowing / Walking Step Lock (prevents ground
--        markers and effects from shrinking when character bends down to dig!)
--      - Per-Mount & Unmounted 3D Bounding-Box Calibration (Horse 1.20944,
--        Giant/Rune Beetle & Swamp Dragon 0.86370, Hiryu 0.98000, Foot 0.94500)
--      - Shared reference coordinates for:
--        * Field Effects (Evasion Dome, SPM, WWA, Earthquake/AoE, AFK/Vendor Aura)
--        * TreasureHuntNavi 1-tile ground dug markers & treasure beacon
--        * OverheadText (Self Status Bar Y-Offset, Shared Name Y-Offset, Scale)
--   2. Zero-Allocation Pooled Click-Through Field Overlays:
--      - Calibration Grid Layer (1-Tile Foot Diamond + 3-Tile Range Diamond)
--      - Shield Dome Layer (Evasion 3D Rotating Hemisphere + 2.0s Blink + Sub-Shields)
--      - SPM 2-Stage Visuals (Armed Foot Ring + WWA Slash + Target-Height SPM Flash)
--      - Low-Load AoE Burst Layer (Earthquake 6-Tile, Wither 4-Tile, Holy Light 3-Tile)
--      - Non-Combat Status Aura Layer (AFK Aura, Vendor Ready Safe-Zone, DB Maint Wait)
--   3. 5-Tab Unified Studio GUI ("ArtemisFieldEffectWindow") & Right-Click Hooks
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.FieldEffect = Artemis.FieldEffect or {}
Artemis.Camera      = Artemis.Camera or {}
ViewportGuide       = ViewportGuide or {}
CharEffect          = Artemis.FieldEffect -- Backward compatibility alias

local FE  = Artemis.FieldEffect
local CAM = Artemis.Camera
FE.Camera = CAM

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function Clamp(v, lo, hi)
	v = tonumber(v) or lo
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

----------------------------------------------------------------
-- 1. Constants, Action IDs, Sprite Sheets & Color Palettes
----------------------------------------------------------------
FE.ACTION_ID_TOGGLE   = 5753
FE.ACTION_ID_CONFIG   = 5754
FE.LEGACY_ID_TOGGLE   = 6049
FE.LEGACY_ID_CONFIG   = 6050

FE.ICON_ACTION_TOGGLE = 890049 -- testui_49_char_fx.dds
FE.ICON_ACTION_CONFIG = 890050 -- testui_50_char_fx_cfg.dds

-- Sprite Sheet & Ring Icon IDs (Registered in Icons/icons.xml)
FE.ICON_RING_BASE     = 890034 -- testui_34_radar_ring.dds (256x256 crisp isometric diamond)
FE.ICON_ISO_MARKER    = 890040 -- testui_40_iso_marker.dds (64x64 1-tile marker)
FE.ICON_VP_DIAMOND    = 890043 -- testui_43_viewport_diamond.dds (1024x1024 crisp diamond)
FE.ICON_EVASION_DOME  = 890080 -- testui_80_evasion_tomoe.dds (EVA-3 Samurai Tomoe Gyro Rings, 1024x1024, 4x4 of 256x256)
FE.ICON_WWA_OUTER     = 890052 -- testui_52_area_outer.dds (1024x1024, 4x4 of 256x256)
FE.ICON_WWA_CORE      = 890053 -- testui_53_area_core.dds (1024x1024, 4x4 of 256x256)
FE.ICON_AREA_OUTER    = 890054 -- testui_54_area_linear.dds (1024x1024, 4x4 of 256x256)
FE.ICON_AREA_CORE     = 890055 -- testui_55_area_linear_core.dds (1024x1024, 4x4 of 256x256)
FE.ICON_SPM_OUTER     = 890056 -- testui_56_dstrike_outer.dds (1024x1024, 4x4 of 256x256)
FE.ICON_SPM_CORE      = 890057 -- testui_57_dstrike_core.dds (1024x1024, 4x4 of 256x256)
FE.ICON_EARTHQUAKE    = 890072 -- testui_72_earthquake_wave.dds (EQ-1 Magma Fissure, 1024x1024, 4x4 of 256x256)
FE.ICON_MAGIC_AURA    = 890073 -- testui_73_magic_aura.dds (1024x1024, 4x4 of 256x256)
FE.ICON_WITHER        = 890079 -- testui_79_wither_necro_rune.dds (W-3 Necro Frost Rune, 1024x1024, 4x4 of 256x256)
FE.ICON_DH_CHEST_HALO  = 890082 -- testui_82_dh_chest_halo.dds (BUG-304 Plan C 256x256 circular glowing aura ring)
FE.ICON_DH_CHEST_STARS = 890083 -- testui_83_dh_chest_stars.dds (BUG-304 Plan C 256x256 4-point starburst sparkles)

-- Pooled Overlay & Probe Window Names
FE.WindowName         = "ArtemisFieldEffectWindow"
FE.CALIB_WIN          = "ArtemisFieldCalibOverlay"
FE.SHIELD_WIN          = "ArtemisFieldShieldOverlay"
FE.EVADE_CAST_DOME_WIN = "ArtemisEvadeCastDomeOverlay"
FE.BARD_MASTERY_WIN    = "ArtemisBardMasteryOverlay"
FE.STATUS_WIN          = "ArtemisFieldStatusOverlay"
FE.WWA_WIN            = "ArtemisFieldWWAOverlay"
FE.AOE_WIN            = "ArtemisFieldAoEOverlay"
FE.TARGET_WIN         = "ArtemisFieldTargetOverlay"
FE.ZOOM_PROBE_WIN     = "ArtemisCameraZoomProbe"
FE.TARGET_PROBE_WIN   = "ArtemisCameraTargetProbe"

FE.SCALE_PRESETS      = { 100, 90, 80, 70 }

-- Buff & Spell IDs
FE.BUFF_EVASION       = 1094 -- Bushido Evasion
FE.BUFF_CONFIDENCE    = 1093 -- Bushido Confidence
FE.BUFF_COUNTER       = 1095 -- Bushido Counter Attack
FE.BUFF_MOMENTUM      = 1097 -- Bushido Momentum Strike
FE.BUFF_ATTUNE        = 1019 -- Spellweaving Attune Weapon
FE.BUFF_FEINT         = 1159 -- Feint Debuff/Shield

FE.SPELL_EVASION      = 403
FE.SPELL_CONFIDENCE   = 402
FE.SPELL_COUNTER      = 404
FE.SPELL_MOMENTUM     = 406
FE.SPELL_ATTUNE       = 602
FE.SPELL_EARTHQUAKE   = 57
FE.SPELL_WITHER       = 115
FE.SPELL_HOLY_LIGHT   = 207
FE.SPELL_POISON_STRK  = 110
FE.SPELL_METEOR       = 55
FE.SPELL_THUNDERSTORM = 605

-- Skill IDs & Detect Hidden (DH) Constants
FE.SKILL_DETECT_HIDDEN = 14 -- Server Skill ID 14 = Detecting Hidden
FE.DH_OVERLAY_WIN      = "ArtemisFieldDHOverlay"
FE.DH_RADIUS_TILES     = 3  -- Compact 3-tile radius (7x7 DH-3 corner-bracket grid)
FE.DH_MAX_DOT_POOL     = 400
FE.DH_MAX_MARKS        = 1600
FE.DH_RIPPLE_DURATION  = 0.72
FE.DH_MARK_TTL_SEC     = 180.0
FE.DH_MARK_TTL_CHOICES = { 30, 60, 120, 180, 300, 600 }
FE.DH_MARK_FADE_SEC    = 10.0
FE.DH_EVENT_WIN        = "ArtemisFieldDHEventListener"
FE.DH_MAX_CLICK_RANGE  = 16

-- Camera & Isometric Tile Projection Constants (UOSA.exe NiCamera 0x00470730)
FE.TWO_SQRT2               = 2.8284271247461903 -- 2 * sqrt(2)
FE.CAMERA_ZOOM_DEF         = 16.0
FE.CAMERA_ZOOM_MIN         = 9.0
FE.CAMERA_ZOOM_MAX         = 26.0
FE.TEX_FILL_RATIO          = 0.88
FE.RING_DIAMOND_FILL       = 244.0 / 256.0 -- testui_34_radar_ring.dds vertex span (244px in 256px)

-- 3D Head Bounding-Box Projection Constants (K = CameraZoom * deltaY / ScreenH)
FE.DEFAULT_CALIB_UNMOUNTED = 0.94500 -- Unmounted Human / Elf / Gargoyle
FE.DEFAULT_CALIB_MOUNTED   = 1.20944 -- Tall Mounts (Horse, Nightmare, Ostard, Unicorn, Ki-Rin, Cu Sidhe)
FE.DEFAULT_CALIB_BEETLE    = 0.86370 -- Low-Profile Mounts (Giant/Fire/Rune Beetle, Swamp Dragon, Boura)
FE.DEFAULT_CALIB_DRAGON    = 0.98000 -- Medium Mounts (Hiryu, Lesser Hiryu, Reptalon)

FE.BUILTIN_MOUNT_CALIB = {
	[16060] = { k = 0.86370, name = "騎乗(Gゴキ等)" }, -- Giant / Fire Beetle
	[16021] = { k = 0.86370, name = "騎乗(Rゴキ)"   }, -- Rune Beetle
	[16061] = { k = 0.86370, name = "騎乗(沼ドラ)"  }, -- Swamp Dragon
	[16062] = { k = 0.86370, name = "騎乗(装甲沼)"  }, -- Armored Swamp Dragon
	[16076] = { k = 0.86370, name = "騎乗(ボウラ)"  }, -- Boura
	[16079] = { k = 0.86370, name = "騎乗(低車高)"  }, -- Coconut Crab
	[16081] = { k = 0.86370, name = "騎乗(低車高)"  }, -- Tarantula
	[16016] = { k = 0.98000, name = "騎乗(レプタ)"  }, -- Reptalon
	[16019] = { k = 0.98000, name = "騎乗(小飛竜)"  }, -- Lesser Hiryu
	[16020] = { k = 0.98000, name = "騎乗(飛竜)"    }, -- Hiryu
}

-- Element Color Palettes
FE.ELEMENT_ORDER = { "AUTO", "FIRE", "COLD", "POISON", "ENERGY", "PHYSICAL", "CHAOS" }

FE.ELEMENT_DEFS = {
	FIRE = {
		key     = "FIRE",
		nameJP  = "炎 (Fire)",
		shortJP = "炎属性",
		outer   = { r = 255, g = 165, b = 35  },
		core    = { r = 255, g = 245, b = 185 },
		ring    = { r = 255, g = 120, b = 30  },
		label   = { r = 255, g = 205, b = 85  },
	},
	COLD = {
		key     = "COLD",
		nameJP  = "冷気 (Cold)",
		shortJP = "冷気属性",
		outer   = { r = 90,  g = 215, b = 255 },
		core    = { r = 225, g = 250, b = 255 },
		ring    = { r = 65,  g = 195, b = 255 },
		label   = { r = 135, g = 230, b = 255 },
	},
	POISON = {
		key     = "POISON",
		nameJP  = "毒 (Poison)",
		shortJP = "毒属性",
		outer   = { r = 95,  g = 255, b = 75  },
		core    = { r = 220, g = 255, b = 185 },
		ring    = { r = 55,  g = 235, b = 90  },
		label   = { r = 130, g = 255, b = 115 },
	},
	ENERGY = {
		key     = "ENERGY",
		nameJP  = "エネ (Energy)",
		shortJP = "エネ属性",
		outer   = { r = 205, g = 120, b = 255 },
		core    = { r = 248, g = 215, b = 255 },
		ring    = { r = 185, g = 95,  b = 255 },
		label   = { r = 220, g = 160, b = 255 },
	},
	PHYSICAL = {
		key     = "PHYSICAL",
		nameJP  = "物理 (Physical)",
		shortJP = "物理属性",
		outer   = { r = 245, g = 200, b = 145 },
		core    = { r = 255, g = 250, b = 235 },
		ring    = { r = 235, g = 185, b = 110 },
		label   = { r = 245, g = 220, b = 175 },
	},
	CHAOS = {
		key     = "CHAOS",
		nameJP  = "カオス (Chaos)",
		shortJP = "カオス属性",
		outer   = { r = 255, g = 125, b = 220 },
		core    = { r = 255, g = 240, b = 255 },
		ring    = { r = 245, g = 110, b = 235 },
		label   = { r = 255, g = 165, b = 245 },
	},
}

-- Evasion & Shield Dome Themes
FE.DOME_THEME_ORDER = { "COSMIC", "ARCANE", "GOLD", "EMERALD", "CRIMSON" }

FE.DOME_THEMES = {
	COSMIC = {
		key     = "COSMIC",
		nameJP  = "星雲パープル",
		main    = { r = 235, g = 195, b = 255 },
		back    = { r = 175, g = 120, b = 255 },
		label   = { r = 225, g = 175, b = 255 },
	},
	ARCANE = {
		key     = "ARCANE",
		nameJP  = "蒼星シアン",
		main    = { r = 155, g = 235, b = 255 },
		back    = { r = 90,  g = 185, b = 255 },
		label   = { r = 155, g = 235, b = 255 },
	},
	GOLD = {
		key     = "GOLD",
		nameJP  = "金剛ゴールド",
		main    = { r = 255, g = 225, b = 140 },
		back    = { r = 255, g = 175, b = 75  },
		label   = { r = 255, g = 225, b = 135 },
	},
	EMERALD = {
		key     = "EMERALD",
		nameJP  = "翠風エメラルド",
		main    = { r = 140, g = 255, b = 190 },
		back    = { r = 75,  g = 220, b = 135 },
		label   = { r = 140, g = 255, b = 190 },
	},
	CRIMSON = {
		key     = "CRIMSON",
		nameJP  = "紅蓮クリムゾン",
		main    = { r = 255, g = 150, b = 185 },
		back    = { r = 255, g = 85,  b = 125 },
		label   = { r = 255, g = 165, b = 200 },
	},
}

-- Per-SPM Visual Profiles (for all 31 Weapon Special Moves)
FE.SPM_PROFILES = {
	[1]  = { name = "Armor Ignore",       jp = "アーマーイグノア",     kind = "PIERCE",   outer = { r = 110, g = 235, b = 255 }, core = { r = 235, g = 252, b = 255 } },
	[2]  = { name = "Bleed Attack",       jp = "ブリード",             kind = "CRIMSON",  outer = { r = 255, g = 65,  b = 85  }, core = { r = 255, g = 215, b = 220 } },
	[3]  = { name = "Concussion Blow",    jp = "コンカッション",       kind = "HEAVY",    outer = { r = 255, g = 195, b = 65  }, core = { r = 255, g = 248, b = 205 } },
	[4]  = { name = "Crushing Blow",      jp = "クラッシングブロウ",   kind = "HEAVY",    outer = { r = 255, g = 185, b = 45  }, core = { r = 255, g = 245, b = 195 } },
	[5]  = { name = "Disarm",             jp = "ディスアーム",         kind = "ARCANE",   outer = { r = 210, g = 135, b = 255 }, core = { r = 245, g = 225, b = 255 } },
	[6]  = { name = "Dismount",           jp = "ディスマウント",       kind = "HEAVY",    outer = { r = 255, g = 165, b = 60  }, core = { r = 255, g = 235, b = 195 } },
	[7]  = { name = "Double Strike",      jp = "ダブルストライク",     kind = "WEAPON",   outer = nil,                           core = nil },
	[8]  = { name = "Infectious Strike",  jp = "インフェクシャス",     kind = "VENOM",    outer = { r = 85,  g = 255, b = 95  }, core = { r = 225, g = 255, b = 215 } },
	[9]  = { name = "Mortal Strike",      jp = "モータルストライク",   kind = "CRIMSON",  outer = { r = 255, g = 55,  b = 75  }, core = { r = 255, g = 215, b = 140 } },
	[10] = { name = "Moving Shot",        jp = "ムービングショット",   kind = "PIERCE",   outer = { r = 130, g = 220, b = 255 }, core = { r = 235, g = 250, b = 255 } },
	[11] = { name = "Paralyzing Blow",    jp = "パラライズブロウ",     kind = "ARCANE",   outer = { r = 195, g = 115, b = 255 }, core = { r = 245, g = 220, b = 255 } },
	[12] = { name = "Shadow Strike",      jp = "シャドウストライク",   kind = "ARCANE",   outer = { r = 155, g = 110, b = 255 }, core = { r = 230, g = 215, b = 255 } },
	[13] = { name = "Whirlwind Attack",   jp = "WWA (旋風攻撃)",       kind = "WWA",      tiles = 1 },
	[14] = { name = "Riding Swipe",       jp = "ライディングスワイプ", kind = "HEAVY",    outer = { r = 255, g = 185, b = 75  }, core = { r = 255, g = 245, b = 205 } },
	[15] = { name = "Frenzied Whirlwind", jp = "Frenzied WWA",         kind = "WWA",      tiles = 2 },
	[16] = { name = "Block",              jp = "ブロック",             kind = "SHIELD",   outer = { r = 255, g = 215, b = 95  }, core = { r = 255, g = 248, b = 215 } },
	[17] = { name = "Defense Mastery",    jp = "ディフェンスマスタリ", kind = "SHIELD",   outer = { r = 135, g = 225, b = 255 }, core = { r = 230, g = 250, b = 255 } },
	[18] = { name = "Nerve Strike",       jp = "ナーブストライク",     kind = "ARCANE",   outer = { r = 215, g = 120, b = 255 }, core = { r = 248, g = 220, b = 255 } },
	[19] = { name = "Talon Strike",       jp = "タロンストライク",     kind = "CRIMSON",  outer = { r = 255, g = 90,  b = 90  }, core = { r = 255, g = 225, b = 215 } },
	[20] = { name = "Feint",              jp = "フェイント",           kind = "SHIELD",   outer = { r = 185, g = 140, b = 255 }, core = { r = 240, g = 225, b = 255 } },
	[21] = { name = "Dual Wield",         jp = "デュアルウィールド",   kind = "WEAPON",   outer = nil,                           core = nil },
	[22] = { name = "Double Shot",        jp = "ダブルショット",       kind = "WEAPON",   outer = nil,                           core = nil },
	[23] = { name = "Armor Pierce",       jp = "アーマーピアース",     kind = "PIERCE",   outer = { r = 95,  g = 240, b = 255 }, core = { r = 235, g = 255, b = 255 } },
	[24] = { name = "Bladeweave",         jp = "ブレードウィーブ",     kind = "ARCANE",   outer = { r = 165, g = 225, b = 255 }, core = { r = 240, g = 250, b = 255 } },
	[25] = { name = "Force Arrow",        jp = "フォースアロー",       kind = "PIERCE",   outer = { r = 125, g = 235, b = 255 }, core = { r = 235, g = 252, b = 255 } },
	[26] = { name = "Lightning Arrow",    jp = "ライトニングアロー",   kind = "ARCANE",   outer = { r = 195, g = 140, b = 255 }, core = { r = 245, g = 230, b = 255 } },
	[27] = { name = "Psychic Attack",     jp = "サイキックアタック",   kind = "ARCANE",   outer = { r = 225, g = 115, b = 255 }, core = { r = 250, g = 225, b = 255 } },
	[28] = { name = "Serpent Arrow",      jp = "サーペントアロー",     kind = "VENOM",    outer = { r = 85,  g = 255, b = 105 }, core = { r = 225, g = 255, b = 215 } },
	[29] = { name = "Force of Nature",    jp = "フォースオブネイチャ", kind = "HEAVY",    outer = { r = 135, g = 255, b = 120 }, core = { r = 235, g = 255, b = 215 } },
	[30] = { name = "Infused Throw",      jp = "インフューズスロウ",   kind = "HEAVY",    outer = { r = 255, g = 175, b = 75  }, core = { r = 255, g = 240, b = 205 } },
	[31] = { name = "Mystic Arc",         jp = "ミスティックアーク",   kind = "ARCANE",   outer = { r = 150, g = 215, b = 255 }, core = { r = 235, g = 250, b = 255 } },
}

-- AoE Spell Definitions (Spell ID -> Element & UO Tile Radius)
FE.AOE_SPELLS = {
	[57]  = { name = "Earthquake (アースクエイク)", short = "Earthquake", elem = "PHYSICAL", tiles = 6, isEarthquake = true },
	[115] = { name = "Wither (ウィザー)",           short = "Wither",     elem = "COLD",     tiles = 4 },
	[207] = { name = "Holy Light (ホーリーライト)", short = "Holy Light", elem = "FIRE",     tiles = 3 },
	[110] = { name = "Poison Strike",               short = "PoisonStrk", elem = "POISON",   tiles = 3 },
	[55]  = { name = "Meteor Swarm",                short = "Meteor",     elem = "FIRE",     tiles = 3 },
	[605] = { name = "Thunderstorm",                short = "Thunder",    elem = "ENERGY",   tiles = 5 },
	[49]  = { name = "Chain Lightning",             short = "ChainLight", elem = "ENERGY",   tiles = 3 },
	[610] = { name = "Wildfire",                    short = "Wildfire",   elem = "FIRE",     tiles = 4 },
}

-- Elemental Damage Cliloc TIDs
FE.TID_ELEM_DAMAGE = {
	[1060405] = "FIRE",
	[1060404] = "COLD",
	[1060406] = "POISON",
	[1060407] = "ENERGY",
	[1072846] = "CHAOS",
	[1060403] = "PHYSICAL",
}

----------------------------------------------------------------
-- 2. Default Settings & Runtime State
----------------------------------------------------------------
FE.DefaultSettings = {
	enabled                  = false,         -- Master ON/OFF (Default OFF: enabled when user turns on effects)
	perfMode                 = "FULL",        -- "FULL" (標準2層) | "LIGHT" (省負荷1層・10FPS) | "RING" (超軽量リングのみ)
	showLabels               = true,          -- フィールド上のコンパクト状態ラベル表示
	chatLog                  = false,         -- チャットログ通知

	-- Tab 1: 視点・カメラ・足元1マス基準・頭上表示・中央2D警告
	calibGridEnabled         = false,         -- 足元1マス＆3マス基準グリッドの常時表示
	autoZoomSync             = true,          -- 3Dカメラズーム自動追従
	motionLockEnabled        = true,          -- 掘る動作・歩行ステップ・騎乗切替時のズーム揺れ防止ロック
	tileScalePct             = 100,           -- タイルサイズ微調整倍率 (80..125%)
	manualCameraZoom         = 16.0,          -- 固定ズーム選択時の基準値 (9.0..26.0)
	centerOffsetX            = 0,             -- 足元タイル中心 X微調整 (-36..+36 px)
	centerOffsetY            = 0,             -- 足元タイル中心 Y微調整 (-36..+36 px)
	domeYOffset              = 0,             -- Evasionドーム・胴体高さ Y微調整 (-36..+36 px)
	areaYOffset              = 0,             -- 範囲エフェクト・WWA高さ Y微調整 (-36..+36 px)
	calibConstUnmounted      = 0.94500,       -- 徒歩時の3D頭上ボーン投影定数
	calibConstMounted        = 1.20944,       -- 標準騎乗時の3D頭上ボーン投影定数
	centerScreenMaster       = false,         -- 画面中央2D警告エフェクト (CenterScreenText) 全体ON/OFF
	centerScreenStatus       = false,         -- HP低下・武装解除・石化・蜘蛛の巣・速度低下・ブラッドオース警告
	centerScreenCombat       = false,         -- 破片残留 (Splintering) ＆ コープスキン検知アラート
	centerScreenPos          = "topcenter",   -- センターアナウンス表示位置 (topcenter / center / topright / topleft)
	centerScreenScale        = 100,           -- センターアナウンス表示サイズ (50 / 60 / 70 / 80 / 90 / 100)

	-- Tab 2: 防御シールド系 (Evasion - BUG-344: Practical core default ON, independent of master S.enabled)
	evasionEnabled           = true,          -- 武士道 Evasion 3D六角バリア（既定 ON・独立稼働）
	evasionBlinkWarn         = false,         -- 点滅予告は廃止（常に滑らかに回転）
	evasionTheme             = "COSMIC",      -- COSMIC / ARCANE / GOLD / EMERALD / CRIMSON
	evasionCastDomeMode      = "CONVERGE",    -- BUG-188: "CONVERGE" (収束) / "EXPAND" (発散) / "OFF"
	evasionScale             = 1.00,          -- 1.00 固定標準
	evasionAlpha             = 0.92,          -- 0.20 .. 1.00
	evasionFps               = 14,            -- 滑らかな3D回転スピード
	subShieldEnabled         = false,         -- Confidence / Counter Attack / Attune / Feint シールド可視化
	confidenceEnabled        = false,
	counterEnabled           = false,
	attuneEnabled            = false,
	feintShieldEnabled       = false,

	-- Tab 3: SPM (スペシャルムーブ待機＆発動演出)
	spmArmedEnabled          = false,         -- SPM 待機中 (Armed) の足元オーラリング
	wwaEnabled               = false,         -- WWA / Frenzied WWA 回転斬撃
	wwaColorMode             = "AUTO",        -- AUTO / FIRE / COLD / POISON / ENERGY / PHYSICAL / CHAOS
	wwaRadiusTiles           = 0,             -- 0=自動(UO仕様1/2マス), 1, 2, 3
	wwaAlpha                 = 0.95,
	wwaDuration              = 0.55,
	spmImpactEnabled         = false,         -- 単体SPM (Double Strike / AI / Mortal等) ヒット閃光
	spmImpactScope           = "ALL",         -- "ALL" (全SPM) | "MAJOR" (DS/AI/Mortal/Crushingのみ)
	spmImpactColorMode       = "AUTO",        -- AUTO (SPM固有色＋武器属性) / FIRE / COLD / POISON / ENERGY / PHYSICAL / CHAOS
	spmImpactScale           = 1.00,
	spmImpactAlpha           = 0.95,
	spmImpactDuration        = 0.52,

	-- Tab 4: 範囲呪文・アースクエイク・ウィザー
	aoeSpellEnabled          = false,         -- 範囲呪文エフェクト全体 (互換用)
	earthquakeEnabled        = false,         -- アースクエイク (Spell 57: 6マス) 衝撃波エフェクト
	witherEnabled            = false,         -- ウィザー (Spell 115: 4マス) 衝撃波エフェクト
	areaElementMode          = "AUTO",        -- AUTO / FIRE / COLD / POISON / ENERGY / PHYSICAL / CHAOS
	areaRadiusTiles          = 0,             -- 0=自動(UO仕様: HolyLight3/Wither4/EQ6マス), 1..6
	areaAlpha                = 0.90,
	areaDuration             = 0.58,

	-- Tab 5: AFK ＆ ベンダー検索可能ステータス演出
	afkEffectEnabled         = false,         -- AFKモード中の自キャラ保護オーラ＆ドーム
	afkEffectTheme           = "ARCANE",      -- ARCANE (ハイド中シアン) / GOLD (アンバー) / EMERALD
	vendorReadyEffectEnabled = false,         -- ベンダー検索可能エリア (安全圏) ＆ DBメンテ待機オーラ
	vendorReadyDisplayMode   = "WINDOW_ONLY", -- "WINDOW_ONLY" (検索画面オープン中＆メンテ待機中のみ) | "ALWAYS" (安全圏かつ非戦闘時に常時)
	vendorMaintAutoAFK       = true,          -- アトランDBメンテ遭遇時に自動でAFK切断防止＆メンテ明け自動再開

	-- Skill Effects: Detecting Hidden (DH) [Core Default ON] & Optional Custom Magic VFX [BUG-344 Default OFF Opt-in]
	detectHiddenEnabled      = true,          -- 探知(DH) 『円』大半球＋薄透過すりガラスタイル(Ghost Veil)表示
	dhTileOpacity            = 0.50,          -- BUG-230: 探知(DH) 薄透過タイルの濃さ（不透明度: 0.15〜1.00）
	dhMarkTtlSec             = 180,           -- BUG-598: 探知(DH) 薄透過タイルの自動消滅時間（秒: 30/60/120/180/300/600・無制限なし）
	dhChestSpotlightEnabled  = true,          -- BUG-301: 探知(DH) 後に Ctrl+Shift で検知した暗い宝箱の複数同時ゴールドスポットライト演出
	mageryCastCircleEnabled  = false,         -- 魔法詠唱 3D 魔法陣エフェクト (EB / FS / EX・PC対象・既定 OFF オプトイン)
	mageryZoltraakEnabled    = false,         -- EB/FS/EX ターゲット待機中(圧縮臨界コア)＆発動(ゾルトラーク/波動砲)演出 (既定 OFF)
	ebBeamStyle              = "zoltraak",    -- BUG-216: EB 発射演出スタイル ("zoltraak" | "wave_cannon")
	mageryLowAttackVfxEnabled = false,        -- 低〜中サークル攻撃魔法(MA/Harm/FB/LT)発動・着弾エフェクト (既定 OFF オプトイン)
	recallPortalVfxEnabled   = false,         -- BUG-217: リコール転移ポータル陣 (既定 OFF オプトイン)
	meteorSwarmVfxEnabled    = false,         -- BUG-218: メテオスウォーム 紅蓮の隕石流星群 ＆ 連鎖マグマ衝撃波 (既定 OFF オプトイン)
	bardMasteryAuraEnabled   = false,         -- BUG-344: バードマスタリー独自オーラ (既定 OFF オプトイン・pf>=1時自動半透明調和)
	evasionDeflectVfxEnabled = true,          -- 武士道 Evasion ダメージカット(*evades*) 太刀受け流し一閃＆黄金火花演出
	evasionShowEvadesText    = true,          -- 自キャラ頭上の *evades* テキスト表示 ON/OFF (OFFでも回避VFXは発動)
}

FE.Settings = {}

-- BUG-178 / BUG-180: Low/Mid-Circle Attack Spell Release/Impact VFX (Plan A: Sharp Minimal Flash, NO cast circle / NO hold circle)
FE.LOW_ATTACK_SPELLS = {
	[5]  = { key = "MA",   mode = "PROJ",    tex = "artemis_vfx_ma_bolt",    flightDur = 0.78, previewFlightDur = 0.40, impactDur = 0.24, projMul = 4.2, projMax = 148, impTex = "artemis_zoltraak_impact", impTint = { 255, 224, 128 }, impMul = 5.2, impMax = 160, yOff = 1.92, name = "Magic Arrow (MA)" },
	[12] = { key = "Harm", mode = "INSTANT", tex = "artemis_vfx_harm_frost", dur = 0.34, szMul = 7.0, szMax = 210, yOff = 1.85, name = "Harm" },
	[18] = { key = "FB",   mode = "PROJ",    tex = "artemis_vfx_fb_orb",     flightDur = 0.85, previewFlightDur = 0.46, impactDur = 0.34, projMul = 4.8, projMax = 168, impTex = "artemis_vfx_fb_impact",   impTint = { 255, 255, 255 }, impMul = 6.6, impMax = 210, yOff = 1.92, name = "Fireball (FB)" },
	[30] = { key = "LT",   mode = "BOLT",    tex = "artemis_vfx_lt_bolt",    dur = 0.38, wMul = 6.2, wMax = 190, hMul = 10.5, hMax = 340, yOff = 2.05, name = "Lightning (LT)" },
}

FE.LowAttack = FE.LowAttack or {
	slots            = {},
	activeCount      = 0,
	pending          = nil,
	_lastSeenCurTgtId = 0,
}

-- BUG-153 / BUG-157: Magery 3D Casting Magic Circles (Frieren-inspired true 3D oblique & vertical projection)
FE.MAGERY_CAST_SPELLS = {
	[42] = {
		key   = "EB",
		tex   = "artemis_cast_eb",
		texSe = "artemis_cast_eb_se",
		texNe = "artemis_cast_eb_ne",
		glow  = { r = 90,  g = 165, b = 255 },
		name  = "Energy Bolt (EB)",
	},
	[51] = {
		key   = "FS",
		tex   = "artemis_cast_fs",
		texSe = "artemis_cast_fs_se",
		texNe = "artemis_cast_fs_ne",
		glow  = { r = 255, g = 46,  b = 78  },
		name  = "Flame Strike (FS)",
	},
	[43] = {
		key   = "EX",
		tex   = "artemis_cast_ex",
		texSe = "artemis_cast_ex_se",
		texNe = "artemis_cast_ex_ne",
		glow  = { r = 255, g = 178, b = 40  },
		name  = "Explosion (EX)",
	},
	[57] = {
		key        = "EQ",
		tex        = "artemis_eq_charge_circle",
		glow       = { r = 255, g = 176, b = 44  },
		name       = "Earthquake (EQ)",
		isGroundEQ = true,
	},
}
FE.MAGERY_CAST_KEY_TO_ID = { EB = 42, FS = 51, EX = 43, EQ = 57 }
FE.MAGERY_CAST_MAX_SLOTS = 6 -- Slot 1 = Self priority, Slots 2..6 = Other PCs

FE.CastCircle = {
	slots                = {},
	activeCount          = 0,
	selfDir              = { dx = 0.8944, dy = 0.4472, angleDeg = 26.6, projMode = "diag_se", aspectX = 1.00, aspectY = 1.00, frontIsNear = true }, -- Default SE 2:1 oblique 3D
	lastSelfLocX         = nil,
	lastSelfLocY         = nil,
	pcDirCache           = {},
	pcDirOrder           = {},
	lastLClickAt         = -999.0,
	lastLClickX          = nil,
	lastLClickY          = nil,
	lastLClickOverWin    = "",
	lastWorldClickMobId  = 0,
	lastWorldClickMobAt  = -999.0,
	lastClickedTargetId  = 0,
	lastClickedTargetAt  = -999.0,
	lastHoverMobId       = 0,
	lastHoverMobAt       = -999.0,
	lastCompletedSpellId  = 0,
	lastCompletedAt       = -999.0,
	lastCompletedAirX     = nil,
	lastCompletedAirY     = nil,
	lastCompletedFireDone = false,
	lastSpellMetaId       = 0,
	lastSpellMetaTT       = 0,
	lastSpellMetaTgtId    = 0,
	lastSpellMetaAt       = -999.0,
	lastCancelAt          = -999.0,
}

-- BUG-168: Independent Zero-Destroy Fire Pools (EB Zoltraak Laser / FS Flame Pillar / EX Countdown -> Detonation)
FE.Zoltraak = {
	ebSlots     = {}, -- 2 slots
	fsSlots     = {}, -- 2 slots
	exSlots     = {}, -- 2 slots (independent so EX -> EB combo overlaps cleanly!)
	activeCount = 0,
}

FE.DH = {
	marks           = {}, -- ["facet:x:y"] -> { x, y, facet, kind = "core"|"edge" }
	markList        = {}, -- Ordered list for fast iteration
	markCount       = 0,
	visibleCount    = 0,
	castCount       = 0,
	ripple          = nil, -- { x, y, facet, age, duration }
	pendingUntil    = 0,
	pendingStart    = 0,
	sawCursor       = false,
	overlayReady    = false,
	visible         = false,
	dotPool         = {},
	dotColorCache   = {},
	rippleImg       = nil,
}

FE.State = {
	initialized            = false,
	overlaysCreated        = false,
	activeTab              = 1,
	clock                  = 0.0,
	scanDelta              = 0.0,
	cameraDelta            = 0.0,

	-- 3D Camera & Isometric Tile Projection State
	tileHalfUI             = 22.0,
	tileFullUIPx           = 44.0,
	tileFullPhysPx         = 44.0,
	cameraZoom             = 16.0,
	cameraZoomPct          = 100,
	zoomProbeAttachedId    = 0,
	zoomProbeLive          = false,
	zoomProbeFailTicks     = 0,
	zoomProbeAwaiting      = false,
	probeHeartbeatCounter  = 0,
	lastStableProbeRatio   = 1.0,
	prevProbeDx            = nil,
	prevProbeDy            = nil,
	baselineProbeDx        = nil,
	baselineProbeDy        = nil,
	probeSteadyTicks       = 0,
	zoomDirSign            = 0,
	zoomDirTicks           = 0,
	activeCalibK           = nil,
	needBaselineXfer       = false,
	zoomCalibratedOnce     = false,
	prevCursorTarget       = false,
	lastSpellActiveAt      = -999.0,
	baseProbeDistUnmounted = nil,
	baseProbeDxUnmounted   = nil,
	baseProbeDistMounted   = nil,
	baseProbeDxMounted     = nil,
	lastProbeMounted       = nil,
	needMountBaselineXfer  = false,
	mountProfileKey        = "unmounted",
	mountProfileName       = "徒歩",
	mountCalibConst        = 0.94500,
	registeredMountObjId   = 0,
	lockZoomUntilTime      = -999.0,
	moveLockUntilTime      = -999.0,
	lastPlayerLocX         = nil,
	lastPlayerLocY         = nil,
	lastPlayerLocZ         = nil,
	lastPlayerFacet        = nil,

	-- Target Screen Position Probe State
	targetProbeAttachedId  = 0,
	targetOffX             = {},
	targetOffY             = {},
	lastValidTargetOffX    = nil,
	lastValidTargetOffY    = nil,
	lastValidTargetOffTime = -999.0,

	-- Cached Texture Names
	texRing                = nil,
	texDiamond             = nil,
	texEvasion             = nil,
	texWWAOuter            = nil,
	texWWACore             = nil,
	texAreaOuter           = nil,
	texAreaCore            = nil,
	texSpmOuter            = nil,
	texSpmCore             = nil,
	texEarthquake          = nil,
	texWither              = nil,
	texMagicAura           = nil,

	-- 0. Calibration Grid Overlay State
	calibShowing           = false,
	calibPreviewTimer      = 0.0,

	-- 1. Shield Dome State (Evasion / Confidence / Counter / Attune / Feint)
	shieldActive           = false,
	shieldKind             = "EVASION",
	shieldThemeKey         = "COSMIC",
	shieldElapsed          = 0.0,
	shieldRemainSec        = 8.0,
	shieldIsPreview        = false,
	shieldShowing          = false,
	shieldLastFrame        = -1,

	-- 2. Non-Combat Status & SPM Armed Foot Ring State
	statusShowing          = false,
	statusKind             = "NONE",
	statusAnimTime         = 0.0,
	statusPreviewKind      = nil,
	statusPreviewTimer     = 0.0,
	vendorWakeTimer        = 0.0,
	lastVendorStatus       = "UNKNOWN",

	-- 3. WWA Circular Slash State
	wwaActive              = false,
	wwaElapsed             = 0.0,
	wwaDuration            = 0.55,
	wwaElem                = "PHYSICAL",
	wwaTiles               = 1,
	wwaShowing             = false,
	wwaLastFrame           = -1,

	-- 4. AoE / Earthquake / Wither State
	aoeActive              = false,
	aoeElapsed             = 0.0,
	aoeDuration            = 0.58,
	aoeElem                = "FIRE",
	aoeTiles               = 3,
	aoeIsEarthquake        = false,
	aoeIsWither            = false,
	aoeLabel               = "",
	aoeShowing             = false,
	aoeLastFrame           = -1,

	-- 5. Single-Target SPM Impact Flash State
	spmActive              = false,
	spmElapsed             = 0.0,
	spmDuration            = 0.52,
	spmTargetId            = 0,
	spmAttachedId          = 0,
	spmAbilityId           = 7,
	spmIsPreview           = false,
	spmOuterCol            = { r = 255, g = 180, b = 50 },
	spmCoreCol             = { r = 255, g = 245, b = 200 },
	spmLabel               = "",
	spmShowing             = false,
	spmLastFrame           = -1,

	-- Weapon & Combat Tracking
	detectedWeaponElem     = "FIRE",
	lastDamagedMobileId    = 0,
	lastDamagedTime        = -999.0,
	lastArmedSpmId         = 0,
	lastArmedTime          = -999.0,
	lastTeleportTime       = -999.0,
	lastSpellRequestTime   = -999.0,

	-- BUG-187 / BUG-188: Bushido Evasion One-Shot 3D Aura Cast Dome State
	evadeCastDomeActive          = false,
	evadeCastDomeElapsed         = 0.0,
	evadeCastDomeDuration        = 0.58,
	evadeCastDomeLastFrame       = -1,
	evadeCastDomeLastTrigger     = -999.0,
	evadeCastDomeShowing         = false,
	evadeCastDomeThemeKey        = "COSMIC",
	evadeCastDomeMode            = "CONVERGE",
	evadeCastDomeConvergeFlashed = false,

	-- BUG-192: Bard Mastery Active Character Aura State (Zero-Destroy, Event-Driven, 0.00ms Idle)
	bardMasteryActive            = false,
	bardMasteryFading            = false,
	bardMasterySchool            = "PEACE",
	bardMasterySongCount         = 0,
	bardMasteryElapsed           = 0.0,
	bardMasteryFadeElapsed       = 0.0,
	bardMasteryLastFrame         = -1,
	bardMasteryShowing           = false,
}

----------------------------------------------------------------
-- 3. Settings Load / Save
----------------------------------------------------------------
function FE.LoadSettings()
	if not Interface then
		for k, v in pairs(FE.DefaultSettings) do
			FE.Settings[k] = v
		end
		return
	end
	for k, defVal in pairs(FE.DefaultSettings) do
		local key = "Artemis_FE_" .. k
		if type(defVal) == "boolean" and Interface.LoadBoolean then
			FE.Settings[k] = Interface.LoadBoolean(key, defVal)
		elseif type(defVal) == "number" and Interface.LoadNumber then
			local v = tonumber(Interface.LoadNumber(key, defVal))
			FE.Settings[k] = (v ~= nil) and v or defVal
		elseif type(defVal) == "string" and Interface.LoadString then
			local v = Interface.LoadString(key, defVal)
			FE.Settings[k] = (type(v) == "string" and v ~= "") and v or defVal
		else
			FE.Settings[k] = defVal
		end
	end

	-- BUG-177 / BUG-344: Keep unified EB/FS/EX Cast Circle + Zoltraak release toggle synchronized on load (strict == true)
	FE.Settings.mageryZoltraakEnabled = (FE.Settings.mageryCastCircleEnabled == true)
	-- BUG-216: Validate EB beam style ("zoltraak" | "wave_cannon")
	if FE.Settings.ebBeamStyle ~= "wave_cannon" then
		FE.Settings.ebBeamStyle = "zoltraak"
	end

	if not FE.DOME_THEMES[FE.Settings.evasionTheme] then
		FE.Settings.evasionTheme = "COSMIC"
	end
	if FE.Settings.perfMode ~= "FULL" and FE.Settings.perfMode ~= "LIGHT" and FE.Settings.perfMode ~= "RING" then
		FE.Settings.perfMode = "FULL"
	end
	if Interface.LoadBoolean and Interface.SaveBoolean and not Interface.LoadBoolean("Artemis_FE_MigratedWindowOnly_v1", false) then
		FE.Settings.vendorReadyDisplayMode = "WINDOW_ONLY"
		if Interface.SaveString then
			Interface.SaveString("Artemis_FE_vendorReadyDisplayMode", "WINDOW_ONLY")
		end
		Interface.SaveBoolean("Artemis_FE_MigratedWindowOnly_v1", true)
	end
	if Interface.LoadBoolean and Interface.SaveBoolean and not Interface.LoadBoolean("Artemis_FE_MigratedAllDefaultOff_v1", false) then
		local offKeys = {
			"enabled", "calibGridEnabled", "centerScreenMaster", "centerScreenStatus", "centerScreenCombat",
			"evasionEnabled", "subShieldEnabled", "confidenceEnabled", "counterEnabled", "attuneEnabled", "feintShieldEnabled",
			"spmArmedEnabled", "wwaEnabled", "spmImpactEnabled", "aoeSpellEnabled", "earthquakeEnabled", "witherEnabled",
			"afkEffectEnabled", "vendorReadyEffectEnabled",
		}
		for _, k in ipairs(offKeys) do
			FE.Settings[k] = false
			Interface.SaveBoolean("Artemis_FE_" .. k, false)
		end
		Interface.SaveBoolean("Artemis_FE_MigratedAllDefaultOff_v1", true)
	end
	-- BUG-344: One-time V2 VFX policy migration (Practical Core ON [Evasion], Optional Custom Magic VFX OFF opt-in)
	if Interface.LoadBoolean and Interface.SaveBoolean and not Interface.LoadBoolean("Artemis_FE_MigratedVfxPolicy_v2", false) then
		FE.Settings.evasionEnabled            = true
		FE.Settings.mageryCastCircleEnabled   = false
		FE.Settings.mageryZoltraakEnabled     = false
		FE.Settings.mageryLowAttackVfxEnabled = false
		FE.Settings.recallPortalVfxEnabled    = false
		FE.Settings.meteorSwarmVfxEnabled     = false
		FE.Settings.bardMasteryAuraEnabled    = false
		Interface.SaveBoolean("Artemis_FE_evasionEnabled", true)
		Interface.SaveBoolean("Artemis_FE_mageryCastCircleEnabled", false)
		Interface.SaveBoolean("Artemis_FE_mageryZoltraakEnabled", false)
		Interface.SaveBoolean("Artemis_FE_mageryLowAttackVfxEnabled", false)
		Interface.SaveBoolean("Artemis_FE_recallPortalVfxEnabled", false)
		Interface.SaveBoolean("Artemis_FE_meteorSwarmVfxEnabled", false)
		Interface.SaveBoolean("Artemis_FE_bardMasteryAuraEnabled", false)
		Interface.SaveBoolean("Artemis_FE_MigratedVfxPolicy_v2", true)
	end

	FE.Settings.tileScalePct     = Clamp(math.floor((tonumber(FE.Settings.tileScalePct) or 100) + 0.5), 70, 150)
	FE.Settings.manualCameraZoom = Clamp(tonumber(FE.Settings.manualCameraZoom) or 16.0, FE.CAMERA_ZOOM_MIN, FE.CAMERA_ZOOM_MAX)
	FE.Settings.centerOffsetX    = Clamp(math.floor((tonumber(FE.Settings.centerOffsetX) or 0) + 0.5), -48, 48)
	FE.Settings.centerOffsetY    = Clamp(math.floor((tonumber(FE.Settings.centerOffsetY) or 0) + 0.5), -48, 48)
	FE.Settings.domeYOffset      = Clamp(math.floor((tonumber(FE.Settings.domeYOffset) or 0) + 0.5), -48, 48)
	FE.Settings.areaYOffset      = Clamp(math.floor((tonumber(FE.Settings.areaYOffset) or 0) + 0.5), -48, 48)
	FE.Settings.evasionScale     = Clamp(FE.Settings.evasionScale, 0.60, 1.60)
	FE.Settings.evasionAlpha     = Clamp(FE.Settings.evasionAlpha, 0.20, 1.00)
	FE.Settings.spmImpactScale   = Clamp(FE.Settings.spmImpactScale, 0.60, 1.60)
	FE.Settings.spmImpactAlpha   = Clamp(FE.Settings.spmImpactAlpha, 0.20, 1.00)
	FE.Settings.areaAlpha        = Clamp(FE.Settings.areaAlpha, 0.20, 1.00)
	FE.Settings.areaDuration     = Clamp(FE.Settings.areaDuration, 0.35, 1.00)
	FE.Settings.dhTileOpacity    = Clamp(tonumber(FE.Settings.dhTileOpacity) or 0.50, 0.15, 1.00)
	FE.Settings.dhMarkTtlSec     = FE.NormalizeDetectHiddenMarkTtl(FE.Settings.dhMarkTtlSec)
	-- BUG-301: Persist via dedicated Artemis_FE_DHChestSpotlight key (default true)
	if Interface.LoadBoolean then
		FE.Settings.dhChestSpotlightEnabled = Interface.LoadBoolean("Artemis_FE_DHChestSpotlight", FE.Settings.dhChestSpotlightEnabled ~= false)
	end

	FE.SyncViewportGuideBridge()
end

function FE.SaveSettings()
	if not Interface then return end
	for k, defVal in pairs(FE.DefaultSettings) do
		local key = "Artemis_FE_" .. k
		local val = FE.Settings[k]
		if val == nil then val = defVal end
		if type(defVal) == "boolean" and Interface.SaveBoolean then
			Interface.SaveBoolean(key, val == true)
		elseif type(defVal) == "number" and Interface.SaveNumber then
			Interface.SaveNumber(key, tonumber(val) or defVal)
		elseif type(defVal) == "string" and Interface.SaveString then
			Interface.SaveString(key, tostring(val))
		end
	end
	if Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_FE_DHChestSpotlight", FE.Settings.dhChestSpotlightEnabled ~= false)
	end
	FE.SyncViewportGuideBridge()
end

-- BUG-598: Detecting Hidden (DH) Ghost Veil auto-expire TTL (30..600s, no unlimited)
function FE.NormalizeDetectHiddenMarkTtl(val)
	local cur = tonumber(val)
	if not cur or cur <= 0 then
		return 180
	end
	local choices = FE.DH_MARK_TTL_CHOICES or { 30, 60, 120, 180, 300, 600 }
	local best = choices[4] or 180
	local bestDiff = 1e9
	for i = 1, #choices do
		local c = choices[i]
		local d = math.abs(cur - c)
		if d < bestDiff then
			bestDiff = d
			best = c
		end
	end
	return best
end

function FE.GetDetectHiddenMarkTtlSec()
	return FE.NormalizeDetectHiddenMarkTtl(FE.Settings and FE.Settings.dhMarkTtlSec)
end

function FE.ApplyDetectHiddenMarkTtl(newTtl)
	local ttl = FE.NormalizeDetectHiddenMarkTtl(newTtl)
	if FE.Settings then
		FE.Settings.dhMarkTtlSec = ttl
	end
	local dh = FE.DH
	if dh and dh.markList and dh.headIdx and dh.tailIdx and (dh.markCount or 0) > 0 then
		local now = (FE.State and FE.State.clock) or 0
		for idx = dh.headIdx, dh.tailIdx do
			local entry = dh.markList[idx]
			if entry then
				-- Keep markList[headIdx..tailIdx] strictly sorted by expireAt (= createdAt + ttl)
				entry.expireAt = (tonumber(entry.createdAt) or now) + ttl
			end
		end
	end
	return ttl
end

function FE.RunBug598SelfTest()
	local res = { passed = 0, failed = 0, checks = {} }
	local function chk(cond, name)
		if cond then
			res.passed = res.passed + 1
			res.checks[#res.checks + 1] = { name = name, ok = true }
		else
			res.failed = res.failed + 1
			res.checks[#res.checks + 1] = { name = name, ok = false }
		end
	end
	chk(FE.NormalizeDetectHiddenMarkTtl(nil) == 180, "CASE1_DEFAULT_180")
	chk(FE.NormalizeDetectHiddenMarkTtl(0) == 180, "CASE2_ZERO_NO_UNLIMITED")
	chk(FE.NormalizeDetectHiddenMarkTtl(15) == 30, "CASE3_CLAMP_MIN_30")
	chk(FE.NormalizeDetectHiddenMarkTtl(9999) == 600, "CASE4_CLAMP_MAX_600")
	chk(FE.NormalizeDetectHiddenMarkTtl(110) == 120, "CASE5_NEAREST_120")

	local origTtl = FE.Settings and FE.Settings.dhMarkTtlSec
	local origDH  = FE.DH
	local okRun, errRun = pcall(function()
		FE.DH = {
			headIdx   = 1,
			tailIdx   = 3,
			markCount = 2,
			marks     = {},
			markList  = {
				[1] = { createdAt = 100, expireAt = 700 },
				[2] = nil,
				[3] = { createdAt = 150, expireAt = 750 },
			},
		}
		local applied = FE.ApplyDetectHiddenMarkTtl(30)
		chk(applied == 30 and FE.GetDetectHiddenMarkTtlSec() == 30, "CASE6_APPLY_30")
		chk(FE.DH.markList[1].expireAt == 130 and FE.DH.markList[3].expireAt == 180, "CASE7_LIVE_RECALC_AND_MONOTONIC")
	end)
	FE.DH = origDH
	if FE.Settings then FE.Settings.dhMarkTtlSec = origTtl end
	if not okRun then
		chk(false, "RUNTIME_ERROR: " .. tostring(errRun))
	end
	return res
end

----------------------------------------------------------------
-- 4. Unified 3D Camera Zoom, Mount Profile & Tile Projection Engine
----------------------------------------------------------------
function FE.SyncViewportGuideBridge()
	local S  = FE.Settings
	local st = FE.State
	ViewportGuide.Config = ViewportGuide.Config or {}
	ViewportGuide.State  = ViewportGuide.State or {}
	ViewportGuide.Config.AutoZoomSync  = (S.autoZoomSync ~= false)
	ViewportGuide.Config.CenterOffsetX = S.centerOffsetX or 0
	ViewportGuide.Config.CenterOffsetY = S.centerOffsetY or 0
	ViewportGuide.Config.TileScalePct  = S.tileScalePct or 100
	ViewportGuide.Config.CameraZoom    = st.cameraZoom or 16.0
	ViewportGuide.State.LiveCameraZoom          = st.cameraZoom or 16.0
	ViewportGuide.State.EstCameraZoomVal        = st.cameraZoom or 16.0
	ViewportGuide.State.CameraZoomPct           = st.cameraZoomPct or 100
	ViewportGuide.State.EffectiveTileHalfUIPx   = st.tileHalfUI or 22.0
	ViewportGuide.State.EffectiveTilePx         = (st.tileHalfUI or 22.0) * 2.0
	ViewportGuide.State.EffectiveTileFullPhysPx = st.tileFullPhysPx or 44.0
	ViewportGuide.State.ZoomProbeLive           = st.zoomProbeLive == true
	-- BUG-044 Layer 5: Sync SettingsMenu camera bridge aliases
	CAM.CurrentZoom  = st.cameraZoom or 16.0
	CAM.TileHalfUI   = st.tileHalfUI or 22.0
	CAM.IsMounted    = (st.lastProbeMounted == true)
	CAM.IsZoomLocked = FE.IsZoomLockedByAction
end

function FE.ReleaseRegisteredMountObject()
	local st = FE.State
	local oldId = st.registeredMountObjId or 0
	if oldId ~= 0 then
		st.registeredMountObjId = 0
		local inHotbar = HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[oldId]
		if not inHotbar and UnregisterWindowData and WindowData and WindowData.ObjectInfo then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oldId)
		end
	end
end

function FE.GetMountProfile()
	local st = FE.State
	local S  = FE.Settings
	local pid = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId) or 0
	if pid <= 0 or not WindowData or not WindowData.PlayerEquipmentSlot then
		return false, "unmounted", "徒歩", S.calibConstUnmounted or FE.DEFAULT_CALIB_UNMOUNTED
	end
	local ridingSlot = (EquipmentData and EquipmentData.EQPOS_RIDING) or 25
	local slotData   = WindowData.PlayerEquipmentSlot[ridingSlot]
	if not slotData and not st._ridingSlotRegistered and RegisterWindowData then
		st._ridingSlotRegistered = true
		pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, ridingSlot)
		slotData = WindowData.PlayerEquipmentSlot[ridingSlot]
	end

	local mountObjId = slotData and tonumber(slotData.objectId) or 0
	if not mountObjId or mountObjId <= 0 then
		if st.registeredMountObjId ~= 0 then
			FE.ReleaseRegisteredMountObject()
		end
		return false, "unmounted", "徒歩", S.calibConstUnmounted or FE.DEFAULT_CALIB_UNMOUNTED
	end

	local mountType = tonumber(slotData.objectType) or 0
	if mountType <= 0 and WindowData.ObjectInfo then
		if st.registeredMountObjId ~= mountObjId then
			FE.ReleaseRegisteredMountObject()
			if not WindowData.ObjectInfo[mountObjId] and RegisterWindowData then
				pcall(RegisterWindowData, WindowData.ObjectInfo.Type, mountObjId)
				st.registeredMountObjId = mountObjId
			end
		end
		local info = WindowData.ObjectInfo[mountObjId]
		if info and info.objectType then
			mountType = tonumber(info.objectType) or 0
		end
	end

	if mountType > 0 and FE.BUILTIN_MOUNT_CALIB[mountType] then
		local entry = FE.BUILTIN_MOUNT_CALIB[mountType]
		return true, "m_" .. tostring(mountType), entry.name, entry.k
	end

	return true, "mounted_generic", "騎乗(標準)", S.calibConstMounted or FE.DEFAULT_CALIB_MOUNTED
end

function FE.LockZoomForAnimation(durationSec, transferBaseline)
	local dur = tonumber(durationSec) or 5.0
	local st  = FE.State
	local now = st.clock or 0.0
	if (now + dur) > (st.lockZoomUntilTime or -999.0) then
		st.lockZoomUntilTime = now + dur
	end
	st.probeSteadyTicks = 0
	st.zoomDirTicks     = 0
	st.zoomDirSign      = 0
	if transferBaseline ~= false then
		st.needBaselineXfer = true
	end
end
CAM.LockZoomForAnimation = FE.LockZoomForAnimation

function FE.CapAnimationLockTail(tailSec, transferBaseline)
	local tail = math.max(0.0, tonumber(tailSec) or 0.55)
	local st   = FE.State
	local now  = st.clock or 0.0
	local capT = now + tail
	if (st.lockZoomUntilTime or -999.0) > capT then
		st.lockZoomUntilTime = capT
	end
	if transferBaseline ~= false then
		st.needBaselineXfer = true
	end
end
CAM.CapAnimationLockTail = FE.CapAnimationLockTail

-- BUG-044 Layer 3: Check whether mouse wheel zoom or keybind zoom is configured
function FE.GetZoomInputState()
	local canWheelZoom = false
	local hasKeyZoom   = false
	local opts = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	if opts then
		local upAct = tonumber(opts.mouseScrollUpAction)
		local dnAct = tonumber(opts.mouseScrollDownAction)
		local msZoomIn  = tonumber(opts.MOUSESCROLL_ZOOM_IN_CAMERA) or 1
		local msZoomOut = tonumber(opts.MOUSESCROLL_ZOOM_OUT_CAMERA) or 2
		if upAct == msZoomIn or upAct == msZoomOut or dnAct == msZoomIn or dnAct == msZoomOut
			or upAct == 1 or upAct == 2 or dnAct == 1 or dnAct == 2 then
			canWheelZoom = true
		end
	end
	local kb = SystemData and SystemData.Settings and SystemData.Settings.Keybindings
	if type(kb) == "table" then
		for kName, v in pairs(kb) do
			if v ~= nil and string.find(string.upper(tostring(kName)), "ZOOM", 1, true) then
				local s = ""
				if type(WStringToString) == "function" then
					local okW, ws = pcall(WStringToString, v)
					if okW and type(ws) == "string" then s = ws end
				end
				if s == "" then
					local okS, ts = pcall(tostring, v)
					if okS and type(ts) == "string" and ts ~= "L\"\"" and not string.find(ts, "userdata", 1, true) then
						s = ts
					end
				end
				if s ~= "" then
					hasKeyZoom = true
					break
				end
			end
		end
	end
	return canWheelZoom, hasKeyZoom
end
CAM.GetZoomInputState = FE.GetZoomInputState

function FE.IsMouseOverWorldForZoom()
	local overWin = SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name
	if not overWin or overWin == "" or overWin == "Root" or overWin == "ResizeWindow" or overWin == "WorldWindow" then
		return true
	end
	if overWin:sub(1, 19) == "OverheadTextWindow_"
		or overWin:sub(1, 17) == "OverheadNameSlot_"
		or overWin:sub(1, 19) == "ObjectHandleWindow_"
		or overWin:sub(1, 12) == "ArtemisField"
		or overWin:sub(1, 16) == "TreasureHuntNavi" then
		return true
	end
	return false
end

function FE.IsZoomLockedByAction()
	if FE.Settings.motionLockEnabled == false then
		return false
	end
	local st  = FE.State
	local now = st.clock or 0.0
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId > 0 and OverheadText and OverheadText.ActiveCasts and OverheadText.ActiveCasts[playerId] ~= nil then
		st.needBaselineXfer  = true
		st.lastSpellActiveAt = now
		return true
	end
	if now < ((st.lastSpellActiveAt or -999.0) + 0.85) then
		return true
	end
	if now < (st.lockZoomUntilTime or -999.0) then
		return true
	end
	if now < (st.moveLockUntilTime or -999.0) then
		return true
	end
	return false
end
CAM.IsZoomLockedByAction = FE.IsZoomLockedByAction
CAM.IsZoomLocked         = FE.IsZoomLockedByAction

function FE.EnsureZoomProbeAttached(forceReattach)
	local st       = FE.State
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId <= 0 then
		st.zoomProbeAttachedId = 0
		st.zoomProbeLive       = false
		return false
	end
	if type(IsMobile) == "function" and not IsMobile(playerId) then
		st.zoomProbeAttachedId = 0
		st.zoomProbeLive       = false
		return false
	end

	local probeWin = FE.ZOOM_PROBE_WIN
	if not DoesWindowNameExist(probeWin) then
		pcall(CreateWindowFromTemplate, probeWin, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(probeWin) then
			WindowSetDimensions(probeWin, 2, 2)
			WindowSetAlpha(probeWin, 0.0)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, probeWin, false) end
		end
		st.zoomProbeAttachedId = 0
	end
	if not DoesWindowNameExist(probeWin) then
		return false
	end

	if forceReattach or st.zoomProbeAttachedId ~= playerId then
		local prevId = st.zoomProbeAttachedId or 0
		if DetachWindowFromWorldObject then
			if prevId ~= 0 and prevId ~= playerId then
				pcall(DetachWindowFromWorldObject, prevId, probeWin)
			end
			pcall(DetachWindowFromWorldObject, playerId, probeWin)
		end
		WindowSetAlpha(probeWin, 0.0)
		WindowSetShowing(probeWin, true)
		if WindowSetOffsetFromParent then
			pcall(WindowSetOffsetFromParent, probeWin, 0, 0)
		end
		if AttachWindowToWorldObject then
			pcall(AttachWindowToWorldObject, playerId, probeWin)
		end
		st.zoomProbeAttachedId = playerId
		st.zoomProbeFailTicks  = 0
		st.zoomProbeAwaiting   = false
		st.probeSteadyTicks    = 0
	end
	return true
end

function FE.DetachZoomProbe()
	local st = FE.State
	local prevId = st.zoomProbeAttachedId or 0
	local probeWin = FE.ZOOM_PROBE_WIN
	if prevId ~= 0 and DetachWindowFromWorldObject and DoesWindowNameExist(probeWin) then
		pcall(DetachWindowFromWorldObject, prevId, probeWin)
	end
	if DoesWindowNameExist(probeWin) and WindowGetShowing(probeWin) then
		WindowSetShowing(probeWin, false)
	end
	st.zoomProbeAttachedId = 0
	st.zoomProbeLive       = false
	st.zoomProbeAwaiting   = false
end

function FE.PulseZoomProbeHeartbeat()
	-- No-op: never reset probeWin offset to (0,0) while attached to player world object
end

function FE.GetActiveViewportCenterPhys()
	local scrW    = math.max(640, (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920)
	local scrH    = math.max(480, (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080)
	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	if uiScale <= 0 then uiScale = 1.0 end

	local vpEnabled = not (SystemData and SystemData.Settings and SystemData.Settings.Resolution and SystemData.Settings.Resolution.viewportEnabled == false)
	if vpEnabled and DoesWindowNameExist("ResizeWindow") and WindowGetScreenPosition and WindowGetDimensions then
		local srcWin = (WindowUtils and WindowUtils.resizeWindow == "ResizeWindow" and DoesWindowNameExist("ResizingWindowFrame"))
			and "ResizingWindowFrame"
			or  "ResizeWindow"
		local okP, rwX, rwY = pcall(WindowGetScreenPosition, srcWin)
		local okD, rwW, rwH = pcall(WindowGetDimensions, srcWin)
		local rwScale = (WindowGetScale and tonumber(WindowGetScale("ResizeWindow"))) or uiScale
		if rwScale <= 0 then rwScale = uiScale end
		if okP and okD and rwW and rwW > 0 and rwH and rwH > 0 then
			local physW = rwW * rwScale
			local physH = rwH * rwScale
			return (rwX or 0) + physW * 0.5, (rwY or 0) + physH * 0.5, physW, physH, rwScale, scrW, scrH
		end
	end

	return scrW * 0.5, scrH * 0.5, scrW, scrH, uiScale, scrW, scrH
end

function FE.ReadAttachedProbeScreenPos(probeWin, fallbackScale)
	if not probeWin or not DoesWindowNameExist(probeWin) or not WindowGetScreenPosition then
		return nil, nil
	end
	local okP, pX, pY = pcall(WindowGetScreenPosition, probeWin)
	if not okP or not pX or not pY or (math.abs(pX) < 0.5 and math.abs(pY) < 0.5) then
		return nil, nil
	end
	local pW, pH = 2, 2
	if WindowGetDimensions then
		local okD, w, h = pcall(WindowGetDimensions, probeWin)
		if okD and w and h then pW, pH = w, h end
	end
	local pScale = (WindowGetScale and tonumber(WindowGetScale(probeWin))) or fallbackScale or 1.0
	if pScale <= 0 then pScale = 1.0 end
	local outX = pX + (pW * 0.5) * pScale
	local outY = pY + (pH + 10.0) * pScale
	return outX, outY
end

function FE.UpdateCameraAndTileMetrics(dt)
	local S  = FE.Settings
	local st = FE.State

	-- 1. Detect player walking/teleport steps and lock zoom during camera interpolation
	if WindowData and WindowData.PlayerLocation then
		local px = tonumber(WindowData.PlayerLocation.x)
		local py = tonumber(WindowData.PlayerLocation.y)
		local pz = tonumber(WindowData.PlayerLocation.z)
		local pf = tonumber(WindowData.PlayerLocation.facet)
		if px and py then
			if st.lastPlayerLocX and st.lastPlayerLocY then
				local jumpDist = math.max(math.abs(px - st.lastPlayerLocX), math.abs(py - st.lastPlayerLocY))
				if jumpDist >= 6 or (pf and st.lastPlayerFacet and pf ~= st.lastPlayerFacet) then
					st.moveLockUntilTime   = st.clock + 1.0
					st.lastTeleportTime    = st.clock
					st.zoomProbeAttachedId = 0
					FE.LockZoomForAnimation(1.2, true)
					if not st.spmIsPreview then
						st.spmActive = false
					end
					st.wwaActive = false
					if CharacterAbilities then
						CharacterAbilities.ActiveArmedIndex = 0
						CharacterAbilities.ManaBefore       = 0
					end
					if Interface then
						Interface.LastSpecialMove = 0
					end
				elseif jumpDist >= 1 or (pz and st.lastPlayerLocZ and pz ~= st.lastPlayerLocZ) then
					st.moveLockUntilTime = st.clock + 0.42
				end
			end
			st.lastPlayerLocX  = px
			st.lastPlayerLocY  = py
			st.lastPlayerLocZ  = pz
			st.lastPlayerFacet = pf
		end
	end

	-- 1B. BUG-044 Layer 2: Detect spell target cursor release (true -> false) within 6s of spell cast
	local curTargetCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
	if st.prevCursorTarget and not curTargetCursor then
		local nowT = st.clock or 0.0
		if (nowT - (st.lastSpellRequestTime or -999.0)) <= 6.0 or (nowT - (st.lastSpellActiveAt or -999.0)) <= 6.0 then
			FE.LockZoomForAnimation(1.0, true)
		end
	end
	st.prevCursorTarget = curTargetCursor

	-- 2. Detect mount profile & handle mount/dismount transition lock (BUG-044: unified baseline transfer)
	local mounted, profileKey, profileName, calibConst = FE.GetMountProfile()
	st.mountProfileKey  = profileKey
	st.mountProfileName = profileName
	st.mountCalibConst  = calibConst

	if st.lastProbeMounted ~= nil and st.lastProbeMounted ~= mounted then
		st.lastProbeMounted = mounted
		FE.LockZoomForAnimation(1.0, true)
	else
		st.lastProbeMounted = mounted
	end

	local centerPhysX, centerPhysY, vpPhysW, vpPhysH, rwScale, scrW, scrH = FE.GetActiveViewportCenterPhys()
	local camZoom = tonumber(S.manualCameraZoom) or FE.CAMERA_ZOOM_DEF

	if S.autoZoomSync ~= false and SelfHead and SelfHead.IsValid and SelfHead.IsValid() then
		-- SelfHeadTracker: pure zoom scale S = scrH / CameraZoom (High-Water-Mark immune).
		local shZoom = (SelfHead.GetCameraZoom and SelfHead.GetCameraZoom()) or nil
		if shZoom and shZoom >= FE.CAMERA_ZOOM_MIN and shZoom <= FE.CAMERA_ZOOM_MAX then
			camZoom = Clamp(shZoom, FE.CAMERA_ZOOM_MIN, FE.CAMERA_ZOOM_MAX)
			st.zoomCalibratedOnce = true
			st.zoomProbeLive      = true
			st.lastStableProbeRatio = FE.CAMERA_ZOOM_DEF / camZoom
		else
			camZoom = st.cameraZoom or camZoom
		end
		if (st.zoomProbeAttachedId or 0) ~= 0 then
			FE.DetachZoomProbe()
			st.zoomProbeLive = true
		end
	elseif S.autoZoomSync ~= false then
		if FE.IsZoomLockedByAction() then
			camZoom = st.cameraZoom or camZoom
		elseif FE.EnsureZoomProbeAttached(false) then
			local outX, outY = FE.ReadAttachedProbeScreenPos(FE.ZOOM_PROBE_WIN, rwScale)
			if not outX or not outY then
				if not st.zoomProbeAwaiting then
					st.zoomProbeFailTicks = (st.zoomProbeFailTicks or 0) + 1
					if st.zoomProbeFailTicks >= 2 then
						FE.EnsureZoomProbeAttached(true)
						outX, outY = FE.ReadAttachedProbeScreenPos(FE.ZOOM_PROBE_WIN, rwScale)
					end
				end
			end

			if outX and outY then
				st.zoomProbeFailTicks = 0
				st.zoomProbeAwaiting  = false
				st.zoomProbeLive      = true

				local dx = (outX - centerPhysX) / rwScale
				local dy = (centerPhysY - outY) / rwScale
				local deltaPhysY = centerPhysY - outY

				if deltaPhysY >= (scrH * 0.012) and deltaPhysY <= (scrH * 0.36) and math.abs(dx) <= 28 then
					local ratioPhys = deltaPhysY / math.max(480, scrH)
					local curZoom   = st.cameraZoom or camZoom
					local effK      = st.activeCalibK or calibConst
					local solvedZoom = Clamp(effK / math.max(0.01, ratioPhys), FE.CAMERA_ZOOM_MIN, FE.CAMERA_ZOOM_MAX)

					local dDx = (st.prevProbeDx ~= nil) and math.abs(dx - st.prevProbeDx) or 0.0
					local dDy = (st.prevProbeDy ~= nil) and math.abs(dy - st.prevProbeDy) or 0.0
					local prevDy = st.prevProbeDy
					st.prevProbeDx = dx
					st.prevProbeDy = dy

					if st.needBaselineXfer then
						-- BUG-044 Layer 1: Dynamic High-Water Mark baseline transfer (0.00px jump!)
						if dDx <= 0.25 and dDy <= 0.25 then
							st.probeSteadyTicks = (st.probeSteadyTicks or 0) + 1
							if st.probeSteadyTicks >= 3 then
								st.activeCalibK     = Clamp(curZoom * ratioPhys, 0.35, 2.50)
								st.baselineProbeDx  = dx
								st.baselineProbeDy  = dy
								st.needBaselineXfer = false
								st.probeSteadyTicks = 0
								st.zoomDirTicks     = 0
								st.zoomDirSign      = 0
							end
						else
							st.probeSteadyTicks = 0
						end
						camZoom = curZoom
					elseif not st.zoomCalibratedOnce then
						-- Initial baseline calibration (2 steady ticks)
						if dDx <= 0.25 and dDy <= 0.25 then
							st.probeSteadyTicks = (st.probeSteadyTicks or 0) + 1
							if st.probeSteadyTicks >= 2 then
								camZoom               = solvedZoom
								st.zoomCalibratedOnce = true
								st.baselineProbeDx    = dx
								st.baselineProbeDy    = dy
								st.probeSteadyTicks   = 0
								st.lastStableProbeRatio = FE.CAMERA_ZOOM_DEF / camZoom
							else
								camZoom = curZoom
							end
						else
							st.probeSteadyTicks = 0
							camZoom = curZoom
						end
					else
						-- BUG-044 Layer 3: Zoom input & 3D world hover gate
						local canWheelZoom, hasKeyZoom = FE.GetZoomInputState()
						local allowZoomChange = true
						if not canWheelZoom and not hasKeyZoom then
							-- Rule A: Freeze completely when no zoom input is bound
							allowZoomChange = false
						elseif canWheelZoom and not hasKeyZoom and not FE.IsMouseOverWorldForZoom() then
							-- Rule B: Block probe fluctuations while hovering UI windows
							allowZoomChange = false
						end

						if not allowZoomChange then
							st.probeSteadyTicks = 0
							st.zoomDirTicks     = 0
							st.zoomDirSign      = 0
							camZoom = curZoom
						else
							-- Smooth zoom tracking without cumDx deadlock:
							-- 1. Stationary plateau (3+ steady ticks = 0.15s) -> always accepts real zoom & refreshes baselineProbeDx
							-- 2. Live multi-frame zoom interpolation (2+ same-sign ticks, allows small proportional X scale shift)
							if dDx <= 0.25 and dDy <= 0.25 then
								st.probeSteadyTicks = (st.probeSteadyTicks or 0) + 1
								st.zoomDirTicks     = 0
								st.zoomDirSign      = 0
								if st.probeSteadyTicks >= 3 then
									st.baselineProbeDx = dx
									st.baselineProbeDy = dy
									if math.abs(solvedZoom - curZoom) >= 0.16 then
										camZoom = solvedZoom
										st.lastStableProbeRatio = FE.CAMERA_ZOOM_DEF / camZoom
									else
										camZoom = curZoom
									end
								else
									camZoom = curZoom
								end
							elseif prevDy ~= nil and dDx <= 1.40 and dDy >= 0.25 then
								-- Smooth multi-frame same-sign zoom interpolation (2+ consecutive ticks)
								local sign = (dy > prevDy) and 1 or -1
								if sign == st.zoomDirSign then
									st.zoomDirTicks = (st.zoomDirTicks or 0) + 1
								else
									st.zoomDirSign  = sign
									st.zoomDirTicks = 1
								end
								st.probeSteadyTicks = 0
								if st.zoomDirTicks >= 2 and math.abs(solvedZoom - curZoom) >= 0.16 then
									camZoom = solvedZoom
									st.baselineProbeDx = dx
									st.baselineProbeDy = dy
									st.lastStableProbeRatio = FE.CAMERA_ZOOM_DEF / camZoom
								else
									camZoom = curZoom
								end
							else
								st.probeSteadyTicks = 0
								st.zoomDirTicks     = 0
								st.zoomDirSign      = 0
								camZoom = curZoom
							end
						end
					end
				else
					camZoom = st.cameraZoom or camZoom
				end
			else
				st.zoomProbeLive = false
				camZoom = st.cameraZoom or camZoom
			end
			FE.PulseZoomProbeHeartbeat()
		end
	else
		st.zoomProbeLive = false
	end

	local tileScaleMult   = (tonumber(S.tileScalePct) or 100) / 100.0
	local rawTileHalfPhys = (math.max(480, scrH) / (FE.TWO_SQRT2 * camZoom)) * tileScaleMult
	local rawTileHalfUI   = Clamp(rawTileHalfPhys / math.max(0.4, rwScale), 10.0, 68.0)

	st.cameraZoom     = camZoom
	st.cameraZoomPct  = math.floor((FE.CAMERA_ZOOM_DEF / camZoom) * 100 + 0.5)
	st.tileHalfUI     = rawTileHalfUI
	st.tileFullUIPx   = rawTileHalfUI * 2.0
	st.tileFullPhysPx = rawTileHalfPhys * 2.0

	FE.SyncViewportGuideBridge()
	return rawTileHalfUI
end

function FE.RecalibrateCameraBaseline()
	local S  = FE.Settings
	local st = FE.State
	if SelfHead and SelfHead.Recalibrate and SelfHead.IsValid and SelfHead.IsValid() then
		SelfHead.Recalibrate()
		FE.UpdateCameraAndTileMetrics(0.05)
		FE.RefreshStudioUI()
		return
	end
	st.activeCalibK        = nil
	st.needBaselineXfer    = false
	st.zoomCalibratedOnce  = false
	st.baselineProbeDx     = nil
	st.baselineProbeDy     = nil
	st.probeSteadyTicks    = 0
	st.zoomDirTicks        = 0
	st.zoomDirSign         = 0
	st.zoomProbeAttachedId = 0
	FE.EnsureZoomProbeAttached(true)
	local centerPhysX, centerPhysY, _, _, rwScale, _, scrH = FE.GetActiveViewportCenterPhys()
	local outX, outY = FE.ReadAttachedProbeScreenPos(FE.ZOOM_PROBE_WIN, rwScale)
	if outX and outY then
		local deltaPhysY = centerPhysY - outY
		if deltaPhysY >= (scrH * 0.012) and deltaPhysY <= (scrH * 0.36) then
			local ratioPhys = deltaPhysY / math.max(480, scrH)
			local refZoom   = tonumber(S.manualCameraZoom) or FE.CAMERA_ZOOM_DEF
			local newConst  = Clamp(refZoom * ratioPhys, 0.45, 1.95)
			local mounted   = FE.GetMountProfile()
			if mounted then
				S.calibConstMounted = newConst
			else
				S.calibConstUnmounted = Clamp(newConst, 0.82, 1.12)
			end
			FE.SaveSettings()
		end
	end
	FE.UpdateCameraAndTileMetrics(0.05)
	FE.RefreshStudioUI()
end
CAM.Recalibrate                      = FE.RecalibrateCameraBaseline
FE.CalibrateCurrentZoomAsReference   = FE.RecalibrateCameraBaseline
CAM.CalibrateCurrentZoomAsReference  = FE.RecalibrateCameraBaseline

-- Shared Coordinate Helpers for Field Effects & TreasureHuntNavi Ground Markers
function FE.GetFootAnchorOffset()
	local S  = FE.Settings
	local th = FE.State.tileHalfUI or 22.0
	local ox = S.centerOffsetX or 0
	local oy = math.floor((S.centerOffsetY or 0) + (S.areaYOffset or 0) + th + 0.5)
	return ox, oy
end
CAM.GetFootAnchorOffset = FE.GetFootAnchorOffset

function FE.GetDomeAnchorOffset()
	local S  = FE.Settings
	local th = FE.State.tileHalfUI or 22.0
	local mountShift = (SelfHead and SelfHead.GetMountCenterShiftUI and SelfHead.GetMountCenterShiftUI()) or 0
	local ox = S.centerOffsetX or 0
	local oy = math.floor((S.centerOffsetY or 0) + (S.domeYOffset or 0) + (th * 0.18) + mountShift + 0.5)
	return ox, oy
end
CAM.GetDomeAnchorOffset = FE.GetDomeAnchorOffset

function FE.GetWWAAnchorOffset()
	local S  = FE.Settings
	local th = FE.State.tileHalfUI or 22.0
	local mountShift = (SelfHead and SelfHead.GetMountCenterShiftUI and SelfHead.GetMountCenterShiftUI()) or 0
	local ox = S.centerOffsetX or 0
	local oy = math.floor((S.centerOffsetY or 0) + (S.areaYOffset or 0) - (th * 0.90) + mountShift + 0.5)
	return ox, oy
end
CAM.GetWWAAnchorOffset = FE.GetWWAAnchorOffset

function FE.GetHeadCenterUICoords(offsetY)
	if SelfHead and SelfHead.IsValid and SelfHead.IsValid() and SelfHead.GetAnchorUI then
		return SelfHead.GetAnchorUI("head", 0, offsetY or 0)
	end
	local fx, fy, th, uiScale = FE.GetFootCenterUICoords()
	return fx, fy - (th * 2.2) + ((tonumber(offsetY) or 0) / math.max(0.1, uiScale)), uiScale, th
end
CAM.GetHeadCenterUICoords = FE.GetHeadCenterUICoords

function FE.GetFootCenterUICoords()
	local centerPhysX, centerPhysY, _, _, rwScale = FE.GetActiveViewportCenterPhys()
	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or rwScale or 1.0
	if uiScale <= 0 then uiScale = 1.0 end
	local th   = FE.State.tileHalfUI or 22.0
	local S    = FE.Settings
	local footX = (centerPhysX / uiScale) + (S.centerOffsetX or 0)
	local footY = (centerPhysY / uiScale) + (S.centerOffsetY or 0) + th
	return footX, footY, th, uiScale
end
CAM.GetFootCenterUICoords = FE.GetFootCenterUICoords

function CAM.GetTileHalfUI()
	return FE.State.tileHalfUI or 22.0
end

function CAM.WorldDeltaToScreenOffset(dx, dy)
	local th = FE.State.tileHalfUI or 22.0
	return (dx - dy) * th, (dx + dy) * th
end

-- BUG-012: Exact isometric inverse of uiX = centerX + (dx - dy) * h, uiY = centerY + (dx + dy) * h
function CAM.ScreenPhysToWorldTile(physX, physY, px, py)
	local centerX, centerY, h, uiScale = FE.GetFootCenterUICoords()
	if not centerX or not centerY or not h or h <= 2 then
		return px, py, 0, 0
	end
	if not uiScale or uiScale <= 0 then uiScale = 1.0 end
	local mx = (tonumber(physX) or 0) / uiScale
	local my = (tonumber(physY) or 0) / uiScale
	local sx = mx - centerX
	local sy = my - centerY
	local dx = math.floor((sx + sy) / (2.0 * h) + 0.5)
	local dy = math.floor((sy - sx) / (2.0 * h) + 0.5)
	local maxR = FE.DH_MAX_CLICK_RANGE or 16
	if dx > maxR then dx = maxR elseif dx < -maxR then dx = -maxR end
	if dy > maxR then dy = maxR elseif dy < -maxR then dy = -maxR end
	return (tonumber(px) or 0) + dx, (tonumber(py) or 0) + dy, dx, dy
end

-- Target Screen Offset Resolver (keeps Single-Target SPM Flash at player body height!)
function FE.EnsureTargetProbeAttached(targetId)
	local st       = FE.State
	local probeWin = FE.TARGET_PROBE_WIN
	if not DoesWindowNameExist(probeWin) then
		pcall(CreateWindowFromTemplate, probeWin, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(probeWin) then
			WindowSetDimensions(probeWin, 2, 2)
			WindowSetAlpha(probeWin, 0.0)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, probeWin, false) end
		end
		st.targetProbeAttachedId = 0
	end
	if not DoesWindowNameExist(probeWin) then return false end

	local tid = tonumber(targetId) or 0
	if tid <= 0 then return false end
	if type(IsMobile) == "function" and not IsMobile(tid) then return false end

	if st.targetProbeAttachedId ~= tid then
		if st.targetProbeAttachedId ~= 0 and DetachWindowFromWorldObject then
			pcall(DetachWindowFromWorldObject, st.targetProbeAttachedId, probeWin)
		end
		WindowSetAlpha(probeWin, 0.0)
		WindowSetShowing(probeWin, true)
		-- BUG-223: Hard-reset probe anchor to (0,0) before re-attaching so stale coordinates of previous target can NEVER be misread on the same frame!
		WindowClearAnchors(probeWin)
		WindowAddAnchor(probeWin, "topleft", "Root", "topleft", 0, 0)
		if WindowSetOffsetFromParent then
			pcall(WindowSetOffsetFromParent, probeWin, 0, 0)
		end
		if AttachWindowToWorldObject then
			pcall(AttachWindowToWorldObject, tid, probeWin)
		end
		st.targetProbeAttachedId = tid
		st.targetProbeAttachedAt = st.clock or 0.0
	end
	return true
end

function FE.ResolveTargetOffsetUI(targetId, tileHalfUI, isPreview)
	local S    = FE.Settings
	local st   = FE.State
	local thUI = tileHalfUI or st.tileHalfUI or 22.0
	local ox0  = S.centerOffsetX or 0
	local oy0  = S.centerOffsetY or 0
	local playerHeightOffY = math.floor(oy0 + (S.areaYOffset or 0) - (thUI * 0.55) + 0.5)

	local tid      = tonumber(targetId) or 0
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if isPreview or tid <= 0 or tid == playerId then
		return ox0, playerHeightOffY
	end

	local centerPhysX, _, _, _, uiScale = FE.GetActiveViewportCenterPhys()
	local headPhysX = nil

	-- 1. Dedicated Target Probe Window
	FE.EnsureTargetProbeAttached(tid)
	if st.targetProbeAttachedId == tid then
		headPhysX = FE.ReadAttachedProbeScreenPos(FE.TARGET_PROBE_WIN, uiScale)
	end

	-- 2. OverheadTextWindow_<tid> fallback
	if not headPhysX then
		local ohWin = "OverheadTextWindow_" .. tostring(tid)
		if DoesWindowNameExist(ohWin) then
			headPhysX = FE.ReadAttachedProbeScreenPos(ohWin, uiScale)
		end
	end

	-- 3. DamageWindow fallback
	if not headPhysX and DamageWindow and type(DamageWindow.AttachedId) == "table" then
		for idx, attachedMob in pairs(DamageWindow.AttachedId) do
			if tonumber(attachedMob) == tid then
				headPhysX = FE.ReadAttachedProbeScreenPos("DamageWindow" .. tostring(idx), uiScale)
				if headPhysX then break end
			end
		end
	end

	if headPhysX then
		local offX = math.floor(((headPhysX - centerPhysX) / math.max(0.4, uiScale)) + 0.5)
		if math.abs(offX) <= 920 then
			-- BUG-578 (ML-15): Bound targetOffX/Y caches by pruning off-screen mobile IDs
			if st.targetOffX[tid] == nil then
				st._targetOffCount = (st._targetOffCount or 0) + 1
				if st._targetOffCount > 128 then
					local kept = 0
					for oid, _ in pairs(st.targetOffX) do
						if oid ~= tid and (not IsMobile or not IsMobile(oid)) then
							st.targetOffX[oid] = nil
							if st.targetOffY then st.targetOffY[oid] = nil end
						else
							kept = kept + 1
						end
					end
					if kept > 128 then
						st.targetOffX = {}
						st.targetOffY = {}
						kept = 0
					end
					st._targetOffCount = kept + 1
				end
			end
			st.targetOffX[tid]        = offX
			st.lastValidTargetOffX    = offX
			st.lastValidTargetOffY    = playerHeightOffY
			st.lastValidTargetOffTime = st.clock or 0.0
			return offX, playerHeightOffY
		end
	end

	if st.targetOffX[tid] ~= nil then
		return st.targetOffX[tid], playerHeightOffY
	end
	if st.lastValidTargetOffX ~= nil and ((st.clock or 0.0) - (st.lastValidTargetOffTime or -999.0)) <= 3.0 then
		return st.lastValidTargetOffX, playerHeightOffY
	end
	return ox0, playerHeightOffY
end

----------------------------------------------------------------
-- 5. Texture Resolution & Pooled Overlay Window Allocation
----------------------------------------------------------------
local function GetSafeIconTexture(iconId)
	if not GetIconData then return nil end
	local ok, tex = pcall(GetIconData, iconId)
	if ok and type(tex) == "string" and tex ~= "" then
		return tex
	end
	return nil
end

function FE.ResolveTextures()
	local st = FE.State
	st.texRing       = st.texRing       or GetSafeIconTexture(FE.ICON_RING_BASE)    or "artemis_white_fill"
	st.texDiamond    = st.texDiamond    or GetSafeIconTexture(FE.ICON_VP_DIAMOND)   or st.texRing
	st.texEvasion    = st.texEvasion    or GetSafeIconTexture(FE.ICON_EVASION_DOME) or st.texRing
	st.texWWAOuter   = st.texWWAOuter   or GetSafeIconTexture(FE.ICON_WWA_OUTER)    or st.texRing
	st.texWWACore    = st.texWWACore    or GetSafeIconTexture(FE.ICON_WWA_CORE)     or st.texRing
	st.texAreaOuter  = st.texAreaOuter  or GetSafeIconTexture(FE.ICON_AREA_OUTER)   or st.texRing
	st.texAreaCore   = st.texAreaCore   or GetSafeIconTexture(FE.ICON_AREA_CORE)    or st.texRing
	st.texSpmOuter   = st.texSpmOuter   or GetSafeIconTexture(FE.ICON_SPM_OUTER)    or st.texRing
	st.texSpmCore    = st.texSpmCore    or GetSafeIconTexture(FE.ICON_SPM_CORE)     or st.texRing
	st.texEarthquake = st.texEarthquake or GetSafeIconTexture(FE.ICON_EARTHQUAKE)   or st.texWWAOuter
	st.texWither       = st.texWither       or GetSafeIconTexture(FE.ICON_WITHER)          or st.texAreaOuter
	st.texMagicAura    = st.texMagicAura    or GetSafeIconTexture(FE.ICON_MAGIC_AURA)      or st.texEvasion
	st.texDhChestHalo  = st.texDhChestHalo  or GetSafeIconTexture(FE.ICON_DH_CHEST_HALO)   or st.texRing
	st.texDhChestStars = st.texDhChestStars or GetSafeIconTexture(FE.ICON_DH_CHEST_STARS)  or st.texRing
end

local function CreatePooledOverlayHost(winName, anchorTarget, offX, offY, w, h, hasRing, hasOuter, hasCore, hasLabel)
	if DoesWindowNameExist(winName) then return end
	pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
	if not DoesWindowNameExist(winName) then return end

	WindowSetDimensions(winName, w, h)
	WindowClearAnchors(winName)
	local relTo = (anchorTarget and DoesWindowNameExist(anchorTarget)) and anchorTarget or "Root"
	WindowAddAnchor(winName, "center", relTo, "center", offX or 0, offY or 0)
	if WindowSetHandleInput then
		pcall(WindowSetHandleInput, winName, false)
	end

	if hasRing then
		local rName = winName .. "Ring"
		pcall(CreateWindowFromTemplate, rName, "ArtemisFieldSpriteTemplate", winName)
		if DoesWindowNameExist(rName) then
			WindowClearAnchors(rName)
			WindowAddAnchor(rName, "center", winName, "center", 0, 0)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, rName, false) end
		end
	end

	if hasOuter then
		local oName = winName .. "Outer"
		pcall(CreateWindowFromTemplate, oName, "ArtemisFieldSpriteTemplate", winName)
		if DoesWindowNameExist(oName) then
			WindowClearAnchors(oName)
			WindowAddAnchor(oName, "center", winName, "center", 0, 0)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, oName, false) end
		end
	end

	if hasCore then
		local cName = winName .. "Core"
		pcall(CreateWindowFromTemplate, cName, "ArtemisFieldSpriteTemplate", winName)
		if DoesWindowNameExist(cName) then
			WindowClearAnchors(cName)
			WindowAddAnchor(cName, "center", winName, "center", 0, 0)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, cName, false) end
		end
	end

	if hasLabel then
		local lName = winName .. "Label"
		pcall(CreateWindowFromTemplate, lName, "ArtemisFieldLabelTemplate", winName)
		if DoesWindowNameExist(lName) then
			WindowSetDimensions(lName, 420, 24)
			WindowClearAnchors(lName)
			WindowAddAnchor(lName, "center", winName, "center", 0, 56)
			WindowSetScale(lName, 0.80)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, lName, false) end
		end
	end

	WindowSetShowing(winName, false)
end

function FE.EnsureOverlaysAllocated()
	if FE.State.overlaysCreated and DoesWindowNameExist(FE.SHIELD_WIN) and DoesWindowNameExist(FE.CALIB_WIN) then
		return
	end
	FE.ResolveTextures()

	-- 0. Calibration Grid Overlay (1-Tile Foot Diamond + 3-Tile Range Diamond)
	CreatePooledOverlayHost(FE.CALIB_WIN,  "ResizeWindow", 0, 22,  960, 960, true, true, false, true)
	-- 1. Shield Dome Overlay (Evasion / Confidence / Counter / Attune / Feint)
	CreatePooledOverlayHost(FE.SHIELD_WIN, "ResizeWindow", 0, 4,   640, 640, true, true, true, true)
	-- 2. Status & Armed Ring Overlay (SPM Armed / AFK Aura / Vendor Search Ready & Maint)
	CreatePooledOverlayHost(FE.STATUS_WIN, "ResizeWindow", 0, 22,  480, 480, true, true, false, true)
	-- 3. WWA Circular Slash Overlay (Shoulder height y = -20)
	CreatePooledOverlayHost(FE.WWA_WIN,    "ResizeWindow", 0, -20, 720, 720, false, true, true, true)
	-- 4. AoE / Earthquake / Wither Overlay (Feet center y = +22)
	CreatePooledOverlayHost(FE.AOE_WIN,    "ResizeWindow", 0, 22,  1080, 1080, true, true, true, true)
	-- 5. Target-Attached SPM Impact Flash Overlay
	CreatePooledOverlayHost(FE.TARGET_WIN, "ResizeWindow", 0, -12, 680, 680, false, true, true, true)

	FE.State.overlaysCreated = true
end

----------------------------------------------------------------
-- 6. Sprite Sheet Frame Helper (4x4 of 256x256 in 1024x1024)
--    Uses DynamicImageSetTextureDimensions(256, 256) + Scale(1.0)
--    so UOSA 0x008f89c3 stretches 1 cell cleanly without 2x2 UV tiling!
----------------------------------------------------------------
local function ApplySpriteSheetFrame(imgWin, texName, frameIdx, pixelSize, r, g, b, alpha, parentWin, heightPx)
	if not DoesWindowNameExist(imgWin) then return end
	if not texName or texName == "" then return end

	local evenW = math.max(44, math.floor((tonumber(pixelSize) or 180) * 0.5 + 0.5) * 2)
	local evenH = heightPx and math.max(32, math.floor((tonumber(heightPx) or evenW) * 0.5 + 0.5) * 2) or evenW
	local f = math.max(0, math.min(15, math.floor(tonumber(frameIdx) or 0)))
	local col = f % 4
	local row = math.floor(f / 4)
	local u = col * 256
	local v = row * 256

	WindowSetDimensions(imgWin, evenW, evenH)
	if parentWin and DoesWindowNameExist(parentWin) then
		WindowClearAnchors(imgWin)
		WindowAddAnchor(imgWin, "center", parentWin, "center", 0, 0)
	end
	DynamicImageSetTexture(imgWin, texName, u, v)
	if DynamicImageSetTextureDimensions then
		DynamicImageSetTextureDimensions(imgWin, 256, 256)
	end
	DynamicImageSetTextureScale(imgWin, 1.0)
	WindowSetTintColor(imgWin, Clamp(r, 0, 255), Clamp(g, 0, 255), Clamp(b, 0, 255))
	WindowSetAlpha(imgWin, Clamp(alpha, 0.0, 1.0))
	WindowSetShowing(imgWin, true)
end

local function ApplyRingSprite(imgWin, texName, pixelSize, r, g, b, alpha, parentWin)
	if not DoesWindowNameExist(imgWin) then return end
	texName = texName or FE.State.texRing
	if not texName or texName == "" then return end

	local evenSize = math.max(32, math.floor((tonumber(pixelSize) or 120) * 0.5 + 0.5) * 2)

	WindowSetDimensions(imgWin, evenSize, evenSize)
	if parentWin and DoesWindowNameExist(parentWin) then
		WindowClearAnchors(imgWin)
		WindowAddAnchor(imgWin, "center", parentWin, "center", 0, 0)
	end
	DynamicImageSetTexture(imgWin, texName, 0, 0)
	if DynamicImageSetTextureDimensions then
		DynamicImageSetTextureDimensions(imgWin, 256, 256)
	end
	DynamicImageSetTextureScale(imgWin, 1.0)
	WindowSetTintColor(imgWin, Clamp(r, 0, 255), Clamp(g, 0, 255), Clamp(b, 0, 255))
	WindowSetAlpha(imgWin, Clamp(alpha, 0.0, 1.0))
	WindowSetShowing(imgWin, true)
end

function FE.CalcTileDiameterPx(tiles)
	tiles = tonumber(tiles) or 1
	local halfUI = FE.State.tileHalfUI or 22.0
	local outerRadiusPx = (2.0 * tiles + 1.0) * halfUI
	return math.max(64, math.min(1024, math.floor((outerRadiusPx * 2.0) / FE.TEX_FILL_RATIO + 0.5)))
end

-- BUG-161: Official UO Earthquake radius = 1 + floor(Magery / 15) tiles (6..9)
function FE.GetEarthquakeRadiusTiles()
	local S = FE.Settings
	if S and tonumber(S.areaRadiusTiles) and tonumber(S.areaRadiusTiles) > 0 then
		return Clamp(math.floor(tonumber(S.areaRadiusTiles) + 0.5), 1, 12)
	end
	local magery = 90.0
	if SpellsInfo and SpellsInfo.GetSkillLevel then
		local ok, lv = pcall(SpellsInfo.GetSkillLevel, 32)
		if ok and tonumber(lv) and tonumber(lv) > 0 then
			magery = tonumber(lv)
		end
	end
	return Clamp(1 + math.floor(magery / 15.0), 6, 9)
end

-- BUG-228: Use true tile half-span (2.0 * tiles + 1.0) * halfUI and native DDS fill_x (0.89)
function FE.CalcEarthquakeDiameterPx(tiles)
	tiles = tonumber(tiles) or FE.GetEarthquakeRadiusTiles()
	local halfUI = FE.State.tileHalfUI or 22.0
	local outerRadiusPx = (2.0 * tiles + 1.0) * halfUI
	return math.max(160, math.min(1800, math.floor((outerRadiusPx * 2.0) / 0.89 + 0.5)))
end

function FE.CalcExactDiamondPx(halfSteps)
	local halfUI = FE.State.tileHalfUI or 22.0
	local spanPx = (tonumber(halfSteps) or 1.0) * halfUI * 2.0
	return math.max(36, math.min(960, math.floor(spanPx / FE.RING_DIAMOND_FILL + 0.5)))
end

function FE.ResolveElementDef(modeKey, fallbackKey)
	if modeKey and modeKey ~= "AUTO" and FE.ELEMENT_DEFS[modeKey] then
		return FE.ELEMENT_DEFS[modeKey]
	end
	local det = FE.State.detectedWeaponElem or fallbackKey or "FIRE"
	return FE.ELEMENT_DEFS[det] or FE.ELEMENT_DEFS.FIRE
end

----------------------------------------------------------------
-- 7. Trigger Functions (Shield / WWA / SPM Impact / AoE / Status / Calib)
----------------------------------------------------------------
function FE.TriggerCalibPreview(durationSec)
	FE.EnsureOverlaysAllocated()
	FE.UpdateCameraAndTileMetrics(0.05)
	FE.State.calibPreviewTimer = tonumber(durationSec) or 6.0
end

function FE.TriggerShield(kind, durationSec, isPreview)
	local S = FE.Settings
	local isEvasionKind = (kind == nil or kind == "EVASION")
	if not isPreview then
		if isEvasionKind then
			if S.evasionEnabled ~= true then return end
		else
			if not S.enabled then return end
		end
	end
	FE.EnsureOverlaysAllocated()
	FE.UpdateCameraAndTileMetrics(0.02)

	local st = FE.State
	st.shieldActive    = true
	st.shieldKind      = kind or "EVASION"
	st.shieldElapsed   = 0.0
	st.shieldRemainSec = tonumber(durationSec) or 8.0
	st.shieldIsPreview = (isPreview == true)
	st.shieldLastFrame = -1

	if st.shieldKind == "CONFIDENCE" then
		st.shieldThemeKey = "EMERALD"
	elseif st.shieldKind == "COUNTER" then
		st.shieldThemeKey = "GOLD"
	elseif st.shieldKind == "ATTUNE" then
		st.shieldThemeKey = "ARCANE"
	elseif st.shieldKind == "FEINT" then
		st.shieldThemeKey = "COSMIC"
	else
		st.shieldThemeKey = S.evasionTheme or "COSMIC"
		if FE.TriggerEvasionCastDome then
			FE.TriggerEvasionCastDome(isPreview)
		end
	end
end

function FE.DetectEquippedWeaponElement()
	local bestElem = "PHYSICAL"
	local bestPct  = -1
	local elemPriority = { FIRE = 5, COLD = 4, POISON = 3, ENERGY = 2, PHYSICAL = 1 }

	local weaponId = 0
	if WindowData and WindowData.PlayerEquipmentSlot then
		local rhSlot = (EquipmentData and EquipmentData.EQPOS_RIGHTHAND) or 4
		local lhSlot = (EquipmentData and EquipmentData.EQPOS_LEFTHAND) or 10
		local rh = WindowData.PlayerEquipmentSlot[rhSlot]
		local lh = WindowData.PlayerEquipmentSlot[lhSlot]
		if rh and tonumber(rh.objectId) and tonumber(rh.objectId) > 0 then
			weaponId = tonumber(rh.objectId)
		elseif lh and tonumber(lh.objectId) and tonumber(lh.objectId) > 0 then
			weaponId = tonumber(lh.objectId)
		end
	end

	if weaponId > 0 then
		local propsList = nil
		if ItemProperties and ItemProperties.GetObjectProperties then
			local okP, list = pcall(ItemProperties.GetObjectProperties, weaponId, nil, "FieldEffectManager.DetectWeapon")
			if okP and type(list) == "table" and #list > 0 then
				propsList = list
			end
		end
		if not propsList and WindowData and WindowData.ItemProperties and WindowData.ItemProperties[weaponId] then
			propsList = WindowData.ItemProperties[weaponId].PropertiesList
		end

		if type(propsList) == "table" then
			local function consider(elem, pct)
				pct = tonumber(pct) or 0
				if pct <= 0 then return end
				if pct > bestPct or (pct == bestPct and (elemPriority[elem] or 0) > (elemPriority[bestElem] or 0)) then
					bestPct  = pct
					bestElem = elem
				end
			end

			for i = 1, #propsList do
				local rawW = propsList[i]
				if rawW then
					local s = ""
					if Artemis and Artemis.S then
						s = Artemis.S(rawW) or ""
					elseif WStringToString then
						s = WStringToString(rawW) or ""
					else
						s = tostring(rawW)
					end
					local low = string.lower(s)
					local pct = tonumber(string.match(low, "(%d+)%%"))
					if pct and pct > 0 then
						if string.find(low, "fire damage", 1, true) or string.find(s, "炎ダメージ", 1, true) then
							consider("FIRE", pct)
						elseif string.find(low, "cold damage", 1, true) or string.find(s, "冷気ダメージ", 1, true) then
							consider("COLD", pct)
						elseif string.find(low, "poison damage", 1, true) or string.find(s, "毒ダメージ", 1, true) then
							consider("POISON", pct)
						elseif string.find(low, "energy damage", 1, true) or string.find(s, "エネルギーダメージ", 1, true) then
							consider("ENERGY", pct)
						elseif string.find(low, "physical damage", 1, true) or string.find(s, "物理ダメージ", 1, true) then
							consider("PHYSICAL", pct)
						end
					end
				end
			end
		end
	end

	FE.State.detectedWeaponElem = bestElem
	return bestElem
end

function FE.TriggerWWA(tiles, elemKey, isPreview)
	local S = FE.Settings
	if (not S.enabled or not S.wwaEnabled) and not isPreview then return end
	FE.EnsureOverlaysAllocated()
	FE.UpdateCameraAndTileMetrics(0.02)

	local autoElem = FE.DetectEquippedWeaponElement()
	local st = FE.State
	st.wwaActive    = true
	st.wwaElapsed   = 0.0
	st.wwaDuration  = Clamp(S.wwaDuration or 0.55, 0.35, 0.90)
	-- Always 1 tile around character (1 character radius, dynamically scaled with camera zoom)
	st.wwaTiles     = 1
	st.wwaElem      = elemKey or autoElem or "PHYSICAL"
	st.wwaLastFrame = -1
end

function FE.TriggerSPMImpact(abilityId, targetMobileId, isPreview)
	local S = FE.Settings
	if (not S.enabled or not S.spmImpactEnabled) and not isPreview then return end
	abilityId = tonumber(abilityId) or 7

	local prof = FE.SPM_PROFILES[abilityId] or FE.SPM_PROFILES[7]
	if prof.kind == "WWA" and not isPreview then
		FE.TriggerWWA(prof.tiles or 1, nil, false)
		return
	end

	if S.spmImpactScope == "MAJOR" and not isPreview then
		local majorSet = { [1] = true, [4] = true, [7] = true, [9] = true, [11] = true, [20] = true, [21] = true, [22] = true, [23] = true }
		if not majorSet[abilityId] then
			return
		end
	end

	FE.EnsureOverlaysAllocated()
	FE.UpdateCameraAndTileMetrics(0.02)
	local st = FE.State
	st.spmActive    = true
	st.spmElapsed   = 0.0
	st.spmDuration  = Clamp(S.spmImpactDuration or 0.52, 0.35, 0.90)
	st.spmAbilityId = abilityId
	st.spmIsPreview = (isPreview == true)
	st.spmLastFrame = -1
	st.spmLabel     = prof.jp or prof.name or "SPM!"

	local elemDef = FE.ResolveElementDef(S.spmImpactColorMode, st.detectedWeaponElem)
	if S.spmImpactColorMode ~= "AUTO" or not prof.outer then
		st.spmOuterCol = elemDef.outer
		st.spmCoreCol  = elemDef.core
	else
		st.spmOuterCol = prof.outer
		st.spmCoreCol  = prof.core or elemDef.core
	end

	local tid = tonumber(targetMobileId) or st.lastDamagedMobileId or 0
	if tid <= 0 and TargetWindow and tonumber(TargetWindow.TargetId) and tonumber(TargetWindow.TargetId) > 0 then
		tid = tonumber(TargetWindow.TargetId)
	end
	if isPreview then tid = 0 end
	st.spmTargetId = tid

	if prof.kind == "SHIELD" and S.subShieldEnabled then
		FE.TriggerShield("FEINT", 5.0, isPreview)
	end
end

function FE.TriggerAoE(tiles, elemKey, labelText, isEarthquake, isPreview)
	local S = FE.Settings
	local isEQ = (isEarthquake == true)
	if not isPreview then
		if isEQ then
			if not S.earthquakeEnabled then return end
		elseif not S.enabled then
			return
		end
	end
	FE.EnsureOverlaysAllocated()
	FE.UpdateCameraAndTileMetrics(0.02)

	local st = FE.State
	local isWither = (isEarthquake == "WITHER")
		or (not isEQ and string.find(string.lower(tostring(labelText or "")), "wither", 1, true) ~= nil)
	local resolvedTiles = isEQ and (tonumber(tiles) or FE.GetEarthquakeRadiusTiles())
		or ((tonumber(S.areaRadiusTiles) and S.areaRadiusTiles > 0) and S.areaRadiusTiles or (tonumber(tiles) or 3))
	st.aoeActive       = true
	st.aoeElapsed      = 0.0
	st.aoeDuration     = isEQ and 1.25 or Clamp(S.areaDuration or 0.58, 0.35, 1.00)
	st.aoeTiles        = resolvedTiles
	st.aoeElem         = elemKey or ((S.areaElementMode ~= "AUTO") and S.areaElementMode or st.detectedWeaponElem or "FIRE")
	st.aoeIsEarthquake = isEQ
	st.aoeIsWither     = isWither
	st.aoeLabel        = labelText or (isEQ and string.format("EARTHQUAKE (%dマス)", resolvedTiles) or (isWither and "WITHER (4マス)" or "AREA BURST"))
	st.aoeLastFrame    = -1

	local px = isEQ and FE.CalcEarthquakeDiameterPx(st.aoeTiles) or FE.CalcTileDiameterPx(st.aoeTiles)
	-- BUG-228: artemis_eq_shockwave.dds already has native 45-deg isometric ellipse (h/w=0.702); remove duplicate 0.72 squash!
	local eqH = px
	if isEQ and DoesWindowNameExist(FE.AOE_WIN) then
		local hostW = math.max(960, math.floor(px * 1.20 + 80))
		local hostH = math.max(960, math.floor(eqH * 1.25 + 120))
		WindowSetDimensions(FE.AOE_WIN, hostW, hostH)
	end
	local ringWin  = FE.AOE_WIN .. "Ring"
	local outerWin = FE.AOE_WIN .. "Outer"
	local coreWin  = FE.AOE_WIN .. "Core"
	local ed       = FE.ELEMENT_DEFS[st.aoeElem] or FE.ELEMENT_DEFS.PHYSICAL

	-- EQ Phase 3 (Quake Plan 2: Outer=Fissures/Rocks/GoldRing, Core=Rising Dust Cloud) & W-3
	if st.aoeIsEarthquake then
		if DoesWindowNameExist(ringWin) then
			WindowSetShowing(ringWin, false)
		end
		if DoesWindowNameExist(outerWin) then
			WindowSetDimensions(outerWin, px, eqH)
			WindowClearAnchors(outerWin)
			WindowAddAnchor(outerWin, "center", FE.AOE_WIN, "center", 0, 0)
		end
		if DoesWindowNameExist(coreWin) then
			WindowSetDimensions(coreWin, px, eqH)
			WindowClearAnchors(coreWin)
			WindowAddAnchor(coreWin, "center", FE.AOE_WIN, "center", 0, 0)
		end
	elseif st.aoeIsWither then
		if DoesWindowNameExist(ringWin) then
			WindowSetShowing(ringWin, false)
		end
		if DoesWindowNameExist(outerWin) then
			WindowSetDimensions(outerWin, px, px)
		end
		if DoesWindowNameExist(coreWin) then
			WindowSetShowing(coreWin, false)
		end
	else
		if DoesWindowNameExist(ringWin) then
			ApplyRingSprite(ringWin, st.texRing, px, ed.ring.r, ed.ring.g, ed.ring.b, S.areaAlpha * 0.85, FE.AOE_WIN)
		end
		if DoesWindowNameExist(outerWin) then
			WindowSetDimensions(outerWin, px, px)
		end
		if DoesWindowNameExist(coreWin) then
			local corePx = math.floor(px * 0.78 + 0.5)
			WindowSetDimensions(coreWin, corePx, corePx)
			WindowClearAnchors(coreWin)
			WindowAddAnchor(coreWin, "center", FE.AOE_WIN, "center", 0, 0)
		end
	end
end

function FE.TriggerStatusPreview(kind, durationSec)
	FE.EnsureOverlaysAllocated()
	FE.UpdateCameraAndTileMetrics(0.02)
	FE.State.statusPreviewKind  = kind or "AFK"
	FE.State.statusPreviewTimer = tonumber(durationSec) or 4.5
end
FE.PreviewStatusAura = FE.TriggerStatusPreview

----------------------------------------------------------------
-- 8. Center-Screen 2D Alert Bridge (CenterScreenText Compatibility)
----------------------------------------------------------------
CenterScreenText = CenterScreenText or {}
Artemis.CombatEffects = Artemis.CombatEffects or {}
local CE = Artemis.CombatEffects

function CE.IsGroupEnabled(groupKey)
	local S = FE.Settings or FE.DefaultSettings
	if not S.centerScreenMaster then
		return false
	end
	if groupKey == "status" then
		return S.centerScreenStatus == true
	elseif groupKey == "shatter" or groupKey == "corpse" or groupKey == "combat" then
		return S.centerScreenCombat == true
	end
	return S.centerScreenMaster == true
end

function CE.SetGroupEnabled(groupKey, enabledVal)
	local S = FE.Settings
	if not S then return end
	local b = (enabledVal == true)
	if groupKey == "status" then
		S.centerScreenStatus = b
	elseif groupKey == "shatter" or groupKey == "corpse" or groupKey == "combat" then
		S.centerScreenCombat = b
	else
		S.centerScreenStatus = b
		S.centerScreenCombat = b
	end
	S.centerScreenMaster = (S.centerScreenStatus == true) or (S.centerScreenCombat == true)
	if S.centerScreenMaster then
		S.enabled = true
	end
	FE.SaveSettings()
end

function CE.PreviewEffect(effectKey)
	local k = tostring(effectKey or ""):lower()
	if string.find(k, "shatter") or string.find(k, "splinter") then
		FE.TriggerCenterScreenAlert("splintering", true)
	elseif string.find(k, "corpse") then
		FE.TriggerCenterScreenAlert("corpseskin", true)
	else
		FE.TriggerCenterScreenAlert("lowhp", true)
	end
end

FE.CENTER_ALERT_DEFS = {
	disarmed    = { cat = "status", text = "⚠ DISARMED (武装解除！)",         r = 255, g = 95,  b = 95  },
	webbed      = { cat = "status", text = "⚠ WEBBED (蜘蛛の巣拘束！)",       r = 255, g = 185, b = 75  },
	stoned      = { cat = "status", text = "⚠ STONED (石化状態！)",           r = 255, g = 140, b = 85  },
	slowed      = { cat = "status", text = "⚠ SLOWED DOWN (移動速度低下)",    r = 255, g = 215, b = 85  },
	panic       = { cat = "status", text = "⚠ PANIC / FEAR (恐怖状態！)",     r = 235, g = 125, b = 255 },
	bloodoath   = { cat = "status", text = "☠ BLOOD OATH (ブラッドオース反射注意！)", r = 255, g = 65, b = 95 },
	lowhp       = { cat = "status", text = "⚠ LOW LIFE (HP低下警告！)",       r = 255, g = 75,  b = 75  },
	lowhppet    = { cat = "status", text = "⚠ LOW PET LIFE (ペットHP低下！)", r = 255, g = 145, b = 65  },
	splintering = { cat = "combat", text = "✦ SPLINTERING (破片残留発動！)",  r = 255, g = 195, b = 70  },
	corpseskin  = { cat = "combat", text = "✦ CORPSE SKIN (コープスキン検知)", r = 220, g = 145, b = 255 },
}

function FE.TriggerCenterScreenAlert(alertKey, isPreview)
	if CenterScreenText and CenterScreenText.ShowAlert then
		pcall(CenterScreenText.ShowAlert, alertKey, isPreview == true)
		return
	end
	local S = FE.Settings
	if not isPreview then
		if not S.enabled or not S.centerScreenMaster then return end
	end
	local def = FE.CENTER_ALERT_DEFS[tostring(alertKey or ""):lower()] or FE.CENTER_ALERT_DEFS.splintering
	if not isPreview then
		if def.cat == "status" and not S.centerScreenStatus then return end
		if def.cat == "combat" and not S.centerScreenCombat then return end
	end
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, W(def.text), 1153, true)
	end
	if S.chatLog and WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, W(def.text), SystemData.ChatLogFilters.SYSTEM)
	end
end

if not CenterScreenText._ArtemisHooked and not CenterScreenText.ShowAlert then
	CenterScreenText._ArtemisHooked = true
	local origSendTex = CenterScreenText.SendCenterScreenTexture
	CenterScreenText.SendCenterScreenTexture = function(msg, ...)
		if origSendTex then pcall(origSendTex, msg, ...) end
		pcall(FE.TriggerCenterScreenAlert, msg, false)
	end
	CenterScreenText.OnCorpseSkinDetected = function(mobId, isSelf)
		pcall(FE.TriggerCenterScreenAlert, "corpseskin", false)
	end
	CenterScreenText.CheckSplinteringFromText = function()
		local txtW = SystemData and SystemData.Text
		if not txtW then return end
		local ok, str = pcall(WStringToString, txtW)
		if ok and type(str) == "string" then
			if string.find(str, "破片") or string.find(string.lower(str), "splinter") then
				pcall(FE.TriggerCenterScreenAlert, "splintering", false)
			end
		end
	end
end

----------------------------------------------------------------
-- 9. Event Hooks: Buffs, Spells, SPMs, Overhead & Damage
----------------------------------------------------------------
function FE.ScanActiveShieldBuffs()
	local S  = FE.Settings
	local st = FE.State
	if st.shieldIsPreview then return end

	if not S.enabled and S.evasionEnabled ~= true then
		st.shieldActive = false
		if FE.HideEvadeCastDome then FE.HideEvadeCastDome() end
		return
	end

	local bd = BuffDebuff and BuffDebuff.BuffWindowId
	local bData = BuffDebuff and BuffDebuff.Timers
	if not bd then return end

	local wasEvasion = (st.shieldActive == true and st.shieldKind == "EVASION")
	if S.evasionEnabled == true and bd[FE.BUFF_EVASION] then
		st.shieldActive   = true
		st.shieldKind     = "EVASION"
		st.shieldThemeKey = S.evasionTheme or "COSMIC"
		if bData and bData[FE.BUFF_EVASION] then
			st.shieldRemainSec = tonumber(bData[FE.BUFF_EVASION]) or st.shieldRemainSec
		end
		if not wasEvasion and FE.TriggerEvasionCastDome then
			FE.TriggerEvasionCastDome(false)
		end
		return
	end

	if S.enabled and S.subShieldEnabled then
		if S.confidenceEnabled and bd[FE.BUFF_CONFIDENCE] then
			st.shieldActive   = true
			st.shieldKind     = "CONFIDENCE"
			st.shieldThemeKey = "EMERALD"
			st.shieldRemainSec = (bData and tonumber(bData[FE.BUFF_CONFIDENCE])) or 4.0
			return
		elseif S.counterEnabled and bd[FE.BUFF_COUNTER] then
			st.shieldActive   = true
			st.shieldKind     = "COUNTER"
			st.shieldThemeKey = "GOLD"
			st.shieldRemainSec = (bData and tonumber(bData[FE.BUFF_COUNTER])) or 6.0
			return
		elseif S.attuneEnabled and bd[FE.BUFF_ATTUNE] then
			st.shieldActive   = true
			st.shieldKind     = "ATTUNE"
			st.shieldThemeKey = "ARCANE"
			st.shieldRemainSec = (bData and tonumber(bData[FE.BUFF_ATTUNE])) or 10.0
			return
		end
	end

	if not st.shieldIsPreview and st.shieldKind ~= "FEINT" then
		st.shieldActive = false
	end
end

function FE.OnPlayerSpellRequest(spellId)
	spellId = tonumber(spellId) or 0
	if spellId <= 0 then return end

	local st = FE.State
	st.lastSpellRequestTime = st.clock or 0.0

	-- BUG-168 / BUG-170: Starting a new spell silently cancels any held precast target circle & clears resurrection guard
	if FE.CastCircle then
		FE.CastCircle.lastCompletedSpellId = 0
		local s1 = FE.CastCircle.slots and FE.CastCircle.slots[1]
		if s1 and s1.active and s1.holding and not s1.isPreview then
			s1.holding = false
			s1.fading  = true
			s1.fadeAge = 0.0
			s1.fadeDur = 0.11
		end
	end

	-- BUG-044 Layer 2: Always lock zoom during spell casting even when FE.Settings.enabled == false
	local castDur = (SpellsInfo and SpellsInfo.GetSpellSpeed and SpellsInfo.GetSpellSpeed(spellId)) or 1.5
	FE.LockZoomForAnimation(Clamp((tonumber(castDur) or 1.5) + 0.90, 1.6, 4.0), true)

	-- Travel spells (32=Recall, 52=Gate Travel, 210=Sacred Journey) disarm any stale SPM state
	-- so post-teleport ResetWeaponAbility + spell mana drop is never mistaken for an SPM hit!
	if spellId == 32 or spellId == 52 or spellId == 210 then
		st.lastTeleportTime = st.clock or 0.0
		if CharacterAbilities then
			CharacterAbilities.ActiveArmedIndex = 0
			CharacterAbilities.ManaBefore       = 0
		end
		if Interface then
			Interface.LastSpecialMove = 0
		end
	end

	-- BUG-217 / BUG-219 / BUG-344: Path A (Direct Cast) — Recall (Spell 32) ONLY (strict == true opt-in)
	if FE.Settings.recallPortalVfxEnabled == true and FE.TriggerRecallPortal then
		if spellId == 32 then
			FE.TriggerRecallPortal("RECALL", false, false)
		end
	end

	-- BUG-179 / BUG-263 / BUG-344: Pre-arm silent low-circle spell tracker (strict == true opt-in)
	if FE.LOW_ATTACK_SPELLS and FE.LOW_ATTACK_SPELLS[spellId] and FE.Settings.mageryLowAttackVfxEnabled == true and FE.LowAttack then
		local nowReq = st.clock or 0.0
		local initManaL = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
		FE.LowAttack.pending = {
			spellId       = spellId,
			startedAt     = nowReq,
			completedAt   = nil,
			holding       = false,
			cursorSeen    = false,
			fired         = false,
			fizzled       = false,
			castStartMana = initManaL,
			castPeakMana  = initManaL,
		}
	end

	-- BUG-218 / BUG-344: Meteor Swarm (Spell 55) independent target-area meteor shower pending tracker (strict == true opt-in)
	if spellId == FE.SPELL_METEOR and FE.Settings.meteorSwarmVfxEnabled == true and FE.ArmMeteorSwarmPending then
		FE.ArmMeteorSwarmPending()
	end

	-- BUG-344: Bushido Evasion runs independently of FE.Settings.enabled master toggle
	if spellId == FE.SPELL_EVASION and FE.Settings.evasionEnabled == true then
		FE.TriggerShield("EVASION", 8.0, false)
		return
	end

	if not FE.Settings.enabled then return end

	if spellId == FE.SPELL_CONFIDENCE and FE.Settings.subShieldEnabled and FE.Settings.confidenceEnabled then
		FE.TriggerShield("CONFIDENCE", 4.0, false)
	elseif spellId == FE.SPELL_COUNTER and FE.Settings.subShieldEnabled and FE.Settings.counterEnabled then
		FE.TriggerShield("COUNTER", 6.0, false)
	elseif spellId == FE.SPELL_ATTUNE and FE.Settings.subShieldEnabled and FE.Settings.attuneEnabled then
		FE.TriggerShield("ATTUNE", 10.0, false)
	elseif spellId == FE.SPELL_EARTHQUAKE or spellId == FE.SPELL_METEOR then
		-- BUG-161 / BUG-218: EQ & Meteor Swarm use dedicated independent VFX pipelines
	elseif spellId == FE.SPELL_WITHER and FE.Settings.witherEnabled then
		local def = FE.AOE_SPELLS[spellId]
		if def then
			FE.TriggerAoE(4, def.elem, def.name, false, false)
		end
	elseif FE.AOE_SPELLS[spellId] and (FE.Settings.aoeSpellEnabled or FE.Settings.witherEnabled) then
		local def = FE.AOE_SPELLS[spellId]
		if not def.isEarthquake then
			FE.TriggerAoE(def.tiles, def.elem, def.name, false, false)
		end
	end
end

function FE.OnSpecialMoveUsed(abilityId)
	abilityId = tonumber(abilityId) or 0
	if abilityId <= 0 then return end
	FE.LockZoomForAnimation(1.1, true)
	if not FE.Settings.enabled then return end

	local st  = FE.State
	local now = st.clock or 0.0
	if (now - (st.lastTeleportTime or -999.0)) <= 2.5
		or (now - (st.lastSpellRequestTime or -999.0)) <= 2.0
		or now < (st.moveLockUntilTime or -999.0) then
		return
	end

	if abilityId == 13 or abilityId == 15 then
		FE.TriggerWWA((abilityId == 15) and 2 or 1, nil, false)
	else
		local recentDamage = ((now - (st.lastDamagedTime or -999.0)) <= 3.5) and (tonumber(st.lastDamagedMobileId) or 0) > 0
		local curTgt = (TargetWindow and tonumber(TargetWindow.TargetId))
			or (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
		local validCombatTarget = false
		if curTgt > 0 and (not IsMobile or IsMobile(curTgt)) then
			local dist = (GetDistanceFromPlayer and tonumber(GetDistanceFromPlayer(curTgt))) or 0
			if dist >= 0 and dist <= 12 then
				validCombatTarget = true
			end
		end
		if not recentDamage and not validCombatTarget then
			return
		end
		FE.TriggerSPMImpact(abilityId, recentDamage and st.lastDamagedMobileId or curTgt, false)
	end
end

function FE.OnDamageNumberInit(mobileId, amount)
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or mobileId == playerId then return end
	FE.LockZoomForAnimation(1.1, true)

	local st = FE.State
	local now = st.clock
	st.lastDamagedMobileId = mobileId
	st.lastDamagedTime     = now

	-- BUG-175: Zero-delay EQ shockwave sync when first earthquake damage number arrives while self EQ is casting (>= 2.0s)
	local ccEq = FE.CastCircle
	local sEq = ccEq and ccEq.slots and ccEq.slots[1]
	if sEq and sEq.active and sEq.isSelf and not sEq.isPreview and not sEq.fizzled and not sEq.eqShockFired
		and sEq.spellDef and sEq.spellDef.isGroundEQ and (sEq.elapsed or 0) >= 2.00 then
		sEq.eqShockFired = true
		local eqTiles = FE.GetEarthquakeRadiusTiles()
		FE.TriggerAoE(eqTiles, "PHYSICAL", string.format("EARTHQUAKE (%dマス)", eqTiles), true, false)
		sEq.fading  = true
		sEq.fadeAge = 0.0
		sEq.fadeDur = 0.11
	end

	-- BUG-176: Sync active EX countdown burst to exact damage number arrival (1.40s <= elapsed < countDur)
	local zEx = FE.Zoltraak
	if zEx and zEx.exSlots then
		for i = 1, 2 do
			local sx = zEx.exSlots[i]
			if sx and sx.active and not sx.isPreview and (tonumber(sx.targetId) or 0) == mobileId then
				local cDur = sx.countDur or 2.65
				if (sx.elapsed or 0) >= 1.40 and (sx.elapsed or 0) < cDur then
					sx.elapsed = cDur
				end
			end
		end
	end

	-- BUG-180: Sync flying MA / FB projectile (Phase 1) directly to Phase 2 impact burst on exact damage arrival!
	local laDmg = FE.LowAttack
	if laDmg and laDmg.slots then
		for i = 1, 4 do
			local sl = laDmg.slots[i]
			if sl and sl.active and not sl.isPreview and sl.def and sl.def.mode == "PROJ"
				and sl.phase == 1 and (tonumber(sl.targetId) or 0) == mobileId and (sl.elapsed or 0) >= 0.12 then
				sl.phase        = 2
				sl.phaseElapsed = 0.0
				sl.lastImpF     = -1
			end
		end
	end

	-- BUG-170 / BUG-171: Server-confirmed damage backup fire (EB/FS/EX) + untracked probe snap
	if FE.OnZoltraakDamageConfirmed then
		FE.OnZoltraakDamageConfirmed(mobileId, now)
	end
	if FE.SnapUntrackedZoltraakToMobile then
		FE.SnapUntrackedZoltraakToMobile(mobileId, now)
	end
end

----------------------------------------------------------------
-- 9B. Skill Effects: Detecting Hidden (DH) Ripple & 4-Block Grid Marks
----------------------------------------------------------------
local function GetDHPlayerCoords()
	local loc = WindowData and WindowData.PlayerLocation
	if not loc then return 0, 0, -1 end
	return math.floor(tonumber(loc.x) or 0), math.floor(tonumber(loc.y) or 0), math.floor(tonumber(loc.facet) or -1)
end

function FE.EnsureDHOverlay()
	local dh = FE.DH
	local host = FE.DH_OVERLAY_WIN
	if not DoesWindowNameExist(host) then
		pcall(CreateWindowFromTemplate, host, "ArtemisFieldOverlayHostTemplate", "Root")
	end
	if not DoesWindowNameExist(host) then return false end
	if not dh.overlayReady then
		WindowSetDimensions(host, 4096, 2160)
		WindowClearAnchors(host)
		WindowAddAnchor(host, "topleft", "Root", "topleft", 0, 0)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, host, false) end

		local rName = host .. "Ripple"
		if not DoesWindowNameExist(rName) then
			pcall(CreateWindowFromTemplate, rName, "ArtemisFieldSpriteTemplate", host)
		end
		if DoesWindowNameExist(rName) then
			DynamicImageSetTexture(rName, "ui_dh_en_dome", 0, 0)
			if DynamicImageSetTextureDimensions then
				DynamicImageSetTextureDimensions(rName, 256, 256)
			end
			DynamicImageSetTextureScale(rName, 1.0)
			WindowSetTintColor(rName, 255, 255, 255)
			WindowSetShowing(rName, false)
			dh.rippleImg = rName
			dh.rippleLastFrame = -1
		end

		WindowSetShowing(host, false)
		dh.overlayReady = true
		dh.visible = false
	end
	return true
end

function FE.GetDetectHiddenMarkCount()
	local dh = FE.DH
	return tonumber(dh.markCount) or 0, tonumber(dh.visibleCount) or 0, tonumber(dh.castCount) or 0
end

function FE.ClearDetectHiddenMarks(silent)
	local dh = FE.DH
	local prevCount = dh.markCount or 0
	dh.marks         = {}
	dh.markList      = {}
	dh.headIdx       = 1
	dh.tailIdx       = 0
	dh.markCount     = 0
	dh.visibleCount  = 0
	dh.castCount     = 0
	dh.ripple            = nil
	dh.pendingStart      = 0
	dh.pendingUntil      = 0
	dh.sawCursor         = false
	dh.confirmCand       = nil
	dh.lastCastSnapshot  = nil
	dh.lastLButtonUpAt   = -999
	dh.lastSkillReqClock = -999

	if dh.rippleImg and DoesWindowNameExist(dh.rippleImg) then
		WindowSetShowing(dh.rippleImg, false)
	end
	for i = 1, #dh.dotPool do
		local dWin = dh.dotPool[i]
		if dWin and DoesWindowNameExist(dWin) then
			WindowSetShowing(dWin, false)
		end
	end
	if DoesWindowNameExist(FE.DH_OVERLAY_WIN) then
		WindowSetShowing(FE.DH_OVERLAY_WIN, false)
	end
	dh.visible = false

	if not (Interface and Interface.IsShuttingDown) and Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshCurrentCategory then
		if DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
			pcall(Artemis.SettingsMenu.RefreshCurrentCategory)
		end
	end

	if not silent then
		local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		local msg = isEn
			and string.format("[Detecting Hidden] Cleared all grid marks (%d).", prevCount)
			or string.format("【探知(DH)】格子マークをすべて消去しました（%d マス）。", prevCount)
		if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
			pcall(WindowUtils.ChatPrint, W(msg), SystemData.ChatLogFilters.SYSTEM)
		elseif TextLogAddEntry and SystemData and SystemData.ChatLogFilters then
			pcall(TextLogAddEntry, "Chat", SystemData.ChatLogFilters.SYSTEM, W(msg))
		end
	end
end

----------------------------------------------------------------
-- BUG-301: Detecting Hidden (DH) Discovered Chest Multi-Spotlight Pool
-- Max 8 simultaneous gold 3D ring + core flare + discovery wave,
-- 0 MB additional VRAM (reuses texRing & texAreaCore), 0.00ms idle.
----------------------------------------------------------------
FE.DH_CHEST_MAX_SLOTS    = 8
FE.DH_CHEST_WINDOW_SEC   = 12.0
FE.DH_CHEST_DURATION_SEC = 5.0
FE.DH_CHEST_DEDUP_SEC    = 35.0

local function EnsureDHChestSpotlightSlot(idx)
	local dh = FE.DH
	dh.chestSpots = dh.chestSpots or {}
	local slot = dh.chestSpots[idx]
	local anchorWin = "ArtemisDHChestAnchor_" .. tostring(idx)
	local rootWin   = "ArtemisDHChestSpot_" .. tostring(idx)
	if not slot then
		slot = {
			idx         = idx,
			anchorWin   = anchorWin,
			rootWin     = rootWin,
			ringWin     = rootWin .. "Ring",
			coreWin     = rootWin .. "Core",
			waveWin     = rootWin .. "Wave",
			badgeTip    = rootWin .. "BadgeTip",
			badgeBorder = rootWin .. "BadgeBorder",
			badgeBg     = rootWin .. "BadgeBg",
			badgeLbl    = rootWin .. "BadgeLbl",
			active      = false,
			objectId    = 0,
			age         = 0,
			duration    = FE.DH_CHEST_DURATION_SEC,
		}
		dh.chestSpots[idx] = slot
	end

	-- BUG-303: Dedicated 2x2 px anchor window (AttachWindowToWorldObject aligns window BOTTOM to object!)
	if not DoesWindowNameExist(anchorWin) then
		pcall(CreateWindowFromTemplate, anchorWin, "ArtemisFieldOverlayHostTemplate", "Root")
		if not DoesWindowNameExist(anchorWin) then return nil end
		WindowSetDimensions(anchorWin, 2, 2)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, anchorWin, false) end
		WindowSetAlpha(anchorWin, 0.0)
		WindowSetShowing(anchorWin, false)
	end

	if not DoesWindowNameExist(rootWin) then
		pcall(CreateWindowFromTemplate, rootWin, "ArtemisFieldOverlayHostTemplate", "Root")
		if not DoesWindowNameExist(rootWin) then return nil end
		WindowSetDimensions(rootWin, 240, 280)
		WindowClearAnchors(rootWin)
		WindowAddAnchor(rootWin, "center", anchorWin, "center", 0, 8)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, rootWin, false) end
		WindowSetShowing(rootWin, false)

		local childNames = { slot.waveWin, slot.ringWin, slot.coreWin }
		for c = 1, #childNames do
			local cname = childNames[c]
			if not DoesWindowNameExist(cname) then
				pcall(CreateWindowFromTemplate, cname, "ArtemisFieldSpriteTemplate", rootWin)
			end
			if DoesWindowNameExist(cname) then
				WindowClearAnchors(cname)
				WindowAddAnchor(cname, "center", rootWin, "center", 0, 0)
				if WindowSetHandleInput then pcall(WindowSetHandleInput, cname, false) end
				WindowSetShowing(cname, false)
			end
		end

		-- BUG-304 Plan C: High-contrast overhead badge ("★ 宝箱" / EN "★ Chest") in exact back-to-front Z-order
		local rectSpecs = {
			{ name = slot.badgeTip,    w = 8,  h = 6  },
			{ name = slot.badgeBorder, w = 78, h = 22 },
			{ name = slot.badgeBg,     w = 74, h = 18 },
		}
		for rIdx = 1, #rectSpecs do
			local spec = rectSpecs[rIdx]
			if not DoesWindowNameExist(spec.name) then
				pcall(CreateWindowFromTemplate, spec.name, "ArtemisSolidRectTemplate", rootWin)
			end
			if DoesWindowNameExist(spec.name) then
				WindowSetDimensions(spec.name, spec.w, spec.h)
				if WindowSetHandleInput then pcall(WindowSetHandleInput, spec.name, false) end
				WindowSetShowing(spec.name, false)
			end
		end

		if not DoesWindowNameExist(slot.badgeLbl) then
			pcall(CreateWindowFromTemplate, slot.badgeLbl, "ArtemisFieldLabelTemplate", rootWin)
		end
		if DoesWindowNameExist(slot.badgeLbl) then
			WindowSetDimensions(slot.badgeLbl, 74, 18)
			if LabelSetFont then
				pcall(LabelSetFont, slot.badgeLbl, "UO_Default_Outline_Text", 14)
			end
			if LabelSetTextAlign then
				pcall(LabelSetTextAlign, slot.badgeLbl, "center")
			end
			if LabelSetText then
				pcall(LabelSetText, slot.badgeLbl, Artemis.W("★ 宝箱"))
			end
			if LabelSetTextColor then
				pcall(LabelSetTextColor, slot.badgeLbl, 255, 232, 252)
			end
			if WindowSetHandleInput then pcall(WindowSetHandleInput, slot.badgeLbl, false) end
			WindowSetShowing(slot.badgeLbl, false)
		end
	end
	return slot
end

local function ReleaseDHChestSpotlightSlot(slot)
	if not slot or not slot.active then return end
	local oid = tonumber(slot.objectId) or 0
	if oid > 0 and slot.anchorWin and DoesWindowNameExist(slot.anchorWin) and DetachWindowFromWorldObject then
		pcall(DetachWindowFromWorldObject, oid, slot.anchorWin)
	end
	local hideList = {
		slot.anchorWin, slot.rootWin, slot.ringWin, slot.coreWin, slot.waveWin,
		slot.badgeTip, slot.badgeBorder, slot.badgeBg, slot.badgeLbl,
	}
	for i = 1, #hideList do
		local wn = hideList[i]
		if wn and DoesWindowNameExist(wn) then
			WindowSetShowing(wn, false)
		end
	end
	slot.active   = false
	slot.objectId = 0
	slot.age      = 0
	if FE.DH then
		FE.DH.activeSpotCount = math.max(0, (FE.DH.activeSpotCount or 1) - 1)
	end
end

function FE.HideAllDetectHiddenChestSpotlights()
	local dh = FE.DH
	if not dh or type(dh.chestSpots) ~= "table" then return end
	for i = 1, FE.DH_CHEST_MAX_SLOTS do
		local slot = dh.chestSpots[i]
		if slot and slot.active then
			ReleaseDHChestSpotlightSlot(slot)
		end
	end
	dh.activeSpotCount = 0
end

function FE.MarkDetectHiddenSpotlightWindow(refreshOnly)
	if FE.Settings.dhChestSpotlightEnabled == false then return end
	local dh = FE.DH
	if not dh then return end
	local now = FE.State.clock or 0
	dh.lastSpotlightCastAt = now

	-- Snapshot already-visible ground chests as baseline on fresh DH cast (not when merely refreshing within 8s)
	if (not refreshOnly) or ((now - (dh.baselineCapturedAt or -999)) > 8.0) then
		local base = {}
		local oh = ObjectHandleWindow
		if oh and oh.ClassifyWorldContainer then
			-- Include chests currently in LastSnapshot
			if type(oh.LastSnapshot) == "table" and type(oh.LastSnapshot.ObjectId) == "table" then
				local snap = oh.LastSnapshot
				local cnt = snap.count or #snap.ObjectId
				for i = 1, cnt do
					local id = tonumber(snap.ObjectId[i]) or 0
					local isMob = (snap.IsMobile and snap.IsMobile[i]) == true
					if id > 0 and (not isMob) then
						local nw = snap.Names and snap.Names[i] or nil
						local kind = oh.ClassifyWorldContainer(id, nw)
						if kind == "special_chest" or kind == "world_container" then
							base[id] = true
						end
					end
				end
			end
			-- Include recently observed ground chests from RecentGroundObjects (within 30s)
			if type(oh.RecentGroundObjects) == "table" then
				local loginNow = (Interface and tonumber(Interface.TimeSinceLogin))
					or (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
					or 0
				for id, entry in pairs(oh.RecentGroundObjects) do
					if type(entry) == "table" and (entry.contKind == "special_chest" or entry.contKind == "world_container") then
						if (loginNow - (tonumber(entry.seenAt) or 0)) <= 30.0 then
							base[id] = true
						end
					end
				end
			end
		end
		dh.baselineChestIds   = base
		dh.baselineCapturedAt = now
	end
end

local function RenderDHChestSpotlightSlot(slot, zoomScale)
	local st = FE.State
	FE.ResolveTextures()
	local texHalo  = st.texDhChestHalo  or st.texRing or "artemis_white_fill"
	local texStars = st.texDhChestStars or st.texRing or "artemis_white_fill"

	local age = slot.age or 0
	local dur = slot.duration or FE.DH_CHEST_DURATION_SEC
	local basePx = Clamp(math.floor(104 * zoomScale + 0.5), 68, 164)

	-- Fade envelope: 0..0.45s discovery flash, 0.45..4.0s steady vivid magenta pulse, 4.0..5.0s smooth fade-out
	local fadeEnv = 1.0
	if age > (dur - 1.0) then
		fadeEnv = Clamp((dur - age) / 1.0, 0.0, 1.0)
	end

	-- Layer 1: Discovery shockwave ping ring (0.00s..0.65s) in vivid pink-magenta
	if age < 0.65 then
		local wp = Clamp(age / 0.65, 0.0, 1.0)
		local ease = 1.0 - (1.0 - wp) * (1.0 - wp)
		local wavePx = basePx * (0.55 + 1.60 * ease)
		local waveAlpha = (1.0 - wp) * (1.0 - wp) * 0.95
		ApplyRingSprite(slot.waveWin, texHalo, wavePx, 255, 115, 238, waveAlpha, slot.rootWin)
	else
		if DoesWindowNameExist(slot.waveWin) and WindowGetShowing(slot.waveWin) then
			WindowSetShowing(slot.waveWin, false)
		end
	end

	-- Layer 2: Vivid magenta circular glowing halo ring (BUG-304 Plan C)
	local ringScale, ringAlpha, rR, rG, rB
	if age < 0.45 then
		local fp = age / 0.45
		ringScale = 0.72 + 0.42 * math.sin(fp * math.pi)
		if ringScale < 1.0 and fp > 0.5 then ringScale = 1.0 + 0.14 * (1.0 - fp) * 2.0 end
		ringAlpha = 0.98
		rR, rG, rB = 255, 155, 242
	else
		local pulse = math.sin((age - 0.45) * 6.0)
		ringScale = (1.00 + 0.07 * pulse) * (0.88 + 0.12 * fadeEnv)
		ringAlpha = (0.92 + 0.06 * pulse) * fadeEnv
		rR, rG, rB = 255, 66, 220
	end
	ApplyRingSprite(slot.ringWin, texHalo, basePx * ringScale, rR, rG, rB, ringAlpha, slot.rootWin)

	-- Layer 3: Slowly rotating 4-point starburst sparkles in bright pink-white (BUG-304 Plan C)
	local starPulse = 0.89 + 0.11 * math.sin(age * 9.0)
	local starScale = (age < 0.45) and (1.14 - 0.14 * (age / 0.45)) or (1.00 + 0.05 * math.sin(age * 7.0))
	local starAlpha = Clamp(starPulse * fadeEnv, 0.0, 1.0)
	ApplyRingSprite(slot.coreWin, texStars, basePx * starScale, 255, 232, 252, starAlpha, slot.rootWin)
	if DynamicImageSetRotation and DoesWindowNameExist(slot.coreWin) then
		pcall(DynamicImageSetRotation, slot.coreWin, (age * 28.0) % 360.0)
	end

	-- Layer 4: High-contrast floating overhead badge ("★ 宝箱" / EN "★ Chest")
	local floatY = math.floor(math.sin(age * 5.0) * 2.5 + 0.5)
	local badgeY = -math.floor(basePx * 0.56 + 14) + floatY

	if slot.badgeTip and DoesWindowNameExist(slot.badgeTip) then
		WindowClearAnchors(slot.badgeTip)
		WindowAddAnchor(slot.badgeTip, "center", slot.rootWin, "center", 0, badgeY + 12)
		WindowSetTintColor(slot.badgeTip, 255, 72, 224)
		WindowSetAlpha(slot.badgeTip, 0.96 * fadeEnv)
		WindowSetShowing(slot.badgeTip, true)
	end
	if slot.badgeBorder and DoesWindowNameExist(slot.badgeBorder) then
		WindowClearAnchors(slot.badgeBorder)
		WindowAddAnchor(slot.badgeBorder, "center", slot.rootWin, "center", 0, badgeY)
		WindowSetTintColor(slot.badgeBorder, 255, 72, 224)
		WindowSetAlpha(slot.badgeBorder, 0.96 * fadeEnv)
		WindowSetShowing(slot.badgeBorder, true)
	end
	if slot.badgeBg and DoesWindowNameExist(slot.badgeBg) then
		WindowClearAnchors(slot.badgeBg)
		WindowAddAnchor(slot.badgeBg, "center", slot.rootWin, "center", 0, badgeY)
		WindowSetTintColor(slot.badgeBg, 18, 10, 26)
		WindowSetAlpha(slot.badgeBg, 0.92 * fadeEnv)
		WindowSetShowing(slot.badgeBg, true)
	end
	if slot.badgeLbl and DoesWindowNameExist(slot.badgeLbl) then
		WindowClearAnchors(slot.badgeLbl)
		WindowAddAnchor(slot.badgeLbl, "center", slot.rootWin, "center", 0, badgeY + 1)
		WindowSetAlpha(slot.badgeLbl, 0.98 * fadeEnv)
		WindowSetShowing(slot.badgeLbl, true)
	end
end

local function StartDHChestSpotlight(objectId)
	local dh = FE.DH
	if not dh or not AttachWindowToWorldObject then return false end
	dh.chestSpots = dh.chestSpots or {}

	-- Already actively spotlighted in an existing slot? Keep it alive without duplicating.
	local freeIdx = nil
	for i = 1, FE.DH_CHEST_MAX_SLOTS do
		local s = dh.chestSpots[i]
		if s and s.active and s.objectId == objectId then
			return false
		end
		if (not freeIdx) and ((not s) or (not s.active)) then
			freeIdx = i
		end
	end
	if not freeIdx then return false end

	local slot = EnsureDHChestSpotlightSlot(freeIdx)
	if not slot then return false end

	slot.active   = true
	slot.objectId = objectId
	slot.age      = 0.0
	slot.duration = FE.DH_CHEST_DURATION_SEC
	dh.activeSpotCount = (dh.activeSpotCount or 0) + 1

	-- BUG-303 / BUG-223: Reset 2x2 anchor before AttachWindowToWorldObject so rootWin centers dead-on the chest
	WindowClearAnchors(slot.anchorWin)
	WindowAddAnchor(slot.anchorWin, "topleft", "Root", "topleft", 0, 0)
	if WindowSetOffsetFromParent then
		pcall(WindowSetOffsetFromParent, slot.anchorWin, 0, 0)
	end
	pcall(AttachWindowToWorldObject, objectId, slot.anchorWin)
	WindowSetShowing(slot.anchorWin, true)
	WindowClearAnchors(slot.rootWin)
	WindowAddAnchor(slot.rootWin, "center", slot.anchorWin, "center", 0, 8)
	-- Refresh JP/EN localized badge text on activation
	if slot.badgeLbl and DoesWindowNameExist(slot.badgeLbl) and LabelSetText then
		pcall(LabelSetText, slot.badgeLbl, Artemis.W("★ 宝箱"))
	end
	WindowSetShowing(slot.rootWin, true)
	local zoomScale = Clamp((FE.State.tileHalfUI or 22.0) / 22.0, 0.65, 1.50)
	RenderDHChestSpotlightSlot(slot, zoomScale)
	return true
end

function FE.OnDetectHiddenObjectsObserved(objectsData)
	if FE.Settings.dhChestSpotlightEnabled == false then return end
	local dh = FE.DH
	if not dh then return end
	local now = FE.State.clock or 0
	if (now - (dh.lastSpotlightCastAt or -999)) > (FE.DH_CHEST_WINDOW_SEC or 12.0) then
		return
	end
	if type(objectsData) ~= "table" or type(objectsData.ObjectId) ~= "table" then return end
	local oh = ObjectHandleWindow
	if not oh or not oh.ClassifyWorldContainer then return end

	-- Prune expired dedup entries
	dh.highlightedChestExpire = dh.highlightedChestExpire or {}
	for eid, expAt in pairs(dh.highlightedChestExpire) do
		if now >= (tonumber(expAt) or 0) then
			dh.highlightedChestExpire[eid] = nil
		end
	end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local base = dh.baselineChestIds
	local hasBaseline = (type(base) == "table" and next(base) ~= nil)
	local cands = {}
	local total = #objectsData.ObjectId
	for i = 1, total do
		local id = tonumber(objectsData.ObjectId[i]) or 0
		local isMob = (objectsData.IsMobile and objectsData.IsMobile[i]) == true
		if id > 0 and id ~= playerId and (not isMob) then
			if (not IsMobile or not IsMobile(id))
				and (not DoesPlayerHaveItem or not DoesPlayerHaveItem(id))
				and (not IsValidObject or IsValidObject(id))
				and not (oh.OpenedContainers and oh.OpenedContainers[id] == true)
				and not (dh.highlightedChestExpire[id] and now < dh.highlightedChestExpire[id])
				and not (hasBaseline and base[id] == true)
			then
				local dist = GetDistanceFromPlayer and tonumber(GetDistanceFromPlayer(id)) or nil
				if dist and dist >= 0 and dist <= 14 then
					local nw = objectsData.Names and objectsData.Names[i] or nil
					local kind = oh.ClassifyWorldContainer(id, nw)
					if kind == "special_chest" or kind == "world_container" then
						cands[#cands + 1] = { id = id, dist = dist }
					end
				end
			end
		end
	end

	if #cands == 0 then return end
	table.sort(cands, function(a, b)
		if a.dist ~= b.dist then return a.dist < b.dist end
		return a.id < b.id
	end)

	local dedupSec = FE.DH_CHEST_DEDUP_SEC or 35.0
	for i = 1, #cands do
		if (dh.activeSpotCount or 0) >= FE.DH_CHEST_MAX_SLOTS then break end
		local cid = cands[i].id
		if StartDHChestSpotlight(cid) then
			dh.highlightedChestExpire[cid] = now + dedupSec
		end
	end
end

function FE.UpdateDetectHiddenChestSpotlights(dt)
	local dh = FE.DH
	if not dh or (dh.activeSpotCount or 0) <= 0 then return end
	if FE.Settings.dhChestSpotlightEnabled == false then
		FE.HideAllDetectHiddenChestSpotlights()
		return
	end
	local oh = ObjectHandleWindow
	local zoomScale = Clamp((FE.State.tileHalfUI or 22.0) / 22.0, 0.65, 1.50)
	local spots = dh.chestSpots
	if type(spots) ~= "table" then
		dh.activeSpotCount = 0
		return
	end
	for i = 1, FE.DH_CHEST_MAX_SLOTS do
		local slot = spots[i]
		if slot and slot.active then
			slot.age = (slot.age or 0) + dt
			local oid = slot.objectId or 0
			local dist = (oid > 0 and GetDistanceFromPlayer) and tonumber(GetDistanceFromPlayer(oid)) or nil
			local expired = (slot.age >= (slot.duration or FE.DH_CHEST_DURATION_SEC))
				or (oid <= 0)
				or (oh and oh.OpenedContainers and oh.OpenedContainers[oid] == true)
				or (IsValidObject and not IsValidObject(oid))
				or (dist ~= nil and (dist < 0 or dist > 16))
			if expired then
				ReleaseDHChestSpotlightSlot(slot)
			else
				RenderDHChestSpotlightSlot(slot, zoomScale)
			end
		end
	end
end

function FE.TriggerDetectHidden(cx, cy, facet)
	-- BUG-301: Refresh DH chest spotlight detection window even when Ghost Veil tiles are OFF
	if FE.MarkDetectHiddenSpotlightWindow then
		FE.MarkDetectHiddenSpotlightWindow(true)
	end
	if FE.Settings.detectHiddenEnabled == false then return end
	local px, py, pFacet = GetDHPlayerCoords()
	cx = tonumber(cx) or px
	cy = tonumber(cy) or py
	facet = (facet ~= nil) and tonumber(facet) or pFacet
	if (cx == 0 and cy == 0) or facet < 0 then return end

	local dh = FE.DH
	dh.headIdx = dh.headIdx or 1
	dh.tailIdx = dh.tailIdx or (dh.markCount or 0)
	local now = FE.State.clock or 0
	local ttl = (FE.GetDetectHiddenMarkTtlSec and FE.GetDetectHiddenMarkTtlSec()) or FE.DH_MARK_TTL_SEC or 180.0
	local exp = now + ttl
	local nextCastSeq = (dh.castCount or 0) + 1
	local maxMarks = FE.DH_MAX_MARKS or 1600
	local r = FE.DH_RADIUS_TILES or 4
	local snap = {
		castSeq      = nextCastSeq,
		clock        = now,
		addedEntries = {},
		upgradedKeys = {},
	}
	local kindRank = { edge = 1, core = 2, center = 3 }
	for dx = -r, r do
		for dy = -r, r do
			local tx = cx + dx
			local ty = cy + dy
			local cheb = math.max(math.abs(dx), math.abs(dy))
			local kind = (dx == 0 and dy == 0) and "center" or ((cheb >= r) and "edge" or "core")
			local key = tostring(facet) .. ":" .. tostring(tx) .. ":" .. tostring(ty)
			local existing = dh.marks[key]
			if not existing then
				dh.tailIdx = dh.tailIdx + 1
				local entry = {
					x = tx, y = ty, facet = facet, kind = kind, key = key,
					idx = dh.tailIdx, castSeq = nextCastSeq,
					createdAt = now, expireAt = exp,
				}
				dh.marks[key] = entry
				dh.markList[dh.tailIdx] = entry
				dh.markCount = (dh.markCount or 0) + 1
				snap.addedEntries[#snap.addedEntries + 1] = entry
				-- O(1) Ring FIFO eviction when exceeding DH_MAX_MARKS
				while dh.markCount > maxMarks and dh.headIdx <= dh.tailIdx do
					local oldest = dh.markList[dh.headIdx]
					dh.markList[dh.headIdx] = nil
					dh.headIdx = dh.headIdx + 1
					if oldest then
						if oldest.key and dh.marks[oldest.key] == oldest then
							dh.marks[oldest.key] = nil
						end
						dh.markCount = math.max(0, dh.markCount - 1)
					end
				end
			else
				if (kindRank[kind] or 0) > (kindRank[existing.kind] or 0) then
					snap.upgradedKeys[#snap.upgradedKeys + 1] = { entry = existing, prevKind = existing.kind }
					existing.kind = kind
				end
				-- Promote revisited tile to newest draw priority (tail) & extend 180s TTL (keeps headIdx..tailIdx sorted by expireAt!)
				if existing.idx and dh.markList[existing.idx] == existing then
					dh.markList[existing.idx] = nil
				end
				dh.tailIdx = dh.tailIdx + 1
				existing.idx       = dh.tailIdx
				existing.castSeq   = nextCastSeq
				existing.createdAt = now
				existing.expireAt  = exp
				dh.markList[dh.tailIdx] = existing
			end
		end
	end
	-- Compact headIdx past any nil holes left by promoted tiles
	while dh.headIdx <= dh.tailIdx and dh.markList[dh.headIdx] == nil do
		dh.headIdx = dh.headIdx + 1
	end
	dh.castCount        = nextCastSeq
	dh.lastCastSnapshot = snap
	dh.rippleLastFrame  = -1
	dh.ripple = {
		x        = cx,
		y        = cy,
		facet    = facet,
		age      = 0.0,
		duration = FE.DH_RIPPLE_DURATION or 0.72,
	}

	if Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshCurrentCategory then
		if DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
			pcall(Artemis.SettingsMenu.RefreshCurrentCategory)
		end
	end
end

function FE.RollbackLastDetectHiddenCast()
	local dh = FE.DH
	local snap = dh and dh.lastCastSnapshot
	if not snap then return end
	local now = FE.State.clock or 0
	if (now - (snap.clock or 0)) > 0.90 then
		dh.lastCastSnapshot = nil
		return
	end
	dh.lastCastSnapshot = nil
	for _, entry in ipairs(snap.addedEntries or {}) do
		if entry.key and dh.marks[entry.key] == entry then
			dh.marks[entry.key] = nil
			if entry.idx and dh.markList[entry.idx] == entry then
				dh.markList[entry.idx] = nil
			end
			dh.markCount = math.max(0, (dh.markCount or 0) - 1)
		end
	end
	for _, rec in ipairs(snap.upgradedKeys or {}) do
		if type(rec) == "table" and rec.entry then
			rec.entry.kind = rec.prevKind or "edge"
		elseif type(rec) == "table" then
			rec.kind = "edge"
		end
	end
	while dh.headIdx and dh.tailIdx and dh.headIdx <= dh.tailIdx and dh.markList[dh.headIdx] == nil do
		dh.headIdx = dh.headIdx + 1
	end
	dh.castCount = math.max(0, (dh.castCount or 1) - 1)
	dh.ripple = nil
	if dh.rippleImg and DoesWindowNameExist(dh.rippleImg) then
		WindowSetShowing(dh.rippleImg, false)
	end
end

local function IsDHWorldMouseOver(physX, physY)
	local overWin = (SystemData and SystemData.MouseOverWindow and tostring(SystemData.MouseOverWindow.name or "")) or ""
	local isWorldWin = (overWin == "")
		or (overWin == "Root")
		or (overWin == "ResizeWindow")
		or (string.find(overWin, "OverheadTextWindow_", 1, true) == 1)
		or (string.find(overWin, "ObjectHandleWindow_", 1, true) == 1)
	if not isWorldWin then
		return false
	end
	if DoesWindowNameExist("ResizeWindow") and WindowGetScreenPosition and WindowGetDimensions then
		local rx, ry = WindowGetScreenPosition("ResizeWindow")
		local rw, rh = WindowGetDimensions("ResizeWindow")
		local rs = (WindowGetScale and WindowGetScale("ResizeWindow")) or 1.0
		if rx and ry and rw and rh and rw > 0 and rh > 0 then
			local px2 = tonumber(physX) or 0
			local py2 = tonumber(physY) or 0
			if px2 < rx or px2 > (rx + rw * rs) or py2 < ry or py2 > (ry + rh * rs) then
				return false
			end
		end
	end
	return true
end

local function ResolveDHClickWorldCoords()
	local px, py, pFacet = GetDHPlayerCoords()
	local physX = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)
	local physY = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	if physX and physY and IsDHWorldMouseOver(physX, physY) then
		local tx, ty = CAM.ScreenPhysToWorldTile(physX, physY, px, py)
		return tx, ty, pFacet, true
	end
	return px, py, pFacet, false
end

-- BUG-358: Safely extract window name from SystemData.MouseOverWindow (which is a { name = "..." } table in UOSA)
local function GetMouseOverWindowName()
	local raw = SystemData and SystemData.MouseOverWindow
	if type(raw) == "table" then
		return tostring(raw.name or "")
	end
	return tostring(raw or "")
end

local function IsWorldOrFloatingWindow(wName)
	local s = tostring(wName or "")
	if s == "" or s == "Root" or s == "ResizeWindow" or s == "ItemProperties" then
		return true
	end
	if string.find(s, "^OverheadTextWindow_")
		or string.find(s, "^ObjectHandleWindow")
		or string.find(s, "^ArtemisField")
		or string.find(s, "^ArtemisCast")
		or string.find(s, "^ArtemisZoltraak")
		or string.find(s, "^DamageWindow")
	then
		return true
	end
	return false
end

local function IsValidAttackMobile(mobId, myId)
	local tid = tonumber(mobId) or 0
	if tid <= 0 or tid == myId then return false end
	if type(IsMobile) == "function" and not IsMobile(tid) then return false end
	if GetDistanceFromPlayer then
		local okD, rawD = pcall(GetDistanceFromPlayer, tid)
		local d = okD and tonumber(rawD) or nil
		if d and (d < 0 or d > 12) then return false end
	end
	return true
end

function FE.OnDHLButtonUp()
	local now = FE.State.clock or 0
	-- BUG-168 / BUG-358: Record world click position & hovered 3D mobile for Zoltraak target-release resolution
	if FE.CastCircle then
		local cc = FE.CastCircle
		local rs = (InterfaceCore and InterfaceCore.scale) or 1.0
		if rs <= 0.05 then rs = 1.0 end
		local mp = SystemData and SystemData.MousePosition
		local overName = GetMouseOverWindowName()
		if mp and mp.x and mp.y then
			cc.lastLClickAt      = now
			cc.lastLClickX       = mp.x / rs
			cc.lastLClickY       = mp.y / rs
			cc.lastLClickOverWin = overName
		end
		if IsWorldOrFloatingWindow(overName) then
			local hovId = (WindowData and WindowData.ItemProperties and tonumber(WindowData.ItemProperties.CurrentHover)) or 0
			if hovId <= 0 and ObjectHandleWindow and tonumber(ObjectHandleWindow.mouseOverId) then
				hovId = tonumber(ObjectHandleWindow.mouseOverId) or 0
			end
			local myId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
			if IsValidAttackMobile(hovId, myId) then
				cc.lastWorldClickMobId = hovId
				cc.lastWorldClickMobAt = now
				local s1 = cc.slots and cc.slots[1]
				if s1 and s1.active and s1.holding == true and FE.EnsureTargetProbeAttached then
					FE.EnsureTargetProbeAttached(hovId)
				end
			end
		else
			-- Clicked a UI window (hotbar / healthbar / menu): clear stale 3D world click capture
			cc.lastWorldClickMobId = 0
			cc.lastWorldClickMobAt = -999.0
		end
	end

	local dh = FE.DH
	if not dh or FE.Settings.detectHiddenEnabled == false then return end
	dh.lastLButtonUpAt = now

	if dh.confirmCand then
		local cand = dh.confirmCand
		dh.confirmCand = nil
		if now <= (cand.expireAt or 0) then
			FE.TriggerDetectHidden(cand.x, cand.y, cand.facet)
		end
		return
	end

	if (dh.pendingUntil or 0) > 0 and dh.sawCursor then
		local cx, cy, f = ResolveDHClickWorldCoords()
		dh.pendingUntil = 0
		dh.sawCursor    = false
		FE.TriggerDetectHidden(cx, cy, f)
	end
end
CharEffect.OnDHLButtonUp = FE.OnDHLButtonUp

function FE.OnDHTextArrived()
	local txtW = SystemData and SystemData.Text
	local txtId = tonumber(SystemData and SystemData.TextID) or 0
	local txt = txtW and ((Artemis and Artemis.S and Artemis.S(txtW)) or WStringToString(txtW) or "") or ""
	local low = txt:lower()

	-- BUG-169 / BUG-174 / BUG-263: Rollback any just-fired non-preview Zoltraak/LowAttack VFX on out-of-range / LOS / negative-act / invul / target cancelled
	--   Runs even when detectHiddenEnabled == false!
	local isTargetFailMsg = (txtId == 500237 or txtId == 500446 or txtId == 500263 or txtId == 500118 or txtId == 500643 or txtId == 500950 or txtId == 501857 or txtId == 1019045 or txtId == 1061637)
		or low:find("cannot see", 1, true)
		or low:find("target cannot be seen", 1, true)
		or low:find("line of sight", 1, true)
		or low:find("out of range", 1, true)
		or low:find("too far", 1, true)
		or low:find("that is too far away", 1, true)
		or low:find("target cancelled", 1, true)
		or low:find("target canceled", 1, true)
		or low:find("valid target", 1, true)
		or low:find("cannot be targeted", 1, true)
		or low:find("cannot perform negative acts", 1, true)
		or low:find("cannot be damaged", 1, true)
		or low:find("invulnerable", 1, true)
		or txt:find("ネガティブな行為", 1, true)
		or txt:find("ターゲットが遠すぎ", 1, true)
		or txt:find("対象が遠すぎ", 1, true)
		or txt:find("遠すぎ", 1, true)
		or txt:find("対象が視界に入っていません", 1, true)
		or txt:find("視界に入っていません", 1, true)
		or txt:find("視界が遮", 1, true)
		or txt:find("見ることができません", 1, true)
		or txt:find("ターゲットはキャンセル", 1, true)
		or txt:find("ターゲットをキャンセル", 1, true)
		or txt:find("ターゲットがキャンセル", 1, true)
		or txt:find("正しいターゲットではありません", 1, true)
		or txt:find("届きません", 1, true)
		or txt:find("攻撃できません", 1, true)
		or txt:find("無敵", 1, true)

	if isTargetFailMsg and FE.RollbackRecentZoltraakFire then
		FE.RollbackRecentZoltraakFire()
	end

	local dh = FE.DH
	if not dh then return end
	if txt == "" then return end

	-- BUG-301: Refresh DH chest spotlight window on DH result text even if Ghost Veil tiles are OFF
	if FE.Settings.dhChestSpotlightEnabled ~= false and (
		low:find("nothing hidden", 1, true)
		or low:find("you reveal", 1, true)
		or txt:find("何も見えませんでした", 1, true)
		or txt:find("隠れているもの", 1, true)
		or txt:find("発見しました", 1, true)
		or txt:find("見つけ出しました", 1, true)
	) then
		if FE.MarkDetectHiddenSpotlightWindow then
			FE.MarkDetectHiddenSpotlightWindow(true)
		end
	end

	if FE.Settings.detectHiddenEnabled == false then return end

	-- Failure / out-of-range / LOS blocked / skill cooldown -> cancel candidate or rollback ghost cast!
	if isTargetFailMsg
		or low:find("must wait", 1, true)
		or txt:find("待たなければ", 1, true)
		or txt:find("まだスキルを使", 1, true)
	then
		dh.confirmCand  = nil
		dh.pendingUntil = 0
		dh.sawCursor    = false
		FE.RollbackLastDetectHiddenCast()
		return
	end

	-- Keyboard Target-Self (no mouse click) or delayed server result confirmation
	if dh.confirmCand and (low:find("nothing hidden", 1, true)
		or low:find("you reveal", 1, true)
		or txt:find("何も見えませんでした", 1, true)
		or txt:find("隠れているもの", 1, true)
		or txt:find("発見しました", 1, true)
		or txt:find("見つけ出しました", 1, true))
	then
		local px, py, pFacet = GetDHPlayerCoords()
		dh.confirmCand = nil
		FE.TriggerDetectHidden(px, py, pFacet)
	end
end
CharEffect.OnDHTextArrived = FE.OnDHTextArrived

function FE.OnDHSingleLeftClkTarget(objId)
	local tid = tonumber(objId) or 0
	-- BUG-168 / BUG-169 / BUG-171 / BUG-260: Record clicked target & dispatch Zoltraak ONLY when target cursor is active!
	if FE.CastCircle then
		if tid > 0 then
			local hasTgtCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
			if hasTgtCursor then
				FE.CastCircle.lastClickedTargetId = tid
				FE.CastCircle.lastClickedTargetAt = FE.State.clock or 0
				if FE.OnZoltraakTargetDispatched then
					FE.OnZoltraakTargetDispatched(tid, nil)
				end
			end
		else
			FE.CastCircle.lastCancelAt = FE.State.clock or 0
		end
	end

	local dh = FE.DH
	if not dh or FE.Settings.detectHiddenEnabled == false then return end
	if (dh.pendingUntil or 0) <= 0 and not dh.confirmCand then return end
	objId = tonumber(objId) or 0
	dh.pendingUntil = 0
	dh.sawCursor    = false
	dh.confirmCand  = nil
	if objId <= 0 then
		-- Explicit cancel
		return
	end
	local px, py, pFacet = GetDHPlayerCoords()
	local myId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if objId == myId then
		FE.TriggerDetectHidden(px, py, pFacet)
	else
		local cx, cy, f = ResolveDHClickWorldCoords()
		FE.TriggerDetectHidden(cx, cy, f)
	end
end

function FE.OnSkillUsed(skillId, targetType)
	skillId = tonumber(skillId) or -1
	-- Detecting Hidden (14) has no 3D character bend/cast motion; do not lock or cancel user zoom right after DH!
	if skillId >= 0 and skillId ~= FE.SKILL_DETECT_HIDDEN then
		FE.LockZoomForAnimation(1.1, true)
	end
	if skillId ~= FE.SKILL_DETECT_HIDDEN then return end

	local now = FE.State.clock or 0
	-- 0.05s dedup between Hotbar.UseSlot and Interface.SkillUseRequest (SKILL_USE_REQUEST)
	if (now - (FE.DH.lastSkillReqClock or -999)) < 0.05 then
		return
	end
	FE.DH.lastSkillReqClock = now

	-- BUG-301: Arm 12s chest spotlight detection window independently of Ghost Veil tile toggle
	if FE.MarkDetectHiddenSpotlightWindow then
		FE.MarkDetectHiddenSpotlightWindow(false)
	end

	if FE.Settings.detectHiddenEnabled == false then return end

	-- BUG-012: Immediately calibrate camera zoom/tileHalfUI so 1st click is pixel-accurate even when FieldEffects=OFF
	pcall(FE.UpdateCameraAndTileMetrics, 0.05)

	local selfType = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType and SystemData.Hotbar.TargetType.TARGETTYPE_SELF or 1
	if targetType == selfType then
		FE.DH.pendingUntil = 0
		FE.DH.sawCursor    = false
		FE.DH.confirmCand  = nil
		FE.TriggerDetectHidden()
	else
		FE.DH.pendingStart = now
		FE.DH.pendingUntil = now + 8.0
		FE.DH.confirmCand  = nil
		FE.DH.sawCursor    = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
	end
end

function FE.UpdateDetectHidden(dt)
	local dh = FE.DH
	local now = FE.State.clock or 0

	-- 1. Expire unconfirmed candidate (ESC / Right-click cancel -> silent discard, zero ghost dots!)
	if dh.confirmCand and now > (dh.confirmCand.expireAt or 0) then
		dh.confirmCand = nil
	end

	-- 1b. Resolve pending cursor-based Detecting Hidden cast
	if (dh.pendingUntil or 0) > 0 then
		local hasCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
		if now >= dh.pendingUntil then
			dh.pendingUntil = 0
			dh.sawCursor    = false
		elseif hasCursor then
			dh.sawCursor = true
		elseif dh.sawCursor then
			dh.pendingUntil = 0
			dh.sawCursor    = false
			local cx, cy, f, isWorld = ResolveDHClickWorldCoords()
			if (now - (dh.lastLButtonUpAt or -999)) <= 0.12 then
				FE.TriggerDetectHidden(cx, cy, f)
			else
				-- Wait up to 0.75s for L_BUTTON_UP_PROCESSED or DH TEXT_ARRIVED (filters ESC / R-click cancel!)
				dh.confirmCand = { x = cx, y = cy, facet = f, isWorld = isWorld, expireAt = now + 0.75 }
			end
		end
	end

	-- 1c. BUG-232: O(expired) ring-head auto-pruning of 180s-expired DH tiles (O(1) steady-state check!)
	if (dh.markCount or 0) > 0 and dh.headIdx and dh.tailIdx then
		local expiredAny = false
		while dh.headIdx <= dh.tailIdx do
			local hm = dh.markList[dh.headIdx]
			if hm == nil then
				dh.headIdx = dh.headIdx + 1
			elseif hm.expireAt and now >= hm.expireAt then
				dh.markList[dh.headIdx] = nil
				if hm.key and dh.marks[hm.key] == hm then
					dh.marks[hm.key] = nil
				end
				dh.markCount = math.max(0, (dh.markCount or 1) - 1)
				dh.headIdx = dh.headIdx + 1
				expiredAny = true
			else
				break
			end
		end
		if dh.markCount <= 0 then
			dh.markCount = 0
			dh.marks     = {}
			dh.markList  = {}
			dh.headIdx   = 1
			dh.tailIdx   = 0
		end
		if expiredAny and Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshCurrentCategory then
			if DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
				pcall(Artemis.SettingsMenu.RefreshCurrentCategory)
			end
		end
	end

	-- BUG-301: Tick pooled DH chest spotlights independently of Ghost Veil (0.00ms when activeSpotCount == 0)
	if FE.UpdateDetectHiddenChestSpotlights then
		FE.UpdateDetectHiddenChestSpotlights(dt)
	end

	-- 2. Early exit (0.00ms) when disabled or nothing to render
	if FE.Settings.detectHiddenEnabled == false or ((dh.markCount or 0) == 0 and not dh.ripple) then
		if dh.visible then
			if DoesWindowNameExist(FE.DH_OVERLAY_WIN) then
				WindowSetShowing(FE.DH_OVERLAY_WIN, false)
			end
			dh.visible = false
			dh.visibleCount = 0
		end
		return
	end

	local px, py, pFacet = GetDHPlayerCoords()
	if (px == 0 and py == 0) or pFacet < 0 then
		if dh.visible and DoesWindowNameExist(FE.DH_OVERLAY_WIN) then
			WindowSetShowing(FE.DH_OVERLAY_WIN, false)
			dh.visible = false
			dh.visibleCount = 0
		end
		return
	end

	if not FE.EnsureDHOverlay() then return end

	local host = FE.DH_OVERLAY_WIN
	if not dh.visible then
		WindowSetShowing(host, true)
		dh.visible = true
	end

	local centerX, centerY, halfTile = CAM.GetFootCenterUICoords()
	if not centerX or not centerY or not halfTile or halfTile <= 4 then
		local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
		if uiScale <= 0 then uiScale = 1.0 end
		centerX, centerY, halfTile = 960 / uiScale, (540 / uiScale) + 22.0, 22.0
	end
	local zoomScale = Clamp(halfTile / 22.0, 0.65, 1.50)

	-- 3. Animate one-shot Hunter x Hunter "En" (円) expanding aura hemisphere (~2x the 9x9 diamond!)
	local hideNewestSeq = nil
	local newestAlphaMult = 1.0
	if dh.ripple then
		dh.ripple.age = dh.ripple.age + dt
		if dh.ripple.age >= dh.ripple.duration then
			dh.ripple = nil
			dh.rippleLastFrame = -1
			if dh.rippleImg and DoesWindowNameExist(dh.rippleImg) then
				WindowSetShowing(dh.rippleImg, false)
			end
		elseif dh.ripple.facet == pFacet and dh.rippleImg and DoesWindowNameExist(dh.rippleImg) then
			local p = Clamp(dh.ripple.age / dh.ripple.duration, 0.0, 1.0)
			-- Reveal DH-3 brackets right as the 2x En dome reaches full expansion and begins dissipating
			if p < 0.45 then
				hideNewestSeq = dh.castCount
			elseif p < 0.85 then
				newestAlphaMult = Clamp((p - 0.45) / 0.40, 0.0, 1.0)
			end
			local frame = math.min(15, math.floor(p * 16))
			local col = frame % 4
			local row = math.floor(frame / 4)
			-- 7x7 diamond diagonal = 14 * halfTile; En dome visual diameter = ~1.55x of the grid (balanced & screen-friendly)
			local gridSpanPx = (FE.DH_RADIUS_TILES * 2.0 + 1.0) * halfTile * 2.0
			local domePx = Clamp(math.floor(((gridSpanPx * 1.55) / 0.83) * 0.5 + 0.5) * 2, 200, 760)
			local rdx = dh.ripple.x - px
			local rdy = dh.ripple.y - py
			local rx = math.floor(centerX + (rdx - rdy) * halfTile - domePx * 0.50 + 0.5)
			local ry = math.floor(centerY + (rdx + rdy) * halfTile - domePx * 0.57 + 0.5)
			WindowSetDimensions(dh.rippleImg, domePx, domePx)
			WindowClearAnchors(dh.rippleImg)
			WindowAddAnchor(dh.rippleImg, "topleft", host, "topleft", rx, ry)
			if frame ~= dh.rippleLastFrame then
				dh.rippleLastFrame = frame
				DynamicImageSetTexture(dh.rippleImg, "ui_dh_en_dome", col * 256, row * 256)
				if DynamicImageSetTextureDimensions then
					DynamicImageSetTextureDimensions(dh.rippleImg, 256, 256)
				end
				DynamicImageSetTextureScale(dh.rippleImg, 1.0)
			end
			WindowSetTintColor(dh.rippleImg, 255, 255, 255)
			WindowSetAlpha(dh.rippleImg, 0.96)
			WindowSetShowing(dh.rippleImg, true)
		end
	end

	-- 4. Render pooled world-locked static DH Ghost Veil tiles (BUG-230: seamless fill + user opacity 0.15..1.00)
	local used = 0
	if (dh.markCount or 0) > 0 then
		local DH3_FILL = 0.96
		local dotSz = Clamp(math.floor(((halfTile * 2.0) / DH3_FILL) * 0.5 + 0.5) * 2, 18, 96)
		local halfDot = dotSz * 0.5
		local maxPool = FE.DH_MAX_DOT_POOL or 400
		local userOp  = Clamp(tonumber(FE.Settings.dhTileOpacity) or 0.50, 0.15, 1.00)
		local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
		if uiScale <= 0 then uiScale = 1.0 end
		local viewW = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920) / uiScale
		local viewH = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080) / uiScale
		local list    = dh.markList
		local headIdx = dh.headIdx or 1
		local tailIdx = dh.tailIdx or (dh.markCount or 0)
		for i = tailIdx, headIdx, -1 do
			local m = list[i]
			if m and m.facet == pFacet and (not hideNewestSeq or m.castSeq ~= hideNewestSeq) then
				local dx = m.x - px
				local dy = m.y - py
				if math.abs(dx) <= 26 and math.abs(dy) <= 26 then
					local sx = math.floor(centerX + (dx - dy) * halfTile - halfDot + 0.5)
					local sy = math.floor(centerY + (dx + dy) * halfTile - halfDot + 0.5)
					-- True screen-space viewport culling BEFORE consuming a pool slot!
					if sx >= -dotSz and sx <= viewW + dotSz and sy >= -dotSz and sy <= viewH + dotSz then
						used = used + 1
						if used > maxPool then
							used = maxPool
							break
						end
						local dWin = dh.dotPool[used]
						if not dWin then
							dWin = host .. "Dot" .. tostring(used)
							if not DoesWindowNameExist(dWin) then
								pcall(CreateWindowFromTemplate, dWin, "ArtemisFieldSpriteTemplate", host)
							end
							if DoesWindowNameExist(dWin) then
								if WindowSetHandleInput then pcall(WindowSetHandleInput, dWin, false) end
								dh.dotPool[used] = dWin
								dh.dotColorCache[used] = nil
							end
						end
						if dWin and DoesWindowNameExist(dWin) then
							WindowSetDimensions(dWin, dotSz, dotSz)
							WindowClearAnchors(dWin)
							WindowAddAnchor(dWin, "topleft", host, "topleft", sx, sy)
							if dh.dotColorCache[used] ~= m.kind then
								dh.dotColorCache[used] = m.kind
								local texK = (m.kind == "center") and "ui_dh3_center" or ((m.kind == "edge") and "ui_dh3_edge" or "ui_dh3_inner")
								DynamicImageSetTexture(dWin, texK, 0, 0)
								if DynamicImageSetTextureDimensions then
									DynamicImageSetTextureDimensions(dWin, 64, 64)
								end
								DynamicImageSetTextureScale(dWin, 1.0)
								WindowSetTintColor(dWin, 255, 255, 255)
							end
							local baseA = (m.kind == "center") and Clamp(userOp * 1.25, 0.15, 1.00) or userOp
							local aMult = (dh.ripple and m.castSeq == dh.castCount) and newestAlphaMult or 1.0
							local fadeA = 1.0
							if m.expireAt then
								local rem = m.expireAt - now
								local fSec = FE.DH_MARK_FADE_SEC or 10.0
								if rem < fSec then
									fadeA = Clamp(rem / fSec, 0.0, 1.0)
								end
							end
							WindowSetAlpha(dWin, baseA * aMult * fadeA)
							WindowSetShowing(dWin, true)
						end
					end
				end
			end
		end
	end

	dh.visibleCount = used
	for i = used + 1, #dh.dotPool do
		local dWin = dh.dotPool[i]
		if dWin and DoesWindowNameExist(dWin) then
			WindowSetShowing(dWin, false)
		end
	end
end

----------------------------------------------------------------
-- 9.5. Magery 3D Casting Magic Circles (BUG-153 / R-01-261)
--   Frieren-inspired 3-layer parallax 3D circles (EB / FS / EX)
--   Zero-Destroy 6-slot pool (Slot 1 = Self, Slots 2..6 = Other PCs)
----------------------------------------------------------------
local function SnapScreenDir8(sx, sy)
	local mag = math.sqrt(sx * sx + sy * sy)
	if mag < 0.001 then
		return nil
	end
	-- BUG-157: True UO 2:1 Isometric 8-direction quantization (diagonal = +-26.57 deg)
	--   E/W  (pure horizontal): cardinal narrow vertical disk (aspect 0.44 x 1.00)
	--   N/S  (pure vertical):   cardinal 45-deg top-down wide ellipse (aspect 0.98 x 0.72)
	--   SE/NW (ray +-26.6 deg): true 3D oblique '/' plane texture (diag_se, 1.00 x 1.00)
	--   NE/SW (ray -+26.6 deg): true 3D oblique '\' plane texture (diag_ne, 1.00 x 1.00)
	local ang = math.deg(math.atan2(sy, sx))
	local absAng = math.abs(ang)
	if absAng < 14.0 then
		return { dx = 1.0, dy = 0.0, angleDeg = 0.0, projMode = "cardinal", aspectX = 0.44, aspectY = 1.00, frontIsNear = true }
	elseif absAng > 166.0 then
		return { dx = -1.0, dy = 0.0, angleDeg = 180.0, projMode = "cardinal", aspectX = 0.44, aspectY = 1.00, frontIsNear = true }
	elseif ang >= 64.0 and ang <= 116.0 then
		-- BUG-182: Tighten N/S aspect (0.78 x 0.64) to match E/W & diagonal visual volume
		return { dx = 0.0, dy = 1.0, angleDeg = 90.0, projMode = "cardinal", aspectX = 0.78, aspectY = 0.64, frontIsNear = true }
	elseif ang <= -64.0 and ang >= -116.0 then
		return { dx = 0.0, dy = -1.0, angleDeg = -90.0, projMode = "cardinal", aspectX = 0.78, aspectY = 0.64, frontIsNear = false }
	elseif ang > 0 and ang < 64.0 then
		-- SE (screen down-right 2:1)
		return { dx = 0.8944, dy = 0.4472, angleDeg = 26.6, projMode = "diag_se", aspectX = 1.00, aspectY = 1.00, frontIsNear = true }
	elseif ang < -116.0 then
		-- NW (screen up-left 2:1)
		return { dx = -0.8944, dy = -0.4472, angleDeg = -153.4, projMode = "diag_se", aspectX = 1.00, aspectY = 1.00, frontIsNear = false }
	elseif ang < 0 and ang > -64.0 then
		-- NE (screen up-right 2:1)
		return { dx = 0.8944, dy = -0.4472, angleDeg = -26.6, projMode = "diag_ne", aspectX = 1.00, aspectY = 1.00, frontIsNear = false }
	else
		-- SW (screen down-left 2:1)
		return { dx = -0.8944, dy = 0.4472, angleDeg = 153.4, projMode = "diag_ne", aspectX = 1.00, aspectY = 1.00, frontIsNear = true }
	end
end

local function CachePcDirection(mobileId, dir)
	if not mobileId or mobileId == 0 or not dir then return end
	local cc = FE.CastCircle
	if not cc.pcDirCache[mobileId] then
		table.insert(cc.pcDirOrder, mobileId)
		if #cc.pcDirOrder > 64 then
			local oldest = table.remove(cc.pcDirOrder, 1)
			if oldest then cc.pcDirCache[oldest] = nil end
		end
	end
	cc.pcDirCache[mobileId] = dir
end

local function EnsureMageryCastSlot(idx)
	local cc = FE.CastCircle
	local slot = cc.slots[idx]
	if slot and slot.winName and DoesWindowNameExist(slot.winName)
		and DoesWindowNameExist(slot.backName or "")
		and DoesWindowNameExist(slot.frontName or "")
		and DoesWindowNameExist(slot.chargeName or "")
		and DoesWindowNameExist(slot.orbName or "")
	then
		return slot
	end
	local winName    = "ArtemisMageryCastSlot_" .. tostring(idx)
	local floorName  = winName .. "Floor"
	local backName   = winName .. "BackRing"
	local imgName    = winName .. "Circle"
	local frontName  = winName .. "FrontRing"
	local chargeName = winName .. "Charge"
	local orbName    = winName .. "CoreOrb"
	local probeName  = (idx > 1) and ("ArtemisMageryCastProbe_" .. tostring(idx)) or nil

	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
	end
	if DoesWindowNameExist(winName) then
		WindowSetDimensions(winName, 400, 400)
		WindowSetShowing(winName, false)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, winName, false) end
		if Window and Window.Layers and Window.Layers.BACKGROUND then
			pcall(WindowSetLayer, winName, Window.Layers.BACKGROUND)
		end

		local subNodes = { floorName, backName, imgName, frontName, chargeName, orbName }
		for _, node in ipairs(subNodes) do
			if not DoesWindowNameExist(node) then
				pcall(CreateWindowFromTemplate, node, "ArtemisFieldSpriteTemplate", winName)
			end
			if DoesWindowNameExist(node) then
				if WindowSetHandleInput then pcall(WindowSetHandleInput, node, false) end
				WindowSetShowing(node, false)
			end
		end
	end

	if probeName and not DoesWindowNameExist(probeName) then
		pcall(CreateWindowFromTemplate, probeName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(probeName) then
			WindowSetDimensions(probeName, 2, 2)
			WindowSetShowing(probeName, false)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, probeName, false) end
		end
	end

	slot = {
		idx             = idx,
		winName         = winName,
		floorName       = floorName,
		backName        = backName,
		imgName         = imgName,
		frontName       = frontName,
		chargeName      = chargeName,
		orbName         = orbName,
		probeName       = probeName,
		active          = false,
		holding         = false,
		holdAge         = 0.0,
		holdCursorSeen  = false,
		holdGrace       = 0.35,
		holdFireDone    = false,
		fading          = false,
		fadeAge         = 0.0,
		fadeDur         = 0.11,
		mobileId        = 0,
		attachedId      = 0,
		isSelf          = (idx == 1),
		isPreview       = false,
		spellId         = 0,
		spellDef        = nil,
		elapsed         = 0.0,
		duration        = 1.2,
		lastFrame       = -1,
		lastBackFrame   = -1,
		lastFrontFrame  = -1,
		lastChargeFrame = -1,
		lastOrbFrame    = -1,
		lastTex         = nil,
		lastBackTex     = nil,
		lastFrontTex    = nil,
		lastChargeTex   = nil,
		lastAirX        = nil,
		lastAirY        = nil,
		lastProbeX      = nil,
		lastProbeY      = nil,
		dir             = nil,
	}
	cc.slots[idx] = slot
	return slot
end

local function ReleaseMageryCastSlot(slot)
	if not slot then return end
	slot.active          = false
	slot.holding         = false
	slot.holdAge         = 0.0
	slot.holdCursorSeen  = false
	slot.holdFireDone    = false
	slot.fading          = false
	slot.mobileId        = 0
	slot.isPreview       = false
	slot.lastFrame       = -1
	slot.lastBackFrame   = -1
	slot.lastFrontFrame  = -1
	slot.lastChargeFrame = -1
	slot.lastOrbFrame    = -1
	slot.lastProbeX      = nil
	slot.lastProbeY      = nil
	if slot.chargeName and DoesWindowNameExist(slot.chargeName) then
		WindowSetShowing(slot.chargeName, false)
	end
	if slot.orbName and DoesWindowNameExist(slot.orbName) then
		WindowSetShowing(slot.orbName, false)
	end
	if slot.attachedId and slot.attachedId ~= 0 and slot.probeName and DoesWindowNameExist(slot.probeName) then
		pcall(DetachWindowFromWorldObject, slot.attachedId, slot.probeName)
		WindowSetShowing(slot.probeName, false)
	end
	slot.attachedId = 0
	if slot.winName and DoesWindowNameExist(slot.winName) then
		WindowSetShowing(slot.winName, false)
	end
end

function FE.HideAllMageryCastCircles()
	local cc = FE.CastCircle
	for i = 1, FE.MAGERY_CAST_MAX_SLOTS do
		if cc.slots[i] then
			ReleaseMageryCastSlot(cc.slots[i])
		end
	end
	cc.activeCount = 0
end

function FE.UpdateSelfMoveDirection()
	local pl = WindowData and WindowData.PlayerLocation
	if not pl then return end
	local x = tonumber(pl.x)
	local y = tonumber(pl.y)
	if not x or not y then return end
	local cc = FE.CastCircle
	if cc.lastSelfLocX ~= nil and cc.lastSelfLocY ~= nil then
		local dx = x - cc.lastSelfLocX
		local dy = y - cc.lastSelfLocY
		if (dx ~= 0 or dy ~= 0) and math.abs(dx) <= 4 and math.abs(dy) <= 4 then
			-- UO Isometric world -> screen direction: sx = dx - dy, sy = (dx + dy) * 0.5
			local sx = dx - dy
			local sy = (dx + dy) * 0.5
			local snapped = SnapScreenDir8(sx, sy)
			if snapped then
				cc.selfDir = snapped
			end
		end
	end
	cc.lastSelfLocX = x
	cc.lastSelfLocY = y
end

function FE.OnMageryCastStarted(mobileId, spellId, spellName, dur, group)
	local sid = tonumber(spellId) or 0
	-- BUG-178: Low/Mid-Circle Attack Spells (MA/Harm/FB/LT) — silent tracker only (NO cast circle, NO hold circle!)
	local lowDef = FE.LOW_ATTACK_SPELLS and FE.LOW_ATTACK_SPELLS[sid]
	if lowDef then
		local midL = tonumber(mobileId) or 0
		local selfIdL = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		local isSelfL = (group == "self") or (midL ~= 0 and midL == selfIdL)
		if isSelfL and FE.Settings.mageryLowAttackVfxEnabled == true and FE.LowAttack then
			-- BUG-179: Clear any stale EB/FS/EX completion guard so LowAttack dispatch is never stolen
			if FE.CastCircle then
				FE.CastCircle.lastCompletedSpellId = 0
			end
			local nowL = FE.State.clock or 0.0
			local curManaL = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
			local prevLp = FE.LowAttack.pending
			local baseManaL = curManaL
			if prevLp and prevLp.spellId == sid and not prevLp.fired and not prevLp.fizzled and (nowL - (prevLp.startedAt or -999.0)) <= 1.5 then
				baseManaL = math.max(tonumber(prevLp.castPeakMana) or 0, tonumber(prevLp.castStartMana) or 0, curManaL)
			end
			FE.LowAttack.pending = {
				spellId       = sid,
				startedAt     = nowL,
				completedAt   = nil,
				holding       = false,
				cursorSeen    = false,
				fired         = false,
				fizzled       = false,
				castStartMana = baseManaL,
				castPeakMana  = baseManaL,
			}
		end
		return
	end

	local def = FE.MAGERY_CAST_SPELLS[sid]
	if not def then return end

	if def.isGroundEQ then
		if FE.Settings.earthquakeEnabled ~= true then return end
	else
		if FE.Settings.mageryCastCircleEnabled ~= true then return end
	end

	-- PC only (self or player/otherPc); explicitly exclude NPCs / monsters (BUG-159)
	if group ~= "self" and group ~= "player" and group ~= "otherPc" then return end

	local mid = tonumber(mobileId) or 0
	local selfId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local isSelf = (group == "self") or (mid ~= 0 and mid == selfId)
	if not isSelf and mid == 0 then return end

	local slot = nil
	if isSelf then
		slot = EnsureMageryCastSlot(1)
	else
		-- Reuse existing slot for same mobileId, or find a free/oldest slot in 2..MAX
		local cc = FE.CastCircle
		local freeIdx = nil
		local oldestIdx = 2
		local oldestAge = -1
		for i = 2, FE.MAGERY_CAST_MAX_SLOTS do
			local s = cc.slots[i]
			if s and s.active and s.mobileId == mid then
				slot = s
				break
			elseif not s or not s.active then
				if not freeIdx then freeIdx = i end
			elseif (s.elapsed or 0) > oldestAge then
				oldestAge = s.elapsed or 0
				oldestIdx = i
			end
		end
		if not slot then
			slot = EnsureMageryCastSlot(freeIdx or oldestIdx)
		end
	end

	if not slot or not slot.winName or not DoesWindowNameExist(slot.winName) then return end

	if slot.attachedId ~= 0 and slot.attachedId ~= mid and slot.probeName and DoesWindowNameExist(slot.probeName) then
		pcall(DetachWindowFromWorldObject, slot.attachedId, slot.probeName)
		slot.attachedId = 0
	end

	slot.active         = true
	slot.holding        = false
	slot.holdAge        = 0.0
	slot.holdCursorSeen = false
	slot.holdFireDone   = false
	slot.fading         = false
	slot.fizzled        = false
	slot.eqShockFired   = false
	slot.fadeAge        = 0.0
	local initMana = isSelf and ((WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0) or 0
	slot.castStartMana  = initMana
	slot.castPeakMana   = initMana
	slot.prevTickMana   = initMana
	slot.manaSpentAt    = nil
	slot.targetMetaTT   = 0
	slot.targetMetaId   = 0
	if isSelf and FE.CastCircle then
		local cc0 = FE.CastCircle
		cc0.lastCompletedFireDone = false
		if cc0.lastSpellMetaId == sid and ((FE.State.clock or 0.0) - (cc0.lastSpellMetaAt or -999.0)) <= 2.5 then
			slot.targetMetaTT = tonumber(cc0.lastSpellMetaTT) or 0
			slot.targetMetaId = tonumber(cc0.lastSpellMetaTgtId) or 0
		end
	end
	slot.mobileId     = isSelf and selfId or mid
	slot.isSelf       = isSelf
	slot.isPreview    = false
	slot.spellId      = sid
	slot.spellDef     = def
	slot.elapsed      = 0.0
	slot.duration     = Clamp(tonumber(dur) or (def.isGroundEQ and 3.75 or 1.25), 0.35, 5.0)
	slot.lastFrame    = -1
	slot.lastProbeX   = nil
	slot.lastProbeY   = nil

	if isSelf then
		slot.dir = FE.CastCircle.selfDir
	else
		slot.dir = FE.CastCircle.pcDirCache[mid] or { dx = 0.8944, dy = 0.4472, angleDeg = 26.6, projMode = "diag_se", aspectX = 1.00, aspectY = 1.00, frontIsNear = true }
		if slot.probeName and DoesWindowNameExist(slot.probeName) and slot.attachedId ~= mid then
			WindowSetShowing(slot.probeName, true)
			pcall(AttachWindowToWorldObject, mid, slot.probeName)
			slot.attachedId = mid
		end
	end
	FE.CastCircle.activeCount = math.max(1, FE.CastCircle.activeCount or 0)
end

-- BUG-161: Suppress EQ shockwave & collapse charge circle immediately on Fizzle
function FE.OnMageryCastFizzled(mobileId)
	local mid = tonumber(mobileId) or 0
	local selfId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local isSelf = (mid ~= 0 and mid == selfId)
	if isSelf and FE.LowAttack and FE.LowAttack.pending then
		FE.LowAttack.pending.fizzled = true
		FE.LowAttack.pending.holding = false
	end
	if isSelf and FE.MeteorSwarm and FE.MeteorSwarm.pending then
		FE.MeteorSwarm.pending.fizzled = true
	end
	local cc = FE.CastCircle
	if isSelf then
		cc.lastCompletedSpellId = 0
	end
	for i = 1, FE.MAGERY_CAST_MAX_SLOTS do
		local slot = cc.slots[i]
		if slot and slot.active and not slot.isPreview then
			if (isSelf and slot.isSelf) or (mid ~= 0 and slot.mobileId == mid) then
				slot.fizzled = true
				slot.holding = false
				if not slot.fading then
					slot.fading  = true
					slot.fadeAge = 0.0
					slot.fadeDur = 0.11
				end
			end
		end
	end
end

function FE.OnMageryCastEnded(mobileId, spellId, reason, group)
	local mid = tonumber(mobileId) or 0
	local selfId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local isSelf = (group == "self") or (mid ~= 0 and mid == selfId)
	-- BUG-178: Mark silent low-circle spell tracker as ready for target release
	local sidEnd = tonumber(spellId) or 0
	if isSelf and FE.LowAttack and FE.LowAttack.pending and not FE.LowAttack.pending.fizzled then
		local lp = FE.LowAttack.pending
		if sidEnd == 0 or lp.spellId == sidEnd then
			lp.holding     = true
			lp.completedAt = FE.State.clock or 0.0
			if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
				lp.cursorSeen = true
			end
		end
	end
	local cc = FE.CastCircle
	for i = 1, FE.MAGERY_CAST_MAX_SLOTS do
		local slot = cc.slots[i]
		if slot and slot.active and not slot.isPreview then
			if (isSelf and slot.isSelf) or (mid ~= 0 and slot.mobileId == mid) then
				-- BUG-161: Fire Earthquake shockwave strictly on normal cast completion (never on Fizzle!)
				if slot.isSelf and slot.spellDef and slot.spellDef.isGroundEQ and not slot.fizzled and not slot.eqShockFired then
					slot.eqShockFired = true
					local eqTiles = FE.GetEarthquakeRadiusTiles()
					FE.TriggerAoE(eqTiles, "PHYSICAL", string.format("EARTHQUAKE (%dマス)", eqTiles), true, false)
				-- BUG-168 / BUG-170 / BUG-171: Self EB / FS / EX transitions seamlessly into Target-Hold (Plan A) with 1.50s server-latency grace!
				elseif slot.isSelf and slot.spellDef and not slot.spellDef.isGroundEQ and not slot.fizzled and FE.Settings.mageryZoltraakEnabled == true then
					cc.lastCompletedSpellId  = slot.spellId
					cc.lastCompletedAt       = FE.State.clock or 0.0
					cc.lastCompletedAirX     = slot.lastAirX
					cc.lastCompletedAirY     = slot.lastAirY
					cc.lastCompletedFireDone = false
					if not slot.holding then
						slot.holding        = true
						slot.holdAge        = 0.0
						slot.holdGrace      = 1.50
						slot.holdFireDone   = false
						slot.holdCursorSeen = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
					end
				end
				if not slot.holding and not slot.fading then
					slot.fading  = true
					slot.fadeAge = 0.0
					slot.fadeDur = 0.11
				end
			end
		end
	end
end

function FE.PreviewMageryCastCircle(spellKeyOrId)
	local sid = tonumber(spellKeyOrId)
	if not sid and type(spellKeyOrId) == "string" then
		sid = FE.MAGERY_CAST_KEY_TO_ID[string.upper(spellKeyOrId)]
	end
	local def = FE.MAGERY_CAST_SPELLS[sid or 42] or FE.MAGERY_CAST_SPELLS[42]
	local slot = EnsureMageryCastSlot(1)
	if not slot or not slot.winName or not DoesWindowNameExist(slot.winName) then return end

	FE.UpdateSelfMoveDirection()
	slot.active         = true
	slot.holding        = false
	slot.holdAge        = 0.0
	slot.holdCursorSeen = false
	slot.holdFireDone   = false
	slot.fading         = false
	slot.fizzled        = false
	slot.eqShockFired   = false
	slot.fadeAge        = 0.0
	slot.mobileId       = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	slot.isSelf         = true
	slot.isPreview      = true
	slot.spellId        = sid or 42
	slot.spellDef       = def
	slot.elapsed        = 0.0
	slot.duration       = def.isGroundEQ and 1.45 or 1.05
	slot.lastFrame      = -1
	slot.dir            = FE.CastCircle.selfDir
	FE.CastCircle.activeCount = math.max(1, FE.CastCircle.activeCount or 0)
end

-- BUG-161: 2-stage EQ Preview (1.45s Foot Charge Circle -> Real-Range Ground Shockwave)
function FE.PreviewEarthquakeSequence()
	FE.PreviewMageryCastCircle(FE.SPELL_EARTHQUAKE)
end

function FE.UpdateMageryCastCircles(dt)
	local cc = FE.CastCircle
	if FE.Settings.mageryCastCircleEnabled ~= true and FE.Settings.earthquakeEnabled ~= true then
		if cc.activeCount > 0 then
			-- Allow preview to keep playing even if toggles are OFF, hide non-preview slots
			local anyPreview = false
			for i = 1, FE.MAGERY_CAST_MAX_SLOTS do
				local s = cc.slots[i]
				if s and s.active then
					if s.isPreview then
						anyPreview = true
					else
						ReleaseMageryCastSlot(s)
					end
				end
			end
			if not anyPreview then
				cc.activeCount = 0
				return
			end
		else
			return
		end
	end

	local rootScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rootScale <= 0.05 then rootScale = 1.0 end
	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	-- BUG-154: Full camera-zoom tracking (~1.5x character height across entire zoom range)
	-- tileHalfUI ≈ 13 (max zoom-out -> 104px) .. 22 (default -> 176px) .. 38 (max zoom-in -> 304px)
	local baseCirclePx = Clamp(tileHalfUI * 8.0, 76, 360)
	local alive = 0

	-- BUG-170 / BUG-171: Late-cursor resurrection guard (if server target cursor arrives up to 1.80s after cast bar ended)
	if FE.Settings.mageryZoltraakEnabled == true and (cc.lastCompletedSpellId or 0) > 0 and not cc.lastCompletedFireDone then
		local nowClk = FE.State.clock or 0.0
		local curTargetCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
		if curTargetCursor and (nowClk - (cc.lastCompletedAt or -999.0)) <= 1.80 then
			local s1 = EnsureMageryCastSlot(1)
			if s1 and (not s1.active or (s1.fading and not s1.holding)) and not s1.isPreview and not s1.fizzled and not s1.holdFireDone then
				local defRes = FE.MAGERY_CAST_SPELLS[cc.lastCompletedSpellId]
				if defRes and not defRes.isGroundEQ then
					s1.active         = true
					s1.holding        = true
					s1.holdAge        = 0.0
					s1.holdGrace      = 1.50
					s1.holdCursorSeen = true
					s1.holdFireDone   = false
					s1.fading         = false
					s1.fizzled        = false
					s1.spellId        = cc.lastCompletedSpellId
					s1.spellDef       = defRes
					s1.isSelf         = true
					s1.isPreview      = false
					s1.dir            = cc.selfDir
					s1.lastAirX       = cc.lastCompletedAirX or s1.lastAirX
					s1.lastAirY       = cc.lastCompletedAirY or s1.lastAirY
					cc.activeCount    = math.max(1, cc.activeCount or 0)
				end
			end
		elseif (nowClk - (cc.lastCompletedAt or -999.0)) > 4.80 then
			cc.lastCompletedSpellId = 0
		end
	end

	for i = 1, FE.MAGERY_CAST_MAX_SLOTS do
		local slot = cc.slots[i]
		if slot and slot.active and slot.spellDef and DoesWindowNameExist(slot.winName) then
			slot.elapsed = slot.elapsed + dt

			-- BUG-176: Track peak & per-tick mana throughout casting/hold so high Mana Regen never masks spell mana spend
			local tickManaNow = 0
			local tickManaStepDrop = 0
			if slot.isSelf and not slot.isPreview and not slot.fading then
				tickManaNow = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
				if tickManaNow > (slot.castPeakMana or 0) then
					slot.castPeakMana = tickManaNow
				end
				if (slot.prevTickMana or 0) > 0 and tickManaNow < slot.prevTickMana then
					tickManaStepDrop = slot.prevTickMana - tickManaNow
				end
				slot.prevTickMana = tickManaNow
			end

			-- BUG-171: Pre-attach target probe during late cast (>=70%) & Hold REGARDLESS of curCursor (supports C++ native auto-target!)
			if slot.isSelf and not slot.isPreview and not slot.fading and slot.spellDef and not slot.spellDef.isGroundEQ then
				local castProg0 = Clamp(slot.elapsed / math.max(0.15, slot.duration), 0.0, 1.0)
				if slot.holding or castProg0 >= 0.70 then
					local nowClkP = FE.State.clock or 0.0
					local myIdP = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
					local hovIdP = (WindowData and WindowData.ItemProperties and tonumber(WindowData.ItemProperties.CurrentHover)) or 0
					if hovIdP <= 0 and ObjectHandleWindow and tonumber(ObjectHandleWindow.mouseOverId) then
						hovIdP = tonumber(ObjectHandleWindow.mouseOverId) or 0
					end
					if hovIdP > 0 and hovIdP ~= myIdP then
						cc.lastHoverMobId = hovIdP
						cc.lastHoverMobAt = nowClkP
						if FE.EnsureTargetProbeAttached then
							FE.EnsureTargetProbeAttached(hovIdP)
						end
					else
						local autoPref = (tonumber(slot.targetMetaId) or 0)
						local curTgtP = (autoPref > 0 and autoPref ~= myIdP) and autoPref
							or ((WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0)
						if curTgtP > 0 and curTgtP ~= myIdP and FE.EnsureTargetProbeAttached then
							FE.EnsureTargetProbeAttached(curTgtP)
						end
					end
				end
			end

			-- BUG-168 / BUG-171: Handle Target-Hold (Plan A) & Spell-Release (Plan 2) state transitions
			if slot.holding and not slot.fading then
				slot.holdAge = (slot.holdAge or 0.0) + dt
				if slot.isPreview then
					-- Preview: 0.62s Hold (Plan A) -> fire Plan 2 ~5 tiles forward along facing dir!
					if slot.holdAge >= 0.62 then
						if not slot.holdFireDone and FE.TriggerZoltraakFire then
							slot.holdFireDone = true
							local dirP = slot.dir or cc.selfDir
							local sxP = slot.lastAirX or ((select(1, FE.GetFootCenterUICoords())) or 960)
							local syP = slot.lastAirY or ((select(2, FE.GetFootCenterUICoords())) or 540)
							local fireDist = Clamp(tileHalfUI * 11.5, 160, 420)
							local exP = sxP + (dirP.dx or 0.8944) * fireDist
							local eyP = syP + (dirP.dy or 0.4472) * fireDist * ((math.abs(dirP.dy or 0) >= 0.90) and 0.82 or 1.0)
							FE.TriggerZoltraakFire(slot.spellId, sxP, syP, exP, eyP, 0, true)
						end
						slot.holding = false
						slot.fading  = true
						slot.fadeAge = 0.0
						slot.fadeDur = 0.14
					end
				else
					local curCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
					local hpCur = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentHealth)) or 1
					local nowClk = FE.State.clock or 0.0
					if curCursor then
						slot.holdCursorSeen = true
					end

					-- BUG-171 / BUG-174 / BUG-176 Path C: C++ Native Auto-Target detection (peak + instant mana drop, LMC 40% + high MR safe)
					-- Require real spell mana drop (EB/EX >= 6, FS >= 12) so Bard Mastery upkeep (-1..-5) never triggers false fire,
					-- and skip Path C when slot was cast with TARGETTYPE_CURSOR (manual cursor / out-of-range fallback).
					local ttCursorVal = (SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType and SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR) or 2
					if not slot.holdCursorSeen and not slot.holdFireDone and not curCursor and not slot.fizzled and (tonumber(slot.targetMetaTT) or 0) ~= ttCursorVal then
						local curMana = (tickManaNow > 0) and tickManaNow or ((WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0)
						local peakMana = math.max(slot.castPeakMana or 0, slot.castStartMana or 0)
						local minManaDrop = (slot.spellId == 51) and 12 or 6
						local peakDrop = (peakMana > 0) and (peakMana - curMana) or 0
						if peakDrop >= minManaDrop or tickManaStepDrop >= minManaDrop then
							if not slot.manaSpentAt then
								slot.manaSpentAt = nowClk
							elseif (nowClk - slot.manaSpentAt) >= 0.06 then
								local myIdA = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
								local autoTgtId = (tonumber(slot.targetMetaId) or 0)
								if autoTgtId <= 0 or autoTgtId == myIdA then
									if WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget then
										autoTgtId = tonumber(WindowData.CurrentTarget.TargetId) or 0
									end
								end
								if autoTgtId > 0 and autoTgtId ~= myIdA then
									local distOk = true
									if GetDistanceFromPlayer then
										local okD, dTiles = pcall(GetDistanceFromPlayer, autoTgtId)
										if okD and tonumber(dTiles) and tonumber(dTiles) > 12 then
											distOk = false
										end
									end
									if distOk and FE.FireZoltraakForSlot then
										FE.FireZoltraakForSlot(slot.spellId, slot, autoTgtId, false)
									end
								end
							end
						end
					end

					if slot.holding and not slot.fading then
						if hpCur <= 0 or slot.holdAge >= 30.0 or (not slot.holdCursorSeen and slot.holdAge >= (slot.holdGrace or 1.50)) then
							-- Dead, timeout, or cursor never appeared -> fade silently without firing
							slot.holding = false
							slot.fading  = true
							slot.fadeAge = 0.0
							slot.fadeDur = 0.12
						elseif slot.holdCursorSeen and not curCursor then
							-- Path A: Target cursor just released (true -> false)! Check cancel vs actual fire
							local cancelled = ((nowClk - (cc.lastCancelAt or -999.0)) <= 0.30) or (slot.fizzled == true)
							if not cancelled and FE.FireZoltraakForSlot then
								FE.FireZoltraakForSlot(slot.spellId, slot, 0, false)
							else
								cc.lastCompletedSpellId = 0
								slot.holding = false
								slot.fading  = true
								slot.fadeAge = 0.0
								slot.fadeDur = 0.14
							end
						end
					end
				end
			elseif not slot.fading and slot.isSelf and not slot.isPreview and not slot.fizzled and not slot.eqShockFired
				and slot.spellDef and slot.spellDef.isGroundEQ and (slot.elapsed or 0) >= 2.20
				and (slot.castStartMana or 0) > 0
				and ((slot.castStartMana - ((WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or slot.castStartMana)) >= 24) then
				-- BUG-175: Zero-delay EQ shockwave trigger on mana consumption (base 50 mana -> >=24 drop with LMC)
				slot.eqShockFired = true
				local eqTiles = FE.GetEarthquakeRadiusTiles()
				FE.TriggerAoE(eqTiles, "PHYSICAL", string.format("EARTHQUAKE (%dマス)", eqTiles), true, false)
				slot.fading  = true
				slot.fadeAge = 0.0
				slot.fadeDur = 0.11
			elseif not slot.fading and slot.elapsed >= (slot.duration + (slot.isPreview and 0.0 or 0.30)) then
				if slot.isPreview and slot.spellDef and slot.spellDef.isGroundEQ and not slot.eqShockFired and not slot.fizzled then
					slot.eqShockFired = true
					local eqTiles = FE.GetEarthquakeRadiusTiles()
					FE.TriggerAoE(eqTiles, "PHYSICAL", string.format("EARTHQUAKE (%dマス)", eqTiles), true, true)
					slot.fading  = true
					slot.fadeAge = 0.0
					slot.fadeDur = 0.11
				elseif slot.isPreview and slot.spellDef and not slot.spellDef.isGroundEQ then
					-- Preview EB/FS/EX: enter Hold (Plan A) for 0.62s before firing Plan 2!
					slot.holding        = true
					slot.holdAge        = 0.0
					slot.holdFireDone   = false
					slot.holdCursorSeen = true
				elseif slot.isSelf and not slot.isPreview and slot.spellDef and not slot.spellDef.isGroundEQ and not slot.fizzled
					and FE.Settings.mageryZoltraakEnabled == true
					and (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
				then
					slot.holding        = true
					slot.holdAge        = 0.0
					slot.holdFireDone   = false
					slot.holdCursorSeen = true
				else
					slot.fading  = true
					slot.fadeAge = 0.0
					slot.fadeDur = 0.11
				end
			end

			if slot.fading then
				slot.fadeAge = slot.fadeAge + dt
				if slot.fadeAge >= slot.fadeDur then
					ReleaseMageryCastSlot(slot)
				end
			end

			if slot.active then
				-- Resolve caster foot position in UI coordinates
				local footX, footY = nil, nil
				if slot.isSelf then
					footX, footY = FE.GetFootCenterUICoords()
					slot.dir = cc.selfDir
				elseif slot.probeName and DoesWindowNameExist(slot.probeName) then
					local px, py = WindowGetScreenPosition(slot.probeName)
					if px and py and (px ~= 0 or py ~= 0) then
						local ux = px / rootScale
						local uy = py / rootScale
						-- Track movement vector of other PC if they moved >= 4px
						if slot.lastProbeX and slot.lastProbeY then
							local mdx = ux - slot.lastProbeX
							local mdy = uy - slot.lastProbeY
							if (mdx * mdx + mdy * mdy) >= 16.0 then
								local snapped = SnapScreenDir8(mdx, mdy)
								if snapped then
									slot.dir = snapped
									CachePcDirection(slot.mobileId, snapped)
								end
							end
						end
						slot.lastProbeX = ux
						slot.lastProbeY = uy
						footX = ux
						footY = uy + tileHalfUI * 0.55
					end
				end

				if footX and footY then
					alive = alive + 1
					local dir = slot.dir or cc.selfDir
					local prog = Clamp(slot.elapsed / math.max(0.15, slot.duration), 0.0, 1.0)

					-- 1) Scale & Alpha envelope (refined translucent arcane light):
					--    0.00..0.12s expand -> steady spin -> 85..100% completion flash -> fade collapse
					local scaleMul = 1.0
					local alphaVal = 0.86
					local tintBoost = 255
					if slot.fading then
						local ft = Clamp(slot.fadeAge / math.max(0.05, slot.fadeDur), 0.0, 1.0)
						scaleMul = 1.05 * (1.0 - ft * 0.72)
						alphaVal = 0.86 * (1.0 - ft)
					elseif slot.holding then
						-- BUG-168 (Hold Plan A): Compact 0.85x tightened circle with tense high-energy pulse
						local hPulse = 0.025 * math.sin((slot.holdAge or 0.0) * 14.0)
						scaleMul = 0.85 + hPulse
						alphaVal = 0.94
					elseif slot.elapsed < 0.12 then
						local et = slot.elapsed / 0.12
						local ease = 1.0 - (1.0 - et) * (1.0 - et)
						scaleMul = 0.38 + 0.62 * ease
						alphaVal = 0.86 * ease
					elseif prog >= 0.85 then
						local ft = (prog - 0.85) / 0.15
						scaleMul = 1.0 + 0.07 * math.sin(ft * math.pi)
						alphaVal = 0.86 + 0.10 * ft
					end

					local projMode = dir.projMode or "cardinal"
					local aspectX = tonumber(dir.aspectX) or 1.00
					local aspectY = tonumber(dir.aspectY) or 1.00
					local frontIsNear = (dir.frontIsNear ~= false)

					-- BUG-161 / BUG-162 / BUG-163: Earthquake (spellId 57) Phase 3 Plan A
					--   Twin-Tier Vertical 3D Rune Cage:
					--     Layer 1 (floorName)  : Molten Ground Glare
					--     Layer 2 (backName)   : 4 Vertical Light Pillars + Helical Floating Rune Trails
					--     Layer 3 (imgName)    : Bottom Grand 8th-Circle Isometric Earth Magic Circle
					--     Layer 4 (frontName)  : Overhead Counter-Rotating Canopy Magic Circle (zoom-tracked lift)
					--     Layer 5 (chargeName) : 45-deg Horizontal Ground Leyline Energy Convergence (2.30x -> 1.15x)
					if slot.spellDef.isGroundEQ then
						local eqSize = Clamp(tileHalfUI * 12.2 * scaleMul, 144, 520)
						eqSize = math.floor(eqSize * 0.5 + 0.5) * 2
						-- BUG-164: Raise canopyLiftY (~1.52x) so top & bottom circles cleanly separate with tall vertical pillars
						local canopyLiftY = math.floor(tileHalfUI * 7.3 * scaleMul + 0.5)
						local eqHostW = math.max(math.floor(eqSize * 2.45 + 0.5), 380)
						local eqHostH = math.max(math.floor(eqSize * 2.50 + canopyLiftY * 2.15 + 0.5), 560)
						-- Anchor cleanly under character / mount feet (footY - tileHalfUI * 0.75)
						local eqX = math.floor(footX + 0.5)
						local eqY = math.floor(footY - tileHalfUI * 0.75 + 0.5)
						WindowSetDimensions(slot.winName, eqHostW, eqHostH)
						WindowClearAnchors(slot.winName)
						WindowAddAnchor(slot.winName, "topleft", "Root", "center", eqX, eqY)

						local gc = slot.spellDef.glow
						local frameIdx = math.floor(slot.elapsed * 16.0) % 16
						local revF = (15 - frameIdx) % 16

						-- 0..18%: Bottom circle opens -> 4 light pillars rise -> overhead canopy unfolds
						local growT = Clamp(prog / 0.18, 0.0, 1.0)
						local growEase = 1.0 - (1.0 - growT) * (1.0 - growT)
						local canopyT = Clamp((prog - 0.05) / 0.14, 0.0, 1.0)
						local canopyEase = 1.0 - (1.0 - canopyT) * (1.0 - canopyT)
						local peakMix = (prog >= 0.85) and Clamp((prog - 0.85) / 0.15, 0.0, 1.0) or 0.0

						-- Layer 1: Molten Ground Glare
						if slot.floorName and DoesWindowNameExist(slot.floorName) then
							local flW = math.floor(eqSize * 1.04)
							local flH = math.floor(eqSize * 0.58)
							WindowSetDimensions(slot.floorName, flW, flH)
							WindowClearAnchors(slot.floorName)
							WindowAddAnchor(slot.floorName, "center", slot.winName, "center", 0, 0)
							DynamicImageSetTexture(slot.floorName, "artemis_cast_floor_glow", 0, 0)
							if DynamicImageSetTextureDimensions then
								DynamicImageSetTextureDimensions(slot.floorName, 256, 256)
							end
							DynamicImageSetTextureScale(slot.floorName, 1.0)
							WindowSetTintColor(slot.floorName, 255, 92, 32)
							WindowSetAlpha(slot.floorName, Clamp(alphaVal * (0.48 + 0.16 * peakMix), 0.0, 1.0))
							WindowSetShowing(slot.floorName, true)
						end

						-- Layer 2: Middle 4 Vertical Light Pillars + Helical Floating Rune Trails
						if slot.backName and DoesWindowNameExist(slot.backName) then
							local fullPillarH = math.max(96, math.floor((canopyLiftY / 0.60) * 0.5 + 0.5) * 2)
							local pillarFrac = 0.18 + 0.82 * growEase
							local curPillarH = math.max(36, math.floor((fullPillarH * pillarFrac) * 0.5 + 0.5) * 2)
							local pillarCenterY = -math.floor(canopyLiftY * 0.50 * pillarFrac + 0.5)
							WindowSetDimensions(slot.backName, eqSize, curPillarH)
							WindowClearAnchors(slot.backName)
							WindowAddAnchor(slot.backName, "center", slot.winName, "center", 0, pillarCenterY)
							if slot.lastBackFrame ~= frameIdx or slot.lastBackTex ~= "artemis_eq_pillar_cage" then
								DynamicImageSetTexture(slot.backName, "artemis_eq_pillar_cage", (frameIdx % 4) * 256, math.floor(frameIdx / 4) * 256)
								if DynamicImageSetTextureDimensions then
									DynamicImageSetTextureDimensions(slot.backName, 256, 256)
								end
								DynamicImageSetTextureScale(slot.backName, 1.0)
								slot.lastBackFrame = frameIdx
								slot.lastBackTex = "artemis_eq_pillar_cage"
							end
							if DynamicImageSetRotation then DynamicImageSetRotation(slot.backName, 0) end
							WindowSetTintColor(slot.backName, 255, 255, 255)
							WindowSetAlpha(slot.backName, Clamp(alphaVal * (0.88 + 0.12 * peakMix), 0.0, 1.0))
							WindowSetShowing(slot.backName, true)
						end

						-- Layer 3: Bottom Grand 8th-Circle Isometric Earth Magic Circle
						if DoesWindowNameExist(slot.imgName) then
							WindowSetDimensions(slot.imgName, eqSize, eqSize)
							WindowClearAnchors(slot.imgName)
							WindowAddAnchor(slot.imgName, "center", slot.winName, "center", 0, 0)
							if slot.lastFrame ~= frameIdx or slot.lastTex ~= slot.spellDef.tex then
								DynamicImageSetTexture(slot.imgName, slot.spellDef.tex, (frameIdx % 4) * 256, math.floor(frameIdx / 4) * 256)
								if DynamicImageSetTextureDimensions then
									DynamicImageSetTextureDimensions(slot.imgName, 256, 256)
								end
								DynamicImageSetTextureScale(slot.imgName, 1.0)
								slot.lastFrame = frameIdx
								slot.lastTex = slot.spellDef.tex
							end
							if DynamicImageSetRotation then DynamicImageSetRotation(slot.imgName, 0) end
							local eqAlpha = Clamp((prog >= 0.85 and (alphaVal + 0.12) or alphaVal), 0.0, 1.0)
							WindowSetTintColor(slot.imgName, 255, 255, 255)
							WindowSetAlpha(slot.imgName, eqAlpha)
							WindowSetShowing(slot.imgName, true)
						end

						-- Layer 4: Top Overhead Counter-Rotating Canopy Magic Circle
						if slot.frontName and DoesWindowNameExist(slot.frontName) then
							if canopyEase > 0.02 then
								local canopySz = math.max(72, math.floor((eqSize * 0.94 * (0.30 + 0.70 * canopyEase)) * 0.5 + 0.5) * 2)
								WindowSetDimensions(slot.frontName, canopySz, canopySz)
								WindowClearAnchors(slot.frontName)
								WindowAddAnchor(slot.frontName, "center", slot.winName, "center", 0, -canopyLiftY)
								if slot.lastFrontFrame ~= revF or slot.lastFrontTex ~= "artemis_eq_charge_circle" then
									DynamicImageSetTexture(slot.frontName, "artemis_eq_charge_circle", (revF % 4) * 256, math.floor(revF / 4) * 256)
									if DynamicImageSetTextureDimensions then
										DynamicImageSetTextureDimensions(slot.frontName, 256, 256)
									end
									DynamicImageSetTextureScale(slot.frontName, 1.0)
									slot.lastFrontFrame = revF
									slot.lastFrontTex = "artemis_eq_charge_circle"
								end
								if DynamicImageSetRotation then DynamicImageSetRotation(slot.frontName, 0) end
								local cgR = 255
								local cgG = math.floor(234 + 21 * peakMix + 0.5)
								local cgB = math.floor(196 + 59 * peakMix + 0.5)
								WindowSetTintColor(slot.frontName, cgR, cgG, cgB)
								WindowSetAlpha(slot.frontName, Clamp(alphaVal * canopyEase * (0.90 + 0.10 * peakMix), 0.0, 1.0))
								WindowSetShowing(slot.frontName, true)
							else
								WindowSetShowing(slot.frontName, false)
							end
						end

						-- Layer 5: 45-deg Horizontal Ground Leyline Energy Convergence (2.25x -> 1.15x + Peak Flash)
						if slot.chargeName and DoesWindowNameExist(slot.chargeName) then
							local chAlpha = 0.0
							local chScale = 2.25
							local whiteMix = 0.0
							if slot.fading then
								local ft = Clamp(slot.fadeAge / math.max(0.05, slot.fadeDur), 0.0, 1.0)
								chAlpha = 0.95 * (1.0 - ft)
								chScale = 1.15 * (1.0 - ft * 0.60)
								whiteMix = 0.85
							elseif prog >= 0.85 then
								local pt = (prog - 0.85) / 0.15
								chAlpha = 0.96 + 0.04 * pt
								chScale = 1.72 - 0.57 * pt
								whiteMix = 0.85 * pt
							elseif prog >= 0.28 then
								local mt = (prog - 0.28) / 0.57
								chAlpha = 0.88 + 0.08 * mt
								chScale = 2.18 - 0.46 * mt
							elseif prog >= 0.14 then
								local rt = (prog - 0.14) / 0.14
								chAlpha = 0.88 * rt
								chScale = 2.30 - 0.12 * rt
							end

							if chAlpha > 0.02 then
								local chFrame = math.floor(slot.elapsed * 20.0) % 16
								local chSz = math.max(120, math.floor((eqSize * chScale) * 0.5 + 0.5) * 2)
								WindowSetDimensions(slot.chargeName, chSz, chSz)
								WindowClearAnchors(slot.chargeName)
								WindowAddAnchor(slot.chargeName, "center", slot.winName, "center", 0, 0)
								if slot.lastChargeFrame ~= chFrame or slot.lastChargeTex ~= "artemis_eq_charge_stream" then
									DynamicImageSetTexture(slot.chargeName, "artemis_eq_charge_stream", (chFrame % 4) * 256, math.floor(chFrame / 4) * 256)
									if DynamicImageSetTextureDimensions then
										DynamicImageSetTextureDimensions(slot.chargeName, 256, 256)
									end
									DynamicImageSetTextureScale(slot.chargeName, 1.0)
									slot.lastChargeFrame = chFrame
									slot.lastChargeTex = "artemis_eq_charge_stream"
								end
								if DynamicImageSetRotation then DynamicImageSetRotation(slot.chargeName, 0) end
								local cr = math.floor(gc.r + (255 - gc.r) * whiteMix + 0.5)
								local cg = math.floor(gc.g + (255 - gc.g) * whiteMix + 0.5)
								local cb = math.floor(gc.b + (255 - gc.b) * whiteMix + 0.5)
								WindowSetTintColor(slot.chargeName, cr, cg, cb)
								WindowSetAlpha(slot.chargeName, Clamp(chAlpha, 0.0, 1.0))
								WindowSetShowing(slot.chargeName, true)
							else
								WindowSetShowing(slot.chargeName, false)
							end
						end
						if slot.orbName and DoesWindowNameExist(slot.orbName) then
							WindowSetShowing(slot.orbName, false)
						end
						WindowSetShowing(slot.winName, true)
					else
					local mainTex   = slot.spellDef.tex
					local subTex    = "artemis_cast_subring"
					local chargeTex = "artemis_cast_charge"
					if projMode == "diag_se" then
						mainTex   = slot.spellDef.texSe or slot.spellDef.tex
						subTex    = "artemis_cast_subring_se"
						chargeTex = "artemis_cast_charge_se"
					elseif projMode == "diag_ne" then
						mainTex   = slot.spellDef.texNe or slot.spellDef.tex
						subTex    = "artemis_cast_subring_ne"
						chargeTex = "artemis_cast_charge_ne"
					end

					local curH = math.max(56, math.floor((baseCirclePx * scaleMul * aspectY) * 0.5 + 0.5) * 2)
					local curW = math.max(28, math.floor((baseCirclePx * scaleMul * aspectX) * 0.5 + 0.5) * 2)
					-- BUG-160: Expanded host frame (2.65x) so wide 2.30x convergence streams never clip
					local hostSize = math.max(math.floor(baseCirclePx * 2.65 + 0.5), 340)
					-- Anchor host along exact UO 2:1 character facing ray (BUG-157 / BUG-182 / BUG-183)
					local isPureEW = (math.abs(dir.dx) >= 0.90 and math.abs(dir.dy) <= 0.15)
					local isPureNS = (math.abs(dir.dy) >= 0.90)
					local fwdDist = isPureEW and (baseCirclePx * 0.38) or (baseCirclePx * 0.37)
					local chestY  = footY - tileHalfUI * 1.38
					local airX    = math.floor(footX + dir.dx * fwdDist + 0.5)
					local airY
					if isPureNS then
						if dir.dy > 0 then
							-- S (down): tucked closer to staff tip while clearing horse front legs
							airY = math.floor(chestY + baseCirclePx * 0.42 + 0.5)
						else
							-- N (up): tucked closer while clearing rider head & keeping subtle depth alpha
							airY = math.floor(chestY - baseCirclePx * 0.50 + 0.5)
							alphaVal = alphaVal * 0.86
						end
					else
						airY = math.floor(chestY + dir.dy * fwdDist + 0.5)
					end
					slot.lastAirX = airX
					slot.lastAirY = airY

					WindowSetDimensions(slot.winName, hostSize, hostSize)
					WindowClearAnchors(slot.winName)
					WindowAddAnchor(slot.winName, "topleft", "Root", "center", airX, airY)

					local gc = slot.spellDef.glow
					local spinFps = slot.holding and 32.0 or 16.0
					local frameIdx = math.floor(slot.elapsed * spinFps) % 16

					-- Layer 1: Foot neon reflection glare (grounded beneath the floating 3-layer circle)
					if DoesWindowNameExist(slot.floorName) then
						local flW = math.floor(baseCirclePx * (isPureNS and 0.72 or 0.88))
						local flH = math.floor(baseCirclePx * (isPureNS and 0.36 or 0.46))
						local flOffX = math.floor(-dir.dx * fwdDist * 0.22 + 0.5)
						local flOffY = math.floor((footY - airY) + (isPureNS and (dir.dy > 0 and 10 or -2) or 4) + 0.5)
						WindowSetDimensions(slot.floorName, flW, flH)
						WindowClearAnchors(slot.floorName)
						WindowAddAnchor(slot.floorName, "center", slot.winName, "center", flOffX, flOffY)
						DynamicImageSetTexture(slot.floorName, "artemis_cast_floor_glow", 0, 0)
						if DynamicImageSetTextureDimensions then
							DynamicImageSetTextureDimensions(slot.floorName, 256, 256)
						end
						DynamicImageSetTextureScale(slot.floorName, 1.0)
						WindowSetTintColor(slot.floorName, gc.r, gc.g, gc.b)
						WindowSetAlpha(slot.floorName, alphaVal * (isPureNS and 0.34 or 0.42))
						WindowSetShowing(slot.floorName, true)
					end

					-- BUG-155 / BUG-157 / BUG-182: Condensed 3D Z-Order Parallax scaled with scaleMul!
					local staffOff, convOff, rayYMul
					if isPureNS then
						staffOff = baseCirclePx * 0.08 * scaleMul
						convOff  = baseCirclePx * 0.10 * scaleMul
						rayYMul  = 0.52
					elseif isPureEW then
						staffOff = baseCirclePx * 0.095 * scaleMul
						convOff  = baseCirclePx * 0.115 * scaleMul
						rayYMul  = 1.00
					else
						staffOff = baseCirclePx * 0.11 * scaleMul
						convOff  = baseCirclePx * 0.13 * scaleMul
						rayYMul  = 1.00
					end
					local farSign, farScale, farAlpha, farFrame
					local nearSign, nearScale, nearAlpha, nearFrame
					if frontIsNear then
						farSign,  farScale,  farAlpha,  farFrame  = -staffOff, 0.44, 0.72, (15 - frameIdx) % 16
						nearSign, nearScale, nearAlpha, nearFrame =  convOff,  0.50, 0.78, (15 - ((frameIdx * 2) % 16)) % 16
					else
						farSign,  farScale,  farAlpha,  farFrame  =  convOff,  0.50, 0.74, (15 - ((frameIdx * 2) % 16)) % 16
						nearSign, nearScale, nearAlpha, nearFrame = -staffOff, 0.44, 0.74, (15 - frameIdx) % 16
					end

					-- Layer 2: Far Parallax Sub-Ring (drawn behind Main Circle; zero 2D rotation!)
					if slot.backName and DoesWindowNameExist(slot.backName) then
						local bW = math.max(18, math.floor((curW * farScale) * 0.5 + 0.5) * 2)
						local bH = math.max(24, math.floor((curH * farScale) * 0.5 + 0.5) * 2)
						local bxOff = math.floor(dir.dx * farSign + 0.5)
						local byOff = math.floor(dir.dy * farSign * rayYMul + 0.5)
						WindowSetDimensions(slot.backName, bW, bH)
						WindowClearAnchors(slot.backName)
						WindowAddAnchor(slot.backName, "center", slot.winName, "center", bxOff, byOff)
						if slot.lastBackFrame ~= farFrame or slot.lastBackTex ~= subTex then
							DynamicImageSetTexture(slot.backName, subTex, (farFrame % 4) * 128, math.floor(farFrame / 4) * 128)
							if DynamicImageSetTextureDimensions then
								DynamicImageSetTextureDimensions(slot.backName, 128, 128)
							end
							DynamicImageSetTextureScale(slot.backName, 1.0)
							slot.lastBackFrame = farFrame
							slot.lastBackTex = subTex
						end
						if DynamicImageSetRotation then
							DynamicImageSetRotation(slot.backName, 0)
						end
						WindowSetTintColor(slot.backName, gc.r, gc.g, gc.b)
						WindowSetAlpha(slot.backName, Clamp(alphaVal * farAlpha, 0.0, 1.0))
						WindowSetShowing(slot.backName, true)
					end

					-- Layer 3: Main Central Refined 16-Frame Precision Magic Circle (true 3D projected!)
					if DoesWindowNameExist(slot.imgName) then
						local col = frameIdx % 4
						local row = math.floor(frameIdx / 4)
						WindowSetDimensions(slot.imgName, curW, curH)
						WindowClearAnchors(slot.imgName)
						WindowAddAnchor(slot.imgName, "center", slot.winName, "center", 0, 0)
						if slot.lastFrame ~= frameIdx or slot.lastTex ~= mainTex then
							DynamicImageSetTexture(slot.imgName, mainTex, col * 256, row * 256)
							if DynamicImageSetTextureDimensions then
								DynamicImageSetTextureDimensions(slot.imgName, 256, 256)
							end
							DynamicImageSetTextureScale(slot.imgName, 1.0)
							slot.lastFrame = frameIdx
							slot.lastTex = mainTex
						end
						if DynamicImageSetRotation then
							DynamicImageSetRotation(slot.imgName, 0)
						end
						WindowSetTintColor(slot.imgName, tintBoost, tintBoost, tintBoost)
						WindowSetAlpha(slot.imgName, Clamp(alphaVal, 0.0, 1.0))
						WindowSetShowing(slot.imgName, true)
					end

					-- Layer 4: Near Parallax Sub-Ring (drawn in front of Main Circle; zero 2D rotation!)
					if slot.frontName and DoesWindowNameExist(slot.frontName) then
						local fW = math.max(18, math.floor((curW * nearScale) * 0.5 + 0.5) * 2)
						local fH = math.max(24, math.floor((curH * nearScale) * 0.5 + 0.5) * 2)
						local fxOff = math.floor(dir.dx * nearSign + 0.5)
						local fyOff = math.floor(dir.dy * nearSign * rayYMul + 0.5)
						WindowSetDimensions(slot.frontName, fW, fH)
						WindowClearAnchors(slot.frontName)
						WindowAddAnchor(slot.frontName, "center", slot.winName, "center", fxOff, fyOff)
						if slot.lastFrontFrame ~= nearFrame or slot.lastFrontTex ~= subTex then
							DynamicImageSetTexture(slot.frontName, subTex, (nearFrame % 4) * 128, math.floor(nearFrame / 4) * 128)
							if DynamicImageSetTextureDimensions then
								DynamicImageSetTextureDimensions(slot.frontName, 128, 128)
							end
							DynamicImageSetTextureScale(slot.frontName, 1.0)
							slot.lastFrontFrame = nearFrame
							slot.lastFrontTex = subTex
						end
						if DynamicImageSetRotation then
							DynamicImageSetRotation(slot.frontName, 0)
						end
						WindowSetTintColor(slot.frontName, gc.r, gc.g, gc.b)
						WindowSetAlpha(slot.frontName, Clamp(alphaVal * nearAlpha, 0.0, 1.0))
						WindowSetShowing(slot.frontName, true)
					end

					-- Layer 5 (BUG-158 / BUG-160): Wide Ambient Energy Convergence & Dynamic Contraction Peak
					if slot.chargeName and DoesWindowNameExist(slot.chargeName) then
						local chAlpha = 0.0
						local chScale = 2.25
						local whiteMix = 0.0
						if slot.holding then
							chAlpha = 0.0
						elseif slot.fading then
							local ft = Clamp(slot.fadeAge / math.max(0.05, slot.fadeDur), 0.0, 1.0)
							chAlpha = 0.95 * (1.0 - ft)
							chScale = 1.15 * (1.0 - ft * 0.62)
							whiteMix = 0.80
						elseif prog >= 0.85 then
							-- 85..100% Pre-fire peak: rapid contraction (1.72x -> 1.15x) + incandescent white flash
							local pt = (prog - 0.85) / 0.15
							chAlpha = 0.96 + 0.04 * pt
							chScale = 1.72 - 0.57 * pt
							whiteMix = 0.85 * pt
						elseif prog >= 0.28 then
							-- 28..85% Continuous wide inward pull (2.18x -> 1.72x)
							local mt = (prog - 0.28) / 0.57
							chAlpha = 0.88 + 0.08 * mt
							chScale = 2.18 - 0.46 * mt
						elseif prog >= 0.14 then
							-- 14..28% Burst in from wide surrounding space (2.30x -> 2.18x)
							local rt = (prog - 0.14) / 0.14
							chAlpha = 0.88 * rt
							chScale = 2.30 - 0.12 * rt
						end

						if chAlpha > 0.02 then
							local chFrame = math.floor(slot.elapsed * 20.0) % 16
							local chW = math.max(36, math.floor((curW * chScale) * 0.5 + 0.5) * 2)
							local chH = math.max(56, math.floor((curH * chScale) * 0.5 + 0.5) * 2)
							WindowSetDimensions(slot.chargeName, chW, chH)
							WindowClearAnchors(slot.chargeName)
							WindowAddAnchor(slot.chargeName, "center", slot.winName, "center", 0, 0)
							if slot.lastChargeFrame ~= chFrame or slot.lastChargeTex ~= chargeTex then
								DynamicImageSetTexture(slot.chargeName, chargeTex, (chFrame % 4) * 256, math.floor(chFrame / 4) * 256)
								if DynamicImageSetTextureDimensions then
									DynamicImageSetTextureDimensions(slot.chargeName, 256, 256)
								end
								DynamicImageSetTextureScale(slot.chargeName, 1.0)
								slot.lastChargeFrame = chFrame
								slot.lastChargeTex = chargeTex
							end
							if DynamicImageSetRotation then
								DynamicImageSetRotation(slot.chargeName, 0)
							end
							local cr = math.floor(gc.r + (255 - gc.r) * whiteMix + 0.5)
							local cg = math.floor(gc.g + (255 - gc.g) * whiteMix + 0.5)
							local cb = math.floor(gc.b + (255 - gc.b) * whiteMix + 0.5)
							WindowSetTintColor(slot.chargeName, cr, cg, cb)
							WindowSetAlpha(slot.chargeName, Clamp(chAlpha, 0.0, 1.0))
							WindowSetShowing(slot.chargeName, true)
						else
							WindowSetShowing(slot.chargeName, false)
						end
					end

					-- Layer 6 (BUG-168 Hold Plan A): Compressed Critical Energy Core Orb + Crackling Sparks
					if slot.orbName and DoesWindowNameExist(slot.orbName) then
						if slot.holding then
							local oPulse = 0.92 + 0.12 * math.sin((slot.holdAge or 0.0) * 16.0)
							local orbSz = math.max(44, math.floor((baseCirclePx * 0.68 * oPulse) * 0.5 + 0.5) * 2)
							local oFrame = math.floor((slot.holdAge or 0.0) * 24.0) % 16
							WindowSetDimensions(slot.orbName, orbSz, orbSz)
							WindowClearAnchors(slot.orbName)
							WindowAddAnchor(slot.orbName, "center", slot.winName, "center", 0, 0)
							if slot.lastOrbFrame ~= oFrame then
								DynamicImageSetTexture(slot.orbName, "artemis_zoltraak_core_orb", (oFrame % 4) * 256, math.floor(oFrame / 4) * 256)
								if DynamicImageSetTextureDimensions then
									DynamicImageSetTextureDimensions(slot.orbName, 256, 256)
								end
								DynamicImageSetTextureScale(slot.orbName, 1.0)
								slot.lastOrbFrame = oFrame
							end
							if DynamicImageSetRotation then DynamicImageSetRotation(slot.orbName, 0) end
							local orR = math.floor(gc.r + (255 - gc.r) * 0.45 + 0.5)
							local orG = math.floor(gc.g + (255 - gc.g) * 0.45 + 0.5)
							local orB = math.floor(gc.b + (255 - gc.b) * 0.45 + 0.5)
							WindowSetTintColor(slot.orbName, orR, orG, orB)
							WindowSetAlpha(slot.orbName, 0.96)
							WindowSetShowing(slot.orbName, true)
						else
							WindowSetShowing(slot.orbName, false)
						end
					end

					WindowSetShowing(slot.winName, true)
					end -- end if isGroundEQ / else vertical 3D circle
				else
					WindowSetShowing(slot.winName, false)
				end
			end
		end
	end
	cc.activeCount = alive
end

----------------------------------------------------------------
-- 9.6. Zoltraak-Style Spell Release Effects (BUG-168 / R-01-276)
--   Independent Zero-Destroy Pools:
--     EB (42): Straight Piercing Laser + Recoil Ring + Starburst Impact (~0.34s)
--     FS (51): Overhead Crimson Canopy + Vertical Flame Pillar + Ground Ring (~0.72s)
--     EX (43): 12-Div Clockwork Countdown Seal (2.0s) -> Delayed Detonation Burst (0.55s)
----------------------------------------------------------------
function FE.OnZoltraakCancelInput()
	if FE.CastCircle then
		FE.CastCircle.lastCancelAt = FE.State.clock or 0.0
	end
end
CharEffect.OnZoltraakCancelInput = FE.OnZoltraakCancelInput

local function ResolveMobileBodyUIPos(mobId, rs, tileHalfUI, yMult)
	if not mobId or mobId <= 0 then return nil, nil end
	local ym = tonumber(yMult) or 1.70
	local nowClk = (FE.State and FE.State.clock) or 0.0
	-- BUG-174 / BUG-175 / BUG-223: Only read FE.TARGET_PROBE_WIN if attached to this exact mobId
	-- on an EARLIER frame (never same-frame after re-attach, preventing stale position reads!).
	if FE.State and FE.State.targetProbeAttachedId == mobId
		and nowClk > (FE.State.targetProbeAttachedAt or -1.0)
		and DoesWindowNameExist(FE.TARGET_PROBE_WIN) then
		local px, py = FE.ReadAttachedProbeScreenPos(FE.TARGET_PROBE_WIN, rs)
		if px and py then
			return px / rs, (py / rs) + tileHalfUI * ym
		end
	end
	local ohWin = "OverheadTextWindow_" .. tostring(mobId)
	if DoesWindowNameExist(ohWin) then
		local px, py = FE.ReadAttachedProbeScreenPos(ohWin, rs)
		if px and py then
			return px / rs, (py / rs) + tileHalfUI * ym
		end
	end
	-- Prime probe for next frame, but do NOT read stale coords on the same frame!
	if FE.EnsureTargetProbeAttached then
		FE.EnsureTargetProbeAttached(mobId)
	end
	return nil, nil
end

function FE.ResolveZoltraakTargetCoords(startX, startY, dir, tileHalfUI, rootScale, yMult)
	local cc = FE.CastCircle
	local nowClk = FE.State.clock or 0.0
	local rs = (rootScale and rootScale > 0.05) and rootScale or 1.0
	local myId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local curOver = GetMouseOverWindowName()
	local mp = SystemData and SystemData.MousePosition
	local curMouseX = (mp and mp.x) and (mp.x / rs) or nil
	local curMouseY = (mp and mp.y) and (mp.y / rs) or nil
	local overWorldOrFloat = IsWorldOrFloatingWindow(curOver)

	-- Priority 1: Explicit UI/Mobile click (HealthBar / ObjectHandle / TargetWindow / macro HandleSingleLeftClkTarget)
	local clickedId = ((nowClk - (cc.lastClickedTargetAt or -999.0)) <= 0.35) and (tonumber(cc.lastClickedTargetId) or 0) or 0
	if IsValidAttackMobile(clickedId, myId) then
		local bx, by = ResolveMobileBodyUIPos(clickedId, rs, tileHalfUI, yMult)
		return bx, by, clickedId
	end

	-- Priority 2A (BUG-260 / BUG-358): LIVE 3D world hover right now (ItemProperties.CurrentHover / ObjectHandleWindow.mouseOverId)
	local liveHovId = (WindowData and WindowData.ItemProperties and tonumber(WindowData.ItemProperties.CurrentHover)) or 0
	if liveHovId <= 0 and ObjectHandleWindow and tonumber(ObjectHandleWindow.mouseOverId) then
		liveHovId = tonumber(ObjectHandleWindow.mouseOverId) or 0
	end
	if overWorldOrFloat and IsValidAttackMobile(liveHovId, myId) then
		local bx, by = ResolveMobileBodyUIPos(liveHovId, rs, tileHalfUI, yMult)
		return bx, by, liveHovId
	end

	-- Priority 2B (BUG-358): 3D world direct-click hover snapshot (<= 0.25s) so slight post-click mouse drift never falls back to stale CurrentTarget
	local worldClickId = ((nowClk - (cc.lastWorldClickMobAt or -999.0)) <= 0.25)
		and IsWorldOrFloatingWindow(cc.lastLClickOverWin)
		and (tonumber(cc.lastWorldClickMobId) or 0) or 0
	if IsValidAttackMobile(worldClickId, myId) then
		local bx, by = ResolveMobileBodyUIPos(worldClickId, rs, tileHalfUI, yMult)
		return bx, by, worldClickId
	end

	-- Priority 3 (BUG-223 / BUG-260): CurrentTarget takes priority over stale hover history and empty ground mouse coords
	local ct = WindowData and WindowData.CurrentTarget
	local curTgtId = (ct and (ct.HasTarget == true or ct.HasTarget == 1) and tonumber(ct.TargetId)) or 0
	if IsValidAttackMobile(curTgtId, myId) then
		local bx, by = ResolveMobileBodyUIPos(curTgtId, rs, tileHalfUI, yMult)
		return bx, by, curTgtId
	end

	-- Priority 4 (BUG-260): Short-TTL (0.15s) past hover fallback ONLY when neither live hover nor CurrentTarget is valid
	local hovHistId = ((nowClk - (cc.lastHoverMobAt or -999.0)) <= 0.15) and (tonumber(cc.lastHoverMobId) or 0) or 0
	if overWorldOrFloat and IsValidAttackMobile(hovHistId, myId) then
		local bx, by = ResolveMobileBodyUIPos(hovHistId, rs, tileHalfUI, yMult)
		return bx, by, hovHistId
	end

	-- Priority 5 (BUG-223): Recent hotbar spell target metadata (within 1.5s, <= 12 tiles)
	local metaTgtId = ((nowClk - (cc.lastSpellMetaAt or -999.0)) <= 1.50) and (tonumber(cc.lastSpellMetaTgtId) or 0) or 0
	if IsValidAttackMobile(metaTgtId, myId) then
		local bx, by = ResolveMobileBodyUIPos(metaTgtId, rs, tileHalfUI, yMult)
		return bx, by, metaTgtId
	end

	-- Priority 5 (Final fallback): Direct 3D world mouse pos when no valid mobile ID was found, or facing direction
	if overWorldOrFloat and curMouseX and curMouseY then
		local scrW = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920) / rs
		local scrH = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080) / rs
		if curMouseX >= 4 and curMouseX <= (scrW - 4) and curMouseY >= 4 and curMouseY <= (scrH - 4) then
			return curMouseX, curMouseY, 0
		end
	end

	local d = dir or cc.selfDir
	local fireDist = Clamp(tileHalfUI * 11.5, 160, 420)
	local ex = startX + (d.dx or 0.8944) * fireDist
	local ey = startY + (d.dy or 0.4472) * fireDist * ((math.abs(d.dy or 0) >= 0.90) and 0.82 or 1.0)
	return ex, ey, 0
end

local function EnsureZoltraakEBSlot(idx)
	local z = FE.Zoltraak
	local s = z.ebSlots[idx]
	if s and s.winName and DoesWindowNameExist(s.winName) then return s end
	local winName    = "ArtemisZoltraakEB_" .. tostring(idx)
	local beamName   = winName .. "Beam"
	local recoilName = winName .. "Recoil"
	local impactName = winName .. "Impact"
	local probeName  = "ArtemisZoltraakEBProbe_" .. tostring(idx)
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
	end
	if DoesWindowNameExist(winName) then
		WindowSetDimensions(winName, 4096, 2160)
		WindowClearAnchors(winName)
		WindowAddAnchor(winName, "topleft", "Root", "topleft", 0, 0)
		WindowSetShowing(winName, false)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, winName, false) end
		for _, n in ipairs({ beamName, recoilName, impactName }) do
			if not DoesWindowNameExist(n) then
				pcall(CreateWindowFromTemplate, n, "ArtemisFieldSpriteTemplate", winName)
			end
			if DoesWindowNameExist(n) then
				if WindowSetHandleInput then pcall(WindowSetHandleInput, n, false) end
				WindowSetShowing(n, false)
			end
		end
	end
	if not DoesWindowNameExist(probeName) then
		pcall(CreateWindowFromTemplate, probeName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(probeName) then
			WindowSetDimensions(probeName, 2, 2)
			WindowSetShowing(probeName, false)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, probeName, false) end
		end
	end
	s = {
		winName = winName, beamName = beamName, recoilName = recoilName, impactName = impactName, probeName = probeName,
		active = false, isPreview = false, firedAt = -999.0, elapsed = 0.0, duration = 0.34,
		sx = 0, sy = 0, ex = 0, ey = 0, targetId = 0, attachedId = 0, lastFrame = -1,
		ebStyle = "zoltraak", lastTex = "",
	}
	z.ebSlots[idx] = s
	return s
end

local function EnsureZoltraakFSSlot(idx)
	local z = FE.Zoltraak
	local s = z.fsSlots[idx]
	if s and s.winName and DoesWindowNameExist(s.winName) then return s end
	local winName    = "ArtemisZoltraakFS_" .. tostring(idx)
	local groundName = winName .. "Ground"
	local pillarName = winName .. "Pillar"
	local canopyName = winName .. "Canopy"
	local probeName  = "ArtemisZoltraakFSProbe_" .. tostring(idx)
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
	end
	if DoesWindowNameExist(winName) then
		WindowSetDimensions(winName, 420, 540)
		WindowSetShowing(winName, false)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, winName, false) end
		for _, n in ipairs({ groundName, pillarName, canopyName }) do
			if not DoesWindowNameExist(n) then
				pcall(CreateWindowFromTemplate, n, "ArtemisFieldSpriteTemplate", winName)
			end
			if DoesWindowNameExist(n) then
				if WindowSetHandleInput then pcall(WindowSetHandleInput, n, false) end
				WindowSetShowing(n, false)
			end
		end
	end
	if not DoesWindowNameExist(probeName) then
		pcall(CreateWindowFromTemplate, probeName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(probeName) then
			WindowSetDimensions(probeName, 2, 2)
			WindowSetShowing(probeName, false)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, probeName, false) end
		end
	end
	s = {
		winName = winName, groundName = groundName, pillarName = pillarName, canopyName = canopyName, probeName = probeName,
		active = false, elapsed = 0.0, duration = 0.72,
		tx = 0, ty = 0, targetId = 0, attachedId = 0, lastFrame = -1,
	}
	z.fsSlots[idx] = s
	return s
end

local function EnsureZoltraakEXSlot(idx)
	local z = FE.Zoltraak
	local s = z.exSlots[idx]
	if s and s.winName and DoesWindowNameExist(s.winName) then return s end
	local winName   = "ArtemisZoltraakEX_" .. tostring(idx)
	local sealName  = winName .. "Seal"
	local burstName = winName .. "Burst"
	local probeName = "ArtemisZoltraakEXProbe_" .. tostring(idx)
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
	end
	if DoesWindowNameExist(winName) then
		WindowSetDimensions(winName, 440, 440)
		WindowSetShowing(winName, false)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, winName, false) end
		for _, n in ipairs({ sealName, burstName }) do
			if not DoesWindowNameExist(n) then
				pcall(CreateWindowFromTemplate, n, "ArtemisFieldSpriteTemplate", winName)
			end
			if DoesWindowNameExist(n) then
				if WindowSetHandleInput then pcall(WindowSetHandleInput, n, false) end
				WindowSetShowing(n, false)
			end
		end
	end
	if not DoesWindowNameExist(probeName) then
		pcall(CreateWindowFromTemplate, probeName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(probeName) then
			WindowSetDimensions(probeName, 2, 2)
			WindowSetShowing(probeName, false)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, probeName, false) end
		end
	end
	s = {
		winName = winName, sealName = sealName, burstName = burstName, probeName = probeName,
		active = false, elapsed = 0.0, countDur = 2.00, burstDur = 0.55,
		tx = 0, ty = 0, targetId = 0, attachedId = 0, lastFrame = -1, lastPhase = 0,
	}
	z.exSlots[idx] = s
	return s
end

local function ReleaseTrackedProbe(slot)
	if slot and slot.attachedId and slot.attachedId ~= 0 and slot.probeName and DoesWindowNameExist(slot.probeName) then
		pcall(DetachWindowFromWorldObject, slot.attachedId, slot.probeName)
		WindowSetShowing(slot.probeName, false)
	end
	if slot then slot.attachedId = 0 end
end

function FE.HideAllZoltraakEffects()
	local z = FE.Zoltraak
	for i = 1, 2 do
		local eb = z.ebSlots[i]
		if eb then
			eb.active         = false
			eb.waitingConfirm = false
			ReleaseTrackedProbe(eb)
			if DoesWindowNameExist(eb.winName) then WindowSetShowing(eb.winName, false) end
		end
		local fs = z.fsSlots[i]
		if fs then
			fs.active         = false
			fs.waitingConfirm = false
			ReleaseTrackedProbe(fs)
			if DoesWindowNameExist(fs.winName) then WindowSetShowing(fs.winName, false) end
		end
		local ex = z.exSlots[i]
		if ex then
			ex.active         = false
			ex.waitingConfirm = false
			ReleaseTrackedProbe(ex)
			if DoesWindowNameExist(ex.winName) then WindowSetShowing(ex.winName, false) end
		end
	end
	z.activeCount = 0
end

-- BUG-169 / BUG-174: Immediately hide any non-preview Zoltraak fire triggered within 0.55s on server target-fail/cancel/reject message
--   Also cancels any active self holding circle so rejected targets never linger or trigger Path C/D!
function FE.RollbackRecentZoltraakFire()
	local z = FE.Zoltraak
	local cc = FE.CastCircle
	local nowClk = FE.State.clock or 0.0
	if cc then
		cc.lastCancelAt = nowClk
		local s1 = cc.slots and cc.slots[1]
		if s1 and s1.active and s1.holding and not s1.isPreview then
			s1.holding      = false
			s1.holdFireDone = true
			s1.fizzled      = true
			s1.fading       = true
			s1.fadeAge      = 0.0
			s1.fadeDur      = 0.12
		end
		cc.lastCompletedFireDone = true
	end
	if not z then return end
	local function checkPool(pool)
		for i = 1, 2 do
			local s = pool[i]
			if s and s.active and not s.isPreview and (s.waitingConfirm == true or (nowClk - (s.firedAt or -999.0)) <= 0.55) then
				s.active         = false
				s.waitingConfirm = false
				ReleaseTrackedProbe(s)
				if DoesWindowNameExist(s.winName) then WindowSetShowing(s.winName, false) end
			end
		end
	end
	checkPool(z.ebSlots)
	checkPool(z.fsSlots)
	checkPool(z.exSlots)

	-- BUG-178 / BUG-218: Also cancel pending low-circle & Meteor Swarm spells on target cancel
	if FE.MeteorSwarm then
		if FE.MeteorSwarm.pending then
			FE.MeteorSwarm.pending.fizzled = true
			FE.MeteorSwarm.pending.fired   = true
		end
		if FE.MeteorSwarm.active and not FE.MeteorSwarm.isPreview and (nowClk - (FE.MeteorSwarm.firedAt or -999.0)) <= 0.35 then
			if FE.HideMeteorSwarmVfx then FE.HideMeteorSwarmVfx() end
		end
	end
	local la = FE.LowAttack
	if la then
		if la.pending then
			la.pending.fizzled = true
			la.pending.holding = false
			la.pending.fired   = true
		end
		if la.slots then
			for i = 1, 4 do
				local s = la.slots[i]
				if s and s.active and not s.isPreview and (s.waitingConfirm == true or (nowClk - (s.firedAt or -999.0)) <= 0.55) then
					s.active         = false
					s.waitingConfirm = false
					ReleaseTrackedProbe(s)
					if DoesWindowNameExist(s.winName) then WindowSetShowing(s.winName, false) end
				end
			end
		end
	end
end

local function AttachZoltraakProbe(slot, tid)
	if not slot or not tid or tid <= 0 or not slot.probeName or not DoesWindowNameExist(slot.probeName) then return end
	if slot.attachedId and slot.attachedId ~= 0 and slot.attachedId ~= tid then
		pcall(DetachWindowFromWorldObject, slot.attachedId, slot.probeName)
		slot.attachedId = 0
	end
	if slot.attachedId ~= tid then
		WindowSetAlpha(slot.probeName, 0.0)
		WindowSetShowing(slot.probeName, true)
		-- BUG-223: Hard-reset anchor to (0,0) before re-attach to physically eliminate previous target's stale position!
		WindowClearAnchors(slot.probeName)
		WindowAddAnchor(slot.probeName, "topleft", "Root", "topleft", 0, 0)
		if WindowSetOffsetFromParent then
			pcall(WindowSetOffsetFromParent, slot.probeName, 0, 0)
		end
		if AttachWindowToWorldObject then
			pcall(AttachWindowToWorldObject, tid, slot.probeName)
		end
		slot.attachedId = tid
		slot.targetId   = tid
	end
end

function FE.SnapUntrackedZoltraakToMobile(mobileId, nowClk, maxAge, allowRebindProvisional, markConfirmed)
	local z = FE.Zoltraak
	if not z or not mobileId or mobileId <= 0 then return end
	local myId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if mobileId == myId then return end
	if not markConfirmed and not IsValidAttackMobile(mobileId, myId) then return end

	local winAge = tonumber(maxAge) or 0.35
	local rs = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rs <= 0.05 then rs = 1.0 end
	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local bx, by = ResolveMobileBodyUIPos(mobileId, rs, tileHalfUI)

	local function applySnapToSlot(s)
		if not s or not s.active or s.isPreview then return end
		if (nowClk - (s.firedAt or -999.0)) > winAge then return end
		local curTid = tonumber(s.targetId) or 0
		if markConfirmed == true and (curTid == mobileId or (tonumber(s.attachedId) or 0) == mobileId) then
			s.dmgConfirmed      = true
			s.targetProvisional = false
			if s.waitingConfirm then
				s.waitingConfirm = false
				s.manaVerified   = true
				s.elapsed        = 0.0
				if s.phaseElapsed ~= nil then s.phaseElapsed = 0.0 end
			end
			return
		end
		local canSnap = (curTid <= 0)
			or (allowRebindProvisional == true and s.targetProvisional == true and curTid ~= mobileId)
		if canSnap then
			AttachZoltraakProbe(s, mobileId)
			if bx and by then
				if s.ex ~= nil then
					s.ex = bx
					s.ey = by
				end
				if s.tx ~= nil then
					s.tx = bx
					s.ty = by
				end
			end
			if markConfirmed == true then
				s.dmgConfirmed      = true
				s.targetProvisional = false
				if s.waitingConfirm then
					s.waitingConfirm = false
					s.manaVerified   = true
					s.elapsed        = 0.0
					if s.phaseElapsed ~= nil then s.phaseElapsed = 0.0 end
				end
			end
		end
	end

	local function trySnap(pool)
		for i = 1, 2 do
			applySnapToSlot(pool[i])
		end
	end
	trySnap(z.fsSlots)
	trySnap(z.ebSlots)
	trySnap(z.exSlots)
	if FE.LowAttack and FE.LowAttack.slots then
		for i = 1, 4 do
			applySnapToSlot(FE.LowAttack.slots[i])
		end
	end
end

local function PickPoolSlot(pool, ensureFn)
	local s1 = ensureFn(1)
	if not s1.active then return s1 end
	local s2 = ensureFn(2)
	if not s2.active then return s2 end
	return ((s1.elapsed or 0) >= (s2.elapsed or 0)) and s1 or s2
end

function FE.OnPlayerSpellTargetMeta(spellId, targetType, targetId)
	local cc = FE.CastCircle
	if not cc then return end
	cc.lastSpellMetaId    = tonumber(spellId) or 0
	cc.lastSpellMetaTT    = tonumber(targetType) or 0
	cc.lastSpellMetaTgtId = tonumber(targetId) or 0
	cc.lastSpellMetaAt    = FE.State.clock or 0.0
end

function FE.FireZoltraakForSlot(spellId, slot, explicitTargetId, startAtDetonate)
	local isPreviewSlot = (slot and slot.isPreview == true)
	if not isPreviewSlot and (FE.Settings.mageryCastCircleEnabled ~= true or FE.Settings.mageryZoltraakEnabled ~= true) then return false end
	local sid = tonumber(spellId) or (slot and tonumber(slot.spellId)) or 0
	if sid ~= 42 and sid ~= 51 and sid ~= 43 then return false end
	local cc = FE.CastCircle
	if slot and slot.holdFireDone then return false end
	if (not slot) and cc.lastCompletedFireDone then return false end

	local rootScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rootScale <= 0.05 then rootScale = 1.0 end
	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local footX, footY = FE.GetFootCenterUICoords()
	local sx = (slot and slot.lastAirX) or cc.lastCompletedAirX or footX or 960
	local sy = (slot and slot.lastAirY) or cc.lastCompletedAirY or ((footY or 540) - tileHalfUI * 1.38)
	local dir = (slot and slot.dir) or cc.selfDir

	local ex, ey, tgtMobId = nil, nil, tonumber(explicitTargetId) or 0
	local isProvisional = (tgtMobId <= 0) and (startAtDetonate ~= true)
	local startCoordsUnresolved = false
	if tgtMobId > 0 then
		-- BUG-260 / BUG-263: Enforce max spell range (<= 12 tiles) BEFORE locking completion flags so Path D can rescue if server accepts
		if startAtDetonate ~= true and GetDistanceFromPlayer then
			local okD, rawD = pcall(GetDistanceFromPlayer, tgtMobId)
			local dTiles = okD and tonumber(rawD) or nil
			if dTiles and (dTiles < 0 or dTiles > 12) then
				if slot then
					slot.holding = false
					slot.fading  = true
					slot.fadeAge = 0.0
					slot.fadeDur = 0.14
				end
				return false
			end
		end
		ex, ey = ResolveMobileBodyUIPos(tgtMobId, rootScale, tileHalfUI, (sid == 42) and 1.22 or 1.70)
		if not ex or not ey then
			startCoordsUnresolved = true
			local fireDist = Clamp(tileHalfUI * 11.5, 160, 420)
			ex = sx + (dir.dx or 0.8944) * fireDist
			ey = sy + (dir.dy or 0.4472) * fireDist * ((math.abs(dir.dy or 0) >= 0.90) and 0.82 or 1.0)
		end
	else
		ex, ey, tgtMobId = FE.ResolveZoltraakTargetCoords(sx, sy, dir, tileHalfUI, rootScale, (sid == 42) and 1.22 or 1.70)
		-- BUG-263 Layer 1: Never fire production single-target attack spell into empty ground (tgtMobId <= 0).
		-- Quietly fade the cast circle while leaving cc.lastCompletedFireDone = false so Path D can still rescue if a real hit lands!
		if (tonumber(tgtMobId) or 0) <= 0 then
			if slot then
				slot.holdFireDone = true
				slot.holding      = false
				slot.fading       = true
				slot.fadeAge      = 0.0
				slot.fadeDur      = 0.14
			end
			return false
		end
		if (not ex or not ey) and tgtMobId > 0 then
			startCoordsUnresolved = true
			local fireDist = Clamp(tileHalfUI * 11.5, 160, 420)
			ex = sx + (dir.dx or 0.8944) * fireDist
			ey = sy + (dir.dy or 0.4472) * fireDist * ((math.abs(dir.dy or 0) >= 0.90) and 0.82 or 1.0)
		end
	end

	-- Lock single-fire flags ONLY after a valid in-range mobile target is confirmed!
	if slot then
		slot.holdFireDone = true
		slot.holding      = false
		slot.fading       = true
		slot.fadeAge      = 0.0
		-- BUG-356: Keep EB cast circle fading smoothly (0.30s) during mana confirm + 0.14s OSI launch offset
		slot.fadeDur      = (sid == 42 and not isPreviewSlot) and 0.30 or 0.14
	end
	cc.lastCompletedFireDone = true
	cc.lastCompletedSpellId  = 0

	-- BUG-175: For EB (42), auto-align muzzle (sx, sy) to caster's enemy-facing front side
	-- if holding circle is behind/sideways (dot < 0.55), so beam NEVER pierces the caster!
	if sid == 42 and footX and footY and ex and ey then
		local cx = footX
		local cy = footY - tileHalfUI * 1.38
		local edx = ex - cx
		local edy = ey - cy
		local eLen = math.sqrt(edx * edx + edy * edy)
		if eLen >= 8.0 then
			local ux = edx / eLen
			local uy = edy / eLen
			local mdx = sx - cx
			local mdy = sy - cy
			local mLen = math.sqrt(mdx * mdx + mdy * mdy)
			local dot = (mLen >= 1.0) and ((mdx * ux + mdy * uy) / mLen) or -1.0
			if dot < 0.55 then
				sx = cx + ux * tileHalfUI * 1.85
				sy = cy + uy * tileHalfUI * 1.45
			end
		end
	end

	local castStartMana = (slot and math.max(tonumber(slot.castPeakMana) or 0, tonumber(slot.castStartMana) or 0)) or 0
	local fireOpts = {
		provisional    = isProvisional,
		waitingConfirm = isProvisional,
		syncToMana     = (sid == 42 and not isPreviewSlot and startAtDetonate ~= true),
		verifyManaDrop = (sid == 51 and isProvisional),
		castStartMana  = castStartMana,
	}
	FE.TriggerZoltraakFire(sid, sx, sy, ex, ey, tgtMobId, false, startAtDetonate == true, startCoordsUnresolved, fireOpts)
	return true
end

-- BUG-171 Path B: Immediate dispatch from HandleSingleLeftClkTarget / AutoTarget.ForceTarget
function FE.OnZoltraakTargetDispatched(targetId, optSpellId)
	local tid = tonumber(targetId) or 0
	local myId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if tid <= 0 or tid == myId then return end
	local cc = FE.CastCircle
	if not cc then return end
	-- BUG-179: If optSpellId explicitly names a low-circle spell (MA/Harm/FB/LT), prioritize LowAttack over stale EB/FS/EX state
	local oSid = tonumber(optSpellId) or 0
	if oSid > 0 and FE.LOW_ATTACK_SPELLS and FE.LOW_ATTACK_SPELLS[oSid] then
		if FE.FireLowAttack and FE.FireLowAttack(oSid, tid, false) then
			return
		end
	end
	-- BUG-224: Deterministic dispatch for Meteor Swarm (Spell 55) via MobilesOnScreen / AutoTarget
	if (oSid == 0 or oSid == 55) and FE.MeteorSwarm and FE.MeteorSwarm.pending
		and not FE.MeteorSwarm.pending.fired and not FE.MeteorSwarm.pending.fizzled then
		local mp = FE.MeteorSwarm.pending
		local nowM = FE.State.clock or 0.0
		if (nowM - (mp.startedAt or -999.0)) <= 8.0 and FE.FireMeteorSwarmForTarget then
			mp.fired = true
			FE.MeteorSwarm.pending = nil
			FE.FireMeteorSwarmForTarget(tid, nil, nil)
			return
		end
	end
	local s1 = cc.slots and cc.slots[1]
	if s1 and s1.active and s1.holding and not s1.holdFireDone and not s1.isPreview and not s1.fizzled then
		FE.FireZoltraakForSlot(s1.spellId, s1, tid, false)
	elseif (cc.lastCompletedSpellId or 0) > 0 and not cc.lastCompletedFireDone and ((FE.State.clock or 0.0) - (cc.lastCompletedAt or -999.0)) <= 2.20 then
		FE.FireZoltraakForSlot(cc.lastCompletedSpellId, nil, tid, false)
	elseif FE.LowAttack and FE.LowAttack.pending and not FE.LowAttack.pending.fired and not FE.LowAttack.pending.fizzled then
		-- BUG-178 Path B: Deterministic dispatch for MA / Harm / FB / LT
		local lp = FE.LowAttack.pending
		local nowB = FE.State.clock or 0.0
		if (nowB - (lp.startedAt or -999.0)) <= 6.0 then
			if oSid == 0 or oSid == lp.spellId then
				FE.FireLowAttack(lp.spellId, tid, false)
			end
		end
	end
end

-- BUG-171 / BUG-178 / BUG-225 Path D: 100% Server-confirmed damage backup fire & EX instant detonation sync
function FE.OnZoltraakDamageConfirmed(mobileId, nowClk)
	local cc = FE.CastCircle
	if not cc or not mobileId or mobileId <= 0 then return end
	-- BUG-225: If an active Explosion (EX) countdown slot is already ticking on this mobile (>= 1.85s),
	-- immediately jump it into the detonation burst phase so flash & server damage align 100%!
	local z = FE.Zoltraak
	if z and z.exSlots then
		for i = 1, 2 do
			local s = z.exSlots[i]
			if s and s.active and not s.isPreview and not s.waitingProbe and not s.waitingConfirm
				and (s.targetId == mobileId or s.attachedId == mobileId) then
				local cDur = s.countDur or 2.95
				if (s.elapsed or 0.0) < cDur and (s.elapsed or 0.0) >= 1.85 then
					s.elapsed   = cDur
					s.lastPhase = 0
					s.lastFrame = -1
					return
				end
			end
		end
	end
	local s1 = cc.slots and cc.slots[1]
	if s1 and s1.active and s1.holding and not s1.holdFireDone and not s1.isPreview and not s1.fizzled then
		if s1.spellId == 42 or s1.spellId == 51 then
			FE.FireZoltraakForSlot(s1.spellId, s1, mobileId, false)
			return
		end
	end
	if (cc.lastCompletedSpellId or 0) > 0 and not cc.lastCompletedFireDone then
		local dtComp = nowClk - (cc.lastCompletedAt or -999.0)
		if (cc.lastCompletedSpellId == 42 or cc.lastCompletedSpellId == 51) and dtComp <= 3.0 then
			FE.FireZoltraakForSlot(cc.lastCompletedSpellId, nil, mobileId, false)
			return
		elseif cc.lastCompletedSpellId == 43 and dtComp >= 1.50 and dtComp <= 4.50 then
			FE.FireZoltraakForSlot(43, nil, mobileId, true)
			return
		end
	end
	-- BUG-178 Path D: Server-confirmed damage backup for MA / Harm / FB / LT (100% catch for instant Harm/LT!)
	if FE.LowAttack and FE.LowAttack.pending and not FE.LowAttack.pending.fired and not FE.LowAttack.pending.fizzled then
		local lp = FE.LowAttack.pending
		if (nowClk - (lp.startedAt or -999.0)) <= 3.5 then
			FE.FireLowAttack(lp.spellId, mobileId, false)
			return
		end
	end
	-- BUG-223 / BUG-260: Late snap untracked (targetId == 0) OR provisional-target slots onto server-confirmed damaged mobile
	if FE.SnapUntrackedZoltraakToMobile then
		FE.SnapUntrackedZoltraakToMobile(mobileId, nowClk, 1.40, true, true)
	end
end

function FE.TriggerZoltraakFire(spellId, startX, startY, endX, endY, targetMobId, isPreview, startAtDetonate, waitProbe, fireOpts)
	if not isPreview and (FE.Settings.mageryCastCircleEnabled ~= true or FE.Settings.mageryZoltraakEnabled ~= true) then return end
	local sid = tonumber(spellId) or 0
	local tid = (not isPreview and tonumber(targetMobId)) or 0
	local nowClk = FE.State.clock or 0.0
	local z = FE.Zoltraak
	local doWait = (waitProbe == true and tid > 0 and not isPreview)
	local isProv = (not isPreview) and (fireOpts and fireOpts.provisional == true) or false
	local doConfirm = (not isPreview) and (fireOpts and fireOpts.waitingConfirm == true) or false
	local curManaNow = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
	local castStartManaOpt = (fireOpts and tonumber(fireOpts.castStartMana)) or 0

	if sid == 42 then
		-- EB: Celestial Zoltraak Piercing Laser (0.56s, BUG-356) or Tachyon Wave Cannon (0.72s) (BUG-216)
		local s = PickPoolSlot(z.ebSlots, EnsureZoltraakEBSlot)
		ReleaseTrackedProbe(s)
		local ebStyle = (FE.Settings.ebBeamStyle == "wave_cannon") and "wave_cannon" or "zoltraak"
		local doSyncMana = (not isPreview) and (fireOpts and fireOpts.syncToMana == true) or false
		local alreadyStartDropped = (castStartManaOpt > 0) and ((castStartManaOpt - curManaNow) >= 4)
		local startWaitingConfirm = doConfirm or (doSyncMana and not alreadyStartDropped)
		local initLaunchDelay = (not isPreview and startAtDetonate ~= true and doSyncMana) and 0.14 or 0.0
		s.active              = true
		s.isPreview           = (isPreview == true)
		s.firedAt             = nowClk
		s.elapsed             = 0.0
		s.ebStyle             = ebStyle
		s.duration            = (ebStyle == "wave_cannon") and 0.72 or 0.56
		s.sx                  = startX
		s.sy                  = startY
		s.ex                  = endX
		s.ey                  = endY
		s.targetId            = tid
		s.targetProvisional   = isProv
		s.syncToMana          = doSyncMana
		s.launchDelay         = initLaunchDelay
		s.dmgConfirmed        = false
		s.waitingConfirm      = startWaitingConfirm
		s.confirmWaitAge      = 0.0
		s.manaAtFire          = curManaNow
		s.castStartMana       = castStartManaOpt
		s.confirmMinStartDrop = 4
		s.manaVerified        = (not startWaitingConfirm)
		s.lastFrame           = -1
		s.lastTex             = ""
		s.waitingProbe        = doWait
		s.probeWaitAge        = 0.0
		if (doWait or startWaitingConfirm or initLaunchDelay > 0) and DoesWindowNameExist(s.winName) then WindowSetShowing(s.winName, false) end
		if tid > 0 then AttachZoltraakProbe(s, tid) end
		z.activeCount = math.max(1, z.activeCount or 0)
	elseif sid == 51 then
		-- FS: Heavenly Crimson Flame Pillar (BUG-225: 1.32s 2-phase sync to server real damage +0.9..1.2s)
		local s = PickPoolSlot(z.fsSlots, EnsureZoltraakFSSlot)
		ReleaseTrackedProbe(s)
		s.active              = true
		s.isPreview           = (isPreview == true)
		s.firedAt             = nowClk
		s.elapsed             = 0.0
		s.duration            = 1.32
		s.tx                  = endX
		s.ty                  = endY
		s.targetId            = tid
		s.targetProvisional   = isProv
		s.verifyManaDrop      = (not isPreview) and (fireOpts and fireOpts.verifyManaDrop == true) or false
		s.waitingConfirm      = doConfirm
		s.confirmWaitAge      = 0.0
		s.manaVerified        = (not doConfirm)
		s.manaAtFire          = curManaNow
		s.castStartMana       = castStartManaOpt
		s.confirmMinStartDrop = 6
		s.dmgConfirmed        = false
		s.lastFrame           = -1
		s.waitingProbe        = doWait
		s.probeWaitAge        = 0.0
		if (doWait or doConfirm) and DoesWindowNameExist(s.winName) then WindowSetShowing(s.winName, false) end
		if tid > 0 then AttachZoltraakProbe(s, tid) end
		z.activeCount = math.max(1, z.activeCount or 0)
	elseif sid == 43 then
		-- EX: 12-Division Clockwork Countdown Seal (BUG-225: 2.95s + instant damage-sync jump) -> Delayed Detonation Burst (0.55s)
		local s = PickPoolSlot(z.exSlots, EnsureZoltraakEXSlot)
		ReleaseTrackedProbe(s)
		s.active              = true
		s.isPreview           = (isPreview == true)
		s.firedAt             = nowClk
		s.countDur            = 2.95
		s.burstDur            = 0.55
		s.elapsed             = (startAtDetonate == true) and s.countDur or 0.0
		s.tx                  = endX
		s.ty                  = endY
		s.targetId            = tid
		s.targetProvisional   = isProv
		s.dmgConfirmed        = false
		s.waitingConfirm      = doConfirm
		s.confirmWaitAge      = 0.0
		s.manaAtFire          = curManaNow
		s.castStartMana       = castStartManaOpt
		s.confirmMinStartDrop = 4
		s.manaVerified        = (not doConfirm)
		s.lastFrame           = -1
		s.lastPhase           = 0
		s.waitingProbe        = doWait
		s.probeWaitAge        = 0.0
		if (doWait or doConfirm) and DoesWindowNameExist(s.winName) then WindowSetShowing(s.winName, false) end
		if tid > 0 then AttachZoltraakProbe(s, tid) end
		z.activeCount = math.max(1, z.activeCount or 0)
	end
end

function FE.UpdateZoltraakEffects(dt)
	local z = FE.Zoltraak
	if not z or (z.activeCount or 0) <= 0 then return end

	local rootScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rootScale <= 0.05 then rootScale = 1.0 end
	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local alive = 0

	-- BUG-175 / BUG-260: Snap untracked OR provisional-target FS/EB/EX within 0.30s when CurrentTarget updates
	local ctZ = WindowData and WindowData.CurrentTarget
	local curTgtZ = (ctZ and (ctZ.HasTarget == true or ctZ.HasTarget == 1) and tonumber(ctZ.TargetId)) or 0
	local myIdZ = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if curTgtZ > 0 and curTgtZ ~= myIdZ and curTgtZ ~= (z._lastSeenCurTgtId or 0) then
		z._lastSeenCurTgtId = curTgtZ
		if FE.SnapUntrackedZoltraakToMobile then
			FE.SnapUntrackedZoltraakToMobile(curTgtZ, FE.State.clock or 0.0, 0.30, true, false)
		end
	elseif curTgtZ == 0 then
		z._lastSeenCurTgtId = 0
	end

	-- 1) EB Zoltraak Straight Piercing Laser / Tachyon Wave Cannon Pool
	local footX, footY = FE.GetFootCenterUICoords()
	for i = 1, 2 do
		local s = z.ebSlots[i]
		if s and s.active and DoesWindowNameExist(s.winName) then
			-- BUG-223: 1-frame probe wait (max 0.10s) when target coords were not yet projected on fire frame
			local probeResolved = false
			if s.attachedId and s.attachedId ~= 0 and s.probeName and DoesWindowNameExist(s.probeName) then
				local px, py = FE.ReadAttachedProbeScreenPos(s.probeName, rootScale)
				if px and py then
					s.ex = px / rootScale
					-- BUG-357: Align EB beam center height (+1.22) with native UO EB projectile torso trajectory
					s.ey = (py / rootScale) + tileHalfUI * 1.22
					probeResolved = true
				end
			end
			if s.waitingProbe then
				s.probeWaitAge = (s.probeWaitAge or 0.0) + dt
				if probeResolved or s.probeWaitAge >= 0.10 then
					s.waitingProbe = false
					s.elapsed = 0.0
				end
			end
			-- BUG-263 Layer 2 / BUG-356: Server mana/damage confirmation gate + OSI launch offset for EB
			if s.waitingConfirm then
				s.confirmWaitAge = (s.confirmWaitAge or 0.0) + dt
				local curManaChk = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
				local manaDropped = ((tonumber(s.manaAtFire) or 0) > 0) and (((tonumber(s.manaAtFire) or 0) - curManaChk) >= 1)
				local startDropped = ((tonumber(s.castStartMana) or 0) > 0) and (((tonumber(s.castStartMana) or 0) - curManaChk) >= (tonumber(s.confirmMinStartDrop) or 4))
				if s.dmgConfirmed == true then
					s.waitingConfirm = false
					s.manaVerified   = true
					s.launchDelay    = 0.0
					s.elapsed        = 0.0
				elseif manaDropped or startDropped then
					s.waitingConfirm = false
					s.manaVerified   = true
					s.elapsed        = 0.0
				else
					local maxConfirmWait = s.targetProvisional and 0.22 or 0.32
					if s.confirmWaitAge >= maxConfirmWait then
						if s.targetProvisional then
							s.active         = false
							s.waitingConfirm = false
							ReleaseTrackedProbe(s)
							WindowSetShowing(s.winName, false)
						else
							-- Path B confirmed target: fallback ignite after 0.32s so 0-mana / special gear never misfires
							s.waitingConfirm = false
							s.manaVerified   = true
							s.launchDelay    = 0.0
							s.elapsed        = 0.0
						end
					end
				end
			elseif s.active and (tonumber(s.launchDelay) or 0) > 0 then
				if s.dmgConfirmed == true then
					s.launchDelay = 0.0
					s.elapsed     = 0.0
				else
					s.launchDelay = (tonumber(s.launchDelay) or 0) - dt
					if s.launchDelay <= 0 then
						s.launchDelay = 0.0
						s.elapsed     = 0.0
					end
				end
			end
			if s.active and (s.waitingProbe or s.waitingConfirm or (tonumber(s.launchDelay) or 0) > 0) then
				alive = alive + 1
				WindowSetShowing(s.winName, false)
			elseif s.active then
				s.elapsed = s.elapsed + dt
				if s.elapsed >= s.duration then
					s.active = false
					ReleaseTrackedProbe(s)
					WindowSetShowing(s.winName, false)
				else
					alive = alive + 1
					-- BUG-223: Re-align EB muzzle (s.sx, s.sy) onto caster's enemy-facing front side whenever live probe updates!
					if probeResolved and footX and footY then
						local cx = footX
						local cy = footY - tileHalfUI * 1.38
						local edx = s.ex - cx
						local edy = s.ey - cy
						local eLen = math.sqrt(edx * edx + edy * edy)
						if eLen >= 8.0 then
							s.sx = cx + (edx / eLen) * tileHalfUI * 1.85
							s.sy = cy + (edy / eLen) * tileHalfUI * 1.45
						end
					end
					local prog = Clamp(s.elapsed / s.duration, 0.0, 1.0)
					local fIdx = math.min(15, math.floor(prog * 16.0))
					local dx = s.ex - s.sx
					local dy = s.ey - s.sy
					local dist = math.sqrt(dx * dx + dy * dy)
					if dist < 24.0 then
						dx, dy, dist = 120.0, 60.0, 134.16
					end
					local isWave  = (s.ebStyle == "wave_cannon")
					local beamTex = isWave and "artemis_eb_wave_beam" or "artemis_zoltraak_beam"
					-- BUG-357: Use dedicated EB luminous cobalt-blue impact (keeps artemis_zoltraak_impact untouched for MA)
					local impTex  = isWave and "artemis_eb_wave_impact" or "artemis_eb_zoltraak_impact"
					-- BUG-223 / BUG-226: Wave Cannon stops squarely on target; Zoltraak restores full 220..420px piercing laser past enemy
					local ux = dx / dist
					local uy = dy / dist
					local overPierce
					if isWave then
						overPierce = Clamp(tileHalfUI * 0.65, 10, 24)
					else
						overPierce = Clamp(math.max(dist * 0.65, tileHalfUI * 12.0), 220, 420)
					end
					local pierceEx = s.ex + ux * overPierce
					local pierceEy = s.ey + uy * overPierce
					local midX = math.floor((s.sx + pierceEx) * 0.5 + 0.5)
					local midY = math.floor((s.sy + pierceEy) * 0.5 + 0.5)
					local pierceDist = dist + overPierce
					local minSpan = isWave and 160 or 260
					local beamSpan = Clamp(math.floor((pierceDist / 0.86) * 0.5 + 0.5) * 2, minSpan, 1360)
					local angleDeg = math.deg(math.atan2(dy, dx))
					local alphaB = (prog < 0.74) and 1.0 or Clamp((1.0 - prog) / 0.26, 0.0, 1.0)

					-- Beam (1:1 square rotated cleanly around exact midpoint!) (BUG-216: Zoltraak / Wave Cannon switch)
					WindowSetDimensions(s.beamName, beamSpan, beamSpan)
					WindowClearAnchors(s.beamName)
					WindowAddAnchor(s.beamName, "topleft", s.winName, "center", midX, midY)
					if s.lastFrame ~= fIdx or s.lastTex ~= beamTex then
						local col, row = (fIdx % 4) * 256, math.floor(fIdx / 4) * 256
						DynamicImageSetTexture(s.beamName, beamTex, col, row)
						if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.beamName, 256, 256) end
						DynamicImageSetTextureScale(s.beamName, 1.0)

						DynamicImageSetTexture(s.recoilName, impTex, col, row)
						if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.recoilName, 256, 256) end
						DynamicImageSetTextureScale(s.recoilName, 1.0)

						DynamicImageSetTexture(s.impactName, impTex, col, row)
						if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.impactName, 256, 256) end
						DynamicImageSetTextureScale(s.impactName, 1.0)
						s.lastFrame = fIdx
						s.lastTex   = beamTex
					end
					if DynamicImageSetRotation then DynamicImageSetRotation(s.beamName, angleDeg) end
					-- BUG-357: Unattenuated (255,255,255) so baked white-blue core + electric cobalt-blue halo shines at 100%
					WindowSetTintColor(s.beamName, 255, 255, 255)
					WindowSetAlpha(s.beamName, alphaB)
					WindowSetShowing(s.beamName, true)

					-- Muzzle Recoil Gate / Wave Cannon Flash at (sx, sy) (BUG-215 / BUG-216)
					local recSz
					if isWave then
						local recScale = 0.88 + 0.28 * prog
						recSz = Clamp(math.floor((tileHalfUI * 6.4 * recScale) * 0.5 + 0.5) * 2, 84, 256)
					else
						local recScale = 0.90 + 0.22 * prog
						recSz = Clamp(math.floor((tileHalfUI * 5.6 * recScale) * 0.5 + 0.5) * 2, 76, 232)
					end
					WindowSetDimensions(s.recoilName, recSz, recSz)
					WindowClearAnchors(s.recoilName)
					WindowAddAnchor(s.recoilName, "topleft", s.winName, "center", math.floor(s.sx + 0.5), math.floor(s.sy + 0.5))
					if DynamicImageSetRotation then DynamicImageSetRotation(s.recoilName, 0) end
					WindowSetTintColor(s.recoilName, 255, 255, 255)
					WindowSetAlpha(s.recoilName, alphaB * (isWave and 0.96 or 0.92))
					WindowSetShowing(s.recoilName, true)

					-- Target Impact / Wave Cannon Shockwave Detonation at (ex, ey) (BUG-174 / BUG-175 / BUG-215 / BUG-216 / BUG-223)
					local impSz
					if isWave then
						local impScale = 0.86 + 0.24 * prog
						impSz = Clamp(math.floor((tileHalfUI * 8.2 * impScale) * 0.5 + 0.5) * 2, 104, 296)
					else
						local impScale = 0.92 + 0.16 * prog
						impSz = Clamp(math.floor((tileHalfUI * 6.6 * impScale) * 0.5 + 0.5) * 2, 92, 236)
					end
					WindowSetDimensions(s.impactName, impSz, impSz)
					WindowClearAnchors(s.impactName)
					WindowAddAnchor(s.impactName, "topleft", s.winName, "center", math.floor(s.ex + 0.5), math.floor(s.ey + 0.5))
					if DynamicImageSetRotation then DynamicImageSetRotation(s.impactName, 0) end
					WindowSetTintColor(s.impactName, 255, 255, 255)
					WindowSetAlpha(s.impactName, alphaB)
					WindowSetShowing(s.impactName, true)

					WindowSetShowing(s.winName, true)
				end
			end
		end
	end

	-- 2) FS Heavenly Crimson Flame Pillar Pool
	for i = 1, 2 do
		local s = z.fsSlots[i]
		if s and s.active and DoesWindowNameExist(s.winName) then
			local fsResolved = false
			if s.attachedId ~= 0 and s.probeName and DoesWindowNameExist(s.probeName) then
				local px, py = FE.ReadAttachedProbeScreenPos(s.probeName, rootScale)
				if px and py then
					s.tx = px / rootScale
					-- BUG-174 / BUG-175: +1.80*tileHalfUI below overhead probe lands squarely at enemy feet
					s.ty = (py / rootScale) + tileHalfUI * 1.80
					fsResolved = true
				end
			end
			if s.waitingProbe then
				s.probeWaitAge = (s.probeWaitAge or 0.0) + dt
				if fsResolved or s.probeWaitAge >= 0.10 then
					s.waitingProbe = false
					s.elapsed = 0.0
				end
			end
			-- BUG-263 Layer 2: Hidden mana/damage confirmation gate (max 0.18s) for Path A manual cursor release
			if s.waitingConfirm then
				s.confirmWaitAge = (s.confirmWaitAge or 0.0) + dt
				local curManaChk = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
				local manaDropped = ((tonumber(s.manaAtFire) or 0) > 0) and (((tonumber(s.manaAtFire) or 0) - curManaChk) >= 1)
				local startDropped = ((tonumber(s.castStartMana) or 0) > 0) and (((tonumber(s.castStartMana) or 0) - curManaChk) >= (tonumber(s.confirmMinStartDrop) or 6))
				if s.dmgConfirmed == true or manaDropped or startDropped then
					s.waitingConfirm = false
					s.manaVerified   = true
					s.elapsed        = 0.0
				elseif s.confirmWaitAge >= 0.18 then
					s.active         = false
					s.waitingConfirm = false
					ReleaseTrackedProbe(s)
					WindowSetShowing(s.winName, false)
				end
			end
			if s.active and (s.waitingProbe or s.waitingConfirm) then
				alive = alive + 1
				WindowSetShowing(s.winName, false)
			elseif s.active then
				s.elapsed = s.elapsed + dt
				-- BUG-260: At Phase 1->2 boundary (0.26s), verify FS actually fired on server (mana consumed or real damage confirmed).
				-- Prevents crimson flame pillar misfiring on out-of-range / LoS-blocked / ground-misclick cursor releases.
				local abortedUncast = false
				if s.verifyManaDrop and not s.manaVerified and s.elapsed >= 0.26 then
					s.manaVerified = true
					if not s.dmgConfirmed and (tonumber(s.manaAtFire) or 0) > 0 then
						local curManaChk = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or s.manaAtFire
						local dropFromFire  = (tonumber(s.manaAtFire) or 0) - curManaChk
						local dropFromStart = ((tonumber(s.castStartMana) or 0) > 0) and ((tonumber(s.castStartMana) or 0) - curManaChk) or 0
						if dropFromFire < 1 and dropFromStart < 6 then
							abortedUncast = true
						end
					end
				end
				if abortedUncast or s.elapsed >= s.duration then
					s.active = false
					ReleaseTrackedProbe(s)
					WindowSetShowing(s.winName, false)
				else
					alive = alive + 1
				-- BUG-225: 2-phase FS animation (0.00..0.26s ground/canopy summon & slim rise -> 0.26..1.00s roaring pillar through real dmg -> 1.00..1.32s smooth fadeout)
				local tFS  = s.elapsed
				local durF = s.duration or 1.32
				local pillarH  = Clamp(math.floor(tileHalfUI * 6.2 + 0.5), 112, 240)
				local canopySz = Clamp(math.floor((tileHalfUI * 7.4) * 0.5 + 0.5) * 2, 92, 260)
				local groundExp, canScale, pilWScale, pilHScale
				local groundAlpha, pilAlpha, canAlpha
				local gIdx, pIdx

				if tFS < 0.26 then
					local p1 = Clamp(tFS / 0.26, 0.0, 1.0)
					groundExp   = 0.42 + 0.62 * (1.0 - (1.0 - p1) ^ 2)
					canScale    = 0.32 + 0.68 * p1
					pilWScale   = 0.42 + 0.58 * (p1 ^ 1.25)
					pilHScale   = 0.50 + 0.62 * (p1 ^ 0.90)
					groundAlpha = 0.58 + 0.34 * p1
					pilAlpha    = 0.38 + 0.62 * p1
					canAlpha    = 0.48 + 0.46 * p1
					gIdx        = math.min(15, math.floor(p1 * 16.0))
					pIdx        = math.min(4, math.floor(p1 * 5.0))
				else
					local p2   = Clamp((tFS - 0.26) / math.max(0.10, durF - 0.26), 0.0, 1.0)
					local fade = (tFS < 1.00) and 1.0 or Clamp((durF - tFS) / math.max(0.05, durF - 1.00), 0.0, 1.0)
					groundExp   = 1.04 + 0.08 * math.sin(p2 * math.pi)
					canScale    = 1.0
					pilWScale   = 1.02 + 0.06 * math.sin(p2 * math.pi * 3.0)
					pilHScale   = 1.12
					groundAlpha = fade * 0.90
					pilAlpha    = fade
					canAlpha    = fade * 0.94
					gIdx        = math.floor(tFS * 16.0) % 16
					if tFS < 1.00 then
						local burnP = Clamp((tFS - 0.26) / 0.74, 0.0, 0.999)
						pIdx = 3 + (math.floor(burnP * 20.0) % 10)
					else
						local tailP = Clamp((tFS - 1.00) / math.max(0.05, durF - 1.00), 0.0, 1.0)
						pIdx = math.min(15, 13 + math.floor(tailP * 3.0))
					end
				end

				local groundSz = Clamp(math.floor((tileHalfUI * 6.8 * groundExp) * 0.5 + 0.5) * 2, 84, 270)
				local hostW = math.max(groundSz + 40, canopySz + 40, 320)
				local hostH = math.max(pillarH * 2 + canopySz + 60, 480)

				WindowSetDimensions(s.winName, hostW, hostH)
				WindowClearAnchors(s.winName)
				WindowAddAnchor(s.winName, "topleft", "Root", "center", math.floor(s.tx + 0.5), math.floor(s.ty + 0.5))

				-- Ground Shockwave Ring (compact vivid crimson-gold, distinct from EQ)
				WindowSetDimensions(s.groundName, groundSz, groundSz)
				WindowClearAnchors(s.groundName)
				WindowAddAnchor(s.groundName, "center", s.winName, "center", 0, 0)
				-- Bold Vertical Crimson Flame Pillar (bottom anchored squarely into ground ring center)
				local pilW = Clamp(math.floor((tileHalfUI * 7.6 * pilWScale) * 0.5 + 0.5) * 2, 56, 296)
				local pilH = math.max(64, math.floor(pillarH * pilHScale + 0.5))
				WindowSetDimensions(s.pillarName, pilW, pilH)
				WindowClearAnchors(s.pillarName)
				WindowAddAnchor(s.pillarName, "center", s.winName, "bottom", 0, math.floor(tileHalfUI * 0.35 + 0.5))
				-- Overhead Crimson Canopy Circle
				local curCan = math.max(64, math.floor((canopySz * canScale) * 0.5 + 0.5) * 2)
				WindowSetDimensions(s.canopyName, curCan, curCan)
				WindowClearAnchors(s.canopyName)
				WindowAddAnchor(s.canopyName, "center", s.winName, "center", 0, -pillarH)

				local fKey = gIdx * 16 + pIdx
				if s.lastFrame ~= fKey then
					local gCol, gRow = (gIdx % 4) * 256, math.floor(gIdx / 4) * 256
					local pCol, pRow = (pIdx % 4) * 256, math.floor(pIdx / 4) * 256
					local rev = (15 - gIdx) % 16
					local rCol, rRow = (rev % 4) * 256, math.floor(rev / 4) * 256
					DynamicImageSetTexture(s.groundName, "artemis_eq_charge_circle", gCol, gRow)
					if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.groundName, 256, 256) end
					DynamicImageSetTextureScale(s.groundName, 1.0)

					DynamicImageSetTexture(s.pillarName, "artemis_fs_pillar", pCol, pRow)
					if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.pillarName, 256, 256) end
					DynamicImageSetTextureScale(s.pillarName, 1.0)

					DynamicImageSetTexture(s.canopyName, "artemis_eq_charge_circle", rCol, rRow)
					if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.canopyName, 256, 256) end
					DynamicImageSetTextureScale(s.canopyName, 1.0)
					s.lastFrame = fKey
				end
				WindowSetTintColor(s.groundName, 255, 92, 68)
				WindowSetAlpha(s.groundName, groundAlpha)
				WindowSetShowing(s.groundName, true)

				WindowSetTintColor(s.pillarName, 255, 255, 255)
				WindowSetAlpha(s.pillarName, pilAlpha)
				WindowSetShowing(s.pillarName, true)

				WindowSetTintColor(s.canopyName, 255, 84, 72)
				WindowSetAlpha(s.canopyName, canAlpha)
				WindowSetShowing(s.canopyName, true)

				WindowSetShowing(s.winName, true)
				end
			end
		end
	end

	-- 3) EX Timed Clockwork Countdown Seal (2.0s) -> Delayed Detonation Burst (0.55s)
	for i = 1, 2 do
		local s = z.exSlots[i]
		if s and s.active and DoesWindowNameExist(s.winName) then
			local exResolved = false
			if s.attachedId ~= 0 and s.probeName and DoesWindowNameExist(s.probeName) then
				local px, py = FE.ReadAttachedProbeScreenPos(s.probeName, rootScale)
				if px and py then
					s.tx = px / rootScale
					-- BUG-174 / BUG-175: +1.80*tileHalfUI below overhead probe lands squarely at enemy feet
					s.ty = (py / rootScale) + tileHalfUI * 1.80
					exResolved = true
				end
			end
			if s.waitingProbe then
				s.probeWaitAge = (s.probeWaitAge or 0.0) + dt
				if exResolved or s.probeWaitAge >= 0.10 then
					s.waitingProbe = false
					s.elapsed = 0.0
				end
			end
			-- BUG-263 Layer 2: Hidden mana/damage confirmation gate (max 0.18s) for Path A manual cursor release
			if s.waitingConfirm then
				s.confirmWaitAge = (s.confirmWaitAge or 0.0) + dt
				local curManaChk = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
				local manaDropped = ((tonumber(s.manaAtFire) or 0) > 0) and (((tonumber(s.manaAtFire) or 0) - curManaChk) >= 1)
				local startDropped = ((tonumber(s.castStartMana) or 0) > 0) and (((tonumber(s.castStartMana) or 0) - curManaChk) >= (tonumber(s.confirmMinStartDrop) or 4))
				if s.dmgConfirmed == true or manaDropped or startDropped then
					s.waitingConfirm = false
					s.manaVerified   = true
					s.elapsed        = 0.0
				elseif s.confirmWaitAge >= 0.18 then
					s.active         = false
					s.waitingConfirm = false
					ReleaseTrackedProbe(s)
					WindowSetShowing(s.winName, false)
				end
			end
			if s.active and (s.waitingProbe or s.waitingConfirm) then
				alive = alive + 1
				WindowSetShowing(s.winName, false)
			elseif s.active then
				s.elapsed = s.elapsed + dt
				local totalDur = (s.countDur or 2.00) + (s.burstDur or 0.55)
				if s.elapsed >= totalDur then
					s.active = false
					ReleaseTrackedProbe(s)
					WindowSetShowing(s.winName, false)
				else
					alive = alive + 1

				local inCountdown = (s.elapsed < (s.countDur or 2.00))
				local hostSz = Clamp(math.floor(tileHalfUI * 15.0 + 60), 340, 580)
				WindowSetDimensions(s.winName, hostSz, hostSz)
				WindowClearAnchors(s.winName)
				WindowAddAnchor(s.winName, "topleft", "Root", "center", math.floor(s.tx + 0.5), math.floor(s.ty + 0.5))

				if inCountdown then
					local cProg = Clamp(s.elapsed / (s.countDur or 2.00), 0.0, 1.0)
					local fIdx = math.min(15, math.floor(cProg * 16.0))
					local shrink = 1.04 - 0.14 * cProg
					-- BUG-174: Slightly larger & brighter clockwork countdown seal for crisp readability over forest terrain
					local sealSz = Clamp(math.floor((tileHalfUI * 9.6 * shrink) * 0.5 + 0.5) * 2, 112, 360)
					WindowSetDimensions(s.sealName, sealSz, sealSz)
					WindowClearAnchors(s.sealName)
					WindowAddAnchor(s.sealName, "center", s.winName, "center", 0, 0)
					if s.lastPhase ~= 1 or s.lastFrame ~= fIdx then
						DynamicImageSetTexture(s.sealName, "artemis_ex_countdown", (fIdx % 4) * 256, math.floor(fIdx / 4) * 256)
						if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.sealName, 256, 256) end
						DynamicImageSetTextureScale(s.sealName, 1.0)
						s.lastPhase = 1
						s.lastFrame = fIdx
					end
					local hot = (cProg >= 0.82) and ((cProg - 0.82) / 0.18) or 0.0
					WindowSetTintColor(s.sealName, 255, math.floor(240 + 15 * hot + 0.5), math.floor(220 + 35 * hot + 0.5))
					WindowSetAlpha(s.sealName, 0.95 + 0.05 * hot)
					WindowSetShowing(s.sealName, true)
					WindowSetShowing(s.burstName, false)
				else
					local bProg = Clamp((s.elapsed - (s.countDur or 2.00)) / (s.burstDur or 0.55), 0.0, 1.0)
					local fIdx = math.min(15, math.floor(bProg * 16.0))
					local burstSz = Clamp(math.floor((tileHalfUI * 13.8) * 0.5 + 0.5) * 2, 160, 520)
					local fade = (bProg < 0.55) and 1.0 or Clamp((1.0 - bProg) / 0.45, 0.0, 1.0)
					WindowSetDimensions(s.burstName, burstSz, burstSz)
					WindowClearAnchors(s.burstName)
					WindowAddAnchor(s.burstName, "center", s.winName, "center", 0, 0)
					if s.lastPhase ~= 2 or s.lastFrame ~= fIdx then
						DynamicImageSetTexture(s.burstName, "artemis_ex_detonate", (fIdx % 4) * 256, math.floor(fIdx / 4) * 256)
						if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.burstName, 256, 256) end
						DynamicImageSetTextureScale(s.burstName, 1.0)
						s.lastPhase = 2
						s.lastFrame = fIdx
					end
					WindowSetTintColor(s.burstName, 255, 255, 255)
					WindowSetAlpha(s.burstName, fade)
					WindowSetShowing(s.sealName, false)
					WindowSetShowing(s.burstName, true)
				end
				WindowSetShowing(s.winName, true)
				end
			end
		end
	end

	z.activeCount = alive
end

----------------------------------------------------------------
-- 9.5. Low/Mid-Circle Attack Spell VFX (MA / Harm / FB / LT — Plan A, BUG-178)
--   NO casting circle, NO hold circle: fire & impact only!
--   Zero-Destroy 4-slot pool, deterministic 3-path trigger (NO mana guessing)
----------------------------------------------------------------
local function EnsureLowAttackSlot(idx)
	local la = FE.LowAttack
	local s = la.slots[idx]
	if s and s.winName and DoesWindowNameExist(s.winName) then return s end
	local winName    = "ArtemisLowAtkVFX_" .. tostring(idx)
	local projName   = winName .. "Proj"
	local impactName = winName .. "Impact"
	local probeName  = winName .. "Probe"
	-- BUG-179: Use real templates defined in Core/Primitives.xml (ArtemisFieldOverlayHostTemplate / ArtemisFieldSpriteTemplate) with pcall & existence guards
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(winName) then
			WindowSetHandleInput(winName, false)
			if WindowSetLayer and Window and Window.Layers and Window.Layers.BACKGROUND then
				pcall(WindowSetLayer, winName, Window.Layers.BACKGROUND)
			end
			WindowSetShowing(winName, false)

			pcall(CreateWindowFromTemplate, projName, "ArtemisFieldSpriteTemplate", winName)
			pcall(CreateWindowFromTemplate, impactName, "ArtemisFieldSpriteTemplate", winName)
			for _, n in ipairs({ projName, impactName }) do
				if DoesWindowNameExist(n) then
					WindowSetHandleInput(n, false)
					WindowSetShowing(n, false)
				end
			end
		end
	end
	if not DoesWindowNameExist(probeName) then
		pcall(CreateWindowFromTemplate, probeName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(probeName) then
			WindowSetDimensions(probeName, 2, 2)
			WindowSetAlpha(probeName, 0.0)
			WindowSetHandleInput(probeName, false)
			WindowSetShowing(probeName, false)
		end
	end
	s = {
		idx        = idx,
		winName    = winName,
		projName   = projName,
		impactName = impactName,
		probeName  = probeName,
		attachedId = 0,
		active     = false,
		isPreview  = false,
		spellId    = 0,
		def        = nil,
		firedAt    = -999.0,
		elapsed    = 0.0,
		duration   = 0.32,
		sx         = 0,
		sy         = 0,
		ex         = 0,
		ey         = 0,
		targetId   = 0,
		lastFrame  = -1,
		lastImpF   = -1,
	}
	la.slots[idx] = s
	return s
end

function FE.HideAllLowAttackEffects()
	local la = FE.LowAttack
	if not la then return end
	la.pending = nil
	for i = 1, 4 do
		local s = la.slots[i]
		if s then
			s.active = false
			ReleaseTrackedProbe(s)
			if DoesWindowNameExist(s.winName) then
				WindowSetShowing(s.winName, false)
			end
		end
	end
	la.activeCount = 0
end

local function PickLowAttackSlot()
	local la = FE.LowAttack
	local oldest = nil
	for i = 1, 4 do
		local s = EnsureLowAttackSlot(i)
		if not s.active then return s end
		if not oldest or (s.elapsed or 0) > (oldest.elapsed or 0) then
			oldest = s
		end
	end
	return oldest
end

function FE.FireLowAttack(spellId, explicitTargetId, isPreview)
	if not isPreview and FE.Settings.mageryLowAttackVfxEnabled ~= true then return false end
	local sid = tonumber(spellId) or 0
	local def = FE.LOW_ATTACK_SPELLS and FE.LOW_ATTACK_SPELLS[sid]
	if not def then return false end
	local la = FE.LowAttack
	if not isPreview and la and la.pending and la.pending.spellId == sid and la.pending.fired then
		return false
	end

	local rootScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rootScale <= 0.05 then rootScale = 1.0 end
	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local footX, footY = FE.GetFootCenterUICoords()
	local cx = footX or 960
	local cy = (footY or 540) - tileHalfUI * 1.38
	local cc = FE.CastCircle
	local dir = (cc and cc.selfDir) or { dx = 0.8944, dy = 0.4472 }

	local ex, ey, tgtMobId = nil, nil, (not isPreview and tonumber(explicitTargetId)) or 0
	local startCoordsUnresolved = false
	-- BUG-181: Suppress 1-frame flicker on clearly out-of-range/offscreen targets (>12 tiles) BEFORE marking fired (Path D can still rescue if server accepts)
	if not isPreview and tgtMobId > 0 and GetDistanceFromPlayer then
		local okD, rawD = pcall(GetDistanceFromPlayer, tgtMobId)
		local dist = okD and tonumber(rawD) or nil
		if dist and (dist < 0 or dist > 12) then
			return false
		end
	end
	if isPreview then
		local fireDist = Clamp(tileHalfUI * 10.5, 150, 360)
		ex = cx + (dir.dx or 0.8944) * fireDist
		ey = cy + (dir.dy or 0.4472) * fireDist * ((math.abs(dir.dy or 0) >= 0.90) and 0.82 or 1.0)
		tgtMobId = 0
	elseif tgtMobId > 0 then
		ex, ey = ResolveMobileBodyUIPos(tgtMobId, rootScale, tileHalfUI)
		if not ex or not ey then
			startCoordsUnresolved = true
			local fireDist = Clamp(tileHalfUI * 10.5, 150, 360)
			ex = cx + (dir.dx or 0.8944) * fireDist
			ey = cy + (dir.dy or 0.4472) * fireDist * ((math.abs(dir.dy or 0) >= 0.90) and 0.82 or 1.0)
		end
	else
		ex, ey, tgtMobId = FE.ResolveZoltraakTargetCoords(cx, cy, dir, tileHalfUI, rootScale)
		-- BUG-263 Layer 1: Never fire production single-target low-circle attack spell into empty ground (tgtMobId <= 0).
		-- Clear holding/cursorSeen while keeping fired = false so Path D can still rescue if a real hit lands!
		if (tonumber(tgtMobId) or 0) <= 0 then
			if la and la.pending and la.pending.spellId == sid then
				la.pending.holding    = false
				la.pending.cursorSeen = false
			end
			return false
		end
		if tgtMobId > 0 and GetDistanceFromPlayer then
			local okD, rawD = pcall(GetDistanceFromPlayer, tgtMobId)
			local dist = okD and tonumber(rawD) or nil
			if dist and (dist < 0 or dist > 12) then
				return false
			end
		end
		if (not ex or not ey) and tgtMobId > 0 then
			startCoordsUnresolved = true
			local fireDist = Clamp(tileHalfUI * 10.5, 150, 360)
			ex = cx + (dir.dx or 0.8944) * fireDist
			ey = cy + (dir.dy or 0.4472) * fireDist * ((math.abs(dir.dy or 0) >= 0.90) and 0.82 or 1.0)
		end
	end

	local castStartManaL = 0
	if not isPreview and la and la.pending and la.pending.spellId == sid then
		castStartManaL = math.max(tonumber(la.pending.castPeakMana) or 0, tonumber(la.pending.castStartMana) or 0)
		la.pending.fired   = true
		la.pending.holding = false
	end

	-- Always start projectiles from caster's enemy-facing front side (+1.65*tileHalfUI) so beam NEVER pierces caster!
	local sx, sy = cx, cy
	if def.mode == "PROJ" and ex and ey then
		local edx = ex - cx
		local edy = ey - cy
		local eLen = math.sqrt(edx * edx + edy * edy)
		if eLen >= 8.0 then
			sx = cx + (edx / eLen) * tileHalfUI * 1.65
			sy = cy + (edy / eLen) * tileHalfUI * 1.30
		end
	end

	local s = PickLowAttackSlot()
	if not s or not s.winName or not DoesWindowNameExist(s.winName) then return false end
	ReleaseTrackedProbe(s)
	local doWait          = (startCoordsUnresolved and tgtMobId > 0 and not isPreview)
	local isProvisionalL  = (not isPreview) and ((tonumber(explicitTargetId) or 0) <= 0)
	local curManaNowL     = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
	s.active              = true
	s.isPreview           = (isPreview == true)
	s.spellId             = sid
	s.def                 = def
	s.firedAt             = FE.State.clock or 0.0
	s.elapsed             = 0.0
	s.phase               = 1
	s.phaseElapsed        = 0.0
	s.flightDur           = (isPreview == true) and (def.previewFlightDur or 0.42) or (def.flightDur or 0.80)
	s.impactDur           = def.impactDur or 0.28
	s.duration            = def.dur or ((s.flightDur or 0.80) + (s.impactDur or 0.28))
	s.sx                  = sx
	s.sy                  = sy
	s.ex                  = ex or (cx + 180)
	s.ey                  = ey or cy
	s.targetId            = tgtMobId
	s.targetProvisional   = isProvisionalL
	s.dmgConfirmed        = false
	s.waitingConfirm      = isProvisionalL
	s.confirmWaitAge      = 0.0
	s.manaAtFire          = curManaNowL
	s.castStartMana       = castStartManaL
	s.confirmMinStartDrop = 1
	s.manaVerified        = (not isProvisionalL)
	s.lastFrame           = -1
	s.lastImpF            = -1
	s.waitingProbe        = doWait
	s.probeWaitAge        = 0.0
	if (doWait or s.waitingConfirm) and DoesWindowNameExist(s.winName) then WindowSetShowing(s.winName, false) end

	if def.mode == "PROJ" then
		local scrW = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920) / rootScale
		local scrH = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080) / rootScale
		WindowSetDimensions(s.winName, math.floor(scrW + 0.5), math.floor(scrH + 0.5))
		WindowClearAnchors(s.winName)
		WindowAddAnchor(s.winName, "topleft", "Root", "topleft", 0, 0)
	end
	if tgtMobId > 0 then
		AttachZoltraakProbe(s, tgtMobId)
	end
	la.activeCount = math.max(1, la.activeCount or 0)
	return true
end

function FE.PreviewLowAttackVfx(spellKey)
	local map = { MA = 5, Harm = 12, FB = 18, LT = 30 }
	local sid = map[tostring(spellKey or "MA")] or 5
	FE.UpdateCameraAndTileMetrics(0.05)
	FE.UpdateSelfMoveDirection()
	FE.FireLowAttack(sid, 0, true)
end

function FE.UpdateLowAttackEffects(dt)
	local la = FE.LowAttack
	if not la then return end

	local nowClk = FE.State.clock or 0.0
	local cc = FE.CastCircle
	local rootScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rootScale <= 0.05 then rootScale = 1.0 end
	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local myId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0

	-- 1. Silent Pending Low-Circle Tracker (Path A: Manual Cursor Release; NO cast circle, NO mana guessing!)
	local lp = la.pending
	if lp then
		local curCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
		local hpCur = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentHealth)) or 1
		if lp.fired or lp.fizzled or hpCur <= 0 or (nowClk - (lp.startedAt or 0)) > 12.0 then
			la.pending = nil
		else
			local curManaLp = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
			if curManaLp > (lp.castPeakMana or 0) then
				lp.castPeakMana = curManaLp
			end
			if curCursor then
				lp.cursorSeen = true
			end
			-- Pre-attach target probe so 1st frame coordinates are exact
			local hovId = (WindowData and WindowData.ItemProperties and tonumber(WindowData.ItemProperties.CurrentHover)) or 0
			if hovId <= 0 and ObjectHandleWindow and tonumber(ObjectHandleWindow.mouseOverId) then
				hovId = tonumber(ObjectHandleWindow.mouseOverId) or 0
			end
			if hovId > 0 and hovId ~= myId then
				if cc then
					cc.lastHoverMobId = hovId
					cc.lastHoverMobAt = nowClk
				end
				if FE.EnsureTargetProbeAttached then FE.EnsureTargetProbeAttached(hovId) end
			else
				local curTgt = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
				if curTgt > 0 and curTgt ~= myId and FE.EnsureTargetProbeAttached then
					FE.EnsureTargetProbeAttached(curTgt)
				end
			end

			if lp.cursorSeen and not curCursor then
				local cancelled = (cc and (nowClk - (cc.lastCancelAt or -999.0)) <= 0.30) or false
				if not cancelled then
					FE.FireLowAttack(lp.spellId, 0, false)
				else
					la.pending = nil
				end
			end
		end
	end

	-- 2. Snap any untracked 3D-clicked LowAttack slot on CurrentTarget update
	local ctL = WindowData and WindowData.CurrentTarget
	local curTgtL = (ctL and (ctL.HasTarget == true or ctL.HasTarget == 1) and tonumber(ctL.TargetId)) or 0
	if curTgtL > 0 and curTgtL ~= myId and curTgtL ~= (la._lastSeenCurTgtId or 0) then
		la._lastSeenCurTgtId = curTgtL
		if FE.SnapUntrackedZoltraakToMobile then
			FE.SnapUntrackedZoltraakToMobile(curTgtL, nowClk, 0.30, true, false)
		end
	elseif curTgtL == 0 then
		la._lastSeenCurTgtId = 0
	end

	-- 3. Animate Active Low-Attack Pool Slots (1..4)
	local footX, footY = FE.GetFootCenterUICoords()
	local alive = 0
	for i = 1, 4 do
		local s = la.slots[i]
		if s and s.active and s.def and DoesWindowNameExist(s.winName) then
			local def = s.def
			local laResolved = false
			if s.attachedId and s.attachedId ~= 0 and s.probeName and DoesWindowNameExist(s.probeName) then
				local px, py = FE.ReadAttachedProbeScreenPos(s.probeName, rootScale)
				if px and py then
					local yMul = def.yOff or 1.92
					s.ex = px / rootScale
					s.ey = (py / rootScale) + tileHalfUI * yMul
					laResolved = true
				end
			end
			if s.waitingProbe then
				s.probeWaitAge = (s.probeWaitAge or 0.0) + dt
				if laResolved or s.probeWaitAge >= 0.10 then
					if laResolved and def.mode == "PROJ" and footX and footY then
						local cx = footX
						local cy = footY - tileHalfUI * 1.38
						local edx = s.ex - cx
						local edy = s.ey - cy
						local eLen = math.sqrt(edx * edx + edy * edy)
						if eLen >= 8.0 then
							s.sx = cx + (edx / eLen) * tileHalfUI * 1.65
							s.sy = cy + (edy / eLen) * tileHalfUI * 1.30
						end
					end
					s.waitingProbe = false
					s.elapsed      = 0.0
					s.phaseElapsed = 0.0
				end
			end
			-- BUG-263 Layer 2: Hidden mana/damage confirmation gate (max 0.18s) for Path A manual cursor release
			if s.waitingConfirm then
				s.confirmWaitAge = (s.confirmWaitAge or 0.0) + dt
				local curManaChk = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
				local manaDropped = ((tonumber(s.manaAtFire) or 0) > 0) and (((tonumber(s.manaAtFire) or 0) - curManaChk) >= 1)
				local startDropped = ((tonumber(s.castStartMana) or 0) > 0) and (((tonumber(s.castStartMana) or 0) - curManaChk) >= (tonumber(s.confirmMinStartDrop) or 1))
				if s.dmgConfirmed == true or manaDropped or startDropped then
					s.waitingConfirm = false
					s.manaVerified   = true
					s.elapsed        = 0.0
					s.phaseElapsed   = 0.0
				elseif s.confirmWaitAge >= 0.18 then
					s.active         = false
					s.waitingConfirm = false
					ReleaseTrackedProbe(s)
					WindowSetShowing(s.winName, false)
				end
			end
			if s.active and (s.waitingProbe or s.waitingConfirm) then
				alive = alive + 1
				WindowSetShowing(s.winName, false)
			elseif s.active then
				s.elapsed = s.elapsed + dt
				local finished = false
				if def.mode == "PROJ" then
					s.phaseElapsed = (s.phaseElapsed or 0.0) + dt
					if (s.phase or 1) == 1 and s.phaseElapsed >= (s.flightDur or 0.80) then
						s.phase        = 2
						s.phaseElapsed = 0.0
						s.lastImpF     = -1
					end
					if s.phase == 2 and s.phaseElapsed >= (s.impactDur or 0.28) then
						finished = true
					end
				else
					if s.elapsed >= s.duration then
						finished = true
					end
				end

				if finished then
					s.active = false
					ReleaseTrackedProbe(s)
					WindowSetShowing(s.winName, false)
				else
					alive = alive + 1

				local prog = Clamp(s.elapsed / math.max(0.05, s.duration), 0.0, 1.0)
				local fIdx = math.min(15, math.floor(prog * 16.0))

				if def.mode == "PROJ" then
					-- BUG-180: 2-Phase Moving Projectile (Phase 1 Flight -> Phase 2 Damage-Synced Impact Burst)
					if (s.phase or 1) == 1 then
						local fProg = Clamp((s.phaseElapsed or 0.0) / math.max(0.05, s.flightDur or 0.80), 0.0, 1.0)
						-- Smooth ease-out-in acceleration so dart/fireball zips crisply into enemy chest
						local uPos = fProg * (0.85 + 0.15 * fProg)
						local curX = math.floor(s.sx + (s.ex - s.sx) * uPos + 0.5)
						local curY = math.floor(s.sy + (s.ey - s.sy) * uPos + 0.5)
						local dx = s.ex - s.sx
						local dy = s.ey - s.sy
						if (dx * dx + dy * dy) < 16.0 then dx, dy = 100.0, 50.0 end
						local angleDeg = math.deg(math.atan2(dy, dx))
						local projSz = Clamp(math.floor((tileHalfUI * (def.projMul or 4.4)) * 0.5 + 0.5) * 2, 68, def.projMax or 160)
						local pFrame = math.floor(s.elapsed * 28.0) % 16

						WindowSetDimensions(s.projName, projSz, projSz)
						WindowClearAnchors(s.projName)
						WindowAddAnchor(s.projName, "topleft", s.winName, "center", curX, curY)
						if s.lastFrame ~= pFrame then
							DynamicImageSetTexture(s.projName, def.tex, (pFrame % 4) * 256, math.floor(pFrame / 4) * 256)
							if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.projName, 256, 256) end
							DynamicImageSetTextureScale(s.projName, 1.0)
							s.lastFrame = pFrame
						end
						if DynamicImageSetRotation then DynamicImageSetRotation(s.projName, angleDeg) end
						WindowSetTintColor(s.projName, 255, 255, 255)
						WindowSetAlpha(s.projName, 1.0)
						WindowSetShowing(s.projName, true)
						WindowSetShowing(s.impactName, false)
					else
						-- Phase 2: Impact burst right on enemy chest synced with server damage arrival!
						WindowSetShowing(s.projName, false)
						local iProg = Clamp((s.phaseElapsed or 0.0) / math.max(0.05, s.impactDur or 0.28), 0.0, 1.0)
						local iIdx = math.min(15, math.floor(iProg * 16.0))
						local impSz = Clamp(math.floor((tileHalfUI * (def.impMul or 5.4)) * 0.5 + 0.5) * 2, 76, def.impMax or 180)
						local iAlpha = (iProg < 0.55) and 1.0 or Clamp((1.0 - iProg) / 0.45, 0.0, 1.0)
						WindowSetDimensions(s.impactName, impSz, impSz)
						WindowClearAnchors(s.impactName)
						WindowAddAnchor(s.impactName, "topleft", s.winName, "center", math.floor(s.ex + 0.5), math.floor(s.ey + 0.5))
						if s.lastImpF ~= iIdx then
							DynamicImageSetTexture(s.impactName, def.impTex or "artemis_zoltraak_impact", (iIdx % 4) * 256, math.floor(iIdx / 4) * 256)
							if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.impactName, 256, 256) end
							DynamicImageSetTextureScale(s.impactName, 1.0)
							s.lastImpF = iIdx
						end
						if DynamicImageSetRotation then DynamicImageSetRotation(s.impactName, 0) end
						local tCol = def.impTint or { 255, 255, 255 }
						WindowSetTintColor(s.impactName, tCol[1], tCol[2], tCol[3])
						WindowSetAlpha(s.impactName, iAlpha)
						WindowSetShowing(s.impactName, true)
					end
				elseif def.mode == "INSTANT" then
					-- Harm: Sharp asymmetric cyan-white ice shatter centered on enemy torso
					local sz = Clamp(math.floor((tileHalfUI * (def.szMul or 7.0)) * 0.5 + 0.5) * 2, 96, def.szMax or 210)
					local hostSz = sz + 24
					local fade = (prog < 0.58) and 1.0 or Clamp((1.0 - prog) / 0.42, 0.0, 1.0)
					WindowSetDimensions(s.winName, hostSz, hostSz)
					WindowClearAnchors(s.winName)
					WindowAddAnchor(s.winName, "topleft", "Root", "center", math.floor(s.ex + 0.5), math.floor(s.ey + 0.5))

					WindowSetDimensions(s.impactName, sz, sz)
					WindowClearAnchors(s.impactName)
					WindowAddAnchor(s.impactName, "center", s.winName, "center", 0, 0)
					if s.lastFrame ~= fIdx then
						DynamicImageSetTexture(s.impactName, def.tex, (fIdx % 4) * 256, math.floor(fIdx / 4) * 256)
						if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.impactName, 256, 256) end
						DynamicImageSetTextureScale(s.impactName, 1.0)
						s.lastFrame = fIdx
					end
					if DynamicImageSetRotation then DynamicImageSetRotation(s.impactName, 0) end
					WindowSetTintColor(s.impactName, 255, 255, 255)
					WindowSetAlpha(s.impactName, fade)
					WindowSetShowing(s.impactName, true)
					WindowSetShowing(s.projName, false)
				elseif def.mode == "BOLT" then
					-- LT: Vertical jagged branching lightning grounded squarely at enemy feet (top sky-fade, zero clip!)
					local bW = Clamp(math.floor((tileHalfUI * (def.wMul or 6.2)) * 0.5 + 0.5) * 2, 84, def.wMax or 190)
					local bH = Clamp(math.floor((tileHalfUI * (def.hMul or 10.5)) * 0.5 + 0.5) * 2, 160, def.hMax or 340)
					local hostW = bW + 24
					local hostH = bH * 2 + 24
					local fade = (prog < 0.60) and 1.0 or Clamp((1.0 - prog) / 0.40, 0.0, 1.0)
					WindowSetDimensions(s.winName, hostW, hostH)
					WindowClearAnchors(s.winName)
					WindowAddAnchor(s.winName, "topleft", "Root", "center", math.floor(s.ex + 0.5), math.floor(s.ey + 0.5))

					WindowSetDimensions(s.impactName, bW, bH)
					WindowClearAnchors(s.impactName)
					WindowAddAnchor(s.impactName, "center", s.winName, "bottom", 0, math.floor(tileHalfUI * 0.50 + 0.5))
					if s.lastFrame ~= fIdx then
						DynamicImageSetTexture(s.impactName, def.tex, (fIdx % 4) * 256, math.floor(fIdx / 4) * 256)
						if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.impactName, 256, 256) end
						DynamicImageSetTextureScale(s.impactName, 1.0)
						s.lastFrame = fIdx
					end
					if DynamicImageSetRotation then DynamicImageSetRotation(s.impactName, 0) end
					WindowSetTintColor(s.impactName, 255, 255, 255)
					WindowSetAlpha(s.impactName, fade)
					WindowSetShowing(s.impactName, true)
					WindowSetShowing(s.projName, false)
				end

					WindowSetShowing(s.winName, true)
				end
			end
		end
	end

	la.activeCount = alive
end

----------------------------------------------------------------
-- 9.6. Bushido Evasion Damage-Cut (*evades*) Parry Flash Pool (BUG-184)
--   Zero-Destroy 3-slot pool, 100% server-confirmed *evades* hook, 0.00ms idle cost
----------------------------------------------------------------
FE.EvadeParry = FE.EvadeParry or {
	slots       = {},
	activeCount = 0,
	angleIdx    = 0,
	demoTimers  = nil,
}

local EVADE_PARRY_ANGLES_DEG = { 22, 158, -38, 212, -142 }

local function EnsureEvadeParrySlot(idx)
	local ep = FE.EvadeParry
	local s = ep.slots[idx]
	if s and s.winName and DoesWindowNameExist(s.winName) then return s end
	local winName = "ArtemisEvadeParry_" .. tostring(idx)
	local imgName = winName .. "Sprite"
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(winName) then
			WindowSetHandleInput(winName, false)
			if WindowSetLayer and Window and Window.Layers and Window.Layers.BACKGROUND then
				pcall(WindowSetLayer, winName, Window.Layers.BACKGROUND)
			end
			WindowSetShowing(winName, false)
			pcall(CreateWindowFromTemplate, imgName, "ArtemisFieldSpriteTemplate", winName)
			if DoesWindowNameExist(imgName) then
				WindowSetHandleInput(imgName, false)
				WindowSetShowing(imgName, false)
			end
		end
	end
	s = {
		idx       = idx,
		winName   = winName,
		imgName   = imgName,
		active    = false,
		elapsed   = 0.0,
		duration  = 0.44,
		angleDeg  = 22,
		rotDeg    = 22,
		lastFrame = -1,
	}
	ep.slots[idx] = s
	return s
end

function FE.HideAllEvadeParryEffects()
	local ep = FE.EvadeParry
	if not ep then return end
	ep.demoTimers = nil
	for i = 1, 3 do
		local s = ep.slots[i]
		if s then
			s.active = false
			if DoesWindowNameExist(s.winName) then
				WindowSetShowing(s.winName, false)
			end
		end
	end
	ep.activeCount = 0
end

function FE.TriggerEvasionDeflect(isPreview)
	if not isPreview then
		if FE.Settings.evasionEnabled ~= true or FE.Settings.evasionDeflectVfxEnabled == false then
			return false
		end
	end
	local ep = FE.EvadeParry
	if not ep then return false end

	-- Pick free slot or recycle oldest
	local slot = nil
	for i = 1, 3 do
		local s = EnsureEvadeParrySlot(i)
		if not s.active then
			slot = s
			break
		end
		if not slot or (s.elapsed or 0) > (slot.elapsed or 0) then
			slot = s
		end
	end
	if not slot or not slot.winName or not DoesWindowNameExist(slot.winName) then
		return false
	end

	ep.angleIdx = ((ep.angleIdx or 0) % #EVADE_PARRY_ANGLES_DEG) + 1
	local deg = EVADE_PARRY_ANGLES_DEG[ep.angleIdx]
	slot.active    = true
	slot.elapsed   = 0.0
	slot.duration  = 0.44
	slot.angleDeg  = deg
	-- BUG-186: Exact gyro-center rotation so analytic sweeping light blade hugs EVA-3 perimeter 1:1
	slot.rotDeg    = (deg % 360)
	slot.lastFrame = -1
	ep.activeCount = math.max(1, ep.activeCount or 0)

	-- Trigger momentary gold-white metallic flash + 9% pulse on existing Evasion gyro ring!
	if FE.State then
		FE.State.shieldDeflectFlash = 0.28
	end
	return true
end

function FE.PreviewEvasionDeflect()
	FE.UpdateCameraAndTileMetrics(0.05)
	if FE.TriggerShield then
		FE.TriggerShield("EVASION", 3.2, true)
	end
	FE.TriggerEvasionDeflect(true)
	FE.EvadeParry.demoTimers = { 0.55, 1.15 }
end

function FE.OnOverheadTextArrived(tid, sourceId, wtext)
	local wantEvade  = (FE.Settings.evasionEnabled == true and FE.Settings.evasionDeflectVfxEnabled ~= false)
	local wantRecall = (FE.Settings.recallPortalVfxEnabled == true)
	local wantMeteor = (FE.Settings.meteorSwarmVfxEnabled == true)
	if not wantEvade and not wantRecall and not wantMeteor then
		return
	end
	local myId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if myId <= 0 or tonumber(sourceId) ~= myId then
		return
	end
	if not wtext then return end
	local str = (Artemis and Artemis.S and Artemis.S(wtext)) or (WStringToString and WStringToString(wtext)) or ""
	if str == "" then return end
	local low = string.lower(string.gsub(str, "^%s*(.-)%s*$", "%1"))
	if wantEvade and (low == "*evades*" or string.find(low, "*evades*", 1, true)) then
		FE.TriggerEvasionDeflect(false)
	end
	-- BUG-217 / BUG-219: Path B (Runebook / Runic Atlas / Scroll / Direct cast overhead words — Recall ONLY)
	if wantRecall and FE.TriggerRecallPortal then
		if low == "kal ort por" or string.find(low, "kal ort por", 1, true) then
			FE.TriggerRecallPortal("RECALL", false, false)
		end
	end
	-- BUG-218: Meteor Swarm overhead incantation backup ("Flam Kal Des Ylem")
	if wantMeteor and FE.ArmMeteorSwarmPending then
		if low == "flam kal des ylem" or string.find(low, "flam kal des ylem", 1, true) then
			FE.ArmMeteorSwarmPending()
		end
	end
end

function FE.UpdateEvadeParryEffects(dt)
	local ep = FE.EvadeParry
	if not ep then return end

	-- Demo timers for preview multi-parry burst
	if ep.demoTimers and #ep.demoTimers > 0 then
		local remain = {}
		for i = 1, #ep.demoTimers do
			local tRem = ep.demoTimers[i] - dt
			if tRem <= 0 then
				FE.TriggerEvasionDeflect(true)
			else
				remain[#remain + 1] = tRem
			end
		end
		ep.demoTimers = (#remain > 0) and remain or nil
	end

	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local S  = FE.Settings
	local domeScale = Clamp(tonumber(S.evasionScale) or 1.00, 0.70, 1.40)
	-- BUG-186: Anchor directly to EVA-3 gyro center (FE.GetDomeAnchorOffset) with 1.38x sprite scale
	-- so r_ring = 0.305 matches EVA-3 outer ring curvature 1:1 at every rotation angle!
	local domePx    = Clamp(math.floor(tileHalfUI * 9.5 * domeScale + 0.5), 64, 620)
	local sz        = Clamp(math.floor((domePx * 1.38) * 0.5 + 0.5) * 2, 160, 560)
	local hostSz    = sz + 16
	local anchorWin = DoesWindowNameExist("ResizeWindow") and "ResizeWindow" or "Root"
	local domeOx, domeOy = FE.GetDomeAnchorOffset()

	local alive = 0
	for i = 1, 3 do
		local s = ep.slots[i]
		if s and s.active and DoesWindowNameExist(s.winName) then
			s.elapsed = s.elapsed + dt
			if s.elapsed >= (s.duration or 0.44) then
				s.active = false
				WindowSetShowing(s.winName, false)
			else
				alive = alive + 1
				local prog  = Clamp(s.elapsed / (s.duration or 0.44), 0.0, 1.0)
				local fIdx  = math.min(15, math.floor(prog * 16.0))
				local alpha = (prog < 0.80) and 1.0 or Clamp((1.0 - prog) / 0.20, 0.0, 1.0)

				WindowSetDimensions(s.winName, hostSz, hostSz)
				WindowClearAnchors(s.winName)
				WindowAddAnchor(s.winName, "center", anchorWin, "center", domeOx, domeOy)

				if DoesWindowNameExist(s.imgName) then
					WindowSetDimensions(s.imgName, sz, sz)
					WindowClearAnchors(s.imgName)
					WindowAddAnchor(s.imgName, "center", s.winName, "center", 0, 0)
					if s.lastFrame ~= fIdx then
						DynamicImageSetTexture(s.imgName, "artemis_evade_parry_flash", (fIdx % 4) * 256, math.floor(fIdx / 4) * 256)
						if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(s.imgName, 256, 256) end
						DynamicImageSetTextureScale(s.imgName, 1.0)
						s.lastFrame = fIdx
					end
					if DynamicImageSetRotation then DynamicImageSetRotation(s.imgName, s.rotDeg or 0) end
					WindowSetTintColor(s.imgName, 255, 255, 255)
					WindowSetAlpha(s.imgName, alpha)
					WindowSetShowing(s.imgName, true)
				end
				WindowSetShowing(s.winName, true)
			end
		end
	end

	ep.activeCount = alive
end

----------------------------------------------------------------
-- 9F. Bushido Evasion One-Shot 3D Aura Cast Dome (BUG-187, Zero-Destroy, 0.00ms Idle)
----------------------------------------------------------------
local function EnsureEvadeCastDomeOverlay()
	local winName = FE.EVADE_CAST_DOME_WIN
	local imgName = winName .. "Sprite"
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(winName) then
			WindowSetHandleInput(winName, false)
			if Window and Window.Layers and Window.Layers.BACKGROUND then
				pcall(WindowSetLayer, winName, Window.Layers.BACKGROUND)
			end
			WindowSetShowing(winName, false)
		end
	end
	if DoesWindowNameExist(winName) and not DoesWindowNameExist(imgName) then
		pcall(CreateWindowFromTemplate, imgName, "ArtemisFieldSpriteTemplate", winName)
		if DoesWindowNameExist(imgName) then
			WindowSetHandleInput(imgName, false)
			WindowSetShowing(imgName, false)
		end
	end
	return winName, imgName
end

function FE.HideEvadeCastDome()
	local st = FE.State
	if st then
		st.evadeCastDomeActive  = false
		st.evadeCastDomeShowing = false
	end
	if DoesWindowNameExist(FE.EVADE_CAST_DOME_WIN) then
		WindowSetShowing(FE.EVADE_CAST_DOME_WIN, false)
	end
end

function FE.TriggerEvasionCastDome(isPreview)
	local st = FE.State
	local S  = FE.Settings
	if not st or not S then return false end
	local mode = tostring(S.evasionCastDomeMode or "CONVERGE")
	if mode == "OFF" then
		FE.HideEvadeCastDome()
		return false
	end
	if not isPreview then
		if S.evasionEnabled ~= true then
			return false
		end
		local now = st.clock or 0.0
		if (now - (st.evadeCastDomeLastTrigger or -999.0)) < 0.80 then
			return false
		end
		st.evadeCastDomeLastTrigger = now
	end
	EnsureEvadeCastDomeOverlay()
	st.evadeCastDomeActive          = true
	st.evadeCastDomeElapsed         = 0.0
	st.evadeCastDomeDuration        = 0.58
	st.evadeCastDomeLastFrame       = -1
	st.evadeCastDomeThemeKey        = S.evasionTheme or st.shieldThemeKey or "COSMIC"
	st.evadeCastDomeMode            = mode
	st.evadeCastDomeConvergeFlashed = false
	return true
end

function FE.UpdateEvadeCastDome(dt)
	local st = FE.State
	if not st or st.evadeCastDomeActive ~= true then return end
	local S = FE.Settings
	if not st.shieldIsPreview and S.evasionEnabled ~= true then
		FE.HideEvadeCastDome()
		return
	end

	st.evadeCastDomeElapsed = (st.evadeCastDomeElapsed or 0.0) + dt
	local dur = st.evadeCastDomeDuration or 0.58
	if st.evadeCastDomeElapsed >= dur then
		FE.HideEvadeCastDome()
		return
	end

	local winName, imgName = EnsureEvadeCastDomeOverlay()
	if not DoesWindowNameExist(winName) or not DoesWindowNameExist(imgName) then
		return
	end

	local tileHalfUI = Clamp(tonumber(st.tileHalfUI) or 22.0, 9.0, 56.0)
	local domeScale  = Clamp(tonumber(S.evasionScale) or 1.00, 0.70, 1.40)
	local domePx     = Clamp(math.floor(tileHalfUI * 9.5 * domeScale + 0.5), 64, 620)
	local baseSz     = domePx * 1.66
	local prog       = Clamp(st.evadeCastDomeElapsed / dur, 0.0, 1.0)
	local mode       = st.evadeCastDomeMode or tostring(S.evasionCastDomeMode or "CONVERGE")

	local scaleMul   = 1.00
	local fIdx       = 0
	local alpha      = 0.92
	local whiteBoost = 0.25

	if mode == "EXPAND" then
		-- Mode A: Expand outward (1.66x -> ~2.12x) and dissolve gently
		if prog > 0.35 then
			local u = (prog - 0.35) / 0.65
			scaleMul = 1.00 + 0.28 * (1.0 - (1.0 - u) * (1.0 - u))
		end
		fIdx = math.min(15, math.floor(prog * 16.0))
		if prog > 0.38 then
			alpha = 0.92 * Clamp(1.0 - (((prog - 0.38) / 0.62) ^ 1.15), 0.0, 1.0)
		end
	else
		-- Mode B (Default): CONVERGE — expand wide (1.66x), lock briefly, then accelerate inward into EVA-3 gyro (~0.93x) + gyro flash!
		if prog <= 0.50 then
			scaleMul   = 1.00
			fIdx       = math.min(8, math.floor((prog / 0.50) * 9.0))
			whiteBoost = 0.25
		else
			local u      = (prog - 0.50) / 0.50
			local easeIn = u * u
			scaleMul     = 1.00 - 0.44 * easeIn
			fIdx         = math.min(11, 8 + math.floor(u * 4.0))
			whiteBoost   = 0.25 + 0.37 * u
		end
		if prog > 0.82 then
			alpha = 0.92 * Clamp((1.0 - prog) / 0.18, 0.0, 1.0)
		end
		if prog >= 0.86 and not st.evadeCastDomeConvergeFlashed then
			st.evadeCastDomeConvergeFlashed = true
			st.shieldDeflectFlash = math.max(tonumber(st.shieldDeflectFlash) or 0.0, 0.22)
		end
	end

	local sz         = Clamp(math.floor((baseSz * scaleMul) * 0.5 + 0.5) * 2, 120, 760)
	local hostSz     = sz + 16
	local anchorWin  = DoesWindowNameExist("ResizeWindow") and "ResizeWindow" or "Root"
	local domeOx, domeOy = FE.GetDomeAnchorOffset()
	local adjOy      = domeOy - math.floor(tileHalfUI * 0.15 + 0.5)

	local th = FE.DOME_THEMES[st.evadeCastDomeThemeKey] or FE.DOME_THEMES[st.shieldThemeKey] or FE.DOME_THEMES.COSMIC
	local r  = math.min(255, math.floor(th.main.r + (255 - th.main.r) * whiteBoost + 0.5))
	local g  = math.min(255, math.floor(th.main.g + (255 - th.main.g) * whiteBoost + 0.5))
	local b  = math.min(255, math.floor(th.main.b + (255 - th.main.b) * whiteBoost + 0.5))

	WindowSetDimensions(winName, hostSz, hostSz)
	WindowClearAnchors(winName)
	WindowAddAnchor(winName, "center", anchorWin, "center", domeOx, adjOy)

	WindowSetDimensions(imgName, sz, sz)
	WindowClearAnchors(imgName)
	WindowAddAnchor(imgName, "center", winName, "center", 0, 0)
	if st.evadeCastDomeLastFrame ~= fIdx then
		DynamicImageSetTexture(imgName, "artemis_evade_cast_dome", (fIdx % 4) * 256, math.floor(fIdx / 4) * 256)
		if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(imgName, 256, 256) end
		DynamicImageSetTextureScale(imgName, 1.0)
		st.evadeCastDomeLastFrame = fIdx
	end
	if DynamicImageSetRotation then DynamicImageSetRotation(imgName, 0) end
	WindowSetTintColor(imgName, r, g, b)
	WindowSetAlpha(imgName, alpha)
	WindowSetShowing(imgName, true)
	if not st.evadeCastDomeShowing then
		WindowSetShowing(winName, true)
		st.evadeCastDomeShowing = true
	end
end

----------------------------------------------------------------
-- 9G. Bard Mastery Character Aura (BUG-192, Event-Driven, Zero-Destroy, 0.00ms Idle)
----------------------------------------------------------------
FE.BARD_MASTERY_ICON_SCHOOL = {
	[2381]  = "PEACE", -- Resilience
	[2382]  = "PEACE", -- Perseverance
	[2379]  = "PROVO", -- Inspire
	[2380]  = "PROVO", -- Invigorate
	[30111] = "DISCO", -- Tribulation
	[30101] = "DISCO", -- Despair
	[30234] = "BARD",  -- Bard Mastery Bonus
}

FE.BARD_MASTERY_COLORS = {
	PEACE = { r = 110, g = 238, b = 228 },
	PROVO = { r = 255, g = 215, b = 95  },
	DISCO = { r = 195, g = 135, b = 255 },
	BARD  = { r = 225, g = 240, b = 255 },
}

local function EnsureBardMasteryOverlay()
	local winName = FE.BARD_MASTERY_WIN
	local imgName = winName .. "Sprite"
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(winName) then
			WindowSetHandleInput(winName, false)
			if Window and Window.Layers and Window.Layers.BACKGROUND then
				pcall(WindowSetLayer, winName, Window.Layers.BACKGROUND)
			end
			WindowSetShowing(winName, false)
		end
	end
	if DoesWindowNameExist(winName) and not DoesWindowNameExist(imgName) then
		pcall(CreateWindowFromTemplate, imgName, "ArtemisFieldSpriteTemplate", winName)
		if DoesWindowNameExist(imgName) then
			WindowSetHandleInput(imgName, false)
			WindowSetShowing(imgName, false)
		end
	end
	return winName, imgName
end

function FE.HideBardMasteryAura()
	local st = FE.State
	if st then
		st.bardMasteryActive      = false
		st.bardMasteryFading      = false
		st.bardMasteryShowing     = false
		st.bardMasterySongCount   = 0
		st.bardMasteryFadeElapsed = 0.0
	end
	if DoesWindowNameExist(FE.BARD_MASTERY_WIN) then
		WindowSetShowing(FE.BARD_MASTERY_WIN, false)
	end
end

function FE.RefreshBardMasteryState()
	local st = FE.State
	if not st then return end
	if not FE.Settings or FE.Settings.bardMasteryAuraEnabled ~= true then
		FE.HideBardMasteryAura()
		return
	end
	local bd  = BuffDebuff and BuffDebuff.BuffWindowId
	local map = BuffDebuff and BuffDebuff.ServerIdToIconId
	local songCount = 0
	local bestSchool = nil

	if type(bd) == "table" and type(map) == "table" then
		for buffId, active in pairs(bd) do
			if active == true then
				local iconId = tonumber(map[buffId]) or 0
				local school = FE.BARD_MASTERY_ICON_SCHOOL[iconId]
				if school then
					if school ~= "BARD" then
						songCount = songCount + 1
						bestSchool = bestSchool or school
					elseif not bestSchool then
						bestSchool = "BARD"
					end
				end
			end
		end
	end

	if bestSchool then
		if not st.bardMasteryActive then
			st.bardMasteryElapsed   = 0.0
			st.bardMasteryLastFrame = -1
		end
		st.bardMasteryActive      = true
		st.bardMasteryFading      = false
		st.bardMasteryFadeElapsed = 0.0
		st.bardMasterySchool      = bestSchool
		st.bardMasterySongCount   = math.max(1, songCount)
	else
		if st.bardMasteryActive then
			st.bardMasteryActive      = false
			st.bardMasteryFading      = true
			st.bardMasteryFadeElapsed = 0.0
		end
		st.bardMasterySongCount = 0
	end
end

function FE.UpdateBardMasteryAura(dt)
	local st = FE.State
	if not FE.Settings or FE.Settings.bardMasteryAuraEnabled ~= true then
		FE.HideBardMasteryAura()
		return
	end
	if not st or (st.bardMasteryActive ~= true and st.bardMasteryFading ~= true) then
		return
	end

	local winName, imgName = EnsureBardMasteryOverlay()
	if not DoesWindowNameExist(winName) or not DoesWindowNameExist(imgName) then
		return
	end

	st.bardMasteryElapsed = (st.bardMasteryElapsed or 0.0) + dt
	local songCount = tonumber(st.bardMasterySongCount) or 1

	-- BUG-344: Auto-harmonize opacity whenever UO native particleFilter >= 1 (Self/Party/All) so custom aura blends gently
	local pf = (SystemData and SystemData.Settings and SystemData.Settings.Resolution and tonumber(SystemData.Settings.Resolution.particleFilter)) or 0
	local maxAlpha = (pf >= 1) and 0.45 or 0.88
	local alpha = maxAlpha

	if st.bardMasteryFading then
		st.bardMasteryFadeElapsed = (st.bardMasteryFadeElapsed or 0.0) + dt
		if st.bardMasteryFadeElapsed >= 0.30 then
			FE.HideBardMasteryAura()
			return
		end
		alpha = maxAlpha * Clamp(1.0 - (st.bardMasteryFadeElapsed / 0.30), 0.0, 1.0)
	elseif st.bardMasteryElapsed < 0.25 then
		alpha = maxAlpha * Clamp(st.bardMasteryElapsed / 0.25, 0.05, 1.0)
	end

	local fps  = (songCount >= 2) and 12.0 or 10.5
	local fIdx = math.floor(st.bardMasteryElapsed * fps) % 16

	local tileHalfUI = Clamp(tonumber(st.tileHalfUI) or 22.0, 9.0, 56.0)
	local sz         = Clamp(math.floor((tileHalfUI * 8.2) * 0.5 + 0.5) * 2, 104, 380)
	local hostSz     = sz + 16
	local anchorWin  = DoesWindowNameExist("ResizeWindow") and "ResizeWindow" or "Root"
	local domeOx, domeOy = FE.GetDomeAnchorOffset()

	local col = FE.BARD_MASTERY_COLORS[st.bardMasterySchool] or FE.BARD_MASTERY_COLORS.PEACE
	local boost = (songCount >= 2) and 0.15 or 0.0
	local r = math.min(255, math.floor(col.r + (255 - col.r) * boost + 0.5))
	local g = math.min(255, math.floor(col.g + (255 - col.g) * boost + 0.5))
	local b = math.min(255, math.floor(col.b + (255 - col.b) * boost + 0.5))

	WindowSetDimensions(winName, hostSz, hostSz)
	WindowClearAnchors(winName)
	WindowAddAnchor(winName, "center", anchorWin, "center", domeOx, domeOy)

	WindowSetDimensions(imgName, sz, sz)
	WindowClearAnchors(imgName)
	WindowAddAnchor(imgName, "center", winName, "center", 0, 0)
	if st.bardMasteryLastFrame ~= fIdx then
		DynamicImageSetTexture(imgName, "artemis_bard_mastery_aura", (fIdx % 4) * 256, math.floor(fIdx / 4) * 256)
		if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(imgName, 256, 256) end
		DynamicImageSetTextureScale(imgName, 1.0)
		st.bardMasteryLastFrame = fIdx
	end
	if DynamicImageSetRotation then DynamicImageSetRotation(imgName, 0) end
	WindowSetTintColor(imgName, r, g, b)
	WindowSetAlpha(imgName, alpha)
	WindowSetShowing(imgName, true)
	if not st.bardMasteryShowing then
		WindowSetShowing(winName, true)
		st.bardMasteryShowing = true
	end
end

----------------------------------------------------------------
-- 10. FastTick Update Loop (0.00ms when all effects are idle!)
----------------------------------------------------------------
----------------------------------------------------------------
-- 9H. Recall / Sacred Journey / Teleport 3D Transfer Portal VFX (BUG-217, Zero-Destroy, 0.00ms Idle)
----------------------------------------------------------------
FE.RECALL_PORTAL_WIN = "ArtemisRecallPortalOverlay"
FE.RecallPortal = FE.RecallPortal or {
	active            = false,
	isPreview         = false,
	kind              = "RECALL",
	elapsed           = 0.0,
	duration          = 1.15,
	lastFrame         = -1,
	lastTriggerAt     = -999.0,
	lastTriggerKind   = "",
	awaitArrivalUntil = -999.0,
	awaitKind         = "RECALL",
	departX           = nil,
	departY           = nil,
	departFacet       = nil,
}

local RECALL_PORTAL_SPECS = {
	RECALL   = { tint = { 255, 255, 255 }, dur = 1.15, arrDur = 0.78 },
	SACRED   = { tint = { 255, 210, 96  }, dur = 1.15, arrDur = 0.78 },
	TELEPORT = { tint = { 140, 230, 255 }, dur = 0.58, arrDur = 0.50 },
}

local function EnsureRecallPortalOverlay()
	local winName    = FE.RECALL_PORTAL_WIN
	local sealName   = winName .. "Seal"
	local pillarName = winName .. "Pillar"
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(winName) then
			if WindowSetHandleInput then pcall(WindowSetHandleInput, winName, false) end
			WindowSetShowing(winName, false)
		end
	end
	if DoesWindowNameExist(winName) then
		for _, n in ipairs({ sealName, pillarName }) do
			if not DoesWindowNameExist(n) then
				pcall(CreateWindowFromTemplate, n, "ArtemisFieldSpriteTemplate", winName)
				if DoesWindowNameExist(n) then
					if WindowSetHandleInput then pcall(WindowSetHandleInput, n, false) end
					WindowSetShowing(n, false)
				end
			end
		end
	end
	return winName, sealName, pillarName
end

function FE.HideRecallPortalVfx()
	local rp = FE.RecallPortal
	if rp then
		rp.active            = false
		rp.awaitArrivalUntil = -999.0
		rp.lastFrame         = -1
	end
	if DoesWindowNameExist(FE.RECALL_PORTAL_WIN) then
		WindowSetShowing(FE.RECALL_PORTAL_WIN, false)
	end
end

function FE.TriggerRecallPortal(kind, isPreview, isArrival)
	if not isPreview and FE.Settings.recallPortalVfxEnabled ~= true then return end
	local rp = FE.RecallPortal
	local k = string.upper(tostring(kind or "RECALL"))
	if not RECALL_PORTAL_SPECS[k] then k = "RECALL" end
	local spec = RECALL_PORTAL_SPECS[k]
	local nowClk = (FE.State and FE.State.clock) or 0.0

	-- 0.80s debounce for duplicate departure cast triggers (bypassed for preview & arrival)
	if not isPreview and not isArrival then
		if (nowClk - (rp.lastTriggerAt or -999.0)) < 0.80 and rp.lastTriggerKind == k then
			return
		end
		rp.lastTriggerAt   = nowClk
		rp.lastTriggerKind = k
		-- Record departure coordinates to automatically detect warp arrival within 4.5s (Path C)
		local pl = WindowData and WindowData.PlayerLocation
		if pl then
			rp.departX           = tonumber(pl.x)
			rp.departY           = tonumber(pl.y)
			rp.departFacet       = tonumber(pl.facet)
			rp.awaitKind         = k
			rp.awaitArrivalUntil = nowClk + 4.50
		end
	end

	EnsureRecallPortalOverlay()
	rp.active    = true
	rp.isPreview = (isPreview == true)
	rp.kind      = k
	rp.elapsed   = 0.0
	rp.duration  = isArrival and spec.arrDur or spec.dur
	rp.lastFrame = -1
end

function FE.PreviewRecallPortalVfx(kind)
	FE.TriggerRecallPortal(kind or "RECALL", true, false)
end

function FE.UpdateRecallPortal(dt)
	local rp = FE.RecallPortal
	if not rp then return end
	local nowClk = (FE.State and FE.State.clock) or 0.0

	-- Path C: Automatic destination arrival detection within 4.5s of departure cast
	if rp.awaitArrivalUntil and nowClk <= rp.awaitArrivalUntil then
		if FE.Settings.recallPortalVfxEnabled ~= true then
			rp.awaitArrivalUntil = -999.0
		else
			local pl = WindowData and WindowData.PlayerLocation
			if pl and rp.departX and rp.departY then
				local nx = tonumber(pl.x)
				local ny = tonumber(pl.y)
				local nf = tonumber(pl.facet)
				if nx and ny then
					local dx = nx - rp.departX
					local dy = ny - rp.departY
					local facetChanged = (nf ~= nil and rp.departFacet ~= nil and nf ~= rp.departFacet)
					if facetChanged or (dx * dx + dy * dy >= 16) then
						rp.awaitArrivalUntil = -999.0
						FE.TriggerRecallPortal(rp.awaitKind or "RECALL", false, true)
					end
				end
			end
		end
	end

	if not rp.active then return end
	if not rp.isPreview and FE.Settings.recallPortalVfxEnabled ~= true then
		FE.HideRecallPortalVfx()
		return
	end

	rp.elapsed = rp.elapsed + dt
	local dur = math.max(0.20, rp.duration or 1.15)
	if rp.elapsed >= dur then
		rp.active = false
		if DoesWindowNameExist(FE.RECALL_PORTAL_WIN) then
			WindowSetShowing(FE.RECALL_PORTAL_WIN, false)
		end
		return
	end

	local winName, sealName, pillarName = EnsureRecallPortalOverlay()
	if not DoesWindowNameExist(winName) then return end

	local prog  = Clamp(rp.elapsed / dur, 0.0, 1.0)
	local fIdx  = math.min(15, math.floor(prog * 16.0))
	local alpha = (prog < 0.76) and 1.0 or Clamp((1.0 - prog) / 0.24, 0.0, 1.0)
	local spec  = RECALL_PORTAL_SPECS[rp.kind] or RECALL_PORTAL_SPECS.RECALL
	local tCol  = spec.tint

	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local sealSz     = Clamp(math.floor((tileHalfUI * 6.8) * 0.5 + 0.5) * 2, 120, 440)
	local pillarW    = Clamp(math.floor((tileHalfUI * 5.6) * 0.5 + 0.5) * 2, 96, 360)
	local pillarH    = Clamp(math.floor((tileHalfUI * 8.8) * 0.5 + 0.5) * 2, 150, 520)

	local hostW = math.max(sealSz, pillarW) + 24
	local hostH = math.max(sealSz, pillarH * 2) + 24
	local anchorWin = DoesWindowNameExist("ResizeWindow") and "ResizeWindow" or "Root"
	local footOx, footOy = FE.GetFootAnchorOffset()

	WindowSetDimensions(winName, hostW, hostH)
	WindowClearAnchors(winName)
	WindowAddAnchor(winName, "center", anchorWin, "center", footOx, footOy)

	local col = (fIdx % 4) * 256
	local row = math.floor(fIdx / 4) * 256

	-- Layer 1: Ground 45-deg Isometric Transfer Rune Seal centered at feet
	if DoesWindowNameExist(sealName) then
		WindowSetDimensions(sealName, sealSz, sealSz)
		WindowClearAnchors(sealName)
		WindowAddAnchor(sealName, "center", winName, "center", 0, 0)
		if rp.lastFrame ~= fIdx then
			DynamicImageSetTexture(sealName, "artemis_vfx_recall_seal", col, row)
			if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(sealName, 256, 256) end
			DynamicImageSetTextureScale(sealName, 1.0)
		end
		if DynamicImageSetRotation then DynamicImageSetRotation(sealName, 0) end
		WindowSetTintColor(sealName, tCol[1], tCol[2], tCol[3])
		WindowSetAlpha(sealName, alpha * 0.96)
		WindowSetShowing(sealName, true)
	end

	-- Layer 2: Ascending Spiral Ribbons, Light Curtain & Diamond Stars rising from feet into the sky
	if DoesWindowNameExist(pillarName) then
		local pillarOffY = -math.floor(pillarH * 0.38 + 0.5)
		WindowSetDimensions(pillarName, pillarW, pillarH)
		WindowClearAnchors(pillarName)
		WindowAddAnchor(pillarName, "center", winName, "center", 0, pillarOffY)
		if rp.lastFrame ~= fIdx then
			DynamicImageSetTexture(pillarName, "artemis_vfx_recall_pillar", col, row)
			if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(pillarName, 256, 256) end
			DynamicImageSetTextureScale(pillarName, 1.0)
		end
		if DynamicImageSetRotation then DynamicImageSetRotation(pillarName, 0) end
		WindowSetTintColor(pillarName, tCol[1], tCol[2], tCol[3])
		WindowSetAlpha(pillarName, alpha * 0.94)
		WindowSetShowing(pillarName, true)
	end

	rp.lastFrame = fIdx
	WindowSetShowing(winName, true)
end

----------------------------------------------------------------
-- 9I. Meteor Swarm Crimson Meteor Shower & Chaining Magma Shockwaves (BUG-218, Zero-Destroy, 0.00ms Idle)
----------------------------------------------------------------
FE.METEOR_SWARM_WIN = "ArtemisMeteorSwarmOverlay"
FE.MeteorSwarm = FE.MeteorSwarm or {
	active       = false,
	isPreview    = false,
	waitingProbe = false,
	probeMobId   = 0,
	probeWaitAge = 0.0,
	fallbackX    = 0,
	fallbackY    = 0,
	elapsed      = 0.0,
	firedAt      = -999.0,
	cx           = 0,
	cy           = 0,
	pending      = nil,
	meteors      = nil,
	lastFallF    = { -1, -1, -1, -1, -1 },
	lastImpF     = { -1, -1, -1, -1, -1 },
}

-- BUG-224: Sync 5-meteor impact peak (0.62s..1.26s) to server real damage (+0.9..1.2s) & widen AoE spread (+/-2.4..3.0 tiles)
local METEOR_SWARM_SLOTS = {
	{ delay = 0.18, ox =  0.00, oy =  0.00, scale = 1.12 },
	{ delay = 0.34, ox = -2.45, oy = -1.15, scale = 0.98 },
	{ delay = 0.50, ox =  2.55, oy = -0.88, scale = 1.04 },
	{ delay = 0.66, ox = -1.75, oy =  1.58, scale = 0.96 },
	{ delay = 0.82, ox =  2.10, oy =  1.38, scale = 1.02 },
}
local METEOR_FALL_DUR  = 0.44
local METEOR_IMP_DUR   = 0.76
local METEOR_TOTAL_DUR = 0.82 + METEOR_FALL_DUR + METEOR_IMP_DUR + 0.02

local function EnsureMeteorSwarmOverlay()
	local winName = FE.METEOR_SWARM_WIN
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindowFromTemplate, winName, "ArtemisFieldOverlayHostTemplate", "Root")
		if DoesWindowNameExist(winName) then
			if WindowSetHandleInput then pcall(WindowSetHandleInput, winName, false) end
			WindowSetShowing(winName, false)
		end
	end
	if DoesWindowNameExist(winName) then
		for i = 1, 5 do
			-- Create Impact first so falling meteors draw cleanly in front of already-detonated craters
			local impName = winName .. "Impact" .. tostring(i)
			if not DoesWindowNameExist(impName) then
				pcall(CreateWindowFromTemplate, impName, "ArtemisFieldSpriteTemplate", winName)
				if DoesWindowNameExist(impName) then
					if WindowSetHandleInput then pcall(WindowSetHandleInput, impName, false) end
					WindowSetShowing(impName, false)
				end
			end
		end
		for i = 1, 5 do
			local metName = winName .. "Meteor" .. tostring(i)
			if not DoesWindowNameExist(metName) then
				pcall(CreateWindowFromTemplate, metName, "ArtemisFieldSpriteTemplate", winName)
				if DoesWindowNameExist(metName) then
					if WindowSetHandleInput then pcall(WindowSetHandleInput, metName, false) end
					WindowSetShowing(metName, false)
				end
			end
		end
	end
	return winName
end

function FE.HideMeteorSwarmVfx()
	local ms = FE.MeteorSwarm
	if ms then
		ms.active       = false
		ms.waitingProbe = false
		ms.probeMobId   = 0
		ms.probeWaitAge = 0.0
		ms.pending      = nil
		for i = 1, 5 do
			ms.lastFallF[i] = -1
			ms.lastImpF[i]  = -1
		end
	end
	local winName = FE.METEOR_SWARM_WIN
	if DoesWindowNameExist(winName) then
		for i = 1, 5 do
			local m = winName .. "Meteor" .. tostring(i)
			local p = winName .. "Impact" .. tostring(i)
			if DoesWindowNameExist(m) then WindowSetShowing(m, false) end
			if DoesWindowNameExist(p) then WindowSetShowing(p, false) end
		end
		WindowSetShowing(winName, false)
	end
end

function FE.ArmMeteorSwarmPending()
	if FE.Settings.meteorSwarmVfxEnabled ~= true then return end
	local nowClk = (FE.State and FE.State.clock) or 0.0
	local ms = FE.MeteorSwarm
	if ms.pending and not ms.pending.fired and not ms.pending.fizzled and (nowClk - (ms.pending.startedAt or -999.0)) < 0.80 then
		return
	end
	ms.pending = {
		startedAt  = nowClk,
		cursorSeen = false,
		fired      = false,
		fizzled    = false,
		hoverMobId = 0,
	}
end

function FE.FireMeteorSwarmAt(cx, cy, isPreview)
	if not isPreview and FE.Settings.meteorSwarmVfxEnabled ~= true then return end
	local ms = FE.MeteorSwarm
	local nowClk = (FE.State and FE.State.clock) or 0.0
	local rootScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rootScale <= 0.05 then rootScale = 1.0 end
	local scrW = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920) / rootScale
	local scrH = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080) / rootScale

	local winName = EnsureMeteorSwarmOverlay()
	if DoesWindowNameExist(winName) then
		WindowSetDimensions(winName, math.floor(scrW + 0.5), math.floor(scrH + 0.5))
		WindowClearAnchors(winName)
		WindowAddAnchor(winName, "topleft", "Root", "topleft", 0, 0)
		for i = 1, 5 do
			local m = winName .. "Meteor" .. tostring(i)
			local p = winName .. "Impact" .. tostring(i)
			if DoesWindowNameExist(m) then WindowSetShowing(m, false) end
			if DoesWindowNameExist(p) then WindowSetShowing(p, false) end
		end
	end

	ms.active       = true
	ms.isPreview    = (isPreview == true)
	ms.waitingProbe = false
	ms.probeMobId   = 0
	ms.probeWaitAge = 0.0
	ms.elapsed      = 0.0
	ms.firedAt      = nowClk
	ms.cx           = Clamp(tonumber(cx) or (scrW * 0.5), 40, scrW - 40)
	ms.cy           = Clamp(tonumber(cy) or (scrH * 0.5), 40, scrH - 40)
	for i = 1, 5 do
		ms.lastFallF[i] = -1
		ms.lastImpF[i]  = -1
	end
end

-- BUG-224: Resolve mobile target coordinates via FE.TARGET_PROBE_WIN / ResolveMobileBodyUIPos with 1-frame wait fallback
function FE.FireMeteorSwarmForTarget(targetMobId, fallbackX, fallbackY)
	if FE.Settings.meteorSwarmVfxEnabled ~= true then return end
	local rootScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rootScale <= 0.05 then rootScale = 1.0 end
	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local scrW = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920) / rootScale
	local scrH = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080) / rootScale
	local fbX = tonumber(fallbackX)
	local fbY = tonumber(fallbackY)
	if not fbX or not fbY then
		local mx = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or (scrW * rootScale * 0.5)
		local my = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or (scrH * rootScale * 0.5)
		fbX = mx / rootScale
		fbY = my / rootScale
	end

	local tid = tonumber(targetMobId) or 0
	if tid > 0 then
		local px, py = ResolveMobileBodyUIPos(tid, rootScale, tileHalfUI)
		if px and py then
			FE.FireMeteorSwarmAt(px, py, false)
			return
		end
		-- Prime probe and wait up to 0.10s (1-3 frames) so stale coords are never used
		if FE.EnsureTargetProbeAttached then FE.EnsureTargetProbeAttached(tid) end
		FE.FireMeteorSwarmAt(fbX, fbY, false)
		local ms = FE.MeteorSwarm
		ms.waitingProbe = true
		ms.probeMobId   = tid
		ms.probeWaitAge = 0.0
		ms.fallbackX    = Clamp(fbX, 40, scrW - 40)
		ms.fallbackY    = Clamp(fbY, 40, scrH - 40)
		return
	end
	FE.FireMeteorSwarmAt(fbX, fbY, false)
end

function FE.PreviewMeteorSwarmVfx()
	FE.UpdateCameraAndTileMetrics(0.05)
	FE.UpdateSelfMoveDirection()
	local rootScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rootScale <= 0.05 then rootScale = 1.0 end
	local scrW = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920) / rootScale
	local scrH = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080) / rootScale
	local anchorWin = DoesWindowNameExist("ResizeWindow") and "ResizeWindow" or "Root"
	local aw, ah = scrW, scrH
	local ax, ay = 0, 0
	if DoesWindowNameExist(anchorWin) then
		local rw, rh = WindowGetDimensions(anchorWin)
		local rx, ry = WindowGetScreenPosition(anchorWin)
		if rw and rw > 0 then aw = rw end
		if rh and rh > 0 then ah = rh end
		if rx then ax = rx / rootScale end
		if ry then ay = ry / rootScale end
	end
	local footOx, footOy = FE.GetFootAnchorOffset()
	local baseX = ax + aw * 0.5 + footOx
	local baseY = ay + ah * 0.5 + footOy
	local th = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local dir = (FE.CastCircle and FE.CastCircle.selfDir) or { dx = 0.707, dy = 0.707 }
	local dLen = math.sqrt((dir.dx or 0.707)^2 + (dir.dy or 0.707)^2)
	local ux = (dLen > 0.01) and ((dir.dx or 0.707) / dLen) or 0.707
	local uy = (dLen > 0.01) and ((dir.dy or 0.707) / dLen) or 0.707
	local tx = baseX + ux * (th * 4.6)
	local ty = baseY + uy * (th * 3.6)
	FE.FireMeteorSwarmAt(tx, ty, true)
end

function FE.UpdateMeteorSwarm(dt)
	local ms = FE.MeteorSwarm
	if not ms then return end
	local nowClk = (FE.State and FE.State.clock) or 0.0
	local rootScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if rootScale <= 0.05 then rootScale = 1.0 end
	local tileHalfUI = Clamp(tonumber(FE.State.tileHalfUI) or 22.0, 9.0, 56.0)
	local myId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0

	-- 1. Pending Meteor Swarm target capture (both ground click & mobile target)
	local mp = ms.pending
	if mp then
		local curCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
		local hpCur = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentHealth)) or 1
		if FE.Settings.meteorSwarmVfxEnabled ~= true or mp.fired or mp.fizzled or hpCur <= 0 or (nowClk - (mp.startedAt or 0)) > 8.0 then
			ms.pending = nil
		else
			if curCursor then
				mp.cursorSeen = true
				local hovId = (WindowData and WindowData.ItemProperties and tonumber(WindowData.ItemProperties.CurrentHover)) or 0
				if hovId <= 0 and ObjectHandleWindow and tonumber(ObjectHandleWindow.mouseOverId) then
					hovId = tonumber(ObjectHandleWindow.mouseOverId) or 0
				end
				if hovId > 0 and hovId ~= myId then
					mp.hoverMobId = hovId
					if FE.EnsureTargetProbeAttached then FE.EnsureTargetProbeAttached(hovId) end
				else
					mp.hoverMobId = 0
				end
			elseif mp.cursorSeen and not curCursor then
				local cc = FE.CastCircle
				local cancelled = (cc and (nowClk - (cc.lastCancelAt or -999.0)) <= 0.30) or false
				mp.fired = true
				ms.pending = nil
				if not cancelled then
					local mx = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or 960
					local my = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or 540
					local groundX = mx / rootScale
					local groundY = my / rootScale
					local curOver = (SystemData and SystemData.MouseOverWindow and tostring(SystemData.MouseOverWindow.name or "")) or ""
					local overWorldOrFloat = IsWorldOrFloatingWindow(curOver)

					-- BUG-224: Fixed dead cc.probeMobId/cc.probeWin check -> use ResolveMobileBodyUIPos + priority chain
					local targetMobId = 0
					-- Priority 1: Recent UI / HealthBar / MobilesOnScreen click (<= 0.35s)
					if cc and (cc.lastClickedTargetId or 0) > 0 and (nowClk - (cc.lastClickedTargetAt or -999.0)) <= 0.35 then
						if IsValidAttackMobile(cc.lastClickedTargetId, myId) then
							targetMobId = cc.lastClickedTargetId
						end
					end
					-- Priority 2: 3D world hover mobile
					if targetMobId <= 0 and mp.hoverMobId and mp.hoverMobId > 0 then
						if IsValidAttackMobile(mp.hoverMobId, myId) then
							targetMobId = mp.hoverMobId
						end
					end
					-- Priority 3: Mouse over UI window (non-world) -> CurrentTarget mobile (<= 12 tiles)
					if targetMobId <= 0 and not overWorldOrFloat then
						local ctId = (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
						if IsValidAttackMobile(ctId, myId) then
							targetMobId = ctId
						end
					end

					-- Priority 4: Ground target at exact mouse click position (when targetMobId == 0)
					FE.FireMeteorSwarmForTarget(targetMobId, groundX, groundY)
				end
			end
		end
	end

	-- 2. Animate Active 5-Meteor Staggered Descent & Chaining Magma Shockwaves
	if not ms.active then return end
	if not ms.isPreview and FE.Settings.meteorSwarmVfxEnabled ~= true then
		FE.HideMeteorSwarmVfx()
		return
	end

	-- BUG-224: Wait up to 0.10s (1-3 frames) for freshly attached target probe to resolve real screen coords
	if ms.waitingProbe then
		ms.probeWaitAge = (ms.probeWaitAge or 0.0) + dt
		local scrW = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920) / rootScale
		local scrH = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080) / rootScale
		local px, py = ResolveMobileBodyUIPos(ms.probeMobId, rootScale, tileHalfUI)
		if px and py then
			ms.cx           = Clamp(px, 40, scrW - 40)
			ms.cy           = Clamp(py, 40, scrH - 40)
			ms.waitingProbe = false
			ms.elapsed      = 0.0
		elseif ms.probeWaitAge >= 0.10 then
			ms.cx           = Clamp(tonumber(ms.fallbackX) or (scrW * 0.5), 40, scrW - 40)
			ms.cy           = Clamp(tonumber(ms.fallbackY) or (scrH * 0.5), 40, scrH - 40)
			ms.waitingProbe = false
			ms.elapsed      = 0.0
		else
			return
		end
	end

	ms.elapsed = ms.elapsed + dt
	if ms.elapsed >= METEOR_TOTAL_DUR then
		FE.HideMeteorSwarmVfx()
		return
	end

	local winName = EnsureMeteorSwarmOverlay()
	if not DoesWindowNameExist(winName) then return end

	local anyShown = false
	for i = 1, 5 do
		local spec = METEOR_SWARM_SLOTS[i]
		local localT = ms.elapsed - spec.delay
		local metName = winName .. "Meteor" .. tostring(i)
		local impName = winName .. "Impact" .. tostring(i)
		local tx = ms.cx + spec.ox * tileHalfUI
		local ty = ms.cy + spec.oy * tileHalfUI

		if localT < 0 then
			if DoesWindowNameExist(metName) then WindowSetShowing(metName, false) end
			if DoesWindowNameExist(impName) then WindowSetShowing(impName, false) end
		elseif localT < METEOR_FALL_DUR then
			-- Phase A: Accelerating Diagonal Descent from Upper-Left Sky onto (tx, ty)
			anyShown = true
			local fProg = Clamp(localT / METEOR_FALL_DUR, 0.0, 1.0)
			local u = fProg ^ 1.32
			local sx = tx - tileHalfUI * 8.5 * spec.scale
			local sy = ty - tileHalfUI * 10.5 * spec.scale
			local curX = sx + (tx - sx) * u
			local curY = sy + (ty - sy) * u
			local fallSz = Clamp(math.floor((tileHalfUI * 6.8 * spec.scale) * 0.5 + 0.5) * 2, 116, 360)
			-- Align meteor head (0.73, 0.77 in sprite cell) right onto (curX, curY)
			local cenX = math.floor(curX - fallSz * 0.23 + 0.5)
			local cenY = math.floor(curY - fallSz * 0.27 + 0.5)
			local fIdx = math.min(15, math.floor(fProg * 16.0))
			local alphaF = (fProg < 0.14) and Clamp(fProg / 0.14, 0.0, 1.0) or 1.0

			if DoesWindowNameExist(metName) then
				WindowSetDimensions(metName, fallSz, fallSz)
				WindowClearAnchors(metName)
				WindowAddAnchor(metName, "topleft", winName, "center", cenX, cenY)
				if ms.lastFallF[i] ~= fIdx then
					DynamicImageSetTexture(metName, "artemis_vfx_meteor_fall", (fIdx % 4) * 256, math.floor(fIdx / 4) * 256)
					if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(metName, 256, 256) end
					DynamicImageSetTextureScale(metName, 1.0)
					ms.lastFallF[i] = fIdx
				end
				if DynamicImageSetRotation then DynamicImageSetRotation(metName, 0) end
				WindowSetTintColor(metName, 255, 255, 255)
				WindowSetAlpha(metName, alphaF)
				WindowSetShowing(metName, true)
			end
			if DoesWindowNameExist(impName) then WindowSetShowing(impName, false) end
		elseif localT < (METEOR_FALL_DUR + METEOR_IMP_DUR) then
			-- Phase B: Volcanic Magma Shockwave & Fissure Eruption at (tx, ty)
			anyShown = true
			if DoesWindowNameExist(metName) then WindowSetShowing(metName, false) end
			local iProg = Clamp((localT - METEOR_FALL_DUR) / METEOR_IMP_DUR, 0.0, 1.0)
			local iIdx = math.min(15, math.floor(iProg * 16.0))
			local impSz = Clamp(math.floor((tileHalfUI * 8.2 * spec.scale) * 0.5 + 0.5) * 2, 140, 440)
			-- Align isometric crater center (0.50, 0.58 in sprite cell) right onto (tx, ty)
			local cenX = math.floor(tx + 0.5)
			local cenY = math.floor(ty - impSz * 0.08 + 0.5)
			local alphaI = (iProg < 0.78) and 1.0 or Clamp((1.0 - iProg) / 0.22, 0.0, 1.0)

			if DoesWindowNameExist(impName) then
				WindowSetDimensions(impName, impSz, impSz)
				WindowClearAnchors(impName)
				WindowAddAnchor(impName, "topleft", winName, "center", cenX, cenY)
				if ms.lastImpF[i] ~= iIdx then
					DynamicImageSetTexture(impName, "artemis_vfx_meteor_impact", (iIdx % 4) * 256, math.floor(iIdx / 4) * 256)
					if DynamicImageSetTextureDimensions then DynamicImageSetTextureDimensions(impName, 256, 256) end
					DynamicImageSetTextureScale(impName, 1.0)
					ms.lastImpF[i] = iIdx
				end
				if DynamicImageSetRotation then DynamicImageSetRotation(impName, 0) end
				WindowSetTintColor(impName, 255, 255, 255)
				WindowSetAlpha(impName, alphaI)
				WindowSetShowing(impName, true)
			end
		else
			if DoesWindowNameExist(metName) then WindowSetShowing(metName, false) end
			if DoesWindowNameExist(impName) then WindowSetShowing(impName, false) end
		end
	end

	WindowSetShowing(winName, anyShown)
end

function FE.EvaluateCurrentStatusKind()
	local S  = FE.Settings
	local st = FE.State

	if st.statusPreviewTimer > 0 and st.statusPreviewKind then
		return st.statusPreviewKind
	end
	if not S.enabled then
		return "NONE"
	end

	-- Priority 1: SPM Armed Foot Ring (Combat immediate feedback)
	local armedIdx = (CharacterAbilities and tonumber(CharacterAbilities.ActiveArmedIndex)) or 0
	if S.spmArmedEnabled and armedIdx > 0 then
		return (armedIdx == 1) and "SPM_ARMED_1" or "SPM_ARMED_2"
	end

	-- Priority 2: Vendor Search Wake Celebration Flash
	if st.vendorWakeTimer > 0 then
		return "VENDOR_WAKE"
	end

	-- Priority 3: AFK Protective Aura
	if S.afkEffectEnabled and Artemis.AFK and Artemis.AFK.Enabled == true then
		local vs = Artemis.VendorSearch
		if vs and vs.State and vs.State.maintWaitActive then
			return "AFK_MAINT"
		end
		return "AFK"
	end

	-- Priority 4: Non-Combat Vendor Search Ready / DB Maintenance Wait Aura
	if S.vendorReadyEffectEnabled then
		local inWar = WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode == true
		if not inWar then
			local vs = Artemis.VendorSearch
			local vsOpen = (DoesWindowNameExist("ArtemisVendorSearchWindow") and WindowGetShowing("ArtemisVendorSearchWindow"))
				or (DoesWindowNameExist("ArtemisVendorResultsWindow") and WindowGetShowing("ArtemisVendorResultsWindow"))
			local vStatus = (vs and vs.GetSafeZoneAndSearchState and vs.GetSafeZoneAndSearchState()) or "UNKNOWN"

			if st.lastVendorStatus == "MAINT" and vStatus == "READY" then
				st.vendorWakeTimer = 4.0
				st.lastVendorStatus = vStatus
				return "VENDOR_WAKE"
			end
			st.lastVendorStatus = vStatus

			if vStatus == "MAINT" then
				return "VENDOR_MAINT"
			elseif vStatus == "READY" then
				if S.vendorReadyDisplayMode == "ALWAYS" or vsOpen then
					return "VENDOR_READY"
				end
			end
		end
	end

	return "NONE"
end

function FE.OnFastTick(dt)
	dt = Clamp(tonumber(dt) or 0.033, 0.005, 0.15)
	local st = FE.State
	local S  = FE.Settings
	st.clock = st.clock + dt

	-- Periodic 0.05s (20 Hz) camera zoom & tile projection update when active or when TreasureHunt markers are actively tracking a target
	st.cameraDelta = (st.cameraDelta or 0.0) + dt
	local studioOpen = (DoesWindowNameExist(FE.WindowName) and WindowGetShowing(FE.WindowName))
		or (DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") and Artemis.SettingsMenu and (
			Artemis.SettingsMenu.ActiveCategoryId == "ViewEffects"
			or Artemis.SettingsMenu.ActiveCategoryId == "Effects"
			or Artemis.SettingsMenu.ActiveCategoryId == "Skill_DetectHidden"
			or Artemis.SettingsMenu.ActiveCategoryId == "Skill_Bushido"
			or Artemis.SettingsMenu.ActiveCategoryId == "Skill_CartographyDig"
			or Artemis.SettingsMenu.ActiveCategoryId == "Skill_Magery"
			or Artemis.SettingsMenu.ActiveCategoryId == "Skill_Necromancy"
		))
	local thn = Artemis.TreasureHuntNavi
	local thnActive = false
	if thn and thn.Settings then
		local markerOn      = (thn.Settings.MarkerEnabled ~= false)
		local hasMarkers    = markerOn and (thn.GroundMarkers and #thn.GroundMarkers > 0)
		local hasPendingDig = markerOn and (thn.PendingGroundDig ~= nil)
		local hasNavTarget  = (thn.Settings.Enabled == true) and (thn.SelectedMapId ~= nil) and (not thn.RunwayPaused)
			and (markerOn or (thn.Settings.RunwayGuideEnabled ~= false))
		thnActive = hasMarkers or hasPendingDig or hasNavTarget
	end
	local dhActive = (FE.DH and ((FE.DH.markCount or 0) > 0 or FE.DH.ripple ~= nil or (FE.DH.pendingUntil or 0) > 0 or FE.DH.confirmCand ~= nil or (FE.DH.activeSpotCount or 0) > 0)) or false
	local castCircleActive = (FE.CastCircle and (FE.CastCircle.activeCount or 0) > 0) or false
	local zoltraakActive = (FE.Zoltraak and (FE.Zoltraak.activeCount or 0) > 0) or false
	local lowAtkActive = (FE.LowAttack and ((FE.LowAttack.activeCount or 0) > 0 or FE.LowAttack.pending ~= nil)) or false
	local recallPortalActive = (FE.RecallPortal and (FE.RecallPortal.active == true or ((FE.RecallPortal.awaitArrivalUntil or -999.0) >= (st.clock or 0.0)))) or false
	local meteorSwarmActive = (FE.MeteorSwarm and (FE.MeteorSwarm.active == true or FE.MeteorSwarm.pending ~= nil)) or false
	local evadeParryActive = (FE.EvadeParry and ((FE.EvadeParry.activeCount or 0) > 0 or (FE.EvadeParry.demoTimers and #FE.EvadeParry.demoTimers > 0))) or false
	local fxPlaying = st.shieldActive or st.evadeCastDomeActive or evadeParryActive or st.bardMasteryActive or st.bardMasteryFading or st.wwaActive or st.aoeActive or st.spmActive or castCircleActive or zoltraakActive or lowAtkActive or recallPortalActive or meteorSwarmActive
	local selfOhActive = (OverheadText and OverheadText.GroupSettings and OverheadText.GroupSettings.self
		and ((OverheadText.GroupSettings.self.nameMode or 0) > 0 or (OverheadText.GroupSettings.self.statusMode or 0) > 0)) or false
	local shZoomChanged = (S.autoZoomSync ~= false and SelfHead and SelfHead.IsValid and SelfHead.IsValid()
		and math.abs((SelfHead.GetCameraZoom() or 16.0) - (st.cameraZoom or 16.0)) >= 0.01)
	if st.cameraDelta >= 0.05 or shZoomChanged then
		local cDt = st.cameraDelta
		st.cameraDelta = 0.0
		if S.enabled or S.mageryCastCircleEnabled == true or S.mageryLowAttackVfxEnabled == true or S.recallPortalVfxEnabled == true or S.meteorSwarmVfxEnabled == true or selfOhActive or studioOpen or thnActive or dhActive or fxPlaying or S.calibGridEnabled or st.calibPreviewTimer > 0 then
			FE.UpdateCameraAndTileMetrics(cDt)
			if DoesWindowNameExist(FE.WindowName) and WindowGetShowing(FE.WindowName) and st.activeTab == 1 then
				FE.RefreshStudioUI()
			end
		elseif (st.zoomProbeAttachedId or 0) ~= 0 then
			FE.DetachZoomProbe()
		end
	end

	-- Update Skill Effect: Detecting Hidden (DH) sonar ripple & 4-block grid marks
	FE.UpdateDetectHidden(dt)

	-- Update Skill Effect: Magery 3D Casting Magic Circles (EB / FS / EX / EQ Charge, BUG-153 / BUG-161 / BUG-168)
	if S.mageryCastCircleEnabled == true or S.earthquakeEnabled == true or castCircleActive then
		FE.UpdateSelfMoveDirection()
		FE.UpdateMageryCastCircles(dt)
	end
	-- Update Skill Effect: Zoltraak-Style Release Effects (EB Laser / FS Pillar / EX Countdown -> Detonation, BUG-168)
	if zoltraakActive or (FE.Zoltraak and (FE.Zoltraak.activeCount or 0) > 0) then
		FE.UpdateZoltraakEffects(dt)
	end
	-- Update Skill Effect: Low/Mid-Circle Attack Spells (MA / Harm / FB / LT, BUG-178, 0.00ms idle cost)
	if lowAtkActive or (FE.LowAttack and ((FE.LowAttack.activeCount or 0) > 0 or FE.LowAttack.pending ~= nil)) then
		FE.UpdateLowAttackEffects(dt)
	end
	-- Update Skill Effect: Bushido Evasion *evades* Parry Flash (BUG-184, 0.00ms idle cost)
	if FE.EvadeParry and ((FE.EvadeParry.activeCount or 0) > 0 or (FE.EvadeParry.demoTimers and #FE.EvadeParry.demoTimers > 0)) then
		FE.UpdateEvadeParryEffects(dt)
	end
	-- Update Skill Effect: Bushido Evasion One-Shot 3D Aura Cast Dome (BUG-187, 0.00ms idle cost)
	if st.evadeCastDomeActive then
		FE.UpdateEvadeCastDome(dt)
	end
	-- Update Skill Effect: Bard Mastery Character Aura (BUG-192, Event-Driven, 0.00ms idle cost)
	if st.bardMasteryActive or st.bardMasteryFading then
		FE.UpdateBardMasteryAura(dt)
	end
	-- Update Skill Effect: Recall / Sacred Journey / Teleport 3D Transfer Portal (BUG-217, 0.00ms idle cost)
	if recallPortalActive then
		FE.UpdateRecallPortal(dt)
	end
	-- Update Skill Effect: Meteor Swarm Crimson Meteor Shower & Chaining Magma Shockwaves (BUG-218, 0.00ms idle cost)
	if meteorSwarmActive then
		FE.UpdateMeteorSwarm(dt)
	end

	-- Periodic 0.20s lightweight buff & status check
	st.scanDelta = st.scanDelta + dt
	if st.scanDelta >= 0.20 then
		st.scanDelta = 0.0
		FE.ScanActiveShieldBuffs()
	end

	if st.calibPreviewTimer > 0 then
		st.calibPreviewTimer = math.max(0.0, st.calibPreviewTimer - dt)
	end
	if st.statusPreviewTimer > 0 then
		st.statusPreviewTimer = math.max(0.0, st.statusPreviewTimer - dt)
	end
	if st.vendorWakeTimer > 0 then
		st.vendorWakeTimer = math.max(0.0, st.vendorWakeTimer - dt)
	end

	local showCalib  = (S.calibGridEnabled == true) or (st.calibPreviewTimer > 0)
	local statusKind = FE.EvaluateCurrentStatusKind()
	local anyActive  = showCalib or st.shieldActive or (statusKind ~= "NONE") or st.wwaActive or st.aoeActive or st.spmActive

	if not anyActive then
		if st.calibShowing and DoesWindowNameExist(FE.CALIB_WIN) then
			WindowSetShowing(FE.CALIB_WIN, false)
			st.calibShowing = false
		end
		if st.shieldShowing and DoesWindowNameExist(FE.SHIELD_WIN) then
			WindowSetShowing(FE.SHIELD_WIN, false)
			st.shieldShowing = false
		end
		if st.statusShowing and DoesWindowNameExist(FE.STATUS_WIN) then
			WindowSetShowing(FE.STATUS_WIN, false)
			st.statusShowing = false
		end
		if st.wwaShowing and DoesWindowNameExist(FE.WWA_WIN) then
			WindowSetShowing(FE.WWA_WIN, false)
			st.wwaShowing = false
		end
		if st.aoeShowing and DoesWindowNameExist(FE.AOE_WIN) then
			WindowSetShowing(FE.AOE_WIN, false)
			st.aoeShowing = false
		end
		if st.spmShowing and DoesWindowNameExist(FE.TARGET_WIN) then
			WindowSetShowing(FE.TARGET_WIN, false)
			st.spmShowing = false
		end
		return
	end

	FE.EnsureOverlaysAllocated()
	local perf       = S.perfMode or "FULL"
	local tileHalfUI = st.tileHalfUI or 22.0
	local anchorWin  = DoesWindowNameExist("ResizeWindow") and "ResizeWindow" or "Root"

	------------------------------------------------------------
	-- Layer 0: Visual Calibration Grid (1-Tile Foot + 3-Tile Range Diamond)
	------------------------------------------------------------
	if showCalib and DoesWindowNameExist(FE.CALIB_WIN) then
		local footOx = S.centerOffsetX or 0
		local footOy = math.floor((S.centerOffsetY or 0) + tileHalfUI + 0.5)
		WindowClearAnchors(FE.CALIB_WIN)
		WindowAddAnchor(FE.CALIB_WIN, "center", anchorWin, "center", footOx, footOy)

		local px1Tile = FE.CalcExactDiamondPx(1.0) -- Exact 1x1 standing floor tile
		local px3Tile = FE.CalcExactDiamondPx(7.0) -- Exact 3-tile outer boundary ((2*3 + 1) = 7 half-steps)

		ApplyRingSprite(FE.CALIB_WIN .. "Ring",  st.texRing, px1Tile, 255, 230, 75,  0.94, FE.CALIB_WIN)
		ApplyRingSprite(FE.CALIB_WIN .. "Outer", st.texRing, px3Tile, 75,  225, 255, 0.72, FE.CALIB_WIN)

		local lblWin = FE.CALIB_WIN .. "Label"
		if DoesWindowNameExist(lblWin) then
			local info = string.format(
				"🎯 足元1マス＆3マス基準 [Zoom:%d%%(%.1f) / 1マス:%dpx / %s]",
				st.cameraZoomPct or 100,
				st.cameraZoom or 16.0,
				math.floor((tileHalfUI * 2.0) + 0.5),
				st.mountProfileName or "徒歩"
			)
			WindowClearAnchors(lblWin)
			WindowAddAnchor(lblWin, "center", FE.CALIB_WIN, "center", 0, math.floor(tileHalfUI + 22))
			LabelSetText(lblWin, W(info))
			LabelSetTextColor(lblWin, 255, 235, 110)
			WindowSetShowing(lblWin, true)
		end

		if not st.calibShowing then
			WindowSetShowing(FE.CALIB_WIN, true)
			st.calibShowing = true
		end
	elseif st.calibShowing and DoesWindowNameExist(FE.CALIB_WIN) then
		WindowSetShowing(FE.CALIB_WIN, false)
		st.calibShowing = false
	end

	------------------------------------------------------------
	-- Layer 1: Shield Dome (Evasion / Confidence / Counter / Attune / Feint)
	------------------------------------------------------------
	if st.shieldActive then
		st.shieldElapsed   = st.shieldElapsed + dt
		st.shieldRemainSec = math.max(0.0, st.shieldRemainSec - dt)
		if st.shieldIsPreview and st.shieldRemainSec <= 0 then
			st.shieldIsPreview = false
			st.shieldActive    = false
		elseif st.shieldKind == "FEINT" and st.shieldRemainSec <= 0 then
			st.shieldActive = false
		end
	end

	if st.shieldActive and DoesWindowNameExist(FE.SHIELD_WIN) then
		local domeOx, domeOy = FE.GetDomeAnchorOffset()
		WindowClearAnchors(FE.SHIELD_WIN)
		WindowAddAnchor(FE.SHIELD_WIN, "center", anchorWin, "center", domeOx, domeOy)

		local th        = FE.DOME_THEMES[st.shieldThemeKey] or FE.DOME_THEMES.COSMIC
		local domePx    = Clamp(math.floor(tileHalfUI * 9.5 * (S.evasionScale or 1.0) + 0.5), 64, 620)
		local baseAlpha = S.evasionAlpha or 0.92

		-- Smooth fade-in (0.15s) and smooth fade-out (0.35s) without harsh blinking
		if st.shieldElapsed < 0.15 then
			baseAlpha = baseAlpha * Clamp(st.shieldElapsed / 0.15, 0.20, 1.0)
		elseif st.shieldRemainSec > 0 and st.shieldRemainSec < 0.35 then
			baseAlpha = baseAlpha * Clamp(st.shieldRemainSec / 0.35, 0.15, 1.0)
		end

		local fps   = tonumber(S.evasionFps) or 14
		local frame = math.floor(st.shieldElapsed * fps) % 16

		-- BUG-184 / BUG-185: Momentary gold-white metallic flash (+72%) + 9% pulse on existing Evasion gyro when *evades* parry triggers!
		local deflectFlash = tonumber(st.shieldDeflectFlash) or 0.0
		if deflectFlash > 0 then
			deflectFlash = math.max(0.0, deflectFlash - dt)
			st.shieldDeflectFlash = deflectFlash
		end
		local fRatio = (deflectFlash > 0) and Clamp(deflectFlash / 0.28, 0.0, 1.0) or 0.0
		local boostW = fRatio * 0.72
		local drawPx = (fRatio > 0) and math.floor(domePx * (1.0 + 0.09 * math.sin(fRatio * math.pi)) + 0.5) or domePx
		local mr = math.min(255, math.floor(th.main.r + (255 - th.main.r) * boostW + 0.5))
		local mg = math.min(255, math.floor(th.main.g + (242 - th.main.g) * boostW + 0.5))
		local mb = math.min(255, math.floor(th.main.b + (195 - th.main.b) * boostW + 0.5))

		WindowSetShowing(FE.SHIELD_WIN .. "Ring", false)
		if frame ~= st.shieldLastFrame or drawPx ~= st.shieldLastPx or not st.shieldShowing or st.shieldElapsed < 0.20 or st.shieldRemainSec < 0.40 or fRatio > 0 then
			st.shieldLastFrame = frame
			st.shieldLastPx    = drawPx
			ApplySpriteSheetFrame(FE.SHIELD_WIN .. "Outer", st.texEvasion, frame, drawPx, mr, mg, mb, Clamp(baseAlpha + fRatio * 0.08, 0.0, 1.0), FE.SHIELD_WIN)
			-- EVA-3 Tomoe Gyro: subtle same-frame outer aura bloom (keeps twin rings razor-sharp across all 5 color themes)
			ApplySpriteSheetFrame(FE.SHIELD_WIN .. "Core", st.texEvasion, frame, math.floor(drawPx * 1.03), th.back.r, th.back.g, th.back.b, baseAlpha * (0.24 + fRatio * 0.28), FE.SHIELD_WIN)
		end

		local lblWin = FE.SHIELD_WIN .. "Label"
		if DoesWindowNameExist(lblWin) then
			if S.showLabels then
				local tag = st.shieldKind
				if tag == "EVASION" then
					tag = string.format("EVASION [%.1fs]", st.shieldRemainSec)
				end
				LabelSetText(lblWin, W(tag))
				LabelSetTextColor(lblWin, th.label.r, th.label.g, th.label.b)
				WindowSetShowing(lblWin, true)
			else
				WindowSetShowing(lblWin, false)
			end
		end

		if not st.shieldShowing then
			WindowSetShowing(FE.SHIELD_WIN, true)
			st.shieldShowing = true
		end
	elseif st.shieldShowing and DoesWindowNameExist(FE.SHIELD_WIN) then
		WindowSetShowing(FE.SHIELD_WIN, false)
		st.shieldShowing = false
	end

	------------------------------------------------------------
	-- Layer 2: Status & SPM Armed Foot Ring (AFK / Vendor Ready / SPM Armed)
	------------------------------------------------------------
	if statusKind ~= "NONE" and DoesWindowNameExist(FE.STATUS_WIN) then
		local footOx, footOy = FE.GetFootAnchorOffset()
		if st.lastStatusAnchorWin ~= anchorWin or st.lastStatusFootOx ~= footOx or st.lastStatusFootOy ~= footOy then
			st.lastStatusAnchorWin = anchorWin
			st.lastStatusFootOx    = footOx
			st.lastStatusFootOy    = footOy
			WindowClearAnchors(FE.STATUS_WIN)
			WindowAddAnchor(FE.STATUS_WIN, "center", anchorWin, "center", footOx, footOy)
		end

		st.statusAnimTime = st.statusAnimTime + dt
		local pulse    = 0.5 + 0.5 * math.sin(st.statusAnimTime * 4.2)
		local r, g, b  = 100, 220, 255
		local baseSpan = math.floor(tileHalfUI * 6.0 + 0.5)
		local ringPx   = Clamp(baseSpan + math.floor(pulse * 8), 72, 420)
		local alpha    = 0.72 + 0.22 * pulse
		local badge    = ""
		local showDome = false

		if statusKind == "SPM_ARMED_1" then
			r, g, b = 255, 210, 55
			badge   = "★ Primary SPM 待機中"
		elseif statusKind == "SPM_ARMED_2" then
			r, g, b = 85, 215, 255
			badge   = "★ Secondary SPM 待機中"
		elseif statusKind == "AFK" or statusKind == "AFK_MAINT" then
			local hidden = Artemis.AFK and Artemis.AFK.IsPlayerHidden and Artemis.AFK.IsPlayerHidden()
			if statusKind == "AFK_MAINT" then
				r, g, b = 255, 185, 55
				badge   = "● AFK保護 ＆ DBメンテ明け自動待機中"
			elseif hidden or S.afkEffectTheme == "ARCANE" then
				r, g, b = 75, 215, 255
				badge   = "● AFK 切断防止 ＆ ハイド保護中"
			elseif S.afkEffectTheme == "EMERALD" then
				r, g, b = 80, 240, 165
				badge   = "● AFK 切断防止稼働中"
			else
				r, g, b = 255, 195, 70
				badge   = "● AFK 切断防止稼働中"
			end
			ringPx   = Clamp(baseSpan + 14 + math.floor(pulse * 10), 80, 440)
			showDome = (perf ~= "RING")
		elseif statusKind == "VENDOR_READY" then
			r, g, b = 52, 235, 155
			alpha   = 0.58 + 0.20 * pulse
			badge   = "◎ ベンダー検索可能エリア (安全圏)"
		elseif statusKind == "VENDOR_MAINT" then
			r, g, b = 255, 175, 45
			alpha   = 0.68 + 0.25 * pulse
			badge   = "⏳ ベンダー検索DBメンテ待機中"
		elseif statusKind == "VENDOR_WAKE" then
			r, g, b  = 80, 255, 175
			ringPx   = Clamp(baseSpan + 20 + math.floor((4.0 - st.vendorWakeTimer) * 24), 84, 460)
			alpha    = math.min(1.0, st.vendorWakeTimer * 0.45)
			badge    = "★ ベンダー検索 復帰！検索可能です ★"
			showDome = true
		end

		ApplyRingSprite(FE.STATUS_WIN .. "Ring", st.texRing, ringPx, r, g, b, alpha, FE.STATUS_WIN)
		if perf ~= "RING" and statusKind ~= "SPM_ARMED_1" and statusKind ~= "SPM_ARMED_2" then
			local f = math.floor(st.statusAnimTime * 8) % 16
			ApplySpriteSheetFrame(FE.STATUS_WIN .. "Outer", st.texMagicAura or st.texEvasion, f, ringPx + 24, r, g, b, alpha * 0.78, FE.STATUS_WIN)
		elseif showDome then
			local f = math.floor(st.statusAnimTime * 8) % 16
			ApplySpriteSheetFrame(FE.STATUS_WIN .. "Outer", st.texEvasion, f, ringPx + 18, r, g, b, alpha * 0.45, FE.STATUS_WIN)
		else
			WindowSetShowing(FE.STATUS_WIN .. "Outer", false)
		end

		local lblWin = FE.STATUS_WIN .. "Label"
		if DoesWindowNameExist(lblWin) then
			local wantShow = (S.showLabels == true and badge ~= "")
			if wantShow then
				if st.lastStatusBadge ~= badge then
					st.lastStatusBadge = badge
					LabelSetText(lblWin, W(badge))
				end
				if st.lastStatusR ~= r or st.lastStatusG ~= g or st.lastStatusB ~= b then
					st.lastStatusR, st.lastStatusG, st.lastStatusB = r, g, b
					LabelSetTextColor(lblWin, r, g, b)
				end
				if not st.lastStatusLblShow then
					st.lastStatusLblShow = true
					WindowSetShowing(lblWin, true)
				end
			elseif st.lastStatusLblShow ~= false then
				st.lastStatusLblShow = false
				WindowSetShowing(lblWin, false)
			end
		end

		if not st.statusShowing then
			WindowSetShowing(FE.STATUS_WIN, true)
			st.statusShowing = true
		end
	elseif st.statusShowing and DoesWindowNameExist(FE.STATUS_WIN) then
		WindowSetShowing(FE.STATUS_WIN, false)
		st.statusShowing = false
	end

	------------------------------------------------------------
	-- Layer 3: WWA Circular Slash (1-Tile / 2-Tile at Shoulder Height)
	------------------------------------------------------------
	if st.wwaActive then
		st.wwaElapsed = st.wwaElapsed + dt
		if st.wwaElapsed >= st.wwaDuration then
			st.wwaActive = false
		end
	end

	if st.wwaActive and DoesWindowNameExist(FE.WWA_WIN) then
		local wwaOx, wwaOy = FE.GetWWAAnchorOffset()
		WindowClearAnchors(FE.WWA_WIN)
		WindowAddAnchor(FE.WWA_WIN, "center", anchorWin, "center", wwaOx, wwaOy)

		local prog  = Clamp(st.wwaElapsed / st.wwaDuration, 0.0, 1.0)
		local frame = math.min(15, math.floor(prog * 16))
		local fade  = (prog < 0.72) and 1.0 or ((1.0 - prog) / 0.28)
		local alpha = 0.94 * fade
		local ed    = FE.ELEMENT_DEFS[st.wwaElem] or FE.ELEMENT_DEFS.PHYSICAL
		-- Dynamically scaled by current camera zoom (tileHalfUI): 1 tile = 1 character radius around player
		local px    = FE.CalcTileDiameterPx(1)

		if frame ~= st.wwaLastFrame or not st.wwaShowing or prog >= 0.72 then
			st.wwaLastFrame = frame
			ApplySpriteSheetFrame(FE.WWA_WIN .. "Outer", st.texWWAOuter, frame, px, ed.outer.r, ed.outer.g, ed.outer.b, alpha, FE.WWA_WIN)
			ApplySpriteSheetFrame(FE.WWA_WIN .. "Core", st.texWWAOuter, frame, math.floor(px * 0.78), ed.core.r, ed.core.g, ed.core.b, alpha * 0.45, FE.WWA_WIN)
		end

		local lblWin = FE.WWA_WIN .. "Label"
		if DoesWindowNameExist(lblWin) then
			if S.showLabels then
				LabelSetText(lblWin, W(string.format("WWA (%dマス)", st.wwaTiles)))
				LabelSetTextColor(lblWin, ed.label.r, ed.label.g, ed.label.b)
				WindowSetShowing(lblWin, true)
			else
				WindowSetShowing(lblWin, false)
			end
		end

		if not st.wwaShowing then
			WindowSetShowing(FE.WWA_WIN, true)
			st.wwaShowing = true
		end
	elseif st.wwaShowing and DoesWindowNameExist(FE.WWA_WIN) then
		WindowSetShowing(FE.WWA_WIN, false)
		st.wwaShowing = false
	end

	------------------------------------------------------------
	-- Layer 4: AoE / Earthquake / Wither (Standing Tile Center)
	------------------------------------------------------------
	if st.aoeActive then
		st.aoeElapsed = st.aoeElapsed + dt
		if st.aoeElapsed >= st.aoeDuration then
			st.aoeActive = false
		end
	end

	if st.aoeActive and DoesWindowNameExist(FE.AOE_WIN) then
		local footOx, footOy = FE.GetFootAnchorOffset()
		WindowClearAnchors(FE.AOE_WIN)
		WindowAddAnchor(FE.AOE_WIN, "center", anchorWin, "center", footOx, footOy)

		local prog  = Clamp(st.aoeElapsed / st.aoeDuration, 0.0, 1.0)
		local frame = math.min(15, math.floor(prog * 16))
		local fade  = st.aoeIsEarthquake
			and ((prog < 0.72) and 1.0 or ((1.0 - prog) / 0.28))
			or  ((prog < 0.65) and 1.0 or ((1.0 - prog) / 0.35))
		local alpha = (S.areaAlpha or 0.90) * fade
		local ed    = FE.ELEMENT_DEFS[st.aoeElem] or FE.ELEMENT_DEFS.PHYSICAL
		local px    = st.aoeIsEarthquake and FE.CalcEarthquakeDiameterPx(st.aoeTiles) or FE.CalcTileDiameterPx(st.aoeTiles)
		-- BUG-228: Native 45-deg isometric ellipse is baked into DDS; keep 1:1 sprite aspect (eqH = px, dustH = dustPx)
		local eqH   = px
		if st.aoeIsEarthquake then
			local hostW = math.max(960, math.floor(px * 1.20 + 80))
			local hostH = math.max(960, math.floor(eqH * 1.25 + 120))
			WindowSetDimensions(FE.AOE_WIN, hostW, hostH)
		end

		local useDedicatedVfx = (st.aoeIsEarthquake == true) or (st.aoeIsWither == true)

		if DoesWindowNameExist(FE.AOE_WIN .. "Ring") then
			if useDedicatedVfx then
				WindowSetShowing(FE.AOE_WIN .. "Ring", false)
			else
				WindowSetAlpha(FE.AOE_WIN .. "Ring", alpha * 0.85)
				WindowSetShowing(FE.AOE_WIN .. "Ring", true)
			end
		end

		if st.aoeIsEarthquake then
			-- BUG-163 / BUG-167 / BUG-228 (Quake Plan 2 + True 6..9-Tile Range):
			--   Outer = Ground-locked dark fissures + jagged basalt rock slabs + ultra-thin double gold range ring
			--   Core  = Expanding & softly rising billowing earthy dust/smoke cloud
			if frame ~= st.aoeLastFrame or px ~= st.aoeLastPx or not st.aoeShowing or prog >= 0.72 then
				st.aoeLastFrame = frame
				st.aoeLastPx    = px
				ApplySpriteSheetFrame(FE.AOE_WIN .. "Outer", "artemis_eq_shockwave", frame, px, 255, 255, 255, Clamp(alpha * 1.04, 0.0, 1.0), FE.AOE_WIN, eqH)
			end
			local coreWin = FE.AOE_WIN .. "Core"
			if DoesWindowNameExist(coreWin) then
				local dustPx = math.floor(px * (0.94 + 0.16 * prog) + 0.5)
				local dustH = dustPx
				local dustLiftY = -math.floor(tileHalfUI * 1.55 * prog + 0.5)
				local dustFade = (prog < 0.62) and 1.0 or ((1.0 - prog) / 0.38)
				-- BUG-164: Lighter, airy dust opacity (0.62) so center character, enemies & fissures stay clearly visible
				local dustAlpha = Clamp((S.areaAlpha or 0.90) * 0.62 * dustFade, 0.0, 1.0)
				ApplySpriteSheetFrame(coreWin, "artemis_eq_dust_cloud", frame, dustPx, 255, 255, 255, dustAlpha, FE.AOE_WIN, dustH)
				WindowClearAnchors(coreWin)
				WindowAddAnchor(coreWin, "center", FE.AOE_WIN, "center", 0, dustLiftY)
			end
		elseif frame ~= st.aoeLastFrame or px ~= st.aoeLastPx or not st.aoeShowing or prog >= 0.65 then
			st.aoeLastFrame = frame
			st.aoeLastPx    = px
			if useDedicatedVfx then
				local texO = st.texWither or st.texAreaOuter
				ApplySpriteSheetFrame(FE.AOE_WIN .. "Outer", texO, frame, px, 255, 255, 255, alpha, FE.AOE_WIN)
				if DoesWindowNameExist(FE.AOE_WIN .. "Core") then
					WindowSetShowing(FE.AOE_WIN .. "Core", false)
				end
			else
				local texO = st.texAreaOuter
				ApplySpriteSheetFrame(FE.AOE_WIN .. "Outer", texO, frame, px, ed.outer.r, ed.outer.g, ed.outer.b, alpha, FE.AOE_WIN)
				ApplySpriteSheetFrame(FE.AOE_WIN .. "Core", texO, frame, math.floor(px * 0.80), ed.core.r, ed.core.g, ed.core.b, alpha * 0.42, FE.AOE_WIN)
			end
		end

		local lblWin = FE.AOE_WIN .. "Label"
		if DoesWindowNameExist(lblWin) then
			if S.showLabels and st.aoeLabel ~= "" then
				LabelSetText(lblWin, W(st.aoeLabel))
				LabelSetTextColor(lblWin, ed.label.r, ed.label.g, ed.label.b)
				WindowSetShowing(lblWin, true)
			else
				WindowSetShowing(lblWin, false)
			end
		end

		if not st.aoeShowing then
			WindowSetShowing(FE.AOE_WIN, true)
			st.aoeShowing = true
		end
	elseif st.aoeShowing and DoesWindowNameExist(FE.AOE_WIN) then
		WindowSetShowing(FE.AOE_WIN, false)
		st.aoeShowing = false
	end

	------------------------------------------------------------
	-- Layer 5: Single-Target SPM Impact Cross-Slash Flash
	--          (Horizontal = Target X, Vertical = Player Body Height!)
	------------------------------------------------------------
	if st.spmActive then
		st.spmElapsed = st.spmElapsed + dt
		if st.spmElapsed >= st.spmDuration then
			st.spmActive = false
		end
	end

	if st.spmActive and DoesWindowNameExist(FE.TARGET_WIN) then
		local tOffX, tOffY = FE.ResolveTargetOffsetUI(st.spmTargetId, tileHalfUI, st.spmIsPreview)
		WindowClearAnchors(FE.TARGET_WIN)
		WindowAddAnchor(FE.TARGET_WIN, "center", anchorWin, "center", tOffX, tOffY)

		local prog  = Clamp(st.spmElapsed / st.spmDuration, 0.0, 1.0)
		local frame = math.min(15, math.floor(prog * 16))
		local fade  = (prog < 0.70) and 1.0 or ((1.0 - prog) / 0.30)
		local alpha = (S.spmImpactAlpha or 0.95) * fade
		local px    = Clamp(math.floor(tileHalfUI * 9.2 * (S.spmImpactScale or 1.0) + 0.5), 88, 640)
		local oc    = st.spmOuterCol or { r = 255, g = 180, b = 50 }
		local cc    = st.spmCoreCol  or { r = 255, g = 245, b = 200 }

		if frame ~= st.spmLastFrame or not st.spmShowing then
			st.spmLastFrame = frame
			ApplySpriteSheetFrame(FE.TARGET_WIN .. "Outer", st.texSpmOuter, frame, px, oc.r, oc.g, oc.b, alpha, FE.TARGET_WIN)
			if perf == "FULL" then
				ApplySpriteSheetFrame(FE.TARGET_WIN .. "Core", st.texSpmCore, frame, math.floor(px * 0.88), cc.r, cc.g, cc.b, alpha * 0.92, FE.TARGET_WIN)
			else
				WindowSetShowing(FE.TARGET_WIN .. "Core", false)
			end
		end

		local lblWin = FE.TARGET_WIN .. "Label"
		if DoesWindowNameExist(lblWin) then
			if S.showLabels and st.spmLabel ~= "" then
				LabelSetText(lblWin, W("★ " .. st.spmLabel))
				LabelSetTextColor(lblWin, oc.r, oc.g, oc.b)
				WindowSetShowing(lblWin, true)
			else
				WindowSetShowing(lblWin, false)
			end
		end

		if not st.spmShowing then
			WindowSetShowing(FE.TARGET_WIN, true)
			st.spmShowing = true
		end
	elseif st.spmShowing and DoesWindowNameExist(FE.TARGET_WIN) then
		WindowSetShowing(FE.TARGET_WIN, false)
		st.spmShowing = false
	end
end

----------------------------------------------------------------
-- 11. 5-Tab Unified Studio Window GUI ("ArtemisFieldEffectWindow")
----------------------------------------------------------------
function FE.BuildStudioWindow()
	local UI = Artemis.UI
	if not UI then return end
	local win = FE.WindowName
	if DoesWindowNameExist(win) then return end

	local T = (Artemis.Config and Artemis.Config.Theme) or {}

	UI.CreateWindow({
		name         = win,
		title        = "ARTEMIS 視点・カメラ・頭上基準・フィールドエフェクト 統合スタジオ",
		width        = 880,
		height       = 580,
		x            = 210,
		y            = 110,
		visible      = false,
		movable      = true,
		savePos      = true,
		lockable     = true,
		scalePresets = FE.SCALE_PRESETS,
		onClose      = function()
			FE.CloseStudio()
		end,
	})

	-- Top Master Bar (y = 38)
	UI.CreateCard(win, win .. "TopBar", {
		x      = 12,
		y      = 38,
		width  = 856,
		height = 42,
		bg     = { r = 14, g = 21, b = 34, a = 0.96 },
		border = { r = 56, g = 92, b = 140, a = 0.95 },
	})

	UI.CreateButton(win, win .. "MasterToggleBtn", {
		text      = "● 全エフェクト有効 (ON)",
		x         = 20,
		y         = 45,
		width     = 196,
		height    = 28,
		fontScale = 0.80,
		style     = "success",
		tooltip   = "フィールドキャラクターエフェクト全体のマスターON/OFFを切り替えます",
		onClick   = function()
			FE.ToggleEnabled()
		end,
	})

	UI.CreateLabel(win, win .. "PerfLbl", {
		text      = "描画負荷モード:",
		x         = 226,
		y         = 50,
		width     = 104,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = T.TextSecondary or { r = 165, g = 185, b = 215 },
	})

	local perfModes = {
		{ key = "FULL",  label = "標準フル(2層)", w = 104, tip = "外側＋コアの2層スプライトで最も美しく描画します" },
		{ key = "LIGHT", label = "省負荷(1層)",   w = 96,  tip = "1層スプライト＋10FPSに抑え、集団戦でも軽快に描画します" },
		{ key = "RING",  label = "超軽量リング",  w = 98,  tip = "スプライトアニメを止め、超軽量な範囲リングのみで描画します" },
	}
	local px = 332
	for _, pm in ipairs(perfModes) do
		local modeKey = pm.key
		UI.CreateButton(win, win .. "PerfBtn_" .. modeKey, {
			text      = pm.label,
			x         = px,
			y         = 46,
			width     = pm.w,
			height    = 26,
			fontScale = 0.76,
			style     = "default",
			tooltip   = pm.tip,
			onClick   = function()
				FE.Settings.perfMode = modeKey
				FE.SaveSettings()
				FE.RefreshStudioUI()
			end,
		})
		px = px + pm.w + 4
	end

	UI.CreateButton(win, win .. "ShowLabelsBtn", {
		text      = "文字ラベル: ON",
		x         = 642,
		y         = 46,
		width     = 112,
		height    = 26,
		fontScale = 0.75,
		style     = "default",
		tooltip   = "エフェクト発動時にフィールド上のコンパクト状態名ラベルを表示するか切り替えます",
		onClick   = function()
			FE.Settings.showLabels = not FE.Settings.showLabels
			FE.SaveSettings()
			FE.RefreshStudioUI()
		end,
	})

	UI.CreateButton(win, win .. "ResetDefaultBtn", {
		text      = "初期値へ戻す",
		x         = 760,
		y         = 46,
		width     = 100,
		height    = 26,
		fontScale = 0.75,
		style     = "default",
		tooltip   = "すべての視点・エフェクト設定を推奨初期値に戻します",
		onClick   = function()
			for k, v in pairs(FE.DefaultSettings) do
				FE.Settings[k] = v
			end
			if OverheadText and OverheadText.ResetAllOffsets then
				pcall(OverheadText.ResetAllOffsets)
			end
			FE.SaveSettings()
			FE.RefreshStudioUI()
		end,
	})

	-- Live 1-Click Preview Bar (y = 86)
	UI.CreateCard(win, win .. "PreviewBar", {
		x      = 12,
		y      = 86,
		width  = 856,
		height = 38,
		bg     = { r = 12, g = 18, b = 29, a = 0.96 },
		border = { r = 46, g = 74, b = 112, a = 0.92 },
	})

	UI.CreateLabel(win, win .. "PreviewHdrLbl", {
		text      = "▶ 実機テスト再生:",
		x         = 20,
		y         = 96,
		width     = 112,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 255, g = 215, b = 90 },
	})

	local previews = {
		{ id = "PrevCalib",   label = "🎯 足元基準グリッド", w = 120, fn = function() FE.TriggerCalibPreview(6.0); FE.TriggerShield("EVASION", 5.0, true) end },
		{ id = "PrevEvasion", label = "▶ Evasionドーム",     w = 110, fn = function() FE.TriggerShield("EVASION", 4.5, true) end },
		{ id = "PrevSpmDS",   label = "▶ ダブルストライク",  w = 116, fn = function() FE.TriggerSPMImpact(7, 0, true) end },
		{ id = "PrevSpmAI",   label = "▶ アーマーイグノア",  w = 116, fn = function() FE.TriggerSPMImpact(1, 0, true) end },
		{ id = "PrevWWA",     label = "▶ WWA旋風(1マス)",   w = 114, fn = function() FE.TriggerWWA(1, nil, true) end },
		{ id = "PrevEQ",      label = "▶ Earthquake(EQ)",   w = 114, fn = function() FE.PreviewEarthquakeSequence() end },
	}
	local pvx = 136
	for _, pv in ipairs(previews) do
		UI.CreateButton(win, win .. pv.id, {
			text      = pv.label,
			x         = pvx,
			y         = 92,
			width     = pv.w,
			height    = 26,
			fontScale = 0.74,
			style     = "primary",
			onClick   = pv.fn,
		})
		pvx = pvx + pv.w + 4
	end

	-- 5 Category Tabs (y = 132)
	local tabs = {
		{ idx = 1, label = "1. 視点・カメラ・頭上" },
		{ idx = 2, label = "2. 防御ドーム (Evasion)" },
		{ idx = 3, label = "3. SPM (待機＆閃光)" },
		{ idx = 4, label = "4. 範囲・衝撃波 (EQ)" },
		{ idx = 5, label = "5. AFK・ベンダー検索" },
	}
	for _, tb in ipairs(tabs) do
		local tIdx = tb.idx
		UI.CreateButton(win, win .. "TabBtn" .. tIdx, {
			text      = tb.label,
			x         = 12 + (tIdx - 1) * 172,
			y         = 132,
			width     = 168,
			height    = 30,
			fontScale = 0.76,
			style     = "default",
			onClick   = function()
				FE.State.activeTab = tIdx
				FE.RefreshStudioUI()
			end,
		})
	end

	-- Content Panel Host (y = 168, h = 364)
	UI.CreateCard(win, win .. "ContentCard", {
		x      = 12,
		y      = 168,
		width  = 856,
		height = 364,
		bg     = { r = 11, g = 16, b = 26, a = 0.96 },
		border = { r = 50, g = 78, b = 118, a = 0.95 },
	})

	-- Build pooled rows inside ContentCard (9 rows + right preview/sub-options)
	for r = 1, 9 do
		local ry = 180 + (r - 1) * 38
		local rowIdx = r
		UI.CreateButton(win, win .. "OptToggle" .. r, {
			text      = "",
			align     = "leftcenter",
			x         = 24,
			y         = ry,
			width     = 410,
			height    = 30,
			fontScale = 0.76,
			style     = "default",
			onClick   = function()
				FE.OnStudioRowToggle(rowIdx)
			end,
		})

		UI.CreateButton(win, win .. "OptSubA" .. r, {
			text      = "",
			x         = 444,
			y         = ry,
			width     = 132,
			height    = 30,
			fontScale = 0.74,
			style     = "default",
			onClick   = function()
				FE.OnStudioRowSubA(rowIdx)
			end,
		})

		UI.CreateButton(win, win .. "OptSubB" .. r, {
			text      = "",
			x         = 582,
			y         = ry,
			width     = 132,
			height    = 30,
			fontScale = 0.74,
			style     = "default",
			onClick   = function()
				FE.OnStudioRowSubB(rowIdx)
			end,
		})

		UI.CreateButton(win, win .. "OptSubC" .. r, {
			text      = "",
			x         = 720,
			y         = ry,
			width     = 134,
			height    = 30,
			fontScale = 0.74,
			style     = "default",
			onClick   = function()
				FE.OnStudioRowSubC(rowIdx)
			end,
		})
	end

	-- Footer Hint Bar (y = 540)
	UI.CreateLabel(win, win .. "FooterHintLbl", {
		text      = "💡 タブ1で『足元1マス＆3マス基準グリッド』をONにすると、地面の掘ったマーク・範囲衝撃波・頭上バーの位置を同時に目視調整できます。",
		x         = 16,
		y         = 544,
		width     = 848,
		height    = 20,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 155, g = 205, b = 245 },
	})

	FE.RefreshStudioUI()
end

local function SetRowConfig(win, r, toggleText, isOn, subAText, subAStyle, subBText, subBStyle, subCText, subCStyle)
	local UI = Artemis.UI
	local tBtn = win .. "OptToggle" .. r
	local aBtn = win .. "OptSubA" .. r
	local bBtn = win .. "OptSubB" .. r
	local cBtn = win .. "OptSubC" .. r

	if not toggleText or toggleText == "" then
		if DoesWindowNameExist(tBtn) then WindowSetShowing(tBtn, false) end
		if DoesWindowNameExist(aBtn) then WindowSetShowing(aBtn, false) end
		if DoesWindowNameExist(bBtn) then WindowSetShowing(bBtn, false) end
		if DoesWindowNameExist(cBtn) then WindowSetShowing(cBtn, false) end
		return
	end

	if DoesWindowNameExist(tBtn) then
		WindowSetShowing(tBtn, true)
		UI.SetButtonStyle(tBtn, isOn and "success" or "default", (isOn and "✓ " or "□ ") .. toggleText)
	end
	if DoesWindowNameExist(aBtn) then
		if subAText and subAText ~= "" then
			WindowSetShowing(aBtn, true)
			UI.SetButtonStyle(aBtn, subAStyle or "default", subAText)
		else
			WindowSetShowing(aBtn, false)
		end
	end
	if DoesWindowNameExist(bBtn) then
		if subBText and subBText ~= "" then
			WindowSetShowing(bBtn, true)
			UI.SetButtonStyle(bBtn, subBStyle or "default", subBText)
		else
			WindowSetShowing(bBtn, false)
		end
	end
	if DoesWindowNameExist(cBtn) then
		if subCText and subCText ~= "" then
			WindowSetShowing(cBtn, true)
			UI.SetButtonStyle(cBtn, subCStyle or "default", subCText)
		else
			WindowSetShowing(cBtn, false)
		end
	end
end

local function FormatOverheadPosShort(val)
	local v = math.floor((tonumber(val) or 0) + 0.5)
	if v == 0 then return "頭上(0)" end
	if v > 0  then return string.format("頭の上(+%d)", v) end
	if v >= -30 then return string.format("頭付近(%d)", v) end
	if v >= -74 then return string.format("胴体(%d)", v) end
	return string.format("足元(%d)", v)
end

function FE.RefreshStudioUI()
	local UI = Artemis.UI
	local win = FE.WindowName
	if not UI or not DoesWindowNameExist(win) then return end

	local S  = FE.Settings
	local st = FE.State

	UI.SetButtonStyle(
		win .. "MasterToggleBtn",
		S.enabled and "success" or "danger",
		S.enabled and "● 全エフェクト有効 (ON)" or "○ 全エフェクト停止 (OFF)"
	)

	for _, key in ipairs({ "FULL", "LIGHT", "RING" }) do
		if DoesWindowNameExist(win .. "PerfBtn_" .. key) then
			local lbl = (key == "FULL" and "標準フル(2層)") or (key == "LIGHT" and "省負荷(1層)") or "超軽量リング"
			UI.SetButtonStyle(win .. "PerfBtn_" .. key, (S.perfMode == key) and "primary" or "default", lbl)
		end
	end

	UI.SetButtonStyle(
		win .. "ShowLabelsBtn",
		S.showLabels and "primary" or "default",
		S.showLabels and "文字ラベル: ON" or "文字ラベル: OFF"
	)

	local tLabels = {
		"1. 視点・カメラ・頭上",
		"2. 防御ドーム (Evasion)",
		"3. SPM (待機＆閃光)",
		"4. 範囲・衝撃波 (EQ)",
		"5. AFK・ベンダー検索",
	}
	for t = 1, 5 do
		if DoesWindowNameExist(win .. "TabBtn" .. t) then
			UI.SetButtonStyle(win .. "TabBtn" .. t, (st.activeTab == t) and "primary" or "default", tLabels[t])
		end
	end

	local tab = st.activeTab
	if tab == 1 then
		local zoomStr = string.format("Zoom: %d%% (%.1f)", st.cameraZoomPct or 100, st.cameraZoom or 16.0)
		local tileStr = string.format("1マス幅: %d px", math.floor(((st.tileHalfUI or 22.0) * 2.0) + 0.5))
		local thnOn   = (not Artemis.TreasureHuntNavi) or (not Artemis.TreasureHuntNavi.Settings) or (Artemis.TreasureHuntNavi.Settings.MarkerEnabled ~= false)
		local selfHpOn   = (OverheadText and OverheadText.GetGroupSetting and (tonumber(OverheadText.GetGroupSetting("self", "statusMode")) or 0) > 0) == true
		local baseOffY   = (OverheadText and OverheadText.GetBaseOffsetY and OverheadText.GetBaseOffsetY()) or 0
		local ohScalePct = (OverheadText and OverheadText.GetScalePct and OverheadText.GetScalePct()) or 100
		local selfBarStr = selfHpOn and "HPバー: ON (7px)" or "HPバー: OFF"

		SetRowConfig(win, 1, "🎯 足元1マス＆3マス基準グリッドを表示して位置合わせ", S.calibGridEnabled,
			zoomStr, "primary",
			tileStr, "default",
			"▶ グリッド＋試写", "primary")
		SetRowConfig(win, 2, "3Dカメラズーム自動追従 (マウスホイール拡大縮小に連動)", S.autoZoomSync,
			string.format("タイル倍率: %d%%", S.tileScalePct or 100), "primary",
			string.format("手動基準: %.0f", S.manualCameraZoom or 16.0), "default",
			"現在視点で基準校正", "primary")
		SetRowConfig(win, 3, "掘る動作・歩行ステップ・騎乗切替時のズーム揺れ防止ロック", S.motionLockEnabled,
			"状態: " .. (st.mountProfileName or "徒歩"), "default",
			thnOn and "宝掘り枠: 連動ON" or "宝掘り枠: OFF", thnOn and "success" or "default",
			"宝ナビを開く", "primary")
		SetRowConfig(win, 4, "足元タイル中心の微調整 (地面掘りマーク・範囲・足元リング)", true,
			string.format("左右 X: %+d px", S.centerOffsetX or 0), "default",
			string.format("上下 Y: %+d px", S.centerOffsetY or 0), "default",
			"足元中心を0に戻す", "default")
		SetRowConfig(win, 5, "キャラ胴体・ドーム・WWAの高さ微調整 (ドーム・WWA・SPM)", true,
			string.format("ドーム高: %+d px", S.domeYOffset or 0), "default",
			string.format("範囲/WWA: %+d px", S.areaYOffset or 0), "default",
			"高さを0に戻す", "default")
		SetRowConfig(win, 6, "自キャラの頭上HPバー ＆ 頭上表示の基準位置 (全対象共通)", selfHpOn,
			selfBarStr, selfHpOn and "success" or "default",
			"基準位置: " .. FormatOverheadPosShort(baseOffY), "primary",
			"標準位置へ戻す", "default")
		SetRowConfig(win, 7, "頭上表示のサイズ倍率 (全要素共通)", true,
			string.format("サイズ倍率: %d%%", ohScalePct), "primary",
			nil, nil,
			"頭上詳細設定を開く", "primary")
		SetRowConfig(win, 8, "画面中央2D警告エフェクト (HP低下・武装解除・破片・コープ)", S.centerScreenMaster,
			S.centerScreenStatus and "状態警告: ON" or "状態警告: OFF", S.centerScreenStatus and "success" or "default",
			S.centerScreenCombat and "破片/コープ: ON" or "破片/コープ: OFF", S.centerScreenCombat and "success" or "default",
			"▶ 中央警告テスト", "primary")
		SetRowConfig(win, 9, nil)
	elseif tab == 2 then
		local thName = (FE.DOME_THEMES[S.evasionTheme] and FE.DOME_THEMES[S.evasionTheme].nameJP) or "星雲パープル"
		SetRowConfig(win, 1, "武士道 Evasion 3D回転ドームを表示", S.evasionEnabled,
			"色: " .. thName, "primary",
			string.format("倍率: %d%%", math.floor(S.evasionScale * 100 + 0.5)), "default",
			"▶ ドーム試写", "primary")
		SetRowConfig(win, 2, "Evasion 終了2秒前の点滅予告を有効化", S.evasionBlinkWarn,
			string.format("濃度: %d%%", math.floor(S.evasionAlpha * 100 + 0.5)), "default",
			string.format("回転: %d FPS", S.evasionFps), "default",
			nil, nil)
		SetRowConfig(win, 3, "文字しか出ない防御バフのシールド可視化 (全体)", S.subShieldEnabled, nil, nil, nil, nil, nil, nil)
		SetRowConfig(win, 4, "Confidence (武士道: 翠風エメラルド再生ドーム)", S.confidenceEnabled,
			nil, nil, nil, nil, "▶ Confidence試写", "primary")
		SetRowConfig(win, 5, "Counter Attack (武士道: 金剛ゴールド反撃ドーム)", S.counterEnabled,
			nil, nil, nil, nil, "▶ Counter試写", "primary")
		SetRowConfig(win, 6, "Attune Weapon (霊話: 蒼星シアン物理吸収ドーム)", S.attuneEnabled,
			nil, nil, nil, nil, "▶ Attune試写", "primary")
		SetRowConfig(win, 7, "Feint / Block (SPM防御成功時の紫電シールド)", S.feintShieldEnabled,
			nil, nil, nil, nil, "▶ Feint試写", "primary")
		SetRowConfig(win, 8, nil)
		SetRowConfig(win, 9, nil)
	elseif tab == 3 then
		local wwaColName = (S.wwaColorMode == "AUTO") and "自動(武器属性)" or (FE.ELEMENT_DEFS[S.wwaColorMode] and FE.ELEMENT_DEFS[S.wwaColorMode].shortJP or "物理")
		local spmColName = (S.spmImpactColorMode == "AUTO") and "自動(SPM固有色)" or (FE.ELEMENT_DEFS[S.spmImpactColorMode] and FE.ELEMENT_DEFS[S.spmImpactColorMode].shortJP or "炎")
		local wwaTileStr = (S.wwaRadiusTiles == 0) and "範囲: UO仕様(1/2)" or string.format("範囲: %dマス", S.wwaRadiusTiles)
		local scopeStr   = (S.spmImpactScope == "ALL") and "対象: 全SPM(31種)" or "対象: 主要打撃のみ"

		SetRowConfig(win, 1, "SPM 発動待機中 (Armed) の自キャラ足元リング", S.spmArmedEnabled,
			"第1=金 / 第2=蒼", "default", nil, nil, "▶ 待機リング試写", "primary")
		SetRowConfig(win, 2, "WWA / Frenzied WWA 回転斬撃エフェクト (肩の高さ基準)", S.wwaEnabled,
			"色: " .. wwaColName, "primary", wwaTileStr, "default", "▶ WWA試写", "primary")
		SetRowConfig(win, 3, "単体SPM 発動ヒット時のターゲット閃光 (胴体高固定)", S.spmImpactEnabled,
			scopeStr, "primary", "色: " .. spmColName, "default", "▶ DS閃光試写", "primary")
		SetRowConfig(win, 4, "アーマーイグノア / ピアース (プラチナシアン貫通閃光)", S.spmImpactEnabled,
			string.format("サイズ: %d%%", math.floor(S.spmImpactScale * 100 + 0.5)), "default",
			string.format("濃度: %d%%", math.floor(S.spmImpactAlpha * 100 + 0.5)), "default",
			"▶ AI貫通試写", "primary")
		SetRowConfig(win, 5, "モータルストライク / ブリード (深紅クリムゾン刻印)", S.spmImpactEnabled,
			nil, nil, nil, nil, "▶ Mortal試写", "primary")
		SetRowConfig(win, 6, "クラッシング / コンカッション (黄金アンバー重撃)", S.spmImpactEnabled,
			nil, nil, nil, nil, "▶ Crushing試写", "primary")
		SetRowConfig(win, 7, "パラライズ / ナーブ / フェイント (紫電バイオレット)", S.spmImpactEnabled,
			nil, nil, nil, nil, "▶ Paralyze試写", "primary")
		SetRowConfig(win, 8, nil)
		SetRowConfig(win, 9, nil)
	elseif tab == 4 then
		local areaColName = (S.areaElementMode == "AUTO") and "自動(呪文/武器)" or (FE.ELEMENT_DEFS[S.areaElementMode] and FE.ELEMENT_DEFS[S.areaElementMode].shortJP or "炎")
		local areaTileStr = (S.areaRadiusTiles == 0) and "範囲: UO仕様自動" or string.format("範囲: %dマス固定", S.areaRadiusTiles)

		SetRowConfig(win, 1, "範囲呪文エフェクト全体 (Earthquake / Wither / Holy Light)", S.aoeSpellEnabled,
			"色: " .. areaColName, "primary", areaTileStr, "default", nil, nil)
		SetRowConfig(win, 2, "アースクエイク (Earthquake: 6マス衝撃波・ワンショット省負荷)", S.earthquakeEnabled,
			string.format("濃度: %d%%", math.floor(S.areaAlpha * 100 + 0.5)), "default",
			string.format("再生: %.2f秒", S.areaDuration), "default",
			"▶ Earthquake試写", "primary")
		SetRowConfig(win, 3, "ウィザー / ホーリーライト (Wither 4マス / Holy Light 3マス)", S.aoeSpellEnabled,
			nil, nil, nil, nil, "▶ Wither試写", "primary")
		SetRowConfig(win, 4, "3Dカメラズーム連動タイルサイズ計算 (Auto Zoom Sync)", S.autoZoomSync,
			string.format("1マス幅: %dpx", math.floor(((st.tileHalfUI or 22.0) * 2.0) + 0.5)), "default",
			nil, nil, "視点・基準タブへ", "primary")
		SetRowConfig(win, 5, nil)
		SetRowConfig(win, 6, nil)
		SetRowConfig(win, 7, nil)
		SetRowConfig(win, 8, nil)
		SetRowConfig(win, 9, nil)
	else
		local afkThemeStr = (S.afkEffectTheme == "ARCANE" and "色: 蒼星シアン") or (S.afkEffectTheme == "EMERALD" and "色: エメラルド") or "色: 金剛アンバー"
		local dispModeStr = (S.vendorReadyDisplayMode == "ALWAYS") and "表示: 安全圏で常時" or "表示: 検索窓/メンテ時"

		SetRowConfig(win, 1, "AFKモード中のフィールド保護オーラ＆ドーム表示", S.afkEffectEnabled,
			afkThemeStr, "primary",
			(Artemis.AFK and Artemis.AFK.Enabled) and "現在: AFK稼働中" or "現在: AFK停止中", "default",
			"▶ AFKオーラ試写", "primary")
		SetRowConfig(win, 2, "ベンダー検索可能エリア (街・家・宿屋) オーラリング表示", S.vendorReadyEffectEnabled,
			dispModeStr, "primary", nil, nil, "▶ 検索可能試写", "primary")
		SetRowConfig(win, 3, "アトランDBメンテ時の待機パルス＆復帰フラッシュ表示", S.vendorReadyEffectEnabled,
			nil, nil, nil, nil, "▶ メンテ復帰試写", "primary")
		SetRowConfig(win, 4, "DBメンテ遭遇時に自動でAFK切断防止をON＋メンテ明け自動再開", S.vendorMaintAutoAFK,
			"切断防止0xB8連動", "success", nil, nil, "ベンダー検索を開く", "primary")
		SetRowConfig(win, 5, nil)
		SetRowConfig(win, 6, nil)
		SetRowConfig(win, 7, nil)
		SetRowConfig(win, 8, nil)
		SetRowConfig(win, 9, nil)
	end
end

local function CycleListKey(orderList, curKey)
	for i, k in ipairs(orderList) do
		if k == curKey then
			return orderList[(i % #orderList) + 1]
		end
	end
	return orderList[1]
end

function FE.OnStudioRowToggle(r)
	local S   = FE.Settings
	local tab = FE.State.activeTab
	if tab == 1 then
		if r == 1 then
			S.calibGridEnabled = not S.calibGridEnabled
			if S.calibGridEnabled then FE.UpdateCameraAndTileMetrics(0.05) end
		elseif r == 2 then
			S.autoZoomSync = not S.autoZoomSync
			FE.State.activeCalibK       = nil
			FE.State.needBaselineXfer   = false
			FE.State.zoomCalibratedOnce = false
			FE.UpdateCameraAndTileMetrics(0.05)
		elseif r == 3 then
			S.motionLockEnabled = not S.motionLockEnabled
		elseif r == 6 then
			if OverheadText and OverheadText.GetGroupSetting and OverheadText.SetGroupSetting then
				local cur = tonumber(OverheadText.GetGroupSetting("self", "statusMode")) or 0
				OverheadText.SetGroupSetting("self", "statusMode", (cur > 0) and 0 or 1)
			end
		elseif r == 8 then
			S.centerScreenMaster = not S.centerScreenMaster
		end
	elseif tab == 2 then
		if r == 1 then S.evasionEnabled = not S.evasionEnabled
		elseif r == 2 then S.evasionBlinkWarn = not S.evasionBlinkWarn
		elseif r == 3 then S.subShieldEnabled = not S.subShieldEnabled
		elseif r == 4 then S.confidenceEnabled = not S.confidenceEnabled
		elseif r == 5 then S.counterEnabled = not S.counterEnabled
		elseif r == 6 then S.attuneEnabled = not S.attuneEnabled
		elseif r == 7 then S.feintShieldEnabled = not S.feintShieldEnabled end
	elseif tab == 3 then
		if r == 1 then S.spmArmedEnabled = not S.spmArmedEnabled
		elseif r == 2 then S.wwaEnabled = not S.wwaEnabled
		elseif r >= 3 and r <= 7 then S.spmImpactEnabled = not S.spmImpactEnabled end
	elseif tab == 4 then
		if r == 1 or r == 3 then S.aoeSpellEnabled = not S.aoeSpellEnabled
		elseif r == 2 then S.earthquakeEnabled = not S.earthquakeEnabled
		elseif r == 4 then
			S.autoZoomSync = not S.autoZoomSync
			FE.State.activeCalibK       = nil
			FE.State.needBaselineXfer   = false
			FE.State.zoomCalibratedOnce = false
			FE.UpdateCameraAndTileMetrics(0.05)
		end
	elseif tab == 5 then
		if r == 1 then S.afkEffectEnabled = not S.afkEffectEnabled
		elseif r == 2 or r == 3 then S.vendorReadyEffectEnabled = not S.vendorReadyEffectEnabled
		elseif r == 4 then
			S.vendorMaintAutoAFK = not S.vendorMaintAutoAFK
			if Artemis.VendorSearch and Artemis.VendorSearch.SetMaintAutoAFK then
				Artemis.VendorSearch.SetMaintAutoAFK(S.vendorMaintAutoAFK)
			end
		end
	end
	FE.SaveSettings()
	FE.RefreshStudioUI()
end

function FE.OnStudioRowSubA(r)
	local S   = FE.Settings
	local tab = FE.State.activeTab
	if tab == 1 then
		if r == 1 then
			S.calibGridEnabled = not S.calibGridEnabled
		elseif r == 2 then
			local scales = { 80, 90, 95, 100, 105, 110, 120 }
			S.tileScalePct = CycleListKey(scales, S.tileScalePct or 100)
			FE.UpdateCameraAndTileMetrics(0.05)
		elseif r == 4 then
			local nextX = (S.centerOffsetX or 0) + 4
			if nextX > 24 then nextX = -24 end
			S.centerOffsetX = nextX
		elseif r == 5 then
			local nextY = (S.domeYOffset or 0) + 4
			if nextY > 28 then nextY = -28 end
			S.domeYOffset = nextY
			FE.TriggerShield("EVASION", 3.5, true)
		elseif r == 6 then
			if OverheadText and OverheadText.GetGroupSetting and OverheadText.SetGroupSetting then
				local cur = tonumber(OverheadText.GetGroupSetting("self", "statusMode")) or 0
				OverheadText.SetGroupSetting("self", "statusMode", (cur > 0) and 0 or 1)
			end
		elseif r == 7 then
			if OverheadText and OverheadText.GetScalePct and OverheadText.SetScalePct then
				local scales = { 80, 90, 100, 115, 130 }
				local cur = OverheadText.GetScalePct() or 100
				OverheadText.SetScalePct(CycleListKey(scales, cur))
			end
		elseif r == 8 then
			S.centerScreenStatus = not S.centerScreenStatus
		end
	elseif tab == 2 then
		if r == 1 then
			S.evasionTheme = CycleListKey(FE.DOME_THEME_ORDER, S.evasionTheme)
			FE.TriggerShield("EVASION", 3.5, true)
		elseif r == 2 then
			S.evasionAlpha = (S.evasionAlpha >= 0.95) and 0.40 or Clamp(S.evasionAlpha + 0.15, 0.25, 1.00)
		end
	elseif tab == 3 then
		if r == 2 then
			S.wwaColorMode = CycleListKey(FE.ELEMENT_ORDER, S.wwaColorMode)
		elseif r == 3 then
			S.spmImpactScope = (S.spmImpactScope == "ALL") and "MAJOR" or "ALL"
		elseif r == 4 then
			S.spmImpactScale = (S.spmImpactScale >= 1.40) and 0.80 or Clamp(S.spmImpactScale + 0.20, 0.60, 1.60)
		end
	elseif tab == 4 then
		if r == 1 then
			S.areaElementMode = CycleListKey(FE.ELEMENT_ORDER, S.areaElementMode)
		elseif r == 2 then
			S.areaAlpha = (S.areaAlpha >= 0.95) and 0.45 or Clamp(S.areaAlpha + 0.15, 0.30, 1.00)
		end
	elseif tab == 5 then
		if r == 1 then
			local order = { "ARCANE", "GOLD", "EMERALD" }
			S.afkEffectTheme = CycleListKey(order, S.afkEffectTheme)
			FE.TriggerStatusPreview("AFK", 4.0)
		elseif r == 2 then
			S.vendorReadyDisplayMode = (S.vendorReadyDisplayMode == "ALWAYS") and "WINDOW_ONLY" or "ALWAYS"
		end
	end
	FE.SaveSettings()
	FE.RefreshStudioUI()
end

function FE.OnStudioRowSubB(r)
	local S   = FE.Settings
	local tab = FE.State.activeTab
	if tab == 1 then
		if r == 2 then
			local zooms = { 12.0, 14.0, 16.0, 19.0, 22.0, 25.0 }
			S.manualCameraZoom = CycleListKey(zooms, S.manualCameraZoom or 16.0)
			FE.State.activeCalibK       = nil
			FE.State.needBaselineXfer   = false
			FE.State.zoomCalibratedOnce = false
			FE.UpdateCameraAndTileMetrics(0.05)
		elseif r == 3 then
			local thn = Artemis.TreasureHuntNavi
			if thn and thn.Settings then
				thn.Settings.MarkerEnabled = not (thn.Settings.MarkerEnabled ~= false)
				if thn.SaveSettings then pcall(thn.SaveSettings) end
			end
		elseif r == 4 then
			local nextY = (S.centerOffsetY or 0) + 4
			if nextY > 24 then nextY = -24 end
			S.centerOffsetY = nextY
		elseif r == 5 then
			local nextY = (S.areaYOffset or 0) + 4
			if nextY > 28 then nextY = -28 end
			S.areaYOffset = nextY
			FE.TriggerWWA(1, nil, true)
		elseif r == 6 then
			if OverheadText and OverheadText.GetBaseOffsetY and OverheadText.SetBaseOffsetY then
				local presets = { -64, -40, -20, 0, 20 }
				local cur = OverheadText.GetBaseOffsetY() or 0
				local bestIdx = 4
				local bestDiff = 999
				for i, p in ipairs(presets) do
					if math.abs(cur - p) < bestDiff then bestDiff = math.abs(cur - p); bestIdx = i end
				end
				OverheadText.SetBaseOffsetY(presets[(bestIdx % #presets) + 1])
			end
		elseif r == 7 then
			-- BUG-126: 頭上表示のサイズ倍率は SubA 1ボタンへ統一済み (SubB 非表示)
		elseif r == 8 then
			S.centerScreenCombat = not S.centerScreenCombat
		end
	elseif tab == 2 then
		if r == 1 then
			S.evasionScale = (S.evasionScale >= 1.40) and 0.80 or Clamp(S.evasionScale + 0.20, 0.60, 1.60)
			FE.TriggerShield("EVASION", 3.5, true)
		elseif r == 2 then
			S.evasionFps = (S.evasionFps == 10 and 16) or (S.evasionFps == 16 and 24) or 10
		end
	elseif tab == 3 then
		if r == 2 then
			S.wwaRadiusTiles = (S.wwaRadiusTiles + 1) % 4
		elseif r == 3 then
			S.spmImpactColorMode = CycleListKey(FE.ELEMENT_ORDER, S.spmImpactColorMode)
		elseif r == 4 then
			S.spmImpactAlpha = (S.spmImpactAlpha >= 0.95) and 0.50 or Clamp(S.spmImpactAlpha + 0.15, 0.30, 1.00)
		end
	elseif tab == 4 then
		if r == 1 then
			S.areaRadiusTiles = (S.areaRadiusTiles + 1) % 7
		elseif r == 2 then
			S.areaDuration = (S.areaDuration >= 0.85) and 0.45 or Clamp(S.areaDuration + 0.12, 0.40, 0.95)
		end
	end
	FE.SaveSettings()
	FE.RefreshStudioUI()
end

function FE.OnStudioRowSubC(r)
	local S   = FE.Settings
	local tab = FE.State.activeTab
	if tab == 1 then
		if r == 1 then
			FE.TriggerCalibPreview(6.0)
			FE.TriggerShield("EVASION", 5.0, true)
		elseif r == 2 then
			FE.RecalibrateCameraBaseline()
		elseif r == 3 then
			if Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.ToggleWindow then
				Artemis.TreasureHuntNavi.ToggleWindow()
			end
		elseif r == 4 then
			S.centerOffsetX = 0
			S.centerOffsetY = 0
			FE.SaveSettings()
			FE.RefreshStudioUI()
		elseif r == 5 then
			S.domeYOffset = 0
			S.areaYOffset = 0
			FE.SaveSettings()
			FE.RefreshStudioUI()
		elseif r == 6 then
			if OverheadText and OverheadText.ResetAllOffsets then
				pcall(OverheadText.ResetAllOffsets)
			end
			FE.RefreshStudioUI()
		elseif r == 7 then
			if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
				Artemis.SettingsMenu.OpenCategory("ChatLog")
			end
		elseif r == 8 then
			FE.TriggerCenterScreenAlert("splintering", true)
		end
	elseif tab == 2 then
		if r == 1 then FE.TriggerShield("EVASION", 4.5, true)
		elseif r == 4 then FE.TriggerShield("CONFIDENCE", 4.0, true)
		elseif r == 5 then FE.TriggerShield("COUNTER", 4.0, true)
		elseif r == 6 then FE.TriggerShield("ATTUNE", 4.5, true)
		elseif r == 7 then FE.TriggerShield("FEINT", 4.0, true) end
	elseif tab == 3 then
		if r == 1 then FE.TriggerStatusPreview("SPM_ARMED_1", 4.0)
		elseif r == 2 then FE.TriggerWWA(1, nil, true)
		elseif r == 3 then FE.TriggerSPMImpact(7, 0, true)
		elseif r == 4 then FE.TriggerSPMImpact(1, 0, true)
		elseif r == 5 then FE.TriggerSPMImpact(9, 0, true)
		elseif r == 6 then FE.TriggerSPMImpact(4, 0, true)
		elseif r == 7 then FE.TriggerSPMImpact(11, 0, true) end
	elseif tab == 4 then
		if r == 2 then FE.TriggerAoE(6, "PHYSICAL", "EARTHQUAKE (6マス)", true, true)
		elseif r == 3 then FE.TriggerAoE(4, "COLD", "WITHER (4マス)", false, true)
		elseif r == 4 then
			FE.State.activeTab = 1
			FE.RefreshStudioUI()
		end
	elseif tab == 5 then
		if r == 1 then FE.TriggerStatusPreview("AFK", 4.5)
		elseif r == 2 then FE.TriggerStatusPreview("VENDOR_READY", 4.5)
		elseif r == 3 then
			FE.State.vendorWakeTimer = 4.0
			FE.TriggerStatusPreview("VENDOR_WAKE", 4.0)
		elseif r == 4 then
			if Artemis.VendorSearch and Artemis.VendorSearch.OpenStudio then
				Artemis.VendorSearch.OpenStudio()
			end
		end
	end
end

function FE.OpenStudio(tabIdx, forceStandalone)
	local subTab = "camera"
	if type(tabIdx) == "string" then
		local map = { camera = 1, shield = 2, spm = 3, aoe = 4, afk = 5 }
		FE.State.activeTab = map[tabIdx] or 1
		local smMap = {
			camera   = "camera",
			overhead = "overhead",
			shield   = "combatfx",
			spm      = "combatfx",
			combatfx = "combatfx",
			aoe      = "aoeafk",
			afk      = "aoeafk",
			aoeafk   = "aoeafk",
		}
		subTab = smMap[tabIdx] or "camera"
	elseif tabIdx and tonumber(tabIdx) then
		local t = Clamp(math.floor(tonumber(tabIdx)), 1, 5)
		FE.State.activeTab = t
		if t == 1 then
			subTab = "camera"
		elseif t == 2 or t == 3 then
			subTab = "combatfx"
		else
			subTab = "aoeafk"
		end
	end

	FE.UpdateCameraAndTileMetrics(0.05)

	if not forceStandalone and Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
		if DoesWindowNameExist(FE.WindowName) then
			WindowSetShowing(FE.WindowName, false)
		end
		Artemis.SettingsMenu.OpenCategory("ViewEffects", subTab)
		return
	end

	FE.BuildStudioWindow()
	if DoesWindowNameExist(FE.WindowName) then
		WindowSetShowing(FE.WindowName, true)
		FE.RefreshStudioUI()
	end
end

function FE.CloseStudio()
	if DoesWindowNameExist(FE.WindowName) then
		WindowSetShowing(FE.WindowName, false)
	end
end

function FE.ToggleConfigWindow()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
		if DoesWindowNameExist(FE.WindowName) then
			WindowSetShowing(FE.WindowName, false)
		end
		if DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") and Artemis.SettingsMenu.ActiveCategory == "ViewEffects" then
			WindowSetShowing("SettingsWindow", false)
		else
			Artemis.SettingsMenu.OpenCategory("ViewEffects", "camera")
		end
		return
	end
	if DoesWindowNameExist(FE.WindowName) and WindowGetShowing(FE.WindowName) then
		FE.CloseStudio()
	else
		FE.OpenStudio(1, true)
	end
end
FE.ToggleStudio = FE.ToggleConfigWindow

function FE.ToggleEnabled()
	FE.Settings.enabled = not FE.Settings.enabled
	FE.SaveSettings()
	FE.RefreshStudioUI()
	if WindowUtils and WindowUtils.ChatPrint then
		WindowUtils.ChatPrint(
			W("[フィールドエフェクト] ") .. (FE.Settings.enabled and W("ON (有効)") or W("OFF (停止)")),
			SystemData.ChatLogFilters.SYSTEM
		)
	end
end

----------------------------------------------------------------
-- 12. Hybrid Right-Click Context Menu Integration for Hotbars
----------------------------------------------------------------
function FE.AppendSlotContextMenu(actionType, actionId, param)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return false
	end
	actionType = tonumber(actionType) or 0
	actionId   = tonumber(actionId) or 0
	local S    = FE.Settings

	-- 1. FieldEffect Toggle / Config Actions (5753, 5754, 6049, 6050)
	if actionId == FE.ACTION_ID_TOGGLE or actionId == FE.ACTION_ID_CONFIG
		or actionId == FE.LEGACY_ID_TOGGLE or actionId == FE.LEGACY_ID_CONFIG then
		-- BUG-401: Guard against legacy TreasureHuntNavi.OnDigButtonClicked() slots that used old ID 5753
		if param and param.HotbarId and param.ItemIndex and UserActionSpeechGetText then
			local okSp, spW = pcall(UserActionSpeechGetText, param.HotbarId, param.ItemIndex, param.SubIndex or 0)
			if okSp and spW and spW ~= L"" then
				local spStr = tostring(spW)
				if not string.find(spStr, "FieldEffect", 1, true) then
					return false
				end
			end
		end
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("★ フィールドエフェクト全体を有効にする"),
			0, "artemis_fe_toggle_master", param, S.enabled == true
		)
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("🎯 足元1マス＆3マス基準グリッドを表示"),
			0, "artemis_fe_toggle_calib", param, S.calibGridEnabled == true
		)
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("★ 視点・エフェクト統合スタジオを開く..."),
			0, "artemis_fe_open_studio_1", param, false
		)
		return true
	end

	-- 2. Bushido Evasion (Spell 403) & Sub-Shield Spells (402, 404, 602)
	if actionType == SystemData.UserAction.TYPE_SPELL then
		if actionId == FE.SPELL_EVASION then
			local sub = {
				{ str = W("Evasion 3Dドーム表示 ON/OFF"), flags = 0, returnCode = "artemis_fe_evasion_toggle", param = param, pressed = (S.evasionEnabled == true) },
				{ str = W("終了2秒前の点滅予告 ON/OFF"),   flags = 0, returnCode = "artemis_fe_evasion_blink",  param = param, pressed = (S.evasionBlinkWarn == true) },
				{ str = W("色: 星雲パープル"),             flags = 0, returnCode = "artemis_fe_evtheme_COSMIC", param = param, pressed = (S.evasionTheme == "COSMIC") },
				{ str = W("色: 蒼星シアン"),               flags = 0, returnCode = "artemis_fe_evtheme_ARCANE", param = param, pressed = (S.evasionTheme == "ARCANE") },
				{ str = W("色: 金剛ゴールド"),             flags = 0, returnCode = "artemis_fe_evtheme_GOLD",   param = param, pressed = (S.evasionTheme == "GOLD") },
				{ str = W("色: 翠風エメラルド"),           flags = 0, returnCode = "artemis_fe_evtheme_EMERALD",param = param, pressed = (S.evasionTheme == "EMERALD") },
				{ str = W("色: 紅蓮クリムゾン"),           flags = 0, returnCode = "artemis_fe_evtheme_CRIMSON",param = param, pressed = (S.evasionTheme == "CRIMSON") },
				{ str = W("▶ 今すぐドームを試写再生"),     flags = 0, returnCode = "artemis_fe_preview_evasion",param = param, pressed = false },
				{ str = W("エフェクト詳細設定を開く..."),   flags = 0, returnCode = "artemis_fe_open_studio_2",  param = param, pressed = false },
			}
			ContextMenu.CreateLuaContextMenuItemWithString(W("★ Evasion フィールドエフェクト設定"), 0, 0, param, false, sub)
			return true
		elseif actionId == FE.SPELL_CONFIDENCE or actionId == FE.SPELL_COUNTER or actionId == FE.SPELL_ATTUNE then
			local sub = {
				{ str = W("防御バフのシールド可視化 ON/OFF"), flags = 0, returnCode = "artemis_fe_subshield_toggle", param = param, pressed = (S.subShieldEnabled == true) },
				{ str = W("エフェクト詳細設定を開く..."),     flags = 0, returnCode = "artemis_fe_open_studio_2",    param = param, pressed = false },
			}
			ContextMenu.CreateLuaContextMenuItemWithString(W("★ 防御シールドエフェクト設定"), 0, 0, param, false, sub)
			return true
		elseif FE.AOE_SPELLS[actionId] then
			local sub = {
				{ str = W("範囲呪文エフェクト ON/OFF"),       flags = 0, returnCode = "artemis_fe_aoe_toggle",    param = param, pressed = (S.aoeSpellEnabled == true) },
				{ str = W("負荷: 標準フル (2層スプライト)"),  flags = 0, returnCode = "artemis_fe_perf_FULL",     param = param, pressed = (S.perfMode == "FULL") },
				{ str = W("負荷: 省負荷ライト (1層・10FPS)"), flags = 0, returnCode = "artemis_fe_perf_LIGHT",    param = param, pressed = (S.perfMode == "LIGHT") },
				{ str = W("負荷: 超軽量リングのみ"),          flags = 0, returnCode = "artemis_fe_perf_RING",     param = param, pressed = (S.perfMode == "RING") },
				{ str = W("▶ 範囲エフェクトを試写再生"),      flags = 0, returnCode = "artemis_fe_preview_eq",    param = param, pressed = false },
				{ str = W("エフェクト詳細設定を開く..."),     flags = 0, returnCode = "artemis_fe_open_studio_4", param = param, pressed = false },
			}
			ContextMenu.CreateLuaContextMenuItemWithString(W("★ 範囲エフェクト・負荷設定"), 0, 0, param, false, sub)
			return true
		end
	end

	-- 3. Weapon Abilities (Primary / Secondary SPM slots)
	if actionType == SystemData.UserAction.TYPE_WEAPON_ABILITY then
		local sub = {
			{ str = W("SPM 待機中(Armed)の足元リング ON/OFF"), flags = 0, returnCode = "artemis_fe_spm_armed",     param = param, pressed = (S.spmArmedEnabled == true) },
			{ str = W("WWA 回転斬撃エフェクト ON/OFF"),        flags = 0, returnCode = "artemis_fe_wwa_toggle",    param = param, pressed = (S.wwaEnabled == true) },
			{ str = W("単体SPM ヒット閃光エフェクト ON/OFF"),  flags = 0, returnCode = "artemis_fe_spm_impact",    param = param, pressed = (S.spmImpactEnabled == true) },
			{ str = W("▶ SPMヒット閃光を試写再生"),            flags = 0, returnCode = "artemis_fe_preview_spm",   param = param, pressed = false },
			{ str = W("エフェクト詳細設定を開く..."),          flags = 0, returnCode = "artemis_fe_open_studio_3", param = param, pressed = false },
		}
		ContextMenu.CreateLuaContextMenuItemWithString(W("★ SPM フィールドエフェクト設定"), 0, 0, param, false, sub)
		return true
	end

	return false
end

function FE.HandleContextMenuReturnCode(returnCode, param)
	if type(returnCode) ~= "string" or not string.find(returnCode, "^artemis_fe_") then
		return false
	end
	local S = FE.Settings
	if returnCode == "artemis_fe_toggle_master" then
		FE.ToggleEnabled()
	elseif returnCode == "artemis_fe_toggle_calib" then
		S.calibGridEnabled = not S.calibGridEnabled
	elseif string.find(returnCode, "^artemis_fe_open_studio_") then
		local tab = tonumber(string.sub(returnCode, 24)) or 1
		FE.OpenStudio(tab)
	elseif returnCode == "artemis_fe_evasion_toggle" then
		S.evasionEnabled = not S.evasionEnabled
	elseif returnCode == "artemis_fe_evasion_blink" then
		S.evasionBlinkWarn = not S.evasionBlinkWarn
	elseif string.find(returnCode, "^artemis_fe_evtheme_") then
		local th = string.sub(returnCode, 20)
		if FE.DOME_THEMES[th] then
			S.evasionTheme = th
			FE.TriggerShield("EVASION", 3.5, true)
		end
	elseif returnCode == "artemis_fe_preview_evasion" then
		FE.TriggerShield("EVASION", 4.5, true)
	elseif returnCode == "artemis_fe_subshield_toggle" then
		S.subShieldEnabled   = not S.subShieldEnabled
		S.confidenceEnabled  = S.subShieldEnabled
		S.counterEnabled     = S.subShieldEnabled
		S.attuneEnabled      = S.subShieldEnabled
		S.feintShieldEnabled = S.subShieldEnabled
		if S.subShieldEnabled then S.enabled = true end
	elseif returnCode == "artemis_fe_aoe_toggle" then
		S.aoeSpellEnabled   = not S.aoeSpellEnabled
		S.earthquakeEnabled = S.aoeSpellEnabled
		if S.aoeSpellEnabled then S.enabled = true end
	elseif string.find(returnCode, "^artemis_fe_perf_") then
		local pm = string.sub(returnCode, 17)
		if pm == "FULL" or pm == "LIGHT" or pm == "RING" then
			S.perfMode = pm
		end
	elseif returnCode == "artemis_fe_preview_eq" then
		FE.TriggerAoE(6, "PHYSICAL", "EARTHQUAKE (6マス)", true, true)
	elseif returnCode == "artemis_fe_spm_armed" then
		S.spmArmedEnabled = not S.spmArmedEnabled
		if S.spmArmedEnabled then S.enabled = true end
	elseif returnCode == "artemis_fe_wwa_toggle" then
		S.wwaEnabled = not S.wwaEnabled
		if S.wwaEnabled then S.enabled = true end
	elseif returnCode == "artemis_fe_spm_impact" then
		S.spmImpactEnabled = not S.spmImpactEnabled
		if S.spmImpactEnabled then S.enabled = true end
	elseif returnCode == "artemis_fe_preview_spm" then
		FE.TriggerSPMImpact(7, 0, true)
	end
	FE.SaveSettings()
	FE.RefreshStudioUI()
	return true
end

----------------------------------------------------------------
-- 13. ActionsWindow Registration & Lifecycle Initialization
----------------------------------------------------------------
function FE.RegisterActions()
	if not ActionsWindow then return end
	ActionsWindow.ActionData = ActionsWindow.ActionData or {}
	local cmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 64

	local toggleDef = {
		type           = cmdType,
		inActionWindow = true,
		iconId         = FE.ICON_ACTION_TOGGLE,
		nameString     = W("フィールドエフェクト ON/OFF"),
		detailString   = W("キャラクターのフィールドエフェクト（Evasionドーム・SPM待機/発動閃光・WWA・アースクエイク・AFK/ベンダー検索可能オーラ）を一括ON/OFFします。"),
		callback       = L"script Artemis.FieldEffect.ToggleEnabled()",
	}
	local configDef = {
		type           = cmdType,
		inActionWindow = true,
		iconId         = FE.ICON_ACTION_CONFIG,
		nameString     = W("視点・エフェクト統合スタジオ"),
		detailString   = W("視点・カメラズーム基準グリッド、頭上バー位置、Evasionシールド、SPM演出、アースクエイク、AFK/ベンダー検索オーラを一括設定・試写します。"),
		callback       = L"script Artemis.FieldEffect.ToggleConfigWindow()",
	}

	ActionsWindow.ActionData[FE.ACTION_ID_TOGGLE] = toggleDef
	ActionsWindow.ActionData[FE.ACTION_ID_CONFIG] = configDef
	-- BUG-401: Legacy aliases 6049/6050 use separate tables with inActionWindow=false to prevent list duplicates
	ActionsWindow.ActionData[FE.LEGACY_ID_TOGGLE] = {
		type           = toggleDef.type,
		inActionWindow = false,
		iconId         = toggleDef.iconId,
		nameString     = toggleDef.nameString,
		detailString   = toggleDef.detailString,
		callback       = toggleDef.callback,
	}
	ActionsWindow.ActionData[FE.LEGACY_ID_CONFIG] = {
		type           = configDef.type,
		inActionWindow = false,
		iconId         = configDef.iconId,
		nameString     = configDef.nameString,
		detailString   = configDef.detailString,
		callback       = configDef.callback,
	}

	if ActionsWindow.Groups then
		local function ensureInGroup(grpIdx, actId)
			local grp = ActionsWindow.Groups[grpIdx]
			if grp and type(grp.index) == "table" then
				for _, id in ipairs(grp.index) do
					if id == actId then return end
				end
				table.insert(grp.index, actId)
			end
		end
		ensureInGroup(1, FE.ACTION_ID_TOGGLE)
		ensureInGroup(1, FE.ACTION_ID_CONFIG)
		ensureInGroup(15, FE.ACTION_ID_TOGGLE)
		ensureInGroup(15, FE.ACTION_ID_CONFIG)
	end
end

-- BUG-401: Alias for ActionsWindow.ApplyArtemisActionEnhancements() re-registration hook
FE.RegisterActionData = FE.RegisterActions

function FE.InstallGlobalHooks()
	if FE._HooksInstalled then return end
	FE._HooksInstalled = true

	-- 1. Hook Interface.OnSpecialMoveUsedSuccessfully (fired by CharacterAbilities.ResetWeaponAbility)
	if Interface then
		local origSpmSuccess = Interface.OnSpecialMoveUsedSuccessfully
		Interface.OnSpecialMoveUsedSuccessfully = function(abilityId, ...)
			if origSpmSuccess then
				pcall(origSpmSuccess, abilityId, ...)
			end
			pcall(FE.OnSpecialMoveUsed, abilityId)
		end
	end

	-- 2. Hook DamageWindow.Init to track last damaged target & spell impact confirmation
	-- BUG-176: UOSA stores active damage payload in global `Damage` (NOT WindowData.Damage)!
	if DamageWindow and DamageWindow.Init then
		local origDmgInit = DamageWindow.Init
		DamageWindow.Init = function(...)
			local dmg   = _G.Damage or (WindowData and WindowData.Damage)
			local mobId = dmg and dmg.mobileId
			local amt   = dmg and dmg.damageNumber
			origDmgInit(...)
			if mobId then
				pcall(FE.OnDamageNumberInit, mobId, amt)
			end
		end
	end

	-- 3. Hook OverheadText.OnPlayerSpellRequest for Evasion / Confidence / Counter / Attune / Earthquake / Wither
	if OverheadText and OverheadText.OnPlayerSpellRequest then
		local origSpellReq = OverheadText.OnPlayerSpellRequest
		OverheadText.OnPlayerSpellRequest = function(spellId, ...)
			origSpellReq(spellId, ...)
			pcall(FE.OnPlayerSpellRequest, spellId)
		end
	end

	-- 4. Hook UserActionUseSkill for Detecting Hidden (Skill ID 14) skill-window / macro triggers
	if type(UserActionUseSkill) == "function" and not FE._OrigUserActionUseSkill then
		FE._OrigUserActionUseSkill = UserActionUseSkill
		UserActionUseSkill = function(skillId, ...)
			local res = FE._OrigUserActionUseSkill(skillId, ...)
			pcall(FE.OnSkillUsed, skillId, nil)
			return res
		end
	end

	-- 5. Hook HandleSingleLeftClkTarget for Detecting Hidden UI/self/cancel target detection (BUG-012)
	if type(HandleSingleLeftClkTarget) == "function" and not FE._OrigHandleSingleLeftClkTarget then
		FE._OrigHandleSingleLeftClkTarget = HandleSingleLeftClkTarget
		HandleSingleLeftClkTarget = function(objId, ...)
			pcall(FE.OnDHSingleLeftClkTarget, objId)
			return FE._OrigHandleSingleLeftClkTarget(objId, ...)
		end
	end

	-- 6. Hook OverheadText Cast Started / Ended / Fizzled / TextArrived (BUG-153 / BUG-161 / BUG-184)
	if OverheadText and OverheadText.RegisterHook then
		OverheadText.RegisterHook("OnCastStarted", "FieldEffect_MageryCast", function(mobileId, spellId, spellName, dur, group)
			pcall(FE.OnMageryCastStarted, mobileId, spellId, spellName, dur, group)
		end)
		OverheadText.RegisterHook("OnCastEnded", "FieldEffect_MageryCast", function(mobileId, spellId, reason, group)
			pcall(FE.OnMageryCastEnded, mobileId, spellId, reason, group)
		end)
		OverheadText.RegisterHook("OnTextArrived", "FieldEffect_EvasionParry", function(tid, sourceId, wtext)
			pcall(FE.OnOverheadTextArrived, tid, sourceId, wtext)
		end)
	end
	if OverheadText and OverheadText.FizzleCastBar and not FE._OrigFizzleCastBar then
		FE._OrigFizzleCastBar = OverheadText.FizzleCastBar
		OverheadText.FizzleCastBar = function(mobileId, ...)
			pcall(FE.OnMageryCastFizzled, mobileId)
			return FE._OrigFizzleCastBar(mobileId, ...)
		end
	end

	-- 7. Hook BuffDebuff Listener for Bard Mastery Character Aura (BUG-192: event-driven, zero per-frame scan)
	if BuffDebuff and BuffDebuff.RegisterListener then
		BuffDebuff.RegisterListener("FieldEffect_BardMastery", function()
			pcall(FE.RefreshBardMasteryState)
		end)
	end
end

function FE.Initialize()
	if FE.State.initialized then return end
	FE.State.initialized = true

	FE.LoadSettings()
	FE.ClearDetectHiddenMarks(true)
	if FE.HideAllDetectHiddenChestSpotlights then
		FE.HideAllDetectHiddenChestSpotlights()
	end
	FE.HideAllMageryCastCircles()
	FE.RegisterActions()
	FE.EnsureOverlaysAllocated()
	FE.InstallGlobalHooks()
	pcall(FE.RefreshBardMasteryState)

	-- Dedicated invisible event listener for DH L_BUTTON_UP_PROCESSED & TEXT_ARRIVED (never conflicts with Root)
	local dhEvtWin = FE.DH_EVENT_WIN
	if dhEvtWin then
		if not DoesWindowNameExist(dhEvtWin) then
			pcall(CreateWindowFromTemplate, dhEvtWin, "ArtemisFieldOverlayHostTemplate", "Root")
		end
		if DoesWindowNameExist(dhEvtWin) then
			WindowSetDimensions(dhEvtWin, 1, 1)
			WindowSetShowing(dhEvtWin, false)
			if SystemData and SystemData.Events then
				if SystemData.Events.L_BUTTON_UP_PROCESSED then
					pcall(WindowRegisterEventHandler, dhEvtWin, SystemData.Events.L_BUTTON_UP_PROCESSED, "CharEffect.OnDHLButtonUp")
				end
				-- BUG-263: Removed invalid SystemData.Events.ESCAPE_KEY (non-existent in UOSA); cancel suppression uses Layer 2 waitingConfirm mana gate + Layer 3 text rollback.
				if SystemData.Events.TEXT_ARRIVED then
					pcall(WindowRegisterEventHandler, dhEvtWin, SystemData.Events.TEXT_ARRIVED, "CharEffect.OnDHTextArrived")
				end
			end
		end
	end

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("FieldEffectFast", "fast", FE.OnFastTick)
	end
end

function FE.Shutdown()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("FieldEffectFast")
	end
	if BuffDebuff and BuffDebuff.UnregisterListener then
		pcall(BuffDebuff.UnregisterListener, "FieldEffect_BardMastery")
	end
	pcall(FE.HideBardMasteryAura)
	FE.ReleaseRegisteredMountObject()
	if FE.State.zoomProbeAttachedId ~= 0 and DoesWindowNameExist(FE.ZOOM_PROBE_WIN) then
		pcall(DetachWindowFromWorldObject, FE.State.zoomProbeAttachedId, FE.ZOOM_PROBE_WIN)
		FE.State.zoomProbeAttachedId = 0
	end
	if FE.State.targetProbeAttachedId ~= 0 and DoesWindowNameExist(FE.TARGET_PROBE_WIN) then
		pcall(DetachWindowFromWorldObject, FE.State.targetProbeAttachedId, FE.TARGET_PROBE_WIN)
		FE.State.targetProbeAttachedId = 0
	end
	FE.ClearDetectHiddenMarks(true)
	if FE.HideAllDetectHiddenChestSpotlights then
		FE.HideAllDetectHiddenChestSpotlights()
	end
	FE.HideAllMageryCastCircles()
	FE.HideAllZoltraakEffects()
	if FE.DH_EVENT_WIN and DoesWindowNameExist(FE.DH_EVENT_WIN) then
		if SystemData and SystemData.Events then
			if SystemData.Events.L_BUTTON_UP_PROCESSED then
				pcall(WindowUnregisterEventHandler, FE.DH_EVENT_WIN, SystemData.Events.L_BUTTON_UP_PROCESSED)
			end
			if SystemData.Events.TEXT_ARRIVED then
				pcall(WindowUnregisterEventHandler, FE.DH_EVENT_WIN, SystemData.Events.TEXT_ARRIVED)
			end
		end
		pcall(DestroyWindow, FE.DH_EVENT_WIN)
	end
end
