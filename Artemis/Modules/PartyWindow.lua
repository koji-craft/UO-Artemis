----------------------------------------------------------------
-- Artemis Party Management, Target Sync & Field Arrow Suite
-- File: Modules/PartyWindow.lua
--
-- Implements:
--   1. Dedicated Party Dock (PartyWindow) with 1-col / 5x2-col grid,
--      65%-150% unified scale, 16-color frame palette, /add, /loot,
--      invite filter quick toggle, collapse, and safe /quit confirm.
--   2. 10-Slot Pooled 2-Story PartyHealthBar (232x62 @ 100%):
--      - Upper (42px): Paperdoll CircleImage + Notoriety Glow + RGB
--        Quick-Cast buttons + Slot# + Watch-Leader Mark + Crown +
--        HP/Mana/Stamina bars + Pull-out / 1-Click Re-dock Gem.
--      - Lower (20px): Permanent Sticky Enemy Target Strip (never
--        collapses on idle/clear; shows "— (ターゲットなし)" fallback)
--        with 1-click Assist.
--   3. Silent Party Target Sync (@ART: over targeted /t<slot> tells
--      to verified Artemis peers, stripped before ChatWindow renders)
--      + Specific-Attack Auto-Call Triggers (Honor, Discordance,
--      Weapon Special Move hit, Debuff/Nuke Spells) + Optional /p Call.
--   4. Auto-Assist Receiver with Cursor Misfire Guard (queues assist
--      while WindowData.Cursor.target == true so heals never misfire).
--   5. Compact TacticalFocusHUD (Self Focus + Pin + Party Shared Focus
--      + [SYNC!] / [合わせる] + Hotkey Actions).
--   6. 3-Layer Field Screen Arrows:
--      - Layer 1: On-screen overhead lock-on (AttachWindowToWorldObject)
--      - Layer 2: 360-deg directional ring around player + distance
--      - Layer 3: Off-screen tracking pointer (TranslatePointer + wtype=2)
--   7. Non-focus-stealing PartyInviteToast & 4-Mode Invite Blocker.
----------------------------------------------------------------

Artemis = Artemis or {}

