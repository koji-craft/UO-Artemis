----------------------------------------------------------------
-- Artemis On-Screen Player Spotter (Chat Alert)
-- File: Modules/PlayerSpotter.lua
--
-- Features (BUG-560 / Plan B):
--   1. Announces other players (PC) entering sight to the Chat log
--   2. 5-color notoriety coding (Blue / Green / Orange / Gray / Red)
--      via non-destructive virtual filter IDs 211..215 (Rule 6 safe)
--   3. Direction-only 8-way compass label (UO 45-deg isometric inverse)
--      reusing existing world-attached windows or a single 2x2 probe
--   4. Default OFF (0.00ms instant return when disabled); runs
--      independently even when MobilesOnScreen is hidden
--   5. High-precision PC filter (excludes self, pets, summons, guards,
--      vendors, town NPCs, quest givers, monsters, noto=4/8)
--   6. Anti-spam: once per stay + configurable cooldown + 2s login grace
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.PlayerSpotter = Artemis.PlayerSpotter or {}

local PS = Artemis.PlayerSpotter

PS.PROBE_WIN_NAME        = "ArtemisPlayerSpotterProbe"
PS.SCHEDULER_KEY         = "PlayerSpotterTick"
PS.LOGIN_GRACE_SEC       = 2.0
PS.OPL_PROBE_BUDGET      = 2
PS.OPL_PROBE_TIMEOUT_SEC = 1.5
PS.MAX_HISTORY_ENTRIES   = 256
PS.SWEEP_INTERVAL_SEC    = 60.0
PS.MIN_DIR_DELTA_PX      = 16
PS.MISSING_TICKS_TO_EXIT = 2

-- Save keys
PS.KEY_ENABLED       = "ArtemisPlayerSpotter_Enabled"
PS.KEY_FILTER        = "ArtemisPlayerSpotter_Filter"
PS.KEY_EXCLUDE_PARTY = "ArtemisPlayerSpotter_ExcludeParty"
PS.KEY_COOLDOWN      = "ArtemisPlayerSpotter_Cooldown"

-- Virtual Chat filter IDs (non-overlapping with Skill 201/202 & standard channels)
PS.NOTO_META = {
	[2] = {
		filterId  = 211,
		color     = { r = 100, g = 175, b = 255 }, -- Innocent (Blue)
		prefixJp  = "[視界]",
		prefixEn  = "[Spot]",
		isHostile = false,
		isBlue    = true,
	},
	[3] = {
		filterId  = 212,
		color     = { r = 90,  g = 235, b = 120 }, -- Guild / Ally (Green)
		prefixJp  = "[視界]",
		prefixEn  = "[Spot]",
		isHostile = false,
		isBlue    = false,
	},
	[6] = {
		filterId  = 213,
		color     = { r = 255, g = 165, b = 60  }, -- Enemy / Guild War (Orange)
		prefixJp  = "[視界/敵]",
		prefixEn  = "[Spot/Enemy]",
		isHostile = true,
		isBlue    = false,
	},
	[5] = {
		filterId  = 214,
		color     = { r = 195, g = 200, b = 210 }, -- Criminal (Gray)
		prefixJp  = "[視界/犯]",
		prefixEn  = "[Spot/Crim]",
		isHostile = true,
		isBlue    = false,
	},
	[7] = {
		filterId  = 215,
		color     = { r = 255, g = 85,  b = 85  }, -- Murderer / PK (Red)
		prefixJp  = "[視界/PK]",
		prefixEn  = "[Spot/PK]",
		isHostile = true,
		isBlue    = false,
	},
}

PS.DIR_LABELS_JP = { "北", "北東", "東", "南東", "南", "南西", "西", "北西" }
PS.DIR_LABELS_EN = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }

-- Known non-player Cliloc TIDs (BUG-561: full parity with OverheadText.lua PET_PROP_TIDS & NPC_PROP_TIDS)
local NPC_OR_PET_OPL_TIDS = {
	-- Pets & Summons
	[502006]  = true, -- (tame)
	[1049608] = true, -- (bonded)
	[1049646] = true, -- (summoned)
	[1049645] = true, -- (controlled)
	[1049644] = true, -- (tamed)
	[1062613] = true, -- pet/follower marker
	-- Guards, Invul, Quest Givers, Vendors, NPC Professions, Mannequin, Steward, Escort
	[1007148] = true, -- Guard
	[1030521] = true, -- Invulnerable
	[1072269] = true, -- Quest Giver
	[1072270] = true, -- Quest Giver
	[1072271] = true, -- Quest Giver
	[1062449] = true, -- Shop Name: ~1_val~ (Player Vendor)
	[1062450] = true, -- Commission Vendor
	[1062451] = true, -- Vendor rental/shop info
	[1156445] = true, -- Vendor shop info
	[1043301] = true, -- ~1_NAME~ the ~2_TITLE~ (NPC profession title)
	[1151602] = true, -- Mannequin
	[1153253] = true, -- Steward
	[1156442] = true, -- Escort
}

local PET_OR_NPC_NAME_PATTERNS = {
	"(bonded)", "（親愛化）", "(親愛化)", -- loc-skip:opl-match
	"(tame)", "(tamed)", "（ペット）", "(ペット)", -- loc-skip:opl-match
	"(summoned)", "（召喚）", "(召喚)", -- loc-skip:opl-match
	"(controlled)",
}

local PET_OR_NPC_OPL_TEXT_PATTERNS = {
	"（ペット）", "(ペット)", -- loc-skip:opl-match
	"（親愛化）", "(親愛化)", -- loc-skip:opl-match
	"（召喚）", "(召喚)", -- loc-skip:opl-match
	"(tame)", "(tamed)", "(bonded)", "(summoned)", "(controlled)",
	"店名", "shop name:", -- loc-skip:opl-match
	"ベンダー", "vendor", -- loc-skip:opl-match
	"執事", "steward", -- loc-skip:opl-match
	"マネキン", "mannequin", -- loc-skip:opl-match
	"バーテンダー", "barkeep", -- loc-skip:opl-match
	"quest giver",
}

-- Runtime state
PS.Settings = PS.Settings or {
	Enabled      = false,
	Filter       = "all", -- "all" | "hostile" | "nonblue"
	ExcludeParty = true,
	Cooldown     = 60,    -- 30 | 60 | 180
}

PS.ActiveInSight       = PS.ActiveInSight       or {} -- [mobId] = { missing = 0, noto = n }
PS.LastNotifiedAt      = PS.LastNotifiedAt      or {} -- [mobId] = timestamp
PS.OplProbes           = PS.OplProbes           or {} -- [mobId] = { startedAt = t, registeredByUs = bool }
PS.OplChecked          = PS.OplChecked          or {} -- [mobId] = { isPc = bool, at = t }
PS.ProbeAttachedMobId  = PS.ProbeAttachedMobId  or 0
PS.ProbePending        = PS.ProbePending        or nil -- { mobId, name, noto, startedAt }
PS.LoginGraceUntil     = PS.LoginGraceUntil     or 0
PS.LastSweepAt         = PS.LastSweepAt         or 0
PS._FiltersRegistered  = PS._FiltersRegistered  or false
PS._Initialized        = PS._Initialized        or false

