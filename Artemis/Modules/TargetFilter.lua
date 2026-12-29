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
	{ id = "blue",    name = "ネーム青 (イノセント)", r = 0,   g = 130, b = 255, a = 1.00 },
	{ id = "red",     name = "ネーム赤 (殺人者・PK)", r = 255, g = 64,  b = 64,  a = 1.00 },
	{ id = "orange",  name = "ネーム橙 (敵対ギルド)", r = 242, g = 159, b = 77,  a = 1.00 },
	{ id = "green",   name = "ネーム緑 (味方・同盟)", r = 0,   g = 180, b = 0,   a = 1.00 },
	{ id = "grey",    name = "ネーム灰 (犯罪者・灰)", r = 225, g = 225, b = 225, a = 0.98 },
	{ id = "yellow",  name = "ネーム黄 (無敵・NPC)",  r = 255, g = 255, b = 0,   a = 1.00 },
	{ id = "purple",  name = "ネーム紫 (名誉対象)",   r = 163, g = 73,  b = 164, a = 1.00 },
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
TF.CLASS_CACHE_TTL  = 30.0 -- [BUG-092] Extended from 5s to 30s to prevent crowd reclassification storms
TF.LastCacheSweepAt = 0

-- Dialog state
TF.CurrentSelected         = {} -- [1..25] = 0 or 1
TF.CurrentCount            = TF.DEFAULT_ATTACK_COUNT
TF.CurrentShowCount        = false
TF.CurrentShowParagonAvoid = false
TF.CurrentOnSave           = nil
TF.RowControls             = {}
TF.PresetButtons           = {}
TF.CountSlider             = nil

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

	-- Category 3: 召喚・自ペット（ONで狙う） / Category 4: 誤爆防止・除外（ONで狙わない）
	{ idx = 12, cat = 3, flag = 11, syncFlag = 12,  label = "敵の召喚生物 (EV・BS等)",   swatch = { r = 255, g = 160, b = 110 }, tooltip = "敵対的な召喚生物（EV・BS・赤/灰召喚など）をONでターゲット対象に含めます" },
	{ idx = 13, cat = 3, flag = 15, syncFlag = nil, label = "味方の召喚生物 (自召喚等)", swatch = { r = 140, g = 225, b = 255 }, tooltip = "自分や味方が召喚した召喚生物をONでターゲット対象に含めます" },
	{ idx = 14, cat = 3, flag = 20, syncFlag = nil, label = "自分のペット",             swatch = { r = 80,  g = 240, b = 120 }, tooltip = "自分が連れているペットをONでターゲット対象に含めます（回復・支援用など）" },
	{ idx = 15, cat = 3, flag = 21, syncFlag = nil, isExclusion = true, label = "他人のペットを除外",     swatch = { r = 248, g = 132, b = 96 }, tooltip = "他プレイヤーのテイム済・親愛化ペットをターゲット対象から除外します（誤爆防止）" },
	{ idx = 16, cat = 3, flag = 22, syncFlag = nil, isExclusion = true, label = "パーティ仲間を除外",     swatch = { r = 248, g = 132, b = 96 }, tooltip = "同じパーティのメンバーをターゲット対象から除外します（誤爆防止）" },
	{ idx = 17, cat = 3, flag = 23, syncFlag = nil, isExclusion = true, label = "同盟・ギルド(緑)を除外", swatch = { r = 248, g = 132, b = 96 }, tooltip = "同盟・ギルド（緑ネーム）をターゲット対象から除外します（上の「緑ネーム PC」より優先して誤爆を防止）" },

	-- Category 5: 同距離時のターゲット優先度（5202: 近い対象をターゲット専用・Flag 24）
	{ idx = 18, cat = 5, flag = 24, syncFlag = nil, isSoftAvoid = true, label = "同距離時は (Paragon) を後回し", swatch = { r = 242, g = 196, b = 72 }, tooltip = "同じ距離に通常モンスターと (Paragon) が並んだ場合、通常モンスターを優先します（パラゴンが単独で最も近い場合はそのままターゲットします）" },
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
		-- BUG-470: Keep action-specific bits (Flag 24/25) cleared in shared default noto so Flag 24 does not leak to other actions
		Interface.SaveString(TF.SAVE_KEY_DEFAULT_NOTO, string.sub(notoStr, 1, 23) .. "00")
	end
	if Interface and Interface.SaveNumber and tonumber(count) then
		local c = math.max(TF.MIN_ATTACK_COUNT, math.min(TF.MAX_ATTACK_COUNT, math.floor(tonumber(count) + 0.5)))
		Interface.SaveNumber(TF.SAVE_KEY_DEFAULT_COUNT, c)
	end
end

----------------------------------------------------------------
-- 3. Own Pet Detection & On-Screen Mobile Collector
----------------------------------------------------------------
-- BUG-592: Lightweight O(1) summoned creature detector (NEVER calls RegisterWindowData).
-- Distinguishes non-renameable summons (e.g. A Rising Colossus, Energy Vortex, Blade Spirit, Animated Weapon,
-- Nature's Fury, Revenant — where Packet 0x11 sets canRename=0 => MobileStatus.MyPet==false) from released tame pets.
function TF.IsSummonedCreature(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return false
	end

	-- 1. Check MobileName / MobileStatus name against AlwaysSummonNames and "(summoned)" / "(召喚)" suffix
	local rawNameStr = ""
	local mn = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
	if mn and mn.MobName and mn.MobName ~= L"" and mn.MobName ~= "" then
		rawNameStr = S(mn.MobName)
	end
	if rawNameStr == "" then
		local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
		if ms and ms.MobName and ms.MobName ~= L"" and ms.MobName ~= "" then
			rawNameStr = S(ms.MobName)
		end
	end
	if rawNameStr ~= "" then
		local lowerRaw = string.gsub(string.lower(rawNameStr), "^%s*(.-)%s*$", "%1")
		if (TF.AlwaysSummonNames and TF.AlwaysSummonNames[lowerRaw])
			or string.find(lowerRaw, "(summoned)", 1, true)
			or string.find(lowerRaw, "（召喚）", 1, true)
			or string.find(lowerRaw, "(召喚)", 1, true)
		then
			return true
		end
	end

	-- 2. Check ALREADY-cached OPL TIDs / PropertyList (never calls RegisterWindowData)
	local propData = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobileId])
		or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[mobileId]
			and (ItemProperties.CachedObjectProps[mobileId].data or ItemProperties.CachedObjectProps[mobileId]))
	if propData then
		local props = propData.PropertiesTids
		if type(props) == "table" and #props > 0 then
			local lifeTids = ItemPropertiesInfo and ItemPropertiesInfo.LifeSpanTid
			for i = 1, #props do
				local tid = tonumber(props[i])
				if tid == 1049646 or tid == 1153089 or (lifeTids and lifeTids[tid]) then
					return true
				end
			end
		end
		local pList = propData.PropertiesList
		if type(pList) == "table" and #pList > 0 then
			for i = 1, #pList do
				local pWStr = pList[i]
				if pWStr then
					local pStr = string.lower(S(pWStr))
					if string.find(pStr, "(summoned)", 1, true)
						or string.find(pStr, "（召喚）", 1, true)
						or string.find(pStr, "(召喚)", 1, true)
					then
						return true
					end
					if i == 1 then
						local clean1 = string.gsub(pStr, "^%s*(.-)%s*$", "%1")
						if TF.AlwaysSummonNames and TF.AlwaysSummonNames[clean1] then
							return true
						end
					end
				end
			end
		end
	end

	-- 3. Check existing MobileClassCache or CreaturesDB Summon classification (cache-backed, no RegisterWindowData)
	local cached = TF.MobileClassCache and TF.MobileClassCache[mobileId]
	if cached then
		if cached.isSummon == true then
			return true
		end
		if rawNameStr == "" or cached.rawNameStr == rawNameStr then
			return false
		end
	end
	if rawNameStr ~= "" and TF.GetMobileClassification then
		local noto = (mn and tonumber(mn.Notoriety) or 0) + 1
		local cls = TF.GetMobileClassification(mobileId, rawNameStr, noto)
		if cls and cls.isSummon == true then
			return true
		end
	end

	return false
end

function TF.IsOwnPet(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return false
	end
	-- Released pets & 0-follower state immediately override stale C++ Pets / IsObjectIdPet caches
	if PetWindow and PetWindow.IsReleasedBlacklisted and PetWindow.IsReleasedBlacklisted(mobileId) then
		return false
	end
	if WindowData and WindowData.PlayerStatus then
		local maxF = tonumber(WindowData.PlayerStatus.MaxFollowers) or 0
		local curF = tonumber(WindowData.PlayerStatus.Followers) or 0
		if maxF > 0 and curF <= 0 then
			return false
		end
	end
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	if ms and ms.MyPet == true then
		return true
	end
	-- BUG-592: Non-renameable summons (A Rising Colossus, EV, BS, etc.) report Packet 0x11 canRename=0 => MyPet==false.
	-- Do not short-circuit them out before IsObjectIdPet / WindowData.Pets.PetId checks; other players' summons still return false.
	if ms and ms.MyPet == false and ms.IsDead ~= true and (tonumber(ms.CurrentHealth) or 1) > 0
		and not TF.IsSummonedCreature(mobileId)
	then
		return false
	end
	if type(IsObjectIdPet) == "function" then
		local ok, res = pcall(IsObjectIdPet, mobileId)
		if ok and res == true then
			return true
		end
	end
	if PetWindow and ((PetWindow.IsActivePet and PetWindow.IsActivePet[mobileId]) or (PetWindow.ReversePet and PetWindow.ReversePet[mobileId])) then
		return true
	end
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for _, pid in pairs(WindowData.Pets.PetId) do
			if tonumber(pid) == mobileId then
				return true
			end
		end
	end
	return false
end

function TF.GetAllOnScreenMobiles()
	-- BUG-577 (PB-15): 1-frame memoization keyed by Scheduler.FrameCounter (returns shallow copy so callers may sort safely)
	local curFrame = (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.FrameCounter)) or 0
	if curFrame > 0 and TF._FrameMobilesNum == curFrame and TF._FrameMobilesList then
		local cached = TF._FrameMobilesList
		local copy = {}
		for i = 1, #cached do
			copy[i] = cached[i]
		end
		return copy
	end

	local seen     = {}
	local results  = {}
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0

	local function tryAdd(mobId)
		mobId = tonumber(mobId) or 0
		if mobId > 0 and mobId ~= playerId and not seen[mobId] then
			-- [BUG-092] Mark seen BEFORE IsMobile/distance checks (negative-cache out-of-range IDs across all 7 sources)
			seen[mobId] = true
			if IsMobile and IsMobile(mobId) then
				local dist = GetDistanceFromPlayer and tonumber(GetDistanceFromPlayer(mobId)) or 0
				if dist and dist >= 0 and dist <= 26 then
					results[#results + 1] = mobId
				end
			end
		end
	end

	-- 1. Native C++ GetAllMobileTargets() (iterate via pairs so sparse/0-based tables never truncate)
	if type(GetAllMobileTargets) == "function" then
		local ok, targets = pcall(GetAllMobileTargets)
		if ok and type(targets) == "table" then
			for _, mobId in pairs(targets) do
				tryAdd(mobId)
			end
		end
	end

	-- 2. Active Own Pets from WindowData.Pets.PetId
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for _, petId in pairs(WindowData.Pets.PetId) do
			tryAdd(petId)
		end
	end

	-- 3. OverheadText.ActiveIdList
	if OverheadText and type(OverheadText.ActiveIdList) == "table" then
		for id, _ in pairs(OverheadText.ActiveIdList) do
			tryAdd(id)
		end
	end

	-- 4. ObjectHandleWindow active handles & snapshot
	if ObjectHandleWindow then
		if type(ObjectHandleWindow.hasWindow) == "table" then
			for id, active in pairs(ObjectHandleWindow.hasWindow) do
				if active then
					tryAdd(id)
				end
			end
		end
		if ObjectHandleWindow.LastSnapshot and type(ObjectHandleWindow.LastSnapshot.ObjectId) == "table" then
			local snap = ObjectHandleWindow.LastSnapshot
			local cnt  = tonumber(snap.count) or #snap.ObjectId
			for i = 1, cnt do
				if not snap.IsMobile or snap.IsMobile[i] == true then
					tryAdd(snap.ObjectId[i])
				end
			end
		end
	end
	if WindowData and WindowData.ObjectHandle and type(WindowData.ObjectHandle.ObjectId) == "table" then
		local oh = WindowData.ObjectHandle
		for i = 1, #oh.ObjectId do
			if not oh.IsMobile or oh.IsMobile[i] == true then
				tryAdd(oh.ObjectId[i])
			end
		end
	end

	-- 4b. MobilesOnScreen docked/tracked mobile lists
	if MobilesOnScreen then
		if type(MobilesOnScreen.DockMobileLists) == "table" then
			for _, list in pairs(MobilesOnScreen.DockMobileLists) do
				if type(list) == "table" then
					for _, id in pairs(list) do
						tryAdd(id)
					end
				end
			end
		end
		if type(MobilesOnScreen.MobilesSort) == "table" then
			for _, list in pairs(MobilesOnScreen.MobilesSort) do
				if type(list) == "table" then
					for _, id in pairs(list) do
						tryAdd(id)
					end
				end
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

	-- 7. WindowData.MobileName & WindowData.MobileStatus tables
	if WindowData and type(WindowData.MobileName) == "table" then
		for id, _ in pairs(WindowData.MobileName) do
			if type(id) == "number" then
				tryAdd(id)
			end
		end
	end
	if WindowData and type(WindowData.MobileStatus) == "table" then
		for id, _ in pairs(WindowData.MobileStatus) do
			if type(id) == "number" then
				tryAdd(id)
			end
		end
	end

	-- 8. CurrentTarget, TargetWindow & PartySync Focus IDs
	if WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId then
		tryAdd(WindowData.CurrentTarget.TargetId)
	end
	if TargetWindow and TargetWindow.TargetId then
		tryAdd(TargetWindow.TargetId)
	end
	if PartySync then
		if PartySync.SelfEnemyId then tryAdd(PartySync.SelfEnemyId) end
		if PartySync.SelfPinnedId then tryAdd(PartySync.SelfPinnedId) end
		if PartySync.SharedFocus and PartySync.SharedFocus.enemyId then
			tryAdd(PartySync.SharedFocus.enemyId)
		end
	end

	if curFrame > 0 then
		TF._FrameMobilesNum = curFrame
		local copy = {}
		for i = 1, #results do
			copy[i] = results[i]
		end
		TF._FrameMobilesList = copy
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
	"the healer", "the wandering healer", "the fortune teller", "the fortuneteller",
	"the barker", "the barkeep", "the barkeeper", "the innkeeper", "the tavernkeeper", "the waiter", "the waitress",
	"the cook", "the baker", "the butcher", "the miller", "the farmer",
	"the banker", "the minter", "the town crier", "the crier",
	"the provisioner", "the merchant", "the variety dealer", "the peddler", "the shopkeeper",
	"the jeweler", "the tinker", "the clockmaker", "the gypsy",
	"the tailor", "the weaver", "the furtrader", "the furrier", "the tanner", "the cobbler", "the leather worker",
	"the blacksmith", "the armorer", "the weaponsmith", "the iron worker", "the miner",
	"the bowyer", "the fletcher", "the ranger",
	"the carpenter", "the architect", "the real estate broker",
	"the mage", "the alchemist", "the herbalist", "the scribe",
	"the mystic", "the artificer",
	"the shipwright", "the mapmaker", "the fisher", "the fisherman", "the sailor", "the customs",
	"the bard", "the actor", "the artist", "the sculptor", "the glassblower",
	"the animal trainer", "the veterinarian", "the rancher", "the stablemaster", "the shepherd",
	"the paladin", "the chivalry", "the necromancer", "the monk", "the priest",
	"the samurai", "the ninja",
	"the thief", "the rogue", "the beggar",
	"the peasant", "the townsfolk", "the citizen", "the guard", "the wanderer", "the prisoner", "the captive",
	"the guildmaster", "the instructor", "the teacher",
	"the bride", "the groom", "the escort", "the noble", "the seeker of adventure",
	"the harbor master", "the judge", "the notary", "the messenger",
	"the hairstylist", "the barber", "the gardener", "the varietal", "the stonecrafter",
	-- BUG-529: Civic / Trade / Event / Official Town NPC titles
	"the minister", "the governor", "the mayor", "the emissary", "the herald", "the diplomat",
	"the curator", "the steward", "the clerk", "the scholar", "the archivist", "the librarian",
	"the auctioneer", "the registrar", "the collector", "the captain",
}