-- Explicit table reset per GEMINI.md Rule 6 (replaces CombatHUD's basic PartyHealthBar)
PartyHealthBar   = {}
PartyWindow      = {}
PartySync        = {}
TacticalFocusHUD = {}
PartyInviteToast = {}

Artemis.PartyHealthBar   = PartyHealthBar
Artemis.PartyWindow      = PartyWindow
Artemis.PartySync        = PartySync
Artemis.TacticalFocusHUD = TacticalFocusHUD
Artemis.PartyInviteToast = PartyInviteToast

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return towstring(tostring(str or ""))
end

local function S(wstr)
	if type(wstr) == "string" then return wstr end
	if not wstr then return "" end
	if Artemis and Artemis.S then
		local ok, res = pcall(Artemis.S, wstr)
		if ok and type(res) == "string" then
			return res
		end
	end
	if WStringToString then
		local ok, res = pcall(WStringToString, wstr)
		if ok and type(res) == "string" then
			return res
		end
	end
	return tostring(wstr)
end

local function Clamp(v, lo, hi)
	v = tonumber(v) or lo
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function TrimString(s)
	s = tostring(s or "")
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

----------------------------------------------------------------
-- 1. Constants, Palettes & Persistent Configuration
----------------------------------------------------------------
PartyWindow.MAX_MEMBERS      = 10
PartyWindow.DOCK_WIN         = "ArtemisPartyDockWindow"
PartyWindow.LISTENER_WIN     = "ArtemisPartyEventListener"
PartyWindow.BAR_PREFIX       = "PartyHealthBar_"
PartyWindow.BASE_BAR_W       = 232
PartyWindow.BASE_BAR_H_FULL  = 62
PartyWindow.BASE_BAR_H_UPPER = 42
PartyWindow.HP_BAR_MAX_W     = 166
PartyWindow.ENEMY_BAR_MAX_W  = 206

PartyWindow.HEADER_H         = 26
PartyWindow.PAD_X            = 5
PartyWindow.PAD_Y            = 5
PartyWindow.ROW_GAP          = 3
PartyWindow.COL_GAP          = 4
PartyWindow.SCALE_MIN        = 0.65
PartyWindow.SCALE_MAX        = 1.50

-- 16-Color Frame Palette matching PetWindow
PartyWindow.DOCK_FRAME_PALETTE = {
	[1]  = { name = "標準スレート",     r = 58,  g = 76,  b = 104 },
	[2]  = { name = "スチールグレー",   r = 128, g = 140, b = 158 },
	[3]  = { name = "ピュアホワイト",   r = 225, g = 232, b = 245 },
	[4]  = { name = "オニキスブラック", r = 24,  g = 28,  b = 36  },
	[5]  = { name = "クリムゾンレッド", r = 220, g = 55,  b = 60  },
	[6]  = { name = "コーラルオレンジ", r = 240, g = 125, b = 45  },
	[7]  = { name = "アンバーゴールド", r = 235, g = 185, b = 50  },
	[8]  = { name = "ライムグリーン",   r = 135, g = 215, b = 60  },
	[9]  = { name = "エメラルド",       r = 40,  g = 195, b = 120 },
	[10] = { name = "ミントティール",   r = 45,  g = 195, b = 185 },
	[11] = { name = "スカイシアン",     r = 65,  g = 185, b = 245 },
	[12] = { name = "コバルトブルー",   r = 55,  g = 115, b = 230 },
	[13] = { name = "ロイヤルインディゴ", r = 95,  g = 85,  b = 225 },
	[14] = { name = "アメジストパープル", r = 165, g = 85,  b = 235 },
	[15] = { name = "マゼンタピンク",   r = 230, g = 80,  b = 175 },
	[16] = { name = "ローズピンク",     r = 240, g = 120, b = 145 },
}

local NOTORIETY_COLORS = {
	[1] = { r = 95,  g = 175, b = 255 }, -- Innocent (Blue)
	[2] = { r = 80,  g = 235, b = 120 }, -- Friend / Party / Guild (Green)
	[3] = { r = 175, g = 182, b = 195 }, -- Neutral Animal / Grey
	[4] = { r = 185, g = 190, b = 200 }, -- Criminal (Grey)
	[5] = { r = 255, g = 152, b = 48  }, -- Enemy (Orange)
	[6] = { r = 255, g = 68,  b = 68  }, -- Murderer / Monster (Red)
	[7] = { r = 255, g = 220, b = 85  }, -- Invulnerable (Gold)
}

-- Offensive / Debuff Spells eligible for Specific-Attack Auto-Call Trigger
PartySync.TRIGGER_SPELLS = {
	[1]   = "Clumsy",
	[3]   = "Feeblemind",
	[8]   = "Weaken",
	[27]  = "Curse",
	[31]  = "Mana Drain",
	[38]  = "Paralyze",
	[42]  = "Energy Bolt",
	[43]  = "Explosion",
	[46]  = "Mass Curse",
	[51]  = "Flame Strike",
	[53]  = "Mana Vampire",
	[102] = "Blood Oath",
	[103] = "Corpse Skin",
	[105] = "Evil Omen",
	[108] = "Mind Rot",
	[109] = "Pain Spike",
	[113] = "Strangle",
	[681] = "Sleep",
	[689] = "Bombard",
	[690] = "Spell Plague",
	[705] = "Tribulation",
}

-- High-priority boss debuffs (subset when SpellTriggerScope == 1)
PartySync.DEBUFF_ONLY_SPELLS = {
	[27]  = true, -- Curse
	[38]  = true, -- Paralyze
	[46]  = true, -- Mass Curse
	[102] = true, -- Blood Oath
	[103] = true, -- Corpse Skin
	[105] = true, -- Evil Omen
	[108] = true, -- Mind Rot
	[113] = true, -- Strangle
	[690] = true, -- Spell Plague
	[705] = true, -- Tribulation
}

local DEFAULT_QUICK_SPELLS_MAGERY   = { red = 29, green = 11, blue = 17 } -- Greater Heal, Cure, Bless
local DEFAULT_QUICK_SPELLS_CHIVALRY = { red = 202, green = 201, blue = 209 } -- Close Wounds, Cleanse by Fire, Remove Curse

local QUICK_SPELL_MENU_CHOICES = {
	{ label = "グレーターヒール (Greater Heal)", spellId = 29  },
	{ label = "ミニヒール (Heal)",               spellId = 4   },
	{ label = "キュア (Cure)",                   spellId = 11  },
	{ label = "アーチキュア (Arch Cure)",        spellId = 25  },
	{ label = "ブレス (Bless)",                  spellId = 17  },
	{ label = "インビジビリティ (Invisibility)", spellId = 44  },
	{ label = "蘇生 (Resurrection)",             spellId = 59  },
	{ label = "傷口閉鎖 (Close Wounds)",         spellId = 202 },
	{ label = "浄化の炎 (Cleanse by Fire)",      spellId = 201 },
	{ label = "解呪 (Remove Curse)",             spellId = 209 },
	{ label = "ギフトオブライフ (Gift of Life)", spellId = 615 },
}

PartySync.Config = {
	-- Dock & Bar Display
	DockVisible        = true,
	ShowSoloDock       = true,   -- Show Party Dock header even when solo for quick /add & settings
	DockLocked         = false,
	DockCollapsed      = false,
	DockColumns        = 1,      -- 1 = Single vertical column, 2 = 2-column wrap (5x2)
	DockScale          = 1.00,   -- 0.65 .. 1.50
	DockBorderColorIdx = 1,
	DockX              = 22,
	DockY              = 196,
	LowerStripMode     = 0,      -- 0 = Always show on all members, 1 = Watch-Leaders & Detached bars only
	AuraEnabled        = true,

	-- TacticalFocusHUD
	ShowFocusHUD       = true,
	FocusHUDLocked     = false,
	FocusHUDScale      = 1.00,
	FocusHUDX          = 270,
	FocusHUDY          = 196,

	-- Party Sync & Outgoing Triggers
	SyncPeerMode       = 1,      -- 1 = Auto-detect Artemis peers via 1-time /t ping, 2 = Marked peers only, 0 = Off
	SendPassiveTarget  = true,   -- Send debounced @ART:TGT when Sticky Enemy Target changes
	PublicPartyCall    = false,  -- Also emit readable "/p [Target] <Enemy>" on explicit Call / Auto-Trigger
	TrigHonor          = true,   -- Auto-call on Honor virtue
	TrigDiscordance    = true,   -- Auto-call on Discordance skill
	TrigSpecialMove    = true,   -- Auto-call on Weapon Special Move hit
	TrigDebuffSpell    = true,   -- Auto-call on Debuff / Nuke spell cast
	SpellTriggerScope  = 1,      -- 1 = Debuff spells only, 2 = Debuffs + Nukes (EB/FS/Explo/Bombard)

	-- Auto-Assist Receiver
	AutoAssistMode     = 0,      -- 0 = OFF, 1 = Watch-Leaders only, 2 = Party Leader only, 3 = Any member
	AutoAssistOnCallOnly = false, -- true = Assist only on explicit Call/Trigger, false = Follow target updates too

	-- 3-Layer Field Screen Arrows
	FieldArrowEnabled  = true,
	OverheadArrowOn    = true,   -- Layer 1: AttachWindowToWorldObject overhead arrow
	RingArrowOn        = true,   -- Layer 2: 360-deg directional ring around player
	OffscreenArrowOn   = true,   -- Layer 3: TranslatePointer off-screen tracking arrow
	ShowSelfFocusArrow = true,   -- Also render cyan arrow on Self Pinned Focus
	ArrowScale         = 1.00,   -- 0.65 .. 1.50
	RingRadiusPx       = 88,     -- 65 .. 130px around screen center

	-- Invite Blocker (4 Modes)
	InviteMode         = 1,      -- 1 = Normal Toast, 2 = Auto-Decline in Combat, 3 = Block All (0ms), 4 = Friends/Party-Allowlist only
	BlockIgnoredChat   = true,   -- Mode 4/Filter: Auto-decline players in WindowData.IgnoreNameList & InviteBlockList
	InviteBlockList    = {},     -- { ["spammer name"] = "Spammer Name" }

	-- Per-Member State Tables (persisted)
	CallerMarks        = {},     -- { [mobileId] = true } Watch-Leader / Target-Caller marks
	ManualSyncPeers    = {},     -- { [mobileId] = true }
	DetachedBars       = {},     -- { [mobileId] = { x = 320, y = 220, scale = 1.0 } }
	QuickSpells        = { red = 0, green = 0, blue = 0 }, -- 0 = auto Magery/Chivalry default
}

----------------------------------------------------------------
-- 2. Runtime State & Object Pools (Zero Combat Allocation)
----------------------------------------------------------------
PartyHealthBar.hasWindow      = {}
PartyHealthBar.windowDisabled = {}
PartyHealthBar.WIDTH          = PartyWindow.BASE_BAR_W
PartyHealthBar.HEIGHT         = PartyWindow.BASE_BAR_H_FULL

PartyWindow.PoolAllocated     = false
PartyWindow.SlotMobileId      = {} -- [1..10] = mobileId or 0
PartyWindow.MobileSlotIdx     = {} -- [mobileId] = 1..10
PartyWindow.SlotCache         = {} -- [1..10] diff cache table
PartyWindow.RegisteredMobs    = {} -- [mobileId] = true (MobileStatus/HealthBarColor/MobileName)
PartyWindow.DragCandidate     = nil -- { slotIdx, mobileId, startX, startY }
PartyWindow.DockResizing      = nil -- { startX, startY, startScale }
PartyWindow.DetachedResizing  = nil -- { mobileId, winName, startX, startY, startScale }
PartyWindow.QuitConfirmUntil  = 0

PartySync.MemberTargets       = {} -- [mobileId] = { enemyId, name, hpPct, wx, wy, updatedAt, isCall, reason }
PartySync.SelfEnemyId         = 0  -- Sticky Enemy Target ID (never cleared by friendly heals)
PartySync.SelfPinnedId        = 0  -- Explicitly pinned [固定] Self Focus ID
PartySync.SharedFocus         = nil -- { enemyId, name, hpPct, wx, wy, callerId, callerName, updatedAt, reason }
PartySync.VerifiedPeers       = {} -- [mobileId] = true (confirmed UO_Artemis user)
PartySync.PingedPeers         = {} -- [mobileId] = timestamp (prevents duplicate @ART:PING)
PartySync.PendingHandshakeAt  = 0
PartySync.LastSentEnemyId     = 0
PartySync.LastSentHpBucket    = -1
PartySync.LastSentAt          = -999
PartySync.LastCallAt          = -999
PartySync.PendingAssistId     = 0
PartySync.PendingAssistExpire = 0
PartySync.PendingSkillTrig    = nil -- { reason = "Discordance", expireAt = ... }
PartySync.PendingSpellTrig    = nil -- { spellId = ..., reason = ..., expireAt = ... }
PartySync.PendingVirtueTrig   = nil -- { reason = "Honor", expireAt = ... }
PartySync.LastArmedSPM        = false
PartySync.LastArmedAt         = -999
PartySync.LastScannedChatIdx  = 0
PartySync.LastObservedTarget  = 0
PartySync.FastTickAccum       = 0

PartySync.ArrowState = {
	overhead1Attached = 0,
	overhead2Attached = 0,
	ring1Angle        = -999,
	ring2Angle        = -999,
	HUDCache          = {},
}

PartyInviteToast.WIN_NAME     = "ArtemisPartyInviteToast"
PartyInviteToast.ActiveName   = ""
PartyInviteToast.ExpireAt     = 0

----------------------------------------------------------------
-- 3. Persistence Load / Save & Settings Registration
--    Uses Artemis.DataStore (UIVariables.*) so all settings,
--    positions, caller marks, detached bars, quick spells, and
--    invite block lists persist across /reloadui & client restarts.
----------------------------------------------------------------
local SAVE_PREFIX = "ArtemisParty_"

local function EncodeIdSet(tbl)
	local parts = {}
	if type(tbl) == "table" then
		for k, on in pairs(tbl) do
			local mid = tonumber(k)
			if mid and mid > 0 and on == true then
				parts[#parts + 1] = tostring(math.floor(mid))
			end
		end
	end
	table.sort(parts)
	return table.concat(parts, ",")
end

local function DecodeIdSet(raw)
	local out = {}
	if type(raw) == "string" and raw ~= "" then
		for token in string.gmatch(raw, "%d+") do
			local mid = tonumber(token)
			if mid and mid > 0 then
				out[mid] = true
			end
		end
	end
	return out
end

local function EncodeDetachedBars(tbl)
	local entries = {}
	if type(tbl) == "table" then
		for k, info in pairs(tbl) do
			local mid = tonumber(k)
			if mid and mid > 0 and type(info) == "table" then
				local x  = math.floor((tonumber(info.x) or 320) + 0.5)
				local y  = math.floor((tonumber(info.y) or 220) + 0.5)
				local sc = math.floor(Clamp(tonumber(info.scale) or 1.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX) * 100 + 0.5)
				entries[#entries + 1] = string.format("%d:%d:%d:%d", math.floor(mid), x, y, sc)
			end
		end
	end
	table.sort(entries)
	return table.concat(entries, ";")
end

local function DecodeDetachedBars(raw)
	local out = {}
	if type(raw) == "string" and raw ~= "" then
		for item in string.gmatch(raw, "[^;]+") do
			local mStr, xStr, yStr, sStr = string.match(item, "^(%d+):(%-?%d+):(%-?%d+):(%d+)$")
			local mid = tonumber(mStr)
			if mid and mid > 0 then
				out[mid] = {
					x     = tonumber(xStr) or 320,
					y     = tonumber(yStr) or 220,
					scale = Clamp((tonumber(sStr) or 100) / 100.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX),
				}
			end
		end
	end
	return out
end

local function EncodeBlockList(tbl)
	local entries = {}
	if type(tbl) == "table" then
		for k, v in pairs(tbl) do
			local disp = TrimString(tostring(v or k or ""))
			disp = string.gsub(disp, "[|\r\n]", " ")
			if disp ~= "" then
				entries[#entries + 1] = disp
			end
		end
	end
	table.sort(entries)
	return table.concat(entries, "|")
end

local function DecodeBlockList(raw)
	local out = {}
	if type(raw) == "string" and raw ~= "" then
		for name in string.gmatch(raw, "[^|]+") do
			local clean = TrimString(name)
			if clean ~= "" then
				out[string.lower(clean)] = clean
			end
		end
	end
	return out
end

function PartyWindow.LoadSettings()
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.LoadNumber then return end

	local cfg = PartySync.Config
	for k, v in pairs(cfg) do
		local vt = type(v)
		local sKey = SAVE_PREFIX .. tostring(k)
		if vt == "boolean" then
			cfg[k] = DS.LoadBoolean(sKey, v)
		elseif vt == "number" then
			local loaded = DS.LoadNumber(sKey, v)
			if loaded ~= nil then
				cfg[k] = loaded
			end
		elseif vt == "string" then
			local loaded = DS.LoadString(sKey, v)
			if type(loaded) == "string" then
				cfg[k] = loaded
			end
		end
	end

	cfg.DockScale          = Clamp(tonumber(cfg.DockScale) or 1.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
	cfg.FocusHUDScale      = Clamp(tonumber(cfg.FocusHUDScale) or 1.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
	cfg.ArrowScale         = Clamp(tonumber(cfg.ArrowScale) or 1.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
	cfg.RingRadiusPx       = math.floor(Clamp(tonumber(cfg.RingRadiusPx) or 88, 65, 130) + 0.5)
	cfg.DockColumns        = (tonumber(cfg.DockColumns) == 2) and 2 or 1
	cfg.DockBorderColorIdx = math.floor(Clamp(tonumber(cfg.DockBorderColorIdx) or 1, 1, #PartyWindow.DOCK_FRAME_PALETTE) + 0.5)

	cfg.InviteBlockList = DecodeBlockList(DS.LoadString(SAVE_PREFIX .. "InviteBlockList", ""))
	cfg.CallerMarks     = DecodeIdSet(DS.LoadString(SAVE_PREFIX .. "CallerMarks", ""))
	cfg.ManualSyncPeers = DecodeIdSet(DS.LoadString(SAVE_PREFIX .. "ManualSyncPeers", ""))
	cfg.DetachedBars    = DecodeDetachedBars(DS.LoadString(SAVE_PREFIX .. "DetachedBars", ""))
	cfg.QuickSpells     = {
		red   = tonumber(DS.LoadNumber(SAVE_PREFIX .. "QuickSpell_Red",   0)) or 0,
		green = tonumber(DS.LoadNumber(SAVE_PREFIX .. "QuickSpell_Green", 0)) or 0,
		blue  = tonumber(DS.LoadNumber(SAVE_PREFIX .. "QuickSpell_Blue",  0)) or 0,
	}
end

function PartyWindow.SaveSettings()
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.SaveNumber then return end

	local cfg = PartySync.Config
	for k, v in pairs(cfg) do
		local vt = type(v)
		local sKey = SAVE_PREFIX .. tostring(k)
		if vt == "boolean" then
			DS.SaveBoolean(sKey, v == true)
		elseif vt == "number" then
			DS.SaveNumber(sKey, tonumber(v) or 0)
		elseif vt == "string" then
			DS.SaveString(sKey, tostring(v))
		end
	end

	DS.SaveString(SAVE_PREFIX .. "InviteBlockList", EncodeBlockList(cfg.InviteBlockList))
	DS.SaveString(SAVE_PREFIX .. "CallerMarks",     EncodeIdSet(cfg.CallerMarks))
	DS.SaveString(SAVE_PREFIX .. "ManualSyncPeers", EncodeIdSet(cfg.ManualSyncPeers))
	DS.SaveString(SAVE_PREFIX .. "DetachedBars",    EncodeDetachedBars(cfg.DetachedBars))
	DS.SaveNumber(SAVE_PREFIX .. "QuickSpell_Red",   tonumber(cfg.QuickSpells and cfg.QuickSpells.red)   or 0)
	DS.SaveNumber(SAVE_PREFIX .. "QuickSpell_Green", tonumber(cfg.QuickSpells and cfg.QuickSpells.green) or 0)
	DS.SaveNumber(SAVE_PREFIX .. "QuickSpell_Blue",  tonumber(cfg.QuickSpells and cfg.QuickSpells.blue)  or 0)
end

----------------------------------------------------------------
-- 4. Mobile Data Helpers & Safe Registration Lifecycle
----------------------------------------------------------------
local function GetPlayerId()
	return (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
end

local function GetPartyCount()
	return (WindowData and WindowData.PartyMember and tonumber(WindowData.PartyMember.NUM_PARTY_MEMBERS)) or 0
end

local function GetPartyLeaderId()
	return (WindowData and WindowData.PartyMember and tonumber(WindowData.PartyMember.partyLeaderId)) or 0
end

function PartyWindow.EnsureMobileRegistered(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or PartyWindow.RegisteredMobs[mobileId] then
		return
	end
	if WindowData then
		if WindowData.MobileStatus and WindowData.MobileStatus.Type and not WindowData.MobileStatus[mobileId] then
			pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)
		end
		if WindowData.HealthBarColor and WindowData.HealthBarColor.Type and not WindowData.HealthBarColor[mobileId] then
			pcall(RegisterWindowData, WindowData.HealthBarColor.Type, mobileId)
		end
		if WindowData.MobileName and WindowData.MobileName.Type and not WindowData.MobileName[mobileId] then
			pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
		end
	end
	PartyWindow.RegisteredMobs[mobileId] = true
end

local function IsMobileUsedElsewhere(mobileId)
	if mobileId == GetPlayerId() then return true end
	if MobileHealthBar and MobileHealthBar.HasWindow and MobileHealthBar.HasWindow(mobileId) then return true end
	if OverheadText and OverheadText.RegisteredStatusIds and OverheadText.RegisteredStatusIds[mobileId] then return true end
	if TargetWindow and TargetWindow.TargetId == mobileId then return true end
	if DoesWindowNameExist("PaperdollWindow" .. tostring(mobileId)) then return true end
	if Artemis and Artemis.PetWindow and Artemis.PetWindow.IsMyPet and Artemis.PetWindow.IsMyPet(mobileId) then return true end
	return false
end

function PartyWindow.GarbageCollectRegistrations()
	local keep = {}
	for i = 1, PartyWindow.MAX_MEMBERS do
		local mid = PartyWindow.SlotMobileId[i] or 0
		if mid > 0 then
			keep[mid] = true
			local tgt = PartySync.MemberTargets[mid]
			if tgt and tgt.enemyId and tgt.enemyId > 0 then
				keep[tgt.enemyId] = true
			end
		end
	end
	if PartySync.SelfEnemyId > 0 then keep[PartySync.SelfEnemyId] = true end
	if PartySync.SelfPinnedId > 0 then keep[PartySync.SelfPinnedId] = true end
	if PartySync.SharedFocus and PartySync.SharedFocus.enemyId and PartySync.SharedFocus.enemyId > 0 then
		keep[PartySync.SharedFocus.enemyId] = true
	end

	for mid, _ in pairs(PartyWindow.RegisteredMobs) do
		if not keep[mid] and not IsMobileUsedElsewhere(mid) then
			if WindowData then
				if WindowData.MobileStatus and WindowData.MobileStatus.Type then
					pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mid)
				end
				if WindowData.HealthBarColor and WindowData.HealthBarColor.Type then
					pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, mid)
				end
				if WindowData.MobileName and WindowData.MobileName.Type then
					pcall(UnregisterWindowData, WindowData.MobileName.Type, mid)
				end
			end
			PartyWindow.RegisteredMobs[mid] = nil
		elseif not keep[mid] then
			PartyWindow.RegisteredMobs[mid] = nil
		end
	end
end

function PartyWindow.GetMobileNameStr(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return "" end
	local rawStr = ""
	if WindowData then
		local mn = WindowData.MobileName and WindowData.MobileName[mobileId]
		if mn and mn.MobName and mn.MobName ~= L"" then
			rawStr = TrimString(S(mn.MobName))
		end
		if rawStr == "" then
			local ms = WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
			if ms and ms.MobileName and ms.MobileName ~= L"" then
				rawStr = TrimString(S(ms.MobileName))
			end
		end
	end
	if rawStr == "" then
		local pCount = GetPartyCount()
		for i = 1, pCount do
			local entry = WindowData and WindowData.PartyMember and WindowData.PartyMember[i]
			if entry and tonumber(entry.memberId) == mobileId and entry.name and entry.name ~= L"" then
				rawStr = TrimString(S(entry.name))
				break
			end
		end
	end
	if rawStr ~= "" and mobileId == GetPlayerId() and Artemis and Artemis.ResolvePlayerStreamerAlias then
		return tostring(Artemis.ResolvePlayerStreamerAlias(rawStr, mobileId))
	end
	return rawStr
end

function PartyWindow.GetMobileNotoriety(mobileId)
	if WindowData then
		local mn = WindowData.MobileName and WindowData.MobileName[mobileId]
		local n1 = mn and tonumber(mn.Notoriety)
		if n1 and n1 >= 1 and n1 <= 7 then
			return n1
		end
		local ms = WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
		local n2 = ms and tonumber(ms.Notoriety)
		if n2 and n2 >= 1 and n2 <= 7 then
			return n2
		end
	end
	return 2
end

local function GetAccurateNotoriety(mobileId)
	-- UOSA C++ WindowData.MobileName[id].Notoriety & MobileStatus[id].Notoriety are 0-based:
	-- 0=NONE, 1=INNOCENT(Blue), 2=FRIEND(Green), 3=CANATTACK(Grey),
	-- 4=CRIMINAL(Grey), 5=ENEMY(Orange), 6=MURDERER(Red), 7=INVULNERABLE(Yellow)
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] then
		local n = tonumber(WindowData.MobileName[mobileId].Notoriety)
		if n and n >= 1 and n <= 7 then
			return n
		end
	end
	if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] then
		local n = tonumber(WindowData.MobileStatus[mobileId].Notoriety)
		if n and n >= 1 and n <= 7 then
			return n
		end
	end
	if HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobileId) then
		return 2
	end
	return 3
end

function PartyWindow.GetMobileHpPct(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return nil, false end
	if mobileId == GetPlayerId() and WindowData and WindowData.PlayerStatus then
		local cur = tonumber(WindowData.PlayerStatus.CurrentHealth) or 0
		local max = tonumber(WindowData.PlayerStatus.MaxHealth) or 0
		if max > 0 then
			local pct = math.floor((cur / max) * 100 + 0.5)
			return Clamp(pct, 0, 100), (cur <= 0)
		end
	end
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	if ms then
		local cur = tonumber(ms.CurrentHealth) or 0
		local max = tonumber(ms.MaxHealth) or 0
		local dead = (ms.IsDead == true) or (max > 0 and cur <= 0)
		if max > 0 then
			local pct = math.floor((cur / max) * 100 + 0.5)
			return Clamp(pct, 0, 100), dead
		end
	end
	return nil, false
end

-- Sticky Enemy Filter: returns true ONLY if mobileId is a valid hostile/attackable non-friendly mobile
function PartySync.IsEnemyCandidate(mobileId, allowAnyNonParty)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	if mobileId == GetPlayerId() then return false end
	if HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobileId) then
		return false
	end
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId) then
		return false
	end
	if Artemis and Artemis.PetWindow and Artemis.PetWindow.IsMyPet and Artemis.PetWindow.IsMyPet(mobileId) then
		return false
	end
	if IsMobile and not IsMobile(mobileId) then
		return false
	end
	PartyWindow.EnsureMobileRegistered(mobileId)
	if allowAnyNonParty then
		return true
	end
	local noto = GetAccurateNotoriety(mobileId)
	-- 1 = Innocent Blue, 2 = Guild/Party Green, 7 = Invulnerable Yellow -> skip on passive target!
	if noto == 1 or noto == 2 or noto == 7 then
		return false
	end
	return true
end

----------------------------------------------------------------
-- 5. Quick-Cast Spell Resolution & Tooltip Helpers
----------------------------------------------------------------
function PartyHealthBar.GetAssignedSpellId(slotColor)
	local custom = PartySync.Config.QuickSpells and tonumber(PartySync.Config.QuickSpells[slotColor]) or 0
	if custom and custom > 0 then
		return custom
	end
	local useChiv = (HealthBarManager and HealthBarManager.UseSchool == HealthBarManager.SpellSchools.CHIVALRY)
	local defs = useChiv and DEFAULT_QUICK_SPELLS_CHIVALRY or DEFAULT_QUICK_SPELLS_MAGERY
	return defs[slotColor] or 29
end

local function GetSpellDisplayName(spellId)
	spellId = tonumber(spellId) or 0
	for _, entry in ipairs(QUICK_SPELL_MENU_CHOICES) do
		if entry.spellId == spellId then
			return entry.label
		end
	end
	if SpellsInfo and SpellsInfo.SpellsData then
		for _, sData in pairs(SpellsInfo.SpellsData) do
			if type(sData) == "table" and tonumber(sData.id) == spellId and sData.name then
				return tostring(sData.name)
			end
		end
	end
	return "Spell #" .. tostring(spellId)
end

----------------------------------------------------------------
-- 6. 10-Slot PartyHealthBar Pool & 2-Story Capsule Renderer
----------------------------------------------------------------
function PartyWindow.EnsurePoolAllocated()
	if PartyWindow.PoolAllocated then return end
	for i = 1, PartyWindow.MAX_MEMBERS do
		local win = PartyWindow.BAR_PREFIX .. tostring(i)
		if not DoesWindowNameExist(win) then
			pcall(CreateWindowFromTemplate, win, "ArtemisPartyBarTemplate", "Root")
		end
		if DoesWindowNameExist(win) then
			WindowSetShowing(win, false)
			WindowSetId(win, 0)
			if DoesWindowNameExist(win .. "Number") then
				LabelSetFont(win .. "Number", "UO_DefaultText", 11)
				LabelSetText(win .. "Number", W(tostring(i)))
			end
			if DoesWindowNameExist(win .. "NumberShadow") then
				LabelSetFont(win .. "NumberShadow", "UO_DefaultText", 11)
				LabelSetText(win .. "NumberShadow", W(tostring(i)))
			end
			if DoesWindowNameExist(win .. "Name") then
				LabelSetFont(win .. "Name", "UO_DefaultText", 12)
			end
			if DoesWindowNameExist(win .. "StateTag") then
				LabelSetFont(win .. "StateTag", "UO_DefaultText", 10)
			end
			if DoesWindowNameExist(win .. "LowerEnemyName") then
				LabelSetFont(win .. "LowerEnemyName", "UO_DefaultText", 11)
			end
			if DoesWindowNameExist(win .. "LowerEnemyPct") then
				LabelSetFont(win .. "LowerEnemyPct", "UO_DefaultText", 11)
			end
			-- Static trough styling
			for _, tName in ipairs({ "HpTrough", "ManaTrough", "StamTrough", "LowerHpTrough" }) do
				if DoesWindowNameExist(win .. tName) then
					WindowSetTintColor(win .. tName, 6, 9, 14)
					WindowSetAlpha(win .. tName, 0.90)
				end
			end
			if DoesWindowNameExist(win .. "BG") then
				WindowSetTintColor(win .. "BG", 13, 18, 27)
				WindowSetAlpha(win .. "BG", 0.90)
			end
			if DoesWindowNameExist(win .. "BGStripe") then
				WindowSetAlpha(win .. "BGStripe", 0.22)
			end
			if DoesWindowNameExist(win .. "HoverOverlay") then
				WindowSetTintColor(win .. "HoverOverlay", 90, 175, 255)
				WindowSetAlpha(win .. "HoverOverlay", 0.0)
			end
			if DoesWindowNameExist(win .. "LowerDivider") then
				WindowSetTintColor(win .. "LowerDivider", 52, 68, 92)
				WindowSetAlpha(win .. "LowerDivider", 0.85)
			end
			if DoesWindowNameExist(win .. "LowerBG") then
				WindowSetTintColor(win .. "LowerBG", 8, 11, 18)
				WindowSetAlpha(win .. "LowerBG", 0.92)
			end
			if DoesWindowNameExist(win .. "ResizeGripMark") then
				WindowSetTintColor(win .. "ResizeGripMark", 110, 165, 225)
				WindowSetAlpha(win .. "ResizeGripMark", 0.70)
			end
		end
		PartyWindow.SlotMobileId[i] = 0
		PartyWindow.SlotCache[i]    = {}
	end
	PartyWindow.PoolAllocated = true
end

function PartyHealthBar.HasWindow(mobileId)
	local mid = tonumber(mobileId) or 0
	if mid <= 0 then return false end
	return (PartyHealthBar.hasWindow[mid] == true) or (PartyWindow.RegisteredMobs and PartyWindow.RegisteredMobs[mid] == true) or false
end
PartyHealthBar.HasWindowById = PartyHealthBar.HasWindow

function PartyHealthBar.HasWindowByIndex(memberIndex)
	local idx = tonumber(memberIndex) or 0
	return idx >= 1 and idx <= PartyWindow.MAX_MEMBERS and (PartyWindow.SlotMobileId[idx] or 0) > 0
end

function PartyHealthBar.GetWindowName(mobileId)
	local idx = PartyWindow.MobileSlotIdx[tonumber(mobileId) or 0]
	if idx then
		return PartyWindow.BAR_PREFIX .. tostring(idx)
	end
	local hIdx = HealthBarManager and HealthBarManager.GetMemberIndex and HealthBarManager.GetMemberIndex(mobileId) or 0
	return PartyWindow.BAR_PREFIX .. tostring(hIdx)
end

function PartyWindow.IsMemberDetached(mobileId)
	return PartySync.Config.DetachedBars[tonumber(mobileId) or 0] ~= nil
end

function PartyWindow.ShouldShowLowerStrip(mobileId)
	if PartySync.Config.LowerStripMode == 0 then
		return true
	end
	if PartyWindow.IsMemberDetached(mobileId) then
		return true
	end
	if PartySync.Config.CallerMarks[mobileId] == true then
		return true
	end
	if mobileId == GetPartyLeaderId() then
		return true
	end
	return false
end

local function UpdateSlotPortrait(win, mobileId, cache)
	local portWin = win .. "Portrait"
	if not DoesWindowNameExist(portWin) then return end

	local inSight = (mobileId == GetPlayerId()) or (IsMobile and IsMobile(mobileId))
	if not inSight then
		if cache.portraitShown ~= false then
			WindowSetShowing(portWin, false)
			cache.portraitShown = false
		end
		return
	end

	local tempReg = false
	if WindowData and WindowData.Paperdoll and not WindowData.Paperdoll[mobileId] then
		pcall(RegisterWindowData, WindowData.Paperdoll.Type, mobileId)
		tempReg = true
	end

	local texData = SystemData and SystemData.PaperdollTexture and SystemData.PaperdollTexture[mobileId]
	local mobData = nil
	if Interface and Interface.GetMobileData then
		local ok, md = pcall(Interface.GetMobileData, mobileId, true)
		if ok then mobData = md end
	end
	if not mobData and WindowData and WindowData.MobileStatus then
		mobData = WindowData.MobileStatus[mobileId]
	end

	if texData then
		local race   = (mobData and tonumber(mobData.Race)) or 1
		local gender = (mobData and tonumber(mobData.Gender)) or 0
		local ox     = -(tonumber(texData.xOffset) or 0)
		local oy     = -(tonumber(texData.yOffset) or 0)
		if race == 3 then -- Gargoyle
			if gender == 1 then oy = oy - 212 else ox = ox - 11; oy = oy - 193 end
		else -- Human / Elf
			if gender == 1 then oy = oy - 205 else ox = ox - 11; oy = oy - 195 end
		end
		local sig = string.format("%d:%d:%d", mobileId, ox, oy)
		if cache.portraitSig ~= sig then
			pcall(CircleImageSetTexture, portWin, "paperdoll_texture" .. tostring(mobileId), ox, oy)
			cache.portraitSig = sig
		end
		if cache.portraitShown ~= true then
			WindowSetShowing(portWin, true)
			cache.portraitShown = true
		end
	else
		if cache.portraitShown ~= false then
			WindowSetShowing(portWin, false)
			cache.portraitShown = false
		end
	end

	-- Prevent Default UI's Paperdoll WindowData memory leak!
	if tempReg and not DoesWindowNameExist("PaperdollWindow" .. tostring(mobileId)) then
		if WindowData and WindowData.Paperdoll and WindowData.Paperdoll.Type then
			pcall(UnregisterWindowData, WindowData.Paperdoll.Type, mobileId)
		end
	end
end

function PartyHealthBar.RefreshSlot(slotIdx)
	PartyWindow.EnsurePoolAllocated()
	local win = PartyWindow.BAR_PREFIX .. tostring(slotIdx)
	if not DoesWindowNameExist(win) then return end

	local mobileId = PartyWindow.SlotMobileId[slotIdx] or 0
	if mobileId <= 0 then
		if WindowGetShowing(win) then
			WindowSetShowing(win, false)
		end
		return
	end

	local cache = PartyWindow.SlotCache[slotIdx]
	if not cache then
		cache = {}
		PartyWindow.SlotCache[slotIdx] = cache
	end

	if cache.boundId ~= mobileId then
		WindowSetId(win, mobileId)
		if DoesWindowNameExist(win .. "CloseButton") then WindowSetId(win .. "CloseButton", mobileId) end
		if DoesWindowNameExist(win .. "RedButton")   then WindowSetId(win .. "RedButton", mobileId)   end
		if DoesWindowNameExist(win .. "GreenButton") then WindowSetId(win .. "GreenButton", mobileId) end
		if DoesWindowNameExist(win .. "BlueButton")  then WindowSetId(win .. "BlueButton", mobileId)  end
		if DoesWindowNameExist(win .. "CallerBtn")   then WindowSetId(win .. "CallerBtn", mobileId)   end
		if DoesWindowNameExist(win .. "LowerHitBtn") then WindowSetId(win .. "LowerHitBtn", mobileId) end
		if DoesWindowNameExist(win .. "ResizeGrip")  then WindowSetId(win .. "ResizeGrip", mobileId)  end
		cache.boundId     = mobileId
		cache.portraitSig = nil
	end

	PartyWindow.EnsureMobileRegistered(mobileId)

	local isDetached = PartyWindow.IsMemberDetached(mobileId)
	local showLower  = PartyWindow.ShouldShowLowerStrip(mobileId)
	local barH       = showLower and PartyWindow.BASE_BAR_H_FULL or PartyWindow.BASE_BAR_H_UPPER
	if cache.barH ~= barH then
		WindowSetDimensions(win, PartyWindow.BASE_BAR_W, barH)
		if DoesWindowNameExist(win .. "Lower") then
			WindowSetShowing(win .. "Lower", showLower)
		end
		cache.barH = barH
	end

	local showGrip = isDetached and (not PartySync.Config.DockLocked)
	if cache.showGrip ~= showGrip and DoesWindowNameExist(win .. "ResizeGrip") then
		WindowSetShowing(win .. "ResizeGrip", showGrip)
		cache.showGrip = showGrip
	end

	-- Leader Crown & Watch-Leader Caller Mark
	local isLeader = (GetPartyLeaderId() == mobileId and mobileId > 0)
	if cache.isLeader ~= isLeader and DoesWindowNameExist(win .. "Crown") then
		WindowSetShowing(win .. "Crown", isLeader)
		cache.isLeader = isLeader
	end

	local isCaller = (PartySync.Config.CallerMarks[mobileId] == true)
	if cache.isCaller ~= isCaller and DoesWindowNameExist(win .. "CallerBtnIcon") then
		if isCaller then
			WindowSetTintColor(win .. "CallerBtnIcon", 255, 255, 255)
			WindowSetAlpha(win .. "CallerBtnIcon", 1.0)
		else
			WindowSetTintColor(win .. "CallerBtnIcon", 145, 160, 185)
			WindowSetAlpha(win .. "CallerBtnIcon", 0.28)
		end
		cache.isCaller = isCaller
	end

	-- Member Name, Range & Vitals
	local isSelf  = (mobileId == GetPlayerId())
	local inSight = isSelf or ((IsMobile and IsMobile(mobileId)) == true)
	local ms      = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	local curHp, maxHp, curMp, maxMp, curSp, maxSp, isDead = 0, 100, 0, 100, 0, 100, false

	if isSelf and WindowData and WindowData.PlayerStatus then
		local ps = WindowData.PlayerStatus
		curHp = tonumber(ps.CurrentHealth)  or 0
		maxHp = tonumber(ps.MaxHealth)      or 100
		curMp = tonumber(ps.CurrentMana)    or 0
		maxMp = tonumber(ps.MaxMana)        or 100
		curSp = tonumber(ps.CurrentStamina) or 0
		maxSp = tonumber(ps.MaxStamina)     or 100
		isDead = (curHp <= 0 and maxHp > 0)
	elseif ms then
		curHp = tonumber(ms.CurrentHealth)  or 0
		maxHp = tonumber(ms.MaxHealth)      or 100
		curMp = tonumber(ms.CurrentMana)    or 0
		maxMp = tonumber(ms.MaxMana)        or 100
		curSp = tonumber(ms.CurrentStamina) or 0
		maxSp = tonumber(ms.MaxStamina)     or 100
		isDead = (ms.IsDead == true) or (maxHp > 0 and curHp <= 0)
	end

	PartyHealthBar.windowDisabled[mobileId] = (not inSight)

	local rawName = PartyWindow.GetMobileNameStr(mobileId)
	if rawName == "" then
		rawName = "Member #" .. tostring(slotIdx)
	end
	local dispNameW = W(rawName)
	if isSelf and Artemis and Artemis.ResolvePlayerStreamerAlias then
		dispNameW = Artemis.ResolvePlayerStreamerAlias(dispNameW, mobileId)
	end
	if (cache.nameStr ~= rawName or cache.nameW ~= dispNameW) and DoesWindowNameExist(win .. "Name") then
		LabelSetText(win .. "Name", dispNameW)
		cache.nameStr = rawName
		cache.nameW   = dispNameW
	end

	local noto = isSelf and 2 or GetAccurateNotoriety(mobileId)
	local nCol = NOTORIETY_COLORS[noto] or NOTORIETY_COLORS[2]
	local nameColorKey = string.format("%d:%s", noto, tostring(inSight))
	if cache.nameColorKey ~= nameColorKey and DoesWindowNameExist(win .. "Name") then
		if inSight then
			LabelSetTextColor(win .. "Name", nCol.r, nCol.g, nCol.b)
		else
			LabelSetTextColor(win .. "Name", 140, 150, 168)
		end
		cache.nameColorKey = nameColorKey
	end

	-- Notoriety Glow Ring
	local showGlow = (PartySync.Config.AuraEnabled == true) and inSight and (not isDead)
	if cache.showGlow ~= showGlow and DoesWindowNameExist(win .. "Glow") then
		WindowSetShowing(win .. "Glow", showGlow)
		if showGlow then
			AnimatedImageStartAnimation(win .. "Glow", 1, true, false, 0.0)
		else
			AnimatedImageStopAnimation(win .. "Glow")
		end
		cache.showGlow = showGlow
	end
	if showGlow and cache.glowNoto ~= noto and DoesWindowNameExist(win .. "Glow") then
		WindowSetTintColor(win .. "Glow", nCol.r, nCol.g, nCol.b)
		WindowSetAlpha(win .. "Glow", 0.72)
		cache.glowNoto = noto
	end

	-- Portrait
	UpdateSlotPortrait(win, mobileId, cache)

	-- State Tag (DEAD / 圏外 / HP%)
	local stateStr = ""
	local stCol    = { r = 195, g = 210, b = 230 }
	if isDead then
		stateStr = "DEAD"
		stCol    = { r = 255, g = 85, b = 85 }
	elseif not inSight then
		stateStr = "圏外"
		stCol    = { r = 140, g = 152, b = 172 }
	elseif maxHp > 0 then
		local hpPct = Clamp(math.floor((curHp / maxHp) * 100 + 0.5), 0, 100)
		stateStr = tostring(hpPct) .. "%"
		if hpPct <= 35 then
			stCol = { r = 255, g = 95, b = 95 }
		elseif hpPct <= 65 then
			stCol = { r = 255, g = 205, b = 90 }
		end
	end
	if cache.stateStr ~= stateStr and DoesWindowNameExist(win .. "StateTag") then
		LabelSetText(win .. "StateTag", W(stateStr))
		LabelSetTextColor(win .. "StateTag", stCol.r, stCol.g, stCol.b)
		cache.stateStr = stateStr
	end

	-- HP / Mana / Stamina Bar Widths & Poison/Curse Colors
	local visState = 0
	if WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[mobileId] then
		visState = tonumber(WindowData.HealthBarColor[mobileId].VisualStateId) or 0
	end
	local hpR, hpG, hpB = 220, 52, 58
	if isDead then
		hpR, hpG, hpB = 95, 102, 115
	elseif visState == 1 then -- Poisoned
		hpR, hpG, hpB = 46, 208, 88
	elseif visState == 2 then -- Mortal Strike / Yellow Cursed
		hpR, hpG, hpB = 242, 182, 42
	end

	local hpW = (maxHp > 0 and inSight and not isDead) and math.floor(Clamp(curHp / maxHp, 0, 1) * PartyWindow.HP_BAR_MAX_W + 0.5) or 0
	local mpW = (maxMp > 0 and inSight and not isDead) and math.floor(Clamp(curMp / maxMp, 0, 1) * PartyWindow.HP_BAR_MAX_W + 0.5) or 0
	local spW = (maxSp > 0 and inSight and not isDead) and math.floor(Clamp(curSp / maxSp, 0, 1) * PartyWindow.HP_BAR_MAX_W + 0.5) or 0

	if cache.hpW ~= hpW and DoesWindowNameExist(win .. "HpFill") then
		WindowSetShowing(win .. "HpFill", hpW > 0)
		if hpW > 0 then WindowSetDimensions(win .. "HpFill", hpW, 5) end
		cache.hpW = hpW
	end
	local hpColKey = string.format("%d:%d:%d", hpR, hpG, hpB)
	if cache.hpColKey ~= hpColKey and DoesWindowNameExist(win .. "HpFill") then
		WindowSetTintColor(win .. "HpFill", hpR, hpG, hpB)
		cache.hpColKey = hpColKey
	end

	if cache.mpW ~= mpW and DoesWindowNameExist(win .. "ManaFill") then
		WindowSetShowing(win .. "ManaFill", mpW > 0)
		if mpW > 0 then
			WindowSetDimensions(win .. "ManaFill", mpW, 4)
			WindowSetTintColor(win .. "ManaFill", 58, 158, 255)
		end
		cache.mpW = mpW
	end

	if cache.spW ~= spW and DoesWindowNameExist(win .. "StamFill") then
		WindowSetShowing(win .. "StamFill", spW > 0)
		if spW > 0 then
			WindowSetDimensions(win .. "StamFill", spW, 4)
			WindowSetTintColor(win .. "StamFill", 238, 202, 78)
		end
		cache.spW = spW
	end

	-- Capsule Border Highlight (Gold when current target, Amber when Watch-Leader, else Dock Palette)
	local isCurrentTgt = (TargetWindow and TargetWindow.TargetId == mobileId)
	local pal = PartyWindow.DOCK_FRAME_PALETTE[PartySync.Config.DockBorderColorIdx] or PartyWindow.DOCK_FRAME_PALETTE[1]
	local bR, bG, bB, bA = pal.r, pal.g, pal.b, 0.88
	if isCurrentTgt then
		bR, bG, bB, bA = 255, 215, 75, 1.0
	elseif isCaller then
		bR, bG, bB, bA = 235, 175, 62, 0.96
	end
	local bdrKey = string.format("%d:%d:%d:%.2f:%s", bR, bG, bB, bA, tostring(inSight))
	if cache.bdrKey ~= bdrKey then
		if DoesWindowNameExist(win .. "Border") then
			WindowSetTintColor(win .. "Border", bR, bG, bB)
			WindowSetAlpha(win .. "Border", bA)
		end
		WindowSetAlpha(win, inSight and 1.0 or 0.72)
		cache.bdrKey = bdrKey
	end

	-- ============================================================
	-- Lower Story: Permanent Sticky Enemy Target Strip (NEVER collapses!)
	-- ============================================================
	if showLower then
		local tgtInfo = PartySync.GetMemberEffectiveTarget(mobileId)
		local enemyId = (tgtInfo and tonumber(tgtInfo.enemyId)) or 0
		if enemyId > 0 then
			PartyWindow.EnsureMobileRegistered(enemyId)
			local liveName = PartyWindow.GetMobileNameStr(enemyId)
			local eName = (liveName ~= "") and liveName or ((tgtInfo and tgtInfo.name and tgtInfo.name ~= "") and tgtInfo.name or ("Target #" .. tostring(enemyId)))
			local livePct, enemyDead = PartyWindow.GetMobilePctOrBroadcast(enemyId, tgtInfo)

			if enemyDead then
				-- Clear dead enemy gracefully into muted idle strip (height stays 20px!)
				PartySync.ClearMemberEnemyIfDead(mobileId, enemyId)
				enemyId = 0
			else
				local pctNum = tonumber(livePct) or 100
				local pctTxt = tostring(pctNum) .. "%"
				local barW   = math.floor(Clamp(pctNum / 100.0, 0, 1) * PartyWindow.ENEMY_BAR_MAX_W + 0.5)
				local isShared = (PartySync.SharedFocus and PartySync.SharedFocus.enemyId == enemyId)
				local eKey   = string.format("%d:%s:%d:%s", enemyId, eName, pctNum, tostring(isShared))
				if cache.lowerKey ~= eKey then
					if DoesWindowNameExist(win .. "LowerArrow") then
						WindowSetTintColor(win .. "LowerArrow", 255, 255, 255)
						WindowSetAlpha(win .. "LowerArrow", 1.0)
					end
					if DoesWindowNameExist(win .. "LowerEnemyName") then
						LabelSetText(win .. "LowerEnemyName", W(eName))
						if isShared then
							LabelSetTextColor(win .. "LowerEnemyName", 255, 218, 92)
						else
							LabelSetTextColor(win .. "LowerEnemyName", 255, 168, 132)
						end
					end
					if DoesWindowNameExist(win .. "LowerEnemyPct") then
						LabelSetText(win .. "LowerEnemyPct", W(pctTxt))
						LabelSetTextColor(win .. "LowerEnemyPct", (pctNum <= 30) and 255 or 255, (pctNum <= 30) and 95 or 200, (pctNum <= 30) and 95 or 115)
					end
					if DoesWindowNameExist(win .. "LowerHpFill") then
						WindowSetShowing(win .. "LowerHpFill", barW > 0)
						if barW > 0 then
							WindowSetDimensions(win .. "LowerHpFill", barW, 2)
							if isShared then
								WindowSetTintColor(win .. "LowerHpFill", 255, 195, 55)
							else
								WindowSetTintColor(win .. "LowerHpFill", 230, 68, 68)
							end
						end
					end
					cache.lowerKey = eKey
				end
			end
		end

		if enemyId <= 0 then
			if cache.lowerKey ~= "IDLE" then
				if DoesWindowNameExist(win .. "LowerArrow") then
					WindowSetTintColor(win .. "LowerArrow", 130, 145, 168)
					WindowSetAlpha(win .. "LowerArrow", 0.35)
				end
				if DoesWindowNameExist(win .. "LowerEnemyName") then
					LabelSetText(win .. "LowerEnemyName", W("— (ターゲットなし)"))
					LabelSetTextColor(win .. "LowerEnemyName", 112, 124, 144)
				end
				if DoesWindowNameExist(win .. "LowerEnemyPct") then
					LabelSetText(win .. "LowerEnemyPct", L"")
				end
				if DoesWindowNameExist(win .. "LowerHpFill") then
					WindowSetShowing(win .. "LowerHpFill", false)
				end
				cache.lowerKey = "IDLE"
			end
		end
	end
end

function PartyWindow.GetMobilePctOrBroadcast(enemyId, tgtInfo)
	local livePct, isDead = PartyWindow.GetMobileHpPct(enemyId)
	if livePct ~= nil then
		return livePct, isDead
	end
	if tgtInfo and tgtInfo.hpPct ~= nil then
		return Clamp(tonumber(tgtInfo.hpPct) or 100, 0, 100), false
	end
	return 100, false
end

-- Compatibility entry points expected by HealthBarManager / CombatHUD
function PartyHealthBar.CreateHealthBar(mobileId, useDefaultPos)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	if not useDefaultPos then
		-- Dragged out from world / BEGIN_DRAG_HEALTHBAR_WINDOW -> detach at cursor!
		PartyWindow.DetachMemberBar(mobileId, true)
	else
		PartyWindow.SyncRosterAndLayout()
	end
end

function PartyHealthBar.RefreshHealthBar(memberIndex, mobileId)
	local idx = tonumber(memberIndex) or 0
	if idx >= 1 and idx <= PartyWindow.MAX_MEMBERS then
		PartyWindow.SlotMobileId[idx] = tonumber(mobileId) or 0
		PartyHealthBar.RefreshSlot(idx)
	end
end

function PartyHealthBar.CloseWindowByIndex(memberIndex)
	local idx = tonumber(memberIndex) or 0
	local mid = PartyWindow.SlotMobileId[idx] or 0
	if mid > 0 and PartyWindow.IsMemberDetached(mid) then
		PartyWindow.RedockMemberBar(mid)
	end
end

----------------------------------------------------------------
-- 7. PartyWindow Dock Construction, Layout Reflow & Controls
----------------------------------------------------------------
function PartyWindow.BuildDockWindow()
	local UI = Artemis.UI
	local win = PartyWindow.DOCK_WIN
	if DoesWindowNameExist(win) then return end

	UI.CreateWindow({
		name        = win,
		width       = 244,
		height      = PartyWindow.HEADER_H,
		point       = "topleft",
		x           = PartySync.Config.DockX,
		y           = PartySync.Config.DockY,
		visible     = PartySync.Config.DockVisible,
		movable     = not PartySync.Config.DockLocked,
		savePos     = false,
		onRClick    = function() PartyWindow.OpenDockContextMenu() end,
		onLButtonUp = function() PartyWindow.SaveDockPosition() end,
	})

	-- Position Lock Icon Button (Left)
	local btnLock = win .. "BtnLock"
	if not DoesWindowNameExist(btnLock) then
		CreateWindowFromTemplate(btnLock, "ArtemisHeaderIconButtonTemplate", win)
	end
	WindowSetDimensions(btnLock, 20, 20)
	WindowClearAnchors(btnLock)
	WindowAddAnchor(btnLock, "topleft", win, "topleft", 4, 3)
	if DoesWindowNameExist(btnLock .. "Label") then
		LabelSetText(btnLock .. "Label", L"")
		WindowSetShowing(btnLock .. "Label", false)
	end
	if UI and UI.Buttons then
		UI.Buttons[btnLock] = {
			name           = btnLock,
			icon           = "ui_icon_pos_unlocked",
			iconSize       = 16,
			iconSourceSize = 64,
			style          = "default",
			hasCustomBg    = true,
			bg             = { r = 20, g = 28, b = 42, a = 0.90 },
			border         = { r = 64, g = 145, b = 215, a = 0.90 },
			hoverBg        = { r = 36, g = 54, b = 82, a = 0.98 },
			hoverBorder    = { r = 110, g = 210, b = 255, a = 1.0 },
			onClick        = function() PartyWindow.ToggleDockLock() end,
			onHover        = function()
				if Tooltips and Tooltips.CreateTextOnlyTooltip then
					Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("位置・サイズロック切替\nロック中は誤ドラッグを防止します（Shift+ドラッグでバー引き抜き可）"))
					Tooltips.Finalize()
					Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
				end
			end,
			onHoverEnd     = function() if Tooltips and Tooltips.ClearTooltip then Tooltips.ClearTooltip() end end,
		}
	end

	-- Dock Title Label: パーティ [N/10]
	UI.CreateLabel(win, win .. "Title", {
		text      = "パーティ [0/10]",
		x         = 27,
		y         = 5,
		width     = 102,
		height    = 18,
		wordWrap  = false,
		fontScale = 0.72,
		color     = { r = 230, g = 238, b = 252 },
	})

	-- Quick Header Buttons (Anchored Top-Right so they stay aligned when Dock widens for 2-column mode!)
	UI.CreateButton(win, win .. "BtnCollapse", {
		text      = "▼",
		point     = "topright",
		relativePoint = "topright",
		x         = -4,
		y         = 3,
		width     = 20,
		height    = 20,
		fontScale = 0.66,
		style     = "default",
		tooltip   = "パーティドックを折りたたむ / 展開する",
		onClick   = function()
			PartySync.Config.DockCollapsed = not PartySync.Config.DockCollapsed
			PartyWindow.SaveSettings()
			PartyWindow.ReflowDock()
		end,
	})

	UI.CreateButton(win, win .. "BtnInviteMode", {
		text      = "受付",
		point     = "topright",
		relativePoint = "topright",
		x         = -26,
		y         = 3,
		width     = 34,
		height    = 20,
		fontScale = 0.64,
		style     = "default",
		tooltip   = "左クリック: PT招待受付モード切替 (通常 ➔ 戦闘中拒否 ➔ 完全拒否)\n右クリック: 招待ブロック設定メニュー",
		onClick   = function() PartyInviteToast.CycleInviteMode() end,
		onRClick  = function() PartyWindow.OpenDockContextMenu() end,
	})

	UI.CreateButton(win, win .. "BtnLoot", {
		text      = "Loot",
		point     = "topright",
		relativePoint = "topright",
		x         = -62,
		y         = 3,
		width     = 34,
		height    = 20,
		fontScale = 0.64,
		style     = "default",
		tooltip   = "自分の死体からのパーティ戦利品回収許可\n左クリック: 許可/不可をワンクリック切替 | 右クリック: 自キャラメニュー",
		onClick   = function() PartyWindow.ToggleSelfLootPermission() end,
		onRClick  = function()
			local pid = GetPlayerId()
			if pid > 0 and ContextMenu and ContextMenu.RequestServerContextMenu then
				ContextMenu.RequestServerContextMenu(pid)
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnAdd", {
		text      = "+",
		point     = "topright",
		relativePoint = "topright",
		x         = -98,
		y         = 3,
		width     = 20,
		height    = 20,
		fontScale = 0.76,
		style     = "primary",
		tooltip   = "パーティにメンバーを招待 (/add)\n右クリック: ドック設定メニュー",
		onClick   = function() PartyWindow.InviteMemberCommand() end,
		onRClick  = function() PartyWindow.OpenDockContextMenu() end,
	})

	-- Bottom-Right Dock Resize Grip (65%..150%)
	UI.CreateButton(win, win .. "BtnResize", {
		text        = "◢",
		point       = "bottomright",
		relativePoint = "bottomright",
		x           = -1,
		y           = -1,
		width       = 13,
		height      = 13,
		fontScale   = 0.56,
		style       = "default",
		tooltip     = "ドラッグでパーティドック＆収納バーを一括拡大縮小 (65%〜150%)",
		onMouseDown = function()
			if PartySync.Config.DockLocked then return end
			PartyWindow.DockResizing = {
				startX     = SystemData.MousePosition.x,
				startY     = SystemData.MousePosition.y,
				startScale = PartySync.Config.DockScale,
			}
		end,
	})

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[win] = true
	end

	PartyWindow.ApplyDockVisualState()
end

local function GetBaseScale()
	return (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
end

local function ApplyBarScaleSafe(barWin, slotCache, effScale)
	if not DoesWindowNameExist(barWin) then return end
	local prev = slotCache and slotCache.appliedScale
	if prev and math.abs(prev - effScale) < 0.001 then
		return
	end
	local cur = WindowGetScale(barWin)
	if cur and math.abs(cur - effScale) < 0.001 then
		local nudge = (math.abs(effScale - 1.0) < 0.02) and 0.995 or 1.0
		WindowSetScale(barWin, nudge)
	end
	WindowSetScale(barWin, effScale)
	if slotCache then
		slotCache.appliedScale = effScale
	end
end

function PartyWindow.SaveDockPosition()
	local win = PartyWindow.DOCK_WIN
	if not DoesWindowNameExist(win) then return end
	local sx, sy = WindowGetScreenPosition(win)
	if sx and sy then
		local bs = GetBaseScale()
		PartySync.Config.DockX = math.floor((sx / bs) + 0.5)
		PartySync.Config.DockY = math.floor((sy / bs) + 0.5)
		PartyWindow.SaveSettings()
	end
end

function PartyWindow.ToggleDockLock()
	PartySync.Config.DockLocked = not PartySync.Config.DockLocked
	PartyWindow.SaveSettings()
	PartyWindow.ApplyDockVisualState()
	PartyWindow.ReflowDock()
end

function PartyWindow.ApplyDockVisualState()
	local win = PartyWindow.DOCK_WIN
	if not DoesWindowNameExist(win) then return end

	local cfg = PartySync.Config
	local movable = not cfg.DockLocked
	WindowSetMovable(win, movable)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].movable = movable
	end

	local btnLock = win .. "BtnLock"
	local lockTex = cfg.DockLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked"
	if DoesWindowNameExist(btnLock .. "Icon") then
		DynamicImageSetTexture(btnLock .. "Icon", lockTex, 0, 0)
		DynamicImageSetTextureDimensions(btnLock .. "Icon", 64, 64)
		DynamicImageSetTextureScale(btnLock .. "Icon", 1.0)
		WindowSetDimensions(btnLock .. "Icon", 16, 16)
		WindowSetShowing(btnLock .. "Icon", true)
	end
	if Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[btnLock] then
		Artemis.UI.Buttons[btnLock].icon = lockTex
	end

	local pal = PartyWindow.DOCK_FRAME_PALETTE[cfg.DockBorderColorIdx] or PartyWindow.DOCK_FRAME_PALETTE[1]
	if DoesWindowNameExist(win .. "Border") then
		WindowSetTintColor(win .. "Border", pal.r, pal.g, pal.b)
		WindowSetAlpha(win .. "Border", 0.94)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetTintColor(win .. "Accent", pal.r, pal.g, pal.b)
		WindowSetAlpha(win .. "Accent", 0.95)
	end
	if DoesWindowNameExist(win .. "BG") then
		WindowSetTintColor(win .. "BG", 10, 14, 22)
		WindowSetAlpha(win .. "BG", 0.86)
	end

	-- Loot indicator
	local lootOn = (WindowData and WindowData.PartyMember and WindowData.PartyMember.amLootable == true)
	if DoesWindowNameExist(win .. "BtnLoot") and Artemis.UI and Artemis.UI.SetButtonStyle then
		Artemis.UI.SetButtonStyle(win .. "BtnLoot", lootOn and "success" or "default", lootOn and "Loot可" or "Loot無")
	end

	-- Invite mode badge
	if DoesWindowNameExist(win .. "BtnInviteMode") and Artemis.UI and Artemis.UI.SetButtonStyle then
		local m = cfg.InviteMode
		if m == 3 then
			Artemis.UI.SetButtonStyle(win .. "BtnInviteMode", "danger", "拒否")
		elseif m == 2 then
			Artemis.UI.SetButtonStyle(win .. "BtnInviteMode", "warning", "戦拒")
		else
			Artemis.UI.SetButtonStyle(win .. "BtnInviteMode", "default", "受付")
		end
	end

	if DoesWindowNameExist(win .. "BtnCollapse") and Artemis.UI and Artemis.UI.SetButtonStyle then
		Artemis.UI.SetButtonStyle(win .. "BtnCollapse", "default", cfg.DockCollapsed and "▶" or "▼")
	end
end

function PartyWindow.ReflowDock()
	PartyWindow.EnsurePoolAllocated()
	PartyWindow.BuildDockWindow()

	local win = PartyWindow.DOCK_WIN
	local cfg = PartySync.Config
	local baseScale = GetBaseScale()
	local dockEffScale = baseScale * cfg.DockScale
	local partyCount = GetPartyCount()

	if DoesWindowNameExist(win .. "Title") then
		local titleTxt = (partyCount > 0)
			and string.format("パーティ [%d/10]", partyCount)
			or "パーティ [ソロ]"
		Artemis.UI.SetText(win .. "Title", titleTxt)
	end

	local shouldShowDock = cfg.DockVisible and (partyCount > 0 or cfg.ShowSoloDock)
	WindowSetShowing(win, shouldShowDock)

	-- Position all 10 slots (Docked inside PartyWindow OR Detached on screen)
	local dockedSlots = {}
	for i = 1, PartyWindow.MAX_MEMBERS do
		local mid = PartyWindow.SlotMobileId[i] or 0
		local barWin = PartyWindow.BAR_PREFIX .. tostring(i)
		if mid > 0 then
			PartyHealthBar.RefreshSlot(i)
			if PartyWindow.IsMemberDetached(mid) then
				local dInfo = cfg.DetachedBars[mid]
				local dScale = Clamp(dInfo and dInfo.scale or 1.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
				ApplyBarScaleSafe(barWin, PartyWindow.SlotCache[i], baseScale * dScale)
				WindowSetMovable(barWin, not cfg.DockLocked)
				if not PartyWindow.SlotCache[i].detachedPlaced then
					WindowClearAnchors(barWin)
					WindowAddAnchor(barWin, "topleft", "Root", "topleft", dInfo.x or 320, dInfo.y or 220)
					PartyWindow.SlotCache[i].detachedPlaced = true
				end
				WindowSetShowing(barWin, true)
			else
				PartyWindow.SlotCache[i].detachedPlaced = false
				WindowSetMovable(barWin, false)
				dockedSlots[#dockedSlots + 1] = i
			end
		else
			if DoesWindowNameExist(barWin) and WindowGetShowing(barWin) then
				WindowSetShowing(barWin, false)
			end
		end
	end

	local cols = (cfg.DockColumns == 2 and #dockedSlots > 1) and 2 or 1
	local dockW = PartyWindow.PAD_X * 2 + cols * PartyWindow.BASE_BAR_W + (cols - 1) * PartyWindow.COL_GAP
	if dockW < 242 then dockW = 242 end

	if cfg.DockCollapsed or not shouldShowDock or #dockedSlots == 0 then
		for _, idx in ipairs(dockedSlots) do
			WindowSetShowing(PartyWindow.BAR_PREFIX .. tostring(idx), false)
		end
		WindowSetDimensions(win, dockW, PartyWindow.HEADER_H)
		if Artemis.UI and Artemis.UI.SetWindowScale then
			Artemis.UI.SetWindowScale(win, dockEffScale, false)
		else
			WindowSetScale(win, dockEffScale)
		end
		if DoesWindowNameExist(win .. "BtnResize") then
			WindowSetShowing(win .. "BtnResize", false)
		end
		return
	end

	local maxPerCol = (cols == 2) and math.ceil(#dockedSlots / 2) or #dockedSlots
	if cols == 2 and #dockedSlots > 5 then
		maxPerCol = 5
	end

	-- Compute unscaled body height first so win dimensions & scale are set before anchoring bars
	local colHeights = { 0, 0 }
	for orderIdx, slotIdx in ipairs(dockedSlots) do
		local mid    = PartyWindow.SlotMobileId[slotIdx] or 0
		local colIdx = (cols == 2 and orderIdx > maxPerCol) and 2 or 1
		local barH   = PartyWindow.ShouldShowLowerStrip(mid) and PartyWindow.BASE_BAR_H_FULL or PartyWindow.BASE_BAR_H_UPPER
		colHeights[colIdx] = colHeights[colIdx] + barH + PartyWindow.ROW_GAP
	end
	local bodyH = math.max(colHeights[1], colHeights[2])
	if bodyH > 0 then bodyH = bodyH - PartyWindow.ROW_GAP end
	local dockH = PartyWindow.HEADER_H + PartyWindow.PAD_Y * 2 + bodyH
	WindowSetDimensions(win, dockW, dockH)
	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, dockEffScale, false)
	else
		WindowSetScale(win, dockEffScale)
	end

	-- Anchor docked bars using relative corner chaining (zero pixel overlap/drift at 65%..150%!)
	-- UOSA WindowAddAnchor(selfWin, pointOnRelativeTo, relativeToWin, pointOnSelf, ox, oy)
	local s = cfg.DockScale
	local padXScaled   = math.floor(PartyWindow.PAD_X * s + 0.5)
	local topYScaled   = math.floor((PartyWindow.HEADER_H + PartyWindow.PAD_Y) * s + 0.5)
	local rowGapScaled = math.max(1, math.floor(PartyWindow.ROW_GAP * s + 0.5))
	local colGapScaled = math.max(2, math.floor(PartyWindow.COL_GAP * s + 0.5))

	local prevInCol = { nil, nil }
	local firstCol1Bar = nil

	for orderIdx, slotIdx in ipairs(dockedSlots) do
		local barWin = PartyWindow.BAR_PREFIX .. tostring(slotIdx)
		local colIdx = (cols == 2 and orderIdx > maxPerCol) and 2 or 1

		ApplyBarScaleSafe(barWin, PartyWindow.SlotCache[slotIdx], dockEffScale)
		WindowClearAnchors(barWin)

		if prevInCol[colIdx] then
			WindowAddAnchor(barWin, "bottomleft", prevInCol[colIdx], "topleft", 0, rowGapScaled)
		elseif colIdx == 1 then
			WindowAddAnchor(barWin, "topleft", win, "topleft", padXScaled, topYScaled)
			firstCol1Bar = barWin
		else
			if firstCol1Bar then
				WindowAddAnchor(barWin, "topright", firstCol1Bar, "topleft", colGapScaled, 0)
			else
				local col2X = math.floor((PartyWindow.PAD_X + PartyWindow.BASE_BAR_W + PartyWindow.COL_GAP) * s + 0.5)
				WindowAddAnchor(barWin, "topleft", win, "topleft", col2X, topYScaled)
			end
		end

		WindowSetShowing(barWin, true)
		prevInCol[colIdx] = barWin
	end

	if DoesWindowNameExist(win .. "BtnResize") then
		WindowSetShowing(win .. "BtnResize", not cfg.DockLocked)
	end
end

function PartyWindow.SyncRosterAndLayout()
	PartyWindow.EnsurePoolAllocated()
	PartyHealthBar.hasWindow = {}
	PartyWindow.MobileSlotIdx = {}

	local count = GetPartyCount()
	local activeSet = {}
	for i = 1, PartyWindow.MAX_MEMBERS do
		local mid = 0
		if i <= count and WindowData and WindowData.PartyMember and WindowData.PartyMember[i] then
			mid = tonumber(WindowData.PartyMember[i].memberId) or 0
		end
		PartyWindow.SlotMobileId[i] = mid
		if HealthBarManager and HealthBarManager.partyMemberIndex then
			HealthBarManager.partyMemberIndex[i] = mid
		end
		if mid > 0 then
			activeSet[mid]                = true
			PartyHealthBar.hasWindow[mid] = true
			PartyWindow.MobileSlotIdx[mid] = i
			PartyWindow.EnsureMobileRegistered(mid)
			if MobileHealthBar and MobileHealthBar.HasWindow and MobileHealthBar.HasWindow(mid) then
				pcall(MobileHealthBar.CloseWindowByMobileId, mid)
			end
		else
			PartyWindow.SlotCache[i] = {}
		end
	end

	-- Clean stale member targets for departed members
	for mid, _ in pairs(PartySync.MemberTargets) do
		if not activeSet[mid] then
			PartySync.MemberTargets[mid] = nil
		end
	end

	PartyWindow.GarbageCollectRegistrations()
	PartyWindow.ApplyDockVisualState()
	PartyWindow.ReflowDock()

	-- Schedule lightweight Artemis peer discovery if new party members joined
	if count > 0 and PartySync.Config.SyncPeerMode == 1 then
		PartySync.SchedulePeerHandshake()
	end
end

function PartyWindow.DetachMemberBar(mobileId, attachToCursor)
	mobileId = tonumber(mobileId) or 0
	local slotIdx = PartyWindow.MobileSlotIdx[mobileId]
	if not slotIdx then return end

	local barWin = PartyWindow.BAR_PREFIX .. tostring(slotIdx)
	local bs = GetBaseScale()
	local ux, uy = 300, 220
	if attachToCursor and SystemData and SystemData.MousePosition then
		ux = math.max(8, ((tonumber(SystemData.MousePosition.x) or 300) / bs) - 40)
		uy = math.max(8, ((tonumber(SystemData.MousePosition.y) or 220) / bs) - 20)
	elseif DoesWindowNameExist(barWin) then
		local wx, wy = WindowGetScreenPosition(barWin)
		if wx and wy and (wx > 0 or wy > 0) then
			ux, uy = (wx / bs) + 18, (wy / bs) + 8
		end
	end

	local curScale = PartySync.Config.DockScale
	if PartySync.Config.DetachedBars[mobileId] and PartySync.Config.DetachedBars[mobileId].scale then
		curScale = PartySync.Config.DetachedBars[mobileId].scale
	end

	PartySync.Config.DetachedBars[mobileId] = {
		x     = math.floor(ux + 0.5),
		y     = math.floor(uy + 0.5),
		scale = Clamp(curScale, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX),
	}
	if PartyWindow.SlotCache[slotIdx] then
		PartyWindow.SlotCache[slotIdx].detachedPlaced = false
		PartyWindow.SlotCache[slotIdx].barH           = nil
	end
	PartyWindow.SaveSettings()
	PartyWindow.ReflowDock()

	if attachToCursor and DoesWindowNameExist(barWin) then
		WindowSetMovable(barWin, true)
		WindowSetMoving(barWin, true)
	end
end

function PartyWindow.RedockMemberBar(mobileId)
	mobileId = tonumber(mobileId) or 0
	if not PartySync.Config.DetachedBars[mobileId] then return end
	PartySync.Config.DetachedBars[mobileId] = nil
	local slotIdx = PartyWindow.MobileSlotIdx[mobileId]
	if slotIdx and PartyWindow.SlotCache[slotIdx] then
		PartyWindow.SlotCache[slotIdx].detachedPlaced = false
		PartyWindow.SlotCache[slotIdx].barH           = nil
	end
	PartyWindow.SaveSettings()
	PartyWindow.ReflowDock()
end

function PartyWindow.ReturnAllMembersToDock()
	PartySync.Config.DetachedBars = {}
	for i = 1, PartyWindow.MAX_MEMBERS do
		if PartyWindow.SlotCache[i] then
			PartyWindow.SlotCache[i].detachedPlaced = false
			PartyWindow.SlotCache[i].barH           = nil
		end
	end
	PartyWindow.SaveSettings()
	PartyWindow.ReflowDock()
end

function PartyWindow.SetDockScale(newScale)
	PartySync.Config.DockScale = Clamp(math.floor(newScale * 100 + 0.5) / 100.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
	PartyWindow.SaveSettings()
	PartyWindow.ReflowDock()
end

----------------------------------------------------------------
-- 8. PartyHealthBar Mouse, Drag, Quick-Cast & Context Menu Events
----------------------------------------------------------------
local function ResolveBarMobileFromActive()
	local active = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name or ""
	if active == "" then return 0, nil end
	local id = WindowGetId(active)
	if id and id > 0 then
		return id, PartyHealthBar.GetWindowName(id)
	end
	local slotStr = string.match(active, "^PartyHealthBar_(%d+)")
	if slotStr then
		local idx = tonumber(slotStr)
		local mid = idx and PartyWindow.SlotMobileId[idx] or 0
		return mid, "PartyHealthBar_" .. slotStr
	end
	return 0, nil
end

local function IsShiftModifier(flags)
	local f = tonumber(flags) or 0
	if SystemData and SystemData.ButtonFlags and SystemData.ButtonFlags.SHIFT then
		if f == SystemData.ButtonFlags.SHIFT then return true end
	end
	return (math.floor(f / 4) % 2) == 1
end

function PartyHealthBar.OnLButtonDown(flags, x, y)
	local mid, barWin = ResolveBarMobileFromActive()
	if mid <= 0 or not barWin then return end

	if PartyWindow.IsMemberDetached(mid) then
		if (not PartySync.Config.DockLocked) or IsShiftModifier(flags) then
			WindowSetMoving(barWin, true)
		end
	else
		-- Record drag-out candidate (detaches once mouse moves >= 10px; Shift+Drag works even while DockLocked!)
		if (not PartySync.Config.DockLocked) or IsShiftModifier(flags) then
			PartyWindow.DragCandidate = {
				mobileId = mid,
				barWin   = barWin,
				startX   = SystemData.MousePosition.x,
				startY   = SystemData.MousePosition.y,
			}
		end
	end

	if not PartyHealthBar.windowDisabled[mid] and HandleSingleLeftClkTarget then
		HandleSingleLeftClkTarget(mid)
	end
end

function PartyHealthBar.OnLButtonUp()
	PartyWindow.DragCandidate = nil
	local mid, barWin = ResolveBarMobileFromActive()
	if mid <= 0 then return end

	if barWin and PartyWindow.IsMemberDetached(mid) and DoesWindowNameExist(barWin) then
		WindowSetMoving(barWin, false)
		local sx, sy = WindowGetScreenPosition(barWin)
		if sx and sy and PartySync.Config.DetachedBars[mid] then
			local bs = GetBaseScale()
			PartySync.Config.DetachedBars[mid].x = math.floor((sx / bs) + 0.5)
			PartySync.Config.DetachedBars[mid].y = math.floor((sy / bs) + 0.5)
			PartyWindow.SaveSettings()
		end
	end

	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		if DragSlotDropObjectToObject then
			DragSlotDropObjectToObject(mid)
		end
	end
end

function PartyHealthBar.OnLButtonDblClk()
	PartyWindow.DragCandidate = nil
	local mid = ResolveBarMobileFromActive()
	if mid > 0 and not PartyHealthBar.windowDisabled[mid] and UserActionUseItem then
		UserActionUseItem(mid, false)
	end
end

function PartyHealthBar.OnRButtonUp()
	PartyWindow.DragCandidate = nil
	local mid = ResolveBarMobileFromActive()
	if mid <= 0 then return end
	PartyHealthBar.OpenMemberContextMenu(mid)
end

function PartyHealthBar.OpenMemberContextMenu(mobileId)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end

	local isCaller   = (PartySync.Config.CallerMarks[mobileId] == true)
	local isDetached = PartyWindow.IsMemberDetached(mobileId)
	local tgtInfo    = PartySync.GetMemberEffectiveTarget(mobileId)

	local sub = {}
	sub[#sub + 1] = {
		str        = W((isCaller and "✓ " or "　") .. "注視リーダー (Target Caller) に指定"),
		flags      = 0,
		returnCode = "art_toggle_caller",
		param      = mobileId,
	}
	if tgtInfo and tgtInfo.enemyId and tgtInfo.enemyId > 0 then
		sub[#sub + 1] = {
			str        = W("➤ このメンバーの標的へアシスト (" .. tostring(tgtInfo.name or "Target") .. ")"),
			flags      = 0,
			returnCode = "art_assist_member",
			param      = mobileId,
		}
	end
	sub[#sub + 1] = {
		str        = W(isDetached and "⤺ パーティドックへ戻す" or "⤢ ドックから引き抜く (独立表示)"),
		flags      = 0,
		returnCode = "art_toggle_detach",
		param      = mobileId,
	}
	if isDetached then
		for _, pct in ipairs({ 75, 90, 100, 115, 130, 150 }) do
			sub[#sub + 1] = {
				str        = W("個別バーサイズ: " .. tostring(pct) .. "%"),
				flags      = 0,
				returnCode = "art_bar_scale_" .. tostring(pct),
				param      = mobileId,
			}
		end
	end
	sub[#sub + 1] = {
		str        = W((PartySync.Config.ManualSyncPeers[mobileId] and "✓ " or "　") .. "Artemis個別同期先として指定"),
		flags      = 0,
		returnCode = "art_toggle_peer",
		param      = mobileId,
	}

	local extraItem = {
		str        = W("★ Artemis パーティ操作"),
		flags      = 0,
		returnCode = "art_party_root",
		subMenu    = sub,
	}

	local function handleArtAction(code, param)
		local id = tonumber(param) or mobileId
		if code == "art_toggle_caller" then
			PartySync.ToggleCallerMark(id)
		elseif code == "art_assist_member" then
			local t = PartySync.GetMemberEffectiveTarget(id)
			if t and t.enemyId and t.enemyId > 0 then
				PartySync.RequestAssist(t.enemyId, true)
			end
		elseif code == "art_toggle_detach" then
			if PartyWindow.IsMemberDetached(id) then
				PartyWindow.RedockMemberBar(id)
			else
				PartyWindow.DetachMemberBar(id, false)
			end
		elseif code == "art_toggle_peer" then
			PartySync.Config.ManualSyncPeers[id] = not PartySync.Config.ManualSyncPeers[id]
			if PartySync.Config.ManualSyncPeers[id] then
				PartySync.VerifiedPeers[id] = true
			end
			PartyWindow.SaveSettings()
		elseif type(code) == "string" and string.match(code, "^art_bar_scale_(%d+)$") then
			local pct = tonumber(string.match(code, "^art_bar_scale_(%d+)$")) or 100
			if PartySync.Config.DetachedBars[id] then
				PartySync.Config.DetachedBars[id].scale = Clamp(pct / 100.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
				PartyWindow.SaveSettings()
				PartyWindow.ReflowDock()
			end
		end
	end

	local function openPureLuaFallback()
		ContextMenu.CleanUp()
		for _, entry in ipairs(sub) do
			ContextMenu.CreateLuaContextMenuItemWithString(entry.str, entry.flags, entry.returnCode, entry.param, false)
		end
		ContextMenu.ActivateLuaContextMenu(handleArtAction)
	end

	if ContextMenu.RequestServerContextMenu and (mobileId == GetPlayerId() or (IsMobile and IsMobile(mobileId))) then
		ContextMenu.RequestServerContextMenu(mobileId, extraItem, handleArtAction, openPureLuaFallback)
	else
		openPureLuaFallback()
	end
end

function PartyHealthBar.OnMouseOver()
	local mid, barWin = ResolveBarMobileFromActive()
	if barWin and DoesWindowNameExist(barWin .. "HoverOverlay") then
		WindowSetAlpha(barWin .. "HoverOverlay", 0.14)
	end
	if mid > 0 and ItemProperties and ItemProperties.SetActiveItem then
		local itemData = {
			windowName = barWin or SystemData.ActiveWindow.name,
			itemId     = mid,
			itemType   = WindowData.ItemProperties.TYPE_ITEM,
		}
		ItemProperties.SetActiveItem(itemData)
	end
end

function PartyHealthBar.OnMouseOverEnd()
	local _, barWin = ResolveBarMobileFromActive()
	if barWin and DoesWindowNameExist(barWin .. "HoverOverlay") then
		WindowSetAlpha(barWin .. "HoverOverlay", 0.0)
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

function PartyHealthBar.OnMouseWheel(x, y, delta)
	local mid = ResolveBarMobileFromActive()
	if mid <= 0 or PartySync.Config.DockLocked then return end
	local step = ((tonumber(delta) or 0) > 0) and 0.05 or -0.05
	if PartyWindow.IsMemberDetached(mid) then
		local info = PartySync.Config.DetachedBars[mid]
		if info then
			info.scale = Clamp((tonumber(info.scale) or 1.0) + step, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
			PartyWindow.SaveSettings()
			PartyWindow.ReflowDock()
		end
	else
		PartyWindow.SetDockScale(PartySync.Config.DockScale + step)
	end
end

function PartyHealthBar.OnDetachedResizeBegin()
	if PartySync.Config.DockLocked then return end
	local mid, barWin = ResolveBarMobileFromActive()
	if mid <= 0 or not PartyWindow.IsMemberDetached(mid) then return end
	local info = PartySync.Config.DetachedBars[mid]
	PartyWindow.DetachedResizing = {
		mobileId   = mid,
		barWin     = barWin,
		startX     = SystemData.MousePosition.x,
		startY     = SystemData.MousePosition.y,
		startScale = (info and tonumber(info.scale)) or 1.0,
	}
end

function PartyHealthBar.OnDetachedResizeHover()
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("ドラッグまたはマウスホイールで個別バー拡大縮小 (65%〜150%)"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

-- Quick-Cast Red / Green / Blue Buttons
local function CastQuickSlot(slotColor)
	local mid = ResolveBarMobileFromActive()
	if mid <= 0 or PartyHealthBar.windowDisabled[mid] then return end
	local spellId = PartyHealthBar.GetAssignedSpellId(slotColor)
	if spellId > 0 and UserActionCastSpellOnId then
		UserActionCastSpellOnId(spellId, mid)
	end
end

function PartyHealthBar.RedButton_OnLButtonUp()   CastQuickSlot("red")   end
function PartyHealthBar.GreenButton_OnLButtonUp() CastQuickSlot("green") end
function PartyHealthBar.BlueButton_OnLButtonUp()  CastQuickSlot("blue")  end

local function ShowQuickButtonTooltip(slotColor, labelPrefix)
	if not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
	local spellId = PartyHealthBar.GetAssignedSpellId(slotColor)
	local sName   = GetSpellDisplayName(spellId)
	Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W(labelPrefix .. ": " .. sName .. "\n左クリック: 即時詠唱 | 右クリック: 割当呪文を変更"))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function PartyHealthBar.RedButton_OnMouseOver()   ShowQuickButtonTooltip("red",   "赤ボタン呪文") end
function PartyHealthBar.GreenButton_OnMouseOver() ShowQuickButtonTooltip("green", "緑ボタン呪文") end
function PartyHealthBar.BlueButton_OnMouseOver()  ShowQuickButtonTooltip("blue",  "青ボタン呪文") end

function PartyHealthBar.QuickSpell_OnRButtonUp()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	local active = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name or ""
	local slotColor = "red"
	if string.find(active, "GreenButton") then slotColor = "green"
	elseif string.find(active, "BlueButton") then slotColor = "blue" end

	local curId = PartyHealthBar.GetAssignedSpellId(slotColor)
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(W("自動 (魔法/騎士道スキル連動)"), 0, 0, slotColor, PartySync.Config.QuickSpells[slotColor] == 0)
	for _, entry in ipairs(QUICK_SPELL_MENU_CHOICES) do
		local mark = (curId == entry.spellId and PartySync.Config.QuickSpells[slotColor] == entry.spellId) and "✓ " or "　"
		ContextMenu.CreateLuaContextMenuItemWithString(W(mark .. entry.label), 0, entry.spellId, slotColor, false)
	end
	ContextMenu.ActivateLuaContextMenu(function(spellCode, colorKey)
		if PartySync.Config.QuickSpells and colorKey then
			PartySync.Config.QuickSpells[colorKey] = tonumber(spellCode) or 0
			PartyWindow.SaveSettings()
		end
	end)
end

-- Caller Mark, Leader Crown, Gem Button & Lower Target Strip Clicks
function PartyHealthBar.OnCallerMarkClick()
	local mid = ResolveBarMobileFromActive()
	if mid > 0 then
		PartySync.ToggleCallerMark(mid)
	end
end

function PartyHealthBar.OnCallerMarkMouseOver()
	local mid = ResolveBarMobileFromActive()
	local on  = (mid > 0 and PartySync.Config.CallerMarks[mid] == true)
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("注視リーダー (Target Caller) マーク: " .. (on and "[ON]" or "[OFF]") .. "\nクリックでこのメンバーをターゲット共有の注視対象に指定/解除します\n（複数メンバー同時指定も可能）"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function PartyHealthBar.CrownMouseOver()
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("パーティリーダー (Party Leader)"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function PartyHealthBar.OnGemButtonClick()
	local mid = ResolveBarMobileFromActive()
	if mid <= 0 then return end
	if PartyWindow.IsMemberDetached(mid) then
		PartyWindow.RedockMemberBar(mid)
	else
		PartyWindow.DetachMemberBar(mid, false)
	end
end

function PartyHealthBar.OnGemButtonMouseOver()
	local mid = ResolveBarMobileFromActive()
	local isDetached = (mid > 0 and PartyWindow.IsMemberDetached(mid))
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		local txt = isDetached
			and "クリックでこのバーをパーティドックへ回収します"
			or "クリックでこのバーをドックから引き抜き、独立配置します"
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W(txt))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function PartyHealthBar.OnTargetStripClick()
	local mid = ResolveBarMobileFromActive()
	if mid <= 0 then return end
	local tgt = PartySync.GetMemberEffectiveTarget(mid)
	if tgt and tgt.enemyId and tgt.enemyId > 0 then
		PartySync.RequestAssist(tgt.enemyId, true)
	end
end

function PartyHealthBar.OnTargetStripRClick()
	local mid = ResolveBarMobileFromActive()
	if mid > 0 then
		PartySync.ToggleCallerMark(mid)
	end
end

function PartyHealthBar.OnTargetStripMouseOver()
	local mid = ResolveBarMobileFromActive()
	local tgt = (mid > 0) and PartySync.GetMemberEffectiveTarget(mid) or nil
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		if tgt and tgt.enemyId and tgt.enemyId > 0 then
			Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("共有敵ターゲット: " .. tostring(tgt.name or "Enemy") .. "\n左クリック: 即座に同じ敵へアシスト照準\n右クリック: このメンバーの注視マークON/OFF"))
		else
			Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("現在保持中の敵ターゲットなし\n（味方ヒール等で枠が縮んだりズレたりしない固定高ストリップ）\n右クリック: 注視マークON/OFF"))
		end
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

----------------------------------------------------------------
-- 9. Dock Commands & Context Menu (/add, Self Loot, /quit, Layout)
----------------------------------------------------------------
function PartyWindow.InviteMemberCommand()
	if SendChat then
		pcall(SendChat, L"/party", L"/add")
	end
end

PartyWindow._SilentLootToggleExpire = 0

local function IsPartyLootMenuItem(item)
	if type(item) ~= "table" then return false end
	local tid = tonumber(item.tid) or 0
	-- Standard UO Cliloc TIDs for "Allow Party to Loot" / "Prevent Party from Looting"
	if tid == 3006154 or tid == 3006155 or tid == 1151948 or tid == 1151949 then
		return true
	end
	if ContextMenu and ContextMenu.ResolveEntryText then
		local txt = string.lower(S(ContextMenu.ResolveEntryText(item) or L""))
		if (string.find(txt, "party", 1, true) and string.find(txt, "loot", 1, true))
			or (string.find(txt, "パーティ", 1, true) and (string.find(txt, "ルート", 1, true) or string.find(txt, "戦利品", 1, true))) then
			return true
		end
	end
	return false
end

function PartyWindow.InstallSilentLootToggleHook()
	if PartyWindow._LootHookInstalled or not ContextMenu or type(ContextMenu.Show) ~= "function" then
		return
	end
	local origShow = ContextMenu.Show
	ContextMenu.Show = function(...)
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		if PartyWindow._SilentLootToggleExpire > 0 and now <= PartyWindow._SilentLootToggleExpire then
			local pid = GetPlayerId()
			local cm  = WindowData and WindowData.ContextMenu
			if not ContextMenu.IsLuaDriven and cm and tonumber(cm.objectId) == pid and type(cm.menuItems) == "table" then
				for i = 1, #cm.menuItems do
					local entry = cm.menuItems[i]
					if IsPartyLootMenuItem(entry) and entry.returnCode ~= nil then
						PartyWindow._SilentLootToggleExpire = 0
						cm.returnCode = entry.returnCode
						BroadcastEvent(SystemData.Events.CONTEXT_MENU_SELECTED)
						WindowSetShowing("ContextMenu", false)
						if WindowData.PartyMember then
							WindowData.PartyMember.amLootable = not (WindowData.PartyMember.amLootable == true)
						end
						PartyWindow.ApplyDockVisualState()
						return
					end
				end
			end
			PartyWindow._SilentLootToggleExpire = 0
		end
		return origShow(...)
	end
	PartyWindow._LootHookInstalled = true
end

function PartyWindow.ToggleSelfLootPermission()
	local pid = GetPlayerId()
	if pid <= 0 then return end
	if GetPartyCount() > 0 and RequestContextMenu then
		PartyWindow.InstallSilentLootToggleHook()
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		PartyWindow._SilentLootToggleExpire = now + 1.25
		if ContextMenu then
			ContextMenu.IsLuaDriven = false
			ContextMenu.PendingAppended = nil
			if WindowData and WindowData.ContextMenu then
				WindowData.ContextMenu.hideMenu = 0
				WindowData.ContextMenu.objectId = pid
			end
		end
		RequestContextMenu(pid)
	elseif ContextMenu and ContextMenu.RequestServerContextMenu then
		ContextMenu.RequestServerContextMenu(pid)
	end
end

function PartyWindow.LeavePartyWithConfirm()
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if now <= PartyWindow.QuitConfirmUntil then
		PartyWindow.QuitConfirmUntil = 0
		if SendChat then
			pcall(SendChat, L"/party", L"/quit")
		end
		return
	end
	PartyWindow.QuitConfirmUntil = now + 5.0
	if DialogManager and DialogManager.MakeTwoButtonDialog then
		DialogManager.MakeTwoButtonDialog(
			W("本当に現在のパーティから脱退 (/quit) しますか？"),
			W("脱退する"),
			function()
				PartyWindow.QuitConfirmUntil = 0
				if SendChat then pcall(SendChat, L"/party", L"/quit") end
			end,
			W("キャンセル"),
			function() PartyWindow.QuitConfirmUntil = 0 end
		)
	elseif PrintWStringToChatWindow then
		pcall(PrintWStringToChatWindow, W("[Artemis] パーティを脱退するには5秒以内にもう一度 [パーティ脱退] を選択してください。"), SystemData.ChatLogFilters.SYSTEM)
	end
end

function PartyWindow.OpenDockContextMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	local cfg = PartySync.Config
	ContextMenu.CleanUp()

	ContextMenu.CreateLuaContextMenuItemWithString(W("＋ メンバーを招待 (/add)"), 0, "dock_add", 0, false)
	local lootOn = (WindowData and WindowData.PartyMember and WindowData.PartyMember.amLootable == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W("戦利品回収許可切替: 現在 [" .. (lootOn and "許可" or "不可") .. "]"), 0, "dock_loot", 0, false)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("並びレイアウト: " .. ((cfg.DockColumns == 2) and "[2列折り返し (5×2)] ➔ 1列へ" or "[1列縦並び] ➔ 2列 (5×2) へ")),
		0, "dock_cols", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("下段ターゲット帯: " .. ((cfg.LowerStripMode == 0) and "[全員常時表示]" or "[注視マーク＆引き抜きのみ]")),
		0, "dock_strip_mode", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((cfg.ShowFocusHUD and "✓ " or "　") .. "戦術フォーカスHUD (Focus HUD) を表示"),
		0, "dock_focus_hud", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((cfg.FieldArrowEnabled and "✓ " or "　") .. "フィールド画面ターゲット矢印を表示"),
		0, "dock_field_arrow", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(W("⤺ 引き抜きバーをすべてドックに回収"), 0, "dock_return_all", 0, false)

	-- Scale Submenu (6th arg = subMenu table per ContextMenuBridge.lua)
	local scaleSub = {}
	for _, pct in ipairs({ 65, 75, 85, 100, 115, 130, 150 }) do
		local curPct = math.floor(cfg.DockScale * 100 + 0.5)
		scaleSub[#scaleSub + 1] = {
			str        = W(((curPct == pct) and "✓ " or "　") .. tostring(pct) .. "%"),
			flags      = 0,
			returnCode = "dock_scale_" .. tostring(pct),
		}
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("ドック＆収納バー拡大率"), 0, "dock_scale_root", 0, false, scaleSub)

	-- Invite Mode Submenu
	local invSub = {
		{ str = W(((cfg.InviteMode == 1) and "✓ " or "　") .. "① 通常受付 (小型トースト)"), flags = 0, returnCode = "inv_1" },
		{ str = W(((cfg.InviteMode == 2) and "✓ " or "　") .. "② 戦闘中のみ自動拒否"),       flags = 0, returnCode = "inv_2" },
		{ str = W(((cfg.InviteMode == 3) and "✓ " or "　") .. "③ 完全ブロック (0ms無表示破棄)"), flags = 0, returnCode = "inv_3" },
		{ str = W((cfg.BlockIgnoredChat and "✓ " or "　") .. "④ Ignore/個別ブロックリスト自動拒否"), flags = 0, returnCode = "inv_ign" },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("PT招待受付・迷惑勧誘ブロック設定"), 0, "inv_root", 0, false, invSub)

	-- 16-Color Frame Palette Submenu
	local colSub = {}
	for idx, pal in ipairs(PartyWindow.DOCK_FRAME_PALETTE) do
		colSub[#colSub + 1] = {
			str         = W(((cfg.DockBorderColorIdx == idx) and "✓ " or "　") .. pal.name),
			flags       = 0,
			returnCode  = "dock_pal_" .. tostring(idx),
			swatchColor = { r = pal.r, g = pal.g, b = pal.b },
		}
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("ドック外枠カラー変更 (16色)"), 0, "dock_pal_root", 0, false, colSub)

	ContextMenu.CreateLuaContextMenuItemWithString(W("Artemisメンバー同期を再確認"), 0, "dock_resync", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("パーティ / ターゲット共有の詳細設定を開く"), 0, "dock_open_settings", 0, false)

	if GetPartyCount() > 0 then
		ContextMenu.CreateLuaContextMenuItemWithString(W("✕ パーティを脱退 (/quit)"), 0, "dock_quit", 0, false)
	end

	ContextMenu.ActivateLuaContextMenu(function(code)
		if code == "dock_add" then
			PartyWindow.InviteMemberCommand()
		elseif code == "dock_loot" then
			PartyWindow.ToggleSelfLootPermission()
		elseif code == "dock_cols" then
			cfg.DockColumns = (cfg.DockColumns == 2) and 1 or 2
			PartyWindow.SaveSettings()
			PartyWindow.ReflowDock()
		elseif code == "dock_strip_mode" then
			cfg.LowerStripMode = (cfg.LowerStripMode == 0) and 1 or 0
			PartyWindow.SaveSettings()
			PartyWindow.ReflowDock()
		elseif code == "dock_focus_hud" then
			cfg.ShowFocusHUD = not cfg.ShowFocusHUD
			PartyWindow.SaveSettings()
			TacticalFocusHUD.Refresh()
		elseif code == "dock_field_arrow" then
			cfg.FieldArrowEnabled = not cfg.FieldArrowEnabled
			PartyWindow.SaveSettings()
			PartySync.UpdateFieldArrows()
			TacticalFocusHUD.Refresh()
		elseif code == "dock_return_all" then
			PartyWindow.ReturnAllMembersToDock()
		elseif code == "dock_resync" then
			PartySync.PingedPeers = {}
			PartySync.SchedulePeerHandshake(true)
		elseif code == "dock_open_settings" then
			if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
				Artemis.SettingsMenu.OpenCategory("PartySync")
			elseif Artemis.SettingsMenu and Artemis.SettingsMenu.Toggle then
				Artemis.SettingsMenu.Toggle()
			end
		elseif code == "dock_quit" then
			PartyWindow.LeavePartyWithConfirm()
		elseif code == "inv_1" or code == "inv_2" or code == "inv_3" then
			cfg.InviteMode = tonumber(string.sub(code, 5)) or 1
			PartyWindow.SaveSettings()
			PartyWindow.ApplyDockVisualState()
		elseif code == "inv_ign" then
			cfg.BlockIgnoredChat = not cfg.BlockIgnoredChat
			PartyWindow.SaveSettings()
		elseif type(code) == "string" and string.match(code, "^dock_scale_(%d+)$") then
			local pct = tonumber(string.match(code, "^dock_scale_(%d+)$")) or 100
			PartyWindow.SetDockScale(pct / 100.0)
		elseif type(code) == "string" and string.match(code, "^dock_pal_(%d+)$") then
			local idx = tonumber(string.match(code, "^dock_pal_(%d+)$")) or 1
			cfg.DockBorderColorIdx = Clamp(idx, 1, #PartyWindow.DOCK_FRAME_PALETTE)
			PartyWindow.SaveSettings()
			PartyWindow.ApplyDockVisualState()
			PartyWindow.ReflowDock()
		end
	end)
end

----------------------------------------------------------------
-- 10. Silent @ART: Protocol, Targeted /t<slot> Sync & Triggers
----------------------------------------------------------------
function PartySync.ToggleCallerMark(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	if PartySync.Config.CallerMarks[mobileId] then
		PartySync.Config.CallerMarks[mobileId] = nil
	else
		PartySync.Config.CallerMarks[mobileId] = true
	end
	PartyWindow.SaveSettings()
	local slotIdx = PartyWindow.MobileSlotIdx[mobileId]
	if slotIdx then
		PartyHealthBar.RefreshSlot(slotIdx)
	end
	PartyWindow.ReflowDock()
end

function PartySync.IsTrustedCaller(mobileId)
	local mode = PartySync.Config.AutoAssistMode
	if mode == 3 then return true end
	if mode == 2 then return mobileId == GetPartyLeaderId() end
	if mode == 1 then
		return (PartySync.Config.CallerMarks[mobileId] == true)
	end
	return (PartySync.Config.CallerMarks[mobileId] == true) or (mobileId == GetPartyLeaderId())
end

function PartySync.GetMemberEffectiveTarget(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return nil end
	if mobileId == GetPlayerId() then
		local eid = (PartySync.SelfPinnedId > 0) and PartySync.SelfPinnedId or PartySync.SelfEnemyId
		if eid > 0 then
			local nm = PartyWindow.GetMobileNameStr(eid)
			local pct = PartyWindow.GetMobileHpPct(eid) or 100
			return { enemyId = eid, name = nm, hpPct = pct }
		end
		return nil
	end
	return PartySync.MemberTargets[mobileId]
end

function PartySync.ClearMemberEnemyIfDead(mobileId, enemyId)
	if mobileId == GetPlayerId() then
		if PartySync.SelfEnemyId == enemyId then PartySync.SelfEnemyId = 0 end
		if PartySync.SelfPinnedId == enemyId then PartySync.SelfPinnedId = 0 end
	else
		local t = PartySync.MemberTargets[mobileId]
		if t and t.enemyId == enemyId then
			PartySync.MemberTargets[mobileId] = nil
		end
	end
	if PartySync.SharedFocus and PartySync.SharedFocus.enemyId == enemyId then
		PartySync.SharedFocus = nil
	end
end

local function TruncateUTF8Safe(str, maxBytes)
	if #str <= maxBytes then return str end
	local cut = maxBytes
	-- Rewind over UTF-8 continuation bytes (10xxxxxx = 128..191)
	while cut > 0 do
		local b = string.byte(str, cut)
		if not b or b < 128 or b >= 192 then
			break
		end
		cut = cut - 1
	end
	if cut <= 0 then
		return ""
	end
	local lead = string.byte(str, cut)
	local seqLen = 1
	if lead >= 240 then seqLen = 4
	elseif lead >= 224 then seqLen = 3
	elseif lead >= 192 then seqLen = 2 end
	if (cut + seqLen - 1) > maxBytes then
		cut = cut - 1
	end
	if cut <= 0 then return "" end
	return string.sub(str, 1, cut)
end

local function SanitizeProtocolText(str)
	str = TrimString(tostring(str or ""))
	str = string.gsub(str, "[:|\r\n]", " ")
	if #str > 28 then
		str = TruncateUTF8Safe(str, 28)
	end
	return str
end

local function SendTargetedTellToSlot(slotIdx, payload)
	if not SendChat or slotIdx < 1 or slotIdx > 10 then return end
	pcall(SendChat, L"/party", W("/t" .. tostring(slotIdx) .. " " .. payload))
end

function PartySync.BroadcastArtPacket(payload, sendToUnverifiedPing)
	local mode = PartySync.Config.SyncPeerMode
	if mode == 0 then return end
	local myId = GetPlayerId()
	local count = GetPartyCount()
	for i = 1, count do
		local mid = PartyWindow.SlotMobileId[i] or 0
		if mid > 0 and mid ~= myId then
			if sendToUnverifiedPing then
				if not PartySync.VerifiedPeers[mid] and not PartySync.PingedPeers[mid] then
					PartySync.PingedPeers[mid] = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
					SendTargetedTellToSlot(i, payload)
				end
			else
				local allowed = false
				if mode == 1 then
					allowed = (PartySync.VerifiedPeers[mid] == true) or (PartySync.Config.ManualSyncPeers[mid] == true)
				elseif mode == 2 then
					allowed = (PartySync.Config.ManualSyncPeers[mid] == true) or (PartySync.VerifiedPeers[mid] == true)
				end
				if allowed then
					SendTargetedTellToSlot(i, payload)
				end
			end
		end
	end
end

function PartySync.SchedulePeerHandshake(forceNow)
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	PartySync.PendingHandshakeAt = forceNow and (now + 0.1) or (now + 1.2)
end

local function ResolveSenderMemberId(chatTextStr)
	-- UO party chat/tell prefixes sender name in brackets or before colon: e.g. "[Alice]: @ART:..." or "[Party][Alice]: @ART:..."
	local count = GetPartyCount()
	local myId  = GetPlayerId()
	for i = 1, count do
		local mid = PartyWindow.SlotMobileId[i] or 0
		if mid > 0 and mid ~= myId then
			local mName = PartyWindow.GetMobileNameStr(mid)
			if mName ~= "" and string.find(chatTextStr, mName, 1, true) then
				return mid, i, mName
			end
		end
	end
	return 0, 0, ""
end

function PartySync.HandleIncomingArtLine(fullLineStr)
	local tagStart = string.find(fullLineStr, "@ART:", 1, true)
	if not tagStart then return false end

	local packet = TrimString(string.sub(fullLineStr, tagStart + 5))
	local senderId, senderSlot, senderName = ResolveSenderMemberId(string.sub(fullLineStr, 1, tagStart - 1))

	if senderId > 0 then
		PartySync.VerifiedPeers[senderId] = true
	end

	local cmd, rest = string.match(packet, "^([A-Z]+):?(.*)$")
	if not cmd then return true end

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0

	if cmd == "PING" then
		if senderSlot > 0 then
			SendTargetedTellToSlot(senderSlot, "@ART:PONG:" .. tostring(GetPlayerId()))
		end
		return true
	elseif cmd == "PONG" then
		local peerId = tonumber(rest) or senderId
		if peerId > 0 then
			PartySync.VerifiedPeers[peerId] = true
		end
		return true
	elseif cmd == "CLR" then
		if senderId > 0 then
			PartySync.MemberTargets[senderId] = nil
			local sIdx = PartyWindow.MobileSlotIdx[senderId]
			if sIdx then PartyHealthBar.RefreshSlot(sIdx) end
		end
		return true
	elseif cmd == "TGT" or cmd == "CALL" then
		-- Format: <enemyId>:<hpPct>:<wx>:<wy>:<reason>:<enemyName>
		local eIdS, hpS, wxS, wyS, reason, eName = string.match(rest, "^(%d+):(%d+):(%-?%d+):(%-?%d+):([^:]*):(.*)$")
		if not eIdS then
			eIdS, hpS, wxS, wyS, eName = string.match(rest, "^(%d+):(%d+):(%-?%d+):(%-?%d+):(.*)$")
			reason = (cmd == "CALL") and "CALL" or "TGT"
		end
		local enemyId = tonumber(eIdS) or 0
		if enemyId > 0 and senderId > 0 then
			local hpPct = Clamp(tonumber(hpS) or 100, 0, 100)
			local wx    = tonumber(wxS) or 0
			local wy    = tonumber(wyS) or 0
			local cleanName = TrimString(eName or "")
			if cleanName == "" then cleanName = PartyWindow.GetMobileNameStr(enemyId) end
			if cleanName == "" then cleanName = "Target #" .. tostring(enemyId) end

			local isCall = (cmd == "CALL")
			PartySync.MemberTargets[senderId] = {
				enemyId   = enemyId,
				name      = cleanName,
				hpPct     = hpPct,
				wx        = wx,
				wy        = wy,
				updatedAt = now,
				isCall    = isCall,
				reason    = reason or "",
			}
			PartyWindow.EnsureMobileRegistered(enemyId)

			local sIdx = PartyWindow.MobileSlotIdx[senderId]
			if sIdx then PartyHealthBar.RefreshSlot(sIdx) end

			-- Update SharedFocus if explicit CALL, or if sender is marked Watch-Leader / Leader
			local hasCallersMarked = (next(PartySync.Config.CallerMarks) ~= nil)
			local acceptForShared  = isCall
				or (PartySync.Config.CallerMarks[senderId] == true)
				or ((not hasCallersMarked) and senderId == GetPartyLeaderId())

			if acceptForShared then
				PartySync.SharedFocus = {
					enemyId    = enemyId,
					name       = cleanName,
					hpPct      = hpPct,
					wx         = wx,
					wy         = wy,
					callerId   = senderId,
					callerName = (senderName ~= "") and senderName or PartyWindow.GetMobileNameStr(senderId),
					updatedAt  = now,
					reason     = reason or "",
				}
				TacticalFocusHUD.Refresh()
				PartySync.UpdateFieldArrows()
			end

			-- Evaluate Auto-Assist Receiver
			PartySync.EvaluateAutoAssist(senderId, enemyId, isCall)
		end
		return true
	end

	return true
end

-- Wrap ChatWindow.SyncLogEntries without touching UO_ChatWindow/Source/ChatWindow.lua (Rule 6!)
function PartySync.InstallChatInterceptor()
	if not ChatWindow or type(ChatWindow.SyncLogEntries) ~= "function" or ChatWindow._ArtemisPartyWrapped then
		return
	end
	local origSync = ChatWindow.SyncLogEntries
	ChatWindow._ArtemisPartyWrapped = true

	ChatWindow.SyncLogEntries = function(...)
		local prevLen = (ChatWindow.LogEntries and #ChatWindow.LogEntries) or 0
		local changed = origSync(...)
		if not ChatWindow.LogEntries or #ChatWindow.LogEntries == 0 then
			return changed
		end
		local removedAny = false
		for i = #ChatWindow.LogEntries, 1, -1 do
			local entry = ChatWindow.LogEntries[i]
			if entry and entry.text then
				local s = S(entry.text)
				if string.find(s, "@ART:", 1, true) then
					if not entry._artParsed then
						entry._artParsed = true
						PartySync.HandleIncomingArtLine(s)
					end
					table.remove(ChatWindow.LogEntries, i)
					removedAny = true
				end
			end
		end
		local totalChat = TextLogGetNumEntries and TextLogGetNumEntries("Chat") or 0
		if totalChat > PartySync.LastScannedChatIdx then
			PartySync.LastScannedChatIdx = totalChat
		end
		if removedAny and #ChatWindow.LogEntries == prevLen then
			return false
		end
		return changed
	end
end

-- Fallback scanner when ChatWindow is closed/hidden
function PartySync.PollTextLogIfNeeded()
	if not TextLogGetNumEntries or not TextLogGetEntry then return end
	local total = tonumber(TextLogGetNumEntries("Chat")) or 0
	if total <= 0 then
		PartySync.LastScannedChatIdx = 0
		return
	end
	if PartySync.LastScannedChatIdx <= 0 then
		PartySync.LastScannedChatIdx = total
		return
	end
	if total > PartySync.LastScannedChatIdx then
		local startIdx = math.max(PartySync.LastScannedChatIdx, total - 12)
		for idx = startIdx, total - 1 do
			local _, _, textW = TextLogGetEntry("Chat", idx)
			if textW then
				local s = S(textW)
				if string.find(s, "@ART:", 1, true) then
					PartySync.HandleIncomingArtLine(s)
				end
			end
		end
		PartySync.LastScannedChatIdx = total
	elseif total < PartySync.LastScannedChatIdx then
		PartySync.LastScannedChatIdx = total
	end
end

----------------------------------------------------------------
-- 11. Outgoing Target Sync, Auto-Call Triggers & Auto-Assist Guard
----------------------------------------------------------------
function PartySync.TransmitSelfTarget(enemyId, isExplicitCall, reasonStr)
	enemyId = tonumber(enemyId) or 0
	if enemyId <= 0 then return end

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local eName = PartyWindow.GetMobileNameStr(enemyId)
	if eName == "" then eName = "Enemy" end
	local hpPct, isDead = PartyWindow.GetMobileHpPct(enemyId)
	if isDead then return end
	hpPct = hpPct or 100
	local hpBucket = math.floor(hpPct / 10)

	if not isExplicitCall then
		if not PartySync.Config.SendPassiveTarget then return end
		if enemyId == PartySync.LastSentEnemyId and hpBucket == PartySync.LastSentHpBucket then
			return
		end
		if (now - PartySync.LastSentAt) < 1.50 then
			return
		end
	else
		if (now - PartySync.LastCallAt) < 0.75 and enemyId == PartySync.LastSentEnemyId then
			return
		end
		PartySync.LastCallAt = now
	end

	PartySync.LastSentEnemyId  = enemyId
	PartySync.LastSentHpBucket = hpBucket
	PartySync.LastSentAt       = now

	local px = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.x)) or 0
	local py = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.y)) or 0
	local cmd = isExplicitCall and "CALL" or "TGT"
	local rTag = SanitizeProtocolText(reasonStr or (isExplicitCall and "Manual" or "Auto"))
	local safeName = SanitizeProtocolText(eName)

	if GetPartyCount() > 0 then
		local payload = string.format("@ART:%s:%d:%d:%d:%d:%s:%s", cmd, enemyId, hpPct, px, py, rTag, safeName)
		PartySync.BroadcastArtPacket(payload, false)

		if isExplicitCall and PartySync.Config.PublicPartyCall and SendChat then
			local reasonPrefix = (reasonStr and reasonStr ~= "" and reasonStr ~= "Manual") and ("[" .. reasonStr .. "] ") or ""
			local pubMsg = string.format("[Target] %s%s (HP %d%%)", reasonPrefix, eName, hpPct)
			pcall(SendChat, L"/party", W(pubMsg))
		end
	end

	if isExplicitCall then
		PartySync.SharedFocus = {
			enemyId    = enemyId,
			name       = eName,
			hpPct      = hpPct,
			wx         = px,
			wy         = py,
			callerId   = GetPlayerId(),
			callerName = PartyWindow.GetMobileNameStr(GetPlayerId()),
			updatedAt  = now,
			reason     = rTag,
		}
		TacticalFocusHUD.Refresh()
		PartySync.UpdateFieldArrows()
	end
end

function PartySync.CallCurrentTarget(reasonStr)
	local eid = (PartySync.SelfPinnedId > 0 and IsMobile and IsMobile(PartySync.SelfPinnedId))
		and PartySync.SelfPinnedId
		or PartySync.SelfEnemyId
	if eid <= 0 then
		local curTgt = (TargetWindow and tonumber(TargetWindow.TargetId)) or (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
		if PartySync.IsEnemyCandidate(curTgt, true) then
			eid = curTgt
			PartySync.SelfEnemyId = curTgt
		end
	end
	if eid <= 0 then return false end
	PartySync.TransmitSelfTarget(eid, true, reasonStr or "Manual")
	local mySlot = PartyWindow.MobileSlotIdx[GetPlayerId()]
	if mySlot then PartyHealthBar.RefreshSlot(mySlot) end
	TacticalFocusHUD.Refresh()
	return true
end

-- Anti-Misfire Cursor Guard before SmartTarget.ApplyTarget!
function PartySync.RequestAssist(enemyId, isManualClick)
	enemyId = tonumber(enemyId) or 0
	if enemyId <= 0 or enemyId == GetPlayerId() then return false end
	if HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(enemyId) then
		return false
	end
	if IsMobile and not IsMobile(enemyId) then
		return false
	end

	-- Guard: NEVER consume an active beneficial/spell target cursor automatically!
	local cursorBusy = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	if cursorBusy and not isManualClick then
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		PartySync.PendingAssistId     = enemyId
		PartySync.PendingAssistExpire = now + 4.5
		return false
	end

	PartySync.PendingAssistId = 0
	PartySync.SelfEnemyId     = enemyId
	PartyWindow.EnsureMobileRegistered(enemyId)

	if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.ApplyTarget then
		Artemis.SmartTarget.ApplyTarget(enemyId)
	elseif HandleSingleLeftClkTarget then
		HandleSingleLeftClkTarget(enemyId)
	end
	TacticalFocusHUD.Refresh()
	PartySync.UpdateFieldArrows()
	return true
end

function PartySync.EvaluateAutoAssist(senderId, enemyId, isCall)
	local mode = PartySync.Config.AutoAssistMode
	if mode <= 0 or senderId == GetPlayerId() then return end
	if PartySync.Config.AutoAssistOnCallOnly and not isCall then
		return
	end
	if not PartySync.IsTrustedCaller(senderId) then
		return
	end
	local curTgt = (TargetWindow and tonumber(TargetWindow.TargetId)) or 0
	if curTgt == enemyId then return end
	PartySync.RequestAssist(enemyId, false)
end

-- Specific-Attack Trigger Hooks (Honor, Discordance, Weapon SPM, Offensive/Debuff Spells)
function PartySync.InstallAttackTriggerHooks()
	if PartySync._HooksInstalled then return end
	PartySync._HooksInstalled = true

	-- 1. Honor Virtue Hook
	local prevHonorConfirm = Interface and Interface.HonorMobileConfirm
	if Interface then
		Interface.HonorMobileConfirm = function(mobileId, ...)
			if type(prevHonorConfirm) == "function" then
				pcall(prevHonorConfirm, mobileId, ...)
			end
			if PartySync.Config.TrigHonor and PartySync.IsEnemyCandidate(mobileId, true) then
				PartySync.SelfEnemyId = tonumber(mobileId)
				PartySync.CallCurrentTarget("Honor")
			end
		end
	end

	if type(UserActionUseVirtue) == "function" then
		local origVirtue = UserActionUseVirtue
		UserActionUseVirtue = function(virtueId, ...)
			local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			if tonumber(virtueId) == 1 and PartySync.Config.TrigHonor then -- 1 = Honor
				PartySync.PendingVirtueTrig = { reason = "Honor", expireAt = now + 5.0 }
			end
			return origVirtue(virtueId, ...)
		end
	end

	-- 2. Discordance Skill Hook (Skill 15 / 16)
	if type(UserActionUseSkill) == "function" then
		local origSkill = UserActionUseSkill
		UserActionUseSkill = function(skillId, ...)
			local sid = tonumber(skillId) or -1
			if (sid == 15 or sid == 16) and PartySync.Config.TrigDiscordance then
				local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
				PartySync.PendingSkillTrig = { reason = "不調和", expireAt = now + 6.0 }
			end
			return origSkill(skillId, ...)
		end
	end

	-- 3. Direct Spell Cast Hook (UserActionCastSpell / UserActionCastSpellOnId)
	local function RecordSpellIfEligible(spellId, targetId)
		spellId = tonumber(spellId) or 0
		if spellId <= 0 or not PartySync.Config.TrigDebuffSpell then return end
		local sName = PartySync.TRIGGER_SPELLS[spellId]
		if not sName then return end
		if PartySync.Config.SpellTriggerScope == 1 and not PartySync.DEBUFF_ONLY_SPELLS[spellId] then
			return
		end
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		if targetId and PartySync.IsEnemyCandidate(targetId, true) then
			PartySync.SelfEnemyId = tonumber(targetId)
			PartySync.TransmitSelfTarget(tonumber(targetId), true, sName)
		else
			PartySync.PendingSpellTrig = { spellId = spellId, reason = sName, expireAt = now + 6.0 }
		end
	end

	if type(UserActionCastSpellOnId) == "function" then
		local origCastOnId = UserActionCastSpellOnId
		UserActionCastSpellOnId = function(spellId, targetId, ...)
			RecordSpellIfEligible(spellId, targetId)
			return origCastOnId(spellId, targetId, ...)
		end
	end
	if type(UserActionCastSpell) == "function" then
		local origCast = UserActionCastSpell
		UserActionCastSpell = function(spellId, ...)
			RecordSpellIfEligible(spellId, nil)
			return origCast(spellId, ...)
		end
	end

	-- 4. DamageWindow.Init Hook for Weapon Special Move (SPM) Hit Detection
	if DamageWindow and type(DamageWindow.Init) == "function" and not DamageWindow._ArtemisPartyHooked then
		local origDmgInit = DamageWindow.Init
		DamageWindow._ArtemisPartyHooked = true
		DamageWindow.Init = function(...)
			origDmgInit(...)
			if not PartySync.Config.TrigSpecialMove or not Damage or not Damage.mobileId then
				return
			end
			local hitId = tonumber(Damage.mobileId) or 0
			local amt   = tonumber(Damage.damageNumber) or 0
			local now   = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			local spmArmed = (CharacterAbilities and tonumber(CharacterAbilities.ActiveArmedIndex) and tonumber(CharacterAbilities.ActiveArmedIndex) > 0)
				or ((now - PartySync.LastArmedAt) <= 1.25)
			if amt > 0 and spmArmed and PartySync.IsEnemyCandidate(hitId, false) then
				PartySync.LastArmedAt = -999
				PartySync.SelfEnemyId = hitId
				PartySync.TransmitSelfTarget(hitId, true, "SPM")
			end
		end
	end
end

----------------------------------------------------------------
-- 12. TacticalFocusHUD (Self Focus + Party Shared Focus Panel)
----------------------------------------------------------------
TacticalFocusHUD.WIN_NAME = "ArtemisTacticalFocusHUD"

function TacticalFocusHUD.Build()
	local UI  = Artemis.UI
	local win = TacticalFocusHUD.WIN_NAME
	if DoesWindowNameExist(win) then return end

	UI.CreateWindow({
		name        = win,
		width       = 264,
		height      = 92,
		point       = "topleft",
		x           = PartySync.Config.FocusHUDX,
		y           = PartySync.Config.FocusHUDY,
		visible     = PartySync.Config.ShowFocusHUD,
		movable     = not PartySync.Config.FocusHUDLocked,
		savePos     = false,
		onLButtonUp = function()
			local sx, sy = WindowGetScreenPosition(win)
			if sx and sy then
				local bs = GetBaseScale()
				PartySync.Config.FocusHUDX = math.floor((sx / bs) + 0.5)
				PartySync.Config.FocusHUDY = math.floor((sy / bs) + 0.5)
				PartyWindow.SaveSettings()
			end
		end,
		onRClick    = function() TacticalFocusHUD.OpenContextMenu() end,
	})

	-- Header Bar (y = 0..24)
	local btnLock = win .. "BtnLock"
	CreateWindowFromTemplate(btnLock, "ArtemisHeaderIconButtonTemplate", win)
	WindowSetDimensions(btnLock, 18, 18)
	WindowClearAnchors(btnLock)
	WindowAddAnchor(btnLock, "topleft", win, "topleft", 4, 3)
	if DoesWindowNameExist(btnLock .. "Label") then WindowSetShowing(btnLock .. "Label", false) end
	if UI and UI.Buttons then
		UI.Buttons[btnLock] = {
			name = btnLock, icon = "ui_icon_pos_unlocked", iconSize = 14, iconSourceSize = 64,
			style = "default", hasCustomBg = true,
			bg = { r = 20, g = 28, b = 42, a = 0.90 }, border = { r = 64, g = 145, b = 215, a = 0.90 },
			hoverBg = { r = 36, g = 54, b = 82, a = 0.98 }, hoverBorder = { r = 110, g = 210, b = 255, a = 1.0 },
			onClick = function()
				PartySync.Config.FocusHUDLocked = not PartySync.Config.FocusHUDLocked
				PartyWindow.SaveSettings()
				TacticalFocusHUD.Refresh()
			end,
		}
	end

	UI.CreateLabel(win, win .. "Title", {
		text = "FOCUS HUD", x = 25, y = 4, width = 88, height = 16,
		fontScale = 0.68, color = { r = 135, g = 210, b = 255 },
	})

	UI.CreateButton(win, win .. "BtnCall", {
		text = "Call", x = 112, y = 3, width = 44, height = 18, fontScale = 0.64, style = "primary",
		tooltip = "現在の敵ターゲットをパーティ共有目標としてコール送信します (Actions.CallPartyTarget)\nドラッグ: ホットバーへ登録",
		onMouseDown = function() PartySync.BeginDragFocusAction(5747) end,
		onClick = function() PartySync.CallCurrentTarget("Manual") end,
	})

	UI.CreateButton(win, win .. "BtnAuto", {
		text = "Auto:OFF", x = 159, y = 3, width = 58, height = 18, fontScale = 0.60, style = "default",
		tooltip = "自動アシスト追従切替 (OFF ➔ 注視者 ➔ リーダー ➔ 全員)\nカーソル待機中（ヒール等）は自動予約され誤爆しません",
		onClick = function()
			PartySync.Config.AutoAssistMode = (PartySync.Config.AutoAssistMode + 1) % 4
			PartyWindow.SaveSettings()
			TacticalFocusHUD.Refresh()
		end,
	})

	UI.CreateButton(win, win .. "BtnArrow", {
		text = "矢印", x = 220, y = 3, width = 40, height = 18, fontScale = 0.62, style = "primary",
		tooltip = "フィールド画面上の3レイヤーターゲット矢印 (頭上・足元リング・画面外追跡) ON/OFF",
		onClick = function()
			PartySync.Config.FieldArrowEnabled = not PartySync.Config.FieldArrowEnabled
			PartyWindow.SaveSettings()
			PartySync.UpdateFieldArrows()
			TacticalFocusHUD.Refresh()
		end,
	})

	-- Row 1: Self Focus (y = 25..56)
	UI.CreateCard(win, win .. "SelfCard", {
		x = 4, y = 25, width = 256, height = 30,
		bg = { r = 14, g = 22, b = 34, a = 0.92 },
		border = { r = 48, g = 92, b = 138, a = 0.85 },
		onClick = function()
			local eid = (PartySync.SelfPinnedId > 0) and PartySync.SelfPinnedId or PartySync.SelfEnemyId
			if eid > 0 then PartySync.RequestAssist(eid, true) end
		end,
	})
	UI.CreateLabel(win .. "SelfCard", win .. "SelfTag", {
		text = "[自分]", x = 5, y = 4, width = 42, height = 15, fontScale = 0.64,
		color = { r = 95, g = 215, b = 255 },
	})
	UI.CreateLabel(win .. "SelfCard", win .. "SelfName", {
		text = "— (敵ターゲットなし)", x = 45, y = 4, width = 132, height = 15, fontScale = 0.66,
		color = { r = 128, g = 142, b = 164 },
	})
	UI.CreateLabel(win .. "SelfCard", win .. "SelfInfo", {
		text = "", x = 176, y = 4, width = 40, height = 15, fontScale = 0.62, align = "right",
		color = { r = 195, g = 220, b = 245 },
	})
	UI.CreateButton(win .. "SelfCard", win .. "BtnPin", {
		text = "固定", x = 219, y = 3, width = 33, height = 18, fontScale = 0.58, style = "default",
		tooltip = "現在の敵ターゲットを [自分 Focus] としてピン留め固定 / 解除します",
		onClick = function()
			if PartySync.SelfPinnedId > 0 then
				PartySync.SelfPinnedId = 0
			elseif PartySync.SelfEnemyId > 0 then
				PartySync.SelfPinnedId = PartySync.SelfEnemyId
			end
			TacticalFocusHUD.Refresh()
			PartySync.UpdateFieldArrows()
		end,
	})
	CreateWindowFromTemplate(win .. "SelfHpFill", "ArtemisOverlayRectTemplate", win .. "SelfCard")
	WindowClearAnchors(win .. "SelfHpFill")
	WindowAddAnchor(win .. "SelfHpFill", "bottomleft", win .. "SelfCard", "bottomleft", 2, -2)
	WindowSetDimensions(win .. "SelfHpFill", 214, 3)
	WindowSetTintColor(win .. "SelfHpFill", 65, 205, 255)
	WindowSetShowing(win .. "SelfHpFill", false)

	-- Row 2: Party Shared Focus (y = 58..88)
	UI.CreateCard(win, win .. "SharedCard", {
		x = 4, y = 58, width = 256, height = 30,
		bg = { r = 22, g = 16, b = 24, a = 0.94 },
		border = { r = 135, g = 75, b = 68, a = 0.88 },
		onClick = function() Actions.TargetPartyFocus() end,
	})
	UI.CreateLabel(win .. "SharedCard", win .. "SharedTag", {
		text = "[PT共有]", x = 5, y = 4, width = 54, height = 15, fontScale = 0.62,
		color = { r = 255, g = 185, b = 95 },
	})
	UI.CreateLabel(win .. "SharedCard", win .. "SharedName", {
		text = "— (共有目標なし)", x = 58, y = 4, width = 122, height = 15, fontScale = 0.66,
		color = { r = 128, g = 142, b = 164 },
	})
	UI.CreateButton(win .. "SharedCard", win .. "BtnSyncAssist", {
		text = "待機", x = 184, y = 3, width = 68, height = 18, fontScale = 0.60, style = "default",
		tooltip = "クリックでPT共有目標へ即座にターゲットを合わせます (Actions.TargetPartyFocus)\nドラッグ: ホットバーへ登録",
		onMouseDown = function() PartySync.BeginDragFocusAction(5748) end,
		onClick = function() Actions.TargetPartyFocus() end,
	})
	CreateWindowFromTemplate(win .. "SharedHpFill", "ArtemisOverlayRectTemplate", win .. "SharedCard")
	WindowClearAnchors(win .. "SharedHpFill")
	WindowAddAnchor(win .. "SharedHpFill", "bottomleft", win .. "SharedCard", "bottomleft", 2, -2)
	WindowSetDimensions(win .. "SharedHpFill", 252, 3)
	WindowSetTintColor(win .. "SharedHpFill", 240, 82, 68)
	WindowSetShowing(win .. "SharedHpFill", false)

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[win] = true
	end
end

function TacticalFocusHUD.Refresh()
	TacticalFocusHUD.Build()
	local win = TacticalFocusHUD.WIN_NAME
	if not DoesWindowNameExist(win) then return end

	local cfg = PartySync.Config
	WindowSetShowing(win, cfg.ShowFocusHUD == true)
	if not cfg.ShowFocusHUD then return end

	local hudEffScale = GetBaseScale() * cfg.FocusHUDScale
	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, hudEffScale, false)
	else
		WindowSetScale(win, hudEffScale)
	end
	local movable = not cfg.FocusHUDLocked
	WindowSetMovable(win, movable)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].movable = movable
	end

	local lockTex = cfg.FocusHUDLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked"
	if DoesWindowNameExist(win .. "BtnLockIcon") then
		DynamicImageSetTexture(win .. "BtnLockIcon", lockTex, 0, 0)
		DynamicImageSetTextureDimensions(win .. "BtnLockIcon", 64, 64)
		WindowSetDimensions(win .. "BtnLockIcon", 14, 14)
	end

	local autoLabels = { [0] = "Auto:OFF", [1] = "Auto:注視", [2] = "Auto:Leader", [3] = "Auto:全員" }
	Artemis.UI.SetButtonStyle(win .. "BtnAuto", (cfg.AutoAssistMode > 0) and "success" or "default", autoLabels[cfg.AutoAssistMode] or "Auto:OFF")
	Artemis.UI.SetButtonStyle(win .. "BtnArrow", cfg.FieldArrowEnabled and "primary" or "default", cfg.FieldArrowEnabled and "矢印:ON" or "矢印:OFF")

	-- Row 1: Self Focus
	local selfId = (cfg.ShowFocusHUD and PartySync.SelfPinnedId > 0) and PartySync.SelfPinnedId or PartySync.SelfEnemyId
	if selfId > 0 then
		local nm = PartyWindow.GetMobileNameStr(selfId)
		if nm == "" then nm = "Target #" .. tostring(selfId) end
		local pct, dead = PartyWindow.GetMobileHpPct(selfId)
		if dead then
			PartySync.ClearMemberEnemyIfDead(GetPlayerId(), selfId)
			selfId = 0
		else
			pct = pct or 100
			local dist = (GetDistanceFromPlayer and IsMobile and IsMobile(selfId)) and tonumber(GetDistanceFromPlayer(selfId)) or nil
			local infoStr = (dist and dist >= 0) and string.format("%dm", dist) or (tostring(pct) .. "%")
			Artemis.UI.SetText(win .. "SelfName", nm)
			LabelSetTextColor(win .. "SelfName", 165, 232, 255)
			Artemis.UI.SetText(win .. "SelfInfo", infoStr)
			local w = math.floor(Clamp(pct / 100.0, 0, 1) * 214 + 0.5)
			WindowSetShowing(win .. "SelfHpFill", w > 0)
			if w > 0 then WindowSetDimensions(win .. "SelfHpFill", w, 3) end
		end
	end
	if selfId <= 0 then
		Artemis.UI.SetText(win .. "SelfName", "— (敵ターゲットなし)")
		LabelSetTextColor(win .. "SelfName", 122, 136, 158)
		Artemis.UI.SetText(win .. "SelfInfo", "")
		WindowSetShowing(win .. "SelfHpFill", false)
	end
	Artemis.UI.SetButtonStyle(win .. "BtnPin", (PartySync.SelfPinnedId > 0) and "warning" or "default", (PartySync.SelfPinnedId > 0) and "固定中" or "固定")

	-- Row 2: Party Shared Focus
	local sf = PartySync.SharedFocus
	if sf and sf.enemyId and sf.enemyId > 0 then
		local liveNm = PartyWindow.GetMobileNameStr(sf.enemyId)
		local nm = (liveNm ~= "") and liveNm or (sf.name or ("Target #" .. tostring(sf.enemyId)))
		local pct, dead = PartyWindow.GetMobilePctOrBroadcast(sf.enemyId, sf)
		if dead then
			PartySync.SharedFocus = nil
			sf = nil
		else
			local curActive = (TargetWindow and tonumber(TargetWindow.TargetId)) or 0
			local isSynced  = (curActive == sf.enemyId) or (selfId == sf.enemyId and curActive == selfId and selfId > 0)
			local dist = (GetDistanceFromPlayer and IsMobile and IsMobile(sf.enemyId)) and tonumber(GetDistanceFromPlayer(sf.enemyId)) or nil
			local disp = (dist and dist >= 0) and string.format("%s (%dm)", nm, dist) or string.format("%s (%d%%)", nm, pct)

			Artemis.UI.SetText(win .. "SharedName", disp)
			if isSynced then
				LabelSetTextColor(win .. "SharedName", 255, 228, 95)
				Artemis.UI.SetButtonStyle(win .. "BtnSyncAssist", "warning", "SYNC!")
				WindowSetTintColor(win .. "SharedHpFill", 255, 212, 65)
			else
				LabelSetTextColor(win .. "SharedName", 255, 175, 138)
				Artemis.UI.SetButtonStyle(win .. "BtnSyncAssist", "danger", "合わせる")
				WindowSetTintColor(win .. "SharedHpFill", 238, 72, 68)
			end
			local w = math.floor(Clamp((tonumber(pct) or 100) / 100.0, 0, 1) * 252 + 0.5)
			WindowSetShowing(win .. "SharedHpFill", w > 0)
			if w > 0 then WindowSetDimensions(win .. "SharedHpFill", w, 3) end
		end
	end

	if not sf then
		Artemis.UI.SetText(win .. "SharedName", "— (共有目標なし)")
		LabelSetTextColor(win .. "SharedName", 122, 136, 158)
		Artemis.UI.SetButtonStyle(win .. "BtnSyncAssist", "default", "待機")
		WindowSetShowing(win .. "SharedHpFill", false)
	end
end

function TacticalFocusHUD.OpenContextMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	ContextMenu.CleanUp()
	for _, pct in ipairs({ 65, 80, 100, 115, 130, 150 }) do
		local cur = math.floor(PartySync.Config.FocusHUDScale * 100 + 0.5)
		ContextMenu.CreateLuaContextMenuItemWithString(W(((cur == pct) and "✓ " or "　") .. "HUDサイズ: " .. tostring(pct) .. "%"), 0, pct, 0, false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("共有目標表示をクリア"), 0, -1, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("Focus HUD を隠す (ドックメニューから再表示可)"), 0, -2, 0, false)
	ContextMenu.ActivateLuaContextMenu(function(code)
		if code == -1 then
			PartySync.SharedFocus = nil
			TacticalFocusHUD.Refresh()
			PartySync.UpdateFieldArrows()
		elseif code == -2 then
			PartySync.Config.ShowFocusHUD = false
			PartyWindow.SaveSettings()
			TacticalFocusHUD.Refresh()
		elseif tonumber(code) and tonumber(code) >= 65 then
			PartySync.Config.FocusHUDScale = Clamp(tonumber(code) / 100.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
			PartyWindow.SaveSettings()
			TacticalFocusHUD.Refresh()
		end
	end)
end

----------------------------------------------------------------
-- 13. 3-Layer Field Screen Arrow System
--     Layer 1: AttachWindowToWorldObject Overhead Lock-On
--     Layer 2: 360-Deg Player Ring Arrow (Screen Delta + Distance)
--     Layer 3: Off-Screen Tracking Pointer (TranslatePointer + wtype=2)
----------------------------------------------------------------
function PartySync.EnsureFieldArrowPool()
	if PartySync._ArrowsCreated then return end
	for i = 1, 2 do
		local ow = "ArtemisFieldOverheadArrow_" .. tostring(i)
		if not DoesWindowNameExist(ow) then
			pcall(CreateWindowFromTemplate, ow, "ArtemisFieldOverheadArrowTemplate", "Root")
		end
		if DoesWindowNameExist(ow) then
			WindowSetShowing(ow, false)
			if DoesWindowNameExist(ow .. "Tag") then LabelSetFont(ow .. "Tag", "UO_DefaultText", 11) end
			if DoesWindowNameExist(ow .. "TagShadow") then LabelSetFont(ow .. "TagShadow", "UO_DefaultText", 11) end
		end

		local rw = "ArtemisFieldRingArrow_" .. tostring(i)
		if not DoesWindowNameExist(rw) then
			pcall(CreateWindowFromTemplate, rw, "ArtemisFieldRingArrowTemplate", "Root")
		end
		if DoesWindowNameExist(rw) then
			WindowSetShowing(rw, false)
			if DoesWindowNameExist(rw .. "Dist") then LabelSetFont(rw .. "Dist", "UO_DefaultText", 11) end
			if DoesWindowNameExist(rw .. "DistShadow") then LabelSetFont(rw .. "DistShadow", "UO_DefaultText", 11) end
		end
	end
	PartySync._ArrowsCreated = true
end

local function DetachOverheadSlot(slotIdx)
	local ow = "ArtemisFieldOverheadArrow_" .. tostring(slotIdx)
	local key = (slotIdx == 1) and "overhead1Attached" or "overhead2Attached"
	local prevId = PartySync.ArrowState[key] or 0
	if prevId > 0 and DoesWindowNameExist(ow) then
		pcall(DetachWindowFromWorldObject, prevId, ow)
	end
	PartySync.ArrowState[key] = 0
	if DoesWindowNameExist(ow) and WindowGetShowing(ow) then
		WindowSetShowing(ow, false)
	end
end

local function HideRingSlot(slotIdx)
	local rw = "ArtemisFieldRingArrow_" .. tostring(slotIdx)
	if DoesWindowNameExist(rw) and WindowGetShowing(rw) then
		WindowSetShowing(rw, false)
	end
end

local function LookupCallerWaypointCoords(callerName, fallbackWx, fallbackWy)
	if UOGetWaypointInfo and WindowData and WindowData.WaypointList then
		local cnt = tonumber(WindowData.WaypointList.waypointCount) or 0
		local pFacet = (WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
		for wpId = 1, cnt do
			local wtype, _, wname, wfacet, wx, wy = UOGetWaypointInfo(wpId)
			if tonumber(wtype) == 2 and wx and wy and (wfacet == nil or tonumber(wfacet) == pFacet) then
				local sName = string.gsub(S(wname or L""), "\"", "")
				if callerName ~= "" and string.find(sName, callerName, 1, true) then
					return tonumber(wx) or fallbackWx, tonumber(wy) or fallbackWy
				end
			end
		end
	end
	return fallbackWx, fallbackWy
end

local function RenderTargetArrowsForSlot(slotIdx, targetId, tagText, colorRGB, scaleMult, offscreenCoords, offscreenCaller)
	local cfg = PartySync.Config
	local ow  = "ArtemisFieldOverheadArrow_" .. tostring(slotIdx)
	local rw  = "ArtemisFieldRingArrow_" .. tostring(slotIdx)
	local key = (slotIdx == 1) and "overhead1Attached" or "overhead2Attached"
	local angKey = (slotIdx == 1) and "ring1Angle" or "ring2Angle"

	local inSight = (targetId > 0) and (IsMobile and IsMobile(targetId)) == true
	local finalScale = GetBaseScale() * Clamp(cfg.ArrowScale * (scaleMult or 1.0), 0.55, 1.80)

	-- Keep world attachment active whenever either OverheadArrowOn or RingArrowOn needs target screen coords
	if inSight and (cfg.OverheadArrowOn or cfg.RingArrowOn) then
		if PartySync.ArrowState[key] ~= targetId then
			DetachOverheadSlot(slotIdx)
			pcall(AttachWindowToWorldObject, targetId, ow)
			PartySync.ArrowState[key] = targetId
		end
		WindowSetScale(ow, finalScale)
		if cfg.OverheadArrowOn then
			WindowSetAlpha(ow, 1.0)
			if WindowSetFontAlpha then WindowSetFontAlpha(ow, 1.0) end
			if DoesWindowNameExist(ow .. "Arrow") then
				WindowSetTintColor(ow .. "Arrow", colorRGB.r, colorRGB.g, colorRGB.b)
			end
			if DoesWindowNameExist(ow .. "Tag") then
				LabelSetText(ow .. "Tag", W(tagText))
				LabelSetTextColor(ow .. "Tag", colorRGB.r, colorRGB.g, colorRGB.b)
			end
			if DoesWindowNameExist(ow .. "TagShadow") then
				LabelSetText(ow .. "TagShadow", W(tagText))
			end
		else
			-- Attached invisibly solely to obtain exact screen coordinates for Layer 2 Ring Arrow
			WindowSetAlpha(ow, 0.0)
			if WindowSetFontAlpha then WindowSetFontAlpha(ow, 0.0) end
		end
		if not WindowGetShowing(ow) then
			WindowSetShowing(ow, true)
		end
	else
		DetachOverheadSlot(slotIdx)
	end

	-- Layer 2: On-Screen 360-Deg Player Ring Arrow
	if inSight and cfg.RingArrowOn then
		local anchorWin = DoesWindowNameExist("ResizeWindow") and "ResizeWindow" or "Root"
		local rx, ry    = WindowGetScreenPosition(anchorWin)
		local rwW, rwH  = WindowGetDimensions(anchorWin)
		local rScale    = WindowGetScale(anchorWin) or 1.0
		local cx        = (rx or 0) + ((rwW or 1280) * rScale) * 0.5
		local cy        = (ry or 0) + ((rwH or 900)  * rScale) * 0.5

		local ox, oy = WindowGetScreenPosition(ow)
		local owW, owH = WindowGetDimensions(ow)
		local oScale = WindowGetScale(ow) or 1.0
		local tx = (ox or cx) + ((owW or 104) * oScale) * 0.5
		local ty = (oy or cy) + ((owH or 80)  * oScale) + 18

		local dx = tx - cx
		local dy = ty - cy
		local screenDist = math.sqrt(dx * dx + dy * dy)

		if screenDist >= 28 then
			local angle = math.deg(math.atan2(dy, dx))
			local rad   = tonumber(cfg.RingRadiusPx) or 88
			local px    = math.floor((dx / screenDist) * rad + 0.5)
			local py    = math.floor((dy / screenDist) * rad + 0.5)
			local tileDist = (GetDistanceFromPlayer and tonumber(GetDistanceFromPlayer(targetId))) or -1
			local dTxt  = (tileDist >= 0) and (tostring(tileDist) .. "m") or ""

			WindowSetScale(rw, finalScale)
			WindowClearAnchors(rw)
			WindowAddAnchor(rw, "center", anchorWin, "center", px, py)

			if math.abs(angle - (PartySync.ArrowState[angKey] or -999)) >= 1.0 and DoesWindowNameExist(rw .. "Arrow") then
				DynamicImageSetRotation(rw .. "Arrow", angle)
				PartySync.ArrowState[angKey] = angle
			end
			if DoesWindowNameExist(rw .. "Arrow") then
				WindowSetTintColor(rw .. "Arrow", colorRGB.r, colorRGB.g, colorRGB.b)
			end
			if DoesWindowNameExist(rw .. "Dist") then
				LabelSetText(rw .. "Dist", W(dTxt))
				LabelSetTextColor(rw .. "Dist", colorRGB.r, colorRGB.g, colorRGB.b)
			end
			if DoesWindowNameExist(rw .. "DistShadow") then
				LabelSetText(rw .. "DistShadow", W(dTxt))
			end
			WindowSetShowing(rw, true)
			return
		end
	end

	-- Layer 3: Off-Screen Tracking Pointer (TranslatePointer + Party Member Waypoint wtype=2)
	if (not inSight) and cfg.OffscreenArrowOn and offscreenCoords and TranslatePointer then
		local wx, wy = LookupCallerWaypointCoords(offscreenCaller or "", offscreenCoords.x, offscreenCoords.y)
		if wx and wy and (wx ~= 0 or wy ~= 0) then
			local ok, visible, px, py, rot = pcall(TranslatePointer, 1, wx, wy)
			if ok and px and py and rot then
				local anchorWin = DoesWindowNameExist("ResizeWindow") and "ResizeWindow" or "Root"
				local plx = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.x)) or wx
				local ply = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.y)) or wy
				local tileDist = math.floor(math.sqrt((wx - plx)^2 + (wy - ply)^2) + 0.5)
				local dTxt = string.format("PT目標 %dm", tileDist)

				WindowSetScale(rw, finalScale)
				WindowClearAnchors(rw)
				WindowAddAnchor(rw, "center", anchorWin, "center", px, py)
				if DoesWindowNameExist(rw .. "Arrow") then
					DynamicImageSetRotation(rw .. "Arrow", rot)
					WindowSetTintColor(rw .. "Arrow", colorRGB.r, colorRGB.g, colorRGB.b)
					PartySync.ArrowState[angKey] = rot
				end
				if DoesWindowNameExist(rw .. "Dist") then
					LabelSetText(rw .. "Dist", W(dTxt))
					LabelSetTextColor(rw .. "Dist", colorRGB.r, colorRGB.g, colorRGB.b)
				end
				if DoesWindowNameExist(rw .. "DistShadow") then
					LabelSetText(rw .. "DistShadow", W(dTxt))
				end
				WindowSetShowing(rw, visible ~= false)
				return
			end
		end
	end

	HideRingSlot(slotIdx)
end

function PartySync.UpdateFieldArrows()
	PartySync.EnsureFieldArrowPool()
	local cfg = PartySync.Config
	if not cfg.FieldArrowEnabled then
		DetachOverheadSlot(1)
		DetachOverheadSlot(2)
		HideRingSlot(1)
		HideRingSlot(2)
		return
	end

	local sf = PartySync.SharedFocus
	local sharedId = (sf and tonumber(sf.enemyId)) or 0
	local selfId   = (PartySync.SelfPinnedId > 0) and PartySync.SelfPinnedId or PartySync.SelfEnemyId
	local curTgt   = (TargetWindow and tonumber(TargetWindow.TargetId)) or 0

	if sharedId > 0 then
		local isSynced = (curTgt == sharedId) or (selfId == sharedId and selfId > 0)
		local col = isSynced and { r = 255, g = 225, b = 72 } or { r = 255, g = 96, b = 68 }
		local tag = isSynced and "★ SYNC!" or "▼ PT FOCUS"
		local mult = isSynced and 1.15 or 1.00
		RenderTargetArrowsForSlot(1, sharedId, tag, col, mult, { x = sf.wx or 0, y = sf.wy or 0 }, sf.callerName)
	else
		DetachOverheadSlot(1)
		HideRingSlot(1)
	end

	if cfg.ShowSelfFocusArrow and selfId > 0 and selfId ~= sharedId then
		local col  = { r = 75, g = 222, b = 255 }
		local tag  = (PartySync.SelfPinnedId > 0) and "◆ PIN FOCUS" or "▼ FOCUS"
		RenderTargetArrowsForSlot(2, selfId, tag, col, 0.94, nil, nil)
	else
		DetachOverheadSlot(2)
		HideRingSlot(2)
	end
end

----------------------------------------------------------------
-- 14. PartyInviteToast & 4-Mode Harassment Blocker
----------------------------------------------------------------
function PartyInviteToast.EnforceEnginePopupFlag()
	if SystemData and SystemData.Settings and SystemData.Settings.Interface then
		if SystemData.Settings.Interface.partyInvitePopUp == false then
			SystemData.Settings.Interface.partyInvitePopUp = true
		end
	end
end

function PartyInviteToast.IsSenderBlockedOrIgnored(senderName)
	local clean = string.lower(TrimString(senderName or ""))
	if clean == "" then return false end

	if PartySync.Config.InviteBlockList then
		for k, _ in pairs(PartySync.Config.InviteBlockList) do
			if string.lower(TrimString(k)) == clean then
				return true
			end
		end
	end

	if PartySync.Config.BlockIgnoredChat and WindowData and WindowData.IgnoreNameList then
		local cnt = tonumber(WindowData.IgnoreNameList.count) or #WindowData.IgnoreNameList
		for i = 1, math.max(cnt, 64) do
			local entry = WindowData.IgnoreNameList[i]
			if not entry then break end
			local eName = ""
			if type(entry) == "wstring" then eName = S(entry)
			elseif type(entry) == "string" then eName = entry
			elseif type(entry) == "table" and entry.name then eName = S(entry.name) end
			if string.lower(TrimString(eName)) == clean then
				return true
			end
		end
	end
	return false
end

local function IsPlayerInCombat()
	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode == true then
		return true
	end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if Interface and Interface.IsFighting and tonumber(Interface.IsFightingLastTime) and now < tonumber(Interface.IsFightingLastTime) then
		return true
	end
	return false
end

function PartyInviteToast.BuildWindow()
	local UI  = Artemis.UI
	local win = PartyInviteToast.WIN_NAME
	if DoesWindowNameExist(win) then return end

	UI.CreateWindow({
		name    = win,
		width   = 308,
		height  = 78,
		point   = "top",
		x       = 0,
		y       = 68,
		visible = false,
		movable = true,
		savePos = false,
		accent  = { r = 245, g = 192, b = 68, a = 1.0 },
	})
	WindowSetPopable(win, false)

	UI.CreateLabel(win, win .. "Header", {
		text = "★ パーティ招待が届いています", x = 10, y = 7, width = 220, height = 16,
		fontScale = 0.68, color = { r = 255, g = 215, b = 95 },
	})
	UI.CreateLabel(win, win .. "Timer", {
		text = "15s", x = 250, y = 7, width = 48, height = 16, align = "right",
		fontScale = 0.66, color = { r = 175, g = 192, b = 215 },
	})
	UI.CreateLabel(win, win .. "Sender", {
		text = "", x = 10, y = 25, width = 288, height = 18,
		fontScale = 0.76, color = { r = 238, g = 244, b = 255 },
	})

	UI.CreateButton(win, win .. "BtnAccept", {
		text = "参加する", x = 10, y = 47, width = 94, height = 24, fontScale = 0.68, style = "success",
		onClick = function() PartyInviteToast.Accept() end,
	})
	UI.CreateButton(win, win .. "BtnDecline", {
		text = "拒否", x = 110, y = 47, width = 82, height = 24, fontScale = 0.68, style = "default",
		onClick = function() PartyInviteToast.Decline() end,
	})
	UI.CreateButton(win, win .. "BtnBlock", {
		text = "今後ブロック", x = 198, y = 47, width = 100, height = 24, fontScale = 0.64, style = "danger",
		tooltip = "この招待を拒否し、送信者を招待ブロックリストに登録します",
		onClick = function() PartyInviteToast.BlockSenderAndDecline() end,
	})
end

function PartyInviteToast.OnShowPartyInvite()
	local invNameW = (WindowData and WindowData.PartyInviteName) or L""
	local invName  = TrimString(S(invNameW))
	if invName == "" then invName = "Unknown Player" end

	-- 1. Mode 3: Full Block (0ms immediate silent decline)
	if PartySync.Config.InviteMode == 3 then
		if DeclinePartyInvite then pcall(DeclinePartyInvite) end
		return
	end

	-- 2. Mode 4 / Ignore & BlockList Filter (0ms immediate silent decline)
	if PartyInviteToast.IsSenderBlockedOrIgnored(invName) then
		if DeclinePartyInvite then pcall(DeclinePartyInvite) end
		return
	end

	-- 3. Mode 2: Auto-Decline while in Combat / WarMode
	if PartySync.Config.InviteMode == 2 and IsPlayerInCombat() then
		if DeclinePartyInvite then pcall(DeclinePartyInvite) end
		return
	end

	-- 4. Mode 1: Non-focus-stealing Compact Toast
	PartyInviteToast.BuildWindow()
	local win = PartyInviteToast.WIN_NAME
	PartyInviteToast.ActiveName = invName
	PartyInviteToast.ExpireAt   = ((Interface and tonumber(Interface.TimeSinceLogin)) or 0) + 15.0

	Artemis.UI.SetText(win .. "Sender", invName .. " から招待されています")
	Artemis.UI.SetText(win .. "Timer", "15s")
	WindowSetShowing(win, true)
end

function PartyInviteToast.OnClosePartyInvite()
	local win = PartyInviteToast.WIN_NAME
	PartyInviteToast.ExpireAt = 0
	if DoesWindowNameExist(win) then
		WindowSetShowing(win, false)
	end
end

function PartyInviteToast.Accept()
	if AcceptPartyInvite then pcall(AcceptPartyInvite) end
	PartyInviteToast.OnClosePartyInvite()
end

function PartyInviteToast.Decline()
	if DeclinePartyInvite then pcall(DeclinePartyInvite) end
	PartyInviteToast.OnClosePartyInvite()
end

function PartyInviteToast.BlockSenderAndDecline()
	local nm = TrimString(PartyInviteToast.ActiveName)
	if nm ~= "" then
		PartySync.Config.InviteBlockList[string.lower(nm)] = nm
		PartyWindow.SaveSettings()
	end
	PartyInviteToast.Decline()
end

function PartyInviteToast.CycleInviteMode()
	local cur = PartySync.Config.InviteMode
	PartySync.Config.InviteMode = (cur % 3) + 1 -- 1 -> 2 -> 3 -> 1
	PartyWindow.SaveSettings()
	PartyWindow.ApplyDockVisualState()
end

----------------------------------------------------------------
-- 15. Public Hotkey / Macro Actions & Drag-to-Hotbar Support
----------------------------------------------------------------
Actions = Actions or {}

function Actions.CallPartyTarget()
	PartySync.CallCurrentTarget("Manual")
end

function Actions.TargetPartyFocus()
	local sf = PartySync.SharedFocus
	if sf and sf.enemyId and sf.enemyId > 0 then
		PartySync.RequestAssist(sf.enemyId, true)
		return
	end
	-- Fallback: assist any marked Watch-Leader's current enemy target!
	for mid, on in pairs(PartySync.Config.CallerMarks) do
		if on then
			local t = PartySync.GetMemberEffectiveTarget(mid)
			if t and t.enemyId and t.enemyId > 0 then
				PartySync.RequestAssist(t.enemyId, true)
				return
			end
		end
	end
end

function Actions.TogglePartyWindow()
	PartySync.Config.DockVisible = not PartySync.Config.DockVisible
	PartyWindow.SaveSettings()
	PartyWindow.ReflowDock()
end

function Actions.ToggleTacticalFocusHUD()
	PartySync.Config.ShowFocusHUD = not PartySync.Config.ShowFocusHUD
	PartyWindow.SaveSettings()
	TacticalFocusHUD.Refresh()
end

function PartySync.RegisterHotbarActions()
	if not ActionsWindow or type(ActionsWindow.ActionData) ~= "table" then return end
	local uType = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 52

	ActionsWindow.ActionData[5747] = {
		type           = uType,
		inActionWindow = true,
		iconId         = 855005,
		nameString     = W("PT目標コール送信"),
		detailString   = W("現在攻撃中・固定中の敵ターゲットをパーティ共有目標としてコール送信します。"),
		callback       = L"script Actions.CallPartyTarget()",
	}
	ActionsWindow.ActionData[5748] = {
		type           = uType,
		inActionWindow = true,
		iconId         = 855028,
		nameString     = W("PT共有目標へアシスト照準"),
		detailString   = W("パーティ共有目標（または注視リーダーの標的）へ即座にターゲットを合わせます。"),
		callback       = L"script Actions.TargetPartyFocus()",
	}
	ActionsWindow.ActionData[5749] = {
		type           = uType,
		inActionWindow = true,
		iconId         = 860005,
		nameString     = W("パーティドック開閉"),
		detailString   = W("Artemis パーティ管理ドックの表示・非表示を切り替えます。"),
		callback       = L"script Actions.TogglePartyWindow()",
	}
end

function PartySync.BeginDragFocusAction(actionId)
	if not ActionsWindow or not ActionsWindow.ActionData or not DragSlotSetActionMouseClickData then return end
	local act = ActionsWindow.ActionData[actionId]
	if act then
		pcall(DragSlotSetActionMouseClickData, act.type, actionId, act.iconId)
	end
end

----------------------------------------------------------------
-- 16. Event Handlers & Fast/Slow Scheduler Loop
----------------------------------------------------------------
function PartyWindow.OnMobileStatusUpdated()
	local mobId = WindowData and WindowData.UpdateInstanceId and tonumber(WindowData.UpdateInstanceId) or 0
	if mobId > 0 then
		local slotIdx = PartyWindow.MobileSlotIdx[mobId]
		if slotIdx then
			PartyHealthBar.RefreshSlot(slotIdx)
		end
		-- Also refresh bars whose enemy target is mobId
		for i = 1, PartyWindow.MAX_MEMBERS do
			local m = PartyWindow.SlotMobileId[i] or 0
			if m > 0 then
				local t = PartySync.GetMemberEffectiveTarget(m)
				if t and t.enemyId == mobId then
					PartyHealthBar.RefreshSlot(i)
				end
			end
		end
		if mobId == PartySync.SelfEnemyId or mobId == PartySync.SelfPinnedId or (PartySync.SharedFocus and PartySync.SharedFocus.enemyId == mobId) then
			TacticalFocusHUD.Refresh()
		end
	end
end

function PartyWindow.OnTextArrived()
	if not SystemData then return end
	-- Cliloc 1115884 = "You started Honorable Combat!"
	if tonumber(SystemData.TextID) == 1115884 and PartySync.Config.TrigHonor then
		local hid = (Interface and tonumber(Interface.CurrentHonor)) or 0
		if hid <= 0 and WindowData and WindowData.Cursor then
			hid = tonumber(WindowData.Cursor.lastTarget) or 0
		end
		if PartySync.IsEnemyCandidate(hid, true) then
			PartySync.SelfEnemyId = hid
			PartySync.CallCurrentTarget("Honor")
		end
	end
end

function PartyWindow.OnFastTick()
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0

	-- 1. Drag-out from Dock & Resize Grip Live Dragging
	local cand = PartyWindow.DragCandidate
	if cand and SystemData and SystemData.MousePosition then
		local dx = (tonumber(SystemData.MousePosition.x) or cand.startX) - cand.startX
		local dy = (tonumber(SystemData.MousePosition.y) or cand.startY) - cand.startY
		if (dx * dx + dy * dy) >= 100 then -- 10px threshold
			local mid = cand.mobileId
			PartyWindow.DragCandidate = nil
			PartyWindow.DetachMemberBar(mid, true)
		end
	end

	if PartyWindow.DockResizing and SystemData and SystemData.MousePosition then
		local dr = PartyWindow.DockResizing
		local deltaPx = ((tonumber(SystemData.MousePosition.x) or dr.startX) - dr.startX)
		local newScale = Clamp(dr.startScale + deltaPx / 240.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
		if math.abs(newScale - PartySync.Config.DockScale) >= 0.01 then
			PartySync.Config.DockScale = math.floor(newScale * 100 + 0.5) / 100.0
			PartyWindow.ReflowDock()
		end
	end

	if PartyWindow.DetachedResizing and SystemData and SystemData.MousePosition then
		local dr = PartyWindow.DetachedResizing
		local deltaPx = ((tonumber(SystemData.MousePosition.x) or dr.startX) - dr.startX)
		local newScale = Clamp(dr.startScale + deltaPx / 220.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
		local info = PartySync.Config.DetachedBars[dr.mobileId]
		if info and math.abs(newScale - (info.scale or 1.0)) >= 0.01 then
			info.scale = math.floor(newScale * 100 + 0.5) / 100.0
			PartyWindow.ReflowDock()
		end
	end

	-- 2. Armed Weapon Special Move Tracking
	if CharacterAbilities and tonumber(CharacterAbilities.ActiveArmedIndex) and tonumber(CharacterAbilities.ActiveArmedIndex) > 0 then
		PartySync.LastArmedAt = now
	end

	-- 3. Pending Skill / Spell / Virtue Cursor Trigger Resolution
	local cursorTargetOpen = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	local lastCursorTgt    = (WindowData and WindowData.Cursor and tonumber(WindowData.Cursor.lastTarget)) or 0
	if not cursorTargetOpen and lastCursorTgt > 0 then
		if PartySync.PendingSkillTrig then
			local trig = PartySync.PendingSkillTrig
			PartySync.PendingSkillTrig = nil
			if now <= trig.expireAt and PartySync.IsEnemyCandidate(lastCursorTgt, true) then
				PartySync.SelfEnemyId = lastCursorTgt
				PartySync.TransmitSelfTarget(lastCursorTgt, true, trig.reason)
			end
		end
		if PartySync.PendingSpellTrig then
			local trig = PartySync.PendingSpellTrig
			PartySync.PendingSpellTrig = nil
			if now <= trig.expireAt and PartySync.IsEnemyCandidate(lastCursorTgt, true) then
				PartySync.SelfEnemyId = lastCursorTgt
				PartySync.TransmitSelfTarget(lastCursorTgt, true, trig.reason)
			end
		end
		if PartySync.PendingVirtueTrig then
			local trig = PartySync.PendingVirtueTrig
			PartySync.PendingVirtueTrig = nil
			if now <= trig.expireAt and PartySync.IsEnemyCandidate(lastCursorTgt, true) then
				PartySync.SelfEnemyId = lastCursorTgt
				PartySync.TransmitSelfTarget(lastCursorTgt, true, trig.reason)
			end
		end
	end

	-- 4. Queued Auto-Assist Execution (Anti-Misfire Cursor Guard!)
	if PartySync.PendingAssistId > 0 and not cursorTargetOpen then
		local qId = PartySync.PendingAssistId
		PartySync.PendingAssistId = 0
		if now <= PartySync.PendingAssistExpire then
			PartySync.RequestAssist(qId, false)
		end
	end

	-- 5. Sticky Self Enemy Target Observation & Debounced Sync
	local curTgt = (TargetWindow and tonumber(TargetWindow.TargetId))
		or (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId))
		or 0
	if curTgt ~= PartySync.LastObservedTarget then
		PartySync.LastObservedTarget = curTgt
		if curTgt > 0 and PartySync.IsEnemyCandidate(curTgt, false) then
			if PartySync.SelfEnemyId ~= curTgt then
				PartySync.SelfEnemyId = curTgt
				PartyWindow.EnsureMobileRegistered(curTgt)
				PartySync.TransmitSelfTarget(curTgt, false, "Target")
				local mySlot = PartyWindow.MobileSlotIdx[GetPlayerId()]
				if mySlot then PartyHealthBar.RefreshSlot(mySlot) end
			end
		end
		TacticalFocusHUD.Refresh()
	end

	-- 6. Scheduled Lightweight Artemis Peer Handshake
	if PartySync.PendingHandshakeAt > 0 and now >= PartySync.PendingHandshakeAt then
		PartySync.PendingHandshakeAt = 0
		if GetPartyCount() > 0 and PartySync.Config.SyncPeerMode == 1 then
			PartySync.BroadcastArtPacket("@ART:PING:" .. tostring(GetPlayerId()), true)
		end
	end

	-- 7. Fallback Chat Log Poll (when ChatWindow is hidden) & Invite Toast Countdown
	PartySync.PollTextLogIfNeeded()

	if PartyInviteToast.ExpireAt > 0 then
		local rem = math.ceil(PartyInviteToast.ExpireAt - now)
		if rem <= 0 or (IsPartyRequestPending and not IsPartyRequestPending()) then
			PartyInviteToast.OnClosePartyInvite()
		elseif DoesWindowNameExist(PartyInviteToast.WIN_NAME .. "Timer") then
			Artemis.UI.SetText(PartyInviteToast.WIN_NAME .. "Timer", tostring(rem) .. "s")
		end
	end

	-- 8. 3-Layer Field Screen Arrow Update
	PartySync.UpdateFieldArrows()
end

function PartyWindow.OnSlowTick()
	PartyInviteToast.EnforceEnginePopupFlag()
	local myId = GetPlayerId()
	if myId > 0 and PartySync.SelfEnemyId > 0 then
		PartySync.TransmitSelfTarget(PartySync.SelfEnemyId, false, "Sync")
	end
	for i = 1, PartyWindow.MAX_MEMBERS do
		if (PartyWindow.SlotMobileId[i] or 0) > 0 then
			PartyHealthBar.RefreshSlot(i)
		end
	end
	PartyWindow.ApplyDockVisualState()
	TacticalFocusHUD.Refresh()
end

function PartyWindow.OnGlobalLButtonUp()
	if PartyWindow.DockResizing then
		PartyWindow.DockResizing = nil
		PartyWindow.SaveSettings()
	end
	if PartyWindow.DetachedResizing then
		PartyWindow.DetachedResizing = nil
		PartyWindow.SaveSettings()
	end
	PartyWindow.DragCandidate = nil
end

----------------------------------------------------------------
-- 17. SettingsMenu Schema Registration & Lifecycle Entry Points
----------------------------------------------------------------
function PartyWindow.RegisterSettingsSchema()
	if not Artemis.Settings or not Artemis.Settings.RegisterModule then return end
	Artemis.Settings.RegisterModule("PartySync", {
		title = "パーティ / ターゲット共有",
		order = 36,
	})
end

function PartyWindow.Initialize()
	PartyWindow.LoadSettings()
	PartyInviteToast.EnforceEnginePopupFlag()
	PartyWindow.RegisterSettingsSchema()
	PartySync.RegisterHotbarActions()
	PartyWindow.InstallSilentLootToggleHook()

	-- Ensure WaypointList is registered so Layer 3 off-screen tracking reads party member coordinates
	if WindowData and WindowData.WaypointList and WindowData.WaypointList.Type then
		pcall(RegisterWindowData, WindowData.WaypointList.Type, 0)
	end

	-- Dedicated hidden event listener window (never overwrites Root handlers!)
	local lWin = PartyWindow.LISTENER_WIN
	if not DoesWindowNameExist(lWin) then
		CreateWindowFromTemplate(lWin, "OverheadTextEventListener", "Root")
	end
	if DoesWindowNameExist(lWin) and SystemData and SystemData.Events then
		if WindowData and WindowData.PartyMember and WindowData.PartyMember.Event then
			WindowRegisterEventHandler(lWin, WindowData.PartyMember.Event, "PartyWindow.SyncRosterAndLayout")
		end
		if WindowData and WindowData.MobileStatus and WindowData.MobileStatus.Event then
			WindowRegisterEventHandler(lWin, WindowData.MobileStatus.Event, "PartyWindow.OnMobileStatusUpdated")
		end
		if WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor.Event then
			WindowRegisterEventHandler(lWin, WindowData.HealthBarColor.Event, "PartyWindow.OnMobileStatusUpdated")
		end
		if WindowData and WindowData.MobileName and WindowData.MobileName.Event then
			WindowRegisterEventHandler(lWin, WindowData.MobileName.Event, "PartyWindow.OnMobileStatusUpdated")
		end
		if SystemData.Events.SHOW_PARTY_INVITE then
			WindowRegisterEventHandler(lWin, SystemData.Events.SHOW_PARTY_INVITE, "PartyInviteToast.OnShowPartyInvite")
		end
		if SystemData.Events.CLOSE_PARTY_INVITE then
			WindowRegisterEventHandler(lWin, SystemData.Events.CLOSE_PARTY_INVITE, "PartyInviteToast.OnClosePartyInvite")
		end
		if SystemData.Events.TEXT_ARRIVED then
			WindowRegisterEventHandler(lWin, SystemData.Events.TEXT_ARRIVED, "PartyWindow.OnTextArrived")
		end
		if SystemData.Events.L_BUTTON_UP_PROCESSED then
			WindowRegisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED, "PartyWindow.OnGlobalLButtonUp")
		end
	end

	-- Hook HealthBarManager.HandlePartyMemberUpdate so both paths stay 100% synced
	if HealthBarManager then
		HealthBarManager.HandlePartyMemberUpdate = function()
			PartyWindow.SyncRosterAndLayout()
		end
	end

	PartySync.InstallChatInterceptor()
	PartySync.InstallAttackTriggerHooks()

	PartyWindow.EnsurePoolAllocated()
	PartyWindow.BuildDockWindow()
	TacticalFocusHUD.Build()
	PartySync.EnsureFieldArrowPool()

	PartyWindow.SyncRosterAndLayout()
	TacticalFocusHUD.Refresh()
	PartySync.UpdateFieldArrows()

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("PartyWindowFastTick", "fast", PartyWindow.OnFastTick)
		Artemis.Scheduler.Register("PartyWindowSlowTick", "slow", PartyWindow.OnSlowTick)
	end
end

function PartyWindow.Shutdown()
	PartyWindow.SaveDockPosition()
	PartyWindow.SaveSettings()
	DetachOverheadSlot(1)
	DetachOverheadSlot(2)
	if Artemis.Scheduler and Artemis.Scheduler.Unregister then
		pcall(Artemis.Scheduler.Unregister, "PartyWindowFastTick")
		pcall(Artemis.Scheduler.Unregister, "PartyWindowSlowTick")
	end
	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[PartyWindow.DOCK_WIN]     = nil
		SnapUtils.SnappableWindows[TacticalFocusHUD.WIN_NAME] = nil
	end
end
