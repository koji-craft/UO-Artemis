----------------------------------------------------------------
-- Artemis Astronomical Britannia Clock, Dual Moons & World Time Gump
-- File: Modules/ChronoClock.lua
--
-- Features:
-- 1. Britannia In-Game Clock (12x speed: 5 real sec = 1 UO min, 2 real hrs = 1 UO day)
--    with X-coordinate longitude offset, 8 canonical time periods, and live real-time
--    countdown to Sunrise / Daytime / Sunset / Midnight (plus Dungeon darkness detection).
-- 2. Automatic Subserver Calibration (SYNC): Hooks System/Chat log messages from
--    in-game Clocks (Cliloc 1042950..1042958), NPC "time" replies, and Spyglass
--    moon observations (1008146..1008153) to eliminate OSI subserver drift to 0 min.
-- 3. Visual 3D Dual Moon Phase Display: Pearlescent Silver Trammel & Crimson-Amber
--    Felucca 8-phase spherical moon sprites (ui_chrono_celestial_atlas).
-- 4. Shard Local Time (with automatic US / EU / AU Daylight Saving Time) + Japan Time (JST).
-- 5. Free Proportional Resize (50%..130% via drag grip & context menu), Full/Compact
--    layout toggle, Frameless floating mode, Position lock, and SnapUtils integration.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ChronoClock = Artemis.ChronoClock or {}

local CC = Artemis.ChronoClock

CC.WindowName        = "ArtemisChronoClock"
CC.VISIBLE_KEY       = "ArtemisChrono_Visible"
CC.COMPACT_KEY       = "ArtemisChrono_Compact"
CC.FRAMELESS_KEY     = "ArtemisChrono_Frameless"
CC.POS_LOCK_KEY      = "ArtemisChrono_PosLocked"
CC.SCALE_KEY         = "ArtemisChrono_ScalePct"
CC.OPACITY_KEY       = "ArtemisChrono_BgOpacityPct"
CC.TZ_OVERRIDE_KEY   = "ArtemisChrono_TzOverride"
CC.SYNC_OFFSET_KEY   = "ArtemisChrono_SyncMinOffset"
CC.SYNC_ACTIVE_KEY   = "ArtemisChrono_SyncActive"
CC.TRAM_SYNC_KEY     = "ArtemisChrono_TramPhaseOffset"
CC.FEL_SYNC_KEY      = "ArtemisChrono_FelPhaseOffset"

CC.FULL_W            = 288
CC.FULL_H            = 162
CC.COMPACT_W         = 278
CC.COMPACT_H         = 80
CC.MIN_SCALE_PCT     = 50
CC.MAX_SCALE_PCT     = 130
CC.SCALE_CHOICES     = { 50, 65, 80, 90, 100, 115, 130 }
CC.OPACITY_CHOICES   = { -1, 0, 25, 50, 75, 100 }

-- Britannia Epoch: 1997-09-01 00:00:00 UTC = 873072000 Unix seconds
CC.WORLD_START_UTC   = 873072000
CC.SEC_PER_UO_MIN    = 5

CC.ATLAS_TEX         = "ui_chrono_celestial_atlas"
CC.CELL_PX           = 64

CC.IsMouseOver       = false
CC.LastLogScanIdx    = -1
CC.PendingPeriodTid  = nil
CC.PendingPeriodAt   = 0
CC.LocalizedTidCache = nil
CC.CustomSprites     = {}
CC._LastRenderState  = {}

local function W(str)
	if type(str) == "wstring" then
		return str
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function IsEn()
	return (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

----------------------------------------------------------------
-- 1. Persistence Helpers (with In-Memory Store Fallback)
----------------------------------------------------------------
CC._MemStore = CC._MemStore or {}

function CC.LoadBool(key, defaultVal)
	if CC._MemStore[key] ~= nil then
		return CC._MemStore[key] == true
	end
	if Interface and Interface.LoadBoolean then
		local v = Interface.LoadBoolean(key, defaultVal)
		if v ~= nil then
			CC._MemStore[key] = (v == true)
			return v == true
		end
	end
	return defaultVal == true
end

function CC.SaveBool(key, val)
	local b = (val == true)
	CC._MemStore[key] = b
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(key, b)
	end
end

function CC.LoadNum(key, defaultVal)
	if CC._MemStore[key] ~= nil then
		return tonumber(CC._MemStore[key]) or defaultVal
	end
	if Interface and Interface.LoadNumber then
		local v = Interface.LoadNumber(key, defaultVal)
		if v ~= nil then
			local n = tonumber(v) or defaultVal
			CC._MemStore[key] = n
			return n
		end
	end
	return defaultVal
end

function CC.SaveNum(key, val)
	local n = tonumber(val) or 0
	CC._MemStore[key] = n
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(key, n)
	end
end

function CC.LoadStr(key, defaultVal)
	if CC._MemStore[key] ~= nil and CC._MemStore[key] ~= "" then
		return tostring(CC._MemStore[key])
	end
	if Interface and Interface.LoadString then
		local v = Interface.LoadString(key, defaultVal)
		if v and v ~= "" then
			CC._MemStore[key] = v
			return v
		end
	end
	return defaultVal
end

function CC.SaveStr(key, val)
	local s = tostring(val or "")
	CC._MemStore[key] = s
	if Interface and Interface.SaveString then
		Interface.SaveString(key, s)
	end
end

----------------------------------------------------------------
-- 2. Calendar, DST & Timezone Math (32-Bit Float Exact: Zero Precision Loss!)
--    NOTE: UOSA.exe compiles Lua 5.1 with 32-bit `float` (`LUA_NUMBER = float`,
--    24-bit mantissa = exact integers up to 16,777,216). Storing 10-digit Unix
--    timestamps (~1.79e9) directly loses ±64s (ULP=128s). By decomposing every
--    instant into `(days1970, secOfDay)` (`~20,775` and `0..86,399`), all values
--    remain < 750,000 and achieve 1-second bit-exact precision!
----------------------------------------------------------------
function CC.NormalizeDaysSec(days1970, secOfDay)
	local d = math.floor(tonumber(days1970) or 0)
	local s = math.floor(tonumber(secOfDay) or 0)
	if s < 0 or s >= 86400 then
		local shift = math.floor(s / 86400)
		d = d + shift
		s = s - (shift * 86400)
		if s < 0 then
			s = s + 86400
			d = d - 1
		end
	end
	return d, s
end

-- Howard Hinnant's O(1) exact `days_from_civil` (1970-01-01 = day 0; max intermediate < 750,000)
function CC.DaysFromCivil1970(year, month, day)
	local y = math.floor(tonumber(year) or 2026)
	local m = math.floor(tonumber(month) or 1)
	local d = math.floor(tonumber(day) or 1)
	if m <= 2 then
		y = y - 1
	end
	local era = math.floor((y >= 0 and y or (y - 399)) / 400)
	local yoe = y - (era * 400)
	local mp  = m + (m > 2 and -3 or 9)
	local doy = math.floor((153 * mp + 2) / 5) + d - 1
	local doe = (yoe * 365) + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
	return (era * 146097) + doe - 719468
end

-- Civil date & HMS from `(days1970, secOfDay)` (max intermediate < 750,000)
function CC.DaysSecToCivil(days1970, secOfDay)
	local days, rem = CC.NormalizeDaysSec(days1970, secOfDay)
	local hh = math.floor(rem / 3600)
	rem = rem - (hh * 3600)
	local mm = math.floor(rem / 60)
	local ss = rem - (mm * 60)

	-- Day of week: 1970-01-01 was Thursday (4); 0 = Sunday .. 6 = Saturday
	local dow = (days + 4) % 7
	if dow < 0 then dow = dow + 7 end

	local z = days + 719468
	local era = math.floor((z >= 0 and z or (z - 146096)) / 146097)
	local doe = z - era * 146097
	local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
	local y = yoe + era * 400
	local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
	local mp = math.floor((5 * doy + 2) / 153)
	local d = doy - math.floor((153 * mp + 2) / 5) + 1
	local m = mp + (mp < 10 and 3 or -9)
	if m <= 2 then
		y = y + 1
	end
	return y, m, d, hh, mm, ss, dow
end

function CC.UnixToCivil(tsSec)
	local sec = math.floor(tonumber(tsSec) or 0)
	local days = math.floor(sec / 86400)
	local rem = sec - (days * 86400)
	return CC.DaysSecToCivil(days, rem)
end

-- N-th Sunday (1..5) or Last Sunday of a month
local function NthSundayDay(year, month, nth)
	-- Compute weekday of 1st of month via Sakamoto's formula
	local t = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 }
	local yy = year
	if month < 3 then yy = yy - 1 end
	local dow1 = (yy + math.floor(yy / 4) - math.floor(yy / 100) + math.floor(yy / 400) + t[month] + 1) % 7
	local firstSun = 1 + ((7 - dow1) % 7)
	if nth == "last" then
		local daysInMonth = 31
		if month == 4 or month == 6 or month == 9 or month == 11 then
			daysInMonth = 30
		elseif month == 2 then
			local leap = ((year % 4 == 0 and year % 100 ~= 0) or (year % 400 == 0))
			daysInMonth = leap and 29 or 28
		end
		local d = firstSun + 28
		if d > daysInMonth then d = d - 7 end
		return d
	end
	return firstSun + (nth - 1) * 7
end

-- US Daylight Saving Time: 2nd Sunday in March 02:00 standard -> 1st Sunday in November 02:00 DST
function CC.IsUsDst(utcDays, utcSecOfDay, stdOffsetHours)
	local y, m, d, hh = CC.DaysSecToCivil(utcDays, utcSecOfDay + (stdOffsetHours * 3600))
	if m < 3 or m > 11 then return false end
	if m > 3 and m < 11 then return true end
	if m == 3 then
		local sun2 = NthSundayDay(y, 3, 2)
		if d > sun2 then return true end
		if d < sun2 then return false end
		return hh >= 2
	else
		-- November: 02:00 EDT == 01:00 EST!
		local sun1 = NthSundayDay(y, 11, 1)
		if d < sun1 then return true end
		if d > sun1 then return false end
		return hh < 1
	end
