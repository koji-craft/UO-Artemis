----------------------------------------------------------------
-- Artemis Flexible Container & Loot Filter Engine + Settings UI
-- File: Modules/ContainerFilter.lua
--
-- Features:
--   1. Built-in Default Preset (12 curated rules for Corpses, Treasure
--      Chests, Publish 121 DH Hidden Chests & Dragon's Nests, Imbuing
--      Materials, Skill Jewelry, Luck Gear, and Town Stealable Rares)
--      + 3 user-customizable Preset Slots & 1-click Reset.
--   2. Flexible Rule Conditions (Equipment Slot Scope, 15 Property
--      Metrics & Thresholds, Max Magic Property Count 1..4 for Imbuing,
--      Imbued/Crafted Exclusions, Drop AF Grades, Special Loot Types,
--      Name+OPL Freeword Search, Custom Short Badge & 256-Color Picker).
--   3. Header [減光] (Dim Unmatched) & [抽出] (Filter Config) integration
--      with ContainerWindow + Ctrl+Shift Empty-Box Mode sync.
--   4. Zero-Leak Throttled Async OPL Queue (8 items / 50ms FastTick +
--      immediate UnregisterWindowData) & O(1) Revision-Keyed Eval Cache.
--
-- IMPORTANT:
--   All Japanese / non-ASCII strings MUST go through Artemis.W(...).
--   Never use L"...", StringToWString, or towstring on non-ASCII literals.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ContainerFilter = Artemis.ContainerFilter or {}

local CF = Artemis.ContainerFilter

local function W(s)
	if type(s) == "wstring" then
		return s
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(s or ""))
	end
	return StringToWString(tostring(s or ""))
end

local function S(ws)
	if type(ws) == "string" then
		return ws
	end
	if not ws then
		return ""
	end
	if WStringToString then
		local ok, res = pcall(WStringToString, ws)
		if ok and type(res) == "string" then
			return res
		end
	end
	return tostring(ws)
end

----------------------------------------------------------------
-- 1. 256-Color HSV + Grayscale Palette (16x16 Grid)
----------------------------------------------------------------
local function HsvToRgb(h, s, v)
	if s <= 0 then
		local gray = math.floor(v * 255 + 0.5)
		return gray, gray, gray
	end
	local hh = (h % 1.0) * 6.0
	local i  = math.floor(hh)
	local f  = hh - i
	local p  = v * (1.0 - s)
	local q  = v * (1.0 - s * f)
	local t  = v * (1.0 - s * (1.0 - f))
	local r, g, b
	if i == 0 then     r, g, b = v, t, p
	elseif i == 1 then r, g, b = q, v, p
	elseif i == 2 then r, g, b = p, v, t
	elseif i == 3 then r, g, b = p, q, v
	elseif i == 4 then r, g, b = t, p, v
	else               r, g, b = v, p, q
	end
	return math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)
end

CF.Palette256 = {}
do
	-- Row 1 (indices 1..16): High-contrast grayscale + tactical metallic accents
	for x = 1, 16 do
		local v = 0.18 + ((x - 1) / 15.0) * 0.82
		local g = math.floor(v * 255 + 0.5)
		CF.Palette256[x] = { r = g, g = g, b = g }
	end
	-- Rows 2..16 (indices 17..256): 15 Hue bands x 16 Saturation/Brightness steps
	local idx = 17
	for hueRow = 0, 14 do
		local h = hueRow / 15.0
		for col = 0, 15 do
			local s, v
			if col < 5 then
				-- Pastel -> Vivid
				s = 0.35 + (col / 5.0) * 0.65
				v = 1.00
			elseif col < 11 then
				-- Full Vivid Spectrum
				s = 1.00
				v = 1.00 - ((col - 5) / 6.0) * 0.32
			else
				-- Deep Rich Jewel Tones
				s = 0.92
				v = 0.64 - ((col - 11) / 5.0) * 0.32
			end
			local r, g, b = HsvToRgb(h, s, v)
			CF.Palette256[idx] = { r = r, g = g, b = b }
			idx = idx + 1
		end
	end
	-- Curated crisp overrides on key preset slots so default preset colors pop cleanly
	CF.Palette256[18]  = { r = 255, g = 59,  b = 59  } -- 18: Vivid Crimson Red (KW)
	CF.Palette256[34]  = { r = 255, g = 128, b = 24  } -- 34: Legendary Orange (LEG)
	CF.Palette256[50]  = { r = 255, g = 212, b = 52  } -- 50: Royal Gold (AF)
	CF.Palette256[53]  = { r = 255, g = 238, b = 82  } -- 53: Bright Yellow (MAJ)
	CF.Palette256[82]  = { r = 158, g = 255, b = 59  } -- 82: Vivid Lime (LK+)
	CF.Palette256[114] = { r = 60,  g = 236, b = 138 } -- 114: Emerald Mint (S30+)
	CF.Palette256[146] = { r = 44,  g = 232, b = 216 } -- 146: Aqua Turquoise (MAP)
	CF.Palette256[162] = { r = 56,  g = 224, b = 255 } -- 162: Sky Cyan (SS10)
	CF.Palette256[178] = { r = 104, g = 184, b = 255 } -- 178: Ice Blue (RARE)
	CF.Palette256[210] = { r = 200, g = 108, b = 255 } -- 210: Dragon Violet (NEST)
	CF.Palette256[226] = { r = 255, g = 72,  b = 232 } -- 226: Electric Magenta (S45+)
	CF.Palette256[242] = { r = 255, g = 78,  b = 186 } -- 242: Scroll Hot Pink (SCR)
end

function CF.GetPaletteColor(colorIdx)
	local idx = math.max(1, math.min(256, math.floor(tonumber(colorIdx) or 50)))
	return CF.Palette256[idx] or CF.Palette256[50]
end

----------------------------------------------------------------
-- 2. Rule Definitions, Metrics, Subtypes & Default Preset
----------------------------------------------------------------
CF.RULE_KINDS = {
	{ id = "stat_threshold", label = "装備プロパ数値条件" },
	{ id = "artifact",       label = "AF・ドロップ等級"   },
	{ id = "special_loot",   label = "特殊戦利品・地図・盗み" },
	{ id = "keyword",        label = "フリーワード検索"   },
	{ id = "exceptional",    label = "高品質 (Exceptional)" },
}

CF.SLOTS = {
	{ id = "any",          label = "全対象" },
	{ id = "accessory",    label = "アクセ(指・腕)" },
	{ id = "weapon",       label = "武器" },
	{ id = "armor_shield", label = "防具・盾" },
	{ id = "talisman",     label = "タリスマン" },
}

CF.METRICS = {
	{ id = "skill_total",  label = "スキル合計",       step = 5,  defVal = 30 },
	{ id = "skill_single", label = "単一スキル最大値", step = 5,  defVal = 15 },
	{ id = "ssi",          label = "速度 (SSI)",       step = 5,  defVal = 10 },
	{ id = "fc",           label = "FC (詠唱速度)",    step = 1,  defVal = 1  },
	{ id = "fcr",          label = "CR (詠唱回復)",    step = 1,  defVal = 3  },
	{ id = "lmc",          label = "マナコスト軽減",   step = 2,  defVal = 8  },
	{ id = "lrc",          label = "秘薬コスト軽減",   step = 5,  defVal = 20 },
	{ id = "hci",          label = "命中 (HCI)",       step = 5,  defVal = 15 },
	{ id = "dci",          label = "回避 (DCI)",       step = 5,  defVal = 15 },
	{ id = "di",           label = "武器ダメ (DI)",    step = 10, defVal = 40 },
	{ id = "sdi",          label = "魔法ダメ (SDI)",   step = 5,  defVal = 15 },
	{ id = "luck",         label = "幸運 (Luck)",      step = 20, defVal = 140 },
	{ id = "stamina",      label = "スタミナ増加",     step = 2,  defVal = 8  },
	{ id = "resist_total", label = "抵抗合計",         step = 5,  defVal = 55 },
	{ id = "slayer",       label = "特効 (Slayer)",    step = 1,  defVal = 1  },
}

CF.ARTIFACT_SUBS = {
	{ id = "fixed_af",  label = "固定AF / AF強度付き (盗みレア含む)" },
	{ id = "legendary", label = "ドロップ等級：伝説級 (Legendary)"   },
	{ id = "major",     label = "ドロップ等級：上級 (Major)"         },
	{ id = "greater",   label = "ドロップ等級：中級 (Greater/Lesser)" },
	{ id = "minor",     label = "ドロップ等級：初級 (Minor)"         },
}

CF.SPECIAL_SUBS = {
	{ id = "scrolls",        label = "パワスク・超越スク・ピンクチラシ" },
	{ id = "maps_nest",      label = "宝の地図・竜の巣の地図・SOSボトル" },
	{ id = "dragon_event",   label = "竜の巣卵・アンブラスケイル・DH戦利品" },
	{ id = "stealable_rare", label = "街コンテナ盗み・内装レア候補"     },
}

local function LookupLabel(list, id)
	for i = 1, #list do
		if list[i].id == id then
			return list[i].label, i
		end
	end
	return tostring(id or ""), 1
end

function CF.BuildDefaultRules()
	return {
		{
			enabled = false, kind = "keyword", slot = "any", metric = "skill_total",
			sub = "fixed_af", minVal = 1, maxProps = 0,
			excludeImbued = false, excludeCrafted = false, excludeShardBound = false,
			keywords = "", badge = "KW", colorIdx = 18,
		},
		{
			enabled = true, kind = "artifact", slot = "any", metric = "skill_total",
			sub = "fixed_af", minVal = 1, maxProps = 0,
			excludeImbued = false, excludeCrafted = false, excludeShardBound = false,
			keywords = "", badge = "AF", colorIdx = 50,
		},
		{
			enabled = true, kind = "artifact", slot = "any", metric = "skill_total",
			sub = "legendary", minVal = 1, maxProps = 0,
			excludeImbued = true, excludeCrafted = true, excludeShardBound = false,
			keywords = "", badge = "LEG", colorIdx = 34,
		},
		{
			enabled = true, kind = "artifact", slot = "any", metric = "skill_total",
			sub = "major", minVal = 1, maxProps = 0,
			excludeImbued = true, excludeCrafted = true, excludeShardBound = false,
			keywords = "", badge = "MAJ", colorIdx = 53,
		},
		{
			enabled = true, kind = "special_loot", slot = "any", metric = "skill_total",
			sub = "scrolls", minVal = 1, maxProps = 0,
			excludeImbued = false, excludeCrafted = false, excludeShardBound = false,
			keywords = "", badge = "SCR", colorIdx = 242,
		},
		{
			enabled = true, kind = "special_loot", slot = "any", metric = "skill_total",
			sub = "maps_nest", minVal = 1, maxProps = 0,
			excludeImbued = false, excludeCrafted = false, excludeShardBound = false,
			keywords = "", badge = "MAP", colorIdx = 146,
		},
		{
			enabled = true, kind = "special_loot", slot = "any", metric = "skill_total",
			sub = "dragon_event", minVal = 1, maxProps = 0,
			excludeImbued = false, excludeCrafted = false, excludeShardBound = false,
			keywords = "", badge = "NEST", colorIdx = 210,
		},
		{
			enabled = true, kind = "stat_threshold", slot = "accessory", metric = "skill_total",
			sub = "fixed_af", minVal = 45, maxProps = 0,
			excludeImbued = false, excludeCrafted = false, excludeShardBound = false,
			keywords = "", badge = "S45+", colorIdx = 226,
		},
		{
			enabled = true, kind = "stat_threshold", slot = "accessory", metric = "ssi",
			sub = "fixed_af", minVal = 10, maxProps = 2,
			excludeImbued = true, excludeCrafted = true, excludeShardBound = false,
			keywords = "", badge = "SS10", colorIdx = 162,
		},
		{
			enabled = true, kind = "stat_threshold", slot = "accessory", metric = "skill_total",
			sub = "fixed_af", minVal = 30, maxProps = 0,
			excludeImbued = false, excludeCrafted = false, excludeShardBound = false,
			keywords = "", badge = "S30+", colorIdx = 114,
		},
		{
			enabled = true, kind = "stat_threshold", slot = "any", metric = "luck",
			sub = "fixed_af", minVal = 140, maxProps = 0,
			excludeImbued = false, excludeCrafted = false, excludeShardBound = false,
			keywords = "", badge = "LK+", colorIdx = 82,
		},
		{
			enabled = true, kind = "special_loot", slot = "any", metric = "skill_total",
			sub = "stealable_rare", minVal = 1, maxProps = 0,
			excludeImbued = false, excludeCrafted = false, excludeShardBound = false,
			keywords = "", badge = "RARE", colorIdx = 178,
		},
	}
