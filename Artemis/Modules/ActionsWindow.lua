----------------------------------------------------------------
-- Artemis Modern Actions Catalog & O(1) Action Resolution Engine
-- File: Modules/ActionsWindow.lua
--
-- Features:
-- 1. Rebuilt 2-Pane Modern UI ("ActionsWindow"):
--    - 9 curated Japanese categories in a fixed left sidebar (replacing blind < / > cycling across 24 raw groups).
--    - Instant bilingual keyword search bar (Japanese & English names, speech phrases, aliases like "all kill", "bank", "包帯").
--    - 2-column x 8-row = 16 fixed pooled cards per page (zero dynamic C++ widget allocation on category switch/search/scroll).
--    - 75% / 85% / 100% scale presets, [マクロ窓] quick launcher, and [+M] 1-click append directly into MacroStudio.
-- 2. Exact Action Resolution & Drag Tracking (Fixes Macro Drop Misidentification):
--    - ActionsWindow.ResolveActionData(actionType, actionId, speechText) prevents built-in C++ IDs < 4000
--      (such as 51 on Speech/Pet commands or 54 on Delay) from ever colliding with ActionData[51] ("錨をおろす")
--      or ActionData[54] ("Continue").
--    - ActionsWindow.LastDraggedAction tracks the exact catalog entry dragged to Hotbar or MacroStudio.
-- 3. Default UI Original Protection (GEMINI.md Rule 6):
--    - Keeps Source/ActionsWindow.lua and Source/Actions.lua 100% untouched on disk.
----------------------------------------------------------------

ActionsWindow = ActionsWindow or {}

local BaseInitActionData = ActionsWindow.InitActionData

ActionsWindow.RowPool          = ActionsWindow.RowPool or {}
ActionsWindow.CardPool         = ActionsWindow.CardPool or {}
ActionsWindow.PoolAllocated    = ActionsWindow.PoolAllocated or 0
ActionsWindow.VisibleRowCount  = ActionsWindow.VisibleRowCount or 0
ActionsWindow.TypeToIdMap      = ActionsWindow.TypeToIdMap or {}
ActionsWindow.TypeToDataMap    = ActionsWindow.TypeToDataMap or {}
ActionsWindow.VirtueToIdMap    = ActionsWindow.VirtueToIdMap or {}
ActionsWindow.DataInitialized  = false
ActionsWindow.UIInitialized    = false

-- Modern UI State
ActionsWindow.WIN_NAME         = "ActionsWindow"
ActionsWindow.WIN_W            = 864
ActionsWindow.WIN_H            = 538
ActionsWindow.CARD_TEXT_MAX_PX = 218
ActionsWindow.FONT_TITLE       = "UO_Chat_UMEGOTHIC_15pt"
ActionsWindow.FONT_MAIN        = "UO_Chat_UMEGOTHIC_13pt"
ActionsWindow.FONT_SUB         = "UO_Chat_UMEGOTHIC_11pt"
ActionsWindow.CARDS_PER_COL    = 8
ActionsWindow.CARDS_PER_PAGE   = 16
ActionsWindow.CurrentCategory  = "combat"
ActionsWindow.CurrentPage      = 1
ActionsWindow.TotalPages       = 1
ActionsWindow.SearchQuery      = ""
ActionsWindow.FilteredIds      = {}
ActionsWindow.CategoryCounts   = {}
ActionsWindow.CardSlotActionId = {}
ActionsWindow.WindowScale      = 0.85
ActionsWindow.LastDraggedAction = nil

local function W(str)
	if type(str) == "wstring" then
		return str
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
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
			if cp and cp > 0 then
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

local function WStringTruncate(wstr, maxChars, suffix)
	if not wstr or wstr == L"" then
		return L""
	end
	if type(wstr) ~= "wstring" then
		wstr = W(tostring(wstr))
	end
	if not wstring or not wstring.len or not wstring.sub then
		return wstr
	end
	local len = wstring.len(wstr) or 0
	if len <= maxChars then
		return wstr
	end
	return wstring.sub(wstr, 1, maxChars) .. W(suffix or "..")
end

local function Utf8Truncate(str, maxChars, suffix)
	str = tostring(str or "")
	if str == "" then return "" end
	suffix = suffix or ".."
	local count = 0
	local bytePos = 1
	local len = #str
	while bytePos <= len do
		count = count + 1
		if count > maxChars then
			return string.sub(str, 1, bytePos - 1) .. suffix
		end
		local c = string.byte(str, bytePos)
		if c < 0x80 then
			bytePos = bytePos + 1
		elseif c < 0xE0 then
			bytePos = bytePos + 2
		elseif c < 0xF0 then
			bytePos = bytePos + 3
		else
			bytePos = bytePos + 4
		end
	end
	return str
end

----------------------------------------------------------------
-- 1. Curated 9-Category Sidebar Definition
--    Maps cleanly onto all working ActionData IDs & Groups
----------------------------------------------------------------
ActionsWindow.CATEGORIES = {
	{
		key   = "all",
		label = "★ すべて表示",
		short = "すべて",
		desc  = "登録可能なすべての行動アクションを表示・横断検索します",
	},
	{
		key   = "combat",
		label = "◆ 戦闘・基本",
		short = "戦闘・基本",
		desc  = "戦闘/平和切替・攻撃・包帯・手裏剣・ラスト操作・条件分岐IF・待機",
		priorityIds = {
			3, 5795, 16, 27, 28, 67, 68, 86, 87, 85, 26, 8, 9, 10, 5950, 1, 2, 5737, 5738,
		},
		groups = { 1, 2 },
	},
	{
		key   = "target",
		label = "◎ ターゲット",
		short = "ターゲット",
		desc  = "スマート照準(Filter対応)・カーソル対象指定・敵味方順送り・登録対象呼出",
		priorityIds = {
			5747, 5748,
			5202, 5201, 5204, 5200, 5205, 5203, 5209, 5211,
			17, 19, 20, 21, 90, 5700, 66, 55, 56, 11, 5206, 5207,
		},
		groups = { 5, 6, 7, 8 },
	},
	{
		key   = "pet",
		label = "● ペット・騎乗",
		short = "ペット・騎乗",
		desc  = "All Kill等のペット命令・厩舎コマンド・騎乗解除・マウント/ペットボール登録",
		priorityIds = {
			29, 33, 34, 31, 32, 30, 35, 36,
			91, 5120, 5121, 5122,
			5600, 5601, 5602, 5603, 5604, 5605,
		},
		groups = { 11, 10, 9 },
	},
	{
		key   = "speech",
		label = "■ 発言・制御",
		short = "発言・NPC・制御",
		desc  = "自由発言(Say/Yell/Whisper)・マクロ待機/IF・銀行/売買/ハウスコマンド",
		priorityIds = {
			4, 6, 7, 5, 57, 5795, 16,
			5100, 5107, 5102, 5103, 5101,
			5114, 5112, 5113, 5115,
			5117, 5118, 5106, 5116, 5104, 5105, 12, 13,
		},
		groups = { 14 },
	},
	{
		key   = "equip",
		label = "▲ 装備・特効",
		short = "装備・エージェント",
		desc  = "装備/解除・エージェント起動・部位別/特効アイコン付き装備登録・楽器登録",
		priorityIds = {
			1, 2, 85, 26, 5733, 5737, 5738,
			5707, 5708, 5709, 5710, 5711,
		},
		groups = { 4, 17, 18, 19, 20, 21, 22 },
	},
	{
		key   = "craft_virtue",
		label = "◇ 徳・生産・自枠",
		short = "徳・生産・自キャラ",
		desc  = "8つの徳の発動・生産ガンプ操作(前回作成/修理/溶かす/強化)・保険/称号メニュー",
		priorityIds = {
			58, 59, 60, 61, 62, 63, 64, 65,
			6006, 6004, 6005, 6003, 6002, 6001, 6000,
			5907, 5908, 5909, 5910, 5913, 5902,
		},
		groups = { 3, 23, 24 },
	},
	{
		key   = "utility",
		label = "▼ 窓・便利機能",
		short = "メニュー・便利機能",
		desc  = "各ウィンドウ開閉・トレハンナビ・OneOnレフリー・AFK/エンタメ・オブジェクトハンドル操作・死体/コンテナ一括閉鎖",
		priorityIds = {
			5750, 5751, 5704, 5706, 5707, 5749, 5743, 5791, 5792,
			15, 14, 83, 84, 5731, 5730, 5735,
			5006, 5011, 5007, 5009, 5010, 5001, 5015, 5014, 5013, 5002,
			5745, 5746, 89, 88,
		},
		groups = { 16, 15 },
	},
	{
		key   = "boat",
		label = "○ 操船・大砲",
		short = "操船・大砲",
		desc  = "船の操舵・微速移動・錨の上げ下ろし・航行開始・船追跡・大砲操作",
		priorityIds = {
			5156, 39, 42, 45, 46, 47, 50, 51, 52, 53, 54,
			5150, 5151, 5152, 5153, 5154, 5155,
		},
		groups = { 12, 13 },
	},
}

----------------------------------------------------------------
-- 2. Group Helpers & O(1) Lookup / Resolution Engine
----------------------------------------------------------------
local function EnsureActionInGroup(grpIdx, actId, insertAtTop)
	if not ActionsWindow.Groups or not ActionsWindow.Groups[grpIdx] then
		return
	end
	local idxList = ActionsWindow.Groups[grpIdx].index
	if type(idxList) ~= "table" then
		return
	end
	for i = #idxList, 1, -1 do
		if idxList[i] == actId then
			if insertAtTop and i ~= 1 then
				table.remove(idxList, i)
			else
				return
			end
		end
	end
	if insertAtTop then
		table.insert(idxList, 1, actId)
	else
		table.insert(idxList, actId)
	end
end

function ActionsWindow.RebuildLookupCache()
	local typeToId     = {}
	local typeToData   = {}
	local virtueToId   = {}
	local scriptCbToId = {}
	local dataTbl      = ActionsWindow.ActionData or {}
	local defMax       = tonumber(ActionsWindow.DefaultTypes) or 91
	local virtueType   = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_INVOKE_VIRTUE

	-- Pass 1: Index canonical built-in actions (1 .. DefaultTypes) first.
	-- Skip secondary speech aliases 53 ("Start") & 54 ("Continue") and 50 ("Furl Sail" if 49 exists, though 49 is hidden)
	-- Wait: ActionData[4] is canonical TYPE_SPEECH_SAY (i=4 < 53), and ActionData[49] has inActionWindow=false while [50] is active!
	for i = 1, defMax do
		local d = dataTbl[i]
		if d and d.type ~= nil then
			if virtueType and d.type == virtueType and d.invokeId ~= nil then
				virtueToId[tonumber(d.invokeId) or 0] = i
			end
			if typeToId[d.type] == nil and d.inActionWindow ~= false then
				typeToId[d.type]   = i
				typeToData[d.type] = d
			end
		end
	end

	-- Pass 1b: Fill any default types whose only entry had inActionWindow == false (e.g. hidden legacy types)
	for i = 1, defMax do
		local d = dataTbl[i]
		if d and d.type ~= nil and typeToId[d.type] == nil then
			typeToId[d.type]   = i
			typeToData[d.type] = d
		end
	end

	-- Pass 2: Index any remaining action types not covered by 1 .. DefaultTypes, plus exact script callbacks (4000+)
	for id, d in pairs(dataTbl) do
		if type(d) == "table" then
			if d.type ~= nil and typeToData[d.type] == nil then
				typeToData[d.type] = d
				if type(id) == "number" and id <= defMax and typeToId[d.type] == nil then
					typeToId[d.type] = id
				end
			end
			if type(id) == "number" and id >= 4000 and d.callback and d.callback ~= L"" then
				local cbNorm = string.lower((WToUtf8(d.callback) or ""):gsub("^%s+", ""):gsub("%s+$", ""))
				if cbNorm ~= "" and (scriptCbToId[cbNorm] == nil or id < scriptCbToId[cbNorm]) then
					scriptCbToId[cbNorm] = id
				end
			end
		end
	end

	ActionsWindow.TypeToIdMap           = typeToId
	ActionsWindow.TypeToDataMap         = typeToData
	ActionsWindow.VirtueToIdMap         = virtueToId
	ActionsWindow.ScriptCallbackToIdMap = scriptCbToId
end

function ActionsWindow.EnsureActionDataInitialized()
	if ActionsWindow.DataInitialized and ActionsWindow.ActionData and ActionsWindow.ActionData[4] then
		return
	end
	ActionsWindow.DataInitialized = true
	if BaseInitActionData then
		BaseInitActionData()
	end
	ActionsWindow.ApplyArtemisActionEnhancements()
end