end

-- EU Daylight Saving Time: Last Sunday in March 01:00 UTC -> Last Sunday in October 01:00 UTC
function CC.IsEuDst(utcDays, utcSecOfDay)
	local y, m, d, hh = CC.DaysSecToCivil(utcDays, utcSecOfDay)
	if m < 3 or m > 10 then return false end
	if m > 3 and m < 10 then return true end
	if m == 3 then
		local lastSun = NthSundayDay(y, 3, "last")
		if d > lastSun then return true end
		if d < lastSun then return false end
		return hh >= 1
	else
		local lastSun = NthSundayDay(y, 10, "last")
		if d < lastSun then return true end
		if d > lastSun then return false end
		return hh < 1
	end
end

-- Australia (Sydney/Melbourne Oceania shard): 1st Sunday in October 02:00 AEST -> 1st Sunday in April 02:00 AEST (03:00 AEDT)
function CC.IsAuDst(utcDays, utcSecOfDay)
	local y, m, d, hh = CC.DaysSecToCivil(utcDays, utcSecOfDay + (10 * 3600))
	if m > 4 and m < 10 then return false end
	if m > 10 or m < 4 then return true end
	if m == 10 then
		local sun1 = NthSundayDay(y, 10, 1)
		if d > sun1 then return true end
		if d < sun1 then return false end
		return hh >= 2
	else
		local sun1 = NthSundayDay(y, 4, 1)
		if d < sun1 then return true end
		if d > sun1 then return false end
		return hh < 2
	end
end

CC.TZ_PROFILES = {
	JP   = { id = "JP",   stdOff = 9,   dstRule = "none", stdTag = "JST",  dstTag = "JST",  jpLabel = "日本 (JST)",            enLabel = "Japan (JST)",       maintUtcH = 0,  maintDurMin = 30 },
	USE  = { id = "USE",  stdOff = -5,  dstRule = "us",   stdTag = "EST",  dstTag = "EDT",  jpLabel = "米国東部 (Atlantic等)", enLabel = "US East (EST/EDT)", maintUtcH = 9,  maintDurMin = 45 },
	USC  = { id = "USC",  stdOff = -6,  dstRule = "us",   stdTag = "CST",  dstTag = "CDT",  jpLabel = "米国中部 (Origin等)",   enLabel = "US Central",        maintUtcH = 11, maintDurMin = 45 },
	USW  = { id = "USW",  stdOff = -8,  dstRule = "us",   stdTag = "PST",  dstTag = "PDT",  jpLabel = "米国西部 (Pacific等)",  enLabel = "US West (PST/PDT)", maintUtcH = 13, maintDurMin = 45 },
	EU   = { id = "EU",   stdOff = 0,   dstRule = "eu",   stdTag = "GMT",  dstTag = "BST",  jpLabel = "欧州 (Europa等)",       enLabel = "Europe (GMT/BST)",  maintUtcH = 5,  maintDurMin = 30 },
	EUC  = { id = "EUC",  stdOff = 1,   dstRule = "eu",   stdTag = "CET",  dstTag = "CEST", jpLabel = "中欧 (Drachenfels)",    enLabel = "Central EU (CET)",  maintUtcH = 5,  maintDurMin = 30 },
	OCE  = { id = "OCE",  stdOff = 10,  dstRule = "au",   stdTag = "AEST", dstTag = "AEDT", jpLabel = "豪州 (Oceania)",        enLabel = "Oceania (AEST)",    maintUtcH = 20, maintDurMin = 30 },
}

-- Canonical OSI shardNum -> { name, tzProfile }
CC.SHARD_BY_ID = {
	[0]  = { name = "Atlantic",         tz = "USE" },
	[1]  = { name = "Lake Superior",    tz = "USC" },
	[2]  = { name = "Pacific",          tz = "USW" },
	[3]  = { name = "Great Lakes",      tz = "USC" },
	[5]  = { name = "Baja",             tz = "USW" },
	[6]  = { name = "Chesapeake",       tz = "USE" },
	[7]  = { name = "Napa Valley",      tz = "USW" },
	[8]  = { name = "Catskills",        tz = "USE" },
	[9]  = { name = "Sonoma",           tz = "USW" },
	[10] = { name = "Lake Austin",      tz = "USC" },
	[12] = { name = "Siege Perilous",   tz = "USC" },
	[14] = { name = "Legends",          tz = "USC" },
	[16] = { name = "Sakura",           tz = "JP"  },
	[18] = { name = "Mugen",            tz = "JP"  },
	[19] = { name = "Oceania",          tz = "OCE" },
	[20] = { name = "Yamato",           tz = "JP"  },
	[21] = { name = "Asuka",            tz = "JP"  },
	[22] = { name = "Wakoku",           tz = "JP"  },
	[23] = { name = "Hokuto",           tz = "JP"  },
	[24] = { name = "Europa",           tz = "EU"  },
	[25] = { name = "Drachenfels",      tz = "EUC" },
	[26] = { name = "Formosa",          tz = "JP"  },
	[27] = { name = "Izumo",            tz = "JP"  },
	[28] = { name = "Arirang",          tz = "JP"  },
	[29] = { name = "Balhae",           tz = "JP"  },
	[31] = { name = "Mizuho",           tz = "JP"  },
	[45] = { name = "Origin",           tz = "USC" },
	[47] = { name = "New Legacy S2",    tz = "USE" },
	[54] = { name = "Test Center 1",    tz = "USE" },
	[61] = { name = "JPN New Legacy S2", tz = "JP" },
}

function CC.ResolveActiveShardInfo()
	-- 1. Check if SystemInfoWindow telemetry matched exact window title ShardName!
	local teleShard = (Artemis.SystemInfo and Artemis.SystemInfo.GetMatchedShardName and Artemis.SystemInfo.GetMatchedShardName()) or ""
	local shardId = -1
	if UserData and UserData.Settings and UserData.Settings.Login and UserData.Settings.Login.lastShardSelected ~= nil then
		shardId = tonumber(UserData.Settings.Login.lastShardSelected) or -1
	end

	local shardName = teleShard
	local tzId = nil

	-- Check SystemData.Login.shardList if populated by C++
	if shardId >= 0 and SystemData and SystemData.Login and type(SystemData.Login.shardList) == "table" then
		for _, sh in pairs(SystemData.Login.shardList) do
			if type(sh) == "table" and tonumber(sh.shardNum) == shardId then
				if shardName == "" and sh.shardName then
					shardName = (type(sh.shardName) == "wstring") and (Artemis.S and Artemis.S(sh.shardName) or WStringToString(sh.shardName)) or tostring(sh.shardName)
				end
				break
			end
		end
	end

	if shardName ~= "" then
		local low = string.lower(shardName)
		if string.find(low, "atlantic", 1, true) or string.find(low, "chesapeake", 1, true) or string.find(low, "catskills", 1, true) or string.find(low, "tc", 1, true) or string.find(low, "test", 1, true) then
			tzId = "USE"
		elseif string.find(low, "pacific", 1, true) or string.find(low, "baja", 1, true) or string.find(low, "sonoma", 1, true) or string.find(low, "napa", 1, true) then
			tzId = "USW"
		elseif string.find(low, "origin", 1, true) or string.find(low, "great lakes", 1, true) or string.find(low, "legends", 1, true) or string.find(low, "siege", 1, true) or string.find(low, "lake", 1, true) then
			tzId = "USC"
		elseif string.find(low, "europa", 1, true) then
			tzId = "EU"
		elseif string.find(low, "drachenfels", 1, true) then
			tzId = "EUC"
		elseif string.find(low, "oceania", 1, true) then
			tzId = "OCE"
		elseif string.find(low, "asuka", 1, true) or string.find(low, "yamato", 1, true) or string.find(low, "izumo", 1, true) or string.find(low, "hokuto", 1, true) or string.find(low, "wakoku", 1, true) or string.find(low, "mizuho", 1, true) or string.find(low, "sakura", 1, true) or string.find(low, "mugen", 1, true) or string.find(low, "jpn", 1, true) then
			tzId = "JP"
		end
	end

	local byId = CC.SHARD_BY_ID[shardId]
	if byId then
		if shardName == "" then shardName = byId.name end
		if not tzId then tzId = byId.tz end
	end

	local overrideTz = CC.LoadStr(CC.TZ_OVERRIDE_KEY, "AUTO")
	if overrideTz ~= "AUTO" and CC.TZ_PROFILES[overrideTz] then
		tzId = overrideTz
	end
	if not tzId or not CC.TZ_PROFILES[tzId] then
		tzId = "JP"
	end
	if shardName == "" then
		shardName = (tzId == "USE" and "US-East") or (tzId == "JP" and "JP Shard") or tzId
	end
	return shardName, CC.TZ_PROFILES[tzId], (overrideTz ~= "AUTO")
end

