----------------------------------------------------------------
-- Artemis Shared Target Filter Engine & Filter Settings UI
-- File: Modules/TargetFilter.lua
--
-- Provides the unified 25-flag target filter engine and settings
-- dialog shared across:
--   1. Multi-Dock Mobile Target UI (Modules/MobilesOnScreen.lua)
--   2. Shortcut Targeting Actions  (Modules/SmartTarget.lua)
--
-- Specifications:
--   - Standard filters have NO distance/range or count sliders
--     (evaluates all on-screen mobiles within standard 20-tile view).
--   - Exception: Shortcut Action #7 (5209: AttackAll) enables the
--     Quantity/Count selector (showCount = true, 1..40 targets).
--   - Flag 20 explicitly controls "Own Pets (自分のペット)" inclusion.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.TargetFilter = Artemis.TargetFilter or {}
TargetFilter = Artemis.TargetFilter

local TF = TargetFilter

TF.WindowName = "SmartTargetWindow"
TF.WIN_W      = 600
TF.WIN_H_FULL = 590
TF.WIN_H_COMPACT = 520

-- Default 25-character notoStrings
TF.DEFAULT_HOSTILE_NOTO    = "0001111000110000000011100" -- Red/Gray/Orange NPC + Hostile Summons
TF.DEFAULT_INJURED_NOTO    = "0110000000000010000100000" -- Blue/Green PC + Friendly Summon + Own Pets
TF.DEFAULT_DOCK_ALL_NOTO   = "0111111101110011111011000" -- All on-screen mobiles except Own Pets & Party
TF.DEFAULT_DOCK_PETS_NOTO  = "0000000000000000000101100" -- Own Pets only
TF.DEFAULT_RED_ORANGE_NOTO = "0000011000000000011011100" -- Red & Orange (NPC + PC) only

-- Canonical aliases shared with MobilesOnScreen & SmartTarget
TF.DEFAULT_NOTO          = TF.DEFAULT_DOCK_ALL_NOTO
TF.DEFAULT_DOCK_PET_NOTO = TF.DEFAULT_DOCK_PETS_NOTO
TF.DEFAULT_ATTACK_NOTO   = TF.DEFAULT_HOSTILE_NOTO

TF.DEFAULT_SCREEN_RANGE = 20
TF.DEFAULT_ATTACK_COUNT = 20
TF.MIN_ATTACK_COUNT     = 1
TF.MAX_ATTACK_COUNT     = 40

TF.SAVE_KEY_DEFAULT_NOTO  = "ArtemisTargetFilter_DefaultNoto"
TF.SAVE_KEY_DEFAULT_COUNT = "ArtemisTargetFilter_DefaultCount"

-- Shared 16-Color Dock Frame Palette (7 UO NameColors + 9 Tactical HUD Colors)
-- Completely independent of UI Gump Themes.
TF.DOCK_FRAME_PALETTE = {
	{ id = "slate",   name = "標準スレート (初期値)", r = 116, g = 130, b = 148, a = 0.98 },
	{ id = "blue",    name = "ネーム青 (イノセント)", r = 42,  g = 168, b = 255, a = 1.00 },
	{ id = "red",     name = "ネーム赤 (殺人者・PK)", r = 246, g = 46,  b = 46,  a = 1.00 },
	{ id = "orange",  name = "ネーム橙 (敵対ギルド)", r = 255, g = 142, b = 24,  a = 1.00 },
	{ id = "green",   name = "ネーム緑 (味方・同盟)", r = 36,  g = 224, b = 68,  a = 1.00 },
	{ id = "grey",    name = "ネーム灰 (犯罪者・灰)", r = 168, g = 180, b = 196, a = 0.98 },
	{ id = "yellow",  name = "ネーム黄 (無敵・NPC)",  r = 250, g = 204, b = 21,  a = 1.00 },
	{ id = "purple",  name = "ネーム紫 (名誉対象)",   r = 196, g = 88,  b = 248, a = 1.00 },
	{ id = "white",   name = "ピュアホワイト (白銀)", r = 238, g = 242, b = 248, a = 1.00 },
	{ id = "cyan",    name = "シアン (水色)",         r = 38,  g = 212, b = 236, a = 1.00 },
	{ id = "emerald", name = "エメラルド (青緑)",     r = 24,  g = 202, b = 156, a = 1.00 },
	{ id = "lime",    name = "ライム (黄緑)",         r = 158, g = 232, b = 44,  a = 1.00 },
	{ id = "gold",    name = "ゴールド (琥珀金)",     r = 236, g = 178, b = 38,  a = 1.00 },
	{ id = "crimson", name = "クリムゾン (深紅)",     r = 188, g = 24,  b = 66,  a = 1.00 },
	{ id = "pink",    name = "コーラルピンク (桃)",   r = 252, g = 108, b = 172, a = 1.00 },
	{ id = "indigo",  name = "インディゴ (群青)",     r = 98,  g = 114, b = 255, a = 1.00 },
}

TF.DOCK_FRAME_COLOR_MAP = {}
for i = 1, #TF.DOCK_FRAME_PALETTE do
	local entry = TF.DOCK_FRAME_PALETTE[i]
	entry.index = i
	TF.DOCK_FRAME_COLOR_MAP[entry.id] = entry
end

function TF.NormalizeDockFrameColorId(colorId, fallbackId)
	local s = string.lower(tostring(colorId or ""))
	if TF.DOCK_FRAME_COLOR_MAP[s] then
		return s
	end
	local fb = string.lower(tostring(fallbackId or "slate"))
	if TF.DOCK_FRAME_COLOR_MAP[fb] then
		return fb
	end
	return "slate"
end

function TF.GetDockFrameColor(colorId, fallbackId)
	local normId = TF.NormalizeDockFrameColorId(colorId, fallbackId)
	return TF.DOCK_FRAME_COLOR_MAP[normId] or TF.DOCK_FRAME_PALETTE[1]
end

-- Reusable O(1) caches
TF.ParsedNotoCache  = TF.ParsedNotoCache  or {} -- [notoString] = { [1..25] = 0/1 }
TF.MobileClassCache = TF.MobileClassCache or {} -- [mobileId]   = { noto, expiresAt, ... }
TF.CLASS_CACHE_TTL  = 5.0
TF.LastCacheSweepAt = 0

-- Dialog state
TF.CurrentSelected = {} -- [1..25] = 0 or 1
TF.CurrentCount    = TF.DEFAULT_ATTACK_COUNT
TF.CurrentShowCount = false
TF.CurrentOnSave   = nil
TF.RowControls     = {}
TF.PresetButtons   = {}
TF.CountSlider     = nil

local function W(str)
	if type(str) == "wstring" then
		return str
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function S(ws)
	if type(ws) == "string" then
		return ws
	end
	if ws == nil then
		return ""
	end
	if Artemis and Artemis.S then
		return Artemis.S(ws)
	end
	if WStringToString and type(ws) == "wstring" then
		return WStringToString(ws)
	end
	return tostring(ws)
end

----------------------------------------------------------------
-- 1. Presets & 16 Filter Row Definitions (3 Categories)
----------------------------------------------------------------
TF.Presets = {
	{
		id    = "pvm_hostile",
		label = "狩り:赤/灰",
		width = 68,
		noto  = "0001111000110000000011100",
		tip   = "赤・灰・橙モンスターと敵対召喚のみを対象にします（青NPC・PC・ペット・味方除外）",
	},
	{
		id    = "pvm_all",
		label = "狩り+青NPC",
		width = 70,
		noto  = "0001111000110001000011100",
		tip   = "赤・灰・橙モンスターに加え、青ネームの湧きモンスターも対象にします（町NPCは自動除外）",
	},
	{
		id    = "red_orange",
		label = "赤・オレンジ",
		width = 72,
		noto  = "0000011000000000011011100",
		tip   = "赤ネーム（殺人者・赤モンス）とオレンジネーム（敵対）のみを対象にします",
	},
	{
		id    = "pvp_enemy",
		label = "対人+PK",
		width = 62,
		noto  = "0000000000000000111011100",
		tip   = "赤ネームPK・橙ネーム（敵対ギルド）・灰ネーム犯罪者プレイヤーを対象にします（青・緑PCは除外）",
	},
	{
		id    = "pc_all",
		label = "プレイヤーのみ",
		width = 82,
		noto  = "0110000000000000111010000",
		tip   = "すべてのプレイヤー（赤・橙・灰・青・緑ネームPC）のみを対象にします（NPC・モンスター・ペット除外）",
	},
	{
		id    = "own_pets",
		label = "自ペットのみ",
		width = 72,
		noto  = "0000000000000000000101100",
		tip   = "自分のペットのみを対象にします",
	},
}