----------------------------------------------------------------
-- Canonical C++ actionId calculator for DragSlotSetActionMouseClickData
-- and UserActionMacroAddNewAction
----------------------------------------------------------------
function ActionsWindow.ComputeCActionId(actionIndex, actionData)
	local idx = tonumber(actionIndex) or 0
	local ad  = actionData or (ActionsWindow.ActionData and ActionsWindow.ActionData[idx])
	if not ad then
		return (idx >= 4000) and idx or 0
	end
	local UA = SystemData and SystemData.UserAction
	if UA and ad.type == UA.TYPE_INVOKE_VIRTUE and ad.invokeId ~= nil then
		return tonumber(ad.invokeId) or 0
	end
	if idx >= 4000 or idx == 50 or idx == 53 or idx == 54 then
		return idx
	end
	return 0
end

----------------------------------------------------------------
-- Safe ActionData Resolver (Prevents ID < 4000 Collisions!)
-- Never mistakes C++ ID 51 (Say / All Kill) for ActionData[51] ("錨をおろす")
-- or ID 54 (Delay) for ActionData[54] ("Continue")!
----------------------------------------------------------------
function ActionsWindow.ResolveActionData(actionType, actionId, speechText)
	ActionsWindow.EnsureActionDataInitialized()
	local dataTbl = ActionsWindow.ActionData
	if not dataTbl then return nil, nil end

	local t  = tonumber(actionType) or 0
	local id = tonumber(actionId) or 0
	local UA = SystemData and SystemData.UserAction
	if not UA then return nil, nil end

	-- Non-catalog dynamic slot types (Spells, Skills, Items, Weapon/Racial Abilities, Macros)
	if t == UA.TYPE_SPELL
		or t == UA.TYPE_SKILL
		or t == UA.TYPE_USE_ITEM
		or t == UA.TYPE_USE_OBJECTTYPE
		or t == UA.TYPE_WEAPON_ABILITY
		or t == UA.TYPE_RACIAL_ABILITY
		or t == UA.TYPE_PLAYER_STATS
		or t == UA.TYPE_MACRO
		or t == UA.TYPE_MACRO_REFERENCE then
		return nil, nil
	end

	-- 1. Virtues: C++ stores invokeId (1..8) as actionId, NOT ActionData index (58..65)
	if t == UA.TYPE_INVOKE_VIRTUE then
		local vIdx = ActionsWindow.VirtueToIdMap and ActionsWindow.VirtueToIdMap[id]
		if vIdx and dataTbl[vIdx] then
			return dataTbl[vIdx], vIdx
		end
		if dataTbl[id] and dataTbl[id].type == UA.TYPE_INVOKE_VIRTUE then
			return dataTbl[id], id
		end
	end

	-- 2. Custom catalog actions (4000+): verify type compatibility when actionType is known
	if id >= 4000 then
		local d = dataTbl[id]
		if d and (t <= 0 or d.type == t) then
			return d, id
		end
	end

	-- 3. Special boat/nav sub-IDs < 4000 (ONLY 50, 53, 54 when type AND callback phrase match!)
	if id == 50 and t == UA.TYPE_BOAT_COMMAND_STOP and dataTbl[50] then
		return dataTbl[50], 50
	end
	if (id == 53 or id == 54) and t == UA.TYPE_SPEECH_SAY and dataTbl[id] then
		local expected = string.lower(WToUtf8(dataTbl[id].callback or L""))
		if speechText == nil then
			return dataTbl[id], id
		end
		local actual = string.lower(tostring(speechText or ""))
		if actual ~= "" and actual == expected then
			return dataTbl[id], id
		end
	end

	-- 3b. Imported C++ speech/command steps whose catalog ID (4000+) was not stored in C++ id (< 4000), matched by exact callback
	if speechText and speechText ~= "" and ActionsWindow.ScriptCallbackToIdMap then
		local cbNorm = string.lower(tostring(speechText):gsub("^%s+", ""):gsub("%s+$", ""))
		local matchedId = ActionsWindow.ScriptCallbackToIdMap[cbNorm]
		if matchedId and dataTbl[matchedId] and (t <= 0 or dataTbl[matchedId].type == t) then
			return dataTbl[matchedId], matchedId
		end
	end

	-- 4. All built-in C++ actions: ALWAYS resolve by actionType (NEVER by raw id < 4000!)
	if t > 0 then
		local d   = ActionsWindow.TypeToDataMap and ActionsWindow.TypeToDataMap[t]
		local cId = ActionsWindow.TypeToIdMap and ActionsWindow.TypeToIdMap[t]
		if d then
			return d, cId
		end
	end

	return nil, nil
end

----------------------------------------------------------------
-- 3. Japanese Localization, Search Keywords & Broken-Action Repairs
----------------------------------------------------------------
local ACTION_LOCALIZATION_OVERRIDES = {
	[1]   = { name = "アイテム装備登録 (Equip)", detail = "指定した装備品を一括装着するステップを登録します。", kw = "equip dress 装備 着替え" },
	[2]   = { name = "装備解除登録 (Unequip)", detail = "指定した部位の装備を外すステップを登録します。", kw = "unequip undress 装備解除 外す 脱ぐ" },
	[3]   = { name = "戦闘モードの切り替え", detail = "戦闘モード (War) と平和モード (Peace) を交互に切り替えます。", kw = "war peace toggle 戦闘 平和 切替", clearTid = true },
	[4]   = { name = "発言 (Say)", detail = "指定したセリフやペット命令（例: all kill, bank）を通常発言します。", kw = "say speech 発言 会話 チャット セリフ all kill", clearTid = true },
	[5]   = { name = "感情表現 (Emote)", detail = "指定したテキストを感情表現 (*...*) として発言します。", kw = "emote 感情表現 エモート", clearTid = true },
	[6]   = { name = "ささやき (Whisper)", detail = "隣接する相手にのみ聞こえる小声で発言します。", kw = "whisper ささやき 小声", clearTid = true },
	[7]   = { name = "叫ぶ (Yell)", detail = "広範囲に届く大声で発言します。", kw = "yell 叫ぶ シャウト 大声", clearTid = true },
	[16]  = { name = "待機 (Delay)", detail = "マクロ内で次のステップへ進む前に指定秒数（0.1〜60秒）待機します。", kw = "delay wait 待機 ウェイト 秒", clearTid = true },
	[27]  = { name = "戦闘モードへ移行 (War)", detail = "常に戦闘モード (War) に移行します。", kw = "war mode combat 戦闘モード", clearTid = true },
	[28]  = { name = "平和モードへ移行 (Peace)", detail = "常に平和モード (Peace / 非戦闘) に移行します。", kw = "peace mode 平和モード 非戦闘", clearTid = true },
	[29]  = { name = "ペット命令: All Kill (攻撃)", detail = "従えている全ペットに攻撃命令（All Kill）を出します。", kw = "all kill pet attack ペット 命令 総攻撃 アタック 殺せ", clearTid = true },
	[30]  = { name = "ペット命令: Come (呼ぶ)", detail = "従えている全ペットを自分の元へ呼び寄せます（All Come）。", kw = "all come pet ペット 命令 呼ぶ 来い", clearTid = true },
	[31]  = { name = "ペット命令: Follow (対象追従)", detail = "指定した対象を追従させます（All Follow）。", kw = "all follow pet ペット 命令 追従", clearTid = true },
	[32]  = { name = "ペット命令: Follow Me (自分追従)", detail = "全ペットを自分に追従させます（All Follow Me）。", kw = "all follow me pet ペット 命令 追従 ついてこい", clearTid = true },
	[33]  = { name = "ペット命令: Guard (対象護衛)", detail = "指定した対象を護衛させます（All Guard）。", kw = "all guard pet ペット 命令 ガード 護衛", clearTid = true },
	[34]  = { name = "ペット命令: Guard Me (自分護衛)", detail = "全ペットに自分を護衛させます（All Guard Me）。", kw = "all guard me pet ペット 命令 ガード 護衛 守れ", clearTid = true },
	[35]  = { name = "ペット命令: Stay (その場待機)", detail = "全ペットをその場に待機させます（All Stay）。", kw = "all stay pet ペット 命令 待て 待機", clearTid = true },
	[36]  = { name = "ペット命令: Stop (行動停止)", detail = "全ペットの現在の行動を停止させます（All Stop）。", kw = "all stop pet ペット 命令 止まれ 停止 ストップ", clearTid = true },
	[50]  = { name = "操船: 帆をたたむ (Furl Sail)", detail = "船の航行を停止します（Furl Sail）。", kw = "furl sail stop boat ship 船 停止 帆", clearTid = true },
	[51]  = { name = "操船: 錨をおろす (Drop Anchor)", detail = "船の錨（いかり）をおろして停泊します。", kw = "drop anchor boat ship 船 錨 いかり おろす", clearTid = true },
	[52]  = { name = "操船: 錨をあげる (Raise Anchor)", detail = "船の錨（いかり）をあげて出航可能にします。", kw = "raise anchor boat ship 船 錨 いかり あげる", clearTid = true },
	[53]  = { name = "操船: 航行開始 (Start)", detail = "海図ルートに沿って自動航行を開始します（Start）。", kw = "start boat nav 船 航行 開始", clearTid = true },
	[54]  = { name = "操船: 航行再開 (Continue)", detail = "一時停止した海図ルート航行を再開します（Continue）。", kw = "continue boat nav 船 航行 再開", clearTid = true },
	[57]  = { name = "スクリプト / コマンド実行", detail = "上級者向けのユーザーコマンドや script 関数を実行します。", kw = "user command script スクリプト コマンド", clearTid = true },
	[86]  = { name = "自分に包帯を巻く", detail = "バックパック内の包帯を自分自身に即座に使用します。", kw = "bandage self heal 包帯 自分 回復 治療", clearTid = true },
	[87]  = { name = "選択ターゲットに包帯", detail = "バックパック内の包帯を現在のターゲットに使用します。", kw = "bandage target heal 包帯 ターゲット 回復 ペット", clearTid = true },
	[91]  = { name = "騎乗解除 (Dismount)", detail = "現在騎乗しているマウント・乗り物から即座に降ります。", kw = "dismount mount 馬 騎乗 降りる 下馬", clearTid = true },
	[5100] = { name = "銀行を開く (Bank)", detail = "銀行員の前で『Bank』と発言し、バンクボックスを開きます。", kw = "bank 銀行 バンク 倉庫", clearTid = true },
	[5101] = { name = "ガードを呼ぶ (Guards)", detail = "街中で衛兵（Guards）に助けを求めます。", kw = "guards help ガード 衛兵", clearTid = true },
	[5102] = { name = "ベンダー購入 (Vendor Buy)", detail = "NPCベンダーからアイテムを購入する画面を開きます。", kw = "vendor buy ベンダー 購入 買い物 店", clearTid = true },
	[5103] = { name = "ベンダー売却 (Vendor Sell)", detail = "NPCベンダーへアイテムを売却する画面を開きます。", kw = "vendor sell ベンダー 売却 売る 店", clearTid = true },
	[5104] = { name = "魔法陣転送: Recsu (→パプア)", detail = "ムーングロウ魔法屋の五芒星の上で唱えるとパプアへ転送します。", kw = "recsu moonglow papua ムングロ パプア 転送", clearTid = true },
	[5105] = { name = "魔法陣転送: Recdu (→ムングロ)", detail = "パプア魔法屋の五芒星の上で唱えるとムーングロウへ転送します。", kw = "recdu papua moonglow パプア ムングロ 転送", clearTid = true },
	[5106] = { name = "殺人カウント確認 (Sins)", detail = "『I must consider my sins』と発言し、殺人カウントを確認します。", kw = "sins murder 赤ネーム 殺人 カウント 罪", clearTid = true },
	[5107] = { name = "銀行残高確認 (Balance)", detail = "銀行員に『Balance』と尋ねて総資産ゴールドを確認します。", kw = "balance bank gold 残高 銀行 ゴールド", clearTid = true },
	[5112] = { name = "ハウス: セキュア設定 (Secure)", detail = "自宅内のコンテナをセキュア保管箱として固定します。", kw = "secure house 家 ハウス セキュア", clearTid = true },
	[5113] = { name = "ハウス: 固定解除 (Release)", detail = "自宅内のロックダウン・セキュア状態を解除します。", kw = "release house 家 ハウス リリース 解除", clearTid = true },
	[5114] = { name = "ハウス: ロックダウン (Lock Down)", detail = "自宅内のアイテムを床や内装として固定（ロックダウン）します。", kw = "lock down lockdown house 家 ハウス ロックダウン 内装", clearTid = true },
	[5115] = { name = "ハウス: ゴミ箱設置 (Trash Barrel)", detail = "自宅内にアイテム廃棄用のゴミ箱を設置します。", kw = "trash barrel house 家 ハウス ゴミ箱", clearTid = true },
	[5116] = { name = "街のニュース確認 (News)", detail = "タウンクライヤーや酒場主人に『News』と尋ねます。", kw = "news town crier ニュース 噂", clearTid = true },
	[5117] = { name = "大口/小口注文書を要求 (BOD)", detail = "現在のターゲットの生産NPCから注文書（BOD）を受け取ります。", kw = "bod bulk order 注文書 バルク 要求", clearTid = true },
	[5118] = { name = "注文書NPCへ賄賂を渡す (Bribe)", detail = "現在のターゲットの生産NPCへ注文書アップグレードの賄賂を渡します。", kw = "bribe bod 賄賂 バルク 注文書", clearTid = true },
	[5120] = { name = "厩舎: ペットを預ける (Stable)", detail = "獣医・厩舎番に『Stable』と伝えてペットを預けます。", kw = "stable pet 厩舎 預ける ペット", clearTid = true },
	[5121] = { name = "厩舎: ペット引出 (Claim Pet)", detail = "厩舎から預けているペットを引き出します（Claim Pet）。", kw = "claim pet stable 厩舎 引き出す ペット", clearTid = true },
	[5122] = { name = "厩舎: 預かり枠確認 (Stablecount)", detail = "厩舎の現在の預かり頭数・上限を確認します。", kw = "stablecount stable 厩舎 頭数 枠 ペット", clearTid = true },
	[5150] = { name = "操船: 微速前進 (Slow Forward)", detail = "船をゆっくり前進させます（Slow Forward）。", kw = "slow forward boat 船 微速 前進", clearTid = true },
	[5151] = { name = "操船: 1マス前進 (Forward One)", detail = "船を1タイルだけ前進させます（Forward One）。", kw = "forward one boat 船 1マス 前進", clearTid = true },
	[5152] = { name = "操船: 微速後退 (Slow Back)", detail = "船をゆっくり後退させます（Slow Back）。", kw = "slow back boat 船 微速 後退", clearTid = true },
	[5153] = { name = "操船: 1マス後退 (Back One)", detail = "船を1タイルだけ後退させます（Back One）。", kw = "back one boat 船 1マス 後退", clearTid = true },
	[5154] = { name = "操船: 船追跡を開始 (Start Tracking)", detail = "周囲の船の追跡を開始します（Start Tracking）。", kw = "start tracking boat 船 追跡 開始", clearTid = true },
	[5155] = { name = "操船: 船追跡を停止 (Stop Tracking)", detail = "他の船の追跡と海図マーカー表示を停止します。", kw = "stop tracking boat 船 追跡 停止", clearTid = true },
	[5156] = { name = "操船コントローラー起動", detail = "操船・移動操作パネルを開きます（小型船の場合は対象を指定して乗船・下船）。", kw = "boat control 操船 船 コントロール", clearTid = true },
	[5206] = { name = "開いた袋の先頭アイテム照準", detail = "最後に開いたコンテナ内の先頭アイテムへカーソルターゲットを当てます。", kw = "first container object コンテナ 先頭 ターゲット", clearTid = true },
	[5207] = { name = "指定種類のアイテムを使用/照準", detail = "配置時に指定した種類（Type）のアイテムを使用、またはカーソル出現時に照準します。", kw = "target type object アイテム 種類 指定 使用", clearTid = true },
	[5700] = { name = "照準キャンセル (Cancel Target)", detail = "現在出ているターゲットカーソルをキャンセルします。", kw = "cancel target cursor 照準 ターゲット キャンセル 解除", clearTid = true },
	[5720] = { name = "樹木の葉透過切替 (Foliage)", detail = "森の木々の葉の表示・非表示を切り替えます。", kw = "foliage tree 木 葉 透過 切替", clearTid = true },
	[5722] = { name = "旧式コンテナ表示切替", detail = "コンテナのレガシー表示モードを切り替えます。", kw = "legacy container 旧式 コンテナ", clearTid = true },
	[5724] = { name = "マスター音声 ON/OFF", detail = "ゲーム全体のサウンドのミュート状態を切り替えます。", kw = "sound mute 音 サウンド ミュート", clearTid = true },
	[5725] = { name = "効果音 (SE) ON/OFF", detail = "効果音（サウンドエフェクト）の有効・無効を切り替えます。", kw = "sound effects se 効果音", clearTid = true },
	[5726] = { name = "BGM 音楽 ON/OFF", detail = "BGM（音楽）の有効・無効を切り替えます。", kw = "music bgm 音楽", clearTid = true },
	[5727] = { name = "足音 ON/OFF", detail = "移動時の足音の有効・無効を切り替えます。", kw = "footsteps 足音", clearTid = true },
	[5730] = { name = "全コンテナを一括で閉じる", detail = "バックパック以外の開いているコンテナをすべて閉じます。", kw = "close all containers コンテナ 袋 閉じる 一括", clearTid = true },
	[5731] = { name = "開いている死体を一括で閉じる", detail = "画面上に開いているすべての死体コンテナを閉じます。", kw = "close all corpses 死体 棺桶 閉じる 一括", clearTid = true },
	[5732] = { name = "荷物整理エージェント実行", detail = "Artemis エージェントの整理（Organizer）を実行します。", kw = "organizer agent 整理 エージェント", clearTid = true },
	[5733] = { name = "全身装備解除 (Undress)", detail = "装着中の装備を外してバックパックへ戻します。", kw = "undress agent 装備解除 脱ぐ 着替え", clearTid = true },
	[5735] = { name = "全HPバーを一括で閉じる", detail = "画面上のモバイルHPバーをすべて閉じます。", kw = "close all healthbars hpバー 閉じる 一括", clearTid = true },
	[5736] = { name = "エセリアル騎乗動物を登録使用", detail = "配置時に指定したエセリアル騎乗動物（スタチュー）を使用します。", kw = "ethereal mount エセリアル 騎乗 馬", clearTid = true },
	[5737] = { name = "掴んでいる装備を装着 (Dress)", detail = "カーソルでドラッグ中の装備品をそのまま自キャラに装着します。", kw = "dress holding equip 掴む ドラッグ 装着", clearTid = true },
	[5738] = { name = "掴んでいる物を足元に置く", detail = "カーソルでドラッグ中のアイテムを自分の足元へドロップします。", kw = "drop holding 掴む ドラッグ 足元 置く 捨てる", clearTid = true },
	[5744] = { name = "対象のHPバーを引き出す", detail = "指定した対象のステータスバー（HPバー）を取り出して表示します。", kw = "get healthbar pull bar hpバー 引き出す", clearTid = true },
	[5745] = { name = "対象の Type ID を調べる", detail = "指定したアイテムやモバイルの Object Type ID をシステムログに表示します。", kw = "get type id objectid 調べる 調査", clearTid = true },
	[5746] = { name = "対象の Hue (色番号) を調べる", detail = "指定した対象の Hue ID（色番号）をシステムログに表示します。", kw = "get hue id color 色番号 カラー 調べる", clearTid = true },
	[5950] = { name = "手裏剣を装填 (Load Shuriken)", detail = "バックパック内の手裏剣を忍者ベルトへ装填します。", kw = "load shuriken shurikens ninja 手裏剣 装填 忍者 ベルト", clearTid = true },
	[6000] = { name = "錬成: 魔力抽出 (Unravel)", detail = "錬成メニューを開かずにマジック品から直接レリック等を抽出します。", kw = "unravel imbue 錬成 抽出 溶かす レリック", clearTid = true },
	[6001] = { name = "錬成: 前回と同じ錬成 (Imbue Last)", detail = "直前に行った錬成内容で対象アイテムを再錬成します。", kw = "imbue last 錬成 前回 再錬成", clearTid = true },
	[6002] = { name = "生産: ガーゴイル変成 (Alter)", detail = "手持ちの生産道具を使って装備をガーゴイル用へ変成（Alter）します。", kw = "alter craft 変成 ガーゴイル 生産", clearTid = true },
	[6003] = { name = "生産: 素材強化 (Enhance)", detail = "手持ちの生産道具と特殊素材で装備品を強化（Enhance）します。", kw = "enhance craft 素材 強化 生産", clearTid = true },
	[6004] = { name = "生産: アイテム修理 (Repair)", detail = "手持ちの生産道具を使って損傷した装備品を修理します。", kw = "repair craft 修理 直す 生産", clearTid = true },
	[6005] = { name = "生産: 溶かす / 裁断 (Smelt)", detail = "金属製品を溶かしてインゴットに戻すか、布・革製品をハサミ等で解体します。", kw = "smelt cut craft 溶かす 解体 インゴット 生産", clearTid = true },
	[6006] = { name = "生産: 前回と同じ物を作成 (Make Last)", detail = "生産ツールを使用して直前に作成したアイテムをもう一度作成します。", kw = "make last craft 前回 作成 生産 リピート", clearTid = true },
}

