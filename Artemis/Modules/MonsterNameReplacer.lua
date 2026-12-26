----------------------------------------------------------------
-- MonsterNameReplacer.lua
-- UO_Artemis: モンスター名 日本語置換システム (Monster Name Japanese Replacer)
--
-- Features:
--  1. Dual Dictionary Engine:
--     - External manual dictionary: UserInterface/Artemis/Config/monster_names.txt (UTF-8 / UTF-16)
--     - In-game user registrations: UserInterface/Artemis/Config/monster_names_ingame.txt (+ logs/ fallback)
--     - Automatic priority merge (In-Game overrides External) & hot-reload without client restart.
--  2. Smart Normalization & Derived Form Auto-Linker:
--     - Strips leading articles (a / an / the), case-insensitive, trims spaces.
--     - Auto-links corpses (a <mob> corpse, the remains of a <mob>, <mob> bones, <mob>の死体/亡骸).
--     - Auto-links attributes ((paragon), (summoned), [Renowned], (tame), (bonded), (changeling)).
--     - Rescues UO's 29-character MobileName packet truncation via prefix indexing.
--     - Guards Player Characters (local player, party members, known PCs, guild-tagged players, StreamerMode).
--  3. 5 Independent Replacement Scopes + O(1) wstring Memoization Cache:
--     - dock      : MobilesOnScreen dock bars (MobileHealthBar.Handled == false)
--     - overhead  : OverheadText field labels
--     - objhandle : ObjectHandle (Ctrl+Shift) plates & corpses
--     - targethud : CombatHUD TargetWindow (mobile & corpse)
--     - healthbar : Pulled individual MobileHealthBar (MobileHealthBar.Handled == true)
--  4. In-Game Mini Registration & Manager UI (ArtemisMonsterNameWindow):
--     - Pre-fills normalized English monster key from right-click on any mob/corpse UI.
--     - [保存・即時反映], [英語名だけ控え追加], [辞書を再読込], scope toggles, and in-game list management.
----------------------------------------------------------------

Artemis = Artemis or {}
MonsterNameReplacer = {}
Artemis.MonsterNameReplacer = MonsterNameReplacer

local MNR = MonsterNameReplacer
local W = function(str)
	if Artemis and Artemis.W then return Artemis.W(str) end
	return StringToWString(str or "")
end
local S = function(ws)
	if Artemis and Artemis.S then return Artemis.S(ws) end
	if type(ws) == "string" then return ws end
	return ""
end

----------------------------------------------------------------
-- Constants & Paths
----------------------------------------------------------------
MNR.WINDOW_NAME        = "ArtemisMonsterNameWindow"
MNR.EXTERNAL_REL_PATHS = {
	"./UserInterface/Artemis/Config/monster_names.txt",
	"UserInterface/Artemis/Config/monster_names.txt",
}
MNR.INGAME_REL_PATHS   = {
	"UserInterface/Artemis/Config/monster_names_ingame.txt",
	"./UserInterface/Artemis/Config/monster_names_ingame.txt",
}
MNR.LOG_NAME           = "ArtemisMNRLog"
MNR.CACHE_MAX_PER_SCOPE = 512
MNR.ROWS_PER_PAGE      = 5

MNR.SCOPE_KEYS = { "dock", "overhead", "objhandle", "targethud", "healthbar" }

----------------------------------------------------------------
-- Runtime State
----------------------------------------------------------------
MNR.Initialized     = false
MNR.Enabled         = false
MNR.Scopes = {
	dock      = true,
	overhead  = true,
	objhandle = true,
	targethud = true,
	healthbar = true,
}

-- Dictionaries:
-- ExternalDict[normEnKey] = jaNameUtf8
-- InGameDict[normEnKey]   = jaNameUtf8 (can be "" for untranslated memo)
-- InGameOrder             = { normEnKey1, normEnKey2, ... }
-- MergedDict[normEnKey]   = jaNameUtf8 (non-empty active translations only)
-- PrefixDict[prefixKey]   = jaNameUtf8 (for 29-char truncation rescue, keys >= 22 chars)
-- ReverseJaToEn[jaName]   = normEnKey
MNR.ExternalDict    = {}
MNR.InGameDict      = {}
MNR.InGameOrder     = {}
MNR.MergedDict      = {}
MNR.PrefixDict      = {}
MNR.ReverseJaToEn   = {}

MNR.ExternalCount   = 0
MNR.InGameCount     = 0
MNR.ActiveCount     = 0

-- O(1) Memoization Cache per scope:
-- ResolvedCache[scopeKey][rawWName] = resolvedWName
MNR.ResolvedCache = {
	dock      = {},
	overhead  = {},
	objhandle = {},
	targethud = {},
	healthbar = {},
	filter    = {},
}
MNR.CacheCounts = {
	dock      = 0,
	overhead  = 0,
	objhandle = 0,
	targethud = 0,
	healthbar = 0,
	filter    = 0,
}

-- Tracks the last seen normalized English key & raw string per objectId
-- so right-clicking an already-translated mob still pre-fills its English key.
MNR.LastRawKeyByObject  = {}
MNR.LastRawNameByObject = {}

-- UI State
MNR.CurrentPage     = 1
MNR.StatusMessage   = ""
MNR.TargetObjectId  = 0

----------------------------------------------------------------
-- Built-in Fallback Sample Entries (0 by default: only user-registered entries are used)
----------------------------------------------------------------
MNR.BuiltinFallbackSamples = {}

----------------------------------------------------------------
-- Helper: Trim & String Cleanup
----------------------------------------------------------------
local function Trim(s)
	if type(s) ~= "string" then return "" end
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

local function CollapseSpaces(s)
	if type(s) ~= "string" then return "" end
	s = string.gsub(s, "%s+", " ")
	return Trim(s)
end

-- Safe line splitter using string.find (never use string.gmatch in UOSA LuaPlus!)
local function SplitLines(text)
	local out = {}
	if type(text) ~= "string" or text == "" then return out end
	local len = #text
	local pos = 1
	while pos <= len do
		local s, e = string.find(text, "[\r\n]+", pos)
		if s then
			if s > pos then
				table.insert(out, string.sub(text, pos, s - 1))
			end
			pos = e + 1
		else
			table.insert(out, string.sub(text, pos))
			break
		end
	end
	return out
end

local function StripLeadingArticle(s)
	if type(s) ~= "string" or s == "" then return "" end
	local lower = string.lower(s)
	if string.sub(lower, 1, 2) == "a " then
		return Trim(string.sub(s, 3))
	elseif string.sub(lower, 1, 3) == "an " then
		return Trim(string.sub(s, 4))
	elseif string.sub(lower, 1, 4) == "the " then
		return Trim(string.sub(s, 5))
	end
	return s
end

----------------------------------------------------------------
-- Helper: Universal UTF-8 / UTF-16 Decoder for LoadTextFile & TextLog
----------------------------------------------------------------
local function CodepointToUtf8(cp)
	if cp < 0 or cp > 0x10FFFF then return "" end
	if cp <= 0x7F then
		return string.char(cp)
	elseif cp <= 0x7FF then
		local b1 = 0xC0 + math.floor(cp / 64)
		local b2 = 0x80 + (cp % 64)
		return string.char(b1, b2)
	elseif cp <= 0xFFFF then
		local b1 = 0xE0 + math.floor(cp / 4096)
		local b2 = 0x80 + (math.floor(cp / 64) % 64)
		local b3 = 0x80 + (cp % 64)
		return string.char(b1, b2, b3)
	else
		local b1 = 0xF0 + math.floor(cp / 262144)
		local b2 = 0x80 + (math.floor(cp / 4096) % 64)
		local b3 = 0x80 + (math.floor(cp / 64) % 64)
		local b4 = 0x80 + (cp % 64)
		return string.char(b1, b2, b3, b4)
	end
end

function MNR.DecodeLoadedTextToUtf8(raw)
	if raw == nil then return "" end
	if type(raw) == "string" then
		if raw == "" then return "" end
		local b1, b2, b3 = string.byte(raw, 1, 3)
		-- UTF-8 BOM
		if b1 == 0xEF and b2 == 0xBB and b3 == 0xBF then
			return string.sub(raw, 4)
		end
		-- UTF-16LE BOM in byte string
		if b1 == 0xFF and b2 == 0xFE then
			local out = {}
			local len = #raw
			local i = 3
			while i + 1 <= len do
				local lo = string.byte(raw, i) or 0
				local hi = string.byte(raw, i + 1) or 0
				local cp = lo + hi * 256
				if cp ~= 0 and cp ~= 0xFEFF then
					table.insert(out, CodepointToUtf8(cp))
				end
				i = i + 2
			end
			return table.concat(out)
		end
		return raw
	elseif type(raw) == "wstring" then
		if raw == L"" then return "" end
		local len = wstring.len(raw)
		if len <= 0 then return "" end

		-- Check if any wchar unit is > 0x00FF (true UTF-16 code points)
		local hasWideChar = false
		for i = 1, len do
			local c = wstring.byte(raw, i)
			if c and c > 0x00FF and c ~= 0xFEFF then
				hasWideChar = true
				break
			end
		end

		if hasWideChar then
			-- Genuine UTF-16 wstring -> convert via Artemis.S
			local utf8 = S(raw)
			if string.sub(utf8, 1, 3) == "\239\187\191" then
				utf8 = string.sub(utf8, 4)
			end
			return utf8
		end

		-- All wchar units are <= 0x00FF (or 0xFEFF):
		-- Check if raw UTF-16LE bytes were widened 1-byte-per-wchar (0xFF, 0xFE header)
		local c1 = wstring.byte(raw, 1)
		local c2 = (len >= 2) and wstring.byte(raw, 2) or nil
		if c1 == 0xFF and c2 == 0xFE then
			local out = {}
			local i = 3
			while i + 1 <= len do
				local lo = wstring.byte(raw, i) or 0
				local hi = wstring.byte(raw, i + 1) or 0
				local cp = lo + hi * 256
				if cp ~= 0 and cp ~= 0xFEFF then
					table.insert(out, CodepointToUtf8(cp))
				end
				i = i + 2
			end
			return table.concat(out)
		end

		-- Otherwise, raw UTF-8/ASCII bytes were widened 1-byte-per-wchar by LoadTextFile
		local bytes = {}
		local startIdx = 1
		if c1 == 0xFEFF then
			startIdx = 2
		elseif c1 == 0xEF and c2 == 0xBB and (len >= 3 and wstring.byte(raw, 3) == 0xBF) then
			startIdx = 4
		end
		for i = startIdx, len do
			local b = wstring.byte(raw, i)
			if b and b > 0 and b <= 255 then
				table.insert(bytes, string.char(b))
			end
		end
		return table.concat(bytes)
	end
	return ""
