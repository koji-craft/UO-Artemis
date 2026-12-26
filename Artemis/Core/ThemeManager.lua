----------------------------------------------------------------
-- Artemis Global Theme & Gump Palette Engine
-- File: Core/ThemeManager.lua
--
-- Centralizes all gump background, border, header, slot, button,
-- and accent colors across Artemis UI modules and native bridges
-- (Chat, Paperdoll, Containers/Backpack, Hotbars, Skills, etc.).
--
-- Zero runtime FPS cost: colors are applied solely via C++ vertex
-- tinting (WindowSetTintColor / WindowSetAlpha) on startup and
-- at the exact moment a user clicks a theme setting.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.Theme = Artemis.Theme or {}

local TM = Artemis.Theme

TM.SAVE_KEY_PRESET = "ArtemisTheme_PresetId"
TM.SAVE_KEY_ALPHA  = "ArtemisTheme_BgOpacity"
TM.SAVE_KEY_GLOW   = "ArtemisTheme_SlotGlow"
TM.SAVE_KEY_BORDER = "ArtemisTheme_BorderTone"

TM.PresetOrder = { "blue", "obsidian", "beige", "umber", "crimson", "jade", "amethyst" }

TM.Presets = {
	blue = {
		id                 = "blue",
		shortLabel         = "ブルー",
		name               = "ブルー（アルテミス標準）",
		desc               = "視認性に優れたディープネイビー＆シアンの標準ストライプカラー",
		StripeColor        = { r = 0,   g = 0,   b = 0   },
		StripeAlpha        = 0.46,
		WindowBG           = { r = 17,  g = 23,  b = 35  },
		ChromeBG           = { r = 19,  g = 26,  b = 39  },
		HeaderBG           = { r = 22,  g = 31,  b = 46  },
		InputBG            = { r = 9,   g = 13,  b = 20  },
		WindowBorder       = { r = 54,  g = 72,  b = 98  },
		HeaderLine         = { r = 46,  g = 64,  b = 90  },
		WindowAccent       = { r = 56,  g = 189, b = 248 },
		CardBG             = { r = 24,  g = 33,  b = 48  },
		CardBorder         = { r = 44,  g = 58,  b = 82  },
		Divider            = { r = 52,  g = 72,  b = 102 },
		RowOddBG           = { r = 26,  g = 37,  b = 54  },
		RowEvenBG          = { r = 17,  g = 24,  b = 36  },
		BtnNormalBG        = { r = 28,  g = 40,  b = 58  },
		BtnNormalBorder    = { r = 60,  g = 82,  b = 112 },
		BtnHoverBG         = { r = 44,  g = 68,  b = 104 },
		BtnHoverBorder     = { r = 92,  g = 198, b = 255 },
		BtnPrimaryBG       = { r = 24,  g = 102, b = 156 },
		BtnPrimaryBorder   = { r = 64,  g = 192, b = 250 },
		SlotBG             = { r = 17,  g = 23,  b = 35  },
		SlotEmptyBG        = { r = 12,  g = 17,  b = 27  },
		SlotEmptyBorder    = { r = 34,  g = 46,  b = 64  },
		SlotOccupiedBG     = { r = 28,  g = 40,  b = 60  },
		SlotOccupiedBorder = { r = 86,  g = 122, b = 172 },
		SlotHoverBG        = { r = 48,  g = 72,  b = 108 },
		SlotHoverBorder    = { r = 120, g = 232, b = 255 },
		SlotSpotlight      = { r = 187, g = 203, b = 227 },
		HotbarSlotBorder   = { r = 126, g = 148, b = 176 },
		HotbarHandleBG     = { r = 19,  g = 27,  b = 42  },
		HotbarHandleBorder = { r = 58,  g = 90,  b = 136 },
		TextAccent         = { r = 56,  g = 189, b = 248 },
		TextSecondary      = { r = 156, g = 172, b = 194 },
	},

	obsidian = {
		id                 = "obsidian",
		shortLabel         = "ブラック",
		name               = "ブラック（オブシディアン）",
		desc               = "青みを完全に抜いた純ダークグレー＆シルバー。装備やアイテム本来の色が最も映える無彩色テーマ",
		StripeColor        = { r = 0,   g = 0,   b = 0   },
		StripeAlpha        = 0.46,
		WindowBG           = { r = 16,  g = 17,  b = 20  },
		ChromeBG           = { r = 19,  g = 21,  b = 24  },
		HeaderBG           = { r = 26,  g = 28,  b = 33  },
		InputBG            = { r = 8,   g = 9,   b = 11  },
		WindowBorder       = { r = 68,  g = 72,  b = 80  },
		HeaderLine         = { r = 56,  g = 60,  b = 68  },
		WindowAccent       = { r = 208, g = 218, b = 232 },
		CardBG             = { r = 24,  g = 26,  b = 30  },
		CardBorder         = { r = 52,  g = 56,  b = 64  },
		Divider            = { r = 62,  g = 66,  b = 74  },
		RowOddBG           = { r = 30,  g = 33,  b = 38  },
		RowEvenBG          = { r = 19,  g = 21,  b = 24  },
		BtnNormalBG        = { r = 33,  g = 35,  b = 41  },
		BtnNormalBorder    = { r = 74,  g = 78,  b = 88  },
		BtnHoverBG         = { r = 54,  g = 58,  b = 68  },
		BtnHoverBorder     = { r = 215, g = 224, b = 236 },
		BtnPrimaryBG       = { r = 66,  g = 72,  b = 86  },
		BtnPrimaryBorder   = { r = 212, g = 222, b = 236 },
		SlotBG             = { r = 17,  g = 18,  b = 21  },
		SlotEmptyBG        = { r = 12,  g = 13,  b = 16  },
		SlotEmptyBorder    = { r = 42,  g = 45,  b = 50  },
		SlotOccupiedBG     = { r = 30,  g = 33,  b = 39  },
		SlotOccupiedBorder = { r = 104, g = 110, b = 122 },
		SlotHoverBG        = { r = 56,  g = 60,  b = 72  },
		SlotHoverBorder    = { r = 230, g = 236, b = 245 },
		SlotSpotlight      = { r = 186, g = 190, b = 196 },
		HotbarSlotBorder   = { r = 134, g = 140, b = 150 },
		HotbarHandleBG     = { r = 21,  g = 23,  b = 27  },
		HotbarHandleBorder = { r = 84,  g = 90,  b = 100 },
		TextAccent         = { r = 216, g = 226, b = 240 },
		TextSecondary      = { r = 176, g = 182, b = 192 },
	},

	beige = {
		id                 = "beige",
		isLight            = true,
		shortLabel         = "ベージュ",
		name               = "ベージュ（ルーンブック羊皮紙）",
		desc               = "ルーンブックの見開きページと同じ温かみのある平滑な羊皮紙カラー＆濃茶セピア文字のクラシックテーマ",
		StripeColor        = { r = 120, g = 84,  b = 36  },
		StripeAlpha        = 0.00,
		WindowBG           = { r = 236, g = 225, b = 200 },
		ChatBG             = { r = 28,  g = 21,  b = 14  },
		ChromeBG           = { r = 228, g = 214, b = 184 },
		HeaderBG           = { r = 216, g = 197, b = 160 },
		InputBG            = { r = 248, g = 240, b = 222 },
		GaugeBG            = { r = 46,  g = 34,  b = 20  },
		TooltipBG          = { r = 38,  g = 28,  b = 18  },
		WindowBorder       = { r = 146, g = 104, b = 48  },
		HeaderLine         = { r = 158, g = 116, b = 60  },
		WindowAccent       = { r = 168, g = 98,  b = 18  },
		CardBG             = { r = 244, g = 235, b = 214 },
		CardBorder         = { r = 172, g = 132, b = 76  },
		Divider            = { r = 168, g = 128, b = 72  },
		RowOddBG           = { r = 248, g = 239, b = 220 },
		RowEvenBG          = { r = 232, g = 219, b = 191 },
		BtnNormalBG        = { r = 242, g = 229, b = 200 },
		BtnNormalBorder    = { r = 158, g = 114, b = 56  },
		BtnHoverBG         = { r = 238, g = 202, b = 118 },
		BtnHoverBorder     = { r = 166, g = 98,  b = 18  },
		BtnPrimaryBG       = { r = 222, g = 174, b = 76  },
		BtnPrimaryBorder   = { r = 148, g = 88,  b = 14  },
		BtnSuccessBG       = { r = 192, g = 224, b = 186 },
		BtnSuccessBorder   = { r = 58,  g = 126, b = 56  },
		BtnWarningBG       = { r = 238, g = 204, b = 122 },
		BtnWarningBorder   = { r = 162, g = 98,  b = 16  },
		BtnDangerBG        = { r = 148, g = 38,  b = 42  },
		BtnDangerBorder    = { r = 104, g = 20,  b = 24  },
		SlotBG             = { r = 220, g = 205, b = 176 },
		SlotEmptyBG        = { r = 214, g = 198, b = 168 },
		SlotEmptyBorder    = { r = 168, g = 132, b = 82  },
		SlotOccupiedBG     = { r = 242, g = 231, b = 204 },
		SlotOccupiedBorder = { r = 148, g = 104, b = 46  },
		SlotHoverBG        = { r = 240, g = 206, b = 126 },
		SlotHoverBorder    = { r = 172, g = 102, b = 16  },
		SlotSpotlight      = { r = 255, g = 246, b = 224 },
		HotbarSlotBorder   = { r = 152, g = 110, b = 54  },
		HotbarHandleBG     = { r = 216, g = 197, b = 160 },
		HotbarHandleBorder = { r = 146, g = 104, b = 48  },
		TextPrimary        = { r = 38,  g = 18,  b = 4   },
		TextAccent         = { r = 136, g = 64,  b = 6   },
		TextSecondary      = { r = 92,  g = 58,  b = 22  },
	},

	umber = {
		id                 = "umber",
		shortLabel         = "ブラウン",
		name               = "ブラウン（ミスティココア・アッシュ）",
		desc               = "ごく淡く温かみを添えたココアアッシュグレー＆ペールシャンパン枠の控えめストライプテーマ",
		StripeColor        = { r = 0,   g = 0,   b = 0   },
		StripeAlpha        = 0.42,
		WindowBG           = { r = 48,  g = 45,  b = 43  },
		ChromeBG           = { r = 53,  g = 50,  b = 47  },
		HeaderBG           = { r = 61,  g = 57,  b = 54  },
		InputBG            = { r = 26,  g = 25,  b = 23  },
		WindowBorder       = { r = 114, g = 108, b = 102 },
		HeaderLine         = { r = 96,  g = 91,  b = 86  },
		WindowAccent       = { r = 218, g = 210, b = 198 },
		CardBG             = { r = 57,  g = 54,  b = 51  },
		CardBorder         = { r = 92,  g = 87,  b = 82  },
		Divider            = { r = 102, g = 97,  b = 91  },
		RowOddBG           = { r = 62,  g = 59,  b = 56  },
		RowEvenBG          = { r = 49,  g = 46,  b = 44  },
		BtnNormalBG        = { r = 46,  g = 43,  b = 41  },
		BtnNormalBorder    = { r = 116, g = 110, b = 104 },
		BtnHoverBG         = { r = 76,  g = 72,  b = 68  },
		BtnHoverBorder     = { r = 224, g = 216, b = 204 },
		BtnPrimaryBG       = { r = 92,  g = 85,  b = 78  },
		BtnPrimaryBorder   = { r = 216, g = 207, b = 196 },
		SlotBG             = { r = 41,  g = 39,  b = 36  },
		SlotEmptyBG        = { r = 31,  g = 30,  b = 28  },
		SlotEmptyBorder    = { r = 78,  g = 74,  b = 70  },
		SlotOccupiedBG     = { r = 58,  g = 55,  b = 52  },
		SlotOccupiedBorder = { r = 138, g = 131, b = 123 },
		SlotHoverBG        = { r = 78,  g = 74,  b = 70  },
		SlotHoverBorder    = { r = 230, g = 222, b = 210 },
		SlotSpotlight      = { r = 208, g = 205, b = 201 },
		HotbarSlotBorder   = { r = 152, g = 146, b = 139 },
		HotbarHandleBG     = { r = 52,  g = 49,  b = 46  },
		HotbarHandleBorder = { r = 122, g = 116, b = 109 },
		TextAccent         = { r = 222, g = 214, b = 202 },
		TextSecondary      = { r = 204, g = 200, b = 195 },
	},

	crimson = {
		id                 = "crimson",
		isLight            = true,
		shortLabel         = "レッド",
		name               = "レッド（アンティークローズ・薄茜）",
		desc               = "パステル感を抑えた落ち着きのある薄茜・アンティークローズ背景＆微細ストライプのライトテーマ",
		StripeColor        = { r = 68,  g = 16,  b = 18  },
		StripeAlpha        = 0.14,
		WindowBG           = { r = 206, g = 170, b = 168 },
		ChatBG             = { r = 30,  g = 14,  b = 16  },
		ChromeBG           = { r = 198, g = 161, b = 159 },
		HeaderBG           = { r = 188, g = 150, b = 148 },
		InputBG            = { r = 248, g = 240, b = 239 },
		GaugeBG            = { r = 48,  g = 22,  b = 24  },
		TooltipBG          = { r = 42,  g = 18,  b = 20  },
		WindowBorder       = { r = 138, g = 72,  b = 74  },
		HeaderLine         = { r = 148, g = 82,  b = 84  },
		WindowAccent       = { r = 156, g = 34,  b = 42  },
		CardBG             = { r = 216, g = 184, b = 182 },
		CardBorder         = { r = 152, g = 88,  b = 90  },
		Divider            = { r = 148, g = 84,  b = 86  },
		RowOddBG           = { r = 220, g = 190, b = 188 },
		RowEvenBG          = { r = 204, g = 168, b = 166 },
		BtnNormalBG        = { r = 212, g = 178, b = 176 },
		BtnNormalBorder    = { r = 142, g = 76,  b = 78  },
		BtnHoverBG         = { r = 200, g = 142, b = 142 },
		BtnHoverBorder     = { r = 148, g = 38,  b = 44  },
		BtnPrimaryBG       = { r = 184, g = 122, b = 122 },
		BtnPrimaryBorder   = { r = 136, g = 44,  b = 48  },
		BtnSuccessBG       = { r = 168, g = 202, b = 174 },
		BtnSuccessBorder   = { r = 48,  g = 114, b = 60  },
		BtnWarningBG       = { r = 218, g = 186, b = 124 },
		BtnWarningBorder   = { r = 148, g = 88,  b = 18  },
		BtnDangerBG        = { r = 146, g = 34,  b = 40  },
		BtnDangerBorder    = { r = 104, g = 18,  b = 24  },
		SlotBG             = { r = 194, g = 156, b = 154 },
		SlotEmptyBG        = { r = 186, g = 148, b = 146 },
		SlotEmptyBorder    = { r = 148, g = 86,  b = 88  },
		SlotOccupiedBG     = { r = 216, g = 184, b = 182 },
		SlotOccupiedBorder = { r = 136, g = 68,  b = 70  },
		SlotHoverBG        = { r = 204, g = 146, b = 146 },
		SlotHoverBorder    = { r = 152, g = 38,  b = 44  },
		SlotSpotlight      = { r = 240, g = 218, b = 216 },
		HotbarSlotBorder   = { r = 142, g = 76,  b = 78  },
		HotbarHandleBG     = { r = 188, g = 150, b = 148 },
		HotbarHandleBorder = { r = 138, g = 72,  b = 74  },
		TextPrimary        = { r = 42,  g = 10,  b = 12  },
		TextAccent         = { r = 132, g = 22,  b = 30  },
		TextSecondary      = { r = 90,  g = 38,  b = 40  },
	},

	jade = {
		id                 = "jade",
		isLight            = true,
		shortLabel         = "グリーン",
		name               = "グリーン（セージリーフ・青磁若葉）",
		desc               = "パステル感を抑えた上品で明るいセージグリーン背景＆微細ストライプのライトテーマ",
		StripeColor        = { r = 16,  g = 52,  b = 24  },
		StripeAlpha        = 0.14,
		WindowBG           = { r = 172, g = 199, b = 178 },
		ChatBG             = { r = 14,  g = 26,  b = 18  },
		ChromeBG           = { r = 163, g = 191, b = 169 },
		HeaderBG           = { r = 154, g = 184, b = 161 },
		InputBG            = { r = 238, g = 247, b = 240 },
		GaugeBG            = { r = 20,  g = 40,  b = 26  },
		TooltipBG          = { r = 18,  g = 34,  b = 22  },
		WindowBorder       = { r = 64,  g = 118, b = 78  },
		HeaderLine         = { r = 74,  g = 128, b = 88  },
		WindowAccent       = { r = 24,  g = 118, b = 56  },
		CardBG             = { r = 186, g = 210, b = 191 },
		CardBorder         = { r = 82,  g = 136, b = 96  },
		Divider            = { r = 78,  g = 132, b = 92  },
		RowOddBG           = { r = 192, g = 215, b = 197 },
		RowEvenBG          = { r = 170, g = 197, b = 176 },
		BtnNormalBG        = { r = 182, g = 207, b = 187 },
		BtnNormalBorder    = { r = 68,  g = 124, b = 82  },
		BtnHoverBG         = { r = 142, g = 194, b = 154 },
		BtnHoverBorder     = { r = 28,  g = 114, b = 56  },
		BtnPrimaryBG       = { r = 126, g = 178, b = 138 },
		BtnPrimaryBorder   = { r = 34,  g = 106, b = 56  },
		BtnSuccessBG       = { r = 146, g = 196, b = 158 },
		BtnSuccessBorder   = { r = 30,  g = 112, b = 56  },
		BtnWarningBG       = { r = 216, g = 190, b = 124 },
		BtnWarningBorder   = { r = 146, g = 90,  b = 16  },
		BtnDangerBG        = { r = 144, g = 36,  b = 42  },
		BtnDangerBorder    = { r = 102, g = 20,  b = 26  },
		SlotBG             = { r = 158, g = 188, b = 165 },
		SlotEmptyBG        = { r = 150, g = 181, b = 158 },
		SlotEmptyBorder    = { r = 78,  g = 130, b = 90  },
		SlotOccupiedBG     = { r = 186, g = 210, b = 191 },
		SlotOccupiedBorder = { r = 60,  g = 114, b = 74  },
		SlotHoverBG        = { r = 146, g = 196, b = 158 },
		SlotHoverBorder    = { r = 26,  g = 118, b = 58  },
		SlotSpotlight      = { r = 218, g = 238, b = 222 },
		HotbarSlotBorder   = { r = 66,  g = 122, b = 82  },
		HotbarHandleBG     = { r = 154, g = 184, b = 161 },
		HotbarHandleBorder = { r = 64,  g = 118, b = 78  },
		TextPrimary        = { r = 14,  g = 36,  b = 18  },
		TextAccent         = { r = 12,  g = 88,  b = 38  },
		TextSecondary      = { r = 38,  g = 74,  b = 46  },
	},

	amethyst = {
		id                 = "amethyst",
		isLight            = true,
		shortLabel         = "パープル",
		name               = "パープル（スモーキーライラック・藤紫）",
		desc               = "パステル感を抑えた落ち着きのある薄藤紫・ライラック背景＆微細ストライプのライトテーマ",
		StripeColor        = { r = 34,  g = 16,  b = 66  },
		StripeAlpha        = 0.14,
		WindowBG           = { r = 188, g = 178, b = 208 },
		ChatBG             = { r = 20,  g = 14,  b = 30  },
		ChromeBG           = { r = 179, g = 169, b = 201 },
		HeaderBG           = { r = 170, g = 159, b = 193 },
		InputBG            = { r = 242, g = 239, b = 250 },
		GaugeBG            = { r = 32,  g = 22,  b = 48  },
		TooltipBG          = { r = 26,  g = 18,  b = 40  },
		WindowBorder       = { r = 104, g = 84,  b = 146 },
		HeaderLine         = { r = 114, g = 94,  b = 156 },
		WindowAccent       = { r = 98,  g = 46,  b = 166 },
		CardBG             = { r = 199, g = 191, b = 217 },
		CardBorder         = { r = 120, g = 100, b = 160 },
		Divider            = { r = 116, g = 96,  b = 156 },
		RowOddBG           = { r = 205, g = 197, b = 222 },
		RowEvenBG          = { r = 186, g = 176, b = 206 },
		BtnNormalBG        = { r = 195, g = 186, b = 214 },
		BtnNormalBorder    = { r = 108, g = 88,  b = 150 },
		BtnHoverBG         = { r = 172, g = 154, b = 206 },
		BtnHoverBorder     = { r = 94,  g = 52,  b = 158 },
		BtnPrimaryBG       = { r = 150, g = 132, b = 188 },
		BtnPrimaryBorder   = { r = 92,  g = 60,  b = 152 },
		BtnSuccessBG       = { r = 168, g = 202, b = 178 },
		BtnSuccessBorder   = { r = 46,  g = 114, b = 64  },
		BtnWarningBG       = { r = 216, g = 190, b = 126 },
		BtnWarningBorder   = { r = 148, g = 90,  b = 18  },
		BtnDangerBG        = { r = 144, g = 34,  b = 48  },
		BtnDangerBorder    = { r = 102, g = 18,  b = 30  },
		SlotBG             = { r = 174, g = 164, b = 196 },
		SlotEmptyBG        = { r = 166, g = 156, b = 190 },
		SlotEmptyBorder    = { r = 116, g = 96,  b = 156 },
		SlotOccupiedBG     = { r = 199, g = 191, b = 217 },
		SlotOccupiedBorder = { r = 100, g = 80,  b = 144 },
		SlotHoverBG        = { r = 176, g = 158, b = 208 },
		SlotHoverBorder    = { r = 98,  g = 52,  b = 162 },
		SlotSpotlight      = { r = 228, g = 222, b = 242 },
		HotbarSlotBorder   = { r = 108, g = 88,  b = 150 },
		HotbarHandleBG     = { r = 170, g = 159, b = 193 },
		HotbarHandleBorder = { r = 104, g = 84,  b = 146 },
		TextPrimary        = { r = 24,  g = 12,  b = 44  },
		TextAccent         = { r = 82,  g = 28,  b = 144 },
		TextSecondary      = { r = 64,  g = 44,  b = 96  },
	},
}

