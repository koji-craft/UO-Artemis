----------------------------------------------------------------
-- Artemis Unified Agent Suite (Organizer / Restock / Vendor / Dress / Scavenger)
-- File: Modules/AgentManager.lua
--
-- Features:
-- 1. 100% Independent UO_Artemis Storage (Artemis_Ag_*):
--    Zero interference with Default UI Organizer* variables.
--    Chunked ASCII rule serialization (<= 80 chars/chunk) & <= 22-char WString names.
-- 2. Lazy-Built 5-Tab Hub ("ArtemisAgentWindow", 0 boot windows, 7-row pooled UI):
--    - Tab 1 [整理・回収 (Organizer)] : Bag sorting, Corpse auto-loot, Optional Magic Appraisal Filter
--    - Tab 2 [補充 (Restock)]         : 1-Click Backpack Snapshot, In-Flight-Aware Delta Pull
--    - Tab 3 [自動売買 (Buy / Sell)]  : Instant 0.00s NPC Vendor Cart Fill (Any-Hue & Hue-Match)
--    - Tab 4 [装備セット (Dress)]     : 19-Slot Full Equipment Snapshot, Safe Dress & Undress
--    - Tab 5 [地面回収 (Scavenger)]   : 2-Tile Safe Ground Auto-Pickup via ObjectHandle & Scan
-- 3. Unified ActionGate Queue Integration:
--    Zero "You must wait to perform another action" spam, Target/WarMode pause guards,
--    and 1-click [■ 停止] emergency abort everywhere.
-- 4. Drag & Drop Item Registration + Target Picker + 45+ Japanese Item Presets.
-- 5. Hotbar Actions 5706..5710 + Paperdoll / Container / Vendor / ControlBar Integration.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.Agents = Artemis.Agents or {}
-- Global 1-dot alias required for UOSA C++ WindowRegisterEventHandler ("ArtemisAgents.OnTargetInfoReceived")
ArtemisAgents = Artemis.Agents

local Ag = Artemis.Agents

Ag.WindowName      = "ArtemisAgentWindow"
Ag.ListenerWinName = "ArtemisAgentTargetListener"
Ag.MAX_PROFILES    = 5
Ag.ROWS_PER_PAGE   = 7
Ag.WIN_W           = 840
Ag.WIN_H           = 576
Ag.SCALE_CHOICES   = { 0.60, 0.70, 0.80, 0.90, 1.00 }
Ag.MIN_SCALE       = 0.55
Ag.MAX_SCALE       = 1.20
Ag.DEFAULT_SCALE   = 1.00

-- Hotbar Action IDs (5706 .. 5710)
Ag.ACTION_HUB       = 5706
Ag.ACTION_ORGANIZER = 5707
Ag.ACTION_RESTOCK   = 5708
Ag.ACTION_DRESS     = 5709
Ag.ACTION_UNDRESS   = 5710

Ag.HOTBAR_ACTIONS = {
	[5706] = {
		id       = 5706,
		iconId   = 890022,
		cat      = nil,
		name     = "エージェント統合管理 (Agent Hub)",
		detail   = "整理・補充・自動売買・装備着せ替え・地面回収の統合管理画面を開閉します。\n・ホットバー上で右クリック: 各エージェント即時実行＆切替メニュー",
		callback = L"script Artemis.Agents.ToggleWindow()",
	},
	[5707] = {
		id       = 5707,
		iconId   = 875107,
		cat      = "org",
		name     = "一括整理・回収 [Organizer]",
		detail   = "開いている死体・箱（未開放時はターゲット指定）から登録品を自動で仕分け回収します。\n・ホットバー上で右クリック: プロファイル 1〜5 指定",
		callback = L"script Artemis.Agents.QuickRunOrganizer()",
	},
	[5708] = {
		id       = 5708,
		iconId   = 890011,
		cat      = "res",
		name     = "ワンクリック補充 [Restock]",
		detail   = "開いている銀行や補充箱から、不足分の秘薬・POT・包帯・矢だけをカバンへ自動補充します。\n・ホットバー上で右クリック: プロファイル 1〜5 指定",
		callback = L"script Artemis.Agents.QuickRunRestock()",
	},
	[5709] = {
		id       = 5709,
		iconId   = 625,
		cat      = "drs",
		name     = "装備セット着用 [Dress]",
		detail   = "記憶した全身装備セットを ActionGate 経由で安全・確実に自動装着します。\n・ホットバー上で右クリック: 装備セット 1〜5 指定",
		callback = L"script Artemis.Agents.QuickRunDress()",
	},
	[5710] = {
		id       = 5710,
		iconId   = 637,
		cat      = "drs",
		name     = "装備セット解除 [Undress]",
		detail   = "指定した装備セットの部位を脱いでメインバックパックへ安全に収納します。\n・ホットバー上で右クリック: 装備セット 1〜5 指定",
		callback = L"script Artemis.Agents.QuickRunUndress()",
	},
}

-- UI State
Ag.ActiveTab        = "organizer" -- "organizer", "restock", "vendor", "dress", "scavenger"
Ag.VendorSubMode    = "buy"       -- "buy" or "sell"
Ag.CurrentPage      = 1
Ag.ShowHelpGuide    = false
Ag.ShowPresetPanel  = false
Ag.LastPresetNote   = ""
Ag.TargetMode       = nil         -- "register_item", "set_bag", "run_org_target", "run_res_target"
Ag.TargetMeta       = nil

-- Runtime Data Tables
Ag.Profiles         = {} -- Ag.Profiles[cat][1..5] = { name, bagId, closeAfter, magicMode, rules = {} }
Ag.ActiveProfile    = { org = 1, res = 1, buy = 1, sel = 1, drs = 1, scv = 1 }
Ag.CustomItemNames  = {} -- [objType] = "string"
Ag.ScavengedRecent  = {} -- [objectId] = expireSec
Ag.OrganizedCorpses = {} -- [corpseId] = true

local function W(str)
	if type(str) == "wstring" then
		return str
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function S(val)
	if val == nil then return "" end
	if type(val) == "wstring" then
		if Artemis and Artemis.S then
			return Artemis.S(val) or ""
		end
		return WStringToString(val) or ""
	end
	return tostring(val)
end

local function IsCleanUTF8Text(str)
	if type(str) ~= "string" or str == "" then
		return false
	end
	-- Reject UTF-8 replacement char U+FFFD (EF BF BD), C0 control bytes, or known CP932->UTF8 mojibake remnants
	if string.find(str, "\239\191\189", 1, true)
		or string.find(str, "錠E", 1, true)
		or string.find(str, "[%z\1-\8\11\12\14-\31]") then
		return false
	end
	local i, n = 1, #str
	while i <= n do
		local b1 = string.byte(str, i)
		if b1 < 0x80 then
			i = i + 1
		elseif b1 >= 0xC2 and b1 <= 0xDF then
			local b2 = string.byte(str, i + 1)
			if not b2 or b2 < 0x80 or b2 > 0xBF then return false end
			i = i + 2
		elseif b1 >= 0xE0 and b1 <= 0xEF then
			local b2, b3 = string.byte(str, i + 1, i + 2)
			if not b2 or not b3 or b2 < 0x80 or b2 > 0xBF or b3 < 0x80 or b3 > 0xBF then return false end
			i = i + 3
		elseif b1 >= 0xF0 and b1 <= 0xF4 then
			local b2, b3, b4 = string.byte(str, i + 1, i + 3)
			if not b2 or not b3 or not b4 or b2 < 0x80 or b2 > 0xBF or b3 < 0x80 or b3 > 0xBF or b4 < 0x80 or b4 > 0xBF then
				return false
			end
			i = i + 4
		else
			return false
		end
	end
	return true
end

local function NotifyUser(msg, isOverhead)
	local textW = W(msg)
	if isOverhead and WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, textW, 1152, true)
	end
	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, W("[Agent] " .. tostring(msg)), SystemData.ChatLogFilters.SYSTEM)
	end
end

----------------------------------------------------------------
-- 1. Paperdoll 19 Equipment Slot Definitions & Japanese Presets
----------------------------------------------------------------
Ag.EQUIP_SLOTS = {
	{ slot = 4,  name = "右手武器" },
	{ slot = 10, name = "左手・盾" },
	{ slot = 1,  name = "頭 (Head)" },
	{ slot = 2,  name = "首 (Neck)" },
	{ slot = 7,  name = "胴 (Chest)" },
	{ slot = 3,  name = "腕 (Arms)" },
	{ slot = 5,  name = "手 (Gloves)" },
	{ slot = 6,  name = "脚 (Legs)" },
	{ slot = 13, name = "靴・タロン" },
	{ slot = 18, name = "イヤリング" },
	{ slot = 8,  name = "指輪 (Ring)" },
	{ slot = 14, name = "腕輪 (Brace)" },
	{ slot = 9,  name = "タリスマン" },
	{ slot = 17, name = "背中・矢筒" },
	{ slot = 11, name = "ローブ" },
	{ slot = 12, name = "帯・サッシュ" },
	{ slot = 16, name = "エプロン・腰" },
	{ slot = 15, name = "シャツ" },
	{ slot = 19, name = "スカート・腰布" },
}

Ag.SLOT_NAME_MAP = {}
for _, s in ipairs(Ag.EQUIP_SLOTS) do
	Ag.SLOT_NAME_MAP[s.slot] = s.name
end

Ag.PRESET_GROUPS = {
	{
		id    = "currency",
		title = "◆ 通貨・貴重品・地図",
		items = {
			{ type = 3821, hue = 0,  defQty = 5000, name = "ゴールド (Gold Coin)" },
			{ type = 5360, hue = -1, defQty = 1,    name = "銀行小切手 (Bank Check)" },
			{ type = 5356, hue = -1, defQty = 1,    name = "宝の地図 (Treasure Map)" },
			{ type = 3824, hue = -1, defQty = 1,    name = "SOSボトル / メッセージ" },
			{ type = 3712, hue = -1, defQty = 1,    name = "木箱 / パラゴン箱" },
			{ type = 2475, hue = -1, defQty = 1,    name = "金属箱 / パラゴン箱" },
		},
	},
	{
		id    = "gems",
		title = "◆ 宝石 全9種 (Gems)",
		items = {
			{ type = 3855, hue = 0, defQty = 20, name = "スターサファイア" },
			{ type = 3856, hue = 0, defQty = 20, name = "エメラルド" },
			{ type = 3857, hue = 0, defQty = 20, name = "サファイア" },
			{ type = 3859, hue = 0, defQty = 20, name = "ルビー" },
			{ type = 3861, hue = 0, defQty = 20, name = "シトリン" },
			{ type = 3862, hue = 0, defQty = 20, name = "アメジスト" },
			{ type = 3864, hue = 0, defQty = 20, name = "トルマリン" },
			{ type = 3877, hue = 0, defQty = 20, name = "琥珀 (Amber)" },
			{ type = 3878, hue = 0, defQty = 20, name = "ダイヤモンド" },
		},
	},
	{
		id    = "magery_regs",
		title = "◆ 魔法秘薬 全8種 (Magery)",
		items = {
			{ type = 3962, hue = 0, defQty = 50, name = "Black Pearl (黒真珠)" },
			{ type = 3963, hue = 0, defQty = 50, name = "Bloodmoss (血苔)" },
			{ type = 3972, hue = 0, defQty = 50, name = "Garlic (ニンニク)" },
			{ type = 3973, hue = 0, defQty = 50, name = "Ginseng (高麗人参)" },
			{ type = 3974, hue = 0, defQty = 50, name = "Mandrake Root (マンドレイク)" },
			{ type = 3976, hue = 0, defQty = 50, name = "Nightshade (ナイトシェイド)" },
			{ type = 3980, hue = 0, defQty = 50, name = "Sulfurous Ash (硫黄灰)" },
			{ type = 3981, hue = 0, defQty = 50, name = "Spider's Silk (蜘蛛の糸)" },
		},
	},
	{
		id    = "necro_regs",
		title = "◆ 霊媒秘薬 全5種 (Necromancy)",
		items = {
			{ type = 3960, hue = 0, defQty = 50, name = "Batwing (コウモリの翼)" },
			{ type = 3983, hue = 0, defQty = 50, name = "Grave Dust (墓場の砂)" },
			{ type = 3965, hue = 0, defQty = 50, name = "Daemon Blood (悪魔の血)" },
			{ type = 3982, hue = 0, defQty = 50, name = "Nox Crystal (毒結晶)" },
			{ type = 3978, hue = 0, defQty = 50, name = "Pig Iron (銑鉄)" },
		},
	},
	{
		id    = "mystic_regs",
		title = "◆ 神秘秘薬 全4種 (Mysticism)",
		items = {
			{ type = 3961,  hue = 0, defQty = 50, name = "Bone (骨)" },
			{ type = 16382, hue = 0, defQty = 50, name = "Dragon's Blood (竜の血)" },
			{ type = 3969,  hue = 0, defQty = 50, name = "Fertile Dirt (肥沃な土)" },
			{ type = 3968,  hue = 0, defQty = 50, name = "Daemon Bone (悪魔の骨)" },
		},
	},
	{
		id    = "consumables",
		title = "◆ 包帯・POT・矢・戦闘消耗品",
		items = {
			{ type = 3617,  hue = 0,    defQty = 150, name = "きれいな包帯 (Bandage)" },
			{ type = 3852,  hue = 0,    defQty = 15,  name = "回復POT [黄] (Heal)" },
			{ type = 3847,  hue = 0,    defQty = 15,  name = "解毒POT [橙] (Cure)" },
			{ type = 3851,  hue = 0,    defQty = 15,  name = "活力POT [赤] (Refresh)" },
			{ type = 3849,  hue = 0,    defQty = 10,  name = "筋力POT [白] (Strength)" },
			{ type = 3848,  hue = 0,    defQty = 10,  name = "敏捷POT [青] (Agility)" },
			{ type = 3853,  hue = 0,    defQty = 10,  name = "爆発POT [紫] (Explosion)" },
			{ type = 12248, hue = 1160, defQty = 10,  name = "魔法のリンゴ (Enchanted Apple)" },
			{ type = 4129,  hue = -1,   defQty = 10,  name = "オレンジの花びら" },
			{ type = 3903,  hue = 0,    defQty = 300, name = "矢 (Arrow)" },
			{ type = 7163,  hue = 0,    defQty = 300, name = "クロスボウ矢 (Bolt)" },
		},
	},
	{
		id    = "resources",
		title = "◆ 生産素材・空容器 (色不問)",
		items = {
			{ type = 7154, hue = -1, defQty = 100, name = "インゴット各種 (Ingot)" },
			{ type = 7127, hue = -1, defQty = 100, name = "板材各種 (Board)" },
			{ type = 7133, hue = -1, defQty = 100, name = "丸太各種 (Log)" },
			{ type = 4225, hue = -1, defQty = 100, name = "カット革各種 (Cut Leather)" },
			{ type = 4217, hue = -1, defQty = 50,  name = "生皮各種 (Hides)" },
			{ type = 7121, hue = -1, defQty = 100, name = "羽根 (Feather)" },
			{ type = 3854, hue = 0,  defQty = 50,  name = "空き瓶 (Empty Bottle)" },
			{ type = 3636, hue = 0,  defQty = 50,  name = "空スクロール (Blank Scroll)" },
		},
	},
}

Ag.PRESET_NAME_MAP = {}
for _, grp in ipairs(Ag.PRESET_GROUPS) do
	for _, it in ipairs(grp.items) do
		if not Ag.PRESET_NAME_MAP[it.type] then
			Ag.PRESET_NAME_MAP[it.type] = it.name
		end
	end
end

Ag.DEFAULT_PROFILE_NAMES = {
	org = { "戦利品回収", "宝石・秘薬", "素材仕分け", "マジック回収", "整理予備 5" },
	res = { "標準狩り補充", "対人・ボス補充", "メイジ秘薬補充", "戦士POT・包帯", "補充セット 5" },
	buy = { "秘薬まとめ買い", "空瓶・スクロ購入", "矢・消耗品購入", "生産素材購入", "購入リスト 5" },
	sel = { "宝石一括売却", "戦利品売却", "生産品売却", "不用品売却", "売却リスト 5" },
	drs = { "主力装備セット", "幸運装備セット", "対人・抵抗装備", "生産・採集装備", "予備装備 5" },
	scv = { "足元ゴールド回収", "矢・ボルト回収", "秘薬・宝石回収", "イベント品回収", "地面回収 5" },
}

----------------------------------------------------------------
-- 2. Item Name & Backpack / Container Helpers
----------------------------------------------------------------
function Ag.GetCategoryKeyForUI()
	if Ag.ActiveTab == "organizer" then return "org" end
	if Ag.ActiveTab == "restock"   then return "res" end
	if Ag.ActiveTab == "vendor"    then return (Ag.VendorSubMode == "sell") and "sel" or "buy" end
	if Ag.ActiveTab == "dress"     then return "drs" end
	if Ag.ActiveTab == "scavenger" then return "scv" end
	return "org"
end

function Ag.GetPlayerBackpackId()
	if ContainerWindow and ContainerWindow.PlayerBackpack and ContainerWindow.PlayerBackpack ~= 0 then
		return tonumber(ContainerWindow.PlayerBackpack) or 0
	end
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
		local slot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
		if slot and tonumber(slot.objectId) and tonumber(slot.objectId) > 0 then
			return tonumber(slot.objectId)
		end
	end
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll[pid] then
		return tonumber(WindowData.Paperdoll[pid].backpackId) or 0
	end
	return 0
end

function Ag.EnsurePlayerPaperdollData(pid)
	pid = tonumber(pid) or ((WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0)
	if pid <= 0 or not WindowData or not WindowData.Paperdoll then
		return nil
	end
	if not WindowData.Paperdoll[pid] and RegisterWindowData and WindowData.Paperdoll.Type then
		pcall(RegisterWindowData, WindowData.Paperdoll.Type, pid)
	end
	return WindowData.Paperdoll[pid]
end

function Ag.WithContainerData(containerId, callbackFn)
	containerId = tonumber(containerId) or 0
	if containerId <= 0 or type(callbackFn) ~= "function" or not WindowData or not WindowData.ContainerWindow then
		return nil
	end
	local existed = (WindowData.ContainerWindow[containerId] ~= nil)
	if not existed and RegisterWindowData and WindowData.ContainerWindow.Type then
		pcall(RegisterWindowData, WindowData.ContainerWindow.Type, containerId)
	end
	local cData = WindowData.ContainerWindow[containerId]
	local ok, result = pcall(callbackFn, cData)
	if not existed and UnregisterWindowData and WindowData.ContainerWindow.Type then
		local isOpenWin = DoesWindowNameExist("ContainerWindow_" .. tostring(containerId))
			or (ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[containerId] ~= nil)
		if not isOpenWin then
			pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, containerId)
		end
	end
	if ok then
		return result
	end
	return nil
end

function Ag.SafeInspectObject(objectId)
	objectId = tonumber(objectId) or 0
	if objectId <= 0 or not WindowData or not WindowData.ObjectInfo then
		return nil
	end
	local existed = (WindowData.ObjectInfo[objectId] ~= nil)
	if not existed and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
	end
	local inf = WindowData.ObjectInfo[objectId]
	local lastSrc = (ContainerWindow and ContainerWindow.LastDraggedSource and tonumber(ContainerWindow.LastDraggedSource.objectId) == objectId)
		and ContainerWindow.LastDraggedSource
		or nil
	local res = nil
	if inf or lastSrc then
		local resolvedType = (inf and tonumber(inf.objectType)) or (lastSrc and tonumber(lastSrc.objectType)) or 0
		local resolvedHue  = (inf and tonumber(inf.hueId)) or (lastSrc and tonumber(lastSrc.hueId)) or 0
		local resolvedQty  = (inf and tonumber(inf.quantity)) or (lastSrc and tonumber(lastSrc.origQty)) or 1
		local resolvedName = (inf and inf.name) and S(inf.name) or ""
		if resolvedName == "" and ItemProperties and ItemProperties.GetObjectProperties then
			local okP, propLines = pcall(ItemProperties.GetObjectProperties, objectId, nil, "agent_inspect")
			if okP and type(propLines) == "table" and propLines[1] then
				resolvedName = S(propLines[1])
			end
		end
		res = {
			id       = objectId,
			type     = resolvedType,
			hue      = resolvedHue,
			quantity = resolvedQty,
			name     = resolvedName,
			contId   = (inf and tonumber(inf.containerId)) or (lastSrc and tonumber(lastSrc.containerId)) or 0,
		}
	end
	if not existed and UnregisterWindowData then
		local canUnreg = true
		if ContainerWindow and ContainerWindow.CanUnregisterObjectInfo then
			canUnreg = ContainerWindow.CanUnregisterObjectInfo(objectId)
		end
		if canUnreg then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objectId)
		end
	end
	return res