-- 17 checkboxes mapped to the 25-character notoString
-- Category 1: 1..6  (NPC / Monster / Animal / Yellow Invul NPC)
-- Category 2: 7..11 (Player Characters)
-- Category 3: 12..17 (Summons / Own Pets / Exclusions)
TF.FilterDefs = {
	-- Category 1: NPC・モンスター・動物
	{ idx = 1,  cat = 1, flag = 7,  syncFlag = nil, label = "赤ネーム NPC・モンスター",     swatch = { r = 255, g = 88,  b = 88  } },
	{ idx = 2,  cat = 1, flag = 4,  syncFlag = 5,   label = "灰ネーム NPC・モンスター",     swatch = { r = 205, g = 205, b = 205 } },
	{ idx = 3,  cat = 1, flag = 6,  syncFlag = nil, label = "橙ネーム NPC・モンスター",     swatch = { r = 255, g = 165, b = 55  } },
	{ idx = 4,  cat = 1, flag = 16, syncFlag = nil, label = "青ネーム NPC (湧きモンス等)",  swatch = { r = 88,  g = 200, b = 255 } },
	{ idx = 5,  cat = 1, flag = 10, syncFlag = nil, label = "中立動物 (野生の動物)",         swatch = { r = 230, g = 230, b = 230 } },
	{ idx = 6,  cat = 1, flag = 8,  syncFlag = nil, label = "黄ネーム NPC (無敵・ベンダー)", swatch = { r = 250, g = 214, b = 68  } },

	-- Category 2: プレイヤー (PC)
	{ idx = 7,  cat = 2, flag = 19, syncFlag = nil, label = "赤ネーム PC (PK / 殺人者)",    swatch = { r = 255, g = 88,  b = 88  } },
	{ idx = 8,  cat = 2, flag = 18, syncFlag = nil, label = "橙ネーム PC (敵対ギルド)",     swatch = { r = 255, g = 165, b = 55  } },
	{ idx = 9,  cat = 2, flag = 17, syncFlag = nil, label = "灰ネーム PC (犯罪者・灰)",     swatch = { r = 205, g = 205, b = 205 } },
	{ idx = 10, cat = 2, flag = 2,  syncFlag = nil, label = "青ネーム PC (イノセント)",     swatch = { r = 88,  g = 200, b = 255 } },
	{ idx = 11, cat = 2, flag = 3,  syncFlag = nil, label = "緑ネーム PC (同盟・ギルド)",   swatch = { r = 80,  g = 240, b = 80  } },

	-- Category 3: 召喚生物・ペット・除外フィルター
	{ idx = 12, cat = 3, flag = 11, syncFlag = 12,  label = "召喚生物 (敵対: EV・BS・赤灰)", swatch = { r = 255, g = 160, b = 110 } },
	{ idx = 13, cat = 3, flag = 15, syncFlag = nil, label = "召喚生物 (味方: 自分の召喚等)", swatch = { r = 140, g = 225, b = 255 } },
	{ idx = 14, cat = 3, flag = 20, syncFlag = nil, label = "自分のペット (自ペットを対象)", swatch = { r = 80,  g = 240, b = 120 } },
	{ idx = 15, cat = 3, flag = 21, syncFlag = nil, isExclusion = true, label = "他人のペット・テイム済を除外", swatch = { r = 160, g = 240, b = 160 } },
	{ idx = 16, cat = 3, flag = 22, syncFlag = nil, isExclusion = true, label = "パーティメンバーを除外",       swatch = { r = 160, g = 240, b = 160 } },
	{ idx = 17, cat = 3, flag = 23, syncFlag = nil, isExclusion = true, label = "緑ネーム (味方ギルド等) 除外", swatch = { r = 160, g = 240, b = 160 } },
}

----------------------------------------------------------------
-- 2. Default Settings Persistence Helpers
----------------------------------------------------------------
function TF.GetSavedDefaultNoto()
	if Interface and Interface.LoadString then
		local s = Interface.LoadString(TF.SAVE_KEY_DEFAULT_NOTO, TF.DEFAULT_HOSTILE_NOTO)
		if type(s) == "wstring" then
			s = S(s)
		end
		if type(s) == "string" and string.len(s) == 25 then
			return s
		end
	end
	return TF.DEFAULT_HOSTILE_NOTO
end

function TF.GetSavedDefaultCount()
	if Interface and Interface.LoadNumber then
		local c = tonumber(Interface.LoadNumber(TF.SAVE_KEY_DEFAULT_COUNT, TF.DEFAULT_ATTACK_COUNT))
		if c and c >= TF.MIN_ATTACK_COUNT and c <= TF.MAX_ATTACK_COUNT then
			return math.floor(c + 0.5)
		end
	end
	return TF.DEFAULT_ATTACK_COUNT
end

function TF.SaveDefaultSettings(notoStr, count)
	if Interface and Interface.SaveString and type(notoStr) == "string" and string.len(notoStr) == 25 then
		Interface.SaveString(TF.SAVE_KEY_DEFAULT_NOTO, notoStr)
	end
	if Interface and Interface.SaveNumber and tonumber(count) then
		local c = math.max(TF.MIN_ATTACK_COUNT, math.min(TF.MAX_ATTACK_COUNT, math.floor(tonumber(count) + 0.5)))
		Interface.SaveNumber(TF.SAVE_KEY_DEFAULT_COUNT, c)
	end
end

----------------------------------------------------------------
-- 3. Own Pet Detection & On-Screen Mobile Collector
----------------------------------------------------------------
function TF.IsOwnPet(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return false
	end
	if type(IsObjectIdPet) == "function" then
		local ok, res = pcall(IsObjectIdPet, mobileId)
		if ok and res == true then
			return true
		end
	end
	if PetWindow and PetWindow.IsActivePet and PetWindow.IsActivePet[mobileId] then
		return true
	end
	if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].MyPet == true then
		return true
	end
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for i = 1, #WindowData.Pets.PetId do
			if tonumber(WindowData.Pets.PetId[i]) == mobileId then
				return true
			end
		end
	end
	return false
end

