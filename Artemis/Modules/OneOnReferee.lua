----------------------------------------------------------------
-- Artemis Module: OneOnReferee.lua
-- File: Modules/OneOnReferee.lua
--
-- "OneOnレフリー" (1on1 Arena Referee & Spectator Suite)
-- - Single Action ID 5751 ("OneOnレフリー") in Group 15 + auxiliary
--   hotbar drag handle (Action ID 5752, hidden from catalog) for
--   1-key START / STOP.
-- - Symmetric 800x168 HUD (70%..130% scalable + position lock):
--   P1 Cyan (right-anchored HP & High-Water-Mark minHP% sub-bar)
--   vs Center Referee Tower (Clock, UP/3m/5m Timer, Verdict, Controls)
--   vs P2 Crimson (left-anchored HP & High-Water-Mark sub-bar).
-- - UO-accurate 1% survival clamp (prevents false KO when C++
--   25-step normalized CurrentHealth == 0 while alive) & instant
--   0% KO confirmation within 16 tiles on ghost transition, while
--   ignoring Hide/Invis/SmokeBomb/Recall disappearance.
-- - Canonical PaperdollManager slot tracking (Right=4/1, Left=5/2,
--   Bracelet=8/14, Ring=9/8) with fixed label pools, 2.0s gold swap
--   glow, safe IsMobile+dist<=18 PD request guard, and staggered
--   queueing so dual P1/P2 opens never collide.
-- - Non-destructive Modern PD (336x500) integration: P1/P2 PD pos
--   memory, 3-attribute spell speech bubbles above Talisman slot 12,
--   heavy-hit micro-shake, KO ease-out flip + WINNER / R.I.P. FX,
--   and automatic match log export via instant-destroy TextLog.
----------------------------------------------------------------

Artemis = Artemis or {}
OneOnReferee = {}
Artemis.OneOnReferee = OneOnReferee

local OOR = OneOnReferee

----------------------------------------------------------------
-- 1. UTF-8 <-> WString Safe Helpers (Strict GEMINI.md Rule #3)
----------------------------------------------------------------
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

local function NowTime()
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

local function GetPlayerId()
	return (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
end

local function GetClockHMS()
	if Interface and Interface.Clock and Interface.Clock.h then
		return string.format("%02d:%02d:%02d",
			tonumber(Interface.Clock.h) or 0,
			tonumber(Interface.Clock.m) or 0,
			tonumber(Interface.Clock.s) or 0)
	end
	if GetClockString then
		local ok, cs = pcall(GetClockString)
		if ok and cs then
			local s = S(cs)
			local h, m, sec = string.match(s, "(%d+):(%d+):(%d+)")
			if h and m and sec then
				return string.format("%02d:%02d:%02d", tonumber(h) or 0, tonumber(m) or 0, tonumber(sec) or 0)
			end
		end
	end
	local t = math.floor(NowTime())
	return string.format("%02d:%02d:%02d", math.floor(t / 3600) % 24, math.floor(t / 60) % 60, t % 60)
end

local function GetDateStampForFile()
	if GetTodaysDate then
		local ok, m, d, y = pcall(GetTodaysDate)
		if ok and y and m and d then
			local hms = string.gsub(GetClockHMS(), ":", "-")
			return string.format("%04d-%02d-%02d %s", tonumber(y) or 2026, tonumber(m) or 1, tonumber(d) or 1, hms)
		end
	end
	return "Match_" .. string.gsub(GetClockHMS(), ":", "-")
end

----------------------------------------------------------------
-- 2. Constants, Canonical Slot Map & Spell Attribute Tables
----------------------------------------------------------------
OOR.ACTION_ID          = 5751
OOR.ICON_ID            = 890071
OOR.COMMAND_W          = L"script OneOnReferee.ToggleWindow()"

OOR.START_ACTION_ID    = 5752 -- Auxiliary 1-key START/STOP action (hidden from catalog)
OOR.START_ICON_ID      = 890014
OOR.START_COMMAND_W    = L"script OneOnReferee.ToggleMatch()"

OOR.WIN_NAME           = "OneOnRefereeWindow"
OOR.SET_WIN_NAME       = "OneOnRefereeSettingsWindow"
OOR.EQUIP_WIN_P1       = "OneOnRefereeEquipP1"
OOR.EQUIP_WIN_P2       = "OneOnRefereeEquipP2"
OOR.EVENT_WIN          = "OneOnRefereeEventListener"
OOR.BUBBLE_WIN_PREFIX  = "OneOnRefereeBubble"
OOR.FX_WIN_PREFIX      = "OneOnRefereeFX"

OOR.HUD_W              = 800
OOR.HUD_H              = 168
OOR.BAR_FRAME_W        = 288
OOR.BAR_FRAME_H        = 36
OOR.BAR_TRACK_W        = 276
OOR.BAR_TRACK_H        = 24
OOR.SUB_TRACK_W        = 276
OOR.SUB_TRACK_H        = 8

OOR.EQUIP_W            = 316
OOR.EQUIP_H            = 426
OOR.PROP_LINES_POOL    = 4 -- Fixed pre-allocated property labels per slot (4 * 4 = 16 fixed labels)

OOR.SET_W              = 500
OOR.SET_H              = 404

OOR.SCALE_CHOICES      = { 0.70, 0.80, 0.90, 1.00, 1.10, 1.20, 1.30 }

OOR.STATE_STANDBY      = "STANDBY"
OOR.STATE_RUNNING      = "RUNNING"
OOR.STATE_FINISHED     = "FINISHED"

OOR.TIMER_UP           = "UP"
OOR.TIMER_3M           = "3M"
OOR.TIMER_5M           = "5M"

-- Context Menu Return Codes (non-overlapping 57510..57549 range)
OOR.CTX_START_STOP     = 57510
OOR.CTX_AUTO_REGISTER  = 57511
OOR.CTX_TOGGLE_AUTOCAM = 57512
OOR.CTX_TIMER_UP       = 57513
OOR.CTX_TIMER_3M       = 57514
OOR.CTX_TIMER_5M       = 57515
OOR.CTX_RESET_ALL      = 57516
OOR.CTX_OPEN_SETTINGS  = 57517
OOR.CTX_TOGGLE_EQUIP1  = 57518
OOR.CTX_TOGGLE_EQUIP2  = 57519
OOR.CTX_TOGGLE_LOCK    = 57520
OOR.CTX_SAVE_LOG_NOW   = 57521
OOR.CTX_DRAG_START_ACT = 57522
OOR.CTX_DRAG_MAIN_ACT  = 57523
OOR.CTX_SPAWN_START_HB = 57524
OOR.CTX_SPAWN_MAIN_HB  = 57525
OOR.CTX_RESET_BUBBLE   = 57526
OOR.CTX_SCALE_BASE     = 57600 -- + pct (70..130)

-- Canonical UO_Artemis PaperdollManager.lua Slot Mapping (§5.4)
OOR.EQUIP_SLOTS = {
	{ uiIdx = 1, key = "right",    label = "右手・主武器",   short = "右手", pdSlot = 4, eqPos = 1  },
	{ uiIdx = 2, key = "left",     label = "左手・盾/両手",  short = "左手", pdSlot = 5, eqPos = 2  },
	{ uiIdx = 3, key = "bracelet", label = "ブレスレット",   short = "腕輪", pdSlot = 8, eqPos = 14 },
	{ uiIdx = 4, key = "ring",     label = "指輪 (リング)",  short = "指輪", pdSlot = 9, eqPos = 8  },
}

OOR.COLORS = {
	P1Fill       = { r = 0,   g = 210, b = 255 },
	P1FillHit    = { r = 165, g = 245, b = 255 },
	P1Name       = { r = 125, g = 232, b = 255 },
	P1Border     = { r = 38,  g = 152, b = 204, a = 0.95 },
	P2Fill       = { r = 255, g = 70,  b = 80  },
	P2FillHit    = { r = 255, g = 175, b = 180 },
	P2Name       = { r = 255, g = 140, b = 148 },
	P2Border     = { r = 208, g = 58,  b = 72,  a = 0.95 },
	MinBarGold   = { r = 255, g = 195, b = 40  },
	DeadBar      = { r = 72,  g = 78,  b = 90  },
	DeadText     = { r = 255, g = 92,  b = 98  },
	TimerNormal  = { r = 248, g = 250, b = 255 },
	TimerWarn    = { r = 255, g = 78,  b = 78  },
	VerdictGold  = { r = 255, g = 216, b = 75  },
	VerdictCyan  = { r = 90,  g = 228, b = 255 },
	VerdictRed   = { r = 255, g = 115, b = 122 },
	CardDarkBG   = { r = 10,  g = 14,  b = 22,  a = 0.94 },
	CardBorder   = { r = 54,  g = 68,  b = 92,  a = 0.92 },
	SwapGoldBdr  = { r = 255, g = 205, b = 52,  a = 1.00 },
	SwapGoldBG   = { r = 52,  g = 40,  b = 14,  a = 0.95 },
}

-- Spell Attribute Classification: HEAL (Emerald), FIRE (Crimson), ELEC (Sapphire)
local HEAL_SPELLS = {
	[4]   = true, -- Heal
	[6]   = true, -- Reactive Armor
	[11]  = true, -- Cure
	[15]  = true, -- Protection
	[16]  = true, -- Strength
	[17]  = true, -- Bless
	[25]  = true, -- Arch Cure
	[26]  = true, -- Arch Protection
	[29]  = true, -- Greater Heal
	[36]  = true, -- Magic Reflection
	[44]  = true, -- Invisibility
	[59]  = true, -- Resurrection
	[201] = true, -- Cleanse by Fire
	[202] = true, -- Close Wounds
	[203] = true, -- Consecrate Weapon
	[205] = true, -- Divine Fury
	[209] = true, -- Noble Sacrifice
	[210] = true, -- Remove Curse
	[601] = true, -- Arcane Circle
	[602] = true, -- Gift of Renewal
	[604] = true, -- Attune Weapon
	[610] = true, -- Cleansing Winds
	[614] = true, -- Gift of Life
	[678] = true, -- Healing Stone
	[682] = true, -- Enchant
}

local FIRE_SPELLS = {
	[5]   = true, -- Magic Arrow
	[18]  = true, -- Fireball
	[28]  = true, -- Fire Field
	[43]  = true, -- Explosion
	[51]  = true, -- Flame Strike
	[55]  = true, -- Meteor Swarm
	[57]  = true, -- Earthquake
	[113] = true, -- Vengeful Spirit
	[116] = true, -- Wither
	[605] = true, -- Thunderstorm
	[609] = true, -- Wildfire
	[684] = true, -- Bombard
	[691] = true, -- Hail Storm
	[692] = true, -- Nether Cyclone
}

local OFFENSIVE_SPELLS = {
	[1]   = true, [3]   = true, [5]   = true, [8]   = true, [12]  = true,
	[18]  = true, [20]  = true, [27]  = true, [28]  = true, [30]  = true,
	[31]  = true, [37]  = true, [38]  = true, [39]  = true, [41]  = true,
	[42]  = true, [43]  = true, [46]  = true, [47]  = true, [49]  = true,
	[51]  = true, [53]  = true, [55]  = true, [57]  = true,
	[102] = true, [104] = true, [105] = true, [108] = true, [110] = true,
	[111] = true, [113] = true, [114] = true, [116] = true,
	[207] = true, [402] = true, [501] = true, [502] = true,
	[605] = true, [606] = true, [608] = true, [609] = true, [611] = true,
	[615] = true, [679] = true, [681] = true, [683] = true, [684] = true,
	[686] = true, [689] = true, [691] = true, [692] = true,
}

----------------------------------------------------------------
-- 3. Persistent Settings & Live Match State
----------------------------------------------------------------
OOR.Settings = {
	WindowOpen       = false,
	Locked           = false,
	Scale            = 1.00,
	TimerMode        = OOR.TIMER_3M,
	AutoOpenPD       = true,
	AutoOpenEquip    = false,
	EquipP1Open      = false,
	EquipP2Open      = false,
	SpellBubbles     = true,
	WinLoseFX        = true,
	AutoCamera       = false,
	IncludeSelfAuto  = false,
	SayAnnounce      = false,
	AutoSaveLog      = true,
	BubbleOffX1      = 0,
	BubbleOffY1      = -100,
	BubbleOffX2      = 0,
	BubbleOffY2      = -100,
	PDP1X            = -1,
	PDP1Y            = -1,
	PDP2X            = -1,
	PDP2Y            = -1,
}

local function CreateEmptyFighter(side)
	return {
		side             = side,
		mobId            = 0,
		name             = (side == 1) and "未登録 (P1)" or "未登録 (P2)",
		hpPct            = 100,
		minHPPct         = 100,
		isDead           = false,
		isVisible        = false,
		everSeenAlive    = false,
		needsResync      = false,
		userClosedPD     = false,
		lastPDReqAt      = -10,
		recentHpRef      = 100,
		recentHpTime     = 0,
		hitFlashUntil    = 0,
		subBannerText    = "待機中",
		subBannerColor   = { r = 158, g = 172, b = 194 },
		lastOffSpellId   = 0,
		lastOffSpellName = nil,
		lastOffSpellTime = -99,
		equipIds         = { 0, 0, 0, 0 },
		equipNames       = { "", "", "", "" },
		equipSwapAt      = { "", "", "", "" },
		slotGlowUntil    = { 0, 0, 0, 0 },
		equipInitialized = false,
		swapHistory      = {},
	}
end

OOR.Fighters = {
	[1] = CreateEmptyFighter(1),
	[2] = CreateEmptyFighter(2),
}

OOR.Match = {
	state            = OOR.STATE_STANDBY,
	startedAt        = 0,
	startedClock     = "",
	elapsedSec       = 0,
	durationSec      = 180,
	verdictTitle     = "STANDBY",
	verdictDetail    = "P1・P2を選択して START",
	verdictColor     = OOR.COLORS.TimerNormal,
	winnerSide       = 0,
	finishingBlow    = "",
	endReason        = "",
}

OOR.PendingTargetSide  = nil
OOR.CandidatePairIdx   = 0
OOR.PendingPDOpens     = {} -- Array of { side, mobId, fireAt }
OOR.RegisteredMobiles  = {} -- [mobId] = true (tracked by OOR)
OOR.RegisteredObjects  = {} -- [itemId] = true (tracked by OOR)
OOR.RegisteredItemProp = {} -- [itemId] = true (tracked by OOR)

-- Animation & Bubble Runtime Pools (Fixed 2-slot pools, zero dynamic growth!)
OOR.Bubbles = {
	[1] = { active = false, mobId = 0, expireAt = 0, fadeStart = 0, dragging = false, dragStartMX = 0, dragStartMY = 0, baseOffX = 0, baseOffY = -100 },
	[2] = { active = false, mobId = 0, expireAt = 0, fadeStart = 0, dragging = false, dragStartMX = 0, dragStartMY = 0, baseOffX = 0, baseOffY = -100 },
}

OOR.PDShakes = {
	[1] = { active = false, mobId = 0, elapsed = 0, duration = 0.42, baseX = nil, baseY = nil },
	[2] = { active = false, mobId = 0, elapsed = 0, duration = 0.42, baseX = nil, baseY = nil },
}

OOR.FXStates = {
	[1] = { active = false, kind = "WINNER", mobId = 0, elapsed = 0, duration = 6.5, flipDone = true },
	[2] = { active = false, kind = "TOMB",   mobId = 0, elapsed = 0, duration = 6.5, flipDone = true },
}

-- Auto-Camera combat activity tracker ([mobId] = lastCombatEventTime)
OOR.CombatActivity = {}
OOR.AutoCamScanAcc = 0
OOR.FastTickAcc    = 0

-- Dirty-Check Render Cache (Prevents redundant LabelSetText / WindowSetDimensions calls!)
OOR.RenderCache = {
	clockStr       = "",
	timerStr       = "",
	timerWarn      = nil,
	modeBtnStr     = "",
	verdictStr     = "",
	startBtnStr    = "",
	startBtnStyle  = "",
	lockedState    = nil,
	p1 = { name = "", hpPct = -1, minPct = -1, isDead = nil, hitFlash = nil, minTxt = "", subTxt = "" },
	p2 = { name = "", hpPct = -1, minPct = -1, isDead = nil, hitFlash = nil, minTxt = "", subTxt = "" },
}

OOR.ControlsBuilt    = false
OOR.SetControlsBuilt = false
OOR.EquipBuilt       = { [1] = false, [2] = false }
OOR.EquipSlotRefs    = { [1] = {}, [2] = {} }
OOR.Initialized      = false
OOR._SuppressPDMove  = false

----------------------------------------------------------------
-- 4. DataStore Persistence Helpers
----------------------------------------------------------------
local function SaveNum(k, v)
	if Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber(k, tonumber(v) or 0)
	end
end
local function LoadNum(k, def)
	if Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local v = Artemis.DataStore.LoadNumber(k, def)
		if v ~= nil then return v end
	end
	return def
end
local function SaveBool(k, v)
	if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean(k, v == true)
	end
end
local function LoadBool(k, def)
	if Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		local v = Artemis.DataStore.LoadBoolean(k, def)
		if v ~= nil then return v end
	end
	return def
end
local function SaveStr(k, v)
	if Artemis.DataStore and Artemis.DataStore.SaveString then
		Artemis.DataStore.SaveString(k, tostring(v or ""))
	end
end
local function LoadStr(k, def)
	if Artemis.DataStore and Artemis.DataStore.LoadString then
		local v = Artemis.DataStore.LoadString(k, def)
		if v ~= nil then return v end
	end
	return def
end

function OOR.SaveAllSettings()
	local st = OOR.Settings
	SaveBool("Artemis_OOR_WinOpen",       st.WindowOpen)
	SaveBool("Artemis_OOR_Locked",        st.Locked)
	SaveNum("Artemis_OOR_ScalePct",       math.floor((st.Scale or 1.0) * 100 + 0.5))
	SaveStr("Artemis_OOR_TimerMode",      st.TimerMode or OOR.TIMER_3M)
	SaveBool("Artemis_OOR_AutoOpenPD",    st.AutoOpenPD)
	SaveBool("Artemis_OOR_AutoOpenEquip", st.AutoOpenEquip)
	SaveBool("Artemis_OOR_EquipP1Open",   st.EquipP1Open)
	SaveBool("Artemis_OOR_EquipP2Open",   st.EquipP2Open)
	SaveBool("Artemis_OOR_SpellBubbles",  st.SpellBubbles)
	SaveBool("Artemis_OOR_WinLoseFX",     st.WinLoseFX)
	SaveBool("Artemis_OOR_AutoCamera",    st.AutoCamera)
	SaveBool("Artemis_OOR_IncludeSelf",   st.IncludeSelfAuto)
	SaveBool("Artemis_OOR_SayAnnounce",   st.SayAnnounce)
	SaveBool("Artemis_OOR_AutoSaveLog",   st.AutoSaveLog)
	SaveNum("Artemis_OOR_BubX1",          st.BubbleOffX1 or 0)
	SaveNum("Artemis_OOR_BubY1",          st.BubbleOffY1 or -100)
	SaveNum("Artemis_OOR_BubX2",          st.BubbleOffX2 or 0)
	SaveNum("Artemis_OOR_BubY2",          st.BubbleOffY2 or -100)
	SaveNum("Artemis_OOR_PDP1_X",         st.PDP1X or -1)
	SaveNum("Artemis_OOR_PDP1_Y",         st.PDP1Y or -1)
	SaveNum("Artemis_OOR_PDP2_X",         st.PDP2X or -1)
	SaveNum("Artemis_OOR_PDP2_Y",         st.PDP2Y or -1)
end

function OOR.LoadAllSettings()
	local st = OOR.Settings
	st.WindowOpen       = LoadBool("Artemis_OOR_WinOpen",       false)
	st.Locked           = LoadBool("Artemis_OOR_Locked",        false)
	local scPct         = LoadNum("Artemis_OOR_ScalePct",       100)
	st.Scale            = math.max(0.70, math.min(1.30, (tonumber(scPct) or 100) / 100.0))
	local tm            = LoadStr("Artemis_OOR_TimerMode",      OOR.TIMER_3M)
	if tm ~= OOR.TIMER_UP and tm ~= OOR.TIMER_3M and tm ~= OOR.TIMER_5M then
		tm = OOR.TIMER_3M
	end
	st.TimerMode        = tm
	st.AutoOpenPD       = LoadBool("Artemis_OOR_AutoOpenPD",    true)
	st.AutoOpenEquip    = LoadBool("Artemis_OOR_AutoOpenEquip", false)
	st.EquipP1Open      = LoadBool("Artemis_OOR_EquipP1Open",   false)
	st.EquipP2Open      = LoadBool("Artemis_OOR_EquipP2Open",   false)
	st.SpellBubbles     = LoadBool("Artemis_OOR_SpellBubbles",  true)
	st.WinLoseFX        = LoadBool("Artemis_OOR_WinLoseFX",     true)
	st.AutoCamera       = LoadBool("Artemis_OOR_AutoCamera",    false)
	st.IncludeSelfAuto  = LoadBool("Artemis_OOR_IncludeSelf",   false)
	st.SayAnnounce      = LoadBool("Artemis_OOR_SayAnnounce",   false)
	st.AutoSaveLog      = LoadBool("Artemis_OOR_AutoSaveLog",   true)
	st.BubbleOffX1      = LoadNum("Artemis_OOR_BubX1",          0)
	st.BubbleOffY1      = LoadNum("Artemis_OOR_BubY1",          -100)
	st.BubbleOffX2      = LoadNum("Artemis_OOR_BubX2",          0)
	st.BubbleOffY2      = LoadNum("Artemis_OOR_BubY2",          -100)
	st.PDP1X            = LoadNum("Artemis_OOR_PDP1_X",         -1)
	st.PDP1Y            = LoadNum("Artemis_OOR_PDP1_Y",         -1)
	st.PDP2X            = LoadNum("Artemis_OOR_PDP2_X",         -1)
	st.PDP2Y            = LoadNum("Artemis_OOR_PDP2_Y",         -1)

	OOR.Match.durationSec = (tm == OOR.TIMER_5M) and 300 or ((tm == OOR.TIMER_3M) and 180 or 0)
end

----------------------------------------------------------------
-- 5. Safe WindowData Registration & Leak-Free Cleanup
----------------------------------------------------------------
local function IsMobileStillUsedElsewhere(mobId)
	if not mobId or mobId <= 0 then return false end
	if mobId == GetPlayerId() then return true end
	if OOR.Fighters[1].mobId == mobId or OOR.Fighters[2].mobId == mobId then
		return true
	end
	if PaperdollWindow and PaperdollWindow.OpenPaperdolls and PaperdollWindow.OpenPaperdolls[mobId] then
		return true
	end
	if DoesWindowNameExist("PaperdollWindow" .. tostring(mobId)) then
		return true
	end
	if MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[mobId] then
		return true
	end
	if TargetWindow and tonumber(TargetWindow.TargetId) == mobId then
		return true
	end
	if Artemis.DataStore and Artemis.DataStore.ActiveMobiles and Artemis.DataStore.ActiveMobiles[mobId] then
		return true
	end
	return false
end

local function IsItemStillUsedElsewhere(itemId)
	if not itemId or itemId <= 0 then return false end
	for side = 1, 2 do
		local eq = OOR.Fighters[side].equipIds
		for i = 1, 4 do
			if eq[i] == itemId then
				return true
			end
		end
	end
	if PaperdollWindow and PaperdollWindow.RegisteredSlotObjects then
		for _, slotTbl in pairs(PaperdollWindow.RegisteredSlotObjects) do
			if type(slotTbl) == "table" then
				for _, sid in pairs(slotTbl) do
					if sid == itemId then
						return true
					end
				end
			end
		end
	end
	if ContainerWindow and ContainerWindow.CanUnregisterObjectInfo and not ContainerWindow.CanUnregisterObjectInfo(itemId, nil) then
		return true
	end
	if HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[itemId] then
		return true
	end
	return false
end

function OOR.RegisterMobileDataSafe(mobId)
	mobId = tonumber(mobId) or 0
	if mobId <= 0 or not WindowData then return end
	if WindowData.MobileName and not WindowData.MobileName[mobId] then
		pcall(RegisterWindowData, WindowData.MobileName.Type, mobId)
	end
	if WindowData.MobileStatus and not WindowData.MobileStatus[mobId] then
		pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobId)
	end
	if mobId ~= GetPlayerId() and WindowData.Paperdoll and not WindowData.Paperdoll[mobId] then
		pcall(RegisterWindowData, WindowData.Paperdoll.Type, mobId)
	end
	OOR.RegisteredMobiles[mobId] = true
end

function OOR.RegisterItemDataSafe(itemId)
	itemId = tonumber(itemId) or 0
	if itemId <= 0 or not WindowData then return end
	if WindowData.ObjectInfo and not WindowData.ObjectInfo[itemId] then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, itemId)
		OOR.RegisteredObjects[itemId] = true
	end
	if WindowData.ItemProperties and not WindowData.ItemProperties[itemId] then
		pcall(RegisterWindowData, WindowData.ItemProperties.Type, itemId)
		OOR.RegisteredItemProp[itemId] = true
	end