function CC.ComputeZoneTime(utcDays, profile, optUtcSecOfDay)
	local d1970, sOfDay
	if optUtcSecOfDay ~= nil then
		d1970, sOfDay = CC.NormalizeDaysSec(utcDays, optUtcSecOfDay)
	else
		local sec = math.floor(tonumber(utcDays) or 0)
		d1970 = math.floor(sec / 86400)
		sOfDay = sec - (d1970 * 86400)
		d1970, sOfDay = CC.NormalizeDaysSec(d1970, sOfDay)
	end
	local isDst = false
	if profile.dstRule == "us" then
		isDst = CC.IsUsDst(d1970, sOfDay, profile.stdOff)
	elseif profile.dstRule == "eu" then
		isDst = CC.IsEuDst(d1970, sOfDay)
	elseif profile.dstRule == "au" then
		isDst = CC.IsAuDst(d1970, sOfDay)
	end
	local effOffset = profile.stdOff + (isDst and 1 or 0)
	local tag = isDst and profile.dstTag or profile.stdTag
	local y, m, d, hh, mm, ss = CC.DaysSecToCivil(d1970, sOfDay + (effOffset * 3600))
	return hh, mm, ss, m, d, tag, effOffset, isDst
end

----------------------------------------------------------------
-- 3. Britannia Time, Day/Night & Dual Moon Phases Calculation
----------------------------------------------------------------
CC.MOON_PHASES = {
	[0] = { jp = "三日月 (Waxing)", en = "Waxing Cres.", shortJp = "三日月", shortEn = "WaxCres" },
	[1] = { jp = "上弦の月",        en = "First Quarter", shortJp = "上弦",   shortEn = "1st Qtr" },
	[2] = { jp = "十三夜 (満ち欠け)", en = "Waxing Gib.",  shortJp = "十三夜", shortEn = "WaxGib"  },
	[3] = { jp = "満月 (Full Moon)", en = "Full Moon",    shortJp = "満月",   shortEn = "Full"    },
	[4] = { jp = "十六夜 (欠け始め)", en = "Waning Gib.",  shortJp = "十六夜", shortEn = "WanGib"  },
	[5] = { jp = "下弦の月",        en = "Last Quarter", shortJp = "下弦",   shortEn = "LastQtr" },
	[6] = { jp = "二十六夜 (残月)",  en = "Waning Cres.", shortJp = "二十六夜", shortEn = "WanCres" },
	[7] = { jp = "新月 (New Moon)", en = "New Moon",     shortJp = "新月",   shortEn = "New"     },
}

-- Returns 1-second exact `(utcDays1970, utcSecOfDay)` without 32-bit float rounding!
function CC.GetCurrentUtcDaysAndSec()
	if GetCurrentDateTime then
		local ok, ts, y1900, mon0, mday, locH, locM, locS = pcall(GetCurrentDateTime)
		if ok and y1900 ~= nil and mday ~= nil and locH ~= nil then
			local locYear = 1900 + (tonumber(y1900) or 126)
			local locMon  = 1 + (tonumber(mon0) or 0)
			local locDay  = tonumber(mday) or 1
			local lh      = tonumber(locH) or 0
			local lm      = tonumber(locM) or 0
			local ls      = tonumber(locS) or 0
			local locDays = CC.DaysFromCivil1970(locYear, locMon, locDay)
			local locSec  = (lh * 3600) + (lm * 60) + ls

			-- 946684800 (2000-01-01 00:00:00 UTC, days1970=10957) is 14445*65536 (bit-exact in 32-bit float!).
			-- Dividing by 60 keeps numbers ~14.1M (< 16.77M exact limit), giving OS timezone offset within ±1.1m,
			-- which rounds to the exact 15-minute world timezone offset with zero error!
			local osOffMin = 540
			if type(ts) == "number" and ts > 946684800 then
				local utcMin2000Approx = (ts - 946684800) / 60.0
				local locMin2000 = ((locDays - 10957) * 1440) + (lh * 60) + lm
				local diffMin = locMin2000 - utcMin2000Approx
				if diffMin >= -840 and diffMin <= 900 then
					osOffMin = math.floor((diffMin + 7.5) / 15) * 15
				end
			end
			return CC.NormalizeDaysSec(locDays, locSec - (osOffMin * 60))
		elseif ok and type(ts) == "number" and ts > 0 then
			local sec = math.floor(ts)
			local d = math.floor(sec / 86400)
			return d, sec - (d * 86400)
		end
	end
	return 20775, 43200
end

-- Returns exact `unixSec % 100000` (0..99,999s) in 32-bit float (since 125 * 86400 = 10,800,000 = 108 * 100,000)
function CC.GetCurrentUnixMod100k()
	local d, s = CC.GetCurrentUtcDaysAndSec()
	return (((d % 125) * 86400) + s) % 100000
end

function CC.GetPlayerCoords()
	local pl = WindowData and WindowData.PlayerLocation
	if pl then
		return tonumber(pl.x) or 1323, tonumber(pl.y) or 1624, tonumber(pl.facet) or 0
	end
	return 1323, 1624, 0
end

function CC.IsDungeonLocation(x, y, facet)
	-- Trammel (0) & Felucca (1) dungeon region lies at X >= 5120, Y < 2304 (Lost Lands is Y >= 2304)
	if (facet == 0 or facet == 1) and x >= 5120 and y < 2304 then
		return true
	end
	-- Malas (3) Doom/Bedlam/Labyrinth interiors: X < 512
	if facet == 3 and x < 512 then
		return true
	end
	return false
end

function CC.ComputeBritanniaSnapshot()
	local utcDays, utcSecOfDay = CC.GetCurrentUtcDaysAndSec()
	local px, py, facet = CC.GetPlayerCoords()
	local isSynced = CC.LoadBool(CC.SYNC_ACTIVE_KEY, false)
	local syncOffMin = isSynced and CC.LoadNum(CC.SYNC_OFFSET_KEY, 0) or 0

	-- Every UTC midnight since 1997-09-01 00:00:00 UTC is an exact integer multiple of
	-- 17,280 UO minutes (17280 = 12 * 1440 = 72 * 240 = 216 * 80).
	-- Using `utcSecOfDay` (0..86,399 => rawUoMinOfDay 0..17,279) keeps all math < 25,000
	-- for 100% bit-exact integer precision inside UOSA's 32-bit float Lua VM!
	local rawUoMin = math.floor(utcSecOfDay / CC.SEC_PER_UO_MIN)
	local subSecInMin = utcSecOfDay - (rawUoMin * CC.SEC_PER_UO_MIN)

	local totalMin = rawUoMin + (facet * 320) + math.floor(px / 16) + syncOffMin
	local dayMin = totalMin % 1440
	if dayMin < 0 then dayMin = dayMin + 1440 end

	local uoHour = math.floor(dayMin / 60)
	local uoMin  = dayMin % 60

	-- 12-hour format
	local h12 = uoHour % 12
	if h12 == 0 then h12 = 12 end
	local ampm = (uoHour < 12) and "AM" or "PM"

	-- Period label (Cliloc 1042950..1042957) & Sky state
	local periodJp, periodEn
	if uoHour == 0 then
		periodJp, periodEn = "丑三つ時", "Witching Hour"
	elseif uoHour < 4 then
		periodJp, periodEn = "真夜中", "Middle of Night"
	elseif uoHour < 8 then
		periodJp, periodEn = "早朝", "Early Morning"
	elseif uoHour < 12 then
		periodJp, periodEn = "午前", "Late Morning"
	elseif uoHour == 12 then
		periodJp, periodEn = "正午ごろ", "Around Noon"
	elseif uoHour < 16 then
		periodJp, periodEn = "午後", "Afternoon"
	elseif uoHour < 20 then
		periodJp, periodEn = "夕方", "Early Evening"
	else
		periodJp, periodEn = "夜遅く", "Late at Night"
	end

	-- Sky brightness state & countdown to next transition (in real seconds)
	local inDungeon = CC.IsDungeonLocation(px, py, facet)
	local skyIdx, skyTagJp, skyTagEn, skyCol, nextUoMin, nextLabelJp, nextLabelEn
	if inDungeon then
		skyIdx      = 4 -- Dungeon emblem
		skyTagJp    = "ダンジョン (常時暗闇)"
		skyTagEn    = "Dungeon (Dark)"
		skyCol      = { r = 198, g = 132, b = 255 }
		nextUoMin   = (dayMin < 360) and 360 or ((dayMin < 1320) and 1320 or 1800)
		nextLabelJp = "地上時間"
		nextLabelEn = "Surface"
	elseif dayMin < 240 then
		skyIdx      = 3 -- Night crescent
		skyTagJp    = "深夜 (暗闇)"
		skyTagEn    = "Deep Night"
		skyCol      = { r = 128, g = 185, b = 255 }
		nextUoMin   = 240
		nextLabelJp = "夜明まで"
		nextLabelEn = "Dawn in"
	elseif dayMin < 360 then
		skyIdx      = 1 -- Dawn sunrise
		skyTagJp    = "夜明け (薄明)"
		skyTagEn    = "Sunrise"
		skyCol      = { r = 255, g = 212, b = 112 }
		nextUoMin   = 360
		nextLabelJp = "昼まで"
		nextLabelEn = "Day in"
	elseif dayMin < 1320 then
		skyIdx      = 0 -- Radiant Sun
		skyTagJp    = "昼間 (快晴)"
		skyTagEn    = "Daytime"
		skyCol      = { r = 255, g = 218, b = 88 }
		nextUoMin   = 1320
		nextLabelJp = "日没まで"
		nextLabelEn = "Dusk in"
	else
		skyIdx      = 2 -- Dusk sunset
		skyTagJp    = "日没 (夕暮れ)"
		skyTagEn    = "Sunset"
		skyCol      = { r = 255, g = 148, b = 96 }
		nextUoMin   = 1440
		nextLabelJp = "深夜まで"
		nextLabelEn = "Night in"
	end

	local remUoMin = nextUoMin - dayMin
	local remRealSec = math.max(0, (remUoMin * CC.SEC_PER_UO_MIN) - subSecInMin)

	-- Dual Moon Phases (Trammel: mapIndex 1 => divisor 30; Felucca: mapIndex 0 => divisor 10)
	local tramTotal = rawUoMin + 320 + math.floor(px / 16) + syncOffMin
	local felTotal  = rawUoMin + 0   + math.floor(px / 16) + syncOffMin
	local tramOff   = CC.LoadNum(CC.TRAM_SYNC_KEY, 0)
	local felOff    = CC.LoadNum(CC.FEL_SYNC_KEY, 0)
	local tramPhase = (math.floor(tramTotal / 30) + tramOff) % 8
	local felPhase  = (math.floor(felTotal / 10)  + felOff)  % 8
	if tramPhase < 0 then tramPhase = tramPhase + 8 end
	if felPhase < 0 then felPhase = felPhase + 8 end

	return {
		utcDays     = utcDays,
		utcSecOfDay = utcSecOfDay,
		px          = px,
		py          = py,
		facet       = facet,
		inDungeon   = inDungeon,
		isSynced    = isSynced,
		syncOffMin  = syncOffMin,
		uoHour      = uoHour,
		uoMin       = uoMin,
		h12         = h12,
		ampm        = ampm,
		periodJp    = periodJp,
		periodEn    = periodEn,
		skyIdx      = skyIdx,
		skyTagJp    = skyTagJp,
		skyTagEn    = skyTagEn,
		skyCol      = skyCol,
		remRealSec  = remRealSec,
		nextLabelJp = nextLabelJp,
		nextLabelEn = nextLabelEn,
		tramPhase   = tramPhase,
		felPhase    = felPhase,
	}