----------------------------------------------------------------
-- 1. UTF-8 / WString & Clock Helpers
----------------------------------------------------------------
local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	return towstring(str or "")
end

local function WRaw(str)
	if Artemis and Artemis.W_Raw then
		return Artemis.W_Raw(str)
	end
	return towstring(str or "")
end

local function S(ws)
	if Artemis and Artemis.S then
		return Artemis.S(ws)
	end
	return tostring(ws or "")
end

local function IsEnglish()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function GetNow()
	if Interface and Interface.TimeSinceLogin then
		return tonumber(Interface.TimeSinceLogin) or 0
	end
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.TotalTime then
		return tonumber(Artemis.Scheduler.TotalTime) or 0
	end
	return 0
end

local function CleanMobileNameUtf8(rawW)
	if not rawW or rawW == L"" then
		return ""
	end
	local fixedW = rawW
	if Artemis and Artemis.RepairUtf8MojibakeW and type(fixedW) == "wstring" then
		fixedW = Artemis.RepairUtf8MojibakeW(fixedW) or fixedW
	end
	local s = S(fixedW)
	s = s:gsub("<[^>]+>", "")
	s = s:gsub("[\r\n\t]+", " ")
	s = s:gsub("^%s+", ""):gsub("%s+$", "")
	return s
end

----------------------------------------------------------------
-- 2. Settings Persistence
----------------------------------------------------------------
local function LoadBool(key, defVal)
	if Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		local v = Artemis.DataStore.LoadBoolean(key, defVal)
		if v ~= nil then return v == true end
	end
	if Interface and Interface.LoadBoolean then
		local v = Interface.LoadBoolean(key, defVal)
		if v ~= nil then return v == true end
	end
	return defVal == true
end

local function SaveBool(key, val)
	local b = (val == true)
	if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean(key, b)
	elseif Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(key, b)
	end
end

local function LoadStr(key, defVal)
	if Artemis.DataStore and Artemis.DataStore.LoadString then
		local v = Artemis.DataStore.LoadString(key, defVal)
		if v ~= nil and v ~= "" then return tostring(v) end
	end
	if Interface and Interface.LoadString then
		local v = Interface.LoadString(key, defVal)
		if v ~= nil and v ~= "" then return tostring(v) end
	end
	return defVal
end

local function SaveStr(key, val)
	local s = tostring(val or "")
	if Artemis.DataStore and Artemis.DataStore.SaveString then
		Artemis.DataStore.SaveString(key, s)
	elseif Interface and Interface.SaveString then
		Interface.SaveString(key, s)
	end
end

local function LoadNum(key, defVal)
	if Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local v = Artemis.DataStore.LoadNumber(key, defVal)
		if v ~= nil then return tonumber(v) or defVal end
	end
	if Interface and Interface.LoadNumber then
		local v = Interface.LoadNumber(key, defVal)
		if v ~= nil then return tonumber(v) or defVal end
	end
	return defVal
end

local function SaveNum(key, val)
	local n = tonumber(val) or 60
	if Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber(key, n)
	elseif Interface and Interface.SaveNumber then
		Interface.SaveNumber(key, n)
	end
end

local function NormalizeFilter(v)
	local s = tostring(v or "all")
	if s == "hostile" or s == "nonblue" or s == "all" then
		return s
	end
	return "all"
end

local function NormalizeCooldown(v)
	local n = tonumber(v) or 60
	if n == 30 or n == 60 or n == 180 then
		return n
	end
	return 60
end

function PS.LoadSettings()
	PS.Settings.Enabled      = LoadBool(PS.KEY_ENABLED, false)
	PS.Settings.Filter       = NormalizeFilter(LoadStr(PS.KEY_FILTER, "all"))
	PS.Settings.ExcludeParty = LoadBool(PS.KEY_EXCLUDE_PARTY, true)
	PS.Settings.Cooldown     = NormalizeCooldown(LoadNum(PS.KEY_COOLDOWN, 60))
end

function PS.GetSetting(key)
	if key == "Enabled" then return PS.Settings.Enabled == true end
	if key == "Filter" then return PS.Settings.Filter or "all" end
	if key == "ExcludeParty" then return PS.Settings.ExcludeParty ~= false end
	if key == "Cooldown" then return PS.Settings.Cooldown or 60 end
	return nil
end

----------------------------------------------------------------
-- 3. Probe Window & OPL Cleanup (Zero-Leak Lifecycle)
----------------------------------------------------------------
local function DetachProbeWindow()
	local mobId = tonumber(PS.ProbeAttachedMobId) or 0
	if mobId > 0 and DoesWindowNameExist(PS.PROBE_WIN_NAME) and DetachWindowFromWorldObject then
		pcall(DetachWindowFromWorldObject, mobId, PS.PROBE_WIN_NAME)
	end
	PS.ProbeAttachedMobId = 0
	PS.ProbePending = nil
	if DoesWindowNameExist(PS.PROBE_WIN_NAME) then
		WindowSetShowing(PS.PROBE_WIN_NAME, false)
	end
end

local function ReleaseSingleOplProbe(mobId)
	local rec = PS.OplProbes and PS.OplProbes[mobId]
	if not rec then return end
	PS.OplProbes[mobId] = nil
	if rec.registeredByUs and WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobId] then
		local isHover = (WindowData.ItemProperties.CurrentHover == mobId)
		local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(mobId))
			or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[mobId] ~= nil)
		if not isHover and not isPinned and UnregisterWindowData then
			pcall(UnregisterWindowData, WindowData.ItemProperties.Type, mobId)
		end
	end
end