end

function OOR.ReleaseUnusedItemData(itemId)
	itemId = tonumber(itemId) or 0
	if itemId <= 0 or IsItemStillUsedElsewhere(itemId) then
		return
	end
	if OOR.RegisteredObjects[itemId] then
		OOR.RegisteredObjects[itemId] = nil
		if WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId] then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, itemId)
		end
	end
	if OOR.RegisteredItemProp[itemId] then
		OOR.RegisteredItemProp[itemId] = nil
		if WindowData and WindowData.ItemProperties and WindowData.ItemProperties[itemId] then
			pcall(UnregisterWindowData, WindowData.ItemProperties.Type, itemId)
		end
	end
end

function OOR.SweepUnusedRegistrations()
	for itemId, _ in pairs(OOR.RegisteredObjects) do
		OOR.ReleaseUnusedItemData(itemId)
	end
	for itemId, _ in pairs(OOR.RegisteredItemProp) do
		OOR.ReleaseUnusedItemData(itemId)
	end
	for mobId, _ in pairs(OOR.RegisteredMobiles) do
		if not IsMobileStillUsedElsewhere(mobId) then
			OOR.RegisteredMobiles[mobId] = nil
			if WindowData then
				if WindowData.Paperdoll and WindowData.Paperdoll[mobId] then
					pcall(UnregisterWindowData, WindowData.Paperdoll.Type, mobId)
				end
				if WindowData.MobileStatus and WindowData.MobileStatus[mobId] then
					pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mobId)
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 6. Fighter Name, PD Open Guard & Canonical Equipment Sync
----------------------------------------------------------------
local function CleanMobileDisplayName(rawName)
	local s = tostring(rawName or "")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	-- Strip guild tag [XXX] or title suffixes if excessively long while keeping main character name clear
	local beforeComma = string.match(s, "^([^,]+)")
	if beforeComma and #beforeComma >= 2 then
		s = string.gsub(beforeComma, "%s+$", "")
	end
	return (s ~= "") and s or "Unknown"
end

function OOR.ResolveMobileName(mobId)
	mobId = tonumber(mobId) or 0
	if mobId <= 0 then return "未登録" end
	if mobId == GetPlayerId() then
		local pName = WindowData and WindowData.MobileName and WindowData.MobileName[mobId] and WindowData.MobileName[mobId].MobName
		if pName then
			return CleanMobileDisplayName(S(pName))
		end
	end
	local mName = (Artemis.DataStore and Artemis.DataStore.GetMobileName and Artemis.DataStore.GetMobileName(mobId, true))
		or (WindowData and WindowData.MobileName and WindowData.MobileName[mobId])
	if mName and mName.MobName then
		return CleanMobileDisplayName(S(mName.MobName))
	end
	local pd = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[mobId]
	if pd and pd.charName then
		return CleanMobileDisplayName(S(pd.charName))
	end
	return string.format("ID:%d", mobId)
end

function OOR.GetSideForMobile(mobId)
	mobId = tonumber(mobId) or 0
	if mobId <= 0 then return nil end
	if OOR.Fighters[1].mobId == mobId then return 1 end
	if OOR.Fighters[2].mobId == mobId then return 2 end
	return nil
end

-- Safe Staggered Paperdoll Request (§5.4: NEVER call RequestContextMenu off-screen/invisible!)
function OOR.QueueSafePaperdollOpen(side, delaySec)
	local f = OOR.Fighters[side]
	if not f or f.mobId <= 0 or not OOR.Settings.AutoOpenPD or f.userClosedPD then
		return
	end
	local pdWin = "PaperdollWindow" .. tostring(f.mobId)
	if DoesWindowNameExist(pdWin) and WindowGetShowing(pdWin) then
		OOR.ApplySavedPaperdollPos(side, pdWin)
		return
	end
	local targetTime = NowTime() + (tonumber(delaySec) or 0.05)
	for i = #OOR.PendingPDOpens, 1, -1 do
		if OOR.PendingPDOpens[i].side == side then
			table.remove(OOR.PendingPDOpens, i)
		end
	end
	table.insert(OOR.PendingPDOpens, { side = side, mobId = f.mobId, fireAt = targetTime })
end

function OOR.StepPendingPDOpens()
	if #OOR.PendingPDOpens == 0 then return end
	local now = NowTime()
	for i = #OOR.PendingPDOpens, 1, -1 do
		local req = OOR.PendingPDOpens[i]
		if now >= req.fireAt then
			table.remove(OOR.PendingPDOpens, i)
			local f = OOR.Fighters[req.side]
			if f and f.mobId == req.mobId and OOR.Settings.AutoOpenPD and not f.userClosedPD then
				local mobId = f.mobId
				local pdWin = "PaperdollWindow" .. tostring(mobId)
				if not DoesWindowNameExist(pdWin) and (now - (f.lastPDReqAt or -10)) >= 2.2 then
					if mobId == GetPlayerId() then
						f.lastPDReqAt = now
						if UserActionUseItem then
							pcall(UserActionUseItem, mobId, true)
						end
					else
						local vis  = (IsMobile ~= nil) and (IsMobile(mobId) == true)
						local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobId)) or -1
						if vis and dist >= 0 and dist <= 18 then
							f.lastPDReqAt = now
							if ContextMenu and ContextMenu.RequestContextAction then
								local openCode = (ContextMenu.DefaultValues and ContextMenu.DefaultValues.OpenPaperdoll) or 520
								pcall(ContextMenu.RequestContextAction, mobId, openCode)
							end
						end
					end
				end
			end
		end
	end
end

-- Extract clean item name & up to 4 key property summary lines for the fixed label pool
local function ExtractItemNameAndSummary(itemId)
	itemId = tonumber(itemId) or 0
	if itemId <= 0 then
		return "（未装備）", {}
	end
	OOR.RegisterItemDataSafe(itemId)

	local itemName = ""
	local lines = {}
	local props = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[itemId]
	if props and props.PropertiesList and #props.PropertiesList > 0 then
		itemName = S(props.PropertiesList[1])
		if WindowUtils and WindowUtils.translateMarkup and props.PropertiesList[1] then
			local ok, cleanW = pcall(WindowUtils.translateMarkup, props.PropertiesList[1])
			if ok and cleanW then
				itemName = S(cleanW)
			end
		end
		for i = 2, #props.PropertiesList do
			if #lines >= OOR.PROP_LINES_POOL then
				break
			end
			local lw = props.PropertiesList[i]
			if lw then
				local lineStr = S(lw)
				if WindowUtils and WindowUtils.translateMarkup then
					local ok, cw = pcall(WindowUtils.translateMarkup, lw)
					if ok and cw then lineStr = S(cw) end
				end
				lineStr = string.gsub(lineStr, "<[^>]+>", "")
				lineStr = string.gsub(lineStr, "^%s+", "")
				lineStr = string.gsub(lineStr, "%s+$", "")
				if lineStr ~= ""
					and not string.find(lineStr, "^Weight:")
					and not string.find(lineStr, "^重さ:")
					and not string.find(lineStr, "^Blessed")
					and not string.find(lineStr, "^Insured")
					and not string.find(lineStr, "^ブレス")
					and not string.find(lineStr, "^保険") then
					table.insert(lines, lineStr)
				end
			end
		end
	end

	if itemName == "" then
		local obj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
		if obj and obj.name then
			itemName = S(obj.name)
		end
	end
	itemName = string.gsub(itemName, "<[^>]+>", "")
	itemName = string.gsub(itemName, "^%s+", "")
	itemName = string.gsub(itemName, "%s+$", "")
	if itemName == "" then
		itemName = string.format("Item #%d", itemId)
	end
	return itemName, lines
end

-- Strict Hue Zero-Guard Item Icon Renderer (GEMINI.md Rule #5)
local function RenderEquipSlotIcon(iconWin, itemId)
	if not iconWin or not DoesWindowNameExist(iconWin) then return end
	itemId = tonumber(itemId) or 0
	if itemId <= 0 then
		WindowSetShowing(iconWin, false)
		return
	end

	local obj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
	if obj and PaperdollWindow and PaperdollWindow.SetSlotItemIcon and PaperdollWindow.SetSlotItemIcon(iconWin, obj) then
		WindowSetShowing(iconWin, true)
		return
	end
	if obj and obj.iconName and obj.iconName ~= "" then
		DynamicImageSetTexture(iconWin, obj.iconName, 0, 0)
		local sc = tonumber(obj.iconScale) or 1.0
		DynamicImageSetTextureScale(iconWin, sc)
		local hue = obj.hue
		if type(hue) == "table" and ((tonumber(hue.r) or 0) > 0 or (tonumber(hue.g) or 0) > 0 or (tonumber(hue.b) or 0) > 0) then
			WindowSetTintColor(iconWin, tonumber(hue.r) or 255, tonumber(hue.g) or 255, tonumber(hue.b) or 255)
		else
			WindowSetTintColor(iconWin, 255, 255, 255)
		end
		WindowSetShowing(iconWin, true)
		return
	end
	if obj and (tonumber(obj.objectType) or 0) > 0 and WindowUtils and WindowUtils.DrawObjectIcon then
		pcall(WindowUtils.DrawObjectIcon, tonumber(obj.objectType), tonumber(obj.hueId) or 0, iconWin, 44, 44)
		WindowSetShowing(iconWin, true)
		return
	end
	WindowSetShowing(iconWin, false)
end

function OOR.SyncFighterEquipment(side, allowSwapLog)
	local f = OOR.Fighters[side]
	if not f or f.mobId <= 0 then return end

	local mobId    = f.mobId
	local isSelf   = (mobId == GetPlayerId())
	local pdData   = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[mobId]
	local eqSlots  = WindowData and WindowData.PlayerEquipmentSlot
	local hasAnySource = (isSelf and eqSlots ~= nil) or (pdData ~= nil)
	if not hasAnySource then
		return
	end

	local now   = NowTime()
	local clock = GetClockHMS()
	local changedAny = false

	for uiIdx = 1, 4 do
		local def   = OOR.EQUIP_SLOTS[uiIdx]
		local newId = 0
		if isSelf and eqSlots and eqSlots[def.eqPos] then
			newId = tonumber(eqSlots[def.eqPos].objectId) or 0
		end
		if newId == 0 and pdData and pdData[def.pdSlot] then
			newId = tonumber(pdData[def.pdSlot].slotId) or 0
		end

		local prevId = f.equipIds[uiIdx] or 0
		if newId ~= prevId then
			changedAny = true
			f.equipIds[uiIdx] = newId
			if newId > 0 then
				OOR.RegisterItemDataSafe(newId)
			end
			local newName, _ = ExtractItemNameAndSummary(newId)
			f.equipNames[uiIdx] = (newId > 0) and newName or "（解除）"

			if f.equipInitialized and allowSwapLog ~= false then
				f.equipSwapAt[uiIdx]   = clock
				f.slotGlowUntil[uiIdx] = now + 2.0
				local dispItem = (newId > 0) and newName or "外した"
				local msg = string.format("★持ち替え [%s] %s (%s)", clock, def.short, dispItem)
				f.subBannerText  = msg
				f.subBannerColor = { r = 255, g = 216, b = 82 }
				if OOR.Match.state == OOR.STATE_RUNNING and #f.swapHistory < 32 then
					table.insert(f.swapHistory, string.format("[%s] %s: %s", clock, def.label, dispItem))
				end
			end

			if prevId > 0 then
				OOR.ReleaseUnusedItemData(prevId)
			end
		elseif newId > 0 and (f.equipNames[uiIdx] == "" or string.find(f.equipNames[uiIdx], "^Item #")) then
			local resolvedName, _ = ExtractItemNameAndSummary(newId)
			if resolvedName ~= f.equipNames[uiIdx] then
				f.equipNames[uiIdx] = resolvedName
				changedAny = true
			end
		end
	end

	f.equipInitialized = true
	if changedAny or OOR.IsEquipWindowVisible(side) then
		OOR.RefreshEquipWindow(side)
	end
end

----------------------------------------------------------------
-- 7. UO-Accurate 1% Survival Clamp, KO Engine & Verdict (§5.3)
----------------------------------------------------------------
function OOR.PollFighterHealth(side)
	local f = OOR.Fighters[side]
	if not f or f.mobId <= 0 then return end

	local mobId  = f.mobId
	local isSelf = (mobId == GetPlayerId())
	local now    = NowTime()

	-- Resolve latest character name if it was temporary "ID:xxxx"
	if string.find(f.name, "^ID:") or f.name == "" then
		local rn = OOR.ResolveMobileName(mobId)
		if not string.find(rn, "^ID:") then
			f.name = rn
		end
	end

	if isSelf then
		f.isVisible = true
		local ps    = WindowData and WindowData.PlayerStatus
		local ms    = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
		local curHP = ps and tonumber(ps.CurrentHealth) or 0
		local maxHP = ps and tonumber(ps.MaxHealth) or 100
		if maxHP <= 0 then maxHP = 100 end

		local deadFlag = (ms and ms.IsDead == true)
			or (curHP <= 0 and IsHealthBarEnabled and IsHealthBarEnabled(mobId) == false)

		if deadFlag and f.everSeenAlive then
			f.isDead   = true
			f.hpPct    = 0
			f.minHPPct = 0
		else
			f.everSeenAlive = true
			if OOR.Match.state ~= OOR.STATE_FINISHED then
				f.isDead = false
			end
			local pct = math.floor((curHP / maxHP) * 100 + 0.5)
			if pct <= 0 then pct = 1 end -- Survival 1% clamp!
			pct = math.max(1, math.min(100, pct))
			OOR.ApplyFighterNewHpPct(side, pct, now)
		end
	else
		local vis  = (IsMobile == nil) or (IsMobile(mobId) == true)
		local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobId)) or -1

		if not vis then
			-- Hide / Stealth / Invis / SmokeBomb / Recall out: freeze last valid HP, NEVER false-KO!
			f.isVisible   = false
			f.needsResync = true
			return
		end

		f.isVisible = true
		if f.needsResync then
			f.needsResync = false
			OOR.RegisterMobileDataSafe(mobId)
			OOR.SyncFighterEquipment(side, OOR.Match.state == OOR.STATE_RUNNING)
			OOR.QueueSafePaperdollOpen(side, (side == 1) and 0.10 or 0.75)
		end

		local ms        = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
		local hbEnabled = (IsHealthBarEnabled == nil) or (IsHealthBarEnabled(mobId) == true)
		local msDead    = (ms and ms.IsDead == true)

		-- Confirmed KO within 16 tiles when healthbar disables (player turned into ghost) or IsDead == true
		if f.everSeenAlive and dist >= 0 and dist <= 16 and (not hbEnabled or msDead) then
			f.isDead   = true
			f.hpPct    = 0
			f.minHPPct = 0
		elseif ms and (tonumber(ms.MaxHealth) or 0) > 0 then
			local curH = tonumber(ms.CurrentHealth) or 0
			local maxH = tonumber(ms.MaxHealth) or 25
			f.everSeenAlive = true
			if OOR.Match.state ~= OOR.STATE_FINISHED then
				f.isDead = false
			end
			local pct = math.floor((curH / maxH) * 100 + 0.5)
			-- UO 25-bar normalization can report CurrentHealth == 0 when player still has 1..5 real HP!
			if pct <= 0 and hbEnabled then
				pct = 1
			end
			pct = math.max(1, math.min(100, pct))
			OOR.ApplyFighterNewHpPct(side, pct, now)
		end
	end

	-- Instant KO verdict trigger if a match is running
	if OOR.Match.state == OOR.STATE_RUNNING and (OOR.Fighters[1].isDead or OOR.Fighters[2].isDead) then
		-- Poll the other side once immediately to catch simultaneous Double K.O. in the same frame!
		local otherSide = (side == 1) and 2 or 1
		if not OOR.Fighters[otherSide].isDead and OOR.Fighters[otherSide].mobId > 0 then
			local oms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[OOR.Fighters[otherSide].mobId]
			local ohb = (IsHealthBarEnabled == nil) or (IsHealthBarEnabled(OOR.Fighters[otherSide].mobId) == true)
			local odist = (GetDistanceFromPlayer and GetDistanceFromPlayer(OOR.Fighters[otherSide].mobId)) or -1
			if OOR.Fighters[otherSide].everSeenAlive and odist >= 0 and odist <= 16 and (not ohb or (oms and oms.IsDead == true)) then
				OOR.Fighters[otherSide].isDead   = true
				OOR.Fighters[otherSide].hpPct    = 0
				OOR.Fighters[otherSide].minHPPct = 0
			end
		end
		OOR.FinishMatch("KO")
	end