end

function CF.FormatRuleSummary(rule)
	if not rule then return "" end
	local kind = rule.kind or "stat_threshold"
	if kind == "keyword" then
		local kw = tostring(rule.keywords or "")
		if kw == "" then
			return "フリーワード: (未入力 — 右欄で指定)"
		end
		return "検索: " .. kw
	elseif kind == "artifact" then
		local subLbl = LookupLabel(CF.ARTIFACT_SUBS, rule.sub)
		local slotSuffix = (rule.slot and rule.slot ~= "any") and (" [" .. LookupLabel(CF.SLOTS, rule.slot) .. "]") or ""
		local ex = rule.excludeImbued and " (天然)" or ""
		return subLbl .. slotSuffix .. ex
	elseif kind == "special_loot" then
		return LookupLabel(CF.SPECIAL_SUBS, rule.sub)
	elseif kind == "exceptional" then
		local slotLbl = LookupLabel(CF.SLOTS, rule.slot or "any")
		return "高品質 (Exceptional) [" .. slotLbl .. "]"
	else
		local slotLbl = LookupLabel(CF.SLOTS, rule.slot or "any")
		local metLbl  = LookupLabel(CF.METRICS, rule.metric or "skill_total")
		local cond
		if rule.metric == "slayer" then
			cond = metLbl .. " 付き"
		else
			cond = string.format("%s >= %d", metLbl, tonumber(rule.minVal) or 1)
		end
		local mp = tonumber(rule.maxProps) or 0
		local mpStr = (mp > 0) and string.format(" (%dプロパ以内)", mp) or ""
		local exStr = rule.excludeImbued and " [天然]" or ""
		return string.format("[%s] %s%s%s", slotLbl, cond, mpStr, exStr)
	end
end

----------------------------------------------------------------
-- 3. State, Hex-Safe Serialization & Persistence (3 Presets)
----------------------------------------------------------------
CF.MAX_RULES        = 24
CF.PRESET_COUNT     = 3
CF.ActivePresetIdx  = 1
CF.Presets          = { nil, nil, nil }
CF.Rules            = {}

CF.Enabled               = true
CF.ApplyToCorpse         = true
CF.ApplyToWorldChest     = true
CF.ApplyToSubBags        = false
CF.ExcludePlayerBackpack = true
CF.DimUnmatched          = true

-- Per-container runtime override: [containerId] = true (force ON) | false (force OFF)
CF.ContainerOverrides = {}

-- Caches & Async OPL Queue
CF.ConfigRevision  = 1
CF.ParsedCache     = {} -- [objectId] = { oplCount = N, lastSeen = t, ... }
CF.EvalCache       = {} -- [objectId] = { rev = N, oplCount = N, matched = bool, r, g, b, badgeW, ruleSummary }
CF.OplQueueMap     = {} -- [objectId] = containerId
CF.OplQueueList    = {}
CF.OplQueueHead    = 1
CF.OplQueueTail    = 0
CF.PendingRegOpl   = {} -- [objectId] = expireTime
CF.DirtyContainers = {} -- [containerId] = true
CF.LastSweepTime   = 0

local function ToHex(str)
	str = tostring(str or "")
	if str == "" then return "-" end
	return (string.gsub(str, ".", function(c)
		return string.format("%02X", string.byte(c))
	end))
end