local function ReleaseAllOplProbes()
	if not PS.OplProbes then return end
	local ids = {}
	for mobId, _ in pairs(PS.OplProbes) do
		ids[#ids + 1] = mobId
	end
	for i = 1, #ids do
		ReleaseSingleOplProbe(ids[i])
	end
end

local function ClearRuntimeState()
	DetachProbeWindow()
	ReleaseAllOplProbes()
	PS.ActiveInSight = {}
	PS.OplChecked    = {}
end

local function EnsureProbeWindow()
	local win = PS.PROBE_WIN_NAME
	if DoesWindowNameExist(win) then
		return win
	end
	if not CreateWindowFromTemplate then
		return nil
	end
	local ok = pcall(CreateWindowFromTemplate, win, "ArtemisSolidRectTemplate", "Root")
	if not ok or not DoesWindowNameExist(win) then
		return nil
	end
	WindowSetDimensions(win, 2, 2)
	WindowSetAlpha(win, 0.0)
	if WindowSetHandleInput then
		WindowSetHandleInput(win, false)
	end
	WindowSetShowing(win, false)
	return win
end

----------------------------------------------------------------
-- 4. Non-Destructive 5-Color Chat Filter Registration (Rule 6)
----------------------------------------------------------------
function PS.SyncChatTabFilters()
	if not ChatSettings then return end
	ChatSettings.ChannelColors = ChatSettings.ChannelColors or {}
	for _, meta in pairs(PS.NOTO_META) do
		local fid = meta.filterId
		local c   = meta.color
		ChatSettings.ChannelColors[fid] = { r = c.r, g = c.g, b = c.b }
	end

	if ChatWindow and type(ChatWindow.Windows) == "table" then
		for _, wnd in pairs(ChatWindow.Windows) do
			if wnd and type(wnd.Tabs) == "table" then
				for _, tab in ipairs(wnd.Tabs) do
					if tab then
						tab.Filters = tab.Filters or {}
						for _, meta in pairs(PS.NOTO_META) do
							tab.Filters[meta.filterId] = true
						end
					end
				end
			end
		end
	end
end

function PS.EnsureChatFiltersRegistered()
	if not PS._FiltersRegistered and TextLogAddFilterType then
		for _, meta in pairs(PS.NOTO_META) do
			pcall(TextLogAddFilterType, "Chat", meta.filterId, L"")
		end
		PS._FiltersRegistered = true
	end
	PS.SyncChatTabFilters()
end

----------------------------------------------------------------
-- 5. Direction Math (UO 45-deg Isometric Screen -> 8 Compass)
----------------------------------------------------------------
function PS.ScreenDeltaToDirectionIndex(sx, sy)
	sx = tonumber(sx) or 0
	sy = tonumber(sy) or 0
	if (sx * sx + sy * sy) < (PS.MIN_DIR_DELTA_PX * PS.MIN_DIR_DELTA_PX) then
		return nil
	end
	-- UO isometric inverse: screenDx = dx - dy, screenDy = dx + dy
	-- => world East (+wx) = sx + sy, world South (+wy) = sy - sx
	local wx = sx + sy
	local wy = sy - sx
	local deg = math.deg(math.atan2(wy, wx))
	local idx = (math.floor(((deg + 90.0 + 22.5) % 360.0) / 45.0) % 8) + 1
	return idx
end

function PS.GetDirectionText(dirIdx, isEn)
	if not dirIdx then return nil end
	if isEn then
		return PS.DIR_LABELS_EN[dirIdx]
	end
	return PS.DIR_LABELS_JP[dirIdx]
end

local function GetViewportScreenRectPhys()
	local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1280
	local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 720
	if sw <= 100 then sw = 1280 end
	if sh <= 100 then sh = 720 end

	local Bar = Artemis and Artemis.ControlBar
	local r = Bar and Bar._LastViewportPhysRect
	if r and Bar.CurrentPresetId and Bar.CurrentPresetId ~= "full"
		and (tonumber(r.w) or 0) > 100 and (tonumber(r.h) or 0) > 100
	then
		return tonumber(r.x) or 0, tonumber(r.y) or 0, tonumber(r.w) or sw, tonumber(r.h) or sh
	end
	return 0, 0, sw, sh
end

local function TryGetScreenPosForWindow(winName, vpX, vpY, vpW, vpH)
	if not winName or not DoesWindowNameExist(winName) then
		return nil, nil
	end
	if WindowGetShowing and not WindowGetShowing(winName) then
		return nil, nil
	end
	if not WindowGetScreenPosition then
		return nil, nil
	end
	local ok, x, y = pcall(WindowGetScreenPosition, winName)
	if not ok then return nil, nil end
	x = tonumber(x)
	y = tonumber(y)
	if not x or not y then return nil, nil end
	-- Reject offscreen / uninitialized (0,0) or negative sentinel positions
	if x < (vpX - 64) or x > (vpX + vpW + 64) or y < (vpY - 64) or y > (vpY + vpH + 64) then
		return nil, nil
	end
	if x == 0 and y == 0 then
		return nil, nil
	end
	local w, h = 0, 0
	if WindowGetDimensions then
		local okD, dw, dh = pcall(WindowGetDimensions, winName)
		if okD then
			w = tonumber(dw) or 0
			h = tonumber(dh) or 0
		end
	end
	local sc = (WindowGetScale and tonumber((WindowGetScale(winName)))) or 1.0
	return x + (w * sc * 0.5), y + (h * sc * 0.5)
end

local function GetPlayerScreenCenter()
	local vpX, vpY, vpW, vpH = GetViewportScreenRectPhys()
	local cx = vpX + vpW * 0.5
	local cy = vpY + vpH * 0.5
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 then
		local sx, sy = TryGetScreenPosForWindow("OverheadTextWindow_" .. tostring(pid), vpX, vpY, vpW, vpH)
		if sx and sy then
			return sx, sy, vpX, vpY, vpW, vpH
		end
	end
	return cx, cy, vpX, vpY, vpW, vpH
end

-- Step 1: Reuse any existing world-attached window for mobId (0 extra windows)
local function TryGetExistingMobileScreenPos(mobId, vpX, vpY, vpW, vpH)
	local sId = tostring(mobId)
	local candidates = {
		"OverheadTextWindow_" .. sId,
		"OverheadNameWindow_" .. sId,
		"ArtemisOverheadBar_" .. sId,
	}
	for i = 1, #candidates do
		local tx, ty = TryGetScreenPosForWindow(candidates[i], vpX, vpY, vpW, vpH)
		if tx and ty then
			return tx, ty
		end
	end
	return nil, nil
end

----------------------------------------------------------------
-- 6. High-Precision PC Filtering & Notification Formatting
----------------------------------------------------------------
function PS.MatchesFilterMode(noto, filterMode)
	local meta = PS.NOTO_META[noto]
	if not meta then return false end
	local mode = filterMode or PS.Settings.Filter or "all"
	if mode == "hostile" then
		return meta.isHostile == true
	elseif mode == "nonblue" then
		return meta.isBlue ~= true
	end
	return true
end

function PS.BuildAlertWString(noto, playerNameUtf8, dirIdx, isEn)
	local meta = PS.NOTO_META[noto]
	if not meta or not playerNameUtf8 or playerNameUtf8 == "" then
		return nil, nil
	end
	local prefix = isEn and meta.prefixEn or meta.prefixJp
	local dirTxt = PS.GetDirectionText(dirIdx, isEn)
	local lineW
	if dirTxt and dirTxt ~= "" then
		lineW = W(prefix) .. L" " .. WRaw(playerNameUtf8) .. L" (" .. W(dirTxt) .. L")"
	else
		lineW = W(prefix) .. L" " .. WRaw(playerNameUtf8)
	end
	return lineW, meta.filterId
end

function PS.EmitAlert(noto, playerNameUtf8, dirIdx)
	local lineW, filterId = PS.BuildAlertWString(noto, playerNameUtf8, dirIdx, IsEnglish())
	if not lineW or not filterId then
		return false
	end

	PS.EnsureChatFiltersRegistered()
	local wroteVirtual = false
	if TextLogAddEntry then
		local beforeNum = (TextLogGetNumEntries and TextLogGetNumEntries("Chat")) or -1
		local okAdd = pcall(TextLogAddEntry, "Chat", filterId, lineW)
		if okAdd then
			local afterNum = (TextLogGetNumEntries and TextLogGetNumEntries("Chat")) or -1
			if afterNum > beforeNum then
				wroteVirtual = true
			elseif afterNum > 0 and TextLogGetEntry then
				local _, lastF = TextLogGetEntry("Chat", afterNum - 1)
				if lastF == filterId then
					wroteVirtual = true
				end
			end
		end
	end

	if wroteVirtual and ChatWindow then
		ChatWindow._DirtyLog = true
		if ChatWindow.SyncLogEntries then
			local updated = ChatWindow.SyncLogEntries()
			if updated then
				ChatWindow._DirtyLog = false
				if type(ChatWindow.Windows) == "table" then
					for idxW, _ in pairs(ChatWindow.Windows) do
						if ChatWindow.RenderWindow then
							pcall(ChatWindow.RenderWindow, idxW, false)
						end
					end
				end
			end
		end
		return true
	end

	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, lineW, SystemData.ChatLogFilters.SYSTEM)
		return true
	end
	return false