TM.CurrentPresetId = "blue"
TM.BgOpacity       = 0.92
TM.SlotGlow        = 0.95
TM.BorderTone      = 1.00
TM.Listeners       = TM.Listeners or {}

local function ClampByte(v)
	v = math.floor((tonumber(v) or 0) + 0.5)
	if v < 0 then return 0 end
	if v > 255 then return 255 end
	return v
end

local function ClampAlpha(a)
	a = tonumber(a) or 0.92
	if a < 0.0 then return 0.0 end
	if a > 1.0 then return 1.0 end
	return a
end

local function MakeCol(src, scaleRGB, alphaVal)
	local s = tonumber(scaleRGB) or 1.0
	return {
		r = ClampByte((src and src.r or 0) * s),
		g = ClampByte((src and src.g or 0) * s),
		b = ClampByte((src and src.b or 0) * s),
		a = ClampAlpha(alphaVal),
	}
end

function TM.RegisterListener(id, fn)
	if id and type(fn) == "function" then
		TM.Listeners[id] = fn
	end
end

function TM.GetPreset(presetId)
	return TM.Presets[presetId or TM.CurrentPresetId] or TM.Presets.blue
end

-- O(1) Surface & Border Remapper for Custom-Colored Cards / Rows / Wells:
-- Converts dark navy/slate custom backgrounds designed for the default Blue theme
-- into harmonious pastel inner surfaces on Light themes (Green/Red/Purple/Beige)
-- or matched neutral surfaces on Obsidian/Umber themes, preventing "black boxes inside pastel windows".
function TM.AdaptSurfaceColor(col, roleHint)
	if type(col) ~= "table" then
		return col
	end
	local a = (col.a ~= nil) and tonumber(col.a) or 0.94
	if a <= 0.05 then
		return col
	end

	local T = (Artemis.Config and Artemis.Config.Theme) or {}
	local r = tonumber(col.r) or 20
	local g = tonumber(col.g) or 25
	local b = tonumber(col.b) or 34
	local lum = 0.299 * r + 0.587 * g + 0.114 * b

	if T.IsLightTheme then
		local maxC = math.max(r, g, b)
		local minC = math.min(r, g, b)
		local chroma = maxC - minC
		local card = T.CardBG      or { r = 216, g = 225, b = 216 }
		local inp  = T.InputBG     or { r = 242, g = 247, b = 242 }
		local hdr  = T.HeaderBG    or card
		local odd  = T.RowOddBG    or card
		local btnN = T.BtnNormalBG or card

		-- For interactive buttons: preserve vivid saturated active/selected pill colors (with lum <= 94 for crisp white text),
		-- while converting unselected dark slate buttons into the active Pastel theme's light button surface.
		if roleHint == "button" then
			if chroma >= 55 then
				if lum > 94 then
					local scale = 92.0 / math.max(1.0, lum)
					return {
						r = ClampByte(r * scale),
						g = ClampByte(g * scale),
						b = ClampByte(b * scale),
						a = math.max(0.95, a),
					}
				end
				return col
			end
			if lum >= 115 then
				return col
			end
			if chroma >= 18 then
				if g >= r + 10 and g >= b - 12 then
					return {
						r = ClampByte(btnN.r * 0.40 + 184 * 0.60),
						g = ClampByte(btnN.g * 0.40 + 238 * 0.60),
						b = ClampByte(btnN.b * 0.40 + 196 * 0.60),
						a = math.max(0.94, a),
					}
				elseif r >= b + 14 and g >= b then
					return {
						r = ClampByte(btnN.r * 0.30 + 248 * 0.70),
						g = ClampByte(btnN.g * 0.30 + 224 * 0.70),
						b = ClampByte(btnN.b * 0.30 + 154 * 0.70),
						a = math.max(0.94, a),
					}
				end
			end
			return { r = btnN.r, g = btnN.g, b = btnN.b, a = math.max(0.92, a) }
		end

		-- Leave already-light surfaces (parchment, bright swatches, bright scrollbar thumbs) untouched
		if lum >= 115 then
			return col
		end

		-- Semantic tinted dark banners / row states / pill cards -> soft pastel tinted surfaces
		if chroma >= 18 then
			if g >= r + 10 and g >= b then
				-- Dark emerald / arrival / completed / best-unit green -> soft pastel mint-emerald card
				return {
					r = ClampByte(card.r * 0.40 + 184 * 0.60),
					g = ClampByte(card.g * 0.40 + 238 * 0.60),
					b = ClampByte(card.b * 0.40 + 196 * 0.60),
					a = math.max(0.92, a),
				}
			elseif r >= b + 14 and g >= b then
				-- Dark amber / brown / warning banner -> warm pastel honey-gold card
				return {
					r = ClampByte(card.r * 0.30 + 248 * 0.70),
					g = ClampByte(card.g * 0.30 + 224 * 0.70),
					b = ClampByte(card.b * 0.30 + 154 * 0.70),
					a = math.max(0.92, a),
				}
			elseif r > g + 18 and r > b + 14 then
				-- Dark crimson / alert / Felucca card -> soft pastel rose-blush card
				return {
					r = ClampByte(card.r * 0.30 + 246 * 0.70),
					g = ClampByte(card.g * 0.30 + 194 * 0.70),
					b = ClampByte(card.b * 0.30 + 200 * 0.70),
					a = math.max(0.92, a),
				}
			elseif b >= r + 52 and lum >= 28 then
				-- Selected / hovered blue-cyan row highlight or badge -> crisp pastel selection highlight
				local sh = T.SlotHoverBG or T.BtnHoverBG or T.BtnPrimaryBG or card
				return {
					r = ClampByte(sh.r * 0.84 + 255 * 0.16),
					g = ClampByte(sh.g * 0.84 + 255 * 0.16),
					b = ClampByte(sh.b * 0.84 + 255 * 0.16),
					a = math.max(0.94, a),
				}
			end
		end

		if roleHint == "header" then
			return { r = hdr.r, g = hdr.g, b = hdr.b, a = math.max(0.94, a) }
		elseif lum <= 17 then
			-- Deep recessed log box / focus well / track -> brightest clean pastel InputBG
			return { r = inp.r, g = inp.g, b = inp.b, a = math.max(0.94, a) }
		elseif lum <= 28 then
			-- Standard dark card / row background -> pastel CardBG
			return { r = card.r, g = card.g, b = card.b, a = math.max(0.92, a) }
		else
			-- Slightly raised dark row / panel -> pastel RowOddBG
			return { r = odd.r, g = odd.g, b = odd.b, a = math.max(0.92, a) }
		end
	elseif T.PresetId == "obsidian" or T.PresetId == "umber" then
		-- Harmonize hardcoded blue-navy dark cards & unselected buttons with neutral Obsidian / Umber dark palettes
		if lum < 54 and b >= r + 8 and b >= g + 4 and (b - r) <= 36 then
			if roleHint == "header" and T.HeaderBG then
				return { r = T.HeaderBG.r, g = T.HeaderBG.g, b = T.HeaderBG.b, a = a }
			elseif roleHint == "button" and T.BtnNormalBG then
				return { r = T.BtnNormalBG.r, g = T.BtnNormalBG.g, b = T.BtnNormalBG.b, a = a }
			elseif lum <= 16 and T.InputBG then
				return { r = T.InputBG.r, g = T.InputBG.g, b = T.InputBG.b, a = a }
			elseif T.CardBG then
				return { r = T.CardBG.r, g = T.CardBG.g, b = T.CardBG.b, a = a }
			end
		end
	end

	return col