TF.TownNpcSuffixSet = {}
for _, _sfx in ipairs(TF.TownNpcSuffixes) do
	TF.TownNpcSuffixSet[_sfx] = true
end

TF.WildAnimalNames = {
	-- English (with and without indefinite articles)
	["a cat"] = true, ["cat"] = true, ["a dog"] = true, ["dog"] = true,
	["a pig"] = true, ["pig"] = true, ["a boar"] = true, ["boar"] = true,
	["a horse"] = true, ["horse"] = true, ["a pack horse"] = true, ["pack horse"] = true,
	["a pack llama"] = true, ["pack llama"] = true, ["a llama"] = true, ["llama"] = true,
	["a cow"] = true, ["cow"] = true, ["a bull"] = true, ["bull"] = true,
	["a sheep"] = true, ["sheep"] = true, ["a goat"] = true, ["goat"] = true, ["a mountain goat"] = true, ["mountain goat"] = true,
	["a chicken"] = true, ["chicken"] = true, ["a turkey"] = true, ["turkey"] = true, ["a bird"] = true, ["bird"] = true,
	["a eagle"] = true, ["an eagle"] = true, ["eagle"] = true, ["a crane"] = true, ["crane"] = true, ["a parrot"] = true, ["parrot"] = true,
	["a crow"] = true, ["crow"] = true, ["a raven"] = true, ["raven"] = true, ["a magpie"] = true, ["magpie"] = true,
	["a hind"] = true, ["hind"] = true, ["a great hart"] = true, ["great hart"] = true, ["a deer"] = true, ["deer"] = true, ["a stag"] = true, ["stag"] = true,
	["a rabbit"] = true, ["rabbit"] = true, ["a jackrabbit"] = true, ["jackrabbit"] = true, ["a jack rabbit"] = true, ["jack rabbit"] = true,
	["a rat"] = true, ["rat"] = true, ["a sewer rat"] = true, ["sewer rat"] = true, ["a fox"] = true, ["fox"] = true,
	["a squirrel"] = true, ["squirrel"] = true, ["a ferret"] = true, ["ferret"] = true, ["a skittering hopper"] = true,
	["a timber wolf"] = true, ["timber wolf"] = true, ["a grey wolf"] = true, ["grey wolf"] = true,
	["a white wolf"] = true, ["white wolf"] = true, ["a dire wolf"] = true, ["dire wolf"] = true,
	["a black bear"] = true, ["black bear"] = true, ["a brown bear"] = true, ["brown bear"] = true,
	["a polar bear"] = true, ["polar bear"] = true, ["a grizzly bear"] = true, ["grizzly bear"] = true,
	["a cougar"] = true, ["cougar"] = true, ["a panther"] = true, ["panther"] = true, ["a snow leopard"] = true, ["snow leopard"] = true,
	["a walrus"] = true, ["walrus"] = true, ["a bullfrog"] = true, ["bullfrog"] = true, ["a frog"] = true, ["frog"] = true, ["a toad"] = true, ["toad"] = true,
	["a giant toad"] = true, ["giant toad"] = true, ["a snake"] = true, ["snake"] = true,
	["a dolphin"] = true, ["dolphin"] = true, ["a gorilla"] = true, ["gorilla"] = true,
	["a gaman"] = true, ["gaman"] = true, ["a tropical bird"] = true, ["tropical bird"] = true,
	["a desert ostard"] = true, ["desert ostard"] = true, ["a forest ostard"] = true, ["forest ostard"] = true,
	["a ridgeback"] = true, ["ridgeback"] = true, ["a lowland boura"] = true, ["lowland boura"] = true, ["a ruddy boura"] = true, ["ruddy boura"] = true,
	["a calf"] = true, ["calf"] = true, ["a lamb"] = true, ["lamb"] = true, ["a foal"] = true, ["foal"] = true,
	-- Japanese localized wild/neutral animal names (<Language type="Japanese" useEnglishItemNames="false" />)
	["猫"] = true, ["キャット"] = true, ["犬"] = true, ["ドッグ"] = true,
	["豚"] = true, ["ブタ"] = true, ["イノシシ"] = true, ["ボア"] = true,
	["馬"] = true, ["ホース"] = true, ["荷馬"] = true, ["パックホース"] = true, ["子馬"] = true,
	["ラマ"] = true, ["荷ラマ"] = true, ["パックラマ"] = true,
	["牛"] = true, ["牝牛"] = true, ["牡牛"] = true, ["子牛"] = true, ["ウシ"] = true, ["ブル"] = true,
	["羊"] = true, ["ヒツジ"] = true, ["子羊"] = true, ["ヤギ"] = true, ["山ヤギ"] = true, ["マウンテンゴート"] = true,
	["鶏"] = true, ["ニワトリ"] = true, ["チキン"] = true, ["七面鳥"] = true, ["ターキー"] = true,
	["鳥"] = true, ["小鳥"] = true, ["熱帯鳥"] = true, ["オウム"] = true,
	["鷲"] = true, ["ワシ"] = true, ["イーグル"] = true, ["鶴"] = true, ["ツル"] = true, ["カラス"] = true,
	["鹿"] = true, ["シカ"] = true, ["牝鹿"] = true, ["牡鹿"] = true, ["ハインド"] = true, ["グレートハート"] = true,
	["兎"] = true, ["ウサギ"] = true, ["野ウサギ"] = true, ["ラビット"] = true, ["ジャックラビット"] = true,
	["鼠"] = true, ["ネズミ"] = true, ["ラット"] = true, ["下水ネズミ"] = true, ["リス"] = true, ["フェレット"] = true,
	["狐"] = true, ["キツネ"] = true, ["フォックス"] = true,
	["狼"] = true, ["オオカミ"] = true, ["ハイイロオオカミ"] = true, ["シロオオカミ"] = true,
	["ティンバーウルフ"] = true, ["グレイウルフ"] = true, ["ホワイトウルフ"] = true, ["ダイアウルフ"] = true,
	["熊"] = true, ["クマ"] = true, ["ヒグマ"] = true, ["羆"] = true, ["グリズリー"] = true, ["グリズリーベア"] = true,
	["ツキノワグマ"] = true, ["クロクマ"] = true, ["ブラックベア"] = true, ["ブラウンベア"] = true,
	["ホッキョクグマ"] = true, ["シロクマ"] = true, ["白熊"] = true, ["ポーラーベア"] = true,
	["クーガー"] = true, ["パンサー"] = true, ["ユキヒョウ"] = true, ["スノーレパード"] = true,
	["セイウチ"] = true, ["カエル"] = true, ["蛙"] = true, ["ヒキガエル"] = true, ["ウシガエル"] = true, ["ブルフロッグ"] = true, ["オオヒキガエル"] = true, ["ジャイアントトード"] = true,
	["蛇"] = true, ["ヘビ"] = true, ["スネーク"] = true, ["イルカ"] = true, ["ドルフィン"] = true,
	["ゴリラ"] = true, ["ガマン"] = true, ["オスタード"] = true, ["デザートオスタード"] = true, ["フォレストオスタード"] = true,
	["リッジバック"] = true, ["ボウラ"] = true,
}

TF.AlwaysSummonNames = {
	["an energy vortex"] = true, ["energy vortex"] = true,
	["a blade spirit"] = true, ["blade spirit"] = true, ["a blade spirits"] = true, ["blade spirits"] = true,
	["a rising colossus"] = true, ["rising colossus"] = true,
	["an animated weapon"] = true, ["animated weapon"] = true,
	["a nature's fury"] = true, ["nature's fury"] = true,
	["a revenant"] = true, ["revenant"] = true,
	-- Japanese localized summon names
	["エナジーヴォルテックス"] = true, ["エネルギーヴォルテックス"] = true, ["エナジー・ヴォルテックス"] = true,
	["ブレイドスピリット"] = true, ["ブレードスピリット"] = true, ["ブレイド・スピリット"] = true,
	["ライジングコロッサス"] = true, ["コロッサス"] = true,
	["アニメイテッドウェポン"] = true, ["アニメイテッド・ウェポン"] = true,
	["ネイチャーズフューリー"] = true, ["ネイチャーズ・フューリー"] = true,
	["レヴナント"] = true, ["レブナント"] = true,
}