end

local function HasPetOrNpcTagInText(textUtf8, patterns)
	if not textUtf8 or textUtf8 == "" then
		return false
	end
	local low = string.lower(textUtf8)
	for i = 1, #patterns do
		local pat = patterns[i]
		if string.find(textUtf8, pat, 1, true) or string.find(low, pat, 1, true) then
			return true
		end
	end
	return false
end

local function CheckOplForPlayer(props, mobId, noto, opts)
	if not props then
		return nil -- OPL not ready
	end
	local tids = (type(props.PropertiesTids) == "table" and #props.PropertiesTids > 0) and props.PropertiesTids or nil
	local list = (type(props.PropertiesList) == "table" and #props.PropertiesList > 0) and props.PropertiesList or nil
	if not tids and not list then
		return nil -- OPL not ready
	end

	local firstTid = tids and (tonumber(tids[1]) or 0) or 0
	-- In UO OPL (0xD6), PlayerMobile line 1 is Cliloc 1050045 / 1050044 (or 1061139)
	if firstTid ~= 0 and firstTid ~= 1050045 and firstTid ~= 1050044 and firstTid ~= 1061139 then
		return false
	end

	if tids then
		local qTids  = ItemPropertiesInfo and ItemPropertiesInfo.QuestGiverTid
		local tTids  = ItemPropertiesInfo and ItemPropertiesInfo.TamedTid
		local lsTids = ItemPropertiesInfo and ItemPropertiesInfo.LifeSpanTid
		for i = 1, #tids do
			local tid = tonumber(tids[i]) or 0
			if NPC_OR_PET_OPL_TIDS[tid]
				or (qTids and qTids[tid])
				or (tTids and tTids[tid])
				or (lsTids and lsTids[tid])
			then
				return false
			end
		end
	end

	local skipTF = (type(opts) == "table" and opts.skipTargetFilter == true)
	local TF = (not skipTF) and Artemis and Artemis.TargetFilter or nil
	local line1Utf8 = ""

	-- [BUG-561 / BUG-615] Inspect PropertiesList text (catches renamed pets/bonded/tamed/summoned,
	-- vendors/stewards/mannequins, and human NPC profession titles like "Draelin The Mage" / "Ylthallynon, The Inquisitor" / "Denby The Noble")
	if list then
		local isPlayerFormatTid = (firstTid == 1050045 or firstTid == 1050044)
		for i = 1, #list do
			local lineStr = CleanMobileNameUtf8(list[i])
			if lineStr ~= "" then
				if HasPetOrNpcTagInText(lineStr, PET_OR_NPC_OPL_TEXT_PATTERNS) then
					return false
				end
				if i == 1 then
					line1Utf8 = lineStr
					local low1 = string.lower(lineStr)
					local hasPcMarker = string.find(lineStr, "%[[^%]]+%]") ~= nil
						or string.find(low1, "^lord%s+") ~= nil
						or string.find(low1, "^lady%s+") ~= nil
					if not hasPcMarker then
						if string.find(low1, " the ", 1, true) ~= nil
							or string.find(low1, ", the ", 1, true) ~= nil
						then
							return false
						end
						if not isPlayerFormatTid and (string.find(low1, "^a%s+") or string.find(low1, "^an%s+") or string.find(low1, "^the%s+")) then
							return false
						end
						if TF and TF.TownNpcSuffixes then
							for j = 1, #TF.TownNpcSuffixes do
								if string.find(low1, TF.TownNpcSuffixes[j], 1, true) ~= nil then
									return false
								end
							end
						end
						if TF and TF.IsInMonsterDictionary then
							local clean1 = low1:gsub("^an?%s+", ""):gsub("^the%s+", "")
							if TF.IsInMonsterDictionary(low1, clean1) then
								return false
							end
						end
					end
				end
			end
		end
	end

	-- [BUG-615] Unified TargetFilter PC gate on OPL line 1 + notoriety + facet
	if TF and TF.IsPlayerCharacter and (tonumber(mobId) or 0) > 0 then
		local isPcAllowed = TF.IsPlayerCharacter(mobId, line1Utf8, noto, {
			props          = props,
			facet          = type(opts) == "table" and opts.facet or nil,
			skipLiveChecks = type(opts) == "table" and opts.skipLiveChecks or false,
		})
		if not isPcAllowed then
			return false
		end
	end

	return true
end

local function IsPartyMemberMob(mobId)
	if HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobId) then
		return true
	end
	if IsPartyMember and IsPartyMember(mobId) then
		return true
	end
	return false
end

local function IsOwnPetMob(mobId)
	if IsObjectIdPet and IsObjectIdPet(mobId) == true then
		return true
	end
	local mStat = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
	if mStat and mStat.MyPet == true then
		return true
	end
	local TF = Artemis and Artemis.TargetFilter
	if TF and TF.IsOwnPet and TF.IsOwnPet(mobId) then
		return true
	end
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for _, pid in pairs(WindowData.Pets.PetId) do
			if tonumber(pid) == mobId then
				return true
			end
		end
	end
	return false
end

-- [BUG-561] Normalize 0-based raw Notoriety (1=Innocent..7=Invul) to NameColor.Notoriety (2=Innocent..8=Invul)
function PS.ResolveMobileNotoriety(mobId, nameData, statusData)
	local rawNoto = (nameData and tonumber(nameData.Notoriety)) or 0
	if rawNoto <= 0 and statusData and statusData.Notoriety ~= nil then
		rawNoto = tonumber(statusData.Notoriety) or 0
	end
	if rawNoto <= 0 and mobId and mobId > 0 and Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileStatus then
		local dsStat = Artemis.DataStore.GetMobileStatus(mobId, false)
		if dsStat and dsStat.Notoriety ~= nil then
			rawNoto = tonumber(dsStat.Notoriety) or 0
		end
	end
	if rawNoto > 0 then
		return rawNoto + 1
	end
	return 0
end

local function HasStrongPcNameSignal(nameUtf8)
	if not nameUtf8 or nameUtf8 == "" then return false end
	-- Guild tag like "[ABC]" or Fame title "Lord ..." / "Lady ..."
	if string.find(nameUtf8, "%[[^%]]+%]") then
		return true
	end
	local low = string.lower(nameUtf8)
	if string.find(low, "^lord%s+") or string.find(low, "^lady%s+") then
		return true
	end
	return false
end

-- Returns: "pc", "exclude", "pending_name", "need_opl"
function PS.EvaluateCandidate(mobId, rawNameUtf8, noto, playerId, opts)
	opts = opts or {}
	mobId = tonumber(mobId) or 0
	if mobId <= 0 or mobId == (tonumber(playerId) or 0) then
		return "exclude"
	end
	noto = tonumber(noto) or 0
	if not PS.NOTO_META[noto] then
		return "exclude"
	end
	if not rawNameUtf8 or rawNameUtf8 == "" then
		return "pending_name"
	end
	if HasPetOrNpcTagInText(rawNameUtf8, PET_OR_NPC_NAME_PATTERNS) then
		return "exclude"
	end
	if not opts.skipLiveChecks then
		if IsOwnPetMob(mobId) then
			return "exclude"
		end
		if PS.Settings.ExcludeParty and IsPartyMemberMob(mobId) then
			return "exclude"
		end
		if OverheadText then
			-- [BUG-561] Immediately exclude known other-player pets & pet-grouped mobiles regardless of GroupFinal
			if OverheadText.OtherPlayerPets and OverheadText.OtherPlayerPets[mobId] == true then
				return "exclude"
			end
			local grp = OverheadText.GroupCache and OverheadText.GroupCache[mobId]
			if grp == "pet" then
				return "exclude"
			end
			if grp == "npc" and OverheadText.GroupFinal and OverheadText.GroupFinal[mobId] then
				return "exclude"
			end
		end
	end

	-- OPL verification (use existing cache / WindowData first; 0 extra packets if present)
	local props = opts.props
	if not props and not opts.skipLiveChecks then
		props = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobId])
			or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[mobId]
				and (ItemProperties.CachedObjectProps[mobId].data or ItemProperties.CachedObjectProps[mobId]))
			or nil
	end

	-- [BUG-615] Unified TargetFilter PC gate (non-Felucca red/grey exclusion, isHumanoid, non-ASCII,
	-- hostile multi-word NPCs, and OPL line-1 " the " / ", the " profession titles)
	local TF = (not opts.skipTargetFilter) and Artemis and Artemis.TargetFilter or nil
	if TF and TF.IsPlayerCharacter then
		local isPcAllowed, _, cls = TF.IsPlayerCharacter(mobId, rawNameUtf8, noto, {
			props          = props,
			facet          = opts.facet,
			skipLiveChecks = opts.skipLiveChecks,
		})
		if not isPcAllowed then
			return "exclude"
		end
		if cls and (cls.isSummon or cls.isControlled or cls.isFriend or cls.isTownNpc
			or cls.isQuestGiver or cls.isGuard or cls.isInvulProp
			or cls.isCreature or cls.isAnimal or cls.isHumanoid or cls.isParagon)
		then
			return "exclude"
		end
	elseif TF and TF.GetMobileClassification then
		local cls = TF.GetMobileClassification(mobId, rawNameUtf8, noto)
		if cls and (cls.isSummon or cls.isControlled or cls.isFriend or cls.isTownNpc
			or cls.isQuestGiver or cls.isGuard or cls.isInvulProp
			or cls.isCreature or cls.isAnimal or cls.isHumanoid or cls.isParagon)
		then
			return "exclude"
		end
	end

	if props then
		local oplRes = CheckOplForPlayer(props, mobId, noto, opts)
		if oplRes == false then
			return "exclude"
		elseif oplRes == true then
			return "pc"
		end
	end

	-- Respect previously settled OPL-negative verdict (prevents re-acceptance after ReleaseSingleOplProbe frees OPL)
	local checked = (not opts.props) and PS.OplChecked and PS.OplChecked[mobId] or nil
	if checked and checked.isPc == false then
		return "exclude"
	end

	if not opts.skipLiveChecks then
		-- [BUG-615] Only trust OverheadText.GroupCache == "player" when GroupFinal is explicitly true
		-- (tentative 1-word NPCs such as Erol/Ellis/Denby/Draelin sit in GroupCache="player" without GroupFinal)
		if OverheadText and OverheadText.GroupFinal and OverheadText.GroupFinal[mobId] == true
			and OverheadText.GroupCache and OverheadText.GroupCache[mobId] == "player"
		then
			return "pc"
		end
		if IsPartyMemberMob(mobId) then
			return "pc"
		end
	end
	if HasStrongPcNameSignal(rawNameUtf8) then
		return "pc"
	end

	if checked then
		return checked.isPc and "pc" or "exclude"
	end
	if opts.skipOplProbe then
		return "pc"
	end
	return "need_opl"
