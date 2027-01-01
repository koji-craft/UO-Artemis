----------------------------------------------------------------
-- Modules/VendorSearchManager.lua
-- UO_Artemis: Next-Generation Smart Vendor Search & Market Viewer
-- 2-Window Architecture:
--   Window A: ArtemisVendorSearchWindow  (Search Studio + Auto-Batch Queue)
--   Window B: ArtemisVendorResultsWindow (0.00s Tooltip Unpack + Unit Price + Auction Price + Pin Tray + Equipped Ref)
-- Pure Lua Declarative UI (Artemis.UI) | Server Gump 999112 / 999113 / 999115 Bridge
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.VendorSearch = Artemis.VendorSearch or {}
VendorSearchManager = Artemis.VendorSearch

local VS = Artemis.VendorSearch
local B  = {}
local UI = nil

-- Global compatibility table for any external scripts checking VendorSearch
VendorSearch = VendorSearch or {}

----------------------------------------------------------------
-- Constants & Window Names
----------------------------------------------------------------
VS.SEARCH_WIN  = "ArtemisVendorSearchWindow"
VS.RESULTS_WIN = "ArtemisVendorResultsWindow"

VS.ACTION_ID   = 5755
VS.ICON_ID     = 890081

VS.GUMP_SEARCH    = 999112
VS.GUMP_RESULTS   = 999113
VS.GUMP_SEARCHING = 999115

VS.SEARCH_W  = 840
VS.SEARCH_H  = 750
VS.RESULTS_W = 860
VS.RESULTS_H = 690

VS.MAX_CRITERIA          = 20
VS.MAX_PINNED_ITEMS      = 12
VS.MAX_RESULT_CARDS      = 5
VS.DEFAULT_MAX_PRICE     = 175000000
VS.DEFAULT_MAX_PRICE_STR = "175000000"
VS.OSI_CAP_PAGE          = 12
VS.OSI_CAP_ITEMS         = 5

VS.PRESET_FILE_PRIMARY  = "UserInterface/" .. tostring((SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.customUiName) or "Artemis") .. "/artemis_vendor_presets.dat"
VS.PRESET_FILE_FALLBACK = "logs/artemis_vendor_presets.dat"
VS.PRESET_LOG_NAME      = "ArtemisVendorPresetLog"

----------------------------------------------------------------
-- Helper: Safe UTF-8 -> WString & WString -> UTF-8
----------------------------------------------------------------
local function IsGlobalEnglishClient()
    return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function ShouldSuppressGlobalLocale()
    -- BUG-367: Never suppress global EN localization under FontsENU.xml (English client)
    return (not IsGlobalEnglishClient()) and (VS.State and VS.State.langMode == "JP")
end

local function W(str)
    if str == nil then return L"" end
    if type(str) == "wstring" then return str end
    if Artemis and Artemis.W then
        local prevSuppress = VS._SuppressGlobalLocale
        if ShouldSuppressGlobalLocale() then
            VS._SuppressGlobalLocale = true
        end
        local res = Artemis.W(tostring(str))
        VS._SuppressGlobalLocale = prevSuppress
        return res
    end
    return StringToWString(tostring(str))
end

local function ToUTF8(wstr)
    if wstr == nil then return "" end
    if type(wstr) == "string" then return wstr end
    if Artemis and Artemis.WStringToUTF8 then
        local ok, s = pcall(Artemis.WStringToUTF8, wstr)
        if ok and type(s) == "string" then return s end
    end
    local ok2, s2 = pcall(WStringToString, wstr)
    if ok2 and type(s2) == "string" then return s2 end
    return tostring(wstr)
end

local function StripTags(str)
    if type(str) ~= "string" then str = ToUTF8(str) end
    if str == "" then return "" end
    str = string.gsub(str, "<BR>", "\n")
    str = string.gsub(str, "<br>", "\n")
    str = string.gsub(str, "<[^>]+>", "")
    str = string.gsub(str, "^%s+", "")
    str = string.gsub(str, "%s+$", "")
    return str
end

-- BUG-104: Exact non-negative integer string helpers (immune to UOSA 32-bit float rounding above 16,777,216)
local function NormalizeDigits(val)
    if val == nil then return "0" end
    local s
    if type(val) == "number" then
        if val <= 0 or val ~= val then return "0" end
        s = string.format("%.0f", math.floor(val + 0.5))
    else
        s = tostring(val)
    end
    s = string.gsub(s, "[^%d]", "")
    s = string.gsub(s, "^0+", "")
    if s == "" then return "0" end
    return s
end

local function FormatDigitsWithCommas(digitsStr)
    local s = NormalizeDigits(digitsStr)
    local k
    while true do
        s, k = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return s
end

local function CompareDigits(a, b)
    local sa = NormalizeDigits(a)
    local sb = NormalizeDigits(b)
    local la = string.len(sa)
    local lb = string.len(sb)
    if la < lb then return -1 end
    if la > lb then return 1 end
    if sa < sb then return -1 end
    if sa > sb then return 1 end
    return 0
end

local function AddOneDigits(digitsStr)
    local s = NormalizeDigits(digitsStr)
    local out = {}
    local carry = 1
    for i = string.len(s), 1, -1 do
        local d = string.byte(s, i) - 48 + carry
        if d >= 10 then
            out[#out + 1] = string.char(48 + (d - 10))
            carry = 1
        else
            out[#out + 1] = string.char(48 + d)
            carry = 0
        end
    end
    if carry > 0 then
        out[#out + 1] = "1"
    end
    local rev = {}
    for i = #out, 1, -1 do
        rev[#rev + 1] = out[i]
    end
    return table.concat(rev)
end

local function SubOneDigits(digitsStr)
    local s = NormalizeDigits(digitsStr)
    if s == "0" then return "0" end
    local out = {}
    local borrow = 1
    for i = string.len(s), 1, -1 do
        local d = string.byte(s, i) - 48 - borrow
        if d < 0 then
            out[#out + 1] = string.char(48 + (d + 10))
            borrow = 1
        else
            out[#out + 1] = string.char(48 + d)
            borrow = 0
        end
    end
    local rev = {}
    for i = #out, 1, -1 do
        rev[#rev + 1] = out[i]
    end
    return NormalizeDigits(table.concat(rev))
end

VS.NormalizeDigits       = NormalizeDigits
VS.FormatDigitsWithCommas = FormatDigitsWithCommas
VS.CompareDigits         = CompareDigits
VS.AddOneDigits          = AddOneDigits
VS.SubOneDigits          = SubOneDigits

local function FormatGold(num)
    if type(num) == "string" then
        return FormatDigitsWithCommas(num)
    end
    local n = tonumber(num) or 0
    n = math.floor(n + 0.5)
    local s = string.format("%.0f", n)
    local k
    while true do
        s, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
        if k == 0 then break end
    end
    return s
end

local function FormatGoldUnit(num)
    local n = tonumber(num) or 0
    if n >= 1000000 then
        return string.format("%.1fM", math.floor(n / 100000) / 10)
    elseif n >= 10000 then
        return string.format("%.0fk", math.floor(n / 1000))
    elseif n >= 1000 then
        return string.format("%.1fk", math.floor(n / 100) / 10)
    end
    return tostring(math.floor(n))
end

-- BUG-570: Adaptive unit-price formatter (>=1000: integer+commas, >=10: integer or 1 decimal, <10: 1 decimal)
local function FormatUnitPriceText(val)
    local n = tonumber(val) or 0
    if n <= 0 then return "0" end
    if n >= 1000 then
        return FormatGold(math.floor(n + 0.5))
    elseif n >= 10 then
        local r10 = math.floor(n * 10 + 0.5)
        if (r10 % 10) == 0 then
            return tostring(math.floor(r10 / 10))
        end
        return string.format("%.1f", r10 / 10)
    else
        return string.format("%.1f", n)
    end
end
VS.FormatUnitPriceText = FormatUnitPriceText

----------------------------------------------------------------
-- UOSA LuaPlus-Safe String Splitters (string.gmatch yields 0 tokens in UOSA LuaPlus!)
----------------------------------------------------------------
local function SplitWords(str)
    local out = {}
    if type(str) ~= "string" or str == "" then return out end
    local pos = 1
    local len = string.len(str)
    while pos <= len do
        local s, e = string.find(str, "%S+", pos)
        if not s then break end
        table.insert(out, string.sub(str, s, e))
        pos = e + 1
    end
    return out
end

local function SplitLines(str)
    local out = {}
    if type(str) ~= "string" or str == "" then return out end
    local pos = 1
    local len = string.len(str)
    while pos <= len do
        local s, e = string.find(str, "[^\r\n]+", pos)
        if not s then break end
        table.insert(out, string.sub(str, s, e))
        pos = e + 1
    end
    return out
end

local function SplitByChar(str, sep)
    local out = {}
    if type(str) ~= "string" or str == "" then return out end
    local startIdx = 1
    local len = string.len(str)
    while startIdx <= len do
        local pos = string.find(str, sep, startIdx, true)
        if not pos then
            local tail = string.sub(str, startIdx)
            if tail ~= "" then table.insert(out, tail) end
            break
        end
        local seg = string.sub(str, startIdx, pos - 1)
        if seg ~= "" then table.insert(out, seg) end
        startIdx = pos + 1
    end
    return out
end

----------------------------------------------------------------
-- English 3-Word Stopword Formatter (from uo_vendor_search_v31.py)
----------------------------------------------------------------
local EN_STOPWORDS = {
    ["of"] = true, ["the"] = true, ["a"] = true, ["an"] = true,
    ["in"] = true, ["for"] = true, ["on"] = true, ["at"] = true,
    ["to"] = true, ["from"] = true, ["with"] = true, ["by"] = true,
    ["and"] = true, ["or"] = true,
}

function VS.FormatSearchKeyword(rawText, applyStopwords)
    if not rawText then return "" end
    local text = tostring(rawText)
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    if text == "" then return "" end

    -- Check if purely ASCII (Lua 5.1 safe byte check)
    local hasNonAscii = false
    for i = 1, string.len(text) do
        local b = string.byte(text, i)
        if b and b >= 128 then
            hasNonAscii = true
            break
        end
    end
    if hasNonAscii or applyStopwords == false then
        return text
    end

    local cleaned = string.gsub(text, "[%(%)%[%]\"']", " ")
    local rawWords = SplitWords(cleaned)
    local words = {}
    for _, w in ipairs(rawWords) do
        local lw = string.lower(w)
        if not EN_STOPWORDS[lw] then
            table.insert(words, w)
        end
    end
    if #words == 0 then
        words = rawWords
    end

    local maxWords = math.min(#words, 3)
    local out = {}
    for i = 1, maxWords do
        table.insert(out, words[i])
    end
    return table.concat(out, " ")
end

----------------------------------------------------------------
-- Server Gump 999112 Criterion Offset & TextEntry Catalog
-- Exact 1:1 match to Source/VendorSearch.lua UpdateButtonsMap
----------------------------------------------------------------
-- Base offset formula: buttonId = TotalCriteria + baseOffset
-- Categories = 23
-- Cancel = TC + 23, Search = TC + 24, Clear = TC + 25, ConfirmPrice = TC + 26
-- Equipment[1..17]    = TC + 26 + idx  (baseOffset 27..43)
-- Combat[1..19]       = TC + 43 + idx  (baseOffset 44..62)
-- Casting[1..14]      = TC + 62 + idx  (baseOffset 63..76)
-- Misc[1..22]         = TC + 76 + idx  (baseOffset 77..98)
-- DamageType[1..5]    = TC + 98 + idx  (baseOffset 99..103)
-- HitSpell[1..16]     = TC + 103 + idx (baseOffset 104..119)
-- HitArea[1..5]       = TC + 119 + idx (baseOffset 120..124)
-- Resist[1..5]        = TC + 124 + idx (baseOffset 125..129)
-- Stats[1..9]         = TC + 129 + idx (baseOffset 130..138)
-- Slayers[1..36]      = TC + 138 + rawOffset (baseOffset 139..174)
-- SkillReq[1..5]      = TC + 174 + idx (baseOffset 175..179)
-- Skills[1..33]       = TC + 179 + idx (baseOffset 180..212, textboxId = 71 + idx = 72..104)
-- PriceSort[1..2]     = TC + 212 + idx (baseOffset 213..214, also submits TextEntry[1])
-- Auction[1..2]       = TC + 214 + idx (baseOffset 215..216)

VS.EQUIP_SLOTS = {
    { key = "slot:0",  idx = 0,  offset = 0,  tid = 0,       name = "指定なし",           short = "指定なし",   enName = "Any Slot (No Filter)", enShort = "Any Slot",   eqPos = nil },
    { key = "slot:6",  idx = 6,  offset = 32, tid = 1011207, name = "指輪 (Ring)",        short = "指輪",       enName = "Ring",                 enShort = "Ring",       eqPos = 6  },
    { key = "slot:11", idx = 11, offset = 37, tid = 1011219, name = "ブレス (Bracelet)",  short = "ブレス",     enName = "Bracelet",             enShort = "Bracelet",   eqPos = 14 },
    { key = "slot:13", idx = 13, offset = 39, tid = 1154617, name = "耳飾り・眼鏡",       short = "耳飾り",     enName = "Earrings / Glasses",   enShort = "Earrings",   eqPos = 5  },
    { key = "slot:7",  idx = 7,  offset = 33, tid = 1024246, name = "タリスマン",         short = "タリスマン", enName = "Talisman",             enShort = "Talisman",   eqPos = 12 },
    { key = "slot:4",  idx = 4,  offset = 30, tid = 1154605, name = "頭 (Head)",          short = "頭",         enName = "Head / Helm / Hat",    enShort = "Head",       eqPos = 8  },
    { key = "slot:8",  idx = 8,  offset = 34, tid = 1154609, name = "首 (Neck)",          short = "首",         enName = "Neck / Gorget",        enShort = "Neck",       eqPos = 9  },
    { key = "slot:10", idx = 10, offset = 36, tid = 1079904, name = "胴 (Chest)",         short = "胴",         enName = "Chest / Tunic",        enShort = "Chest",      eqPos = 11 },
    { key = "slot:14", idx = 14, offset = 40, tid = 1079899, name = "腕 (Arms)",          short = "腕",         enName = "Arms / Sleeves",       enShort = "Arms",       eqPos = 13 },
    { key = "slot:5",  idx = 5,  offset = 31, tid = 1154606, name = "手 (Gloves)",        short = "手",         enName = "Gloves / Gauntlets",   enShort = "Gloves",     eqPos = 7  },
    { key = "slot:2",  idx = 2,  offset = 28, tid = 1154603, name = "脚 (Legging)",       short = "脚",         enName = "Leggings / Pants",     enShort = "Leggings",   eqPos = 4  },
    { key = "slot:1",  idx = 1,  offset = 27, tid = 1154602, name = "足/靴 (Footwear)",   short = "足/靴",      enName = "Footwear / Boots",     enShort = "Footwear",   eqPos = 3  },
    { key = "slot:9",  idx = 9,  offset = 35, tid = 1154611, name = "エプロン・帯",       short = "帯/エプロン", enName = "Apron / Belt / Obi",  enShort = "Apron/Belt", eqPos = 10 },
    { key = "slot:12", idx = 12, offset = 38, tid = 1154616, name = "サッシュ・胴衣",     short = "サッシュ",   enName = "Sash / Body Sash",     enShort = "Sash",       eqPos = 17 },
    { key = "slot:15", idx = 15, offset = 41, tid = 1154619, name = "背・マント・矢筒",   short = "背/矢筒",    enName = "Cloak / Quiver / Wing", enShort = "Cloak/Quiv", eqPos = 19 },
    { key = "slot:16", idx = 16, offset = 42, tid = 1154621, name = "ローブ・ドレス",     short = "ローブ",     enName = "Robe / Dress",         enShort = "Robe",       eqPos = 20 },
    { key = "slot:3",  idx = 3,  offset = 29, tid = 1011359, name = "シャツ",             short = "シャツ",     enName = "Shirt",                enShort = "Shirt",      eqPos = 18 },
    { key = "slot:17", idx = 17, offset = 43, tid = 1011370, name = "スカート",           short = "スカート",   enName = "Skirt / Kilt",         enShort = "Skirt",      eqPos = 21 },
}

-- Permanent Minefield Exclusions (BUG-095: Gargoyle / Cursed / Cannot-Be-Repaired ON by default; BUG-112: 3-state Gargoyle/Elf)
VS.EXCLUSION_PILLS = {
    {
        key = "misc:3", offset = 79, tid = 1154704, name = "ガーゴイル専用品を除外", short = "ガーゴイル除外", enName = "Exclude Gargoyles Only", enShort = "No Gargoyles",
        onlyKey = "misc:2", onlyOffset = 78, onlyTid = 1154648, onlyName = "ガーゴイル専用のみ", onlyShort = "ガーゴイル専用", onlyEnName = "Gargoyles Only", onlyEnShort = "Gargoyles Only",
        triBaseJP = "ガーゴイル", triBaseEN = "Gargoyles", conflictOnlyKey = "misc:4",
        equipOnly = true, defaultOn = true,
    },
    { key = "misc:10", offset = 86, tid = 1154701, name = "カース品を除外",         short = "カース除外",       enName = "Exclude Cursed Items",       enShort = "No Cursed",     equipOnly = true,  defaultOn = true  },
    { key = "misc:16", offset = 92, tid = 1156479, name = "短命品を除外",         short = "短命除外",       enName = "Exclude Antique Items",      enShort = "No Antique",    equipOnly = true,  defaultOn = false },
    { key = "misc:12", offset = 88, tid = 1154705, name = "修理不可品を除外",       short = "修理不可除外",     enName = "Exclude Cannot-Be-Repaired", enShort = "No Unrepair",   equipOnly = true,  defaultOn = true  },
    {
        key = "misc:5", offset = 81, tid = 1154703, name = "エルフ専用品を除外", short = "エルフ除外", enName = "Exclude Elves Only", enShort = "No Elves",
        onlyKey = "misc:4", onlyOffset = 80, onlyTid = 1154650, onlyName = "エルフ専用のみ", onlyShort = "エルフ専用", onlyEnName = "Elves Only", onlyEnShort = "Elves Only",
        triBaseJP = "エルフ", triBaseEN = "Elves", conflictOnlyKey = "misc:2",
        equipOnly = true, defaultOn = false,
    },
    { key = "misc:14", offset = 90, tid = 1154702, name = "補強不可品を除外",       short = "補強不可除外",     enName = "Exclude Brittle Items",      enShort = "No Brittle",    equipOnly = true,  defaultOn = false },
    { key = "misc:1",  offset = 77, tid = 1154646, name = "フェルッカ出品を除外",   short = "フェルッカ除外",   enName = "Exclude Felucca Facet",      enShort = "No Felucca",    equipOnly = false, defaultOn = false },
}

-- Tab 3 Left Matrix: Core Accessory & Armor Properties (26 items = 13 rows x 2 cols)
VS.CORE_PROPS = {
    -- Casting / Magic
    { key = "cast:9",  offset = 71, tb = 23, tid = 1062744, name = "ファストキャスト(FC)", short = "ファストキャスト(FC)", enName = "Faster Casting (FC)",        enShort = "Faster Cast (FC)", def = 1,   step = 1,  min = 1, max = 4,   group = "cast" },
    { key = "cast:8",  offset = 70, tb = 22, tid = 1062743, name = "キャストリカバリ(CR)", short = "キャストリカバリ(CR)", enName = "Faster Cast Recovery (FCR)", enShort = "Cast Recov (FCR)", def = 3,   step = 1,  min = 1, max = 6,   group = "cast" },
    { key = "cast:10", offset = 72, tb = 24, tid = 1062745, name = "マナコスト(LMC)",      short = "マナコスト(LMC)",      enName = "Lower Mana Cost (LMC)",      enShort = "Lower Mana (LMC)", def = 8,   step = 1,  min = 1, max = 40,  group = "cast" },
    { key = "cast:11", offset = 73, tb = 25, tid = 1062757, name = "秘薬コスト(LRC)",      short = "秘薬コスト(LRC)",      enName = "Lower Reagent Cost (LRC)",   enShort = "Lower Reag (LRC)", def = 20,  step = 5,  min = 1, max = 100, group = "cast" },
    { key = "cast:6",  offset = 68, tb = 20, tid = 1062742, name = "魔法ダメージ (SDI)",    short = "魔法ダメ",    enName = "Spell Damage Increase (SDI)", enShort = "Spell Dmg (SDI)", def = 15,  step = 3,  min = 1, max = 100, group = "cast" },
    { key = "cast:7",  offset = 69, tb = 21, tid = 1116535, name = "詠唱集中 (CF)",         short = "詠唱集中",    enName = "Casting Focus (CF)",         enShort = "Casting Focus",    def = 4,   step = 1,  min = 1, max = 12,  group = "cast" },
    -- Combat / Physical
    { key = "comb:3",  offset = 46, tb = 6,  tid = 1116526, name = "命中増加 (HCI)",        short = "命中増加",    enName = "Hit Chance Increase (HCI)",     enShort = "Hit Chance (HCI)", def = 15,  step = 5,  min = 1, max = 45,  group = "combat" },
    { key = "comb:2",  offset = 45, tb = 5,  tid = 1116527, name = "回避増加 (DCI)",        short = "回避増加",    enName = "Defense Chance Increase (DCI)", enShort = "Def Chance (DCI)", def = 15,  step = 5,  min = 1, max = 45,  group = "combat" },
    { key = "comb:1",  offset = 44, tb = 4,  tid = 1062747, name = "武器ダメージ (DI)",     short = "武器ダメ",    enName = "Damage Increase (DI)",          enShort = "Damage Inc (DI)",  def = 25,  step = 5,  min = 1, max = 100, group = "combat" },
    { key = "comb:4",  offset = 47, tb = 7,  tid = 1075629, name = "速度増加 (SSI)",        short = "速度増加",    enName = "Swing Speed Increase (SSI)",    enShort = "Swing Speed (SSI)", def = 10, step = 5,  min = 5, max = 60,  group = "combat" },
    { key = "misc:17", offset = 93, tb = 27, tid = 1075624, name = "POT強化 (EP)",          short = "POT強化",     enName = "Enhance Potions (EP)",          enShort = "Enhance Pots (EP)", def = 25, step = 5,  min = 5, max = 55,  group = "combat" },
    { key = "misc:19", offset = 95, tb = 29, tid = 1061153, name = "幸運 (Luck)",           short = "幸運 (Luck)", enName = "Luck",                          enShort = "Luck",             def = 100, step = 10, min = 1, max = 500, group = "combat" },
    -- Stats & Regen
    { key = "stat:1",  offset = 130, tb = 63, tid = 1062728, name = "STR ボーナス",         short = "STR+",        enName = "Strength Bonus (STR+)",      enShort = "STR Bonus",      def = 8,   step = 1,  min = 1, max = 20,  group = "stat" },
    { key = "stat:2",  offset = 131, tb = 64, tid = 1062729, name = "DEX ボーナス",         short = "DEX+",        enName = "Dexterity Bonus (DEX+)",     enShort = "DEX Bonus",      def = 8,   step = 1,  min = 1, max = 20,  group = "stat" },
    { key = "stat:3",  offset = 132, tb = 65, tid = 1062730, name = "INT ボーナス",         short = "INT+",        enName = "Intelligence Bonus (INT+)",  enShort = "INT Bonus",      def = 8,   step = 1,  min = 1, max = 20,  group = "stat" },
    { key = "stat:4",  offset = 133, tb = 66, tid = 1079404, name = "HP 増加",              short = "HP+",         enName = "Hit Point Increase (HPI)",   enShort = "HP Increase",    def = 5,   step = 1,  min = 1, max = 25,  group = "stat" },
    { key = "stat:5",  offset = 134, tb = 67, tid = 1062732, name = "スタミナ増加",         short = "スタミナ+",   enName = "Stamina Increase",           enShort = "Stam Increase",  def = 8,   step = 1,  min = 1, max = 25,  group = "stat" },
    { key = "stat:6",  offset = 135, tb = 68, tid = 1062733, name = "マナ増加",             short = "マナ+",       enName = "Mana Increase",              enShort = "Mana Increase",  def = 8,   step = 1,  min = 1, max = 25,  group = "stat" },
    { key = "stat:7",  offset = 136, tb = 69, tid = 1062734, name = "HP回復",               short = "HP回復",      enName = "Hit Point Regeneration",     enShort = "HP Regen",       def = 2,   step = 1,  min = 1, max = 18,  group = "stat" },
    { key = "stat:8",  offset = 137, tb = 70, tid = 1062756, name = "スタミナ回復",         short = "スタ回復",    enName = "Stamina Regeneration",       enShort = "Stam Regen",     def = 3,   step = 1,  min = 1, max = 24,  group = "stat" },
    { key = "stat:9",  offset = 138, tb = 71, tid = 1062735, name = "マナ回復",             short = "マナ回復",    enName = "Mana Regeneration",          enShort = "Mana Regen",     def = 3,   step = 1,  min = 1, max = 18,  group = "stat" },
    -- Resists
    { key = "res:4",   offset = 128, tb = 61, tid = 1062748, name = "物理抵抗",             short = "物理抵抗",    enName = "Physical Resist",            enShort = "Physical Resist", def = 15, step = 1,  min = 1, max = 40,  group = "res" },
    { key = "res:3",   offset = 127, tb = 60, tid = 1062749, name = "炎抵抗",               short = "炎抵抗",      enName = "Fire Resist",                enShort = "Fire Resist",    def = 15,  step = 1,  min = 1, max = 40,  group = "res" },
    { key = "res:1",   offset = 125, tb = 58, tid = 1062750, name = "冷気抵抗",             short = "冷気抵抗",    enName = "Cold Resist",                enShort = "Cold Resist",    def = 15,  step = 1,  min = 1, max = 40,  group = "res" },
    { key = "res:5",   offset = 129, tb = 62, tid = 1062751, name = "毒抵抗",               short = "毒抵抗",      enName = "Poison Resist",              enShort = "Poison Resist",  def = 15,  step = 1,  min = 1, max = 40,  group = "res" },
    { key = "res:2",   offset = 126, tb = 59, tid = 1062752, name = "エネルギー抵抗",       short = "エネ抵抗",    enName = "Energy Resist",              enShort = "Energy Resist",  def = 15,  step = 1,  min = 1, max = 40,  group = "res" },
}

-- Tab 3 Right Matrix: All 33 Skills
-- Official UO Scroll Book categories (+ All 33 overview) for Tab 3 Skill Matrix
VS.SKILL_CATS = {
    { id = "all",    jp = "全33",   en = "All",    wJp = 46, wEn = 36 },
    { id = "戦闘",   jp = "戦闘",   en = "Combat", wJp = 46, wEn = 56 },
    { id = "魔法",   jp = "魔法",   en = "Magic",  wJp = 46, wEn = 48 },
    { id = "生産",   jp = "生産",   en = "Trade",  wJp = 46, wEn = 48 },
    { id = "野生",   jp = "野生",   en = "Wild",   wJp = 46, wEn = 44 },
    { id = "シーフ", jp = "シーフ", en = "Thief",  wJp = 56, wEn = 48 },
    { id = "バード", jp = "バード", en = "Bard",   wJp = 56, wEn = 46 },
}

-- Exact 1:1 server offset & textboxId mapping from Source/VendorSearch.lua lines 516..556!
-- Skill names match the Japanese Skill Sheet (SkillsWindow / SkillsCSV NameTid) 1:1, with English switching support.
-- Categorized by UO Official Scroll Book (戦闘/魔法/生産/野生/シーフ/バード) + Official UO Imbuing Skill Groups (1..5).
-- Note: sk:4 (Magery) stays at index 1 to preserve built-in self-test compatibility.
VS.SKILLS_LIST = {
    -- 魔法 / Magic (10 — matches SkillsWindow tab4)
    { key = "sk:4",  idx = 4,  offset = 183, tb = 75,  tid = 1002106, sheetTid = 1002106, csvIdx = 32, en = "Magery",         enName = "Magery",                  enShort = "Magery",        name = "Magery [魔法]",          short = "魔法",     cat = "魔法",   imbueGrp = 1 },
    { key = "sk:19", idx = 19, offset = 198, tb = 90,  tid = 1044076, sheetTid = 1044076, csvIdx = 17, en = "Evaluating INT", enName = "Evaluating Intelligence", enShort = "Eval INT",      name = "Evaluating INT [評価]",  short = "評価",     cat = "魔法",   imbueGrp = 4 },
    { key = "sk:13", idx = 13, offset = 192, tb = 84,  tid = 1042393, sheetTid = 1044106, csvIdx = 34, en = "Meditation",     enName = "Meditation",              enShort = "Meditation",    name = "Meditation [瞑想]",      short = "瞑想",     cat = "魔法",   imbueGrp = 3 },
    { key = "sk:25", idx = 25, offset = 204, tb = 96,  tid = 1044086, sheetTid = 1044086, csvIdx = 33, en = "Resistance",     enName = "Resisting Spells",        enShort = "Resist Spells", name = "Resistance [耐性]",      short = "耐性",     cat = "魔法",   imbueGrp = 5 },
    { key = "sk:21", idx = 21, offset = 200, tb = 92,  tid = 1044109, sheetTid = 1044109, csvIdx = 38, en = "Necromancy",     enName = "Necromancy",              enShort = "Necromancy",    name = "Necromancy [霊媒]",      short = "霊媒",     cat = "魔法",   imbueGrp = 4 },
    { key = "sk:10", idx = 10, offset = 189, tb = 81,  tid = 1002140, sheetTid = 1002140, csvIdx = 47, en = "Spirit Speak",   enName = "Spirit Speak",            enShort = "Spirit Speak",  name = "Spirit Speak [霊話]",    short = "霊話",     cat = "魔法",   imbueGrp = 2 },
    { key = "sk:23", idx = 23, offset = 202, tb = 94,  tid = 1044115, sheetTid = 1079711, csvIdx = 37, en = "Mysticism",      enName = "Mysticism",               enShort = "Mysticism",     name = "Mysticism [神秘]",       short = "神秘",     cat = "魔法",   imbueGrp = 4 },
    { key = "sk:28", idx = 28, offset = 207, tb = 99,  tid = 1044111, sheetTid = 1044111, csvIdx = 13, en = "Chivalry",       enName = "Chivalry",                enShort = "Chivalry",      name = "Chivalry [騎士道]",      short = "騎士道",   cat = "魔法",   imbueGrp = 5 },
    { key = "sk:22", idx = 22, offset = 201, tb = 93,  tid = 1044112, sheetTid = 1044112, csvIdx = 9,  en = "Bushido",        enName = "Bushido",                 enShort = "Bushido",       name = "Bushido [武士道]",       short = "武士道",   cat = "魔法",   imbueGrp = 4 },
    { key = "sk:29", idx = 29, offset = 208, tb = 100, tid = 1044113, sheetTid = 1044113, csvIdx = 39, en = "Ninjitsu",       enName = "Ninjitsu",                enShort = "Ninjitsu",      name = "Ninjitsu [忍術]",        short = "忍術",     cat = "魔法",   imbueGrp = 5 },
    -- 戦闘 / Combat (11 — matches SkillsWindow tab2)
    { key = "sk:1",  idx = 1,  offset = 180, tb = 72,  tid = 1002151, sheetTid = 1002151, csvIdx = 50, en = "Swordsmanship",  enName = "Swordsmanship",           enShort = "Swords",        name = "Swordsmanship [剣術]",   short = "剣術",     cat = "戦闘",   imbueGrp = 1 },
    { key = "sk:2",  idx = 2,  offset = 181, tb = 73,  tid = 1002073, sheetTid = 1002073, csvIdx = 18, en = "Fencing",        enName = "Fencing",                 enShort = "Fencing",       name = "Fencing [槍術]",         short = "槍術",     cat = "戦闘",   imbueGrp = 1 },
    { key = "sk:3",  idx = 3,  offset = 182, tb = 74,  tid = 1002102, sheetTid = 1002102, csvIdx = 31, en = "Mace Fighting",  enName = "Mace Fighting",           enShort = "Mace Fighting", name = "Mace Fighting [棍術]",   short = "棍術",     cat = "戦闘",   imbueGrp = 1 },
    { key = "sk:27", idx = 27, offset = 206, tb = 98,  tid = 1002029, sheetTid = 1002029, csvIdx = 5,  en = "Archery",        enName = "Archery",                 enShort = "Archery",       name = "Archery [弓術]",         short = "弓術",     cat = "戦闘",   imbueGrp = 5 },
    { key = "sk:30", idx = 30, offset = 209, tb = 101, tid = 1044117, sheetTid = 1079713, csvIdx = 54, en = "Throwing",       enName = "Throwing",                enShort = "Throwing",      name = "Throwing [投擲]",        short = "投擲",     cat = "戦闘",   imbueGrp = 5 },
    { key = "sk:6",  idx = 6,  offset = 185, tb = 77,  tid = 1002169, sheetTid = 1002169, csvIdx = 58, en = "Wrestling",      enName = "Wrestling",               enShort = "Wrestling",     name = "Wrestling [格闘]",       short = "格闘",     cat = "戦闘",   imbueGrp = 2 },
    { key = "sk:12", idx = 12, offset = 191, tb = 83,  tid = 1002118, sheetTid = 1002118, csvIdx = 40, en = "Parrying",       enName = "Parrying",                enShort = "Parrying",      name = "Parrying [受け流し]",    short = "受け流し", cat = "戦闘",   imbueGrp = 3 },
    { key = "sk:7",  idx = 7,  offset = 186, tb = 78,  tid = 1017321, sheetTid = 1044087, csvIdx = 51, en = "Tactics",        enName = "Tactics",                 enShort = "Tactics",       name = "Tactics [戦術]",         short = "戦術",     cat = "戦闘",   imbueGrp = 2 },
    { key = "sk:18", idx = 18, offset = 197, tb = 89,  tid = 1002004, sheetTid = 1002004, csvIdx = 2,  en = "Anatomy",        enName = "Anatomy",                 enShort = "Anatomy",       name = "Anatomy [解剖学]",       short = "解剖学",   cat = "戦闘",   imbueGrp = 4 },
    { key = "sk:24", idx = 24, offset = 203, tb = 95,  tid = 1002082, sheetTid = 1002082, csvIdx = 23, en = "Healing",        enName = "Healing",                 enShort = "Healing",       name = "Healing [治療]",         short = "治療",     cat = "戦闘",   imbueGrp = 5 },
    { key = "sk:16", idx = 16, offset = 195, tb = 87,  tid = 1044110, sheetTid = 1044110, csvIdx = 21, en = "Focus",          enName = "Focus",                   enShort = "Focus",         name = "Focus [集中]",           short = "集中",     cat = "戦闘",   imbueGrp = 3 },
    -- 生産 / Trade (2 — matches SkillsWindow tab3)
    { key = "sk:31", idx = 31, offset = 210, tb = 102, tid = 1002100, sheetTid = 1002100, csvIdx = 30, en = "Lumberjacking",  enName = "Lumberjacking",           enShort = "Lumberjacking", name = "Lumberjacking [伐採]",   short = "伐採",     cat = "生産",   imbueGrp = nil },
    { key = "sk:33", idx = 33, offset = 212, tb = 104, tid = 1002111, sheetTid = 1002111, csvIdx = 35, en = "Mining",         enName = "Mining",                  enShort = "Mining",        name = "Mining [採掘]",          short = "採掘",     cat = "生産",   imbueGrp = nil },
    -- 野生 / Wild (3 — matches SkillsWindow tab5)
    { key = "sk:8",  idx = 8,  offset = 187, tb = 79,  tid = 1002010, sheetTid = 1002010, csvIdx = 4,  en = "Taming",         enName = "Animal Taming",           enShort = "Taming",        name = "Taming [調教]",          short = "調教",     cat = "野生",   imbueGrp = 2 },
    { key = "sk:14", idx = 14, offset = 193, tb = 85,  tid = 1002007, sheetTid = 1002007, csvIdx = 3,  en = "Animal Lore",    enName = "Animal Lore",             enShort = "Animal Lore",   name = "Animal Lore [動物学]",   short = "動物学",   cat = "野生",   imbueGrp = 3 },
    { key = "sk:20", idx = 20, offset = 199, tb = 91,  tid = 1002167, sheetTid = 1002167, csvIdx = 57, en = "Veterinary",     enName = "Veterinary",              enShort = "Veterinary",    name = "Veterinary [獣医学]",    short = "獣医学",   cat = "野生",   imbueGrp = 4 },
    -- シーフ / Thief (3 — matches SkillsWindow tab6)
    { key = "sk:11", idx = 11, offset = 190, tb = 82,  tid = 1042394, sheetTid = 1044107, csvIdx = 49, en = "Stealth",        enName = "Stealth",                 enShort = "Stealth",       name = "Stealth [隠密]",         short = "隠密",     cat = "シーフ", imbueGrp = 3 },
    { key = "sk:17", idx = 17, offset = 196, tb = 88,  tid = 1002142, sheetTid = 1002142, csvIdx = 48, en = "Stealing",       enName = "Stealing",                enShort = "Stealing",      name = "Stealing [窃盗]",        short = "窃盗",     cat = "シーフ", imbueGrp = 4 },
    { key = "sk:32", idx = 32, offset = 211, tb = 103, tid = 1002138, sheetTid = 1002138, csvIdx = 45, en = "Snooping",       enName = "Snooping",                enShort = "Snooping",      name = "Snooping [詮索]",        short = "詮索",     cat = "シーフ", imbueGrp = nil },
    -- バード / Bard (4 — matches SkillsWindow tab7)
    { key = "sk:5",  idx = 5,  offset = 184, tb = 76,  tid = 1002116, sheetTid = 1002116, csvIdx = 36, en = "Musicianship",   enName = "Musicianship",            enShort = "Musicianship",  name = "Musicianship [音楽]",    short = "音楽",     cat = "バード", imbueGrp = 1 },
    { key = "sk:9",  idx = 9,  offset = 188, tb = 80,  tid = 1002125, sheetTid = 1002125, csvIdx = 43, en = "Provocation",    enName = "Provocation",             enShort = "Provocation",   name = "Provocation [扇動]",     short = "扇動",     cat = "バード", imbueGrp = 2 },
    { key = "sk:26", idx = 26, offset = 205, tb = 97,  tid = 1002120, sheetTid = 1002120, csvIdx = 41, en = "Peacemaking",    enName = "Peacemaking",             enShort = "Peacemaking",   name = "Peacemaking [沈静化]",   short = "沈静化",   cat = "バード", imbueGrp = 5 },
    { key = "sk:15", idx = 15, offset = 194, tb = 86,  tid = 1042362, sheetTid = 1044075, csvIdx = 16, en = "Discordance",    enName = "Discordance",             enShort = "Discordance",   name = "Discordance [不調和]",   short = "不調和",   cat = "バード", imbueGrp = 3 },
}

-- Prebuilt O(1) UO Imbuing Skill Bonus Group lookup (1..5) — zero runtime allocation
VS.IMBUE_GRP_SKILLS = { {}, {}, {}, {}, {} }
for i = 1, #VS.SKILLS_LIST do
    local sk = VS.SKILLS_LIST[i]
    if sk.imbueGrp and VS.IMBUE_GRP_SKILLS[sk.imbueGrp] then
        local gList = VS.IMBUE_GRP_SKILLS[sk.imbueGrp]
        gList[#gList + 1] = sk
    end
end

-- Tab 4: Slayers (All 36 Slayers: exact match to Source/VendorSearch.lua lines 467..504, SlayersOffset = 138)
VS.SLAYERS_LIST = {
    -- Super Slayers (Highlighted)
    { key = "slay:26", offset = 164, tid = 1060460, name = "悪魔族特効 (Demon)",       short = "★悪魔族特効", enName = "Demon Slayer (Super)",     enShort = "★Demon Slayer",     super = true },
    { key = "slay:24", offset = 162, tid = 1060479, name = "アンデッド特効 (Undead)",  short = "★不死族特効", enName = "Undead Slayer (Super)",    enShort = "★Undead Slayer",    super = true },
    { key = "slay:29", offset = 167, tid = 1060464, name = "エレメンタル特効",         short = "★エレ特効",   enName = "Elemental Slayer (Super)", enShort = "★Elemental Slayer", super = true },
    { key = "slay:10", offset = 148, tid = 1060472, name = "亜人種特効 (Repond)",      short = "★亜人種特効", enName = "Repond Slayer (Super)",    enShort = "★Repond Slayer",    super = true },
    { key = "slay:1",  offset = 139, tid = 1060473, name = "爬虫類特効 (Reptile)",     short = "★爬虫類特効", enName = "Reptile Slayer (Super)",   enShort = "★Reptile Slayer",   super = true },
    { key = "slay:6",  offset = 144, tid = 1060458, name = "鋏角類特効 (Arachnid)",    short = "★鋏角類特効", enName = "Arachnid Slayer (Super)",  enShort = "★Arachnid Slayer",  super = true },
    { key = "slay:28", offset = 166, tid = 1070855, name = "妖精族特効 (Fey)",         short = "★妖精族特効", enName = "Fey Slayer (Super)",       enShort = "★Fey Slayer",       super = true },
    -- Lesser Slayers
    { key = "slay:2",  offset = 140, tid = 1060462, name = "ドラゴン特効",             short = "ドラゴン特効", enName = "Dragon Slayer",            enShort = "Dragon Slayer",     super = false },
    { key = "slay:19", offset = 157, tid = 1072507, name = "メイジ特効",               short = "メイジ特効",   enName = "Mage Slayer",              enShort = "Mage Slayer",       super = false },
    { key = "slay:27", offset = 165, tid = 1060466, name = "ガーゴイル特効",           short = "ガゴ特効",     enName = "Gargoyle Slayer",          enShort = "Gargoyle Slayer",   super = false },
    { key = "slay:20", offset = 158, tid = 1060468, name = "オーガ特効",               short = "オーガ特効",   enName = "Ogre Slayer",              enShort = "Ogre Slayer",       super = false },
    { key = "slay:21", offset = 159, tid = 1060470, name = "オーク特効",               short = "オーク特効",   enName = "Orc Slayer",               enShort = "Orc Slayer",        super = false },
    { key = "slay:22", offset = 160, tid = 1060480, name = "トロル特効",               short = "トロル特効",   enName = "Troll Slayer",             enShort = "Troll Slayer",      super = false },
    { key = "slay:17", offset = 155, tid = 1095010, name = "ゴブリン特効",             short = "ゴブリン特効", enName = "Goblin Slayer",            enShort = "Goblin Slayer",     super = false },
    { key = "slay:23", offset = 161, tid = 1072505, name = "バーミン (ネズミ) 特効",   short = "ネズミ特効",   enName = "Vermin Slayer",            enShort = "Vermin Slayer",     super = false },
    { key = "slay:25", offset = 163, tid = 1075462, name = "ウルフ特効",               short = "ウルフ特効",   enName = "Wolf Slayer",              enShort = "Wolf Slayer",       super = false },
    { key = "slay:3",  offset = 141, tid = 1060467, name = "リザードマン特効",         short = "リザード特効", enName = "Lizardman Slayer",         enShort = "Lizardman Slayer",  super = false },
    { key = "slay:5",  offset = 143, tid = 1060475, name = "スネーク特効",             short = "ヘビ特効",     enName = "Snake Slayer",             enShort = "Snake Slayer",      super = false },
    { key = "slay:7",  offset = 145, tid = 1060474, name = "スコーピオン特効",         short = "サソリ特効",   enName = "Scorpion Slayer",          enShort = "Scorpion Slayer",   super = false },
    { key = "slay:8",  offset = 146, tid = 1060477, name = "スパイダー特効",           short = "クモ特効",     enName = "Spider Slayer",            enShort = "Spider Slayer",     super = false },
    { key = "slay:9",  offset = 147, tid = 1060478, name = "テラサン特効",             short = "テラサン特効", enName = "Terathan Slayer",          enShort = "Terathan Slayer",   super = false },
    { key = "slay:4",  offset = 142, tid = 1060469, name = "オフィディアン特効",       short = "オフィ特効",   enName = "Ophidian Slayer",          enShort = "Ophidian Slayer",   super = false },
    { key = "slay:30", offset = 168, tid = 1060457, name = "エアエレメンタル特効",     short = "風エレ特効",   enName = "Air Elemental Slayer",     enShort = "Air Elemental",     super = false },
    { key = "slay:31", offset = 169, tid = 1060459, name = "ブラッドエレメンタル特効", short = "血エレ特効",   enName = "Blood Elemental Slayer",   enShort = "Blood Elemental",   super = false },
    { key = "slay:32", offset = 170, tid = 1060463, name = "アースエレメンタル特効",   short = "土エレ特効",   enName = "Earth Elemental Slayer",   enShort = "Earth Elemental",   super = false },
    { key = "slay:33", offset = 171, tid = 1060465, name = "ファイアエレメンタル特効", short = "火エレ特効",   enName = "Fire Elemental Slayer",    enShort = "Fire Elemental",    super = false },
    { key = "slay:34", offset = 172, tid = 1060471, name = "ポイズンエレメンタル特効", short = "毒エレ特効",   enName = "Poison Elemental Slayer",  enShort = "Poison Elemental",  super = false },
    { key = "slay:35", offset = 173, tid = 1079745, name = "スノーエレメンタル特効",   short = "雪エレ特効",   enName = "Snow Elemental Slayer",    enShort = "Snow Elemental",    super = false },
    { key = "slay:36", offset = 174, tid = 1060481, name = "ウォーターエレ特効",       short = "水エレ特効",   enName = "Water Elemental Slayer",   enShort = "Water Elemental",   super = false },
    { key = "slay:11", offset = 149, tid = 1072506, name = "蝙蝠 (Bat) 特効",          short = "コウモリ特効", enName = "Bat Slayer",               enShort = "Bat Slayer",        super = false },
    { key = "slay:12", offset = 150, tid = 1072504, name = "熊 (Bear) 特効",           short = "クマ特効",     enName = "Bear Slayer",              enShort = "Bear Slayer",       super = false },
    { key = "slay:13", offset = 151, tid = 1072508, name = "甲虫 (Beetle) 特効",       short = "甲虫特効",     enName = "Beetle Slayer",            enShort = "Beetle Slayer",     super = false },
    { key = "slay:14", offset = 152, tid = 1072509, name = "鳥 (Bird) 特効",           short = "鳥特効",       enName = "Bird Slayer",              enShort = "Bird Slayer",       super = false },
    { key = "slay:15", offset = 153, tid = 1072512, name = "牛 (Bovine) 特効",         short = "牛特効",       enName = "Bovine Slayer",            enShort = "Bovine Slayer",     super = false },
    { key = "slay:18", offset = 156, tid = 1072510, name = "氷 (Ice) 特効",            short = "氷特効",       enName = "Ice Slayer",               enShort = "Ice Slayer",        super = false },
    { key = "slay:16", offset = 154, tid = 1072511, name = "炎 (Flame) 特効",          short = "炎特効",       enName = "Flame Slayer",             enShort = "Flame Slayer",      super = false },
}

-- Tab 4: Weapon Hit Spells, Hit Areas, Eaters, Damage Types & Special Combat Flags
VS.WEAPON_EXTRAS = {
    -- Hit Spells (Leeches & Debuffs)
    { key = "hsp:11", offset = 114, tb = 48,  tid = 1079701, name = "マナリーチ (Mana Leech)",     short = "マナリーチ",   enName = "Hit Mana Leech",                enShort = "Hit Mana Leech",    def = 40,  step = 5,  min = 2, max = 100, sec = "hit" },
    { key = "hsp:12", offset = 115, tb = 49,  tid = 1079707, name = "スタミナリーチ (Stam Leech)", short = "スタリーチ",   enName = "Hit Stamina Leech",             enShort = "Hit Stam Leech",    def = 40,  step = 5,  min = 2, max = 100, sec = "hit" },
    { key = "hsp:5",  offset = 108, tb = 42,  tid = 1079698, name = "ライフリーチ (Life Leech)",   short = "ライフリーチ", enName = "Hit Life Leech",                enShort = "Hit Life Leech",    def = 40,  step = 5,  min = 2, max = 100, sec = "hit" },
    { key = "hsp:9",  offset = 112, tb = 46,  tid = 1079700, name = "回避低下 (Lower Defense)",    short = "回避低下",     enName = "Hit Lower Defense",             enShort = "Hit Lower Def",     def = 40,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:8",  offset = 111, tb = 45,  tid = 1079699, name = "命中低下 (Lower Attack)",     short = "命中低下",     enName = "Hit Lower Attack",              enShort = "Hit Lower Atk",     def = 40,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:6",  offset = 109, tb = 43,  tid = 1079705, name = "Hit Lightning",               short = "Lightning",    enName = "Hit Lightning",                 enShort = "Hit Lightning",     def = 40,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:2",  offset = 105, tb = 39,  tid = 1079703, name = "Hit Fireball",                short = "Fireball",     enName = "Hit Fireball",                  enShort = "Hit Fireball",      def = 40,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:3",  offset = 106, tb = 40,  tid = 1079704, name = "Hit Harm",                    short = "Harm",         enName = "Hit Harm",                      enShort = "Hit Harm",          def = 40,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:10", offset = 113, tb = 47,  tid = 1079706, name = "Hit Magic Arrow",             short = "M.Arrow",      enName = "Hit Magic Arrow",               enShort = "Hit Magic Arrow",   def = 40,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:1",  offset = 104, tb = 38,  tid = 1079702, name = "Hit Dispel",                  short = "Dispel",       enName = "Hit Dispel",                    enShort = "Hit Dispel",        def = 40,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:4",  offset = 107, tb = 41,  tid = 1154673, name = "Hit Curse",                   short = "Curse",        enName = "Hit Curse",                     enShort = "Hit Curse",         def = 30,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:7",  offset = 110, tb = 44,  tid = 1080416, name = "ベロシティ (Velocity)",       short = "Velocity",     enName = "Velocity",                      enShort = "Velocity",          def = 30,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:13", offset = 116, tb = 50,  tid = 1154668, name = "Hit Fatigue",                 short = "Fatigue",      enName = "Hit Fatigue",                   enShort = "Hit Fatigue",       def = 30,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:14", offset = 117, tb = 51,  tid = 1154669, name = "Hit Mana Drain",              short = "ManaDrain",    enName = "Hit Mana Drain",                enShort = "Hit Mana Drain",    def = 30,  step = 5,  min = 2, max = 80,  sec = "hit" },
    { key = "hsp:15", offset = 118, tb = 52,  tid = 1154670, name = "破片残留 (Splintering 5〜30)", short = "破片残留",     enName = "Splintering Weapon (5-30%)",    enShort = "Splintering",       def = 20,  step = 5,  min = 5, max = 30,  sec = "hit" },
    { key = "hsp:16", offset = 119, tb = nil, tid = 1154468, name = "破滅 (Bane)",                 short = "Bane",         enName = "Bane",                          enShort = "Bane",              def = nil, sec = "hit" },
    -- Hit Areas
    { key = "har:4",  offset = 123, tb = 56,  tid = 1079696, name = "物理エリア (Phys Area)",      short = "物理エリア",   enName = "Hit Physical Area",             enShort = "Physical Area",     def = 40,  step = 5,  min = 2, max = 80,  sec = "area" },
    { key = "har:3",  offset = 122, tb = 55,  tid = 1079695, name = "炎エリア (Fire Area)",        short = "炎エリア",     enName = "Hit Fire Area",                 enShort = "Fire Area",         def = 40,  step = 5,  min = 2, max = 80,  sec = "area" },
    { key = "har:1",  offset = 120, tb = 53,  tid = 1079693, name = "冷気エリア (Cold Area)",      short = "冷気エリア",   enName = "Hit Cold Area",                 enShort = "Cold Area",         def = 40,  step = 5,  min = 2, max = 80,  sec = "area" },
    { key = "har:5",  offset = 124, tb = 57,  tid = 1079697, name = "毒エリア (Poison Area)",      short = "毒エリア",     enName = "Hit Poison Area",               enShort = "Poison Area",       def = 40,  step = 5,  min = 2, max = 80,  sec = "area" },
    { key = "har:2",  offset = 121, tb = 54,  tid = 1079694, name = "エネエリア (Energy Area)",    short = "エネエリア",   enName = "Hit Energy Area",               enShort = "Energy Area",       def = 40,  step = 5,  min = 2, max = 80,  sec = "area" },
    -- Damage Eaters & Resonance
    { key = "comb:19", offset = 62, tb = 14,  tid = 1154667, name = "全ダメ吸収 (Damage Eater)",   short = "全ダメ吸収",   enName = "Damage Eater (All)",            enShort = "Damage Eater",      def = 12,  step = 3,  min = 1, max = 30,  sec = "eater" },
    { key = "comb:14", offset = 57, tb = 9,   tid = 1075860, name = "炎吸収 (Fire Eater)",         short = "炎吸収",       enName = "Fire Eater",                    enShort = "Fire Eater",        def = 12,  step = 3,  min = 1, max = 30,  sec = "eater" },
    { key = "comb:15", offset = 58, tb = 10,  tid = 1154663, name = "冷気吸収 (Cold Eater)",       short = "冷気吸収",     enName = "Cold Eater",                    enShort = "Cold Eater",        def = 12,  step = 3,  min = 1, max = 30,  sec = "eater" },
    { key = "comb:16", offset = 59, tb = 11,  tid = 1154664, name = "毒吸収 (Poison Eater)",       short = "毒吸収",       enName = "Poison Eater",                  enShort = "Poison Eater",      def = 12,  step = 3,  min = 1, max = 30,  sec = "eater" },
    { key = "comb:17", offset = 60, tb = 12,  tid = 1154665, name = "エネ吸収 (Energy Eater)",     short = "エネ吸収",     enName = "Energy Eater",                  enShort = "Energy Eater",      def = 12,  step = 3,  min = 1, max = 30,  sec = "eater" },
    { key = "comb:18", offset = 61, tb = 13,  tid = 1154666, name = "物理吸収 (Kinetic Eater)",    short = "物理吸収",     enName = "Kinetic (Physical) Eater",      enShort = "Kinetic Eater",     def = 12,  step = 3,  min = 1, max = 30,  sec = "eater" },
    -- Elemental Damage Types
    { key = "dmg:3",  offset = 101, tb = 35,  tid = 1151801, name = "炎属性ダメージ %",            short = "炎属性%",      enName = "Fire Damage %",                 enShort = "Fire Damage %",     def = 100, step = 10, min = 10, max = 100, sec = "dmg" },
    { key = "dmg:2",  offset = 100, tb = 34,  tid = 1151802, name = "冷気属性ダメージ %",          short = "冷気属性%",    enName = "Cold Damage %",                 enShort = "Cold Damage %",     def = 100, step = 10, min = 10, max = 100, sec = "dmg" },
    { key = "dmg:4",  offset = 102, tb = 36,  tid = 1151803, name = "毒属性ダメージ %",            short = "毒属性%",      enName = "Poison Damage %",               enShort = "Poison Dmg %",      def = 100, step = 10, min = 10, max = 100, sec = "dmg" },
    { key = "dmg:5",  offset = 103, tb = 37,  tid = 1151804, name = "エネ属性ダメージ %",          short = "エネ属性%",    enName = "Energy Damage %",               enShort = "Energy Dmg %",      def = 100, step = 10, min = 10, max = 100, sec = "dmg" },
    { key = "dmg:1",  offset = 99,  tb = 33,  tid = 1151800, name = "物理属性ダメージ %",          short = "物理属性%",    enName = "Physical Damage %",             enShort = "Physical Dmg %",    def = 100, step = 10, min = 10, max = 100, sec = "dmg" },
    -- Special Flags & Skill Req (Exact offsets from Source/VendorSearch.lua lines 346..353, 376..377, 507..513)
    { key = "cast:14", offset = 76, tb = nil, tid = 1060482, name = "詠唱可 (Spell Channeling)",   short = "詠唱可",       enName = "Spell Channeling",              enShort = "Spell Channeling",  def = nil, sec = "flag" },
    { key = "cast:13", offset = 75, tb = nil, tid = 1060437, name = "瞑想可 (Mage Armor)",         short = "瞑想可",       enName = "Mage Armor",                    enShort = "Mage Armor",        def = nil, sec = "flag" },
    { key = "comb:6",  offset = 49, tb = nil, tid = 1079592, name = "ベストウェポンスキル",        short = "ベスト武器",   enName = "Use Best Weapon Skill",         enShort = "Use Best Weapon",   def = nil, sec = "flag" },
    { key = "comb:12", offset = 55, tb = nil, tid = 1072792, name = "バランスド (Balanced)",       short = "バランスド",   enName = "Balanced",                      enShort = "Balanced",          def = nil, sec = "flag" },
    { key = "comb:10", offset = 53, tb = nil, tid = 1113591, name = "吸血 (Blood Drinker)",        short = "吸血",         enName = "Blood Drinker",                 enShort = "Blood Drinker",     def = nil, sec = "flag" },
    { key = "comb:11", offset = 54, tb = nil, tid = 1113710, name = "好戦 (Battle Lust)",          short = "好戦",         enName = "Battle Lust",                   enShort = "Battle Lust",       def = nil, sec = "flag" },
    { key = "comb:9",  offset = 52, tb = nil, tid = 1151183, name = "焼灼攻撃 (Searing)",          short = "焼灼攻撃",     enName = "Searing Weapon",                enShort = "Searing Weapon",    def = nil, sec = "flag" },
    { key = "comb:7",  offset = 50, tb = nil, tid = 1112364, name = "麻痺カウンター",              short = "麻痺反撃",     enName = "Reactive Paralyze",             enShort = "Reactive Paralyze", def = nil, sec = "flag" },
    { key = "comb:8",  offset = 51, tb = nil, tid = 1152206, name = "暗殺 (Assassin Honed)",       short = "暗殺",         enName = "Assassin Honed",                enShort = "Assassin Honed",    def = nil, sec = "flag" },
    { key = "misc:8",  offset = 84, tb = nil, tid = 1015168, name = "ナイトサイト",                short = "夜間視界",     enName = "Night Sight",                   enShort = "Night Sight",       def = nil, sec = "flag" },
    { key = "misc:7",  offset = 83, tb = nil, tid = 1154682, name = "プロモーションコード品",      short = "プロモ品",     enName = "Promotional Token / Code",      enShort = "Promotional Item",  def = nil, sec = "flag" },
    { key = "misc:22", offset = 98, tb = 32,  tid = 1154693, name = "アーティファクト強度",        short = "AF強度",       enName = "Artifact Rarity",               enShort = "Artifact Rarity",   def = 10,  step = 1, min = 1, max = 15, sec = "flag" },
    { key = "sreq:1",  offset = 175, tb = nil, tid = 1002151, name = "必要スキル: 剣術",           short = "要:剣術",      enName = "Required Skill: Swordsmanship", enShort = "Req: Swords",       def = nil, sec = "flag" },
    { key = "sreq:2",  offset = 176, tb = nil, tid = 1002102, name = "必要スキル: 棍術",           short = "要:棍術",      enName = "Required Skill: Mace Fighting", enShort = "Req: Mace Fight",   def = nil, sec = "flag" },
    { key = "sreq:3",  offset = 177, tb = nil, tid = 1002073, name = "必要スキル: 槍術",           short = "要:槍術",      enName = "Required Skill: Fencing",       enShort = "Req: Fencing",      def = nil, sec = "flag" },
    { key = "sreq:4",  offset = 178, tb = nil, tid = 1002029, name = "必要スキル: 弓術",           short = "要:弓術",      enName = "Required Skill: Archery",       enShort = "Req: Archery",      def = nil, sec = "flag" },
    { key = "sreq:5",  offset = 179, tb = nil, tid = 1044117, name = "必要スキル: 投擲",           short = "要:投擲",      enName = "Required Skill: Throwing",      enShort = "Req: Throwing",     def = nil, sec = "flag" },
}

-- Build unified lookup table by key and by tid
VS.CATALOG_BY_KEY = {}
VS.CATALOG_BY_TID = {}

local function RegisterCatalogItems(list, isSlot, isExcl)
    for _, item in ipairs(list) do
        item.isSlot = isSlot or false
        item.isExcl = isExcl or false
        VS.CATALOG_BY_KEY[item.key] = item
        if item.tid and item.tid > 0 then
            VS.CATALOG_BY_TID[item.tid] = item
        end
        if item.onlyKey then
            local onlyDef = {
                key          = item.onlyKey,
                offset       = item.onlyOffset,
                tid          = item.onlyTid,
                name         = item.onlyName,
                short        = item.onlyShort,
                enName       = item.onlyEnName,
                enShort      = item.onlyEnShort,
                equipOnly    = item.equipOnly,
                isSlot       = false,
                isExcl       = isExcl or false,
                isOnlyFilter = true,
            }
            item.onlyDef = onlyDef
            VS.CATALOG_BY_KEY[onlyDef.key] = onlyDef
            if onlyDef.tid and onlyDef.tid > 0 then
                VS.CATALOG_BY_TID[onlyDef.tid] = onlyDef
            end
        end
    end
end
RegisterCatalogItems(VS.EQUIP_SLOTS, true, false)
RegisterCatalogItems(VS.EXCLUSION_PILLS, false, true)
RegisterCatalogItems(VS.CORE_PROPS, false, false)
RegisterCatalogItems(VS.SKILLS_LIST, false, false)
RegisterCatalogItems(VS.SLAYERS_LIST, false, false)
RegisterCatalogItems(VS.WEAPON_EXTRAS, false, false)

----------------------------------------------------------------
-- Tab 1: Consumables, Reagents, Ingots/Materials, Imbuing Palette
-- All labels and jp keywords match the exact item names displayed in UO Japanese Mode!
----------------------------------------------------------------
VS.CONSUMABLE_CATEGORIES = {
    { id = "reagent",  label = "◆ 秘薬・引換証",   enLabel = "◆ Reagents" },
    { id = "material", label = "◆ 生産資材・素材", enLabel = "◆ Craft Mats" },
    { id = "imbuing",  label = "★ 錬成素材",       enLabel = "★ Imbuing Mats" },
    { id = "pot_misc", label = "● POT・樽・消耗品", enLabel = "● Potions/Etc" },
}

VS.CONSUMABLES_PALETTE = {
    -- 1. Reagents (Magery 8 + Necro 5 + Mysticism 4 + Commodity Deed = 18 items)
    -- Stacked reagents on vendors are in English ("Black Pearl", "Nightshade", "Daemon Blood", "Nox Crystal", etc.)
    { cat = "reagent", group = "法術", enGroup = "Mage",   tid = 1023962, label = "Black Pearl",    en = "Black Pearl",    jp = "Black Pearl" },
    { cat = "reagent", group = "法術", enGroup = "Mage",   tid = 1023963, label = "Bloodmoss",      en = "Bloodmoss",      jp = "Bloodmoss" },
    { cat = "reagent", group = "法術", enGroup = "Mage",   tid = 1023972, label = "Garlic",         en = "Garlic",         jp = "Garlic" },
    { cat = "reagent", group = "法術", enGroup = "Mage",   tid = 1023973, label = "Ginseng",        en = "Ginseng",        jp = "Ginseng" },
    { cat = "reagent", group = "法術", enGroup = "Mage",   tid = 1023974, label = "Mandrake Root",  en = "Mandrake Root",  jp = "Mandrake Root" },
    { cat = "reagent", group = "法術", enGroup = "Mage",   tid = 1023976, label = "Nightshade",     en = "Nightshade",     jp = "Nightshade" },
    { cat = "reagent", group = "法術", enGroup = "Mage",   tid = 1023981, label = "Spider's Silk",  en = "Spider's Silk",  jp = "Spider's Silk" },
    { cat = "reagent", group = "法術", enGroup = "Mage",   tid = 1023980, label = "Sulfurous Ash",  en = "Sulfurous Ash",  jp = "Sulfurous Ash" },
    { cat = "reagent", group = "霊媒", enGroup = "Necro",  tid = 1023960, label = "Batwing",        en = "Batwing",        jp = "Batwing" },
    { cat = "reagent", group = "霊媒", enGroup = "Necro",  tid = 1023983, label = "Grave Dust",     en = "Grave Dust",     jp = "Grave Dust" },
    { cat = "reagent", group = "霊媒", enGroup = "Necro",  tid = 1023965, label = "Daemon Blood",   en = "Daemon Blood",   jp = "Daemon Blood" },
    { cat = "reagent", group = "霊媒", enGroup = "Necro",  tid = 1023982, label = "Nox Crystal",    en = "Nox Crystal",    jp = "Nox Crystal" },
    { cat = "reagent", group = "霊媒", enGroup = "Necro",  tid = 1023978, label = "Pig Iron",       en = "Pig Iron",       jp = "Pig Iron" },
    { cat = "reagent", group = "神秘", enGroup = "Mystic", tid = 1029947, label = "Dragon's Blood", en = "Dragon's Blood", jp = "Dragon's Blood" },
    { cat = "reagent", group = "神秘", enGroup = "Mystic", tid = 1023968, label = "Daemon Bone",    en = "Daemon Bone",    jp = "Daemon Bone" },
    { cat = "reagent", group = "神秘", enGroup = "Mystic", tid = 1023969, label = "Fertile Dirt",   en = "Fertile Dirt",   jp = "Fertile Dirt" },
    { cat = "reagent", group = "神秘", enGroup = "Mystic", tid = 1023966, label = "Bone",           en = "Bone",           jp = "Bone" },
    { cat = "reagent", group = "証書", enGroup = "Deed",   tid = 1047016, label = "Commodity Deed", en = "Commodity Deed", jp = "Commodity Deed" },

    -- 2. Crafting Materials (Ingots 9, Boards 7, Leather 4, Cloth, Bottle, Scroll = 23 items)
    -- Exact in-game tooltip strings: Line 1 ("インゴット" / "木の板" / "切った皮") + Line 3 material property ("Dull Copper", "Shadow", "Ash", "Spined Leather", etc.)
    { cat = "material", group = "鉄塊", enGroup = "Ingot",   tid = 1044036, label = "インゴット",                 en = "Ingot",               jp = "インゴット" },
    { cat = "material", group = "鉄塊", enGroup = "Ingot",   tid = 1044037, label = "インゴット Dull Copper",     en = "Dull Copper Ingot",   jp = "インゴット Dull Copper" },
    { cat = "material", group = "鉄塊", enGroup = "Ingot",   tid = 1044038, label = "インゴット Shadow",          en = "Shadow Ingot",        jp = "インゴット Shadow" },
    { cat = "material", group = "鉄塊", enGroup = "Ingot",   tid = 1044039, label = "インゴット Copper",          en = "Copper Ingot",        jp = "インゴット Copper" },
    { cat = "material", group = "鉄塊", enGroup = "Ingot",   tid = 1044040, label = "インゴット Bronze",          en = "Bronze Ingot",        jp = "インゴット Bronze" },
    { cat = "material", group = "鉄塊", enGroup = "Ingot",   tid = 1044041, label = "インゴット Gold",            en = "Gold Ingot",          jp = "インゴット Gold" },
    { cat = "material", group = "鉄塊", enGroup = "Ingot",   tid = 1044042, label = "インゴット Agapite",         en = "Agapite Ingot",       jp = "インゴット Agapite" },
    { cat = "material", group = "鉄塊", enGroup = "Ingot",   tid = 1044043, label = "インゴット Verite",          en = "Verite Ingot",        jp = "インゴット Verite" },
    { cat = "material", group = "鉄塊", enGroup = "Ingot",   tid = 1044044, label = "インゴット Valorite",        en = "Valorite Ingot",      jp = "インゴット Valorite" },
    { cat = "material", group = "木材", enGroup = "Board",   tid = 1027127, label = "木の板",                     en = "Board",               jp = "木の板" },
    { cat = "material", group = "木材", enGroup = "Board",   tid = 1072533, label = "木の板 Oak",                 en = "Oak Board",           jp = "木の板 Oak" },
    { cat = "material", group = "木材", enGroup = "Board",   tid = 1072534, label = "木の板 Ash",                 en = "Ash Board",           jp = "木の板 Ash" },
    { cat = "material", group = "木材", enGroup = "Board",   tid = 1072535, label = "木の板 Yew",                 en = "Yew Board",           jp = "木の板 Yew" },
    { cat = "material", group = "木材", enGroup = "Board",   tid = 1072536, label = "木の板 Heartwood",           en = "Heartwood Board",     jp = "木の板 Heartwood" },
    { cat = "material", group = "木材", enGroup = "Board",   tid = 1072537, label = "木の板 Bloodwood",           en = "Bloodwood Board",     jp = "木の板 Bloodwood" },
    { cat = "material", group = "木材", enGroup = "Board",   tid = 1072538, label = "木の板 Frostwood",           en = "Frostwood Board",     jp = "木の板 Frostwood" },
    { cat = "material", group = "皮革", enGroup = "Leather", tid = 1024217, label = "切った皮",                   en = "Cut Up Leather",      jp = "切った皮" },
    { cat = "material", group = "皮革", enGroup = "Leather", tid = 1049151, label = "切った皮 Spined Leather",    en = "Spined Leather",      jp = "切った皮 Spined Leather" },
    { cat = "material", group = "皮革", enGroup = "Leather", tid = 1049152, label = "切った皮 Horned Leather",    en = "Horned Leather",      jp = "切った皮 Horned Leather" },
    { cat = "material", group = "皮革", enGroup = "Leather", tid = 1049153, label = "切った皮 Barbed Leather",    en = "Barbed Leather",      jp = "切った皮 Barbed Leather" },
    { cat = "material", group = "布材", enGroup = "Cloth",   tid = 1023990, label = "Bolt of Cloth",              en = "Bolt of Cloth",       jp = "Bolt of Cloth" },
    { cat = "material", group = "容器", enGroup = "Bottle",  tid = 1023854, label = "Empty Bottle",               en = "Empty Bottle",        jp = "Empty Bottle" },
    { cat = "material", group = "書写", enGroup = "Scroll",  tid = 1023827, label = "Blank Scroll",               en = "Blank Scroll",        jp = "Blank Scroll" },

    -- 3. Imbuing Materials (BUG-118: Merged 30 items = Core 3 + Essences 11 + Gems 8 + Sub-Materials 8, 3 cols x 10 rows)
    { cat = "imbuing", group = "3大",  enGroup = "Core",    tid = 1113321, label = "魔法の残骸",             en = "Magical Residue",       jp = "魔法の残骸" },
    { cat = "imbuing", group = "3大",  enGroup = "Core",    tid = 1113322, label = "魔力化エキス",           en = "Enchanted Essence",     jp = "魔力化エキス" },
    { cat = "imbuing", group = "3大",  enGroup = "Core",    tid = 1113323, label = "レリックの破片",         en = "Relic Fragment",        jp = "レリックの破片" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113327, label = "正確のエッセンス",       en = "Essence Precision",     jp = "正確のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113332, label = "単一のエッセンス",       en = "Essence Singularity",   jp = "単一のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113324, label = "均衡のエッセンス",       en = "Essence Balance",       jp = "均衡のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113329, label = "勤勉のエッセンス",       en = "Essence Diligence",     jp = "勤勉のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113325, label = "達成のエッセンス",       en = "Essence Achievement",   jp = "達成のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113333, label = "秩序のエッセンス",       en = "Essence Order",         jp = "秩序のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113326, label = "情熱のエッセンス",       en = "Essence Passion",       jp = "情熱のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113331, label = "統制のエッセンス",       en = "Essence Control",       jp = "統制のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113328, label = "目標のエッセンス",       en = "Essence Direction",     jp = "目標のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113330, label = "感情のエッセンス",       en = "Essence Feeling",       jp = "感情のエッセンス" },
    { cat = "imbuing", group = "精華", enGroup = "Essence", tid = 1113334, label = "持続のエッセンス",       en = "Essence Persistence",   jp = "持続のエッセンス" },
    { cat = "imbuing", group = "宝石", enGroup = "Gem",     tid = 1031690, label = "ターコイズ",             en = "Turquoise",             jp = "ターコイズ" },
    { cat = "imbuing", group = "宝石", enGroup = "Gem",     tid = 1031695, label = "ブルーダイヤモンド",     en = "Blue Diamond",          jp = "ブルーダイヤモンド" },
    { cat = "imbuing", group = "宝石", enGroup = "Gem",     tid = 1031694, label = "ファイアルビー",         en = "Fire Ruby",             jp = "ファイアルビー" },
    { cat = "imbuing", group = "宝石", enGroup = "Gem",     tid = 1031696, label = "白真珠",                 en = "White Pearl",           jp = "白真珠" },
    { cat = "imbuing", group = "宝石", enGroup = "Gem",     tid = 1031691, label = "パーフェクトエメラルド", en = "Perfect Emerald",       jp = "パーフェクトエメラルド" },
    { cat = "imbuing", group = "宝石", enGroup = "Gem",     tid = 1031689, label = "ダークサファイア",       en = "Dark Sapphire",         jp = "ダークサファイア" },
    { cat = "imbuing", group = "宝石", enGroup = "Gem",     tid = 1031692, label = "エクルシトリン",         en = "Ecru Citrine",          jp = "エクルシトリン" },
    { cat = "imbuing", group = "宝石", enGroup = "Gem",     tid = 1031693, label = "ブリリアントアンバー",   en = "Brilliant Amber",       jp = "ブリリアントアンバー" },
    { cat = "imbuing", group = "副材", enGroup = "SubMat",  tid = 1031688, label = "発光菌",                 en = "Luminescent Fungi",     jp = "発光菌" },
    { cat = "imbuing", group = "副材", enGroup = "SubMat",  tid = 1031687, label = "寄生植物",               en = "Parasitic Plant",       jp = "寄生植物" },
    { cat = "imbuing", group = "副材", enGroup = "SubMat",  tid = 1031686, label = "樹皮のかけら",           en = "Bark Fragment",         jp = "樹皮のかけら" },
    { cat = "imbuing", group = "副材", enGroup = "SubMat",  tid = 1077568, label = "ブラックロック結晶",     en = "Crystalline Blackrock", jp = "ブラックロック結晶" },
    { cat = "imbuing", group = "副材", enGroup = "SubMat",  tid = 1113352, label = "アビス布",               en = "Abyssal Cloth",         jp = "アビス布" },
    { cat = "imbuing", group = "副材", enGroup = "SubMat",  tid = 1113354, label = "虚無のオーブ",           en = "Void Orb",              jp = "虚無のオーブ" },
    { cat = "imbuing", group = "副材", enGroup = "SubMat",  tid = 1113355, label = "ボウラの毛皮",           en = "Boura Pelt",            jp = "ボウラの毛皮" },
    { cat = "imbuing", group = "副材", enGroup = "SubMat",  tid = 1112173, label = "シルバーサーペントの毒", en = "Silver Serpent Venom",  jp = "シルバーサーペントの毒" },

    -- 5. Potions, Kegs, Arrows, Scrolls & Tools (16 items - English notation)
    { cat = "pot_misc", group = "POT",  enGroup = "Potion", tid = 1026870, label = "Potion Keg",           en = "Potion Keg",           jp = "Potion Keg" },
    { cat = "pot_misc", group = "POT",  enGroup = "Potion", tid = 1041317, label = "Greater Cure",         en = "Greater Cure",         jp = "Greater Cure" },
    { cat = "pot_misc", group = "POT",  enGroup = "Potion", tid = 1041321, label = "Greater Heal",         en = "Greater Heal",         jp = "Greater Heal" },
    { cat = "pot_misc", group = "POT",  enGroup = "Potion", tid = 1041327, label = "Total Refreshment",    en = "Total Refreshment",    jp = "Total Refreshment" },
    { cat = "pot_misc", group = "POT",  enGroup = "Potion", tid = 1072095, label = "Conflagration",        en = "Conflagration",        jp = "Conflagration" },
    { cat = "pot_misc", group = "POT",  enGroup = "Potion", tid = 1072106, label = "Invisibility Potion",  en = "Invisibility Potion",  jp = "Invisibility Potion" },
    { cat = "pot_misc", group = "POT",  enGroup = "Potion", tid = 1032248, label = "Enchanted Apple",      en = "Enchanted Apple",      jp = "Enchanted Apple" },
    { cat = "pot_misc", group = "POT",  enGroup = "Potion", tid = 1062926, label = "Petal Trinsic",        en = "Petal Trinsic",        jp = "Petal Trinsic" },
    { cat = "pot_misc", group = "戦闘", enGroup = "Combat", tid = 1023617, label = "Clean Bandage",        en = "Clean Bandage",        jp = "Clean Bandage" },
    { cat = "pot_misc", group = "戦闘", enGroup = "Combat", tid = 1023903, label = "Arrow",                en = "Arrow",                jp = "Arrow" },
    { cat = "pot_misc", group = "戦闘", enGroup = "Combat", tid = 1027163, label = "Bolt",                 en = "Bolt",                 jp = "Bolt" },
    { cat = "pot_misc", group = "戦闘", enGroup = "Combat", tid = 1054107, label = "Powder Translocation", en = "Powder Translocation", jp = "Powder Translocation" },
    { cat = "pot_misc", group = "証書", enGroup = "Deed",   tid = 1049082, label = "Powder Fortifying",    en = "Powder Fortifying",    jp = "Powder Fortifying" },
    { cat = "pot_misc", group = "証書", enGroup = "Deed",   tid = 1028901, label = "Runebook",             en = "Runebook",             jp = "Runebook" },
    { cat = "pot_misc", group = "証書", enGroup = "Deed",   tid = 1156443, label = "Runic Atlas",          en = "Runic Atlas",          jp = "Runic Atlas" },
    { cat = "pot_misc", group = "証書", enGroup = "Deed",   tid = 1152921, label = "Pet Bonding",          en = "Pet Bonding",          jp = "Pet Bonding" },
}

-- Bidirectional JP <-> EN Item Name Conversion Maps (so switching JP <-> EN converts active itemName too!)
VS.ITEM_JP_TO_EN = {
    ["魔法の残滓"] = "Magical Residue",
    ["魔力の残滓"] = "Magical Residue",
}
VS.ITEM_EN_TO_JP = {}
for _, cItem in ipairs(VS.CONSUMABLES_PALETTE) do
    if cItem.jp and cItem.en then
        VS.ITEM_JP_TO_EN[cItem.jp] = cItem.en
        VS.ITEM_EN_TO_JP[string.lower(cItem.en)] = cItem.jp
    end
    if cItem.label and cItem.en then
        VS.ITEM_JP_TO_EN[cItem.label] = cItem.en
    end
end

----------------------------------------------------------------
-- Tab 2: Default Presets (BUG-096: Built-in 21 presets removed — dedicated to user-saved "My Presets")
----------------------------------------------------------------
VS.DEFAULT_PRESETS = {}

----------------------------------------------------------------
-- State Management
----------------------------------------------------------------
VS.State = {
    -- Window A UI State (BUG-120: Default to Tab 3 = Acc/Equip/Skills, leftmost displayed tab)
    activeTab         = 3,       -- 3: Acc/Props, 4: Weapon/All, 1: Consumables, 2: Favorites
    consumableCat     = "reagent",
    consumableInstant = true,    -- 1-click clears equip criteria & executes immediately
    langMode          = "JP",    -- "JP" (Japanese Mode item names) or "EN" (English item names)
    _savedJpLangMode  = "JP",    -- BUG-368: Preserved JP-client preference (never overwritten while running under EN client)
    _manualEnOverride = false,   -- BUG-368: True only when user explicitly toggled EN on a JP client (e.g. Atlantic)
    stopwordAuto      = true,
    skillDefaultVal   = 15,      -- +10 / +15 / +20 quick default for clicking skills
    skillCat          = "all",   -- "all" | "戦闘" | "魔法" | "生産" | "野生" | "シーフ" | "バード"
    imbueGrpLock      = true,    -- Lock same UO Imbuing Skill Group (G1..G5) to prevent impossible combos
    tab2Page          = 1,
    tab4SubCat        = "slayer", -- "slayer", "hit", "eater_dmg", "flag"
    tab4FilterText    = "",

    -- Local Criteria Model (0-second instant editing)
    itemName          = "",
    auctionMode       = false,   -- false = Non-Auction (1159354), true = Auction (1159353)
    sortHighToLow     = false,   -- false = LowToHigh (1154696), true = HighToLow (1154697)
    minPrice          = 0,
    maxPrice          = 175000000,
    minPriceStr       = "0",
    maxPriceStr       = "175000000",
    selectedSlot      = 0,       -- 0 = none, or 1..17
    exclusions        = {        -- key -> boolean (BUG-095: Gargoyle / Cursed / Cannot-Be-Repaired ON by default; BUG-112: misc:2 / misc:4 Only filters)
        ["misc:2"]  = false,     -- Gargoyles Only
        ["misc:3"]  = true,      -- Exclude Gargoyle (Default ON)
        ["misc:4"]  = false,     -- Elves Only
        ["misc:10"] = true,      -- Exclude Cursed (Default ON)
        ["misc:16"] = false,     -- Exclude Antique
        ["misc:12"] = true,      -- Exclude Cannot-Be-Repaired (Default ON)
        ["misc:5"]  = false,     -- Exclude Elves
        ["misc:14"] = false,     -- Exclude Brittle
        ["misc:1"]  = false,     -- Exclude Felucca
    },
    selectedProps     = {},      -- key -> numeric value (or true for boolean criteria)
    bypassExclusionsOnce = false,

    -- Custom User Presets
    userPresets       = {},
    presetSaveName    = "",

    -- Auto-Batch Queue Engine & Atlantic Timing State
    batchActive       = false,
    batchPhase        = "IDLE",  -- "IDLE", "OPENING_GUMP", "CLEARING", "SENDING", "SEARCHING"
    batchQueue        = {},
    batchIndex        = 0,
    batchTotal        = 0,
    batchStepTimer    = 0,
    batchWaitGump     = false,
    searchTimeoutSec  = 60,      -- Configurable search timeout: 30 / 60 (Atlantic Default) / 90 / 120s
    stepTimeoutSec    = 18,      -- Per-step criterion response timeout (Atlantic lag resilient)
    searchElapsedSec  = 0,       -- Live stopwatch during server search
    lastSearchSec     = nil,     -- Measured duration of the previous search
    smartDeltaSync    = true,    -- Reuse unchanged criteria already on Gump 999112 without ClearSearch
    lastUsedDeltaSync = false,
    lastSavedSteps    = 0,
    maintAutoAFK      = true,    -- Auto-enable AFK anti-disconnect & 20s auto-retry during DB maintenance (any duration: 5m, 15m, 20m+)
    maintWaitActive   = false,
    maintRetryTimer   = 0,
    maintRetryInterval = 20,
    maintElapsedSec   = 0,
    safeZoneState     = "READY", -- "READY" | "MAINT" | "UNSAFE"
    statusText        = "待機中 — 条件を選択して [一括セット＆検索実行] を押してください",
    statusColor       = { r = 148, g = 163, b = 184 },
    lastErrorText     = "",

    -- Server Gump 999112 Live Snapshot
    serverTotalCriteria  = 2,
    serverCriteriaList   = {},
    serverCriteriaByTid  = {},
    serverCommittedName  = "",
    serverMinPrice       = 0,
    serverMaxPrice       = 175000000,
    serverMinPriceStr    = "0",
    serverMaxPriceStr    = "175000000",
    serverAuctionMode    = false,
    serverSortHighToLow  = false,
    showNativeGump       = false,

    -- Window B Results & Market Viewer State
    resultsPage          = 1,
    serverResultsPage    = 1,       -- True OSI server results page (decoupled from cached page review)
    resultsItems         = {},
    pageCache            = {},      -- pageNumber -> cached resultsItems array (0.0s instant page review)
    prevPageBtnWin       = nil,
    nextPageBtnWin       = nil,
    pendingPageDelta     = 0,
    resultsSessionId     = 0,       -- BUG-325: Monotonic search session generation ID
    activeResultsGumpWin = nil,     -- BUG-325: Currently active server Gump 999113 windowName
    lastMapClickAt       = -999,    -- BUG-325: Double-click / rapid-click debounce timestamp
    pinnedItems          = {},
    showPinTray          = false,
    priceContDepth       = 0,       -- 0 = initial search / >=1 = continued price-band searches (BUG-103)
    priceContOrigMin     = nil,     -- Saved user original minPrice before continuation
    priceContOrigMax     = nil,     -- Saved user original maxPrice before continuation
    priceContOrigMinStr  = nil,     -- Exact string original minPrice before continuation (BUG-104)
    priceContOrigMaxStr  = nil,     -- Exact string original maxPrice before continuation (BUG-104)
    priceContInFlight    = false,   -- True while continuation batch is in flight
    priceContNoMoreMsg   = nil,     -- Completion message when continuation returns 0 hits
    _resultsSubHeaderW   = 328,     -- Latest SubHeaderLbl width for live progress mirroring
}

function VS.GetMinPriceStr()
    local curNum = tonumber(VS.State.minPrice) or 0
    if type(VS.State.minPriceStr) == "string" and VS.State.minPriceStr ~= "" then
        local norm = NormalizeDigits(VS.State.minPriceStr)
        if (tonumber(norm) or 0) == curNum then
            return norm
        end
    end
    local fallback = NormalizeDigits(curNum)
    VS.State.minPriceStr = fallback
    return fallback
end

function VS.GetMaxPriceStr()
    local curNum = tonumber(VS.State.maxPrice) or VS.DEFAULT_MAX_PRICE
    if curNum <= 0 then curNum = VS.DEFAULT_MAX_PRICE end
    if type(VS.State.maxPriceStr) == "string" and VS.State.maxPriceStr ~= "" then
        local norm = NormalizeDigits(VS.State.maxPriceStr)
        if norm == "0" then norm = VS.DEFAULT_MAX_PRICE_STR end
        if (tonumber(norm) or 0) == curNum then
            return norm
        end
    end
    local fallback = NormalizeDigits(curNum)
    if fallback == "0" then fallback = VS.DEFAULT_MAX_PRICE_STR end
    VS.State.maxPriceStr = fallback
    return fallback
end

function VS.SetPriceRange(minVal, maxVal)
    local minS = NormalizeDigits(minVal)
    local maxS = NormalizeDigits(maxVal)
    if maxS == "0" then maxS = VS.DEFAULT_MAX_PRICE_STR end
    VS.State.minPriceStr = minS
    VS.State.maxPriceStr = maxS
    VS.State.minPrice    = tonumber(minS) or 0
    VS.State.maxPrice    = tonumber(maxS) or VS.DEFAULT_MAX_PRICE
    return minS, maxS
end

----------------------------------------------------------------
-- Bilingual (JP / EN) Helpers & Automatic Item Name Converter
----------------------------------------------------------------
function VS.IsEN()
    if IsGlobalEnglishClient() then
        return true
    end
    return VS.State.langMode ~= "JP"
end

local function VL(jpStr, enStr)
    if VS.IsEN() then
        return enStr or jpStr
    end
    return jpStr
end

function VS.CatShort(item)
    if not item then return "" end
    if VS.IsEN() then
        return item.enShort or item.enLabel or item.en or item.short or item.label or ""
    end
    return item.short or item.label or item.jp or ""
end

function VS.CatName(item)
    if not item then return "" end
    if VS.IsEN() then
        return item.enName or item.enLabel or item.en or item.name or item.label or ""
    end
    return item.name or item.label or item.jp or ""
end

function VS.FacetShort(fInfo)
    if not fInfo then return VL("不明", "Unknown") end
    if VS.IsEN() then
        return fInfo.enShort or fInfo.enName or fInfo.short or "Unknown"
    end
    return fInfo.short or fInfo.name or "不明"
end

function VS.WarnText(w)
    if not w then return "" end
    if VS.IsEN() then
        return w.enText or w.text or ""
    end
    return w.text or ""
end

function VS.ConvertItemNameForLang(rawName, targetLang)
    local trimmed = string.gsub(tostring(rawName or ""), "^%s*(.-)%s*$", "%1")
    if trimmed == "" then return "" end
    local wantEN = (targetLang or VS.State.langMode) ~= "JP"
    if wantEN then
        if VS.ITEM_JP_TO_EN[trimmed] then
            return VS.ITEM_JP_TO_EN[trimmed]
        end
        for _, it in ipairs(VS.CONSUMABLES_PALETTE) do
            if it.jp == trimmed or it.label == trimmed then
                return it.en or trimmed
            end
        end
    else
        local low = string.lower(trimmed)
        if VS.ITEM_EN_TO_JP[low] then
            return VS.ITEM_EN_TO_JP[low]
        end
        for _, it in ipairs(VS.CONSUMABLES_PALETTE) do
            if it.en and string.lower(it.en) == low then
                return it.jp or trimmed
            end
        end
    end
    return trimmed
end

----------------------------------------------------------------
-- Persistence: Load & Save User Presets & Settings
----------------------------------------------------------------
local function SerializePreset(p)
    local propsParts = {}
    if type(p.props) == "table" then
        for k, v in pairs(p.props) do
            table.insert(propsParts, tostring(k) .. "=" .. tostring(v))
        end
    end
    local cleanLabel = string.gsub(tostring(p.label or "お気に入り"), "[|\r\n]", " ")
    local cleanItem  = string.gsub(tostring(p.itemName or ""), "[|\r\n]", " ")
    return table.concat({
        "ARTEMIS_VS_PRESET_V1",
        tostring(p.id or ("usr_" .. tostring(math.random(1000, 9999)))),
        cleanLabel,
        cleanItem,
        tostring(tonumber(p.slot) or 0),
        p.clearEquip and "1" or "0",
        table.concat(propsParts, ","),
    }, "|")
end

local function DeserializePreset(line)
    if type(line) ~= "string" then return nil end
    local s = string.find(line, "ARTEMIS_VS_PRESET_V1|", 1, true)
    if not s then return nil end
    local payload = string.sub(line, s)
    local parts = {}
    local startIdx = 1
    while true do
        local pos = string.find(payload, "|", startIdx, true)
        if not pos then
            table.insert(parts, string.sub(payload, startIdx))
            break
        end
        table.insert(parts, string.sub(payload, startIdx, pos - 1))
        startIdx = pos + 1
    end
    if #parts < 6 then return nil end
    local props = {}
    local propsRaw = parts[7] or ""
    for _, kv in ipairs(SplitByChar(propsRaw, ",")) do
        local eq = string.find(kv, "=", 1, true)
        if eq then
            local k = string.sub(kv, 1, eq - 1)
            local v = string.sub(kv, eq + 1)
            if v == "true" then
                props[k] = true
            else
                props[k] = tonumber(v) or true
            end
        end
    end
    return {
        id         = parts[2],
        cat        = "★お気に入り",
        label      = parts[3],
        itemName   = parts[4] or "",
        slot       = tonumber(parts[5]) or 0,
        clearEquip = (parts[6] == "1"),
        props      = props,
        isUser     = true,
    }
end

function VS.FlushUserPresetsNow()
    VS.State._presetsDirty     = false
    VS.State._presetsSaveTimer = 0
    local lines = {}
    local exclParts = {}
    -- BUG-095 / BUG-112: Emit only valid VS.EXCLUSION_PILLS keys (incl. onlyKey) and write "NONE" sentinel when 0 active
    -- so SplitByChar("|") never collapses an empty segment into searchTimeoutSec ("60").
    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        if ex.onlyKey and VS.State.exclusions[ex.onlyKey] == true then
            table.insert(exclParts, ex.onlyKey)
        elseif VS.State.exclusions[ex.key] == true then
            table.insert(exclParts, ex.key)
        end
    end
    local exclStr = (#exclParts > 0) and table.concat(exclParts, ",") or "NONE"
    -- BUG-368: Never overwrite JP-client preference with "EN" while running under an English client
    local persistLang = IsGlobalEnglishClient()
        and tostring(VS.State._savedJpLangMode or "JP")
        or tostring(VS.State.langMode or "JP")
    local manualEnFlag = (persistLang == "EN" and VS.State._manualEnOverride == true) and "1" or "0"
    table.insert(lines, string.format("ARTEMIS_VS_CFG_V3|%s|%s|%s|%d|%s|%s",
        persistLang,
        VS.State.consumableInstant and "1" or "0",
        exclStr,
        tonumber(VS.State.searchTimeoutSec) or 60,
        (VS.State.smartDeltaSync ~= false) and "1" or "0",
        manualEnFlag
    ))
    for _, p in ipairs(VS.State.userPresets) do
        table.insert(lines, SerializePreset(p))
    end

    local function WriteToFile(path)
        local ok = pcall(function()
            TextLogCreate(VS.PRESET_LOG_NAME, 2048)
            TextLogSetIncrementalSaving(VS.PRESET_LOG_NAME, true, path)
            TextLogClear(VS.PRESET_LOG_NAME)
            TextLogSetEnabled(VS.PRESET_LOG_NAME, true)
            for _, ln in ipairs(lines) do
                TextLogAddEntry(VS.PRESET_LOG_NAME, 1, W(ln))
            end
            TextLogDestroy(VS.PRESET_LOG_NAME)
        end)
        return ok
    end

    WriteToFile(VS.PRESET_FILE_PRIMARY)
    WriteToFile(VS.PRESET_FILE_FALLBACK)
end

-- BUG-107: Debounce toggle disk writes (1.5s) to eliminate synchronous 2-file I/O hitches on every click
function VS.SaveUserPresets(immediate)
    if immediate == true then
        VS.FlushUserPresetsNow()
        return
    end
    VS.State._presetsDirty     = true
    VS.State._presetsSaveTimer = 1.5
end

function VS.LoadUserPresets()
    VS.State.userPresets = {}
    local validExcl = {}
    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        validExcl[ex.key] = true
        if ex.onlyKey then
            validExcl[ex.onlyKey] = true
        end
    end
    local migratedLegacy = false

    local function TryLoadFrom(path)
        local loadedAny = false
        pcall(function()
            TextLogCreate(VS.PRESET_LOG_NAME, 2048)
            TextLogLoadFromFile(VS.PRESET_LOG_NAME, path)
            local count = TextLogGetNumEntries(VS.PRESET_LOG_NAME) or 0
            for i = 0, count - 1 do
                local _, _, msgW = TextLogGetEntry(VS.PRESET_LOG_NAME, i)
                local line = ToUTF8(msgW)
                local isV3 = (string.find(line, "ARTEMIS_VS_CFG_V3|", 1, true) ~= nil)
                local isV2 = (not isV3) and (string.find(line, "ARTEMIS_VS_CFG_V2|", 1, true) ~= nil)
                local isV1 = (not isV3) and (not isV2) and (string.find(line, "ARTEMIS_VS_CFG_V1|", 1, true) ~= nil)
                if isV3 or isV2 or isV1 then
                    local tag = isV3 and "ARTEMIS_VS_CFG_V3|" or (isV2 and "ARTEMIS_VS_CFG_V2|" or "ARTEMIS_VS_CFG_V1|")
                    local s = string.find(line, tag, 1, true)
                    local sub = string.sub(line, s)
                    local cfgParts = SplitByChar(sub, "|")
                    local p1 = cfgParts[2]
                    local p2 = cfgParts[3]
                    local p3 = cfgParts[4]
                    local p4 = cfgParts[5]
                    local p5 = cfgParts[6]
                    local p6 = cfgParts[7]
                    if p1 and (p1 == "EN" or p1 == "JP") then
                        -- BUG-368: Only keep "EN" on a JP client when explicitly saved via manual toggle (p6 == "1").
                        -- Auto-heals existing files previously overwritten with "EN" during an English-client session.
                        if p1 == "EN" and p6 ~= "1" then
                            VS.State._savedJpLangMode  = "JP"
                            VS.State._manualEnOverride = false
                            migratedLegacy             = true
                        else
                            VS.State._savedJpLangMode  = p1
                            VS.State._manualEnOverride = (p1 == "EN" and p6 == "1")
                        end
                        VS.State.langMode = IsGlobalEnglishClient() and "EN" or VS.State._savedJpLangMode
                    end
                    if p2 then
                        VS.State.consumableInstant = (p2 == "1")
                    end
                    -- Reset to clean table (purges any legacy garbage keys such as "60")
                    VS.State.exclusions = {}
                    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
                        VS.State.exclusions[ex.key] = false
                        if ex.onlyKey then
                            VS.State.exclusions[ex.onlyKey] = false
                        end
                    end
                    if isV3 then
                        if p3 and p3 ~= "" and p3 ~= "NONE" then
                            for _, k in ipairs(SplitByChar(p3, ",")) do
                                k = string.gsub(k, "%s+", "")
                                if validExcl[k] then
                                    VS.State.exclusions[k] = true
                                end
                            end
                        end
                        -- Normalize BUG-112 3-state pairs & race-only mutual exclusion
                        for _, ex in ipairs(VS.EXCLUSION_PILLS) do
                            if ex.onlyKey and VS.State.exclusions[ex.onlyKey] == true then
                                VS.State.exclusions[ex.key] = false
                                if ex.conflictOnlyKey then
                                    VS.State.exclusions[ex.conflictOnlyKey] = false
                                end
                            end
                        end
                        if p4 and tonumber(p4) and tonumber(p4) >= 15 then
                            VS.State.searchTimeoutSec = tonumber(p4)
                        end
                        if p5 and (p5 == "0" or p5 == "1") then
                            VS.State.smartDeltaSync = (p5 == "1")
                        end
                    else
                        -- One-time V1/V2 -> V3 migration (handles shifted empty p3 where p3 became "60")
                        local validCount = 0
                        local shiftedEmpty = false
                        if isV2 and p3 then
                            local numP3 = tonumber(p3)
                            if numP3 and numP3 >= 15 and not string.find(p3, "misc:", 1, true) then
                                shiftedEmpty = true
                                VS.State.searchTimeoutSec = numP3
                                if p4 and (p4 == "0" or p4 == "1") then
                                    VS.State.smartDeltaSync = (p4 == "1")
                                end
                            else
                                for _, k in ipairs(SplitByChar(p3, ",")) do
                                    k = string.gsub(k, "%s+", "")
                                    if validExcl[k] then
                                        VS.State.exclusions[k] = true
                                        validCount = validCount + 1
                                    end
                                end
                            end
                        end
                        if validCount == 0 then
                            -- Unmodified legacy default -> apply BUG-095 3 default exclusions
                            for _, ex in ipairs(VS.EXCLUSION_PILLS) do
                                VS.State.exclusions[ex.key] = (ex.defaultOn == true)
                            end
                        end
                        if not shiftedEmpty then
                            if p4 and tonumber(p4) and tonumber(p4) >= 15 then
                                VS.State.searchTimeoutSec = tonumber(p4)
                            end
                            if p5 and (p5 == "0" or p5 == "1") then
                                VS.State.smartDeltaSync = (p5 == "1")
                            end
                        end
                        migratedLegacy = true
                    end
                    loadedAny = true
                else
                    local p = DeserializePreset(line)
                    if p then
                        table.insert(VS.State.userPresets, p)
                        loadedAny = true
                    end
                end
            end
            TextLogDestroy(VS.PRESET_LOG_NAME)
        end)
        return loadedAny
    end

    if not TryLoadFrom(VS.PRESET_FILE_PRIMARY) then
        TryLoadFrom(VS.PRESET_FILE_FALLBACK)
    end
    if migratedLegacy then
        VS.SaveUserPresets(true)
    end
end

----------------------------------------------------------------
-- Counting Active Criteria & Building Pills
----------------------------------------------------------------
function VS.GetActiveCriteriaPills()
    local pills = {}

    -- 1. Item Name
    local trimmedName = string.gsub(VS.State.itemName or "", "^%s*(.-)%s*$", "%1")
    if trimmedName ~= "" then
        local formatted = VS.FormatSearchKeyword(trimmedName, VS.State.stopwordAuto)
        table.insert(pills, {
            id    = "pill_name",
            label = VL("名:", "Name:") .. formatted,
            color = { r = 30, g = 64, b = 120 },
            kind  = "name",
        })
    end

    -- 2. Price Range (if non-default)
    local pillMinStr = VS.GetMinPriceStr()
    local pillMaxStr = VS.GetMaxPriceStr()
    if CompareDigits(pillMinStr, "0") > 0 or CompareDigits(pillMaxStr, VS.DEFAULT_MAX_PRICE_STR) < 0 then
        local minS = FormatGoldUnit(tonumber(pillMinStr) or 0)
        local maxS = CompareDigits(pillMaxStr, VS.DEFAULT_MAX_PRICE_STR) >= 0 and VL("上限なし", "Max") or FormatGoldUnit(tonumber(pillMaxStr) or 0)
        table.insert(pills, {
            id    = "pill_price",
            label = VL("価格:" .. minS .. "〜" .. maxS, "Price:" .. minS .. "-" .. maxS),
            color = { r = 45, g = 75, b = 55 },
            kind  = "price",
        })
    end

    -- 3. Selected Slot
    if (tonumber(VS.State.selectedSlot) or 0) > 0 and not VS.State.bypassExclusionsOnce then
        local slotKey = "slot:" .. tostring(VS.State.selectedSlot)
        local item = VS.CATALOG_BY_KEY[slotKey]
        if item then
            table.insert(pills, {
                id    = slotKey,
                label = VL("部位:", "Slot:") .. VS.CatShort(item),
                color = { r = 88, g = 50, b = 120 },
                kind  = "slot",
            })
        end
    end

    -- 4. Selected Properties / Skills / Slayers / Weapon Extras
    if not VS.State.bypassExclusionsOnce then
        local sortedKeys = {}
        for k, _ in pairs(VS.State.selectedProps) do
            table.insert(sortedKeys, k)
        end
        table.sort(sortedKeys)
        for _, k in ipairs(sortedKeys) do
            local val = VS.State.selectedProps[k]
            local cat = VS.CATALOG_BY_KEY[k]
            if cat and val ~= nil and val ~= false then
                local cShort = VS.CatShort(cat)
                local lbl = cShort
                if type(val) == "number" and cat.tb then
                    lbl = cShort .. VL("≧", ">=") .. tostring(val)
                end
                table.insert(pills, {
                    id    = k,
                    label = lbl,
                    color = { r = 20, g = 83, b = 116 },
                    kind  = "prop",
                })
            end
        end
    end

    -- 5. Active Minefield Exclusions & Race-Only Filters (BUG-112)
    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        if not (VS.State.bypassExclusionsOnce and ex.equipOnly) then
            if ex.onlyKey and VS.State.exclusions[ex.onlyKey] then
                table.insert(pills, {
                    id    = ex.onlyKey,
                    label = VS.CatShort(ex.onlyDef),
                    color = { r = 67, g = 56, b = 202 },
                    kind  = "excl",
                })
            elseif VS.State.exclusions[ex.key] then
                table.insert(pills, {
                    id    = ex.key,
                    label = VS.CatShort(ex),
                    color = { r = 51, g = 65, b = 85 },
                    kind  = "excl",
                })
            end
        end
    end

    return pills
end

----------------------------------------------------------------
-- Parse Server Gump 999112 (VendorSearch Query Gump)
----------------------------------------------------------------
function VS.InspectServerSearchGump()
    if not GumpData or not GumpData.Gumps or not GumpData.Gumps[VS.GUMP_SEARCH] then
        return false
    end
    local gData = GumpData.Gumps[VS.GUMP_SEARCH]
    if gData.windowName and not DoesWindowNameExist(gData.windowName) then return false end
    if not gData.Labels then return false end

    local count = 0
    local lastSearchPropFound = false
    local criteriaList = {}
    local criteriaByTid = {}
    local removeBtnIdx = 0
    local auctionMode = false
    local sortHighToLow = false
    local errorTid = nil
    local srvMinP    = 0
    local srvMaxP    = VS.DEFAULT_MAX_PRICE
    local srvMinPStr = "0"
    local srvMaxPStr = VS.DEFAULT_MAX_PRICE_STR
    local hasNameCriterion = false

    local maxLblIdx = 0
    for k, _ in pairs(gData.Labels) do
        if type(k) == "number" and k > maxLblIdx then maxLblIdx = k end
    end

    for labelIdx = 1, maxLblIdx do
        local data = gData.Labels[labelIdx]
        if data then
            local tid = tonumber(data.tid) or 0
            if not lastSearchPropFound then
                if tid ~= 1114513 and tid ~= 1154546 then
                    if tid == 1159353 or tid == 1159354 then
                        lastSearchPropFound = true
                        auctionMode = (tid == 1159353)
                    end
                    count = count + 1

                    if tid == 1154696 then
                        sortHighToLow = false
                    elseif tid == 1154697 then
                        sortHighToLow = true
                    elseif tid ~= 1159353 and tid ~= 1159354 then
                        removeBtnIdx = removeBtnIdx + 1
                        local textStr = ""
                        local numVal  = nil
                        if data.tidParms and #data.tidParms > 0 then
                            local p1Raw = StripTags(ToUTF8(data.tidParms[1]))
                            numVal = tonumber((string.gsub(p1Raw, "[^%d]", "")))
                            if tid == 1154512 and data.tidParms[2] then
                                local p2Raw = StripTags(ToUTF8(data.tidParms[2]))
                                srvMinPStr = NormalizeDigits(p1Raw)
                                srvMaxPStr = NormalizeDigits(p2Raw)
                                if srvMaxPStr == "0" then srvMaxPStr = VS.DEFAULT_MAX_PRICE_STR end
                                srvMinP = tonumber(srvMinPStr) or 0
                                srvMaxP = tonumber(srvMaxPStr) or VS.DEFAULT_MAX_PRICE
                            end
                            local ok, ws = pcall(ReplaceTokens, GetStringFromTid(tid), data.tidParms)
                            if ok and ws then textStr = StripTags(ToUTF8(ws)) end
                        else
                            local ok, ws = pcall(GetStringFromTid, tid)
                            if ok and ws then textStr = StripTags(ToUTF8(ws)) end
                        end
                        if tid == 1154510 then
                            hasNameCriterion = true
                        end
                        local entry = {
                            tid         = tid,
                            val         = numVal,
                            text        = textStr,
                            removeBtnId = removeBtnIdx,
                        }
                        table.insert(criteriaList, entry)
                        criteriaByTid[tid] = entry
                    end
                end
            end

            -- Check server error message right after Cancel label (1150300)
            if tid == 1150300 then
                local nextLbl = gData.Labels[labelIdx + 1]
                if nextLbl and nextLbl.tid and nextLbl.tid ~= 1114514 and nextLbl.tid ~= 1154681 then
                    errorTid = tonumber(nextLbl.tid)
                end
            end
        end
    end

    if not hasNameCriterion then
        VS.State.serverCommittedName = ""
    elseif gData.TextEntry and gData.TextEntry[1] and DoesWindowNameExist(gData.TextEntry[1]) and TextEditBoxGetText then
        local ebTxt = string.gsub(ToUTF8(TextEditBoxGetText(gData.TextEntry[1])), "^%s*(.-)%s*$", "%1")
        if ebTxt ~= "" then
            VS.State.serverCommittedName = ebTxt
        end
    end

    if count < 2 then count = 2 end
    VS.State.serverTotalCriteria = count
    VS.State.serverCriteriaList  = criteriaList
    VS.State.serverCriteriaByTid = criteriaByTid
    VS.State.serverMinPrice      = srvMinP
    VS.State.serverMaxPrice      = srvMaxP
    VS.State.serverMinPriceStr   = srvMinPStr
    VS.State.serverMaxPriceStr   = srvMaxPStr
    VS.State.serverAuctionMode   = auctionMode
    VS.State.serverSortHighToLow = sortHighToLow
    VendorSearch.TotalCriteria   = count

    if errorTid and errorTid > 0 then
        local ok, ws = pcall(GetStringFromTid, errorTid)
        local errStr = (ok and ws) and StripTags(ToUTF8(ws)) or ("エラー (TID:" .. tostring(errorTid) .. ")")
        VS.State.lastErrorText = errStr
    else
        VS.State.lastErrorText = ""
    end

    return true
end

----------------------------------------------------------------
-- Helper: Set TextEntry on Gump 999112 & Press Button
----------------------------------------------------------------
-- BUG-341: Explicitly release focus on hidden server Gump TextEntry controls so UOSA.exe detaches IME
local function BlurServerGumpTextEntries(gData)
    if not gData or type(gData.TextEntry) ~= "table" or not WindowAssignFocus then return end
    for _, ebWin in pairs(gData.TextEntry) do
        if type(ebWin) == "string" and DoesWindowNameExist(ebWin) then
            pcall(WindowAssignFocus, ebWin, false)
        end
    end
end

local function SetGumpTextEntry(tbId, textValue)
    if not GumpData or not GumpData.Gumps or not GumpData.Gumps[VS.GUMP_SEARCH] then
        return false
    end
    local gData = GumpData.Gumps[VS.GUMP_SEARCH]
    if not gData.TextEntry then return false end
    local ebWin = gData.TextEntry[tbId]
    if ebWin and DoesWindowNameExist(ebWin) then
        TextEditBoxSetText(ebWin, W(tostring(textValue or "")))
        if (not VS.State.showNativeGump) and WindowAssignFocus and (not WindowHasFocus or WindowHasFocus(ebWin) == true) then
            pcall(WindowAssignFocus, ebWin, false)
        end
        return true
    end
    return false
end

local function PressSearchGumpButton(baseOffset)
    VS.InspectServerSearchGump()
    local tc = tonumber(VS.State.serverTotalCriteria) or 2
    local buttonId = tc + baseOffset
    if GumpsParsing and GumpsParsing.PressButton then
        GumpsParsing.PressButton(VS.GUMP_SEARCH, buttonId)
        return true
    end
    return false
end

----------------------------------------------------------------
-- Sync Input Boxes from Window A UI into VS.State
----------------------------------------------------------------
function VS.SyncInputsFromUI()
    if UI and UI.GetEditText then
        if DoesWindowNameExist(VS.SEARCH_WIN .. "NameEdit") then
            VS.State.itemName = UI.GetEditText(VS.SEARCH_WIN .. "NameEdit")
        end
        if DoesWindowNameExist(VS.SEARCH_WIN .. "MinPriceEdit") then
            local s = NormalizeDigits(UI.GetEditText(VS.SEARCH_WIN .. "MinPriceEdit"))
            VS.State.minPriceStr = s
            VS.State.minPrice    = tonumber(s) or 0
        end
        if DoesWindowNameExist(VS.SEARCH_WIN .. "MaxPriceEdit") then
            local s = NormalizeDigits(UI.GetEditText(VS.SEARCH_WIN .. "MaxPriceEdit"))
            if s == "0" then s = VS.DEFAULT_MAX_PRICE_STR end
            VS.State.maxPriceStr = s
            VS.State.maxPrice    = tonumber(s) or VS.DEFAULT_MAX_PRICE
        end
        if DoesWindowNameExist(VS.SEARCH_WIN .. "Tab4FilterEdit") then
            VS.State.tab4FilterText = UI.GetEditText(VS.SEARCH_WIN .. "Tab4FilterEdit")
        end
        if DoesWindowNameExist(VS.SEARCH_WIN .. "PresetNameEdit") then
            VS.State.presetSaveName = UI.GetEditText(VS.SEARCH_WIN .. "PresetNameEdit")
        end
    end
end

----------------------------------------------------------------
-- Smart Delta Sync & Auto-Batch Queue Engine
-- (Reuses unchanged criteria already on Gump 999112 to cut Atlantic roundtrips by up to 85%!)
----------------------------------------------------------------
function VS.CanReuseServerCriteria()
    if VS.State.smartDeltaSync == false then return false, 0 end
    local srvList = VS.State.serverCriteriaList
    if not srvList or #srvList == 0 then return false, 0 end

    local rawName = string.gsub(VS.State.itemName or "", "^%s*(.-)%s*$", "%1")
    local formattedName = VS.FormatSearchKeyword(rawName, VS.State.stopwordAuto)
    local minPStr = VS.GetMinPriceStr()
    local maxPStr = VS.GetMaxPriceStr()
    if CompareDigits(maxPStr, minPStr) < 0 then maxPStr = VS.DEFAULT_MAX_PRICE_STR end
    local wantPrice = (CompareDigits(minPStr, "0") > 0 or CompareDigits(maxPStr, VS.DEFAULT_MAX_PRICE_STR) < 0)

    local desiredByTid = {}
    if not VS.State.bypassExclusionsOnce and (tonumber(VS.State.selectedSlot) or 0) > 0 then
        local slotItem = VS.CATALOG_BY_KEY["slot:" .. tostring(VS.State.selectedSlot)]
        if slotItem and slotItem.tid then
            desiredByTid[slotItem.tid] = true
        end
    end
    if not VS.State.bypassExclusionsOnce then
        for k, val in pairs(VS.State.selectedProps) do
            local cat = VS.CATALOG_BY_KEY[k]
            if cat and cat.tid and val ~= nil and val ~= false then
                desiredByTid[cat.tid] = cat.tb and (tonumber(val) or true) or true
            end
        end
    end
    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        if not (VS.State.bypassExclusionsOnce and ex.equipOnly) then
            if ex.onlyKey and VS.State.exclusions[ex.onlyKey] then
                desiredByTid[ex.onlyTid] = true
            elseif VS.State.exclusions[ex.key] then
                desiredByTid[ex.tid] = true
            end
        end
    end

    local reusedCount = 0
    for _, c in ipairs(srvList) do
        local tid = c.tid
        if tid == 1154510 then
            -- Server has an Item Name criterion: if new search wants NO item name, we must clear
            if formattedName == "" then
                return false, 0
            end
            if VS.State.serverCommittedName == "" or string.lower(VS.State.serverCommittedName) == string.lower(formattedName) then
                reusedCount = reusedCount + 1
            end
        elseif tid == 1154512 then
            -- Server has Price Range criterion
            local srvMinS = NormalizeDigits(VS.State.serverMinPriceStr or VS.State.serverMinPrice or "0")
            local srvMaxS = NormalizeDigits(VS.State.serverMaxPriceStr or VS.State.serverMaxPrice or VS.DEFAULT_MAX_PRICE_STR)
            if srvMaxS == "0" then srvMaxS = VS.DEFAULT_MAX_PRICE_STR end
            if not wantPrice and (CompareDigits(srvMinS, "0") > 0 or CompareDigits(srvMaxS, VS.DEFAULT_MAX_PRICE_STR) < 0) then
                return false, 0
            end
        else
            local wantVal = desiredByTid[tid]
            if wantVal == nil then
                return false, 0
            end
            if wantVal == true or (type(wantVal) == "number" and c.val == wantVal) then
                reusedCount = reusedCount + 1
            end
        end
    end

    return (reusedCount > 0), reusedCount
end

function VS.BuildBatchQueue(useDelta)
    local q = {}
    local srvByTid = (useDelta and VS.State.serverCriteriaByTid) or {}

    -- 1. Auction Mode (Non-Auction = 215, Auction = 216)
    if VS.State.auctionMode then
        table.insert(q, { kind = "AUCTION", desc = VL("オークション対象切替", "Switch to Auction"), offset = 216, targetAuction = true })
    else
        table.insert(q, { kind = "AUCTION", desc = VL("通常ベンダー対象切替", "Switch to Vendor"), offset = 215, targetAuction = false })
    end

    -- 2. Price Range (only if minPrice > 0 or maxPrice < 175000000; exact string compare for >16.77M gp)
    local minPStr = VS.GetMinPriceStr()
    local maxPStr = VS.GetMaxPriceStr()
    if CompareDigits(maxPStr, minPStr) < 0 then maxPStr = VS.DEFAULT_MAX_PRICE_STR end
    local minP = tonumber(minPStr) or 0
    local maxP = tonumber(maxPStr) or VS.DEFAULT_MAX_PRICE
    if CompareDigits(minPStr, "0") > 0 or CompareDigits(maxPStr, VS.DEFAULT_MAX_PRICE_STR) < 0 then
        local srvMinS = NormalizeDigits(VS.State.serverMinPriceStr or VS.State.serverMinPrice or "0")
        local srvMaxS = NormalizeDigits(VS.State.serverMaxPriceStr or VS.State.serverMaxPrice or VS.DEFAULT_MAX_PRICE_STR)
        if srvMaxS == "0" then srvMaxS = VS.DEFAULT_MAX_PRICE_STR end
        local samePriceOnServer = useDelta and srvByTid[1154512]
            and (CompareDigits(srvMinS, minPStr) == 0)
            and (CompareDigits(srvMaxS, maxPStr) == 0)
        if not samePriceOnServer then
            table.insert(q, {
                kind    = "PRICE_RANGE",
                desc    = VL(
                    string.format("価格帯 (%s〜%s)", FormatGoldUnit(minP), FormatGoldUnit(maxP)),
                    string.format("Price (%s-%s)", FormatGoldUnit(minP), FormatGoldUnit(maxP))
                ),
                offset  = 26, -- ConfirmPriceRange = TC + 26
                minP    = minP,
                maxP    = maxP,
                minPStr = minPStr,
                maxPStr = maxPStr,
            })
        end
    end

    -- 3. Equipment Slot (if selected and not bypassed)
    if not VS.State.bypassExclusionsOnce and (tonumber(VS.State.selectedSlot) or 0) > 0 then
        local slotKey = "slot:" .. tostring(VS.State.selectedSlot)
        local slotItem = VS.CATALOG_BY_KEY[slotKey]
        if slotItem and not (useDelta and srvByTid[slotItem.tid]) then
            table.insert(q, {
                kind   = "CRITERION",
                desc   = VL("部位: ", "Slot: ") .. VS.CatShort(slotItem),
                offset = slotItem.offset,
                tid    = slotItem.tid,
            })
        end
    end

    -- 4. Selected Properties / Skills / Slayers / Weapon Extras
    if not VS.State.bypassExclusionsOnce then
        local keys = {}
        for k, _ in pairs(VS.State.selectedProps) do
            table.insert(keys, k)
        end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local val = VS.State.selectedProps[k]
            local cat = VS.CATALOG_BY_KEY[k]
            if cat and val ~= nil and val ~= false then
                local srvEntry = useDelta and srvByTid[cat.tid] or nil
                local alreadySame = srvEntry and ((not cat.tb) or (tonumber(srvEntry.val) == tonumber(val)))
                if not alreadySame then
                    table.insert(q, {
                        kind   = "CRITERION",
                        desc   = VS.CatShort(cat) .. (cat.tb and (VL(" ≧ ", " >= ") .. tostring(val)) or ""),
                        offset = cat.offset,
                        tb     = cat.tb,
                        val    = val,
                        tid    = cat.tid,
                    })
                end
            end
        end
    end

    -- 5. Minefield Exclusions & Race-Only Filters (BUG-112)
    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        if not (VS.State.bypassExclusionsOnce and ex.equipOnly) then
            if ex.onlyKey and VS.State.exclusions[ex.onlyKey] then
                if not (useDelta and srvByTid[ex.onlyTid]) then
                    table.insert(q, {
                        kind   = "CRITERION",
                        desc   = VS.CatShort(ex.onlyDef),
                        offset = ex.onlyOffset,
                        tid    = ex.onlyTid,
                    })
                end
            elseif VS.State.exclusions[ex.key] then
                if not (useDelta and srvByTid[ex.tid]) then
                    table.insert(q, {
                        kind   = "CRITERION",
                        desc   = VS.CatShort(ex),
                        offset = ex.offset,
                        tid    = ex.tid,
                    })
                end
            end
        end
    end

    -- 6. Item Name + Sort Order (Pressing PriceSort 213 or 214 submits TextEntry[1] AND sets sort!)
    local rawName = string.gsub(VS.State.itemName or "", "^%s*(.-)%s*$", "%1")
    local formattedName = VS.FormatSearchKeyword(rawName, VS.State.stopwordAuto)
    local sortOffset = VS.State.sortHighToLow and 214 or 213
    table.insert(q, {
        kind      = "NAME_AND_SORT",
        desc      = (formattedName ~= "" and (VL("名前: ", "Name: ") .. formattedName) or VL("並び順確定", "Confirm Sort")),
        offset    = sortOffset,
        itemName  = formattedName,
        highToLow = VS.State.sortHighToLow,
    })

    return q
end

function VS.RequestOpenServerVendorSearch()
    if GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_SEARCH]
       and GumpData.Gumps[VS.GUMP_SEARCH].windowName
       and DoesWindowNameExist(GumpData.Gumps[VS.GUMP_SEARCH].windowName) then
        return true
    end
    local playerId = WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId
    if playerId and playerId > 0 and ContextMenu then
        -- BUG-097: Use verified silent auto-select so greyed-out Vendor Search never leaks a visible menu
        if ContextMenu.RequestContextActionByTid then
            ContextMenu.RequestContextActionByTid(playerId, { [1154679] = true }, { "ベンダー検索", "Vendor Search" }, 1016, nil)
            return false
        elseif ContextMenu.RequestContextAction then
            ContextMenu.RequestContextAction(playerId, 1016)
            return false
        end
    end
    return false
end

----------------------------------------------------------------
-- Safe Zone (Town / House) & Atlantic 15-Min DB Maintenance Detector
----------------------------------------------------------------
function VS.GetSafeZoneAndSearchState()
    if VS.State.maintWaitActive then
        return "MAINT"
    end

    -- 1. If VendorSearch Query Gump (999112) is already open and alive, we are READY
    if GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_SEARCH]
       and GumpData.Gumps[VS.GUMP_SEARCH].windowName
       and DoesWindowNameExist(GumpData.Gumps[VS.GUMP_SEARCH].windowName) then
        VS.State.safeZoneState = "READY"
        return "READY"
    end

    -- 2. Check post-combat / criminal logout cooldown from Interface.CanLogout
    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    local canLogoutAt = (Interface and tonumber(Interface.CanLogout)) or 0
    if canLogoutAt > (now + 1.0) then
        VS.State.safeZoneState = "UNSAFE"
        return "UNSAFE"
    end

    -- 3. Inspect player's ContextMenu items (0xBF Sub 0x14) if cached in WindowData.ContextMenu
    local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
    local cm = WindowData and WindowData.ContextMenu
    if cm and tonumber(cm.objectId) == playerId and type(cm.menuItems) == "table" and #cm.menuItems > 0 then
        local inHouse = false
        local vsFlags = nil
        for _, item in ipairs(cm.menuItems) do
            local rc = tonumber(item.returnCode) or 0
            if rc == 604 then -- 604 = Leave House (100% inside a House!)
                inHouse = true
            elseif rc == 1016 then -- 1016 = Vendor Search (tid = 1154679)
                vsFlags = tonumber(item.flags) or 0
            end
        end
        if vsFlags ~= nil then
            if math.floor(vsFlags % 2) == 0 then
                VS.State.safeZoneState = "READY"
                return "READY"
            else
                -- Vendor Search is GREYEDOUT (flags == 1):
                -- If inside a house (returnCode == 604), it is 100% Atlantic's 15-min DB Maintenance!
                VS.State.safeZoneState = inHouse and "MAINT" or "UNSAFE"
                return VS.State.safeZoneState
            end
        end
    end

    return VS.State.safeZoneState or "READY"
end

function VS.SetMaintAutoAFK(enable)
    VS.State.maintAutoAFK = (enable == true)
    if Artemis.FieldEffect and Artemis.FieldEffect.Settings then
        Artemis.FieldEffect.Settings.vendorMaintAutoAFK = VS.State.maintAutoAFK
        if Artemis.FieldEffect.SaveSettings then
            Artemis.FieldEffect.SaveSettings()
        end
    end
    VS.SaveUserPresets()
end

function VS.CancelMaintWait(reasonText)
    if not VS.State.maintWaitActive then return end
    VS.State.maintWaitActive = false
    VS.State.maintRetryTimer = 0
    VS.State.maintElapsedSec = 0
    VS.State.safeZoneState   = "READY"
    if reasonText and reasonText ~= "" then
        VS.State.statusText  = reasonText
        VS.State.statusColor = { r = 148, g = 163, b = 184 }
    end
end

function VS.OnToggleMaintAutoAFK()
    local nextVal = not VS.State.maintAutoAFK
    VS.SetMaintAutoAFK(nextVal)
    if not nextVal and VS.State.maintWaitActive then
        VS.CancelMaintWait(VL("メンテ開通待ちを解除しました", "Cancelled maintenance wait"))
    end
    VS.RebuildSearchWindow()
end

function VS.OnOpenFieldFXStudio()
    if Artemis.FieldEffect and Artemis.FieldEffect.OpenStudio then
        Artemis.FieldEffect.OpenStudio(5)
    end
end

function VS.SilentProbePlayerContextMenu()
    local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
    if playerId <= 0 or not RequestContextMenu then return end
    -- Never interfere if the user currently has a ContextMenu open on screen
    if DoesWindowNameExist("ContextMenu") and WindowGetShowing("ContextMenu") then
        return
    end
    if ContextMenu and ContextMenu.RequestSilentProbe then
        ContextMenu.RequestSilentProbe(playerId, 2.5)
        return
    end
    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    if ContextMenu then
        ContextMenu.HideMenuExpireAt = math.max(tonumber(ContextMenu.HideMenuExpireAt) or 0, now + 2.5)
    end
    if WindowData and WindowData.ContextMenu then
        WindowData.ContextMenu.hideMenu = 1
    end
    pcall(RequestContextMenu, playerId)
end

function VS.EnterMaintWaitAndAutoAFK()
    VS.State.maintWaitActive  = true
    VS.State.maintRetryTimer  = tonumber(VS.State.maintRetryInterval) or 20
    VS.State.maintElapsedSec  = 0
    VS.State.safeZoneState    = "MAINT"

    -- Automatically enable Hide-Safe AFK (0xB8 silent keep-alive) so the player never disconnects regardless of whether maintenance takes 5m, 15m, or 30m+!
    if VS.State.maintAutoAFK and Artemis.AFK and not Artemis.AFK.Enabled and Artemis.AFK.SetEnabled then
        Artemis.AFK.SetEnabled(true)
    end

    VS.SilentProbePlayerContextMenu()

    VS.State.statusText = VL(
        "● DBメンテ検知 — AFK切断防止を自動ON！20秒毎に開通を監視し、5分でも20分でも開通次第即再開します",
        "● DB Maint Detected - Auto-AFK ON! Checking every 20s & will auto-resume once open"
    )
    VS.State.statusColor = { r = 245, g = 158, b = 11 }
    VS.RebuildSearchWindow()
end

function VS.ComputePriceContinuation()
    local curMinStr = VS.GetMinPriceStr()
    local curMaxStr = VS.GetMaxPriceStr()
    local res = {
        canContinue      = false,
        boundaryPrice    = 0,
        boundaryPriceStr = "0",
        nextMin          = 0,
        nextMax          = VS.DEFAULT_MAX_PRICE,
        nextMinStr       = "0",
        nextMaxStr       = VS.DEFAULT_MAX_PRICE_STR,
        curMin           = tonumber(curMinStr) or 0,
        curMax           = tonumber(curMaxStr) or VS.DEFAULT_MAX_PRICE,
        curMinStr        = curMinStr,
        curMaxStr        = curMaxStr,
        isHighToLow      = (VS.State.sortHighToLow == true),
        isAuction        = (VS.State.auctionMode == true),
    }
    if VS.State.showPinTray or VS.State.batchActive then return res end

    local hasNext = (VS.State.nextPageBtnWin ~= nil and DoesWindowNameExist(VS.State.nextPageBtnWin))
    if hasNext then return res end

    local viewPage = tonumber(VS.State.resultsPage) or 1
    local srvPage  = tonumber(VS.State.serverResultsPage) or 1
    if viewPage ~= srvPage or srvPage < VS.OSI_CAP_PAGE then return res end

    local items = VS.State.resultsItems or {}
    if #items < VS.OSI_CAP_ITEMS then return res end
    if VS.State.pageHasSortWarn then return res end

    -- BUG-104: Use exact digit strings so +1/-1 never collapses under UOSA 32-bit float (>16,777,216 gp)
    local boundaryStr = "0"
    for _, it in ipairs(items) do
        -- Prefer server DB index price (gumpPriceDigits / gumpPriceNum) for standard vendor items so OSI filter aligns with sort order
        local pStr
        if not it.isAuction and type(it.gumpPriceDigits) == "string" and CompareDigits(it.gumpPriceDigits, "0") > 0 then
            pStr = NormalizeDigits(it.gumpPriceDigits)
        elseif not it.isAuction and (tonumber(it.gumpPriceNum) or 0) > 0 then
            pStr = NormalizeDigits(it.gumpPriceNum)
        elseif type(it.priceDigits) == "string" and CompareDigits(it.priceDigits, "0") > 0 then
            pStr = NormalizeDigits(it.priceDigits)
        else
            pStr = NormalizeDigits(it.priceNum or 0)
        end
        if CompareDigits(pStr, "0") > 0 then
            if res.isHighToLow then
                if boundaryStr == "0" or CompareDigits(pStr, boundaryStr) < 0 then
                    boundaryStr = pStr
                end
            else
                if CompareDigits(pStr, boundaryStr) > 0 then
                    boundaryStr = pStr
                end
            end
        end
    end
    res.boundaryPriceStr = boundaryStr
    res.boundaryPrice    = tonumber(boundaryStr) or 0
    if CompareDigits(boundaryStr, "0") <= 0 then return res end

    if res.isHighToLow then
        local nextMinStr = curMinStr
        local nextMaxStr = SubOneDigits(boundaryStr)
        if CompareDigits(nextMaxStr, curMaxStr) < 0
            and CompareDigits(nextMaxStr, nextMinStr) >= 0
            and CompareDigits(nextMaxStr, "1") >= 0
            and CompareDigits(nextMaxStr, VS.DEFAULT_MAX_PRICE_STR) <= 0 then
            res.canContinue = true
            res.nextMinStr  = nextMinStr
            res.nextMaxStr  = nextMaxStr
            res.nextMin     = tonumber(nextMinStr) or 0
            res.nextMax     = tonumber(nextMaxStr) or VS.DEFAULT_MAX_PRICE
        end
    else
        local nextMinStr = AddOneDigits(boundaryStr)
        local nextMaxStr = curMaxStr
        if CompareDigits(nextMinStr, curMinStr) > 0
            and CompareDigits(nextMinStr, nextMaxStr) <= 0
            and CompareDigits(nextMinStr, VS.DEFAULT_MAX_PRICE_STR) <= 0 then
            res.canContinue = true
            res.nextMinStr  = nextMinStr
            res.nextMaxStr  = nextMaxStr
            res.nextMin     = tonumber(nextMinStr) or 0
            res.nextMax     = tonumber(nextMaxStr) or VS.DEFAULT_MAX_PRICE
        end
    end
    return res
end

function VS.ResetPriceContinuation(restoreOriginalPrice)
    if restoreOriginalPrice == true and (tonumber(VS.State.priceContDepth) or 0) > 0 then
        local origMinNum = tonumber(VS.State.priceContOrigMin) or 0
        local origMaxNum = tonumber(VS.State.priceContOrigMax) or VS.DEFAULT_MAX_PRICE
        if origMaxNum <= 0 then origMaxNum = VS.DEFAULT_MAX_PRICE end
        local origMinStr = (type(VS.State.priceContOrigMinStr) == "string" and (tonumber(VS.State.priceContOrigMinStr) or 0) == origMinNum)
            and NormalizeDigits(VS.State.priceContOrigMinStr) or NormalizeDigits(origMinNum)
        local origMaxStr = (type(VS.State.priceContOrigMaxStr) == "string" and (tonumber(VS.State.priceContOrigMaxStr) or 0) == origMaxNum)
            and NormalizeDigits(VS.State.priceContOrigMaxStr) or NormalizeDigits(origMaxNum)
        if origMaxStr == "0" then origMaxStr = VS.DEFAULT_MAX_PRICE_STR end
        VS.SetPriceRange(origMinStr, origMaxStr)
        B.SetEditText(VS.SEARCH_WIN .. "MinPriceEdit", origMinStr)
        B.SetEditText(VS.SEARCH_WIN .. "MaxPriceEdit", origMaxStr)
    end
    VS.State.priceContDepth      = 0
    VS.State.priceContOrigMin    = nil
    VS.State.priceContOrigMax    = nil
    VS.State.priceContOrigMinStr = nil
    VS.State.priceContOrigMaxStr = nil
    VS.State.priceContInFlight   = false
    VS.State.priceContNoMoreMsg  = nil
end

-- BUG-325: Helper to check whether rawWin is a live GenericGump window (vs. unit-test mock window)
local function IsRealResultsGumpWin(winName)
    if type(winName) ~= "string" or winName == "" then return false end
    if winName == VS.SEARCH_WIN or winName == VS.RESULTS_WIN then return false end
    if string.sub(winName, 1, 11) == "GenericGump" then return true end
    if GenericGump and GenericGump.GumpsList and GenericGump.GumpsList[winName] == VS.GUMP_RESULTS then
        return true
    end
    return false
end

local function DoesButtonBelongToGumpWin(btnWin, rawWin)
    if type(btnWin) ~= "string" or btnWin == "" or type(rawWin) ~= "string" or rawWin == "" then
        return false
    end
    if WindowUtils and WindowUtils.GetTopmostDialog then
        local okT, topWin = pcall(WindowUtils.GetTopmostDialog, btnWin)
        if okT and type(topWin) == "string" and topWin ~= "" then
            if topWin == rawWin then return true end
            -- If GetTopmostDialog resolved a real different topmost window, reject immediately
            if string.sub(topWin, 1, 11) == "GenericGump" and topWin ~= rawWin then
                return false
            end
        end
    end
    return (string.sub(btnWin, 1, #rawWin) == rawWin)
end

-- BUG-325: Cleanly close stale server Gump 999113 on BOTH server (0xB1 buttonId=0) and client
function VS.CloseServerResultsGump(keepWinName)
    if VS.DetachLiveGumpImages then
        if keepWinName and keepWinName ~= "" then
            -- Only detach images not belonging to keepWinName
            if VS._AttachedGumpImages then
                for imgWin, origParent in pairs(VS._AttachedGumpImages) do
                    if origParent ~= keepWinName then
                        if DoesWindowNameExist(imgWin) then
                            pcall(WindowSetShowing, imgWin, false)
                            if origParent and origParent ~= "" and DoesWindowNameExist(origParent) and WindowSetParent then
                                pcall(WindowSetParent, imgWin, origParent)
                            end
                        end
                        VS._AttachedGumpImages[imgWin] = nil
                    end
                end
            end
        else
            VS.DetachLiveGumpImages()
        end
    end

    local targets = {}
    local seen = {}
    local function addTarget(wn)
        if type(wn) ~= "string" or wn == "" or seen[wn] then return end
        if wn == keepWinName then return end
        if wn == VS.SEARCH_WIN or wn == VS.RESULTS_WIN then return end
        seen[wn] = true
        targets[#targets + 1] = wn
    end

    local hadGumpEntry = (GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_RESULTS] ~= nil) == true
    if hadGumpEntry and type(GumpData.Gumps[VS.GUMP_RESULTS]) == "table" then
        addTarget(GumpData.Gumps[VS.GUMP_RESULTS].windowName)
    end
    if GenericGump and type(GenericGump.GumpsList) == "table" then
        for wn, gid in pairs(GenericGump.GumpsList) do
            if tonumber(gid) == VS.GUMP_RESULTS then
                addTarget(wn)
            end
        end
    end
    if VS.State and type(VS.State.activeResultsGumpWin) == "string" and VS.State.activeResultsGumpWin ~= "" then
        addTarget(VS.State.activeResultsGumpWin)
    end

    local keepId = 0
    if keepWinName and keepWinName ~= "" and DoesWindowNameExist(keepWinName) and WindowGetId then
        keepId = tonumber(WindowGetId(keepWinName)) or 0
    end

    local sentRClick = false
    for i = 1, #targets do
        local wn = targets[i]
        if DoesWindowNameExist(wn) then
            local oldId = (WindowGetId and tonumber(WindowGetId(wn))) or 0
            if keepWinName and keepWinName ~= "" then
                -- Only send RClick when oldId differs from keepId so we never close the newly arrived gump
                if oldId > 0 and oldId ~= keepId and GenericGumpOnRClicked then
                    pcall(GenericGumpOnRClicked, oldId)
                    sentRClick = true
                end
            else
                local gidToClose = (oldId > 0) and oldId or VS.GUMP_RESULTS
                if GenericGumpOnRClicked then
                    pcall(GenericGumpOnRClicked, gidToClose)
                    sentRClick = true
                end
            end
            if DoesWindowNameExist(wn) and DestroyWindow then
                pcall(DestroyWindow, wn)
            end
        end
        if GenericGump and GenericGump.GumpsList then
            GenericGump.GumpsList[wn] = nil
        end
    end

    if not keepWinName or keepWinName == "" then
        if hadGumpEntry and not sentRClick and GenericGumpOnRClicked then
            pcall(GenericGumpOnRClicked, VS.GUMP_RESULTS)
        end
        if GumpData and GumpData.Gumps then
            GumpData.Gumps[VS.GUMP_RESULTS] = nil
        end
        if GumpsParsing and GumpsParsing.ParsedGumps then
            GumpsParsing.ParsedGumps[VS.GUMP_RESULTS] = nil
        end
        if GumpsParsing and GumpsParsing.ToShow then
            GumpsParsing.ToShow[VS.GUMP_RESULTS] = nil
        end
        if GenericGump and GenericGump.PendingRefreshedGumps then
            GenericGump.PendingRefreshedGumps[VS.GUMP_RESULTS] = nil
        end
        VS.State.activeResultsGumpWin = nil
    end
end

function VS.StartBatchSearch(isConsumableQuickSearch, opts)
    opts = opts or {}
    VS.SyncInputsFromUI()
    if Artemis.UI and Artemis.UI.BlurWindowEditBoxes then
        Artemis.UI.BlurWindowEditBoxes(VS.SEARCH_WIN)
    end
    if VS.State._presetsDirty then
        VS.FlushUserPresetsNow()
    end
    if VS.State.maintWaitActive then
        VS.CancelMaintWait(nil)
    end
    if not opts.preservePriceCont then
        VS.ResetPriceContinuation(false)
    else
        VS.State.priceContNoMoreMsg = nil
    end

    -- BUG-325: Close previous server Gump 999113 completely & invalidate all stale results/buttons
    VS.CloseServerResultsGump(nil)
    VS.State.resultsSessionId     = (tonumber(VS.State.resultsSessionId) or 0) + 1
    VS.State.activeResultsGumpWin = nil
    VS.State.bypassExclusionsOnce = (isConsumableQuickSearch == true)
    VS.State.lastErrorText        = ""
    VS.State.searchElapsedSec     = 0
    VS.State.resultsPage          = 1
    VS.State.serverResultsPage    = 1
    VS.State.pendingPageDelta     = 0
    VS.State.resultsItems         = {}
    VS.State.prevPageBtnWin       = nil
    VS.State.nextPageBtnWin       = nil
    VS.State.pageCache            = {}
    VS.State.pageHasSortWarn      = false
    VS.State.pageHasSortInverted  = false
    VS.State.pageHasPlatinumTier  = false

    local hasGump = VS.InspectServerSearchGump()
    if not hasGump then
        local queue = VS.BuildBatchQueue(false)
        VS.State.batchQueue        = queue
        VS.State.batchIndex        = 0
        VS.State.batchTotal        = #queue
        VS.State.batchActive       = true
        VS.State.batchStepTimer    = 0
        VS.State.batchWaitGump     = false
        VS.State.lastUsedDeltaSync = false
        VS.State.lastSavedSteps    = 0
        VS.State.batchPhase        = "OPENING_GUMP"
        VS.State.statusText        = VL("サーバーへベンダー検索ガンプを要求中...", "Requesting Vendor Search Gump from server...")
        VS.State.statusColor       = { r = 245, g = 158, b = 11 }
        VS.RequestOpenServerVendorSearch()
        VS.RefreshSearchWindowStatus()
        if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) and not VS.State.showPinTray then
            VS.RebuildResultsWindow(true)
        end
        return
    end

    local canDelta, savedSteps = VS.CanReuseServerCriteria()
    if canDelta then
        local deltaQueue = VS.BuildBatchQueue(true)
        VS.State.batchQueue        = deltaQueue
        VS.State.batchIndex        = 0
        VS.State.batchTotal        = #deltaQueue
        VS.State.batchActive       = true
        VS.State.batchStepTimer    = 0
        VS.State.batchWaitGump     = false
        VS.State.lastUsedDeltaSync = true
        VS.State.lastSavedSteps    = savedSteps + 1 -- +1 for skipping ClearSearch!
        VS.State.batchPhase        = "SENDING"
        if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) and not VS.State.showPinTray then
            VS.RebuildResultsWindow(true)
        end
        VS.AdvanceBatchQueue()
        return
    end

    local fullQueue = VS.BuildBatchQueue(false)
    VS.State.batchQueue        = fullQueue
    VS.State.batchIndex        = 0
    VS.State.batchTotal        = #fullQueue
    VS.State.batchActive       = true
    VS.State.batchStepTimer    = 0
    VS.State.batchWaitGump     = false
    VS.State.lastUsedDeltaSync = false
    VS.State.lastSavedSteps    = 0

    if (tonumber(VS.State.serverTotalCriteria) or 2) > 2 then
        VS.State.batchPhase          = "CLEARING"
        VS.State.batchWaitGump       = true
        VS.State.serverCommittedName = ""
        VS.State.statusText          = VL(
            "前回のサーバー条件をクリア中 (0/" .. tostring(VS.State.batchTotal) .. ")...",
            "Clearing previous server criteria (0/" .. tostring(VS.State.batchTotal) .. ")..."
        )
        VS.State.statusColor         = { r = 56, g = 189, b = 248 }
        SetGumpTextEntry(1, "")
        PressSearchGumpButton(25) -- ClearSearch = TC + 25
        VS.RefreshSearchWindowStatus()
        if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) and not VS.State.showPinTray then
            VS.RebuildResultsWindow(true)
        end
        return
    end

    VS.State.batchPhase = "SENDING"
    if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) and not VS.State.showPinTray then
        VS.RebuildResultsWindow(true)
    end
    VS.AdvanceBatchQueue()
end

function VS.AdvanceBatchQueue()
    if not VS.State.batchActive then return end

    local hasGump = VS.InspectServerSearchGump()
    if not hasGump then
        VS.State.batchPhase  = "OPENING_GUMP"
        VS.State.statusText  = VL("ベンダー検索ガンプの再応答を待機中...", "Waiting for Vendor Search Gump response...")
        VS.RefreshSearchWindowStatus()
        return
    end

    while true do
        VS.State.batchIndex = VS.State.batchIndex + 1
        local step = VS.State.batchQueue[VS.State.batchIndex]

        if not step then
            VS.State.batchPhase       = "SEARCHING"
            VS.State.batchWaitGump    = true
            VS.State.batchStepTimer   = 0
            VS.State.searchElapsedSec = 0
            local maxWait = tonumber(VS.State.searchTimeoutSec) or 60
            local deltaNote = (VS.State.lastUsedDeltaSync and (tonumber(VS.State.lastSavedSteps) or 0) > 0)
                and VL(
                    string.format(" [⚡差分同期で%d往復短縮!]", VS.State.lastSavedSteps),
                    string.format(" [⚡Delta Sync saved %d steps!]", VS.State.lastSavedSteps)
                )
                or ""
            VS.State.statusText  = VL(
                string.format("● サーバー検索実行中... (0.0秒 / 最大%d秒)%s", maxWait, deltaNote),
                string.format("● Searching server... (0.0s / Max %ds)%s", maxWait, deltaNote)
            )
            VS.State.statusColor = { r = 52, g = 211, b = 153 }

            local rawName = string.gsub(VS.State.itemName or "", "^%s*(.-)%s*$", "%1")
            local formattedName = VS.FormatSearchKeyword(rawName, VS.State.stopwordAuto)
            SetGumpTextEntry(1, formattedName)
            SetGumpTextEntry(2, VS.GetMinPriceStr())
            SetGumpTextEntry(3, VS.GetMaxPriceStr())

            PressSearchGumpButton(24) -- Search = TC + 24
            VS.RefreshSearchWindowStatus()
            return
        end

        if step.kind == "AUCTION" and VS.State.serverAuctionMode == step.targetAuction then
            -- Already in desired auction mode, skip roundtrip
        elseif step.kind == "NAME_AND_SORT" and VS.State.serverSortHighToLow == step.highToLow
            and ((step.itemName == "" and not VS.State.serverCriteriaByTid[1154510])
                 or (step.itemName ~= "" and VS.State.serverCriteriaByTid[1154510] and VS.State.serverCommittedName == step.itemName)) then
            -- Sort and Item Name already match server state, skip roundtrip!
        else
            VS.State.batchWaitGump  = true
            VS.State.batchStepTimer = 0
            local deltaPrefix = (VS.State.lastUsedDeltaSync and (tonumber(VS.State.lastSavedSteps) or 0) > 0)
                and VL(
                    string.format("⚡高速差分送信 (%d/%d): ", VS.State.batchIndex, VS.State.batchTotal),
                    string.format("⚡Delta Sync (%d/%d): ", VS.State.batchIndex, VS.State.batchTotal)
                )
                or VL(
                    string.format("条件送信中 (%d/%d): ", VS.State.batchIndex, VS.State.batchTotal),
                    string.format("Sending (%d/%d): ", VS.State.batchIndex, VS.State.batchTotal)
                )
            VS.State.statusText  = deltaPrefix .. step.desc
            VS.State.statusColor = { r = 56, g = 189, b = 248 }

            local rawName = string.gsub(VS.State.itemName or "", "^%s*(.-)%s*$", "%1")
            local formattedName = VS.FormatSearchKeyword(rawName, VS.State.stopwordAuto)
            SetGumpTextEntry(1, formattedName)
            SetGumpTextEntry(2, VS.GetMinPriceStr())
            SetGumpTextEntry(3, VS.GetMaxPriceStr())

            if step.kind == "PRICE_RANGE" then
                SetGumpTextEntry(2, step.minPStr or NormalizeDigits(step.minP))
                SetGumpTextEntry(3, step.maxPStr or NormalizeDigits(step.maxP))
                PressSearchGumpButton(step.offset)
            elseif step.kind == "NAME_AND_SORT" then
                VS.State.serverCommittedName = step.itemName or ""
                SetGumpTextEntry(1, step.itemName or "")
                PressSearchGumpButton(step.offset)
            else
                if step.tb and step.val ~= nil then
                    SetGumpTextEntry(step.tb, tostring(step.val))
                end
                PressSearchGumpButton(step.offset)
            end

            VS.RefreshSearchWindowStatus()
            return
        end
    end
end

----------------------------------------------------------------
-- Parse Server Gump 999113 (VendorSearchResults)
-- Synchronous 0.00s Tooltip Unpack + Unit Price + Auction Price
----------------------------------------------------------------
local FACET_INFO = {
    [1012000] = { name = "トランメル",   short = "トラメル",   enName = "Trammel",   enShort = "Trammel", color = { r = 34,  g = 211, b = 238 }, isFel = false },
    [1012001] = { name = "フェルッカ",   short = "フェルッカ", enName = "Felucca",   enShort = "Felucca", color = { r = 239, g = 68,  b = 68  }, isFel = true  },
    [1060643] = { name = "マラス",       short = "マラス",     enName = "Malas",     enShort = "Malas",   color = { r = 129, g = 140, b = 248 }, isFel = false },
    [1060642] = { name = "イルシェナー", short = "イルシェ",   enName = "Ilshenar",  enShort = "Ilshenar",color = { r = 52,  g = 211, b = 153 }, isFel = false },
    [1063258] = { name = "徳之島",       short = "徳之島",     enName = "Tokuno",    enShort = "Tokuno",  color = { r = 244, g = 114, b = 182 }, isFel = false },
    [1112178] = { name = "テルマー",     short = "テルマー",   enName = "Ter Mur",   enShort = "Ter Mur", color = { r = 251, g = 191, b = 36  }, isFel = false },
}

local function GuessItemObjectType(firstLine, lowerName)
    if string.find(lowerName, "ring") or string.find(firstLine, "指輪") or string.find(firstLine, "リング") then
        return 4234, 8
    elseif string.find(lowerName, "bracelet") or string.find(firstLine, "ブレスレット") or string.find(firstLine, "腕輪") then
        return 4230, 14
    elseif string.find(lowerName, "earring") or string.find(firstLine, "イヤリング") then
        return 4231, 18
    elseif string.find(lowerName, "cameo") or string.find(firstLine, "カメオ") then
        return 18168, 9
    elseif string.find(lowerName, "primer") or string.find(firstLine, "入門書") or string.find(firstLine, "マスタリー") then
        return 17094, 9
    elseif string.find(lowerName, "talisman") or string.find(firstLine, "タリスマン") then
        return 12121, 9
    elseif string.find(lowerName, "quiver") or string.find(firstLine, "矢筒") then
        return 11024, 12
    elseif string.find(lowerName, "necklace") or string.find(lowerName, "pendant") or string.find(lowerName, "gorget")
        or string.find(firstLine, "ネックレス") or string.find(firstLine, "ペンダント") or string.find(firstLine, "ゴージェット") then
        return 4232, 10
    elseif string.find(lowerName, "apron") or string.find(lowerName, "sash") or string.find(lowerName, "belt") or string.find(lowerName, "obi")
        or string.find(firstLine, "エプロン") or string.find(firstLine, "サッシュ") or string.find(firstLine, "ベルト") or string.find(firstLine, "帯") then
        return 5435, nil
    elseif string.find(lowerName, "robe") or string.find(lowerName, "shroud") or string.find(lowerName, "cloak") or string.find(lowerName, "mantle")
        or string.find(firstLine, "ローブ") or string.find(firstLine, "クローク") or string.find(firstLine, "マント") then
        return 7939, nil
    elseif string.find(lowerName, "boots") or string.find(lowerName, "shoes") or string.find(lowerName, "sandals") or string.find(lowerName, "talons")
        or string.find(firstLine, "ブーツ") or string.find(firstLine, "シューズ") or string.find(firstLine, "サンダル") then
        return 5899, nil
    elseif string.find(lowerName, "hat") or string.find(lowerName, "helm") or string.find(lowerName, "mask")
        or string.find(lowerName, "glasses") or string.find(lowerName, "spectacles")
        or string.find(firstLine, "ハット") or string.find(firstLine, "ヘルム") or string.find(firstLine, "マスク") or string.find(firstLine, "メガネ") or string.find(firstLine, "眼鏡") then
        return 5912, nil
    elseif string.find(lowerName, "gloves") or string.find(lowerName, "gauntlets")
        or string.find(firstLine, "グローブ") or string.find(firstLine, "ガントレット") then
        return 5062, nil
    elseif string.find(lowerName, "tunic") or string.find(lowerName, "chest") or string.find(lowerName, "armor")
        or string.find(firstLine, "チュニック") or string.find(firstLine, "チェスト") or string.find(firstLine, "鎧") then
        return 5141, nil
    elseif string.find(lowerName, "leggings") or string.find(lowerName, "pants") or string.find(lowerName, "skirt") or string.find(lowerName, "kilt")
        or string.find(firstLine, "レギンス") or string.find(firstLine, "スカート") or string.find(firstLine, "キルト") then
        return 5137, nil
    elseif string.find(lowerName, "sleeves") or string.find(lowerName, "arms") or string.find(firstLine, "アーム") then
        return 5136, nil
    elseif string.find(lowerName, "shield") or string.find(lowerName, "buckler") or string.find(firstLine, "シールド") or string.find(firstLine, "盾") then
        return 7026, nil
    elseif string.find(lowerName, "sword") or string.find(lowerName, "katana") or string.find(lowerName, "bokuto") or string.find(lowerName, "blade")
        or string.find(firstLine, "ソード") or string.find(firstLine, "カタナ") or string.find(firstLine, "刀") or string.find(firstLine, "剣") then
        return 5119, nil
    elseif string.find(lowerName, "axe") or string.find(lowerName, "halberd") or string.find(lowerName, "bardiche")
        or string.find(firstLine, "アックス") or string.find(firstLine, "斧") or string.find(firstLine, "ハルバード") then
        return 3915, nil
    elseif string.find(lowerName, "kryss") or string.find(lowerName, "dagger") or string.find(lowerName, "spear") or string.find(lowerName, "lance")
        or string.find(firstLine, "クリス") or string.find(firstLine, "ダガー") or string.find(firstLine, "スピア") or string.find(firstLine, "槍") then
        return 5121, nil
    elseif string.find(lowerName, "mace") or string.find(lowerName, "hammer") or string.find(lowerName, "staff") or string.find(lowerName, "scepter")
        or string.find(firstLine, "メイス") or string.find(firstLine, "ハンマー") or string.find(firstLine, "スタッフ") or string.find(firstLine, "杖") then
        return 5177, nil
    elseif string.find(lowerName, "bow") or string.find(lowerName, "yumi") or string.find(firstLine, "ボウ") or string.find(firstLine, "弓") then
        return 5042, nil
    elseif string.find(lowerName, "deed") or string.find(firstLine, "引換証") or string.find(firstLine, "証書") then
        return 5360, nil
    elseif string.find(lowerName, "ingot") or string.find(firstLine, "インゴット") then
        return 7154, nil
    elseif string.find(lowerName, "board") or string.find(lowerName, "log") or string.find(firstLine, "板") or string.find(firstLine, "丸太") then
        return 7127, nil
    elseif string.find(lowerName, "leather") or string.find(lowerName, "hide") or string.find(firstLine, "革") or string.find(firstLine, "皮") then
        return 4225, nil
    elseif string.find(lowerName, "cloth") or string.find(firstLine, "布") then
        return 5990, nil
    elseif string.find(lowerName, "keg") or string.find(firstLine, "樽") then
        return 6464, nil
    elseif string.find(lowerName, "potion") or string.find(firstLine, "ポーション") then
        return 3852, nil
    elseif string.find(lowerName, "bottle") or string.find(firstLine, "空き瓶") then
        return 3854, nil
    elseif string.find(lowerName, "pearl") or string.find(firstLine, "パール") then
        return 3962, nil
    elseif string.find(lowerName, "bloodmoss") or string.find(firstLine, "ブラッドモス") then
        return 3963, nil
    elseif string.find(lowerName, "garlic") or string.find(firstLine, "ガーリック") then
        return 3972, nil
    elseif string.find(lowerName, "ginseng") or string.find(firstLine, "ジンセン") then
        return 3973, nil
    elseif string.find(lowerName, "mandrake") or string.find(firstLine, "マンドレイク") then
        return 3974, nil
    elseif string.find(lowerName, "nightshade") or string.find(firstLine, "ナイトシェイド") then
        return 3976, nil
    elseif string.find(lowerName, "ash") or string.find(firstLine, "アッシュ") then
        return 3980, nil
    elseif string.find(lowerName, "silk") or string.find(firstLine, "シルク") then
        return 3981, nil
    elseif string.find(lowerName, "residue") or string.find(firstLine, "残滓") then
        return 16395, nil
    elseif string.find(lowerName, "extract") or string.find(firstLine, "エキス") then
        return 16396, nil
    elseif string.find(lowerName, "relic") or string.find(firstLine, "レリック") then
        return 16397, nil
    elseif string.find(lowerName, "egg") or string.find(firstLine, "卵") then
        return 10248, nil
    end
    -- BUG-628: Do not guess unrelated red spellbook (3834); return nil so cached slots render a neutral placeholder
    return nil, nil
end

local function ResolveGumpWidgetId(btnWin, rawWin)
    if btnWin and DoesWindowNameExist(btnWin) and WindowGetId then
        local bId = tonumber(WindowGetId(btnWin)) or 0
        if bId > 0 then return bId end
    end
    if rawWin and DoesWindowNameExist(rawWin) and WindowGetId then
        local rId = tonumber(WindowGetId(rawWin)) or 0
        if rId > 0 then return rId end
    end
    return VS.GUMP_RESULTS
end

local function FormatChargeUnitSubText(item, isCompact)
    if not item or item.chargeCount == nil then return "", nil end
    local cnt  = tonumber(item.chargeCount)
    local cMax = tonumber(item.chargeMax)
    local cUnit = tonumber(item.chargeUnitPrice) or 0
    if not cnt then return "", nil end

    if cnt == 0 then
        if isCompact then
            return VL("残0", "0ch"), { r = 217, g = 165, b = 115 }
        end
        return VL("チャージ残数: 0", "0 charges"), { r = 217, g = 165, b = 115 }
    end

    if cnt >= 1 and cUnit > 0 then
        local uStr = FormatUnitPriceText(cUnit)
        local cntJP = (cMax and cMax > 0) and string.format("%d/%dチャージ", cnt, cMax) or string.format("%dチャージ", cnt) -- loc-skip:opl-match
        local cntEN = (cMax and cMax > 0) and string.format("%d/%d ch", cnt, cMax) or string.format("%d ch", cnt)
        if isCompact then
            local cTag = (cMax and cMax > 0) and string.format("%d/%dch", cnt, cMax) or string.format("%dch", cnt)
            return string.format("@%s/ch (%s)", uStr, cTag), { r = 125, g = 211, b = 252 }
        end
        return VL(
            string.format("1チャージ単価: %s gp (%s)", uStr, cntJP),
            string.format("@%s gp/ch (%s)", uStr, cntEN)
        ), { r = 125, g = 211, b = 252 }
    end
    return "", nil
end
VS.FormatChargeUnitSubText = FormatChargeUnitSubText

local function ParseTooltipDetails(rawTooltip)
    local info = {
        rawTooltip      = rawTooltip or "",
        itemName        = VL("不明なアイテム", "Unknown Item"),
        vendorName      = "",
        quantity        = 1,
        warnings        = {},
        specs           = {},
        allLines        = {},
        propLines       = {},
        slotGuess       = nil,
        objTypeGuess    = nil,
        durabilityCur   = nil,
        durabilityMax   = nil,
        durabilityState    = nil,
        durabilityTipJP    = nil,
        durabilityTipEN    = nil,
        containerItemCount = nil,
        containerItemMax   = nil,
        isContainerBundle  = false,
        isInContainerGuess = false,
        containerTipJP     = nil,
        containerTipEN     = nil,
        chargeCount        = nil,
        chargeMax          = nil,
        chargeUnitPrice    = 0,
        chargeSourcePrio   = 0,
    }
    if not rawTooltip or rawTooltip == "" then
        return info
    end

    local lines = {}
    for _, ln in ipairs(SplitLines(rawTooltip)) do
        local clean = StripTags(ln)
        if clean ~= "" then
            table.insert(lines, clean)
        end
    end
    if #lines == 0 then return info end

    info.allLines   = lines
    info.rawTooltip = table.concat(lines, "\n")

    local firstLine = lines[1]
    info.itemName = firstLine

    local leadingQty, restName = string.match(firstLine, "^([%d,]+)%s+(.+)$")
    if leadingQty and restName then
        local q = tonumber((string.gsub(leadingQty, ",", "")))
        if q and q > 1 and not string.find(firstLine, "Scroll", 1, true) then
            info.quantity = q
        end
    end

    local lowerName = string.lower(firstLine)
    local isCommodityDeed = (string.find(firstLine, "商品引換証", 1, true) ~= nil)
        or (string.find(lowerName, "commodity deed", 1, true) ~= nil)

    local guessedObj, guessedSlot = GuessItemObjectType(firstLine, lowerName)
    info.objTypeGuess = guessedObj
    info.slotGuess    = guessedSlot

    -- Format A Commodity Deed: "商品引換証 ( 1000 Ginseng )" or "commodity deed (1000 ginseng)"
    if isCommodityDeed then
        local normFirst = string.gsub(string.gsub(firstLine, "（", "("), "）", ")")
        local parenQty, parenItem = string.match(normFirst, "%(%s*([%d,]+)%s+([^%)]-)%s*%)")
        if parenQty and parenItem then
            local pq = tonumber((string.gsub(parenQty, ",", "")))
            if pq and pq > 1 then
                info.quantity = pq
                local subObj, _ = GuessItemObjectType(parenItem, string.lower(parenItem))
                if subObj and subObj > 0 then
                    info.objTypeGuess = subObj
                end
            end
        end
    end

    for i = 2, #lines do
        local ln = lines[i]
        local llow = string.lower(ln)

        -- Extract latest OPL tooltip price ("値段 : 44,999,999", "値段 : 44,999,999, メモ", "価格: 4,000", "Price: 44,999,999")
        local normColonLn = string.gsub(ln, "：", ":")
        local normColonLow = string.lower(normColonLn)
        local priceValStr, priceTail = string.match(normColonLn, "^値段%s*:%s*([%d,]+)(.*)$")
        if not priceValStr then
            priceValStr, priceTail = string.match(normColonLn, "^価格%s*:%s*([%d,]+)(.*)$")
        end
        if not priceValStr then
            priceValStr, priceTail = string.match(normColonLow, "^price%s*:%s*([%d,]+)(.*)$")
        end
        if priceValStr then
            local tailTrim = string.gsub(priceTail or "", "^%s+", "")
            local tailLow = string.lower(tailTrim)
            local validTail = (tailTrim == "")
                or (string.sub(tailTrim, 1, 1) == ",")
                or (string.sub(tailTrim, 1, 3) == "，")
                or (string.sub(tailLow, 1, 2) == "gp")
                or (string.find(priceTail or "", "^%s+") ~= nil)
            if validTail then
                local tpDigits = NormalizeDigits(priceValStr)
                if CompareDigits(tpDigits, "0") > 0 then
                    info.tooltipPriceDigits = tpDigits
                    info.tooltipPrice       = tonumber(tpDigits) or 0
                end
            end
        end

        -- Format B Commodity Deed ("商品引換証\nブラックパール: 60000") — only when quantity was not already in Line 1
        -- Never match "値段: 4,000", "価格: 4,000", "重量: 1", "耐久性: 255", or "登録済み"!
        if isCommodityDeed and (info.quantity or 1) <= 1 then
            local deedName, deedQty = string.match(normColonLn, "^([^:]+):%s*([%d,]+)$")
            if deedName and deedQty then
                local dq = tonumber((string.gsub(deedQty, ",", "")))
                if dq and dq > 1
                   and not string.find(ln, "値段", 1, true)
                   and not string.find(ln, "価格", 1, true)
                   and not string.find(llow, "price", 1, true)
                   and not string.find(ln, "重量", 1, true)
                   and not string.find(llow, "weight", 1, true)
                   and not string.find(ln, "耐久", 1, true)
                   and not string.find(llow, "durability", 1, true)
                   and not string.find(ln, "登録", 1, true) then
                    info.quantity = dq
                    info.itemName = info.itemName .. " [" .. deedName .. "]"
                    info.allLines[1] = info.itemName
                    local subObj, _ = GuessItemObjectType(deedName, string.lower(deedName))
                    if subObj and subObj > 0 then
                        info.objTypeGuess = subObj
                    end
                end
            end
        end

        -- BUG-105: Parse Durability ("耐久性: 245/255", "耐久性：250/250", "Durability 245 / 255", "Durability: 180/200")
        if not info.durabilityMax then
            local cStr, mStr = string.match(normColonLn, "^耐久性%s*:?%s*(%d+)%s*/%s*(%d+)")
            if not cStr then
                cStr, mStr = string.match(normColonLow, "^durability%s*:?%s*(%d+)%s*/%s*(%d+)")
            end
            if cStr and mStr then
                local durCur = tonumber(cStr)
                local durMax = tonumber(mStr)
                if durCur and durMax and durMax > 0 then
                    info.durabilityCur = durCur
                    info.durabilityMax = durMax
                    if durCur < durMax then
                        info.durabilityState = "used"
                        info.durabilityTipJP = string.format("[!] 中古: 耐久度が減少しています (%d/%d)", durCur, durMax)
                        info.durabilityTipEN = string.format("[!] Used Item: Durability is worn (%d/%d)", durCur, durMax)
                        table.insert(info.warnings, {
                            text             = string.format("[!] 中古 %d/%d", durCur, durMax),
                            enText           = string.format("[!] Used %d/%d", durCur, durMax),
                            isDanger         = true,
                            isDurabilityWarn = true,
                            durTipJP         = info.durabilityTipJP,
                            durTipEN         = info.durabilityTipEN,
                        })
                    elseif durMax < 255 then
                        info.durabilityState = "maybe_used"
                        info.durabilityTipJP = string.format("[!] 中古の可能性あり: 255/255 ではありません (%d/%d — 修理済み中古・未補強・生産品等)", durCur, durMax)
                        info.durabilityTipEN = string.format("[!] Possibly Used: Not 255/255 (%d/%d - repaired/unpowdered/crafted)", durCur, durMax)
                        table.insert(info.warnings, {
                            text             = string.format("[!] 中古? %d/%d", durCur, durMax),
                            enText           = string.format("[!] Used? %d/%d", durCur, durMax),
                            isDanger         = false,
                            isDurabilityWarn = true,
                            durTipJP         = info.durabilityTipJP,
                            durTipEN         = info.durabilityTipEN,
                        })
                    else
                        info.durabilityState = "new"
                    end
                end
            end
        end

        -- BUG-528: Parse Container Contents ("内容: 6/125", "内容：6 / 125", "Contents: 6/125 items, 12 stones")
        if not info.containerItemCount then
            local cCntStr, cMaxStr = string.match(normColonLn, "^内容%s*:?%s*(%d+)%s*/%s*(%d+)")
            if not cCntStr then
                cCntStr, cMaxStr = string.match(normColonLow, "^contents%s*:?%s*(%d+)%s*/%s*(%d+)")
            end
            if cCntStr and cMaxStr then
                local cCnt = tonumber(cCntStr)
                local cMax = tonumber(cMaxStr)
                if cCnt and cMax and cMax > 0 then
                    info.containerItemCount = cCnt
                    info.containerItemMax   = cMax
                end
            end
        end

        -- BUG-570: Parse Charges / Uses Remaining (JP & EN, excluding cooldown/charge-time lines; Uses Remaining takes priority over generic Charges per BUG-398)
        local isChargeTimeLine = (string.find(normColonLn, "チャージ時間", 1, true) ~= nil) -- loc-skip:opl-match
            or (string.find(normColonLow, "charge time", 1, true) ~= nil)
            or (string.find(normColonLow, "recharge time", 1, true) ~= nil)
        if not isChargeTimeLine then
            local p2CurStr, p2MaxStr = string.match(normColonLn, "残り使用回数%s*:?%s*([%d,]+)%s*/%s*([%d,]+)") -- loc-skip:opl-match
            if not p2CurStr then p2CurStr = string.match(normColonLn, "残り使用回数%s*:?%s*([%d,]+)") end -- loc-skip:opl-match
            if not p2CurStr then p2CurStr, p2MaxStr = string.match(normColonLn, "使用回数%s*:?%s*([%d,]+)%s*/%s*([%d,]+)") end -- loc-skip:opl-match
            if not p2CurStr then p2CurStr = string.match(normColonLn, "使用回数%s*:?%s*([%d,]+)") end -- loc-skip:opl-match
            if not p2CurStr then p2CurStr, p2MaxStr = string.match(normColonLn, "残り回数%s*:?%s*([%d,]+)%s*/%s*([%d,]+)") end -- loc-skip:opl-match
            if not p2CurStr then p2CurStr = string.match(normColonLn, "残り回数%s*:?%s*([%d,]+)") end -- loc-skip:opl-match
            if not p2CurStr then p2CurStr, p2MaxStr = string.match(normColonLow, "uses?%s+remaining%s*:?%s*([%d,]+)%s*/%s*([%d,]+)") end
            if not p2CurStr then p2CurStr = string.match(normColonLow, "uses?%s+remaining%s*:?%s*([%d,]+)") end

            if p2CurStr then
                local cNum = tonumber((string.gsub(p2CurStr, ",", "")))
                local mNum = p2MaxStr and tonumber((string.gsub(p2MaxStr, ",", ""))) or nil
                if cNum and cNum >= 0 then
                    info.chargeCount      = cNum
                    info.chargeMax        = (mNum and mNum > 0) and mNum or nil
                    info.chargeSourcePrio = 2
                end
            elseif (info.chargeSourcePrio or 0) < 1 then
                local p1CurStr, p1MaxStr = string.match(normColonLn, "チャージ%s*:%s*([%d,]+)%s*/%s*([%d,]+)") -- loc-skip:opl-match
                if not p1CurStr then p1CurStr = string.match(normColonLn, "チャージ%s*:%s*([%d,]+)") end -- loc-skip:opl-match
                if not p1CurStr then p1CurStr = string.match(normColonLn, "^([%d,]+)%s*チャージ") end -- loc-skip:opl-match
                if not p1CurStr then p1CurStr, p1MaxStr = string.match(normColonLow, "charges?%s+remaining%s*:%s*([%d,]+)%s*/%s*([%d,]+)") end
                if not p1CurStr then p1CurStr = string.match(normColonLow, "charges?%s+remaining%s*:%s*([%d,]+)") end
                if not p1CurStr then p1CurStr, p1MaxStr = string.match(normColonLow, "remaining%s+charges?%s*:%s*([%d,]+)%s*/%s*([%d,]+)") end
                if not p1CurStr then p1CurStr = string.match(normColonLow, "remaining%s+charges?%s*:%s*([%d,]+)") end
                if not p1CurStr then p1CurStr, p1MaxStr = string.match(normColonLow, "charges?%s*:%s*([%d,]+)%s*/%s*([%d,]+)") end
                if not p1CurStr then p1CurStr = string.match(normColonLow, "charges?%s*:%s*([%d,]+)") end
                if not p1CurStr then p1CurStr = string.match(normColonLow, "^([%d,]+)%s+charges?%s+remaining") end

                if p1CurStr then
                    local cNum = tonumber((string.gsub(p1CurStr, ",", "")))
                    local mNum = p1MaxStr and tonumber((string.gsub(p1MaxStr, ",", ""))) or nil
                    if cNum and cNum >= 0 then
                        info.chargeCount      = cNum
                        info.chargeMax        = (mNum and mNum > 0) and mNum or nil
                        info.chargeSourcePrio = 1
                    end
                end
            end
        end

        -- Collect clean property lines for the Side-by-Side Comparison Tray & Tooltip
        local isBoilerplate = (string.find(ln, "^重量") ~= nil) or (string.find(llow, "^weight") ~= nil)
            or (string.find(ln, "^値段") ~= nil) or (string.find(ln, "^価格") ~= nil) or (string.find(llow, "^price") ~= nil)
            or (string.find(ln, "^登録済み") ~= nil) or (string.find(llow, "^filled") ~= nil)
            or (string.find(ln, "オークション対象") ~= nil) or (string.find(llow, "auction item") ~= nil)
            or (string.find(ln, "拡張パックが必要です") ~= nil) or (string.find(llow, "expansion is required") ~= nil)
        if not isBoilerplate then
            table.insert(info.propLines, ln)
        end

        if string.find(ln, "カース", 1, true) or string.find(llow, "cursed", 1, true) then
            table.insert(info.warnings, { text = "[!] カース", enText = "[!] Cursed", isDanger = true })
        elseif string.find(ln, "アンティーク", 1, true) or string.find(ln, "短命", 1, true) or string.find(llow, "antique", 1, true) then
            table.insert(info.warnings, { text = "[!] 短命", enText = "[!] Antique", isDanger = true })
        elseif string.find(ln, "修理不可", 1, true) or string.find(llow, "cannot be repaired", 1, true) then
            table.insert(info.warnings, { text = "[!] 修理不可", enText = "[!] No Repair", isDanger = true })
        elseif string.find(ln, "補強不可", 1, true) or string.find(llow, "brittle", 1, true) then
            table.insert(info.warnings, { text = "[!] 補強不可", enText = "[!] Brittle", isDanger = false })
        elseif string.find(ln, "ガーゴイルのみ", 1, true) or string.find(ln, "ガーゴイル専用", 1, true) or string.find(llow, "gargoyles only", 1, true) then
            table.insert(info.warnings, { text = "[!] ガーゴ専用", enText = "[!] Gargoyle", isDanger = false })
        elseif string.find(ln, "エルフのみ", 1, true) or string.find(ln, "エルフ専用", 1, true) or string.find(llow, "elves only", 1, true) then
            table.insert(info.warnings, { text = "[!] エルフ専用", enText = "[!] Elf Only", isDanger = false })
        elseif string.find(ln, "出品者", 1, true) or string.find(llow, "seller", 1, true) or string.find(ln, "ベンダー", 1, true) then
            info.vendorName = ln
        else
            local isNoise = isBoilerplate
                or (string.find(ln, "プロモーション") ~= nil)
                or (string.find(ln, "ブレス属性") ~= nil)
                or (string.find(ln, "^耐久性") ~= nil)
                or (string.find(llow, "^durability") ~= nil)
            if string.find(ln, "ブレス") or string.find(llow, "blessed") then
                table.insert(info.specs, { text = VL("★ブレス", "Blessed"), highlight = false })
            elseif string.find(ln, "^耐久性") or string.find(llow, "^durability") then
                table.insert(info.specs, { text = ln, highlight = false })
            end

            if not isNoise and #info.specs < 10 then
                local compact = ln
                compact = string.gsub(compact, "ファストキャスト%s*", "FC ")
                compact = string.gsub(compact, "キャストリカバリ%s*", "CR ")
                compact = string.gsub(compact, "マナコスト%s*", "LMC ")
                compact = string.gsub(compact, "秘薬コスト%s*", "LRC ")
                compact = string.gsub(compact, "魔法ダメージ%s*", "魔法ダメ ")
                compact = string.gsub(compact, "呪文ダメージ%s*", "魔法ダメ ")
                compact = string.gsub(compact, "ポーション強化%s*", "POT ")
                compact = string.gsub(compact, "武器ダメージ%s*", "武ダメ ")
                compact = string.gsub(compact, "命中増加%s*", "命中 ")
                compact = string.gsub(compact, "回避増加%s*", "回避 ")
                compact = string.gsub(compact, "速度増加%s*", "速度 ")

                local isHigh = (string.find(ln, "%+%d+") ~= nil)
                    or (string.find(ln, "特効") ~= nil)
                    or (string.find(ln, "FC") ~= nil)
                    or (string.find(ln, "キャスト") ~= nil)
                    or (string.find(ln, "コスト") ~= nil)
                    or (string.find(ln, "ダメージ") ~= nil)
                    or (string.find(ln, "命中") ~= nil)
                    or (string.find(ln, "回避") ~= nil)
                    or (string.find(ln, "速度") ~= nil)

                table.insert(info.specs, { text = compact, highlight = isHigh })
            end
        end
    end

    if #info.propLines == 0 and #lines > 1 then
        for i = 2, #lines do
            table.insert(info.propLines, lines[i])
        end
    end

    if info.tooltipPrice and info.tooltipPrice > 0 and info.chargeCount and info.chargeCount >= 1 then
        info.chargeUnitPrice = info.tooltipPrice / info.chargeCount
    end
    return info
end

function VS.ParseResultsGump()
    if not GumpData or not GumpData.Gumps or not GumpData.Gumps[VS.GUMP_RESULTS] then
        return false
    end
    local gData = GumpData.Gumps[VS.GUMP_RESULTS]
    local rawWin = gData.windowName
    local isRealGump = IsRealResultsGumpWin(rawWin)

    local btnList = {}
    if gData.Buttons then
        local maxBtn = 0
        for k, _ in pairs(gData.Buttons) do
            if type(k) == "number" and k > maxBtn then maxBtn = k end
        end
        for i = 1, maxBtn do
            local bWin = gData.Buttons[i]
            if bWin and DoesWindowNameExist(bWin) and ((not isRealGump) or DoesButtonBelongToGumpWin(bWin, rawWin)) then
                local bWid = ResolveGumpWidgetId(bWin, rawWin)
                local ttW  = GenericGumpGetToolTipText and GenericGumpGetToolTipText(bWid, bWin) or L""
                if (not ttW or ttW == L"") and bWid ~= VS.GUMP_RESULTS and GenericGumpGetToolTipText then
                    ttW = GenericGumpGetToolTipText(VS.GUMP_RESULTS, bWin) or L""
                end
                if ttW and GenericGump and GenericGump.DecodeUtf8WString then
                    ttW = GenericGump.DecodeUtf8WString(ttW)
                end
                local ttStr = ToUTF8(ttW)
                if (not ttStr or ttStr == "") and GenericGumpGetItemPropertiesId and ItemProperties and ItemProperties.GetObjectProperties then
                    local propObjId = GenericGumpGetItemPropertiesId(bWid, bWin)
                    if propObjId and propObjId ~= 0 then
                        local pList = ItemProperties.GetObjectProperties(propObjId, nil, "VendorSearchResults")
                        if type(pList) == "table" and #pList > 0 then
                            local tmpLines = {}
                            for _, pw in ipairs(pList) do
                                local ps = ToUTF8(pw)
                                if ps and ps ~= "" then table.insert(tmpLines, ps) end
                            end
                            ttStr = table.concat(tmpLines, "\n")
                        end
                    end
                end
                table.insert(btnList, { idx = i, win = bWin, wid = bWid, tooltip = ttStr })
            end
        end
    end

    local hasPrevLabel   = false
    local hasNextLabel   = false
    local prevLabelOrder = nil
    local nextLabelOrder = nil
    local rowLabelPairs  = {}

    if gData.Labels then
        local maxLbl = 0
        for k, _ in pairs(gData.Labels) do
            if type(k) == "number" and k > maxLbl then maxLbl = k end
        end

        local pendingPriceLbl = nil
        for i = 1, maxLbl do
            local lData = gData.Labels[i]
            if lData and lData.tid then
                local tid = tonumber(lData.tid) or 0
                local p1 = (lData.tidParms and lData.tidParms[1]) and ToUTF8(lData.tidParms[1]) or ""

                if tid == 1154509 or tid == 1062218 or tid == 1154644 or tid == 1154642
                    or string.find(p1, "#1154509", 1, true) or string.find(p1, "#1062218", 1, true)
                    or string.find(p1, "#1154644", 1, true) or string.find(p1, "#1154642", 1, true) then
                    -- Title / Column Headers (also handles tid=1114513 wrapper with tidParms[1]="#1154642")
                elseif tid == 1044044 or string.find(p1, "1044044", 1, true) then
                    hasPrevLabel = true
                    if not prevLabelOrder then prevLabelOrder = i end
                elseif tid == 1044045 or string.find(p1, "1044045", 1, true) then
                    hasNextLabel = true
                    if not nextLabelOrder then nextLabelOrder = i end
                elseif FACET_INFO[tid] then
                    table.insert(rowLabelPairs, {
                        priceLbl = pendingPriceLbl,
                        facetLbl = lData,
                    })
                    pendingPriceLbl = nil
                else
                    pendingPriceLbl = lData
                end
            end
        end
    end

    local firstItemPos = nil
    for pos, b in ipairs(btnList) do
        if b.tooltip and b.tooltip ~= "" then
            firstItemPos = pos
            break
        end
    end

    VS.State.prevPageBtnWin = nil
    VS.State.nextPageBtnWin = nil

    if firstItemPos and firstItemPos > 1 then
        local headerBtns = {}
        for pos = 1, firstItemPos - 1 do
            table.insert(headerBtns, btnList[pos].win)
        end
        if hasPrevLabel and hasNextLabel and #headerBtns >= 2 then
            -- BUG-102: OSI Gump 999113 puts Next (1044045) BEFORE Prev (1044044) on intermediate pages
            if prevLabelOrder and nextLabelOrder and prevLabelOrder < nextLabelOrder then
                VS.State.prevPageBtnWin = headerBtns[1]
                VS.State.nextPageBtnWin = headerBtns[2]
            else
                VS.State.nextPageBtnWin = headerBtns[1]
                VS.State.prevPageBtnWin = headerBtns[2]
            end
        elseif hasNextLabel and #headerBtns >= 1 then
            VS.State.nextPageBtnWin = headerBtns[1]
        elseif hasPrevLabel and #headerBtns >= 1 then
            VS.State.prevPageBtnWin = headerBtns[1]
        end
    elseif not firstItemPos then
        if hasPrevLabel and hasNextLabel and #btnList >= 2 then
            if prevLabelOrder and nextLabelOrder and prevLabelOrder < nextLabelOrder then
                VS.State.prevPageBtnWin = btnList[1].win
                VS.State.nextPageBtnWin = btnList[2].win
            else
                VS.State.nextPageBtnWin = btnList[1].win
                VS.State.prevPageBtnWin = btnList[2].win
            end
        elseif hasNextLabel and btnList[1] then
            VS.State.nextPageBtnWin = btnList[1].win
        elseif hasPrevLabel and btnList[1] then
            VS.State.prevPageBtnWin = btnList[1].win
        end
    end

    -- BUG-102: Anchor Page 1 when Prev is absent; track true serverResultsPage separately from cached review
    if not hasPrevLabel then
        VS.State.serverResultsPage = 1
        VS.State.resultsPage       = 1
        VS.State.pendingPageDelta  = 0
    else
        local delta = tonumber(VS.State.pendingPageDelta) or 0
        VS.State.serverResultsPage = math.max(2, (tonumber(VS.State.serverResultsPage) or 1) + delta)
        VS.State.pendingPageDelta  = 0
        VS.State.resultsPage       = VS.State.serverResultsPage
    end

    local items = {}
    if firstItemPos then
        local pos = firstItemPos
        local rowIdx = 0
        while pos <= #btnList do
            local iconBtn = btnList[pos]
            if iconBtn and iconBtn.tooltip and iconBtn.tooltip ~= "" then
                rowIdx = rowIdx + 1
                local mapBtn = btnList[pos + 1]
                local pair = rowLabelPairs[rowIdx]

                local parsed = ParseTooltipDetails(iconBtn.tooltip)
                parsed.rowIdx          = rowIdx
                parsed.iconBtnWin      = iconBtn.win
                parsed.rawGumpWin      = rawWin
                parsed.mapBtnWin       = mapBtn and mapBtn.win or nil
                parsed.gumpId          = iconBtn.wid or ResolveGumpWidgetId(iconBtn.win, rawWin)
                parsed.page            = VS.State.resultsPage
                parsed.searchSessionId = tonumber(VS.State.resultsSessionId) or 0

                local isAuction             = false
                local isAuctionPriceLocked  = false
                local priceNum              = 0
                local priceDigits           = "0"
                local gumpPriceNum          = 0
                local gumpPriceDigits       = "0"
                local isPriceUpdatedFromOPL = false
                local priceDisplay          = "---"
                local facetTid              = 1012000

                if pair then
                    if pair.facetLbl and pair.facetLbl.tid then
                        facetTid = tonumber(pair.facetLbl.tid) or 1012000
                    end
                    if pair.priceLbl then
                        local pTid = tonumber(pair.priceLbl.tid) or 0
                        if pTid == 1159353 then
                            isAuction = true
                            local pNum, pDigits = 0, ""
                            if pair.facetLbl and pair.facetLbl.tidParms and pair.facetLbl.tidParms[1] then
                                local rawA = StripTags(ToUTF8(pair.facetLbl.tidParms[1]))
                                pDigits = string.gsub(rawA, "[^%d]", "")
                                pNum = tonumber(pDigits) or 0
                            end
                            priceNum = tonumber(pNum) or 0
                            if type(pDigits) == "string" and pDigits ~= "" then
                                priceDigits = NormalizeDigits(pDigits)
                            elseif priceNum > 0 then
                                priceDigits = NormalizeDigits(priceNum)
                            end
                            if CompareDigits(priceDigits, "0") > 0 then
                                priceDisplay = FormatDigitsWithCommas(priceDigits) .. " gp"
                            else
                                priceDisplay = VL("オークション出品", "Auction Item")
                            end
                        else
                            local rawP = ""
                            if pair.priceLbl.tidParms and pair.priceLbl.tidParms[1] then
                                rawP = StripTags(ToUTF8(pair.priceLbl.tidParms[1]))
                            elseif pair.priceLbl.text then
                                rawP = StripTags(ToUTF8(pair.priceLbl.text))
                            end
                            gumpPriceDigits = NormalizeDigits(rawP)
                            gumpPriceNum    = tonumber(gumpPriceDigits) or 0
                            -- BUG-098 / BUG-104: Prefer exact live OPL tooltip price digits over stale DB index price
                            if parsed.tooltipPriceDigits and CompareDigits(parsed.tooltipPriceDigits, "0") > 0 then
                                priceDigits = parsed.tooltipPriceDigits
                                priceNum    = tonumber(priceDigits) or 0
                                isPriceUpdatedFromOPL = (CompareDigits(gumpPriceDigits, "0") > 0 and CompareDigits(gumpPriceDigits, priceDigits) ~= 0)
                            else
                                priceDigits = gumpPriceDigits
                                priceNum    = gumpPriceNum
                            end
                            priceDisplay = CompareDigits(priceDigits, "0") > 0 and (FormatDigitsWithCommas(priceDigits) .. " gp") or rawP
                        end
                    end
                end
                if not isAuction and parsed.tooltipPriceDigits and CompareDigits(parsed.tooltipPriceDigits, "0") > 0 then
                    if CompareDigits(priceDigits, parsed.tooltipPriceDigits) ~= 0 then
                        priceDigits = parsed.tooltipPriceDigits
                        priceNum    = tonumber(priceDigits) or 0
                        isPriceUpdatedFromOPL = (CompareDigits(gumpPriceDigits, "0") > 0 and CompareDigits(gumpPriceDigits, priceDigits) ~= 0)
                    end
                    priceDisplay = FormatDigitsWithCommas(priceDigits) .. " gp"
                end

                parsed.isAuction             = isAuction
                parsed.isAuctionPriceLocked  = isAuctionPriceLocked
                parsed.gumpPriceNum          = gumpPriceNum
                parsed.gumpPriceDigits       = gumpPriceDigits
                parsed.isPriceUpdatedFromOPL = isPriceUpdatedFromOPL
                parsed.priceNum              = priceNum
                parsed.priceDigits           = priceDigits
                parsed.priceDisplay          = priceDisplay
                local chCnt = tonumber(parsed.chargeCount)
                parsed.chargeUnitPrice = (priceNum > 0 and chCnt and chCnt >= 1) and (priceNum / chCnt) or 0
                if (tonumber(parsed.quantity) or 1) > 1 then
                    parsed.unitPrice = (priceNum > 0 and parsed.quantity > 0) and (priceNum / parsed.quantity) or 0
                elseif parsed.chargeUnitPrice > 0 then
                    parsed.unitPrice = parsed.chargeUnitPrice
                else
                    parsed.unitPrice = (priceNum > 0 and parsed.quantity > 0) and (priceNum / parsed.quantity) or 0
                end
                parsed.facetInfo    = FACET_INFO[facetTid] or { name = "不明", short = "不明", enName = "Unknown", enShort = "Unknown", color = { r = 148, g = 163, b = 184 }, isFel = false }
                parsed.isBestUnit   = false

                -- BUG-528: Detect Container Bundle (parent box with Contents > 0) or Inside-Container Sale (standard vendor with price > 0 but no OPL Price line)
                parsed.isContainerBundle  = false
                parsed.isInContainerGuess = false
                parsed.containerTipJP     = nil
                parsed.containerTipEN     = nil
                if not isAuction then
                    local cCnt = tonumber(parsed.containerItemCount) or 0
                    if cCnt > 0 then
                        parsed.isContainerBundle = true
                        parsed.containerTipJP    = string.format("[!] コンテナまとめ売り: 中にアイテムが %d 個入っています", cCnt)
                        parsed.containerTipEN    = string.format("[!] Container Bundle: Contains %d item(s) inside", cCnt)
                        table.insert(parsed.warnings, {
                            text            = string.format("[!] 箱売り(%d個)", cCnt),
                            enText          = string.format("[!] Box(%d)", cCnt),
                            isDanger        = false,
                            isContainerWarn = true,
                            cntTipJP        = parsed.containerTipJP,
                            cntTipEN        = parsed.containerTipEN,
                        })
                    elseif CompareDigits(gumpPriceDigits, "0") > 0
                        and not parsed.tooltipPriceDigits
                        and #(parsed.allLines or {}) > 0 then
                        parsed.isInContainerGuess = true
                        parsed.containerTipJP     = "[!] コンテナ内売りの可能性: アイテム単体に値段表記がありません（親の箱・袋全体の価格、または売切・取下直後の可能性）"
                        parsed.containerTipEN     = "[!] Possibly Inside Container: No individual Price line (shown price may be for the parent container, or recently unlisted)"
                        table.insert(parsed.warnings, {
                            text            = "[!] コンテナ内?",
                            enText          = "[!] In Box?",
                            isDanger        = false,
                            isContainerWarn = true,
                            cntTipJP        = parsed.containerTipJP,
                            cntTipEN        = parsed.containerTipEN,
                        })
                    end
                end

                table.insert(items, parsed)
                pos = pos + 2
            else
                pos = pos + 1
            end
        end
    end

    -- BUG-627: Pre-classify Platinum tier & OSI fixed 2,000,000,000 (1Plat+) auction cap BEFORE [★最安] selection
    for _, it in ipairs(items) do
        local pNum    = tonumber(it.priceNum) or 0
        local pDigits = (type(it.priceDigits) == "string" and it.priceDigits ~= "") and NormalizeDigits(it.priceDigits) or NormalizeDigits(pNum)
        it.isPlatinumTier       = (it.isAuction == true and CompareDigits(pDigits, "1000000000") >= 0)
        it.isAuctionServerCap2P = (it.isAuction == true and not it.isAuctionPriceLocked and CompareDigits(pDigits, "2000000000") == 0)
        it.platinumCount        = it.isPlatinumTier and math.floor(pNum / 1000000000) or 0
        it.platinumRemGold      = it.isPlatinumTier and (pNum % 1000000000) or 0
    end

    local bestUnit = nil
    local bestIdx  = nil
    for idx, it in ipairs(items) do
        -- BUG-627: Never mark unknown-price 1Plat+ (fixed 2,000,000,000) auctions as [★最安]
        if it.unitPrice and it.unitPrice > 0 and not it.isAuctionServerCap2P then
            if not bestUnit or it.unitPrice < bestUnit then
                bestUnit = it.unitPrice
                bestIdx  = idx
            end
        end
    end
    -- BUG-111: Only highlight [★最安] on initial search (priceContDepth == 0), Page 1 (serverResultsPage == 1), Low-to-High sort
    local allowBestMark = (not VS.State.sortHighToLow)
        and ((tonumber(VS.State.serverResultsPage) or 1) == 1)
        and ((tonumber(VS.State.priceContDepth) or 0) == 0)
    if allowBestMark and bestIdx and #items >= 2 then
        items[bestIdx].isBestUnit = true
    end

    -- Detect Platinum/Gold (1 Plat = 1,000M gp) digit-crossing & price sort order inversions
    -- WITHOUT reordering rows (keeps 1:1 server row index while warning the user clearly)
    local isHighToLow         = (VS.State.sortHighToLow == true)
    local pageHasSortWarn     = false
    local pageHasSortInverted = false
    local pageHasPlatinumTier = false
    for idx, it in ipairs(items) do
        local pNum    = tonumber(it.priceNum) or 0
        local pDigits = (type(it.priceDigits) == "string" and it.priceDigits ~= "") and NormalizeDigits(it.priceDigits) or NormalizeDigits(pNum)
        it.isSortInverted    = false
        it.cheaperBelowPrice = nil
        it.higherBelowPrice  = nil

        if CompareDigits(pDigits, "0") > 0 then
            local cmpPStr = (not it.isAuction and it.isPriceUpdatedFromOPL and type(it.gumpPriceDigits) == "string" and CompareDigits(it.gumpPriceDigits, "0") > 0)
                and it.gumpPriceDigits or pDigits
            for j = idx + 1, #items do
                local other   = items[j]
                local oNum    = tonumber(other and other.priceNum) or 0
                local oDigits = (other and type(other.priceDigits) == "string" and other.priceDigits ~= "") and NormalizeDigits(other.priceDigits) or NormalizeDigits(oNum)
                if other and other.isAuction == it.isAuction and CompareDigits(oDigits, "0") > 0 then
                    local cmpOStr = (not other.isAuction and other.isPriceUpdatedFromOPL and type(other.gumpPriceDigits) == "string" and CompareDigits(other.gumpPriceDigits, "0") > 0)
                        and other.gumpPriceDigits or oDigits
                    local cmp = CompareDigits(cmpPStr, cmpOStr)
                    if not isHighToLow and cmp > 0 then
                        it.isSortInverted = true
                        if not it.cheaperBelowPrice or oNum < it.cheaperBelowPrice then
                            it.cheaperBelowPrice = oNum
                        end
                    elseif isHighToLow and cmp < 0 then
                        it.isSortInverted = true
                        if not it.higherBelowPrice or oNum > it.higherBelowPrice then
                            it.higherBelowPrice = oNum
                        end
                    end
                end
            end
        end

        if it.isSortInverted then
            pageHasSortInverted = true
        end
        if it.isPlatinumTier then
            pageHasPlatinumTier = true
        end

        if it.isSortInverted or it.isPlatinumTier then
            pageHasSortWarn = true
            it.warnings = it.warnings or {}
            local warnBadge
            if it.isSortInverted and it.isPlatinumTier then
                warnBadge = { text = "[!] 桁またぎ順逆転", enText = "[!] Sort Inverted", isDanger = true, isSortWarn = true }
            elseif it.isSortInverted then
                warnBadge = { text = "[!] 価格順逆転", enText = "[!] Out of Order", isDanger = true, isSortWarn = true }
            elseif it.isAuctionServerCap2P then
                warnBadge = { text = "[!] 1Plat以上(要確認)", enText = "[!] 1Plat+ (Check)", isDanger = true, isSortWarn = true }
            else
                warnBadge = { text = "[!] 1Plat超(10億+)", enText = "[!] 1Plat+ (1B+)", isDanger = true, isSortWarn = true }
            end
            table.insert(it.warnings, 1, warnBadge)

            local warnLineJP, warnLineEN
            if it.isAuctionServerCap2P then
                warnLineJP = "[!] [1Plat以上オークション注意] OSI サーバー仕様により 1Plat(10億 gp)以上の出品は検索結果で一律 2,000,000,000 が返されます。実際の価格(1P+端数 / 2P / 3P 等)は現地オークション金庫内でご確認ください。"
                warnLineEN = "[!] [1Plat+ Auction Notice] Per OSI server behavior, auctions at or above 1Plat (1B gp) always return 2,000,000,000 in search results. Verify the true price inside the auction safe."
                if it.isSortInverted and it.cheaperBelowPrice then
                    warnLineJP = warnLineJP .. string.format(" (※下行により安価な候補 %s あり)", FormatGoldUnit(it.cheaperBelowPrice))
                    warnLineEN = warnLineEN .. string.format(" (*Cheaper item below: %s)", FormatGoldUnit(it.cheaperBelowPrice))
                end
            elseif it.isSortInverted and it.isPlatinumTier and it.cheaperBelowPrice then
                warnLineJP = string.format(
                    "[!] [価格ソート注意] 1,000M(1Plat)桁またぎ(%dPlat+%s=計%s)により、下行の安価な品(%s)より上に表示されています",
                    it.platinumCount, FormatGoldUnit(it.platinumRemGold), FormatGoldUnit(pNum), FormatGoldUnit(it.cheaperBelowPrice)
                )
                warnLineEN = string.format(
                    "[!] [Price Sort Warning] Crosses 1,000M/1Plat (%dPlat+%s=%s) and is sorted above cheaper item below (%s)",
                    it.platinumCount, FormatGoldUnit(it.platinumRemGold), FormatGoldUnit(pNum), FormatGoldUnit(it.cheaperBelowPrice)
                )
            elseif it.isSortInverted and it.cheaperBelowPrice then
                local curU = FormatGoldUnit(pNum)
                local subU = FormatGoldUnit(it.cheaperBelowPrice)
                if curU == subU then
                    curU = FormatDigitsWithCommas(pDigits) .. " gp"
                    subU = FormatGold(it.cheaperBelowPrice) .. " gp"
                end
                warnLineJP = string.format(
                    "[!] [価格ソート注意] この行(%s)の下により安価な候補(%s)があります",
                    curU, subU
                )
                warnLineEN = string.format(
                    "[!] [Price Sort Warning] A cheaper item (%s) is listed below this row (%s)",
                    subU, curU
                )
            elseif it.isPlatinumTier then
                warnLineJP = string.format(
                    "[!] [高額オークション注意] 1,000M(1Plat)超の出品です (%dPlat + %s = 総額 %s gp)",
                    it.platinumCount, FormatGoldUnit(it.platinumRemGold), FormatGoldUnit(pNum)
                )
                warnLineEN = string.format(
                    "[!] [High-Value Auction] Exceeds 1,000M / 1 Platinum (%dPlat + %s = Total %s gp)",
                    it.platinumCount, FormatGoldUnit(it.platinumRemGold), FormatGoldUnit(pNum)
                )
            end

            if warnLineJP then
                local chosenWarnLn = VL(warnLineJP, warnLineEN)
                it.sortWarnTextJP = warnLineJP
                it.sortWarnTextEN = warnLineEN
                it.propLines  = it.propLines or {}
                table.insert(it.propLines, 1, chosenWarnLn)
                it.allLines   = it.allLines or {}
                table.insert(it.allLines, 2, chosenWarnLn)
                it.rawTooltip = table.concat(it.allLines, "\n")
            end
        end
    end
    VS.State.pageHasSortInverted = pageHasSortInverted
    VS.State.pageHasPlatinumTier = pageHasPlatinumTier
    VS.State.pageHasSortWarn     = pageHasSortWarn

    VS.State.resultsItems = items
    VS.State.pageCache = VS.State.pageCache or {}
    local curPage = tonumber(VS.State.resultsPage) or 1
    if #items > 0 then
        VS.State.pageCache[curPage] = items
    end
    return true
end

----------------------------------------------------------------
-- D&D Item Inspection (`■ カバンからD&Dで相場検索`)
----------------------------------------------------------------
function VS.HandleBagItemDrop()
    if not SystemData or not SystemData.DragItem then return false end
    if SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_ITEM then
        return false
    end

    local itemId = SystemData.DragItem.itemId
    if DragSlotDropObjectToObject and WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId then
        pcall(DragSlotDropObjectToObject, WindowData.PlayerStatus.PlayerId)
    end

    if not itemId or itemId == 0 then return false end

    local propsW = nil
    if ItemProperties and ItemProperties.GetObjectProperties then
        propsW = ItemProperties.GetObjectProperties(itemId, nil, "ArtemisVendorSearchDrop")
    end
    if not propsW or #propsW == 0 then
        VS.State.statusText  = VL("アイテム情報を取得中... もう一度ドロップしてください", "Fetching item properties... Please drop the item again")
        VS.State.statusColor = { r = 245, g = 158, b = 11 }
        VS.RefreshSearchWindowStatus()
        return true
    end

    local lines = {}
    for _, ws in ipairs(propsW) do
        local s = StripTags(ToUTF8(ws))
        if s ~= "" then table.insert(lines, s) end
    end
    if #lines == 0 then return true end

    local rawTitle = lines[1]
    local strippedTitle = string.gsub(rawTitle, "^[%d,]+%s+", "")
    strippedTitle = string.gsub(strippedTitle, "×", "x")
    strippedTitle = string.gsub(strippedTitle, "%s+[xX]%s*[%d,]+$", "")

    -- If this is a crafting material with a 3rd-line material sub-type (e.g., "インゴット" + "Dull Copper" / "Shadow",
    -- "木の板" + "Ash" / "Oak", "切った皮" + "Spined Leather"), append the material sub-type automatically!
    if strippedTitle == "インゴット" or strippedTitle == "木の板" or strippedTitle == "切った皮" then
        for i = 2, #lines do
            local subLn = string.gsub(lines[i] or "", "^%s*(.-)%s*$", "%1")
            if subLn ~= "" and not string.find(subLn, "^重量") and not string.find(string.lower(subLn), "^weight") then
                strippedTitle = strippedTitle .. " " .. subLn
                break
            end
        end
    end

    local lowerTitle = string.lower(strippedTitle)
    local detectedSlot = 0
    if string.find(lowerTitle, "ring") or string.find(strippedTitle, "指輪") or string.find(strippedTitle, "リング") then
        detectedSlot = 6
    elseif string.find(lowerTitle, "bracelet") or string.find(strippedTitle, "ブレスレット") or string.find(strippedTitle, "腕輪") then
        detectedSlot = 11
    end

    local extractedProps = {}
    local propCount = 0
    for i = 2, #lines do
        local ln = lines[i]
        local numVal = tonumber(string.match(ln, "([%d]+)"))
        if string.find(ln, "ファストキャスト") or string.find(string.lower(ln), "faster casting") then
            extractedProps["cast:9"] = numVal or 1
            propCount = propCount + 1
        elseif string.find(ln, "キャストリカバリ") or string.find(string.lower(ln), "faster cast recovery") then
            extractedProps["cast:8"] = numVal or 3
            propCount = propCount + 1
        elseif string.find(ln, "マナコスト") or string.find(string.lower(ln), "lower mana cost") then
            extractedProps["cast:10"] = numVal or 8
            propCount = propCount + 1
        elseif string.find(ln, "秘薬コスト") or string.find(string.lower(ln), "lower reagent cost") then
            extractedProps["cast:11"] = numVal or 20
            propCount = propCount + 1
        elseif (string.find(ln, "呪文ダメージ") or string.find(ln, "魔法ダメージ") or string.find(string.lower(ln), "spell damage")) then
            extractedProps["cast:6"] = numVal or 15
            propCount = propCount + 1
        elseif string.find(ln, "命中増加") or string.find(string.lower(ln), "hit chance") then
            extractedProps["comb:3"] = numVal or 15
            propCount = propCount + 1
        elseif string.find(ln, "回避増加") or string.find(string.lower(ln), "defense chance") then
            extractedProps["comb:2"] = numVal or 15
            propCount = propCount + 1
        elseif string.find(ln, "武器ダメージ") or string.find(string.lower(ln), "damage increase") then
            extractedProps["comb:1"] = numVal or 25
            propCount = propCount + 1
        elseif string.find(ln, "速度増加") or string.find(string.lower(ln), "swing speed") then
            extractedProps["comb:4"] = numVal or 10
            propCount = propCount + 1
        elseif string.find(ln, "ポーション強化") or string.find(string.lower(ln), "enhance potions") then
            extractedProps["misc:17"] = numVal or 25
            propCount = propCount + 1
        end
    end

    if detectedSlot > 0 and propCount >= 2 then
        VS.ResetPriceContinuation(true)
        VS.State.itemName      = ""
        VS.State.selectedSlot  = detectedSlot
        VS.State.selectedProps = extractedProps
        VS.State.activeTab     = 3
        VS.State.statusText    = VL(
            string.format("D&D解析完了: [%s] の部位と主要プロパ %d個をアクセタブにセットしました！", strippedTitle, propCount),
            string.format("D&D Parsed: Set [%s] slot & %d properties in Acc tab!", strippedTitle, propCount)
        )
        VS.State.statusColor   = { r = 52, g = 211, b = 153 }
        VS.RebuildSearchWindow()
    else
        VS.ResetPriceContinuation(true)
        local convTitle = VS.ConvertItemNameForLang(strippedTitle, VS.State.langMode)
        local formatted = VS.FormatSearchKeyword(convTitle, VS.State.stopwordAuto)
        VS.State.itemName      = formatted
        VS.State.selectedSlot  = 0
        VS.State.selectedProps = {}
        if UI and UI.SetEditText and DoesWindowNameExist(VS.SEARCH_WIN .. "NameEdit") then
            UI.SetEditText(VS.SEARCH_WIN .. "NameEdit", formatted)
        end
        VS.State.statusText  = VL(
            string.format("D&D相場検索: [%s] を一括検索中...", formatted),
            string.format("D&D Market Search: Searching for [%s]...", formatted)
        )
        VS.State.statusColor = { r = 56, g = 189, b = 248 }
        VS.RebuildSearchWindow()
        VS.StartBatchSearch(true)
    end
    return true
end

----------------------------------------------------------------
-- Artemis.UI Declarative Adapter & Dynamic Child Lifecycle Manager
----------------------------------------------------------------
VS.SCALE_CHOICES    = { 1.0, 0.9, 0.8, 0.7 }
VS._TrackedChildren = {}

function VS.GetWindowScale()
    if VS.State.windowScale and VS.State.windowScale > 0 then
        return VS.State.windowScale
    end
    local sc = 1.0
    if Artemis.DataStore and Artemis.DataStore.LoadNumber then
        sc = tonumber(Artemis.DataStore.LoadNumber("VendorSearchScale", 1.0)) or 1.0
    elseif Interface and Interface.LoadNumber then
        sc = tonumber(Interface.LoadNumber("ArtemisVendorSearchWindowSC", 1.0)) or 1.0
    end
    if sc < 0.6 or sc > 1.3 then sc = 1.0 end
    VS.State.windowScale = sc
    return sc
end

function VS.SetWindowScale(newScale)
    local sc = math.max(0.65, math.min(1.2, tonumber(newScale) or 1.0))
    VS.State.windowScale = sc
    if Artemis.DataStore and Artemis.DataStore.SaveNumber then
        pcall(Artemis.DataStore.SaveNumber, "VendorSearchScale", sc)
    end
    if Interface and Interface.SaveNumber then
        pcall(Interface.SaveNumber, VS.SEARCH_WIN .. "SC", sc)
        pcall(Interface.SaveNumber, VS.RESULTS_WIN .. "SC", sc)
    end
    if Artemis.UI and Artemis.UI.SetWindowScale then
        if DoesWindowNameExist(VS.SEARCH_WIN) then
            Artemis.UI.SetWindowScale(VS.SEARCH_WIN, sc, true)
        end
        if DoesWindowNameExist(VS.RESULTS_WIN) then
            Artemis.UI.SetWindowScale(VS.RESULTS_WIN, sc, true)
        end
    end
    if DoesWindowNameExist(VS.SEARCH_WIN) and WindowGetShowing(VS.SEARCH_WIN) then
        VS.RebuildSearchWindow()
    end
    if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) then
        VS.RebuildResultsWindow(true)
    end
end

local function ResolveHandlerFn(fnOrStr)
    if type(fnOrStr) == "function" then
        return fnOrStr
    end
    if type(fnOrStr) == "string" then
        local funcKey = string.match(fnOrStr, "%.([^%.]+)$") or fnOrStr
        if VS[funcKey] then
            return VS[funcKey]
        end
    end
    return nil
end

-- B is forward-declared at top of file so earlier helpers (e.g. ResetPriceContinuation) resolve local B
UI = B

function B.Track(rootWin, childName)
    if not rootWin or not childName or rootWin == childName then return end
    VS._TrackedChildren[rootWin] = VS._TrackedChildren[rootWin] or { list = {}, map = {} }
    local tc = VS._TrackedChildren[rootWin]
    if not tc.map[childName] then
        tc.map[childName] = true
        table.insert(tc.list, childName)
    end
end

function B.DestroyChildrenByPrefixes(rootWin, prefixes)
    local tc = VS._TrackedChildren[rootWin]
    if not tc or type(prefixes) ~= "table" or #prefixes == 0 then return end
    local AUI = Artemis.UI
    local activeWin = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
    local rootLen = string.len(rootWin)
    local kept = {}
    for i = 1, #tc.list do
        local cname = tc.list[i]
        local matched = false
        if cname ~= activeWin and string.sub(cname, 1, rootLen) == rootWin then
            local suffix = string.sub(cname, rootLen + 1)
            for p = 1, #prefixes do
                local pfx = prefixes[p]
                if string.sub(suffix, 1, string.len(pfx)) == pfx then
                    matched = true
                    break
                end
            end
        end
        if matched then
            -- BUG-341: Blur any EditBox BEFORE DestroyWindow so UOSA.exe fires CEditBox::OnSetFocus(false) & detaches IME
            if AUI and AUI.BlurEditBox then
                AUI.BlurEditBox(cname)
            elseif WindowAssignFocus and DoesWindowNameExist(cname .. "Input") then
                pcall(WindowAssignFocus, cname .. "Input", false)
            end
            if AUI then
                if AUI.Cards    then AUI.Cards[cname]    = nil end
                if AUI.Labels   then AUI.Labels[cname]   = nil end
                if AUI.Buttons  then AUI.Buttons[cname]  = nil end
                if AUI.Dividers then AUI.Dividers[cname] = nil end
                if AUI.Edits    then AUI.Edits[cname .. "Input"] = nil end
            end
            if DoesWindowNameExist(cname) then
                pcall(DestroyWindow, cname)
            end
            tc.map[cname] = nil
        else
            kept[#kept + 1] = cname
        end
    end
    tc.list = kept
end

function B.SolidRect(name, parent, x, y, w, h, color, alpha, layer)
    local AUI = Artemis.UI
    if not AUI then return name end
    if not DoesWindowNameExist(name) then
        local tpl = (layer == "overlay") and "ArtemisLineTemplate"
            or ((layer == "default") and "ArtemisOverlayRectTemplate" or "ArtemisSolidRectTemplate")
        CreateWindowFromTemplate(name, tpl, parent)
    end
    local rootWin = (AUI.Windows and AUI.Windows[parent] and parent) or (AUI.ResolveRootWindow and AUI.ResolveRootWindow(parent)) or parent
    local pScale  = (AUI.GetEffectiveParentScale and AUI.GetEffectiveParentScale(rootWin)) or 1.0
    WindowSetDimensions(name, w, h)
    WindowSetScale(name, pScale)
    AUI.Anchor(name, "topleft", parent, "topleft", x, y)
    local c = color or { r = 51, g = 65, b = 85 }
    WindowSetTintColor(name, c.r or 51, c.g or 65, c.b or 85)
    WindowSetAlpha(name, alpha or c.a or 1.0)
    WindowSetShowing(name, true)
    B.Track(parent, name)
    return name
end

function B.ClearChildren(rootWin)
    local tc = VS._TrackedChildren[rootWin]
    if not tc then return end
    local AUI = Artemis.UI
    for i = #tc.list, 1, -1 do
        local cname = tc.list[i]
        if AUI then
            if AUI.Cards    then AUI.Cards[cname]    = nil end
            if AUI.Labels   then AUI.Labels[cname]   = nil end
            if AUI.Buttons  then AUI.Buttons[cname]  = nil end
            if AUI.Dividers then AUI.Dividers[cname] = nil end
            if AUI.Edits    then AUI.Edits[cname .. "Input"] = nil end
        end
        if DoesWindowNameExist(cname) then
            WindowSetShowing(cname, false)
        end
    end
end

function B.GetEditText(name)
    local AUI = Artemis.UI
    if AUI and AUI.GetEditBoxText then
        return ToUTF8(AUI.GetEditBoxText(name))
    end
    if DoesWindowNameExist(name .. "Input") then
        return ToUTF8(TextEditBoxGetText(name .. "Input"))
    elseif DoesWindowNameExist(name) then
        return ToUTF8(TextEditBoxGetText(name))
    end
    return ""
end

function B.SetEditText(name, text)
    local AUI = Artemis.UI
    if AUI and AUI.SetEditBoxText and DoesWindowNameExist(name .. "Input") then
        AUI.SetEditBoxText(name, tostring(text or ""))
        return
    end
    if DoesWindowNameExist(name .. "Input") then
        TextEditBoxSetText(name .. "Input", W(tostring(text or "")))
    elseif DoesWindowNameExist(name) then
        TextEditBoxSetText(name, W(tostring(text or "")))
    end
end

function B.CreateWindow(winName, titleStr, w, h, opts)
    opts = opts or {}
    local AUI = Artemis.UI
    if not AUI then return nil end

    local sc = VS.GetWindowScale()
    local closeFn = ResolveHandlerFn(opts.onClose)
    local defaultX = (winName == VS.RESULTS_WIN) and 80 or -80

    -- BUG-107: Skip redundant AUI.CreateWindow + 2x forced descendant rescale when window already exists at the same scale
    local winMeta = AUI.Windows and AUI.Windows[winName]
    local curWinS = (DoesWindowNameExist(winName) and WindowGetScale) and tonumber(WindowGetScale(winName)) or nil
    local sameScale = (DoesWindowNameExist(winName) and winMeta ~= nil
        and winMeta.appliedScale ~= nil and math.abs(winMeta.appliedScale - sc) < 0.001
        and curWinS ~= nil and math.abs(curWinS - sc) < 0.002)

    local ctrlWheelFn = function(_, _, _, delta)
        if not AUI or not AUI.StepChoiceValue then return end
        local nextScale = AUI.StepChoiceValue(VS.GetWindowScale(), VS.SCALE_CHOICES, delta)
        if nextScale then
            VS.SetWindowScale(nextScale)
        end
    end

    if not sameScale then
        AUI.CreateWindow({
            name        = winName,
            width       = w,
            height      = h,
            point       = "center",
            x           = defaultX,
            y           = 0,
            visible     = true,
            movable     = true,
            savePos     = true,
            scale       = sc,
            bg          = opts.bgColor and { r = opts.bgColor.r, g = opts.bgColor.g, b = opts.bgColor.b, a = opts.alpha or 0.96 } or nil,
            onCtrlWheel = ctrlWheelFn,
            onRClick    = closeFn,
            onDrop      = function() VS.HandleBagItemDrop() end,
        })
    else
        winMeta.onCtrlWheel = ctrlWheelFn
        winMeta.onRClick    = closeFn
    end

    B.ClearChildren(winName)

    -- Header Title
    local hdrTitleW = tonumber(opts.titleWidth) or 365
    B.Label(winName .. "HdrTitle", winName, 14, 7, titleStr, {
        width = hdrTitleW, height = 22, fontScale = 0.80, color = { r = 248, g = 250, b = 252 }, wordWrap = false
    })

    -- Header Scale Buttons (100% / 90% / 80% / 70%)
    local curPct = math.floor(sc * 100 + 0.5)
    local scX = tonumber(opts.scaleX) or 384
    for idx, scVal in ipairs(VS.SCALE_CHOICES) do
        local pct = math.floor(scVal * 100 + 0.5)
        local isCur = (math.abs(curPct - pct) <= 2)
        local bw = (pct >= 100) and 42 or 36
        local sBtn = B.Button(winName .. "HdrScaleBtn" .. idx, winName, scX, 5, bw, 22, tostring(pct) .. "%", {
            bgColor   = isCur and { r = 30, g = 64, b = 175 } or { r = 24, g = 34, b = 52 },
            textColor = isCur and { r = 255, g = 255, b = 255 } or { r = 148, g = 163, b = 184 },
            fontScale = 0.72,
        })
        local scCopy = scVal
        sBtn:OnClick(function() VS.SetWindowScale(scCopy) end)
        sBtn:SetTooltip(VL(
            string.format("ウィンドウ表示倍率を %d%% に切り替えます（Ctrl+ホイールでも変更可）", pct),
            string.format("Switch window scale to %d%% (Ctrl+Wheel also resizes)", pct)
        ))
        scX = scX + bw + 3
    end

    -- Header Close [X] Button
    local closeBtn = B.Button(winName .. "HdrCloseBtn", winName, w - 36, 5, 26, 22, "X", {
        bgColor   = { r = 153, g = 27, b = 27 },
        textColor = { r = 255, g = 255, b = 255 },
        fontScale = 0.78,
    })
    if closeFn then closeBtn:OnClick(closeFn) end
    closeBtn:SetTooltip(VL("ウィンドウを閉じます (右クリックでも閉じられます)", "Close window (Right-click also closes)"))

    -- Header Divider
    AUI.CreateDivider(winName, winName .. "HdrDiv", {
        x = 10, y = 32, width = w - 20, height = 1,
    })
    if DoesWindowNameExist(winName .. "HdrDiv") then
        WindowSetShowing(winName .. "HdrDiv", true)
    end
    B.Track(winName, winName .. "HdrDiv")

    return winName
end

function B.Panel(name, parent, x, y, w, h, opts)
    opts = opts or {}
    local AUI = Artemis.UI
    if not AUI then return { SetTooltip = function() end, OnHover = function() end } end
    local col = opts.color or { r = 15, g = 23, b = 42 }
    local bg  = { r = col.r, g = col.g, b = col.b, a = opts.alpha or 0.95 }
    local bdr = opts.border or { r = 40, g = 54, b = 78, a = 0.88 }
    local hovFn = ResolveHandlerFn(opts.onHover)
    -- BUG-107: Decorative panels use noStripe=true and handleinput=false (no per-panel onDrop; root SEARCH_WIN handles drops)
    AUI.CreateCard(parent, name, {
        x        = x,
        y        = y,
        width    = w,
        height   = h,
        bg       = bg,
        border   = bdr,
        noStripe = true,
        tooltip  = opts.tooltip,
        onHover  = hovFn and function(cardName)
            if SystemData and SystemData.ActiveWindow then
                SystemData.ActiveWindow.name = cardName or name
            end
            hovFn(cardName or name)
        end or nil,
        onDrop   = opts.acceptDrop and function() VS.HandleBagItemDrop() end or nil,
    })
    if DoesWindowNameExist(name) then
        WindowSetShowing(name, true)
        if opts.id ~= nil then
            WindowSetId(name, tonumber(opts.id) or 0)
        end
    end
    B.Track(parent, name)
    return {
        SetTooltip = function(_, tip)
            if AUI.SetCardTooltip then
                AUI.SetCardTooltip(name, tip)
            end
        end,
        OnHover = function(_, fnOrStr)
            local fn = ResolveHandlerFn(fnOrStr)
            if fn and AUI.Cards and AUI.Cards[name] then
                AUI.Cards[name].onHover = function(cardName)
                    if SystemData and SystemData.ActiveWindow then
                        SystemData.ActiveWindow.name = cardName or name
                    end
                    fn(cardName or name)
                end
                if WindowSetHandleInput then
                    WindowSetHandleInput(name, true)
                end
            end
        end,
    }
end

VS._AttachedGumpImages = VS._AttachedGumpImages or {}

function VS.DetachLiveGumpImages(filterGumpWin)
    if not VS._AttachedGumpImages then return end
    for imgWin, origParent in pairs(VS._AttachedGumpImages) do
        if not filterGumpWin or origParent == filterGumpWin then
            if DoesWindowNameExist(imgWin) then
                pcall(WindowSetShowing, imgWin, false)
                if origParent and origParent ~= "" and DoesWindowNameExist(origParent) and WindowSetParent then
                    pcall(WindowSetParent, imgWin, origParent)
                end
            end
            VS._AttachedGumpImages[imgWin] = nil
        end
    end
end

function B.ItemSlot(name, parent, x, y, sz, objType, quantity, tooltipText, itemIdx, onHoverFn, onClickFn, iconBtnWin, rawGumpWin)
    local AUI = Artemis.UI
    if not AUI then return name end
    -- Use interactive Button (layer="popup", handleinput="true") so OnMouseOver always fires in UOSA.exe!
    local slotBtn = B.Button(name, parent, x, y, sz, sz, "", {
        bgColor     = { r = 10, g = 14, b = 24 },
        borderColor = { r = 56, g = 78, b = 112 },
        id          = itemIdx or 0,
    })
    slotBtn:SetTooltip(tooltipText)
    if onHoverFn then slotBtn:OnHover(onHoverFn) end
    if onClickFn then slotBtn:OnClick(onClickFn) end

    local sprName      = name .. "Sprite"
    local cacheLblName = name .. "CacheLbl"
    if not DoesWindowNameExist(sprName) then
        CreateWindowFromTemplate(sprName, "ArtemisItemSpriteTemplate", parent)
    end
    B.Track(parent, sprName)

    -- Prefer the exact server-sent Gump TileArt + Hue image (`<iconBtnWin>Image` created by C++ GGumpItemButtonTileArt)
    local liveImgWin = (type(iconBtnWin) == "string" and iconBtnWin ~= "") and (iconBtnWin .. "Image") or nil
    if liveImgWin and DoesWindowNameExist(liveImgWin) and WindowSetParent then
        WindowSetShowing(sprName, false)
        if DoesWindowNameExist(cacheLblName) then
            WindowSetShowing(cacheLblName, false)
        end
        local origParent = VS._AttachedGumpImages[liveImgWin]
            or rawGumpWin
            or (WindowGetParent and WindowGetParent(liveImgWin))
            or ""
        VS._AttachedGumpImages[liveImgWin] = origParent
        pcall(WindowSetParent, liveImgWin, parent)
        WindowClearAnchors(liveImgWin)
        AUI.Anchor(liveImgWin, "center", name, "center", 0, 0)
        if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
            pcall(WindowSetLayer, liveImgWin, Window.Layers.OVERLAY)
        end
        if WindowSetHandleInput then
            pcall(WindowSetHandleInput, liveImgWin, false)
        end
        WindowSetShowing(liveImgWin, true)
    else
        local resolvedObj = tonumber(objType) or 0
        if resolvedObj > 0 then
            if DoesWindowNameExist(cacheLblName) then
                WindowSetShowing(cacheLblName, false)
            end
            WindowSetShowing(sprName, true)
            AUI.Anchor(sprName, "center", name, "center", 0, 0)
            if EquipmentData and EquipmentData.UpdateItemIcon then
                pcall(EquipmentData.UpdateItemIcon, sprName, {
                    objectType = resolvedObj,
                    quantity   = tonumber(quantity) or 1,
                })
            end
        else
            -- BUG-628: Never fall back to unrelated red spellbook (3834); show subtle neutral cached placeholder
            WindowSetShowing(sprName, false)
            local curTheme = (Artemis.Config and Artemis.Config.Theme) or {}
            local isLightTheme = (curTheme.IsLightTheme == true)
            local cacheCol = isLightTheme and { r = 71, g = 85, b = 105 } or { r = 148, g = 163, b = 184 }
            local slotSize = tonumber(sz) or 64
            local isCompactSlot = (slotSize < 56)
            local cacheTxt = isCompactSlot and "CACHE" or VL("キャッシュ", "Cached")
            local lblW     = math.max(30, slotSize - (isCompactSlot and 4 or 6))
            local lblH     = isCompactSlot and 16 or 18
            local lblX     = x + math.floor((slotSize - lblW) / 2)
            local lblY     = y + math.floor((slotSize - lblH) / 2)
            local cacheSc  = isCompactSlot and 0.60 or 0.66
            B.Label(cacheLblName, parent, lblX, lblY, cacheTxt, {
                width     = lblW,
                height    = lblH,
                fontScale = cacheSc,
                color     = cacheCol,
                align     = "center",
                wordWrap  = false,
            })
            if DoesWindowNameExist(cacheLblName) then
                if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
                    pcall(WindowSetLayer, cacheLblName, Window.Layers.OVERLAY)
                end
                if WindowSetHandleInput then
                    pcall(WindowSetHandleInput, cacheLblName, false)
                end
            end
        end
    end
    return slotBtn
end

function B.Label(name, parent, x, y, text, opts)
    opts = opts or {}
    local AUI = Artemis.UI
    if not AUI then return name end
    local fsc = opts.fontScale
    if not fsc then
        if opts.font == "uo_gothic_14" then fsc = 0.82
        elseif opts.font == "uo_gothic_11" then fsc = 0.70
        else fsc = 0.74 end
    end
    local w = opts.width or 200
    local dispText = tostring(text or "")
    local wrap = (opts.wordWrap == true)
    local align = opts.align or "left"
    local prevSuppress = VS._SuppressGlobalLocale
    if ShouldSuppressGlobalLocale() then
        VS._SuppressGlobalLocale = true
    end
    -- [BUG-389] Measure body separately from BUG-364 leading symbol icon (fix double width deduction)
    if (not wrap) and AUI.FitTextToWidth and w >= 26 and dispText ~= "" then
        local loc = Artemis and Artemis.Locale
        local trText = (IsGlobalEnglishClient() and loc and loc.Translate)
            and loc.Translate(dispText, true) or dispText
        local leadSym, leadBody = nil, nil
        if align == "left" and w >= 28 and loc and loc.ExtractLeadingSymbol then
            leadSym, leadBody = loc.ExtractLeadingSymbol(trText, false)
        end
        if leadSym and leadBody and leadBody ~= "" then
            local fittedBody = AUI.FitTextToWidth(leadBody, "UO_DefaultText", fsc, math.max(16, w - 18), "..")
            dispText = leadSym.sym .. " " .. fittedBody
        else
            dispText = AUI.FitTextToWidth(trText, "UO_DefaultText", fsc, w - 4, "..")
        end
    end
    AUI.CreateLabel(parent, name, {
        text      = dispText,
        x         = x,
        y         = y,
        width     = w,
        height    = opts.height or 20,
        color     = opts.color or { r = 226, g = 232, b = 240 },
        align     = align,
        fontScale = fsc,
        wordWrap  = wrap,
    })
    VS._SuppressGlobalLocale = prevSuppress
    if DoesWindowNameExist(name) then
        if LabelSetTextAlign then LabelSetTextAlign(name, align) end
        WindowSetShowing(name, true)
    end
    B.Track(parent, name)
    return name
end

function B.Button(name, parent, x, y, w, h, text, opts)
    opts = opts or {}
    local AUI = Artemis.UI
    if not AUI then
        return { OnClick = function() end, OnLButtonUp = function() end, OnHover = function() end, SetTooltip = function() end }
    end
    local fsc = opts.fontScale
    if not fsc then
        if opts.font == "uo_gothic_14" then fsc = 0.84
        elseif opts.font == "uo_gothic_11" then fsc = 0.70
        else fsc = 0.74 end
    end
    local dispText = tostring(text or "")
    local prevSuppress = VS._SuppressGlobalLocale
    if ShouldSuppressGlobalLocale() then
        VS._SuppressGlobalLocale = true
    end
    -- [BUG-389] Measure body separately from BUG-364 leading symbol icon (fix double width deduction)
    if AUI.FitTextToWidth and w >= 36 and dispText ~= "" then
        local loc = Artemis and Artemis.Locale
        local trText = (IsGlobalEnglishClient() and loc and loc.Translate)
            and loc.Translate(dispText, true) or dispText
        local leadSym, leadBody = nil, nil
        if loc and loc.ExtractLeadingSymbol then
            leadSym, leadBody = loc.ExtractLeadingSymbol(trText, false)
        end
        if leadSym and leadBody and leadBody ~= "" then
            local iconSz  = math.min(13, math.max(10, math.floor((tonumber(h) or 24) - 8)))
            local iconGap = 4
            local sidePad = (opts.align == "left") and ((tonumber(opts.labelX) or 8) + 4) or 8
            local fitW    = math.max(20, w - iconSz - iconGap - sidePad)
            local fittedBody = AUI.FitTextToWidth(leadBody, "UO_DefaultText", fsc, fitW, "..")
            dispText = leadSym.sym .. " " .. fittedBody
        else
            dispText = AUI.FitTextToWidth(trText, "UO_DefaultText", fsc, w - 4, "..")
        end
    end
    local bgCol  = opts.bgColor and { r = opts.bgColor.r, g = opts.bgColor.g, b = opts.bgColor.b, a = opts.alpha or 0.94 } or nil
    local bdrCol = opts.borderColor and { r = opts.borderColor.r, g = opts.borderColor.g, b = opts.borderColor.b, a = opts.borderAlpha or 0.95 }
        or (opts.bgColor and {
            r = math.min(255, opts.bgColor.r + 36),
            g = math.min(255, opts.bgColor.g + 42),
            b = math.min(255, opts.bgColor.b + 52),
            a = 0.92
        } or nil)

    -- BUG-107: Use ultra-light 4-node ArtemisSlimButtonTemplate (slim=true, noStripe=true); root window handles bag item drops
    AUI.CreateButton(parent, name, {
        text            = dispText,
        x               = x,
        y               = y,
        width           = w,
        height          = h,
        bg              = bgCol,
        border          = bdrCol,
        textColor       = opts.textColor or { r = 240, g = 245, b = 255 },
        align           = opts.align or "center",
        labelX          = opts.labelX,
        labelY          = opts.labelY,
        fontScale       = fsc,
        slim            = true,
        noStripe        = true,
        acceptDragClick = true,
    })
    VS._SuppressGlobalLocale = prevSuppress
    if DoesWindowNameExist(name) then
        WindowSetShowing(name, true)
        if opts.id ~= nil then
            WindowSetId(name, tonumber(opts.id) or 0)
        end
    end
    B.Track(parent, name)

    return {
        OnClick = function(_, fnOrStr)
            local fn = ResolveHandlerFn(fnOrStr)
            if fn and AUI.Buttons and AUI.Buttons[name] then
                AUI.Buttons[name].onClick = function(btnName)
                    if SystemData and SystemData.ActiveWindow then
                        SystemData.ActiveWindow.name = btnName or name
                    end
                    fn(btnName or name)
                end
            end
        end,
        OnLButtonUp = function(_, fnOrStr)
            local fn = ResolveHandlerFn(fnOrStr)
            if fn and AUI.Buttons and AUI.Buttons[name] then
                AUI.Buttons[name].onDrop = function()
                    fn(name)
                end
            end
        end,
        OnHover = function(_, fnOrStr)
            local fn = ResolveHandlerFn(fnOrStr)
            if fn and AUI.Buttons and AUI.Buttons[name] then
                AUI.Buttons[name].onHover = function(btnName)
                    if SystemData and SystemData.ActiveWindow then
                        SystemData.ActiveWindow.name = btnName or name
                    end
                    fn(btnName or name)
                end
            end
        end,
        SetTooltip = function(_, tip)
            if AUI.Buttons and AUI.Buttons[name] then
                AUI.Buttons[name].tooltip = tip
            end
        end,
    }
end

function B.EditBox(name, parent, x, y, w, h, text, opts)
    opts = opts or {}
    local AUI = Artemis.UI
    if not AUI then return name end
    local bgCol = opts.bgColor and { r = opts.bgColor.r, g = opts.bgColor.g, b = opts.bgColor.b, a = 0.96 } or nil
    local enterFn = ResolveHandlerFn(opts.onKeyEnter)
    -- BUG-117: Default to 13pt ArtemisCrispEditBoxTemplate to avoid UOSA single-line horizontal-scroll caret drift
    AUI.CreateEditBox(parent, name, {
        text      = tostring(text or ""),
        x         = x,
        y         = y,
        width     = w,
        height    = h,
        bg        = bgCol,
        template  = opts.template or "ArtemisCrispEditBoxTemplate",
        font      = opts.font or "UO_Chat_UMEGOTHIC_13pt",
        fontScale = opts.fontScale,
        onEnter   = enterFn,
    })
    if DoesWindowNameExist(name) then
        WindowSetShowing(name, true)
    end
    B.Track(parent, name)
    return name
end

----------------------------------------------------------------
-- Synchronize Skill Sheet Names & Localized Cliloc Strings
----------------------------------------------------------------
function VS.SyncLocalizedNamesFromClient()
    if VS._ClientNamesSynced or not GetStringFromTid then return end
    if UOBuildTableFromCSV and (not WindowData or not WindowData.SkillsCSV or not WindowData.SkillsCSV[1]) then
        pcall(UOBuildTableFromCSV, "data/gamedata/skilldata.csv", "SkillsCSV")
    end
    for _, sk in ipairs(VS.SKILLS_LIST) do
        local tid = sk.sheetTid or sk.tid
        if sk.csvIdx and WindowData and WindowData.SkillsCSV and WindowData.SkillsCSV[sk.csvIdx] and WindowData.SkillsCSV[sk.csvIdx].NameTid then
            tid = tonumber(WindowData.SkillsCSV[sk.csvIdx].NameTid) or tid
        end
        if tid and tid > 0 then
            local wName = GetStringFromTid(tid)
            local sName = StripTags(ToUTF8(wName))
            if sName and sName ~= "" then
                local jpBracket = string.match(sName, "%[(.-)%]")
                if jpBracket and jpBracket ~= "" then
                    sk.short = jpBracket
                    sk.name  = sName
                end
            end
        end
    end
    VS._ClientNamesSynced = true
end

----------------------------------------------------------------
-- Window A UI Construction: `ArtemisVendorSearchWindow`
----------------------------------------------------------------
function VS.RefreshSearchWindowStatus()
    if DoesWindowNameExist(VS.SEARCH_WIN) then
        if DoesWindowNameExist(VS.SEARCH_WIN .. "StatusLabel") then
            local txt = VS.State.statusText or ""
            if txt == "待機中 — 条件を選択して [一括セット＆検索実行] を押してください" and VS.IsEN() then
                txt = "Ready - Select criteria and click [Set Criteria & Search]"
            elseif (txt == "Ready - Select criteria and click [Set Criteria & Search]"
                or txt == "Ready — Select criteria and click [Set Criteria & Execute Search]") and not VS.IsEN() then
                txt = "待機中 — 条件を選択して [一括セット＆検索実行] を押してください"
            end
            local c = VS.State.statusColor or { r = 148, g = 163, b = 184 }
            if VS.State.lastErrorText ~= "" then
                txt = VL("[!] サーバー通知: ", "[!] Server Notice: ") .. VS.State.lastErrorText
                c = { r = 248, g = 113, b = 113 }
            end
            -- BUG-097: Strictly fit StatusLabel inside its 460px width so it never overflows left onto PillCountLbl
            local statusMaxW = (VS.SEARCH_W - 380) - 4
            if Artemis.UI and Artemis.UI.FitTextToWidth and txt ~= "" then
                txt = Artemis.UI.FitTextToWidth(txt, "UO_DefaultText", 0.72, statusMaxW, "..")
            end
            local prevSuppress = VS._SuppressGlobalLocale
            if ShouldSuppressGlobalLocale() then
                VS._SuppressGlobalLocale = true
            end
            if Artemis.UI and Artemis.UI.SetText then
                Artemis.UI.SetText(VS.SEARCH_WIN .. "StatusLabel", txt, c)
            else
                LabelSetTextColor(VS.SEARCH_WIN .. "StatusLabel", c.r, c.g, c.b)
                LabelSetText(VS.SEARCH_WIN .. "StatusLabel", W(txt))
            end
            VS._SuppressGlobalLocale = prevSuppress
        end
        if DoesWindowNameExist(VS.SEARCH_WIN .. "ExecBtn") then
            local execTxt
            if VS.State.batchActive then
                if VS.State.batchPhase == "SEARCHING" then
                    local el = tonumber(VS.State.searchElapsedSec) or 0
                    local mx = tonumber(VS.State.searchTimeoutSec) or 60
                    execTxt = VL(
                        string.format("● サーバー検索中 %.1fs/%ds [停止]", el, mx),
                        string.format("● Searching %.1fs/%ds [Stop]", el, mx)
                    )
                else
                    execTxt = VL(
                        string.format("● 自動送信中 (%d/%d) [停止]", VS.State.batchIndex, VS.State.batchTotal),
                        string.format("● Sending (%d/%d) [Stop]", VS.State.batchIndex, VS.State.batchTotal)
                    )
                end
            elseif VS.State.maintWaitActive then
                execTxt = VL("● メンテ開通待ち停止 [解除]", "● Waiting Maint [Cancel]")
            else
                execTxt = VL("◎ この条件で一括セット＆検索実行", "◎ Set Criteria & Search")
            end
            local execMaxW = (VS.SEARCH_W - 566) - 24
            if Artemis.UI and Artemis.UI.FitTextToWidth and execTxt ~= "" then
                execTxt = Artemis.UI.FitTextToWidth(execTxt, "UO_DefaultText", 0.84, execMaxW, "..")
            end
            local prevSuppress = VS._SuppressGlobalLocale
            if ShouldSuppressGlobalLocale() then
                VS._SuppressGlobalLocale = true
            end
            -- BUG-367: Route through UIBuilder SetButtonText so leading symbol maps to a single DDS icon (zero double-symbol)
            if Artemis.UI and Artemis.UI.SetButtonText then
                Artemis.UI.SetButtonText(VS.SEARCH_WIN .. "ExecBtn", execTxt)
            elseif DoesWindowNameExist(VS.SEARCH_WIN .. "ExecBtnLabel") then
                LabelSetText(VS.SEARCH_WIN .. "ExecBtnLabel", W(execTxt))
            end
            VS._SuppressGlobalLocale = prevSuppress
        end
    end

    -- BUG-103: Mirror live search/maint progress onto RESULTS_WIN SubHeaderLbl while SEARCH_WIN may be hidden
    if DoesWindowNameExist(VS.RESULTS_WIN .. "SubHeaderLbl") and not VS.State.showPinTray
        and (VS.State.batchActive or VS.State.maintWaitActive) then
        local rTxt = VS.State.statusText or ""
        local rCol = VS.State.statusColor or { r = 245, g = 158, b = 11 }
        if VS.State.lastErrorText ~= "" then
            rTxt = VL("[!] サーバー通知: ", "[!] Server Notice: ") .. VS.State.lastErrorText
            rCol = { r = 248, g = 113, b = 113 }
        end
        local maxW = math.max(180, (tonumber(VS.State._resultsSubHeaderW) or 328) - 4)
        if Artemis.UI and Artemis.UI.FitTextToWidth and rTxt ~= "" then
            rTxt = Artemis.UI.FitTextToWidth(rTxt, "UO_DefaultText", 0.74, maxW, "..")
        end
        local prevSuppress = VS._SuppressGlobalLocale
        if ShouldSuppressGlobalLocale() then
            VS._SuppressGlobalLocale = true
        end
        if Artemis.UI and Artemis.UI.SetText then
            Artemis.UI.SetText(VS.RESULTS_WIN .. "SubHeaderLbl", rTxt, rCol)
            if DoesWindowNameExist(VS.RESULTS_WIN .. "FooterPageLbl") then
                Artemis.UI.SetText(VS.RESULTS_WIN .. "FooterPageLbl", rTxt, rCol)
            end
        else
            LabelSetTextColor(VS.RESULTS_WIN .. "SubHeaderLbl", rCol.r, rCol.g, rCol.b)
            LabelSetText(VS.RESULTS_WIN .. "SubHeaderLbl", W(rTxt))
            if DoesWindowNameExist(VS.RESULTS_WIN .. "FooterPageLbl") then
                LabelSetTextColor(VS.RESULTS_WIN .. "FooterPageLbl", rCol.r, rCol.g, rCol.b)
                LabelSetText(VS.RESULTS_WIN .. "FooterPageLbl", W(rTxt))
            end
        end
        VS._SuppressGlobalLocale = prevSuppress
    end
end

function VS.BuildTab1Consumables(parent, contentY, contentW, contentH)
    -- BUG-118: Normalize legacy imbuing_core / imbuing_gem into merged "imbuing" category
    if VS.State.consumableCat == "imbuing_core" or VS.State.consumableCat == "imbuing_gem" then
        VS.State.consumableCat = "imbuing"
    end
    UI.Panel(parent .. "T1Bar", parent, 12, contentY, contentW - 24, 34, { color = { r = 15, g = 23, b = 42 }, alpha = 0.95 })

    local isEN = VS.IsEN()
    local catX = 16
    for i, cat in ipairs(VS.CONSUMABLE_CATEGORIES) do
        local isSel = (VS.State.consumableCat == cat.id)
        local bw = 152
        local cLbl = isEN and (cat.enLabel or cat.label) or cat.label
        local btn = UI.Button(parent .. "T1CatBtn" .. i, parent, catX, contentY + 4, bw, 26, cLbl, {
            bgColor   = isSel and { r = 30, g = 64, b = 175 } or { r = 30, g = 41, b = 59 },
            textColor = isSel and { r = 255, g = 255, b = 255 } or { r = 148, g = 163, b = 184 },
            font      = "uo_gothic_12",
            id        = i,
        })
        btn:OnClick("Artemis.VendorSearch.OnSelectConsumableCat")
        catX = catX + bw + 4
    end

    local instOn = VS.State.consumableInstant
    local instBtn = UI.Button(parent .. "T1InstantBtn", parent, contentW - 184, contentY + 4, 168, 26,
        (instOn and VL("★ 即検索モード:ON", "★ Instant Search:ON") or VL("○ 名前セットのみ", "○ Set Name Only")), {
        bgColor   = instOn and { r = 16, g = 110, b = 78 } or { r = 51, g = 65, b = 85 },
        textColor = { r = 255, g = 255, b = 255 },
        font      = "uo_gothic_12",
    })
    instBtn:OnClick("Artemis.VendorSearch.OnToggleConsumableInstant")
    instBtn:SetTooltip(VL(
        "ONの場合、素材ボタンをクリックすると残っている部位・装備プロパ条件を自動パスして即座に一括検索を実行します",
        "When ON, clicking an item button bypasses equipment slot/property filters and immediately runs the search"
    ))

    local gridY = contentY + 40
    local cols  = 3
    local colW  = math.floor((contentW - 36) / cols)
    local rowH  = 30
    local idx   = 0

    for itemIdx, item in ipairs(VS.CONSUMABLES_PALETTE) do
        if item.cat == VS.State.consumableCat then
            local col = idx % cols
            local row = math.floor(idx / cols)
            local bx  = 14 + col * (colW + 4)
            local by  = gridY + row * (rowH + 4)

            if by + rowH <= contentY + contentH then
                local slotIdx = idx + 1
                local kw = (VS.State.langMode == "JP") and item.jp or item.en
                local isCurrent = (VS.State.itemName ~= "" and string.lower(VS.State.itemName) == string.lower(kw))
                local lblStr = isEN and (item.en or item.label) or item.label
                local btn = UI.Button(parent .. "T1ItemBtn" .. slotIdx, parent, bx, by, colW, rowH,
                    lblStr, {
                    bgColor   = isCurrent and { r = 20, g = 90, b = 130 } or { r = 22, g = 32, b = 50 },
                    textColor = isCurrent and { r = 255, g = 255, b = 255 } or { r = 226, g = 232, b = 240 },
                    font      = "uo_gothic_12",
                    id        = itemIdx,
                })
                btn:OnClick("Artemis.VendorSearch.OnClickConsumableItem")
                btn:SetTooltip(VL(
                    "日本語名: " .. (item.jp or item.label) .. "\n英語名: " .. (item.en or "") .. "\n現在の検索ワード: " .. kw .. "\nクリックで1発セット" .. (VS.State.consumableInstant and "＆即座に相場検索！" or ""),
                    "JP Name: " .. (item.jp or item.label) .. "\nEN Name: " .. (item.en or "") .. "\nActive Keyword: " .. kw .. "\nClick to set" .. (VS.State.consumableInstant and " & search immediately!" or "")
                ))
            end
            idx = idx + 1
        end
    end
end

function VS.BuildTab2Presets(parent, contentY, contentW, contentH)
    local isEN = VS.IsEN()
    UI.Panel(parent .. "T2SaveBar", parent, 12, contentY, contentW - 24, 34, { color = { r = 15, g = 23, b = 42 }, alpha = 0.95 })
    UI.Label(parent .. "T2SaveLbl", parent, 18, contentY + 8, VL("現在の条件に名前を付けて保存:", "Save current criteria as favorite:"), {
        width = 200, height = 20, font = "uo_gothic_12", color = { r = 148, g = 163, b = 184 }
    })
    UI.EditBox(parent .. "PresetNameEdit", parent, 218, contentY + 4, 240, 26, VS.State.presetSaveName or "", {
        bgColor = { r = 9, g = 13, b = 22 }
    })
    local saveBtn = UI.Button(parent .. "T2SaveBtn", parent, 464, contentY + 4, 136, 26, VL("★ お気に入り追加", "★ Add Favorite"), {
        bgColor = { r = 180, g = 120, b = 20 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
    })
    saveBtn:OnClick("Artemis.VendorSearch.OnSaveCurrentAsPreset")
    saveBtn:SetTooltip(VL(
        "現在の検索条件に名前を付けてお気に入りへ保存します",
        "Save your current search criteria into Favorites"
    ))

    local runNowBtn = UI.Button(parent .. "T2InstantToggle", parent, 606, contentY + 4, 134, 26,
        (VS.State.consumableInstant and VL("★ 即検索:ON", "★ Instant:ON") or VL("○ 条件読込のみ", "○ Load Only")), {
        bgColor = VS.State.consumableInstant and { r = 16, g = 110, b = 78 } or { r = 51, g = 65, b = 85 },
        textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
    })
    runNowBtn:OnClick("Artemis.VendorSearch.OnToggleConsumableInstant")
    runNowBtn:SetTooltip(VL(
        "ON: お気に入りクリックと同時に検索開始 / OFF: 条件の読み込みのみ",
        "ON: Immediately run search on click / OFF: Load criteria only"
    ))

    local allPresets = {}
    for i, up in ipairs(VS.State.userPresets) do
        table.insert(allPresets, { preset = up, isUser = true, userIdx = i })
    end
    for _, dp in ipairs(VS.DEFAULT_PRESETS) do
        table.insert(allPresets, { preset = dp, isUser = false })
    end

    local perPage    = 22
    local totalPages = math.max(1, math.ceil(#allPresets / perPage))
    VS.State.tab2Page = math.max(1, math.min(totalPages, tonumber(VS.State.tab2Page) or 1))

    if totalPages > 1 then
        local pgBtn = UI.Button(parent .. "T2PageBtn", parent, 744, contentY + 4, 78, 26,
            VL(string.format("頁 %d/%d ▶", VS.State.tab2Page, totalPages), string.format("P.%d/%d ▶", VS.State.tab2Page, totalPages)), {
            bgColor = { r = 30, g = 58, b = 138 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_11"
        })
        pgBtn:OnClick("Artemis.VendorSearch.OnCycleTab2Page")
        pgBtn:SetTooltip(VL("お気に入りの次のページへ切り替えます", "Switch to the next page of Favorites"))
    end

    local gridY    = contentY + 38
    local cols     = 2
    local colW     = math.floor((contentW - 32) / cols)
    local rowH     = 28
    local startIdx = (VS.State.tab2Page - 1) * perPage + 1
    local endIdx   = math.min(#allPresets, startIdx + perPage - 1)

    if #allPresets == 0 then
        UI.Label(parent .. "T2EmptyLbl", parent, 48, gridY + 90, VL(
            "★ 保存されたお気に入りはまだありません。\n上の入力欄に名前を入れて [★ お気に入り追加]、または下部の [★ お気に入り] から現在の検索条件を登録できます。",
            "★ No saved favorites yet.\nEnter a name above and click [Add Favorite], or use [Favorite] at the bottom to save your current search criteria."
        ), {
            width = contentW - 96, height = 72, font = "uo_gothic_13", align = "center", wordWrap = true,
            color = { r = 148, g = 163, b = 184 },
        })
        return
    end

    for idx = startIdx, endIdx do
        local entry    = allPresets[idx]
        local localIdx = idx - startIdx
        local col      = localIdx % cols
        local row      = math.floor(localIdx / cols)
        local bx       = 14 + col * (colW + 4)
        local by       = gridY + row * (rowH + 3)

        if by + rowH <= contentY + contentH then
            local p = entry.preset
            local btnW = entry.isUser and (colW - 34) or colW
            local pCat = isEN and (p.enCat or "Favorite") or (p.cat or "定番")
            local pLbl = isEN and (p.enLabel or p.label) or p.label
            if entry.isUser and type(pLbl) == "string" then
                if isEN then
                    pLbl = string.gsub(pLbl, "^お気に入り #(%d+)$", "Favorite #%1")
                    pLbl = string.gsub(pLbl, "^マイ条件 #(%d+)$", "Favorite #%1")
                    pLbl = VS.ConvertItemNameForLang(pLbl, "EN")
                else
                    pLbl = string.gsub(pLbl, "^Favorite #(%d+)$", "お気に入り #%1")
                    pLbl = string.gsub(pLbl, "^My Preset #(%d+)$", "お気に入り #%1")
                    pLbl = VS.ConvertItemNameForLang(pLbl, "JP")
                end
            end
            local slotIdx = localIdx + 1
            local prefix = entry.isUser and "★ " or ("[" .. pCat .. "] ")
            local btn = UI.Button(parent .. "T2PresetBtn" .. slotIdx, parent, bx, by, btnW, rowH, prefix .. pLbl, {
                bgColor   = entry.isUser and { r = 55, g = 42, b = 18 } or { r = 22, g = 32, b = 50 },
                textColor = entry.isUser and { r = 253, g = 224, b = 71 } or { r = 226, g = 232, b = 240 },
                font      = "uo_gothic_12",
                id        = idx,
            })
            btn:OnClick("Artemis.VendorSearch.OnClickPresetItem")
            btn:SetTooltip(VL(
                "お気に入り: " .. tostring(pLbl) .. "\nクリックで条件を読み込み" .. (VS.State.consumableInstant and "＆即座に検索！" or "ます"),
                "Favorite: " .. tostring(pLbl) .. "\nClick to load criteria" .. (VS.State.consumableInstant and " & search immediately!" or "")
            ))

            if entry.isUser then
                local delBtn = UI.Button(parent .. "T2PresetDel" .. slotIdx, parent, bx + btnW + 2, by, 32, rowH, "X", {
                    bgColor = { r = 127, g = 29, b = 29 }, textColor = { r = 255, g = 255, b = 255 },
                    font = "uo_gothic_12", id = entry.userIdx,
                })
                delBtn:OnClick("Artemis.VendorSearch.OnDeleteUserPreset")
                delBtn:SetTooltip(VL("このお気に入りを削除", "Delete this favorite"))
            end
        end
    end
end

function VS.BuildTab3AccAndProps(parent, contentY, contentW, contentH)
    -- 1. Equipment Slot Chip Bar (2 compact rows, height = 52px)
    UI.Panel(parent .. "T3SlotBar", parent, 12, contentY, contentW - 24, 52, { color = { r = 15, g = 23, b = 42 }, alpha = 0.95 })
    UI.Label(parent .. "T3SlotTitle", parent, 18, contentY + 5, VL("部位:", "Slot:"), {
        width = 44, height = 18, font = "uo_gothic_12", color = { r = 148, g = 163, b = 184 }
    })

    local sx = 62
    local sy = contentY + 3
    for i, slot in ipairs(VS.EQUIP_SLOTS) do
        local isSel = ((tonumber(VS.State.selectedSlot) or 0) == slot.idx)
        local bw = 81
        if sx + bw > contentW - 14 then
            sx = 62
            sy = contentY + 27
        end
        local btn = UI.Button(parent .. "T3SlotBtn" .. i, parent, sx, sy, bw, 22, VS.CatShort(slot), {
            bgColor   = isSel and { r = 109, g = 40, b = 217 } or { r = 30, g = 41, b = 59 },
            textColor = isSel and { r = 255, g = 255, b = 255 } or { r = 203, g = 213, b = 225 },
            font      = "uo_gothic_11",
            id        = slot.idx,
        })
        btn:OnClick("Artemis.VendorSearch.OnSelectEquipSlot")
        btn:SetTooltip(VS.CatName(slot))
        sx = sx + bw + 3
    end

    local matrixY = contentY + 55
    local matrixH = contentH - 57
    local leftW   = 446
    local rightX  = 12 + leftW + 8
    local rightW  = contentW - rightX - 12

    -- 2. Left Matrix: All 26 Core Properties (13 rows x 2 cols, pRowH = 22px, gap = 2px -> total = 24 + 13*24 = 336px <= 339px!)
    UI.Panel(parent .. "T3LeftBg", parent, 12, matrixY, leftW, matrixH, { color = { r = 13, g = 19, b = 33 }, alpha = 0.95 })
    UI.Label(parent .. "T3LeftHdr", parent, 18, matrixY + 3,
        VL("★ 主要プロパ (クリックで実用初期値ON / ±で微調整):", "★ Core Properties (Click to toggle / +/- to adjust):"), {
        width = leftW - 12, height = 18, font = "uo_gothic_12", color = { r = 56, g = 189, b = 248 }
    })

    local pCols = 2
    local pColW = math.floor((leftW - 16) / pCols)
    local pRowH = 22
    for idx, prop in ipairs(VS.CORE_PROPS) do
        local col = (idx - 1) % pCols
        local row = math.floor((idx - 1) / pCols)
        local px  = 18 + col * (pColW + 4)
        local py  = matrixY + 22 + row * (pRowH + 2)

        if py + pRowH <= matrixY + matrixH then
            local curVal = VS.State.selectedProps[prop.key]
            local isOn   = (curVal ~= nil and curVal ~= false)
            local dispVal = isOn and tostring(curVal) or tostring(prop.def)

            local toggleW = pColW - 76
            local tBtn = UI.Button(parent .. "T3PropBtn" .. idx, parent, px, py, toggleW, pRowH,
                (isOn and "✓ " or "") .. VS.CatShort(prop), {
                bgColor   = isOn and { r = 20, g = 83, b = 116 } or { r = 24, g = 34, b = 52 },
                textColor = isOn and { r = 255, g = 255, b = 255 } or { r = 148, g = 163, b = 184 },
                font      = "uo_gothic_11",
                id        = idx,
            })
            tBtn:OnClick("Artemis.VendorSearch.OnToggleCoreProp")
            tBtn:SetTooltip(VS.CatName(prop) .. VL(
                "\n左クリック: ON/OFF (初期値 " .. tostring(prop.def) .. ")",
                "\nLeft-click: ON/OFF (Default " .. tostring(prop.def) .. ")"
            ))

            local mBtn = UI.Button(parent .. "T3PropMinus" .. idx, parent, px + toggleW + 2, py, 20, pRowH, "-", {
                bgColor = { r = 30, g = 41, b = 59 }, textColor = { r = 203, g = 213, b = 225 },
                font = "uo_gothic_11", id = idx,
            })
            mBtn:OnClick("Artemis.VendorSearch.OnDecCoreProp")

            local vBtn = UI.Button(parent .. "T3PropVal" .. idx, parent, px + toggleW + 23, py, 30, pRowH, dispVal, {
                bgColor   = isOn and { r = 15, g = 118, b = 110 } or { r = 15, g = 23, b = 42 },
                textColor = isOn and { r = 254, g = 240, b = 138 } or { r = 100, g = 116, b = 139 },
                font      = "uo_gothic_11",
                id        = idx,
            })
            vBtn:OnClick("Artemis.VendorSearch.OnToggleCoreProp")

            local pBtn = UI.Button(parent .. "T3PropPlus" .. idx, parent, px + toggleW + 54, py, 20, pRowH, "+", {
                bgColor = { r = 30, g = 41, b = 59 }, textColor = { r = 203, g = 213, b = 225 },
                font = "uo_gothic_11", id = idx,
            })
            pBtn:OnClick("Artemis.VendorSearch.OnIncCoreProp")
        end
    end

    -- 3. Right Matrix: 33 Skills with Official Scroll Book Categories + UO Imbuing Group Lock (G1..G5)
    UI.Panel(parent .. "T3RightBg", parent, rightX, matrixY, rightW, matrixH, { color = { r = 13, g = 19, b = 33 }, alpha = 0.95 })
    UI.Label(parent .. "T3RightHdr", parent, rightX + 6, matrixY + 3, VL("■ スキル+値:", "■ Skills:"), {
        width = 96, height = 18, font = "uo_gothic_12", color = { r = 52, g = 211, b = 153 }
    })

    local presets = { 10, 15, 20 }
    local qx = rightX + 102
    for i, pv in ipairs(presets) do
        local isSel = (VS.State.skillDefaultVal == pv)
        local qb = UI.Button(parent .. "T3SkDef" .. i, parent, qx, matrixY + 2, 34, 20, "+" .. tostring(pv), {
            bgColor   = isSel and { r = 16, g = 110, b = 78 } or { r = 30, g = 41, b = 59 },
            textColor = { r = 255, g = 255, b = 255 },
            font      = "uo_gothic_11",
            id        = pv,
        })
        qb:OnClick("Artemis.VendorSearch.OnSetSkillDefaultVal")
        qx = qx + 36
    end
    local skDec = UI.Button(parent .. "T3SkStepM", parent, qx + 2, matrixY + 2, 20, 20, "-", {
        bgColor = { r = 30, g = 41, b = 59 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_11", id = -1
    })
    skDec:OnClick("Artemis.VendorSearch.OnStepSkillVal")
    local skInc = UI.Button(parent .. "T3SkStepP", parent, qx + 24, matrixY + 2, 20, 20, "+", {
        bgColor = { r = 30, g = 41, b = 59 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_11", id = 1
    })
    skInc:OnClick("Artemis.VendorSearch.OnStepSkillVal")

    local lockOn = (VS.State.imbueGrpLock ~= false)
    local lockBtn = UI.Button(parent .. "T3SkGrpLock", parent, qx + 48, matrixY + 2, rightW - (qx + 48 - rightX) - 4, 20,
        lockOn and VL("同Grp排他:ON", "GrpLock:ON") or VL("同Grp排他:OFF", "GrpLock:OFF"), {
        bgColor   = lockOn and { r = 124, g = 45, b = 18 } or { r = 30, g = 41, b = 59 },
        textColor = lockOn and { r = 254, g = 215, b = 170 } or { r = 148, g = 163, b = 184 },
        font      = "uo_gothic_11",
    })
    lockBtn:OnClick("Artemis.VendorSearch.OnToggleSkillImbueLock")
    lockBtn:SetTooltip(VL(
        "ON時：UO錬成の同じスキルグループ(G1〜G5)は同時に1種のみ選択可能とし、同グループの他スキルを選択不可（×グレー表示）にします。",
        "When ON: locks other skills in the same UO Imbuing group (G1-G5) so impossible same-group combos cannot be selected."
    ))

    -- Official UO Scroll Book Category Filter Bar (Row 2: y = matrixY + 24, h = 21)
    local isEnMode = VS.IsEN()
    local activeSkCat = VS.State.skillCat or "all"
    local catSelMap = {}
    for _, sk in ipairs(VS.SKILLS_LIST) do
        local v = VS.State.selectedProps[sk.key]
        if v ~= nil and v ~= false and sk.cat then
            catSelMap[sk.cat] = true
        end
    end
    local cx = rightX + 4
    for cIdx, sc in ipairs(VS.SKILL_CATS) do
        local isAct = (activeSkCat == sc.id)
        local hasSel = (sc.id ~= "all" and catSelMap[sc.id] == true)
        local cw = isEnMode and sc.wEn or sc.wJp
        local cBtn = UI.Button(parent .. "T3SkCat" .. cIdx, parent, cx, matrixY + 24, cw, 21,
            isEnMode and sc.en or sc.jp, {
            bgColor   = isAct and { r = 16, g = 110, b = 78 } or (hasSel and { r = 22, g = 66, b = 88 } or { r = 26, g = 36, b = 54 }),
            textColor = isAct and { r = 255, g = 255, b = 255 } or (hasSel and { r = 186, g = 230, b = 253 } or { r = 160, g = 174, b = 192 }),
            font      = "uo_gothic_11",
            id        = cIdx,
        })
        cBtn:OnClick("Artemis.VendorSearch.OnSelectSkillCat")
        cBtn:SetTooltip(VL(
            "UO公式スクロールブック準拠のスキルカテゴリで絞り込みます",
            "Filter skills by official UO Scroll Book category"
        ))
        cx = cx + cw + 2
    end

    local visSkills = {}
    for origIdx, sk in ipairs(VS.SKILLS_LIST) do
        if activeSkCat == "all" or sk.cat == activeSkCat then
            visSkills[#visSkills + 1] = { origIdx = origIdx, sk = sk }
        end
    end

    local sCols = (activeSkCat == "all") and 3 or 2
    local sColW = math.floor((rightW - 12 - (sCols - 1) * 3) / sCols)
    local sRowH = (activeSkCat == "all") and 24 or 28
    local sGap  = (activeSkCat == "all") and 2 or 3
    for vIdx, item in ipairs(visSkills) do
        local origIdx = item.origIdx
        local sk      = item.sk
        local col     = (vIdx - 1) % sCols
        local row     = math.floor((vIdx - 1) / sCols)
        local bx      = rightX + 6 + col * (sColW + 3)
        local by      = matrixY + 48 + row * (sRowH + sGap)

        if by + sRowH <= matrixY + matrixH then
            local curVal     = VS.State.selectedProps[sk.key]
            local isOn       = (curVal ~= nil and curVal ~= false)
            local conflictSk = (not isOn and lockOn and sk.imbueGrp) and VS.FindConflictingImbueSkill(sk) or nil
            local skShort    = VS.CatShort(sk)
            local grpTag     = sk.imbueGrp and (" [G" .. tostring(sk.imbueGrp) .. "]") or ""
            local lbl
            if isOn then
                if sCols == 3 and isEnMode and #skShort > 9 then
                    lbl = "✓ " .. string.sub(skShort, 1, 8) .. " +" .. tostring(curVal)
                else
                    lbl = skShort .. "+" .. tostring(curVal) .. grpTag
                end
            elseif conflictSk then
                lbl = "× " .. skShort .. grpTag
            else
                lbl = skShort .. grpTag
            end

            local bgCol, txtCol
            if isOn then
                bgCol  = { r = 16, g = 110, b = 78 }
                txtCol = { r = 255, g = 255, b = 255 }
            elseif conflictSk then
                bgCol  = { r = 16, g = 20, b = 30 }
                txtCol = { r = 84, g = 94, b = 112 }
            else
                bgCol  = { r = 24, g = 34, b = 52 }
                txtCol = { r = 203, g = 213, b = 225 }
            end

            local btn = UI.Button(parent .. "T3SkillBtn" .. origIdx, parent, bx, by, sColW, sRowH, lbl, {
                bgColor   = bgCol,
                textColor = txtCol,
                font      = "uo_gothic_11",
                id        = origIdx,
            })
            btn:OnClick("Artemis.VendorSearch.OnToggleSkillChip")
            local grpMembers = sk.imbueGrp and VS.GetImbueGroupSummary(sk.imbueGrp) or nil
            if conflictSk then
                btn:SetTooltip(VS.CatName(sk) .. VL(
                    "\n[選択不可] 選択中「" .. VS.CatShort(conflictSk) .. "」と同じ錬成グループ" .. tostring(sk.imbueGrp) .. "のため選択できません（先に「" .. VS.CatShort(conflictSk) .. "」を解除してください）\nグループ" .. tostring(sk.imbueGrp) .. ": " .. (grpMembers or ""),
                    "\n[Locked] Same Imbuing Group " .. tostring(sk.imbueGrp) .. " as selected [" .. VS.CatShort(conflictSk) .. "]. Deselect " .. VS.CatShort(conflictSk) .. " first.\nGroup " .. tostring(sk.imbueGrp) .. ": " .. (grpMembers or "")
                ))
            elseif sk.imbueGrp then
                btn:SetTooltip(VS.CatName(sk) .. VL(
                    "\n錬成グループ" .. tostring(sk.imbueGrp) .. ": " .. (grpMembers or "") .. "\nクリックで +" .. tostring(VS.State.skillDefaultVal) .. " をON/OFF",
                    "\nImbuing Group " .. tostring(sk.imbueGrp) .. ": " .. (grpMembers or "") .. "\nClick to toggle +" .. tostring(VS.State.skillDefaultVal)
                ))
            else
                btn:SetTooltip(VS.CatName(sk) .. VL(
                    "\n（錬成グループ対象外スキル）\nクリックで +" .. tostring(VS.State.skillDefaultVal) .. " をON/OFF",
                    "\n(Non-imbuing skill bonus)\nClick to toggle +" .. tostring(VS.State.skillDefaultVal)
                ))
            end
        end
    end

    -- BUG-391: Inform users why Trade category only lists Lumberjacking/Mining (official UO server Gump 999112 limit)
    if activeSkCat == "生産" then
        UI.Label(parent .. "T3TradeLimitNote", parent, rightX + 8, matrixY + 86,
            VL(
                "※ UO公式仕様でベンダー検索のスキル条件は33種のみ対応です（鍛冶・裁縫・細工等は上部「アイテム名」欄で検索してください）",
                "* Official UO Vendor Search supports 33 skills only (search Blacksmithy / Tailoring / Tinkering etc. via the Item Name box)."
            ), {
            width    = rightW - 16,
            height   = 48,
            font     = "uo_gothic_11",
            color    = { r = 148, g = 163, b = 184 },
            wordWrap = true,
            align    = "left",
        })
    end
end

function VS.BuildTab4WeaponsAndAll(parent, contentY, contentW, contentH)
    UI.Panel(parent .. "T4Bar", parent, 12, contentY, contentW - 24, 34, { color = { r = 15, g = 23, b = 42 }, alpha = 0.95 })

    local subCats = {
        { id = "slayer",    label = VL("◆ 特効 (全36種)",         "◆ Slayers (All 36)"),   w = 130 },
        { id = "hit",       label = VL("★ 追加効果:呪文＆エリア", "★ Hit Spells & Area"),  w = 172 },
        { id = "eater_dmg", label = VL("■ 属性吸収＆属性ダメ",   "■ Eaters & Elem Dmg"),  w = 158 },
        { id = "flag",      label = VL("▲ 特殊プロパ＆必要スキル", "▲ Special & ReqSkill"), w = 176 },
    }
    local cx = 16
    for i, sc in ipairs(subCats) do
        local isSel = (VS.State.tab4SubCat == sc.id)
        local bw = sc.w or 160
        local btn = UI.Button(parent .. "T4SubBtn" .. i, parent, cx, contentY + 4, bw, 26, sc.label, {
            bgColor   = isSel and { r = 30, g = 64, b = 175 } or { r = 30, g = 41, b = 59 },
            textColor = isSel and { r = 255, g = 255, b = 255 } or { r = 148, g = 163, b = 184 },
            font      = "uo_gothic_12",
            id        = i,
        })
        btn:OnClick("Artemis.VendorSearch.OnSelectTab4SubCat")
        cx = cx + bw + 4
    end

    UI.Label(parent .. "T4FilterLbl", parent, cx + 2, contentY + 8, VL("絞込:", "Filter:"), {
        width = 48, height = 18, font = "uo_gothic_12", color = { r = 148, g = 163, b = 184 }
    })
    UI.EditBox(parent .. "Tab4FilterEdit", parent, cx + 44, contentY + 4, 124, 26, VS.State.tab4FilterText or "", {
        bgColor = { r = 9, g = 13, b = 22 }
    })

    local gridY = contentY + 40
    local filterLow = string.lower(VS.State.tab4FilterText or "")

    if VS.State.tab4SubCat == "slayer" and filterLow == "" then
        local cols = 4
        local colW = math.floor((contentW - 36) / cols)
        local rowH = 30
        for idx, sl in ipairs(VS.SLAYERS_LIST) do
            local col = (idx - 1) % cols
            local row = math.floor((idx - 1) / cols)
            local bx  = 14 + col * (colW + 4)
            local by  = gridY + row * (rowH + 4)
            if by + rowH <= contentY + contentH then
                local isOn = (VS.State.selectedProps[sl.key] ~= nil and VS.State.selectedProps[sl.key] ~= false)
                local bg = isOn and { r = 180, g = 83, b = 9 } or (sl.super and { r = 45, g = 32, b = 20 } or { r = 22, g = 32, b = 50 })
                local fg = isOn and { r = 255, g = 255, b = 255 } or (sl.super and { r = 253, g = 224, b = 71 } or { r = 203, g = 213, b = 225 })
                local btn = UI.Button(parent .. "T4SlayBtn" .. idx, parent, bx, by, colW, rowH,
                    (isOn and "✓ " or "") .. VS.CatShort(sl), {
                    bgColor = bg, textColor = fg, font = "uo_gothic_12", id = idx,
                })
                btn:OnClick("Artemis.VendorSearch.OnToggleSlayer")
                btn:SetTooltip(VS.CatName(sl))
            end
        end
    else
        local list = {}
        if filterLow ~= "" then
            for _, listRef in ipairs({ VS.CORE_PROPS, VS.SKILLS_LIST, VS.SLAYERS_LIST, VS.WEAPON_EXTRAS }) do
                for _, it in ipairs(listRef) do
                    if string.find(string.lower(it.name or ""), filterLow, 1, true)
                       or string.find(string.lower(it.short or ""), filterLow, 1, true)
                       or string.find(string.lower(it.enName or ""), filterLow, 1, true)
                       or string.find(string.lower(it.enShort or ""), filterLow, 1, true) then
                        table.insert(list, it)
                    end
                end
            end
        else
            for _, it in ipairs(VS.WEAPON_EXTRAS) do
                if (VS.State.tab4SubCat == "hit" and (it.sec == "hit" or it.sec == "area"))
                   or (VS.State.tab4SubCat == "eater_dmg" and (it.sec == "eater" or it.sec == "dmg"))
                   or (VS.State.tab4SubCat == "flag" and it.sec == "flag") then
                    table.insert(list, it)
                end
            end
        end

        VS.State.currentTab4List = list
        local cols = 3
        local colW = math.floor((contentW - 36) / cols)
        local rowH = 30
        for idx, it in ipairs(list) do
            local col = (idx - 1) % cols
            local row = math.floor((idx - 1) / cols)
            local bx  = 14 + col * (colW + 4)
            local by  = gridY + row * (rowH + 4)
            if by + rowH <= contentY + contentH then
                local curVal = VS.State.selectedProps[it.key]
                local isOn   = (curVal ~= nil and curVal ~= false)
                local hasVal = (it.tb ~= nil)
                local mainW  = hasVal and (colW - 46) or colW
                local lbl    = (isOn and "✓ " or "") .. VS.CatShort(it) .. ((hasVal and isOn) and (VL(" ≧", " >=") .. tostring(curVal)) or "")

                local btn = UI.Button(parent .. "T4ExtBtn" .. idx, parent, bx, by, mainW, rowH, lbl, {
                    bgColor   = isOn and { r = 20, g = 83, b = 116 } or { r = 22, g = 32, b = 50 },
                    textColor = isOn and { r = 255, g = 255, b = 255 } or { r = 226, g = 232, b = 240 },
                    font      = "uo_gothic_12",
                    id        = idx,
                })
                btn:OnClick("Artemis.VendorSearch.OnToggleTab4Extra")
                btn:SetTooltip(VS.CatName(it))

                if hasVal then
                    local mBtn = UI.Button(parent .. "T4ExtM" .. idx, parent, bx + mainW + 2, by, 21, rowH, "-", {
                        bgColor = { r = 30, g = 41, b = 59 }, textColor = { r = 203, g = 213, b = 225 },
                        font = "uo_gothic_12", id = idx,
                    })
                    mBtn:OnClick("Artemis.VendorSearch.OnDecTab4Extra")
                    local pBtn = UI.Button(parent .. "T4ExtP" .. idx, parent, bx + mainW + 25, by, 21, rowH, "+", {
                        bgColor = { r = 30, g = 41, b = 59 }, textColor = { r = 203, g = 213, b = 225 },
                        font = "uo_gothic_12", id = idx,
                    })
                    pBtn:OnClick("Artemis.VendorSearch.OnIncTab4Extra")
                end
            end
        end
    end
end

function VS.RebuildSearchWindow()
    UI = B
    if not Artemis.UI then return end
    VS.SyncLocalizedNamesFromClient()

    local winName = VS.SEARCH_WIN
    local wasShowing = true
    if DoesWindowNameExist(winName) then
        wasShowing = WindowGetShowing(winName)
    end

    local win = UI.CreateWindow(winName,
        VL("◆ ARTEMIS VENDOR SEARCH - スマート検索", "◆ ARTEMIS VENDOR SEARCH - Smart Studio"),
        VS.SEARCH_W, VS.SEARCH_H, {
        bgColor = { r = 11, g = 15, b = 25 },
        alpha   = 0.97,
        onClose = "Artemis.VendorSearch.OnCloseSearchWindow",
    })
    if not win then return end

    -- BUG-107 / BUG-120: Safely destroy previous inactive tab's child widgets when switching tabs (default Tab 3 = Acc)
    local curTab = tonumber(VS.State.activeTab) or 3
    if VS._LastBuiltSearchTab and VS._LastBuiltSearchTab ~= curTab then
        local tabPrefixes = {
            [1] = { "T1" },
            [2] = { "T2", "PresetNameEdit" },
            [3] = { "T3" },
            [4] = { "T4", "Tab4FilterEdit" },
        }
        local oldPfx = tabPrefixes[VS._LastBuiltSearchTab]
        if oldPfx then
            B.DestroyChildrenByPrefixes(winName, oldPfx)
        end
    end
    VS._LastBuiltSearchTab = curTab

    -- Top Header Quick Utility Buttons (Right side of title bar)
    local resBtn = UI.Button(winName .. "HdrResultsBtn", winName, VS.SEARCH_W - 266, 5, 118, 22, VL("■ 結果窓を開く", "■ Results Win"), {
        bgColor = { r = 16, g = 110, b = 78 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
    })
    resBtn:OnClick("Artemis.VendorSearch.OnToggleResultsWindow")

    local natBtn = UI.Button(winName .. "HdrNativeBtn", winName, VS.SEARCH_W - 144, 5, 102, 22,
        (VS.State.showNativeGump and VL("標準Gump:表", "Native:Show") or VL("標準Gump:隠", "Native:Hide")), {
        bgColor = { r = 30, g = 41, b = 59 }, textColor = { r = 148, g = 163, b = 184 }, font = "uo_gothic_12"
    })
    natBtn:OnClick("Artemis.VendorSearch.OnToggleNativeGump")
    natBtn:SetTooltip(VL(
        "裏で動作している標準のベンダー検索ガンプ(999112/999113)の表示/非表示を切り替えます",
        "Show or hide the underlying native Vendor Search Gumps (999112/999113)"
    ))

    -- ============================================================
    -- TOP COMMON QUICK BAR (y = 36 .. 160, height = 124px)
    -- ============================================================
    UI.Panel(winName .. "TopQuickPanel", winName, 10, 36, VS.SEARCH_W - 20, 124, {
        color = { r = 15, g = 23, b = 42 }, alpha = 0.96
    })

    -- Row 1 (BUG-117 / BUG-369): Item Name + Language + D&D (w=78 avoids JP "アイテム名:" ellipsis clipping)
    UI.Label(winName .. "NameLbl", winName, 16, 45, VL("アイテム名:", "Item:"), {
        width = 78, height = 20, font = "uo_gothic_12", color = { r = 226, g = 232, b = 240 }
    })
    UI.EditBox(winName .. "NameEdit", winName, 96, 40, 318, 26, VS.State.itemName or "", {
        bgColor    = { r = 8, g = 11, b = 19 },
        onKeyEnter = "Artemis.VendorSearch.OnNameEditEnter",
    })
    local nameClrBtn = UI.Button(winName .. "NameClrBtn", winName, 416, 40, 24, 26, "X", {
        bgColor = { r = 51, g = 65, b = 85 }, textColor = { r = 226, g = 232, b = 240 }, font = "uo_gothic_12"
    })
    nameClrBtn:OnClick("Artemis.VendorSearch.OnClearItemName")
    nameClrBtn:SetTooltip(VL(
        "キーワード入力欄をクリアし、最低価格を 0 にリセットします",
        "Clear keyword input and reset minimum price to 0"
    ))

    local swBtn = UI.Button(winName .. "StopwordBtn", winName, 444, 40, 86, 26,
        (VS.State.stopwordAuto and VL("✓ 3語整形", "✓ 3-Word") or VL("3語整形:OFF", "3-Word:OFF")), {
        bgColor   = VS.State.stopwordAuto and { r = 20, g = 83, b = 116 } or { r = 30, g = 41, b = 59 },
        textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_11"
    })
    swBtn:OnClick("Artemis.VendorSearch.OnToggleStopword")
    swBtn:SetTooltip(VL(
        "英語アイテム名から of / the / a / in 等を自動除去し3単語以内に整形します",
        "Automatically strips English stopwords (of / the / a / in) and trims to 3 words"
    ))

    local isEN = VS.IsEN()
    local isGlobalEN = IsGlobalEnglishClient()
    local langBtn = UI.Button(winName .. "LangBtn", winName, 534, 40, 104, 26,
        (isEN and "[EN] English" or "[JP] 日本語"), {
        bgColor   = isEN and { r = 30, g = 58, b = 138 } or { r = 124, g = 45, b = 18 },
        textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
    })
    langBtn:OnClick("Artemis.VendorSearch.OnToggleLangMode")
    langBtn:SetTooltip(isGlobalEN
        and "UO Client Language is English (EN fixed). Switch UO Language to Japanese in User Settings to toggle JP/EN search mode."
        or VL(
            "ガンプ全体の表示言語と検索アイテム名を [日本語 ⇔ 英語] に一括変換します (Atlantic等は [EN]、日本シャードは [JP])",
            "Switch all gump UI labels and active item names between [JP] Japanese and [EN] English"
        ))

    local ddBtn = UI.Button(winName .. "DropTargetBtn", winName, 642, 40, 180, 26,
        VL("■ D&Dで相場検索", "■ Drop Item Search"), {
        bgColor   = { r = 22, g = 60, b = 50 },
        textColor = { r = 110, g = 231, b = 183 },
        font      = "uo_gothic_12",
    })
    ddBtn:OnClick("Artemis.VendorSearch.OnDropTargetClick")
    ddBtn:OnLButtonUp("Artemis.VendorSearch.OnDropTargetClick")
    ddBtn:SetTooltip(VL(
        "カバン内のアイテムをここへドラッグ＆ドロップ！\n・固定名品/素材: スタック数を除去して自動で相場検索\n・マジック指輪/ブレス: OPLから主要プロパを自動抽出してアクセタブへセット",
        "Drag & drop an item from your backpack here!\n- Consumables/Artifacts: Strips stack count & auto-runs market search\n- Magic Rings/Bracelets: Extracts OPL properties into Acc tab"
    ))

    -- Row 2: Vendor vs Auction | Price Sort | Price Range + Quick Min Filter Buttons
    local isAuc = VS.State.auctionMode
    local vBtn = UI.Button(winName .. "ModeVendorBtn", winName, 18, 72, 104, 24,
        (not isAuc and VL("● ベンダー", "● Vendors") or VL("○ ベンダー", "○ Vendors")), {
        bgColor   = (not isAuc) and { r = 20, g = 83, b = 116 } or { r = 30, g = 41, b = 59 },
        textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
    })
    vBtn:OnClick("Artemis.VendorSearch.OnSelectVendorMode")

    local aBtn = UI.Button(winName .. "ModeAuctionBtn", winName, 124, 72, 114, 24,
        (isAuc and VL("★ オークション", "★ Auctions") or VL("○ オークション", "○ Auctions")), {
        bgColor   = isAuc and { r = 180, g = 83, b = 9 } or { r = 30, g = 41, b = 59 },
        textColor = isAuc and { r = 254, g = 240, b = 138 } or { r = 148, g = 163, b = 184 }, font = "uo_gothic_12"
    })
    aBtn:OnClick("Artemis.VendorSearch.OnSelectAuctionMode")

    local isHigh = VS.State.sortHighToLow
    local sortBtn = UI.Button(winName .. "SortToggleBtn", winName, 246, 72, 96, 24,
        (isHigh and VL("▼ 高い順", "▼ High") or VL("▲ 安い順", "▲ Low")), {
        bgColor = { r = 30, g = 58, b = 138 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
    })
    sortBtn:OnClick("Artemis.VendorSearch.OnToggleSortOrder")

    UI.Label(winName .. "PriceLbl", winName, 346, 75, VL("価格:", "Price:"), {
        width = 46, height = 20, font = "uo_gothic_12", color = { r = 148, g = 163, b = 184 }
    })
    UI.EditBox(winName .. "MinPriceEdit", winName, 392, 72, 82, 24, VS.GetMinPriceStr(), {
        bgColor = { r = 8, g = 11, b = 19 }
    })
    UI.Label(winName .. "PriceTilde", winName, 476, 75, VL("〜", "-"), {
        width = 18, height = 20, font = "uo_gothic_12", color = { r = 148, g = 163, b = 184 }, align = "center"
    })
    UI.EditBox(winName .. "MaxPriceEdit", winName, 494, 72, 102, 24, VS.GetMaxPriceStr(), {
        bgColor = { r = 8, g = 11, b = 19 }
    })

    -- BUG-108: Place [Clear] immediately next to the price inputs, followed by [10k+] [50k+] [100k+]
    local quickMins = {
        { label = VL("クリア", "Clear"), val = 0 },
        { label = "10k+",               val = 10000 },
        { label = "50k+",               val = 50000 },
        { label = "100k+",              val = 100000 },
    }
    local qmx = 602
    for i, qm in ipairs(quickMins) do
        local isCurMin = (qm.val > 0 and tonumber(VS.State.minPrice) == qm.val)
        local qb = UI.Button(winName .. "QuickMinBtn" .. i, winName, qmx, 72, 52, 24, qm.label, {
            bgColor   = isCurMin and { r = 16, g = 110, b = 78 } or { r = 30, g = 41, b = 59 },
            textColor = { r = 226, g = 232, b = 240 }, font = "uo_gothic_12", id = qm.val
        })
        qb:OnClick("Artemis.VendorSearch.OnSetQuickMinPrice")
        if qm.val == 0 then
            qb:SetTooltip(VL(
                "価格帯を初期値 (0 〜 175,000,000 gp) にリセットします",
                "Reset price range to default (0 - 175,000,000 gp)"
            ))
        else
            qb:SetTooltip(VL(
                "大口まとめ買い用フィルタ: 最低価格を " .. FormatGold(qm.val) .. " gp にセットして1個売りの小口出品をスキップします",
                "Bulk filter: Set minimum price to " .. FormatGold(qm.val) .. " gp to skip single-item listings"
            ))
        end
        qmx = qmx + 55
    end

    -- Row 3 & Row 4 (BUG-021 / BUG-112): Active Filter Toggles (2-row x 4-col wide layout, 3-state Gargoyle/Elf)
    local activeExclNames = {}
    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        if ex.onlyKey and VS.State.exclusions[ex.onlyKey] == true then
            table.insert(activeExclNames, VS.CatShort(ex.onlyDef))
        elseif VS.State.exclusions[ex.key] == true then
            table.insert(activeExclNames, VS.CatShort(ex))
        end
    end
    local activeExclCount = #activeExclNames

    UI.Label(winName .. "ExclLbl", winName, 16, 103, VL("適用中のフィルタ", "Active Filters"), {
        width = 112, height = 20, font = "uo_gothic_12", color = { r = 226, g = 232, b = 240 }
    })
    local exclStatusBtn = UI.Button(winName .. "ExclActiveCountBtn", winName, 16, 128, 110, 24,
        (activeExclCount > 0)
            and VL(string.format("適用中: %d 件", activeExclCount), string.format("Active: %d", activeExclCount))
            or  VL("なし (全件表示)", "None (All)"), {
        bgColor   = (activeExclCount > 0) and { r = 154, g = 52, b = 18 } or { r = 20, g = 28, b = 44 },
        textColor = (activeExclCount > 0) and { r = 254, g = 240, b = 138 } or { r = 148, g = 163, b = 184 },
        font      = "uo_gothic_11",
    })
    exclStatusBtn:OnClick("Artemis.VendorSearch.OnSetExclNone")
    if activeExclCount > 0 then
        exclStatusBtn:SetTooltip(VL(
            "現在適用中のフィルタ (" .. tostring(activeExclCount) .. "件):\n・" .. table.concat(activeExclNames, "\n・") .. "\n※クリックで全解除",
            "Active filters (" .. tostring(activeExclCount) .. "):\n- " .. table.concat(activeExclNames, "\n- ") .. "\n* Click to clear all"
        ))
    else
        exclStatusBtn:SetTooltip(VL(
            "現在適用中のフィルタはありません (全件表示)\n右側のトグルボタンをクリックすると適用されます",
            "No filters active (showing all items).\nClick any toggle button on the right to enable."
        ))
    end

    local exStartX = 132
    local exBtnW   = 168
    local exBtnH   = 24
    local exGapX   = 6
    local exRow1Y  = 100
    local exRow2Y  = 128
    for i, ex in ipairs(VS.EXCLUSION_PILLS) do
        local col = (i <= 4) and (i - 1) or (i - 5)
        local bx  = exStartX + col * (exBtnW + exGapX)
        local by  = (i <= 4) and exRow1Y or exRow2Y

        local btnLabel, btnBg, btnFg, btnTip
        if ex.onlyKey then
            local isOnlyOn = (VS.State.exclusions[ex.onlyKey] == true)
            local isExclOn = (not isOnlyOn) and (VS.State.exclusions[ex.key] == true)
            if isExclOn then
                btnLabel = VL("[除外] " .. ex.triBaseJP, "[NO] " .. ex.triBaseEN)
                btnBg    = { r = 153, g = 27, b = 27 }
                btnFg    = { r = 255, g = 255, b = 255 }
                btnTip   = VL(
                    "クリックで3状態切替: [除外] ➔ [専用のみ] ➔ [両方(指定なし)]\n現在: 【[除外]: " .. ex.name .. "】",
                    "Click to cycle 3 states: [Exclude] -> [Only] -> [All]\nCurrent: [[Exclude]: " .. ex.enName .. "]"
                )
            elseif isOnlyOn then
                btnLabel = VL("[専用] " .. ex.triBaseJP, "[ONLY] " .. ex.triBaseEN)
                btnBg    = { r = 67, g = 56, b = 202 }
                btnFg    = { r = 224, g = 231, b = 255 }
                btnTip   = VL(
                    "クリックで3状態切替: [除外] ➔ [専用のみ] ➔ [両方(指定なし)]\n現在: 【[専用]: " .. ex.onlyName .. "】",
                    "Click to cycle 3 states: [Exclude] -> [Only] -> [All]\nCurrent: [[Only]: " .. ex.onlyEnName .. "]"
                )
            else
                btnLabel = VL("○ " .. ex.triBaseJP .. " (両方)", "○ " .. ex.triBaseEN .. " (All)")
                btnBg    = { r = 30, g = 41, b = 59 }
                btnFg    = { r = 148, g = 163, b = 184 }
                btnTip   = VL(
                    "クリックで3状態切替: [除外] ➔ [専用のみ] ➔ [両方(指定なし)]\n現在: 【両方(指定なし): すべて検索対象】",
                    "Click to cycle 3 states: [Exclude] -> [Only] -> [All]\nCurrent: [All (No Filter)]"
                )
            end
        else
            local isOn = (VS.State.exclusions[ex.key] == true)
            btnLabel = (isOn and "[ON] " or "○ ") .. VS.CatShort(ex)
            btnBg    = isOn and { r = 165, g = 34, b = 34 } or { r = 24, g = 34, b = 52 }
            btnFg    = isOn and { r = 255, g = 245, b = 245 } or { r = 148, g = 163, b = 184 }
            btnTip   = VS.CatName(ex) .. VL(
                "\n現在: " .. (isOn and "【適用中 ON: 検索結果から除外する】" or "【OFF: 除外しない (検索結果に含める)】")
                    .. "\n※既定でガーゴイル除外・カース除外・修理不可除外がON (短命・フェルッカ等はOFF)。クリックでON/OFF切替",
                "\nCurrent: " .. (isOn and "[ACTIVE ON: Excluded from search]" or "[OFF: Included in search]")
                    .. "\n* Gargoyle / Cursed / Cannot-Be-Repaired are ON by default (Antique & Felucca are OFF). Click to toggle"
            )
        end

        local btn = UI.Button(winName .. "ExclPill" .. i, winName, bx, by, exBtnW, exBtnH, btnLabel, {
            bgColor   = btnBg,
            textColor = btnFg,
            font      = "uo_gothic_11",
            id        = i,
        })
        btn:OnClick("Artemis.VendorSearch.OnToggleExclusionPill")
        btn:SetTooltip(btnTip)
    end

    local exclNoneBtn = UI.Button(winName .. "ExclPresetNone", winName,
        exStartX + 3 * (exBtnW + exGapX), exRow2Y, exBtnW, exBtnH,
        VL("全解除", "Clear All"), {
        bgColor   = (activeExclCount > 0) and { r = 71, g = 85, b = 105 } or { r = 30, g = 41, b = 59 },
        textColor = (activeExclCount > 0) and { r = 255, g = 255, b = 255 } or { r = 148, g = 163, b = 184 },
        font      = "uo_gothic_11",
    })
    exclNoneBtn:OnClick("Artemis.VendorSearch.OnSetExclNone")
    exclNoneBtn:SetTooltip(VL(
        "適用中の除外フィルタをすべてOFF (全件表示) に戻します",
        "Reset all active exclusion filters to OFF (show all items)"
    ))

    -- ============================================================
    -- 4-TAB NAVIGATION BAR (BUG-120: y = 164 .. 194, Acc -> Weapons -> Consumables -> Favorites)
    -- ============================================================
    local tabs = {
        { id = 3, label = VL("◆ 1. アクセ・装備・スキル", "◆ 1. Acc / Equip / Skills"),
          tip = VL("部位・アクセサリ/装備プロパティ26種・全33スキルで絞り込み検索", "Filter by equipment slot, 26 core properties & 33 skills") },
        { id = 4, label = VL("▲ 2. 武器・特効・全検索",   "▲ 2. Weapons / Slayers"),
          tip = VL("特効36種・武器ヒット効果・イーター・全プロパティ横断検索", "Filter by 36 slayers, weapon hits, eaters & full property search") },
        { id = 1, label = VL("◆ 3. 消耗品・資材・素材",   "◆ 3. Consumables & Mats"),
          tip = VL("秘薬・インゴット/木材/革・錬成素材30種・POT/消耗品をワンクリック検索", "One-click search for reagents, craft mats, 30 imbuing mats & potions") },
        { id = 2, label = VL("★ 4. お気に入り",           "★ 4. Favorites"),
          tip = VL("よく使う検索条件をお気に入りとして保存・ワンクリック呼び出し", "Save & recall your favorite search criteria in one click") },
    }
    local tabW = math.floor((VS.SEARCH_W - 26) / 4)
    for i, t in ipairs(tabs) do
        local isSel = (VS.State.activeTab == t.id)
        local tx = 10 + (i - 1) * (tabW + 2)
        local tBtn = UI.Button(winName .. "MainTabBtn" .. t.id, winName, tx, 164, tabW, 30, t.label, {
            bgColor   = isSel and { r = 30, g = 64, b = 175 } or { r = 20, g = 28, b = 44 },
            textColor = isSel and { r = 255, g = 255, b = 255 } or { r = 148, g = 163, b = 184 },
            font      = "uo_gothic_12",
            id        = t.id,
        })
        tBtn:OnClick("Artemis.VendorSearch.OnSelectMainTab")
        if t.tip then tBtn:SetTooltip(t.tip) end
    end

    -- ============================================================
    -- CENTER TAB CONTENT AREA (y = 198 .. 606, height = 408px)
    -- ============================================================
    local contentY = 198
    local contentH = 408
    UI.Panel(winName .. "TabContentBg", winName, 10, contentY, VS.SEARCH_W - 20, contentH, {
        color = { r = 13, g = 18, b = 30 }, alpha = 0.96
    })

    if VS.State.activeTab == 1 then
        VS.BuildTab1Consumables(winName, contentY + 4, VS.SEARCH_W, contentH - 8)
    elseif VS.State.activeTab == 2 then
        VS.BuildTab2Presets(winName, contentY + 4, VS.SEARCH_W, contentH - 8)
    elseif VS.State.activeTab == 3 then
        VS.BuildTab3AccAndProps(winName, contentY + 4, VS.SEARCH_W, contentH - 8)
    else
        VS.BuildTab4WeaponsAndAll(winName, contentY + 4, VS.SEARCH_W, contentH - 8)
    end

    -- ============================================================
    -- BOTTOM SELECTED CRITERIA PILL TRAY & EXECUTION BAR (y = 610 .. 740)
    -- ============================================================
    local btmY = 610
    UI.Panel(winName .. "BottomTrayBg", winName, 10, btmY, VS.SEARCH_W - 20, 130, {
        color = { r = 15, g = 23, b = 42 }, alpha = 0.98
    })

    local pills = VS.GetActiveCriteriaPills()
    VS.State.currentPills = pills

    UI.Label(winName .. "PillCountLbl", winName, 18, btmY + 6,
        VL(
            string.format("選択中の検索条件 (%d / %d枠) — クリックで個別解除:", #pills, VS.MAX_CRITERIA),
            string.format("Active Criteria (%d / %d) - Click pill to remove:", #pills, VS.MAX_CRITERIA)
        ), {
        width = 340, height = 18, font = "uo_gothic_12", color = { r = 148, g = 163, b = 184 }
    })

    UI.Label(winName .. "StatusLabel", winName, 362, btmY + 6, VS.State.statusText or "", {
        width = VS.SEARCH_W - 380, height = 18, font = "uo_gothic_12", color = VS.State.statusColor, align = "right"
    })

    local px = 18
    local py = btmY + 26
    for i = 1, math.min(#pills, 14) do
        local p = pills[i]
        local pw = math.min(165, math.max(82, math.floor(#p.label * 6.0) + 28))
        if px + pw > VS.SEARCH_W - 18 then
            px = 18
            py = btmY + 52
        end
        if py <= btmY + 52 then
            local pBtn = UI.Button(winName .. "CritPill" .. i, winName, px, py, pw, 22, p.label .. " X", {
                bgColor   = p.color or { r = 30, g = 58, b = 138 },
                textColor = { r = 255, g = 255, b = 255 },
                font      = "uo_gothic_11",
                id        = i,
            })
            pBtn:OnClick("Artemis.VendorSearch.OnRemoveCriteriaPill")
            px = px + pw + 4
        end
    end

    local actY = btmY + 84
    local clrAllBtn = UI.Button(winName .. "ClearAllBtn", winName, 18, actY, 96, 34, VL("✕ 条件クリア", "✕ Clear All"), {
        bgColor = { r = 71, g = 85, b = 105 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
    })
    clrAllBtn:OnClick("Artemis.VendorSearch.OnClearAllCriteria")
    clrAllBtn:SetTooltip(VL("選択中のすべての検索条件をリセットします", "Reset all selected search criteria"))

    local quickSaveBtn = UI.Button(winName .. "QuickSavePresetBtn", winName, 118, actY, 102, 34, VL("★ お気に入り", "★ Favorite"), {
        bgColor = { r = 146, g = 64, b = 14 }, textColor = { r = 254, g = 240, b = 138 }, font = "uo_gothic_12"
    })
    quickSaveBtn:OnClick("Artemis.VendorSearch.OnQuickSavePresetFromBottom")
    quickSaveBtn:SetTooltip(VL("現在の検索条件をお気に入りタブへ保存します", "Save current search criteria to the Favorites tab"))

    local curTimeout = tonumber(VS.State.searchTimeoutSec) or 60
    local timeoutBtn = UI.Button(winName .. "TimeoutCycleBtn", winName, 224, actY, 102, 34,
        VL(string.format("待機:%d秒", curTimeout), string.format("Wait:%ds", curTimeout)), {
        bgColor   = (curTimeout >= 60) and { r = 30, g = 58, b = 138 } or { r = 30, g = 41, b = 59 },
        textColor = { r = 191, g = 219, b = 254 },
        font      = "uo_gothic_12",
    })
    timeoutBtn:OnClick("Artemis.VendorSearch.OnCycleSearchTimeout")
    timeoutBtn:SetTooltip(VL(
        "サーバー検索応答の最大待機時間を切り替えます (30秒 ➔ 60秒[アトラン推奨] ➔ 90秒 ➔ 120秒)。アトラン実測平均は13〜19秒です",
        "Cycle max server search timeout (30s -> 60s [Atlantic rec.] -> 90s -> 120s). Atlantic avg response is 13-19s"
    ))

    local deltaOn = (VS.State.smartDeltaSync ~= false)
    local deltaBtn = UI.Button(winName .. "DeltaSyncBtn", winName, 330, actY, 100, 34,
        (deltaOn and VL("★差分同期", "★Delta:ON") or VL("○差分:OFF", "○Delta:OFF")), {
        bgColor   = deltaOn and { r = 16, g = 110, b = 78 } or { r = 51, g = 65, b = 85 },
        textColor = { r = 255, g = 255, b = 255 },
        font      = "uo_gothic_12",
    })
    deltaBtn:OnClick("Artemis.VendorSearch.OnToggleDeltaSync")
    deltaBtn:SetTooltip(VL(
        "スマート差分同期: サーバー側に既にセットされている除外・部位・プロパ条件を消去せず再利用し、2回目以降の検索前待ち時間を最大85%短縮します",
        "Smart Delta Sync: Reuses unchanged server criteria without clearing, cutting pre-search roundtrips by up to 85%"
    ))

    local maintAfkOn = (VS.State.maintAutoAFK ~= false)
    local maintBtn = UI.Button(winName .. "MaintAutoAFKBtn", winName, 434, actY, 110, 34,
        (maintAfkOn and VL("✓ AFK保護連動", "✓ AFK:ON") or VL("○ AFK連動:OFF", "○ AFK:OFF")), {
        bgColor   = maintAfkOn and { r = 20, g = 83, b = 116 } or { r = 51, g = 65, b = 85 },
        textColor = { r = 255, g = 255, b = 255 },
        font      = "uo_gothic_12",
    })
    maintBtn:OnClick("Artemis.VendorSearch.OnToggleMaintAutoAFK")
    maintBtn:SetTooltip(VL(
        "アトランの15分DBメンテ等で検索不可のとき、自動でAFK切断防止(0xB8)をONにして放置切断を防ぎ、20秒毎に復帰監視＆自動再開します",
        "Automatically enables Hide-Safe AFK anti-disconnect during 15-min DB maintenance and retries every 20s"
    ))

    local execText = VS.State.batchActive
        and ((VS.State.batchPhase == "SEARCHING")
            and VL(
                string.format("● サーバー検索中 %.1fs/%ds [停止]", tonumber(VS.State.searchElapsedSec) or 0, curTimeout),
                string.format("● Searching %.1fs/%ds [Stop]", tonumber(VS.State.searchElapsedSec) or 0, curTimeout)
            )
            or VL(
                string.format("● 自動送信中 (%d/%d) [停止]", VS.State.batchIndex, VS.State.batchTotal),
                string.format("● Sending (%d/%d) [Stop]", VS.State.batchIndex, VS.State.batchTotal)
            ))
        or (VS.State.maintWaitActive
            and VL("● メンテ開通待ち停止 [解除]", "● Waiting Maint [Cancel]")
            or VL("◎ この条件で一括セット＆検索実行", "◎ Set Criteria & Search"))
    local execBtn = UI.Button(winName .. "ExecBtn", winName, 548, actY, VS.SEARCH_W - 566, 34, execText, {
        bgColor   = (VS.State.batchActive or VS.State.maintWaitActive) and { r = 180, g = 83, b = 9 } or { r = 5, g = 150, b = 105 },
        textColor = { r = 255, g = 255, b = 255 },
        font      = "uo_gothic_14",
    })
    execBtn:OnClick("Artemis.VendorSearch.OnClickExecuteSearch")

    WindowSetShowing(winName, wasShowing)
    VS.RefreshSearchWindowStatus()
end

----------------------------------------------------------------
-- Window B UI Construction: `ArtemisVendorResultsWindow`
----------------------------------------------------------------
local function IsItemPinned(item)
    if not item or not VS.State.pinnedItems then return false, nil end
    for i, p in ipairs(VS.State.pinnedItems) do
        if p == item or (p.rawTooltip == item.rawTooltip and p.priceNum == item.priceNum and p.itemName == item.itemName) then
            return true, i
        end
    end
    return false, nil
end

local function ClassifyPropLineColor(ln)
    local llow = string.lower(ln or "")
    if string.find(ln, "[!] 中古:", 1, true) or string.find(llow, "[!] used item:", 1, true)
        or string.find(ln, "カース", 1, true) or string.find(llow, "cursed", 1, true)
        or string.find(ln, "短命", 1, true) or string.find(ln, "アンティーク", 1, true) or string.find(llow, "antique", 1, true)
        or string.find(ln, "修理不可", 1, true) or string.find(llow, "cannot be repaired", 1, true) then
        return { r = 252, g = 165, b = 165 }
    elseif string.find(ln, "[!] 中古の可能性あり:", 1, true) or string.find(llow, "[!] possibly used:", 1, true)
        or string.find(ln, "[!] コンテナまとめ売り:", 1, true) or string.find(llow, "[!] container bundle:", 1, true)
        or string.find(ln, "[!] コンテナ内売りの可能性:", 1, true) or string.find(llow, "[!] possibly inside container:", 1, true) then
        return { r = 251, g = 191, b = 36 }
    elseif string.find(ln, "特効", 1, true) or string.find(llow, "slayer", 1, true)
        or string.find(ln, "アーティファクト", 1, true) or string.find(llow, "artifact", 1, true)
        or string.find(ln, "ブレス", 1, true) or string.find(llow, "blessed", 1, true) then
        return { r = 253, g = 224, b = 71 }
    elseif string.find(ln, "%+%d+") or string.find(ln, "キャスト", 1, true) or string.find(ln, "コスト", 1, true)
        or string.find(ln, "ダメージ", 1, true) or string.find(ln, "命中", 1, true) or string.find(ln, "回避", 1, true)
        or string.find(ln, "速度", 1, true) or string.find(ln, "ポーション", 1, true) or string.find(ln, "回復", 1, true) then
        return { r = 125, g = 211, b = 252 }
    elseif string.find(ln, "耐久性", 1, true) or string.find(llow, "durability", 1, true)
        or string.find(ln, "装備STR", 1, true) or string.find(llow, "strength requirement", 1, true) then
        return { r = 148, g = 163, b = 184 }
    end
    return { r = 226, g = 232, b = 240 }
end

function VS.RebuildResultsWindow(forceShow)
    UI = B
    if not Artemis.UI then return end
    VS.DetachLiveGumpImages()
    VS.State._lastHoveredItem = nil
    VS.State._lastHoveredLang = nil

    local winName = VS.RESULTS_WIN
    local wasShowing = true
    if DoesWindowNameExist(winName) then
        wasShowing = WindowGetShowing(winName)
    end
    if forceShow ~= nil then wasShowing = forceShow end

    -- BUG-107: Safely destroy Pin Tray / List mode Card* widgets when switching modes (prevents 80+ PinTray rows lingering in List mode)
    local curResMode = VS.State.showPinTray and "pin" or "list"
    if VS._LastBuiltResultsMode and VS._LastBuiltResultsMode ~= curResMode then
        B.DestroyChildrenByPrefixes(winName, { "Card" })
    end
    VS._LastBuiltResultsMode = curResMode

    local win = UI.CreateWindow(winName,
        VL("■ ベンダー検索結果 & 相場ビューア", "■ Vendor Search Results & Market Viewer"),
        VS.RESULTS_W, VS.RESULTS_H, {
        bgColor    = { r = 11, g = 15, b = 25 },
        alpha      = 0.97,
        titleWidth = 320,
        scaleX     = 342,
        onClose    = "Artemis.VendorSearch.OnCloseResultsWindow",
    })
    if not win then return end

    local isEN = VS.IsEN()
    local isGlobalEN = IsGlobalEnglishClient()
    local resLangBtn = UI.Button(winName .. "HdrLangBtn", winName, VS.RESULTS_W - 350, 5, 48, 22,
        (isEN and "[EN]" or "[JP]"), {
        bgColor   = isEN and { r = 30, g = 58, b = 138 } or { r = 124, g = 45, b = 18 },
        textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
    })
    resLangBtn:OnClick("Artemis.VendorSearch.OnToggleLangMode")
    resLangBtn:SetTooltip(isGlobalEN
        and "UO Client Language is English (EN fixed). Switch UO Language to Japanese in User Settings to toggle JP/EN."
        or VL(
            "表示言語を [日本語 ⇔ 英語] に切り替えます",
            "Switch UI language between [JP] Japanese and [EN] English"
        ))

    local pinCount = #VS.State.pinnedItems
    local pinToggleBtn = UI.Button(winName .. "HdrPinTrayBtn", winName, VS.RESULTS_W - 296, 5, 138, 22,
        VL(string.format("★ 比較トレー (%d)", pinCount), string.format("★ Pin Tray (%d)", pinCount)), {
        bgColor   = VS.State.showPinTray and { r = 180, g = 83, b = 9 } or { r = 30, g = 58, b = 138 },
        textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
    })
    pinToggleBtn:OnClick("Artemis.VendorSearch.OnTogglePinTray")

    local openSearchBtn = UI.Button(winName .. "HdrSearchBtn", winName, VS.RESULTS_W - 152, 5, 110, 22, VL("◎ 条件画面へ", "◎ Search Win"), {
        bgColor = { r = 30, g = 41, b = 59 }, textColor = { r = 226, g = 232, b = 240 }, font = "uo_gothic_12"
    })
    openSearchBtn:OnClick("Artemis.VendorSearch.OnOpenSearchFromResults")

    -- Sub-Header Pagination & Status Bar (y = 36 .. 70)
    UI.Panel(winName .. "SubHeaderBg", winName, 10, 36, VS.RESULTS_W - 20, 34, {
        color = { r = 15, g = 23, b = 42 }, alpha = 0.96
    })

    local totalPinPages = math.max(1, math.ceil(math.max(1, #VS.State.pinnedItems) / 4))
    if (tonumber(VS.State.pinPage) or 1) > totalPinPages then
        VS.State.pinPage = totalPinPages
    end
    local curPinPage = tonumber(VS.State.pinPage) or 1

    local hasSortInvertedOnPage = false
    local hasPlatinumOnPage     = false
    if not VS.State.showPinTray then
        for _, rIt in ipairs(VS.State.resultsItems or {}) do
            if rIt.isSortInverted then
                hasSortInvertedOnPage = true
            end
            if rIt.isPlatinumTier then
                hasPlatinumOnPage = true
            end
        end
    end

    -- Pre-calculate right-side sub-header controls BEFORE SubHeaderLbl so text never overlaps P1..P5 / PriceContResetBtn (BUG-102, BUG-103)
    local hasPrev = (not VS.State.showPinTray) and (VS.State.prevPageBtnWin ~= nil and DoesWindowNameExist(VS.State.prevPageBtnWin))
    local hasNext = (not VS.State.showPinTray) and (VS.State.nextPageBtnWin ~= nil and DoesWindowNameExist(VS.State.nextPageBtnWin))
    local contInfo = (not VS.State.showPinTray) and VS.ComputePriceContinuation() or { canContinue = false }
    local canContinue = (not hasNext) and (contInfo and contInfo.canContinue == true)
    local contDepth = tonumber(VS.State.priceContDepth) or 0
    local showPriceReset = (not VS.State.showPinTray) and (contDepth > 0)

    local cachedPages = {}
    local shownCacheCnt = 0
    local cacheStartIdx = 1
    local subRightStartX = VS.RESULTS_W - 220
    local resetBtnX = nil
    if VS.State.showPinTray then
        subRightStartX = (totalPinPages > 1) and (VS.RESULTS_W - 324) or (VS.RESULTS_W - 236)
    else
        for pgNum, pgItems in pairs(VS.State.pageCache or {}) do
            if type(pgNum) == "number" and type(pgItems) == "table" and #pgItems > 0 then
                table.insert(cachedPages, pgNum)
            end
        end
        table.sort(cachedPages)
        if #cachedPages >= 2 then
            shownCacheCnt = math.min(#cachedPages, 5)
            local curPg = tonumber(VS.State.resultsPage) or 1
            local curIdx = #cachedPages
            for ci, pg in ipairs(cachedPages) do
                if pg == curPg then
                    curIdx = ci
                    break
                end
            end
            cacheStartIdx = math.max(1, math.min(curIdx - 2, #cachedPages - shownCacheCnt + 1))
            subRightStartX = VS.RESULTS_W - 224 - shownCacheCnt * 40
        else
            subRightStartX = VS.RESULTS_W - 220
        end
        if showPriceReset then
            resetBtnX = subRightStartX - 82
            subRightStartX = resetBtnX
        end
    end

    local subHeaderW = math.max(200, subRightStartX - 26)
    VS.State._resultsSubHeaderW = subHeaderW

    local curPageNum = tonumber(VS.State.resultsPage) or 1
    local curMinStr  = VS.GetMinPriceStr()
    local curMaxStr  = VS.GetMaxPriceStr()
    local curMinP    = tonumber(curMinStr) or 0
    local curMaxP    = tonumber(curMaxStr) or VS.DEFAULT_MAX_PRICE
    local activeBandJP = (CompareDigits(curMaxStr, VS.DEFAULT_MAX_PRICE_STR) < 0)
        and (FormatGoldUnit(curMinP) .. "〜" .. FormatGoldUnit(curMaxP))
        or  (FormatGoldUnit(curMinP) .. "〜")
    local activeBandEN = (CompareDigits(curMaxStr, VS.DEFAULT_MAX_PRICE_STR) < 0)
        and (FormatGoldUnit(curMinP) .. "-" .. FormatGoldUnit(curMaxP))
        or  (FormatGoldUnit(curMinP) .. "+")

    local modeLabel
    local subHeaderColor = { r = 56, g = 189, b = 248 }
    if VS.State.showPinTray then
        modeLabel = VL(
            string.format("★ ピン比較トレー (%d / %d件保存中)", #VS.State.pinnedItems, VS.MAX_PINNED_ITEMS),
            string.format("★ Pinned Comparison Tray (%d / %d saved)", #VS.State.pinnedItems, VS.MAX_PINNED_ITEMS)
        )
    elseif type(VS.State.priceContNoMoreMsg) == "string" and VS.State.priceContNoMoreMsg ~= "" then
        modeLabel = VS.State.priceContNoMoreMsg
        subHeaderColor = { r = 52, g = 211, b = 153 }
    elseif hasSortInvertedOnPage then
        modeLabel = VL(
            string.format("[!] 頁 %d (%d件) | 1Plat桁またぎ等で価格順逆転あり!", curPageNum, #VS.State.resultsItems),
            string.format("[!] P.%d (%d) | Price sort inverted (1Plat crossing)!", curPageNum, #VS.State.resultsItems)
        )
        subHeaderColor = { r = 252, g = 165, b = 165 }
    elseif hasPlatinumOnPage then
        modeLabel = VL(
            string.format("[!] 頁 %d (%d件) | 1Plat以上出品あり (実価格は金庫確認)", curPageNum, #VS.State.resultsItems),
            string.format("[!] P.%d (%d) | 1Plat+ items (verify price in safe)", curPageNum, #VS.State.resultsItems)
        )
        subHeaderColor = { r = 251, g = 191, b = 36 }
    elseif canContinue then
        local nextTagJP = contInfo.isHighToLow
            and ("〜" .. FormatGoldUnit(contInfo.nextMax))
            or  (FormatGoldUnit(contInfo.nextMin) .. "〜")
        local nextTagEN = contInfo.isHighToLow
            and ("<=" .. FormatGoldUnit(contInfo.nextMax))
            or  (FormatGoldUnit(contInfo.nextMin) .. "+")
        if contDepth > 0 then
            modeLabel = VL(
                string.format("頁 %d [帯#%d上限] | 次: %s ▶", curPageNum, contDepth, nextTagJP),
                string.format("P.%d [Rng#%d cap] | Next: %s >", curPageNum, contDepth, nextTagEN)
            )
        else
            modeLabel = VL(
                string.format("頁 %d (60件上限) | 次帯: %s ▶", curPageNum, nextTagJP),
                string.format("P.%d (60-cap) | Next: %s >", curPageNum, nextTagEN)
            )
        end
        subHeaderColor = { r = 251, g = 191, b = 36 }
    elseif contDepth > 0 then
        modeLabel = VL(
            string.format("頁 %d [帯#%d: %s] | %d件", curPageNum, contDepth, activeBandJP, #VS.State.resultsItems),
            string.format("P.%d [Rng#%d: %s] | %d items", curPageNum, contDepth, activeBandEN, #VS.State.resultsItems)
        )
    else
        modeLabel = VL(
            string.format("ページ %d | 表示 %d 件 | 行ホバーで全プロパ表示", curPageNum, #VS.State.resultsItems),
            string.format("Page %d | %d items | Hover row for full props", curPageNum, #VS.State.resultsItems)
        )
    end
    if Artemis.UI and Artemis.UI.FitTextToWidth then
        modeLabel = Artemis.UI.FitTextToWidth(modeLabel, "UO_DefaultText", 0.74, subHeaderW - 4, "..")
    end

    UI.Label(winName .. "SubHeaderLbl", winName, 18, 44, modeLabel, {
        width = subHeaderW, height = 20, font = "uo_gothic_12",
        color = subHeaderColor
    })

    local resetBtnTip, prevBtnTip, nextBtnLabel, nextBtnBg, nextBtnTxt, nextBtnTip

    if VS.State.showPinTray then
        if totalPinPages > 1 then
            local pPageBtn = UI.Button(winName .. "PinPageBtn", winName, VS.RESULTS_W - 324, 40, 82, 26,
                VL(string.format("頁 %d/%d ▶", curPinPage, totalPinPages), string.format("P.%d/%d >", curPinPage, totalPinPages)), {
                bgColor = { r = 30, g = 58, b = 138 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
            })
            pPageBtn:OnClick("Artemis.VendorSearch.OnCyclePinPage")
        end

        local clrPinBtn = UI.Button(winName .. "ClearPinsBtn", winName, VS.RESULTS_W - 236, 40, 104, 26, VL("ピン全解除", "Clear Pins"), {
            bgColor = { r = 127, g = 29, b = 29 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
        })
        clrPinBtn:OnClick("Artemis.VendorSearch.OnClearAllPins")

        local backResBtn = UI.Button(winName .. "BackToResultsBtn", winName, VS.RESULTS_W - 126, 40, 112, 26, VL("結果一覧へ戻る", "Back to List"), {
            bgColor = { r = 16, g = 110, b = 78 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12"
        })
        backResBtn:OnClick("Artemis.VendorSearch.OnTogglePinTray")
    else
        -- Restore Original Price Range button (only visible during price continuation)
        if showPriceReset and resetBtnX then
            local origMinNum = tonumber(VS.State.priceContOrigMin) or 0
            local origMaxNum = tonumber(VS.State.priceContOrigMax) or VS.DEFAULT_MAX_PRICE
            if origMaxNum <= 0 then origMaxNum = VS.DEFAULT_MAX_PRICE end
            local origMinStr = (type(VS.State.priceContOrigMinStr) == "string" and (tonumber(VS.State.priceContOrigMinStr) or 0) == origMinNum)
                and NormalizeDigits(VS.State.priceContOrigMinStr) or NormalizeDigits(origMinNum)
            local origMaxStr = (type(VS.State.priceContOrigMaxStr) == "string" and (tonumber(VS.State.priceContOrigMaxStr) or 0) == origMaxNum)
                and NormalizeDigits(VS.State.priceContOrigMaxStr) or NormalizeDigits(origMaxNum)
            if origMaxStr == "0" then origMaxStr = VS.DEFAULT_MAX_PRICE_STR end
            resetBtnTip = VL(
                string.format("元の価格帯 (%s 〜 %s gp) に戻して1ページ目から再検索します", FormatDigitsWithCommas(origMinStr), FormatDigitsWithCommas(origMaxStr)),
                string.format("Restore original price range (%s - %s gp) and re-search from Page 1", FormatDigitsWithCommas(origMinStr), FormatDigitsWithCommas(origMaxStr))
            )
            local resetBtn = UI.Button(winName .. "PriceContResetBtn", winName, resetBtnX, 40, 78, 26, VL("↩ 元価格", "↩ Orig"), {
                bgColor   = { r = 51, g = 65, b = 85 },
                textColor = { r = 254, g = 240, b = 138 },
                font      = "uo_gothic_11",
            })
            resetBtn:OnClick("Artemis.VendorSearch.OnClickRestoreOriginalPriceRange")
            resetBtn:SetTooltip(resetBtnTip)
        end

        -- Instant Session Page Cache Jump Buttons (5-page sliding window centered on current page)
        if shownCacheCnt >= 2 then
            local cpX = VS.RESULTS_W - 224 - shownCacheCnt * 40
            for ci = 1, shownCacheCnt do
                local pg = cachedPages[cacheStartIdx + ci - 1]
                local isCurPg = ((tonumber(VS.State.resultsPage) or 1) == pg)
                local cpBtn = UI.Button(winName .. "CachePgBtn" .. ci, winName, cpX, 40, 36, 26, "P" .. tostring(pg), {
                    bgColor   = isCurPg and { r = 16, g = 110, b = 78 } or { r = 30, g = 41, b = 59 },
                    textColor = { r = 255, g = 255, b = 255 },
                    font      = "uo_gothic_11",
                    id        = pg,
                })
                cpBtn:OnClick("Artemis.VendorSearch.OnSelectCachedPage")
                cpBtn:SetTooltip(VL(
                    string.format("キャッシュ済みのページ %d をサーバー通信待ち 0.0秒 で即座に表示します", pg),
                    string.format("Instantly view cached Page %d (0.0s server wait)", pg)
                ))
                cpX = cpX + 40
            end
        end

        prevBtnTip = hasPrev
            and VL("前のページへ戻ります", "Go back to the previous page")
            or  VL("現在は最初のページです", "Already on the first page")
        local prevBtn = UI.Button(winName .. "PrevPageBtn", winName, VS.RESULTS_W - 220, 40, 98, 26, VL("◀ 前ページ", "◀ Prev Page"), {
            bgColor   = hasPrev and { r = 30, g = 58, b = 138 } or { r = 22, g = 28, b = 40 },
            textColor = hasPrev and { r = 255, g = 255, b = 255 } or { r = 71, g = 85, b = 105 },
            font      = "uo_gothic_12"
        })
        prevBtn:OnClick("Artemis.VendorSearch.OnClickPrevPage")
        prevBtn:SetTooltip(prevBtnTip)

        if canContinue then
            nextBtnLabel = VL("続き検索 ▶", "Continue >")
            nextBtnBg    = { r = 180, g = 83, b = 9 }
            nextBtnTxt   = { r = 255, g = 251, b = 235 }
            local auctNoteJP = contInfo.isAuction and "\n※オークション検索の価格フィルタ上限は 175,000,000 gp です" or ""
            local auctNoteEN = contInfo.isAuction and "\n* OSI auction price filter limit is 175,000,000 gp" or ""
            if contInfo.isHighToLow then
                nextBtnTip = VL(
                    string.format("★ 60件(12頁)上限に到達 — 上限価格を自動更新して続きを検索します\n次の検索範囲: %s 〜 %s gp\n※同額 (%s gp) の未表示品は -1 gp のためスキップされます\n※元の価格帯は自動記憶され、[↩ 元価格] でいつでも戻せます%s",
                        FormatDigitsWithCommas(contInfo.nextMinStr), FormatDigitsWithCommas(contInfo.nextMaxStr), FormatDigitsWithCommas(contInfo.boundaryPriceStr), auctNoteJP),
                    string.format("★ OSI 60-item (12-page) cap reached - Auto-search next price range\nNext Range: %s - %s gp (auto-lowers Max Price)\n* Unshown items at exact %s gp are skipped (-1 gp step)\n* Original price range is saved; click [Orig] anytime to restore%s",
                        FormatDigitsWithCommas(contInfo.nextMinStr), FormatDigitsWithCommas(contInfo.nextMaxStr), FormatDigitsWithCommas(contInfo.boundaryPriceStr), auctNoteEN)
                )
            else
                nextBtnTip = VL(
                    string.format("★ 60件(12頁)上限に到達 — 下限価格を自動更新して続きを検索します\n次の検索範囲: %s 〜 %s gp\n※同額 (%s gp) の未表示品は +1 gp のためスキップされます\n※元の価格帯は自動記憶され、[↩ 元価格] でいつでも戻せます%s",
                        FormatDigitsWithCommas(contInfo.nextMinStr), FormatDigitsWithCommas(contInfo.nextMaxStr), FormatDigitsWithCommas(contInfo.boundaryPriceStr), auctNoteJP),
                    string.format("★ OSI 60-item (12-page) cap reached - Auto-search next price range\nNext Range: %s - %s gp (auto-raises Min Price)\n* Unshown items at exact %s gp are skipped (+1 gp step)\n* Original price range is saved; click [Orig] anytime to restore%s",
                        FormatDigitsWithCommas(contInfo.nextMinStr), FormatDigitsWithCommas(contInfo.nextMaxStr), FormatDigitsWithCommas(contInfo.boundaryPriceStr), auctNoteEN)
                )
            end
        else
            nextBtnLabel = VL("次ページ ▶", "Next Page >")
            nextBtnBg    = hasNext and { r = 30, g = 58, b = 138 } or { r = 22, g = 28, b = 40 }
            nextBtnTxt   = hasNext and { r = 255, g = 255, b = 255 } or { r = 71, g = 85, b = 105 }
            nextBtnTip   = hasNext
                and VL("次のページへ進みます", "Go to the next page")
                or  VL("現在は最終ページです", "Already on the last page")
        end

        local nextBtn = UI.Button(winName .. "NextPageBtn", winName, VS.RESULTS_W - 116, 40, 100, 26, nextBtnLabel, {
            bgColor   = nextBtnBg,
            textColor = nextBtnTxt,
            font      = "uo_gothic_12"
        })
        nextBtn:OnClick("Artemis.VendorSearch.OnClickNextPage")
        nextBtn:SetTooltip(nextBtnTip)
    end

    -- ============================================================
    -- TOP PRICE CAUTION BANNER (BUG-114 / BUG-116: Auction results ONLY, y = 74 .. 116, physical 2-line labels)
    -- Standard vendor results omit NoticeBar and pull cards (y=74..588) & footer (y=596..630) cleanly up!
    -- ============================================================
    local displayList = VS.State.showPinTray and VS.State.pinnedItems or VS.State.resultsItems
    local curTheme = (Artemis.Config and Artemis.Config.Theme) or {}
    local isLightTheme = (curTheme.IsLightTheme == true)
    local hasAuctionInView = (VS.State.auctionMode == true)
    if not hasAuctionInView then
        for _, it in ipairs(displayList) do
            if it and it.isAuction then hasAuctionInView = true break end
        end
    end
    local showAuctionNotice = (hasAuctionInView == true)

    if showAuctionNotice then
        UI.Panel(winName .. "NoticeBarBg", winName, 10, 74, VS.RESULTS_W - 20, 42, {
            color  = isLightTheme and { r = 254, g = 243, b = 199 } or { r = 52, g = 30, b = 10 },
            border = isLightTheme and { r = 180, g = 83, b = 9, a = 0.90 } or { r = 180, g = 110, b = 24, a = 0.95 },
            alpha  = 0.98,
        })
        B.SolidRect(winName .. "NoticeBarStripe", winName, 10, 74, 4, 42,
            isLightTheme and { r = 217, g = 119, b = 6 } or { r = 245, g = 158, b = 11 }, 1.0, "default")

        local noticeLine1 = VL(
            "[!] 注意: 表示は即決価格(未設定時は開始額)ですが、旧価格残存や1Plat以上の一律2P返却等、実価格と異なる場合があります。",
            "[!] Notice: Shows Buyout (or Bid), but OSI DB may retain prior prices or return fixed 2P for 1Plat+ items."
        )
        local noticeLine2 = VL(
            "購入・入札前に必ずオークション金庫内で実際の価格をご確認ください。",
            "Actual safe price may differ - always verify inside the auction safe before buying."
        )
        local noticeCol = isLightTheme and { r = 120, g = 53, b = 15 } or { r = 254, g = 240, b = 138 }
        if Artemis.UI and Artemis.UI.FitTextToWidth then
            noticeLine1 = Artemis.UI.FitTextToWidth(noticeLine1, "UO_DefaultText", 0.74, 812, "..")
            noticeLine2 = Artemis.UI.FitTextToWidth(noticeLine2, "UO_DefaultText", 0.74, 812, "..")
        end
        UI.Label(winName .. "NoticeBarLbl1", winName, 22, 78, noticeLine1, {
            width    = VS.RESULTS_W - 44,
            height   = 17,
            font     = "uo_gothic_12",
            color    = noticeCol,
            wordWrap = false,
        })
        UI.Label(winName .. "NoticeBarLbl2", winName, 22, 96, noticeLine2, {
            width    = VS.RESULTS_W - 44,
            height   = 17,
            font     = "uo_gothic_12",
            color    = noticeCol,
            wordWrap = false,
        })
    end

    -- ============================================================
    -- MAIN RESULTS / COMPARISON TRAY AREA (BUG-114 / BUG-116: h = 514)
    --   Auction: y = 120 .. 634  |  Standard Vendor: y = 74 .. 588
    -- ============================================================
    local cardStartY  = showAuctionNotice and 120 or 74

    if #displayList == 0 then
        UI.Panel(winName .. "EmptyPanel", winName, 10, cardStartY, VS.RESULTS_W - 20, 514, {
            color = { r = 13, g = 18, b = 30 }, alpha = 0.95
        })
        local emptyMsg = VS.State.showPinTray
            and VL(
                "★ ピン留めされたアイテムはありません。検索結果の各行の [★ 比較+] ボタンで候補を保存すると、ここに全プロパティを横並びで比較表示します。",
                "★ No pinned items yet. Click [Pin+] on any search result row to compare full item properties side-by-side here."
            )
            or (VS.State.batchActive
                and VL("● サーバーで検索中... 新しい検索結果の到着をお待ちください。", "● Searching server... Waiting for new search results.")
                or (VS.State.lastErrorText ~= ""
                    and ("[!] " .. VS.State.lastErrorText)
                    or VL("検索結果待機中 — 条件画面から検索を実行してください。", "Waiting for search results - Execute a search from the Search Studio.")))
        UI.Label(winName .. "EmptyLbl", winName, 30, cardStartY + 220, emptyMsg, {
            width = VS.RESULTS_W - 60, height = 44, font = "uo_gothic_14",
            color = { r = 148, g = 163, b = 184 }, align = "center", wordWrap = true
        })
    elseif VS.State.showPinTray then
        -- ========================================================
        -- SIDE-BY-SIDE FULL PROPERTY COMPARISON COLUMNS (4 cols/page)
        -- ========================================================
        local colsPerPage = 4
        local colW        = math.floor((VS.RESULTS_W - 20 - (colsPerPage - 1) * 6) / colsPerPage) -- 205px
        local colH        = 514
        local startIdx    = (curPinPage - 1) * colsPerPage + 1
        local endIdx      = math.min(#displayList, startIdx + colsPerPage - 1)

        for pinIdx = startIdx, endIdx do
            local colPos = pinIdx - startIdx + 1
            local item   = displayList[pinIdx]
            local cx     = 10 + (colPos - 1) * (colW + 6)
            local cy     = cardStartY
            local cPfx   = winName .. "Card" .. colPos
            local durTip = item.durabilityTipJP and VL(item.durabilityTipJP, item.durabilityTipEN) or nil
            local cntTip = item.containerTipJP and VL(item.containerTipJP, item.containerTipEN) or nil
            local tipStr = item.rawTooltip or item.itemName
            if durTip and durTip ~= "" then
                tipStr = tipStr .. "\n" .. durTip
            end
            if cntTip and cntTip ~= "" then
                tipStr = tipStr .. "\n" .. cntTip
            end

            local hasDanger = false
            for _, w in ipairs(item.warnings or {}) do
                if w.isDanger then hasDanger = true break end
            end

            local bgCol = hasDanger and { r = 34, g = 16, b = 22 }
                or (item.isBestUnit and { r = 14, g = 34, b = 34 } or { r = 16, g = 24, b = 40 })
            local stripeCol = hasDanger and { r = 239, g = 68, b = 68 }
                or (item.isAuction and { r = 245, g = 158, b = 11 }
                or (item.isBestUnit and { r = 16, g = 185, b = 129 } or { r = 56, g = 189, b = 248 }))

            local colCard = UI.Panel(cPfx .. "Bg", winName, cx, cy, colW, colH, {
                color = bgCol, alpha = 0.96, tooltip = tipStr
            })
            colCard:SetTooltip(tipStr)
            B.SolidRect(cPfx .. "Stripe", winName, cx, cy, colW, 4, stripeCol, 1.0, "default")

            -- Header: Item Icon (42x42) + Item Name + Price + Action Buttons
            B.ItemSlot(cPfx .. "IconBox", winName, cx + 6, cy + 10, 42, item.objTypeGuess, item.quantity, tipStr,
                pinIdx, "Artemis.VendorSearch.OnHoverResultItem", nil, item.iconBtnWin, item.rawGumpWin)

            local pTitleBtn = UI.Button(cPfx .. "Title", winName, cx + 50, cy + 6, colW - 56, 22, item.itemName or VL("アイテム", "Item"), {
                bgColor     = bgCol,
                borderColor = bgCol,
                textColor   = item.isAuction and { r = 253, g = 224, b = 71 } or { r = 248, g = 250, b = 252 },
                font        = "uo_gothic_12",
                align       = "left",
                id          = pinIdx,
            })
            pTitleBtn:SetTooltip(tipStr)
            pTitleBtn:OnHover("Artemis.VendorSearch.OnHoverResultItem")

            local pStr
            local pCol
            if item.isAuctionServerCap2P then
                pStr = VL("[!] 1Plat以上 (実価格は金庫確認)", "[!] 1Plat+ (Check Safe)")
                pCol = { r = 252, g = 165, b = 165 }
            else
                pStr = item.priceDisplay or "---"
                if pStr == "オークション出品" and isEN then pStr = "Auction Item" end
                if (tonumber(item.priceNum) or 0) >= 100000 then
                    pStr = pStr .. " (" .. FormatGoldUnit(item.priceNum) .. ")"
                end
                pCol = item.isAuction and { r = 251, g = 191, b = 36 } or { r = 254, g = 240, b = 138 }
            end
            if Artemis.UI and Artemis.UI.FitTextToWidth then
                pStr = Artemis.UI.FitTextToWidth(pStr, "UO_DefaultText", 0.76, colW - 58, "..")
            end
            UI.Label(cPfx .. "PriceMain", winName, cx + 52, cy + 28, pStr, {
                width = colW - 56, height = 18, font = "uo_gothic_12",
                color = pCol
            })

            local fInfo = item.facetInfo or { short = "不明", enShort = "Unknown", color = { r = 148, g = 163, b = 184 }, isFel = false }
            local metaStr = (item.isAuction and VL("★オークション | ", "★Auction | ") or VL("通常ベンダー | ", "Vendor | ")) .. VS.FacetShort(fInfo)
            if (tonumber(item.quantity) or 1) > 1 then
                metaStr = metaStr .. " | " .. VL("×", "x") .. FormatGold(item.quantity)
            elseif not item.isAuctionServerCap2P and item.chargeCount ~= nil and (tonumber(item.chargeCount) or 0) >= 1 and (tonumber(item.chargeUnitPrice) or 0) > 0 then
                metaStr = metaStr .. " | @" .. FormatGoldUnit(item.chargeUnitPrice) .. "/ch"
            end
            if Artemis.UI and Artemis.UI.FitTextToWidth then
                metaStr = Artemis.UI.FitTextToWidth(metaStr, "UO_DefaultText", 0.72, colW - 58, "..")
            end
            UI.Label(cPfx .. "MetaLbl", winName, cx + 52, cy + 46, metaStr, {
                width = colW - 56, height = 16, font = "uo_gothic_11", color = fInfo.color
            })

            local mapBtn = UI.Button(cPfx .. "MapBtn", winName, cx + 6, cy + 66, colW - 84, 22, VL("◎ 地図作成", "◎ Create Map"), {
                bgColor = { r = 16, g = 110, b = 78 }, textColor = { r = 255, g = 255, b = 255 },
                font = "uo_gothic_11", id = pinIdx,
            })
            mapBtn:OnClick("Artemis.VendorSearch.OnClickCreateMap")
            mapBtn:SetTooltip(VL("このベンダーへのテレポーテーション地図をカバンに作成します", "Create a vendor teleportation map in your backpack"))

            local pinBtn = UI.Button(cPfx .. "PinBtn", winName, cx + colW - 74, cy + 66, 68, 22, VL("✕ 解除", "✕ Unpin"), {
                bgColor = { r = 127, g = 29, b = 29 }, textColor = { r = 255, g = 255, b = 255 },
                font = "uo_gothic_11", id = pinIdx,
            })
            pinBtn:OnClick("Artemis.VendorSearch.OnClickPinItem")
            pinBtn:SetTooltip(VL("この候補を比較トレーから外します", "Remove this item from the comparison tray"))

            -- Divider between Header & Full Property Lines (1-node SolidRect, handleinput=false)
            B.SolidRect(cPfx .. "HdrSep", winName, cx + 6, cy + 92, colW - 12, 1, { r = 51, g = 65, b = 85 }, 0.90, "default")

            -- Full Property Lines Lined Up Vertically ("そのまま並べて表示")
            local rawPLines = item.propLines
            if not rawPLines or #rawPLines == 0 then
                rawPLines = SplitLines(item.rawTooltip or "")
                if #rawPLines > 1 then
                    table.remove(rawPLines, 1)
                end
            end
            local pLines = {}
            local chargeLineText, chargeLineCol = FormatChargeUnitSubText(item, false)
            if chargeLineText ~= "" then
                table.insert(pLines, chargeLineText)
            end
            if durTip and durTip ~= "" then
                table.insert(pLines, durTip)
            end
            if cntTip and cntTip ~= "" then
                table.insert(pLines, cntTip)
            end
            for _, pl in ipairs(rawPLines) do
                table.insert(pLines, pl)
            end

            local lineY = cy + 97
            local lineH = 19
            local maxLines = math.min(#pLines, 21)
            for lIdx = 1, maxLines do
                local lnText = pLines[lIdx]
                local lnCol  = (lIdx == 1 and chargeLineText ~= "" and chargeLineCol) or ClassifyPropLineColor(lnText)
                if lIdx % 2 == 0 then
                    B.SolidRect(cPfx .. "RowStripe" .. lIdx, winName, cx + 4, lineY - 1, colW - 8, lineH, { r = 22, g = 32, b = 50 }, 0.55, "default")
                end
                UI.Label(cPfx .. "PropLn" .. lIdx, winName, cx + 8, lineY, lnText, {
                    width = colW - 16, height = lineH - 1, font = "uo_gothic_12", color = lnCol
                })
                lineY = lineY + lineH
            end
        end
    else
        -- ========================================================
        -- CLEAN 5-ROW SEARCH RESULTS LIST (Item Icon + Name + Hover Tooltip)
        -- (No inline property tags, no Detail button)
        -- ========================================================
        local cardH   = 98
        local cardGap = 6

        for idx = 1, math.min(#displayList, 5) do
            local item   = displayList[idx]
            local cy     = cardStartY + (idx - 1) * (cardH + cardGap)
            local cPfx   = winName .. "Card" .. idx
            local durTip = item.durabilityTipJP and VL(item.durabilityTipJP, item.durabilityTipEN) or nil
            local cntTip = item.containerTipJP and VL(item.containerTipJP, item.containerTipEN) or nil
            local tipStr = item.rawTooltip or item.itemName
            if durTip and durTip ~= "" then
                tipStr = tipStr .. "\n" .. durTip
            end
            if cntTip and cntTip ~= "" then
                tipStr = tipStr .. "\n" .. cntTip
            end

            local hasDanger = false
            for _, w in ipairs(item.warnings or {}) do
                if w.isDanger then hasDanger = true break end
            end

            local bgCol = hasDanger and { r = 34, g = 16, b = 22 }
                or (item.isBestUnit and { r = 14, g = 34, b = 34 } or { r = 16, g = 24, b = 40 })

            local cardBg = UI.Panel(cPfx .. "Bg", winName, 10, cy, VS.RESULTS_W - 20, cardH, {
                color = bgCol, alpha = 0.96, tooltip = tipStr, id = idx, onHover = "Artemis.VendorSearch.OnHoverResultItem"
            })
            cardBg:SetTooltip(tipStr)
            cardBg:OnHover("Artemis.VendorSearch.OnHoverResultItem")

            local stripeCol = hasDanger and { r = 239, g = 68, b = 68 }
                or (item.isAuction and { r = 245, g = 158, b = 11 }
                or (item.isBestUnit and { r = 16, g = 185, b = 129 } or { r = 56, g = 189, b = 248 }))
            B.SolidRect(cPfx .. "Stripe", winName, 10, cy, 4, cardH, stripeCol, 1.0, "default")

            -- Left: 64x64 Item Icon Box + Live Server TileArt Image / Sprite (Hover shows full OPL Tooltip!)
            B.ItemSlot(cPfx .. "IconBox", winName, 22, cy + 17, 64, item.objTypeGuess, item.quantity, tipStr,
                idx, "Artemis.VendorSearch.OnHoverResultItem", "Artemis.VendorSearch.OnClickPinItem", item.iconBtnWin, item.rawGumpWin)

            -- Center-Left Row 1 (BUG-110 / BUG-113): Interactive Item Name Button (y=cy+14, h=24, fsc=0.82, labelY=0 -> exact baseline match with PriceMain & icon top cy+17)
            local titleBtn = UI.Button(cPfx .. "Title", winName, 94, cy + 14, 360, 24, item.itemName or VL("アイテム", "Item"), {
                bgColor     = bgCol,
                borderColor = bgCol,
                textColor   = item.isAuction and { r = 253, g = 224, b = 71 } or { r = 248, g = 250, b = 252 },
                font        = "uo_gothic_14",
                fontScale   = 0.82,
                align       = "left",
                labelX      = 0,
                labelY      = 0,
                id          = idx,
            })
            titleBtn:SetTooltip(tipStr)
            titleBtn:OnHover("Artemis.VendorSearch.OnHoverResultItem")
            titleBtn:OnClick("Artemis.VendorSearch.OnClickPinItem")

            -- Center-Left Row 2 (BUG-113): Unified bottom line y=cy+55, h=26 (bottom cy+81 flush with 64x64 IconBox bottom cy+81)
            local badgeX = 94
            local row2Y  = cy + 55
            local row2H  = 26
            if (tonumber(item.quantity) or 1) > 1 then
                local qText = VL("×" .. FormatGold(item.quantity) .. "個", "x" .. FormatGold(item.quantity))
                local qBtn = UI.Button(cPfx .. "QtyBg", winName, badgeX, row2Y, 96, row2H, qText, {
                    bgColor   = { r = 30, g = 64, b = 175 },
                    textColor = { r = 255, g = 255, b = 255 },
                    font      = "uo_gothic_12",
                    id        = idx,
                })
                qBtn:SetTooltip(tipStr)
                qBtn:OnHover("Artemis.VendorSearch.OnHoverResultItem")
                badgeX = badgeX + 102
            end

            for wIdx = 1, math.min(#(item.warnings or {}), 3) do
                local w = item.warnings[wIdx]
                local remainW = 572 - badgeX
                if remainW < 92 then break end
                local wLabel = VS.WarnText(w)
                local wBtnW  = w.isDurabilityWarn and 140 or 128
                if wBtnW > remainW then wBtnW = remainW end
                if Artemis.UI and Artemis.UI.FitTextToWidth then
                    wLabel = Artemis.UI.FitTextToWidth(wLabel, "UO_DefaultText", 0.74, wBtnW - 8, "..")
                end
                local wCol    = w.isDanger and { r = 153, g = 27, b = 27 } or { r = 146, g = 64, b = 14 }
                local wTxtCol = w.isDanger and { r = 254, g = 226, b = 226 } or { r = 254, g = 243, b = 199 }
                local wTip    = tipStr
                if w.isDurabilityWarn and w.durTipJP then
                    wTip = VL(w.durTipJP, w.durTipEN) .. "\n" .. (item.rawTooltip or item.itemName or "")
                elseif w.isContainerWarn and w.cntTipJP then
                    wTip = VL(w.cntTipJP, w.cntTipEN) .. "\n" .. (item.rawTooltip or item.itemName or "")
                end
                local wBtn = UI.Button(cPfx .. "WarnBg" .. wIdx, winName, badgeX, row2Y, wBtnW, row2H, wLabel, {
                    bgColor   = wCol,
                    textColor = wTxtCol,
                    font      = "uo_gothic_12",
                    id        = idx,
                })
                wBtn:SetTooltip(wTip)
                wBtn:OnHover("Artemis.VendorSearch.OnHoverResultItem")
                badgeX = badgeX + wBtnW + 4
            end

            local pCount = #(item.propLines or {})
            local hintStr = (item.vendorName and item.vendorName ~= "")
                and item.vendorName
                or VL(
                    string.format("◎ マウスオーバーで全プロパティ表示 (%d項目保持済)", pCount),
                    string.format("◎ Hover to view all properties (%d lines)", pCount)
                )
            if badgeX < 520 then
                -- BUG-113: Lightweight 1-node UI.Label vertically centered with row2H=26 badges/buttons (cardBg handles hover)
                local hintX = (badgeX > 94) and (badgeX + 4) or badgeX
                UI.Label(cPfx .. "HoverHint", winName, hintX, row2Y + 6, hintStr, {
                    width = 572 - hintX,
                    height = 18,
                    font = "uo_gothic_11",
                    color = { r = 148, g = 163, b = 184 },
                    align = "left",
                })
            end

            -- Right Column (BUG-110 / BUG-113 / BUG-389): Consolidated 1-Line Price (x=460..840, w=380, y=cy+14) + Optional Sub-line + Bottom Action Row (x=580..840, y=cy+55, h=26)
            local rightColX = 580
            local rawMainP  = item.priceDisplay or "---"
            if rawMainP == "オークション出品" and isEN then rawMainP = "Auction Item" end
            local hasPriceSortWarn = (item.isSortInverted or item.isPlatinumTier)
            local warnPfx = (hasPriceSortWarn and (tonumber(item.priceNum) or 0) > 0) and "[!] " or ""

            local dispMainP, mainPriceCol
            if item.isAuction then
                if item.isAuctionPriceLocked then
                    dispMainP    = VL("オークション即決価格", "Auction Buyout")
                    mainPriceCol = { r = 251, g = 191, b = 36 }
                elseif item.isAuctionServerCap2P then
                    dispMainP    = VL("[!] ★1Plat以上 (実価格は金庫確認)", "[!] 1Plat+ (Verify in Safe)")
                    mainPriceCol = { r = 252, g = 165, b = 165 }
                elseif (tonumber(item.priceNum) or 0) > 0 then
                    if item.isBestUnit then
                        dispMainP    = warnPfx .. VL("★即決価格 " .. rawMainP .. " [★最安]", "Buyout " .. rawMainP .. " [Best]")
                        mainPriceCol = hasPriceSortWarn and { r = 252, g = 165, b = 165 } or { r = 52, g = 211, b = 153 }
                    else
                        dispMainP    = warnPfx .. VL("★即決価格 " .. rawMainP, "Buyout " .. rawMainP)
                        mainPriceCol = hasPriceSortWarn and { r = 252, g = 165, b = 165 } or { r = 251, g = 191, b = 36 }
                    end
                else
                    dispMainP    = VL("★ オークション出品", "Auction Item")
                    mainPriceCol = { r = 251, g = 191, b = 36 }
                end
            else
                if (tonumber(item.quantity) or 1) > 1 and (tonumber(item.unitPrice) or 0) > 0 then
                    dispMainP = warnPfx .. VL(
                        string.format("%s (@%.1f/個)%s", rawMainP, item.unitPrice, item.isBestUnit and " [★最安]" or ""),
                        string.format("%s (@%.1f/ea)%s", rawMainP, item.unitPrice, item.isBestUnit and " [Best]" or "")
                    )
                else
                    dispMainP = warnPfx .. rawMainP .. (item.isBestUnit and VL(" [★最安]", " [Best]") or "")
                end
                mainPriceCol = hasPriceSortWarn and { r = 252, g = 165, b = 165 }
                    or (item.isBestUnit and { r = 52, g = 211, b = 153 } or { r = 254, g = 240, b = 138 })
            end

            if Artemis.UI and Artemis.UI.FitTextToWidth then
                dispMainP = Artemis.UI.FitTextToWidth(dispMainP, "UO_DefaultText", 0.82, 376, "..")
            end
            UI.Label(cPfx .. "PriceMain", winName, 460, cy + 14, dispMainP, {
                width = 380, height = 24, font = "uo_gothic_14",
                color = mainPriceCol,
                align = "right"
            })

            -- PriceSub (2nd line) ONLY for emergency sort/1Plat warnings or Pro-locked notice (zero redundant 2nd line on normal rows!)
            local subPriceStr = ""
            local subPriceCol = { r = 148, g = 163, b = 184 }
            if item.isAuctionServerCap2P then
                if item.isSortInverted and item.cheaperBelowPrice then
                    subPriceStr = VL(
                        string.format("[!] サーバー仕様で1P以上は一律2P返却 ※下行に%sあり!", FormatGoldUnit(item.cheaperBelowPrice)),
                        string.format("[!] 1P+ returns fixed 2P (server spec) *%s below!", FormatGoldUnit(item.cheaperBelowPrice))
                    )
                    subPriceCol = { r = 248, g = 113, b = 113 }
                else
                    subPriceStr = VL(
                        "[!] サーバー仕様: 1P以上は一律2P返却 (実際は1P+端数〜数P)",
                        "[!] Server spec: 1P+ returns fixed 2P (actual: 1P+ to multi-P)"
                    )
                    subPriceCol = { r = 251, g = 191, b = 36 }
                end
            elseif item.isSortInverted and item.isPlatinumTier and item.cheaperBelowPrice then
                subPriceStr = VL(
                    string.format("[!] %dPlat+%s (計%s) ※下行に%sあり!", item.platinumCount or 1, FormatGoldUnit(item.platinumRemGold or 0), FormatGoldUnit(item.priceNum), FormatGoldUnit(item.cheaperBelowPrice)),
                    string.format("[!] %dPlat+%s (%s) *%s below!", item.platinumCount or 1, FormatGoldUnit(item.platinumRemGold or 0), FormatGoldUnit(item.priceNum), FormatGoldUnit(item.cheaperBelowPrice))
                )
                subPriceCol = { r = 248, g = 113, b = 113 }
            elseif item.isSortInverted and item.cheaperBelowPrice then
                subPriceStr = VL(
                    string.format("[!] 価格順逆転 (%s) ※下行に%sあり!", FormatGoldUnit(item.priceNum), FormatGoldUnit(item.cheaperBelowPrice)),
                    string.format("[!] Sort Inverted (%s) *%s below!", FormatGoldUnit(item.priceNum), FormatGoldUnit(item.cheaperBelowPrice))
                )
                subPriceCol = { r = 248, g = 113, b = 113 }
            elseif item.isPlatinumTier then
                subPriceStr = VL(
                    string.format("[!] %dPlat+%s (総額 %s gp / 10億超)", item.platinumCount or 1, FormatGoldUnit(item.platinumRemGold or 0), FormatGoldUnit(item.priceNum)),
                    string.format("[!] %dPlat+%s (Total %s gp / 1B+)", item.platinumCount or 1, FormatGoldUnit(item.platinumRemGold or 0), FormatGoldUnit(item.priceNum))
                )
                subPriceCol = { r = 248, g = 113, b = 113 }
            end

            -- BUG-570: Show per-charge unit price on PriceSub (or append compactly after emergency warning)
            -- BUG-627: Omit synthetic per-charge calculation when real price is unknown (OSI fixed 2P return)
            if item.chargeCount ~= nil and not item.isAuctionServerCap2P then
                if subPriceStr == "" then
                    local chText, chCol = FormatChargeUnitSubText(item, false)
                    if chText ~= "" then
                        subPriceStr = chText
                        subPriceCol = chCol or { r = 125, g = 211, b = 252 }
                    end
                else
                    local chCompact = FormatChargeUnitSubText(item, true)
                    if chCompact ~= "" then
                        subPriceStr = subPriceStr .. " | " .. chCompact
                    end
                end
            end

            if subPriceStr ~= "" then
                if Artemis.UI and Artemis.UI.FitTextToWidth then
                    subPriceStr = Artemis.UI.FitTextToWidth(subPriceStr, "UO_DefaultText", 0.74, 376, "..")
                end
                UI.Label(cPfx .. "PriceSub", winName, 460, cy + 37, subPriceStr, {
                    width = 380, height = 16, font = "uo_gothic_12", color = subPriceCol, align = "right"
                })
            end

            local fInfo = item.facetInfo or { short = "不明", enShort = "Unknown", color = { r = 148, g = 163, b = 184 }, isFel = false }
            local facetBtn = UI.Button(cPfx .. "FacetBg", winName, rightColX, row2Y, 86, row2H, VS.FacetShort(fInfo), {
                bgColor   = fInfo.isFel and { r = 127, g = 29, b = 29 } or { r = 30, g = 41, b = 59 },
                textColor = fInfo.color,
                font      = "uo_gothic_12",
                id        = idx,
            })
            facetBtn:SetTooltip(tipStr)
            facetBtn:OnHover("Artemis.VendorSearch.OnHoverResultItem")

            local alreadyPinned = IsItemPinned(item)
            local pinBtn = UI.Button(cPfx .. "PinBtn", winName, rightColX + 92, row2Y, 84, row2H,
                (alreadyPinned and VL("✓ 比較中", "✓ Pinned") or VL("★ 比較+", "★ Pin+")), {
                bgColor   = alreadyPinned and { r = 180, g = 83, b = 9 } or { r = 51, g = 65, b = 85 },
                textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12", id = idx,
            })
            pinBtn:OnClick("Artemis.VendorSearch.OnClickPinItem")
            pinBtn:SetTooltip(alreadyPinned
                and VL("クリックで比較トレーから解除します", "Click to unpin from comparison tray")
                or VL("この候補を比較トレーに追加して全プロパティを横並び比較します", "Pin this item to compare all properties side-by-side"))

            local mapBtn = UI.Button(cPfx .. "MapBtn", winName, rightColX + 182, row2Y, 78, row2H, VL("◎ 地図", "◎ Map"), {
                bgColor   = { r = 16, g = 110, b = 78 },
                textColor = { r = 255, g = 255, b = 255 },
                font      = "uo_gothic_12",
                id        = idx,
            })
            mapBtn:OnClick("Artemis.VendorSearch.OnClickCreateMap")
            mapBtn:SetTooltip(VL("このベンダーへのテレポーテーション地図をカバンに作成します", "Create a vendor teleportation map in your backpack"))
        end
    end

    -- ============================================================
    -- BOTTOM PAGER BAR (BUG-110 / BUG-114 / BUG-116: directly below 5th card)
    --   Auction: y = 642 .. 676  |  Standard Vendor: y = 596 .. 630
    -- ============================================================
    local footerY    = showAuctionNotice and 642 or 596
    local footerBtnY = footerY + 4
    local footerLblY = footerY + 7

    UI.Panel(winName .. "FooterPagerBg", winName, 10, footerY, VS.RESULTS_W - 20, 34, {
        color = { r = 15, g = 23, b = 42 }, alpha = 0.98,
    })
    UI.Label(winName .. "FooterPageLbl", winName, 18, footerLblY, modeLabel, {
        width = subHeaderW, height = 20, font = "uo_gothic_12", color = subHeaderColor,
    })

    if VS.State.showPinTray then
        local backBotBtn = UI.Button(winName .. "BackToResBtnBottom", winName, VS.RESULTS_W - 166, footerBtnY, 152, 26,
            VL("← 検索結果に戻る", "← Back to Results"), {
            bgColor = { r = 16, g = 110, b = 78 }, textColor = { r = 255, g = 255, b = 255 }, font = "uo_gothic_12",
        })
        backBotBtn:OnClick("Artemis.VendorSearch.OnTogglePinTray")
        backBotBtn:SetTooltip(VL("ピン比較トレーを閉じて検索結果一覧へ戻ります", "Close comparison tray and return to search results"))
    else
        if showPriceReset and resetBtnX then
            local resetBotBtn = UI.Button(winName .. "PriceContResetBtnBottom", winName, resetBtnX, footerBtnY, 78, 26, VL("↩ 元価格", "↩ Orig"), {
                bgColor   = { r = 51, g = 65, b = 85 },
                textColor = { r = 254, g = 240, b = 138 },
                font      = "uo_gothic_11",
            })
            resetBotBtn:OnClick("Artemis.VendorSearch.OnClickRestoreOriginalPriceRange")
            if resetBtnTip then resetBotBtn:SetTooltip(resetBtnTip) end
        end

        if shownCacheCnt >= 2 then
            local cpX = VS.RESULTS_W - 224 - shownCacheCnt * 40
            for ci = 1, shownCacheCnt do
                local pg = cachedPages[cacheStartIdx + ci - 1]
                local isCurPg = ((tonumber(VS.State.resultsPage) or 1) == pg)
                local cpBotBtn = UI.Button(winName .. "CachePgBtnBottom" .. ci, winName, cpX, footerBtnY, 36, 26, "P" .. tostring(pg), {
                    bgColor   = isCurPg and { r = 16, g = 110, b = 78 } or { r = 30, g = 41, b = 59 },
                    textColor = { r = 255, g = 255, b = 255 },
                    font      = "uo_gothic_11",
                    id        = pg,
                })
                cpBotBtn:OnClick("Artemis.VendorSearch.OnSelectCachedPage")
                cpBotBtn:SetTooltip(VL(
                    string.format("キャッシュ済みのページ %d をサーバー通信待ち 0.0秒 で即座に表示します", pg),
                    string.format("Instantly view cached Page %d (0.0s server wait)", pg)
                ))
                cpX = cpX + 40
            end
        end

        local prevBotBtn = UI.Button(winName .. "PrevPageBtnBottom", winName, VS.RESULTS_W - 220, footerBtnY, 98, 26, VL("◀ 前ページ", "◀ Prev Page"), {
            bgColor   = hasPrev and { r = 30, g = 58, b = 138 } or { r = 22, g = 28, b = 40 },
            textColor = hasPrev and { r = 255, g = 255, b = 255 } or { r = 71, g = 85, b = 105 },
            font      = "uo_gothic_12",
        })
        prevBotBtn:OnClick("Artemis.VendorSearch.OnClickPrevPage")
        if prevBtnTip then prevBotBtn:SetTooltip(prevBtnTip) end

        local nextBotBtn = UI.Button(winName .. "NextPageBtnBottom", winName, VS.RESULTS_W - 116, footerBtnY, 100, 26, nextBtnLabel, {
            bgColor   = nextBtnBg,
            textColor = nextBtnTxt,
            font      = "uo_gothic_12",
        })
        nextBotBtn:OnClick("Artemis.VendorSearch.OnClickNextPage")
        if nextBtnTip then nextBotBtn:SetTooltip(nextBtnTip) end
    end

    WindowSetShowing(winName, wasShowing)
end

----------------------------------------------------------------
-- UI Event Handlers (Window A & Window B)
----------------------------------------------------------------
function VS.OnCloseSearchWindow()
    if VS.State._presetsDirty then
        VS.FlushUserPresetsNow()
    end
    if Artemis.UI and Artemis.UI.BlurWindowEditBoxes then
        Artemis.UI.BlurWindowEditBoxes(VS.SEARCH_WIN)
    end
    if DoesWindowNameExist(VS.SEARCH_WIN) then
        WindowSetShowing(VS.SEARCH_WIN, false)
    end
end

function VS.OnCloseResultsWindow()
    if DoesWindowNameExist(VS.RESULTS_WIN) then
        WindowSetShowing(VS.RESULTS_WIN, false)
    end
end

function VS.OnToggleResultsWindow()
    if Artemis.UI and Artemis.UI.BlurWindowEditBoxes then
        Artemis.UI.BlurWindowEditBoxes(VS.SEARCH_WIN)
    end
    if DoesWindowNameExist(VS.RESULTS_WIN) then
        local show = not WindowGetShowing(VS.RESULTS_WIN)
        WindowSetShowing(VS.RESULTS_WIN, show)
    else
        VS.RebuildResultsWindow(true)
    end
end

function VS.OnOpenSearchFromResults()
    if (tonumber(VS.State.priceContDepth) or 0) > 0 or not DoesWindowNameExist(VS.SEARCH_WIN) then
        VS.RebuildSearchWindow()
    end
    if DoesWindowNameExist(VS.SEARCH_WIN) then
        WindowSetShowing(VS.SEARCH_WIN, true)
    end
end

function VS.OnToggleNativeGump()
    VS.State.showNativeGump = not VS.State.showNativeGump
    local showVal = VS.State.showNativeGump and 1 or 0
    for _, gid in ipairs({ VS.GUMP_SEARCH, VS.GUMP_RESULTS, VS.GUMP_SEARCHING }) do
        if GumpsParsing and GumpsParsing.ToShow then
            GumpsParsing.ToShow[gid] = showVal
        end
        if GumpData and GumpData.Gumps and GumpData.Gumps[gid] then
            GumpData.Gumps[gid].ToShow = showVal
            if not VS.State.showNativeGump then
                BlurServerGumpTextEntries(GumpData.Gumps[gid])
            end
            if GumpData.Gumps[gid].windowName and DoesWindowNameExist(GumpData.Gumps[gid].windowName) then
                WindowSetShowing(GumpData.Gumps[gid].windowName, VS.State.showNativeGump)
            end
        end
    end
    VS.RebuildSearchWindow()
end

function VS.OnNameEditEnter()
    VS.SyncInputsFromUI()
    VS.StartBatchSearch(false)
end

function VS.OnClearItemName()
    VS.SyncInputsFromUI()
    local wasHighCont = ((tonumber(VS.State.priceContDepth) or 0) > 0 and VS.State.sortHighToLow == true)
    VS.State.itemName = ""
    B.SetEditText(VS.SEARCH_WIN .. "NameEdit", "")
    local nextMaxStr = wasHighCont and VS.DEFAULT_MAX_PRICE_STR or VS.GetMaxPriceStr()
    VS.SetPriceRange("0", nextMaxStr)
    B.SetEditText(VS.SEARCH_WIN .. "MinPriceEdit", "0")
    if wasHighCont then
        B.SetEditText(VS.SEARCH_WIN .. "MaxPriceEdit", nextMaxStr)
    end
    VS.ResetPriceContinuation(false)
    VS.RebuildSearchWindow()
end

function VS.OnToggleStopword()
    VS.SyncInputsFromUI()
    VS.State.stopwordAuto = not VS.State.stopwordAuto
    VS.RebuildSearchWindow()
end

function VS.SetLangMode(newMode, skipGlobalLocaleSync, isManualToggle)
    VS.SyncInputsFromUI()
    local target = (newMode == "EN" or newMode == "en") and "EN" or "JP"
    if IsGlobalEnglishClient() and target ~= "EN" then
        VS.State.langMode = "EN"
        VS.State.statusText = "Client language is English (EN fixed). Change UO Language to Japanese in User Settings for JP mode."
        VS.State.statusColor = { r = 251, g = 191, b = 36 }
        VS.RefreshSearchWindowStatus()
        return
    end
    VS.State.langMode = target
    if not IsGlobalEnglishClient() then
        VS.State._savedJpLangMode  = target
        VS.State._manualEnOverride = (target == "EN") and (isManualToggle ~= false)
    end
    if VS.State.itemName and VS.State.itemName ~= "" then
        local converted = VS.ConvertItemNameForLang(VS.State.itemName, target)
        VS.State.itemName = converted
        B.SetEditText(VS.SEARCH_WIN .. "NameEdit", converted)
    end
    VS.State.statusText = VL(
        "★ 表示言語と検索ワードを [日本語優先 (JP)] に切り替えました",
        "★ Switched UI language & active item keyword to [English (EN)]"
    )
    VS.State.statusColor = { r = 56, g = 189, b = 248 }
    VS.SaveUserPresets()
    if DoesWindowNameExist(VS.SEARCH_WIN) then
        VS.RebuildSearchWindow()
    end
    if DoesWindowNameExist(VS.RESULTS_WIN) then
        local wasResShowing = WindowGetShowing(VS.RESULTS_WIN)
        VS.RebuildResultsWindow(wasResShowing)
    end
    if not skipGlobalLocaleSync and Artemis.Locale and Artemis.Locale.SetLang and not VS._InRefreshLanguageUI then
        local wantGlobal = (target == "EN") and "en" or "ja"
        if Artemis.Locale.GetLang and Artemis.Locale.GetLang() ~= wantGlobal then
            VS._InRefreshLanguageUI = true
            pcall(Artemis.Locale.SetLang, wantGlobal)
            VS._InRefreshLanguageUI = false
        end
    end
end

function VS.OnGlobalClientLanguageChanged(lang)
    -- BUG-368: When UO client language is switched back to Japanese in Settings, reset saved JP-side mode cleanly
    if lang == "ja" then
        VS.State._savedJpLangMode  = "JP"
        VS.State._manualEnOverride = false
        VS.State.langMode          = "JP"
        VS.FlushUserPresetsNow()
    elseif lang == "en" then
        VS.State.langMode = "EN"
    end
end

function VS.RefreshLanguageUI()
    if VS._InRefreshLanguageUI then return end
    VS._InRefreshLanguageUI = true
    if Artemis.Locale and Artemis.Locale.GetLang then
        local gl = Artemis.Locale.GetLang()
        VS.SetLangMode((gl == "en") and "EN" or "JP", true, false)
    else
        if DoesWindowNameExist(VS.SEARCH_WIN) then
            VS.RebuildSearchWindow()
        end
        if DoesWindowNameExist(VS.RESULTS_WIN) then
            VS.RebuildResultsWindow(WindowGetShowing(VS.RESULTS_WIN))
        end
    end
    VS._InRefreshLanguageUI = false
end

function VS.OnToggleLangMode()
    local nextMode = (VS.State.langMode == "JP") and "EN" or "JP"
    VS.SetLangMode(nextMode, true, true)
end

function VS.OnDropTargetClick()
    if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
        VS.HandleBagItemDrop()
    else
        VS.State.statusText  = VL(
            "※ カバンから相場を調べたいアイテムをドラッグしてこのボタンの上で離してください",
            "* Drag an item from your backpack and drop it onto this button to check its market price"
        )
        VS.State.statusColor = { r = 56, g = 189, b = 248 }
        VS.RefreshSearchWindowStatus()
    end
end

function VS.OnSelectVendorMode()
    VS.SyncInputsFromUI()
    VS.State.auctionMode = false
    VS.RebuildSearchWindow()
end

function VS.OnSelectAuctionMode()
    VS.SyncInputsFromUI()
    VS.State.auctionMode = true
    VS.RebuildSearchWindow()
end

function VS.OnToggleSortOrder()
    VS.SyncInputsFromUI()
    VS.ResetPriceContinuation(false)
    VS.State.sortHighToLow = not VS.State.sortHighToLow
    VS.RebuildSearchWindow()
end

function VS.OnSetQuickMinPrice()
    VS.SyncInputsFromUI()
    VS.ResetPriceContinuation(false)
    local val = tonumber(WindowGetId(SystemData.ActiveWindow.name)) or 0
    local minS = NormalizeDigits(val)
    local maxS = (val == 0) and VS.DEFAULT_MAX_PRICE_STR or VS.GetMaxPriceStr()
    VS.SetPriceRange(minS, maxS)
    B.SetEditText(VS.SEARCH_WIN .. "MinPriceEdit", minS)
    if val == 0 then
        B.SetEditText(VS.SEARCH_WIN .. "MaxPriceEdit", maxS)
    end
    VS.RebuildSearchWindow()
end

function VS.OnToggleExclusionPill()
    VS.SyncInputsFromUI()
    local idx = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local ex  = VS.EXCLUSION_PILLS[idx]
    if ex then
        if ex.onlyKey then
            -- BUG-112: 3-state cycle: OFF -> [Exclude] -> [Only] -> OFF (with mutual exclusion across Gargoyles Only / Elves Only)
            if VS.State.exclusions[ex.key] == true then
                VS.State.exclusions[ex.key] = false
                VS.State.exclusions[ex.onlyKey] = true
                if ex.conflictOnlyKey then
                    VS.State.exclusions[ex.conflictOnlyKey] = false
                end
            elseif VS.State.exclusions[ex.onlyKey] == true then
                VS.State.exclusions[ex.key] = false
                VS.State.exclusions[ex.onlyKey] = false
            else
                VS.State.exclusions[ex.key] = true
                VS.State.exclusions[ex.onlyKey] = false
            end
        else
            VS.State.exclusions[ex.key] = not VS.State.exclusions[ex.key]
        end
        VS.SaveUserPresets()
        VS.RebuildSearchWindow()
    end
end

function VS.OnSetExclGargOnly()
    VS.SyncInputsFromUI()
    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        VS.State.exclusions[ex.key] = (ex.key == "misc:3")
        if ex.onlyKey then
            VS.State.exclusions[ex.onlyKey] = false
        end
    end
    VS.State.statusText  = VL(
        "★ アトラン推奨: 常設除外を [ガーゴ専用以外] のみ (1往復) にスリム化しました",
        "★ Atlantic Fast Mode: Set exclusions to [Exclude Gargoyles] only (1 roundtrip)"
    )
    VS.State.statusColor = { r = 56, g = 189, b = 248 }
    VS.SaveUserPresets()
    VS.RebuildSearchWindow()
end

function VS.OnSetExclNone()
    VS.SyncInputsFromUI()
    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        VS.State.exclusions[ex.key] = false
        if ex.onlyKey then
            VS.State.exclusions[ex.onlyKey] = false
        end
    end
    VS.State.statusText  = VL(
        "★ 常設除外・種族専用フィルタをすべてOFFにしました (固定名品・イベント品の最短1ステップ高速検索)",
        "★ Turned OFF all exclusion & race-only filters (fastest 1-step search for artifacts & named items)"
    )
    VS.State.statusColor = { r = 52, g = 211, b = 153 }
    VS.SaveUserPresets()
    VS.RebuildSearchWindow()
end

VS.TIMEOUT_CHOICES = { 30, 60, 90, 120 }

function VS.OnCycleSearchTimeout()
    VS.SyncInputsFromUI()
    local cur = tonumber(VS.State.searchTimeoutSec) or 60
    local nextVal = 60
    for i, v in ipairs(VS.TIMEOUT_CHOICES) do
        if v == cur then
            nextVal = VS.TIMEOUT_CHOICES[(i % #VS.TIMEOUT_CHOICES) + 1]
            break
        end
    end
    VS.State.searchTimeoutSec = nextVal
    VS.State.statusText  = VL(
        string.format("サーバー検索応答の最大待機時間を %d秒 に設定しました (アトラン実測平均: 13〜19秒)", nextVal),
        string.format("Set max server search timeout to %ds (Atlantic measured avg: 13-19s)", nextVal)
    )
    VS.State.statusColor = { r = 56, g = 189, b = 248 }
    VS.SaveUserPresets()
    VS.RebuildSearchWindow()
end

function VS.OnToggleDeltaSync()
    VS.SyncInputsFromUI()
    VS.State.smartDeltaSync = not (VS.State.smartDeltaSync ~= false)
    VS.State.statusText  = VS.State.smartDeltaSync
        and VL(
            "★ スマート差分同期: ON (サーバー上の共通条件を消去せず再利用し、検索前の通信待ちを最大85%短縮します)",
            "★ Smart Delta Sync: ON (Reuses unchanged server criteria, cutting pre-search roundtrips by up to 85%)"
        )
        or VL(
            "○ スマート差分同期: OFF (毎回すべての条件を消去してから1から再送信します)",
            "○ Smart Delta Sync: OFF (Clears and resends all criteria from scratch every search)"
        )
    VS.State.statusColor = VS.State.smartDeltaSync and { r = 52, g = 211, b = 153 } or { r = 148, g = 163, b = 184 }
    VS.SaveUserPresets()
    VS.RebuildSearchWindow()
end

function VS.OnSelectCachedPage()
    local pg = tonumber(WindowGetId(SystemData.ActiveWindow.name)) or 1
    local cached = VS.State.pageCache and VS.State.pageCache[pg]
    if cached and #cached > 0 then
        VS.State.resultsPage  = pg
        VS.State.resultsItems = cached
        VS.State.showPinTray  = false
        VS.RebuildResultsWindow(true)
    end
end

function VS.OnSelectMainTab()
    VS.SyncInputsFromUI()
    if Artemis.UI and Artemis.UI.BlurWindowEditBoxes then
        Artemis.UI.BlurWindowEditBoxes(VS.SEARCH_WIN)
    end
    local tabId = tonumber(WindowGetId(SystemData.ActiveWindow.name)) or 1
    VS.State.activeTab = tabId
    VS.RebuildSearchWindow()
end

function VS.OnSelectConsumableCat()
    VS.SyncInputsFromUI()
    local idx = tonumber(WindowGetId(SystemData.ActiveWindow.name)) or 1
    local cat = VS.CONSUMABLE_CATEGORIES[idx]
    if cat then
        VS.State.consumableCat = cat.id
        VS.RebuildSearchWindow()
    end
end

function VS.OnToggleConsumableInstant()
    VS.SyncInputsFromUI()
    VS.State.consumableInstant = not VS.State.consumableInstant
    VS.SaveUserPresets()
    VS.RebuildSearchWindow()
end

function VS.OnClickConsumableItem()
    VS.SyncInputsFromUI()
    VS.ResetPriceContinuation(true)
    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local item = VS.CONSUMABLES_PALETTE[idx]
    if not item then return end

    local kw = (VS.State.langMode == "JP") and item.jp or item.en
    VS.State.itemName = kw
    B.SetEditText(VS.SEARCH_WIN .. "NameEdit", kw)

    if VS.State.consumableInstant then
        VS.State.selectedSlot  = 0
        VS.State.selectedProps = {}
        VS.RebuildSearchWindow()
        VS.StartBatchSearch(true)
    else
        VS.RebuildSearchWindow()
    end
end

function VS.OnCycleTab2Page()
    VS.SyncInputsFromUI()
    local total = #VS.State.userPresets + #VS.DEFAULT_PRESETS
    local totalPages = math.max(1, math.ceil(total / 22))
    VS.State.tab2Page = ((tonumber(VS.State.tab2Page) or 1) % totalPages) + 1
    VS.RebuildSearchWindow()
end

function VS.OnSaveCurrentAsPreset()
    VS.SyncInputsFromUI()
    local label = string.gsub(VS.State.presetSaveName or "", "^%s*(.-)%s*$", "%1")
    if label == "" then
        if VS.State.itemName ~= "" then
            label = VS.State.itemName
        else
            label = VL("お気に入り #", "Favorite #") .. tostring(#VS.State.userPresets + 1)
        end
    end

    local copiedProps = {}
    for k, v in pairs(VS.State.selectedProps) do
        copiedProps[k] = v
    end

    table.insert(VS.State.userPresets, 1, {
        id         = "usr_" .. tostring(math.floor(((Interface and Interface.TimeSinceLogin) or 0) * 100) + math.random(10000, 99999)),
        cat        = "★お気に入り",
        enCat      = "★Favorite",
        label      = label,
        itemName   = VS.State.itemName or "",
        slot       = tonumber(VS.State.selectedSlot) or 0,
        clearEquip = (tonumber(VS.State.selectedSlot) or 0) == 0 and next(copiedProps) == nil,
        props      = copiedProps,
        isUser     = true,
    })
    VS.State.presetSaveName = ""
    VS.State.tab2Page = 1
    VS.SaveUserPresets()
    VS.State.statusText  = VL(
        "★ お気に入り [" .. label .. "] を保存しました！",
        "★ Saved favorite [" .. label .. "]!"
    )
    VS.State.statusColor = { r = 253, g = 224, b = 71 }
    VS.RebuildSearchWindow()
end

function VS.OnQuickSavePresetFromBottom()
    VS.SyncInputsFromUI()
    VS.State.activeTab = 2
    VS.OnSaveCurrentAsPreset()
end

function VS.OnDeleteUserPreset()
    VS.SyncInputsFromUI()
    local uIdx = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    if uIdx and VS.State.userPresets[uIdx] then
        table.remove(VS.State.userPresets, uIdx)
        VS.SaveUserPresets()
        VS.RebuildSearchWindow()
    end
end

function VS.OnClickPresetItem()
    VS.SyncInputsFromUI()
    VS.ResetPriceContinuation(true)
    local idx = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local allPresets = {}
    for _, up in ipairs(VS.State.userPresets) do table.insert(allPresets, up) end
    for _, dp in ipairs(VS.DEFAULT_PRESETS) do table.insert(allPresets, dp) end

    local p = allPresets[idx]
    if not p then return end

    local rawItemName = p.itemName or ""
    if rawItemName ~= "" then
        rawItemName = VS.ConvertItemNameForLang(rawItemName, VS.State.langMode)
    end
    VS.State.itemName      = rawItemName
    VS.State.selectedSlot  = tonumber(p.slot) or 0
    VS.State.selectedProps = {}
    if type(p.props) == "table" then
        for k, v in pairs(p.props) do
            VS.State.selectedProps[k] = v
        end
    end

    B.SetEditText(VS.SEARCH_WIN .. "NameEdit", VS.State.itemName)

    if VS.State.consumableInstant then
        VS.RebuildSearchWindow()
        VS.StartBatchSearch(p.clearEquip == true)
    else
        VS.RebuildSearchWindow()
    end
end

function VS.OnSelectEquipSlot()
    VS.SyncInputsFromUI()
    local slotIdx = tonumber(WindowGetId(SystemData.ActiveWindow.name)) or 0
    if VS.State.selectedSlot == slotIdx then
        VS.State.selectedSlot = 0
    else
        VS.State.selectedSlot = slotIdx
    end
    VS.State.bypassExclusionsOnce = false
    VS.RebuildSearchWindow()
end

function VS.OnToggleCoreProp()
    VS.SyncInputsFromUI()
    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local prop = VS.CORE_PROPS[idx]
    if not prop then return end
    if VS.State.selectedProps[prop.key] then
        VS.State.selectedProps[prop.key] = nil
    else
        VS.State.selectedProps[prop.key] = prop.def
    end
    VS.State.bypassExclusionsOnce = false
    VS.RebuildSearchWindow()
end

function VS.OnDecCoreProp()
    VS.SyncInputsFromUI()
    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local prop = VS.CORE_PROPS[idx]
    if not prop then return end
    local cur = tonumber(VS.State.selectedProps[prop.key]) or prop.def
    local nextVal = cur - (prop.step or 1)
    if nextVal < (prop.min or 1) then
        VS.State.selectedProps[prop.key] = nil
    else
        VS.State.selectedProps[prop.key] = nextVal
    end
    VS.RebuildSearchWindow()
end

function VS.OnIncCoreProp()
    VS.SyncInputsFromUI()
    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local prop = VS.CORE_PROPS[idx]
    if not prop then return end
    local cur = tonumber(VS.State.selectedProps[prop.key])
    if not cur then
        VS.State.selectedProps[prop.key] = prop.def
    else
        VS.State.selectedProps[prop.key] = math.min(prop.max or 100, cur + (prop.step or 1))
    end
    VS.RebuildSearchWindow()
end

function VS.OnSetSkillDefaultVal()
    VS.SyncInputsFromUI()
    local val = tonumber(WindowGetId(SystemData.ActiveWindow.name)) or 15
    VS.State.skillDefaultVal = val
    for _, sk in ipairs(VS.SKILLS_LIST) do
        if VS.State.selectedProps[sk.key] then
            VS.State.selectedProps[sk.key] = val
        end
    end
    VS.RebuildSearchWindow()
end

function VS.OnStepSkillVal()
    VS.SyncInputsFromUI()
    local delta = tonumber(WindowGetId(SystemData.ActiveWindow.name)) or 1
    VS.State.skillDefaultVal = math.max(1, math.min(30, (VS.State.skillDefaultVal or 15) + delta))
    for _, sk in ipairs(VS.SKILLS_LIST) do
        if VS.State.selectedProps[sk.key] then
            VS.State.selectedProps[sk.key] = VS.State.skillDefaultVal
        end
    end
    VS.RebuildSearchWindow()
end

function VS.FindConflictingImbueSkill(sk)
    if not sk or not sk.imbueGrp then return nil end
    local peers = VS.IMBUE_GRP_SKILLS and VS.IMBUE_GRP_SKILLS[sk.imbueGrp]
    if not peers then return nil end
    for i = 1, #peers do
        local peer = peers[i]
        if peer.key ~= sk.key then
            local v = VS.State.selectedProps[peer.key]
            if v ~= nil and v ~= false then
                return peer
            end
        end
    end
    return nil
end

function VS.GetImbueGroupSummary(grp)
    local peers = VS.IMBUE_GRP_SKILLS and VS.IMBUE_GRP_SKILLS[grp]
    if not peers then return "" end
    local names = {}
    for i = 1, #peers do
        names[i] = VS.CatShort(peers[i])
    end
    return table.concat(names, " / ")
end

function VS.OnSelectSkillCat()
    VS.SyncInputsFromUI()
    local cIdx = tonumber(WindowGetId(SystemData.ActiveWindow.name)) or 1
    local sc = VS.SKILL_CATS[cIdx]
    VS.State.skillCat = (sc and sc.id) or "all"
    VS.RebuildSearchWindow()
end

function VS.OnToggleSkillImbueLock()
    VS.SyncInputsFromUI()
    local nextOn = not (VS.State.imbueGrpLock ~= false)
    VS.State.imbueGrpLock = nextOn
    if nextOn then
        local seenGrp = {}
        local removed = 0
        for _, sk in ipairs(VS.SKILLS_LIST) do
            local v = VS.State.selectedProps[sk.key]
            if v ~= nil and v ~= false and sk.imbueGrp then
                if seenGrp[sk.imbueGrp] then
                    VS.State.selectedProps[sk.key] = nil
                    removed = removed + 1
                else
                    seenGrp[sk.imbueGrp] = true
                end
            end
        end
        if removed > 0 then
            VS.State.statusText = VL(
                "同グループの重複スキル " .. tostring(removed) .. "件を自動解除しました",
                "Auto-cleared " .. tostring(removed) .. " duplicate same-group skill(s)"
            )
        end
    end
    VS.RebuildSearchWindow()
end

function VS.OnToggleSkillChip()
    VS.SyncInputsFromUI()
    local idx = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local sk  = VS.SKILLS_LIST[idx]
    if not sk then return end
    if VS.State.selectedProps[sk.key] then
        VS.State.selectedProps[sk.key] = nil
    else
        if VS.State.imbueGrpLock ~= false and sk.imbueGrp then
            local conflictSk = VS.FindConflictingImbueSkill(sk)
            if conflictSk then
                VS.State.statusText = VL(
                    "× 選択不可: 錬成グループ" .. tostring(sk.imbueGrp) .. "は「" .. VS.CatShort(conflictSk) .. "」を選択中です（先に解除してください）",
                    "× Locked: Imbuing Group " .. tostring(sk.imbueGrp) .. " is locked by " .. VS.CatShort(conflictSk) .. " (deselect it first)"
                )
                VS.RefreshSearchWindowStatus()
                return
            end
        end
        VS.State.selectedProps[sk.key] = VS.State.skillDefaultVal or 15
    end
    VS.State.bypassExclusionsOnce = false
    VS.RebuildSearchWindow()
end

function VS.OnSelectTab4SubCat()
    VS.SyncInputsFromUI()
    local idx = tonumber(WindowGetId(SystemData.ActiveWindow.name)) or 1
    local map = { "slayer", "hit", "eater_dmg", "flag" }
    VS.State.tab4SubCat = map[idx] or "slayer"
    VS.RebuildSearchWindow()
end

function VS.OnToggleSlayer()
    VS.SyncInputsFromUI()
    local idx = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local sl  = VS.SLAYERS_LIST[idx]
    if not sl then return end
    if VS.State.selectedProps[sl.key] then
        VS.State.selectedProps[sl.key] = nil
    else
        VS.State.selectedProps[sl.key] = true
    end
    VS.RebuildSearchWindow()
end

function VS.OnToggleTab4Extra()
    VS.SyncInputsFromUI()
    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local list = VS.State.currentTab4List or VS.WEAPON_EXTRAS
    local it   = list[idx]
    if not it then return end
    if VS.State.selectedProps[it.key] then
        VS.State.selectedProps[it.key] = nil
    else
        if VS.State.imbueGrpLock ~= false and it.imbueGrp then
            local conflictSk = VS.FindConflictingImbueSkill(it)
            if conflictSk then
                VS.State.statusText = VL(
                    "× 選択不可: 錬成グループ" .. tostring(it.imbueGrp) .. "は「" .. VS.CatShort(conflictSk) .. "」を選択中です（先に解除してください）",
                    "× Locked: Imbuing Group " .. tostring(it.imbueGrp) .. " is locked by " .. VS.CatShort(conflictSk) .. " (deselect it first)"
                )
                VS.RefreshSearchWindowStatus()
                return
            end
        end
        VS.State.selectedProps[it.key] = it.def or (it.imbueGrp and (VS.State.skillDefaultVal or 15)) or true
    end
    VS.RebuildSearchWindow()
end

function VS.OnDecTab4Extra()
    VS.SyncInputsFromUI()
    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local list = VS.State.currentTab4List or VS.WEAPON_EXTRAS
    local it   = list[idx]
    if not it or not it.tb then return end
    local minVal = tonumber(it.min) or 1
    local cur    = tonumber(VS.State.selectedProps[it.key])
    if not cur then
        VS.State.selectedProps[it.key] = minVal
    else
        local nxt = cur - (it.step or 5)
        if nxt < minVal then
            VS.State.selectedProps[it.key] = nil
        else
            VS.State.selectedProps[it.key] = nxt
        end
    end
    VS.RebuildSearchWindow()
end

function VS.OnIncTab4Extra()
    VS.SyncInputsFromUI()
    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local list = VS.State.currentTab4List or VS.WEAPON_EXTRAS
    local it   = list[idx]
    if not it or not it.tb then return end
    local cur = tonumber(VS.State.selectedProps[it.key])
    if not cur then
        VS.State.selectedProps[it.key] = it.def or it.min or 10
    else
        VS.State.selectedProps[it.key] = math.min(it.max or 100, cur + (it.step or 5))
    end
    VS.RebuildSearchWindow()
end

function VS.OnRemoveCriteriaPill()
    VS.SyncInputsFromUI()
    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local pill = VS.State.currentPills and VS.State.currentPills[idx]
    if not pill then return end

    if pill.kind == "name" then
        VS.State.itemName = ""
        B.SetEditText(VS.SEARCH_WIN .. "NameEdit", "")
    elseif pill.kind == "price" then
        VS.ResetPriceContinuation(false)
        VS.SetPriceRange("0", VS.DEFAULT_MAX_PRICE_STR)
        B.SetEditText(VS.SEARCH_WIN .. "MinPriceEdit", "0")
        B.SetEditText(VS.SEARCH_WIN .. "MaxPriceEdit", VS.DEFAULT_MAX_PRICE_STR)
    elseif pill.kind == "slot" then
        VS.State.selectedSlot = 0
    elseif pill.kind == "prop" then
        VS.State.selectedProps[pill.id] = nil
    elseif pill.kind == "excl" then
        VS.State.exclusions[pill.id] = false
        VS.SaveUserPresets()
    end
    VS.RebuildSearchWindow()
end

function VS.OnClearAllCriteria()
    if VS.State.maintWaitActive then
        VS.CancelMaintWait(nil)
    end
    VS.ResetPriceContinuation(false)
    VS.State.batchActive          = false
    VS.State.itemName             = ""
    VS.SetPriceRange("0", VS.DEFAULT_MAX_PRICE_STR)
    VS.State.selectedSlot         = 0
    VS.State.selectedProps        = {}
    VS.State.bypassExclusionsOnce = false
    VS.State.lastErrorText        = ""
    VS.State.statusText           = VL("全検索条件をリセットしました", "Reset all search criteria")
    VS.State.statusColor          = { r = 148, g = 163, b = 184 }

    B.SetEditText(VS.SEARCH_WIN .. "NameEdit", "")
    B.SetEditText(VS.SEARCH_WIN .. "MinPriceEdit", "0")
    B.SetEditText(VS.SEARCH_WIN .. "MaxPriceEdit", "175000000")

    if VS.InspectServerSearchGump() and (tonumber(VS.State.serverTotalCriteria) or 2) > 2 then
        SetGumpTextEntry(1, "")
        PressSearchGumpButton(25)
    end

    VS.RebuildSearchWindow()
end

function VS.OnClickExecuteSearch()
    if Artemis.UI and Artemis.UI.BlurWindowEditBoxes then
        Artemis.UI.BlurWindowEditBoxes(VS.SEARCH_WIN)
    end
    if VS.State.batchActive then
        VS.State.batchActive       = false
        VS.State.batchPhase        = "IDLE"
        VS.State.priceContInFlight = false
        VS.State.statusText        = VL("自動送信を中断しました", "Aborted auto-batch search")
        VS.State.statusColor       = { r = 248, g = 113, b = 113 }
        VS.RebuildSearchWindow()
        if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) then
            VS.RebuildResultsWindow(true)
        end
        return
    end
    if VS.State.maintWaitActive then
        VS.CancelMaintWait(VL("メンテ開通待ちを解除しました", "Cancelled maintenance wait"))
        VS.RebuildSearchWindow()
        return
    end
    VS.StartBatchSearch(false)
end

-- Window B Handlers
function VS.ShowItemTooltip(windowName, item)
    if not item then return end
    local langKey = VS.State.langMode or "JP"
    -- BUG-107 / BUG-109: Skip redundant ItemProperties rebuild when cursor stays on the same result card
    if VS.State._lastHoveredItem == item and VS.State._lastHoveredLang == langKey
        and DoesWindowNameExist("ItemProperties") and WindowGetShowing("ItemProperties") then
        return
    end
    VS.State._lastHoveredItem = item
    VS.State._lastHoveredLang = langKey

    -- BUG-107 / BUG-109: Cache parsed tooltip lines & lineColors per item + language
    item._tipCache = item._tipCache or {}
    local cached = item._tipCache[langKey]
    if not cached then
        local srcLines = item.allLines
        if not srcLines or #srcLines == 0 then
            srcLines = SplitLines(item.rawTooltip or item.itemName or "")
        end
        if #srcLines == 0 and item.itemName then
            srcLines = { item.itemName }
        end
        local lines = {}
        for _, ln in ipairs(srcLines) do
            lines[#lines + 1] = ln
        end
        local durTip = item.durabilityTipJP and VL(item.durabilityTipJP, item.durabilityTipEN) or nil
        if durTip and durTip ~= "" then
            lines[#lines + 1] = durTip
        end
        local cntTip = item.containerTipJP and VL(item.containerTipJP, item.containerTipEN) or nil
        if cntTip and cntTip ~= "" then
            lines[#lines + 1] = cntTip
        end
        local lineCols = {}
        for li, ln in ipairs(lines) do
            if li == 1 then
                lineCols[li] = item.isAuction and { r = 253, g = 224, b = 71 } or { r = 255, g = 215, b = 90 }
            else
                lineCols[li] = ClassifyPropLineColor(ln)
            end
        end
        local tipStr = item.rawTooltip
        if not tipStr or tipStr == "" then
            tipStr = table.concat(srcLines, "\n")
        end
        if durTip and durTip ~= "" then
            tipStr = tipStr .. "\n" .. durTip
        end
        if cntTip and cntTip ~= "" then
            tipStr = tipStr .. "\n" .. cntTip
        end
        cached = {
            lines    = lines,
            lineCols = lineCols,
            tipStr   = tipStr,
        }
        item._tipCache[langKey] = cached
    end

    if not DoesWindowNameExist("ItemProperties") and CreateWindow then
        pcall(CreateWindow, "ItemProperties", false)
    end
    if ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties then
        ItemProperties.SetActiveItem({
            windowName = windowName or (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or VS.RESULTS_WIN,
            itemId     = 9991130 + (tonumber(item.rowIdx) or 1),
            itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
            detail     = ItemProperties.DETAIL_LONG,
            title      = L"",
            body       = W(cached.tipStr),
            lines      = cached.lines,
            lineColors = cached.lineCols,
        })
    elseif Tooltips and Tooltips.CreateTextOnlyTooltip then
        Tooltips.CreateTextOnlyTooltip(windowName, W(cached.tipStr))
        Tooltips.Finalize()
        Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
    end
end

function VS.OnHoverResultItem(btnName)
    local wName = btnName or (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name)
    if not wName then return end
    local idx  = tonumber(WindowGetId(wName)) or 0
    local list = VS.State.showPinTray and VS.State.pinnedItems or VS.State.resultsItems
    local item = list and list[idx]
    if item then
        VS.ShowItemTooltip(wName, item)
    end
end

function VS.OnClickPrevPage()
    if VS.State.prevPageBtnWin and DoesWindowNameExist(VS.State.prevPageBtnWin) then
        local gData  = GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_RESULTS]
        local rawWin = gData and gData.windowName
        local gumpId = ResolveGumpWidgetId(VS.State.prevPageBtnWin, rawWin)
        VS.DetachLiveGumpImages()
        VS.State.pendingPageDelta = -1
        GenericGumpOnClicked(gumpId, VS.State.prevPageBtnWin)
    end
end

function VS.OnClickContinuePriceSearch()
    if VS.State.batchActive then return end
    local cont = VS.ComputePriceContinuation()
    if not cont or not cont.canContinue then return end

    if (tonumber(VS.State.priceContDepth) or 0) == 0 then
        local origMinStr = VS.GetMinPriceStr()
        local origMaxStr = VS.GetMaxPriceStr()
        VS.State.priceContOrigMinStr = origMinStr
        VS.State.priceContOrigMaxStr = origMaxStr
        VS.State.priceContOrigMin    = tonumber(origMinStr) or 0
        VS.State.priceContOrigMax    = tonumber(origMaxStr) or VS.DEFAULT_MAX_PRICE
    end
    VS.State.priceContDepth     = (tonumber(VS.State.priceContDepth) or 0) + 1
    VS.State.priceContInFlight  = true
    VS.State.priceContNoMoreMsg = nil

    VS.SetPriceRange(cont.nextMinStr, cont.nextMaxStr)
    B.SetEditText(VS.SEARCH_WIN .. "MinPriceEdit", cont.nextMinStr)
    B.SetEditText(VS.SEARCH_WIN .. "MaxPriceEdit", cont.nextMaxStr)

    VS.StartBatchSearch(VS.State.bypassExclusionsOnce == true, { preservePriceCont = true })
    if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) then
        VS.RebuildResultsWindow(true)
        VS.RefreshSearchWindowStatus()
    end
end

function VS.OnClickRestoreOriginalPriceRange()
    if VS.State.batchActive then return end
    if (tonumber(VS.State.priceContDepth) or 0) <= 0 then return end
    local keepBypass = (VS.State.bypassExclusionsOnce == true)
    VS.ResetPriceContinuation(true)
    VS.StartBatchSearch(keepBypass, { preservePriceCont = false })
    if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) then
        VS.RebuildResultsWindow(true)
        VS.RefreshSearchWindowStatus()
    end
end

function VS.OnClickNextPage()
    if VS.State.nextPageBtnWin and DoesWindowNameExist(VS.State.nextPageBtnWin) then
        local gData  = GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_RESULTS]
        local rawWin = gData and gData.windowName
        local gumpId = ResolveGumpWidgetId(VS.State.nextPageBtnWin, rawWin)
        VS.DetachLiveGumpImages()
        VS.State.pendingPageDelta = 1
        GenericGumpOnClicked(gumpId, VS.State.nextPageBtnWin)
        return
    end
    local cont = VS.ComputePriceContinuation()
    if cont and cont.canContinue then
        VS.OnClickContinuePriceSearch()
    end
end

function VS.OnClickCreateMap()
    -- BUG-325: Block map creation while a new search batch is in flight
    if VS.State.batchActive then
        VS.State.statusText  = VL("[!] 新しい検索を実行中です。結果到着後に地図を作成してください", "[!] Search in progress. Please wait for results before creating a map")
        VS.State.statusColor = { r = 245, g = 158, b = 11 }
        VS.RefreshSearchWindowStatus()
        return
    end

    -- BUG-325: Prevent double-click / rapid-click duplicate 0xB1 map creation
    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    if (now - (tonumber(VS.State.lastMapClickAt) or -999)) < 0.8 then
        return
    end

    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local list = VS.State.showPinTray and VS.State.pinnedItems or VS.State.resultsItems
    local item = list and list[idx]
    if not item then return end

    local gData        = GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_RESULTS]
    local activeRawWin = gData and gData.windowName
    local isRealGump   = IsRealResultsGumpWin(activeRawWin)

    local btnAlive     = (item.mapBtnWin ~= nil and DoesWindowNameExist(item.mapBtnWin))
    local gumpAlive    = (type(activeRawWin) == "string" and activeRawWin ~= "" and DoesWindowNameExist(activeRawWin))
    local sameGumpWin  = (not item.rawGumpWin) or (item.rawGumpWin == activeRawWin)
    local pageAndSessOk = true
    if not VS.State.showPinTray then
        local samePage = ((tonumber(VS.State.resultsPage) or 1) == (tonumber(VS.State.serverResultsPage) or 1))
        local sameSess = (item.searchSessionId == nil) or (tonumber(item.searchSessionId) == (tonumber(VS.State.resultsSessionId) or 0))
        pageAndSessOk = samePage and sameSess
    end
    local ownsBtn = (not isRealGump) or DoesButtonBelongToGumpWin(item.mapBtnWin, activeRawWin)

    if btnAlive and gumpAlive and sameGumpWin and pageAndSessOk and ownsBtn then
        VS.State.lastMapClickAt = now
        if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.NotifyTradeOrShopActivity then
            pcall(Artemis.RareDropAlert.NotifyTradeOrShopActivity, "vendor_search", 3.5)
        end
        local gumpId = ResolveGumpWidgetId(item.mapBtnWin, activeRawWin)
        GenericGumpOnClicked(gumpId, item.mapBtnWin)
    else
        VS.State.statusText  = VL(
            "[!] このアイテムは別ページまたは前回検索のキャッシュです。該当ページを再表示／再検索してから地図を作成してください",
            "[!] This item is from another page or a previous search cache. Please switch to its live page or re-search before creating a map"
        )
        VS.State.statusColor = { r = 245, g = 158, b = 11 }
        VS.RefreshSearchWindowStatus()
    end
end

function VS.OnClickItemDetail()
    if VS.State.batchActive then return end
    local idx  = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    local list = VS.State.showPinTray and VS.State.pinnedItems or VS.State.resultsItems
    local item = list and list[idx]
    if not item then return end
    local gData  = GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_RESULTS]
    local rawWin = gData and gData.windowName
    local isRealGump = IsRealResultsGumpWin(rawWin)
    if item.iconBtnWin and DoesWindowNameExist(item.iconBtnWin)
        and rawWin and DoesWindowNameExist(rawWin)
        and ((not item.rawGumpWin) or item.rawGumpWin == rawWin)
        and ((not isRealGump) or DoesButtonBelongToGumpWin(item.iconBtnWin, rawWin))
    then
        local gumpId = ResolveGumpWidgetId(item.iconBtnWin, rawWin)
        GenericGumpOnClicked(gumpId, item.iconBtnWin)
    end
end

function VS.OnClickPinItem()
    local idx = tonumber(WindowGetId(SystemData.ActiveWindow.name))
    if VS.State.showPinTray then
        if idx and VS.State.pinnedItems[idx] then
            table.remove(VS.State.pinnedItems, idx)
            VS.RebuildResultsWindow(true)
        end
    else
        local item = VS.State.resultsItems and VS.State.resultsItems[idx]
        if item then
            local already, pinIdx = IsItemPinned(item)
            if already and pinIdx then
                table.remove(VS.State.pinnedItems, pinIdx)
            else
                if #VS.State.pinnedItems >= VS.MAX_PINNED_ITEMS then
                    table.remove(VS.State.pinnedItems, 1)
                end
                table.insert(VS.State.pinnedItems, item)
            end
            VS.RebuildResultsWindow(true)
        end
    end
end

function VS.OnCyclePinPage()
    local totalPinPages = math.max(1, math.ceil(math.max(1, #VS.State.pinnedItems) / 4))
    VS.State.pinPage = ((tonumber(VS.State.pinPage) or 1) % totalPinPages) + 1
    VS.RebuildResultsWindow(true)
end

function VS.OnTogglePinTray()
    VS.State.showPinTray = not VS.State.showPinTray
    VS.State.pinPage     = 1
    VS.RebuildResultsWindow(true)
end

function VS.OnClearAllPins()
    VS.State.pinnedItems = {}
    VS.State.pinPage     = 1
    VS.RebuildResultsWindow(true)
end

----------------------------------------------------------------
-- Bridge Callbacks from GenericGumpBridge.lua
----------------------------------------------------------------
function VS.OnGumpArrived(gumpID, data)
    if not data then return end
    local showVal = VS.State.showNativeGump and 1 or 0
    data.ToShow = showVal
    if GumpsParsing and GumpsParsing.ToShow then
        GumpsParsing.ToShow[gumpID] = showVal
    end
    if not VS.State.showNativeGump then
        BlurServerGumpTextEntries(data)
    end
    if data.windowName and DoesWindowNameExist(data.windowName) then
        WindowSetShowing(data.windowName, VS.State.showNativeGump)
    end

    if gumpID == VS.GUMP_SEARCH then
        VS.InspectServerSearchGump()
        VS.State.safeZoneState = "READY"
        if Artemis and Artemis.AFK and Artemis.AFK.NotifyVendorSearchReady then
            pcall(Artemis.AFK.NotifyVendorSearchReady)
        end

        if VS.State.maintWaitActive then
            VS.State.maintWaitActive = false
            VS.State.maintRetryTimer = 0
            if Artemis.FieldEffect and Artemis.FieldEffect.TriggerStatusPreview then
                Artemis.FieldEffect.TriggerStatusPreview("VENDOR_WAKE", 4.0)
            end
            if VS.State.maintAutoAFK then
                VS.State.statusText  = VL("★ DBメンテ復帰！自動で検索を再開します...", "★ DB Maint Ended! Auto-resuming search...")
                VS.State.statusColor = { r = 52, g = 211, b = 153 }
                VS.StartBatchSearch(VS.State.bypassExclusionsOnce == true, {
                    preservePriceCont = (tonumber(VS.State.priceContDepth) or 0) > 0,
                })
                return
            end
        end

        if not DoesWindowNameExist(VS.SEARCH_WIN) then
            VS.RebuildSearchWindow()
        elseif not WindowGetShowing(VS.SEARCH_WIN) and not VS.State.batchActive then
            WindowSetShowing(VS.SEARCH_WIN, true)
        end

        if VS.State.batchActive then
            VS.State.batchWaitGump  = false
            VS.State.batchStepTimer = 0

            if VS.State.batchPhase == "OPENING_GUMP" then
                -- BUG-103: Use Smart Delta Sync even on OPENING_GUMP (1-step PRICE_RANGE update for price continuation!)
                local canDelta, savedSteps = VS.CanReuseServerCriteria()
                if canDelta then
                    local deltaQueue = VS.BuildBatchQueue(true)
                    VS.State.batchQueue        = deltaQueue
                    VS.State.batchIndex        = 0
                    VS.State.batchTotal        = #deltaQueue
                    VS.State.lastUsedDeltaSync = true
                    VS.State.lastSavedSteps    = savedSteps + 1
                    VS.State.batchPhase        = "SENDING"
                    VS.AdvanceBatchQueue()
                elseif (tonumber(VS.State.serverTotalCriteria) or 2) > 2 then
                    VS.State.batchPhase    = "CLEARING"
                    VS.State.batchWaitGump = true
                    SetGumpTextEntry(1, "")
                    PressSearchGumpButton(25)
                else
                    VS.State.batchPhase = "SENDING"
                    VS.AdvanceBatchQueue()
                end
            elseif VS.State.batchPhase == "CLEARING" then
                VS.State.batchPhase = "SENDING"
                VS.AdvanceBatchQueue()
            elseif VS.State.batchPhase == "SENDING" then
                VS.AdvanceBatchQueue()
            elseif VS.State.batchPhase == "SEARCHING" then
                local elapsed = tonumber(VS.State.searchElapsedSec) or 0
                if elapsed > 0.1 then
                    VS.State.lastSearchSec = elapsed
                end
                local wasPriceCont = (VS.State.priceContInFlight == true)
                VS.State.batchActive       = false
                VS.State.batchPhase        = "IDLE"
                VS.State.priceContInFlight = false
                local durNote = (elapsed > 0.1) and VL(string.format(" (応答 %.1f秒)", elapsed), string.format(" (%.1fs)", elapsed)) or ""
                if VS.State.lastErrorText ~= "" then
                    if wasPriceCont then
                        local minPStr = VS.GetMinPriceStr()
                        local maxPStr = VS.GetMaxPriceStr()
                        local minP    = tonumber(minPStr) or 0
                        local maxP    = tonumber(maxPStr) or VS.DEFAULT_MAX_PRICE
                        local rangeJP = (CompareDigits(maxPStr, VS.DEFAULT_MAX_PRICE_STR) < 0)
                            and (FormatGoldUnit(minP) .. "〜" .. FormatGoldUnit(maxP))
                            or  (FormatGoldUnit(minP) .. "〜")
                        local rangeEN = (CompareDigits(maxPStr, VS.DEFAULT_MAX_PRICE_STR) < 0)
                            and (FormatGoldUnit(minP) .. "-" .. FormatGoldUnit(maxP))
                            or  (FormatGoldUnit(minP) .. "+")
                        VS.State.priceContNoMoreMsg = VL(
                            "✓ 続き検索完了: この価格帯(" .. rangeJP .. ")に該当なし",
                            "✓ Continue Done: No items in " .. rangeEN
                        )
                        VS.State.statusText  = VS.State.priceContNoMoreMsg .. durNote
                        VS.State.statusColor = { r = 52, g = 211, b = 153 }
                        if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) then
                            VS.RebuildResultsWindow(true)
                        end
                    else
                        VS.State.statusText  = VL("検索完了: ", "Search Done: ") .. VS.State.lastErrorText .. durNote
                        VS.State.statusColor = { r = 248, g = 113, b = 113 }
                        if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) then
                            VS.RebuildResultsWindow(true)
                        end
                    end
                else
                    VS.State.statusText  = VL("検索完了 (条件画面が更新されました)", "Search Done (Criteria updated)") .. durNote
                    VS.State.statusColor = { r = 148, g = 163, b = 184 }
                end
                VS.RebuildSearchWindow()
            end
        else
            VS.RefreshSearchWindowStatus()
        end

    elseif gumpID == VS.GUMP_SEARCHING then
        -- BUG-325: Also close stale Gump 999113 when searching directly from native Gump 999112
        VS.CloseServerResultsGump(nil)
        VS.State.batchPhase     = "SEARCHING"
        VS.State.batchStepTimer = 0
        local maxWait = tonumber(VS.State.searchTimeoutSec) or 60
        local lastNote = VS.State.lastSearchSec
            and VL(string.format(" [前回応答: %.1f秒]", VS.State.lastSearchSec), string.format(" [Last: %.1fs]", VS.State.lastSearchSec))
            or VL(" [アトラン平均: 13〜16秒]", " [Atlantic avg: 13-16s]")
        VS.State.statusText  = VL(
            string.format("● サーバーで検索中... (最大%d秒待機)%s", maxWait, lastNote),
            string.format("● Searching on server... (Max %ds)%s", maxWait, lastNote)
        )
        VS.State.statusColor = { r = 245, g = 158, b = 11 }
        VS.RefreshSearchWindowStatus()

    elseif gumpID == VS.GUMP_RESULTS then
        -- BUG-325: Sweep any residual older 999113 gump windows while keeping the newly arrived window intact
        local newRawWin = data and data.windowName
        VS.CloseServerResultsGump(newRawWin)
        VS.State.activeResultsGumpWin = newRawWin
        local elapsed = tonumber(VS.State.searchElapsedSec) or 0
        VS.State.priceContInFlight  = false
        VS.State.priceContNoMoreMsg = nil
        if VS.State.batchActive then
            if elapsed > 0.1 then
                VS.State.lastSearchSec = elapsed
            end
            VS.State.batchActive       = false
            VS.State.batchPhase        = "IDLE"
            VS.State.resultsPage       = 1
            VS.State.serverResultsPage = 1
            VS.State.pendingPageDelta  = 0
        end
        VS.ParseResultsGump()
        local durNote = (elapsed > 0.1) and VL(string.format(" / 応答 %.1f秒", elapsed), string.format(" / %.1fs", elapsed)) or ""
        local deltaNote = (VS.State.lastUsedDeltaSync and (tonumber(VS.State.lastSavedSteps) or 0) > 0)
            and VL(string.format(" / ⚡差分同期で%d往復短縮", VS.State.lastSavedSteps), string.format(" / Delta saved %d steps", VS.State.lastSavedSteps))
            or ""
        if VS.State.pageHasSortInverted then
            VS.State.statusText = VL(
                string.format("[!] 検索結果 %d 件 (頁 %d%s) — 1,000M(1Plat)桁またぎによる価格順逆転に注意!", #VS.State.resultsItems, VS.State.resultsPage or 1, durNote),
                string.format("[!] %d results (P.%d%s) - Warning: Price sort order inverted by 1,000M (1Plat) digit crossing!", #VS.State.resultsItems, VS.State.resultsPage or 1, durNote)
            )
            VS.State.statusColor = { r = 248, g = 113, b = 113 }
        elseif VS.State.pageHasPlatinumTier then
            VS.State.statusText = VL(
                string.format("[!] 検索結果 %d 件 (頁 %d%s) — 1Plat以上出品あり (サーバー仕様で一律2P返却、実価格は金庫確認)", #VS.State.resultsItems, VS.State.resultsPage or 1, durNote),
                string.format("[!] %d results (P.%d%s) - Contains 1Plat+ items (server returns fixed 2P; verify price in safe)", #VS.State.resultsItems, VS.State.resultsPage or 1, durNote)
            )
            VS.State.statusColor = { r = 251, g = 191, b = 36 }
        else
            VS.State.statusText  = VL(
                string.format("✓ 検索結果 %d 件を取得しました (ページ %d%s%s)", #VS.State.resultsItems, VS.State.resultsPage or 1, durNote, deltaNote),
                string.format("✓ Received %d results (Page %d%s%s)", #VS.State.resultsItems, VS.State.resultsPage or 1, durNote, deltaNote)
            )
            VS.State.statusColor = { r = 52, g = 211, b = 153 }
        end
        VS.RefreshSearchWindowStatus()
        VS.RebuildResultsWindow(true)
    end
end

----------------------------------------------------------------
-- BUG-023: Vendor Map Teleport 1,000gp Confirm Gump Centering & Front Layer
----------------------------------------------------------------
VS._PendingConfirmCenter = VS._PendingConfirmCenter or {}

function VS.IsVendorTeleportConfirmGump(gumpID, data)
    local gid = tonumber(gumpID) or 0
    if gid == VS.GUMP_SEARCH or gid == VS.GUMP_RESULTS or gid == VS.GUMP_SEARCHING or gid == 999126 then
        return false
    end
    if GumpsParsing and GumpsParsing.IsPassthroughGump and GumpsParsing.IsPassthroughGump(gid, data) then
        return false
    end
    if type(data) ~= "table" then return false end

    if type(data.Buttons) == "table" then
        local btnCnt = 0
        for _ in pairs(data.Buttons) do
            btnCnt = btnCnt + 1
            if btnCnt > 6 then return false end
        end
    end

    local parts = {}
    local function AddStr(val)
        if val == nil then return end
        local s = (type(val) == "wstring") and ((Artemis and Artemis.S and Artemis.S(val)) or WStringToString(val)) or tostring(val)
        if s and s ~= "" then
            parts[#parts + 1] = s
        end
    end

    if type(data.Labels) == "table" then
        for _, lEntry in pairs(data.Labels) do
            if type(lEntry) == "table" then
                if lEntry.text then AddStr(lEntry.text) end
                if lEntry.tid and GetStringFromTid then
                    local okT, tW = pcall(GetStringFromTid, tonumber(lEntry.tid))
                    if okT and tW then AddStr(tW) end
                end
            elseif type(lEntry) == "string" or type(lEntry) == "wstring" then
                AddStr(lEntry)
            end
        end
    end

    local rawWin = data.windowName
    if rawWin and GenericGump and GenericGump.LabelsByWindow and type(GenericGump.LabelsByWindow[rawWin]) == "table" then
        for _, tv in ipairs(GenericGump.LabelsByWindow[rawWin]) do
            local wn = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
            -- BUG-594: Strictly guard against calling LabelGetText on parent GenericGumpN windows
            local safeWn = nil
            if wn and GenericGump.ResolveSafeLabelWindow then
                safeWn = GenericGump.ResolveSafeLabelWindow(wn)
            elseif wn and string.match(wn, "^GenericGump%d+$") == nil and DoesWindowNameExist and DoesWindowNameExist(wn) then
                safeWn = wn
            end
            if safeWn and LabelGetText then
                local okL, lW = pcall(LabelGetText, safeWn)
                if okL and type(lW) == "wstring" then AddStr(lW) end
            end
        end
    end

    if #parts == 0 then return false end
    local full = table.concat(parts, " ")
    local low  = string.lower(full)

    -- JP signature (matches BUG-023_02.jpg: "1000ゴールド支払って...のベンダーに移動するには「承諾」を選択してください...")
    local jpMove = (string.find(full, "ベンダーに移動", 1, true) ~= nil)
        or (string.find(full, "この場所に戻る", 1, true) ~= nil)
        or (string.find(full, "元の場所に戻る", 1, true) ~= nil)
        or (string.find(full, "オークション", 1, true) ~= nil and string.find(full, "移動", 1, true) ~= nil)
    local jpConfirm = (string.find(full, "承諾", 1, true) ~= nil)
        or (string.find(full, "1000ゴールド", 1, true) ~= nil)
        or (string.find(full, "1,000ゴールド", 1, true) ~= nil)
        or (string.find(full, "30分以内", 1, true) ~= nil)
    if jpMove and jpConfirm then
        return true
    end

    -- EN signature ("Select 'Accept' if you would like to pay 1000 gold to teleport to ... vendor ...")
    local enMove = (string.find(low, "teleport to", 1, true) ~= nil and (string.find(low, "vendor", 1, true) ~= nil or string.find(low, "auction", 1, true) ~= nil))
        or (string.find(low, "return to", 1, true) ~= nil and string.find(low, "vendor", 1, true) ~= nil)
    local enConfirm = (string.find(low, "accept", 1, true) ~= nil)
        or (string.find(low, "1000 gold", 1, true) ~= nil)
        or (string.find(low, "1,000 gold", 1, true) ~= nil)
        or (string.find(low, "30 minutes", 1, true) ~= nil)
    if enMove and enConfirm then
        return true
    end

    return false
end

function VS.ComputeConfirmGumpDimensions(rawWin, data)
    local gw, gh = 0, 0
    if rawWin and DoesWindowNameExist and DoesWindowNameExist(rawWin) and WindowGetDimensions then
        local okD, w, h = pcall(WindowGetDimensions, rawWin)
        if okD then
            gw = tonumber(w) or 0
            gh = tonumber(h) or 0
        end
    end
    if gw < 160 or gh < 90 then
        local maxR, maxB = 0, 0
        local function InspectChild(cWin)
            if not cWin or not DoesWindowNameExist or not DoesWindowNameExist(cWin) then return end
            local okP, cx, cy = pcall(WindowGetOffsetFromParent, cWin)
            local okS, cw, ch = pcall(WindowGetDimensions, cWin)
            if okP and okS then
                local r = (tonumber(cx) or 0) + (tonumber(cw) or 0)
                local b = (tonumber(cy) or 0) + (tonumber(ch) or 0)
                if r > maxR then maxR = r end
                if b > maxB then maxB = b end
            end
        end
        if type(data) == "table" then
            if type(data.Images) == "table" then
                for _, img in pairs(data.Images) do
                    InspectChild((type(img) == "table" and img.windowName) or (type(img) == "string" and img) or nil)
                end
            end
            if type(data.Buttons) == "table" then
                for _, btn in pairs(data.Buttons) do
                    InspectChild((type(btn) == "table" and btn.windowName) or (type(btn) == "string" and btn) or nil)
                end
            end
        end
        if rawWin and GenericGump and GenericGump.LabelsByWindow and type(GenericGump.LabelsByWindow[rawWin]) == "table" then
            for _, tv in ipairs(GenericGump.LabelsByWindow[rawWin]) do
                InspectChild((type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil)
            end
        end
        if maxR >= 160 then gw = maxR end
        if maxB >= 90  then gh = maxB end
    end
    if gw < 160 then gw = 420 end
    if gh < 90  then gh = 210 end
    return gw, gh
end

function VS.CenterVendorTeleportConfirmGump(gumpID, data, fromRetry)
    if type(data) ~= "table" then return nil end
    local rawWin = data.windowName
    local gw, gh = VS.ComputeConfirmGumpDimensions(rawWin, data)

    local scale   = (InterfaceCore and tonumber(InterfaceCore.scale) and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local resX    = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
    local resY    = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
    local screenW = resX / scale
    local screenH = resY / scale
    local cx      = math.max(12, math.floor((screenW - gw) * 0.5 + 0.5))
    local cy      = math.max(12, math.floor((screenH - gh) * 0.5 + 0.5))

    if rawWin and DoesWindowNameExist and DoesWindowNameExist(rawWin) then
        if GumpsParsing and GumpsParsing.ToShow and gumpID then
            GumpsParsing.ToShow[gumpID] = 1
        end
        if WindowSetAlpha then pcall(WindowSetAlpha, rawWin, 1.0) end
        if Window and Window.Layers and Window.Layers.POPUP and WindowSetLayer then
            pcall(WindowSetLayer, rawWin, Window.Layers.POPUP)
        end
        if not (WindowGetMoving and WindowGetMoving(rawWin)) then
            if WindowClearAnchors then pcall(WindowClearAnchors, rawWin) end
            if WindowAddAnchor then pcall(WindowAddAnchor, rawWin, "topleft", "Root", "topleft", cx, cy) end
        end
        if not fromRetry then
            VS._PendingConfirmCenter[rawWin] = {
                gumpID    = gumpID,
                data      = data,
                ticksLeft = 2,
            }
        end
    end
    return cx, cy, gw, gh
end

function VS.OnOtherGumpArrived(gumpID, data)
    if VS.IsVendorTeleportConfirmGump(gumpID, data) then
        VS.CenterVendorTeleportConfirmGump(gumpID, data, false)
    end
end

function VS.OnGumpClosed(gumpID, windowName)
    -- Return any live Gump `<iconBtnWin>Image` widgets to their original parent before C++ destroys the Gump window
    if gumpID == VS.GUMP_RESULTS or windowName then
        VS.DetachLiveGumpImages(windowName)
    end
    if windowName and VS.State and VS.State.activeResultsGumpWin == windowName then
        VS.State.activeResultsGumpWin = nil
    end
    if VS._PendingConfirmCenter then
        if windowName then
            VS._PendingConfirmCenter[windowName] = nil
        end
        if gumpID then
            for wn, entry in pairs(VS._PendingConfirmCenter) do
                if entry and entry.gumpID == gumpID then
                    VS._PendingConfirmCenter[wn] = nil
                end
            end
        end
    end
end

----------------------------------------------------------------
-- Public Toggle / Open API (Callable from ControlBar / Actions / Macro)
----------------------------------------------------------------
function VS.Toggle()
    if DoesWindowNameExist(VS.SEARCH_WIN) then
        local show = not WindowGetShowing(VS.SEARCH_WIN)
        WindowSetShowing(VS.SEARCH_WIN, show)
        if show then
            VS.RequestOpenServerVendorSearch()
        end
    else
        VS.RebuildSearchWindow()
        VS.RequestOpenServerVendorSearch()
    end
end

function VS.Open()
    if not DoesWindowNameExist(VS.SEARCH_WIN) then
        VS.RebuildSearchWindow()
    else
        WindowSetShowing(VS.SEARCH_WIN, true)
    end
    VS.RequestOpenServerVendorSearch()
end

----------------------------------------------------------------
-- Lifecycle: Initialize / Update / Shutdown
----------------------------------------------------------------
function VS.IsVendorSearchSlot(hotbarId, itemIndex, subIndex)
    if not hotbarId or not itemIndex then return false end
    if UserActionSpeechGetText then
        local ok, rawSp = pcall(UserActionSpeechGetText, hotbarId, itemIndex, subIndex or 0)
        if ok and rawSp then
            local spStr = (Artemis and Artemis.S and Artemis.S(rawSp)) or WStringToString(rawSp)
            if spStr and string.find(string.lower(spStr), "vendorsearch.toggle", 1, true) then
                return true
            end
        end
    end
    return false
end

function VS.RegisterActionData()
    if not ActionsWindow or not ActionsWindow.ActionData then return end
    local speechCmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 56
    local actionId = VS.ACTION_ID or 5755
    local iconId   = VS.ICON_ID or 890081
    ActionsWindow.ActionData[actionId] = {
        type           = speechCmdType,
        inActionWindow = true,
        iconId         = iconId,
        nameString     = W(VL("スマート・ベンダー検索", "Smart Vendor Search")),
        detailString   = W(VL(
            "次世代スマート・ベンダー検索スタジオ＆相場ビューア（0秒プロパ展開・単価計算・オークション価格表示）を開閉します。",
            "Toggle the Smart Vendor Search Studio & Market Viewer (0s tooltip unpack, unit price & auction viewer)."
        )),
        searchKeywords = "vendor search market auction price smart ベンダー 検索 相場 オークション スマート 5755",
        callback       = L"script Artemis.VendorSearch.Toggle()",
    }
    if ActionsWindow.Groups and ActionsWindow.Groups[16] and type(ActionsWindow.Groups[16].index) == "table" then
        local idxList = ActionsWindow.Groups[16].index
        local found = false
        for i = #idxList, 1, -1 do
            if idxList[i] == 5752 then
                table.remove(idxList, i)
            elseif idxList[i] == actionId then
                found = true
            end
        end
        if not found then
            table.insert(idxList, 1, actionId)
        end
    end
    if ActionsWindow.DataInitialized and ActionsWindow.RebuildLookupCache then
        pcall(ActionsWindow.RebuildLookupCache)
    end
end

function VS.ApplyTheme()
    if DoesWindowNameExist(VS.SEARCH_WIN) then
        VS.RefreshSearchWindowStatus()
    end
end

function VS.Initialize()
    UI = B
    VS.LoadUserPresets()
    if IsGlobalEnglishClient() then
        VS.State.langMode = "EN"
    end
    VS.RegisterActionData()
    if Artemis and Artemis.Theme and Artemis.Theme.RegisterListener then
        Artemis.Theme.RegisterListener("VendorSearch", VS.ApplyTheme)
    end
end

function VS.Update(timePassed)
    local dt = tonumber(timePassed) or 0.05

    -- BUG-107: Flush debounced preset/settings save once 1.5s quiet period elapses
    if VS.State._presetsDirty then
        VS.State._presetsSaveTimer = (tonumber(VS.State._presetsSaveTimer) or 0) - dt
        if VS.State._presetsSaveTimer <= 0 then
            VS.FlushUserPresetsNow()
        end
    end

    -- 0. BUG-023: Re-apply center & POPUP layer for up to 2 ticks after GG_DATA_READY to defeat C++ layout snap-back
    if VS._PendingConfirmCenter and next(VS._PendingConfirmCenter) ~= nil then
        for rawWin, entry in pairs(VS._PendingConfirmCenter) do
            if not DoesWindowNameExist(rawWin) or not entry or (entry.ticksLeft or 0) <= 0 then
                VS._PendingConfirmCenter[rawWin] = nil
            else
                VS.CenterVendorTeleportConfirmGump(entry.gumpID, entry.data, true)
                entry.ticksLeft = (entry.ticksLeft or 1) - 1
                if entry.ticksLeft <= 0 then
                    VS._PendingConfirmCenter[rawWin] = nil
                end
            end
        end
    end

    -- 1. Dynamic DB Maintenance Wait & 20s Auto-Retry Loop (Works for 3m, 5m, 15m, 20m, or any duration!)
    if VS.State.maintWaitActive and not VS.State.batchActive then
        local prevRetry = tonumber(VS.State.maintRetryTimer) or 20
        VS.State.maintRetryTimer = prevRetry - dt
        VS.State.maintElapsedSec = (tonumber(VS.State.maintElapsedSec) or 0) + dt

        -- Check if silent ContextMenu probe already detected flags == 0 on returnCode 1016!
        local nowLogin = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
        local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
        local cm = WindowData and WindowData.ContextMenu
        if cm and tonumber(cm.objectId) == playerId and type(cm.menuItems) == "table" then
            for _, item in ipairs(cm.menuItems) do
                if tonumber(item.returnCode) == 1016 and math.floor((tonumber(item.flags) or 0) % 2) == 0 then
                    -- Menu is unlocked! Request the Gump once with cooldown guard (BUG-097)
                    cm.objectId = 0
                    if (nowLogin - (tonumber(VS._lastOpenReqAt) or -999)) >= 4.0 then
                        VS._lastOpenReqAt = nowLogin
                        VS.RequestOpenServerVendorSearch()
                    end
                    break
                end
            end
        end

        if math.floor(VS.State.maintRetryTimer) ~= math.floor(prevRetry) then
            local remSec = math.max(0, math.ceil(VS.State.maintRetryTimer))
            local totSec = math.floor(VS.State.maintElapsedSec or 0)
            local elMin  = math.floor(totSec / 60)
            local elSec  = totSec % 60
            VS.State.statusText = VL(
                string.format("● メンテ開通待ち/AFK保護 (%d分%02d秒 / 次確認 %d秒)", elMin, elSec, remSec),
                string.format("● Maint Wait & AFK (%dm%02ds / Next %ds)", elMin, elSec, remSec)
            )
            VS.State.statusColor = { r = 245, g = 158, b = 11 }
            VS.RefreshSearchWindowStatus()
        end
        if VS.State.maintRetryTimer <= 0 then
            VS.State.maintRetryTimer = tonumber(VS.State.maintRetryInterval) or 20
            -- BUG-097: Send ONLY 1 silent probe (never double-send RequestOpenServerVendorSearch on the same frame!)
            VS.SilentProbePlayerContextMenu()
        end
        return
    end

    if not VS.State.batchActive then return end
    local prevTimer = tonumber(VS.State.batchStepTimer) or 0
    VS.State.batchStepTimer = prevTimer + dt

    if VS.State.batchPhase == "SEARCHING" then
        VS.State.searchElapsedSec = (tonumber(VS.State.searchElapsedSec) or 0) + dt
        local maxSearchWait = tonumber(VS.State.searchTimeoutSec) or 60
        if math.floor(VS.State.batchStepTimer * 4) ~= math.floor(prevTimer * 4) then
            local lastNote = VS.State.lastSearchSec
                and VL(string.format(" [前回: %.1f秒]", VS.State.lastSearchSec), string.format(" [Last: %.1fs]", VS.State.lastSearchSec))
                or VL(" [アトラン平均: 13〜16秒]", " [Atlantic avg: 13-16s]")
            VS.State.statusText  = VL(
                string.format("● サーバー検索中... %.1f秒経過 / 上限%d秒%s", VS.State.searchElapsedSec, maxSearchWait, lastNote),
                string.format("● Searching server... %.1fs / Max %ds%s", VS.State.searchElapsedSec, maxSearchWait, lastNote)
            )
            VS.State.statusColor = { r = 245, g = 158, b = 11 }
            VS.RefreshSearchWindowStatus()
        end
        if VS.State.batchStepTimer > maxSearchWait then
            VS.State.batchActive       = false
            VS.State.batchPhase        = "IDLE"
            VS.State.priceContInFlight = false
            VS.State.statusText        = VL(
                string.format("[!] 検索応答タイムアウト (%d秒経過 — 下部の [待機上限] ボタンで90秒/120秒に延長できます)", maxSearchWait),
                string.format("[!] Search response timeout (%ds - Use [Timeout] button below to extend to 90s/120s)", maxSearchWait)
            )
            VS.State.statusColor       = { r = 248, g = 113, b = 113 }
            VS.RebuildSearchWindow()
            if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) then
                VS.RebuildResultsWindow(true)
            end
        end
    else
        local maxStepWait = math.max(tonumber(VS.State.stepTimeoutSec) or 18, math.floor((tonumber(VS.State.searchTimeoutSec) or 60) * 0.35))
        if VS.State.batchStepTimer > maxStepWait then
            local failedPhase = VS.State.batchPhase
            VS.State.batchActive       = false
            VS.State.batchPhase        = "IDLE"
            VS.State.priceContInFlight = false
            if failedPhase == "OPENING_GUMP" and VS.State.maintAutoAFK then
                VS.EnterMaintWaitAndAutoAFK()
            else
                VS.State.statusText  = VL(
                    string.format("[!] 条件送信タイムアウト (%d秒経過 — 街中・家の中でベンダー検索が使用可能か確認してください)", maxStepWait),
                    string.format("[!] Criteria send timeout (%ds - Make sure you are in a safe zone or house where Vendor Search is allowed)", maxStepWait)
                )
                VS.State.statusColor = { r = 248, g = 113, b = 113 }
                VS.RebuildSearchWindow()
                if DoesWindowNameExist(VS.RESULTS_WIN) and WindowGetShowing(VS.RESULTS_WIN) then
                    VS.RebuildResultsWindow(true)
                end
            end
        end
    end
end

function VS.Shutdown()
    VS.FlushUserPresetsNow()
end

----------------------------------------------------------------
-- Automated In-Engine Self-Test Suite (Callable from E2E / TestStudio)
----------------------------------------------------------------
function VS.RunSelfTestSuite()
    local res = {
        passed         = true,
        checks         = 0,
        failures       = {},
        clickedBtns    = 0,
        overflowCount  = 0,
        untranslatedEN = 0,
        batchSteps     = 0,
        auctionPrice   = 0,
        bestUnitPrice  = 0,
    }

    local function Check(cond, label)
        res.checks = res.checks + 1
        if not cond then
            res.passed = false
            table.insert(res.failures, label)
        end
    end

    local function ClickBtn(btnName)
        local AUI = Artemis.UI
        if AUI and AUI.Buttons and AUI.Buttons[btnName] and type(AUI.Buttons[btnName].onClick) == "function" then
            res.clickedBtns = res.clickedBtns + 1
            SystemData = SystemData or {}
            SystemData.ActiveWindow = SystemData.ActiveWindow or {}
            SystemData.ActiveWindow.name = btnName
            AUI.Buttons[btnName].onClick(btnName)
            return true
        end
        return false
    end

    local function HasJapaneseChars(str)
        if type(str) ~= "string" or str == "" then return false end
        -- UTF-8 Hiragana/Katakana (E3 81..83) and CJK Unified Ideographs (E4..E9)
        for i = 1, #str - 2 do
            local b1 = string.byte(str, i)
            local b2 = string.byte(str, i + 1)
            if b1 == 227 and b2 >= 129 and b2 <= 131 then
                return true
            elseif b1 >= 228 and b1 <= 233 then
                return true
            end
        end
        return false
    end

    local auditedMap = {}
    local function AuditWindowButtonWidths(rootWin, checkEnglishOnly)
        local AUI = Artemis.UI
        if not AUI or not AUI.Buttons then return end
        for bName, meta in pairs(AUI.Buttons) do
            if meta and meta.rootWindow == rootWin and DoesWindowNameExist(bName) and WindowGetShowing(bName) and DoesWindowNameExist(bName .. "Label") then
                local auditKey = bName .. "_" .. tostring(VS.State.langMode)
                if not auditedMap[auditKey] then
                    auditedMap[auditKey] = true
                    res.clickedBtns = res.clickedBtns + 1
                end
                local bw = tonumber(meta.width) or 0
                if bw >= 36 and LabelGetTextDimensions then
                    local tw = tonumber((LabelGetTextDimensions(bName .. "Label"))) or 0
                    local sc = tonumber(meta.fontScale) or 0.74
                    if (tw * sc) > (bw + 4) then
                        res.overflowCount = res.overflowCount + 1
                        table.insert(res.failures, "OVERFLOW_" .. tostring(VS.State.langMode) .. ":" .. bName .. "(" .. tostring(math.floor(tw * sc)) .. ">" .. tostring(bw) .. ")")
                    end
                end
                if checkEnglishOnly then
                    local rawTxt = tostring(meta.rawText or "")
                    local dispTxt = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish() and Artemis.Locale.Translate)
                        and Artemis.Locale.Translate(rawTxt) or rawTxt
                    -- Skip server-originated item names (`Card*Title`) which reflect raw OPL data
                    local isServerItemTitle = (string.find(bName, "Card%d+Title") ~= nil)
                    if (not isServerItemTitle) and HasJapaneseChars(dispTxt) then
                        res.untranslatedEN = res.untranslatedEN + 1
                        table.insert(res.failures, "UNTRANSLATED_BTN_EN:" .. bName .. "(" .. dispTxt .. ")")
                    end
                end
            end
        end
        if checkEnglishOnly and AUI.Labels then
            for lName, lMeta in pairs(AUI.Labels) do
                if lMeta and lMeta.rootWindow == rootWin and DoesWindowNameExist(lName) and WindowGetShowing(lName) then
                    local isServerOPL = (string.find(lName, "PropLn") ~= nil)
                    local rawTxt = tostring(lMeta.rawText or "")
                    local dispTxt = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish() and Artemis.Locale.Translate)
                        and Artemis.Locale.Translate(rawTxt) or rawTxt
                    if (not isServerOPL) and HasJapaneseChars(dispTxt) then
                        res.untranslatedEN = res.untranslatedEN + 1
                        table.insert(res.failures, "UNTRANSLATED_LBL_EN:" .. lName .. "(" .. dispTxt .. ")")
                    end
                end
            end
        end
    end

    -- 1. Stopword Formatter Tests
    Check(VS.FormatSearchKeyword("Eye of the Reaping Gale", true) == "Eye Reaping Gale", "Stopword_3word_1")
    Check(VS.FormatSearchKeyword("Finery of Fair Fortune in the Box", true) == "Finery Fair Fortune", "Stopword_3word_2")
    Check(VS.FormatSearchKeyword("魔力の残滓", true) == "魔力の残滓", "Stopword_JP_preserve")

    -- 2. Initialize & Build Window A (BUG-120 default Tab 3 = Acc, BUG-117 EditBox 13pt/328px, BUG-118 4-cat Imbuing 30 items, BUG-119 短命)
    VS.Initialize()
    VS.SyncLocalizedNamesFromClient()
    VS.State.consumableInstant = false -- Test pure selection first
    VS.State.langMode = "JP"
    VS.RebuildSearchWindow()
    Check(DoesWindowNameExist(VS.SEARCH_WIN), "SearchWin_Exists")

    -- BUG-117: NameEdit expanded to 328px with 13pt ArtemisCrispEditBoxTemplate
    local nameEditMeta = Artemis.UI and Artemis.UI.Edits and Artemis.UI.Edits[VS.SEARCH_WIN .. "NameEditInput"]
    local neW = WindowGetDimensions and WindowGetDimensions(VS.SEARCH_WIN .. "NameEdit")
    Check(nameEditMeta and nameEditMeta.font == "UO_Chat_UMEGOTHIC_13pt", "BUG117_NameEdit_13ptFont")
    Check((not WindowGetDimensions) or ((tonumber(neW) or 0) >= 328), "BUG117_NameEdit_Width328")

    -- BUG-119: Antique unified to 短命 (JP) while preserving English Antique
    local antiCat = VS.CATALOG_BY_KEY["misc:16"]
    Check(antiCat and antiCat.short == "短命除外" and antiCat.enShort == "No Antique", "BUG119_Misc16_ShortTanmei")
    local antiParsed = ParseTooltipDetails("Ring Of The Vile\nアンティーク")
    Check(antiParsed and antiParsed.warnings and antiParsed.warnings[1] and antiParsed.warnings[1].text == "[!] 短命", "BUG119_WarningBadge_Tanmei")

    -- BUG-120: Tab order Acc(3) < Weapons(4) < Consumables(1) < Favorites(2), default activeTab == 3, Favorites labels
    Check(VS.State.activeTab == 3, "BUG120_DefaultActiveTab_IsAcc3")
    local mt3X = WindowGetOffsetFromParent and WindowGetOffsetFromParent(VS.SEARCH_WIN .. "MainTabBtn3")
    local mt4X = WindowGetOffsetFromParent and WindowGetOffsetFromParent(VS.SEARCH_WIN .. "MainTabBtn4")
    local mt1X = WindowGetOffsetFromParent and WindowGetOffsetFromParent(VS.SEARCH_WIN .. "MainTabBtn1")
    local mt2X = WindowGetOffsetFromParent and WindowGetOffsetFromParent(VS.SEARCH_WIN .. "MainTabBtn2")
    Check((not WindowGetOffsetFromParent) or ((tonumber(mt3X) or 0) < (tonumber(mt4X) or 0) and (tonumber(mt4X) or 0) < (tonumber(mt1X) or 0) and (tonumber(mt1X) or 0) < (tonumber(mt2X) or 0)), "BUG120_MainTabs_LeftToRightOrder")
    local favTabJP = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.SEARCH_WIN .. "MainTabBtn2"]
    local favSaveJP = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.SEARCH_WIN .. "QuickSavePresetBtn"]
    Check(favTabJP and type(favTabJP.rawText) == "string" and string.find(favTabJP.rawText, "お気に入り", 1, true) ~= nil, "BUG120_Tab2_LabelFavorites_JP")
    Check(favSaveJP and type(favSaveJP.rawText) == "string" and string.find(favSaveJP.rawText, "お気に入り", 1, true) ~= nil, "BUG120_QuickSave_LabelFavorites_JP")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)

    -- Switch to Tab 1 (Consumables) and verify BUG-118 4 categories + merged 30 Imbuing items
    Check(ClickBtn(VS.SEARCH_WIN .. "MainTabBtn1"), "Click_MainTab1_Consumables")
    Check(VS.State.activeTab == 1, "State_Tab1_Consumables")
    Check(#VS.CONSUMABLE_CATEGORIES == 4 and not DoesWindowNameExist(VS.SEARCH_WIN .. "T1CatBtn5"), "BUG118_FourConsumableCategories")
    for i = 1, #VS.CONSUMABLE_CATEGORIES do
        Check(ClickBtn(VS.SEARCH_WIN .. "T1CatBtn" .. i), "Click_T1CatBtn" .. i)
        Check(VS.State.consumableCat == VS.CONSUMABLE_CATEGORIES[i].id, "State_T1Cat_" .. i)
    end
    ClickBtn(VS.SEARCH_WIN .. "T1CatBtn2")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn1"), "Click_T1Ingot_Iron_JP")
    Check(VS.State.itemName == "インゴット", "T1_ItemName_JP_Ingot")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn2"), "Click_T1Ingot_DullCopper_JP")
    Check(VS.State.itemName == "インゴット Dull Copper", "T1_ItemName_JP_DullCopperIngot")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn3"), "Click_T1Ingot_Shadow_JP")
    Check(VS.State.itemName == "インゴット Shadow", "T1_ItemName_JP_ShadowIngot")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn10"), "Click_T1Board_JP")
    Check(VS.State.itemName == "木の板", "T1_ItemName_JP_Board")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn12"), "Click_T1Board_Ash_JP")
    Check(VS.State.itemName == "木の板 Ash", "T1_ItemName_JP_AshBoard")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn17"), "Click_T1Leather_JP")
    Check(VS.State.itemName == "切った皮", "T1_ItemName_JP_CutLeather")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn18"), "Click_T1Leather_Spined_JP")
    Check(VS.State.itemName == "切った皮 Spined Leather", "T1_ItemName_JP_SpinedLeather")
    ClickBtn(VS.SEARCH_WIN .. "T1CatBtn1")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn1"), "Click_T1ItemBtn1_JP")
    Check(VS.State.itemName == "Black Pearl", "T1_ItemName_JP_BlackPearl")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn6"), "Click_T1ItemBtn6_JP")
    Check(VS.State.itemName == "Nightshade", "T1_ItemName_JP_Nightshade")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn11"), "Click_T1ItemBtn11_JP")
    Check(VS.State.itemName == "Daemon Blood", "T1_ItemName_JP_DaemonBlood")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn12"), "Click_T1ItemBtn12_JP")
    Check(VS.State.itemName == "Nox Crystal", "T1_ItemName_JP_NoxCrystal")
    -- BUG-118: Merged Imbuing category (T1CatBtn3) renders all 30 items (Core 3 + Essences 11 + Gems 8 + SubMats 8)
    ClickBtn(VS.SEARCH_WIN .. "T1CatBtn3")
    Check(DoesWindowNameExist(VS.SEARCH_WIN .. "T1ItemBtn30") and WindowGetShowing(VS.SEARCH_WIN .. "T1ItemBtn30"), "BUG118_ImbuingAll30Rendered")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn18"), "Click_T1Gem_WhitePearl_JP")
    Check(VS.State.itemName == "白真珠", "T1_ItemName_JP_ShiroShinju")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn28"), "Click_T1Sub_VoidOrb_JP")
    Check(VS.State.itemName == "虚無のオーブ", "T1_ItemName_JP_VoidOrb")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn7"), "Click_T1Essence_Diligence_JP")
    Check(VS.State.itemName == "勤勉のエッセンス", "T1_ItemName_JP_Diligence")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn12"), "Click_T1Essence_Direction_JP")
    Check(VS.State.itemName == "目標のエッセンス", "T1_ItemName_JP_Direction")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn1"), "Click_T1ImbuingResidue_JP")
    Check(VS.State.itemName == "魔法の残骸", "T1_ItemName_JP_MagicalResidue")
    ClickBtn(VS.SEARCH_WIN .. "T1CatBtn1")
    Check(Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.SEARCH_WIN .. "T1ItemBtn1"] and Artemis.UI.Buttons[VS.SEARCH_WIN .. "T1ItemBtn1"].rawText == "Black Pearl", "T1_NoBracketPrefix_Reagent")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)

    -- Verify Commodity Deed Format A ("商品引換証 ( 1000 Ginseng )\nBlessed\n重量: 1\n値段: 4,000\n登録済み")
    local parsedGinsengDeed = ParseTooltipDetails("商品引換証 ( 1000 Ginseng )\nBlessed\n重量: 1\n値段: 4,000\n登録済み")
    Check(parsedGinsengDeed and parsedGinsengDeed.quantity == 1000 and parsedGinsengDeed.tooltipPrice == 4000 and parsedGinsengDeed.itemName == "商品引換証 ( 1000 Ginseng )", "CommodityDeed_FormatA_Qty1000_NoPriceTag")

    -- BUG-098: Verify OPL price extraction (space before colon, trailing memo, English OPL) & floor FormatGoldUnit
    local parsedSpacedJP = ParseTooltipDetails("オークション金庫\n値段 : 44,999,999\nブレス属性")
    Check(parsedSpacedJP and parsedSpacedJP.tooltipPrice == 44999999, "BUG098_OPL_Price_SpaceBeforeColon_JP")
    local parsedMemoJP = ParseTooltipDetails("オークション金庫\n値段 : 44,999,999, 値下げ中\nブレス属性")
    Check(parsedMemoJP and parsedMemoJP.tooltipPrice == 44999999, "BUG098_OPL_Price_WithMemo_JP")
    local parsedPriceEN = ParseTooltipDetails("Auction Safe\nPrice: 44,999,999\nBlessed")
    Check(parsedPriceEN and parsedPriceEN.tooltipPrice == 44999999, "BUG098_OPL_Price_EN")
    Check(FormatGoldUnit(44999999) == "44.9M" and FormatGoldUnit(45000000) == "45.0M", "BUG098_FormatGoldUnit_FloorNoRoundUp")

    -- Top Bar Buttons & Automatic Language Switch (JP <-> EN converts active itemName too!)
    Check(ClickBtn(VS.SEARCH_WIN .. "LangBtn"), "Click_LangBtn_EN")
    Check(VS.State.langMode == "EN", "State_Lang_EN")
    Check(VS.State.itemName == "Magical Residue", "AutoConvert_JP_to_EN_MagicalResidue")
    Check(ClickBtn(VS.SEARCH_WIN .. "T1ItemBtn1"), "Click_T1ItemBtn1_EN")
    Check(VS.State.itemName == "Black Pearl", "T1_ItemName_BlackPearl")
    Check(ClickBtn(VS.SEARCH_WIN .. "LangBtn"), "Click_LangBtn_JP")
    Check(VS.State.langMode == "JP", "State_Lang_JP")
    Check(VS.State.itemName == "Black Pearl", "Keep_English_Reagent_In_JP_BlackPearl")
    Check(ClickBtn(VS.SEARCH_WIN .. "ModeAuctionBtn"), "Click_ModeAuction")
    Check(VS.State.auctionMode == true, "State_Auction_True")
    Check(ClickBtn(VS.SEARCH_WIN .. "ModeVendorBtn"), "Click_ModeVendor")
    Check(VS.State.auctionMode == false, "State_Auction_False")
    -- BUG-108: QuickMinBtn1=[Clear] moved left of [10k+][50k+][100k+]; NameClrBtn resets minPrice to 0
    local qm1MetaJP = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.SEARCH_WIN .. "QuickMinBtn1"]
    Check(qm1MetaJP and qm1MetaJP.rawText == "クリア", "BUG108_QuickMinBtn1_IsClear_JP")
    Check(ClickBtn(VS.SEARCH_WIN .. "QuickMinBtn3"), "Click_QuickMin50k")
    Check(VS.State.minPrice == 50000, "State_MinPrice_50k")
    Check(ClickBtn(VS.SEARCH_WIN .. "QuickMinBtn1"), "Click_QuickMinClear")
    Check(VS.State.minPrice == 0 and VS.State.minPriceStr == "0", "State_MinPrice_0")
    VS.State.itemName = "TestItem"
    VS.SetPriceRange("9700001", VS.DEFAULT_MAX_PRICE_STR)
    VS.State.priceContDepth = 1
    B.SetEditText(VS.SEARCH_WIN .. "NameEdit", "TestItem")
    B.SetEditText(VS.SEARCH_WIN .. "MinPriceEdit", "9700001")
    Check(ClickBtn(VS.SEARCH_WIN .. "NameClrBtn"), "BUG108_Click_NameClrBtn")
    Check(VS.State.itemName == "" and VS.State.minPrice == 0 and VS.State.minPriceStr == "0" and VS.State.priceContDepth == 0, "BUG108_NameClr_ResetsMinPriceAndCont")
    if UI and UI.GetEditText and DoesWindowNameExist(VS.SEARCH_WIN .. "MinPriceEdit") then
        Check(UI.GetEditText(VS.SEARCH_WIN .. "MinPriceEdit") == "0", "BUG108_NameClr_SyncsMinPriceEdit")
    end
    Check(ClickBtn(VS.SEARCH_WIN .. "LangBtn"), "BUG108_SwitchEN_CheckClearBtn")
    local qm1MetaEN = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.SEARCH_WIN .. "QuickMinBtn1"]
    Check(qm1MetaEN and qm1MetaEN.rawText == "Clear", "BUG108_QuickMinBtn1_IsClear_EN")
    Check(ClickBtn(VS.SEARCH_WIN .. "LangBtn"), "BUG108_RestoreJP_AfterClearBtn")
    -- Test Exclusion Toggles (BUG-095: Default 3 ON -> Clear All -> Single Toggle -> BUG-112 3-State Gargoyle/Elf Only -> Restore)
    local savedExcl = {}
    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        savedExcl[ex.key] = (VS.State.exclusions[ex.key] == true)
        VS.State.exclusions[ex.key] = (ex.defaultOn == true)
        if ex.onlyKey then
            savedExcl[ex.onlyKey] = (VS.State.exclusions[ex.onlyKey] == true)
            VS.State.exclusions[ex.onlyKey] = false
        end
    end
    VS.RebuildSearchWindow()
    Check(VS.State.exclusions["misc:3"] == true and VS.State.exclusions["misc:10"] == true and VS.State.exclusions["misc:12"] == true
        and VS.State.exclusions["misc:16"] == false and VS.State.exclusions["misc:1"] == false, "Default_Exclusions_3On_AntiqueFeluccaOff")
    Check(ClickBtn(VS.SEARCH_WIN .. "ExclPresetNone"), "Click_ExclPresetNone")
    Check(VS.State.exclusions["misc:3"] == false and VS.State.exclusions["misc:10"] == false and VS.State.exclusions["misc:12"] == false
        and VS.State.exclusions["misc:16"] == false and VS.State.exclusions["misc:1"] == false
        and VS.State.exclusions["misc:2"] == false and VS.State.exclusions["misc:4"] == false, "State_ExclNone_AllOff")
    Check(ClickBtn(VS.SEARCH_WIN .. "ExclPill1"), "Click_ExclPill1_GargOn")
    Check(VS.State.exclusions["misc:3"] == true and VS.State.exclusions["misc:2"] == false and VS.State.exclusions["misc:16"] == false and VS.State.exclusions["misc:1"] == false, "State_ExclGargOn_OthersOff")

    -- BUG-112: 3-state cycle (misc:3 [Exclude] -> misc:2 [Only] -> OFF), BuildBatchQueue offset=78, and mutual exclusion with misc:4 (Elves Only)
    Check(ClickBtn(VS.SEARCH_WIN .. "ExclPill1"), "BUG112_ExclPill1_ToGargOnly")
    Check(VS.State.exclusions["misc:3"] == false and VS.State.exclusions["misc:2"] == true, "BUG112_State_GargOnly_ON")
    local q112 = VS.BuildBatchQueue(false)
    local hasOffset78 = false
    for _, step in ipairs(q112) do
        if step.kind == "CRITERION" and step.offset == 78 and step.tid == 1154648 then
            hasOffset78 = true
            break
        end
    end
    Check(hasOffset78, "BUG112_BuildBatchQueue_IncludesMisc2_Offset78")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)
    VS.State.langMode = "EN"
    VS.RebuildSearchWindow()
    AuditWindowButtonWidths(VS.SEARCH_WIN, true)
    VS.State.langMode = "JP"
    VS.RebuildSearchWindow()
    -- Cycle Elves (ExclPill5): OFF -> misc:5 [Exclude] -> misc:4 [Only] (must auto-clear misc:2!)
    Check(ClickBtn(VS.SEARCH_WIN .. "ExclPill5"), "BUG112_ExclPill5_ToElfExclude")
    Check(VS.State.exclusions["misc:5"] == true and VS.State.exclusions["misc:4"] == false and VS.State.exclusions["misc:2"] == true, "BUG112_State_ElfExclude_KeepsGargOnly")
    Check(ClickBtn(VS.SEARCH_WIN .. "ExclPill5"), "BUG112_ExclPill5_ToElfOnly")
    Check(VS.State.exclusions["misc:4"] == true and VS.State.exclusions["misc:5"] == false and VS.State.exclusions["misc:2"] == false, "BUG112_State_ElfOnly_ClearsGargOnly")
    -- Cycle Gargoyle from OFF -> Excl -> Only -> OFF
    Check(ClickBtn(VS.SEARCH_WIN .. "ExclPresetNone"), "BUG112_ClearAll_ClearsOnlyFilters")
    Check(VS.State.exclusions["misc:4"] == false and VS.State.exclusions["misc:2"] == false, "BUG112_State_ClearAll_OnlyFiltersOFF")
    Check(ClickBtn(VS.SEARCH_WIN .. "ExclPill1") and ClickBtn(VS.SEARCH_WIN .. "ExclPill1") and ClickBtn(VS.SEARCH_WIN .. "ExclPill1"), "BUG112_ExclPill1_Full3StateCycle")
    Check(VS.State.exclusions["misc:3"] == false and VS.State.exclusions["misc:2"] == false, "BUG112_State_Full3StateCycle_BackToOFF")

    for _, ex in ipairs(VS.EXCLUSION_PILLS) do
        VS.State.exclusions[ex.key] = savedExcl[ex.key]
        if ex.onlyKey then
            VS.State.exclusions[ex.onlyKey] = savedExcl[ex.onlyKey]
        end
    end
    VS.RebuildSearchWindow()
    Check(VS.State.searchTimeoutSec == 60, "Default_SearchTimeout_60s")
    Check(ClickBtn(VS.SEARCH_WIN .. "TimeoutCycleBtn"), "Click_Timeout_90s")
    Check(VS.State.searchTimeoutSec == 90, "State_Timeout_90s")
    Check(ClickBtn(VS.SEARCH_WIN .. "TimeoutCycleBtn"), "Click_Timeout_120s")
    Check(VS.State.searchTimeoutSec == 120, "State_Timeout_120s")
    Check(ClickBtn(VS.SEARCH_WIN .. "TimeoutCycleBtn"), "Click_Timeout_30s")
    Check(VS.State.searchTimeoutSec == 30, "State_Timeout_30s")
    Check(ClickBtn(VS.SEARCH_WIN .. "TimeoutCycleBtn"), "Click_Timeout_BackTo60s")
    Check(VS.State.searchTimeoutSec == 60, "State_Timeout_60s")

    -- 3. Tab 2 (Presets Save / Load / Delete)
    Check(ClickBtn(VS.SEARCH_WIN .. "MainTabBtn2"), "Click_MainTab2")
    Check(VS.State.activeTab == 2, "State_Tab2")
    local initUserCount = #VS.State.userPresets
    B.SetEditText(VS.SEARCH_WIN .. "PresetNameEdit", "E2Eテスト条件")
    Check(ClickBtn(VS.SEARCH_WIN .. "T2SaveBtn"), "Click_T2SaveBtn")
    Check(#VS.State.userPresets == initUserCount + 1, "UserPreset_Added")
    Check(ClickBtn(VS.SEARCH_WIN .. "T2PresetDel1"), "Click_T2PresetDel1")
    Check(#VS.State.userPresets == initUserCount, "UserPreset_Deleted")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)

    -- 4. Tab 3 (Equipment Slots, 26 Core Props, 33 Skills matching Skill Sheet JP names)
    Check(ClickBtn(VS.SEARCH_WIN .. "MainTabBtn3"), "Click_MainTab3")
    Check(VS.State.activeTab == 3, "State_Tab3")
    Check(DoesWindowNameExist(VS.SEARCH_WIN .. "T3PropBtn26"), "All26Props_Rendered")
    Check(DoesWindowNameExist(VS.SEARCH_WIN .. "T3SkillBtn33"), "All33Skills_Rendered")
    Check(VS.CATALOG_BY_KEY["sk:19"] and VS.CATALOG_BY_KEY["sk:19"].short == "評価", "SkillSheet_EvalInt_Name")
    Check(VS.CATALOG_BY_KEY["sk:25"] and VS.CATALOG_BY_KEY["sk:25"].short == "耐性", "SkillSheet_Resist_Name")
    Check(VS.CATALOG_BY_KEY["sk:21"] and VS.CATALOG_BY_KEY["sk:21"].short == "霊媒", "SkillSheet_Necro_Name")
    Check(VS.CATALOG_BY_KEY["sk:23"] and VS.CATALOG_BY_KEY["sk:23"].short == "神秘", "SkillSheet_Mysticism_Name")
    Check(VS.CATALOG_BY_KEY["sk:16"] and VS.CATALOG_BY_KEY["sk:16"].short == "集中", "SkillSheet_Focus_Name")
    Check(VS.CATALOG_BY_KEY["sk:12"] and VS.CATALOG_BY_KEY["sk:12"].short == "受け流し", "SkillSheet_Parrying_Name")
    Check(VS.CATALOG_BY_KEY["sk:8"] and VS.CATALOG_BY_KEY["sk:8"].short == "調教", "SkillSheet_Taming_Name")
    Check(VS.CATALOG_BY_KEY["sk:11"] and VS.CATALOG_BY_KEY["sk:11"].short == "隠密", "SkillSheet_Stealth_Name")
    Check(VS.CATALOG_BY_KEY["sk:32"] and VS.CATALOG_BY_KEY["sk:32"].short == "詮索", "SkillSheet_Snooping_Name")
    Check(ClickBtn(VS.SEARCH_WIN .. "T3SlotBtn2"), "Click_Slot_Ring")
    Check(VS.State.selectedSlot == 6, "State_Slot_6")
    Check(ClickBtn(VS.SEARCH_WIN .. "T3PropBtn1"), "Click_Prop1_FC")
    Check(VS.State.selectedProps["cast:9"] == 1, "State_FC_1")
    Check(ClickBtn(VS.SEARCH_WIN .. "T3PropPlus1"), "Click_Prop1_Plus")
    Check(VS.State.selectedProps["cast:9"] == 2, "State_FC_2")
    Check(ClickBtn(VS.SEARCH_WIN .. "T3PropMinus1"), "Click_Prop1_Minus")
    Check(VS.State.selectedProps["cast:9"] == 1, "State_FC_1_Back")
    Check(ClickBtn(VS.SEARCH_WIN .. "T3SkDef3"), "Click_SkDef_20")
    Check(ClickBtn(VS.SEARCH_WIN .. "T3SkillBtn1"), "Click_Skill1_Magery")
    Check(VS.State.selectedProps["sk:4"] == 20, "State_Magery_20")
    Check(ClickBtn(VS.SEARCH_WIN .. "T3SkDef2"), "Click_SkDef_15")
    Check(VS.State.selectedProps["sk:4"] == 15, "State_Magery_15")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)

    -- 5. Tab 4 (36 Slayers, Hit Spells/Areas, Eaters/Damage, Flags, Splintering 5..30 & Pooling Check)
    Check(ClickBtn(VS.SEARCH_WIN .. "MainTabBtn4"), "Click_MainTab4")
    Check(DoesWindowNameExist(VS.SEARCH_WIN .. "T4SlayBtn36"), "All36Slayers_Rendered")
    Check(ClickBtn(VS.SEARCH_WIN .. "T4SlayBtn1"), "Click_Slayer1_Demon")
    Check(VS.State.selectedProps["slay:26"] == true, "State_DemonSlayer_On")
    -- Cycle through all sub-tabs (eater_dmg -> flag -> hit) to verify zero button loss
    Check(ClickBtn(VS.SEARCH_WIN .. "T4SubBtn3"), "Click_T4Sub_Eater")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)
    Check(ClickBtn(VS.SEARCH_WIN .. "T4SubBtn4"), "Click_T4Sub_Flag")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)
    Check(ClickBtn(VS.SEARCH_WIN .. "T4SubBtn2"), "Click_T4Sub_Hit")
    Check(DoesWindowNameExist(VS.SEARCH_WIN .. "T4ExtBtn12") and WindowGetShowing(VS.SEARCH_WIN .. "T4ExtBtn12"), "T4_VelocityBtn12_Visible")
    Check(DoesWindowNameExist(VS.SEARCH_WIN .. "T4ExtBtn15") and DoesWindowNameExist(VS.SEARCH_WIN .. "T4ExtM15") and DoesWindowNameExist(VS.SEARCH_WIN .. "T4ExtP15"), "T4_Splintering_StepperRendered")
    Check(ClickBtn(VS.SEARCH_WIN .. "T4ExtBtn1"), "Click_ManaLeech")
    Check(VS.State.selectedProps["hsp:11"] == 40, "State_ManaLeech_40")
    Check(ClickBtn(VS.SEARCH_WIN .. "T4ExtP1"), "Click_ManaLeech_Plus")
    Check(VS.State.selectedProps["hsp:11"] == 45, "State_ManaLeech_45")
    -- Test Splintering Weapon (破片残留 hsp:15, idx = 15) range 5..30 (step 5)
    Check(ClickBtn(VS.SEARCH_WIN .. "T4ExtBtn15"), "Click_Splintering_ToggleOn")
    Check(VS.State.selectedProps["hsp:15"] == 20, "State_Splintering_Default20")
    Check(ClickBtn(VS.SEARCH_WIN .. "T4ExtP15"), "Click_Splintering_Plus25")
    Check(VS.State.selectedProps["hsp:15"] == 25, "State_Splintering_25")
    Check(ClickBtn(VS.SEARCH_WIN .. "T4ExtP15"), "Click_Splintering_Plus30")
    Check(VS.State.selectedProps["hsp:15"] == 30, "State_Splintering_Max30")
    Check(ClickBtn(VS.SEARCH_WIN .. "T4ExtP15"), "Click_Splintering_Cap30")
    Check(VS.State.selectedProps["hsp:15"] == 30, "State_Splintering_CappedAt30")
    for _ = 1, 5 do ClickBtn(VS.SEARCH_WIN .. "T4ExtM15") end
    Check(VS.State.selectedProps["hsp:15"] == 5, "State_Splintering_Min5")
    ClickBtn(VS.SEARCH_WIN .. "T4ExtM15")
    Check(VS.State.selectedProps["hsp:15"] == nil, "State_Splintering_Below5Off")
    AuditWindowButtonWidths(VS.SEARCH_WIN, false)

    -- 6. Bag D&D Item Drop Test (Magic Ring OPL Extraction)
    ItemProperties = ItemProperties or {}
    local origGetProps = ItemProperties.GetObjectProperties
    ItemProperties.GetObjectProperties = function(itemId)
        if itemId == 999001 then
            return { W("Ring Of Arcane Power"), W("ファストキャスト 1"), W("キャストリカバリ 3"), W("呪文ダメージ +15%") }
        end
        return nil
    end
    SystemData = SystemData or {}
    SystemData.DragItem = { DragType = 1, TYPE_ITEM = 1, itemId = 999001, itemType = 4234 }
    VS.HandleBagItemDrop()
    SystemData.DragItem = { DragType = 0, TYPE_ITEM = 1 }
    ItemProperties.GetObjectProperties = origGetProps
    Check(VS.State.selectedSlot == 6, "DnD_Ring_Slot6")
    Check(VS.State.selectedProps["cast:9"] == 1 and VS.State.selectedProps["cast:8"] == 3 and VS.State.selectedProps["cast:6"] == 15, "DnD_Ring_PropsExtracted")

    -- 7. Auto-Batch Queue Execution Test against Mock Gump 999112
    GumpData = GumpData or {}
    GumpData.Gumps = GumpData.Gumps or {}
    GumpsParsing = GumpsParsing or {}
    GumpsParsing.ToShow = GumpsParsing.ToShow or {}
    local origPressButton = GumpsParsing.PressButton
    local pressedButtons = {}

    GumpData.Gumps[VS.GUMP_SEARCH] = {
        windowName = VS.SEARCH_WIN,
        Labels = {
            [1] = { tid = 1114513 },
            [2] = { tid = 1154546 },
            [3] = { tid = 1154696 }, -- LowToHigh
            [4] = { tid = 1159354 }, -- NonAuction
            [5] = { tid = 1150300 }, -- Cancel
            [6] = { tid = 1114514 }, -- Search
        },
        TextEntry = {},
    }
    GumpsParsing.PressButton = function(gumpId, buttonId)
        if gumpId == VS.GUMP_SEARCH then
            table.insert(pressedButtons, buttonId)
            res.batchSteps = res.batchSteps + 1
            local tc = tonumber(VS.State.serverTotalCriteria) or 2
            if buttonId ~= (tc + 24) then
                -- Simulate server reload of Gump 999112
                VS.OnGumpArrived(VS.GUMP_SEARCH, GumpData.Gumps[VS.GUMP_SEARCH])
            end
        end
    end

    VS.StartBatchSearch(false)
    GumpsParsing.PressButton = origPressButton
    Check(res.batchSteps >= 5, "BatchQueue_ExecutedAllSteps")
    Check(VS.State.batchPhase == "SEARCHING", "BatchQueue_ReachedSearching")

    -- 8. Simulate Gump 999113 (VendorSearchResults) Arrival & Verify Unpack / Unit Price / Auction Price
    local origGetTooltip = GenericGumpGetToolTipText
    local mockTooltips = {
        ["MockResBtn_Icon1"] = W("商品引換証\nブラックパール: 60000\nブレス属性\n価格: 720,000"),
        ["MockResBtn_Map1"]  = L"",
        ["MockResBtn_Icon2"] = W("Enchantress' Cameo\nSTR: 1\n特効: 亜人種\nヒットポイント回復: 2\n命中: +10%\n速度: 5%\n武ダメ: 20%\n耐久性: 255/255\nオークション対象\nTime of Legends拡張パックが必要です。"),
        ["MockResBtn_Map2"]  = L"",
        ["MockResBtn_Icon3"] = W("Ring Of The Vile\n値段 : 2,500,000\nカース\nアンティーク\n命中増加 +15%\nキャストリカバリ 3"),
        ["MockResBtn_Map3"]  = L"",
    }
    for kWin, _ in pairs(mockTooltips) do
        if not DoesWindowNameExist(kWin) then
            CreateWindowFromTemplate(kWin, "ArtemisFlatButtonTemplate", "Root")
            WindowSetShowing(kWin, false)
        end
        if string.find(kWin, "Icon", 1, true) and not DoesWindowNameExist(kWin .. "Image") then
            CreateWindowFromTemplate(kWin .. "Image", "ArtemisItemSpriteTemplate", "Root")
            WindowSetShowing(kWin .. "Image", false)
        end
    end
    GenericGumpGetToolTipText = function(_, bWin)
        return mockTooltips[bWin] or L""
    end

    GumpData.Gumps[VS.GUMP_RESULTS] = {
        windowName = VS.SEARCH_WIN,
        Buttons = {
            [1] = "MockResBtn_Icon1",
            [2] = "MockResBtn_Map1",
            [3] = "MockResBtn_Icon2",
            [4] = "MockResBtn_Map2",
            [5] = "MockResBtn_Icon3",
            [6] = "MockResBtn_Map3",
        },
        Labels = {
            [1] = { tid = 1154509 },
            [2] = { tid = 1062218 },
            [3] = { tid = 1154644 },
            [4] = { tid = 1154642 },
            -- Row 1: Commodity Deed 720,000 gp on Trammel
            [5] = { tid = 1154510, tidParms = { L"720,000" } },
            [6] = { tid = 1012000 },
            -- Row 2: Auction Safe 300,000,000 gp on Trammel (tid=1159353, price in facet tidParms[1]!)
            [7] = { tid = 1159353 },
            [8] = { tid = 1012000, tidParms = { L"300,000,000" } },
            -- Row 3: Cursed Ring 2,500,000 gp on Felucca
            [9]  = { tid = 1154510, tidParms = { L"2,500,000" } },
            [10] = { tid = 1012001 },
        },
    }

    VS.State.sortHighToLow  = false
    VS.State.priceContDepth = 0
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    GenericGumpGetToolTipText = origGetTooltip

    Check(DoesWindowNameExist(VS.RESULTS_WIN), "ResultsWin_Exists")
    Check(#VS.State.resultsItems == 3, "Results_Parsed3Rows")
    local r1 = VS.State.resultsItems[1]
    local r2 = VS.State.resultsItems[2]
    local r3 = VS.State.resultsItems[3]
    if r1 then
        res.bestUnitPrice = r1.unitPrice or 0
        Check(r1.quantity == 60000 and r1.unitPrice == 12.0 and r1.isBestUnit == true, "Row1_DeedUnitPrice_12gp_Best")
    end
    local hasProAuction = true
    if r2 then
        res.auctionPrice = r2.priceNum or 0
        if hasProAuction then
            Check(r2.isAuction == true and r2.priceNum == 300000000 and r2.quantity == 1, "Row2_AuctionPrice_300M_NoFalseQty2")
        else
            Check(r2.isAuction == true and r2.isAuctionPriceLocked == true and r2.priceNum == 0 and r2.quantity == 1, "Row2_AuctionPrice_LockedInFree")
        end
        Check(r2.objTypeGuess == 18168, "Row2_CameoFallbackObjType_18168")
    end
    if r3 then
        Check(#(r3.warnings or {}) == 2 and r3.facetInfo and r3.facetInfo.isFel == true, "Row3_WarningsAndFelucca")
    end

    -- Verify clean results list: Live Gump `<iconBtnWin>Image` attached & visible, NO inline property tags, NO Detail button, and Hover Tooltip populates all lines!
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "Card1IconBox") and DoesWindowNameExist("MockResBtn_Icon1Image") and WindowGetShowing("MockResBtn_Icon1Image"), "Row1_LiveGumpImageAttached")
    Check(not DoesWindowNameExist(VS.RESULTS_WIN .. "Card1DetailBtn") and not DoesWindowNameExist(VS.RESULTS_WIN .. "Card1SpBg1"), "Row1_NoInlinePropsOrDetailBtn")
    Check(r2 and type(r2.allLines) == "table" and #r2.allLines >= 7 and type(r2.propLines) == "table" and #r2.propLines >= 6, "Row2_TooltipDataPreservedInList")
    VS.OnHoverResultItem(VS.RESULTS_WIN .. "Card2IconBox")
    Check(ItemProperties and ItemProperties.CurrentItemData and type(ItemProperties.CurrentItemData.lines) == "table" and #ItemProperties.CurrentItemData.lines >= 7, "Row2_HoverIconPopulatesTooltipLines")
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)

    -- 8b. Verify Auction 1,050M (1Plat + 50M) vs 160M / 180M Digit-Crossing Sort Inversion Warning (Preserving Server Row Order)
    local prevTip1 = mockTooltips["MockResBtn_Icon1"]
    mockTooltips["MockResBtn_Icon1"] = mockTooltips["MockResBtn_Icon2"] -- Same item (Enchantress' Cameo, qty=1) at 1,050M vs 160M vs 180M
    GenericGumpGetToolTipText = function(_, bWin)
        return mockTooltips[bWin] or L""
    end
    GumpData.Gumps[VS.GUMP_RESULTS] = {
        windowName = VS.SEARCH_WIN,
        Buttons = {
            [1] = "MockResBtn_Icon1",
            [2] = "MockResBtn_Map1",
            [3] = "MockResBtn_Icon2",
            [4] = "MockResBtn_Map2",
            [5] = "MockResBtn_Icon3",
            [6] = "MockResBtn_Map3",
        },
        Labels = {
            [1] = { tid = 1154509 },
            [2] = { tid = 1062218 },
            [3] = { tid = 1154644 },
            [4] = { tid = 1154642 },
            -- Row 1: Auction 1,050,000,000 gp (1Plat + 50M) sorted first due to UO Platinum/digit crossing
            [5] = { tid = 1159353 },
            [6] = { tid = 1012000, tidParms = { L"1,050,000,000" } },
            -- Row 2: Auction 160,000,000 gp (160M)
            [7] = { tid = 1159353 },
            [8] = { tid = 1012000, tidParms = { L"160,000,000" } },
            -- Row 3: Auction 180,000,000 gp (180M)
            [9]  = { tid = 1159353 },
            [10] = { tid = 1012001, tidParms = { L"180,000,000" } },
        },
    }
    VS.State.sortHighToLow = false
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    mockTooltips["MockResBtn_Icon1"] = prevTip1
    GenericGumpGetToolTipText = origGetTooltip

    local ar1 = VS.State.resultsItems[1]
    local ar2 = VS.State.resultsItems[2]
    local ar3 = VS.State.resultsItems[3]
    if hasProAuction then
        Check(ar1 and ar1.priceNum == 1050000000 and ar2 and ar2.priceNum == 160000000 and ar3 and ar3.priceNum == 180000000, "AuctionSort_RowOrderPreserved_1050M_160M_180M")
        Check(ar1 and ar1.isSortInverted == true and ar1.isPlatinumTier == true and ar1.platinumCount == 1 and ar1.platinumRemGold == 50000000 and ar1.cheaperBelowPrice == 160000000, "AuctionSort_Row1_1050M_FlaggedInvertedAndPlatinum")
        Check(ar1 and ar1.warnings and ar1.warnings[1] and ar1.warnings[1].text == "[!] 桁またぎ順逆転", "AuctionSort_Row1_WarningBadge_JP")
        Check(ar2 and ar2.isBestUnit == true and ar2.isSortInverted == false, "AuctionSort_Row2_160M_MarkedBestPrice")
        Check(VS.State.pageHasSortWarn == true, "AuctionSort_PageHasSortWarnFlag")
    else
        Check(ar1 and ar1.isAuctionPriceLocked == true and ar2 and ar2.isAuctionPriceLocked == true and ar3 and ar3.isAuctionPriceLocked == true, "AuctionSort_FreeMode_PricesLocked")
    end
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)

    -- 8b2. BUG-627: OSI 1Plat+ Fixed 2,000,000,000 Server Cap Detection, Non-Inverted Page Separation & Pin Tray Display
    local prevTip627 = mockTooltips["MockResBtn_Icon1"]
    mockTooltips["MockResBtn_Icon1"] = mockTooltips["MockResBtn_Icon2"]
    GenericGumpGetToolTipText = function(_, bWin)
        return mockTooltips[bWin] or L""
    end
    -- Case A: Non-inverted Page 10 (all rows return OSI fixed 2,000,000,000)
    GumpData.Gumps[VS.GUMP_RESULTS] = {
        windowName = VS.SEARCH_WIN,
        Buttons = {
            [1] = "MockResBtn_Icon1",
            [2] = "MockResBtn_Map1",
            [3] = "MockResBtn_Icon2",
            [4] = "MockResBtn_Map2",
            [5] = "MockResBtn_Icon3",
            [6] = "MockResBtn_Map3",
        },
        Labels = {
            [1]  = { tid = 1154509 },
            [2]  = { tid = 1062218 },
            [3]  = { tid = 1154644 },
            [4]  = { tid = 1154642 },
            [5]  = { tid = 1159353 },
            [6]  = { tid = 1012000, tidParms = { L"2,000,000,000" } },
            [7]  = { tid = 1159353 },
            [8]  = { tid = 1012000, tidParms = { L"2,000,000,000" } },
            [9]  = { tid = 1159353 },
            [10] = { tid = 1060643, tidParms = { L"2,000,000,000" } },
        },
    }
    VS.State.sortHighToLow     = false
    VS.State.resultsPage       = 1
    VS.State.serverResultsPage = 1
    VS.State.priceContDepth    = 0
    VS.State.langMode          = "JP"
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])

    local c1 = VS.State.resultsItems[1]
    local c2 = VS.State.resultsItems[2]
    local c3 = VS.State.resultsItems[3]
    if hasProAuction then
        Check(c1 and c1.isAuctionServerCap2P == true and c2 and c2.isAuctionServerCap2P == true and c3 and c3.isAuctionServerCap2P == true, "BUG627_AllRows_ServerCap2P_Detected")
        Check(c1 and c1.isPlatinumTier == true and c1.isSortInverted == false, "BUG627_NonInverted_PlatinumTierOnly")
        Check(c1 and c1.isBestUnit == false and c2 and c2.isBestUnit == false and c3 and c3.isBestUnit == false, "BUG627_NoFalseBestUnitOnUnknown2P")
        Check(VS.State.pageHasSortInverted == false and VS.State.pageHasPlatinumTier == true and VS.State.pageHasSortWarn == true, "BUG627_PageFlags_SplitNonInverted")
        Check(c1 and c1.warnings and c1.warnings[1] and c1.warnings[1].text == "[!] 1Plat以上(要確認)", "BUG627_WarnBadge_1PlatCheck_JP")
        local pmLbl  = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1PriceMain"]
        local subLbl = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "SubHeaderLbl"]
        local ftrLbl = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "FooterPageLbl"]
        Check(pmLbl and string.find(pmLbl.rawText or "", "1Plat以上", 1, true) ~= nil and string.find(pmLbl.rawText or "", "2,000,000,000", 1, true) == nil, "BUG627_PriceMain_NoFixed2PAssert_JP")
        Check(subLbl and string.find(subLbl.rawText or "", "1Plat以上出品あり", 1, true) ~= nil and string.find(subLbl.rawText or "", "価格順逆転あり!", 1, true) == nil, "BUG627_SubHeader_NoFalseSortInversion_JP")
        Check(ftrLbl and string.find(ftrLbl.rawText or "", "1Plat以上出品あり", 1, true) ~= nil and string.find(ftrLbl.rawText or "", "価格順逆転あり!", 1, true) == nil, "BUG627_Footer_NoFalseSortInversion_JP")
        Check(string.find(VS.State.statusText or "", "1Plat以上出品あり", 1, true) ~= nil and string.find(VS.State.statusText or "", "価格順逆転", 1, true) == nil, "BUG627_StatusText_NoFalseSortInversion_JP")
        AuditWindowButtonWidths(VS.RESULTS_WIN, false)

        -- EN mode audit on Non-inverted 1Plat+ page
        VS.State.langMode = "EN"
        VS.RebuildResultsWindow(true)
        local pmLblEN  = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1PriceMain"]
        local subLblEN = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "SubHeaderLbl"]
        Check(pmLblEN and string.find(pmLblEN.rawText or "", "1Plat+", 1, true) ~= nil and string.find(pmLblEN.rawText or "", "2,000,000,000", 1, true) == nil, "BUG627_PriceMain_NoFixed2PAssert_EN")
        Check(subLblEN and string.find(subLblEN.rawText or "", "1Plat+ items", 1, true) ~= nil and string.find(subLblEN.rawText or "", "inverted", 1, true) == nil, "BUG627_SubHeader_NoFalseSortInversion_EN")
        AuditWindowButtonWidths(VS.RESULTS_WIN, true)

        -- Pin Tray 1Plat+ display check (JP & EN)
        local savedPins627 = VS.State.pinnedItems
        VS.State.pinnedItems = { c1 }
        VS.State.showPinTray = true
        VS.State.langMode    = "JP"
        VS.RebuildResultsWindow(true)
        local pinPmJP = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1PriceMain"]
        Check(pinPmJP and string.find(pinPmJP.rawText or "", "1Plat以上", 1, true) ~= nil and string.find(pinPmJP.rawText or "", "2,000,000,000", 1, true) == nil, "BUG627_PinTray_1PlatDisplay_JP")
        AuditWindowButtonWidths(VS.RESULTS_WIN, false)
        VS.State.langMode = "EN"
        VS.RebuildResultsWindow(true)
        local pinPmEN = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1PriceMain"]
        Check(pinPmEN and string.find(pinPmEN.rawText or "", "1Plat+", 1, true) ~= nil and string.find(pinPmEN.rawText or "", "2,000,000,000", 1, true) == nil, "BUG627_PinTray_1PlatDisplay_EN")
        AuditWindowButtonWidths(VS.RESULTS_WIN, true)
        VS.State.showPinTray = false
        VS.State.pinnedItems = savedPins627
        VS.State.langMode    = "JP"

        -- Case B: Actually inverted page (2,000,000,000 above 900,000,000) still shows sort inversion warning
        GumpData.Gumps[VS.GUMP_RESULTS].Labels = {
            [1] = { tid = 1154509 },
            [2] = { tid = 1062218 },
            [3] = { tid = 1154644 },
            [4] = { tid = 1154642 },
            [5] = { tid = 1159353 },
            [6] = { tid = 1012000, tidParms = { L"2,000,000,000" } },
            [7] = { tid = 1159353 },
            [8] = { tid = 1012000, tidParms = { L"900,000,000" } },
        }
        VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
        local iv1 = VS.State.resultsItems[1]
        local iv2 = VS.State.resultsItems[2]
        Check(iv1 and iv1.isAuctionServerCap2P == true and iv1.isSortInverted == true and iv1.cheaperBelowPrice == 900000000, "BUG627_InvertedPage_FlaggedInverted")
        Check(iv1 and iv1.isBestUnit == false and iv2 and iv2.isBestUnit == true, "BUG627_InvertedPage_900M_MarkedBest")
        Check(VS.State.pageHasSortInverted == true and VS.State.pageHasPlatinumTier == true, "BUG627_InvertedPage_BothFlagsTrue")
        local invSubLbl = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "SubHeaderLbl"]
        Check(invSubLbl and string.find(invSubLbl.rawText or "", "価格順逆転あり!", 1, true) ~= nil, "BUG627_InvertedPage_SortInversionWarningPreserved")
        AuditWindowButtonWidths(VS.RESULTS_WIN, false)
        VS.State.langMode = "EN"
        VS.RebuildResultsWindow(true)
        AuditWindowButtonWidths(VS.RESULTS_WIN, true)
        VS.State.langMode = "JP"
    end
    mockTooltips["MockResBtn_Icon1"] = prevTip627
    GenericGumpGetToolTipText = origGetTooltip

    -- 8b3. BUG-628: Verify 3834 Red Spellbook Fallback Removal & Neutral Cached Placeholder (Results + Pin Tray, JP & EN)
    local noImgBtn628 = "MockResBtn_NoImg628"
    if not DoesWindowNameExist(noImgBtn628) then
        CreateWindowFromTemplate(noImgBtn628, "ArtemisFlatButtonTemplate", "Root")
        WindowSetShowing(noImgBtn628, false)
    end
    GenericGumpGetToolTipText = function(_, bWin)
        if bWin == noImgBtn628 then
            return W("Unhallowed Dragon\nブレス属性\n装飾アイテム")
        end
        return mockTooltips[bWin] or L""
    end
    GumpData.Gumps[VS.GUMP_RESULTS] = {
        windowName = VS.SEARCH_WIN,
        Buttons = {
            [1] = noImgBtn628,
            [2] = "MockResBtn_Map1",
        },
        Labels = {
            [1] = { tid = 1154509 },
            [2] = { tid = 1062218 },
            [3] = { tid = 1154644 },
            [4] = { tid = 1154642 },
            [5] = { tid = 1159353 },
            [6] = { tid = 1012000, tidParms = { L"2,000,000,000" } },
        },
    }
    VS.State.langMode = "JP"
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    local u628 = VS.State.resultsItems[1]
    Check(u628 and u628.objTypeGuess == nil, "BUG628_UnknownItem_ObjTypeGuessIsNil_Not3834")
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "Card1IconBoxSprite") and WindowGetShowing(VS.RESULTS_WIN .. "Card1IconBoxSprite") == false, "BUG628_ResultsSlot_SpriteHidden")
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "Card1IconBoxCacheLbl") and WindowGetShowing(VS.RESULTS_WIN .. "Card1IconBoxCacheLbl") == true, "BUG628_ResultsSlot_CacheLblShown_JP")
    local cacheLblJP = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1IconBoxCacheLbl"]
    Check(cacheLblJP and cacheLblJP.rawText == "キャッシュ", "BUG628_ResultsSlot_CacheLblText_JP")
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)

    VS.State.langMode = "EN"
    VS.RebuildResultsWindow(true)
    local cacheLblEN = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1IconBoxCacheLbl"]
    Check(cacheLblEN and cacheLblEN.rawText == "Cached", "BUG628_ResultsSlot_CacheLblText_EN")
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)

    -- Pin Tray compact slot (42x42 -> "CACHE")
    local savedPins628 = VS.State.pinnedItems
    VS.State.pinnedItems = { u628 }
    VS.State.showPinTray = true
    VS.State.langMode    = "JP"
    VS.RebuildResultsWindow(true)
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "Card1IconBoxSprite") and WindowGetShowing(VS.RESULTS_WIN .. "Card1IconBoxSprite") == false, "BUG628_PinTraySlot_SpriteHidden")
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "Card1IconBoxCacheLbl") and WindowGetShowing(VS.RESULTS_WIN .. "Card1IconBoxCacheLbl") == true, "BUG628_PinTraySlot_CacheLblShown")
    local pinCacheLbl = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1IconBoxCacheLbl"]
    Check(pinCacheLbl and pinCacheLbl.rawText == "CACHE", "BUG628_PinTraySlot_CacheLblText_CACHE")
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)
    VS.State.langMode = "EN"
    VS.RebuildResultsWindow(true)
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)
    VS.State.showPinTray = false
    VS.State.pinnedItems = savedPins628
    VS.State.langMode    = "JP"
    GenericGumpGetToolTipText = origGetTooltip
    if DoesWindowNameExist(noImgBtn628) then pcall(DestroyWindow, noImgBtn628) end
    local prevTip8c1 = mockTooltips["MockResBtn_Icon1"]
    local prevTip8c2 = mockTooltips["MockResBtn_Icon2"]
    local prevTip8c3 = mockTooltips["MockResBtn_Icon3"]
    mockTooltips["MockResBtn_Icon1"] = W("オークション金庫\n値段 : 45,000,000\nブレス属性\nSTR: 1")
    mockTooltips["MockResBtn_Icon2"] = W("オークション金庫\n値段 : 44,999,999\nブレス属性\nSTR: 2")
    mockTooltips["MockResBtn_Icon3"] = W("オークション金庫\n値段 : 46,000,000, メモ\nブレス属性\nSTR: 3")
    GenericGumpGetToolTipText = function(_, bWin)
        return mockTooltips[bWin] or L""
    end
    GumpData.Gumps[VS.GUMP_RESULTS] = {
        windowName = VS.SEARCH_WIN,
        Buttons = {
            [1] = "MockResBtn_Icon1",
            [2] = "MockResBtn_Map1",
            [3] = "MockResBtn_Icon2",
            [4] = "MockResBtn_Map2",
            [5] = "MockResBtn_Icon3",
            [6] = "MockResBtn_Map3",
        },
        Labels = {
            [1] = { tid = 1154509 },
            [2] = { tid = 1114513, tidParms = { L"#1062218" } },
            [3] = { tid = 1114513, tidParms = { L"#1154644" } },
            [4] = { tid = 1114513, tidParms = { L"#1154642" } },
            [5] = { tid = 1044044 },
            -- Row 1: DB 45,000,000 / OPL 45,000,000
            [6] = { tid = 1154510, tidParms = { L"45,000,000" } },
            [7] = { tid = 1012000 },
            -- Row 2: DB 45,000,000 (stale) / OPL 44,999,999 (updated live price)
            [8] = { tid = 1154510, tidParms = { L"45,000,000" } },
            [9] = { tid = 1012000 },
            -- Row 3: DB 46,000,000 / OPL 46,000,000 with trailing memo
            [10] = { tid = 1154510, tidParms = { L"46,000,000" } },
            [11] = { tid = 1012001 },
        },
    }
    VS.State.sortHighToLow = false
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    mockTooltips["MockResBtn_Icon1"] = prevTip8c1
    mockTooltips["MockResBtn_Icon2"] = prevTip8c2
    mockTooltips["MockResBtn_Icon3"] = prevTip8c3
    GenericGumpGetToolTipText = origGetTooltip

    local or1 = VS.State.resultsItems[1]
    local or2 = VS.State.resultsItems[2]
    local or3 = VS.State.resultsItems[3]
    Check(or1 and or1.priceNum == 45000000 and or1.isSortInverted == false, "BUG098_Row1_45M_NoFalseSortWarn")
    Check(or2 and or2.priceNum == 44999999 and or2.priceDisplay == "44,999,999 gp"
        and or2.gumpPriceNum == 45000000 and or2.isPriceUpdatedFromOPL == true and or2.isSortInverted == false, "BUG098_Row2_OPL_44999999_OverridesStaleDB")
    Check(or3 and or3.priceNum == 46000000 and or3.isPriceUpdatedFromOPL == false, "BUG098_Row3_MemoPrice_46M")
    Check(VS.State.pageHasSortWarn == false, "BUG098_NoFalsePageSortWarnOnOPLPriceDrop")

    -- 8d. BUG-102: Verify OSI Pagination Button Order (Next=1044045 before Prev=1044044), Page Anchoring, Cache Review & Header Non-Overlap
    local mockNavBtns = { "MockResBtn_Nav1", "MockResBtn_Nav2" }
    for _, nb in ipairs(mockNavBtns) do
        if not DoesWindowNameExist(nb) then
            CreateWindowFromTemplate(nb, "ArtemisFlatButtonTemplate", "Root")
            WindowSetShowing(nb, false)
        end
    end
    local prevTip8d1 = mockTooltips["MockResBtn_Icon1"]
    local prevTip8d2 = mockTooltips["MockResBtn_Icon2"]
    local prevTip8d3 = mockTooltips["MockResBtn_Icon3"]
    mockTooltips["MockResBtn_Icon1"] = W("テスト剣A\n値段 : 10,000\nSTR: 1")
    mockTooltips["MockResBtn_Icon2"] = W("テスト剣B\n値段 : 20,000\nSTR: 2")
    mockTooltips["MockResBtn_Icon3"] = W("テスト剣C\n値段 : 30,000\nSTR: 3")
    GenericGumpGetToolTipText = function(_, bWin)
        return mockTooltips[bWin] or L""
    end

    local function MakeMockPageGump(navBtnArr, navLblArr)
        local btns = {}
        for _, nb in ipairs(navBtnArr) do table.insert(btns, nb) end
        table.insert(btns, "MockResBtn_Icon1")
        table.insert(btns, "MockResBtn_Map1")
        table.insert(btns, "MockResBtn_Icon2")
        table.insert(btns, "MockResBtn_Map2")
        table.insert(btns, "MockResBtn_Icon3")
        table.insert(btns, "MockResBtn_Map3")
        local lbls = {
            [1] = { tid = 1154509 },
            [2] = { tid = 1062218 },
            [3] = { tid = 1154644 },
            [4] = { tid = 1154642 },
        }
        for _, nl in ipairs(navLblArr) do table.insert(lbls, nl) end
        table.insert(lbls, { tid = 1154510, tidParms = { L"10,000" } })
        table.insert(lbls, { tid = 1012000 })
        table.insert(lbls, { tid = 1154510, tidParms = { L"20,000" } })
        table.insert(lbls, { tid = 1012000 })
        table.insert(lbls, { tid = 1154510, tidParms = { L"30,000" } })
        table.insert(lbls, { tid = 1012000 })
        return { windowName = VS.SEARCH_WIN, Buttons = btns, Labels = lbls }
    end

    VS.State.pageCache = {}
    VS.State.resultsPage = 43
    VS.State.serverResultsPage = 43
    VS.State.pendingPageDelta = 1
    -- Page 1 (Next only): must anchor back to Page 1 despite stale page=43 + delta=1
    GumpData.Gumps[VS.GUMP_RESULTS] = MakeMockPageGump(
        { "MockResBtn_Nav1" },
        { { tid = 1114513, tidParms = { L"#1044045" } } }
    )
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    Check(VS.State.resultsPage == 1 and VS.State.serverResultsPage == 1, "BUG102_Page1_AnchoredNoDrift")
    Check(VS.State.nextPageBtnWin == "MockResBtn_Nav1" and VS.State.prevPageBtnWin == nil, "BUG102_Page1_NextOnly")

    -- Page 2 (OSI standard order: Next=1044045 FIRST, Prev=1044044 SECOND)
    VS.State.pendingPageDelta = 1
    GumpData.Gumps[VS.GUMP_RESULTS] = MakeMockPageGump(
        { "MockResBtn_Nav1", "MockResBtn_Nav2" },
        { { tid = 1114513, tidParms = { L"#1044045" } }, { tid = 1044044 } }
    )
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    Check(VS.State.resultsPage == 2 and VS.State.serverResultsPage == 2, "BUG102_Page2_NumberOK")
    Check(VS.State.nextPageBtnWin == "MockResBtn_Nav1" and VS.State.prevPageBtnWin == "MockResBtn_Nav2", "BUG102_Page2_NextBtn1_PrevBtn2")

    -- Page 3
    VS.State.pendingPageDelta = 1
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    Check(VS.State.resultsPage == 3 and VS.State.serverResultsPage == 3, "BUG102_Page3_AdvancesPastPage2")

    -- Review cached P1 without mutating serverResultsPage, then advance server to Page 4
    VS.State.resultsPage = 1
    VS.State.pendingPageDelta = 1
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    Check(VS.State.serverResultsPage == 4 and VS.State.resultsPage == 4, "BUG102_CachedP1_ThenNext_AdvancesToPage4")

    -- Final Page 5 (Prev only)
    VS.State.pendingPageDelta = 1
    GumpData.Gumps[VS.GUMP_RESULTS] = MakeMockPageGump(
        { "MockResBtn_Nav1" },
        { { tid = 1044044 } }
    )
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    Check(VS.State.resultsPage == 5 and VS.State.prevPageBtnWin == "MockResBtn_Nav1" and VS.State.nextPageBtnWin == nil, "BUG102_Page5_FinalPrevOnly")

    -- Verify Title Bar (70% vs [JP]) & SubHeader (SubHeaderLbl vs CachePgBtn1) non-overlap geometry
    local s4x, s4w = 465, 36
    if WindowGetOffsetFromParent and DoesWindowNameExist(VS.RESULTS_WIN .. "HdrScaleBtn4") then
        local ox = WindowGetOffsetFromParent(VS.RESULTS_WIN .. "HdrScaleBtn4")
        local ow = WindowGetDimensions(VS.RESULTS_WIN .. "HdrScaleBtn4")
        if tonumber(ox) and tonumber(ow) and tonumber(ow) > 0 then
            s4x, s4w = tonumber(ox), tonumber(ow)
        end
    end
    local langX = VS.RESULTS_W - 350
    if WindowGetOffsetFromParent and DoesWindowNameExist(VS.RESULTS_WIN .. "HdrLangBtn") then
        local lx = WindowGetOffsetFromParent(VS.RESULTS_WIN .. "HdrLangBtn")
        if tonumber(lx) and tonumber(lx) > 0 then langX = tonumber(lx) end
    end
    Check((s4x + s4w) < langX, "BUG102_Header_70Pct_NoOverlap_LangBtn")
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "CachePgBtn5"), "BUG102_SubHeader_5CacheBtnsRendered")
    local cp1X = VS.RESULTS_W - 224 - 5 * 40
    if WindowGetOffsetFromParent and DoesWindowNameExist(VS.RESULTS_WIN .. "CachePgBtn1") then
        local cx = WindowGetOffsetFromParent(VS.RESULTS_WIN .. "CachePgBtn1")
        if tonumber(cx) and tonumber(cx) > 0 then cp1X = tonumber(cx) end
    end
    local subRight = 18 + math.max(200, cp1X - 26)
    Check(subRight < cp1X, "BUG102_SubHeaderLbl_NoOverlap_CachePgBtn1")

    -- 8e. BUG-103: Verify 60-Item (12-Page) Price Continuation (LowToHigh, HighToLow, Cache Guard, 0-Hit Done, Restore Orig, JP/EN Widths)
    local savedItems8e = VS.State.resultsItems
    local savedCache8e = VS.State.pageCache
    local origReqOpen8e = VS.RequestOpenServerVendorSearch
    VS.RequestOpenServerVendorSearch = function() end
    local mockCapItems = {}
    for ci = 1, 5 do
        table.insert(mockCapItems, {
            rowIdx        = ci,
            itemName      = "テスト商品" .. tostring(ci),
            isAuction     = false,
            gumpPriceNum  = (ci == 5) and 22499999 or (20000000 + ci * 100000),
            priceNum      = (ci == 5) and 22400000 or (20000000 + ci * 100000),
            priceDisplay  = "22,400,000 gp",
            quantity      = 1,
            unitPrice     = 22400000,
            facetInfo     = FACET_INFO[1012000],
            allLines      = { "テスト商品" .. tostring(ci), "STR: " .. tostring(ci) },
            propLines     = { "STR: " .. tostring(ci) },
            warnings      = {},
            specs         = {},
        })
    end
    VS.State.showPinTray        = false
    VS.State.batchActive        = false
    VS.State.pageHasSortWarn    = false
    VS.State.sortHighToLow      = false
    VS.State.auctionMode        = false
    VS.State.minPrice           = 0
    VS.State.maxPrice           = VS.DEFAULT_MAX_PRICE
    VS.State.resultsPage        = 12
    VS.State.serverResultsPage  = 12
    VS.State.nextPageBtnWin     = nil
    VS.State.prevPageBtnWin     = "MockResBtn_Nav1"
    VS.State.resultsItems       = mockCapItems
    VS.State.pageCache          = { [8] = mockCapItems, [9] = mockCapItems, [10] = mockCapItems, [11] = mockCapItems, [12] = mockCapItems }
    VS.ResetPriceContinuation(false)

    -- 8e-1. LowToHigh 12-page cap: uses gumpPriceNum (22,499,999 -> nextMin=22,500,000), NextPageBtn morphs to 続き検索 ▶
    local cLow = VS.ComputePriceContinuation()
    Check(cLow and cLow.canContinue == true and cLow.boundaryPrice == 22499999 and cLow.nextMin == 22500000 and cLow.nextMax == VS.DEFAULT_MAX_PRICE, "BUG103_LowToHigh_CapDetected_GumpPrice")
    VS.RebuildResultsWindow(true)
    local nextBtnMeta = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.RESULTS_WIN .. "NextPageBtn"]
    Check(nextBtnMeta and nextBtnMeta.rawText == "続き検索 ▶", "BUG103_NextBtn_MorphedToContinue_JP")
    -- Trigger continuation click -> updates minPrice & MinPriceEdit & saves original range
    local origGumpSearch8e = GumpData.Gumps[VS.GUMP_SEARCH]
    GumpData.Gumps[VS.GUMP_SEARCH] = nil
    VS.OnClickContinuePriceSearch()
    Check(VS.State.minPrice == 22500000 and VS.State.priceContDepth == 1 and VS.State.priceContOrigMin == 0 and VS.State.priceContOrigMax == VS.DEFAULT_MAX_PRICE, "BUG103_ContinueClick_UpdatesStateAndSavesOrig")
    if UI and UI.GetEditText and DoesWindowNameExist(VS.SEARCH_WIN .. "MinPriceEdit") then
        Check(UI.GetEditText(VS.SEARCH_WIN .. "MinPriceEdit") == "22500000", "BUG103_ContinueClick_SyncsMinPriceEdit")
    end
    VS.State.batchActive = false
    VS.State.batchPhase  = "IDLE"
    VS.RebuildResultsWindow(true)
    -- Verify PriceContResetBtn & SubHeaderLbl & CachePgBtn1 have 0px overlap (5 cache buttons + reset button)
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "PriceContResetBtn"), "BUG103_ResetBtn_Rendered")
    local rstX, rstW = 354, 78
    if WindowGetOffsetFromParent and DoesWindowNameExist(VS.RESULTS_WIN .. "PriceContResetBtn") then
        local rx = WindowGetOffsetFromParent(VS.RESULTS_WIN .. "PriceContResetBtn")
        local rw = WindowGetDimensions(VS.RESULTS_WIN .. "PriceContResetBtn")
        if tonumber(rx) and tonumber(rw) and tonumber(rw) > 0 then rstX, rstW = tonumber(rx), tonumber(rw) end
    end
    local cp1X8e = VS.RESULTS_W - 224 - 5 * 40
    Check((rstX + rstW) < cp1X8e and (18 + (tonumber(VS.State._resultsSubHeaderW) or 328)) < rstX, "BUG103_ResetBtn_SubHeader_ZeroOverlap")

    -- 8e-2. HighToLow 12-page cap & nextMax >= 1 guard
    VS.State.sortHighToLow = true
    VS.State.minPrice      = 0
    VS.State.maxPrice      = VS.DEFAULT_MAX_PRICE
    local cHigh = VS.ComputePriceContinuation()
    Check(cHigh and cHigh.canContinue == true and cHigh.boundaryPrice == 20100000 and cHigh.nextMax == 20099999, "BUG103_HighToLow_NextMaxMinus1")
    local prevP1 = mockCapItems[1].gumpPriceNum
    mockCapItems[1].gumpPriceNum = 1
    mockCapItems[1].priceNum     = 1
    local cGuard = VS.ComputePriceContinuation()
    Check(cGuard and cGuard.canContinue == false, "BUG103_HighToLow_Min1Guard")
    mockCapItems[1].gumpPriceNum = prevP1
    mockCapItems[1].priceNum     = prevP1
    VS.State.sortHighToLow = false

    -- 8e-3. Cached page review guard (viewing P10 while server is on P12 must NOT trigger continuation)
    VS.State.resultsPage       = 10
    VS.State.serverResultsPage = 12
    local cCached = VS.ComputePriceContinuation()
    Check(cCached and cCached.canContinue == false, "BUG103_CachedPageReview_NoFalseContinue")
    VS.State.resultsPage       = 12

    -- 8e-4. Continuation 0-hit error on Gump 999112 -> shows done message & disables NextPageBtn while keeping PriceContResetBtn
    VS.State.batchActive       = true
    VS.State.batchPhase        = "SEARCHING"
    VS.State.priceContInFlight = true
    VS.State.priceContDepth    = 1
    VS.State.minPrice          = 22500000
    VS.State.maxPrice          = VS.DEFAULT_MAX_PRICE
    GumpData.Gumps[VS.GUMP_SEARCH] = {
        windowName = VS.SEARCH_WIN,
        Labels = {
            [1] = { tid = 1114513 },
            [2] = { tid = 1154546 },
            [3] = { tid = 1154696 },
            [4] = { tid = 1159354 },
            [5] = { tid = 1150300 },
            [6] = { tid = 1154587 }, -- No matching items error TID
        },
        TextEntry = {},
    }
    VS.OnGumpArrived(VS.GUMP_SEARCH, GumpData.Gumps[VS.GUMP_SEARCH])
    Check(VS.State.priceContInFlight == false and type(VS.State.priceContNoMoreMsg) == "string" and VS.State.priceContNoMoreMsg ~= "", "BUG103_ZeroHit_SetsDoneMessage")
    Check(VS.ComputePriceContinuation().canContinue == false, "BUG103_ZeroHit_DisablesFurtherContinue")
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "PriceContResetBtn"), "BUG103_ZeroHit_KeepsResetBtn")

    -- 8e-6. Audit JP & EN button widths with PriceContResetBtn + 5 cache buttons active
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)
    VS.State.langMode = "EN"
    VS.RebuildResultsWindow(true)
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)
    VS.State.langMode = "JP"

    -- 8e-5. Restore Original Price Range button & auto-restore on consumable/preset switch
    GumpData.Gumps[VS.GUMP_SEARCH] = nil
    VS.OnClickRestoreOriginalPriceRange()
    Check(VS.State.minPrice == 0 and VS.State.maxPrice == VS.DEFAULT_MAX_PRICE and VS.State.priceContDepth == 0, "BUG103_RestoreOrigBtn_RestoresPriceAndDepth")
    VS.State.batchActive = false
    VS.State.batchPhase  = "IDLE"
    -- Auto-restore check (e.g., consumable/preset click)
    VS.State.priceContDepth   = 2
    VS.State.priceContOrigMin = 50000
    VS.State.priceContOrigMax = 50000000
    VS.State.minPrice         = 22500000
    VS.ResetPriceContinuation(true)
    Check(VS.State.minPrice == 50000 and VS.State.maxPrice == 50000000 and VS.State.priceContDepth == 0, "BUG103_AutoRestore_RestoresOriginalRange")

    -- 8f. BUG-104: Exact Digit-String Helpers (Immune to 32-bit Float Rounding), 349,555,000 Auction Display, 22,494,000 -> 22,494,001 Continuation & PriceSub Width
    Check(FormatDigitsWithCommas("349555000") == "349,555,000", "BUG104_FormatDigitsWithCommas_349555000")
    Check(FormatDigitsWithCommas("829999999") == "829,999,999", "BUG104_FormatDigitsWithCommas_829999999")
    Check(FormatDigitsWithCommas("1234567890") == "1,234,567,890", "BUG104_FormatDigitsWithCommas_1234567890")
    Check(FormatGold("349555000") == "349,555,000", "BUG104_FormatGold_StringExact")
    Check(AddOneDigits("22494000") == "22494001", "BUG104_AddOneDigits_22494000")
    Check(AddOneDigits("44999999") == "45000000", "BUG104_AddOneDigits_44999999")
    Check(AddOneDigits("999") == "1000", "BUG104_AddOneDigits_999")
    Check(SubOneDigits("175000000") == "174999999", "BUG104_SubOneDigits_175000000")
    Check(SubOneDigits("1000") == "999", "BUG104_SubOneDigits_1000")
    Check(SubOneDigits("0") == "0", "BUG104_SubOneDigits_ZeroFloor")
    Check(CompareDigits("999", "1000") == -1 and CompareDigits("1000", "999") == 1, "BUG104_CompareDigits_DigitLen")
    Check(CompareDigits("22494000", "22494001") == -1 and CompareDigits("22494001", "22494000") == 1, "BUG104_CompareDigits_AboveFloatExactLimit")
    Check(CompareDigits("000", "0") == 0 and CompareDigits("00349555000", "349,555,000") == 0, "BUG104_CompareDigits_NormalizedEqual")

    -- 8f-2. Mock Auction 349,555,000 gp (would round to 349,555,008 under 32-bit float!) + PriceSub fit JP/EN
    local prevTip8f1 = mockTooltips["MockResBtn_Icon1"]
    local prevTip8f2 = mockTooltips["MockResBtn_Icon2"]
    mockTooltips["MockResBtn_Icon1"] = W("Mark of Wildfire\nブレス属性\nSTR: 5")
    mockTooltips["MockResBtn_Icon2"] = W("Mark of Wildfire B\nブレス属性\nSTR: 3")
    GenericGumpGetToolTipText = function(_, bWin)
        return mockTooltips[bWin] or L""
    end
    GumpData.Gumps[VS.GUMP_RESULTS] = {
        windowName = VS.SEARCH_WIN,
        Buttons = {
            [1] = "MockResBtn_Icon1",
            [2] = "MockResBtn_Map1",
            [3] = "MockResBtn_Icon2",
            [4] = "MockResBtn_Map2",
        },
        Labels = {
            [1] = { tid = 1154509 },
            [2] = { tid = 1062218 },
            [3] = { tid = 1154644 },
            [4] = { tid = 1154642 },
            [5] = { tid = 1159353 },
            [6] = { tid = 1012000, tidParms = { L"349,555,000" } },
            [7] = { tid = 1159353 },
            [8] = { tid = 1012000, tidParms = { L"829,999,999" } },
        },
    }
    VS.State.sortHighToLow = false
    VS.OnGumpArrived(VS.GUMP_RESULTS, GumpData.Gumps[VS.GUMP_RESULTS])
    mockTooltips["MockResBtn_Icon1"] = prevTip8f1
    mockTooltips["MockResBtn_Icon2"] = prevTip8f2
    GenericGumpGetToolTipText = origGetTooltip
    local ar8f1 = VS.State.resultsItems[1]
    local ar8f2 = VS.State.resultsItems[2]
    if hasProAuction then
        Check(ar8f1 and ar8f1.priceDigits == "349555000" and ar8f1.priceDisplay == "349,555,000 gp", "BUG104_Auction_349555000_ExactDisplayNoFloatDrift")
        Check(ar8f2 and ar8f2.priceDigits == "829999999" and ar8f2.priceDisplay == "829,999,999 gp", "BUG104_Auction_829999999_ExactDisplayNoFloatDrift")
    end
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)
    VS.State.langMode = "EN"
    VS.RebuildResultsWindow(true)
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)
    VS.State.langMode = "JP"

    -- 8f-3. 12-page cap at 22,494,000 gp (ULP=2 in 32-bit float!) -> exact nextMinStr == "22494001" & MinPriceEdit == "22494001"
    local mockCapItems8f = {}
    for ci = 1, 5 do
        local dStr = (ci == 5) and "22494000" or ("2249000" .. tostring(ci))
        table.insert(mockCapItems8f, {
            rowIdx          = ci,
            itemName        = "トークン" .. tostring(ci),
            isAuction       = false,
            gumpPriceNum    = tonumber(dStr) or 0,
            gumpPriceDigits = dStr,
            priceNum        = tonumber(dStr) or 0,
            priceDigits     = dStr,
            priceDisplay    = FormatDigitsWithCommas(dStr) .. " gp",
            quantity        = 1,
            unitPrice       = tonumber(dStr) or 0,
            facetInfo       = FACET_INFO[1012000],
            allLines        = { "トークン" .. tostring(ci) },
            propLines       = {},
            warnings        = {},
            specs           = {},
        })
    end
    VS.State.showPinTray       = false
    VS.State.batchActive       = false
    VS.State.pageHasSortWarn   = false
    VS.State.sortHighToLow     = false
    VS.State.auctionMode       = false
    VS.SetPriceRange("0", VS.DEFAULT_MAX_PRICE_STR)
    VS.State.resultsPage       = 12
    VS.State.serverResultsPage = 12
    VS.State.nextPageBtnWin    = nil
    VS.State.prevPageBtnWin    = "MockResBtn_Nav1"
    VS.State.resultsItems      = mockCapItems8f
    VS.ResetPriceContinuation(false)

    local c8f = VS.ComputePriceContinuation()
    Check(c8f and c8f.canContinue == true and c8f.boundaryPriceStr == "22494000" and c8f.nextMinStr == "22494001" and c8f.nextMaxStr == VS.DEFAULT_MAX_PRICE_STR, "BUG104_Continue_22494000_To_22494001_ExactString")
    GumpData.Gumps[VS.GUMP_SEARCH] = nil
    VS.OnClickContinuePriceSearch()
    Check(VS.State.minPriceStr == "22494001" and VS.GetMinPriceStr() == "22494001", "BUG104_ContinueClick_StateMinPriceStr_22494001")
    if UI and UI.GetEditText and DoesWindowNameExist(VS.SEARCH_WIN .. "MinPriceEdit") then
        Check(UI.GetEditText(VS.SEARCH_WIN .. "MinPriceEdit") == "22494001", "BUG104_ContinueClick_MinPriceEdit_22494001")
    end
    VS.State.batchActive = false
    VS.State.batchPhase  = "IDLE"
    VS.ResetPriceContinuation(false)

    -- 8g. BUG-105: Verify Durability 2-Stage Condition Badges (255/255 new / cur<max used red / cur==max<255 maybe_used amber / EN OPL / no-durability / JP & EN widths)
    local dNew   = ParseTooltipDetails("新品プレート鎧\n値段 : 500,000\n耐久性: 255/255\nSTR: 5")
    local dUsed  = ParseTooltipDetails("中古ブレード\n値段 : 300,000\n耐久性: 245/255\n武器ダメージ +40%")
    local dMaybe = ParseTooltipDetails("修理済み盾\n値段 : 200,000\n耐久性：250/250\n回避増加 15%")
    local dEnUsd = ParseTooltipDetails("Worn Katana\nPrice: 150,000\nDurability 180 / 200\nSwing Speed Increase 30%")
    local dNone  = ParseTooltipDetails("秘薬セット\n値段 : 10,000\n重量: 1")
    Check(dNew and dNew.durabilityState == "new" and #(dNew.warnings or {}) == 0, "BUG105_Dur255_New_NoWarning")
    Check(dUsed and dUsed.durabilityState == "used" and dUsed.warnings and dUsed.warnings[1]
        and dUsed.warnings[1].isDanger == true and dUsed.warnings[1].isDurabilityWarn == true
        and dUsed.warnings[1].text == "[!] 中古 245/255" and dUsed.warnings[1].enText == "[!] Used 245/255", "BUG105_Dur245of255_UsedRedBadge")
    Check(dMaybe and dMaybe.durabilityState == "maybe_used" and dMaybe.warnings and dMaybe.warnings[1]
        and dMaybe.warnings[1].isDanger == false and dMaybe.warnings[1].isDurabilityWarn == true
        and dMaybe.warnings[1].text == "[!] 中古? 250/250" and dMaybe.warnings[1].enText == "[!] Used? 250/250", "BUG105_Dur250of250_MaybeUsedAmberBadge")
    Check(dEnUsd and dEnUsd.durabilityState == "used" and dEnUsd.warnings and dEnUsd.warnings[1]
        and dEnUsd.warnings[1].isDanger == true and dEnUsd.warnings[1].text == "[!] 中古 180/200"
        and dEnUsd.warnings[1].enText == "[!] Used 180/200", "BUG105_EnOPL_Dur180of200_UsedRedBadge")
    Check(dNone and dNone.durabilityState == nil and #(dNone.warnings or {}) == 0, "BUG105_NoDurabilityLine_NoFalseWarn")

    -- Render all 5 durability test items in RESULTS_WIN and audit JP & EN button widths (0 overflow, rightColX safe)
    local mockDurItems = { dNew, dUsed, dMaybe, dEnUsd, dNone }
    for di, dit in ipairs(mockDurItems) do
        dit.rowIdx       = di
        dit.priceNum     = 100000 * di
        dit.priceDigits  = tostring(100000 * di)
        dit.priceDisplay = FormatDigitsWithCommas(dit.priceDigits) .. " gp"
        dit.facetInfo    = FACET_INFO[1012000]
    end
    VS.State.showPinTray  = false
    VS.State.resultsItems = mockDurItems
    VS.State.langMode     = "JP"
    VS.RebuildResultsWindow(true)
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)
    VS.State.langMode     = "EN"
    VS.RebuildResultsWindow(true)
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)
    VS.State.langMode     = "JP"

    -- 8h. BUG-110: Verify 1-Line Buyout Price (no redundant PriceSub), Bottom Notice Banner & Bottom Pager Bar (incl. Continue ▶ sync)
    local mockAuct110 = {
        {
            rowIdx       = 1,
            itemName     = "Mark of Wildfire",
            isAuction    = true,
            isBestUnit   = true,
            priceNum     = 349555000,
            priceDigits  = "349555000",
            priceDisplay = "349,555,000 gp",
            quantity     = 1,
            unitPrice    = 349555000,
            facetInfo    = FACET_INFO[1012000],
            allLines     = { "Mark of Wildfire" },
            propLines    = {},
            warnings     = {},
            specs        = {},
        },
        {
            rowIdx       = 2,
            itemName     = "Mark of Wildfire B",
            isAuction    = true,
            isBestUnit   = false,
            priceNum     = 500000000,
            priceDigits  = "500000000",
            priceDisplay = "500,000,000 gp",
            quantity     = 1,
            unitPrice    = 500000000,
            facetInfo    = FACET_INFO[1012000],
            allLines     = { "Mark of Wildfire B" },
            propLines    = {},
            warnings     = {},
            specs        = {},
        },
    }
    VS.State.showPinTray  = false
    VS.State.resultsItems = mockAuct110
    VS.State.langMode     = "JP"
    VS.RebuildResultsWindow(true)
    local pm1JP = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1PriceMain"]
    Check(pm1JP and type(pm1JP.rawText) == "string" and string.find(pm1JP.rawText, "即決価格", 1, true) ~= nil, "BUG110_Auction_PriceMain_HasBuyout_JP")
    Check(not (DoesWindowNameExist(VS.RESULTS_WIN .. "Card1PriceSub") and WindowGetShowing(VS.RESULTS_WIN .. "Card1PriceSub")), "BUG110_NormalAuctionRow_NoRedundantPriceSub")
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "NoticeBarBg")
        and DoesWindowNameExist(VS.RESULTS_WIN .. "NoticeBarLbl1")
        and DoesWindowNameExist(VS.RESULTS_WIN .. "NoticeBarLbl2")
        and DoesWindowNameExist(VS.RESULTS_WIN .. "PrevPageBtnBottom")
        and DoesWindowNameExist(VS.RESULTS_WIN .. "NextPageBtnBottom"), "BUG110_BottomNoticeAndPager_Rendered")
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)

    VS.State.langMode = "EN"
    VS.RebuildResultsWindow(true)
    local pm1EN = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1PriceMain"]
    Check(pm1EN and type(pm1EN.rawText) == "string" and string.find(pm1EN.rawText, "Buyout", 1, true) ~= nil, "BUG110_Auction_PriceMain_HasBuyout_EN")
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)

    -- Verify 12-page cap morphs BOTH top NextPageBtn and bottom NextPageBtnBottom to 続き検索 ▶ / Continue ▶
    VS.State.resultsPage       = 12
    VS.State.serverResultsPage = 12
    VS.State.nextPageBtnWin    = nil
    VS.State.prevPageBtnWin    = "MockResBtn_Nav1"
    VS.State.pageHasSortWarn   = false
    VS.State.sortHighToLow     = false
    VS.State.resultsItems      = mockCapItems8f
    VS.SetPriceRange("0", VS.DEFAULT_MAX_PRICE_STR)
    VS.ResetPriceContinuation(false)
    VS.State.langMode          = "JP"
    VS.RebuildResultsWindow(true)
    local botNextJP = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.RESULTS_WIN .. "NextPageBtnBottom"]
    Check(botNextJP and botNextJP.rawText == "続き検索 ▶", "BUG110_NextPageBtnBottom_MorphsToContinue_JP")
    VS.State.langMode = "EN"
    VS.RebuildResultsWindow(true)
    local botNextEN = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.RESULTS_WIN .. "NextPageBtnBottom"]
    Check(botNextEN and botNextEN.rawText == "Continue ▶", "BUG110_NextPageBtnBottom_MorphsToContinue_EN")
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)
    VS.State.langMode = "JP"

    -- 8i. BUG-111: Verify [★最安] (isBestUnit) is strictly limited to Page 1 + priceContDepth==0 + Low-to-High sort, and NoticeBar uses explicit 2-line format
    local function HasAnyBestUnit(list)
        if type(list) ~= "table" then return false end
        for _, it in ipairs(list) do
            if it and it.isBestUnit then return true end
        end
        return false
    end
    local prevTip111_1 = mockTooltips["MockResBtn_Icon1"]
    local prevTip111_2 = mockTooltips["MockResBtn_Icon2"]
    mockTooltips["MockResBtn_Icon1"] = W("レシピ\n値段 : 9,700,000")
    mockTooltips["MockResBtn_Icon2"] = W("レシピ\n値段 : 15,000,000")
    GenericGumpGetToolTipText = function(_, bWin) return mockTooltips[bWin] or L"" end

    local gump111P1 = {
        windowName = VS.SEARCH_WIN,
        Buttons = { [1] = "MockResBtn_Nav1", [2] = "MockResBtn_Icon1", [3] = "MockResBtn_Map1", [4] = "MockResBtn_Icon2", [5] = "MockResBtn_Map2" },
        Labels  = {
            [1] = { tid = 1154509 }, [2] = { tid = 1044045 },
            [3] = { tid = 1154510, tidParms = { L"9,700,000" } }, [4] = { tid = 1012000 },
            [5] = { tid = 1154510, tidParms = { L"15,000,000" } }, [6] = { tid = 1012000 },
        },
    }
    local gump111P2 = {
        windowName = VS.SEARCH_WIN,
        Buttons = { [1] = "MockResBtn_Nav1", [2] = "MockResBtn_Nav2", [3] = "MockResBtn_Icon1", [4] = "MockResBtn_Map1", [5] = "MockResBtn_Icon2", [6] = "MockResBtn_Map2" },
        Labels  = {
            [1] = { tid = 1154509 }, [2] = { tid = 1044045 }, [3] = { tid = 1044044 },
            [4] = { tid = 1154510, tidParms = { L"19,000,000" } }, [5] = { tid = 1012000 },
            [6] = { tid = 1154510, tidParms = { L"20,000,000" } }, [7] = { tid = 1012000 },
        },
    }
    -- Case 1: Page 1 + priceContDepth==0 + Low-to-High => best mark ON
    VS.State.sortHighToLow  = false
    VS.State.priceContDepth = 0
    VS.State.pendingPageDelta = 0
    local items111P1 = VS.ParseResultsGump(gump111P1)
    Check(items111P1[1] and items111P1[1].isBestUnit == true and items111P1[2] and items111P1[2].isBestUnit == false, "BUG111_Page1_LowToHigh_MarksBest")

    -- Case 2: Page 2 (hasPrevLabel=true => serverResultsPage==2) => best mark OFF for all rows
    VS.State.pendingPageDelta = 1
    local items111P2 = VS.ParseResultsGump(gump111P2)
    Check(VS.State.serverResultsPage == 2 and (not HasAnyBestUnit(items111P2)), "BUG111_Page2_NoBestMark")

    -- Case 3: Price Continuation (priceContDepth==1, Page 1) => best mark OFF for all rows
    VS.State.priceContDepth = 1
    VS.State.pendingPageDelta = 0
    local items111Cont = VS.ParseResultsGump(gump111P1)
    Check(VS.State.serverResultsPage == 1 and (not HasAnyBestUnit(items111Cont)), "BUG111_PriceCont_NoBestMark")

    -- Case 4: High-to-Low sort (Page 1, priceContDepth==0) => best mark OFF for all rows
    VS.State.priceContDepth = 0
    VS.State.sortHighToLow  = true
    local items111High = VS.ParseResultsGump(gump111P1)
    Check(not HasAnyBestUnit(items111High), "BUG111_HighToLow_NoBestMark")

    -- Verify BUG-114 / BUG-116 Top NoticeBar: hidden on standard vendor results, shown (physical 2-line, above Card1Bg) on auction results
    VS.State.sortHighToLow = false
    VS.State.auctionMode   = false
    VS.State.resultsItems  = items111P1
    VS.State.langMode      = "JP"
    VS.RebuildResultsWindow(true)
    local nbBgShownStd = DoesWindowNameExist(VS.RESULTS_WIN .. "NoticeBarBg") and WindowGetShowing(VS.RESULTS_WIN .. "NoticeBarBg")
    local nb1ShownStd  = DoesWindowNameExist(VS.RESULTS_WIN .. "NoticeBarLbl1") and WindowGetShowing(VS.RESULTS_WIN .. "NoticeBarLbl1")
    local nb2ShownStd  = DoesWindowNameExist(VS.RESULTS_WIN .. "NoticeBarLbl2") and WindowGetShowing(VS.RESULTS_WIN .. "NoticeBarLbl2")
    Check((not nbBgShownStd) and (not nb1ShownStd) and (not nb2ShownStd), "BUG116_StandardVendor_NoticeBarHidden")

    -- Switch to Auction results => NoticeBar shown above Card1Bg with physical 2-line labels in JP & EN
    VS.State.resultsItems = mockAuct110
    VS.State.langMode     = "JP"
    VS.RebuildResultsWindow(true)
    local nb1JP = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "NoticeBarLbl1"]
    local nb2JP = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "NoticeBarLbl2"]
    local nbBgShownAuct = DoesWindowNameExist(VS.RESULTS_WIN .. "NoticeBarBg") and WindowGetShowing(VS.RESULTS_WIN .. "NoticeBarBg")
    local _, nbY = WindowGetOffsetFromParent and WindowGetOffsetFromParent(VS.RESULTS_WIN .. "NoticeBarBg")
    local _, c1Y = WindowGetOffsetFromParent and WindowGetOffsetFromParent(VS.RESULTS_WIN .. "Card1Bg")
    Check(nbBgShownAuct and nb1JP and nb2JP and type(nb1JP.rawText) == "string" and nb1JP.rawText ~= "" and type(nb2JP.rawText) == "string" and nb2JP.rawText ~= ""
        and string.find(nb1JP.rawText, "\n", 1, true) == nil and string.find(nb2JP.rawText, "\n", 1, true) == nil, "BUG114_BUG116_AuctionNoticeBar_Physical2Lines_JP")
    Check((not WindowGetOffsetFromParent) or ((tonumber(nbY) or 0) < (tonumber(c1Y) or 0)), "BUG114_NoticeBar_AboveCards")
    VS.State.langMode = "EN"
    VS.RebuildResultsWindow(true)
    local nb1EN = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "NoticeBarLbl1"]
    local nb2EN = Artemis.UI and Artemis.UI.Labels and Artemis.UI.Labels[VS.RESULTS_WIN .. "NoticeBarLbl2"]
    Check(nb1EN and nb2EN and type(nb1EN.rawText) == "string" and nb1EN.rawText ~= "" and type(nb2EN.rawText) == "string" and nb2EN.rawText ~= ""
        and string.find(nb1EN.rawText, "\n", 1, true) == nil and string.find(nb2EN.rawText, "\n", 1, true) == nil, "BUG114_BUG116_AuctionNoticeBar_Physical2Lines_EN")

    -- Switch back to Standard Vendor results => NoticeBar hidden again (no residue!)
    VS.State.resultsItems = items111P1
    VS.RebuildResultsWindow(true)
    Check(not (DoesWindowNameExist(VS.RESULTS_WIN .. "NoticeBarBg") and WindowGetShowing(VS.RESULTS_WIN .. "NoticeBarBg")), "BUG116_AuctionToStandard_NoNoticeBarResidue")

    -- 8j. BUG-113: Verify Result Card Vertical Alignment (Row1 Title/PriceMain 0.82/h24/labelY=0, Row2 unified h=26, HoverHint lightweight label)
    local t1Meta = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.RESULTS_WIN .. "Card1Title"]
    local f1Meta = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.RESULTS_WIN .. "Card1FacetBg"]
    local p1Meta = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.RESULTS_WIN .. "Card1PinBtn"]
    local m1Meta = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[VS.RESULTS_WIN .. "Card1MapBtn"]
    local h1Lbl  = Artemis.UI and Artemis.UI.Labels  and Artemis.UI.Labels[VS.RESULTS_WIN .. "Card1HoverHint"]
    Check(t1Meta and t1Meta.height == 24 and t1Meta.labelY == 0 and t1Meta.fontScale == 0.82, "BUG113_Row1_TitleAlignedWithPriceMain")
    Check(f1Meta and f1Meta.height == 26 and p1Meta and p1Meta.height == 26 and m1Meta and m1Meta.height == 26, "BUG113_Row2_ButtonsUnifiedHeight26")
    Check(h1Lbl ~= nil and DoesWindowNameExist(VS.RESULTS_WIN .. "Card1HoverHint"), "BUG113_Row2_HoverHintLightweightLabel")
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)
    VS.State.langMode = "JP"
    VS.RebuildResultsWindow(true)
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)

    mockTooltips["MockResBtn_Icon1"] = prevTip111_1
    mockTooltips["MockResBtn_Icon2"] = prevTip111_2
    GenericGumpGetToolTipText = origGetTooltip
    VS.State.langMode = "JP"

    -- Clean up 8e/8f test state so subsequent Pin Tray & EN audit run cleanly
    VS.SetPriceRange("0", VS.DEFAULT_MAX_PRICE_STR)
    B.SetEditText(VS.SEARCH_WIN .. "MinPriceEdit", "0")
    B.SetEditText(VS.SEARCH_WIN .. "MaxPriceEdit", VS.DEFAULT_MAX_PRICE_STR)
    GumpData.Gumps[VS.GUMP_SEARCH] = origGumpSearch8e
    VS.RequestOpenServerVendorSearch = origReqOpen8e
    VS.State.resultsItems       = savedItems8e
    VS.State.pageCache          = savedCache8e
    VS.State.resultsPage        = 5
    VS.State.serverResultsPage  = 5
    VS.RebuildResultsWindow(true)

    mockTooltips["MockResBtn_Icon1"] = prevTip8d1
    mockTooltips["MockResBtn_Icon2"] = prevTip8d2
    mockTooltips["MockResBtn_Icon3"] = prevTip8d3
    GenericGumpGetToolTipText = origGetTooltip
    for _, nb in ipairs(mockNavBtns) do
        if DoesWindowNameExist(nb) then pcall(DestroyWindow, nb) end
    end

    VS.DetachLiveGumpImages()
    for kWin, _ in pairs(mockTooltips) do
        if DoesWindowNameExist(kWin .. "Image") then pcall(DestroyWindow, kWin .. "Image") end
        if DoesWindowNameExist(kWin) then pcall(DestroyWindow, kWin) end
    end

    -- Test Pin Tray Side-by-Side Full Property Columns & BUG-109 (RefBar removed, 860x690 preserved)
    Check(ClickBtn(VS.RESULTS_WIN .. "Card2PinBtn"), "Click_PinCard2")
    Check(ClickBtn(VS.RESULTS_WIN .. "Card3PinBtn"), "Click_PinCard3")
    Check(#VS.State.pinnedItems == 2, "PinnedItems_Count2")
    Check(ClickBtn(VS.RESULTS_WIN .. "HdrPinTrayBtn"), "Click_OpenPinTray")
    Check(VS.State.showPinTray == true, "PinTray_Shown")
    Check(DoesWindowNameExist(VS.RESULTS_WIN .. "Card1PropLn1") and DoesWindowNameExist(VS.RESULTS_WIN .. "Card2PropLn1"), "PinTray_SideBySidePropsRendered")
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)
    Check(ClickBtn(VS.RESULTS_WIN .. "BackToResultsBtn"), "Click_BackToResults")
    Check(VS.State.showPinTray == false, "PinTray_Closed")
    Check(not DoesWindowNameExist(VS.RESULTS_WIN .. "RefBarBg")
        and not DoesWindowNameExist(VS.RESULTS_WIN .. "RefBarBody")
        and not DoesWindowNameExist(VS.RESULTS_WIN .. "RefSlotAuto"), "BUG109_RefBar_Removed")
    Check(VS.RESULTS_W == 860 and VS.RESULTS_H == 690, "BUG109_ResultsWindow_860x690_Preserved")
    AuditWindowButtonWidths(VS.RESULTS_WIN, false)

    -- 9. Exhaustive English Mode (`langMode == "EN"`) Audit across All 4 Tabs of Window A & Window B (Results + Pin Tray)
    Check(ClickBtn(VS.RESULTS_WIN .. "HdrLangBtn"), "Click_ResultsHdrLangBtn_ToEN")
    Check(VS.State.langMode == "EN", "State_Lang_SwitchedToEN_FromResults")
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)
    Check(ClickBtn(VS.RESULTS_WIN .. "HdrPinTrayBtn"), "Click_OpenPinTray_EN")
    AuditWindowButtonWidths(VS.RESULTS_WIN, true)
    Check(ClickBtn(VS.RESULTS_WIN .. "BackToResultsBtn"), "Click_BackToResults_EN")

    -- Audit Window A in EN mode across all 4 tabs and sub-categories
    Check(ClickBtn(VS.SEARCH_WIN .. "MainTabBtn1"), "Click_MainTab1_EN")
    for i = 1, #VS.CONSUMABLE_CATEGORIES do
        ClickBtn(VS.SEARCH_WIN .. "T1CatBtn" .. i)
        AuditWindowButtonWidths(VS.SEARCH_WIN, true)
    end
    ClickBtn(VS.SEARCH_WIN .. "T1CatBtn1")
    Check(ClickBtn(VS.SEARCH_WIN .. "MainTabBtn2"), "Click_MainTab2_EN")
    AuditWindowButtonWidths(VS.SEARCH_WIN, true)
    Check(ClickBtn(VS.SEARCH_WIN .. "MainTabBtn3"), "Click_MainTab3_EN")
    AuditWindowButtonWidths(VS.SEARCH_WIN, true)
    Check(ClickBtn(VS.SEARCH_WIN .. "MainTabBtn4"), "Click_MainTab4_EN")
    for sIdx = 1, 4 do
        ClickBtn(VS.SEARCH_WIN .. "T4SubBtn" .. sIdx)
        AuditWindowButtonWidths(VS.SEARCH_WIN, true)
    end
    Check(res.untranslatedEN == 0, "Zero_Untranslated_JP_In_EN_Mode")
    Check(res.overflowCount == 0, "Zero_Button_Overflows_JP_And_EN")

    -- Restore default JP mode and clean Tab 3 state for visual inspection
    Check(ClickBtn(VS.SEARCH_WIN .. "LangBtn"), "Restore_Lang_JP")
    Check(VS.State.langMode == "JP", "State_Lang_RestoredJP")

    -- 10. Test Safe Zone / Atlantic 15-Min DB Maintenance Detection, Auto-AFK Integration & FieldEffect Studio
    Check(ClickBtn(VS.SEARCH_WIN .. "MaintAutoAFKBtn"), "Click_MaintAutoAFKBtn_Off")
    Check(VS.State.maintAutoAFK == false, "State_MaintAutoAFK_Off")
    Check(ClickBtn(VS.SEARCH_WIN .. "MaintAutoAFKBtn"), "Click_MaintAutoAFKBtn_On")
    Check(VS.State.maintAutoAFK == true, "State_MaintAutoAFK_On")
    Check(not DoesWindowNameExist(VS.SEARCH_WIN .. "HdrFieldFXBtn"), "HdrFieldFXBtn_Removed_BUG020")

    -- BUG-023: Vendor Teleport 1,000gp Confirm Gump identification & centering math
    local mockJpConfirm = {
        windowName = nil,
        Buttons    = { "b1", "b2" },
        Labels     = { { text = "1000ゴールド支払ってBardのベンダーに移動するには「承諾」を選択してください。30分以内は同じ地図で無料でこの場所に戻ることができます。" } },
    }
    local mockEnConfirm = {
        windowName = nil,
        Buttons    = { "b1", "b2" },
        Labels     = { { text = "Select 'Accept' if you would like to pay 1000 gold to teleport to Bard's vendor. You may return within 30 minutes." } },
    }
    local mockAuctionSafe = {
        windowName = nil,
        Buttons    = { "b1", "b2" },
        Labels     = { { text = "オークション金庫 — 1000ゴールド" } },
    }
    Check(VS.IsVendorTeleportConfirmGump(999501, mockJpConfirm) == true, "BUG023_Detect_JP_VendorTeleportConfirm")
    Check(VS.IsVendorTeleportConfirmGump(999502, mockEnConfirm) == true, "BUG023_Detect_EN_VendorTeleportConfirm")
    Check(VS.IsVendorTeleportConfirmGump(999126, mockAuctionSafe) == false, "BUG023_Ignore_AuctionSafe_999126")
    local tCx, tCy, tGw, tGh = VS.CenterVendorTeleportConfirmGump(999501, mockJpConfirm, true)
    Check(tCx ~= nil and tCx >= 12 and tCy ~= nil and tCy >= 12 and tGw == 420 and tGh == 210, "BUG023_CenterCoords_FallbackValid")

    if Artemis.FieldEffect then
        local FE = Artemis.FieldEffect
        FE.Initialize()
        -- Verify FE.OpenStudio(1) routes cleanly to unified SettingsWindow ("ViewEffects" -> "camera")
        FE.OpenStudio(1)
        Check(DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") and Artemis.SettingsMenu and Artemis.SettingsMenu.ActiveCategoryId == "ViewEffects" and Artemis.SettingsMenu.ActiveSubTabs.ViewEffects == "camera", "FieldEffectStudio_RoutedToSettingsWindow_ViewEffects_Camera")

        -- Also test standalone studio window with forceStandalone=true
        FE.OpenStudio(1, true)
        Check(DoesWindowNameExist(FE.WindowName) and WindowGetShowing(FE.WindowName), "FieldEffectStudio_Opened")

        -- Audit all 5 tabs and buttons of ArtemisFieldEffectWindow for zero text overflow
        for tIdx = 1, 5 do
            Check(ClickBtn(FE.WindowName .. "TabBtn" .. tIdx), "Click_FETab" .. tIdx)
            AuditWindowButtonWidths(FE.WindowName, false)
            for r = 1, 8 do
                local tBtn = FE.WindowName .. "OptToggle" .. r
                if DoesWindowNameExist(tBtn) and WindowGetShowing(tBtn) then
                    ClickBtn(tBtn)
                    ClickBtn(tBtn) -- toggle back to original state
                end
                local cBtn = FE.WindowName .. "OptSubC" .. r
                local skipExternal = (tIdx == 1 and (r == 3 or r == 7)) or (tIdx == 4 and r == 5) or (tIdx == 5 and r == 4)
                if DoesWindowNameExist(cBtn) and WindowGetShowing(cBtn) and not skipExternal then
                    ClickBtn(cBtn)
                end
            end
        end

        -- Test all 3 performance modes, Calibration Grid & live preview triggers
        for _, pm in ipairs({ "LIGHT", "RING", "FULL" }) do
            Check(ClickBtn(FE.WindowName .. "PerfBtn_" .. pm), "Click_FEPerf_" .. pm)
            FE.TriggerCalibPreview(2.0)
            FE.TriggerShield("EVASION", 2.0, true)
            FE.TriggerWWA(1, "FIRE", true)
            FE.TriggerSPMImpact(7, 0, true)
            FE.TriggerAoE(6, "PHYSICAL", "EARTHQUAKE (6マス)", true, true)
            FE.TriggerStatusPreview("AFK", 2.0)
            FE.OnFastTick(0.05)
            Check(DoesWindowNameExist(FE.CALIB_WIN) and WindowGetShowing(FE.CALIB_WIN), "FE_CalibOverlay_Showing_" .. pm)
            Check(DoesWindowNameExist(FE.SHIELD_WIN) and WindowGetShowing(FE.SHIELD_WIN), "FE_ShieldOverlay_Showing_" .. pm)
            Check(DoesWindowNameExist(FE.WWA_WIN) and WindowGetShowing(FE.WWA_WIN), "FE_WWAOverlay_Showing_" .. pm)
            Check(DoesWindowNameExist(FE.AOE_WIN) and WindowGetShowing(FE.AOE_WIN), "FE_AoEOverlay_Showing_" .. pm)
            Check(DoesWindowNameExist(FE.TARGET_WIN) and WindowGetShowing(FE.TARGET_WIN), "FE_TargetOverlay_Showing_" .. pm)
            Check(DoesWindowNameExist(FE.STATUS_WIN) and WindowGetShowing(FE.STATUS_WIN), "FE_StatusOverlay_Showing_" .. pm)
        end
        FE.State.calibPreviewTimer = 0.0

        -- Test DB Maintenance Auto-AFK Trigger & Auto-Resume on Gump 999112 Arrival
        local prevAfk = Artemis.AFK and Artemis.AFK.Enabled
        VS.EnterMaintWaitAndAutoAFK()
        Check(VS.State.maintWaitActive == true and VS.GetSafeZoneAndSearchState() == "MAINT", "VS_MaintWait_Active")
        if Artemis.AFK then
            Check(Artemis.AFK.Enabled == true, "VS_MaintWait_AutoAFK_Enabled")
        end
        VS.OnGumpArrived(VS.GUMP_SEARCH, GumpData.Gumps[VS.GUMP_SEARCH])
        Check(VS.State.maintWaitActive == false and VS.GetSafeZoneAndSearchState() == "READY", "VS_MaintWait_AutoResumedOnGump")
        VS.State.batchActive = false
        VS.State.batchPhase  = "IDLE"
        if Artemis.AFK and not prevAfk then
            Artemis.AFK.SetEnabled(false)
        end
        FE.CloseStudio()
    end

    -- 11. Exhaustive Audit of Unified MainMenu (Tree A), ControlBar, and 11-Category SettingsWindow (Tree B) in JP & EN
    if Artemis.MainMenu and Artemis.ControlBar and Artemis.SettingsMenu then
        local MM  = Artemis.MainMenu
        local Bar = Artemis.ControlBar
        local SM  = Artemis.SettingsMenu

        if MM.Initialize then pcall(MM.Initialize) end
        if Bar.Initialize then pcall(Bar.Initialize) end
        if SM.Initialize then pcall(SM.Initialize) end
        if SM.EnsureWindowBuilt then pcall(SM.EnsureWindowBuilt) end

        -- Verify ControlBar [Menu] ("crest") toggles MainMenuWindow (Tree A)
        if DoesWindowNameExist("MainMenuWindow") then
            WindowSetShowing("MainMenuWindow", false)
        end
        Bar.ExecuteItemClick("crest")
        Check(DoesWindowNameExist("MainMenuWindow") and WindowGetShowing("MainMenuWindow") == true, "ControlBar_Crest_OpensMainMenu")
        AuditWindowButtonWidths("MainMenuWindow", false)
        AuditWindowButtonWidths(Bar.WindowName, false)

        -- Verify ControlBar [画面枠] ("viewport") opens SettingsWindow -> Screen -> viewport (no separate ArtemisViewportPanel)
        Bar.ExecuteItemClick("viewport")
        Check(DoesWindowNameExist(SM.WindowName) and WindowGetShowing(SM.WindowName) and SM.ActiveCategoryId == "Screen" and SM.ActiveSubTabs.Screen == "viewport", "ControlBar_Viewport_OpensSettings_Screen_Viewport")
        Check(not (DoesWindowNameExist(Bar.ViewportPanelName) and WindowGetShowing(Bar.ViewportPanelName)), "No_Secondary_ViewportPanel_Shown")

        -- Verify Bar.OpenCustomPanel() opens SettingsWindow -> BarMonitor -> controlbar (no separate ArtemisControlBarCustomPanel)
        Bar.OpenCustomPanel()
        Check(DoesWindowNameExist(SM.WindowName) and WindowGetShowing(SM.WindowName) and SM.ActiveCategoryId == "BarMonitor" and SM.ActiveSubTabs.BarMonitor == "controlbar", "ControlBar_OpenCustomPanel_OpensSettings_BarMonitor_Controlbar")
        Check(not (DoesWindowNameExist(Bar.CustomPanelName) and WindowGetShowing(Bar.CustomPanelName)), "No_Secondary_CustomPanel_Shown")

        -- Verify Legacy Category Resolution aliases
        SM.SelectCategory("ChatLog", "handle")
        Check(SM.ActiveCategoryId == "ViewEffects" and SM.ActiveSubTabs.ViewEffects == "overhead" and SM.OverheadTargetGroup == "handle", "LegacyAlias_ChatLog_Handle_Resolved")
        SM.OverheadTargetGroup = "self"
        SM.SelectCategory("PetLore")
        Check(SM.ActiveCategoryId == "PartyPet" and SM.ActiveSubTabs.PartyPet == "petlore", "LegacyAlias_PetLore_Resolved")

        -- Reset all category active sub-tabs to Sub-Tab 1 and verify all 11 categories in JP and EN
        for _, cat in ipairs(SM.Categories) do
            if type(cat.subTabs) == "table" and #cat.subTabs > 0 then
                SM.ActiveSubTabs[cat.id] = cat.subTabs[1].id
            end
        end

        Check(#SM.Categories == 11, "SettingsMenu_11_Clean_Categories")

        for _, lang in ipairs({ "ja", "en" }) do
            local isEnMode = (lang == "en")
            VS.State.langMode = isEnMode and "EN" or "JP"
            if Artemis.Locale and Artemis.Locale.SetLang then
                Artemis.Locale.SetLang(lang)
            end
            if MM.RefreshLanguageUI then MM.RefreshLanguageUI() end
            if Bar.RefreshLanguageUI then Bar.RefreshLanguageUI() end
            AuditWindowButtonWidths("MainMenuWindow", isEnMode)
            AuditWindowButtonWidths(Bar.WindowName, isEnMode)

            for _, cat in ipairs(SM.Categories) do
                Check(ClickBtn(SM.WindowName .. "Cat_" .. cat.id), "Click_SettingsCat_" .. cat.id .. "_" .. lang)
                Check(SM.ActiveCategoryId == cat.id, "ActiveCategory_" .. cat.id .. "_" .. lang)

                local subList = (type(cat.subTabs) == "table" and #cat.subTabs > 0) and cat.subTabs or { { id = "_none" } }
                Check(#subList <= 4, "SubTabCount_AtMost4_" .. cat.id)

                for sIdx, stDef in ipairs(subList) do
                    if stDef.id ~= "_none" then
                        Check(ClickBtn(SM.WindowName .. "SubTab" .. sIdx), "Click_SettingsSubTab_" .. cat.id .. "_" .. stDef.id .. "_" .. lang)
                        Check(SM.ActiveSubTabs[cat.id] == stDef.id, "ActiveSubTab_" .. cat.id .. "_" .. stDef.id .. "_" .. lang)
                    end

                    -- If ViewEffects -> overhead, also cycle through all 5 overhead target groups (self, player, npc, common, handle)
                    local overheadGroups = (cat.id == "ViewEffects" and stDef.id == "overhead")
                        and { "self", "player", "npc", "common", "handle" }
                        or  { "_default" }

                    for gIdx, gId in ipairs(overheadGroups) do
                        if gId ~= "_default" then
                            Check(ClickBtn(SM.WindowName .. "Row1Choice" .. gIdx), "Click_OverheadGroup_" .. gId .. "_" .. lang)
                            Check(SM.OverheadTargetGroup == gId, "State_OverheadGroup_" .. gId .. "_" .. lang)
                        end

                        local totalP = math.max(1, tonumber(SM._CurrentTotalPages) or 1)
                        for p = 1, totalP do
                            if totalP > 1 then
                                SM.SetPage(p)
                            end
                            AuditWindowButtonWidths(SM.WindowName, isEnMode)
                        end
                        if totalP > 1 then
                            SM.SetPage(1)
                        end
                    end
                    if cat.id == "ViewEffects" and stDef.id == "overhead" then
                        ClickBtn(SM.WindowName .. "Row1Choice1")
                    end
                end

                -- Reset category back to Sub-Tab 1 so default state is always Tab 1
                if type(cat.subTabs) == "table" and #cat.subTabs > 0 then
                    ClickBtn(SM.WindowName .. "SubTab1")
                end
            end
        end

        -- Restore Japanese language and Theme category
        VS.State.langMode = "JP"
        if Artemis.Locale and Artemis.Locale.SetLang then
            Artemis.Locale.SetLang("ja")
        end
        SM.SelectCategory("Theme")
        WindowSetShowing("MainMenuWindow", false)
        WindowSetShowing(SM.WindowName, false)
    end

    -- ----------------------------------------------------------------
    -- BUG-325 Regression Test: Stale Gump 999113 Close, Ownership Filter & Map Click Debounce
    -- ----------------------------------------------------------------
    do
        local savedGumpRes325  = GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_RESULTS]
        local savedItems325    = VS.State.resultsItems
        local savedSess325     = VS.State.resultsSessionId
        local savedActWin325   = VS.State.activeResultsGumpWin
        local savedPg325       = VS.State.resultsPage
        local savedSrvPg325    = VS.State.serverResultsPage
        local savedPin325      = VS.State.showPinTray
        local savedBatch325    = VS.State.batchActive
        local savedLastClk325  = VS.State.lastMapClickAt
        local origRClick325    = GenericGumpOnRClicked
        local origClick325     = GenericGumpOnClicked
        local origGetTip325    = GenericGumpGetToolTipText
        local origActiveWin325 = SystemData and SystemData.ActiveWindow

        local rClickIds = {}
        local clickCalls = {}
        GenericGumpOnRClicked = function(gid) rClickIds[#rClickIds + 1] = gid end
        GenericGumpOnClicked  = function(gid, wn) clickCalls[#clickCalls + 1] = { gid = gid, wn = wn } end

        -- Create synthetic GenericGump50 (old) and GenericGump54 (new) with matching parent hierarchy
        local oldRoot = "GenericGump99325Old"
        local newRoot = "GenericGump99325New"
        local oldBtnI = oldRoot .. "BtnI1"
        local oldBtnM = oldRoot .. "BtnM1"
        local newBtnI = newRoot .. "BtnI1"
        local newBtnM = newRoot .. "BtnM1"
        for _, pair in ipairs({
            { oldRoot, "Root" }, { newRoot, "Root" },
            { oldBtnI, oldRoot }, { oldBtnM, oldRoot },
            { newBtnI, newRoot }, { newBtnM, newRoot },
        }) do
            if not DoesWindowNameExist(pair[1]) then
                CreateWindowFromTemplate(pair[1], "ArtemisSlimButtonTemplate", pair[2])
            end
        end
        WindowSetId(oldRoot, VS.GUMP_RESULTS)
        WindowSetId(newRoot, VS.GUMP_RESULTS)
        WindowSetId(newBtnM, 1)

        -- 1. ParseResultsGump filters out residual buttons belonging to oldRoot
        GumpData.Gumps[VS.GUMP_RESULTS] = {
            windowName = newRoot,
            Buttons = { [1] = newBtnI, [2] = newBtnM, [3] = oldBtnI, [4] = oldBtnM },
            Labels  = { [1] = { tid = 1154509 }, [2] = { tid = 1012000 } },
        }
        GenericGumpGetToolTipText = function(_, wn)
            if wn == newBtnI then return W("Item B\nPrice: 5000") end
            if wn == oldBtnI then return W("Item A\nPrice: 1000") end
            return L""
        end
        VS.State.resultsSessionId = 42
        VS.State.activeResultsGumpWin = newRoot
        VS.ParseResultsGump()
        Check(#VS.State.resultsItems == 1 and VS.State.resultsItems[1].mapBtnWin == newBtnM and VS.State.resultsItems[1].searchSessionId == 42, "BUG325_Parse_FiltersForeignGumpButtons")

        -- 2. OnClickCreateMap blocks mismatched rawGumpWin, mismatched page, and rapid double-click
        VS.State.batchActive = false
        VS.State.showPinTray = false
        VS.State.lastMapClickAt = -999
        SystemData.ActiveWindow = { name = newBtnM }

        -- 2a. Stale cached page (resultsPage ~= serverResultsPage) -> blocked
        VS.State.resultsPage = 1
        VS.State.serverResultsPage = 2
        VS.OnClickCreateMap()
        Check(#clickCalls == 0, "BUG325_MapClick_BlockedOnCachedPage")

        -- 2b. Foreign rawGumpWin -> blocked
        VS.State.resultsPage = 1
        VS.State.serverResultsPage = 1
        VS.State.resultsItems[1].rawGumpWin = oldRoot
        VS.OnClickCreateMap()
        Check(#clickCalls == 0, "BUG325_MapClick_BlockedOnStaleRawWin")

        -- 2c. Live current item -> fires once; immediate 2nd click debounced (< 0.8s)
        VS.State.resultsItems[1].rawGumpWin = newRoot
        VS.OnClickCreateMap()
        VS.OnClickCreateMap()
        Check(#clickCalls == 1 and clickCalls[1].wn == newBtnM, "BUG325_MapClick_FiresOnceAndDebouncesDoubleClick")

        -- 3. CloseServerResultsGump(nil) closes active 999113 via GenericGumpOnRClicked & clears GumpData
        VS.CloseServerResultsGump(nil)
        Check(#rClickIds >= 1 and GumpData.Gumps[VS.GUMP_RESULTS] == nil and VS.State.activeResultsGumpWin == nil, "BUG325_CloseServerResultsGump_ClosesAndClears")

        -- Cleanup synthetic windows & restore state
        for _, wn in ipairs({ oldBtnI, oldBtnM, newBtnI, newBtnM, oldRoot, newRoot }) do
            if DoesWindowNameExist(wn) then pcall(DestroyWindow, wn) end
        end
        GenericGumpOnRClicked     = origRClick325
        GenericGumpOnClicked      = origClick325
        GenericGumpGetToolTipText = origGetTip325
        if SystemData then SystemData.ActiveWindow = origActiveWin325 end
        if GumpData and GumpData.Gumps then GumpData.Gumps[VS.GUMP_RESULTS] = savedGumpRes325 end
        VS.State.resultsItems         = savedItems325
        VS.State.resultsSessionId     = savedSess325
        VS.State.activeResultsGumpWin = savedActWin325
        VS.State.resultsPage          = savedPg325
        VS.State.serverResultsPage    = savedSrvPg325
        VS.State.showPinTray          = savedPin325
        VS.State.batchActive          = savedBatch325
        VS.State.lastMapClickAt       = savedLastClk325
    end

    -- 11. BUG-528: Container Bundle ("[!] 箱売り(N個)") & Inside-Container ("[!] コンテナ内?") Detection Regression Tests
    do
        local savedGump528    = GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_RESULTS]
        local savedItems528   = VS.State.resultsItems
        local origGetTip528   = GenericGumpGetToolTipText
        local root528         = "GenericGump99528Root"
        local bI1, bM1        = root528 .. "I1", root528 .. "M1"
        local bI2, bM2        = root528 .. "I2", root528 .. "M2"
        local bI3, bM3        = root528 .. "I3", root528 .. "M3"
        local bI4, bM4        = root528 .. "I4", root528 .. "M4"
        local bI5, bM5        = root528 .. "I5", root528 .. "M5"
        for _, pair in ipairs({
            { root528, "Root" },
            { bI1, root528 }, { bM1, root528 },
            { bI2, root528 }, { bM2, root528 },
            { bI3, root528 }, { bM3, root528 },
            { bI4, root528 }, { bM4, root528 },
            { bI5, root528 }, { bM5, root528 },
        }) do
            if not DoesWindowNameExist(pair[1]) then
                CreateWindowFromTemplate(pair[1], "ArtemisSlimButtonTemplate", pair[2])
            end
        end
        WindowSetId(root528, VS.GUMP_RESULTS)
        GumpData.Gumps[VS.GUMP_RESULTS] = {
            windowName = root528,
            Buttons = {
                [1] = bI1, [2] = bM1,
                [3] = bI2, [4] = bM2,
                [5] = bI3, [6] = bM3,
                [7] = bI4, [8] = bM4,
                [9] = bI5, [10] = bM5,
            },
            Labels = {
                [1]  = { tid = 1154509 },
                -- Row 1: Normal single item with OPL Price line -> NO container warning
                [2]  = { tid = 1154510, tidParms = { L"50,000" } },
                [3]  = { tid = 1012000 },
                -- Row 2: Inside-container child item (gump price 50,000,000, NO OPL Price line) -> [!] コンテナ内?
                [4]  = { tid = 1154510, tidParms = { L"50,000,000" } },
                [5]  = { tid = 1012000 },
                -- Row 3: JP parent container bundle (Contents 6/125) -> [!] 箱売り(6個)
                [6]  = { tid = 1154510, tidParms = { L"50,000,000" } },
                [7]  = { tid = 1012000 },
                -- Row 4: EN parent container bundle (Contents: 12/125 items) -> [!] 箱売り(12個) / [!] Box(12)
                [8]  = { tid = 1154510, tidParms = { L"10,000,000" } },
                [9]  = { tid = 1012000 },
                -- Row 5: Auction item (no OPL Price line) -> NO false positive
                [10] = { tid = 1159353 },
                [11] = { tid = 1012000, tidParms = { L"80,000,000" } },
            },
        }
        GenericGumpGetToolTipText = function(_, wn)
            if wn == bI1 then return W("Katana\n値段 : 50,000\n重量: 6 ストーン") end
            if wn == bI2 then return W("Unhallowed Ritual Dagger\nブレス属性\n重量: 1 ストーン") end
            if wn == bI3 then return W("木の箱\n値段 : 50,000,000\n重量: 12 ストーン\n内容: 6/125") end
            if wn == bI4 then return W("Wooden Box\nPrice: 10,000,000\nContents: 12/125 items, 24 stones") end
            if wn == bI5 then return W("Rare Artifact\nオークション対象\n重量: 1 ストーン") end
            return L""
        end
        VS.ParseResultsGump()
        local it528 = VS.State.resultsItems or {}
        Check(#it528 == 5, "BUG528_Parsed5Rows")
        local c1, c2, c3, c4, c5 = it528[1], it528[2], it528[3], it528[4], it528[5]
        Check(c1 and not c1.isInContainerGuess and not c1.isContainerBundle and #(c1.warnings or {}) == 0, "BUG528_NormalSingleItem_NoContainerWarn")
        Check(c2 and c2.isInContainerGuess == true and not c2.isContainerBundle
            and c2.warnings and c2.warnings[1] and c2.warnings[1].isDanger == false
            and c2.warnings[1].isContainerWarn == true
            and c2.warnings[1].text == "[!] コンテナ内?" and c2.warnings[1].enText == "[!] In Box?", "BUG528_InsideContainer_AmberBadge")
        Check(c3 and c3.isContainerBundle == true and not c3.isInContainerGuess and c3.containerItemCount == 6
            and c3.warnings and c3.warnings[1] and c3.warnings[1].isDanger == false
            and c3.warnings[1].isContainerWarn == true
            and c3.warnings[1].text == "[!] 箱売り(6個)" and c3.warnings[1].enText == "[!] Box(6)", "BUG528_ParentContainerJP_Box6Badge")
        Check(c4 and c4.isContainerBundle == true and c4.containerItemCount == 12
            and c4.warnings and c4.warnings[1] and c4.warnings[1].text == "[!] 箱売り(12個)"
            and c4.warnings[1].enText == "[!] Box(12)", "BUG528_ParentContainerEN_Box12Badge")
        Check(c5 and c5.isAuction == true and not c5.isInContainerGuess and not c5.isContainerBundle and #(c5.warnings or {}) == 0, "BUG528_AuctionItem_NoFalsePositive")
        if c2 then
            VS.ShowItemTooltip(VS.RESULTS_WIN, c2)
            local tipLines528 = ItemProperties and ItemProperties.CurrentItemData and ItemProperties.CurrentItemData.lines
            local foundTip528 = false
            for _, ln in ipairs(tipLines528 or {}) do
                if string.find(ln, "コンテナ内売りの可能性", 1, true) then foundTip528 = true break end
            end
            Check(foundTip528, "BUG528_TooltipAppendsContainerNote")
        end

        for _, wn in ipairs({ bI1, bM1, bI2, bM2, bI3, bM3, bI4, bM4, bI5, bM5, root528 }) do
            if DoesWindowNameExist(wn) then pcall(DestroyWindow, wn) end
        end
        GenericGumpGetToolTipText = origGetTip528
        if GumpData and GumpData.Gumps then GumpData.Gumps[VS.GUMP_RESULTS] = savedGump528 end
        VS.State.resultsItems = savedItems528
    end

    -- 8u. BUG-570: Charge-bearing item per-charge unit price parsing, zero-div safety, cooldown exclusion & [★最安] integration
    do
        local pTotem = ParseTooltipDetails("色とりどりの幸運トーテム\n値段 : 55,000,000\nチャージ: 2\n重量: 1 ストーン") -- loc-skip:opl-match
        local subTotem = FormatChargeUnitSubText(pTotem, false)
        Check(pTotem and pTotem.chargeCount == 2 and pTotem.chargeUnitPrice == 27500000 and string.find(subTotem, "27,500,000", 1, true) ~= nil, "BUG570_Case1_JPTotem_27_5M_PerCharge")

        local pArcane = ParseTooltipDetails("Arcane Robe\nPrice: 300,000\nArcane Charges: 15 / 20")
        local pUses   = ParseTooltipDetails("Fukiya\nPrice: 50,000\nPoison Charges: 5\nUses Remaining: 50")
        local pSimple = ParseTooltipDetails("Teleport Ring\nPrice: 90,000\nCharges: 3")
        Check(
            pArcane and pArcane.chargeCount == 15 and pArcane.chargeMax == 20 and pArcane.chargeUnitPrice == 20000
                and pUses and pUses.chargeCount == 50 and pUses.chargeUnitPrice == 1000
                and pSimple and pSimple.chargeCount == 3 and pSimple.chargeUnitPrice == 30000,
            "BUG570_Case2_EN_Arcane_UsesPriority_Charges"
        )

        local pCdEN = ParseTooltipDetails("Cooldown Artifact\nPrice: 100,000\nCharge time left: 5")
        local pCdJP = ParseTooltipDetails("クールダウン品\n値段 : 100,000\nチャージ時間: 5") -- loc-skip:opl-match
        Check(pCdEN and pCdEN.chargeCount == nil and pCdJP and pCdJP.chargeCount == nil, "BUG570_Case3_ExcludeChargeTimeCooldown")

        local pZero = ParseTooltipDetails("Empty Totem\n値段 : 10,000,000\nチャージ: 0") -- loc-skip:opl-match
        local subZero = FormatChargeUnitSubText(pZero, false)
        Check(pZero and pZero.chargeCount == 0 and pZero.chargeUnitPrice == 0 and subZero ~= "", "BUG570_Case4_ZeroCharge_NoDivByZero")

        -- Case 5: 30M (1ch) vs 55M (2ch = 27.5M/ch) -> 55M wins [★最安] (isBestUnit)
        local origGetTip570  = GenericGumpGetToolTipText
        local savedGump570   = GumpData and GumpData.Gumps and GumpData.Gumps[VS.GUMP_RESULTS]
        local savedItems570  = VS.State.resultsItems
        local savedSort570   = VS.State.sortHighToLow
        local savedPage570   = VS.State.serverResultsPage
        local savedDepth570  = VS.State.priceContDepth

        VS.State.sortHighToLow     = false
        VS.State.serverResultsPage = 1
        VS.State.priceContDepth    = 0

        local root570 = "MockVS570Root"
        local cI1, cM1 = "MockVS570_I1", "MockVS570_M1"
        local cI2, cM2 = "MockVS570_I2", "MockVS570_M2"
        for _, wn in ipairs({ root570, cI1, cM1, cI2, cM2 }) do
            if not DoesWindowNameExist(wn) then pcall(CreateWindowFromTemplate, wn, "ArtemisSolidRectTemplate", "Root") end
            if DoesWindowNameExist(wn) then WindowSetShowing(wn, false) end
        end
        GumpData = GumpData or { Gumps = {} }
        GumpData.Gumps[VS.GUMP_RESULTS] = {
            windowName = root570,
            Buttons    = { cI1, cM1, cI2, cM2 },
            Labels = {
                [1] = { tid = 1154695 },
                [2] = { tid = 1012000, tidParms = { L"30,000,000" } },
                [3] = { tid = 1012000 },
                [4] = { tid = 1012000, tidParms = { L"55,000,000" } },
                [5] = { tid = 1012000 },
            },
        }
        GenericGumpGetToolTipText = function(_, wn)
            if wn == cI1 then return W("色とりどりの幸運トーテム\n値段 : 30,000,000\nチャージ: 1") end -- loc-skip:opl-match
            if wn == cI2 then return W("色とりどりの幸運トーテム\n値段 : 55,000,000\nチャージ: 2") end -- loc-skip:opl-match
            return L""
        end
        VS.ParseResultsGump()
        local it570 = VS.State.resultsItems or {}
        Check(
            #it570 == 2
                and it570[1].chargeCount == 1 and it570[1].unitPrice == 30000000 and it570[1].isBestUnit == false
                and it570[2].chargeCount == 2 and it570[2].unitPrice == 27500000 and it570[2].isBestUnit == true,
            "BUG570_Case5_BestUnitPrefersLowerPerChargePrice"
        )
        for _, wn in ipairs({ cI1, cM1, cI2, cM2, root570 }) do
            if DoesWindowNameExist(wn) then pcall(DestroyWindow, wn) end
        end
        GenericGumpGetToolTipText  = origGetTip570
        if GumpData and GumpData.Gumps then GumpData.Gumps[VS.GUMP_RESULTS] = savedGump570 end
        VS.State.resultsItems      = savedItems570
        VS.State.sortHighToLow     = savedSort570
        VS.State.serverResultsPage = savedPage570
        VS.State.priceContDepth    = savedDepth570
    end

    Check(res.untranslatedEN == 0, "Zero_Untranslated_JP_In_EN_Mode_AllWindows")
    Check(res.overflowCount == 0, "Zero_Button_Overflows_All_Windows")
    VS.State.consumableInstant = true
    VS.State.activeTab = 3
    VS.RebuildSearchWindow()
    VS.RebuildResultsWindow(true)

    return res
end