function TF.GetAllOnScreenMobiles()
	local seen     = {}
	local results  = {}
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0

	local function tryAdd(mobId)
		mobId = tonumber(mobId) or 0
		if mobId > 0 and mobId ~= playerId and not seen[mobId] then
			if IsMobile and IsMobile(mobId) then
				seen[mobId] = true
				results[#results + 1] = mobId
			end
		end
	end

	-- 1. Native C++ GetAllMobileTargets()
	if type(GetAllMobileTargets) == "function" then
		local ok, targets = pcall(GetAllMobileTargets)
		if ok and type(targets) == "table" then
			for i = 1, #targets do
				tryAdd(targets[i])
			end
		end
	end

	-- 2. Active Own Pets from WindowData.Pets.PetId
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for i = 1, #WindowData.Pets.PetId do
			tryAdd(WindowData.Pets.PetId[i])
		end
	end

	-- 3. OverheadText.ActiveIdList
	if OverheadText and type(OverheadText.ActiveIdList) == "table" then
		for id, _ in pairs(OverheadText.ActiveIdList) do
			tryAdd(id)
		end
	end

	-- 4. ObjectHandleWindow active handles
	if ObjectHandleWindow and type(ObjectHandleWindow.hasWindow) == "table" then
		for id, active in pairs(ObjectHandleWindow.hasWindow) do
			if active then
				tryAdd(id)
			end
		end
	end

	-- 5. MobileHealthBar windows
	if MobileHealthBar and type(MobileHealthBar.hasWindow) == "table" then
		for id, active in pairs(MobileHealthBar.hasWindow) do
			if active then
				tryAdd(id)
			end
		end
	end

	-- 6. Artemis.DataStore managed MobileName / MobileStatus
	if Artemis.DataStore and Artemis.DataStore.Managed then
		if type(Artemis.DataStore.Managed.MobileName) == "table" then
			for id, _ in pairs(Artemis.DataStore.Managed.MobileName) do
				tryAdd(id)
			end
		end
		if type(Artemis.DataStore.Managed.MobileStatus) == "table" then
			for id, _ in pairs(Artemis.DataStore.Managed.MobileStatus) do
				tryAdd(id)
			end
		end
	end

	-- 7. WindowData.MobileName table
	if WindowData and type(WindowData.MobileName) == "table" then
		for id, _ in pairs(WindowData.MobileName) do
			if type(id) == "number" then
				tryAdd(id)
			end
		end
	end

	-- 8. CurrentTarget & TargetWindow.TargetId
	if WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId then
		tryAdd(WindowData.CurrentTarget.TargetId)
	end
	if TargetWindow and TargetWindow.TargetId then
		tryAdd(TargetWindow.TargetId)
	end

	return results
end

----------------------------------------------------------------
-- 4. O(1) Pre-Parsed notoString Cache & OPL Property Classifier
----------------------------------------------------------------
function TF.GetParsedNoto(notoString)
	if type(notoString) == "wstring" then
		notoString = WStringToString(notoString)
	end
	if type(notoString) ~= "string" or string.len(notoString) ~= 25 then
		notoString = TF.GetSavedDefaultNoto()
	end
	local cached = TF.ParsedNotoCache[notoString]
	if cached then
		return cached
	end
	local parsed = {}
	for i = 1, 25 do
		parsed[i] = (string.byte(notoString, i) == 49) and 1 or 0 -- '1' == 49
	end
	if parsed[4] == 1 then
		parsed[5] = 1
	end
	TF.ParsedNotoCache[notoString] = parsed
	return parsed
end

TF.TownNpcSuffixes = {
	"the healer", "the wandering healer", "thefortune teller", "the fortune teller",
	"thearker", "the barker", "the barkeep", "the barkeeper", "the innkeeper", "the tavernkeeper", "the waiter", "the waitress",
	"the cook", "the baker", "the butcher", "the miller", "the farmer",
	"the banker", "the minter", "the town crier",
	"the provisioner", "the merchant", "the variety dealer", "the peddler", "the shopkeeper",
	"the jeweler", "the tinker", "the clockmaker", "thegypsy", "the gypsy",
	"the tailor", "the weaver", "the furtrader", "the furrier", "the tanner", "the cobbler", "the leather worker",
	"the blacksmith", "the armorer", "the weaponsmith", "the iron worker", "the miner",
	"the bowyer", "the fletcher", "the ranger",
	"the carpenter", "the architect", "the real estate broker",
	"the mage", "the alchemist", "the herbalist", "the scribe",
	"the mystic", "the artificer",
	"the shipwright", "the mapmaker", "the fisher", "the fisherman", "the sailor", "the pirate", "the customs",
	"the bard", "the actor", "the artist", "the sculptor", "the glassblower",
	"the animal trainer", "the veterinarian", "the rancher", "the stablemaster",
	"the paladin", "the chivalry", "the necromancer", "the monk", "the priest",
	"the samurai", "the ninja",
	"the thief", "the rogue", "the beggar", "the assassin",
	"the guildmaster", "the instructor", "the teacher",
	"the bride", "the groom", "the escort", "the noble", "the seeker of adventure",
	"the harbor master", "the judge", "the notary", "the messenger",
	"the hairstylist", "the barber", "the gardener", "the varietal", "the stonecrafter",
}

TF.WildAnimalNames = {
	["a cat"] = true, ["a dog"] = true, ["a pig"] = true, ["a boar"] = true,
	["a horse"] = true, ["a pack horse"] = true, ["a pack llama"] = true, ["a llama"] = true,
	["a cow"] = true, ["a bull"] = true, ["a sheep"] = true, ["a goat"] = true, ["a mountain goat"] = true,
	["a chicken"] = true, ["a bird"] = true, ["a eagle"] = true, ["an eagle"] = true, ["a crane"] = true,
	["a hind"] = true, ["a great hart"] = true, ["a rabbit"] = true, ["a jackrabbit"] = true,
	["a rat"] = true, ["a sewer rat"] = true, ["a squirrel"] = true, ["a ferret"] = true,
	["a timber wolf"] = true, ["a grey wolf"] = true, ["a white wolf"] = true, ["a dire wolf"] = true,
	["a black bear"] = true, ["a brown bear"] = true, ["a polar bear"] = true, ["a grizzly bear"] = true,
	["a cougar"] = true, ["a panther"] = true, ["a snow leopard"] = true,
	["a walrus"] = true, ["a bullfrog"] = true, ["a giant toad"] = true, ["a snake"] = true,
	["a dolphin"] = true, ["a gorilla"] = true, ["a gaman"] = true, ["a tropical bird"] = true,
}

TF.AlwaysSummonNames = {
	["an energy vortex"] = true, ["energy vortex"] = true,
	["a blade spirit"] = true, ["blade spirit"] = true,
	["a rising colossus"] = true, ["rising colossus"] = true,
	["an animated weapon"] = true, ["animated weapon"] = true,
	["a nature's fury"] = true, ["nature's fury"] = true,
	["a revenant"] = true, ["revenant"] = true,
}

function TF.Now()
	if Artemis and Artemis.DataStore and Artemis.DataStore.Now then
		return Artemis.DataStore.Now()
	end
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

function TF.GetMobileClassification(mobileId, rawNameStr, noto)
	-- Normalize arguments if a caller passes (mobileId, noto, nameData/rawNameStr)
	if type(rawNameStr) == "number" and (type(noto) == "table" or type(noto) == "string" or type(noto) == "wstring" or noto == nil) then
		local tmpNoto = rawNameStr
		if type(noto) == "table" and noto.MobName then
			rawNameStr = S(noto.MobName)
		elseif type(noto) == "wstring" then
			rawNameStr = S(noto)
		elseif type(noto) == "string" then
			rawNameStr = noto
		else
			rawNameStr = ""
		end
		noto = tmpNoto
	end

	local statusData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	local hasRace = (statusData ~= nil and statusData.Race ~= nil)
	local raceVal = hasRace and (tonumber(statusData.Race) or 0) or nil

	local now = TF.Now()
	if now - TF.LastCacheSweepAt > 15.0 then
		TF.LastCacheSweepAt = now
		for id, entry in pairs(TF.MobileClassCache) do
			if now > entry.expiresAt then
				TF.MobileClassCache[id] = nil
			end
		end
	end

	local cached = TF.MobileClassCache[mobileId]
	if cached and cached.noto == noto and cached.rawNameStr == rawNameStr and cached.hasRace == hasRace and now <= cached.expiresAt then
		return cached
	end

	local isSummon     = false
	local isControlled = false
	local isFriend     = false
	local isTownNpc    = false
	local isQuestGiver = false
	local isGuard      = false
	local isInvulProp  = false
	local isOrangeProp = false
	local isCreature   = false
	local isAnimal     = false
	local isHumanoid   = false

	-- NOTE: Never treat statusData.Race == 0 as definite creature!
	-- In UO's network protocol, short 0x11 status packets for other players on screen do NOT
	-- include Race (so statusData.Race is 0 until their paperdoll is opened).

	-- Check ObjectInfo for Player Vendor / NPC Shopkeeper if registered
	local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[mobileId]
	if objInfo and (objInfo.sellContainerId ~= nil or (objInfo.shopName ~= nil and objInfo.shopName ~= L"")) then
		isTownNpc  = true
		isCreature = true
	end

	-- Cross-check OverheadText's settled group cache when available
	if OverheadText and OverheadText.GroupFinal and OverheadText.GroupFinal[mobileId] and OverheadText.GroupCache then
		if OverheadText.GroupCache[mobileId] == "npc" then
			isCreature = true
		end
	end

	local lowerRaw = string.lower(rawNameStr or "")
	lowerRaw = string.gsub(lowerRaw, "^%s*(.-)%s*$", "%1")

	-- 1. Check OPL TIDs if available
	if ItemProperties and ItemProperties.GetObjectPropertiesTid then
		local ok, props = pcall(ItemProperties.GetObjectPropertiesTid, mobileId, nil, "TargetFilterClassification")
		if ok and props then
			local qTids = ItemPropertiesInfo and ItemPropertiesInfo.QuestGiverTid
			for i = 1, #props do
				local tid = props[i]
				if tid == 1049646 then -- (summoned)
					isSummon = true
				elseif tid == 1049607 or tid == 502006 or tid == 1049608 or tid == 1062613 then -- (tame) / (bonded) / follower
					isControlled = true
				elseif tid == 1072269 or (qTids and qTids[tid]) then -- Quest Giver
					isQuestGiver = true
				elseif tid == 1007148 then -- Guard
					isGuard = true
				elseif tid == 1030521 then -- Invulnerable
					isInvulProp = true
				elseif tid == 1062449 or tid == 1062450 or tid == 1062451 or tid == 1156445 or tid == 1043301 or tid == 1151602 or tid == 1153253 then
					isTownNpc  = true
					isCreature = true
				end
			end
		end
	end

	-- 2. Check raw OPL PropertyList strings if loaded
	local propData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobileId]
	if propData and type(propData.PropertiesList) == "table" then
		local pList  = propData.PropertiesList
		local cList  = propData.ColorList
		local pCount = #pList
		for i = 1, pCount do
			local pWStr = pList[i]
			if pWStr then
				local pStr = string.lower(S(pWStr))
				if string.find(pStr, "(summoned)", 1, true) or string.find(pStr, "（召喚）", 1, true) or string.find(pStr, "(召喚)", 1, true) then
					isSummon = true
				end
				if string.find(pStr, "(tame)", 1, true) or string.find(pStr, "(bonded)", 1, true)
					or string.find(pStr, "（ペット）", 1, true) or string.find(pStr, "(ペット)", 1, true)
					or string.find(pStr, "（親愛化）", 1, true) or string.find(pStr, "(親愛化)", 1, true) then
					isControlled = true
				end
				if string.find(pStr, "friend of", 1, true) or string.find(pStr, "pet friend", 1, true) then
					isFriend = true
				end
				if string.find(pStr, "quest giver", 1, true) or string.find(pStr, "クエストギバー", 1, true) then
					isQuestGiver = true
				end
				if string.find(pStr, "invulnerable", 1, true) or string.find(pStr, "無敵", 1, true) then
					isInvulProp = true
				end
				if i > 1 then
					if string.find(pStr, "healer", 1, true) or string.find(pStr, "banker", 1, true)
						or string.find(pStr, "vendor", 1, true) or string.find(pStr, "shopkeeper", 1, true)
						or string.find(pStr, "shop name:", 1, true) or string.find(pStr, "steward", 1, true)
						or string.find(pStr, "mannequin", 1, true)
						or string.find(pStr, "barkeep", 1, true) or string.find(pStr, "innkeeper", 1, true)
						or string.find(pStr, "stablemaster", 1, true) or string.find(pStr, "guildmaster", 1, true)
						or string.find(pStr, "provisioner", 1, true)
						or string.find(pStr, "ベンダー", 1, true) or string.find(pStr, "店名", 1, true)
						or string.find(pStr, "執事", 1, true) or string.find(pStr, "マネキン", 1, true) then
						isTownNpc = true
					end
				end
			end
			if type(cList) == "table" then
				local r, g, b
				local colorIdx = (i * 4) - 3
				if type(cList[colorIdx + 1]) == "number" then
					-- UOSA C++ flat 4-stride ColorList: [alpha/flag, r, g, b] per property row
					r = cList[colorIdx + 1]
					g = cList[colorIdx + 2]
					b = cList[colorIdx + 3]
				elseif type(cList[i]) == "table" then
					r = tonumber(cList[i].r)
					g = tonumber(cList[i].g)
					b = tonumber(cList[i].b)
				end
				if r and g and b and r > 200 and g > 100 and g < 180 and b < 50 then
					isOrangeProp = true
				end
			end
		end
	end

	-- 3. Check name suffixes for Town NPCs / Guards / Summons
	if string.find(lowerRaw, "(summoned)", 1, true) or string.find(lowerRaw, "（召喚）", 1, true) or string.find(lowerRaw, "(召喚)", 1, true) or TF.AlwaysSummonNames[lowerRaw] then
		isSummon = true
	end
	if string.find(lowerRaw, "(tame)", 1, true) or string.find(lowerRaw, "(bonded)", 1, true)
		or string.find(lowerRaw, "（ペット）", 1, true) or string.find(lowerRaw, "(ペット)", 1, true) then
		isControlled = true
	end
	if string.find(lowerRaw, " the guard") and not (CreaturesDB and CreaturesDB.IsDaemon and CreaturesDB.IsDaemon(string.gsub(lowerRaw, " the guard", ""))) then
		isGuard = true
	end

	if not isTownNpc then
		for i = 1, #TF.TownNpcSuffixes do
			local sfx = TF.TownNpcSuffixes[i]
			if string.find(lowerRaw, sfx, 1, true) then
				if sfx == "the mage" and CreaturesDB and CreaturesDB.IsEvilMage then
					local stripped = string.gsub(lowerRaw, " the mage", "")
					if CreaturesDB.IsEvilMage(stripped) or CreaturesDB.IsEvilMageLord(lowerRaw) then
						isCreature = true
					else
						isTownNpc = true
					end
				elseif string.find(lowerRaw, "the crazed", 1, true)
					or string.find(lowerRaw, "the soulbound", 1, true)
					or string.find(lowerRaw, "the burning", 1, true)
					or string.find(lowerRaw, "the corrupted", 1, true)
					or string.find(lowerRaw, "the vile", 1, true)
					or string.find(lowerRaw, "the brigand", 1, true)
					or string.find(lowerRaw, "the executioner", 1, true)
					or string.find(lowerRaw, "the dark father", 1, true)
					or string.find(lowerRaw, "the shadow knight", 1, true) then
					isCreature = true
				else
					isTownNpc = true
				end
				break
			end
		end
	end

	-- Check general NPC / monster name patterns in MobName
	if not isTownNpc and not isCreature then
		if string.find(lowerRaw, " the ", 1, true)
			or string.find(lowerRaw, "mannequin", 1, true)
			or string.find(lowerRaw, "steward", 1, true)
			or string.find(lowerRaw, "barkeep", 1, true)
			or string.find(lowerRaw, "vendor", 1, true)
			or string.find(lowerRaw, "ベンダー", 1, true)
			or string.find(lowerRaw, "マネキン", 1, true)
			or string.find(lowerRaw, "執事", 1, true) then
			if noto == 2 or noto == 8 then
				isTownNpc = true
			else
				isCreature = true
			end
		elseif string.find(lowerRaw, "(changeling)", 1, true)
			or string.find(lowerRaw, "myrmidex", 1, true)
			or string.find(lowerRaw, "zipactriotl", 1, true)
			or string.find(lowerRaw, "kotl ", 1, true)
			or string.find(lowerRaw, "jukari", 1, true)
			or string.find(lowerRaw, "kurak", 1, true)
			or string.find(lowerRaw, "barrab", 1, true)
			or string.find(lowerRaw, "barako", 1, true)
			or string.find(lowerRaw, "urali", 1, true)
			or string.find(lowerRaw, "sakkhra", 1, true) then
			isCreature = true
		end
	end

	-- 4. Check CreaturesDB & Animal lookup
	if TF.WildAnimalNames[lowerRaw] then
		isCreature = true
		isAnimal   = true
	elseif CreaturesDB and CreaturesDB.Birds then
		local strippedA = string.gsub(lowerRaw, "^an? ", "")
		if CreaturesDB.Birds[strippedA] then
			isCreature = true
			isAnimal   = true
		end
	end

	if CreaturesDB and CreaturesDB.GetName then
		local cKey = CreaturesDB.GetName(mobileId)
		if cKey and CreaturesDB[cKey] then
			isCreature = true
			local cEntry = CreaturesDB[cKey]
			if cEntry.Animal then
				isAnimal = true
			elseif noto == 3 and cEntry.tamable and not string.find(lowerRaw, "^a ") and not string.find(lowerRaw, "^an ") then
				-- Named gray tamables stay monster/animal
			elseif noto == 3 and cEntry.tamable then
				isAnimal = true
			end
			if cEntry.Summon then
				isSummon = true
			end
			if cEntry.Humanoid then
				isHumanoid = true
			end
		end
	end

	if string.find(lowerRaw, "^a ") or string.find(lowerRaw, "^an ") or string.find(lowerRaw, "^the ") then
		isCreature = true
	end

	local entry = {
		noto         = noto,
		rawNameStr   = rawNameStr,
		hasRace      = hasRace,
		expiresAt    = now + TF.CLASS_CACHE_TTL,
		isSummon     = isSummon,
		isControlled = isControlled,
		isFriend     = isFriend,
		isTownNpc    = isTownNpc,
		isQuestGiver = isQuestGiver,
		isGuard      = isGuard,
		isInvulProp  = isInvulProp,
		isOrangeProp = isOrangeProp,
		isCreature   = isCreature,
		isAnimal     = isAnimal,
		isHumanoid   = isHumanoid,
	}
	TF.MobileClassCache[mobileId] = entry
	return entry