end

function TM.AdaptBorderColor(col)
	if type(col) ~= "table" then
		return col
	end
	local a = (col.a ~= nil) and tonumber(col.a) or 0.92
	if a <= 0.05 then
		return col
	end

	local T = (Artemis.Config and Artemis.Config.Theme) or {}
	local r = tonumber(col.r) or 54
	local g = tonumber(col.g) or 72
	local b = tonumber(col.b) or 98
	local lum = 0.299 * r + 0.587 * g + 0.114 * b

	if T.IsLightTheme then
		if b >= r + 40 and g >= r + 25 and lum >= 140 then
			local hb = T.SlotHoverBorder or T.WindowAccent or T.WindowBorder or { r = 40, g = 110, b = 70 }
			return { r = hb.r, g = hb.g, b = hb.b, a = math.max(0.95, a) }
		elseif lum < 115 and b >= r then
			local cb = T.CardBorder or T.WindowBorder or { r = 90, g = 120, b = 100 }
			return { r = cb.r, g = cb.g, b = cb.b, a = a }
		end
	elseif T.PresetId == "obsidian" or T.PresetId == "umber" then
		if lum < 105 and b >= r + 14 and g >= r + 4 then
			local cb = T.CardBorder or T.WindowBorder
			if cb then
				return { r = cb.r, g = cb.g, b = cb.b, a = a }
			end
		end
	end

	return col