end

----------------------------------------------------------------
-- 4. Automatic System/Chat Log Calibration (Clock & Spyglass)
----------------------------------------------------------------
function CC.BuildTidLookup()
	if CC.LocalizedTidCache then return CC.LocalizedTidCache end
	local cache = { periods = {}, moons = {} }
	if GetStringFromTid then
		-- 1042950..1042957: 8 time periods (MUST use Artemis.S for UTF-16 -> UTF-8 so Japanese Clilocs aren't truncated to 1-byte Latin-1!)
		for tid = 1042950, 1042957 do
			local ok, ws = pcall(GetStringFromTid, tid)
			if ok and ws and ws ~= L"" then
				local rawS = (Artemis.S and Artemis.S(ws)) or WStringToString(ws)
				local s = string.gsub(rawS, "^%s*(.-)%s*$", "%1")
				if string.len(s) >= 2 then
					cache.periods[tid] = s
				end
			end
		end
		-- 1008146..1008153: 8 moon phases
		for idx = 0, 7 do
			local tid = 1008146 + idx
			local ok, ws = pcall(GetStringFromTid, tid)
			if ok and ws and ws ~= L"" then
				local rawS = (Artemis.S and Artemis.S(ws)) or WStringToString(ws)
				local s = string.gsub(rawS, "^%s*(.-)%s*$", "%1")
				if string.len(s) >= 2 then
					cache.moons[idx] = s
				end
			end
		end
	end
	CC.LocalizedTidCache = cache
	return cache
end

local ENGLISH_PERIOD_FALLBACK = {
	[1042950] = "witching hour",
	[1042951] = "middle of the night",
	[1042952] = "early in the morning",
	[1042953] = "late in the morning",
	[1042954] = "around noon",
	[1042955] = "afternoon",
	[1042956] = "early in the evening",
	[1042957] = "late at night",
}

function CC.Convert12hAndPeriodTo24h(h12, mm, periodTid)
	local h = tonumber(h12) or 12
	local m = tonumber(mm) or 0
	if h < 1 or h > 12 or m < 0 or m > 59 then return nil, nil end
	local isPm = false
	if periodTid == 1042954 or periodTid == 1042955 or periodTid == 1042956 or periodTid == 1042957 then
		isPm = true
	end
	local h24
	if isPm then
		h24 = (h == 12) and 12 or (h + 12)
	else
		h24 = (h == 12) and 0 or h
	end
	return h24, m
end

function CC.ProcessLogLineForSync(lineUtf8)
	if type(lineUtf8) ~= "string" or lineUtf8 == "" then return end
	local cache = CC.BuildTidLookup()
	local low = string.lower(lineUtf8)
	local now = (Interface and Interface.TimeSinceLogin) or 0

	-- 1. Check period message (1042950..1042957)
	for tid = 1042950, 1042957 do
		local locStr = cache.periods[tid]
		local engKey = ENGLISH_PERIOD_FALLBACK[tid]
		if (locStr and string.find(lineUtf8, locStr, 1, true)) or (engKey and string.find(low, engKey, 1, true)) then
			CC.PendingPeriodTid = tid
			CC.PendingPeriodAt  = now
			break
		end
	end

	-- 2. Check exact clock line ("10:24 to be exact" / Japanese Cliloc 1042958)
	if CC.PendingPeriodTid and (now - CC.PendingPeriodAt) <= 3.0 then
		local hStr, mStr = string.match(lineUtf8, "(%d%d?):(%d%d)")
		if hStr and mStr and (string.find(low, "exact", 1, true) or string.find(lineUtf8, "正確", 1, true) or (now - CC.PendingPeriodAt) <= 0.5) then
			local obsH, obsM = CC.Convert12hAndPeriodTo24h(tonumber(hStr), tonumber(mStr), CC.PendingPeriodTid)
			if obsH ~= nil then
				local _, utcSecOfDay = CC.GetCurrentUtcDaysAndSec()
				local px, _, facet = CC.GetPlayerCoords()
				local rawUoMin = math.floor(utcSecOfDay / CC.SEC_PER_UO_MIN)
				local uncalibDayMin = (rawUoMin + (facet * 320) + math.floor(px / 16)) % 1440
				if uncalibDayMin < 0 then uncalibDayMin = uncalibDayMin + 1440 end
				local targetDayMin = obsH * 60 + obsM
				local diff = targetDayMin - uncalibDayMin
				if diff > 720 then diff = diff - 1440 end
				if diff < -720 then diff = diff + 1440 end

				CC.SaveNum(CC.SYNC_OFFSET_KEY, diff)
				CC.SaveBool(CC.SYNC_ACTIVE_KEY, true)
				CC.PendingPeriodTid = nil
				CC.UpdateDisplay(true)
				return
			end
		end
	end

	-- 3. Check Spyglass Moon Phase line ("Trammel : ..." / "Felucca : ...")
	local isTram = (string.find(lineUtf8, "Trammel :", 1, true) ~= nil)
	local isFel  = (not isTram) and (string.find(lineUtf8, "Felucca :", 1, true) ~= nil)
	if isTram or isFel then
		for idx = 0, 7 do
			local mStr = cache.moons[idx]
			if mStr and string.find(lineUtf8, mStr, 1, true) then
				local _, utcSecOfDay = CC.GetCurrentUtcDaysAndSec()
				local px = CC.GetPlayerCoords()
				local syncOffMin = CC.LoadBool(CC.SYNC_ACTIVE_KEY, false) and CC.LoadNum(CC.SYNC_OFFSET_KEY, 0) or 0
				local rawUoMin = math.floor(utcSecOfDay / CC.SEC_PER_UO_MIN)
				if isTram then
					local baseP = math.floor((rawUoMin + 320 + math.floor(px / 16) + syncOffMin) / 30) % 8
					CC.SaveNum(CC.TRAM_SYNC_KEY, (idx - baseP) % 8)
				else
					local baseP = math.floor((rawUoMin + math.floor(px / 16) + syncOffMin) / 10) % 8
					CC.SaveNum(CC.FEL_SYNC_KEY, (idx - baseP) % 8)
				end
				CC.UpdateDisplay(true)
				break
			end
		end
	end
end

local CHRONO_WATCH_LOGS = { "System", "Chat" }

function CC.OnSystemLogUpdated()
	if not (TextLogGetNumEntries and TextLogGetEntry) then return end
	-- BUG-578 (PB-15): Track per-log unread cursor & tail signature so each event decodes only newly arrived lines
	CC._LogCursor = CC._LogCursor or {}
	for _, logName in ipairs(CHRONO_WATCH_LOGS) do
		local okN, total = pcall(TextLogGetNumEntries, logName)
		if okN and type(total) == "number" and total > 0 then
			local cur = CC._LogCursor[logName]
			local startIdx = nil
			local okTail, tailTs, _, tailW = pcall(TextLogGetEntry, logName, total - 1)
			local tailSig = (okTail and tailW) and (tostring(tailTs or "") .. ":" .. tostring(wstring.len(tailW))) or nil
			if not cur then
				startIdx = math.max(0, total - 4)
			elseif total > cur.count then
				startIdx = math.max(cur.count, total - 8)
			elseif total < cur.count then
				startIdx = math.max(0, total - 4)
			elseif tailSig ~= cur.tailSig or tailW ~= cur.tailW then
				-- Ring buffer full & shifted: scan up to 4 newest lines after matching previous tail
				startIdx = math.max(0, total - 4)
				if cur.tailW then
					for probe = total - 2, math.max(0, total - 6), -1 do
						local okP, pTs, _, pW = pcall(TextLogGetEntry, logName, probe)
						if okP and pW == cur.tailW and tostring(pTs or "") == cur.tailTs then
							startIdx = probe + 1
							break
						end
					end
				end
			end
			CC._LogCursor[logName] = {
				count   = total,
				tailSig = tailSig,
				tailTs  = okTail and tostring(tailTs or "") or "",
				tailW   = okTail and tailW or nil,
			}
			if startIdx and startIdx < total then
				for i = startIdx, total - 1 do
					local okE, _, _, textW = pcall(TextLogGetEntry, logName, i)
					if okE and textW and textW ~= L"" then
						local s = Artemis.S and Artemis.S(textW) or WStringToString(textW)
						CC.ProcessLogLineForSync(s)
					end
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 5. UI Construction & Dynamic Layout (Full ⇔ Compact + Free Resize)
----------------------------------------------------------------
local function CreateSmoothAtlasSprite(parent, name, x, y, w, h)
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisSmoothSpriteTemplate", parent)
	end
	WindowSetDimensions(name, w, h)
	WindowClearAnchors(name)
	WindowAddAnchor(name, "topleft", parent, "topleft", x, y)
	DynamicImageSetTextureDimensions(name, CC.CELL_PX, CC.CELL_PX)
	DynamicImageSetTextureScale(name, 1.0)
	DynamicImageSetTexture(name, CC.ATLAS_TEX, 0, 0)
	WindowSetShowing(name, true)
	CC.CustomSprites[name] = true
	return name
end

local function CreateHeaderIconBtn(btnName, texName, clickFn, rClickFn, tipJp, tipEn)
	local win = CC.WindowName
	if not DoesWindowNameExist(btnName) then
		CreateWindowFromTemplate(btnName, "ArtemisHeaderIconButtonTemplate", win)
	end
	WindowSetDimensions(btnName, 21, 18)
	if DoesWindowNameExist(btnName .. "Label") then
		LabelSetText(btnName .. "Label", L"")
		WindowSetShowing(btnName .. "Label", false)
	end
	if DoesWindowNameExist(btnName .. "Icon") then
		DynamicImageSetTextureDimensions(btnName .. "Icon", 64, 64)
		DynamicImageSetTextureScale(btnName .. "Icon", 1.0)
		DynamicImageSetTexture(btnName .. "Icon", texName, 0, 0)
		WindowSetDimensions(btnName .. "Icon", 15, 15)
		WindowSetShowing(btnName .. "Icon", true)
	end
	if Artemis.UI and Artemis.UI.Buttons then
		Artemis.UI.Buttons[btnName] = {
			name            = btnName,
			parentWindow    = win,
			rootWindow      = win,
			isIconButton    = true,
			hasCustomBg     = true,
			hasCustomBorder = true,
			iconSize        = 15,
			iconSourceSize  = 64,
			style           = "default",
			bg              = { r = 24, g = 34, b = 48, a = 0.92 },
			border          = { r = 70, g = 92, b = 120, a = 0.95 },
			hoverBg         = { r = 42, g = 64, b = 96, a = 0.98 },
			hoverBorder     = { r = 255, g = 255, b = 255, a = 1.0 },
			onClick         = clickFn,
			onRClick        = rClickFn or function() CC.OpenContextMenu() end,
			onHover         = function()
				if Tooltips and Tooltips.CreateTextOnlyTooltip then
					Tooltips.CreateTextOnlyTooltip(btnName, W(IsEn() and tipEn or tipJp))
					Tooltips.Finalize()
					Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
				end
			end,
		}
	end
end

function CC.GetSavedScalePct()
	local pct = math.floor(CC.LoadNum(CC.SCALE_KEY, 100) + 0.5)
	return math.max(CC.MIN_SCALE_PCT, math.min(CC.MAX_SCALE_PCT, pct))
end

function CC.ApplyScale(scalePct)
	local win = CC.WindowName
	if not DoesWindowNameExist(win) then return end
	local pct = math.max(CC.MIN_SCALE_PCT, math.min(CC.MAX_SCALE_PCT, math.floor((tonumber(scalePct) or 100) + 0.5)))
	CC.SaveNum(CC.SCALE_KEY, pct)

	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local effScale = baseScale * (pct / 100.0)
	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, effScale, true)
	else
		WindowSetScale(win, effScale)
	end
	for spName, _ in pairs(CC.CustomSprites) do
		if DoesWindowNameExist(spName) then
			WindowSetScale(spName, effScale)
		end
	end
