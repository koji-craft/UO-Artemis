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
MS.CHUNK_LEN        = 84    -- Safe ASCII chunk size for UIVariables (< 120 char limit)
MS.COND_ICON_ID     = 890008 -- Icons/TestUI/testui_08_cond_macro.dds
MS.COND_ACTION_ID   = 5795   -- Macro-dedicated Condition (IF) Action icon in ActionsWindow

-- Cross-Account Shared Macro Library (All-Account Shared Store; Keybindings Excluded)
MS.SHARED_FILE          = "UserInterface/Artemis/artemis_shared_macros.dat"
MS.SHARED_FILE_FALLBACK = "logs/artemis_shared_macros.dat"
MS.SHARED_CHUNK_LEN     = 360
MS.SHARED_ROWS          = 7

-- State
MS.SelectedMacroIdx = 1
MS.SelectedMacroId  = 0
MS.ListPage         = 1
MS.ListFilter       = "all" -- "all" | "bound" | "cond"
MS.SearchText       = ""
MS.FlowPage         = 1
MS.InsertAfterIdx   = 0     -- 0 = append at end; >0 = insert right after node index

MS.ActiveOverlay    = nil   -- nil | "cond" | "icon" | "item_preset" | "shared"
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
	{ key = "consecrate",       label = "聖別 (Consecrate)",     ids = { 1082 },       icons = { 203, 1082 }, match = { "consecrate", "聖別" } },
	{ key = "divine_fury",      label = "神聖怒り (Divine Fury)", ids = { 1010 },       icons = { 205, 1010 }, match = { "divine fury", "神聖" } },
	{ key = "enemy_of_one",     label = "宿敵 (Enemy of One)",   ids = { 1011 },       icons = { 206, 1011 }, match = { "enemy of one", "宿敵" } },
	{ key = "curse_weapon",     label = "呪武器 (Curse Weapon)",  ids = { 1075 },       icons = { 104, 1075 }, match = { "curse weapon", "呪われた武器" } },
	{ key = "confidence",       label = "自信 (Confidence)",      ids = { 1092 },       icons = { 402, 1092 }, match = { "confidence", "自信" } },
	{ key = "evasion",          label = "回避 (Evasion)",         ids = { 1093 },       icons = { 403, 1093 }, match = { "evasion", "回避" } },
	{ key = "counter_attack",   label = "反撃 (Counter Attack)",  ids = { 1094 },       icons = { 404, 1094 }, match = { "counter attack", "反撃" } },
	{ key = "lightning_strike", label = "雷撃 (Lightning)",      ids = { 1095 },       icons = { 405, 1095 }, match = { "lightning strike", "ライトニング" } },
	{ key = "momentum_strike",  label = "連撃 (Momentum)",       ids = { 1096 },       icons = { 406, 1096 }, match = { "momentum strike", "モメンタム" } },
	{ key = "honorable_exec",   label = "名誉処刑 (Honorable)",   ids = { 1091 },       icons = { 401, 1091 }, match = { "honorable execution", "名誉の" } },
	{ key = "vamp_embrace",     label = "吸血鬼化 (Vampiric)",    ids = { 1028 },       icons = { 113, 1028 }, match = { "vampiric", "ヴァンプ" } },
	{ key = "wraith_form",      label = "レイス化 (Wraith)",      ids = { 1024 },       icons = { 117, 1024 }, match = { "wraith", "レイス" } },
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
			if BuffDebuff.BuffData[sid] and (not BuffDebuff.BuffWindowId or BuffDebuff.BuffWindowId[sid] == true) then
				return true
			end
		end
	end
	if nameList then
		for bid, bData in pairs(BuffDebuff.BuffData) do
			if bData and (not BuffDebuff.BuffWindowId or BuffDebuff.BuffWindowId[bid] == true) and bData.NameWStringVector then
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

function MS.EvaluateCondition(node)
	if not node then return false end
	local ct  = tostring(node.condType or "target_dist_le")
	local val = tonumber(node.val) or 1
	local op  = tonumber(node.op)
	if op == nil then op = 1 end

	local ps  = (WindowData and WindowData.PlayerStatus) or {}
	local pid = tonumber(ps.PlayerId) or 0

	-- 1. Current Target Conditions (including Target Distance!)
	if ct == "target_dist_le" or ct == "target_dist_ge" or ct == "target_exists" or ct == "target_hp_le" or ct == "target_hp_ge" or ct == "target_poison" then
		local tid, exists, dist = MS.GetCurrentTargetInfo()
		if ct == "target_exists" then
			return (op == 1) and exists or (not exists)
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
			if tid == pid then
				vState = tonumber(ps.VisualStateId) or 0
			elseif WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[tid] then
				vState = tonumber(WindowData.HealthBarColor[tid].VisualStateId) or 0
			end
			local isPois = (vState == 1)
			return (op == 1) and isPois or (not isPois)
		end
	end

	-- 2. Self Vitals
	if ct == "self_hp_le" or ct == "self_hp_ge" then
		local curH = tonumber(ps.CurrentHealth) or 0
		local maxH = math.max(1, tonumber(ps.MaxHealth) or 100)
		local pct  = (curH * 100.0) / maxH
		return (ct == "self_hp_le") and (pct <= val) or (pct >= val)
	elseif ct == "self_mana_le" or ct == "self_mana_ge" then
		local curM = tonumber(ps.CurrentMana) or 0
		local maxM = math.max(1, tonumber(ps.MaxMana) or 100)
		local pct  = (curM * 100.0) / maxM
		return (ct == "self_mana_le") and (pct <= val) or (pct >= val)
	elseif ct == "self_mana_raw_ge" then
		return (tonumber(ps.CurrentMana) or 0) >= val
	elseif ct == "self_stam_le" or ct == "self_stam_ge" then
		local curS = tonumber(ps.CurrentStamina) or 0
		local maxS = math.max(1, tonumber(ps.MaxStamina) or 100)
		local pct  = (curS * 100.0) / maxS
		return (ct == "self_stam_le") and (pct <= val) or (pct >= val)
	end

	-- 3. Self States & Modes
	if ct == "self_poison" then
		local vState = tonumber(ps.VisualStateId) or 0
		if vState == 0 and pid > 0 and WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[pid] then
			vState = tonumber(WindowData.HealthBarColor[pid].VisualStateId) or 0
		end
		local isPois = (vState == 1) or HasAnyBuffId({ 1038 }, { "poison", "毒" })
		return (op == 1) and isPois or (not isPois)
	elseif ct == "self_mortal" then
		local vState = tonumber(ps.VisualStateId) or 0
		if vState == 0 and pid > 0 and WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[pid] then
			vState = tonumber(WindowData.HealthBarColor[pid].VisualStateId) or 0
		end
		local isMortal = (vState == 2) or HasAnyBuffId({ 1027 }, { "mortal", "回復不可" })
		return (op == 1) and isMortal or (not isMortal)
	elseif ct == "self_paralyze" then
		local isPara = HasAnyBuffId({ 1037, 1107, 1108 }, { "paralyz", "webbing", "麻痺" })
		return (op == 1) and isPara or (not isPara)
	elseif ct == "self_warmode" then
		local inWar = (ps.InWarMode == true)
		return (op == 1) and inWar or (not inWar)
	elseif ct == "self_mounted" then
		local mounted = false
		if IsRiding and pcall(IsRiding) then
			local ok, r = pcall(IsRiding)
			if ok and r == true then mounted = true end
		end
		if not mounted and WindowData and (tonumber(WindowData.MountedObjId) or 0) > 0 then
			mounted = true
		end
		if not mounted and HasAnyBuffId({ 1078, 1088, 1124 }, { "riding", "flying", "animal form", "騎乗" }) then
			mounted = true
		end
		return (op == 1) and mounted or (not mounted)
	end

	-- 4. Buff Active / Missing
	if ct == "buff_state" then
		local active = MS.IsBuffActiveByKey(node.buffKey)
		return (op == 1) and active or (not active)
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
		return (op == 1) and hasEq or (not hasEq)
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
				doc.repeatCount    = math.max(2, math.min(99, tonumber(f[4]) or 2))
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
				local nameKey = "Artemis_Mac_Nm_" .. string.sub(EscapeToken(nameUtf8), 1, 36) .. "_1"
				chunk1 = DS.LoadString(nameKey, "")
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
		local nameKey = "Artemis_Mac_Nm_" .. string.sub(EscapeToken(macroNameUtf8), 1, 36)
		MS.DocsByName[macroNameUtf8] = doc
		SaveChunkedKey(nameKey, raw)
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
		local nameKey = "Artemis_Mac_Nm_" .. string.sub(EscapeToken(macroNameUtf8), 1, 36)
		SaveChunkedKey(nameKey, "")
	end