TF.KnownNamedCreatureNames = {
	["mister gobbles"] = true, ["krampus"] = true,
	["lord oaks"] = true, ["silvani"] = true, ["serado"] = true, ["meraktus"] = true,
	["ilhenir"] = true, ["twaulo"] = true, ["semidar"] = true, ["mephitis"] = true,
	["rikktor"] = true, ["barracoon"] = true, ["neira"] = true, ["harrower"] = true, ["true harrower"] = true,
	["navrey night-eyes"] = true, ["lady melisande"] = true, ["dread horn"] = true, ["travesty"] = true,
	["chief paroxysmus"] = true, ["shimmering effusion"] = true,
	["monstrous interred grizzle"] = true, ["interred grizzle"] = true,
	["slasher of veils"] = true, ["stygian dragon"] = true, ["medusa"] = true, ["primeval lich"] = true,
	["corgul the soulbinder"] = true, ["scalnis"] = true, ["charybdis"] = true, ["osiredon"] = true,
	["pyre"] = true, ["swoop"] = true, ["rend"] = true, ["miasma"] = true,
	["guile"] = true, ["spite"] = true, ["irk"] = true, ["changeling"] = true,
	["abysmal horror"] = true, ["abyssmal horror"] = true, ["darknight creeper"] = true,
	["flesh renderer"] = true, ["impaler"] = true, ["shadow knight"] = true, ["demon knight"] = true,
	-- BUG-299: Article-less dungeon/event monsters (Felucca Deceit etc.)
	["skeletal mare"] = true, ["skeletal grimalkin"] = true, ["skeletal mount"] = true,
	["skeletal cat"] = true, ["skeletal hound"] = true, ["skeletal wolf"] = true,
	["skeletal steed"] = true, ["skeletal dragon"] = true, ["skeletal drake"] = true,
	["skeletal knight"] = true, ["skeletal mage"] = true, ["skeletal lich"] = true,
	["patchwork skeleton"] = true, ["grimalkin"] = true,
	["rotting corpse"] = true, ["mummified corpse"] = true,
	["putrid undead gargoyle"] = true, ["undead gargoyle"] = true,
	["bone knight"] = true, ["bone magi"] = true, ["bone demon"] = true,
	["shadow iron elemental"] = true,
}

-- BUG-299: Unmistakable monster name prefixes for article-less multi-word monsters
TF.MonsterNamePrefixes = {
	"^skeletal%s+", "^putrid%s+", "^rotting%s+", "^undead%s+", "^mummified%s+",
	"^spectral%s+", "^blighted%s+", "^corrupted%s+", "^frenzied%s+", "^plague%s+",
	"^abysmal%s+", "^abyssmal%s+",
}

function TF.IsMonsterPrefixName(lowerRaw)
	if type(lowerRaw) ~= "string" or lowerRaw == "" then return false end
	if string.find(lowerRaw, "%[[%w%-%.%!]+%]") ~= nil then return false end
	if string.find(lowerRaw, "^lord%s+") ~= nil or string.find(lowerRaw, "^lady%s+") ~= nil then
		return false
	end
	local stripped = string.gsub(lowerRaw, "^an?%s+", "")
	stripped = string.gsub(stripped, "^the%s+", "")
	for i = 1, #TF.MonsterNamePrefixes do
		if string.find(stripped, TF.MonsterNamePrefixes[i]) ~= nil then
			return true
		end
	end
	return false
end

function TF.IsInMonsterDictionary(rawLow, cleanLow)
	if type(rawLow) ~= "string" or rawLow == "" then return false end
	local strippedA = string.gsub(cleanLow or rawLow, "^an?%s+", "")
	strippedA = string.gsub(strippedA, "^the%s+", "")
	if TF.KnownNamedCreatureNames[rawLow] or (cleanLow and TF.KnownNamedCreatureNames[cleanLow]) or TF.KnownNamedCreatureNames[strippedA] then
		return true
	end
	if TF.IsMonsterPrefixName(rawLow) or (cleanLow and TF.IsMonsterPrefixName(cleanLow)) then
		return true
	end
	local mnr = Artemis and Artemis.MonsterNameReplacer
	if type(mnr) == "table" then
		local dicts = {
			mnr.MergedDict,
			mnr.ExternalDict,
			mnr.InGameDict,
			mnr.BuiltinFallbackSamples,
			mnr.DefaultEntries,
			mnr.CustomEntries,
			mnr.ReverseJaToEn,
		}
		for i = 1, #dicts do
			local d = dicts[i]
			if type(d) == "table" then
				if d[rawLow] ~= nil or (cleanLow and d[cleanLow] ~= nil) or d[strippedA] ~= nil then
					return true
				end
			end
		end
	end
	return false
end

TF.TownNpcKeywordsJA = {
	"ヒーラー", "放浪のヒーラー", "銀行員", "バンカー", "造幣局員", "タウン・クライヤー", "タウンクライヤー",
	"宿屋の主人", "酒場の主人", "バーテンダー", "ウェイター", "ウェイトレス",
	"料理人", "パン屋", "肉屋", "粉屋", "農夫",
	"道具屋", "商人", "行商人", "宝石商", "細工師", "時計職人", "ジプシー",
	"裁縫師", "機織り", "毛皮商", "革職人", "靴屋",
	"鍛冶屋", "防具屋", "武器屋", "鉱夫", "大工", "建築家", "石工",
	"弓師", "矢師", "レンジャー", "魔法使い", "錬金術師", "薬草師", "書写師", "神秘術師",
	"船大工", "地図屋", "釣り人", "漁師", "船乗り", "税関",
	"吟遊詩人", "役者", "芸術家", "彫刻家", "ガラス職人",
	"動物トレーナー", "獣医", "牧場主", "厩舎番",
	"ギルドマスター", "教官", "教師", "港長", "判事", "公証人", "使者", "理髪師", "庭師",
	"ベンダー", "店名", "執事", "マネキン",
}

local function LookupNormalizedCreaturesDB(lowerRaw, noto)
	if not CreaturesDB or lowerRaw == "" then
		return nil
	end
	local s = string.gsub(lowerRaw, "\n", " ")
	s = string.gsub(s, "^an%s+", "")
	s = string.gsub(s, "^a%s+", "")
	s = string.gsub(s, "%s+an%s+", " ")
	s = string.gsub(s, "%s+a%s+", " ")
	if string.find(s, "paragon", 1, true) then
		s = string.gsub(s, "paragon", "")
		s = string.gsub(s, "[()]", "")
	end
	if string.find(s, "guardian", 1, true) and string.find(s, "(", 1, true) then
		s = string.gsub(s, "guardian", "")
		s = string.gsub(s, "[()]", "")
	end
	local renIdx = string.find(s, "renowned", 1, true)
	if renIdx and renIdx > 2 then
		s = string.sub(s, 1, renIdx - 2) .. "renowned"
	end
	s = string.gsub(s, "%s*%[com%]", "")
	s = string.gsub(s, "%s*%[tb%]", "")
	s = string.gsub(s, "%s*%[sl%]", "")
	s = string.gsub(s, "%s*%[min%]", "")
	s = string.gsub(s, "^%s*(.-)%s*$", "%1")
	if CreaturesDB.NameToType then
		s = CreaturesDB.NameToType(s)
	end
	if (CreaturesDB[s] == nil or s == "hell hound") and noto == 7 and CreaturesDB[s .. " - RED"] ~= nil then
		return s .. " - RED"
	end
	if CreaturesDB[s] ~= nil then
		return s
	end
	return nil
end

function TF.Now()
	if Artemis and Artemis.DataStore and Artemis.DataStore.Now then
		return Artemis.DataStore.Now()
	end
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

-- BUG-470: Paragon name detection (ASCII English "Paragon" case-insensitive + UOSA 29-byte truncation guard)
function TF.IsParagonName(rawNameStr)
	if type(rawNameStr) ~= "string" or rawNameStr == "" then
		return false
	end
	local low = string.lower(rawNameStr)
	if string.find(low, "(paragon)", 1, true) ~= nil then
		return true
	end
	if #rawNameStr >= 25 then
		if string.find(low, "%(parago?n?%s*$") ~= nil
			or string.find(low, "%(para[gn]?%s*$") ~= nil
			or string.find(low, "%(par%s*$") ~= nil
		then
			return true
		end
	end
	return false
end

-- BUG-470: O(1) Paragon lookup using MobileClassCache (fallback reads already-populated MobileName / cached OPL line 1 only; no sync RegisterWindowData)
function TF.IsParagonMobile(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return false
	end
	local cached = TF.MobileClassCache and TF.MobileClassCache[mobileId]
	if cached and TF.Now() <= (cached.expiresAt or 0) then
		return cached.isParagon == true
	end
	local mn = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
	if mn and mn.MobName and TF.IsParagonName(S(mn.MobName)) then
		return true
	end
	local propData = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobileId])
		or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[mobileId] and (ItemProperties.CachedObjectProps[mobileId].data or ItemProperties.CachedObjectProps[mobileId]))
	if propData and type(propData.PropertiesList) == "table" and propData.PropertiesList[1] then
		if TF.IsParagonName(S(propData.PropertiesList[1])) then
			return true
		end
	end
	return false
end

local function IsPcFameOrGuildName(lowName)
	if type(lowName) ~= "string" or lowName == "" then return false end
	local hasGuild = (string.find(lowName, "%[[%w%-%.%!]+%]") ~= nil)
		and not string.find(lowName, "%[com%]")
		and not string.find(lowName, "%[tb%]")
		and not string.find(lowName, "%[sl%]")
		and not string.find(lowName, "%[min%]")
		and not string.find(lowName, "%[renowned%]")
	if hasGuild then return true end
	return (string.find(lowName, "^lord%s+") ~= nil)
		or (string.find(lowName, "^lady%s+") ~= nil)
		or (string.find(lowName, "^the%s+glorious%s+") ~= nil)
		or (string.find(lowName, "^the%s+noble%s+") ~= nil)
		or (string.find(lowName, "^the%s+dread%s+") ~= nil)
		or (string.find(lowName, "^the%s+illustrious%s+") ~= nil)
		or (string.find(lowName, "^the%s+famed%s+") ~= nil)
		or (string.find(lowName, "^the%s+great%s+") ~= nil)
		or (string.find(lowName, "^the%s+eminent%s+") ~= nil)
		or (string.find(lowName, "^the%s+renowned%s+") ~= nil)
		or (string.find(lowName, "^the%s+trustworthy%s+") ~= nil)
		or (string.find(lowName, "^the%s+estimable%s+") ~= nil)
		or (string.find(lowName, "^the%s+honest%s+") ~= nil)
		or (string.find(lowName, "^the%s+commendable%s+") ~= nil)
		or (string.find(lowName, "^the%s+fair%s+") ~= nil)
		or (string.find(lowName, "^the%s+kind%s+") ~= nil)
		or (string.find(lowName, "^the%s+respectable%s+") ~= nil)
		or (string.find(lowName, "^the%s+proper%s+") ~= nil)
		or (string.find(lowName, "^the%s+admirable%s+") ~= nil)
		or (string.find(lowName, "^the%s+good%s+") ~= nil)
		or (string.find(lowName, "^the%s+wicked%s+") ~= nil)
		or (string.find(lowName, "^the%s+vile%s+") ~= nil)
		or (string.find(lowName, "^the%s+sinister%s+") ~= nil)
		or (string.find(lowName, "^the%s+nefarious%s+") ~= nil)
		or (string.find(lowName, "^the%s+despicable%s+") ~= nil)
		or (string.find(lowName, "^the%s+infamous%s+") ~= nil)
		or (string.find(lowName, "^the%s+malicious%s+") ~= nil)
end