end

-- O(1) Light-Parchment & Pastel Ink Remapper with Local-Surface Contrast Guard:
-- Checks the actual background surface behind the text (bgColorOpt) when available:
-- 1) If the local surface behind the text is DARK (bgLum < 110), keeps text bright/light.
-- 2) If the local surface is LIGHT/PASTEL (or IsLightTheme is active), converts bright UI colors
--    into crisp dark inks and enforces a minimum luminance gap against the pastel background.
function TM.AdaptRGB(r, g, b, bgColorOpt)
	r = tonumber(r) or 240
	g = tonumber(g) or 245
	b = tonumber(b) or 250

	local T = (Artemis.Config and Artemis.Config.Theme) or {}
	local lum = 0.299 * r + 0.587 * g + 0.114 * b

	-- Determine effective background luminance behind this label
	local hasExplicitBg = (type(bgColorOpt) == "table" and bgColorOpt.r ~= nil)
	local refBg = hasExplicitBg and bgColorOpt or (T.CardBG or T.WindowBG)
	local bgLum = nil
	if type(refBg) == "table" and refBg.r ~= nil then
		bgLum = 0.299 * (tonumber(refBg.r) or 0) + 0.587 * (tonumber(refBg.g) or 0) + 0.114 * (tonumber(refBg.b) or 0)
	end

	-- Guard 1: If the surface directly behind this label is DARK (e.g. dark gauge or dark badge),
	-- never invert text to dark ink! Ensure text is bright enough to read on dark.
	if hasExplicitBg and bgLum and bgLum < 110 then
		if lum < 130 then
			local boost = 215.0 / math.max(1.0, lum)
			return ClampByte(r * boost), ClampByte(g * boost), ClampByte(b * boost)
		end
		return r, g, b
	end

	local isLightSurface = (bgLum and bgLum >= 115) or (T.IsLightTheme == true)
	if not isLightSurface then
		return r, g, b
	end

	local presetId = tostring(T.PresetId or "")
	local outR, outG, outB = r, g, b

	if lum > 95 then
		local maxC = math.max(r, g, b)
		local minC = math.min(r, g, b)
		local chroma = maxC - minC

		local pri = T.TextPrimary   or { r = 38, g = 18, b = 4 }
		local sec = T.TextSecondary or { r = 92, g = 58, b = 22 }
		local bdr = T.WindowBorder  or { r = 146, g = 104, b = 48 }

		-- Neutral white / silver / slate-blue UI labels -> Active Pastel Theme's matched dark ink hierarchy
		local isSlateNeutral = (chroma <= 46)
			or (b >= g and g >= r and (b - r) <= 64 and r >= 130 and g >= 145)
		if isSlateNeutral then
			if lum >= 200 then
				outR, outG, outB = pri.r, pri.g, pri.b
			elseif lum >= 155 then
				outR, outG, outB = sec.r, sec.g, sec.b
			else
				outR = ClampByte(sec.r * 0.82 + bdr.r * 0.18)
				outG = ClampByte(sec.g * 0.82 + bdr.g * 0.18)
				outB = ClampByte(sec.b * 0.82 + bdr.b * 0.18)
			end
		elseif r >= g and g >= b + 35 then
			-- Yellow / Gold / Amber -> Deep espresso-amber (extra dark on crimson/rose pastel)
			if presetId == "crimson" then
				outR, outG, outB = 96, 42, 0
			else
				outR, outG, outB = 122, 48, 0
			end
		elseif r > g + 35 and g > b + 25 then
			-- Warm Orange / Copper -> Deep rust-mahogany
			outR, outG, outB = 132, 36, 0
		elseif r > g + 45 and r > b + 35 then
			-- Red / Coral / Rose -> Deep garnet-crimson
			if presetId == "crimson" then
				outR, outG, outB = 108, 6, 12
			else
				outR, outG, outB = 146, 12, 18
			end
		elseif g >= r + 25 and g >= b - 15 then
			-- Green / Mint / Emerald -> Deep forest/pine ink (shifted to deep teal-pine on green pastel)
			if presetId == "jade" then
				outR, outG, outB = 6, 62, 44
			else
				outR, outG, outB = 8, 86, 22
			end
		elseif (b >= r + 35 and g >= r + 15) or (b >= g + 25 and b > r + 40) then
			-- Cyan / Sky Blue / Royal Blue -> Deep royal sapphire
			outR, outG, outB = 8, 56, 136
		elseif b >= g + 30 and r >= g + 20 then
			-- Purple / Violet / Magenta -> Deep imperial plum
			if presetId == "amethyst" then
				outR, outG, outB = 56, 6, 98
			else
				outR, outG, outB = 86, 12, 138
			end
		else
			local scale = 58.0 / math.max(1.0, lum)
			outR, outG, outB = ClampByte(r * scale), ClampByte(g * scale), ClampByte(b * scale)
		end
	end

	-- Guard 2: Enforce minimum relative luminance contrast against the pastel background surface
	local checkBgLum = bgLum or 195
	local outLum = 0.299 * outR + 0.587 * outG + 0.114 * outB
	local minGap = (lum < 160) and 82 or 102
	local maxAllowedLum = math.max(24, checkBgLum - minGap)
	if outLum > maxAllowedLum and outLum > 1.0 then
		local darken = maxAllowedLum / outLum
		outR = ClampByte(outR * darken)
		outG = ClampByte(outG * darken)
		outB = ClampByte(outB * darken)
	end

	return outR, outG, outB