end

----------------------------------------------------------------
-- Smart Normalization & Derived Form Decomposition
----------------------------------------------------------------
-- Decomposes a raw monster/corpse string (UTF-8) into:
--  normKey        : lowercase normalized English base key (e.g. "greater dragon")
--  isCorpse       : boolean (true if corpse wrapper was detected or forced)
--  checkPrefix    : leading "✓ " if present
--  suffixTokens   : array of canonical suffix tags in order (e.g. { "paragon", "summoned" })
--  itemCountTag   : trailing container item count tag like " [12]" if present on corpse
--  wasTruncated29 : boolean (true if raw string length suggests 29-char packet truncation)
local MNR_ATTR_RULES = {
	{ pat = "^(.-)%s*%(paragon%)$",    tag = "paragon" },
	{ pat = "^(.-)%s*%(パラゴン%)$",   tag = "paragon" }, -- loc-skip:opl-match
	{ pat = "^(.-)%s*%(summoned%)$",   tag = "summoned" },
	{ pat = "^(.-)%s*%(召喚%)$",       tag = "summoned" }, -- loc-skip:opl-match
	{ pat = "^(.-)%s*%[renowned%]$",   tag = "renowned" },
	{ pat = "^(.-)%s*%(renowned%)$",   tag = "renowned" },
	{ pat = "^(.-)%s+renowned$",       tag = "renowned" },
	{ pat = "^(.-)%s*%(tame%)$",       tag = "tame" },
	{ pat = "^(.-)%s*%(tamed%)$",      tag = "tame" },
	{ pat = "^(.-)%s*%(テイム%)$",     tag = "tame" }, -- loc-skip:opl-match
	{ pat = "^(.-)%s*%(ペット%)$",     tag = "tame" }, -- loc-skip:opl-match
	{ pat = "^(.-)%s*%(bonded%)$",     tag = "bonded" },
	{ pat = "^(.-)%s*%(親愛化%)$",     tag = "bonded" }, -- loc-skip:opl-match
	{ pat = "^(.-)%s*%(guardian%)$",   tag = "guardian" },
	{ pat = "^(.-)%s*%(ガーディアン%)$", tag = "guardian" }, -- loc-skip:opl-match
	{ pat = "^(.-)%s*%(changeling%)$", tag = "changeling" },
	{ pat = "^(.-)%s*%(irk%)$",        tag = "irk" },
	{ pat = "^(.-)%s*%(guile%)$",      tag = "guile" },
	{ pat = "^(.-)%s*%(spite%)$",      tag = "spite" },
	{ pat = "^(.-)%s*%(travesty%)$",   tag = "travesty" },
}

local MNR_TRUNC_RULES = {
	{ pat = "^(.-)%s*%(parago[n]?$",     tag = "paragon" },
	{ pat = "^(.-)%s*%(para[g]?$",       tag = "paragon" },
	{ pat = "^(.-)%s*%(summo[ned]*$",    tag = "summoned" },
	{ pat = "^(.-)%s*%[renow[ned]*$",    tag = "renowned" },
	{ pat = "^(.-)%s*%(renow[ned]*$",    tag = "renowned" },
	{ pat = "^(.-)%s*%(tam[ed]*$",       tag = "tame" },
	{ pat = "^(.-)%s*%(bond[ed]*$",      tag = "bonded" },
}