end

----------------------------------------------------------------
-- 6. Native C++ Macro Step Inspection & Compilation Bridge
----------------------------------------------------------------
function MS.IsInternalRunnerMacro(macroIndex)
	if MacroWindow and MacroWindow.IsInternalRunnerMacro and MacroWindow.IsInternalRunnerMacro(macroIndex) then
		return true
	end
	local barId = StaticMacroBarId()
	local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, macroIndex)
	if not nameW or nameW == L"" then return false end
	if nameW == L"AttackAll_Auto"
		or nameW == L"SpellCombo_Auto"
		or nameW == L"SpellCombo_Gate_Auto"
		or nameW == L"PotionCombo_Auto" then
		return true
	end
	return false
end

function MS.ReadNativeStep(macroIndex, subIndex)
	local barId   = StaticMacroBarId()
	local actType = UserActionGetType(barId, macroIndex, subIndex) or 0
	local actId   = UserActionGetId(barId, macroIndex, subIndex) or 0
	local iconId  = UserActionGetIconId(barId, macroIndex, subIndex) or 0
	local tgtType = 0
	local tgtId   = 0
	if UserActionHasTargetType and UserActionHasTargetType(barId, macroIndex, subIndex) then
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
		local usedByHb = (HotbarSystem and HotbarSystem.RegisteredObjects and next(HotbarSystem.RegisteredObjects) ~= nil)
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
		local nameKey = "Artemis_Mac_Nm_" .. string.sub(EscapeToken(nameUtf8), 1, 36)
		raw = LoadChunkedKey(nameKey)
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

function MS.WriteActionNodeToSlot(macroIndex, subIndex, node)
	local barId   = StaticMacroBarId()
	local actType = tonumber(node.actType) or 0
	local actId   = tonumber(node.actId) or 0
	local iconId  = tonumber(node.iconId) or 0
	if actType <= 0 then return false end

	local cActId = ComputeNativeMacroCActionId(actType, actId)
	-- True UOSA.exe C++ signature (5 args, appends to macro action vector):
	-- UserActionMacroAddNewAction(hotbarId, macroIndex, actionType, actionId, iconId)
	UserActionMacroAddNewAction(barId, macroIndex, actType, cActId, iconId)
	local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or subIndex
	if not actualSlot or actualSlot <= 0 then actualSlot = subIndex end

	if actType == SystemData.UserAction.TYPE_DELAY and UserActionDelaySetDelay then
		local d = math.max(0.1, math.min(60.0, tonumber(node.delay) or 0.5))
		UserActionDelaySetDelay(barId, macroIndex, actualSlot, d)
	end

	local speech = node.speech
	if speech and speech ~= "" and UserActionSpeechSetText then
		local safeW = W(speech)
		if Interface and Interface.SanitizeWStringForXml then
			safeW = Interface.SanitizeWStringForXml(safeW)
		end
		UserActionSpeechSetText(barId, macroIndex, actualSlot, safeW)
	elseif (actId >= 5000 or actId == 50 or actId == 53 or actId == 54) and ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[actId] and ActionsWindow.ActionData[actId].callback and UserActionSpeechSetText then
		UserActionSpeechSetText(barId, macroIndex, actualSlot, ActionsWindow.ActionData[actId].callback)
	end

	local tgtType = tonumber(node.targetType) or 0
	if tgtType > 0 and UserActionHasTargetType and UserActionHasTargetType(barId, macroIndex, actualSlot) then
		UserActionSetTargetType(barId, macroIndex, actualSlot, tgtType)
		if tgtType == SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID and (tonumber(node.targetId) or 0) > 0 and UserActionSetTargetId then
			UserActionSetTargetId(barId, macroIndex, actualSlot, tonumber(node.targetId))
		end
	end

	return true
end