end

function TM.AdaptColor(col, bgColorOpt)
	if type(col) ~= "table" then
		return col
	end
	local hasExplicitBg = (type(bgColorOpt) == "table" and bgColorOpt.r ~= nil)
	if not hasExplicitBg and not (Artemis.Config and Artemis.Config.Theme and Artemis.Config.Theme.IsLightTheme) then
		return col
	end
	local ar, ag, ab = TM.AdaptRGB(col.r, col.g, col.b, bgColorOpt)
	if ar == col.r and ag == col.g and ab == col.b then
		return col
	end
	return { r = ar, g = ag, b = ab, a = col.a }
end

function TM.RebuildThemeTable()
	Artemis.Config = Artemis.Config or {}
	Artemis.Config.Theme = Artemis.Config.Theme or {}
	local T = Artemis.Config.Theme
	local P = TM.GetPreset(TM.CurrentPresetId)
	local isLight = (P.isLight == true)

	local bgA   = ClampAlpha(TM.BgOpacity or 0.92)
	local cardA = isLight
		and ClampAlpha((bgA < 0.88) and math.max(0.45, bgA) or math.max(0.88, bgA))
		or ClampAlpha(math.max(0.35, bgA - 0.04))
	local hdrA  = ClampAlpha(math.min(1.00, bgA + 0.04))
	local bScale = tonumber(TM.BorderTone) or 1.00
	local glowA  = ClampAlpha(TM.SlotGlow or 0.95)

	-- Window & Panel Surfaces
	T.PresetId           = P.id
	T.PresetName         = P.name
	T.IsLightTheme       = isLight
	T.StripeColor        = MakeCol(P.StripeColor or { r = 0, g = 0, b = 0 }, 1.00, 1.00)
	T.StripeAlpha        = tonumber(P.StripeAlpha) or 0.0
	T.WindowBG           = MakeCol(P.WindowBG,     1.00, bgA)
	T.ChatBG             = MakeCol(P.ChatBG or P.WindowBG, 1.00, bgA)
	T.ChromeBG           = MakeCol(P.ChromeBG,     1.00, ClampAlpha(math.min(1.00, bgA + 0.02)))
	T.HeaderBG           = MakeCol(P.HeaderBG,     1.00, hdrA)
	T.InputBG            = MakeCol(P.InputBG,      1.00, ClampAlpha(math.min(1.00, bgA + 0.04)))
	T.TooltipBG          = MakeCol(P.TooltipBG or P.WindowBG, 1.00, 0.95)
	T.WindowBorder       = MakeCol(P.WindowBorder, bScale, 0.95)
	T.HeaderLine         = MakeCol(P.HeaderLine,   bScale, 0.90)
	T.WindowAccent       = MakeCol(P.WindowAccent, 1.00, 1.00)
	T.CardBG             = MakeCol(P.CardBG,       1.00, cardA)
	T.CardBorder         = MakeCol(P.CardBorder,   bScale, 0.90)
	T.Divider            = MakeCol(P.Divider,      bScale, 0.85)
	T.RowOddBG           = MakeCol(P.RowOddBG,     1.00, isLight and 0.92 or 0.76)
	T.RowEvenBG          = MakeCol(P.RowEvenBG,    1.00, isLight and 0.88 or 0.72)

	-- Interactive Buttons
	T.BtnNormalBG        = MakeCol(P.BtnNormalBG,      1.00,   isLight and 0.95 or 0.92)
	T.BtnNormalBorder    = MakeCol(P.BtnNormalBorder,  bScale, 0.95)
	T.BtnHoverBG         = MakeCol(P.BtnHoverBG,       1.00,   0.98)
	T.BtnHoverBorder     = MakeCol(P.BtnHoverBorder,   1.00,   1.00)
	T.BtnPrimaryBG       = MakeCol(P.BtnPrimaryBG,     1.00,   0.96)
	T.BtnPrimaryBorder   = MakeCol(P.BtnPrimaryBorder, 1.00,   1.00)
	T.BtnSuccessBG       = MakeCol(P.BtnSuccessBG      or { r = 16,  g = 96,  b = 68  }, 1.00,   0.94)
	T.BtnSuccessBorder   = MakeCol(P.BtnSuccessBorder  or { r = 52,  g = 211, b = 153 }, bScale, 0.96)
	T.BtnWarningBG       = MakeCol(P.BtnWarningBG      or { r = 120, g = 68,  b = 16  }, 1.00,   0.94)
	T.BtnWarningBorder   = MakeCol(P.BtnWarningBorder  or { r = 251, g = 191, b = 36  }, bScale, 0.96)
	T.BtnDangerBG        = MakeCol(P.BtnDangerBG       or { r = 124, g = 28,  b = 38  }, 1.00,   0.95)
	T.BtnDangerBorder    = MakeCol(P.BtnDangerBorder   or { r = 248, g = 113, b = 113 }, bScale, 0.96)

	-- Item / Equipment / Hotbar Slots
	T.SlotBG             = MakeCol(P.SlotBG,             1.00,   0.94)
	T.SlotEmptyBG        = MakeCol(P.SlotEmptyBG,        1.00,   isLight and 0.88 or 0.66)
	T.SlotEmptyBorder    = MakeCol(P.SlotEmptyBorder,    bScale, isLight and 0.82 or 0.48)
	T.SlotOccupiedBG     = MakeCol(P.SlotOccupiedBG,     1.00,   isLight and 0.95 or 0.92)
	T.SlotOccupiedBorder = MakeCol(P.SlotOccupiedBorder, bScale, 0.94)
	T.SlotHoverBG        = MakeCol(P.SlotHoverBG,        1.00,   0.98)
	T.SlotHoverBorder    = MakeCol(P.SlotHoverBorder,    1.00,   1.00)
	T.SlotSpotlight      = MakeCol(P.SlotSpotlight,      1.00,   glowA)
	T.SlotSpotlightAlpha = glowA
	T.HotbarSlotBorder   = {
		ClampByte(P.HotbarSlotBorder.r * bScale),
		ClampByte(P.HotbarSlotBorder.g * bScale),
		ClampByte(P.HotbarSlotBorder.b * bScale),
	}
	T.HotbarHandleBG     = MakeCol(P.HotbarHandleBG,     1.00,   0.94)
	T.HotbarHandleBorder = MakeCol(P.HotbarHandleBorder, bScale, 0.96)

	-- Gauge Track & Typography
	T.GaugeBG            = MakeCol(P.GaugeBG or P.InputBG, 1.00, 0.92)
	T.GaugeBorder        = MakeCol(P.CardBorder,    bScale, 0.95)
	T.TextPrimary        = MakeCol(P.TextPrimary   or { r = 241, g = 245, b = 249 }, 1.00, 1.00)
	T.TextAccent         = MakeCol(P.TextAccent,    1.00,   1.00)
	T.TextSecondary      = MakeCol(P.TextSecondary or { r = 156, g = 172, b = 194 }, 1.00, 1.00)
	T.BtnTextNormal      = isLight
		and { r = T.TextPrimary.r, g = T.TextPrimary.g, b = T.TextPrimary.b }
		or { r = 240, g = 245, b = 255 }
	T.BtnTextPrimary     = isLight
		and MakeCol(P.TextPrimary or { r = 28, g = 10, b = 0 }, 0.72, 1.00)
		or { r = 248, g = 250, b = 255 }

	return T