function TF.GetMobileClassification(mobileId, rawNameStr, noto, opts)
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

	local explicitProps  = (type(opts) == "table" and opts.props) or nil
	local skipLiveChecks = (type(opts) == "table" and opts.skipLiveChecks == true)

	local propMeta = explicitProps
	if not propMeta and not skipLiveChecks then
		propMeta = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobileId])
			or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[mobileId]
				and (ItemProperties.CachedObjectProps[mobileId].data or ItemProperties.CachedObjectProps[mobileId]))
	end
	local hasOpl = (propMeta ~= nil and (propMeta.PropertiesTids ~= nil or propMeta.PropertiesList ~= nil))

	local now = TF.Now()
	if not skipLiveChecks and now - TF.LastCacheSweepAt > 15.0 then
		TF.LastCacheSweepAt = now
		for id, entry in pairs(TF.MobileClassCache) do
			if now > entry.expiresAt then
				TF.MobileClassCache[id] = nil
			end
		end
	end

	if not explicitProps and not skipLiveChecks then
		local cached = TF.MobileClassCache[mobileId]
		if cached and cached.noto == noto and cached.rawNameStr == rawNameStr and cached.hasOpl == hasOpl and now <= cached.expiresAt then
			return cached
		end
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
	local isParagon    = TF.IsParagonName(rawNameStr)

	-- BUG-307: Town NPC / Guard / Quest Giver protection applies ONLY to non-hostile Blue (2) / Yellow Invul (8).
	-- Hostile dungeon NPCs (noto=4/5/6/7, e.g. Red "Xarot The Black Alchemist") must NEVER be protected as Town NPCs.
	local isNonHostileTownNoto = (noto == 2 or noto == 8)
	local isHostileNoto        = (noto == 4 or noto == 5 or noto == 6 or noto == 7)

	-- NOTE: Never treat statusData.Race == 0 as definite creature!
	-- In UO's network protocol, short 0x11 status packets for other players on screen do NOT
	-- include Race (so statusData.Race is 0 until their paperdoll is opened).

	-- Check ObjectInfo for Player Vendor / NPC Shopkeeper if registered
	if not skipLiveChecks then
		local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[mobileId]
		if objInfo and (objInfo.sellContainerId ~= nil or (objInfo.shopName ~= nil and objInfo.shopName ~= L"")) then
			if isNonHostileTownNoto then
				isTownNpc = true
			end
			isCreature = true
		end

		-- Cross-check OverheadText's settled group cache when available
		if OverheadText and OverheadText.GroupFinal and OverheadText.GroupFinal[mobileId] and OverheadText.GroupCache then
			if OverheadText.GroupCache[mobileId] == "npc" then
				isCreature = true
			end
		end
	end

	local lowerRaw = string.lower(rawNameStr or "")
	lowerRaw = string.gsub(lowerRaw, "^%s*(.-)%s*$", "%1")

	local isRecentlyReleased = (not skipLiveChecks) and ((PetWindow and PetWindow.IsReleasedBlacklisted and PetWindow.IsReleasedBlacklisted(mobileId) == true) or false) or false

	-- 1. [BUG-092] Read ALREADY-populated OPL TIDs ONLY (NEVER call RegisterWindowData(ItemProperties) synchronously here!)
	local propData = propMeta
	local firstPropTid = nil
	local props = propData and propData.PropertiesTids
	if type(props) == "table" and #props > 0 then
		firstPropTid = tonumber(props[1])
		local qTids = ItemPropertiesInfo and ItemPropertiesInfo.QuestGiverTid
		local tamedTids = ItemPropertiesInfo and ItemPropertiesInfo.TamedTid
		local lifeTids = ItemPropertiesInfo and ItemPropertiesInfo.LifeSpanTid
		for i = 1, #props do
			local tid = tonumber(props[i])
			if tid == 1049646 or tid == 1153089 or (lifeTids and lifeTids[tid]) then -- (summoned) / Lifespan
				isSummon = true
			elseif tid == 502006 or tid == 1049608 or (tamedTids and tamedTids[tid]) then -- official (tame) / (bonded) only
				if not isRecentlyReleased then
					isControlled = true
				end
			elseif tid == 1072269 or (qTids and qTids[tid]) then -- Quest Giver
				if isNonHostileTownNoto then
					isQuestGiver = true
				else
					isCreature = true
				end
			elseif tid == 1007148 then -- Guard
				if isNonHostileTownNoto then
					isGuard = true
				else
					isCreature = true
				end
			elseif tid == 1030521 then -- Invulnerable
				isInvulProp = true
			elseif tid == 1062449 or tid == 1062450 or tid == 1062451 or tid == 1156445 or tid == 1043301 or tid == 1151602 or tid == 1153253 then
				if isNonHostileTownNoto then
					isTownNpc = true
				end
				isCreature = true
			end
		end
		-- In UO OPL (0xD6), PlayerMobile line 1 is ALWAYS Cliloc 1050045 (~1_PREFIX~~2_NAME~~3_SUFFIX~) or 1050044.
		-- Any creature/animal species Cliloc TID on line 1 (e.g. 1018xxx..102xxxx, 107xxxx, 111xxxx) is a non-player mobile.
		if firstPropTid and firstPropTid ~= 1050045 and firstPropTid ~= 1050044 and firstPropTid ~= 1061139 then
			isCreature = true
		end
	end

	-- 2. Check raw OPL PropertyList strings if loaded
	local opl1Low = ""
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
				if not isRecentlyReleased and (string.find(pStr, "(tame)", 1, true) or string.find(pStr, "(bonded)", 1, true)
					or string.find(pStr, "（ペット）", 1, true) or string.find(pStr, "(ペット)", 1, true)
					or string.find(pStr, "（親愛化）", 1, true) or string.find(pStr, "(親愛化)", 1, true)) then
					isControlled = true
				end
				if string.find(pStr, "friend of", 1, true) or string.find(pStr, "pet friend", 1, true) then
					isFriend = true
				end
				if i == 1 and pStr ~= "" then
					opl1Low = string.gsub(pStr, "^%s*(.-)%s*$", "%1")
					if not isParagon and TF.IsParagonName(pStr) then
						isParagon = true
					end
					if isHostileNoto then
						-- BUG-307 / BUG-615: OPL line 1 full-name check for hostile dungeon NPCs whose MobileName may be 1-word truncated
						-- (e.g. "Xarot" -> "Xarot The Black Alchemist", "Draelin" -> "Draelin The Mage", "Ylthallynon, The Inquisitor");
						-- exclude PC fame titles & [Guild] tags
						if (not IsPcFameOrGuildName(opl1Low))
							and (string.find(opl1Low, " the ", 1, true) ~= nil or string.find(opl1Low, ", the ", 1, true) ~= nil) then
							isCreature = true
						end
					end
				end
				if string.find(pStr, "quest giver", 1, true) or string.find(pStr, "クエストギバー", 1, true) then
					if isNonHostileTownNoto then
						isQuestGiver = true
					else
						isCreature = true
					end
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
						if isNonHostileTownNoto then
							isTownNpc = true
						else
							isCreature = true
						end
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
		if isNonHostileTownNoto then
			isGuard = true
		elseif isHostileNoto then
			isCreature = true
		end
	end

	if not isTownNpc then
		for i = 1, #TF.TownNpcSuffixes do
			local sfx = TF.TownNpcSuffixes[i]
			if string.find(lowerRaw, sfx, 1, true) then
				if isHostileNoto then
					isCreature = true
				elseif not isNonHostileTownNoto then
					isCreature = true
				elseif sfx == "the mage" and CreaturesDB and CreaturesDB.IsEvilMage then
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

	-- Check general NPC / monster / localized Japanese Town NPC patterns in MobName
	if not isTownNpc and not isGuard then
		if string.find(rawNameStr or "", "ガード", 1, true) or string.find(rawNameStr or "", "衛兵", 1, true) then
			if noto == 2 or noto == 8 then
				isGuard = true
			end
		end
		if not isGuard and (noto == 2 or noto == 8) and TF.TownNpcKeywordsJA then
			for i = 1, #TF.TownNpcKeywordsJA do
				if string.find(rawNameStr or "", TF.TownNpcKeywordsJA[i], 1, true) then
					isTownNpc = true
					break
				end
			end
		end
	end

	-- BUG-529 / BUG-615: Non-hostile Blue (2) / Invulnerable (8) generic Town NPC detection must NOT be blocked by `isCreature`
	-- (OverheadText "npc" or non-PC OPL TID already sets isCreature=true on town NPCs such as "Klog The Minister Of Trade").
	if not isTownNpc and isNonHostileTownNoto and not isControlled and not isSummon and not isFriend then
		local function MatchesGenericTownNpc(nameLow)
			if type(nameLow) ~= "string" or nameLow == "" or IsPcFameOrGuildName(nameLow) then
				return false
			end
			return (string.find(nameLow, " the ", 1, true) ~= nil)
				or (string.find(nameLow, ", the ", 1, true) ~= nil)
				or (string.find(nameLow, "mannequin", 1, true) ~= nil)
				or (string.find(nameLow, "steward", 1, true) ~= nil)
				or (string.find(nameLow, "barkeep", 1, true) ~= nil)
				or (string.find(nameLow, "vendor", 1, true) ~= nil)
				or (string.find(nameLow, "ベンダー", 1, true) ~= nil)
				or (string.find(nameLow, "マネキン", 1, true) ~= nil)
				or (string.find(nameLow, "執事", 1, true) ~= nil)
		end
		if MatchesGenericTownNpc(lowerRaw) or MatchesGenericTownNpc(opl1Low) then
			isTownNpc = true
		end
	end

	if not isTownNpc and not isCreature then
		if ((not IsPcFameOrGuildName(lowerRaw)) and (string.find(lowerRaw, " the ", 1, true) or string.find(lowerRaw, ", the ", 1, true)))
			or (opl1Low ~= "" and (not IsPcFameOrGuildName(opl1Low)) and (string.find(opl1Low, " the ", 1, true) or string.find(opl1Low, ", the ", 1, true)))
			or string.find(lowerRaw, "mannequin", 1, true)
			or string.find(lowerRaw, "steward", 1, true)
			or string.find(lowerRaw, "barkeep", 1, true)
			or string.find(lowerRaw, "vendor", 1, true)
			or string.find(lowerRaw, "ベンダー", 1, true)
			or string.find(lowerRaw, "マネキン", 1, true)
			or string.find(lowerRaw, "執事", 1, true) then
			isCreature = true
		elseif string.find(lowerRaw, "(changeling)", 1, true)
			or string.find(rawNameStr or "", "チェンジリング", 1, true)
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

	-- Normalize stripped Japanese/English key (removes middle dots "・" and Paragon tags)
	local cleanLookup = string.gsub(lowerRaw, "%s*%(paragon%)%s*", "")
	cleanLookup = string.gsub(cleanLookup, "%s*%(パラゴン%)%s*", "")
	cleanLookup = string.gsub(cleanLookup, "%s*（パラゴン）%s*", "")
	cleanLookup = string.gsub(cleanLookup, "・", "")
	cleanLookup = string.gsub(cleanLookup, "^%s*(.-)%s*$", "%1")

	if TF.AlwaysSummonNames[cleanLookup] then
		isSummon = true
	end

	-- 4. Check CreaturesDB, PetLoreCAHData.SpeciesAliases & Animal lookup (EN + JA)
	if TF.WildAnimalNames[lowerRaw] or TF.WildAnimalNames[cleanLookup] then
		isCreature = true
		isAnimal   = true
	elseif CreaturesDB and CreaturesDB.Birds then
		local strippedA = string.gsub(lowerRaw, "^an?%s+", "")
		if CreaturesDB.Birds[strippedA] then
			isCreature = true
			isAnimal   = true
		end
	end

	local cKey = LookupNormalizedCreaturesDB(lowerRaw, noto)
	local cahDict = (Artemis.PetLoreCAH and Artemis.PetLoreCAH.SpeciesAliases)
		or (Artemis.PetLoreCAHData and Artemis.PetLoreCAHData.SpeciesAliases)
	if not cKey and cahDict then
		local cahKey = cahDict[lowerRaw] or cahDict[cleanLookup]
		if cahKey then
			isCreature = true
			if CreaturesDB and CreaturesDB[cahKey] then
				cKey = cahKey
			end
		end
	end
	if not cKey and CreaturesDB and CreaturesDB.GetName then
		cKey = CreaturesDB.GetName(mobileId)
	end
	if cKey and CreaturesDB and CreaturesDB[cKey] then
		isCreature = true
		local cEntry = CreaturesDB[cKey]
		if cEntry.Animal then
			isAnimal = true
		elseif (noto == 4 or noto == 5 or noto == 1) and cEntry.tamable then
			if string.find(lowerRaw, "^an?%s+") or TF.WildAnimalNames[lowerRaw] or TF.WildAnimalNames[cleanLookup] then
				isAnimal = true
			end
		end
		if cEntry.Summon then
			isSummon = true
		end
		if cEntry.Humanoid then
			isHumanoid = true
		end
	end

	if string.find(lowerRaw, "^a ") or string.find(lowerRaw, "^an ")
		or (string.find(lowerRaw, "^the ") and not IsPcFameOrGuildName(lowerRaw)) then
		isCreature = true
	elseif not isCreature and TF.IsInMonsterDictionary(lowerRaw, cleanLookup) then
		isCreature = true
	end

	local entry = {
		noto         = noto,
		rawNameStr   = rawNameStr,
		hasOpl       = hasOpl,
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
		isParagon    = isParagon,
	}
	if not skipLiveChecks then
		TF.MobileClassCache[mobileId] = entry
	end
	return entry
end