end

function Ag.RememberItemName(objType, rawName)
	objType = tonumber(objType) or 0
	if objType <= 0 or not rawName or rawName == "" then return end
	if Ag.PRESET_NAME_MAP[objType] then return end
	-- Strip leading stack count like "50 " or HTML tags
	local clean = string.gsub(tostring(rawName), "<[^>]+>", "")
	clean = string.gsub(clean, "^%s*%d+%s+", "")
	clean = string.gsub(clean, "^%s+", "")
	clean = string.gsub(clean, "%s+$", "")
	if clean == "" then return end
	if string.len(clean) > 48 then
		clean = string.sub(clean, 1, 48)
	end
	Ag.CustomItemNames[objType] = clean
	local DS = Artemis.DataStore
	if DS and DS.SaveWString then
		local ws = W(clean)
		if wstring and wstring.len and wstring.len(ws) > 22 then
			ws = wstring.sub(ws, 1, 22)
		end
		DS.SaveWString("Artemis_Ag_IN_" .. tostring(objType), ws)
	end
end

function Ag.ResolveItemName(objType)
	objType = tonumber(objType) or 0
	if objType <= 0 then return "不明なアイテム" end
	if Ag.PRESET_NAME_MAP[objType] then
		return Ag.PRESET_NAME_MAP[objType]
	end
	if Ag.CustomItemNames[objType] and Ag.CustomItemNames[objType] ~= "" then
		return Ag.CustomItemNames[objType]
	end
	local DS = Artemis.DataStore
	if DS and DS.LoadWString then
		local savedW = DS.LoadWString("Artemis_Ag_IN_" .. tostring(objType), L"")
		if savedW and savedW ~= L"" then
			local s = S(savedW)
			if IsCleanUTF8Text(s) then
				Ag.CustomItemNames[objType] = s
				return s
			end
		end
	end
	if GetStringFromTid then
		local tid = nil
		if objType < 16384 then
			tid = 1020000 + objType
		elseif objType < 32768 then
			tid = 1095256 + (objType - 16384)
		elseif objType < 65536 then
			tid = 1116792 + (objType - 32768)
		end
		if tid then
			local ok, wStr = pcall(GetStringFromTid, tid)
			if ok and wStr and wStr ~= L"" then
				local s = S(wStr)
				if s ~= "" then
					Ag.CustomItemNames[objType] = s
					return s
				end
			end
		end
	end
	return string.format("Item Type #%d", objType)
end

----------------------------------------------------------------
-- 3. Chunked Persistence (100% Independent Artemis_Ag_* Keys)
----------------------------------------------------------------
local ALL_CATS = { "org", "res", "buy", "sel", "drs", "scv" }