function MNR.DecomposeRawName(rawUtf8, forceCorpse)
	if type(rawUtf8) ~= "string" or rawUtf8 == "" then
		return "", false, "", {}, "", false
	end

	local s = rawUtf8
	local rawByteLen = #s
	local checkPrefix = ""

	-- 1. Extract leading looted checkmark "✓ " (\226\156\147)
	if string.sub(s, 1, 3) == "\226\156\147" then
		checkPrefix = "\226\156\147 "
		s = Trim(string.sub(s, 4))
	end

	s = CollapseSpaces(s)
	if s == "" then
		return "", forceCorpse == true, checkPrefix, {}, "", false
	end

	local isCorpse = (forceCorpse == true)
	local itemCountTag = ""
	local suffixTokens = {}

	-- 2. Extract trailing container item count on corpses, e.g. " [15]" or " (15 items)"
	local baseBeforeCount, cntBracket = string.match(s, "^(.-)%s*(%[%d+%])%s*$")
	if baseBeforeCount and baseBeforeCount ~= "" then
		s = Trim(baseBeforeCount)
		itemCountTag = " " .. cntBracket
	else
		local baseBeforeItems, cntItems = string.match(s, "^(.-)%s*(%(%d+%s+items?%))%s*$")
		if baseBeforeItems and baseBeforeItems ~= "" then
			s = Trim(baseBeforeItems)
			itemCountTag = " " .. cntItems
		end
	end

	-- 3. Iteratively peel corpse wrappers & attribute suffixes from outer to inner
	local changed = true
	local guard = 0
	while changed and guard < 8 do
		changed = false
		guard = guard + 1
		local lower = string.lower(s)

		-- 3a. Prefix corpse patterns: "the remains of ...", "remains of ...", "a corpse of ...", "corpse of ...", "bones of ..."
		local remMatch = string.match(lower, "^the remains of%s+(.+)$")
			or string.match(lower, "^remains of%s+(.+)$")
			or string.match(lower, "^a corpse of%s+(.+)$")
			or string.match(lower, "^corpse of%s+(.+)$")
			or string.match(lower, "^the bones of%s+(.+)$")
			or string.match(lower, "^bones of%s+(.+)$")
		if remMatch and remMatch ~= "" then
			local prefixLen = #s - #remMatch
			s = Trim(string.sub(s, prefixLen + 1))
			isCorpse = true
			changed = true
			lower = string.lower(s)
		end

		-- 3b. Suffix corpse patterns: "... corpse", "... bones", "...の死体", "...の亡骸", "...の遺体"
		if string.sub(lower, -7) == " corpse" and #s > 7 then
			s = Trim(string.sub(s, 1, #s - 7))
			isCorpse = true
			changed = true
			lower = string.lower(s)
		elseif string.sub(lower, -6) == " bones" and #s > 6 then
			s = Trim(string.sub(s, 1, #s - 6))
			isCorpse = true
			changed = true
			lower = string.lower(s)
		elseif string.sub(s, -9) == "の死体" and #s > 9 then
			s = Trim(string.sub(s, 1, #s - 9))
			isCorpse = true
			changed = true
			lower = string.lower(s)
		elseif string.sub(s, -9) == "の亡骸" and #s > 9 then
			s = Trim(string.sub(s, 1, #s - 9))
			isCorpse = true
			changed = true
			lower = string.lower(s)
		elseif string.sub(s, -9) == "の遺体" and #s > 9 then
			s = Trim(string.sub(s, 1, #s - 9))
			isCorpse = true
			changed = true
			lower = string.lower(s)
		end

		-- 3c. Attribute suffixes at the end of the string (BUG-577 PB-15: file-local rule tables, 0 allocs/loop)
		for _, rule in ipairs(MNR_ATTR_RULES) do
			local stripped = string.match(lower, rule.pat)
			if stripped and stripped ~= "" then
				s = Trim(string.sub(s, 1, #stripped))
				table.insert(suffixTokens, 1, rule.tag)
				changed = true
				lower = string.lower(s)
				break
			end
		end

		-- 3d. Truncated attribute suffix at end of 29-char packet string (e.g. "a skeletal dragon (parago")
		if not changed and rawByteLen >= 25 then
			for _, tr in ipairs(MNR_TRUNC_RULES) do
				local stripped = string.match(lower, tr.pat)
				if stripped and stripped ~= "" then
					s = Trim(string.sub(s, 1, #stripped))
					table.insert(suffixTokens, 1, tr.tag)
					changed = true
					lower = string.lower(s)
					break
				end
			end
		end
	end

	-- 4. Strip leading articles (a / an / the) repeatedly if needed
	s = StripLeadingArticle(s)
	s = StripLeadingArticle(s)
	s = CollapseSpaces(s)

	local normKey = string.lower(s)
	local wasTruncated29 = (rawByteLen >= 27) or (#normKey >= 20)
	return normKey, isCorpse, checkPrefix, suffixTokens, itemCountTag, wasTruncated29
end

-- Public helper: returns only the normalized English key for dictionary registration/lookup
function MNR.NormalizeEnglishKey(rawStrOrW)
	local utf8 = (type(rawStrOrW) == "wstring") and S(rawStrOrW) or tostring(rawStrOrW or "")
	local normKey = MNR.DecomposeRawName(utf8, false)
	-- If the input was ALREADY a Japanese translated name, reverse-lookup its English key!
	if MNR.ReverseJaToEn[normKey] then
		return MNR.ReverseJaToEn[normKey]
	end
	if MNR.ReverseJaToEn[utf8] then
		return MNR.ReverseJaToEn[utf8]
	end
	return normKey
end

----------------------------------------------------------------
-- Suffix & Corpse Formatting
----------------------------------------------------------------
local function FormatSuffixTag(tag, isEn)
	if tag == "paragon" then
		return isEn and " (Paragon)" or " (パラゴン)"
	elseif tag == "summoned" then
		return isEn and " (Summoned)" or " (召喚)"
	elseif tag == "renowned" then
		return " [Renowned]"
	elseif tag == "tame" then
		return isEn and " (Tame)" or " (テイム)"
	elseif tag == "bonded" then
		return isEn and " (Bonded)" or " (親愛化)"
	elseif tag == "guardian" then
		return isEn and " (Guardian)" or " (ガーディアン)"
	elseif tag == "changeling" then
		return " (Changeling)"
	elseif tag == "irk" then
		return " (Irk)"
	elseif tag == "guile" then
		return " (Guile)"
	elseif tag == "spite" then
		return " (Spite)"
	elseif tag == "travesty" then
		return " (Travesty)"
	end
	return ""
end

----------------------------------------------------------------
-- Player Character (PC) Guard
----------------------------------------------------------------
function MNR.IsPlayerCharacter(mobileId, rawUtf8, isCorpse)
	local id = tonumber(mobileId) or 0

	-- 1. Local Player check
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if id > 0 and playerId > 0 and id == playerId then
		return true
	end

	-- 2. StreamerMode alias check
	if Artemis and Artemis.StreamerMode and Artemis.StreamerMode.Enabled and Artemis.StreamerMode.GetAlias then
		local alias = Artemis.StreamerMode.GetAlias()
		if type(alias) == "string" and alias ~= "" and rawUtf8 == alias then
			return true
		end
	end
	if type(rawUtf8) == "string" and playerId > 0 and WindowData and WindowData.MobileName and WindowData.MobileName[playerId] then
		local selfW = WindowData.MobileName[playerId].MobName
		if type(selfW) == "wstring" and selfW ~= L"" then
			local selfS = S(selfW)
			if selfS ~= "" and rawUtf8 == selfS then
				return true
			end
		end
	end

	if not isCorpse and id > 0 then
		-- 3. Party member check
		if HealthBarManager and type(HealthBarManager.IsPartyMember) == "function" then
			local okP, isP = pcall(HealthBarManager.IsPartyMember, id)
			if okP and isP == true then return true end
		end
		if type(IsPartyMember) == "function" then
			local okP, isP = pcall(IsPartyMember, id)
			if okP and isP == true then return true end
		end

		-- 4. TargetWindow KnownPlayers check
		if TargetWindow and type(TargetWindow.KnownPlayers) == "table" and TargetWindow.KnownPlayers[id] == true then
			return true
		end

		-- 5. OverheadText confirmed player classification check
		if OverheadText and type(OverheadText.GroupFinal) == "table" and OverheadText.GroupFinal[id] == true then
			if type(OverheadText.GroupCache) == "table" and OverheadText.GroupCache[id] == "player" then
				return true
			end
		end
	end

	-- 6. Player Guild Tag check (e.g. "Bob [VMP]" or "[ABC] Alice", excluding [Renowned] or item counts [12])
	if type(rawUtf8) == "string" and rawUtf8 ~= "" then
		local pos = 1
		local len = #rawUtf8
		while pos <= len do
			local s, e, bracketContent = string.find(rawUtf8, "%[([^%]]+)%]", pos)
			if not s then break end
			local bLower = string.lower(Trim(bracketContent or ""))
			if bLower ~= "renowned" and not string.match(bLower, "^%d+$") then
				return true
			end
			pos = e + 1
		end
	end

	return false
end

----------------------------------------------------------------
-- Pet Mobile Guard (Own Pets & Tamed/Bonded Pets)
----------------------------------------------------------------
function MNR.IsPetMobile(mobileId, rawUtf8, isCorpse)
	if isCorpse == true then
		return false
	end

	local id = tonumber(mobileId) or 0
	if id > 0 then
		if Artemis and Artemis.TargetFilter and type(Artemis.TargetFilter.IsOwnPet) == "function" then
			local okTF, isOwn = pcall(Artemis.TargetFilter.IsOwnPet, id)
			if okTF and isOwn == true then return true end
		end
		if PetWindow then
			if type(PetWindow.IsActivePet) == "table" and PetWindow.IsActivePet[id] == true then
				return true
			end
			if type(PetWindow.IsDockedPet) == "function" then
				local okD, isD = pcall(PetWindow.IsDockedPet, id)
				if okD and isD == true then return true end
			end
		end
		if Artemis and Artemis.PetWindow and type(Artemis.PetWindow.IsMyPet) == "function" then
			local okMP, isMP = pcall(Artemis.PetWindow.IsMyPet, id)
			if okMP and isMP == true then return true end
		end
		if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[id] and WindowData.MobileStatus[id].MyPet == true then
			return true
		end
		if type(IsObjectIdPet) == "function" then
			local okP, isP = pcall(IsObjectIdPet, id)
			if okP and isP == true then return true end
		end
		if MobilesOnScreen and type(MobilesOnScreen.IsPet) == "function" then
			local okM, isM = pcall(MobilesOnScreen.IsPet, id)
			if okM and isM == true then return true end
		end

		-- Check OPL (ItemProperties) for (tame) / (bonded) / (ペット) / (親愛化)
		local propData = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[id])
			or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[id] and ItemProperties.CachedObjectProps[id].data)
		if propData then
			local tids = propData.PropertiesTids
			local tamedTids = ItemPropertiesInfo and ItemPropertiesInfo.TamedTid
			if type(tids) == "table" then
				for i = 1, #tids do
					local tid = tonumber(tids[i])
					if tid == 502006 or tid == 1049608 or (tamedTids and tamedTids[tid]) then
						return true
					end
				end
			end
			local pList = propData.PropertiesList
			if type(pList) == "table" then
				for i = 1, #pList do
					local wLine = pList[i]
					if wLine then
						local pStr = S(wLine)
						local pLow = string.lower(pStr)
						if string.find(pLow, "(tame)", 1, true)
							or string.find(pLow, "(bonded)", 1, true)
							or string.find(pStr, "（ペット）", 1, true)
							or string.find(pStr, "(ペット)", 1, true)
							or string.find(pStr, "（親愛化）", 1, true)
							or string.find(pStr, "(親愛化)", 1, true) then
							return true
						end
					end
				end
			end
		end
	end

	if type(rawUtf8) == "string" and rawUtf8 ~= "" then
		local low = string.lower(rawUtf8)
		if string.find(low, "(tame)", 1, true)
			or string.find(low, "(bonded)", 1, true)
			or string.find(rawUtf8, "（ペット）", 1, true)
			or string.find(rawUtf8, "(ペット)", 1, true)
			or string.find(rawUtf8, "（親愛化）", 1, true)
			or string.find(rawUtf8, "(親愛化)", 1, true) then
			return true
		end
	end

	return false
end

----------------------------------------------------------------
-- Cache Management
----------------------------------------------------------------
function MNR.ClearCache()
	for _, k in ipairs(MNR.SCOPE_KEYS) do
		MNR.ResolvedCache[k] = {}
		MNR.CacheCounts[k] = 0
	end
	MNR.ResolvedCache.filter = {}
	MNR.CacheCounts.filter = 0
end

----------------------------------------------------------------
-- Dictionary Parsing & Building
----------------------------------------------------------------
-- Parses a single line of dictionary text.
-- Returns: normEnKey, jaVal, isDeletionTombstone
function MNR.ParseDictionaryLine(line, allowEmptyValue)
	if type(line) ~= "string" then return nil, nil, false end

	-- Strip CR/LF, optional UTF-8 BOM, and any leading UOSA TextLog "[YY/MM/DD]" / "[HH:MM:SS]" / "[Filter]" tags
	line = string.gsub(line, "[\r\n]+", "")
	line = string.gsub(line, "^\239\187\191", "")
	line = Trim(line)
	while string.sub(line, 1, 1) == "[" do
		local afterBracket = string.match(line, "^%[[^%]]*%]%s*(.*)$")
		if afterBracket then
			line = afterBracket
		else
			break
		end
	end
	line = Trim(line)

	if line == "" then return nil, nil, false end
	if string.sub(line, 1, 1) == "#" or string.sub(line, 1, 2) == "//" then
		return nil, nil, false
	end

	-- Split by "=" first, or by Tab "\t"
	local rawKey, rawVal = string.match(line, "^(.-)%s*=%s*(.*)$")
	if not rawKey then
		rawKey, rawVal = string.match(line, "^(.-)\t+(.*)$")
	end
	if not rawKey then
		return nil, nil, false
	end

	rawKey = Trim(rawKey)
	rawVal = Trim(rawVal or "")
	if rawKey == "" then return nil, nil, false end

	local normKey = MNR.DecomposeRawName(rawKey, false)
	if normKey == "" then return nil, nil, false end

	if rawVal == "__DELETED__" then
		return normKey, nil, true
	end

	if rawVal == "" and not allowEmptyValue then
		return nil, nil, false
	end

	return normKey, rawVal, false
end

function MNR.RebuildMergedDict()
	MNR.MergedDict    = {}
	MNR.PrefixDict    = {}
	MNR.ReverseJaToEn = {}
	MNR.ExternalCount = 0

	local igCount = 0
	for _, k in ipairs(MNR.InGameOrder) do
		local v = MNR.InGameDict[k]
		if v ~= nil then
			igCount = igCount + 1
			if type(v) == "string" and v ~= "" then
				MNR.MergedDict[k] = v
			end
		end
	end
	MNR.InGameCount = igCount

	local activeCount = 0
	for k, v in pairs(MNR.MergedDict) do
		activeCount = activeCount + 1
		MNR.ReverseJaToEn[v] = k
		-- Build 29-character packet truncation prefix index for keys >= 22 characters
		if #k >= 22 then
			for pLen = 18, #k - 1 do
				local pfx = Trim(string.sub(k, 1, pLen))
				if #pfx >= 18 and not MNR.MergedDict[pfx] then
					MNR.PrefixDict[pfx] = v
				end
			end
		end
	end
	MNR.ActiveCount = activeCount

	MNR.ClearCache()
end

----------------------------------------------------------------
-- File I/O: Load External & In-Game Dictionaries
----------------------------------------------------------------
local function ReadTextViaTextLog(path)
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return nil
	end
	local logName = MNR.LOG_NAME
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, 4096)
	if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
	local okLoad = pcall(TextLogLoadFromFile, logName, path)
	if not okLoad then
		pcall(TextLogDestroy, logName)
		return nil
	end
	local okNum, num = pcall(TextLogGetNumEntries, logName)
	num = (okNum and tonumber(num)) or 0
	if num <= 0 then
		pcall(TextLogDestroy, logName)
		return nil
	end
	local lines = {}
	for i = 0, num - 1 do
		local okE, _, _, textW = pcall(TextLogGetEntry, logName, i)
		if okE and textW then
			local lineUtf8 = MNR.DecodeLoadedTextToUtf8(textW)
			if lineUtf8 and lineUtf8 ~= "" then
				table.insert(lines, lineUtf8)
			end
		end
	end
	pcall(TextLogDestroy, logName)
	if #lines == 0 then return nil end
	return table.concat(lines, "\n")
end

function MNR.LoadExternalDictionary()
	-- Disabled preset external dictionary: initial registration is 0 and only user-registered entries are used
	MNR.ExternalDict  = {}
	MNR.ExternalCount = 0
end

function MNR.LoadInGameDictionary()
	MNR.InGameDict  = {}
	MNR.InGameOrder = {}
	local orderSeen = {}

	local function IngestLines(text)
		if type(text) ~= "string" or text == "" then return false end
		local foundAny = false
		local igLines = SplitLines(text)
		for i = 1, #igLines do
			local normKey, jaVal, isDel = MNR.ParseDictionaryLine(igLines[i], true)
			if normKey then
				foundAny = true
				if isDel then
					MNR.InGameDict[normKey] = nil
				else
					MNR.InGameDict[normKey] = jaVal or ""
					if not orderSeen[normKey] then
						orderSeen[normKey] = true
						table.insert(MNR.InGameOrder, normKey)
					end
				end
			end
		end
		return foundAny
	end

	-- Try TextLogLoadFromFile first (standard for TextLogSaveLog files), then LoadTextFile
	local loaded = false
	for _, path in ipairs(MNR.INGAME_REL_PATHS) do
		local textViaLog = ReadTextViaTextLog(path)
		if textViaLog and IngestLines(textViaLog) then
			loaded = true
			break
		end
		if type(LoadTextFile) == "function" then
			local ok, raw = pcall(LoadTextFile, path)
			if ok and raw ~= nil then
				local decoded = MNR.DecodeLoadedTextToUtf8(raw)
				if decoded and IngestLines(decoded) then
					loaded = true
					break
				end
			end
		end
	end

	-- Clean up InGameOrder to remove any deleted keys
	local cleanOrder = {}
	for _, k in ipairs(MNR.InGameOrder) do
		if MNR.InGameDict[k] ~= nil then
			table.insert(cleanOrder, k)
		end
	end
	MNR.InGameOrder = cleanOrder
	return loaded
end

function MNR.SaveInGameDictionary()
	if not (TextLogCreate and TextLogAddEntry and TextLogDestroy) then
		return false
	end

	local function writeOne(suffix, filePath)
		if not filePath or filePath == "" or string.match(filePath, "^%./") then
			return false
		end
		local ln = MNR.LOG_NAME .. suffix
		pcall(TextLogDestroy, ln)
		pcall(TextLogCreate, ln, 4096)
		if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, ln, false) end
		if TextLogSetShowLogName then pcall(TextLogSetShowLogName, ln, false) end
		if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, ln, false) end
		if TextLogSetIncrementalSaving then
			pcall(TextLogSetIncrementalSaving, ln, true, filePath)
		end
		if TextLogClear then pcall(TextLogClear, ln) end
		if TextLogSetEnabled then pcall(TextLogSetEnabled, ln, true) end

		pcall(TextLogAddEntry, ln, 1, W("# UO_Artemis In-Game Monster Name Dictionary (monster_names_ingame.txt)"))
		pcall(TextLogAddEntry, ln, 1, W("# Format: english_name = 日本語名 (Empty right side = untranslated memo)"))

		for _, k in ipairs(MNR.InGameOrder) do
			local v = MNR.InGameDict[k]
			if v ~= nil then
				local line = k .. " = " .. tostring(v)
				pcall(TextLogAddEntry, ln, 1, W(line))
			end
		end

		if TextLogSaveLog then
			pcall(TextLogSaveLog, ln, filePath)
		end
		pcall(TextLogDestroy, ln)
		return true
	end

	local savedAny = false
	for idx, path in ipairs(MNR.INGAME_REL_PATHS) do
		if writeOne(tostring(idx), path) then
			savedAny = true
		end
	end
	return savedAny
end

function MNR.ReloadDictionaries()
	MNR.LoadExternalDictionary()
	MNR.LoadInGameDictionary()
	MNR.RebuildMergedDict()
	MNR.RefreshAllLiveDisplays()
	MNR.RefreshWindow()
	return MNR.ActiveCount
end

----------------------------------------------------------------
-- Core Lookup & Resolution Engine
----------------------------------------------------------------
-- Resolves a monster/corpse UTF-8 string into its Japanese translated UTF-8 string.
-- Returns nil if no translation matches or if it is a Player Character.
function MNR.ResolveUtf8Internal(rawUtf8, objectId, isCorpse)
	if type(rawUtf8) ~= "string" or rawUtf8 == "" then return nil end

	-- Fast PC & Pet Guard
	if MNR.IsPlayerCharacter(objectId, rawUtf8, isCorpse) or MNR.IsPetMobile(objectId, rawUtf8, isCorpse) then
		return nil
	end

	local normKey, detectedCorpse, checkPrefix, suffixTokens, itemCountTag, wasTruncated29 =
		MNR.DecomposeRawName(rawUtf8, isCorpse)

	if normKey == "" then return nil end

	-- Record last seen normalized English key for right-click registration
	local id = tonumber(objectId) or 0
	if id > 0 and not MNR.ReverseJaToEn[normKey] then
		MNR.LastRawKeyByObject[id]  = normKey
		MNR.LastRawNameByObject[id] = rawUtf8
	end

	-- 1. Exact dictionary lookup
	local jaBase = MNR.MergedDict[normKey]

	-- 2. 29-character packet truncation prefix lookup
	if not jaBase and wasTruncated29 and #normKey >= 18 then
		jaBase = MNR.PrefixDict[normKey]
	end

	if not jaBase or jaBase == "" then
		return nil
	end

	-- Reconstruct with suffixes and corpse wrapper
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) or false
	local out = checkPrefix .. jaBase

	for _, tag in ipairs(suffixTokens) do
		out = out .. FormatSuffixTag(tag, isEn)
	end

	if detectedCorpse then
		out = out .. "の死体"
	end

	if itemCountTag ~= "" then
		out = out .. itemCountTag
	end

	return out
end

-- Primary O(1) wstring Resolver used by all 5 UI scopes:
-- scopeKey: "dock" | "overhead" | "objhandle" | "targethud" | "healthbar"
function MNR.Resolve(rawWName, objectId, scopeKey, isCorpse)
	if type(rawWName) ~= "wstring" or rawWName == L"" then
		return rawWName
	end

	-- BUG-577 (ML-11): Exit immediately when disabled so LastRawKeyByObject never leaks while OFF
	if not MNR.Enabled then
		return rawWName
	end

	local id = tonumber(objectId) or 0
	if id > 0 and not MNR.LastRawKeyByObject[id] then
		local rawS = S(rawWName)
		if rawS ~= "" and not MNR.IsPlayerCharacter(id, rawS, isCorpse) and not MNR.IsPetMobile(id, rawS, isCorpse) then
			local nk = MNR.DecomposeRawName(rawS, isCorpse)
			if nk ~= "" and not MNR.ReverseJaToEn[nk] then
				if (MNR._RawKeyCount or 0) >= 256 then
					MNR.LastRawKeyByObject  = {}
					MNR.LastRawNameByObject = {}
					MNR._RawKeyCount        = 0
				end
				MNR.LastRawKeyByObject[id]  = nk
				MNR.LastRawNameByObject[id] = rawS
				MNR._RawKeyCount            = (MNR._RawKeyCount or 0) + 1
			end
		end
	end

	local sk = scopeKey or "dock"
	if MNR.Scopes[sk] == false then
		return rawWName
	end

	-- Quick PC & Pet guard by objectId before hitting cache (so players and pets are never translated via cache)
	if id > 0 and (MNR.IsPlayerCharacter(id, nil, isCorpse) or MNR.IsPetMobile(id, nil, isCorpse)) then
		return rawWName
	end

	local scopeCache = MNR.ResolvedCache[sk]
	if not scopeCache then
		scopeCache = {}
		MNR.ResolvedCache[sk] = scopeCache
		MNR.CacheCounts[sk] = 0
	end

	-- Cache key incorporates corpse flag so live mob and corpse never collide
	local cacheKey = isCorpse and (L"__C__" .. rawWName) or rawWName
	local cached = scopeCache[cacheKey]
	if cached ~= nil then
		return cached
	end

	local rawUtf8 = S(rawWName)
	if MNR.IsPetMobile(id, rawUtf8, isCorpse) then
		return rawWName
	end
	local resolvedUtf8 = MNR.ResolveUtf8Internal(rawUtf8, id, isCorpse)
	local resolvedW = (resolvedUtf8 and resolvedUtf8 ~= "") and W(resolvedUtf8) or rawWName

	-- Cap cache at 512 entries per scope
	local cnt = (MNR.CacheCounts[sk] or 0) + 1
	if cnt > MNR.CACHE_MAX_PER_SCOPE then
		scopeCache = {}
		MNR.ResolvedCache[sk] = scopeCache
		cnt = 1
	end
	scopeCache[cacheKey] = resolvedW
	MNR.CacheCounts[sk] = cnt

	return resolvedW
end

-- Unconditional resolver for text filter matching (so filters match BOTH English and Japanese names
-- regardless of which scope is toggled).
function MNR.ResolveForFilter(rawWName, objectId, isCorpse)
	if type(rawWName) ~= "wstring" or rawWName == L"" then
		return nil
	end
	local id = tonumber(objectId) or 0
	if id > 0 and (MNR.IsPlayerCharacter(id, nil, isCorpse) or MNR.IsPetMobile(id, nil, isCorpse)) then
		return nil
	end
	local scopeCache = MNR.ResolvedCache.filter
	local cacheKey = isCorpse and (L"__C__" .. rawWName) or rawWName
	local cached = scopeCache[cacheKey]
	if cached ~= nil then
		return (cached ~= rawWName) and cached or nil
	end

	local rawUtf8 = S(rawWName)
	local resolvedUtf8 = MNR.ResolveUtf8Internal(rawUtf8, objectId, isCorpse)
	local resolvedW = (resolvedUtf8 and resolvedUtf8 ~= "") and W(resolvedUtf8) or rawWName

	local cnt = (MNR.CacheCounts.filter or 0) + 1
	if cnt > MNR.CACHE_MAX_PER_SCOPE then
		scopeCache = {}
		MNR.ResolvedCache.filter = scopeCache
		cnt = 1
	end
	scopeCache[cacheKey] = resolvedW
	MNR.CacheCounts.filter = cnt

	return (resolvedW ~= rawWName) and resolvedW or nil
end

-- Checks if a mobile or raw name matches a search query string (case-insensitive substring match
-- against BOTH original English name and translated Japanese name).
function MNR.DoesNameMatchFilter(rawWName, filterQueryStrOrW, objectId, isCorpse)
	if not filterQueryStrOrW then return true end
	local qUtf8 = (type(filterQueryStrOrW) == "wstring") and S(filterQueryStrOrW) or tostring(filterQueryStrOrW)
	qUtf8 = Trim(string.lower(qUtf8))
	if qUtf8 == "" then return true end

	local rawUtf8 = (type(rawWName) == "wstring") and S(rawWName) or tostring(rawWName or "")
	local rawLower = string.lower(rawUtf8)
	if string.find(rawLower, qUtf8, 1, true) then
		return true
	end

	local jaUtf8 = MNR.ResolveUtf8Internal(rawUtf8, objectId, isCorpse)
	if jaUtf8 and jaUtf8 ~= "" then
		local jaLower = string.lower(jaUtf8)
		if string.find(jaLower, qUtf8, 1, true) then
			return true
		end
	end
	return false
end

----------------------------------------------------------------
-- Registration & Deletion API
----------------------------------------------------------------
function MNR.RegisterEntry(rawEnKey, jaNameUtf8, isMemoOnly)
	local normKey = MNR.NormalizeEnglishKey(rawEnKey)
	if normKey == "" then
		return false, "英語キーが空です"
	end

	local jaClean = isMemoOnly and "" or Trim(tostring(jaNameUtf8 or ""))
	if not isMemoOnly and jaClean == "" then
		return false, "日本語名を入力してください"
	end

	local existed = (MNR.InGameDict[normKey] ~= nil)
	MNR.InGameDict[normKey] = jaClean
	if not existed then
		table.insert(MNR.InGameOrder, 1, normKey)
	end

	MNR.SaveInGameDictionary()
	MNR.RebuildMergedDict()
	MNR.RefreshAllLiveDisplays()
	MNR.RefreshWindow()
	return true, normKey
end

function MNR.DeleteInGameEntry(normKey)
	normKey = MNR.NormalizeEnglishKey(normKey)
	if normKey == "" or MNR.InGameDict[normKey] == nil then
		return false
	end
	MNR.InGameDict[normKey] = nil
	local newOrder = {}
	for _, k in ipairs(MNR.InGameOrder) do
		if k ~= normKey then
			table.insert(newOrder, k)
		end
	end
	MNR.InGameOrder = newOrder

	MNR.SaveInGameDictionary()
	MNR.RebuildMergedDict()
	MNR.RefreshAllLiveDisplays()
	MNR.RefreshWindow()
	return true
end

----------------------------------------------------------------
-- Settings Persistence & Scope Toggles
----------------------------------------------------------------
function MNR.LoadSettings()
	if Interface and Interface.LoadBoolean then
		MNR.Enabled = Interface.LoadBoolean("Artemis_MNR_Enabled_V2", false)
		for _, k in ipairs(MNR.SCOPE_KEYS) do
			MNR.Scopes[k] = Interface.LoadBoolean("Artemis_MNR_Scope_" .. k, true)
		end
	end
end

function MNR.SaveSettings()
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_MNR_Enabled_V2", MNR.Enabled == true)
		Interface.SaveBoolean("Artemis_MNR_Enabled", MNR.Enabled == true)
		for _, k in ipairs(MNR.SCOPE_KEYS) do
			Interface.SaveBoolean("Artemis_MNR_Scope_" .. k, MNR.Scopes[k] == true)
		end
	end
end

function MNR.IsEnabled()
	return MNR.Enabled == true
end

function MNR.SetEnabled(flag)
	MNR.Enabled = (flag == true)
	MNR.SaveSettings()
	MNR.ClearCache()
	MNR.RefreshAllLiveDisplays()
	MNR.RefreshWindow()
end

function MNR.IsScopeEnabled(scopeKey)
	if not MNR.Enabled then return false end
	return MNR.Scopes[scopeKey] ~= false
end

function MNR.SetScopeEnabled(scopeKey, flag)
	if MNR.Scopes[scopeKey] == nil then return end
	MNR.Scopes[scopeKey] = (flag == true)
	MNR.SaveSettings()
	MNR.ClearCache()
	MNR.RefreshAllLiveDisplays()
	MNR.RefreshWindow()
end

function MNR.ToggleScope(scopeKey)
	if scopeKey == "master" then
		MNR.SetEnabled(not MNR.Enabled)
	elseif MNR.Scopes[scopeKey] ~= nil then
		MNR.SetScopeEnabled(scopeKey, not MNR.Scopes[scopeKey])
	end
end

----------------------------------------------------------------
-- Live Screen Refresh Across All 5 Scopes
----------------------------------------------------------------
function MNR.RefreshAllLiveDisplays()
	MNR.ClearCache()

	-- 1 & 5. MobileHealthBar (both Docked bars and Pulled individual bars)
	if MobileHealthBar and type(MobileHealthBar.hasWindow) == "table" and type(MobileHealthBar.UpdateName) == "function" then
		for mobileId, hasWin in pairs(MobileHealthBar.hasWindow) do
			if hasWin then
				pcall(MobileHealthBar.UpdateName, mobileId)
			end
		end
	end

	-- 2. OverheadText field labels
	if OverheadText and type(OverheadText.ActiveIdList) == "table" and type(OverheadText.UpdateName) == "function" then
		for mobileId, _ in pairs(OverheadText.ActiveIdList) do
			pcall(OverheadText.UpdateName, mobileId)
		end
	end

	-- 3. ObjectHandle plates
	if ObjectHandleWindow and type(ObjectHandleWindow.ActiveSlots) == "table" and type(ObjectHandleWindow.UpdateSlotTextAndWidth) == "function" then
		for _, slot in pairs(ObjectHandleWindow.ActiveSlots) do
			if slot then
				pcall(ObjectHandleWindow.UpdateSlotTextAndWidth, slot)
			end
		end
		if type(ObjectHandleWindow.ResolveCascadeOffsets) == "function" then
			pcall(ObjectHandleWindow.ResolveCascadeOffsets, true)
		end
	end

	-- 4. TargetHUD (TargetWindow)
	if TargetWindow and type(TargetWindow.UpdateTarget) == "function" then
		if TargetWindow.LastTargetId ~= nil then
			TargetWindow.LastTargetId = -1
		end
		pcall(TargetWindow.UpdateTarget)
	end
end

----------------------------------------------------------------
-- Helper: Extract Raw Monster Name for an Object ID
----------------------------------------------------------------
function MNR.GetNormalizedEnglishKeyForObject(objectId, fallbackRawW)
	local id = tonumber(objectId) or 0
	if id > 0 and MNR.LastRawKeyByObject[id] and MNR.LastRawKeyByObject[id] ~= "" then
		return MNR.LastRawKeyByObject[id]
	end

	-- Try WindowData.MobileName
	if id > 0 and WindowData and WindowData.MobileName and WindowData.MobileName[id] then
		local mw = WindowData.MobileName[id].MobName
		if type(mw) == "wstring" and mw ~= L"" then
			local nk = MNR.NormalizeEnglishKey(mw)
			if nk ~= "" then return nk end
		end
	end

	-- Try ObjectHandleWindow ActiveSlots
	if id > 0 and ObjectHandleWindow and type(ObjectHandleWindow.ActiveSlots) == "table" then
		local slot = ObjectHandleWindow.ActiveSlots[id]
		if slot and type(slot.rawNameW) == "wstring" and slot.rawNameW ~= L"" then
			local nk = MNR.NormalizeEnglishKey(slot.rawNameW)
			if nk ~= "" then return nk end
		end
	end

	-- Try ItemProperties Title (step 1)
	if id > 0 and ItemProperties and type(ItemProperties.GetObjectPropertiesArray) == "function" then
		local okP, props = pcall(ItemProperties.GetObjectPropertiesArray, id, "MonsterNameReplacer")
		if okP and props and props[1] and type(props[1]) == "wstring" and props[1] ~= L"" then
			local nk = MNR.NormalizeEnglishKey(props[1])
			if nk ~= "" then return nk end
		end
	end

	if fallbackRawW and fallbackRawW ~= L"" then
		local nk = MNR.NormalizeEnglishKey(fallbackRawW)
		if nk ~= "" then return nk end
	end

	return ""
end

----------------------------------------------------------------
-- UI Window Construction & Interaction (ArtemisMonsterNameWindow)
----------------------------------------------------------------
function MNR.EnsureWindow()
	local win = MNR.WINDOW_NAME
	if DoesWindowNameExist(win) then return end

	local UI = Artemis.UI
	if not UI then return end

	local W_WIDTH  = 520
	local W_HEIGHT = 448
	local T = (Artemis.Config and Artemis.Config.Theme) or {}
	local colGold      = { r = 245, g = 198, b = 66 }
	local colPrimary   = T.TextPrimary   or { r = 241, g = 245, b = 249 }
	local colSecondary = T.TextSecondary or { r = 168, g = 182, b = 202 }
	local colSafe      = { r = 74,  g = 222, b = 128 }

	UI.CreateWindow({
		name       = win,
		width      = W_WIDTH,
		height     = W_HEIGHT,
		point      = "center",
		x          = 0,
		y          = 0,
		visible    = false,
		movable    = true,
		ignoreLock = true,
		savePos    = true,
		onRClick   = function()
			MNR.CloseWindow()
		end,
	})

	-- Header Title & Close Button
	UI.CreateLabel(win, win .. "Title", {
		text      = "モンスター名 辞書登録・管理",
		x         = 14,
		y         = 8,
		width     = W_WIDTH - 56,
		height    = 22,
		fontScale = 0.86,
		color     = colGold,
	})

	UI.CreateButton(win, win .. "CloseBtn", {
		text      = "X",
		x         = W_WIDTH - 34,
		y         = 6,
		width     = 26,
		height    = 22,
		style     = "danger",
		fontScale = 0.76,
		onClick   = function()
			MNR.CloseWindow()
		end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", {
		x      = 10,
		y      = 34,
		width  = W_WIDTH - 20,
		height = 1,
	})

	-- Section 1: Scope Quick Toggles (y = 40)
	local scopeDefs = {
		{ key = "master",    w = 82, x = 10 },
		{ key = "dock",      w = 80, x = 96 },
		{ key = "overhead",  w = 74, x = 180 },
		{ key = "objhandle", w = 94, x = 258 },
		{ key = "targethud", w = 76, x = 356 },
		{ key = "healthbar", w = 74, x = 436 },
	}
	for _, sd in ipairs(scopeDefs) do
		local scopeKey = sd.key
		local btnName  = win .. "ScopeBtn_" .. scopeKey
		UI.CreateButton(win, btnName, {
			text      = scopeKey,
			x         = sd.x,
			y         = 40,
			width     = sd.w,
			height    = 24,
			style     = "default",
			fontScale = 0.74,
			onClick   = function()
				MNR.StatusMessage = ""
				MNR.ToggleScope(scopeKey)
			end,
		})
	end

	-- Section 2: Registration Form Card (y = 70)
	UI.CreateCard(win, win .. "FormPanel", {
		x      = 10,
		y      = 70,
		width  = W_WIDTH - 20,
		height = 128,
	})

	UI.CreateLabel(win, win .. "EnLabel", {
		text      = "英語キー (正規化済):",
		x         = 18,
		y         = 81,
		width     = 158,
		height    = 22,
		fontScale = 0.78,
		color     = colSecondary,
	})

	UI.CreateEditBox(win, win .. "EnEdit", {
		x        = 180,
		y        = 77,
		width    = 320,
		height   = 26,
		text     = "",
		template = "ArtemisCrispEditBoxTemplate",
		font     = "UO_Chat_UMEGOTHIC_13pt",
		onEnter  = function()
			MNR.OnSaveApplyClick()
		end,
	})

	UI.CreateLabel(win, win .. "JaLabel", {
		text      = "日本語名 (置換後):",
		x         = 18,
		y         = 113,
		width     = 158,
		height    = 22,
		fontScale = 0.78,
		color     = colSecondary,
	})

	UI.CreateEditBox(win, win .. "JaEdit", {
		x        = 180,
		y        = 109,
		width    = 320,
		height   = 26,
		text     = "",
		template = "ArtemisCrispEditBoxTemplate",
		font     = "UO_Chat_UMEGOTHIC_13pt",
		onEnter  = function()
			MNR.OnSaveApplyClick()
		end,
	})

	-- 3 Action Buttons (y = 143)
	UI.CreateButton(win, win .. "BtnSaveApply", {
		text      = "保存・即時反映",
		x         = 18,
		y         = 143,
		width     = 154,
		height    = 28,
		style     = "primary",
		fontScale = 0.78,
		onClick   = function()
			MNR.OnSaveApplyClick()
		end,
	})

	UI.CreateButton(win, win .. "BtnSaveMemo", {
		text      = "英語名だけ控え追加",
		x         = 178,
		y         = 143,
		width     = 180,
		height    = 28,
		style     = "warning",
		fontScale = 0.76,
		onClick   = function()
			MNR.OnSaveMemoClick()
		end,
	})

	UI.CreateButton(win, win .. "BtnReload", {
		text      = "辞書を再読込",
		x         = 364,
		y         = 143,
		width     = 136,
		height    = 28,
		style     = "default",
		fontScale = 0.78,
		onClick   = function()
			MNR.OnReloadClick()
		end,
	})

	-- Status Feedback Line (y = 175)
	UI.CreateLabel(win, win .. "StatusLabel", {
		text      = "",
		x         = 18,
		y         = 175,
		width     = W_WIDTH - 36,
		height    = 20,
		fontScale = 0.76,
		color     = colSafe,
	})

	-- Section 3: In-Game Registered Entries List Card (y = 204)
	UI.CreateCard(win, win .. "ListPanel", {
		x      = 10,
		y      = 204,
		width  = W_WIDTH - 20,
		height = 198,
	})

	UI.CreateLabel(win, win .. "ListHeader", {
		text      = "ゲーム内登録エントリ一覧 (クリックで編集 / 削除)",
		x         = 18,
		y         = 210,
		width     = W_WIDTH - 36,
		height    = 20,
		fontScale = 0.78,
		color     = colGold,
	})

	for r = 1, MNR.ROWS_PER_PAGE do
		local rowIndex = r
		local ry = 234 + (r - 1) * 32
		local rowBtn = win .. "RowSelect_" .. r
		local delBtn = win .. "RowDel_" .. r

		UI.CreateButton(win, rowBtn, {
			text      = "-",
			x         = 18,
			y         = ry,
			width     = 414,
			height    = 26,
			style     = "ghost",
			fontScale = 0.76,
			onClick   = function()
				MNR.OnRowSelectClick(rowIndex)
			end,
		})

		UI.CreateButton(win, delBtn, {
			text      = "削除",
			x         = 436,
			y         = ry,
			width     = 64,
			height    = 26,
			style     = "danger",
			fontScale = 0.76,
			onClick   = function()
				MNR.OnRowDeleteClick(rowIndex)
			end,
		})
	end

	-- Footer Pagination & Close (y = 410)
	UI.CreateButton(win, win .. "BtnPrev", {
		text      = "◀ 前へ",
		x         = 12,
		y         = 410,
		width     = 88,
		height    = 26,
		style     = "default",
		fontScale = 0.76,
		onClick   = function()
			MNR.OnPrevPageClick()
		end,
	})

	UI.CreateLabel(win, win .. "PageLabel", {
		text      = "1 / 1",
		x         = 112,
		y         = 413,
		width     = 200,
		height    = 22,
		align     = "center",
		fontScale = 0.78,
		color     = colPrimary,
	})

	UI.CreateButton(win, win .. "BtnNext", {
		text      = "次へ ▶",
		x         = 322,
		y         = 410,
		width     = 88,
		height    = 26,
		style     = "default",
		fontScale = 0.76,
		onClick   = function()
			MNR.OnNextPageClick()
		end,
	})

	UI.CreateButton(win, win .. "BtnBottomClose", {
		text      = "閉じる",
		x         = 418,
		y         = 410,
		width     = 90,
		height    = 26,
		style     = "default",
		fontScale = 0.76,
		onClick   = function()
			MNR.CloseWindow()
		end,
	})
end

function MNR.RefreshWindow()
	local win = MNR.WINDOW_NAME
	if not DoesWindowNameExist(win) then return end

	local UI = Artemis.UI
	if not UI then return end
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) or false

	UI.SetText(win .. "Title", isEn and "Monster Name Dictionary Manager" or "モンスター名 辞書登録・管理")
	UI.SetText(win .. "EnLabel", isEn and "English Key (Norm):" or "英語キー (正規化済):")
	UI.SetText(win .. "JaLabel", isEn and "Japanese Name:" or "日本語名 (置換後):")
	UI.SetButtonText(win .. "BtnSaveApply", isEn and "Save & Apply" or "保存・即時反映")
	UI.SetButtonText(win .. "BtnSaveMemo", isEn and "Save EN Memo" or "英語名だけ控え追加")
	UI.SetButtonText(win .. "BtnReload", isEn and "Reload Dict" or "辞書を再読込")
	UI.SetText(win .. "ListHeader", isEn and "In-Game Entries (Click to edit / Delete)" or "ゲーム内登録エントリ一覧 (クリックで編集 / 削除)")
	UI.SetButtonText(win .. "BtnPrev", isEn and "◀ Prev" or "◀ 前へ")
	UI.SetButtonText(win .. "BtnNext", isEn and "Next ▶" or "次へ ▶")
	UI.SetButtonText(win .. "BtnBottomClose", isEn and "Close" or "閉じる")

	-- Scope toggle buttons
	local scopeLabels = {
		master    = isEn and ("All:" .. (MNR.Enabled and "ON" or "OFF")) or ("全体:" .. (MNR.Enabled and "ON" or "OFF")),
		dock      = isEn and ("Dock:" .. (MNR.Scopes.dock and "ON" or "OFF")) or ("ドック:" .. (MNR.Scopes.dock and "ON" or "OFF")),
		overhead  = isEn and ("Ovhd:" .. (MNR.Scopes.overhead and "ON" or "OFF")) or ("頭上:" .. (MNR.Scopes.overhead and "ON" or "OFF")),
		objhandle = isEn and ("Hndl:" .. (MNR.Scopes.objhandle and "ON" or "OFF")) or ("ハンドル:" .. (MNR.Scopes.objhandle and "ON" or "OFF")),
		targethud = isEn and ("Tgt:" .. (MNR.Scopes.targethud and "ON" or "OFF")) or ("タゲ:" .. (MNR.Scopes.targethud and "ON" or "OFF")),
		healthbar = isEn and ("Bar:" .. (MNR.Scopes.healthbar and "ON" or "OFF")) or ("単体:" .. (MNR.Scopes.healthbar and "ON" or "OFF")),
	}
	for k, text in pairs(scopeLabels) do
		local btn = win .. "ScopeBtn_" .. k
		if DoesWindowNameExist(btn) then
			local active = (k == "master") and MNR.Enabled or (MNR.Enabled and MNR.Scopes[k] ~= false)
			UI.SetButtonStyle(btn, active and "success" or "ghost", text)
		end
	end

	-- Status summary
	local statusStr = MNR.StatusMessage
	if not statusStr or statusStr == "" then
		if isEn then
			statusStr = string.format("Registered: %d (Active: %d / Master: %s)",
				MNR.InGameCount, MNR.ActiveCount, MNR.Enabled and "ON" or "OFF")
		else
			statusStr = string.format("登録数: %d件 (有効: %d件 / 全体置換: %s)",
				MNR.InGameCount, MNR.ActiveCount, MNR.Enabled and "ON" or "OFF")
		end
	end
	UI.SetText(win .. "StatusLabel", statusStr)

	-- Pagination
	local totalItems = #MNR.InGameOrder
	local totalPages = math.max(1, math.ceil(totalItems / MNR.ROWS_PER_PAGE))
	if MNR.CurrentPage > totalPages then MNR.CurrentPage = totalPages end
	if MNR.CurrentPage < 1 then MNR.CurrentPage = 1 end

	UI.SetText(win .. "PageLabel", string.format("%d / %d (%d)", MNR.CurrentPage, totalPages, totalItems))

	local startIdx = (MNR.CurrentPage - 1) * MNR.ROWS_PER_PAGE + 1
	for r = 1, MNR.ROWS_PER_PAGE do
		local itemIdx = startIdx + r - 1
		local normKey = MNR.InGameOrder[itemIdx]
		local rowBtn  = win .. "RowSelect_" .. r
		local delBtn  = win .. "RowDel_" .. r

		if normKey and MNR.InGameDict[normKey] ~= nil then
			local jaVal = MNR.InGameDict[normKey]
			local dispJa = (jaVal ~= "") and jaVal or (isEn and "[Untranslated Memo]" or "[未訳控え]")
			local rowText = normKey .. "  ➔  " .. dispJa
			UI.SetButtonText(rowBtn, rowText)
			UI.SetButtonText(delBtn, isEn and "Del" or "削除")
			WindowSetShowing(rowBtn, true)
			WindowSetShowing(delBtn, true)
		else
			local emptyText = (r == 1 and totalItems == 0)
				and (isEn and "(No in-game entries yet)" or "(ゲーム内登録エントリはまだありません)")
				or "-"
			UI.SetButtonText(rowBtn, emptyText)
			UI.SetButtonText(delBtn, isEn and "Del" or "削除")
			WindowSetShowing(rowBtn, r == 1 and totalItems == 0)
			WindowSetShowing(delBtn, false)
		end
	end
end

function MNR.OpenWindow(prefillEnKey, prefillJaVal)
	MNR.EnsureWindow()
	local win = MNR.WINDOW_NAME
	if not DoesWindowNameExist(win) then return end

	local UI = Artemis.UI
	if type(prefillEnKey) == "string" and prefillEnKey ~= "" and UI and UI.SetEditBoxText then
		local normKey = MNR.NormalizeEnglishKey(prefillEnKey)
		UI.SetEditBoxText(win .. "EnEdit", normKey)
		local existingJa = prefillJaVal or MNR.InGameDict[normKey] or MNR.MergedDict[normKey] or ""
		UI.SetEditBoxText(win .. "JaEdit", existingJa)
	end

	WindowSetShowing(win, true)
	MNR.RefreshWindow()
end

function MNR.OpenRegisterDialogForObject(objectId, fallbackRawW)
	local normKey = MNR.GetNormalizedEnglishKeyForObject(objectId, fallbackRawW)
	MNR.TargetObjectId = tonumber(objectId) or 0
	MNR.StatusMessage = ""
	MNR.OpenWindow(normKey, nil)
end

function MNR.CloseWindow()
	if Artemis.UI and Artemis.UI.BlurWindowEditBoxes then
		Artemis.UI.BlurWindowEditBoxes(MNR.WINDOW_NAME)
	end
	if DoesWindowNameExist(MNR.WINDOW_NAME) then
		WindowSetShowing(MNR.WINDOW_NAME, false)
	end
end

function MNR.ToggleWindow()
	if DoesWindowNameExist(MNR.WINDOW_NAME) and WindowGetShowing(MNR.WINDOW_NAME) then
		MNR.CloseWindow()
	else
		MNR.StatusMessage = ""
		MNR.OpenWindow()
	end
end

----------------------------------------------------------------
-- UI Button Callbacks
----------------------------------------------------------------
function MNR.OnSaveApplyClick()
	local win = MNR.WINDOW_NAME
	if not DoesWindowNameExist(win) then return end
	local UI = Artemis.UI
	local enW = (UI and UI.GetEditBoxText and UI.GetEditBoxText(win .. "EnEdit")) or L""
	local jaW = (UI and UI.GetEditBoxText and UI.GetEditBoxText(win .. "JaEdit")) or L""
	local enStr = S(enW)
	local jaStr = S(jaW)

	local ok, msg = MNR.RegisterEntry(enStr, jaStr, false)
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) or false
	if ok then
		if UI and UI.SetEditBoxText then
			UI.SetEditBoxText(win .. "EnEdit", msg)
		end
		MNR.StatusMessage = isEn
			and ("Saved & Applied: " .. msg .. " ➔ " .. Trim(jaStr))
			or ("保存・即時反映しました: " .. msg .. " ➔ " .. Trim(jaStr))
	else
		MNR.StatusMessage = msg
	end
	MNR.RefreshWindow()
end

function MNR.OnSaveMemoClick()
	local win = MNR.WINDOW_NAME
	if not DoesWindowNameExist(win) then return end
	local UI = Artemis.UI
	local enW = (UI and UI.GetEditBoxText and UI.GetEditBoxText(win .. "EnEdit")) or L""
	local enStr = S(enW)

	local ok, msg = MNR.RegisterEntry(enStr, "", true)
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) or false
	if ok then
		if UI and UI.SetEditBoxText then
			UI.SetEditBoxText(win .. "EnEdit", msg)
			UI.SetEditBoxText(win .. "JaEdit", "")
		end
		MNR.StatusMessage = isEn
			and ("Saved EN Memo: " .. msg .. " = (edit later in monster_names_ingame.txt)")
			or ("未訳控えに追加しました: " .. msg .. " = (後から編集可能)")
	else
		MNR.StatusMessage = msg
	end
	MNR.RefreshWindow()
end

function MNR.OnReloadClick()
	local count = MNR.ReloadDictionaries()
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) or false
	MNR.StatusMessage = isEn
		and string.format("Reloaded dictionary (Registered: %d / Active: %d)", MNR.InGameCount, count)
		or string.format("辞書を再読込して全画面へ反映しました (登録: %d件 / 有効: %d件)", MNR.InGameCount, count)
	MNR.RefreshWindow()
end

function MNR.OnRowSelectClick(r)
	local idx = (MNR.CurrentPage - 1) * MNR.ROWS_PER_PAGE + (tonumber(r) or 1)
	local normKey = MNR.InGameOrder[idx]
	if normKey and MNR.InGameDict[normKey] ~= nil then
		local win = MNR.WINDOW_NAME
		local UI = Artemis.UI
		if UI and UI.SetEditBoxText then
			UI.SetEditBoxText(win .. "EnEdit", normKey)
			UI.SetEditBoxText(win .. "JaEdit", MNR.InGameDict[normKey] or "")
		end
	end
end

function MNR.OnRowDeleteClick(r)
	local idx = (MNR.CurrentPage - 1) * MNR.ROWS_PER_PAGE + (tonumber(r) or 1)
	local normKey = MNR.InGameOrder[idx]
	if normKey then
		MNR.DeleteInGameEntry(normKey)
		local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) or false
		MNR.StatusMessage = isEn
			and ("Deleted in-game entry: " .. normKey)
			or ("ゲーム内登録を削除しました: " .. normKey)
		MNR.RefreshWindow()
	end
end

function MNR.OnPrevPageClick()
	if MNR.CurrentPage > 1 then
		MNR.CurrentPage = MNR.CurrentPage - 1
		MNR.RefreshWindow()
	end
end

function MNR.OnNextPageClick()
	local totalPages = math.max(1, math.ceil(#MNR.InGameOrder / MNR.ROWS_PER_PAGE))
	if MNR.CurrentPage < totalPages then
		MNR.CurrentPage = MNR.CurrentPage + 1
		MNR.RefreshWindow()
	end
end

----------------------------------------------------------------
-- Initialization & Shutdown
----------------------------------------------------------------
function MNR.Initialize()
	if MNR.Initialized then return end
	MNR.LoadSettings()
	MNR.LoadExternalDictionary()
	MNR.LoadInGameDictionary()
	MNR.RebuildMergedDict()
	MNR.Initialized = true
end

function MNR.Shutdown()
	MNR.SaveSettings()
	if DoesWindowNameExist(MNR.WINDOW_NAME) then
		DestroyWindow(MNR.WINDOW_NAME)
	end
	MNR.Initialized = false
end

----------------------------------------------------------------
-- Live UOSA.exe In-Engine Self-Test Suite (for E2E Verification)
----------------------------------------------------------------
function MNR.RunSelfTestSuite()
	local checks = 0
	local failures = {}

	local function AssertEq(label, actual, expected)
		checks = checks + 1
		if actual ~= expected then
			table.insert(failures, string.format("%s: expected '%s', got '%s'",
				tostring(label), tostring(expected), tostring(actual)))
		end
	end

	local function AssertTrue(label, cond)
		checks = checks + 1
		if not cond then
			table.insert(failures, string.format("%s: expected true, got %s",
				tostring(label), tostring(cond)))
		end
	end

	-- Ensure initialized
	MNR.Initialize()

	-- Save state to restore after test
	local origEnabled = MNR.Enabled
	local origScopes = {}
	for _, k in ipairs(MNR.SCOPE_KEYS) do origScopes[k] = MNR.Scopes[k] end
	local origLang = (Artemis and Artemis.Locale and Artemis.Locale.GetLang and Artemis.Locale.GetLang()) or "ja"
	if Artemis and Artemis.Locale and Artemis.Locale.SetLang then
		Artemis.Locale.SetLang("ja")
	end

	MNR.SetEnabled(true)
	for _, k in ipairs(MNR.SCOPE_KEYS) do MNR.SetScopeEnabled(k, true) end

	-- 1. External UTF-8 Dictionary Load Verification (including file-only entries not in fallback table)
	AssertTrue("EXT_DICT_LOADED", MNR.ExternalCount >= 80)
	AssertEq("EXT_GREATER_DRAGON", MNR.MergedDict["greater dragon"], "グレータードラゴン")
	AssertEq("EXT_BALRON", MNR.MergedDict["balron"], "バルロン")
	AssertEq("EXT_FILE_ONLY_KITSUNE", MNR.MergedDict["bake kitsune"], "バケキツネ")

	-- 2. Articles & Case Absorption
	AssertEq("RESOLVE_ARTICLE_A", S(MNR.Resolve(W("a greater dragon"), 50001, "dock", false)), "グレータードラゴン")
	AssertEq("RESOLVE_ARTICLE_AN", S(MNR.Resolve(W("An Elder Gazer"), 50002, "overhead", false)), "エルダーゲイザー")
	AssertEq("RESOLVE_ARTICLE_THE", S(MNR.Resolve(W("the ancient wyrm"), 50003, "targethud", false)), "エンシェントワーム")

	-- 3. Corpse Auto-Link (all formats + looted checkmark)
	AssertEq("CORPSE_STD", S(MNR.Resolve(W("a greater dragon corpse"), 60001, "objhandle", true)), "グレータードラゴンの死体")
	AssertEq("CORPSE_REMAINS", S(MNR.Resolve(W("the remains of a greater dragon"), 60002, "objhandle", true)), "グレータードラゴンの死体")
	AssertEq("CORPSE_BONES", S(MNR.Resolve(W("a skeletal dragon bones"), 60003, "objhandle", true)), "スケルタルドラゴンの死体")
	AssertEq("CORPSE_JP_SUFFIX", S(MNR.Resolve(W("a greater dragonの死体"), 60004, "objhandle", true)), "グレータードラゴンの死体")
	AssertEq("CORPSE_CHECKMARK", S(MNR.Resolve(W("✓ a greater dragon corpse"), 60005, "objhandle", true)), "✓ グレータードラゴンの死体")

	-- 4. Attribute Suffixes ((paragon), (summoned), [Renowned], (tame))
	AssertEq("SUFFIX_PARAGON", S(MNR.Resolve(W("a balron (paragon)"), 50010, "targethud", false)), "バルロン (パラゴン)")
	AssertEq("SUFFIX_SUMMONED", S(MNR.Resolve(W("an earth elemental (summoned)"), 50011, "dock", false)), "アースエレメンタル (召喚)")
	AssertEq("SUFFIX_RENOWNED", S(MNR.Resolve(W("a daemon [Renowned]"), 50012, "overhead", false)), "デーモン [Renowned]")
	AssertEq("SUFFIX_TAME", S(MNR.Resolve(W("a greater dragon (tame)"), 50013, "healthbar", false)), "グレータードラゴン (テイム)")

	-- 5. UO 29-Character Packet Truncation Rescue
	-- "a chief paroxysmus' swamp dragon" (32 chars) -> truncated at 29 chars: "a chief paroxysmus' swamp dra"
	AssertEq("TRUNC29_SWAMP_DRAGON", S(MNR.Resolve(W("a chief paroxysmus' swamp dra"), 50020, "dock", false)), "チーフパロキシスマス・スワンプドラゴン")
	-- Truncated attribute suffix at 29 chars: "a skeletal dragon (parago"
	AssertEq("TRUNC29_PARAGON", S(MNR.Resolve(W("a skeletal dragon (parago"), 50021, "dock", false)), "スケルタルドラゴン (パラゴン)")

	-- 6. Player Character (PC) Guard & Non-Interference
	local origPlayerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or nil
	if WindowData and WindowData.PlayerStatus then
		WindowData.PlayerStatus.PlayerId = 99999
	end
	AssertEq("PC_GUARD_SELF", S(MNR.Resolve(W("greater dragon"), 99999, "overhead", false)), "greater dragon")
	AssertEq("PC_GUARD_GUILDTAG", S(MNR.Resolve(W("balron [VMP]"), 50030, "overhead", false)), "balron [VMP]")
	if WindowData and WindowData.PlayerStatus then
		WindowData.PlayerStatus.PlayerId = origPlayerId
	end

	-- 7. Individual Scope ON/OFF & O(1) Cache Verification
	MNR.SetScopeEnabled("dock", false)
	AssertEq("SCOPE_DOCK_OFF", S(MNR.Resolve(W("a greater dragon"), 50040, "dock", false)), "a greater dragon")
	AssertEq("SCOPE_OVERHEAD_STILL_ON", S(MNR.Resolve(W("a greater dragon"), 50040, "overhead", false)), "グレータードラゴン")
	MNR.SetScopeEnabled("dock", true)
	AssertEq("SCOPE_DOCK_BACK_ON", S(MNR.Resolve(W("a greater dragon"), 50040, "dock", false)), "グレータードラゴン")
	AssertTrue("CACHE_POPULATED", (MNR.CacheCounts.dock or 0) >= 1)

	-- 8. In-Game Registration, Memo Save, Persistence & Reload Merge
	local okMemo, memoKey = MNR.RegisterEntry("a test e2e wyvern (paragon)", "", true)
	AssertTrue("INGAME_MEMO_OK", okMemo and memoKey == "test e2e wyvern")
	-- Memo with empty translation should NOT blank out the on-screen monster name
	AssertEq("INGAME_MEMO_NO_BLANK", S(MNR.Resolve(W("a test e2e wyvern"), 50050, "dock", false)), "a test e2e wyvern")

	local okReg, regKey = MNR.RegisterEntry("a test e2e wyvern", "テストワイバーン", false) -- loc-skip:self-test
	AssertTrue("INGAME_REG_OK", okReg and regKey == "test e2e wyvern")
	AssertEq("INGAME_REG_RESOLVED", S(MNR.Resolve(W("a test e2e wyvern (paragon)"), 50050, "dock", false)), "テストワイバーン (パラゴン)")

	-- Reload from disk and verify persistence
	MNR.ReloadDictionaries()
	AssertEq("INGAME_RELOAD_PERSISTED", S(MNR.Resolve(W("a test e2e wyvern corpse"), 50051, "objhandle", true)), "テストワイバーンの死体")

	-- Right-click prefill normalized key extraction even after replacement
	AssertEq("PREFILL_NORM_KEY", MNR.GetNormalizedEnglishKeyForObject(50050, W("テストワイバーン")), "test e2e wyvern")

	-- Clean up test entry
	MNR.DeleteInGameEntry("test e2e wyvern")

	-- 9. Dual-Language Filter Matching (English & Japanese both hit)
	AssertTrue("FILTER_MATCH_EN", MNR.DoesNameMatchFilter(W("a greater dragon"), "greater", 50001, false))
	AssertTrue("FILTER_MATCH_JA", MNR.DoesNameMatchFilter(W("a greater dragon"), "グレーター", 50001, false))
	AssertTrue("FILTER_NO_MATCH", not MNR.DoesNameMatchFilter(W("a greater dragon"), "balron", 50001, false))

	-- 10. UI Window Creation & C++ LabelGetTextDimensions Overflow Audit (JP & EN)
	MNR.OpenWindow("greater dragon", "グレータードラゴン") -- loc-skip:self-test
	local btnCount = 0
	local overflowCount = 0
	local win = MNR.WINDOW_NAME
	local AUI = Artemis.UI

	local function AuditBtns(langTag)
		if AUI and AUI.Buttons and LabelGetTextDimensions then
			for btnName, meta in pairs(AUI.Buttons) do
				if string.find(btnName, win, 1, true) == 1 and not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
					btnCount = btnCount + 1
					local tw = tonumber((LabelGetTextDimensions(btnName .. "Label"))) or 0
					local sc = tonumber(meta.fontScale) or AUI.DEFAULT_BUTTON_SCALE or 0.85
					local bw = tonumber(meta.width) or 40
					if (tw * sc) > (bw + 2) then
						overflowCount = overflowCount + 1
						table.insert(failures, string.format("OVERFLOW[%s] %s: textW=%.1f > btnW=%d", langTag, btnName, tw * sc, bw))
					end
				end
			end
		end
	end

	AuditBtns("JA")
	if Artemis and Artemis.Locale and Artemis.Locale.SetLang then
		Artemis.Locale.SetLang("en")
		MNR.RefreshWindow()
		AuditBtns("EN")
		Artemis.Locale.SetLang("ja")
		MNR.RefreshWindow()
	end
	AssertTrue("ZERO_BUTTON_OVERFLOW_JA_EN", overflowCount == 0)
	MNR.CloseWindow()

	-- Restore original state
	if Artemis and Artemis.Locale and Artemis.Locale.SetLang then
		Artemis.Locale.SetLang(origLang)
	end
	MNR.Enabled = origEnabled
	for _, k in ipairs(MNR.SCOPE_KEYS) do MNR.Scopes[k] = origScopes[k] end
	MNR.SaveSettings()
	MNR.ClearCache()

	return {
		passed    = (#failures == 0 and overflowCount == 0),
		checks    = checks,
		buttons   = btnCount,
		overflows = overflowCount,
		failures  = failures,
	}
end