----------------------------------------------------------------
-- 4b. BUG-355: Unified True-Death Detection (OSI 25-Step HP Truncation Aware)
-- UOSA.exe (0x57ac0d) sets MobileStatus.IsDead = (CurrentHealth == 0) unconditionally.
-- Because OSI sends non-party monster HP on a 0..25 floored scale, a living monster below
-- 4% HP reports CurrentHealth=0, MaxHealth=25, IsDead=true while still alive and moving.
-- Monsters / animals / summons never become ghosts (they despawn via IsMobile==false on death);
-- only self, party members, bonded pet ghosts (INVULNERABLE), and PC ghosts remain mobiles when dead.
----------------------------------------------------------------
function TF.IsMobileTrulyDead(mobileId, statusData)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return true
	end
	if IsMobile and not IsMobile(mobileId) then
		return true
	end
	if MobileHealthBar and MobileHealthBar.windowDisabled and MobileHealthBar.windowDisabled[mobileId] == true then
		return true
	end

	local DS = Artemis and Artemis.DataStore
	local st = statusData
		or (DS and DS.GetMobileStatus and DS.GetMobileStatus(mobileId, false))
		or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId])

	local maxHp = (st and tonumber(st.MaxHealth)) or 0
	local curHp = (st and tonumber(st.CurrentHealth)) or 0
	local rawZeroOrDead = (st ~= nil) and (st.IsDead == true or (maxHp > 0 and curHp <= 0))
	if not rawZeroOrDead then
		return false
	end

	-- 1. Self, Own Pet, and Party Members receive exact real HP -> 0 HP is truly dead
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if mobileId == playerId then
		return true
	end
	if TF.IsOwnPet and TF.IsOwnPet(mobileId) then
		return true
	end
	local isParty = (HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobileId))
		or (PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobileId))
		or (IsPartyMember and IsPartyMember(mobileId))
		or false
	if isParty then
		return true
	end

	-- 2. Resolve Name & 1-based Notoriety
	local mobNameW = nil
	local rawNoto  = 0
	if DS and DS.ResolveMobileNameAndNoto then
		mobNameW, rawNoto = DS.ResolveMobileNameAndNoto(mobileId, st)
	else
		local nameData = (DS and DS.GetMobileName and DS.GetMobileName(mobileId, false))
			or (WindowData and WindowData.MobileName and WindowData.MobileName[mobileId])
		mobNameW = (nameData and nameData.MobName) or (st and st.MobName) or nil
		rawNoto  = (nameData and tonumber(nameData.Notoriety)) or 0
	end
	local directNameData = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
	if directNameData then
		if (not mobNameW or mobNameW == L"" or mobNameW == "") and directNameData.MobName and directNameData.MobName ~= L"" and directNameData.MobName ~= "" then
			mobNameW = directNameData.MobName
		end
		if (tonumber(rawNoto) or 0) <= 0 and (tonumber(directNameData.Notoriety) or 0) > 0 then
			rawNoto = tonumber(directNameData.Notoriety)
		end
	end

	local noto = (tonumber(rawNoto) or 0) + 1
	if noto <= 1 and st and st.Notoriety ~= nil then
		local stN = (tonumber(st.Notoriety) or 0) + 1
		if stN > 1 then noto = stN end
	end

	local rawNameStr = (mobNameW and mobNameW ~= L"" and mobNameW ~= "") and S(mobNameW) or ""
	-- BUG-529: Prefer already-cached OPL line 1 full name when MobileName is truncated (e.g. "Klog" -> "Klog The Minister Of Trade")
	local cachedPropData = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobileId])
		or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[mobileId]
			and (ItemProperties.CachedObjectProps[mobileId].data or ItemProperties.CachedObjectProps[mobileId]))
	if cachedPropData and type(cachedPropData.PropertiesList) == "table" and cachedPropData.PropertiesList[1] then
		local oplFull = string.gsub(S(cachedPropData.PropertiesList[1]), "^%s*(.-)%s*$", "%1")
		if oplFull ~= "" and #oplFull > #rawNameStr then
			rawNameStr = oplFull
		end
	end
	if rawNameStr == "" and CreaturesDB and CreaturesDB.GetName then
		local okCName, cName = pcall(CreaturesDB.GetName, mobileId)
		if okCName and type(cName) == "string" and cName ~= "" then
			rawNameStr = cName
		end
	end

	local lowerRaw = string.lower(rawNameStr)
	-- BUG-421: Pass 3rd arg `noto` and classify BEFORE INVULNERABLE (8) check so living Town NPCs/Vendors/Guards are never treated as dead.
	local cls = TF.GetMobileClassification and TF.GetMobileClassification(mobileId, rawNameStr, noto) or nil
	local hasKnownCreatureSignal = cls ~= nil and (
		cls.isSummon or cls.isCreature or cls.isTownNpc
		or cls.isQuestGiver or cls.isGuard or cls.isHumanoid or cls.isAnimal
	)

	local hasGuildTag = (not hasKnownCreatureSignal)
		and (string.find(rawNameStr, "%[[%w%-%.%!]+%]") ~= nil)
		and not string.find(lowerRaw, "%[com%]")
		and not string.find(lowerRaw, "%[tb%]")
		and not string.find(lowerRaw, "%[sl%]")
		and not string.find(lowerRaw, "%[min%]")
		and not string.find(lowerRaw, "%[renowned%]")

	local isDefinitePlayer = (not hasKnownCreatureSignal) and (
		(TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[mobileId] == true)
		or hasGuildTag
	)

	-- BUG-421 / BUG-529: Precise INVULNERABLE (8) handling: living Town NPCs/Vendors/Guards/Invul-prop/non-animal NPCs & unreceived 0/0 placeholders are ALIVE;
	-- only definite PC ghosts, bonded pet ghosts, or non-NPC MaxHealth > 0 with 0 HP are DEAD.
	if noto == 8 then
		local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[mobileId]
		if (cls ~= nil and (cls.isTownNpc or cls.isQuestGiver or cls.isGuard or cls.isInvulProp))
			or (objInfo and (objInfo.sellContainerId ~= nil or (objInfo.shopName ~= nil and objInfo.shopName ~= L"")))
		then
			return false
		end
		if isDefinitePlayer then
			return true
		end
		local hasBondedSignal = (cls ~= nil and (cls.isControlled or cls.isFriend))
			or (lowerRaw ~= "" and (string.find(lowerRaw, "(bonded)", 1, true) ~= nil
				or string.find(lowerRaw, "（親愛化）", 1, true) ~= nil
				or string.find(lowerRaw, "(親愛化)", 1, true) ~= nil))
		if not hasBondedSignal then
			local pTids = cachedPropData and cachedPropData.PropertiesTids
			if type(pTids) == "table" then
				for i = 1, #pTids do
					if tonumber(pTids[i]) == 1049608 then
						hasBondedSignal = true
						break
					end
				end
			end
		end
		if hasBondedSignal then
			return true
		end
		if cls ~= nil and cls.isCreature == true and not cls.isAnimal then
			return false
		end
		if maxHp <= 0 then
			return false
		end
		return true
	end

	if isDefinitePlayer then
		return true
	end

	-- BUG-421: Unreceived Packet 0x11 placeholder (0/0 init where UOSA C++ sets IsDead=true) on non-PC mobile -> ALIVE
	if maxHp <= 0 and curHp <= 0 then
		return false
	end

	-- 3. Non-ghostable Monsters / Animals / Summons / Controlled Pets (non-invul) -> STILL ALIVE (<4% HP)
	if hasKnownCreatureSignal or (cls and (cls.isControlled or cls.isFriend)) then
		return false
	end

	-- CANATTACK (4) never occurs on Player Characters in any facet; always a creature/monster
	if noto == 4 then
		return false
	end

	if rawNameStr ~= "" then
		if string.find(rawNameStr, "[\128-\255]") then
			return false
		end
		local facet = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
		local isPlayerFameTitle = (string.find(lowerRaw, "^lord%s+") ~= nil) or (string.find(lowerRaw, "^lady%s+") ~= nil)
		if facet ~= 0 and noto == 7 then
			return false
		end
		if (noto == 7 or noto == 5 or noto == 6) and (not isPlayerFameTitle) and string.find(lowerRaw, "%s") ~= nil then
			return false
		end
	elseif noto >= 4 and noto <= 7 then
		-- Hostile mobile whose name is still in-flight (already excluded known PCs / party above)
		return false
	end

	-- 4. Remaining cases (PC ghost) -> truly dead
	return true
end