end

function CC.BeginDragResize()
	local win = CC.WindowName
	if not DoesWindowNameExist(win) or CC.LoadBool(CC.POS_LOCK_KEY, false) then
		return
	end
	if not (WindowUtils and WindowUtils.BeginResize) then
		return
	end
	local compact = CC.LoadBool(CC.COMPACT_KEY, false)
	local baseW = compact and CC.COMPACT_W or CC.FULL_W
	local baseH = compact and CC.COMPACT_H or CC.FULL_H
	local oldScale = tonumber(WindowGetScale(win)) or 1.0

	local minW = math.floor((baseW * 0.50) / math.max(0.2, oldScale) + 0.5)
	local minH = math.floor((baseH * 0.50) / math.max(0.2, oldScale) + 0.5)

	WindowUtils.BeginResize(win, "topleft", minW, minH, true, function(resizedWin)
		if not DoesWindowNameExist(resizedWin) then return end
		local newUnscaledW = tonumber((WindowGetDimensions(resizedWin))) or baseW
		local visualPxW = newUnscaledW * oldScale
		local baseUiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local newPct = math.floor(((visualPxW / (baseW * baseUiScale)) * 100.0) + 0.5)
		newPct = math.max(CC.MIN_SCALE_PCT, math.min(CC.MAX_SCALE_PCT, newPct))

		WindowSetDimensions(resizedWin, baseW, baseH)
		if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[resizedWin] then
			Artemis.UI.Windows[resizedWin].width  = baseW
			Artemis.UI.Windows[resizedWin].height = baseH
		end
		CC.ApplyScale(newPct)
		CC.RebuildLayout()
		CC.UpdateDisplay(true)
	end)
end