end

-- Per-Theme 6px Horizontal Stripe Overlay Controller:
-- Smooth 0% hidden on Beige parchment; subtle tone-on-tone stripes on Blue/Black/Brown/Green/Red/Purple.
function TM.ApplyStripe(bgWinName, scaleMult, surfaceAlpha)
	if not bgWinName then return end
	local stripeWin = bgWinName .. "Stripe"
	if not DoesWindowNameExist(stripeWin) then return end
	local T = (Artemis.Config and Artemis.Config.Theme) or {}
	local baseSa = tonumber(T.StripeAlpha) or 0.0
	local surfA  = (surfaceAlpha ~= nil) and (tonumber(surfaceAlpha) or 1.0) or 1.0
	local finalA = baseSa * (tonumber(scaleMult) or 1.0) * math.min(1.0, math.max(0.0, surfA))
	if finalA <= 0.005 or surfA <= 0.02 then
		WindowSetShowing(stripeWin, false)
		return
	end
	local sc = T.StripeColor or { r = 0, g = 0, b = 0 }
	WindowSetShowing(stripeWin, true)
	WindowSetTintColor(stripeWin, sc.r or 0, sc.g or 0, sc.b or 0)
	WindowSetAlpha(stripeWin, ClampAlpha(finalA))
end

function TM.LoadSavedSettings()
	if Interface and Interface.LoadString then
		local savedId = Interface.LoadString(TM.SAVE_KEY_PRESET, "blue")
		if savedId and TM.Presets[savedId] then
			TM.CurrentPresetId = savedId
		end
	end
	if Interface and Interface.LoadNumber then
		local a = tonumber(Interface.LoadNumber(TM.SAVE_KEY_ALPHA, 92))
		if a and a >= 30 and a <= 100 then
			TM.BgOpacity = a / 100.0
		end
		local g = tonumber(Interface.LoadNumber(TM.SAVE_KEY_GLOW, 95))
		if g and g >= 0 and g <= 100 then
			TM.SlotGlow = g / 100.0
		end
		local b = tonumber(Interface.LoadNumber(TM.SAVE_KEY_BORDER, 100))
		if b and b >= 60 and b <= 150 then
			TM.BorderTone = b / 100.0
		end
	end
	TM.RebuildThemeTable()