----------------------------------------------------------------
-- 4c. BUG-615: Unified Player Character (PC) Classification Helper
-- Single source of truth shared by TargetFilter.Evaluate & PlayerSpotter.
-- opts = { props = <ItemProperties table>, facet = <number>, skipLiveChecks = <bool> }
-- Returns: isPcAllowed (boolean), reason (string), cls (table|nil)
----------------------------------------------------------------
function TF.IsPlayerCharacter(mobileId, rawNameStr, noto, opts)
	opts = opts or {}
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return false, "invalid_id", nil
	end
	noto = tonumber(noto) or 0

	if type(rawNameStr) == "wstring" then
		rawNameStr = S(rawNameStr)
	elseif type(rawNameStr) ~= "string" then
		rawNameStr = ""
	end
	rawNameStr = string.gsub(rawNameStr, "^%s*(.-)%s*$", "%1")

	-- Own pet / Invulnerable notoriety are never other PCs
	if not opts.skipLiveChecks and TF.IsOwnPet and TF.IsOwnPet(mobileId) then
		return false, "own_pet", nil
	end
	if noto == 8 or (NameColor and NameColor.Notoriety and noto == NameColor.Notoriety.INVULNERABLE) then
		return false, "invul_noto", nil
	end

	-- Resolve OPL (prefer explicit opts.props; otherwise already-populated live/cached OPL, 0 extra packets)
	local propData = opts.props
	if not propData and not opts.skipLiveChecks then
		propData = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobileId])
			or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[mobileId]
				and (ItemProperties.CachedObjectProps[mobileId].data or ItemProperties.CachedObjectProps[mobileId]))
			or nil
	end

	local oplLine1 = ""
	if propData and type(propData.PropertiesList) == "table" and propData.PropertiesList[1] then
		oplLine1 = string.gsub(S(propData.PropertiesList[1]), "^%s*(.-)%s*$", "%1")
	end

	local effectiveName = (oplLine1 ~= "" and oplLine1) or rawNameStr
	local lowerRaw  = string.lower(rawNameStr)
	local lowerOpl1 = string.lower(oplLine1)

	-- 1. Core classification via TF.GetMobileClassification (with explicit OPL props when supplied)
	local clsOpts = nil
	if propData or opts.skipLiveChecks then
		clsOpts = { props = propData, skipLiveChecks = opts.skipLiveChecks }
	end
	local cls = TF.GetMobileClassification(mobileId, effectiveName, noto, clsOpts)
	if cls and (cls.isSummon or cls.isControlled or cls.isFriend
		or cls.isTownNpc or cls.isQuestGiver or cls.isGuard
		or cls.isInvulProp or cls.isCreature or cls.isAnimal
		or cls.isHumanoid or cls.isParagon)
	then
		return false, "classified_non_pc", cls
	end

	-- 2. Non-ASCII character in rawNameStr or oplLine1 -> NPC / localized creature (UO PC names are strictly ASCII)
	if (rawNameStr ~= "" and string.find(rawNameStr, "[\128-\255]") ~= nil)
		or (oplLine1 ~= "" and string.find(oplLine1, "[\128-\255]") ~= nil)
	then
		return false, "non_ascii_name", cls
	end

	-- 3. NPC profession / dungeon title pattern (" the " or ", the ") without PC fame/guild marker
	local function HasNpcTheTitle(nameLow)
		if nameLow == "" or IsPcFameOrGuildName(nameLow) then
			return false
		end
		return (string.find(nameLow, " the ", 1, true) ~= nil)
			or (string.find(nameLow, ", the ", 1, true) ~= nil)
	end
	if HasNpcTheTitle(lowerRaw) or HasNpcTheTitle(lowerOpl1) then
		return false, "npc_the_title", cls
	end

	-- 4. Town NPC suffix check on rawNameStr / oplLine1 (excluding PC fame/guild names)
	if TF.TownNpcSuffixes then
		local function HasTownNpcSuffix(nameLow)
			if nameLow == "" or IsPcFameOrGuildName(nameLow) then
				return false
			end
			for i = 1, #TF.TownNpcSuffixes do
				if string.find(nameLow, TF.TownNpcSuffixes[i], 1, true) ~= nil then
					return true
				end
			end
			return false
		end
		if HasTownNpcSuffix(lowerRaw) or HasTownNpcSuffix(lowerOpl1) then
			return false, "npc_suffix", cls
		end
	end

	-- 5. Non-Felucca (facet ~= 0) Red (7) or CanAttack Grey (4) can never be a Player Character
	local facet = opts.facet
	if facet == nil then
		facet = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
	else
		facet = tonumber(facet) or 0
	end
	if facet ~= 0 and (noto == 7 or noto == 4) then
		return false, "non_felucca_red_or_canattack", cls
	end

	-- 6. Across ALL facets (including Felucca): Hostile (7=Red, 5=Criminal, 4=CanAttack) multi-word name
	-- without PC fame/guild marker (Lord/Lady/[Guild]) is an NPC/Monster
	if noto == 7 or noto == 5 or noto == 4 then
		local function IsHostileMultiWordNpc(nameLow)
			if nameLow == "" or IsPcFameOrGuildName(nameLow) then
				return false
			end
			return string.find(nameLow, "%s") ~= nil
		end
		if IsHostileMultiWordNpc(lowerRaw) or IsHostileMultiWordNpc(lowerOpl1) then
			return false, "hostile_multiword_npc", cls
		end
	end

	return true, "possible_pc", cls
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
		if PetWindow and PetWindow.IsInvulnerablePet and PetWindow.IsInvulnerablePet(mobileId, false) then
			return false
		end
		local statusData = (Artemis.DataStore and Artemis.DataStore.GetMobileStatus and Artemis.DataStore.GetMobileStatus(mobileId, false))
			or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId])
		if TF.IsMobileTrulyDead(mobileId, statusData) then
			return false
		end
		return (notoFlags[20] == 1)
	end

	-- Obtain MobileStatus & resolve MobileName + Notoriety across MobileName, ObjectHandle, KnownMobileMeta, and OPL
	local DS = Artemis and Artemis.DataStore
	local rawStatus = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	local statusData
	if DS and DS.IsMobileStatusPopulated and not DS.IsMobileStatusPopulated(rawStatus) then
		statusData = (DS.GetMobileStatus and DS.GetMobileStatus(mobileId, false)) or rawStatus
	else
		statusData = (DS and DS.GetMobileStatus and DS.GetMobileStatus(mobileId, false)) or rawStatus
	end
	if TF.IsMobileTrulyDead(mobileId, statusData) then
		return false
	end

	local mobNameW = nil
	local rawNoto  = 0
	if DS and DS.ResolveMobileNameAndNoto then
		mobNameW, rawNoto = DS.ResolveMobileNameAndNoto(mobileId, statusData)
	else
		local nameData = (DS and DS.GetMobileName and DS.GetMobileName(mobileId, false))
			or (WindowData and WindowData.MobileName and WindowData.MobileName[mobileId])
		if not nameData and DS and DS.EnsureMobileNamePopulated then
			nameData = DS.EnsureMobileNamePopulated(mobileId)
		end
		mobNameW = (nameData and nameData.MobName) or nil
		if (not mobNameW or mobNameW == L"") and statusData and statusData.MobName and statusData.MobName ~= L"" then
			mobNameW = statusData.MobName
		end
		rawNoto = (nameData and tonumber(nameData.Notoriety)) or 0
	end
	-- Direct MobileName fallback if MobileStatus is still in the 0x0057ACAE empty placeholder state
	local directNameData = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
	if directNameData then
		if (not mobNameW or mobNameW == L"" or mobNameW == "") and directNameData.MobName and directNameData.MobName ~= L"" and directNameData.MobName ~= "" then
			mobNameW = directNameData.MobName
		end
		if (tonumber(rawNoto) or 0) <= 0 and (tonumber(directNameData.Notoriety) or 0) > 0 then
			rawNoto = tonumber(directNameData.Notoriety)
		end
	end

	local rawNameStr = (mobNameW and mobNameW ~= L"" and mobNameW ~= "") and S(mobNameW) or ""
	if rawNameStr == "" and ItemProperties and ItemProperties.GetObjectProperties then
		local okProp, propName = pcall(ItemProperties.GetObjectProperties, mobileId, 1, "TargetFilter")
		if okProp and propName then
			if type(propName) == "table" then
				propName = propName[1]
			end
			if propName and propName ~= "" and propName ~= L"" and type(propName) ~= "table" then
				rawNameStr = S(propName)
			end
		end
	end
	if rawNameStr == "" and CreaturesDB and CreaturesDB.GetName then
		local okCName, cName = pcall(CreaturesDB.GetName, mobileId)
		if okCName and type(cName) == "string" and cName ~= "" then
			rawNameStr = cName
		end
	end

	local noto = (tonumber(rawNoto) or 0) + 1
	if noto <= 1 and statusData and statusData.Notoriety ~= nil then
		local stN = (tonumber(statusData.Notoriety) or 0) + 1
		if stN > 1 then noto = stN end
	end

	if rawNameStr == "" then
		-- Fallback when on-screen mobile's Notoriety (4=Grey Animal/Monster, 5=Criminal, 6=Orange, 7=Red Monster)
		-- is already confirmed via MobileStatus/Overhead HP bar while its name string is still in flight:
		if noto >= 4 and noto <= 7 then
			local isKnownPC = (HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobileId))
				or (IsPartyMember and IsPartyMember(mobileId))
				or (TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[mobileId] == true)
			if not isKnownPC then
				if noto == 7 then
					return (notoFlags[7] == 1)
				elseif noto == 6 then
					return (notoFlags[6] == 1)
				elseif noto == 4 or noto == 5 then
					return (notoFlags[4] == 1 or notoFlags[5] == 1 or notoFlags[10] == 1)
				end
			end
		end
		return false
	end

	local lowerRaw = string.lower(rawNameStr)
	if string.find(lowerRaw, "a mannequin", 1, true) or string.find(lowerRaw, "the parrot", 1, true)
		or string.find(rawNameStr, "マネキン", 1, true) then
		return false
	end

	local isInvulNoto = (noto == 8) or (NameColor and NameColor.Notoriety and noto == NameColor.Notoriety.INVULNERABLE)
	local cls = TF.GetMobileClassification(mobileId, rawNameStr, noto)

	if isInvulNoto or cls.isInvulProp then
		if not allowInvul then
			return false
		end
		return (notoFlags[8] == 1)
	end
	local isHostileNoto = (noto == 4 or noto == 5 or noto == 6 or noto == 7)
	if not allowTownNpc and (not isHostileNoto) and (cls.isQuestGiver or cls.isGuard or cls.isTownNpc) then
		return false
	end

	-- Exclusion Flags (Flags 21, 22, 23)
	local isOtherPet = (cls.isControlled or cls.isFriend) and not isOwnPet
	if isOtherPet and not cls.isSummon then
		if notoFlags[21] == 1 then
			return false
		end
	end

	-- Definite Creature / Animal / Summon / NPC signals take priority.
	-- IMPORTANT: Never use WindowData.MobileStatus[id].Race >= 1 as a Player Character signal!
	-- In UOSA.exe (0x0057AE60), MobileStatus initializes Race = 1 for ALL mobiles (including wild animals and monsters).
	local hasKnownCreatureSignal = cls.isSummon or cls.isCreature or cls.isTownNpc
		or cls.isQuestGiver or cls.isGuard or cls.isHumanoid or cls.isAnimal

	local isParty = (not hasKnownCreatureSignal) and (
		(HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobileId))
		or (PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobileId))
		or (IsPartyMember and IsPartyMember(mobileId))
		or false
	)
	if isParty and notoFlags[22] == 1 then
		return false
	end

	if noto == 3 and notoFlags[23] == 1 then
		return false
	end

	local hasGuildTag = (not hasKnownCreatureSignal)
		and (string.find(rawNameStr, "%[[%w%-%.%!]+%]") ~= nil)
		and not string.find(lowerRaw, "%[com%]")
		and not string.find(lowerRaw, "%[tb%]")
		and not string.find(lowerRaw, "%[sl%]")
		and not string.find(lowerRaw, "%[min%]")
		and not string.find(lowerRaw, "%[renowned%]")

	local isDefinitePlayer = (not hasKnownCreatureSignal) and (
		isParty
		or (TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[mobileId] == true)
		or hasGuildTag
	)

	local isSummon   = (not isDefinitePlayer) and cls.isSummon
	local isCreature = (not isDefinitePlayer) and hasKnownCreatureSignal

	if not isSummon and not isCreature and not isDefinitePlayer then
		if isOtherPet then
			isCreature = true
		elseif string.find(rawNameStr, "[\128-\255]") then
			-- In Ultima Online, Player Character names are strictly ASCII Latin characters across all shards.
			isCreature = true
		else
			local facet = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
			-- In non-Felucca facets (Trammel/Ilshenar/Malas/Tokuno/TerMur), Player Characters can never be
			-- Red Murderers (7) or Attackable Non-Criminal Greys (4).
			-- Across ALL facets (including Felucca; BUG-299), a Red (7), CanAttack Grey (4), or Criminal Grey (5)
			-- mobile with a multi-word name and no definite PC signal (and no Lord/Lady fame title) is a Monster/Creature.
			local isPlayerFameTitle = (string.find(lowerRaw, "^lord%s+") ~= nil) or (string.find(lowerRaw, "^lady%s+") ~= nil)
			if facet ~= 0 and (noto == 7 or noto == 4) then
				isCreature = true
			elseif (noto == 7 or noto == 4 or noto == 5) and (not isPlayerFameTitle) and string.find(lowerRaw, "%s") ~= nil then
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
		if cls.isAnimal and (noto == 4 or noto == 5 or noto == 1) then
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
		elseif noto == 1 then
			-- Frame-0 async fallback: C++ 0x0057ACAE wrote Notoriety = 0 while 0x00635C50 name packet is in flight,
			-- and Town NPCs / Guards / Quest Givers / Invulnerable / Own Pets / Excluded Tame Pets are already filtered out above.
			return (notoFlags[7] == 1 or notoFlags[4] == 1 or notoFlags[5] == 1 or notoFlags[6] == 1)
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