end

function OOR.ApplyFighterNewHpPct(side, newPct, now)
	local f = OOR.Fighters[side]
	local prevPct = f.hpPct or newPct

	if (now - (f.recentHpTime or 0)) > 0.85 or newPct > (f.recentHpRef or newPct) then
		f.recentHpRef  = prevPct
		f.recentHpTime = now
	end

	local drop = (f.recentHpRef or newPct) - newPct
	if prevPct > newPct then
		OOR.CombatActivity[f.mobId] = now
	end

	f.hpPct = newPct
	if OOR.Match.state == OOR.STATE_RUNNING then
		if newPct < (f.minHPPct or 100) then
			f.minHPPct = newPct
		end
	else
		f.minHPPct = newPct
	end

	-- Heavy hit (>= 18% drop within 0.85s): flash bar + micro-shake Paperdoll!
	if drop >= 18 and prevPct > newPct then
		f.recentHpRef   = newPct
		f.recentHpTime  = now
		f.hitFlashUntil = now + 0.35
		OOR.TriggerPDHitShake(side)
	end
end

function OOR.ResolveFinishingBlow(winnerSide)
	local w = OOR.Fighters[winnerSide]
	if not w or w.mobId <= 0 then return "不明" end
	local now = NowTime()
	if w.lastOffSpellName and w.lastOffSpellName ~= "" and (now - (w.lastOffSpellTime or -99)) <= 10.0 then
		return w.lastOffSpellName
	end
	OOR.SyncFighterEquipment(winnerSide, false)
	local rId, rName = w.equipIds[1] or 0, w.equipNames[1] or ""
	local lId, lName = w.equipIds[2] or 0, w.equipNames[2] or ""
	if rId > 0 and rName ~= "" and rName ~= "（解除）" then
		return rName
	end
	if lId > 0 and lName ~= "" and lName ~= "（解除）" then
		return lName
	end
	return "素手・武術 / 継続ダメージ"
end

function OOR.SendSayAnnounce(msgUtf8)
	if not OOR.Settings.SayAnnounce or not msgUtf8 or msgUtf8 == "" then
		return
	end
	if SendChat and ChatSettings and ChatSettings.Channels and SystemData and SystemData.ChatLogFilters then
		local sayCh = ChatSettings.Channels[SystemData.ChatLogFilters.SAY]
		if sayCh and sayCh.serverCmd then
			pcall(SendChat, sayCh.serverCmd, W(msgUtf8))
		end
	end
end

function OOR.StartMatch()
	local p1, p2 = OOR.Fighters[1], OOR.Fighters[2]
	if p1.mobId <= 0 and p2.mobId <= 0 then
		OOR.AutoRegisterArenaPair(true)
	end
	if p1.mobId <= 0 and p2.mobId <= 0 then
		OOR.Match.verdictTitle  = "未登録"
		OOR.Match.verdictDetail = "先に P1 / P2 を選択または[自動登録]してください"
		OOR.Match.verdictColor  = OOR.COLORS.TimerWarn
		OOR.RefreshHUD(true)
		return
	end

	OOR.StopAllFXAndRestorePD()

	for side = 1, 2 do
		local f = OOR.Fighters[side]
		f.isDead           = false
		f.swapHistory      = {}
		f.equipSwapAt      = { "", "", "", "" }
		f.slotGlowUntil    = { 0, 0, 0, 0 }
		f.lastOffSpellId   = 0
		f.lastOffSpellName = nil
		f.lastOffSpellTime = -99
		f.subBannerText    = "試合開始 - 監視中"
		f.subBannerColor   = { r = 165, g = 215, b = 255 }
		if f.mobId > 0 then
			OOR.PollFighterHealth(side)
			f.minHPPct = f.hpPct
			OOR.SyncFighterEquipment(side, false)
		else
			f.hpPct    = 100
			f.minHPPct = 100
		end
	end

	local tm = OOR.Settings.TimerMode
	OOR.Match.state         = OOR.STATE_RUNNING
	OOR.Match.startedAt     = NowTime()
	OOR.Match.startedClock  = GetClockHMS()
	OOR.Match.elapsedSec    = 0
	OOR.Match.durationSec   = (tm == OOR.TIMER_5M) and 300 or ((tm == OOR.TIMER_3M) and 180 or 0)
	OOR.Match.winnerSide    = 0
	OOR.Match.finishingBlow = ""
	OOR.Match.endReason     = ""
	OOR.Match.verdictTitle  = "● FIGHTING"
	OOR.Match.verdictDetail = string.format("%s vs %s", p1.name, p2.name)
	OOR.Match.verdictColor  = { r = 110, g = 245, b = 158 }

	local modeStr = (tm == OOR.TIMER_5M) and "5:00" or ((tm == OOR.TIMER_3M) and "3:00" or "UP")
	OOR.SendSayAnnounce(string.format("[OneOn] %s vs %s - FIGHT! (%s)", p1.name, p2.name, modeStr))

	OOR.SyncHotbarHighlights()
	OOR.RefreshHUD(true)
	OOR.RefreshEquipWindow(1)
	OOR.RefreshEquipWindow(2)
end

function OOR.FinishMatch(reason)
	if OOR.Match.state ~= OOR.STATE_RUNNING then return end
	reason = reason or "MANUAL"

	local p1, p2 = OOR.Fighters[1], OOR.Fighters[2]
	OOR.Match.state     = OOR.STATE_FINISHED
	OOR.Match.endReason = reason

	local winner = 0
	local title  = "DRAW"
	local detail = ""
	local vCol   = OOR.COLORS.VerdictGold
	local blow   = ""

	-- Priority 1: K.O.
	if p1.isDead and p2.isDead then
		winner = 0
		title  = "DOUBLE K.O. (DRAW)"
		detail = "両者同時戦闘不能"
		vCol   = OOR.COLORS.VerdictGold
	elseif p2.isDead then
		winner = 1
		blow   = OOR.ResolveFinishingBlow(1)
		title  = string.format("★ %s WIN! (K.O.)", p1.name)
		detail = string.format("決まり手: %s", blow)
		vCol   = OOR.COLORS.VerdictCyan
	elseif p1.isDead then
		winner = 2
		blow   = OOR.ResolveFinishingBlow(2)
		title  = string.format("★ %s WIN! (K.O.)", p2.name)
		detail = string.format("決まり手: %s", blow)
		vCol   = OOR.COLORS.VerdictRed
	-- Priority 2: High-Water-Mark (Higher minHPPct = shallower deepest damage taken)
	elseif p1.minHPPct ~= p2.minHPPct then
		if p1.minHPPct > p2.minHPPct then
			winner = 1
			title  = string.format("★ %s 判定勝利!", p1.name)
			vCol   = OOR.COLORS.VerdictCyan
		else
			winner = 2
			title  = string.format("★ %s 判定勝利!", p2.name)
			vCol   = OOR.COLORS.VerdictRed
		end
		detail = string.format("最低HP判定: %d%% vs %d%%", p1.minHPPct, p2.minHPPct)
	-- Priority 3: Final HP%
	elseif p1.hpPct ~= p2.hpPct then
		if p1.hpPct > p2.hpPct then
			winner = 1
			title  = string.format("★ %s 判定勝利!", p1.name)
			vCol   = OOR.COLORS.VerdictCyan
		else
			winner = 2
			title  = string.format("★ %s 判定勝利!", p2.name)
			vCol   = OOR.COLORS.VerdictRed
		end
		detail = string.format("最終HP判定: %d%% vs %d%%", p1.hpPct, p2.hpPct)
	-- Priority 4: Exact Draw
	else
		winner = 0
		title  = "DRAW (引き分け)"
		detail = string.format("最低HP %d%% / 最終HP %d%% 同率", p1.minHPPct, p1.hpPct)
		vCol   = OOR.COLORS.VerdictGold
	end

	OOR.Match.winnerSide    = winner
	OOR.Match.finishingBlow = blow
	OOR.Match.verdictTitle  = title
	OOR.Match.verdictDetail = detail
	OOR.Match.verdictColor  = vCol

	if winner == 1 then
		p1.subBannerText  = (blow ~= "") and ("★ WINNER! 決まり手: " .. blow) or ("★ WINNER! (" .. detail .. ")")
		p1.subBannerColor = OOR.COLORS.VerdictGold
		p2.subBannerText  = p2.isDead and "■ K.O. (戦闘不能)" or ("敗北 (" .. detail .. ")")
		p2.subBannerColor = OOR.COLORS.DeadText
	elseif winner == 2 then
		p2.subBannerText  = (blow ~= "") and ("★ WINNER! 決まり手: " .. blow) or ("★ WINNER! (" .. detail .. ")")
		p2.subBannerColor = OOR.COLORS.VerdictGold
		p1.subBannerText  = p1.isDead and "■ K.O. (戦闘不能)" or ("敗北 (" .. detail .. ")")
		p1.subBannerColor = OOR.COLORS.DeadText
	else
		p1.subBannerText  = "◆ " .. title
		p2.subBannerText  = "◆ " .. title
		p1.subBannerColor = OOR.COLORS.VerdictGold
		p2.subBannerColor = OOR.COLORS.VerdictGold
	end

	if OOR.Settings.WinLoseFX and winner > 0 then
		OOR.TriggerWinLoseFX(winner, (winner == 1) and 2 or 1, reason == "KO")
	end

	OOR.SendSayAnnounce(string.format("[OneOn] STOP! %s (%s)", title, detail))

	if OOR.Settings.AutoSaveLog then
		OOR.ExportMatchLog()
	end

	OOR.SyncHotbarHighlights()
	OOR.RefreshHUD(true)
end

function OOR.ToggleMatch()
	if OOR.Match.state == OOR.STATE_RUNNING then
		OOR.FinishMatch("MANUAL")
	else
		OOR.StartMatch()
	end
end

function OOR.ResetAll()
	OOR.StopAllFXAndRestorePD()
	OOR.HideSpellBubble(1)
	OOR.HideSpellBubble(2)
	OOR.PendingTargetSide = nil
	OOR.PendingPDOpens    = {}

	OOR.Fighters[1] = CreateEmptyFighter(1)
	OOR.Fighters[2] = CreateEmptyFighter(2)

	local tm = OOR.Settings.TimerMode
	OOR.Match.state         = OOR.STATE_STANDBY
	OOR.Match.startedAt     = 0
	OOR.Match.startedClock  = ""
	OOR.Match.elapsedSec    = 0
	OOR.Match.durationSec   = (tm == OOR.TIMER_5M) and 300 or ((tm == OOR.TIMER_3M) and 180 or 0)
	OOR.Match.verdictTitle  = "STANDBY"
	OOR.Match.verdictDetail = "P1・P2を選択して START"
	OOR.Match.verdictColor  = OOR.COLORS.TimerNormal
	OOR.Match.winnerSide    = 0
	OOR.Match.finishingBlow = ""
	OOR.Match.endReason     = ""

	OOR.SweepUnusedRegistrations()
	OOR.SyncHotbarHighlights()
	OOR.RefreshHUD(true)
	OOR.RefreshEquipWindow(1)
	OOR.RefreshEquipWindow(2)
end

----------------------------------------------------------------
-- 8. Manual Target Selection, Arena Auto-Register & Auto-Camera
----------------------------------------------------------------
function OOR.AssignFighter(side, mobId, staggerPDDelay)
	mobId = tonumber(mobId) or 0
	if mobId <= 0 then return false end

	-- If already assigned to the opposite side, swap or clear the opposite side cleanly
	local otherSide = (side == 1) and 2 or 1
	if OOR.Fighters[otherSide].mobId == mobId then
		OOR.Fighters[otherSide] = CreateEmptyFighter(otherSide)
	end

	OOR.StopFXForSide(side)
	OOR.HideSpellBubble(side)

	local f = CreateEmptyFighter(side)
	f.mobId = mobId
	OOR.Fighters[side] = f

	OOR.RegisterMobileDataSafe(mobId)
	f.name = OOR.ResolveMobileName(mobId)
	f.subBannerText  = "登録完了 - 監視待機中"
	f.subBannerColor = (side == 1) and OOR.COLORS.P1Name or OOR.COLORS.P2Name

	OOR.PollFighterHealth(side)
	f.minHPPct = f.hpPct
	OOR.SyncFighterEquipment(side, false)

	if OOR.Settings.AutoOpenPD then
		OOR.QueueSafePaperdollOpen(side, staggerPDDelay or 0.08)
	end
	if OOR.Settings.AutoOpenEquip then
		OOR.ShowEquipWindow(side)
	else
		OOR.RefreshEquipWindow(side)
	end

	OOR.SweepUnusedRegistrations()
	OOR.RefreshHUD(true)
	return true
end

function OOR.BeginManualSelect(side)
	OOR.PendingTargetSide = side
	local f = OOR.Fighters[side]
	if f then
		f.subBannerText  = string.format("▶ P%d に登録するキャラクターをクリック...", side)
		f.subBannerColor = OOR.COLORS.VerdictGold
	end
	OOR.RefreshHUD(true)
	if RequestTargetInfo then
		pcall(RequestTargetInfo)
	end
end

function OOR.OnTargetInfoReceived()
	local side = OOR.PendingTargetSide
	if not side then return end
	OOR.PendingTargetSide = nil

	local tid = WindowData and WindowData.Cursor and tonumber(WindowData.Cursor.targetId) or 0
	if tid > 0 and ((IsMobile and IsMobile(tid)) or tid == GetPlayerId()) then
		OOR.AssignFighter(side, tid, 0.08)
	else
		local f = OOR.Fighters[side]
		if f then
			f.subBannerText  = "選択キャンセル（有効なPCをクリックしてください）"
			f.subBannerColor = { r = 175, g = 185, b = 200 }
		end
		OOR.RefreshHUD(true)
	end
end

-- Collect valid arena PC candidates (excludes monsters, pets, summons, town NPCs, mannequins, yellow invul observers)
function OOR.CollectArenaPCCandidates()
	local rawIds = {}
	local seen   = {}
	local selfId = GetPlayerId()
	local mountedId = (EquipmentData and WindowData and WindowData.PlayerEquipmentSlot
		and WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_RIDING]
		and tonumber(WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_RIDING].objectId)) or 0

	local function pushId(id)
		id = tonumber(id) or 0
		if id > 0 and not seen[id] and id ~= mountedId then
			seen[id] = true
			table.insert(rawIds, id)
		end
	end

	if OOR.Settings.IncludeSelfAuto and selfId > 0 then
		pushId(selfId)
	end
	if MobilesOnScreen and MobilesOnScreen.CollectCandidateMobiles then
		local ok, list = pcall(MobilesOnScreen.CollectCandidateMobiles)
		if ok and type(list) == "table" then
			for i = 1, #list do pushId(list[i]) end
		end
	end
	if Artemis.DataStore and Artemis.DataStore.ActiveMobiles then
		for mobId, _ in pairs(Artemis.DataStore.ActiveMobiles) do
			pushId(mobId)
		end
	end
	if WindowData and WindowData.MobileName then
		for mobId, v in pairs(WindowData.MobileName) do
			if type(mobId) == "number" and type(v) == "table" then
				pushId(mobId)
			end
		end
	end

	local pcs = {}
	local TF = Artemis.TargetFilter
	for i = 1, #rawIds do
		local id = rawIds[i]
		if id == selfId and OOR.Settings.IncludeSelfAuto then
			table.insert(pcs, { id = id, dist = 0, score = (OOR.CombatActivity[id] or 0) })
		elseif id ~= selfId and (not IsMobile or IsMobile(id) == true) then
			local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(id)) or 0
			if dist >= 0 and dist <= 18 then
				local isPet = (MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(id))
					or (TF and TF.IsOwnPet and TF.IsOwnPet(id))
				if not isPet then
					local nameData = WindowData and WindowData.MobileName and WindowData.MobileName[id]
					local statData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[id]
					local noto = tonumber((nameData and nameData.Notoriety) or (statData and statData.Notoriety) or 1) or 1
					local cls = (TF and TF.GetMobileClassification) and TF.GetMobileClassification(id, noto, nameData) or nil
					local rawLow = string.lower((cls and cls.rawNameStr) or OOR.ResolveMobileName(id))
					local isMannequin = string.find(rawLow, "mannequin", 1, true)
						or string.find(rawLow, "steward", 1, true)
						or string.find(rawLow, "マネキン", 1, true)
					-- Noto 8 = Invulnerable (yellow roof spectators / vendors) -> exclude!
					local excluded = (noto == 8)
						or isMannequin
						or (statData and statData.IsDead == true)
						or (cls and (cls.isCreature or cls.isAnimal or cls.isSummon or cls.isControlled or cls.isTownNpc or cls.isQuestGiver or cls.isGuard or cls.isInvulProp))
					if not excluded then
						table.insert(pcs, {
							id    = id,
							dist  = dist,
							score = (OOR.CombatActivity[id] or 0),
						})
					end
				end
			end
		end
	end

	table.sort(pcs, function(a, b)
		if math.abs((a.score or 0) - (b.score or 0)) > 0.5 then
			return (a.score or 0) > (b.score or 0)
		end
		if a.dist ~= b.dist then
			return a.dist < b.dist
		end
		return a.id < b.id
	end)
	return pcs
end