end

function TM.SaveCurrentSettings()
	if Interface and Interface.SaveString then
		Interface.SaveString(TM.SAVE_KEY_PRESET, TM.CurrentPresetId or "blue")
	end
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(TM.SAVE_KEY_ALPHA,  math.floor((TM.BgOpacity  or 0.92) * 100 + 0.5))
		Interface.SaveNumber(TM.SAVE_KEY_GLOW,   math.floor((TM.SlotGlow   or 0.95) * 100 + 0.5))
		Interface.SaveNumber(TM.SAVE_KEY_BORDER, math.floor((TM.BorderTone or 1.00) * 100 + 0.5))
	end
end

function TM.GetSettingsSignature()
	return string.format(
		"%s|%d|%d|%d",
		tostring(TM.CurrentPresetId or "blue"),
		math.floor((tonumber(TM.BgOpacity) or 0.92) * 1000 + 0.5),
		math.floor((tonumber(TM.SlotGlow) or 0.95) * 1000 + 0.5),
		math.floor((tonumber(TM.BorderTone) or 1.00) * 1000 + 0.5)
	)
end

function TM.ApplyAllLiveWindows()
	local T = TM.RebuildThemeTable()
	TM._LastAppliedSignature = TM.GetSettingsSignature()

	-- 1. Update all declarative Artemis.UI windows, cards, dividers, buttons, gauges, and edits
	if Artemis.UI and Artemis.UI.ApplyThemeToAll then
		pcall(Artemis.UI.ApplyThemeToAll)
	end

	-- 2. Update Hotbars & Slot Borders
	if HotbarSystem and HotbarSystem.ApplyTheme then
		pcall(HotbarSystem.ApplyTheme)
	end

	-- 3. Update Open Containers / Backpack
	if ContainerWindow and ContainerWindow.ApplyTheme then
		pcall(ContainerWindow.ApplyTheme)
	end

	-- 4. Update Open Paperdolls, Character Properties & Skills Window
	if PaperdollWindow and PaperdollWindow.ApplyTheme then
		pcall(PaperdollWindow.ApplyTheme)
	end

	-- 5. Update Chat Windows, Tabs, Input Bar, Font Selector & Filter Window
	if ChatWindow and ChatWindow.ApplyTheme then
		pcall(ChatWindow.ApplyTheme)
	end
	if ChatFontWindow and ChatFontWindow.ApplyTheme then
		pcall(ChatFontWindow.ApplyTheme)
	end
	if ChatFiltersWindow and ChatFiltersWindow.ApplyTheme then
		pcall(ChatFiltersWindow.ApplyTheme)
	end
	if HuePickerWindow and HuePickerWindow.RefreshAllThemesAndLabels then
		pcall(HuePickerWindow.RefreshAllThemesAndLabels)
	end

	-- 6. Update Skills Tracker HUD, Character Abilities & Active Object Handles
	if SkillsTracker and SkillsTracker.ApplyTheme then
		pcall(SkillsTracker.ApplyTheme)
	end
	if CharacterAbilities and CharacterAbilities.ApplyTheme then
		pcall(CharacterAbilities.ApplyTheme)
	end
	if ObjectHandleWindow and ObjectHandleWindow.ApplyTheme then
		pcall(ObjectHandleWindow.ApplyTheme)
	end

	-- 7. Update ControlBar, SystemMonitor, RenameWindow & SingleLineTextEntry
	if Artemis.ControlBar and Artemis.ControlBar.ApplyTheme then
		pcall(Artemis.ControlBar.ApplyTheme)
	end
	if Artemis.Entertainment and Artemis.Entertainment.ApplyTheme then
		pcall(Artemis.Entertainment.ApplyTheme)
	end
	if Artemis.Agents and Artemis.Agents.ApplyTheme then
		pcall(Artemis.Agents.ApplyTheme)
	end
	if Artemis.SmartTarget and Artemis.SmartTarget.ApplyTheme then
		pcall(Artemis.SmartTarget.ApplyTheme)
	end
	if PetWindow and PetWindow.ApplyTheme then
		pcall(PetWindow.ApplyTheme)
	end
	if MobilesOnScreen and MobilesOnScreen.ApplyTheme then
		pcall(MobilesOnScreen.ApplyTheme)
	end
	if Shopkeeper and Shopkeeper.ApplyTheme then
		pcall(Shopkeeper.ApplyTheme)
	end
	if TradeWindow and TradeWindow.ApplyAllOpenThemes then
		pcall(TradeWindow.ApplyAllOpenThemes)
	end
	if Artemis.SystemMonitor and Artemis.SystemMonitor.RebuildClusterLayout then
		pcall(Artemis.SystemMonitor.RebuildClusterLayout)
	end
	if RenameWindow and RenameWindow.ApplyModernStyle and DoesWindowNameExist("RenameWindow") then
		pcall(RenameWindow.ApplyModernStyle)
	end
	if SingleLineTextEntry and SingleLineTextEntry.ApplyModernStyle then
		pcall(SingleLineTextEntry.ApplyModernStyle)
	end
	if TreasureHuntNavi and TreasureHuntNavi.ApplyTheme then
		pcall(TreasureHuntNavi.ApplyTheme)
	end
	if DoesWindowNameExist("ItemPropertiesWindowBackground") then
		local tipBg = T.TooltipBG or T.WindowBG
		WindowSetTintColor("ItemPropertiesWindowBackground", tipBg.r, tipBg.g, tipBg.b)
	end
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI and DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end

	-- 8. Any extra registered module listeners
	for _, fn in pairs(TM.Listeners) do
		pcall(fn, T)
	end