----------------------------------------------------------------
-- 4b. Human-Readable Diagnostic Explanation for TargetFilter.Evaluate
----------------------------------------------------------------
function TF.ExplainEvaluation(mobileId, notoString, maxDistance, allowTownNpc, allowInvul)
	mobileId = tonumber(mobileId) or 0
	local info = {
		id         = mobileId,
		name       = "",
		noto       = 1,
		dist       = -1,
		statusPop  = false,
		category   = "Unknown",
		flagIdx    = 0,
		allowed    = false,
		reason     = "",
	}
	if mobileId <= 0 then
		info.reason = "無効なID (mobileId <= 0)"
		return false, info.reason, info
	end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId > 0 and mobileId == playerId then
		info.category = "Self"
		info.reason   = "自分自身 (PlayerId一致)"
		return false, info.reason, info
	end
	if IsMobile and not IsMobile(mobileId) then
		info.reason = "画面外または非Mobile (IsMobile=false)"
		return false, info.reason, info
	end

	local limitDist = tonumber(maxDistance) or TF.DEFAULT_SCREEN_RANGE
	if GetDistanceFromPlayer then
		local dist = GetDistanceFromPlayer(mobileId)
		info.dist = tonumber(dist) or -1
		if dist and (dist < 0 or dist > limitDist) then
			info.reason = string.format("距離外 (dist=%d > 上限%d)", tonumber(dist) or -1, limitDist)
			return false, info.reason, info
		end
	end

	if MobileHealthBar and MobileHealthBar.windowDisabled and MobileHealthBar.windowDisabled[mobileId] == true then
		info.reason = "HPバー無効化対象 (windowDisabled)"
		return false, info.reason, info
	end

	local notoFlags = TF.GetParsedNoto(notoString)
	local isOwnPet  = TF.IsOwnPet(mobileId)
	local DS        = Artemis and Artemis.DataStore
	local rawStatus = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	info.statusPop  = (DS and DS.IsMobileStatusPopulated and DS.IsMobileStatusPopulated(rawStatus))
		or (rawStatus ~= nil and ((tonumber(rawStatus.MaxHealth) or 0) > 0 or (tonumber(rawStatus.Notoriety) or 0) > 0))
	local statusData = (DS and DS.GetMobileStatus and DS.GetMobileStatus(mobileId, false)) or rawStatus

	local mobNameW, rawNoto = nil, 0
	if DS and DS.ResolveMobileNameAndNoto then
		mobNameW, rawNoto = DS.ResolveMobileNameAndNoto(mobileId, statusData)
	else
		local nameData = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
		mobNameW = (nameData and nameData.MobName) or (statusData and statusData.MobName) or nil
		rawNoto  = (nameData and tonumber(nameData.Notoriety)) or (statusData and tonumber(statusData.Notoriety)) or 0
	end
	local directNameData = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
	if directNameData then
		if (not mobNameW or mobNameW == L"" or mobNameW == "") and directNameData.MobName and directNameData.MobName ~= L"" and directNameData.MobName ~= "" then
			mobNameW = directNameData.MobName
		end
		if (tonumber(rawNoto) or 0) <= 0 and (tonumber(directNameData.Notoriety) or 0) > 0 then
			rawNoto = tonumber(directNameData.Notoriety)
		end
	end
	local rawNameStr = (mobNameW and mobNameW ~= L"" and mobNameW ~= "") and S(mobNameW) or ""
	if rawNameStr == "" and ItemProperties and ItemProperties.GetObjectProperties then
		local okProp, propName = pcall(ItemProperties.GetObjectProperties, mobileId, 1, "TargetFilterDiag")
		if okProp and propName then
			if type(propName) == "table" then propName = propName[1] end
			if propName and propName ~= "" and propName ~= L"" and type(propName) ~= "table" then
				rawNameStr = S(propName)
			end
		end
	end
	info.name = rawNameStr
	local noto = (tonumber(rawNoto) or 0) + 1
	if noto <= 1 and statusData and statusData.Notoriety ~= nil then
		local stN = (tonumber(statusData.Notoriety) or 0) + 1
		if stN > 1 then noto = stN end
	end
	info.noto = noto

	if isOwnPet then
		info.category = "OwnPet(自ペット)"
		info.flagIdx  = 20
		if TF.IsMobileTrulyDead(mobileId, statusData) then
			info.reason = "死亡状態 (TrulyDead=true)"
			return false, info.reason, info
		end
		info.allowed = (notoFlags[20] == 1)
		info.reason  = info.allowed and "OK: 自ペット許可 (Flag20=ON)" or "除外: 自ペット除外 (Flag20=OFF)"
		return info.allowed, info.reason, info
	end

	if TF.IsMobileTrulyDead(mobileId, statusData) then
		info.reason = "死亡状態 (TrulyDead=true)"
		return false, info.reason, info
	end

	if rawNameStr == "" then
		info.category = "NoName(名前未着)"
		if noto >= 4 and noto <= 7 then
			local isKnownPC = (HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobileId))
				or (IsPartyMember and IsPartyMember(mobileId))
				or (TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[mobileId] == true)
			if not isKnownPC then
				if noto == 7 then
					info.flagIdx = 7
					info.allowed = (notoFlags[7] == 1)
				elseif noto == 6 then
					info.flagIdx = 6
					info.allowed = (notoFlags[6] == 1)
				else
					info.flagIdx = 4
					info.allowed = (notoFlags[4] == 1 or notoFlags[5] == 1 or notoFlags[10] == 1)
				end
				info.reason = string.format("%s: 名前未着フォールバック (Noto=%d, Flag%d)", info.allowed and "OK" or "除外", noto, info.flagIdx)
				return info.allowed, info.reason, info
			end
		end
		info.reason = string.format("除外: 名前未取得かつNoto未確定 (Noto=%d)", noto)
		return false, info.reason, info
	end

	local lowerRaw = string.lower(rawNameStr)
	if string.find(lowerRaw, "a mannequin", 1, true) or string.find(lowerRaw, "the parrot", 1, true)
		or string.find(rawNameStr, "マネキン", 1, true) then
		info.category = "Object(置物)"
		info.reason   = "除外: マネキン/ペット鳥置物"
		return false, info.reason, info
	end

	local isInvulNoto = (noto == 8) or (NameColor and NameColor.Notoriety and noto == NameColor.Notoriety.INVULNERABLE)
	local cls = TF.GetMobileClassification(mobileId, rawNameStr, noto)

	if isInvulNoto or cls.isInvulProp then
		info.category = "Invul(黄色無敵NPC)"
		info.flagIdx  = 8
		if not allowInvul then
			info.reason = "除外: 無敵NPC保護 (allowInvul=false)"
			return false, info.reason, info
		end
		info.allowed = (notoFlags[8] == 1)
		info.reason  = info.allowed and "OK: 黄色無敵NPC (Flag8=ON)" or "除外: 黄色無敵NPC (Flag8=OFF)"
		return info.allowed, info.reason, info
	end

	local isHostileNoto = (noto == 4 or noto == 5 or noto == 6 or noto == 7)
	if not allowTownNpc and (not isHostileNoto) and (cls.isQuestGiver or cls.isGuard or cls.isTownNpc) then
		info.category = "TownNPC(町NPC/ガード)"
		info.reason   = "除外: 町NPC/ガード/クエストNPC保護"
		return false, info.reason, info
	end

	local isOtherPet = (cls.isControlled or cls.isFriend) and not isOwnPet
	if isOtherPet and not cls.isSummon and notoFlags[21] == 1 then
		info.category = "OtherPet(他人ペット)"
		info.flagIdx  = 21
		info.reason   = "除外: テイム済みペット除外 (Flag21=ON)"
		return false, info.reason, info
	end

	local hasKnownCreatureSignal = cls.isSummon or cls.isCreature or cls.isTownNpc
		or cls.isQuestGiver or cls.isGuard or cls.isHumanoid or cls.isAnimal

	local isParty = (not hasKnownCreatureSignal) and (
		(HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobileId))
		or (PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobileId))
		or (IsPartyMember and IsPartyMember(mobileId))
		or false
	)
	if isParty and notoFlags[22] == 1 then
		info.category = "Party(パーティ)"
		info.flagIdx  = 22
		info.reason   = "除外: パーティメンバー除外 (Flag22=ON)"
		return false, info.reason, info
	end

	if noto == 3 and notoFlags[23] == 1 then
		info.category = "GuildAlly(緑ギルド)"
		info.flagIdx  = 23
		info.reason   = "除外: ギルド/同盟除外 (Flag23=ON)"
		return false, info.reason, info
	end

	local hasGuildTag = (not hasKnownCreatureSignal)
		and (string.find(rawNameStr, "%[[%w%-%.%!]+%]") ~= nil)
		and not string.find(lowerRaw, "%[com%]")
		and not string.find(lowerRaw, "%[tb%]")
		and not string.find(lowerRaw, "%[sl%]")
		and not string.find(lowerRaw, "%[min%]")
		and not string.find(lowerRaw, "%[renowned%]")
	local isDefinitePlayer = (not hasKnownCreatureSignal) and (
		isParty
		or (TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[mobileId] == true)
		or hasGuildTag
	)
	local isSummon   = (not isDefinitePlayer) and cls.isSummon
	local isCreature = (not isDefinitePlayer) and hasKnownCreatureSignal

	if not isSummon and not isCreature and not isDefinitePlayer then
		if isOtherPet or string.find(rawNameStr, "[\128-\255]") then
			isCreature = true
		else
			local facet = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
			local isPlayerFameTitle = (string.find(lowerRaw, "^lord%s+") ~= nil) or (string.find(lowerRaw, "^lady%s+") ~= nil)
			if facet ~= 0 and (noto == 7 or noto == 4) then
				isCreature = true
			elseif (noto == 7 or noto == 4 or noto == 5) and (not isPlayerFameTitle) and string.find(lowerRaw, "%s") ~= nil then
				isCreature = true
			end
		end
	end

	if isSummon then
		info.category = "Summon(召喚生物)"
		if noto == 2 or noto == 3 then
			info.flagIdx = 15
			info.allowed = (notoFlags[15] == 1)
			info.reason  = string.format("%s: 味方召喚 (Noto=%d, Flag15=%d)", info.allowed and "OK" or "除外", noto, notoFlags[15] or 0)
		else
			info.flagIdx = 11
			info.allowed = (notoFlags[11] == 1 or notoFlags[12] == 1 or notoFlags[13] == 1 or notoFlags[14] == 1)
			info.reason  = string.format("%s: 敵対/中立召喚 (Noto=%d, Flag11=%d)", info.allowed and "OK" or "除外", noto, notoFlags[11] or 0)
		end
		return info.allowed, info.reason, info
	end

	if isCreature then
		if cls.isAnimal and (noto == 4 or noto == 5 or noto == 1) then
			info.category = "Animal(野生動物)"
			info.flagIdx  = 10
			info.allowed  = (notoFlags[10] == 1 or notoFlags[4] == 1 or notoFlags[5] == 1)
			info.reason   = string.format("%s: 野生動物 (Noto=%d, Flag10=%d/Flag4=%d)", info.allowed and "OK" or "除外", noto, notoFlags[10] or 0, notoFlags[4] or 0)
			return info.allowed, info.reason, info
		end
		info.category = cls.isAnimal and "Animal(動物)" or "Monster/NPC(モンス/NPC)"
		if noto == 7 then
			info.flagIdx = 7
			info.allowed = (notoFlags[7] == 1)
		elseif noto == 6 or cls.isOrangeProp then
			info.flagIdx = 6
			info.allowed = (notoFlags[6] == 1)
		elseif noto == 4 or noto == 5 then
			info.flagIdx = 4
			info.allowed = (notoFlags[4] == 1 or notoFlags[5] == 1)
		elseif noto == 2 then
			info.flagIdx = 16
			info.allowed = (notoFlags[16] == 1)
		elseif noto == 3 then
			info.flagIdx = 3
			info.allowed = (notoFlags[3] == 1)
		elseif noto == 1 then
			info.flagIdx = 7
			info.allowed = (notoFlags[7] == 1 or notoFlags[4] == 1 or notoFlags[5] == 1 or notoFlags[6] == 1)
		end
		info.reason = string.format("%s: %s (Noto=%d, Flag%d)", info.allowed and "OK" or "除外", info.category, noto, info.flagIdx)
		return info.allowed, info.reason, info
	end

	info.category = "Player(PC)"
	if noto == 7 then
		info.flagIdx = 19
		info.allowed = (notoFlags[19] == 1)
	elseif noto == 6 or cls.isOrangeProp then
		info.flagIdx = 18
		info.allowed = (notoFlags[18] == 1)
	elseif noto == 4 or noto == 5 then
		info.flagIdx = 17
		info.allowed = (notoFlags[17] == 1)
	elseif noto == 2 then
		info.flagIdx = 2
		info.allowed = (notoFlags[2] == 1)
	elseif noto == 3 then
		info.flagIdx = 3
		info.allowed = (notoFlags[3] == 1)
	end
	info.reason = string.format("%s: プレイヤーPC (Noto=%d, Flag%d)", info.allowed and "OK" or "除外", noto, info.flagIdx)
	return info.allowed, info.reason, info
end

-- Returns true if mobileId is a live in-range non-player mobile whose C++ MobileStatus (Packet 0x34 -> 0x11)
-- or OPL (Packet 0xD6 -> 0xDC) is still awaiting its async server response.
function TF.IsMobilePendingAsyncData(mobileId, maxDistance)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if mobileId == playerId then return false end
	if IsMobile and not IsMobile(mobileId) then return false end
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
	local st = (Artemis.DataStore and Artemis.DataStore.GetMobileStatus and Artemis.DataStore.GetMobileStatus(mobileId, false))
		or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId])
	if TF.IsMobileTrulyDead(mobileId, st) then
		return false
	end
	if Artemis.DataStore and Artemis.DataStore.ResolveMobileNameAndNoto then
		local mobNameW, rawNoto, isAsyncPending = Artemis.DataStore.ResolveMobileNameAndNoto(mobileId, st)
		local missingName = (not mobNameW or mobNameW == L"" or mobNameW == "")
		local missingNoto = ((tonumber(rawNoto) or 0) <= 0)
		if missingName and ItemProperties and ItemProperties.GetObjectProperties then
			local okProp, propName = pcall(ItemProperties.GetObjectProperties, mobileId, 1, "TargetFilter")
			if okProp and propName then
				if type(propName) == "table" then propName = propName[1] end
				if propName and propName ~= "" and propName ~= L"" and type(propName) ~= "table" then
					missingName = false
				end
			end
		end
		if isAsyncPending or (st == nil and (missingName or missingNoto)) then
			return true
		end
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
	-- BUG-470: Flag 24 is exclusive to 5202 (NearTarget); force 0 on all other dialogs to avoid stray bits
	if TF.CurrentShowParagonAvoid ~= true then
		chars[24] = "0"
	end
	return table.concat(chars)
end