function OOR.AutoRegisterArenaPair(silentIfEmpty)
	local pcs = OOR.CollectArenaPCCandidates()
	if #pcs == 0 then
		if not silentIfEmpty then
			OOR.Match.verdictTitle  = "候補なし"
			OOR.Match.verdictDetail = "18マス以内に有効なPCが見つかりません"
			OOR.Match.verdictColor  = OOR.COLORS.TimerWarn
			OOR.RefreshHUD(true)
		end
		return false
	elseif #pcs == 1 then
		OOR.AssignFighter(1, pcs[1].id, 0.08)
		OOR.Match.verdictTitle  = "1名のみ検出"
		OOR.Match.verdictDetail = "P1に登録しました（P2を手動選択してください）"
		OOR.Match.verdictColor  = OOR.COLORS.VerdictGold
		OOR.RefreshHUD(true)
		return true
	end

	-- Build unique candidate pairs (up to top 6 PCs = max 15 pairs) and cycle through them!
	local maxN  = math.min(#pcs, 6)
	local pairsList = {}
	for i = 1, maxN - 1 do
		for j = i + 1, maxN do
			table.insert(pairsList, { p1 = pcs[i].id, p2 = pcs[j].id })
		end
	end
	OOR.CandidatePairIdx = (OOR.CandidatePairIdx % #pairsList) + 1
	local chosen = pairsList[OOR.CandidatePairIdx]

	OOR.AssignFighter(1, chosen.p1, 0.08)
	OOR.AssignFighter(2, chosen.p2, 0.75) -- Staggered 0.75s so OpenPaperdoll context requests never collide!

	OOR.Match.verdictTitle  = string.format("自動登録 (%d/%d)", OOR.CandidatePairIdx, #pairsList)
	OOR.Match.verdictDetail = string.format("%s vs %s", OOR.Fighters[1].name, OOR.Fighters[2].name)
	OOR.Match.verdictColor  = OOR.COLORS.VerdictCyan
	OOR.RefreshHUD(true)
	return true
end

function OOR.StepAutoCamera(dt)
	if not OOR.Settings.AutoCamera or OOR.Match.state == OOR.STATE_RUNNING then
		return
	end
	OOR.AutoCamScanAcc = (OOR.AutoCamScanAcc or 0) + dt
	if OOR.AutoCamScanAcc < 1.0 then return end
	OOR.AutoCamScanAcc = 0

	local now = NowTime()
	local pcs = OOR.CollectArenaPCCandidates()
	if #pcs < 2 then return end

	-- Switch camera automatically when top 2 PCs both have recent combat activity within last 6.0s
	local c1, c2 = pcs[1], pcs[2]
	if (now - (c1.score or -99)) <= 6.0 and (now - (c2.score or -99)) <= 6.0 then
		local cur1, cur2 = OOR.Fighters[1].mobId, OOR.Fighters[2].mobId
		local alreadyMatched = (cur1 == c1.id and cur2 == c2.id) or (cur1 == c2.id and cur2 == c1.id)
		if not alreadyMatched then
			OOR.AssignFighter(1, c1.id, 0.08)
			OOR.AssignFighter(2, c2.id, 0.75)
			OOR.Match.verdictTitle  = "◎ AUTO CAMERA"
			OOR.Match.verdictDetail = string.format("交戦検知: %s vs %s", OOR.Fighters[1].name, OOR.Fighters[2].name)
			OOR.Match.verdictColor  = OOR.COLORS.VerdictGold
			OOR.RefreshHUD(true)
		end
	end
end

----------------------------------------------------------------
-- 9. Modern PD (336x500) Position Memory, Spell Bubbles & FX (§5.5)
----------------------------------------------------------------
function OOR.ApplySavedPaperdollPos(side, pdWin)
	if not pdWin or not DoesWindowNameExist(pdWin) then return end
	local sx = (side == 1) and OOR.Settings.PDP1X or OOR.Settings.PDP2X
	local sy = (side == 1) and OOR.Settings.PDP1Y or OOR.Settings.PDP2Y
	if sx and sy and sx >= 0 and sy >= 0 and sx < 3000 and sy < 2000 then
		OOR._SuppressPDMove = true
		WindowClearAnchors(pdWin)
		WindowAddAnchor(pdWin, "topleft", "Root", "topleft", sx, sy)
		OOR._SuppressPDMove = false
	end
end

function OOR.OnPaperdollOpened(mobId, windowName)
	local side = OOR.GetSideForMobile(mobId)
	if not side then return end
	OOR.Fighters[side].userClosedPD = false
	OOR.ApplySavedPaperdollPos(side, windowName or ("PaperdollWindow" .. tostring(mobId)))
	OOR.SyncFighterEquipment(side, OOR.Match.state == OOR.STATE_RUNNING)
end

function OOR.OnPaperdollUpdated(mobId)
	local side = OOR.GetSideForMobile(mobId)
	if not side then return end
	OOR.SyncFighterEquipment(side, OOR.Match.state == OOR.STATE_RUNNING)
end

function OOR.OnPaperdollClosedByUser(mobId)
	local side = OOR.GetSideForMobile(mobId)
	if not side then return end
	-- Respect manual close [X] so AutoOpenPD never nags or forces reopen during this match!
	OOR.Fighters[side].userClosedPD = true
	OOR.HideSpellBubble(side)
end

function OOR.OnPaperdollMoved(windowName)
	if OOR._SuppressPDMove or not windowName or not DoesWindowNameExist(windowName) then
		return
	end
	local mobId = WindowGetId(windowName)
	local side  = OOR.GetSideForMobile(mobId)
	if not side then return end
	-- Ignore transient shake offsets
	if OOR.PDShakes[side] and OOR.PDShakes[side].active then
		return
	end
	local sx, sy = WindowGetScreenPosition(windowName)
	if sx and sy then
		local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local ux = math.floor((sx / scale) + 0.5)
		local uy = math.floor((sy / scale) + 0.5)
		if ux >= 0 and uy >= 0 and ux < 3000 and uy < 2000 then
			if side == 1 then
				OOR.Settings.PDP1X = ux
				OOR.Settings.PDP1Y = uy
			else
				OOR.Settings.PDP2X = ux
				OOR.Settings.PDP2Y = uy
			end
			OOR.SaveAllSettings()
		end
	end
end

-- Spell Attribute Classifier
local function ClassifySpellBubbleStyle(spellId, spellName)
	local sid = tonumber(spellId) or 0
	if HEAL_SPELLS[sid] then
		return "oneon_bubble_heal", { r = 135, g = 250, b = 180 }
	elseif FIRE_SPELLS[sid] then
		return "oneon_bubble_fire", { r = 255, g = 160, b = 140 }
	end
	local low = string.lower(tostring(spellName or ""))
	if string.find(low, "heal", 1, true) or string.find(low, "cure", 1, true) or string.find(low, "bless", 1, true) then
		return "oneon_bubble_heal", { r = 135, g = 250, b = 180 }
	elseif string.find(low, "fire", 1, true) or string.find(low, "flame", 1, true) or string.find(low, "explosion", 1, true) or string.find(low, "meteor", 1, true) then
		return "oneon_bubble_fire", { r = 255, g = 160, b = 140 }
	end
	return "oneon_bubble_elec", { r = 135, g = 215, b = 255 }
end

function OOR.EnsureBubbleAndFXPools()
	for side = 1, 2 do
		local bWin = OOR.BUBBLE_WIN_PREFIX .. tostring(side)
		if not DoesWindowNameExist(bWin) then
			CreateWindowFromTemplate(bWin, "OneOnRefereeSpellBubbleTemplate", "Root")
			WindowSetId(bWin, side)
			WindowSetShowing(bWin, false)
		end
		local fWin = OOR.FX_WIN_PREFIX .. tostring(side)
		if not DoesWindowNameExist(fWin) then
			CreateWindowFromTemplate(fWin, "OneOnRefereeFXOverlayTemplate", "Root")
			WindowSetId(fWin, side)
			WindowSetShowing(fWin, false)
		end
	end
end

function OOR.AnchorBubbleToPD(side)
	local bWin = OOR.BUBBLE_WIN_PREFIX .. tostring(side)
	local f    = OOR.Fighters[side]
	if not f or f.mobId <= 0 or not DoesWindowNameExist(bWin) then
		return false
	end
	local pdWin = "PaperdollWindow" .. tostring(f.mobId)
	if not DoesWindowNameExist(pdWin) or not WindowGetShowing(pdWin) then
		return false
	end
	local talismanSlot = pdWin .. "ItemSlotButton12"
	local offX = (side == 1) and (OOR.Settings.BubbleOffX1 or 0) or (OOR.Settings.BubbleOffX2 or 0)
	local offY = (side == 1) and (OOR.Settings.BubbleOffY1 or -100) or (OOR.Settings.BubbleOffY2 or -100)
	WindowClearAnchors(bWin)
	if DoesWindowNameExist(talismanSlot) then
		WindowAddAnchor(bWin, "top", talismanSlot, "top", offX, offY)
	else
		WindowAddAnchor(bWin, "top", pdWin, "top", offX, offY + 34)
	end
	return true
end

function OOR.ShowSpellBubble(side, powerWords, spellName, spellId, castDur)
	if not OOR.Settings.SpellBubbles then return end
	OOR.EnsureBubbleAndFXPools()
	local bWin = OOR.BUBBLE_WIN_PREFIX .. tostring(side)
	if not OOR.AnchorBubbleToPD(side) then
		return
	end
	local tex, subCol = ClassifySpellBubbleStyle(spellId, spellName)
	if DoesWindowNameExist(bWin .. "Bg") then
		DynamicImageSetTexture(bWin .. "Bg", tex, 0, 0)
	end
	if DoesWindowNameExist(bWin .. "Words") then
		LabelSetText(bWin .. "Words", W(powerWords or ""))
		LabelSetTextColor(bWin .. "Words", 255, 252, 240)
	end
	if DoesWindowNameExist(bWin .. "Spell") then
		LabelSetText(bWin .. "Spell", W("(" .. tostring(spellName or "") .. ")"))
		LabelSetTextColor(bWin .. "Spell", subCol.r, subCol.g, subCol.b)
	end

	local now = NowTime()
	local dur = math.max(0.85, math.min(5.0, (tonumber(castDur) or 1.5) + 0.55))
	local bState = OOR.Bubbles[side]
	bState.active    = true
	bState.mobId     = OOR.Fighters[side].mobId
	bState.fadeStart = now + dur - 0.30
	bState.expireAt  = now + dur

	WindowSetScale(bWin, 0.88 * (OOR.Settings.Scale or 1.0))
	WindowSetAlpha(bWin, 1.0)
	WindowSetShowing(bWin, true)
end

function OOR.HideSpellBubble(side)
	local bState = OOR.Bubbles[side]
	if bState then
		bState.active   = false
		bState.dragging = false
	end
	local bWin = OOR.BUBBLE_WIN_PREFIX .. tostring(side)
	if DoesWindowNameExist(bWin) then
		WindowSetShowing(bWin, false)
	end
end

-- Draggable Spell Bubble Offset Handlers (saves custom offset relative to Talisman Slot 12)
function OOR.OnBubbleLButtonDown()
	local bWin = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local side = bWin and WindowGetId(bWin) or 0
	if side ~= 1 and side ~= 2 then return end
	local bState = OOR.Bubbles[side]
	bState.dragging    = true
	bState.dragStartMX = (SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or 0
	bState.dragStartMY = (SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or 0
	bState.baseOffX    = (side == 1) and (OOR.Settings.BubbleOffX1 or 0) or (OOR.Settings.BubbleOffX2 or 0)
	bState.baseOffY    = (side == 1) and (OOR.Settings.BubbleOffY1 or -100) or (OOR.Settings.BubbleOffY2 or -100)
end

function OOR.OnBubbleLButtonUp()
	for side = 1, 2 do
		if OOR.Bubbles[side].dragging then
			OOR.Bubbles[side].dragging = false
			OOR.SaveAllSettings()
		end
	end
end

function OOR.OnBubbleRButtonUp()
	local bWin = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local side = bWin and WindowGetId(bWin) or 0
	if side ~= 1 and side ~= 2 then return end
	if ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString then
		ContextMenu.CleanUp()
		ContextMenu.CreateLuaContextMenuItemWithString(W("吹き出し位置をタリスマン上(初期位置)へ戻す"), 0, OOR.CTX_RESET_BUBBLE, side, false)
		ContextMenu.ActivateLuaContextMenu(function(code, paramSide)
			if code == OOR.CTX_RESET_BUBBLE then
				if paramSide == 1 then
					OOR.Settings.BubbleOffX1, OOR.Settings.BubbleOffY1 = 0, -100
				else
					OOR.Settings.BubbleOffX2, OOR.Settings.BubbleOffY2 = 0, -100
				end
				OOR.SaveAllSettings()
				OOR.AnchorBubbleToPD(paramSide)
			end
		end)
	end
end

-- OverheadText Hook (called before user chat/spell hiding so bubbles always work!)
function OOR.OnOverheadText(sourceId, trimmedText, spellEntry, castDur)
	sourceId = tonumber(sourceId) or 0
	if sourceId <= 0 or not spellEntry then return end

	local now = NowTime()
	local sid = tonumber(spellEntry.id) or 0
	if OFFENSIVE_SPELLS[sid] then
		OOR.CombatActivity[sourceId] = now
	end

	local side = OOR.GetSideForMobile(sourceId)
	if not side then return end

	local f = OOR.Fighters[side]
	local sName = tostring(spellEntry.name or trimmedText or "Spell")
	if OFFENSIVE_SPELLS[sid] then
		f.lastOffSpellId   = sid
		f.lastOffSpellName = sName
		f.lastOffSpellTime = now
	end
	f.subBannerText  = string.format("詠唱: %s (%s)", tostring(trimmedText or ""), sName)
	local _, subCol  = ClassifySpellBubbleStyle(sid, sName)
	f.subBannerColor = subCol

	OOR.ShowSpellBubble(side, trimmedText, sName, sid, castDur)
end

function OOR.OnFizzle(sourceId)
	local side = OOR.GetSideForMobile(sourceId)
	if not side then return end
	OOR.HideSpellBubble(side)
	local f = OOR.Fighters[side]
	f.subBannerText  = "✕ 詠唱妨害 (Fizzle!)"
	f.subBannerColor = OOR.COLORS.TimerWarn
end

function OOR.OnTargetCursor()
	-- If self player is registered as P1/P2 and target cursor appears, cast completed!
	local selfSide = OOR.GetSideForMobile(GetPlayerId())
	if selfSide and WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		OOR.HideSpellBubble(selfSide)
	end
end

-- Non-Destructive Heavy-Hit Paperdoll Micro-Shake (0px drift guarantee!)
function OOR.TriggerPDHitShake(side)
	if not OOR.Settings.WinLoseFX then return end
	local f = OOR.Fighters[side]
	if not f or f.mobId <= 0 then return end
	local pdWin = "PaperdollWindow" .. tostring(f.mobId)
	if not DoesWindowNameExist(pdWin) or not WindowGetShowing(pdWin) then
		return
	end

	local sh = OOR.PDShakes[side]
	if not sh.active then
		local sx, sy = WindowGetScreenPosition(pdWin)
		local scale  = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		if sx and sy then
			sh.baseX = math.floor((sx / scale) + 0.5)
			sh.baseY = math.floor((sy / scale) + 0.5)
		else
			sh.baseX = (side == 1) and OOR.Settings.PDP1X or OOR.Settings.PDP2X
			sh.baseY = (side == 1) and OOR.Settings.PDP1Y or OOR.Settings.PDP2Y
		end
	end
	sh.active   = (sh.baseX ~= nil and sh.baseX >= 0)
	sh.mobId    = f.mobId
	sh.elapsed  = 0
	sh.duration = 0.38

	if DoesWindowNameExist(pdWin .. "FrameBorder") then
		WindowSetTintColor(pdWin .. "FrameBorder", 255, 65, 65)
	end
end

local function RestorePDFromShake(side)
	local sh = OOR.PDShakes[side]
	if not sh or not sh.active then return end
	sh.active = false
	local pdWin = "PaperdollWindow" .. tostring(sh.mobId or 0)
	if DoesWindowNameExist(pdWin) then
		if sh.baseX and sh.baseY and sh.baseX >= 0 then
			OOR._SuppressPDMove = true
			WindowClearAnchors(pdWin)
			WindowAddAnchor(pdWin, "topleft", "Root", "topleft", sh.baseX, sh.baseY)
			OOR._SuppressPDMove = false
		end
		if PaperdollWindow and PaperdollWindow.UpdatePaperdoll then
			pcall(PaperdollWindow.UpdatePaperdoll, pdWin, sh.mobId)
		end
		if DoesWindowNameExist(pdWin .. "FrameBorder") then
			local theme = (Artemis.Config and Artemis.Config.Theme) or {}
			local bCol  = theme.WindowBorder or { r = 72, g = 84, b = 102 }
			WindowSetTintColor(pdWin .. "FrameBorder", tonumber(bCol.r) or 72, tonumber(bCol.g) or 84, tonumber(bCol.b) or 102)
		end
	end
end

-- Non-Destructive Modern PD (336x500) Ease-Out Vertical-Axis Flip + Win/Lose Stamp Overlay
local function ApplyModernPDFlipFrame(mobId, cosVal)
	local pdWin = "PaperdollWindow" .. tostring(mobId or 0)
	if not DoesWindowNameExist(pdWin) then return end
	local baseW   = 336
	local halfSpan = (baseW * 0.5) - 33 -- Center of left/right 54px columns relative to 336px PD center (168 - 33 = 135px)
	local curSpan  = halfSpan * cosVal  -- Smoothly sweeps +135 -> -135 -> +135!
	local leftX    = math.floor((baseW * 0.5) - curSpan - 27 + 0.5)
	local rightX   = math.floor(-((baseW * 0.5) - curSpan - 27) + 0.5)

	local slot6  = pdWin .. "ItemSlotButton6"
	local slot13 = pdWin .. "ItemSlotButton13"
	if DoesWindowNameExist(slot6) then
		WindowClearAnchors(slot6)
		WindowAddAnchor(slot6, "bottomleft", pdWin, "bottomleft", leftX, -70)
	end
	if DoesWindowNameExist(slot13) then
		WindowClearAnchors(slot13)
		WindowAddAnchor(slot13, "bottomright", pdWin, "bottomright", rightX, -70)
	end
	local tex = pdWin .. "Texture"
	if DoesWindowNameExist(tex) then
		WindowSetAlpha(tex, 0.35 + 0.65 * math.abs(cosVal))
	end
end

local function RestoreModernPDLayout(mobId)
	if not mobId or mobId <= 0 then return end
	local pdWin = "PaperdollWindow" .. tostring(mobId)
	if not DoesWindowNameExist(pdWin) then return end
	local slot6  = pdWin .. "ItemSlotButton6"
	local slot13 = pdWin .. "ItemSlotButton13"
	if DoesWindowNameExist(slot6) then
		WindowClearAnchors(slot6)
		WindowAddAnchor(slot6, "bottomleft", pdWin, "bottomleft", 6, -70)
	end
	if DoesWindowNameExist(slot13) then
		WindowClearAnchors(slot13)
		WindowAddAnchor(slot13, "bottomright", pdWin, "bottomright", -6, -70)
	end
	local tex = pdWin .. "Texture"
	if DoesWindowNameExist(tex) then
		WindowSetAlpha(tex, 1.0)
	end
	if PaperdollWindow and PaperdollWindow.UpdatePaperdoll then
		pcall(PaperdollWindow.UpdatePaperdoll, pdWin, mobId)
	end
end

function OOR.TriggerWinLoseFX(winnerSide, loserSide, isKO)
	OOR.EnsureBubbleAndFXPools()
	local wFighter = OOR.Fighters[winnerSide]
	local lFighter = OOR.Fighters[loserSide]

	-- 1. Winner Trophy + PD Ease-Out Spin
	if wFighter and wFighter.mobId > 0 then
		local fxWin = OOR.FX_WIN_PREFIX .. tostring(winnerSide)
		local fx    = OOR.FXStates[winnerSide]
		fx.active   = true
		fx.kind     = "WINNER"
		fx.mobId    = wFighter.mobId
		fx.elapsed  = 0
		fx.duration = 6.5
		fx.flipDone = false

		if DoesWindowNameExist(fxWin) then
			DynamicImageSetTexture(fxWin .. "Emblem", "oneon_fx_winner", 0, 0)
			WindowSetTintColor(fxWin .. "BannerBorder", 255, 205, 55)
			WindowSetTintColor(fxWin .. "BannerBg", 28, 20, 8)
			WindowSetAlpha(fxWin .. "BannerBg", 0.94)
			LabelSetText(fxWin .. "BannerText", W("★ WINNER! ★"))
			LabelSetTextColor(fxWin .. "BannerText", 255, 224, 78)
			WindowSetTintColor(fxWin .. "SubBg", 10, 14, 22)
			WindowSetAlpha(fxWin .. "SubBg", 0.90)
			local subStr = (OOR.Match.finishingBlow ~= "") and ("決まり手: " .. OOR.Match.finishingBlow) or OOR.Match.verdictDetail
			if Artemis.UI and Artemis.UI.FitTextToWidth then
				subStr = Artemis.UI.FitTextToWidth(subStr, "UO_Chat_UMEGOTHIC_11pt", 1.0, 230)
			end
			LabelSetText(fxWin .. "SubText", W(subStr))
		end
	end

	-- 2. Loser Falling-Bounce Tombstone (shown on KO or Clear Verdict)
	if lFighter and lFighter.mobId > 0 then
		local fxWin = OOR.FX_WIN_PREFIX .. tostring(loserSide)
		local fx    = OOR.FXStates[loserSide]
		fx.active   = true
		fx.kind     = "TOMB"
		fx.mobId    = lFighter.mobId
		fx.elapsed  = 0
		fx.duration = 6.5
		fx.flipDone = true

		if DoesWindowNameExist(fxWin) then
			DynamicImageSetTexture(fxWin .. "Emblem", "oneon_fx_tombstone", 0, 0)
			WindowSetTintColor(fxWin .. "BannerBorder", 168, 72, 82)
			WindowSetTintColor(fxWin .. "BannerBg", 22, 12, 16)
			WindowSetAlpha(fxWin .. "BannerBg", 0.94)
			LabelSetText(fxWin .. "BannerText", W(isKO and "R.I.P. - K.O." or "DEFEATED"))
			LabelSetTextColor(fxWin .. "BannerText", 245, 135, 142)
			WindowSetTintColor(fxWin .. "SubBg", 10, 14, 22)
			WindowSetAlpha(fxWin .. "SubBg", 0.90)
			LabelSetText(fxWin .. "SubText", W(string.format("最低到達HP: %d%%", lFighter.minHPPct or 0)))
		end
	end
end

function OOR.StopFXForSide(side)
	RestorePDFromShake(side)
	local fx = OOR.FXStates[side]
	if fx and fx.active then
		fx.active = false
		if not fx.flipDone and fx.mobId > 0 then
			fx.flipDone = true
			RestoreModernPDLayout(fx.mobId)
		end
	end
	local fxWin = OOR.FX_WIN_PREFIX .. tostring(side)
	if DoesWindowNameExist(fxWin) then
		WindowSetShowing(fxWin, false)
	end
end

function OOR.StopAllFXAndRestorePD()
	OOR.StopFXForSide(1)
	OOR.StopFXForSide(2)
end

function OOR.StepAnimationsAndBubbles(dt)
	local now = NowTime()

	-- 1. Spell Bubbles (drag + auto-fade)
	for side = 1, 2 do
		local b = OOR.Bubbles[side]
		if b.active then
			local bWin = OOR.BUBBLE_WIN_PREFIX .. tostring(side)
			if b.dragging and SystemData and SystemData.MousePosition then
				local mx = tonumber(SystemData.MousePosition.x) or b.dragStartMX
				local my = tonumber(SystemData.MousePosition.y) or b.dragStartMY
				local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
				local nx = math.floor(b.baseOffX + (mx - b.dragStartMX) / scale + 0.5)
				local ny = math.floor(b.baseOffY + (my - b.dragStartMY) / scale + 0.5)
				if side == 1 then
					OOR.Settings.BubbleOffX1, OOR.Settings.BubbleOffY1 = nx, ny
				else
					OOR.Settings.BubbleOffX2, OOR.Settings.BubbleOffY2 = nx, ny
				end
				OOR.AnchorBubbleToPD(side)
			end
			if now >= b.expireAt or not OOR.AnchorBubbleToPD(side) then
				OOR.HideSpellBubble(side)
			elseif now >= b.fadeStart and DoesWindowNameExist(bWin) then
				local rem = math.max(0.0, (b.expireAt - now) / 0.30)
				WindowSetAlpha(bWin, rem)
			end
		end
	end

	-- 2. Heavy-Hit PD Micro-Shake
	for side = 1, 2 do
		local sh = OOR.PDShakes[side]
		if sh.active then
			sh.elapsed = sh.elapsed + dt
			if sh.elapsed >= sh.duration then
				RestorePDFromShake(side)
			else
				local pdWin = "PaperdollWindow" .. tostring(sh.mobId or 0)
				if DoesWindowNameExist(pdWin) and sh.baseX and sh.baseY then
					local decay = 1.0 - (sh.elapsed / sh.duration)
					local ox = math.floor(math.sin(sh.elapsed * 58.0) * 7.0 * decay + 0.5)
					local oy = math.floor(math.cos(sh.elapsed * 43.0) * 4.0 * decay + 0.5)
					OOR._SuppressPDMove = true
					WindowClearAnchors(pdWin)
					WindowAddAnchor(pdWin, "topleft", "Root", "topleft", sh.baseX + ox, sh.baseY + oy)
					OOR._SuppressPDMove = false
				end
			end
		end
	end

	-- 3. KO / Verdict PD Spin & Winner/Tombstone Stamp Overlays
	for side = 1, 2 do
		local fx = OOR.FXStates[side]
		if fx.active then
			fx.elapsed = fx.elapsed + dt
			local fxWin = OOR.FX_WIN_PREFIX .. tostring(side)
			local pdWin = "PaperdollWindow" .. tostring(fx.mobId or 0)
			if fx.elapsed >= fx.duration then
				OOR.StopFXForSide(side)
			else
				-- Ease-out 2-turn vertical-axis flip over first 1.25s on Winner PD
				if fx.kind == "WINNER" and not fx.flipDone then
					if fx.elapsed < 1.25 and DoesWindowNameExist(pdWin) and WindowGetShowing(pdWin) then
						local p = fx.elapsed / 1.25
						local eased = 1.0 - math.pow(1.0 - p, 3)
						local cosVal = math.cos(eased * math.pi * 4.0)
						ApplyModernPDFlipFrame(fx.mobId, cosVal)
					else
						fx.flipDone = true
						RestoreModernPDLayout(fx.mobId)
					end
				end

				-- Position FX Stamp over target's PD if open, else over P1/P2 side of HUD!
				if DoesWindowNameExist(fxWin) then
					local anchorTarget = (DoesWindowNameExist(pdWin) and WindowGetShowing(pdWin)) and pdWin or OOR.WIN_NAME
					if DoesWindowNameExist(anchorTarget) and WindowGetShowing(anchorTarget) then
						local dropOffY = 0
						local sc = 0.86
						if fx.kind == "TOMB" and fx.elapsed < 0.55 then
							-- Gravity drop + crisp bounce!
							local t = fx.elapsed / 0.55
							if t < 0.62 then
								local n = t / 0.62
								dropOffY = math.floor(-150 * (1.0 - n * n) + 0.5)
							else
								local b = (t - 0.62) / 0.38
								dropOffY = math.floor(-26 * math.sin(b * math.pi) + 0.5)
							end
						elseif fx.kind == "WINNER" and fx.elapsed < 0.35 then
							local p = fx.elapsed / 0.35
							sc = 0.86 * (0.65 + 0.45 * math.sin(p * math.pi * 0.75))
						end

						local alpha = 1.0
						if fx.elapsed > (fx.duration - 0.80) then
							alpha = math.max(0.0, (fx.duration - fx.elapsed) / 0.80)
						end

						WindowClearAnchors(fxWin)
						if anchorTarget == pdWin then
							local pdSc = (PaperdollWindow and PaperdollWindow.GetWindowScale and PaperdollWindow.GetWindowScale()) or 1.0
							WindowSetScale(fxWin, sc * pdSc)
							WindowAddAnchor(fxWin, "center", pdWin, "center", 0, -10 + dropOffY)
						else
							local hudX = (side == 1) and -230 or 230
							WindowSetScale(fxWin, 0.72 * (OOR.Settings.Scale or 1.0))
							WindowAddAnchor(fxWin, "top", OOR.WIN_NAME, "bottom", hudX, -20 + dropOffY)
						end
						WindowSetAlpha(fxWin, alpha)
						WindowSetShowing(fxWin, true)
					else
						WindowSetShowing(fxWin, false)
					end
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 10. Instant-Destroy Match Result Log Exporter (§1 / §4)
----------------------------------------------------------------
function OOR.ExportMatchLog()
	if not TextLogCreate or not TextLogAddEntry or not TextLogDestroy then
		return false
	end

	local p1, p2   = OOR.Fighters[1], OOR.Fighters[2]
	local endClock = GetClockHMS()
	local stamp    = GetDateStampForFile()
	local elapMin  = math.floor((OOR.Match.elapsedSec or 0) / 60)
	local elapSec  = math.floor((OOR.Match.elapsedSec or 0) % 60)

	local lines = {
		"============================================================",
		"  UO_Artemis OneOnレフリー 戦績ログ (OneOn Match Report)",
		"============================================================",
		string.format("開始時刻 : %s  /  終了時刻 : %s  (試合時間 %02d:%02d)",
			tostring(OOR.Match.startedClock ~= "" and OOR.Match.startedClock or endClock), endClock, elapMin, elapSec),
		string.format("タイマー : %s  /  終了要因 : %s", tostring(OOR.Settings.TimerMode), tostring(OOR.Match.endReason)),
		string.format("勝敗判定 : %s", tostring(OOR.Match.verdictTitle)),
		string.format("判定詳細 : %s", tostring(OOR.Match.verdictDetail)),
		"------------------------------------------------------------",
		string.format("[Player 1] %s (ID: %d)  |  最終HP: %d%%  |  最低到達HP: %d%% (最大減少 -%d%%)%s",
			p1.name, p1.mobId, p1.hpPct, p1.minHPPct, 100 - p1.minHPPct, p1.isDead and " [DEAD]" or ""),
		string.format("  装備: 右手=%s / 左手=%s / 腕輪=%s / 指輪=%s",
			p1.equipNames[1] ~= "" and p1.equipNames[1] or "なし",
			p1.equipNames[2] ~= "" and p1.equipNames[2] or "なし",
			p1.equipNames[3] ~= "" and p1.equipNames[3] or "なし",
			p1.equipNames[4] ~= "" and p1.equipNames[4] or "なし"),
		string.format("[Player 2] %s (ID: %d)  |  最終HP: %d%%  |  最低到達HP: %d%% (最大減少 -%d%%)%s",
			p2.name, p2.mobId, p2.hpPct, p2.minHPPct, 100 - p2.minHPPct, p2.isDead and " [DEAD]" or ""),
		string.format("  装備: 右手=%s / 左手=%s / 腕輪=%s / 指輪=%s",
			p2.equipNames[1] ~= "" and p2.equipNames[1] or "なし",
			p2.equipNames[2] ~= "" and p2.equipNames[2] or "なし",
			p2.equipNames[3] ~= "" and p2.equipNames[3] or "なし",
			p2.equipNames[4] ~= "" and p2.equipNames[4] or "なし"),
	}

	if #p1.swapHistory > 0 or #p2.swapHistory > 0 then
		table.insert(lines, "------------------------------------------------------------")
		table.insert(lines, "[試合中の装備持ち替え履歴]")
		for _, h in ipairs(p1.swapHistory) do
			table.insert(lines, "  P1 " .. h)
		end
		for _, h in ipairs(p2.swapHistory) do
			table.insert(lines, "  P2 " .. h)
		end
	end
	table.insert(lines, "============================================================")

	local function writeOneFile(relPath, logName)
		pcall(TextLogDestroy, logName)
		local ok = pcall(TextLogCreate, logName, 1)
		if not ok then return end
		if TextLogSetIncrementalSaving then
			pcall(TextLogSetIncrementalSaving, logName, true, relPath)
		end
		if TextLogSetEnabled then
			pcall(TextLogSetEnabled, logName, true)
		end
		for i = 1, #lines do
			pcall(TextLogAddEntry, logName, 1, W(lines[i]))
		end
		-- Immediately destroy C++ TextLog buffer so 0 bytes stay resident in RAM!
		pcall(TextLogDestroy, logName)
	end

	writeOneFile(string.format("logs/[%s] OneOn_Match.txt", stamp), "OORMatchExport")
	writeOneFile("logs/OneOnReferee_Latest.txt", "OORLatestExport")
	return true
end

----------------------------------------------------------------
-- 11. Action 5751 (+ Aux 5752) Registration & Hotbar Context Menu
----------------------------------------------------------------
function OOR.RegisterActionData()
	if not ActionsWindow or not ActionsWindow.ActionData then return end
	local speechCmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 56

	-- Primary Catalog Action (1 item strictly in Group 15!)
	ActionsWindow.ActionData[OOR.ACTION_ID] = {
		type           = speechCmdType,
		inActionWindow = true,
		iconId         = OOR.ICON_ID,
		nameTid        = nil,
		detailTid      = nil,
		nameString     = W("OneOnレフリー"),
		detailString   = W("1対1（OneOn）対戦の審判・観戦HUDを開閉します。対向HP＆最低HPゲージ、3分/5分/経過タイマー、4部位装備・持ち替え監視、詠唱吹き出し、自動勝敗判定・戦績ログ保存に対応。（ホットバー右クリックで即START/STOP可）"),
		searchKeywords = "oneon pvp referee duel 1on1 1v1 レフリー 審判 対戦 試合 タイマー 観戦",
		callback       = OOR.COMMAND_W,
	}

	-- Auxiliary 1-Key START/STOP Action (inActionWindow = false so catalog remains 1 item!)
	ActionsWindow.ActionData[OOR.START_ACTION_ID] = {
		type           = speechCmdType,
		inActionWindow = false,
		iconId         = OOR.START_ICON_ID,
		nameTid        = nil,
		detailTid      = nil,
		nameString     = W("OneOn 試合START/STOP"),
		detailString   = W("OneOnレフリーの試合開始(START) / 終了(STOP)を1キーで即座に切り替えます。"),
		searchKeywords = "",
		callback       = OOR.START_COMMAND_W,
	}

	if ActionsWindow.Groups and ActionsWindow.Groups[15] and type(ActionsWindow.Groups[15].index) == "table" then
		local grp = ActionsWindow.Groups[15].index
		local found = false
		for i = 1, #grp do
			if grp[i] == OOR.ACTION_ID then
				found = true
				break
			end
		end
		if not found then
			-- Insert right after 5750 (TreasureHuntNavi) if present, else at top
			local inserted = false
			for i = 1, #grp do
				if grp[i] == 5750 then
					table.insert(grp, i + 1, OOR.ACTION_ID)
					inserted = true
					break
				end
			end
			if not inserted then
				table.insert(grp, 1, OOR.ACTION_ID)
			end
		end
	end
end

function OOR.SyncHotbarHighlights()
	if not HotbarSystem or not HotbarSystem.SpecialActions then return end
	local hudOpen  = DoesWindowNameExist(OOR.WIN_NAME) and WindowGetShowing(OOR.WIN_NAME)
	local running  = (OOR.Match.state == OOR.STATE_RUNNING)

	local mainSlots = HotbarSystem.SpecialActions[OOR.ACTION_ID]
	if type(mainSlots) == "table" then
		for elem, _ in pairs(mainSlots) do
			if DoesWindowNameExist(elem .. "Alert") then
				WindowSetShowing(elem .. "Alert", (hudOpen or running) == true)
			end
		end
	end

	local startSlots = HotbarSystem.SpecialActions[OOR.START_ACTION_ID]
	if type(startSlots) == "table" then
		for elem, _ in pairs(startSlots) do
			if DoesWindowNameExist(elem .. "Alert") then
				WindowSetShowing(elem .. "Alert", running == true)
			end
		end
	end
end

function OOR.DragActionToCursor(actId)
	OOR.RegisterActionData()
	local icon = (actId == OOR.START_ACTION_ID) and OOR.START_ICON_ID or OOR.ICON_ID
	if DragSlotSetActionMouseClickData and SystemData and SystemData.UserAction then
		pcall(DragSlotSetActionMouseClickData, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, actId, icon)
	end
end

function OOR.SpawnSingleSlotHotbar(actId)
	OOR.RegisterActionData()
	local icon = (actId == OOR.START_ACTION_ID) and OOR.START_ICON_ID or OOR.ICON_ID
	local cmdW = (actId == OOR.START_ACTION_ID) and OOR.START_COMMAND_W or OOR.COMMAND_W
	if HotbarSystem and HotbarSystem.SpawnNewHotbar then
		local newId = HotbarSystem.SpawnNewHotbar(nil, 1)
		if newId and newId > 0 then
			local barName = "Hotbar" .. tostring(newId)
			if Interface and Interface.SaveBoolean then
				Interface.SaveBoolean(barName .. "_IsBlockbar", false)
			end
			if Artemis.HotbarManager and Artemis.HotbarManager.ApplyHotbarLayout then
				Artemis.HotbarManager.ApplyHotbarLayout(newId, 1, false)
			end
			if HotbarCreateNewAction and SystemData and SystemData.UserAction then
				pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, actId, icon, newId, 1)
			end
			if UserActionSpeechSetText then
				pcall(UserActionSpeechSetText, newId, 1, 0, cmdW)
			end
			if Hotbar and Hotbar.SetHotbarItem then
				pcall(Hotbar.SetHotbarItem, newId, 1)
			end
			OOR.SyncHotbarHighlights()
			return
		end
	end
	OOR.DragActionToCursor(actId)
end

function OOR.ShowSlotTooltip(windowName, slotWindow, bindingText, actionId)
	if not ItemProperties or not ItemProperties.SetActiveItem then return false end
	local p1, p2 = OOR.Fighters[1], OOR.Fighters[2]
	local stateStr = (OOR.Match.state == OOR.STATE_RUNNING) and "● 試合進行中 (RUNNING)"
		or ((OOR.Match.state == OOR.STATE_FINISHED) and ("★ 決着 (" .. OOR.Match.verdictTitle .. ")") or "○ 待機中 (STANDBY)")
	local tmLabel = (OOR.Settings.TimerMode == OOR.TIMER_5M) and "5分 (05:00)"
		or ((OOR.Settings.TimerMode == OOR.TIMER_3M) and "3分 (03:00)" or "経過時間 (UP)")

	local titleStr = (actionId == OOR.START_ACTION_ID)
		and "◆ OneOn 試合 START / STOP (1キー切替)"
		or  "◆ OneOnレフリー (OneOn Arena Referee)"
	local clickHint = (actionId == OOR.START_ACTION_ID)
		and "[左クリック/キー]: 試合 START / STOP 即切替\n[右クリック]: 審判クイック操作メニュー"
		or  "[左クリック/キー]: OneOnレフリー HUD 開閉\n[右クリック]: 窓を開かずに START/STOP・自動登録・リセット"

	local body = string.format(
		"状態: %s  |  タイマー: %s\nP1: %s (HP %d%% / 最低 %d%%)\nP2: %s (HP %d%% / 最低 %d%%)\nオートカメラ: %s\n\n%s",
		stateStr, tmLabel,
		p1.name, p1.hpPct, p1.minHPPct,
		p2.name, p2.hpPct, p2.minHPPct,
		OOR.Settings.AutoCamera and "ON" or "OFF",
		clickHint
	)
	local bodyW = W(body)
	if bindingText and bindingText ~= L"" then
		bodyW = bodyW .. L"\n" .. bindingText
	end
	ItemProperties.SetActiveItem({
		windowName = windowName or slotWindow or "ActionsWindow",
		itemId     = actionId or OOR.ACTION_ID,
		detail     = ItemProperties.DETAIL_LONG,
		itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
		title      = W(titleStr),
		body       = bodyW,
	})
	return true
end

function OOR.AppendSlotContextMenu(param, actionId)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	param = param or 0
	local isRunning = (OOR.Match.state == OOR.STATE_RUNNING)
	local startLbl  = isRunning and "■ 試合終了 (STOP)" or "▶ 試合開始 (START)"
	local camLbl    = OOR.Settings.AutoCamera and "◎ 交戦検知オートカメラ: ON" or "○ 交戦検知オートカメラ: OFF"
	local tm        = OOR.Settings.TimerMode

	local timerSub = {
		{ str = W("経過時間 (UP)"),   flags = 0, returnCode = OOR.CTX_TIMER_UP, param = param, pressed = (tm == OOR.TIMER_UP) },
		{ str = W("3分タイマー (3:00)"), flags = 0, returnCode = OOR.CTX_TIMER_3M, param = param, pressed = (tm == OOR.TIMER_3M) },
		{ str = W("5分タイマー (5:00)"), flags = 0, returnCode = OOR.CTX_TIMER_5M, param = param, pressed = (tm == OOR.TIMER_5M) },
	}
	local curTmDisp = (tm == OOR.TIMER_5M) and "5分" or ((tm == OOR.TIMER_3M) and "3分" or "経過UP")

	ContextMenu.CreateLuaContextMenuItemWithString(W(startLbl), 0, OOR.CTX_START_STOP, param, isRunning)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ アリーナ自動登録（候補ペア順送り）"), 0, OOR.CTX_AUTO_REGISTER, param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W(camLbl), 0, OOR.CTX_TOGGLE_AUTOCAM, param, OOR.Settings.AutoCamera == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ タイマー切替 (現在: " .. curTmDisp .. ")"), 0, 0, param, false, timerSub)
	ContextMenu.CreateLuaContextMenuItemWithString(W("■ P1・P2・タイマーをすべてリセット"), 0, OOR.CTX_RESET_ALL, param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("⚙ OneOnレフリー設定を開く"), 0, OOR.CTX_OPEN_SETTINGS, param, false)
end

function OOR.HandleContextMenuReturnCode(returnCode, param)
	local code = tonumber(returnCode) or 0
	if code == OOR.CTX_START_STOP then
		OOR.ToggleMatch()
		return true
	elseif code == OOR.CTX_AUTO_REGISTER then
		OOR.AutoRegisterArenaPair(false)
		return true
	elseif code == OOR.CTX_TOGGLE_AUTOCAM then
		OOR.Settings.AutoCamera = not OOR.Settings.AutoCamera
		OOR.SaveAllSettings()
		OOR.RefreshSettingsUI()
		OOR.RefreshHUD(true)
		return true
	elseif code == OOR.CTX_TIMER_UP then
		OOR.SetTimerMode(OOR.TIMER_UP)
		return true
	elseif code == OOR.CTX_TIMER_3M then
		OOR.SetTimerMode(OOR.TIMER_3M)
		return true
	elseif code == OOR.CTX_TIMER_5M then
		OOR.SetTimerMode(OOR.TIMER_5M)
		return true
	elseif code == OOR.CTX_RESET_ALL then
		OOR.ResetAll()
		return true
	elseif code == OOR.CTX_OPEN_SETTINGS then
		OOR.OpenSettingsWindow()
		return true
	elseif code == OOR.CTX_TOGGLE_EQUIP1 then
		OOR.ToggleEquipWindow(1)
		return true
	elseif code == OOR.CTX_TOGGLE_EQUIP2 then
		OOR.ToggleEquipWindow(2)
		return true
	elseif code == OOR.CTX_TOGGLE_LOCK then
		OOR.SetLocked(not OOR.Settings.Locked)
		return true
	elseif code == OOR.CTX_SAVE_LOG_NOW then
		OOR.ExportMatchLog()
		return true
	elseif code == OOR.CTX_DRAG_START_ACT then
		OOR.DragActionToCursor(OOR.START_ACTION_ID)
		return true
	elseif code == OOR.CTX_DRAG_MAIN_ACT then
		OOR.DragActionToCursor(OOR.ACTION_ID)
		return true
	elseif code == OOR.CTX_SPAWN_START_HB then
		OOR.SpawnSingleSlotHotbar(OOR.START_ACTION_ID)
		return true
	elseif code == OOR.CTX_SPAWN_MAIN_HB then
		OOR.SpawnSingleSlotHotbar(OOR.ACTION_ID)
		return true
	elseif code > OOR.CTX_SCALE_BASE and code <= OOR.CTX_SCALE_BASE + 150 then
		local pct = code - OOR.CTX_SCALE_BASE
		OOR.Settings.Scale = math.max(0.70, math.min(1.30, pct / 100.0))
		OOR.SaveAllSettings()
		OOR.ApplyScale()
		OOR.RefreshSettingsUI()
		OOR.RefreshHUD(true)
		return true
	end
	return false
end

function OOR.OpenHUDContextMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	ContextMenu.CleanUp()
	OOR.AppendSlotContextMenu(0, OOR.ACTION_ID)

	ContextMenu.CreateLuaContextMenuItemWithString(W("P1 4部位装備監視窓を開閉"), 0, OOR.CTX_TOGGLE_EQUIP1, 0, OOR.IsEquipWindowVisible(1))
	ContextMenu.CreateLuaContextMenuItemWithString(W("P2 4部位装備監視窓を開閉"), 0, OOR.CTX_TOGGLE_EQUIP2, 0, OOR.IsEquipWindowVisible(2))
	ContextMenu.CreateLuaContextMenuItemWithString(W("現在の戦績ログを即時ファイル出力"), 0, OOR.CTX_SAVE_LOG_NOW, 0, false)

	local curPct = math.floor((OOR.Settings.Scale or 1.0) * 100 + 0.5)
	local scaleSub = {}
	for _, sc in ipairs(OOR.SCALE_CHOICES) do
		local p = math.floor(sc * 100 + 0.5)
		table.insert(scaleSub, {
			str        = W(tostring(p) .. "%"),
			flags      = 0,
			returnCode = OOR.CTX_SCALE_BASE + p,
			param      = 0,
			pressed    = (math.abs(curPct - p) <= 2),
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("HUD 表示倍率 (" .. tostring(curPct) .. "%)"), 0, 0, 0, false, scaleSub)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(OOR.Settings.Locked and "✓ HUD位置ロック中 (解除する)" or "○ HUD位置をロックする"),
		0, OOR.CTX_TOGGLE_LOCK, 0, OOR.Settings.Locked == true
	)
	ContextMenu.ActivateLuaContextMenu(OOR.HandleContextMenuReturnCode)
end

function OOR.OpenStarDragMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("▶ [試合START/STOP] をカーソルに掴む (ホットバーへ配置)"), 0, OOR.CTX_DRAG_START_ACT, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("▶ [試合START/STOP] の専用1枠ホットバーを生成"), 0, OOR.CTX_SPAWN_START_HB, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ [OneOnレフリー開閉] をカーソルに掴む"), 0, OOR.CTX_DRAG_MAIN_ACT, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ [OneOnレフリー開閉] の専用1枠ホットバーを生成"), 0, OOR.CTX_SPAWN_MAIN_HB, 0, false)
	ContextMenu.ActivateLuaContextMenu(OOR.HandleContextMenuReturnCode)