end

function TM.SetPreset(presetId)
	if not presetId or not TM.Presets[presetId] then return end
	TM.CurrentPresetId = presetId
	TM.SaveCurrentSettings()
	TM.ApplyAllLiveWindows()
end

function TM.SetBgOpacity(val)
	TM.BgOpacity = ClampAlpha(val)
	TM.SaveCurrentSettings()
	TM.ApplyAllLiveWindows()
end

function TM.SetSlotGlow(val)
	TM.SlotGlow = ClampAlpha(val)
	TM.SaveCurrentSettings()
	TM.ApplyAllLiveWindows()
end

function TM.SetBorderTone(val)
	local b = tonumber(val) or 1.00
	if b < 0.60 then b = 0.60 end
	if b > 1.50 then b = 1.50 end
	TM.BorderTone = b
	TM.SaveCurrentSettings()
	TM.ApplyAllLiveWindows()
end

function TM.ResetToDefault()
	TM.CurrentPresetId = "blue"
	TM.BgOpacity       = 0.92
	TM.SlotGlow        = 0.95
	TM.BorderTone      = 1.00
	TM.SaveCurrentSettings()
	TM.ApplyAllLiveWindows()
end

-- Build default theme immediately at script parse time so early callers always have complete keys
TM.RebuildThemeTable()