end

function PS.ShouldSuppressByCooldown(mobId, now, cooldownSec)
	local lastAt = PS.LastNotifiedAt and PS.LastNotifiedAt[mobId]
	if not lastAt then
		return false
	end
	local cd = tonumber(cooldownSec) or PS.Settings.Cooldown or 60
	return (now - lastAt) < cd
end

----------------------------------------------------------------
-- 7. SlowTick Scanner (0.5s; 0.00ms instant return when OFF)
----------------------------------------------------------------
local function SweepOldHistory(now)
	if (now - (PS.LastSweepAt or 0)) < PS.SWEEP_INTERVAL_SEC then
		return
	end
	PS.LastSweepAt = now

	local maxAge = math.max(PS.Settings.Cooldown or 60, 180) + 60
	local count = 0
	for id, ts in pairs(PS.LastNotifiedAt) do
		if (now - (tonumber(ts) or 0)) > maxAge and not PS.ActiveInSight[id] then
			PS.LastNotifiedAt[id] = nil
		else
			count = count + 1
		end
	end
	if count > PS.MAX_HISTORY_ENTRIES then
		for id, _ in pairs(PS.LastNotifiedAt) do
			if not PS.ActiveInSight[id] then
				PS.LastNotifiedAt[id] = nil
				count = count - 1
				if count <= math.floor(PS.MAX_HISTORY_ENTRIES * 0.75) then
					break
				end
			end
		end
	end
	for id, rec in pairs(PS.OplChecked) do
		if not PS.ActiveInSight[id] and (now - (tonumber(rec.at) or 0)) > 120.0 then
			PS.OplChecked[id] = nil
		end
	end
end

local function CompleteNotification(mobId, nameUtf8, noto, dirIdx, now)
	PS.ActiveInSight[mobId] = { missing = 0, noto = noto }
	if PS.ShouldSuppressByCooldown(mobId, now, PS.Settings.Cooldown) then
		return
	end
	local meta = PS.NOTO_META[noto]
	local inGrace = (now < (PS.LoginGraceUntil or 0))
	if inGrace and meta and not meta.isHostile then
		-- Silent-register nearby blue/green PCs right after login/reload
		PS.LastNotifiedAt[mobId] = now
		return
	end
	if PS.MatchesFilterMode(noto, PS.Settings.Filter) then
		PS.EmitAlert(noto, nameUtf8, dirIdx)
		PS.LastNotifiedAt[mobId] = now
	end
end