end

----------------------------------------------------------------
-- 12. 4-Slot Real-Time Equipment Inspector Windows (Fixed Pool!)
----------------------------------------------------------------
function OOR.IsEquipWindowVisible(side)
	local wName = (side == 1) and OOR.EQUIP_WIN_P1 or OOR.EQUIP_WIN_P2
	return DoesWindowNameExist(wName) and WindowGetShowing(wName) == true
end

function OOR.BuildEquipWindow(side)
	local UI = Artemis.UI
	if not UI then return end
	local wName = (side == 1) and OOR.EQUIP_WIN_P1 or OOR.EQUIP_WIN_P2
	if DoesWindowNameExist(wName) and OOR.EquipBuilt[side] then
		return
	end

	local defX   = (side == 1) and 60 or 1060
	local accCol = (side == 1) and OOR.COLORS.P1Border or OOR.COLORS.P2Border

	UI.CreateWindow(wName, {
		width   = OOR.EQUIP_W,
		height  = OOR.EQUIP_H,
		x       = defX,
		y       = 230,
		movable = true,
		savePos = true,
		layer   = "default",
		bg      = { r = 10, g = 13, b = 20, a = 0.94 },
		border  = accCol,
		accent  = accCol,
		visible = false,
	})

	UI.CreateLabel(wName, wName .. "Title", {
		text      = (side == 1) and "◆ P1 4部位リアルタイム装備監視" or "◆ P2 4部位リアルタイム装備監視",
		x         = 10,
		y         = 7,
		width     = 264,
		height    = 22,
		fontScale = 0.80,
		wordWrap  = false,
		color     = (side == 1) and OOR.COLORS.P1Name or OOR.COLORS.P2Name,
	})

	UI.CreateButton(wName, wName .. "BtnClose", {
		text      = "✕",
		x         = OOR.EQUIP_W - 30,
		y         = 6,
		width     = 22,
		height    = 22,
		fontScale = 0.75,
		style     = "danger",
		onClick   = function() OOR.HideEquipWindow(side) end,
	})

	local slotRefs = {}
	for uiIdx = 1, 4 do
		local def  = OOR.EQUIP_SLOTS[uiIdx]
		local cy   = 34 + (uiIdx - 1) * 96
		local card = UI.CreateCard(wName, wName .. "Slot" .. uiIdx, {
			x       = 8,
			y       = cy,
			width   = OOR.EQUIP_W - 16,
			height  = 90,
			bg      = OOR.COLORS.CardDarkBG,
			border  = OOR.COLORS.CardBorder,
			onHover = function(cName)
				local itemId = OOR.Fighters[side] and OOR.Fighters[side].equipIds[uiIdx] or 0
				if itemId > 0 and ItemProperties and ItemProperties.SetActiveItem then
					ItemProperties.SetActiveItem({
						windowName = cName,
						itemId     = itemId,
						itemType   = WindowData.ItemProperties.TYPE_ITEM,
						detail     = ItemProperties.DETAIL_LONG,
					})
				end
			end,
			onHoverEnd = function()
				if ItemProperties and ItemProperties.ClearMouseOverItem then
					ItemProperties.ClearMouseOverItem()
				end
			end,
		})

		-- 48x48 Recessed Icon Box + DynamicImage for TileArt
		local iconBox = UI.CreateCard(card, card .. "IconBox", {
			x      = 6,
			y      = 22,
			width  = 50,
			height = 50,
			bg     = { r = 6, g = 8, b = 14, a = 0.96 },
			border = { r = 42, g = 54, b = 74, a = 0.90 },
		})

		local iconImg = iconBox .. "Img"
		if not DoesWindowNameExist(iconImg) then
			CreateWindowFromTemplate(iconImg, "ArtemisItemSpriteTemplate", iconBox)
		end
		WindowSetDimensions(iconImg, 44, 44)
		UI.Anchor(iconImg, "center", iconBox, "center", 0, 0)
		WindowSetShowing(iconImg, false)

		UI.CreateLabel(card, card .. "SlotTag", {
			text      = "[" .. def.short .. "]",
			x         = 6,
			y         = 4,
			width     = 54,
			height    = 16,
			fontScale = 0.68,
			wordWrap  = false,
			color     = { r = 148, g = 168, b = 198 },
		})

		UI.CreateLabel(card, card .. "ItemName", {
			text      = "（未装備）",
			x         = 62,
			y         = 4,
			width     = 152,
			height    = 18,
			fontScale = 0.75,
			wordWrap  = false,
			color     = { r = 244, g = 248, b = 255 },
		})

		UI.CreateLabel(card, card .. "SwapTime", {
			text      = "",
			x         = 214,
			y         = 4,
			width     = 80,
			height    = 16,
			align     = "right",
			fontScale = 0.66,
			wordWrap  = false,
			color     = OOR.COLORS.VerdictGold,
		})

		-- Fixed 4-Line Property Label Pool (Zero dynamic CreateWindow growth!)
		local propLabels = {}
		for pIdx = 1, OOR.PROP_LINES_POOL do
			local pLbl = card .. "Prop" .. pIdx
			UI.CreateLabel(card, pLbl, {
				text      = "",
				x         = 62,
				y         = 22 + (pIdx - 1) * 16,
				width     = 232,
				height    = 16,
				fontScale = 0.68,
				wordWrap  = false,
				color     = { r = 178, g = 204, b = 232 },
			})
			propLabels[pIdx] = pLbl
		end

		slotRefs[uiIdx] = {
			card       = card,
			iconImg    = iconImg,
			itemName   = card .. "ItemName",
			swapTime   = card .. "SwapTime",
			propLabels = propLabels,
			glowActive = false,
		}
	end

	OOR.EquipSlotRefs[side] = slotRefs
	OOR.EquipBuilt[side]    = true
	UI.SetWindowScale(wName, OOR.Settings.Scale or 1.0, true)