end

----------------------------------------------------------------
-- 5. Core Filter Evaluation: TargetFilter.Evaluate & Actions.TargetAllowedCustom
----------------------------------------------------------------
function TF.Evaluate(mobileId, notoString, maxDistance, allowTownNpc, allowInvul)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return false
	end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if mobileId == playerId then
		return false
	end

	if not IsMobile or not IsMobile(mobileId) then
		return false
	end

	-- Distance check (defaults to standard 20-tile screen range)
	local limitDist = tonumber(maxDistance) or TF.DEFAULT_SCREEN_RANGE
	if GetDistanceFromPlayer then
		local dist = GetDistanceFromPlayer(mobileId)
		if dist and (dist < 0 or dist > limitDist) then
			return false
		end
	end

	if MobileHealthBar and MobileHealthBar.windowDisabled and MobileHealthBar.windowDisabled[mobileId] == true then
		return false
	end

	local notoFlags = TF.GetParsedNoto(notoString)
	local isOwnPet  = TF.IsOwnPet(mobileId)

	-- Explicit Own Pet rule (Flag 20):
	-- When Flag 20 is ON, own pets are explicitly allowed; when Flag 20 is OFF, own pets are excluded.
	if isOwnPet then
		local statusData = (Artemis.DataStore and Artemis.DataStore.GetMobileStatus and Artemis.DataStore.GetMobileStatus(mobileId, false))
			or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId])
		if statusData and statusData.IsDead == true then
			return false
		end
		return (notoFlags[20] == 1)
	end

	-- Obtain MobileName & MobileStatus safely via Artemis.DataStore (with fallback for newly entered mobiles)
	local nameData = (Artemis.DataStore and Artemis.DataStore.GetMobileName and Artemis.DataStore.GetMobileName(mobileId, false))
		or (WindowData and WindowData.MobileName and WindowData.MobileName[mobileId])
	local statusData = (Artemis.DataStore and Artemis.DataStore.GetMobileStatus and Artemis.DataStore.GetMobileStatus(mobileId, false))
		or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId])
	if statusData and statusData.IsDead == true then
		return false
	end

	local mobNameW = (nameData and nameData.MobName) or nil
	if (not mobNameW or mobNameW == L"") and statusData and statusData.MobName and statusData.MobName ~= L"" then
		mobNameW = statusData.MobName
	end
	local rawNameStr = (mobNameW and mobNameW ~= L"") and S(mobNameW) or ""
	if rawNameStr == "" and ItemProperties and ItemProperties.GetObjectProperties then
		local okProp, propName = pcall(ItemProperties.GetObjectProperties, mobileId, 1, "TargetFilter")
		if okProp and propName and propName ~= "" and propName ~= L"" then
			rawNameStr = S(propName)
		end
	end
	if rawNameStr == "" then
		return false
	end

	local lowerRaw = string.lower(rawNameStr)
	if string.find(lowerRaw, "a mannequin", 1, true) or string.find(lowerRaw, "the parrot", 1, true) then
		return false
	end

	local rawNoto = nameData and tonumber(nameData.Notoriety)
	if (not rawNoto or rawNoto == 0) and statusData and statusData.Notoriety ~= nil then
		local stNoto = tonumber(statusData.Notoriety)
		if stNoto and stNoto > 0 then
			rawNoto = stNoto
		end
	end
	local noto = (rawNoto or 0) + 1
	local isInvulNoto = (noto == 8) or (NameColor and NameColor.Notoriety and noto == NameColor.Notoriety.INVULNERABLE)
	local cls = TF.GetMobileClassification(mobileId, rawNameStr, noto)

	if isInvulNoto or cls.isInvulProp then
		if not allowInvul then
			return false
		end
		return (notoFlags[8] == 1)
	end
	if not allowTownNpc and (cls.isQuestGiver or cls.isGuard or cls.isTownNpc) then
		return false
	end

	-- Exclusion Flags (Flags 21, 22, 23)
	local isOtherPet = (cls.isControlled or cls.isFriend) and not isOwnPet
	if isOtherPet and not cls.isSummon then
		if notoFlags[21] == 1 then
			return false
		end
	end

	local isParty = (HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobileId))
		or (PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobileId))
		or false
	if isParty and notoFlags[22] == 1 then
		return false
	end

	if noto == 3 and notoFlags[23] == 1 then
		return false
	end

	-- Note: UOSA WindowData.MobileStatus does NOT expose HasPaperdoll (only WindowData.CurrentTarget does),
	-- and short 0x11 status packets leave statusData.Race == 0 for other players until their paperdoll is opened.
	local isSummon   = cls.isSummon
	local isCreature = cls.isCreature or cls.isTownNpc or cls.isQuestGiver or cls.isGuard or cls.isHumanoid or cls.isAnimal
	if not isSummon and not isCreature then
		if isOtherPet then
			isCreature = true
		else
			local facet   = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
			local raceVal = (statusData and tonumber(statusData.Race)) or 0
			if facet ~= 0 and raceVal <= 0 and (noto == 7 or noto == 4) then
				isCreature = true
			end
		end
	end

	-- 1. Summoned Creatures (Flags 11 & 15)
	if isSummon then
		if noto == 2 or noto == 3 then
			return (notoFlags[15] == 1)
		else
			return (notoFlags[11] == 1 or notoFlags[12] == 1 or notoFlags[13] == 1 or notoFlags[14] == 1)
		end
	end

	-- 2. NPC / Monster / Animal (Flags 7, 4, 5, 6, 10, 16, 8)
	if isCreature then
		if cls.isAnimal and (noto == 4 or noto == 5) then
			return (notoFlags[10] == 1 or notoFlags[4] == 1 or notoFlags[5] == 1)
		end
		if noto == 7 then
			return (notoFlags[7] == 1)
		elseif noto == 6 or cls.isOrangeProp then
			return (notoFlags[6] == 1)
		elseif noto == 4 or noto == 5 then
			return (notoFlags[4] == 1 or notoFlags[5] == 1)
		elseif noto == 2 then
			return (notoFlags[16] == 1)
		elseif noto == 3 then
			if notoFlags[23] == 1 then return false end
			return (notoFlags[3] == 1)
		end
		return false
	end

	-- 3. Player Characters (PC) (Flags 19, 18, 17, 2, 3)
	if noto == 7 then
		return (notoFlags[19] == 1)
	elseif noto == 6 or cls.isOrangeProp then
		return (notoFlags[18] == 1)
	elseif noto == 4 or noto == 5 then
		return (notoFlags[17] == 1)
	elseif noto == 2 then
		return (notoFlags[2] == 1)
	elseif noto == 3 then
		if notoFlags[23] == 1 then return false end
		return (notoFlags[3] == 1)
	end

	return false