function CC.ApplyHeaderAndChromeVisibility()
	local win = CC.WindowName
	if not DoesWindowNameExist(win) then return end
	local frameless = CC.LoadBool(CC.FRAMELESS_KEY, false)
	local isLocked  = CC.LoadBool(CC.POS_LOCK_KEY, false)
	local opPct     = CC.LoadNum(CC.OPACITY_KEY, -1)

	local alpha
	if opPct >= 0 then
		alpha = math.max(0.0, math.min(1.0, opPct / 100.0))
	else
		alpha = frameless and 0.0 or 0.90
	end

	if DoesWindowNameExist(win .. "BG") then
		WindowSetShowing(win .. "BG", alpha > 0.01)
		WindowSetAlpha(win .. "BG", alpha)
	end
	if DoesWindowNameExist(win .. "Border") then
		WindowSetShowing(win .. "Border", (not frameless) and alpha > 0.05)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetShowing(win .. "Accent", not frameless)
	end

	local showHdr = (not frameless) or CC.IsMouseOver
	for _, sfx in ipairs({ "HeaderIcon", "Title", "BtnMode", "BtnFrame", "BtnPosLock", "BtnClose" }) do
		if DoesWindowNameExist(win .. sfx) then
			WindowSetShowing(win .. sfx, showHdr)
		end
	end
	if DoesWindowNameExist(win .. "BtnResizeGrip") then
		WindowSetShowing(win .. "BtnResizeGrip", (not isLocked) and showHdr)
	end
	if DoesWindowNameExist(win .. "BtnPosLockIcon") then
		DynamicImageSetTexture(win .. "BtnPosLockIcon", isLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked", 0, 0)
	end
end

function CC.RebuildLayout()
	local win = CC.WindowName
	if not DoesWindowNameExist(win) then return end
	local compact  = CC.LoadBool(CC.COMPACT_KEY, false)
	local isLocked = CC.LoadBool(CC.POS_LOCK_KEY, false)
	local w = compact and CC.COMPACT_W or CC.FULL_W
	local h = compact and CC.COMPACT_H or CC.FULL_H

	WindowSetDimensions(win, w, h)
	WindowSetMovable(win, not isLocked)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].width   = w
		Artemis.UI.Windows[win].height  = h
		Artemis.UI.Windows[win].movable = not isLocked
	end

	-- Position Header Buttons on top-right
	local btnOrder = { "BtnMode", "BtnFrame", "BtnPosLock", "BtnClose" }
	local startX = w - (#btnOrder * 23) - 4
	for i, sfx in ipairs(btnOrder) do
		local bn = win .. sfx
		if DoesWindowNameExist(bn) then
			WindowClearAnchors(bn)
			WindowAddAnchor(bn, "topleft", win, "topleft", startX + (i - 1) * 23, 4)
		end
	end

	-- Resize Grip at bottom-right
	if DoesWindowNameExist(win .. "BtnResizeGrip") then
		WindowClearAnchors(win .. "BtnResizeGrip")
		WindowAddAnchor(win .. "BtnResizeGrip", "bottomright", win, "bottomright", -2, -2)
	end

	-- Toggle Full vs Compact cards & sprites
	for _, fullElem in ipairs({ "TramCard", "FelCard", "TramOrb", "FelOrb", "TramTitle", "TramPhase", "FelTitle", "FelPhase", "DivReal" }) do
		if DoesWindowNameExist(win .. fullElem) then
			WindowSetShowing(win .. fullElem, not compact)
		end
	end
	for _, cmpElem in ipairs({ "CmpTramOrb", "CmpFelOrb" }) do
		if DoesWindowNameExist(win .. cmpElem) then
			WindowSetShowing(win .. cmpElem, compact)
		end
	end

	if DoesWindowNameExist(win .. "BritPeriod") then
		local bpW = compact and 168 or 142
		WindowSetDimensions(win .. "BritPeriod", math.floor(bpW / 0.68 + 0.5), math.floor(16 / 0.68 + 0.5))
	end
	if DoesWindowNameExist(win .. "RealShardText") then
		WindowClearAnchors(win .. "RealShardText")
		WindowAddAnchor(win .. "RealShardText", "topleft", win, "topleft", 10, compact and 58 or 138)
	end
	if DoesWindowNameExist(win .. "RealJstText") then
		WindowClearAnchors(win .. "RealJstText")
		WindowAddAnchor(win .. "RealJstText", "topleft", win, "topleft", compact and 152 or 162, compact and 58 or 138)
	end

	CC._LastRenderState = {}
	CC.ApplyHeaderAndChromeVisibility()
	CC.ApplyScale(CC.GetSavedScalePct())
end

function CC.BuildWindow()
	local UI = Artemis.UI
	if not UI then return end
	local win = CC.WindowName
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
	CC.CustomSprites = {}
	CC._LastRenderState = {}

	local isVis    = CC.LoadBool(CC.VISIBLE_KEY, false)
	local isLocked = CC.LoadBool(CC.POS_LOCK_KEY, false)
	local compact  = CC.LoadBool(CC.COMPACT_KEY, false)
	local w        = compact and CC.COMPACT_W or CC.FULL_W
	local h        = compact and CC.COMPACT_H or CC.FULL_H

	UI.CreateWindow({
		name           = win,
		width          = w,
		height         = h,
		point          = "topleft",
		x              = 320,
		y              = 160,
		visible        = isVis,
		movable        = not isLocked,
		savePos        = true,
		accent         = { r = 235, g = 195, b = 95, a = 1.0 },
		onRClick       = function() CC.OpenContextMenu() end,
		onMouseOver    = function()
			CC.IsMouseOver = true
			CC.ApplyHeaderAndChromeVisibility()
			CC.ShowHoverTooltip()
		end,
		onMouseOverEnd = function()
			CC.IsMouseOver = false
			CC.ApplyHeaderAndChromeVisibility()
			if Tooltips and Tooltips.ClearTooltip then
				pcall(Tooltips.ClearTooltip)
			elseif ItemProperties and ItemProperties.ClearMouseOverItem then
				pcall(ItemProperties.ClearMouseOverItem)
			end
		end,
	})

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[win] = true
	end

	-- Header 3D Pocket-Clock Icon + Title
	if not DoesWindowNameExist(win .. "HeaderIcon") then
		CreateWindowFromTemplate(win .. "HeaderIcon", "ArtemisSmoothSpriteTemplate", win)
	end
	WindowSetDimensions(win .. "HeaderIcon", 16, 16)
	WindowClearAnchors(win .. "HeaderIcon")
	WindowAddAnchor(win .. "HeaderIcon", "topleft", win, "topleft", 7, 5)
	DynamicImageSetTextureDimensions(win .. "HeaderIcon", 64, 64)
	DynamicImageSetTextureScale(win .. "HeaderIcon", 1.0)
	DynamicImageSetTexture(win .. "HeaderIcon", "ui_icon_cb_clock", 0, 0)
	CC.CustomSprites[win .. "HeaderIcon"] = true

	UI.CreateLabel(win, win .. "Title", {
		text      = "CHRONO",
		x         = 26,
		y         = 5,
		width     = 148,
		height    = 18,
		fontScale = 0.74,
		color     = { r = 242, g = 212, b = 128 },
	})

	CreateHeaderIconBtn(win .. "BtnMode", "ui_icon_sysmon_layout",
		function() CC.ToggleCompactMode() end, nil,
		"表示切替 (フル天文表示 ⇔ コンパクト2行)", "Toggle Full / Compact Mode")

	CreateHeaderIconBtn(win .. "BtnFrame", "ui_icon_sysmon_frame",
		function() CC.ToggleFramelessMode() end,
		function() CC.OpenContextMenu() end,
		"左クリック: 枠なし表示切替 | 右クリック: 詳細メニュー", "Left: Toggle Frame | Right: Options")

	CreateHeaderIconBtn(win .. "BtnPosLock", "ui_icon_pos_unlocked",
		function() CC.TogglePosLock() end, nil,
		"位置・リサイズ固定ロック ON / OFF", "Lock / Unlock Position & Resize")

	CreateHeaderIconBtn(win .. "BtnClose", "ui_icon_sysmon_close",
		function() CC.SetVisible(false) end, nil,
		"時計ガンプを閉じる", "Close Clock Gump")

	-- Row 1: Britannia Time + Sky State Orb + Countdown
	CreateSmoothAtlasSprite(win, win .. "SkyOrb", 8, 25, 32, 32)

	UI.CreateLabel(win, win .. "BritTime", {
		text      = "12:00",
		x         = 44,
		y         = 24,
		width     = 136,
		height    = 18,
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 248, g = 250, b = 255 },
	})

	UI.CreateLabel(win, win .. "BritPeriod", {
		text      = "正午ごろ",
		x         = 44,
		y         = 42,
		width     = 142,
		height    = 16,
		fontScale = 0.68,
		wordWrap  = false,
		color     = { r = 165, g = 205, b = 242 },
	})

	UI.CreateLabel(win, win .. "Countdown", {
		text      = "",
		x         = 176,
		y         = 25,
		width     = 104,
		height    = 16,
		align     = "right",
		fontScale = 0.68,
		wordWrap  = false,
		color     = { r = 255, g = 216, b = 102 },
	})

	UI.CreateLabel(win, win .. "SyncBadge", {
		text      = "",
		x         = 176,
		y         = 42,
		width     = 104,
		height    = 15,
		align     = "right",
		fontScale = 0.66,
		wordWrap  = false,
		color     = { r = 88, g = 238, b = 185 },
	})

	-- Compact-Mode Mini 3D Moon Orbs (shown only in Compact mode!)
	CreateSmoothAtlasSprite(win, win .. "CmpTramOrb", 220, 28, 22, 22)
	CreateSmoothAtlasSprite(win, win .. "CmpFelOrb",  246, 29, 21, 21)

	-- Full-Mode Dual Moon Phase Cards (y = 62..126)
	UI.CreateCard(win, win .. "TramCard", {
		x      = 8,
		y      = 61,
		width  = 133,
		height = 66,
		bg     = { r = 18, g = 26, b = 40, a = 0.85 },
		border = { r = 82, g = 115, b = 158, a = 0.85 },
	})
	CreateSmoothAtlasSprite(win, win .. "TramOrb", 14, 72, 42, 42)
	UI.CreateLabel(win, win .. "TramTitle", {
		text      = "TRAMMEL",
		x         = 58,
		y         = 69,
		width     = 80,
		height    = 16,
		fontScale = 0.68,
		wordWrap  = false,
		color     = { r = 188, g = 222, b = 255 },
	})
	UI.CreateLabel(win, win .. "TramPhase", {
		text      = "満月",
		x         = 58,
		y         = 88,
		width     = 80,
		height    = 22,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 240, g = 246, b = 255 },
	})

	UI.CreateCard(win, win .. "FelCard", {
		x      = 147,
		y      = 61,
		width  = 133,
		height = 66,
		bg     = { r = 28, g = 20, b = 26, a = 0.85 },
		border = { r = 148, g = 86, b = 74, a = 0.85 },
	})
	CreateSmoothAtlasSprite(win, win .. "FelOrb", 153, 74, 38, 38)
	UI.CreateLabel(win, win .. "FelTitle", {
		text      = "FELUCCA",
		x         = 194,
		y         = 69,
		width     = 82,
		height    = 16,
		fontScale = 0.68,
		wordWrap  = false,
		color     = { r = 255, g = 162, b = 122 },
	})
	UI.CreateLabel(win, win .. "FelPhase", {
		text      = "三日月",
		x         = 194,
		y         = 88,
		width     = 82,
		height    = 22,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 255, g = 228, b = 214 },
	})

	UI.CreateDivider(win, win .. "DivReal", {
		x      = 10,
		y      = 132,
		width  = CC.FULL_W - 20,
		height = 1,
		color  = { r = 64, g = 84, b = 114, a = 0.70 },
	})

	-- Footer: Shard Local Time & Japan Time (JST)
	UI.CreateLabel(win, win .. "RealShardText", {
		text      = "Shard: 00:00",
		x         = 10,
		y         = 138,
		width     = 150,
		height    = 18,
		fontScale = 0.70,
		wordWrap  = false,
		color     = { r = 185, g = 216, b = 245 },
	})
	UI.CreateLabel(win, win .. "RealJstText", {
		text      = "JST 00:00:00",
		x         = 162,
		y         = 138,
		width     = 104,
		height    = 18,
		align     = "right",
		fontScale = 0.70,
		wordWrap  = false,
		color     = { r = 225, g = 232, b = 242 },
	})

	-- Bottom-Right Interactive Resize Grip ("◢" / Free Proportional Scale 50%..130%)
	UI.CreateButton(win, win .. "BtnResizeGrip", {
		text          = "+",
		x             = w - 16,
		y             = h - 16,
		width         = 14,
		height        = 14,
		fontScale     = 0.65,
		style         = "default",
		tooltip       = "ドラッグして時計ガンプのサイズを拡大・縮小 (50%〜130%)",
		onLButtonDown = function() CC.BeginDragResize() end,
		onRClick      = function() CC.OpenContextMenu() end,
	})

	CC.RebuildLayout()
	CC.UpdateDisplay(true)
end

----------------------------------------------------------------
-- 6. Diff-Driven Live Display Update (1Hz — Minimal Draw Calls)
----------------------------------------------------------------
local function SetLabelIfChanged(cache, key, lblName, textStr, col)
	if not DoesWindowNameExist(lblName) then return end
	if cache[key] ~= textStr then
		cache[key] = textStr
		if Artemis.UI and Artemis.UI.SetText then
			Artemis.UI.SetText(lblName, textStr)
		else
			LabelSetText(lblName, W(textStr))
		end
	end
	if col then
		local ck = key .. "_c"
		local sig = (col.r * 65536) + (col.g * 256) + col.b
		if cache[ck] ~= sig then
			cache[ck] = sig
			if Artemis.UI and Artemis.UI.ApplyTextColor then
				Artemis.UI.ApplyTextColor(lblName, col)
			else
				LabelSetTextColor(lblName, col.r, col.g, col.b)
			end
		end
	end
end

