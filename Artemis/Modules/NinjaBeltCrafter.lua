----------------------------------------------------------------
-- Artemis Ninja Belt Auto-Crafter (Poisoned Shuriken Belt Maker)
-- File: Modules/NinjaBeltCrafter.lua
--
-- Automates end-to-end creation of Deadly-Poisoned Shuriken Ninja Belts:
--   1. On-demand restock from source container via Artemis.ActionGate
--      (Leather, Iron Ingots, Empty Bottles, Nightshade, backup tools,
--       and optional pre-made items when individual steps are skipped).
--   2. Tailoring: Craft Leather Ninja Belt (or pull empty belt if skipped).
--   3. Blacksmithing + Poisoning + Alchemy:
--      - [10ch Batch Mode (Default / Cost-Saving)]:
--          Craft 2ch Shurikens -> Load into belt to merge into 10ch ->
--          Unload 10ch stack -> Craft Deadly Poison (retry on fail) ->
--          Poisoning (Skill 30) on 10ch stack (verify TID 1062415, retry) ->
--          Reload poisoned 10ch stack into belt.
--      - [2ch Individual Mode]:
--          Repeat (Craft 2ch Shuriken -> Craft Deadly Poison ->
--          Apply Poisoning -> Load into belt) until belt reaches 10ch.
--   4. Optional auto-store of finished belts into destination container.
--
-- 100% Lua via Artemis.UI (Zero extra XML files, Source/ untouched).
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.NinjaBeltCrafter = Artemis.NinjaBeltCrafter or {}
-- Global 1-dot alias required for UOSA C++ WindowRegisterEventHandler
NinjaBeltCrafter = Artemis.NinjaBeltCrafter

local NBC = Artemis.NinjaBeltCrafter

----------------------------------------------------------------
-- 1. Constants, Item Types, Cliloc TIDs & Default Settings
----------------------------------------------------------------
NBC.ACTION_ID          = 5757
NBC.ICON_ID            = 890085
NBC.COMMAND_W          = L"script NinjaBeltCrafter.ToggleWindow()"
NBC.RUNNER_MACRO_NAME  = L"NinjaBelt_Auto"
NBC.TEMP_HOTBAR_ID     = 4998 -- Internal temp hotbar (>= 4900, auto-purged by HotbarSystem)

NBC.WIN_NAME      = "ArtemisNinjaBeltCrafterWindow"
NBC.HELP_WIN_NAME = "ArtemisNinjaBeltHelpWindow"
NBC.EVT_WIN_NAME  = "ArtemisNinjaBeltCrafterEvtWin"
NBC.WIN_W         = 448
NBC.WIN_H         = 766
NBC.HELP_WIN_W    = 508
NBC.HELP_WIN_H    = 536
NBC.HELP_ROWS     = 22
NBC.LOG_MAX_LINES = 200
NBC.LOG_VIEW_ROWS = 9

-- Object Types
NBC.TYPE_BELT           = 10128 -- 0x2790 Leather Ninja Belt
NBC.TYPE_SHURIKEN       = 10156 -- 0x27AC Shuriken
NBC.TYPE_FUKIYA_SET     = { [10154] = true, [10229] = true } -- 0x27AA / 0x27F5 Fukiya
NBC.TYPE_FUKIYA_DARTS   = 10246 -- 0x2806 Fukiya Darts
NBC.TYPE_WOOD_SET       = { [7127] = true, [7133] = true } -- 0x1BD7 Boards / 0x1BDD Logs
NBC.TYPE_POISON_POT     = 3850  -- 0x0F0A Green Poison Potion
NBC.TYPE_EMPTY_BOTTLE   = 3854  -- 0x0F0E Empty Bottle
NBC.TYPE_NIGHTSHADE     = 3976  -- 0x0F88 Nightshade
NBC.TYPE_IRON_INGOT     = 7154  -- 0x1BF2 Ingots
NBC.TYPE_LEATHER_SET    = { [4225] = true, [4216] = true, [4217] = true } -- Cut Leather / Leather / Hides

NBC.TOOL_TAILOR_SET     = { [3997] = true } -- Sewing Kit
NBC.TOOL_SMITH_SET      = { [5091] = true, [5092] = true, [4027] = true, [4028] = true, [5093] = true, [4020] = true, [4021] = true } -- Smith's Hammer / Tongs / Sledge
NBC.TOOL_ALCHEMY_SET    = { [3739] = true } -- Mortar and Pestle
NBC.TOOL_TINKER_SET     = { [7864] = true, [7865] = true, [7868] = true } -- Tool Kit / Tinker's Tools
NBC.TOOL_CARPENTRY_SET  = {
	[4148] = true, [4136] = true, [4138] = true, [4139] = true, [4140] = true,
	[4142] = true, [4144] = true, [4146] = true, [4150] = true,
	[4324] = true, [4325] = true, [4326] = true, [4327] = true,
} -- Saw / Dovetail Saw / Hammer / Planes / Froe / Draw Knife / Inshave / Scorp
NBC.TOOL_BOWCRAFT_SET   = { [4130] = true, [4131] = true } -- 0x1022 / 0x1023 Fletcher's Tools

-- Skill & ContextMenu IDs
NBC.SKILL_POISONING     = 30
NBC.CTX_LOAD_SHURIKEN   = 701
NBC.CTX_UNLOAD_FALLBACK = 702

-- Cliloc TIDs
NBC.TID_DEADLY_POISON_CHARGES = 1062415 -- deadly poison charges: ~1_val~
NBC.TID_BELT_SET        = { [1030128] = true, [1030203] = true }
NBC.TID_FUKIYA_SET      = { [1030154] = true, [1030229] = true }
NBC.TID_ALCHEMY_MENU    = 1044001
NBC.TID_BLACKSMITH_MENU = 1044002
NBC.TID_CARPENTRY_MENU  = 1044004
NBC.TID_TAILORING_MENU  = 1044005
NBC.TID_BOWCRAFT_MENU   = 1044006
NBC.TID_TINKERING_MENU  = 1044007

-- All 7 UO Wood Types (Verified from GameData.uop / Interface.uop / hues.mul)
NBC.WOOD_TYPES = {
	{ mode = 1, idx = 0, hue = 0,    tid = 1072643, ecBtn = 5000, nameJa = "通常木材", nameEn = "Plain Wood", keys = { "plain", "wood", "boards", "logs", "通常", "普通", "木材" } },
	{ mode = 2, idx = 1, hue = 2010, tid = 1072644, ecBtn = 5001, nameJa = "Oak",      nameEn = "Oak",        keys = { "oak", "オーク" } },
	{ mode = 3, idx = 2, hue = 1191, tid = 1072645, ecBtn = 5002, nameJa = "Ash",      nameEn = "Ash",        keys = { "ash", "アッシュ" } },
	{ mode = 4, idx = 3, hue = 1192, tid = 1072646, ecBtn = 5003, nameJa = "Yew",      nameEn = "Yew",        keys = { "yew", "ユー" } },
	{ mode = 5, idx = 4, hue = 1193, tid = 1072647, ecBtn = 5004, nameJa = "Heartwood", nameEn = "Heartwood", keys = { "heartwood", "ハートウッド" } },
	{ mode = 6, idx = 5, hue = 1194, tid = 1072648, ecBtn = 5005, nameJa = "Bloodwood", nameEn = "Bloodwood", keys = { "bloodwood", "ブラッドウッド" } },
	{ mode = 7, idx = 6, hue = 1151, tid = 1072649, ecBtn = 5006, nameJa = "Frostwood", nameEn = "Frostwood", keys = { "frostwood", "フロストウッド" } },
}
NBC.WOOD_TID_SET = {
	[1072643] = true, [1072644] = true, [1072645] = true, [1072646] = true,
	[1072647] = true, [1072648] = true, [1072649] = true,
}

-- Recipe matching rules (Exact UO GameData.uop RecipeID / GumpTID / CatTID + Bilingual Fallback)
NBC.RECIPE_DEF = {
	belt = {
		craftType = 5, -- Tailoring
		recipeId  = 622,
		catTid    = 1015293,
		catTids   = { [1015293] = true },
		menuType  = "TailoringMenu",
		menuTid   = 1044005,
		itemTids  = { [1030128] = true, [1030203] = true, [1029932] = true },
		itemKeys  = { "leather ninja belt", "ninja belt", "忍者皮帯", "レザーニンジャベルト", "忍者ベルト", "ニンジャベルト" },
		catKeys   = { "leather armor", "革鎧", "レザー", "革防具", "ninja", "忍" },
	},
	shuriken = {
		craftType = 2, -- Blacksmithing
		recipeId  = 56,
		catTid    = 1011081,
		catTids   = { [1011081] = true },
		menuType  = "BlacksmithMenu",
		menuTid   = 1044002,
		itemTids  = { [1030156] = true, [1030220] = true, [1029964] = true },
		itemKeys  = { "shuriken", "手裏剣", "シュリケン" },
		catKeys   = { "bladed", "剣", "刃", "throwing", "投擲", "weapons", "武器", "misc", "その他", "ninja", "忍" },
	},
	fukiya = {
		craftType = 4, -- Carpentry
		recipeId  = 122,
		catTid    = 1044566,
		catTids   = { [1044566] = true },
		menuType  = "CarpentryMenu",
		menuTid   = 1044004,
		itemTids  = { [1030154] = true, [1030229] = true },
		itemKeys  = { "fukiya", "吹き矢", "フキヤ" },
		catKeys   = { "weapons", "武器" },
	},
	fukiya_darts = {
		craftType = 6, -- Bowcraft
		recipeId  = 5,
		catTid    = 1044565,
		catTids   = { [1044565] = true },
		menuType  = "BowcraftMenu",
		menuTid   = 1044006,
		itemTids  = { [1030246] = true },
		itemKeys  = { "fukiya darts", "fukiya dart", "吹き矢針", "吹き矢の矢", "吹き矢矢" },
		catKeys   = { "ammunition", "ammo", "矢", "弾薬" },
	},
	poison = {
		craftType = 1, -- Alchemy
		recipeId  = 63,
		catTid    = 1044535,
		catTids   = { [1044535] = true },
		menuType  = "AlchemyMenu",
		menuTid   = 1044001,
		itemTids  = { [1044551] = true, [1041325] = true, [1044557] = true, [1044566] = true },
		itemKeys  = { "deadly poison", "毒-激", "激毒", "デッドリーポイズン" },
		catKeys   = { "poison", "毒" },
	},
	tool_tinker = {
		craftType = 7, -- Tinkering
		recipeId  = 11,
		catTid    = 1044046,
		catTids   = { [1044046] = true },
		menuType  = "TinkeringMenu",
		menuTid   = 1044007,
		itemTids  = { [1044164] = true, [1027864] = true, [1027865] = true, [1027868] = true },
		itemKeys  = { "tinker's tools", "tinkers tools", "細工道具", "細工ツール" },
		catKeys   = { "tools", "道具", "ツール" },
	},
	tool_tailor = {
		craftType = 7, -- Tinkering
		recipeId  = 14,
		catTid    = 1044046,
		catTids   = { [1044046] = true },
		menuType  = "TinkeringMenu",
		menuTid   = 1044007,
		itemTids  = { [1023997] = true },
		itemKeys  = { "sewing kit", "裁縫道具", "裁縫セット" },
		catKeys   = { "tools", "道具", "ツール" },
	},
	tool_alchemy = {
		craftType = 7, -- Tinkering
		recipeId  = 9,
		catTid    = 1044046,
		catTids   = { [1044046] = true },
		menuType  = "TinkeringMenu",
		menuTid   = 1044007,
		itemTids  = { [1023739] = true },
		itemKeys  = { "mortar and pestle", "乳鉢", "すり鉢" },
		catKeys   = { "tools", "道具", "ツール" },
	},
	tool_smith = {
		craftType = 7, -- Tinkering
		recipeId  = 20,
		catTid    = 1044046,
		catTids   = { [1044046] = true },
		menuType  = "TinkeringMenu",
		menuTid   = 1044007,
		itemTids  = { [1024028] = true, [1024027] = true },
		itemKeys  = { "tongs", "トング" },
		catKeys   = { "tools", "道具", "ツール" },
	},
	tool_carpentry = {
		craftType = 7, -- Tinkering
		recipeId  = 15, -- Saw
		catTid    = 1044046,
		catTids   = { [1044046] = true },
		menuType  = "TinkeringMenu",
		menuTid   = 1044007,
		itemTids  = { [1024148] = true },
		itemKeys  = { "saw", "のこぎり", "ノコギリ", "大工道具" },
		catKeys   = { "tools", "道具", "ツール" },
	},
	tool_bowcraft = {
		craftType = 7, -- Tinkering
		recipeId  = 28, -- Fletcher's Tools
		catTid    = 1044046,
		catTids   = { [1044046] = true },
		menuType  = "TinkeringMenu",
		menuTid   = 1044007,
		itemTids  = { [1044166] = true, [1024130] = true, [1024131] = true },
		itemKeys  = { "fletcher's tools", "fletchers tools", "弓矢作成ツール", "弓矢作成道具" },
		catKeys   = { "tools", "道具", "ツール" },
	},
}

-- Saved Settings (Belt keys NBC_* kept 100% backward compatible; Fukiya keys NBC_Fukiya_* independent)
NBC.Settings = {
	activeTab             = "belt", -- "belt" | "fukiya"
	targetCount           = 1,
	srcBagId              = 0,
	destBagId             = 0,
	optCraftBelt          = true,
	optCraftPoison        = true,
	optCraftShuri         = true,
	optApplyPoison        = true,
	optBatch10Mode        = true,  -- true: 10ch merge -> 1 poison -> reload / false: 2ch poison x5
	optBeltMark           = false, -- true: Maker's Mark ON (銘: 入れる) / false: OFF (銘: なし)
	-- Independent Poison Fukiya settings
	fukiyaTargetCount     = 1,
	fukiyaSrcBagId        = 0,
	fukiyaDestBagId       = 0,
	fukiyaOptBody         = true,
	fukiyaOptPoison       = true,
	fukiyaOptDarts        = true,
	fukiyaOptApplyPoison  = true,
	fukiyaMark            = false, -- true: Maker's Mark ON / false: OFF
	fukiyaWoodMode        = 0,     -- 0: Auto (most abundant wood in src+bp), 1..7: Plain..Frostwood
}

-- Runtime State Machine
NBC.Run = {
	active                = false,
	activeMode            = "belt", -- "belt" | "fukiya"
	state                 = "IDLE",
	stateEnteredAt        = 0,
	waitUntil             = 0,
	beltDone              = 0,
	beltTarget            = 1,
	workBeltId            = 0,
	workShuriId           = 0,
	workFukiyaId          = 0,
	workDartId            = 0,
	workPoisonId          = 0,
	finishedBeltIds       = {},
	finishedFukiyaIds     = {},
	knownBeltSnapshot     = {},
	knownShuriSnapshot    = {},
	knownFukiyaSnapshot   = {},
	knownDartSnapshot     = {},
	knownPoisonSnapshot   = {},
	knownToolSnapshot     = {},
	fukiyaWoodSpec        = nil,
	preLoadFukiyaCh       = 0,
	craftToolKind         = nil,
	craftToolPendingKind  = nil,
	craftToolReturnState  = nil,
	markToggleTries       = 0,
	woodSelectTries       = 0,
	poisonCraftTries      = 0,
	poisonApplyTries      = 0,
	poisonCursorTimeouts  = 0,
	craftTries            = 0,
	lastSkillAt           = 0,
	skillDelaySec         = 10.2,
	stepSubPhase          = 0,
	gumpCatTried          = {},
	gumpPageTried         = 0,
	lastCraftKind         = nil,
	lastChatFailAt        = 0,
	lastChatSuccessAt     = 0,
	lastChatSkillWaitAt   = 0,
	unloadDetectedCode    = nil,
	fukiyaLoadDetectedCode   = nil,
	fukiyaUnloadDetectedCode = nil,
	pendingCtxMode        = nil,
	pendingCtxTargetId    = 0,
	unloadRetries         = 0,
	loadRetries           = 0,
	restockStartedAt      = 0,
	statusText            = "待機中",
	detailText            = "設定を確認して「作成開始」を押してください",
	lastUiRefreshAt       = 0,
	lastInvScanAt         = 0,
	startPlayerX          = nil,
	startPlayerY          = nil,
	runStartedAt          = 0,
	beltStartedAt         = 0,
	totalElapsedSec       = 0,
	lastGumpLogKey        = "",
	lastGumpLogAt         = 0,
	macroIdx              = 0,
	macroArmed            = false,
	macroHoldSlot         = 0,
	macroHoldStartedAt    = 0,
}

NBC.LogLines         = NBC.LogLines or {} -- array of { text = string, level = "info"|"ok"|"warn"|"err" }
NBC.LogScrollOffset  = NBC.LogScrollOffset or 0 -- 0 = pinned to latest (bottom), >0 = scrolled up N lines
NBC.HelpScrollOffset = NBC.HelpScrollOffset or 0 -- 0 = top of help dialog
NBC.HelpBuilt        = false
NBC.TargetPickMode   = nil -- "src_bag" | "dest_bag"
NBC.WindowBuilt      = false
NBC.EventsRegistered = false
NBC.TickRegistered   = false
NBC._OplCache        = NBC._OplCache or {} -- [id] = { ts, nameLow, tids, charges, isDeadly, isBelt, isDeadlyPot }

----------------------------------------------------------------
-- 2. Localization, UTF-8 & Utility Helpers
----------------------------------------------------------------
local function IsEn()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function T(ja, en)
	return IsEn() and (en or ja) or ja
end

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

local function NowSec()
	if Interface and type(Interface.TimeSinceLogin) == "number" then
		return Interface.TimeSinceLogin
	end
	if Artemis and Artemis.Scheduler and type(Artemis.Scheduler.TotalTime) == "number" then
		return Artemis.Scheduler.TotalTime
	end
	return 0
end

local function FormatDuration(sec)
	local s = math.max(0, math.floor((tonumber(sec) or 0) + 0.5))
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local r = s % 60
	if h > 0 then
		return string.format("%d:%02d:%02d", h, m, r)
	end
	return string.format("%02d:%02d", m, r)
end

local function NotifyChat(msg, isOverhead)
	local text = "[NinjaBelt] " .. tostring(msg or "")
	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, W(text), SystemData.ChatLogFilters.SYSTEM)
	end
	if isOverhead and WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, W(tostring(msg or "")), 1152, true)
	end
end

local RenderLogPanel

local function AddLog(level, msg, alsoChat)
	local now = NowSec()
	local prefix = ""
	if NBC.Run.active and (tonumber(NBC.Run.runStartedAt) or 0) > 0 then
		prefix = string.format("[+%4.1fs] ", math.max(0, now - NBC.Run.runStartedAt))
	else
		prefix = "[LOG] "
	end
	local line = prefix .. tostring(msg or "")
	NBC.LogLines[#NBC.LogLines + 1] = {
		text  = line,
		level = level or "info",
	}
	local maxLines = NBC.LOG_MAX_LINES or 200
	local trimmed = false
	while #NBC.LogLines > maxLines do
		table.remove(NBC.LogLines, 1)
		trimmed = true
	end
	-- Keep viewport anchored when user is scrolled up reading older history
	local rows = NBC.LOG_VIEW_ROWS or 9
	local maxOff = math.max(0, #NBC.LogLines - rows)
	if (tonumber(NBC.LogScrollOffset) or 0) > 0 then
		if not trimmed then
			NBC.LogScrollOffset = math.min(maxOff, NBC.LogScrollOffset + 1)
		else
			NBC.LogScrollOffset = math.min(maxOff, NBC.LogScrollOffset)
		end
	end
	if alsoChat then
		NotifyChat(msg, level == "err" or level == "ok")
	end
	if RenderLogPanel then
		pcall(RenderLogPanel)
	end
end

function NBC.ScrollLogBy(deltaLines)
	local rows = NBC.LOG_VIEW_ROWS or 9
	local maxOff = math.max(0, #NBC.LogLines - rows)
	local cur = tonumber(NBC.LogScrollOffset) or 0
	NBC.LogScrollOffset = math.max(0, math.min(maxOff, cur + (tonumber(deltaLines) or 0)))
	if RenderLogPanel then
		pcall(RenderLogPanel)
	end
end

function NBC.ScrollLogToBottom()
	NBC.LogScrollOffset = 0
	if RenderLogPanel then
		pcall(RenderLogPanel)
	end
end

function NBC.ClearLogs()
	NBC.LogLines = {}
	NBC.LogScrollOffset = 0
	if RenderLogPanel then
		pcall(RenderLogPanel)
	end
end

local function GetBackpackId()
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
		local slot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
		if slot and (tonumber(slot.objectId) or 0) > 0 then
			return tonumber(slot.objectId)
		end
	end
	return 0
end

local function GetEquippedWaistId()
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_WAIST then
		local slot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_WAIST]
		if slot and (tonumber(slot.objectId) or 0) > 0 then
			return tonumber(slot.objectId)
		end
	end
	return 0
end

local function IsContainerOpen(contId)
	local id = tonumber(contId) or 0
	if id <= 0 then return false end
	if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id] ~= nil then
		return true
	end
	local hasWin = (DoesWindowNameExist and DoesWindowNameExist("ContainerWindow_" .. tostring(id))) == true
		or (ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id] ~= nil)
	if hasWin and RegisterWindowData and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow.Type then
		pcall(RegisterWindowData, WindowData.ContainerWindow.Type, id)
		NBC._RegisteredContainers = NBC._RegisteredContainers or {}
		NBC._RegisteredContainers[id] = true
		if WindowData.ContainerWindow[id] ~= nil then
			return true
		end
	end
	return hasWin
end

function NBC.ReleaseRegisteredContainers()
	if not NBC._RegisteredContainers or not UnregisterWindowData or not WindowData or not WindowData.ContainerWindow then
		return
	end
	local bpId = GetBackpackId()
	for cid, _ in pairs(NBC._RegisteredContainers) do
		NBC._RegisteredContainers[cid] = nil
		local keepOpen = (cid == bpId)
			or (ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[cid] ~= nil)
			or (DoesWindowNameExist and DoesWindowNameExist("ContainerWindow_" .. tostring(cid)) == true)
		if not keepOpen then
			pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, cid)
		end
	end
end

local function IsContainerLoaded(contId)
	local id = tonumber(contId) or 0
	if id <= 0 or not WindowData or not WindowData.ContainerWindow then
		return false
	end
	local cData = WindowData.ContainerWindow[id]
	if type(cData) ~= "table" or type(cData.ContainedItems) ~= "table" then
		return false
	end
	return #cData.ContainedItems > 0
end

local function GetEffectiveMode(explicitMode)
	if explicitMode == "belt" or explicitMode == "fukiya" then
		return explicitMode
	end
	if NBC.Run.active and (NBC.Run.activeMode == "belt" or NBC.Run.activeMode == "fukiya") then
		return NBC.Run.activeMode
	end
	return (NBC.Settings.activeTab == "fukiya") and "fukiya" or "belt"
end

local function GetSavedSrcBagId(mode)
	local m = GetEffectiveMode(mode)
	if m == "fukiya" then
		return tonumber(NBC.Settings.fukiyaSrcBagId) or 0
	end
	return tonumber(NBC.Settings.srcBagId) or 0
end

local function GetSavedDestBagId(mode)
	local m = GetEffectiveMode(mode)
	if m == "fukiya" then
		return tonumber(NBC.Settings.fukiyaDestBagId) or 0
	end
	return tonumber(NBC.Settings.destBagId) or 0
end

local function AutoDetectSourceBagId(mode)
	local saved = GetSavedSrcBagId(mode)
	if saved > 0 then
		return saved
	end
	local bpId = GetBackpackId()
	local waistId = GetEquippedWaistId()
	local destId = GetSavedDestBagId(mode)
	if WindowData and WindowData.ContainerWindow then
		for cid, cData in pairs(WindowData.ContainerWindow) do
			local numId = tonumber(cid) or 0
			if numId > 0 and numId ~= bpId and numId ~= waistId and numId ~= destId
				and type(cData) == "table" and type(cData.ContainedItems) == "table" then
				return numId
			end
		end
	end
	return 0
end

----------------------------------------------------------------
-- 3. Settings Persistence (Artemis.DataStore)
----------------------------------------------------------------
function NBC.LoadSettings()
	local DS = Artemis and Artemis.DataStore
	if not DS then return end
	if DS.LoadString then
		local tab = DS.LoadString("NBC_ActiveTab", "belt")
		NBC.Settings.activeTab = (tab == "fukiya") and "fukiya" or "belt"
	end
	if DS.LoadNumber then
		local cnt = tonumber(DS.LoadNumber("NBC_TargetCount", 1)) or 1
		if cnt < 1 then cnt = 1 elseif cnt > 99 then cnt = 99 end
		NBC.Settings.targetCount = math.floor(cnt)
		NBC.Settings.srcBagId    = tonumber(DS.LoadNumber("NBC_SrcBagId", 0)) or 0
		NBC.Settings.destBagId   = tonumber(DS.LoadNumber("NBC_DestBagId", 0)) or 0

		local fCnt = tonumber(DS.LoadNumber("NBC_Fukiya_TargetCount", 1)) or 1
		if fCnt < 1 then fCnt = 1 elseif fCnt > 99 then fCnt = 99 end
		NBC.Settings.fukiyaTargetCount = math.floor(fCnt)
		NBC.Settings.fukiyaSrcBagId    = tonumber(DS.LoadNumber("NBC_Fukiya_SrcBagId", 0)) or 0
		NBC.Settings.fukiyaDestBagId   = tonumber(DS.LoadNumber("NBC_Fukiya_DestBagId", 0)) or 0

		local wMode = math.floor(tonumber(DS.LoadNumber("NBC_Fukiya_WoodMode", 0)) or 0)
		if wMode < 0 or wMode > #NBC.WOOD_TYPES then wMode = 0 end
		NBC.Settings.fukiyaWoodMode = wMode
	end
	if DS.LoadBoolean then
		NBC.Settings.optCraftBelt   = (DS.LoadBoolean("NBC_OptBelt", true) ~= false)
		NBC.Settings.optCraftPoison = (DS.LoadBoolean("NBC_OptPoison", true) ~= false)
		NBC.Settings.optCraftShuri  = (DS.LoadBoolean("NBC_OptShuri", true) ~= false)
		NBC.Settings.optApplyPoison = (DS.LoadBoolean("NBC_OptApplyPoison", true) ~= false)
		NBC.Settings.optBatch10Mode = (DS.LoadBoolean("NBC_OptBatch10", true) ~= false)
		NBC.Settings.optBeltMark    = (DS.LoadBoolean("NBC_BeltMark", false) == true)

		NBC.Settings.fukiyaOptBody        = (DS.LoadBoolean("NBC_Fukiya_OptBody", true) ~= false)
		NBC.Settings.fukiyaOptPoison      = (DS.LoadBoolean("NBC_Fukiya_OptPoison", true) ~= false)
		NBC.Settings.fukiyaOptDarts       = (DS.LoadBoolean("NBC_Fukiya_OptDarts", true) ~= false)
		NBC.Settings.fukiyaOptApplyPoison = (DS.LoadBoolean("NBC_Fukiya_OptApplyPoison", true) ~= false)
		NBC.Settings.fukiyaMark           = (DS.LoadBoolean("NBC_Fukiya_Mark", false) == true)
	end
end

function NBC.SaveSettings()
	local DS = Artemis and Artemis.DataStore
	if not DS then return end
	if DS.SaveString then
		DS.SaveString("NBC_ActiveTab", (NBC.Settings.activeTab == "fukiya") and "fukiya" or "belt")
	end
	if DS.SaveNumber then
		DS.SaveNumber("NBC_TargetCount", tonumber(NBC.Settings.targetCount) or 1)
		DS.SaveNumber("NBC_SrcBagId",    tonumber(NBC.Settings.srcBagId) or 0)
		DS.SaveNumber("NBC_DestBagId",   tonumber(NBC.Settings.destBagId) or 0)

		DS.SaveNumber("NBC_Fukiya_TargetCount", tonumber(NBC.Settings.fukiyaTargetCount) or 1)
		DS.SaveNumber("NBC_Fukiya_SrcBagId",    tonumber(NBC.Settings.fukiyaSrcBagId) or 0)
		DS.SaveNumber("NBC_Fukiya_DestBagId",   tonumber(NBC.Settings.fukiyaDestBagId) or 0)
		DS.SaveNumber("NBC_Fukiya_WoodMode",    tonumber(NBC.Settings.fukiyaWoodMode) or 0)
	end
	if DS.SaveBoolean then
		DS.SaveBoolean("NBC_OptBelt",        NBC.Settings.optCraftBelt == true)
		DS.SaveBoolean("NBC_OptPoison",      NBC.Settings.optCraftPoison == true)
		DS.SaveBoolean("NBC_OptShuri",       NBC.Settings.optCraftShuri == true)
		DS.SaveBoolean("NBC_OptApplyPoison", NBC.Settings.optApplyPoison == true)
		DS.SaveBoolean("NBC_OptBatch10",     NBC.Settings.optBatch10Mode == true)
		DS.SaveBoolean("NBC_BeltMark",       NBC.Settings.optBeltMark == true)

		DS.SaveBoolean("NBC_Fukiya_OptBody",        NBC.Settings.fukiyaOptBody == true)
		DS.SaveBoolean("NBC_Fukiya_OptPoison",      NBC.Settings.fukiyaOptPoison == true)
		DS.SaveBoolean("NBC_Fukiya_OptDarts",       NBC.Settings.fukiyaOptDarts == true)
		DS.SaveBoolean("NBC_Fukiya_OptApplyPoison", NBC.Settings.fukiyaOptApplyPoison == true)
		DS.SaveBoolean("NBC_Fukiya_Mark",           NBC.Settings.fukiyaMark == true)
	end
end

----------------------------------------------------------------
-- 4. Safe Item & OPL Inspection Engine (Cached & Leak-Free)
----------------------------------------------------------------
local function SafeGetObjectInfo(objId)
	local id = tonumber(objId) or 0
	if id <= 0 or not WindowData or not WindowData.ObjectInfo then
		return nil
	end
	local info = WindowData.ObjectInfo[id]
	if info then
		return {
			id       = id,
			type     = tonumber(info.objectType) or 0,
			hue      = tonumber(info.hueId) or 0,
			quantity = tonumber(info.quantity) or 1,
			name     = info.name and S(info.name) or "",
		}
	end
	if RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, id)
	end
	info = WindowData.ObjectInfo[id]
	local res = nil
	if info then
		res = {
			id       = id,
			type     = tonumber(info.objectType) or 0,
			hue      = tonumber(info.hueId) or 0,
			quantity = tonumber(info.quantity) or 1,
			name     = info.name and S(info.name) or "",
		}
	end
	if Actions and Actions.SafeUnregisterObjectInfo then
		pcall(Actions.SafeUnregisterObjectInfo, id)
	elseif UnregisterWindowData then
		pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, id)
	end
	return res
end

local function InvalidateOplCache(objId)
	local cachedProps = ItemProperties and ItemProperties.CachedObjectProps
	if objId then
		NBC._OplCache[objId] = nil
		if cachedProps then
			cachedProps[objId] = nil
		end
	else
		NBC._OplCache = {}
		if cachedProps and NBC.Run then
			if (tonumber(NBC.Run.workBeltId) or 0) > 0 then cachedProps[NBC.Run.workBeltId] = nil end
			if (tonumber(NBC.Run.workShuriId) or 0) > 0 then cachedProps[NBC.Run.workShuriId] = nil end
			if (tonumber(NBC.Run.workFukiyaId) or 0) > 0 then cachedProps[NBC.Run.workFukiyaId] = nil end
			if (tonumber(NBC.Run.workDartId) or 0) > 0 then cachedProps[NBC.Run.workDartId] = nil end
			if (tonumber(NBC.Run.workPoisonId) or 0) > 0 then cachedProps[NBC.Run.workPoisonId] = nil end
		end
	end
end

local function IsDeadlyText(str, isGreenPotion)
	if type(str) ~= "string" or str == "" then return false end
	local low = string.lower(str)
	if string.find(low, "deadly", 1, true) then
		return true
	end
	local noSp = string.gsub(str, "%s+", "")
	if string.find(noSp, "激毒", 1, true)
		or string.find(noSp, "猛毒", 1, true)
		or string.find(noSp, "致死", 1, true)
		or string.find(noSp, "デッドリー", 1, true) then
		return true
	end
	if string.find(noSp, "毒", 1, true) and string.find(noSp, "激", 1, true) then
		return true
	end
	if isGreenPotion then
		if (string.find(noSp, "激", 1, true) or string.find(noSp, "猛", 1, true))
			and not string.find(noSp, "弱", 1, true)
			and not string.find(noSp, "強", 1, true)
			and not string.find(noSp, "寄生", 1, true)
			and not string.find(noSp, "夜光", 1, true) then
			return true
		end
	end
	return false
end