end

Actions = Actions or {}
Actions.TargetAllowedCustom = TF.Evaluate
function Actions.TargetAllowed(mobileId)
	return TF.Evaluate(mobileId, TF.GetSavedDefaultNoto(), TF.DEFAULT_SCREEN_RANGE)
end

----------------------------------------------------------------
-- 6. Selection <-> notoString & Summary Helpers
----------------------------------------------------------------
function TF.LoadNotoStringIntoSelection(notoStr)
	if type(notoStr) == "wstring" then
		notoStr = WStringToString(notoStr)
	end
	if type(notoStr) ~= "string" or string.len(notoStr) ~= 25 then
		notoStr = TF.GetSavedDefaultNoto()
	end
	TF.CurrentSelected = {}
	for i = 1, 25 do
		TF.CurrentSelected[i] = (string.byte(notoStr, i) == 49) and 1 or 0
	end
	if TF.CurrentSelected[4] == 1 then
		TF.CurrentSelected[5] = 1
	end
	if TF.CurrentSelected[11] == 1 then
		TF.CurrentSelected[12] = 1
	end
end

function TF.BuildNotoStringFromSelection()
	local chars = {}
	for i = 1, 25 do
		chars[i] = (TF.CurrentSelected[i] == 1) and "1" or "0"
	end
	chars[5]  = (TF.CurrentSelected[4] == 1) and "1" or "0"
	chars[12] = (TF.CurrentSelected[11] == 1) and "1" or "0"
	return table.concat(chars)
end

function TF.DetectMatchingPresetId(notoStr)
	for i = 1, #TF.Presets do
		if TF.Presets[i].noto == notoStr then
			return TF.Presets[i].id
		end
	end
	return nil
end

function TF.NormalizeNotoString(notoStr, fallback)
	if type(notoStr) == "wstring" then
		notoStr = WStringToString(notoStr)
	end
	if type(notoStr) ~= "string" or notoStr == "" then
		notoStr = fallback or TF.GetSavedDefaultNoto()
	end
	local chars = {}
	local n = string.len(notoStr)
	for i = 1, 25 do
		if i <= n and string.byte(notoStr, i) == 49 then
			chars[i] = "1"
		else
			chars[i] = "0"
		end
	end
	if chars[4] == "1" then
		chars[5] = "1"
	end
	if chars[11] == "1" then
		chars[12] = "1"
	end
	return table.concat(chars)
end