function CC.UpdateDisplay(force)
	local win = CC.WindowName
	if not DoesWindowNameExist(win) or (not force and not WindowGetShowing(win)) then
		return
	end
	if force then
		CC._LastRenderState = {}
	end
	local st = CC._LastRenderState
	local en = IsEn()
	local compact = CC.LoadBool(CC.COMPACT_KEY, false)

	local snap = CC.ComputeBritanniaSnapshot()
	local shardName, tzProf = CC.ResolveActiveShardInfo()
	local shH, shM, _, _, _, shTag = CC.ComputeZoneTime(snap.utcDays, tzProf, snap.utcSecOfDay)
	local jstH, jstM, jstS = CC.ComputeZoneTime(snap.utcDays, CC.TZ_PROFILES.JP, snap.utcSecOfDay)

	-- Header Title
	local hdrText = en and "CHRONO CLOCK" or "ブリタニア天体時計"
	SetLabelIfChanged(st, "hdr", win .. "Title", hdrText, { r = 242, g = 212, b = 128 })

	-- Sky State Orb (Row 2: y=128)
	if st.skyIdx ~= snap.skyIdx and DoesWindowNameExist(win .. "SkyOrb") then
		st.skyIdx = snap.skyIdx
		DynamicImageSetTexture(win .. "SkyOrb", CC.ATLAS_TEX, snap.skyIdx * CC.CELL_PX, 128)
	end

	-- Britannia Clock & Period
	local britStr = string.format("%02d:%02d (%d:%02d%s)", snap.uoHour, snap.uoMin, snap.h12, snap.uoMin, snap.ampm)
	SetLabelIfChanged(st, "brit", win .. "BritTime", britStr, { r = 248, g = 250, b = 255 })

	local perText = en and snap.periodEn or (snap.periodJp .. " · " .. (en and snap.skyTagEn or snap.skyTagJp))
	if compact then
		local remM = math.floor(snap.remRealSec / 60)
		local remS = math.floor(snap.remRealSec % 60)
		perText = string.format("%s | %s %dm%02ds",
			en and snap.periodEn or snap.periodJp,
			en and snap.nextLabelEn or snap.nextLabelJp,
			remM, remS)
	end
	SetLabelIfChanged(st, "per", win .. "BritPeriod", perText, snap.skyCol)

	if not compact then
		local remM = math.floor(snap.remRealSec / 60)
		local remS = math.floor(snap.remRealSec % 60)
		local cdStr = string.format("%s %d:%02d", en and snap.nextLabelEn or snap.nextLabelJp, remM, remS)
		SetLabelIfChanged(st, "cd", win .. "Countdown", cdStr, snap.skyCol)

		local syncStr = snap.isSynced
			and (en and string.format("SYNC (%+dm)", snap.syncOffMin) or string.format("同期済(%+d分)", snap.syncOffMin))
			or (en and string.format("X:%d Calc", snap.px) or string.format("経度X:%d", snap.px))
		local syncCol = snap.isSynced and { r = 88, g = 238, b = 185 } or { r = 148, g = 168, b = 196 }
		SetLabelIfChanged(st, "sync", win .. "SyncBadge", syncStr, syncCol)
	else
		SetLabelIfChanged(st, "cd", win .. "Countdown", "", snap.skyCol)
		SetLabelIfChanged(st, "sync", win .. "SyncBadge", "", snap.skyCol)
	end

	-- Moon Phase Sprites (Row 0 = Trammel y=0, Row 1 = Felucca y=64)
	if st.tramP ~= snap.tramPhase then
		st.tramP = snap.tramPhase
		if DoesWindowNameExist(win .. "TramOrb") then
			DynamicImageSetTexture(win .. "TramOrb", CC.ATLAS_TEX, snap.tramPhase * CC.CELL_PX, 0)
		end
		if DoesWindowNameExist(win .. "CmpTramOrb") then
			DynamicImageSetTexture(win .. "CmpTramOrb", CC.ATLAS_TEX, snap.tramPhase * CC.CELL_PX, 0)
		end
	end
	if st.felP ~= snap.felPhase then
		st.felP = snap.felPhase
		if DoesWindowNameExist(win .. "FelOrb") then
			DynamicImageSetTexture(win .. "FelOrb", CC.ATLAS_TEX, snap.felPhase * CC.CELL_PX, 64)
		end
		if DoesWindowNameExist(win .. "CmpFelOrb") then
			DynamicImageSetTexture(win .. "CmpFelOrb", CC.ATLAS_TEX, snap.felPhase * CC.CELL_PX, 64)
		end
	end

	if not compact then
		local tInfo = CC.MOON_PHASES[snap.tramPhase] or CC.MOON_PHASES[0]
		local fInfo = CC.MOON_PHASES[snap.felPhase]  or CC.MOON_PHASES[0]
		SetLabelIfChanged(st, "tPh", win .. "TramPhase", en and tInfo.shortEn or tInfo.shortJp, { r = 235, g = 245, b = 255 })
		SetLabelIfChanged(st, "fPh", win .. "FelPhase",  en and fInfo.shortEn or fInfo.shortJp,  { r = 255, g = 225, b = 210 })
	end

	-- Footer Real-World Clocks (Shard Local + JST)
	local shortShard = (Artemis.UI and Artemis.UI.FitTextToWidth and Artemis.UI.FitTextToWidth(shardName, nil, 0.72, 68, "..")) or string.sub(shardName, 1, 9)
	local shardStr = string.format("%s %02d:%02d %s", shortShard, shH, shM, shTag)
	local jstStr   = string.format("JST %02d:%02d:%02d", jstH, jstM, jstS)
	SetLabelIfChanged(st, "shTxt",  win .. "RealShardText", shardStr, { r = 185, g = 216, b = 245 })
	SetLabelIfChanged(st, "jstTxt", win .. "RealJstText",   jstStr,   { r = 225, g = 232, b = 242 })
end