end

function OOR.RefreshEquipWindow(side)
	local UI = Artemis.UI
	local wName = (side == 1) and OOR.EQUIP_WIN_P1 or OOR.EQUIP_WIN_P2
	if not UI or not OOR.EquipBuilt[side] or not DoesWindowNameExist(wName) or not WindowGetShowing(wName) then
		return
	end

	local f    = OOR.Fighters[side]
	local refs = OOR.EquipSlotRefs[side]
	local now  = NowTime()

	local hdr = string.format("◆ P%d 装備監視: %s", side, f.name or "未登録")
	if UI.FitTextToWidth then
		hdr = UI.FitTextToWidth(hdr, nil, 0.80, 260)
	end
	UI.SetText(wName .. "Title", hdr)

	for uiIdx = 1, 4 do
		local r      = refs[uiIdx]
		local itemId = f.equipIds[uiIdx] or 0
		if r and DoesWindowNameExist(r.card) then
			local isGlowing = (now < (f.slotGlowUntil[uiIdx] or 0))
			r.glowActive = isGlowing
			UI.ApplyStyle(r.card .. "BG", isGlowing and OOR.COLORS.SwapGoldBG or OOR.COLORS.CardDarkBG)
			UI.ApplyStyle(r.card .. "Border", isGlowing and OOR.COLORS.SwapGoldBdr or OOR.COLORS.CardBorder)

			RenderEquipSlotIcon(r.iconImg, itemId)

			local itemName, propLines = ExtractItemNameAndSummary(itemId)
			if itemId > 0 then
				f.equipNames[uiIdx] = itemName
			end
			local fitName = UI.FitTextToWidth and UI.FitTextToWidth(itemName, nil, 0.75, 148) or itemName
			UI.SetText(r.itemName, fitName, (itemId > 0) and { r = 244, g = 248, b = 255 } or { r = 128, g = 138, b = 156 })

			local swAt = f.equipSwapAt[uiIdx] or ""
			UI.SetText(r.swapTime, (swAt ~= "") and ("★" .. swAt) or "")

			for pIdx = 1, OOR.PROP_LINES_POOL do
				local pLbl = r.propLabels[pIdx]
				local pTxt = propLines[pIdx]
				if pTxt and pTxt ~= "" then
					local fitP = UI.FitTextToWidth and UI.FitTextToWidth(pTxt, nil, 0.68, 226) or pTxt
					UI.SetText(pLbl, fitP)
					WindowSetShowing(pLbl, true)
				else
					WindowSetShowing(pLbl, false)
				end
			end
		end
	end
end

function OOR.ShowEquipWindow(side)
	OOR.BuildEquipWindow(side)
	local wName = (side == 1) and OOR.EQUIP_WIN_P1 or OOR.EQUIP_WIN_P2
	if DoesWindowNameExist(wName) then
		WindowSetShowing(wName, true)
		if side == 1 then OOR.Settings.EquipP1Open = true else OOR.Settings.EquipP2Open = true end
		OOR.SaveAllSettings()
		OOR.SyncFighterEquipment(side, false)
		OOR.RefreshEquipWindow(side)
		OOR.RefreshHUD(true)
	end
end

function OOR.HideEquipWindow(side)
	local wName = (side == 1) and OOR.EQUIP_WIN_P1 or OOR.EQUIP_WIN_P2
	if DoesWindowNameExist(wName) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			pcall(Artemis.UI.SaveWindowPos, wName)
		end
		WindowSetShowing(wName, false)
	end
	if side == 1 then OOR.Settings.EquipP1Open = false else OOR.Settings.EquipP2Open = false end
	OOR.SaveAllSettings()
	OOR.RefreshHUD(true)
end

function OOR.ToggleEquipWindow(side)
	if OOR.IsEquipWindowVisible(side) then
		OOR.HideEquipWindow(side)
	else
		OOR.ShowEquipWindow(side)
	end
end