local function FromHex(hex)
	hex = tostring(hex or "")
	if hex == "" or hex == "-" then return "" end
	if (#hex % 2) ~= 0 then return "" end
	local ok, res = pcall(function()
		return (string.gsub(hex, "%x%x", function(cc)
			return string.char(tonumber(cc, 16) or 32)
		end))
	end)
	return ok and res or ""
end

local function CloneRule(r)
	return {
		enabled           = (r.enabled ~= false),
		kind              = tostring(r.kind or "stat_threshold"),
		slot              = tostring(r.slot or "any"),
		metric            = tostring(r.metric or "skill_total"),
		sub               = tostring(r.sub or "fixed_af"),
		minVal            = math.max(0, math.min(9999, math.floor(tonumber(r.minVal) or 1))),
		maxProps          = math.max(0, math.min(5, math.floor(tonumber(r.maxProps) or 0))),
		excludeImbued     = (r.excludeImbued == true),
		excludeCrafted    = (r.excludeCrafted == true),
		excludeShardBound = (r.excludeShardBound == true),
		keywords          = tostring(r.keywords or ""),
		badge             = tostring(r.badge or "HIT"),
		colorIdx          = math.max(1, math.min(256, math.floor(tonumber(r.colorIdx) or 50))),
		_kwTokens         = nil,
		_badgeW           = nil,
	}
end

local function CloneRuleList(list)
	local out = {}
	if type(list) == "table" then
		for i = 1, math.min(CF.MAX_RULES, #list) do
			out[i] = CloneRule(list[i])
		end
	end
	return out
end

local function SerializeRules(rules)
	local parts = {}
	for i = 1, math.min(CF.MAX_RULES, #rules) do
		local r = rules[i]
		parts[i] = table.concat({
			r.enabled and "1" or "0",
			tostring(r.kind or "stat_threshold"),
			tostring(r.slot or "any"),
			tostring(r.metric or "skill_total"),
			tostring(r.sub or "fixed_af"),
			tostring(math.floor(tonumber(r.minVal) or 1)),
			tostring(math.floor(tonumber(r.maxProps) or 0)),
			r.excludeImbued and "1" or "0",
			r.excludeCrafted and "1" or "0",
			r.excludeShardBound and "1" or "0",
			tostring(math.floor(tonumber(r.colorIdx) or 50)),
			ToHex(r.badge or ""),
			ToHex(r.keywords or ""),
		}, ",")
	end
	return table.concat(parts, ";")
end

local function DeserializeRules(raw)
	if type(raw) == "wstring" then raw = S(raw) end
	if type(raw) ~= "string" or raw == "" then
		return nil
	end
	local list = {}
	for entry in string.gmatch(raw, "([^;]+)") do
		local fields = {}
		for f in string.gmatch(entry .. ",", "([^,]*),") do
			fields[#fields + 1] = f
		end
		if #fields >= 13 then
			list[#list + 1] = CloneRule({
				enabled           = (fields[1] == "1"),
				kind              = fields[2],
				slot              = fields[3],
				metric            = fields[4],
				sub               = fields[5],
				minVal            = tonumber(fields[6]) or 1,
				maxProps          = tonumber(fields[7]) or 0,
				excludeImbued     = (fields[8] == "1"),
				excludeCrafted    = (fields[9] == "1"),
				excludeShardBound = (fields[10] == "1"),
				colorIdx          = tonumber(fields[11]) or 50,
				badge             = FromHex(fields[12]),
				keywords          = FromHex(fields[13]),
			})
		end
		if #list >= CF.MAX_RULES then break end
	end
	return (#list > 0) and list or nil
end

function CF.BumpRevisionAndRefreshContainers()
	CF.ConfigRevision = (CF.ConfigRevision or 1) + 1
	CF.EvalCache = {}
	for i = 1, #CF.Rules do
		CF.Rules[i]._kwTokens = nil
		CF.Rules[i]._badgeW   = nil
	end
	if ContainerWindow and ContainerWindow.RefreshAllFilteredContainers then
		ContainerWindow.RefreshAllFilteredContainers()
	end
end

function CF.SaveSettings()
	if not Interface then return end
	CF.Presets[CF.ActivePresetIdx] = CloneRuleList(CF.Rules)

	if Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_CF_Enabled",       CF.Enabled == true)
		Interface.SaveBoolean("Artemis_CF_Corpse",        CF.ApplyToCorpse == true)
		Interface.SaveBoolean("Artemis_CF_WorldChest",    CF.ApplyToWorldChest == true)
		Interface.SaveBoolean("Artemis_CF_SubBags",       CF.ApplyToSubBags == true)
		Interface.SaveBoolean("Artemis_CF_ExclBackpack",  CF.ExcludePlayerBackpack == true)
		Interface.SaveBoolean("Artemis_CF_DimUnmatched",  CF.DimUnmatched == true)
	end
	if Interface.SaveNumber then
		Interface.SaveNumber("Artemis_CF_ActivePreset", CF.ActivePresetIdx)
	end
	if Interface.SaveString then
		for p = 1, CF.PRESET_COUNT do
			if CF.Presets[p] then
				Interface.SaveString("Artemis_CF_Preset_" .. tostring(p), SerializeRules(CF.Presets[p]))
			end
		end
	end
end

function CF.LoadSettings()
	if Interface and Interface.LoadBoolean then
		CF.Enabled               = Interface.LoadBoolean("Artemis_CF_Enabled", true)
		CF.ApplyToCorpse         = Interface.LoadBoolean("Artemis_CF_Corpse", true)
		CF.ApplyToWorldChest     = Interface.LoadBoolean("Artemis_CF_WorldChest", true)
		CF.ApplyToSubBags        = Interface.LoadBoolean("Artemis_CF_SubBags", false)
		CF.ExcludePlayerBackpack = Interface.LoadBoolean("Artemis_CF_ExclBackpack", true)
		CF.DimUnmatched          = Interface.LoadBoolean("Artemis_CF_DimUnmatched", true)
	end
	if Interface and Interface.LoadNumber then
		local p = tonumber(Interface.LoadNumber("Artemis_CF_ActivePreset", 1)) or 1
		CF.ActivePresetIdx = math.max(1, math.min(CF.PRESET_COUNT, math.floor(p)))
	end
	for p = 1, CF.PRESET_COUNT do
		local loaded = nil
		if Interface and Interface.LoadString then
			local raw = Interface.LoadString("Artemis_CF_Preset_" .. tostring(p), "")
			loaded = DeserializeRules(raw)
		end
		CF.Presets[p] = loaded or CF.BuildDefaultRules()
	end
	CF.Rules = CloneRuleList(CF.Presets[CF.ActivePresetIdx])
end

function CF.SwitchPreset(presetIdx)
	local p = math.max(1, math.min(CF.PRESET_COUNT, math.floor(tonumber(presetIdx) or 1)))
	CF.Presets[CF.ActivePresetIdx] = CloneRuleList(CF.Rules)
	CF.ActivePresetIdx = p
	CF.Rules = CloneRuleList(CF.Presets[p] or CF.BuildDefaultRules())
	CF.SelectedRuleIdx = math.max(1, math.min(#CF.Rules, CF.SelectedRuleIdx or 1))
	CF.SaveSettings()
	CF.BumpRevisionAndRefreshContainers()
	CF.RefreshWindowUI()
end

function CF.ResetCurrentPresetToDefault()
	CF.Rules = CF.BuildDefaultRules()
	CF.Presets[CF.ActivePresetIdx] = CloneRuleList(CF.Rules)
	CF.SelectedRuleIdx = 1
	CF.RulePage = 1
	CF.SaveSettings()
	CF.BumpRevisionAndRefreshContainers()
	CF.RefreshWindowUI()
end

function CF.ToggleDimUnmatched()
	CF.DimUnmatched = not CF.DimUnmatched
	CF.SaveSettings()
	if ContainerWindow and ContainerWindow.RefreshAllFilteredContainers then
		ContainerWindow.RefreshAllFilteredContainers()
	end
	CF.RefreshWindowUI()
	return CF.DimUnmatched
end

function CF.ToggleContainerOverride(containerId)
	containerId = tonumber(containerId) or 0
	if containerId == 0 then return end
	local cur = CF.ShouldFilterContainer(containerId)
	CF.ContainerOverrides[containerId] = (not cur)
	if ContainerWindow and ContainerWindow.RefreshAllFilteredContainers then
		ContainerWindow.RefreshAllFilteredContainers()
	end
	return CF.ContainerOverrides[containerId]
end

----------------------------------------------------------------
-- 4. OPL Cliloc TID Tables & Single-Pass Item Property Parser
----------------------------------------------------------------
local SKILL_TIDS = {
	[1060451] = true, [1060452] = true, [1060453] = true, [1060454] = true, [1060455] = true,
	[1063468] = true, [1063469] = true, [1063470] = true, [1063471] = true,
	[1063472] = true, [1063473] = true, [1063474] = true, [1063475] = true,
}

local METRIC_TID_MAP = {
	[1060486] = "ssi",     [1075629] = "ssi",
	[1060413] = "fc",
	[1060412] = "fcr",
	[1060433] = "lmc",
	[1060434] = "lrc",
	[1060415] = "hci",
	[1060408] = "dci",
	[1060401] = "di",      [1060402] = "di",
	[1060483] = "sdi",
	[1060436] = "luck",
	[1060484] = "stamina",
	[1060448] = "res_phys",
	[1060447] = "res_fire",
	[1060445] = "res_cold",
	[1060449] = "res_pois",
	[1060446] = "res_ener",
}

local WEAPON_HINT_TIDS = {
	[1061168] = true, [1061172] = true, [1061173] = true,
	[1061174] = true, [1061175] = true, [1112075] = true,
}

-- Base / Metadata OPL TIDs that do NOT count as Magic Item Properties (for 1..4 prop Imbuing checks)
local NON_MAGIC_PROP_TIDS = {
	[1050039] = true, [1072788] = true, [1072789] = true, -- Name / Weight
	[1060639] = true, [1061170] = true,                   -- Durability / Str Req
	[1061167] = true, [1061168] = true, [1061169] = true, -- Weapon Speed / Damage / Range
	[1061171] = true, [1061172] = true, [1061173] = true, -- 2-Handed / Skill Required
	[1061174] = true, [1061175] = true, [1112075] = true, -- Throwing
	[1061682] = true, [1038021] = true, [1155536] = true, -- Insured / Blessed / Shard Bound
	[1060636] = true, [1018303] = true, [1050043] = true, -- Exceptional / Crafted by
	[1080418] = true,                                     -- Imbued
	[1061078] = true, [1154693] = true,                   -- Artifact Rarity
	[1073489] = true, [1073490] = true, [1073491] = true, [1073492] = true,
	[1151478] = true, [1151479] = true, [1151480] = true, [1151481] = true,
	[1154777] = true, [1154778] = true, [1154779] = true, [1154780] = true,
	[1072376] = true, [1072377] = true, [1072378] = true, [1080240] = true, -- Set headers
	[1049644] = true, [1072241] = true, [1153099] = true, -- Brittle / Contents / Gargoyle
	[1075085] = true,                                     -- Elves only
}

-- Common ObjectTypes for Special Loot & Equipment Slots
local SCROLL_OBJTYPES = {
	[5360] = true, -- Power Scroll / Scroll of Transcendence / Pink Scroll (0x14F0)
}
local MAP_OBJTYPES = {
	[5355] = true, [5356] = true, -- Treasure Map / Dragon's Nest Map (0x14EB / 0x14EC)
	[5358] = true, [3624] = true, -- Message in a Bottle / SOS
}
local ACCESSORY_OBJTYPES = {
	[4234] = true, [7945] = true, [16913] = true, -- Rings (Gold / Silver / Gargish)
	[4230] = true, [7942] = true, [16914] = true, -- Bracelets (Gold / Silver / Gargish)
}
local TALISMAN_OBJTYPES = {
	[12120] = true, [12121] = true, [12122] = true, [12123] = true,
}

local STATIC_READY = false
local KW_RING_1, KW_RING_2, KW_BRAC_1, KW_BRAC_2
local KW_TALI_1, KW_TALI_2
local KW_PS_1, KW_PS_2, KW_TRANS_1, KW_TRANS_2, KW_PINK_1, KW_PINK_2
local KW_TMAP_1, KW_TMAP_2, KW_NESTMAP_1, KW_NESTMAP_2, KW_SOS_1, KW_SOS_2
local KW_DRAGON_EGG_1, KW_DRAGON_EGG_2, KW_UMBRA_1, KW_UMBRA_2, KW_HEART_1
local KW_SLAYER_1, KW_SLAYER_2
local KW_AF_LEG_JP, KW_AF_MAJ_JP, KW_AF_GRT_JP, KW_AF_MIN_JP
local KW_RARE_1, KW_RARE_2, KW_RARE_3

local function EnsureFilterWStrings()
	if STATIC_READY then return end
	STATIC_READY = true

	KW_RING_1 = W("指輪")
	KW_RING_2 = W("ring")
	KW_BRAC_1 = W("ブレスレット")
	KW_BRAC_2 = W("bracelet")
	KW_TALI_1 = W("タリスマン")
	KW_TALI_2 = W("talisman")

	KW_PS_1    = W("パワースクロール")
	KW_PS_2    = W("power scroll")
	KW_TRANS_1 = W("超越のスクロール")
	KW_TRANS_2 = W("scroll of transcendence")
	KW_PINK_1  = W("超越のチラシ")
	KW_PINK_2  = W("alacrity")

	KW_TMAP_1    = W("宝の地図")
	KW_TMAP_2    = W("treasure map")
	KW_NESTMAP_1 = W("竜の巣")
	KW_NESTMAP_2 = W("dragon's nest")
	KW_SOS_1     = W("救難信号")
	KW_SOS_2     = W("message in a bottle")

	KW_DRAGON_EGG_1 = W("ドラゴンの卵")
	KW_DRAGON_EGG_2 = W("dragon egg")
	KW_UMBRA_1      = W("アンブラスケイル")
	KW_UMBRA_2      = W("umbrascale")
	KW_HEART_1      = W("ドラゴンの心臓")

	KW_SLAYER_1 = W("特効")
	KW_SLAYER_2 = W("slayer")

	KW_AF_LEG_JP = W("伝説級")
	KW_AF_MAJ_JP = W("上級")
	KW_AF_GRT_JP = W("中級")
	KW_AF_MIN_JP = W("初級")

	KW_RARE_1 = W("盗み")
	KW_RARE_2 = W("artifact")
	KW_RARE_3 = W("レア")
end

local function ExtractSignedNumber(ws)
	if not ws then return nil end
	local s = S(ws)
	local m = string.match(s, "([%+%-]?%d+%.?%d*)")
	return m and tonumber(m) or nil
end

local function ContainsW(haystackLower, needle)
	if not haystackLower or not needle or needle == L"" then return false end
	return wstring.find(haystackLower, needle, 1, true) ~= nil
end

local function SafeUnregisterFilterOpl(objectId)
	if not CF.PendingRegOpl[objectId] then return end
	CF.PendingRegOpl[objectId] = nil
	if ItemProperties and ItemProperties.GetCurrentWindow and WindowData and WindowData.ItemProperties then
		-- Do not unregister if player is actively hovering this exact item for tooltip display
		if WindowData.ItemProperties.CurrentHover == objectId then
			return
		end
	end
	if WindowData and WindowData.ItemProperties and UnregisterWindowData then
		pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
	end
end

local function ParseItemPropertiesOnce(objectId, itemInfo)
	EnsureFilterWStrings()

	local propData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objectId]
	local props    = propData and propData.PropertiesList
	if type(props) ~= "table" or #props == 0 then
		return nil
	end

	local tidsList = propData.PropertiesTids
	local objType  = tonumber(itemInfo and itemInfo.objectType) or 0
	if objType == 0 and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId] then
		objType = tonumber(WindowData.ObjectInfo[objectId].objectType) or 0
	end

	local nameW = (itemInfo and itemInfo.name) or props[1] or L""
	local nameLower = wstring.lower(nameW)
	local linesLower = {}

	local parsed = {
		oplCount        = #props,
		lastSeen        = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0,
		objType         = objType,
		nameLower       = nameLower,
		linesLower      = linesLower,
		slot            = "other",
		isImbued        = false,
		isCrafted       = false,
		isExceptional   = false,
		isShardBound    = false,
		afRarity        = 0,
		dropGrade       = nil, -- "minor" | "greater" | "major" | "legendary"
		hasSlayer       = false,
		magicPropCount  = 0,
		isScrollLoot    = SCROLL_OBJTYPES[objType] == true,
		isMapOrNestLoot = false,
		isDragonEvent   = false,
		isStealableRare = false,
		stats = {
			skill_total  = 0,
			skill_single = 0,
			ssi          = 0,
			fc           = 0,
			fcr          = 0,
			lmc          = 0,
			lrc          = 0,
			hci          = 0,
			dci          = 0,
			di           = 0,
			sdi          = 0,
			luck         = 0,
			stamina      = 0,
			resist_total = 0,
			slayer       = 0,
		},
	}

	-- Initial slot guess by ObjectType & Name
	if ACCESSORY_OBJTYPES[objType] or ContainsW(nameLower, KW_RING_1) or ContainsW(nameLower, KW_RING_2)
		or ContainsW(nameLower, KW_BRAC_1) or ContainsW(nameLower, KW_BRAC_2) then
		parsed.slot = "accessory"
	elseif TALISMAN_OBJTYPES[objType] or ContainsW(nameLower, KW_TALI_1) or ContainsW(nameLower, KW_TALI_2) then
		parsed.slot = "talisman"
	end

	if MAP_OBJTYPES[objType] or ContainsW(nameLower, KW_TMAP_1) or ContainsW(nameLower, KW_TMAP_2)
		or ContainsW(nameLower, KW_NESTMAP_1) or ContainsW(nameLower, KW_NESTMAP_2)
		or ContainsW(nameLower, KW_SOS_1) or ContainsW(nameLower, KW_SOS_2) then
		parsed.isMapOrNestLoot = true
	end
	if ContainsW(nameLower, KW_PS_1) or ContainsW(nameLower, KW_PS_2)
		or ContainsW(nameLower, KW_TRANS_1) or ContainsW(nameLower, KW_TRANS_2)
		or ContainsW(nameLower, KW_PINK_1) or ContainsW(nameLower, KW_PINK_2) then
		parsed.isScrollLoot = true
	end
	if ContainsW(nameLower, KW_DRAGON_EGG_1) or ContainsW(nameLower, KW_DRAGON_EGG_2)
		or ContainsW(nameLower, KW_UMBRA_1) or ContainsW(nameLower, KW_UMBRA_2)
		or ContainsW(nameLower, KW_HEART_1) then
		parsed.isDragonEvent = true
	end

	local resistCount  = 0
	local hasWeaponTid = false

	for i = 1, #props do
		local lineW = props[i] or L""
		local lw    = wstring.lower(lineW)
		linesLower[i] = lw
		local tid   = tonumber(tidsList and tidsList[i]) or 0

		if tid == 1080418 then
			parsed.isImbued = true
		elseif tid == 1050043 then
			parsed.isCrafted = true
		elseif tid == 1060636 or tid == 1018303 then
			parsed.isExceptional = true
		elseif tid == 1155536 then
			parsed.isShardBound = true
		elseif tid == 1061078 or tid == 1154693 then
			parsed.afRarity = math.max(parsed.afRarity, ExtractSignedNumber(lineW) or 1)
		elseif tid == 1073492 or tid == 1151481 or tid == 1154780 then
			parsed.dropGrade = "legendary"
		elseif tid == 1073491 or tid == 1154779 then
			parsed.dropGrade = "major"
		elseif tid == 1073490 or tid == 1151479 or tid == 1151480 or tid == 1154778 then
			parsed.dropGrade = "greater"
		elseif tid == 1073489 or tid == 1151478 or tid == 1154777 then
			parsed.dropGrade = "minor"
		elseif WEAPON_HINT_TIDS[tid] then
			hasWeaponTid = true
		elseif SKILL_TIDS[tid] then
			local v = ExtractSignedNumber(lineW) or 0
			if v > 0 then
				parsed.stats.skill_total  = parsed.stats.skill_total + v
				parsed.stats.skill_single = math.max(parsed.stats.skill_single, v)
				parsed.magicPropCount     = parsed.magicPropCount + 1
			end
		elseif METRIC_TID_MAP[tid] then
			local mKey = METRIC_TID_MAP[tid]
			local v    = ExtractSignedNumber(lineW) or 0
			if string.sub(mKey, 1, 4) == "res_" then
				resistCount = resistCount + 1
				parsed.stats.resist_total = parsed.stats.resist_total + v
				if parsed.slot == "accessory" then
					parsed.magicPropCount = parsed.magicPropCount + 1
				end
			else
				parsed.stats[mKey] = (parsed.stats[mKey] or 0) + v
				parsed.magicPropCount = parsed.magicPropCount + 1
			end
		elseif tid == 1060479 or tid == 1070855 or ContainsW(lw, KW_SLAYER_1) or ContainsW(lw, KW_SLAYER_2) then
			parsed.hasSlayer    = true
			parsed.stats.slayer = 1
			parsed.magicPropCount = parsed.magicPropCount + 1
		elseif i > 1 and tid ~= 0 and not NON_MAGIC_PROP_TIDS[tid] then
			parsed.magicPropCount = parsed.magicPropCount + 1
		end

		-- Fallback JP text detection for Artifact Drop Grades & Dragon's Nest / Stealable rares
		if not parsed.dropGrade and i > 1 then
			if ContainsW(lw, KW_AF_LEG_JP) then
				parsed.dropGrade = "legendary"
			elseif ContainsW(lw, KW_AF_MAJ_JP) and ContainsW(lw, W("アーティファクト")) then
				parsed.dropGrade = "major"
			elseif ContainsW(lw, KW_AF_GRT_JP) and ContainsW(lw, W("アーティファクト")) then
				parsed.dropGrade = "greater"
			elseif ContainsW(lw, KW_AF_MIN_JP) and ContainsW(lw, W("アーティファクト")) then
				parsed.dropGrade = "minor"
			end
		end
		if not parsed.isMapOrNestLoot and (ContainsW(lw, KW_NESTMAP_1) or ContainsW(lw, KW_NESTMAP_2)) then
			parsed.isMapOrNestLoot = true
		end
		if not parsed.isDragonEvent and (ContainsW(lw, KW_UMBRA_1) or ContainsW(lw, KW_UMBRA_2) or ContainsW(lw, KW_DRAGON_EGG_1)) then
			parsed.isDragonEvent = true
		end
	end

	if parsed.slot == "other" then
		if hasWeaponTid then
			parsed.slot = "weapon"
		elseif resistCount >= 3 or parsed.stats.dci > 0 then
			parsed.slot = "armor_shield"
		end
	end

	-- Town / Dungeon Stealable Rare heuristic:
	-- Items with Artifact Rarity >= 1, OR non-equipment decorative items carrying "レア" / "盗み" / Rare Hue + Weight
	if parsed.afRarity >= 1 then
		parsed.isStealableRare = true
	elseif parsed.slot == "other" and not parsed.isScrollLoot and not parsed.isMapOrNestLoot then
		local hue = itemInfo and itemInfo.hue
		local hasCustomHue = type(hue) == "table" and ((tonumber(hue.r) or 0) > 0 or (tonumber(hue.g) or 0) > 0 or (tonumber(hue.b) or 0) > 0)
		for i = 1, #linesLower do
			if ContainsW(linesLower[i], KW_RARE_1) or ContainsW(linesLower[i], KW_RARE_2) or ContainsW(linesLower[i], KW_RARE_3) then
				parsed.isStealableRare = true
				break
			end
		end
		if not parsed.isStealableRare and hasCustomHue and #props <= 3 and objType ~= 3821 then
			-- Colored decorative town container spawn (excluding gold coins 3821)
			parsed.isStealableRare = true
		end
	end

	CF.ParsedCache[objectId] = parsed
	return parsed
end

----------------------------------------------------------------
-- 5. Rule Matcher & Container Scope Gate
----------------------------------------------------------------
local function GetRuleKeywordTokens(rule)
	if rule._kwTokens ~= nil then
		return rule._kwTokens or nil
	end
	local raw = tostring(rule.keywords or "")
	if raw == "" then
		rule._kwTokens = false
		return nil
	end
	local tokens = {}
	for tok in string.gmatch(raw, "([^,|%s]+)") do
		if tok ~= "" then
			tokens[#tokens + 1] = wstring.lower(W(tok))
		end
	end
	rule._kwTokens = (#tokens > 0) and tokens or false
	return (#tokens > 0) and tokens or nil
end

local function MatchesSingleRule(rule, p)
	if not rule or not rule.enabled then
		return false
	end
	if rule.excludeImbued and p.isImbued then
		return false
	end
	if rule.excludeCrafted and p.isCrafted then
		return false
	end
	if rule.excludeShardBound and p.isShardBound then
		return false
	end

	local kind = rule.kind or "stat_threshold"
	if kind ~= "keyword" and kind ~= "special_loot" then
		if rule.slot and rule.slot ~= "any" and p.slot ~= rule.slot then
			return false
		end
	end

	if kind == "keyword" then
		local tokens = GetRuleKeywordTokens(rule)
		if not tokens then return false end
		for t = 1, #tokens do
			local kw = tokens[t]
			if ContainsW(p.nameLower, kw) then
				return true
			end
			for l = 1, #p.linesLower do
				if ContainsW(p.linesLower[l], kw) then
					return true
				end
			end
		end
		return false

	elseif kind == "artifact" then
		local sub = rule.sub or "fixed_af"
		if sub == "fixed_af" then
			return p.afRarity >= math.max(1, tonumber(rule.minVal) or 1)
		else
			return p.dropGrade == sub
		end

	elseif kind == "special_loot" then
		local sub = rule.sub or "scrolls"
		if sub == "scrolls" then
			return p.isScrollLoot == true
		elseif sub == "maps_nest" then
			return p.isMapOrNestLoot == true
		elseif sub == "dragon_event" then
			return p.isDragonEvent == true
		elseif sub == "stealable_rare" then
			return p.isStealableRare == true
		end
		return false

	elseif kind == "exceptional" then
		return p.isExceptional == true

	else -- "stat_threshold"
		local maxP = tonumber(rule.maxProps) or 0
		if maxP > 0 and p.magicPropCount > maxP then
			return false
		end
		local metric = rule.metric or "skill_total"
		if metric == "slayer" then
			return p.hasSlayer == true
		end
		local val = tonumber(p.stats[metric]) or 0
		return val >= (tonumber(rule.minVal) or 1)
	end
end

function CF.ShouldFilterContainer(containerId)
	containerId = tonumber(containerId) or 0
	if containerId == 0 then return false end

	-- Per-container runtime override takes highest precedence
	if CF.ContainerOverrides[containerId] ~= nil then
		return CF.ContainerOverrides[containerId] == true
	end

	if not CF.Enabled then
		return false
	end

	-- Always exclude Primary Player Backpack & Bank Box unless explicitly overridden
	if ContainerWindow and ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(containerId) then
		if CF.ExcludePlayerBackpack then
			return false
		end
	end
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BANK then
		local bankSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BANK]
		if bankSlot and bankSlot.objectId == containerId then
			return false
		end
	end

	local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[containerId]
	if cData and cData.isCorpse then
		return CF.ApplyToCorpse == true
	end

	-- Distinguish player-carried sub-bags vs ground/world containers (Treasure Chests, DH, Dragon's Nest, Town boxes)
	local carriedByPlayer = (DoesPlayerHaveItem and DoesPlayerHaveItem(containerId) == true) or false
	if carriedByPlayer then
		return CF.ApplyToSubBags == true
	end
	return CF.ApplyToWorldChest == true
end

local function EnqueueItemOpl(containerId, objectId)
	if not objectId or objectId == 0 then return end
	if CF.OplQueueMap[objectId] then
		CF.OplQueueMap[objectId] = containerId
		return
	end
	CF.OplQueueMap[objectId] = containerId
	CF.OplQueueTail = CF.OplQueueTail + 1
	CF.OplQueueList[CF.OplQueueTail] = objectId
end

function CF.EvaluateSlot(containerId, objectId, itemInfo)
	if not objectId or objectId == 0 or not CF.ShouldFilterContainer(containerId) then
		return nil
	end

	local propData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objectId]
	local oplCount = (propData and propData.PropertiesList and #propData.PropertiesList) or 0

	local cached = CF.EvalCache[objectId]
	if cached and cached.rev == CF.ConfigRevision and (oplCount == 0 or cached.oplCount == oplCount) then
		return cached
	end

	local parsed = CF.ParsedCache[objectId]
	if oplCount > 0 and (not parsed or parsed.oplCount ~= oplCount) then
		parsed = ParseItemPropertiesOnce(objectId, itemInfo)
		SafeUnregisterFilterOpl(objectId)
	end

	if not parsed then
		EnqueueItemOpl(containerId, objectId)
		return {
			rev      = CF.ConfigRevision,
			oplCount = 0,
			pending  = true,
			matched  = false,
		}
	end

	parsed.lastSeen = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0

	for i = 1, #CF.Rules do
		local rule = CF.Rules[i]
		if MatchesSingleRule(rule, parsed) then
			local col = CF.GetPaletteColor(rule.colorIdx)
			if not rule._badgeW then
				local bStr = tostring(rule.badge or "")
				if bStr == "" then bStr = "★" end
				rule._badgeW = W(bStr)
			end
			local res = {
				rev         = CF.ConfigRevision,
				oplCount    = parsed.oplCount,
				pending     = false,
				matched     = true,
				r           = col.r,
				g           = col.g,
				b           = col.b,
				badgeW      = rule._badgeW,
				ruleIdx     = i,
				ruleSummary = CF.FormatRuleSummary(rule),
			}
			CF.EvalCache[objectId] = res
			return res
		end
	end

	local miss = {
		rev      = CF.ConfigRevision,
		oplCount = parsed.oplCount,
		pending  = false,
		matched  = false,
	}
	CF.EvalCache[objectId] = miss
	return miss
end

----------------------------------------------------------------
-- 6. Throttled Zero-Leak Async OPL Queue & Periodic TTL Sweep
----------------------------------------------------------------
function CF.ProcessOplQueue()
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0

	-- 1. Check any registered pending OPL items that just arrived from C++
	local anyPending = false
	for oid, expAt in pairs(CF.PendingRegOpl) do
		anyPending = true
		local propData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid]
		if propData and propData.PropertiesList and #propData.PropertiesList > 0 then
			local cid = CF.OplQueueMap[oid]
			CF.OplQueueMap[oid] = nil
			local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
			ParseItemPropertiesOnce(oid, objInfo)
			CF.EvalCache[oid] = nil
			SafeUnregisterFilterOpl(oid)
			if cid and cid ~= 0 then
				CF.DirtyContainers[cid] = true
			end
		elseif now > expAt then
			CF.OplQueueMap[oid] = nil
			SafeUnregisterFilterOpl(oid)
		end
	end

	-- 2. Register up to 8 new queued items per 50ms FastTick (zero stutter on 125-item chests)
	local budget = 8
	while budget > 0 and CF.OplQueueHead <= CF.OplQueueTail do
		local oid = CF.OplQueueList[CF.OplQueueHead]
		CF.OplQueueList[CF.OplQueueHead] = nil
		CF.OplQueueHead = CF.OplQueueHead + 1

		local cid = oid and CF.OplQueueMap[oid]
		if oid and cid then
			local propData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid]
			if propData and propData.PropertiesList and #propData.PropertiesList > 0 then
				CF.OplQueueMap[oid] = nil
				local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
				ParseItemPropertiesOnce(oid, objInfo)
				CF.EvalCache[oid] = nil
				CF.DirtyContainers[cid] = true
			elseif not CF.PendingRegOpl[oid] and WindowData and WindowData.ItemProperties and RegisterWindowData then
				local ok = pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
				if ok then
					CF.PendingRegOpl[oid] = now + 2.5
					anyPending = true
					budget = budget - 1
				else
					CF.OplQueueMap[oid] = nil
				end
			end
		end
	end

	if CF.OplQueueHead > CF.OplQueueTail then
		CF.OplQueueHead = 1
		CF.OplQueueTail = 0
	end

	-- 3. Batch-refresh only containers whose newly parsed items completed this tick
	for cid, _ in pairs(CF.DirtyContainers) do
		CF.DirtyContainers[cid] = nil
		if ContainerWindow and ContainerWindow.RefreshContainerFilterVisuals then
			ContainerWindow.RefreshContainerFilterVisuals(cid)
		end
	end
end

function CF.SweepStaleCaches()
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	if (now - (CF.LastSweepTime or 0)) < 10.0 then
		return
	end
	CF.LastSweepTime = now

	for oid, p in pairs(CF.ParsedCache) do
		if (IsValidObject and not IsValidObject(oid)) or (now - (p.lastSeen or 0)) > 180.0 then
			CF.ParsedCache[oid] = nil
			CF.EvalCache[oid]   = nil
			SafeUnregisterFilterOpl(oid)
		end
	end
	for cid, _ in pairs(CF.ContainerOverrides) do
		if not DoesWindowNameExist("ContainerWindow_" .. tostring(cid)) then
			CF.ContainerOverrides[cid] = nil
		end
	end
end

----------------------------------------------------------------
-- 7. Settings Window UI & 256-Color Picker (Pooled 8 Rows)
----------------------------------------------------------------
CF.WIN_NAME     = "ArtemisContainerFilterWindow"
CF.PAL_WIN_NAME = "ArtemisContainerFilterPaletteWindow"
CF.ROWS_PER_PAGE = 8
CF.RulePage      = 1
CF.SelectedRuleIdx = 1
CF.WindowScale   = 0.90
CF.UIControls    = nil
CF.PaletteCells  = nil

local function SetBtnColors(btnName, bgCol, bdrCol, txtCol, txtStr)
	local UI = Artemis and Artemis.UI
	if not UI or not btnName or not DoesWindowNameExist(btnName) then return end
	local meta = UI.Buttons and UI.Buttons[btnName]
	if meta then
		if bgCol then meta.bg = bgCol; meta.hasCustomBg = true end
		if bdrCol then meta.border = bdrCol; meta.hasCustomBorder = true end
		if txtCol then meta.textColor = txtCol end
	end
	if bgCol then UI.ApplyStyle(btnName .. "BG", bgCol) end
	if bdrCol then UI.ApplyStyle(btnName .. "Border", bdrCol) end
	if txtStr ~= nil then
		UI.SetButtonText(btnName, txtStr, txtCol)
	elseif txtCol and DoesWindowNameExist(btnName .. "Label") then
		LabelSetTextColor(btnName .. "Label", txtCol.r or 240, txtCol.g or 245, txtCol.b or 255)
	end
end

local function SetCardColors(cardName, bgCol, bdrCol)
	local UI = Artemis and Artemis.UI
	if not UI or not cardName or not DoesWindowNameExist(cardName) then return end
	local meta = UI.Cards and UI.Cards[cardName]
	if meta then
		if bgCol then meta.bg = bgCol; meta.hasCustomBg = true end
		if bdrCol then meta.border = bdrCol; meta.hasCustomBorder = true end
	end
	if bgCol then UI.ApplyStyle(cardName .. "BG", bgCol) end
	if bdrCol then UI.ApplyStyle(cardName .. "Border", bdrCol) end
end

local function StyleTogglePill(btnName, active, activeCol, labelText)
	if active then
		local c = activeCol or { r = 36, g = 132, b = 168, a = 0.95 }
		local bdr = {
			r = math.min(255, (c.r or 36) + 55),
			g = math.min(255, (c.g or 132) + 55),
			b = math.min(255, (c.b or 168) + 55),
			a = 1.0,
		}
		SetBtnColors(btnName, c, bdr, { r = 255, g = 255, b = 255 }, labelText)
	else
		SetBtnColors(btnName,
			{ r = 24, g = 30, b = 42, a = 0.92 },
			{ r = 56, g = 70, b = 94, a = 0.90 },
			{ r = 152, g = 166, b = 186 },
			labelText
		)
	end
end

function CF.OpenColorPalette(targetRuleIdx)
	local UI = Artemis and Artemis.UI
	if not UI then return end
	CF.SelectedRuleIdx = targetRuleIdx or CF.SelectedRuleIdx or 1

	if not DoesWindowNameExist(CF.PAL_WIN_NAME) then
		local palW, palH = 356, 396
		local pWin = UI.CreateWindow(CF.PAL_WIN_NAME, {
			width   = palW,
			height  = palH,
			x       = 340,
			y       = 200,
			movable = true,
			visible = false,
			scale   = CF.WindowScale or 0.90,
			bg      = { r = 12, g = 16, b = 24, a = 0.98 },
			border  = { r = 82, g = 168, b = 224, a = 0.96 },
			accent  = { r = 56, g = 189, b = 248, a = 1.0 },
		})
		UI.CreateCard(pWin, pWin .. "_Hdr", {
			x = 2, y = 4, width = palW - 4, height = 28,
			bg = { r = 20, g = 30, b = 46, a = 0.98 },
			border = { r = 42, g = 60, b = 88, a = 0.90 },
		})
		UI.CreateLabel(pWin, pWin .. "_Title", {
			text = "枠ハイライト色の選択 (256色)",
			x = 12, y = 9, width = palW - 50, height = 20,
			fontScale = 0.80, color = { r = 245, g = 212, b = 110 },
		})
		UI.CreateButton(pWin, pWin .. "_Close", {
			text = "X", x = palW - 30, y = 7, width = 22, height = 20,
			style = "danger", fontScale = 0.78,
			onClick = function() WindowSetShowing(CF.PAL_WIN_NAME, false) end,
		})

		CF.PaletteCells = {}
		local cellSz = 18
		local step   = 20
		local ox, oy = 18, 42
		for idx = 1, 256 do
			local col0 = (idx - 1) % 16
			local row0 = math.floor((idx - 1) / 16)
			local c = CF.GetPaletteColor(idx)
			local cIdx = idx
			local cell = UI.CreateButton(pWin, pWin .. "_C" .. idx, {
				text      = "",
				x         = ox + col0 * step,
				y         = oy + row0 * step,
				width     = cellSz,
				height    = cellSz,
				bg        = { r = c.r, g = c.g, b = c.b, a = 1.0 },
				border    = { r = 24, g = 28, b = 36, a = 0.95 },
				hoverBg   = { r = c.r, g = c.g, b = c.b, a = 1.0 },
				onClick   = function()
					local rule = CF.Rules[CF.SelectedRuleIdx]
					if rule then
						rule.colorIdx = cIdx
						CF.SaveSettings()
						CF.BumpRevisionAndRefreshContainers()
						CF.RefreshWindowUI()
					end
					WindowSetShowing(CF.PAL_WIN_NAME, false)
				end,
			})
			CF.PaletteCells[idx] = cell
		end
		UI.CreateLabel(pWin, pWin .. "_Hint", {
			text = "クリックすると選択中ルールの枠色・バッジ色に即時反映されます",
			x = 12, y = 368, width = palW - 24, height = 18,
			align = "center", fontScale = 0.72, color = { r = 176, g = 192, b = 214 },
		})
	end

	UI.SetWindowScale(CF.PAL_WIN_NAME, CF.WindowScale or 0.90, true)
	WindowSetShowing(CF.PAL_WIN_NAME, true)
end

local function CycleListId(list, curId, delta)
	local _, idx = LookupLabel(list, curId)
	local nextIdx = ((idx - 1 + delta) % #list) + 1
	return list[nextIdx].id
end

local function EnsureSettingsWindow()
	if CF.UIControls and DoesWindowNameExist(CF.WIN_NAME) then
		return true
	end
	local UI = Artemis and Artemis.UI
	if not UI then return false end

	local W_TOTAL, H_TOTAL = 780, 568
	local win = UI.CreateWindow(CF.WIN_NAME, {
		width   = W_TOTAL,
		height  = H_TOTAL,
		x       = 160,
		y       = 120,
		movable = true,
		visible = false,
		scale   = CF.WindowScale or 0.90,
		bg      = { r = 12, g = 16, b = 24, a = 0.96 },
		border  = { r = 68, g = 148, b = 212, a = 0.95 },
		accent  = { r = 56, g = 189, b = 248, a = 1.0 },
	})

	local ui = { win = win, presetBtns = {}, scaleBtns = {}, rows = {} }
	CF.UIControls = ui

	-- Custom Window Title Header Bar + Scale Pills + [X] Close Button
	UI.CreateCard(win, win .. "_Hdr", {
		x = 2, y = 4, width = W_TOTAL - 4, height = 28,
		bg = { r = 18, g = 28, b = 44, a = 0.98 },
		border = { r = 42, g = 62, b = 90, a = 0.90 },
	})
	UI.CreateLabel(win, win .. "_HdrTitle", {
		text = "コンテナ・戦利品フィルター設定 (Ctrl+Shift 空箱除外 ＆ コンテナ内抽出)",
		x = 12, y = 9, width = W_TOTAL - 210, height = 20,
		fontScale = 0.80, color = { r = 245, g = 212, b = 104 },
	})

	local scales = { { pct = 80, s = 0.80 }, { pct = 90, s = 0.90 }, { pct = 100, s = 1.00 } }
	for i = 1, #scales do
		local sc = scales[i]
		ui.scaleBtns[i] = UI.CreateButton(win, win .. "_Sc" .. sc.pct, {
			text = tostring(sc.pct) .. "%",
			x = W_TOTAL - 172 + (i - 1) * 44, y = 7, width = 40, height = 20,
			fontScale = 0.72,
			onClick = function()
				CF.WindowScale = sc.s
				UI.SetWindowScale(CF.WIN_NAME, sc.s, true)
				if DoesWindowNameExist(CF.PAL_WIN_NAME) then
					UI.SetWindowScale(CF.PAL_WIN_NAME, sc.s, true)
				end
				CF.RefreshWindowUI()
			end,
		})
	end

	UI.CreateButton(win, win .. "_CloseBtn", {
		text = "X", x = W_TOTAL - 32, y = 7, width = 24, height = 20,
		style = "danger", fontScale = 0.78,
		onClick = function() CF.CloseWindow() end,
	})

	-- Top Bar: Preset Switcher + Reset + Global Scope Toggles + Ctrl+Shift Empty-Box Mode
	UI.CreateCard(win, win .. "_TopBar", {
		x = 10, y = 36, width = W_TOTAL - 20, height = 74,
		bg = { r = 18, g = 24, b = 36, a = 0.92 },
		border = { r = 42, g = 58, b = 82, a = 0.85 },
	})
	UI.CreateLabel(win, win .. "_PreLbl", {
		text = "プリセット:", x = 20, y = 44, width = 82, height = 20,
		fontScale = 0.76, color = { r = 196, g = 212, b = 236 },
	})
	for p = 1, CF.PRESET_COUNT do
		local pIdx = p
		ui.presetBtns[p] = UI.CreateButton(win, win .. "_Pre" .. p, {
			text = "プリセット " .. p,
			x = 104 + (p - 1) * 108, y = 41, width = 102, height = 24,
			fontScale = 0.76,
			onClick = function() CF.SwitchPreset(pIdx) end,
		})
	end

	ui.btnResetPreset = UI.CreateButton(win, win .. "_ResetDef", {
		text = "初期プリセットに戻す",
		x = W_TOTAL - 188, y = 41, width = 170, height = 24,
		style = "danger", fontScale = 0.74,
		tooltip = "選択中のプリセットを12項目の標準プリセット(狩り・トレハン・竜の巣・盗み)へ初期化します",
		onClick = function() CF.ResetCurrentPresetToDefault() end,
	})

	ui.btnMaster = UI.CreateButton(win, win .. "_Master", {
		text = "全体: ON", x = 20, y = 74, width = 92, height = 26, fontScale = 0.75,
		onClick = function()
			CF.Enabled = not CF.Enabled
			CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
		end,
	})
	ui.btnCorpse = UI.CreateButton(win, win .. "_ScopeCorpse", {
		text = "死体: ON", x = 118, y = 74, width = 92, height = 26, fontScale = 0.74,
		onClick = function()
			CF.ApplyToCorpse = not CF.ApplyToCorpse
			CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
		end,
	})
	ui.btnWorldChest = UI.CreateButton(win, win .. "_ScopeChest", {
		text = "宝箱・竜の巣・街箱: ON", x = 216, y = 74, width = 166, height = 26, fontScale = 0.74,
		onClick = function()
			CF.ApplyToWorldChest = not CF.ApplyToWorldChest
			CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
		end,
	})
	ui.btnSubBag = UI.CreateButton(win, win .. "_ScopeBag", {
		text = "サブ袋: OFF", x = 388, y = 74, width = 96, height = 26, fontScale = 0.74,
		onClick = function()
			CF.ApplyToSubBags = not CF.ApplyToSubBags
			CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
		end,
	})
	ui.btnDim = UI.CreateButton(win, win .. "_DimBtn", {
		text = "条件外を減光: ON", x = 490, y = 74, width = 128, height = 26, fontScale = 0.74,
		onClick = function() CF.ToggleDimUnmatched() end,
	})
	ui.btnEmptyBox = UI.CreateButton(win, win .. "_EmptyMode", {
		text = "空箱: 非表示", x = 624, y = 74, width = 136, height = 26, fontScale = 0.73,
		tooltip = "Ctrl+Shift時の空箱 (0 Items確定コンテナ) の表示方式を切り替えます",
		onClick = function()
			if ObjectHandleWindow and ObjectHandleWindow.GetEmptyContainerMode and ObjectHandleWindow.SetEmptyContainerMode then
				local cur = ObjectHandleWindow.GetEmptyContainerMode()
				local nxt = (cur == "hide" and "dim") or (cur == "dim" and "normal") or "hide"
				ObjectHandleWindow.SetEmptyContainerMode(nxt)
			end
			CF.RefreshWindowUI()
		end,
	})

	-- Left Pane: Priority Rule List (Pooled 8 rows)
	local LX, LY, LW, LH = 10, 118, 426, 440
	UI.CreateCard(win, win .. "_LeftPane", {
		x = LX, y = LY, width = LW, height = LH,
		bg = { r = 15, g = 20, b = 30, a = 0.94 },
		border = { r = 42, g = 56, b = 78, a = 0.85 },
	})
	UI.CreateLabel(win, win .. "_LeftHdr", {
		text = "優先度順ルール一覧 (上にある条件ほど優先適用)",
		x = LX + 10, y = LY + 8, width = 300, height = 20,
		fontScale = 0.75, color = { r = 152, g = 212, b = 255 },
	})
	ui.btnAddRule = UI.CreateButton(win, win .. "_AddRule", {
		text = "＋ ルール追加", x = LX + LW - 114, y = LY + 5, width = 106, height = 24,
		style = "success", fontScale = 0.74,
		onClick = function()
			if #CF.Rules >= CF.MAX_RULES then return end
			local insertPos = math.min(#CF.Rules + 1, (CF.SelectedRuleIdx or #CF.Rules) + 1)
			table.insert(CF.Rules, insertPos, CloneRule({
				enabled = true, kind = "stat_threshold", slot = "accessory", metric = "skill_total",
				minVal = 35, maxProps = 0, excludeImbued = false, badge = "NEW", colorIdx = 162,
			}))
			CF.SelectedRuleIdx = insertPos
			CF.RulePage = math.floor((insertPos - 1) / CF.ROWS_PER_PAGE) + 1
			CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
		end,
	})

	for r = 1, CF.ROWS_PER_PAGE do
		local rowY    = LY + 34 + (r - 1) * 46
		local slotIdx = r
		local rPrefix = win .. "_Row" .. r
		local rowBg = UI.CreateCard(win, rPrefix .. "_Bg", {
			x = LX + 6, y = rowY, width = LW - 12, height = 42,
			bg = { r = 22, g = 28, b = 42, a = 0.92 },
			border = { r = 46, g = 58, b = 82, a = 0.85 },
		})
		local btnToggle = UI.CreateButton(win, rPrefix .. "_On", {
			text = "ON", x = LX + 12, y = rowY + 8, width = 40, height = 26, fontScale = 0.72,
			onClick = function()
				local idx = (CF.RulePage - 1) * CF.ROWS_PER_PAGE + slotIdx
				local rule = CF.Rules[idx]
				if rule then
					rule.enabled = not rule.enabled
					CF.SelectedRuleIdx = idx
					CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
				end
			end,
		})
		local btnSwatch = UI.CreateButton(win, rPrefix .. "_Col", {
			text = "", x = LX + 56, y = rowY + 8, width = 26, height = 26,
			tooltip = "クリックして256色パレットから枠色を変更",
			onClick = function()
				local idx = (CF.RulePage - 1) * CF.ROWS_PER_PAGE + slotIdx
				if CF.Rules[idx] then CF.OpenColorPalette(idx) end
			end,
		})
		local btnSelect = UI.CreateButton(win, rPrefix .. "_Sel", {
			text = "", x = LX + 86, y = rowY + 5, width = 248, height = 32,
			fontScale = 0.71, align = "left",
			bg = { r = 26, g = 34, b = 50, a = 0.65 },
			onClick = function()
				local idx = (CF.RulePage - 1) * CF.ROWS_PER_PAGE + slotIdx
				if CF.Rules[idx] then
					CF.SelectedRuleIdx = idx
					CF.RefreshWindowUI()
				end
			end,
		})
		local btnUp = UI.CreateButton(win, rPrefix .. "_Up", {
			text = "▲", x = LX + 338, y = rowY + 8, width = 24, height = 26, fontScale = 0.70,
			onClick = function()
				local idx = (CF.RulePage - 1) * CF.ROWS_PER_PAGE + slotIdx
				if idx > 1 and CF.Rules[idx] then
					CF.Rules[idx], CF.Rules[idx - 1] = CF.Rules[idx - 1], CF.Rules[idx]
					CF.SelectedRuleIdx = idx - 1
					CF.RulePage = math.floor((CF.SelectedRuleIdx - 1) / CF.ROWS_PER_PAGE) + 1
					CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
				end
			end,
		})
		local btnDn = UI.CreateButton(win, rPrefix .. "_Dn", {
			text = "▼", x = LX + 364, y = rowY + 8, width = 24, height = 26, fontScale = 0.70,
			onClick = function()
				local idx = (CF.RulePage - 1) * CF.ROWS_PER_PAGE + slotIdx
				if idx < #CF.Rules and CF.Rules[idx] then
					CF.Rules[idx], CF.Rules[idx + 1] = CF.Rules[idx + 1], CF.Rules[idx]
					CF.SelectedRuleIdx = idx + 1
					CF.RulePage = math.floor((CF.SelectedRuleIdx - 1) / CF.ROWS_PER_PAGE) + 1
					CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
				end
			end,
		})
		local btnDel = UI.CreateButton(win, rPrefix .. "_Del", {
			text = "×", x = LX + 392, y = rowY + 8, width = 24, height = 26,
			style = "danger", fontScale = 0.74,
			onClick = function()
				local idx = (CF.RulePage - 1) * CF.ROWS_PER_PAGE + slotIdx
				if #CF.Rules > 1 and CF.Rules[idx] then
					table.remove(CF.Rules, idx)
					CF.SelectedRuleIdx = math.max(1, math.min(#CF.Rules, idx))
					local maxPg = math.max(1, math.ceil(#CF.Rules / CF.ROWS_PER_PAGE))
					if CF.RulePage > maxPg then CF.RulePage = maxPg end
					CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
				end
			end,
		})

		ui.rows[r] = {
			bg = rowBg, btnToggle = btnToggle, btnSwatch = btnSwatch,
			btnSelect = btnSelect, btnUp = btnUp, btnDn = btnDn, btnDel = btnDel,
		}
	end

	-- Pager at bottom of Left Pane
	ui.btnPrevPg = UI.CreateButton(win, win .. "_PrevPg", {
		text = "◀ 前ページ", x = LX + 12, y = LY + LH - 32, width = 96, height = 24, fontScale = 0.73,
		onClick = function()
			if CF.RulePage > 1 then CF.RulePage = CF.RulePage - 1; CF.RefreshWindowUI() end
		end,
	})
	ui.lblPage = UI.CreateLabel(win, win .. "_PgLbl", {
		text = "1 / 2", x = LX + 120, y = LY + LH - 29, width = 180, height = 20,
		align = "center", fontScale = 0.75, color = { r = 196, g = 212, b = 232 },
	})
	ui.btnNextPg = UI.CreateButton(win, win .. "_NextPg", {
		text = "次ページ ▶", x = LX + LW - 108, y = LY + LH - 32, width = 96, height = 24, fontScale = 0.73,
		onClick = function()
			local maxPg = math.max(1, math.ceil(#CF.Rules / CF.ROWS_PER_PAGE))
			if CF.RulePage < maxPg then CF.RulePage = CF.RulePage + 1; CF.RefreshWindowUI() end
		end,
	})

	-- Right Pane: Selected Rule Live Editor
	local RX, RY, RW, RH = 444, 118, 326, 440
	UI.CreateCard(win, win .. "_RightPane", {
		x = RX, y = RY, width = RW, height = RH,
		bg = { r = 16, g = 22, b = 34, a = 0.95 },
		border = { r = 56, g = 112, b = 168, a = 0.90 },
	})
	ui.lblEditTitle = UI.CreateLabel(win, win .. "_EditHdr", {
		text = "選択ルールの詳細編集 (#1)",
		x = RX + 12, y = RY + 8, width = RW - 24, height = 22,
		fontScale = 0.78, color = { r = 255, g = 222, b = 128 },
	})

	-- 1) Rule Kind Selector
	UI.CreateLabel(win, win .. "_KindCap", {
		text = "条件タイプ:", x = RX + 12, y = RY + 39, width = 90, height = 20,
		fontScale = 0.73, color = { r = 178, g = 194, b = 216 },
	})
	local function StepKind(delta)
		local r = CF.Rules[CF.SelectedRuleIdx]
		if r then
			r.kind = CycleListId(CF.RULE_KINDS, r.kind, delta)
			CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
		end
	end
	ui.btnKindPrev = UI.CreateButton(win, win .. "_KindP", { text = "◀", x = RX + 102, y = RY + 35, width = 28, height = 26, fontScale = 0.73, onClick = function() StepKind(-1) end })
	ui.btnKindVal  = UI.CreateButton(win, win .. "_KindV", { text = "",  x = RX + 132, y = RY + 35, width = 152, height = 26, fontScale = 0.73, onClick = function() StepKind(1)  end })
	ui.btnKindNext = UI.CreateButton(win, win .. "_KindN", { text = "▶", x = RX + 286, y = RY + 35, width = 28, height = 26, fontScale = 0.73, onClick = function() StepKind(1)  end })

	-- 2) Target Slot Selector
	UI.CreateLabel(win, win .. "_SlotCap", {
		text = "対象部位:", x = RX + 12, y = RY + 73, width = 90, height = 20,
		fontScale = 0.73, color = { r = 178, g = 194, b = 216 },
	})
	local function StepSlot(delta)
		local r = CF.Rules[CF.SelectedRuleIdx]
		if r then
			r.slot = CycleListId(CF.SLOTS, r.slot, delta)
			CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
		end
	end
	ui.btnSlotPrev = UI.CreateButton(win, win .. "_SlotP", { text = "◀", x = RX + 102, y = RY + 69, width = 28, height = 26, fontScale = 0.73, onClick = function() StepSlot(-1) end })
	ui.btnSlotVal  = UI.CreateButton(win, win .. "_SlotV", { text = "",  x = RX + 132, y = RY + 69, width = 152, height = 26, fontScale = 0.73, onClick = function() StepSlot(1)  end })
	ui.btnSlotNext = UI.CreateButton(win, win .. "_SlotN", { text = "▶", x = RX + 286, y = RY + 69, width = 28, height = 26, fontScale = 0.73, onClick = function() StepSlot(1)  end })

	-- 3) Primary Metric / Subtype Selector
	ui.lblMetricCap = UI.CreateLabel(win, win .. "_MetCap", {
		text = "判定項目:", x = RX + 12, y = RY + 107, width = 90, height = 20,
		fontScale = 0.73, color = { r = 178, g = 194, b = 216 },
	})
	local function StepMetricOrSub(delta)
		local r = CF.Rules[CF.SelectedRuleIdx]
		if not r then return end
		if r.kind == "artifact" then
			r.sub = CycleListId(CF.ARTIFACT_SUBS, r.sub, delta)
		elseif r.kind == "special_loot" then
			r.sub = CycleListId(CF.SPECIAL_SUBS, r.sub, delta)
		elseif r.kind == "stat_threshold" then
			r.metric = CycleListId(CF.METRICS, r.metric, delta)
			for i = 1, #CF.METRICS do
				if CF.METRICS[i].id == r.metric then
					r.minVal = CF.METRICS[i].defVal or r.minVal
					break
				end
			end
		end
		CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
	end
	ui.btnMetPrev = UI.CreateButton(win, win .. "_MetP", { text = "◀", x = RX + 102, y = RY + 103, width = 28, height = 26, fontScale = 0.73, onClick = function() StepMetricOrSub(-1) end })
	ui.btnMetVal  = UI.CreateButton(win, win .. "_MetV", { text = "",  x = RX + 132, y = RY + 103, width = 152, height = 26, fontScale = 0.71, onClick = function() StepMetricOrSub(1)  end })
	ui.btnMetNext = UI.CreateButton(win, win .. "_MetN", { text = "▶", x = RX + 286, y = RY + 103, width = 28, height = 26, fontScale = 0.73, onClick = function() StepMetricOrSub(1)  end })

	-- 4) Numeric Threshold Stepper
	UI.CreateLabel(win, win .. "_ValCap", {
		text = "しきい値 (>=", x = RX + 12, y = RY + 143, width = 92, height = 20,
		fontScale = 0.73, color = { r = 178, g = 194, b = 216 },
	})
	local function AdjustMinVal(delta)
		local r = CF.Rules[CF.SelectedRuleIdx]
		if not r then return end
		r.minVal = math.max(0, math.min(999, (tonumber(r.minVal) or 1) + delta))
		CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
	end
	ui.btnValM10 = UI.CreateButton(win, win .. "_VM10", { text = "-10", x = RX + 102, y = RY + 139, width = 36, height = 26, fontScale = 0.72, onClick = function() AdjustMinVal(-10) end })
	ui.btnValM1  = UI.CreateButton(win, win .. "_VM1",  { text = "-1",  x = RX + 140, y = RY + 139, width = 30, height = 26, fontScale = 0.72, onClick = function() AdjustMinVal(-1)  end })
	ui.lblValNum = UI.CreateLabel(win,  win .. "_VNum", {
		text = "30", x = RX + 172, y = RY + 142, width = 68, height = 22,
		align = "center", fontScale = 0.85, color = { r = 114, g = 238, b = 255 },
	})
	ui.btnValP1  = UI.CreateButton(win, win .. "_VP1",  { text = "+1",  x = RX + 242, y = RY + 139, width = 30, height = 26, fontScale = 0.72, onClick = function() AdjustMinVal(1)   end })
	ui.btnValP10 = UI.CreateButton(win, win .. "_VP10", { text = "+10", x = RX + 274, y = RY + 139, width = 40, height = 26, fontScale = 0.72, onClick = function() AdjustMinVal(10)  end })

	-- 5) Max Magic Property Count (for Imbuing Material extraction!)
	UI.CreateLabel(win, win .. "_MpCap", {
		text = "プロパ数上限:", x = RX + 12, y = RY + 179, width = 96, height = 20,
		fontScale = 0.73, color = { r = 178, g = 194, b = 216 },
	})
	ui.btnMaxProps = UI.CreateButton(win, win .. "_MpBtn", {
		text = "制限なし", x = RX + 110, y = RY + 175, width = 204, height = 26, fontScale = 0.73,
		onClick = function()
			local r = CF.Rules[CF.SelectedRuleIdx]
			if r then
				r.maxProps = ((tonumber(r.maxProps) or 0) + 1) % 5
				CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
			end
		end,
	})

	-- 6) Exclusions (Imbued / Crafted)
	ui.btnExImbued = UI.CreateButton(win, win .. "_ExImb", {
		text = "練成品を除外", x = RX + 12, y = RY + 210, width = 146, height = 26, fontScale = 0.72,
		onClick = function()
			local r = CF.Rules[CF.SelectedRuleIdx]
			if r then
				r.excludeImbued = not r.excludeImbued
				CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
			end
		end,
	})
	ui.btnExCraft = UI.CreateButton(win, win .. "_ExCrf", {
		text = "PC作成品を除外", x = RX + 166, y = RY + 210, width = 148, height = 26, fontScale = 0.72,
		onClick = function()
			local r = CF.Rules[CF.SelectedRuleIdx]
			if r then
				r.excludeCrafted = not r.excludeCrafted
				CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
			end
		end,
	})

	-- 7) Freeword Input Box (matches Name + all OPL lines)
	UI.CreateLabel(win, win .. "_KwCap", {
		text = "検索語句 (カンマ区切り複数OR・名前＋OPL全文対象):",
		x = RX + 12, y = RY + 246, width = RW - 24, height = 18,
		fontScale = 0.70, color = { r = 178, g = 194, b = 216 },
	})
	local function ApplyKeywordInput()
		local r = CF.Rules[CF.SelectedRuleIdx]
		if r and ui.edtKeyword and DoesWindowNameExist(ui.edtKeyword .. "Input") then
			r.keywords  = S(TextEditBoxGetText(ui.edtKeyword .. "Input"))
			r._kwTokens = nil
			if r.keywords ~= "" and r.kind == "keyword" then
				r.enabled = true
			end
			CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
		end
	end
	ui.edtKeyword = UI.CreateEditBox(win, win .. "_KwBox", {
		text = "", x = RX + 12, y = RY + 266, width = 232, height = 28,
		onEnter = ApplyKeywordInput,
	})
	ui.btnApplyKw = UI.CreateButton(win, win .. "_KwApply", {
		text = "語句適用", x = RX + 248, y = RY + 266, width = 66, height = 28,
		style = "primary", fontScale = 0.73,
		onClick = ApplyKeywordInput,
	})

	-- 8) Short Slot Badge & 256-Color Picker
	UI.CreateLabel(win, win .. "_BdgCap", {
		text = "枠左上バッジ:", x = RX + 12, y = RY + 308, width = 96, height = 20,
		fontScale = 0.73, color = { r = 178, g = 194, b = 216 },
	})
	local function ApplyBadgeInput()
		local r = CF.Rules[CF.SelectedRuleIdx]
		if r and ui.edtBadge and DoesWindowNameExist(ui.edtBadge .. "Input") then
			local txt = S(TextEditBoxGetText(ui.edtBadge .. "Input"))
			if txt ~= "" then
				r.badge   = txt
				r._badgeW = nil
				CF.SaveSettings(); CF.BumpRevisionAndRefreshContainers(); CF.RefreshWindowUI()
			end
		end
	end
	ui.edtBadge = UI.CreateEditBox(win, win .. "_BdgBox", {
		text = "", x = RX + 110, y = RY + 304, width = 86, height = 28,
		onEnter = ApplyBadgeInput,
	})
	ui.btnApplyBdg = UI.CreateButton(win, win .. "_BdgApply", {
		text = "反映", x = RX + 200, y = RY + 304, width = 52, height = 28, fontScale = 0.73,
		onClick = ApplyBadgeInput,
	})

	ui.btnPickColor = UI.CreateButton(win, win .. "_PickCol", {
		text = "ハイライト枠色を変更 (256色パレット)",
		x = RX + 12, y = RY + 342, width = RW - 24, height = 30, fontScale = 0.75,
		onClick = function() CF.OpenColorPalette(CF.SelectedRuleIdx) end,
	})

	UI.CreateLabel(win, win .. "_FooterTip", {
		text = "ヒント: 開いたコンテナ右上の [減光] で条件外の暗転を1クリック切替、[抽出] 右クリックで袋ごとの個別ON/OFFができます。",
		x = RX + 12, y = RY + 382, width = RW - 24, height = 52,
		wordWrap = true, fontScale = 0.70, color = { r = 152, g = 172, b = 196 },
	})

	WindowSetShowing(CF.WIN_NAME, false)
	return true
end

function CF.RefreshWindowUI()
	local UI = Artemis and Artemis.UI
	local ui = CF.UIControls
	if not UI or not ui or not DoesWindowNameExist(CF.WIN_NAME) then return end

	-- Scale buttons
	local scPcts = { 0.80, 0.90, 1.00 }
	for i = 1, 3 do
		StyleTogglePill(ui.scaleBtns[i], math.abs((CF.WindowScale or 0.90) - scPcts[i]) < 0.02)
	end

	-- Preset buttons
	for p = 1, CF.PRESET_COUNT do
		StyleTogglePill(ui.presetBtns[p], CF.ActivePresetIdx == p, { r = 52, g = 128, b = 204, a = 0.96 })
	end

	-- Global scope buttons
	StyleTogglePill(ui.btnMaster,     CF.Enabled,           { r = 32, g = 148, b = 96,  a = 0.96 }, CF.Enabled and "全体: ON" or "全体: OFF")
	StyleTogglePill(ui.btnCorpse,     CF.ApplyToCorpse,     nil, CF.ApplyToCorpse and "死体: ON" or "死体: OFF")
	StyleTogglePill(ui.btnWorldChest, CF.ApplyToWorldChest, nil, CF.ApplyToWorldChest and "宝箱・竜の巣・街箱: ON" or "宝箱・竜の巣・街箱: OFF")
	StyleTogglePill(ui.btnSubBag,     CF.ApplyToSubBags,    nil, CF.ApplyToSubBags and "サブ袋: ON" or "サブ袋: OFF")
	StyleTogglePill(ui.btnDim,        CF.DimUnmatched,      { r = 168, g = 104, b = 28, a = 0.96 }, CF.DimUnmatched and "条件外を減光: ON" or "条件外を減光: OFF")

	local empMode = (ObjectHandleWindow and ObjectHandleWindow.GetEmptyContainerMode and ObjectHandleWindow.GetEmptyContainerMode()) or "hide"
	local empTxt  = (empMode == "hide" and "空箱: 非表示") or (empMode == "dim" and "空箱: 減光") or "空箱: 通常"
	StyleTogglePill(ui.btnEmptyBox, empMode == "hide", { r = 38, g = 132, b = 156, a = 0.95 }, empTxt)

	-- Left Pane Rule Rows
	local maxPg = math.max(1, math.ceil(#CF.Rules / CF.ROWS_PER_PAGE))
	if CF.RulePage > maxPg then CF.RulePage = maxPg end
	UI.SetText(ui.lblPage, string.format("ページ %d / %d  (全 %d ルール)", CF.RulePage, maxPg, #CF.Rules))

	for r = 1, CF.ROWS_PER_PAGE do
		local idx  = (CF.RulePage - 1) * CF.ROWS_PER_PAGE + r
		local rule = CF.Rules[idx]
		local row  = ui.rows[r]
		local show = (rule ~= nil)
		WindowSetShowing(row.bg,        show)
		WindowSetShowing(row.btnToggle, show)
		WindowSetShowing(row.btnSwatch, show)
		WindowSetShowing(row.btnSelect, show)
		WindowSetShowing(row.btnUp,     show)
		WindowSetShowing(row.btnDn,     show)
		WindowSetShowing(row.btnDel,    show)

		if rule then
			local isSel = (idx == CF.SelectedRuleIdx)
			if isSel then
				SetCardColors(row.bg, { r = 34, g = 48, b = 74, a = 0.96 }, { r = 92, g = 188, b = 255, a = 1.0 })
			else
				SetCardColors(row.bg, { r = 20, g = 26, b = 38, a = 0.90 }, { r = 42, g = 54, b = 74, a = 0.85 })
			end

			StyleTogglePill(row.btnToggle, rule.enabled, { r = 32, g = 148, b = 96, a = 0.95 }, rule.enabled and "ON" or "OFF")

			local col = CF.GetPaletteColor(rule.colorIdx)
			SetBtnColors(row.btnSwatch, { r = col.r, g = col.g, b = col.b, a = 1.0 }, { r = 220, g = 230, b = 245, a = 0.85 })

			local summary = string.format("#%d [%s] %s", idx, tostring(rule.badge or "★"), CF.FormatRuleSummary(rule))
			local txtCol  = rule.enabled and { r = 238, g = 244, b = 252 } or { r = 124, g = 134, b = 150 }
			SetBtnColors(row.btnSelect, { r = 26, g = 34, b = 50, a = 0.65 }, { r = 46, g = 60, b = 86, a = 0.80 }, txtCol, summary)
		end
	end

	-- Right Pane Selected Rule Editor
	local sel = CF.Rules[CF.SelectedRuleIdx]
	if not sel then return end

	UI.SetText(ui.lblEditTitle, string.format("選択ルールの詳細編集 (#%d / [%s])", CF.SelectedRuleIdx, tostring(sel.badge or "★")))
	UI.SetButtonText(ui.btnKindVal, LookupLabel(CF.RULE_KINDS, sel.kind))
	UI.SetButtonText(ui.btnSlotVal, LookupLabel(CF.SLOTS, sel.slot or "any"))

	if sel.kind == "artifact" then
		UI.SetText(ui.lblMetricCap, "AF等級:")
		UI.SetButtonText(ui.btnMetVal, LookupLabel(CF.ARTIFACT_SUBS, sel.sub))
	elseif sel.kind == "special_loot" then
		UI.SetText(ui.lblMetricCap, "戦利品種別:")
		UI.SetButtonText(ui.btnMetVal, LookupLabel(CF.SPECIAL_SUBS, sel.sub))
	elseif sel.kind == "stat_threshold" then
		UI.SetText(ui.lblMetricCap, "判定項目:")
		UI.SetButtonText(ui.btnMetVal, LookupLabel(CF.METRICS, sel.metric))
	else
		UI.SetText(ui.lblMetricCap, "判定項目:")
		UI.SetButtonText(ui.btnMetVal, "— (不要)")
	end

	UI.SetText(ui.lblValNum, tostring(tonumber(sel.minVal) or 1))
	local mp = tonumber(sel.maxProps) or 0
	StyleTogglePill(ui.btnMaxProps, mp > 0, { r = 42, g = 128, b = 168, a = 0.95 },
		mp == 0 and "制限なし (全プロパ数)" or string.format("%d プロパ以内 (錬成素材向け)", mp))

	StyleTogglePill(ui.btnExImbued, sel.excludeImbued == true,  { r = 148, g = 74, b = 42, a = 0.95 })
	StyleTogglePill(ui.btnExCraft,  sel.excludeCrafted == true, { r = 148, g = 74, b = 42, a = 0.95 })

	if ui.edtKeyword and DoesWindowNameExist(ui.edtKeyword .. "Input") then
		TextEditBoxSetText(ui.edtKeyword .. "Input", W(tostring(sel.keywords or "")))
	end
	if ui.edtBadge and DoesWindowNameExist(ui.edtBadge .. "Input") then
		TextEditBoxSetText(ui.edtBadge .. "Input", W(tostring(sel.badge or "")))
	end

	local c = CF.GetPaletteColor(sel.colorIdx)
	SetBtnColors(ui.btnPickColor,
		{ r = math.floor(c.r * 0.42), g = math.floor(c.g * 0.42), b = math.floor(c.b * 0.42), a = 0.95 },
		{ r = c.r, g = c.g, b = c.b, a = 1.0 },
		{ r = 255, g = 255, b = 255 }
	)
end

function CF.OpenWindow()
	if not EnsureSettingsWindow() then return end
	WindowSetShowing(CF.WIN_NAME, true)
	CF.RefreshWindowUI()
end

function CF.CloseWindow()
	if DoesWindowNameExist(CF.WIN_NAME) then
		WindowSetShowing(CF.WIN_NAME, false)
	end
	if DoesWindowNameExist(CF.PAL_WIN_NAME) then
		WindowSetShowing(CF.PAL_WIN_NAME, false)
	end
end

function CF.ToggleWindow()
	if DoesWindowNameExist(CF.WIN_NAME) and WindowGetShowing(CF.WIN_NAME) then
		CF.CloseWindow()
	else
		CF.OpenWindow()
	end
end

----------------------------------------------------------------
-- 8. Module Lifecycle (Boot / Shutdown)
----------------------------------------------------------------
function CF.Initialize()
	CF.LoadSettings()
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("ContainerFilterOPL",   "fast", CF.ProcessOplQueue)
		Artemis.Scheduler.Register("ContainerFilterSweep", "slow", CF.SweepStaleCaches)
	end
end

function CF.Shutdown()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("ContainerFilterOPL")
		Artemis.Scheduler.Unregister("ContainerFilterSweep")
	end
	for oid, _ in pairs(CF.PendingRegOpl) do
		SafeUnregisterFilterOpl(oid)
	end
	CF.PendingRegOpl = {}
	CF.CloseWindow()
end