----------------------------------------------------------------
-- 7. Rich Hover Tooltip & Context Menu
----------------------------------------------------------------
function CC.ShowHoverTooltip()
	local win = CC.WindowName
	if not (Tooltips and Tooltips.CreateTextOnlyTooltip and DoesWindowNameExist(win)) then
		return
	end
	local en = IsEn()
	local snap = CC.ComputeBritanniaSnapshot()
	local shardName, tzProf, isManualTz = CC.ResolveActiveShardInfo()
	local shH, shM, shS, shMo, shDy, shTag, shOff, isDst = CC.ComputeZoneTime(snap.utcDays, tzProf, snap.utcSecOfDay)
	local jstH, jstM, jstS, jstMo, jstDy = CC.ComputeZoneTime(snap.utcDays, CC.TZ_PROFILES.JP, snap.utcSecOfDay)
	local tInfo = CC.MOON_PHASES[snap.tramPhase] or CC.MOON_PHASES[0]
	local fInfo = CC.MOON_PHASES[snap.felPhase]  or CC.MOON_PHASES[0]
	local remM = math.floor(snap.remRealSec / 60)
	local remS = math.floor(snap.remRealSec % 60)

	local lines = {}
	if en then
		lines[#lines + 1] = string.format("=== Britannia Celestial Clock (%d%%) ===", CC.GetSavedScalePct())
		lines[#lines + 1] = string.format("Britannia : %02d:%02d (%s)", snap.uoHour, snap.uoMin, snap.periodEn)
		lines[#lines + 1] = string.format("Day/Night : %s (%s %dm %02ds)", snap.skyTagEn, snap.nextLabelEn, remM, remS)
		lines[#lines + 1] = string.format("Trammel   : %s (Phase %d/8)", tInfo.en, snap.tramPhase + 1)
		lines[#lines + 1] = string.format("Felucca   : %s (Phase %d/8)", fInfo.en, snap.felPhase + 1)
		lines[#lines + 1] = string.format("Shard     : %s %02d/%02d %02d:%02d:%02d %s (UTC%+d%s)", shardName, shMo, shDy, shH, shM, shS, shTag, shOff, isDst and " DST" or "")
		lines[#lines + 1] = string.format("Japan     : %02d/%02d %02d:%02d:%02d JST (UTC+9)", jstMo, jstDy, jstH, jstM, jstS)
		lines[#lines + 1] = snap.isSynced
			and string.format("Sync      : Calibrated (%+d UO min)", snap.syncOffMin)
			or "Auto-Sync : Double-click Clock or say 'time' near NPC"
		lines[#lines + 1] = "Drag [+] to resize (50%-130%) | Right-click: Options"
	else
		lines[#lines + 1] = string.format("■ ブリタニア天体時計・月齢モニター (表示 %d%%)", CC.GetSavedScalePct())
		lines[#lines + 1] = string.format("・ブリタニア時刻: %02d:%02d (%d:%02d %s / %s)", snap.uoHour, snap.uoMin, snap.h12, snap.uoMin, snap.ampm, snap.periodJp)
		lines[#lines + 1] = string.format("・昼夜サイクル: %s (%s リアル%d分%02d秒)", snap.skyTagJp, snap.nextLabelJp, remM, remS)
		lines[#lines + 1] = string.format("・トランメルの月: %s (白銀の大月・第%d/8相)", tInfo.jp, snap.tramPhase + 1)
		lines[#lines + 1] = string.format("・フェルッカの月: %s (紅琥珀の小月・第%d/8相)", fInfo.jp, snap.felPhase + 1)
		lines[#lines + 1] = string.format("・シャード現地: %s %02d/%02d %02d:%02d:%02d %s (UTC%+d%s%s)",
			shardName, shMo, shDy, shH, shM, shS, shTag, shOff, isDst and " 夏時間" or "", isManualTz and " 手動" or "")
		lines[#lines + 1] = string.format("・日本時間(JST): %02d/%02d %02d:%02d:%02d (UTC+9)", jstMo, jstDy, jstH, jstM, jstS)
		lines[#lines + 1] = snap.isSynced
			and string.format("・時差補正: サブサーバー同期済 (%+d UO分)", snap.syncOffMin)
			or "・自動同期: 時計Wクリック または NPC近くで「time」と発言"
		lines[#lines + 1] = "● 右下 [+] ドラッグ: 拡大縮小 (50%〜130%) | 右クリック: 設定"
	end

	Tooltips.CreateTextOnlyTooltip(win, W(table.concat(lines, "\n")))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_BOTTOM)
end

function CC.OpenContextMenu()
	if not (ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString) then
		return
	end
	local en        = IsEn()
	local compact   = CC.LoadBool(CC.COMPACT_KEY, false)
	local frameless = CC.LoadBool(CC.FRAMELESS_KEY, false)
	local locked    = CC.LoadBool(CC.POS_LOCK_KEY, false)
	local curScale  = CC.GetSavedScalePct()
	local curOp     = CC.LoadNum(CC.OPACITY_KEY, -1)
	local curTz     = CC.LoadStr(CC.TZ_OVERRIDE_KEY, "AUTO")

	if ContextMenu.CleanUp then ContextMenu.CleanUp() end

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(compact and (en and "Switch to Full Astronomical View" or "フル天文表示 (月齢カード表示) に切替")
		          or  (en and "Switch to Compact 2-Line View"    or "コンパクト省スペース表示に切替")),
		0, "toggle_compact", nil, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((frameless and "[x] " or "[ ] ") .. (en and "Frameless Floating Mode" or "枠なしフローティング表示")),
		0, "toggle_frame", nil, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((locked and "[x] " or "[ ] ") .. (en and "Lock Position & Resize" or "位置・リサイズをロック")),
		0, "toggle_lock", nil, false
	)

	-- Scale Sub-items
	for _, sc in ipairs(CC.SCALE_CHOICES) do
		local mark = (sc == curScale) and "● " or "   "
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(mark .. (en and string.format("Size Scale: %d%%", sc) or string.format("表示サイズ倍率: %d%%", sc))),
			0, "scale_" .. tostring(sc), nil, false
		)
	end

	-- Opacity quick choices
	for _, op in ipairs({ -1, 50, 85, 100 }) do
		local mark = (op == curOp) and "◆ " or "   "
		local lbl = (op < 0)
			and (en and "BG Opacity: Auto" or "背景不透明度: 自動")
			or  (en and string.format("BG Opacity: %d%%", op) or string.format("背景不透明度: %d%%", op))
		ContextMenu.CreateLuaContextMenuItemWithString(W(mark .. lbl), 0, "op_" .. tostring(op), nil, false)
	end

	-- Timezone selector (Auto / JP / US-East Atlantic / US-West / EU)
	for _, tzOpt in ipairs({
		{ k = "AUTO", jp = "シャード時差: 自動判定",       en = "Shard TZ: Auto Detect" },
		{ k = "JP",   jp = "シャード時差: 日本 (JST)",     en = "Shard TZ: Japan (JST)" },
		{ k = "USE",  jp = "シャード時差: 米国東部 (Atl)", en = "Shard TZ: US East (Atl)" },
		{ k = "USC",  jp = "シャード時差: 米国中部 (Orig)", en = "Shard TZ: US Central" },
		{ k = "USW",  jp = "シャード時差: 米国西部 (Pac)", en = "Shard TZ: US West" },
		{ k = "EU",   jp = "シャード時差: 欧州 (Europa)",  en = "Shard TZ: Europe" },
	}) do
		local mark = (curTz == tzOpt.k) and "★ " or "   "
		ContextMenu.CreateLuaContextMenuItemWithString(W(mark .. (en and tzOpt.en or tzOpt.jp)), 0, "tz_" .. tzOpt.k, nil, false)
	end

	if CC.LoadBool(CC.SYNC_ACTIVE_KEY, false) then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(en and "Reset Clock Subserver Sync" or "時計の時差補正 (SYNC) をリセット"),
			0, "reset_sync", nil, false
		)
	end

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(en and "Close Clock Gump" or "時計ガンプを閉じる"),
		0, "close", nil, false
	)

	ContextMenu.ActivateLuaContextMenu(function(returnCode)
		local code = tostring(returnCode or "")
		if code == "toggle_compact" then
			CC.ToggleCompactMode()
		elseif code == "toggle_frame" then
			CC.ToggleFramelessMode()
		elseif code == "toggle_lock" then
			CC.TogglePosLock()
		elseif code == "reset_sync" then
			CC.SaveBool(CC.SYNC_ACTIVE_KEY, false)
			CC.SaveNum(CC.SYNC_OFFSET_KEY, 0)
			CC.SaveNum(CC.TRAM_SYNC_KEY, 0)
			CC.SaveNum(CC.FEL_SYNC_KEY, 0)
			CC.UpdateDisplay(true)
		elseif code == "close" then
			CC.SetVisible(false)
		elseif string.sub(code, 1, 6) == "scale_" then
			local v = tonumber(string.sub(code, 7))
			if v then
				CC.ApplyScale(v)
				CC.UpdateDisplay(true)
			end
		elseif string.sub(code, 1, 3) == "op_" then
			local v = tonumber(string.sub(code, 4))
			if v ~= nil then
				CC.SaveNum(CC.OPACITY_KEY, v)
				CC.ApplyHeaderAndChromeVisibility()
			end
		elseif string.sub(code, 1, 3) == "tz_" then
			local tzKey = string.sub(code, 4)
			CC.SaveStr(CC.TZ_OVERRIDE_KEY, tzKey)
			CC.UpdateDisplay(true)
		end
	end)
end

----------------------------------------------------------------
-- 8. Public API & Lifecycle
----------------------------------------------------------------
function CC.ToggleCompactMode()
	CC.SaveBool(CC.COMPACT_KEY, not CC.LoadBool(CC.COMPACT_KEY, false))
	CC.RebuildLayout()
	CC.UpdateDisplay(true)
end

function CC.ToggleFramelessMode()
	CC.SaveBool(CC.FRAMELESS_KEY, not CC.LoadBool(CC.FRAMELESS_KEY, false))
	CC.ApplyHeaderAndChromeVisibility()
end

function CC.TogglePosLock()
	CC.SaveBool(CC.POS_LOCK_KEY, not CC.LoadBool(CC.POS_LOCK_KEY, false))
	CC.RebuildLayout()
end

function CC.SetVisible(show)
	local vis = (show == true)
	CC.SaveBool(CC.VISIBLE_KEY, vis)
	if not vis then
		CC.IsMouseOver = false
		if Tooltips and Tooltips.ClearTooltip then
			pcall(Tooltips.ClearTooltip)
		elseif ItemProperties and ItemProperties.ClearMouseOverItem then
			pcall(ItemProperties.ClearMouseOverItem)
		end
	end
	if not DoesWindowNameExist(CC.WindowName) and vis then
		CC.BuildWindow()
	end
	if DoesWindowNameExist(CC.WindowName) then
		WindowSetShowing(CC.WindowName, vis)
		if vis then
			CC.RebuildLayout()
			CC.UpdateDisplay(true)
		end
	end
end

function CC.ToggleWindow()
	local cur = DoesWindowNameExist(CC.WindowName) and WindowGetShowing(CC.WindowName)
	CC.SetVisible(not cur)
end
CC.Toggle = CC.ToggleWindow

function CC.RefreshLanguageUI()
	CC.UpdateDisplay(true)
end

function CC.Initialize()
	if CC.LoadBool(CC.VISIBLE_KEY, false) then
		CC.BuildWindow()
	end

	-- Subscribe to System & Chat log updates for zero-overhead Clock / Spyglass auto-sync
	if TextLogGetUpdateEventId and WindowRegisterEventHandler then
		ArtemisChronoClock = CC
		local okSys, sysEv = pcall(TextLogGetUpdateEventId, "System")
		if okSys and sysEv then
			pcall(WindowRegisterEventHandler, "Root", sysEv, "ArtemisChronoClock.OnSystemLogUpdated")
		end
		local okChat, chatEv = pcall(TextLogGetUpdateEventId, "Chat")
		if okChat and chatEv then
			pcall(WindowRegisterEventHandler, "Root", chatEv, "ArtemisChronoClock.OnSystemLogUpdated")
		end
	end

	-- Update once per second on Scheduler 1s tier (O(1) CPU & zero frame impact)
	if Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("ChronoClock1s", "1s", function()
			CC.UpdateDisplay(false)
		end)
	end

	-- SettingsMenu integration
	if Artemis.Settings and Artemis.Settings.RegisterModule then
		Artemis.Settings.RegisterModule("ChronoClock", {
			title = "ブリタニア天体時計・月齢 (Clock)",
			order = 7,
		}, {
			{
				key      = "ShowChronoClock",
				label    = "天体時計＆2つの月齢ガンプを表示",
				desc     = "ブリタニア時間・昼夜残時間・シャード現地時間・Trammel/Feluccaの立体月齢を表示します",
				type     = "boolean",
				default  = CC.LoadBool(CC.VISIBLE_KEY, false),
				onChange = function(val) CC.SetVisible(val == true) end,
			},
			{
				key      = "ChronoCompact",
				label    = "コンパクト省スペースモード",
				desc     = "月齢アイコンと時刻をコンパクトな2行ストリップに凝縮して表示します",
				type     = "boolean",
				default  = CC.LoadBool(CC.COMPACT_KEY, false),
				onChange = function(val)
					CC.SaveBool(CC.COMPACT_KEY, val == true)
					CC.RebuildLayout()
					CC.UpdateDisplay(true)
				end,
			},
		})
	end
end

function CC.Shutdown()
	if Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("ChronoClock1s")
	end
end