----------------------------------------------------------------
-- 13. Main Symmetric HUD (OneOnRefereeWindow, 800x168px)
----------------------------------------------------------------
function OOR.BuildWindow()
	local UI = Artemis.UI
	if not UI then return end
	if DoesWindowNameExist(OOR.WIN_NAME) and OOR.ControlsBuilt then
		return
	end

	UI.CreateWindow(OOR.WIN_NAME, {
		width        = OOR.HUD_W,
		height       = OOR.HUD_H,
		x            = 240,
		y            = 44,
		movable      = not OOR.Settings.Locked,
		savePos      = true,
		layer        = "default",
		bg           = { r = 8,  g = 11, b = 18, a = 0.94 },
		border       = { r = 74, g = 92, b = 122, a = 0.96 },
		accent       = { r = 245, g = 195, b = 58, a = 1.00 },
		visible      = false,
		onRClick     = function() OOR.OpenHUDContextMenu() end,
		onMouseWheel = function(_, _, _, delta)
			if not delta or delta == 0 then return end
			local step = (delta > 0) and 0.05 or -0.05
			OOR.Settings.Scale = math.max(0.70, math.min(1.30, (OOR.Settings.Scale or 1.0) + step))
			OOR.SaveAllSettings()
			OOR.ApplyScale()
			OOR.RefreshSettingsUI()
			OOR.RefreshHUD(true)
		end,
	})

	-- ============================================================
	-- LEFT WING: PLAYER 1 (x = 12..300, Cyan 0,210,255, Right-Anchored!)
	-- ============================================================
	UI.CreateButton(OOR.WIN_NAME, OOR.WIN_NAME .. "BtnP1Select", {
		text      = "P1 選択",
		x         = 12,
		y         = 10,
		width     = 68,
		height    = 24,
		fontScale = 0.74,
		bg        = { r = 12, g = 36, b = 52, a = 0.95 },
		border    = OOR.COLORS.P1Border,
		textColor = OOR.COLORS.P1Name,
		tooltip   = "クリックして Player 1 (左・シアン側) の対戦者を選択します。",
		onClick   = function() OOR.BeginManualSelect(1) end,
	})

	UI.CreateButton(OOR.WIN_NAME, OOR.WIN_NAME .. "BtnP1Equip", {
		text      = "装備",
		x         = 84,
		y         = 10,
		width     = 48,
		height    = 24,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "Player 1 の4部位リアルタイム装備・持ち替え監視ウィンドウを開閉します。",
		onClick   = function() OOR.ToggleEquipWindow(1) end,
	})

	UI.CreateLabel(OOR.WIN_NAME, OOR.WIN_NAME .. "LblP1Name", {
		text      = "未登録 (P1)",
		x         = 136,
		y         = 12,
		width     = 164,
		height    = 22,
		align     = "right",
		fontScale = 0.84,
		wordWrap  = false,
		color     = OOR.COLORS.P1Name,
	})

	-- P1 Ornate HP Gauge (Right-Anchored Fill: shrinks from left -> center!)
	local p1Track = UI.CreateDivider(OOR.WIN_NAME, OOR.WIN_NAME .. "P1HpTrack", {
		x      = 18,
		y      = 44,
		width  = OOR.BAR_TRACK_W,
		height = OOR.BAR_TRACK_H,
		layer  = "background",
		color  = { r = 6, g = 10, b = 16, a = 0.96 },
	})

	local p1Fill = OOR.WIN_NAME .. "P1HpFill"
	CreateWindowFromTemplate(p1Fill, "OneOnHudBarFillTemplate", p1Track)
	WindowSetDimensions(p1Fill, OOR.BAR_TRACK_W, OOR.BAR_TRACK_H)
	UI.Anchor(p1Fill, "right", p1Track, "right", 0, 0)
	WindowSetTintColor(p1Fill, OOR.COLORS.P1Fill.r, OOR.COLORS.P1Fill.g, OOR.COLORS.P1Fill.b)

	local p1Frame = OOR.WIN_NAME .. "P1HpFrame"
	CreateWindowFromTemplate(p1Frame, "OneOnHudBarFrameTemplate", OOR.WIN_NAME)
	WindowSetDimensions(p1Frame, OOR.BAR_FRAME_W, OOR.BAR_FRAME_H)
	UI.Anchor(p1Frame, "topleft", OOR.WIN_NAME, "topleft", 12, 38)

	UI.CreateLabel(OOR.WIN_NAME, OOR.WIN_NAME .. "LblP1HpPct", {
		text      = "100%",
		x         = 12,
		y         = 45,
		width     = OOR.BAR_FRAME_W,
		height    = 22,
		align     = "center",
		fontScale = 0.88,
		wordWrap  = false,
		color     = { r = 255, g = 255, b = 255 },
	})

	-- P1 High-Water-Mark (minHPPct) Sub-Gauge (Right-Anchored Gold Fill!)
	local p1SubTrack = UI.CreateDivider(OOR.WIN_NAME, OOR.WIN_NAME .. "P1MinTrack", {
		x      = 18,
		y      = 80,
		width  = OOR.SUB_TRACK_W,
		height = OOR.SUB_TRACK_H,
		layer  = "background",
		color  = { r = 14, g = 18, b = 26, a = 0.95 },
	})

	local p1MinFill = OOR.WIN_NAME .. "P1MinFill"
	CreateWindowFromTemplate(p1MinFill, "OneOnHudBarFillTemplate", p1SubTrack)
	WindowSetDimensions(p1MinFill, OOR.SUB_TRACK_W, OOR.SUB_TRACK_H)
	UI.Anchor(p1MinFill, "right", p1SubTrack, "right", 0, 0)
	WindowSetTintColor(p1MinFill, OOR.COLORS.MinBarGold.r, OOR.COLORS.MinBarGold.g, OOR.COLORS.MinBarGold.b)

	UI.CreateLabel(OOR.WIN_NAME, OOR.WIN_NAME .. "LblP1MinInfo", {
		text      = "最低HP: 100% (最大減少 -0%)",
		x         = 14,
		y         = 93,
		width     = 286,
		height    = 18,
		align     = "left",
		fontScale = 0.71,
		wordWrap  = false,
		color     = { r = 235, g = 204, b = 110 },
	})

	local p1SubCard = UI.CreateCard(OOR.WIN_NAME, OOR.WIN_NAME .. "P1SubCard", {
		x      = 12,
		y      = 116,
		width  = OOR.BAR_FRAME_W,
		height = 42,
		bg     = OOR.COLORS.CardDarkBG,
		border = { r = 34, g = 88, b = 122, a = 0.88 },
	})

	UI.CreateLabel(p1SubCard, OOR.WIN_NAME .. "LblP1Sub", {
		text      = "待機中",
		x         = 8,
		y         = 11,
		width     = OOR.BAR_FRAME_W - 16,
		height    = 20,
		align     = "left",
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 158, g = 172, b = 194 },
	})

	-- ============================================================
	-- CENTER REFEREE TOWER (x = 308..492, width = 184px)
	-- ============================================================
	local tower = UI.CreateCard(OOR.WIN_NAME, OOR.WIN_NAME .. "CenterTower", {
		x      = 308,
		y      = 8,
		width  = 184,
		height = 152,
		bg     = { r = 13, g = 17, b = 27, a = 0.96 },
		border = { r = 112, g = 96, b = 52, a = 0.95 },
	})

	UI.CreateLabel(tower, OOR.WIN_NAME .. "LblClock", {
		text      = "00:00:00",
		x         = 8,
		y         = 5,
		width     = 78,
		height    = 18,
		align     = "left",
		fontScale = 0.68,
		wordWrap  = false,
		color     = { r = 165, g = 180, b = 204 },
	})

	UI.CreateButton(tower, OOR.WIN_NAME .. "BtnTimerMode", {
		text      = "3分",
		x         = 92,
		y         = 3,
		width     = 58,
		height    = 20,
		fontScale = 0.68,
		style     = "default",
		tooltip   = "クリックでタイマーモード切替: 3分 (03:00) ➔ 5分 (05:00) ➔ 経過時間 (UP)",
		onClick   = function() OOR.CycleTimerMode() end,
	})

	if UI.CreateIconButton then
		UI.CreateIconButton(tower, OOR.WIN_NAME .. "LockBtn", {
			icon    = OOR.Settings.Locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
			x       = 154,
			y       = 3,
			width   = 22,
			height  = 20,
			iconW   = 14,
			iconH   = 14,
			tooltip = "HUDの位置ロック ON / OFF を切り替えます。",
			onClick = function() OOR.SetLocked(not OOR.Settings.Locked) end,
		})
	else
		UI.CreateButton(tower, OOR.WIN_NAME .. "LockBtn", {
			text      = "固定",
			x         = 148,
			y         = 3,
			width     = 30,
			height    = 20,
			fontScale = 0.64,
			onClick   = function() OOR.SetLocked(not OOR.Settings.Locked) end,
		})
	end

	-- Large Match Timer (UO_Chat_UMEGOTHIC_18pt)
	UI.CreateLabel(tower, OOR.WIN_NAME .. "LblTimer", {
		text      = "03:00",
		x         = 6,
		y         = 25,
		width     = 172,
		height    = 30,
		align     = "center",
		font      = "UO_Chat_UMEGOTHIC_18pt",
		fontScale = 1.12,
		wordWrap  = false,
		color     = OOR.COLORS.TimerNormal,
	})

	-- Verdict / Match State Banner
	UI.CreateLabel(tower, OOR.WIN_NAME .. "LblVerdict", {
		text      = "STANDBY",
		x         = 4,
		y         = 57,
		width     = 176,
		height    = 20,
		align     = "center",
		fontScale = 0.72,
		wordWrap  = false,
		color     = OOR.COLORS.VerdictGold,
	})

	-- Primary Start/Stop + Auxiliary [★] Hotbar Drag Handle (Catalog remains strictly 1 item!)
	UI.CreateButton(tower, OOR.WIN_NAME .. "BtnStartStop", {
		text      = "▶ START",
		x         = 6,
		y         = 82,
		width     = 138,
		height    = 30,
		fontScale = 0.84,
		style     = "primary",
		tooltip   = "試合の開始 (START) / 終了・判定 (STOP) を切り替えます。",
		onClick   = function() OOR.ToggleMatch() end,
	})

	UI.CreateButton(tower, OOR.WIN_NAME .. "BtnStarHotbar", {
		text      = "★",
		x         = 148,
		y         = 82,
		width     = 30,
		height    = 30,
		fontScale = 0.80,
		style     = "default",
		tooltip   = "左クリック: 1キー[試合START/STOP]をカーソルに掴んでホットバーへ登録 / 右クリック: 専用1枠バー生成メニュー",
		onClick   = function() OOR.DragActionToCursor(OOR.START_ACTION_ID) end,
		onRClick  = function() OOR.OpenStarDragMenu() end,
	})

	-- Secondary Control Row: [自動登録] [リセット] [⚙]
	UI.CreateButton(tower, OOR.WIN_NAME .. "BtnAutoReg", {
		text      = "自動登録",
		x         = 6,
		y         = 118,
		width     = 76,
		height    = 26,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "18マス以内のアリーナPCペアを自動抽出してP1・P2へ登録します（再クリックで次のペア候補へ順送り）。",
		onClick   = function() OOR.AutoRegisterArenaPair(false) end,
	})

	UI.CreateButton(tower, OOR.WIN_NAME .. "BtnReset", {
		text      = "リセット",
		x         = 86,
		y         = 118,
		width     = 62,
		height    = 26,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "P1・P2の登録とタイマー・演出をすべて初期状態へリセットします。",
		onClick   = function() OOR.ResetAll() end,
	})

	UI.CreateButton(tower, OOR.WIN_NAME .. "BtnSettings", {
		text      = "⚙",
		x         = 152,
		y         = 118,
		width     = 26,
		height    = 26,
		fontScale = 0.78,
		style     = "default",
		tooltip   = "OneOnレフリーの詳細設定ウィンドウを開きます。",
		onClick   = function() OOR.OpenSettingsWindow() end,
	})

	-- ============================================================
	-- RIGHT WING: PLAYER 2 (x = 500..788, Crimson 255,70,80, Left-Anchored!)
	-- ============================================================
	UI.CreateLabel(OOR.WIN_NAME, OOR.WIN_NAME .. "LblP2Name", {
		text      = "未登録 (P2)",
		x         = 500,
		y         = 12,
		width     = 138,
		height    = 22,
		align     = "left",
		fontScale = 0.84,
		wordWrap  = false,
		color     = OOR.COLORS.P2Name,
	})

	UI.CreateButton(OOR.WIN_NAME, OOR.WIN_NAME .. "BtnP2Equip", {
		text      = "装備",
		x         = 642,
		y         = 10,
		width     = 48,
		height    = 24,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "Player 2 の4部位リアルタイム装備・持ち替え監視ウィンドウを開閉します。",
		onClick   = function() OOR.ToggleEquipWindow(2) end,
	})

	UI.CreateButton(OOR.WIN_NAME, OOR.WIN_NAME .. "BtnP2Select", {
		text      = "P2 選択",
		x         = 694,
		y         = 10,
		width     = 68,
		height    = 24,
		fontScale = 0.74,
		bg        = { r = 52, g = 16, b = 22, a = 0.95 },
		border    = OOR.COLORS.P2Border,
		textColor = OOR.COLORS.P2Name,
		tooltip   = "クリックして Player 2 (右・クリムゾン側) の対戦者を選択します。",
		onClick   = function() OOR.BeginManualSelect(2) end,
	})

	UI.CreateButton(OOR.WIN_NAME, OOR.WIN_NAME .. "BtnCloseHUD", {
		text      = "✕",
		x         = 766,
		y         = 10,
		width     = 22,
		height    = 24,
		fontScale = 0.76,
		style     = "danger",
		tooltip   = "OneOnレフリー HUD を閉じます（試合中の場合はバックグラウンドで計測継続）。",
		onClick   = function() OOR.HideWindow() end,
	})

	-- P2 Ornate HP Gauge (Left-Anchored Fill: shrinks from right -> center!)
	local p2Track = UI.CreateDivider(OOR.WIN_NAME, OOR.WIN_NAME .. "P2HpTrack", {
		x      = 506,
		y      = 44,
		width  = OOR.BAR_TRACK_W,
		height = OOR.BAR_TRACK_H,
		layer  = "background",
		color  = { r = 16, g = 8, b = 12, a = 0.96 },
	})

	local p2Fill = OOR.WIN_NAME .. "P2HpFill"
	CreateWindowFromTemplate(p2Fill, "OneOnHudBarFillTemplate", p2Track)
	WindowSetDimensions(p2Fill, OOR.BAR_TRACK_W, OOR.BAR_TRACK_H)
	UI.Anchor(p2Fill, "left", p2Track, "left", 0, 0)
	WindowSetTintColor(p2Fill, OOR.COLORS.P2Fill.r, OOR.COLORS.P2Fill.g, OOR.COLORS.P2Fill.b)

	local p2Frame = OOR.WIN_NAME .. "P2HpFrame"
	CreateWindowFromTemplate(p2Frame, "OneOnHudBarFrameTemplate", OOR.WIN_NAME)
	WindowSetDimensions(p2Frame, OOR.BAR_FRAME_W, OOR.BAR_FRAME_H)
	UI.Anchor(p2Frame, "topleft", OOR.WIN_NAME, "topleft", 500, 38)

	UI.CreateLabel(OOR.WIN_NAME, OOR.WIN_NAME .. "LblP2HpPct", {
		text      = "100%",
		x         = 500,
		y         = 45,
		width     = OOR.BAR_FRAME_W,
		height    = 22,
		align     = "center",
		fontScale = 0.88,
		wordWrap  = false,
		color     = { r = 255, g = 255, b = 255 },
	})

	-- P2 High-Water-Mark (minHPPct) Sub-Gauge (Left-Anchored Gold Fill!)
	local p2SubTrack = UI.CreateDivider(OOR.WIN_NAME, OOR.WIN_NAME .. "P2MinTrack", {
		x      = 506,
		y      = 80,
		width  = OOR.SUB_TRACK_W,
		height = OOR.SUB_TRACK_H,
		layer  = "background",
		color  = { r = 18, g = 14, b = 22, a = 0.95 },
	})

	local p2MinFill = OOR.WIN_NAME .. "P2MinFill"
	CreateWindowFromTemplate(p2MinFill, "OneOnHudBarFillTemplate", p2SubTrack)
	WindowSetDimensions(p2MinFill, OOR.SUB_TRACK_W, OOR.SUB_TRACK_H)
	UI.Anchor(p2MinFill, "left", p2SubTrack, "left", 0, 0)
	WindowSetTintColor(p2MinFill, OOR.COLORS.MinBarGold.r, OOR.COLORS.MinBarGold.g, OOR.COLORS.MinBarGold.b)

	UI.CreateLabel(OOR.WIN_NAME, OOR.WIN_NAME .. "LblP2MinInfo", {
		text      = "最低HP: 100% (最大減少 -0%)",
		x         = 500,
		y         = 93,
		width     = 286,
		height    = 18,
		align     = "right",
		fontScale = 0.71,
		wordWrap  = false,
		color     = { r = 235, g = 204, b = 110 },
	})

	local p2SubCard = UI.CreateCard(OOR.WIN_NAME, OOR.WIN_NAME .. "P2SubCard", {
		x      = 500,
		y      = 116,
		width  = OOR.BAR_FRAME_W,
		height = 42,
		bg     = OOR.COLORS.CardDarkBG,
		border = { r = 126, g = 42, b = 54, a = 0.88 },
	})

	UI.CreateLabel(p2SubCard, OOR.WIN_NAME .. "LblP2Sub", {
		text      = "待機中",
		x         = 8,
		y         = 11,
		width     = OOR.BAR_FRAME_W - 16,
		height    = 20,
		align     = "right",
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 158, g = 172, b = 194 },
	})

	OOR.ControlsBuilt = true
	OOR.ApplyScale()
	OOR.RefreshHUD(true)
end

-- Strict Dirty-Check HUD Refresh (Zero redundant C++ SetText / SetDimensions calls!)
function OOR.RefreshHUD(force)
	local UI = Artemis.UI
	if not UI or not OOR.ControlsBuilt or not DoesWindowNameExist(OOR.WIN_NAME) or not WindowGetShowing(OOR.WIN_NAME) then
		return
	end

	local rc  = OOR.RenderCache
	local now = NowTime()
	if force then
		rc.clockStr      = ""
		rc.timerStr      = ""
		rc.modeBtnStr    = ""
		rc.verdictStr    = ""
		rc.startBtnStr   = ""
		rc.lockedState   = nil
		rc.p1.hpPct      = -1
		rc.p1.minPct     = -1
		rc.p1.name       = ""
		rc.p1.subTxt     = ""
		rc.p2.hpPct      = -1
		rc.p2.minPct     = -1
		rc.p2.name       = ""
		rc.p2.subTxt     = ""
	end

	-- 1. Clock & Timer (only updates when integer second changes!)
	local clk = GetClockHMS()
	if clk ~= rc.clockStr then
		rc.clockStr = clk
		UI.SetText(OOR.WIN_NAME .. "LblClock", clk)
	end

	local tm = OOR.Settings.TimerMode
	local modeTxt = (tm == OOR.TIMER_5M) and "5分" or ((tm == OOR.TIMER_3M) and "3分" or "UP")
	if modeTxt ~= rc.modeBtnStr then
		rc.modeBtnStr = modeTxt
		UI.SetButtonText(OOR.WIN_NAME .. "BtnTimerMode", modeTxt)
	end

	local dispSec = 0
	local isWarn  = false
	if tm == OOR.TIMER_UP then
		dispSec = math.floor(OOR.Match.elapsedSec or 0)
	else
		local rem = math.max(0, (OOR.Match.durationSec or 180) - (OOR.Match.elapsedSec or 0))
		dispSec = math.ceil(rem - 0.001)
		if OOR.Match.state == OOR.STATE_STANDBY then
			dispSec = OOR.Match.durationSec or 180
		end
		isWarn = (OOR.Match.state == OOR.STATE_RUNNING and dispSec <= 30)
	end
	local tStr = string.format("%02d:%02d", math.floor(dispSec / 60), dispSec % 60)
	if tStr ~= rc.timerStr or isWarn ~= rc.timerWarn then
		rc.timerStr  = tStr
		rc.timerWarn = isWarn
		UI.SetText(OOR.WIN_NAME .. "LblTimer", tStr, isWarn and OOR.COLORS.TimerWarn or OOR.COLORS.TimerNormal)
	end

	-- 2. Verdict & Center Controls
	local vStr = OOR.Match.verdictTitle or "STANDBY"
	if UI.FitTextToWidth then
		vStr = UI.FitTextToWidth(vStr, nil, 0.72, 170)
	end
	if vStr ~= rc.verdictStr or force then
		rc.verdictStr = vStr
		UI.SetText(OOR.WIN_NAME .. "LblVerdict", vStr, OOR.Match.verdictColor or OOR.COLORS.VerdictGold)
	end

	local isRun   = (OOR.Match.state == OOR.STATE_RUNNING)
	local sBtnTxt = isRun and "■ STOP" or "▶ START"
	local sStyle  = isRun and "danger" or "primary"
	if sBtnTxt ~= rc.startBtnStr or sStyle ~= rc.startBtnStyle then
		rc.startBtnStr   = sBtnTxt
		rc.startBtnStyle = sStyle
		UI.SetButtonText(OOR.WIN_NAME .. "BtnStartStop", sBtnTxt)
		UI.SetButtonStyle(OOR.WIN_NAME .. "BtnStartStop", sStyle)
	end

	if rc.lockedState ~= OOR.Settings.Locked then
		rc.lockedState = OOR.Settings.Locked
		if UI.UpdateIconButton and DoesWindowNameExist(OOR.WIN_NAME .. "LockBtn") then
			UI.UpdateIconButton(OOR.WIN_NAME .. "LockBtn", {
				icon = OOR.Settings.Locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
				bg   = OOR.Settings.Locked and { r = 58, g = 42, b = 14, a = 0.95 } or { r = 22, g = 28, b = 40, a = 0.92 },
			})
		end
	end

	UI.SetButtonStyle(OOR.WIN_NAME .. "BtnP1Equip", OOR.IsEquipWindowVisible(1) and "primary" or "default")
	UI.SetButtonStyle(OOR.WIN_NAME .. "BtnP2Equip", OOR.IsEquipWindowVisible(2) and "primary" or "default")

	-- 3. Symmetric P1 & P2 Gauges (Right-Anchored P1 vs Left-Anchored P2)
	local sc = OOR.Settings.Scale or 1.0
	for side = 1, 2 do
		local f     = OOR.Fighters[side]
		local pCache = (side == 1) and rc.p1 or rc.p2
		local pfx   = (side == 1) and "P1" or "P2"

		local dispName = f.name or ((side == 1) and "未登録 (P1)" or "未登録 (P2)")
		if f.mobId > 0 and not f.isVisible and not f.isDead then
			dispName = dispName .. " [隠密/離脱]"
		end
		local maxNameW = (side == 1) and 158 or 134
		if UI.FitTextToWidth then
			dispName = UI.FitTextToWidth(dispName, nil, 0.84, maxNameW)
		end
		if dispName ~= pCache.name then
			pCache.name = dispName
			UI.SetText(OOR.WIN_NAME .. "Lbl" .. pfx .. "Name", dispName,
				f.isDead and OOR.COLORS.DeadText or ((side == 1) and OOR.COLORS.P1Name or OOR.COLORS.P2Name))
		end

		local hpPct   = f.isDead and 0 or math.max(0, math.min(100, tonumber(f.hpPct) or 100))
		local minPct  = f.isDead and 0 or math.max(0, math.min(100, tonumber(f.minHPPct) or 100))
		local hitGlow = (now < (f.hitFlashUntil or 0))

		if hpPct ~= pCache.hpPct or f.isDead ~= pCache.isDead or hitGlow ~= pCache.hitFlash then
			pCache.hpPct    = hpPct
			pCache.isDead   = f.isDead
			pCache.hitFlash = hitGlow

			local fillWin = OOR.WIN_NAME .. pfx .. "HpFill"
			if DoesWindowNameExist(fillWin) then
				local fillW = math.floor((OOR.BAR_TRACK_W * hpPct) / 100.0 + 0.5)
				if fillW <= 0 then
					WindowSetShowing(fillWin, false)
				else
					WindowSetShowing(fillWin, true)
					WindowSetDimensions(fillWin, fillW, OOR.BAR_TRACK_H)
					WindowSetScale(fillWin, sc)
					local c = f.isDead and OOR.COLORS.DeadBar
						or (hitGlow and ((side == 1) and OOR.COLORS.P1FillHit or OOR.COLORS.P2FillHit)
						or ((side == 1) and OOR.COLORS.P1Fill or OOR.COLORS.P2Fill))
					WindowSetTintColor(fillWin, c.r, c.g, c.b)
				end
			end

			local hpTxt = f.isDead and "DEAD (0%)" or (tostring(hpPct) .. "%")
			UI.SetText(OOR.WIN_NAME .. "Lbl" .. pfx .. "HpPct", hpTxt,
				f.isDead and OOR.COLORS.DeadText or { r = 255, g = 255, b = 255 })
		end

		if minPct ~= pCache.minPct then
			pCache.minPct = minPct
			local mFill = OOR.WIN_NAME .. pfx .. "MinFill"
			if DoesWindowNameExist(mFill) then
				local mw = math.floor((OOR.SUB_TRACK_W * minPct) / 100.0 + 0.5)
				if mw <= 0 then
					WindowSetShowing(mFill, false)
				else
					WindowSetShowing(mFill, true)
					WindowSetDimensions(mFill, mw, OOR.SUB_TRACK_H)
					WindowSetScale(mFill, sc)
				end
			end
			local minInfo = string.format("最低HP: %d%% (最大減少 -%d%%)", minPct, 100 - minPct)
			UI.SetText(OOR.WIN_NAME .. "Lbl" .. pfx .. "MinInfo", minInfo)
		end

		local subTxt = f.subBannerText or "待機中"
		if UI.FitTextToWidth then
			subTxt = UI.FitTextToWidth(subTxt, nil, 0.72, OOR.BAR_FRAME_W - 20)
		end
		if subTxt ~= pCache.subTxt or force then
			pCache.subTxt = subTxt
			UI.SetText(OOR.WIN_NAME .. "Lbl" .. pfx .. "Sub", subTxt, f.subBannerColor or { r = 158, g = 172, b = 194 })
		end
	end
end

function OOR.ApplyScale()
	local UI = Artemis.UI
	local sc = math.max(0.70, math.min(1.30, tonumber(OOR.Settings.Scale) or 1.0))
	if UI and UI.SetWindowScale then
		if DoesWindowNameExist(OOR.WIN_NAME) then
			UI.SetWindowScale(OOR.WIN_NAME, sc, true)
			for _, customChild in ipairs({ "P1HpFill", "P1HpFrame", "P1MinFill", "P2HpFill", "P2HpFrame", "P2MinFill" }) do
				local cw = OOR.WIN_NAME .. customChild
				if DoesWindowNameExist(cw) then
					WindowSetScale(cw, sc)
				end
			end
		end
		if DoesWindowNameExist(OOR.EQUIP_WIN_P1) then
			UI.SetWindowScale(OOR.EQUIP_WIN_P1, sc, true)
			for uiIdx = 1, 4 do
				local r = OOR.EquipSlotRefs[1] and OOR.EquipSlotRefs[1][uiIdx]
				if r and r.iconImg and DoesWindowNameExist(r.iconImg) then
					WindowSetScale(r.iconImg, sc)
				end
			end
		end
		if DoesWindowNameExist(OOR.EQUIP_WIN_P2) then
			UI.SetWindowScale(OOR.EQUIP_WIN_P2, sc, true)
			for uiIdx = 1, 4 do
				local r = OOR.EquipSlotRefs[2] and OOR.EquipSlotRefs[2][uiIdx]
				if r and r.iconImg and DoesWindowNameExist(r.iconImg) then
					WindowSetScale(r.iconImg, sc)
				end
			end
		end
	end