-- Check if a macro contains C++ opaque actions (Equip/UnEquip/ArmDisarm/Resource/ObjectId) without conditions
local function HasNativeOpaqueStep(doc)
	if not doc or not doc.nodes then return false end
	for i = 1, #doc.nodes do
		local n = doc.nodes[i]
		if n and n.kind == "action" then
			local t = n.actType
			if t == SystemData.UserAction.TYPE_EQUIP_ITEMS
				or t == SystemData.UserAction.TYPE_UNEQUIP_ITEMS
				or t == SystemData.UserAction.TYPE_ARM_DISARM
				or t == SystemData.UserAction.TYPE_TARGET_BY_RESOURCE
				or t == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID then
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

	-- Persist repeat count (2..99, lifting Default UI's 10-count slider cap!)
	local repCnt = math.max(2, math.min(99, math.floor(tonumber(doc.repeatCount) or 2)))
	doc.repeatCount = repCnt
	if UserActionMacroSetRepeatCount then
		pcall(UserActionMacroSetRepeatCount, barId, macroIndex, repCnt)
	end

	local isCond = MS.HasConditionNodes(doc)

	-- If non-conditional and caller explicitly just modified a single C++ opaque configurator, skip wiping opaque slots
	if not isCond and preserveOpaqueNative and HasNativeOpaqueStep(doc) then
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

	if isCond then
		-- Conditional Macro: Step 1 invokes ArtemisMacro.Run(macroId) synchronously (0.00ms)
		UserActionMacroAddNewAction(
			barId,
			macroIndex,
			SystemData.UserAction.TYPE_SPEECH_USER_COMMAND,
			0,
			MS.COND_ICON_ID
		)
		local cmdW = StringToWString(string.format("script ArtemisMacro.Run(%d)", macroId))
		UserActionSpeechSetText(barId, macroIndex, 1, cmdW)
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
-- Walks `doc.nodes` from `startNodeIdx` and emits winning actions to C++ macro slots starting at `startSubIdx`.
-- If an `IF` node is encountered AFTER a `TYPE_DELAY` step in the same pass, emits `script ArtemisMacro.Cont(...)`
-- so post-delay conditions evaluate fresh post-delay HP/distance/buffs!
function MS.EmitSegment(macroIndex, macroId, doc, startNodeIdx, startSubIdx)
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
						MS.COND_ICON_ID
					)
					local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or subIdx
					local contCmd = StringToWString(string.format("script ArtemisMacro.Cont(%d,%d,%d)", macroId, idx, actualSlot))
					UserActionSpeechSetText(barId, macroIndex, actualSlot, contCmd)
					return emitted + 1
				end

				local passed = MS.EvaluateCondition(node)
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
				if MS.WriteActionNodeToSlot(macroIndex, subIdx, node) then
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

	return emitted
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
function MS.ResolveItemName(objType, fallbackSpeech)
	objType = tonumber(objType) or 0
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
	if t == SystemData.UserAction.TYPE_USE_ITEM or t == SystemData.UserAction.TYPE_USE_OBJECTTYPE or t == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		return true
	end
	return false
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
		local aData = nil
		if ActionsWindow.ResolveActionData then
			aData = ActionsWindow.ResolveActionData(t, id, node.speech)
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
			if aData.nameTid and aData.nameTid ~= 0 and GetStringFromTid then
				title = WToUtf8(FormatProperly and FormatProperly(GetStringFromTid(aData.nameTid)) or GetStringFromTid(aData.nameTid))
			elseif aData.nameString and aData.nameString ~= L"" then
				title = WToUtf8(aData.nameString)
			end
			if MS.IsSpeechActionType(t)
				and (id < 5000 or not aData.callback or (aData.callback and WToUtf8(aData.callback) ~= (node.speech or "")))
				and not (id >= 5000 and string.find(node.speech or "", "^script "))
				and node.speech and node.speech ~= "" then
				local spShort = Utf8Truncate(node.speech, 22, "..")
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
				local nm = WToUtf8(GetStringFromTid(tid))
				if nm ~= "" then return nm end
			end
		end
		if SpellsInfo and SpellsInfo.SpellsData then
			for _, sInfo in pairs(SpellsInfo.SpellsData) do
				if sInfo and tonumber(sInfo.id) == id and sInfo.name and sInfo.name ~= "" then
					return tostring(sInfo.name)
				end
			end
		end
		return string.format("呪文 (ID:%d)", id)
	elseif t == SystemData.UserAction.TYPE_SKILL then
		if WindowData and WindowData.SkillsCSV and WindowData.SkillsCSV[id] and WindowData.SkillsCSV[id].NameTid then
			local nm = WToUtf8(GetStringFromTid(WindowData.SkillsCSV[id].NameTid))
			if nm ~= "" then return "スキル: " .. nm end
		end
		return string.format("スキル #%d", id)
	elseif t == SystemData.UserAction.TYPE_WEAPON_ABILITY then
		local label = (id == 1) and "プライマリ特技 (Primary)" or "セカンダリ特技 (Secondary)"
		return label
	elseif t == SystemData.UserAction.TYPE_RACIAL_ABILITY then
		if GetAbilityData and GetStringFromTid then
			local _, _, rTid = GetAbilityData(tonumber(node.iconId) or id)
			if rTid and rTid ~= 0 then
				local nm = WToUtf8(GetStringFromTid(rTid))
				if nm ~= "" then return nm end
			end
		end
		return string.format("種族特技 (ID:%d)", id)
	elseif t == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		if ItemProperties and ItemProperties.VirtueData and ItemProperties.VirtueData[id] and ItemProperties.VirtueData[id].nameTid then
			return "徳: " .. WToUtf8(GetStringFromTid(ItemProperties.VirtueData[id].nameTid))
		end
		return string.format("徳の発動 #%d", id)
	elseif t == SystemData.UserAction.TYPE_USE_OBJECTTYPE or t == SystemData.UserAction.TYPE_USE_ITEM then
		local oType = tonumber(node.itemType) or (t == SystemData.UserAction.TYPE_USE_OBJECTTYPE and id or 0)
		return "使用: " .. MS.ResolveItemName(oType)
	elseif node.speech and node.speech ~= "" then
		return "コマンド: " .. Utf8Truncate(node.speech, 24, "..")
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
	local repCnt     = (doc and tonumber(doc.repeatCount)) or (UserActionMacroGetRepeatCount and tonumber(UserActionMacroGetRepeatCount(barId, macroIndex))) or 2
	if (macroBindW and macroBindW ~= L"") or repOn then
		local metaParts = {}
		if macroBindW and macroBindW ~= L"" then
			metaParts[#metaParts + 1] = "マクロキー: " .. WToUtf8(macroBindW)
		end
		if repOn then
			metaParts[#metaParts + 1] = string.format("リピート: ON (%d回)", repCnt)
		end
		n = n + 1
		labelText[n]   = W(table.concat(metaParts, "  |  "))
		labelColors[n] = { r = 250, g = 204, b = 86 }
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
	AddUnique(cats.all, allSeen, { iconId = MS.COND_ICON_ID })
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
	local macroId = tonumber(UserActionGetId(barId, mIdx, 0)) or 0
	local mName   = WToUtf8(UserActionMacroGetName(barId, mIdx))
	if mName == "" then
		mName = "#" .. tostring(mIdx)
	end

	pcall(MS.DeleteSavedDoc, macroId, mName)
	MacroSystemDeleteMacroItem(mIdx)
	if HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot and macroId > 0 then
		pcall(HotbarSystem.UpdateMacroReferenceSlot, macroId)
	end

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
	NotifyUser("マクロ『" .. mName .. "』を削除しました。", false)
	return true
end

function MS.DeleteSelectedMacro()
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
	if newStr == "AttackAll_Auto" or newStr == "SpellCombo_Auto" or newStr == "SpellCombo_Gate_Auto" or newStr == "PotionCombo_Auto" then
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
function MS.ReadSharedStoreLines()
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return {}
	end
	local logName = "ArtemisSharedMacroReader"
	local function tryLoad(filePath)
		if not filePath or filePath == "" then return {} end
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

	local lines = tryLoad(MS.SHARED_FILE)
	if #lines > 0 then
		return lines
	end
	return tryLoad(MS.SHARED_FILE_FALLBACK)
end

function MS.WriteSharedStoreLines(lines)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	local function writeOne(suffix, filePath)
		if not filePath or filePath == "" then return end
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
	end

	writeOne("P", MS.SHARED_FILE)
	writeOne("F", MS.SHARED_FILE_FALLBACK)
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
		if rec and rec.name ~= "" and not seenNames[rec.name] then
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
	MS.RebuildSharedLookup()
	return MS.SharedMacros
end

function MS.SaveSharedMacros()
	local list = MS.LoadSharedMacros(false)
	local lines = { "AMS1|RESET" }
	local chunkLen = MS.SHARED_CHUNK_LEN or 360

	for idx = 1, #list do
		local e = list[idx]
		if e and e.name and e.name ~= "" then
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
				idx,
				EscapeToken(e.name),
				tonumber(e.iconId) or 0,
				e.repeatEnabled and "1" or "0",
				#chunks
			)
			for cIdx = 1, #chunks do
				lines[#lines + 1] = string.format(
					"AMS1|C|%d|%d|%s",
					idx,
					cIdx,
					EscapeToken(chunks[cIdx])
				)
			end
		end
	end

	MS.RebuildSharedLookup()
	return MS.WriteSharedStoreLines(lines)
end

function MS.BuildSharedEntryFromLocal(mIdx)
	if not mIdx or mIdx <= 0 or MS.IsInternalRunnerMacro(mIdx) then return nil end
	local barId = StaticMacroBarId()
	local nameUtf8 = string.gsub(WToUtf8(UserActionMacroGetName(barId, mIdx)), "^%s*(.-)%s*$", "%1")
	if nameUtf8 == "" then
		nameUtf8 = string.format("マクロ %d", mIdx)
	end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return nil end

	local iconId = MS.GetEffectiveMacroIconId(mIdx, doc)
	local repOn  = (UserActionMacroGetRepeatEnabled and UserActionMacroGetRepeatEnabled(barId, mIdx)) == true
	local docRaw = MS.SerializeDoc(doc)
	local docCopy = MS.DeserializeDoc(docRaw) or doc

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

function MS.PushAllLocalMacrosToShared()
	local allUser = MS.GetUserMacroIndices()
	if #allUser == 0 then
		NotifyUser("このキャラには共有登録できるマクロがありません。", true)
		return
	end
	if not MS.ConfirmSharedPushAll then
		MS.ConfirmSharedPushAll = true
		NotifyUser(string.format("もう一度押すと、このキャラの全 %d 件のマクロを全アカ共有へ一括登録します。", #allUser), true)
		MS.RefreshUI()
		return
	end

	MS.ConfirmSharedPushAll = false
	local list = MS.LoadSharedMacros(true)
	local addedCnt, updatedCnt = 0, 0

	for _, mIdx in ipairs(allUser) do
		local entry = MS.BuildSharedEntryFromLocal(mIdx)
		if entry then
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

	MS.SaveSharedMacros()
	NotifyUser(string.format("全アカ共有へ一括登録完了（新規 %d件 / 更新 %d件）。別アカでも即取込できます！", addedCnt, updatedCnt), false)
	MS.RefreshUI()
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

	local newDoc = MS.DeserializeDoc(entry.docRaw or "") or {
		ver            = 1,
		customTileType = 0,
		customTileHue  = 0,
		customIconId   = 0,
		repeatCount    = 2,
		nodes          = {},
	}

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

function MS.PullAllSharedMacrosToCharacter()
	local list = MS.LoadSharedMacros(true)
	if #list == 0 then
		NotifyUser("全アカ共有ライブラリに保存されたマクロがまだありません。", true)
		return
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
	NotifyUser(
		string.format("全アカ共有から %d 件を取込完了！（新規追加 %d件 / 同名更新 %d件）", addedCnt + updatedCnt, addedCnt, updatedCnt),
		false
	)
	MS.RefreshUI()
end

function MS.DeleteSharedMacroBySlot(rowSlot)
	local list = MS.LoadSharedMacros(false)
	local sIdx = ((tonumber(MS.SharedPage) or 1) - 1) * MS.SHARED_ROWS + (tonumber(rowSlot) or 0)
	local entry = list[sIdx]
	if not entry then return end

	if MS.ConfirmSharedDelName ~= entry.name then
		MS.ConfirmSharedDelName = entry.name
		NotifyUser("もう一度『削除実行』を押すと、共有ライブラリから『" .. entry.name .. "』を削除します（各キャラ作成済みのマクロは消えません）。", true)
		MS.RefreshUI()
		return
	end

	local removedName = entry.name
	MS.ConfirmSharedDelName = nil
	table.remove(list, sIdx)
	MS.SaveSharedMacros()
	local maxP = math.max(1, math.ceil(#list / MS.SHARED_ROWS))
	if MS.SharedPage > maxP then MS.SharedPage = maxP end
	NotifyUser("共有ライブラリから『" .. removedName .. "』を削除しました。", false)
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

local function TriggerPostInsertConfigurator(barId, mIdx, doc, insPos, step, isOpaque)
	local actId = tonumber(step.actId) or 0
	if not MS.HasConditionNodes(doc) then
		if actId == 5207 and Actions and Actions.TargetType then
			Actions.ActionEditRequest = { ActionId = actId, HotbarId = barId, ItemIndex = mIdx, SubIndex = insPos }
			Actions.TargetType()
			return
		elseif actId >= 5500 and actId < 5600 and Actions and Actions.TargetPetball then
			Actions.ActionEditRequest = { ActionId = actId, HotbarId = barId, ItemIndex = mIdx, SubIndex = insPos }
			Actions.TargetPetball()
			return
		elseif ((actId >= 5600 and actId < 5700) or (actId >= 5800 and actId < 5900) or actId == 5156 or actId == 5736) and Actions and Actions.TargetMount then
			Actions.ActionEditRequest = { ActionId = actId, HotbarId = barId, ItemIndex = mIdx, SubIndex = insPos }
			Actions.TargetMount()
			return
		elseif isOpaque and MS._OrigOpenEditWindow then
			pcall(MS._OrigOpenEditWindow, step.actType, MS.WindowName, barId, mIdx, insPos, actId)
			return
		elseif Artemis.SmartTarget and Artemis.SmartTarget.OnMacroActionDropped then
			pcall(Artemis.SmartTarget.OnMacroActionDropped, barId, mIdx, insPos, actId)
		end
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
		or step.actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID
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
		or step.actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID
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
	if string.find(ct, "^target_") then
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

	-- If this is a SmartTarget filterable action on a non-conditional macro, open SmartTargetWindow!
	local barId = StaticMacroBarId()
	if not MS.HasConditionNodes(doc) and Artemis.SmartTarget and Artemis.SmartTarget.IsFilterableActionId and Artemis.SmartTarget.IsFilterableActionId(node.actId) then
		if Artemis.SmartTarget.OpenConfigForSlot then
			Artemis.SmartTarget.OpenConfigForSlot(barId, mIdx, nodeIdx, node.actId)
			return
		end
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
		MS.Run(macroId)
		local barId = StaticMacroBarId()
		local nGen = math.max(0, ((UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 1) - 1)
		NotifyUser(string.format("条件分岐を現在ステータスで評価完了 → %d ステップが選択されました（ホットバーまたは登録キーで発動）。", nGen), false)
	else
		NotifyUser("標準マクロとしてコンパイル済みです（ホットバーまたは登録キーでそのまま発動します）。", false)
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

function MS.RefreshScaleButtons(liveUserScale)
	local win = MS.WindowName
	local UI  = Artemis.UI
	if not UI or not DoesWindowNameExist(win) then return end
	local curS   = tonumber(liveUserScale) or MS.GetWindowScale()
	local curPct = math.floor(curS * 100 + 0.5)
	UI.SetText(win .. "ScaleLbl", string.format("倍率:%d%%", curPct))
	for i, sc in ipairs(MS.SCALE_CHOICES) do
		local p = math.floor(sc * 100 + 0.5)
		UI.SetButtonStyle(win .. "BtnScale" .. tostring(i), (math.abs(curPct - p) <= 2) and "primary" or "default", tostring(p) .. "%")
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
			local maxLP = math.max(1, math.ceil(#(MS._FilteredMacros or {}) / MS.LIST_ROWS))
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
	-- Top Header Bar (Title + Scale Presets + Shared Lib + Actions + Close)
	-- ============================================================
	UI.CreateLabel(win, win .. "Title", {
		text      = "◆ マクロスタジオ — 2段IF分岐・全アカ共有",
		x         = 14,
		y         = 8,
		width     = 364,
		height    = 22,
		font      = MS.FONT_TITLE,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateLabel(win, win .. "ScaleLbl", {
		text      = "倍率:100%",
		x         = 380,
		y         = 10,
		width     = 66,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		align     = "right",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	for idx, scChoice in ipairs(MS.SCALE_CHOICES) do
		local scCopy = scChoice
		local pctStr = string.format("%d%%", math.floor(scChoice * 100 + 0.5))
		UI.CreateButton(win, win .. "BtnScale" .. tostring(idx), {
			text      = pctStr,
			x         = 450 + (idx - 1) * 48,
			y         = 6,
			width     = 45,
			height    = 25,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			tooltip   = string.format("マクロスタジオの表示サイズを %s に切り替えます（右下の『◢』ドラッグで 55%%〜125%% の自由拡縮も可能）。", pctStr),
			onClick   = function() MS.SetWindowScale(scCopy, false) end,
		})
	end

	UI.CreateButton(win, win .. "BtnSharedLib", {
		text      = "★全アカ共有",
		x         = 742,
		y         = 6,
		width     = 96,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "【全アカウント共通・マクロ共有ライブラリ】\n・このキャラのマクロを全アカウント共有へ保存・一括登録\n・別アカウントのキャラへもワンクリックで取込・同期（キー割り当ては共有対象外）",
		onClick   = function()
			if MS.ActiveOverlay == "shared" then
				MS.ActiveOverlay = nil
			else
				MS.LoadSharedMacros(true)
				MS.ConfirmSharedPushAll = false
				MS.ConfirmSharedDelName = nil
				MS.ActiveOverlay = "shared"
			end
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnOpenActionsHdr", {
		text      = "行動一覧",
		x         = 842,
		y         = 6,
		width     = 76,
		height    = 25,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "primary",
		tooltip   = "行動（ActionsWindow）を開閉します。マクロスタジオを閉じても行動窓は勝手に閉じません。",
		onClick   = function() MS.ToggleActionsCatalog() end,
	})

	UI.CreateButton(win, win .. "BtnHelpSpec", {
		text      = "？仕様",
		x         = 922,
		y         = 6,
		width     = 54,
		height    = 25,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "warning",
		tooltip   = "【Artemis マクロスタジオ仕様】\n・条件分岐(IF/ELSE)は最大2段ネストまで対応（マクロツールチップにも自動記載）\n・現在のターゲットとの距離・HP/MP・毒/麻痺・主要18バフ・所持品数・装備有無で分岐\n・『★全アカ共有』で別アカウントのキャラともマクロ内容・アイコンを即時共有できます（キー設定は各キャラ個別）",
		onClick   = function()
			NotifyUser("ヒント: 『★全アカ共有』から別アカウントのキャラへもマクロを一括・個別取込できます！", false)
		end,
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
		text      = "＋ 新規マクロ",
		x         = lx + 8,
		y         = ly + 8,
		width     = 136,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "success",
		tooltip   = "新しいマクロを作成します（空のまま閉じても勝手に消えることはありません）。",
		onClick   = function() MS.CreateNewMacro() end,
	})

	UI.CreateButton(win, win .. "BtnDupMacro", {
		text      = "複製",
		x         = lx + 148,
		y         = ly + 8,
		width     = 92,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "現在選択中のマクロ（条件分岐設定・カスタムアイコン含む）を丸ごと複製します。",
		onClick   = function() MS.DuplicateSelectedMacro() end,
	})

	UI.CreateButton(win, win .. "BtnDelMacro", {
		text       = "削除",
		x          = lx + 244,
		y          = ly + 8,
		width      = 96,
		height     = 26,
		font       = MS.FONT_MAIN,
		fontScale  = 1.0,
		style      = "danger",
		tooltip    = "現在選択中のマクロを削除します（1回目で『削除実行』に切り替わり、2回目のクリックで削除します）。",
		onClick    = function() MS.DeleteSelectedMacro() end,
		onDblClick = function() end,
	})

	-- Search Box + Clear (Note: UI.OnEditBoxEnter passes (textW, boxName))
	UI.CreateEditBox(win, win .. "SearchEdit", {
		template  = "ArtemisCrispEditBoxTemplate",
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
		style     = "primary",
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
		tooltip   = "検索文字をクリアして全件表示に戻します。",
		onClick   = function()
			MS.SearchText = ""
			MS.ListPage   = 1
			MS.SetEditText(win .. "SearchEdit", L"")
			MS.ClearEditFocus(win .. "SearchEdit")
			MS.RefreshUI()
		end,
	})

	-- Filter Tabs
	local filterDefs = {
		{ id = "all",   label = "すべて", tip = "作成済みのすべてのユーザーマクロを表示します。" },
		{ id = "bound", label = "キー有", tip = "直接ショートカットキーが設定されているマクロのみを表示します。" },
		{ id = "cond",  label = "IF分岐", tip = "条件分岐 (IF/ELSE) を含む分岐マクロのみを表示します。" },
	}
	for fIdx, fd in ipairs(filterDefs) do
		local fCopy = fd.id
		UI.CreateButton(win, win .. "FilterBtn_" .. fd.id, {
			text      = fd.label,
			x         = lx + 8 + (fIdx - 1) * 112,
			y         = ly + 68,
			width     = 108,
			height    = 25,
			font      = MS.FONT_SUB,
			fontScale = 1.0,
			style     = "default",
			tooltip   = fd.tip,
			onClick   = function()
				MS.ListFilter = fCopy
				MS.ListPage   = 1
				MS.RefreshUI()
			end,
		})
	end

	-- 9 Pooled Macro List Rows
	for r = 1, MS.LIST_ROWS do
		local rCopy = r
		local lp    = win .. "LRow" .. tostring(r)
		local ry    = ly + 98 + (r - 1) * 49

		UI.CreateCard(win, lp .. "Card", {
			x        = lx + 6,
			y        = ry,
			width    = lw - 12,
			height   = 46,
			onClick  = function()
				local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rCopy]
				if mIdx then MS.SelectMacro(mIdx) end
			end,
			onRClick = function()
				local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rCopy]
				if mIdx then
					MS.SelectMacro(mIdx)
					MS.OpenMacroListContextMenu(mIdx)
				end
			end,
			onHover  = function()
				local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rCopy]
				if mIdx then MS.ShowMacroHoverTooltip(lp .. "Card", mIdx) end
			end,
		})

		UI.CreateIconButton(win, lp .. "IconBtn", {
			x           = lx + 12,
			y           = ry + 5,
			width       = 36,
			height      = 36,
			iconSize    = 32,
			style       = "default",
			onMouseDown = function()
				local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rCopy]
				if mIdx then
					MS.SelectMacro(mIdx)
					MS.BeginDragMacroToHotbar(mIdx, nil)
				end
			end,
			onClick     = function()
				local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rCopy]
				if mIdx then MS.SelectMacro(mIdx) end
			end,
			onRClick    = function()
				local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rCopy]
				if mIdx then
					MS.SelectMacro(mIdx)
					MS.OpenMacroListContextMenu(mIdx)
				end
			end,
			onHover     = function()
				local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rCopy]
				if mIdx then MS.ShowMacroHoverTooltip(lp .. "IconBtn", mIdx) end
			end,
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
			tooltip   = "左クリック: キーを割り当て\n右クリック: キー割り当てを解除",
			onClick   = function()
				local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rCopy]
				if mIdx then
					MS.SelectMacro(mIdx)
					MS.StartKeybindRecord(mIdx)
				end
			end,
			onRClick  = function()
				local mIdx = MS._ListRowMacroIdx and MS._ListRowMacroIdx[rCopy]
				if mIdx then MS.ClearMacroKeybind(mIdx) end
			end,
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
		onClick   = function()
			local maxP = math.max(1, math.ceil(#MS._FilteredMacros / MS.LIST_ROWS))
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
	UI.CreateCard(win, win .. "MacroHdrCard", {
		x      = rx,
		y      = ry,
		width  = rw,
		height = 90,
	})

	-- 52x52 Interactive Macro Face Icon Box (Click = Picker, Drop = Eyedropper!)
	UI.CreateIconButton(win, win .. "MacroFaceBtn", {
		x        = rx + 10,
		y        = ry + 8,
		width    = 52,
		height   = 52,
		iconSize = 42,
		style    = "primary",
		tooltip  = "【マクロのアイコン設定】\n・左クリック: カテゴリ別アイコンピッカーを開く\n・右クリック: 1手目のアクションから絵柄を自動取得\n・ドラッグ＆ドロップ吸取: カバン内の武器・POT・ルーンブックや呪文・スキルをここへ直接ドロップすると、その絵柄をそのままマクロアイコンに採用します！",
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
			if mIdx then MS.AutoAssignIconFromSteps(mIdx, true) end
		end,
	})
	if UI.Buttons and UI.Buttons[win .. "MacroFaceBtn"] then
		UI.Buttons[win .. "MacroFaceBtn"].onDrop = function() MS.TryAdoptDroppedIcon() end
	end
	CreateWindowFromTemplate(win .. "MacroFaceSprite", "ArtemisItemSpriteTemplate", win)
	UI.Anchor(win .. "MacroFaceSprite", "center", win .. "MacroFaceBtn", "center", 0, 0)

	UI.CreateButton(win, win .. "BtnPickIcon", {
		text      = "絵柄変更",
		x         = rx + 68,
		y         = ry + 8,
		width     = 80,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "カテゴリ別の高速アイコン一覧を開いて絵柄を選びます（ここへのアイテムドロップでも絵柄設定可能）。",
		onDrop    = function() MS.TryAdoptDroppedIcon() end,
		onClick   = function()
			MS.ActiveOverlay = (MS.ActiveOverlay == "icon") and nil or "icon"
			MS.IconScrollRow = 0
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnAutoIcon", {
		text      = "自動取得",
		x         = rx + 68,
		y         = ry + 35,
		width     = 80,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "マクロの1手目に登録されている呪文・スキル・アイテムの絵柄を自動でマクロアイコンに設定します。",
		onClick   = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then
				if not MS.AutoAssignIconFromSteps(mIdx, true) then
					NotifyUser("自動取得できるステップがまだ登録されていません。", true)
				else
					NotifyUser("1手目のアクションからアイコンを自動設定しました！", false)
				end
			end
		end,
	})

	-- Macro Name Inline EditBox + Save
	UI.CreateEditBox(win, win .. "NameEdit", {
		template = "ArtemisCrispEditBoxTemplate",
		x        = rx + 154,
		y        = ry + 8,
		width    = 188,
		height   = 25,
		maxChars = 36,
		text     = "",
		onEnter  = function() MS.SaveSelectedMacroName() end,
	})

	UI.CreateButton(win, win .. "BtnSaveName", {
		text      = "名前保存",
		x         = rx + 346,
		y         = ry + 8,
		width     = 80,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "入力欄のマクロ名を確定・保存します（Enterキーでも保存可能）。",
		onClick   = function() MS.SaveSelectedMacroName() end,
	})

	UI.CreateButton(win, win .. "BtnDragToBar", {
		text        = "★バーへ配置",
		x           = rx + 430,
		y           = ry + 8,
		width       = 108,
		height      = 25,
		font        = MS.FONT_SUB,
		fontScale   = 1.0,
		style       = "primary",
		tooltip     = "ドラッグして任意のホットバー枠へ配置します（右クリックで1枠専用ホットバーを新規取り出し）。",
		onMouseDown = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then MS.BeginDragMacroToHotbar(mIdx, nil) end
		end,
		onRClick    = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then MS.BeginDragMacroToHotbar(mIdx, SystemData.ButtonFlags.CONTROL) end
		end,
		onClick     = function()
			NotifyUser("『★バーへ配置』または左一覧のアイコンをドラッグしてホットバーのスロットへ置いてください。", false)
		end,
	})

	UI.CreateButton(win, win .. "BtnTestMacro", {
		text      = "▶ 判定確認",
		x         = rx + 542,
		y         = ry + 8,
		width     = 94,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "success",
		tooltip   = "現在の自分のステータス・ターゲット距離で条件分岐をテスト評価し、選ばれるルートを確認します。",
		onClick   = function() MS.TestSelectedMacro() end,
	})

	-- Row 2 of Header Card: Repeat Toggle + Stepper (2..99) + Keybind + Shared Save + Clear Steps
	UI.CreateButton(win, win .. "BtnRepeatToggle", {
		text      = "反復:OFF",
		x         = rx + 154,
		y         = ry + 35,
		width     = 84,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "マクロの連続リピート実行 ON / OFF を切り替えます（最大99回まで設定可能）。",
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
		x         = rx + 241,
		y         = ry + 35,
		width     = 24,
		height    = 25,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		onClick   = function() MS.AdjustRepeatCount(-1) end,
	})

	UI.CreateButton(win, win .. "BtnRepVal", {
		text      = "2回",
		x         = rx + 268,
		y         = ry + 35,
		width     = 50,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "リピート回数（2〜99回）。クリックで直接数値入力ダイアログを開きます。",
		onClick   = function() MS.PromptRepeatCount() end,
	})

	UI.CreateButton(win, win .. "BtnRepP1", {
		text      = "+",
		x         = rx + 321,
		y         = ry + 35,
		width     = 24,
		height    = 25,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		onClick   = function() MS.AdjustRepeatCount(1) end,
	})

	UI.CreateButton(win, win .. "BtnRepP10", {
		text      = "+10",
		x         = rx + 348,
		y         = ry + 35,
		width     = 38,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		onClick   = function() MS.AdjustRepeatCount(10) end,
	})

	UI.CreateButton(win, win .. "BtnHdrKeybind", {
		text      = "キー: 未設定",
		x         = rx + 390,
		y         = ry + 35,
		width     = 102,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "左クリック: このマクロに直接キーを割り当て\n右クリック: キー割り当てを解除\n（※キー割り当てはキャラ個別です。全アカ共有には含まれません）",
		onClick   = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then MS.StartKeybindRecord(mIdx) end
		end,
		onRClick  = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then MS.ClearMacroKeybind(mIdx) end
		end,
	})

	UI.CreateButton(win, win .. "BtnShareSaveCur", {
		text      = "共有保存",
		x         = rx + 496,
		y         = ry + 35,
		width     = 72,
		height    = 25,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		style     = "primary",
		tooltip   = "【全アカ共有へ保存/更新】\n・左クリック: 現在選択中のマクロを全アカ共有ライブラリへ保存（同名は上書き更新）\n・右クリック: 全アカ共有マクロ一覧を開く\n※キー割り当ては共有対象外です。",
		onClick   = function()
			local mIdx = MS.GetValidSelectedMacroIndex()
			if mIdx then MS.SaveMacroToShared(mIdx, false) end
		end,
		onRClick  = function()
			MS.LoadSharedMacros(true)
			MS.ActiveOverlay = "shared"
			MS.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnClearSteps", {
		text       = "全消去",
		x          = rx + 572,
		y          = ry + 35,
		width      = 64,
		height     = 25,
		font       = MS.FONT_SUB,
		fontScale  = 1.0,
		style      = "danger",
		tooltip    = "このマクロの中身（ステップ一覧）をすべて消去します（2段階確認つき）。",
		onClick    = function() MS.ClearAllSteps() end,
		onDblClick = function() end,
	})

	UI.CreateLabel(win, win .. "StatusStripLbl", {
		text      = "▼ 上から下へ順番に実行（条件分岐IFは最大2段ネスト対応・呪文やアイテムを直接ドロップで追加）",
		x         = rx + 12,
		y         = ry + 66,
		width     = rw - 24,
		height    = 20,
		font      = MS.FONT_SUB,
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	-- ============================================================
	-- 2. Flowchart Step Addition Toolbar (y = ry + 94, h = 26)
	--    Order: [＋ 条件分岐 (IF)] -> [＋ 遅延 (Delay)] -> [＋ 行動カタログ] -> [＋ POT・包帯追加]
	--    (Speech / Say actions are added via the Actions Catalog)
	-- ============================================================
	local ty = ry + 94
	UI.CreateButton(win, win .. "BtnAddIf", {
		text      = "＋ 条件分岐 (IF)",
		x         = rx,
		y         = ty,
		width     = 160,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "primary",
		tooltip   = "【条件分岐ブロック (IF / ELSE / END IF) を挿入】\n・仕様: 最大2段ネスト分岐まで対応（マクロツールチップにも記載）\n・現在のターゲットとの距離 (≦Nマス / ≧Nマス)、HP/MP、毒/麻痺、バフ切れ、所持品数などで上から下へ見やすく分岐できます。",
		onClick   = function() MS.OpenConditionBuilderForNew() end,
	})

	UI.CreateButton(win, win .. "BtnAddDelay", {
		text      = "＋ 遅延 (Delay)",
		x         = rx + 166,
		y         = ty,
		width     = 148,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "遅延・待機時間ステップ（初期値 0.5秒）を挿入します。行の上で0.1秒単位で自在に調整できます。",
		onClick   = function() MS.AddDelayStep() end,
	})

	UI.CreateButton(win, win .. "BtnSpellbookQuick", {
		text      = "＋ 行動カタログ",
		x         = rx + 320,
		y         = ty,
		width     = 152,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "行動カタログ（ActionsWindow）を開閉します。発言（Say / ペット命令）・ターゲット操作・各種アクションの追加はこちらから行えます。",
		onClick   = function() MS.ToggleActionsCatalog() end,
	})

	UI.CreateButton(win, win .. "BtnAddItemPreset", {
		text      = "＋ POT・包帯追加",
		x         = rx + 478,
		y         = ty,
		width     = 166,
		height    = 26,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
		style     = "default",
		tooltip   = "カバン内の実物を探さなくても、よく使う各種POT・包帯・魔法のリンゴ等をワンクリックで追加します。",
		onClick   = function()
			MS.ActiveOverlay = (MS.ActiveOverlay == "item_preset") and nil or "item_preset"
			MS.RefreshUI()
		end,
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
		text      = "▼ ここに呪文・スキル・特技・行動・カバン内アイテムをドラッグ＆ドロップしてください\nまたは上の『＋ 条件分岐 (IF)』『＋ 遅延 (Delay)』『＋ 行動カタログ』『＋ POT・包帯追加』から\n上から下へ組み立てられます（最大2段ネスト分岐対応）",
		x         = rx + 24,
		y         = fy + 154,
		width     = rw - 48,
		height    = 96,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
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
		{ id = "target", label = "① タゲ・距離" },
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
		fontScale = 1.0,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})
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
		text      = "※ 上記以外の武器・装備・ルーンブック・カスタムアイテムも、カバンから直接フロー表へドラッグ＆ドロップするだけでそのまま追加できます。",
		x         = rx + 18,
		y         = fy + 244,
		width     = rw - 36,
		height    = 52,
		font      = MS.FONT_MAIN,
		fontScale = 1.0,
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

----------------------------------------------------------------
-- 16. Condition Builder Interactive Handlers & Refresh
----------------------------------------------------------------
function MS.GetConditionCatOptions(cat)
	if cat == "target" then
		return {
			{ label = "ターゲットとの距離 ≦ N マス", condType = "target_dist_le", defVal = 1,  op = 1 },
			{ label = "ターゲットとの距離 ≧ N マス", condType = "target_dist_ge", defVal = 2,  op = 1 },
			{ label = "ターゲットが存在する",       condType = "target_exists",  defVal = 1,  op = 1 },
			{ label = "ターゲットが存在しない",     condType = "target_exists",  defVal = 1,  op = 0 },
			{ label = "ターゲットのHP ≦ N%",        condType = "target_hp_le",   defVal = 50, op = 1 },
			{ label = "ターゲットのHP ≧ N%",        condType = "target_hp_ge",   defVal = 80, op = 1 },
			{ label = "ターゲットが毒状態",         condType = "target_poison",  defVal = 1,  op = 1 },
			{ label = "ターゲットが非毒状態",       condType = "target_poison",  defVal = 1,  op = 0 },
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
		elseif node.actType == SystemData.UserAction.TYPE_EQUIP_ITEMS
			or node.actType == SystemData.UserAction.TYPE_UNEQUIP_ITEMS
			or node.actType == SystemData.UserAction.TYPE_ARM_DISARM
			or node.actType == SystemData.UserAction.TYPE_TARGET_BY_RESOURCE
			or node.actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID then
			if not MS.HasConditionNodes(doc) and MS._OrigOpenEditWindow then
				MS._OrigOpenEditWindow(node.actType, MS.WindowName, StaticMacroBarId(), mIdx, nIdx, node.actId)
			else
				NotifyUser("全身着せ替えを分岐内で行う場合は『エージェント統合管理 (装備セット 5709)』アクションの併用が便利です。", false)
			end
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
			MS.ActiveOverlay = "shared"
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
	local nxt = math.max(2, math.min(99, (tonumber(doc.repeatCount) or 2) + delta))
	doc.repeatCount = nxt
	MS.CompileMacroToNative(mIdx, doc, true)
	MS.RefreshUI()
end

function MS.PromptRepeatCount()
	local mIdx = MS.GetValidSelectedMacroIndex()
	if not mIdx or not RenameWindow or not RenameWindow.Create then return end
	local doc = MS.GetOrLoadDoc(mIdx)
	if not doc then return end
	RenameWindow.Create({
		title        = W("リピート回数の設定"),
		subtitle     = W("リピート回数（2〜99）を入力してください:"),
		text         = W(tostring(tonumber(doc.repeatCount) or 2)),
		maxChars     = 4,
		id           = mIdx,
		callfunction = function(_, enteredW)
			local n = tonumber(WToUtf8(enteredW))
			if n then
				doc.repeatCount = math.max(2, math.min(99, math.floor(n)))
				MS.CompileMacroToNative(mIdx, doc, true)
				MS.RefreshUI()
				NotifyUser(string.format("リピート回数を %d 回に設定しました。", doc.repeatCount), false)
			else
				NotifyUser("2〜99 の有効な数値を入力してください。", true)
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
	local sharedLabel = (#sharedList > 0) and string.format("★共有(%d)", #sharedList) or "★全アカ共有"
	local sharedBtnStyle = (MS.ActiveOverlay == "shared") and "warning" or ((#sharedList > 0) and "primary" or "default")
	UI.SetButtonStyle(win .. "BtnSharedLib", sharedBtnStyle, sharedLabel)

	-- ============================================================
	-- 1. Refresh Filtered Macro List (Left Pane)
	-- ============================================================
	local allUser = MS.GetUserMacroIndices()
	local searchLower = string.lower(MS.SearchText or "")
	local filtered = {}
	local cntBound, cntCond = 0, 0

	for i = 1, #allUser do
		local mIdx  = allUser[i]
		local doc   = MS.GetOrLoadDoc(mIdx)
		local bndW  = UserActionMacroGetBinding and UserActionMacroGetBinding(barId, mIdx) or L""
		local hasB  = (bndW ~= nil and bndW ~= L"")
		local hasC  = MS.HasConditionNodes(doc)
		if hasB then cntBound = cntBound + 1 end
		if hasC then cntCond = cntCond + 1 end

		local matchFilter = (MS.ListFilter == "all")
			or (MS.ListFilter == "bound" and hasB)
			or (MS.ListFilter == "cond" and hasC)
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
	MS._FilteredMacros = filtered

	UI.SetButtonStyle(win .. "FilterBtn_all",   (MS.ListFilter == "all")   and "primary" or "default", string.format("全(%d)", #allUser))
	UI.SetButtonStyle(win .. "FilterBtn_bound", (MS.ListFilter == "bound") and "primary" or "default", string.format("キー有(%d)", cntBound))
	UI.SetButtonStyle(win .. "FilterBtn_cond",  (MS.ListFilter == "cond")  and "primary" or "default", string.format("IF分岐(%d)", cntCond))

	local selIdx = MS.GetValidSelectedMacroIndex()
	local isDelConfirm = (selIdx ~= nil and MS.ConfirmDeleteIdx == selIdx)
	UI.SetButtonStyle(win .. "BtnDelMacro", isDelConfirm and "warning" or "danger", isDelConfirm and "削除実行" or "削除")

	local maxListPage = math.max(1, math.ceil(#filtered / MS.LIST_ROWS))
	if MS.ListPage > maxListPage then MS.ListPage = maxListPage end
	if MS.ListPage < 1 then MS.ListPage = 1 end

	UI.SetText(win .. "ListPageLbl", string.format("%d / %d 頁 (%d件)", MS.ListPage, maxListPage, #filtered), theme.TextSecondary)
	MS._ListRowMacroIdx = {}

	for r = 1, MS.LIST_ROWS do
		local lp   = win .. "LRow" .. tostring(r)
		local fPos = (MS.ListPage - 1) * MS.LIST_ROWS + r
		local mIdx = filtered[fPos]
		MS._ListRowMacroIdx[r] = mIdx

		if not mIdx then
			WindowSetShowing(lp .. "Card", false)
			WindowSetShowing(lp .. "IconBtn", false)
			WindowSetShowing(lp .. "Sprite", false)
			WindowSetShowing(lp .. "NameLbl", false)
			WindowSetShowing(lp .. "MetaLbl", false)
			WindowSetShowing(lp .. "KeyBtn", false)
		else
			WindowSetShowing(lp .. "Card", true)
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
			local metaStr = string.format("%d手", actCnt)
			local metaCol = theme.TextSecondary
			if ifCnt > 0 then
				metaStr = metaStr .. string.format(" | ★IF×%d", ifCnt)
				metaCol = isLight and { r = 2, g = 132, b = 199 } or { r = 96, g = 215, b = 255 }
			end
			if repOn then
				metaStr = metaStr .. string.format(" | 反復%d", (doc and doc.repeatCount) or 2)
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
		end
	end

	-- ============================================================
	-- 2. Refresh Selected Macro Header Card (Right Top)
	-- ============================================================
	local doc = selIdx and MS.GetOrLoadDoc(selIdx) or nil
	if selIdx and doc then
		local iconId = MS.GetEffectiveMacroIconId(selIdx, doc)
		MS.RenderHybridIcon(win .. "MacroFaceBtn", win .. "MacroFaceSprite", 42, iconId, doc.customTileType, doc.customTileHue)

		if not MS.HasEditFocus(win .. "NameEdit") then
			MS.SetEditText(win .. "NameEdit", UserActionMacroGetName(barId, selIdx) or L"")
		end

		local repOn = UserActionMacroGetRepeatEnabled and UserActionMacroGetRepeatEnabled(barId, selIdx)
		UI.SetButtonStyle(win .. "BtnRepeatToggle", repOn and "success" or "default", repOn and "反復:ON" or "反復:OFF")
		UI.SetButtonStyle(win .. "BtnRepVal", repOn and "primary" or "default", string.format("%d回", tonumber(doc.repeatCount) or 2))

		local bndW = UserActionMacroGetBinding and UserActionMacroGetBinding(barId, selIdx) or L""
		if MS.RecordingMacroIdx == selIdx then
			UI.SetButtonStyle(win .. "BtnHdrKeybind", "warning", "キー入力待ち...")
		elseif bndW ~= L"" then
			UI.SetButtonStyle(win .. "BtnHdrKeybind", "primary", "キー: " .. Utf8Truncate(WToUtf8(bndW), 12))
		else
			UI.SetButtonStyle(win .. "BtnHdrKeybind", "default", "キー: 未設定")
		end

		local selNameTrim = string.gsub(WToUtf8(UserActionMacroGetName(barId, selIdx)), "^%s*(.-)%s*$", "%1")
		local isSharedCur = (MS.SharedByName and selNameTrim ~= "" and MS.SharedByName[selNameTrim] ~= nil)
		UI.SetButtonStyle(win .. "BtnShareSaveCur", isSharedCur and "success" or "primary", isSharedCur and "★共有済" or "共有保存")

		local isClrConfirm = (MS.ConfirmClearIdx == selIdx)
		UI.SetButtonStyle(win .. "BtnClearSteps", isClrConfirm and "warning" or "danger", isClrConfirm and "消去実行" or "全消去")
	else
		MS.RenderHybridIcon(win .. "MacroFaceBtn", win .. "MacroFaceSprite", 42, 632, 0, 0)
		MS.SetEditText(win .. "NameEdit", L"")
		UI.SetButtonStyle(win .. "BtnRepeatToggle", "default", "反復:OFF")
		UI.SetButtonStyle(win .. "BtnRepVal", "default", "2回")
		UI.SetButtonStyle(win .. "BtnHdrKeybind", "default", "キー: 未設定")
		UI.SetButtonStyle(win .. "BtnShareSaveCur", "default", "共有保存")
	end

	-- ============================================================
	-- 3. Toggle Mutually-Exclusive Right Pane Overlays vs Flowchart
	-- ============================================================
	local showFlow   = (MS.ActiveOverlay == nil)
	local showCond   = (MS.ActiveOverlay == "cond")
	local showIcon   = (MS.ActiveOverlay == "icon")
	local showPreset = (MS.ActiveOverlay == "item_preset")
	local showShared = (MS.ActiveOverlay == "shared")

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

	-- Update [+ 条件分岐 (IF)] button state if insertion cursor is already at Depth 2
	local insDepth = MS.GetDepthAfterNode(doc, MS.InsertAfterIdx)
	UI.SetButtonStyle(
		win .. "BtnAddIf",
		(insDepth >= MS.MAX_BRANCH_DEPTH) and "default" or "primary",
		(insDepth >= MS.MAX_BRANCH_DEPTH) and "IF上限(2段済)" or "＋ 条件分岐 (IF)"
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
				local liveOk = MS.EvaluateCondition(node)
				SetFlowCardVisual(
					fp .. "Card",
					isLight and { r = 224, g = 242, b = 254, a = 0.96 } or { r = 16, g = 42, b = 68, a = 0.96 },
					cursorBdrCol or { r = 56, g = 189, b = 248, a = 0.98 }
				)

				WindowSetShowing(fp .. "IconBtn", true)
				UI.Anchor(fp .. "IconBtn", "topleft", win, "topleft", cardX + 5, rowY + 3)
				MS.RenderHybridIcon(fp .. "IconBtn", fp .. "Sprite", 26, MS.COND_ICON_ID, 0, 0)
				SetBtnTip(fp .. "IconBtn", "クリックでこの条件分岐 (IF) の内容を編集します。")

				local lvTag    = (inf.ifLevel >= 2) and "[IF 2段]" or "[IF 1段]"
				local liveStr  = liveOk and "(今:YES)" or "(今:NO)"
				local preHead  = isCursorBefore and "▲先頭挿入 | " or ""
				local titleStr = string.format("%s%s %s %s", preHead, lvTag, MS.FormatConditionSummary(node, false), liveStr)
				local availW   = math.max(120, (rx + 352) - (cardX + 40))

				WindowSetShowing(fp .. "TitleLbl", true)
				MS.ResizeLabel(fp .. "TitleLbl", availW, 22)
				UI.Anchor(fp .. "TitleLbl", "topleft", win, "topleft", cardX + 40, rowY + 9)
				local ifTxtCol = liveOk
					and (isLight and { r = 21, g = 128, b = 61 } or { r = 134, g = 239, b = 172 })
					or (isLight and { r = 3, g = 105, b = 161 } or { r = 125, g = 211, b = 252 })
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
				SetFlowCardVisual(
					fp .. "Card",
					isLight and { r = 254, g = 243, b = 199, a = 0.96 } or { r = 54, g = 34, b = 14, a = 0.94 },
					cursorBdrCol or { r = 245, g = 158, b = 11, a = 0.95 }
				)

				WindowSetShowing(fp .. "IconBtn", false)
				WindowSetShowing(fp .. "Sprite", false)

				local availW = math.max(160, (rx + 486) - (cardX + 12))
				WindowSetShowing(fp .. "TitleLbl", true)
				MS.ResizeLabel(fp .. "TitleLbl", availW, 22)
				UI.Anchor(fp .. "TitleLbl", "topleft", win, "topleft", cardX + 12, rowY + 9)
				local elseCol = isLight and { r = 180, g = 83, b = 9 } or { r = 253, g = 186, b = 116 }
				UI.SetText(fp .. "TitleLbl", FitFlowTitle("↳ ELSE （上の条件を満たさない時 / NOルート）", availW), elseCol)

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
				if bTag == "yes" then
					SetFlowCardVisual(
						fp .. "Card",
						isLight and { r = 220, g = 252, b = 231, a = 0.95 } or { r = 16, g = 36, b = 28, a = 0.93 },
						cursorBdrCol or { r = 45, g = 135, b = 95, a = 0.90 }
					)
				elseif bTag == "no" then
					SetFlowCardVisual(
						fp .. "Card",
						isLight and { r = 254, g = 243, b = 199, a = 0.95 } or { r = 40, g = 28, b = 16, a = 0.93 },
						cursorBdrCol or { r = 165, g = 105, b = 38, a = 0.90 }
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
				if bTag == "yes" then prefix = "[YES] " .. prefix
				elseif bTag == "no" then prefix = "[NO] " .. prefix end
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
						(MS.IsSpeechActionType(node.actType) and not ((tonumber(node.actId) or 0) >= 5000 and string.find(node.speech or "", "^script ")))
						or node.actType == SystemData.UserAction.TYPE_EQUIP_ITEMS
						or node.actType == SystemData.UserAction.TYPE_UNEQUIP_ITEMS
						or node.actType == SystemData.UserAction.TYPE_ARM_DISARM
						or node.actType == SystemData.UserAction.TYPE_TARGET_BY_RESOURCE
						or node.actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID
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
		target = "① タゲ・距離",
		vitals = "② 自分HP/MP",
		state  = "③ 毒・麻痺・状態",
		buff   = "④ バフ(18種)",
		items  = "⑤ 所持・装備",
	}
	for _, cid in ipairs(cats) do
		UI.SetButtonStyle(p .. "Cat_" .. cid, (MS.CondCat == cid) and "primary" or "default", catLabels[cid])
	end

	local liveNow = MS.EvaluateCondition(d)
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
			elseif opt.op ~= nil and (opt.condType == "target_exists" or opt.condType == "target_poison" or string.find(opt.condType, "^self_p") or opt.condType == "self_mortal" or opt.condType == "self_warmode" or opt.condType == "self_mounted") then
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
		UI.SetText(p .. "ParamTitleLbl", "ターゲット距離の指定（マス / タイル数） " .. distNote)
		UI.SetButtonStyle(p .. "StepVal", "primary", string.format("%d マス", tonumber(d.val) or 1))
		UI.SetButtonStyle(p .. "OpToggleBtn", "warning", (ct == "target_dist_le") and "≦ 以内 (切替)" or "≧ 以上 (切替)")
		local qLabels = { "1:隣接", "2:槍/近接", "5:中距離", "8:短射程", "10:魔法射程", "12:長射程" }
		for q = 1, 6 do
			WindowSetShowing(p .. "Quick" .. tostring(q), true)
			UI.SetButtonStyle(p .. "Quick" .. tostring(q), "default", qLabels[q])
		end
	elseif ct == "buff_state" then
		UI.SetText(p .. "ParamTitleLbl", "バフ判定向きの切り替え（『バフが切れている時に再詠唱する』か『付与中に発動する』か）:")
		UI.SetButtonStyle(p .. "OpToggleBtn", (tonumber(d.op) == 0) and "primary" or "success", (tonumber(d.op) == 0) and "現在: 切れている時" or "現在: 付与中の時")
	elseif ct == "item_count_ge" or ct == "item_count_le" then
		UI.SetText(p .. "ParamTitleLbl", string.format("対象アイテム: [%s] （カバンからここへドロップでも変更可）", tostring(d.itemName or "")))
		UI.SetButtonStyle(p .. "StepVal", "primary", string.format("%d 個", tonumber(d.val) or 1))
		UI.SetButtonStyle(p .. "OpToggleBtn", "warning", (ct == "item_count_ge") and "≧ 個以上" or "≦ 個以下")
		local iLabels = { "解毒POT", "回復POT", "活力POT", "包帯", "魔法リンゴ", "矢(Arrow)" }
		for q = 1, 6 do
			WindowSetShowing(p .. "Quick" .. tostring(q), true)
			UI.SetButtonStyle(p .. "Quick" .. tostring(q), "default", iLabels[q])
		end
	elseif usesNumeric then
		local unit = (ct == "self_mana_raw_ge" or ct == "followers_le" or ct == "followers_ge") and "" or "%"
		UI.SetText(p .. "ParamTitleLbl", "しきい値の指定（中央ボタンをクリックで直接数値入力も可能）:")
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
		UI.SetText(p .. "ParamTitleLbl", "右のボタンで『ONの時 / OFFの時』を反転できます:")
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

	if maxRow > 0 then
		UI.SetText(
			p .. "InfoLbl",
			string.format("▼ 全 %d 種 （%d〜%d行目を表示 / 全%d行 — マウスホイール・右スクロールバーで下へスクロール）", #list, topRow, botRow, totalRows)
		)
	else
		UI.SetText(
			p .. "InfoLbl",
			string.format("▼ 全 %d 種 （全%d行 — クリックで即適用 / アイテムや呪文を直接ドロップも可）", #list, totalRows)
		)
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
				metaStr = metaStr .. string.format(" | 反復%d回", (doc and doc.repeatCount) or 2)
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

function MS.Initialize()
	MS.InstallDefaultUIOverrides()
	MS.RegisterConditionActionInCatalog()
	pcall(MS.HealCorruptedMacroNames)
	pcall(MS.LoadSharedMacros, true)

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