function TF.GetNotoSummaryLabel(notoStr)
	if type(notoStr) == "wstring" then
		notoStr = WStringToString(notoStr)
	end
	if type(notoStr) ~= "string" or string.len(notoStr) ~= 25 then
		notoStr = TF.GetSavedDefaultNoto()
	end
	for i = 1, #TF.Presets do
		if TF.Presets[i].noto == notoStr then
			return TF.Presets[i].label
		end
	end
	if notoStr == TF.DEFAULT_DOCK_ALL_NOTO or notoStr == "0111111001110011111011000" then
		return "全部 (自ペット除く)"
	end
	local flags = TF.GetParsedNoto(notoStr)
	local parts = {}
	if flags[7] == 1 or flags[4] == 1 or flags[6] == 1 then
		parts[#parts + 1] = "敵対NPC"
	end
	if flags[16] == 1 then
		parts[#parts + 1] = "青NPC"
	end
	if flags[8] == 1 then
		parts[#parts + 1] = "黄NPC"
	end
	if flags[19] == 1 or flags[18] == 1 or flags[17] == 1 then
		parts[#parts + 1] = "敵対PC/PK"
	end
	if flags[2] == 1 or flags[3] == 1 then
		parts[#parts + 1] = "味方PC"
	end
	if flags[11] == 1 then
		parts[#parts + 1] = "敵召喚"
	end
	if flags[20] == 1 then
		parts[#parts + 1] = "自ペット"
	end
	if #parts == 0 then
		return "カスタム設定"
	end
	return "カスタム (" .. table.concat(parts, "・") .. ")"
end

TF.DescribeNoto = TF.GetNotoSummaryLabel

----------------------------------------------------------------
-- 7. Unified Filter Settings Window (SmartTargetWindow)
----------------------------------------------------------------
local function GetAdaptiveRowColors(T, isOn)
	local isLight = (T and (T.isLight or T.IsLightTheme)) == true
	local rowBg, rowBorder, textCol, stateCol, checkBg, checkBorder
	if isOn then
		rowBg       = isLight and (T.RowOddBG or { r = 246, g = 237, b = 216 }) or (T.RowOddBG or { r = 26, g = 37, b = 54 })
		rowBorder   = T.CardBorder or (isLight and { r = 166, g = 126, b = 68 } or { r = 56, g = 78, b = 108 })
		textCol     = isLight and (T.TextPrimary or { r = 38, g = 18, b = 4 }) or { r = 242, g = 246, b = 252 }
		stateCol    = isLight and { r = 28, g = 128, b = 48 } or { r = 86, g = 232, b = 136 }
		checkBg     = T.BtnPrimaryBG or (isLight and { r = 222, g = 174, b = 76 } or { r = 24, g = 102, b = 156 })
		checkBorder = T.BtnPrimaryBorder or (isLight and { r = 148, g = 88, b = 14 } or { r = 64, g = 192, b = 250 })
	else
		rowBg       = isLight and (T.RowEvenBG or { r = 228, g = 215, b = 188 }) or (T.RowEvenBG or { r = 16, g = 22, b = 33 })
		rowBorder   = T.SlotEmptyBorder or (isLight and { r = 168, g = 132, b = 82 } or { r = 34, g = 46, b = 64 })
		textCol     = isLight and (T.TextSecondary or { r = 115, g = 85, b = 52 }) or { r = 126, g = 140, b = 160 }
		stateCol    = textCol
		checkBg     = T.SlotEmptyBG or (isLight and { r = 214, g = 198, b = 168 } or { r = 12, g = 17, b = 27 })
		checkBorder = rowBorder
	end
	return rowBg, rowBorder, textCol, stateCol, checkBg, checkBorder
end

local function CreatePooledFilterRow(parent, idx, def, x, y, w, h)
	local UI = Artemis.UI
	local T = (Artemis.Config and Artemis.Config.Theme) or {}
	local initBg, initBd = GetAdaptiveRowColors(T, true)
	local rowName = parent .. "Row" .. tostring(idx)
	local bdName  = rowName .. "Border"
	local bgName  = rowName .. "BG"

	UI.CreateButton(parent, rowName, {
		text       = "",
		x          = x,
		y          = y,
		width      = w,
		height     = h,
		bg         = { r = initBg.r, g = initBg.g, b = initBg.b, a = 0.94 },
		border     = { r = initBd.r, g = initBd.g, b = initBd.b, a = 0.94 },
		onClick    = function()
			TF.ToggleFilterRow(idx)
		end,
		onHoverEnd = function()
			TF.RefreshFilterRow(idx)
		end,
	})
	WindowSetId(rowName, idx)
	if DoesWindowNameExist(rowName .. "Label") then
		WindowSetShowing(rowName .. "Label", false)
	end
	if UI.Buttons and UI.Buttons[rowName] then
		UI.Buttons[rowName].isIconButton    = true
		UI.Buttons[rowName].hasCustomBg     = true
		UI.Buttons[rowName].hasCustomBorder = true
	end

	local barName = rowName .. "AccentBar"
	CreateWindowFromTemplate(barName, "ArtemisOverlayRectTemplate", rowName)
	WindowSetDimensions(barName, 3, h - 2)
	UI.Anchor(barName, "topleft", rowName, "topleft", 1, 1)
	if WindowSetHandleInput then WindowSetHandleInput(barName, false) end

	local cbBd = rowName .. "CheckBorder"
	CreateWindowFromTemplate(cbBd, "ArtemisOverlayRectTemplate", rowName)
	WindowSetDimensions(cbBd, 16, 16)
	UI.Anchor(cbBd, "left", rowName, "left", 8, 0)
	if WindowSetHandleInput then WindowSetHandleInput(cbBd, false) end

	local cbBg = rowName .. "CheckBg"
	CreateWindowFromTemplate(cbBg, "ArtemisOverlayRectTemplate", rowName)
	WindowSetDimensions(cbBg, 14, 14)
	UI.Anchor(cbBg, "left", rowName, "left", 9, 0)
	if WindowSetHandleInput then WindowSetHandleInput(cbBg, false) end

	local cbMark = UI.CreateLabel(rowName, rowName .. "CheckMark", {
		text      = "✓",
		x         = 8,
		y         = math.floor((h - 16) / 2),
		width     = 16,
		height    = 16,
		align     = "center",
		fontScale = 0.72,
	})
	if WindowSetHandleInput then WindowSetHandleInput(cbMark, false) end

	local swBd = rowName .. "SwatchBorder"
	CreateWindowFromTemplate(swBd, "ArtemisOverlayRectTemplate", rowName)
	WindowSetDimensions(swBd, 10, 10)
	UI.Anchor(swBd, "left", rowName, "left", 28, 0)
	UI.ApplyStyle(swBd, { r = 20, g = 20, b = 20, a = 0.90 })
	if WindowSetHandleInput then WindowSetHandleInput(swBd, false) end

	local swFill = rowName .. "SwatchFill"
	CreateWindowFromTemplate(swFill, "ArtemisOverlayRectTemplate", rowName)
	WindowSetDimensions(swFill, 8, 8)
	UI.Anchor(swFill, "left", rowName, "left", 29, 0)
	UI.ApplyStyle(swFill, { r = def.swatch.r, g = def.swatch.g, b = def.swatch.b, a = 1.0 })
	if WindowSetHandleInput then WindowSetHandleInput(swFill, false) end

	local lblName = UI.CreateLabel(rowName, rowName .. "Title", {
		text      = def.label,
		x         = 42,
		y         = math.floor((h - 16) / 2) + 1,
		width     = w - 76,
		height    = 18,
		align     = "left",
		fontScale = 0.72,
	})
	if WindowSetHandleInput then WindowSetHandleInput(lblName, false) end

	local stateLbl = UI.CreateLabel(rowName, rowName .. "State", {
		text      = "ON",
		x         = w - 34,
		y         = math.floor((h - 16) / 2) + 1,
		width     = 28,
		height    = 18,
		align     = "right",
		fontScale = 0.70,
	})
	if WindowSetHandleInput then WindowSetHandleInput(stateLbl, false) end

	TF.RowControls[idx] = {
		rowName  = rowName,
		bdName   = bdName,
		bgName   = bgName,
		barName  = barName,
		cbBd     = cbBd,
		cbBg     = cbBg,
		cbMark   = cbMark,
		swFill   = swFill,
		lblName  = lblName,
		stateLbl = stateLbl,
		def      = def,
	}
end

function TF.RefreshFilterRow(idx)
	local ctrl = TF.RowControls[idx]
	if not ctrl or not DoesWindowNameExist(ctrl.rowName) then
		return
	end
	local UI   = Artemis.UI
	local T    = (Artemis.Config and Artemis.Config.Theme) or {}
	local def  = ctrl.def
	local isOn = (TF.CurrentSelected[def.flag] == 1)

	local rowBg, rowBorder, textCol, stateCol, checkBg, checkBorder = GetAdaptiveRowColors(T, isOn)
	local bgStyle = { r = rowBg.r,     g = rowBg.g,     b = rowBg.b,     a = 0.94 }
	local bdStyle = { r = rowBorder.r, g = rowBorder.g, b = rowBorder.b, a = 0.94 }

	if UI.Buttons and UI.Buttons[ctrl.rowName] then
		UI.Buttons[ctrl.rowName].bg              = bgStyle
		UI.Buttons[ctrl.rowName].border          = bdStyle
		UI.Buttons[ctrl.rowName].hasCustomBg     = true
		UI.Buttons[ctrl.rowName].hasCustomBorder = true
	end

	UI.ApplyStyle(ctrl.bdName, bdStyle)
	UI.ApplyStyle(ctrl.bgName, bgStyle)

	if isOn then
		UI.ApplyStyle(ctrl.barName, { r = def.swatch.r, g = def.swatch.g, b = def.swatch.b, a = 0.98 })
	else
		UI.ApplyStyle(ctrl.barName, { r = rowBorder.r,  g = rowBorder.g,  b = rowBorder.b,  a = 0.45 })
	end

	UI.ApplyStyle(ctrl.cbBd, { r = checkBorder.r, g = checkBorder.g, b = checkBorder.b, a = 0.96 })
	UI.ApplyStyle(ctrl.cbBg, { r = checkBg.r,     g = checkBg.g,     b = checkBg.b,     a = 0.96 })
	WindowSetShowing(ctrl.cbMark, isOn)
	if isOn then
		local isLight = (T and (T.isLight or T.IsLightTheme)) == true
		local markCol = (isLight and (T.TextPrimary or { r = 38, g = 18, b = 4 })) or { r = 255, g = 255, b = 255 }
		LabelSetTextColor(ctrl.cbMark, markCol.r, markCol.g, markCol.b)
	end

	UI.ApplyStyle(ctrl.swFill, { r = def.swatch.r, g = def.swatch.g, b = def.swatch.b, a = isOn and 1.0 or 0.45 })
	LabelSetTextColor(ctrl.lblName, textCol.r, textCol.g, textCol.b)
	UI.SetLabelText(ctrl.stateLbl, isOn and "ON" or "OFF")
	LabelSetTextColor(ctrl.stateLbl, stateCol.r, stateCol.g, stateCol.b)
end

function TF.RefreshAllFilterRows()
	for idx = 1, #TF.FilterDefs do
		TF.RefreshFilterRow(idx)
	end

	local UI = Artemis.UI
	local curNoto = TF.BuildNotoStringFromSelection()
	local activePresetId = TF.DetectMatchingPresetId(curNoto)
	for i = 1, #TF.Presets do
		local p = TF.Presets[i]
		local btnName = TF.PresetButtons[p.id]
		if btnName and DoesWindowNameExist(btnName) then
			UI.UpdateButtonStyle(btnName, (activePresetId == p.id) and "active" or "default")
		end
	end
end

function TF.ToggleFilterRow(idx)
	local def = TF.FilterDefs[idx]
	if not def then return end
	local flag    = def.flag
	local nextVal = (TF.CurrentSelected[flag] == 1) and 0 or 1
	TF.CurrentSelected[flag] = nextVal
	if def.syncFlag then
		TF.CurrentSelected[def.syncFlag] = nextVal
	end
	if flag == 3 and nextVal == 1 then
		TF.CurrentSelected[23] = 0
	elseif flag == 23 and nextVal == 1 then
		TF.CurrentSelected[3] = 0
	end
	TF.RefreshAllFilterRows()
end

function TF.ApplyPreset(presetNoto)
	TF.LoadNotoStringIntoSelection(presetNoto)
	TF.RefreshAllFilterRows()
end

function TF.SetAllCheckboxes(val)
	for i = 1, #TF.FilterDefs do
		local def = TF.FilterDefs[i]
		if val == 1 then
			if not def.isExclusion then
				TF.CurrentSelected[def.flag] = 1
				if def.syncFlag then TF.CurrentSelected[def.syncFlag] = 1 end
			else
				TF.CurrentSelected[def.flag] = 0
				if def.syncFlag then TF.CurrentSelected[def.syncFlag] = 0 end
			end
		else
			TF.CurrentSelected[def.flag] = 0
			if def.syncFlag then TF.CurrentSelected[def.syncFlag] = 0 end
		end
	end
	TF.RefreshAllFilterRows()
end

function TF.SetAttackCountUI(count)
	count = math.max(TF.MIN_ATTACK_COUNT, math.min(TF.MAX_ATTACK_COUNT, math.floor((tonumber(count) or TF.DEFAULT_ATTACK_COUNT) + 0.5)))
	TF.CurrentCount = count
	if TF.CountSlider and Artemis.UI and Artemis.UI.SetSliderValue then
		Artemis.UI.SetSliderValue(TF.CountSlider, count)
	end
	local valLbl = TF.WindowName .. "DistValueLabel"
	if DoesWindowNameExist(valLbl) then
		Artemis.UI.SetLabelText(valLbl, tostring(count) .. " 体")
	end
end

function TF.SetCountCardVisible(showCount)
	local win = TF.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	TF.CurrentShowCount = (showCount == true)
	local UI = Artemis.UI
	local targetH = TF.CurrentShowCount and TF.WIN_H_FULL or TF.WIN_H_COMPACT
	local footerY = TF.CurrentShowCount and 547 or 477

	WindowSetDimensions(win, TF.WIN_W, targetH)

	for _, child in ipairs({ "DistCard", "DistHeader", "DistValueLabel", "DistResetBtn", "DistSlider" }) do
		if DoesWindowNameExist(win .. child) then
			WindowSetShowing(win .. child, TF.CurrentShowCount)
		end
	end

	if DoesWindowNameExist(win .. "FooterHint") then
		UI.Anchor(win .. "FooterHint", "topleft", win, "topleft", 14, footerY + 7)
	end
	if DoesWindowNameExist(win .. "SaveBtn") then
		UI.Anchor(win .. "SaveBtn", "topleft", win, "topleft", TF.WIN_W - 232, footerY)
	end
	if DoesWindowNameExist(win .. "CancelBtn") then
		UI.Anchor(win .. "CancelBtn", "topleft", win, "topleft", TF.WIN_W - 98, footerY)
	end
end

function TF.EnsureWindowCreated()
	local win = TF.WindowName
	if DoesWindowNameExist(win) then
		return
	end

	local UI = Artemis.UI
	local T  = (Artemis.Config and Artemis.Config.Theme) or {}

	UI.CreateWindow(win, {
		width      = TF.WIN_W,
		height     = TF.WIN_H_FULL,
		x          = 340,
		y          = 160,
		movable    = true,
		ignoreLock = true,
		savePos    = true,
	})

	-- Header Title & Close Button (Y = 0..32)
	UI.CreateLabel(win, win .. "HeaderTitle", {
		text      = "TARGET FILTER  /  ターゲットフィルター設定",
		x         = 14,
		y         = 8,
		width     = TF.WIN_W - 60,
		height    = 20,
		fontScale = 0.80,
		color     = T.TextPrimary or { r = 240, g = 246, b = 252 },
	})
	UI.CreateButton(win, win .. "CloseBtn", {
		text      = "X",
		x         = TF.WIN_W - 32,
		y         = 5,
		width     = 24,
		height    = 22,
		style     = "ghost",
		fontScale = 0.72,
		onClick   = function()
			TF.CancelConfig()
		end,
	})

	-- 1. Target Action / Dock Subtitle Card (Y = 36, H = 26)
	UI.CreateCard(win, win .. "SlotCard", {
		x = 12, y = 36, width = TF.WIN_W - 24, height = 26,
	})
	UI.CreateLabel(win, win .. "SlotInfoLabel", {
		text      = "対象: ターゲットフィルター設定",
		x         = 22,
		y         = 41,
		width     = TF.WIN_W - 44,
		height    = 18,
		color     = T.TextAccent or { r = 56, g = 189, b = 248 },
		fontScale = 0.74,
	})

	-- 2. Preset Buttons Bar (Y = 68, H = 26)
	UI.CreateLabel(win, win .. "PresetTitle", {
		text      = "プリセット:",
		x         = 12,
		y         = 73,
		width     = 56,
		height    = 18,
		color     = T.TextSecondary or { r = 156, g = 172, b = 194 },
		fontScale = 0.68,
	})

	TF.PresetButtons = {}
	local px = 68
	for i = 1, #TF.Presets do
		local p = TF.Presets[i]
		local btnW = tonumber(p.width) or 72
		local btnName = win .. "PresetBtn_" .. p.id
		UI.CreateButton(win, btnName, {
			text      = p.label,
			x         = px,
			y         = 68,
			width     = btnW,
			height    = 24,
			style     = "default",
			fontScale = 0.62,
			tooltip   = p.tip,
			onClick   = function()
				TF.ApplyPreset(p.noto)
			end,
		})
		TF.PresetButtons[p.id] = btnName
		px = px + btnW + 3
	end

	UI.CreateButton(win, win .. "AllOnBtn", {
		text      = "全ON",
		x         = px + 1,
		y         = 68,
		width     = 36,
		height    = 24,
		style     = "ghost",
		fontScale = 0.62,
		tooltip   = "すべての対象カテゴリをONにします",
		onClick   = function()
			TF.SetAllCheckboxes(1)
		end,
	})
	UI.CreateButton(win, win .. "AllOffBtn", {
		text      = "全OFF",
		x         = px + 39,
		y         = 68,
		width     = 39,
		height    = 24,
		style     = "ghost",
		fontScale = 0.62,
		tooltip   = "すべてのチェックをOFFにします",
		onClick   = function()
			TF.SetAllCheckboxes(0)
		end,
	})

	-- 3. Category 1 (Left Card, 6 rows) & Category 2 (Right Card, 5 rows) (Y = 98, H = 227)
	local colW = 284
	local catH = 227
	UI.CreateCard(win, win .. "Cat1Card", { x = 12,  y = 98, width = colW, height = catH })
	UI.CreateLabel(win, win .. "Cat1Header", {
		text      = "■ 1. NPC・モンスター・動物",
		x         = 22,
		y         = 104,
		width     = colW - 20,
		height    = 18,
		color     = T.TextAccent or { r = 56, g = 189, b = 248 },
		fontScale = 0.74,
	})
	UI.CreateDivider(win, win .. "Cat1Div", { x = 20, y = 124, width = colW - 16 })

	UI.CreateCard(win, win .. "Cat2Card", { x = 304, y = 98, width = colW, height = catH })
	UI.CreateLabel(win, win .. "Cat2Header", {
		text      = "■ 2. プレイヤー (PC)",
		x         = 314,
		y         = 104,
		width     = colW - 20,
		height    = 18,
		color     = T.TextAccent or { r = 56, g = 189, b = 248 },
		fontScale = 0.74,
	})
	UI.CreateDivider(win, win .. "Cat2Div", { x = 312, y = 124, width = colW - 16 })

	TF.RowControls = {}
	local rowH   = 28
	local rowGap = 31
	for i = 1, 6 do
		local def1 = TF.FilterDefs[i]
		CreatePooledFilterRow(win, def1.idx, def1, 20, 130 + (i - 1) * rowGap, colW - 16, rowH)
	end
	for i = 1, 5 do
		local def2 = TF.FilterDefs[6 + i]
		CreatePooledFilterRow(win, def2.idx, def2, 312, 130 + (i - 1) * rowGap, colW - 16, rowH)
	end

	-- 4. Category 3 (Bottom Full-Width Card: Summons / Own Pets / Exclusions) (Y = 331, H = 136)
	local cat3W = TF.WIN_W - 24
	UI.CreateCard(win, win .. "Cat3Card", { x = 12, y = 331, width = cat3W, height = 136 })
	UI.CreateLabel(win, win .. "Cat3Header", {
		text      = "■ 3. 召喚生物・自分のペット・除外フィルター",
		x         = 22,
		y         = 337,
		width     = cat3W - 20,
		height    = 18,
		color     = T.TextAccent or { r = 56, g = 189, b = 248 },
		fontScale = 0.74,
	})
	UI.CreateDivider(win, win .. "Cat3Div", { x = 20, y = 357, width = cat3W - 16 })

	for i = 1, 3 do
		local defL = TF.FilterDefs[11 + i]
		CreatePooledFilterRow(win, defL.idx, defL, 20, 363 + (i - 1) * rowGap, colW - 16, rowH)

		local defR = TF.FilterDefs[14 + i]
		CreatePooledFilterRow(win, defR.idx, defR, 312, 363 + (i - 1) * rowGap, colW - 16, rowH)
	end

	-- 5. Target Quantity Card (Shown ONLY for Shortcut Action #7: AttackAll) (Y = 473, H = 64)
	UI.CreateCard(win, win .. "DistCard", { x = 12, y = 473, width = cat3W, height = 64 })
	UI.CreateLabel(win, win .. "DistHeader", {
		text      = "■ 4. 攻撃するターゲット数量指定 (近い順: 1〜40体)",
		x         = 22,
		y         = 479,
		width     = 360,
		height    = 18,
		color     = T.TextAccent or { r = 56, g = 189, b = 248 },
		fontScale = 0.74,
	})
	UI.CreateLabel(win, win .. "DistValueLabel", {
		text      = "20 体",
		x         = 390,
		y         = 479,
		width     = 90,
		height    = 18,
		align     = "right",
		color     = T.TextPrimary or { r = 240, g = 246, b = 252 },
		fontScale = 0.78,
	})
	UI.CreateButton(win, win .. "DistResetBtn", {
		text      = "標準に戻す",
		x         = 496,
		y         = 477,
		width     = 82,
		height    = 22,
		style     = "ghost",
		fontScale = 0.68,
		tooltip   = "ターゲット数量を初期値 (20体) に戻します",
		onClick   = function()
			TF.SetAttackCountUI(TF.DEFAULT_ATTACK_COUNT)
		end,
	})

	TF.CountSlider = UI.CreateSlider(win, win .. "DistSlider", {
		x       = 24,
		y       = 505,
		width   = 540,
		min     = TF.MIN_ATTACK_COUNT,
		max     = TF.MAX_ATTACK_COUNT,
		step    = 1,
		value   = TF.CurrentCount,
		onSlide = function(val)
			TF.CurrentCount = val
			if DoesWindowNameExist(win .. "DistValueLabel") then
				UI.SetLabelText(win .. "DistValueLabel", tostring(val) .. " 体")
			end
		end,
	})

	-- 6. Footer Bar
	UI.CreateLabel(win, win .. "FooterHint", {
		text      = "※ チェック変更後 [保存して適用] で即反映されます",
		x         = 14,
		y         = 554,
		width     = 350,
		height    = 18,
		wordwrap  = false,
		color     = T.TextSecondary or { r = 156, g = 172, b = 194 },
		fontScale = 0.68,
	})

	UI.CreateButton(win, win .. "SaveBtn", {
		text      = "保存して適用 (OK)",
		x         = TF.WIN_W - 232,
		y         = 547,
		width     = 126,
		height    = 30,
		style     = "primary",
		fontScale = 0.74,
		onClick   = function()
			TF.SaveConfig()
		end,
	})

	UI.CreateButton(win, win .. "CancelBtn", {
		text      = "キャンセル",
		x         = TF.WIN_W - 98,
		y         = 547,
		width     = 86,
		height    = 30,
		style     = "default",
		fontScale = 0.74,
		onClick   = function()
			TF.CancelConfig()
		end,
	})

	WindowSetShowing(win, false)
end

function TF.ApplyTheme()
	local win = TF.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local T  = (Artemis.Config and Artemis.Config.Theme) or {}
	local ac = T.TextAccent    or { r = 56,  g = 189, b = 248 }
	local sc = T.TextSecondary or { r = 156, g = 172, b = 194 }
	local pr = T.TextPrimary   or { r = 240, g = 246, b = 252 }

	for _, hdr in ipairs({ "SlotInfoLabel", "Cat1Header", "Cat2Header", "Cat3Header", "DistHeader" }) do
		if DoesWindowNameExist(win .. hdr) then
			LabelSetTextColor(win .. hdr, ac.r, ac.g, ac.b)
		end
	end
	for _, sub in ipairs({ "PresetTitle", "FooterHint" }) do
		if DoesWindowNameExist(win .. sub) then
			LabelSetTextColor(win .. sub, sc.r, sc.g, sc.b)
		end
	end
	for _, prLbl in ipairs({ "HeaderTitle", "DistValueLabel" }) do
		if DoesWindowNameExist(win .. prLbl) then
			LabelSetTextColor(win .. prLbl, pr.r, pr.g, pr.b)
		end
	end
	TF.RefreshAllFilterRows()
end

----------------------------------------------------------------
-- 8. Public Open / Save / Cancel API
----------------------------------------------------------------
function TF.Open(opts)
	opts = opts or {}
	TF.EnsureWindowCreated()

	local notoStr   = opts.notoString or TF.GetSavedDefaultNoto()
	local showCount = (opts.showCount == true)
	local count     = tonumber(opts.count) or TF.GetSavedDefaultCount()

	TF.CurrentOnSave = opts.onSave
	TF.LoadNotoStringIntoSelection(notoStr)
	TF.SetAttackCountUI(count)
	TF.SetCountCardVisible(showCount)
	TF.RefreshAllFilterRows()

	local win = TF.WindowName
	if DoesWindowNameExist(win .. "HeaderTitle") then
		Artemis.UI.SetLabelText(win .. "HeaderTitle", opts.title or "TARGET FILTER  /  ターゲットフィルター設定")
	end
	if DoesWindowNameExist(win .. "SlotInfoLabel") then
		Artemis.UI.SetLabelText(win .. "SlotInfoLabel", opts.subtitle or "対象: ターゲットフィルター設定")
	end
	if DoesWindowNameExist(win .. "FooterHint") then
		local defHint = showCount
			and "※ フィルター条件と攻撃対象の上限数量を保存します"
			or  "※ チェック変更後 [保存して適用] で即座に反映されます"
		Artemis.UI.SetLabelText(win .. "FooterHint", opts.footerHint or defHint)
	end

	WindowSetShowing(win, true)
	TF.ApplyTheme()
end

function TF.SaveConfig()
	local notoStr = TF.BuildNotoStringFromSelection()
	local count   = math.max(TF.MIN_ATTACK_COUNT, math.min(TF.MAX_ATTACK_COUNT, tonumber(TF.CurrentCount) or TF.DEFAULT_ATTACK_COUNT))

	TF.MobileClassCache = {}
	TF.SaveDefaultSettings(notoStr, count)

	local cb = TF.CurrentOnSave
	TF.CurrentOnSave = nil

	if DoesWindowNameExist(TF.WindowName) then
		WindowSetShowing(TF.WindowName, false)
	end

	if type(cb) == "function" then
		pcall(cb, notoStr, count)
	end
end

function TF.CancelConfig()
	TF.CurrentOnSave = nil
	if DoesWindowNameExist(TF.WindowName) then
		WindowSetShowing(TF.WindowName, false)
	end
end

function TF.Initialize()
	-- TargetFilter is ready immediately on load; window is created lazily on first Open()
end

function TF.Shutdown()
	TF.RowControls   = {}
	TF.PresetButtons = {}
	TF.CountSlider   = nil
	if DoesWindowNameExist(TF.WindowName) then
		DestroyWindow(TF.WindowName)
	end
end