function ActionsWindow.GetDisplayTitleW(actionIndex, actionData)
	local d = actionData or (ActionsWindow.ActionData and ActionsWindow.ActionData[actionIndex])
	if not d then return L"" end
	if d.nameTid and d.nameTid ~= 0 and GetStringFromTid then
		local ws = GetStringFromTid(d.nameTid)
		if ws and ws ~= L"" then
			return ws
		end
	end
	if d.nameString and d.nameString ~= L"" then
		return (type(d.nameString) == "wstring") and d.nameString or W(tostring(d.nameString))
	end
	return W(string.format("アクション #%d", tonumber(actionIndex) or 0))
end

function ActionsWindow.GetDisplayDetailW(actionIndex, actionData)
	local d = actionData or (ActionsWindow.ActionData and ActionsWindow.ActionData[actionIndex])
	if not d then return L"" end
	if d.detailTid and d.detailTid ~= 0 and GetStringFromTid then
		local ws = GetStringFromTid(d.detailTid)
		if ws and ws ~= L"" then
			return ws
		end
	end
	if d.detailString and d.detailString ~= L"" then
		return (type(d.detailString) == "wstring") and d.detailString or W(tostring(d.detailString))
	end
	return L""
end

function ActionsWindow.GetDisplayTitleUtf8(actionIndex, actionData)
	local ws = ActionsWindow.GetDisplayTitleW(actionIndex, actionData)
	local s  = (WToUtf8(ws) or ""):gsub("[\r\n]+", ""):gsub("%s+", " ")
	if s ~= "" then
		return s
	end
	return string.format("アクション #%d", tonumber(actionIndex) or 0)
end

function ActionsWindow.GetDisplayDetailUtf8(actionIndex, actionData)
	local ws = ActionsWindow.GetDisplayDetailW(actionIndex, actionData)
	return WToUtf8(ws)
end

function ActionsWindow.GetActionSubLabelUtf8(actionIndex, actionData)
	local idx = tonumber(actionIndex) or 0
	local d   = actionData or (ActionsWindow.ActionData and ActionsWindow.ActionData[idx])
	if not d then return "" end
	local UA  = SystemData and SystemData.UserAction

	if idx == 5795 then
		return "マクロ専用: 最大2段 IF/ELSE 分岐"
	elseif UA and d.type == UA.TYPE_DELAY then
		return "マクロ待機時間 (0.1〜60.0秒)"
	elseif Artemis and Artemis.SmartTarget and Artemis.SmartTarget.IsFilterableActionId and Artemis.SmartTarget.IsFilterableActionId(idx) then
		return "スマート照準 [右クリックで設定]"
	elseif d.callback and d.callback ~= L"" then
		local cbStr = WToUtf8(d.callback)
		if string.find(cbStr, "^script ") then
			return "即時コマンド / スクリプト"
		else
			return "定型発言: \"" .. Utf8Truncate(cbStr, 20, "..") .. "\""
		end
	elseif UA and (d.type == UA.TYPE_SPEECH_SAY or d.type == UA.TYPE_SPEECH_EMOTE or d.type == UA.TYPE_SPEECH_WHISPER or d.type == UA.TYPE_SPEECH_YELL or d.type == UA.TYPE_SPEECH_USER_COMMAND) then
		if idx == 5207 or (idx >= 5500 and idx < 5700) or (idx >= 5800 and idx < 5900) or idx == 5156 or idx == 5736 then
			return "配置時に対象をクリック登録"
		end
		return "自由入力 [配置時に内容設定]"
	elseif UA and (d.type == UA.TYPE_EQUIP_ITEMS or d.type == UA.TYPE_UNEQUIP_ITEMS or d.type == UA.TYPE_ARM_DISARM or d.type == UA.TYPE_TARGET_BY_RESOURCE or d.type == UA.TYPE_TARGET_BY_OBJECT_ID) then
		return "詳細設定アクション"
	elseif UA and d.type == UA.TYPE_INVOKE_VIRTUE then
		return "徳の発動アクション"
	elseif idx >= 29 and idx <= 36 then
		return "ペット一斉命令 (C++標準)"
	elseif idx >= 37 and idx <= 52 then
		return "操船コマンド (C++標準)"
	end
	return "標準アクション"
end