end

function OOR.SetLocked(flag)
	OOR.Settings.Locked = (flag == true)
	if DoesWindowNameExist(OOR.WIN_NAME) then
		WindowSetMovable(OOR.WIN_NAME, not OOR.Settings.Locked)
	end
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[OOR.WIN_NAME] then
		Artemis.UI.Windows[OOR.WIN_NAME].movable = not OOR.Settings.Locked
	end
	OOR.SaveAllSettings()
	OOR.RefreshSettingsUI()
	OOR.RefreshHUD(true)
end

function OOR.SetTimerMode(mode)
	if mode ~= OOR.TIMER_UP and mode ~= OOR.TIMER_3M and mode ~= OOR.TIMER_5M then
		mode = OOR.TIMER_3M
	end
	OOR.Settings.TimerMode = mode
	OOR.Match.durationSec  = (mode == OOR.TIMER_5M) and 300 or ((mode == OOR.TIMER_3M) and 180 or 0)
	if OOR.Match.state ~= OOR.STATE_RUNNING then
		OOR.Match.elapsedSec = 0
	end
	OOR.SaveAllSettings()
	OOR.RefreshSettingsUI()
	OOR.RefreshHUD(true)
end

function OOR.CycleTimerMode()
	local cur = OOR.Settings.TimerMode
	if cur == OOR.TIMER_3M then
		OOR.SetTimerMode(OOR.TIMER_5M)
	elseif cur == OOR.TIMER_5M then
		OOR.SetTimerMode(OOR.TIMER_UP)
	else
		OOR.SetTimerMode(OOR.TIMER_3M)
	end
end

----------------------------------------------------------------
-- 14. Lazy Settings Sub-Window (OneOnRefereeSettingsWindow)
----------------------------------------------------------------
function OOR.BuildSettingsWindow()
	local UI = Artemis.UI
	if not UI then return end
	if DoesWindowNameExist(OOR.SET_WIN_NAME) and OOR.SetControlsBuilt then
		return
	end

	UI.CreateWindow(OOR.SET_WIN_NAME, {
		width   = OOR.SET_W,
		height  = OOR.SET_H,
		x       = 360,
		y       = 220,
		movable = true,
		savePos = true,
		layer   = "popup",
		bg      = { r = 10, g = 14, b = 22, a = 0.96 },
		border  = { r = 92, g = 114, b = 148, a = 0.96 },
		accent  = { r = 245, g = 195, b = 58, a = 1.00 },
		visible = false,
	})

	UI.CreateLabel(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "Title", {
		text      = "◆ OneOnレフリー 詳細設定",
		x         = 14,
		y         = 8,
		width     = 360,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = OOR.COLORS.VerdictGold,
	})

	UI.CreateButton(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "BtnCloseTop", {
		text      = "✕",
		x         = OOR.SET_W - 32,
		y         = 6,
		width     = 24,
		height    = 22,
		fontScale = 0.76,
		style     = "danger",
		onClick   = function() WindowSetShowing(OOR.SET_WIN_NAME, false) end,
	})

	-- Section 1: Timer Mode
	UI.CreateLabel(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "Sec1", {
		text      = "① 試合タイマーモード",
		x         = 14,
		y         = 38,
		width     = 460,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 165, g = 215, b = 255 },
	})

	local timerBtns = {
		{ mode = OOR.TIMER_UP, label = "経過時間 (UP)" },
		{ mode = OOR.TIMER_3M, label = "3分 (03:00)"   },
		{ mode = OOR.TIMER_5M, label = "5分 (05:00)"   },
	}
	for i, tb in ipairs(timerBtns) do
		local m = tb.mode
		UI.CreateButton(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "BtnTm_" .. m, {
			text      = tb.label,
			x         = 14 + (i - 1) * 158,
			y         = 62,
			width     = 150,
			height    = 26,
			fontScale = 0.74,
			onClick   = function() OOR.SetTimerMode(m) end,
		})
	end

	-- Section 2: Spectator & Referee Options (2x4 Grid)
	UI.CreateLabel(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "Sec2", {
		text      = "② 観戦・審判連動オプション",
		x         = 14,
		y         = 100,
		width     = 460,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 165, g = 215, b = 255 },
	})

	local toggles = {
		{ key = "AutoOpenPD",      label = "PD自動オープン＆位置記憶"    },
		{ key = "AutoOpenEquip",   label = "登録時に4部位装備窓も開く"   },
		{ key = "SpellBubbles",    label = "PD上の3属性詠唱吹き出し"     },
		{ key = "WinLoseFX",       label = "被弾振動・KO回転＆勝敗演出"  },
		{ key = "AutoCamera",      label = "交戦検知オートカメラ"        },
		{ key = "IncludeSelfAuto", label = "自動登録に自分自身も含める"  },
		{ key = "SayAnnounce",     label = "START/決着を /say 発言通知"  },
		{ key = "AutoSaveLog",     label = "決着時に戦績ログを自動保存"  },
	}

	for idx, tg in ipairs(toggles) do
		local col = (idx - 1) % 2
		local row = math.floor((idx - 1) / 2)
		local k   = tg.key
		UI.CreateButton(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "BtnOpt_" .. k, {
			text      = tg.label,
			x         = 14 + col * 240,
			y         = 124 + row * 32,
			width     = 230,
			height    = 26,
			fontScale = 0.72,
			onClick   = function()
				OOR.Settings[k] = not (OOR.Settings[k] == true)
				if k == "SpellBubbles" and not OOR.Settings.SpellBubbles then
					OOR.HideSpellBubble(1)
					OOR.HideSpellBubble(2)
				elseif k == "WinLoseFX" and not OOR.Settings.WinLoseFX then
					OOR.StopAllFXAndRestorePD()
				end
				OOR.SaveAllSettings()
				OOR.RefreshSettingsUI()
				OOR.RefreshHUD(true)
			end,
		})
	end

	-- Section 3: HUD Scale (70% .. 130%)
	UI.CreateLabel(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "Sec3", {
		text      = "③ HUD・装備監視窓の表示倍率 (70% 〜 130%)",
		x         = 14,
		y         = 264,
		width     = 460,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 165, g = 215, b = 255 },
	})

	for idx, sc in ipairs(OOR.SCALE_CHOICES) do
		local pct = math.floor(sc * 100 + 0.5)
		UI.CreateButton(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "BtnSc_" .. pct, {
			text      = tostring(pct) .. "%",
			x         = 14 + (idx - 1) * 68,
			y         = 288,
			width     = 62,
			height    = 26,
			fontScale = 0.73,
			onClick   = function()
				OOR.Settings.Scale = sc
				OOR.SaveAllSettings()
				OOR.ApplyScale()
				OOR.RefreshSettingsUI()
				OOR.RefreshHUD(true)
			end,
		})
	end

	UI.CreateButton(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "BtnSaveLogNow", {
		text      = "現在の戦績ログを保存",
		x         = 14,
		y         = 330,
		width     = 226,
		height    = 26,
		fontScale = 0.74,
		style     = "default",
		onClick   = function()
			if OOR.ExportMatchLog() then
				OOR.Match.verdictDetail = "logs/OneOnReferee_Latest.txt に出力しました"
				OOR.RefreshHUD(true)
			end
		end,
	})

	UI.CreateButton(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "BtnLockToggle", {
		text      = "HUD位置ロック",
		x         = 254,
		y         = 330,
		width     = 230,
		height    = 26,
		fontScale = 0.74,
		onClick   = function() OOR.SetLocked(not OOR.Settings.Locked) end,
	})

	UI.CreateButton(OOR.SET_WIN_NAME, OOR.SET_WIN_NAME .. "BtnDone", {
		text      = "設定を閉じる",
		x         = 175,
		y         = 368,
		width     = 150,
		height    = 26,
		fontScale = 0.78,
		style     = "primary",
		onClick   = function() WindowSetShowing(OOR.SET_WIN_NAME, false) end,
	})

	OOR.SetControlsBuilt = true
	OOR.RefreshSettingsUI()
end

function OOR.RefreshSettingsUI()
	local UI = Artemis.UI
	if not UI or not OOR.SetControlsBuilt or not DoesWindowNameExist(OOR.SET_WIN_NAME) then
		return
	end

	for _, m in ipairs({ OOR.TIMER_UP, OOR.TIMER_3M, OOR.TIMER_5M }) do
		UI.SetButtonStyle(OOR.SET_WIN_NAME .. "BtnTm_" .. m, (OOR.Settings.TimerMode == m) and "primary" or "default")
	end

	local labels = {
		AutoOpenPD      = "PD自動オープン＆位置記憶",
		AutoOpenEquip   = "登録時に4部位装備窓も開く",
		SpellBubbles    = "PD上の3属性詠唱吹き出し",
		WinLoseFX       = "被弾振動・KO回転＆勝敗演出",
		AutoCamera      = "交戦検知オートカメラ",
		IncludeSelfAuto = "自動登録に自分自身も含める",
		SayAnnounce     = "START/決着を /say 発言通知",
		AutoSaveLog     = "決着時に戦績ログを自動保存",
	}
	for k, txt in pairs(labels) do
		local on = (OOR.Settings[k] == true)
		local bName = OOR.SET_WIN_NAME .. "BtnOpt_" .. k
		UI.SetButtonText(bName, (on and "✓ " or "○ ") .. txt)
		UI.SetButtonStyle(bName, on and "primary" or "default")
	end

	local curPct = math.floor((OOR.Settings.Scale or 1.0) * 100 + 0.5)
	for _, sc in ipairs(OOR.SCALE_CHOICES) do
		local pct = math.floor(sc * 100 + 0.5)
		UI.SetButtonStyle(OOR.SET_WIN_NAME .. "BtnSc_" .. pct, (math.abs(curPct - pct) <= 2) and "primary" or "default")
	end

	UI.SetButtonText(OOR.SET_WIN_NAME .. "BtnLockToggle", OOR.Settings.Locked and "✓ HUD位置ロック: ON" or "○ HUD位置ロック: OFF")
	UI.SetButtonStyle(OOR.SET_WIN_NAME .. "BtnLockToggle", OOR.Settings.Locked and "primary" or "default")
end

function OOR.OpenSettingsWindow()
	OOR.BuildSettingsWindow()
	if DoesWindowNameExist(OOR.SET_WIN_NAME) then
		WindowSetShowing(OOR.SET_WIN_NAME, true)
		OOR.RefreshSettingsUI()
	end
end

----------------------------------------------------------------
-- 15. C++ Event Listeners, Zero-Idle Update Loop & Lifecycle
----------------------------------------------------------------
function OOR.OnMobileStatusEvent()
	local id = WindowData and tonumber(WindowData.UpdateInstanceId) or 0
	local side = OOR.GetSideForMobile(id)
	if side then
		OOR.PollFighterHealth(side)
		OOR.RefreshHUD(false)
	end
end

function OOR.OnPlayerStatusEvent()
	local side = OOR.GetSideForMobile(GetPlayerId())
	if side then
		OOR.PollFighterHealth(side)
		OOR.RefreshHUD(false)
	end
end

function OOR.OnPaperdollDataEvent()
	local id = WindowData and tonumber(WindowData.UpdateInstanceId) or 0
	local side = OOR.GetSideForMobile(id)
	if side then
		OOR.SyncFighterEquipment(side, OOR.Match.state == OOR.STATE_RUNNING)
		OOR.RefreshHUD(false)
	end
end

function OOR.OnPlayerEquipSlotEvent()
	local side = OOR.GetSideForMobile(GetPlayerId())
	if side then
		OOR.SyncFighterEquipment(side, OOR.Match.state == OOR.STATE_RUNNING)
		OOR.RefreshHUD(false)
	end
end

function OOR.OnItemPropsDataEvent()
	local itemId = WindowData and tonumber(WindowData.UpdateInstanceId) or 0
	if itemId <= 0 then return end
	for side = 1, 2 do
		local eq = OOR.Fighters[side].equipIds
		for i = 1, 4 do
			if eq[i] == itemId then
				if OOR.IsEquipWindowVisible(side) then
					OOR.RefreshEquipWindow(side)
				end
				break
			end
		end
	end
end

function OOR.ShowWindow()
	OOR.BuildWindow()
	if DoesWindowNameExist(OOR.WIN_NAME) then
		OOR.Settings.WindowOpen = true
		WindowSetShowing(OOR.WIN_NAME, true)
		OOR.SaveAllSettings()
		OOR.ApplyScale()
		OOR.RefreshHUD(true)
		OOR.SyncHotbarHighlights()
	end
end

function OOR.HideWindow()
	OOR.Settings.WindowOpen = false
	if DoesWindowNameExist(OOR.WIN_NAME) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			pcall(Artemis.UI.SaveWindowPos, OOR.WIN_NAME)
		end
		WindowSetShowing(OOR.WIN_NAME, false)
	end
	OOR.SaveAllSettings()
	OOR.SyncHotbarHighlights()
end

function OOR.ToggleWindow()
	if DoesWindowNameExist(OOR.WIN_NAME) and WindowGetShowing(OOR.WIN_NAME) then
		OOR.HideWindow()
	else
		OOR.ShowWindow()
	end
end

function OOR.Initialize()
	if OOR.Initialized then return end
	OOR.Initialized = true

	OOR.LoadAllSettings()
	OOR.RegisterActionData()

	if not DoesWindowNameExist(OOR.EVENT_WIN) then
		pcall(CreateWindow, OOR.EVENT_WIN, true)
	end
	if DoesWindowNameExist(OOR.EVENT_WIN) then
		if WindowData then
			if WindowData.MobileStatus and WindowData.MobileStatus.Event then
				WindowRegisterEventHandler(OOR.EVENT_WIN, WindowData.MobileStatus.Event, "OneOnReferee.OnMobileStatusEvent")
			end
			if WindowData.PlayerStatus and WindowData.PlayerStatus.Event then
				WindowRegisterEventHandler(OOR.EVENT_WIN, WindowData.PlayerStatus.Event, "OneOnReferee.OnPlayerStatusEvent")
			end
			if WindowData.Paperdoll and WindowData.Paperdoll.Event then
				WindowRegisterEventHandler(OOR.EVENT_WIN, WindowData.Paperdoll.Event, "OneOnReferee.OnPaperdollDataEvent")
			end
			if WindowData.PlayerEquipmentSlot and WindowData.PlayerEquipmentSlot.Event then
				WindowRegisterEventHandler(OOR.EVENT_WIN, WindowData.PlayerEquipmentSlot.Event, "OneOnReferee.OnPlayerEquipSlotEvent")
				-- Ensure self Bracelet (14) and Ring (8) slots are registered if self is ever monitored
				pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, 14)
				pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, 8)
			end
			if WindowData.ItemProperties and WindowData.ItemProperties.Event then
				WindowRegisterEventHandler(OOR.EVENT_WIN, WindowData.ItemProperties.Event, "OneOnReferee.OnItemPropsDataEvent")
			end
		end
		if SystemData and SystemData.Events then
			if SystemData.Events.TARGET_SEND_ID_CLIENT then
				WindowRegisterEventHandler(OOR.EVENT_WIN, SystemData.Events.TARGET_SEND_ID_CLIENT, "OneOnReferee.OnTargetInfoReceived")
			end
			if SystemData.Events.TARGET_CURSOR then
				WindowRegisterEventHandler(OOR.EVENT_WIN, SystemData.Events.TARGET_CURSOR, "OneOnReferee.OnTargetCursor")
			end
		end
	end

	if OOR.Settings.WindowOpen then
		OOR.ShowWindow()
	end
	if OOR.Settings.EquipP1Open then
		OOR.ShowEquipWindow(1)
	end
	if OOR.Settings.EquipP2Open then
		OOR.ShowEquipWindow(2)
	end
	OOR.SyncHotbarHighlights()
end

function OOR.OnCharacterSettingsReady()
	OOR.LoadAllSettings()
	if OOR.Settings.WindowOpen then
		OOR.ShowWindow()
	elseif DoesWindowNameExist(OOR.WIN_NAME) then
		WindowSetShowing(OOR.WIN_NAME, false)
	end
	if OOR.Settings.EquipP1Open then
		OOR.ShowEquipWindow(1)
	elseif DoesWindowNameExist(OOR.EQUIP_WIN_P1) then
		WindowSetShowing(OOR.EQUIP_WIN_P1, false)
	end
	if OOR.Settings.EquipP2Open then
		OOR.ShowEquipWindow(2)
	elseif DoesWindowNameExist(OOR.EQUIP_WIN_P2) then
		WindowSetShowing(OOR.EQUIP_WIN_P2, false)
	end
	OOR.SyncHotbarHighlights()
end

-- Zero-Idle Update Loop: Completely sleeps (0.00ms) when HUD/Equip hidden & idle!
function OOR.Update(dt)
	if not OOR.Initialized then return end
	dt = tonumber(dt) or 0.016

	local hudVis    = DoesWindowNameExist(OOR.WIN_NAME) and WindowGetShowing(OOR.WIN_NAME)
	local eqVis     = OOR.IsEquipWindowVisible(1) or OOR.IsEquipWindowVisible(2)
	local isRun     = (OOR.Match.state == OOR.STATE_RUNNING)
	local hasAnim   = OOR.Bubbles[1].active or OOR.Bubbles[2].active
		or OOR.PDShakes[1].active or OOR.PDShakes[2].active
		or OOR.FXStates[1].active or OOR.FXStates[2].active
		or (#OOR.PendingPDOpens > 0)

	if not hudVis and not eqVis and not isRun and not hasAnim and not OOR.Settings.AutoCamera then
		return -- 0.00ms pure sleep!
	end

	-- 1. Advance match timer & check countdown expiration
	if isRun then
		OOR.Match.elapsedSec = math.max(0, NowTime() - (OOR.Match.startedAt or NowTime()))
		if OOR.Settings.TimerMode ~= OOR.TIMER_UP and OOR.Match.elapsedSec >= (OOR.Match.durationSec or 180) then
			OOR.Match.elapsedSec = OOR.Match.durationSec or 180
			OOR.PollFighterHealth(1)
			OOR.PollFighterHealth(2)
			OOR.FinishMatch("TIMEUP")
		end
	end

	-- 2. Smooth animation & bubble ticks (60fps only while active)
	if hasAnim then
		OOR.StepPendingPDOpens()
		OOR.StepAnimationsAndBubbles(dt)
	end

	-- 3. Auto-Camera 1Hz background scan when enabled
	if OOR.Settings.AutoCamera and not isRun then
		OOR.StepAutoCamera(dt)
	end

	-- 4. Lightweight 10Hz health/KO safety check & dirty-cached HUD/Equip refresh
	OOR.FastTickAcc = (OOR.FastTickAcc or 0) + dt
	if OOR.FastTickAcc >= 0.10 then
		OOR.FastTickAcc = 0
		if OOR.Fighters[1].mobId > 0 then OOR.PollFighterHealth(1) end
		if OOR.Fighters[2].mobId > 0 then OOR.PollFighterHealth(2) end

		if hudVis then
			OOR.RefreshHUD(false)
		end

		-- Clear expired 2.0s swap glow borders cleanly
		local now = NowTime()
		for side = 1, 2 do
			if OOR.IsEquipWindowVisible(side) then
				local refs = OOR.EquipSlotRefs[side]
				local f    = OOR.Fighters[side]
				for uiIdx = 1, 4 do
					if refs[uiIdx] and refs[uiIdx].glowActive and now >= (f.slotGlowUntil[uiIdx] or 0) then
						OOR.RefreshEquipWindow(side)
						break
					end
				end
			end
		end
	end
end

function OOR.Shutdown()
	OOR.StopAllFXAndRestorePD()
	for _, w in ipairs({ OOR.WIN_NAME, OOR.EQUIP_WIN_P1, OOR.EQUIP_WIN_P2, OOR.SET_WIN_NAME }) do
		if DoesWindowNameExist(w) and Artemis.UI and Artemis.UI.SaveWindowPos then
			pcall(Artemis.UI.SaveWindowPos, w)
		end
	end
	OOR.SaveAllSettings()
end