function TF.DetectMatchingPresetId(notoStr)
	if type(notoStr) ~= "string" or string.len(notoStr) < 23 then
		return nil
	end
	local head23 = string.sub(notoStr, 1, 23)
	for i = 1, #TF.Presets do
		if string.sub(TF.Presets[i].noto, 1, 23) == head23 then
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
	local flags  = TF.GetParsedNoto(notoStr)
	local suffix = (flags[24] == 1) and " + パラゴン後回し" or ""
	local head23 = string.sub(notoStr, 1, 23)
	for i = 1, #TF.Presets do
		if string.sub(TF.Presets[i].noto, 1, 23) == head23 then
			return TF.Presets[i].label .. suffix
		end
	end
	if head23 == string.sub(TF.DEFAULT_DOCK_ALL_NOTO, 1, 23) or head23 == "01111110011100111110110" then
		return "全部 (自ペット除く)" .. suffix
	end
	local parts = {}
	if flags[7] == 1 or flags[4] == 1 or flags[6] == 1 then
		parts[#parts + 1] = "敵対NPC"
	end
	if flags[16] == 1 then
		parts[#parts + 1] = "青NPC"
	end
	if flags[10] == 1 then
		parts[#parts + 1] = "中立動物"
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
	if flags[15] == 1 then
		parts[#parts + 1] = "味方召喚"
	end
	if flags[20] == 1 then
		parts[#parts + 1] = "自ペット"
	end
	if #parts == 0 then
		return "カスタム設定" .. suffix
	end
	return "カスタム (" .. table.concat(parts, "・") .. ")" .. suffix
end

TF.DescribeNoto = TF.GetNotoSummaryLabel

----------------------------------------------------------------
-- 7. Unified Filter Settings Window (SmartTargetWindow)
----------------------------------------------------------------
local function GetAdaptiveRowColors(T, isOn, isExclusion, isSoftAvoid)
	local isLight = (T and (T.isLight or T.IsLightTheme)) == true
	local rowBg, rowBorder, textCol, stateCol, checkBg, checkBorder
	if isOn then
		rowBg       = isLight and (T.RowOddBG or { r = 246, g = 237, b = 216 }) or (T.RowOddBG or { r = 26, g = 37, b = 54 })
		rowBorder   = T.CardBorder or (isLight and { r = 166, g = 126, b = 68 } or { r = 56, g = 78, b = 108 })
		textCol     = isLight and (T.TextPrimary or { r = 38, g = 18, b = 4 }) or { r = 242, g = 246, b = 252 }
		if isExclusion then
			stateCol    = isLight and { r = 205, g = 68, b = 42 } or { r = 255, g = 148, b = 102 }
			checkBg     = isLight and { r = 196, g = 68, b = 42 } or { r = 164, g = 68, b = 42 }
			checkBorder = isLight and { r = 164, g = 52, b = 28 } or { r = 248, g = 132, b = 96 }
		elseif isSoftAvoid then
			stateCol    = isLight and { r = 166, g = 104, b = 12 } or { r = 246, g = 204, b = 92 }
			checkBg     = isLight and { r = 188, g = 126, b = 22 } or { r = 164, g = 118, b = 24 }
			checkBorder = isLight and { r = 148, g = 92, b = 12 } or { r = 242, g = 196, b = 72 }
		else
			stateCol    = isLight and { r = 28, g = 128, b = 48 } or { r = 86, g = 232, b = 136 }
			checkBg     = T.BtnPrimaryBG or (isLight and { r = 222, g = 174, b = 76 } or { r = 24, g = 102, b = 156 })
			checkBorder = T.BtnPrimaryBorder or (isLight and { r = 148, g = 88, b = 14 } or { r = 64, g = 192, b = 250 })
		end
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
	local initBg, initBd = GetAdaptiveRowColors(T, true, def.isExclusion, def.isSoftAvoid)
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
		tooltip    = def.tooltip,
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

	local isWideState = def.isExclusion or def.isSoftAvoid
	local lblX       = def.isExclusion and 41 or 42
	local lblW       = def.isSoftAvoid and (w - 106) or (def.isExclusion and (w - 92) or (w - 76))
	local lblScale   = def.isExclusion and 0.70 or 0.72
	local stateX     = def.isSoftAvoid and (w - 60) or (def.isExclusion and (w - 50) or (w - 34))
	local stateW     = def.isSoftAvoid and 54 or (def.isExclusion and 45 or 28)
	local stateScale = isWideState and 0.68 or 0.70

	local lblName = UI.CreateLabel(rowName, rowName .. "Title", {
		text      = def.label,
		x         = lblX,
		y         = math.floor((h - 16) / 2) + 1,
		width     = lblW,
		height    = 18,
		align     = "left",
		wordWrap  = false,
		fontScale = lblScale,
	})
	if WindowSetHandleInput then WindowSetHandleInput(lblName, false) end

	local initStateText = def.isExclusion and "除外中" or (def.isSoftAvoid and "後回し" or "ON")
	local stateLbl = UI.CreateLabel(rowName, rowName .. "State", {
		text      = initStateText,
		x         = stateX,
		y         = math.floor((h - 16) / 2) + 1,
		width     = stateW,
		height    = 18,
		align     = "right",
		wordWrap  = false,
		fontScale = stateScale,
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

	local rowBg, rowBorder, textCol, stateCol, checkBg, checkBorder = GetAdaptiveRowColors(T, isOn, def.isExclusion, def.isSoftAvoid)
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
		local markCol
		if def.isExclusion or def.isSoftAvoid then
			markCol = { r = 255, g = 255, b = 255 }
		else
			markCol = (isLight and (T.TextPrimary or { r = 38, g = 18, b = 4 })) or { r = 255, g = 255, b = 255 }
		end
		LabelSetTextColor(ctrl.cbMark, markCol.r, markCol.g, markCol.b)
	end

	UI.ApplyStyle(ctrl.swFill, { r = def.swatch.r, g = def.swatch.g, b = def.swatch.b, a = isOn and 1.0 or 0.45 })
	LabelSetTextColor(ctrl.lblName, textCol.r, textCol.g, textCol.b)
	local onText = def.isExclusion and "除外中" or (def.isSoftAvoid and "後回し" or "ON")
	local stateText = isOn and onText or "OFF"
	UI.SetLabelText(ctrl.stateLbl, stateText)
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
	-- BUG-470: Preserve Flag 24 (Paragon tie-break defer) when switching presets on 5202 dialog
	local keepParagonAvoid = (TF.CurrentShowParagonAvoid == true) and (TF.CurrentSelected[24] == 1)
	TF.LoadNotoStringIntoSelection(presetNoto)
	TF.CurrentSelected[24] = keepParagonAvoid and 1 or 0
	TF.RefreshAllFilterRows()
end

function TF.SetAllCheckboxes(val)
	for i = 1, #TF.FilterDefs do
		local def = TF.FilterDefs[i]
		if def.isSoftAvoid then
			-- BUG-470: All ON preserves Flag 24; All OFF clears it
			if val == 0 then
				TF.CurrentSelected[def.flag] = 0
			end
		elseif val == 1 then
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

function TF.SetExtraCardMode(showCount, showParagonAvoid)
	local win = TF.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	TF.CurrentShowCount = (showCount == true)
	TF.CurrentShowParagonAvoid = (not TF.CurrentShowCount) and (showParagonAvoid == true)
	local showExtra = TF.CurrentShowCount or TF.CurrentShowParagonAvoid
	local UI = Artemis.UI
	local targetH = showExtra and TF.WIN_H_FULL or TF.WIN_H_COMPACT
	local footerY = showExtra and 547 or 477

	WindowSetDimensions(win, TF.WIN_W, targetH)

	for _, child in ipairs({ "DistCard", "DistHeader", "DistValueLabel", "DistResetBtn", "DistSlider" }) do
		if DoesWindowNameExist(win .. child) then
			WindowSetShowing(win .. child, TF.CurrentShowCount)
		end
	end

	for _, child in ipairs({ "NearOptCard", "NearOptHeader" }) do
		if DoesWindowNameExist(win .. child) then
			WindowSetShowing(win .. child, TF.CurrentShowParagonAvoid)
		end
	end
	local row18 = TF.RowControls and TF.RowControls[18]
	if row18 and row18.rowName and DoesWindowNameExist(row18.rowName) then
		WindowSetShowing(row18.rowName, TF.CurrentShowParagonAvoid)
	end

	if DoesWindowNameExist(win .. "FooterHint") then
		UI.Anchor(win .. "FooterHint", "topleft", win, "topleft", 14, footerY + 7)
	end
	if DoesWindowNameExist(win .. "DiagBtn") then
		UI.Anchor(win .. "DiagBtn", "topleft", win, "topleft", TF.WIN_W - 368, footerY)
	end
	if DoesWindowNameExist(win .. "SaveBtn") then
		UI.Anchor(win .. "SaveBtn", "topleft", win, "topleft", TF.WIN_W - 232, footerY)
	end
	if DoesWindowNameExist(win .. "CancelBtn") then
		UI.Anchor(win .. "CancelBtn", "topleft", win, "topleft", TF.WIN_W - 98, footerY)
	end
end

function TF.SetCountCardVisible(showCount)
	TF.SetExtraCardMode(showCount, false)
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

	-- 4. Category 3 (Left: Summons & Own Pets) & Category 4 (Right: Exclusions) (Y = 331, H = 136)
	local cat3W = TF.WIN_W - 24
	local isLightInit = (T.isLight or T.IsLightTheme) == true
	local exclHdrCol = isLightInit and { r = 205, g = 68, b = 42 } or { r = 255, g = 148, b = 102 }
	UI.CreateCard(win, win .. "Cat3Card", { x = 12, y = 331, width = cat3W, height = 136 })
	UI.CreateLabel(win, win .. "Cat3Header", {
		text      = "■ 3. 召喚・自ペット（ONで狙う）",
		x         = 22,
		y         = 337,
		width     = colW - 14,
		height    = 18,
		wordWrap  = false,
		color     = T.TextAccent or { r = 56, g = 189, b = 248 },
		fontScale = 0.72,
	})
	UI.CreateDivider(win, win .. "Cat3Div", { x = 20, y = 357, width = colW - 16 })

	UI.CreateLabel(win, win .. "Cat3ExclHeader", {
		text      = "■ 4. 誤爆防止・除外（ONで狙わない）",
		x         = 314,
		y         = 337,
		width     = colW - 14,
		height    = 18,
		wordWrap  = false,
		color     = exclHdrCol,
		fontScale = 0.72,
	})
	UI.CreateDivider(win, win .. "Cat3ExclDiv", { x = 312, y = 357, width = colW - 16 })

	for i = 1, 3 do
		local defL = TF.FilterDefs[11 + i]
		CreatePooledFilterRow(win, defL.idx, defL, 20, 363 + (i - 1) * rowGap, colW - 16, rowH)

		local defR = TF.FilterDefs[14 + i]
		CreatePooledFilterRow(win, defR.idx, defR, 312, 363 + (i - 1) * rowGap, colW - 16, rowH)
	end

	-- 5. Target Quantity Card (Shown ONLY for Shortcut Action #7: AttackAll) (Y = 473, H = 64)
	UI.CreateCard(win, win .. "DistCard", { x = 12, y = 473, width = cat3W, height = 64 })
	UI.CreateLabel(win, win .. "DistHeader", {
		text      = "■ 5. 攻撃するターゲット数量指定 (近い順: 1〜40体)",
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

	-- 5b. Same-Distance Target Priority Card (Shown ONLY for Action 5202: NearTarget) (Y = 473, H = 64)
	UI.CreateCard(win, win .. "NearOptCard", { x = 12, y = 473, width = cat3W, height = 64 })
	UI.CreateLabel(win, win .. "NearOptHeader", {
		text      = "■ 5. 同距離時のターゲット優先度",
		x         = 22,
		y         = 479,
		width     = cat3W - 20,
		height    = 18,
		wordWrap  = false,
		color     = T.TextAccent or { r = 56, g = 189, b = 248 },
		fontScale = 0.74,
	})
	local def18 = TF.FilterDefs[18]
	if def18 then
		CreatePooledFilterRow(win, def18.idx, def18, 20, 502, cat3W - 16, rowH)
	end

	-- 6. Footer Bar (BUG-475: width 212 keeps 6px clearance before DiagBtn at x=232)
	local footerHintText = "※ [保存して適用] で即反映"
	if UI.FitTextToWidth then
		footerHintText = UI.FitTextToWidth(footerHintText, nil, 0.65, 210, "..")
	end
	UI.CreateLabel(win, win .. "FooterHint", {
		text      = footerHintText,
		x         = 14,
		y         = 554,
		width     = 212,
		height    = 18,
		wordWrap  = false,
		color     = T.TextSecondary or { r = 156, g = 172, b = 194 },
		fontScale = 0.65,
	})

	UI.CreateButton(win, win .. "DiagBtn", {
		text      = "画面内テスト診断",
		x         = TF.WIN_W - 368,
		y         = 547,
		width     = 128,
		height    = 30,
		style     = "ghost",
		fontScale = 0.70,
		tooltip   = "現在チェック中のフィルター条件で、画面内の全モブのターゲット合否・分類・理由をシステムチャットへ一覧出力します",
		onClick   = function()
			if SmartTarget and SmartTarget.Diagnose then
				SmartTarget.Diagnose(TF.BuildNotoStringFromSelection())
			end
		end,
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
	local isLight = (T.isLight or T.IsLightTheme) == true
	local ac = T.TextAccent    or { r = 56,  g = 189, b = 248 }
	local sc = T.TextSecondary or { r = 156, g = 172, b = 194 }
	local pr = T.TextPrimary   or { r = 240, g = 246, b = 252 }
	local ex = isLight and { r = 205, g = 68, b = 42 } or { r = 255, g = 148, b = 102 }

	for _, hdr in ipairs({ "SlotInfoLabel", "Cat1Header", "Cat2Header", "Cat3Header", "DistHeader", "NearOptHeader" }) do
		if DoesWindowNameExist(win .. hdr) then
			LabelSetTextColor(win .. hdr, ac.r, ac.g, ac.b)
		end
	end
	if DoesWindowNameExist(win .. "Cat3ExclHeader") then
		LabelSetTextColor(win .. "Cat3ExclHeader", ex.r, ex.g, ex.b)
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

	local notoStr          = opts.notoString or TF.GetSavedDefaultNoto()
	local showCount        = (opts.showCount == true)
	local showParagonAvoid = (not showCount) and (opts.showParagonAvoid == true)
	local count            = tonumber(opts.count) or TF.GetSavedDefaultCount()

	TF.CurrentOnSave = opts.onSave
	TF.LoadNotoStringIntoSelection(notoStr)
	TF.SetAttackCountUI(count)
	TF.SetExtraCardMode(showCount, showParagonAvoid)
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
			and "※ 条件と攻撃上限数を保存します"
			or  "※ [保存して適用] で即反映"
		local hintTxt = opts.footerHint or defHint
		if Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish() and Artemis.Locale.Translate then
			hintTxt = Artemis.Locale.Translate(hintTxt)
		end
		if Artemis.UI and Artemis.UI.FitTextToWidth then
			hintTxt = Artemis.UI.FitTextToWidth(hintTxt, nil, 0.65, 210, "..")
		end
		Artemis.UI.SetLabelText(win .. "FooterHint", hintTxt)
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