function ActionsWindow.ApplyArtemisActionEnhancements()
	if not ActionsWindow.ActionData then
		return
	end

	-- 1. Configure "戦闘モードの切り替え" (Action 3: TYPE_TOGGLE_WAR_MODE)
	local toggleWarType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_TOGGLE_WAR_MODE) or 60
	local cur3 = ActionsWindow.ActionData[3] or {}
	ActionsWindow.ActionData[3] = {
		type           = cur3.type or toggleWarType,
		inActionWindow = true,
		iconId         = (tonumber(cur3.iconId) and tonumber(cur3.iconId) > 0) and tonumber(cur3.iconId) or 635,
		nameTid        = nil,
		detailTid      = nil,
		nameString     = W("戦闘モードの切り替え"),
		detailString   = W("戦闘モード (War) と平和モード (Peace) を交互に切り替えます。"),
	}

	if Actions and not Actions.ToggleWarMode then
		function Actions.ToggleWarMode()
			if UserActionToggleWarMode then
				UserActionToggleWarMode()
			elseif BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.USER_ACTION_TOGGLE_WAR_MODE then
				BroadcastEvent(SystemData.Events.USER_ACTION_TOGGLE_WAR_MODE)
			end
		end
	end

	-- 2. Register Artemis custom module actions if initialized
	if Artemis then
		if Artemis.SmartTarget and Artemis.SmartTarget.RegisterActionData then
			pcall(Artemis.SmartTarget.RegisterActionData)
		end
		if Artemis.AFK and Artemis.AFK.RegisterActionData then
			pcall(Artemis.AFK.RegisterActionData)
		end
		if Artemis.Entertainment and Artemis.Entertainment.RegisterActionData then
			pcall(Artemis.Entertainment.RegisterActionData)
		end
		if Artemis.Agents and Artemis.Agents.RegisterActionData then
			pcall(Artemis.Agents.RegisterActionData)
		end
		if Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.RegisterActionData then
			pcall(Artemis.TreasureHuntNavi.RegisterActionData)
		end
		if Artemis.OneOnReferee and Artemis.OneOnReferee.RegisterActionData then
			pcall(Artemis.OneOnReferee.RegisterActionData)
		end
	end

	-- 3. Place "戦闘モードの切り替え" (Action 3) at the top of Combat & Items/Abilities
	EnsureActionInGroup(2, 3, true)
	EnsureActionInGroup(1, 3, true)
	EnsureActionInGroup(16, 3, false)

	-- 4. Ensure the 8 consolidated SmartTarget actions are in Group 6 in exact order
	local targetActionOrder = { 5202, 5201, 5204, 5200, 5205, 5203, 5209, 5211 }
	for i = #targetActionOrder, 1, -1 do
		EnsureActionInGroup(6, targetActionOrder[i], true)
	end

	-- 5. Enhance ObjectHandle shortcut actions in Group 15
	local speechCmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 56
	if ActionsWindow.ActionData[5743] then
		ActionsWindow.ActionData[5743].nameTid      = nil
		ActionsWindow.ActionData[5743].nameString   = W("オブジェクトハンドル設定メニュー")
		ActionsWindow.ActionData[5743].detailString = W("オブジェクトハンドルの対象切替・ピン留め・透明度・開封死体チェック設定メニューを開きます。")
	end
	ActionsWindow.ActionData[5791] = {
		type           = speechCmdType,
		inActionWindow = true,
		iconId         = 718,
		nameString     = W("オブジェクトハンドル固定(Pin)切替"),
		detailString   = W("Ctrl+Shift を離してもオブジェクトハンドルを維持するピン留め固定表示の ON / OFF を切り替えます。"),
		callback       = L"script ObjectHandleWindow.TogglePin()",
	}
	ActionsWindow.ActionData[5792] = {
		type           = speechCmdType,
		inActionWindow = true,
		iconId         = 718,
		nameString     = W("オブジェクトハンドル対象順送り"),
		detailString   = W("オブジェクトハンドルの抽出対象（すべて → 死体のみ → アイテムのみ → モバイルのみ）をワンタッチで順送りします。"),
		callback       = L"script ObjectHandleWindow.CycleFilterPreset()",
	}
	EnsureActionInGroup(15, 5791, false)
	EnsureActionInGroup(15, 5792, false)

	-- Ensure anchors (51, 52) are also reachable in Boat group (Group 12)
	EnsureActionInGroup(12, 51, false)
	EnsureActionInGroup(12, 52, false)

	-- Hide broken/unimplemented 5123 (Actions.AllRelease does not exist in Source/Actions.lua)
	if ActionsWindow.ActionData[5123] then
		ActionsWindow.ActionData[5123].inActionWindow = false
	end

	-- 6. Apply Japanese titles, detailed descriptions & bilingual search keywords
	for actId, ov in pairs(ACTION_LOCALIZATION_OVERRIDES) do
		local d = ActionsWindow.ActionData[actId]
		if d then
			if ov.clearTid then
				d.nameTid   = nil
				d.detailTid = nil
			end
			if ov.name then
				d.nameString = W(ov.name)
			end
			if ov.detail then
				d.detailString = W(ov.detail)
			end
			if ov.kw then
				d.searchKeywords = ov.kw
			end
		end
	end

	-- 7. Rebuild O(1) lookup caches & precompute lowercase search blob
	ActionsWindow.RebuildLookupCache()
	for id, d in pairs(ActionsWindow.ActionData) do
		if type(d) == "table" and d.inActionWindow == true then
			local tStr = ActionsWindow.GetDisplayTitleUtf8(id, d)
			local dStr = ActionsWindow.GetDisplayDetailUtf8(id, d)
			local cbStr = d.callback and WToUtf8(d.callback) or ""
			local kwStr = d.searchKeywords or ""
			d._searchBlob = string.lower(table.concat({ tostring(id), tStr, dStr, cbStr, kwStr }, " "))
		end
	end
end

----------------------------------------------------------------
-- 4. Artemis Window-Toggle & Actions.* Bridges (Source/Actions.lua untouched)
----------------------------------------------------------------
if not ToggleWindowByName then
	function ToggleWindowByName(wndName, btnName, toggleFunction, onOpenFunction, onCloseFunction)
		if not wndName then return end
		if not DoesWindowNameExist(wndName) then
			pcall(CreateWindow, wndName, false)
		end
		if not DoesWindowNameExist(wndName) then return end
		local showing = not WindowGetShowing(wndName)
		WindowSetShowing(wndName, showing)
		if btnName and btnName ~= "" and DoesWindowNameExist(btnName) then
			ButtonSetPressedFlag(btnName, showing)
		end
		if showing and onOpenFunction then
			pcall(onOpenFunction)
		elseif not showing and onCloseFunction then
			pcall(onCloseFunction)
		end
	end
end

GumpsParsing = GumpsParsing or { ParsedGumps = {}, PressButton = function() end }
ScreenPet = ScreenPet or { ToggleEnabled = function() end }
ItemPropInspector = ItemPropInspector or { StartTarget = function() end }
LootFilter = LootFilter or {
	ToggleWindow = function()
		if Artemis and Artemis.ContainerManager and Artemis.ContainerManager.PromptAddLootKeyword then
			Artemis.ContainerManager.PromptAddLootKeyword()
		end
	end
}

Actions = Actions or {}

function Actions.ToggleActions()
	ActionsWindow.Toggle()
end

function Actions.ToggleActionsWindow()
	ActionsWindow.Toggle()
end

function Actions.ToggleUserSettings()
	if Interface and Interface.ReloadSettings then
		pcall(Interface.ReloadSettings)
	end
	if Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.Toggle then
		Artemis.SettingsMenu.Toggle()
	else
		ToggleWindowByName("SettingsWindow", "", nil)
	end
end

function Actions.ToggleMainMenu()
	if MainMenuWindow and MainMenuWindow.notnow then
		MainMenuWindow.notnow = nil
		return
	end
	if Artemis and Artemis.MainMenu and Artemis.MainMenu.Toggle then
		Artemis.MainMenu.Toggle()
	elseif DoesWindowNameExist("MainMenuWindow") then
		WindowSetShowing("MainMenuWindow", not WindowGetShowing("MainMenuWindow"))
	else
		BroadcastEvent(SystemData.Events.REQUEST_OPEN_HELP_MENU)
	end
end

function Actions.ToggleInventoryWindow()
	if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		DragSlotDropObjectToObject(WindowData.PlayerStatus.PlayerId)
		return
	end
	if Artemis and Artemis.ContainerManager and Artemis.ContainerManager.ToggleBackpack then
		Artemis.ContainerManager.ToggleBackpack()
		return
	end
	local bpSlot = WindowData.PlayerEquipmentSlot and WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
	local objectId = bpSlot and bpSlot.objectId
	if objectId and objectId ~= 0 then
		UserActionUseItem(objectId, false)
	end
end

function Actions.ToggleMapWindow()
	if Artemis and Artemis.MapManager and Artemis.MapManager.ToggleMap then
		Artemis.MapManager.ToggleMap()
		return
	end
	if MapWindow and MapCommon and MapWindow.ActivateMap then
		if SystemData.Settings.Interface.mapMode ~= MapCommon.MAP_ATLAS then
			MapWindow.ActivateMap()
		else
			MapWindow.CloseMap()
		end
	end
end

function Actions.ToggleGuildWindow()
	local gumpID = nil
	local gType = nil
	if GumpsParsing and GumpsParsing.ParsedGumps then
		for k, v in pairs(GumpsParsing.ParsedGumps) do
			if v == "GuildMenu" or v == "GuildMenuMyGuild" or v == "GuildMenuDiplomacy" or v == "GuildMenuRoster" or v == "GuildMenuAdvSearch" or v == "GuildMenuPlayerDetails" or v == "GuildMenuRelationship" or v == "GuildMenuWar" then
				gumpID = k
				gType = v
				break
			end
		end
	end
	if not gumpID then
		BroadcastEvent(SystemData.Events.REQUEST_OPEN_GUILD_WINDOW)
	elseif GumpData and GumpData.Gumps and GumpData.Gumps[gumpID] then
		if gType == "GuildMenuCreate" then
			GumpsParsing.PressButton(gumpID, 2)
		else
			GenericGumpOnRClicked(WindowGetId(GumpData.Gumps[gumpID].windowName))
		end
	end
end

function Actions.ToggleChatWindow()
	if not DoesWindowNameExist("ChannelWindow") then
		pcall(CreateWindow, "ChannelWindow", true)
	else
		DestroyWindow("ChannelWindow")
	end
end

function Actions.ToggleSkillsWindow()
	if SkillsWindow and SkillsWindow.ToggleSkillsWindow then
		SkillsWindow.ToggleSkillsWindow()
	else
		ToggleWindowByName("SkillsWindow", "", nil)
	end
end

function Actions.ToggleVirtuesWindow()
	local gumpID = nil
	if GumpsParsing and GumpsParsing.ParsedGumps then
		for k, v in pairs(GumpsParsing.ParsedGumps) do
			if v == "Virtues" then
				gumpID = k
			end
		end
	end
	if not gumpID then
		BroadcastEvent(SystemData.Events.REQUEST_OPEN_VIRTUES_LIST)
	else
		GumpsParsing.PressButton(gumpID, 2)
	end
end

function Actions.ToggleQuestWindow()
	local gumpID = nil
	if GumpsParsing and GumpsParsing.ParsedGumps then
		for k, v in pairs(GumpsParsing.ParsedGumps) do
			if v == "QuestLog" then
				gumpID = k
			end
		end
	end
	if not gumpID then
		BroadcastEvent(SystemData.Events.REQUEST_OPEN_QUEST_LOG)
	else
		GumpsParsing.PressButton(gumpID, 1)
	end
end

function Actions.ToggleHelpWindow()
	local gumpID = nil
	if GumpsParsing and GumpsParsing.ParsedGumps then
		for k, v in pairs(GumpsParsing.ParsedGumps) do
			if v == "HelpMenu" then
				gumpID = k
			end
		end
	end
	if not gumpID then
		BroadcastEvent(SystemData.Events.REQUEST_OPEN_HELP_MENU)
	elseif GumpData and GumpData.Gumps and GumpData.Gumps[gumpID] then
		GenericGumpOnRClicked(WindowGetId(GumpData.Gumps[gumpID].windowName))
	end
end

function Actions.TogglePaperdollWindow()
	if Artemis and Artemis.Paperdoll and Artemis.Paperdoll.TogglePlayerPaperdoll then
		Artemis.Paperdoll.TogglePlayerPaperdoll()
		return
	end
	local playerId = WindowData.PlayerStatus.PlayerId
	if playerId and playerId ~= 0 then
		UserActionUseItem(playerId, true)
	end
end

function Actions.ToggleCharacterAbilities()
	if CharacterAbilities and CharacterAbilities.Toggle then
		CharacterAbilities.Toggle()
	else
		ToggleWindowByName("CharacterAbilities", "", nil)
	end
end

