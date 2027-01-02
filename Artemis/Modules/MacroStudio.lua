----------------------------------------------------------------
-- Modules/MacroStudio.lua
-- Artemis Macro Studio:
--   1. Unified 2-Pane Macro List & Top-to-Bottom Flowchart Editor
--   2. Window Scaling (60%..110% Presets + 55%..125% Corner Drag Resize)
--   3. Effortless Icon Assignment (Auto-Icon, 1-Click Step Icon, Item/Spell
--      Drag-and-Drop Eyedropper with Custom Item TileArt, 48-Slot Pooled Picker)
--   4. 2-Stage Nested Conditional Branching (IF / ELSE / END IF, Max Depth = 2)
--      including Current Target Distance, Self/Target Vitals, States, 18 Buffs,
--      Backpack Item Counts, Equipped Slots, and Followers/Pets
--   5. Rich Flowchart & 2-Stage Spec Macro Tooltips on Hotbars & Macro List
-- (Priority Override of Default UI MacroWindow / MacroEditWindow / MacroPicker)
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.MacroStudio = Artemis.MacroStudio or {}

local MS = Artemis.MacroStudio
ArtemisMacro = MS -- Global short alias for C++ "script ArtemisMacro.Run(...)" & event callbacks
MacroStudio  = MS -- Global alias for "/script MacroStudio.DebugMount()"

----------------------------------------------------------------
-- 1. Constants & Configuration
----------------------------------------------------------------
MS.WindowName       = "ArtemisMacroWindow"
MS.ListenerWinName  = "ArtemisMacroListenerWin"
MS.WIN_W            = 1020
MS.WIN_H            = 632
MS.LEFT_X           = 10
MS.LEFT_W           = 348
MS.RIGHT_X          = 366
MS.RIGHT_W          = 644
MS.PANE_Y           = 40
MS.PANE_H           = 582
MS.FLOW_Y           = 164
MS.FLOW_H           = 458

-- Pixel-hinted TrueType fonts at 1.0 scale (eliminates downscaled 18pt blur & squished kanji)
MS.FONT_TITLE       = "UO_Chat_UMEGOTHIC_15pt"
MS.FONT_MAIN        = "UO_Chat_UMEGOTHIC_13pt"
MS.FONT_SUB         = "UO_Chat_UMEGOTHIC_11pt"

MS.DEFAULT_SCALE    = 1.00
MS.MIN_SCALE        = 0.55
MS.MAX_SCALE        = 1.25
MS.SCALE_CHOICES    = { 0.60, 0.70, 0.80, 0.90, 1.00, 1.10 }

MS.MAX_BRANCH_DEPTH = 2     -- Official Specification: Up to 2-stage nested IF/ELSE branching
MS.LIST_ROWS        = 9     -- Fixed pooled rows in Left Pane Macro List
MS.FLOW_ROWS        = 9     -- Fixed pooled rows in Right Pane Flowchart Canvas
MS.ICON_COLS        = 8     -- Icon Picker columns
MS.ICON_VIS_ROWS    = 6     -- Icon Picker visible rows per viewport
MS.ICON_CELLS       = 48    -- Fixed pooled icon cells in Icon Picker (8 cols x 6 rows)
MS.COND_OPT_BTNS    = 18    -- Fixed pooled option buttons in Condition Builder
MS.MAX_NODES        = 80    -- Safe cap per macro flowchart
MS.MIN_REPEAT_COUNT = 2     -- UOSA.exe C++ repeat count min (2..10 when repeat is ON)
MS.MAX_REPEAT_COUNT = 10    -- UOSA.exe C++ UserActionMacroSetRepeatCount hard cap (0x0a)
MS.CHUNK_LEN        = 84    -- Safe ASCII chunk size for UIVariables (< 120 char limit)
MS.COND_ICON_ID     = 890008 -- Icons/TestUI/testui_08_cond_macro.dds
MS.COND_ACTION_ID   = 5795   -- Macro-dedicated Condition (IF) Action icon in ActionsWindow
MS.PT_FOCUS_MACRO_ICON_ID     = 890078 -- Icons/Actions/macro_pt_focus_attack.dds
MS.PT_FOCUS_MACRO_NAME        = "PT連携アタック"
MS.MOUNT_TOGGLE_MACRO_NAME    = "騎乗 / 下馬"
MS.MOUNT_TOGGLE_MACRO_ICON_ID = 3003   -- Icons/RacialAbilities/Workhorse.dds
MS.NINJA_RANGE_MACRO_NAME     = "吹き矢 / 手裏剣 距離自動切替"
MS.NINJA_RANGE_MACRO_ICON_ID  = 890087 -- Icons/TestUI/testui_87_ninja_range_switch.dds

-- Cross-Account Shared Macro Library (All-Account Shared Store; Keybindings Excluded)
MS.SHARED_FILE          = "UserInterface/Artemis/artemis_shared_macros.dat"
MS.SHARED_FILE_FALLBACK = "logs/artemis_shared_macros.dat"
MS.SHARED_CHUNK_LEN     = 360
MS.SHARED_ROWS          = 7
MS.AUDIT_ROWS           = 7

-- State
MS.SelectedMacroIdx = 1
MS.SelectedMacroId  = 0
MS.SelectedSharedName = nil
MS.ListPage         = 1
MS.ListFilter       = "all" -- "all" | "placed" | "unreg" | "shared"
MS.SearchText       = ""
MS.FlowPage         = 1
MS.InsertAfterIdx   = 0     -- 0 = append at end; >0 = insert right after node index

MS.ActiveOverlay    = nil   -- nil | "cond" | "icon" | "item_preset" | "shared" | "audit"
MS.EditingIfNodeIdx = nil
MS.CondCat          = "target"
MS.CondDraft        = nil

MS.IconCat          = "rec"
MS.IconScrollRow    = 0
MS.CachedIconLists  = nil

MS.SharedMacros         = nil
MS.SharedByName         = {}
MS.SharedPage           = 1
MS.ConfirmSharedDelName = nil
MS.ConfirmSharedPushAll = false

MS.AuditData            = nil
MS.AuditDirty           = true
MS.AuditCategory        = "candidates" -- "candidates" | "dead_legacy" | "unreg_only" | "protected"
MS.AuditPage            = 1
MS.AuditSelectedIds     = {}
MS._AuditRowItems       = {}

MS.RecordingMacroIdx = nil
MS.PendingConflict   = nil
MS.ConfirmDeleteIdx  = 0
MS.ConfirmClearIdx   = 0
MS.StatusMessage     = nil
MS.StatusIsWarn      = false

-- In-memory document cache keyed by macroId:
-- doc = {
--   ver = 1,
--   customTileType = 0,
--   customTileHue  = 0,
--   repeatCount    = 2,
--   nodes          = { ... },
-- }
MS.DocsById         = MS.DocsById or {}
MS.DocsByName       = MS.DocsByName or {}
MS._IconScratch     = MS._IconScratch or {}
MS._FilteredMacros  = {}
MS._LayoutCache     = {}

----------------------------------------------------------------
-- Helper Shortcuts (UTF-8 Safe per Rule 3)
----------------------------------------------------------------
local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return towstring(tostring(str or ""))
end

local function WToUtf8(wstr)
	if not wstr then return "" end
	if type(wstr) == "string" then
		return (string.gsub(wstr, "[%z\1-\8\11\12\14-\31]", ""))
	end
	if Artemis and Artemis.S then
		local ok, res = pcall(Artemis.S, wstr)
		if ok and type(res) == "string" then
			return (string.gsub(res, "[%z\1-\8\11\12\14-\31]", ""))
		end
	end
	if type(wstr) == "wstring" and wstring and wstring.len and wstring.byte then
		local n = wstring.len(wstr) or 0
		if n <= 0 then return "" end
		local parts = {}
		for i = 1, n do
			local cp = wstring.byte(wstr, i)
			if cp and (cp == 0x09 or cp == 0x0A or cp == 0x0D or (cp >= 0x20 and (cp < 0xD800 or cp > 0xDFFF))) then
				if cp < 0x80 then
					parts[#parts + 1] = string.char(cp)
				elseif cp < 0x800 then
					parts[#parts + 1] = string.char(0xC0 + math.floor(cp / 64), 0x80 + (cp % 64))
				elseif cp < 0x10000 then
					parts[#parts + 1] = string.char(
						0xE0 + math.floor(cp / 4096),
						0x80 + (math.floor(cp / 64) % 64),
						0x80 + (cp % 64)
					)
				end
			end
		end
		return table.concat(parts)
	end
	return tostring(wstr)
end

local function SanitizeSingleLineUtf8(str)
	if ActionsWindow and ActionsWindow.SanitizeSingleLineUtf8 then
		return ActionsWindow.SanitizeSingleLineUtf8(str)
	end
	local s = tostring(str or "")
	if s == "" then return "" end
	s = string.gsub(s, "<[bB][rR]%s*/?>", " ")
	s = string.gsub(s, "<[pP]%s*/?>", " ")
	s = string.gsub(s, "<[^>]+>", "")
	s = string.gsub(s, "\226\128\168", " ")
	s = string.gsub(s, "\226\128\169", " ")
	s = string.gsub(s, "[\r\n\t]+", " ")
	s = string.gsub(s, "%s+", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local function NotifyUser(msg, isWarn)
	MS.StatusMessage = tostring(msg or "")
	MS.StatusIsWarn  = (isWarn == true)
	if DoesWindowNameExist(MS.WindowName) and WindowGetShowing(MS.WindowName) then
		MS.RefreshStatusStrip()
	end
	if Artemis and Artemis.Debug and Artemis.Debug.PushLog then
		Artemis.Debug.PushLog(isWarn and "WARN" or "INFO", "[MacroStudio] " .. tostring(msg))
	end
end

local function EscapeToken(str)
	str = tostring(str or "")
	return (string.gsub(str, "([^%w%-%._])", function(ch)
		return string.format("%%%02X", string.byte(ch))
	end))
end

local function SafeNameKeyPrefix(macroNameUtf8)
	local clean = SanitizeSingleLineUtf8(macroNameUtf8)
	if clean == "" then return "" end
	local esc = string.sub(EscapeToken(clean), 1, 36)
	-- Strip any trailing incomplete %XX sequence so XML variable keys never end with % or %X
	esc = string.gsub(esc, "%%%x?$", "")
	if esc == "" then return "" end
	return "Artemis_Mac_Nm_" .. esc
end

local function UnescapeToken(str)
	str = tostring(str or "")
	return (string.gsub(str, "%%(%x%x)", function(hex)
		local n = tonumber(hex, 16)
		return n and string.char(n) or ""
	end))
end

local function SplitByChar(str, sep)
	local out = {}
	str = tostring(str or "")
	if str == "" then return out end
	local pos = 1
	local sepByte = string.byte(sep, 1)
	local len = string.len(str)
	for i = 1, len do
		if string.byte(str, i) == sepByte then
			out[#out + 1] = string.sub(str, pos, i - 1)
			pos = i + 1
		end
	end
	out[#out + 1] = string.sub(str, pos, len)
	return out
end

local function NowSec()
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

local function StaticMacroBarId()
	return (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
end

-- UTF-8 codepoint-safe truncation so 3-byte Japanese characters are never sliced mid-sequence
local function Utf8Truncate(str, maxChars, ellipsis)
	str = tostring(str or "")
	maxChars = tonumber(maxChars) or 32
	if str == "" or maxChars <= 0 then return "" end
	local len   = string.len(str)
	local pos   = 1
	local count = 0
	while pos <= len do
		if count >= maxChars then
			return string.sub(str, 1, pos - 1) .. (ellipsis or "")
		end
		local b = string.byte(str, pos)
		local step = 1
		if b >= 240 then
			step = 4
		elseif b >= 224 then
			step = 3
		elseif b >= 192 then
			step = 2
		end
		if pos + step - 1 > len then
			break
		end
		pos   = pos + step
		count = count + 1
	end
	return string.sub(str, 1, pos - 1)
end

-- Safe wrappers for UIBuilder EditBox widgets (actual C++ <EditBox> is boxName .. "Input")
function MS.GetEditText(boxName)
	local UI = Artemis.UI
	if UI and UI.GetEditBoxText then
		return UI.GetEditBoxText(boxName)
	end
	local inp = tostring(boxName or "") .. "Input"
	if DoesWindowNameExist(inp) then
		return TextEditBoxGetText(inp) or L""
	end
	return L""
end

function MS.SetEditText(boxName, val)
	local inp = tostring(boxName or "") .. "Input"
	if not DoesWindowNameExist(inp) then return end
	if type(val) == "wstring" then
		TextEditBoxSetText(inp, val)
	else
		TextEditBoxSetText(inp, W(val or ""))
	end
end

function MS.ClearEditFocus(boxName)
	local inp = tostring(boxName or "") .. "Input"
	if WindowAssignFocus and DoesWindowNameExist(inp) then
		WindowAssignFocus(inp, false)
	end
end

function MS.HasEditFocus(boxName)
	local inp = tostring(boxName or "") .. "Input"
	if WindowHasFocus and DoesWindowNameExist(inp) then
		return WindowHasFocus(inp) == true
	end
	return false
end

-- Dynamically resizes a UIBuilder button AND updates UI.Buttons[btnName] metadata so SetButtonStyle keeps Label synced
function MS.ResizeButton(btnName, w, h)
	if not DoesWindowNameExist(btnName) then return end
	WindowSetDimensions(btnName, w, h)
	local UI = Artemis.UI
	local meta = UI and UI.Buttons and UI.Buttons[btnName]
	if meta then
		meta.width  = w
		meta.height = h
	end
	if UI and UI.PositionButtonLabel and meta then
		UI.PositionButtonLabel(btnName, meta)
	elseif DoesWindowNameExist(btnName .. "Label") then
		local sc = (meta and tonumber(meta.fontScale)) or 1.0
		WindowSetDimensions(
			btnName .. "Label",
			math.floor(math.max(10, w - 4) / sc + 0.5),
			math.floor(math.max(10, h - 3) / sc + 0.5)
		)
	end
end

-- Dynamically resizes a UIBuilder label accounting for its fontScale division
function MS.ResizeLabel(lblName, w, h)
	if not DoesWindowNameExist(lblName) then return end
	local UI   = Artemis.UI
	local meta = UI and UI.Labels and UI.Labels[lblName]
	local sc   = (meta and tonumber(meta.fontScale)) or 1.0
	WindowSetDimensions(
		lblName,
		math.floor(math.max(16, w) / sc + 0.5),
		math.floor(math.max(12, h) / sc + 0.5)
	)
	if UI and UI.GetEffectiveParentScale and meta then
		local pScale = UI.GetEffectiveParentScale(meta.rootWindow or meta.parentWindow or MS.WindowName)
		WindowSetScale(lblName, sc * pScale)
	end
end

----------------------------------------------------------------
-- 2. Condition Definitions, Buff Catalog & Item Presets
----------------------------------------------------------------
MS.BUFF_CATALOG = {
	{ key = "consecrate",       label = "聖別 (Consecrate)",     ids = { 1082, 1086 }, icons = { 203, 1082, 1086 }, match = { "consecrate", "聖別" } },
	{ key = "divine_fury",      label = "神聖怒り (Divine Fury)", ids = { 1010, 1087 }, icons = { 205, 1010, 1087 }, match = { "divine fury", "神聖" } },
	{ key = "enemy_of_one",     label = "宿敵 (Enemy of One)",   ids = { 1011, 1088 }, icons = { 206, 1011, 1088 }, match = { "enemy of one", "宿敵" } },
	{ key = "curse_weapon",     label = "呪武器 (Curse Weapon)",  ids = { 1075, 1085 }, icons = { 104, 1075, 1085 }, match = { "curse weapon", "呪われた武器" } },
	{ key = "confidence",       label = "自信 (Confidence)",      ids = { 1092 },       icons = { 402, 1092 }, match = { "confidence", "自信" } },
	{ key = "evasion",          label = "回避 (Evasion)",         ids = { 1093 },       icons = { 403, 1093 }, match = { "evasion", "回避" } },
	{ key = "counter_attack",   label = "反撃 (Counter Attack)",  ids = { 1094 },       icons = { 404, 1094 }, match = { "counter attack", "反撃" } },
	{ key = "lightning_strike", label = "雷撃 (Lightning)",      ids = { 1095 },       icons = { 405, 1095 }, match = { "lightning strike", "ライトニング" } },
	{ key = "momentum_strike",  label = "連撃 (Momentum)",       ids = { 1096 },       icons = { 406, 1096 }, match = { "momentum strike", "モメンタム" } },
	{ key = "honorable_exec",   label = "名誉処刑 (Honorable)",   ids = { 1091 },       icons = { 401, 1091 }, match = { "honorable execution", "名誉の" } },
	{ key = "vamp_embrace",     label = "吸血鬼化 (Vampiric)",    ids = { 1028, 1121 }, icons = { 113, 1028, 1121 }, match = { "vampiric", "ヴァンプ" } },
	{ key = "wraith_form",      label = "レイス化 (Wraith)",      ids = { 1024, 1124 }, icons = { 117, 1024, 1124 }, match = { "wraith", "レイス" } },
	{ key = "stone_form",       label = "ストーン化 (Stone)",     ids = { 1130 },       icons = { 681, 1130 }, match = { "stone form", "ストーン" } },
	{ key = "protection",       label = "防護 (Protection)",     ids = { 1029, 1030 }, icons = { 15, 25 },    match = { "protection", "プロテクション" } },
	{ key = "magic_reflect",    label = "魔法反射 (Reflect)",     ids = { 1031 },       icons = { 36, 1031 },  match = { "magic reflection", "マジックリフレク" } },
	{ key = "bless",            label = "祝福 (Bless)",           ids = { 1047 },       icons = { 17, 1047 },  match = { "bless", "ブレス" } },
	{ key = "attunement",       label = "武器同調 (Attune)",      ids = { 1056 },       icons = { 604, 1056 }, match = { "attune", "アチューン" } },
	{ key = "gift_of_life",     label = "生命の賜物 (Gift)",      ids = { 1055, 1062 }, icons = { 602, 615 },  match = { "gift of", "ギフトオブ" } },
}

MS.BUFF_BY_KEY = {}
for _, b in ipairs(MS.BUFF_CATALOG) do
	MS.BUFF_BY_KEY[b.key] = b
end

MS.ITEM_PRESETS = {
	{ label = "解毒POT [橙]",   type = 3847,  hue = 0,    name = "解毒POT (橙)" },
	{ label = "回復POT [黄]",   type = 3852,  hue = 0,    name = "回復POT (黄)" },
	{ label = "活力POT [赤]",   type = 3851,  hue = 0,    name = "活力POT (赤)" },
	{ label = "敏捷POT [青]",   type = 3848,  hue = 0,    name = "敏捷POT (青)" },
	{ label = "筋力POT [白]",   type = 3849,  hue = 0,    name = "筋力POT (白)" },
	{ label = "爆弾POT [紫]",   type = 3853,  hue = 0,    name = "爆弾POT (紫)" },
	{ label = "きれいな包帯",   type = 3617,  hue = 0,    name = "包帯 (Bandage)" },
	{ label = "魔法のリンゴ",   type = 12248, hue = 1160, name = "魔法のリンゴ" },
	{ label = "怒りのブドウ",   type = 12247, hue = 1154, name = "怒りのブドウ" },
	{ label = "矢 (Arrow)",     type = 3903,  hue = 0,    name = "矢 (Arrow)" },
	{ label = "ボルト (Bolt)",  type = 7163,  hue = 0,    name = "ボルト (Bolt)" },
	{ label = "花びら(橙)",     type = 4129,  hue = 43,   name = "オレンジの花びら" },
}

MS.ICON_TILEART_PRESETS = {
	{ type = 3852,  hue = 0,    name = "回復POT [黄]" },
	{ type = 3847,  hue = 0,    name = "解毒POT [橙]" },
	{ type = 3851,  hue = 0,    name = "活力POT [赤]" },
	{ type = 3848,  hue = 0,    name = "敏捷POT [青]" },
	{ type = 3849,  hue = 0,    name = "筋力POT [白]" },
	{ type = 3853,  hue = 0,    name = "爆弾POT [紫]" },
	{ type = 3617,  hue = 0,    name = "包帯 (Bandage)" },
	{ type = 12248, hue = 1160, name = "魔法のリンゴ" },
	{ type = 12247, hue = 1154, name = "怒りのブドウ" },
	{ type = 8901,  hue = 1121, name = "ルーンブック" },
	{ type = 3834,  hue = 0,    name = "呪文書 (Spellbook)" },
	{ type = 8787,  hue = 0,    name = "騎士道書" },
	{ type = 8786,  hue = 0,    name = "霊媒書" },
	{ type = 9100,  hue = 0,    name = "武士道書" },
	{ type = 9120,  hue = 0,    name = "忍術書" },
	{ type = 5119,  hue = 0,    name = "刀 (Katana)" },
	{ type = 5049,  hue = 0,    name = "両手斧 (Battle Axe)" },
	{ type = 5121,  hue = 0,    name = "クリス (Kryss)" },
	{ type = 5042,  hue = 0,    name = "弓 (Bow)" },
	{ type = 9932,  hue = 0,    name = "コンポジットボウ" },
	{ type = 7026,  hue = 0,    name = "ヒーターシールド" },
	{ type = 7034,  hue = 0,    name = "バックラー (盾)" },
	{ type = 3903,  hue = 0,    name = "矢 (Arrow)" },
	{ type = 7163,  hue = 0,    name = "ボルト (Bolt)" },
	{ type = 3823,  hue = 0,    name = "金貨 (Gold)" },
	{ type = 3962,  hue = 0,    name = "黒真珠 (Black Pearl)" },
	{ type = 3974,  hue = 0,    name = "マンドレイク" },
	{ type = 3701,  hue = 0,    name = "ポーチ / バッグ" },
	{ type = 3718,  hue = 0,    name = "つるはし (Pickaxe)" },
	{ type = 3520,  hue = 0,    name = "釣り竿" },
	{ type = 3763,  hue = 0,    name = "リュート (楽器)" },
	{ type = 12120, hue = 0,    name = "タリスマン" },
}

MS.EQUIP_SLOTS = {
	{ slot = 4,  label = "右手武器" },
	{ slot = 10, label = "左手武器・盾" },
	{ slot = 12, label = "タリスマン" },
	{ slot = 1,  label = "頭装備" },
	{ slot = 2,  label = "首装備" },
}

MS.EQUIP_SLOT_NAMES = {
	[1]  = "頭装備",
	[2]  = "首装備",
	[4]  = "右手武器",
	[10] = "左手武器・盾",
	[12] = "タリスマン",
}

----------------------------------------------------------------
-- 3. Condition Formatting & Live Evaluation Engine
----------------------------------------------------------------
function MS.NewDefaultCondition()
	return {
		kind     = "if",
		condType = "target_dist_le",
		val      = 1,
		op       = 1,
		buffKey  = "consecrate",
		itemType = 3847,
		itemHue  = -1,
		itemName = "解毒POT (橙)",
		slot     = 4,
	}
end

function MS.FormatConditionSummary(node, shortMode)
	if not node then return "条件未設定" end
	local ct  = tostring(node.condType or "target_dist_le")
	local val = tonumber(node.val) or 1
	local op  = tonumber(node.op)
	if op == nil then op = 1 end

	if ct == "target_dist_le" then
		return shortMode
			and string.format("ターゲット距離 <= %dマス", val)
			or string.format("現在のターゲットとの距離 ≦ %d マス", val)
	elseif ct == "target_dist_ge" then
		return shortMode
			and string.format("ターゲット距離 >= %dマス", val)
			or string.format("現在のターゲットとの距離 ≧ %d マス", val)
	elseif ct == "target_exists" then
		return (op == 1) and "現在のターゲットが存在する" or "現在のターゲットが存在しない"
	elseif ct == "target_hp_le" then
		return string.format("ターゲットHP ≦ %d%%", val)
	elseif ct == "target_hp_ge" then
		return string.format("ターゲットHP ≧ %d%%", val)
	elseif ct == "target_poison" then
		return (op == 1) and "ターゲットが毒状態" or "ターゲットが非毒状態"
	elseif ct == "target_enemy" then
		return (op == 1) and "現在のターゲットが敵対対象" or "敵ターゲット未選択 (空/味方中)"
	elseif ct == "party_follower" then
		return (op == 1) and "自分がPTメンバー (リーダー追従)" or "自分がPTリーダー または ソロ"
	elseif ct == "party_focus_exists" then
		return (op == 1) and "PT共有目標が視界内にいる" or "PT共有目標がいない (未指定/圏外)"
	elseif ct == "party_focus_synced" then
		return (op == 1) and "現在タゲがPT共有目標と一致(SYNC)" or "現在タゲがPT共有目標と不一致"
	elseif ct == "self_hp_le" then
		return string.format("自分のHP ≦ %d%%", val)
	elseif ct == "self_hp_ge" then
		return string.format("自分のHP ≧ %d%%", val)
	elseif ct == "self_mana_le" then
		return string.format("自分のマナ ≦ %d%%", val)
	elseif ct == "self_mana_ge" then
		return string.format("自分のマナ ≧ %d%%", val)
	elseif ct == "self_mana_raw_ge" then
		return string.format("自分のマナ実数値 ≧ %d", val)
	elseif ct == "self_stam_le" then
		return string.format("自分のスタミナ ≦ %d%%", val)
	elseif ct == "self_stam_ge" then
		return string.format("自分のスタミナ ≧ %d%%", val)
	elseif ct == "self_poison" then
		return (op == 1) and "自分が毒状態 (Poison)" or "自分が毒状態ではない"
	elseif ct == "self_mortal" then
		return (op == 1) and "自分が回復不可 (Mortal)" or "自分が回復可能 (非Mortal)"
	elseif ct == "self_paralyze" then
		return (op == 1) and "自分が麻痺・拘束中" or "自分が麻痺していない"
	elseif ct == "self_warmode" then
		return (op == 1) and "戦闘モード中 (War)" or "平和モード中 (Peace)"
	elseif ct == "self_mounted" then
		return (op == 1) and "騎乗中 (Mounted)" or "徒歩状態 (未騎乗)"
	elseif ct == "buff_state" then
		local bDef = MS.BUFF_BY_KEY[tostring(node.buffKey or "consecrate")]
		local bName = (bDef and bDef.label) or tostring(node.buffKey or "Buff")
		if op == 0 then
			return string.format("バフ切れ: %s", bName)
		else
			return string.format("バフ付与中: %s", bName)
		end
	elseif ct == "item_count_ge" then
		local nm = (node.itemName and node.itemName ~= "" and node.itemName) or ("Type:" .. tostring(node.itemType or 0))
		return string.format("所持[%s] ≧ %d個", nm, val)
	elseif ct == "item_count_le" then
		local nm = (node.itemName and node.itemName ~= "" and node.itemName) or ("Type:" .. tostring(node.itemType or 0))
		return string.format("所持[%s] ≦ %d個", nm, val)
	elseif ct == "equip_slot" then
		local sName = MS.EQUIP_SLOT_NAMES[tonumber(node.slot) or 4] or "指定部位"
		return (op == 1) and (sName .. "を装備中") or (sName .. "が未装備")
	elseif ct == "followers_le" then
		return string.format("フォロワー数 ≦ %d", val)
	elseif ct == "followers_ge" then
		return string.format("フォロワー数 ≧ %d", val)
	elseif ct == "pet_hp_le" then
		return string.format("ペット最低HP ≦ %d%%", val)
	end
	return ct
end

function MS.IsBuffActiveByKey(buffKey)
	local bDef = MS.BUFF_BY_KEY[tostring(buffKey or "")]
	if not BuffDebuff or type(BuffDebuff.BuffData) ~= "table" then
		return false
	end

	-- 1. Direct ServerId lookup
	if bDef and bDef.ids then
		for i = 1, #bDef.ids do
			local sid = bDef.ids[i]
			if BuffDebuff.BuffWindowId and BuffDebuff.BuffWindowId[sid] == true and BuffDebuff.BuffData[sid] ~= nil then
				return true
			end
		end
	end

	-- 2. Fallback: IconId & localized/English NameWStringVector substring match
	for bid, bData in pairs(BuffDebuff.BuffData) do
		if bData and (not BuffDebuff.BuffWindowId or BuffDebuff.BuffWindowId[bid] == true) and not bData.IsBeingRemoved then
			if bDef and bDef.icons and BuffDebuff.ServerIdToIconId then
				local iid = tonumber(BuffDebuff.ServerIdToIconId[bid]) or 0
				for k = 1, #bDef.icons do
					if iid > 0 and iid == bDef.icons[k] then
						return true
					end
				end
			end
			if bDef and bDef.match and bData.NameWStringVector then
				local titleStr = ""
				local nVec = tonumber(bData.NameVectorSize) or #bData.NameWStringVector
				for n = 1, nVec do
					if bData.NameWStringVector[n] then
						titleStr = titleStr .. WToUtf8(bData.NameWStringVector[n])
					end
				end
				if titleStr ~= "" then
					local lowerTitle = string.lower(titleStr)
					for m = 1, #bDef.match do
						local pat = string.lower(bDef.match[m])
						if string.find(lowerTitle, pat, 1, true) then
							return true
						end
					end
				end
			end
		end
	end

	return false
end

local function HasAnyBuffId(idList, nameList)
	if not BuffDebuff or type(BuffDebuff.BuffData) ~= "table" then
		return false
	end
	if idList then
		for i = 1, #idList do
			local sid = idList[i]
			local bData = BuffDebuff.BuffData[sid]
			if bData and bData.IsBeingRemoved ~= true and (not BuffDebuff.BuffWindowId or BuffDebuff.BuffWindowId[sid] == true) then
				return true
			end
		end
	end
	if nameList then
		for bid, bData in pairs(BuffDebuff.BuffData) do
			if bData and bData.IsBeingRemoved ~= true and (not BuffDebuff.BuffWindowId or BuffDebuff.BuffWindowId[bid] == true) and bData.NameWStringVector then
				local s = ""
				for n = 1, (tonumber(bData.NameVectorSize) or 0) do
					if bData.NameWStringVector[n] then s = s .. WToUtf8(bData.NameWStringVector[n]) end
				end
				local ls = string.lower(s)
				for m = 1, #nameList do
					if string.find(ls, nameList[m], 1, true) then
						return true
					end
				end
			end
		end
	end
	return false
end

function MS.CountPlayerItem(objType, hueFilter)
	objType = tonumber(objType) or 0
	if objType <= 0 then return 0 end
	hueFilter = (hueFilter ~= nil) and tonumber(hueFilter) or -1

	-- Scan player backpack (and open sub-containers if loaded) for accurate hue-aware count
	local bpId = HotbarSystem and HotbarSystem.GetPlayerBackpackId and HotbarSystem.GetPlayerBackpackId() or 0
	if bpId > 0 and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId] then
		local cData = WindowData.ContainerWindow[bpId]
		local nItems = tonumber(cData.numItems) or 0
		local total = 0
		for i = 1, nItems do
			local entry = cData.ContainedItems and cData.ContainedItems[i]
			local oid = entry and tonumber(entry.objectId) or 0
			if oid > 0 and WindowData.ObjectInfo and WindowData.ObjectInfo[oid] then
				local inf = WindowData.ObjectInfo[oid]
				if (tonumber(inf.objectType) or 0) == objType then
					local h = tonumber(inf.hueId) or 0
					if hueFilter < 0 or h == hueFilter then
						total = total + math.max(1, tonumber(inf.quantity) or 1)
					end
				end
			end
		end
		if total > 0 then
			return total
		end
	end

	-- Fallback to C++ ObjectTypeQuantity
	if WindowData and WindowData.ObjectTypeQuantity then
		local wasReg = (WindowData.ObjectTypeQuantity[objType] ~= nil)
		if not wasReg and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ObjectTypeQuantity.Type, objType)
		end
		local qInfo = WindowData.ObjectTypeQuantity[objType]
		local qty = (qInfo and tonumber(qInfo.quantity)) or 0
		local usedByHb = (HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[objType] ~= nil)
		if not wasReg and not usedByHb and UnregisterWindowData then
			pcall(UnregisterWindowData, WindowData.ObjectTypeQuantity.Type, objType)
		end
		return qty
	end

	return 0
end

function MS.GetCurrentTargetInfo()
	local ct = WindowData and WindowData.CurrentTarget
	if not ct then
		return 0, false, nil
	end
	local tid = tonumber(ct.TargetId) or 0
	if tid <= 0 or ct.HasTarget == false then
		return 0, false, nil
	end
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 and tid == pid then
		return tid, true, 0
	end
	local dist = GetDistanceFromPlayer and GetDistanceFromPlayer(tid) or nil
	dist = tonumber(dist)
	if dist ~= nil and dist >= 0 and dist <= 60 then
		return tid, true, dist
	end
	if DoesPlayerHaveItem and DoesPlayerHaveItem(tid) then
		return tid, true, 0
	end
	return tid, false, nil
end

MS._StaleMountObjId      = MS._StaleMountObjId or 0
MS._LastUnmountedPetId   = MS._LastUnmountedPetId or 0
MS._LastMountDiag        = MS._LastMountDiag or nil

local MOUNT_NAME_KEYWORDS = {
	"swamp dragon", "paroxysmus", "cu sidhe", "nightmare", "hiryu", "beetle",
	"ostard", "horse", "steed", "mare", "kirin", "ki-rin", "unicorn",
	"ridgeback", "boura", "skeletal mount", "windrunner", "lasher", "eowmu",
	"tiger", "crab", "palomino", "tarantula", "boar", "clydesdale",
	"triceratops", "raptor", "grizzly bear", "polar bear", "lion", "capybara",
	"スワンプ", "クーシー", "ナイトメア", "ヒリュウ", "ビートル",
	"オスタード", "馬", "ユニコーン", "キリン", "リッジバック", "ボーラ",
}

local function GetMobileNameUtf8(mobId)
	mobId = tonumber(mobId) or 0
	if mobId <= 0 then return "" end
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobId] and WindowData.MobileName[mobId].MobName then
		return WToUtf8(WindowData.MobileName[mobId].MobName)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileName then
		local mn = Artemis.DataStore.GetMobileName(mobId)
		if mn and mn.MobName then
			return WToUtf8(mn.MobName)
		end
	end
	return ""
end

local function IsMountCreatureName(nameUtf8)
	if type(nameUtf8) ~= "string" or nameUtf8 == "" then
		return false
	end
	local lower = string.lower(nameUtf8)
	for i = 1, #MOUNT_NAME_KEYWORDS do
		if string.find(lower, MOUNT_NAME_KEYWORDS[i], 1, true) then
			return true
		end
	end
	return false
end

function MS.InspectWorldMobile(mobId, playerId)
	mobId = tonumber(mobId) or 0
	local res = {
		id          = mobId,
		present     = false,
		dist        = -1,
		hb          = false,
		mob         = false,
		hasOverhead = false,
		hasBar      = false,
		inPetDock   = false,
		name        = "",
		isMountName = false,
	}
	if mobId <= 0 or mobId == playerId then
		return res
	end
	if GetDistanceFromPlayer then
		local okD, d = pcall(GetDistanceFromPlayer, mobId)
		if okD and type(d) == "number" then
			res.dist = d
		end
	end
	if IsHealthBarEnabled then
		local okH, h = pcall(IsHealthBarEnabled, mobId)
		if okH and h == true then
			res.hb = true
		end
	end
	if IsMobile then
		local okM, m = pcall(IsMobile, mobId)
		if okM and m == true then
			res.mob = true
		end
	end
	if DoesWindowNameExist and DoesWindowNameExist("OverheadTextWindow_" .. tostring(mobId)) then
		res.hasOverhead = true
	elseif OverheadText and OverheadText.ActiveIdList and OverheadText.ActiveIdList[mobId] then
		res.hasOverhead = true
	end
	if MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[mobId] then
		local bw = "MobileHealthBar_" .. tostring(mobId)
		if not DoesWindowNameExist(bw) or WindowGetShowing(bw) then
			res.hasBar = true
		end
	end
	if PetWindow and PetWindow.DockedLookup and PetWindow.DockedLookup[mobId] then
		res.inPetDock = true
	end
	res.name = GetMobileNameUtf8(mobId)
	res.isMountName = IsMountCreatureName(res.name)

	-- A pet/mobile is present in the 3D world ONLY when it is unmounted on the field:
	-- When mounted, C++ despawns the pet mobile (hb == false, inPetDock == false, dist < 0 or > 26).
	local inRange = (res.dist >= 0 and res.dist <= 26)
	if res.inPetDock then
		res.present = true
	elseif res.hb and (inRange or res.mob or res.hasOverhead or res.hasBar) then
		res.present = true
	elseif inRange and (res.mob or res.hasOverhead or res.hasBar) then
		res.present = true
	end
	return res
end

function MS.IsWorldMobilePresent(mobId, playerId)
	local info = MS.InspectWorldMobile(mobId, playerId)
	return info.present == true
end

function MS.InspectMountState(doc, ifNodeIdx)
	local ps  = (WindowData and WindowData.PlayerStatus) or {}
	local pid = tonumber(ps.PlayerId) or 0
	if not doc then
		local selIdx = MS.GetValidSelectedMacroIndex and MS.GetValidSelectedMacroIndex() or nil
		if selIdx and selIdx > 0 and MS.GetOrLoadDoc then
			doc = MS.GetOrLoadDoc(selIdx)
		end
	end

	local diag = {
		playerId          = pid,
		slot25Id          = 0,
		slot25Type        = 0,
		staleMountObjId   = tonumber(MS._StaleMountObjId) or 0,
		lastUnmountedPet  = tonumber(MS._LastUnmountedPetId) or 0,
		mountedObjGlobal  = (WindowData and tonumber(WindowData.MountedObjId)) or 0,
		followers         = tonumber(ps.Followers) or 0,
		maxFollowers      = tonumber(ps.MaxFollowers) or 5,
		flyOrAnimalBuff   = false,
		macroPetIds       = {},
		ownPets           = {},
		mounted           = false,
		reason            = "",
	}

	if pid <= 0 then
		diag.reason = "徒歩: PlayerId未確定"
		MS._LastMountDiag = diag
		return diag
	end

	-- 1. Refresh Slot 25 (EQPOS_RIDING = 25) by draining refCountMap[25] to 0 then registering once
	if WindowData and WindowData.PlayerEquipmentSlot then
		local eqPos = (EquipmentData and EquipmentData.EQPOS_RIDING) or 25
		local slotType = WindowData.PlayerEquipmentSlot.Type
		local hadSlot = (WindowData.PlayerEquipmentSlot[eqPos] ~= nil)
		if UnregisterWindowData then
			local guard = 0
			while WindowData.PlayerEquipmentSlot[eqPos] ~= nil and guard < 20000 do
				guard = guard + 1
				pcall(UnregisterWindowData, slotType, eqPos)
			end
			if guard == 0 then
				pcall(UnregisterWindowData, slotType, eqPos)
			end
		end
		if RegisterWindowData then
			pcall(RegisterWindowData, slotType, eqPos)
		end
		local slot25 = WindowData.PlayerEquipmentSlot[eqPos]
		diag.slot25Id   = slot25 and tonumber(slot25.objectId) or 0
		diag.slot25Type = slot25 and tonumber(slot25.objectType) or 0
		if not hadSlot and UnregisterWindowData then
			pcall(UnregisterWindowData, slotType, eqPos)
		end
	end

	if diag.slot25Id > 0 and MS._StaleMountObjId > 0 and diag.slot25Id ~= MS._StaleMountObjId then
		-- A different mount item ID appeared in Layer 25 -> clear old stale ID
		MS._StaleMountObjId = 0
		diag.staleMountObjId = 0
	end

	-- 2. Extract candidate pet/mount IDs from macro nodes (targetId, actId, and speech numbers)
	local seenMacroIds = {}
	local function AddMacroCandId(cid, srcTag)
		cid = tonumber(cid) or 0
		if cid >= 1000 and cid ~= pid and cid ~= diag.slot25Id and not seenMacroIds[cid] then
			seenMacroIds[cid] = true
			local mInfo = MS.InspectWorldMobile(cid, pid)
			mInfo.source = srcTag
			diag.macroPetIds[#diag.macroPetIds + 1] = mInfo
		end
	end

	if doc and type(doc.nodes) == "table" then
		for i = 1, #doc.nodes do
			local n = doc.nodes[i]
			if n and n.kind == "action" then
				if (tonumber(n.targetId) or 0) > 0 then
					AddMacroCandId(n.targetId, "step" .. tostring(i) .. ".targetId")
				end
				if SystemData and SystemData.UserAction and (
					n.actType == SystemData.UserAction.TYPE_USE_ITEM
					or n.actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID
					or n.actType == SystemData.UserAction.TYPE_USE_TARGETED_OBJECT
				) then
					AddMacroCandId(n.actId, "step" .. tostring(i) .. ".actId")
				end
				if type(n.speech) == "string" and n.speech ~= "" then
					for numStr in string.gmatch(n.speech, "(%d+)") do
						local numVal = tonumber(numStr) or 0
						if numVal >= 100000 then
							AddMacroCandId(numVal, "step" .. tostring(i) .. ".speech")
						end
					end
				end
			end
		end
	end

	-- 3. Collect own pets from WindowData.Pets.PetId, PetWindow, OverheadText, and MobileHealthBar
	if WindowData and WindowData.Pets and WindowData.Pets.Type and not MS._PetsWindowDataRegistered then
		MS._PetsWindowDataRegistered = true
		if RegisterWindowData then
			pcall(RegisterWindowData, WindowData.Pets.Type, 0)
		end
	end

	local seenOwnPets = {}
	local ownPetListCount = 0
	local function AddOwnPetId(petId, srcTag)
		petId = tonumber(petId) or 0
		if petId <= 0 or petId == pid or petId == diag.slot25Id or seenOwnPets[petId] then
			return
		end
		seenOwnPets[petId] = true
		local pInfo = MS.InspectWorldMobile(petId, pid)
		pInfo.source = srcTag
		diag.ownPets[#diag.ownPets + 1] = pInfo
	end

	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for i = 1, #WindowData.Pets.PetId do
			local pidCand = tonumber(WindowData.Pets.PetId[i]) or 0
			if pidCand > 0 then
				ownPetListCount = ownPetListCount + 1
				AddOwnPetId(pidCand, "WindowData.Pets")
			end
		end
	end
	if PetWindow then
		if type(PetWindow.DockedPetList) == "table" then
			for i = 1, #PetWindow.DockedPetList do
				AddOwnPetId(PetWindow.DockedPetList[i], "PetWindow.Docked")
			end
		end
		if type(PetWindow.SortedPet) == "table" then
			for i = 1, #PetWindow.SortedPet do
				AddOwnPetId(PetWindow.SortedPet[i], "PetWindow.Sorted")
			end
		end
	end
	if OverheadText and type(OverheadText.ActiveIdList) == "table" then
		for mobId in pairs(OverheadText.ActiveIdList) do
			local isOwn = (PetWindow and PetWindow.IsPet and PetWindow.IsPet(mobId))
				or (Artemis and Artemis.TargetFilter and Artemis.TargetFilter.IsOwnPet and Artemis.TargetFilter.IsOwnPet(mobId))
			if isOwn then
				AddOwnPetId(mobId, "OverheadText.OwnPet")
			end
		end
	end
	if MS._LastUnmountedPetId > 0 and not seenOwnPets[MS._LastUnmountedPetId] and not seenMacroIds[MS._LastUnmountedPetId] then
		AddOwnPetId(MS._LastUnmountedPetId, "LastUnmountedPet")
	end

	-- 4. Check Gargoyle Fly / Animal Form buffs
	diag.flyOrAnimalBuff = HasAnyBuffId({ 1054, 1034 }, { "gargoyle fly", "flying", "animal form", "飛行", "アニマルフォーム" }) == true
	if diag.flyOrAnimalBuff then
		diag.mounted = true
		diag.reason  = "騎乗中(YES): 飛行/アニマルフォームバフ有効"
		MS._LastMountDiag = diag
		return diag
	end

	-- 5. Priority 1: Is any macro-referenced mount pet currently standing in the 3D world?
	for i = 1, #diag.macroPetIds do
		local mp = diag.macroPetIds[i]
		if mp.present then
			MS._LastUnmountedPetId = mp.id
			if WindowData then WindowData.MountedObjId = 0 end
			diag.mounted = false
			diag.reason  = string.format(
				"徒歩(NO): マクロ登録ペットが画面内に実在 [%s ID=%d 距離=%dm]",
				(mp.name ~= "" and mp.name or "Pet"),
				mp.id,
				mp.dist
			)
			MS._LastMountDiag = diag
			return diag
		end
	end

	-- 6. Priority 2: Macro-referenced mount pet is despawned (present == false) & Slot25 is active
	--    (Never fooled by house parrots or other non-mount pets in WindowData.Pets!)
	if #diag.macroPetIds > 0 and diag.slot25Id > 0 and diag.slot25Type > 0 then
		local mp0 = diag.macroPetIds[1]
		diag.mounted = true
		diag.reason  = string.format(
			"騎乗中(YES): マクロ登録ペット(ID=%d)が格納されSlot25有効 [slot25=%d type=%d]",
			mp0.id,
			diag.slot25Id,
			diag.slot25Type
		)
		MS._LastMountDiag = diag
		return diag
	end

	-- 7. Priority 3: General macros without explicit pet ID -> check Slot25 (drained refCountMap[25])
	local firstVisibleMountPet = nil
	for i = 1, #diag.ownPets do
		local op = diag.ownPets[i]
		if op.present and op.isMountName and op.dist >= 0 and op.dist <= 18 then
			firstVisibleMountPet = op
			break
		end
	end

	if diag.slot25Id > 0 and diag.slot25Type > 0 then
		diag.mounted = true
		diag.reason  = string.format("騎乗中(YES): Slot25有効 [id=%d type=%d]", diag.slot25Id, diag.slot25Type)
	else
		if WindowData then WindowData.MountedObjId = 0 end
		diag.mounted = false
		if firstVisibleMountPet then
			diag.reason = string.format(
				"徒歩(NO): Slot25空 & 騎乗ペット実在 [%s ID=%d 距離=%dm]",
				(firstVisibleMountPet.name ~= "" and firstVisibleMountPet.name or "Mount"),
				firstVisibleMountPet.id,
				firstVisibleMountPet.dist
			)
		else
			diag.reason = string.format("徒歩(NO): Slot25空 [id=%d type=%d]", diag.slot25Id, diag.slot25Type)
		end
	end

	MS._LastMountDiag = diag
	return diag
end

function MS.DumpMountDebug(doc)
	local diag = MS.InspectMountState(doc)
	local macroPetParts = {}
	for i = 1, #diag.macroPetIds do
		local mp = diag.macroPetIds[i]
		macroPetParts[#macroPetParts + 1] = string.format(
			"%d(%s:実在=%s,dist=%d,hb=%s,ov=%s)",
			mp.id,
			(mp.name ~= "" and mp.name or mp.source or "macro"),
			tostring(mp.present),
			mp.dist,
			tostring(mp.hb),
			tostring(mp.hasOverhead)
		)
	end
	local ownPetParts = {}
	for i = 1, #diag.ownPets do
		local op = diag.ownPets[i]
		ownPetParts[#ownPetParts + 1] = string.format(
			"%d(%s:実在=%s,dist=%d,hb=%s,dock=%s,mount=%s)",
			op.id,
			(op.name ~= "" and op.name or op.source or "pet"),
			tostring(op.present),
			op.dist,
			tostring(op.hb),
			tostring(op.inPetDock),
			tostring(op.isMountName)
		)
	end

	local lines = {
		string.format("=== [Artemis 騎乗判定デバッグ診断] 結果: %s ===", diag.mounted and "騎乗中 (YES -> THEN分岐)" or "徒歩状態 (NO -> ELSE分岐)"),
		string.format("  判定理由 : %s", tostring(diag.reason)),
		string.format("  Slot25   : id=%d, type=%d, staleId=%d, MountedObjId=%d, Followers=%d/%d", diag.slot25Id, diag.slot25Type, diag.staleMountObjId, diag.mountedObjGlobal, diag.followers, diag.maxFollowers),
		string.format("  マクロ内ID: %s", (#macroPetParts > 0) and table.concat(macroPetParts, " | ") or "なし"),
		string.format("  自ペット  : %s", (#ownPetParts > 0) and table.concat(ownPetParts, " | ") or "なし"),
	}

	for i = 1, #lines do
		if TextLogAddEntry then
			pcall(TextLogAddEntry, "Chat", 100, W(lines[i]))
		end
		if Artemis and Artemis.Debug and Artemis.Debug.Log then
			pcall(Artemis.Debug.Log, "MOUNT_DBG", lines[i])
		elseif Debug and Debug.Print then
			pcall(Debug.Print, W(lines[i]))
		end
	end

	-- Also write to logs/artemis_mount_debug.txt for external inspection
	if TextLogCreate and TextLogAddEntry and TextLogSetIncrementalSaving and TextLogSetEnabled then
		pcall(function()
			local logName = "ArtemisMountDbg"
			TextLogCreate(logName, 1)
			TextLogSetEnabled(logName, true)
			TextLogSetIncrementalSaving(logName, true, "logs/artemis_mount_debug.txt")
			for i = 1, #lines do
				TextLogAddEntry(logName, 1, W(lines[i]))
			end
			if TextLogDestroy then TextLogDestroy(logName) end
		end)
	end

	return diag
end

MS.DebugMount = function()
	local selIdx = MS.GetValidSelectedMacroIndex and MS.GetValidSelectedMacroIndex() or nil
	local doc = (selIdx and selIdx > 0 and MS.GetOrLoadDoc) and MS.GetOrLoadDoc(selIdx) or nil
	local diag = MS.DumpMountDebug(doc)
	if NotifyUser then
		NotifyUser(diag.reason, false)
	end
	if MS.RefreshUI then
		MS.RefreshUI()
	end
	return diag
end

function MS.IsPlayerMounted(doc, ifNodeIdx)
	local diag = MS.InspectMountState(doc, ifNodeIdx)
	return diag.mounted == true
end

function MS.EvaluateCondition(node, doc, nodeIdx)
	if not node then return false end
	local ct  = tostring(node.condType or "target_dist_le")
	local val = tonumber(node.val) or 1
	local op  = tonumber(node.op)
	if op == nil then op = 1 end

	local ps  = (WindowData and WindowData.PlayerStatus) or {}
	local pid = tonumber(ps.PlayerId) or 0

	-- 1. Current Target & Party Focus Conditions (including Target Distance & Party Role!)
	if ct == "party_follower" then
		local pm = WindowData and WindowData.PartyMember
		local pCnt = (pm and tonumber(pm.NUM_PARTY_MEMBERS)) or 0
		local leaderId = (pm and tonumber(pm.partyLeaderId)) or 0
		local isFollower = (pCnt > 0 and leaderId > 0 and pid > 0 and leaderId ~= pid)
		return (op == 1) and (isFollower == true) or (not isFollower)
	elseif ct == "party_focus_exists" then
		local hasFocus = (Artemis and Artemis.PartySync and Artemis.PartySync.HasActivePartyFocus and Artemis.PartySync.HasActivePartyFocus()) == true
		return (op == 1) and (hasFocus == true) or (not hasFocus)
	elseif ct == "party_focus_synced" then
		local isSynced = (Artemis and Artemis.PartySync and Artemis.PartySync.IsPartyFocusSynced and Artemis.PartySync.IsPartyFocusSynced()) == true
		return (op == 1) and (isSynced == true) or (not isSynced)
	elseif ct == "target_enemy" then
		local tid, exists = MS.GetCurrentTargetInfo()
		local isEnemy = false
		if exists and tid > 0 and tid ~= pid then
			if Artemis and Artemis.PartySync and Artemis.PartySync.IsEnemyCandidate then
				isEnemy = (Artemis.PartySync.IsEnemyCandidate(tid, false) == true)
			else
				local inParty = (HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(tid)) == true
				local myPet   = (MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(tid)) == true
				local ms      = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[tid]
				local noto    = (ms and tonumber(ms.Notoriety)) or 0
				isEnemy = (not inParty) and (not myPet) and (noto ~= 1 and noto ~= 2 and noto ~= 7)
			end
		end
		return (op == 1) and (isEnemy == true) or (not isEnemy)
	end

	if ct == "target_dist_le" or ct == "target_dist_ge" or ct == "target_exists" or ct == "target_hp_le" or ct == "target_hp_ge" or ct == "target_poison" then
		local tid, exists, dist = MS.GetCurrentTargetInfo()
		if ct == "target_exists" then
			if op == 1 then
				return (exists == true)
			else
				return (not exists)
			end
		end
		if not exists or tid <= 0 then
			return false
		end
		if ct == "target_dist_le" then
			return (dist ~= nil) and (dist <= val)
		elseif ct == "target_dist_ge" then
			return (dist ~= nil) and (dist >= val)
		elseif ct == "target_hp_le" or ct == "target_hp_ge" then
			local curH, maxH = 0, 0
			if tid == pid then
				curH = tonumber(ps.CurrentHealth) or 0
				maxH = tonumber(ps.MaxHealth) or 100
			else
				local ms = (Artemis.DataStore and Artemis.DataStore.GetMobileStatus and Artemis.DataStore.GetMobileStatus(tid))
					or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[tid])
				if ms then
					curH = tonumber(ms.CurrentHealth) or 0
					maxH = tonumber(ms.MaxHealth) or 0
				end
			end
			if maxH <= 0 then return false end
			local pct = (curH * 100.0) / maxH
			if ct == "target_hp_le" then
				return pct <= val
			else
				return pct >= val
			end
		elseif ct == "target_poison" then
			local vState = 0
			if Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileVisualState then
				vState = Artemis.DataStore.GetMobileVisualState(tid)
			elseif tid == pid then
				vState = tonumber(ps.VisualStateId) or 0
			elseif WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[tid] then
				vState = tonumber(WindowData.HealthBarColor[tid].VisualStateId) or 0
			end
			local isPois = (vState == 1)
			if op == 1 then
				return (isPois == true)
			else
				return (not isPois)
			end
		end
	end

	-- 2. Self Vitals
	if ct == "self_hp_le" or ct == "self_hp_ge" then
		local curH = tonumber(ps.CurrentHealth) or 0
		local maxH = math.max(1, tonumber(ps.MaxHealth) or 100)
		local pct  = (curH * 100.0) / maxH
		if ct == "self_hp_le" then
			return (pct <= val)
		else
			return (pct >= val)
		end
	elseif ct == "self_mana_le" or ct == "self_mana_ge" then
		local curM = tonumber(ps.CurrentMana) or 0
		local maxM = math.max(1, tonumber(ps.MaxMana) or 100)
		local pct  = (curM * 100.0) / maxM
		if ct == "self_mana_le" then
			return (pct <= val)
		else
			return (pct >= val)
		end
	elseif ct == "self_mana_raw_ge" then
		return (tonumber(ps.CurrentMana) or 0) >= val
	elseif ct == "self_stam_le" or ct == "self_stam_ge" then
		local curS = tonumber(ps.CurrentStamina) or 0
		local maxS = math.max(1, tonumber(ps.MaxStamina) or 100)
		local pct  = (curS * 100.0) / maxS
		if ct == "self_stam_le" then
			return (pct <= val)
		else
			return (pct >= val)
		end
	end

	-- 3. Self States & Modes
	if ct == "self_poison" then
		local vState = 0
		if Artemis and Artemis.DataStore and Artemis.DataStore.GetPlayerVisualState then
			vState = Artemis.DataStore.GetPlayerVisualState()
		else
			vState = tonumber(ps.VisualStateId) or 0
			if vState == 0 and pid > 0 and WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[pid] then
				vState = tonumber(WindowData.HealthBarColor[pid].VisualStateId) or 0
			end
		end
		local isPois = (vState == 1) or HasAnyBuffId({ 1038 }, { "poison", "毒" })
		if op == 1 then
			return (isPois == true)
		else
			return (not isPois)
		end
	elseif ct == "self_mortal" then
		local vState = 0
		if Artemis and Artemis.DataStore and Artemis.DataStore.GetPlayerVisualState then
			vState = Artemis.DataStore.GetPlayerVisualState()
		else
			vState = tonumber(ps.VisualStateId) or 0
			if vState == 0 and pid > 0 and WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[pid] then
				vState = tonumber(WindowData.HealthBarColor[pid].VisualStateId) or 0
			end
		end
		local isMortal = (vState == 2) or HasAnyBuffId({ 1027 }, { "mortal", "回復不可" })
		if op == 1 then
			return (isMortal == true)
		else
			return (not isMortal)
		end
	elseif ct == "self_paralyze" then
		local isPara = HasAnyBuffId({ 1037, 1107, 1108 }, { "paralyz", "webbing", "麻痺" })
		if op == 1 then
			return (isPara == true)
		else
			return (not isPara)
		end
	elseif ct == "self_warmode" then
		local inWar = (ps.InWarMode == true)
		if op == 1 then
			return (inWar == true)
		else
			return (not inWar)
		end
	elseif ct == "self_mounted" then
		local mounted = MS.IsPlayerMounted(doc, nodeIdx)
		if op == 1 then
			return (mounted == true)
		else
			return (not mounted)
		end
	end

	-- 4. Buff Active / Missing
	if ct == "buff_state" then
		local active = MS.IsBuffActiveByKey(node.buffKey)
		if op == 1 then
			return (active == true)
		else
			return (not active)
		end
	end

	-- 5. Items / Equipped Slot / Followers / Pet HP
	if ct == "item_count_ge" then
		local cnt = MS.CountPlayerItem(node.itemType, node.itemHue)
		return cnt >= val
	elseif ct == "item_count_le" then
		local cnt = MS.CountPlayerItem(node.itemType, node.itemHue)
		return cnt <= val
	elseif ct == "equip_slot" then
		local slot = tonumber(node.slot) or 4
		local hasEq = false
		if pid > 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll[pid] and WindowData.Paperdoll[pid][slot] then
			hasEq = (tonumber(WindowData.Paperdoll[pid][slot].slotId) or 0) > 0
		end
		if op == 1 then
			return (hasEq == true)
		else
			return (not hasEq)
		end
	elseif ct == "followers_le" then
		return (tonumber(ps.Followers) or 0) <= val
	elseif ct == "followers_ge" then
		return (tonumber(ps.Followers) or 0) >= val
	elseif ct == "pet_hp_le" then
		local pets = WindowData and WindowData.Pets and WindowData.Pets.PetId
		if type(pets) ~= "table" then return false end
		for i = 1, #pets do
			local petId = tonumber(pets[i]) or 0
			if petId > 0 then
				local ms = (Artemis.DataStore and Artemis.DataStore.GetMobileStatus and Artemis.DataStore.GetMobileStatus(petId))
					or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[petId])
				if ms and (tonumber(ms.MaxHealth) or 0) > 0 then
					local pct = ((tonumber(ms.CurrentHealth) or 0) * 100.0) / tonumber(ms.MaxHealth)
					if pct <= val then
						return true
					end
				end
			end
		end
		return false
	end

	return false
end

----------------------------------------------------------------
-- 4. Flowchart Structure Analysis & 2-Stage Nesting Validation
----------------------------------------------------------------
function MS.HasConditionNodes(doc)
	if not doc or type(doc.nodes) ~= "table" then return false end
	for i = 1, #doc.nodes do
		local k = doc.nodes[i] and doc.nodes[i].kind
		if k == "if" or k == "else" or k == "endif" then
			return true
		end
	end
	return false
end

-- [BUG-479] Action 5769 (Auto-Arm WWA) requires synchronous dynamic native TYPE_WEAPON_ABILITY(1/2)
-- emission because UOSA.exe's UserActionUseWeaponAbility blocks non-mouse-click Lua calls via guard [+0x5c2].
local function IsAutoWwaActionNode(node)
	if not node or (node.kind ~= nil and node.kind ~= "action") then
		return false
	end
	if (tonumber(node.actId) or 0) == 5769 then
		return true
	end
	if type(node.speech) == "string" and string.find(node.speech, "HotbarSystem.ArmWhirlwindAttack", 1, true) ~= nil then
		return true
	end
	return false
end

-- [BUG-489] Actions 5766 / 5767 / 5768 (Fukiya / Ninja Belt) require synchronous dynamic native TYPE_USE_ITEM
-- emission because UOSA.exe's UserActionUseItem (0x00541a30) blocks non-mouse-click Lua calls via guard [+0x5c2].
local function GetNinjaActionNodeInfo(node)
	if not node or (node.kind ~= nil and node.kind ~= "action") then
		return nil, nil
	end
	local aid = tonumber(node.actId) or 0
	local sp = type(node.speech) == "string" and node.speech or ""
	if aid == 5766 or (sp ~= "" and string.find(sp, "HotbarSystem.UseNinjaByDistance", 1, true) ~= nil) then
		local md = tonumber(string.match(sp, "HotbarSystem%.UseNinjaByDistance%(%s*(%d+)%s*%)")) or 4
		return 5766, md
	elseif aid == 5767 or (sp ~= "" and string.find(sp, "HotbarSystem.UseFukiyaTarget", 1, true) ~= nil) then
		return 5767, 4
	elseif aid == 5768 or (sp ~= "" and string.find(sp, "HotbarSystem.UseNinjaBeltTarget", 1, true) ~= nil) then
		return 5768, 4
	end
	return nil, nil
end

local function IsNinjaActionNode(node)
	return GetNinjaActionNodeInfo(node) ~= nil
end

function MS.HasDynamicNativeActionNodes(doc)
	if not doc or type(doc.nodes) ~= "table" then return false end
	for i = 1, #doc.nodes do
		if IsAutoWwaActionNode(doc.nodes[i]) or IsNinjaActionNode(doc.nodes[i]) then
			return true
		end
	end
	return false
end

function MS.ComputeFlowLayout(doc)
	local out = {}
	if not doc or type(doc.nodes) ~= "table" then
		return out, 0
	end
	local stack = {}
	local maxDepth = 0
	local actionOrd = 0

	for i = 1, #doc.nodes do
		local n = doc.nodes[i]
		local k = n and n.kind or "action"
		local curDepth = #stack
		local outerSide = (stack[1] and stack[1].side) or nil
		local innerSide = (stack[2] and stack[2].side) or nil

		if k == "if" then
			local thisDepth = curDepth -- header displayed at enclosing depth (0 or 1)
			local newLevel  = curDepth + 1
			if newLevel > maxDepth then maxDepth = newLevel end
			local info = {
				idx       = i,
				node      = n,
				kind      = "if",
				depth     = thisDepth,
				ifLevel   = newLevel,
				outerSide = outerSide,
				innerSide = innerSide,
				elseIdx   = nil,
				endIdx    = nil,
			}
			out[i] = info
			stack[#stack + 1] = { ifIdx = i, side = "yes", info = info }
		elseif k == "else" then
			local top = stack[#stack]
			local thisDepth = math.max(0, #stack - 1)
			if top then
				top.side = "no"
				top.info.elseIdx = i
			end
			out[i] = {
				idx       = i,
				node      = n,
				kind      = "else",
				depth     = thisDepth,
				ifLevel   = #stack,
				ifIdx     = top and top.ifIdx or nil,
				outerSide = ( #stack >= 2 and stack[1] and stack[1].side ) or nil,
				innerSide = nil,
			}
		elseif k == "endif" then
			local top = stack[#stack]
			local thisDepth = math.max(0, #stack - 1)
			if top then
				top.info.endIdx = i
				stack[#stack] = nil
			end
			out[i] = {
				idx       = i,
				node      = n,
				kind      = "endif",
				depth     = thisDepth,
				ifLevel   = thisDepth + 1,
				ifIdx     = top and top.ifIdx or nil,
				outerSide = ( #stack >= 1 and stack[1] and stack[1].side ) or nil,
				innerSide = nil,
			}
		else
			actionOrd = actionOrd + 1
			out[i] = {
				idx       = i,
				node      = n,
				kind      = "action",
				actionNum = actionOrd,
				depth     = curDepth,
				outerSide = outerSide,
				innerSide = innerSide,
				branchTag = (curDepth >= 2 and innerSide) or (curDepth == 1 and outerSide) or nil,
			}
		end
	end

	return out, maxDepth
end

function MS.ValidateNodes(nodes)
	if type(nodes) ~= "table" then return false, "invalid" end
	local stack = {}
	for i = 1, #nodes do
		local k = nodes[i] and nodes[i].kind or "action"
		if k == "if" then
			if #stack >= MS.MAX_BRANCH_DEPTH then
				return false, "max_depth_exceeded"
			end
			stack[#stack + 1] = { hasElse = false }
		elseif k == "else" then
			local top = stack[#stack]
			if not top or top.hasElse then
				return false, "unmatched_else"
			end
			top.hasElse = true
		elseif k == "endif" then
			if #stack == 0 then
				return false, "unmatched_endif"
			end
			stack[#stack] = nil
		end
	end
	if #stack ~= 0 then
		return false, "unclosed_if"
	end
	return true, nil
end

-- Depth at insertion cursor (after node `afterIdx`; 0 = before all or at end? Note: 0 means append at end -> depth 0!)
function MS.GetDepthAfterNode(doc, afterIdx)
	if not doc or not doc.nodes or #doc.nodes == 0 then return 0 end
	if not afterIdx or afterIdx <= 0 or afterIdx >= #doc.nodes then
		return 0
	end
	local depth = 0
	for i = 1, afterIdx do
		local k = doc.nodes[i] and doc.nodes[i].kind
		if k == "if" then
			depth = depth + 1
		elseif k == "endif" then
			depth = math.max(0, depth - 1)
		end
	end
	return depth
end

----------------------------------------------------------------
-- 5. Serialization & Persistence (Chunked ASCII in DataStore)
----------------------------------------------------------------
function MS.SerializeDoc(doc)
	if not doc then return "" end
	local parts = {}
	parts[#parts + 1] = string.format(
		"H:%d:%d:%d:%d",
		tonumber(doc.customTileType) or 0,
		tonumber(doc.customTileHue) or 0,
		tonumber(doc.repeatCount) or 2,
		tonumber(doc.customIconId) or 0
	)
	local nodes = doc.nodes or {}
	for i = 1, #nodes do
		local n = nodes[i]
		if n then
			if n.kind == "if" then
				parts[#parts + 1] = string.format(
					"I:%s:%s:%d:%s:%d:%d:%s:%d",
					EscapeToken(n.condType or "target_dist_le"),
					tostring(tonumber(n.val) or 1),
					tonumber(n.op) or 1,
					EscapeToken(n.buffKey or ""),
					tonumber(n.itemType) or 0,
					tonumber(n.itemHue) or -1,
					EscapeToken(n.itemName or ""),
					tonumber(n.slot) or 4
				)
			elseif n.kind == "else" then
				parts[#parts + 1] = "E"
			elseif n.kind == "endif" then
				parts[#parts + 1] = "F"
			else
				parts[#parts + 1] = string.format(
					"A:%d:%d:%d:%d:%d:%s:%d:%d:%s",
					tonumber(n.actType) or 0,
					tonumber(n.actId) or 0,
					tonumber(n.iconId) or 0,
					tonumber(n.targetType) or 0,
					tonumber(n.targetId) or 0,
					tostring(tonumber(n.delay) or 0),
					tonumber(n.itemType) or 0,
					tonumber(n.itemHue) or 0,
					EscapeToken(n.speech or "")
				)
			end
		end
	end
	return table.concat(parts, ";")
end

function MS.DeserializeDoc(raw)
	if type(raw) ~= "string" or raw == "" then return nil end
	local doc = {
		ver            = 1,
		customTileType = 0,
		customTileHue  = 0,
		customIconId   = 0,
		repeatCount    = 2,
		nodes          = {},
	}
	local recs = SplitByChar(raw, ";")
	for i = 1, #recs do
		local rec = recs[i]
		if rec ~= "" then
			local f = SplitByChar(rec, ":")
			local tag = f[1]
			if tag == "H" then
				doc.customTileType = tonumber(f[2]) or 0
				doc.customTileHue  = tonumber(f[3]) or 0
				doc.repeatCount    = math.max(MS.MIN_REPEAT_COUNT, math.min(MS.MAX_REPEAT_COUNT, math.floor(tonumber(f[4]) or MS.MIN_REPEAT_COUNT)))
				doc.customIconId   = tonumber(f[5]) or 0
			elseif tag == "I" then
				doc.nodes[#doc.nodes + 1] = {
					kind     = "if",
					condType = UnescapeToken(f[2] or "target_dist_le"),
					val      = tonumber(f[3]) or 1,
					op       = tonumber(f[4]) or 1,
					buffKey  = UnescapeToken(f[5] or "consecrate"),
					itemType = tonumber(f[6]) or 0,
					itemHue  = tonumber(f[7]) or -1,
					itemName = UnescapeToken(f[8] or ""),
					slot     = tonumber(f[9]) or 4,
				}
			elseif tag == "E" then
				doc.nodes[#doc.nodes + 1] = { kind = "else" }
			elseif tag == "F" then
				doc.nodes[#doc.nodes + 1] = { kind = "endif" }
			elseif tag == "A" then
				local loadedType   = tonumber(f[2]) or 0
				local loadedId     = tonumber(f[3]) or 0
				local loadedIcon   = tonumber(f[4]) or 0
				local loadedSpeech = UnescapeToken(f[10] or "")
				-- Auto-heal legacy speech steps saved when TYPE_SPEECH was nil (actType=0, actId=51)
				if loadedType <= 0 and loadedSpeech ~= "" and SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_SAY then
					loadedType = SystemData.UserAction.TYPE_SPEECH_SAY
					if loadedId == 51 then loadedId = 0 end
					if loadedIcon <= 0 then loadedIcon = 620 end
				end
				if loadedSpeech ~= "" and Artemis and Artemis.SmartTarget and Artemis.SmartTarget.MatchActionIdFromSpeech then
					local stId = Artemis.SmartTarget.MatchActionIdFromSpeech(loadedSpeech)
					if stId then
						loadedId = stId
						local stDef = Artemis.SmartTarget.ACTION_DEFS and Artemis.SmartTarget.ACTION_DEFS[stId]
						if stDef and stDef.iconId and (loadedIcon <= 0 or loadedIcon == 622) then
							loadedIcon = stDef.iconId
						end
					end
				end
				local isItemStep = SystemData and SystemData.UserAction and (
					loadedType == SystemData.UserAction.TYPE_USE_ITEM
					or loadedType == SystemData.UserAction.TYPE_USE_OBJECTTYPE
				)
				local loadedItemType = isItemStep and (tonumber(f[8]) or 0) or 0
				local loadedItemHue  = isItemStep and (tonumber(f[9]) or 0) or 0
				doc.nodes[#doc.nodes + 1] = {
					kind       = "action",
					actType    = loadedType,
					actId      = loadedId,
					iconId     = loadedIcon,
					targetType = tonumber(f[5]) or 0,
					targetId   = tonumber(f[6]) or 0,
					delay      = tonumber(f[7]) or 0,
					itemType   = loadedItemType,
					itemHue    = loadedItemHue,
					speech     = loadedSpeech,
				}
			end
		end
	end
	local ok = MS.ValidateNodes(doc.nodes)
	if not ok then
		-- Strip invalid branch markers defensively if corrupted
		local cleaned = {}
		for i = 1, #doc.nodes do
			if doc.nodes[i].kind == "action" then
				cleaned[#cleaned + 1] = doc.nodes[i]
			end
		end
		doc.nodes = cleaned
	end
	return doc
end

local function SaveChunkedKey(prefix, rawStr)
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.SaveNumber or not DS.SaveString then return end
	rawStr = tostring(rawStr or "")
	local prevCnt = tonumber(DS.LoadNumber(prefix .. "_N", 0)) or 0
	if rawStr == "" then
		DS.SaveNumber(prefix .. "_N", 0)
		for c = 1, prevCnt do
			if DS.DeleteSetting then
				DS.DeleteSetting(prefix .. "_" .. tostring(c))
			else
				DS.SaveString(prefix .. "_" .. tostring(c), "")
			end
		end
		return
	end
	local totalLen = string.len(rawStr)
	local nChunks  = math.ceil(totalLen / MS.CHUNK_LEN)
	DS.SaveNumber(prefix .. "_N", nChunks)
	for c = 1, nChunks do
		local s = (c - 1) * MS.CHUNK_LEN + 1
		local e = math.min(totalLen, c * MS.CHUNK_LEN)
		DS.SaveString(prefix .. "_" .. tostring(c), string.sub(rawStr, s, e))
	end
	for c = nChunks + 1, prevCnt do
		if DS.DeleteSetting then
			DS.DeleteSetting(prefix .. "_" .. tostring(c))
		else
			DS.SaveString(prefix .. "_" .. tostring(c), "")
		end
	end
end

local function LoadChunkedKey(prefix)
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.LoadNumber or not DS.LoadString then return nil end
	local nChunks = tonumber(DS.LoadNumber(prefix .. "_N", 0)) or 0
	if nChunks <= 0 then return nil end
	local buf = {}
	for c = 1, nChunks do
		buf[c] = tostring(DS.LoadString(prefix .. "_" .. tostring(c), "") or "")
	end
	local joined = table.concat(buf, "")
	return (joined ~= "") and joined or nil
end

MS.HeaderCache = MS.HeaderCache or {}

function MS.PeekSavedHeader(macroId, macroIndex)
	macroId = tonumber(macroId) or 0
	if macroId <= 0 then return nil end
	local cached = MS.HeaderCache[macroId]
	if cached ~= nil then
		return (cached ~= false) and cached or nil
	end

	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.LoadString then
		return nil
	end

	local chunk1 = DS.LoadString("Artemis_Mac_Id_" .. tostring(macroId) .. "_1", "")
	if (not chunk1 or chunk1 == "") and UserActionMacroGetName then
		local barId = StaticMacroBarId()
		local mIdx  = tonumber(macroIndex) or (MacroSystemGetMacroIndexById and tonumber(MacroSystemGetMacroIndexById(macroId))) or 0
		if mIdx > 0 then
			local nameUtf8 = WToUtf8(UserActionMacroGetName(barId, mIdx))
			if nameUtf8 ~= "" then
				local namePrefix = SafeNameKeyPrefix(nameUtf8)
				if namePrefix ~= "" then
					chunk1 = DS.LoadString(namePrefix .. "_1", "")
				end
			end
		end
	end

	if type(chunk1) == "string" and chunk1 ~= "" then
		local tt, th, _, cid = string.match(chunk1, "^H:(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+)")
		if tt then
			local hdr = {
				customTileType = tonumber(tt) or 0,
				customTileHue  = tonumber(th) or 0,
				customIconId   = tonumber(cid) or 0,
			}
			MS.HeaderCache[macroId] = hdr
			return hdr
		end
	end

	MS.HeaderCache[macroId] = false
	return nil
end

function MS.SaveDoc(macroId, macroNameUtf8, doc)
	macroId = tonumber(macroId) or 0
	if macroId <= 0 or not doc then return end
	MS.DocsById[macroId] = doc
	MS.HeaderCache[macroId] = {
		customTileType = tonumber(doc.customTileType) or 0,
		customTileHue  = tonumber(doc.customTileHue) or 0,
		customIconId   = tonumber(doc.customIconId) or 0,
	}
	local raw = MS.SerializeDoc(doc)
	SaveChunkedKey("Artemis_Mac_Id_" .. tostring(macroId), raw)
	if macroNameUtf8 and macroNameUtf8 ~= "" then
		local nameKey = SafeNameKeyPrefix(macroNameUtf8)
		MS.DocsByName[macroNameUtf8] = doc
		if nameKey ~= "" then
			SaveChunkedKey(nameKey, raw)
		end
	end
end

function MS.DeleteSavedDoc(macroId, macroNameUtf8)
	macroId = tonumber(macroId) or 0
	if macroId > 0 then
		MS.DocsById[macroId] = nil
		MS.HeaderCache[macroId] = false
		SaveChunkedKey("Artemis_Mac_Id_" .. tostring(macroId), "")
	end
	if macroNameUtf8 and macroNameUtf8 ~= "" then
		MS.DocsByName[macroNameUtf8] = nil
		local nameKey = SafeNameKeyPrefix(macroNameUtf8)
		if nameKey ~= "" then
			SaveChunkedKey(nameKey, "")
		end
	end
end

----------------------------------------------------------------
-- 6. Native C++ Macro Step Inspection & Compilation Bridge
----------------------------------------------------------------
MS.InternalMacroPredicates = MS.InternalMacroPredicates or {}

function MS.RegisterInternalMacroPredicate(id, fn)
	if type(id) == "string" and id ~= "" and type(fn) == "function" then
		MS.InternalMacroPredicates[id] = fn
	end
end

function MS.UnregisterInternalMacroPredicate(id)
	if type(id) == "string" then
		MS.InternalMacroPredicates[id] = nil
	end
end

-- Check 5 compliant safe wrappers (never pass 0-return C++ APIs directly into tonumber)
local function SafeActType(hb, sl, sub)
	if not UserActionGetType then return 0 end
	local ok, v = pcall(UserActionGetType, hb, sl, sub or 0)
	return (ok and tonumber(v)) or 0
end

local function SafeActId(hb, sl, sub)
	if not UserActionGetId then return 0 end
	local ok, v = pcall(UserActionGetId, hb, sl, sub or 0)
	return (ok and tonumber(v)) or 0
end

local function SafeActIconId(hb, sl, sub)
	if not UserActionGetIconId then return 0 end
	local ok, v = pcall(UserActionGetIconId, hb, sl, sub or 0)
	return (ok and tonumber(v)) or 0
end

-- Legacy obsolete runners: NEVER locked by IsInternalRunnerMacro; deletable in Audit Cleanup (BUG-399)
local LEGACY_OBSOLETE_RUNNER_NAMES = {
	["MAFB_CUR"]             = true,
	["MAFB_LST"]             = true,
	["CombatAI_Auto"]        = true,
	["SpellCombo_Auto"]      = true,
	["SpellCombo_Gate_Auto"] = true,
	["PotionCombo_Auto"]     = true,
	["SpellTiming_Single"]   = true,
	["SpellTiming_Preset"]   = true,
}

local LUA_SCRIPT_KEYWORDS = {
	["if"] = true, ["local"] = true, ["for"] = true, ["while"] = true,
	["repeat"] = true, ["return"] = true, ["function"] = true, ["do"] = true,
	["end"] = true, ["not"] = true, ["and"] = true, ["or"] = true,
	["true"] = true, ["false"] = true, ["nil"] = true,
}

function MS.IsLegacyObsoleteRunnerName(nameUtf8)
	if type(nameUtf8) ~= "string" or nameUtf8 == "" then
		return false
	end
	local trimmed = string.gsub(nameUtf8, "^%s*(.-)%s*$", "%1")
	if LEGACY_OBSOLETE_RUNNER_NAMES[trimmed] == true then
		return true
	end
	if string.find(trimmed, "^RG_Wrap_") then
		return true
	end
	return false
end

function MS.IsInternalRunnerMacroName(nameUtf8)
	if type(nameUtf8) ~= "string" or nameUtf8 == "" then
		return false
	end
	local trimmed = string.gsub(nameUtf8, "^%s*(.-)%s*$", "%1")
	if MS.IsLegacyObsoleteRunnerName(trimmed) then
		return false
	end
	if trimmed == "StandbyGate_Auto" then
		return (Artemis and Artemis.RG ~= nil) == true
	end
	if trimmed == "NinjaBelt_Auto" then
		return (Artemis and Artemis.NinjaBeltCrafter ~= nil) == true
	end
	if trimmed == "AttackAll_Shared" then
		return (Artemis and Artemis.SmartTarget ~= nil) == true
	end
	if string.find(trimmed, "^__Artemis") or string.find(trimmed, "^SmartTarget_") then
		return true
	end
	return false
end

function MS.ScanHotbarMacroPlacements()
	local placements = {}
	local barId      = StaticMacroBarId()
	local refType    = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_MACRO_REFERENCE) or 96
	local seenBars   = {}
	local barList    = {}

	local function addBar(hid)
		hid = tonumber(hid)
		if not hid or hid <= 0 or seenBars[hid] then return end
		if hid == barId or hid == 96 or hid >= 4900 then return end
		if HotbarSystem and HotbarSystem.IsInternalTempHotbar and HotbarSystem.IsInternalTempHotbar(hid) then
			return
		end
		if not (SystemData and SystemData.Hotbar and SystemData.Hotbar[hid]) then
			return
		end
		seenBars[hid] = true
		barList[#barList + 1] = hid
	end

	if SystemData and SystemData.Hotbar then
		local ids = SystemData.Hotbar.HotbarIds
		if type(ids) == "table" then
			for i = 1, #ids do
				addBar(ids[i])
			end
		end
		for k, _ in pairs(SystemData.Hotbar) do
			if type(k) == "number" then
				addBar(k)
			end
		end
	end
	for hid = 1, 50 do
		if not seenBars[hid] and DoesWindowNameExist("Hotbar" .. tostring(hid)) then
			addBar(hid)
		end
	end
	table.sort(barList)

	for i = 1, #barList do
		local hid = barList[i]
		for slot = 1, 12 do
			local hasSlot = true
			if HotbarHasItem then
				local okHas, hv = pcall(HotbarHasItem, hid, slot)
				hasSlot = (okHas and hv == true)
			end
			if hasSlot then
				local aType = SafeActType(hid, slot, 0)
				if aType == refType then
					local mId = SafeActId(hid, slot, 0)
					if mId > 0 then
						local arr = placements[mId]
						if not arr then
							arr = {}
							placements[mId] = arr
						end
						arr[#arr + 1] = { hotbarId = hid, slot = slot }
					end
				end
			end
		end
	end

	for _, arr in pairs(placements) do
		if #arr > 1 then
			table.sort(arr, function(a, b)
				if a.hotbarId ~= b.hotbarId then
					return a.hotbarId < b.hotbarId
				end
				return a.slot < b.slot
			end)
		end
	end
	return placements
end

function MS.InspectScriptCommand(cmdUtf8)
	if type(cmdUtf8) ~= "string" then
		return "ok", nil
	end
	local trimmed = string.gsub(cmdUtf8, "^%s*(.-)%s*$", "%1")
	if trimmed == "" then
		return "ok", nil
	end
	local low = string.lower(trimmed)
	local body = nil
	if string.sub(low, 1, 7) == "script " then
		body = string.sub(trimmed, 8)
	elseif string.sub(low, 1, 8) == "/script " then
		body = string.sub(trimmed, 9)
	else
		return "ok", nil
	end
	body = string.gsub(body, "^%s*(.-)%s*$", "%1")
	if body == "" then
		return "ok", nil
	end
	local path = string.match(body, "^([A-Za-z_][%w_%.%:]-)%s*%(")
	if not path or path == "" then
		return "ok", nil
	end
	local firstSeg = string.match(path, "^([A-Za-z_][%w_]*)")
	if not firstSeg or LUA_SCRIPT_KEYWORDS[firstSeg] then
		return "ok", nil
	end
	-- Walk _G using rawget ONLY (zero metatable side effects, zero execution)
	local normalized = string.gsub(path, ":", ".")
	local cur = _G
	for seg in string.gmatch(normalized, "[^%.]+") do
		if type(cur) ~= "table" then
			return "dead", path
		end
		cur = rawget(cur, seg)
		if cur == nil then
			return "dead", path
		end
	end
	if type(cur) == "function" then
		return "ok", path
	end
	if type(cur) == "table" then
		local mt = getmetatable(cur)
		if type(mt) == "table" and type(rawget(mt, "__call")) == "function" then
			return "ok", path
		end
	end
	return "dead", path
end

function MS.IsInternalRunnerMacro(macroIndex, placementsMap)
	local barId = StaticMacroBarId()
	local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, macroIndex)
	if not nameW or nameW == L"" then return false end
	local nameUtf8 = WToUtf8(nameW)
	local trimmed  = string.gsub(nameUtf8, "^%s*(.-)%s*$", "%1")

	-- Legacy obsolete runners are ALWAYS deletable / visible to audit (never locked)
	if MS.IsLegacyObsoleteRunnerName(trimmed) then
		return false
	end

	-- AttackAll_Auto / ArcaneEquip_Auto / WWA_Auto / NinjaRange_Auto / Fukiya_Auto / ShurikenBelt_Auto / BandageSelf_Auto / BandageTarget_Auto: protected ONLY while placed on at least 1 hotbar
	if trimmed == "AttackAll_Auto" or trimmed == "ArcaneEquip_Auto" or trimmed == "WWA_Auto"
		or trimmed == "NinjaRange_Auto" or trimmed == "Fukiya_Auto" or trimmed == "ShurikenBelt_Auto"
		or trimmed == "BandageSelf_Auto" or trimmed == "BandageTarget_Auto" then
		local mId = SafeActId(barId, macroIndex, 0)
		local pMap = placementsMap or (MS.AuditData and MS.AuditData.placements)
		if not pMap then
			pMap = MS.ScanHotbarMacroPlacements()
		end
		local arr = (mId > 0 and pMap and pMap[mId]) or nil
		return (arr ~= nil and #arr > 0)
	end

	if MS.IsInternalRunnerMacroName(trimmed) then
		return true
	end

	if MS.InternalMacroPredicates then
		for _, fn in pairs(MS.InternalMacroPredicates) do
			if type(fn) == "function" then
				local okM, hidden = pcall(fn, macroIndex, nameW)
				if okM and hidden == true then
					return true
				end
			end
		end
	end
	return false
end

function MS.InvalidateAuditCache()
	MS.AuditDirty = true
end

local AUDIT_CAT_PRIORITY = {
	dead_script   = 1,
	legacy_auto   = 2,
	unregistered  = 3,
	placed        = 4,
	active_system = 5,
}

function MS.RunMacroAudit()
	local barId      = StaticMacroBarId()
	local placements = MS.ScanHotbarMacroPlacements()
	local num        = (MacroSystemGetNumMacros and tonumber(MacroSystemGetNumMacros())) or 0

	local items   = {}
	local byId    = {}
	local byIndex = {}
	local counts  = {
		total         = 0,
		totalUser     = 0,
		placedUser    = 0,
		unregUser     = 0,
		deadScript    = 0,
		legacyAuto    = 0,
		deadLegacy    = 0,
		unregOnly     = 0,
		candidates    = 0,
		protected     = 0,
		activeSystem  = 0,
	}

	local seenValidIds = {}

	for mIdx = 1, num do
		local macroId  = SafeActId(barId, mIdx, 0)
		local nameW    = (UserActionMacroGetName and UserActionMacroGetName(barId, mIdx)) or L""
		local nameUtf8 = WToUtf8(nameW)
		local nameTrim = string.gsub(nameUtf8, "^%s*(.-)%s*$", "%1")
		local dispName = (nameTrim ~= "") and nameTrim or ("#" .. tostring(mIdx))

		local plList      = (macroId > 0 and placements[macroId]) or nil
		local placedCount = plList and #plList or 0

		local bindW       = (UserActionMacroGetBinding and UserActionMacroGetBinding(barId, mIdx)) or L""
		local keybindText = (bindW ~= L"") and WToUtf8(bindW) or ""
		local hasKeybind  = (keybindText ~= "")

		local isActiveSys = MS.IsInternalRunnerMacro(mIdx, placements)
		local isLegacyRunner = MS.IsLegacyObsoleteRunnerName(nameTrim)
			or (nameTrim == "AttackAll_Auto" and placedCount == 0)
			or (nameTrim == "ArcaneEquip_Auto" and placedCount == 0)
			or (nameTrim == "WWA_Auto" and placedCount == 0)
			or (nameTrim == "NinjaRange_Auto" and placedCount == 0)
			or (nameTrim == "Fukiya_Auto" and placedCount == 0)
			or (nameTrim == "ShurikenBelt_Auto" and placedCount == 0)
			or (nameTrim == "BandageSelf_Auto" and placedCount == 0)
			or (nameTrim == "BandageTarget_Auto" and placedCount == 0)
			or (nameTrim == "StandbyGate_Auto" and not (Artemis and Artemis.RG))
			or (nameTrim == "NinjaBelt_Auto" and not (Artemis and Artemis.NinjaBeltCrafter))
			or (nameTrim == "AttackAll_Shared" and not (Artemis and Artemis.SmartTarget))

		-- Zero-side-effect dead script detection across native steps & flowchart nodes
		local deadSymbol    = nil
		local hasArtemisRun = false
		local numSteps = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
		if not isActiveSys and numSteps > 0 then
			for s = 1, numSteps do
				if UserActionIsSpeechType and UserActionIsSpeechType(barId, mIdx, s) and UserActionSpeechGetText then
					local okSp, spW = pcall(UserActionSpeechGetText, barId, mIdx, s)
					if okSp and spW and spW ~= L"" then
						local spUtf8 = WToUtf8(spW)
						local st, sym = MS.InspectScriptCommand(spUtf8)
						if st == "dead" then
							deadSymbol = sym
							break
						end
						if string.find(spUtf8, "^%s*/?script%s+ArtemisMacro%.Run%(") then
							hasArtemisRun = true
						end
					end
				end
			end
			if not deadSymbol and hasArtemisRun then
				local doc = (macroId > 0 and MS.DocsById and MS.DocsById[macroId]) or MS.GetOrLoadDoc(mIdx)
				if doc and doc.nodes then
					for k = 1, #doc.nodes do
						local nd = doc.nodes[k]
						if nd and nd.kind == "action" and type(nd.speech) == "string" and nd.speech ~= "" then
							local st, sym = MS.InspectScriptCommand(nd.speech)
							if st == "dead" then
								deadSymbol = sym
								break
							end
						end
					end
				end
			end
		end

		-- Strict priority: active_system > dead_script > legacy_auto > placed > unregistered
		local category = "unregistered"
		if isActiveSys then
			category = "active_system"
		elseif deadSymbol ~= nil then
			category = "dead_script"
		elseif isLegacyRunner then
			category = "legacy_auto"
		elseif placedCount > 0 then
			category = "placed"
		else
			category = "unregistered"
		end

		local placementText = ""
		if placedCount > 0 then
			local parts = {}
			local lim = math.min(placedCount, 3)
			for p = 1, lim do
				parts[#parts + 1] = string.format("HB%d-%d", plList[p].hotbarId, plList[p].slot)
			end
			placementText = table.concat(parts, ", ")
			if placedCount > 3 then
				placementText = placementText .. string.format(" +%d", placedCount - 3)
			end
		end

		local item = {
			macroIndex    = mIdx,
			macroId       = macroId,
			name          = dispName,
			rawName       = nameTrim,
			category      = category,
			isActiveSys   = isActiveSys,
			isLegacy      = isLegacyRunner,
			deadSymbol    = deadSymbol,
			placements    = plList or {},
			placedCount   = placedCount,
			placementText = placementText,
			hasKeybind    = hasKeybind,
			keybindText   = keybindText,
			numSteps      = numSteps,
		}

		items[#items + 1] = item
		byIndex[mIdx]     = item
		if macroId > 0 then
			byId[macroId] = item
			if not isActiveSys then
				seenValidIds[macroId] = true
			end
		end

		counts.total = counts.total + 1
		if isActiveSys then
			counts.activeSystem = counts.activeSystem + 1
			counts.protected    = counts.protected + 1
		else
			counts.totalUser = counts.totalUser + 1
			if placedCount > 0 then
				counts.placedUser = counts.placedUser + 1
			else
				counts.unregUser = counts.unregUser + 1
			end
			if category == "dead_script" then
				counts.deadScript = counts.deadScript + 1
				counts.deadLegacy = counts.deadLegacy + 1
				counts.candidates = counts.candidates + 1
			elseif category == "legacy_auto" then
				counts.legacyAuto = counts.legacyAuto + 1
				counts.deadLegacy = counts.deadLegacy + 1
				counts.candidates = counts.candidates + 1
			elseif category == "unregistered" then
				counts.unregOnly  = counts.unregOnly + 1
				counts.candidates = counts.candidates + 1
			elseif category == "placed" then
				counts.protected  = counts.protected + 1
			end
		end
	end

	-- Prune stale or now-protected selections
	if MS.AuditSelectedIds then
		for mId, _ in pairs(MS.AuditSelectedIds) do
			if not seenValidIds[mId] then
				MS.AuditSelectedIds[mId] = nil
			end
		end
	end

	table.sort(items, function(a, b)
		local pa = AUDIT_CAT_PRIORITY[a.category] or 9
		local pb = AUDIT_CAT_PRIORITY[b.category] or 9
		if pa ~= pb then return pa < pb end
		return a.macroIndex < b.macroIndex
	end)

	local result = {
		items      = items,
		byId       = byId,
		byIndex    = byIndex,
		placements = placements,
		counts     = counts,
		scannedAt  = NowSec(),
	}
	MS.AuditData  = result
	MS.AuditDirty = false
	return result
end

function MS.EnsureAuditData(force)
	if force or MS.AuditDirty or not MS.AuditData or (NowSec() - (MS.AuditData.scannedAt or 0)) > 2.0 then
		return MS.RunMacroAudit()
	end
	return MS.AuditData
end

function MS.GetAuditFilteredItems(cat)
	local audit = MS.EnsureAuditData(false)
	local out   = {}
	cat = cat or MS.AuditCategory or "candidates"
	if not audit or not audit.items then return out end
	for i = 1, #audit.items do
		local it = audit.items[i]
		if cat == "candidates" then
			if it.category == "dead_script" or it.category == "legacy_auto" or it.category == "unregistered" then
				out[#out + 1] = it
			end
		elseif cat == "dead_legacy" then
			if it.category == "dead_script" or it.category == "legacy_auto" then
				out[#out + 1] = it
			end
		elseif cat == "unreg_only" then
			if it.category == "unregistered" then
				out[#out + 1] = it
			end
		elseif cat == "protected" then
			if it.category == "placed" or it.category == "active_system" then
				out[#out + 1] = it
			end
		end
	end
	return out
end

function MS.CountAuditSelected()
	local n = 0
	if MS.AuditSelectedIds then
		for _, v in pairs(MS.AuditSelectedIds) do
			if v == true then n = n + 1 end
		end
	end
	return n
end

function MS.SelectAuditDeadAndLegacy()
	local audit = MS.EnsureAuditData(false)
	if not audit or not audit.items then return end
	local added = 0
	for i = 1, #audit.items do
		local it = audit.items[i]
		if it and it.macroId > 0 and not it.isActiveSys
			and (it.category == "dead_script" or it.category == "legacy_auto")
			and it.placedCount == 0 and not it.hasKeybind then
			if not MS.AuditSelectedIds[it.macroId] then
				MS.AuditSelectedIds[it.macroId] = true
				added = added + 1
			end
		end
	end
	NotifyUser(string.format("未配置・キー未設定の廃止/旧自動マクロ %d 件を選択しました。", added), false)
	MS.RefreshUI()
end

function MS.SelectAuditUnregisteredNoKey()
	local audit = MS.EnsureAuditData(false)
	if not audit or not audit.items then return end
	local added = 0
	for i = 1, #audit.items do
		local it = audit.items[i]
		if it and it.macroId > 0 and not it.isActiveSys
			and it.category == "unregistered"
			and it.placedCount == 0 and not it.hasKeybind then
			if not MS.AuditSelectedIds[it.macroId] then
				MS.AuditSelectedIds[it.macroId] = true
				added = added + 1
			end
		end
	end
	NotifyUser(string.format("ホットバー未登録・キー未設定マクロ %d 件を追加選択しました。", added), false)
	MS.RefreshUI()
end

function MS.ClearAuditSelection()
	MS.AuditSelectedIds = {}
	MS.RefreshUI()
end

function MS.ExecuteAuditBulkDelete(targetIds)
	if type(targetIds) ~= "table" or #targetIds == 0 then
		return 0
	end
	local barId      = StaticMacroBarId()
	local placements = MS.ScanHotbarMacroPlacements()
	local deleted    = 0

	for i = 1, #targetIds do
		local macroId = tonumber(targetIds[i]) or 0
		if macroId > 0 and MacroSystemGetMacroIndexById then
			local mIdx = tonumber(MacroSystemGetMacroIndexById(macroId)) or 0
			local num  = (MacroSystemGetNumMacros and tonumber(MacroSystemGetNumMacros())) or 0
			if mIdx > 0 and mIdx <= num and not MS.IsInternalRunnerMacro(mIdx, placements) then
				local mName = WToUtf8(UserActionMacroGetName(barId, mIdx))
				if mName == "" then mName = "#" .. tostring(mIdx) end

				local bndW = UserActionMacroGetBinding and UserActionMacroGetBinding(barId, mIdx)
				if bndW and bndW ~= L"" and UserActionMacroUpdateBinding then
					pcall(UserActionMacroUpdateBinding, barId, mIdx, L"")
				end
				pcall(MS.DeleteSavedDoc, macroId, mName)
				MacroSystemDeleteMacroItem(mIdx)
				if HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot then
					pcall(HotbarSystem.UpdateMacroReferenceSlot, macroId)
				end
				MS.AuditSelectedIds[macroId] = nil
				deleted = deleted + 1
			end
		end
	end

	-- Mandatory post-delete sync: re-sync RG StandbyGate_Auto embedded macroIndex if present
	if Artemis and Artemis.RG and type(Artemis.RG.EnsureRunnerMacro) == "function" then
		pcall(Artemis.RG.EnsureRunnerMacro)
	end

	MS.AuditSelectedIds = {}
	MS.RunMacroAudit()
	MS.SelectedMacroId  = 0
	MS.SelectedMacroIdx = 1
	MS.GetValidSelectedMacroIndex()
	MS.RefreshUI()

	NotifyUser(string.format("不要マクロ %d 件を安全に削除しました。", deleted), false)
	return deleted
end

function MS.ConfirmAuditBulkDelete()
	local audit = MS.EnsureAuditData(false)
	if not audit or not audit.byId then return end

	local targetIds  = {}
	local cntDead    = 0
	local cntLegacy  = 0
	local cntUnreg   = 0
	local cntPlaced  = 0
	local cntKeybind = 0

	for mId, sel in pairs(MS.AuditSelectedIds) do
		if sel == true then
			local it = audit.byId[mId]
			if it and not it.isActiveSys then
				targetIds[#targetIds + 1] = mId
				if it.category == "dead_script" then
					cntDead = cntDead + 1
				elseif it.category == "legacy_auto" then
					cntLegacy = cntLegacy + 1
				elseif it.category == "unregistered" then
					cntUnreg = cntUnreg + 1
				end
				if it.placedCount > 0 then
					cntPlaced = cntPlaced + 1
				end
				if it.hasKeybind then
					cntKeybind = cntKeybind + 1
				end
			end
		end
	end

	if #targetIds == 0 then
		NotifyUser("削除するマクロを選択してください。", true)
		return
	end

	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local lines = {}
	if isEn then
		lines[#lines + 1] = string.format("Delete %d selected macro(s) from this character?", #targetIds)
		lines[#lines + 1] = string.format("Breakdown: Dead %d / Legacy %d / Unregistered %d", cntDead, cntLegacy, cntUnreg)
		if cntPlaced > 0 or cntKeybind > 0 then
			lines[#lines + 1] = string.format("WARNING: Includes %d placed on hotbar and %d with direct keybinds!", cntPlaced, cntKeybind)
		end
		lines[#lines + 1] = "Hotbar references to other surviving macros remain safely intact."
	else
		lines[#lines + 1] = string.format("選択した %d 件のマクロをこのキャラから削除しますか？", #targetIds)
		lines[#lines + 1] = string.format("内訳: 廃止関数 %d件 / 旧自動 %d件 / 未登録 %d件", cntDead, cntLegacy, cntUnreg)
		if cntPlaced > 0 or cntKeybind > 0 then
			lines[#lines + 1] = string.format("※注意: ホットバー配置済 %d件・キー直結 %d件が含まれています！", cntPlaced, cntKeybind)
		end
		lines[#lines + 1] = "※他のマクロのホットバー配置・共有マクロ一覧には影響しません。"
	end
	local bodyStr = table.concat(lines, "\n")

	if UO_StandardDialog and UO_StandardDialog.CreateDialog then
		local dlgWin = "ArtemisMacroAuditDeleteConfirmDialog"
		if DoesWindowNameExist(dlgWin) then
			DestroyWindow(dlgWin)
		end
		if UO_StandardDialog.DialogData then
			UO_StandardDialog.DialogData[dlgWin] = nil
		end
		UO_StandardDialog.CreateDialog({
			windowName = "ArtemisMacroAuditDeleteConfirm",
			title      = W("不要マクロの一括削除"),
			body       = W(bodyStr),
			buttons    = {
				{
					textTid  = UO_StandardDialog.TID_OKAY,
					callback = function() MS.ExecuteAuditBulkDelete(targetIds) end,
				},
				{ textTid = UO_StandardDialog.TID_CANCEL },
			},
		})
	else
		MS.ExecuteAuditBulkDelete(targetIds)
	end
end

function MS.ReadNativeStep(macroIndex, subIndex)
	local barId   = StaticMacroBarId()
	local actType = UserActionGetType(barId, macroIndex, subIndex) or 0
	local actId   = UserActionGetId(barId, macroIndex, subIndex) or 0
	local iconId  = UserActionGetIconId(barId, macroIndex, subIndex) or 0
	local tgtType = 0
	local tgtId   = 0
	if actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID then
		tgtType = SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID
		tgtId   = (UserActionGetTargetId and tonumber(UserActionGetTargetId(barId, macroIndex, subIndex))) or 0
	elseif HotbarSystem and HotbarSystem.HasTargetTypeSupport and HotbarSystem.HasTargetTypeSupport(barId, macroIndex, subIndex) then
		tgtType = HotbarSystem.GetEffectiveTargetType(barId, macroIndex, subIndex) or 0
		if tgtType == SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID and HotbarSystem.GetEffectiveTargetId then
			tgtId = HotbarSystem.GetEffectiveTargetId(barId, macroIndex, subIndex) or 0
		end
	elseif UserActionHasTargetType and UserActionHasTargetType(barId, macroIndex, subIndex) then
		tgtType = UserActionGetTargetType(barId, macroIndex, subIndex) or 0
		if tgtType == SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID and UserActionGetTargetId then
			tgtId = UserActionGetTargetId(barId, macroIndex, subIndex) or 0
		end
	end

	local delayVal = 0
	if actType == SystemData.UserAction.TYPE_DELAY then
		local rawDelay = UserActionDelayGetDelay and tonumber(UserActionDelayGetDelay(barId, macroIndex, subIndex)) or 0
		delayVal = (rawDelay and rawDelay > 0) and rawDelay or 0.5
	end

	local speechStr = ""
	if UserActionIsSpeechType and UserActionIsSpeechType(barId, macroIndex, subIndex) and UserActionSpeechGetText then
		speechStr = WToUtf8(UserActionSpeechGetText(barId, macroIndex, subIndex))
	end
	if speechStr ~= "" and Artemis and Artemis.SmartTarget and Artemis.SmartTarget.MatchActionIdFromSpeech then
		local stId = Artemis.SmartTarget.MatchActionIdFromSpeech(speechStr)
		if stId then
			actId = stId
			local stDef = Artemis.SmartTarget.ACTION_DEFS and Artemis.SmartTarget.ACTION_DEFS[stId]
			if stDef and stDef.iconId then
				iconId = stDef.iconId
			end
		end
	end
	if actType == SystemData.UserAction.TYPE_SPEECH_USER_COMMAND and speechStr ~= "" then
		local hId = tonumber(string.match(speechStr, "^%s*script%s+HandleSingleLeftClkTarget%(%s*(%d+)%s*%)"))
		if hId and hId > 0 and (actId == 56 or (actId >= 4000 and actId <= 4008)) then
			actType   = SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID
			tgtType   = SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID
			tgtId     = hId
			speechStr = ""
		end
	end

	local itemType, itemHue = 0, 0
	if actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
		if UserActionUseObjectTypeGetObjectTypeHue then
			local ot, oh = UserActionUseObjectTypeGetObjectTypeHue(actId)
			itemType = tonumber(ot) or 0
			itemHue  = tonumber(oh) or 0
		end
		if itemType <= 0 and WindowData and WindowData.ObjectTypeQuantity then
			local wasReg = (WindowData.ObjectTypeQuantity[actId] ~= nil)
			if not wasReg and RegisterWindowData then
				pcall(RegisterWindowData, WindowData.ObjectTypeQuantity.Type, actId)
			end
			local inf = WindowData.ObjectTypeQuantity[actId]
			if inf then
				itemType = tonumber(inf.objectType) or itemType
				itemHue  = tonumber(inf.hueId) or itemHue
			end
			local usedByHb = (HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[actId] ~= nil)
			if not wasReg and not usedByHb and UnregisterWindowData then
				pcall(UnregisterWindowData, WindowData.ObjectTypeQuantity.Type, actId)
			end
		end
	elseif actType == SystemData.UserAction.TYPE_USE_ITEM and actId > 0 and WindowData and WindowData.ObjectInfo then
		local wasReg = (WindowData.ObjectInfo[actId] ~= nil)
		if not wasReg and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, actId)
		end
		local inf = WindowData.ObjectInfo[actId]
		if inf then
			itemType = tonumber(inf.objectType) or 0
			itemHue  = tonumber(inf.hueId) or 0
		end
		local canUnreg = (not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(actId))
		local usedByHb = (HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[actId] ~= nil)
		if not wasReg and canUnreg and not usedByHb and UnregisterWindowData then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, actId)
		end
	end

	return {
		kind       = "action",
		actType    = actType,
		actId      = actId,
		iconId     = iconId,
		targetType = tgtType,
		targetId   = tgtId,
		delay      = delayVal,
		speech     = speechStr,
		itemType   = itemType,
		itemHue    = itemHue,
	}
end

function MS.GetOrLoadDoc(macroIndex)
	if not macroIndex or macroIndex <= 0 then return nil, 0 end
	local barId   = StaticMacroBarId()
	local macroId = tonumber(UserActionGetId(barId, macroIndex, 0)) or 0
	if macroId <= 0 then return nil, 0 end

	if MS.DocsById[macroId] then
		return MS.DocsById[macroId], macroId
	end

	local nameUtf8 = WToUtf8(UserActionMacroGetName(barId, macroIndex))
	local raw = LoadChunkedKey("Artemis_Mac_Id_" .. tostring(macroId))
	if not raw and nameUtf8 ~= "" then
		local nameKey = SafeNameKeyPrefix(nameUtf8)
		if nameKey ~= "" then
			raw = LoadChunkedKey(nameKey)
		end
	end

	if raw then
		local loaded = MS.DeserializeDoc(raw)
		if loaded then
			MS.DocsById[macroId] = loaded
			return loaded, macroId
		end
	end

	-- Import existing vanilla C++ macro steps 1..N automatically
	local repCnt = (UserActionMacroGetRepeatCount and tonumber(UserActionMacroGetRepeatCount(barId, macroIndex))) or 2
	if repCnt < 2 then repCnt = 2 end
	local doc = {
		ver            = 1,
		customTileType = 0,
		customTileHue  = 0,
		customIconId   = 0,
		repeatCount    = repCnt,
		nodes          = {},
	}

	local numActions = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 0
	for s = 1, numActions do
		local step = MS.ReadNativeStep(macroIndex, s)
		-- Skip stale runner wrapper if any
		if not (s == 1 and step.actType == SystemData.UserAction.TYPE_SPEECH_USER_COMMAND and string.find(step.speech or "", "^script ArtemisMacro%.Run%(")) then
			doc.nodes[#doc.nodes + 1] = step
		end
	end

	MS.DocsById[macroId] = doc
	return doc, macroId
end

function MS.GetCustomTileArt(macroId)
	macroId = tonumber(macroId) or 0
	if macroId <= 0 then return nil end
	local doc = MS.DocsById[macroId] or MS.PeekSavedHeader(macroId, nil)
	if doc and (tonumber(doc.customTileType) or 0) > 0 then
		return {
			objectType = tonumber(doc.customTileType) or 0,
			hueId      = tonumber(doc.customTileHue) or 0,
		}
	end
	return nil
end

function MS.GetEffectiveMacroIconId(macroIndex, doc)
	if not doc and macroIndex and macroIndex > 0 then
		doc = MS.GetOrLoadDoc(macroIndex)
	end
	if doc and (tonumber(doc.customIconId) or 0) > 0 then
		return tonumber(doc.customIconId) or 0
	end
	if macroIndex and macroIndex > 0 then
		return tonumber(UserActionGetIconId(StaticMacroBarId(), macroIndex, 0)) or 0
	end
	return 0
end

local function ComputeNativeMacroCActionId(actType, actId)
	local UA = SystemData and SystemData.UserAction
	if not UA then return actId end
	if actType == UA.TYPE_SPELL
		or actType == UA.TYPE_SKILL
		or actType == UA.TYPE_USE_ITEM
		or actType == UA.TYPE_USE_OBJECTTYPE
		or actType == UA.TYPE_WEAPON_ABILITY
		or actType == UA.TYPE_RACIAL_ABILITY
		or actType == UA.TYPE_INVOKE_VIRTUE
		or actType == UA.TYPE_PLAYER_STATS then
		return actId
	end
	if actId >= 4000 or actId == 50 or actId == 53 or actId == 54 then
		return actId
	end
	return 0
end

function MS.WriteActionNodeToSlot(macroIndex, subIndex, node, isPrecompile)
	local barId   = StaticMacroBarId()
	local actType = tonumber(node.actType) or 0
	local actId   = tonumber(node.actId) or 0
	local iconId  = tonumber(node.iconId) or 0
	if actType <= 0 then return false end

	-- R-01-71: UOSA.exe C++ TYPE_TARGET_BY_OBJECT_ID (0x549420) only responds to an active target cursor
	-- and is a no-op when no target cursor is up. Emit HandleSingleLeftClkTarget(<targetId>) (0x52f4d0)
	-- so it BOTH sets WindowData.CurrentTarget.TargetId when idle AND answers target cursors when active!
	local targetObjId = tonumber(node.targetId) or 0
	if actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID and targetObjId > 0 then
		local effActId = (actId >= 4000 and actId <= 4008) and actId or 56
		if iconId <= 0 then iconId = 638 end
		-- R-01-86: Arg 5 is TargetType (0..4), NEVER iconId (passing iconId causes OOB crash in UserAction::SaveXml 0x0053e7dc)
		UserActionMacroAddNewAction(barId, macroIndex, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, effActId, 0)
		local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or subIndex
		if not actualSlot or actualSlot <= 0 then actualSlot = subIndex end
		if iconId > 0 and UserActionSetIconId then
			pcall(UserActionSetIconId, barId, macroIndex, actualSlot, iconId)
		end
		if UserActionSpeechSetText then
			local cmdW = StringToWString(string.format("script HandleSingleLeftClkTarget(%d)", targetObjId))
			UserActionSpeechSetText(barId, macroIndex, actualSlot, cmdW)
		end
		return true
	end

	-- [BUG-479] Dynamic native expansion for Action 5769 (Auto-Arm WWA):
	-- Emits C++ native TYPE_WEAPON_ABILITY(1/2) when WWA should arm; skips (returns false) when already armed / debounced / unsupported / dead.
	if IsAutoWwaActionNode(node) then
		local slot = (HotbarSystem and HotbarSystem.ResolveAutoWwaNativeSlot)
			and HotbarSystem.ResolveAutoWwaNativeSlot(isPrecompile == true)
			or 0
		if slot == 1 or slot == 2 then
			UserActionMacroAddNewAction(barId, macroIndex, SystemData.UserAction.TYPE_WEAPON_ABILITY, slot, 0)
			local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or subIndex
			if not actualSlot or actualSlot <= 0 then actualSlot = subIndex end
			if UserActionSetIconId then
				pcall(UserActionSetIconId, barId, macroIndex, actualSlot, 890090)
			end
			return true
		end
		return false
	end

	-- [BUG-489] Dynamic native expansion for Actions 5766 / 5767 / 5768 (Fukiya / Ninja Belt):
	-- Emits C++ native TYPE_USE_ITEM(useId) so keyboard hotkeys and macros bypass UserActionUseItem [+0x5c2] guard.
	local ninjaActId, ninjaMaxDist = GetNinjaActionNodeInfo(node)
	if ninjaActId then
		local useId, tgtId = 0, 0
		if HotbarSystem and HotbarSystem.ResolveNinjaNativeUse then
			useId, tgtId = HotbarSystem.ResolveNinjaNativeUse(ninjaActId, ninjaMaxDist, isPrecompile == true)
		end
		if useId and useId > 0 and HotbarSystem and HotbarSystem.EmitNinjaNativeMacroStep then
			local def = HotbarSystem.NINJA_RUNNER_DEFS and HotbarSystem.NINJA_RUNNER_DEFS[ninjaActId]
			local effIcon = (iconId > 0) and iconId or (def and def.iconId) or 890087
			return HotbarSystem.EmitNinjaNativeMacroStep(barId, macroIndex, subIndex, useId, tgtId, effIcon, isPrecompile == true)
		end
		return false
	end

	local cActId = ComputeNativeMacroCActionId(actType, actId)
	if actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
		local oType = tonumber(node.itemType) or tonumber(node.objType) or 0
		local oHue  = tonumber(node.itemHue) or tonumber(node.hueId) or 0
		if oType > 0 then
			local packedId = (oType * 65536) + (oHue % 65536)
			if packedId >= 2147483648 then
				packedId = packedId - 4294967296
			end
			cActId = packedId
		elseif cActId >= 2147483648 then
			cActId = cActId - 4294967296
		elseif cActId == -2147483648 then
			return false
		end
	end
	-- True UOSA.exe C++ signature (0x005537e0, 5 args, appends to macro action vector):
	-- UserActionMacroAddNewAction(hotbarId, macroIndex, actionType, actionId, targetType)
	-- R-01-86: Arg 5 MUST be a valid TargetType (0..4); passing iconId causes OOB crash in UserAction::SaveXml (0x0053e7dc)!
	UserActionMacroAddNewAction(barId, macroIndex, actType, cActId, 0)
	local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or subIndex
	if not actualSlot or actualSlot <= 0 then actualSlot = subIndex end
	if iconId > 0 and UserActionSetIconId then
		pcall(UserActionSetIconId, barId, macroIndex, actualSlot, iconId)
	end

	if actType == SystemData.UserAction.TYPE_DELAY and UserActionDelaySetDelay then
		local d = math.max(0.1, math.min(60.0, tonumber(node.delay) or 0.5))
		UserActionDelaySetDelay(barId, macroIndex, actualSlot, d)
	end

	local speech = node.speech
	if actId == 5209 and Artemis and Artemis.SmartTarget and Artemis.SmartTarget.BuildUserMacroStepCommand
		and not (Artemis.SmartTarget.IsAttackAllRunnerMacroIndex and Artemis.SmartTarget.IsAttackAllRunnerMacroIndex(macroIndex)) then
		local mId = (UserActionGetId and tonumber(UserActionGetId(barId, macroIndex, 0))) or 0
		local _, pNoto, pCnt = Artemis.SmartTarget.ParseCommandText(speech or "")
		speech = Artemis.SmartTarget.BuildUserMacroStepCommand(mId, actualSlot, pNoto, pCnt)
	end
	if speech and speech ~= "" and UserActionSpeechSetText then
		-- BUG-475: Convert double quotes to XML-safe single quotes in Lua `script ` commands
		-- before SanitizeWStringForXml so string arguments (e.g. 25-bit notoString) are never stripped
		local outSpeech = speech
		if string.find(string.lower(outSpeech), "^%s*/?script%s+") then
			outSpeech = string.gsub(outSpeech, '"', "'")
		end
		local safeW = W(outSpeech)
		if Interface and Interface.SanitizeWStringForXml then
			safeW = Interface.SanitizeWStringForXml(safeW)
		end
		UserActionSpeechSetText(barId, macroIndex, actualSlot, safeW)
	elseif (actId >= 5000 or actId == 50 or actId == 53 or actId == 54) and ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[actId] and ActionsWindow.ActionData[actId].callback and UserActionSpeechSetText then
		UserActionSpeechSetText(barId, macroIndex, actualSlot, ActionsWindow.ActionData[actId].callback)
	end

	local tgtType = tonumber(node.targetType) or 0
	if tgtType < 0 or tgtType > 4 then tgtType = 0 end
	if actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID then
		if (tonumber(node.targetId) or 0) > 0 and UserActionSetTargetId then
			pcall(UserActionSetTargetId, barId, macroIndex, actualSlot, tonumber(node.targetId))
		end
		if UserActionSetTargetType then
			pcall(UserActionSetTargetType, barId, macroIndex, actualSlot, SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID)
		end
	elseif tgtType > 0 and HotbarSystem and HotbarSystem.HasTargetTypeSupport and HotbarSystem.HasTargetTypeSupport(barId, macroIndex, actualSlot) then
		HotbarSystem.SetEffectiveTargetType(barId, macroIndex, actualSlot, tgtType)
		if tgtType == SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID and (tonumber(node.targetId) or 0) > 0 then
			HotbarSystem.SetEffectiveTargetId(barId, macroIndex, actualSlot, tonumber(node.targetId))
		end
	elseif tgtType > 0 and UserActionHasTargetType and UserActionHasTargetType(barId, macroIndex, actualSlot) then
		UserActionSetTargetType(barId, macroIndex, actualSlot, tgtType)
		if tgtType == SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID and (tonumber(node.targetId) or 0) > 0 and UserActionSetTargetId then
			UserActionSetTargetId(barId, macroIndex, actualSlot, tonumber(node.targetId))
		end
	end

	return true
end

-- Check if a macro contains C++ opaque actions (Equip/UnEquip/ArmDisarm/Resource) without conditions
local function HasNativeOpaqueStep(doc)
	if not doc or not doc.nodes then return false end
	for i = 1, #doc.nodes do
		local n = doc.nodes[i]
		if n and n.kind == "action" then
			local t = n.actType
			if t == SystemData.UserAction.TYPE_EQUIP_ITEMS
				or t == SystemData.UserAction.TYPE_UNEQUIP_ITEMS
				or t == SystemData.UserAction.TYPE_ARM_DISARM
				or t == SystemData.UserAction.TYPE_TARGET_BY_RESOURCE then
				return true
			end
		end
	end
	return false
end

function MS.CompileMacroToNative(macroIndex, doc, preserveOpaqueNative)
	if not macroIndex or macroIndex <= 0 or not doc then return end
	local barId   = StaticMacroBarId()
	local macroId = tonumber(UserActionGetId(barId, macroIndex, 0)) or 0
	local nameUtf8 = WToUtf8(UserActionMacroGetName(barId, macroIndex))

	-- Persist repeat count aligned to UOSA.exe C++ UserActionMacroSetRepeatCount cap (2..10)
	local repCnt = math.max(MS.MIN_REPEAT_COUNT, math.min(MS.MAX_REPEAT_COUNT, math.floor(tonumber(doc.repeatCount) or MS.MIN_REPEAT_COUNT)))
	doc.repeatCount = repCnt
	if UserActionMacroSetRepeatCount then
		pcall(UserActionMacroSetRepeatCount, barId, macroIndex, repCnt)
	end

	local isCond = MS.HasConditionNodes(doc)
	local isDyn  = isCond or MS.HasDynamicNativeActionNodes(doc)

	-- If non-dynamic and caller explicitly just modified a single C++ opaque configurator, skip wiping opaque slots
	if not isDyn and preserveOpaqueNative and HasNativeOpaqueStep(doc) then
		MS.SaveDoc(macroId, nameUtf8, doc)
		if HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot then
			HotbarSystem.UpdateMacroReferenceSlot(macroId)
		end
		return
	end

	local curNum = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 0
	for s = curNum, 1, -1 do
		UserActionMacroRemoveAction(barId, macroIndex, s)
	end

	if isDyn then
		-- Dynamic Macro (Condition IF or Auto-WWA 5769): Step 1 invokes ArtemisMacro.Run(macroId) synchronously (0.00ms)
		UserActionMacroAddNewAction(
			barId,
			macroIndex,
			SystemData.UserAction.TYPE_SPEECH_USER_COMMAND,
			0,
			0
		)
		local step1Icon = isCond and MS.COND_ICON_ID or 890090
		if not isCond and doc and type(doc.nodes) == "table" then
			for ni = 1, #doc.nodes do
				local nAid = GetNinjaActionNodeInfo(doc.nodes[ni])
				if nAid then
					local nd = HotbarSystem and HotbarSystem.NINJA_RUNNER_DEFS and HotbarSystem.NINJA_RUNNER_DEFS[nAid]
					step1Icon = (nd and nd.iconId) or 890087
					break
				elseif IsAutoWwaActionNode(doc.nodes[ni]) then
					step1Icon = 890090
					break
				end
			end
		end
		if UserActionSetIconId and step1Icon and step1Icon > 0 then
			pcall(UserActionSetIconId, barId, macroIndex, 1, step1Icon)
		end
		local cmdW = StringToWString(string.format("script ArtemisMacro.Run(%d)", macroId))
		UserActionSpeechSetText(barId, macroIndex, 1, cmdW)
		-- Pre-emit initial active branch into slots 2..N (dryRun=true so compile does not consume WWA debounce)
		MS.EmitSegment(macroIndex, macroId, doc, 1, 2, true)
	else
		-- Pure Non-Conditional Macro: 100% native 1:1 C++ steps
		local slot = 0
		for i = 1, #doc.nodes do
			local n = doc.nodes[i]
			if n and n.kind == "action" and (tonumber(n.actType) or 0) > 0 then
				slot = slot + 1
				MS.WriteActionNodeToSlot(macroIndex, slot, n)
			end
		end
	end

	MS.SaveDoc(macroId, nameUtf8, doc)
	if HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot then
		HotbarSystem.UpdateMacroReferenceSlot(macroId)
	end
end

----------------------------------------------------------------
-- 7. Dynamic Runtime Evaluator (2-Stage Branching + Post-Delay Continuation)
----------------------------------------------------------------
MS.LastEvalTrace = MS.LastEvalTrace or {}

function MS.ComputeLiveEvalTrace(doc)
	local trace = {
		branchByIfIdx   = {},
		activeNodes     = {},
		selectedActions = {},
		branchSummaries = {},
	}
	if not doc or not doc.nodes then return trace end
	local layout = MS.ComputeFlowLayout(doc)
	local nodes  = doc.nodes
	local nCount = #nodes
	local idx    = 1
	local activeEnds = {}

	while idx <= nCount do
		if activeEnds[idx] then
			idx = activeEnds[idx] + 1
		else
			local node = nodes[idx]
			local info = layout[idx]
			local kind = node and node.kind or "action"
			trace.activeNodes[idx] = true

			if kind == "if" then
				local passed  = MS.EvaluateCondition(node, doc, idx)
				local elseIdx = info and info.elseIdx
				local endIdx  = (info and info.endIdx) or nCount
				local condStr = MS.FormatConditionSummary(node, false)
				trace.branchByIfIdx[idx] = passed and "yes" or "no"
				if endIdx and nodes[endIdx] then
					trace.activeNodes[endIdx] = true
				end
				if passed then
					trace.branchSummaries[#trace.branchSummaries + 1] = string.format("[成立(YES) ➔ THEN分岐] (%s)", condStr)
					if elseIdx then
						activeEnds[elseIdx] = endIdx
					end
					idx = idx + 1
				else
					if elseIdx then
						trace.activeNodes[elseIdx] = true
						trace.branchSummaries[#trace.branchSummaries + 1] = string.format("[不成立(NO) ➔ ELSE分岐] (%s)", condStr)
						idx = elseIdx + 1
					else
						trace.branchSummaries[#trace.branchSummaries + 1] = string.format("[不成立(NO) ➔ スキップ] (%s)", condStr)
						idx = endIdx + 1
					end
				end
			elseif kind == "else" then
				local ifInfo = info and info.ifIdx and layout[info.ifIdx]
				local endIdx = (ifInfo and ifInfo.endIdx) or nCount
				idx = endIdx + 1
			elseif kind == "endif" then
				idx = idx + 1
			else
				if (tonumber(node.actType) or 0) > 0 then
					trace.selectedActions[#trace.selectedActions + 1] = MS.DescribeActionNode(node)
				end
				idx = idx + 1
			end
		end
	end

	return trace
end

-- Walks `doc.nodes` from `startNodeIdx` and emits winning actions to C++ macro slots starting at `startSubIdx`.
-- If an `IF` node is encountered AFTER a `TYPE_DELAY` step in the same pass, emits `script ArtemisMacro.Cont(...)`
-- so post-delay conditions evaluate fresh post-delay HP/distance/buffs!
function MS.EmitSegment(macroIndex, macroId, doc, startNodeIdx, startSubIdx, isPrecompile)
	local barId = StaticMacroBarId()
	local layout = MS.ComputeFlowLayout(doc)
	local nodes = doc.nodes or {}
	local nCount = #nodes
	local idx = tonumber(startNodeIdx) or 1
	local subIdx = tonumber(startSubIdx) or 2
	local seenDelay = false
	local emitted = 0

	-- Track active `IF` scopes so when we finish a `YES` branch we jump past `ELSE..ENDIF`
	local activeEnds = {} -- map of elseIdx -> endIdx to jump over when taking YES branch

	while idx <= nCount do
		if activeEnds[idx] then
			idx = activeEnds[idx] + 1
		else
			local node = nodes[idx]
			local info = layout[idx]
			local kind = node and node.kind or "action"

			if kind == "if" then
				if seenDelay then
					-- Defer condition evaluation until C++ finishes waiting on the preceding Delay!
					UserActionMacroAddNewAction(
						barId,
						macroIndex,
						SystemData.UserAction.TYPE_SPEECH_USER_COMMAND,
						0,
						0
					)
					local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or subIdx
					if UserActionSetIconId and MS.COND_ICON_ID and MS.COND_ICON_ID > 0 then
						pcall(UserActionSetIconId, barId, macroIndex, actualSlot, MS.COND_ICON_ID)
					end
					local contCmd = StringToWString(string.format("script ArtemisMacro.Cont(%d,%d,%d)", macroId, idx, actualSlot))
					UserActionSpeechSetText(barId, macroIndex, actualSlot, contCmd)
					return emitted + 1
				end

				local passed = MS.EvaluateCondition(node, doc, idx)
				local elseIdx = info and info.elseIdx
				local endIdx  = (info and info.endIdx) or nCount

				if passed then
					if elseIdx then
						activeEnds[elseIdx] = endIdx
					end
					idx = idx + 1
				else
					if elseIdx then
						idx = elseIdx + 1
					else
						idx = endIdx + 1
					end
				end
			elseif kind == "else" then
				-- If reached naturally (without activeEnds jump), shouldn't happen unless resumed inside YES; skip to endif
				local ifInfo = info and info.ifIdx and layout[info.ifIdx]
				local endIdx = (ifInfo and ifInfo.endIdx) or nCount
				idx = endIdx + 1
			elseif kind == "endif" then
				idx = idx + 1
			else
				local dynIsWwa = IsAutoWwaActionNode(node)
				local dynNinjaAid = GetNinjaActionNodeInfo(node)
				if seenDelay and (dynIsWwa or dynNinjaAid ~= nil) then
					-- Defer WWA / Ninja slot evaluation until C++ finishes waiting on the preceding Delay!
					UserActionMacroAddNewAction(
						barId,
						macroIndex,
						SystemData.UserAction.TYPE_SPEECH_USER_COMMAND,
						0,
						0
					)
					local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or subIdx
					local contIcon = 890090
					if dynNinjaAid then
						local nd = HotbarSystem and HotbarSystem.NINJA_RUNNER_DEFS and HotbarSystem.NINJA_RUNNER_DEFS[dynNinjaAid]
						contIcon = (nd and nd.iconId) or 890087
					end
					if UserActionSetIconId then
						pcall(UserActionSetIconId, barId, macroIndex, actualSlot, contIcon)
					end
					local contCmd = StringToWString(string.format("script ArtemisMacro.Cont(%d,%d,%d)", macroId, idx, actualSlot))
					UserActionSpeechSetText(barId, macroIndex, actualSlot, contCmd)
					return emitted + 1
				end
				if MS.WriteActionNodeToSlot(macroIndex, subIdx, node, isPrecompile) then
					subIdx = subIdx + 1
					emitted = emitted + 1
					if node.actType == SystemData.UserAction.TYPE_DELAY and (tonumber(node.delay) or 0) > 0 then
						seenDelay = true
					end
				end
				idx = idx + 1
			end
		end
	end

	-- Guarantee numActions >= 2 so C++ macro runner always advances past Step 1
	local curNum = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 0
	if curNum < 2 then
		UserActionMacroAddNewAction(barId, macroIndex, SystemData.UserAction.TYPE_DELAY, 0, 0)
		local slot2 = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 2
		if UserActionSetIconId then
			pcall(UserActionSetIconId, barId, macroIndex, slot2, 300)
		end
		if UserActionDelaySetDelay then
			UserActionDelaySetDelay(barId, macroIndex, slot2, 0.1)
		end
	end

	return emitted
end

-- R-01-86: Defense-in-depth sanitizer for C++ UserAction targetType (must be 0..4 for UserAction::SaveXml 0x0053e7dc)
function MS.SanitizeAllMacroAndHotbarTargetTypes()
	local rawGet = (Artemis and Artemis.AutoTarget and Artemis.AutoTarget._RawGetTargetType) or UserActionGetTargetType
	local rawSet = (Artemis and Artemis.AutoTarget and Artemis.AutoTarget._RawSetTargetType) or UserActionSetTargetType
	if type(rawGet) ~= "function" then return 0, 0 end

	local fixedCount = 0
	local recompiledCount = 0
	local barId = StaticMacroBarId()
	local numMacros = (MacroSystemGetNumMacros and tonumber(MacroSystemGetNumMacros())) or 0

	for mIdx = 1, numMacros do
		local okRoot, rawRootTT = pcall(rawGet, barId, mIdx, 0)
		local rootTT = okRoot and tonumber(rawRootTT) or 0
		if rootTT < 0 or rootTT > 4 then
			if type(rawSet) == "function" then
				pcall(rawSet, barId, mIdx, 0, 0)
			end
			fixedCount = fixedCount + 1
		end

		local numActs = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
		local needsRecompile = false
		for s = 1, numActs do
			local okG, rawTT = pcall(rawGet, barId, mIdx, s)
			local tt = okG and tonumber(rawTT) or 0
			if tt < 0 or tt > 4 then
				if type(rawSet) == "function" then
					pcall(rawSet, barId, mIdx, s, 0)
				end
				local okG2, rawTT2 = pcall(rawGet, barId, mIdx, s)
				local tt2 = okG2 and tonumber(rawTT2) or 0
				if tt2 < 0 or tt2 > 4 then
					needsRecompile = true
				else
					fixedCount = fixedCount + 1
				end
			end
		end

		if needsRecompile then
			local doc = MS.GetOrLoadDoc(mIdx)
			if doc and doc.nodes then
				for ni = 1, #doc.nodes do
					local nd = doc.nodes[ni]
					if nd and nd.targetType ~= nil then
						local nt = tonumber(nd.targetType) or 0
						if nt < 0 or nt > 4 then nd.targetType = 0 end
					end
				end
				pcall(MS.CompileMacroToNative, mIdx, doc, false)
				recompiledCount = recompiledCount + 1
			end
		end
	end

	local hbIds = SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds
	if type(hbIds) == "table" then
		for i = 1, #hbIds do
			local hbId = tonumber(hbIds[i]) or 0
			if hbId > 0 and hbId ~= barId then
				for slot = 1, 12 do
					local okT, aType = true, 1
					if UserActionGetType then
						okT, aType = pcall(UserActionGetType, hbId, slot, 0)
					end
					if okT and (tonumber(aType) or 0) > 0 then
						local okG, rawTT = pcall(rawGet, hbId, slot, 0)
						local tt = okG and tonumber(rawTT) or 0
						if tt < 0 or tt > 4 then
							if type(rawSet) == "function" then
								pcall(rawSet, hbId, slot, 0, 0)
							end
							fixedCount = fixedCount + 1
						end
					end
				end
			end
		end
	end

	return fixedCount, recompiledCount
end
if Artemis then
	Artemis.SanitizeAllMacroAndHotbarTargetTypes = MS.SanitizeAllMacroAndHotbarTargetTypes
end

function MS.Run(macroId)
	macroId = tonumber(macroId) or 0
	if macroId <= 0 or not MacroSystemGetMacroIndexById then return end
	local macroIndex = MacroSystemGetMacroIndexById(macroId)
	if not macroIndex or macroIndex <= 0 then return end

	local doc = MS.GetOrLoadDoc(macroIndex)
	if not doc then return end

	local barId = StaticMacroBarId()
	local curNum = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 0
	for s = curNum, 2, -1 do
		UserActionMacroRemoveAction(barId, macroIndex, s)
	end

	MS.LastEvalTrace[macroId] = MS.ComputeLiveEvalTrace(doc)
	MS.EmitSegment(macroIndex, macroId, doc, 1, 2)
end

function MS.Cont(macroId, resumeNodeIdx, contSubIdx)
	macroId = tonumber(macroId) or 0
	resumeNodeIdx = tonumber(resumeNodeIdx) or 1
	if macroId <= 0 or not MacroSystemGetMacroIndexById then return end
	local macroIndex = MacroSystemGetMacroIndexById(macroId)
	if not macroIndex or macroIndex <= 0 then return end

	local doc = MS.GetOrLoadDoc(macroIndex)
	if not doc then return end

	local barId = StaticMacroBarId()
	local curNum = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 1
	local startSlot = math.max((tonumber(contSubIdx) or curNum) + 1, curNum + 1)

	MS.EmitSegment(macroIndex, macroId, doc, resumeNodeIdx, startSlot)
end

----------------------------------------------------------------
-- 8. Human-Readable Action Names, Target Labels & Rich Tooltips
----------------------------------------------------------------
function MS.ResolveItemName(objType, fallbackSpeech, itemId)
	objType = tonumber(objType) or 0
	itemId  = tonumber(itemId) or 0
	if itemId > 0 and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId] then
		local inf = WindowData.ObjectInfo[itemId]
		if inf.name and inf.name ~= L"" and inf.name ~= "" then
			local nm = SanitizeSingleLineUtf8(WToUtf8(inf.name))
			if nm ~= "" then return nm end
		end
	end
	for i = 1, #MS.ITEM_PRESETS do
		if MS.ITEM_PRESETS[i].type == objType then
			return MS.ITEM_PRESETS[i].name
		end
	end
	for i = 1, #MS.ICON_TILEART_PRESETS do
		if MS.ICON_TILEART_PRESETS[i].type == objType then
			return MS.ICON_TILEART_PRESETS[i].name
		end
	end
	if Artemis.Agents and Artemis.Agents.ResolveItemName and objType > 0 then
		local nm = Artemis.Agents.ResolveItemName(objType)
		if nm and nm ~= "" and not string.find(nm, "^Item #") then
			return nm
		end
	end
	if objType > 0 and GetStringFromTid then
		local tid = (objType < 16384) and (1020000 + objType) or (1095256 + (objType - 16384))
		local ws = GetStringFromTid(tid)
		if ws and ws ~= L"" then
			local nm = SanitizeSingleLineUtf8(WToUtf8(ws))
			if nm ~= "" then return nm end
		end
	end
	if fallbackSpeech and fallbackSpeech ~= "" then
		return fallbackSpeech
	end
	return (objType > 0) and string.format("アイテム (Type:%d)", objType) or "アイテム使用"
end

function MS.GetTargetShortLabel(targetType)
	targetType = tonumber(targetType) or 0
	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	if not TT then return "標準" end
	if targetType == TT.TARGETTYPE_SELF then
		return "自分"
	elseif targetType == TT.TARGETTYPE_CURRENT then
		return "現在の敵"
	elseif targetType == TT.TARGETTYPE_CURSOR then
		return "カーソル"
	elseif targetType == TT.TARGETTYPE_OBJECT_ID then
		return "指定ID"
	end
	return "標準"
end

function MS.IsSpeechActionType(t)
	t = tonumber(t) or 0
	local UA = SystemData and SystemData.UserAction
	if not UA or t <= 0 then return false end
	return t == UA.TYPE_SPEECH_SAY
		or t == UA.TYPE_SPEECH_EMOTE
		or t == UA.TYPE_SPEECH_WHISPER
		or t == UA.TYPE_SPEECH_YELL
		or t == UA.TYPE_SPEECH_USER_COMMAND
end

function MS.IsEditableFreeSpeechAction(t, id)
	if not MS.IsSpeechActionType(t) then
		return false
	end
	id = tonumber(id) or 0
	if id >= 4000 or id == 50 or id == 53 or id == 54 then
		local aData = ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[id]
		if aData and aData.callback then
			local UA = SystemData and SystemData.UserAction
			-- Preset Say actions (5100..5155) have editWindow="Text" and CAN be customized if user clicks [内容編集],
			-- whereas internal "script ..." commands should not auto-prompt on drop.
			if UA and t == UA.TYPE_SPEECH_USER_COMMAND then
				return false
			end
		end
		return false
	end
	return true
end

function MS.CanNodeHaveTarget(node)
	if not node or node.kind ~= "action" then return false end
	local t  = tonumber(node.actType) or 0
	local id = tonumber(node.actId) or 0
	if t == SystemData.UserAction.TYPE_DELAY
		or t == SystemData.UserAction.TYPE_TOGGLE_WAR_MODE
		or t == SystemData.UserAction.TYPE_TOGGLE_ALWAYS_RUN
		or t == SystemData.UserAction.TYPE_BANDAGE_SELF
		or t == SystemData.UserAction.TYPE_BANDAGE_SELECTED_TARGET
		or t == SystemData.UserAction.TYPE_WEAPON_ABILITY
		or t == SystemData.UserAction.TYPE_EQUIP_ITEMS
		or t == SystemData.UserAction.TYPE_UNEQUIP_ITEMS
		or t == SystemData.UserAction.TYPE_ARM_DISARM then
		return false
	end
	if MS.IsSpeechActionType(t) then
		return false
	end
	if t == SystemData.UserAction.TYPE_SPELL and SpellsInfo and SpellsInfo.SpellsData then
		for _, sp in pairs(SpellsInfo.SpellsData) do
			if sp.id == id then
				return not sp.notarget
			end
		end
		return true
	end
	if t == SystemData.UserAction.TYPE_SKILL then
		if id == 46 or id == 32 or id == 56 or id == 38 or id == 21 or id == 47 then
			return false
		end
		return true
	end
	if t == SystemData.UserAction.TYPE_USE_ITEM
		or t == SystemData.UserAction.TYPE_USE_OBJECTTYPE
		or t == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		return true
	end
	return false
end

function MS.IsTargetClickCatalogAction(actId)
	actId = tonumber(actId) or 0
	return actId == 5207
		or actId == 5156
		or actId == 5736
		or (actId >= 5500 and actId <= 5514)
		or (actId >= 5600 and actId <= 5611)
		or (actId >= 5800 and actId <= 5867)
end

function MS.DescribeActionNode(node)
	if not node then return "不明なアクション" end
	local t  = tonumber(node.actType) or 0
	local id = tonumber(node.actId) or 0

	if t == SystemData.UserAction.TYPE_DELAY then
		return string.format("待機 (Delay): %.1f 秒", tonumber(node.delay) or 0.5)
	end

	-- Resolve catalog actions safely via ActionsWindow.ResolveActionData so built-in IDs < 4000
	-- (such as 51 on Speech/All Kill or 54 on Delay) NEVER collide with ActionData[51] ("錨をおろす")!
	if ActionsWindow then
		local aData, resolvedId = nil, id
		if ActionsWindow.ResolveActionData then
			aData, resolvedId = ActionsWindow.ResolveActionData(t, id, node.speech, node.iconId)
			resolvedId = tonumber(resolvedId) or id
		else
			if id >= 4000 and ActionsWindow.GetActionDataForID then
				aData = ActionsWindow.GetActionDataForID(id)
			end
			if not aData and ActionsWindow.GetActionDataForType and t ~= SystemData.UserAction.TYPE_SPELL and t ~= SystemData.UserAction.TYPE_SKILL and t ~= SystemData.UserAction.TYPE_USE_ITEM and t ~= SystemData.UserAction.TYPE_USE_OBJECTTYPE and t ~= SystemData.UserAction.TYPE_WEAPON_ABILITY then
				aData = ActionsWindow.GetActionDataForType(t)
			end
		end
		if aData then
			local title = ""
			if ActionsWindow.GetDisplayTitleUtf8 then
				title = SanitizeSingleLineUtf8(ActionsWindow.GetDisplayTitleUtf8(resolvedId, aData))
			elseif aData.nameTid and aData.nameTid ~= 0 and GetStringFromTid then
				title = SanitizeSingleLineUtf8(WToUtf8(FormatProperly and FormatProperly(GetStringFromTid(aData.nameTid)) or GetStringFromTid(aData.nameTid)))
			elseif aData.nameString and aData.nameString ~= L"" then
				title = SanitizeSingleLineUtf8(WToUtf8(aData.nameString))
			end

			if MS.IsTargetClickCatalogAction(resolvedId) then
				local sp = tostring(node.speech or "")
				local objIdStr = string.match(sp, "HandleSingleLeftClkTarget%(%s*(%d+)%s*%)")
					or string.match(sp, "DragSlotDropObjectToObjectAtIndex%(%s*(%d+)")
					or string.match(sp, "DragSlotDropObjectToObject%(%s*(%d+)%s*%)")
				if objIdStr and (tonumber(objIdStr) or 0) > 0 then
					return (title ~= "" and title or "対象アクション") .. string.format(" (登録ID:%s)", objIdStr)
				end
				local tStr, hStr = string.match(sp, "Actions%.TargetByType%(%s*(%d+)%s*,%s*(%d+)%s*%)")
				if tStr and (tonumber(tStr) or 0) > 0 then
					return (title ~= "" and title or "種類ターゲット") .. string.format(" (Type:%s/Hue:%s)", tStr, hStr or "0")
				end
				return (title ~= "" and title or "対象アクション") .. " (未登録 - [内容編集]で対象選択)"
			elseif t == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID or resolvedId == 56 or (resolvedId >= 4000 and resolvedId <= 4008) then
				local tidVal = tonumber(node.targetId) or 0
				if tidVal > 0 then
					return (title ~= "" and title or "登録対象をターゲット") .. string.format(" (登録ID:%d)", tidVal)
				end
				return (title ~= "" and title or "登録対象をターゲット") .. " (未登録 - [内容編集]で対象選択)"
			end

			if MS.IsSpeechActionType(t)
				and (resolvedId < 5000 or not aData.callback or (aData.callback and WToUtf8(aData.callback) ~= (node.speech or "")))
				and not (resolvedId >= 5000 and string.find(node.speech or "", "^script "))
				and node.speech and node.speech ~= "" then
				local spShort = Utf8Truncate(SanitizeSingleLineUtf8(node.speech), 22, "..")
				return (title ~= "" and (title .. ": ") or "発言: ") .. spShort
			end
			if title ~= "" then
				return title
			end
		end
	end

	if t == SystemData.UserAction.TYPE_SPELL then
		if GetAbilityData and GetStringFromTid then
			local _, _, tid = GetAbilityData(id)
			if tid and tid ~= 0 then
				local nm = SanitizeSingleLineUtf8(WToUtf8(GetStringFromTid(tid)))
				if nm ~= "" then return nm end
			end
		end
		if SpellsInfo and SpellsInfo.SpellsData then
			for _, sInfo in pairs(SpellsInfo.SpellsData) do
				if sInfo and tonumber(sInfo.id) == id and sInfo.name and sInfo.name ~= "" then
					return SanitizeSingleLineUtf8(tostring(sInfo.name))
				end
			end
		end
		return string.format("呪文 (ID:%d)", id)
	elseif t == SystemData.UserAction.TYPE_SKILL then
		if WindowData and WindowData.SkillList and WindowData.SkillList[id] and WindowData.SkillList[id].skillName then
			local nm = SanitizeSingleLineUtf8(WToUtf8(WindowData.SkillList[id].skillName))
			if nm ~= "" then return "スキル: " .. nm end
		end
		if WindowData and WindowData.SkillsCSV and GetStringFromTid then
			for _, row in pairs(WindowData.SkillsCSV) do
				if type(row) == "table" and tonumber(row.ServerId) == id and row.NameTid then
					local nm = SanitizeSingleLineUtf8(WToUtf8(GetStringFromTid(row.NameTid)))
					if nm ~= "" then return "スキル: " .. nm end
				end
			end
		end
		return string.format("スキル #%d", id)
	elseif t == SystemData.UserAction.TYPE_WEAPON_ABILITY then
		local label = (id == 1) and "プライマリ特技 (Primary)" or "セカンダリ特技 (Secondary)"
		return label
	elseif t == SystemData.UserAction.TYPE_RACIAL_ABILITY then
		if GetAbilityData and GetStringFromTid then
			local _, _, rTid = GetAbilityData(tonumber(node.iconId) or id)
			if rTid and rTid ~= 0 then
				local nm = SanitizeSingleLineUtf8(WToUtf8(GetStringFromTid(rTid)))
				if nm ~= "" then return nm end
			end
		end
		return string.format("種族特技 (ID:%d)", id)
	elseif t == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		if ItemProperties and ItemProperties.VirtueData and ItemProperties.VirtueData[id] and ItemProperties.VirtueData[id].nameTid then
			return "徳: " .. SanitizeSingleLineUtf8(WToUtf8(GetStringFromTid(ItemProperties.VirtueData[id].nameTid)))
		end
		return string.format("徳の発動 #%d", id)
	elseif t == SystemData.UserAction.TYPE_USE_OBJECTTYPE or t == SystemData.UserAction.TYPE_USE_ITEM then
		local nt = tonumber(node.itemType) or 0
		local oType = (nt > 0) and nt or ((t == SystemData.UserAction.TYPE_USE_OBJECTTYPE) and id or 0)
		local itemId = (t == SystemData.UserAction.TYPE_USE_ITEM) and id or 0
		return "使用: " .. SanitizeSingleLineUtf8(MS.ResolveItemName(oType, node.speech, itemId))
	elseif SystemData.UserAction.TYPE_PLAYER_STATS and t == SystemData.UserAction.TYPE_PLAYER_STATS then
		return string.format("ステータス表示 (ID:%d)", id)
	elseif node.speech and node.speech ~= "" then
		return "コマンド: " .. Utf8Truncate(SanitizeSingleLineUtf8(node.speech), 24, "..")
	end

	return string.format("アクション (Type:%d / ID:%d)", t, id)
end

-- Populates rich flowchart & 2-stage branching specification into ItemProperties label arrays!
function MS.PopulateMacroTooltip(macroIndex, labelText, labelColors)
	if not macroIndex or macroIndex <= 0 or not labelText or not labelColors then
		return false
	end
	local barId = StaticMacroBarId()
	local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, macroIndex)
	if not nameW or nameW == L"" then
		return false
	end

	local doc = MS.GetOrLoadDoc(macroIndex)
	local isCond = MS.HasConditionNodes(doc)

	-- 1. Macro Name Title
	local n = #labelText + 1
	labelText[n]   = nameW
	labelColors[n] = (ItemProperties and ItemProperties.TITLE_COLOR) or { r = 255, g = 215, b = 80 }

	-- 2. Branching Specification Header (Explicitly documents the 2-stage nesting specification!)
	n = n + 1
	if isCond then
		labelText[n]   = W("◆ 条件分岐マクロ 【仕様: 最大2段ネスト分岐】")
		labelColors[n] = { r = 96, g = 220, b = 255 }
	else
		labelText[n]   = W("● 標準マクロ （最大2段の条件分岐IFに対応）")
		labelColors[n] = { r = 168, g = 190, b = 216 }
	end

	-- 3. Macro Direct Keybind & Repeat Status
	local macroBindW = UserActionMacroGetBinding and UserActionMacroGetBinding(barId, macroIndex) or L""
	local repOn      = UserActionMacroGetRepeatEnabled and UserActionMacroGetRepeatEnabled(barId, macroIndex)
	local rawRepCnt  = (doc and tonumber(doc.repeatCount)) or (UserActionMacroGetRepeatCount and tonumber(UserActionMacroGetRepeatCount(barId, macroIndex))) or MS.MIN_REPEAT_COUNT
	local repCnt     = math.max(MS.MIN_REPEAT_COUNT, math.min(MS.MAX_REPEAT_COUNT, math.floor(rawRepCnt)))
	if (macroBindW and macroBindW ~= L"") or repOn then
		local metaParts = {}
		if macroBindW and macroBindW ~= L"" then
			metaParts[#metaParts + 1] = "マクロキー: " .. WToUtf8(macroBindW)
		end
		if repOn then
			metaParts[#metaParts + 1] = string.format("繰り返し: ON (%d回)", repCnt)
		end
		n = n + 1
		labelText[n]   = W(table.concat(metaParts, "  |  "))
		labelColors[n] = { r = 250, g = 204, b = 86 }
	end

	-- 3.5. Hotbar Placement & Dead-Script Audit Status (BUG-399)
	local aItem = MS.AuditData and MS.AuditData.byIndex and MS.AuditData.byIndex[macroIndex]
	if aItem then
		if aItem.placedCount > 0 then
			n = n + 1
			labelText[n]   = W("配置先: " .. aItem.placementText)
			labelColors[n] = { r = 134, g = 239, b = 172 }
		elseif aItem.hasKeybind then
			n = n + 1
			labelText[n]   = W("配置先: ホットバー未登録（キー直結あり）")
			labelColors[n] = { r = 250, g = 204, b = 86 }
		else
			n = n + 1
			labelText[n]   = W("配置先: ホットバー未登録")
			labelColors[n] = { r = 148, g = 163, b = 184 }
		end
		if aItem.deadSymbol then
			n = n + 1
			labelText[n]   = W("警告: 未定義関数 " .. tostring(aItem.deadSymbol) .. "()")
			labelColors[n] = { r = 248, g = 113, b = 113 }
		elseif aItem.category == "legacy_auto" then
			n = n + 1
			labelText[n]   = W("種別: 旧バージョン自動生成ランナー（削除可）")
			labelColors[n] = { r = 251, g = 146, b = 60 }
		end
	end

	-- 4. Top-to-Bottom Flowchart Steps Preview
	local nodes = (doc and doc.nodes) or {}
	if #nodes == 0 then
		n = n + 1
		labelText[n]   = W("（ステップ未登録 — マクロスタジオで追加）")
		labelColors[n] = { r = 148, g = 163, b = 184 }
	else
		local layout = MS.ComputeFlowLayout(doc)
		local maxLines = 14
		local shown = 0
		for i = 1, #nodes do
			local inf  = layout[i]
			local node = nodes[i]
			if inf and node and node.kind ~= "endif" then
				shown = shown + 1
				if shown > maxLines then
					n = n + 1
					labelText[n]   = W(string.format("… 他 %d ステップ", #nodes - i + 1))
					labelColors[n] = { r = 148, g = 163, b = 184 }
					break
				end

				local pad = ""
				if inf.depth == 1 then
					pad = "  "
				elseif inf.depth >= 2 then
					pad = "    "
				end

				if node.kind == "if" then
					local lvStr = (inf.ifLevel >= 2) and "IF(2段)" or "IF(1段)"
					n = n + 1
					labelText[n]   = W(string.format("%s▼ %s [%s]", pad, lvStr, MS.FormatConditionSummary(node, true)))
					labelColors[n] = (inf.ifLevel >= 2) and { r = 165, g = 235, b = 255 } or { r = 88, g = 208, b = 255 }
				elseif node.kind == "else" then
					n = n + 1
					labelText[n]   = W(string.format("%s↳ ELSE [条件を満たさない時]", pad))
					labelColors[n] = { r = 255, g = 190, b = 96 }
				else
					local desc = MS.DescribeActionNode(node)
					if MS.CanNodeHaveTarget(node) and (tonumber(node.targetType) or 0) > 0 then
						desc = desc .. " [" .. MS.GetTargetShortLabel(node.targetType) .. "]"
					end
					local prefix = string.format("%d. ", inf.actionNum or shown)
					local col = { r = 226, g = 234, b = 244 }
					if inf.branchTag == "yes" then
						prefix = pad .. "├─[YES] "
						col = { r = 134, g = 239, b = 172 }
					elseif inf.branchTag == "no" then
						prefix = pad .. "└─[NO] "
						col = { r = 253, g = 186, b = 116 }
					end
					n = n + 1
					labelText[n]   = W(prefix .. desc)
					labelColors[n] = col
				end
			end
		end
	end

	-- 5. Edit Hint Footer
	n = n + 1
	labelText[n]   = W("[右クリック → マクロスタジオで編集]")
	labelColors[n] = { r = 130, g = 150, b = 175 }
	return true
end

function MS.ShowMacroHoverTooltip(anchorWin, macroIndex)
	if not anchorWin or not DoesWindowNameExist(anchorWin) or not macroIndex or macroIndex <= 0 then
		return
	end
	if ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties then
		local barId   = StaticMacroBarId()
		local macroId = UserActionGetId(barId, macroIndex, 0)
		ItemProperties.SetActiveItem({
			windowName = anchorWin,
			itemId     = macroId,
			itemType   = WindowData.ItemProperties.TYPE_ACTION,
			actionType = SystemData.UserAction.TYPE_MACRO,
			detail     = ItemProperties.DETAIL_LONG,
			itemLoc    = { hotbarId = barId, itemIndex = macroIndex },
			binding    = L"",
			myTarget   = L"",
		})
	end
end

----------------------------------------------------------------
-- 9. Icon Rendering Helper (Supports BOTH GetIconData & Item TileArt!)
----------------------------------------------------------------
function MS.RenderHybridIcon(btnName, spriteName, iconSz, iconId, tileType, tileHue)
	if not btnName or not DoesWindowNameExist(btnName) then return end
	local iconElem = btnName .. "Icon"
	tileType = tonumber(tileType) or 0
	tileHue  = tonumber(tileHue) or 0
	iconId   = tonumber(iconId) or 0

	if tileType > 0 and spriteName and DoesWindowNameExist(spriteName) and EquipmentData and EquipmentData.UpdateItemIcon then
		if DoesWindowNameExist(iconElem) then
			WindowSetShowing(iconElem, false)
		end
		WindowSetShowing(spriteName, true)
		local sc = MS._IconScratch
		sc.objectType = tileType
		sc.hueId      = (tileHue > 0) and tileHue or 0
		sc.quantity   = nil
		sc.iconName   = nil
		sc.iconScale  = nil
		sc.newWidth   = nil
		sc.newHeight  = nil
		sc.hue        = nil
		pcall(EquipmentData.UpdateItemIcon, spriteName, sc)
		if WindowSetScale then
			WindowSetScale(spriteName, MS.GetEffectiveWindowScale())
		end
		return
	end

	if spriteName and DoesWindowNameExist(spriteName) then
		WindowSetShowing(spriteName, false)
	end

	if DoesWindowNameExist(iconElem) then
		if iconId <= 0 then
			iconId = 632 -- Default friendly scroll/macro icon fallback when unset
		end
		local tex, tx, ty = GetIconData(iconId)
		if tex and tex ~= "" then
			DynamicImageSetCustomShader(iconElem, "UOSpriteUIShader", { 0, 0 })
			WindowSetDimensions(iconElem, iconSz, iconSz)
			DynamicImageSetTextureDimensions(iconElem, iconSz, iconSz)
			DynamicImageSetTexture(iconElem, tex, tx or 0, ty or 0)
			DynamicImageSetTextureScale(iconElem, iconSz / 64.0)
			WindowSetTintColor(iconElem, 255, 255, 255)
			WindowSetAlpha(iconElem, 1.0)
			WindowSetShowing(iconElem, true)
		else
			WindowSetShowing(iconElem, false)
		end
	end
end

----------------------------------------------------------------
-- 10. Macro Icon Auto-Assign, Eyedropper Drop & Pooled Icon Catalog
----------------------------------------------------------------
function MS.ApplyIconToMacro(macroIndex, iconId, tileType, tileHue, silent)
	if not macroIndex or macroIndex <= 0 then return end
	local doc, macroId = MS.GetOrLoadDoc(macroIndex)
	if not doc or macroId <= 0 then return end

	local barId    = StaticMacroBarId()
	local nameUtf8 = WToUtf8(UserActionMacroGetName(barId, macroIndex))

	tileType = tonumber(tileType) or 0
	tileHue  = tonumber(tileHue) or 0
	iconId   = tonumber(iconId) or 0

	if tileType > 0 then
		doc.customTileType = tileType
		doc.customTileHue  = (tileHue > 0) and tileHue or 0
		doc.customIconId   = 0
		-- Also set a clean fallback iconId on C++ side (4 args: hotbarId, itemIndex, subIndex=0, newIconId) so drag cursor always has an icon
		if (UserActionGetIconId(barId, macroIndex, 0) or 0) <= 0 then
			UserActionSetIconId(barId, macroIndex, 0, 632)
		end
	else
		doc.customTileType = 0
		doc.customTileHue  = 0
		doc.customIconId   = (iconId > 0) and iconId or 0
		if iconId > 0 then
			UserActionSetIconId(barId, macroIndex, 0, iconId)
		end
	end

	MS.SaveDoc(macroId, nameUtf8, doc)
	if HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot then
		HotbarSystem.UpdateMacroReferenceSlot(macroId)
	end
	if not silent then
		NotifyUser("マクロのアイコンを更新しました（ホットバー側にも即時反映）。", false)
	end
	MS.RefreshUI()
end

function MS.IsItemActionType(actType)
	local t = tonumber(actType) or 0
	return SystemData ~= nil and SystemData.UserAction ~= nil and (
		t == SystemData.UserAction.TYPE_USE_ITEM
		or t == SystemData.UserAction.TYPE_USE_OBJECTTYPE
	)
end

function MS.ResolveStepVisuals(node)
	if not node then return 0, 0, 0 end
	local t       = tonumber(node.actType) or 0
	local iconId  = tonumber(node.iconId) or 0
	local iType   = MS.IsItemActionType(t) and (tonumber(node.itemType) or 0) or 0
	local iHue    = MS.IsItemActionType(t) and (tonumber(node.itemHue) or 0) or 0
	if iType <= 0 and iconId <= 0 and ActionsWindow and ActionsWindow.ResolveActionData then
		local aData = ActionsWindow.ResolveActionData(t, node.actId, node.speech)
		if aData and (tonumber(aData.iconId) or 0) > 0 then
			iconId = tonumber(aData.iconId) or 0
		end
	end
	return iconId, iType, iHue
end

function MS.AutoAssignIconFromSteps(macroIndex, forceOverwrite)
	local doc = MS.GetOrLoadDoc(macroIndex)
	if not doc or not doc.nodes then return false end
	local curIcon = MS.GetEffectiveMacroIconId(macroIndex, doc)
	if not forceOverwrite and (curIcon > 0 or (tonumber(doc.customTileType) or 0) > 0) then
		return false
	end

	for i = 1, #doc.nodes do
		local n = doc.nodes[i]
		if n and n.kind == "action" and n.actType ~= SystemData.UserAction.TYPE_DELAY then
			local sIcon, sItemType, sItemHue = MS.ResolveStepVisuals(n)
			if sItemType > 0 then
				MS.ApplyIconToMacro(macroIndex, 0, sItemType, sItemHue, true)
				return true
			elseif sIcon > 0 then
				MS.ApplyIconToMacro(macroIndex, sIcon, 0, 0, true)
				return true
			end
		end
	end

	if MS.HasConditionNodes(doc) and (curIcon <= 0 and (tonumber(doc.customTileType) or 0) <= 0) then
		MS.ApplyIconToMacro(macroIndex, MS.COND_ICON_ID, 0, 0, true)
		return true
	end
	return false
end

-- Eyedropper: Drop ANY item, spell, skill, ability, or action onto the Macro Icon Box to adopt its icon!
function MS.TryAdoptDroppedIcon()
	local drag = SystemData and SystemData.DragItem
	if not drag or drag.DragType == SystemData.DragItem.TYPE_NONE then
		return false
	end
	local macroIndex = MS.GetValidSelectedMacroIndex()
	if not macroIndex then return false end

	-- Case 1: Dragging a World/Backpack Item -> adopt its exact TileArt + Hue!
	if drag.DragType == SystemData.DragItem.TYPE_ITEM then
		local itemType = tonumber(drag.itemType) or 0
		local hueId    = tonumber(drag.itemHueId) or 0
		local itemId   = tonumber(drag.itemId) or 0
		if (itemType <= 0 or hueId <= 0) and DragWindow and DragWindow.LastDraggedItem then
			if itemType <= 0 then itemType = tonumber(DragWindow.LastDraggedItem.objectType) or 0 end
			if hueId <= 0 then hueId = tonumber(DragWindow.LastDraggedItem.hueId) or 0 end
		end
		if itemType <= 0 and itemId > 0 and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId] then
			itemType = tonumber(WindowData.ObjectInfo[itemId].objectType) or 0
			hueId    = tonumber(WindowData.ObjectInfo[itemId].hueId) or hueId
		end
		-- Return physical item safely to its origin container so it isn't dropped on the ground!
		if DragSlotAutoPickup then
			pcall(DragSlotAutoPickup)
		elseif itemId > 0 and HotbarSystem and HotbarSystem.GetPlayerBackpackId and MoveItemToContainer then
			local bpId = HotbarSystem.GetPlayerBackpackId()
			if bpId and bpId > 0 then
				pcall(MoveItemToContainer, itemId, tonumber(drag.DragAmount) or 1, bpId)
			end
		end
		if itemType > 0 then
			MS.ApplyIconToMacro(macroIndex, 0, itemType, hueId, false)
			return true
		end
	end

	-- Case 2: Dragging an Action / Spell / Skill / Hotbar Slot
	local actionIcon = tonumber(drag.actionIconId) or 0
	local actionType = tonumber(drag.actionType) or 0
	local actionId   = tonumber(drag.actionId) or 0
	if actionIcon > 0 or actionType > 0 then
		-- Clear drag slot cleanly via scratch drop & remove on the macro tail
		local barId  = StaticMacroBarId()
		local curNum = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 0
		local scratchSlot = curNum + 1
		pcall(DragSlotDropAction, barId, macroIndex, scratchSlot)
		local afterNum = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or curNum
		local step = nil
		if afterNum > curNum then
			step = MS.ReadNativeStep(macroIndex, afterNum)
			UserActionMacroRemoveAction(barId, macroIndex, afterNum)
		end
		if ActionsWindow and ActionsWindow.ConsumeLastDraggedAction then
			local _, catAd = ActionsWindow.ConsumeLastDraggedAction(actionType, actionId)
			if catAd and (tonumber(catAd.iconId) or 0) > 0 then
				actionIcon = tonumber(catAd.iconId) or actionIcon
			end
		end
		if step and MS.IsItemActionType(step.actType) and (tonumber(step.itemType) or 0) > 0 then
			MS.ApplyIconToMacro(macroIndex, 0, step.itemType, step.itemHue, false)
			return true
		elseif actionIcon > 0 then
			MS.ApplyIconToMacro(macroIndex, actionIcon, 0, 0, false)
			return true
		elseif step and (tonumber(step.iconId) or 0) > 0 then
			MS.ApplyIconToMacro(macroIndex, step.iconId, 0, 0, false)
			return true
		end
	end

	return false
end

function MS.BuildIconCatalogs()
	if MS.CachedIconLists then
		return MS.CachedIconLists
	end

	local function IsValidIcon(id)
		id = tonumber(id) or 0
		if id <= 0 then return false end
		local tex = GetIconData(id)
		return (tex ~= nil and tex ~= "")
	end

	local function AddUnique(list, seen, entry)
		local key = (entry.tileType and entry.tileType > 0)
			and ("T:" .. tostring(entry.tileType) .. ":" .. tostring(entry.tileHue or 0))
			or ("I:" .. tostring(entry.iconId or 0))
		if not seen[key] then
			seen[key] = true
			list[#list + 1] = entry
		end
	end

	local cats = {
		spells  = {},
		skills  = {},
		items   = {},
		actions = {},
		all     = {},
	}
	local sSeen, skSeen, itSeen, acSeen, allSeen = {}, {}, {}, {}, {}

	-- 1. Spells (Magery, Necro, Chivalry, Bushido, Ninjitsu, Spellweaving, Mysticism, Masteries)
	if SpellsInfo and SpellsInfo.SpellsData then
		local spellList = {}
		for _, sp in pairs(SpellsInfo.SpellsData) do
			if sp and sp.id then
				spellList[#spellList + 1] = sp.id
			end
		end
		table.sort(spellList)
		for i = 1, #spellList do
			local sid = spellList[i]
			local iconId = sid
			if GetAbilityData then
				local iId = GetAbilityData(sid)
				if tonumber(iId) and tonumber(iId) > 0 then iconId = tonumber(iId) end
			end
			if IsValidIcon(iconId) then
				AddUnique(cats.spells, sSeen, { iconId = iconId })
			end
		end
	end
	for id = 1, 750 do
		if IsValidIcon(id) then
			AddUnique(cats.spells, sSeen, { iconId = id })
		end
	end

	-- 2. Skills & Weapon Abilities
	if AbilitiesInfo and AbilitiesInfo.Data then
		for id = 1, 35 do
			local ab = AbilitiesInfo.Data[id]
			if ab and ab.iconId and IsValidIcon(ab.iconId) then
				AddUnique(cats.skills, skSeen, { iconId = ab.iconId })
			end
		end
	end
	if WindowData and WindowData.SkillsCSV then
		for i = 1, #WindowData.SkillsCSV do
			local sk = WindowData.SkillsCSV[i]
			if sk and sk.IconId and IsValidIcon(sk.IconId) then
				AddUnique(cats.skills, skSeen, { iconId = tonumber(sk.IconId) })
			end
		end
	end
	local combatExtras = { MS.COND_ICON_ID, 635, 632, 620, 621, 622, 623, 624, 625, 630, 631, 640, 641 }
	for i = 1, #combatExtras do
		if IsValidIcon(combatExtras[i]) then
			AddUnique(cats.skills, skSeen, { iconId = combatExtras[i] })
		end
	end

	-- 3. Item TileArt Presets
	for i = 1, #MS.ICON_TILEART_PRESETS do
		local p = MS.ICON_TILEART_PRESETS[i]
		AddUnique(cats.items, itSeen, { tileType = p.type, tileHue = p.hue, name = p.name })
	end

	-- 4. Actions & Virtues
	if ActionsWindow and ActionsWindow.ActionData then
		local ids = {}
		for k, _ in pairs(ActionsWindow.ActionData) do
			if type(k) == "number" then ids[#ids + 1] = k end
		end
		table.sort(ids)
		for i = 1, #ids do
			local ad = ActionsWindow.ActionData[ids[i]]
			if ad and ad.iconId and IsValidIcon(ad.iconId) then
				AddUnique(cats.actions, acSeen, { iconId = tonumber(ad.iconId) })
			end
		end
	end

	-- 5. All MacroPickerIcons + Artemis custom icons (filtered so zero blank cells!)
	local customMacroIcons = { MS.PT_FOCUS_MACRO_ICON_ID, 890076, 890077, MS.COND_ICON_ID, MS.NINJA_RANGE_MACRO_ICON_ID, 890088, 890085, 890089, 890090, 890091, 890092, 890093, 890095, 890096, 890097, 890098, 890099, 890100, 890105, 890106 }
	for i = 1, #customMacroIcons do
		local cid = customMacroIcons[i]
		if IsValidIcon(cid) then
			AddUnique(cats.actions, acSeen, { iconId = cid })
			AddUnique(cats.all, allSeen, { iconId = cid })
		end
	end
	if MacroPickerWindow and MacroPickerWindow.MacroIcons then
		for i = 1, #MacroPickerWindow.MacroIcons do
			local iid = tonumber(MacroPickerWindow.MacroIcons[i]) or 0
			if IsValidIcon(iid) then
				AddUnique(cats.all, allSeen, { iconId = iid })
			end
		end
	end
	for i = 1, #cats.actions do
		AddUnique(cats.all, allSeen, cats.actions[i])
	end

	MS.CachedIconLists = cats
	return cats
end

function MS.GetIconsForActivePickerTab()
	local cats = MS.BuildIconCatalogs()
	if MS.IconCat == "spells" then return cats.spells end
	if MS.IconCat == "skills" then return cats.skills end
	if MS.IconCat == "items" then return cats.items end
	if MS.IconCat == "actions" then return cats.actions end
	if MS.IconCat == "all" then return cats.all end

	-- "rec": Current macro's own step icons FIRST, followed by top recommended combat/utility icons & TileArts!
	local rec, seen = {}, {}
	local function Add(entry)
		local key = (entry.tileType and entry.tileType > 0)
			and ("T:" .. tostring(entry.tileType) .. ":" .. tostring(entry.tileHue or 0))
			or ("I:" .. tostring(entry.iconId or 0))
		if not seen[key] then
			seen[key] = true
			rec[#rec + 1] = entry
		end
	end

	local mIdx = MS.GetValidSelectedMacroIndex()
	if mIdx then
		local doc = MS.GetOrLoadDoc(mIdx)
		if doc and doc.nodes then
			for i = 1, #doc.nodes do
				local n = doc.nodes[i]
				if n and n.kind == "action" then
					if (tonumber(n.itemType) or 0) > 0 then
						Add({ tileType = n.itemType, tileHue = n.itemHue })
					elseif (tonumber(n.iconId) or 0) > 0 then
						local tex = GetIconData(n.iconId)
						if tex and tex ~= "" then
							Add({ iconId = n.iconId })
						end
					end
				end
			end
		end
	end

	Add({ iconId = MS.COND_ICON_ID })
	for i = 1, math.min(18, #cats.skills) do Add(cats.skills[i]) end
	for i = 1, math.min(16, #cats.items) do Add(cats.items[i]) end
	for i = 1, math.min(16, #cats.actions) do Add(cats.actions[i]) end
	return rec
end

----------------------------------------------------------------
-- 11. Macro CRUD, Duplication, Step Insertion & Drag-Drop Capture
----------------------------------------------------------------
function MS.GetUserMacroIndices()
	local list = {}
	local num = (MacroSystemGetNumMacros and tonumber(MacroSystemGetNumMacros())) or 0
	for i = 1, num do
		if not MS.IsInternalRunnerMacro(i) then
			list[#list + 1] = i
		end
	end
	return list
end

function MS.GetValidSelectedMacroIndex()
	local all = MS.GetUserMacroIndices()
	if #all == 0 then return nil end
	-- Prefer tracking by SelectedMacroId if index shifted
	if (tonumber(MS.SelectedMacroId) or 0) > 0 and MacroSystemGetMacroIndexById then
		local byId = MacroSystemGetMacroIndexById(MS.SelectedMacroId)
		if byId and byId > 0 and not MS.IsInternalRunnerMacro(byId) then
			MS.SelectedMacroIdx = byId
			return byId
		end
	end
	for i = 1, #all do
		if all[i] == MS.SelectedMacroIdx then
			local barId = StaticMacroBarId()
			MS.SelectedMacroId = tonumber(UserActionGetId(barId, all[i], 0)) or 0
			return all[i]
		end
	end
	MS.SelectedMacroIdx = all[1]
	MS.SelectedMacroId  = tonumber(UserActionGetId(StaticMacroBarId(), all[1], 0)) or 0
	return all[1]
end

function MS.SelectMacro(macroIndex)
	if not macroIndex or macroIndex <= 0 or MS.IsInternalRunnerMacro(macroIndex) then return end
	local barId = StaticMacroBarId()
	MS.SelectedMacroIdx = macroIndex
	MS.SelectedMacroId  = tonumber(UserActionGetId(barId, macroIndex, 0)) or 0
	MS.FlowPage         = 1
	MS.InsertAfterIdx   = 0
	MS.ActiveOverlay    = nil
	MS.ConfirmDeleteIdx = 0
	MS.ConfirmClearIdx  = 0

	local nameW = UserActionMacroGetName(barId, macroIndex) or L""
	MS.SetEditText(MS.WindowName .. "NameEdit", nameW)

	MS.RefreshUI()
end

function MS.CreateNewMacro()
	local barId = StaticMacroBarId()
	local userList = MS.GetUserMacroIndices()
	local newIdx = MacroSystemAddMacroItem()
	if not newIdx or newIdx <= 0 then
		NotifyUser("新規マクロの作成に失敗しました。", true)
		return
	end

	local defaultName = string.format("マクロ %d", #userList + 1)
	UserActionMacroSetName(barId, newIdx, W(defaultName))
	UserActionSetIconId(barId, newIdx, 0, 0)

	local macroId = tonumber(UserActionGetId(barId, newIdx, 0)) or 0
	local doc = {
		ver            = 1,
		customTileType = 0,
		customTileHue  = 0,
		customIconId   = 0,
		repeatCount    = 2,
		nodes          = {},
	}
	MS.DocsById[macroId] = doc
	MS.SaveDoc(macroId, defaultName, doc)
	MS.InvalidateAuditCache()

	MS.ListFilter = "all"
	MS.SearchText = ""
	MS.SetEditText(MS.WindowName .. "SearchEdit", L"")
	MS.SelectMacro(newIdx)
	-- Jump list page to show the newly added macro
	local totalFiltered = #MS._FilteredMacros
	if totalFiltered > 0 then
		MS.ListPage = math.ceil(totalFiltered / MS.LIST_ROWS)
		MS.RefreshUI()
	end
	NotifyUser("新規マクロ『" .. defaultName .. "』を作成しました。行動やアイテムをドロップして追加してください。", false)
end

function MS.DuplicateSelectedMacro()
	if MS.ListFilter == "shared" then
		local list = MS.LoadSharedMacros(false)
		local selEntry = nil
		for i = 1, #list do
			if list[i] and list[i].name == MS.SelectedSharedName then
				selEntry = list[i]
				break
			end
		end
		if not selEntry then
			NotifyUser("取り込む共有マクロを一覧から選択してください。", true)
			return
		end
		local tIdx = MS.ApplySharedEntryToCharacter(selEntry, false)
		if tIdx then
			MS.ListFilter = "all"
			MS.SelectMacro(tIdx)
		end
		return
	end
	local srcIdx = MS.GetValidSelectedMacroIndex()
	if not srcIdx then
		NotifyUser("複製するマクロを選択してください。", true)
		return
	end
	local barId  = StaticMacroBarId()
	local srcDoc = MS.GetOrLoadDoc(srcIdx)
	local srcName = WToUtf8(UserActionMacroGetName(barId, srcIdx))
	local srcIcon = MS.GetEffectiveMacroIconId(srcIdx, srcDoc)
	local srcRep  = UserActionMacroGetRepeatEnabled and UserActionMacroGetRepeatEnabled(barId, srcIdx)

	local newIdx = MacroSystemAddMacroItem()
	if not newIdx or newIdx <= 0 then return end

	local copyName = Utf8Truncate(srcName, 28) .. " (複製)"
	UserActionMacroSetName(barId, newIdx, W(copyName))
	UserActionSetIconId(barId, newIdx, 0, srcIcon)
	if UserActionMacroSetRepeatEnabled then
		UserActionMacroSetRepeatEnabled(barId, newIdx, srcRep == true)
	end

	local raw = MS.SerializeDoc(srcDoc)
	local newDoc = MS.DeserializeDoc(raw) or { ver = 1, customTileType = 0, customTileHue = 0, customIconId = 0, repeatCount = 2, nodes = {} }
	local newId  = tonumber(UserActionGetId(barId, newIdx, 0)) or 0
	MS.DocsById[newId] = newDoc
	MS.CompileMacroToNative(newIdx, newDoc)
	MS.InvalidateAuditCache()
	MS.SelectMacro(newIdx)
	NotifyUser("マクロ『" .. copyName .. "』を複製しました。", false)
end

function MS.ExecuteDeleteMacro(mIdx)
	mIdx = tonumber(mIdx) or 0
	local num = (MacroSystemGetNumMacros and tonumber(MacroSystemGetNumMacros())) or 0
	if mIdx <= 0 or mIdx > num or MS.IsInternalRunnerMacro(mIdx) then
		MS.ConfirmDeleteIdx = 0
		MS.RefreshUI()
		return false
	end

	MS.ConfirmDeleteIdx = 0
	MS.ConfirmClearIdx  = 0

	local barId   = StaticMacroBarId()
	local macroId = SafeActId(barId, mIdx, 0)
	local mName   = WToUtf8(UserActionMacroGetName(barId, mIdx))
	if mName == "" then
		mName = "#" .. tostring(mIdx)
	end

	pcall(MS.DeleteSavedDoc, macroId, mName)
	MacroSystemDeleteMacroItem(mIdx)
	if HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot and macroId > 0 then
		pcall(HotbarSystem.UpdateMacroReferenceSlot, macroId)
	end
	if Artemis and Artemis.RG and type(Artemis.RG.EnsureRunnerMacro) == "function" then
		pcall(Artemis.RG.EnsureRunnerMacro)
	end
	MS.InvalidateAuditCache()

	-- Select the adjacent remaining user macro cleanly
	local remaining = MS.GetUserMacroIndices()
	MS.SelectedMacroId  = 0
	MS.SelectedMacroIdx = 1
	if #remaining > 0 then
		local pick = remaining[#remaining]
		for i = 1, #remaining do
			if remaining[i] >= mIdx then
				pick = remaining[i]
				break
			end
		end
		MS.SelectMacro(pick)
	else
		MS.RefreshUI()
	end
	if MS.SharedByName and MS.SharedByName[mName] then
		NotifyUser("マクロ『" .. mName .. "』をこのキャラから削除しました（※共有マクロ一覧には残っています）。", false)
	else
		NotifyUser("マクロ『" .. mName .. "』をこのキャラから削除しました。", false)
	end
	return true
end

function MS.DeleteSelectedMacro()
	if MS.ListFilter == "shared" then
		local curList = MS.LoadSharedMacros(false)
		local selEntry = nil
		for i = 1, #curList do
			if curList[i] and curList[i].name == MS.SelectedSharedName then
				selEntry = curList[i]
				break
			end
		end
		if not selEntry then
			NotifyUser("削除する共有マクロが選択されていません。", true)
			return
		end
		if MS.ConfirmSharedDelName ~= selEntry.name then
			MS.ConfirmSharedDelName = selEntry.name
			NotifyUser("もう一度『削除実行』を押すと、共有マクロ一覧から『" .. selEntry.name .. "』を永続削除します（キャラ側のマクロは消えません）。", true)
			MS.RefreshUI()
			return
		end
		local removedName = selEntry.name
		MS.ConfirmSharedDelName = nil

		-- R-01-100: Force-reload latest shared store from disk before deleting to prevent 2-client stale cache resurrection
		local list = MS.LoadSharedMacros(true)
		local removedIdx = nil
		for i = #list, 1, -1 do
			if list[i] and list[i].name == removedName then
				removedIdx = i
				table.remove(list, i)
			end
		end
		MS._SharedDeletedNames = MS._SharedDeletedNames or {}
		MS._SharedDeletedNames[removedName] = true
		if removedName == MS.PT_FOCUS_MACRO_NAME then
			MS._SharedPtFocusDeleted = true
			if Interface and Interface.SaveBoolean then
				pcall(Interface.SaveBoolean, "Artemis_Deleted_SharedPTFocus", true)
			end
		end
		local okSave = MS.SaveSharedMacros()
		local pickIdx = removedIdx or 1
		MS.SelectedSharedName = (list[pickIdx] and list[pickIdx].name) or (list[pickIdx - 1] and list[pickIdx - 1].name) or nil
		if okSave then
			NotifyUser("共有マクロ一覧から『" .. removedName .. "』を永続削除しました。", false)
		end
		MS.RefreshUI()
		return
	end
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then
		NotifyUser("削除するマクロが選択されていません。", true)
		return
	end
	if MS.ConfirmDeleteIdx ~= mIdx then
		local barId = StaticMacroBarId()
		local mName = WToUtf8(UserActionMacroGetName(barId, mIdx))
		MS.ConfirmDeleteIdx = mIdx
		NotifyUser("もう一度『削除実行』を押すと『" .. mName .. "』を削除します（別マクロ選択でキャンセル）。", true)
		MS.RefreshUI()
		return
	end
	MS.ExecuteDeleteMacro(mIdx)
end

function MS.SaveSelectedMacroName()
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local editName = MS.WindowName .. "NameEdit"
	if not DoesWindowNameExist(editName .. "Input") then return end

	local barId   = StaticMacroBarId()
	local oldName = WToUtf8(UserActionMacroGetName(barId, mIdx))
	local rawW    = MS.GetEditText(editName)
	local newStr  = string.gsub(WToUtf8(rawW), "^%s*(.-)%s*$", "%1")
	if newStr == "" then
		NotifyUser("マクロ名を空にすることはできません。", true)
		MS.SetEditText(editName, oldName)
		return
	end
	-- Protect internal runner macro names
	if MS.IsInternalRunnerMacroName(newStr) then
		newStr = newStr .. "_User"
	end

	local safeW = W(newStr)
	if Interface and Interface.SanitizeWStringForXml then
		safeW = Interface.SanitizeWStringForXml(safeW)
	end
	UserActionMacroSetName(barId, mIdx, safeW)
	MS.ClearEditFocus(editName)

	local doc, macroId = MS.GetOrLoadDoc(mIdx)
	if doc and macroId > 0 then
		if oldName ~= "" and oldName ~= newStr then
			MS.DeleteSavedDoc(0, oldName)
		end
		MS.SaveDoc(macroId, newStr, doc)
	end
	NotifyUser("マクロ名を『" .. newStr .. "』に変更しました。", false)
	MS.RefreshUI()
end

----------------------------------------------------------------
-- 11b. Cross-Account All-Account Shared Macro Library (Keybindings Excluded)
----------------------------------------------------------------
MS._SharedRev              = MS._SharedRev or 0
MS._SharedStoreInitialized = MS._SharedStoreInitialized or false
MS._SharedPtFocusDeleted   = MS._SharedPtFocusDeleted or false
MS._SharedDeletedNames     = MS._SharedDeletedNames or {}

local function TryLoadStoreFileRaw(filePath, logName)
	if not filePath or filePath == "" then return {} end
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return {}
	end
	local out = {}
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, 4096)
	pcall(TextLogSetEnabled, logName, true)
	pcall(TextLogLoadFromFile, logName, filePath)
	local okNum, count = pcall(TextLogGetNumEntries, logName)
	if okNum and type(count) == "number" and count > 0 then
		for i = 0, count - 1 do
			local okEntry, _, _, textW = pcall(TextLogGetEntry, logName, i)
			if okEntry and textW and textW ~= L"" then
				out[#out + 1] = WStringToString(textW)
			end
		end
	end
	pcall(TextLogDestroy, logName)
	return out
end

local function InspectSharedLinesMeta(lines)
	local rev = 0
	local tsKey = ""
	for i = 1, #lines do
		local ln = lines[i] or ""
		local y, mo, d, h, mi, s = string.match(ln, "%[(%d+)/(%d+)/(%d+)%]%[(%d+):(%d+):(%d+)%]")
		if y then
			local yr = tonumber(y) or 0
			if yr < 100 then yr = yr + 2000 end
			local candTs = string.format("%04d%02d%02d%02d%02d%02d", yr, tonumber(mo) or 0, tonumber(d) or 0, tonumber(h) or 0, tonumber(mi) or 0, tonumber(s) or 0)
			if candTs > tsKey then tsKey = candTs end
		end
		local markerPos = string.find(ln, "AMS1|", 1, true)
		if markerPos then
			local payload = string.gsub(string.sub(ln, markerPos + 5), "[\r\n%s]+$", "")
			if payload == "RESET" then
				rev = 0
			else
				local rv = string.match(payload, "^REV|(%d+)$")
				if rv then
					local rn = tonumber(rv) or 0
					if rn > rev then rev = rn end
				end
			end
		end
	end
	return rev, tsKey
end

function MS.ReadSharedStoreLines()
	local pLines = TryLoadStoreFileRaw(MS.SHARED_FILE, "ArtemisSharedMacroReaderP")
	local fLines = TryLoadStoreFileRaw(MS.SHARED_FILE_FALLBACK, "ArtemisSharedMacroReaderF")
	if #pLines == 0 then return fLines end
	if #fLines == 0 then return pLines end

	-- R-01-100: Compare both Primary and Fallback by REV first, then file timestamp, and pick the newest generation
	local pRev, pTs = InspectSharedLinesMeta(pLines)
	local fRev, fTs = InspectSharedLinesMeta(fLines)
	if fRev > pRev then return fLines end
	if pRev > fRev then return pLines end
	if fTs > pTs then return fLines end
	return pLines
end

function MS.WriteSharedStoreLines(lines, expectedRev)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	local function writeOne(suffix, filePath)
		if not filePath or filePath == "" then return false end
		local ln = "ArtemisSharedMacroWriter" .. suffix
		pcall(TextLogDestroy, ln)
		pcall(TextLogCreate, ln, 4096)
		if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, ln, false) end
		if TextLogSetShowLogName then pcall(TextLogSetShowLogName, ln, false) end
		if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, ln, false) end
		pcall(TextLogSetEnabled, ln, true)
		pcall(TextLogClear, ln)
		pcall(TextLogSetIncrementalSaving, ln, true, filePath)
		for i = 1, #lines do
			-- Pure 7-bit ASCII lines only (UTF-8 names & speech are percent-escaped)
			pcall(TextLogAddEntry, ln, 1, StringToWString(lines[i]))
		end
		pcall(TextLogDestroy, ln)

		-- R-01-100: Read-back verification to detect lock/permission failures
		local verifyLines = TryLoadStoreFileRaw(filePath, "ArtemisSharedMacroVerify" .. suffix)
		if #verifyLines == 0 then return false end
		if expectedRev and expectedRev > 0 then
			local vRev = InspectSharedLinesMeta(verifyLines)
			if vRev < expectedRev then return false end
		end
		return true
	end

	local okP = writeOne("P", MS.SHARED_FILE)
	local okF = writeOne("F", MS.SHARED_FILE_FALLBACK)
	if not okP and not okF then
		NotifyUser("共有マクロの保存に失敗しました（ファイルがロック中または書込権限がありません）。", true)
		return false
	end
	return true
end

function MS.RebuildSharedLookup()
	MS.SharedByName = {}
	if type(MS.SharedMacros) == "table" then
		for i = 1, #MS.SharedMacros do
			local e = MS.SharedMacros[i]
			if e and e.name and e.name ~= "" then
				MS.SharedByName[e.name] = e
			end
		end
	end
end

function MS.LoadSharedMacros(forceReload)
	if MS.SharedMacros ~= nil and not forceReload then
		return MS.SharedMacros
	end

	local rawLines = MS.ReadSharedStoreLines()
	local tempByIdx = {}
	local maxIdx = 0
	local parsedRev = 0
	local parsedInit = false
	local parsedPtDel = false
	local parsedDelNames = {}

	for i = 1, #rawLines do
		local rawLine = rawLines[i]
		local markerPos = string.find(rawLine, "AMS1|", 1, true)
		if markerPos then
			local payload = string.sub(rawLine, markerPos + 5)
			payload = string.gsub(payload, "[\r\n%s]+$", "")
			local f = SplitByChar(payload, "|")
			local kind = f[1]
			if kind == "RESET" then
				tempByIdx = {}
				maxIdx = 0
				parsedRev = 0
				parsedInit = false
				parsedPtDel = false
				parsedDelNames = {}
			elseif kind == "REV" then
				parsedRev = tonumber(f[2]) or parsedRev
			elseif kind == "FLAG" then
				if f[2] == "INITIALIZED" and f[3] == "1" then
					parsedInit = true
				elseif f[2] == "PTFOCUS_DELETED" and f[3] == "1" then
					parsedPtDel = true
				end
			elseif kind == "DEL" then
				local delNm = UnescapeToken(f[2] or "")
				if delNm ~= "" then
					parsedDelNames[delNm] = true
				end
			elseif kind == "M" then
				local idx      = tonumber(f[2]) or 0
				local nameUtf8 = UnescapeToken(f[3] or "")
				local iconId   = tonumber(f[4]) or 0
				local repFlag  = (f[5] == "1")
				local chunkCnt = tonumber(f[6]) or 0
				if idx > 0 and nameUtf8 ~= "" then
					tempByIdx[idx] = {
						name          = nameUtf8,
						iconId        = iconId,
						repeatEnabled = repFlag,
						chunkCnt      = chunkCnt,
						chunks        = {},
					}
					if idx > maxIdx then maxIdx = idx end
				end
			elseif kind == "C" then
				local idx  = tonumber(f[2]) or 0
				local cIdx = tonumber(f[3]) or 0
				local cRaw = UnescapeToken(f[4] or "")
				local rec  = tempByIdx[idx]
				if rec and cIdx > 0 then
					rec.chunks[cIdx] = cRaw
				end
			end
		end
	end

	local loaded = {}
	local seenNames = {}
	for idx = 1, maxIdx do
		local rec = tempByIdx[idx]
		if rec and rec.name ~= "" and not seenNames[rec.name] and not MS.IsInternalRunnerMacroName(rec.name) then
			local parts = {}
			local cnt = math.max(rec.chunkCnt or 0, #rec.chunks)
			for c = 1, cnt do
				parts[#parts + 1] = rec.chunks[c] or ""
			end
			local docRaw = table.concat(parts)
			local doc = MS.DeserializeDoc(docRaw) or {
				ver            = 1,
				customTileType = 0,
				customTileHue  = 0,
				customIconId   = 0,
				repeatCount    = 2,
				nodes          = {},
			}
			local entry = {
				name          = rec.name,
				iconId        = rec.iconId,
				repeatEnabled = rec.repeatEnabled == true,
				docRaw        = MS.SerializeDoc(doc),
				doc           = doc,
			}
			seenNames[rec.name] = true
			loaded[#loaded + 1] = entry
		end
	end

	MS.SharedMacros = loaded
	if parsedRev > (tonumber(MS._SharedRev) or 0) or forceReload then
		MS._SharedRev = parsedRev
	end
	MS._SharedStoreInitialized = parsedInit or (#loaded > 0)
	MS._SharedPtFocusDeleted   = parsedPtDel
	MS._SharedDeletedNames     = parsedDelNames
	MS.RebuildSharedLookup()
	if not MS._InEnsureMountToggleShared then
		MS._InEnsureMountToggleShared = true
		if MS.EnsureMountToggleSampleInSharedStore then
			pcall(MS.EnsureMountToggleSampleInSharedStore)
		end
		MS._InEnsureMountToggleShared = false
	end
	if not MS._InEnsureNinjaRangeShared then
		MS._InEnsureNinjaRangeShared = true
		if MS.EnsureNinjaRangeSampleInSharedStore then
			pcall(MS.EnsureNinjaRangeSampleInSharedStore)
		end
		MS._InEnsureNinjaRangeShared = false
	end
	return MS.SharedMacros
end

function MS.SaveSharedMacros()
	local list = MS.LoadSharedMacros(false)
	MS._SharedRev = (tonumber(MS._SharedRev) or 0) + 1
	MS._SharedStoreInitialized = true

	local lines = {
		"AMS1|RESET",
		"AMS1|REV|" .. tostring(MS._SharedRev),
		"AMS1|FLAG|INITIALIZED|1",
	}
	if MS._SharedPtFocusDeleted then
		lines[#lines + 1] = "AMS1|FLAG|PTFOCUS_DELETED|1"
	end
	if type(MS._SharedDeletedNames) == "table" then
		local delList = {}
		for nm, flag in pairs(MS._SharedDeletedNames) do
			if flag == true and type(nm) == "string" and nm ~= "" then
				delList[#delList + 1] = nm
			end
		end
		table.sort(delList)
		for i = 1, #delList do
			lines[#lines + 1] = "AMS1|DEL|" .. EscapeToken(delList[i])
		end
	end
	local chunkLen = MS.SHARED_CHUNK_LEN or 360

	local outIdx = 0
	for idx = 1, #list do
		local e = list[idx]
		if e and e.name and e.name ~= "" and not MS.IsInternalRunnerMacroName(e.name) then
			outIdx = outIdx + 1
			local docObj = e.doc or MS.DeserializeDoc(e.docRaw or "") or {
				ver = 1, customTileType = 0, customTileHue = 0, customIconId = 0, repeatCount = 2, nodes = {},
			}
			local rawDoc = MS.SerializeDoc(docObj)
			e.doc    = docObj
			e.docRaw = rawDoc

			local chunks = {}
			local totalLen = string.len(rawDoc)
			if totalLen == 0 then
				chunks[1] = ""
			else
				local p = 1
				while p <= totalLen do
					chunks[#chunks + 1] = string.sub(rawDoc, p, p + chunkLen - 1)
					p = p + chunkLen
				end
			end

			lines[#lines + 1] = string.format(
				"AMS1|M|%d|%s|%d|%s|%d",
				outIdx,
				EscapeToken(e.name),
				tonumber(e.iconId) or 0,
				e.repeatEnabled and "1" or "0",
				#chunks
			)
			for cIdx = 1, #chunks do
				lines[#lines + 1] = string.format(
					"AMS1|C|%d|%d|%s",
					outIdx,
					cIdx,
					EscapeToken(chunks[cIdx])
				)
			end
		end
	end

	MS.RebuildSharedLookup()
	return MS.WriteSharedStoreLines(lines, MS._SharedRev)
end

-- R-01-93: Deep-copy and sanitize a MacroStudio doc so it is 100% safe to copy across characters.
-- Never mutates the source character's doc.
local NON_CONSUMABLE_OBJTYPES = {
	[8901] = true, -- Runebook
	[3701] = true, -- Backpack
	[3702] = true, -- Bag
	[3705] = true, -- Pouch
	[3706] = true, -- Pouch
	[3648] = true, -- Wooden Box
	[3649] = true, -- Metal Chest
	[3650] = true, -- Wooden Chest
	[3651] = true, -- Metal Chest
	[2472] = true, -- Small Crate
	[2473] = true, -- Crate
	[2474] = true, -- Wooden Box
	[2475] = true, -- Metal Box
	[3712] = true, -- Backpack alt
}

local function IsCharSpecificEquipOrContainerItem(itemId, oType)
	if oType <= 0 or NON_CONSUMABLE_OBJTYPES[oType] then
		return true
	end
	if itemId > 0 and WindowData and WindowData.ObjectInfo then
		local inf = WindowData.ObjectInfo[itemId]
		if inf then
			local pid = (WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
			if pid > 0 and tonumber(inf.containerId) == pid then
				-- Currently equipped directly on the character
				return true
			end
			if inf.isContainer == true then
				return true
			end
		end
	end
	if itemId > 0 and WindowData and WindowData.Paperdoll then
		local pid = (WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		local pd = (pid > 0) and WindowData.Paperdoll[pid]
		if pd then
			local nSlots = tonumber(pd.numSlots) or 0
			for s = 1, nSlots do
				if pd[s] and tonumber(pd[s].slotId) == itemId then
					return true
				end
			end
		end
	end
	return false
end

function MS.SanitizeDocForCrossCharacter(doc)
	if type(doc) ~= "table" then return nil end
	local raw = MS.SerializeDoc(doc)
	local copy = MS.DeserializeDoc(raw) or {
		ver            = tonumber(doc.ver) or 1,
		customTileType = tonumber(doc.customTileType) or 0,
		customTileHue  = tonumber(doc.customTileHue) or 0,
		customIconId   = tonumber(doc.customIconId) or 0,
		repeatCount    = tonumber(doc.repeatCount) or 2,
		nodes          = {},
	}
	local UA = SystemData and SystemData.UserAction
	if not UA then return copy end

	local cleanNodes = {}
	local srcNodes = copy.nodes or {}
	for i = 1, #srcNodes do
		local nd = srcNodes[i]
		if type(nd) == "table" then
			if nd.kind ~= "action" then
				cleanNodes[#cleanNodes + 1] = nd
			else
				local actType = tonumber(nd.actType) or 0
				local actId   = tonumber(nd.actId) or 0
				local speech  = tostring(nd.speech or "")

				if actType == UA.TYPE_EQUIP_ITEMS
					or actType == UA.TYPE_UNEQUIP_ITEMS
					or actType == UA.TYPE_ARM_DISARM
					or actType == UA.TYPE_TARGET_BY_RESOURCE then
					-- Keep empty equip/slayer/resource step frame; C++ creates 0 registered items safely
					nd.targetType = 0
					nd.targetId   = 0
					cleanNodes[#cleanNodes + 1] = nd
				elseif actType == UA.TYPE_USE_ITEM then
					local oType = tonumber(nd.itemType) or tonumber(nd.objType) or 0
					local oHue  = tonumber(nd.itemHue) or tonumber(nd.hueId) or 0
					if oType > 0 and not IsCharSpecificEquipOrContainerItem(actId, oType) then
						local packedId = (oType * 65536) + (oHue % 65536)
						if packedId >= 2147483648 then
							packedId = packedId - 4294967296
						end
						if packedId ~= -2147483648 then
							nd.actType    = UA.TYPE_USE_OBJECTTYPE
							nd.actId      = packedId
							nd.iconId     = oType
							nd.itemType   = oType
							nd.itemHue    = oHue
							nd.targetType = 0
							nd.targetId   = 0
							cleanNodes[#cleanNodes + 1] = nd
						end
					end
					-- Character-specific equip / container / runebook / unknown serial: intentionally excluded
				elseif actType == UA.TYPE_USE_OBJECTTYPE then
					local oType = tonumber(nd.itemType) or tonumber(nd.objType) or 0
					local oHue  = tonumber(nd.itemHue) or tonumber(nd.hueId) or 0
					local okPacked = true
					if oType > 0 then
						local packedId = (oType * 65536) + (oHue % 65536)
						if packedId >= 2147483648 then
							packedId = packedId - 4294967296
						end
						if packedId == -2147483648 then
							okPacked = false
						else
							nd.actId = packedId
						end
					elseif actId == -2147483648 then
						okPacked = false
					end
					if okPacked then
						local tt = tonumber(nd.targetType) or 0
						if tt < 0 or tt > 3 or (tonumber(nd.targetId) or 0) > 0 then
							nd.targetType = 0
							nd.targetId   = 0
						end
						cleanNodes[#cleanNodes + 1] = nd
					end
				elseif actType == UA.TYPE_TARGET_BY_OBJECT_ID
					or actId == 56
					or (actId >= 4000 and actId <= 4008)
					or (MS.IsTargetClickCatalogAction and MS.IsTargetClickCatalogAction(actId) and actId ~= 5207) then
					nd.targetId   = 0
					nd.targetType = 0
					nd.speech     = ""
					if actId == 56 or (actId >= 4000 and actId <= 4008) or (MS.IsTargetClickCatalogAction and MS.IsTargetClickCatalogAction(actId)) then
						cleanNodes[#cleanNodes + 1] = nd
					end
				elseif speech ~= "" and (string.find(speech, "HandleSingleLeftClkTarget%s*%(%s*%d+%s*%)") or string.find(speech, "DragSlotDropObjectToObject")) then
					if actId == 56 or (actId >= 4000 and actId <= 4008) then
						nd.targetId   = 0
						nd.targetType = 0
						nd.speech     = ""
						cleanNodes[#cleanNodes + 1] = nd
					end
					-- Orphan hardcoded-serial script step: intentionally excluded
				else
					local tt = tonumber(nd.targetType) or 0
					if tt == 4 or tt < 0 or tt > 4 or (tonumber(nd.targetId) or 0) > 0 then
						nd.targetType = 0
						nd.targetId   = 0
					end
					cleanNodes[#cleanNodes + 1] = nd
				end
			end
		end
	end

	copy.nodes = cleanNodes
	return copy
end

function MS.ExportLocalMacroEntryById(targetMacroId, sanitize, fallbackName)
	local tid = tonumber(targetMacroId) or 0
	if tid <= 0 then return nil end
	local barId = StaticMacroBarId()
	local mIdx = nil
	if MacroSystemGetMacroIndexById then
		local okIdx, idxVal = pcall(MacroSystemGetMacroIndexById, tid)
		if okIdx and tonumber(idxVal) and tonumber(idxVal) > 0 then
			mIdx = tonumber(idxVal)
		end
	end
	if not mIdx then
		local allUser = MS.GetUserMacroIndices()
		for i = 1, #allUser do
			local cand = allUser[i]
			local mid = tonumber(UserActionGetId and UserActionGetId(barId, cand, 0)) or 0
			if mid == tid then
				mIdx = cand
				break
			end
		end
	end
	if not mIdx or mIdx <= 0 or MS.IsInternalRunnerMacro(mIdx) then return nil end

	local nameUtf8 = string.gsub(WToUtf8(UserActionMacroGetName(barId, mIdx)), "^%s*(.-)%s*$", "%1")
	if nameUtf8 == "" then
		nameUtf8 = (type(fallbackName) == "string" and fallbackName ~= "") and fallbackName or string.format("Macro_%d", tid)
	end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return nil end
	local outDoc = (sanitize ~= false) and (MS.SanitizeDocForCrossCharacter(doc) or doc) or doc

	local iconId = MS.GetEffectiveMacroIconId(mIdx, outDoc)
	local repOn  = (UserActionMacroGetRepeatEnabled and UserActionMacroGetRepeatEnabled(barId, mIdx)) == true
	local docRaw = MS.SerializeDoc(outDoc)
	local docCopy = MS.DeserializeDoc(docRaw) or outDoc

	return {
		name          = nameUtf8,
		iconId        = tonumber(iconId) or 0,
		repeatEnabled = repOn,
		docRaw        = docRaw,
		doc           = docCopy,
	}
end

function MS.EnsureTemplateMacroOnCharacter(entry)
	if type(entry) ~= "table" or not entry.name or entry.name == "" then
		return 0, 0, nil
	end
	local rawDoc = MS.DeserializeDoc(entry.docRaw or "") or {
		ver            = 1,
		customTileType = 0,
		customTileHue  = 0,
		customIconId   = 0,
		repeatCount    = 2,
		nodes          = {},
	}
	local sanDoc = MS.SanitizeDocForCrossCharacter(rawDoc) or rawDoc
	local sanEntry = {
		name          = entry.name,
		iconId        = tonumber(entry.iconId) or 0,
		repeatEnabled = (entry.repeatEnabled == true),
		docRaw        = MS.SerializeDoc(sanDoc),
		doc           = sanDoc,
	}
	local targetIdx = MS.ApplySharedEntryToCharacter(sanEntry, true)
	if not targetIdx or targetIdx <= 0 then
		return 0, 0, nil
	end
	local barId = StaticMacroBarId()
	local macroId = tonumber(UserActionGetId and UserActionGetId(barId, targetIdx, 0)) or 0
	local effIcon = tonumber(UserActionGetIconId and UserActionGetIconId(barId, targetIdx, 0)) or tonumber(entry.iconId) or 0
	return macroId, effIcon, targetIdx
end

function MS.BuildSharedEntryFromLocal(mIdx)
	if not mIdx or mIdx <= 0 or MS.IsInternalRunnerMacro(mIdx) then return nil end
	local barId = StaticMacroBarId()
	local nameUtf8 = string.gsub(WToUtf8(UserActionMacroGetName(barId, mIdx)), "^%s*(.-)%s*$", "%1")
	if nameUtf8 == "" then
		nameUtf8 = string.format("マクロ %d", mIdx)
	end
	if MS.IsInternalRunnerMacroName(nameUtf8) then
		return nil
	end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return nil end
	local sanDoc = MS.SanitizeDocForCrossCharacter(doc) or doc

	local iconId = MS.GetEffectiveMacroIconId(mIdx, sanDoc)
	local repOn  = (UserActionMacroGetRepeatEnabled and UserActionMacroGetRepeatEnabled(barId, mIdx)) == true
	local docRaw = MS.SerializeDoc(sanDoc)
	local docCopy = MS.DeserializeDoc(docRaw) or sanDoc

	return {
		name          = nameUtf8,
		iconId        = tonumber(iconId) or 0,
		repeatEnabled = repOn,
		docRaw        = docRaw,
		doc           = docCopy,
	}
end

function MS.SaveMacroToShared(mIdx, silent)
	mIdx = tonumber(mIdx) or MS.GetValidSelectedMacroIndex()
	if not mIdx then
		if not silent then NotifyUser("共有へ保存するマクロを選択してください。", true) end
		return false
	end
	-- Always reload from disk first so macros saved on another account/client instance are merged cleanly!
	local list = MS.LoadSharedMacros(true)
	local entry = MS.BuildSharedEntryFromLocal(mIdx)
	if not entry then return false end

	local replaced = false
	for i = 1, #list do
		if list[i].name == entry.name then
			list[i] = entry
			replaced = true
			break
		end
	end
	if not replaced then
		list[#list + 1] = entry
	end

	-- Explicit user save clears any tombstone for this macro name
	if MS._SharedDeletedNames then
		MS._SharedDeletedNames[entry.name] = nil
	end
	if entry.name == MS.PT_FOCUS_MACRO_NAME then
		MS._SharedPtFocusDeleted = false
	end
	MS.ConfirmSharedPushAll = false
	MS.ConfirmSharedDelName = nil
	MS.SaveSharedMacros()

	if not silent then
		NotifyUser(
			string.format("『%s』を全アカ共有ライブラリへ%sしました（キー割当は共有外）。", entry.name, replaced and "上書き更新" or "保存"),
			false
		)
	end
	MS.RefreshUI()
	return true
end

function MS.PushAllLocalMacrosToShared(silent, bypassConfirm)
	local allUser = MS.GetUserMacroIndices()
	if #allUser == 0 then
		if not silent then
			NotifyUser("このキャラには共有登録できるマクロがありません。", true)
		end
		return 0, 0
	end
	if not bypassConfirm and not MS.ConfirmSharedPushAll then
		MS.ConfirmSharedPushAll = true
		NotifyUser(string.format("もう一度押すと、このキャラの全 %d 件のマクロを全アカ共有へ一括登録します。", #allUser), true)
		MS.RefreshUI()
		return 0, 0
	end

	MS.ConfirmSharedPushAll = false
	local list = MS.LoadSharedMacros(true)
	local addedCnt, updatedCnt = 0, 0

	for _, mIdx in ipairs(allUser) do
		local entry = MS.BuildSharedEntryFromLocal(mIdx)
		if entry then
			-- R-01-100: During silent background sync (e.g., LayoutTemplates.SaveTemplate), never resurrect explicitly deleted shared macros
			local isDeletedTombstone = (MS._SharedDeletedNames and MS._SharedDeletedNames[entry.name] == true)
				or (entry.name == MS.PT_FOCUS_MACRO_NAME and MS._SharedPtFocusDeleted == true)
			if silent and isDeletedTombstone then
				-- Respect explicit shared deletion tombstone
			else
				if not silent then
					if MS._SharedDeletedNames then MS._SharedDeletedNames[entry.name] = nil end
					if entry.name == MS.PT_FOCUS_MACRO_NAME then MS._SharedPtFocusDeleted = false end
				end
				local found = false
				for j = 1, #list do
					if list[j].name == entry.name then
						list[j] = entry
						updatedCnt = updatedCnt + 1
						found = true
						break
					end
				end
				if not found then
					list[#list + 1] = entry
					addedCnt = addedCnt + 1
				end
			end
		end
	end

	MS.SaveSharedMacros()
	if not silent then
		NotifyUser(string.format("全アカ共有へ一括登録完了（新規 %d件 / 更新 %d件）。別アカでも即取込できます！", addedCnt, updatedCnt), false)
		MS.RefreshUI()
	end
	return addedCnt, updatedCnt
end

function MS.FindLocalUserMacroByName(targetName)
	if not targetName or targetName == "" then return nil end
	local barId = StaticMacroBarId()
	local allUser = MS.GetUserMacroIndices()
	for i = 1, #allUser do
		local mIdx = allUser[i]
		local nm = string.gsub(WToUtf8(UserActionMacroGetName(barId, mIdx)), "^%s*(.-)%s*$", "%1")
		if nm == targetName then
			return mIdx
		end
	end
	return nil
end

function MS.FindLocalMacroIdByName(targetName)
	local mIdx = MS.FindLocalUserMacroByName(targetName)
	if not mIdx then return 0, 0, nil end
	local barId = StaticMacroBarId()
	local macroId = tonumber(UserActionGetId and UserActionGetId(barId, mIdx, 0)) or 0
	local iconId  = tonumber(UserActionGetIconId and UserActionGetIconId(barId, mIdx, 0)) or 0
	return macroId, iconId, mIdx
end

function MS.GetLocalMacroNameById(targetMacroId)
	local tid = tonumber(targetMacroId) or 0
	if tid <= 0 then return nil end
	local barId = StaticMacroBarId()
	local allUser = MS.GetUserMacroIndices()
	for i = 1, #allUser do
		local mIdx = allUser[i]
		local mid = tonumber(UserActionGetId and UserActionGetId(barId, mIdx, 0)) or 0
		if mid == tid then
			local nm = string.gsub(WToUtf8(UserActionMacroGetName(barId, mIdx)), "^%s*(.-)%s*$", "%1")
			if nm ~= "" then
				return nm
			end
		end
	end
	return nil
end

function MS.ApplySharedEntryToCharacter(entry, silent)
	if not entry or not entry.name or entry.name == "" then return nil, false end
	local barId = StaticMacroBarId()
	local existingIdx = MS.FindLocalUserMacroByName(entry.name)
	local targetIdx = existingIdx
	local isUpdate = (existingIdx ~= nil)

	if not targetIdx then
		targetIdx = MacroSystemAddMacroItem()
		if not targetIdx or targetIdx <= 0 then
			if not silent then NotifyUser("マクロ枠の追加に失敗しました。", true) end
			return nil, false
		end
		local safeW = W(entry.name)
		if Interface and Interface.SanitizeWStringForXml then
			safeW = Interface.SanitizeWStringForXml(safeW)
		end
		UserActionMacroSetName(barId, targetIdx, safeW)
	end

	-- Note: Existing local keybindings on existingIdx are intentionally untouched!
	if UserActionMacroSetRepeatEnabled then
		UserActionMacroSetRepeatEnabled(barId, targetIdx, entry.repeatEnabled == true)
	end

	local rawDoc = MS.DeserializeDoc(entry.docRaw or "") or {
		ver            = 1,
		customTileType = 0,
		customTileHue  = 0,
		customIconId   = 0,
		repeatCount    = 2,
		nodes          = {},
	}
	local newDoc = MS.SanitizeDocForCrossCharacter(rawDoc) or rawDoc

	local effIcon = tonumber(newDoc.customIconId) or 0
	if effIcon <= 0 then
		effIcon = tonumber(entry.iconId) or 0
	end
	if (tonumber(newDoc.customTileType) or 0) > 0 then
		UserActionSetIconId(barId, targetIdx, 0, (effIcon > 0) and effIcon or 632)
	elseif effIcon > 0 then
		UserActionSetIconId(barId, targetIdx, 0, effIcon)
	else
		UserActionSetIconId(barId, targetIdx, 0, 0)
	end

	local macroId = tonumber(UserActionGetId(barId, targetIdx, 0)) or 0
	if macroId > 0 then
		MS.DocsById[macroId] = newDoc
	end
	MS.CompileMacroToNative(targetIdx, newDoc)
	if HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot and macroId > 0 then
		pcall(HotbarSystem.UpdateMacroReferenceSlot, macroId)
	end

	if not silent then
		MS.SelectedMacroIdx = targetIdx
		MS.SelectedMacroId  = macroId
		NotifyUser(
			string.format("共有マクロ『%s』をこのキャラへ%sしました。", entry.name, isUpdate and "上書き反映（ホットバー・キー維持）" or "追加"),
			false
		)
		MS.RefreshUI()
	end
	return targetIdx, isUpdate
end

function MS.PullAllSharedMacrosToCharacter(silent)
	local list = MS.LoadSharedMacros(true)
	if #list == 0 then
		if not silent then
			NotifyUser("全アカ共有ライブラリに保存されたマクロがまだありません。", true)
		end
		return 0, 0
	end
	local addedCnt, updatedCnt = 0, 0
	local lastIdx = nil
	for i = 1, #list do
		local tIdx, wasUpdate = MS.ApplySharedEntryToCharacter(list[i], true)
		if tIdx then
			lastIdx = tIdx
			if wasUpdate then
				updatedCnt = updatedCnt + 1
			else
				addedCnt = addedCnt + 1
			end
		end
	end
	if lastIdx and not MS.GetValidSelectedMacroIndex() then
		MS.SelectedMacroIdx = lastIdx
	end
	if not silent then
		NotifyUser(
			string.format("全アカ共有から %d 件を取込完了！（新規追加 %d件 / 同名更新 %d件）", addedCnt + updatedCnt, addedCnt, updatedCnt),
			false
		)
		MS.RefreshUI()
	end
	return addedCnt, updatedCnt
end

function MS.DeleteSharedMacroBySlot(rowSlot)
	local curList = MS.LoadSharedMacros(false)
	local sIdx = ((tonumber(MS.SharedPage) or 1) - 1) * MS.SHARED_ROWS + (tonumber(rowSlot) or 0)
	local entry = curList[sIdx]
	if not entry then return end

	if MS.ConfirmSharedDelName ~= entry.name then
		MS.ConfirmSharedDelName = entry.name
		NotifyUser("もう一度『削除実行』を押すと、共有ライブラリから『" .. entry.name .. "』を永続削除します（各キャラ作成済みのマクロは消えません）。", true)
		MS.RefreshUI()
		return
	end

	local removedName = entry.name
	MS.ConfirmSharedDelName = nil

	-- R-01-100: Force-reload latest shared store from disk before deleting to prevent 2-client stale cache resurrection
	local list = MS.LoadSharedMacros(true)
	for i = #list, 1, -1 do
		if list[i] and list[i].name == removedName then
			table.remove(list, i)
		end
	end
	MS._SharedDeletedNames = MS._SharedDeletedNames or {}
	MS._SharedDeletedNames[removedName] = true
	if removedName == MS.PT_FOCUS_MACRO_NAME then
		MS._SharedPtFocusDeleted = true
		if Interface and Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "Artemis_Deleted_SharedPTFocus", true)
		end
	end
	local okSave = MS.SaveSharedMacros()
	local maxP = math.max(1, math.ceil(#list / MS.SHARED_ROWS))
	if MS.SharedPage > maxP then MS.SharedPage = maxP end
	if okSave then
		NotifyUser("共有ライブラリから『" .. removedName .. "』を永続削除しました。", false)
	end
	MS.RefreshUI()
end

function MS.InsertNodeAtCursor(doc, node, targetAfterIdx)
	if not doc or not doc.nodes or not node then return 1 end
	if #doc.nodes >= MS.MAX_NODES then
		NotifyUser(string.format("1つのマクロに登録できる上限（%d行）に達しています。", MS.MAX_NODES), true)
		return #doc.nodes
	end
	local after = tonumber(targetAfterIdx)
	if after == nil then after = MS.InsertAfterIdx end
	if after == -1 then
		table.insert(doc.nodes, 1, node)
		MS.InsertAfterIdx = 1
		return 1
	end
	if after <= 0 or after >= #doc.nodes then
		doc.nodes[#doc.nodes + 1] = node
		MS.InsertAfterIdx = 0
		return #doc.nodes
	end
	local insPos = after + 1
	table.insert(doc.nodes, insPos, node)
	MS.InsertAfterIdx = insPos
	return insPos
end

-- Unified step configurator that works identically whether the macro contains `IF` conditions or not!
function MS.ConfigureCatalogActionStep(mIdx, nodeIdx, isPostInsert)
	mIdx    = tonumber(mIdx) or MS.GetValidSelectedMacroIndex()
	nodeIdx = tonumber(nodeIdx) or 0
	if not mIdx or mIdx <= 0 or nodeIdx <= 0 then return false end

	local doc  = MS.GetOrLoadDoc(mIdx)
	local node = doc and doc.nodes and doc.nodes[nodeIdx]
	if not node or node.kind ~= "action" then return false end

	local actId   = tonumber(node.actId) or 0
	local actType = tonumber(node.actType) or 0
	local barId   = StaticMacroBarId()

	-- 1. Target-Click Catalog Actions (Mount 5600..5611, Ethereal 5736, Petball 5500..5514, Instrument 5800..5867, Boat 5156, Type 5207)
	if MS.IsTargetClickCatalogAction(actId) then
		MS._PendingCatalogTargetStep = {
			macroIndex = mIdx,
			nodeIdx    = nodeIdx,
			actId      = actId,
		}
		local lWin = MS.EnsureListenerWindow()
		WindowUnregisterEventHandler(lWin, SystemData.Events.TARGET_SEND_ID_CLIENT)
		WindowRegisterEventHandler(lWin, SystemData.Events.TARGET_SEND_ID_CLIENT, "ArtemisMacro.OnCatalogStepTargetReceived")

		local msg = "画面上で登録したい対象をクリックしてください。"
		if actId >= 5600 and actId <= 5611 then
			msg = "騎乗・下馬する対象のマウント（ペットまたはアイテム）をクリックしてください。"
		elseif actId == 5736 then
			msg = "エセリアルマウント（彫像）をクリックしてください。"
		elseif actId >= 5500 and actId <= 5514 then
			msg = "登録するペット召喚クリスタルボールをクリックしてください。"
		elseif actId >= 5800 and actId <= 5867 then
			msg = "演奏に使用する楽器をクリックしてください。"
		elseif actId == 5156 then
			msg = "自分の船の舵輪（ホイール）をクリックしてください。"
		elseif actId == 5207 then
			msg = "ターゲットしたい種類（Type/Hue）の見本オブジェクトをクリックしてください。"
		end
		NotifyUser(msg, false)
		if WindowUtils and WindowUtils.SendOverheadText then
			pcall(WindowUtils.SendOverheadText, W(msg), 1152, true)
		end
		RequestTargetInfo()
		return true
	end

	-- 2. Target By Object ID (56 / 4000..4008 / TYPE_TARGET_BY_OBJECT_ID)
	if actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID or actId == 56 or (actId >= 4000 and actId <= 4008) then
		MS.RequestStepTargetObjectId(mIdx, nodeIdx)
		return true
	end

	-- 3. SmartTarget Filterable Actions (5201, 5202, 5204, 5209, 5211) — works in both IF and non-IF macros!
	if Artemis.SmartTarget and Artemis.SmartTarget.IsFilterableActionId and Artemis.SmartTarget.IsFilterableActionId(actId) then
		local ST  = Artemis.SmartTarget
		local def = ST.ACTION_DEFS and ST.ACTION_DEFS[actId]
		if def then
			local _, parsedNoto, parsedCount = nil, nil, nil
			if ST.ParseCommandText then
				_, parsedNoto, parsedCount = ST.ParseCommandText(node.speech or "")
			end
			local initialNoto = parsedNoto
			if not initialNoto and actId ~= 5204 and Artemis.TargetFilter and Artemis.TargetFilter.GetSavedDefaultNoto then
				initialNoto = Artemis.TargetFilter.GetSavedDefaultNoto()
			end
			initialNoto = initialNoto or def.defaultNoto
			local initialCount = parsedCount
				or (Artemis.TargetFilter and Artemis.TargetFilter.GetSavedDefaultCount and Artemis.TargetFilter.GetSavedDefaultCount())
				or def.defaultCount
				or 20

			if (node.speech or "") == "" or isPostInsert then
				node.speech = ST.BuildCommandCallback(def, initialNoto, initialCount)
				MS.CompileMacroToNative(mIdx, doc)
				MS.RefreshUI()
			end

			if Artemis.TargetFilter and Artemis.TargetFilter.Open then
				Artemis.TargetFilter.Open({
					title            = def.title,
					subtitle         = def.subtitle,
					notoString       = initialNoto,
					showCount        = (def.showCount == true),
					showParagonAvoid = (def.showParagonAvoid == true),
					count            = initialCount,
					onSave     = function(newNoto, newCount)
						local curDoc = MS.GetOrLoadDoc(mIdx)
						local curNode = curDoc and curDoc.nodes and curDoc.nodes[nodeIdx]
						if curNode then
							curNode.speech = ST.BuildCommandCallback(def, newNoto, newCount)
							MS.CompileMacroToNative(mIdx, curDoc)
							MS.RefreshUI()
							NotifyUser("『" .. SanitizeSingleLineUtf8(def.name or def.title or "ターゲット") .. "』のフィルター設定を保存しました。", false)
						end
					end,
				})
				return true
			end
		end
	end

	-- 4. Opaque C++ Action Editors (Equip / Unequip / ArmDisarm / Resource)
	if actType == SystemData.UserAction.TYPE_EQUIP_ITEMS
		or actType == SystemData.UserAction.TYPE_UNEQUIP_ITEMS
		or actType == SystemData.UserAction.TYPE_ARM_DISARM
		or actType == SystemData.UserAction.TYPE_TARGET_BY_RESOURCE then
		if not MS.HasConditionNodes(doc) and MS._OrigOpenEditWindow then
			pcall(MS._OrigOpenEditWindow, actType, MS.WindowName, barId, mIdx, nodeIdx, actId)
		elseif not isPostInsert then
			NotifyUser("条件分岐(IF)内での着せ替えは『エージェント統合管理 (装備セット 5709)』または装備品の直接ドラッグ登録をご活用ください。", false)
		end
		return true
	end

	return false
end

function MS.OnCatalogStepTargetReceived()
	local lWin = MS.ListenerWinName
	if DoesWindowNameExist(lWin) then
		WindowUnregisterEventHandler(lWin, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	local req = MS._PendingCatalogTargetStep
	MS._PendingCatalogTargetStep = nil
	if not req then return end

	local objId = SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId) or 0
	if objId <= 0 then
		NotifyUser("対象の選択がキャンセルされました（行の [内容編集] ボタンからいつでも設定できます）。", true)
		MS.RefreshUI()
		return
	end

	local doc  = MS.GetOrLoadDoc(req.macroIndex)
	local node = doc and doc.nodes and doc.nodes[req.nodeIdx]
	if not node then return end

	local actId = tonumber(req.actId) or tonumber(node.actId) or 0
	if actId == 5736 then
		node.speech = string.format("script DragSlotDropObjectToObjectAtIndex(%d,0)", objId)
	elseif actId == 5207 then
		local needUnreg = false
		if WindowData and WindowData.ObjectInfo and not WindowData.ObjectInfo[objId] and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objId)
			needUnreg = true
		end
		local item = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objId]
		local objType = (item and tonumber(item.objectType)) or 0
		local hueId   = (item and tonumber(item.hueId)) or 0
		if needUnreg and UnregisterWindowData then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objId)
		end
		if objType > 0 then
			node.speech = string.format("script Actions.TargetByType(%d, %d)", objType, hueId)
		else
			node.speech = string.format("script HandleSingleLeftClkTarget(%d)", objId)
		end
	else
		node.speech = string.format("script HandleSingleLeftClkTarget(%d)", objId)
	end

	MS.CompileMacroToNative(req.macroIndex, doc)
	NotifyUser("『" .. MS.DescribeActionNode(node) .. "』を設定しました。", false)
	MS.RefreshUI()
end

local function TriggerPostInsertConfigurator(barId, mIdx, doc, insPos, step, isOpaque)
	local actId = tonumber(step.actId) or 0
	if MS.ConfigureCatalogActionStep(mIdx, insPos, true) then
		return
	end

	-- Prompt immediately when dropping/adding a blank free-speech action (Say / Whisper / Yell / Emote / UserCommand)
	if MS.IsEditableFreeSpeechAction(step.actType, actId) and (step.speech or "") == "" then
		MS.PromptEditStepSpeech(insPos)
	end
end

-- Captures any dragged Spell, Skill, Ability, Action, Hotbar Slot, or Backpack/Paperdoll Item onto the flowchart!
function MS.TryConsumeDroppedStep(dropAfterNodeIdx)
	local drag = SystemData and SystemData.DragItem
	if not drag or drag.DragType == SystemData.DragItem.TYPE_NONE then
		return false
	end

	-- If Condition Builder is open on the Item Count tab, adopt the dropped item into Condition Draft!
	if MS.ActiveOverlay == "cond" and MS.CondDraft and (MS.CondDraft.condType == "item_count_ge" or MS.CondDraft.condType == "item_count_le") then
		if drag.DragType == SystemData.DragItem.TYPE_ITEM then
			local iType = tonumber(drag.itemType) or (DragWindow and DragWindow.LastDraggedItem and tonumber(DragWindow.LastDraggedItem.objectType)) or 0
			local iHue  = tonumber(drag.itemHueId) or (DragWindow and DragWindow.LastDraggedItem and tonumber(DragWindow.LastDraggedItem.hueId)) or 0
			if DragSlotAutoPickup then pcall(DragSlotAutoPickup) end
			if iType > 0 then
				MS.CondDraft.itemType = iType
				MS.CondDraft.itemHue  = -1
				MS.CondDraft.itemName = MS.ResolveItemName(iType)
				NotifyUser("条件アイテムに『" .. MS.CondDraft.itemName .. "』を設定しました。", false)
				MS.RefreshUI()
				return true
			end
		end
	end

	-- If Icon Picker overlay is open, adopt the dropped item/action as the Macro's Icon!
	if MS.ActiveOverlay == "icon" then
		return MS.TryAdoptDroppedIcon()
	end

	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then
		MS.CreateNewMacro()
		mIdx = MS.GetValidSelectedMacroIndex()
		if not mIdx then return false end
	end

	local doc, macroId = MS.GetOrLoadDoc(mIdx)
	if not doc then return false end

	-- Prevent recursive self-macro drop
	if drag.DragType == SystemData.DragItem.TYPE_MACRO or tonumber(drag.actionType) == SystemData.UserAction.TYPE_MACRO_REFERENCE or tonumber(drag.actionType) == SystemData.UserAction.TYPE_MACRO then
		NotifyUser("マクロの中に別のマクロを入れることはできません（条件分岐IFをご活用ください）。", true)
		return false
	end

	local isPhysicalItemDrag = (drag.DragType == SystemData.DragItem.TYPE_ITEM)
	local preDragItem = isPhysicalItemDrag and DragWindow and DragWindow.LastDraggedItem or nil
	local preItemType = isPhysicalItemDrag and ((tonumber(drag.itemType) or 0) > 0 and tonumber(drag.itemType) or (preDragItem and tonumber(preDragItem.objectType)) or 0) or 0
	local preItemHue  = isPhysicalItemDrag and ((tonumber(drag.itemHueId) or 0) > 0 and tonumber(drag.itemHueId) or (preDragItem and tonumber(preDragItem.hueId)) or 0) or 0
	local draggedActId  = tonumber(drag.actionId) or 0
	local draggedIconId = tonumber(drag.actionIconId) or 0

	-- Intercept Macro-only Condition Action Icon (5795) dropped from ActionsWindow!
	if draggedActId == MS.COND_ACTION_ID then
		local barId  = StaticMacroBarId()
		local curNum = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
		pcall(DragSlotDropAction, barId, mIdx, curNum + 1)
		local afterN = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or curNum
		if afterN > curNum then
			UserActionMacroRemoveAction(barId, mIdx, afterN)
		end
		if dropAfterNodeIdx and dropAfterNodeIdx > 0 then
			MS.InsertAfterIdx = dropAfterNodeIdx
		end
		MS.OpenConditionBuilderForNew()
		return true
	end

	local barId  = StaticMacroBarId()
	local curNum = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
	local tempSlot = curNum + 1

	local dropOk = DragSlotDropAction(barId, mIdx, tempSlot)
	local afterNum = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or curNum
	if not dropOk and afterNum <= curNum then
		return false
	end

	local capturedSlot = math.max(1, afterNum)
	local step = MS.ReadNativeStep(mIdx, capturedSlot)
	if MS.IsItemActionType(step.actType) then
		if step.itemType <= 0 and preItemType > 0 then
			step.itemType = preItemType
			step.itemHue  = preItemHue
		end
	else
		step.itemType = 0
		step.itemHue  = 0
	end

	local catIdx, catAd = nil, nil
	if ActionsWindow and ActionsWindow.ConsumeLastDraggedAction then
		catIdx, catAd = ActionsWindow.ConsumeLastDraggedAction(step.actType, draggedActId)
	end
	local effCatalogId = nil
	if draggedActId >= 4000 or draggedActId == 50 or draggedActId == 53 or draggedActId == 54 then
		effCatalogId = draggedActId
	elseif catIdx and (catIdx >= 4000 or catIdx == 50 or catIdx == 53 or catIdx == 54) then
		effCatalogId = catIdx
	end

	if effCatalogId and ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[effCatalogId] then
		local ad = ActionsWindow.ActionData[effCatalogId]
		step.actId = effCatalogId
		if (tonumber(ad.iconId) or 0) > 0 then
			step.iconId = tonumber(ad.iconId)
		end
		local cb = ad.callback
		if cb and step.speech == "" then
			step.speech = WToUtf8(cb)
		end
	elseif ActionsWindow and ActionsWindow.isAction and ActionsWindow.isAction(step.actType) and step.actType ~= SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		-- Normalize built-in action IDs to 0 so C++ enum values (e.g. 51) never masquerade as ActionData[51]
		step.actId = 0
		if catAd and (tonumber(catAd.iconId) or 0) > 0 then
			step.iconId = tonumber(catAd.iconId)
		elseif draggedIconId > 0 and (tonumber(step.iconId) or 0) <= 0 then
			step.iconId = draggedIconId
		end
	elseif draggedIconId > 0 and (tonumber(step.iconId) or 0) <= 0 then
		step.iconId = draggedIconId
	end

	-- Default target type to Current Target for offensive/targeted spells or Self for bandages/potions if unset
	if MS.CanNodeHaveTarget(step) and (tonumber(step.targetType) or 0) == 0 then
		if step.actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE or step.actType == SystemData.UserAction.TYPE_USE_ITEM then
			step.targetType = SystemData.Hotbar.TargetType.TARGETTYPE_SELF
		else
			step.targetType = SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT
		end
	end

	local insPos = MS.InsertNodeAtCursor(doc, step, dropAfterNodeIdx)
	MS.AutoAssignIconFromSteps(mIdx, false)
	local isOpaque = (
		step.actType == SystemData.UserAction.TYPE_EQUIP_ITEMS
		or step.actType == SystemData.UserAction.TYPE_UNEQUIP_ITEMS
		or step.actType == SystemData.UserAction.TYPE_ARM_DISARM
		or step.actType == SystemData.UserAction.TYPE_TARGET_BY_RESOURCE
	)
	MS.CompileMacroToNative(mIdx, doc, isOpaque and insPos == afterNum)

	-- Ensure visible page follows inserted step
	MS.FlowPage = math.max(1, math.ceil(insPos / MS.FLOW_ROWS))
	MS.RefreshUI()
	NotifyUser("ステップ『" .. MS.DescribeActionNode(step) .. "』を追加しました。", false)

	TriggerPostInsertConfigurator(barId, mIdx, doc, insPos, step, isOpaque)
	return true
end

function MS.AppendActionFromCatalog(actionIndex)
	actionIndex = tonumber(actionIndex) or 0
	if actionIndex <= 0 then return false end
	if ActionsWindow and ActionsWindow.EnsureActionDataInitialized then
		ActionsWindow.EnsureActionDataInitialized()
	end
	local aData = ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[actionIndex]
	if not aData then return false end

	MS.ShowWindow()

	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then
		MS.CreateNewMacro()
		mIdx = MS.GetValidSelectedMacroIndex()
		if not mIdx then return false end
	end

	if actionIndex == MS.COND_ACTION_ID then
		MS.OpenConditionBuilderForNew()
		return true
	elseif aData.type == SystemData.UserAction.TYPE_DELAY then
		MS.AddDelayStep()
		return true
	end

	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return false end

	local cActId = (ActionsWindow and ActionsWindow.ComputeCActionId) and ActionsWindow.ComputeCActionId(actionIndex, aData) or 0
	local speechStr = (aData.callback and aData.callback ~= L"") and WToUtf8(aData.callback) or ""

	local step = {
		kind       = "action",
		actType    = tonumber(aData.type) or 0,
		actId      = cActId,
		iconId     = tonumber(aData.iconId) or 0,
		targetType = 0,
		targetId   = 0,
		delay      = 0,
		speech     = speechStr,
		itemType   = 0,
		itemHue    = 0,
	}
	if MS.CanNodeHaveTarget(step) then
		step.targetType = SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT
	end

	local insPos = MS.InsertNodeAtCursor(doc, step)
	MS.AutoAssignIconFromSteps(mIdx, false)
	MS.CompileMacroToNative(mIdx, doc)

	MS.ActiveOverlay = nil
	MS.FlowPage = math.max(1, math.ceil(insPos / MS.FLOW_ROWS))
	MS.RefreshUI()
	NotifyUser("ステップ『" .. MS.DescribeActionNode(step) .. "』をマクロに追加しました。", false)

	local isOpaque = (
		step.actType == SystemData.UserAction.TYPE_EQUIP_ITEMS
		or step.actType == SystemData.UserAction.TYPE_UNEQUIP_ITEMS
		or step.actType == SystemData.UserAction.TYPE_ARM_DISARM
		or step.actType == SystemData.UserAction.TYPE_TARGET_BY_RESOURCE
	)
	TriggerPostInsertConfigurator(StaticMacroBarId(), mIdx, doc, insPos, step, isOpaque)
	return true
end

function MS.AddDelayStep()
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then
		MS.CreateNewMacro()
		mIdx = MS.GetValidSelectedMacroIndex()
		if not mIdx then return end
	end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end

	local delayIcon = 640
	if ActionsWindow and ActionsWindow.GetActionDataForType then
		local ad = ActionsWindow.GetActionDataForType(SystemData.UserAction.TYPE_DELAY)
		if ad and ad.iconId then delayIcon = ad.iconId end
	end
	local node = {
		kind       = "action",
		actType    = SystemData.UserAction.TYPE_DELAY,
		actId      = 0,
		iconId     = delayIcon,
		targetType = 0,
		targetId   = 0,
		delay      = 0.5,
		speech     = "",
		itemType   = 0,
		itemHue    = 0,
	}
	local pos = MS.InsertNodeAtCursor(doc, node)
	MS.CompileMacroToNative(mIdx, doc)
	MS.ActiveOverlay = nil
	MS.FlowPage = math.max(1, math.ceil(pos / MS.FLOW_ROWS))
	MS.RefreshUI()
	NotifyUser("待機ステップ (0.5秒) を追加しました。行の [-0.1s] [+0.1s] で秒数を調整できます。", false)
end

function MS.AddSpeechStep()
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then
		MS.CreateNewMacro()
		mIdx = MS.GetValidSelectedMacroIndex()
		if not mIdx then return end
	end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end

	local spType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_SAY) or 0
	local spIcon = 620
	if ActionsWindow and ActionsWindow.GetActionDataForType then
		local ad = ActionsWindow.GetActionDataForType(spType)
		if ad and ad.iconId then spIcon = ad.iconId end
	end
	local node = {
		kind       = "action",
		actType    = spType,
		actId      = 0,
		iconId     = spIcon,
		targetType = 0,
		targetId   = 0,
		delay      = 0,
		speech     = "all kill",
		itemType   = 0,
		itemHue    = 0,
	}
	local pos = MS.InsertNodeAtCursor(doc, node)
	MS.CompileMacroToNative(mIdx, doc)
	MS.ActiveOverlay = nil
	MS.FlowPage = math.max(1, math.ceil(pos / MS.FLOW_ROWS))
	MS.RefreshUI()
	MS.PromptEditStepSpeech(pos)
end

function MS.AddItemPresetStep(preset)
	if not preset then return end
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then
		MS.CreateNewMacro()
		mIdx = MS.GetValidSelectedMacroIndex()
		if not mIdx then return end
	end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end

	-- Resolve C++ ObjectType actionId if possible via UserActionUseObjectType or ObjectType itself
	local actId = tonumber(preset.type) or 0
	local node = {
		kind       = "action",
		actType    = SystemData.UserAction.TYPE_USE_OBJECTTYPE,
		actId      = actId,
		iconId     = actId,
		targetType = SystemData.Hotbar.TargetType.TARGETTYPE_SELF,
		targetId   = 0,
		delay      = 0,
		speech     = "",
		itemType   = actId,
		itemHue    = tonumber(preset.hue) or 0,
	}
	local pos = MS.InsertNodeAtCursor(doc, node)
	MS.AutoAssignIconFromSteps(mIdx, false)
	MS.CompileMacroToNative(mIdx, doc)
	MS.ActiveOverlay = nil
	MS.FlowPage = math.max(1, math.ceil(pos / MS.FLOW_ROWS))
	MS.RefreshUI()
	NotifyUser("アイテム使用『" .. tostring(preset.name or preset.label) .. "』を追加しました。", false)
end

function MS.OpenConditionBuilderForNew()
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then
		MS.CreateNewMacro()
		mIdx = MS.GetValidSelectedMacroIndex()
		if not mIdx then return end
	end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end

	local curDepth = MS.GetDepthAfterNode(doc, MS.InsertAfterIdx)
	if curDepth >= MS.MAX_BRANCH_DEPTH then
		NotifyUser("条件分岐のネストは仕様により最大2段までです。外側（1段目またはルート）の行を選択して追加してください。", true)
		return
	end

	MS.EditingIfNodeIdx = nil
	MS.CondCat          = "target"
	MS.CondDraft        = MS.NewDefaultCondition()
	MS.CondDraft.withElse = true
	MS.ActiveOverlay    = "cond"
	MS.RefreshUI()
end

function MS.OpenConditionBuilderForEdit(nodeIdx)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	local n = doc and doc.nodes and doc.nodes[nodeIdx]
	if not n or n.kind ~= "if" then return end

	local layout = MS.ComputeFlowLayout(doc)
	local inf = layout[nodeIdx]

	MS.EditingIfNodeIdx = nodeIdx
	MS.CondDraft = {
		kind     = "if",
		condType = n.condType or "target_dist_le",
		val      = tonumber(n.val) or 1,
		op       = (n.op ~= nil) and tonumber(n.op) or 1,
		buffKey  = n.buffKey or "consecrate",
		itemType = tonumber(n.itemType) or 3847,
		itemHue  = (n.itemHue ~= nil) and tonumber(n.itemHue) or -1,
		itemName = n.itemName or "解毒POT (橙)",
		slot     = tonumber(n.slot) or 4,
		withElse = (inf and inf.elseIdx ~= nil) or false,
	}

	local ct = MS.CondDraft.condType
	if string.find(ct, "^target_") or string.find(ct, "^party_") then
		MS.CondCat = "target"
	elseif string.find(ct, "^self_hp") or string.find(ct, "^self_mana") or string.find(ct, "^self_stam") then
		MS.CondCat = "vitals"
	elseif string.find(ct, "^self_") then
		MS.CondCat = "state"
	elseif ct == "buff_state" then
		MS.CondCat = "buff"
	else
		MS.CondCat = "items"
	end

	MS.ActiveOverlay = "cond"
	MS.RefreshUI()
end

function MS.CommitConditionBuilder()
	local mIdx = MS.GetValidSelectedMacroIndex()
	local draft = MS.CondDraft
	if not mIdx or not draft then
		MS.ActiveOverlay = nil
		MS.RefreshUI()
		return
	end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end

	if MS.EditingIfNodeIdx then
		local idx = MS.EditingIfNodeIdx
		local targetNode = doc.nodes[idx]
		if targetNode and targetNode.kind == "if" then
			targetNode.condType = draft.condType
			targetNode.val      = draft.val
			targetNode.op       = draft.op
			targetNode.buffKey  = draft.buffKey
			targetNode.itemType = draft.itemType
			targetNode.itemHue  = draft.itemHue
			targetNode.itemName = draft.itemName
			targetNode.slot     = draft.slot

			-- Sync ELSE toggle if requested
			local layout = MS.ComputeFlowLayout(doc)
			local inf = layout[idx]
			if inf and inf.endIdx then
				if draft.withElse and not inf.elseIdx then
					table.insert(doc.nodes, inf.endIdx, { kind = "else" })
				elseif not draft.withElse and inf.elseIdx then
					MS.ToggleElseOnIfNode(idx, true)
				end
			end
		end
		NotifyUser("条件『" .. MS.FormatConditionSummary(targetNode, false) .. "』を更新しました。", false)
	else
		local curDepth = MS.GetDepthAfterNode(doc, MS.InsertAfterIdx)
		if curDepth >= MS.MAX_BRANCH_DEPTH then
			NotifyUser("条件分岐のネストは仕様により最大2段までです。", true)
			MS.ActiveOverlay = nil
			MS.RefreshUI()
			return
		end
		local newIf = {
			kind     = "if",
			condType = draft.condType,
			val      = draft.val,
			op       = draft.op,
			buffKey  = draft.buffKey,
			itemType = draft.itemType,
			itemHue  = draft.itemHue,
			itemName = draft.itemName,
			slot     = draft.slot,
		}
		local after = tonumber(MS.InsertAfterIdx) or 0
		local insPos
		if after == -1 then
			insPos = 1
		elseif after > 0 and after < #doc.nodes then
			insPos = after + 1
		else
			insPos = #doc.nodes + 1
		end
		table.insert(doc.nodes, insPos, newIf)
		if draft.withElse then
			table.insert(doc.nodes, insPos + 1, { kind = "else" })
			table.insert(doc.nodes, insPos + 2, { kind = "endif" })
		else
			table.insert(doc.nodes, insPos + 1, { kind = "endif" })
		end
		-- Position insertion cursor right inside the new IF (YES) branch so next added step goes directly inside!
		MS.InsertAfterIdx = insPos
		MS.FlowPage = math.max(1, math.ceil(insPos / MS.FLOW_ROWS))
		MS.AutoAssignIconFromSteps(mIdx, false)
		NotifyUser("条件分岐ブロックを追加しました！続けてYES側に実行したい呪文・行動を追加してください。", false)
	end

	MS.ActiveOverlay    = nil
	MS.EditingIfNodeIdx = nil
	MS.CompileMacroToNative(mIdx, doc)
	MS.RefreshUI()
end

function MS.ToggleElseOnIfNode(ifNodeIdx, silent)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end
	local layout = MS.ComputeFlowLayout(doc)
	local inf = layout[ifNodeIdx]
	if not inf or inf.kind ~= "if" or not inf.endIdx then return end

	if inf.elseIdx then
		-- Remove ELSE..ENDIF-1 nodes cleanly
		for k = inf.endIdx - 1, inf.elseIdx, -1 do
			table.remove(doc.nodes, k)
		end
		if not silent then
			NotifyUser("ELSE（条件不一致時）分岐を解除しました。", false)
		end
	else
		table.insert(doc.nodes, inf.endIdx, { kind = "else" })
		MS.InsertAfterIdx = inf.endIdx
		if not silent then
			NotifyUser("ELSE（条件不一致時）分岐を追加しました。", false)
		end
	end
	if MS.InsertAfterIdx > #doc.nodes then MS.InsertAfterIdx = 0 end
	MS.CompileMacroToNative(mIdx, doc)
	MS.RefreshUI()
end

----------------------------------------------------------------
-- 12. Step Manipulation (Reorder with 2-Stage Guard, Delete, Inline Edits)
----------------------------------------------------------------
function MS.MoveFlowNode(nodeIdx, dir)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc or not doc.nodes then return end
	local layout = MS.ComputeFlowLayout(doc)
	local inf = layout[nodeIdx]
	if not inf then return end

	local clone = {}
	for i = 1, #doc.nodes do clone[i] = doc.nodes[i] end

	if inf.kind == "if" and inf.endIdx then
		-- Move the entire IF .. END IF block cleanly as a unit!
		local bStart, bEnd = nodeIdx, inf.endIdx
		if dir < 0 then
			if bStart <= 1 then return end
			-- Extract block and insert at bStart - 1 (or before preceding block if preceding is an endif? Moving by 1 node allows entering/exiting outer IF cleanly if valid!)
			local prevPos = bStart - 1
			local block = {}
			for k = bStart, bEnd do block[#block + 1] = clone[k] end
			for k = bEnd, bStart, -1 do table.remove(clone, k) end
			for k = #block, 1, -1 do table.insert(clone, prevPos, block[k]) end
		else
			if bEnd >= #clone then return end
			local block = {}
			for k = bStart, bEnd do block[#block + 1] = clone[k] end
			for k = bEnd, bStart, -1 do table.remove(clone, k) end
			local nextPos = math.min(#clone + 1, bStart + 1)
			for k = #block, 1, -1 do table.insert(clone, nextPos, block[k]) end
		end
	elseif inf.kind == "action" then
		local target = nodeIdx + (dir < 0 and -1 or 1)
		if target < 1 or target > #clone then return end
		clone[nodeIdx], clone[target] = clone[target], clone[nodeIdx]
	else
		return
	end

	local valid, reason = MS.ValidateNodes(clone)
	if not valid then
		if reason == "max_depth_exceeded" then
			NotifyUser("条件分岐のネストは仕様により最大2段までです（これ以上深い階層には移動できません）。", true)
		end
		return
	end

	doc.nodes = clone
	MS.CompileMacroToNative(mIdx, doc)
	MS.RefreshUI()
end

function MS.DeleteFlowNode(nodeIdx)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc or not doc.nodes or not doc.nodes[nodeIdx] then return end

	local layout = MS.ComputeFlowLayout(doc)
	local inf = layout[nodeIdx]
	if not inf then return end

	if inf.kind == "if" and inf.endIdx then
		-- Unwrap the IF/ELSE/END IF markers while preserving any inner action steps, OR if empty remove the block!
		-- Wait: removing the entire IF..ENDIF block or unwrapping? Removing the IF wrapper (and ELSE/ENDIF markers) keeps the user's actions safe!
		-- Let's remove `endif`, `else` (if any), and `if` so inner actions are never lost by accident!
		table.remove(doc.nodes, inf.endIdx)
		if inf.elseIdx then
			table.remove(doc.nodes, inf.elseIdx)
		end
		table.remove(doc.nodes, nodeIdx)
		NotifyUser("IF条件枠を解除しました（中のアクションはそのまま残しています）。", false)
	elseif inf.kind == "else" and inf.ifIdx then
		MS.ToggleElseOnIfNode(inf.ifIdx, false)
		return
	elseif inf.kind == "action" then
		table.remove(doc.nodes, nodeIdx)
		NotifyUser("ステップを削除しました。", false)
	else
		return
	end

	if MS.InsertAfterIdx > #doc.nodes then
		MS.InsertAfterIdx = 0
	end
	MS.CompileMacroToNative(mIdx, doc)
	MS.RefreshUI()
end

function MS.CycleStepTarget(nodeIdx)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	local node = doc and doc.nodes and doc.nodes[nodeIdx]
	if not node or not MS.CanNodeHaveTarget(node) then return end

	local TT = SystemData.Hotbar.TargetType
	local order = { TT.TARGETTYPE_CURRENT, TT.TARGETTYPE_SELF, TT.TARGETTYPE_CURSOR }
	local cur = tonumber(node.targetType) or 0
	local nextT = order[1]
	for i = 1, #order do
		if cur == order[i] then
			nextT = order[(i % #order) + 1]
			break
		end
	end
	node.targetType = nextT
	MS.CompileMacroToNative(mIdx, doc)
	MS.RefreshUI()
end

function MS.OpenStepTargetMenu(nodeIdx, anchorWin)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	local node = doc and doc.nodes and doc.nodes[nodeIdx]
	if not node or not MS.CanNodeHaveTarget(node) or not ContextMenu then return end

	local TT  = SystemData.Hotbar.TargetType
	local cur = tonumber(node.targetType) or 0
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("対象: 現在のターゲット (Current)"), 0, "tgt_cur", nodeIdx, cur == TT.TARGETTYPE_CURRENT)
	ContextMenu.CreateLuaContextMenuItemWithString(W("対象: 自分自身 (Self)"), 0, "tgt_self", nodeIdx, cur == TT.TARGETTYPE_SELF)
	ContextMenu.CreateLuaContextMenuItemWithString(W("対象: カーソル表示 (Cursor)"), 0, "tgt_cursor", nodeIdx, cur == TT.TARGETTYPE_CURSOR)
	ContextMenu.CreateLuaContextMenuItemWithString(W("対象: 特定オブジェクトを選択..."), 0, "tgt_obj", nodeIdx, cur == TT.TARGETTYPE_OBJECT_ID)

	ContextMenu.ActivateLuaContextMenu(function(code, idxParam)
		local targetNode = doc.nodes and doc.nodes[idxParam]
		if not targetNode then return end
		if code == "tgt_cur" then
			targetNode.targetType = TT.TARGETTYPE_CURRENT
		elseif code == "tgt_self" then
			targetNode.targetType = TT.TARGETTYPE_SELF
		elseif code == "tgt_cursor" then
			targetNode.targetType = TT.TARGETTYPE_CURSOR
		elseif code == "tgt_obj" then
			MS.RequestStepTargetObjectId(mIdx, idxParam)
			return
		end
		MS.CompileMacroToNative(mIdx, doc)
		MS.RefreshUI()
	end)
end

function MS.RequestStepTargetObjectId(macroIndex, nodeIdx)
	MS._PendingTargetNode = { macroIndex = macroIndex, nodeIdx = nodeIdx }
	local lWin = MS.EnsureListenerWindow()
	WindowRegisterEventHandler(lWin, SystemData.Events.TARGET_SEND_ID_CLIENT, "ArtemisMacro.OnStepTargetReceived")
	NotifyUser("ゲーム画面上で対象にしたいオブジェクトやキャラクターをクリックしてください。", false)
	RequestTargetInfo()
end

function MS.OnStepTargetReceived()
	local lWin = MS.ListenerWinName
	if DoesWindowNameExist(lWin) then
		WindowUnregisterEventHandler(lWin, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	local req = MS._PendingTargetNode
	MS._PendingTargetNode = nil
	if not req then return end

	local objId = SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId) or 0
	if objId <= 0 then return end
	local doc = MS.GetOrLoadDoc(req.macroIndex)
	local node = doc and doc.nodes and doc.nodes[req.nodeIdx]
	if node then
		node.targetType = SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID
		node.targetId   = objId
		MS.CompileMacroToNative(req.macroIndex, doc)
		NotifyUser(string.format("対象オブジェクト (ID:%d) を登録しました。", objId), false)
		MS.RefreshUI()
	end
end

function MS.AdjustStepDelay(nodeIdx, delta)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	local node = doc and doc.nodes and doc.nodes[nodeIdx]
	if not node or node.actType ~= SystemData.UserAction.TYPE_DELAY then return end

	local cur = tonumber(node.delay) or 0.5
	local nxt = math.max(0.1, math.min(60.0, math.floor((cur + delta) * 10 + 0.5) / 10.0))
	node.delay = nxt
	MS.CompileMacroToNative(mIdx, doc)
	MS.RefreshUI()
end

function MS.PromptEditStepDelay(nodeIdx)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx or not RenameWindow or not RenameWindow.Create then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	local node = doc and doc.nodes and doc.nodes[nodeIdx]
	if not node then return end

	RenameWindow.Create({
		title        = W("待機時間 (Delay) の設定"),
		subtitle     = W("待機時間（秒）を 0.1〜60.0 の数値で入力してください:"),
		text         = W(string.format("%.1f", tonumber(node.delay) or 0.5)),
		maxChars     = 8,
		id           = nodeIdx,
		callfunction = function(_, enteredW)
			local v = tonumber(WToUtf8(enteredW))
			if v and v > 0 then
				node.delay = math.max(0.1, math.min(60.0, math.floor(v * 10 + 0.5) / 10.0))
				MS.CompileMacroToNative(mIdx, doc)
				MS.RefreshUI()
				NotifyUser(string.format("待機時間を %.1f 秒に変更しました。", node.delay), false)
			else
				NotifyUser("0.1〜60.0 の有効な数値を入力してください。", true)
			end
		end,
	})
end

function MS.PromptEditStepSpeech(nodeIdx)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	local node = doc and doc.nodes and doc.nodes[nodeIdx]
	if not node then return end

	-- Route catalog target-click actions (Mount, Petball, Instrument, Boat, Ethereal, Type),
	-- Target-by-Object-ID, and SmartTarget filter actions to their dedicated configurators!
	if MS.ConfigureCatalogActionStep(mIdx, nodeIdx, false) then
		return
	end

	if RenameWindow and RenameWindow.Create then
		RenameWindow.Create({
			title        = W("発言・コマンドの編集"),
			subtitle     = W("発言内容（例: all kill, bank）やコマンドを入力してください:"),
			text         = W((node.speech and node.speech ~= "") and node.speech or "all kill"),
			maxChars     = 100,
			id           = nodeIdx,
			callfunction = function(_, enteredW)
				local txt = string.gsub(WToUtf8(enteredW), "^%s*(.-)%s*$", "%1")
				if txt ~= "" then
					node.speech = txt
					MS.CompileMacroToNative(mIdx, doc)
					MS.RefreshUI()
					NotifyUser("発言・コマンドを『" .. Utf8Truncate(txt, 24, "..") .. "』に更新しました。", false)
				end
			end,
		})
	end
end

function MS.ClearAllSteps()
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	if MS.ConfirmClearIdx ~= mIdx then
		MS.ConfirmClearIdx = mIdx
		NotifyUser("もう一度『消去実行』を押すとこのマクロの全ステップを消去します（別マクロ選択でキャンセル）。", true)
		MS.RefreshUI()
		return
	end
	MS.ConfirmClearIdx = 0
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end
	doc.nodes = {}
	MS.InsertAfterIdx = 0
	MS.FlowPage = 1
	MS.CompileMacroToNative(mIdx, doc)
	MS.RefreshUI()
	NotifyUser("マクロ内の全ステップを消去しました（マクロ自体は保持されています）。", false)
end

function MS.TestSelectedMacro()
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc, macroId = MS.GetOrLoadDoc(mIdx)
	if not doc or #doc.nodes == 0 then
		NotifyUser("実行するステップがまだ登録されていません。", true)
		return
	end

	if MS.HasConditionNodes(doc) then
		local hasMountedCond = false
		for i = 1, #doc.nodes do
			local n = doc.nodes[i]
			if n and n.kind == "if" and tostring(n.condType) == "self_mounted" then
				hasMountedCond = true
				break
			end
		end
		local mountDiag = nil
		if hasMountedCond then
			mountDiag = MS.DumpMountDebug(doc)
		end
		MS.Run(macroId)
		local trace = MS.LastEvalTrace[macroId] or MS.ComputeLiveEvalTrace(doc)
		local branchDesc = (#trace.branchSummaries > 0) and table.concat(trace.branchSummaries, " / ") or "[条件評価]"
		local actDesc = (#trace.selectedActions > 0) and table.concat(trace.selectedActions, " → ") or "なし (スキップ)"
		local nGen = #trace.selectedActions
		local extraReason = (mountDiag and mountDiag.reason and mountDiag.reason ~= "") and (" [" .. mountDiag.reason .. "]") or ""
		NotifyUser(
			string.format("判定結果: %s → 『%s』 (計%d手)%s", branchDesc, actDesc, nGen, extraReason),
			false
		)
	else
		local actNames = {}
		for i = 1, #doc.nodes do
			local n = doc.nodes[i]
			if n and n.kind == "action" and (tonumber(n.actType) or 0) > 0 then
				actNames[#actNames + 1] = MS.DescribeActionNode(n)
			end
		end
		local actDesc = (#actNames > 0) and table.concat(actNames, " → ") or "なし"
		NotifyUser(
			string.format("標準マクロ確認: 『%s』 (計%d手) がコンパイル済みです", actDesc, #actNames),
			false
		)
	end
	MS.RefreshUI()
end

----------------------------------------------------------------
-- 13. Keybinding Recording & Hotbar Drag Support
----------------------------------------------------------------
function MS.EnsureListenerWindow()
	local lWin = MS.ListenerWinName
	if not DoesWindowNameExist(lWin) then
		CreateWindowFromTemplate(lWin, "ArtemisWindowTemplate", "Root")
		WindowSetDimensions(lWin, 1, 1)
		WindowSetShowing(lWin, false)
	end
	return lWin
end

function MS.StartKeybindRecord(macroIndex)
	if not macroIndex or macroIndex <= 0 then return end
	if MS.RecordingMacroIdx == macroIndex then
		MS.CancelKeybindRecord()
		return
	end

	MS.RecordingMacroIdx = macroIndex
	local lWin = MS.EnsureListenerWindow()
	WindowUnregisterEventHandler(lWin, SystemData.Events.INTERFACE_KEY_RECORDED)
	WindowUnregisterEventHandler(lWin, SystemData.Events.INTERFACE_KEY_CANCEL_RECORD)
	WindowRegisterEventHandler(lWin, SystemData.Events.INTERFACE_KEY_RECORDED, "ArtemisMacro.OnKeyRecorded")
	WindowRegisterEventHandler(lWin, SystemData.Events.INTERFACE_KEY_CANCEL_RECORD, "ArtemisMacro.OnKeyCancelRecord")

	SystemData.IsRecordingSettings = false
	BroadcastEvent(SystemData.Events.INTERFACE_RECORD_KEY)
	NotifyUser("割り当てたいキーを押してください（ESCでキャンセル・右クリックで解除）。", false)
	MS.RefreshUI()
end

function MS.CancelKeybindRecord()
	local lWin = MS.ListenerWinName
	if DoesWindowNameExist(lWin) then
		WindowUnregisterEventHandler(lWin, SystemData.Events.INTERFACE_KEY_RECORDED)
		WindowUnregisterEventHandler(lWin, SystemData.Events.INTERFACE_KEY_CANCEL_RECORD)
	end
	MS.RecordingMacroIdx = nil
	MS.RefreshUI()
end

function MS.OnKeyCancelRecord()
	MS.CancelKeybindRecord()
	NotifyUser("キー割り当てをキャンセルしました。", false)
end

function MS.OnKeyRecorded()
	local mIdx = MS.RecordingMacroIdx
	MS.CancelKeybindRecord()
	if not mIdx or mIdx <= 0 then return end

	local barId    = StaticMacroBarId()
	local recKey   = SystemData.RecordedKey or L""
	local shortKey = SystemData.RecordedKeySmallDisplay or recKey
	if recKey == L"" then return end

	local prevBar, prevSlot, prevType = GetPrevKeyBinding(barId, mIdx, SystemData.BindType.BINDTYPE_MACRO, recKey)
	if prevBar ~= nil then
		MS.PendingConflict = {
			prevBar  = prevBar,
			prevSlot = prevSlot,
			prevType = prevType,
			mIdx     = mIdx,
			key      = recKey,
			shortKey = shortKey,
		}
		local body = GetStringFromTid(MacroWindow.TID_BINDING_CONFLICT_BODY)
			.. L"\n\n"
			.. HotbarSystem.GetKeyName(prevBar, prevSlot, prevType)
			.. L"\n\n"
			.. GetStringFromTid(MacroWindow.TID_BINDING_CONFLICT_QUESTION)
		DialogManager.MakeTwoButtonDialog(
			body,
			GetStringFromTid(MacroWindow.TID_YES),
			function()
				local pc = MS.PendingConflict
				MS.PendingConflict = nil
				if pc then
					HotbarSystem.ReplaceKey(pc.prevBar, pc.prevSlot, pc.prevType, barId, pc.mIdx, SystemData.BindType.BINDTYPE_MACRO, pc.key, pc.shortKey)
					NotifyUser("キー『" .. WToUtf8(pc.key) .. "』をマクロに上書き割り当てしました。", false)
					MS.RefreshUI()
				end
			end,
			GetStringFromTid(MacroWindow.TID_NO),
			function() MS.PendingConflict = nil end,
			nil, nil, false, nil, DialogManager.TYPE_MODAL
		)
	else
		UserActionMacroUpdateBinding(barId, mIdx, recKey)
		BroadcastEvent(SystemData.Events.KEYBINDINGS_UPDATED)
		NotifyUser("キー『" .. WToUtf8(recKey) .. "』を割り当てました。", false)
		MS.RefreshUI()
	end
end

function MS.ClearMacroKeybind(macroIndex)
	if not macroIndex or macroIndex <= 0 then return end
	local barId = StaticMacroBarId()
	HotbarSystem.UnbindKey(barId, macroIndex, SystemData.BindType.BINDTYPE_MACRO)
	BroadcastEvent(SystemData.Events.KEYBINDINGS_UPDATED)
	NotifyUser("マクロのキー割り当てを解除しました。", false)
	MS.RefreshUI()
end

function MS.BeginDragMacroToHotbar(macroIndex, flags)
	if not macroIndex or macroIndex <= 0 then return end
	local barId   = StaticMacroBarId()
	local macroId = tonumber(UserActionGetId(barId, macroIndex, 0)) or 0
	if macroId <= 0 then return end

	local iconId = MS.GetEffectiveMacroIconId(macroIndex)
	if iconId <= 0 then iconId = 632 end

	if flags == SystemData.ButtonFlags.CONTROL and HotbarSystem and HotbarSystem.SpawnNewHotbar then
		local blockBarId = HotbarSystem.SpawnNewHotbar(nil, 1, true)
		HotbarSystem.SetActionOnHotbar(SystemData.UserAction.TYPE_MACRO_REFERENCE, macroId, iconId, blockBarId, 1)
		local hbName = "Hotbar" .. tostring(blockBarId)
		if DoesWindowNameExist(hbName) then
			WindowSetMoving(hbName, true)
		end
		return
	end

	DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_MACRO_REFERENCE, macroId, iconId)
end

----------------------------------------------------------------
-- 14. Window Scaling & Corner Interactive Resize (55% .. 125%)
----------------------------------------------------------------
function MS.GetWindowScale()
	local pct = 100
	if Artemis.DataStore and Artemis.DataStore.LoadNumber then
		pct = tonumber(Artemis.DataStore.LoadNumber("Artemis_Mac_WindowScalePct", 100)) or 100
	elseif Interface and Interface.LoadNumber then
		pct = tonumber(Interface.LoadNumber("Artemis_Mac_WindowScalePct", 100)) or 100
	end
	local s = pct / 100.0
	if s < MS.MIN_SCALE then s = MS.MIN_SCALE end
	if s > MS.MAX_SCALE then s = MS.MAX_SCALE end
	return s
end

function MS.GetEffectiveWindowScale(overrideUserScale)
	local userS   = tonumber(overrideUserScale) or MS.GetWindowScale()
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local eff     = uiScale * userS

	if Artemis.ControlBar and Artemis.ControlBar.GetScreenResolution then
		local sw, sh = Artemis.ControlBar.GetScreenResolution()
		sw = tonumber(sw) or 0
		sh = tonumber(sh) or 0
		if sw > 320 and (MS.WIN_W * eff) > (sw - 12) then
			eff = math.max(0.42, (sw - 12) / MS.WIN_W)
		end
		if sh > 280 and (MS.WIN_H * eff) > (sh - 24) then
			eff = math.max(0.42, math.min(eff, (sh - 24) / MS.WIN_H))
		end
	end
	return eff
end

function MS.OpenScalePopupMenu()
	local curS   = MS.GetWindowScale()
	local curPct = math.floor(curS * 100 + 0.5)
	if ContextMenu and ContextMenu.CleanUp and ContextMenu.CreateLuaContextMenuItemWithString and ContextMenu.ActivateLuaContextMenu then
		ContextMenu.CleanUp()
		local choices = { 0.60, 0.70, 0.80, 0.85, 0.90, 1.00, 1.10, 1.20 }
		for _, sc in ipairs(choices) do
			local p = math.floor(sc * 100 + 0.5)
			local isCur = (math.abs(curPct - p) <= 2)
			local suffix = (p == 100) and " (標準)" or ""
			local label = string.format("%s表示倍率: %d%%%s", isCur and "✓ " or "　", p, suffix)
			ContextMenu.CreateLuaContextMenuItemWithString(W(label), 0, "scale_pick", sc, false)
		end
		ContextMenu.ActivateLuaContextMenu(function(code, val)
			if code == "scale_pick" and tonumber(val) then
				MS.SetWindowScale(tonumber(val), false)
			end
		end)
		return
	end
	-- Fallback cycle if ContextMenu unavailable
	local nextIdx = 1
	for i, sc in ipairs(MS.SCALE_CHOICES) do
		if math.abs(curS - sc) <= 0.03 then
			nextIdx = (i % #MS.SCALE_CHOICES) + 1
			break
		end
	end
	MS.SetWindowScale(MS.SCALE_CHOICES[nextIdx] or 1.00, false)
end

function MS.RefreshScaleButtons(liveUserScale)
	local win = MS.WindowName
	local UI  = Artemis.UI
	if not UI or not DoesWindowNameExist(win) then return end
	local curS   = tonumber(liveUserScale) or MS.GetWindowScale()
	local curPct = math.floor(curS * 100 + 0.5)
	if DoesWindowNameExist(win .. "BtnScaleMenu") then
		UI.SetButtonStyle(
			win .. "BtnScaleMenu",
			(math.abs(curPct - 100) <= 2) and "default" or "primary",
			string.format("倍率:%d%%", curPct)
		)
	end
end

function MS.SyncPooledSpriteScales(eff)
	local win = MS.WindowName
	if not WindowSetScale or not DoesWindowNameExist(win) then return end
	eff = tonumber(eff) or MS.GetEffectiveWindowScale()
	if DoesWindowNameExist(win .. "MacroFaceSprite") then
		WindowSetScale(win .. "MacroFaceSprite", eff)
	end
	for r = 1, MS.LIST_ROWS do
		local sp = win .. "LRow" .. tostring(r) .. "Sprite"
		if DoesWindowNameExist(sp) then WindowSetScale(sp, eff) end
	end
	for r = 1, MS.FLOW_ROWS do
		local sp = win .. "FRow" .. tostring(r) .. "Sprite"
		if DoesWindowNameExist(sp) then WindowSetScale(sp, eff) end
	end
	for i = 1, MS.ICON_CELLS do
		local sp = win .. "Icon_CellSp" .. tostring(i)
		if DoesWindowNameExist(sp) then WindowSetScale(sp, eff) end
	end
	for r = 1, MS.SHARED_ROWS do
		local sp = win .. "Shared_Row" .. tostring(r) .. "Sprite"
		if DoesWindowNameExist(sp) then WindowSetScale(sp, eff) end
	end
	for r = 1, MS.AUDIT_ROWS do
		local sp = win .. "Audit_Row" .. tostring(r) .. "Sprite"
		if DoesWindowNameExist(sp) then WindowSetScale(sp, eff) end
	end
end

function MS.ApplyScale(forceChildren, clampPos)
	local win = MS.WindowName
	local UI  = Artemis.UI
	if not UI or not DoesWindowNameExist(win) then return end
	local eff = MS.GetEffectiveWindowScale()
	UI.SetWindowScale(win, eff, forceChildren == true)
	MS.SyncPooledSpriteScales(eff)
	MS.RefreshScaleButtons()
	if clampPos and Artemis.ControlBar and Artemis.ControlBar.ClampWindowToScreen then
		Artemis.ControlBar.ClampWindowToScreen(win)
	end
end

function MS.SetWindowScale(newScale, silent)
	local s = tonumber(newScale) or MS.DEFAULT_SCALE
	if s < MS.MIN_SCALE then s = MS.MIN_SCALE end
	if s > MS.MAX_SCALE then s = MS.MAX_SCALE end
	local pct = math.floor(s * 100 + 0.5)
	if Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_Mac_WindowScalePct", pct)
	end
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_Mac_WindowScalePct", pct)
	end
	MS.ApplyScale(true, true)
	if not silent then
		NotifyUser(string.format("マクロスタジオの表示サイズを %d%% に変更しました。", pct), false)
	end
end

function MS.StartInteractiveResize()
	local win = MS.WindowName
	local UI  = Artemis.UI
	if not UI or not DoesWindowNameExist(win) or not WindowGetScreenPosition then return end
	local sx, sy = WindowGetScreenPosition(win)
	if not sx or not sy then return end

	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", math.floor(sx / uiScale + 0.5), math.floor(sy / uiScale + 0.5))

	local mx = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or (sx + MS.WIN_W * MS.GetEffectiveWindowScale())
	local my = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or (sy + MS.WIN_H * MS.GetEffectiveWindowScale())
	MS._ResizeState = {
		startMX    = mx,
		startMY    = my,
		startScale = MS.GetWindowScale(),
		liveScale  = MS.GetWindowScale(),
		uiScale    = uiScale,
	}

	local lWin = MS.EnsureListenerWindow()
	if SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
		WindowRegisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED, "ArtemisMacro.OnGlobalMouseUp")
	end
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("MacroStudioResizeDrag", "frame", MS.OnResizeDragTick)
	end
end

function MS.OnResizeDragTick()
	local rs  = MS._ResizeState
	local win = MS.WindowName
	local UI  = Artemis.UI
	if not rs or not UI or not DoesWindowNameExist(win) or not WindowGetShowing(win) then
		MS.OnResizeMouseUp()
		return
	end
	local mx = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)
	local my = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	if not mx or not my then return end

	local dxScale = (mx - rs.startMX) / math.max(120, MS.WIN_W * rs.uiScale)
	local dyScale = (my - rs.startMY) / math.max(120, MS.WIN_H * rs.uiScale)
	local delta   = (math.abs(dxScale) >= math.abs(dyScale)) and dxScale or dyScale
	local nextS   = math.max(MS.MIN_SCALE, math.min(MS.MAX_SCALE, rs.startScale + delta))
	nextS = math.floor(nextS * 100 + 0.5) / 100.0

	if math.abs(nextS - rs.liveScale) >= 0.01 then
		rs.liveScale = nextS
		local eff = MS.GetEffectiveWindowScale(nextS)
		UI.SetWindowScale(win, eff, false)
		MS.SyncPooledSpriteScales(eff)
		MS.RefreshScaleButtons(nextS)
	end
end

function MS.OnResizeMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("MacroStudioResizeDrag")
	end
	local rs = MS._ResizeState
	MS._ResizeState = nil
	if not MS._IconScrollDrag then
		local lWin = MS.ListenerWinName
		if DoesWindowNameExist(lWin) and SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
			WindowUnregisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
		end
	end
	if rs and rs.liveScale then
		MS.SetWindowScale(rs.liveScale, true)
		if Artemis.UI and Artemis.UI.SaveWindowPos and DoesWindowNameExist(MS.WindowName) then
			Artemis.UI.SaveWindowPos(MS.WindowName)
		end
	end
end

function MS.GetIconPickerScrollMetrics()
	local list      = MS.GetIconsForActivePickerTab()
	local totalRows = math.max(1, math.ceil(#list / MS.ICON_COLS))
	local maxRow    = math.max(0, totalRows - MS.ICON_VIS_ROWS)
	local curRow    = tonumber(MS.IconScrollRow) or 0
	if curRow > maxRow then curRow = maxRow end
	if curRow < 0 then curRow = 0 end
	MS.IconScrollRow = curRow

	-- Track inner bounds inside ArtemisMacroWindow
	local rx, fy      = MS.RIGHT_X, MS.FLOW_Y
	local trackInnerX = rx + 608
	local trackInnerY = fy + 122
	local trackInnerW = 22
	local trackInnerH = 292
	local thumbH, thumbY, usableH
	if maxRow <= 0 then
		thumbH  = trackInnerH
		thumbY  = trackInnerY
		usableH = 0
	else
		thumbH  = math.max(28, math.min(trackInnerH, math.floor(trackInnerH * (MS.ICON_VIS_ROWS / totalRows) + 0.5)))
		usableH = math.max(1, trackInnerH - thumbH)
		thumbY  = trackInnerY + math.floor(usableH * (curRow / maxRow) + 0.5)
	end
	return list, totalRows, maxRow, trackInnerX, trackInnerY, trackInnerW, trackInnerH, thumbY, thumbH, usableH
end

function MS.ScrollIconPicker(deltaRows)
	local _, _, maxRow = MS.GetIconPickerScrollMetrics()
	if maxRow <= 0 then return end
	local nextRow = math.max(0, math.min(maxRow, (tonumber(MS.IconScrollRow) or 0) + (tonumber(deltaRows) or 0)))
	if nextRow ~= MS.IconScrollRow then
		MS.IconScrollRow = nextRow
		if DoesWindowNameExist(MS.WindowName) and WindowGetShowing(MS.WindowName) and MS.ActiveOverlay == "icon" then
			MS.RefreshIconPickerOverlay(MS.WindowName)
		end
	end
end

function MS.OnIconScrollbarTrackClick()
	local win      = MS.WindowName
	local thumbWin = win .. "Icon_SbThumb"
	if not DoesWindowNameExist(thumbWin) or not WindowGetScreenPosition then
		return
	end
	local _, _, maxRow, _, _, _, _, _, thumbH = MS.GetIconPickerScrollMetrics()
	if maxRow <= 0 then return end
	local my = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	local _, ty = WindowGetScreenPosition(thumbWin)
	if not my or not ty then return end
	local thumbScreenBottom = ty + (thumbH * MS.GetEffectiveWindowScale())
	if my < ty then
		MS.ScrollIconPicker(-MS.ICON_VIS_ROWS)
	elseif my > thumbScreenBottom then
		MS.ScrollIconPicker(MS.ICON_VIS_ROWS)
	end
end

function MS.StartIconScrollbarDrag()
	local win = MS.WindowName
	if not DoesWindowNameExist(win) or MS.ActiveOverlay ~= "icon" then return end
	local _, _, maxRow, _, _, _, _, _, _, usableH = MS.GetIconPickerScrollMetrics()
	if maxRow <= 0 or usableH <= 0 then return end
	local my = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	if not my then return end

	MS._IconScrollDrag = {
		startMY       = my,
		startRow      = MS.IconScrollRow,
		maxRow        = maxRow,
		usableScreenH = math.max(1, usableH * MS.GetEffectiveWindowScale()),
	}

	local lWin = MS.EnsureListenerWindow()
	if SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
		WindowRegisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED, "ArtemisMacro.OnGlobalMouseUp")
	end
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("MacroStudioIconScrollDrag", "frame", MS.OnIconScrollbarDragTick)
	end
end

function MS.OnIconScrollbarDragTick()
	local sd  = MS._IconScrollDrag
	local win = MS.WindowName
	if not sd or not DoesWindowNameExist(win) or not WindowGetShowing(win) or MS.ActiveOverlay ~= "icon" then
		MS.StopIconScrollbarDrag()
		return
	end
	local my = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	if not my then return end

	local ratio   = (my - sd.startMY) / sd.usableScreenH
	local nextRow = math.max(0, math.min(sd.maxRow, math.floor(sd.startRow + ratio * sd.maxRow + 0.5)))
	if nextRow ~= MS.IconScrollRow then
		MS.IconScrollRow = nextRow
		MS.RefreshIconPickerOverlay(win)
	end
end

function MS.StopIconScrollbarDrag()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("MacroStudioIconScrollDrag")
	end
	MS._IconScrollDrag = nil
	if not MS._ResizeState then
		local lWin = MS.ListenerWinName
		if DoesWindowNameExist(lWin) and SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
			WindowUnregisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
		end
	end
end

function MS.OnGlobalMouseUp()
	if MS._IconScrollDrag then
		MS.StopIconScrollbarDrag()
	end
	if MS._ResizeState then
		MS.OnResizeMouseUp()
	end
end

function MS.OnWindowMouseWheel(x, y, delta)
	local d = tonumber(delta) or 0
	if d == 0 then return end
	if MS.ActiveOverlay == "icon" then
		MS.ScrollIconPicker((d > 0) and -2 or 2)
		return
	end
	if MS.ActiveOverlay == "shared" then
		local list = MS.LoadSharedMacros(false)
		local maxSP = math.max(1, math.ceil(#list / MS.SHARED_ROWS))
		local nxtSP = math.max(1, math.min(maxSP, (tonumber(MS.SharedPage) or 1) + ((d > 0) and -1 or 1)))
		if nxtSP ~= MS.SharedPage then
			MS.SharedPage = nxtSP
			MS.RefreshUI()
		end
		return
	end
	if MS.ActiveOverlay == "audit" then
		local list = MS.GetAuditFilteredItems(MS.AuditCategory)
		local maxAP = math.max(1, math.ceil(#list / MS.AUDIT_ROWS))
		local nxtAP = math.max(1, math.min(maxAP, (tonumber(MS.AuditPage) or 1) + ((d > 0) and -1 or 1)))
		if nxtAP ~= MS.AuditPage then
			MS.AuditPage = nxtAP
			MS.RefreshUI()
		end
		return
	end
	if MS.ActiveOverlay == nil then
		local win = MS.WindowName
		local sx  = WindowGetScreenPosition and WindowGetScreenPosition(win)
		local mx  = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)
		local isLeftPane = false
		local splitX = MS.LEFT_X + MS.LEFT_W + 4
		if sx and mx then
			isLeftPane = ((mx - sx) < (splitX * MS.GetEffectiveWindowScale()))
		elseif tonumber(x) then
			isLeftPane = (tonumber(x) < splitX)
		end
		if isLeftPane then
			local listCount = (MS.ListFilter == "shared")
				and #(MS._FilteredShared or {})
				or #(MS._FilteredMacros or {})
			local maxLP = math.max(1, math.ceil(listCount / MS.LIST_ROWS))
			local nxtLP = math.max(1, math.min(maxLP, (tonumber(MS.ListPage) or 1) + ((d > 0) and -1 or 1)))
			if nxtLP ~= MS.ListPage then
				MS.ListPage = nxtLP
				MS.RefreshUI()
			end
		else
			local mIdx  = MS.GetValidSelectedMacroIndex()
			local doc   = mIdx and MS.GetOrLoadDoc(mIdx)
			local nCnt  = (doc and doc.nodes and #doc.nodes) or 0
			local maxFP = math.max(1, math.ceil(nCnt / MS.FLOW_ROWS))
			local nxtFP = math.max(1, math.min(maxFP, (tonumber(MS.FlowPage) or 1) + ((d > 0) and -1 or 1)))
			if nxtFP ~= MS.FlowPage then
				MS.FlowPage = nxtFP
				MS.RefreshUI()
			end
		end
	end
end

function MS.ToggleActionsCatalog()
	if Actions and type(Actions.ToggleActions) == "function" then
		Actions.ToggleActions()
	elseif ToggleWindowByName then
		ToggleWindowByName("ActionsWindow", "", nil)
	elseif DoesWindowNameExist("ActionsWindow") then
		WindowSetShowing("ActionsWindow", not WindowGetShowing("ActionsWindow"))
	elseif CreateWindow then
		CreateWindow("ActionsWindow", true)
	end
end

----------------------------------------------------------------
-- 15. Lazy Window Construction (Pooled Rows, Zero Churn!)
----------------------------------------------------------------
function MS.EnsureWindow()
	local win = MS.WindowName
	if DoesWindowNameExist(win) then
		return win
	end
	local UI = Artemis.UI
	if not UI then return nil end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local winW, winH = MS.WIN_W, MS.WIN_H

	UI.CreateWindow({
		name        = win,
		width       = winW,
		height      = winH,
		point       = "center",
		x           = 0,
		y           = 0,
		visible     = false,
		movable     = true,
		savePos     = true,
		onShown     = function()
			MS.ApplyScale(true, true)
			MS.RefreshUI()
		end,
		onHidden    = function()
			MS.ConfirmDeleteIdx = 0
			MS.ConfirmClearIdx  = 0
			MS.StopIconScrollbarDrag()
		end,
		onMouseWheel = function(_, x, y, delta)
			MS.OnWindowMouseWheel(x, y, delta)
		end,
		onDrop      = function()
			MS.TryConsumeDroppedStep()
		end,
		onLButtonUp = function()
			if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
				MS.TryConsumeDroppedStep()
			end
		end,
	})

	-- ============================================================
	-- Top Header Bar (Minimal Global Header: Scale Menu + Close)
	-- ============================================================
	UI.CreateLabel(win, win .. "Title", {
		text      = "◆ マクロスタジオ",
		x         = 14,
		y         = 8,
		width     = 340,
		height    = 22,
		font      = MS.FONT_TITLE,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(win, win .. "BtnAuditCleanup", {
		text      = "不要マクロ整理",
		x         = winW - 294,
		y         = 6,
		width     = 142,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "ホットバー未登録・廃止済み関数呼び出し・旧自動生成ランナーを一括診断し、安全に選択削除できる整理画面を開閉します。",
		onClick   = function()
			if MS.ActiveOverlay == "audit" then
				MS.ActiveOverlay = nil
			else
				MS.RunMacroAudit()
				MS.AuditPage = 1
				MS.ActiveOverlay = "audit"
			end
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnScaleMenu", {
		text      = "倍率:100%",
		x         = winW - 146,
		y         = 6,
		width     = 100,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "【表示倍率の変更】\n・左クリック: 表示サイズ（60%〜120%）を選択\n・右クリック: 標準 100% にリセット\n・右下の『◢』ドラッグでも 55%〜125% の自由拡縮が可能です。",
		onClick   = function() MS.OpenScalePopupMenu() end,
		onRClick  = function() MS.SetWindowScale(1.00, false) end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text      = "×",
		x         = winW - 40,
		y         = 6,
		width     = 30,
		height    = 25,
		font      = MS.FONT_TITLE,
		fontScale = 1.0,
		style     = "danger",
		noStripe  = true,
		tooltip   = "マクロスタジオを閉じます",
		onClick   = function() MS.HideWindow() end,
	})

	UI.CreateDivider(win, win .. "HdrDiv", {
		x      = 10,
		y      = 35,
		width  = winW - 20,
		height = 1,
	})

	-- ============================================================
	-- Left Pane: Searchable / Filterable Pooled Macro List
	-- ============================================================
	local lx, ly, lw, lh = MS.LEFT_X, MS.PANE_Y, MS.LEFT_W, MS.PANE_H
	UI.CreateCard(win, win .. "LeftCard", {
		x      = lx,
		y      = ly,
		width  = lw,
		height = lh,
	})

	UI.CreateButton(win, win .. "BtnNewMacro", {
		text      = "新規",
		x         = lx + 8,
		y         = ly + 8,
		width     = 108,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "success",
		noStripe  = true,
		tooltip   = "新しいマクロを作成します（空のまま閉じても勝手に消えることはありません）。",
		onClick   = function() MS.CreateNewMacro() end,
	})

	UI.CreateButton(win, win .. "BtnDupMacro", {
		text      = "複製",
		x         = lx + 120,
		y         = ly + 8,
		width     = 108,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "現在選択中のマクロ（条件分岐設定・カスタムアイコン含む）を丸ごと複製します。",
		onClick   = function() MS.DuplicateSelectedMacro() end,
	})

	UI.CreateButton(win, win .. "BtnDelMacro", {
		text       = "削除",
		x          = lx + 232,
		y          = ly + 8,
		width      = 108,
		height     = 26,
		font       = MS.FONT_MAIN,
		fontScale  = 1.0,
		style      = "danger",
		noStripe   = true,
		tooltip    = "現在選択中のマクロを削除します（1回目で『削除実行』に切り替わり、2回目のクリックで削除します）。",
		onClick    = function() MS.DeleteSelectedMacro() end,
		onDblClick = function() end,
	})

	-- Search Box + Clear (Note: UI.OnEditBoxEnter passes (textW, boxName))
	UI.CreateEditBox(win, win .. "SearchEdit", {
		template  = "ArtemisCrispEditBoxTemplate",
		font      = "UO_Chat_UMEGOTHIC_13pt",
		x         = lx + 8,
		y         = ly + 38,
		width     = 212,
		height    = 26,
		maxChars  = 32,
		text      = "",
		onEnter   = function(txtW)
			MS.SearchText = WToUtf8(txtW)
			MS.ListPage   = 1
			MS.ClearEditFocus(win .. "SearchEdit")
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnSearchGo", {
		text      = "検索",
		x         = lx + 224,
		y         = ly + 38,
		width     = 56,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "入力した文字でマクロ名を絞り込みます。",
		onClick   = function()
			MS.SearchText = WToUtf8(MS.GetEditText(win .. "SearchEdit"))
			MS.ListPage   = 1
			MS.ClearEditFocus(win .. "SearchEdit")
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnSearchClr", {
		text      = "解除",
		x         = lx + 284,
		y         = ly + 38,
		width     = 56,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "検索文字をクリアして全件表示に戻します。",
		onClick   = function()
			MS.SearchText = ""
			MS.ListPage   = 1
			MS.SetEditText(win .. "SearchEdit", L"")
			MS.ClearEditFocus(win .. "SearchEdit")
			MS.RefreshUI()
		end,
	})

	-- 4-Tab Macro Source / Placement Filter Switcher (332px total: 72+4+78+4+90+4+80)
	UI.CreateButton(win, win .. "FilterBtn_all", {
		text      = "全",
		x         = lx + 8,
		y         = ly + 68,
		width     = 72,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "primary",
		noStripe  = true,
		tooltip   = "このキャラクターが所持している全マクロを一覧表示します。",
		onClick   = function()
			MS.ListFilter = "all"
			MS.ConfirmSharedDelName = nil
			MS.ListPage   = 1
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "FilterBtn_placed", {
		text      = "配置済",
		x         = lx + 84,
		y         = ly + 68,
		width     = 78,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "いずれかのホットバーに配置されているマクロのみを絞り込み表示します。",
		onClick   = function()
			MS.ListFilter = "placed"
			MS.ConfirmSharedDelName = nil
			MS.ListPage   = 1
			MS.InvalidateAuditCache()
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "FilterBtn_unreg", {
		text      = "未登録",
		x         = lx + 166,
		y         = ly + 68,
		width     = 90,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "どのホットバーにも配置されていない未登録・廃止候補マクロを絞り込み表示します。",
		onClick   = function()
			MS.ListFilter = "unreg"
			MS.ConfirmSharedDelName = nil
			MS.ListPage   = 1
			MS.InvalidateAuditCache()
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "FilterBtn_shared", {
		text      = "共有",
		x         = lx + 260,
		y         = ly + 68,
		width     = 80,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "【全アカウント共通・共有マクロ一覧】\n・左クリック: 共有マクロを左の一覧に表示（『▼ 取込』やアイコンドラッグですぐ使えます）\n・右クリック: 一括取込・一括保存・再読込メニュー",
		onClick   = function()
			MS.LoadSharedMacros(true)
			MS.ConfirmSharedPushAll = false
			MS.ConfirmSharedDelName = nil
			MS.ActiveOverlay = nil
			MS.ListFilter = "shared"
			MS.ListPage   = 1
			MS.RefreshUI()
		end,
		onRClick  = function()
			MS.OpenSharedTabContextMenu()
		end,
	})

	-- 9 Pooled Macro List Rows (Shared by both 'all' and 'shared' tabs!)
	for r = 1, MS.LIST_ROWS do
		local rCopy = r
		local lp    = win .. "LRow" .. tostring(r)
		local ry    = ly + 98 + (r - 1) * 49

		UI.CreateCard(win, lp .. "Card", {
			x        = lx + 6,
			y        = ry,
			width    = lw - 12,
			height   = 46,
			onClick  = function() MS.OnLeftRowClick(rCopy) end,
			onRClick = function() MS.OnLeftRowRClick(rCopy) end,
			onHover  = function() MS.OnLeftRowHover(rCopy, lp .. "Card") end,
		})

		UI.CreateButton(win, lp .. "RowBtn", {
			text        = "",
			x           = lx + 6,
			y           = ry,
			width       = 236,
			height      = 46,
			bg          = { r = 0, g = 0, b = 0, a = 0.0 },
			border      = { r = 0, g = 0, b = 0, a = 0.0 },
			hoverBg     = { r = 56, g = 189, b = 248, a = 0.14 },
			hoverBorder = { r = 56, g = 189, b = 248, a = 0.85 },
			onMouseDown = function() MS.OnLeftRowMouseDown(rCopy, false) end,
			onClick     = function() MS.OnLeftRowClick(rCopy) end,
			onRClick    = function() MS.OnLeftRowRClick(rCopy) end,
			onHover     = function() MS.OnLeftRowHover(rCopy, lp .. "RowBtn") end,
		})

		UI.CreateIconButton(win, lp .. "IconBtn", {
			x           = lx + 12,
			y           = ry + 5,
			width       = 36,
			height      = 36,
			iconSize    = 32,
			style       = "default",
			onMouseDown = function() MS.OnLeftRowMouseDown(rCopy, true) end,
			onClick     = function() MS.OnLeftRowClick(rCopy) end,
			onRClick    = function() MS.OnLeftRowRClick(rCopy) end,
			onHover     = function() MS.OnLeftRowHover(rCopy, lp .. "IconBtn") end,
		})
		CreateWindowFromTemplate(lp .. "Sprite", "ArtemisItemSpriteTemplate", win)
		UI.Anchor(lp .. "Sprite", "center", lp .. "IconBtn", "center", 0, 0)

		UI.CreateLabel(win, lp .. "NameLbl", {
			text      = "",
			x         = lx + 54,
			y         = ry + 5,
			width     = 182,
			height    = 20,
			font      = MS.FONT_MAIN,
			fontScale = 1.0,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		UI.CreateLabel(win, lp .. "MetaLbl", {
			text      = "",
			x         = lx + 54,
			y         = ry + 26,
			width     = 182,
			height    = 18,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateButton(win, lp .. "KeyBtn", {
			text      = "キー設定",
			x         = lx + 242,
			y         = ry + 10,
			width     = 94,
			height    = 26,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			noStripe  = true,
			tooltip   = "左クリック: キーを割り当て\n右クリック: キー割り当てを解除",
			onClick   = function() MS.OnLeftRowActionBtnClick(rCopy) end,
			onRClick  = function() MS.OnLeftRowActionBtnRClick(rCopy) end,
		})
	end

	-- Left Pane Pagination Bar
	UI.CreateButton(win, win .. "BtnListPrev", {
		text      = "◀ 前へ",
		x         = lx + 8,
		y         = ly + lh - 34,
		width     = 80,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		onClick   = function()
			if MS.ListPage > 1 then
				MS.ListPage = MS.ListPage - 1
				MS.RefreshUI()
			end
		end,
	})

	UI.CreateLabel(win, win .. "ListPageLbl", {
		text      = "1 / 1",
		x         = lx + 92,
		y         = ly + lh - 29,
		width     = 164,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		align     = "center",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateButton(win, win .. "BtnListNext", {
		text      = "次へ ▶",
		x         = lx + lw - 88,
		y         = ly + lh - 34,
		width     = 80,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		onClick   = function()
			local cnt = (MS.ListFilter == "shared")
				and #(MS._FilteredShared or {})
				or #(MS._FilteredMacros or {})
			local maxP = math.max(1, math.ceil(cnt / MS.LIST_ROWS))
			if MS.ListPage < maxP then
				MS.ListPage = MS.ListPage + 1
				MS.RefreshUI()
			end
		end,
	})

	-- ============================================================
	-- Right Pane: Macro Header Card + Top-to-Bottom Flowchart
	-- ============================================================
	local rx, ry, rw, rh = MS.RIGHT_X, MS.PANE_Y, MS.RIGHT_W, MS.PANE_H

	-- 1. Selected Macro Header Card (h = 90)
	--    Row 1 (Name & Test):  [絵柄枠]  [マクロ名入力欄 (306px)] [名前保存]          [▶ テスト]
	--    Row 2 (Settings/Mgmt):[絵柄変更] [キー:未設定] [繰り返し:OFF] (ON時のみ:-/回数/+) [共有へ保存] [全消去]
	UI.CreateCard(win, win .. "MacroHdrCard", {
		x      = rx,
		y      = ry,
		width  = rw,
		height = 90,
	})

	-- Unified Interactive Macro Face Icon Box (Click = Picker, Right-Click = Auto-Pick, Drop = Eyedropper!)
	UI.CreateIconButton(win, win .. "MacroFaceBtn", {
		x        = rx + 12,
		y        = ry + 6,
		width    = 44,
		height   = 44,
		iconSize = 36,
		style    = "default",
		noStripe = true,
		tooltip  = "【マクロの絵柄（アイコン）変更】\n・左クリック: アイコン選択ピッカーを開く（ピッカー内で1手目自動取得も可）\n・右クリック: 1手目のアクションから絵柄を自動取得\n・ドラッグ＆ドロップ吸取: カバン内の武器・POT・ルーンブックや呪文・スキルをここへドロップするとそのまま絵柄に採用します！",
		onClick  = function()
			if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
				MS.TryAdoptDroppedIcon()
				return
			end
			MS.ActiveOverlay = (MS.ActiveOverlay == "icon") and nil or "icon"
			MS.IconScrollRow = 0
			MS.RefreshUI()
		end,
		onRClick = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then
				if MS.AutoAssignIconFromSteps(mIdx, true) then
					NotifyUser("1手目のアクションからアイコンを自動設定しました！", false)
				else
					NotifyUser("自動取得できるステップがまだ登録されていません。", true)
				end
			end
		end,
	})
	if UI.Buttons and UI.Buttons[win .. "MacroFaceBtn"] then
		UI.Buttons[win .. "MacroFaceBtn"].onDrop = function() MS.TryAdoptDroppedIcon() end
	end
	CreateWindowFromTemplate(win .. "MacroFaceSprite", "ArtemisItemSpriteTemplate", win)
	UI.Anchor(win .. "MacroFaceSprite", "center", win .. "MacroFaceBtn", "center", 0, 0)

	UI.CreateLabel(win, win .. "MacroFaceHintLbl", {
		text      = "絵柄変更",
		x         = rx + 4,
		y         = ry + 51,
		width     = 60,
		height    = 15,
		font      = MS.FONT_SUB,
		fontScale = 0.88,
		align     = "center",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	-- Row 1 (y = ry + 8): Macro Name EditBox + Save + Test Run
	UI.CreateEditBox(win, win .. "NameEdit", {
		template = "ArtemisCrispEditBoxTemplate",
		font     = "UO_Chat_UMEGOTHIC_13pt",
		x        = rx + 70,
		y        = ry + 8,
		width    = 312,
		height   = 25,
		maxChars = 36,
		text     = "",
		onEnter  = function() MS.SaveSelectedMacroName() end,
	})

	UI.CreateButton(win, win .. "BtnSaveName", {
		text      = "名前保存",
		x         = rx + 388,
		y         = ry + 8,
		width     = 86,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "入力欄のマクロ名を確定・保存します（Enterキーでも保存可能）。",
		onClick   = function() MS.SaveSelectedMacroName() end,
	})

	UI.CreateButton(win, win .. "BtnTestMacro", {
		text      = "▶ テスト",
		x         = rx + 540,
		y         = ry + 8,
		width     = 94,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "primary",
		noStripe  = true,
		tooltip   = "現在の自分のステータス・ターゲット距離・PT状態でマクロ（および条件分岐ルート）をテスト確認します。",
		onClick   = function() MS.TestSelectedMacro() end,
	})

	-- Row 2 (y = ry + 37): Keybind + Repeat Toggle (+ Conditional Stepper when ON) | Share Save + Clear Steps
	UI.CreateButton(win, win .. "BtnHdrKeybind", {
		text      = "キー: 未設定",
		x         = rx + 70,
		y         = ry + 37,
		width     = 114,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "左クリック: このマクロに直接キーを割り当て\n右クリック: キー割り当てを解除\n（※キー割り当てはキャラ個別です。共有マクロには含まれません）",
		onClick   = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then MS.StartKeybindRecord(mIdx) end
		end,
		onRClick  = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then MS.ClearMacroKeybind(mIdx) end
		end,
	})

	UI.CreateButton(win, win .. "BtnRepeatToggle", {
		text      = "繰り返し:OFF",
		x         = rx + 190,
		y         = ry + 37,
		width     = 108,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "マクロの繰り返し実行 ON / OFF を切り替えます（ONにすると横に回数調整ボタンが表示されます）。",
		onClick   = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if not mIdx then return end
			local barId = StaticMacroBarId()
			local cur   = UserActionMacroGetRepeatEnabled and UserActionMacroGetRepeatEnabled(barId, mIdx)
			UserActionMacroSetRepeatEnabled(barId, mIdx, not cur)
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnRepM1", {
		text      = "-",
		x         = rx + 302,
		y         = ry + 37,
		width     = 24,
		height    = 25,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "繰り返し回数を 1 減らします。",
		onClick   = function() MS.AdjustRepeatCount(-1) end,
	})

	UI.CreateButton(win, win .. "BtnRepVal", {
		text      = "2回",
		x         = rx + 328,
		y         = ry + 37,
		width     = 46,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "繰り返し回数（2〜10回・UOSA仕様上限）。クリックで直接数値入力ダイアログを開きます。",
		onClick   = function() MS.PromptRepeatCount() end,
	})

	UI.CreateButton(win, win .. "BtnRepP1", {
		text      = "+",
		x         = rx + 376,
		y         = ry + 37,
		width     = 24,
		height    = 25,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "繰り返し回数を 1 増やします。",
		onClick   = function() MS.AdjustRepeatCount(1) end,
	})

	UI.CreateButton(win, win .. "BtnShareSaveCur", {
		text      = "共有へ保存",
		x         = rx + 452,
		y         = ry + 37,
		width     = 104,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "【このマクロを共有マクロ一覧へ保存】\n・左クリック: 現在選択中のマクロを全アカ共有ライブラリへ登録（同名は上書き更新）\n・右クリック: 上部の『共有マクロ一覧』を開く",
		onClick   = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then MS.SaveMacroToShared(mIdx, false) end
		end,
		onRClick  = function()
			MS.LoadSharedMacros(true)
			MS.ActiveOverlay = nil
			MS.ListFilter = "shared"
			MS.ListPage   = 1
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnClearSteps", {
		text       = "全消去",
		x          = rx + 560,
		y          = ry + 37,
		width      = 74,
		height     = 25,
		font       = MS.FONT_SUB,
		fontScale  = 1.0,
		style      = "danger",
		noStripe   = true,
		tooltip    = "このマクロの中身（ステップ一覧）をすべて消去します（1回目で『消去実行』になり、2回目で消去）。",
		onClick    = function() MS.ClearAllSteps() end,
		onDblClick = function() end,
	})

	UI.CreateLabel(win, win .. "StatusStripLbl", {
		text      = "▼ 上から下へ順番に実行（左一覧アイコンをホットバーへドラッグで配置・呪文やアイテムを直接ドロップで追加）",
		x         = rx + 12,
		y         = ry + 67,
		width     = rw - 24,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	-- ============================================================
	-- 2. Flowchart Step Addition Toolbar (y = ry + 94, h = 26)
	--    Order: [＋ 行動カタログ] -> [＋ 遅延 (Delay)] -> [＋ POT・包帯追加] -> [＋ 条件分岐 (IF)]
	-- ============================================================
	local ty = ry + 94
	UI.CreateButton(win, win .. "BtnSpellbookQuick", {
		text      = "＋ アクション",
		x         = rx,
		y         = ty,
		width     = 148,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "アクション（ActionsWindow）を開閉します。発言（Say / ペット命令）・ターゲット操作・各種アクションの追加はこちらから行えます。",
		onClick   = function() MS.ToggleActionsCatalog() end,
	})

	UI.CreateButton(win, win .. "BtnAddDelay", {
		text      = "＋ 遅延 (Delay)",
		x         = rx + 154,
		y         = ty,
		width     = 152,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "遅延・待機時間ステップ（初期値 0.5秒）を挿入します。行の上で0.1秒単位で自在に調整できます。",
		onClick   = function() MS.AddDelayStep() end,
	})

	UI.CreateButton(win, win .. "BtnAddItemPreset", {
		text      = "＋ POT・包帯追加",
		x         = rx + 312,
		y         = ty,
		width     = 166,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "カバン内の実物を探さなくても、よく使う各種POT・包帯・魔法のリンゴ等をワンクリックで追加します。",
		onClick   = function()
			MS.ActiveOverlay = (MS.ActiveOverlay == "item_preset") and nil or "item_preset"
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnAddIf", {
		text      = "＋ 条件分岐 (IF)",
		x         = rx + 484,
		y         = ty,
		width     = 160,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "【条件分岐ブロック (IF / ELSE / END IF) を挿入】\n・仕様: 最大2段ネスト分岐まで対応（マクロツールチップにも記載）\n・現在のターゲットとの距離 (≦Nマス / ≧Nマス)、PT連携、HP/MP、毒/麻痺、バフ切れ、所持品数などで上から下へ見やすく分岐できます。",
		onClick   = function() MS.OpenConditionBuilderForNew() end,
	})

	-- ============================================================
	-- 3. Top-to-Bottom Flowchart Canvas (9 Pooled Vertical Rows!)
	-- ============================================================
	local fy = MS.FLOW_Y
	local fh = MS.FLOW_H
	UI.CreateCard(win, win .. "FlowCanvasCard", {
		x      = rx,
		y      = fy,
		width  = rw,
		height = fh,
		onDrop = function()
			MS.TryConsumeDroppedStep()
		end,
	})

	UI.CreateLabel(win, win .. "FlowEmptyLbl", {
		text      = "▼ ここに呪文・スキル・特技・行動・カバン内アイテムをドラッグ＆ドロップしてください\nまたは上の『＋ アクション』『＋ 遅延 (Delay)』『＋ POT・包帯追加』『＋ 条件分岐 (IF)』から\n上から下へ組み立てられます（最大2段ネスト分岐対応）",
		x         = rx + 24,
		y         = fy + 154,
		width     = rw - 48,
		height    = 96,
		font      = MS.FONT_MAIN,
		fontScale = 0.68,
		align     = "center",
		wordWrap  = true,
		color     = theme.TextSecondary,
	})

	for r = 1, MS.FLOW_ROWS do
		local rCopy = r
		local fp    = win .. "FRow" .. tostring(r)
		local rowY  = fy + 6 + (r - 1) * 46
		local rowDropFn = function()
			local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rCopy]
			MS.TryConsumeDroppedStep(nIdx)
		end

		-- Outer & Inner Vertical Branch Rails (Visual Flowchart Connectors!)
		UI.CreateCard(win, fp .. "Rail1", {
			x      = rx + 12,
			y      = rowY - 3,
			width  = 4,
			height = 48,
		})
		UI.CreateCard(win, fp .. "Rail2", {
			x      = rx + 30,
			y      = rowY - 3,
			width  = 4,
			height = 48,
		})

		-- Downward Flow Arrow between rows
		UI.CreateLabel(win, fp .. "ArrowLbl", {
			text      = "↓",
			x         = rx + 18,
			y         = rowY + 36,
			width     = 36,
			height    = 14,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			align     = "center",
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		-- Main Step Card
		UI.CreateCard(win, fp .. "Card", {
			x        = rx + 8,
			y        = rowY,
			width    = rw - 16,
			height   = 37,
			onClick  = function()
				MS.OnFlowRowClick(rCopy)
			end,
			onHover  = function(cName)
				local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rCopy]
				if not nIdx then return end
				if MS.InsertAfterIdx ~= nIdx and not (MS.InsertAfterIdx == -1 and nIdx == 1) then
					UI.ApplyStyle(cName .. "Border", { r = 96, g = 215, b = 255, a = 0.98 })
				end
			end,
			onDrop   = rowDropFn,
			onRClick = function()
				local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rCopy]
				if nIdx then MS.OpenStepContextMenu(nIdx) end
			end,
		})

		-- Step Icon Button (clicking sets as macro icon or opens condition!)
		UI.CreateIconButton(win, fp .. "IconBtn", {
			x        = rx + 14,
			y        = rowY + 3,
			width    = 31,
			height   = 31,
			iconSize = 26,
			style    = "default",
			tooltip  = "クリックでこのステップの絵柄をマクロアイコンに設定します。",
			onClick  = function()
				local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rCopy]
				if not nIdx then return end
				local mIdx = MS.GetValidSelectedMacroIndex()
				local doc  = mIdx and MS.GetOrLoadDoc(mIdx)
				local n    = doc and doc.nodes and doc.nodes[nIdx]
				if not n then return end
				if n.kind == "if" then
					MS.OpenConditionBuilderForEdit(nIdx)
				elseif n.kind == "action" then
					local sIcon, sItemType, sItemHue = MS.ResolveStepVisuals(n)
					if sItemType > 0 then
						MS.ApplyIconToMacro(mIdx, 0, sItemType, sItemHue, false)
					elseif sIcon > 0 then
						MS.ApplyIconToMacro(mIdx, sIcon, 0, 0, false)
					end
				end
			end,
		})
		if UI.Buttons and UI.Buttons[fp .. "IconBtn"] then
			UI.Buttons[fp .. "IconBtn"].onDrop = rowDropFn
		end
		CreateWindowFromTemplate(fp .. "Sprite", "ArtemisItemSpriteTemplate", win)
		UI.Anchor(fp .. "Sprite", "center", fp .. "IconBtn", "center", 0, 0)

		UI.CreateLabel(win, fp .. "TitleLbl", {
			text      = "",
			x         = rx + 50,
			y         = rowY + 9,
			width     = 290,
			height    = 22,
			font      = MS.FONT_MAIN,
			fontScale = 1.0,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		-- Inline Action / Condition Parameter Buttons (Ctx1, Ctx2, Ctx3)
		UI.CreateButton(win, fp .. "Ctx1", {
			text      = "",
			x         = rx + 346,
			y         = rowY + 5,
			width     = 118,
			height    = 27,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			onDrop    = rowDropFn,
			onClick   = function() MS.OnFlowRowCtxClick(rCopy, 1) end,
			onRClick  = function() MS.OnFlowRowCtxRClick(rCopy, 1) end,
		})

		UI.CreateButton(win, fp .. "Ctx2", {
			text      = "",
			x         = rx + 468,
			y         = rowY + 5,
			width     = 32,
			height    = 27,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			onDrop    = rowDropFn,
			onClick   = function() MS.OnFlowRowCtxClick(rCopy, 2) end,
		})

		UI.CreateButton(win, fp .. "Ctx3", {
			text      = "★絵柄",
			x         = rx + 504,
			y         = rowY + 5,
			width     = 50,
			height    = 27,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			tooltip   = "このステップの絵柄をマクロアイコンに設定します。",
			onDrop    = rowDropFn,
			onClick   = function() MS.OnFlowRowCtxClick(rCopy, 3) end,
		})

		UI.CreateButton(win, fp .. "UpBtn", {
			text      = "▲",
			x         = rx + 558,
			y         = rowY + 5,
			width     = 24,
			height    = 27,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			tooltip   = "1つ上へ移動（IFブロックはブロックごと安全に移動）",
			onDrop    = rowDropFn,
			onClick   = function()
				local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rCopy]
				if nIdx then MS.MoveFlowNode(nIdx, -1) end
			end,
		})

		UI.CreateButton(win, fp .. "DnBtn", {
			text      = "▼",
			x         = rx + 584,
			y         = rowY + 5,
			width     = 24,
			height    = 27,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			tooltip   = "1つ下へ移動（IFブロックはブロックごと安全に移動）",
			onDrop    = rowDropFn,
			onClick   = function()
				local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rCopy]
				if nIdx then MS.MoveFlowNode(nIdx, 1) end
			end,
		})

		UI.CreateButton(win, fp .. "DelBtn", {
			text      = "×",
			x         = rx + 610,
			y         = rowY + 5,
			width     = 24,
			height    = 27,
			font      = MS.FONT_MAIN,
			fontScale = 1.0,
			style     = "danger",
			tooltip   = "このステップを削除（IF行の場合は中のアクションを残して条件枠のみ解除）",
			onDrop    = rowDropFn,
			onClick   = function()
				local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rCopy]
				if nIdx then MS.DeleteFlowNode(nIdx) end
			end,
		})
	end

	-- Flowchart Bottom Bar (Insertion Cursor Selector + Pagination)
	UI.CreateButton(win, win .. "BtnCursorTail", {
		text      = "▼ 挿入位置: 末尾に追加",
		x         = rx + 8,
		y         = fy + fh - 34,
		width     = 408,
		height    = 26,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "クリックすると挿入位置の選択メニュー（先頭・各行の直後・分岐内・末尾）を開きます。\nフロー表の行を直接クリックしても切り替えられます（右クリックで末尾へリセット）。",
		onClick   = function()
			MS.OpenInsertCursorMenu()
		end,
		onRClick  = function()
			MS.InsertAfterIdx = 0
			NotifyUser("挿入位置を『末尾に追加』へ戻しました。", false)
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnFlowPrev", {
		text      = "◀",
		x         = rx + 422,
		y         = fy + fh - 34,
		width     = 46,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		onClick   = function()
			if MS.FlowPage > 1 then
				MS.FlowPage = MS.FlowPage - 1
				MS.RefreshUI()
			end
		end,
	})

	UI.CreateLabel(win, win .. "FlowPageLbl", {
		text      = "1 / 1 (0行)",
		x         = rx + 470,
		y         = fy + fh - 29,
		width     = 108,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		align     = "center",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateButton(win, win .. "BtnFlowNext", {
		text      = "▶",
		x         = rx + 582,
		y         = fy + fh - 34,
		width     = 46,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		onClick   = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			local doc  = mIdx and MS.GetOrLoadDoc(mIdx)
			local maxP = math.max(1, math.ceil(((doc and doc.nodes and #doc.nodes) or 0) / MS.FLOW_ROWS))
			if MS.FlowPage < maxP then
				MS.FlowPage = MS.FlowPage + 1
				MS.RefreshUI()
			end
		end,
	})

	-- ============================================================
	-- 4. Overlay A: Condition Builder Panel (Right Pane Modal)
	-- ============================================================
	MS.BuildConditionOverlayWidgets(win, rx, fy, rw, fh)

	-- ============================================================
	-- 5. Overlay B: Categorized 48-Slot Pooled Icon Picker
	-- ============================================================
	MS.BuildIconPickerOverlayWidgets(win, rx, fy, rw, fh)

	-- ============================================================
	-- 6. Overlay C: Quick Item Preset Picker
	-- ============================================================
	MS.BuildItemPresetOverlayWidgets(win, rx, fy, rw, fh)

	-- ============================================================
	-- 7. Overlay D: Cross-Account All-Account Shared Macro Library
	-- ============================================================
	MS.BuildSharedOverlayWidgets(win, rx, fy, rw, fh)

	-- ============================================================
	-- 8. Overlay E: Hotbar Unregistered & Dead Macro Audit Cleanup (BUG-399)
	-- ============================================================
	MS.BuildAuditOverlayWidgets(win, rx, fy, rw, fh)

	-- Hide all modal overlays immediately upon initial construction (defense-in-depth)
	MS.HideAllOverlayWidgets(win)

	-- ============================================================
	-- Bottom-Right Interactive Resize Handle ('◢')
	-- ============================================================
	UI.CreateButton(win, win .. "ResizeCornerBtn", {
		text        = "◢",
		x           = winW - 20,
		y           = winH - 20,
		width       = 18,
		height      = 18,
		font        = MS.FONT_SUB,
		fontScale   = 1.0,
		style       = "default",
		tooltip     = "ドラッグしてマクロスタジオ全体の表示サイズを自在に拡縮 (55%〜125%)",
		onMouseDown = function() MS.StartInteractiveResize() end,
	})

	return win
end

function MS.BuildConditionOverlayWidgets(win, rx, fy, rw, fh)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local p = win .. "Cond_"

	UI.CreateCard(win, p .. "Card", {
		x      = rx,
		y      = fy,
		width  = rw,
		height = fh,
		onDrop = function() MS.TryConsumeDroppedStep() end,
	})

	UI.CreateLabel(win, p .. "Title", {
		text      = "◆ 条件分岐 (IF) の設定 【仕様: 最大2段ネスト分岐】",
		x         = rx + 12,
		y         = fy + 9,
		width     = 414,
		height    = 22,
		font      = MS.FONT_TITLE,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(win, p .. "BtnCommit", {
		text      = "✓ この条件で決定",
		x         = rx + 432,
		y         = fy + 7,
		width     = 142,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "success",
		onClick   = function() MS.CommitConditionBuilder() end,
	})

	UI.CreateButton(win, p .. "BtnCancel", {
		text      = "戻る",
		x         = rx + 580,
		y         = fy + 7,
		width     = 56,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		onClick   = function()
			MS.ActiveOverlay    = nil
			MS.EditingIfNodeIdx = nil
			MS.RefreshUI()
		end,
	})

	-- 5 Condition Category Tabs (122px wide each, zero text clipping!)
	local catDefs = {
		{ id = "target", label = "① タゲ・PT連携" },
		{ id = "vitals", label = "② 自分HP/MP" },
		{ id = "state",  label = "③ 毒・麻痺・状態" },
		{ id = "buff",   label = "④ バフ(18種)" },
		{ id = "items",  label = "⑤ 所持・装備" },
	}
	for i, cd in ipairs(catDefs) do
		local cCopy = cd.id
		UI.CreateButton(win, p .. "Cat_" .. cd.id, {
			text      = cd.label,
			x         = rx + 8 + (i - 1) * 126,
			y         = fy + 39,
			width     = 122,
			height    = 26,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			onClick   = function()
				MS.CondCat = cCopy
				MS.RefreshUI()
			end,
		})
	end

	-- Preview Banner showing exact condition & live evaluation!
	UI.CreateCard(win, p .. "PreviewCard", {
		x      = rx + 8,
		y      = fy + 70,
		width  = rw - 16,
		height = 35,
	})

	UI.CreateLabel(win, p .. "PreviewLbl", {
		text      = "",
		x         = rx + 16,
		y         = fy + 78,
		width     = 452,
		height    = 20,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		wordWrap  = false,
		color     = { r = 110, g = 225, b = 255 },
	})

	UI.CreateButton(win, p .. "ElseToggleBtn", {
		text      = "✓ ELSE分岐も作る",
		x         = rx + 476,
		y         = fy + 74,
		width     = 152,
		height    = 26,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "primary",
		tooltip   = "ONにすると『条件を満たす時 (YES)』と『満たさない時 (ELSE/NO)』の両方の枠を作成します。",
		onClick   = function()
			if MS.CondDraft then
				MS.CondDraft.withElse = not MS.CondDraft.withElse
				MS.RefreshUI()
			end
		end,
	})

	-- 18 Pooled Condition Option Buttons (3 cols x 6 rows)
	for idx = 1, MS.COND_OPT_BTNS do
		local idxCopy = idx
		local col = (idx - 1) % 3
		local row = math.floor((idx - 1) / 3)
		UI.CreateButton(win, p .. "OptBtn" .. tostring(idx), {
			text      = "",
			x         = rx + 8 + col * 210,
			y         = fy + 111 + row * 33,
			width     = 204,
			height    = 29,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			onClick   = function() MS.OnCondOptionClick(idxCopy) end,
		})
	end

	-- Parameter / Threshold Adjustment Bar at Bottom of Condition Builder
	UI.CreateCard(win, p .. "ParamCard", {
		x      = rx + 8,
		y      = fy + 314,
		width  = rw - 16,
		height = 136,
		onDrop = function() MS.TryConsumeDroppedStep() end,
	})

	UI.CreateLabel(win, p .. "ParamTitleLbl", {
		text      = "しきい値・詳細パラメータ調整:",
		x         = rx + 18,
		y         = fy + 322,
		width     = 608,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	local stepDefs = {
		{ id = "M10", label = "-10", x = 18,  w = 46,  d = -10 },
		{ id = "M5",  label = "-5",  x = 68,  w = 42,  d = -5 },
		{ id = "M1",  label = "-1",  x = 114, w = 42,  d = -1 },
		{ id = "Val", label = "1",   x = 160, w = 126, d = 0 },
		{ id = "P1",  label = "+1",  x = 290, w = 42,  d = 1 },
		{ id = "P5",  label = "+5",  x = 336, w = 42,  d = 5 },
		{ id = "P10", label = "+10", x = 382, w = 46,  d = 10 },
	}
	for _, sd in ipairs(stepDefs) do
		local dCopy = sd.d
		UI.CreateButton(win, p .. "Step" .. sd.id, {
			text      = sd.label,
			x         = rx + sd.x,
			y         = fy + 346,
			width     = sd.w,
			height    = 26,
			font      = MS.FONT_MAIN,
			fontScale = 1.0,
			style     = (sd.id == "Val") and "primary" or "default",
			tooltip   = (sd.id == "Val") and "クリックして数値を直接キーボード入力します。" or nil,
			onClick   = function()
				if dCopy == 0 then
					MS.PromptCondValueInput()
				else
					MS.AdjustCondValue(dCopy)
				end
			end,
		})
	end

	UI.CreateButton(win, p .. "OpToggleBtn", {
		text      = "判定切替",
		x         = rx + 436,
		y         = fy + 346,
		width     = 190,
		height    = 26,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "warning",
		onClick   = function() MS.ToggleCondPolarity() end,
	})

	-- Quick Presets Row (e.g. Distance 1/2/5/8/10/12 tiles OR HP 25/40/50/70/85/95%!)
	for q = 1, 6 do
		local qCopy = q
		UI.CreateButton(win, p .. "Quick" .. tostring(q), {
			text      = "",
			x         = rx + 18 + (q - 1) * 102,
			y         = fy + 380,
			width     = 96,
			height    = 26,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			onClick   = function() MS.OnCondQuickPresetClick(qCopy) end,
		})
	end

	UI.CreateLabel(win, p .. "HintLbl", {
		text      = "※現在のターゲットが存在し距離条件を満たす場合に YES 側を実行します（分岐ネストは最大2段まで対応）。",
		x         = rx + 18,
		y         = fy + 416,
		width     = rw - 36,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 0.72,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})
	if UI.FitTextToWidth and DoesWindowNameExist(p .. "HintLbl") then
		UI.FitTextToWidth(p .. "HintLbl", "※現在のターゲットが存在し距離条件を満たす場合に YES 側を実行します（分岐ネストは最大2段まで対応）。", rw - 36, 0.72, 0.56)
	end
end

function MS.BuildIconPickerOverlayWidgets(win, rx, fy, rw, fh)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local p = win .. "Icon_"

	UI.CreateCard(win, p .. "Card", {
		x      = rx,
		y      = fy,
		width  = rw,
		height = fh,
		onDrop = function()
			MS.TryAdoptDroppedIcon()
		end,
	})

	UI.CreateLabel(win, p .. "Title", {
		text      = "◆ マクロアイコン選択（アイテム・呪文を直接ドロップでも設定可）",
		x         = rx + 12,
		y         = fy + 9,
		width     = 434,
		height    = 22,
		font      = MS.FONT_TITLE,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(win, p .. "BtnAuto", {
		text      = "1手目から取得",
		x         = rx + 452,
		y         = fy + 7,
		width     = 118,
		height    = 26,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		onClick   = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx and MS.AutoAssignIconFromSteps(mIdx, true) then
				MS.ActiveOverlay = nil
				MS.RefreshUI()
			end
		end,
	})

	UI.CreateButton(win, p .. "BtnClose", {
		text      = "閉じる",
		x         = rx + 576,
		y         = fy + 7,
		width     = 60,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "danger",
		onClick   = function()
			MS.StopIconScrollbarDrag()
			MS.ActiveOverlay = nil
			MS.RefreshUI()
		end,
	})

	local iconTabs = {
		{ id = "rec",     label = "★推奨・使用中" },
		{ id = "spells",  label = "呪文アイコン" },
		{ id = "skills",  label = "特技・スキル" },
		{ id = "items",   label = "アイテム絵柄" },
		{ id = "actions", label = "行動・徳" },
		{ id = "all",     label = "全アイコン" },
	}
	for i, it in ipairs(iconTabs) do
		local catCopy = it.id
		UI.CreateButton(win, p .. "Tab_" .. it.id, {
			text      = it.label,
			x         = rx + 8 + (i - 1) * 105,
			y         = fy + 38,
			width     = 101,
			height    = 26,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			onClick   = function()
				MS.StopIconScrollbarDrag()
				MS.IconCat       = catCopy
				MS.IconScrollRow = 0
				MS.RefreshUI()
			end,
		})
	end

	UI.CreateLabel(win, p .. "InfoLbl", {
		text      = "",
		x         = rx + 12,
		y         = fy + 68,
		width     = rw - 24,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	-- 48 Pooled Icon Cells (8 cols x 6 visible rows — scrolls vertically!)
	for idx = 1, MS.ICON_CELLS do
		local idxCopy = idx
		local col = (idx - 1) % MS.ICON_COLS
		local row = math.floor((idx - 1) / MS.ICON_COLS)
		local cellName = p .. "Cell" .. tostring(idx)
		local spName   = p .. "CellSp" .. tostring(idx)

		UI.CreateIconButton(win, cellName, {
			x        = rx + 12 + col * 73,
			y        = fy + 94 + row * 59,
			width    = 67,
			height   = 53,
			iconSize = 38,
			style    = "default",
			onClick  = function()
				local entry = MS._IconCellEntries and MS._IconCellEntries[idxCopy]
				local mIdx  = MS.GetValidSelectedMacroIndex()
				if entry and mIdx then
					MS.StopIconScrollbarDrag()
					MS.ApplyIconToMacro(mIdx, entry.iconId or 0, entry.tileType or 0, entry.tileHue or 0, false)
					MS.ActiveOverlay = nil
					MS.RefreshUI()
				end
			end,
		})
		if UI.Buttons and UI.Buttons[cellName] then
			UI.Buttons[cellName].onDrop = function() MS.TryAdoptDroppedIcon() end
		end
		CreateWindowFromTemplate(spName, "ArtemisItemSpriteTemplate", win)
		UI.Anchor(spName, "center", cellName, "center", 0, 0)
	end

	-- Right-Side Vertical Scrollbar (Track created BEFORE Thumb so Thumb renders on top)
	UI.CreateCard(win, p .. "SbTrack", {
		x       = rx + 606,
		y       = fy + 120,
		width   = 26,
		height  = 296,
		bg      = { r = 9, g = 13, b = 20, a = 0.96 },
		border  = { r = 56, g = 74, b = 100, a = 0.95 },
		tooltip = "クリックでページ単位に上下スクロール（マウスホイールでもスクロール可能）",
		onClick = function() MS.OnIconScrollbarTrackClick() end,
	})

	UI.CreateButton(win, p .. "SbUp", {
		text      = "▲",
		x         = rx + 606,
		y         = fy + 94,
		width     = 26,
		height    = 24,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "1行上へスクロール",
		onClick   = function() MS.ScrollIconPicker(-1) end,
	})

	UI.CreateButton(win, p .. "SbDown", {
		text      = "▼",
		x         = rx + 606,
		y         = fy + 418,
		width     = 26,
		height    = 24,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "1行下へスクロール",
		onClick   = function() MS.ScrollIconPicker(1) end,
	})

	UI.CreateButton(win, p .. "SbThumb", {
		text        = "=",
		x           = rx + 608,
		y           = fy + 122,
		width       = 22,
		height      = 64,
		font        = MS.FONT_SUB,
		fontScale   = 1.0,
		style       = "primary",
		tooltip     = "上下にドラッグしてアイコン一覧をスクロール",
		onMouseDown = function() MS.StartIconScrollbarDrag() end,
	})
end

function MS.BuildItemPresetOverlayWidgets(win, rx, fy, rw, fh)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local p = win .. "ItemP_"

	UI.CreateCard(win, p .. "Card", {
		x      = rx,
		y      = fy,
		width  = rw,
		height = fh,
	})

	UI.CreateLabel(win, p .. "Title", {
		text      = "◆ よく使うアイテム使用ステップを追加（手元に実物がなくても登録可能）",
		x         = rx + 14,
		y         = fy + 10,
		width     = 548,
		height    = 22,
		font      = MS.FONT_TITLE,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(win, p .. "BtnClose", {
		text      = "閉じる",
		x         = rx + rw - 68,
		y         = fy + 8,
		width     = 58,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "danger",
		onClick   = function()
			MS.ActiveOverlay = nil
			MS.RefreshUI()
		end,
	})

	for i = 1, #MS.ITEM_PRESETS do
		local pr = MS.ITEM_PRESETS[i]
		local col = (i - 1) % 3
		local row = math.floor((i - 1) / 3)
		UI.CreateButton(win, p .. "Btn" .. tostring(i), {
			text      = "＋ " .. pr.label,
			x         = rx + 14 + col * 208,
			y         = fy + 50 + row * 44,
			width     = 200,
			height    = 36,
			font      = MS.FONT_MAIN,
			fontScale = 1.0,
			style     = "default",
			onClick   = function() MS.AddItemPresetStep(pr) end,
		})
	end

	UI.CreateLabel(win, p .. "NoteLbl", {
		text      = "※ 上記以外の武器・装備・ルーンブック・カスタムアイテムも、\nカバンから直接フロー表へドラッグ＆ドロップするだけでそのまま追加できます。",
		x         = rx + 18,
		y         = fy + 244,
		width     = rw - 36,
		height    = 52,
		font      = MS.FONT_MAIN,
		fontScale = 0.65,
		wordWrap  = true,
		color     = theme.TextSecondary,
	})
end

function MS.BuildSharedOverlayWidgets(win, rx, fy, rw, fh)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local p = win .. "Shared_"

	UI.CreateCard(win, p .. "Card", {
		x      = rx,
		y      = fy,
		width  = rw,
		height = fh,
	})

	UI.CreateLabel(win, p .. "Title", {
		text      = "★ 全アカウント共有マクロ一覧（キー割当は共有外）",
		x         = rx + 14,
		y         = fy + 9,
		width     = rw - 172,
		height    = 24,
		font      = MS.FONT_TITLE,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(win, p .. "BtnReload", {
		text      = "再読込",
		x         = rx + rw - 150,
		y         = fy + 7,
		width     = 76,
		height    = 26,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "別クライアント（多重起動中）で保存された最新の共有マクロ一覧をディスクから再読込します。",
		onClick   = function()
			local list = MS.LoadSharedMacros(true)
			MS.ConfirmSharedPushAll = false
			MS.ConfirmSharedDelName = nil
			NotifyUser(string.format("全アカ共有マクロ一覧を再読込しました（全 %d 件）。", #list), false)
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, p .. "BtnClose", {
		text      = "閉じる",
		x         = rx + rw - 68,
		y         = fy + 7,
		width     = 58,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "danger",
		onClick   = function()
			MS.ActiveOverlay = nil
			MS.ConfirmSharedPushAll = false
			MS.ConfirmSharedDelName = nil
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, p .. "BtnSaveSel", {
		text      = "＋ 選択マクロを共有保存",
		x         = rx + 12,
		y         = fy + 38,
		width     = 196,
		height    = 28,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "primary",
		tooltip   = "左の一覧で現在選択しているマクロ1件を全アカ共有ライブラリへ保存します（同名がある場合は上書き更新）。",
		onClick   = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then MS.SaveMacroToShared(mIdx, false) end
		end,
	})

	UI.CreateButton(win, p .. "BtnPushAll", {
		text       = "▲ 全マクロを共有へ一括登録",
		x          = rx + 216,
		y          = fy + 38,
		width      = 200,
		height     = 28,
		font       = MS.FONT_SUB,
		fontScale  = 1.0,
		style      = "default",
		tooltip    = "このキャラクターが持っている全マクロをまとめて全アカ共有ライブラリへ登録・更新します（2段階確認つき）。",
		onClick    = function() MS.PushAllLocalMacrosToShared() end,
		onDblClick = function() end,
	})

	UI.CreateButton(win, p .. "BtnPullAll", {
		text      = "▼ 共有から全件取込・同期",
		x         = rx + 424,
		y         = fy + 38,
		width     = 208,
		height    = 28,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "success",
		tooltip   = "全アカ共有ライブラリの全マクロをこのキャラクターへ一括取込します。\n同名マクロはホットバー配置・キー割当を維持したまま中身だけ最新へ更新されます。",
		onClick   = function() MS.PullAllSharedMacrosToCharacter() end,
	})

	UI.CreateLabel(win, p .. "InfoLbl", {
		text      = "▼ 同名マクロはホットバー配置・キー割当を保ったまま中身とアイコンだけ更新されます",
		x         = rx + 14,
		y         = fy + 70,
		width     = rw - 28,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateLabel(win, p .. "EmptyLbl", {
		text      = "まだ全アカ共有ライブラリにマクロが登録されていません。\n上の『＋ 選択マクロを共有保存』または『▲ 全マクロを共有へ一括登録』を押すと、\n別アカウント・別キャラクターでもそのまま取り込めるようになります。",
		x         = rx + 24,
		y         = fy + 178,
		width     = rw - 48,
		height    = 88,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		align     = "center",
		wordWrap  = true,
		color     = theme.TextSecondary,
	})

	for r = 1, MS.SHARED_ROWS do
		local rCopy = r
		local sp    = p .. "Row" .. tostring(r)
		local rowY  = fy + 94 + (r - 1) * 45

		UI.CreateCard(win, sp .. "Card", {
			x      = rx + 12,
			y      = rowY,
			width  = rw - 24,
			height = 41,
		})

		UI.CreateIconButton(win, sp .. "IconBtn", {
			x        = rx + 18,
			y        = rowY + 3,
			width    = 35,
			height   = 35,
			iconSize = 30,
			style    = "default",
			tooltip  = "クリックでこの共有マクロを現在のキャラクターへ取込・同期します。",
			onClick  = function()
				local e = MS._SharedRowEntries and MS._SharedRowEntries[rCopy]
				if e then MS.ApplySharedEntryToCharacter(e, false) end
			end,
		})
		CreateWindowFromTemplate(sp .. "Sprite", "ArtemisItemSpriteTemplate", win)
		UI.Anchor(sp .. "Sprite", "center", sp .. "IconBtn", "center", 0, 0)

		UI.CreateLabel(win, sp .. "NameLbl", {
			text      = "",
			x         = rx + 60,
			y         = rowY + 4,
			width     = 350,
			height    = 20,
			font      = MS.FONT_MAIN,
			fontScale = 1.0,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		UI.CreateLabel(win, sp .. "MetaLbl", {
			text      = "",
			x         = rx + 60,
			y         = rowY + 22,
			width     = 350,
			height    = 18,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateButton(win, sp .. "PullBtn", {
			text      = "▼ キャラへ追加",
			x         = rx + 416,
			y         = rowY + 7,
			width     = 132,
			height    = 27,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "success",
			tooltip   = "この共有マクロを現在のキャラクターへ追加します（同名がある場合はホットバー・キー割当を保ったまま上書き更新）。",
			onClick   = function()
				local e = MS._SharedRowEntries and MS._SharedRowEntries[rCopy]
				if e then MS.ApplySharedEntryToCharacter(e, false) end
			end,
		})

		UI.CreateButton(win, sp .. "DelBtn", {
			text       = "削除",
			x          = rx + 552,
			y          = rowY + 7,
			width      = 76,
			height     = 27,
			font       = MS.FONT_SUB,
			fontScale  = 1.0,
			style      = "danger",
			tooltip    = "共有ライブラリからこの項目を削除します（各キャラ側の既存マクロは消えません）。",
			onClick    = function() MS.DeleteSharedMacroBySlot(rCopy) end,
			onDblClick = function() end,
		})
	end

	UI.CreateButton(win, p .. "BtnPrev", {
		text      = "◀ 前へ",
		x         = rx + 170,
		y         = fy + fh - 34,
		width     = 84,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		onClick   = function()
			if MS.SharedPage > 1 then
				MS.SharedPage = MS.SharedPage - 1
				MS.RefreshUI()
			end
		end,
	})

	UI.CreateLabel(win, p .. "PageLbl", {
		text      = "1 / 1 (0件)",
		x         = rx + 260,
		y         = fy + fh - 29,
		width     = 124,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		align     = "center",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateButton(win, p .. "BtnNext", {
		text      = "次へ ▶",
		x         = rx + 390,
		y         = fy + fh - 34,
		width     = 84,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		onClick   = function()
			local list = MS.LoadSharedMacros(false)
			local maxP = math.max(1, math.ceil(#list / MS.SHARED_ROWS))
			if MS.SharedPage < maxP then
				MS.SharedPage = MS.SharedPage + 1
				MS.RefreshUI()
			end
		end,
	})
end

function MS.BuildAuditOverlayWidgets(win, rx, fy, rw, fh)
	local UI    = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local p     = win .. "Audit_"

	UI.CreateCard(win, p .. "Card", {
		x      = rx,
		y      = fy,
		width  = rw,
		height = fh,
	})

	UI.CreateLabel(win, p .. "Title", {
		text      = "◆ マクロ棚卸し・不要整理",
		x         = rx + 14,
		y         = fy + 9,
		width     = rw - 172,
		height    = 24,
		font      = MS.FONT_TITLE,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(win, p .. "BtnRescan", {
		text      = "再スキャン",
		x         = rx + rw - 150,
		y         = fy + 7,
		width     = 76,
		height    = 26,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "全ホットバー配置・キー割当・未定義スクリプト関数を最新状態で再診断します。",
		onClick   = function()
			local a = MS.RunMacroAudit()
			local c = a and a.counts or {}
			NotifyUser(string.format("マクロ棚卸し完了（廃止/旧自動 %d件・未登録 %d件）。", tonumber(c.deadLegacy) or 0, tonumber(c.unregOnly) or 0), false)
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, p .. "BtnClose", {
		text      = "閉じる",
		x         = rx + rw - 68,
		y         = fy + 7,
		width     = 58,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "danger",
		noStripe  = true,
		tooltip   = "整理画面を閉じてフローチャート編集へ戻ります。",
		onClick   = function()
			MS.ActiveOverlay = nil
			MS.RefreshUI()
		end,
	})

	-- Category Tabs (620px: 148+6+156+6+148+6+150)
	local catDefs = {
		{ id = "candidates",  x = rx + 12,  w = 148, label = "整理候補",     tip = "廃止済み関数・旧自動生成・ホットバー未登録の整理候補をすべて表示します。" },
		{ id = "dead_legacy", x = rx + 166, w = 156, label = "廃止・旧自動", tip = "未定義関数を呼び出す壊れたマクロや旧バージョンの自動生成ランナーを表示します。" },
		{ id = "unreg_only",  x = rx + 328, w = 148, label = "未登録のみ",   tip = "正常なマクロのうち、どのホットバーにも配置されていないものを表示します。" },
		{ id = "protected",   x = rx + 482, w = 150, label = "配置済・保護", tip = "ホットバー配置済みマクロおよび現行稼働中のシステム保護ランナーを表示します。" },
	}
	for i = 1, #catDefs do
		local cd = catDefs[i]
		UI.CreateButton(win, p .. "Cat_" .. cd.id, {
			text      = cd.label,
			x         = cd.x,
			y         = fy + 38,
			width     = cd.w,
			height    = 26,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = (cd.id == "candidates") and "primary" or "default",
			noStripe  = true,
			tooltip   = cd.tip,
			onClick   = function()
				MS.AuditCategory = cd.id
				MS.AuditPage     = 1
				MS.RefreshUI()
			end,
		})
	end

	-- Quick-Select Bar
	UI.CreateButton(win, p .. "BtnSelDead", {
		text      = "廃止・旧自動を全選択",
		x         = rx + 12,
		y         = fy + 68,
		width     = 176,
		height    = 24,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "warning",
		noStripe  = true,
		tooltip   = "ホットバー未配置かつキー未設定の『廃止関数』『旧自動生成』マクロだけを一括選択します（安全対象のみ）。",
		onClick   = function() MS.SelectAuditDeadAndLegacy() end,
	})

	UI.CreateButton(win, p .. "BtnSelUnreg", {
		text      = "未登録(キー無)も選択",
		x         = rx + 194,
		y         = fy + 68,
		width     = 176,
		height    = 24,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "ホットバー未配置かつキーボード直接割当も無い未登録マクロを追加選択します（キー直結マクロは自動除外）。",
		onClick   = function() MS.SelectAuditUnregisteredNoKey() end,
	})

	UI.CreateButton(win, p .. "BtnSelClear", {
		text      = "選択解除",
		x         = rx + 376,
		y         = fy + 68,
		width     = 88,
		height    = 24,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "チェック済みの選択状態をすべて解除します。",
		onClick   = function() MS.ClearAuditSelection() end,
	})

	UI.CreateLabel(win, p .. "SelCountLbl", {
		text      = "選択: 0件",
		x         = rx + 470,
		y         = fy + 71,
		width     = 162,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		align     = "right",
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateLabel(win, p .. "EmptyLbl", {
		text      = "該当するマクロはありません。\n右上の『再スキャン』で最新状態を再診断できます。",
		x         = rx + 24,
		y         = fy + 184,
		width     = rw - 48,
		height    = 80,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		align     = "center",
		wordWrap  = true,
		color     = theme.TextSecondary,
	})

	-- 7 Pooled Audit Rows (Zero Runtime Window Creation)
	for r = 1, MS.AUDIT_ROWS do
		local rCopy = r
		local ap    = p .. "Row" .. tostring(r)
		local rowY  = fy + 96 + (r - 1) * 45

		UI.CreateCard(win, ap .. "Card", {
			x      = rx + 12,
			y      = rowY,
			width  = rw - 24,
			height = 41,
		})

		UI.CreateButton(win, ap .. "ChkBtn", {
			text      = "[ ]",
			x         = rx + 18,
			y         = rowY + 8,
			width     = 26,
			height    = 25,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			noStripe  = true,
			tooltip   = "一括削除の対象に含めるかどうかを切り替えます（保護対象は選択不可）。",
			onClick   = function()
				local it = MS._AuditRowItems and MS._AuditRowItems[rCopy]
				if not it or it.isActiveSys or it.macroId <= 0 then return end
				if MS.AuditSelectedIds[it.macroId] then
					MS.AuditSelectedIds[it.macroId] = nil
				else
					MS.AuditSelectedIds[it.macroId] = true
				end
				MS.RefreshUI()
			end,
		})

		UI.CreateIconButton(win, ap .. "IconBtn", {
			x        = rx + 48,
			y        = rowY + 3,
			width    = 35,
			height   = 35,
			iconSize = 30,
			style    = "default",
			tooltip  = "クリックでこのマクロの詳細を左ペインで選択・表示します。",
			onClick  = function()
				local it = MS._AuditRowItems and MS._AuditRowItems[rCopy]
				if it and not it.isActiveSys and it.macroIndex > 0 then
					MS.ActiveOverlay = nil
					MS.ListFilter = "all"
					MS.SelectMacro(it.macroIndex)
				end
			end,
		})
		CreateWindowFromTemplate(ap .. "Sprite", "ArtemisItemSpriteTemplate", win)
		UI.Anchor(ap .. "Sprite", "center", ap .. "IconBtn", "center", 0, 0)

		UI.CreateLabel(win, ap .. "NameLbl", {
			text      = "",
			x         = rx + 88,
			y         = rowY + 3,
			width     = 250,
			height    = 19,
			font      = MS.FONT_MAIN,
			fontScale = 1.0,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		UI.CreateLabel(win, ap .. "BadgeLbl", {
			text      = "",
			x         = rx + 342,
			y         = rowY + 3,
			width     = 210,
			height    = 19,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			align     = "right",
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateLabel(win, ap .. "DetailLbl", {
			text      = "",
			x         = rx + 88,
			y         = rowY + 21,
			width     = 464,
			height    = 18,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateButton(win, ap .. "ShowBtn", {
			text      = "表示",
			x         = rx + 558,
			y         = rowY + 7,
			width     = 68,
			height    = 27,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			noStripe  = true,
			tooltip   = "整理画面を閉じて、このマクロの中身をフローチャート画面で確認します。",
			onClick   = function()
				local it = MS._AuditRowItems and MS._AuditRowItems[rCopy]
				if not it then return end
				if it.isActiveSys then
					NotifyUser("現行稼働中のシステム保護マクロのため編集・削除できません。", true)
					return
				end
				MS.ActiveOverlay = nil
				MS.ListFilter = "all"
				MS.SelectMacro(it.macroIndex)
			end,
		})
	end

	-- Footer: Pagination + Bulk Delete
	UI.CreateButton(win, p .. "BtnPrev", {
		text      = "◀ 前へ",
		x         = rx + 12,
		y         = fy + fh - 35,
		width     = 84,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "前のページへ戻ります。",
		onClick   = function()
			if MS.AuditPage > 1 then
				MS.AuditPage = MS.AuditPage - 1
				MS.RefreshUI()
			end
		end,
	})

	UI.CreateLabel(win, p .. "PageLbl", {
		text      = "1 / 1 (0件)",
		x         = rx + 102,
		y         = fy + fh - 30,
		width     = 136,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		align     = "center",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateButton(win, p .. "BtnNext", {
		text      = "次へ ▶",
		x         = rx + 244,
		y         = fy + fh - 35,
		width     = 84,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		noStripe  = true,
		tooltip   = "次のページへ進みます。",
		onClick   = function()
			local list = MS.GetAuditFilteredItems(MS.AuditCategory)
			local maxP = math.max(1, math.ceil(#list / MS.AUDIT_ROWS))
			if MS.AuditPage < maxP then
				MS.AuditPage = MS.AuditPage + 1
				MS.RefreshUI()
			end
		end,
	})

	UI.CreateButton(win, p .. "BtnBulkDelete", {
		text      = "選択 0 件を削除...",
		x         = rx + rw - 226,
		y         = fy + fh - 36,
		width     = 214,
		height    = 28,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "danger",
		noStripe  = true,
		tooltip   = "チェックを付けたマクロの内訳確認ダイアログを開き、安全に一括削除します。",
		onClick   = function() MS.ConfirmAuditBulkDelete() end,
	})
end

----------------------------------------------------------------
-- 16. Condition Builder Interactive Handlers & Refresh
----------------------------------------------------------------
function MS.GetConditionCatOptions(cat)
	if cat == "target" then
		return {
			{ label = "自分がPTメンバー(追従側)",   condType = "party_follower",     defVal = 1,  op = 1 },
			{ label = "自分がPTリーダー or ソロ",   condType = "party_follower",     defVal = 1,  op = 0 },
			{ label = "PT共有目標が視界内にいる",   condType = "party_focus_exists", defVal = 1,  op = 1 },
			{ label = "PT共有目標がいない",         condType = "party_focus_exists", defVal = 1,  op = 0 },
			{ label = "PT共有目標と一致中 (SYNC)",  condType = "party_focus_synced", defVal = 1,  op = 1 },
			{ label = "PT共有目標と不一致",         condType = "party_focus_synced", defVal = 1,  op = 0 },
			{ label = "現在タゲが敵対対象",         condType = "target_enemy",       defVal = 1,  op = 1 },
			{ label = "敵タゲ未選択(空/味方中)",    condType = "target_enemy",       defVal = 1,  op = 0 },
			{ label = "ターゲットとの距離 ≦ N マス", condType = "target_dist_le",     defVal = 1,  op = 1 },
			{ label = "ターゲットとの距離 ≧ N マス", condType = "target_dist_ge",     defVal = 2,  op = 1 },
			{ label = "ターゲットが存在する",       condType = "target_exists",      defVal = 1,  op = 1 },
			{ label = "ターゲットが存在しない",     condType = "target_exists",      defVal = 1,  op = 0 },
			{ label = "ターゲットのHP ≦ N%",        condType = "target_hp_le",       defVal = 50, op = 1 },
			{ label = "ターゲットのHP ≧ N%",        condType = "target_hp_ge",       defVal = 80, op = 1 },
			{ label = "ターゲットが毒状態",         condType = "target_poison",      defVal = 1,  op = 1 },
			{ label = "ターゲットが非毒状態",       condType = "target_poison",      defVal = 1,  op = 0 },
		}
	elseif cat == "vitals" then
		return {
			{ label = "自分のHP ≦ N%",          condType = "self_hp_le",       defVal = 70, op = 1 },
			{ label = "自分のHP ≧ N%",          condType = "self_hp_ge",       defVal = 90, op = 1 },
			{ label = "自分のマナ ≦ N%",        condType = "self_mana_le",     defVal = 30, op = 1 },
			{ label = "自分のマナ ≧ N%",        condType = "self_mana_ge",     defVal = 50, op = 1 },
			{ label = "自分のマナ実数値 ≧ N",   condType = "self_mana_raw_ge", defVal = 15, op = 1 },
			{ label = "自分のスタミナ ≦ N%",    condType = "self_stam_le",     defVal = 40, op = 1 },
			{ label = "自分のスタミナ ≧ N%",    condType = "self_stam_ge",     defVal = 80, op = 1 },
		}
	elseif cat == "state" then
		return {
			{ label = "自分が毒状態 (Poison)",       condType = "self_poison",   defVal = 1, op = 1 },
			{ label = "自分が非毒状態",             condType = "self_poison",   defVal = 1, op = 0 },
			{ label = "自分が回復不可 (Mortal/黄)", condType = "self_mortal",   defVal = 1, op = 1 },
			{ label = "自分が回復可能 (非Mortal)",  condType = "self_mortal",   defVal = 1, op = 0 },
			{ label = "自分が麻痺・拘束中",         condType = "self_paralyze", defVal = 1, op = 1 },
			{ label = "戦闘モード中 (War ON)",      condType = "self_warmode",  defVal = 1, op = 1 },
			{ label = "平和モード中 (Peace)",       condType = "self_warmode",  defVal = 1, op = 0 },
			{ label = "騎乗中 (Mounted)",           condType = "self_mounted",  defVal = 1, op = 1 },
			{ label = "徒歩状態 (未騎乗)",          condType = "self_mounted",  defVal = 1, op = 0 },
		}
	elseif cat == "buff" then
		local out = {}
		for i = 1, #MS.BUFF_CATALOG do
			local b = MS.BUFF_CATALOG[i]
			out[#out + 1] = { label = b.label, condType = "buff_state", buffKey = b.key }
		end
		return out
	else
		local out = {
			{ label = "所持アイテム数 ≧ N個", condType = "item_count_ge", defVal = 1, op = 1 },
			{ label = "所持アイテム数 ≦ N個", condType = "item_count_le", defVal = 0, op = 1 },
			{ label = "ペット最低HP ≦ N%",    condType = "pet_hp_le",     defVal = 60, op = 1 },
			{ label = "フォロワー数 ≦ N",     condType = "followers_le",  defVal = 3, op = 1 },
			{ label = "フォロワー数 ≧ N",     condType = "followers_ge",  defVal = 1, op = 1 },
		}
		for i = 1, #MS.EQUIP_SLOTS do
			local es = MS.EQUIP_SLOTS[i]
			out[#out + 1] = { label = es.label .. "を装備中", condType = "equip_slot", slot = es.slot, op = 1 }
			out[#out + 1] = { label = es.label .. "が未装備", condType = "equip_slot", slot = es.slot, op = 0 }
		end
		return out
	end
end

function MS.OnCondOptionClick(idx)
	local d = MS.CondDraft
	if not d then return end
	local opts = MS.GetConditionCatOptions(MS.CondCat)
	local sel  = opts[idx]
	if not sel then return end

	local prevType = d.condType
	d.condType = sel.condType
	if sel.condType == "buff_state" then
		d.buffKey = sel.buffKey
		if prevType ~= "buff_state" then
			d.op = 0 -- Default to "Buff Missing (切れている時)" which is most common for auto-recast!
		end
	else
		if sel.op ~= nil then d.op = sel.op end
		if sel.slot ~= nil then d.slot = sel.slot end
		if prevType ~= sel.condType and sel.defVal ~= nil then
			d.val = sel.defVal
		end
	end
	MS.RefreshUI()
end

function MS.AdjustCondValue(delta)
	local d = MS.CondDraft
	if not d then return end
	local ct = d.condType
	local v = (tonumber(d.val) or 1) + delta
	if ct == "target_dist_le" or ct == "target_dist_ge" then
		v = math.max(0, math.min(24, v))
	elseif string.find(ct, "_hp_") or string.find(ct, "_mana_le") or string.find(ct, "_mana_ge") or string.find(ct, "_stam_") or ct == "pet_hp_le" then
		v = math.max(5, math.min(100, v))
	elseif ct == "self_mana_raw_ge" then
		v = math.max(1, math.min(250, v))
	elseif ct == "followers_le" or ct == "followers_ge" then
		v = math.max(0, math.min(5, v))
	else
		v = math.max(0, math.min(999, v))
	end
	d.val = v
	MS.RefreshUI()
end

function MS.PromptCondValueInput()
	local d = MS.CondDraft
	if not d or not RenameWindow or not RenameWindow.Create then return end
	RenameWindow.Create({
		title        = W("条件しきい値の設定"),
		subtitle     = W("条件のしきい値（数値）を入力してください:"),
		text         = W(tostring(tonumber(d.val) or 1)),
		maxChars     = 8,
		id           = 0,
		callfunction = function(_, enteredW)
			local n = tonumber(WToUtf8(enteredW))
			if n then
				d.val = math.floor(n)
				MS.AdjustCondValue(0)
			else
				NotifyUser("有効な数値を入力してください。", true)
			end
		end,
	})
end

function MS.ToggleCondPolarity()
	local d = MS.CondDraft
	if not d then return end
	local ct = d.condType
	if ct == "target_dist_le" then d.condType = "target_dist_ge"
	elseif ct == "target_dist_ge" then d.condType = "target_dist_le"
	elseif ct == "target_hp_le" then d.condType = "target_hp_ge"
	elseif ct == "target_hp_ge" then d.condType = "target_hp_le"
	elseif ct == "self_hp_le" then d.condType = "self_hp_ge"
	elseif ct == "self_hp_ge" then d.condType = "self_hp_le"
	elseif ct == "self_mana_le" then d.condType = "self_mana_ge"
	elseif ct == "self_mana_ge" then d.condType = "self_mana_le"
	elseif ct == "self_stam_le" then d.condType = "self_stam_ge"
	elseif ct == "self_stam_ge" then d.condType = "self_stam_le"
	elseif ct == "item_count_ge" then d.condType = "item_count_le"
	elseif ct == "item_count_le" then d.condType = "item_count_ge"
	elseif ct == "followers_le" then d.condType = "followers_ge"
	elseif ct == "followers_ge" then d.condType = "followers_le"
	else
		d.op = (tonumber(d.op) == 1) and 0 or 1
	end
	MS.RefreshUI()
end

function MS.OnCondQuickPresetClick(qIdx)
	local d = MS.CondDraft
	if not d then return end
	local ct = d.condType
	if ct == "target_dist_le" or ct == "target_dist_ge" then
		local presets = { 1, 2, 5, 8, 10, 12 }
		if presets[qIdx] then d.val = presets[qIdx] end
	elseif ct == "item_count_ge" or ct == "item_count_le" then
		local itemQuick = {
			MS.ITEM_PRESETS[1], -- 解毒POT
			MS.ITEM_PRESETS[2], -- 回復POT
			MS.ITEM_PRESETS[3], -- 活力POT
			MS.ITEM_PRESETS[7], -- 包帯
			MS.ITEM_PRESETS[8], -- リンゴ
			MS.ITEM_PRESETS[10], -- 矢
		}
		local ip = itemQuick[qIdx]
		if ip then
			d.itemType = ip.type
			d.itemHue  = (ip.hue > 0) and ip.hue or -1
			d.itemName = ip.name
		end
	elseif ct == "self_mana_raw_ge" then
		local mPresets = { 6, 10, 15, 20, 30, 40 }
		if mPresets[qIdx] then d.val = mPresets[qIdx] end
	else
		local pctPresets = { 25, 40, 50, 70, 85, 95 }
		if pctPresets[qIdx] then d.val = pctPresets[qIdx] end
	end
	MS.RefreshUI()
end

----------------------------------------------------------------
-- 17. Row Context Actions & Menus
----------------------------------------------------------------
function MS.OnFlowRowCtxClick(rowSlot, btnNum)
	local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rowSlot]
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not nIdx or not mIdx then return end
	local doc  = MS.GetOrLoadDoc(mIdx)
	local node = doc and doc.nodes and doc.nodes[nIdx]
	if not node then return end

	if node.kind == "if" then
		if btnNum == 1 then
			MS.OpenConditionBuilderForEdit(nIdx)
		elseif btnNum == 2 then
			MS.ToggleElseOnIfNode(nIdx, false)
		elseif btnNum == 3 then
			MS.InsertAfterIdx = nIdx
			NotifyUser("挿入位置をこのIFブロック（YES側）の先頭に設定しました。", false)
			MS.RefreshUI()
		end
		return
	elseif node.kind == "else" then
		if btnNum == 1 then
			MS.InsertAfterIdx = nIdx
			NotifyUser("挿入位置をこのELSEブロック（NO側）の先頭に設定しました。", false)
			MS.RefreshUI()
		end
		return
	elseif node.kind == "endif" then
		if btnNum == 1 then
			MS.InsertAfterIdx = nIdx
			NotifyUser("挿入位置をこの分岐ブロックの直後に設定しました。", false)
			MS.RefreshUI()
		end
		return
	end

	-- Action Step
	if btnNum == 1 then
		if node.actType == SystemData.UserAction.TYPE_DELAY then
			MS.AdjustStepDelay(nIdx, -0.1)
		elseif MS.CanNodeHaveTarget(node) then
			MS.CycleStepTarget(nIdx)
		elseif MS.ConfigureCatalogActionStep(mIdx, nIdx, false) then
			return
		else
			MS.PromptEditStepSpeech(nIdx)
		end
	elseif btnNum == 2 then
		if node.actType == SystemData.UserAction.TYPE_DELAY then
			MS.AdjustStepDelay(nIdx, 0.1)
		elseif MS.CanNodeHaveTarget(node) then
			MS.OpenStepTargetMenu(nIdx, MS.WindowName .. "FRow" .. tostring(rowSlot) .. "Ctx1")
		end
	elseif btnNum == 3 then
		if node.actType == SystemData.UserAction.TYPE_DELAY then
			MS.PromptEditStepDelay(nIdx)
		else
			local sIcon, sItemType, sItemHue = MS.ResolveStepVisuals(node)
			if sItemType > 0 then
				MS.ApplyIconToMacro(mIdx, 0, sItemType, sItemHue, false)
			elseif sIcon > 0 then
				MS.ApplyIconToMacro(mIdx, sIcon, 0, 0, false)
			end
		end
	end
end

function MS.OnFlowRowCtxRClick(rowSlot, btnNum)
	local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rowSlot]
	if not nIdx then return end
	local mIdx = MS.GetValidSelectedMacroIndex()
	local doc  = mIdx and MS.GetOrLoadDoc(mIdx)
	local node = doc and doc.nodes and doc.nodes[nIdx]
	if node and node.kind == "action" and btnNum == 1 and MS.CanNodeHaveTarget(node) then
		MS.OpenStepTargetMenu(nIdx, MS.WindowName .. "FRow" .. tostring(rowSlot) .. "Ctx1")
	end
end

function MS.OnFlowRowClick(rowSlot)
	local nIdx = MS._FlowRowNodeIdx and MS._FlowRowNodeIdx[rowSlot]
	if not nIdx then return end
	local mIdx  = MS.GetValidSelectedMacroIndex()
	local doc   = mIdx and MS.GetOrLoadDoc(mIdx)
	local nodes = (doc and doc.nodes) or {}
	local total = #nodes
	if total <= 0 then return end

	if nIdx == 1 then
		if total == 1 then
			if MS.InsertAfterIdx == -1 then
				MS.InsertAfterIdx = 0
				NotifyUser("挿入位置を『末尾に追加』に変更しました。", false)
			else
				MS.InsertAfterIdx = -1
				NotifyUser("挿入位置を『先頭（1行目の前）』に変更しました。", false)
			end
		else
			if MS.InsertAfterIdx == 1 then
				MS.InsertAfterIdx = -1
				NotifyUser("挿入位置を『先頭（1行目の前）』に変更しました。", false)
			elseif MS.InsertAfterIdx == -1 then
				MS.InsertAfterIdx = 0
				NotifyUser("挿入位置を『末尾に追加』に変更しました。", false)
			else
				MS.InsertAfterIdx = 1
				NotifyUser("挿入位置を『1行目の直後』に変更しました。", false)
			end
		end
	elseif nIdx < total then
		if MS.InsertAfterIdx == nIdx then
			MS.InsertAfterIdx = 0
			NotifyUser("挿入位置を『末尾に追加』に戻しました。", false)
		else
			MS.InsertAfterIdx = nIdx
			NotifyUser(string.format("挿入位置を『%d行目の直後』に変更しました。", nIdx), false)
		end
	else
		if MS.InsertAfterIdx ~= 0 then
			MS.InsertAfterIdx = 0
			NotifyUser("挿入位置を『末尾に追加』に戻しました。", false)
		else
			MS.OpenInsertCursorMenu()
			return
		end
	end
	MS.RefreshUI()
end

function MS.OpenInsertCursorMenu()
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx or not ContextMenu then return end
	local doc   = MS.GetOrLoadDoc(mIdx)
	local nodes = (doc and doc.nodes) or {}
	if #nodes == 0 then
		NotifyUser("まだステップがありません（最初の1手を追加すると、2手目以降で挿入位置を選択できます）。", false)
		return
	end

	local layout = MS.ComputeFlowLayout(doc)
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("▲ 先頭（1行目の前）に追加"),
		0,
		"ins_pos",
		-1,
		MS.InsertAfterIdx == -1
	)

	for i = 1, #nodes - 1 do
		local n   = nodes[i]
		local inf = layout[i]
		local lbl
		if n.kind == "if" then
			lbl = string.format("%d行目の直後 ↳ [IF %d段目: YES側へ追加]", i, (inf and inf.ifLevel) or 1)
		elseif n.kind == "else" then
			lbl = string.format("%d行目の直後 ↳ [ELSE: NO側へ追加]", i)
		elseif n.kind == "endif" then
			lbl = string.format("%d行目の直後 [END IF の次へ追加]", i)
		else
			lbl = string.format("%d行目の直後 （%s の次）", i, Utf8Truncate(MS.DescribeActionNode(n), 18, ".."))
		end
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(lbl),
			0,
			"ins_pos",
			i,
			MS.InsertAfterIdx == i
		)
	end

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("▼ 末尾（最後の行の次）に追加"),
		0,
		"ins_pos",
		0,
		MS.InsertAfterIdx == 0
	)

	ContextMenu.ActivateLuaContextMenu(function(code, posParam)
		if code ~= "ins_pos" then return end
		local target = tonumber(posParam) or 0
		MS.InsertAfterIdx = target
		if target == -1 then
			MS.FlowPage = 1
			NotifyUser("挿入位置を『先頭（1行目の前）』に設定しました。", false)
		elseif target > 0 and target < #nodes then
			MS.FlowPage = math.max(1, math.ceil(target / MS.FLOW_ROWS))
			NotifyUser(string.format("挿入位置を『%d行目の直後』に設定しました。", target), false)
		else
			MS.InsertAfterIdx = 0
			MS.FlowPage = math.max(1, math.ceil(#nodes / MS.FLOW_ROWS))
			NotifyUser("挿入位置を『末尾に追加』に設定しました。", false)
		end
		MS.RefreshUI()
	end)
end

function MS.OpenStepContextMenu(nodeIdx)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx or not ContextMenu then return end
	local doc  = MS.GetOrLoadDoc(mIdx)
	local node = doc and doc.nodes and doc.nodes[nodeIdx]
	if not node then return end

	local beforeVal = (nodeIdx <= 1) and -1 or (nodeIdx - 1)
	local afterVal  = (nodeIdx >= #doc.nodes) and 0 or nodeIdx

	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("▲ この行の前にステップ挿入位置をセット"), 0, "set_ins_before", beforeVal, MS.InsertAfterIdx == beforeVal)
	ContextMenu.CreateLuaContextMenuItemWithString(W("▼ この行の直後にステップ挿入位置をセット"), 0, "set_ins", afterVal, MS.InsertAfterIdx == afterVal)
	if node.kind == "if" then
		ContextMenu.CreateLuaContextMenuItemWithString(W("◆ 条件の内容を変更..."), 0, "edit_if", nodeIdx, false)
		ContextMenu.CreateLuaContextMenuItemWithString(W("↳ ELSE (不一致時) 分岐を追加/解除"), 0, "toggle_else", nodeIdx, false)
	elseif node.kind == "action" then
		local sIcon, sItemType = MS.ResolveStepVisuals(node)
		if sItemType > 0 or sIcon > 0 then
			ContextMenu.CreateLuaContextMenuItemWithString(W("★ この絵柄をマクロアイコンに設定"), 0, "set_face", nodeIdx, false)
		end
		if MS.CanNodeHaveTarget(node) then
			ContextMenu.CreateLuaContextMenuItemWithString(W("対象 (ターゲット種別) を変更..."), 0, "tgt_menu", nodeIdx, false)
		end
		if node.actType == SystemData.UserAction.TYPE_DELAY then
			ContextMenu.CreateLuaContextMenuItemWithString(W("待機秒数を数値入力..."), 0, "edit_delay", nodeIdx, false)
		elseif node.speech ~= nil then
			ContextMenu.CreateLuaContextMenuItemWithString(W("発言/スクリプトを編集..."), 0, "edit_speech", nodeIdx, false)
		end
		ContextMenu.CreateLuaContextMenuItemWithString(W("このステップを複製"), 0, "dup_step", nodeIdx, false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("削除"), 0, "del_step", nodeIdx, false)

	ContextMenu.ActivateLuaContextMenu(function(code, idx)
		if code == "set_ins_before" or code == "set_ins" then
			MS.InsertAfterIdx = tonumber(idx) or 0
			MS.RefreshUI()
		elseif code == "edit_if" then
			MS.OpenConditionBuilderForEdit(idx)
		elseif code == "toggle_else" then
			MS.ToggleElseOnIfNode(idx, false)
		elseif code == "set_face" then
			local n = doc.nodes[idx]
			if n then
				local fIcon, fItemType, fItemHue = MS.ResolveStepVisuals(n)
				if fItemType > 0 then
					MS.ApplyIconToMacro(mIdx, 0, fItemType, fItemHue, false)
				else
					MS.ApplyIconToMacro(mIdx, fIcon, 0, 0, false)
				end
			end
		elseif code == "tgt_menu" then
			MS.OpenStepTargetMenu(idx, MS.WindowName)
		elseif code == "edit_delay" then
			MS.PromptEditStepDelay(idx)
		elseif code == "edit_speech" then
			MS.PromptEditStepSpeech(idx)
		elseif code == "dup_step" then
			local n = doc.nodes[idx]
			if n and #doc.nodes < MS.MAX_NODES then
				local copy = {}
				for k, v in pairs(n) do copy[k] = v end
				table.insert(doc.nodes, idx + 1, copy)
				MS.CompileMacroToNative(mIdx, doc)
				MS.RefreshUI()
			end
		elseif code == "del_step" then
			MS.DeleteFlowNode(idx)
		end
	end)
end

function MS.OpenMacroListContextMenu(macroIndex)
	if not ContextMenu then return end
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ アイコンを変更..."), 0, "pick_icon", macroIndex, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 全アカ共有へ保存/更新"), 0, "share_save", macroIndex, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 全アカ共有マクロ一覧を開く..."), 0, "share_open", macroIndex, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("キーを割り当て"), 0, "bind_key", macroIndex, false)
	local barId = StaticMacroBarId()
	local curBind = UserActionMacroGetBinding and UserActionMacroGetBinding(barId, macroIndex) or L""
	if curBind ~= L"" then
		ContextMenu.CreateLuaContextMenuItemWithString(W("キー割り当てを解除"), 0, "unbind_key", macroIndex, false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("このマクロを複製"), 0, "dup", macroIndex, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("1スロット専用ホットバーとして取り出す"), 0, "spawn_bar", macroIndex, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("マクロを削除"), 0, "del", macroIndex, false)

	ContextMenu.ActivateLuaContextMenu(function(code, idx)
		if code == "del" then
			MS.SelectMacro(idx)
			local mName = WToUtf8(UserActionMacroGetName(barId, idx))
			if UO_StandardDialog and UO_StandardDialog.CreateDialog then
				local dlgWin = "ArtemisMacroDeleteConfirmDialog"
				if DoesWindowNameExist(dlgWin) then
					DestroyWindow(dlgWin)
				end
				if UO_StandardDialog.DialogData then
					UO_StandardDialog.DialogData[dlgWin] = nil
				end
				UO_StandardDialog.CreateDialog({
					windowName = "ArtemisMacroDeleteConfirm",
					title      = W("マクロの削除"),
					body       = W("マクロ『" .. mName .. "』を削除しますか？"),
					buttons    = {
						{
							textTid  = UO_StandardDialog.TID_OKAY,
							callback = function() MS.ExecuteDeleteMacro(idx) end,
						},
						{ textTid = UO_StandardDialog.TID_CANCEL },
					},
				})
			else
				MS.ExecuteDeleteMacro(idx)
			end
			return
		end
		MS.SelectMacro(idx)
		if code == "pick_icon" then
			MS.ActiveOverlay = "icon"
			MS.IconScrollRow = 0
			MS.RefreshUI()
		elseif code == "share_save" then
			MS.SaveMacroToShared(idx, false)
		elseif code == "share_open" then
			MS.LoadSharedMacros(true)
			MS.ConfirmSharedPushAll = false
			MS.ConfirmSharedDelName = nil
			MS.ActiveOverlay = nil
			MS.ListFilter = "shared"
			MS.ListPage   = 1
			MS.RefreshUI()
		elseif code == "bind_key" then
			MS.StartKeybindRecord(idx)
		elseif code == "unbind_key" then
			MS.ClearMacroKeybind(idx)
		elseif code == "dup" then
			MS.DuplicateSelectedMacro()
		elseif code == "spawn_bar" then
			MS.BeginDragMacroToHotbar(idx, SystemData.ButtonFlags.CONTROL)
		end
	end)
end

function MS.AdjustRepeatCount(delta)
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end
	local nxt = math.max(MS.MIN_REPEAT_COUNT, math.min(MS.MAX_REPEAT_COUNT, math.floor((tonumber(doc.repeatCount) or MS.MIN_REPEAT_COUNT) + delta)))
	doc.repeatCount = nxt
	MS.CompileMacroToNative(mIdx, doc, true)
	MS.RefreshUI()
end

function MS.PromptRepeatCount()
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx or not RenameWindow or not RenameWindow.Create then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end
	local curRep = math.max(MS.MIN_REPEAT_COUNT, math.min(MS.MAX_REPEAT_COUNT, math.floor(tonumber(doc.repeatCount) or MS.MIN_REPEAT_COUNT)))
	RenameWindow.Create({
		title        = W("繰り返し回数の設定"),
		subtitle     = W("繰り返し回数（2〜10）を入力してください:"),
		text         = W(tostring(curRep)),
		maxChars     = 4,
		id           = mIdx,
		callfunction = function(_, enteredW)
			local n = tonumber(WToUtf8(enteredW))
			if n then
				doc.repeatCount = math.max(MS.MIN_REPEAT_COUNT, math.min(MS.MAX_REPEAT_COUNT, math.floor(n)))
				MS.CompileMacroToNative(mIdx, doc, true)
				MS.RefreshUI()
				NotifyUser(string.format("繰り返し回数を %d 回に設定しました。", doc.repeatCount), false)
			else
				NotifyUser("2〜10 の有効な数値を入力してください。", true)
			end
		end,
	})
end

function MS.OnFaceBoxCheckDrop()
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		MS.TryAdoptDroppedIcon()
	end
end

----------------------------------------------------------------
-- 18. Full Pooled UI Refresh (0 Allocations / 0 DestroyWindow!)
----------------------------------------------------------------
function MS.RefreshStatusStrip()
	local win = MS.WindowName
	local UI  = Artemis.UI
	if not UI or not DoesWindowNameExist(win .. "StatusStripLbl") then return end
	local theme   = (Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = UI.IsLightTheme and UI.IsLightTheme()
	local maxPx   = (MS.RIGHT_W or 644) - 26
	if MS.StatusMessage and MS.StatusMessage ~= "" then
		local col = MS.StatusIsWarn
			and (isLight and { r = 180, g = 83, b = 9 } or { r = 251, g = 191, b = 36 })
			or (isLight and { r = 21, g = 128, b = 61 } or { r = 134, g = 239, b = 172 })
		local msgFit = (UI.FitTextToWidth and UI.FitTextToWidth("● " .. MS.StatusMessage, MS.FONT_SUB, 1.0, maxPx, ".."))
			or ("● " .. MS.StatusMessage)
		UI.SetText(win .. "StatusStripLbl", msgFit, col)
	else
		local defMsg = "▼ 上から下へ順番に実行（条件分岐IFは最大2段ネスト対応・呪文やアイテムを直接ドロップで追加）"
		local msgFit = (UI.FitTextToWidth and UI.FitTextToWidth(defMsg, MS.FONT_SUB, 1.0, maxPx, "..")) or defMsg
		UI.SetText(win .. "StatusStripLbl", msgFit, theme.TextSecondary)
	end
end

local function SetOverlayGroupShowing(win, groupPrefix, names, show)
	for i = 1, #names do
		local w = win .. groupPrefix .. names[i]
		if DoesWindowNameExist(w) then
			WindowSetShowing(w, show)
		end
	end
end

function MS.HideAllOverlayWidgets(win)
	win = win or MS.WindowName
	SetOverlayGroupShowing(win, "Cond_", {
		"Card", "Title", "BtnCommit", "BtnCancel",
		"Cat_target", "Cat_vitals", "Cat_state", "Cat_buff", "Cat_items",
		"PreviewCard", "PreviewLbl", "ElseToggleBtn",
		"ParamCard", "ParamTitleLbl", "StepM10", "StepM5", "StepM1", "StepVal", "StepP1", "StepP5", "StepP10",
		"OpToggleBtn", "HintLbl",
	}, false)
	for i = 1, MS.COND_OPT_BTNS do
		if DoesWindowNameExist(win .. "Cond_OptBtn" .. tostring(i)) then
			WindowSetShowing(win .. "Cond_OptBtn" .. tostring(i), false)
		end
	end
	for q = 1, 6 do
		if DoesWindowNameExist(win .. "Cond_Quick" .. tostring(q)) then
			WindowSetShowing(win .. "Cond_Quick" .. tostring(q), false)
		end
	end

	SetOverlayGroupShowing(win, "Icon_", {
		"Card", "Title", "BtnAuto", "BtnClose",
		"Tab_rec", "Tab_spells", "Tab_skills", "Tab_items", "Tab_actions", "Tab_all",
		"InfoLbl", "SbTrack", "SbUp", "SbDown", "SbThumb",
	}, false)
	for i = 1, MS.ICON_CELLS do
		if DoesWindowNameExist(win .. "Icon_Cell" .. tostring(i)) then
			WindowSetShowing(win .. "Icon_Cell" .. tostring(i), false)
		end
		if DoesWindowNameExist(win .. "Icon_CellSp" .. tostring(i)) then
			WindowSetShowing(win .. "Icon_CellSp" .. tostring(i), false)
		end
	end

	SetOverlayGroupShowing(win, "ItemP_", { "Card", "Title", "BtnClose", "NoteLbl" }, false)
	for i = 1, #MS.ITEM_PRESETS do
		if DoesWindowNameExist(win .. "ItemP_Btn" .. tostring(i)) then
			WindowSetShowing(win .. "ItemP_Btn" .. tostring(i), false)
		end
	end

	SetOverlayGroupShowing(win, "Shared_", {
		"Card", "Title", "BtnReload", "BtnClose",
		"BtnSaveSel", "BtnPushAll", "BtnPullAll",
		"InfoLbl", "EmptyLbl", "BtnPrev", "PageLbl", "BtnNext",
	}, false)
	for r = 1, MS.SHARED_ROWS do
		local sp = win .. "Shared_Row" .. tostring(r)
		for _, sfx in ipairs({ "Card", "IconBtn", "Sprite", "NameLbl", "MetaLbl", "PullBtn", "DelBtn" }) do
			if DoesWindowNameExist(sp .. sfx) then
				WindowSetShowing(sp .. sfx, false)
			end
		end
	end

	SetOverlayGroupShowing(win, "Audit_", {
		"Card", "Title", "BtnRescan", "BtnClose",
		"Cat_candidates", "Cat_dead_legacy", "Cat_unreg_only", "Cat_protected",
		"BtnSelDead", "BtnSelUnreg", "BtnSelClear", "SelCountLbl",
		"EmptyLbl", "BtnPrev", "PageLbl", "BtnNext", "BtnBulkDelete",
	}, false)
	for r = 1, MS.AUDIT_ROWS do
		local ap = win .. "Audit_Row" .. tostring(r)
		for _, sfx in ipairs({ "Card", "ChkBtn", "IconBtn", "Sprite", "NameLbl", "BadgeLbl", "DetailLbl", "ShowBtn" }) do
			if DoesWindowNameExist(ap .. sfx) then
				WindowSetShowing(ap .. sfx, false)
			end
		end
	end
end

function MS.ShowSharedMacroHoverTooltip(anchorWin, entry)
	if not anchorWin or not DoesWindowNameExist(anchorWin) or not entry or not Tooltips or not Tooltips.CreateTextOnlyTooltip then
		return
	end
	local sDoc = entry.doc or MS.DeserializeDoc(entry.docRaw or "")
	local lines = { "【共有マクロ】 " .. tostring(entry.name or "") }
	if sDoc and sDoc.nodes then
		local stepNo = 0
		for i = 1, #sDoc.nodes do
			local nd = sDoc.nodes[i]
			if nd then
				if nd.kind == "if" then
					lines[#lines + 1] = "  [IF] " .. MS.FormatConditionSummary(nd, true)
				elseif nd.kind == "else" then
					lines[#lines + 1] = "  [ELSE]"
				elseif nd.kind == "endif" then
					lines[#lines + 1] = "  [END IF]"
				elseif nd.kind == "action" then
					stepNo = stepNo + 1
					if stepNo <= 8 then
						lines[#lines + 1] = string.format("  %d. %s", stepNo, MS.DescribeActionNode(nd))
					end
				end
			end
			if #lines >= 12 then
				lines[#lines + 1] = "  ..."
				break
			end
		end
	end
	lines[#lines + 1] = ""
	lines[#lines + 1] = "[右端ボタン] このキャラへ取込・反映 ｜ [右クリック] 共有メニュー"
	Tooltips.CreateTextOnlyTooltip(anchorWin, W(table.concat(lines, "\n")))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function MS.OpenSharedTabContextMenu()
	if not ContextMenu then return end
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("▼ 共有マクロを全件このキャラへ一括取込"), 0, "pull_all", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("▲ このキャラの全マクロを共有へ一括保存"), 0, "push_all", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("⟳ 共有マクロ一覧を再読込"), 0, "reload_shared", 0, false)
	ContextMenu.ActivateLuaContextMenu(function(code)
		if code == "pull_all" then
			MS.PullAllSharedMacrosToCharacter(false)
		elseif code == "push_all" then
			MS.ConfirmSharedPushAll = true
			MS.PushAllLocalMacrosToShared(false)
		elseif code == "reload_shared" then
			local list = MS.LoadSharedMacros(true)
			NotifyUser(string.format("共有マクロ一覧を再読込しました（全 %d 件）。", #list), false)
			MS.RefreshUI()
		end
	end)
end

function MS.OpenSharedRowContextMenu(entry)
	if not ContextMenu or not entry then return end
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("▼ このキャラへ取込・反映: " .. Utf8Truncate(entry.name or "", 18, "..")), 0, "pull_one", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("▼ 共有マクロを全件一括取込"), 0, "pull_all", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("▲ このキャラの全マクロを共有へ一括保存"), 0, "push_all", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("⟳ 共有マクロ一覧を再読込"), 0, "reload_shared", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("✕ 共有マクロ一覧から削除"), 0, "del_shared", 0, false)
	ContextMenu.ActivateLuaContextMenu(function(code)
		if code == "pull_one" then
			local tIdx = MS.ApplySharedEntryToCharacter(entry, false)
			if tIdx then
				MS.SelectMacro(tIdx)
			end
		elseif code == "pull_all" then
			MS.PullAllSharedMacrosToCharacter(false)
		elseif code == "push_all" then
			MS.ConfirmSharedPushAll = true
			MS.PushAllLocalMacrosToShared(false)
		elseif code == "reload_shared" then
			local list = MS.LoadSharedMacros(true)
			NotifyUser(string.format("共有マクロ一覧を再読込しました（全 %d 件）。", #list), false)
			MS.RefreshUI()
		elseif code == "del_shared" then
			MS.SelectedSharedName = entry.name
			MS.ConfirmSharedDelName = entry.name
			MS.DeleteSelectedMacro()
		end
	end)
end

function MS.OnLeftRowMouseDown(rowSlot, fromIcon)
	if MS.ListFilter == "shared" then
		local entry = MS._ListRowSharedEntry and MS._ListRowSharedEntry[rowSlot]
		if not entry then return end
		MS.SelectedSharedName = entry.name
		MS.ConfirmSharedDelName = nil
		local localIdx = MS.FindLocalUserMacroByName(entry.name)
		if fromIcon then
			if not localIdx then
				localIdx = MS.ApplySharedEntryToCharacter(entry, true)
			end
			if localIdx then
				MS.SelectMacro(localIdx)
				MS.BeginDragMacroToHotbar(localIdx, nil)
				return
			end
		elseif localIdx then
			MS.SelectMacro(localIdx)
			return
		end
		MS.RefreshUI()
		return
	end
	local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rowSlot]
	if mIdx then
		MS.SelectMacro(mIdx)
		if fromIcon then
			MS.BeginDragMacroToHotbar(mIdx, nil)
		end
	end
end

function MS.OnLeftRowClick(rowSlot)
	if MS.ListFilter == "shared" then
		local entry = MS._ListRowSharedEntry and MS._ListRowSharedEntry[rowSlot]
		if not entry then return end
		MS.SelectedSharedName = entry.name
		MS.ConfirmSharedDelName = nil
		local localIdx = MS.FindLocalUserMacroByName(entry.name)
		if localIdx then
			MS.SelectMacro(localIdx)
			NotifyUser("共有マクロ『" .. entry.name .. "』（このキャラに所持済）を表示中です。『↻ 反映』で最新内容へ更新できます。", false)
		else
			NotifyUser("共有マクロ『" .. entry.name .. "』を選択中 — 行右端の『▼ 取込』またはアイコンドラッグですぐ使えます。", false)
			MS.RefreshUI()
		end
		return
	end
	local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rowSlot]
	if mIdx then MS.SelectMacro(mIdx) end
end

function MS.OnLeftRowRClick(rowSlot)
	if MS.ListFilter == "shared" then
		local entry = MS._ListRowSharedEntry and MS._ListRowSharedEntry[rowSlot]
		if entry then
			MS.SelectedSharedName = entry.name
			MS.RefreshUI()
			MS.OpenSharedRowContextMenu(entry)
		end
		return
	end
	local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rowSlot]
	if mIdx then
		MS.SelectMacro(mIdx)
		MS.OpenMacroListContextMenu(mIdx)
	end
end

function MS.OnLeftRowHover(rowSlot, anchorWin)
	if MS.ListFilter == "shared" then
		local entry = MS._ListRowSharedEntry and MS._ListRowSharedEntry[rowSlot]
		if entry then
			MS.ShowSharedMacroHoverTooltip(anchorWin, entry)
		end
		return
	end
	local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rowSlot]
	if mIdx then MS.ShowMacroHoverTooltip(anchorWin, mIdx) end
end

function MS.OnLeftRowActionBtnClick(rowSlot)
	if MS.ListFilter == "shared" then
		local entry = MS._ListRowSharedEntry and MS._ListRowSharedEntry[rowSlot]
		if entry then
			MS.SelectedSharedName = entry.name
			local tIdx = MS.ApplySharedEntryToCharacter(entry, false)
			if tIdx then
				MS.SelectMacro(tIdx)
			end
		end
		return
	end
	local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rowSlot]
	if mIdx then
		MS.SelectMacro(mIdx)
		MS.StartKeybindRecord(mIdx)
	end
end

function MS.OnLeftRowActionBtnRClick(rowSlot)
	if MS.ListFilter == "shared" then
		local entry = MS._ListRowSharedEntry and MS._ListRowSharedEntry[rowSlot]
		if entry then
			MS.SelectedSharedName = entry.name
			MS.OpenSharedRowContextMenu(entry)
		end
		return
	end
	local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rowSlot]
	if mIdx then MS.ClearMacroKeybind(mIdx) end
end

function MS.RefreshUI()
	local win = MS.WindowName
	local UI  = Artemis.UI
	if not UI or not DoesWindowNameExist(win) or not WindowGetShowing(win) then
		return
	end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local barId = StaticMacroBarId()
	local now   = NowSec()

	MS.RefreshScaleButtons()
	MS.RefreshStatusStrip()

	local sharedList = MS.LoadSharedMacros(false)
	local audit      = MS.EnsureAuditData(false)
	local aCounts    = (audit and audit.counts) or {}
	local deadLegCnt = tonumber(aCounts.deadLegacy) or 0

	if DoesWindowNameExist(win .. "BtnAuditCleanup") then
		local auditBtnStyle = (MS.ActiveOverlay == "audit") and "primary" or ((deadLegCnt > 0) and "warning" or "default")
		local auditBtnText  = (deadLegCnt > 0) and string.format("不要マクロ整理 (%d)", deadLegCnt) or "不要マクロ整理"
		UI.SetButtonStyle(win .. "BtnAuditCleanup", auditBtnStyle, auditBtnText)
	end

	-- ============================================================
	-- 1. Refresh Unified Left Pane List ('all' | 'placed' | 'unreg' | 'shared')
	-- ============================================================
	local allUser = MS.GetUserMacroIndices()
	local searchLower = string.lower(MS.SearchText or "")
	local filtered = {}
	local filteredShared = {}
	local placedUserCnt = 0
	local unregUserCnt  = 0

	if MS.ListFilter ~= "shared" and MS.ListFilter ~= "placed" and MS.ListFilter ~= "unreg" then
		MS.ListFilter = "all"
	end

	for i = 1, #allUser do
		local mIdx  = allUser[i]
		local aItem = audit and audit.byIndex and audit.byIndex[mIdx]
		local isPl  = (aItem and aItem.placedCount > 0) == true
		if isPl then
			placedUserCnt = placedUserCnt + 1
		else
			unregUserCnt = unregUserCnt + 1
		end
		local matchFilter = true
		if MS.ListFilter == "placed" and not isPl then
			matchFilter = false
		elseif MS.ListFilter == "unreg" and isPl then
			matchFilter = false
		end
		if matchFilter and searchLower ~= "" then
			local nm = string.lower(WToUtf8(UserActionMacroGetName(barId, mIdx)))
			if not string.find(nm, searchLower, 1, true) then
				matchFilter = false
			end
		end
		if matchFilter then
			filtered[#filtered + 1] = mIdx
		end
	end
	for i = 1, #sharedList do
		local se = sharedList[i]
		if se and se.name and se.name ~= "" then
			if searchLower == "" or string.find(string.lower(se.name), searchLower, 1, true) then
				filteredShared[#filteredShared + 1] = se
			end
		end
	end

	MS._FilteredMacros = filtered
	MS._FilteredShared = filteredShared

	UI.SetButtonStyle(win .. "FilterBtn_all",    (MS.ListFilter == "all")    and "primary" or "default", string.format("全 (%d)", #allUser))
	UI.SetButtonStyle(win .. "FilterBtn_placed", (MS.ListFilter == "placed") and "primary" or "default", string.format("配置済 (%d)", placedUserCnt))
	UI.SetButtonStyle(win .. "FilterBtn_unreg",  (MS.ListFilter == "unreg")  and "primary" or "default", string.format("未登録 (%d)", unregUserCnt))
	UI.SetButtonStyle(win .. "FilterBtn_shared", (MS.ListFilter == "shared") and "primary" or "default", string.format("共有 (%d)", #sharedList))

	local selIdx = MS.GetValidSelectedMacroIndex()
	local isDelConfirm = false
	if MS.ListFilter == "shared" then
		if (not MS.SelectedSharedName or not MS.SharedByName[MS.SelectedSharedName]) and filteredShared[1] then
			MS.SelectedSharedName = filteredShared[1].name
		end
		isDelConfirm = (MS.SelectedSharedName ~= nil and MS.ConfirmSharedDelName == MS.SelectedSharedName)
	else
		isDelConfirm = (selIdx ~= nil and MS.ConfirmDeleteIdx == selIdx)
	end
	UI.SetButtonStyle(win .. "BtnDelMacro", isDelConfirm and "warning" or "danger", isDelConfirm and "削除実行" or "削除")

	local activeTotal = (MS.ListFilter == "shared") and #filteredShared or #filtered
	local maxListPage = math.max(1, math.ceil(activeTotal / MS.LIST_ROWS))
	if MS.ListPage > maxListPage then MS.ListPage = maxListPage end
	if MS.ListPage < 1 then MS.ListPage = 1 end

	UI.SetText(win .. "ListPageLbl", string.format("%d / %d 頁 (%d件)", MS.ListPage, maxListPage, activeTotal), theme.TextSecondary)
	MS._ListRowMacroIdx    = {}
	MS._ListRowSharedEntry = {}

	for r = 1, MS.LIST_ROWS do
		local lp   = win .. "LRow" .. tostring(r)
		local fPos = (MS.ListPage - 1) * MS.LIST_ROWS + r

		if MS.ListFilter == "shared" then
			local se = filteredShared[fPos]
			MS._ListRowSharedEntry[r] = se
			if not se then
				WindowSetShowing(lp .. "Card", false)
				WindowSetShowing(lp .. "RowBtn", false)
				WindowSetShowing(lp .. "IconBtn", false)
				WindowSetShowing(lp .. "Sprite", false)
				WindowSetShowing(lp .. "NameLbl", false)
				WindowSetShowing(lp .. "MetaLbl", false)
				WindowSetShowing(lp .. "KeyBtn", false)
			else
				WindowSetShowing(lp .. "Card", true)
				WindowSetShowing(lp .. "RowBtn", true)
				WindowSetShowing(lp .. "IconBtn", true)
				WindowSetShowing(lp .. "NameLbl", true)
				WindowSetShowing(lp .. "MetaLbl", true)
				WindowSetShowing(lp .. "KeyBtn", true)

				local isSel   = (MS.SelectedSharedName == se.name)
				local isLight = UI.IsLightTheme and UI.IsLightTheme()
				local lBg, lBdr
				if isSel then
					lBg  = isLight and { r = 219, g = 234, b = 254, a = 0.98 } or { r = 24, g = 52, b = 78, a = 0.96 }
					lBdr = isLight and { r = 2, g = 132, b = 199, a = 1.0 } or { r = 56, g = 189, b = 248, a = 1.0 }
				else
					lBg  = theme.CardBG or { r = 18, g = 23, b = 32, a = 0.92 }
					lBdr = theme.CardBorder or { r = 55, g = 68, b = 88, a = 0.85 }
				end
				if UI.Cards and UI.Cards[lp .. "Card"] then
					UI.Cards[lp .. "Card"].bg     = lBg
					UI.Cards[lp .. "Card"].border = lBdr
				end
				UI.ApplyStyle(lp .. "CardBG", lBg)
				UI.ApplyStyle(lp .. "CardBorder", lBdr)

				local sDoc = se.doc or MS.DeserializeDoc(se.docRaw or "")
				local sIcon = tonumber(sDoc and sDoc.customIconId) or 0
				if sIcon <= 0 then sIcon = tonumber(se.iconId) or 632 end
				MS.RenderHybridIcon(lp .. "IconBtn", lp .. "Sprite", 32, sIcon, sDoc and sDoc.customTileType, sDoc and sDoc.customTileHue)

				local mNameFit = (UI.FitTextToWidth and UI.FitTextToWidth(se.name, MS.FONT_MAIN, 1.0, 180, "..")) or Utf8Truncate(se.name, 14, "..")
				local selNameCol = isLight and { r = 15, g = 23, b = 42 } or { r = 255, g = 245, b = 190 }
				UI.SetText(lp .. "NameLbl", mNameFit, isSel and selNameCol or theme.TextPrimary)

				local actCnt, ifCnt = 0, 0
				if sDoc and sDoc.nodes then
					for k = 1, #sDoc.nodes do
						if sDoc.nodes[k].kind == "action" then actCnt = actCnt + 1
						elseif sDoc.nodes[k].kind == "if" then ifCnt = ifCnt + 1 end
					end
				end
				local hasLocal = (MS.FindLocalUserMacroByName(se.name) ~= nil)
				local metaStr  = string.format("%d手", actCnt)
				local metaCol  = theme.TextSecondary
				if ifCnt > 0 then
					metaStr = metaStr .. string.format(" | ★IF×%d", ifCnt)
					metaCol = isLight and { r = 2, g = 132, b = 199 } or { r = 96, g = 215, b = 255 }
				end
				metaStr = metaStr .. (hasLocal and " | ✓所持" or " | 未取込")
				local metaFit = (UI.FitTextToWidth and UI.FitTextToWidth(metaStr, MS.FONT_SUB, 1.0, 180, "..")) or Utf8Truncate(metaStr, 18, "..")
				UI.SetText(lp .. "MetaLbl", metaFit, metaCol)

				UI.SetButtonStyle(lp .. "KeyBtn", hasLocal and "default" or "success", hasLocal and "↻ 反映" or "▼ 取込")
				if UI.Buttons and UI.Buttons[lp .. "KeyBtn"] then
					UI.Buttons[lp .. "KeyBtn"].tooltip = hasLocal
						and "クリックでこのキャラの同名マクロへ最新内容を上書き反映します（ホットバー配置・キー維持）"
						or "クリックでこの共有マクロを現在のキャラクターへ追加します"
				end
			end
		else
			local mIdx = filtered[fPos]
			MS._ListRowMacroIdx[r] = mIdx

			if not mIdx then
				WindowSetShowing(lp .. "Card", false)
				WindowSetShowing(lp .. "RowBtn", false)
				WindowSetShowing(lp .. "IconBtn", false)
				WindowSetShowing(lp .. "Sprite", false)
				WindowSetShowing(lp .. "NameLbl", false)
				WindowSetShowing(lp .. "MetaLbl", false)
				WindowSetShowing(lp .. "KeyBtn", false)
			else
				WindowSetShowing(lp .. "Card", true)
				WindowSetShowing(lp .. "RowBtn", true)
				WindowSetShowing(lp .. "IconBtn", true)
				WindowSetShowing(lp .. "NameLbl", true)
				WindowSetShowing(lp .. "MetaLbl", true)
				WindowSetShowing(lp .. "KeyBtn", true)

				local isSel   = (mIdx == selIdx)
				local isLight = UI.IsLightTheme and UI.IsLightTheme()
				local lBg, lBdr
				if isSel then
					lBg  = isLight and { r = 219, g = 234, b = 254, a = 0.98 } or { r = 24, g = 52, b = 78, a = 0.96 }
					lBdr = isLight and { r = 2, g = 132, b = 199, a = 1.0 } or { r = 56, g = 189, b = 248, a = 1.0 }
				else
					lBg  = theme.CardBG or { r = 18, g = 23, b = 32, a = 0.92 }
					lBdr = theme.CardBorder or { r = 55, g = 68, b = 88, a = 0.85 }
				end
				if UI.Cards and UI.Cards[lp .. "Card"] then
					UI.Cards[lp .. "Card"].bg     = lBg
					UI.Cards[lp .. "Card"].border = lBdr
				end
				UI.ApplyStyle(lp .. "CardBG", lBg)
				UI.ApplyStyle(lp .. "CardBorder", lBdr)

				local doc    = MS.GetOrLoadDoc(mIdx)
				local iconId = MS.GetEffectiveMacroIconId(mIdx, doc)
				MS.RenderHybridIcon(lp .. "IconBtn", lp .. "Sprite", 32, iconId, doc and doc.customTileType, doc and doc.customTileHue)

				local mName    = WToUtf8(UserActionMacroGetName(barId, mIdx))
				local mNameFit = (UI.FitTextToWidth and UI.FitTextToWidth(mName, MS.FONT_MAIN, 1.0, 180, "..")) or Utf8Truncate(mName, 14, "..")
				local selNameCol = isLight and { r = 15, g = 23, b = 42 } or { r = 255, g = 245, b = 190 }
				UI.SetText(lp .. "NameLbl", mNameFit, isSel and selNameCol or theme.TextPrimary)

				-- Count action steps & IF depth
				local actCnt, ifCnt = 0, 0
				if doc and doc.nodes then
					for k = 1, #doc.nodes do
						if doc.nodes[k].kind == "action" then actCnt = actCnt + 1
						elseif doc.nodes[k].kind == "if" then ifCnt = ifCnt + 1 end
					end
				end
				local repOn = UserActionMacroGetRepeatEnabled and UserActionMacroGetRepeatEnabled(barId, mIdx)
				local aItem = audit and audit.byIndex and audit.byIndex[mIdx]
				local tagPrefix = ""
				local metaCol   = theme.TextSecondary
				if aItem then
					if aItem.category == "dead_script" or aItem.category == "legacy_auto" then
						tagPrefix = "[廃止] "
						metaCol   = isLight and { r = 185, g = 28, b = 28 } or { r = 248, g = 113, b = 113 }
					elseif aItem.placedCount > 0 then
						tagPrefix = string.format("[HB%d] ", aItem.placements[1].hotbarId)
						metaCol   = isLight and { r = 21, g = 128, b = 61 } or { r = 134, g = 239, b = 172 }
					elseif aItem.hasKeybind then
						tagPrefix = "[キー直結] "
						metaCol   = isLight and { r = 180, g = 83, b = 9 } or { r = 250, g = 204, b = 86 }
					else
						tagPrefix = "[未登録] "
					end
				end
				local metaStr = tagPrefix .. string.format("%d手", actCnt)
				if ifCnt > 0 then
					metaStr = metaStr .. string.format(" | ★IF×%d", ifCnt)
					if not aItem or (aItem.category ~= "dead_script" and aItem.category ~= "legacy_auto") then
						metaCol = isLight and { r = 2, g = 132, b = 199 } or { r = 96, g = 215, b = 255 }
					end
				end
				if repOn then
					local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
					local repDisp = math.max(MS.MIN_REPEAT_COUNT, math.min(MS.MAX_REPEAT_COUNT, math.floor(tonumber(doc and doc.repeatCount) or MS.MIN_REPEAT_COUNT)))
					metaStr = metaStr .. string.format(isEn and " | Repeat %d" or " | 繰り返し%d", repDisp)
				end
				local mNameTrim = string.gsub(mName, "^%s*(.-)%s*$", "%1")
				if MS.SharedByName and MS.SharedByName[mNameTrim] then
					metaStr = metaStr .. " | ★共有"
				end
				local metaFit = (UI.FitTextToWidth and UI.FitTextToWidth(metaStr, MS.FONT_SUB, 1.0, 180, "..")) or Utf8Truncate(metaStr, 18, "..")
				UI.SetText(lp .. "MetaLbl", metaFit, metaCol)

				local bndW = UserActionMacroGetBinding and UserActionMacroGetBinding(barId, mIdx) or L""
				if MS.RecordingMacroIdx == mIdx then
					UI.SetButtonStyle(lp .. "KeyBtn", "warning", "入力待ち..")
				elseif bndW ~= L"" then
					local bndFit = (UI.FitTextToWidth and UI.FitTextToWidth(WToUtf8(bndW), MS.FONT_SUB, 1.0, 82, "..")) or Utf8Truncate(WToUtf8(bndW), 10)
					UI.SetButtonStyle(lp .. "KeyBtn", "primary", bndFit)
				else
					UI.SetButtonStyle(lp .. "KeyBtn", "default", "キー設定")
				end
				if UI.Buttons and UI.Buttons[lp .. "KeyBtn"] then
					UI.Buttons[lp .. "KeyBtn"].tooltip = "左クリック: キーを割り当て\n右クリック: キー割り当てを解除"
				end
			end
		end
	end

	-- ============================================================
	-- 2. Refresh Selected Macro Header Card (Right Top)
	-- ============================================================
	local doc = selIdx and MS.GetOrLoadDoc(selIdx) or nil
	if selIdx and doc then
		local iconId = MS.GetEffectiveMacroIconId(selIdx, doc)
		MS.RenderHybridIcon(win .. "MacroFaceBtn", win .. "MacroFaceSprite", 36, iconId, doc.customTileType, doc.customTileHue)

		if not MS.HasEditFocus(win .. "NameEdit") then
			MS.SetEditText(win .. "NameEdit", UserActionMacroGetName(barId, selIdx) or L"")
		end

		local repOn = (UserActionMacroGetRepeatEnabled and UserActionMacroGetRepeatEnabled(barId, selIdx)) == true
		local repDisp = math.max(MS.MIN_REPEAT_COUNT, math.min(MS.MAX_REPEAT_COUNT, math.floor(tonumber(doc.repeatCount) or MS.MIN_REPEAT_COUNT)))
		UI.SetButtonStyle(win .. "BtnRepeatToggle", repOn and "success" or "default", repOn and "繰り返し:ON" or "繰り返し:OFF")
		UI.SetButtonStyle(win .. "BtnRepVal", repOn and "primary" or "default", string.format("%d回", repDisp))
		for _, rBtn in ipairs({ "BtnRepM1", "BtnRepVal", "BtnRepP1" }) do
			if DoesWindowNameExist(win .. rBtn) then
				WindowSetShowing(win .. rBtn, repOn)
			end
		end

		local bndW = UserActionMacroGetBinding and UserActionMacroGetBinding(barId, selIdx) or L""
		if MS.RecordingMacroIdx == selIdx then
			UI.SetButtonStyle(win .. "BtnHdrKeybind", "warning", "キー入力待ち..")
		elseif bndW ~= L"" then
			UI.SetButtonStyle(win .. "BtnHdrKeybind", "primary", "キー:" .. Utf8Truncate(WToUtf8(bndW), 10))
		else
			UI.SetButtonStyle(win .. "BtnHdrKeybind", "default", "キー: 未設定")
		end

		local selNameTrim = string.gsub(WToUtf8(UserActionMacroGetName(barId, selIdx)), "^%s*(.-)%s*$", "%1")
		local isSharedCur = (MS.SharedByName and selNameTrim ~= "" and MS.SharedByName[selNameTrim] ~= nil)
		UI.SetButtonStyle(win .. "BtnShareSaveCur", isSharedCur and "success" or "default", isSharedCur and "✓共有登録済" or "共有へ保存")

		local isClrConfirm = (MS.ConfirmClearIdx == selIdx)
		UI.SetButtonStyle(win .. "BtnClearSteps", isClrConfirm and "warning" or "danger", isClrConfirm and "消去実行" or "全消去")
	else
		MS.RenderHybridIcon(win .. "MacroFaceBtn", win .. "MacroFaceSprite", 36, 632, 0, 0)
		MS.SetEditText(win .. "NameEdit", L"")
		UI.SetButtonStyle(win .. "BtnRepeatToggle", "default", "繰り返し:OFF")
		UI.SetButtonStyle(win .. "BtnRepVal", "default", "2回")
		for _, rBtn in ipairs({ "BtnRepM1", "BtnRepVal", "BtnRepP1" }) do
			if DoesWindowNameExist(win .. rBtn) then
				WindowSetShowing(win .. rBtn, false)
			end
		end
		UI.SetButtonStyle(win .. "BtnHdrKeybind", "default", "キー: 未設定")
		UI.SetButtonStyle(win .. "BtnShareSaveCur", "default", "共有へ保存")
		UI.SetButtonStyle(win .. "BtnClearSteps", "danger", "全消去")
	end

	-- ============================================================
	-- 3. Toggle Mutually-Exclusive Right Pane Overlays vs Flowchart
	-- ============================================================
	local showFlow   = (MS.ActiveOverlay == nil)
	local showCond   = (MS.ActiveOverlay == "cond")
	local showIcon   = (MS.ActiveOverlay == "icon")
	local showPreset = (MS.ActiveOverlay == "item_preset")
	local showShared = (MS.ActiveOverlay == "shared")
	local showAudit  = (MS.ActiveOverlay == "audit")

	-- Hide/Show Overlays cleanly
	SetOverlayGroupShowing(win, "Cond_", {
		"Card", "Title", "BtnCommit", "BtnCancel",
		"Cat_target", "Cat_vitals", "Cat_state", "Cat_buff", "Cat_items",
		"PreviewCard", "PreviewLbl", "ElseToggleBtn",
		"ParamCard", "ParamTitleLbl", "StepM10", "StepM5", "StepM1", "StepVal", "StepP1", "StepP5", "StepP10",
		"OpToggleBtn", "HintLbl",
	}, showCond)
	for i = 1, MS.COND_OPT_BTNS do
		WindowSetShowing(win .. "Cond_OptBtn" .. tostring(i), false)
	end
	for q = 1, 6 do
		WindowSetShowing(win .. "Cond_Quick" .. tostring(q), false)
	end

	SetOverlayGroupShowing(win, "Icon_", {
		"Card", "Title", "BtnAuto", "BtnClose",
		"Tab_rec", "Tab_spells", "Tab_skills", "Tab_items", "Tab_actions", "Tab_all",
		"InfoLbl", "SbTrack", "SbUp", "SbDown", "SbThumb",
	}, showIcon)
	for i = 1, MS.ICON_CELLS do
		WindowSetShowing(win .. "Icon_Cell" .. tostring(i), false)
		WindowSetShowing(win .. "Icon_CellSp" .. tostring(i), false)
	end

	SetOverlayGroupShowing(win, "ItemP_", { "Card", "Title", "BtnClose", "NoteLbl" }, showPreset)
	for i = 1, #MS.ITEM_PRESETS do
		WindowSetShowing(win .. "ItemP_Btn" .. tostring(i), showPreset)
	end

	SetOverlayGroupShowing(win, "Shared_", {
		"Card", "Title", "BtnReload", "BtnClose",
		"BtnSaveSel", "BtnPushAll", "BtnPullAll",
		"InfoLbl", "BtnPrev", "PageLbl", "BtnNext",
	}, showShared)
	WindowSetShowing(win .. "Shared_EmptyLbl", false)
	for r = 1, MS.SHARED_ROWS do
		local sp = win .. "Shared_Row" .. tostring(r)
		for _, sfx in ipairs({ "Card", "IconBtn", "Sprite", "NameLbl", "MetaLbl", "PullBtn", "DelBtn" }) do
			WindowSetShowing(sp .. sfx, false)
		end
	end

	SetOverlayGroupShowing(win, "Audit_", {
		"Card", "Title", "BtnRescan", "BtnClose",
		"Cat_candidates", "Cat_dead_legacy", "Cat_unreg_only", "Cat_protected",
		"BtnSelDead", "BtnSelUnreg", "BtnSelClear", "SelCountLbl",
		"BtnPrev", "PageLbl", "BtnNext", "BtnBulkDelete",
	}, showAudit)
	WindowSetShowing(win .. "Audit_EmptyLbl", false)
	for r = 1, MS.AUDIT_ROWS do
		local ap = win .. "Audit_Row" .. tostring(r)
		for _, sfx in ipairs({ "Card", "ChkBtn", "IconBtn", "Sprite", "NameLbl", "BadgeLbl", "DetailLbl", "ShowBtn" }) do
			WindowSetShowing(ap .. sfx, false)
		end
	end

	WindowSetShowing(win .. "FlowCanvasCard", showFlow)
	WindowSetShowing(win .. "BtnCursorTail", showFlow)
	WindowSetShowing(win .. "BtnFlowPrev", showFlow)
	WindowSetShowing(win .. "FlowPageLbl", showFlow)
	WindowSetShowing(win .. "BtnFlowNext", showFlow)

	if not showFlow then
		WindowSetShowing(win .. "FlowEmptyLbl", false)
		for r = 1, MS.FLOW_ROWS do
			local fp = win .. "FRow" .. tostring(r)
			WindowSetShowing(fp .. "Rail1", false)
			WindowSetShowing(fp .. "Rail2", false)
			WindowSetShowing(fp .. "ArrowLbl", false)
			WindowSetShowing(fp .. "Card", false)
			WindowSetShowing(fp .. "IconBtn", false)
			WindowSetShowing(fp .. "Sprite", false)
			WindowSetShowing(fp .. "TitleLbl", false)
			WindowSetShowing(fp .. "Ctx1", false)
			WindowSetShowing(fp .. "Ctx2", false)
			WindowSetShowing(fp .. "Ctx3", false)
			WindowSetShowing(fp .. "UpBtn", false)
			WindowSetShowing(fp .. "DnBtn", false)
			WindowSetShowing(fp .. "DelBtn", false)
		end

		if showCond then
			MS.RefreshConditionOverlay(win)
		elseif showIcon then
			MS.RefreshIconPickerOverlay(win)
		elseif showShared then
			MS.RefreshSharedOverlay(win)
		elseif showAudit then
			MS.RefreshAuditOverlay(win)
		end
		return
	end

	-- ============================================================
	-- 4. Refresh Top-to-Bottom Flowchart Canvas Rows
	-- ============================================================
	local nodes = (doc and doc.nodes) or {}
	local layout, _ = MS.ComputeFlowLayout(doc)
	local rx      = MS.RIGHT_X
	local rw      = MS.RIGHT_W
	local fy      = MS.FLOW_Y
	local isLight = UI.IsLightTheme and UI.IsLightTheme()

	WindowSetShowing(win .. "FlowEmptyLbl", #nodes == 0)

	local maxFlowPage = math.max(1, math.ceil(#nodes / MS.FLOW_ROWS))
	if MS.FlowPage > maxFlowPage then MS.FlowPage = maxFlowPage end
	if MS.FlowPage < 1 then MS.FlowPage = 1 end

	UI.SetText(win .. "FlowPageLbl", string.format("%d / %d (%d行)", MS.FlowPage, maxFlowPage, #nodes), theme.TextSecondary)

	if #nodes == 0 then
		MS.InsertAfterIdx = 0
		UI.SetButtonStyle(win .. "BtnCursorTail", "default", "▼ 挿入位置: 末尾に追加")
	elseif MS.InsertAfterIdx == -1 then
		UI.SetButtonStyle(win .. "BtnCursorTail", "primary", "▼ 挿入位置: 先頭（1行目の前）に追加 [変更]")
	elseif MS.InsertAfterIdx > 0 and MS.InsertAfterIdx < #nodes then
		local curDepth = MS.GetDepthAfterNode(doc, MS.InsertAfterIdx)
		UI.SetButtonStyle(
			win .. "BtnCursorTail",
			"primary",
			string.format("▼ 挿入位置: %d行目の直後 (階層:%d段) [変更]", MS.InsertAfterIdx, curDepth)
		)
	else
		MS.InsertAfterIdx = 0
		UI.SetButtonStyle(win .. "BtnCursorTail", "default", "▼ 挿入位置: 末尾に追加（クリックで位置選択）")
	end

	-- Update toolbar button states (none highlighted by default unless its overlay is active)
	local insDepth = MS.GetDepthAfterNode(doc, MS.InsertAfterIdx)
	UI.SetButtonStyle(
		win .. "BtnAddIf",
		(MS.ActiveOverlay == "cond" and insDepth < MS.MAX_BRANCH_DEPTH) and "primary" or "default",
		(insDepth >= MS.MAX_BRANCH_DEPTH) and "IF上限(2段済)" or "＋ 条件分岐 (IF)"
	)
	UI.SetButtonStyle(
		win .. "BtnAddItemPreset",
		(MS.ActiveOverlay == "item_preset") and "primary" or "default",
		"＋ POT・包帯追加"
	)

	local function FitFlowTitle(rawStr, availPx)
		if UI.FitTextToWidth then
			return UI.FitTextToWidth(rawStr, MS.FONT_MAIN, 1.0, math.max(80, availPx - 4), "..")
		end
		return rawStr
	end

	local function SetFlowCardVisual(cardName, bgCol, bdrCol)
		if UI.Cards and UI.Cards[cardName] then
			UI.Cards[cardName].bg     = bgCol
			UI.Cards[cardName].border = bdrCol
		end
		UI.ApplyStyle(cardName .. "BG", bgCol)
		UI.ApplyStyle(cardName .. "Border", bdrCol)
	end

	local function SetBtnTip(btnName, tipStr)
		if UI.Buttons and UI.Buttons[btnName] then
			UI.Buttons[btnName].tooltip = tipStr
		end
	end

	MS._FlowRowNodeIdx = {}
	local liveTrace = MS.ComputeLiveEvalTrace(doc)
	local activeNodeMap = (liveTrace and liveTrace.activeNodes) or {}

	for r = 1, MS.FLOW_ROWS do
		local fp   = win .. "FRow" .. tostring(r)
		local rowY = fy + 6 + (r - 1) * 46
		local nIdx = (MS.FlowPage - 1) * MS.FLOW_ROWS + r
		local node = nodes[nIdx]
		local inf  = layout[nIdx]
		MS._FlowRowNodeIdx[r] = node and nIdx or nil

		if not node or not inf then
			WindowSetShowing(fp .. "Rail1", false)
			WindowSetShowing(fp .. "Rail2", false)
			WindowSetShowing(fp .. "ArrowLbl", false)
			WindowSetShowing(fp .. "Card", false)
			WindowSetShowing(fp .. "IconBtn", false)
			WindowSetShowing(fp .. "Sprite", false)
			WindowSetShowing(fp .. "TitleLbl", false)
			WindowSetShowing(fp .. "Ctx1", false)
			WindowSetShowing(fp .. "Ctx2", false)
			WindowSetShowing(fp .. "Ctx3", false)
			WindowSetShowing(fp .. "UpBtn", false)
			WindowSetShowing(fp .. "DnBtn", false)
			WindowSetShowing(fp .. "DelBtn", false)
		else
			local depth  = inf.depth or 0
			local indent = depth * 18
			local cardX  = rx + 8 + indent
			local cardW  = rw - 16 - indent

			-- Outer & Inner Vertical Branch Rails
			if depth >= 1 or inf.kind == "else" or inf.kind == "endif" then
				WindowSetShowing(fp .. "Rail1", true)
				local r1Col = (inf.outerSide == "no" or (inf.kind == "else" and depth == 0))
					and { r = 245, g = 158, b = 11, a = 0.90 }
					or { r = 52, g = 211, b = 153, a = 0.90 }
				UI.ApplyStyle(fp .. "Rail1BG", r1Col)
				UI.ApplyStyle(fp .. "Rail1Border", r1Col)
			else
				WindowSetShowing(fp .. "Rail1", false)
			end

			if depth >= 2 or ((inf.kind == "else" or inf.kind == "endif") and depth >= 1) then
				WindowSetShowing(fp .. "Rail2", true)
				local r2Col = (inf.innerSide == "no" or (inf.kind == "else" and depth == 1))
					and { r = 251, g = 191, b = 36, a = 0.90 }
					or { r = 56, g = 189, b = 248, a = 0.90 }
				UI.ApplyStyle(fp .. "Rail2BG", r2Col)
				UI.ApplyStyle(fp .. "Rail2Border", r2Col)
			else
				WindowSetShowing(fp .. "Rail2", false)
			end

			-- Connector Arrow to Next Step
			WindowSetShowing(fp .. "ArrowLbl", nIdx < #nodes)
			UI.Anchor(fp .. "ArrowLbl", "topleft", win, "topleft", cardX + 6, rowY + 36)

			-- Position & Size Card
			WindowSetShowing(fp .. "Card", true)
			WindowSetDimensions(fp .. "Card", cardW, 37)
			UI.Anchor(fp .. "Card", "topleft", win, "topleft", cardX, rowY)

			local isCursorHere   = (MS.InsertAfterIdx == nIdx)
			local isCursorBefore = (MS.InsertAfterIdx == -1 and nIdx == 1)
			local cursorBdrCol   = isCursorHere and { r = 250, g = 204, b = 21, a = 1.0 }
				or (isCursorBefore and { r = 56, g = 224, b = 255, a = 1.0 } or nil)

			if node.kind == "if" then
				local liveOk = MS.EvaluateCondition(node, doc, nIdx)
				SetFlowCardVisual(
					fp .. "Card",
					isLight and { r = 224, g = 242, b = 254, a = 0.96 } or { r = 16, g = 42, b = 68, a = 0.96 },
					cursorBdrCol or (liveOk and { r = 52, g = 211, b = 153, a = 0.98 } or { r = 251, g = 191, b = 36, a = 0.98 })
				)

				WindowSetShowing(fp .. "IconBtn", true)
				UI.Anchor(fp .. "IconBtn", "topleft", win, "topleft", cardX + 5, rowY + 3)
				MS.RenderHybridIcon(fp .. "IconBtn", fp .. "Sprite", 26, MS.COND_ICON_ID, 0, 0)
				SetBtnTip(fp .. "IconBtn", "クリックでこの条件分岐 (IF) の内容を編集します。")

				local lvTag    = (inf.ifLevel >= 2) and "[IF 2段]" or "[IF 1段]"
				local liveStr  = liveOk and "➔[今:THEN(成立)]" or (inf.elseIdx and "➔[今:ELSE(不成立)]" or "➔[今:NO(スキップ)]")
				local preHead  = isCursorBefore and "▲先頭挿入 | " or ""
				local titleStr = string.format("%s%s %s %s", preHead, lvTag, MS.FormatConditionSummary(node, false), liveStr)
				local availW   = math.max(120, (rx + 352) - (cardX + 40))

				WindowSetShowing(fp .. "TitleLbl", true)
				MS.ResizeLabel(fp .. "TitleLbl", availW, 22)
				UI.Anchor(fp .. "TitleLbl", "topleft", win, "topleft", cardX + 40, rowY + 9)
				local ifTxtCol = liveOk
					and (isLight and { r = 21, g = 128, b = 61 } or { r = 134, g = 239, b = 172 })
					or (inf.elseIdx
						and (isLight and { r = 180, g = 83, b = 9 } or { r = 253, g = 186, b = 116 })
						or (isLight and { r = 3, g = 105, b = 161 } or { r = 125, g = 211, b = 252 }))
				UI.SetText(fp .. "TitleLbl", FitFlowTitle(titleStr, availW), ifTxtCol)

				-- Ctx1: [条件変更], Ctx2: [+ELSE / -ELSE], Ctx3: [+中]
				WindowSetShowing(fp .. "Ctx1", true)
				MS.ResizeButton(fp .. "Ctx1", 78, 27)
				UI.Anchor(fp .. "Ctx1", "topleft", win, "topleft", rx + 356, rowY + 5)
				UI.SetButtonStyle(fp .. "Ctx1", "primary", "条件変更")
				SetBtnTip(fp .. "Ctx1", "この条件分岐 (IF) の判定条件を変更します。")

				WindowSetShowing(fp .. "Ctx2", true)
				MS.ResizeButton(fp .. "Ctx2", 64, 27)
				UI.Anchor(fp .. "Ctx2", "topleft", win, "topleft", rx + 438, rowY + 5)
				UI.SetButtonStyle(fp .. "Ctx2", inf.elseIdx and "warning" or "default", inf.elseIdx and "-ELSE" or "+ELSE")
				SetBtnTip(fp .. "Ctx2", "条件を満たさない時（ELSE / NOルート）の分岐を追加・解除します。")

				WindowSetShowing(fp .. "Ctx3", true)
				MS.ResizeButton(fp .. "Ctx3", 48, 27)
				UI.Anchor(fp .. "Ctx3", "topleft", win, "topleft", rx + 506, rowY + 5)
				UI.SetButtonStyle(fp .. "Ctx3", isCursorHere and "success" or "default", "+中")
				SetBtnTip(fp .. "Ctx3", "この IF ブロック内（YESルート）へ挿入位置をセットします。")

				WindowSetShowing(fp .. "UpBtn", true)
				WindowSetShowing(fp .. "DnBtn", true)
				WindowSetShowing(fp .. "DelBtn", true)

			elseif node.kind == "else" then
				local isElseActive = (activeNodeMap[nIdx] == true)
				SetFlowCardVisual(
					fp .. "Card",
					isLight
						and (isElseActive and { r = 254, g = 230, b = 138, a = 0.98 } or { r = 254, g = 243, b = 199, a = 0.88 })
						or (isElseActive and { r = 68, g = 42, b = 14, a = 0.98 } or { r = 42, g = 28, b = 14, a = 0.86 }),
					cursorBdrCol or (isElseActive and { r = 251, g = 191, b = 36, a = 1.0 } or { r = 180, g = 115, b = 24, a = 0.78 })
				)

				WindowSetShowing(fp .. "IconBtn", false)
				WindowSetShowing(fp .. "Sprite", false)

				local availW = math.max(160, (rx + 486) - (cardX + 12))
				WindowSetShowing(fp .. "TitleLbl", true)
				MS.ResizeLabel(fp .. "TitleLbl", availW, 22)
				UI.Anchor(fp .. "TitleLbl", "topleft", win, "topleft", cardX + 12, rowY + 9)
				local elseCol = isLight
					and (isElseActive and { r = 146, g = 64, b = 14 } or { r = 180, g = 83, b = 9 })
					or (isElseActive and { r = 253, g = 224, b = 71 } or { r = 253, g = 186, b = 116 })
				local elseTitle = isElseActive
					and "▶ [現在選択中: ELSE分岐] ↳ 上の条件を満たさない時 (NOルートを実行)"
					or "↳ ELSE （上の条件を満たさない時 / NOルート） [現在待機]"
				UI.SetText(fp .. "TitleLbl", FitFlowTitle(elseTitle, availW), elseCol)

				WindowSetShowing(fp .. "Ctx1", true)
				MS.ResizeButton(fp .. "Ctx1", 112, 27)
				UI.Anchor(fp .. "Ctx1", "topleft", win, "topleft", rx + 492, rowY + 5)
				UI.SetButtonStyle(fp .. "Ctx1", isCursorHere and "success" or "default", "+NO側へ追加")
				SetBtnTip(fp .. "Ctx1", "この ELSE ブロック内（NOルート）へ挿入位置をセットします。")

				WindowSetShowing(fp .. "Ctx2", false)
				WindowSetShowing(fp .. "Ctx3", false)
				WindowSetShowing(fp .. "UpBtn", false)
				WindowSetShowing(fp .. "DnBtn", false)
				WindowSetShowing(fp .. "DelBtn", true)

			elseif node.kind == "endif" then
				SetFlowCardVisual(
					fp .. "Card",
					isLight and { r = 241, g = 245, b = 249, a = 0.92 } or { r = 18, g = 25, b = 36, a = 0.88 },
					cursorBdrCol or { r = 64, g = 82, b = 108, a = 0.85 }
				)

				WindowSetShowing(fp .. "IconBtn", false)
				WindowSetShowing(fp .. "Sprite", false)

				local availW = math.max(160, (rx + 496) - (cardX + 12))
				WindowSetShowing(fp .. "TitleLbl", true)
				MS.ResizeLabel(fp .. "TitleLbl", availW, 22)
				UI.Anchor(fp .. "TitleLbl", "topleft", win, "topleft", cardX + 12, rowY + 9)
				local endLabel = (inf.ifLevel >= 2) and "└─ END IF (2段目の分岐終了)" or "└─ END IF (1段目の分岐終了)"
				local endCol   = isLight and { r = 71, g = 85, b = 105 } or { r = 148, g = 163, b = 184 }
				UI.SetText(fp .. "TitleLbl", FitFlowTitle(endLabel, availW), endCol)

				WindowSetShowing(fp .. "Ctx1", true)
				MS.ResizeButton(fp .. "Ctx1", 132, 27)
				UI.Anchor(fp .. "Ctx1", "topleft", win, "topleft", rx + 502, rowY + 5)
				UI.SetButtonStyle(fp .. "Ctx1", isCursorHere and "success" or "default", "+分岐の次へ追加")
				SetBtnTip(fp .. "Ctx1", "この分岐ブロックの直後へ挿入位置をセットします。")

				WindowSetShowing(fp .. "Ctx2", false)
				WindowSetShowing(fp .. "Ctx3", false)
				WindowSetShowing(fp .. "UpBtn", false)
				WindowSetShowing(fp .. "DnBtn", false)
				WindowSetShowing(fp .. "DelBtn", false)

			else
				-- Action Step Card
				local bTag = inf.branchTag
				local isNodeActive = (activeNodeMap[nIdx] == true)
				if bTag == "yes" then
					SetFlowCardVisual(
						fp .. "Card",
						isLight
							and (isNodeActive and { r = 209, g = 250, b = 229, a = 0.98 } or { r = 220, g = 252, b = 231, a = 0.85 })
							or (isNodeActive and { r = 16, g = 44, b = 34, a = 0.97 } or { r = 14, g = 28, b = 22, a = 0.84 }),
						cursorBdrCol or (isNodeActive and { r = 52, g = 211, b = 153, a = 0.98 } or { r = 45, g = 115, b = 82, a = 0.68 })
					)
				elseif bTag == "no" then
					SetFlowCardVisual(
						fp .. "Card",
						isLight
							and (isNodeActive and { r = 254, g = 230, b = 138, a = 0.98 } or { r = 254, g = 243, b = 199, a = 0.85 })
							or (isNodeActive and { r = 56, g = 36, b = 14, a = 0.97 } or { r = 34, g = 24, b = 14, a = 0.84 }),
						cursorBdrCol or (isNodeActive and { r = 251, g = 191, b = 36, a = 0.98 } or { r = 145, g = 92, b = 34, a = 0.68 })
					)
				else
					SetFlowCardVisual(
						fp .. "Card",
						theme.CardBG or { r = 20, g = 26, b = 36, a = 0.93 },
						cursorBdrCol or (theme.CardBorder or { r = 62, g = 76, b = 96, a = 0.88 })
					)
				end

				WindowSetShowing(fp .. "IconBtn", true)
				UI.Anchor(fp .. "IconBtn", "topleft", win, "topleft", cardX + 5, rowY + 3)
				local sIcon, sItemType, sItemHue = MS.ResolveStepVisuals(node)
				MS.RenderHybridIcon(fp .. "IconBtn", fp .. "Sprite", 26, sIcon, sItemType, sItemHue)
				SetBtnTip(fp .. "IconBtn", "クリックでこのステップの絵柄をマクロアイコンに設定します。")

				local prefix = string.format("%d. ", inf.actionNum or nIdx)
				if bTag == "yes" then prefix = (isNodeActive and "▶[THEN] " or "[THEN] ") .. prefix
				elseif bTag == "no" then prefix = (isNodeActive and "▶[ELSE] " or "[ELSE] ") .. prefix end
				if isCursorBefore then
					prefix = "▲先頭挿入 | " .. prefix
				end

				-- Context Controls based on Action Type
				if node.actType == SystemData.UserAction.TYPE_DELAY then
					local availW = math.max(110, (rx + 362) - (cardX + 40))
					WindowSetShowing(fp .. "TitleLbl", true)
					MS.ResizeLabel(fp .. "TitleLbl", availW, 22)
					UI.Anchor(fp .. "TitleLbl", "topleft", win, "topleft", cardX + 40, rowY + 9)
					local dlyCol = isLight and { r = 180, g = 83, b = 9 } or { r = 253, g = 224, b = 71 }
					UI.SetText(fp .. "TitleLbl", FitFlowTitle(prefix .. MS.DescribeActionNode(node), availW), dlyCol)

					WindowSetShowing(fp .. "Ctx1", true)
					MS.ResizeButton(fp .. "Ctx1", 56, 27)
					UI.Anchor(fp .. "Ctx1", "topleft", win, "topleft", rx + 368, rowY + 5)
					UI.SetButtonStyle(fp .. "Ctx1", "default", "-0.1s")
					SetBtnTip(fp .. "Ctx1", "待機時間を 0.1秒 短くします。")

					WindowSetShowing(fp .. "Ctx2", true)
					MS.ResizeButton(fp .. "Ctx2", 56, 27)
					UI.Anchor(fp .. "Ctx2", "topleft", win, "topleft", rx + 428, rowY + 5)
					UI.SetButtonStyle(fp .. "Ctx2", "default", "+0.1s")
					SetBtnTip(fp .. "Ctx2", "待機時間を 0.1秒 長くします。")

					WindowSetShowing(fp .. "Ctx3", true)
					MS.ResizeButton(fp .. "Ctx3", 66, 27)
					UI.Anchor(fp .. "Ctx3", "topleft", win, "topleft", rx + 488, rowY + 5)
					UI.SetButtonStyle(fp .. "Ctx3", "primary", string.format("%.1fs", tonumber(node.delay) or 0.5))
					SetBtnTip(fp .. "Ctx3", "クリックで待機時間（0.1〜60.0秒）を直接数値入力します。")

				elseif MS.CanNodeHaveTarget(node) then
					local availW = math.max(110, (rx + 340) - (cardX + 40))
					WindowSetShowing(fp .. "TitleLbl", true)
					MS.ResizeLabel(fp .. "TitleLbl", availW, 22)
					UI.Anchor(fp .. "TitleLbl", "topleft", win, "topleft", cardX + 40, rowY + 9)
					UI.SetText(fp .. "TitleLbl", FitFlowTitle(prefix .. MS.DescribeActionNode(node), availW), theme.TextPrimary)

					local tLbl = MS.GetTargetShortLabel(node.targetType)
					local tStyle = "default"
					if node.targetType == SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT then tStyle = "danger"
					elseif node.targetType == SystemData.Hotbar.TargetType.TARGETTYPE_SELF then tStyle = "success"
					elseif node.targetType == SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID then tStyle = "primary" end

					WindowSetShowing(fp .. "Ctx1", true)
					MS.ResizeButton(fp .. "Ctx1", 118, 27)
					UI.Anchor(fp .. "Ctx1", "topleft", win, "topleft", rx + 346, rowY + 5)
					UI.SetButtonStyle(fp .. "Ctx1", tStyle, "対象:" .. tLbl)
					SetBtnTip(fp .. "Ctx1", "クリックで対象（現在の敵 / 自分 / カーソル）を順送り切替します（右クリックで一覧選択）。")

					WindowSetShowing(fp .. "Ctx2", true)
					MS.ResizeButton(fp .. "Ctx2", 32, 27)
					UI.Anchor(fp .. "Ctx2", "topleft", win, "topleft", rx + 468, rowY + 5)
					UI.SetButtonStyle(fp .. "Ctx2", "default", "▼")
					SetBtnTip(fp .. "Ctx2", "対象（ターゲット種別・特定オブジェクト指定）の選択メニューを開きます。")

					WindowSetShowing(fp .. "Ctx3", true)
					MS.ResizeButton(fp .. "Ctx3", 50, 27)
					UI.Anchor(fp .. "Ctx3", "topleft", win, "topleft", rx + 504, rowY + 5)
					UI.SetButtonStyle(fp .. "Ctx3", "default", "★絵柄")
					SetBtnTip(fp .. "Ctx3", "このステップの絵柄をマクロアイコンに設定します。")

				else
					local hasEdit = (
						MS.IsTargetClickCatalogAction(node.actId)
						or (MS.IsSpeechActionType(node.actType) and not ((tonumber(node.actId) or 0) >= 5000 and string.find(node.speech or "", "^script ")))
						or node.actType == SystemData.UserAction.TYPE_EQUIP_ITEMS
						or node.actType == SystemData.UserAction.TYPE_UNEQUIP_ITEMS
						or node.actType == SystemData.UserAction.TYPE_ARM_DISARM
						or node.actType == SystemData.UserAction.TYPE_TARGET_BY_RESOURCE
						or node.actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID
						or (tonumber(node.actId) or 0) == 56
						or ((tonumber(node.actId) or 0) >= 4000 and (tonumber(node.actId) or 0) <= 4008)
						or (Artemis.SmartTarget and Artemis.SmartTarget.IsFilterableActionId and Artemis.SmartTarget.IsFilterableActionId(node.actId))
					)
					local titleLimitX = hasEdit and (rx + 412) or (rx + 498)
					local availW      = math.max(120, titleLimitX - (cardX + 40))
					WindowSetShowing(fp .. "TitleLbl", true)
					MS.ResizeLabel(fp .. "TitleLbl", availW, 22)
					UI.Anchor(fp .. "TitleLbl", "topleft", win, "topleft", cardX + 40, rowY + 9)
					UI.SetText(fp .. "TitleLbl", FitFlowTitle(prefix .. MS.DescribeActionNode(node), availW), theme.TextPrimary)

					if hasEdit then
						WindowSetShowing(fp .. "Ctx1", true)
						MS.ResizeButton(fp .. "Ctx1", 82, 27)
						UI.Anchor(fp .. "Ctx1", "topleft", win, "topleft", rx + 418, rowY + 5)
						UI.SetButtonStyle(fp .. "Ctx1", "default", "内容編集")
						SetBtnTip(fp .. "Ctx1", "発言テキスト・コマンド・装備条件などの内容を編集します。")
					else
						WindowSetShowing(fp .. "Ctx1", false)
					end
					WindowSetShowing(fp .. "Ctx2", false)

					WindowSetShowing(fp .. "Ctx3", true)
					MS.ResizeButton(fp .. "Ctx3", 50, 27)
					UI.Anchor(fp .. "Ctx3", "topleft", win, "topleft", rx + 504, rowY + 5)
					UI.SetButtonStyle(fp .. "Ctx3", "default", "★絵柄")
					SetBtnTip(fp .. "Ctx3", "このステップの絵柄をマクロアイコンに設定します。")
				end

				WindowSetShowing(fp .. "UpBtn", true)
				WindowSetShowing(fp .. "DnBtn", true)
				WindowSetShowing(fp .. "DelBtn", true)
			end
		end
	end
end

function MS.RefreshConditionOverlay(win)
	local UI      = Artemis.UI
	local d       = MS.CondDraft or MS.NewDefaultCondition()
	local p       = win .. "Cond_"
	local isLight = UI.IsLightTheme and UI.IsLightTheme()

	local cats = { "target", "vitals", "state", "buff", "items" }
	local catLabels = {
		target = "① タゲ・PT連携",
		vitals = "② 自分HP/MP",
		state  = "③ 毒・麻痺・状態",
		buff   = "④ バフ(18種)",
		items  = "⑤ 所持・装備",
	}
	for _, cid in ipairs(cats) do
		UI.SetButtonStyle(p .. "Cat_" .. cid, (MS.CondCat == cid) and "primary" or "default", catLabels[cid])
	end

	local selIdx  = MS.GetValidSelectedMacroIndex()
	local curDoc  = (selIdx and selIdx > 0) and MS.GetOrLoadDoc(selIdx) or nil
	local liveNow = MS.EvaluateCondition(d, curDoc, MS.EditingIfNodeIdx)
	local prevRaw = string.format("選択中: 【%s】 (現在:%s)", MS.FormatConditionSummary(d, false), liveNow and "YES" or "NO")
	local prevFit = (UI.FitTextToWidth and UI.FitTextToWidth(prevRaw, MS.FONT_MAIN, 1.0, 448, "..")) or prevRaw
	local prevCol = liveNow
		and (isLight and { r = 21, g = 128, b = 61 } or { r = 134, g = 239, b = 172 })
		or (isLight and { r = 3, g = 105, b = 161 } or { r = 125, g = 211, b = 252 })
	UI.SetText(p .. "PreviewLbl", prevFit, prevCol)
	UI.SetButtonStyle(p .. "ElseToggleBtn", d.withElse and "primary" or "default", d.withElse and "✓ ELSE分岐も作る" or "ELSE分岐なし")

	local opts = MS.GetConditionCatOptions(MS.CondCat)
	for i = 1, MS.COND_OPT_BTNS do
		local btn = p .. "OptBtn" .. tostring(i)
		local opt = opts[i]
		if not opt then
			WindowSetShowing(btn, false)
		else
			WindowSetShowing(btn, true)
			local isActive = false
			if opt.condType == "buff_state" then
				isActive = (d.condType == "buff_state" and d.buffKey == opt.buffKey)
			elseif opt.condType == "equip_slot" then
				isActive = (d.condType == "equip_slot" and tonumber(d.slot) == opt.slot and tonumber(d.op) == opt.op)
			elseif opt.op ~= nil and (opt.condType == "target_exists" or opt.condType == "target_poison" or opt.condType == "target_enemy" or string.find(opt.condType, "^party_") or string.find(opt.condType, "^self_p") or opt.condType == "self_mortal" or opt.condType == "self_warmode" or opt.condType == "self_mounted") then
				isActive = (d.condType == opt.condType and tonumber(d.op) == opt.op)
			else
				isActive = (d.condType == opt.condType)
			end
			UI.SetButtonStyle(btn, isActive and "success" or "default", opt.label)
		end
	end

	-- Configure Bottom Parameter Controls based on selected condition type
	local ct = d.condType
	local usesNumeric = (
		ct == "target_dist_le" or ct == "target_dist_ge"
		or ct == "target_hp_le" or ct == "target_hp_ge"
		or ct == "self_hp_le" or ct == "self_hp_ge"
		or ct == "self_mana_le" or ct == "self_mana_ge" or ct == "self_mana_raw_ge"
		or ct == "self_stam_le" or ct == "self_stam_ge"
		or ct == "item_count_ge" or ct == "item_count_le"
		or ct == "followers_le" or ct == "followers_ge"
		or ct == "pet_hp_le"
	)

	for _, sid in ipairs({ "StepM10", "StepM5", "StepM1", "StepVal", "StepP1", "StepP5", "StepP10" }) do
		WindowSetShowing(p .. sid, usesNumeric)
	end

	if ct == "target_dist_le" or ct == "target_dist_ge" then
		local _, tExists, curDist = MS.GetCurrentTargetInfo()
		local distNote = tExists and string.format("（現在のターゲット距離: %d マス）", tonumber(curDist) or 0) or "（現在ターゲット未選択）"
		local pTxt = "ターゲット距離の指定（マス / タイル数） " .. distNote
		UI.SetText(p .. "ParamTitleLbl", pTxt)
		if UI.FitTextToWidth and DoesWindowNameExist(p .. "ParamTitleLbl") then
			UI.FitTextToWidth(p .. "ParamTitleLbl", pTxt, 608, 0.72, 0.56)
		end
		UI.SetButtonStyle(p .. "StepVal", "primary", string.format("%d マス", tonumber(d.val) or 1))
		UI.SetButtonStyle(p .. "OpToggleBtn", "warning", (ct == "target_dist_le") and "≦ 以内 (切替)" or "≧ 以上 (切替)")
		local qLabels = { "1:隣接", "2:槍/近接", "5:中距離", "8:短射程", "10:魔法射程", "12:長射程" }
		for q = 1, 6 do
			WindowSetShowing(p .. "Quick" .. tostring(q), true)
			UI.SetButtonStyle(p .. "Quick" .. tostring(q), "default", qLabels[q])
		end
	elseif ct == "buff_state" then
		local pTxt = "バフ判定向きの切り替え（『バフが切れている時に再詠唱する』か『付与中に発動する』か）:"
		UI.SetText(p .. "ParamTitleLbl", pTxt)
		if UI.FitTextToWidth and DoesWindowNameExist(p .. "ParamTitleLbl") then
			UI.FitTextToWidth(p .. "ParamTitleLbl", pTxt, 608, 0.72, 0.56)
		end
		UI.SetButtonStyle(p .. "OpToggleBtn", (tonumber(d.op) == 0) and "primary" or "success", (tonumber(d.op) == 0) and "現在: 切れている時" or "現在: 付与中の時")
	elseif ct == "item_count_ge" or ct == "item_count_le" then
		local pTxt = string.format("対象アイテム: [%s] （カバンからここへドロップでも変更可）", SanitizeSingleLineUtf8(tostring(d.itemName or "")))
		UI.SetText(p .. "ParamTitleLbl", pTxt)
		if UI.FitTextToWidth and DoesWindowNameExist(p .. "ParamTitleLbl") then
			UI.FitTextToWidth(p .. "ParamTitleLbl", pTxt, 608, 0.72, 0.56)
		end
		UI.SetButtonStyle(p .. "StepVal", "primary", string.format("%d 個", tonumber(d.val) or 1))
		UI.SetButtonStyle(p .. "OpToggleBtn", "warning", (ct == "item_count_ge") and "≧ 個以上" or "≦ 個以下")
		local iLabels = { "解毒POT", "回復POT", "活力POT", "包帯", "魔法リンゴ", "矢(Arrow)" }
		for q = 1, 6 do
			WindowSetShowing(p .. "Quick" .. tostring(q), true)
			UI.SetButtonStyle(p .. "Quick" .. tostring(q), "default", iLabels[q])
		end
	elseif usesNumeric then
		local unit = (ct == "self_mana_raw_ge" or ct == "followers_le" or ct == "followers_ge") and "" or "%"
		local pTxt = "しきい値の指定（中央ボタンをクリックで直接数値入力も可能）:"
		UI.SetText(p .. "ParamTitleLbl", pTxt)
		if UI.FitTextToWidth and DoesWindowNameExist(p .. "ParamTitleLbl") then
			UI.FitTextToWidth(p .. "ParamTitleLbl", pTxt, 608, 0.72, 0.56)
		end
		UI.SetButtonStyle(p .. "StepVal", "primary", tostring(tonumber(d.val) or 50) .. unit)
		UI.SetButtonStyle(p .. "OpToggleBtn", "warning", "≦ / ≧ 反転")
		if unit == "%" then
			local pLabels = { "25%", "40%", "50%", "70%", "85%", "95%" }
			for q = 1, 6 do
				WindowSetShowing(p .. "Quick" .. tostring(q), true)
				UI.SetButtonStyle(p .. "Quick" .. tostring(q), "default", pLabels[q])
			end
		elseif ct == "self_mana_raw_ge" then
			local mLabels = { "MP 6", "MP 10", "MP 15", "MP 20", "MP 30", "MP 40" }
			for q = 1, 6 do
				WindowSetShowing(p .. "Quick" .. tostring(q), true)
				UI.SetButtonStyle(p .. "Quick" .. tostring(q), "default", mLabels[q])
			end
		end
	else
		local pTxt = "右のボタンで『ONの時 / OFFの時』を反転できます:"
		UI.SetText(p .. "ParamTitleLbl", pTxt)
		if UI.FitTextToWidth and DoesWindowNameExist(p .. "ParamTitleLbl") then
			UI.FitTextToWidth(p .. "ParamTitleLbl", pTxt, 608, 0.72, 0.56)
		end
		UI.SetButtonStyle(p .. "OpToggleBtn", "warning", "条件のON/OFF反転")
	end
end

function MS.RefreshIconPickerOverlay(win)
	local UI   = Artemis.UI
	local p    = win .. "Icon_"
	local tabs = {
		{ id = "rec",     label = "★推奨・使用中" },
		{ id = "spells",  label = "呪文アイコン" },
		{ id = "skills",  label = "特技・スキル" },
		{ id = "items",   label = "アイテム絵柄" },
		{ id = "actions", label = "行動・徳" },
		{ id = "all",     label = "全アイコン" },
	}
	for _, t in ipairs(tabs) do
		UI.SetButtonStyle(p .. "Tab_" .. t.id, (MS.IconCat == t.id) and "primary" or "default", t.label)
	end

	local list, totalRows, maxRow, trackInnerX, _, trackInnerW, _, thumbY, thumbH = MS.GetIconPickerScrollMetrics()
	local topRow = (tonumber(MS.IconScrollRow) or 0) + 1
	local botRow = math.min(totalRows, topRow + MS.ICON_VIS_ROWS - 1)

	local infoTxt
	if maxRow > 0 then
		infoTxt = string.format("▼ 全 %d 種 （%d〜%d行目を表示 / 全%d行 — マウスホイール・右スクロールバーで下へスクロール）", #list, topRow, botRow, totalRows)
	else
		infoTxt = string.format("▼ 全 %d 種 （全%d行 — クリックで即適用 / アイテムや呪文を直接ドロップも可）", #list, totalRows)
	end
	UI.SetText(p .. "InfoLbl", infoTxt)
	if UI.FitTextToWidth and DoesWindowNameExist(p .. "InfoLbl") then
		UI.FitTextToWidth(p .. "InfoLbl", infoTxt, MS.RIGHT_W - 24, 0.72, 0.56)
	end

	-- Update vertical scrollbar thumb & ▲/▼ button states
	if DoesWindowNameExist(p .. "SbThumb") then
		MS.ResizeButton(p .. "SbThumb", trackInnerW, thumbH)
		UI.Anchor(p .. "SbThumb", "topleft", win, "topleft", trackInnerX, thumbY)
		if maxRow > 0 then
			UI.SetButtonStyle(p .. "SbThumb", "primary", "=")
		else
			UI.SetButtonStyle(p .. "SbThumb", "default", "")
		end
	end
	if DoesWindowNameExist(p .. "SbUp") then
		UI.SetButtonStyle(p .. "SbUp", (MS.IconScrollRow > 0) and "primary" or "default", "▲")
	end
	if DoesWindowNameExist(p .. "SbDown") then
		UI.SetButtonStyle(p .. "SbDown", (MS.IconScrollRow < maxRow) and "primary" or "default", "▼")
	end

	MS._IconCellEntries = {}
	local baseOffset = (tonumber(MS.IconScrollRow) or 0) * MS.ICON_COLS
	for i = 1, MS.ICON_CELLS do
		local cellName = p .. "Cell" .. tostring(i)
		local spName   = p .. "CellSp" .. tostring(i)
		local entry    = list[baseOffset + i]
		MS._IconCellEntries[i] = entry

		if not entry then
			WindowSetShowing(cellName, false)
			WindowSetShowing(spName, false)
		else
			WindowSetShowing(cellName, true)
			MS.RenderHybridIcon(cellName, spName, 38, entry.iconId or 0, entry.tileType or 0, entry.tileHue or 0)
			if UI.Buttons and UI.Buttons[cellName] then
				UI.Buttons[cellName].tooltip = entry.name
					and ("絵柄: " .. entry.name)
					or string.format("アイコン ID: %d（クリックで適用）", tonumber(entry.iconId) or 0)
			end
		end
	end
end

function MS.RefreshSharedOverlay(win)
	win = win or MS.WindowName
	local UI    = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local p     = win .. "Shared_"
	local list  = MS.LoadSharedMacros(false)

	UI.SetButtonStyle(
		p .. "BtnPushAll",
		MS.ConfirmSharedPushAll and "warning" or "default",
		MS.ConfirmSharedPushAll and "▲ もう一度で一括登録実行" or "▲ 全マクロを共有へ一括登録"
	)

	local maxPage = math.max(1, math.ceil(#list / MS.SHARED_ROWS))
	if MS.SharedPage > maxPage then MS.SharedPage = maxPage end
	if MS.SharedPage < 1 then MS.SharedPage = 1 end

	UI.SetText(p .. "PageLbl", string.format("%d / %d (%d件)", MS.SharedPage, maxPage, #list), theme.TextSecondary)
	UI.SetButtonStyle(p .. "BtnPrev", (MS.SharedPage > 1) and "primary" or "default", "◀ 前へ")
	UI.SetButtonStyle(p .. "BtnNext", (MS.SharedPage < maxPage) and "primary" or "default", "次へ ▶")
	WindowSetShowing(p .. "EmptyLbl", #list == 0)

	-- Build O(1) lookup of current character's user macro names
	local localNames = {}
	local barId = StaticMacroBarId()
	local allUser = MS.GetUserMacroIndices()
	for i = 1, #allUser do
		local nm = string.gsub(WToUtf8(UserActionMacroGetName(barId, allUser[i])), "^%s*(.-)%s*$", "%1")
		if nm ~= "" then
			localNames[nm] = true
		end
	end

	local isLight = UI.IsLightTheme and UI.IsLightTheme()
	MS._SharedRowEntries = {}

	for r = 1, MS.SHARED_ROWS do
		local sp    = p .. "Row" .. tostring(r)
		local sIdx  = (MS.SharedPage - 1) * MS.SHARED_ROWS + r
		local entry = list[sIdx]
		MS._SharedRowEntries[r] = entry

		if not entry then
			WindowSetShowing(sp .. "Card", false)
			WindowSetShowing(sp .. "IconBtn", false)
			WindowSetShowing(sp .. "Sprite", false)
			WindowSetShowing(sp .. "NameLbl", false)
			WindowSetShowing(sp .. "MetaLbl", false)
			WindowSetShowing(sp .. "PullBtn", false)
			WindowSetShowing(sp .. "DelBtn", false)
		else
			WindowSetShowing(sp .. "Card", true)
			WindowSetShowing(sp .. "IconBtn", true)
			WindowSetShowing(sp .. "NameLbl", true)
			WindowSetShowing(sp .. "MetaLbl", true)
			WindowSetShowing(sp .. "PullBtn", true)
			WindowSetShowing(sp .. "DelBtn", true)

			local doc = entry.doc or MS.DeserializeDoc(entry.docRaw or "")
			local effIcon = tonumber(doc and doc.customIconId) or 0
			if effIcon <= 0 then
				effIcon = tonumber(entry.iconId) or 0
			end
			local effTile = tonumber(doc and doc.customTileType) or 0
			local effHue  = tonumber(doc and doc.customTileHue) or 0
			if effIcon <= 0 and effTile <= 0 and doc and doc.nodes then
				for k = 1, #doc.nodes do
					if doc.nodes[k].kind == "action" then
						local sIcon, sTile, sHue = MS.ResolveStepVisuals(doc.nodes[k])
						if sTile > 0 then
							effTile, effHue = sTile, sHue
							break
						elseif sIcon > 0 then
							effIcon = sIcon
							break
						end
					end
				end
			end
			if effIcon <= 0 and effTile <= 0 then
				effIcon = 632
			end
			MS.RenderHybridIcon(sp .. "IconBtn", sp .. "Sprite", 30, effIcon, effTile, effHue)

			local nmFit = (UI.FitTextToWidth and UI.FitTextToWidth(entry.name, MS.FONT_MAIN, 1.0, 344, ".."))
				or Utf8Truncate(entry.name, 26, "..")
			UI.SetText(sp .. "NameLbl", nmFit, theme.TextPrimary)

			local actCnt, ifCnt = 0, 0
			if doc and doc.nodes then
				for k = 1, #doc.nodes do
					if doc.nodes[k].kind == "action" then actCnt = actCnt + 1
					elseif doc.nodes[k].kind == "if" then ifCnt = ifCnt + 1 end
				end
			end
			local hasSameLocal = (localNames[entry.name] == true)
			local metaStr = string.format("%d手", actCnt)
			if ifCnt > 0 then
				metaStr = metaStr .. string.format(" | ★IF×%d", ifCnt)
			end
			if entry.repeatEnabled then
				local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
				local repDisp = math.max(MS.MIN_REPEAT_COUNT, math.min(MS.MAX_REPEAT_COUNT, math.floor(tonumber(doc and doc.repeatCount) or MS.MIN_REPEAT_COUNT)))
				metaStr = metaStr .. string.format(isEn and " | Repeat %dx" or " | 繰り返し%d回", repDisp)
			end
			if hasSameLocal then
				metaStr = metaStr .. " | ★同名あり"
			end
			local metaCol = (ifCnt > 0)
				and (isLight and { r = 2, g = 132, b = 199 } or { r = 96, g = 215, b = 255 })
				or theme.TextSecondary
			local metaFit = (UI.FitTextToWidth and UI.FitTextToWidth(metaStr, MS.FONT_SUB, 1.0, 344, ".."))
				or Utf8Truncate(metaStr, 30, "..")
			UI.SetText(sp .. "MetaLbl", metaFit, metaCol)

			if hasSameLocal then
				UI.SetButtonStyle(sp .. "PullBtn", "primary", "▼ 同名へ上書き")
			else
				UI.SetButtonStyle(sp .. "PullBtn", "success", "▼ キャラへ追加")
			end

			local isDelArm = (MS.ConfirmSharedDelName == entry.name)
			UI.SetButtonStyle(sp .. "DelBtn", isDelArm and "warning" or "danger", isDelArm and "削除実行" or "削除")
		end
	end
end

function MS.RefreshAuditOverlay(win)
	win = win or MS.WindowName
	local UI    = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local p     = win .. "Audit_"
	local isLight = UI.IsLightTheme and UI.IsLightTheme()
	local audit = MS.EnsureAuditData(false)
	local c     = (audit and audit.counts) or {}

	-- Update Category Tab labels & styles
	UI.SetButtonStyle(p .. "Cat_candidates",  (MS.AuditCategory == "candidates")  and "primary" or "default", string.format("整理候補 (%d)", tonumber(c.candidates) or 0))
	UI.SetButtonStyle(p .. "Cat_dead_legacy", (MS.AuditCategory == "dead_legacy") and "primary" or "default", string.format("廃止・旧自動 (%d)", tonumber(c.deadLegacy) or 0))
	UI.SetButtonStyle(p .. "Cat_unreg_only",  (MS.AuditCategory == "unreg_only")  and "primary" or "default", string.format("未登録のみ (%d)", tonumber(c.unregOnly) or 0))
	UI.SetButtonStyle(p .. "Cat_protected",   (MS.AuditCategory == "protected")   and "primary" or "default", string.format("配置済・保護 (%d)", tonumber(c.protected) or 0))

	local selCount = MS.CountAuditSelected()
	UI.SetText(p .. "SelCountLbl", string.format("選択: %d件", selCount), selCount > 0 and theme.TextAccent or theme.TextSecondary)
	UI.SetButtonStyle(p .. "BtnBulkDelete", (selCount > 0) and "danger" or "default", string.format("選択 %d 件を削除...", selCount))

	local list = MS.GetAuditFilteredItems(MS.AuditCategory)
	local maxP = math.max(1, math.ceil(#list / MS.AUDIT_ROWS))
	if MS.AuditPage > maxP then MS.AuditPage = maxP end
	if MS.AuditPage < 1 then MS.AuditPage = 1 end

	UI.SetText(p .. "PageLbl", string.format("%d / %d (%d件)", MS.AuditPage, maxP, #list), theme.TextSecondary)
	WindowSetShowing(p .. "EmptyLbl", #list == 0)

	MS._AuditRowItems = {}
	for r = 1, MS.AUDIT_ROWS do
		local ap  = p .. "Row" .. tostring(r)
		local idx = (MS.AuditPage - 1) * MS.AUDIT_ROWS + r
		local it  = list[idx]
		MS._AuditRowItems[r] = it

		if not it then
			for _, sfx in ipairs({ "Card", "ChkBtn", "IconBtn", "Sprite", "NameLbl", "BadgeLbl", "DetailLbl", "ShowBtn" }) do
				WindowSetShowing(ap .. sfx, false)
			end
		else
			for _, sfx in ipairs({ "Card", "ChkBtn", "IconBtn", "NameLbl", "BadgeLbl", "DetailLbl", "ShowBtn" }) do
				WindowSetShowing(ap .. sfx, true)
			end

			local isChecked = (not it.isActiveSys and it.macroId > 0 and MS.AuditSelectedIds[it.macroId] == true)
			local rBg, rBdr
			if isChecked then
				rBg  = isLight and { r = 254, g = 226, b = 226, a = 0.96 } or { r = 74, g = 28, b = 34, a = 0.94 }
				rBdr = isLight and { r = 220, g = 38, b = 38, a = 0.95 } or { r = 248, g = 113, b = 113, a = 0.95 }
			else
				rBg  = theme.CardBG or { r = 18, g = 23, b = 32, a = 0.92 }
				rBdr = theme.CardBorder or { r = 55, g = 68, b = 88, a = 0.85 }
			end
			if UI.Cards and UI.Cards[ap .. "Card"] then
				UI.Cards[ap .. "Card"].bg     = rBg
				UI.Cards[ap .. "Card"].border = rBdr
			end
			UI.ApplyStyle(ap .. "CardBG", rBg)
			UI.ApplyStyle(ap .. "CardBorder", rBdr)

			if it.isActiveSys then
				UI.SetButtonStyle(ap .. "ChkBtn", "default", "--")
			elseif isChecked then
				UI.SetButtonStyle(ap .. "ChkBtn", "danger", "[x]")
			else
				UI.SetButtonStyle(ap .. "ChkBtn", "default", "[ ]")
			end

			local doc    = MS.GetOrLoadDoc(it.macroIndex)
			local iconId = MS.GetEffectiveMacroIconId(it.macroIndex, doc)
			MS.RenderHybridIcon(ap .. "IconBtn", ap .. "Sprite", 30, iconId, doc and doc.customTileType, doc and doc.customTileHue)

			local nmRaw = string.format("%s (#%d)", it.name, it.macroId)
			local nmFit = (UI.FitTextToWidth and UI.FitTextToWidth(nmRaw, MS.FONT_MAIN, 1.0, 246, "..")) or Utf8Truncate(nmRaw, 22, "..")
			UI.SetText(ap .. "NameLbl", nmFit, theme.TextPrimary)

			local badgeStr, badgeCol, detailStr
			if it.category == "dead_script" then
				badgeStr  = "廃止・未定義関数"
				badgeCol  = isLight and { r = 185, g = 28, b = 28 } or { r = 248, g = 113, b = 113 }
				detailStr = string.format("未定義: %s()", tostring(it.deadSymbol or "?"))
				if it.placedCount > 0 then
					detailStr = detailStr .. " | " .. it.placementText
				elseif it.hasKeybind then
					detailStr = detailStr .. " | キー:" .. it.keybindText
				end
			elseif it.category == "legacy_auto" then
				badgeStr  = "旧自動生成（削除可）"
				badgeCol  = isLight and { r = 194, g = 65, b = 12 } or { r = 251, g = 146, b = 60 }
				detailStr = "旧バージョンの内部自動ランナー残骸"
				if it.placedCount > 0 then
					detailStr = detailStr .. " | " .. it.placementText
				end
			elseif it.category == "unregistered" then
				if it.hasKeybind then
					badgeStr  = "未登録（キー直結）"
					badgeCol  = isLight and { r = 180, g = 83, b = 9 } or { r = 250, g = 204, b = 86 }
					detailStr = "ホットバー未配置 | キー:" .. it.keybindText
				else
					badgeStr  = "ホットバー未登録"
					badgeCol  = theme.TextSecondary
					detailStr = string.format("ホットバー未配置・キーなし（%dステップ）", it.numSteps)
				end
			elseif it.category == "placed" then
				badgeStr  = "ホットバー配置済"
				badgeCol  = isLight and { r = 21, g = 128, b = 61 } or { r = 134, g = 239, b = 172 }
				detailStr = "配置先: " .. it.placementText
				if it.hasKeybind then
					detailStr = detailStr .. " | キー:" .. it.keybindText
				end
			else
				badgeStr  = "現行システム保護"
				badgeCol  = isLight and { r = 2, g = 132, b = 199 } or { r = 96, g = 215, b = 255 }
				detailStr = "現在稼働中の内部ランナー（自動保護・削除不可）"
			end

			UI.SetText(ap .. "BadgeLbl", badgeStr, badgeCol)
			local detFit = (UI.FitTextToWidth and UI.FitTextToWidth(detailStr, MS.FONT_SUB, 1.0, 458, "..")) or Utf8Truncate(detailStr, 44, "..")
			UI.SetText(ap .. "DetailLbl", detFit, theme.TextSecondary)

			UI.SetButtonStyle(ap .. "ShowBtn", it.isActiveSys and "default" or "primary", it.isActiveSys and "保護" or "表示")
		end
	end
end

----------------------------------------------------------------
-- 19. Public API & Priority Overrides of Default UI Macro Windows
----------------------------------------------------------------
function MS.ShowWindow()
	local win = MS.EnsureWindow()
	if not win then return end
	if DoesWindowNameExist("MacroWindow") and WindowGetShowing("MacroWindow") then
		WindowSetShowing("MacroWindow", false)
	end
	if DoesWindowNameExist("ActionEditMacro") and WindowGetShowing("ActionEditMacro") then
		WindowSetShowing("ActionEditMacro", false)
	end
	MS.InvalidateAuditCache()
	MS.GetValidSelectedMacroIndex()
	WindowSetShowing(win, true)
	MS.ApplyScale(true, true)
	MS.RefreshUI()
end

function MS.HideWindow()
	local win = MS.WindowName
	MS.ConfirmDeleteIdx = 0
	MS.ConfirmClearIdx  = 0
	MS.ConfirmSharedPushAll = false
	MS.ConfirmSharedDelName = nil
	MS.StopIconScrollbarDrag()
	if DoesWindowNameExist(win) and WindowGetShowing(win) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
		MS.CancelKeybindRecord()
		WindowSetShowing(win, false)
	end
end

function MS.ToggleWindow()
	local win = MS.WindowName
	if DoesWindowNameExist(win) and WindowGetShowing(win) then
		MS.HideWindow()
	else
		MS.ShowWindow()
	end
end

function MS.OpenMacroByIndex(macroIndex)
	MS.EnsureWindow()
	if macroIndex and macroIndex > 0 and not MS.IsInternalRunnerMacro(macroIndex) then
		MS.SelectedMacroIdx = macroIndex
		MS.SelectedMacroId  = tonumber(UserActionGetId(StaticMacroBarId(), macroIndex, 0)) or 0
	end
	MS.ShowWindow()
end

function MS.OpenMacroById(macroId)
	macroId = tonumber(macroId) or 0
	if macroId > 0 and MacroSystemGetMacroIndexById then
		local idx = MacroSystemGetMacroIndexById(macroId)
		if idx and idx > 0 then
			MS.OpenMacroByIndex(idx)
			return
		end
	end
	MS.ShowWindow()
end

function MS.OnExternalStepUpdated(hotbarId, itemIndex)
	if hotbarId ~= StaticMacroBarId() or not itemIndex or itemIndex <= 0 then return end
	if MS.IsInternalRunnerMacro(itemIndex) then return end
	local doc, macroId = MS.GetOrLoadDoc(itemIndex)
	if doc and not MS.HasConditionNodes(doc) then
		-- Re-read speech/params of steps 1..N from C++ after external configurator (e.g. SmartTarget / TargetMount) edited a slot
		local barId = StaticMacroBarId()
		local num   = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, itemIndex))) or 0
		if num < #doc.nodes then
			for s = #doc.nodes, num + 1, -1 do
				table.remove(doc.nodes, s)
			end
		end
		for s = 1, math.min(num, #doc.nodes) do
			if doc.nodes[s] and doc.nodes[s].kind == "action" then
				local fresh = MS.ReadNativeStep(itemIndex, s)
				doc.nodes[s].speech     = fresh.speech
				doc.nodes[s].targetType = fresh.targetType
				doc.nodes[s].targetId   = fresh.targetId
			end
		end
		local nameUtf8 = WToUtf8(UserActionMacroGetName(barId, itemIndex))
		MS.SaveDoc(macroId, nameUtf8, doc)
	end
	if DoesWindowNameExist(MS.WindowName) and WindowGetShowing(MS.WindowName) then
		MS.RefreshUI()
	end
end

-- Install load-time overrides BEFORE HotbarManager creates support windows:
-- Prevents Default UI's MacroPickerWindow from spawning 272 unused icon windows at boot!
if MacroPickerWindow then
	MacroPickerWindow.DrawMacroTable = function() end
end

function MS.InstallDefaultUIOverrides()
	if Actions then
		Actions.ToggleMacros       = function() MS.ToggleWindow() end
		Actions.ToggleMacrosWindow = function() MS.ToggleWindow() end
		if Actions.ToggleActions and not Actions.ToggleActionsWindow then
			Actions.ToggleActionsWindow = Actions.ToggleActions
		end
	end

	if ActionsWindow and ActionsWindow.ApplyArtemisActionEnhancements and not MS._HookedActionsEnhancements then
		MS._HookedActionsEnhancements = true
		local origApply = ActionsWindow.ApplyArtemisActionEnhancements
		ActionsWindow.ApplyArtemisActionEnhancements = function(...)
			origApply(...)
			MS.RegisterConditionActionInCatalog()
		end
	end

	if MacroWindow then
		MacroWindow.OnShown = function()
			if DoesWindowNameExist("MacroWindow") then
				WindowSetShowing("MacroWindow", false)
			end
			MS.ShowWindow()
		end
		MacroWindow.DisplayMacroList = function()
			if DoesWindowNameExist(MS.WindowName) and WindowGetShowing(MS.WindowName) then
				MS.RefreshUI()
			end
		end
	end

	if ActionEditWindow and not MS._OrigOpenEditWindow then
		MS._OrigOpenEditWindow = ActionEditWindow.OpenEditWindow
		ActionEditWindow.OpenEditWindow = function(actionType, anchorWindow, hotbarId, itemIndex, subIndex, actionId)
			if actionType == SystemData.UserAction.TYPE_MACRO then
				MS.OpenMacroByIndex(itemIndex)
				return
			end
			return MS._OrigOpenEditWindow(actionType, anchorWindow, hotbarId, itemIndex, subIndex, actionId)
		end
	end

	if MacroEditWindow then
		local origUpdateList = MacroEditWindow.UpdateMacroActionList
		MacroEditWindow.UpdateMacroActionList = function(editWindow, hotbarId, itemIndex)
			if editWindow == "ActionEditMacro" then
				MS.OnExternalStepUpdated(hotbarId, itemIndex)
				return
			end
			if origUpdateList then
				return origUpdateList(editWindow, hotbarId, itemIndex)
			end
		end
	end
end

function MS.RegisterConditionActionInCatalog()
	if not ActionsWindow or not ActionsWindow.ActionData then return end
	ActionsWindow.ActionData[MS.COND_ACTION_ID] = {
		type           = SystemData.UserAction.TYPE_SPEECH_USER_COMMAND,
		inActionWindow = true,
		iconId         = MS.COND_ICON_ID,
		nameString     = W("条件分岐 (IF) [最大2段]"),
		detailString   = W("【マクロ専用・条件分岐アイコン (仕様: 最大2段ネスト分岐)】\nマクロスタジオのフロー表へドラッグ＆ドロップすると、現在のターゲットとの距離・HP/MP・毒/麻痺・バフ有無・所持品数による IF / ELSE 分岐ブロックを挿入します。"),
		callback       = StringToWString("script ArtemisMacro.OnConditionActionTriggered()"),
		hide           = false,
		inMap          = true,
	}
	if ActionsWindow.Groups then
		local targetGroups = { 1, 2, 16 }
		for _, gIdx in ipairs(targetGroups) do
			local grp = ActionsWindow.Groups[gIdx]
			if grp and type(grp.index) == "table" then
				local exists = false
				for k = 1, #grp.index do
					if grp.index[k] == MS.COND_ACTION_ID then
						exists = true
						break
					end
				end
				if not exists then
					table.insert(grp.index, math.min(2, #grp.index + 1), MS.COND_ACTION_ID)
				end
			end
		end
	end
	if ActionsWindow.RebuildLookupCache then
		pcall(ActionsWindow.RebuildLookupCache)
	end
end

function MS.OnConditionActionTriggered()
	MS.ShowWindow()
	MS.OpenConditionBuilderForNew()
end

function MS.HealCorruptedMacroNames()
	if not MacroSystemGetNumMacros or not UserActionMacroGetName or not UserActionMacroSetName then
		return
	end
	if not wstring or not wstring.len or not wstring.byte or not wstring.sub then
		return
	end
	local barId = StaticMacroBarId()
	local num   = tonumber(MacroSystemGetNumMacros()) or 0
	for i = 1, num do
		local nw = UserActionMacroGetName(barId, i)
		if nw and type(nw) == "wstring" and (wstring.len(nw) or 0) >= 2 then
			local cp1 = wstring.byte(nw, 1)
			local cp2 = wstring.byte(nw, 2)
			-- Auto-heal names saved during WStringToString("マクロ N") + " (複製)" mojibake (U+07AF + U+B7B0..U+B7B9)
			if cp1 == 0x07AF and cp2 and cp2 >= 0xB7B0 and cp2 <= 0xB7B9 then
				local firstDigit = string.char(cp2 - 0xB7B0 + 48)
				local tailUtf8   = WToUtf8(wstring.sub(nw, 3))
				local healed     = "マクロ " .. firstDigit .. tailUtf8
				UserActionMacroSetName(barId, i, W(healed))
			end
		end
	end
end

function MS.HealTargetByObjectIdMacros()
	if not MacroSystemGetNumMacros then return end
	local num = tonumber(MacroSystemGetNumMacros()) or 0
	for i = 1, num do
		if not MS.IsInternalRunnerMacro(i) then
			local doc = MS.GetOrLoadDoc(i)
			if doc and doc.nodes then
				local hasTargetById = false
				for k = 1, #doc.nodes do
					local n = doc.nodes[k]
					if n and n.kind == "action" and n.actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID and (tonumber(n.targetId) or 0) > 0 then
						hasTargetById = true
						break
					end
				end
				if hasTargetById then
					MS.CompileMacroToNative(i, doc)
				end
			end
		end
	end
end

function MS.BuildPartyFocusSampleDoc()
	local UA     = (SystemData and SystemData.UserAction) or {}
	local cmdTyp = tonumber(UA.TYPE_SPEECH_USER_COMMAND) or 56
	local atkTyp = tonumber(UA.TYPE_ATTACK_CURRENT_TARGET) or 67
	return {
		ver            = 1,
		customTileType = 0,
		customTileHue  = 0,
		customIconId   = MS.PT_FOCUS_MACRO_ICON_ID,
		repeatCount    = 2,
		nodes          = {
			-- [IF 1段] 自分がPTメンバー(追従側)か？
			{ kind = "if", condType = "party_follower", val = 1, op = 1, buffKey = "consecrate", itemType = 0, itemHue = -1, itemName = "", slot = 4 },
				-- [YES: 追従メンバーの時] PT共有目標が視界内にいればアシスト照準、無ければ近い敵へフォールバック
				{ kind = "if", condType = "party_focus_exists", val = 1, op = 1, buffKey = "consecrate", itemType = 0, itemHue = -1, itemName = "", slot = 4 },
					{ kind = "action", actType = cmdTyp, actId = 5779, iconId = 890077, targetType = 0, targetId = 0, delay = 0, speech = "script Actions.TargetPartyFocus()", itemType = 0, itemHue = 0 },
				{ kind = "else" },
					{ kind = "action", actType = cmdTyp, actId = 5202, iconId = 865008, targetType = 0, targetId = 0, delay = 0, speech = "script Actions.NearTarget()", itemType = 0, itemHue = 0 },
				{ kind = "endif" },
			{ kind = "else" },
				-- [ELSE: PTリーダー または ソロの時] 敵タゲ未選択(空/味方中)なら近い敵を掴み、PT目標コール送信！
				{ kind = "if", condType = "target_enemy", val = 1, op = 0, buffKey = "consecrate", itemType = 0, itemHue = -1, itemName = "", slot = 4 },
					{ kind = "action", actType = cmdTyp, actId = 5202, iconId = 865008, targetType = 0, targetId = 0, delay = 0, speech = "script Actions.NearTarget()", itemType = 0, itemHue = 0 },
				{ kind = "endif" },
				{ kind = "action", actType = cmdTyp, actId = 5778, iconId = 890076, targetType = 0, targetId = 0, delay = 0, speech = "script Actions.CallPartyTarget()", itemType = 0, itemHue = 0 },
			{ kind = "endif" },
			-- 最後に確定した現在のターゲットへ攻撃開始！
			{ kind = "action", actType = atkTyp, actId = 0, iconId = 773, targetType = 0, targetId = 0, delay = 0, speech = "", itemType = 0, itemHue = 0 },
		},
	}
end

function MS.BuildMountToggleSampleDoc()
	local UA          = (SystemData and SystemData.UserAction) or {}
	local dismountTyp = tonumber(UA.TYPE_DISMOUNT) or 26
	local followTyp   = tonumber(UA.TYPE_PET_COMMAND_FOLLOWME) or 74
	local cmdTyp      = tonumber(UA.TYPE_SPEECH_USER_COMMAND) or 61
	local useTgtTyp   = tonumber(UA.TYPE_USE_TARGETED_OBJECT) or 17
	local curTgt      = (SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType and SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT) or 2
	return {
		ver            = 1,
		customTileType = 0,
		customTileHue  = 0,
		customIconId   = MS.MOUNT_TOGGLE_MACRO_ICON_ID,
		repeatCount    = 2,
		nodes          = {
			-- [IF] 自分が騎乗中か？
			{ kind = "if", condType = "self_mounted", val = 1, op = 1, buffKey = "consecrate", itemType = 0, itemHue = -1, itemName = "", slot = 4 },
				-- [YES: 騎乗中] 下馬する
				{ kind = "action", actType = dismountTyp, actId = 0, iconId = 798, targetType = 0, targetId = 0, delay = 0, speech = "", itemType = 0, itemHue = 0 },
			{ kind = "else" },
				-- [NO: 徒歩中] ペットを呼び寄せて登録ペットへ騎乗（登録ターゲットは空き・未登録）
				{ kind = "action", actType = followTyp, actId = 0, iconId = 656, targetType = 0, targetId = 0, delay = 0, speech = "all follow me", itemType = 0, itemHue = 0 },
				{ kind = "action", actType = cmdTyp, actId = 5600, iconId = 870300, targetType = 0, targetId = 0, delay = 0, speech = "", itemType = 0, itemHue = 0 },
				{ kind = "action", actType = useTgtTyp, actId = 0, iconId = 646, targetType = curTgt, targetId = 0, delay = 0, speech = "", itemType = 0, itemHue = 0 },
			{ kind = "endif" },
		},
	}
end

function MS.EnsureMountToggleSampleInSharedStore(explicitUserRequest)
	if explicitUserRequest then
		if MS._SharedDeletedNames then
			MS._SharedDeletedNames[MS.MOUNT_TOGGLE_MACRO_NAME] = nil
		end
	else
		-- BUG-331: Seed starter Mount Toggle macro ONLY on uninitialized empty shared store
		-- and never auto-resurrect if explicitly deleted by the user.
		if MS._SharedStoreInitialized == true
			or (MS._SharedDeletedNames and MS._SharedDeletedNames[MS.MOUNT_TOGGLE_MACRO_NAME] == true) then
			return
		end
	end
	local list = MS.LoadSharedMacros(false)
	if type(list) ~= "table" then return end
	if not explicitUserRequest and #list > 0 then
		return
	end
	for i = 1, #list do
		if list[i] and list[i].name == MS.MOUNT_TOGGLE_MACRO_NAME then
			return
		end
	end
	local sampleDoc = MS.BuildMountToggleSampleDoc()
	local entry = {
		name          = MS.MOUNT_TOGGLE_MACRO_NAME,
		iconId        = MS.MOUNT_TOGGLE_MACRO_ICON_ID,
		repeatEnabled = false,
		updatedAt     = 0,
		docRaw        = MS.SerializeDoc(sampleDoc),
		doc           = sampleDoc,
	}
	list[#list + 1] = entry
	MS.SharedByName[MS.MOUNT_TOGGLE_MACRO_NAME] = entry
	pcall(MS.SaveSharedMacros)
end

function MS.EnsureStarterMountMacroOnCharacter()
	local existId, existIcon, existIdx = MS.FindLocalMacroIdByName(MS.MOUNT_TOGGLE_MACRO_NAME)
	if existId and existId > 0 then
		local effIcon = (existIcon and existIcon > 0) and existIcon or MS.MOUNT_TOGGLE_MACRO_ICON_ID
		return existId, effIcon, existIdx
	end
	local sampleDoc = MS.BuildMountToggleSampleDoc()
	local entry = {
		name          = MS.MOUNT_TOGGLE_MACRO_NAME,
		iconId        = MS.MOUNT_TOGGLE_MACRO_ICON_ID,
		repeatEnabled = false,
		docRaw        = MS.SerializeDoc(sampleDoc),
		doc           = sampleDoc,
	}
	local targetIdx = MS.ApplySharedEntryToCharacter(entry, true)
	if not targetIdx or targetIdx <= 0 then
		return 0, 0, nil
	end
	local barId = StaticMacroBarId()
	local rawMacroId = UserActionGetId and UserActionGetId(barId, targetIdx, 0)
	local rawIconId  = UserActionGetIconId and UserActionGetIconId(barId, targetIdx, 0)
	local macroId = tonumber(rawMacroId) or 0
	local iconId  = tonumber(rawIconId) or MS.MOUNT_TOGGLE_MACRO_ICON_ID
	if iconId <= 0 then
		iconId = MS.MOUNT_TOGGLE_MACRO_ICON_ID
	end
	return macroId, iconId, targetIdx
end

function MS.EnsurePartyFocusSampleInSharedStore(explicitUserRequest)
	-- BUG-331: PT Focus sample is no longer auto-seeded on startup; only created on explicit user request.
	if not explicitUserRequest then
		return
	end
	MS._SharedPtFocusDeleted = false
	if MS._SharedDeletedNames then
		MS._SharedDeletedNames[MS.PT_FOCUS_MACRO_NAME] = nil
	end
	if Interface and Interface.SaveBoolean then
		pcall(Interface.SaveBoolean, "Artemis_Deleted_SharedPTFocus", false)
	end
	local list = MS.LoadSharedMacros(false)
	if type(list) ~= "table" then return end
	for i = 1, #list do
		if list[i] and list[i].name == MS.PT_FOCUS_MACRO_NAME then
			return
		end
	end
	local sampleDoc = MS.BuildPartyFocusSampleDoc()
	local entry = {
		name          = MS.PT_FOCUS_MACRO_NAME,
		iconId        = MS.PT_FOCUS_MACRO_ICON_ID,
		repeatEnabled = false,
		updatedAt     = 0,
		docRaw        = MS.SerializeDoc(sampleDoc),
		doc           = sampleDoc,
	}
	list[#list + 1] = entry
	MS.SharedByName[MS.PT_FOCUS_MACRO_NAME] = entry
	pcall(MS.SaveSharedMacros)
end

function MS.EnsurePartyFocusSampleMacro()
	pcall(MS.EnsurePartyFocusSampleInSharedStore, true)
	MS.ShowWindow()
	MS.ActiveOverlay = nil
	MS.ListFilter    = "shared"
	MS.SearchText    = ""
	MS.SetEditText(MS.WindowName .. "SearchEdit", L"")
	MS.SelectedSharedName = MS.PT_FOCUS_MACRO_NAME
	local list = MS.LoadSharedMacros(false)
	for i = 1, #list do
		if list[i] and list[i].name == MS.PT_FOCUS_MACRO_NAME then
			MS.ListPage = math.max(1, math.ceil(i / MS.LIST_ROWS))
			break
		end
	end
	MS.RefreshUI()
	NotifyUser("左の『共有マクロ一覧』で『" .. MS.PT_FOCUS_MACRO_NAME .. "』を選択しました。『▼ 取込』またはアイコンドラッグですぐ使えます。", false)
end

function MS.BuildNinjaRangeSampleDoc()
	local UA     = (SystemData and SystemData.UserAction) or {}
	local cmdTyp = tonumber(UA.TYPE_SPEECH_USER_COMMAND) or 56
	return {
		ver            = 1,
		customTileType = 0,
		customTileHue  = 0,
		customIconId   = MS.NINJA_RANGE_MACRO_ICON_ID,
		repeatCount    = 2,
		nodes          = {
			-- [IF] ターゲットとの距離 <= 4 マス
			{ kind = "if", condType = "target_dist_le", val = 4, op = 1, buffKey = "consecrate", itemType = 0, itemHue = -1, itemName = "", slot = 4 },
				-- [YES: 1..4マス] 毒吹き矢を使用 (現在タゲ)
				{ kind = "action", actType = cmdTyp, actId = 5767, iconId = 890088, targetType = 0, targetId = 0, delay = 0, speech = "script HotbarSystem.UseFukiyaTarget(true)", itemType = 0, itemHue = 0 },
			{ kind = "else" },
				-- [NO: 5マス以上 または 未ターゲット] 毒手裏剣ベルトを使用 (現在タゲ / 未タゲ時は手動カーソル)
				{ kind = "action", actType = cmdTyp, actId = 5768, iconId = 890085, targetType = 0, targetId = 0, delay = 0, speech = "script HotbarSystem.UseNinjaBeltTarget(true)", itemType = 0, itemHue = 0 },
			{ kind = "endif" },
		},
	}
end

function MS.EnsureNinjaRangeSampleInSharedStore(forceReadd)
	if forceReadd then
		if MS._SharedDeletedNames then
			MS._SharedDeletedNames[MS.NINJA_RANGE_MACRO_NAME] = nil
		end
	else
		-- BUG-409: Seed for existing users too (do NOT block on _SharedStoreInitialized),
		-- while strictly respecting explicit user deletion via _SharedDeletedNames.
		if MS._SharedDeletedNames and MS._SharedDeletedNames[MS.NINJA_RANGE_MACRO_NAME] == true then
			return
		end
	end
	local list = MS.LoadSharedMacros(false)
	if type(list) ~= "table" then return end
	for i = 1, #list do
		if list[i] and list[i].name == MS.NINJA_RANGE_MACRO_NAME then
			return
		end
	end
	local sampleDoc = MS.BuildNinjaRangeSampleDoc()
	local entry = {
		name          = MS.NINJA_RANGE_MACRO_NAME,
		iconId        = MS.NINJA_RANGE_MACRO_ICON_ID,
		repeatEnabled = false,
		updatedAt     = 0,
		docRaw        = MS.SerializeDoc(sampleDoc),
		doc           = sampleDoc,
	}
	list[#list + 1] = entry
	MS.SharedByName[MS.NINJA_RANGE_MACRO_NAME] = entry
	pcall(MS.SaveSharedMacros)
end

-- [BUG-479 / BUG-489] Auto-recompile existing user macros containing Action 5769 (WWA) or 5766-5768 (Fukiya/Ninja Belt)
-- that were compiled as static 1:1 speech steps prior to dynamic native expansion.
function MS.HealDynamicNativeActionMacros()
	if not MacroSystemGetNumMacros or not UserActionMacroGetNumActions then return 0 end
	local barId = StaticMacroBarId()
	local num = tonumber(MacroSystemGetNumMacros()) or 0
	local healed = 0
	for i = 1, num do
		if not MS.IsInternalRunnerMacro(i) then
			local numActs = tonumber(UserActionMacroGetNumActions(barId, i)) or 0
			if numActs >= 1 then
				local step1Sp = ""
				if UserActionSpeechGetText then
					local ok1, raw1 = pcall(UserActionSpeechGetText, barId, i, 1)
					if ok1 and raw1 and raw1 ~= L"" then
						step1Sp = WToUtf8(raw1)
					end
				end
				if not string.find(step1Sp, "ArtemisMacro.Run(", 1, true) then
					local hasDynNative = false
					for s = 1, numActs do
						local sId = SafeActId(barId, i, s)
						if sId == 5769 or sId == 5766 or sId == 5767 or sId == 5768 then
							hasDynNative = true
							break
						end
						if UserActionSpeechGetText then
							local okS, rawS = pcall(UserActionSpeechGetText, barId, i, s)
							if okS and rawS and rawS ~= L"" then
								local spU = WToUtf8(rawS)
								if string.find(spU, "HotbarSystem.ArmWhirlwindAttack", 1, true)
									or string.find(spU, "HotbarSystem.UseNinjaByDistance", 1, true)
									or string.find(spU, "HotbarSystem.UseFukiyaTarget", 1, true)
									or string.find(spU, "HotbarSystem.UseNinjaBeltTarget", 1, true) then
									hasDynNative = true
									break
								end
							end
						end
					end
					if hasDynNative then
						local doc = MS.GetOrLoadDoc(i)
						if doc and MS.HasDynamicNativeActionNodes(doc) then
							pcall(MS.CompileMacroToNative, i, doc, false)
							healed = healed + 1
						end
					end
				end
			end
		end
	end
	if healed > 0 then
		if Login and type(Login.org_UserSettingsChanged) == "function" then
			pcall(Login.org_UserSettingsChanged)
		elseif type(UserSettingsChanged) == "function" then
			pcall(UserSettingsChanged)
		end
	end
	return healed
end

function MS.Initialize()
	MS.InstallDefaultUIOverrides()
	MS.RegisterConditionActionInCatalog()
	pcall(MS.HealCorruptedMacroNames)
	pcall(MS.LoadSharedMacros, true)
	pcall(MS.EnsureMountToggleSampleInSharedStore)
	pcall(MS.EnsureNinjaRangeSampleInSharedStore)
	pcall(MS.HealTargetByObjectIdMacros)
	pcall(MS.HealDynamicNativeActionMacros)

	if Artemis and Artemis.Theme and Artemis.Theme.ApplyAllLiveWindows and not MS._HookedTheme then
		MS._HookedTheme = true
		local origThemeApply = Artemis.Theme.ApplyAllLiveWindows
		Artemis.Theme.ApplyAllLiveWindows = function(...)
			origThemeApply(...)
			if DoesWindowNameExist(MS.WindowName) and WindowGetShowing(MS.WindowName) then
				MS.RefreshUI()
			end
		end
	end

	-- Lightweight O(1) header peek for saved custom TileArt & customIconId metadata on login
	-- (skips full step deserialization and native C++ step WindowData churn for vanilla macros!)
	MS.HeaderCache = {}
	local num = (MacroSystemGetNumMacros and tonumber(MacroSystemGetNumMacros())) or 0
	local barId = StaticMacroBarId()
	for i = 1, num do
		if not MS.IsInternalRunnerMacro(i) then
			local macroId = tonumber(UserActionGetId(barId, i, 0)) or 0
			if macroId > 0 then
				local hdr = MS.PeekSavedHeader(macroId, i)
				if hdr then
					local cid = tonumber(hdr.customIconId) or 0
					if cid > 0 then
						pcall(UserActionSetIconId, barId, i, 0, cid)
					end
					if ((tonumber(hdr.customTileType) or 0) > 0 or cid > 0) and HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot then
						HotbarSystem.UpdateMacroReferenceSlot(macroId)
					end
				end
			end
		end
	end
end

function MS.Shutdown()
	MS.OnGlobalMouseUp()
	MS.CancelKeybindRecord()
	if DoesWindowNameExist(MS.WindowName) and Artemis.UI and Artemis.UI.SaveWindowPos then
		Artemis.UI.SaveWindowPos(MS.WindowName)
	end
end