function PS.OnSlowTick()
	-- Strict 0.00ms fast exit when feature is OFF
	if PS.Settings.Enabled ~= true then
		return
	end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId <= 0 then
		return
	end
	local TF = Artemis and Artemis.TargetFilter
	if not TF or not TF.GetAllOnScreenMobiles then
		return
	end

	local now = GetNow()
	SweepOldHistory(now)

	-- 1. Finish any pending 1-tick world-probe direction measurement
	if PS.ProbePending then
		local pend = PS.ProbePending
		local dirIdx = nil
		if DoesWindowNameExist(PS.PROBE_WIN_NAME) and PS.ProbeAttachedMobId == pend.mobId then
			local cx, cy, vpX, vpY, vpW, vpH = GetPlayerScreenCenter()
			local tx, ty = TryGetScreenPosForWindow(PS.PROBE_WIN_NAME, vpX, vpY, vpW, vpH)
			if tx and ty then
				dirIdx = PS.ScreenDeltaToDirectionIndex(tx - cx, ty - cy)
			end
		end
		DetachProbeWindow()
		if not PS.ActiveInSight[pend.mobId] then
			CompleteNotification(pend.mobId, pend.name, pend.noto, dirIdx, now)
		end
	end

	-- 2. Reap in-flight OPL probes (ready or timed out)
	-- [BUG-615] Run CheckOplForPlayer + TF.IsPlayerCharacter / EvaluateCandidate BEFORE ReleaseSingleOplProbe
	-- so TargetFilter reads full OPL line 1 (e.g. "Draelin The Mage" / "Denby The Noble") before OPL is unregistered.
	if next(PS.OplProbes) ~= nil then
		local doneIds = {}
		for mobId, rec in pairs(PS.OplProbes) do
			local props = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobId]
			local nameData = WindowData and WindowData.MobileName and WindowData.MobileName[mobId]
			local statusData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
			local noto = PS.ResolveMobileNotoriety(mobId, nameData, statusData)
			if noto <= 0 then
				noto = tonumber(rec.noto) or 0
			end
			local rawName = CleanMobileNameUtf8(nameData and nameData.MobName)
			if rawName == "" then
				rawName = rec.rawName or ""
			end
			local oplRes = props and CheckOplForPlayer(props, mobId, noto) or nil
			if oplRes ~= nil then
				local isPc = false
				if oplRes == true then
					local verdict = PS.EvaluateCandidate(mobId, rawName, noto, playerId, { props = props })
					isPc = (verdict == "pc")
				end
				PS.OplChecked[mobId] = { isPc = isPc, at = now }
				doneIds[#doneIds + 1] = mobId
			elseif (now - (rec.startedAt or now)) >= PS.OPL_PROBE_TIMEOUT_SEC then
				-- Conservative timeout: do not spam unverified NPCs
				PS.OplChecked[mobId] = { isPc = false, at = now }
				doneIds[#doneIds + 1] = mobId
			end
		end
		for i = 1, #doneIds do
			ReleaseSingleOplProbe(doneIds[i])
		end
	end

	-- 3. Scan on-screen mobiles (works even if MobilesOnScreen dock is hidden)
	local mobList = TF.GetAllOnScreenMobiles()
	local seenNow = {}
	local oplBudgetLeft = PS.OPL_PROBE_BUDGET
	local cx, cy, vpX, vpY, vpW, vpH = nil, nil, nil, nil, nil, nil

	for i = 1, #mobList do
		local mobId = tonumber(mobList[i]) or 0
		if mobId > 0 and mobId ~= playerId then
			seenNow[mobId] = true

			local activeRec = PS.ActiveInSight[mobId]
			if activeRec then
				activeRec.missing = 0
			elseif not (PS.ProbePending and PS.ProbePending.mobId == mobId) then
				local nameData = WindowData and WindowData.MobileName and WindowData.MobileName[mobId]
				local statusData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
				local noto = PS.ResolveMobileNotoriety(mobId, nameData, statusData)

				if PS.NOTO_META[noto] then
					local rawName = CleanMobileNameUtf8(nameData and nameData.MobName)
					local verdict = PS.EvaluateCandidate(mobId, rawName, noto, playerId)

					if verdict == "need_opl" then
						if oplBudgetLeft > 0 and not PS.OplProbes[mobId] and WindowData and WindowData.ItemProperties and RegisterWindowData then
							local alreadyReg = (WindowData.ItemProperties[mobId] ~= nil)
							if not alreadyReg then
								pcall(RegisterWindowData, WindowData.ItemProperties.Type, mobId)
							end
							PS.OplProbes[mobId] = {
								startedAt      = now,
								registeredByUs = (not alreadyReg),
								rawName        = rawName,
								noto           = noto,
							}
							oplBudgetLeft = oplBudgetLeft - 1
						end
					elseif verdict == "pc" then
						if PS.ShouldSuppressByCooldown(mobId, now, PS.Settings.Cooldown) then
							PS.ActiveInSight[mobId] = { missing = 0, noto = noto }
						else
							local meta = PS.NOTO_META[noto]
							local inGrace = (now < (PS.LoginGraceUntil or 0))
							if inGrace and meta and not meta.isHostile then
								PS.ActiveInSight[mobId] = { missing = 0, noto = noto }
								PS.LastNotifiedAt[mobId] = now
							elseif not PS.MatchesFilterMode(noto, PS.Settings.Filter) then
								PS.ActiveInSight[mobId] = { missing = 0, noto = noto }
							else
								if not cx then
									cx, cy, vpX, vpY, vpW, vpH = GetPlayerScreenCenter()
								end
								local tx, ty = TryGetExistingMobileScreenPos(mobId, vpX, vpY, vpW, vpH)
								if tx and ty then
									local dirIdx = PS.ScreenDeltaToDirectionIndex(tx - cx, ty - cy)
									CompleteNotification(mobId, rawName, noto, dirIdx, now)
								elseif PS.ProbeAttachedMobId == 0 and AttachWindowToWorldObject then
									-- Attach single pooled 2x2 hidden probe for 1 tick to resolve direction
									local probe = EnsureProbeWindow()
									if probe then
										WindowSetShowing(probe, true)
										local okAtt = pcall(AttachWindowToWorldObject, mobId, probe)
										if okAtt then
											PS.ProbeAttachedMobId = mobId
											PS.ProbePending = {
												mobId     = mobId,
												name      = rawName,
												noto      = noto,
												startedAt = now,
											}
										else
											WindowSetShowing(probe, false)
											CompleteNotification(mobId, rawName, noto, nil, now)
										end
									else
										CompleteNotification(mobId, rawName, noto, nil, now)
									end
								else
									-- Probe busy with another PC on this tick: emit cleanly without direction rather than stalling
									CompleteNotification(mobId, rawName, noto, nil, now)
								end
							end
						end
					end
				end
			end
		end
	end

	-- 4. Expire mobiles that left sight (2 consecutive missed ticks or IsMobile == false)
	for mobId, rec in pairs(PS.ActiveInSight) do
		if not seenNow[mobId] then
			local stillMobile = (IsMobile and IsMobile(mobId)) == true
			rec.missing = (rec.missing or 0) + 1
			if (not stillMobile) or rec.missing >= PS.MISSING_TICKS_TO_EXIT then
				PS.ActiveInSight[mobId] = nil
			end
		end
	end
end

function PS.SetSetting(key, val)
	if key == "Enabled" then
		local b = (val == true)
		PS.Settings.Enabled = b
		SaveBool(PS.KEY_ENABLED, b)
		if b then
			PS.EnsureChatFiltersRegistered()
			PS.LoginGraceUntil = GetNow() + PS.LOGIN_GRACE_SEC
		else
			ClearRuntimeState()
		end
	elseif key == "Filter" then
		PS.Settings.Filter = NormalizeFilter(val)
		SaveStr(PS.KEY_FILTER, PS.Settings.Filter)
	elseif key == "ExcludeParty" then
		PS.Settings.ExcludeParty = (val == true)
		SaveBool(PS.KEY_EXCLUDE_PARTY, PS.Settings.ExcludeParty)
	elseif key == "Cooldown" then
		PS.Settings.Cooldown = NormalizeCooldown(val)
		SaveNum(PS.KEY_COOLDOWN, PS.Settings.Cooldown)
	end
end

----------------------------------------------------------------
-- 8. Lifecycle (Initialize / Shutdown)
----------------------------------------------------------------
function PS.Initialize()
	PS.LoadSettings()
	ClearRuntimeState()
	PS.LoginGraceUntil = GetNow() + PS.LOGIN_GRACE_SEC
	PS.LastSweepAt     = GetNow()

	if PS.Settings.Enabled then
		PS.EnsureChatFiltersRegistered()
	end
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register(PS.SCHEDULER_KEY, "slow", PS.OnSlowTick)
	end
	PS._Initialized = true
end

function PS.Shutdown()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister(PS.SCHEDULER_KEY)
	end
	DetachProbeWindow()
	ReleaseAllOplProbes()
	if DoesWindowNameExist(PS.PROBE_WIN_NAME) and DestroyWindow then
		pcall(DestroyWindow, PS.PROBE_WIN_NAME)
	end
	PS.ActiveInSight = {}
	PS.OplChecked    = {}
	PS._Initialized  = false
end

----------------------------------------------------------------
-- 9. Self-Test Suite (Direction, 5-Color Noto, Cooldown, NPC Filter)
----------------------------------------------------------------
function PS.RunSelfTestSuite()
	local failures = {}
	local function check(cond, msg)
		if not cond then
			failures[#failures + 1] = msg
		end
	end

	-- 1. All 8 isometric directions + close-range (<16px) omission
	-- UO isometric: N=(+100,-100), NE=(+100,0), E=(+100,+100), SE=(0,+100),
	--               S=(-100,+100), SW=(-100,0), W=(-100,-100), NW=(0,-100)
	check(PS.ScreenDeltaToDirectionIndex( 100, -100) == 1, "Dir N")
	check(PS.ScreenDeltaToDirectionIndex( 100,    0) == 2, "Dir NE")
	check(PS.ScreenDeltaToDirectionIndex( 100,  100) == 3, "Dir E")
	check(PS.ScreenDeltaToDirectionIndex(   0,  100) == 4, "Dir SE")
	check(PS.ScreenDeltaToDirectionIndex(-100,  100) == 5, "Dir S")
	check(PS.ScreenDeltaToDirectionIndex(-100,    0) == 6, "Dir SW")
	check(PS.ScreenDeltaToDirectionIndex(-100, -100) == 7, "Dir W")
	check(PS.ScreenDeltaToDirectionIndex(   0, -100) == 8, "Dir NW")
	check(PS.ScreenDeltaToDirectionIndex(   8,    8) == nil, "Close <16px omitted")

	-- 2. 5-color notoriety filter IDs & filter modes
	check(PS.NOTO_META[2].filterId == 211, "Blue filter 211")
	check(PS.NOTO_META[3].filterId == 212, "Green filter 212")
	check(PS.NOTO_META[6].filterId == 213, "Orange filter 213")
	check(PS.NOTO_META[5].filterId == 214, "Gray filter 214")
	check(PS.NOTO_META[7].filterId == 215, "Red filter 215")
	check(PS.MatchesFilterMode(2, "all") == true, "Blue matches all")
	check(PS.MatchesFilterMode(2, "hostile") == false, "Blue excluded by hostile")
	check(PS.MatchesFilterMode(3, "hostile") == false, "Green excluded by hostile")
	check(PS.MatchesFilterMode(7, "hostile") == true, "Red matches hostile")
	check(PS.MatchesFilterMode(6, "hostile") == true, "Orange matches hostile")
	check(PS.MatchesFilterMode(5, "hostile") == true, "Gray matches hostile")
	check(PS.MatchesFilterMode(2, "nonblue") == false, "Blue excluded by nonblue")
	check(PS.MatchesFilterMode(3, "nonblue") == true, "Green matches nonblue")

	-- 3. Alert formatting (EN mode)
	local wEn, fidEn = PS.BuildAlertWString(7, "Killer [PK]", 6, true)
	check(fidEn == 215 and wEn == L"[Spot/PK] Killer [PK] (SW)", "EN Red PK SW format")
	local wNoDir, fidNoDir = PS.BuildAlertWString(2, "Hero", nil, true)
	check(fidNoDir == 211 and wNoDir == L"[Spot] Hero", "EN Blue no-dir format")

	-- 4. Candidate filtering (self, noto=4/8, monster OPL, empty name vs PC)
	check(PS.EvaluateCandidate(100, "Me", 2, 100, { skipLiveChecks = true }) == "exclude", "Exclude self")
	check(PS.EvaluateCandidate(101, "Orc", 4, 100, { skipLiveChecks = true }) == "exclude", "Exclude noto 4")
	check(PS.EvaluateCandidate(102, "Banker", 8, 100, { skipLiveChecks = true }) == "exclude", "Exclude noto 8 invul")
	check(PS.EvaluateCandidate(103, "", 2, 100, { skipLiveChecks = true }) == "pending_name", "Pending empty name")
	check(PS.EvaluateCandidate(104, "a dragon", 7, 100, {
		skipLiveChecks = true, skipTargetFilter = true,
		props = { PropertiesTids = { 1018263 } },
	}) == "exclude", "Exclude non-PC OPL first TID")
	check(PS.EvaluateCandidate(105, "TamedPet", 2, 100, {
		skipLiveChecks = true, skipTargetFilter = true,
		props = { PropertiesTids = { 1050045, 1049644 } },
	}) == "exclude", "Exclude tamed pet OPL TID")
	check(PS.EvaluateCandidate(106, "Alice [GUILD]", 2, 100, {
		skipLiveChecks = true, skipTargetFilter = true,
		props = { PropertiesTids = { 1050045 } },
	}) == "pc", "Accept verified PC")

	-- 4b. [BUG-561] Regression tests: Tamed / Bonded pets (Platinum Drake, renamed JP pet) vs real Green Guild PC
	check(PS.EvaluateCandidate(107, "Platinum Drake", 3, 100, {
		skipLiveChecks = true, skipTargetFilter = true,
		props = { PropertiesTids = { 1050045, 1049608 }, PropertiesList = { L"Platinum Drake", L"(bonded)" } },
	}) == "exclude", "Exclude bonded pet Platinum Drake (1049608)")
	check(PS.EvaluateCandidate(108, "Platinum Drake", 3, 100, {
		skipLiveChecks = true, skipTargetFilter = true,
		props = { PropertiesTids = { 1050045, 502006 }, PropertiesList = { L"Platinum Drake", L"(tame)" } },
	}) == "exclude", "Exclude tamed pet Platinum Drake (502006)")
	local jpPetNameW = wstring.char(0x30DD, 0x30C1)
	local jpBondedW  = wstring.char(0xFF08, 0x89AA, 0x611B, 0x5316, 0xFF09)
	check(PS.EvaluateCandidate(109, S(jpPetNameW), 3, 100, {
		skipLiveChecks = true, skipTargetFilter = true,
		props = { PropertiesTids = { 1050045 }, PropertiesList = { jpPetNameW, jpBondedW } },
	}) == "exclude", "Exclude renamed JP bonded pet via PropertiesList text")
	check(PS.EvaluateCandidate(110, "AllyHero [ALLY]", 3, 100, {
		skipLiveChecks = true, skipTargetFilter = true,
		props = { PropertiesTids = { 1050045 }, PropertiesList = { L"AllyHero [ALLY]" } },
	}) == "pc", "Accept real green guild PC")

	-- 4c. [BUG-561] Notoriety 0-based -> +1 normalization (1=Blue->2, 2=Green->3, 3=CanAttack->4, 6=Red->7, 7=Invul->8)
	check(PS.ResolveMobileNotoriety(0, { Notoriety = 1 }, nil) == 2, "Raw noto 1 -> 2 (Blue)")
	check(PS.ResolveMobileNotoriety(0, { Notoriety = 2 }, nil) == 3, "Raw noto 2 -> 3 (Green)")
	check(PS.ResolveMobileNotoriety(0, { Notoriety = 3 }, nil) == 4, "Raw noto 3 -> 4 (CanAttack)")
	check(PS.ResolveMobileNotoriety(0, { Notoriety = 4 }, nil) == 5, "Raw noto 4 -> 5 (Criminal)")
	check(PS.ResolveMobileNotoriety(0, { Notoriety = 5 }, nil) == 6, "Raw noto 5 -> 6 (Orange)")
	check(PS.ResolveMobileNotoriety(0, { Notoriety = 6 }, nil) == 7, "Raw noto 6 -> 7 (Red)")
	check(PS.ResolveMobileNotoriety(0, { Notoriety = 7 }, nil) == 8, "Raw noto 7 -> 8 (Invul)")

	-- 4d. [BUG-615] Regression tests: TargetFilter unification (non-Felucca red NPC, OPL profession titles, GroupFinal guard, Felucca real PK)
	-- Case A: Non-Felucca (Trammel=1 / Ilshenar=2) Red 1-word NPC "Draelin" (even without OPL) -> exclude
	check(PS.EvaluateCandidate(201, "Draelin", 7, 100, {
		skipLiveChecks = true, facet = 1,
	}) == "exclude", "BUG-615 Case A1: Trammel red Draelin excluded")
	check(PS.EvaluateCandidate(202, "Draelin", 7, 100, {
		skipLiveChecks = true, facet = 2,
	}) == "exclude", "BUG-615 Case A2: Ilshenar red Draelin excluded")

	-- Case B: Felucca (facet=0) Red NPC "Draelin" + OPL Line 1 "Draelin The Mage" (TID 1050045) -> exclude
	check(PS.EvaluateCandidate(203, "Draelin", 7, 100, {
		skipLiveChecks = true, facet = 0,
		props = { PropertiesTids = { 1050045 }, PropertiesList = { L"Draelin The Mage" } },
	}) == "exclude", "BUG-615 Case B: Felucca red Draelin The Mage excluded")

	-- Case C: Felucca (facet=0) Red NPC "Ylthallynon, The Inquisitor" (comma + The, TID 1050045) -> exclude
	check(PS.EvaluateCandidate(204, "Ylthallynon", 7, 100, {
		skipLiveChecks = true, facet = 0,
		props = { PropertiesTids = { 1050045 }, PropertiesList = { L"Ylthallynon, The Inquisitor" } },
	}) == "exclude", "BUG-615 Case C: Felucca red Ylthallynon, The Inquisitor excluded")

	-- Case D: Blue Town NPC "Denby" + OPL Line 1 "Denby The Noble" (TID 1050045) -> exclude
	check(PS.EvaluateCandidate(205, "Denby", 2, 100, {
		skipLiveChecks = true, facet = 1,
		props = { PropertiesTids = { 1050045 }, PropertiesList = { L"Denby The Noble" } },
	}) == "exclude", "BUG-615 Case D: Blue town NPC Denby The Noble excluded")

	-- Case E: OverheadText.GroupCache="player" without GroupFinal=true (tentative 1-word NPC "Erol") -> need_opl
	if OverheadText then
		local prevCache = OverheadText.GroupCache and OverheadText.GroupCache[206]
		local prevFinal = OverheadText.GroupFinal and OverheadText.GroupFinal[206]
		local prevChecked = PS.OplChecked[206]
		OverheadText.GroupCache = OverheadText.GroupCache or {}
		OverheadText.GroupFinal = OverheadText.GroupFinal or {}
		OverheadText.GroupCache[206] = "player"
		OverheadText.GroupFinal[206] = nil
		PS.OplChecked[206] = nil
		check(PS.EvaluateCandidate(206, "Erol", 2, 100, {
			facet = 1,
		}) == "need_opl", "BUG-615 Case E: Tentative GroupCache=player without GroupFinal requires OPL")
		OverheadText.GroupCache[206] = prevCache
		OverheadText.GroupFinal[206] = prevFinal
		PS.OplChecked[206] = prevChecked
	end

	-- Case F: Felucca (facet=0) Real Red PK ("Killer" / "Lord Killer [PK]", OPL TID 1050045) -> pc
	check(PS.EvaluateCandidate(207, "Killer", 7, 100, {
		skipLiveChecks = true, facet = 0,
		props = { PropertiesTids = { 1050045 }, PropertiesList = { L"Killer" } },
	}) == "pc", "BUG-615 Case F1: Felucca real red PK Killer accepted")
	check(PS.EvaluateCandidate(208, "Lord Killer [PK]", 7, 100, {
		skipLiveChecks = true, facet = 0,
		props = { PropertiesTids = { 1050045 }, PropertiesList = { L"Lord Killer [PK]" } },
	}) == "pc", "BUG-615 Case F2: Felucca real red PK Lord Killer [PK] accepted")

	-- 5. Cooldown suppression check
	local savedLast = PS.LastNotifiedAt[999999]
	PS.LastNotifiedAt[999999] = 1000
	check(PS.ShouldSuppressByCooldown(999999, 1030, 60) == true, "Suppressed within 60s cooldown")
	check(PS.ShouldSuppressByCooldown(999999, 1061, 60) == false, "Allowed after 60s cooldown")
	PS.LastNotifiedAt[999999] = savedLast

	return (#failures == 0), failures
end

PS.RunSelfTest = PS.RunSelfTestSuite