-- Bridge legacy Organizer / Undress actions to Artemis AgentManager when Organizer is absent
if Actions.MassOrganizerStart and not Actions._ArtemisWrappedOrganizer then
	Actions._ArtemisWrappedOrganizer = true
	local origMassOrg = Actions.MassOrganizerStart
	Actions.MassOrganizerStart = function(...)
		if Organizer then
			return origMassOrg(...)
		elseif Artemis and Artemis.Agents then
			if Artemis.Agents.RunOrganizer then
				return Artemis.Agents.RunOrganizer()
			elseif Artemis.Agents.ToggleWindow then
				return Artemis.Agents.ToggleWindow("organizer")
			end
		end
	end
end

if Actions.UndressMe and not Actions._ArtemisWrappedUndress then
	Actions._ArtemisWrappedUndress = true
	local origUndress = Actions.UndressMe
	Actions.UndressMe = function(...)
		if Organizer then
			return origUndress(...)
		elseif Artemis and Artemis.Agents then
			if Artemis.Agents.UnequipAll then
				return Artemis.Agents.UnequipAll()
			elseif Artemis.Agents.ToggleWindow then
				return Artemis.Agents.ToggleWindow("dress")
			end
		end
	end
end

-- Sync MacroStudio whenever TargetMount / TargetPetball / TargetType finishes configuring a macro sub-step
local function WrapTargetPickerCallback(fnName)
	local origFn = Actions and Actions[fnName]
	if type(origFn) ~= "function" or Actions["_ArtemisWrapped_" .. fnName] then
		return
	end
	Actions["_ArtemisWrapped_" .. fnName] = true
	Actions[fnName] = function(...)
		local req = Actions.ActionEditRequest
		local hbId   = req and tonumber(req.HotbarId) or 0
		local mIdx   = req and tonumber(req.ItemIndex) or 0
		local subIdx = req and tonumber(req.SubIndex) or 0
		local res = origFn(...)
		if hbId > 0 and mIdx > 0 and subIdx > 0 and MacroEditWindow and MacroEditWindow.UpdateMacroActionList then
			pcall(MacroEditWindow.UpdateMacroActionList, "ActionEditMacro", hbId, mIdx)
		end
		return res
	end
end

WrapTargetPickerCallback("MountRequestTargetInfoReceived")
WrapTargetPickerCallback("PetballRequestTargetInfoReceived")
WrapTargetPickerCallback("TypeRequestTargetInfoReceived")

----------------------------------------------------------------
-- 5. Public Catalog Lookup API (O(1))
----------------------------------------------------------------
function ActionsWindow.InitActionData()
	ActionsWindow.DataInitialized = false
	ActionsWindow.EnsureActionDataInitialized()
end

function ActionsWindow.GetActionDataForID(actionId)
	ActionsWindow.EnsureActionDataInitialized()
	if not actionId or not ActionsWindow.ActionData then
		return nil
	end
	return ActionsWindow.ActionData[actionId]
end

function ActionsWindow.GetActionDataForType(actionType)
	ActionsWindow.EnsureActionDataInitialized()
	if not actionType or not ActionsWindow.ActionData then
		return nil
	end
	local cached = ActionsWindow.TypeToDataMap and ActionsWindow.TypeToDataMap[actionType]
	if cached then
		return cached
	end
	ActionsWindow.RebuildLookupCache()
	return ActionsWindow.TypeToDataMap and ActionsWindow.TypeToDataMap[actionType] or nil
end

function ActionsWindow.GetIdByType(actionType)
	ActionsWindow.EnsureActionDataInitialized()
	if not ActionsWindow.isAction or not ActionsWindow.isAction(actionType) then
		return nil
	end
	local cachedId = ActionsWindow.TypeToIdMap and ActionsWindow.TypeToIdMap[actionType]
	if cachedId ~= nil then
		return cachedId
	end
	ActionsWindow.RebuildLookupCache()
	return ActionsWindow.TypeToIdMap and ActionsWindow.TypeToIdMap[actionType] or nil
end

function ActionsWindow.CustomEdit(actionId, actionType)
	local id = tonumber(actionId) or 0
	if id >= 5000 then
		return true
	end
	local UA = SystemData and SystemData.UserAction
	if id == 50 and (not actionType or (UA and actionType == UA.TYPE_BOAT_COMMAND_STOP)) then
		return true
	end
	if (id == 53 or id == 54) and (not actionType or (UA and actionType == UA.TYPE_SPEECH_SAY)) then
		return true
	end
	return false
end

----------------------------------------------------------------
-- 6. Drag Tracking & Consumption Bridge for MacroStudio / Hotbar
----------------------------------------------------------------
function ActionsWindow.RecordDraggedAction(actionIndex, actionData, cActionId)
	if not actionData then return end
	ActionsWindow.LastDraggedAction = {
		index     = tonumber(actionIndex) or 0,
		type      = tonumber(actionData.type) or 0,
		cActionId = tonumber(cActionId) or 0,
		iconId    = tonumber(actionData.iconId) or 0,
		time      = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
	}
end

function ActionsWindow.ConsumeLastDraggedAction(actType, draggedActId)
	local rec = ActionsWindow.LastDraggedAction
	ActionsWindow.LastDraggedAction = nil
	if not rec then
		return nil, nil
	end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if now > 0 and rec.time > 0 and (now - rec.time) > 20 then
		return nil, nil
	end
	local t = tonumber(actType) or 0
	if t > 0 and rec.type > 0 and t ~= rec.type then
		return nil, nil
	end
	local dId = tonumber(draggedActId) or 0
	if dId >= 4000 and rec.index ~= dId then
		return nil, nil
	end
	local ad = ActionsWindow.ActionData and ActionsWindow.ActionData[rec.index]
	if ad then
		return rec.index, ad
	end
	return nil, nil
end