local function InspectItemOpl(objId, forceRefresh)
	local id = tonumber(objId) or 0
	if id <= 0 then return nil end
	local now = NowSec()
	if forceRefresh then
		NBC._OplCache[id] = nil
		if ItemProperties and ItemProperties.CachedObjectProps then
			ItemProperties.CachedObjectProps[id] = nil
		end
	else
		local cached = NBC._OplCache[id]
		if cached and (now - cached.ts) < 0.45 then
			return cached
		end
	end

	local out = {
		ts          = now,
		charges     = 0,
		hasCharges  = false,
		isDeadly    = false,
		isBelt      = false,
		isFukiya    = false,
		isDeadlyPot = false,
		textLow     = "",
		tidSet      = {},
	}

	local props = nil
	if ItemProperties and ItemProperties.GetObjectPropertiesArray then
		local ok, p = pcall(ItemProperties.GetObjectPropertiesArray, id, "NBC_Inspect")
		if ok and type(p) == "table" then
			props = p
		end
	end

	if props then
		local tids = props.PropertiesTids
		local params = nil
		if ItemProperties.BuildParamsArray then
			local okP, pa = pcall(ItemProperties.BuildParamsArray, props)
			if okP and type(pa) == "table" then
				params = pa
			end
		end
		if type(tids) == "table" then
			for i = 1, #tids do
				local tid = tonumber(tids[i]) or 0
				if tid > 0 then
					out.tidSet[tid] = true
					if NBC.TID_BELT_SET[tid] or (ItemPropertiesInfo and ItemPropertiesInfo.NinjaBeltTid and ItemPropertiesInfo.NinjaBeltTid[tid]) then
						out.isBelt = true
					end
					if NBC.TID_FUKIYA_SET[tid] then
						out.isFukiya = true
					end
					if tid == NBC.TID_DEADLY_POISON_CHARGES or tid == 1072852 or tid == 1041325 or tid == 1041328 or tid == 1041335 or tid == 1044551 then
						out.isDeadly = true
						if tid == 1041325 or tid == 1041328 or tid == 1041335 or tid == 1044551 then
							out.isDeadlyPot = true
						end
						if tid == NBC.TID_DEADLY_POISON_CHARGES and params and params[tid] then
							local v = tonumber(tostring(params[tid][1] or ""))
							if v then
								out.charges = v
								out.hasCharges = true
							end
						end
					end
					if ItemPropertiesInfo and ItemPropertiesInfo.ChargesTid and ItemPropertiesInfo.ChargesTid[tid] then
						local tok = ItemPropertiesInfo.ChargesTid[tid]
						if params and params[tid] and params[tid][tok] then
							local v = tonumber(tostring(params[tid][tok]))
							if v then
								out.charges = v
								out.hasCharges = true
							end
						end
					end
				end
			end
		end

		local pList = props.PropertiesList
		if type(pList) == "table" then
			local chunks = {}
			for i = 1, #pList do
				if pList[i] then
					local line = S(pList[i])
					local low  = string.lower(line)
					local noSp = string.gsub(line, "%s+", "")
					chunks[#chunks + 1] = low
					if string.find(low, "ninja belt", 1, true)
						or string.find(line, "忍者皮帯", 1, true)
						or string.find(line, "忍者ベルト", 1, true)
						or string.find(line, "ニンジャベルト", 1, true) then
						out.isBelt = true
					end
					if (string.find(low, "fukiya", 1, true) and not string.find(low, "dart", 1, true))
						or (string.find(line, "吹き矢", 1, true) and not string.find(line, "の矢", 1, true)) then
						out.isFukiya = true
					end
					if IsDeadlyText(line, false) then
						out.isDeadly = true
						out.isDeadlyPot = true
					end
					if not out.hasCharges then
						if string.find(low, "uses remaining", 1, true)
							or string.find(low, "charges", 1, true)
							or string.find(line, "残り使用回数", 1, true)
							or string.find(line, "使用回数", 1, true)
							or string.find(line, "チャージ", 1, true) then
							local num = string.match(line, "(%d+)")
							if num then
								out.charges = tonumber(num) or 0
								out.hasCharges = true
							end
						end
					end
				end
			end
			out.textLow = table.concat(chunks, "\n")
		end
	end

	-- BUG-578 (ML-16): Bound _OplCache to 256 entries
	if NBC._OplCache[id] == nil then
		NBC._OplCacheCount = (NBC._OplCacheCount or 0) + 1
		if NBC._OplCacheCount > 256 then
			NBC._OplCache = {}
			NBC._OplCacheCount = 1
		end
	end
	NBC._OplCache[id] = out
	return out
end

local function ScanContainer(contId)
	local list = {}
	local id = tonumber(contId) or 0
	if id <= 0 or not WindowData or not WindowData.ContainerWindow or not WindowData.ContainerWindow[id] then
		return list
	end
	local cData = WindowData.ContainerWindow[id]
	local items = cData.ContainedItems
	if type(items) ~= "table" then
		return list
	end
	local n = tonumber(cData.numItems) or #items
	for i = 1, n do
		local entry = items[i]
		if entry and (tonumber(entry.objectId) or 0) > 0 then
			local inf = SafeGetObjectInfo(entry.objectId)
			if inf then
				list[#list + 1] = inf
			end
		end
	end
	return list
end

local function IsDeadlyPoisonPotionItem(it, forceOpl)
	if not it or it.type ~= NBC.TYPE_POISON_POT then return false end
	if it.name and it.name ~= "" and IsDeadlyText(it.name, true) then
		return true
	end
	local opl = InspectItemOpl(it.id, forceOpl)
	if opl and (opl.isDeadlyPot or opl.isDeadly or IsDeadlyText(opl.textLow, true)) then
		return true
	end
	return false
end

local function CountContainerMaterials(contId)
	local counts = {
		leather       = 0,
		iron          = 0,
		ironColored   = 0,
		bottles       = 0,
		nightshade    = 0,
		deadlyPot     = 0,
		emptyBelts    = 0,
		shuriRaw      = 0,
		shuriDeadly   = 0,
		woodTotal     = 0,
		woodByHue     = {},
		emptyFukiya   = 0,
		dartsRaw      = 0,
		dartsDeadly   = 0,
		toolTailor    = 0,
		toolSmith     = 0,
		toolAlchemy   = 0,
		toolTinker    = 0,
		toolCarpentry = 0,
		toolBowcraft  = 0,
	}
	local items = ScanContainer(contId)
	for i = 1, #items do
		local it = items[i]
		local ot = it.type
		local q  = it.quantity
		if NBC.TYPE_LEATHER_SET[ot] then
			counts.leather = counts.leather + q
		elseif ot == NBC.TYPE_IRON_INGOT then
			if it.hue == 0 then
				counts.iron = counts.iron + q
			else
				counts.ironColored = counts.ironColored + q
			end
		elseif NBC.TYPE_WOOD_SET[ot] then
			counts.woodTotal = counts.woodTotal + q
			counts.woodByHue[it.hue] = (counts.woodByHue[it.hue] or 0) + q
		elseif ot == NBC.TYPE_EMPTY_BOTTLE then
			counts.bottles = counts.bottles + q
		elseif ot == NBC.TYPE_NIGHTSHADE then
			counts.nightshade = counts.nightshade + q
		elseif NBC.TOOL_TAILOR_SET[ot] then
			counts.toolTailor = counts.toolTailor + 1
		elseif NBC.TOOL_SMITH_SET[ot] then
			counts.toolSmith = counts.toolSmith + 1
		elseif NBC.TOOL_ALCHEMY_SET[ot] then
			counts.toolAlchemy = counts.toolAlchemy + 1
		elseif NBC.TOOL_TINKER_SET[ot] then
			counts.toolTinker = counts.toolTinker + 1
		elseif NBC.TOOL_CARPENTRY_SET[ot] then
			counts.toolCarpentry = counts.toolCarpentry + 1
		elseif NBC.TOOL_BOWCRAFT_SET[ot] then
			counts.toolBowcraft = counts.toolBowcraft + 1
		elseif ot == NBC.TYPE_POISON_POT then
			if IsDeadlyPoisonPotionItem(it, false) then
				counts.deadlyPot = counts.deadlyPot + q
			end
		elseif ot == NBC.TYPE_BELT then
			local opl = InspectItemOpl(it.id, false)
			if opl and opl.charges == 0 and not NBC.Run.finishedBeltIds[it.id] then
				counts.emptyBelts = counts.emptyBelts + 1
			end
		elseif ot == NBC.TYPE_SHURIKEN then
			local opl = InspectItemOpl(it.id, false)
			if opl and opl.isDeadly then
				counts.shuriDeadly = counts.shuriDeadly + 1
			else
				counts.shuriRaw = counts.shuriRaw + 1
			end
		elseif NBC.TYPE_FUKIYA_SET[ot] then
			local opl = InspectItemOpl(it.id, false)
			if opl and opl.charges == 0 and not NBC.Run.finishedFukiyaIds[it.id] then
				counts.emptyFukiya = counts.emptyFukiya + 1
			end
		elseif ot == NBC.TYPE_FUKIYA_DARTS then
			local opl = InspectItemOpl(it.id, false)
			if opl and opl.isDeadly then
				counts.dartsDeadly = counts.dartsDeadly + 1
			else
				counts.dartsRaw = counts.dartsRaw + 1
			end
		end
	end
	return counts
end

local function EmptyMaterialCounts()
	return {
		leather = 0, iron = 0, ironColored = 0, bottles = 0, nightshade = 0,
		deadlyPot = 0, emptyBelts = 0, shuriRaw = 0, shuriDeadly = 0,
		woodTotal = 0, woodByHue = {}, emptyFukiya = 0, dartsRaw = 0, dartsDeadly = 0,
		toolTailor = 0, toolSmith = 0, toolAlchemy = 0, toolTinker = 0,
		toolCarpentry = 0, toolBowcraft = 0,
	}
end

local function ResolveFukiyaWoodSpec(bpC, srcC)
	local mode = math.floor(tonumber(NBC.Settings.fukiyaWoodMode) or 0)
	if mode >= 1 and mode <= #NBC.WOOD_TYPES then
		local spec = NBC.WOOD_TYPES[mode]
		local qty = ((bpC and bpC.woodByHue and bpC.woodByHue[spec.hue]) or 0)
			+ ((srcC and srcC.woodByHue and srcC.woodByHue[spec.hue]) or 0)
		return spec, qty
	end
	-- Auto mode: pick most abundant wood type across backpack + source container
	local bestSpec = NBC.WOOD_TYPES[1]
	local bestQty  = -1
	for i = 1, #NBC.WOOD_TYPES do
		local w = NBC.WOOD_TYPES[i]
		local qty = ((bpC and bpC.woodByHue and bpC.woodByHue[w.hue]) or 0)
			+ ((srcC and srcC.woodByHue and srcC.woodByHue[w.hue]) or 0)
		if qty > bestQty then
			bestQty  = qty
			bestSpec = w
		end
	end
	return bestSpec, math.max(0, bestQty)
end

local function FindItemInContainer(contId, predicateFn)
	local items = ScanContainer(contId)
	for i = 1, #items do
		if predicateFn(items[i]) then
			return items[i]
		end
	end
	return nil
end

local function FindToolInBackpack(toolSet)
	local bpId = GetBackpackId()
	return FindItemInContainer(bpId, function(it)
		return toolSet[it.type] == true
	end)
end

local function FindDeadlyPotionInContainer(contId, forceOpl)
	local items = ScanContainer(contId)
	for i = 1, #items do
		local it = items[i]
		if IsDeadlyPoisonPotionItem(it, forceOpl) then
			return it
		end
	end
	return nil
end

local function FindShurikenInContainer(contId, wantDeadly, minCharges, excludeSet, forceOpl)
	local items = ScanContainer(contId)
	local best = nil
	local bestCharges = -1
	for i = 1, #items do
		local it = items[i]
		if it.type == NBC.TYPE_SHURIKEN and (not excludeSet or not excludeSet[it.id]) then
			local opl = InspectItemOpl(it.id, forceOpl)
			local isD = (opl and opl.isDeadly == true) or false
			local ch  = (opl and tonumber(opl.charges)) or 2
			if (wantDeadly == nil or isD == wantDeadly) and ch >= (minCharges or 1) then
				if ch > bestCharges then
					bestCharges = ch
					best = { item = it, opl = opl, charges = ch, isDeadly = isD }
				end
			end
		end
	end
	return best
end

local function FindEmptyBeltInContainer(contId, excludeSet, forceOpl)
	local eqWaist = GetEquippedWaistId()
	local items = ScanContainer(contId)
	for i = 1, #items do
		local it = items[i]
		if it.id ~= eqWaist and not NBC.Run.finishedBeltIds[it.id] and (not excludeSet or not excludeSet[it.id]) then
			local maybeBelt = (it.type == NBC.TYPE_BELT)
			if not maybeBelt and it.name ~= "" then
				local low = string.lower(it.name)
				if string.find(low, "ninja belt", 1, true)
					or string.find(it.name, "忍者皮帯", 1, true)
					or string.find(it.name, "忍者ベルト", 1, true) then
					maybeBelt = true
				end
			end
			if maybeBelt then
				local opl = InspectItemOpl(it.id, forceOpl)
				if opl and (opl.isBelt or it.type == NBC.TYPE_BELT) and (tonumber(opl.charges) or 0) == 0 then
					return it
				end
			end
		end
	end
	return nil
end

local function FindEmptyFukiyaInContainer(contId, excludeSet, forceOpl)
	local items = ScanContainer(contId)
	for i = 1, #items do
		local it = items[i]
		if not NBC.Run.finishedFukiyaIds[it.id] and (not excludeSet or not excludeSet[it.id]) then
			local maybeFukiya = (NBC.TYPE_FUKIYA_SET[it.type] == true)
			if not maybeFukiya and it.name ~= "" then
				local low = string.lower(it.name)
				if (string.find(low, "fukiya", 1, true) and not string.find(low, "dart", 1, true))
					or (string.find(it.name, "吹き矢", 1, true) and not string.find(it.name, "の矢", 1, true)) then
					maybeFukiya = true
				end
			end
			if maybeFukiya then
				local opl = InspectItemOpl(it.id, forceOpl)
				if opl and (opl.isFukiya or NBC.TYPE_FUKIYA_SET[it.type]) and (tonumber(opl.charges) or 0) == 0 then
					return it
				end
			end
		end
	end
	return nil
end

local function FindDartsInContainer(contId, wantDeadly, minCharges, maxCharges, excludeSet, forceOpl)
	local items = ScanContainer(contId)
	local best = nil
	local bestScore = -1
	for i = 1, #items do
		local it = items[i]
		if it.type == NBC.TYPE_FUKIYA_DARTS and (not excludeSet or not excludeSet[it.id]) then
			local opl = InspectItemOpl(it.id, forceOpl)
			local isD = (opl and opl.isDeadly == true) or false
			local ch  = (opl and opl.hasCharges and tonumber(opl.charges)) or tonumber(it.quantity) or 1
			if (wantDeadly == nil or isD == wantDeadly)
				and ch >= (minCharges or 1)
				and (not maxCharges or ch <= maxCharges) then
				-- Prefer exact 10ch stacks first, otherwise larger stacks
				local score = (ch == 10) and 1000000 or ch
				if score > bestScore then
					bestScore = score
					best = { item = it, opl = opl, charges = ch, isDeadly = isD }
				end
			end
		end
	end
	return best
end

local function SnapshotIdsOfType(contId, typeMatchFn)
	local map = {}
	local items = ScanContainer(contId)
	for i = 1, #items do
		if typeMatchFn(items[i]) then
			map[items[i].id] = true
		end
	end
	return map
end

----------------------------------------------------------------
-- 5. Dynamic Craft Gump Parser & Recipe Button Clicker
----------------------------------------------------------------
local function GetRelativePos(winName, rootWin)
	if not winName or not DoesWindowNameExist(winName) then
		return nil, nil
	end
	if WindowGetScreenPosition and rootWin and DoesWindowNameExist(rootWin) then
		local ok1, sx, sy = pcall(WindowGetScreenPosition, winName)
		local ok2, rx, ry = pcall(WindowGetScreenPosition, rootWin)
		if ok1 and ok2 and sx and sy and rx and ry then
			local scale = 1.0
			if WindowGetScale then
				local okS, sc = pcall(WindowGetScale, rootWin)
				if okS and tonumber(sc) and tonumber(sc) > 0.05 then
					scale = tonumber(sc)
				end
			end
			return (sx - rx) / scale, (sy - ry) / scale
		end
	end
	local x, y = 0, 0
	local cur = winName
	local guard = 0
	while cur and cur ~= "" and cur ~= rootWin and cur ~= "Root" and guard < 8 do
		guard = guard + 1
		if WindowGetOffsetFromParent then
			local ox, oy = WindowGetOffsetFromParent(cur)
			x = x + (tonumber(ox) or 0)
			y = y + (tonumber(oy) or 0)
		end
		cur = WindowGetParent and WindowGetParent(cur) or nil
	end
	return x, y
end

local function CleanGumpText(str)
	if type(str) ~= "string" or str == "" then return "" end
	local s = string.gsub(str, "<[^>]+>", "")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local TidTextCache = {}
local function GetLocalizedTidLower(tid)
	local id = tonumber(tid) or 0
	if id <= 0 then return "", "" end
	local cached = TidTextCache[id]
	if cached then return cached[1], cached[2] end
	local cleanLow, normLow = "", ""
	if GetStringFromTid then
		local ok, wTxt = pcall(GetStringFromTid, id)
		if ok and wTxt and wTxt ~= L"" then
			local cl = CleanGumpText(S(wTxt))
			cleanLow = string.lower(cl)
			normLow  = string.gsub(cleanLow, "%s+", "")
		end
	end
	TidTextCache[id] = { cleanLow, normLow }
	return cleanLow, normLow
end

local function ResolveGumpRootWin(data)
	if type(data) ~= "table" then return nil end
	if data.windowName and data.windowName ~= "" and DoesWindowNameExist(data.windowName) then
		if WindowGetShowing and WindowGetShowing(data.windowName) == false then
			return nil
		end
		return data.windowName
	end
	local childWin = (data.Labels and data.Labels[1] and data.Labels[1].windowName)
		or (data.Buttons and data.Buttons[1])
		or (data.Images and data.Images[1] and data.Images[1].windowName)
	if childWin and childWin ~= "" and DoesWindowNameExist(childWin) then
		local top = (WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(childWin)) or childWin
		if top and DoesWindowNameExist(top) then
			if WindowGetShowing and WindowGetShowing(top) == false then
				return nil
			end
			data.windowName = top
			return top
		end
	end
	return nil
end

local function BuildSyntheticGumpDataFromGenericGump(rootWin)
	if not rootWin or rootWin == "" or not DoesWindowNameExist(rootWin) or not GenericGump then
		return nil
	end
	local rawLbls = GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[rootWin]
	local rawBtns = GenericGump.ButtonsByWindow and GenericGump.ButtonsByWindow[rootWin]
	local lbls = {}
	if type(rawLbls) == "table" then
		for i = 1, #rawLbls do
			local it = rawLbls[i]
			if type(it) == "table" and it.windowName and DoesWindowNameExist(it.windowName) then
				lbls[#lbls + 1] = { windowName = it.windowName, tid = tonumber(it.tid) or 0 }
			end
		end
	end
	local btns = {}
	if type(rawBtns) == "table" then
		for i = 1, #rawBtns do
			local bn = rawBtns[i]
			if type(bn) == "string" and DoesWindowNameExist(bn) then
				btns[#btns + 1] = bn
			end
		end
	end
	if #btns == 0 and #lbls == 0 then
		return nil
	end
	return {
		windowName  = rootWin,
		Labels      = lbls,
		Buttons     = btns,
		isSynthetic = true,
	}
end

local function IsWrongCraftMenu(gumpID, data, expectedMenuType, expectedMenuTid)
	if not expectedMenuTid then return false end
	local otherTids = {}
	for _, tid in ipairs({
		NBC.TID_ALCHEMY_MENU, NBC.TID_BLACKSMITH_MENU, NBC.TID_CARPENTRY_MENU,
		NBC.TID_TAILORING_MENU, NBC.TID_BOWCRAFT_MENU, NBC.TID_TINKERING_MENU,
	}) do
		if tid ~= expectedMenuTid then
			otherTids[tid] = true
		end
	end
	local pName = GumpsParsing and GumpsParsing.ParsedGumps and GumpsParsing.ParsedGumps[gumpID]
	if pName and expectedMenuType and pName ~= expectedMenuType then
		if pName == "TailoringMenu" or pName == "BlacksmithMenu" or pName == "AlchemyMenu"
			or pName == "TinkeringMenu" or pName == "CarpentryMenu" or pName == "BowcraftMenu" then
			return true
		end
	end
	if type(data.Labels) == "table" then
		for _, lData in pairs(data.Labels) do
			if type(lData) == "table" and otherTids[tonumber(lData.tid) or 0] then
				return true
			end
		end
	end
	return false
end

local function FindActiveCraftGump(expectedMenuType, expectedMenuTid)
	-- Source 1: GumpData.Gumps (all visible open gumps)
	if GumpData and type(GumpData.Gumps) == "table" then
		-- Pass 1a: exact match by parsed menuType or any label TID == expectedMenuTid
		for gumpID, data in pairs(GumpData.Gumps) do
			local rootWin = ResolveGumpRootWin(data)
			if rootWin then
				local parsedName = GumpsParsing and GumpsParsing.ParsedGumps and GumpsParsing.ParsedGumps[gumpID]
				if parsedName == expectedMenuType then
					return gumpID, data
				end
				if expectedMenuTid and type(data.Labels) == "table" then
					for _, lData in pairs(data.Labels) do
						if type(lData) == "table" and tonumber(lData.tid) == expectedMenuTid then
							return gumpID, data
						end
					end
				end
			end
		end
		-- Pass 1b: any visible 460 / 685 craft gump (skipping wrong craft skill menus)
		for _, gId in ipairs({ 460, 685 }) do
			local data = GumpData.Gumps[gId]
			local rootWin = ResolveGumpRootWin(data)
			if rootWin then
				if IsWrongCraftMenu(gId, data, expectedMenuType, expectedMenuTid) then
					local cid = WindowGetId and tonumber((WindowGetId(rootWin))) or 0
					if cid ~= 0 and GenericGumpOnRClicked then
						pcall(GenericGumpOnRClicked, cid)
					end
					if GumpsParsing and GumpsParsing.DestroyGump then
						pcall(GumpsParsing.DestroyGump, gId)
					end
					return nil, nil
				end
				return gId, data
			end
		end
		-- Pass 1c: any visible open gump with >= 6 buttons (excluding wrong craft skill)
		for gumpID, data in pairs(GumpData.Gumps) do
			local rootWin = ResolveGumpRootWin(data)
			if rootWin and type(data.Buttons) == "table" and not IsWrongCraftMenu(gumpID, data, expectedMenuType, expectedMenuTid) then
				local bCnt = 0
				for _, bn in pairs(data.Buttons) do
					if type(bn) == "string" and DoesWindowNameExist(bn) then bCnt = bCnt + 1 end
				end
				if bCnt >= 6 then
					return gumpID, data
				end
			end
		end
	end

	-- Source 2: GenericGump.ButtonsByWindow fallback (works even when GumpData == nil!)
	if GenericGump and type(GenericGump.ButtonsByWindow) == "table" then
		local bestWin, bestData, bestBtnCnt = nil, nil, 0
		for rootWin, _ in pairs(GenericGump.ButtonsByWindow) do
			if type(rootWin) == "string" and DoesWindowNameExist(rootWin) and WindowGetShowing(rootWin) then
				local syn = BuildSyntheticGumpDataFromGenericGump(rootWin)
				if syn and #syn.Buttons >= 5 and #syn.Buttons > bestBtnCnt then
					bestBtnCnt = #syn.Buttons
					bestWin    = rootWin
					bestData   = syn
				end
			end
		end
		if bestWin and bestData then
			local gId = (GenericGump.GumpsList and tonumber(GenericGump.GumpsList[bestWin]))
				or (WindowGetId and tonumber((WindowGetId(bestWin)))) or 460
			return gId, bestData
		end
	end

	return nil, nil
end

local function IsWidgetActuallyShowing(winName, rootWin)
	if not winName or winName == "" or not DoesWindowNameExist(winName) then
		return false
	end
	if not WindowGetShowing then
		return true
	end
	local cur = winName
	local guard = 0
	while cur and cur ~= "" and cur ~= "Root" and guard < 8 do
		guard = guard + 1
		local okS, vis = pcall(WindowGetShowing, cur)
		if okS and vis == false then
			return false
		end
		if cur == rootWin then
			break
		end
		cur = WindowGetParent and WindowGetParent(cur) or nil
	end
	return true
end

local function ExtractGumpLabelsAndButtons(gumpID, data)
	local rootWin = data.windowName
	local labels = {}
	local buttons = {}
	local ordMap = (GenericGump and GenericGump.WidgetOrderByWindow and rootWin) and GenericGump.WidgetOrderByWindow[rootWin] or nil

	-- UOSA.exe writes the parent gump windowName into GumpData.Gumps[id].Labels[i].windowName (yielding 0,0 pos).
	-- Always prefer GenericGump.LabelsByWindow[rootWin] which captures actual child label windows with real (x, y) & text!
	-- Also strictly filter by IsWidgetActuallyShowing so hidden Page 2 labels are ignored while Page 1 is showing.
	local genLbls = (GenericGump and GenericGump.LabelsByWindow and rootWin) and GenericGump.LabelsByWindow[rootWin] or nil
	local dataLbls = (type(data.Labels) == "table") and data.Labels or nil
	local usedGenLabels = false

	if type(genLbls) == "table" and #genLbls > 0 then
		for i = 1, #genLbls do
			local it = genLbls[i]
			local wn = (type(it) == "table" and it.windowName) or (type(it) == "string" and it) or nil
			if wn and wn ~= "" and wn ~= rootWin and DoesWindowNameExist(wn) and IsWidgetActuallyShowing(wn, rootWin) then
				local lblWin = DoesWindowNameExist(wn .. "ChildLabel") and (wn .. "ChildLabel") or wn
				local rawTxt = ""
				if LabelGetText then
					local ok, wTxt = pcall(LabelGetText, lblWin)
					if ok and wTxt and wTxt ~= L"" then
						rawTxt = CleanGumpText(S(wTxt))
					end
				end
				local tid = (type(it) == "table" and tonumber(it.tid)) or 0
				if tid == 0 and dataLbls and type(dataLbls[i]) == "table" then
					tid = tonumber(dataLbls[i].tid) or 0
				end
				local tidLow, _ = GetLocalizedTidLower(tid)
				local lx, ly = GetRelativePos(wn, rootWin)
				if lx and ly then
					local cleanLow = string.lower(rawTxt)
					local ordVal = (ordMap and (tonumber(ordMap[wn]) or tonumber(ordMap[lblWin]))) or 0
					labels[#labels + 1] = {
						win      = wn,
						tid      = tid,
						ord      = ordVal,
						rawLow   = cleanLow,
						cleanLow = cleanLow,
						normLow  = string.gsub(cleanLow, "%s+", ""),
						tidLow   = tidLow,
						rawText  = rawTxt,
						x        = lx,
						y        = ly,
					}
					usedGenLabels = true
				end
			end
		end
	end

	if not usedGenLabels and dataLbls then
		for _, lData in pairs(dataLbls) do
			if type(lData) == "table" and lData.windowName and DoesWindowNameExist(lData.windowName) and IsWidgetActuallyShowing(lData.windowName, rootWin) then
				local tid = tonumber(lData.tid) or 0
				local rawTxt = ""
				if lData.windowName ~= rootWin and LabelGetText then
					local lblWin = DoesWindowNameExist(lData.windowName .. "ChildLabel") and (lData.windowName .. "ChildLabel") or lData.windowName
					local ok, wTxt = pcall(LabelGetText, lblWin)
					if ok and wTxt and wTxt ~= L"" then
						rawTxt = CleanGumpText(S(wTxt))
					end
				end
				local tidLow, _ = GetLocalizedTidLower(tid)
				local lx, ly = GetRelativePos(lData.windowName, rootWin)
				if lx and ly then
					local cleanLow = string.lower(rawTxt)
					local ordVal = (ordMap and tonumber(ordMap[lData.windowName])) or 0
					labels[#labels + 1] = {
						win      = lData.windowName,
						tid      = tid,
						ord      = ordVal,
						rawLow   = cleanLow,
						cleanLow = cleanLow,
						normLow  = string.gsub(cleanLow, "%s+", ""),
						tidLow   = tidLow,
						rawText  = rawTxt,
						x        = lx,
						y        = ly,
					}
				end
			end
		end
	end

	-- Collect visible buttons only (skip hidden page buttons); prefer data.Buttons with real child positions, else GenericGump.ButtonsByWindow
	local hasNonZeroBtn = false
	if type(data.Buttons) == "table" then
		for bIdx, btnWin in pairs(data.Buttons) do
			if type(btnWin) == "string" and btnWin ~= "" and btnWin ~= rootWin and DoesWindowNameExist(btnWin) and IsWidgetActuallyShowing(btnWin, rootWin) then
				local bx, by = GetRelativePos(btnWin, rootWin)
				if bx and by then
					if bx ~= 0 or by ~= 0 then hasNonZeroBtn = true end
					buttons[#buttons + 1] = {
						idx = tonumber(bIdx) or 0,
						win = btnWin,
						ord = (ordMap and tonumber(ordMap[btnWin])) or 0,
						x   = bx,
						y   = by,
					}
				end
			end
		end
	end

	if (not hasNonZeroBtn or #buttons == 0) and GenericGump and GenericGump.ButtonsByWindow and rootWin then
		local genBtns = GenericGump.ButtonsByWindow[rootWin]
		if type(genBtns) == "table" and #genBtns > 0 then
			buttons = {}
			for i = 1, #genBtns do
				local btnWin = genBtns[i]
				if type(btnWin) == "string" and btnWin ~= "" and btnWin ~= rootWin and DoesWindowNameExist(btnWin) and IsWidgetActuallyShowing(btnWin, rootWin) then
					local bx, by = GetRelativePos(btnWin, rootWin)
					if bx and by then
						buttons[#buttons + 1] = {
							idx = i,
							win = btnWin,
							ord = (ordMap and tonumber(ordMap[btnWin])) or 0,
							x   = bx,
							y   = by,
						}
					end
				end
			end
		end
	end

	table.sort(buttons, function(a, b)
		if a.y == b.y then return a.x < b.x end
		return a.y < b.y
	end)
	return labels, buttons
end

local function FindNearestLeftButton(buttons, lx, ly, labelOrd)
	local best = nil
	local bestScore = 999999
	local lOrd = tonumber(labelOrd) or 0
	for i = 1, #buttons do
		local b = buttons[i]
		local dy = math.abs(b.y - ly)
		local dx = lx - b.x
		if dy <= 18 and dx >= 2 and dx <= 95 then
			local score = dy * 4 + dx
			if lOrd > 0 and (b.ord or 0) > 0 then
				local dOrd = lOrd - b.ord
				if dOrd >= 1 and dOrd <= 4 then
					score = score - 500 + dOrd * 2
				elseif dOrd < 0 or dOrd > 12 then
					score = score + 200
				end
			end
			if score < bestScore then
				bestScore = score
				best = b
			end
		end
	end
	return best
end

local function DumpOpenGumpsToLog(tag, alsoChat)
	local tagS = tostring(tag or "Gump")
	local found = 0
	if GumpData and type(GumpData.Gumps) == "table" then
		for gumpID, data in pairs(GumpData.Gumps) do
			local rootWin = ResolveGumpRootWin(data)
			if rootWin then
				found = found + 1
				local pName = (GumpsParsing and GumpsParsing.ParsedGumps and GumpsParsing.ParsedGumps[gumpID]) or "?"
				local labels, buttons = ExtractGumpLabelsAndButtons(gumpID, data)
				AddLog("warn", string.format("[%s] GumpData ID=%s (%s) Win=%s Lbl=%d Btn=%d", tagS, tostring(gumpID), tostring(pName), tostring(rootWin), #labels, #buttons), alsoChat)
				local sample = {}
				for i = 1, math.min(6, #labels) do
					local l = labels[i]
					local t = (l.rawText ~= "" and l.rawText) or (l.tidLow ~= "" and l.tidLow) or ("tid:" .. tostring(l.tid))
					if #t > 18 then t = string.sub(t, 1, 18) end
					sample[#sample + 1] = string.format("%s(%d,%d)", t, math.floor(l.x + 0.5), math.floor(l.y + 0.5))
				end
				if #sample > 0 then
					AddLog("info", "  Lbl: " .. table.concat(sample, " | "), alsoChat)
				end
			end
		end
	else
		AddLog("info", string.format("[%s] GumpData=nil", tagS), alsoChat)
	end

	-- Also inspect GenericGump.ButtonsByWindow directly (independent of GumpData)
	local ggFound = 0
	if GenericGump and type(GenericGump.ButtonsByWindow) == "table" then
		for rootWin, _ in pairs(GenericGump.ButtonsByWindow) do
			if type(rootWin) == "string" and DoesWindowNameExist(rootWin) then
				local syn = BuildSyntheticGumpDataFromGenericGump(rootWin)
				if syn then
					ggFound = ggFound + 1
					local wId = WindowGetId and tonumber((WindowGetId(rootWin))) or 0
					local labels, buttons = ExtractGumpLabelsAndButtons(wId, syn)
					AddLog("warn", string.format("[%s] GenGump Win=%s Id=%d Show=%s Lbl=%d Btn=%d",
						tagS, tostring(rootWin), wId, tostring(WindowGetShowing(rootWin)), #labels, #buttons), alsoChat)
					local sample = {}
					for i = 1, math.min(6, #labels) do
						local l = labels[i]
						local t = (l.rawText ~= "" and l.rawText) or ("tid:" .. tostring(l.tid))
						if #t > 18 then t = string.sub(t, 1, 18) end
						sample[#sample + 1] = string.format("%s(%d,%d)", t, math.floor(l.x + 0.5), math.floor(l.y + 0.5))
					end
					if #sample > 0 then
						AddLog("info", "  GenLbl: " .. table.concat(sample, " | "), alsoChat)
					end
				end
			end
		end
	end

	if found == 0 and ggFound == 0 then
		-- Also check UO Enhanced Client's native CraftingWindow (GGManager gumpID 460/685)
		local cwOpen = (CraftingWindow and CraftingWindow.windowName and DoesWindowNameExist(CraftingWindow.windowName)) == true
		if cwOpen then
			AddLog("ok", string.format("[%s] CraftingWindow Win=%s Type=%s Recipes=%s",
				tagS, tostring(CraftingWindow.windowName), tostring(CraftingWindow.CraftingType), tostring(CraftingWindow.numRecipes)), alsoChat)
		else
			local ggCnt = 0
			if GGManager and type(GGManager.knownWindows) == "table" then
				for wName, wData in pairs(GGManager.knownWindows) do
					if DoesWindowNameExist(wName) then
						ggCnt = ggCnt + 1
						AddLog("warn", string.format("[%s] GGManager Win=%s gumpID=%s", tagS, tostring(wName), tostring(type(wData) == "table" and wData.gumpID or "?")), alsoChat)
					end
				end
			end
			local lastG = (GenericGump and tostring(GenericGump.LastGump or "")) or ""
			local ggCoreId = (WindowData and WindowData.GG_Core and tonumber(WindowData.GG_Core.GumpId)) or 0
			if ggCnt == 0 then
				AddLog("warn", string.format("[%s] %s (LastG=%s, GGCore=%d)", tagS, T("現在開いているガンプはありません", "No open gumps found"), lastG ~= "" and lastG or "nil", ggCoreId), alsoChat)
			end
		end
	end
end

local function PressCraftButton(gumpID, data, btnObj)
	if not btnObj or not data or not data.windowName then return false end
	if GenericGumpOnClicked and DoesWindowNameExist(data.windowName) and btnObj.win and btnObj.win ~= data.windowName and DoesWindowNameExist(btnObj.win) then
		local cid = tonumber((WindowGetId(data.windowName))) or 0
		if cid ~= 0 then
			pcall(GenericGumpOnClicked, cid, btnObj.win)
			return true
		end
	end
	if not data.isSynthetic and GumpsParsing and GumpsParsing.PressButton and btnObj.idx and btnObj.idx > 0 then
		pcall(GumpsParsing.PressButton, gumpID, btnObj.idx)
		return true
	end
	return false
end

local function LabelMatchesAny(lbl, tidSet, keywords)
	if type(tidSet) == "table" then
		if lbl.tid > 0 and tidSet[lbl.tid] then
			return true
		end
		-- Also match dynamically resolved localized Cliloc strings for each TID (works in JP/EN/all locales!)
		for tid, enabled in pairs(tidSet) do
			if enabled then
				local tClean, tNorm = GetLocalizedTidLower(tid)
				if tClean ~= "" then
					if (lbl.cleanLow ~= "" and (lbl.cleanLow == tClean or string.find(lbl.cleanLow, tClean, 1, true) ~= nil))
						or (lbl.normLow ~= "" and tNorm ~= "" and (lbl.normLow == tNorm or string.find(lbl.normLow, tNorm, 1, true) ~= nil)) then
						return true
					end
				end
			end
		end
	end
	if type(keywords) == "table" then
		for i = 1, #keywords do
			local kw = string.lower(keywords[i])
			if kw ~= "" then
				local kwNorm = string.gsub(kw, "%s+", "")
				if (lbl.cleanLow ~= "" and string.find(lbl.cleanLow, kw, 1, true) ~= nil)
					or (lbl.normLow ~= "" and kwNorm ~= "" and string.find(lbl.normLow, kwNorm, 1, true) ~= nil)
					or (lbl.tidLow ~= "" and string.find(lbl.tidLow, kw, 1, true) ~= nil) then
					return true
				end
			end
		end
	end
	return false
end

-- Native UO Enhanced Client CraftingWindow (GGManager 460/685) direct controller
local function DriveNativeCraftingWindow(recipeKey, def)
	if not CraftingWindow or not CraftingWindow.windowName or not DoesWindowNameExist(CraftingWindow.windowName) then
		return nil
	end
	if not CraftingWindow.OnDefaultClicked then
		return nil
	end

	local cType = tonumber(CraftingWindow.CraftingType) or 0
	if def.craftType and cType > 0 and cType ~= def.craftType then
		-- Wrong crafting menu currently open (e.g. previous skill menu still on screen)
		AddLog("info", string.format(T("[生産窓] 別スキル窓(Type=%d)を閉じて切り替え", "[CraftWin] Closing wrong menu (Type=%d)"), cType), false)
		if CraftingWindow.DestroyWindow then
			pcall(CraftingWindow.DestroyWindow, CraftingWindow.windowName)
		end
		return "no_gump"
	end

	-- 0a. Native EC Wood Material selection (statusValues["mat1"] -> 5000 + woodIdx)
	if (recipeKey == "fukiya" or recipeKey == "fukiya_darts")
		and NBC.Run.fukiyaWoodSpec and (tonumber(NBC.Run.woodSelectTries) or 0) < 6 then
		local wantWood = NBC.Run.fukiyaWoodSpec
		local sv = CraftingWindow.statusValues
		local curMat = (type(sv) == "table") and (tonumber(sv["mat1"]) or 0) or 0
		if curMat > 0 and curMat ~= wantWood.tid then
			NBC.Run.woodSelectTries = (tonumber(NBC.Run.woodSelectTries) or 0) + 1
			NBC.Run.gumpCatTried = {}
			AddLog("info", string.format(T("[生産窓] 木材選択 ➔ %s (TID=%d, Btn=%d)", "[CraftWin] Select Wood -> %s (TID=%d, Btn=%d)"),
				T(wantWood.nameJa, wantWood.nameEn), wantWood.tid, wantWood.ecBtn), false)
			pcall(CraftingWindow.OnDefaultClicked, wantWood.ecBtn)
			return "pressed_nav"
		end
	end

	-- 0b. Native EC Maker's Mark toggle (statusValues["mark"] -> 6001) for Belt & Fukiya
	if (recipeKey == "belt" or recipeKey == "fukiya") and (tonumber(NBC.Run.markToggleTries) or 0) < 4 then
		local wantMark = (recipeKey == "fukiya") and (NBC.Settings.fukiyaMark == true) or (NBC.Settings.optBeltMark == true)
		local targetMarkTid = wantMark and 1044017 or 1044018
		local sv = CraftingWindow.statusValues
		local curMark = (type(sv) == "table") and (tonumber(sv["mark"]) or 0) or 0
		if curMark > 0 and curMark ~= targetMarkTid then
			NBC.Run.markToggleTries = (tonumber(NBC.Run.markToggleTries) or 0) + 1
			AddLog("info", string.format(T("[生産窓] 銘切替 ➔ %s (現在TID=%d)", "[CraftWin] Toggle Mark -> %s (curTID=%d)"),
				wantMark and T("銘: 入れる", "MARK ITEM") or T("銘: なし", "DO NOT MARK"), curMark), false)
			pcall(CraftingWindow.OnDefaultClicked, 6001)
			return "pressed_nav"
		end
	end

	local rId = tonumber(def.recipeId) or 0
	local flags = CraftingWindow.buttonFlags
	-- 1. If our exact RecipeID is already visible in the current category -> press MAKE directly!
	if rId > 0 and type(flags) == "table" and flags[rId] then
		AddLog("info", string.format(T("[生産窓] レシピ作成送信 RecipeID=%d", "[CraftWin] Send MAKE RecipeID=%d"), rId), false)
		pcall(CraftingWindow.OnDefaultClicked, rId)
		return "pressed_make"
	end

	-- 2. Find exact category button via CraftingWindow.descData & def.catTid
	local desc = CraftingWindow.descData
	local catBtns = CraftingWindow.categoryButtonIds or { 9099, 9001, 9002, 9003, 9004, 9005, 9006, 9007, 9008, 9009, 9010 }
	local numCats = (CraftingWindow.categoriesPerCraft and cType > 0 and tonumber(CraftingWindow.categoriesPerCraft[cType])) or 10
	if def.catTid and type(desc) == "table" then
		local firstCatIdx = 0
		for idx, val in pairs(desc) do
			if tonumber(val) == 1044011 then
				firstCatIdx = tonumber(idx) or 0
				break
			end
		end
		if firstCatIdx > 0 then
			for i = 1, numCats do
				local tidVal = tonumber(desc[firstCatIdx + i]) or 0
				if tidVal == def.catTid then
					local btnId = catBtns[i + 1] or (9000 + i)
					local cKey = "cw_cat_" .. tostring(btnId)
					if not NBC.Run.gumpCatTried[cKey] then
						NBC.Run.gumpCatTried[cKey] = true
						AddLog("info", string.format(T("[生産窓] カテゴリ選択 TID=%d (Btn=%d)", "[CraftWin] Select category TID=%d (Btn=%d)"), tidVal, btnId), false)
						pcall(CraftingWindow.OnDefaultClicked, btnId)
						return "pressed_nav"
					end
				end
			end
		end
	end

	-- 3. Fallback: sweep categories 9001..(9000 + numCats)
	for i = 1, numCats do
		local btnId = catBtns[i + 1] or (9000 + i)
		local cKey = "cw_cat_" .. tostring(btnId)
		if not NBC.Run.gumpCatTried[cKey] then
			NBC.Run.gumpCatTried[cKey] = true
			AddLog("info", string.format(T("[生産窓] カテゴリ巡回 Btn=%d", "[CraftWin] Sweep category Btn=%d"), btnId), false)
			pcall(CraftingWindow.OnDefaultClicked, btnId)
			return "pressed_nav"
		end
	end

	-- 4. Final fallback: send RecipeID directly even if buttonFlags did not list it
	if rId > 0 then
		NBC.Run.gumpCatTried = {}
		AddLog("warn", string.format(T("[生産窓] 直接レシピ送信 RecipeID=%d", "[CraftWin] Direct send RecipeID=%d"), rId), false)
		pcall(CraftingWindow.OnDefaultClicked, rId)
		return "pressed_make"
	end
	return "not_found"
end

-- Returns: "pressed_make", "pressed_nav", "no_gump", or "not_found"
local function DriveCraftGumpForRecipe(recipeKey)
	local def = NBC.RECIPE_DEF[recipeKey]
	if not def then return "not_found" end

	-- Priority 1: UO Enhanced Client native CraftingWindow (GGManager 460/685)
	local cwRes = DriveNativeCraftingWindow(recipeKey, def)
	if cwRes ~= nil then
		return cwRes
	end

	-- Priority 2: Legacy/Classic GenericGump crafting menu fallback
	local gumpID, data = FindActiveCraftGump(def.menuType, def.menuTid)
	if not gumpID or not data then
		return "no_gump"
	end

	local labels, buttons = ExtractGumpLabelsAndButtons(gumpID, data)
	if #buttons == 0 then
		return "not_found"
	end

	-- 1. Check if we are on the Recipe Detail sub-screen (has "MAKE NOW" / "作成" AND "BACK" / "戻る")
	local makeNowBtn = nil
	local backBtn = nil
	local isDetailForTarget = false
	for i = 1, #labels do
		local l = labels[i]
		if l.tid == 1044151 or l.rawLow == "作成" or l.rawLow == "make now" or l.tidLow == "make now" then
			makeNowBtn = FindNearestLeftButton(buttons, l.x, l.y, l.ord)
		elseif l.tid == 1044146 or l.rawLow == "戻る" or l.rawLow == "back" or l.tidLow == "back" then
			backBtn = FindNearestLeftButton(buttons, l.x, l.y, l.ord)
		end
		if LabelMatchesAny(l, def.itemTids, def.itemKeys) then
			isDetailForTarget = true
		end
	end
	if makeNowBtn and backBtn then
		if isDetailForTarget then
			AddLog("info", string.format(T("[ガンプ%d] 詳細画面「作成」押下 Btn#%d", "[Gump %d] Detail MAKE NOW Btn#%d"), gumpID, makeNowBtn.idx), false)
			PressCraftButton(gumpID, data, makeNowBtn)
			return "pressed_make"
		else
			AddLog("info", string.format(T("[ガンプ%d] 詳細画面「戻る」押下 Btn#%d", "[Gump %d] Detail BACK Btn#%d"), gumpID, backBtn.idx), false)
			PressCraftButton(gumpID, data, backBtn)
			return "pressed_nav"
		end
	end

	-- 1b. Maker's Mark check (銘: 入れる / 銘: なし / 銘: 確認) before crafting belt or fukiya
	if (recipeKey == "belt" or recipeKey == "fukiya") and (tonumber(NBC.Run.markToggleTries) or 0) < 4 then
		local markOnTid, _   = GetLocalizedTidLower(1044017) -- MARK ITEM / 銘: 入れる
		local markOffTid, _  = GetLocalizedTidLower(1044018) -- DO NOT MARK / 銘: なし
		local markPrmTid, _  = GetLocalizedTidLower(1044019) -- PROMPT FOR MARK / 銘: 確認
		local wantMark = (recipeKey == "fukiya") and (NBC.Settings.fukiyaMark == true) or (NBC.Settings.optBeltMark == true)
		for i = 1, #labels do
			local l = labels[i]
			if l.y >= 300 then
				local isMarkLbl = (l.tid == 1044017 or l.tid == 1044018 or l.tid == 1044019)
					or (markOnTid ~= "" and l.cleanLow == markOnTid)
					or (markOffTid ~= "" and l.cleanLow == markOffTid)
					or (markPrmTid ~= "" and l.cleanLow == markPrmTid)
					or string.find(l.rawText, "銘:", 1, true)
					or string.find(l.rawText, "銘：", 1, true)
					or l.cleanLow == "mark item"
					or l.cleanLow == "do not mark"
					or l.cleanLow == "prompt for mark"
				if isMarkLbl then
					local isOn  = (l.tid == 1044017) or (markOnTid ~= "" and l.cleanLow == markOnTid) or string.find(l.rawText, "入れる", 1, true) or l.cleanLow == "mark item"
					local isOff = (l.tid == 1044018) or (markOffTid ~= "" and l.cleanLow == markOffTid) or string.find(l.rawText, "なし", 1, true) or l.cleanLow == "do not mark"
					if (wantMark and not isOn) or (not wantMark and not isOff) then
						local btn = FindNearestLeftButton(buttons, l.x, l.y, l.ord)
						if btn then
							NBC.Run.markToggleTries = (tonumber(NBC.Run.markToggleTries) or 0) + 1
							AddLog("info", string.format(T("[ガンプ%d] 銘切替 ➔ %s (現在: %s)", "[Gump %d] Toggle Maker's Mark -> %s (was: %s)"),
								gumpID, wantMark and T("銘: 入れる", "MARK ITEM") or T("銘: なし", "DO NOT MARK"), tostring(l.rawText or "")), false)
							PressCraftButton(gumpID, data, btn)
							return "pressed_nav"
						end
					end
					break
				end
			end
		end
	end

	-- 1c. Classic GenericGump 2-step Wood Material selection for Fukiya / Fukiya Darts
	if (recipeKey == "fukiya" or recipeKey == "fukiya_darts")
		and NBC.Run.fukiyaWoodSpec and (tonumber(NBC.Run.woodSelectTries) or 0) < 6 then
		local wantWood = NBC.Run.fukiyaWoodSpec
		local wantTidLow, _ = GetLocalizedTidLower(wantWood.tid)
		local function labelMatchesWood(l, wSpec)
			if l.tid == wSpec.tid then return true end
			local tl, _ = GetLocalizedTidLower(wSpec.tid)
			if tl ~= "" and (l.cleanLow == tl or l.tidLow == tl) then return true end
			for k = 1, #wSpec.keys do
				if l.cleanLow == string.lower(wSpec.keys[k]) then return true end
			end
			return false
		end
		-- Step 2: If right pane is showing the wood list, pick our target wood!
		local rightWoodCount = 0
		local targetWoodLbl  = nil
		for i = 1, #labels do
			local l = labels[i]
			if l.x >= 200 and l.y >= 40 and l.y <= 315 then
				if NBC.WOOD_TID_SET[l.tid] then
					rightWoodCount = rightWoodCount + 1
				end
				if not targetWoodLbl and labelMatchesWood(l, wantWood) then
					targetWoodLbl = l
				end
			end
		end
		if targetWoodLbl and (rightWoodCount >= 2 or targetWoodLbl.tid == wantWood.tid) then
			local btn = FindNearestLeftButton(buttons, targetWoodLbl.x, targetWoodLbl.y, targetWoodLbl.ord)
			if btn then
				NBC.Run.woodSelectTries = (tonumber(NBC.Run.woodSelectTries) or 0) + 1
				NBC.Run.gumpCatTried = {}
				AddLog("info", string.format(T("[ガンプ%d] 木材リストから『%s』を選択 Btn#%d", "[Gump %d] Select Wood '%s' Btn#%d"),
					gumpID, T(wantWood.nameJa, wantWood.nameEn), btn.idx), false)
				PressCraftButton(gumpID, data, btn)
				return "pressed_nav"
			end
		end
		-- Step 1: Check bottom-left material button (x < 200, y >= 300)
		for i = 1, #labels do
			local l = labels[i]
			if l.x < 200 and l.y >= 300 then
				local isAnyWood = (NBC.WOOD_TID_SET[l.tid] == true)
				if not isAnyWood then
					for wi = 1, #NBC.WOOD_TYPES do
						if labelMatchesWood(l, NBC.WOOD_TYPES[wi]) then
							isAnyWood = true
							break
						end
					end
				end
				if isAnyWood then
					local isWant = (l.tid == wantWood.tid) or (wantTidLow ~= "" and l.cleanLow == wantTidLow) or labelMatchesWood(l, wantWood)
					if not isWant then
						local btn = FindNearestLeftButton(buttons, l.x, l.y, l.ord)
						if btn then
							NBC.Run.woodSelectTries = (tonumber(NBC.Run.woodSelectTries) or 0) + 1
							AddLog("info", string.format(T("[ガンプ%d] 木材切替ボタン押下 ➔ %s (現在: %s)", "[Gump %d] Open Wood selector -> %s (was: %s)"),
								gumpID, T(wantWood.nameJa, wantWood.nameEn), tostring(l.rawText or "")), false)
							PressCraftButton(gumpID, data, btn)
							return "pressed_nav"
						end
					end
					break
				end
			end
		end
	end

	-- 2. Look for the target item directly in the right-side recipe list (x >= 200, y in 40..305)
	for i = 1, #labels do
		local l = labels[i]
		if l.x >= 200 and l.y >= 40 and l.y <= 305 and LabelMatchesAny(l, def.itemTids, def.itemKeys) then
			local btn = FindNearestLeftButton(buttons, l.x, l.y, l.ord)
			if btn then
				NBC.Run.gumpPageTried = 0
				local lName = (l.rawText ~= "" and l.rawText) or l.tidLow or tostring(l.tid)
				AddLog("info", string.format(T("[ガンプ%d] 作成押下『%s』Btn#%d", "[Gump %d] Press MAKE '%s' Btn#%d"), gumpID, lName, btn.idx), false)
				PressCraftButton(gumpID, data, btn)
				return "pressed_make"
			else
				AddLog("warn", string.format(T("[ガンプ%d] 対象ラベル発見(x=%d,y=%d)だが左隣ボタン未発見", "[Gump %d] Found item label (%d,%d) but no left button"), gumpID, math.floor(l.x), math.floor(l.y)), true)
			end
		end
	end

	-- 3. Check for "Next Page" / "次ページ" / "次のページ" in item list after selecting a category
	local nextPageTidLow, _ = GetLocalizedTidLower(1044045)
	if NBC.Run.gumpPageTried < 3 and next(NBC.Run.gumpCatTried) ~= nil then
		for i = 1, #labels do
			local l = labels[i]
			if l.x >= 200 and l.y >= 40 and l.y <= 315 then
				if l.tid == 1044045
					or (nextPageTidLow ~= "" and l.cleanLow == nextPageTidLow)
					or string.find(l.cleanLow, "next page", 1, true)
					or string.find(l.rawText, "次ページ", 1, true)
					or string.find(l.rawText, "次のページ", 1, true) then
					local btn = FindNearestLeftButton(buttons, l.x, l.y, l.ord)
					if btn then
						NBC.Run.gumpPageTried = NBC.Run.gumpPageTried + 1
						AddLog("info", string.format(T("[ガンプ%d] 次ページ押下 (%d回目) Btn#%d", "[Gump %d] Next Page (#%d) Btn#%d"), gumpID, NBC.Run.gumpPageTried, btn.idx), false)
						PressCraftButton(gumpID, data, btn)
						return "pressed_nav"
					end
				end
			end
		end
	end

	-- 4. Look for preferred category in the left-side category list (x < 200, y in 40..300)
	for i = 1, #labels do
		local l = labels[i]
		if l.x < 200 and l.y >= 40 and l.y <= 300 and LabelMatchesAny(l, def.catTids, def.catKeys) then
			local btn = FindNearestLeftButton(buttons, l.x, l.y, l.ord)
			if btn then
				local cKey = (l.cleanLow ~= "" and l.cleanLow) or (tostring(l.tid) .. ":" .. tostring(btn.idx))
				if not NBC.Run.gumpCatTried[cKey] then
					NBC.Run.gumpCatTried[cKey] = true
					NBC.Run.gumpPageTried = 0
					local lName = (l.rawText ~= "" and l.rawText) or l.tidLow or tostring(l.tid)
					AddLog("info", string.format(T("[ガンプ%d] 候補カテゴリ押下『%s』Btn#%d", "[Gump %d] Press cat '%s' Btn#%d"), gumpID, lName, btn.idx), false)
					PressCraftButton(gumpID, data, btn)
					return "pressed_nav"
				end
			end
		end
	end

	-- 5. Fallback: sweep all remaining left-column categories (x < 200, y in 40..300) to guarantee discovery
	for i = 1, #labels do
		local l = labels[i]
		if l.x < 200 and l.y >= 40 and l.y <= 300 then
			local btn = FindNearestLeftButton(buttons, l.x, l.y, l.ord)
			if btn then
				local cKey = (l.cleanLow ~= "" and l.cleanLow) or (tostring(l.tid) .. ":" .. tostring(btn.idx))
				if not NBC.Run.gumpCatTried[cKey] then
					NBC.Run.gumpCatTried[cKey] = true
					NBC.Run.gumpPageTried = 0
					local lName = (l.rawText ~= "" and l.rawText) or l.tidLow or tostring(l.tid)
					AddLog("info", string.format(T("[ガンプ%d] カテゴリ巡回『%s』Btn#%d", "[Gump %d] Sweep cat '%s' Btn#%d"), gumpID, lName, btn.idx), false)
					PressCraftButton(gumpID, data, btn)
					return "pressed_nav"
				end
			end
		end
	end

	-- Reset category sweep once and retry
	if next(NBC.Run.gumpCatTried) ~= nil then
		NBC.Run.gumpCatTried = {}
		NBC.Run.gumpPageTried = 0
		return "pressed_nav"
	end

	return "not_found"
end

local function CloseActiveCraftGumps()
	if CraftingWindow and CraftingWindow.windowName and DoesWindowNameExist(CraftingWindow.windowName) then
		if CraftingWindow.DestroyWindow then
			pcall(CraftingWindow.DestroyWindow, CraftingWindow.windowName)
		else
			pcall(DestroyWindow, CraftingWindow.windowName)
		end
	end
	for _, gId in ipairs({ 460, 685 }) do
		local gd = GumpData and GumpData.Gumps and GumpData.Gumps[gId]
		if gd then
			local rootWin = ResolveGumpRootWin(gd)
			if rootWin and GenericGumpOnRClicked and WindowGetId then
				local cid = tonumber((WindowGetId(rootWin))) or 0
				if cid ~= 0 then
					pcall(GenericGumpOnRClicked, cid)
				end
			end
			if GumpsParsing and GumpsParsing.DestroyGump then
				pcall(GumpsParsing.DestroyGump, gId)
			end
		end
	end
end

----------------------------------------------------------------
-- 5b. C++ Runner Macro Reserve Gate ("NinjaBelt_Auto")
--     UOSA.exe C++ input guard (0x004c2be0 / [0x00E3D540]+0x5C2)
--     blocks UserActionUseItem() & UserActionUseSkill() from Lua
--     OnUpdate timers. Running them as TYPE_USE_ITEM / TYPE_SKILL
--     inside a native C++ MacroAction woken via TYPE_DELAY
--     (60.0s -> 0.01s, same mechanism as Artemis ActionGateEngine)
--     executes every tool/container/skill cleanly without user clicks!
----------------------------------------------------------------
-- [BUG-406] Migrate existing NinjaBelt_Auto runner macro icon from legacy 890045 (All Kill) to dedicated 890085 without creating a new macro
function NBC.SyncRunnerMacroIcon(macroIdx)
	if not SystemData or not SystemData.MacroSystem or not UserActionGetIconId or not UserActionSetIconId then
		return false
	end
	local barId = SystemData.MacroSystem.STATIC_MACRO_ID
	local idx = tonumber(macroIdx) or 0
	if idx <= 0 then
		if not MacroSystemGetNumMacros then return false end
		local num = tonumber(MacroSystemGetNumMacros()) or 0
		for i = 1, num do
			local nm = UserActionMacroGetName and UserActionMacroGetName(barId, i) or L""
			if nm == NBC.RUNNER_MACRO_NAME then
				idx = i
				break
			end
		end
	end
	if idx <= 0 then return false end
	local curIcon = tonumber((UserActionGetIconId(barId, idx, 0))) or 0
	if curIcon <= 0 or curIcon == 890045 then
		pcall(UserActionSetIconId, barId, idx, 0, NBC.ICON_ID)
		if HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot then
			local mId = tonumber((UserActionGetId and UserActionGetId(barId, idx, 0))) or 0
			if mId > 0 then
				pcall(HotbarSystem.UpdateMacroReferenceSlot, mId)
			end
			pcall(HotbarSystem.UpdateMacroReferenceSlot, idx)
		end
		return true
	end
	return false
end

function NBC.FindOrCreateRunnerMacro()
	if not SystemData or not SystemData.MacroSystem or not MacroSystemGetNumMacros then
		return 0
	end
	local barId = SystemData.MacroSystem.STATIC_MACRO_ID
	local num   = tonumber(MacroSystemGetNumMacros()) or 0
	for i = 1, num do
		local nm = UserActionMacroGetName and UserActionMacroGetName(barId, i) or L""
		if nm == NBC.RUNNER_MACRO_NAME then
			NBC.SyncRunnerMacroIcon(i)
			return i
		end
	end
	if not MacroSystemAddMacroItem then return 0 end
	local newIdx = tonumber(MacroSystemAddMacroItem()) or 0
	if newIdx <= 0 then return 0 end
	if UserActionMacroSetName then
		pcall(UserActionMacroSetName, barId, newIdx, NBC.RUNNER_MACRO_NAME)
	end
	if UserActionSetIconId then
		pcall(UserActionSetIconId, barId, newIdx, 0, NBC.ICON_ID)
	end
	return newIdx
end

function NBC.OnMacroArmed()
	NBC.Run.macroArmed = true
	NBC.Run.macroHoldStartedAt = NowSec()
	AddLog("ok", T("[C++Macro] ランナー起動完了（道具・スキル自動実行OK）", "[C++Macro] Runner armed (auto UseItem/UseSkill ready)"), true)
end

-- Entry point when launched directly from a TYPE_MACRO_REFERENCE hotbar button
function NBC.OnRunnerMacroEntry()
	if not NBC.Run.active then
		NBC.Start(true)
	end
	NBC.OnMacroArmed()
end

local function CleanupTempRunnerHotbar()
	if HotbarUnregister and HotbarSystem and HotbarSystem.IsHotbarRegistered and HotbarSystem.IsHotbarRegistered(NBC.TEMP_HOTBAR_ID) then
		pcall(HotbarUnregister, NBC.TEMP_HOTBAR_ID)
	end
end

local function FindUserRunnerMacroHotbarSlot(macroId)
	local mId = tonumber(macroId) or 0
	if mId <= 0 or not HotbarHasItem or not UserActionGetType or not UserActionGetId then
		return 0, 0
	end
	local refType = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_MACRO_REFERENCE
	if not refType then return 0, 0 end
	local seen = {}
	if SystemData and SystemData.Hotbar and type(SystemData.Hotbar.HotbarIds) == "table" then
		for _, rawId in pairs(SystemData.Hotbar.HotbarIds) do
			local hid = tonumber(rawId)
			if hid and hid > 0 and hid < 4900 then seen[hid] = true end
		end
	end
	for hid = 1, 30 do seen[hid] = true end
	for hid, _ in pairs(seen) do
		for s = 1, 12 do
			local okH, has = pcall(HotbarHasItem, hid, s)
			if okH and has == true then
				local okT, t = pcall(UserActionGetType, hid, s, 0)
				if okT and t == refType then
					local idVal = tonumber((UserActionGetId(hid, s, 0))) or 0
					if idVal == mId then
						return hid, s
					end
				end
			end
		end
	end
	return 0, 0
end

function NBC.ArmAndLaunchRunnerMacro(alreadyInMacro)
	local R = NBC.Run
	R.macroIdx           = 0
	R.macroArmed         = false
	R.macroHoldSlot      = 0
	R.macroHoldStartedAt = 0

	if not SystemData or not SystemData.MacroSystem or not UserActionMacroAddNewAction or not HotbarExecuteItem then
		AddLog("warn", T("[C++Macro] マクロAPI未利用のため通常モードで実行", "[C++Macro] Macro API unavailable; using direct mode"), true)
		return false
	end

	local mIdx = NBC.FindOrCreateRunnerMacro()
	if mIdx <= 0 then
		AddLog("warn", T("[C++Macro] ランナーマクロの作成に失敗しました", "[C++Macro] Failed to allocate runner macro"), true)
		return false
	end

	local barId   = SystemData.MacroSystem.STATIC_MACRO_ID
	local macroId = (UserActionGetId and tonumber((UserActionGetId(barId, mIdx, 0)))) or 0

	if alreadyInMacro then
		-- Step 1 is currently executing: keep Step 1 untouched, rebuild Step 2+
		local existing = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
		if UserActionMacroRemoveAction and existing >= 2 then
			for i = existing, 2, -1 do
				pcall(UserActionMacroRemoveAction, barId, mIdx, i)
			end
		end
		pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_DELAY, 16, 0)
		local slot2 = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 2
		if UserActionDelaySetDelay then
			pcall(UserActionDelaySetDelay, barId, mIdx, slot2, 60.0)
		end
		R.macroIdx           = mIdx
		R.macroHoldSlot      = slot2
		R.macroHoldStartedAt = NowSec()
		R.macroArmed         = true
		return true
	end

	local existing = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
	if UserActionMacroRemoveAction and existing >= 1 then
		for i = existing, 1, -1 do
			pcall(UserActionMacroRemoveAction, barId, mIdx, i)
		end
	end

	-- Step 1: OnRunnerMacroEntry callback
	pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, 57, 0)
	local s1 = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 1
	if UserActionSpeechSetText then
		pcall(UserActionSpeechSetText, barId, mIdx, s1, StringToWString("script NinjaBeltCrafter.OnRunnerMacroEntry()"))
	end

	-- Step 2: 60.0s Reserve Gate Hold Delay
	pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_DELAY, 16, 0)
	local s2 = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 2
	if UserActionDelaySetDelay then
		pcall(UserActionDelaySetDelay, barId, mIdx, s2, 60.0)
	end
	if UserActionMacroSetRepeatEnabled then
		pcall(UserActionMacroSetRepeatEnabled, barId, mIdx, false)
	end

	local numActs = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
	R.macroIdx           = mIdx
	R.macroHoldSlot      = s2
	R.macroHoldStartedAt = NowSec()

	-- Launch via real hotbar TYPE_MACRO_REFERENCE slot (existing user slot OR internal temp hotbar 4998)
	local execBar, execSlot = FindUserRunnerMacroHotbarSlot(macroId)
	if execBar <= 0 and macroId > 0 and HotbarRegisterNew and HotbarCreateNewAction and SystemData.UserAction and SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local tBar = NBC.TEMP_HOTBAR_ID
		if not (HotbarSystem and HotbarSystem.IsHotbarRegistered and HotbarSystem.IsHotbarRegistered(tBar)) then
			pcall(HotbarRegisterNew, tBar)
		end
		pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_MACRO_REFERENCE, macroId, NBC.ICON_ID, tBar, 1)
		execBar  = tBar
		execSlot = 1
	end
	if execBar <= 0 then
		execBar  = barId
		execSlot = mIdx
	end

	local okExec, errExec = pcall(HotbarExecuteItem, execBar, execSlot)
	AddLog("info", string.format("[C++Macro] Launch bar=%d slot=%d (mIdx=%d mId=%d acts=%d ok=%s)",
		execBar, execSlot, mIdx, macroId, numActs, tostring(okExec)), true)
	if not okExec then
		AddLog("err", "[C++Macro] ExecErr: " .. tostring(errExec), true)
	end
	return okExec == true
end

function NBC.ReleaseRunnerMacro()
	local R = NBC.Run
	local mIdx = tonumber(R.macroIdx) or 0
	local hold = tonumber(R.macroHoldSlot) or 0
	if mIdx > 0 and hold > 0 and SystemData and SystemData.MacroSystem and UserActionDelaySetDelay then
		local barId = SystemData.MacroSystem.STATIC_MACRO_ID
		pcall(UserActionDelaySetDelay, barId, mIdx, hold, 0.01)
	end
	R.macroArmed    = false
	R.macroHoldSlot = 0
	CleanupTempRunnerHotbar()
end

function NBC.KeepRunnerMacroAlive()
	local R = NBC.Run
	if not R.active or not R.macroArmed then return end
	local mIdx = tonumber(R.macroIdx) or 0
	local hold = tonumber(R.macroHoldSlot) or 0
	if mIdx <= 0 or hold <= 0 then return end
	local now = NowSec()
	if (now - (tonumber(R.macroHoldStartedAt) or 0)) < 42.0 then
		return
	end
	-- Extend hold before 60s expires by chaining a fresh 60s delay slot
	local barId = SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID
	if not barId or not UserActionMacroAddNewAction or not UserActionDelaySetDelay then return end
	pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_DELAY, 16, 0)
	local nextSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or (hold + 1)
	pcall(UserActionDelaySetDelay, barId, mIdx, nextSlot, 60.0)
	pcall(UserActionDelaySetDelay, barId, mIdx, hold, 0.01)
	R.macroHoldSlot      = nextSlot
	R.macroHoldStartedAt = now
end

local function DispatchViaRunnerMacro(actType, actId, tag, labelTxt)
	local R = NBC.Run
	local mIdx = tonumber(R.macroIdx) or 0
	local hold = tonumber(R.macroHoldSlot) or 0
	if not R.macroArmed or mIdx <= 0 or hold <= 0 then
		return false
	end
	if not SystemData or not SystemData.MacroSystem or not UserActionMacroAddNewAction or not UserActionDelaySetDelay then
		return false
	end
	local barId = SystemData.MacroSystem.STATIC_MACRO_ID
	-- Append [Action] + [Next 60s Hold Delay], then wake current Hold Delay (60.0s -> 0.01s)
	pcall(UserActionMacroAddNewAction, barId, mIdx, actType, actId, 0)
	local actSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or (hold + 1)
	pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_DELAY, 16, 0)
	local nextHold = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or (actSlot + 1)
	pcall(UserActionDelaySetDelay, barId, mIdx, nextHold, 60.0)
	pcall(UserActionDelaySetDelay, barId, mIdx, hold, 0.01)

	R.macroHoldSlot      = nextHold
	R.macroHoldStartedAt = NowSec()
	AddLog("info", string.format("[%s] C++Macro #%d (%s / slot=%d)", tostring(tag or "Act"), actId, tostring(labelTxt or ""), actSlot), false)
	return true
end

local function SafeUseItem(itemId, tag)
	local id = tonumber(itemId) or 0
	if id <= 0 then
		AddLog("err", string.format("[%s] SafeUseItem: invalid id=0", tostring(tag or "Use")), true)
		return false
	end
	local inf = SafeGetObjectInfo(id)
	local nm = (inf and inf.name ~= "" and inf.name) or ("type:" .. tostring(inf and inf.type or 0))
	if SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_USE_ITEM then
		if DispatchViaRunnerMacro(SystemData.UserAction.TYPE_USE_ITEM, id, tag, nm) then
			return true
		end
	end
	if type(UserActionUseItem) ~= "function" then
		AddLog("err", string.format("[%s] UserActionUseItem is nil!", tostring(tag or "Use")), true)
		return false
	end
	local ok, err = pcall(UserActionUseItem, id, false)
	if not ok then
		AddLog("err", string.format("[%s] UseItem ERR #%d (%s): %s", tostring(tag or "Use"), id, nm, tostring(err)), true)
		return false
	end
	AddLog("info", string.format("[%s] Direct UseItem #%d (%s)", tostring(tag or "Use"), id, nm), false)
	return true
end

local function SafeUseSkill(skillId, tag)
	local sid = tonumber(skillId) or 0
	if sid <= 0 then return false end
	if SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SKILL then
		if DispatchViaRunnerMacro(SystemData.UserAction.TYPE_SKILL, sid, tag, "Skill:" .. tostring(sid)) then
			return true
		end
	end
	if type(UserActionUseSkill) == "function" then
		pcall(UserActionUseSkill, sid)
		return true
	end
	return false
end

----------------------------------------------------------------
-- 6. Context Menu Direct Action + Real MenuItems Auto-Detection
--    RequestContextAction sends 0xBF 0x13 + 0xBF 0x15 immediately
--    (works reliably from OnUpdate / Scheduler just like Belt Load).
--    If code 701/702 ever differs on a shard, retry #2 scans
--    WindowData.ContextMenu.menuItems populated by 0xBF 0x14,
--    caches the exact server returnCode, and re-executes!
----------------------------------------------------------------
local function ScanContextMenuItemsForCode(mode, expectedObjId)
	local cm = WindowData and WindowData.ContextMenu
	if not cm or type(cm.menuItems) ~= "table" or #cm.menuItems == 0 then
		return nil, {}
	end
	local cmObj = tonumber(cm.objectId) or 0
	if expectedObjId and expectedObjId > 0 and cmObj > 0 and cmObj ~= expectedObjId then
		return nil, {}
	end
	local dbg = {}
	local chosen = nil
	for i = 1, #cm.menuItems do
		local mi = cm.menuItems[i]
		if type(mi) == "table" then
			local rCode = tonumber(mi.returnCode) or 0
			local tid   = tonumber(mi.tid) or 0
			local flags = tonumber(mi.flags) or 0
			local isGrey = (math.floor(flags % 2) == 1)
			local txt   = ""
			if tid > 0 and GetStringFromTid then
				local ok, wStr = pcall(GetStringFromTid, tid)
				if ok and wStr then txt = S(wStr) end
			end
			if txt == "" and mi.text then
				txt = S(mi.text)
			end
			local low = string.lower(txt)
			dbg[#dbg + 1] = string.format("%d:%d:%s%s", rCode, tid, txt, isGrey and "(g)" or "")
			if not isGrey and not chosen and rCode > 0 then
				if mode == "fukiya_load" then
					local isUnloadWord = string.find(low, "unload", 1, true)
						or string.find(txt, "取り出", 1, true)
						or string.find(txt, "抜く", 1, true)
						or string.find(txt, "外す", 1, true)
						or string.find(txt, "空に", 1, true)
					if not isUnloadWord and (
						tid == 1062224 or tid == 3006224
						or string.find(low, "load", 1, true)
						or string.find(txt, "装填", 1, true)
						or string.find(txt, "込め", 1, true)
						or string.find(txt, "針を", 1, true)
					) then
						chosen = rCode
					end
				elseif mode == "fukiya_unload" or mode == "belt_unload" then
					if tid == 1070769 or tid == 3006225 or tid == 1062225
						or string.find(low, "unload", 1, true)
						or string.find(txt, "取り出", 1, true)
						or string.find(txt, "抜く", 1, true)
						or string.find(txt, "外す", 1, true)
						or string.find(txt, "空に", 1, true) then
						chosen = rCode
					end
				end
			end
		end
	end
	return chosen, dbg
end

local function RequestBeltLoad(beltId)
	local code = (ContextMenu and ContextMenu.DefaultValues and ContextMenu.DefaultValues.LoadShuriken) or NBC.CTX_LOAD_SHURIKEN
	if ContextMenu and ContextMenu.RequestContextAction then
		pcall(ContextMenu.RequestContextAction, beltId, code)
		return true
	end
	return false
end

local function RequestBeltUnload(beltId)
	local code = NBC.Run.unloadDetectedCode
	if not code then
		local scanned, _ = ScanContextMenuItemsForCode("belt_unload", beltId)
		if scanned and scanned > 0 then
			NBC.Run.unloadDetectedCode = scanned
			code = scanned
		else
			code = NBC.CTX_UNLOAD_FALLBACK
		end
	end
	if ContextMenu and ContextMenu.RequestContextAction then
		pcall(ContextMenu.RequestContextAction, beltId, code)
		return true
	end
	return false
end

local function RequestFukiyaLoad(fukiyaId, tryNum)
	local code = NBC.Run.fukiyaLoadDetectedCode
	if not code then
		local scanned, dbg = ScanContextMenuItemsForCode("fukiya_load", fukiyaId)
		if scanned and scanned > 0 then
			NBC.Run.fukiyaLoadDetectedCode = scanned
			code = scanned
			AddLog("info", string.format(T("[吹き矢] Loadメニュー自動検出 code=%d", "[Fukiya] Auto-detected Load menu code=%d"), code), false)
		else
			if (tonumber(tryNum) or 1) >= 2 and #dbg > 0 then
				AddLog("warn", "[FUKIYA_CTX] " .. table.concat(dbg, ", "), false)
			end
			code = (ContextMenu and ContextMenu.DefaultValues and ContextMenu.DefaultValues.LoadShuriken) or NBC.CTX_LOAD_SHURIKEN
		end
	end
	AddLog("info", string.format("[FUKIYA_LOAD] try=%d fukiya=#%d code=%d", tonumber(tryNum) or 1, tonumber(fukiyaId) or 0, tonumber(code) or 0), false)
	if ContextMenu and ContextMenu.RequestContextAction then
		pcall(ContextMenu.RequestContextAction, fukiyaId, code)
		return true
	end
	return false
end

local function RequestFukiyaUnload(fukiyaId, tryNum)
	local code = NBC.Run.fukiyaUnloadDetectedCode
	if not code then
		local scanned, dbg = ScanContextMenuItemsForCode("fukiya_unload", fukiyaId)
		if scanned and scanned > 0 then
			NBC.Run.fukiyaUnloadDetectedCode = scanned
			code = scanned
			AddLog("info", string.format(T("[吹き矢] Unloadメニュー自動検出 code=%d", "[Fukiya] Auto-detected Unload menu code=%d"), code), false)
		else
			if (tonumber(tryNum) or 1) >= 2 and #dbg > 0 then
				AddLog("warn", "[FUKIYA_UNLOAD_CTX] " .. table.concat(dbg, ", "), false)
			end
			code = NBC.CTX_UNLOAD_FALLBACK
		end
	end
	AddLog("info", string.format("[FUKIYA_UNLOAD] try=%d fukiya=#%d code=%d", tonumber(tryNum) or 1, tonumber(fukiyaId) or 0, tonumber(code) or 0), false)
	if ContextMenu and ContextMenu.RequestContextAction then
		pcall(ContextMenu.RequestContextAction, fukiyaId, code)
		return true
	end
	return false
end

function NBC.OnContextMenuUpdated()
	-- Retained as safe no-op compatibility stub
end

----------------------------------------------------------------
-- 7. System Chat Observer (Fast Fail / Skill Delay Detection)
----------------------------------------------------------------
function NBC.OnTextArrived()
	if not NBC.Run.active then return end
	local rawW = SystemData and SystemData.Text
	if not rawW or rawW == L"" then return end
	local txt = S(rawW)
	if txt == "" then return end
	if string.find(txt, "[NinjaBelt]", 1, true) then return end
	local low = string.lower(txt)
	local now = NowSec()

	-- Echo server system messages to in-gump log so user sees exact server responses (e.g. wait/range/fail)
	local srcType = (SystemData and tonumber(SystemData.TextSourceID)) or 0
	if srcType == 0 or (SystemData and SystemData.TextChannelID == SystemData.ChatLogFilters.SYSTEM) then
		local shortTxt = (#txt > 54) and (string.sub(txt, 1, 52) .. "..") or txt
		AddLog("warn", "[SYS] " .. shortTxt, false)
	end

	if string.find(txt, "失敗", 1, true)
		or string.find(low, "you failed", 1, true)
		or string.find(low, "you fail to", 1, true)
		or string.find(low, "failed to create", 1, true) then
		NBC.Run.lastChatFailAt = now
	elseif string.find(txt, "作成しました", 1, true)
		or string.find(txt, "毒を塗", 1, true)
		or string.find(txt, "毒を塗布", 1, true)
		or string.find(low, "you create the item", 1, true)
		or string.find(low, "you apply the poison", 1, true)
		or string.find(low, "you pour the potion", 1, true) then
		NBC.Run.lastChatSuccessAt = now
	elseif string.find(txt, "スキルを使うには", 1, true)
		or string.find(txt, "少し待ってから", 1, true)
		or string.find(low, "you must wait to perform another", 1, true)
		or string.find(low, "you must wait a few moments to use another skill", 1, true) then
		NBC.Run.lastChatSkillWaitAt = now
	end
end

----------------------------------------------------------------
-- 8. State Machine Helpers & Safety Stop
----------------------------------------------------------------
local UpdateUI

local function SetState(newState, statusMsg, detailMsg, waitSec)
	local R = NBC.Run
	local prevState = R.state
	R.state          = newState
	R.stateEnteredAt = NowSec()
	R.waitUntil      = R.stateEnteredAt + (tonumber(waitSec) or 0)
	if statusMsg then R.statusText = statusMsg end
	if detailMsg then R.detailText = detailMsg end
	if newState ~= prevState and statusMsg and statusMsg ~= "" then
		local logLine = "[" .. tostring(newState) .. "] " .. tostring(statusMsg)
		if detailMsg and detailMsg ~= "" then
			logLine = logLine .. " (" .. tostring(detailMsg) .. ")"
		end
		AddLog("info", logLine, false)
	end
	if UpdateUI then pcall(UpdateUI) end
end

function NBC.Stop(reasonMsg, isDone)
	local R = NBC.Run
	local wasActive = R.active
	if wasActive and (tonumber(R.runStartedAt) or 0) > 0 then
		R.totalElapsedSec = math.max(0, NowSec() - R.runStartedAt)
	end
	R.active = false
	R.state  = isDone and "DONE" or "IDLE"
	R.waitUntil = 0
	NBC.ReleaseRunnerMacro()
	NBC.ReleaseRegisteredContainers()
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true and HandleSingleLeftClkTarget then
		pcall(HandleSingleLeftClkTarget, 0)
	end
	if reasonMsg and reasonMsg ~= "" then
		R.statusText = isDone and T("作成完了", "Completed") or T("停止しました", "Stopped")
		R.detailText = reasonMsg
		AddLog(isDone and "ok" or "err", reasonMsg, wasActive)
	else
		R.statusText = T("待機中", "Idle")
		R.detailText = T("設定を確認して「作成開始」を押してください", "Configure options and press Start")
	end
	if UpdateUI then pcall(UpdateUI) end
end

function NBC.RunPreflightDiagnostic(alsoChat)
	local mode  = GetEffectiveMode()
	local bpId  = GetBackpackId()
	local srcId = AutoDetectSourceBagId(mode)
	local dstId = GetSavedDestBagId(mode)
	local bpC   = CountContainerMaterials(bpId)
	local srcOpen = (srcId > 0 and IsContainerOpen(srcId))
	local srcC  = srcOpen and CountContainerMaterials(srcId) or EmptyMaterialCounts()

	local function fmtHas(bpN, srcN)
		local tot = (tonumber(bpN) or 0) + (tonumber(srcN) or 0)
		local tag = (tot > 0) and T("有", "OK") or T("なし", "NONE")
		return string.format("%s(BP:%d/箱:%d)", tag, bpN or 0, srcN or 0)
	end

	AddLog("info", string.format(
		T("[確認:%s] 素材箱:%s / 完成箱:%s", "[Check:%s] SrcBox:%s / OutBox:%s"),
		mode == "fukiya" and T("毒吹き矢", "Fukiya") or T("忍者ベルト", "Belt"),
		srcId > 0 and (string.format("#%d(%s)", srcId, srcOpen and T("開", "Open") or T("閉", "Closed"))) or T("なし", "NONE"),
		dstId > 0 and (string.format("#%d(%s)", dstId, IsContainerOpen(dstId) and T("開", "Open") or T("閉", "Closed"))) or T("BP残留", "Backpack")
	), alsoChat)

	local tAlchOk   = (bpC.toolAlchemy + srcC.toolAlchemy) > 0
	local tTinkerOk = (bpC.toolTinker + srcC.toolTinker) > 0

	if mode == "fukiya" then
		local tCarpOk = (bpC.toolCarpentry + srcC.toolCarpentry) > 0
		local tBowOk  = (bpC.toolBowcraft + srcC.toolBowcraft) > 0
		local toolLvl = ((NBC.Settings.fukiyaOptBody and not tCarpOk and not tTinkerOk)
			or (NBC.Settings.fukiyaOptDarts and not tBowOk and not tTinkerOk)
			or (NBC.Settings.fukiyaOptPoison and not tAlchOk and not tTinkerOk)) and "warn" or "ok"

		AddLog(toolLvl, string.format(
			T("[道具] 大工:%s  弓矢:%s  乳鉢:%s  細工:%s", "[Tools] Carp:%s  Bow:%s  Mortar:%s  Tinker:%s"),
			fmtHas(bpC.toolCarpentry, srcC.toolCarpentry),
			fmtHas(bpC.toolBowcraft, srcC.toolBowcraft),
			fmtHas(bpC.toolAlchemy, srcC.toolAlchemy),
			fmtHas(bpC.toolTinker, srcC.toolTinker)
		), alsoChat)

		local wSpec, _ = ResolveFukiyaWoodSpec(bpC, srcC)
		local bpW  = (bpC.woodByHue[wSpec.hue] or 0)
		local srcW = (srcC.woodByHue[wSpec.hue] or 0)
		AddLog("info", string.format(
			T("[素材] 木材(%s):%d/%d (全木材:%d)  鉄:%d/%d  瓶:%d/%d  NS:%d/%d", "[Mats] Wood(%s):%d/%d (All:%d)  Iron:%d/%d  Bottle:%d/%d  NS:%d/%d"),
			T(wSpec.nameJa, wSpec.nameEn), bpW, srcW, bpC.woodTotal + srcC.woodTotal,
			bpC.iron, srcC.iron, bpC.bottles, srcC.bottles, bpC.nightshade, srcC.nightshade
		), alsoChat)

		AddLog("info", string.format(
			T("[既製] 空吹き矢:%d/%d  毒-激:%d/%d  吹き矢の矢:%d/%d (BP/箱)", "[Items] EmptyFukiya:%d/%d  DPot:%d/%d  Darts:%d/%d (BP/Box)"),
			bpC.emptyFukiya, srcC.emptyFukiya, bpC.deadlyPot, srcC.deadlyPot,
			bpC.dartsRaw + bpC.dartsDeadly, srcC.dartsRaw + srcC.dartsDeadly
		), alsoChat)
	else
		local tTailorOk = (bpC.toolTailor + srcC.toolTailor) > 0
		local tSmithOk  = (bpC.toolSmith + srcC.toolSmith) > 0
		local toolLvl   = ((NBC.Settings.optCraftBelt and not tTailorOk and not tTinkerOk)
			or (NBC.Settings.optCraftShuri and not tSmithOk and not tTinkerOk)
			or (NBC.Settings.optCraftPoison and not tAlchOk and not tTinkerOk)) and "warn" or "ok"

		AddLog(toolLvl, string.format(
			T("[道具] 裁縫:%s  鍛冶:%s  乳鉢:%s  細工:%s", "[Tools] Tailor:%s  Smith:%s  Mortar:%s  Tinker:%s"),
			fmtHas(bpC.toolTailor, srcC.toolTailor),
			fmtHas(bpC.toolSmith, srcC.toolSmith),
			fmtHas(bpC.toolAlchemy, srcC.toolAlchemy),
			fmtHas(bpC.toolTinker, srcC.toolTinker)
		), alsoChat)

		AddLog("info", string.format(
			T("[素材] 皮:%d/%d  鉄:%d/%d  瓶:%d/%d  NS:%d/%d (BP/箱)", "[Mats] Leather:%d/%d  Iron:%d/%d  Bottle:%d/%d  NS:%d/%d (BP/Box)"),
			bpC.leather, srcC.leather, bpC.iron, srcC.iron, bpC.bottles, srcC.bottles, bpC.nightshade, srcC.nightshade
		), alsoChat)

		if (bpC.iron + srcC.iron) == 0 and (bpC.ironColored + srcC.ironColored) > 0 then
			AddLog("warn", string.format(T("[注意] 通常色の鉄が0ですが色鉄が%d個あります", "[Warn] Normal Iron=0, Colored Ingots=%d"), bpC.ironColored + srcC.ironColored), alsoChat)
		end

		AddLog("info", string.format(
			T("[既製] 空ベルト:%d/%d  毒-激:%d/%d  手裏剣:%d/%d (BP/箱)", "[Items] EmptyBelt:%d/%d  DPot:%d/%d  Shuri:%d/%d (BP/Box)"),
			bpC.emptyBelts, srcC.emptyBelts, bpC.deadlyPot, srcC.deadlyPot,
			bpC.shuriRaw + bpC.shuriDeadly, srcC.shuriRaw + srcC.shuriDeadly
		), alsoChat)
	end

	-- Diagnostic: if backpack has green poison potions (3850) that didn't match Deadly Poison, print their exact name/OPL once
	if bpC.deadlyPot == 0 then
		local bpItems = ScanContainer(bpId)
		for i = 1, #bpItems do
			local it = bpItems[i]
			if it.type == NBC.TYPE_POISON_POT then
				local opl = InspectItemOpl(it.id, true)
				local oTxt = (opl and opl.textLow and opl.textLow ~= "") and string.gsub(opl.textLow, "\n", " | ") or "nil"
				if #oTxt > 60 then oTxt = string.sub(oTxt, 1, 58) .. ".." end
				AddLog("warn", string.format("[DIAG_POT] #%d qty=%d name=%s opl=%s", it.id, it.quantity, tostring(it.name or ""), oTxt), alsoChat)
				break
			end
		end
	end
end

local function EnqueueMoveFromSrc(itemObjId, qty, label)
	local bpId = GetBackpackId()
	if bpId <= 0 or (tonumber(itemObjId) or 0) <= 0 then return false end
	local moveQty = math.max(1, math.floor(tonumber(qty) or 1))
	local Gate = Artemis and Artemis.ActionGate
	if Gate and Gate.Enqueue then
		return Gate.Enqueue("restock", "nbc_in_" .. tostring(itemObjId) .. "_" .. tostring(math.floor(NowSec() * 10)), function()
			if MoveItemToContainer then
				MoveItemToContainer(itemObjId, moveQty, bpId)
				return true
			end
			return false
		end, { label = label or "NBC素材補充" })
	elseif MoveItemToContainer then
		MoveItemToContainer(itemObjId, moveQty, bpId)
		return true
	end
	return false
end

local function EnqueueStoreToDest(itemObjId, mode)
	local destId = GetSavedDestBagId(mode)
	if destId <= 0 or (tonumber(itemObjId) or 0) <= 0 then return false end
	local lbl = (GetEffectiveMode(mode) == "fukiya") and "完成吹き矢収納" or "完成ベルト収納"
	local Gate = Artemis and Artemis.ActionGate
	if Gate and Gate.Enqueue then
		return Gate.Enqueue("organizer", "nbc_out_" .. tostring(itemObjId), function()
			if MoveItemToContainer then
				MoveItemToContainer(itemObjId, 1, destId)
				return true
			end
			return false
		end, { label = lbl })
	elseif MoveItemToContainer then
		MoveItemToContainer(itemObjId, 1, destId)
		return true
	end
	return false
end

-- Restocks missing materials/tools/pre-made items for ONE belt cycle (prevents overweight/125-item cap)
local function QueueRestockForOneBelt()
	local bpId  = GetBackpackId()
	local srcId = AutoDetectSourceBagId()
	if bpId <= 0 then
		NBC.Stop(T("バックパックを取得できません。", "Cannot resolve player backpack."), false)
		return "error"
	end
	if srcId <= 0 or not IsContainerOpen(srcId) then
		return "no_src"
	end

	local bpC  = CountContainerMaterials(bpId)
	local srcI = ScanContainer(srcId)
	local queued = 0

	local function pullStack(matchFn, needQty, lbl)
		if needQty <= 0 then return true end
		local remain = needQty
		for i = 1, #srcI do
			local it = srcI[i]
			if matchFn(it) and it.quantity > 0 then
				local take = math.min(remain, it.quantity)
				if EnqueueMoveFromSrc(it.id, take, lbl) then
					queued = queued + 1
					remain = remain - take
					if remain <= 0 then return true end
				end
			end
		end
		return (remain <= 0)
	end

	local function pullSingle(matchFn, lbl)
		for i = 1, #srcI do
			local it = srcI[i]
			if matchFn(it) then
				if EnqueueMoveFromSrc(it.id, 1, lbl) then
					queued = queued + 1
					return true
				end
			end
		end
		return false
	end

	local S_ = NBC.Settings
	local poisonsPerBelt = S_.optBatch10Mode and 1 or 5

	-- 1. Belt or Leather + Sewing Kit (always reuse empty belt already in backpack first)
	local needTinkerSupport = false
	if bpC.emptyBelts >= 1 then
		-- Backpack already has an empty belt ready for reuse
	elseif S_.optCraftBelt then
		if bpC.leather < 5 then
			pullStack(function(it) return NBC.TYPE_LEATHER_SET[it.type] == true end, 5 - bpC.leather, "皮補充")
		end
		if bpC.toolTailor < 1 then
			if not pullSingle(function(it) return NBC.TOOL_TAILOR_SET[it.type] == true end, "裁縫道具補充") then
				needTinkerSupport = true
			end
		end
	else
		if bpC.emptyBelts < 1 then
			pullSingle(function(it)
				if it.type ~= NBC.TYPE_BELT then return false end
				local opl = InspectItemOpl(it.id, false)
				return opl and (tonumber(opl.charges) or 0) == 0
			end, "空ベルト補充")
		end
	end

	-- 2. Shuriken or Iron Ingots + Smith Tool
	if S_.optCraftShuri then
		if bpC.iron < 25 then
			pullStack(function(it) return it.type == NBC.TYPE_IRON_INGOT and it.hue == 0 end, 25 - bpC.iron, "鉄補充")
		end
		if bpC.toolSmith < 1 then
			if not pullSingle(function(it) return NBC.TOOL_SMITH_SET[it.type] == true end, "鍛冶道具補充") then
				needTinkerSupport = true
			end
		end
	else
		local needShuri = S_.optApplyPoison and (bpC.shuriRaw < 5) or (bpC.shuriDeadly < 1)
		if needShuri then
			local pullCnt = 0
			for i = 1, #srcI do
				local it = srcI[i]
				if it.type == NBC.TYPE_SHURIKEN then
					local opl = InspectItemOpl(it.id, false)
					local isD = (opl and opl.isDeadly == true) or false
					if (not S_.optApplyPoison and isD) or (S_.optApplyPoison and not isD) then
						if EnqueueMoveFromSrc(it.id, 1, "手裏剣補充") then
							queued = queued + 1
							pullCnt = pullCnt + 1
							if pullCnt >= 5 then break end
						end
					end
				end
			end
		end
	end

	-- 3. Deadly Poison or Nightshade + Empty Bottles + Mortar
	if S_.optApplyPoison then
		-- Always prefer existing Deadly Poison already in backpack before pulling alchemy materials
		if bpC.deadlyPot >= poisonsPerBelt then
			-- Backpack already has enough Deadly Poison for this belt
		elseif S_.optCraftPoison then
			local wantNS = poisonsPerBelt * 24 -- Buffer ~3x for 47% success rate
			if bpC.nightshade < wantNS then
				pullStack(function(it) return it.type == NBC.TYPE_NIGHTSHADE end, wantNS - bpC.nightshade, "NS補充")
			end
			local wantBottles = math.max(2, poisonsPerBelt)
			if bpC.bottles < wantBottles then
				pullStack(function(it) return it.type == NBC.TYPE_EMPTY_BOTTLE end, wantBottles - bpC.bottles, "空き瓶補充")
			end
			if bpC.toolAlchemy < 1 then
				if not pullSingle(function(it) return NBC.TOOL_ALCHEMY_SET[it.type] == true end, "すり鉢補充") then
					needTinkerSupport = true
				end
			end
		else
			if bpC.deadlyPot < poisonsPerBelt then
				local needP = poisonsPerBelt - bpC.deadlyPot
				local got = 0
				for i = 1, #srcI do
					local it = srcI[i]
					if IsDeadlyPoisonPotionItem(it, false) then
						if EnqueueMoveFromSrc(it.id, 1, "毒-激補充") then
							queued = queued + 1
							got = got + 1
							if got >= needP then break end
						end
					end
				end
			end
		end
	end

	-- 4. If any crafting tool is missing in both backpack and container, prepare Tinker's Tool & Iron for auto-crafting tools
	if needTinkerSupport then
		if bpC.toolTinker < 1 then
			pullSingle(function(it) return NBC.TOOL_TINKER_SET[it.type] == true end, "細工道具補充")
		end
		if bpC.iron < 10 then
			pullStack(function(it) return it.type == NBC.TYPE_IRON_INGOT and it.hue == 0 end, 10 - bpC.iron, "細工用鉄補充")
		end
	end

	return queued > 0 and "queued" or "ready"
end

local TOOL_META_BY_KIND = {
	tool_tinker    = { set = NBC.TOOL_TINKER_SET,    iron = 2, nameJa = "細工道具",       nameEn = "Tinker's Tools" },
	tool_tailor    = { set = NBC.TOOL_TAILOR_SET,    iron = 2, nameJa = "裁縫道具",       nameEn = "Sewing Kit" },
	tool_alchemy   = { set = NBC.TOOL_ALCHEMY_SET,   iron = 3, nameJa = "乳鉢",           nameEn = "Mortar & Pestle" },
	tool_smith     = { set = NBC.TOOL_SMITH_SET,     iron = 1, nameJa = "トング",         nameEn = "Tongs" },
	tool_carpentry = { set = NBC.TOOL_CARPENTRY_SET, iron = 4, nameJa = "大工道具(鋸)",   nameEn = "Saw (Carpentry)" },
	tool_bowcraft  = { set = NBC.TOOL_BOWCRAFT_SET,  iron = 3, nameJa = "弓矢作成ツール", nameEn = "Fletcher's Tools" },
}

-- Fukiya phase-separated restock helpers (protects MultiMake=1 Fukiya Darts from over-consuming wood)
local function EnsureFukiyaWoodSpec(bpId, needQty)
	local R = NBC.Run
	local srcId = AutoDetectSourceBagId("fukiya")
	local srcOpen = (srcId > 0 and IsContainerOpen(srcId))
	local bpC  = CountContainerMaterials(bpId)
	local srcC = srcOpen and CountContainerMaterials(srcId) or EmptyMaterialCounts()
	local mode = math.floor(tonumber(NBC.Settings.fukiyaWoodMode) or 0)
	local spec = nil
	if mode >= 1 and mode <= #NBC.WOOD_TYPES then
		spec = NBC.WOOD_TYPES[mode]
	elseif R.fukiyaWoodSpec then
		local curBp  = (bpC.woodByHue[R.fukiyaWoodSpec.hue] or 0)
		local curSrc = (srcC.woodByHue[R.fukiyaWoodSpec.hue] or 0)
		if (curBp + curSrc) >= (tonumber(needQty) or 1) then
			spec = R.fukiyaWoodSpec
		end
	end
	if not spec then
		spec = ResolveFukiyaWoodSpec(bpC, srcC)
	end
	R.fukiyaWoodSpec = spec
	local bpQty  = (bpC.woodByHue[spec.hue] or 0)
	local srcQty = (srcC.woodByHue[spec.hue] or 0)
	return spec, bpQty, srcQty, srcId, srcOpen
end

local function QueueRestockFukiyaWood(bpId, targetBpQty, lbl)
	local spec, bpQty, srcQty, srcId, srcOpen = EnsureFukiyaWoodSpec(bpId, targetBpQty)
	if bpQty >= targetBpQty then
		return "ready", spec
	end
	if not srcOpen or srcQty <= 0 then
		return "no_wood", spec
	end
	local remain = math.min(targetBpQty - bpQty, srcQty)
	local srcI = ScanContainer(srcId)
	local queued = 0
	for i = 1, #srcI do
		local it = srcI[i]
		if NBC.TYPE_WOOD_SET[it.type] and it.hue == spec.hue and it.quantity > 0 then
			local take = math.min(remain, it.quantity)
			if EnqueueMoveFromSrc(it.id, take, lbl or "木材補充") then
				queued = queued + 1
				remain = remain - take
				if remain <= 0 then break end
			end
		end
	end
	return (queued > 0) and "queued" or "no_wood", spec
end

local function QueueRestockFukiyaPhase(bpId, phase)
	local srcId = AutoDetectSourceBagId("fukiya")
	if srcId <= 0 or not IsContainerOpen(srcId) then
		return "no_src"
	end
	local bpC  = CountContainerMaterials(bpId)
	local srcI = ScanContainer(srcId)
	local queued = 0
	local S_ = NBC.Settings

	local function pullStack(matchFn, needQty, lbl)
		if needQty <= 0 then return true end
		local remain = needQty
		for i = 1, #srcI do
			local it = srcI[i]
			if matchFn(it) and it.quantity > 0 then
				local take = math.min(remain, it.quantity)
				if EnqueueMoveFromSrc(it.id, take, lbl) then
					queued = queued + 1
					remain = remain - take
					if remain <= 0 then return true end
				end
			end
		end
		return (remain <= 0)
	end

	local function pullSingle(matchFn, lbl)
		for i = 1, #srcI do
			local it = srcI[i]
			if matchFn(it) then
				if EnqueueMoveFromSrc(it.id, 1, lbl) then
					queued = queued + 1
					return true
				end
			end
		end
		return false
	end

	if phase == "body" then
		if S_.fukiyaOptBody then
			if bpC.toolCarpentry < 1 then
				pullSingle(function(it) return NBC.TOOL_CARPENTRY_SET[it.type] == true end, "大工道具補充")
			end
		else
			if bpC.emptyFukiya < 1 then
				pullSingle(function(it)
					if not NBC.TYPE_FUKIYA_SET[it.type] then return false end
					local opl = InspectItemOpl(it.id, false)
					return opl and (tonumber(opl.charges) or 0) == 0
				end, "空吹き矢補充")
			end
		end
	elseif phase == "darts" then
		if S_.fukiyaOptDarts then
			if bpC.toolBowcraft < 1 then
				pullSingle(function(it) return NBC.TOOL_BOWCRAFT_SET[it.type] == true end, "弓矢作成ツール補充")
			end
		else
			local wantDeadly = (not S_.fukiyaOptApplyPoison)
			pullSingle(function(it)
				if it.type ~= NBC.TYPE_FUKIYA_DARTS then return false end
				local opl = InspectItemOpl(it.id, false)
				local isD = (opl and opl.isDeadly == true) or false
				return isD == wantDeadly
			end, "吹き矢の矢補充")
		end
	elseif phase == "poison" then
		if bpC.deadlyPot >= 1 then
			return "ready"
		elseif S_.fukiyaOptPoison then
			if bpC.nightshade < 24 then
				pullStack(function(it) return it.type == NBC.TYPE_NIGHTSHADE end, 24 - bpC.nightshade, "NS補充")
			end
			if bpC.bottles < 2 then
				pullStack(function(it) return it.type == NBC.TYPE_EMPTY_BOTTLE end, 2 - bpC.bottles, "空き瓶補充")
			end
			if bpC.toolAlchemy < 1 then
				pullSingle(function(it) return NBC.TOOL_ALCHEMY_SET[it.type] == true end, "すり鉢補充")
			end
		else
			pullSingle(function(it) return IsDeadlyPoisonPotionItem(it, false) end, "毒-激補充")
		end
	end

	return queued > 0 and "queued" or "ready"
end

-- Attempt to auto-craft a missing tool via Tinkering (automatically crafts backup Tinker's Tools first when only 1 left!)
local function TryStartCraftMissingTool(bpId, targetKind, returnState)
	local meta = TOOL_META_BY_KIND[targetKind]
	if not meta then return false end
	local R = NBC.Run
	local bpC = CountContainerMaterials(bpId)
	local srcId = AutoDetectSourceBagId()
	local srcOpen = (srcId > 0 and IsContainerOpen(srcId))
	local srcItems = srcOpen and ScanContainer(srcId) or {}

	-- Step 1: Ensure at least 1 Tinker's Tool in backpack (pull from source container if needed)
	local tinkerTool = FindToolInBackpack(NBC.TOOL_TINKER_SET)
	if not tinkerTool then
		if srcOpen then
			for i = 1, #srcItems do
				local it = srcItems[i]
				if NBC.TOOL_TINKER_SET[it.type] then
					if EnqueueMoveFromSrc(it.id, 1, "細工道具補充") then
						R.craftToolKind        = targetKind
						R.craftToolPendingKind = nil
						R.craftToolReturnState = returnState
						R.restockStartedAt     = NowSec()
						SetState("WAIT_RESTOCK_TOOL", T("細工道具を素材箱から補充中...", "Pulling Tinker's Tools from box..."), "", 0.5)
						return true
					end
				end
			end
		end
		return false
	end

	-- Step 2: Ensure enough Iron Ingots in backpack (pull from source container if needed)
	local needSpareTinker = (bpC.toolTinker <= 1 and targetKind ~= "tool_tinker")
	local needIron = meta.iron + (needSpareTinker and 2 or 0)
	if bpC.iron < needIron then
		if srcOpen then
			local remain = math.max(needIron, 10) - bpC.iron
			local pulled = 0
			for i = 1, #srcItems do
				local it = srcItems[i]
				if it.type == NBC.TYPE_IRON_INGOT and it.hue == 0 and it.quantity > 0 then
					local take = math.min(remain, it.quantity)
					if EnqueueMoveFromSrc(it.id, take, "細工用鉄補充") then
						pulled = pulled + take
						remain = remain - take
						if remain <= 0 then break end
					end
				end
			end
			if pulled > 0 then
				R.craftToolKind        = targetKind
				R.craftToolPendingKind = nil
				R.craftToolReturnState = returnState
				R.restockStartedAt     = NowSec()
				SetState("WAIT_RESTOCK_TOOL", T("細工用の鉄インゴットを補充中...", "Restocking Iron for Tinkering..."), "", 0.5)
				return true
			end
		end
		-- If we still have at least enough iron for the target tool itself, proceed without spare tinker
		if bpC.iron < meta.iron then
			return false
		end
		needSpareTinker = false
	end

	-- Step 3: If only 1 Tinker's Tool remains, craft a backup Tinker's Tool first so we never run out!
	local actualKind = needSpareTinker and "tool_tinker" or targetKind
	local actualMeta = TOOL_META_BY_KIND[actualKind]
	CloseActiveCraftGumps()
	R.craftToolKind        = actualKind
	R.craftToolPendingKind = needSpareTinker and targetKind or nil
	R.craftToolReturnState = returnState
	R.knownToolSnapshot    = SnapshotIdsOfType(bpId, function(it) return actualMeta.set[it.type] == true end)
	R.gumpCatTried         = {}
	R.gumpPageTried        = 0
	R.craftTries           = 0
	R.stepSubPhase         = 0
	R.lastCraftKind        = actualKind
	AddLog("info", string.format(T("[細工] 道具不足 ➔ %s を細工で作成します（鉄:%d / 細工道具:%d）", "[Tinker] Crafting missing %s via Tinkering (Iron:%d / TinkerTools:%d)"),
		T(actualMeta.nameJa, actualMeta.nameEn), bpC.iron, bpC.toolTinker), true)
	SafeUseItem(tinkerTool.id, "TINKER")
	SetState("CRAFT_TOOL", string.format(T("細工: %s を作成中...", "Tinkering: Crafting %s..."), T(actualMeta.nameJa, actualMeta.nameEn)), "", 1.35)
	return true
end

----------------------------------------------------------------
-- 9. Core Non-Blocking State Machine Tick (Artemis.Scheduler)
----------------------------------------------------------------
function NBC.OnTick(dt)
	local R = NBC.Run
	local now = NowSec()

	-- Passive inventory preview refresh while window is open and idle
	if not R.active then
		if DoesWindowNameExist(NBC.WIN_NAME) and WindowGetShowing(NBC.WIN_NAME) and (now - R.lastInvScanAt) >= 1.5 then
			R.lastInvScanAt = now
			if UpdateUI then pcall(UpdateUI) end
		end
		return
	end

	-- Safety Guard 1: WarMode abort
	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode == true then
		NBC.Stop(T("戦闘態勢（WARモード）になったため安全停止しました。", "Stopped safely: entered War Mode."), false)
		return
	end

	-- Keep C++ Runner Macro Reserve Gate alive across long runs
	NBC.KeepRunnerMacroAlive()

	-- Safety Guard 2: Player moved too far away (> 2 tiles from start)
	if WindowData and WindowData.PlayerLocation and R.startPlayerX and R.startPlayerY then
		local px = tonumber(WindowData.PlayerLocation.xCord) or R.startPlayerX
		local py = tonumber(WindowData.PlayerLocation.yCord) or R.startPlayerY
		if math.abs(px - R.startPlayerX) > 3 or math.abs(py - R.startPlayerY) > 3 then
			NBC.Stop(T("キャラクターが移動したため安全停止しました。", "Stopped safely: character moved."), false)
			return
		end
	end

	-- Throttle UI refresh
	if (now - R.lastUiRefreshAt) >= 0.45 then
		R.lastUiRefreshAt = now
		if UpdateUI then pcall(UpdateUI) end
	end

	if now < R.waitUntil then
		return
	end

	local S_   = NBC.Settings
	local bpId = GetBackpackId()
	local Gate = Artemis and Artemis.ActionGate

	-- === STATE: PREP_CONTAINERS ===
	if R.state == "PREP_CONTAINERS" then
		-- Wait briefly (max 0.6s) for C++ Runner Macro Step 1 (OnMacroArmed) to confirm
		if (tonumber(R.macroIdx) or 0) > 0 and not R.macroArmed and (now - R.stateEnteredAt) < 0.65 then
			R.waitUntil = now + 0.1
			return
		end
		local srcId = AutoDetectSourceBagId()
		if srcId > 0 and (not IsContainerOpen(srcId) or not IsContainerLoaded(srcId)) then
			if R.stepSubPhase == 0 or R.stepSubPhase == 4 then
				if RegisterWindowData and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow.Type then
					if WindowData.ContainerWindow[srcId] == nil then
						pcall(RegisterWindowData, WindowData.ContainerWindow.Type, srcId)
						NBC._RegisteredContainers = NBC._RegisteredContainers or {}
						NBC._RegisteredContainers[srcId] = true
					end
				end
				if not IsContainerLoaded(srcId) then
					AddLog("info", string.format(T("[箱] 素材コンテナ開封試行 #%d (%d回目)", "[Box] Opening source container #%d (try %d)"), srcId, (R.stepSubPhase == 0) and 1 or 2), false)
					SafeUseItem(srcId, "SRC_BOX")
				end
			end
			if not IsContainerLoaded(srcId) then
				R.stepSubPhase = (tonumber(R.stepSubPhase) or 0) + 1
				if R.stepSubPhase <= 8 then
					R.statusText = T("素材コンテナを開いています...", "Opening source container...")
					R.detailText = string.format("#%d (%d/8)", srcId, R.stepSubPhase)
					R.waitUntil = now + 0.55
					return
				else
					-- Do not hard-abort if backpack already has materials; warn and continue to CHECK_RESTOCK
					AddLog("warn", string.format(T("[箱] 素材コンテナ #%d が未開放のままのため、バックパック内素材で続行します", "[Box] Source container #%d still closed; continuing with backpack stock"), srcId), true)
				end
			end
		end

		local destId = GetSavedDestBagId()
		if destId > 0 and not IsContainerOpen(destId) then
			if R.stepSubPhase < 10 then
				R.stepSubPhase = 10
				if UserActionUseItem then
					AddLog("info", string.format(T("[箱] 完成品コンテナ開封試行 #%d", "[Box] Opening output container #%d"), destId), false)
					SafeUseItem(destId, "DEST_BOX")
				end
				R.statusText = T("完成品コンテナを開いています...", "Opening output container...")
				R.detailText = string.format("#%d", destId)
				R.waitUntil = now + 1.2
				return
			elseif R.stepSubPhase < 13 then
				R.stepSubPhase = R.stepSubPhase + 1
				R.waitUntil = now + 0.55
				return
			end
		end

		R.stepSubPhase = 0
		if R.activeMode == "fukiya" then
			SetState("FUKIYA_NEED_BODY", T("吹き矢本体を準備中...", "Preparing Fukiya..."), string.format("%d / %d", R.beltDone + 1, R.beltTarget), 0.1)
		else
			SetState("CHECK_RESTOCK", T("素材チェック・補充中...", "Checking & restocking materials..."), string.format("%d / %d", R.beltDone + 1, R.beltTarget), 0.1)
		end
		return
	end

	-- ================================================================
	-- FUKIYA PIPELINE: Carpentry -> Bowcraft (10ch) -> Merge/Unload -> Deadly Poison -> Reload -> Store
	-- ================================================================
	if R.state == "WAIT_RESTOCK_FUKIYA" then
		if Gate and Gate.IsBusy and Gate.IsBusy() then
			if (now - R.restockStartedAt) > 45.0 then
				NBC.Stop(T("吹き矢素材の補充がタイムアウトしました。", "Fukiya material restock timed out."), false)
				return
			end
			R.waitUntil = now + 0.35
			return
		end
		InvalidateOplCache(nil)
		local retState = R.fukiyaRestockReturnState or "FUKIYA_NEED_BODY"
		SetState(retState, T("補充完了 ➔ 吹き矢工程再開", "Restock done -> Resuming Fukiya step"), "", 0.35)
		return
	end

	if R.state == "FUKIYA_NEED_BODY" then
		if Gate and Gate.IsBusy and Gate.IsBusy() then
			R.waitUntil = now + 0.3
			return
		end
		if R.workFukiyaId > 0 then
			local exists = FindItemInContainer(bpId, function(it) return it.id == R.workFukiyaId end)
			if not exists then R.workFukiyaId = 0 end
		end

		if R.workFukiyaId == 0 then
			local existingFk = FindEmptyFukiyaInContainer(bpId, nil, true)
			if existingFk then
				R.workFukiyaId = existingFk.id
				AddLog("ok", string.format(T("[吹き矢] バックパック内の空吹き矢(#%d)を使用", "[Fukiya] Reusing empty backpack Fukiya (#%d)"), existingFk.id), false)
			elseif not S_.fukiyaOptBody then
				local res = QueueRestockFukiyaPhase(bpId, "body")
				if res == "queued" then
					R.fukiyaRestockReturnState = "FUKIYA_NEED_BODY"
					R.restockStartedAt = now
					SetState("WAIT_RESTOCK_FUKIYA", T("素材箱から空の吹き矢を補充中...", "Pulling empty Fukiya from container..."), "", 0.5)
					return
				end
				NBC.Stop(T("バックパック・素材箱に空の吹き矢がありません。", "No empty Fukiya found."), false)
				return
			else
				-- Step 1: Ensure target wood >= 8 in backpack (pull exact 8 - bpWood; never over-pull!)
				local spec, bpWood, srcWood = EnsureFukiyaWoodSpec(bpId, 8)
				if bpWood < 8 then
					if (bpWood + srcWood) < 8 then
						NBC.Stop(string.format(T("木材（%s）が不足しています（吹き矢本体に8必要、在庫:%d）。", "Out of %s wood (need 8 for Fukiya, stock:%d)."),
							T(spec.nameJa, spec.nameEn), bpWood + srcWood), false)
						return
					end
					local wRes = QueueRestockFukiyaWood(bpId, 8, "吹き矢用木材補充")
					if wRes == "queued" then
						R.fukiyaRestockReturnState = "FUKIYA_NEED_BODY"
						R.restockStartedAt = now
						SetState("WAIT_RESTOCK_FUKIYA", string.format(T("吹き矢用の木材(%s)を補充中...", "Pulling %s wood for Fukiya..."), T(spec.nameJa, spec.nameEn)), "", 0.5)
						return
					end
					NBC.Stop(string.format(T("木材（%s）を補充できませんでした。", "Failed to restock %s wood."), T(spec.nameJa, spec.nameEn)), false)
					return
				end

				-- Step 2: Ensure Carpentry tool (pull from source box or auto-craft via Tinkering)
				local tool = FindToolInBackpack(NBC.TOOL_CARPENTRY_SET)
				if not tool then
					local tRes = QueueRestockFukiyaPhase(bpId, "body")
					if tRes == "queued" then
						R.fukiyaRestockReturnState = "FUKIYA_NEED_BODY"
						R.restockStartedAt = now
						SetState("WAIT_RESTOCK_FUKIYA", T("大工道具を補充中...", "Restocking Carpentry tool..."), "", 0.5)
						return
					end
					if TryStartCraftMissingTool(bpId, "tool_carpentry", "FUKIYA_NEED_BODY") then
						return
					end
					NBC.Stop(T("大工道具（ノコギリ等）が見つかりません（細工道具と鉄があれば細工で作成します）。", "No Carpentry tool found (keep Tinker's Tools & Iron to craft via Tinkering)."), false)
					return
				end

				R.knownFukiyaSnapshot = SnapshotIdsOfType(bpId, function(it) return NBC.TYPE_FUKIYA_SET[it.type] == true end)
				R.gumpCatTried = {}
				R.gumpPageTried = 0
				R.markToggleTries = 0
				R.woodSelectTries = 0
				R.craftTries = 0
				R.stepSubPhase = 0
				R.lastCraftKind = "fukiya"
				AddLog("info", string.format(T("[大工] 道具使用 #%d / 木材(%s)=%d", "[Carpentry] Use tool #%d / Wood(%s)=%d"),
					tool.id, T(spec.nameJa, spec.nameEn), bpWood), false)
				SafeUseItem(tool.id, "CARPENTRY")
				SetState("FUKIYA_CRAFT_BODY", T("大工: 吹き矢を作成中...", "Carpentry: Crafting Fukiya..."), T("大工ガンプ応答待ち", "Waiting for Carpentry menu"), 1.35)
				return
			end
		end

		SetState("FUKIYA_DART_CHECK", T("吹き矢の矢・毒塗り工程へ移行...", "Moving to Fukiya Darts & Poisoning..."), "", 0.15)
		return
	end

	if R.state == "FUKIYA_CRAFT_BODY" then
		local newFk = FindEmptyFukiyaInContainer(bpId, R.knownFukiyaSnapshot, true)
		if newFk then
			R.workFukiyaId = newFk.id
			AddLog("ok", string.format(T("[大工成功] 新規吹き矢検出 #%d", "[Carpentry OK] Crafted Fukiya #%d"), newFk.id), false)
			CloseActiveCraftGumps()
			SetState("FUKIYA_DART_CHECK", T("吹き矢完成！矢作成・毒塗り工程へ", "Fukiya crafted! Moving to Darts..."), "", 0.35)
			return
		end

		-- If carpentry failed and wood dropped below 8, top up back to 8 before retrying
		if R.craftTries > 0 and R.fukiyaWoodSpec then
			local bpC = CountContainerMaterials(bpId)
			if (bpC.woodByHue[R.fukiyaWoodSpec.hue] or 0) < 8 then
				CloseActiveCraftGumps()
				SetState("FUKIYA_NEED_BODY", T("大工失敗により木材を再補充中...", "Topping up wood after carpentry fail..."), "", 0.25)
				return
			end
		end

		if (now - R.stateEnteredAt) > 25.0 then
			DumpOpenGumpsToLog("FUKIYA_CRAFT_BODY_TIMEOUT", true)
			NBC.Stop(T("大工ガンプで吹き矢の作成がタイムアウトしました。", "Timed out crafting Fukiya."), false)
			return
		end

		local act = DriveCraftGumpForRecipe("fukiya")
		if act == "no_gump" then
			local tool = FindToolInBackpack(NBC.TOOL_CARPENTRY_SET)
			if not tool then
				if TryStartCraftMissingTool(bpId, "tool_carpentry", "FUKIYA_NEED_BODY") then
					return
				end
				NBC.Stop(T("大工道具が壊れたか見つかりません。", "Carpentry tool broken or missing."), false)
				return
			end
			R.stepSubPhase = (tonumber(R.stepSubPhase) or 0) + 1
			if R.stepSubPhase == 1 then
				DumpOpenGumpsToLog("CARPENTRY_NOGUMP", true)
			end
			AddLog("warn", string.format(T("[大工] ガンプ未検出 ➔ 道具再使用 #%d", "[Carpentry] Gump not open -> reuse tool #%d"), tool.id), false)
			SafeUseItem(tool.id, "CARPENTRY_RETRY")
			R.waitUntil = now + 2.2
		elseif act == "pressed_nav" then
			R.stepSubPhase = 0
			R.waitUntil = now + 0.85
		elseif act == "pressed_make" then
			R.stepSubPhase = 0
			R.craftTries = R.craftTries + 1
			R.detailText = string.format(T("大工試行 %d 回目", "Carpentry attempt #%d"), R.craftTries)
			R.waitUntil = now + 1.65
		else
			DumpOpenGumpsToLog("FUKIYA_CRAFT_BODY_NOTFOUND", true)
			R.waitUntil = now + 1.2
		end
		return
	end

	if R.state == "FUKIYA_DART_CHECK" then
		local fkOpl = InspectItemOpl(R.workFukiyaId, true)
		local fkCh  = (fkOpl and tonumber(fkOpl.charges)) or 0
		local fkD   = (fkOpl and fkOpl.isDeadly == true) or false

		-- Already 10ch Deadly Poisoned inside Fukiya -> DONE!
		if fkCh >= 10 and (fkD or not S_.fukiyaOptApplyPoison) then
			SetState("FUKIYA_STORE_FINISHED", T("毒吹き矢1本完成！仕上げ処理中...", "Poison Fukiya complete! Finalizing..."), "", 0.25)
			return
		end

		-- If exact 10ch Deadly Poisoned darts already in BP and Fukiya is empty -> reload directly!
		local readyDeadly10 = FindDartsInContainer(bpId, true, 10, 10, nil, true)
		if readyDeadly10 and fkCh == 0 then
			R.workDartId = readyDeadly10.item.id
			R.loadRetries = 0
			R.preLoadFukiyaCh = fkCh
			SetState("FUKIYA_LOAD_FINAL", T("猛毒 10ch 矢を吹き矢へ装填中...", "Loading poisoned 10ch darts into Fukiya..."), "", 0.15)
			return
		end

		-- If exact 10ch unpoisoned darts already in BP and Fukiya is empty -> go straight to Poisoning (or Load if apply OFF)
		local readyRaw10 = FindDartsInContainer(bpId, false, 10, 10, nil, true)
		if readyRaw10 and fkCh == 0 then
			R.workDartId = readyRaw10.item.id
			if S_.fukiyaOptApplyPoison then
				SetState("NEED_POISON", T("10ch 矢準備完了 ➔ 毒-激を確保中...", "10ch Darts ready -> Getting Deadly Poison..."), "", 0.15)
			else
				R.loadRetries = 0
				R.preLoadFukiyaCh = fkCh
				SetState("FUKIYA_LOAD_FINAL", T("10ch 矢を吹き矢へ装填中...", "Loading 10ch darts into Fukiya..."), "", 0.15)
			end
			return
		end

		-- If Fukiya has reached 10ch (unpoisoned) -> UNLOAD into exact 10ch dart stack!
		if fkCh >= 10 then
			R.knownDartSnapshot = SnapshotIdsOfType(bpId, function(it) return it.type == NBC.TYPE_FUKIYA_DARTS end)
			R.unloadRetries = 0
			SetState("FUKIYA_UNLOAD_10", T("吹き矢から 10ch 矢を取り出し中...", "Unloading 10ch dart stack from Fukiya..."), "", 0.15)
			return
		end

		-- If BP has any unpoisoned darts (<10ch or >10ch e.g. 50ch), load into Fukiya to merge/split to 10ch!
		local rawDart = FindDartsInContainer(bpId, false, 1, nil, nil, true)
		if rawDart then
			R.workDartId = rawDart.item.id
			R.loadRetries = 0
			R.preLoadFukiyaCh = fkCh
			SetState("FUKIYA_LOAD_MERGE", T("吹き矢の矢を装填して 10ch に調整中...", "Loading darts into Fukiya to prepare 10ch..."), string.format(T("現在 %d / 10 チャージ", "Current %d / 10 charges"), fkCh), 0.1)
			return
		end

		-- Need to craft or restock darts
		if not S_.fukiyaOptDarts then
			local res = QueueRestockFukiyaPhase(bpId, "darts")
			if res == "queued" then
				R.fukiyaRestockReturnState = "FUKIYA_DART_CHECK"
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_FUKIYA", T("素材箱から吹き矢の矢を補充中...", "Pulling Fukiya Darts from container..."), "", 0.5)
				return
			end
			NBC.Stop(T("吹き矢の矢が不足しています（矢作成がOFFのため停止）。", "Out of Fukiya Darts (Craft Darts is OFF)."), false)
			return
		end

		-- Strict MultiMake=1 wood control: pull ONLY exact (10 - fkCh) wood into backpack!
		local needWood = math.max(1, 10 - fkCh)
		local spec, bpWood, srcWood = EnsureFukiyaWoodSpec(bpId, needWood)
		if bpWood < needWood then
			if (bpWood + srcWood) < needWood then
				NBC.Stop(string.format(T("木材（%s）が不足しています（矢%d本に必要、在庫:%d）。", "Out of %s wood (need %d for darts, stock:%d)."),
					T(spec.nameJa, spec.nameEn), needWood, bpWood + srcWood), false)
				return
			end
			local wRes = QueueRestockFukiyaWood(bpId, needWood, "矢用木材補充")
			if wRes == "queued" then
				R.fukiyaRestockReturnState = "FUKIYA_DART_CHECK"
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_FUKIYA", string.format(T("吹き矢の矢用に木材(%s) %d枚を補充中...", "Pulling %d %s wood for darts..."), needWood - bpWood, T(spec.nameJa, spec.nameEn)), "", 0.5)
				return
			end
			NBC.Stop(string.format(T("矢用の木材（%s）を補充できませんでした。", "Failed to restock %s wood for darts."), T(spec.nameJa, spec.nameEn)), false)
			return
		end

		local tool = FindToolInBackpack(NBC.TOOL_BOWCRAFT_SET)
		if not tool then
			local tRes = QueueRestockFukiyaPhase(bpId, "darts")
			if tRes == "queued" then
				R.fukiyaRestockReturnState = "FUKIYA_DART_CHECK"
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_FUKIYA", T("弓矢作成ツールを補充中...", "Restocking Fletcher's Tools..."), "", 0.5)
				return
			end
			if TryStartCraftMissingTool(bpId, "tool_bowcraft", "FUKIYA_DART_CHECK") then
				return
			end
			NBC.Stop(T("弓矢作成ツール（Fletcher's Tools）が見つかりません（細工道具と鉄があれば細工で作成します）。", "No Fletcher's Tools found (keep Tinker's Tools & Iron to craft via Tinkering)."), false)
			return
		end

		R.knownDartSnapshot = SnapshotIdsOfType(bpId, function(it) return it.type == NBC.TYPE_FUKIYA_DARTS end)
		R.gumpCatTried = {}
		R.gumpPageTried = 0
		R.woodSelectTries = 0
		R.craftTries = 0
		R.stepSubPhase = 0
		R.lastCraftKind = "fukiya_darts"
		AddLog("info", string.format(T("[弓矢] ツール使用 #%d / 木材(%s)=%d", "[Bowcraft] Use tool #%d / Wood(%s)=%d"),
			tool.id, T(spec.nameJa, spec.nameEn), bpWood), false)
		SafeUseItem(tool.id, "BOWCRAFT")
		SetState("FUKIYA_CRAFT_DARTS", T("弓矢作成: 吹き矢の矢を作成中...", "Bowcraft: Crafting Fukiya Darts..."), string.format(T("木材 %d枚 ➔ 矢 %d本", "%d wood -> %d darts"), bpWood, bpWood), 1.35)
		return
	end

	if R.state == "FUKIYA_CRAFT_DARTS" then
		local newDart = FindDartsInContainer(bpId, false, 1, nil, R.knownDartSnapshot, true)
		if newDart then
			R.workDartId = newDart.item.id
			AddLog("ok", string.format(T("[弓矢成功] 吹き矢の矢を作成 #%d (%dch)", "[Bowcraft OK] Crafted Fukiya Darts #%d (%dch)"), newDart.item.id, tonumber(newDart.charges) or 0), false)
			CloseActiveCraftGumps()
			SetState("FUKIYA_DART_CHECK", T("吹き矢の矢を作成！次工程へ...", "Fukiya Darts crafted! Next step..."), "", 0.25)
			return
		end

		if R.craftTries > 0 and R.fukiyaWoodSpec then
			local bpC = CountContainerMaterials(bpId)
			if (bpC.woodByHue[R.fukiyaWoodSpec.hue] or 0) < 1 then
				CloseActiveCraftGumps()
				SetState("FUKIYA_DART_CHECK", T("木材消費検出 ➔ 矢・木材を再確認中...", "Wood depleted -> Re-checking darts/wood..."), "", 0.25)
				return
			end
		end

		if (now - R.stateEnteredAt) > 25.0 then
			DumpOpenGumpsToLog("FUKIYA_CRAFT_DARTS_TIMEOUT", true)
			NBC.Stop(T("弓矢作成ガンプで吹き矢の矢の作成がタイムアウトしました。", "Timed out crafting Fukiya Darts."), false)
			return
		end

		local act = DriveCraftGumpForRecipe("fukiya_darts")
		if act == "no_gump" then
			local tool = FindToolInBackpack(NBC.TOOL_BOWCRAFT_SET)
			if not tool then
				if TryStartCraftMissingTool(bpId, "tool_bowcraft", "FUKIYA_DART_CHECK") then
					return
				end
				NBC.Stop(T("弓矢作成ツールが壊れたか見つかりません。", "Fletcher's Tools broken or missing."), false)
				return
			end
			R.stepSubPhase = (tonumber(R.stepSubPhase) or 0) + 1
			if R.stepSubPhase == 1 then
				DumpOpenGumpsToLog("BOWCRAFT_NOGUMP", true)
			end
			AddLog("warn", string.format(T("[弓矢] ガンプ未検出 ➔ ツール再使用 #%d", "[Bowcraft] Gump not open -> reuse tool #%d"), tool.id), false)
			SafeUseItem(tool.id, "BOWCRAFT_RETRY")
			R.waitUntil = now + 2.2
		elseif act == "pressed_nav" then
			R.stepSubPhase = 0
			R.waitUntil = now + 0.85
		elseif act == "pressed_make" then
			R.stepSubPhase = 0
			R.craftTries = R.craftTries + 1
			R.detailText = string.format(T("弓矢作成試行 %d 回目", "Bowcraft attempt #%d"), R.craftTries)
			R.waitUntil = now + 1.65
		else
			DumpOpenGumpsToLog("FUKIYA_CRAFT_DARTS_NOTFOUND", true)
			R.waitUntil = now + 1.2
		end
		return
	end

	if R.state == "FUKIYA_LOAD_MERGE" then
		InvalidateOplCache(R.workFukiyaId)
		local fkOpl = InspectItemOpl(R.workFukiyaId, true)
		local fkCh  = (fkOpl and tonumber(fkOpl.charges)) or 0
		local exists = FindItemInContainer(bpId, function(it) return it.id == R.workDartId end)
		-- Note: loading from >10ch dart stack leaves remainder in backpack, so also detect completion via fkCh increase!
		if (fkCh > (tonumber(R.preLoadFukiyaCh) or 0)) or (not exists) then
			InvalidateOplCache(R.workFukiyaId)
			SetState("FUKIYA_DART_CHECK", T("吹き矢へ装填完了！次を確認中...", "Loaded darts into Fukiya! Checking..."), "", 0.45)
			return
		end
		if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
			AddLog("info", string.format("[FUKIYA_LOAD_T] Target Dart=#%d -> Fukiya=#%d", tonumber(R.workDartId) or 0, tonumber(R.workFukiyaId) or 0), false)
			if HandleSingleLeftClkTarget then
				pcall(HandleSingleLeftClkTarget, R.workDartId)
			end
			R.waitUntil = now + 1.15
			return
		end
		if R.loadRetries >= 5 then
			NBC.Stop(T("吹き矢への矢装填（Load）に失敗しました。", "Failed to load darts into Fukiya."), false)
			return
		end
		R.loadRetries = R.loadRetries + 1
		RequestFukiyaLoad(R.workFukiyaId, R.loadRetries)
		R.waitUntil = now + 0.85
		return
	end

	if R.state == "FUKIYA_UNLOAD_10" then
		InvalidateOplCache(R.workFukiyaId)
		local fkOpl = InspectItemOpl(R.workFukiyaId, true)
		local fkCh  = (fkOpl and tonumber(fkOpl.charges)) or 0
		if fkCh == 0 then
			-- Strictly track ONLY the newly unloaded exact 10ch unpoisoned dart stack!
			local unloaded = FindDartsInContainer(bpId, false, 10, 10, R.knownDartSnapshot, true)
				or FindDartsInContainer(bpId, false, 10, 10, nil, true)
			if unloaded then
				R.workDartId = unloaded.item.id
				if S_.fukiyaOptApplyPoison then
					SetState("NEED_POISON", T("10ch 矢を取り出し完了！毒-激を準備中...", "Unloaded 10ch darts! Preparing Deadly Poison..."), "", 0.25)
				else
					R.loadRetries = 0
					R.preLoadFukiyaCh = 0
					SetState("FUKIYA_LOAD_FINAL", T("10ch 矢を再装填中...", "Reloading 10ch darts..."), "", 0.25)
				end
				return
			end
		end
		if R.unloadRetries >= 4 then
			NBC.Stop(T("吹き矢からの矢取り出し（Unload）に失敗しました。", "Failed to Unload darts from Fukiya."), false)
			return
		end
		R.unloadRetries = R.unloadRetries + 1
		RequestFukiyaUnload(R.workFukiyaId, R.unloadRetries)
		R.waitUntil = now + 1.0
		return
	end

	if R.state == "FUKIYA_LOAD_FINAL" then
		InvalidateOplCache(R.workFukiyaId)
		local fkOpl = InspectItemOpl(R.workFukiyaId, true)
		local fkCh  = (fkOpl and tonumber(fkOpl.charges)) or 0
		local exists = FindItemInContainer(bpId, function(it) return it.id == R.workDartId end)
		if fkCh >= 10 or (not exists) then
			InvalidateOplCache(R.workFukiyaId)
			SetState("FUKIYA_STORE_FINISHED", T("猛毒 10ch 吹き矢装填完了！仕上げ処理中...", "10ch Deadly Darts loaded! Finalizing..."), "", 0.5)
			return
		end
		if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
			AddLog("info", string.format("[FUKIYA_LOAD_FINAL_T] Target Dart=#%d -> Fukiya=#%d", tonumber(R.workDartId) or 0, tonumber(R.workFukiyaId) or 0), false)
			if HandleSingleLeftClkTarget then
				pcall(HandleSingleLeftClkTarget, R.workDartId)
			end
			R.waitUntil = now + 1.15
			return
		end
		if R.loadRetries >= 5 then
			NBC.Stop(T("毒済み矢の吹き矢装填に失敗しました。", "Failed to load poisoned darts into Fukiya."), false)
			return
		end
		R.loadRetries = R.loadRetries + 1
		RequestFukiyaLoad(R.workFukiyaId, R.loadRetries)
		R.waitUntil = now + 0.85
		return
	end

	if R.state == "FUKIYA_STORE_FINISHED" then
		local fkId = R.workFukiyaId
		if fkId > 0 then
			R.finishedFukiyaIds[fkId] = true
			local destId = GetSavedDestBagId("fukiya")
			if destId > 0 and destId ~= bpId and IsContainerOpen(destId) then
				EnqueueStoreToDest(fkId, "fukiya")
			end
		end
		R.beltDone     = R.beltDone + 1
		R.workFukiyaId = 0
		R.workDartId   = 0
		R.workPoisonId = 0

		local itemSec  = math.max(0, now - (tonumber(R.beltStartedAt) or tonumber(R.runStartedAt) or now))
		local totalSec = math.max(0, now - (tonumber(R.runStartedAt) or now))
		local avgSec   = totalSec / math.max(1, R.beltDone)
		R.totalElapsedSec = totalSec
		AddLog("ok", string.format(
			T("[完成 %d/%d] 毒吹き矢1本作成時間: %.1f秒 (累計 %s / 平均 %.1f秒)", "[Done %d/%d] Fukiya time: %.1fs (Total %s / Avg %.1fs)"),
			R.beltDone, R.beltTarget, itemSec, FormatDuration(totalSec), avgSec
		), true)

		if R.beltDone >= R.beltTarget then
			NBC.Stop(string.format(
				T("毒吹き矢（Deadly Poison）%d 本の作成が完了しました！（合計 %s / 1本平均 %.1f秒）", "Finished crafting %d Deadly-Poisoned Fukiya(s)! (Total %s / Avg %.1fs)"),
				R.beltDone, FormatDuration(totalSec), avgSec
			), true)
			return
		end
		R.beltStartedAt = now
		SetState("FUKIYA_NEED_BODY", string.format(T("%d / %d 本目完了 ➔ 次の吹き矢へ", "Completed %d / %d -> Starting next Fukiya"), R.beltDone, R.beltTarget), "", 0.8)
		return
	end

	-- === STATE: CHECK_RESTOCK ===
	if R.state == "CHECK_RESTOCK" then
		if Gate and Gate.IsBusy and Gate.IsBusy() then
			R.waitUntil = now + 0.3
			return
		end
		local res = QueueRestockForOneBelt()
		if res == "error" then return end
		if res == "queued" then
			R.restockStartedAt = now
			SetState("WAIT_RESTOCK", T("素材コンテナから補充中...", "Pulling materials from container..."), T("ActionGate 経由で安全移動中", "Safe ActionGate transfer"), 0.5)
			return
		end
		SetState("NEED_BELT", T("忍者ベルトを準備中...", "Preparing Ninja Belt..."), string.format("%d / %d", R.beltDone + 1, R.beltTarget), 0.1)
		return
	end

	-- === STATE: WAIT_RESTOCK ===
	if R.state == "WAIT_RESTOCK" then
		if Gate and Gate.IsBusy and Gate.IsBusy() then
			if (now - R.restockStartedAt) > 45.0 then
				NBC.Stop(T("素材補充がタイムアウトしました。", "Material restock timed out."), false)
				return
			end
			R.waitUntil = now + 0.35
			return
		end
		InvalidateOplCache(nil)
		SetState("NEED_BELT", T("忍者ベルトを準備中...", "Preparing Ninja Belt..."), string.format("%d / %d", R.beltDone + 1, R.beltTarget), 0.35)
		return
	end

	-- === STATE: WAIT_RESTOCK_TOOL ===
	if R.state == "WAIT_RESTOCK_TOOL" then
		if Gate and Gate.IsBusy and Gate.IsBusy() then
			R.waitUntil = now + 0.35
			return
		end
		InvalidateOplCache(nil)
		local targetKind = R.craftToolKind
		local retState   = R.craftToolReturnState or "NEED_BELT"
		if targetKind and TryStartCraftMissingTool(bpId, targetKind, retState) then
			return
		end
		SetState(retState, T("補充完了 ➔ 工程再開", "Restock done -> Resuming..."), "", 0.3)
		return
	end

	-- === STATE: CRAFT_TOOL (Auto-craft missing Tinker's Tools / Sewing Kit / Mortar / Tongs via Tinkering) ===
	if R.state == "CRAFT_TOOL" then
		local tKind = R.craftToolKind or "tool_tailor"
		local meta  = TOOL_META_BY_KIND[tKind]
		if not meta then
			SetState(R.craftToolReturnState or "NEED_BELT", T("細工工程を終了", "Finished Tinkering step"), "", 0.25)
			return
		end
		local newTool = FindItemInContainer(bpId, function(it)
			return meta.set[it.type] == true and not (R.knownToolSnapshot and R.knownToolSnapshot[it.id])
		end)
		if newTool then
			AddLog("ok", string.format(T("[細工成功] %s を作成しました (#%d)", "[Tinker OK] Crafted %s (#%d)"), T(meta.nameJa, meta.nameEn), newTool.id), true)
			if R.craftToolPendingKind and TOOL_META_BY_KIND[R.craftToolPendingKind] then
				local nextKind = R.craftToolPendingKind
				local nextMeta = TOOL_META_BY_KIND[nextKind]
				R.craftToolKind        = nextKind
				R.craftToolPendingKind = nil
				R.knownToolSnapshot    = SnapshotIdsOfType(bpId, function(it) return nextMeta.set[it.type] == true end)
				R.gumpCatTried         = {}
				R.gumpPageTried        = 0
				R.craftTries           = 0
				R.stepSubPhase         = 0
				R.lastCraftKind        = nextKind
				SetState("CRAFT_TOOL", string.format(T("細工: %s を作成中...", "Tinkering: Crafting %s..."), T(nextMeta.nameJa, nextMeta.nameEn)), "", 0.45)
				return
			end
			CloseActiveCraftGumps()
			local retState = R.craftToolReturnState or "NEED_BELT"
			R.craftToolKind        = nil
			R.craftToolPendingKind = nil
			R.craftToolReturnState = nil
			SetState(retState, string.format(T("%s 準備完了 ➔ 工程再開", "%s ready -> Resuming..."), T(meta.nameJa, meta.nameEn)), "", 0.35)
			return
		end

		if (now - R.stateEnteredAt) > 30.0 then
			DumpOpenGumpsToLog("CRAFT_TOOL_TIMEOUT", true)
			NBC.Stop(string.format(T("細工ガンプで %s の作成がタイムアウトしました。", "Timed out Tinkering %s."), T(meta.nameJa, meta.nameEn)), false)
			return
		end

		local act = DriveCraftGumpForRecipe(tKind)
		if act == "no_gump" then
			local tinkerTool = FindToolInBackpack(NBC.TOOL_TINKER_SET)
			if not tinkerTool then
				NBC.Stop(T("細工道具が壊れたか見つかりません。", "Tinker's Tools broken or missing."), false)
				return
			end
			R.stepSubPhase = (tonumber(R.stepSubPhase) or 0) + 1
			if R.stepSubPhase == 1 then
				DumpOpenGumpsToLog("TINKER_NOGUMP", true)
			end
			AddLog("warn", string.format(T("[細工] ガンプ未検出 ➔ 細工道具再使用 #%d", "[Tinker] Gump not open -> reuse tinker tool #%d"), tinkerTool.id), false)
			SafeUseItem(tinkerTool.id, "TINKER_RETRY")
			R.waitUntil = now + 2.2
		elseif act == "pressed_nav" then
			R.stepSubPhase = 0
			R.waitUntil = now + 0.85
		elseif act == "pressed_make" then
			R.stepSubPhase = 0
			R.craftTries = R.craftTries + 1
			R.detailText = string.format(T("細工試行 %d 回目 (%s)", "Tinkering try #%d (%s)"), R.craftTries, T(meta.nameJa, meta.nameEn))
			R.waitUntil = now + 1.65
		else
			DumpOpenGumpsToLog("CRAFT_TOOL_NOTFOUND", true)
			R.waitUntil = now + 1.2
		end
		return
	end

	-- === STATE: NEED_BELT ===
	if R.state == "NEED_BELT" then
		-- Verify if current workBeltId is still valid & unfinished
		if R.workBeltId > 0 then
			local exists = FindItemInContainer(bpId, function(it) return it.id == R.workBeltId end)
			if not exists then R.workBeltId = 0 end
		end

		if R.workBeltId == 0 then
			-- Always reuse an empty Ninja Belt already in backpack first (even when optCraftBelt is ON)
			local existingBelt = FindEmptyBeltInContainer(bpId, nil, true)
			if existingBelt then
				R.workBeltId = existingBelt.id
				AddLog("ok", string.format(T("[ベルト] バックパック内の空忍者ベルト(#%d)を使用", "[Belt] Reusing empty backpack Ninja Belt (#%d)"), existingBelt.id), false)
			elseif not S_.optCraftBelt then
				NBC.Stop(T("バックパック・素材箱に空の忍者ベルトがありません。", "No empty Ninja Belt found."), false)
				return
			else
				-- Check leather & sewing kit
				local c = CountContainerMaterials(bpId)
				if c.leather < 5 then
					NBC.Stop(T("皮（Leather）が不足しています（必要: 5）。", "Out of Leather (need 5)."), false)
					return
				end
				local tool = FindToolInBackpack(NBC.TOOL_TAILOR_SET)
				if not tool then
					if TryStartCraftMissingTool(bpId, "tool_tailor", "NEED_BELT") then
						return
					end
					NBC.Stop(T("裁縫道具（Sewing Kit）が見つかりません（細工道具と鉄があれば細工で作成します）。", "No Sewing Kit found (keep Tinker's Tools & Iron to craft via Tinkering)."), false)
					return
				end
				R.knownBeltSnapshot = SnapshotIdsOfType(bpId, function(it) return it.type == NBC.TYPE_BELT end)
				R.gumpCatTried = {}
				R.gumpPageTried = 0
				R.markToggleTries = 0
				R.craftTries = 0
				R.stepSubPhase = 0
				R.lastCraftKind = "belt"
				AddLog("info", string.format(T("[裁縫] 道具使用 #%d (type=%d) / 皮=%d", "[Tailor] Use tool #%d (type=%d) / Leather=%d"), tool.id, tool.type, c.leather), false)
				SafeUseItem(tool.id, "TAILOR")
				SetState("CRAFT_BELT", T("裁縫: 忍者ベルトを作成中...", "Tailoring: Crafting Ninja Belt..."), T("裁縫ガンプ応答待ち", "Waiting for Tailoring menu"), 1.35)
				return
			end
		end

		-- Belt is ready! Proceed to shuriken / poison pipeline
		if S_.optBatch10Mode then
			SetState("BATCH10_CHECK", T("手裏剣 10ch 統合工程へ移行...", "Entering 10ch batch merge..."), "", 0.15)
		else
			SetState("INDIV_CHECK", T("個別毒塗り工程へ移行...", "Entering 2ch individual loop..."), "", 0.15)
		end
		return
	end

	-- === STATE: CRAFT_BELT ===
	if R.state == "CRAFT_BELT" then
		-- Check if new empty belt appeared
		local newBelt = FindEmptyBeltInContainer(bpId, R.knownBeltSnapshot, true)
		if newBelt then
			R.workBeltId = newBelt.id
			AddLog("ok", string.format(T("[裁縫成功] 新規忍者ベルト検出 #%d", "[Tailor OK] Crafted Ninja Belt #%d"), newBelt.id), false)
			CloseActiveCraftGumps()
			if S_.optBatch10Mode then
				SetState("BATCH10_CHECK", T("忍者ベルト完成！手裏剣工程へ", "Belt crafted! Moving to Shuriken..."), "", 0.35)
			else
				SetState("INDIV_CHECK", T("忍者ベルト完成！個別毒塗り工程へ", "Belt crafted! Moving to 2ch loop..."), "", 0.35)
			end
			return
		end

		if (now - R.stateEnteredAt) > 25.0 then
			DumpOpenGumpsToLog("CRAFT_BELT_TIMEOUT", true)
			NBC.Stop(T("裁縫ガンプで忍者ベルトの作成がタイムアウトしました。", "Timed out crafting Leather Ninja Belt."), false)
			return
		end

		local act = DriveCraftGumpForRecipe("belt")
		if act == "no_gump" then
			local tool = FindToolInBackpack(NBC.TOOL_TAILOR_SET)
			if not tool then
				if TryStartCraftMissingTool(bpId, "tool_tailor", "NEED_BELT") then
					return
				end
				NBC.Stop(T("裁縫道具が壊れたか見つかりません。", "Sewing Kit broken or missing."), false)
				return
			end
			R.stepSubPhase = (tonumber(R.stepSubPhase) or 0) + 1
			if R.stepSubPhase == 1 then
				DumpOpenGumpsToLog("TAILOR_NOGUMP", true)
			end
			AddLog("warn", string.format(T("[裁縫] ガンプ未検出 ➔ 道具再使用 #%d", "[Tailor] Gump not open -> reuse tool #%d"), tool.id), false)
			SafeUseItem(tool.id, "TAILOR_RETRY")
			R.waitUntil = now + 2.2
		elseif act == "pressed_nav" then
			R.stepSubPhase = 0
			R.waitUntil = now + 0.85
		elseif act == "pressed_make" then
			R.stepSubPhase = 0
			R.craftTries = R.craftTries + 1
			R.detailText = string.format(T("裁縫試行 %d 回目", "Tailoring attempt #%d"), R.craftTries)
			R.waitUntil = now + 1.65
		else
			DumpOpenGumpsToLog("CRAFT_BELT_NOTFOUND", true)
			R.waitUntil = now + 1.2
		end
		return
	end

	-- ================================================================
	-- BRANCH A: 10ch Batch Merge Mode (Cost-saving: 1 Deadly Poison)
	-- ================================================================
	if R.state == "BATCH10_CHECK" then
		local beltOpl = InspectItemOpl(R.workBeltId, true)
		local beltCh  = (beltOpl and tonumber(beltOpl.charges)) or 0
		local beltD   = (beltOpl and beltOpl.isDeadly == true) or false

		-- Already 10ch poisoned inside belt -> DONE for this belt!
		if beltCh >= 10 and (beltD or not S_.optApplyPoison) then
			SetState("STORE_FINISHED", T("1本完成！仕上げ処理中...", "Belt complete! Finalizing..."), "", 0.25)
			return
		end

		-- If we already have a 10ch DEADLY shuriken in backpack, jump straight to final load!
		local readyDeadly10 = FindShurikenInContainer(bpId, true, 10, nil, true)
		if readyDeadly10 and beltCh == 0 then
			R.workShuriId = readyDeadly10.item.id
			R.loadRetries = 0
			SetState("LOAD_FINAL_10", T("猛毒 10ch 手裏剣を装填中...", "Loading poisoned 10ch Shuriken..."), "", 0.15)
			return
		end

		-- If we already have a 10ch RAW shuriken in backpack, jump straight to Poison!
		local readyRaw10 = FindShurikenInContainer(bpId, false, 10, nil, true)
		if readyRaw10 and beltCh == 0 then
			R.workShuriId = readyRaw10.item.id
			if S_.optApplyPoison then
				SetState("NEED_POISON", T("10ch 手裏剣準備完了 ➔ 毒-激を確保中...", "10ch Shuriken ready -> Getting Deadly Poison..."), "", 0.15)
			else
				R.loadRetries = 0
				SetState("LOAD_FINAL_10", T("10ch 手裏剣を装填中...", "Loading 10ch Shuriken..."), "", 0.15)
			end
			return
		end

		-- If belt has reached 10ch (unpoisoned) -> UNLOAD into a single 10ch stack!
		if beltCh >= 10 then
			R.knownShuriSnapshot = SnapshotIdsOfType(bpId, function(it) return it.type == NBC.TYPE_SHURIKEN end)
			R.unloadRetries = 0
			SetState("UNLOAD_BELT_10", T("ベルトから 10ch 手裏剣を取り出し中...", "Unloading 10ch Shuriken stack from belt..."), "", 0.15)
			return
		end

		-- Otherwise: if backpack has any raw shuriken, load it into workBeltId to merge
		local rawShuri = FindShurikenInContainer(bpId, false, 1, nil, true)
		if rawShuri then
			R.workShuriId = rawShuri.item.id
			R.loadRetries = 0
			SetState("LOAD_MERGE_SHURI", T("手裏剣をベルトへ装填して 10ch に統合中...", "Merging Shuriken into belt..."), string.format(T("現在 %d / 10 チャージ", "Current %d / 10 charges"), beltCh), 0.1)
			return
		end

		-- Need to craft or restock more raw shurikens
		if not S_.optCraftShuri then
			-- Try pulling more from source container
			local res = QueueRestockForOneBelt()
			if res == "queued" then
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_SHURI", T("素材箱から手裏剣を補充中...", "Pulling Shurikens from container..."), "", 0.5)
				return
			end
			NBC.Stop(T("手裏剣が不足しています（手裏剣作成がOFFのため停止）。", "Out of Shurikens (Craft Shuriken is OFF)."), false)
			return
		end

		local c = CountContainerMaterials(bpId)
		if c.iron < 5 then
			local res = QueueRestockForOneBelt()
			if res == "queued" then
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_SHURI", T("鉄インゴットを補充中...", "Restocking Iron Ingots..."), "", 0.5)
				return
			end
			NBC.Stop(T("鉄インゴット（通常色）が不足しています。", "Out of Iron Ingots."), false)
			return
		end

		local tool = FindToolInBackpack(NBC.TOOL_SMITH_SET)
		if not tool then
			local res = QueueRestockForOneBelt()
			if res == "queued" then
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_SHURI", T("鍛冶道具を補充中...", "Restocking Smith tool..."), "", 0.5)
				return
			end
			if TryStartCraftMissingTool(bpId, "tool_smith", "BATCH10_CHECK") then
				return
			end
			NBC.Stop(T("鍛冶道具（ハンマー/トング）が見つかりません。", "No Smith's Hammer or Tongs found."), false)
			return
		end

		R.knownShuriSnapshot = SnapshotIdsOfType(bpId, function(it) return it.type == NBC.TYPE_SHURIKEN end)
		R.gumpCatTried = {}
		R.gumpPageTried = 0
		R.craftTries = 0
		R.stepSubPhase = 0
		R.lastCraftKind = "shuriken"
		SafeUseItem(tool.id, "SMITH")
		SetState("CRAFT_SHURI", T("鍛冶: 手裏剣を作成中...", "Blacksmithing: Crafting Shuriken..."), string.format(T("ベルト現在 %d / 10 ch", "Belt %d / 10 ch"), beltCh), 1.35)
		return
	end

	if R.state == "WAIT_RESTOCK_SHURI" then
		if Gate and Gate.IsBusy and Gate.IsBusy() then
			R.waitUntil = now + 0.35
			return
		end
		InvalidateOplCache(nil)
		SetState(S_.optBatch10Mode and "BATCH10_CHECK" or "INDIV_CHECK", T("補充完了 ➔ 工程再開", "Restock done -> Resuming..."), "", 0.3)
		return
	end

	-- === STATE: CRAFT_SHURI (shared by Batch10 & Indiv2ch) ===
	if R.state == "CRAFT_SHURI" then
		local newShuri = FindShurikenInContainer(bpId, false, 1, R.knownShuriSnapshot, true)
		if newShuri then
			R.workShuriId = newShuri.item.id
			CloseActiveCraftGumps()
			if S_.optBatch10Mode then
				SetState("BATCH10_CHECK", T("手裏剣作成成功！ベルトへ統合中...", "Shuriken crafted! Merging into belt..."), "", 0.25)
			else
				if S_.optApplyPoison then
					SetState("NEED_POISON", T("手裏剣作成成功！毒-激を準備中...", "Shuriken crafted! Preparing Deadly Poison..."), "", 0.25)
				else
					R.loadRetries = 0
					SetState("LOAD_INDIV_SHURI", T("手裏剣をベルトへ装填中...", "Loading Shuriken into belt..."), "", 0.25)
				end
			end
			return
		end

		if (now - R.stateEnteredAt) > 25.0 then
			DumpOpenGumpsToLog("CRAFT_SHURI_TIMEOUT", true)
			NBC.Stop(T("鍛冶ガンプで手裏剣の作成がタイムアウトしました（フォージ/アンビルの近くか確認してください）。", "Timed out crafting Shuriken (check Forge & Anvil proximity)."), false)
			return
		end

		local act = DriveCraftGumpForRecipe("shuriken")
		if act == "no_gump" then
			local tool = FindToolInBackpack(NBC.TOOL_SMITH_SET)
			if not tool then
				if TryStartCraftMissingTool(bpId, "tool_smith", S_.optBatch10Mode and "BATCH10_CHECK" or "INDIV_CHECK") then
					return
				end
				NBC.Stop(T("鍛冶道具が壊れたか見つかりません。", "Smith tool broken or missing."), false)
				return
			end
			R.stepSubPhase = (tonumber(R.stepSubPhase) or 0) + 1
			if R.stepSubPhase == 1 then
				DumpOpenGumpsToLog("SMITH_NOGUMP", true)
			end
			AddLog("warn", string.format(T("[鍛冶] ガンプ未検出 ➔ 道具再使用 #%d", "[Smith] Gump not open -> reuse tool #%d"), tool.id), false)
			SafeUseItem(tool.id, "SMITH_RETRY")
			R.waitUntil = now + 2.2
		elseif act == "pressed_nav" then
			R.stepSubPhase = 0
			R.waitUntil = now + 0.85
		elseif act == "pressed_make" then
			R.stepSubPhase = 0
			R.craftTries = R.craftTries + 1
			R.detailText = string.format(T("鍛冶試行 %d 回目", "Smithing attempt #%d"), R.craftTries)
			R.waitUntil = now + 1.6
		else
			DumpOpenGumpsToLog("CRAFT_SHURI_NOTFOUND", true)
			R.waitUntil = now + 1.2
		end
		return
	end

	-- === STATE: LOAD_MERGE_SHURI ===
	if R.state == "LOAD_MERGE_SHURI" then
		local exists = FindItemInContainer(bpId, function(it) return it.id == R.workShuriId end)
		if not exists then
			InvalidateOplCache(R.workBeltId)
			SetState("BATCH10_CHECK", T("装填完了！次を確認中...", "Loaded! Checking belt charges..."), "", 0.45)
			return
		end
		if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
			if HandleSingleLeftClkTarget then
				pcall(HandleSingleLeftClkTarget, R.workShuriId)
			end
			R.waitUntil = now + 0.75
			return
		end
		if R.loadRetries >= 5 then
			NBC.Stop(T("ベルトへの手裏剣装填に失敗しました。", "Failed to load Shuriken into belt."), false)
			return
		end
		R.loadRetries = R.loadRetries + 1
		RequestBeltLoad(R.workBeltId)
		R.waitUntil = now + 0.7
		return
	end

	-- === STATE: UNLOAD_BELT_10 ===
	if R.state == "UNLOAD_BELT_10" then
		local beltOpl = InspectItemOpl(R.workBeltId, true)
		local beltCh  = (beltOpl and tonumber(beltOpl.charges)) or 0
		if beltCh == 0 then
			local unloaded = FindShurikenInContainer(bpId, false, 10, R.knownShuriSnapshot, true)
				or FindShurikenInContainer(bpId, false, 10, nil, true)
			if unloaded then
				R.workShuriId = unloaded.item.id
				if S_.optApplyPoison then
					SetState("NEED_POISON", T("10ch 手裏剣を取り出し完了！毒-激を準備中...", "Unloaded 10ch Shuriken! Preparing Deadly Poison..."), "", 0.25)
				else
					R.loadRetries = 0
					SetState("LOAD_FINAL_10", T("10ch 手裏剣を再装填中...", "Reloading 10ch Shuriken..."), "", 0.25)
				end
				return
			end
		end
		if R.unloadRetries >= 4 then
			NBC.Stop(T("ベルトからの手裏剣取り出し（Unload）に失敗しました。設定を「2ch 個別塗り」に切り替えてお試しください。", "Failed to Unload Shuriken from belt. Try switching to 2ch Individual mode."), false)
			return
		end
		R.unloadRetries = R.unloadRetries + 1
		if R.unloadRetries >= 3 and not R.unloadDetectedCode and ContextMenu and ContextMenu.RequestContextAction then
			pcall(ContextMenu.RequestContextAction, R.workBeltId, NBC.CTX_UNLOAD_FALLBACK)
		else
			RequestBeltUnload(R.workBeltId)
		end
		R.waitUntil = now + 1.0
		return
	end

	-- ================================================================
	-- BRANCH B: 2ch Individual Poisoning Mode
	-- ================================================================
	if R.state == "INDIV_CHECK" then
		local beltOpl = InspectItemOpl(R.workBeltId, true)
		local beltCh  = (beltOpl and tonumber(beltOpl.charges)) or 0
		if beltCh >= 10 then
			SetState("STORE_FINISHED", T("1本完成！仕上げ処理中...", "Belt complete! Finalizing..."), "", 0.25)
			return
		end

		-- If a poisoned shuriken is already in backpack, load it right away
		local poisoned = FindShurikenInContainer(bpId, true, 1, nil, true)
		if poisoned then
			R.workShuriId = poisoned.item.id
			R.loadRetries = 0
			SetState("LOAD_INDIV_SHURI", T("毒塗り済み手裏剣をベルトへ装填中...", "Loading poisoned Shuriken..."), string.format(T("現在 %d / 10 ch", "Current %d / 10 ch"), beltCh), 0.15)
			return
		end

		-- If an unpoisoned shuriken is in backpack, poison it (or load directly if optApplyPoison=false)
		local rawShuri = FindShurikenInContainer(bpId, false, 1, nil, true)
		if rawShuri then
			R.workShuriId = rawShuri.item.id
			if S_.optApplyPoison then
				SetState("NEED_POISON", T("毒-激を準備中...", "Preparing Deadly Poison..."), string.format(T("現在 %d / 10 ch", "Current %d / 10 ch"), beltCh), 0.15)
			else
				R.loadRetries = 0
				SetState("LOAD_INDIV_SHURI", T("手裏剣をベルトへ装填中...", "Loading Shuriken..."), "", 0.15)
			end
			return
		end

		-- Need to craft or restock a shuriken
		if not S_.optCraftShuri then
			local res = QueueRestockForOneBelt()
			if res == "queued" then
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_SHURI", T("素材箱から手裏剣を補充中...", "Pulling Shurikens..."), "", 0.5)
				return
			end
			NBC.Stop(T("手裏剣が不足しています。", "Out of Shurikens."), false)
			return
		end

		local c = CountContainerMaterials(bpId)
		if c.iron < 5 then
			local res = QueueRestockForOneBelt()
			if res == "queued" then
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_SHURI", T("鉄インゴットを補充中...", "Restocking Iron..."), "", 0.5)
				return
			end
			NBC.Stop(T("鉄インゴットが不足しています。", "Out of Iron Ingots."), false)
			return
		end
		local tool = FindToolInBackpack(NBC.TOOL_SMITH_SET)
		if not tool then
			local res = QueueRestockForOneBelt()
			if res == "queued" then
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_SHURI", T("鍛冶道具を補充中...", "Restocking Smith tool..."), "", 0.5)
				return
			end
			if TryStartCraftMissingTool(bpId, "tool_smith", "INDIV_CHECK") then
				return
			end
			NBC.Stop(T("鍛冶道具が見つかりません。", "No Smith tool found."), false)
			return
		end
		R.knownShuriSnapshot = SnapshotIdsOfType(bpId, function(it) return it.type == NBC.TYPE_SHURIKEN end)
		R.gumpCatTried = {}
		R.gumpPageTried = 0
		R.craftTries = 0
		R.stepSubPhase = 0
		R.lastCraftKind = "shuriken"
		SafeUseItem(tool.id, "SMITH")
		SetState("CRAFT_SHURI", T("鍛冶: 手裏剣を作成中...", "Blacksmithing: Crafting Shuriken..."), string.format(T("ベルト現在 %d / 10 ch", "Belt %d / 10 ch"), beltCh), 1.35)
		return
	end

	-- === STATE: NEED_POISON (Shared by Belt & Fukiya; always reuse existing backpack Deadly Poison first) ===
	if R.state == "NEED_POISON" then
		local isFukiya = (R.activeMode == "fukiya")
		local optCraftP = isFukiya and S_.fukiyaOptPoison or S_.optCraftPoison
		local function restockPoison()
			if isFukiya then
				return QueueRestockFukiyaPhase(bpId, "poison")
			end
			return QueueRestockForOneBelt()
		end

		local pot = FindDeadlyPotionInContainer(bpId, true)
		if pot then
			R.workPoisonId = pot.id
			CloseActiveCraftGumps()
			AddLog("ok", string.format(T("[毒-激] バックパック内の既存ポーション(#%d)を使用", "[Deadly] Reusing existing backpack potion (#%d)"), pot.id), false)
			SetState("APPLY_POISON",
				isFukiya and T("毒スキル: 吹き矢の矢に毒-激を塗布中...", "Poisoning: Applying Deadly Poison to Darts...")
					or T("毒スキル: 手裏剣に毒-激を塗布中...", "Poisoning: Applying Deadly Poison..."),
				"", 0.15)
			return
		end

		if not optCraftP then
			local res = restockPoison()
			if res == "queued" then
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_POISON", T("素材箱から毒-激ポーションを補充中...", "Pulling Deadly Poison potion..."), "", 0.5)
				return
			end
			NBC.Stop(T("毒-激ポーションが不足しています（毒作成がOFFのため停止）。", "Out of Deadly Poison potions (Craft Poison is OFF)."), false)
			return
		end

		local c = CountContainerMaterials(bpId)
		if c.nightshade < 8 or c.bottles < 1 then
			local res = restockPoison()
			if res == "queued" then
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_POISON", T("ナイトシェード・空き瓶を補充中...", "Restocking Nightshade & Bottles..."), "", 0.5)
				return
			end
			if c.nightshade < 8 then
				NBC.Stop(T("ナイトシェード（Nightshade）が不足しています（必要: 8）。", "Out of Nightshade (need 8)."), false)
			else
				NBC.Stop(T("空き瓶（Empty Bottle）が不足しています。", "Out of Empty Bottles."), false)
			end
			return
		end

		local mortar = FindToolInBackpack(NBC.TOOL_ALCHEMY_SET)
		if not mortar then
			local res = restockPoison()
			if res == "queued" then
				R.restockStartedAt = now
				SetState("WAIT_RESTOCK_POISON", T("すり鉢を補充中...", "Restocking Mortar & Pestle..."), "", 0.5)
				return
			end
			if TryStartCraftMissingTool(bpId, "tool_alchemy", "NEED_POISON") then
				return
			end
			NBC.Stop(T("すり鉢（Mortar and Pestle）が見つかりません。", "No Mortar and Pestle found."), false)
			return
		end

		R.knownPoisonSnapshot = SnapshotIdsOfType(bpId, function(it) return it.type == NBC.TYPE_POISON_POT end)
		R.gumpCatTried = {}
		R.gumpPageTried = 0
		R.poisonCraftTries = 0
		R.stepSubPhase = 0
		R.lastCraftKind = "poison"
		SafeUseItem(mortar.id, "ALCHEMY")
		SetState("CRAFT_POISON", T("錬金術: 毒-激を調合中...", "Alchemy: Brewing Deadly Poison..."), T("成功するまで自動リトライ", "Auto-retrying until success"), 1.35)
		return
	end

	if R.state == "WAIT_RESTOCK_POISON" then
		if Gate and Gate.IsBusy and Gate.IsBusy() then
			R.waitUntil = now + 0.35
			return
		end
		InvalidateOplCache(nil)
		SetState("NEED_POISON", T("補充完了 ➔ 毒-激準備再開", "Restock done -> Resuming poison step"), "", 0.3)
		return
	end

	-- === STATE: CRAFT_POISON (Success/Fail Verified by OPL Deadly Potion Delta) ===
	if R.state == "CRAFT_POISON" then
		-- Primary verification: did a Deadly Poison potion appear in backpack?
		local pot = FindDeadlyPotionInContainer(bpId, true)
		if pot then
			R.workPoisonId = pot.id
			CloseActiveCraftGumps()
			local isFukiya = (R.activeMode == "fukiya")
			SetState("APPLY_POISON",
				isFukiya and T("毒-激の調合成功！吹き矢の矢へ塗布中...", "Deadly Poison brewed! Applying to Fukiya Darts...")
					or T("毒-激の調合成功！手裏剣へ塗布中...", "Deadly Poison brewed! Applying to Shuriken..."),
				string.format(T("調合試行 %d 回で成功", "Succeeded on try #%d"), math.max(1, R.poisonCraftTries)), 0.35)
			return
		end

		-- Check material exhaustion mid-retry (Nightshade depletes on fail!)
		local c = CountContainerMaterials(bpId)
		if c.nightshade < 8 or c.bottles < 1 then
			CloseActiveCraftGumps()
			SetState("NEED_POISON", T("調合素材を再補充中...", "Refilling Alchemy materials..."), "", 0.25)
			return
		end

		if (now - R.stateEnteredAt) > 90.0 then
			DumpOpenGumpsToLog("CRAFT_POISON_TIMEOUT", true)
			NBC.Stop(T("毒-激の調合がタイムアウトしました。", "Deadly Poison brewing timed out."), false)
			return
		end

		local act = DriveCraftGumpForRecipe("poison")
		if act == "no_gump" then
			local mortar = FindToolInBackpack(NBC.TOOL_ALCHEMY_SET)
			if not mortar then
				SetState("NEED_POISON", T("すり鉢を再補充中...", "Refilling Mortar & Pestle..."), "", 0.25)
				return
			end
			R.stepSubPhase = (tonumber(R.stepSubPhase) or 0) + 1
			if R.stepSubPhase == 1 then
				DumpOpenGumpsToLog("ALCHEMY_NOGUMP", true)
			end
			AddLog("warn", string.format(T("[錬金] ガンプ未検出 ➔ すり鉢再使用 #%d", "[Alchemy] Gump not open -> reuse mortar #%d"), mortar.id), false)
			SafeUseItem(mortar.id, "ALCHEMY_RETRY")
			R.waitUntil = now + 2.2
		elseif act == "pressed_nav" then
			R.stepSubPhase = 0
			R.waitUntil = now + 0.85
		elseif act == "pressed_make" then
			R.stepSubPhase = 0
			R.poisonCraftTries = R.poisonCraftTries + 1
			R.detailText = string.format(T("毒-激 調合試行 %d 回目（失敗時は自動再試行）", "Brew attempt #%d (auto-retry on fail)"), R.poisonCraftTries)
			-- UO Alchemy animation/cooldown ~1.8s
			R.waitUntil = now + 1.9
		else
			DumpOpenGumpsToLog("CRAFT_POISON_NOTFOUND", true)
			R.waitUntil = now + 1.2
		end
		return
	end

	-- === STATE: APPLY_POISON (Shared by Belt Shuriken & Fukiya Darts: Skill 30 -> T1: Poison -> T2: Ammo) ===
	if R.state == "APPLY_POISON" then
		local isFukiya = (R.activeMode == "fukiya")
		local ammoId = isFukiya and R.workDartId or R.workShuriId
		local missingState = isFukiya and "FUKIYA_DART_CHECK" or (S_.optBatch10Mode and "BATCH10_CHECK" or "INDIV_CHECK")
		local loadState = isFukiya and "FUKIYA_LOAD_FINAL" or (S_.optBatch10Mode and "LOAD_FINAL_10" or "LOAD_INDIV_SHURI")

		-- Verify ammo still exists
		local ammoExists = FindItemInContainer(bpId, function(it) return it.id == ammoId end)
		if not ammoExists then
			SetState(missingState,
				isFukiya and T("対象の吹き矢の矢を再確認中...", "Re-checking Fukiya Darts...")
					or T("対象手裏剣を再確認中...", "Re-checking Shuriken..."),
				"", 0.25)
			return
		end
		-- Already Deadly Poisoned? (TID 1062415)
		local ammoOpl = InspectItemOpl(ammoId, true)
		if ammoOpl and ammoOpl.isDeadly then
			R.loadRetries = 0
			R.preLoadFukiyaCh = 0
			SetState(loadState,
				isFukiya and T("毒塗り成功！吹き矢へ装填中...", "Poison applied! Loading into Fukiya...")
					or T("毒塗り成功！ベルトへ装填中...", "Poison applied! Loading into belt..."),
				"", 0.25)
			return
		end

		-- Ensure Poisoning skill cooldown elapsed
		local elapsedSkill = now - R.lastSkillAt
		if R.lastSkillAt > 0 and elapsedSkill < R.skillDelaySec then
			local rem = R.skillDelaySec - elapsedSkill
			R.detailText = string.format(T("毒スキル待機中... 残り %.1f 秒", "Poisoning CD... %.1fs left"), rem)
			R.waitUntil = now + math.min(0.4, rem)
			return
		end

		-- Ensure Deadly Poison bottle exists
		local pot = FindDeadlyPotionInContainer(bpId, false)
		if not pot then
			SetState("NEED_POISON", T("毒-激ポーションを再確保中...", "Acquiring next Deadly Poison..."), "", 0.2)
			return
		end
		R.workPoisonId = pot.id

		-- Invoke Poisoning Skill (ID 30) via C++ Runner Macro Reserve Gate
		R.stepSubPhase = 1
		R.lastChatSkillWaitAt = 0
		R.poisonApplyTries = R.poisonApplyTries + 1
		R.lastSkillAt = now
		SafeUseSkill(NBC.SKILL_POISONING, "POISON_SKILL")
		SetState("APPLY_POISON_T1", T("毒スキル: 毒瓶を指定中...", "Poisoning: Targeting Deadly Poison..."), string.format(T("毒塗り試行 %d 回目", "Poisoning try #%d"), R.poisonApplyTries), 0.55)
		return
	end

	-- === STATE: APPLY_POISON_T1 (Select Poison Potion) ===
	if R.state == "APPLY_POISON_T1" then
		if R.lastChatSkillWaitAt > R.stateEnteredAt then
			R.lastSkillAt = now - (R.skillDelaySec - 2.5)
			SetState("APPLY_POISON", T("スキル待機メッセージ検出 ➔ 2.5秒後再試行", "Skill wait detected -> retrying in 2.5s"), "", 2.5)
			return
		end
		if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
			local isFukiya = (R.activeMode == "fukiya")
			R.poisonCursorTimeouts = 0
			AddLog("info", string.format("[POISON_T1] Target Poison=#%d", tonumber(R.workPoisonId) or 0), false)
			if HandleSingleLeftClkTarget then
				pcall(HandleSingleLeftClkTarget, R.workPoisonId)
			end
			SetState("APPLY_POISON_T2",
				isFukiya and T("毒スキル: 吹き矢の矢を指定中...", "Poisoning: Targeting Fukiya Darts...")
					or T("毒スキル: 手裏剣を指定中...", "Poisoning: Targeting Shuriken..."),
				"", 0.65)
			return
		end
		if (now - R.stateEnteredAt) > 3.5 then
			R.poisonCursorTimeouts = (tonumber(R.poisonCursorTimeouts) or 0) + 1
			if R.poisonCursorTimeouts >= 4 then
				NBC.Stop(T("毒スキル(Poisoning)のターゲットカーソルが開きませんでした（スキル設定・クールダウンを確認してください）。", "Poisoning skill cursor did not open after 4 attempts."), false)
				return
			end
			-- Skill didn't open cursor (maybe CD slightly longer)
			R.lastSkillAt = now - (R.skillDelaySec - 2.5)
			SetState("APPLY_POISON", T("毒ターゲット待機タイムアウト ➔ 再試行", "Poison cursor timeout -> retrying"), "", 1.5)
			return
		end
		R.waitUntil = now + 0.2
		return
	end

	-- === STATE: APPLY_POISON_T2 (Select Shuriken or Fukiya Darts) ===
	if R.state == "APPLY_POISON_T2" then
		if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
			local isFukiya = (R.activeMode == "fukiya")
			local ammoId = isFukiya and R.workDartId or R.workShuriId
			AddLog("info", string.format("[POISON_T2] Target %s=#%d", isFukiya and "Darts" or "Shuriken", tonumber(ammoId) or 0), false)
			if HandleSingleLeftClkTarget then
				pcall(HandleSingleLeftClkTarget, ammoId)
			end
			SetState("APPLY_POISON_VERIFY", T("毒塗りの結果を判定中...", "Verifying Poisoning result..."), "", 2.0)
			return
		end
		if (now - R.stateEnteredAt) > 3.5 then
			if WindowData and WindowData.Cursor and WindowData.Cursor.target == true and HandleSingleLeftClkTarget then
				pcall(HandleSingleLeftClkTarget, 0)
			end
			SetState("APPLY_POISON", T("2段目ターゲット未検出 ➔ 再試行", "2nd target not detected -> retrying"), "", 1.0)
			return
		end
		R.waitUntil = now + 0.2
		return
	end

	-- === STATE: APPLY_POISON_VERIFY (Verify TID 1062415 / fresh OPL on Shuriken or Fukiya Darts) ===
	if R.state == "APPLY_POISON_VERIFY" then
		local isFukiya = (R.activeMode == "fukiya")
		local ammoId = isFukiya and R.workDartId or R.workShuriId
		local loadState = isFukiya and "FUKIYA_LOAD_FINAL" or (S_.optBatch10Mode and "LOAD_FINAL_10" or "LOAD_INDIV_SHURI")

		InvalidateOplCache(ammoId)
		local ammoOpl = InspectItemOpl(ammoId, true)
		if ammoOpl and ammoOpl.isDeadly then
			R.loadRetries = 0
			R.preLoadFukiyaCh = 0
			AddLog("ok", string.format("[POISON_OK] %s=#%d ch=%d", isFukiya and "Darts" or "Shuriken", tonumber(ammoId) or 0, tonumber(ammoOpl.charges) or 0), false)
			SetState(loadState,
				isFukiya and T("毒-激の塗布成功！吹き矢へ装填中...", "Deadly Poison applied! Loading into Fukiya...")
					or T("毒-激の塗布成功！ベルトへ装填中...", "Deadly Poison applied! Loading into belt..."),
				"", 0.35)
			return
		end
		-- Wait a little longer if OPL update still in flight (up to 3.8s total)
		if (now - R.stateEnteredAt) < 3.8 and R.lastChatFailAt < (R.stateEnteredAt - 2.0) then
			R.waitUntil = now + 0.45
			return
		end
		-- If server explicitly confirmed poisoning success in chat and potion is gone, proceed even if OPL text was unusual
		local potStillThere = FindItemInContainer(bpId, function(it) return it.id == R.workPoisonId end)
		if R.lastChatSuccessAt >= (R.stateEnteredAt - 2.5) and not potStillThere then
			R.loadRetries = 0
			R.preLoadFukiyaCh = 0
			AddLog("ok", string.format("[POISON_OK_CHAT] %s=#%d (OPL=%s)", isFukiya and "Darts" or "Shuriken", tonumber(ammoId) or 0, tostring(ammoOpl and string.gsub(ammoOpl.textLow or "", "\n", " | ") or "nil")), false)
			SetState(loadState,
				isFukiya and T("毒-激の塗布成功！吹き矢へ装填中...", "Deadly Poison applied! Loading into Fukiya...")
					or T("毒-激の塗布成功！ベルトへ装填中...", "Deadly Poison applied! Loading into belt..."),
				"", 0.35)
			return
		end
		-- Diagnostic log of ammo OPL on failure so any unexpected shard OPL text is immediately visible
		local oplDbg = (ammoOpl and ammoOpl.textLow and ammoOpl.textLow ~= "") and string.gsub(ammoOpl.textLow, "\n", " | ") or "empty"
		if #oplDbg > 80 then oplDbg = string.sub(oplDbg, 1, 78) .. ".." end
		AddLog("warn", string.format("[POISON_FAIL] #%d OPL: %s", tonumber(ammoId) or 0, oplDbg), true)
		-- Poisoning failed -> Loop back to NEED_POISON (will auto-wait skill CD and brew/pull next potion)
		SetState("NEED_POISON", T("毒塗り失敗 ➔ 毒-激を再準備してリトライ", "Poisoning failed -> Retrying..."), "", 0.35)
		return
	end

	-- === STATE: LOAD_FINAL_10 / LOAD_INDIV_SHURI ===
	if R.state == "LOAD_FINAL_10" or R.state == "LOAD_INDIV_SHURI" then
		local exists = FindItemInContainer(bpId, function(it) return it.id == R.workShuriId end)
		if not exists then
			InvalidateOplCache(R.workBeltId)
			if R.state == "LOAD_FINAL_10" then
				SetState("STORE_FINISHED", T("猛毒 10ch 装填完了！仕上げ処理中...", "10ch Deadly Shuriken loaded! Finalizing..."), "", 0.5)
			else
				SetState("INDIV_CHECK", T("装填完了！次の手裏剣へ...", "Loaded! Checking next charge..."), "", 0.5)
			end
			return
		end
		if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
			if HandleSingleLeftClkTarget then
				pcall(HandleSingleLeftClkTarget, R.workShuriId)
			end
			R.waitUntil = now + 0.75
			return
		end
		if R.loadRetries >= 5 then
			NBC.Stop(T("毒済み手裏剣のベルト装填に失敗しました。", "Failed to load poisoned Shuriken into belt."), false)
			return
		end
		R.loadRetries = R.loadRetries + 1
		RequestBeltLoad(R.workBeltId)
		R.waitUntil = now + 0.7
		return
	end

	-- === STATE: STORE_FINISHED ===
	if R.state == "STORE_FINISHED" then
		local beltId = R.workBeltId
		if beltId > 0 then
			R.finishedBeltIds[beltId] = true
			local destId = tonumber(S_.destBagId) or 0
			if destId > 0 and destId ~= bpId and IsContainerOpen(destId) then
				EnqueueStoreToDest(beltId)
			end
		end
		R.beltDone   = R.beltDone + 1
		R.workBeltId = 0
		R.workShuriId = 0
		R.workPoisonId = 0

		local beltSec  = math.max(0, now - (tonumber(R.beltStartedAt) or tonumber(R.runStartedAt) or now))
		local totalSec = math.max(0, now - (tonumber(R.runStartedAt) or now))
		local avgSec   = totalSec / math.max(1, R.beltDone)
		R.totalElapsedSec = totalSec
		AddLog("ok", string.format(
			T("[完成 %d/%d] 1本作成時間: %.1f秒 (累計 %s / 平均 %.1f秒)", "[Done %d/%d] Belt time: %.1fs (Total %s / Avg %.1fs)"),
			R.beltDone, R.beltTarget, beltSec, FormatDuration(totalSec), avgSec
		), true)

		if R.beltDone >= R.beltTarget then
			NBC.Stop(string.format(
				T("毒手裏剣入り忍者ベルト %d 本の作成が完了しました！（合計 %s / 1本平均 %.1f秒）", "Finished crafting %d Deadly-Poisoned Ninja Belt(s)! (Total %s / Avg %.1fs)"),
				R.beltDone, FormatDuration(totalSec), avgSec
			), true)
			return
		end
		R.beltStartedAt = now
		SetState("CHECK_RESTOCK", string.format(T("%d / %d 本目完了 ➔ 次のベルトへ", "Completed %d / %d -> Starting next belt"), R.beltDone, R.beltTarget), "", 0.8)
		return
	end
end

----------------------------------------------------------------
-- 10. Start / Target Picker / Controls
----------------------------------------------------------------
local function FlushActiveTabCountFromEditBox()
	local editWin = NBC.WIN_NAME .. "CountEditInput"
	if DoesWindowNameExist(editWin) and TextEditBoxGetText then
		local val = tonumber(S(TextEditBoxGetText(editWin)))
		if val and val >= 1 then
			local clamped = math.min(99, math.floor(val))
			if NBC.Settings.activeTab == "fukiya" then
				NBC.Settings.fukiyaTargetCount = clamped
			else
				NBC.Settings.targetCount = clamped
			end
			NBC.SaveSettings()
		end
	end
end

function NBC.Start(fromRunnerMacro)
	if NBC.Run.active then return end
	local bpId = GetBackpackId()
	if bpId <= 0 then
		NotifyChat(T("バックパックが開かれていないか取得できません。", "Player backpack not found."), true)
		return
	end
	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode == true then
		NotifyChat(T("平和モード（PEACE）にしてから実行してください。", "Switch to Peace Mode before starting."), true)
		return
	end

	-- Read target count from EditBox if visible (writes to active tab's count)
	FlushActiveTabCountFromEditBox()

	local runMode = (NBC.Settings.activeTab == "fukiya") and "fukiya" or "belt"
	local rawTarget = (runMode == "fukiya") and NBC.Settings.fukiyaTargetCount or NBC.Settings.targetCount
	local R = NBC.Run
	R.active                = true
	R.activeMode            = runMode
	R.beltDone              = 0
	R.beltTarget            = math.max(1, math.min(99, tonumber(rawTarget) or 1))
	R.workBeltId            = 0
	R.workShuriId           = 0
	R.workFukiyaId          = 0
	R.workDartId            = 0
	R.workPoisonId          = 0
	R.finishedBeltIds       = {}
	R.finishedFukiyaIds     = {}
	R.fukiyaWoodSpec        = nil
	R.preLoadFukiyaCh       = 0
	R.fukiyaRestockReturnState = nil
	R.poisonCraftTries      = 0
	R.poisonApplyTries      = 0
	R.poisonCursorTimeouts  = 0
	R.craftToolKind         = nil
	R.craftToolPendingKind  = nil
	R.craftToolReturnState  = nil
	R.markToggleTries       = 0
	R.woodSelectTries       = 0
	R.craftTries            = 0
	R.stepSubPhase          = 0
	R.gumpCatTried          = {}
	R.gumpPageTried         = 0
	R.pendingCtxMode        = nil
	R.pendingCtxTargetId    = 0
	R.unloadRetries         = 0
	R.loadRetries           = 0
	R.startPlayerX          = WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.xCord) or nil
	R.startPlayerY          = WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.yCord) or nil
	R.runStartedAt          = NowSec()
	R.beltStartedAt         = R.runStartedAt
	R.totalElapsedSec       = 0
	InvalidateOplCache(nil)

	local modeLbl = (runMode == "fukiya") and T("毒吹き矢", "Poison Fukiya") or T("毒手裏剣ベルト", "Shuriken Belt")
	AddLog("info", string.format(T("=== [%s] 作成開始（目標: %d 本） ===", "=== [%s] Start Crafting (Target: %d) ==="), modeLbl, R.beltTarget), true)
	NBC.RunPreflightDiagnostic(true)
	-- Launch native C++ Runner Macro inside the user click stack so TYPE_USE_ITEM / TYPE_SKILL bypass OnUpdate input guard
	NBC.ArmAndLaunchRunnerMacro(fromRunnerMacro == true)
	SetState("PREP_CONTAINERS", T("開始準備中...", "Preparing containers..."), string.format("0 / %d", R.beltTarget), 0.15)
end

function NBC.StartTargetPick(mode)
	if not RequestTargetInfo then return end
	NinjaBeltCrafter = NBC
	NBC.TargetPickMode = mode
	local isFukiya = (NBC.Settings.activeTab == "fukiya")
	if mode == "src_bag" then
		if isFukiya then
			NotifyChat(T("吹き矢用の素材コンテナ（木材・鉄・空き瓶・NS・道具が入った箱）をクリックしてください。", "Click the Fukiya SOURCE container (Wood, Iron, Bottles, NS, Tools)."), true)
		else
			NotifyChat(T("素材コンテナ（皮・鉄・空き瓶・NS・道具が入った箱）をクリックしてください。", "Click the SOURCE container (Leather, Iron, Bottles, NS, Tools)."), true)
		end
	elseif mode == "dest_bag" then
		if isFukiya then
			NotifyChat(T("完成した毒吹き矢の収納先コンテナ（自分のカバンでバックパック残留）をクリックしてください。", "Click the Fukiya OUTPUT container (or your backpack to keep in backpack)."), true)
		else
			NotifyChat(T("完成ベルトの収納先コンテナ（自分のカバンでバックパック残留）をクリックしてください。", "Click the OUTPUT container (or your backpack to keep in backpack)."), true)
		end
	end
	if DoesWindowNameExist(NBC.EVT_WIN_NAME) and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
		pcall(WindowUnregisterEventHandler, NBC.EVT_WIN_NAME, SystemData.Events.TARGET_SEND_ID_CLIENT)
		RequestTargetInfo()
		pcall(WindowRegisterEventHandler, NBC.EVT_WIN_NAME, SystemData.Events.TARGET_SEND_ID_CLIENT, "NinjaBeltCrafter.OnTargetInfoReceived")
	else
		RequestTargetInfo()
	end
end

function NBC.OnTargetInfoReceived()
	if DoesWindowNameExist(NBC.EVT_WIN_NAME) and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
		pcall(WindowUnregisterEventHandler, NBC.EVT_WIN_NAME, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	local mode = NBC.TargetPickMode
	NBC.TargetPickMode = nil
	if not mode then return end

	local objId = (SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId)) or 0
	if objId <= 0 then
		NotifyChat(T("コンテナ指定をキャンセルしました。", "Container selection cancelled."), false)
		return
	end

	local bpId = GetBackpackId()
	local pid  = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local isFukiya = (NBC.Settings.activeTab == "fukiya")
	local prefixJa = isFukiya and "[毒吹き矢] " or ""
	local prefixEn = isFukiya and "[Fukiya] " or ""
	if mode == "src_bag" then
		local newVal = (objId == bpId or objId == pid) and 0 or objId
		if isFukiya then
			NBC.Settings.fukiyaSrcBagId = newVal
		else
			NBC.Settings.srcBagId = newVal
		end
		if newVal == 0 then
			NotifyChat(T(prefixJa .. "素材コンテナを『開いている箱の自動検出』に設定しました。", prefixEn .. "Source container set to Auto-Detect."), true)
		else
			NotifyChat(string.format(T(prefixJa .. "素材コンテナ (#%d) を設定しました。", prefixEn .. "Source container set (#%d)."), objId), true)
		end
	elseif mode == "dest_bag" then
		local newVal = (objId == bpId or objId == pid) and 0 or objId
		if isFukiya then
			NBC.Settings.fukiyaDestBagId = newVal
		else
			NBC.Settings.destBagId = newVal
		end
		if newVal == 0 then
			NotifyChat(T(prefixJa .. "完成品の収納先を『バックパック残留』に設定しました。", prefixEn .. "Output set to Keep in Backpack."), true)
		else
			NotifyChat(string.format(T(prefixJa .. "完成品コンテナ (#%d) を設定しました。", prefixEn .. "Output container set (#%d)."), objId), true)
		end
	end
	NBC.SaveSettings()
	if UpdateUI then pcall(UpdateUI) end
end

----------------------------------------------------------------
-- 11. Modern Theme-Aware Compact Window UI (Artemis.UI)
----------------------------------------------------------------
local RenderHelpDialog

UpdateUI = function()
	if not NBC.WindowBuilt or not DoesWindowNameExist(NBC.WIN_NAME) then return end
	local UI = Artemis and Artemis.UI
	if not UI then return end

	local w = NBC.WIN_NAME
	local S_ = NBC.Settings
	local R  = NBC.Run
	local isFukiya = (S_.activeTab == "fukiya")
	local mode = isFukiya and "fukiya" or "belt"

	-- Tab switcher bar highlight
	UI.SetButtonStyle(w .. "BtnTabBelt",   (not isFukiya) and "primary" or "default", T("毒手裏剣ベルト", "Shuriken Belt"))
	UI.SetButtonStyle(w .. "BtnTabFukiya", isFukiya and "primary" or "default",       T("毒吹き矢 (Fukiya)", "Poison Fukiya"))

	-- Target Count label & EditBox
	UI.SetText(w .. "CountLbl", isFukiya
		and T("① 作成する吹き矢本数（Deadly Poison 固定）", "1. Target Fukiya Count (Deadly Poison)")
		or  T("① 作成するベルト本数（Deadly Poison 固定）", "1. Target Belt Count (Deadly Poison)"))

	local curTarget = isFukiya and S_.fukiyaTargetCount or S_.targetCount
	if UI.SetEditBoxText and not R.active then
		UI.SetEditBoxText(w .. "CountEdit", tostring(curTarget))
	end

	-- Container Labels (independent per tab)
	local savedSrc  = GetSavedSrcBagId(mode)
	local savedDest = GetSavedDestBagId(mode)
	local effSrc    = AutoDetectSourceBagId(mode)
	local srcTxt
	if savedSrc > 0 then
		srcTxt = string.format("#%d (%s)", savedSrc, IsContainerOpen(savedSrc) and T("開", "Open") or T("閉", "Closed"))
	elseif effSrc > 0 then
		srcTxt = string.format("%s (#%d)", T("自動検出", "Auto"), effSrc)
	else
		srcTxt = T("未指定（開いている箱を自動検出）", "Auto-detect open box")
	end
	UI.SetText(w .. "SrcVal", srcTxt)

	local destTxt
	if savedDest > 0 then
		destTxt = string.format("#%d (%s)", savedDest, IsContainerOpen(savedDest) and T("開", "Open") or T("閉", "Closed"))
	else
		destTxt = T("バックパックに残す", "Keep in Backpack")
	end
	UI.SetText(w .. "DestVal", destTxt)

	-- Live Material Inventory Summary (Backpack + Source Container)
	local bpC  = CountContainerMaterials(GetBackpackId())
	local srcC = (effSrc > 0 and IsContainerOpen(effSrc)) and CountContainerMaterials(effSrc) or EmptyMaterialCounts()

	-- Step toggle button states
	local function setToggleStyle(btnName, enabled, labelJa, labelEn)
		local mark = enabled and "[ON] " or "[OFF] "
		UI.SetButtonStyle(btnName, enabled and "primary" or "default", mark .. T(labelJa, labelEn))
	end
	if isFukiya then
		setToggleStyle(w .. "TogBelt",   S_.fukiyaOptBody,        "吹き矢作成",   "Craft Fukiya")
		setToggleStyle(w .. "TogPoison", S_.fukiyaOptPoison,      "毒-激作成",    "Brew Poison")
		setToggleStyle(w .. "TogShuri",  S_.fukiyaOptDarts,       "矢作成(10ch)", "Craft Darts(10)")
		setToggleStyle(w .. "TogApply",  S_.fukiyaOptApplyPoison, "毒塗り",       "Apply Poison")
	else
		setToggleStyle(w .. "TogBelt",   S_.optCraftBelt,   "ベルト作成", "Craft Belt")
		setToggleStyle(w .. "TogPoison", S_.optCraftPoison, "毒-激作成",  "Brew Poison")
		setToggleStyle(w .. "TogShuri",  S_.optCraftShuri,  "手裏剣作成", "Craft Shuri")
		setToggleStyle(w .. "TogApply",  S_.optApplyPoison, "毒塗り",     "Apply Poison")
	end

	-- Middle option row: Belt Poison Mode vs Fukiya Wood Selector
	if DoesWindowNameExist(w .. "ModeLbl") then WindowSetShowing(w .. "ModeLbl", not isFukiya) end
	if DoesWindowNameExist(w .. "BtnMode10") then WindowSetShowing(w .. "BtnMode10", not isFukiya) end
	if DoesWindowNameExist(w .. "BtnMode2") then WindowSetShowing(w .. "BtnMode2", not isFukiya) end
	if DoesWindowNameExist(w .. "WoodLbl") then WindowSetShowing(w .. "WoodLbl", isFukiya) end
	if DoesWindowNameExist(w .. "BtnWoodCycle") then WindowSetShowing(w .. "BtnWoodCycle", isFukiya) end

	local activeWoodSpec, activeWoodQty = ResolveFukiyaWoodSpec(bpC, srcC)
	if isFukiya then
		local wMode = math.floor(tonumber(S_.fukiyaWoodMode) or 0)
		local wBtnTxt
		if wMode == 0 then
			wBtnTxt = string.format(
				T("木材: 自動（検出: %s / %d枚） [クリック切替]", "Wood: Auto (Detected: %s / %d) [Click to Cycle]"),
				T(activeWoodSpec.nameJa, activeWoodSpec.nameEn), activeWoodQty
			)
		else
			wBtnTxt = string.format(
				T("木材: %s [固定]（在庫: %d枚） [クリック切替]", "Wood: %s [Fixed] (Stock: %d) [Click to Cycle]"),
				T(activeWoodSpec.nameJa, activeWoodSpec.nameEn), activeWoodQty
			)
		end
		UI.SetButtonStyle(w .. "BtnWoodCycle", (wMode == 0) and "default" or "primary", wBtnTxt)

		-- Fukiya Maker's Mark toggle
		if S_.fukiyaMark then
			UI.SetButtonStyle(w .. "BtnMarkOn",  "primary", T("● 吹き矢銘: 入れる", "* Fukiya Mark: ON"))
			UI.SetButtonStyle(w .. "BtnMarkOff", "default", T("○ 吹き矢銘: なし",   "o Fukiya Mark: OFF"))
		else
			UI.SetButtonStyle(w .. "BtnMarkOn",  "default", T("○ 吹き矢銘: 入れる", "o Fukiya Mark: ON"))
			UI.SetButtonStyle(w .. "BtnMarkOff", "primary", T("● 吹き矢銘: なし",   "* Fukiya Mark: OFF"))
		end
	else
		-- Belt Poison Mode toggle
		if S_.optBatch10Mode then
			UI.SetButtonStyle(w .. "BtnMode10", "primary", T("● 10ch まとめ塗り (毒1本)", "* 10ch Merge (1 Pot)"))
			UI.SetButtonStyle(w .. "BtnMode2",  "default", T("○ 2ch 個別塗り (毒5本)",   "o 2ch Indiv (5 Pots)"))
		else
			UI.SetButtonStyle(w .. "BtnMode10", "default", T("○ 10ch まとめ塗り (毒1本)", "o 10ch Merge (1 Pot)"))
			UI.SetButtonStyle(w .. "BtnMode2",  "primary", T("● 2ch 個別塗り (毒5本)",   "* 2ch Indiv (5 Pots)"))
		end

		-- Belt Maker's Mark toggle
		if S_.optBeltMark then
			UI.SetButtonStyle(w .. "BtnMarkOn",  "primary", T("● ベルト銘: 入れる", "* Belt Mark: ON"))
			UI.SetButtonStyle(w .. "BtnMarkOff", "default", T("○ ベルト銘: なし",   "o Belt Mark: OFF"))
		else
			UI.SetButtonStyle(w .. "BtnMarkOn",  "default", T("○ ベルト銘: 入れる", "o Belt Mark: ON"))
			UI.SetButtonStyle(w .. "BtnMarkOff", "primary", T("● ベルト銘: なし",   "* Belt Mark: OFF"))
		end
	end

	-- Start / Stop button styles
	if R.active then
		UI.SetButtonStyle(w .. "BtnStart", "default", T("実行中...", "Running..."))
		UI.SetButtonStyle(w .. "BtnStop",  "danger",  T("■ 緊急停止", "[STOP] Abort"))
	else
		UI.SetButtonStyle(w .. "BtnStart", "primary", T("▶ 作成開始", "> Start Crafting"))
		UI.SetButtonStyle(w .. "BtnStop",  "default", T("■ 停止", "[STOP] Stop"))
	end

	-- Progress Gauge & Status (with live elapsed crafting timer mm:ss)
	local ratio = 0
	if R.beltTarget > 0 then
		ratio = math.max(0, math.min(1, R.beltDone / R.beltTarget))
	end
	if UI.SetGauge then
		local rightTxt
		if R.active then
			local elapsed = math.max(0, NowSec() - (tonumber(R.runStartedAt) or NowSec()))
			rightTxt = string.format("%d / %d (%s)", R.beltDone, R.beltTarget, FormatDuration(elapsed))
		elseif (tonumber(R.totalElapsedSec) or 0) > 0 then
			rightTxt = string.format("%d / %d (%s)", R.beltDone, R.beltTarget, FormatDuration(R.totalElapsedSec))
		else
			rightTxt = string.format("0 / %d (00:00)", curTarget)
		end
		UI.SetGauge(w .. "ProgGauge", ratio, R.statusText, rightTxt)
	end
	UI.SetText(w .. "DetailLbl", R.detailText)

	local totI  = bpC.iron + srcC.iron
	local totB  = bpC.bottles + srcC.bottles
	local totNS = bpC.nightshade + srcC.nightshade
	local totDP = bpC.deadlyPot + srcC.deadlyPot
	local matLine
	if isFukiya then
		matLine = string.format(
			T("在庫 | %s:%d 鉄:%d 瓶:%d NS:%d 毒-激:%d", "Stock | %s:%d Iron:%d Btl:%d NS:%d DPot:%d"),
			T(activeWoodSpec.nameJa, activeWoodSpec.nameEn), activeWoodQty, totI, totB, totNS, totDP
		)
	else
		local totL = bpC.leather + srcC.leather
		matLine = string.format(
			T("在庫合計 | 皮:%d  鉄:%d  空き瓶:%d  NS:%d  毒-激:%d", "Total Stock | Leather:%d  Iron:%d  Bottle:%d  NS:%d  DPot:%d"),
			totL, totI, totB, totNS, totDP
		)
	end
	UI.SetText(w .. "StockLbl", matLine)
	if RenderLogPanel then pcall(RenderLogPanel) end
end

RenderLogPanel = function()
	if not NBC.WindowBuilt or not DoesWindowNameExist(NBC.WIN_NAME) then return end
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local w = NBC.WIN_NAME
	local rows = NBC.LOG_VIEW_ROWS or 9
	local total = #NBC.LogLines
	local maxOff = math.max(0, total - rows)
	local off = math.max(0, math.min(maxOff, tonumber(NBC.LogScrollOffset) or 0))
	NBC.LogScrollOffset = off
	local endIdx   = math.max(0, total - off)
	local startIdx = math.max(1, endIdx - rows + 1)

	local isLight = (Artemis and Artemis.ThemeManager and Artemis.ThemeManager.IsLightTheme and Artemis.ThemeManager.IsLightTheme()) == true
	local colMap = isLight and {
		info = { r = 38,  g = 34,  b = 28 },
		ok   = { r = 18,  g = 115, b = 48 },
		warn = { r = 155, g = 88,  b = 8 },
		err  = { r = 175, g = 28,  b = 28 },
	} or {
		info = { r = 215, g = 228, b = 245 },
		ok   = { r = 110, g = 240, b = 155 },
		warn = { r = 255, g = 210, b = 95 },
		err  = { r = 255, g = 115, b = 115 },
	}
	for i = 1, rows do
		local lbl = w .. "LogRow" .. tostring(i)
		local entry = NBC.LogLines[startIdx + i - 1]
		if entry then
			UI.SetText(lbl, entry.text, colMap[entry.level] or colMap.info)
		else
			UI.SetText(lbl, "", colMap.info)
		end
	end

	-- Update log header scroll position indicator
	if DoesWindowNameExist(w .. "LogTitle") then
		local titleTxt
		if total == 0 then
			titleTxt = T("④ 作成ログ (0件)", "4. Crafting Log (0)")
		elseif off == 0 then
			titleTxt = string.format(T("④ 作成ログ (最新 %d件)", "4. Log (Latest %d)"), total)
		else
			titleTxt = string.format(T("④ 作成ログ (%d-%d/%d)", "4. Log (%d-%d/%d)"), startIdx, endIdx, total)
		end
		UI.SetText(w .. "LogTitle", titleTxt)
	end
end

local function GetHelpLines()
	if NBC.Settings.activeTab == "fukiya" then
		if IsEn() then
			return {
				{ kind = "sec",  text = "1. Recommended Character Skill Build (Poison Fukiya)" },
				{ kind = "item", text = "  Carpentry : 60.0+ (Rec. 80-100 / Crafts Fukiya, 8 Wood)" },
				{ kind = "item", text = "  Bowcraft  : 50.0+ (Rec. 70-100 / Crafts Fukiya Darts, 1 Wood/dart)" },
				{ kind = "item", text = "  Alchemy   : 100.0 (GM) Required (Deadly Poison: ~20% base)" },
				{ kind = "item", text = "  Poisoning : 100.0 (GM) Required (Apply Deadly Poison to 10ch Darts)" },
				{ kind = "item", text = "  Tinkering : 60.0+ (Optional, Rec. 80-100 / Craft Saw/Fletcher)" },
				{ kind = "tip",  text = "  * Rec. Gear: Alchemy Bonus % Talisman (+27% -> ~47% success)" },
				{ kind = "gap",  text = "" },
				{ kind = "sec",  text = "2. Materials to Prepare (Fukiya Source Box or Backpack)" },
				{ kind = "item", text = "  Wood (Boards/Logs) : 18 per Fukiya (8 body + 10 darts)" },
				{ kind = "item", text = "    Supports all 7 wood types (Plain / Oak / Ash / Yew / Heartwood /" },
				{ kind = "item", text = "    Bloodwood / Frostwood). Auto picks the most abundant wood." },
				{ kind = "item", text = "  Nightshade         : 8 per brew (extra needed for failed brews)" },
				{ kind = "item", text = "  Empty Bottles      : 1 per Fukiya" },
				{ kind = "item", text = "  Iron Ingots        : Optional (for Tinkering craft tools)" },
				{ kind = "tip",  text = "  * MultiMake safety: pulls exact 8 wood for Fukiya and 10 for Darts!" },
				{ kind = "gap",  text = "" },
				{ kind = "sec",  text = "3. Tools to Prepare (Backpack or Source Box)" },
				{ kind = "item", text = "  Carpentry Tool  : Saw / Dovetail Saw / Hammer / Plane etc." },
				{ kind = "item", text = "  Fletcher's Tool : Crafts Fukiya Darts (exact 10ch per craft)" },
				{ kind = "item", text = "  Mortar & Pestle : Brews Deadly Poison potions" },
				{ kind = "item", text = "  Tinker's Tools  : Recommended! With Iron Ingots, crafts" },
				{ kind = "tip",  text = "    missing Saw, Fletcher's Tools, Mortar & spare Tinker's Tools." },
				{ kind = "gap",  text = "" },
				{ kind = "sec",  text = "4. How to Use & Pipeline" },
				{ kind = "item", text = "  - Source & Output boxes are saved separately from the Belt tab." },
				{ kind = "item", text = "  - Flow: Fukiya -> 10ch Darts -> Merge/Unload 10ch -> Deadly Poison" },
				{ kind = "item", text = "    -> Reload into Fukiya -> Store in Output Box." },
				{ kind = "item", text = "  - 1-slot Hotbar (HB) starts whichever tab was selected last." },
			}
		end
		return {
			{ kind = "sec",  text = "■ 1. 推奨キャラクターのスキル構成（毒吹き矢タブ）" },
			{ kind = "item", text = "  大工 (Carpentry)     : 60.0以上（推奨 80〜100 / 吹き矢本体・木材8）" },
			{ kind = "item", text = "  弓矢作成 (Bowcraft)  : 50.0以上（推奨 70〜100 / 吹き矢の矢・木材1/本）" },
			{ kind = "item", text = "  錬金術 (Alchemy)     : 100.0 (GM) 前提（毒-激 調合・GM単体20%）" },
			{ kind = "item", text = "  毒 (Poisoning)       : 100.0 (GM) 前提（10ch矢への毒-激塗布）" },
			{ kind = "item", text = "  細工 (Tinkering)     : 60.0以上（任意・大工/弓矢/乳鉢の作成）" },
			{ kind = "tip",  text = "  ※ 推奨装備: Alchemy [錬金術] ボーナス付きタリスマン（例:+27%で47%）" },
			{ kind = "gap",  text = "" },
			{ kind = "sec",  text = "■ 2. 準備する素材（吹き矢用の素材箱 または バックパック）" },
			{ kind = "item", text = "  木材 (板 / 丸太)     : 吹き矢1本につき 18枚（本体8 + 矢10）" },
			{ kind = "item", text = "    通常/Oak/Ash/Yew/Heartwood/Bloodwood/Frostwood 全7種対応" },
			{ kind = "item", text = "    「自動」は素材箱＋鞄で最多の木材を自動選択します" },
			{ kind = "item", text = "  ナイトシェード (NS)  : 調合1回 8 個（失敗消費あり）" },
			{ kind = "item", text = "  空き瓶 (Empty Bottle): 吹き矢1本につき 1本" },
			{ kind = "item", text = "  鉄インゴット (通常色): 細工による道具自動補充を使う場合に用意" },
			{ kind = "tip",  text = "  ※ 矢はMultiMake仕様のため、本体8枚・矢10枚と分けて精密補充します" },
			{ kind = "gap",  text = "" },
			{ kind = "sec",  text = "■ 3. 準備する道具（バックパック または 素材箱）" },
			{ kind = "item", text = "  大工道具 (ノコギリ等)      : 吹き矢本体作成用" },
			{ kind = "item", text = "  弓矢作成ツール (Fletcher)  : 吹き矢の矢作成用" },
			{ kind = "item", text = "  乳鉢 / すり鉢 (Mortar)     : 毒-激ポーション調合用" },
			{ kind = "item", text = "  細工道具 (Tinker's Tools)  : 推奨（鉄インゴットがあれば大工道具・" },
			{ kind = "tip",  text = "    弓矢作成ツール・乳鉢・予備細工道具を壊れても自動補充します）" },
			{ kind = "gap",  text = "" },
			{ kind = "sec",  text = "■ 4. 実行手順と作成工程" },
			{ kind = "item", text = "  1) 素材箱・完成箱はベルトタブとは独立して別々に保存できます" },
			{ kind = "item", text = "  2) 工程: 吹き矢作成 ➔ 矢作成(10ch) ➔ 装填/取り出し ➔ 毒塗り ➔ 再装填" },
			{ kind = "item", text = "  3) 既存の矢(50ch等)が鞄にあれば自動で10ch切り出して優先再利用します" },
			{ kind = "item", text = "  4) 1枠ホットバー(HB登録)は最後に選択したタブでそのまま開始します" },
		}
	end
	if IsEn() then
		return {
			{ kind = "sec",  text = "1. Recommended Character Skill Build" },
			{ kind = "item", text = "  Tailoring     : 50.0+ (Rec. 70-100 / Leather Ninja Belt)" },
			{ kind = "item", text = "  Blacksmithing : 50.0+ (Rec. 80-100 / Shuriken, near Forge+Anvil)" },
			{ kind = "item", text = "  Alchemy       : 100.0 (GM) Required (Deadly Poison: ~20% base)" },
			{ kind = "item", text = "  Poisoning     : 100.0 (GM) Required (Apply Deadly Poison)" },
			{ kind = "item", text = "  Tinkering     : 50.0+ (Optional, Rec. 80-100 / Craft tools)" },
			{ kind = "tip",  text = "  * Rec. Gear: Alchemy Bonus % Talisman (+27% -> ~47% success)" },
			{ kind = "gap",  text = "" },
			{ kind = "sec",  text = "2. Materials to Prepare (Source Box or Backpack)" },
			{ kind = "item", text = "  Leather / Hides : 5 per belt" },
			{ kind = "item", text = "  Iron Ingots     : 25 per belt (+ extra for Tinker auto-tools)" },
			{ kind = "item", text = "  Nightshade      : 8 per brew (extra needed for failed brews)" },
			{ kind = "item", text = "                    (5x more in 2ch Individual mode)" },
			{ kind = "item", text = "  Empty Bottles   : 1/belt (10ch Merge) or 5/belt (2ch Indiv)" },
			{ kind = "tip",  text = "  * Existing empty belts & Deadly Poison in backpack are reused!" },
			{ kind = "gap",  text = "" },
			{ kind = "sec",  text = "3. Tools to Prepare (Backpack or Source Box)" },
			{ kind = "item", text = "  Sewing Kit         : Crafts Leather Ninja Belts" },
			{ kind = "item", text = "  Smith Hammer/Tongs : Crafts Shurikens (2ch per craft)" },
			{ kind = "item", text = "  Mortar & Pestle    : Brews Deadly Poison potions" },
			{ kind = "item", text = "  Tinker's Tools     : Recommended! With Iron Ingots, crafts" },
			{ kind = "tip",  text = "    missing Sewing Kits, Mortars, Tongs & spare Tinker's Tools." },
			{ kind = "gap",  text = "" },
			{ kind = "sec",  text = "4. How to Use & Safety Notes" },
			{ kind = "item", text = "  - Stand within 2 tiles of Forge, Anvil, and Source Box (Peace Mode)." },
			{ kind = "item", text = "  - Pick Source/Output containers (click own backpack to keep in BP)." },
			{ kind = "item", text = "  - Set count, steps, poison mode, and Belt Mark (ON/OFF), then Start." },
			{ kind = "item", text = "  - Auto-stops safely on War Mode or movement. Scroll log with wheel." },
		}
	end
	return {
		{ kind = "sec",  text = "■ 1. 推奨キャラクターのスキル構成" },
		{ kind = "item", text = "  裁縫 (Tailoring)     : 50.0以上（推奨 70〜100 / 忍者皮帯 作成）" },
		{ kind = "item", text = "  鍛冶 (Blacksmithing) : 50.0以上（推奨 80〜100 / 手裏剣 作成）" },
		{ kind = "item", text = "  錬金術 (Alchemy)     : 100.0 (GM) 前提（毒-激 調合・GM単体20%）" },
		{ kind = "item", text = "  毒 (Poisoning)       : 100.0 (GM) 前提（毒-激 の手裏剣塗布）" },
		{ kind = "item", text = "  細工 (Tinkering)     : 50.0以上（任意・推奨 80〜100 / 道具の作成）" },
		{ kind = "tip",  text = "  ※ 推奨装備: Alchemy [錬金術] ボーナス付きタリスマン（例:+27%で47%）" },
		{ kind = "gap",  text = "" },
		{ kind = "sec",  text = "■ 2. 準備する素材（素材コンテナ または バックパック）" },
		{ kind = "item", text = "  皮 (Leather / Hides) : ベルト1本につき 5 枚" },
		{ kind = "item", text = "  鉄インゴット (通常色): ベルト1本につき 25 個（細工補充用に多め推奨）" },
		{ kind = "item", text = "  ナイトシェード (NS)  : 調合1回 8 個（失敗消費あり・タリス装備で大幅節約）" },
		{ kind = "item", text = "                        ※「2ch 個別塗り」時は毒5本分のため約5倍必要" },
		{ kind = "item", text = "  空き瓶 (Empty Bottle): 10chまとめ塗り=1本 / 2ch個別塗り=5本（1ベルト）" },
		{ kind = "tip",  text = "  ※ バックパックに空の忍者ベルト・毒-激がある場合は自動で優先利用します" },
		{ kind = "gap",  text = "" },
		{ kind = "sec",  text = "■ 3. 準備する道具（バックパック または 素材コンテナ）" },
		{ kind = "item", text = "  裁縫道具 (Sewing Kit)      : 忍者ベルト作成用" },
		{ kind = "item", text = "  鍛冶道具 (ハンマー/トング) : 手裏剣作成用（フォージ＆アンビル付近）" },
		{ kind = "item", text = "  乳鉢 / すり鉢 (Mortar)     : 毒-激ポーション調合用" },
		{ kind = "item", text = "  細工道具 (Tinker's Tools)  : 推奨（1〜2個＋通常色インゴットがあれば" },
		{ kind = "tip",  text = "    裁縫道具・乳鉢・トングが壊れても細工で作成、残1個で予備細工道具も作成）" },
		{ kind = "gap",  text = "" },
		{ kind = "sec",  text = "■ 4. 実行手順と安全機能" },
		{ kind = "item", text = "  1) フォージ＆アンビルと素材箱に届く位置（2マス以内）で平和モードにする" },
		{ kind = "item", text = "  2)「素材箱を指定」「完成箱を指定」で箱をクリック（鞄指定でBP残留）" },
		{ kind = "item", text = "  3) 本数・工程ON/OFF・毒塗り方式・ベルト銘を選び [▶ 作成開始] を押す" },
		{ kind = "item", text = "  4) 戦闘モード(WAR)切替・移動時は自動安全停止。ログはホイール/▲▼で閲覧可" },
	}
end

RenderHelpDialog = function()
	if not NBC.HelpBuilt or not DoesWindowNameExist(NBC.HELP_WIN_NAME) then return end
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local hw = NBC.HELP_WIN_NAME
	if DoesWindowNameExist(hw .. "Title") then
		UI.SetText(hw .. "Title", (NBC.Settings.activeTab == "fukiya")
			and T("毒吹き矢 作成 ヘルプ（スキル・素材・道具）", "Poison Fukiya Crafter Help (Skills, Mats & Tools)")
			or  T("毒手裏剣ベルト作成 ヘルプ（スキル・素材・道具）", "Ninja Belt Crafter Help (Skills, Mats & Tools)"))
	end
	local lines = GetHelpLines()
	local rows = NBC.HELP_ROWS or 22
	local total = #lines
	local maxOff = math.max(0, total - rows)
	local off = math.max(0, math.min(maxOff, tonumber(NBC.HelpScrollOffset) or 0))
	NBC.HelpScrollOffset = off

	local isLight = (Artemis and Artemis.ThemeManager and Artemis.ThemeManager.IsLightTheme and Artemis.ThemeManager.IsLightTheme()) == true
	local colMap = isLight and {
		sec  = { r = 18,  g = 78,  b = 148 },
		item = { r = 36,  g = 32,  b = 26 },
		tip  = { r = 20,  g = 115, b = 52 },
		gap  = { r = 36,  g = 32,  b = 26 },
	} or {
		sec  = { r = 110, g = 205, b = 255 },
		item = { r = 225, g = 234, b = 248 },
		tip  = { r = 120, g = 240, b = 165 },
		gap  = { r = 225, g = 234, b = 248 },
	}
	for i = 1, rows do
		local entry = lines[off + i]
		local lbl = hw .. "Row" .. tostring(i)
		if entry then
			UI.SetText(lbl, entry.text, colMap[entry.kind] or colMap.item)
		else
			UI.SetText(lbl, "", colMap.item)
		end
	end
	if DoesWindowNameExist(hw .. "PageLbl") then
		local endRow = math.min(total, off + rows)
		UI.SetText(hw .. "PageLbl", string.format("%d-%d / %d", math.min(total, off + 1), endRow, total))
	end
end

function NBC.ScrollHelpBy(deltaLines)
	local lines = GetHelpLines()
	local rows = NBC.HELP_ROWS or 22
	local maxOff = math.max(0, #lines - rows)
	local cur = tonumber(NBC.HelpScrollOffset) or 0
	NBC.HelpScrollOffset = math.max(0, math.min(maxOff, cur + (tonumber(deltaLines) or 0)))
	RenderHelpDialog()
end

function NBC.BuildHelpWindow()
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local hw = NBC.HELP_WIN_NAME
	if DoesWindowNameExist(hw) then
		NBC.HelpBuilt = true
		return
	end

	UI.CreateWindow({
		name     = hw,
		width    = NBC.HELP_WIN_W,
		height   = NBC.HELP_WIN_H,
		movable  = true,
		savePos  = true,
		x        = 680,
		y        = 140,
		layer    = "secondary",
		onMouseWheel = function(_, _, _, delta)
			local d = tonumber(delta) or 0
			if d > 0 then
				NBC.ScrollHelpBy(-3)
			elseif d < 0 then
				NBC.ScrollHelpBy(3)
			end
		end,
	})

	UI.CreateLabel(hw, hw .. "Title", {
		text      = T("毒手裏剣ベルト作成 ヘルプ（スキル・素材・道具）", "Ninja Belt Crafter Help (Skills, Mats & Tools)"),
		font      = "UO_Chat_UMEGOTHIC_15pt",
		fontScale = 0.88,
		x         = 14,
		y         = 10,
		width     = NBC.HELP_WIN_W - 56,
		height    = 24,
	})
	UI.CreateButton(hw, hw .. "BtnCloseX", {
		text          = "X",
		isCloseButton = true,
		noStripe      = true,
		x             = NBC.HELP_WIN_W - 34,
		y             = 8,
		width         = 24,
		height        = 24,
		tooltip       = T("ヘルプを閉じます", "Close help dialog"),
		onClick       = function()
			WindowSetShowing(hw, false)
		end,
	})
	UI.CreateDivider(hw, hw .. "DivTop", { x = 12, y = 38, width = NBC.HELP_WIN_W - 24 })

	UI.CreateCard(hw, hw .. "CardBody", { x = 12, y = 46, width = NBC.HELP_WIN_W - 24, height = NBC.HELP_WIN_H - 96 })
	local rows = NBC.HELP_ROWS or 22
	for i = 1, rows do
		UI.CreateLabel(hw .. "CardBody", hw .. "Row" .. tostring(i), {
			text      = "",
			font      = "UO_Chat_UMEGOTHIC_13pt",
			fontScale = 0.86,
			x         = 10,
			y         = 8 + (i - 1) * 19,
			width     = NBC.HELP_WIN_W - 44,
			height    = 19,
		})
	end

	-- Footer: Scroll controls + Close button
	local footY = NBC.HELP_WIN_H - 40
	UI.CreateButton(hw, hw .. "BtnUp", {
		text      = "▲",
		noStripe  = true,
		x         = 14,
		y         = footY,
		width     = 34,
		height    = 26,
		tooltip   = T("ヘルプを上にスクロールします（マウスホイール対応）", "Scroll help up (MouseWheel supported)"),
		onClick   = function() NBC.ScrollHelpBy(-4) end,
	})
	UI.CreateButton(hw, hw .. "BtnDn", {
		text      = "▼",
		noStripe  = true,
		x         = 52,
		y         = footY,
		width     = 34,
		height    = 26,
		tooltip   = T("ヘルプを下にスクロールします（マウスホイール対応）", "Scroll help down (MouseWheel supported)"),
		onClick   = function() NBC.ScrollHelpBy(4) end,
	})
	UI.CreateLabel(hw, hw .. "PageLbl", {
		text      = "",
		fontScale = 0.78,
		x         = 96,
		y         = footY + 5,
		width     = 140,
		height    = 18,
	})
	UI.CreateButton(hw, hw .. "BtnClose", {
		text      = T("閉じる", "Close"),
		style     = "primary",
		noStripe  = true,
		x         = NBC.HELP_WIN_W - 106,
		y         = footY,
		width     = 92,
		height    = 26,
		tooltip   = T("ヘルプダイアログを閉じます", "Close help dialog"),
		onClick   = function()
			WindowSetShowing(hw, false)
		end,
	})

	NBC.HelpBuilt = true
	RenderHelpDialog()
end

function NBC.ToggleHelpDialog()
	if not NBC.HelpBuilt or not DoesWindowNameExist(NBC.HELP_WIN_NAME) then
		NBC.HelpScrollOffset = 0
		NBC.BuildHelpWindow()
		if DoesWindowNameExist(NBC.HELP_WIN_NAME) then
			WindowSetShowing(NBC.HELP_WIN_NAME, true)
			RenderHelpDialog()
		end
		return
	end
	local showing = WindowGetShowing(NBC.HELP_WIN_NAME) == true
	WindowSetShowing(NBC.HELP_WIN_NAME, not showing)
	if not showing then
		NBC.HelpScrollOffset = 0
		RenderHelpDialog()
	end
end

local function AdjustCount(delta)
	if NBC.Run.active then return end
	FlushActiveTabCountFromEditBox()
	if NBC.Settings.activeTab == "fukiya" then
		local cur = tonumber(NBC.Settings.fukiyaTargetCount) or 1
		NBC.Settings.fukiyaTargetCount = math.max(1, math.min(99, cur + delta))
	else
		local cur = tonumber(NBC.Settings.targetCount) or 1
		NBC.Settings.targetCount = math.max(1, math.min(99, cur + delta))
	end
	NBC.SaveSettings()
	UpdateUI()
end

function NBC.SwitchTab(newTab)
	if NBC.Run.active then
		NotifyChat(T("実行中はタブを切り替えられません。停止してから切り替えてください。", "Cannot switch tabs while crafting is running."), false)
		return
	end
	local tab = (newTab == "fukiya") and "fukiya" or "belt"
	if NBC.Settings.activeTab == tab then return end
	FlushActiveTabCountFromEditBox()
	NBC.Settings.activeTab = tab
	NBC.SaveSettings()
	NBC.HelpScrollOffset = 0
	UpdateUI()
	if NBC.HelpBuilt and DoesWindowNameExist(NBC.HELP_WIN_NAME) and WindowGetShowing(NBC.HELP_WIN_NAME) then
		RenderHelpDialog()
	end
end

function NBC.BuildWindow()
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local w = NBC.WIN_NAME
	if DoesWindowNameExist(w) then
		NBC.WindowBuilt = true
		return
	end

	UI.CreateWindow({
		name     = w,
		width    = NBC.WIN_W,
		height   = NBC.WIN_H,
		movable  = true,
		savePos  = true,
		x        = 220,
		y        = 120,
		layer    = "default",
		onMouseWheel = function(_, _, _, delta)
			local d = tonumber(delta) or 0
			if d > 0 then
				NBC.ScrollLogBy(2)
			elseif d < 0 then
				NBC.ScrollLogBy(-2)
			end
		end,
	})

	-- Header
	UI.CreateLabel(w, w .. "Title", {
		text      = T("毒手裏剣ベルト / 毒吹き矢 作成", "Ninja Belt & Fukiya Crafter"),
		font      = "UO_Chat_UMEGOTHIC_15pt",
		fontScale = 0.88,
		x         = 14,
		y         = 10,
		width     = 318,
		height    = 24,
	})
	UI.CreateButton(w, w .. "BtnHelp", {
		text      = T("？ヘルプ", "? Help"),
		style     = "default",
		noStripe  = true,
		x         = NBC.WIN_W - 108,
		y         = 8,
		width     = 68,
		height    = 24,
		fontScale = 0.78,
		tooltip   = T("推奨スキル構成・準備する素材・道具・使い方のヘルプを開きます", "Open help dialog (recommended skills, materials, tools & usage)"),
		onClick   = function()
			NBC.ToggleHelpDialog()
		end,
	})
	UI.CreateButton(w, w .. "BtnClose", {
		text          = "X",
		isCloseButton = true,
		noStripe      = true,
		x             = NBC.WIN_W - 34,
		y             = 8,
		width         = 24,
		height        = 24,
		tooltip       = T("ウィンドウを閉じます（作成中の処理は継続します）", "Close window (active crafting continues in background)"),
		onClick       = function()
			WindowSetShowing(w, false)
		end,
	})
	UI.CreateDivider(w, w .. "DivTop", { x = 12, y = 38, width = NBC.WIN_W - 24 })

	-- Tab Switcher Bar (Belt vs Poison Fukiya, locked while running)
	UI.CreateButton(w, w .. "BtnTabBelt", {
		text      = T("毒手裏剣ベルト", "Shuriken Belt"),
		style     = "primary",
		noStripe  = true,
		x         = 12,
		y         = 44,
		width     = 208,
		height    = 28,
		fontScale = 0.82,
		tooltip   = T("毒手裏剣入り忍者ベルトの作成タブへ切り替えます（裁縫＋鍛冶＋錬金＋毒）", "Switch to Poisoned Shuriken Ninja Belt Crafter tab"),
		onClick   = function() NBC.SwitchTab("belt") end,
	})
	UI.CreateButton(w, w .. "BtnTabFukiya", {
		text      = T("毒吹き矢 (Fukiya)", "Poison Fukiya"),
		style     = "default",
		noStripe  = true,
		x         = 228,
		y         = 44,
		width     = 208,
		height    = 28,
		fontScale = 0.82,
		tooltip   = T("毒吹き矢（Fukiya）の作成タブへ切り替えます（大工＋弓矢作成＋錬金＋毒）", "Switch to Deadly-Poisoned Fukiya Crafter tab"),
		onClick   = function() NBC.SwitchTab("fukiya") end,
	})

	-- Section 1: Target Count Card (y = 80)
	UI.CreateCard(w, w .. "CardCount", { x = 12, y = 80, width = NBC.WIN_W - 24, height = 66 })
	UI.CreateLabel(w .. "CardCount", w .. "CountLbl", {
		text      = T("① 作成するベルト本数（Deadly Poison 固定）", "1. Target Belt Count (Deadly Poison)"),
		fontScale = 0.80,
		x         = 10,
		y         = 6,
		width     = 390,
		height    = 18,
	})
	UI.CreateButton(w .. "CardCount", w .. "BtnM5", {
		text = "-5", noStripe = true, x = 10, y = 30, width = 44, height = 26,
		tooltip = T("作成本数を 5 減らします", "Decrease count by 5"),
		onClick = function() AdjustCount(-5) end,
	})
	UI.CreateButton(w .. "CardCount", w .. "BtnM1", {
		text = "-1", noStripe = true, x = 58, y = 30, width = 44, height = 26,
		tooltip = T("作成本数を 1 減らします", "Decrease count by 1"),
		onClick = function() AdjustCount(-1) end,
	})
	UI.CreateEditBox(w .. "CardCount", w .. "CountEdit", {
		text = tostring((NBC.Settings.activeTab == "fukiya") and NBC.Settings.fukiyaTargetCount or NBC.Settings.targetCount),
		x = 108, y = 30, width = 68, height = 26,
	})
	UI.CreateButton(w .. "CardCount", w .. "BtnP1", {
		text = "+1", noStripe = true, x = 182, y = 30, width = 44, height = 26,
		tooltip = T("作成本数を 1 増やします", "Increase count by 1"),
		onClick = function() AdjustCount(1) end,
	})
	UI.CreateButton(w .. "CardCount", w .. "BtnP5", {
		text = "+5", noStripe = true, x = 230, y = 30, width = 44, height = 26,
		tooltip = T("作成本数を 5 増やします", "Increase count by 5"),
		onClick = function() AdjustCount(5) end,
	})
	UI.CreateButton(w .. "CardCount", w .. "BtnP10", {
		text = "+10", noStripe = true, x = 278, y = 30, width = 50, height = 26,
		tooltip = T("作成本数を 10 増やします", "Increase count by 10"),
		onClick = function() AdjustCount(10) end,
	})

	-- Section 2: Source & Output Containers (y = 154)
	UI.CreateCard(w, w .. "CardBags", { x = 12, y = 154, width = NBC.WIN_W - 24, height = 98 })
	UI.CreateLabel(w .. "CardBags", w .. "BagsLbl", {
		text      = T("② コンテナ設定（タブごとに独立保存：素材箱・完成箱）", "2. Containers (Saved per Tab: Source & Output)"),
		fontScale = 0.80,
		x         = 10,
		y         = 6,
		width     = 396,
		height    = 18,
	})
	UI.CreateButton(w .. "CardBags", w .. "BtnPickSrc", {
		text     = T("素材箱を指定", "Set Source"),
		noStripe = true,
		x        = 10,
		y        = 30,
		width    = 112,
		height   = 26,
		tooltip  = T("現在のタブ用の素材コンテナをターゲット指定します（自分のカバンで自動検出）", "Target the SOURCE container for the current tab (click own backpack for auto-detect)"),
		onClick  = function() NBC.StartTargetPick("src_bag") end,
	})
	UI.CreateLabel(w .. "CardBags", w .. "SrcVal", {
		text = "", fontScale = 0.78, x = 130, y = 34, width = 280, height = 20,
	})
	UI.CreateButton(w .. "CardBags", w .. "BtnPickDest", {
		text     = T("完成箱を指定", "Set Output"),
		noStripe = true,
		x        = 10,
		y        = 62,
		width    = 112,
		height   = 26,
		tooltip  = T("完成したアイテムを自動収納する箱を現在のタブ用に指定します（自分のカバンでバックパック残留）", "Target container to store finished items for the current tab (click own backpack to keep in BP)"),
		onClick  = function() NBC.StartTargetPick("dest_bag") end,
	})
	UI.CreateLabel(w .. "CardBags", w .. "DestVal", {
		text = "", fontScale = 0.78, x = 130, y = 66, width = 280, height = 20,
	})

	-- Section 3: Step Skip Toggles, Mode/Wood & Maker's Mark (y = 260)
	UI.CreateCard(w, w .. "CardOpts", { x = 12, y = 260, width = NBC.WIN_W - 24, height = 170 })
	UI.CreateLabel(w .. "CardOpts", w .. "OptsLbl", {
		text      = T("③ 工程ON/OFF（OFFの工程は既製品を使用してスキップ）", "3. Pipeline Steps (OFF skips & uses pre-made items)"),
		fontScale = 0.78,
		x         = 10,
		y         = 6,
		width     = 404,
		height    = 18,
	})
	local function mkStepBtn(btnId, bx, by, beltField, fukiyaField, tipJa, tipEn)
		UI.CreateButton(w .. "CardOpts", btnId, {
			text     = "",
			noStripe = true,
			x        = bx,
			y        = by,
			width    = 196,
			height   = 26,
			tooltip  = T(tipJa, tipEn),
			onClick  = function()
				if NBC.Run.active then return end
				local field = (NBC.Settings.activeTab == "fukiya") and fukiyaField or beltField
				NBC.Settings[field] = not NBC.Settings[field]
				NBC.SaveSettings()
				UpdateUI()
			end,
		})
	end
	mkStepBtn(w .. "TogBelt",   10,  28, "optCraftBelt",   "fukiyaOptBody",
		"ON: 本体（ベルト/吹き矢）を生産 / OFF: 既存の空本体を使用",
		"ON: Craft body (Belt/Fukiya) / OFF: Use existing empty body")
	mkStepBtn(w .. "TogPoison", 214, 28, "optCraftPoison", "fukiyaOptPoison",
		"ON: 錬金術で毒-激を調合（失敗時リトライ） / OFF: 既製の毒-激を使用",
		"ON: Brew Deadly Poison (retry on fail) / OFF: Use existing potions")
	mkStepBtn(w .. "TogShuri",  10,  60, "optCraftShuri",  "fukiyaOptDarts",
		"ON: 弾（手裏剣/吹き矢の矢）を生産 / OFF: 既存の弾を使用",
		"ON: Craft ammo (Shuriken/Darts) / OFF: Use existing ammo")
	mkStepBtn(w .. "TogApply",  214, 60, "optApplyPoison", "fukiyaOptApplyPoison",
		"ON: 毒スキル(Poisoning)で塗布 / OFF: 毒塗り済み弾を装填",
		"ON: Apply Deadly Poison via Poisoning skill / OFF: Load already poisoned")

	-- Belt Tab Row: Poison Mode (10ch vs 2ch)
	UI.CreateLabel(w .. "CardOpts", w .. "ModeLbl", {
		text      = T("毒塗り方式（10ch統合まとめ塗り / 2ch個別塗り）", "Poisoning Mode (10ch Merge vs 2ch Individual)"),
		fontScale = 0.76,
		x         = 10,
		y         = 92,
		width     = 404,
		height    = 16,
	})
	UI.CreateButton(w .. "CardOpts", w .. "BtnMode10", {
		text = "", noStripe = true, x = 10, y = 110, width = 196, height = 24,
		tooltip = T("2ch×5をベルトで10chにまとめて取り出し、毒-激1本・毒塗り1回で仕上げる省コスト方式", "Merge 5x2ch via belt -> Unload 10ch -> 1 Deadly Poison -> Reload"),
		onClick = function()
			if NBC.Run.active then return end
			NBC.Settings.optBatch10Mode = true
			NBC.SaveSettings()
			UpdateUI()
		end,
	})
	UI.CreateButton(w .. "CardOpts", w .. "BtnMode2", {
		text = "", noStripe = true, x = 214, y = 110, width = 196, height = 24,
		tooltip = T("2ch手裏剣1個ごとに毒-激を塗ってからベルトへ装填を5回繰り返す方式（毒5本使用）", "Poison each 2ch Shuriken individually & load x5 (uses 5 potions)"),
		onClick = function()
			if NBC.Run.active then return end
			NBC.Settings.optBatch10Mode = false
			NBC.SaveSettings()
			UpdateUI()
		end,
	})

	-- Fukiya Tab Row: Wood Type Selector (Auto = most abundant, or fixed Plain..Frostwood)
	UI.CreateLabel(w .. "CardOpts", w .. "WoodLbl", {
		text      = T("使用木材（自動 = 素材箱＋鞄で最多の木材 / クリックで全7種切替）", "Wood Type (Auto = Most Abundant in Box+BP / Click to Cycle)"),
		fontScale = 0.74,
		x         = 10,
		y         = 92,
		width     = 404,
		height    = 16,
	})
	UI.CreateButton(w .. "CardOpts", w .. "BtnWoodCycle", {
		text = "", noStripe = true, x = 10, y = 110, width = 400, height = 24,
		fontScale = 0.78,
		tooltip = T("大工・弓矢作成で使う木材を切り替えます（自動 ➔ 通常 ➔ Oak ➔ Ash ➔ Yew ➔ Heartwood ➔ Bloodwood ➔ Frostwood）", "Cycle wood type for Carpentry & Bowcraft (Auto -> Plain -> Oak -> Ash -> Yew -> Heartwood -> Bloodwood -> Frostwood)"),
		onClick = function()
			if NBC.Run.active then return end
			local cur = math.floor(tonumber(NBC.Settings.fukiyaWoodMode) or 0)
			NBC.Settings.fukiyaWoodMode = (cur + 1) % (#NBC.WOOD_TYPES + 1)
			NBC.SaveSettings()
			UpdateUI()
		end,
	})

	-- Shared Bottom Row: Maker's Mark ON/OFF (Belt Mark / Fukiya Mark per tab)
	UI.CreateButton(w .. "CardOpts", w .. "BtnMarkOn", {
		text = "", noStripe = true, x = 10, y = 140, width = 196, height = 24,
		tooltip = T("本体（忍者ベルト/吹き矢）作成時、銘（高品質時の作成者名）を入れます", "Set Maker's Mark to MARK ITEM when crafting body"),
		onClick = function()
			if NBC.Run.active then return end
			if NBC.Settings.activeTab == "fukiya" then
				NBC.Settings.fukiyaMark = true
			else
				NBC.Settings.optBeltMark = true
			end
			NBC.SaveSettings()
			UpdateUI()
		end,
	})
	UI.CreateButton(w .. "CardOpts", w .. "BtnMarkOff", {
		text = "", noStripe = true, x = 214, y = 140, width = 196, height = 24,
		tooltip = T("本体（忍者ベルト/吹き矢）作成時、銘を入れません（銘: なし）", "Set Maker's Mark to DO NOT MARK when crafting body"),
		onClick = function()
			if NBC.Run.active then return end
			if NBC.Settings.activeTab == "fukiya" then
				NBC.Settings.fukiyaMark = false
			else
				NBC.Settings.optBeltMark = false
			end
			NBC.SaveSettings()
			UpdateUI()
		end,
	})

	-- Section 4: Progress, Stock & Execute Controls (y = 438)
	UI.CreateCard(w, w .. "CardRun", { x = 12, y = 438, width = NBC.WIN_W - 24, height = 124 })
	UI.CreateGauge(w .. "CardRun", w .. "ProgGauge", {
		x = 10, y = 8, width = NBC.WIN_W - 44, height = 24,
		leftText = T("待機中", "Idle"), rightText = "0 / 1",
	})
	UI.CreateLabel(w .. "CardRun", w .. "DetailLbl", {
		text = "", fontScale = 0.76, x = 10, y = 36, width = NBC.WIN_W - 44, height = 18,
	})
	UI.CreateLabel(w .. "CardRun", w .. "StockLbl", {
		text = "", fontScale = 0.74, x = 10, y = 56, width = NBC.WIN_W - 44, height = 18,
	})
	UI.CreateButton(w .. "CardRun", w .. "BtnStart", {
		text     = T("▶ 作成開始", "> Start Crafting"),
		style    = "primary",
		noStripe = true,
		x        = 10,
		y        = 82,
		width    = 200,
		height   = 32,
		tooltip  = T("現在選択中タブ（毒手裏剣ベルト / 毒吹き矢）の作成を開始します", "Start crafting for the currently selected tab (Belt or Fukiya)"),
		onClick  = function() NBC.Start() end,
	})
	UI.CreateButton(w .. "CardRun", w .. "BtnStop", {
		text     = T("■ 停止", "[STOP] Stop"),
		style    = "default",
		noStripe = true,
		x        = 218,
		y        = 82,
		width    = 114,
		height   = 32,
		tooltip  = T("現在の作成処理を安全に即停止します", "Immediately stop current crafting run safely"),
		onClick  = function() NBC.Stop(T("ユーザー操作により停止しました。", "Stopped by user."), false) end,
	})
	UI.CreateButton(w .. "CardRun", w .. "BtnHotbar", {
		text     = T("HB登録", "Hotbar"),
		style    = "default",
		noStripe = true,
		x        = 338,
		y        = 82,
		width    = 72,
		height   = 32,
		tooltip  = T("最後に選択したタブで即起動できる1枠ホットバーを作成します", "Spawn a 1-slot hotbar button (runs whichever tab was selected last)"),
		onClick  = function() NBC.SpawnHotbarButton() end,
	})

	-- Section 5: Live Crafting & Diagnostic Log Panel (y = 570)
	UI.CreateCard(w, w .. "CardLog", { x = 12, y = 570, width = NBC.WIN_W - 24, height = 184 })
	UI.CreateLabel(w .. "CardLog", w .. "LogTitle", {
		text      = T("④ 作成ログ (0件)", "4. Crafting Log (0)"),
		fontScale = 0.76,
		x         = 10,
		y         = 6,
		width     = 180,
		height    = 18,
	})
	UI.CreateButton(w .. "CardLog", w .. "BtnDiag", {
		text      = T("事前チェック", "Check"),
		style     = "default",
		noStripe  = true,
		x         = 192,
		y         = 4,
		width     = 84,
		height    = 22,
		fontScale = 0.74,
		tooltip   = T("道具（裁縫・鍛冶・乳鉢・細工）や素材の有無、開いているガンプをログに出力して確認します", "Log availability of tools, materials, containers, and open gumps"),
		onClick   = function()
			NBC.RunPreflightDiagnostic(true)
			DumpOpenGumpsToLog("DIAG", true)
		end,
	})
	UI.CreateButton(w .. "CardLog", w .. "BtnLogUp", {
		text      = "▲",
		style     = "default",
		noStripe  = true,
		x         = 280,
		y         = 4,
		width     = 24,
		height    = 22,
		fontScale = 0.74,
		tooltip   = T("過去のログへ上にスクロールします（マウスホイール対応）", "Scroll log up to older entries (MouseWheel supported)"),
		onClick   = function() NBC.ScrollLogBy(3) end,
	})
	UI.CreateButton(w .. "CardLog", w .. "BtnLogDn", {
		text      = "▼",
		style     = "default",
		noStripe  = true,
		x         = 306,
		y         = 4,
		width     = 24,
		height    = 22,
		fontScale = 0.74,
		tooltip   = T("新しいログへ下にスクロールします（マウスホイール対応）", "Scroll log down to newer entries (MouseWheel supported)"),
		onClick   = function() NBC.ScrollLogBy(-3) end,
	})
	UI.CreateButton(w .. "CardLog", w .. "BtnLogBot", {
		text      = T("最新", "End"),
		style     = "default",
		noStripe  = true,
		x         = 332,
		y         = 4,
		width     = 38,
		height    = 22,
		fontScale = 0.72,
		tooltip   = T("一番下の最新ログへ移動し、自動追従に戻します", "Jump to latest log entry and resume auto-follow"),
		onClick   = function() NBC.ScrollLogToBottom() end,
	})
	UI.CreateButton(w .. "CardLog", w .. "BtnClearLog", {
		text      = T("消去", "Clr"),
		style     = "default",
		noStripe  = true,
		x         = 374,
		y         = 4,
		width     = 42,
		height    = 22,
		fontScale = 0.72,
		tooltip   = T("作成ログの表示をクリアします", "Clear the crafting log panel"),
		onClick   = function() NBC.ClearLogs() end,
	})
	local logRows = NBC.LOG_VIEW_ROWS or 9
	for i = 1, logRows do
		UI.CreateLabel(w .. "CardLog", w .. "LogRow" .. tostring(i), {
			text      = "",
			font      = "UO_Chat_UMEGOTHIC_11pt",
			fontScale = 0.86,
			x         = 10,
			y         = 28 + (i - 1) * 17,
			width     = NBC.WIN_W - 44,
			height    = 17,
		})
	end

	NBC.WindowBuilt = true
	UpdateUI()
end

function NBC.ToggleWindow()
	if not NBC.WindowBuilt or not DoesWindowNameExist(NBC.WIN_NAME) then
		NBC.BuildWindow()
		if DoesWindowNameExist(NBC.WIN_NAME) then
			WindowSetShowing(NBC.WIN_NAME, true)
		end
	else
		local show = not WindowGetShowing(NBC.WIN_NAME)
		WindowSetShowing(NBC.WIN_NAME, show)
		if show then UpdateUI() end
	end
end

function NBC.ApplyTheme()
	if NBC.WindowBuilt and DoesWindowNameExist(NBC.WIN_NAME) then
		UpdateUI()
	end
end

----------------------------------------------------------------
-- 12. ActionsWindow & Hotbar Integration + Initialization
----------------------------------------------------------------
function NBC.RegisterActionData()
	if not ActionsWindow or not ActionsWindow.ActionData then return end
	local spType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 23
	ActionsWindow.ActionData[NBC.ACTION_ID] = {
		type           = spType,
		iconId         = NBC.ICON_ID,
		inActionWindow = true,
		nameString     = W(T("[生産] 毒手裏剣ベルト / 毒吹き矢 作成", "[Craft] Ninja Belt & Fukiya Crafter")),
		detailString   = W(T("コンテナから素材を取り出し、毒手裏剣入り忍者ベルト・毒吹き矢（Fukiya）の作成・毒-激調合・毒塗り・装填をまとめて行う画面を開閉します。", "Opens the Deadly-Poisoned Ninja Belt & Fukiya crafting helper.")),
		callback       = NBC.COMMAND_W,
		command        = NBC.COMMAND_W,
		searchKeywords = "ninja belt shuriken fukiya darts poison craft 忍者 ベルト 手裏剣 吹き矢 矢 毒 作成",
	}
	if ActionsWindow.EnsureActionInGroup then
		ActionsWindow.EnsureActionInGroup(15, NBC.ACTION_ID, false)
		ActionsWindow.EnsureActionInGroup(24, NBC.ACTION_ID, false)
	end
end

function NBC.SpawnHotbarButton()
	-- Spawn a 1-slot floating hotbar bound directly to the native C++ NinjaBelt_Auto macro (TYPE_MACRO_REFERENCE)
	if SystemData and SystemData.MacroSystem and HotbarSystem and HotbarSystem.GetNextHotbarId
		and HotbarSystem.SpawnNewHotbar and HotbarCreateNewAction and SystemData.UserAction
		and SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local mIdx = NBC.FindOrCreateRunnerMacro()
		local barId = SystemData.MacroSystem.STATIC_MACRO_ID
		if mIdx > 0 then
			local existing = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
			if UserActionMacroRemoveAction and existing >= 1 then
				for i = existing, 1, -1 do
					pcall(UserActionMacroRemoveAction, barId, mIdx, i)
				end
			end
			pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, 57, 0)
			if UserActionSpeechSetText then
				pcall(UserActionSpeechSetText, barId, mIdx, 1, StringToWString("script NinjaBeltCrafter.OnRunnerMacroEntry()"))
			end
			pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_DELAY, 16, 0)
			if UserActionDelaySetDelay then
				pcall(UserActionDelaySetDelay, barId, mIdx, 2, 60.0)
			end
			local macroId = (UserActionGetId and tonumber((UserActionGetId(barId, mIdx, 0)))) or 0
			if macroId > 0 then
				local blockBar = HotbarSystem.GetNextHotbarId()
				if Interface and Interface.SaveBoolean then
					Interface.SaveBoolean("Hotbar" .. blockBar .. "_IsBlockbar", true)
				end
				HotbarSystem.SpawnNewHotbar()
				pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_MACRO_REFERENCE, macroId, NBC.ICON_ID, blockBar, 1)
				if Hotbar and Hotbar.SetHotbarItem then
					pcall(Hotbar.SetHotbarItem, blockBar, 1)
				end
				if HotbarSystem.SetHotbarIcon then
					pcall(HotbarSystem.SetHotbarIcon, "Hotbar" .. tostring(blockBar) .. "Button1", NBC.ICON_ID)
				end
				NotifyChat(T("毒手裏剣ベルト / 毒吹き矢作成の1枠ホットバーを作成しました（クリックで即実行）。", "Spawned 1-slot crafter hotbar button (click to start)."), true)
				return
			end
		end
	end
	NBC.RegisterActionData()
	local d = ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[NBC.ACTION_ID]
	if ActionsWindow and ActionsWindow.SpawnFloatingBlockbar and d then
		pcall(ActionsWindow.SpawnFloatingBlockbar, NBC.ACTION_ID, d)
		NotifyChat(T("毒手裏剣ベルト作成の1枠ホットバーを作成しました。", "Spawned 1-slot hotbar button."), false)
	elseif DragSlotSetActionMouseClickData and SystemData and SystemData.UserAction then
		pcall(DragSlotSetActionMouseClickData, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, NBC.ACTION_ID, NBC.ICON_ID)
	end
end

function NBC.Initialize()
	NBC.LoadSettings()
	NBC.RegisterActionData()
	pcall(NBC.SyncRunnerMacroIcon)

	-- Create lightweight hidden event listener window
	if not DoesWindowNameExist(NBC.EVT_WIN_NAME) then
		pcall(CreateWindowFromTemplate, NBC.EVT_WIN_NAME, "ArtemisCardTemplate", "Root")
	end
	if DoesWindowNameExist(NBC.EVT_WIN_NAME) then
		WindowSetDimensions(NBC.EVT_WIN_NAME, 1, 1)
		WindowSetAlpha(NBC.EVT_WIN_NAME, 0.0)
		if WindowSetHandleInput then WindowSetHandleInput(NBC.EVT_WIN_NAME, false) end
		WindowSetShowing(NBC.EVT_WIN_NAME, false)

		if not NBC.EventsRegistered and SystemData and SystemData.Events then
			if SystemData.Events.TEXT_ARRIVED then
				pcall(WindowRegisterEventHandler, NBC.EVT_WIN_NAME, SystemData.Events.TEXT_ARRIVED, "NinjaBeltCrafter.OnTextArrived")
			end
			if SystemData.Events.CONTEXT_MENU_UPDATED then
				pcall(WindowRegisterEventHandler, NBC.EVT_WIN_NAME, SystemData.Events.CONTEXT_MENU_UPDATED, "NinjaBeltCrafter.OnContextMenuUpdated")
			end
			NBC.EventsRegistered = true
		end
	end

	if not NBC.TickRegistered and Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("NinjaBeltCrafter", 0.10, NBC.OnTick)
		NBC.TickRegistered = true
	end

	if Artemis and Artemis.Theme and Artemis.Theme.RegisterListener then
		Artemis.Theme.RegisterListener("NinjaBeltCrafter", NBC.ApplyTheme)
	end
end

function NBC.Shutdown()
	NBC.ReleaseRegisteredContainers()
	NBC._OplCache = {}
	NBC._OplCacheCount = 0
end