function Ag.SaveProfile(cat, pIdx)
	local DS = Artemis.DataStore
	if not DS or not Ag.Profiles[cat] or not Ag.Profiles[cat][pIdx] then return end
	local prof = Ag.Profiles[cat][pIdx]
	local prefix = string.format("Artemis_Ag_%s_P%d_", cat, pIdx)

	DS.SaveBoolean(prefix .. "Init", true)
	local wsName = W(prof.name or "")
	if wstring and wstring.len and wstring.len(wsName) > 20 then
		wsName = wstring.sub(wsName, 1, 20)
	end
	DS.SaveWString(prefix .. "Name", wsName)
	DS.SaveNumber(prefix .. "Bag", tonumber(prof.bagId) or 0)
	DS.SaveBoolean(prefix .. "Close", prof.closeAfter == true)
	DS.SaveNumber(prefix .. "Magic", tonumber(prof.magicMode) or 0)

	local rules = prof.rules or {}
	DS.SaveNumber(prefix .. "Cnt", #rules)

	local chunks = {}
	local curParts = {}
	local curLen = 0
	for i = 1, #rules do
		local r = rules[i]
		local entryStr
		if cat == "drs" then
			entryStr = string.format(
				"%d:%d:%d:%d",
				tonumber(r.slot) or 0,
				tonumber(r.id) or 0,
				tonumber(r.type) or 0,
				tonumber(r.hue) or 0
			)
		else
			entryStr = string.format(
				"%d:%d:%d",
				tonumber(r.type) or 0,
				tonumber(r.hue) or -1,
				tonumber(r.qty) or 0
			)
		end
		if curLen > 0 and (curLen + 1 + string.len(entryStr)) > 88 then
			table.insert(chunks, table.concat(curParts, "|"))
			curParts = { entryStr }
			curLen = string.len(entryStr)
		else
			table.insert(curParts, entryStr)
			curLen = curLen + (curLen > 0 and 1 or 0) + string.len(entryStr)
		end
	end
	if #curParts > 0 then
		table.insert(chunks, table.concat(curParts, "|"))
	end

	local prevChunks = tonumber(DS.LoadNumber(prefix .. "Chk", 0)) or 0
	DS.SaveNumber(prefix .. "Chk", #chunks)
	for k = 1, #chunks do
		DS.SaveString(prefix .. "C" .. tostring(k), chunks[k])
	end
	for k = #chunks + 1, prevChunks do
		DS.SaveString(prefix .. "C" .. tostring(k), "")
	end
end

function Ag.LoadAllProfiles()
	local DS = Artemis.DataStore
	for _, cat in ipairs(ALL_CATS) do
		Ag.Profiles[cat] = {}
		local act = DS and tonumber(DS.LoadNumber("Artemis_Ag_Act_" .. cat, 1)) or 1
		if act < 1 or act > Ag.MAX_PROFILES then act = 1 end
		Ag.ActiveProfile[cat] = math.floor(act)

		for p = 1, Ag.MAX_PROFILES do
			local prefix = string.format("Artemis_Ag_%s_P%d_", cat, p)
			local defName = (Ag.DEFAULT_PROFILE_NAMES[cat] and Ag.DEFAULT_PROFILE_NAMES[cat][p]) or ("プロファイル " .. tostring(p))
			local isInit  = DS and DS.LoadBoolean(prefix .. "Init", false) == true
			local nameW   = DS and DS.LoadWString(prefix .. "Name", L"") or L""
			local rawName = (nameW ~= L"") and S(nameW) or ""
			local nameStr = defName
			if rawName ~= "" then
				if IsCleanUTF8Text(rawName) then
					nameStr = rawName
				elseif DS and DS.SaveWString then
					-- Auto-heal any profile name previously corrupted by CP932 WStringToString
					DS.SaveWString(prefix .. "Name", W(defName))
				end
			end
			local bagId   = DS and tonumber(DS.LoadNumber(prefix .. "Bag", 0)) or 0
			local closeAf = DS and (DS.LoadBoolean(prefix .. "Close", false) == true) or false
			local magicMd = DS and tonumber(DS.LoadNumber(prefix .. "Magic", 0)) or 0
			local rules   = {}

			if isInit and DS then
				local numChunks = tonumber(DS.LoadNumber(prefix .. "Chk", 0)) or 0
				for k = 1, numChunks do
					local raw = DS.LoadString(prefix .. "C" .. tostring(k), "")
					if type(raw) == "string" and raw ~= "" then
						for token in string.gmatch(raw, "([^|]+)") do
							if cat == "drs" then
								local sl, oid, tp, hu = string.match(token, "^(%-?%d+):(%-?%d+):(%-?%d+):(%-?%d+)$")
								sl  = tonumber(sl) or 0
								oid = tonumber(oid) or 0
								tp  = tonumber(tp) or 0
								hu  = tonumber(hu) or 0
								if sl >= 1 and sl <= 19 and (oid > 0 or tp > 0) then
									table.insert(rules, { slot = sl, id = oid, type = tp, hue = hu })
								end
							else
								local tp, hu, qt = string.match(token, "^(%-?%d+):(%-?%d+):(%-?%d+)$")
								tp = tonumber(tp) or 0
								hu = tonumber(hu)
								qt = tonumber(qt) or 0
								if tp > 0 then
									table.insert(rules, { type = tp, hue = (hu ~= nil and hu or -1), qty = math.max(0, qt) })
								end
							end
						end
					end
				end
			elseif not isInit and cat == "scv" and p == 1 then
				-- Pre-seed Scavenger Profile 1 with Gold Coin so turning Scavenger ON works out of the box
				table.insert(rules, { type = 3821, hue = -1, qty = 0 })
			end

			Ag.Profiles[cat][p] = {
				name       = nameStr,
				bagId      = bagId,
				closeAfter = closeAf,
				magicMode  = magicMd,
				rules      = rules,
			}
		end
	end
end

function Ag.GetActiveProfileObj(cat)
	cat = cat or Ag.GetCategoryKeyForUI()
	local pIdx = Ag.ActiveProfile[cat] or 1
	return Ag.Profiles[cat] and Ag.Profiles[cat][pIdx], pIdx
end

function Ag.SetActiveProfile(cat, pIdx)
	if not Ag.Profiles[cat] then return end
	pIdx = math.max(1, math.min(Ag.MAX_PROFILES, math.floor(tonumber(pIdx) or 1)))
	Ag.ActiveProfile[cat] = pIdx
	if Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_Ag_Act_" .. cat, pIdx)
	end
	Ag.CurrentPage = 1
	Ag.RefreshUI()
end

function Ag.SaveActiveProfileIndex(cat)
	cat = cat or Ag.GetCategoryKeyForUI()
	local pIdx = math.max(1, math.min(Ag.MAX_PROFILES, math.floor(tonumber(Ag.ActiveProfile[cat]) or 1)))
	Ag.ActiveProfile[cat] = pIdx
	if Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_Ag_Act_" .. cat, pIdx)
	end
end

----------------------------------------------------------------
-- 4. Rule Manipulation & Item Registration (Drop / Target / Preset)
----------------------------------------------------------------
function Ag.AddOrUpdateItemRule(cat, objType, hueId, defaultQty, rawName)
	objType = tonumber(objType) or 0
	if objType <= 0 or cat == "drs" then return false end
	local prof, pIdx = Ag.GetActiveProfileObj(cat)
	if not prof then return false end

	if rawName and rawName ~= "" then
		Ag.RememberItemName(objType, rawName)
	end
	Ag.ShowHelpGuide = false

	-- Default quantity policy:
	-- Organizer / Sell / Scavenger: 0 (= Move/Sell/Pick ALL)
	-- Restock / Buy: defaultQty or 20
	local initQty = tonumber(defaultQty)
	if initQty == nil then
		if cat == "res" or cat == "buy" then
			initQty = 20
		else
			initQty = 0
		end
	end

	-- Normalize hue: default to -1 (色不問 / Any Hue) when hueId == -1, or exact hue when >= 0
	local normHue = (hueId ~= nil) and (tonumber(hueId) or 0) or -1

	for _, r in ipairs(prof.rules) do
		if r.type == objType and (r.hue == normHue or r.hue == -1) then
			if (cat == "res" or cat == "buy") and initQty > 0 then
				r.qty = initQty
			end
			Ag.SaveProfile(cat, pIdx)
			Ag.RefreshUI()
			return true
		end
	end

	table.insert(prof.rules, {
		type = objType,
		hue  = normHue,
		qty  = math.max(0, math.floor(initQty)),
	})
	Ag.SaveProfile(cat, pIdx)
	Ag.CurrentPage = math.max(1, math.ceil(#prof.rules / Ag.ROWS_PER_PAGE))
	Ag.RefreshUI()
	return true
end

function Ag.RegisterObjectSerial(objectId, catOverride)
	local cat = catOverride or Ag.GetCategoryKeyForUI()
	local info = Ag.SafeInspectObject(objectId)
	if not info or info.type <= 0 then
		NotifyUser("対象アイテムの情報を取得できませんでした。", true)
		return false
	end

	if cat == "drs" then
		-- If registering single item onto Dress set, check if currently equipped or find slot/store in backpack
		local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		local pd  = Ag.EnsurePlayerPaperdollData(pid)
		local foundSlot = 0
		if pid > 0 and pd then
			for _, sd in ipairs(Ag.EQUIP_SLOTS) do
				local st = pd[sd.slot]
				if st and tonumber(st.slotId) == objectId then
					foundSlot = sd.slot
					break
				end
			end
		end
		if foundSlot == 0 then
			NotifyUser("装備セットへの個別追加は、一度キャラクターに装着した状態で指定するか『今の全身装備を記憶』を押してください。", true)
			return false
		end
		Ag.RememberItemName(info.type, info.name)
		local prof, pIdx = Ag.GetActiveProfileObj("drs")
		local updated = false
		for _, r in ipairs(prof.rules) do
			if r.slot == foundSlot then
				r.id   = objectId
				r.type = info.type
				r.hue  = info.hue
				updated = true
				break
			end
		end
		if not updated then
			table.insert(prof.rules, { slot = foundSlot, id = objectId, type = info.type, hue = info.hue })
		end
		Ag.SaveProfile("drs", pIdx)
		Ag.RefreshUI()
		NotifyUser(string.format("装備枠 [%s] に %s を登録しました。", Ag.SLOT_NAME_MAP[foundSlot] or "", Ag.ResolveItemName(info.type)), true)
		return true
	end

	local defQty = (cat == "res" or cat == "buy") and math.max(1, info.quantity or 20) or 0
	-- For Organizer / Scavenger / Sell, default hue to -1 (Any Hue) if standard hue 0 so colored stacks also match cleanly unless toggled
	local regHue = (info.hue and info.hue > 0) and info.hue or ((cat == "org" or cat == "scv") and -1 or 0)
	Ag.AddOrUpdateItemRule(cat, info.type, regHue, defQty, info.name)
	NotifyUser(string.format("『%s』をリストに登録しました。", Ag.ResolveItemName(info.type)), true)
	return true
end

function Ag.TryConsumeDraggedItem()
	if not (SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM) then
		return false
	end

	local cur     = (DragWindow and DragWindow.CurrentItem) or (DragWindow and DragWindow.LastDraggedItem) or nil
	local lastSrc = ContainerWindow and ContainerWindow.LastDraggedSource or nil
	local objId   = tonumber(SystemData.DragItem.itemId)
		or (cur and tonumber(cur.itemId))
		or (lastSrc and tonumber(lastSrc.objectId))
		or 0
	local objType = tonumber(SystemData.DragItem.itemType)
		or (cur and tonumber(cur.objectType))
		or (lastSrc and tonumber(lastSrc.objectType))
		or 0
	local objHue  = tonumber(SystemData.DragItem.itemHueId)
		or (cur and tonumber(cur.hueId))
		or (lastSrc and tonumber(lastSrc.hueId))
		or 0
	local qty     = tonumber(SystemData.DragItem.DragAmount)
		or (cur and tonumber(cur.amount))
		or (lastSrc and tonumber(lastSrc.dragAmount))
		or 1

	local info = (objId > 0) and Ag.SafeInspectObject(objId) or nil
	if info and info.type > 0 then
		objType = info.type
		objHue  = info.hue
	end

	-- Return dragged item safely back to its source slot (or player backpack fallback) so it is NEVER dropped on the ground!
	local droppedOk = false
	if DragSlotDropObjectToSource then
		local ok, res = pcall(DragSlotDropObjectToSource)
		droppedOk = (ok and res == true)
	end
	if not droppedOk and DragSlotDropObjectToObject and WindowData and WindowData.PlayerStatus and (tonumber(WindowData.PlayerStatus.PlayerId) or 0) > 0 then
		pcall(DragSlotDropObjectToObject, WindowData.PlayerStatus.PlayerId)
	end
	if DragWindow then
		DragWindow.SplitDragSource  = nil
		DragWindow.PendingSplitInfo = nil
	end
	if ContainerWindow then
		ContainerWindow.LastDraggedSource = nil
	end

	Ag.ShowHelpGuide   = false
	Ag.ShowPresetPanel = false
	local cat = Ag.GetCategoryKeyForUI()
	if cat == "drs" and objId > 0 then
		Ag.RegisterObjectSerial(objId, "drs")
		return true
	end
	if objType > 0 then
		local defQty = (cat == "res" or cat == "buy") and math.max(1, qty) or 0
		local regHue = (objHue > 0) and objHue or ((cat == "org" or cat == "scv") and -1 or 0)
		Ag.AddOrUpdateItemRule(cat, objType, regHue, defQty, info and info.name)
		NotifyUser(string.format("ドラッグ登録: 『%s』をリストに追加しました。", Ag.ResolveItemName(objType)), true)
		return true
	end
	return false
end

function Ag.HandleDropZoneClick()
	if Ag.TryConsumeDraggedItem() then
		return
	end
	-- Not dragging an item -> start interactive Target Picker
	Ag.StartTargetMode("register_item")
end

function Ag.EnsureTargetListener()
	local lWin = Ag.ListenerWinName
	if not DoesWindowNameExist(lWin) then
		CreateWindowFromTemplate(lWin, "ArtemisCardTemplate", "Root")
		WindowSetDimensions(lWin, 1, 1)
		WindowSetAlpha(lWin, 0.0)
		if WindowSetHandleInput then
			WindowSetHandleInput(lWin, false)
		end
	end
	WindowSetShowing(lWin, true)
	return lWin
end

function Ag.StartTargetMode(mode, meta)
	if not RequestTargetInfo then return end
	ArtemisAgents = Ag
	Ag.TargetMode = mode
	Ag.TargetMeta = meta
	if mode == "register_item" then
		NotifyUser("登録したいアイテムをカバン内または装備欄でクリックしてください（右クリックで中止）。", true)
	elseif mode == "set_bag" then
		if Ag.ActiveTab == "restock" then
			NotifyUser("補充元の箱・バッグ（または自分のカバンで自動検出に戻す）をクリックしてください。", true)
		else
			NotifyUser("仕分け先のバッグ・小袋（自分のメインカバンを選ぶと標準に戻ります）をクリックしてください。", true)
		end
	elseif mode == "run_org_target" then
		NotifyUser("整理・回収したい箱や死体をクリックしてください。", true)
	elseif mode == "run_res_target" then
		NotifyUser("補充元の箱または銀行ボックスをクリックしてください。", true)
	end
	local lWin = Ag.EnsureTargetListener()
	WindowUnregisterEventHandler(lWin, SystemData.Events.TARGET_SEND_ID_CLIENT)
	RequestTargetInfo()
	WindowRegisterEventHandler(lWin, SystemData.Events.TARGET_SEND_ID_CLIENT, "ArtemisAgents.OnTargetInfoReceived")
end

function Ag.OnTargetInfoReceived()
	if DoesWindowNameExist(Ag.ListenerWinName) then
		WindowUnregisterEventHandler(Ag.ListenerWinName, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	local mode = Ag.TargetMode
	local meta = Ag.TargetMeta
	Ag.TargetMode = nil
	Ag.TargetMeta = nil

	local objectId = (SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId)) or 0
	if not mode then
		return
	end
	if objectId <= 0 then
		NotifyUser("ターゲット指定をキャンセルしました。", false)
		return
	end

	Ag.ShowHelpGuide   = false
	Ag.ShowPresetPanel = false

	if mode == "register_item" then
		Ag.RegisterObjectSerial(objectId)
	elseif mode == "set_bag" then
		local cat = (meta and meta.cat) or Ag.GetCategoryKeyForUI()
		local prof, pIdx = Ag.GetActiveProfileObj(cat)
		if prof then
			local bpId = Ag.GetPlayerBackpackId()
			local pid  = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
			if objectId == bpId or objectId == pid then
				prof.bagId = 0
				NotifyUser(cat == "res" and "補充元を『開いている銀行/箱の自動検出』に設定しました。" or "仕分け先を『自分のメインバックパック』に設定しました。", true)
			else
				prof.bagId = objectId
				local inf = Ag.SafeInspectObject(objectId)
				if inf and inf.name ~= "" then
					Ag.RememberItemName(inf.type, inf.name)
				end
				NotifyUser(string.format("対象コンテナ (#%d) を設定しました。", objectId), true)
			end
			Ag.SaveProfile(cat, pIdx)
			Ag.RefreshUI()
		end
	elseif mode == "run_org_target" then
		local pIdx = meta and meta.profileIdx
		local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
		if cData and (tonumber(cData.numItems) or 0) > 0 then
			Ag.RunOrganizerOnContainer(objectId, { profileIdx = pIdx })
		else
			UserActionUseItem(objectId, false)
			Ag.QueuePendingContainerAction("org", objectId, pIdx)
		end
	elseif mode == "run_res_target" then
		local pIdx = meta and meta.profileIdx
		local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
		if cData and (tonumber(cData.numItems) or 0) > 0 then
			Ag.RunRestock(objectId, pIdx)
		else
			UserActionUseItem(objectId, false)
			Ag.QueuePendingContainerAction("res", objectId, pIdx)
		end
	end
end

function Ag.QueuePendingContainerAction(jobKind, containerId, profileIdx)
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	Ag._PendingContainerJob = {
		kind       = jobKind,
		cid        = containerId,
		profileIdx = profileIdx,
		startedAt  = now,
		deadlineAt = now + 3.0,
	}
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("AgentPendingContainer", "fast", Ag.OnPendingContainerTick)
	end
end

function Ag.OnPendingContainerTick()
	local job = Ag._PendingContainerJob
	if not job then
		if Artemis.Scheduler then
			Artemis.Scheduler.Unregister("AgentPendingContainer")
		end
		return
	end
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[job.cid]
	local isOpen = DoesWindowNameExist("ContainerWindow_" .. tostring(job.cid))
		or (ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[job.cid] ~= nil)

	if cData and ((tonumber(cData.numItems) or 0) > 0 or (isOpen and (now - job.startedAt) >= 0.45)) then
		Ag._PendingContainerJob = nil
		if Artemis.Scheduler then
			Artemis.Scheduler.Unregister("AgentPendingContainer")
		end
		if job.kind == "org" then
			Ag.RunOrganizerOnContainer(job.cid, { profileIdx = job.profileIdx })
		elseif job.kind == "res" then
			Ag.RunRestock(job.cid, job.profileIdx)
		end
		return
	end

	if now >= job.deadlineAt then
		Ag._PendingContainerJob = nil
		if Artemis.Scheduler then
			Artemis.Scheduler.Unregister("AgentPendingContainer")
		end
		NotifyUser("指定された箱を開けませんでした（距離が遠いか、アクセス権がありません）。", true)
	end
end

----------------------------------------------------------------
-- 5. Optional Magic Equipment Appraisal Filter (Organizer)
----------------------------------------------------------------
local NON_EQUIP_STACK_TYPES = {
	[3821] = true, [5360] = true, [3617] = true, [3903] = true, [7163] = true,
	[3962] = true, [3963] = true, [3972] = true, [3973] = true, [3974] = true,
	[3976] = true, [3980] = true, [3981] = true, [3960] = true, [3983] = true,
	[3965] = true, [3982] = true, [3978] = true, [3961] = true, [16382] = true,
	[3969] = true, [3968] = true, [3852] = true, [3847] = true, [3851] = true,
	[3848] = true, [3849] = true, [3853] = true, [3854] = true, [3636] = true,
}

function Ag.IsItemProtectedOrSubBag(objectId)
	if not ItemProperties or not ItemProperties.GetObjectPropertiesTidParams then
		return false, false
	end
	local props = ItemProperties.GetObjectPropertiesTidParams(objectId, nil, "agent_safety_check")
	if type(props) ~= "table" then
		return false, false
	end
	local isProtected = false
	local isSubBag    = false
	for _, entry in pairs(props) do
		local tid = tonumber(type(entry) == "table" and entry.tid or entry) or 0
		-- Insured (1061682), Blessed (1038021), Cursed (1049643)
		if tid == 1061682 or tid == 1038021 then
			isProtected = true
		end
		-- Container contents TID (~1_COUNT~ items, ~2_WEIGHT~ stones: 1073841 / 1072241 / 1050044)
		if tid == 1073841 or tid == 1072241 or tid == 1050044 then
			isSubBag = true
		end
	end
	return isProtected, isSubBag
end

function Ag.EvaluateMagicItem(objectId, magicMode, itemInfo)
	magicMode = tonumber(magicMode) or 0
	if magicMode <= 0 or not objectId or objectId <= 0 then
		return false
	end
	if itemInfo then
		if (tonumber(itemInfo.quantity) or 1) > 1 or NON_EQUIP_STACK_TYPES[tonumber(itemInfo.objectType) or 0] then
			return false
		end
	end
	if not ItemProperties or not ItemProperties.GetObjectProperties then
		return false
	end

	local lines = ItemProperties.GetObjectProperties(objectId, nil, "agent_magic_eval")
	if type(lines) ~= "table" or #lines < 2 then
		return false
	end

	local hasAFOrSlayer = false
	local score = 0
	for i = 2, #lines do
		local ln = S(lines[i])
		local low = string.lower(ln)
		if string.find(low, "artifact rarity") or string.find(ln, "アーティファクト") then
			hasAFOrSlayer = true
			score = score + 120
		elseif string.find(low, "slayer") or string.find(ln, "特効") then
			hasAFOrSlayer = true
			score = score + 65
		elseif string.find(low, "splintering") or string.find(ln, "破片") or string.find(low, "mana leech") or string.find(ln, "マナ吸収") then
			score = score + 35
		end

		local numStr = string.match(ln, "([%+%-]?%d+)%%?")
		local val = tonumber(numStr) or 0
		if val > 0 then
			if string.find(low, "faster casting") or string.find(ln, "ファストキャスト") then
				score = score + val * 25
			elseif string.find(low, "cast recovery") or string.find(ln, "キャストリカバリ") then
				score = score + val * 15
			elseif string.find(low, "swing speed") or string.find(ln, "速度") then
				score = score + val * 1.8
			elseif string.find(low, "hit chance") or string.find(ln, "命中") or string.find(low, "defense chance") or string.find(ln, "回避") then
				score = score + val * 2.2
			elseif string.find(low, "lower mana") or string.find(ln, "マナコスト") then
				score = score + val * 3.0
			elseif string.find(low, "spell damage") or string.find(ln, "魔法ダメージ") or string.find(low, "damage increase") or string.find(ln, "ダメージ増加") then
				score = score + val * 1.2
			elseif string.find(low, "luck") or string.find(ln, "幸運") then
				if val >= 100 then score = score + val * 0.45 end
			else
				score = score + math.min(25, val * 0.6)
			end
		end
	end

	if magicMode == 999 then
		return hasAFOrSlayer
	end
	return hasAFOrSlayer or (score >= magicMode)
end

----------------------------------------------------------------
-- 6. Execution Engines:
--    (A) Organizer  (B) Restock  (C) Vendor Buy/Sell  (D) Dress/Undress  (E) Scavenger
----------------------------------------------------------------

-- (A) ORGANIZER
function Ag.ResolveOrganizerDestination(prof)
	local bpId = Ag.GetPlayerBackpackId()
	local cfgBag = prof and tonumber(prof.bagId) or 0
	if cfgBag > 0 then
		if DoesPlayerHaveItem and DoesPlayerHaveItem(cfgBag) then
			return cfgBag, false
		end
		if ContainerWindow and ContainerWindow.PlayerBank and cfgBag == ContainerWindow.PlayerBank and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[cfgBag] then
			return cfgBag, false
		end
		-- Configured sub-bag is missing or banked -> safe automatic fallback to Main Backpack!
		return bpId, true
	end
	return bpId, false
end

function Ag.RunOrganizerOnContainer(containerId, opts)
	containerId = tonumber(containerId) or 0
	opts = opts or {}
	local pIdx = tonumber(opts.profileIdx) or Ag.ActiveProfile.org or 1
	local prof = Ag.Profiles.org and Ag.Profiles.org[pIdx]
	if not prof then return 0 end

	local hasRules = (#prof.rules > 0) or ((tonumber(prof.magicMode) or 0) > 0)
	if not hasRules then
		if not opts.silent then
			NotifyUser("整理プロファイルが空です。アイテムをドロップするかプリセットを追加してください。", true)
		end
		return 0
	end

	local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[containerId]
	if not cData or not cData.ContainedItems or (tonumber(cData.numItems) or 0) <= 0 then
		return 0
	end

	local destBag, usedFallback = Ag.ResolveOrganizerDestination(prof)
	if not destBag or destBag <= 0 or destBag == containerId then
		if destBag == containerId and not opts.silent then
			NotifyUser("整理元の箱と仕分け先バッグが同じです。別の仕分け先小袋を指定してください。", true)
		end
		return 0
	end
	if usedFallback and not opts.silent then
		NotifyUser("指定の仕分け袋が手元にないため、メインバックパックへ安全に回収します。", false)
	end

	-- Build O(1) lookup tables
	local exactMap  = {}
	local anyHueMap = {}
	local remCaps   = {}
	for rIdx, r in ipairs(prof.rules) do
		if r.hue == -1 then
			anyHueMap[r.type] = rIdx
		else
			exactMap[tostring(r.type) .. ":" .. tostring(r.hue)] = rIdx
		end
		if (tonumber(r.qty) or 0) > 0 then
			remCaps[rIdx] = tonumber(r.qty)
		end
	end

	local magicMode = tonumber(prof.magicMode) or 0
	local queued = 0
	local Gate = Artemis.ActionGate

	for i = 1, tonumber(cData.numItems) or 0 do
		local entry = cData.ContainedItems[i]
		local objId = entry and tonumber(entry.objectId) or 0
		if objId > 0 and objId ~= destBag then
			local inf = (WindowData.ObjectInfo and WindowData.ObjectInfo[objId]) or Ag.SafeInspectObject(objId)
			local oType = inf and tonumber(inf.objectType or inf.type) or 0
			local oHue  = inf and tonumber(inf.hueId or inf.hue) or 0
			local oQty  = math.max(1, inf and tonumber(inf.quantity) or 1)

			if oType > 0 then
				local matchIdx = exactMap[tostring(oType) .. ":" .. tostring(oHue)] or anyHueMap[oType]
				local moveQty  = 0
				if matchIdx then
					if remCaps[matchIdx] ~= nil then
						if remCaps[matchIdx] > 0 then
							moveQty = math.min(oQty, remCaps[matchIdx])
							remCaps[matchIdx] = remCaps[matchIdx] - moveQty
						end
					else
						moveQty = oQty
					end
				elseif magicMode > 0 and Ag.EvaluateMagicItem(objId, magicMode, inf) then
					moveQty = 1
				end

				if moveQty > 0 and Gate and Gate.Enqueue then
					local enq = Gate.Enqueue("organizer", "Org_" .. tostring(objId), function()
						MoveItemToContainer(objId, moveQty, destBag)
					end, {
						inFlightMeta = { destId = destBag, objType = oType, hueId = oHue, qty = moveQty },
					})
					if enq then
						queued = queued + 1
					end
				end
			end
		end
	end

	local bpId   = Ag.GetPlayerBackpackId()
	local bankId = ContainerWindow and ContainerWindow.PlayerBank or 0
	if queued > 0 and prof.closeAfter and containerId ~= bpId and containerId ~= bankId and Gate and Gate.Enqueue then
		Gate.Enqueue("organizer", "OrgClose_" .. tostring(containerId), function()
			local win = "ContainerWindow_" .. tostring(containerId)
			if DoesWindowNameExist(win) then
				DestroyWindow(win)
			end
		end)
	end

	if not opts.silent then
		if queued > 0 then
			NotifyUser(string.format("整理・回収キューに %d 件登録しました。", queued), true)
		else
			NotifyUser("一致する回収対象アイテムはありませんでした。", true)
		end
	end
	return queued
end

-- Compatibility alias invoked by ContainerManager header [整理] button & context menu
function Ag.RunOrganizer(containerId, profileIdx, silent)
	return Ag.RunOrganizerOnContainer(containerId, {
		profileIdx = profileIdx,
		silent     = (silent == true),
	})
end

function Ag.QuickRunOrganizer(profileIdx)
	local Gate = Artemis.ActionGate
	if Gate and Gate.IsBusy and Gate.IsBusy() then
		local stopped = tonumber(Gate.StopAll("user_toggle")) or 0
		NotifyUser(string.format("動作キューを停止しました (キャンセル: %d 件)。", stopped), true)
		return
	end

	-- Prefer open corpses first, then open non-player containers, else interactive target
	local bpId = Ag.GetPlayerBackpackId()
	local totalQueued = 0
	local foundAnyOpen = false
	if ContainerWindow and ContainerWindow.OpenContainers then
		for cid, info in pairs(ContainerWindow.OpenContainers) do
			if cid ~= bpId and DoesWindowNameExist("ContainerWindow_" .. tostring(cid)) then
				local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
				if (info and info.isCorpse) or (cData and cData.isCorpse) then
					foundAnyOpen = true
					totalQueued = totalQueued + Ag.RunOrganizerOnContainer(cid, { profileIdx = profileIdx, silent = true })
				end
			end
		end
		if not foundAnyOpen then
			for cid, _ in pairs(ContainerWindow.OpenContainers) do
				if cid ~= bpId and cid ~= (ContainerWindow.PlayerBank or 0) and DoesWindowNameExist("ContainerWindow_" .. tostring(cid)) then
					foundAnyOpen = true
					totalQueued = totalQueued + Ag.RunOrganizerOnContainer(cid, { profileIdx = profileIdx, silent = true })
				end
			end
		end
	end

	if foundAnyOpen then
		if totalQueued > 0 then
			NotifyUser(string.format("整理・回収を開始しました (%d 件)。", totalQueued), true)
		else
			NotifyUser("開いている箱に回収対象はありませんでした。", true)
		end
	else
		Ag.StartTargetMode("run_org_target", { profileIdx = profileIdx })
	end
end

-- (B) RESTOCK
function Ag.CountItemsInContainer(containerId, objType, hueFilter)
	containerId = tonumber(containerId) or 0
	if containerId <= 0 then
		return 0
	end
	local res = Ag.WithContainerData(containerId, function(cData)
		if not cData then return 0 end
		local items = cData.ContainedItems
		local n     = tonumber(cData.numItems) or 0
		local total = 0
		if items and n > 0 then
			for i = 1, n do
				local oid = items[i] and tonumber(items[i].objectId) or 0
				if oid > 0 then
					local inf = (WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or Ag.SafeInspectObject(oid)
					if inf then
						local t = tonumber(inf.objectType or inf.type) or 0
						local h = tonumber(inf.hueId or inf.hue) or 0
						if t == objType and (hueFilter == -1 or h == hueFilter) then
							total = total + math.max(1, tonumber(inf.quantity) or 1)
						end
					end
				end
			end
		end
		return total
	end)
	return tonumber(res) or 0
end

function Ag.SnapshotBackpackForRestock()
	local bpId = Ag.GetPlayerBackpackId()
	if bpId <= 0 then
		NotifyUser("自分のメインバックパックの情報を取得できません。", true)
		return
	end
	local totals = {}
	local order  = {}

	local hadContainerData = Ag.WithContainerData(bpId, function(cData)
		if not cData then return false end
		local items = cData.ContainedItems
		local n     = tonumber(cData.numItems) or 0
		for i = 1, n do
			local oid = items and items[i] and tonumber(items[i].objectId) or 0
			if oid > 0 then
				local inf = (WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or Ag.SafeInspectObject(oid)
				if inf then
					local oType = tonumber(inf.objectType or inf.type) or 0
					local oHue  = tonumber(inf.hueId or inf.hue) or 0
					local oQty  = math.max(1, tonumber(inf.quantity) or 1)
					-- Record stackables or known preset consumables; skip spellbooks/runebooks/sub-bags
					local _, isSubBag = Ag.IsItemProtectedOrSubBag(oid)
					local isConsumable = (oQty > 1) or (Ag.PRESET_NAME_MAP[oType] ~= nil and oType ~= 3712 and oType ~= 2475)
					if oType > 0 and isConsumable and not isSubBag then
						Ag.RememberItemName(oType, inf.name)
						local key = tostring(oType) .. ":" .. tostring(oHue)
						if not totals[key] then
							totals[key] = { type = oType, hue = oHue, qty = 0 }
							table.insert(order, key)
						end
						totals[key].qty = totals[key].qty + oQty
					end
				end
			end
		end
		return true
	end)

	if not hadContainerData then
		NotifyUser("先に自分のバックパックを一度開いてから押してください。", true)
		return
	end

	if #order == 0 then
		NotifyUser("カバン内に記憶対象の消耗品・スタック品が見つかりませんでした。", true)
		return
	end

	local prof, pIdx = Ag.GetActiveProfileObj("res")
	prof.rules = {}
	for _, k in ipairs(order) do
		table.insert(prof.rules, totals[k])
	end
	Ag.ShowHelpGuide = false
	Ag.SaveProfile("res", pIdx)
	Ag.CurrentPage = 1
	Ag.RefreshUI()
	NotifyUser(string.format("現在のカバン内の消耗品 %d 種類を補充目標として記憶しました！", #order), true)
end

function Ag.ResolveRestockSourceContainer(explicitSourceId, prof)
	if explicitSourceId and tonumber(explicitSourceId) and tonumber(explicitSourceId) > 0 then
		return tonumber(explicitSourceId)
	end
	local bpId = Ag.GetPlayerBackpackId()
	if prof and (tonumber(prof.bagId) or 0) > 0 then
		local cfg = tonumber(prof.bagId)
		if cfg ~= bpId and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cfg] then
			return cfg
		end
	end
	if ContainerWindow then
		local bankId = tonumber(ContainerWindow.PlayerBank) or 0
		if bankId > 0 and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bankId] then
			return bankId
		end
		if ContainerWindow.OpenContainers then
			for cid, info in pairs(ContainerWindow.OpenContainers) do
				if cid ~= bpId and DoesWindowNameExist("ContainerWindow_" .. tostring(cid)) then
					local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
					local isCorpse = (info and info.isCorpse) or (cData and cData.isCorpse)
					if not isCorpse then
						return cid
					end
				end
			end
		end
	end
	return 0
end

function Ag.RunRestock(sourceContainerId, profileIdx)
	local pIdx = tonumber(profileIdx) or Ag.ActiveProfile.res or 1
	local prof = Ag.Profiles.res and Ag.Profiles.res[pIdx]
	if not prof or #prof.rules == 0 then
		NotifyUser("補充リストが空です。『今のカバンを記憶』またはプリセット追加を行ってください。", true)
		return 0
	end

	local bpId = Ag.GetPlayerBackpackId()
	if bpId <= 0 then
		NotifyUser("自分のメインバックパックが見つかりません。", true)
		return 0
	end

	local srcId = Ag.ResolveRestockSourceContainer(sourceContainerId, prof)
	if srcId <= 0 or srcId == bpId then
		Ag.StartTargetMode("run_res_target", { profileIdx = pIdx })
		return 0
	end

	local srcData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[srcId]
	if not srcData or not srcData.ContainedItems or (tonumber(srcData.numItems) or 0) <= 0 then
		NotifyUser("補充元の箱が空か、まだ開かれていません。", true)
		return 0
	end

	local Gate = Artemis.ActionGate
	local queued = 0
	local usedFromObj = {} -- [objId] = qty already reserved in this pass

	for _, r in ipairs(prof.rules) do
		local targetQty = math.max(1, tonumber(r.qty) or 1)
		local haveNow   = Ag.CountItemsInContainer(bpId, r.type, r.hue)
		local inFlight  = (Gate and Gate.GetInFlight and Gate.GetInFlight(bpId, r.type, r.hue)) or 0
		local needed    = targetQty - (haveNow + inFlight)

		if needed > 0 then
			for i = 1, tonumber(srcData.numItems) or 0 do
				if needed <= 0 then break end
				local oid = srcData.ContainedItems[i] and tonumber(srcData.ContainedItems[i].objectId) or 0
				if oid > 0 then
					local inf = (WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or Ag.SafeInspectObject(oid)
					if inf then
						local sType = tonumber(inf.objectType or inf.type) or 0
						local sHue  = tonumber(inf.hueId or inf.hue) or 0
						local sQty  = math.max(1, tonumber(inf.quantity) or 1) - (usedFromObj[oid] or 0)
						if sQty > 0 and sType == r.type and (r.hue == -1 or sHue == r.hue) then
							local pull = math.min(needed, sQty)
							usedFromObj[oid] = (usedFromObj[oid] or 0) + pull
							needed = needed - pull
							if Gate and Gate.Enqueue then
								local dedup = string.format("Res_%d_%d", oid, usedFromObj[oid])
								local ok = Gate.Enqueue("restock", dedup, function()
									MoveItemToContainer(oid, pull, bpId)
								end, {
									inFlightMeta = { destId = bpId, objType = r.type, hueId = sHue, qty = pull },
								})
								if ok then queued = queued + 1 end
							end
						end
					end
				end
			end
		end
	end

	if queued > 0 then
		NotifyUser(string.format("不足分の補充を開始しました (%d スタック移動)。", queued), true)
	else
		NotifyUser("すべての登録アイテムが目標数に達しています（または補充元に在庫がありません）。", true)
	end
	return queued
end

function Ag.QuickRunRestock(profileIdx)
	local Gate = Artemis.ActionGate
	if Gate and Gate.IsBusy and Gate.IsBusy() then
		local stopped = tonumber(Gate.StopAll("user_toggle")) or 0
		NotifyUser(string.format("動作キューを停止しました (キャンセル: %d 件)。", stopped), true)
		return
	end
	Ag.RunRestock(nil, profileIdx)
end

-- (C) VENDOR BUY & SELL (0.00s Instant Cart Calculation for Modules/Shopkeeper.lua)
function Ag.ComputeVendorCartQuantities(isSelling, merchantItems, profileIdx)
	local cat  = isSelling and "sel" or "buy"
	local pIdx = tonumber(profileIdx) or Ag.ActiveProfile[cat] or 1
	local prof = Ag.Profiles[cat] and Ag.Profiles[cat][pIdx]
	local cart = {} -- [itemIndex] = buyOrSellQty
	if not prof or #prof.rules == 0 or type(merchantItems) ~= "table" then
		return cart, 0
	end

	local bpId = Ag.GetPlayerBackpackId()
	local matchedTotal = 0

	for _, r in ipairs(prof.rules) do
		local remCap = nil
		if (tonumber(r.qty) or 0) > 0 then
			if not isSelling then
				-- For Buy Agent: if qty > 0, buy up to qty (subtracting what player already carries in backpack if desired, or direct cap)
				remCap = tonumber(r.qty)
			else
				remCap = tonumber(r.qty)
			end
		end

		for idx = 1, #merchantItems do
			if remCap ~= nil and remCap <= 0 then break end
			local mItem = merchantItems[idx]
			if mItem then
				local mId   = tonumber(mItem.id) or 0
				local mType = tonumber(mItem.type) or 0
				local mHue  = tonumber(mItem.hue) or 0
				local avail = math.max(0, (tonumber(mItem.totalQuantity) or 0) - (cart[idx] or 0))
				if avail > 0 and mType == r.type and (r.hue == -1 or mHue == r.hue) then
					local skipProtected = false
					if isSelling and mId > 0 then
						local isProt, isBag = Ag.IsItemProtectedOrSubBag(mId)
						if isProt or isBag then
							skipProtected = true
						end
					end
					if not skipProtected then
						local addQ = (remCap ~= nil) and math.min(avail, remCap) or avail
						if addQ > 0 then
							cart[idx] = (cart[idx] or 0) + addQ
							matchedTotal = matchedTotal + addQ
							if remCap ~= nil then
								remCap = remCap - addQ
							end
						end
					end
				end
			end
		end
	end

	local _ = bpId
	return cart, matchedTotal
end

-- (D) DRESS & UNDRESS (19 Paperdoll Slots)
function Ag.SnapshotCurrentEquipment(profileIdx)
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local pd  = Ag.EnsurePlayerPaperdollData(pid)
	if pid <= 0 or not pd then
		NotifyUser("先に自分のペーパードールを開いた状態で記憶ボタンを押してください。", true)
		return
	end
	local pIdx = tonumber(profileIdx) or Ag.ActiveProfile.drs or 1
	local prof = Ag.Profiles.drs and Ag.Profiles.drs[pIdx]
	if not prof then return end

	local captured = {}
	for _, sd in ipairs(Ag.EQUIP_SLOTS) do
		local entry = pd[sd.slot]
		local oid   = entry and tonumber(entry.slotId) or 0
		if oid > 0 then
			local inf = Ag.SafeInspectObject(oid)
			local oType = (inf and inf.type > 0 and inf.type) or tonumber(entry.objectType) or 0
			local oHue  = (inf and inf.hue) or 0
			if inf and inf.name ~= "" then
				Ag.RememberItemName(oType, inf.name)
			end
			table.insert(captured, {
				slot = sd.slot,
				id   = oid,
				type = oType,
				hue  = oHue,
			})
		end
	end

	if #captured == 0 then
		NotifyUser("現在装着している装備がありません。", true)
		return
	end

	prof.rules = captured
	Ag.ShowHelpGuide = false
	Ag.SaveProfile("drs", pIdx)
	Ag.CurrentPage = 1
	Ag.RefreshUI()
	NotifyUser(string.format("現在の全身装備 (%d 部位) を『%s』に丸ごと記憶しました！", #captured, prof.name), true)
end

function Ag.FindMatchingEquipInBackpack(bpId, targetId, targetType, targetHue, reservedIds)
	if targetId and targetId > 0 and not reservedIds[targetId] and DoesPlayerHaveItem and DoesPlayerHaveItem(targetId) then
		return targetId
	end
	if bpId <= 0 or targetType <= 0 then
		return 0
	end
	local found = Ag.WithContainerData(bpId, function(cData)
		if not cData then return 0 end
		local items = cData.ContainedItems
		local n     = tonumber(cData.numItems) or 0
		for i = 1, n do
			local oid = items and items[i] and tonumber(items[i].objectId) or 0
			if oid > 0 and not reservedIds[oid] then
				local inf = (WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or Ag.SafeInspectObject(oid)
				if inf then
					local t = tonumber(inf.objectType or inf.type) or 0
					local h = tonumber(inf.hueId or inf.hue) or 0
					if t == targetType and (targetHue == -1 or h == targetHue) then
						return oid
					end
				end
			end
		end
		return 0
	end)
	return tonumber(found) or 0
end

function Ag.EquipItemToPaperdoll(itemId, pid)
	itemId = tonumber(itemId) or 0
	pid    = tonumber(pid) or ((WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0)
	if itemId <= 0 or pid <= 0 or not DragSlotSetObjectMouseClickData or not DragSlotDropObjectToPaperdoll then
		return false
	end
	if DoesPlayerHaveItem and not DoesPlayerHaveItem(itemId) then
		return false
	end
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return false
	end

	local pd = Ag.EnsurePlayerPaperdollData(pid)
	if pd then
		for _, sd in ipairs(Ag.EQUIP_SLOTS) do
			local st = pd[sd.slot]
			if st and tonumber(st.slotId) == itemId then
				return false -- Already equipped, skip packet without burning interval!
			end
		end
	end

	local existed = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId] ~= nil)
	if not existed and RegisterWindowData and WindowData and WindowData.ObjectInfo then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, itemId)
	end

	local srcType = (SystemData and SystemData.DragSource and SystemData.DragSource.SOURCETYPE_CONTAINER) or 2
	pcall(DragSlotSetObjectMouseClickData, itemId, srcType)
	local sent = false
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		pcall(DragSlotDropObjectToPaperdoll, pid)
		sent = true
		if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM and DragSlotDropObjectToSource then
			pcall(DragSlotDropObjectToSource)
		end
		if PaperdollWindow then
			PaperdollWindow.GotDamage = true
		end
	end

	if not existed and UnregisterWindowData and WindowData and WindowData.ObjectInfo then
		local canUnreg = true
		if ContainerWindow and ContainerWindow.CanUnregisterObjectInfo then
			canUnreg = ContainerWindow.CanUnregisterObjectInfo(itemId)
		end
		if canUnreg then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, itemId)
		end
	end
	return sent
end

function Ag.RunDress(profileIdx)
	local pIdx = tonumber(profileIdx) or Ag.ActiveProfile.drs or 1
	local prof = Ag.Profiles.drs and Ag.Profiles.drs[pIdx]
	if not prof or #prof.rules == 0 then
		NotifyUser("装備セットが未登録です。『今の全身装備を丸ごと記憶』を押してください。", true)
		return 0
	end

	local pid  = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local bpId = Ag.GetPlayerBackpackId()
	if pid <= 0 or bpId <= 0 then return 0 end

	local pd = Ag.EnsurePlayerPaperdollData(pid)
	local Gate = Artemis.ActionGate
	local queued = 0
	local reserved = {}

	-- Step 1: If target set includes hands (slot 4 or 10) and another weapon/shield occupies hands, unequip conflicts first
	local wantSlot = {}
	for _, r in ipairs(prof.rules) do
		wantSlot[r.slot] = r
	end
	if pd then
		for _, handSlot in ipairs({ 4, 10 }) do
			local curEq = pd[handSlot] and tonumber(pd[handSlot].slotId) or 0
			if curEq > 0 then
				local desired = wantSlot[handSlot]
				if not desired or desired.id ~= curEq then
					if (wantSlot[4] or wantSlot[10]) and Gate and Gate.Enqueue then
						local ok = Gate.Enqueue("dress", "UnequipHand_" .. tostring(curEq), function()
							MoveItemToContainer(curEq, 1, bpId)
						end, { ignoreWarPause = true })
						if ok then queued = queued + 1 end
					end
				end
			end
		end
	end

	-- Step 2: Equip all missing/different pieces in the profile
	for _, r in ipairs(prof.rules) do
		local curEq = (pd and pd[r.slot] and tonumber(pd[r.slot].slotId)) or 0
		if curEq ~= r.id or curEq == 0 then
			local candId = Ag.FindMatchingEquipInBackpack(bpId, r.id, r.type, r.hue, reserved)
			if candId > 0 and candId ~= curEq then
				reserved[candId] = true
				-- If target slot currently wears another piece (not already queued above), unequip it first so UO never rejects swap
				if curEq > 0 and r.slot ~= 4 and r.slot ~= 10 and Gate and Gate.Enqueue then
					Gate.Enqueue("dress", "UnequipConflict_" .. tostring(curEq), function()
						MoveItemToContainer(curEq, 1, bpId)
					end, { ignoreWarPause = true })
					queued = queued + 1
				end
				if Gate and Gate.Enqueue then
					local ok = Gate.Enqueue("dress", "Equip_" .. tostring(candId), function()
						return Ag.EquipItemToPaperdoll(candId, pid)
					end, { ignoreWarPause = true })
					if ok then queued = queued + 1 end
				end
			end
		end
	end

	if queued > 0 then
		NotifyUser(string.format("装備セット『%s』の着せ替えを開始しました (%d アクション)。", prof.name, queued), true)
	else
		NotifyUser(string.format("装備セット『%s』はすでに装着済み（またはカバン内に対象品なし）です。", prof.name), true)
	end
	return queued
end

function Ag.RunUndress(profileIdx, undressAllSlots)
	local pid  = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local bpId = Ag.GetPlayerBackpackId()
	local pd   = Ag.EnsurePlayerPaperdollData(pid)
	if pid <= 0 or bpId <= 0 or not pd then
		NotifyUser("ペーパードールまたはバックパックの情報が取得できません。", true)
		return 0
	end

	local Gate = Artemis.ActionGate
	local queued = 0

	if undressAllSlots then
		for _, sd in ipairs(Ag.EQUIP_SLOTS) do
			local eqId = pd[sd.slot] and tonumber(pd[sd.slot].slotId) or 0
			if eqId > 0 and Gate and Gate.Enqueue then
				local ok = Gate.Enqueue("undress", "Undress_" .. tostring(eqId), function()
					MoveItemToContainer(eqId, 1, bpId)
				end, { ignoreWarPause = true })
				if ok then queued = queued + 1 end
			end
		end
	else
		local pIdx = tonumber(profileIdx) or Ag.ActiveProfile.drs or 1
		local prof = Ag.Profiles.drs and Ag.Profiles.drs[pIdx]
		if not prof or #prof.rules == 0 then
			NotifyUser("解除する装備セットが空です。全身脱ぐ場合は『全解除』を使用してください。", true)
			return 0
		end
		for _, r in ipairs(prof.rules) do
			local eqId = pd[r.slot] and tonumber(pd[r.slot].slotId) or 0
			if eqId > 0 and Gate and Gate.Enqueue then
				local ok = Gate.Enqueue("undress", "Undress_" .. tostring(eqId), function()
					MoveItemToContainer(eqId, 1, bpId)
				end, { ignoreWarPause = true })
				if ok then queued = queued + 1 end
			end
		end
	end

	if queued > 0 then
		NotifyUser(string.format("装備解除を開始しました (%d 部位 → メインバックパック)。", queued), true)
	else
		NotifyUser("解除できる装着中の装備はありません。", true)
	end
	return queued
end

function Ag.QuickRunDress(profileIdx)
	local Gate = Artemis.ActionGate
	if Gate and Gate.IsBusy and Gate.IsBusy() then
		local stopped = tonumber(Gate.StopAll("user_toggle")) or 0
		NotifyUser(string.format("動作キューを停止しました (%d 件)。", stopped), true)
		return
	end
	Ag.RunDress(profileIdx)
end

function Ag.QuickRunUndress(profileIdx)
	local Gate = Artemis.ActionGate
	if Gate and Gate.IsBusy and Gate.IsBusy() then
		local stopped = tonumber(Gate.StopAll("user_toggle")) or 0
		NotifyUser(string.format("動作キューを停止しました (%d 件)。", stopped), true)
		return
	end
	Ag.RunUndress(profileIdx, false)
end

-- (E) SCAVENGER (Safe 2-Tile Ground Auto-Pickup)
function Ag.IsScavengerEnabled()
	if Artemis.Settings and Artemis.Settings.Get then
		return Artemis.Settings.Get("ActionGate", "ScavengerEnabled", false) == true
	end
	return false
end

function Ag.SetScavengerEnabled(flag)
	if Artemis.Settings and Artemis.Settings.Set then
		Artemis.Settings.Set("ActionGate", "ScavengerEnabled", flag == true)
	end
	Ag.RefreshUI()
end

function Ag.TryScavengeCandidateList(objectIds, forceManual)
	if not forceManual and not Ag.IsScavengerEnabled() then
		return 0
	end
	if type(objectIds) ~= "table" or #objectIds == 0 then
		return 0
	end

	-- Weight safety guard
	local ps = WindowData and WindowData.PlayerStatus
	if ps then
		local curW = tonumber(ps.Weight) or 0
		local maxW = tonumber(ps.MaxWeight) or 0
		if maxW > 50 and curW >= (maxW - 8) then
			return 0
		end
	end

	local bpId = Ag.GetPlayerBackpackId()
	if bpId <= 0 then return 0 end

	local pIdx = Ag.ActiveProfile.scv or 1
	local prof = Ag.Profiles.scv and Ag.Profiles.scv[pIdx]
	if not prof or #prof.rules == 0 then return 0 end

	local exactMap  = {}
	local anyHueMap = {}
	for _, r in ipairs(prof.rules) do
		if r.hue == -1 then
			anyHueMap[r.type] = true
		else
			exactMap[tostring(r.type) .. ":" .. tostring(r.hue)] = true
		end
	end

	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local Gate = Artemis.ActionGate
	local queued = 0

	for i = 1, #objectIds do
		local oid = tonumber(objectIds[i]) or 0
		if oid > 0 and (forceManual or not Ag.ScavengedRecent[oid] or now >= Ag.ScavengedRecent[oid]) then
			if not (IsMobile and IsMobile(oid)) and not (DoesPlayerHaveItem and DoesPlayerHaveItem(oid)) then
				local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(oid)) or 99
				if dist and dist >= 0 and dist <= 2 then
					local inf = (WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or Ag.SafeInspectObject(oid)
					if inf and (tonumber(inf.containerId or inf.contId) or 0) == 0 then
						local oType = tonumber(inf.objectType or inf.type) or 0
						local oHue  = tonumber(inf.hueId or inf.hue) or 0
						local oQty  = math.max(1, tonumber(inf.quantity) or 1)
						if oType > 0 and (anyHueMap[oType] or exactMap[tostring(oType) .. ":" .. tostring(oHue)]) then
							Ag.ScavengedRecent[oid] = now + 6.0
							if Gate and Gate.Enqueue then
								local ok = Gate.Enqueue("scavenger", "Scav_" .. tostring(oid), function()
									MoveItemToContainer(oid, oQty, bpId)
								end)
								if ok then queued = queued + 1 end
							end
						end
					end
				end
			end
		end
	end
	return queued
end

function Ag.OnObjectHandlesUpdated(objectsData)
	if not Ag.IsScavengerEnabled() then return end
	if type(objectsData) == "table" and type(objectsData.ObjectId) == "table" then
		Ag.TryScavengeCandidateList(objectsData.ObjectId, false)
	end
end

function Ag.ScanGroundNearby(isManual)
	local ids  = {}
	local seen = {}
	if WindowData and WindowData.ObjectHandle and type(WindowData.ObjectHandle.ObjectId) == "table" then
		for _, id in pairs(WindowData.ObjectHandle.ObjectId) do
			local nid = tonumber(id) or 0
			if nid > 0 and not seen[nid] then
				seen[nid] = true
				table.insert(ids, nid)
			end
		end
	end
	if ObjectHandleWindow and type(ObjectHandleWindow.hasWindow) == "table" then
		for id, _ in pairs(ObjectHandleWindow.hasWindow) do
			local nid = tonumber(id) or 0
			if nid > 0 and not seen[nid] then
				seen[nid] = true
				table.insert(ids, nid)
			end
		end
	end
	if SystemData and SystemData.MouseOverId and tonumber(SystemData.MouseOverId) and tonumber(SystemData.MouseOverId) > 0 then
		local mid = tonumber(SystemData.MouseOverId)
		if not seen[mid] then
			seen[mid] = true
			table.insert(ids, mid)
		end
	end
	local q = Ag.TryScavengeCandidateList(ids, isManual == true)
	if isManual then
		if q > 0 then
			NotifyUser(string.format("足元の対象アイテム %d 件を回収キューへ追加しました。", q), true)
		else
			NotifyUser("足元(2マス以内)に一致するアイテムはありません（Ctrl+Shiftで周囲検知と連動します）。", true)
		end
	end
	return q
end

-- Hook called by ContainerManager when a container opens
function Ag.OnContainerOpened(containerId, isCorpse)
	if Ag._PendingContainerJob and Ag._PendingContainerJob.cid == containerId then
		Ag.OnPendingContainerTick()
	end
	if not isCorpse then return end
	local autoCorpse = Artemis.Settings and Artemis.Settings.Get and Artemis.Settings.Get("ActionGate", "AutoOrganizeCorpse", false) == true
	if not autoCorpse then return end
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	if Ag.OrganizedCorpses[containerId] then return end
	Ag.OrganizedCorpses[containerId] = now + 900.0
	Ag.RunOrganizerOnContainer(containerId, { silent = true })
end

----------------------------------------------------------------
-- 7. Preset Menu & Quantity / Profile Rename Popups
----------------------------------------------------------------
function Ag.OpenPresetAddMenu()
	if not ContextMenu then return end
	local cat = Ag.GetCategoryKeyForUI()
	if cat == "drs" then
		Ag.SnapshotCurrentEquipment()
		return
	end

	ContextMenu.CleanUp()
	for gIdx, grp in ipairs(Ag.PRESET_GROUPS) do
		local sub = {
			{
				str        = W("★ このカテゴリを一括で全追加"),
				flags      = 0,
				returnCode = "ag_preset_all_" .. tostring(gIdx),
				param      = { gIdx = gIdx },
				pressed    = false,
			},
		}
		for iIdx, it in ipairs(grp.items) do
			local hueNote = (it.hue == -1) and " [色不問]" or ((it.hue > 0) and string.format(" [#%d]", it.hue) or "")
			table.insert(sub, {
				str        = W(it.name .. hueNote),
				flags      = 0,
				returnCode = string.format("ag_preset_one_%d_%d", gIdx, iIdx),
				param      = { gIdx = gIdx, iIdx = iIdx },
				pressed    = false,
			})
		end
		ContextMenu.CreateLuaContextMenuItemWithString(W(grp.title .. " ▸"), 0, 0, nil, false, sub)
	end
	ContextMenu.ActivateLuaContextMenu(Ag.OnPresetMenuCallback)
end

function Ag.AddPresetGroupByIndex(gIdx)
	local cat = Ag.GetCategoryKeyForUI()
	if cat == "drs" then return 0 end
	local grp = Ag.PRESET_GROUPS[gIdx]
	if not grp then return 0 end
	local added = 0
	for _, it in ipairs(grp.items) do
		local q = (cat == "res" or cat == "buy") and it.defQty or 0
		local h = (cat == "org" or cat == "scv") and -1 or it.hue
		if Ag.AddOrUpdateItemRule(cat, it.type, h, q, it.name) then
			added = added + 1
		end
	end
	local prof = Ag.GetActiveProfileObj(cat)
	Ag.LastPresetNote = string.format("✓ 『%s』(%d種) を追加しました！（現在 %d 件登録済）", grp.title, added, prof and #prof.rules or 0)
	Ag.RefreshUI()
	NotifyUser(string.format("『%s』の %d 項目を一括登録しました！", grp.title, added), true)
	return added
end

function Ag.AddPresetSingleItem(it)
	if not it then return false end
	local cat = Ag.GetCategoryKeyForUI()
	if cat == "drs" then return false end
	local q = (cat == "res" or cat == "buy") and it.defQty or 0
	local h = (cat == "org" or cat == "scv") and -1 or it.hue
	Ag.AddOrUpdateItemRule(cat, it.type, h, q, it.name)
	local prof = Ag.GetActiveProfileObj(cat)
	Ag.LastPresetNote = string.format("✓ 『%s』を追加しました！（現在 %d 件登録済）", it.name, prof and #prof.rules or 0)
	Ag.RefreshUI()
	NotifyUser(string.format("『%s』を追加しました。", it.name), true)
	return true
end

function Ag.OnPresetMenuCallback(returnCode, param)
	if type(returnCode) ~= "string" then return end
	local cat = Ag.GetCategoryKeyForUI()
	if cat == "drs" then return end

	if string.find(returnCode, "^ag_preset_all_") and param and param.gIdx then
		Ag.AddPresetGroupByIndex(param.gIdx)
	elseif string.find(returnCode, "^ag_preset_one_") and param and param.gIdx and param.iIdx then
		local grp = Ag.PRESET_GROUPS[param.gIdx]
		local it  = grp and grp.items[param.iIdx]
		if it then
			Ag.AddPresetSingleItem(it)
		end
	end
end

function Ag.PromptRenameProfile()
	local cat = Ag.GetCategoryKeyForUI()
	local prof, pIdx = Ag.GetActiveProfileObj(cat)
	if not prof or not RenameWindow or not RenameWindow.Create then return end
	RenameWindow.Create({
		title    = W("プロファイル名の変更"),
		subtitle = W("新しい名前を入力してください（最大20文字）:"),
		text     = W(prof.name or ""),
		maxChars = 20,
		id       = pIdx,
		callfunction = function(_, newTextW)
			local s = S(newTextW)
			s = string.gsub(s, "^%s+", "")
			s = string.gsub(s, "%s+$", "")
			if s ~= "" then
				prof.name = s
				Ag.SaveProfile(cat, pIdx)
				Ag.RefreshUI()
			end
		end,
	})
end

function Ag.PromptEditRuleQuantity(ruleIndex)
	local cat = Ag.GetCategoryKeyForUI()
	if cat == "drs" then return end
	local prof, pIdx = Ag.GetActiveProfileObj(cat)
	local rule = prof and prof.rules and prof.rules[ruleIndex]
	if not rule or not RenameWindow or not RenameWindow.Create then return end

	local allowZero = (cat == "org" or cat == "sel" or cat == "scv")
	RenameWindow.Create({
		title    = W("数量の直接指定: " .. Ag.ResolveItemName(rule.type)),
		subtitle = W(allowZero and "個数を半角数字で入力（0 = 全量すべて対象）:" or "目標・購入する個数を半角数字で入力（1〜60000）:"),
		text     = W(tostring(rule.qty or 0)),
		maxChars = 6,
		id       = ruleIndex,
		callfunction = function(_, newTextW)
			local n = tonumber(S(newTextW))
			if n ~= nil then
				n = math.floor(n)
				if allowZero then
					n = math.max(0, math.min(60000, n))
				else
					n = math.max(1, math.min(60000, n))
				end
				rule.qty = n
				Ag.SaveProfile(cat, pIdx)
				Ag.RefreshUI()
			end
		end,
	})
end

----------------------------------------------------------------
-- 8. Lazy-Built 5-Tab Hub Window ("ArtemisAgentWindow") + 60%..120% Scaling
----------------------------------------------------------------
function Ag.GetWindowScale()
	local pct = nil
	if Artemis.DataStore and Artemis.DataStore.LoadNumber then
		pct = tonumber(Artemis.DataStore.LoadNumber("Artemis_Ag_WindowScalePct", 0))
	end
	if (not pct or pct <= 0) and Interface and Interface.LoadNumber then
		pct = tonumber(Interface.LoadNumber("Artemis_Ag_WindowScalePct", 100))
	end
	local s = (pct and pct >= 40 and pct <= 200) and (pct / 100.0) or Ag.DEFAULT_SCALE
	if s < Ag.MIN_SCALE then s = Ag.MIN_SCALE end
	if s > Ag.MAX_SCALE then s = Ag.MAX_SCALE end
	return s
end

function Ag.GetEffectiveWindowScale(userScale)
	local s = tonumber(userScale) or Ag.GetWindowScale()
	if s < Ag.MIN_SCALE then s = Ag.MIN_SCALE end
	if s > Ag.MAX_SCALE then s = Ag.MAX_SCALE end

	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local eff = uiScale * s

	local res = SystemData and SystemData.screenResolution
	local resX = (res and tonumber(res.x)) or 0
	local resY = (res and tonumber(res.y)) or 0
	if resX > 240 and resY > 200 then
		local maxEffW = math.max(0.40, (resX - 16) / Ag.WIN_W)
		local maxEffH = math.max(0.40, (resY - 16) / Ag.WIN_H)
		local fitEff = math.min(maxEffW, maxEffH)
		if eff > fitEff then
			eff = fitEff
		end
	end
	return eff
end

function Ag.RefreshScaleWidgets(liveScaleOverride)
	local win = Ag.WindowName
	local UI = Artemis.UI
	if not UI or not DoesWindowNameExist(win) then return end
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local curScale = tonumber(liveScaleOverride) or Ag.GetWindowScale()
	local pct = math.floor(curScale * 100 + 0.5)

	if DoesWindowNameExist(win .. "ScaleLbl") then
		UI.SetText(win .. "ScaleLbl", string.format("サイズ:%d%%", pct), theme.TextSecondary)
	end
	for idx, scChoice in ipairs(Ag.SCALE_CHOICES) do
		local bName = win .. "BtnScale" .. tostring(idx)
		if DoesWindowNameExist(bName) then
			local isSel = (math.abs(curScale - scChoice) < 0.025)
			UI.SetButtonStyle(bName, isSel and "primary" or "default")
		end
	end
end

function Ag.ApplyScale(repositionIfNeeded, forceRefresh)
	local win = Ag.WindowName
	local UI = Artemis.UI
	if not UI or not DoesWindowNameExist(win) then return end

	local userScale = Ag.GetWindowScale()
	local effScale  = Ag.GetEffectiveWindowScale(userScale)
	UI.SetWindowScale(win, effScale, forceRefresh)
	Ag.RefreshScaleWidgets(userScale)

	if repositionIfNeeded then
		local res = SystemData and SystemData.screenResolution
		local resX = (res and tonumber(res.x)) or 0
		local resY = (res and tonumber(res.y)) or 0
		if resX > 240 and resY > 200 and WindowGetScreenPosition then
			local sx, sy = WindowGetScreenPosition(win)
			local effW = Ag.WIN_W * effScale
			local effH = Ag.WIN_H * effScale
			if sx and sy then
				local clampedX = math.max(4, math.min(sx, math.max(4, resX - effW - 4)))
				local clampedY = math.max(4, math.min(sy, math.max(4, resY - effH - 4)))
				if math.abs(clampedX - sx) > 2 or math.abs(clampedY - sy) > 2 then
					local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
					WindowClearAnchors(win)
					WindowAddAnchor(win, "topleft", "Root", "topleft", math.floor(clampedX / uiScale + 0.5), math.floor(clampedY / uiScale + 0.5))
					if UI.SaveWindowPos then
						UI.SaveWindowPos(win)
					end
				end
			end
		end
	end
end

function Ag.SetWindowScale(newScale, silent)
	local s = tonumber(newScale) or Ag.DEFAULT_SCALE
	if s < Ag.MIN_SCALE then s = Ag.MIN_SCALE end
	if s > Ag.MAX_SCALE then s = Ag.MAX_SCALE end
	local pct = math.floor(s * 100 + 0.5)
	s = pct / 100.0

	if Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_Ag_WindowScalePct", pct)
	end
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_Ag_WindowScalePct", pct)
	end

	Ag.ApplyScale(true, true)
	if DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then
		Ag.RefreshUI()
	end
	if not silent then
		NotifyUser(string.format("エージェント画面の表示サイズを %d%% に設定しました。", pct), false)
	end
end

function Ag.StartInteractiveResize()
	local win = Ag.WindowName
	local UI  = Artemis.UI
	if not UI or not DoesWindowNameExist(win) or not WindowGetScreenPosition then
		return
	end
	ArtemisAgents = Ag
	local sx, sy = WindowGetScreenPosition(win)
	if not sx or not sy then return end

	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	-- Anchor window by top-left before drag-scaling so top-left stays rock-solid while bottom-right follows cursor
	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", math.floor(sx / uiScale + 0.5), math.floor(sy / uiScale + 0.5))

	local mx = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or (sx + Ag.WIN_W * Ag.GetEffectiveWindowScale())
	local my = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or (sy + Ag.WIN_H * Ag.GetEffectiveWindowScale())
	Ag._ResizeState = {
		winSX      = sx,
		winSY      = sy,
		startMX    = mx,
		startMY    = my,
		startScale = Ag.GetWindowScale(),
		liveScale  = Ag.GetWindowScale(),
		uiScale    = uiScale,
	}

	local lWin = Ag.EnsureTargetListener()
	if SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
		WindowRegisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED, "ArtemisAgents.OnResizeMouseUp")
	end
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("AgentResizeDrag", "frame", Ag.OnResizeDragTick)
	end
end

function Ag.OnResizeDragTick()
	local rs = Ag._ResizeState
	local win = Ag.WindowName
	local UI = Artemis.UI
	if not rs or not UI or not DoesWindowNameExist(win) or not WindowGetShowing(win) then
		Ag.OnResizeMouseUp()
		return
	end
	local mx = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)
	local my = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	if not mx or not my then return end

	local baseW = Ag.WIN_W * rs.uiScale
	local baseH = Ag.WIN_H * rs.uiScale
	local dxScale = (mx - rs.startMX) / math.max(100, baseW)
	local dyScale = (my - rs.startMY) / math.max(100, baseH)
	local delta   = (math.abs(dxScale) >= math.abs(dyScale)) and dxScale or dyScale
	local nextS   = rs.startScale + delta
	if nextS < Ag.MIN_SCALE then nextS = Ag.MIN_SCALE end
	if nextS > Ag.MAX_SCALE then nextS = Ag.MAX_SCALE end
	nextS = math.floor(nextS * 100 + 0.5) / 100.0

	if math.abs(nextS - rs.liveScale) >= 0.01 then
		rs.liveScale = nextS
		local eff = Ag.GetEffectiveWindowScale(nextS)
		UI.SetWindowScale(win, eff, false)
		Ag.RefreshScaleWidgets(nextS)
	end
end

function Ag.OnResizeMouseUp()
	if DoesWindowNameExist(Ag.ListenerWinName) and SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(Ag.ListenerWinName, SystemData.Events.L_BUTTON_UP_PROCESSED)
	end
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("AgentResizeDrag")
	end
	local rs = Ag._ResizeState
	Ag._ResizeState = nil
	if rs and rs.liveScale then
		Ag.SetWindowScale(rs.liveScale, true)
		if Artemis.UI and Artemis.UI.SaveWindowPos and DoesWindowNameExist(Ag.WindowName) then
			Artemis.UI.SaveWindowPos(Ag.WindowName)
		end
	end
end

function Ag.EnsureWindow()
	local win = Ag.WindowName
	if DoesWindowNameExist(win) then
		return win
	end
	local UI = Artemis.UI
	if not UI then return nil end

	local winW, winH = Ag.WIN_W, Ag.WIN_H
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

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
			Ag.ApplyScale(true, true)
			Ag.RefreshUI()
		end,
		onDrop   = function()
			Ag.TryConsumeDraggedItem()
		end,
		onLButtonUp = function()
			if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
				Ag.TryConsumeDraggedItem()
			end
		end,
		onRClick = function()
			if UI.SaveWindowPos then
				UI.SaveWindowPos(win)
			end
			WindowSetShowing(win, false)
			Ag.UpdateControlBarVisual()
		end,
	})

	-- Header Title + Live ActionGate Pill + Window Size [60%..100%] + [？使い方] + [■ 停止] + [HB登録] + [X]
	UI.CreateLabel(win, win .. "Title", {
		text      = "エージェント統合管理",
		x         = 14,
		y         = 9,
		width     = 182,
		height    = 22,
		fontScale = 0.80,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateLabel(win, win .. "GateStatusLbl", {
		text      = "● 待機中",
		x         = 198,
		y         = 10,
		width     = 128,
		height    = 20,
		fontScale = 0.70,
		align     = "left",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateLabel(win, win .. "ScaleLbl", {
		text      = "サイズ:100%",
		x         = 328,
		y         = 10,
		width     = 74,
		height    = 20,
		fontScale = 0.68,
		align     = "right",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	for idx, scChoice in ipairs(Ag.SCALE_CHOICES) do
		local scCopy = scChoice
		local pctTxt = string.format("%d%%", math.floor(scChoice * 100 + 0.5))
		UI.CreateButton(win, win .. "BtnScale" .. tostring(idx), {
			text      = pctTxt,
			x         = 406 + (idx - 1) * 41,
			y         = 7,
			width     = 38,
			height    = 22,
			fontScale = 0.74,
			style     = "default",
			tooltip   = string.format("画面サイズを %s に変更します（右下の『◢』ドラッグでも 55%%〜120%% の範囲で自在にサイズ調整できます）。", pctTxt),
			onClick   = function()
				Ag.SetWindowScale(scCopy)
			end,
		})
	end

	UI.CreateButton(win, win .. "BtnHelpGuide", {
		text      = "？使い方",
		x         = 614,
		y         = 7,
		width     = 68,
		height    = 22,
		fontScale = 0.76,
		style     = "warning",
		tooltip   = "アイテムの登録方法・各機能の3ステップ設定手順ガイドを表示します。",
		onClick   = function()
			Ag.ShowHelpGuide = not Ag.ShowHelpGuide
			if Ag.ShowHelpGuide then
				Ag.ShowPresetPanel = false
			end
			Ag.RefreshUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnStopGate", {
		text      = "■ 停止",
		x         = 686,
		y         = 7,
		width     = 56,
		height    = 22,
		fontScale = 0.76,
		style     = "danger",
		tooltip   = "現在実行中の整理・補充・着せ替えキューを即座に全キャンセルします。",
		onClick   = function()
			if Artemis.ActionGate and Artemis.ActionGate.StopAll then
				local n = tonumber(Artemis.ActionGate.StopAll("header_stop")) or 0
				NotifyUser(string.format("キューを緊急停止しました (%d 件キャンセル)。", n), true)
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnHotbarMenu", {
		text      = "HB登録",
		x         = 746,
		y         = 7,
		width     = 56,
		height    = 22,
		fontScale = 0.76,
		style     = "default",
		tooltip   = "各エージェントの1クリック起動アイコンをホットバーへドラッグ登録します。",
		onClick   = function()
			Ag.OpenHotbarDragMenu()
		end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text      = "X",
		x         = winW - 34,
		y         = 7,
		width     = 22,
		height    = 22,
		fontScale = 0.80,
		style     = "danger",
		tooltip   = "エージェント管理画面を閉じます",
		onClick   = function()
			if UI.SaveWindowPos then
				UI.SaveWindowPos(win)
			end
			WindowSetShowing(win, false)
			Ag.UpdateControlBarVisual()
		end,
	})

	UI.CreateDivider(win, win .. "HdrDiv", {
		x      = 12,
		y      = 34,
		width  = winW - 24,
		height = 1,
	})

	-- 5 Main Category Tabs (width 160 each across 840px window -> zero text clipping!)
	local tabDefs = {
		{ id = "organizer", title = "① 整理・回収",     tip = "死体や箱から指定アイテム（および高スコア装備）を仕分けバッグへ自動回収します。" },
		{ id = "restock",   title = "② 補充 (Restock)", tip = "銀行や補充箱から、不足している個数だけを自分のカバンへ正確に補充します。" },
		{ id = "vendor",    title = "③ 自動売買 (店)",  tip = "NPCベンダーとの買い物・売却カートを0.00秒で自動入力します。" },
		{ id = "dress",     title = "④ 装備セット",     tip = "全身19部位の装備セットをワンクリックで記憶・着用・解除します。" },
		{ id = "scavenger", title = "⑤ 地面回収",       tip = "足元（半径2マス以内）に落ちている登録アイテムを自動で拾い上げます。" },
	}
	local tabW = 160
	for idx, td in ipairs(tabDefs) do
		local tId = td.id
		UI.CreateButton(win, win .. "Tab_" .. tId, {
			text      = td.title,
			x         = 12 + (idx - 1) * (tabW + 4),
			y         = 40,
			width     = tabW,
			height    = 28,
			fontScale = 0.80,
			style     = "default",
			tooltip   = td.tip,
			onClick   = function()
				Ag.ActiveTab   = tId
				Ag.CurrentPage = 1
				if tId == "dress" then
					Ag.ShowPresetPanel = false
				end
				Ag.RefreshUI()
			end,
		})
	end

	-- Profile Selector Bar Card (y = 74, h = 34)
	UI.CreateCard(win, win .. "ProfBarCard", {
		x      = 12,
		y      = 74,
		width  = winW - 24,
		height = 34,
	})

	for p = 1, Ag.MAX_PROFILES do
		local pCopy = p
		UI.CreateButton(win, win .. "ProfBtn" .. tostring(p), {
			text      = "P" .. tostring(p),
			x         = 18 + (p - 1) * 132,
			y         = 79,
			width     = 128,
			height    = 24,
			fontScale = 0.76,
			style     = "default",
			onClick   = function()
				Ag.SetActiveProfile(Ag.GetCategoryKeyForUI(), pCopy)
			end,
		})
	end

	UI.CreateButton(win, win .. "BtnRenameProf", {
		text      = "名前変更",
		x         = 680,
		y         = 79,
		width     = 72,
		height    = 24,
		fontScale = 0.78,
		style     = "default",
		tooltip   = "現在選択中のプロファイルに分かりやすい日本語名を付けます。",
		onClick   = function()
			Ag.PromptRenameProfile()
		end,
	})

	UI.CreateButton(win, win .. "BtnClearProf", {
		text      = "全消去",
		x         = 756,
		y         = 79,
		width     = 66,
		height    = 24,
		fontScale = 0.78,
		style     = "danger",
		tooltip   = "現在選択中のプロファイルの登録リストを空にします。",
		onClick   = function()
			local cat = Ag.GetCategoryKeyForUI()
			local prof, pIdx = Ag.GetActiveProfileObj(cat)
			if prof then
				prof.rules = {}
				Ag.SaveProfile(cat, pIdx)
				Ag.CurrentPage = 1
				Ag.RefreshUI()
				NotifyUser(string.format("『%s』の登録リストを消去しました。", prof.name), false)
			end
		end,
	})

	-- Context Control Card (y = 112, h = 40): Adapts per tab!
	UI.CreateCard(win, win .. "CtxCard", {
		x      = 12,
		y      = 112,
		width  = winW - 24,
		height = 40,
	})

	UI.CreateLabel(win, win .. "CtxInfoLbl", {
		text      = "",
		x         = 22,
		y         = 122,
		width     = 368,
		height    = 20,
		fontScale = 0.74,
		wordWrap  = false,
		color     = theme.TextPrimary,
	})

	for c = 1, 3 do
		UI.CreateButton(win, win .. "CtxBtn" .. tostring(c), {
			text      = "",
			x         = 400 + (c - 1) * 140,
			y         = 118,
			width     = 136,
			height    = 28,
			fontScale = 0.78,
			style     = "default",
		})
	end

	-- Always-Visible 3-Step Setup Flow Banner (y = 156, h = 34)
	UI.CreateCard(win, win .. "StepGuideCard", {
		x      = 12,
		y      = 156,
		width  = winW - 24,
		height = 34,
	})

	UI.CreateLabel(win, win .. "StepGuideLbl", {
		text      = "",
		x         = 20,
		y         = 164,
		width     = winW - 40,
		height    = 20,
		fontScale = 0.71,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	-- 7-Row Pooled Item List Area (y = 196 .. 488, each row h = 40 + 2px gap)
	UI.CreateLabel(win, win .. "EmptyGuideLbl", {
		text      = "",
		x         = 40,
		y         = 302,
		width     = winW - 80,
		height    = 76,
		fontScale = 0.78,
		align     = "center",
		wordWrap  = true,
		color     = theme.TextSecondary,
	})

	for r = 1, Ag.ROWS_PER_PAGE do
		local rCopy = r
		local rp = win .. "Row" .. tostring(r)
		local ry = 196 + (r - 1) * 42

		UI.CreateCard(win, rp .. "Card", {
			x      = 12,
			y      = ry,
			width  = winW - 24,
			height = 40,
		})

		-- Icon frame + Real UO TileArt Sprite
		UI.CreateCard(win, rp .. "IconBox", {
			x      = 18,
			y      = ry + 2,
			width  = 36,
			height = 36,
		})
		CreateWindowFromTemplate(rp .. "Sprite", "ArtemisItemSpriteTemplate", win)
		UI.Anchor(rp .. "Sprite", "center", rp .. "IconBox", "center", 0, 0)

		UI.CreateLabel(win, rp .. "NameLbl", {
			text      = "",
			x         = 62,
			y         = ry + 4,
			width     = 348,
			height    = 18,
			fontScale = 0.77,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		UI.CreateLabel(win, rp .. "MetaLbl", {
			text      = "",
			x         = 62,
			y         = ry + 21,
			width     = 348,
			height    = 16,
			fontScale = 0.68,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateButton(win, rp .. "HueBtn", {
			text      = "色不問",
			x         = 416,
			y         = ry + 7,
			width     = 112,
			height    = 26,
			fontScale = 0.78,
			style     = "default",
			tooltip   = "クリックで『色不問 (全色対象)』と『この色のみ限定』を切り替えます。",
			onClick   = function()
				Ag.OnRowToggleHue(rCopy)
			end,
		})

		UI.CreateButton(win, rp .. "StepM10", {
			text      = "-10",
			x         = 534,
			y         = ry + 7,
			width     = 38,
			height    = 26,
			fontScale = 0.78,
			style     = "default",
			onClick   = function() Ag.OnRowStepQty(rCopy, -10) end,
		})

		UI.CreateButton(win, rp .. "StepM1", {
			text      = "-1",
			x         = 574,
			y         = ry + 7,
			width     = 32,
			height    = 26,
			fontScale = 0.78,
			style     = "default",
			onClick   = function() Ag.OnRowStepQty(rCopy, -1) end,
		})

		UI.CreateButton(win, rp .. "QtyBtn", {
			text      = "全量",
			x         = 608,
			y         = ry + 7,
			width     = 100,
			height    = 26,
			fontScale = 0.78,
			style     = "primary",
			tooltip   = "クリックで個数をキーボードから直接入力できます。",
			onClick   = function() Ag.OnRowClickQty(rCopy) end,
		})

		UI.CreateButton(win, rp .. "StepP1", {
			text      = "+1",
			x         = 710,
			y         = ry + 7,
			width     = 32,
			height    = 26,
			fontScale = 0.78,
			style     = "default",
			onClick   = function() Ag.OnRowStepQty(rCopy, 1) end,
		})

		UI.CreateButton(win, rp .. "StepP10", {
			text      = "+10",
			x         = 744,
			y         = ry + 7,
			width     = 38,
			height    = 26,
			fontScale = 0.78,
			style     = "default",
			onClick   = function() Ag.OnRowStepQty(rCopy, 10) end,
		})

		UI.CreateButton(win, rp .. "DelBtn", {
			text      = "×",
			x         = 788,
			y         = ry + 7,
			width     = 32,
			height    = 26,
			fontScale = 0.80,
			style     = "danger",
			tooltip   = "この項目をリストから削除します。",
			onClick   = function() Ag.OnRowDelete(rCopy) end,
		})
	end

	-- Toggleable Built-In Step-by-Step Help Panel (y = 196, h = 292)
	UI.CreateCard(win, win .. "HelpPanelCard", {
		x      = 12,
		y      = 196,
		width  = winW - 24,
		height = 292,
	})

	UI.CreateLabel(win, win .. "HelpTitleLbl", {
		text      = "◆ はじめてのエージェント設定ガイド（3ステップで完了！）",
		x         = 26,
		y         = 206,
		width     = 560,
		height    = 22,
		fontScale = 0.80,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(win, win .. "BtnCloseHelp", {
		text      = "× ガイドを閉じて一覧へ戻る",
		x         = 610,
		y         = 203,
		width     = 204,
		height    = 24,
		fontScale = 0.78,
		style     = "primary",
		onClick   = function()
			Ag.ShowHelpGuide = false
			Ag.RefreshUI()
		end,
	})

	local helpLines = {
		"【ステップ1：アイテムを登録する（以下3通りのどれでもOK！）】",
		"  ・方法A [一番かんたん] : 下の『＋ 定番プリセット』から秘薬・POT・包帯・宝石・金貨を一括追加",
		"  ・方法B [ドラッグ登録] : カバン内のアイテムを掴み、この画面の上（どこでもOK）で離す",
		"  ・方法C [クリック登録] : 下の『＋ ターゲット登録』を押し、カバン内や装着中のアイテムをクリック",
		"【ステップ2：各タブの便利機能・個数調整】",
		"  ・①整理: 死体や箱から指定品を回収（『死体自動: ON』にすると死体を開いた瞬間に自動回収！）",
		"  ・②補充: 銀行や補充箱から不足分だけ補充（『★ 今のカバンの中身を丸ごと記憶』が最速です）",
		"  ・③売買: NPC店の売買画面を開いてカートへ自動入力  /  ④装備: 『★ 今の全身装備を丸ごと記憶』",
		"  ・⑤地面: 『地面自動回収: ON』にすると、足元2マス以内の登録品を自動で拾い上げます",
		"【ステップ3：ホットバー配置 ＆ 画面サイズ調整】",
		"  ・右下の『★ この機能をホットバーへドラッグ』で配置！ 画面サイズは上部[60%〜100%]や右下『◢』で調整可能",
	}
	for hIdx, hStr in ipairs(helpLines) do
		local isHeader = (string.find(hStr, "^【") ~= nil)
		UI.CreateLabel(win, win .. "HelpLine" .. tostring(hIdx), {
			text      = hStr,
			x         = 26,
			y         = 234 + (hIdx - 1) * 22,
			width     = winW - 52,
			height    = 20,
			fontScale = isHeader and 0.75 or 0.72,
			wordWrap  = false,
			color     = isHeader and theme.TextAccent or theme.TextPrimary,
		})
	end

	-- Toggleable In-Window 1-Click Preset Picker Panel (y = 196, h = 292)
	UI.CreateCard(win, win .. "PresetPanelCard", {
		x      = 12,
		y      = 196,
		width  = winW - 24,
		height = 292,
	})

	UI.CreateLabel(win, win .. "PresetTitleLbl", {
		text      = "◆ 定番プリセット追加（クリックするたびにリストへ即登録されます）",
		x         = 24,
		y         = 205,
		width     = 550,
		height    = 22,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(win, win .. "BtnClosePreset", {
		text      = "✓ 完了して登録一覧を見る",
		x         = 596,
		y         = 202,
		width     = 218,
		height    = 25,
		fontScale = 0.78,
		style     = "success",
		onClick   = function()
			Ag.ShowPresetPanel = false
			Ag.RefreshUI()
		end,
	})

	UI.CreateLabel(win, win .. "PresetSec1Lbl", {
		text      = "【カテゴリ一括追加】よく使う定番セットをまとめて登録：",
		x         = 24,
		y         = 232,
		width     = 780,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	local bulkBtnDefs = {
		{ gIdx = 1, label = "＋ 通貨・小切手・宝の地図・箱 (6種)" },
		{ gIdx = 2, label = "＋ 宝石 全9種を一括追加 (Gems)" },
		{ gIdx = 3, label = "＋ 魔法秘薬 全8種 (Magery)" },
		{ gIdx = 4, label = "＋ 霊媒秘薬 全5種 (Necro)" },
		{ gIdx = 5, label = "＋ 神秘秘薬 全4種 (Mystic)" },
		{ gIdx = 6, label = "＋ 包帯・POT全種・リンゴ・矢" },
		{ gIdx = 7, label = "＋ 生産素材(鉄/木/革)・空瓶・空巻物" },
		{ gIdx = 0, label = "▸ 全48種から1個ずつ選んで追加 ▾" },
	}
	for bIdx, bd in ipairs(bulkBtnDefs) do
		local col = ((bIdx - 1) % 2)
		local row = math.floor((bIdx - 1) / 2)
		local gCopy = bd.gIdx
		UI.CreateButton(win, win .. "PresetBulkBtn" .. tostring(bIdx), {
			text      = bd.label,
			x         = 24 + col * 398,
			y         = 252 + row * 32,
			width     = 390,
			height    = 28,
			fontScale = 0.78,
			style     = (gCopy == 0) and "default" or "primary",
			onClick   = function()
				if gCopy == 0 then
					Ag.OpenPresetAddMenu()
				else
					Ag.AddPresetGroupByIndex(gCopy)
				end
			end,
		})
	end

	UI.CreateLabel(win, win .. "PresetSec2Lbl", {
		text      = "【単品ワンクリック追加】必要な品目だけピンポイント登録：",
		x         = 24,
		y         = 383,
		width     = 780,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	local singleQuickDefs = {
		{ label = "＋ ゴールド",   item = { type = 3821,  hue = 0,    defQty = 5000, name = "ゴールド (Gold Coin)" } },
		{ label = "＋ 包帯",       item = { type = 3617,  hue = 0,    defQty = 150,  name = "きれいな包帯 (Bandage)" } },
		{ label = "＋ 回復POT",    item = { type = 3852,  hue = 0,    defQty = 15,   name = "回復POT [黄] (Heal)" } },
		{ label = "＋ 解毒POT",    item = { type = 3847,  hue = 0,    defQty = 15,   name = "解毒POT [橙] (Cure)" } },
		{ label = "＋ 活力POT",    item = { type = 3851,  hue = 0,    defQty = 15,   name = "活力POT [赤] (Refresh)" } },
		{ label = "＋ 魔法リンゴ", item = { type = 12248, hue = 1160, defQty = 10,   name = "魔法のリンゴ (Enchanted Apple)" } },
		{ label = "＋ 矢(Arrow)",  item = { type = 3903,  hue = 0,    defQty = 300,  name = "矢 (Arrow)" } },
		{ label = "＋ ボルト",     item = { type = 7163,  hue = 0,    defQty = 300,  name = "クロスボウ矢 (Bolt)" } },
		{ label = "＋ インゴット", item = { type = 7154,  hue = -1,   defQty = 100,  name = "インゴット各種 (Ingot)" } },
		{ label = "＋ 空き瓶",     item = { type = 3854,  hue = 0,    defQty = 50,   name = "空き瓶 (Empty Bottle)" } },
	}
	for sIdx, sd in ipairs(singleQuickDefs) do
		local col = ((sIdx - 1) % 5)
		local row = math.floor((sIdx - 1) / 5)
		local itCopy = sd.item
		UI.CreateButton(win, win .. "PresetSingleBtn" .. tostring(sIdx), {
			text      = sd.label,
			x         = 24 + col * 159,
			y         = 403 + row * 29,
			width     = 153,
			height    = 25,
			fontScale = 0.78,
			style     = "default",
			onClick   = function()
				Ag.AddPresetSingleItem(itCopy)
			end,
		})
	end

	UI.CreateLabel(win, win .. "PresetStatusLbl", {
		text      = "",
		x         = 24,
		y         = 464,
		width     = 788,
		height    = 20,
		fontScale = 0.73,
		wordWrap  = false,
		color     = theme.Success or theme.TextAccent,
	})

	-- Ensure all mutually-exclusive overlay widgets and pooled item rows start hidden until RefreshUI populates them
	WindowSetShowing(win .. "HelpPanelCard", false)
	WindowSetShowing(win .. "HelpTitleLbl", false)
	WindowSetShowing(win .. "BtnCloseHelp", false)
	for hIdx = 1, 11 do
		WindowSetShowing(win .. "HelpLine" .. tostring(hIdx), false)
	end
	WindowSetShowing(win .. "PresetPanelCard", false)
	WindowSetShowing(win .. "PresetTitleLbl", false)
	WindowSetShowing(win .. "BtnClosePreset", false)
	WindowSetShowing(win .. "PresetSec1Lbl", false)
	WindowSetShowing(win .. "PresetSec2Lbl", false)
	WindowSetShowing(win .. "PresetStatusLbl", false)
	for bIdx = 1, 8 do
		WindowSetShowing(win .. "PresetBulkBtn" .. tostring(bIdx), false)
	end
	for sIdx = 1, 10 do
		WindowSetShowing(win .. "PresetSingleBtn" .. tostring(sIdx), false)
	end
	for r = 1, Ag.ROWS_PER_PAGE do
		local rp = win .. "Row" .. tostring(r)
		WindowSetShowing(rp .. "Card", false)
		WindowSetShowing(rp .. "IconBox", false)
		WindowSetShowing(rp .. "Sprite", false)
		WindowSetShowing(rp .. "NameLbl", false)
		WindowSetShowing(rp .. "MetaLbl", false)
		WindowSetShowing(rp .. "HueBtn", false)
		WindowSetShowing(rp .. "StepM10", false)
		WindowSetShowing(rp .. "StepM1", false)
		WindowSetShowing(rp .. "QtyBtn", false)
		WindowSetShowing(rp .. "StepP1", false)
		WindowSetShowing(rp .. "StepP10", false)
		WindowSetShowing(rp .. "DelBtn", false)
	end

	-- Pagination Strip (y = 496)
	UI.CreateButton(win, win .. "BtnPrevPage", {
		text      = "◀ 前ページ",
		x         = 12,
		y         = 496,
		width     = 96,
		height    = 24,
		fontScale = 0.78,
		style     = "default",
		onClick   = function()
			if Ag.CurrentPage > 1 then
				Ag.CurrentPage = Ag.CurrentPage - 1
				Ag.RefreshUI()
			end
		end,
	})

	UI.CreateLabel(win, win .. "PageLbl", {
		text      = "1 / 1 ページ (0 件)",
		x         = 114,
		y         = 499,
		width     = 220,
		height    = 20,
		fontScale = 0.74,
		align     = "center",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateButton(win, win .. "BtnNextPage", {
		text      = "次ページ ▶",
		x         = 340,
		y         = 496,
		width     = 96,
		height    = 24,
		fontScale = 0.78,
		style     = "default",
		onClick   = function()
			local prof = Ag.GetActiveProfileObj()
			local maxP = math.max(1, math.ceil((prof and #prof.rules or 0) / Ag.ROWS_PER_PAGE))
			if Ag.CurrentPage < maxP then
				Ag.CurrentPage = Ag.CurrentPage + 1
				Ag.RefreshUI()
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnDragCurrent", {
		text      = "★ この機能をホットバーへドラッグ",
		x         = 508,
		y         = 496,
		width     = 320,
		height    = 24,
		fontScale = 0.78,
		style     = "default",
		tooltip   = "クリックすると現在開いているタブの実行アイコンをカーソルに掴みます。そのままホットバーの空き枠へ置いてください。",
		onClick   = function()
			local map = {
				organizer = Ag.ACTION_ORGANIZER,
				restock   = Ag.ACTION_RESTOCK,
				vendor    = Ag.ACTION_HUB,
				dress     = Ag.ACTION_DRESS,
				scavenger = Ag.ACTION_HUB,
			}
			Ag.BeginDragAction(map[Ag.ActiveTab] or Ag.ACTION_HUB)
		end,
	})

	-- Bottom Registration & Primary Run Bar (y = 528, h = 36) + Bottom-Right Drag Resize Grip ("◢")
	UI.CreateButton(win, win .. "DropZoneBtn", {
		text      = "＋ ドロップしてアイテム登録",
		x         = 12,
		y         = 528,
		width     = 244,
		height    = 36,
		fontScale = 0.80,
		style     = "primary",
		tooltip   = "カバン内のアイテムを掴んでこのボタン（または画面内のどこでも）の上で離すと即座に登録されます。品物は元のカバンへ安全に戻ります。",
		onDrop    = function()
			Ag.TryConsumeDraggedItem()
		end,
		onClick   = function()
			Ag.HandleDropZoneClick()
		end,
	})

	UI.CreateButton(win, win .. "BtnTargetAdd", {
		text      = "＋ ターゲット登録",
		x         = 262,
		y         = 528,
		width     = 172,
		height    = 36,
		fontScale = 0.80,
		style     = "primary",
		tooltip   = "クリックするとターゲットカーソルが出ます。登録したいアイテム（カバン内・箱内・装備中）をクリックしてください。",
		onDrop    = function()
			Ag.TryConsumeDraggedItem()
		end,
		onClick   = function()
			Ag.HandleDropZoneClick()
		end,
	})

	UI.CreateButton(win, win .. "BtnPresets", {
		text      = "＋ 定番プリセット",
		x         = 440,
		y         = 528,
		width     = 180,
		height    = 36,
		fontScale = 0.80,
		style     = "default",
		tooltip   = "クリックで定番アイテム（金貨・宝石・魔法/霊媒/神秘秘薬・POT・包帯・素材）の1クリック追加パネルを開閉します（右クリックで全品目メニュー）。",
		onClick   = function()
			if Ag.ActiveTab == "dress" then
				Ag.SnapshotCurrentEquipment()
				return
			end
			Ag.ShowPresetPanel = not Ag.ShowPresetPanel
			if Ag.ShowPresetPanel then
				Ag.ShowHelpGuide = false
			end
			Ag.RefreshUI()
		end,
		onRClick  = function()
			Ag.OpenPresetAddMenu()
		end,
	})

	UI.CreateButton(win, win .. "BtnRunNow", {
		text      = "▶ 今すぐ実行",
		x         = 626,
		y         = 528,
		width     = 176,
		height    = 36,
		fontScale = 0.82,
		style     = "success",
		onClick   = function()
			Ag.OnClickRunPrimary()
		end,
	})

	UI.CreateButton(win, win .. "ResizeGripBtn", {
		text        = "◢",
		x           = 808,
		y           = 540,
		width       = 24,
		height      = 24,
		fontScale   = 0.78,
		style       = "default",
		tooltip     = "左ボタンドラッグで画面サイズを 55%〜120% の範囲で自在に縮小・拡大できます（右クリックで 100% にリセット）。",
		onMouseDown = function()
			Ag.StartInteractiveResize()
		end,
		onRClick    = function()
			Ag.SetWindowScale(1.00)
		end,
	})

	Ag.ApplyScale(false, true)
	return win
end

function Ag.GetRuleIndexForRow(rowIdx)
	return ((Ag.CurrentPage - 1) * Ag.ROWS_PER_PAGE) + rowIdx
end

function Ag.OnRowToggleHue(rowIdx)
	local cat = Ag.GetCategoryKeyForUI()
	if cat == "drs" then return end
	local prof, pIdx = Ag.GetActiveProfileObj(cat)
	local idx = Ag.GetRuleIndexForRow(rowIdx)
	local r = prof and prof.rules and prof.rules[idx]
	if not r then return end

	if r.hue == -1 then
		r.hue = r.lastHue or 0
	else
		r.lastHue = r.hue
		r.hue = -1
	end
	Ag.SaveProfile(cat, pIdx)
	Ag.RefreshUI()
end

function Ag.OnRowStepQty(rowIdx, delta)
	local cat = Ag.GetCategoryKeyForUI()
	if cat == "drs" then return end
	local prof, pIdx = Ag.GetActiveProfileObj(cat)
	local idx = Ag.GetRuleIndexForRow(rowIdx)
	local r = prof and prof.rules and prof.rules[idx]
	if not r then return end

	local allowZero = (cat == "org" or cat == "sel" or cat == "scv")
	local minVal = allowZero and 0 or 1
	local nextQ  = (tonumber(r.qty) or 0) + delta
	if nextQ < minVal then nextQ = minVal end
	if nextQ > 60000 then nextQ = 60000 end
	r.qty = nextQ
	Ag.SaveProfile(cat, pIdx)
	Ag.RefreshUI()
end

function Ag.OnRowClickQty(rowIdx)
	local idx = Ag.GetRuleIndexForRow(rowIdx)
	Ag.PromptEditRuleQuantity(idx)
end

function Ag.OnRowDelete(rowIdx)
	local cat = Ag.GetCategoryKeyForUI()
	local prof, pIdx = Ag.GetActiveProfileObj(cat)
	local idx = Ag.GetRuleIndexForRow(rowIdx)
	if prof and prof.rules and prof.rules[idx] then
		table.remove(prof.rules, idx)
		local maxP = math.max(1, math.ceil(#prof.rules / Ag.ROWS_PER_PAGE))
		if Ag.CurrentPage > maxP then Ag.CurrentPage = maxP end
		Ag.SaveProfile(cat, pIdx)
		Ag.RefreshUI()
	end
end

function Ag.OnClickRunPrimary()
	if Ag.ActiveTab == "organizer" then
		Ag.QuickRunOrganizer()
	elseif Ag.ActiveTab == "restock" then
		Ag.QuickRunRestock()
	elseif Ag.ActiveTab == "vendor" then
		if Shopkeeper and Shopkeeper.RunActiveAgentFromHub then
			Shopkeeper.RunActiveAgentFromHub(Ag.VendorSubMode == "sell")
		else
			NotifyUser("NPCベンダーの売買画面を開いた状態で実行（または自動反映ON）してください。", true)
		end
	elseif Ag.ActiveTab == "dress" then
		Ag.RunDress()
	elseif Ag.ActiveTab == "scavenger" then
		Ag.ScanGroundNearby(true)
	end
end

local function SetCtxButton(win, idx, show, x, w, style, text, tooltip, onClick)
	local UI = Artemis.UI
	local btn = win .. "CtxBtn" .. tostring(idx)
	if not DoesWindowNameExist(btn) then return end
	if not show then
		WindowSetShowing(btn, false)
		return
	end
	if UI.Buttons and UI.Buttons[btn] then
		UI.Buttons[btn].width     = w
		UI.Buttons[btn].height    = 28
		UI.Buttons[btn].fontScale = 0.78
		UI.Buttons[btn].tooltip   = tooltip
		UI.Buttons[btn].onClick   = onClick
	end
	WindowSetDimensions(btn, w, 28)
	UI.Anchor(btn, "topleft", win, "topleft", x, 118)
	WindowSetShowing(btn, true)
	UI.SetButtonStyle(btn, style, text)
end

function Ag.RefreshGateStatusWidgets()
	local win = Ag.WindowName
	local Gate = Artemis.ActionGate
	local st = (Gate and Gate.GetStatus and Gate.GetStatus()) or {}
	local qCount = tonumber(st.queued or st.queueCount) or 0
	local pauseR = st.pauseReason or st.pausedReason

	if DoesWindowNameExist(win) and WindowGetShowing(win) and Artemis.UI then
		local theme = (Artemis.Config and Artemis.Config.Theme) or {}
		if qCount > 0 then
			local pauseNote = pauseR and "[待機]" or ""
			Artemis.UI.SetText(
				win .. "GateStatusLbl",
				string.format("▶ 実行中:残%d件%s", qCount, pauseNote),
				{ r = 251, g = 191, b = 36 }
			)
			Artemis.UI.SetButtonStyle(win .. "BtnStopGate", "danger", string.format("■停(%d)", qCount))
		else
			Artemis.UI.SetText(win .. "GateStatusLbl", "● 待機中", theme.TextSecondary)
			Artemis.UI.SetButtonStyle(win .. "BtnStopGate", "default", "■ 停止")
		end
	end

	Ag.UpdateControlBarVisual()
	if ContainerWindow and ContainerWindow.RefreshAllAgentHeaderButtons then
		pcall(ContainerWindow.RefreshAllAgentHeaderButtons)
	end
end

function Ag.RefreshUI()
	local win = Ag.WindowName
	if not DoesWindowNameExist(win) then return end
	if not Ag.Profiles or not Ag.Profiles.org then
		Ag.LoadAllProfiles()
	end
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	Ag.RefreshGateStatusWidgets()
	Ag.RefreshScaleWidgets()

	-- Ensure static buttons always keep crisp Light/Dark theme text colors
	for _, stBtn in ipairs({
		win .. "BtnHotbarMenu",
		win .. "BtnRenameProf",
		win .. "BtnPrevPage",
		win .. "BtnNextPage",
		win .. "BtnDragCurrent",
		win .. "ResizeGripBtn",
	}) do
		if DoesWindowNameExist(stBtn) then
			UI.SetButtonStyle(stBtn, "default")
		end
	end
	for _, priBtn in ipairs({ win .. "DropZoneBtn", win .. "BtnTargetAdd" }) do
		if DoesWindowNameExist(priBtn) then
			UI.SetButtonStyle(priBtn, "primary")
		end
	end

	-- 1. Main Tab Highlights
	for _, tId in ipairs({ "organizer", "restock", "vendor", "dress", "scavenger" }) do
		local tBtn = win .. "Tab_" .. tId
		if DoesWindowNameExist(tBtn) then
			UI.SetButtonStyle(tBtn, (Ag.ActiveTab == tId) and "primary" or "default")
		end
	end

	local cat = Ag.GetCategoryKeyForUI()
	local prof, pIdx = Ag.GetActiveProfileObj(cat)
	if not prof then return end

	-- 2. Profile Bar Buttons
	for p = 1, Ag.MAX_PROFILES do
		local pObj = Ag.Profiles[cat] and Ag.Profiles[cat][p]
		local pBtn = win .. "ProfBtn" .. tostring(p)
		if pObj and DoesWindowNameExist(pBtn) then
			local lbl = string.format("%d:%s", p, pObj.name or "")
			UI.SetButtonStyle(pBtn, (p == pIdx) and "primary" or "default", lbl)
			if UI.Buttons and UI.Buttons[pBtn] then
				UI.Buttons[pBtn].tooltip = string.format("プロファイル %d: %s (%d 件登録)", p, pObj.name or "", #(pObj.rules or {}))
			end
		end
	end

	-- 3. Context Strip per Tab (Generous widths across 840px so every label fits cleanly inside its button!)
	local bpId = Ag.GetPlayerBackpackId()
	if DoesWindowNameExist(win .. "CtxInfoLbl") then
		WindowSetDimensions(win .. "CtxInfoLbl", (Ag.ActiveTab == "scavenger") and 452 or 368, 20)
	end
	if Ag.ActiveTab == "organizer" then
		local bagTxt = "自分のメインカバン (標準)"
		if (prof.bagId or 0) > 0 then
			local hasIt = DoesPlayerHaveItem and DoesPlayerHaveItem(prof.bagId)
			bagTxt = hasIt and string.format("指定バッグ #%d (●手元)", prof.bagId) or string.format("指定バッグ #%d (▲不在→自動カバン保護)", prof.bagId)
		end
		local autoC = (Artemis.Settings and Artemis.Settings.Get and Artemis.Settings.Get("ActionGate", "AutoOrganizeCorpse", false) == true)
		UI.SetText(win .. "CtxInfoLbl", "仕分け先: " .. bagTxt, theme.TextPrimary)

		SetCtxButton(win, 1, true, 400, 136, (prof.bagId or 0) > 0 and "primary" or "default", "仕分け袋を指定",
			"回収したアイテムを入れるカバン内の小袋や箱をターゲット指定します。",
			function() Ag.StartTargetMode("set_bag", { cat = "org" }) end)

		local mVal = tonumber(prof.magicMode) or 0
		local mTxt = (mVal == 999 and "鑑定: AF/特効") or (mVal > 0 and ("鑑定: " .. tostring(mVal) .. "+") or "鑑定回収: OFF")
		SetCtxButton(win, 2, true, 540, 138, mVal > 0 and "warning" or "default", mTxt,
			"クリックでマジック装備の自動鑑定回収フィルタ（OFF → スコア80+ → 120+ → AF・特効のみ）を切り替えます。",
			function()
				local cycle = { [0] = 80, [80] = 120, [120] = 999, [999] = 0 }
				prof.magicMode = cycle[mVal] or 0
				Ag.SaveProfile("org", pIdx)
				Ag.RefreshUI()
			end)

		SetCtxButton(win, 3, true, 682, 140, autoC and "success" or "default", autoC and "死体自動: ON" or "死体自動: OFF",
			"ONにするとモンスターの死体を開いた瞬間に自動で整理・回収を実行します。",
			function()
				if Artemis.Settings and Artemis.Settings.Set then
					Artemis.Settings.Set("ActionGate", "AutoOrganizeCorpse", not autoC)
				end
				Ag.RefreshUI()
			end)

	elseif Ag.ActiveTab == "restock" then
		local srcTxt = (prof.bagId and prof.bagId > 0)
			and string.format("補充元: 指定箱 #%d ➔ 自分のカバン", prof.bagId)
			or "補充元: 開いている銀行/箱 ➔ 自分のカバン"
		UI.SetText(win .. "CtxInfoLbl", srcTxt, theme.TextPrimary)

		SetCtxButton(win, 1, true, 398, 154, (prof.bagId or 0) > 0 and "primary" or "default", "補充元の箱を指定",
			"特定のセキュア箱や銀行袋を補充元として記憶します（未指定でも開いている銀行・箱を自動検出します）。",
			function() Ag.StartTargetMode("set_bag", { cat = "res" }) end)

		SetCtxButton(win, 2, true, 558, 264, "warning", "★ 今のカバンの中身を丸ごと記憶",
			"現在自分のメインバックパックに入っている秘薬・包帯・POT・矢の種類と合計数をそのまま補充目標として一括登録します！",
			function() Ag.SnapshotBackpackForRestock() end)

		SetCtxButton(win, 3, false, 0, 10, "default", "", nil, nil)

	elseif Ag.ActiveTab == "vendor" then
		local autoV = (Artemis.Settings and Artemis.Settings.Get and Artemis.Settings.Get("ActionGate", "AutoVendorAgent", false) == true)
		UI.SetText(
			win .. "CtxInfoLbl",
			Ag.VendorSubMode == "sell"
				and "モード: 売却リスト（保険・ブレス品・小袋は保護）"
				or "モード: 購入リスト（NPC店在庫から即時カート反映）",
			theme.TextPrimary
		)
		SetCtxButton(win, 1, true, 400, 136, Ag.VendorSubMode == "buy" and "primary" or "default", "購入リスト(Buy)",
			"NPCベンダーから自動購入するアイテムリストを編集します。",
			function() Ag.VendorSubMode = "buy"; Ag.CurrentPage = 1; Ag.RefreshUI() end)

		SetCtxButton(win, 2, true, 540, 138, Ag.VendorSubMode == "sell" and "primary" or "default", "売却リスト(Sell)",
			"NPCベンダーへ自動売却するアイテムリストを編集します。",
			function() Ag.VendorSubMode = "sell"; Ag.CurrentPage = 1; Ag.RefreshUI() end)

		SetCtxButton(win, 3, true, 682, 140, autoV and "success" or "default", autoV and "店自動反映: ON" or "店自動反映: OFF",
			"ONにするとNPCベンダーの買い物/売却画面を開いた瞬間にカートへ数量を自動入力します（確定ボタンを押すまで決済されません）。",
			function()
				if Artemis.Settings and Artemis.Settings.Set then
					Artemis.Settings.Set("ActionGate", "AutoVendorAgent", not autoV)
				end
				Ag.RefreshUI()
			end)

	elseif Ag.ActiveTab == "dress" then
		UI.SetText(win .. "CtxInfoLbl", string.format("登録部位: %d / 19 箇所（破損時は同タイプ代替検索）", #prof.rules), theme.TextPrimary)
		SetCtxButton(win, 1, true, 384, 232, "warning", "★ 今の全身装備を丸ごと記憶",
			"現在キャラクターが装着している全19部位の装備を一括スキャンしてこのセットに記憶します！",
			function() Ag.SnapshotCurrentEquipment() end)

		SetCtxButton(win, 2, true, 620, 102, "primary", "▼ セット脱衣",
			"このセットに含まれる部位だけを脱いでメインバックパックへ収納します。",
			function() Ag.RunUndress(nil, false) end)

		SetCtxButton(win, 3, true, 726, 96, "danger", "全身脱衣",
			"現在装着しているすべての装備を脱いでメインバックパックへ収納します。",
			function() Ag.RunUndress(nil, true) end)

	elseif Ag.ActiveTab == "scavenger" then
		local scavOn = Ag.IsScavengerEnabled()
		UI.SetText(win .. "CtxInfoLbl", "Ctrl+Shift検知時またはカーソル通過時、半径2マス以内を安全回収", theme.TextPrimary)
		SetCtxButton(win, 1, true, 486, 192, scavOn and "success" or "default", scavOn and "地面自動回収: ON" or "地面自動回収: OFF",
			"ONにするとCtrl+Shiftハンドル表示中（歩いたまま自動追従）やマウス通過時に2マス以内の登録品を自動で拾います。",
			function() Ag.SetScavengerEnabled(not scavOn) end)

		SetCtxButton(win, 2, true, 682, 140, "primary", "▶ 足元スキャン",
			"今すぐ検知済みの足元（2マス以内）アイテムをスキャンして回収します。",
			function() Ag.ScanGroundNearby(true) end)

		SetCtxButton(win, 3, false, 0, 10, "default", "", nil, nil)
	end

	-- 4. Step-by-Step Guide Banner & Bottom Action Bar Labels per Tab
	local stepTextMap = {
		organizer = "手順: ①下の[＋登録 / 定番プリセット]で回収品を追加 ➔ ②必要なら[仕分け袋を指定] ➔ ③箱や死体を開いて[▶ 箱・死体を整理]",
		restock   = "手順: ①[★ 今のカバンの中身を丸ごと記憶]または下の[＋登録] ➔ ②目標数を調整 ➔ ③銀行や補充箱を開いて[▶ 今すぐ補充]",
		vendor    = "手順: ①上で[購入リスト]か[売却リスト]を選択 ➔ ②下の[＋登録 / 定番プリセット]で追加 ➔ ③NPC売買画面を開いて[▶ カートへ反映]",
		dress     = "手順: ①着たい装備をキャラに装着 ➔ ②上の[★ 今の全身装備を丸ごと記憶]を押す ➔ ③右下の[▶ セットを着る]で一括着替え",
		scavenger = "手順: ①拾う品を登録(金貨は登録済) ➔ ②[地面自動回収: ON]に切替 ➔ ③Ctrl+Shiftで検知させ2マス以内へ歩くと自動拾得",
	}
	if DoesWindowNameExist(win .. "StepGuideLbl") then
		UI.SetText(win .. "StepGuideLbl", stepTextMap[Ag.ActiveTab] or stepTextMap.organizer, theme.TextAccent)
	end
	if DoesWindowNameExist(win .. "BtnHelpGuide") then
		UI.SetButtonStyle(win .. "BtnHelpGuide", Ag.ShowHelpGuide and "primary" or "warning", Ag.ShowHelpGuide and "×閉じる" or "？使い方")
	end

	local pBtnStyle = Ag.ShowPresetPanel and "primary" or "default"
	local pBtnLabel = Ag.ShowPresetPanel and "× プリセット閉" or "＋ 定番プリセット"
	if Ag.ActiveTab == "dress" then
		Ag.ShowPresetPanel = false
		UI.SetButtonStyle(win .. "BtnPresets", "warning", "★ 全身装備を記憶")
		UI.SetButtonStyle(win .. "BtnRunNow", "success", "▶ セットを着る")
	elseif Ag.ActiveTab == "vendor" then
		UI.SetButtonStyle(win .. "BtnPresets", pBtnStyle, pBtnLabel)
		UI.SetButtonStyle(win .. "BtnRunNow", "success", "▶ カートへ反映")
	elseif Ag.ActiveTab == "scavenger" then
		UI.SetButtonStyle(win .. "BtnPresets", pBtnStyle, pBtnLabel)
		UI.SetButtonStyle(win .. "BtnRunNow", "success", "▶ 足元スキャン")
	elseif Ag.ActiveTab == "restock" then
		UI.SetButtonStyle(win .. "BtnPresets", pBtnStyle, pBtnLabel)
		UI.SetButtonStyle(win .. "BtnRunNow", "success", "▶ 今すぐ補充")
	else
		UI.SetButtonStyle(win .. "BtnPresets", pBtnStyle, pBtnLabel)
		UI.SetButtonStyle(win .. "BtnRunNow", "success", "▶ 箱・死体を整理")
	end

	-- 4b. Toggle Built-in Help Guide & In-Window Preset Picker Overlays
	local showHelp   = (Ag.ShowHelpGuide == true)
	local showPreset = (not showHelp) and (Ag.ShowPresetPanel == true) and (Ag.ActiveTab ~= "dress")
	local overlayOpen = (showHelp or showPreset)

	if DoesWindowNameExist(win .. "HelpPanelCard") then
		WindowSetShowing(win .. "HelpPanelCard", showHelp)
		WindowSetShowing(win .. "HelpTitleLbl", showHelp)
		WindowSetShowing(win .. "BtnCloseHelp", showHelp)
		for hIdx = 1, 11 do
			local hl = win .. "HelpLine" .. tostring(hIdx)
			if DoesWindowNameExist(hl) then
				WindowSetShowing(hl, showHelp)
			end
		end
	end

	if DoesWindowNameExist(win .. "PresetPanelCard") then
		WindowSetShowing(win .. "PresetPanelCard", showPreset)
		WindowSetShowing(win .. "PresetTitleLbl", showPreset)
		WindowSetShowing(win .. "BtnClosePreset", showPreset)
		WindowSetShowing(win .. "PresetSec1Lbl", showPreset)
		WindowSetShowing(win .. "PresetSec2Lbl", showPreset)
		WindowSetShowing(win .. "PresetStatusLbl", showPreset)
		for bIdx = 1, 8 do
			local bb = win .. "PresetBulkBtn" .. tostring(bIdx)
			if DoesWindowNameExist(bb) then
				WindowSetShowing(bb, showPreset)
			end
		end
		for sIdx = 1, 10 do
			local sb = win .. "PresetSingleBtn" .. tostring(sIdx)
			if DoesWindowNameExist(sb) then
				WindowSetShowing(sb, showPreset)
			end
		end
		if showPreset then
			local statusMsg = (Ag.LastPresetNote ~= "")
				and Ag.LastPresetNote
				or string.format("現在 %d 件登録中 ― 追加したいボタンを押してください（複数連続で追加できます）", #prof.rules)
			UI.SetText(win .. "PresetStatusLbl", statusMsg, (Ag.LastPresetNote ~= "") and theme.TextAccent or theme.TextSecondary)
		end
	end

	-- 5. Populate 7 Pooled Item Rows
	local totalRules = #prof.rules
	local maxPages   = math.max(1, math.ceil(totalRules / Ag.ROWS_PER_PAGE))
	if Ag.CurrentPage > maxPages then Ag.CurrentPage = maxPages end

	UI.SetText(win .. "PageLbl", string.format("%d / %d ページ (%d 件)", Ag.CurrentPage, maxPages, totalRules), theme.TextSecondary)

	if totalRules == 0 and not overlayOpen then
		WindowSetShowing(win .. "EmptyGuideLbl", true)
		local guide = (Ag.ActiveTab == "dress")
			and "【未登録】まだ装備セットが登録されていません。\n①普段の装備をキャラクターに着せる ➔ ②上の『★ 今の全身装備を丸ごと記憶』を押すだけで完成です！"
			or (Ag.ActiveTab == "restock")
				and "【未登録】まだ補充リストが登録されていません。\n上の『★ 今のカバンの中身を丸ごと記憶』を押すか、下の3つの登録ボタン（ドロップ / ターゲット / 定番プリセット）から追加してください！"
				or "【未登録】まだ対象アイテムが登録されていません。\n下の『＋ ドロップしてアイテム登録』『＋ ターゲット登録』『＋ 定番プリセット』のいずれかでアイテムを追加してください！"
		UI.SetText(win .. "EmptyGuideLbl", guide, theme.TextSecondary)
	else
		WindowSetShowing(win .. "EmptyGuideLbl", false)
	end

	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local pd  = (pid > 0 and WindowData.Paperdoll) and WindowData.Paperdoll[pid] or nil

	for r = 1, Ag.ROWS_PER_PAGE do
		local rp  = win .. "Row" .. tostring(r)
		local idx = Ag.GetRuleIndexForRow(r)
		local rule = (not overlayOpen) and prof.rules[idx] or nil

		if not rule then
			WindowSetShowing(rp .. "Card", false)
			WindowSetShowing(rp .. "IconBox", false)
			WindowSetShowing(rp .. "Sprite", false)
			WindowSetShowing(rp .. "NameLbl", false)
			WindowSetShowing(rp .. "MetaLbl", false)
			WindowSetShowing(rp .. "HueBtn", false)
			WindowSetShowing(rp .. "StepM10", false)
			WindowSetShowing(rp .. "StepM1", false)
			WindowSetShowing(rp .. "QtyBtn", false)
			WindowSetShowing(rp .. "StepP1", false)
			WindowSetShowing(rp .. "StepP10", false)
			WindowSetShowing(rp .. "DelBtn", false)
		else
			WindowSetShowing(rp .. "Card", true)
			WindowSetShowing(rp .. "IconBox", true)
			WindowSetShowing(rp .. "NameLbl", true)
			WindowSetShowing(rp .. "MetaLbl", true)
			WindowSetShowing(rp .. "DelBtn", true)

			local itemName = Ag.ResolveItemName(rule.type)
			UI.SetText(rp .. "NameLbl", itemName, theme.TextPrimary)

			if EquipmentData and EquipmentData.UpdateItemIcon and (tonumber(rule.type) or 0) > 0 then
				WindowSetShowing(rp .. "Sprite", true)
				Ag._IconScratch = Ag._IconScratch or {}
				local sc = Ag._IconScratch
				sc.objectType = tonumber(rule.type) or 0
				sc.hueId      = (rule.hue and rule.hue > 0) and rule.hue or 0
				sc.quantity   = (rule.qty and rule.qty > 0) and rule.qty or nil
				sc.iconName   = nil
				sc.iconScale  = nil
				sc.newWidth   = nil
				sc.newHeight  = nil
				sc.hue        = nil
				pcall(EquipmentData.UpdateItemIcon, rp .. "Sprite", sc)
			else
				WindowSetShowing(rp .. "Sprite", false)
			end

			if cat == "drs" then
				WindowSetShowing(rp .. "HueBtn", false)
				WindowSetShowing(rp .. "StepM10", false)
				WindowSetShowing(rp .. "StepM1", false)
				WindowSetShowing(rp .. "StepP1", false)
				WindowSetShowing(rp .. "StepP10", false)
				WindowSetShowing(rp .. "QtyBtn", true)

				local slotName = Ag.SLOT_NAME_MAP[rule.slot] or ("Slot " .. tostring(rule.slot))
				local eqNow = (pd and pd[rule.slot] and tonumber(pd[rule.slot].slotId)) or 0
				local statusStr = (eqNow == rule.id and rule.id > 0)
					and "● 装着中"
					or ((DoesPlayerHaveItem and rule.id > 0 and DoesPlayerHaveItem(rule.id)) and "● カバン内所持" or "▲ カバン外/代替検索")
				UI.SetText(rp .. "MetaLbl", string.format("[%s] %s (Type:%d)", slotName, statusStr, rule.type), theme.TextSecondary)
				UI.SetButtonStyle(rp .. "QtyBtn", (eqNow == rule.id and rule.id > 0) and "success" or "default", slotName)
			else
				WindowSetShowing(rp .. "HueBtn", true)
				WindowSetShowing(rp .. "StepM10", true)
				WindowSetShowing(rp .. "StepM1", true)
				WindowSetShowing(rp .. "QtyBtn", true)
				WindowSetShowing(rp .. "StepP1", true)
				WindowSetShowing(rp .. "StepP10", true)
				UI.SetButtonStyle(rp .. "StepM10", "default", "-10")
				UI.SetButtonStyle(rp .. "StepM1", "default", "-1")
				UI.SetButtonStyle(rp .. "StepP1", "default", "+1")
				UI.SetButtonStyle(rp .. "StepP10", "default", "+10")

				local inBp = (bpId > 0) and Ag.CountItemsInContainer(bpId, rule.type, rule.hue) or 0
				UI.SetText(
					rp .. "MetaLbl",
					string.format("Type: %d  |  現在カバン内: %d 個", rule.type, inBp),
					theme.TextSecondary
				)

				if rule.hue == -1 then
					UI.SetButtonStyle(rp .. "HueBtn", "success", "色不問(全色)")
				else
					UI.SetButtonStyle(rp .. "HueBtn", "default", "色:#" .. tostring(rule.hue))
				end

				local q = tonumber(rule.qty) or 0
				local qText = (q <= 0 and (cat == "org" or cat == "sel" or cat == "scv"))
					and "全量(すべて)"
					or (tostring(q) .. " 個")
				UI.SetButtonStyle(rp .. "QtyBtn", "primary", qText)
			end
		end
	end
end

local TAB_ALIAS_MAP = {
	org       = "organizer",
	organizer = "organizer",
	res       = "restock",
	restock   = "restock",
	buy       = "vendor",
	sel       = "vendor",
	vendor    = "vendor",
	drs       = "dress",
	dress     = "dress",
	scv       = "scavenger",
	scavenger = "scavenger",
}

function Ag.OpenTab(tabId, subMode)
	if tabId then
		if tabId == "buy" then subMode = "buy"
		elseif tabId == "sel" then subMode = "sell" end
		Ag.ActiveTab = TAB_ALIAS_MAP[tabId] or tabId
	end
	if subMode then Ag.VendorSubMode = subMode end
	if Ag.ActiveTab == "dress" then
		Ag.ShowPresetPanel = false
	end
	local win = Ag.EnsureWindow()
	if not win or not DoesWindowNameExist(win) then return end
	if WindowGetShowing(win) then
		WindowSetShowing(win, false)
	end
	WindowSetShowing(win, true)
	Ag.ApplyScale(true, true)
	Ag.RefreshUI()
	Ag.UpdateControlBarVisual()
end

function Ag.ToggleWindow(tabId)
	local normTab = tabId and (TAB_ALIAS_MAP[tabId] or tabId) or nil
	local win = Ag.WindowName
	if DoesWindowNameExist(win) and WindowGetShowing(win) and (not normTab or Ag.ActiveTab == normTab) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
		WindowSetShowing(win, false)
		Ag.UpdateControlBarVisual()
		return
	end
	Ag.OpenTab(tabId)
end

----------------------------------------------------------------
-- 9. Hotbar Actions (5706..5710), ControlBar & Context Menus
----------------------------------------------------------------
function Ag.RegisterActionData()
	if not ActionsWindow then return end
	ActionsWindow.ActionData = ActionsWindow.ActionData or {}
	local cmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 64

	for actId, def in pairs(Ag.HOTBAR_ACTIONS) do
		ActionsWindow.ActionData[actId] = {
			type           = cmdType,
			inActionWindow = true,
			iconId         = def.iconId,
			nameString     = W(def.name),
			detailString   = W(def.detail),
			callback       = def.callback,
		}
	end

	if ActionsWindow.Groups then
		local function ensureInGroup(grpIdx, actId)
			local grp = ActionsWindow.Groups[grpIdx]
			if grp and type(grp.index) == "table" then
				for _, id in ipairs(grp.index) do
					if id == actId then return end
				end
				table.insert(grp.index, 1, actId)
			end
		end
		for _, actId in ipairs({ 5710, 5709, 5708, 5707, 5706 }) do
			ensureInGroup(1, actId)
			ensureInGroup(15, actId)
		end
	end
	if ActionsWindow.UpdateIcons and DoesWindowNameExist("ActionsWindow") then
		pcall(ActionsWindow.UpdateIcons)
	end
end

function Ag.BeginDragAction(actionId)
	actionId = tonumber(actionId) or Ag.ACTION_HUB
	local def = Ag.HOTBAR_ACTIONS[actionId]
	if not def then return end
	Ag.RegisterActionData()
	if DragSlotSetActionMouseClickData and SystemData and SystemData.UserAction then
		DragSlotSetActionMouseClickData(
			SystemData.UserAction.TYPE_SPEECH_USER_COMMAND,
			def.id,
			def.iconId
		)
	end
end

function Ag.OpenHotbarDragMenu()
	if not ContextMenu then return end
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ エージェント管理ハブを開くアイコンを掴む"), 0, "ag_hb_drag_5706", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ [整理・回収] 実行アイコンを掴む"), 0, "ag_hb_drag_5707", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ [ワンクリック補充] 実行アイコンを掴む"), 0, "ag_hb_drag_5708", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ [装備セット着用] 実行アイコンを掴む"), 0, "ag_hb_drag_5709", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ [装備セット解除] 実行アイコンを掴む"), 0, "ag_hb_drag_5710", nil, false)
	ContextMenu.ActivateLuaContextMenu(function(code)
		local id = type(code) == "string" and tonumber(string.match(code, "^ag_hb_drag_(%d+)$"))
		if id then
			Ag.BeginDragAction(id)
		end
	end)
end

function Ag.OpenControlBarContextMenu()
	if not ContextMenu then return end
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ エージェント統合管理を開く"), 0, "ag_cb_open", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("▶ 今すぐ整理・回収を実行 [Organizer]"), 0, "ag_cb_run_org", nil, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("▶ 今すぐ補充を実行 [Restock]"), 0, "ag_cb_run_res", nil, false)

	local drsSub = {}
	for p = 1, Ag.MAX_PROFILES do
		local pr = Ag.Profiles.drs and Ag.Profiles.drs[p]
		table.insert(drsSub, {
			str        = W(string.format("セット %d を着る: %s", p, pr and pr.name or "")),
			flags      = 0,
			returnCode = "ag_cb_drs_" .. tostring(p),
			param      = p,
			pressed    = (Ag.ActiveProfile.drs == p),
		})
	end
	table.insert(drsSub, { str = W("▼ 現在のセットを脱ぐ"), flags = 0, returnCode = "ag_cb_undrs", param = nil, pressed = false })
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 装備セット着せ替え ▸"), 0, 0, nil, false, drsSub)

	local scavOn = Ag.IsScavengerEnabled()
	ContextMenu.CreateLuaContextMenuItemWithString(W("● 地面自動回収 [Scavenger]"), 0, "ag_cb_scav", nil, scavOn)
	if Artemis.ActionGate and Artemis.ActionGate.IsBusy and Artemis.ActionGate.IsBusy() then
		ContextMenu.CreateLuaContextMenuItemWithString(W("■ 実行中のキューを緊急停止"), 0, "ag_cb_stop", nil, false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ ホットバー登録アイコンを掴む ▸"), 0, "ag_cb_hbmenu", nil, false)

	ContextMenu.ActivateLuaContextMenu(function(code, param)
		if code == "ag_cb_open" then Ag.ToggleWindow()
		elseif code == "ag_cb_run_org" then Ag.QuickRunOrganizer()
		elseif code == "ag_cb_run_res" then Ag.QuickRunRestock()
		elseif type(code) == "string" and string.find(code, "^ag_cb_drs_") then Ag.RunDress(tonumber(param) or 1)
		elseif code == "ag_cb_undrs" then Ag.RunUndress(nil, false)
		elseif code == "ag_cb_scav" then Ag.SetScavengerEnabled(not Ag.IsScavengerEnabled())
		elseif code == "ag_cb_stop" and Artemis.ActionGate then Artemis.ActionGate.StopAll("menu_stop")
		elseif code == "ag_cb_hbmenu" then Ag.OpenHotbarDragMenu()
		end
	end)
end

function Ag.AppendSlotContextMenu(actionId, param)
	if not ContextMenu or not param then return end
	local def = Ag.HOTBAR_ACTIONS[tonumber(actionId) or 0]
	if not def then return end

	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ エージェント統合管理を開く"), 0, "artemis_ag_hb_open", param, false)
	if def.cat then
		local sub = {
			{
				str        = W("現在選択中のプロファイルを実行 (連動)"),
				flags      = 0,
				returnCode = "artemis_ag_hb_prof_0",
				param      = { hb = param, actId = def.id, p = 0 },
				pressed    = false,
			},
		}
		for p = 1, Ag.MAX_PROFILES do
			local pr = Ag.Profiles[def.cat] and Ag.Profiles[def.cat][p]
			table.insert(sub, {
				str        = W(string.format("プロファイル %d 固定: %s", p, pr and pr.name or "")),
				flags      = 0,
				returnCode = "artemis_ag_hb_prof_" .. tostring(p),
				param      = { hb = param, actId = def.id, p = p },
				pressed    = false,
			})
		end
		ContextMenu.CreateLuaContextMenuItemWithString(W("★ 実行プロファイル指定 ▸"), 0, 0, param, false, sub)
	end
end

function Ag.HandleContextMenuReturnCode(returnCode, param)
	if type(returnCode) ~= "string" or not string.find(returnCode, "^artemis_ag_hb_") then
		return false
	end
	if returnCode == "artemis_ag_hb_open" then
		Ag.ToggleWindow()
		return true
	end
	local pStr = string.match(returnCode, "^artemis_ag_hb_prof_(%d+)$")
	if pStr and param and param.hb and param.actId then
		local pVal = tonumber(pStr) or 0
		local hid  = param.hb.HotbarId
		local slot = param.hb.ItemIndex
		local sub  = param.hb.SubIndex or 0
		local arg  = (pVal > 0) and tostring(pVal) or ""
		local scriptMap = {
			[5707] = L"script Artemis.Agents.QuickRunOrganizer(" .. StringToWString(arg) .. L")",
			[5708] = L"script Artemis.Agents.QuickRunRestock(" .. StringToWString(arg) .. L")",
			[5709] = L"script Artemis.Agents.QuickRunDress(" .. StringToWString(arg) .. L")",
			[5710] = L"script Artemis.Agents.QuickRunUndress(" .. StringToWString(arg) .. L")",
		}
		if scriptMap[param.actId] and UserActionSpeechSetText then
			UserActionSpeechSetText(hid, slot, sub, scriptMap[param.actId])
			NotifyUser(pVal > 0 and string.format("このスロットをプロファイル %d 専用に設定しました。", pVal) or "このスロットを現在選択中プロファイル連動に設定しました。", true)
		end
		return true
	end
	return false
end

function Ag.UpdateControlBarVisual()
	local cbWin = (Artemis.ControlBar and Artemis.ControlBar.WindowName) or "ArtemisControlBar"
	local cbBtn = cbWin .. "BtnAgent"
	if not DoesWindowNameExist(cbBtn) or not Artemis.UI then return end

	local Gate = Artemis.ActionGate
	local st   = (Gate and Gate.GetStatus and Gate.GetStatus()) or {}
	local qCount = tonumber(st.queued or st.queueCount) or 0
	local isOpen = DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName)

	if qCount > 0 then
		Artemis.UI.SetButtonStyle(cbBtn, "warning", string.format("Ag(%d)", qCount))
	elseif isOpen then
		Artemis.UI.SetButtonStyle(cbBtn, "active", "Agent●")
	else
		Artemis.UI.SetButtonStyle(cbBtn, "default", "Agent")
	end
end

function Ag.OnSettingsChanged()
	if DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then
		Ag.RefreshUI()
	end
end

function Ag.ApplyTheme()
	if DoesWindowNameExist(Ag.WindowName) then
		Ag.ApplyScale(false, true)
		if WindowGetShowing(Ag.WindowName) then
			Ag.RefreshUI()
		end
	end
	Ag.UpdateControlBarVisual()
end

----------------------------------------------------------------
-- 10. Lifecycle & Periodic Scavenger Sweep
----------------------------------------------------------------
function Ag.OnOneSecondTick()
	if Ag.IsScavengerEnabled() then
		Ag.ScanGroundNearby(false)
	end

	-- Periodic 30s GC sweep of temporary cooldown maps so memory stays O(1) over 24h+ sessions
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	if now - (Ag._LastSweepTime or 0) >= 30.0 then
		Ag._LastSweepTime = now
		for oid, exp in pairs(Ag.ScavengedRecent) do
			if type(exp) ~= "number" or now >= exp then
				Ag.ScavengedRecent[oid] = nil
			end
		end
		for cid, exp in pairs(Ag.OrganizedCorpses) do
			if type(exp) == "number" and now >= exp then
				Ag.OrganizedCorpses[cid] = nil
			end
		end
	end
end

function Ag.Initialize()
	Ag.LoadAllProfiles()
	Ag.RegisterActionData()

	if Artemis.ActionGate and Artemis.ActionGate.RegisterListener then
		Artemis.ActionGate.RegisterListener("AgentManager", function()
			Ag.RefreshGateStatusWidgets()
		end)
	end

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("AgentManager1s", "1s", Ag.OnOneSecondTick)
	end

	Ag.UpdateControlBarVisual()
end

function Ag.Shutdown()
	Ag._ResizeState = nil
	Ag._PendingContainerJob = nil
	if DoesWindowNameExist(Ag.ListenerWinName) then
		WindowUnregisterEventHandler(Ag.ListenerWinName, SystemData.Events.TARGET_SEND_ID_CLIENT)
		if SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
			WindowUnregisterEventHandler(Ag.ListenerWinName, SystemData.Events.L_BUTTON_UP_PROCESSED)
		end
		DestroyWindow(Ag.ListenerWinName)
	end
	if DoesWindowNameExist(Ag.WindowName) and Artemis.UI and Artemis.UI.SaveWindowPos then
		Artemis.UI.SaveWindowPos(Ag.WindowName)
	end
	if Artemis.ActionGate and Artemis.ActionGate.UnregisterListener then
		Artemis.ActionGate.UnregisterListener("AgentManager")
	end
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("AgentManager1s")
		Artemis.Scheduler.Unregister("AgentResizeDrag")
		Artemis.Scheduler.Unregister("AgentPendingContainer")
	end
end