----------------------------------------------------------------
-- 7. Category Filtering & Search Engine
----------------------------------------------------------------
local function CollectCategoryActionIds(catDef)
	local out  = {}
	local seen = {}
	local dataTbl = ActionsWindow.ActionData or {}

	local function pushId(id)
		id = tonumber(id)
		if not id or seen[id] then return end
		local d = dataTbl[id]
		if d and d.inActionWindow == true then
			seen[id] = true
			out[#out + 1] = id
		end
	end

	if catDef.key == "all" then
		-- Order by curated categories first so top actions appear first, then any remaining Groups
		for c = 2, #ActionsWindow.CATEGORIES do
			local sub = ActionsWindow.CATEGORIES[c]
			if sub.priorityIds then
				for _, id in ipairs(sub.priorityIds) do pushId(id) end
			end
			if sub.groups and ActionsWindow.Groups then
				for _, gIdx in ipairs(sub.groups) do
					local grp = ActionsWindow.Groups[gIdx]
					if grp and type(grp.index) == "table" then
						for _, id in ipairs(grp.index) do pushId(id) end
					end
				end
			end
		end
		if ActionsWindow.Groups then
			for gIdx = 1, #ActionsWindow.Groups do
				local grp = ActionsWindow.Groups[gIdx]
				if grp and type(grp.index) == "table" then
					for _, id in ipairs(grp.index) do pushId(id) end
				end
			end
		end
		return out
	end

	if catDef.priorityIds then
		for _, id in ipairs(catDef.priorityIds) do
			pushId(id)
		end
	end
	if catDef.groups and ActionsWindow.Groups then
		for _, gIdx in ipairs(catDef.groups) do
			local grp = ActionsWindow.Groups[gIdx]
			if grp and type(grp.index) == "table" then
				for _, id in ipairs(grp.index) do
					pushId(id)
				end
			end
		end
	end
	return out
end

local function MatchesSearchQuery(actionIndex, actionData, queryLower)
	if not queryLower or queryLower == "" then
		return true
	end
	local blob = actionData._searchBlob
	if not blob then
		local tStr = ActionsWindow.GetDisplayTitleUtf8(actionIndex, actionData)
		local dStr = ActionsWindow.GetDisplayDetailUtf8(actionIndex, actionData)
		local cbStr = actionData.callback and WToUtf8(actionData.callback) or ""
		local kwStr = actionData.searchKeywords or ""
		blob = string.lower(table.concat({ tostring(actionIndex), tStr, dStr, cbStr, kwStr }, " "))
		actionData._searchBlob = blob
	end
	-- Match all whitespace-separated tokens (AND search, e.g. "all kill" or "包帯 自分")
	for token in string.gmatch(queryLower, "%S+") do
		if not string.find(blob, token, 1, true) then
			return false
		end
	end
	return true
end

function ActionsWindow.RecomputeFilteredCatalog()
	ActionsWindow.EnsureActionDataInitialized()
	local qLower = string.lower((tostring(ActionsWindow.SearchQuery or ""):gsub("^%s+", ""):gsub("%s+$", "")))
	local dataTbl = ActionsWindow.ActionData or {}

	local counts = {}
	local activeList = {}
	local activeCat = ActionsWindow.CurrentCategory or "combat"

	-- When typing a search query, if user is on a specific category with 0 matches, keep category counts visible so they can click "すべて表示" or auto-search
	for _, cat in ipairs(ActionsWindow.CATEGORIES) do
		local baseIds = CollectCategoryActionIds(cat)
		if qLower == "" then
			counts[cat.key] = #baseIds
			if cat.key == activeCat then
				activeList = baseIds
			end
		else
			local matched = {}
			for i = 1, #baseIds do
				local id = baseIds[i]
				local d  = dataTbl[id]
				if d and MatchesSearchQuery(id, d, qLower) then
					matched[#matched + 1] = id
				end
			end
			counts[cat.key] = #matched
			if cat.key == activeCat then
				activeList = matched
			end
		end
	end

	ActionsWindow.CategoryCounts = counts
	ActionsWindow.FilteredIds    = activeList
	ActionsWindow.TotalPages     = math.max(1, math.ceil(#activeList / ActionsWindow.CARDS_PER_PAGE))
	if ActionsWindow.CurrentPage > ActionsWindow.TotalPages then
		ActionsWindow.CurrentPage = ActionsWindow.TotalPages
	end
	if ActionsWindow.CurrentPage < 1 then
		ActionsWindow.CurrentPage = 1
	end
end

----------------------------------------------------------------
-- 8. Modern UI Construction & Differential Renderer
----------------------------------------------------------------
local function LoadSavedPrefs()
	local DS = Artemis and Artemis.DataStore
	if DS and DS.LoadNumber then
		local sc = tonumber(DS.LoadNumber("Artemis_ActionsWin_Scale", 0.85)) or 0.85
		if sc >= 0.70 and sc <= 1.05 then
			ActionsWindow.WindowScale = sc
		end
	end
	if DS and DS.LoadString then
		local cat = tostring(DS.LoadString("Artemis_ActionsWin_Cat", "combat") or "combat")
		for _, c in ipairs(ActionsWindow.CATEGORIES) do
			if c.key == cat then
				ActionsWindow.CurrentCategory = cat
				break
			end
		end
	end
end

local function SavePrefs()
	local DS = Artemis and Artemis.DataStore
	if DS and DS.SaveNumber then
		DS.SaveNumber("Artemis_ActionsWin_Scale", ActionsWindow.WindowScale)
	end
	if DS and DS.SaveString then
		DS.SaveString("Artemis_ActionsWin_Cat", ActionsWindow.CurrentCategory)
	end
end

function ActionsWindow.ApplyCardTheme(cardName, isDisabled, isHovered, subColorOverride)
	if not DoesWindowNameExist(cardName) then return end
	local UI    = Artemis and Artemis.UI
	local theme = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	if not UI then return end

	local cardBg, cardBdr
	if isHovered then
		cardBg  = theme.BtnHoverBG     or { r = 34, g = 48, b = 68, a = 0.98 }
		cardBdr = theme.BtnHoverBorder or { r = 96, g = 175, b = 250, a = 1.0 }
	else
		cardBg  = theme.CardBG     or { r = 18, g = 24, b = 34, a = 0.94 }
		cardBdr = theme.CardBorder or { r = 52, g = 68, b = 92, a = 0.94 }
	end
	UI.ApplyStyle(cardName .. "BG", cardBg)
	UI.ApplyStyle(cardName .. "Border", cardBdr)

	local slotBdr = theme.SlotBorder or { r = 68, g = 86, b = 108, a = 0.96 }
	local slotBg  = theme.SlotEmptyBG or { r = 12, g = 16, b = 24, a = 0.96 }
	UI.ApplyStyle(cardName .. "IconBorder", slotBdr)
	UI.ApplyStyle(cardName .. "IconSlotBG", slotBg)

	if DoesWindowNameExist(cardName .. "DisabledTint") then
		WindowSetShowing(cardName .. "DisabledTint", isDisabled == true)
		if isDisabled then
			UI.ApplyStyle(cardName .. "DisabledTint", { r = 8, g = 10, b = 14, a = 0.62 })
		end
	end

	if UI.ApplyWidgetFont then
		UI.ApplyWidgetFont(cardName .. "NameLbl", ActionsWindow.FONT_MAIN, cardName .. "NameLbl")
		UI.ApplyWidgetFont(cardName .. "SubLbl", ActionsWindow.FONT_SUB, cardName .. "SubLbl")
	end

	local titleCol = isDisabled and (theme.TextMuted or { r = 128, g = 138, b = 152 })
		or (theme.TextPrimary or { r = 248, g = 250, b = 252 })
	local subCol = subColorOverride or theme.TextSecondary or { r = 156, g = 178, b = 206 }
	UI.ApplyTextColor(cardName .. "NameLbl", titleCol)
	UI.ApplyTextColor(cardName .. "SubLbl", subCol)
end

local function ApplyCardLabelScale(cardName, pScale)
	local UI = Artemis and Artemis.UI
	if not UI or not DoesWindowNameExist(cardName) then return end
	pScale = tonumber(pScale) or UI.GetEffectiveParentScale(ActionsWindow.WIN_NAME)
	if DoesWindowNameExist(cardName .. "NameLbl") then
		if UI.ApplyWidgetFont then
			UI.ApplyWidgetFont(cardName .. "NameLbl", ActionsWindow.FONT_MAIN, cardName .. "NameLbl")
		end
		WindowSetDimensions(cardName .. "NameLbl", ActionsWindow.CARD_TEXT_MAX_PX, 20)
		WindowSetScale(cardName .. "NameLbl", pScale)
	end
	if DoesWindowNameExist(cardName .. "SubLbl") then
		if UI.ApplyWidgetFont then
			UI.ApplyWidgetFont(cardName .. "SubLbl", ActionsWindow.FONT_SUB, cardName .. "SubLbl")
		end
		WindowSetDimensions(cardName .. "SubLbl", ActionsWindow.CARD_TEXT_MAX_PX, 18)
		WindowSetScale(cardName .. "SubLbl", pScale)
	end
	local qBtn = cardName .. "QuickMacroBtn"
	if DoesWindowNameExist(qBtn) then
		WindowSetScale(qBtn, pScale)
		if UI.Buttons and UI.Buttons[qBtn] and UI.PositionButtonLabel then
			UI.ApplyWidgetFont(qBtn .. "Label", ActionsWindow.FONT_SUB, qBtn)
			UI.PositionButtonLabel(qBtn, UI.Buttons[qBtn])
		end
	end
end

function ActionsWindow.SetScale(newScale)
	local UI = Artemis and Artemis.UI
	newScale = tonumber(newScale) or 0.85
	ActionsWindow.WindowScale = newScale
	SavePrefs()
	if UI and DoesWindowNameExist(ActionsWindow.WIN_NAME) then
		UI.SetWindowScale(ActionsWindow.WIN_NAME, newScale, true)
		for slot = 1, ActionsWindow.CARDS_PER_PAGE do
			local entry = ActionsWindow.CardPool[slot]
			if entry and DoesWindowNameExist(entry.cardName) then
				WindowSetScale(entry.cardName, newScale)
				ApplyCardLabelScale(entry.cardName, newScale)
			end
		end
	end
	ActionsWindow.RefreshScaleButtons()
end

function ActionsWindow.RefreshScaleButtons()
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local win = ActionsWindow.WIN_NAME
	local cur = ActionsWindow.WindowScale or 0.85
	local presets = {
		{ id = "BtnSc75",  val = 0.75, txt = "75%" },
		{ id = "BtnSc85",  val = 0.85, txt = "85%" },
		{ id = "BtnSc100", val = 1.00, txt = "100%" },
	}
	for _, p in ipairs(presets) do
		local bName = win .. p.id
		if DoesWindowNameExist(bName) then
			local active = math.abs(cur - p.val) < 0.02
			UI.SetButtonStyle(bName, active and "active" or "default", p.txt)
		end
	end
end

function ActionsWindow.BuildModernUI()
	local UI  = Artemis and Artemis.UI
	local win = ActionsWindow.WIN_NAME
	if not UI or not DoesWindowNameExist(win) then return end
	if ActionsWindow.UIInitialized and DoesWindowNameExist(win .. "SidebarCard") then
		return
	end

	LoadSavedPrefs()

	UI.CreateWindow(win, {
		width        = ActionsWindow.WIN_W,
		height       = ActionsWindow.WIN_H,
		x            = 160,
		y            = 120,
		movable      = true,
		visible      = WindowGetShowing(win),
		savePos      = true,
		scale        = ActionsWindow.WindowScale,
		onMouseWheel = function(_, _, _, delta) ActionsWindow.OnMouseWheel(0, 0, delta) end,
	})

	-- Header Bar (y = 6..35)
	UI.CreateLabel(win, win .. "HeaderTitle", {
		text      = "◆ 行動カタログ",
		x         = 14,
		y         = 9,
		width     = 160,
		height    = 22,
		font      = ActionsWindow.FONT_TITLE,
		fontScale = 1.0,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateLabel(win, win .. "SearchIconLbl", {
		text      = "検索:",
		x         = 178,
		y         = 11,
		width     = 44,
		height    = 20,
		font      = ActionsWindow.FONT_MAIN,
		fontScale = 1.0,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})

	UI.CreateEditBox(win, win .. "SearchBox", {
		template = "ArtemisCrispEditBoxTemplate",
		x        = 224,
		y        = 6,
		width    = 248,
		height   = 26,
		text     = "",
		onEnter  = function()
			ActionsWindow.SyncSearchInput(true)
			if WindowAssignFocus then
				WindowAssignFocus(win .. "SearchBoxInput", false)
			end
		end,
		onEscape = function()
			ActionsWindow.ClearSearch()
		end,
	})

	UI.CreateButton(win, win .. "BtnClearSearch", {
		text      = "クリア",
		x         = 478,
		y         = 6,
		width     = 56,
		height    = 26,
		font      = ActionsWindow.FONT_MAIN,
		fontScale = 1.0,
		tooltip   = "検索キーワードを消去します",
		onClick   = function() ActionsWindow.ClearSearch() end,
	})

	UI.CreateButton(win, win .. "BtnSc75", {
		text      = "75%",
		x         = 544,
		y         = 6,
		width     = 44,
		height    = 26,
		font      = ActionsWindow.FONT_SUB,
		fontScale = 1.0,
		tooltip   = "ウィンドウ表示サイズ: 75%",
		onClick   = function() ActionsWindow.SetScale(0.75) end,
	})
	UI.CreateButton(win, win .. "BtnSc85", {
		text      = "85%",
		x         = 591,
		y         = 6,
		width     = 44,
		height    = 26,
		font      = ActionsWindow.FONT_SUB,
		fontScale = 1.0,
		tooltip   = "ウィンドウ表示サイズ: 85% (標準)",
		onClick   = function() ActionsWindow.SetScale(0.85) end,
	})
	UI.CreateButton(win, win .. "BtnSc100", {
		text      = "100%",
		x         = 638,
		y         = 6,
		width     = 50,
		height    = 26,
		font      = ActionsWindow.FONT_SUB,
		fontScale = 1.0,
		tooltip   = "ウィンドウ表示サイズ: 100%",
		onClick   = function() ActionsWindow.SetScale(1.00) end,
	})

	UI.CreateButton(win, win .. "BtnOpenMacro", {
		text      = "マクロ窓",
		style     = "primary",
		x         = 698,
		y         = 6,
		width     = 106,
		height    = 26,
		font      = ActionsWindow.FONT_MAIN,
		fontScale = 1.0,
		tooltip   = "マクロスタジオを開きます。各行動のドラッグ＆ドロップや『+M』ボタンで直接マクロへ追加できます。",
		onClick   = function()
			if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.ToggleWindow then
				Artemis.MacroStudio.ToggleWindow()
			elseif Actions and Actions.ToggleMacros then
				Actions.ToggleMacros()
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text      = "×",
		style     = "danger",
		x         = 810,
		y         = 6,
		width     = 44,
		height    = 26,
		font      = ActionsWindow.FONT_TITLE,
		fontScale = 1.0,
		tooltip   = "行動カタログを閉じます",
		onClick   = function() ActionsWindow.OnClose() end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", {
		x      = 10,
		y      = 36,
		width  = ActionsWindow.WIN_W - 20,
		height = 1,
	})

	-- Left Category Sidebar (x = 10, y = 42, w = 182, h = 454)
	UI.CreateCard(win, win .. "SidebarCard", {
		x      = 10,
		y      = 42,
		width  = 182,
		height = 454,
	})

	UI.CreateLabel(win, win .. "SidebarTitle", {
		text      = "カテゴリ選択",
		x         = 18,
		y         = 49,
		width     = 166,
		height    = 18,
		font      = ActionsWindow.FONT_SUB,
		fontScale = 1.0,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})

	for idx, cat in ipairs(ActionsWindow.CATEGORIES) do
		local btnY = 70 + (idx - 1) * 46
		local catKey = cat.key
		UI.CreateButton(win, win .. "CatBtn_" .. catKey, {
			text      = cat.label,
			x         = 16,
			y         = btnY,
			width     = 170,
			height    = 40,
			font      = ActionsWindow.FONT_MAIN,
			fontScale = 1.0,
			align     = "left",
			tooltip   = cat.desc,
			onClick   = function()
				ActionsWindow.SelectCategory(catKey)
			end,
		})
	end

	-- Right Main Catalog Panel (x = 198, y = 42, w = 656, h = 454)
	UI.CreateCard(win, win .. "CatalogPanel", {
		x      = 198,
		y      = 42,
		width  = 656,
		height = 454,
	})

	UI.CreateLabel(win, win .. "CatHeaderLbl", {
		text      = "戦闘・基本",
		x         = 208,
		y         = 49,
		width     = 306,
		height    = 22,
		font      = ActionsWindow.FONT_TITLE,
		fontScale = 1.0,
		wordWrap  = false,
		color     = { r = 56, g = 189, b = 248 },
	})

	UI.CreateLabel(win, win .. "CatSubHintLbl", {
		text      = "ドラッグ: バー/マクロへ配置 ｜ [+M]: マクロへ直接追加",
		x         = 516,
		y         = 52,
		width     = 328,
		height    = 18,
		align     = "right",
		font      = ActionsWindow.FONT_SUB,
		fontScale = 1.0,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})

	UI.CreateDivider(win, win .. "CatalogTopDiv", {
		x      = 206,
		y      = 72,
		width  = 640,
		height = 1,
	})

	UI.CreateLabel(win, win .. "EmptyStateLbl", {
		text      = "一致する行動が見つかりませんでした（左上の『★ すべて表示』もご確認ください）",
		x         = 216,
		y         = 246,
		width     = 620,
		height    = 28,
		align     = "center",
		font      = ActionsWindow.FONT_MAIN,
		fontScale = 1.0,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})
	WindowSetShowing(win .. "EmptyStateLbl", false)

	-- Allocate Fixed 16-Slot Pooled Action Cards (2 cols x 8 rows)
	ActionsWindow.CardPool = {}
	for slot = 1, ActionsWindow.CARDS_PER_PAGE do
		local col = (slot <= ActionsWindow.CARDS_PER_COL) and 0 or 1
		local row = ((slot - 1) % ActionsWindow.CARDS_PER_COL)
		local cx  = 206 + col * 324
		local cy  = 78  + row * 51
		local cardName = win .. "ActionCard" .. tostring(slot)
		if not DoesWindowNameExist(cardName) then
			CreateWindowFromTemplate(cardName, "ArtemisActionCatalogCardTemplate", win)
		end
		WindowSetId(cardName, slot)
		UI.Anchor(cardName, "topleft", win, "topleft", cx, cy)
		WindowSetScale(cardName, ActionsWindow.WindowScale)

		local qBtn = cardName .. "QuickMacroBtn"
		if DoesWindowNameExist(qBtn) then
			WindowSetId(qBtn, slot)
			if DoesWindowNameExist(qBtn .. "Strike") then
				WindowSetShowing(qBtn .. "Strike", false)
			end
			UI.Buttons[qBtn] = {
				name          = qBtn,
				parentWindow  = cardName,
				rootWindow    = win,
				width         = 38,
				height        = 24,
				font          = ActionsWindow.FONT_SUB,
				fontScale     = 1.0,
				style         = "primary",
				rawText       = "+M",
				strikethrough = false,
			}
			UI.SetButtonStyle(qBtn, "primary", "+M")
			if UI.SetButtonStrikethrough then
				UI.SetButtonStrikethrough(qBtn, false)
			end
		end

		ApplyCardLabelScale(cardName, ActionsWindow.WindowScale)
		ActionsWindow.ApplyCardTheme(cardName, false, false, nil)

		ActionsWindow.CardPool[slot] = {
			slot         = slot,
			cardName     = cardName,
			iconName     = cardName .. "SquareIcon",
			nameLbl      = cardName .. "NameLbl",
			subLbl       = cardName .. "SubLbl",
			quickBtn     = qBtn,
			lastActionId = nil,
			lastIconId   = nil,
			lastDisabled = nil,
			lastTitle    = nil,
			lastSub      = nil,
			lastSubCol   = nil,
			isShowing    = true,
		}
	end

	-- Bottom Footer Bar (y = 504..530)
	UI.CreateLabel(win, win .. "FooterTipLbl", {
		text      = "Ctrl+左クリック: 1枠バー作成 ｜ 右クリック: 詳細メニュー ｜ ホイール: ページ切替",
		x         = 14,
		y         = 510,
		width     = 578,
		height    = 20,
		font      = ActionsWindow.FONT_SUB,
		fontScale = 1.0,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})

	UI.CreateButton(win, win .. "BtnPrevPage", {
		text      = "◀ 前へ",
		x         = 602,
		y         = 504,
		width     = 74,
		height    = 26,
		font      = ActionsWindow.FONT_MAIN,
		fontScale = 1.0,
		onClick   = function() ActionsWindow.ChangePage(-1) end,
	})

	UI.CreateLabel(win, win .. "PageInfoLbl", {
		text      = "1 / 1 (0件)",
		x         = 680,
		y         = 509,
		width     = 96,
		height    = 20,
		align     = "center",
		font      = ActionsWindow.FONT_MAIN,
		fontScale = 1.0,
		wordWrap  = false,
		color     = { r = 226, g = 232, b = 240 },
	})

	UI.CreateButton(win, win .. "BtnNextPage", {
		text      = "次へ ▶",
		x         = 780,
		y         = 504,
		width     = 74,
		height    = 26,
		font      = ActionsWindow.FONT_MAIN,
		fontScale = 1.0,
		onClick   = function() ActionsWindow.ChangePage(1) end,
	})

	ActionsWindow.UIInitialized = true
	ActionsWindow.SetScale(ActionsWindow.WindowScale)

	-- Register lightweight FastTick search-box watcher (runs ONLY while ActionsWindow is visible)
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.RegisterFastTick and not ActionsWindow._RegisteredSearchWatcher then
		ActionsWindow._RegisteredSearchWatcher = true
		Artemis.Scheduler.RegisterFastTick("ActionsWindow.SearchPoll", function()
			if DoesWindowNameExist(win) and WindowGetShowing(win) then
				ActionsWindow.SyncSearchInput(false)
			end
		end)
	end

	-- Hook Theme refresh so changing themes restyles pooled cards cleanly
	if Artemis and Artemis.Theme and Artemis.Theme.ApplyAllLiveWindows and not ActionsWindow._HookedTheme then
		ActionsWindow._HookedTheme = true
		local origThemeApply = Artemis.Theme.ApplyAllLiveWindows
		Artemis.Theme.ApplyAllLiveWindows = function(...)
			origThemeApply(...)
			if ActionsWindow.UIInitialized and DoesWindowNameExist(win) then
				ActionsWindow.RefreshCatalogUI(true)
			end
		end
	end
end

function ActionsWindow.SyncSearchInput(forceRefresh)
	local inputName = ActionsWindow.WIN_NAME .. "SearchBoxInput"
	if not DoesWindowNameExist(inputName) or not TextEditBoxGetText then
		return
	end
	local curTxt = WToUtf8(TextEditBoxGetText(inputName) or L"")
	if curTxt ~= (ActionsWindow.SearchQuery or "") then
		ActionsWindow.SearchQuery = curTxt
		-- Auto-switch to "all" when user starts typing a search if current category has 0 matches
		ActionsWindow.CurrentPage = 1
		ActionsWindow.RecomputeFilteredCatalog()
		if curTxt ~= "" and #ActionsWindow.FilteredIds == 0 and (ActionsWindow.CategoryCounts["all"] or 0) > 0 then
			ActionsWindow.CurrentCategory = "all"
			ActionsWindow.RecomputeFilteredCatalog()
		end
		ActionsWindow.RefreshCatalogUI(false)
	elseif forceRefresh then
		ActionsWindow.RefreshCatalogUI(false)
	end
end

function ActionsWindow.ClearSearch()
	local inputName = ActionsWindow.WIN_NAME .. "SearchBoxInput"
	ActionsWindow.SearchQuery = ""
	if DoesWindowNameExist(inputName) and TextEditBoxSetText then
		TextEditBoxSetText(inputName, L"")
		if WindowAssignFocus then
			WindowAssignFocus(inputName, false)
		end
	end
	ActionsWindow.CurrentPage = 1
	ActionsWindow.RefreshCatalogUI(false)
end

function ActionsWindow.SelectCategory(catKey)
	if not catKey then return end
	ActionsWindow.CurrentCategory = catKey
	ActionsWindow.CurrentPage     = 1
	SavePrefs()
	ActionsWindow.RefreshCatalogUI(false)
end

function ActionsWindow.ChangePage(delta)
	local nextPage = (tonumber(ActionsWindow.CurrentPage) or 1) + (tonumber(delta) or 0)
	if nextPage < 1 then nextPage = 1 end
	if nextPage > (ActionsWindow.TotalPages or 1) then nextPage = ActionsWindow.TotalPages or 1 end
	if nextPage ~= ActionsWindow.CurrentPage then
		ActionsWindow.CurrentPage = nextPage
		ActionsWindow.RefreshCatalogUI(false)
	end
end

function ActionsWindow.RefreshCatalogUI(forceRestyle)
	local UI  = Artemis and Artemis.UI
	local win = ActionsWindow.WIN_NAME
	if not UI or not ActionsWindow.UIInitialized or not DoesWindowNameExist(win) then
		return
	end

	ActionsWindow.RecomputeFilteredCatalog()
	ActionsWindow.RefreshScaleButtons()

	local theme = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local activeCatDef = ActionsWindow.CATEGORIES[1]

	-- Update Category Sidebar Buttons
	for _, cat in ipairs(ActionsWindow.CATEGORIES) do
		local bName = win .. "CatBtn_" .. cat.key
		local cnt   = ActionsWindow.CategoryCounts[cat.key] or 0
		local isSel = (cat.key == ActionsWindow.CurrentCategory)
		if isSel then
			activeCatDef = cat
		end
		if DoesWindowNameExist(bName) then
			local lbl = string.format(" %s (%d)", cat.label, cnt)
			UI.SetButtonStyle(bName, isSel and "active" or "default", lbl)
		end
	end

	-- Update Panel Header
	local totalItems = #ActionsWindow.FilteredIds
	local qStr = (ActionsWindow.SearchQuery or ""):gsub("^%s+", ""):gsub("%s+$", "")
	local hdrTxt
	if qStr ~= "" then
		hdrTxt = string.format("%s ｜ 検索『%s』 (%d件)", activeCatDef.short or activeCatDef.label, Utf8Truncate(qStr, 14, ".."), totalItems)
	else
		hdrTxt = string.format("%s (%d件)", activeCatDef.short or activeCatDef.label, totalItems)
	end
	UI.SetText(win .. "CatHeaderLbl", hdrTxt, theme.WindowAccent or { r = 56, g = 189, b = 248 })

	WindowSetShowing(win .. "EmptyStateLbl", totalItems == 0)

	-- Render 16 Pooled Cards Differentially
	local startIdx = (ActionsWindow.CurrentPage - 1) * ActionsWindow.CARDS_PER_PAGE
	ActionsWindow.CardSlotActionId = {}

	for slot = 1, ActionsWindow.CARDS_PER_PAGE do
		local card  = ActionsWindow.CardPool[slot]
		local actId = ActionsWindow.FilteredIds[startIdx + slot]
		local aData = actId and ActionsWindow.ActionData and ActionsWindow.ActionData[actId] or nil

		if card and actId and aData then
			ActionsWindow.CardSlotActionId[slot] = actId

			local iconId = tonumber(aData.iconId) or 0
			if card.lastIconId ~= iconId and iconId > 0 and GetIconData then
				local texture, x, y = GetIconData(iconId)
				if texture and texture ~= "" then
					DynamicImageSetTexture(card.iconName, texture, x, y)
				end
				card.lastIconId = iconId
			end

			local isDisabled = false
			if aData.type ~= 1000 and UserActionIsActionTypeTargetModeCompat then
				if not UserActionIsActionTypeTargetModeCompat(aData.type) then
					isDisabled = true
				end
			end

			local rawTitle = ActionsWindow.GetDisplayTitleUtf8(actId, aData)
			local rawSub   = ActionsWindow.GetActionSubLabelUtf8(actId, aData)
			local maxPx    = ActionsWindow.CARD_TEXT_MAX_PX or 218

			local titleFit = (UI.FitTextToWidth and UI.FitTextToWidth(rawTitle, ActionsWindow.FONT_MAIN, 1.0, maxPx, ".."))
				or Utf8Truncate(rawTitle, 16, "..")
			local subFit   = (UI.FitTextToWidth and UI.FitTextToWidth(rawSub, ActionsWindow.FONT_SUB, 1.0, maxPx, ".."))
				or Utf8Truncate(rawSub, 22, "..")

			if card.lastTitle ~= titleFit then
				LabelSetText(card.nameLbl, W(titleFit))
				card.lastTitle = titleFit
			end
			if card.lastSub ~= subFit then
				LabelSetText(card.subLbl, W(subFit))
				card.lastSub = subFit
			end

			local subCol = nil
			local isLight = UI.IsLightTheme and UI.IsLightTheme()
			if actId == 5795 then
				subCol = isLight and { r = 2, g = 132, b = 199 } or { r = 96, g = 215, b = 255 }
			elseif aData.type == (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_DELAY or 69) then
				subCol = isLight and { r = 180, g = 83, b = 9 } or { r = 253, g = 224, b = 71 }
			elseif Artemis and Artemis.SmartTarget and Artemis.SmartTarget.IsFilterableActionId and Artemis.SmartTarget.IsFilterableActionId(actId) then
				subCol = isLight and { r = 5, g = 150, b = 105 } or { r = 110, g = 231, b = 183 }
			end

			if forceRestyle or card.lastDisabled ~= isDisabled or card.lastActionId ~= actId or card.lastSubCol ~= subCol then
				card.lastSubCol = subCol
				ActionsWindow.ApplyCardTheme(card.cardName, isDisabled, false, subCol)
				if DoesWindowNameExist(card.quickBtn) then
					UI.SetButtonStyle(card.quickBtn, "primary", "+M")
					if DoesWindowNameExist(card.quickBtn .. "Strike") then
						WindowSetShowing(card.quickBtn .. "Strike", false)
					end
				end
				card.lastDisabled = isDisabled
				card.lastActionId = actId
			end

			if card.isShowing ~= true then
				WindowSetShowing(card.cardName, true)
				card.isShowing = true
			end
		elseif card then
			if card.isShowing ~= false then
				WindowSetShowing(card.cardName, false)
				card.isShowing = false
			end
		end
	end

	-- Update Pager Controls
	local pageStr = string.format("%d / %d (%d件)", ActionsWindow.CurrentPage, ActionsWindow.TotalPages, totalItems)
	UI.SetText(win .. "PageInfoLbl", pageStr, theme.TextPrimary or { r = 226, g = 232, b = 240 })
	UI.SetButtonStyle(win .. "BtnPrevPage", (ActionsWindow.CurrentPage > 1) and "default" or "ghost", "◀ 前へ")
	UI.SetButtonStyle(win .. "BtnNextPage", (ActionsWindow.CurrentPage < ActionsWindow.TotalPages) and "default" or "ghost", "次へ ▶")
end

----------------------------------------------------------------
-- 9. Card Interaction Handlers (Drag, Ctrl+Blockbar, +M, Context Menu, Tooltip)
----------------------------------------------------------------
local function ResolveSlotFromActiveWindow()
	local active = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not active then return nil, nil, nil end
	local slot = tonumber(WindowGetId(active)) or 0
	if slot <= 0 then
		local m = string.match(active, "ActionsWindowActionCard(%d+)")
		slot = tonumber(m) or 0
	end
	if slot <= 0 then return nil, nil, nil end
	local actId = ActionsWindow.CardSlotActionId[slot]
	local aData = actId and ActionsWindow.ActionData and ActionsWindow.ActionData[actId] or nil
	return slot, actId, aData
end

function ActionsWindow.SpawnFloatingBlockbar(actionIndex, actionData)
	if not actionData or not HotbarSystem or not HotbarSystem.GetNextHotbarId then
		return
	end
	local cActionId = ActionsWindow.ComputeCActionId(actionIndex, actionData)
	local blockBar  = HotbarSystem.GetNextHotbarId()
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Hotbar" .. blockBar .. "_IsBlockbar", true)
	end
	HotbarSystem.SpawnNewHotbar()
	HotbarSystem.SetActionOnHotbar(actionData.type, cActionId, actionData.iconId, blockBar, 1)

	if ActionsWindow.CustomEdit(actionIndex, actionData.type) and actionData.callback then
		UserActionSpeechSetText(blockBar, 1, 0, actionData.callback)
	end

	local scaleFactor = 1 / ((InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0)
	local btnSz = (Hotbar and Hotbar.BUTTON_SIZE) or 50
	local mouseX = (SystemData.MousePosition and SystemData.MousePosition.x or 400) - 25
	local mouseY = (SystemData.MousePosition and SystemData.MousePosition.y or 300) - 15
	local hbName = "Hotbar" .. tostring(blockBar)
	if DoesWindowNameExist(hbName) then
		WindowSetOffsetFromParent(hbName, mouseX * scaleFactor, mouseY * scaleFactor)
		WindowSetMoving(hbName, true)
	end
end

function ActionsWindow.StartActionDrag(actionIndex, flags)
	local aData = actionIndex and ActionsWindow.ActionData and ActionsWindow.ActionData[actionIndex]
	if not aData then return end

	local cActionId = ActionsWindow.ComputeCActionId(actionIndex, aData)
	if flags == SystemData.ButtonFlags.CONTROL then
		ActionsWindow.SpawnFloatingBlockbar(actionIndex, aData)
		return
	end

	ActionsWindow.RecordDraggedAction(actionIndex, aData, cActionId)
	DragSlotSetActionMouseClickData(aData.type, cActionId, aData.iconId)
end

function ActionsWindow.AppendToMacroStudio(actionIndex)
	if not actionIndex then return end
	if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.AppendActionFromCatalog then
		Artemis.MacroStudio.AppendActionFromCatalog(actionIndex)
	elseif Artemis and Artemis.MacroStudio and Artemis.MacroStudio.ShowWindow then
		Artemis.MacroStudio.ShowWindow()
	end
end

function ActionsWindow.OnCardLButtonDown(flags)
	local _, actId = ResolveSlotFromActiveWindow()
	if actId then
		ActionsWindow.StartActionDrag(actId, flags)
	end
end

function ActionsWindow.OnCardLButtonDblClk()
	local _, actId = ResolveSlotFromActiveWindow()
	if not actId then return end
	-- If MacroStudio is open, double-clicking a card appends directly to the selected macro!
	if Artemis and Artemis.MacroStudio and DoesWindowNameExist(Artemis.MacroStudio.WindowName or "ArtemisMacroWindow")
		and WindowGetShowing(Artemis.MacroStudio.WindowName or "ArtemisMacroWindow") then
		ActionsWindow.AppendToMacroStudio(actId)
	end
end

function ActionsWindow.OnCardQuickMacroDown()
	-- Intentionally swallow OnLButtonDown on [+M] so parent card does not begin a drag
end

function ActionsWindow.OnCardQuickMacroClick()
	local _, actId = ResolveSlotFromActiveWindow()
	if actId then
		ActionsWindow.AppendToMacroStudio(actId)
	end
end

function ActionsWindow.OnCardQuickMacroHover()
	local slot, actId, aData = ResolveSlotFromActiveWindow()
	local btnName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if btnName and Artemis and Artemis.UI and Artemis.UI.OnButtonMouseOver then
		Artemis.UI.OnButtonMouseOver()
	end
	if btnName and actId and aData and Tooltips and Tooltips.CreateTextOnlyTooltip then
		local nm = ActionsWindow.GetDisplayTitleUtf8(actId, aData)
		Tooltips.CreateTextOnlyTooltip(btnName, W("『" .. nm .. "』を選択中のマクロへ直接追加します（マクロ窓が閉じていても自動で開きます）"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function ActionsWindow.OnCardQuickMacroHoverEnd()
	if Artemis and Artemis.UI and Artemis.UI.OnButtonMouseOverEnd then
		Artemis.UI.OnButtonMouseOverEnd()
	end
end

function ActionsWindow.OnCardRButtonUp()
	local _, actId, aData = ResolveSlotFromActiveWindow()
	if not actId or not aData or not ContextMenu then return end

	local titleStr = ActionsWindow.GetDisplayTitleUtf8(actId, aData)
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("▶ 選択中のマクロへ追加: " .. Utf8Truncate(titleStr, 18, "..")), 0, "add_macro", actId, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("■ 新規1枠フローティングバーを作成"), 0, "spawn_bar", actId, false)

	if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.IsFilterableActionId and Artemis.SmartTarget.IsFilterableActionId(actId) then
		ContextMenu.CreateLuaContextMenuItemWithString(W("◆ ターゲットフィルター既定設定を開く"), 0, "open_cfg", actId, false)
	elseif actId == 5704 and Artemis and Artemis.AFK and Artemis.AFK.ToggleConfigWindow then
		ContextMenu.CreateLuaContextMenuItemWithString(W("◆ AFK・離席モード設定を開く"), 0, "open_afk", actId, false)
	elseif actId == 5706 and Artemis and Artemis.Entertainment and Artemis.Entertainment.ToggleWindow then
		ContextMenu.CreateLuaContextMenuItemWithString(W("◆ エンターテイメントハブを開く"), 0, "open_ent", actId, false)
	elseif actId >= 5707 and actId <= 5711 and Artemis and Artemis.Agents and Artemis.Agents.ToggleWindow then
		ContextMenu.CreateLuaContextMenuItemWithString(W("◆ エージェント管理画面を開く"), 0, "open_agent", actId, false)
	elseif actId == 5750 and Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OpenSettingsWindow then
		ContextMenu.CreateLuaContextMenuItemWithString(W("◆ トレハンナビ詳細設定を開く"), 0, "open_thn_cfg", actId, false)
	elseif actId == 5751 and Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OpenSettingsWindow then
		ContextMenu.CreateLuaContextMenuItemWithString(W("◆ OneOnレフリー設定を開く"), 0, "open_oor_cfg", actId, false)
	end

	ContextMenu.ActivateLuaContextMenu(function(code, id)
		local d = id and ActionsWindow.ActionData and ActionsWindow.ActionData[id]
		if not d then return end
		if code == "add_macro" then
			ActionsWindow.AppendToMacroStudio(id)
		elseif code == "spawn_bar" then
			ActionsWindow.SpawnFloatingBlockbar(id, d)
		elseif code == "open_cfg" and Artemis and Artemis.SmartTarget and Artemis.SmartTarget.OpenConfigForSlot then
			Artemis.SmartTarget.OpenConfigForSlot(0, 0, 0, id)
		elseif code == "open_afk" and Artemis and Artemis.AFK and Artemis.AFK.ToggleConfigWindow then
			Artemis.AFK.ToggleConfigWindow()
		elseif code == "open_ent" and Artemis and Artemis.Entertainment and Artemis.Entertainment.ToggleWindow then
			Artemis.Entertainment.ToggleWindow()
		elseif code == "open_agent" and Artemis and Artemis.Agents and Artemis.Agents.ToggleWindow then
			Artemis.Agents.ToggleWindow()
		elseif code == "open_thn_cfg" and Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OpenSettingsWindow then
			Artemis.TreasureHuntNavi.OpenSettingsWindow()
		elseif code == "open_oor_cfg" and Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OpenSettingsWindow then
			Artemis.OneOnReferee.OpenSettingsWindow()
		end
	end)
end

function ActionsWindow.OnCardMouseOver()
	local slot, actId, actionData = ResolveSlotFromActiveWindow()
	if not slot or not actId or not actionData then return end

	local card = ActionsWindow.CardPool[slot]
	if card then
		ActionsWindow.ApplyCardTheme(card.cardName, card.lastDisabled == true, true, card.lastSubCol)
	end

	if not ItemProperties or not ItemProperties.SetActiveItem then return end

	local nameW = ActionsWindow.GetDisplayTitleW(actId, actionData)
	local descW = ActionsWindow.GetDisplayDetailW(actId, actionData)
	local cbUtf8 = (actionData.callback and actionData.callback ~= L"") and WToUtf8(actionData.callback) or ""

	local extraLines = {}
	if cbUtf8 ~= "" and not string.find(cbUtf8, "^script ") then
		extraLines[#extraLines + 1] = "実行発言: \"" .. cbUtf8 .. "\""
	end
	extraLines[#extraLines + 1] = "[ドラッグ] ホットバー/マクロへ登録 ｜ [+M] マクロへ直接追加"
	extraLines[#extraLines + 1] = "[Ctrl+クリック] 1枠バー作成 ｜ [右クリック] アクションメニュー"

	local extraW = W(table.concat(extraLines, "\n"))
	local fullBodyW = (descW ~= L"") and (descW .. W("\n\n") .. extraW) or extraW

	local itemData = {
		windowName = "ActionsWindow",
		itemId     = actId,
		detail     = ItemProperties.DETAIL_LONG,
		itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
		title      = nameW,
		body       = fullBodyW,
	}
	ItemProperties.SetActiveItem(itemData)
end

function ActionsWindow.OnCardMouseOverEnd()
	local slot = ResolveSlotFromActiveWindow()
	if slot and ActionsWindow.CardPool[slot] then
		local card = ActionsWindow.CardPool[slot]
		ActionsWindow.ApplyCardTheme(card.cardName, card.lastDisabled == true, false, card.lastSubCol)
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
end

----------------------------------------------------------------
-- 10. Window Lifecycle & Legacy Method Compatibility
----------------------------------------------------------------
function ActionsWindow.OnMouseWheel(x, y, delta)
	local d = tonumber(delta) or 0
	if d > 0 then
		ActionsWindow.ChangePage(-1)
	elseif d < 0 then
		ActionsWindow.ChangePage(1)
	end
end

function ActionsWindow.OnRootRButtonUp()
	-- Intentionally do not auto-close on background right-click so card right-click misses never close the catalog
end

function ActionsWindow.OnShown()
	if Artemis and Artemis.UI and Artemis.UI.OnWindowShown then
		pcall(Artemis.UI.OnWindowShown)
	end
	if ActionsWindow.UIInitialized then
		ActionsWindow.RefreshCatalogUI(true)
	end
end

function ActionsWindow.OnHidden()
	if Artemis and Artemis.UI and Artemis.UI.OnWindowHidden then
		pcall(Artemis.UI.OnWindowHidden)
	end
	if ActionsWindow.WIN_NAME and Artemis and Artemis.UI and Artemis.UI.SaveWindowPos then
		Artemis.UI.SaveWindowPos(ActionsWindow.WIN_NAME)
	end
	if DoesWindowNameExist(ActionsWindow.WIN_NAME .. "SearchBoxInput") and WindowAssignFocus then
		WindowAssignFocus(ActionsWindow.WIN_NAME .. "SearchBoxInput", false)
	end
end

function ActionsWindow.OnClose()
	local win = ActionsWindow.WIN_NAME
	if DoesWindowNameExist(win) then
		if Artemis and Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
		WindowSetShowing(win, false)
	end
end

function ActionsWindow.Toggle()
	local win = ActionsWindow.WIN_NAME
	if not DoesWindowNameExist(win) then
		pcall(CreateWindow, win, false)
	end
	if not DoesWindowNameExist(win) then return end
	if not ActionsWindow.UIInitialized then
		ActionsWindow.BuildModernUI()
	end
	local nextShow = not WindowGetShowing(win)
	WindowSetShowing(win, nextShow)
	if nextShow then
		ActionsWindow.RefreshCatalogUI(true)
	end
end

-- Legacy compatibility stubs (in case external callers invoke old ActionsWindow methods)
function ActionsWindow.HideAllGroups() end
function ActionsWindow.SetGroupLabel() end
function ActionsWindow.ShowActiveGroup()
	if ActionsWindow.UIInitialized then
		ActionsWindow.RefreshCatalogUI(false)
	end
end

function ActionsWindow.RefreshList(modifier)
	if ActionsWindow.UpdateCurrentGroup and modifier and modifier ~= 0 then
		pcall(ActionsWindow.UpdateCurrentGroup, modifier)
	end
	if ActionsWindow.UIInitialized then
		ActionsWindow.RefreshCatalogUI(false)
	end
end

function ActionsWindow.UpdateIcons()
	ActionsWindow.EnsureActionDataInitialized()
	ActionsWindow.ApplyArtemisActionEnhancements()
	if ActionsWindow.UIInitialized and DoesWindowNameExist(ActionsWindow.WIN_NAME) then
		ActionsWindow.RefreshCatalogUI(true)
	end
end

function ActionsWindow.Shutdown()
	SavePrefs()
	if Artemis and Artemis.UI and Artemis.UI.SaveWindowPos then
		Artemis.UI.SaveWindowPos(ActionsWindow.WIN_NAME)
	end
end

function ActionsWindow.Initialize()
	ActionsWindow.RowPool         = {}
	ActionsWindow.PoolAllocated   = 0
	ActionsWindow.VisibleRowCount = 0

	ActionsWindow.InitActionData()
	if Interface and Interface.OnCloseCallBack then
		Interface.OnCloseCallBack["ActionsWindow"] = ActionsWindow.OnClose
	end

	ActionsWindow.BuildModernUI()
	ActionsWindow.RefreshCatalogUI(true)
end
