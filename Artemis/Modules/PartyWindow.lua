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

-- Prevents UOSA C++ Window::SetShowing(true) (0x4ea93b) from triggering
-- BringToFront() on already-visible popable windows and causing Z-order flicker.
local function SetShowingIfChanged(winName, show)
	if not winName or not DoesWindowNameExist(winName) then return end
	local want = (show == true)
	local cur  = (WindowGetShowing(winName) == true)
	if cur ~= want then
		WindowSetShowing(winName, want)
	end
end

----------------------------------------------------------------
-- 1. Constants, Palettes & Persistent Configuration
----------------------------------------------------------------
PartyWindow.MAX_MEMBERS      = 10
PartyWindow.DOCK_WIN         = "ArtemisPartyDockWindow"
PartyWindow.LISTENER_WIN     = "ArtemisPartyEventListener"
PartyWindow.BAR_PREFIX       = "PartyHealthBar_"

PartyWindow.BAR_STYLES = {
	STANDARD = "standard",
	COMPACT  = "compact",
}

-- BUG-142 Mockup v2: 2 Styles (Standard 246x56 Big Face 46px 3-Row Bars vs Compact 238x48 Slim 39px Split Bars)
PartyWindow.BAR_STYLE_SPECS = {
	standard = {
		key            = "standard",
		barW           = 246,
		barHFull       = 56,
		barHUpper      = 50,
		dockMinW       = 258,
		showNotoAccent = false,
		portZoneW      = 52,
		divX           = 53,
		wellX          = 7,
		wellDiam       = 40,
		portDiam       = 38,
		ringDiam       = 46,
		numX           = 3,
		numSize        = 13,
		qBtnX          = 56,
		qBtnW          = 10,
		qBtnH          = 9,
		qBtnScale      = 0.56,
		qBtnYs         = { 4, 15, 26 },
		callerX        = 69,
		callerY        = 4,
		callerSize     = 12,
		nameX          = 83,
		nameY          = 2,
		nameW          = 96,
		nameH          = 15,
		nameScale      = 0.64,
		stateOffX      = -29,
		stateY         = 2,
		stateW         = 34,
		stateH         = 15,
		stateScale     = 0.62,
		crownOffX      = -15,
		crownY         = 4,
		crownSize      = 12,
		gemOffX        = -4,
		gemY           = 5,
		hp             = { x = 69, y = 18, w = 172, h = 8, glossH = 3 },
		mana           = { x = 69, y = 27, w = 172, h = 4, glossH = 2 },
		stam           = { x = 69, y = 32, w = 172, h = 4, glossH = 2 },
		lowerX         = 53,
		lowerY         = 38,
		lowerW         = 192,
		lowerH         = 17,
		arrowSize      = 9,
		arrowX         = 5,
		arrowY         = 3,
		enemyNameX     = 16,
		enemyNameIdleX = 5,
		enemyNameY     = 1,
		enemyNameW     = 136,
		enemyNameH     = 13,
		enemyNameScale = 0.56,
		enemyPctOffX   = -4,
		enemyPctY      = 1,
		enemyPctW      = 34,
		enemyPctH      = 13,
		enemyPctScale  = 0.54,
		enemyBarX      = 5,
		enemyBarY      = 14,
		enemyBarMaxW   = 182,
		enemyBarH      = 2,
	},
	compact = {
		key            = "compact",
		barW           = 238,
		barHFull       = 48,
		barHUpper      = 42,
		dockMinW       = 250,
		showNotoAccent = true,
		portZoneW      = 47,
		divX           = 48,
		wellX          = 8,
		wellDiam       = 34,
		portDiam       = 32,
		ringDiam       = 39,
		numX           = 4,
		numSize        = 12,
		qBtnX          = 51,
		qBtnW          = 9,
		qBtnH          = 8,
		qBtnScale      = 0.50,
		qBtnYs         = { 3, 12, 21 },
		callerX        = 63,
		callerY        = 3,
		callerSize     = 11,
		nameX          = 76,
		nameY          = 1,
		nameW          = 96,
		nameH          = 14,
		nameScale      = 0.62,
		stateOffX      = -28,
		stateY         = 1,
		stateW         = 34,
		stateH         = 14,
		stateScale     = 0.60,
		crownOffX      = -15,
		crownY         = 3,
		crownSize      = 11,
		gemOffX        = -4,
		gemY           = 4,
		hp             = { x = 63,  y = 16, w = 170, h = 7, glossH = 3 },
		mana           = { x = 63,  y = 25, w = 83,  h = 4, glossH = 2 },
		stam           = { x = 150, y = 25, w = 83,  h = 4, glossH = 2 },
		lowerX         = 48,
		lowerY         = 32,
		lowerW         = 189,
		lowerH         = 15,
		arrowSize      = 8,
		arrowX         = 5,
		arrowY         = 3,
		enemyNameX     = 15,
		enemyNameIdleX = 5,
		enemyNameY     = 0,
		enemyNameW     = 135,
		enemyNameH     = 12,
		enemyNameScale = 0.54,
		enemyPctOffX   = -4,
		enemyPctY      = 0,
		enemyPctW      = 34,
		enemyPctH      = 12,
		enemyPctScale  = 0.52,
		enemyBarX      = 5,
		enemyBarY      = 12,
		enemyBarMaxW   = 179,
		enemyBarH      = 2,
	},
}

-- Unified Bar Palettes matching PlayerHUD.BAR_PALETTES (BUG-129 / BUG-142)
PartyWindow.BAR_PALETTES = {
	HP_NORMAL = {
		track = { r = 28,  g = 12,  b = 16  },
		fill  = { r = 206, g = 36,  b = 46  },
		gloss = { r = 255, g = 195, b = 200, a = 0.22 },
		spark = { r = 255, g = 226, b = 226, a = 0.90 },
	},
	HP_POISON = {
		track = { r = 12,  g = 32,  b = 18  },
		fill  = { r = 44,  g = 178, b = 72  },
		gloss = { r = 200, g = 255, b = 210, a = 0.22 },
		spark = { r = 220, g = 255, b = 225, a = 0.92 },
	},
	HP_MORTAL = {
		track = { r = 36,  g = 26,  b = 10  },
		fill  = { r = 216, g = 162, b = 24  },
		gloss = { r = 255, g = 240, b = 180, a = 0.22 },
		spark = { r = 255, g = 246, b = 195, a = 0.92 },
	},
	HP_DEAD = {
		track = { r = 18,  g = 22,  b = 28  },
		fill  = { r = 95,  g = 102, b = 115 },
		gloss = { r = 160, g = 168, b = 180, a = 0.10 },
		spark = { r = 180, g = 188, b = 200, a = 0.50 },
	},
	MANA = {
		track = { r = 11,  g = 22,  b = 42  },
		fill  = { r = 38,  g = 114, b = 226 },
		gloss = { r = 185, g = 225, b = 255, a = 0.20 },
		spark = { r = 210, g = 242, b = 255, a = 0.90 },
	},
	STAM = {
		track = { r = 34,  g = 24,  b = 9   },
		fill  = { r = 216, g = 162, b = 24  },
		gloss = { r = 255, g = 242, b = 188, a = 0.20 },
		spark = { r = 255, g = 248, b = 190, a = 0.92 },
	},
}

PartyWindow.BASE_BAR_W       = 238
PartyWindow.BASE_BAR_H_FULL  = 48
PartyWindow.BASE_BAR_H_UPPER = 42
PartyWindow.HP_BAR_MAX_W     = 170
PartyWindow.ENEMY_BAR_MAX_W  = 179

PartyWindow.HEADER_H         = 22
PartyWindow.PAD_X            = 6
PartyWindow.PAD_Y            = 4
PartyWindow.ROW_GAP          = 4
PartyWindow.COL_GAP          = 6
PartyWindow.DOCK_MIN_W       = 250
PartyWindow.SCALE_MIN        = 0.65
PartyWindow.SCALE_MAX        = 1.50
PartyWindow.ENEMY_HP_COLOR   = { r = 232, g = 64, b = 64 }

TacticalFocusHUD.BASE_W      = 258
TacticalFocusHUD.BASE_H      = 94

-- 16-Color Frame Palette (Index 1 unified with PlayerHUD / TargetWindow / Hotbar #4E5868)
PartyWindow.DOCK_FRAME_PALETTE = {
	[1]  = { name = "標準モダンスレート", r = 78,  g = 88,  b = 104 },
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

-- Vibrant Modern Dark Notoriety Colors unified with PlayerHUD & TargetWindow (BUG-149 Official Blue #0082FF)
local NOTORIETY_COLORS = {
	[1] = { r = 0,   g = 130, b = 255 }, -- Innocent (Default UI Official Aura Blue #0082FF)
	[2] = { r = 34,  g = 197, b = 94  }, -- Friend / Party / Guild (Green)
	[3] = { r = 156, g = 163, b = 175 }, -- Neutral Animal / Grey
	[4] = { r = 156, g = 163, b = 175 }, -- Criminal (Grey)
	[5] = { r = 245, g = 158, b = 11  }, -- Enemy (Orange)
	[6] = { r = 239, g = 68,  b = 68  }, -- Murderer / Monster (Red)
	[7] = { r = 250, g = 204, b = 21  }, -- Invulnerable (Yellow)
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
	ShowSoloDock       = false,  -- Auto-show Party Dock ONLY when in a party by default
	DockLocked         = false,
	DockCollapsed      = false,
	DockColumns        = 1,      -- 1 = Single vertical column, 2 = 2-column wrap (5x2)
	DockScale          = 1.00,   -- 0.65 .. 1.50
	BarStyle           = "compact", -- BUG-142: "standard" (246x56, 3-row bars) | "compact" (238x48, split bars)
	DockBorderColorIdx = 1,
	DockX              = 22,
	DockY              = 196,
	DockPosSaved       = false,
	LowerStripMode     = 0,      -- 0 = Always show on all members, 1 = Watch-Leaders & Detached bars only
	AuraEnabled        = true,

	-- TacticalFocusHUD
	ShowFocusHUD       = true,
	FocusHUDPartyOnly  = true,   -- Auto-show Focus HUD ONLY when in a party by default
	FocusHUDLocked     = false,
	FocusHUDScale      = 1.00,
	FocusHUDX          = 270,
	FocusHUDY          = 196,
	FocusHUDPosSaved   = false,

	-- Party Sync & Outgoing Triggers
	SyncPeerMode       = 0,      -- 0 = Off (default; prevents @ART: green party chat to non-Artemis users), 1 = On (auto-detect Artemis peers), 2 = Marked peers only (legacy)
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
PartyWindow.SoloTempOpen      = false
TacticalFocusHUD.SoloTempOpen = false
PartyWindow._DockDragging     = false
PartyWindow._DockDragStartX   = nil
PartyWindow._DockDragStartY   = nil
TacticalFocusHUD._Dragging    = false
TacticalFocusHUD._DragStartX  = nil
TacticalFocusHUD._DragStartY  = nil

PartySync.MemberTargets       = {} -- [mobileId] = { enemyId, name, hpPct, wx, wy, updatedAt, isCall, reason }
PartySync.SelfEnemyId         = 0  -- Sticky Enemy Target ID (never cleared by friendly heals)
PartySync.SelfPinnedId        = 0  -- Explicitly pinned [固定] Self Focus ID
PartySync.SharedFocus         = nil -- { enemyId, name, hpPct, wx, wy, callerId, callerName, updatedAt, reason }
PartySync.DEFAULT_SYNC_PEER_MODE = 0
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
PartySync.LastSentName        = ""
PartySync.SelfEnemyMissingAt  = 0
PartySync.SelfPinnedMissingAt = 0
PartySync.EnemyNameCache      = {}
PartySync.EnemyNameOrder      = {}
PartySync.ENEMY_NAME_CAP      = 64
-- R-01-103: Per-stat live MobileStatus arrival timestamps & Artemis-to-Artemis vital fallback
PartyWindow.OwnedStatusRef    = {}
PartyWindow.OwnedColorRef     = {}
PartyWindow.OwnedNameRef      = {}
PartyWindow.LiveHpAt          = {}
PartyWindow.LiveMpAt          = {}
PartyWindow.LiveSpAt          = {}
PartyWindow.PrevActiveMembers = {}
PartySync.PeerVitals          = {}
PartySync.VitalReqMeta        = {}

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
	cfg.BarStyle           = (cfg.BarStyle == PartyWindow.BAR_STYLES.STANDARD) and PartyWindow.BAR_STYLES.STANDARD or PartyWindow.BAR_STYLES.COMPACT
	cfg.LowerStripMode     = (tonumber(cfg.LowerStripMode) == 1) and 1 or 0
	cfg.DockBorderColorIdx = math.floor(Clamp(tonumber(cfg.DockBorderColorIdx) or 1, 1, #PartyWindow.DOCK_FRAME_PALETTE) + 0.5)
	if PartyWindow.ApplyStyleConstants then
		PartyWindow.ApplyStyleConstants(cfg.BarStyle)
	end

	cfg.InviteBlockList = DecodeBlockList(DS.LoadString(SAVE_PREFIX .. "InviteBlockList", ""))
	cfg.CallerMarks     = DecodeIdSet(DS.LoadString(SAVE_PREFIX .. "CallerMarks", ""))
	cfg.ManualSyncPeers = DecodeIdSet(DS.LoadString(SAVE_PREFIX .. "ManualSyncPeers", ""))
	cfg.DetachedBars    = DecodeDetachedBars(DS.LoadString(SAVE_PREFIX .. "DetachedBars", ""))
	cfg.QuickSpells     = {
		red   = tonumber(DS.LoadNumber(SAVE_PREFIX .. "QuickSpell_Red",   0)) or 0,
		green = tonumber(DS.LoadNumber(SAVE_PREFIX .. "QuickSpell_Green", 0)) or 0,
		blue  = tonumber(DS.LoadNumber(SAVE_PREFIX .. "QuickSpell_Blue",  0)) or 0,
	}

	-- One-time migration: switch legacy default (always-on solo display) to Party-Only auto-display
	if not DS.LoadBoolean(SAVE_PREFIX .. "AutoShowPartyOnlyMigratedV2", false) then
		cfg.ShowSoloDock      = false
		cfg.FocusHUDPartyOnly = true
		DS.SaveBoolean(SAVE_PREFIX .. "ShowSoloDock", false)
		DS.SaveBoolean(SAVE_PREFIX .. "FocusHUDPartyOnly", true)
		DS.SaveBoolean(SAVE_PREFIX .. "AutoShowPartyOnlyMigratedV2", true)
	end

	-- One-time migration (BUG-083): distinguish legacy/Preset-1 default coords from user-moved positions
	if not DS.LoadBoolean(SAVE_PREFIX .. "PosSavedMigratedV1", false) then
		local dx = math.floor((tonumber(cfg.DockX) or 22) + 0.5)
		local dy = math.floor((tonumber(cfg.DockY) or 196) + 0.5)
		local fx = math.floor((tonumber(cfg.FocusHUDX) or 270) + 0.5)
		local fy = math.floor((tonumber(cfg.FocusHUDY) or 196) + 0.5)
		local isLegacyDockDefault = (dx == 22 and dy == 196) or (dx == 182 and dy == 260) or (dx == 0 and dy == 0)
		local isLegacyFocusDefault = (fx == 270 and fy == 196) or (fx == 420 and fy == 126) or (fx == 0 and fy == 0)
		if cfg.DockPosSaved ~= true and not isLegacyDockDefault and dx >= -400 and dx <= 4000 and dy >= -200 and dy <= 3000 then
			cfg.DockPosSaved = true
		end
		if cfg.FocusHUDPosSaved ~= true and not isLegacyFocusDefault and fx >= -400 and fx <= 4000 and fy >= -200 and fy <= 3000 then
			cfg.FocusHUDPosSaved = true
		end
		DS.SaveBoolean(SAVE_PREFIX .. "DockPosSaved", cfg.DockPosSaved == true)
		DS.SaveBoolean(SAVE_PREFIX .. "FocusHUDPosSaved", cfg.FocusHUDPosSaved == true)
		DS.SaveBoolean(SAVE_PREFIX .. "PosSavedMigratedV1", true)
	end

	-- One-time migration (BUG-565): switch legacy default SyncPeerMode=1 to 0 (OFF) so non-Artemis party members never receive green @ART: chat spam
	if not DS.LoadBoolean(SAVE_PREFIX .. "SyncPeerDefaultOffMigratedV1", false) then
		cfg.SyncPeerMode = 0
		DS.SaveNumber(SAVE_PREFIX .. "SyncPeerMode", 0)
		DS.SaveBoolean(SAVE_PREFIX .. "SyncPeerDefaultOffMigratedV1", true)
	end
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
	local lid = (WindowData and WindowData.PartyMember and tonumber(WindowData.PartyMember.partyLeaderId)) or 0
	if lid > 0 then
		return lid
	end
	-- R-01-96: On non-leader clients, WindowData.PartyMember.partyLeaderId can be 0; slot 1 is always the party leader.
	if GetPartyCount() > 0 and WindowData and WindowData.PartyMember and WindowData.PartyMember[1] then
		local firstId = tonumber(WindowData.PartyMember[1].memberId) or 0
		if firstId > 0 then
			return firstId
		end
	end
	return 0
end

function PartyWindow.EnsureMobileRegistered(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return
	end
	PartyWindow.OwnedStatusRef = PartyWindow.OwnedStatusRef or {}
	PartyWindow.OwnedColorRef  = PartyWindow.OwnedColorRef or {}
	PartyWindow.OwnedNameRef   = PartyWindow.OwnedNameRef or {}
	-- R-01-103: Track per-type ownership strictly and always register MobileStatus/HealthBarColor if not owned yet
	if WindowData then
		if WindowData.MobileStatus and WindowData.MobileStatus.Type
			and (not PartyWindow.OwnedStatusRef[mobileId] or not WindowData.MobileStatus[mobileId]) then
			pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)
			PartyWindow.OwnedStatusRef[mobileId] = true
		end
		if WindowData.HealthBarColor and WindowData.HealthBarColor.Type
			and (not PartyWindow.OwnedColorRef[mobileId] or not WindowData.HealthBarColor[mobileId]) then
			pcall(RegisterWindowData, WindowData.HealthBarColor.Type, mobileId)
			PartyWindow.OwnedColorRef[mobileId] = true
		end
		if WindowData.MobileName and WindowData.MobileName.Type
			and (not PartyWindow.OwnedNameRef[mobileId] or not WindowData.MobileName[mobileId]) then
			if Artemis and Artemis.DataStore and Artemis.DataStore.EnsureMobileNamePopulated then
				local _, didReg = Artemis.DataStore.EnsureMobileNamePopulated(mobileId)
				if didReg then
					PartyWindow.OwnedNameRef[mobileId] = true
				end
			else
				pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
				PartyWindow.OwnedNameRef[mobileId] = true
			end
		end
	end
	PartyWindow.RegisteredMobs[mobileId] = true
end

local function IsMobileUsedElsewhere(mobileId)
	if mobileId == GetPlayerId() then return true end
	if MobileHealthBar and MobileHealthBar.HasWindow and MobileHealthBar.HasWindow(mobileId) then return true end
	if OverheadText and OverheadText.ActiveIdList and OverheadText.ActiveIdList[mobileId] then return true end
	if OverheadText and OverheadText.RegisteredStatusIds and OverheadText.RegisteredStatusIds[mobileId] then return true end
	if TargetWindow and TargetWindow.TargetId == mobileId then return true end
	if DoesWindowNameExist("OverheadTextWindow_" .. tostring(mobileId)) then return true end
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
			local onScreen = (IsMobile and IsMobile(mid)) == true
			if WindowData then
				if PartyWindow.OwnedStatusRef and PartyWindow.OwnedStatusRef[mid] and WindowData.MobileStatus and WindowData.MobileStatus.Type then
					if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileStatusToGC then
						Artemis.DataStore.HandOffMobileStatusToGC(mid, true)
					elseif not onScreen then
						pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mid)
					end
				end
				if PartyWindow.OwnedColorRef and PartyWindow.OwnedColorRef[mid] and WindowData.HealthBarColor and WindowData.HealthBarColor.Type then
					pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, mid)
				end
				if PartyWindow.OwnedNameRef and PartyWindow.OwnedNameRef[mid] and WindowData.MobileName and WindowData.MobileName.Type then
					if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileNameToGC then
						Artemis.DataStore.HandOffMobileNameToGC(mid, true)
					else
						pcall(UnregisterWindowData, WindowData.MobileName.Type, mid)
					end
				end
			end
			if PartyWindow.OwnedStatusRef then PartyWindow.OwnedStatusRef[mid] = nil end
			if PartyWindow.OwnedColorRef  then PartyWindow.OwnedColorRef[mid]  = nil end
			if PartyWindow.OwnedNameRef   then PartyWindow.OwnedNameRef[mid]   = nil end
			PartyWindow.RegisteredMobs[mid] = nil
		elseif not keep[mid] then
			-- Mobile is still used elsewhere; hand off our owned refs safely without stripping active users
			if PartyWindow.OwnedStatusRef and PartyWindow.OwnedStatusRef[mid] and Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileStatusToGC then
				Artemis.DataStore.HandOffMobileStatusToGC(mid, true)
			end
			if PartyWindow.OwnedStatusRef then PartyWindow.OwnedStatusRef[mid] = nil end
			if PartyWindow.OwnedColorRef  then PartyWindow.OwnedColorRef[mid]  = nil end
			if PartyWindow.OwnedNameRef   then PartyWindow.OwnedNameRef[mid]   = nil end
			PartyWindow.RegisteredMobs[mid] = nil
		end
	end
end

local function IsValidCachedEnemyName(str)
	if type(str) ~= "string" then return false end
	local s = TrimString(str)
	if s == "" or s == "Enemy" then return false end
	if string.find(s, "^Target #") then return false end
	return true
end

function PartySync.CacheEnemyName(enemyId, nameStr)
	enemyId = tonumber(enemyId) or 0
	if enemyId <= 0 or not IsValidCachedEnemyName(nameStr) then return end
	local clean = TrimString(nameStr)
	if PartySync.EnemyNameCache[enemyId] == nil then
		local order = PartySync.EnemyNameOrder
		order[#order + 1] = enemyId
		local cap = PartySync.ENEMY_NAME_CAP or 64
		while #order > cap do
			local oldId = table.remove(order, 1)
			if oldId then
				PartySync.EnemyNameCache[oldId] = nil
			end
		end
	end
	PartySync.EnemyNameCache[enemyId] = clean
end

function PartySync.GetCachedEnemyName(enemyId, fallbackStr)
	enemyId = tonumber(enemyId) or 0
	if enemyId > 0 then
		local live = PartyWindow.GetMobileNameStr(enemyId)
		if IsValidCachedEnemyName(live) then
			return live
		end
		local cached = PartySync.EnemyNameCache[enemyId]
		if IsValidCachedEnemyName(cached) then
			return cached
		end
	end
	if IsValidCachedEnemyName(fallbackStr) then
		return TrimString(fallbackStr)
	end
	return "敵ターゲット"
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
	if rawStr ~= "" then
		PartySync.CacheEnemyName(mobileId, rawStr)
		if mobileId == GetPlayerId() and Artemis and Artemis.ResolvePlayerStreamerAlias then
			return tostring(Artemis.ResolvePlayerStreamerAlias(rawStr, mobileId))
		end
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

local NOTORIETY_COLORS_LIGHT = {
	[1] = { r = 18,  g = 96,  b = 176 }, -- Innocent (Deep Blue on Light)
	[2] = { r = 16,  g = 126, b = 46  }, -- Friend / Party / Guild (Deep Green on Light)
	[3] = { r = 68,  g = 74,  b = 84  }, -- Neutral Animal / Grey
	[4] = { r = 68,  g = 74,  b = 84  }, -- Criminal
	[5] = { r = 188, g = 88,  b = 14  }, -- Enemy (Deep Orange)
	[6] = { r = 196, g = 28,  b = 32  }, -- Murderer / Monster (Deep Red)
	[7] = { r = 152, g = 112, b = 10  }, -- Invulnerable (Deep Gold)
}

local function GetBaseScale()
	return (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
end

local function GetPartyThemePalette()
	-- BUG-142: Fixed Modern Dark Palette unified with PlayerHUD / TargetWindow / ChatWindow / Hotbar
	-- Immune to the 7-theme Light/Dark toggles for maximum combat readability.
	return {
		isLight          = false,
		dockBg           = { r = 12,  g = 16,  b = 23  },
		dockBgAlpha      = 0.94,
		slotBg           = { r = 14,  g = 20,  b = 30  },
		slotBgAlpha      = 0.95,
		slotBorder       = { r = 52,  g = 64,  b = 82  },
		lowerBg          = { r = 10,  g = 14,  b = 21  },
		lowerBgAlpha     = 0.96,
		lowerSharedBg    = { r = 34,  g = 24,  b = 12  },
		divider          = { r = 34,  g = 44,  b = 61  },
		portWell         = { r = 11,  g = 15,  b = 22  },
		trough           = { r = 11,  g = 15,  b = 22  },
		textPrimary      = { r = 232, g = 240, b = 252 },
		textSecondary    = { r = 166, g = 182, b = 206 },
		textAccent       = { r = 135, g = 210, b = 255 },
		textMuted        = { r = 104, g = 118, b = 140 },
		numBg            = { r = 10,  g = 14,  b = 21  },
		selfCardBg       = { r = 14,  g = 20,  b = 30  },
		selfCardBorder   = { r = 46,  g = 72,  b = 106 },
		selfTagBg        = { r = 18,  g = 46,  b = 68  },
		selfTagTxt       = { r = 104, g = 216, b = 255 },
		selfNameActive   = { r = 185, g = 236, b = 255 },
		sharedCardBg     = { r = 24,  g = 18,  b = 24  },
		sharedCardBorder = { r = 108, g = 74,  b = 52  },
		sharedTagBg      = { r = 56,  g = 38,  b = 14  },
		sharedTagTxt     = { r = 255, g = 196, b = 88  },
		sharedNameNormal = { r = 255, g = 196, b = 136 },
		sharedNameSync   = { r = 255, g = 232, b = 102 },
		enemyNameNormal  = { r = 255, g = 168, b = 132 },
		enemyNameShared  = { r = 255, g = 216, b = 96  },
		enemyNameOor     = { r = 154, g = 166, b = 186 },
		stateNormal      = { r = 205, g = 218, b = 236 },
		stateMid         = { r = 255, g = 206, b = 92  },
		stateLow         = { r = 255, g = 98,  b = 98  },
		lockUnlockedBg   = { r = 18,  g = 24,  b = 36  },
		lockUnlockedBdr  = { r = 64,  g = 78,  b = 98  },
	}
end

function PartyWindow.GetBarStyle()
	local st = PartySync and PartySync.Config and PartySync.Config.BarStyle
	if st == PartyWindow.BAR_STYLES.STANDARD then
		return PartyWindow.BAR_STYLES.STANDARD
	end
	return PartyWindow.BAR_STYLES.COMPACT
end

function PartyWindow.GetBarStyleSpec(styleKey)
	local k = styleKey or PartyWindow.GetBarStyle()
	return PartyWindow.BAR_STYLE_SPECS[k] or PartyWindow.BAR_STYLE_SPECS.compact
end

function PartyWindow.ApplyStyleConstants(styleKey)
	local spec = PartyWindow.GetBarStyleSpec(styleKey)
	PartyWindow.BASE_BAR_W       = spec.barW
	PartyWindow.BASE_BAR_H_FULL  = spec.barHFull
	PartyWindow.BASE_BAR_H_UPPER = spec.barHUpper
	PartyWindow.HP_BAR_MAX_W     = spec.hp.w
	PartyWindow.ENEMY_BAR_MAX_W  = spec.enemyBarMaxW
	PartyWindow.DOCK_MIN_W       = spec.dockMinW
	PartyHealthBar.WIDTH         = spec.barW
	PartyHealthBar.HEIGHT        = spec.barHFull
	return spec
end

local function SyncSlotLabelScales(barWin, effScale, styleKey)
	if not barWin or not DoesWindowNameExist(barWin) then return end
	local s = (tonumber(effScale) and effScale > 0) and effScale or 1.0
	local spec = PartyWindow.GetBarStyleSpec(styleKey)
	local numScale = (spec.key == "standard") and 0.54 or 0.50
	local entries = {
		{ suffix = "Number",         fontScale = numScale,            w = spec.numSize,    h = spec.numSize    },
		{ suffix = "NumberShadow",   fontScale = numScale,            w = spec.numSize,    h = spec.numSize    },
		{ suffix = "Name",           fontScale = spec.nameScale,      w = spec.nameW,      h = spec.nameH      },
		{ suffix = "StateTag",       fontScale = spec.stateScale,     w = spec.stateW,     h = spec.stateH     },
		{ suffix = "LowerEnemyName", fontScale = spec.enemyNameScale, w = spec.enemyNameW, h = spec.enemyNameH },
		{ suffix = "LowerEnemyPct",  fontScale = spec.enemyPctScale,  w = spec.enemyPctW,  h = spec.enemyPctH  },
	}
	for i = 1, #entries do
		local sp = entries[i]
		local lbl = barWin .. sp.suffix
		if DoesWindowNameExist(lbl) then
			local fs = sp.fontScale
			WindowSetScale(lbl, s * fs)
			WindowSetDimensions(lbl, math.floor((sp.w / fs) + 0.5), math.floor((sp.h / fs) + 0.5))
		end
	end
end

local function PositionSlotBarGroup(win, prefix, g)
	local trough = win .. prefix .. "Trough"
	local fill   = win .. prefix .. "Fill"
	local gloss  = win .. prefix .. "Gloss"
	local spark  = win .. prefix .. "Spark"
	if DoesWindowNameExist(trough) then
		WindowClearAnchors(trough)
		WindowAddAnchor(trough, "topleft", win, "topleft", g.x, g.y)
		WindowSetDimensions(trough, g.w, g.h)
	end
	if DoesWindowNameExist(fill) then
		WindowSetDimensions(fill, g.w, g.h)
	end
	if DoesWindowNameExist(gloss) then
		WindowSetDimensions(gloss, g.w, g.glossH)
	end
	if DoesWindowNameExist(spark) then
		WindowSetDimensions(spark, 2, g.h)
	end
end

local function ApplySlotStyleLayout(win, styleKey, showLower, effScale)
	if not win or not DoesWindowNameExist(win) then return end
	local spec = PartyWindow.GetBarStyleSpec(styleKey)
	local barH = showLower and spec.barHFull or spec.barHUpper

	WindowSetDimensions(win, spec.barW, barH)

	if DoesWindowNameExist(win .. "NotoAccent") then
		WindowSetShowing(win .. "NotoAccent", spec.showNotoAccent == true)
		WindowSetDimensions(win .. "NotoAccent", 2, math.max(10, barH - 2))
	end
	if DoesWindowNameExist(win .. "PortDivider") then
		WindowClearAnchors(win .. "PortDivider")
		WindowAddAnchor(win .. "PortDivider", "topleft", win, "topleft", spec.divX, 1)
		WindowSetDimensions(win .. "PortDivider", 1, math.max(10, barH - 2))
	end
	if DoesWindowNameExist(win .. "HoverOverlay") then
		local hoverH = showLower and (spec.lowerY - 1) or (barH - 2)
		WindowSetDimensions(win .. "HoverOverlay", spec.barW - 2, math.max(10, hoverH))
	end

	-- Circular Portrait Well / 64-seg Avatar / BUG-132 Soft-Bloom Ring (128x128 normalized idiom)
	local wellY = math.floor((barH - spec.wellDiam) * 0.5)
	local wellW = win .. "PortraitWell"
	local portW = win .. "Portrait"
	local ringW = win .. "PortraitRing"
	if DoesWindowNameExist(wellW) then
		WindowClearAnchors(wellW)
		WindowAddAnchor(wellW, "topleft", win, "topleft", spec.wellX, wellY)
		WindowSetDimensions(wellW, spec.wellDiam, spec.wellDiam)
		DynamicImageSetTextureDimensions(wellW, 128, 128)
		DynamicImageSetTextureScale(wellW, 1.0)
		DynamicImageSetTexture(wellW, "artemis_hud_circle_aa", 0, 0)
		WindowSetTintColor(wellW, 11, 15, 22)
		WindowSetAlpha(wellW, 1.0)
		WindowSetShowing(wellW, true)
	end
	if DoesWindowNameExist(portW) then
		WindowSetDimensions(portW, spec.portDiam, spec.portDiam)
	end
	if DoesWindowNameExist(ringW) then
		WindowClearAnchors(ringW)
		WindowAddAnchor(ringW, "center", wellW, "center", 0, 0)
		WindowSetDimensions(ringW, spec.ringDiam, spec.ringDiam)
		DynamicImageSetTextureDimensions(ringW, 128, 128)
		DynamicImageSetTextureScale(ringW, 1.0)
		DynamicImageSetTexture(ringW, "artemis_hud_ring_aa", 0, 0)
		WindowSetShowing(ringW, true)
	end

	-- Slot Number Badge (bottom-left of portrait zone)
	if DoesWindowNameExist(win .. "NumberBg") then
		WindowClearAnchors(win .. "NumberBg")
		WindowAddAnchor(win .. "NumberBg", "topleft", win, "topleft", spec.numX, barH - spec.numSize - 2)
		WindowSetDimensions(win .. "NumberBg", spec.numSize, spec.numSize)
	end

	-- 3-Stack Quick-Cast Buttons (Red / Green / Blue)
	local qBtns = { "RedButton", "GreenButton", "BlueButton" }
	for qi = 1, 3 do
		local qb = win .. qBtns[qi]
		if DoesWindowNameExist(qb) then
			WindowClearAnchors(qb)
			WindowAddAnchor(qb, "topleft", win, "topleft", spec.qBtnX, spec.qBtnYs[qi])
			WindowSetDimensions(qb, spec.qBtnW, spec.qBtnH)
		end
	end

	-- Caller Mark, Name, StateTag, Crown, Pull-out Gem
	if DoesWindowNameExist(win .. "CallerBtn") then
		WindowClearAnchors(win .. "CallerBtn")
		WindowAddAnchor(win .. "CallerBtn", "topleft", win, "topleft", spec.callerX, spec.callerY)
		WindowSetDimensions(win .. "CallerBtn", spec.callerSize, spec.callerSize)
		if DoesWindowNameExist(win .. "CallerBtnIcon") then
			WindowSetDimensions(win .. "CallerBtnIcon", spec.callerSize, spec.callerSize)
			DynamicImageSetTextureDimensions(win .. "CallerBtnIcon", 64, 64)
			DynamicImageSetTextureScale(win .. "CallerBtnIcon", 1.0)
		end
	end
	if DoesWindowNameExist(win .. "Name") then
		WindowClearAnchors(win .. "Name")
		WindowAddAnchor(win .. "Name", "topleft", win, "topleft", spec.nameX, spec.nameY)
	end
	if DoesWindowNameExist(win .. "StateTag") then
		WindowClearAnchors(win .. "StateTag")
		WindowAddAnchor(win .. "StateTag", "topright", win, "topright", spec.stateOffX, spec.stateY)
	end
	if DoesWindowNameExist(win .. "Crown") then
		WindowClearAnchors(win .. "Crown")
		WindowAddAnchor(win .. "Crown", "topright", win, "topright", spec.crownOffX, spec.crownY)
		WindowSetDimensions(win .. "Crown", spec.crownSize, spec.crownSize)
		DynamicImageSetTextureDimensions(win .. "Crown", 64, 64)
		DynamicImageSetTextureScale(win .. "Crown", 1.0)
	end
	if DoesWindowNameExist(win .. "CloseButton") then
		WindowClearAnchors(win .. "CloseButton")
		WindowAddAnchor(win .. "CloseButton", "topright", win, "topright", spec.gemOffX, spec.gemY)
	end

	-- Status Bars (HP / Mana / Stam)
	PositionSlotBarGroup(win, "Hp",   spec.hp)
	PositionSlotBarGroup(win, "Mana", spec.mana)
	PositionSlotBarGroup(win, "Stam", spec.stam)

	-- Right-Aligned Lower Target Strip (v2)
	local low = win .. "Lower"
	if DoesWindowNameExist(low) then
		WindowClearAnchors(low)
		WindowAddAnchor(low, "topleft", win, "topleft", spec.lowerX, spec.lowerY)
		WindowSetDimensions(low, spec.lowerW, spec.lowerH)
		WindowSetShowing(low, showLower == true)
		if DoesWindowNameExist(low .. "Divider") then
			WindowSetDimensions(low .. "Divider", spec.lowerW, 1)
		end
		if DoesWindowNameExist(low .. "BG") then
			WindowSetDimensions(low .. "BG", spec.lowerW, spec.lowerH - 1)
		end
		if DoesWindowNameExist(low .. "HitBtn") then
			WindowSetDimensions(low .. "HitBtn", spec.lowerW, spec.lowerH - 1)
		end
		if DoesWindowNameExist(low .. "Arrow") then
			WindowClearAnchors(low .. "Arrow")
			WindowAddAnchor(low .. "Arrow", "topleft", low, "topleft", spec.arrowX, spec.arrowY)
			WindowSetDimensions(low .. "Arrow", spec.arrowSize, spec.arrowSize)
			DynamicImageSetTextureDimensions(low .. "Arrow", 64, 64)
			DynamicImageSetTextureScale(low .. "Arrow", 1.0)
		end
		if DoesWindowNameExist(low .. "EnemyPct") then
			WindowClearAnchors(low .. "EnemyPct")
			WindowAddAnchor(low .. "EnemyPct", "topright", low, "topright", spec.enemyPctOffX, spec.enemyPctY)
		end
		if DoesWindowNameExist(low .. "HpTrough") then
			WindowClearAnchors(low .. "HpTrough")
			WindowAddAnchor(low .. "HpTrough", "topleft", low, "topleft", spec.enemyBarX, spec.enemyBarY)
			WindowSetDimensions(low .. "HpTrough", spec.enemyBarMaxW, spec.enemyBarH)
		end
		if DoesWindowNameExist(low .. "HpFill") then
			WindowSetDimensions(low .. "HpFill", spec.enemyBarMaxW, spec.enemyBarH)
		end
	end

	local sc = effScale
	if not sc or sc <= 0 then
		sc = (WindowGetScale and WindowGetScale(win)) or GetBaseScale()
	end
	SyncSlotLabelScales(win, sc, spec.key)
end

local function ApplySlotStaticTheme(win, p)
	if not win or not DoesWindowNameExist(win) then return end
	p = p or GetPartyThemePalette()
	local BP = PartyWindow.BAR_PALETTES
	if DoesWindowNameExist(win .. "HpTrough") then
		WindowSetTintColor(win .. "HpTrough", BP.HP_NORMAL.track.r, BP.HP_NORMAL.track.g, BP.HP_NORMAL.track.b)
		WindowSetAlpha(win .. "HpTrough", 0.96)
	end
	if DoesWindowNameExist(win .. "ManaTrough") then
		WindowSetTintColor(win .. "ManaTrough", BP.MANA.track.r, BP.MANA.track.g, BP.MANA.track.b)
		WindowSetAlpha(win .. "ManaTrough", 0.96)
	end
	if DoesWindowNameExist(win .. "ManaFill") then
		WindowSetTintColor(win .. "ManaFill", BP.MANA.fill.r, BP.MANA.fill.g, BP.MANA.fill.b)
		WindowSetAlpha(win .. "ManaFill", 1.0)
	end
	if DoesWindowNameExist(win .. "ManaGloss") then
		WindowSetTintColor(win .. "ManaGloss", BP.MANA.gloss.r, BP.MANA.gloss.g, BP.MANA.gloss.b)
		WindowSetAlpha(win .. "ManaGloss", BP.MANA.gloss.a)
	end
	if DoesWindowNameExist(win .. "ManaSpark") then
		WindowSetTintColor(win .. "ManaSpark", BP.MANA.spark.r, BP.MANA.spark.g, BP.MANA.spark.b)
		WindowSetAlpha(win .. "ManaSpark", BP.MANA.spark.a)
		WindowSetShowing(win .. "ManaSpark", false)
	end
	if DoesWindowNameExist(win .. "StamTrough") then
		WindowSetTintColor(win .. "StamTrough", BP.STAM.track.r, BP.STAM.track.g, BP.STAM.track.b)
		WindowSetAlpha(win .. "StamTrough", 0.96)
	end
	if DoesWindowNameExist(win .. "StamFill") then
		WindowSetTintColor(win .. "StamFill", BP.STAM.fill.r, BP.STAM.fill.g, BP.STAM.fill.b)
		WindowSetAlpha(win .. "StamFill", 1.0)
	end
	if DoesWindowNameExist(win .. "StamGloss") then
		WindowSetTintColor(win .. "StamGloss", BP.STAM.gloss.r, BP.STAM.gloss.g, BP.STAM.gloss.b)
		WindowSetAlpha(win .. "StamGloss", BP.STAM.gloss.a)
	end
	if DoesWindowNameExist(win .. "StamSpark") then
		WindowSetTintColor(win .. "StamSpark", BP.STAM.spark.r, BP.STAM.spark.g, BP.STAM.spark.b)
		WindowSetAlpha(win .. "StamSpark", BP.STAM.spark.a)
		WindowSetShowing(win .. "StamSpark", false)
	end
	if DoesWindowNameExist(win .. "HpSpark") then
		WindowSetShowing(win .. "HpSpark", false)
	end
	if DoesWindowNameExist(win .. "LowerHpTrough") then
		WindowSetTintColor(win .. "LowerHpTrough", p.trough.r, p.trough.g, p.trough.b)
		WindowSetAlpha(win .. "LowerHpTrough", 0.92)
	end
	if DoesWindowNameExist(win .. "BG") then
		WindowSetTintColor(win .. "BG", p.slotBg.r, p.slotBg.g, p.slotBg.b)
		WindowSetAlpha(win .. "BG", p.slotBgAlpha)
	end
	if DoesWindowNameExist(win .. "BGStripe") then
		WindowSetShowing(win .. "BGStripe", false)
	end
	if DoesWindowNameExist(win .. "PortDivider") then
		WindowSetTintColor(win .. "PortDivider", p.divider.r, p.divider.g, p.divider.b)
		WindowSetAlpha(win .. "PortDivider", 0.85)
	end
	if DoesWindowNameExist(win .. "PortraitWell") then
		WindowSetTintColor(win .. "PortraitWell", p.portWell.r, p.portWell.g, p.portWell.b)
		WindowSetAlpha(win .. "PortraitWell", 1.0)
	end
	if DoesWindowNameExist(win .. "NumberBg") then
		WindowSetTintColor(win .. "NumberBg", p.numBg.r, p.numBg.g, p.numBg.b)
		WindowSetAlpha(win .. "NumberBg", 0.92)
	end
	if DoesWindowNameExist(win .. "HoverOverlay") then
		WindowSetTintColor(win .. "HoverOverlay", 90, 175, 255)
		WindowSetAlpha(win .. "HoverOverlay", 0.0)
	end
	if DoesWindowNameExist(win .. "LowerDivider") then
		WindowSetTintColor(win .. "LowerDivider", p.divider.r, p.divider.g, p.divider.b)
		WindowSetAlpha(win .. "LowerDivider", 0.85)
	end
	if DoesWindowNameExist(win .. "LowerBG") then
		WindowSetTintColor(win .. "LowerBG", p.lowerBg.r, p.lowerBg.g, p.lowerBg.b)
		WindowSetAlpha(win .. "LowerBG", p.lowerBgAlpha)
	end
	if DoesWindowNameExist(win .. "ResizeGripMark") then
		WindowSetTintColor(win .. "ResizeGripMark", p.textAccent.r, p.textAccent.g, p.textAccent.b)
		WindowSetAlpha(win .. "ResizeGripMark", 0.72)
	end
end

function PartyWindow.SetBarStyle(styleKey)
	local targetStyle = (styleKey == PartyWindow.BAR_STYLES.STANDARD) and PartyWindow.BAR_STYLES.STANDARD or PartyWindow.BAR_STYLES.COMPACT
	PartySync.Config.BarStyle = targetStyle
	PartyWindow.ApplyStyleConstants(targetStyle)
	PartyWindow.SaveSettings()

	-- Re-layout all 10 pooled bars in-place without destroying/recreating windows (/reloadui-free)
	for i = 1, PartyWindow.MAX_MEMBERS do
		local barWin = PartyWindow.BAR_PREFIX .. tostring(i)
		local c = PartyWindow.SlotCache[i]
		if c then
			c.styleKey     = nil
			c.showLower    = nil
			c.barH         = nil
			c.hpW          = nil
			c.hpSpark      = nil
			c.hpColKey     = nil
			c.mpW          = nil
			c.mpSpark      = nil
			c.spW          = nil
			c.spSpark      = nil
			c.portraitSig  = nil
			c.ringKey      = nil
			c.lowerKey     = nil
			c.nameStr      = nil
			c.appliedScale = nil
		end
		if DoesWindowNameExist(barWin) then
			local mid = PartyWindow.SlotMobileId[i] or 0
			local showLower = (mid > 0) and PartyWindow.ShouldShowLowerStrip(mid) or true
			ApplySlotStyleLayout(barWin, targetStyle, showLower)
		end
	end

	PartyWindow.ApplyDockVisualState()
	PartyWindow.ReflowDock()
end

----------------------------------------------------------------
-- 6. 10-Slot PartyHealthBar Pool & Modern Dark v2 Card Renderer
----------------------------------------------------------------
function PartyWindow.EnsurePoolAllocated()
	if PartyWindow.PoolAllocated then return end
	local p = GetPartyThemePalette()
	local baseScale = GetBaseScale()
	local styleKey = PartyWindow.GetBarStyle()
	PartyWindow.ApplyStyleConstants(styleKey)
	local labelSuffixes = { "Number", "NumberShadow", "Name", "StateTag", "LowerEnemyName", "LowerEnemyPct" }
	for i = 1, PartyWindow.MAX_MEMBERS do
		local win = PartyWindow.BAR_PREFIX .. tostring(i)
		if not DoesWindowNameExist(win) then
			pcall(CreateWindowFromTemplate, win, "ArtemisPartyBarTemplate", "Root")
		end
		if DoesWindowNameExist(win) then
			WindowSetShowing(win, false)
			WindowSetId(win, 0)
			for sIdx = 1, #labelSuffixes do
				local lbl = win .. labelSuffixes[sIdx]
				if DoesWindowNameExist(lbl) then
					LabelSetFont(lbl, "UO_DefaultText", 12)
				end
			end
			if DoesWindowNameExist(win .. "Number") then
				LabelSetText(win .. "Number", W(tostring(i)))
			end
			if DoesWindowNameExist(win .. "NumberShadow") then
				LabelSetText(win .. "NumberShadow", W(tostring(i)))
			end
			ApplySlotStyleLayout(win, styleKey, true, baseScale)
			ApplySlotStaticTheme(win, p)
		end
		PartyWindow.SlotMobileId[i] = 0
		PartyWindow.SlotCache[i]    = {}
	end
	PartyWindow.PoolAllocated = true
end

function PartyHealthBar.HasWindow(mobileId)
	local mid = tonumber(mobileId) or 0
	if mid <= 0 then return false end
	return (PartyHealthBar.hasWindow[mid] == true) or false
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
	if (tonumber(PartySync.Config.LowerStripMode) or 0) == 0 then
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

local function UpdateSlotPortrait(win, mobileId, cache, portDiam)
	local portWin = win .. "Portrait"
	if not DoesWindowNameExist(portWin) then return end

	portDiam = tonumber(portDiam) or 32
	local inSight = (mobileId == GetPlayerId()) or (IsMobile and IsMobile(mobileId))
	if not inSight then
		if cache.portraitShown ~= false then
			WindowSetShowing(portWin, false)
			cache.portraitShown = false
		end
		return
	end

	-- BUG-577 (PB-14): Only temporarily register Paperdoll when SystemData.PaperdollTexture[mobileId] is missing
	local texData = SystemData and SystemData.PaperdollTexture and SystemData.PaperdollTexture[mobileId]
	local tempReg = false
	if not texData and WindowData and WindowData.Paperdoll and not WindowData.Paperdoll[mobileId] then
		pcall(RegisterWindowData, WindowData.Paperdoll.Type, mobileId)
		tempReg = true
		texData = SystemData and SystemData.PaperdollTexture and SystemData.PaperdollTexture[mobileId]
	end
	local mobData = nil
	if Interface and Interface.GetMobileData then
		local ok, md = pcall(Interface.GetMobileData, mobileId, true)
		if ok then mobData = md end
	end
	if not mobData and WindowData and WindowData.MobileStatus then
		mobData = WindowData.MobileStatus[mobileId]
	end

	if texData then
		local isLeg = (tonumber(texData.IsLegacy) == 1) and 1 or 0
		local xOff  = tonumber(texData.xOffset) or 0
		local yOff  = tonumber(texData.yOffset) or 0
		local ox, oy, sc
		if isLeg == 1 then
			-- Classic 2D Paperdoll face center coordinates (matching PlayerHUD / TargetWindow)
			ox = -88 - xOff
			oy = 14 - yOff
			sc = portDiam / 58.0
		else
			local race   = (mobData and tonumber(mobData.Race)) or 1
			local gender = (mobData and tonumber(mobData.Gender)) or 0
			ox = -xOff
			oy = -yOff
			if race == 3 then -- Gargoyle
				if gender == 1 then oy = oy - 212 else ox = ox - 11; oy = oy - 193 end
			else -- Human / Elf
				if gender == 1 then oy = oy - 205 else ox = ox - 11; oy = oy - 195 end
			end
			sc = portDiam / 104.0
		end
		local sig = string.format("%d:%d:%d:%d:%d", mobileId, portDiam, isLeg, ox, oy)
		if cache.portraitSig ~= sig then
			WindowSetDimensions(portWin, portDiam, portDiam)
			if CircleImageSetTextureScale then
				pcall(CircleImageSetTextureScale, portWin, sc)
			end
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

-- Diff-cached gloss + spark stat bar updater (zero combat allocation)
local function UpdatePartyStatBar(win, prefix, curVal, maxVal, inSight, isDead, barGeom, pal, cache, keyW, keySpark)
	local fillWin  = win .. prefix .. "Fill"
	local glossWin = win .. prefix .. "Gloss"
	local sparkWin = win .. prefix .. "Spark"
	if not DoesWindowNameExist(fillWin) then return end

	local active = (maxVal > 0 and inSight and not isDead)
	local ratio  = active and Clamp(curVal / maxVal, 0, 1) or 0
	local fillW  = active and math.floor(ratio * barGeom.w + 0.5) or 0
	local showSpark = (ratio > 0.02 and ratio < 0.995 and fillW >= 4)

	if cache[keyW] ~= fillW then
		cache[keyW] = fillW
		if fillW <= 0 then
			WindowSetShowing(fillWin, false)
			if DoesWindowNameExist(glossWin) then WindowSetShowing(glossWin, false) end
		else
			WindowSetShowing(fillWin, true)
			WindowSetDimensions(fillWin, fillW, barGeom.h)
			if DoesWindowNameExist(glossWin) then
				WindowSetShowing(glossWin, true)
				WindowSetDimensions(glossWin, fillW, barGeom.glossH)
			end
		end
	end
	if cache[keySpark] ~= showSpark then
		cache[keySpark] = showSpark
		if DoesWindowNameExist(sparkWin) then
			WindowSetShowing(sparkWin, showSpark)
		end
	end
end

-- BUG-045: Generic PartyHealthBar slot refresh hook registry for extensions
PartyHealthBar.RefreshHooks = PartyHealthBar.RefreshHooks or {}
function PartyHealthBar.RegisterRefreshHook(id, fn)
	if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return end
	PartyHealthBar.RefreshHooks[id] = fn
end
function PartyHealthBar.UnregisterRefreshHook(id)
	if type(id) == "string" then
		PartyHealthBar.RefreshHooks[id] = nil
	end
end

-- BUG-591: Default UI parity (PartyHealthBar.lua:309-316) — resolve member vitals with 100% (1/1) fallback
-- when 0xA2 (mana) / 0xA3 (stamina) have not yet arrived (MaxMana=0 / MaxStamina=0) and member is alive.
function PartyHealthBar.ResolveMemberVitals(mobileId, isSelf)
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	local curHp, maxHp, curMp, maxMp, curSp, maxSp, isDead = 0, 0, 0, 0, 0, 0, false

	if isSelf and WindowData and WindowData.PlayerStatus then
		local ps = WindowData.PlayerStatus
		local psMaxHp = tonumber(ps.MaxHealth) or 0
		if psMaxHp > 0 then
			curHp = tonumber(ps.CurrentHealth)  or 0
			maxHp = psMaxHp
			curMp = tonumber(ps.CurrentMana)    or 0
			maxMp = (tonumber(ps.MaxMana) or 0) > 0 and tonumber(ps.MaxMana) or 100
			curSp = tonumber(ps.CurrentStamina) or 0
			maxSp = (tonumber(ps.MaxStamina) or 0) > 0 and tonumber(ps.MaxStamina) or 100
			isDead = (curHp <= 0 and maxHp > 0)
		elseif ms then
			curHp = tonumber(ms.CurrentHealth) or 0
			maxHp = (tonumber(ms.MaxHealth) or 0) > 0 and tonumber(ms.MaxHealth) or 0
			isDead = (ms.IsDead == true) or (maxHp > 0 and curHp <= 0)
			local msMaxMp = tonumber(ms.MaxMana) or 0
			local msMaxSp = tonumber(ms.MaxStamina) or 0
			if msMaxMp > 0 then
				curMp = tonumber(ms.CurrentMana) or 0
				maxMp = msMaxMp
			elseif not isDead then
				curMp = 1
				maxMp = 1
			end
			if msMaxSp > 0 then
				curSp = tonumber(ms.CurrentStamina) or 0
				maxSp = msMaxSp
			elseif not isDead then
				curSp = 1
				maxSp = 1
			end
		end
	else
		-- R-01-103: Per-stat live MobileStatus vs Artemis PeerVitals fallback (eliminates stale pre-party 72%/0/0 snapshots)
		local pv   = PartySync.PeerVitals and PartySync.PeerVitals[mobileId] or nil
		local pvAt = (pv and tonumber(pv.updatedAt)) or -1
		local hpAt = (PartyWindow.LiveHpAt and tonumber(PartyWindow.LiveHpAt[mobileId])) or -1
		local mpAt = (PartyWindow.LiveMpAt and tonumber(PartyWindow.LiveMpAt[mobileId])) or -1
		local spAt = (PartyWindow.LiveSpAt and tonumber(PartyWindow.LiveSpAt[mobileId])) or -1

		local msMaxHp = (ms and tonumber(ms.MaxHealth))  or 0
		local msMaxMp = (ms and tonumber(ms.MaxMana))    or 0
		local msMaxSp = (ms and tonumber(ms.MaxStamina)) or 0

		if ms and msMaxHp > 0 and (hpAt >= pvAt or not (pv and (tonumber(pv.maxHp) or 0) > 0)) then
			curHp = tonumber(ms.CurrentHealth) or 0
			maxHp = msMaxHp
		elseif pv and (tonumber(pv.maxHp) or 0) > 0 then
			curHp = tonumber(pv.curHp) or 0
			maxHp = tonumber(pv.maxHp) or 100
		elseif ms and msMaxHp > 0 then
			curHp = tonumber(ms.CurrentHealth) or 0
			maxHp = msMaxHp
		end

		isDead = (ms and ms.IsDead == true) or (maxHp > 0 and curHp <= 0)

		if ms and msMaxMp > 0 and (mpAt >= pvAt or not (pv and (tonumber(pv.maxMp) or 0) > 0)) then
			curMp = tonumber(ms.CurrentMana) or 0
			maxMp = msMaxMp
		elseif pv and (tonumber(pv.maxMp) or 0) > 0 then
			curMp = tonumber(pv.curMp) or 0
			maxMp = tonumber(pv.maxMp) or 100
		elseif ms and msMaxMp > 0 then
			curMp = tonumber(ms.CurrentMana) or 0
			maxMp = msMaxMp
		elseif not isDead then
			-- 0xA2 not yet received while alive -> fill 100% until server sends real mana update
			curMp = 1
			maxMp = 1
		end

		if ms and msMaxSp > 0 and (spAt >= pvAt or not (pv and (tonumber(pv.maxSp) or 0) > 0)) then
			curSp = tonumber(ms.CurrentStamina) or 0
			maxSp = msMaxSp
		elseif pv and (tonumber(pv.maxSp) or 0) > 0 then
			curSp = tonumber(pv.curSp) or 0
			maxSp = tonumber(pv.maxSp) or 100
		elseif ms and msMaxSp > 0 then
			curSp = tonumber(ms.CurrentStamina) or 0
			maxSp = msMaxSp
		elseif not isDead then
			-- 0xA3 not yet received while alive -> fill 100% until server sends real stamina update
			curSp = 1
			maxSp = 1
		end
	end

	return curHp, maxHp, curMp, maxMp, curSp, maxSp, isDead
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
		-- R-01-103: Clear all visual cache keys when a slot binds to a different mobileId
		cache.boundId       = mobileId
		cache.portraitSig   = nil
		cache.portraitShown = nil
		cache.ringKey       = nil
		cache.barH          = nil
		cache.styleKey      = nil
		cache.showLower     = nil
		cache.showGrip      = nil
		cache.isLeader      = nil
		cache.isCaller      = nil
		cache.nameStr       = nil
		cache.nameW         = nil
		cache.nameColorKey  = nil
		cache.hpW           = nil
		cache.hpSpark       = nil
		cache.mpW           = nil
		cache.mpSpark       = nil
		cache.spW           = nil
		cache.spSpark       = nil
		cache.hpColKey      = nil
		cache.stateStr      = nil
		cache.bdrKey        = nil
		cache.lowerKey      = nil
	end

	PartyWindow.EnsureMobileRegistered(mobileId)

	local styleKey   = PartyWindow.GetBarStyle()
	local spec       = PartyWindow.GetBarStyleSpec(styleKey)
	local isDetached = PartyWindow.IsMemberDetached(mobileId)
	local showLower  = PartyWindow.ShouldShowLowerStrip(mobileId)
	local barH       = showLower and spec.barHFull or spec.barHUpper
	if cache.styleKey ~= styleKey or cache.showLower ~= showLower or cache.barH ~= barH then
		ApplySlotStyleLayout(win, styleKey, showLower)
		cache.styleKey  = styleKey
		cache.showLower = showLower
		cache.barH      = barH
		cache.hpW       = nil
		cache.hpSpark   = nil
		cache.mpW       = nil
		cache.mpSpark   = nil
		cache.spW       = nil
		cache.spSpark   = nil
		cache.lowerKey  = nil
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
	local curHp, maxHp, curMp, maxMp, curSp, maxSp, isDead = PartyHealthBar.ResolveMemberVitals(mobileId, isSelf)

	PartyHealthBar.windowDisabled[mobileId] = (not inSight)

	local rawName = PartyWindow.GetMobileNameStr(mobileId)
	if rawName == "" then
		rawName = "Member #" .. tostring(slotIdx)
	end
	-- BUG-207: PartyWindow.GetMobileNameStr already applies ResolvePlayerStreamerAlias when rawStr ~= ""
	local dispNameW = W(rawName)
	local dispNameS = S(dispNameW)
	if Artemis and Artemis.UI and Artemis.UI.FitTextToWidth then
		dispNameS = Artemis.UI.FitTextToWidth(dispNameS, "UO_DefaultText", spec.nameScale, spec.nameW, "..")
		dispNameW = W(dispNameS)
	end
	local nameCacheKey = styleKey .. ":" .. rawName
	if (cache.nameStr ~= nameCacheKey or cache.nameW ~= dispNameW) and DoesWindowNameExist(win .. "Name") then
		LabelSetText(win .. "Name", dispNameW)
		cache.nameStr = nameCacheKey
		cache.nameW   = dispNameW
	end

	local p = GetPartyThemePalette()
	local noto = isSelf and 2 or GetAccurateNotoriety(mobileId)
	local nCol = NOTORIETY_COLORS[noto] or NOTORIETY_COLORS[2]
	local nameColorKey = string.format("%d:%s", noto, tostring(inSight))
	if cache.nameColorKey ~= nameColorKey and DoesWindowNameExist(win .. "Name") then
		if inSight then
			if noto == 1 then
				-- BUG-149: Natural high-contrast blue (#68ACFF) on dark #0C1017
				LabelSetTextColor(win .. "Name", 104, 172, 255)
			else
				LabelSetTextColor(win .. "Name", nCol.r, nCol.g, nCol.b)
			end
		else
			LabelSetTextColor(win .. "Name", p.enemyNameOor.r, p.enemyNameOor.g, p.enemyNameOor.b)
		end
		cache.nameColorKey = nameColorKey
	end

	-- BUG-132 / BUG-142: Notoriety-Linked Soft-Bloom Portrait Ring & Compact Left Accent Bar
	local auraOn = (PartySync.Config.AuraEnabled ~= false)
	local ringKey = string.format("%d:%s:%s:%s:%s", noto, tostring(inSight), tostring(isDead), tostring(auraOn), styleKey)
	if cache.ringKey ~= ringKey then
		local rCol = auraOn and nCol or { r = 78, g = 88, b = 104 }
		local ringAlpha = (inSight and not isDead) and (auraOn and 1.0 or 0.65) or 0.42
		if DoesWindowNameExist(win .. "PortraitRing") then
			WindowSetTintColor(win .. "PortraitRing", rCol.r, rCol.g, rCol.b)
			WindowSetAlpha(win .. "PortraitRing", ringAlpha)
		end
		if DoesWindowNameExist(win .. "NotoAccent") then
			WindowSetTintColor(win .. "NotoAccent", rCol.r, rCol.g, rCol.b)
			WindowSetAlpha(win .. "NotoAccent", (inSight and not isDead) and 0.96 or 0.45)
		end
		cache.ringKey = ringKey
	end

	-- Circular Paperdoll Portrait (scales smoothly to 38px Standard / 32px Compact)
	UpdateSlotPortrait(win, mobileId, cache, spec.portDiam)

	-- State Tag (DEAD / 圏外 / HP%)
	local stateStr = ""
	local stCol    = p.stateNormal
	if isDead then
		stateStr = "DEAD"
		stCol    = p.stateLow
	elseif not inSight then
		stateStr = "圏外"
		stCol    = p.enemyNameOor
	elseif maxHp > 0 then
		local hpPct = Clamp(math.floor((curHp / maxHp) * 100 + 0.5), 0, 100)
		stateStr = tostring(hpPct) .. "%"
		if hpPct <= 35 then
			stCol = p.stateLow
		elseif hpPct <= 65 then
			stCol = p.stateMid
		end
	end
	local stateKey = string.format("%s:%d:%d:%d", stateStr, stCol.r, stCol.g, stCol.b)
	if cache.stateStr ~= stateKey and DoesWindowNameExist(win .. "StateTag") then
		LabelSetText(win .. "StateTag", W(stateStr))
		LabelSetTextColor(win .. "StateTag", stCol.r, stCol.g, stCol.b)
		cache.stateStr = stateKey
	end

	-- HP / Mana / Stamina Gloss + Spark Bars (PlayerHUD unified palettes, NO text tags)
	local visState = 0
	if Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileVisualState then
		visState = Artemis.DataStore.GetMobileVisualState(mobileId)
	elseif WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[mobileId] then
		visState = tonumber(WindowData.HealthBarColor[mobileId].VisualStateId) or 0
	end
	local BP = PartyWindow.BAR_PALETTES
	local hpPalKey = "HP_NORMAL"
	if isDead then
		hpPalKey = "HP_DEAD"
	elseif visState == 1 then -- Poisoned
		hpPalKey = "HP_POISON"
	elseif visState == 2 then -- Mortal Strike / Yellow Cursed
		hpPalKey = "HP_MORTAL"
	end
	local hpPal = BP[hpPalKey]
	if cache.hpColKey ~= hpPalKey then
		if DoesWindowNameExist(win .. "HpTrough") then
			WindowSetTintColor(win .. "HpTrough", hpPal.track.r, hpPal.track.g, hpPal.track.b)
		end
		if DoesWindowNameExist(win .. "HpFill") then
			WindowSetTintColor(win .. "HpFill", hpPal.fill.r, hpPal.fill.g, hpPal.fill.b)
		end
		if DoesWindowNameExist(win .. "HpGloss") then
			WindowSetTintColor(win .. "HpGloss", hpPal.gloss.r, hpPal.gloss.g, hpPal.gloss.b)
			WindowSetAlpha(win .. "HpGloss", hpPal.gloss.a)
		end
		if DoesWindowNameExist(win .. "HpSpark") then
			WindowSetTintColor(win .. "HpSpark", hpPal.spark.r, hpPal.spark.g, hpPal.spark.b)
			WindowSetAlpha(win .. "HpSpark", hpPal.spark.a)
		end
		cache.hpColKey = hpPalKey
	end

	UpdatePartyStatBar(win, "Hp",   curHp, maxHp, inSight, isDead, spec.hp,   hpPal,   cache, "hpW", "hpSpark")
	UpdatePartyStatBar(win, "Mana", curMp, maxMp, inSight, isDead, spec.mana, BP.MANA, cache, "mpW", "mpSpark")
	UpdatePartyStatBar(win, "Stam", curSp, maxSp, inSight, isDead, spec.stam, BP.STAM, cache, "spW", "spSpark")

	-- Capsule Border Highlight (Gold when current target, Amber when Watch-Leader, else Modern Slate / Palette)
	local isCurrentTgt = (TargetWindow and TargetWindow.TargetId == mobileId)
	local pal = PartyWindow.DOCK_FRAME_PALETTE[PartySync.Config.DockBorderColorIdx] or PartyWindow.DOCK_FRAME_PALETTE[1]
	local bR, bG, bB, bA = p.slotBorder.r, p.slotBorder.g, p.slotBorder.b, 0.92
	if PartySync.Config.DockBorderColorIdx and PartySync.Config.DockBorderColorIdx > 1 then
		bR, bG, bB, bA = pal.r, pal.g, pal.b, 0.88
	end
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
	-- Right-Aligned Lower Target Info Strip (v2: right of portrait)
	-- ============================================================
	if showLower then
		local low = win .. "Lower"
		local tgtInfo = PartySync.GetMemberEffectiveTarget(mobileId)
		local enemyId = (tgtInfo and tonumber(tgtInfo.enemyId)) or 0
		if enemyId > 0 then
			local enemyInSight = (IsMobile and IsMobile(enemyId)) == true
			if enemyInSight then
				PartyWindow.EnsureMobileRegistered(enemyId)
			end
			local eName = PartySync.GetCachedEnemyName(enemyId, tgtInfo and tgtInfo.name)
			local livePct, enemyDead = PartyWindow.GetMobilePctOrBroadcast(enemyId, tgtInfo)

			if enemyDead then
				-- Clear dead enemy gracefully into muted idle strip (height stays fixed!)
				PartySync.ClearMemberEnemyIfDead(mobileId, enemyId)
				enemyId = 0
			else
				local pctNum = tonumber(livePct) or 100
				local pctTxt = enemyInSight and (tostring(pctNum) .. "%") or "圏外"
				local barW   = math.floor(Clamp(pctNum / 100.0, 0, 1) * spec.enemyBarMaxW + 0.5)
				local isShared = (PartySync.SharedFocus and PartySync.SharedFocus.enemyId == enemyId)
				local eKey   = string.format("%s:%d:%s:%d:%s:%s", styleKey, enemyId, eName, pctNum, tostring(isShared), tostring(enemyInSight))
				if cache.lowerKey ~= eKey then
					if DoesWindowNameExist(low .. "BG") then
						local lbg = isShared and p.lowerSharedBg or p.lowerBg
						WindowSetTintColor(low .. "BG", lbg.r, lbg.g, lbg.b)
						WindowSetAlpha(low .. "BG", p.lowerBgAlpha)
					end
					if DoesWindowNameExist(low .. "Arrow") then
						WindowSetShowing(low .. "Arrow", true)
						if isShared then
							WindowSetTintColor(low .. "Arrow", p.enemyNameShared.r, p.enemyNameShared.g, p.enemyNameShared.b)
						else
							WindowSetTintColor(low .. "Arrow", enemyInSight and p.enemyNameNormal.r or p.enemyNameOor.r, enemyInSight and p.enemyNameNormal.g or p.enemyNameOor.g, enemyInSight and p.enemyNameNormal.b or p.enemyNameOor.b)
						end
						WindowSetAlpha(low .. "Arrow", enemyInSight and 1.0 or 0.55)
					end
					if DoesWindowNameExist(low .. "EnemyName") then
						WindowClearAnchors(low .. "EnemyName")
						WindowAddAnchor(low .. "EnemyName", "topleft", low, "topleft", spec.enemyNameX, spec.enemyNameY)
						local fitEnemy = eName
						if Artemis and Artemis.UI and Artemis.UI.FitTextToWidth then
							fitEnemy = Artemis.UI.FitTextToWidth(fitEnemy, "UO_DefaultText", spec.enemyNameScale, spec.enemyNameW, "..")
						end
						LabelSetText(low .. "EnemyName", W(fitEnemy))
						if not enemyInSight then
							LabelSetTextColor(low .. "EnemyName", p.enemyNameOor.r, p.enemyNameOor.g, p.enemyNameOor.b)
						elseif isShared then
							LabelSetTextColor(low .. "EnemyName", p.enemyNameShared.r, p.enemyNameShared.g, p.enemyNameShared.b)
						else
							LabelSetTextColor(low .. "EnemyName", p.enemyNameNormal.r, p.enemyNameNormal.g, p.enemyNameNormal.b)
						end
					end
					if DoesWindowNameExist(low .. "EnemyPct") then
						LabelSetText(low .. "EnemyPct", W(pctTxt))
						if not enemyInSight then
							LabelSetTextColor(low .. "EnemyPct", p.enemyNameOor.r, p.enemyNameOor.g, p.enemyNameOor.b)
						else
							local pc = (pctNum <= 30) and p.stateLow or p.stateMid
							LabelSetTextColor(low .. "EnemyPct", pc.r, pc.g, pc.b)
						end
					end
					if DoesWindowNameExist(low .. "HpFill") then
						-- BUG-084 User Spec: ALL enemy HP bars unified in RED regardless of normal/shared
						local er = PartyWindow.ENEMY_HP_COLOR
						WindowSetShowing(low .. "HpFill", barW > 0)
						if barW > 0 then
							WindowSetDimensions(low .. "HpFill", barW, spec.enemyBarH)
							WindowSetAlpha(low .. "HpFill", enemyInSight and 1.0 or 0.45)
							WindowSetTintColor(low .. "HpFill", er.r, er.g, er.b)
						end
					end
					cache.lowerKey = eKey
				end
			end
		end

		if enemyId <= 0 then
			local idleKey = "IDLE:" .. styleKey
			if cache.lowerKey ~= idleKey then
				if DoesWindowNameExist(low .. "BG") then
					WindowSetTintColor(low .. "BG", p.lowerBg.r, p.lowerBg.g, p.lowerBg.b)
					WindowSetAlpha(low .. "BG", p.lowerBgAlpha)
				end
				if DoesWindowNameExist(low .. "Arrow") then
					WindowSetShowing(low .. "Arrow", false)
				end
				if DoesWindowNameExist(low .. "EnemyName") then
					WindowClearAnchors(low .. "EnemyName")
					WindowAddAnchor(low .. "EnemyName", "topleft", low, "topleft", spec.enemyNameIdleX, spec.enemyNameY)
					LabelSetText(low .. "EnemyName", W("— ターゲットなし"))
					LabelSetTextColor(low .. "EnemyName", p.textMuted.r, p.textMuted.g, p.textMuted.b)
				end
				if DoesWindowNameExist(low .. "EnemyPct") then
					LabelSetText(low .. "EnemyPct", L"")
				end
				if DoesWindowNameExist(low .. "HpFill") then
					WindowSetShowing(low .. "HpFill", false)
				end
				cache.lowerKey = idleKey
			end
		end
	end

	if PartyHealthBar.RefreshHooks then
		for _, fn in pairs(PartyHealthBar.RefreshHooks) do
			pcall(fn, slotIdx, win, mobileId, cache)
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
local function IsValidScreenPos(sx, sy, bs)
	if not sx or not sy then return false end
	local ux = sx / bs
	local uy = sy / bs
	if ux < -400 or ux > 4800 or uy < -200 or uy > 3600 then
		return false
	end
	return true
end

local function GetScreenUiSize()
	local bs = GetBaseScale()
	local rawW = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
	local rawH = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
	return math.max(640, rawW / bs), math.max(480, rawH / bs)
end

local function ClampUiPos(x, y, visW, visH)
	local screenW, screenH = GetScreenUiSize()
	local keepW = math.min(tonumber(visW) or 120, 120)
	local keepH = math.min(tonumber(visH) or 60, 60)
	local cx = math.floor(Clamp(tonumber(x) or 0, 0, math.max(0, screenW - keepW)) + 0.5)
	local cy = math.floor(Clamp(tonumber(y) or 0, 0, math.max(0, screenH - keepH)) + 0.5)
	return cx, cy
end

local function RectsOverlap(x1, y1, w1, h1, x2, y2, w2, h2)
	return x1 < (x2 + w2) and (x1 + w1) > x2 and y1 < (y2 + h2) and (y1 + h1) > y2
end

local function IsPendingChildButtonClick()
	local UI = Artemis and Artemis.UI
	local pending = UI and UI._PendingButtonClick
	if not pending or not pending.time then return false end
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	return math.abs(nowT - pending.time) < 0.05
end

function PartyWindow.ComputeCenteredPairPositions()
	local cfg = PartySync.Config
	local screenW, screenH = GetScreenUiSize()

	local dockW, dockH = PartyWindow.DOCK_MIN_W or 276, 174
	if DoesWindowNameExist(PartyWindow.DOCK_WIN) then
		local dw, dh = WindowGetDimensions(PartyWindow.DOCK_WIN)
		dockW = math.max(tonumber(dw) or 276, PartyWindow.DOCK_MIN_W or 276)
		dockH = math.max(tonumber(dh) or 174, 174)
	end
	local dockScale = Clamp(tonumber(cfg.DockScale) or 1.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
	local dockVisW = dockW * dockScale
	local dockVisH = dockH * dockScale

	local hudW, hudH = TacticalFocusHUD.BASE_W or 258, TacticalFocusHUD.BASE_H or 94
	if TacticalFocusHUD and TacticalFocusHUD.WIN_NAME and DoesWindowNameExist(TacticalFocusHUD.WIN_NAME) then
		local hw, hh = WindowGetDimensions(TacticalFocusHUD.WIN_NAME)
		hudW = math.max(tonumber(hw) or 258, TacticalFocusHUD.BASE_W or 258)
		hudH = math.max(tonumber(hh) or 94, TacticalFocusHUD.BASE_H or 94)
	end
	local hudScale = Clamp(tonumber(cfg.FocusHUDScale) or 1.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
	local hudVisW = hudW * hudScale
	local hudVisH = hudH * hudScale

	local gap = 12
	local totalW = dockVisW + gap + hudVisW
	local pairH = math.max(dockVisH, hudVisH)

	local dockX = math.floor(Clamp((screenW - totalW) * 0.5, 8, math.max(8, screenW - totalW - 8)) + 0.5)
	local centerY = math.floor(Clamp((screenH - pairH) * 0.5, 48, math.max(48, screenH - pairH - 24)) + 0.5)
	local hudX = math.floor(Clamp(dockX + dockVisW + gap, 8, math.max(8, screenW - hudVisW - 8)) + 0.5)
	local dockY = centerY
	local hudY = centerY

	if cfg.DockPosSaved == true and cfg.FocusHUDPosSaved ~= true then
		local savedDX, savedDY = ClampUiPos(cfg.DockX, cfg.DockY, dockVisW, dockVisH)
		hudX = math.floor(Clamp((screenW - hudVisW) * 0.5, 8, math.max(8, screenW - hudVisW - 8)) + 0.5)
		hudY = math.floor(Clamp((screenH - hudVisH) * 0.5, 48, math.max(48, screenH - hudVisH - 24)) + 0.5)
		if RectsOverlap(hudX, hudY, hudVisW, hudVisH, savedDX, savedDY, dockVisW, dockVisH) then
			local rightX = savedDX + dockVisW + gap
			local leftX = savedDX - hudVisW - gap
			if rightX <= (screenW - hudVisW - 8) then
				hudX = math.floor(rightX + 0.5)
			elseif leftX >= 8 then
				hudX = math.floor(leftX + 0.5)
			end
			hudY = math.floor(Clamp(savedDY, 48, math.max(48, screenH - hudVisH - 24)) + 0.5)
		end
	elseif cfg.FocusHUDPosSaved == true and cfg.DockPosSaved ~= true then
		local savedFX, savedFY = ClampUiPos(cfg.FocusHUDX, cfg.FocusHUDY, hudVisW, hudVisH)
		dockX = math.floor(Clamp((screenW - dockVisW) * 0.5, 8, math.max(8, screenW - dockVisW - 8)) + 0.5)
		dockY = math.floor(Clamp((screenH - dockVisH) * 0.5, 48, math.max(48, screenH - dockVisH - 24)) + 0.5)
		if RectsOverlap(dockX, dockY, dockVisW, dockVisH, savedFX, savedFY, hudVisW, hudVisH) then
			local leftX = savedFX - dockVisW - gap
			local rightX = savedFX + hudVisW + gap
			if leftX >= 8 then
				dockX = math.floor(leftX + 0.5)
			elseif rightX <= (screenW - dockVisW - 8) then
				dockX = math.floor(rightX + 0.5)
			end
			dockY = math.floor(Clamp(savedFY, 48, math.max(48, screenH - dockVisH - 24)) + 0.5)
		end
	end

	return dockX, dockY, hudX, hudY
end

function PartyWindow.ApplyDockPosition()
	local win = PartyWindow.DOCK_WIN
	if not DoesWindowNameExist(win) then return end
	if WindowGetMoving and WindowGetMoving(win) then return end
	local cfg = PartySync.Config
	local x, y
	if cfg.DockPosSaved == true then
		local dockScale = Clamp(tonumber(cfg.DockScale) or 1.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
		x, y = ClampUiPos(cfg.DockX, cfg.DockY, (PartyWindow.DOCK_MIN_W or 276) * dockScale, 128 * dockScale)
	else
		local cx, cy = PartyWindow.ComputeCenteredPairPositions()
		x, y = cx, cy
	end
	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", x, y)
end

function PartyWindow.BuildDockWindow()
	local UI = Artemis.UI
	local win = PartyWindow.DOCK_WIN
	if DoesWindowNameExist(win) then return end

	local initX, initY
	if PartySync.Config.DockPosSaved == true then
		initX, initY = ClampUiPos(PartySync.Config.DockX, PartySync.Config.DockY, PartyWindow.DOCK_MIN_W or 276, 128)
	else
		initX, initY = PartyWindow.ComputeCenteredPairPositions()
	end
	local p = GetPartyThemePalette()

	-- Place Dock backing frame on Window.Layers.BACKGROUND so docked PartyHealthBar_1..10
	-- (on Window.Layers.DEFAULT) are guaranteed by C++ to ALWAYS render in front of the
	-- dock background, even after dragging, clicking, scaling, or /reloadui!
	UI.CreateWindow({
		name          = win,
		layer         = "background",
		width         = PartyWindow.DOCK_MIN_W or 276,
		height        = PartyWindow.HEADER_H,
		point         = "topleft",
		x             = initX,
		y             = initY,
		visible       = false,
		movable       = not PartySync.Config.DockLocked,
		savePos       = false,
		onRClick      = function() PartyWindow.OpenDockContextMenu() end,
		onLButtonDown = function()
			if not PartySync.Config.DockLocked and not (Artemis and Artemis.UILock) and not IsPendingChildButtonClick() then
				PartyWindow._DockDragging = true
				local sx, sy = WindowGetScreenPosition(win)
				PartyWindow._DockDragStartX = sx
				PartyWindow._DockDragStartY = sy
			end
		end,
		onLButtonUp   = function()
			local wasDrag = (PartyWindow._DockDragging == true)
			local startX, startY = PartyWindow._DockDragStartX, PartyWindow._DockDragStartY
			PartyWindow._DockDragging   = false
			PartyWindow._DockDragStartX = nil
			PartyWindow._DockDragStartY = nil
			-- Stop moving FIRST so SnapUtils.EndWindowSnap / ClampWindowToScreen finalizes coordinates before saving
			if not PartySync.Config.DockLocked and not (Artemis and Artemis.UILock) and WindowSetMoving then
				WindowSetMoving(win, false)
			end
			if wasDrag and DoesWindowNameExist(win) and WindowGetShowing(win) then
				local sx, sy = WindowGetScreenPosition(win)
				local moved = (startX == nil or startY == nil) or (sx and sy and (math.abs(sx - startX) >= 2 or math.abs(sy - startY) >= 2))
				PartyWindow.SaveDockPosition(moved == true)
			end
		end,
	})
	if WindowSetPopable then
		WindowSetPopable(win, false)
	end
	if DoesWindowNameExist(win .. "BGStripe") then
		WindowSetShowing(win .. "BGStripe", false)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetShowing(win .. "Accent", false)
	end
	-- Subtle 1px header bottom divider (#222C3D) separating 22px slim header from member cards
	if not DoesWindowNameExist(win .. "HeaderDivider") then
		CreateWindowFromTemplate(win .. "HeaderDivider", "ArtemisLineTemplate", win)
		if DoesWindowNameExist(win .. "HeaderDivider") then
			WindowClearAnchors(win .. "HeaderDivider")
			WindowAddAnchor(win .. "HeaderDivider", "topleft", win, "topleft", 1, PartyWindow.HEADER_H)
			WindowAddAnchor(win .. "HeaderDivider", "topright", win, "topright", -1, PartyWindow.HEADER_H)
			WindowSetDimensions(win .. "HeaderDivider", (PartyWindow.DOCK_MIN_W or 250) - 2, 1)
			WindowSetTintColor(win .. "HeaderDivider", p.divider.r, p.divider.g, p.divider.b)
			WindowSetAlpha(win .. "HeaderDivider", 0.85)
		end
	end

	-- Position Lock Icon Button (Left, slim 22px header) - flat modern dark icon button
	local btnLock = win .. "BtnLock"
	UI.CreateIconButton(win, btnLock, {
		icon           = PartySync.Config.DockLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
		x              = 4,
		y              = 3,
		width          = 16,
		height         = 16,
		iconSize       = 12,
		iconSourceSize = 64,
		bg             = { r = p.lockUnlockedBg.r, g = p.lockUnlockedBg.g, b = p.lockUnlockedBg.b, a = 0.94 },
		border         = { r = p.lockUnlockedBdr.r, g = p.lockUnlockedBdr.g, b = p.lockUnlockedBdr.b, a = 0.90 },
		hoverBg        = { r = 36, g = 54, b = 82, a = 0.98 },
		hoverBorder    = { r = 110, g = 210, b = 255, a = 1.0 },
		tooltip        = "位置・サイズロック切替\nロック中は誤ドラッグを防止します（Shift+ドラッグでバー引き抜き可）",
		onClick        = function() PartyWindow.ToggleDockLock() end,
		onRClick       = function() PartyWindow.OpenDockContextMenu() end,
	})

	-- Dock Title Label: パーティ [N/10]
	UI.CreateLabel(win, win .. "Title", {
		text      = "パーティ [0/10]",
		x         = 23,
		y         = 3,
		width     = 98,
		height    = 16,
		wordWrap  = false,
		fontScale = 0.62,
		color     = { r = p.textPrimary.r, g = p.textPrimary.g, b = p.textPrimary.b },
	})

	-- Quick Header Buttons (Anchored Top-Right, slim 16px height, flat modern noStripe=true per GEMINI.md Rule 10)
	UI.CreateButton(win, win .. "BtnCollapse", {
		text      = "▼",
		point     = "topright",
		relativePoint = "topright",
		x         = -4,
		y         = 3,
		width     = 18,
		height    = 16,
		fontScale = 0.56,
		style     = "default",
		noStripe  = true,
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
		x         = -24,
		y         = 3,
		width     = 32,
		height    = 16,
		fontScale = 0.56,
		style     = "default",
		noStripe  = true,
		tooltip   = "左クリック: PT招待受付モード切替 (通常 ➔ 戦闘中拒否 ➔ 完全拒否)\n右クリック: 招待ブロック設定メニュー",
		onClick   = function() PartyInviteToast.CycleInviteMode() end,
		onRClick  = function() PartyWindow.OpenDockContextMenu() end,
	})

	UI.CreateButton(win, win .. "BtnLoot", {
		text      = "Loot無",
		point     = "topright",
		relativePoint = "topright",
		x         = -58,
		y         = 3,
		width     = 44,
		height    = 16,
		fontScale = 0.56,
		style     = "default",
		noStripe  = true,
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
		x         = -104,
		y         = 3,
		width     = 18,
		height    = 16,
		fontScale = 0.66,
		style     = "primary",
		noStripe  = true,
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
		noStripe    = true,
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
	-- BUG-084: Child Labels use absolute WindowSetScale in UOSA -> always re-sync with effScale * fontScale!
	SyncSlotLabelScales(barWin, effScale)
	if slotCache then
		slotCache.appliedScale = effScale
	end
end

function PartyWindow.SaveDockPosition(markUserMoved)
	local win = PartyWindow.DOCK_WIN
	if not DoesWindowNameExist(win) or not WindowGetShowing(win) then return false end
	local sx, sy = WindowGetScreenPosition(win)
	local bs = GetBaseScale()
	if not IsValidScreenPos(sx, sy, bs) then return false end
	local ux = math.floor((sx / bs) + 0.5)
	local uy = math.floor((sy / bs) + 0.5)
	if ux == 0 and uy == 0 and markUserMoved ~= true then
		return false
	end
	if markUserMoved == true or PartySync.Config.DockPosSaved == true then
		PartySync.Config.DockX = ux
		PartySync.Config.DockY = uy
		if markUserMoved == true then
			PartySync.Config.DockPosSaved = true
		end
		PartyWindow.SaveSettings()
		return true
	end
	return false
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
	local p   = GetPartyThemePalette()
	if WindowSetLayer and Window and Window.Layers and Window.Layers.BACKGROUND then
		pcall(WindowSetLayer, win, Window.Layers.BACKGROUND)
	end
	if DoesWindowNameExist(win .. "BGStripe") then
		WindowSetShowing(win .. "BGStripe", false)
	end
	local movable = not cfg.DockLocked
	WindowSetMovable(win, movable)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].movable = movable
	end

	local btnLock = win .. "BtnLock"
	local lockTex = cfg.DockLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked"
	if Artemis.UI and Artemis.UI.UpdateIconButton and DoesWindowNameExist(btnLock) then
		Artemis.UI.UpdateIconButton(btnLock, {
			icon   = lockTex,
			bg     = cfg.DockLocked and { r = 58, g = 40, b = 12, a = 0.95 } or { r = p.lockUnlockedBg.r, g = p.lockUnlockedBg.g, b = p.lockUnlockedBg.b, a = 0.94 },
			border = cfg.DockLocked and { r = 245, g = 190, b = 50, a = 0.98 } or { r = p.lockUnlockedBdr.r, g = p.lockUnlockedBdr.g, b = p.lockUnlockedBdr.b, a = 0.90 },
		})
	elseif DoesWindowNameExist(btnLock .. "Icon") then
		DynamicImageSetTexture(btnLock .. "Icon", lockTex, 0, 0)
		DynamicImageSetTextureDimensions(btnLock .. "Icon", 64, 64)
		DynamicImageSetTextureScale(btnLock .. "Icon", 1.0)
		WindowSetDimensions(btnLock .. "Icon", 12, 12)
		WindowSetShowing(btnLock .. "Icon", true)
	end

	local pal = PartyWindow.DOCK_FRAME_PALETTE[cfg.DockBorderColorIdx] or PartyWindow.DOCK_FRAME_PALETTE[1]
	if DoesWindowNameExist(win .. "Border") then
		WindowSetTintColor(win .. "Border", pal.r, pal.g, pal.b)
		WindowSetAlpha(win .. "Border", 0.94)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetShowing(win .. "Accent", false)
	end
	if DoesWindowNameExist(win .. "HeaderDivider") then
		WindowSetTintColor(win .. "HeaderDivider", p.divider.r, p.divider.g, p.divider.b)
		WindowSetAlpha(win .. "HeaderDivider", 0.85)
		WindowSetShowing(win .. "HeaderDivider", not cfg.DockCollapsed)
	end
	if DoesWindowNameExist(win .. "BG") then
		WindowSetTintColor(win .. "BG", p.dockBg.r, p.dockBg.g, p.dockBg.b)
		WindowSetAlpha(win .. "BG", p.dockBgAlpha)
	end
	if DoesWindowNameExist(win .. "Title") then
		LabelSetTextColor(win .. "Title", p.textPrimary.r, p.textPrimary.g, p.textPrimary.b)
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
	PartyWindow.ApplyStyleConstants()
	PartyWindow.BuildDockWindow()
	PartyWindow.EnsurePoolAllocated()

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

	local wasShowing = DoesWindowNameExist(win) and (WindowGetShowing(win) == true)
	local shouldShowDock = (cfg.DockVisible == true) and (partyCount > 0 or cfg.ShowSoloDock == true or PartyWindow.SoloTempOpen == true)
	if not shouldShowDock then
		SetShowingIfChanged(win, false)
	end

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
				if WindowSetPopable then WindowSetPopable(barWin, true) end
				if not PartyWindow.SlotCache[i].detachedPlaced then
					WindowClearAnchors(barWin)
					WindowAddAnchor(barWin, "topleft", "Root", "topleft", dInfo.x or 320, dInfo.y or 220)
					PartyWindow.SlotCache[i].detachedPlaced = true
				end
				SetShowingIfChanged(barWin, true)
			else
				PartyWindow.SlotCache[i].detachedPlaced = false
				WindowSetMovable(barWin, false)
				if WindowSetPopable then WindowSetPopable(barWin, false) end
				dockedSlots[#dockedSlots + 1] = i
			end
		else
			SetShowingIfChanged(barWin, false)
		end
	end

	local cols = (cfg.DockColumns == 2 and #dockedSlots > 1) and 2 or 1
	local contentW = cols * PartyWindow.BASE_BAR_W + (cols - 1) * PartyWindow.COL_GAP
	local dockW = PartyWindow.PAD_X * 2 + contentW
	if dockW < (PartyWindow.DOCK_MIN_W or 250) then dockW = PartyWindow.DOCK_MIN_W or 250 end

	if cfg.DockCollapsed or not shouldShowDock or #dockedSlots == 0 then
		for _, idx in ipairs(dockedSlots) do
			SetShowingIfChanged(PartyWindow.BAR_PREFIX .. tostring(idx), false)
		end
		WindowSetDimensions(win, dockW, PartyWindow.HEADER_H)
		if DoesWindowNameExist(win .. "HeaderDivider") then
			SetShowingIfChanged(win .. "HeaderDivider", false)
		end
		if Artemis.UI and Artemis.UI.SetWindowScale then
			Artemis.UI.SetWindowScale(win, dockEffScale, false)
		else
			WindowSetScale(win, dockEffScale)
		end
		if shouldShowDock then
			if not wasShowing then
				PartyWindow.ApplyDockPosition()
			end
			SetShowingIfChanged(win, true)
		end
		SetShowingIfChanged(win .. "BtnResize", false)
		return
	end

	local maxPerCol = (cols == 2) and math.min(5, math.ceil(#dockedSlots / 2)) or #dockedSlots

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
	local footerExtra = cfg.DockLocked and 2 or 10
	local dockH = PartyWindow.HEADER_H + PartyWindow.PAD_Y * 2 + bodyH + footerExtra
	WindowSetDimensions(win, dockW, dockH)
	if DoesWindowNameExist(win .. "HeaderDivider") then
		WindowSetDimensions(win .. "HeaderDivider", dockW - 2, 1)
		SetShowingIfChanged(win .. "HeaderDivider", true)
	end
	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, dockEffScale, false)
	else
		WindowSetScale(win, dockEffScale)
	end
	if not wasShowing then
		PartyWindow.ApplyDockPosition()
	end
	SetShowingIfChanged(win, true)

	-- Anchor docked bars cleanly inside dock (direct top-row anchor to win resolves in 1 C++ layout pass!)
	-- UOSA WindowAddAnchor(selfWin, pointOnRelativeTo, relativeToWin, pointOnSelf, ox, oy)
	local s = cfg.DockScale
	local padXUnscaled = math.max(PartyWindow.PAD_X, math.floor((dockW - contentW) * 0.5 + 0.5))
	local padXScaled   = math.floor(padXUnscaled * s + 0.5)
	local col2XScaled  = math.floor((padXUnscaled + PartyWindow.BASE_BAR_W + PartyWindow.COL_GAP) * s + 0.5)
	local topYScaled   = math.floor((PartyWindow.HEADER_H + PartyWindow.PAD_Y) * s + 0.5)
	local rowGapScaled = math.max(1, math.floor(PartyWindow.ROW_GAP * s + 0.5))

	local prevInCol = { nil, nil }

	for orderIdx, slotIdx in ipairs(dockedSlots) do
		local barWin = PartyWindow.BAR_PREFIX .. tostring(slotIdx)
		local colIdx = (cols == 2 and orderIdx > maxPerCol) and 2 or 1

		ApplyBarScaleSafe(barWin, PartyWindow.SlotCache[slotIdx], dockEffScale)
		WindowClearAnchors(barWin)

		if prevInCol[colIdx] then
			WindowAddAnchor(barWin, "bottomleft", prevInCol[colIdx], "topleft", 0, rowGapScaled)
		elseif colIdx == 1 then
			WindowAddAnchor(barWin, "topleft", win, "topleft", padXScaled, topYScaled)
		else
			WindowAddAnchor(barWin, "topleft", win, "topleft", col2XScaled, topYScaled)
		end

		SetShowingIfChanged(barWin, true)
		prevInCol[colIdx] = barWin
	end

	SetShowingIfChanged(win .. "BtnResize", not cfg.DockLocked)
end

function PartyWindow.SyncRosterAndLayout()
	PartyWindow.BuildDockWindow()
	PartyWindow.EnsurePoolAllocated()
	PartyHealthBar.hasWindow = {}
	PartyWindow.MobileSlotIdx = {}

	local prevActive = PartyWindow.PrevActiveMembers or {}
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
			-- R-01-103: Newly joined members must not inherit stale pre-party MobileStatus as live timestamps
			if not prevActive[mid] then
				if PartyWindow.LiveHpAt then PartyWindow.LiveHpAt[mid] = nil end
				if PartyWindow.LiveMpAt then PartyWindow.LiveMpAt[mid] = nil end
				if PartyWindow.LiveSpAt then PartyWindow.LiveSpAt[mid] = nil end
				if PartySync.VitalReqMeta then PartySync.VitalReqMeta[mid] = nil end
			end
			PartyWindow.EnsureMobileRegistered(mid)
			if MobileHealthBar and MobileHealthBar.HasWindow and MobileHealthBar.HasWindow(mid) then
				pcall(MobileHealthBar.CloseWindowByMobileId, mid)
			end
		else
			PartyWindow.SlotCache[i] = {}
		end
	end
	PartyWindow.PrevActiveMembers = activeSet

	-- Clean stale member targets & vitals for departed members & auto-close solo preview when party state changes
	for mid, _ in pairs(PartySync.MemberTargets) do
		if not activeSet[mid] then
			PartySync.MemberTargets[mid] = nil
		end
	end
	if PartySync.PeerVitals then
		for mid, _ in pairs(PartySync.PeerVitals) do
			if not activeSet[mid] then
				PartySync.PeerVitals[mid] = nil
			end
		end
	end
	PartyWindow.SoloTempOpen      = false
	TacticalFocusHUD.SoloTempOpen = false
	if count == 0 then
		PartySync.SharedFocus      = nil
		PartySync.VerifiedPeers    = {}
		PartySync.PingedPeers      = {}
		PartySync.PingRetriedPeers = {}
		PartySync.PeerVitals       = {}
		PartySync.VitalReqMeta     = {}
		PartyWindow.LiveHpAt       = {}
		PartyWindow.LiveMpAt       = {}
		PartyWindow.LiveSpAt       = {}
	end

	PartyWindow.GarbageCollectRegistrations()
	PartyWindow.ApplyDockVisualState()
	PartyWindow.ReflowDock()
	TacticalFocusHUD.Refresh()
	PartySync.UpdateFieldArrows()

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
	local curStyle = PartyWindow.GetBarStyle()
	sub[#sub + 1] = {
		str        = W(((curStyle == PartyWindow.BAR_STYLES.STANDARD) and "✓ " or "　") .. "スタンダード (3段バー・大顔46px)"),
		flags      = 0,
		returnCode = "art_style_standard",
		param      = mobileId,
	}
	sub[#sub + 1] = {
		str        = W(((curStyle == PartyWindow.BAR_STYLES.COMPACT) and "✓ " or "　") .. "コンパクト (並列バー・超スリム39px)"),
		flags      = 0,
		returnCode = "art_style_compact",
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
		elseif code == "art_style_standard" then
			PartyWindow.SetBarStyle(PartyWindow.BAR_STYLES.STANDARD)
		elseif code == "art_style_compact" then
			PartyWindow.SetBarStyle(PartyWindow.BAR_STYLES.COMPACT)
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
	if mid > 0 then
		PartyWindow._HoverMobileId = mid
		if Artemis and Artemis.HoverTarget and Artemis.HoverTarget.SetUiHoverMobile then
			Artemis.HoverTarget.SetUiHoverMobile(mid)
		end
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Show then
			Artemis.MobileArrow.Show(mid, "party")
		end
		if ItemProperties and ItemProperties.SetActiveItem then
			local itemData = {
				windowName = barWin or SystemData.ActiveWindow.name,
				itemId     = mid,
				itemType   = WindowData.ItemProperties.TYPE_ITEM,
			}
			ItemProperties.SetActiveItem(itemData)
		end
	end
end

function PartyHealthBar.OnMouseOverEnd()
	local mid, barWin = ResolveBarMobileFromActive()
	if mid <= 0 or PartyWindow._HoverMobileId == mid then
		PartyWindow._HoverMobileId = 0
	end
	if Artemis and Artemis.HoverTarget and Artemis.HoverTarget.ClearUiHoverMobile then
		Artemis.HoverTarget.ClearUiHoverMobile(mid)
	end
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
		Artemis.MobileArrow.Hide(mid, "party")
	end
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

function PartyHealthBar.OnMouseWheel(x, y, delta, flags)
	-- BUG-351: Require Ctrl+MouseWheel so plain wheel never accidentally scales party bars
	local UI = Artemis and Artemis.UI
	if not UI or not UI.IsCtrlWheel or not UI.IsCtrlWheel(flags) then
		return
	end
	if UI.IsGlobalFrameLocked and UI.IsGlobalFrameLocked() then
		return
	end
	local mid = ResolveBarMobileFromActive()
	if mid <= 0 or PartySync.Config.DockLocked then return end
	local d = tonumber(delta) or 0
	if d == 0 then return end
	local step = (d > 0) and 0.05 or -0.05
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
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("ドラッグまたは Ctrl+マウスホイールで個別バー拡大縮小 (65%〜150%)"))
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
	local mid = ResolveBarMobileFromActive()
	if mid > 0 then
		PartyWindow._HoverMobileId = mid
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Show then
			Artemis.MobileArrow.Show(mid, "party")
		end
	end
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
	if mid > 0 then
		PartyWindow._HoverMobileId = mid
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Show then
			Artemis.MobileArrow.Show(mid, "party")
		end
	end
	local on  = (mid > 0 and PartySync.Config.CallerMarks[mid] == true)
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("注視リーダー (Target Caller) マーク: " .. (on and "[ON]" or "[OFF]") .. "\nクリックでこのメンバーをターゲット共有の注視対象に指定/解除します\n（複数メンバー同時指定も可能）"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function PartyHealthBar.CrownMouseOver()
	local mid = ResolveBarMobileFromActive()
	if mid > 0 then
		PartyWindow._HoverMobileId = mid
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Show then
			Artemis.MobileArrow.Show(mid, "party")
		end
	end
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
	if mid > 0 then
		PartyWindow._HoverMobileId = mid
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Show then
			Artemis.MobileArrow.Show(mid, "party")
		end
	end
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
	if mid > 0 then
		PartyWindow._HoverMobileId = mid
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Show then
			Artemis.MobileArrow.Show(mid, "party")
		end
	end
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
	local curStyle = PartyWindow.GetBarStyle()
	local styleSub = {
		{
			str        = W(((curStyle == PartyWindow.BAR_STYLES.STANDARD) and "✓ " or "　") .. "スタンダード (3段バー・大顔46px)"),
			flags      = 0,
			returnCode = "dock_style_standard",
		},
		{
			str        = W(((curStyle == PartyWindow.BAR_STYLES.COMPACT) and "✓ " or "　") .. "コンパクト (並列バー・超スリム39px)"),
			flags      = 0,
			returnCode = "dock_style_compact",
		},
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("表示スタイル切替"), 0, "dock_style_root", 0, false, styleSub)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("下段ターゲット帯: " .. ((cfg.LowerStripMode == 0) and "[全員常時表示]" or "[注視マーク＆引き抜きのみ]")),
		0, "dock_strip_mode", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(((not cfg.ShowSoloDock) and "✓ " or "　") .. "パーティ編成中のみドックを自動表示 (ソロ時は隠す)"),
		0, "dock_party_only", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((cfg.ShowFocusHUD and "✓ " or "　") .. "戦術フォーカスHUD (Focus HUD) を有効化"),
		0, "dock_focus_hud", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((cfg.FocusHUDPartyOnly and "✓ " or "　") .. "パーティ編成中のみ Focus HUD を自動表示"),
		0, "dock_focus_party_only", 0, false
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

	ContextMenu.CreateLuaContextMenuItemWithString(W("表示位置を画面中央にリセット"), 0, "dock_reset_center", 0, false)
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
		elseif code == "dock_style_standard" then
			PartyWindow.SetBarStyle(PartyWindow.BAR_STYLES.STANDARD)
		elseif code == "dock_style_compact" then
			PartyWindow.SetBarStyle(PartyWindow.BAR_STYLES.COMPACT)
		elseif code == "dock_strip_mode" then
			cfg.LowerStripMode = (cfg.LowerStripMode == 0) and 1 or 0
			PartyWindow.SaveSettings()
			PartyWindow.ReflowDock()
		elseif code == "dock_party_only" then
			cfg.ShowSoloDock = not cfg.ShowSoloDock
			if not cfg.ShowSoloDock then
				PartyWindow.SoloTempOpen = false
			end
			PartyWindow.SaveSettings()
			PartyWindow.ReflowDock()
		elseif code == "dock_focus_hud" then
			cfg.ShowFocusHUD = not cfg.ShowFocusHUD
			PartyWindow.SaveSettings()
			TacticalFocusHUD.Refresh()
		elseif code == "dock_focus_party_only" then
			cfg.FocusHUDPartyOnly = not cfg.FocusHUDPartyOnly
			if cfg.FocusHUDPartyOnly then
				TacticalFocusHUD.SoloTempOpen = false
			end
			PartyWindow.SaveSettings()
			TacticalFocusHUD.Refresh()
		elseif code == "dock_field_arrow" then
			cfg.FieldArrowEnabled = not cfg.FieldArrowEnabled
			PartyWindow.SaveSettings()
			PartySync.UpdateFieldArrows()
			TacticalFocusHUD.Refresh()
		elseif code == "dock_return_all" then
			PartyWindow.ReturnAllMembersToDock()
		elseif code == "dock_reset_center" then
			PartyWindow.ResetPositionsToCenter()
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

function PartySync.TransmitClearTarget(clearedEnemyId)
	PartySync.LastSentEnemyId  = 0
	PartySync.LastSentHpBucket = -1
	PartySync.LastSentName     = ""
	if GetPartyCount() > 0 then
		local payload = "@ART:CLR:" .. tostring(tonumber(clearedEnemyId) or 0)
		PartySync.BroadcastArtPacket(payload, false)
	end
end

function PartySync.ClearMemberEnemyIfDead(mobileId, enemyId)
	local clearedSelf = false
	if mobileId == GetPlayerId() then
		if PartySync.SelfEnemyId == enemyId then
			PartySync.SelfEnemyId = 0
			PartySync.SelfEnemyMissingAt = 0
			clearedSelf = true
		end
		if PartySync.SelfPinnedId == enemyId then
			PartySync.SelfPinnedId = 0
			PartySync.SelfPinnedMissingAt = 0
			clearedSelf = true
		end
		if clearedSelf and PartySync.SelfEnemyId <= 0 and PartySync.SelfPinnedId <= 0 then
			PartySync.TransmitClearTarget(enemyId)
		end
	else
		local t = PartySync.MemberTargets[mobileId]
		if t and t.enemyId == enemyId then
			PartySync.MemberTargets[mobileId] = nil
		end
	end
	if PartySync.SharedFocus and PartySync.SharedFocus.enemyId == enemyId then
		PartySync.SharedFocus = nil
		TacticalFocusHUD.Refresh()
		PartySync.UpdateFieldArrows()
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
	if (tonumber(PartySync.Config.SyncPeerMode) or 0) == 0 then return end
	if not SendChat or slotIdx < 1 or slotIdx > 10 then return end
	pcall(SendChat, L"/party", W("/t" .. tostring(slotIdx) .. " " .. payload))
end

function PartySync.BroadcastArtPacket(payload, sendToUnverifiedPing)
	local mode = tonumber(PartySync.Config.SyncPeerMode) or 0
	if mode == 0 then return 0 end
	local myId = GetPlayerId()
	local count = GetPartyCount()
	local sentCount = 0
	for i = 1, count do
		local mid = PartyWindow.SlotMobileId[i] or 0
		if mid > 0 and mid ~= myId then
			if sendToUnverifiedPing then
				if not PartySync.VerifiedPeers[mid] and not PartySync.PingedPeers[mid] then
					PartySync.PingedPeers[mid] = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
					SendTargetedTellToSlot(i, payload)
					sentCount = sentCount + 1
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
					sentCount = sentCount + 1
				end
			end
		end
	end
	return sentCount
end

function PartySync.SchedulePeerHandshake(forceNow)
	if (tonumber(PartySync.Config.SyncPeerMode) or 0) == 0 then
		PartySync.PendingHandshakeAt = 0
		return
	end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	PartySync.PendingHandshakeAt = forceNow and (now + 0.1) or (now + 1.2)
end

local function NormalizePartySenderName(nameStr)
	local s = string.lower(TrimString(tostring(nameStr or "")))
	s = string.gsub(s, "^lord%s+", "")
	s = string.gsub(s, "^lady%s+", "")
	return TrimString(s)
end

local function IsSelfPartySenderPrefix(prefixStr, myId)
	myId = tonumber(myId) or 0
	if myId <= 0 or type(prefixStr) ~= "string" or prefixStr == "" then
		return false
	end

	local selfNames = {}
	local function addCandidate(raw)
		local norm = NormalizePartySenderName(raw)
		if norm ~= "" then
			selfNames[norm] = true
		end
	end

	addCandidate(PartyWindow.GetMobileNameStr(myId))
	if WindowData and WindowData.MobileName and WindowData.MobileName[myId] and WindowData.MobileName[myId].MobName then
		addCandidate(S(WindowData.MobileName[myId].MobName))
	end
	local count = GetPartyCount()
	for i = 1, count do
		local pm = WindowData and WindowData.PartyMember and WindowData.PartyMember[i]
		local slotId = PartyWindow.SlotMobileId[i] or (pm and tonumber(pm.memberId)) or 0
		if slotId == myId and pm and pm.name then
			addCandidate(S(pm.name))
		end
	end
	if not next(selfNames) then
		return false
	end

	-- Check bracketed tokens like "[Lieselotte]: " or "[Party][Lieselotte]: "
	local foundBracket = false
	for tok in string.gmatch(prefixStr, "%[([^%]]+)%]") do
		foundBracket = true
		local normTok = NormalizePartySenderName(tok)
		if normTok ~= "" and normTok ~= "party" and selfNames[normTok] then
			return true
		end
	end

	-- Fallback for non-bracketed format like "Lieselotte: "
	if not foundBracket then
		local stripped = string.gsub(prefixStr, "[:%s]+$", "")
		local normPre = NormalizePartySenderName(stripped)
		if normPre ~= "" and selfNames[normPre] then
			return true
		end
	end

	return false
end

local function ResolveSenderMemberId(chatTextStr, fallbackId)
	-- UO party chat/tell prefixes sender name in brackets or before colon: e.g. "[Alice]: @ART:..." or "[Party][Alice]: @ART:..."
	local count = GetPartyCount()
	local myId  = GetPlayerId()
	local fb    = tonumber(fallbackId) or 0

	-- BUG-565: Reject self-echo before resolving to any party member
	if (fb > 0 and myId > 0 and fb == myId) or IsSelfPartySenderPrefix(chatTextStr, myId) then
		return 0, 0, ""
	end

	local prefixLow = string.lower(tostring(chatTextStr or ""))

	for i = 1, count do
		local mid = PartyWindow.SlotMobileId[i] or 0
		if mid > 0 and mid ~= myId then
			local mName = PartyWindow.GetMobileNameStr(mid)
			local pmName = ""
			if WindowData and WindowData.PartyMember and WindowData.PartyMember[i] and WindowData.PartyMember[i].name then
				pmName = TrimString(S(WindowData.PartyMember[i].name))
			end

			local cand1 = NormalizePartySenderName(mName)
			local cand2 = NormalizePartySenderName(pmName)
			if (cand1 ~= "" and string.find(prefixLow, cand1, 1, true))
				or (cand2 ~= "" and string.find(prefixLow, cand2, 1, true)) then
				return mid, i, (mName ~= "" and mName or pmName)
			end
		end
	end

	-- Fallback 1: explicit peerId embedded in PING/PONG/VREQ/VIT payload (strictly non-self)
	if fb > 0 and fb ~= myId then
		local fbSlot = PartyWindow.MobileSlotIdx[fb] or 0
		if fbSlot <= 0 then
			for i = 1, count do
				if (PartyWindow.SlotMobileId[i] or 0) == fb then
					fbSlot = i
					break
				end
			end
		end
		if fbSlot > 0 then
			return fb, fbSlot, PartyWindow.GetMobileNameStr(fb)
		end
	end

	-- BUG-565: Removed unsafe 2-member party fallback that misattributed self-echoes to the single other member
	return 0, 0, ""
end

local function SendSelfVitalsToSlot(slotIdx)
	if (tonumber(PartySync.Config.SyncPeerMode) or 0) == 0 then return end
	slotIdx = tonumber(slotIdx) or 0
	if slotIdx < 1 or slotIdx > 10 then return end
	local myId = GetPlayerId()
	if myId <= 0 then return end
	local ps = WindowData and WindowData.PlayerStatus
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[myId]
	local curHp, maxHp, curMp, maxMp, curSp, maxSp = 0, 0, 0, 0, 0, 0
	if ps and (tonumber(ps.MaxHealth) or 0) > 0 then
		curHp = tonumber(ps.CurrentHealth)  or 0
		maxHp = tonumber(ps.MaxHealth)      or 0
		curMp = tonumber(ps.CurrentMana)    or 0
		maxMp = tonumber(ps.MaxMana)        or 0
		curSp = tonumber(ps.CurrentStamina) or 0
		maxSp = tonumber(ps.MaxStamina)     or 0
	elseif ms and (tonumber(ms.MaxHealth) or 0) > 0 then
		curHp = tonumber(ms.CurrentHealth)  or 0
		maxHp = tonumber(ms.MaxHealth)      or 0
		curMp = tonumber(ms.CurrentMana)    or 0
		maxMp = tonumber(ms.MaxMana)        or 0
		curSp = tonumber(ms.CurrentStamina) or 0
		maxSp = tonumber(ms.MaxStamina)     or 0
	end
	if maxHp > 0 then
		local payload = string.format("@ART:VIT:%d:%d:%d:%d:%d:%d:%d", myId, curHp, maxHp, curMp, maxMp, curSp, maxSp)
		SendTargetedTellToSlot(slotIdx, payload)
	end
end

local function PushCurrentSelfTargetAfterHandshake()
	if (tonumber(PartySync.Config.SyncPeerMode) or 0) == 0 then return end
	local curEnemy = (tonumber(PartySync.SelfPinnedId) or 0)
	if curEnemy <= 0 then
		curEnemy = tonumber(PartySync.SelfEnemyId) or 0
	end
	if curEnemy > 0 then
		PartySync.LastSentEnemyId  = 0
		PartySync.LastSentHpBucket = -1
		PartySync.LastSentAt       = 0
		PartySync.TransmitSelfTarget(curEnemy, false, "Sync")
	end
end

-- BUG-045: Generic PartySync packet handler registry for extensions (EDBF / DBF / DBFC / AGGRO)
PartySync.PacketHandlers = PartySync.PacketHandlers or {}
function PartySync.RegisterPacketHandler(cmd, fn)
	if type(cmd) ~= "string" or cmd == "" or type(fn) ~= "function" then return end
	local key = string.upper(cmd)
	PartySync.PacketHandlers[key] = PartySync.PacketHandlers[key] or {}
	table.insert(PartySync.PacketHandlers[key], fn)
end
function PartySync.UnregisterPacketHandler(cmd, fn)
	if type(cmd) ~= "string" then return end
	local bucket = PartySync.PacketHandlers[string.upper(cmd)]
	if not bucket then return end
	if not fn then
		PartySync.PacketHandlers[string.upper(cmd)] = nil
		return
	end
	for i = #bucket, 1, -1 do
		if bucket[i] == fn then
			table.remove(bucket, i)
		end
	end
end

function PartySync.HandleIncomingArtLine(fullLineStr)
	local tagStart = string.find(fullLineStr, "@ART:", 1, true)
	if not tagStart then return false end

	local packet = TrimString(string.sub(fullLineStr, tagStart + 5))
	local cmd, rest = string.match(packet, "^([A-Z]+):?(.*)$")
	if not cmd then return true end

	local fallbackId = 0
	if cmd == "PING" or cmd == "PONG" or cmd == "VREQ" then
		fallbackId = tonumber(rest) or 0
	elseif cmd == "VIT" then
		fallbackId = tonumber(string.match(rest or "", "^(%d+)")) or 0
	end

	local myId = GetPlayerId()
	local prefixStr = string.sub(fullLineStr, 1, tagStart - 1)
	-- BUG-565: Ignore self-echoed @ART: lines immediately (never register self/other as VerifiedPeers or reply)
	if (fallbackId > 0 and myId > 0 and fallbackId == myId) or IsSelfPartySenderPrefix(prefixStr, myId) then
		return true
	end

	local senderId, senderSlot, senderName = ResolveSenderMemberId(prefixStr, fallbackId)
	local syncEnabled = ((tonumber(PartySync.Config.SyncPeerMode) or 0) ~= 0)

	local wasVerified = (senderId > 0 and PartySync.VerifiedPeers[senderId] == true)
	if senderId > 0 and senderId ~= myId then
		PartySync.VerifiedPeers[senderId] = true
	end

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0

	if cmd == "PING" then
		if syncEnabled then
			if senderSlot > 0 then
				SendTargetedTellToSlot(senderSlot, "@ART:PONG:" .. tostring(myId))
				SendSelfVitalsToSlot(senderSlot)
			end
			PushCurrentSelfTargetAfterHandshake()
		end
		return true
	elseif cmd == "PONG" then
		local peerId = tonumber(rest) or senderId
		local peerWasVerified = (peerId > 0 and PartySync.VerifiedPeers[peerId] == true) and wasVerified
		if peerId > 0 and peerId ~= myId then
			PartySync.VerifiedPeers[peerId] = true
		end
		if syncEnabled then
			if senderSlot > 0 then
				SendSelfVitalsToSlot(senderSlot)
			end
			if not peerWasVerified then
				PushCurrentSelfTargetAfterHandshake()
			end
		end
		return true
	elseif cmd == "VREQ" then
		if syncEnabled and senderSlot > 0 then
			SendSelfVitalsToSlot(senderSlot)
		end
		return true
	elseif cmd == "VIT" then
		-- Format: <peerId>:<curHp>:<maxHp>:<curMp>:<maxMp>:<curSp>:<maxSp>
		local pIdS, cHpS, mHpS, cMpS, mMpS, cSpS, mSpS = string.match(rest or "", "^(%d+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+)$")
		local peerId = tonumber(pIdS) or senderId
		if peerId > 0 and peerId ~= GetPlayerId() then
			PartySync.PeerVitals = PartySync.PeerVitals or {}
			PartySync.PeerVitals[peerId] = {
				curHp     = tonumber(cHpS) or 0,
				maxHp     = tonumber(mHpS) or 0,
				curMp     = tonumber(cMpS) or 0,
				maxMp     = tonumber(mMpS) or 0,
				curSp     = tonumber(cSpS) or 0,
				maxSp     = tonumber(mSpS) or 0,
				updatedAt = now,
			}
			local sIdx = PartyWindow.MobileSlotIdx[peerId]
			if sIdx then PartyHealthBar.RefreshSlot(sIdx) end
		end
		return true
	elseif cmd == "CLR" then
		if senderId > 0 then
			local prevTgt = PartySync.MemberTargets[senderId]
			local prevEnemyId = (prevTgt and tonumber(prevTgt.enemyId)) or tonumber(rest) or 0
			PartySync.MemberTargets[senderId] = nil
			local sIdx = PartyWindow.MobileSlotIdx[senderId]
			if sIdx then PartyHealthBar.RefreshSlot(sIdx) end
			if PartySync.SharedFocus and (PartySync.SharedFocus.callerId == senderId or (prevEnemyId > 0 and PartySync.SharedFocus.enemyId == prevEnemyId)) then
				PartySync.SharedFocus = nil
				TacticalFocusHUD.Refresh()
				PartySync.UpdateFieldArrows()
			end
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
			local rawNm = TrimString(eName or "")
			if IsValidCachedEnemyName(rawNm) then
				PartySync.CacheEnemyName(enemyId, rawNm)
			end
			local cleanName = PartySync.GetCachedEnemyName(enemyId, rawNm)
			local inSightNow = (IsMobile and IsMobile(enemyId)) == true
			local prevRec = PartySync.MemberTargets[senderId]
			local prevSeen = (prevRec and prevRec.enemyId == enemyId and prevRec.seenInSight == true) or false

			local isCall = (cmd == "CALL")
			PartySync.MemberTargets[senderId] = {
				enemyId     = enemyId,
				name        = cleanName,
				hpPct       = hpPct,
				wx          = wx,
				wy          = wy,
				updatedAt   = now,
				isCall      = isCall,
				reason      = reason or "",
				seenInSight = inSightNow or prevSeen,
				missingAt   = 0,
			}
			if inSightNow then
				PartyWindow.EnsureMobileRegistered(enemyId)
			end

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
	else
		-- BUG-045: Dispatch extension packets (EDBF / DBF / DBFC / AGGRO / etc.)
		local handlers = PartySync.PacketHandlers and PartySync.PacketHandlers[cmd]
		if handlers and #handlers > 0 then
			local parts = {}
			if rest and rest ~= "" then
				for seg in string.gmatch(rest, "([^:]+)") do
					parts[#parts + 1] = seg
				end
			end
			for _, fn in ipairs(handlers) do
				pcall(fn, senderId, senderName, parts, fullLineStr)
			end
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
	-- R-01-98: Never broadcast vanished / out-of-sight targets (prevents ghost 100% targets)
	if IsMobile and not IsMobile(enemyId) then return end

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local liveName = PartyWindow.GetMobileNameStr(enemyId)
	local cachedName = IsValidCachedEnemyName(liveName) and liveName or (PartySync.EnemyNameCache[enemyId] or "")
	local wireName = IsValidCachedEnemyName(cachedName) and cachedName or ""
	local dispName = (wireName ~= "") and wireName or "敵ターゲット"

	local hpPct, isDead = PartyWindow.GetMobileHpPct(enemyId)
	if isDead then return end
	hpPct = hpPct or 100
	local hpBucket = math.floor(hpPct / 10)

	if not isExplicitCall then
		if not PartySync.Config.SendPassiveTarget then return end
		local nameUpgraded = (enemyId == PartySync.LastSentEnemyId and PartySync.LastSentName == "" and wireName ~= "")
		local keepAliveDue = (enemyId == PartySync.LastSentEnemyId and (now - PartySync.LastSentAt) >= 12.0)
		if enemyId == PartySync.LastSentEnemyId and hpBucket == PartySync.LastSentHpBucket and not nameUpgraded and not keepAliveDue then
			return
		end
		if (now - PartySync.LastSentAt) < 1.50 and not nameUpgraded then
			return
		end
	else
		if (now - PartySync.LastCallAt) < 0.75 and enemyId == PartySync.LastSentEnemyId then
			return
		end
		PartySync.LastCallAt = now
	end

	local px = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.x)) or 0
	local py = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.y)) or 0
	local cmd = isExplicitCall and "CALL" or "TGT"
	local rTag = SanitizeProtocolText(reasonStr or (isExplicitCall and "Manual" or "Auto"))
	local safeName = SanitizeProtocolText(wireName)

	local sentCount = 0
	if GetPartyCount() > 0 then
		local payload = string.format("@ART:%s:%d:%d:%d:%d:%s:%s", cmd, enemyId, hpPct, px, py, rTag, safeName)
		sentCount = PartySync.BroadcastArtPacket(payload, false) or 0
	end

	-- R-01-96 / R-01-98: Only latch LastSent* when at least one peer actually received the packet (or explicit CALL)
	if sentCount > 0 or isExplicitCall then
		PartySync.LastSentEnemyId  = enemyId
		PartySync.LastSentHpBucket = hpBucket
		PartySync.LastSentName     = wireName
		PartySync.LastSentAt       = now
	end

	if GetPartyCount() > 0 and isExplicitCall and PartySync.Config.PublicPartyCall and SendChat then
		local reasonPrefix = (reasonStr and reasonStr ~= "" and reasonStr ~= "Manual") and ("[" .. reasonStr .. "] ") or ""
		local pubMsg = string.format("[Target] %s%s (HP %d%%)", reasonPrefix, dispName, hpPct)
		pcall(SendChat, L"/party", W(pubMsg))
	end

	if isExplicitCall then
		PartySync.SharedFocus = {
			enemyId    = enemyId,
			name       = dispName,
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
	local eid = 0
	if PartySync.SelfPinnedId > 0 and IsMobile and IsMobile(PartySync.SelfPinnedId) then
		local _, pinDead = PartyWindow.GetMobileHpPct(PartySync.SelfPinnedId)
		if not pinDead then
			eid = PartySync.SelfPinnedId
		end
	end
	if eid <= 0 then
		local curTgt = (WindowData and WindowData.CurrentTarget and (WindowData.CurrentTarget.HasTarget ~= false) and tonumber(WindowData.CurrentTarget.TargetId))
			or (TargetWindow and tonumber(TargetWindow.TargetId))
			or 0
		if curTgt > 0 and PartySync.IsEnemyCandidate(curTgt, true) then
			local _, curDead = PartyWindow.GetMobileHpPct(curTgt)
			if not curDead then
				eid = curTgt
				PartySync.SelfEnemyId = curTgt
			end
		end
	end
	if eid <= 0 and PartySync.SelfEnemyId > 0 then
		local _, seDead = PartyWindow.GetMobileHpPct(PartySync.SelfEnemyId)
		if not seDead and ((not IsMobile) or IsMobile(PartySync.SelfEnemyId)) then
			eid = PartySync.SelfEnemyId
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

	-- Guard FIRST: NEVER consume an active beneficial/spell target cursor automatically!
	-- Queueing before IsMobile(enemyId) ensures calls received while cursor is busy (or 1 step out of sight)
	-- are safely held and applied once the cursor closes and target is reachable.
	local cursorBusy = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	if cursorBusy and not isManualClick then
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		PartySync.PendingAssistId     = enemyId
		PartySync.PendingAssistExpire = now + 8.0
		return false
	end

	local knownMobile = ((IsMobile and IsMobile(enemyId)) == true)
		or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[enemyId] ~= nil)
	if not knownMobile then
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
--     BUG-148 Plan A: 258x94 Modern Dark, Gloss+Spark HP Bars
----------------------------------------------------------------
TacticalFocusHUD.WIN_NAME = "ArtemisTacticalFocusHUD"
TacticalFocusHUD.HP_BAR_W = 236
TacticalFocusHUD.HP_BAR_H = 4
TacticalFocusHUD._BtnState = {}
TacticalFocusHUD._BarState = {}

-- Pre-allocated immutable Modern Dark palette (zero per-frame GC allocation)
TacticalFocusHUD.STYLE = {
	winBg          = { r = 12,  g = 16,  b = 23,  a = 0.94 }, -- #0C1017
	winBorder      = { r = 78,  g = 88,  b = 104, a = 0.96 }, -- #4E5868
	divider        = { r = 36,  g = 46,  b = 63,  a = 0.95 }, -- #242E3F
	titleTxt       = { r = 220, g = 229, b = 242 },           -- #DCE5F2

	-- Subtle flat buttons & restrained dark-glow active states
	btnIdle        = {
		bg     = { r = 20,  g = 28,  b = 41,  a = 0.95 }, -- #141C29
		border = { r = 56,  g = 70,  b = 92,  a = 0.95 }, -- #38465C
		text   = { r = 199, g = 212, b = 230 },           -- #C7D4E6
	},
	btnMuted       = {
		bg     = { r = 20,  g = 28,  b = 41,  a = 0.92 }, -- #141C29
		border = { r = 56,  g = 70,  b = 92,  a = 0.90 }, -- #38465C
		text   = { r = 148, g = 163, b = 184 },           -- #94A3B8
	},
	btnCyanGlow    = {
		bg     = { r = 18,  g = 43,  b = 62,  a = 0.96 }, -- #122B3E
		border = { r = 56,  g = 189, b = 248, a = 0.96 }, -- #38BDF8
		text   = { r = 125, g = 211, b = 252 },           -- #7DD3FC
	},
	btnAmberAssist = {
		bg     = { r = 53,  g = 32,  b = 11,  a = 0.96 }, -- #35200B
		border = { r = 217, g = 119, b = 6,   a = 0.96 }, -- #D97706
		text   = { r = 253, g = 230, b = 138 },           -- #FDE68A
	},
	btnAmberSync   = {
		bg     = { r = 61,  g = 40,  b = 10,  a = 0.98 }, -- #3D280A
		border = { r = 245, g = 158, b = 11,  a = 0.98 }, -- #F59E0B
		text   = { r = 254, g = 240, b = 138 },           -- #FEF08A
	},
	btnHoverBg     = { r = 34,  g = 46,  b = 66,  a = 0.98 },
	btnHoverBdr    = { r = 110, g = 198, b = 245, a = 1.0  },
	lockLockedBg   = { r = 45,  g = 33,  b = 12,  a = 0.96 }, -- #2D210C
	lockLockedBdr  = { r = 217, g = 158, b = 38,  a = 0.96 }, -- #D99E26

	-- Self Focus Card (Cyan Accent)
	selfCardBg     = { r = 14,  g = 20,  b = 30,  a = 0.96 }, -- #0E141E
	selfCardBdr    = { r = 42,  g = 54,  b = 72,  a = 0.92 }, -- #2A3648
	selfAccent     = { r = 56,  g = 189, b = 248, a = 0.95 }, -- #38BDF8
	selfTagBdr     = { r = 35,  g = 83,  b = 120, a = 0.95 }, -- #235378
	selfTagBg      = { r = 16,  g = 43,  b = 64,  a = 0.96 }, -- #102B40
	selfTagTxt     = { r = 125, g = 211, b = 252 },           -- #7DD3FC

	-- Party Shared Focus Card (Amber Accent)
	sharedCardBg   = { r = 20,  g = 18,  b = 22,  a = 0.96 }, -- #141216
	sharedCardBdr  = { r = 62,  g = 51,  b = 37,  a = 0.92 }, -- #3E3325
	sharedAccent   = { r = 245, g = 158, b = 11,  a = 0.95 }, -- #F59E0B
	sharedAccSync  = { r = 252, g = 211, b = 77,  a = 0.98 }, -- #FCD34D
	sharedTagBdr   = { r = 110, g = 74,  b = 22,  a = 0.95 }, -- #6E4A16
	sharedTagBg    = { r = 54,  g = 37,  b = 11,  a = 0.96 }, -- #36250B
	sharedTagTxt   = { r = 252, g = 211, b = 77  },           -- #FCD34D

	-- Typography & Unified Enemy HP Bar (PlayerHUD / MobileHealthBar matched)
	nameActive     = { r = 241, g = 245, b = 249 },           -- #F1F5F9
	nameShared     = { r = 254, g = 243, b = 199 },           -- #FEF3C7
	nameSync       = { r = 253, g = 230, b = 138 },           -- #FDE68A
	nameOor        = { r = 156, g = 163, b = 175 },           -- #9CA3AF
	nameMuted      = { r = 124, g = 142, b = 163 },           -- #7C8EA3
	metaTxt        = { r = 148, g = 163, b = 184 },           -- #94A3B8
	hpTrough       = { r = 28,  g = 12,  b = 16  },           -- #1C0C10
	hpFill         = { r = 206, g = 36,  b = 46  },           -- #CE242E
	hpSpark        = { r = 255, g = 228, b = 230 },           -- #FFE4E6
}

local function StyleFocusButton(btnName, labelText, pal, isEn)
	if not DoesWindowNameExist(btnName) then return end
	local st = TacticalFocusHUD._BtnState[btnName]
	if st and st.pal == pal and st.text == labelText and st.isEn == isEn then
		return
	end
	if not st then
		st = {}
		TacticalFocusHUD._BtnState[btnName] = st
	end
	st.pal  = pal
	st.text = labelText
	st.isEn = isEn

	local UI = Artemis and Artemis.UI
	local meta = UI and UI.Buttons and UI.Buttons[btnName]
	if meta then
		meta.bg              = pal.bg
		meta.border          = pal.border
		meta.hasCustomBg     = true
		meta.hasCustomBorder = true
		meta.textColor       = pal.text
		meta.rawText         = labelText
	end
	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetTintColor(btnName .. "BG", pal.bg.r, pal.bg.g, pal.bg.b)
		WindowSetAlpha(btnName .. "BG", pal.bg.a or 0.95)
	end
	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", pal.border.r, pal.border.g, pal.border.b)
		WindowSetAlpha(btnName .. "Border", pal.border.a or 0.95)
	end
	if DoesWindowNameExist(btnName .. "BGStripe") then
		WindowSetShowing(btnName .. "BGStripe", false)
	end
	if DoesWindowNameExist(btnName .. "Label") then
		LabelSetText(btnName .. "Label", W(labelText))
		LabelSetTextColor(btnName .. "Label", pal.text.r, pal.text.g, pal.text.b)
	end
end

local function UpdateFocusHpBar(prefix, active, pct, inSight)
	local S = TacticalFocusHUD.STYLE
	local barW = TacticalFocusHUD.HP_BAR_W
	local barH = TacticalFocusHUD.HP_BAR_H
	local fillW = 0
	if active then
		fillW = math.floor(Clamp((pct or 0) / 100.0, 0, 1) * barW + 0.5)
	end
	local showSpark = active and (fillW >= 3) and (fillW < barW)
	local troughAlpha = active and 0.96 or 0.35
	local fillAlpha = (active and inSight) and 1.0 or 0.45

	local st = TacticalFocusHUD._BarState[prefix]
	if st and st.active == active and st.fillW == fillW and st.inSight == inSight and st.showSpark == showSpark then
		return
	end
	if not st then
		st = {}
		TacticalFocusHUD._BarState[prefix] = st
	end
	st.active    = active
	st.fillW     = fillW
	st.inSight   = inSight
	st.showSpark = showSpark

	local trough = prefix .. "HpTrough"
	local fill   = prefix .. "HpFill"
	local gloss  = prefix .. "HpGloss"
	local spark  = prefix .. "HpSpark"

	if DoesWindowNameExist(trough) then
		WindowSetTintColor(trough, S.hpTrough.r, S.hpTrough.g, S.hpTrough.b)
		WindowSetAlpha(trough, troughAlpha)
	end
	if DoesWindowNameExist(fill) then
		local showFill = (active and fillW > 0)
		WindowSetShowing(fill, showFill)
		if showFill then
			WindowSetDimensions(fill, fillW, barH)
			WindowSetTintColor(fill, S.hpFill.r, S.hpFill.g, S.hpFill.b)
			WindowSetAlpha(fill, fillAlpha)
		end
	end
	if DoesWindowNameExist(gloss) then
		local showGloss = (active and fillW > 0)
		WindowSetShowing(gloss, showGloss)
		if showGloss then
			WindowSetDimensions(gloss, fillW, 2)
			WindowSetAlpha(gloss, inSight and 0.20 or 0.09)
		end
	end
	if DoesWindowNameExist(spark) then
		WindowSetShowing(spark, showSpark)
		if showSpark then
			WindowClearAnchors(spark)
			WindowAddAnchor(spark, "topleft", trough, "topleft", fillW - 2, 0)
			WindowSetAlpha(spark, inSight and 0.90 or 0.40)
		end
	end
end

function TacticalFocusHUD.ApplyPosition()
	local win = TacticalFocusHUD.WIN_NAME
	if not DoesWindowNameExist(win) then return end
	if WindowGetMoving and WindowGetMoving(win) then return end
	local cfg = PartySync.Config
	local x, y
	if cfg.FocusHUDPosSaved == true then
		local hudScale = Clamp(tonumber(cfg.FocusHUDScale) or 1.0, PartyWindow.SCALE_MIN, PartyWindow.SCALE_MAX)
		x, y = ClampUiPos(cfg.FocusHUDX, cfg.FocusHUDY, (TacticalFocusHUD.BASE_W or 258) * hudScale, (TacticalFocusHUD.BASE_H or 94) * hudScale)
	else
		local _, _, hx, hy = PartyWindow.ComputeCenteredPairPositions()
		x, y = hx, hy
	end
	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", x, y)
end

function TacticalFocusHUD.SavePosition(markUserMoved)
	local win = TacticalFocusHUD.WIN_NAME
	if not DoesWindowNameExist(win) or not WindowGetShowing(win) then return false end
	local sx, sy = WindowGetScreenPosition(win)
	local bs = GetBaseScale()
	if not IsValidScreenPos(sx, sy, bs) then return false end
	local ux = math.floor((sx / bs) + 0.5)
	local uy = math.floor((sy / bs) + 0.5)
	if ux == 0 and uy == 0 and markUserMoved ~= true then
		return false
	end
	if markUserMoved == true or PartySync.Config.FocusHUDPosSaved == true then
		PartySync.Config.FocusHUDX = ux
		PartySync.Config.FocusHUDY = uy
		if markUserMoved == true then
			PartySync.Config.FocusHUDPosSaved = true
		end
		PartyWindow.SaveSettings()
		return true
	end
	return false
end

function TacticalFocusHUD.ApplyTheme()
	local win = TacticalFocusHUD.WIN_NAME
	if not DoesWindowNameExist(win) then return end
	local S = TacticalFocusHUD.STYLE

	-- BUG-148: Enforce Modern Dark shell + strip all legacy BGStripe / top Accent bars
	if DoesWindowNameExist(win .. "BGStripe") then WindowSetShowing(win .. "BGStripe", false) end
	if DoesWindowNameExist(win .. "Accent") then WindowSetShowing(win .. "Accent", false) end
	if DoesWindowNameExist(win .. "SelfCardBGStripe") then WindowSetShowing(win .. "SelfCardBGStripe", false) end
	if DoesWindowNameExist(win .. "SharedCardBGStripe") then WindowSetShowing(win .. "SharedCardBGStripe", false) end

	if DoesWindowNameExist(win .. "BG") then
		WindowSetTintColor(win .. "BG", S.winBg.r, S.winBg.g, S.winBg.b)
		WindowSetAlpha(win .. "BG", S.winBg.a)
	end
	if DoesWindowNameExist(win .. "Border") then
		WindowSetTintColor(win .. "Border", S.winBorder.r, S.winBorder.g, S.winBorder.b)
		WindowSetAlpha(win .. "Border", S.winBorder.a)
	end
	if DoesWindowNameExist(win .. "HeaderDivider") then
		WindowSetTintColor(win .. "HeaderDivider", S.divider.r, S.divider.g, S.divider.b)
		WindowSetAlpha(win .. "HeaderDivider", S.divider.a)
	end
	if DoesWindowNameExist(win .. "Title") then
		LabelSetTextColor(win .. "Title", S.titleTxt.r, S.titleTxt.g, S.titleTxt.b)
	end

	-- Self Focus Card
	if DoesWindowNameExist(win .. "SelfCardBG") then
		WindowSetTintColor(win .. "SelfCardBG", S.selfCardBg.r, S.selfCardBg.g, S.selfCardBg.b)
		WindowSetAlpha(win .. "SelfCardBG", S.selfCardBg.a)
	end
	if DoesWindowNameExist(win .. "SelfCardBorder") then
		WindowSetTintColor(win .. "SelfCardBorder", S.selfCardBdr.r, S.selfCardBdr.g, S.selfCardBdr.b)
		WindowSetAlpha(win .. "SelfCardBorder", S.selfCardBdr.a)
	end
	if DoesWindowNameExist(win .. "SelfAccentBar") then
		WindowSetTintColor(win .. "SelfAccentBar", S.selfAccent.r, S.selfAccent.g, S.selfAccent.b)
		WindowSetAlpha(win .. "SelfAccentBar", S.selfAccent.a)
	end
	if DoesWindowNameExist(win .. "SelfTagBorder") then
		WindowSetTintColor(win .. "SelfTagBorder", S.selfTagBdr.r, S.selfTagBdr.g, S.selfTagBdr.b)
		WindowSetAlpha(win .. "SelfTagBorder", S.selfTagBdr.a)
	end
	if DoesWindowNameExist(win .. "SelfTagBg") then
		WindowSetTintColor(win .. "SelfTagBg", S.selfTagBg.r, S.selfTagBg.g, S.selfTagBg.b)
		WindowSetAlpha(win .. "SelfTagBg", S.selfTagBg.a)
	end
	if DoesWindowNameExist(win .. "SelfTag") then
		LabelSetTextColor(win .. "SelfTag", S.selfTagTxt.r, S.selfTagTxt.g, S.selfTagTxt.b)
	end
	if DoesWindowNameExist(win .. "SelfInfo") then
		LabelSetTextColor(win .. "SelfInfo", S.metaTxt.r, S.metaTxt.g, S.metaTxt.b)
	end

	-- Party Shared Focus Card
	if DoesWindowNameExist(win .. "SharedCardBG") then
		WindowSetTintColor(win .. "SharedCardBG", S.sharedCardBg.r, S.sharedCardBg.g, S.sharedCardBg.b)
		WindowSetAlpha(win .. "SharedCardBG", S.sharedCardBg.a)
	end
	if DoesWindowNameExist(win .. "SharedCardBorder") then
		WindowSetTintColor(win .. "SharedCardBorder", S.sharedCardBdr.r, S.sharedCardBdr.g, S.sharedCardBdr.b)
		WindowSetAlpha(win .. "SharedCardBorder", S.sharedCardBdr.a)
	end
	if DoesWindowNameExist(win .. "SharedTagBorder") then
		WindowSetTintColor(win .. "SharedTagBorder", S.sharedTagBdr.r, S.sharedTagBdr.g, S.sharedTagBdr.b)
		WindowSetAlpha(win .. "SharedTagBorder", S.sharedTagBdr.a)
	end
	if DoesWindowNameExist(win .. "SharedTagBg") then
		WindowSetTintColor(win .. "SharedTagBg", S.sharedTagBg.r, S.sharedTagBg.g, S.sharedTagBg.b)
		WindowSetAlpha(win .. "SharedTagBg", S.sharedTagBg.a)
	end
	if DoesWindowNameExist(win .. "SharedTag") then
		LabelSetTextColor(win .. "SharedTag", S.sharedTagTxt.r, S.sharedTagTxt.g, S.sharedTagTxt.b)
	end
	if DoesWindowNameExist(win .. "SharedMeta") then
		LabelSetTextColor(win .. "SharedMeta", S.metaTxt.r, S.metaTxt.g, S.metaTxt.b)
	end

	-- Invalidate button/bar dirty caches so next Refresh re-applies cleanly
	TacticalFocusHUD._BtnState   = {}
	TacticalFocusHUD._BarState   = {}
	TacticalFocusHUD._LastLocked = nil
end

function TacticalFocusHUD.Build()
	local UI  = Artemis.UI
	local win = TacticalFocusHUD.WIN_NAME
	if DoesWindowNameExist(win) then return end

	local S = TacticalFocusHUD.STYLE
	local initX, initY
	if PartySync.Config.FocusHUDPosSaved == true then
		initX, initY = ClampUiPos(PartySync.Config.FocusHUDX, PartySync.Config.FocusHUDY, TacticalFocusHUD.BASE_W or 258, TacticalFocusHUD.BASE_H or 94)
	else
		local _, _, hx, hy = PartyWindow.ComputeCenteredPairPositions()
		initX, initY = hx, hy
	end

	UI.CreateWindow({
		name          = win,
		width         = TacticalFocusHUD.BASE_W or 258,
		height        = TacticalFocusHUD.BASE_H or 94,
		point         = "topleft",
		x             = initX,
		y             = initY,
		visible       = false,
		movable       = not PartySync.Config.FocusHUDLocked,
		savePos       = false,
		showAccent    = false,
		bg            = S.winBg,
		border        = S.winBorder,
		onLButtonDown = function()
			if not PartySync.Config.FocusHUDLocked and not (Artemis and Artemis.UILock) and not IsPendingChildButtonClick() then
				TacticalFocusHUD._Dragging = true
				local sx, sy = WindowGetScreenPosition(win)
				TacticalFocusHUD._DragStartX = sx
				TacticalFocusHUD._DragStartY = sy
			end
		end,
		onLButtonUp   = function()
			local wasDrag = (TacticalFocusHUD._Dragging == true)
			local startX, startY = TacticalFocusHUD._DragStartX, TacticalFocusHUD._DragStartY
			TacticalFocusHUD._Dragging   = false
			TacticalFocusHUD._DragStartX = nil
			TacticalFocusHUD._DragStartY = nil
			-- Stop moving FIRST so SnapUtils.EndWindowSnap / ClampWindowToScreen finalizes coordinates before saving
			if not PartySync.Config.FocusHUDLocked and not (Artemis and Artemis.UILock) and WindowSetMoving then
				WindowSetMoving(win, false)
			end
			if wasDrag and DoesWindowNameExist(win) and WindowGetShowing(win) then
				local sx, sy = WindowGetScreenPosition(win)
				local moved = (startX == nil or startY == nil) or (sx and sy and (math.abs(sx - startX) >= 2 or math.abs(sy - startY) >= 2))
				TacticalFocusHUD.SavePosition(moved == true)
			end
		end,
		onRClick      = function() TacticalFocusHUD.OpenContextMenu() end,
	})
	if DoesWindowNameExist(win .. "BGStripe") then WindowSetShowing(win .. "BGStripe", false) end
	if DoesWindowNameExist(win .. "Accent") then WindowSetShowing(win .. "Accent", false) end

	-- Header bottom divider (1px #242E3F at y = 23)
	CreateWindowFromTemplate(win .. "HeaderDivider", "ArtemisSolidRectTemplate", win)
	WindowClearAnchors(win .. "HeaderDivider")
	WindowAddAnchor(win .. "HeaderDivider", "topleft", win, "topleft", 1, 23)
	WindowSetDimensions(win .. "HeaderDivider", 256, 1)
	WindowSetTintColor(win .. "HeaderDivider", S.divider.r, S.divider.g, S.divider.b)
	WindowSetAlpha(win .. "HeaderDivider", S.divider.a)

	-- Slim Header Bar (y = 0..23, w = 258, unified with PartyWindow v2)
	local btnLock = win .. "BtnLock"
	UI.CreateIconButton(win, btnLock, {
		icon           = PartySync.Config.FocusHUDLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
		x              = 5,
		y              = 3,
		width          = 17,
		height         = 17,
		iconSize       = 12,
		iconSourceSize = 64,
		bg             = S.btnIdle.bg,
		border         = S.btnIdle.border,
		hoverBg        = S.btnHoverBg,
		hoverBorder    = S.btnHoverBdr,
		tooltip        = "Focus HUD の位置ロック切替",
		onClick        = function()
			PartySync.Config.FocusHUDLocked = not PartySync.Config.FocusHUDLocked
			PartyWindow.SaveSettings()
			TacticalFocusHUD.Refresh()
		end,
		onRClick       = function() TacticalFocusHUD.OpenContextMenu() end,
	})

	UI.CreateLabel(win, win .. "Title", {
		text = "FOCUS", x = 25, y = 4, width = 52, height = 16, wordWrap = false,
		fontScale = 0.62, color = S.titleTxt,
	})

	UI.CreateButton(win, win .. "BtnCall", {
		text = "Call", x = 80, y = 3, width = 34, height = 17, fontScale = 0.58, style = "default", noStripe = true,
		bg = S.btnIdle.bg, border = S.btnIdle.border, textColor = S.btnIdle.text,
		hoverBg = S.btnHoverBg, hoverBorder = S.btnHoverBdr,
		tooltip = "現在の敵ターゲットをパーティ共有目標としてコール送信します (Actions.CallPartyTarget)\nドラッグ: ホットバー・マクロへ登録",
		onMouseDown = function() PartySync.BeginDragFocusAction(PartySync.CALL_TARGET_ACTION_ID) end,
		onClick = function() PartySync.CallCurrentTarget("Manual") end,
	})

	UI.CreateButton(win, win .. "BtnAuto", {
		text = "Auto:OFF", x = 117, y = 3, width = 68, height = 17, fontScale = 0.56, style = "default", noStripe = true,
		bg = S.btnIdle.bg, border = S.btnIdle.border, textColor = S.btnIdle.text,
		hoverBg = S.btnHoverBg, hoverBorder = S.btnHoverBdr,
		tooltip = "自動アシスト追従切替 (OFF ➔ 注視者 ➔ リーダー ➔ 全員)\nカーソル待機中（ヒール等）は自動予約され誤爆しません",
		onClick = function()
			PartySync.Config.AutoAssistMode = (PartySync.Config.AutoAssistMode + 1) % 4
			PartyWindow.SaveSettings()
			TacticalFocusHUD.Refresh()
		end,
	})

	UI.CreateButton(win, win .. "BtnArrow", {
		text = "矢印:ON", x = 188, y = 3, width = 64, height = 17, fontScale = 0.56, style = "default", noStripe = true,
		bg = S.btnCyanGlow.bg, border = S.btnCyanGlow.border, textColor = S.btnCyanGlow.text,
		hoverBg = S.btnHoverBg, hoverBorder = S.btnHoverBdr,
		tooltip = "フィールド画面上の3レイヤーターゲット矢印 (頭上・足元リング・画面外追跡) ON/OFF",
		onClick = function()
			PartySync.Config.FieldArrowEnabled = not PartySync.Config.FieldArrowEnabled
			PartyWindow.SaveSettings()
			PartySync.UpdateFieldArrows()
			TacticalFocusHUD.Refresh()
		end,
	})

	-- Card 1: Self Focus (x = 6, y = 27, w = 246, h = 31)
	UI.CreateCard(win, win .. "SelfCard", {
		x = 6, y = 27, width = 246, height = 31,
		bg = S.selfCardBg,
		border = S.selfCardBdr,
		onClick = function()
			local eid = (PartySync.SelfPinnedId > 0) and PartySync.SelfPinnedId or PartySync.SelfEnemyId
			if eid > 0 then PartySync.RequestAssist(eid, true) end
		end,
	})
	if DoesWindowNameExist(win .. "SelfCardBGStripe") then WindowSetShowing(win .. "SelfCardBGStripe", false) end

	CreateWindowFromTemplate(win .. "SelfAccentBar", "ArtemisOverlayRectTemplate", win .. "SelfCard")
	WindowClearAnchors(win .. "SelfAccentBar")
	WindowAddAnchor(win .. "SelfAccentBar", "topleft", win .. "SelfCard", "topleft", 1, 1)
	WindowSetDimensions(win .. "SelfAccentBar", 2, 29)
	WindowSetTintColor(win .. "SelfAccentBar", S.selfAccent.r, S.selfAccent.g, S.selfAccent.b)
	WindowSetAlpha(win .. "SelfAccentBar", S.selfAccent.a)

	CreateWindowFromTemplate(win .. "SelfTagBorder", "ArtemisSolidRectTemplate", win .. "SelfCard")
	WindowClearAnchors(win .. "SelfTagBorder")
	WindowAddAnchor(win .. "SelfTagBorder", "topleft", win .. "SelfCard", "topleft", 7, 5)
	WindowSetDimensions(win .. "SelfTagBorder", 34, 15)
	WindowSetTintColor(win .. "SelfTagBorder", S.selfTagBdr.r, S.selfTagBdr.g, S.selfTagBdr.b)
	WindowSetAlpha(win .. "SelfTagBorder", S.selfTagBdr.a)

	CreateWindowFromTemplate(win .. "SelfTagBg", "ArtemisSolidRectTemplate", win .. "SelfCard")
	WindowClearAnchors(win .. "SelfTagBg")
	WindowAddAnchor(win .. "SelfTagBg", "topleft", win .. "SelfCard", "topleft", 8, 6)
	WindowSetDimensions(win .. "SelfTagBg", 32, 13)
	WindowSetTintColor(win .. "SelfTagBg", S.selfTagBg.r, S.selfTagBg.g, S.selfTagBg.b)
	WindowSetAlpha(win .. "SelfTagBg", S.selfTagBg.a)

	UI.CreateLabel(win .. "SelfCard", win .. "SelfTag", {
		text = "自分", x = 7, y = 5, width = 34, height = 15, fontScale = 0.52, align = "center",
		color = S.selfTagTxt,
	})
	UI.CreateLabel(win .. "SelfCard", win .. "SelfName", {
		text = "敵ターゲットなし", x = 45, y = 1, width = 142, height = 13, fontScale = 0.62, wordWrap = false,
		color = S.nameMuted,
	})
	UI.CreateLabel(win .. "SelfCard", win .. "SelfInfo", {
		text = "", x = 45, y = 13, width = 142, height = 11, fontScale = 0.52, align = "left", wordWrap = false,
		color = S.metaTxt,
	})
	UI.CreateButton(win .. "SelfCard", win .. "BtnPin", {
		text = "固定", x = 191, y = 4, width = 50, height = 18, fontScale = 0.56, style = "default", noStripe = true,
		bg = S.btnIdle.bg, border = S.btnIdle.border, textColor = S.btnIdle.text,
		hoverBg = S.btnHoverBg, hoverBorder = S.btnHoverBdr,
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

	-- Self Focus Gloss + Spark HP Bar (236 x 4px)
	CreateWindowFromTemplate(win .. "SelfHpTrough", "ArtemisSolidRectTemplate", win .. "SelfCard")
	WindowClearAnchors(win .. "SelfHpTrough")
	WindowAddAnchor(win .. "SelfHpTrough", "bottomleft", win .. "SelfCard", "bottomleft", 5, -2)
	WindowSetDimensions(win .. "SelfHpTrough", TacticalFocusHUD.HP_BAR_W, TacticalFocusHUD.HP_BAR_H)
	WindowSetTintColor(win .. "SelfHpTrough", S.hpTrough.r, S.hpTrough.g, S.hpTrough.b)
	WindowSetAlpha(win .. "SelfHpTrough", 0.35)
	WindowSetShowing(win .. "SelfHpTrough", true)

	CreateWindowFromTemplate(win .. "SelfHpFill", "ArtemisOverlayRectTemplate", win .. "SelfCard")
	WindowClearAnchors(win .. "SelfHpFill")
	WindowAddAnchor(win .. "SelfHpFill", "topleft", win .. "SelfHpTrough", "topleft", 0, 0)
	WindowSetDimensions(win .. "SelfHpFill", TacticalFocusHUD.HP_BAR_W, TacticalFocusHUD.HP_BAR_H)
	WindowSetTintColor(win .. "SelfHpFill", S.hpFill.r, S.hpFill.g, S.hpFill.b)
	WindowSetShowing(win .. "SelfHpFill", false)

	CreateWindowFromTemplate(win .. "SelfHpGloss", "ArtemisOverlayRectTemplate", win .. "SelfCard")
	WindowClearAnchors(win .. "SelfHpGloss")
	WindowAddAnchor(win .. "SelfHpGloss", "topleft", win .. "SelfHpTrough", "topleft", 0, 0)
	WindowSetDimensions(win .. "SelfHpGloss", TacticalFocusHUD.HP_BAR_W, 2)
	WindowSetTintColor(win .. "SelfHpGloss", 255, 255, 255)
	WindowSetAlpha(win .. "SelfHpGloss", 0.20)
	WindowSetShowing(win .. "SelfHpGloss", false)

	CreateWindowFromTemplate(win .. "SelfHpSpark", "ArtemisOverlayRectTemplate", win .. "SelfCard")
	WindowClearAnchors(win .. "SelfHpSpark")
	WindowAddAnchor(win .. "SelfHpSpark", "topleft", win .. "SelfHpTrough", "topleft", 0, 0)
	WindowSetDimensions(win .. "SelfHpSpark", 2, TacticalFocusHUD.HP_BAR_H)
	WindowSetTintColor(win .. "SelfHpSpark", S.hpSpark.r, S.hpSpark.g, S.hpSpark.b)
	WindowSetAlpha(win .. "SelfHpSpark", 0.90)
	WindowSetShowing(win .. "SelfHpSpark", false)

	-- Card 2: Party Shared Focus (x = 6, y = 61, w = 246, h = 31)
	UI.CreateCard(win, win .. "SharedCard", {
		x = 6, y = 61, width = 246, height = 31,
		bg = S.sharedCardBg,
		border = S.sharedCardBdr,
		onClick = function() Actions.TargetPartyFocus() end,
	})
	if DoesWindowNameExist(win .. "SharedCardBGStripe") then WindowSetShowing(win .. "SharedCardBGStripe", false) end

	CreateWindowFromTemplate(win .. "SharedAccentBar", "ArtemisOverlayRectTemplate", win .. "SharedCard")
	WindowClearAnchors(win .. "SharedAccentBar")
	WindowAddAnchor(win .. "SharedAccentBar", "topleft", win .. "SharedCard", "topleft", 1, 1)
	WindowSetDimensions(win .. "SharedAccentBar", 2, 29)
	WindowSetTintColor(win .. "SharedAccentBar", S.sharedAccent.r, S.sharedAccent.g, S.sharedAccent.b)
	WindowSetAlpha(win .. "SharedAccentBar", S.sharedAccent.a)

	CreateWindowFromTemplate(win .. "SharedTagBorder", "ArtemisSolidRectTemplate", win .. "SharedCard")
	WindowClearAnchors(win .. "SharedTagBorder")
	WindowAddAnchor(win .. "SharedTagBorder", "topleft", win .. "SharedCard", "topleft", 7, 5)
	WindowSetDimensions(win .. "SharedTagBorder", 40, 15)
	WindowSetTintColor(win .. "SharedTagBorder", S.sharedTagBdr.r, S.sharedTagBdr.g, S.sharedTagBdr.b)
	WindowSetAlpha(win .. "SharedTagBorder", S.sharedTagBdr.a)

	CreateWindowFromTemplate(win .. "SharedTagBg", "ArtemisSolidRectTemplate", win .. "SharedCard")
	WindowClearAnchors(win .. "SharedTagBg")
	WindowAddAnchor(win .. "SharedTagBg", "topleft", win .. "SharedCard", "topleft", 8, 6)
	WindowSetDimensions(win .. "SharedTagBg", 38, 13)
	WindowSetTintColor(win .. "SharedTagBg", S.sharedTagBg.r, S.sharedTagBg.g, S.sharedTagBg.b)
	WindowSetAlpha(win .. "SharedTagBg", S.sharedTagBg.a)

	UI.CreateLabel(win .. "SharedCard", win .. "SharedTag", {
		text = "PT共有", x = 7, y = 5, width = 40, height = 15, fontScale = 0.52, align = "center",
		color = S.sharedTagTxt,
	})
	UI.CreateLabel(win .. "SharedCard", win .. "SharedName", {
		text = "共有目標なし", x = 51, y = 1, width = 136, height = 13, fontScale = 0.62, wordWrap = false,
		color = S.nameMuted,
	})
	UI.CreateLabel(win .. "SharedCard", win .. "SharedMeta", {
		text = "", x = 51, y = 13, width = 136, height = 11, fontScale = 0.52, align = "left", wordWrap = false,
		color = S.metaTxt,
	})
	UI.CreateButton(win .. "SharedCard", win .. "BtnSyncAssist", {
		text = "待機", x = 191, y = 4, width = 50, height = 18, fontScale = 0.56, style = "default", noStripe = true,
		bg = S.btnIdle.bg, border = S.btnIdle.border, textColor = S.btnIdle.text,
		hoverBg = S.btnHoverBg, hoverBorder = S.btnHoverBdr,
		tooltip = "クリックでPT共有目標へ即座にターゲットを合わせます (Actions.TargetPartyFocus)\nドラッグ: ホットバー・マクロへ登録",
		onMouseDown = function() PartySync.BeginDragFocusAction(PartySync.ASSIST_FOCUS_ACTION_ID) end,
		onClick = function() Actions.TargetPartyFocus() end,
	})

	-- Shared Focus Gloss + Spark HP Bar (236 x 4px)
	CreateWindowFromTemplate(win .. "SharedHpTrough", "ArtemisSolidRectTemplate", win .. "SharedCard")
	WindowClearAnchors(win .. "SharedHpTrough")
	WindowAddAnchor(win .. "SharedHpTrough", "bottomleft", win .. "SharedCard", "bottomleft", 5, -2)
	WindowSetDimensions(win .. "SharedHpTrough", TacticalFocusHUD.HP_BAR_W, TacticalFocusHUD.HP_BAR_H)
	WindowSetTintColor(win .. "SharedHpTrough", S.hpTrough.r, S.hpTrough.g, S.hpTrough.b)
	WindowSetAlpha(win .. "SharedHpTrough", 0.35)
	WindowSetShowing(win .. "SharedHpTrough", true)

	CreateWindowFromTemplate(win .. "SharedHpFill", "ArtemisOverlayRectTemplate", win .. "SharedCard")
	WindowClearAnchors(win .. "SharedHpFill")
	WindowAddAnchor(win .. "SharedHpFill", "topleft", win .. "SharedHpTrough", "topleft", 0, 0)
	WindowSetDimensions(win .. "SharedHpFill", TacticalFocusHUD.HP_BAR_W, TacticalFocusHUD.HP_BAR_H)
	WindowSetTintColor(win .. "SharedHpFill", S.hpFill.r, S.hpFill.g, S.hpFill.b)
	WindowSetShowing(win .. "SharedHpFill", false)

	CreateWindowFromTemplate(win .. "SharedHpGloss", "ArtemisOverlayRectTemplate", win .. "SharedCard")
	WindowClearAnchors(win .. "SharedHpGloss")
	WindowAddAnchor(win .. "SharedHpGloss", "topleft", win .. "SharedHpTrough", "topleft", 0, 0)
	WindowSetDimensions(win .. "SharedHpGloss", TacticalFocusHUD.HP_BAR_W, 2)
	WindowSetTintColor(win .. "SharedHpGloss", 255, 255, 255)
	WindowSetAlpha(win .. "SharedHpGloss", 0.20)
	WindowSetShowing(win .. "SharedHpGloss", false)

	CreateWindowFromTemplate(win .. "SharedHpSpark", "ArtemisOverlayRectTemplate", win .. "SharedCard")
	WindowClearAnchors(win .. "SharedHpSpark")
	WindowAddAnchor(win .. "SharedHpSpark", "topleft", win .. "SharedHpTrough", "topleft", 0, 0)
	WindowSetDimensions(win .. "SharedHpSpark", 2, TacticalFocusHUD.HP_BAR_H)
	WindowSetTintColor(win .. "SharedHpSpark", S.hpSpark.r, S.hpSpark.g, S.hpSpark.b)
	WindowSetAlpha(win .. "SharedHpSpark", 0.90)
	WindowSetShowing(win .. "SharedHpSpark", false)

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[win] = true
	end
	TacticalFocusHUD.ApplyTheme()
end

local FOCUS_AUTO_LABELS = { [0] = "Auto:OFF", [1] = "• 注視", [2] = "• Leader", [3] = "• 全員" }

function TacticalFocusHUD.Refresh()
	TacticalFocusHUD.Build()
	local win = TacticalFocusHUD.WIN_NAME
	if not DoesWindowNameExist(win) then return end

	local wasShowing = (WindowGetShowing(win) == true)
	local cfg = PartySync.Config
	local partyCount = GetPartyCount()
	local shouldShow = (cfg.ShowFocusHUD == true)
		and (partyCount > 0 or (cfg.FocusHUDPartyOnly == false) or (TacticalFocusHUD.SoloTempOpen == true))

	if not shouldShow then
		SetShowingIfChanged(win, false)
		return
	end

	local hudEffScale = GetBaseScale() * cfg.FocusHUDScale
	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, hudEffScale, false)
	else
		WindowSetScale(win, hudEffScale)
	end
	if not wasShowing then
		TacticalFocusHUD.ApplyPosition()
	end
	-- Guarded SetShowingIfChanged prevents C++ BringToFront() Z-order ping-pong flicker!
	SetShowingIfChanged(win, true)

	local S = TacticalFocusHUD.STYLE
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local movable = not cfg.FocusHUDLocked
	WindowSetMovable(win, movable)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].movable = movable
	end

	local locked = (cfg.FocusHUDLocked == true)
	if TacticalFocusHUD._LastLocked ~= locked then
		TacticalFocusHUD._LastLocked = locked
		local lockTex = locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked"
		if Artemis.UI and Artemis.UI.UpdateIconButton and DoesWindowNameExist(win .. "BtnLock") then
			Artemis.UI.UpdateIconButton(win .. "BtnLock", {
				icon   = lockTex,
				bg     = locked and S.lockLockedBg or S.btnIdle.bg,
				border = locked and S.lockLockedBdr or S.btnIdle.border,
			})
		elseif DoesWindowNameExist(win .. "BtnLockIcon") then
			DynamicImageSetTexture(win .. "BtnLockIcon", lockTex, 0, 0)
			DynamicImageSetTextureDimensions(win .. "BtnLockIcon", 64, 64)
			WindowSetDimensions(win .. "BtnLockIcon", 12, 12)
		end
	end

	StyleFocusButton(win .. "BtnCall", "Call", S.btnIdle, isEn)
	StyleFocusButton(
		win .. "BtnAuto",
		FOCUS_AUTO_LABELS[cfg.AutoAssistMode] or "Auto:OFF",
		(cfg.AutoAssistMode > 0) and S.btnCyanGlow or S.btnIdle,
		isEn
	)
	StyleFocusButton(
		win .. "BtnArrow",
		cfg.FieldArrowEnabled and "矢印:ON" or "矢印:OFF",
		cfg.FieldArrowEnabled and S.btnCyanGlow or S.btnMuted,
		isEn
	)

	-- Card 1: Self Focus
	local selfId = (cfg.ShowFocusHUD and PartySync.SelfPinnedId > 0) and PartySync.SelfPinnedId or PartySync.SelfEnemyId
	if selfId > 0 then
		local selfInSight = (IsMobile and IsMobile(selfId)) == true
		local nm = PartySync.GetCachedEnemyName(selfId, nil)
		local pct, dead = PartyWindow.GetMobileHpPct(selfId)
		if dead then
			PartySync.ClearMemberEnemyIfDead(GetPlayerId(), selfId)
			selfId = 0
		else
			pct = pct or 100
			local fitNm = nm
			if Artemis and Artemis.UI and Artemis.UI.FitTextToWidth then
				fitNm = Artemis.UI.FitTextToWidth(fitNm, "UO_DefaultText", 0.62, 140, "..")
			end
			local dist = (selfInSight and GetDistanceFromPlayer) and tonumber(GetDistanceFromPlayer(selfId)) or nil
			local infoStr
			if not selfInSight then
				infoStr = "圏外"
			elseif dist and dist >= 0 then
				infoStr = isEn and string.format("%d · HP %d%%", dist, pct) or string.format("距離 %d · HP %d%%", dist, pct)
			else
				infoStr = string.format("HP %d%%", pct)
			end
			Artemis.UI.SetText(win .. "SelfName", fitNm)
			local nameCol = selfInSight and S.nameActive or S.nameOor
			LabelSetTextColor(win .. "SelfName", nameCol.r, nameCol.g, nameCol.b)
			Artemis.UI.SetText(win .. "SelfInfo", infoStr)
			LabelSetTextColor(win .. "SelfInfo", S.metaTxt.r, S.metaTxt.g, S.metaTxt.b)
			UpdateFocusHpBar(win .. "Self", true, pct, selfInSight)
		end
	end
	if selfId <= 0 then
		Artemis.UI.SetText(win .. "SelfName", "敵ターゲットなし")
		LabelSetTextColor(win .. "SelfName", S.nameMuted.r, S.nameMuted.g, S.nameMuted.b)
		Artemis.UI.SetText(win .. "SelfInfo", "")
		UpdateFocusHpBar(win .. "Self", false, 0, false)
	end
	StyleFocusButton(
		win .. "BtnPin",
		(PartySync.SelfPinnedId > 0) and "固定中" or "固定",
		(PartySync.SelfPinnedId > 0) and S.btnCyanGlow or S.btnIdle,
		isEn
	)

	-- Card 2: Party Shared Focus
	local sf = PartySync.SharedFocus
	if sf and sf.enemyId and sf.enemyId > 0 then
		local sfInSight = (IsMobile and IsMobile(sf.enemyId)) == true
		local nm = PartySync.GetCachedEnemyName(sf.enemyId, sf.name)
		local pct, dead = PartyWindow.GetMobilePctOrBroadcast(sf.enemyId, sf)
		if dead then
			PartySync.SharedFocus = nil
			sf = nil
		else
			pct = tonumber(pct) or 100
			local curActive = (TargetWindow and tonumber(TargetWindow.TargetId)) or 0
			local isSynced  = (curActive == sf.enemyId) or (selfId == sf.enemyId and curActive == selfId and selfId > 0)
			local dist = (sfInSight and GetDistanceFromPlayer) and tonumber(GetDistanceFromPlayer(sf.enemyId)) or nil
			local fitNm = nm
			if Artemis and Artemis.UI and Artemis.UI.FitTextToWidth then
				fitNm = Artemis.UI.FitTextToWidth(fitNm, "UO_DefaultText", 0.62, 134, "..")
			end
			local callerStr = TrimString(tostring(sf.callerName or ""))
			local metaPart
			if not sfInSight then
				metaPart = "圏外"
			elseif dist and dist >= 0 then
				metaPart = isEn and string.format("%d · %d%%", dist, pct) or string.format("距離 %d · %d%%", dist, pct)
			else
				metaPart = string.format("HP %d%%", pct)
			end
			if callerStr ~= "" then
				metaPart = metaPart .. "  by " .. callerStr
			end
			if Artemis and Artemis.UI and Artemis.UI.FitTextToWidth then
				metaPart = Artemis.UI.FitTextToWidth(metaPart, "UO_DefaultText", 0.52, 134, "..")
			end

			Artemis.UI.SetText(win .. "SharedName", fitNm)
			Artemis.UI.SetText(win .. "SharedMeta", metaPart)
			LabelSetTextColor(win .. "SharedMeta", S.metaTxt.r, S.metaTxt.g, S.metaTxt.b)
			if isSynced then
				LabelSetTextColor(win .. "SharedName", S.nameSync.r, S.nameSync.g, S.nameSync.b)
				StyleFocusButton(win .. "BtnSyncAssist", "SYNC!", S.btnAmberSync, isEn)
				if DoesWindowNameExist(win .. "SharedAccentBar") then
					WindowSetTintColor(win .. "SharedAccentBar", S.sharedAccSync.r, S.sharedAccSync.g, S.sharedAccSync.b)
				end
			else
				LabelSetTextColor(win .. "SharedName", S.nameShared.r, S.nameShared.g, S.nameShared.b)
				StyleFocusButton(win .. "BtnSyncAssist", "合わせる", S.btnAmberAssist, isEn)
				if DoesWindowNameExist(win .. "SharedAccentBar") then
					WindowSetTintColor(win .. "SharedAccentBar", S.sharedAccent.r, S.sharedAccent.g, S.sharedAccent.b)
				end
			end
			-- BUG-084 / BUG-148: SharedHpFill ALWAYS RED with Gloss + Spark
			UpdateFocusHpBar(win .. "Shared", true, pct, sfInSight)
		end
	end

	if not sf then
		Artemis.UI.SetText(win .. "SharedName", "共有目標なし")
		LabelSetTextColor(win .. "SharedName", S.nameMuted.r, S.nameMuted.g, S.nameMuted.b)
		Artemis.UI.SetText(win .. "SharedMeta", "")
		StyleFocusButton(win .. "BtnSyncAssist", "待機", S.btnIdle, isEn)
		if DoesWindowNameExist(win .. "SharedAccentBar") then
			WindowSetTintColor(win .. "SharedAccentBar", S.sharedAccent.r, S.sharedAccent.g, S.sharedAccent.b)
		end
		UpdateFocusHpBar(win .. "Shared", false, 0, false)
	end
end

function TacticalFocusHUD.OpenContextMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((PartySync.Config.FocusHUDPartyOnly and "✓ " or "　") .. "パーティ編成中のみ自動表示 (ソロ時は隠す)"),
		0, -3, 0, false
	)
	for _, pct in ipairs({ 65, 80, 100, 115, 130, 150 }) do
		local cur = math.floor(PartySync.Config.FocusHUDScale * 100 + 0.5)
		ContextMenu.CreateLuaContextMenuItemWithString(W(((cur == pct) and "✓ " or "　") .. "HUDサイズ: " .. tostring(pct) .. "%"), 0, pct, 0, false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("表示位置を画面中央にリセット"), 0, -4, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("共有目標表示をクリア"), 0, -1, 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("Focus HUD を隠す (ドックメニューから再表示可)"), 0, -2, 0, false)
	ContextMenu.ActivateLuaContextMenu(function(code)
		if code == -4 then
			PartyWindow.ResetPositionsToCenter()
		elseif code == -3 then
			PartySync.Config.FocusHUDPartyOnly = not PartySync.Config.FocusHUDPartyOnly
			if PartySync.Config.FocusHUDPartyOnly then
				TacticalFocusHUD.SoloTempOpen = false
			end
			PartyWindow.SaveSettings()
			TacticalFocusHUD.Refresh()
			PartySync.UpdateFieldArrows()
		elseif code == -1 then
			PartySync.SharedFocus = nil
			TacticalFocusHUD.Refresh()
			PartySync.UpdateFieldArrows()
		elseif code == -2 then
			TacticalFocusHUD.SoloTempOpen = false
			if GetPartyCount() > 0 or not PartySync.Config.FocusHUDPartyOnly then
				PartySync.Config.ShowFocusHUD = false
				PartyWindow.SaveSettings()
			end
			TacticalFocusHUD.Refresh()
			PartySync.UpdateFieldArrows()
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
	if PartySync._RingSlotCache then
		PartySync._RingSlotCache[slotIdx] = nil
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
			local dTxt  = (tileDist >= 0) and tostring(tileDist) or ""

			PartySync._RingSlotCache = PartySync._RingSlotCache or {}
			local rc = PartySync._RingSlotCache[slotIdx]
			if not rc then
				rc = {}
				PartySync._RingSlotCache[slotIdx] = rc
			end
			if rc.scale ~= finalScale then
				rc.scale = finalScale
				WindowSetScale(rw, finalScale)
			end
			if rc.px ~= px or rc.py ~= py or rc.anchorWin ~= anchorWin then
				rc.px = px; rc.py = py; rc.anchorWin = anchorWin
				WindowClearAnchors(rw)
				WindowAddAnchor(rw, "center", anchorWin, "center", px, py)
			end

			if math.abs(angle - (PartySync.ArrowState[angKey] or -999)) >= 1.0 and DoesWindowNameExist(rw .. "Arrow") then
				DynamicImageSetRotation(rw .. "Arrow", angle)
				PartySync.ArrowState[angKey] = angle
			end
			local colKey = colorRGB.r * 65536 + colorRGB.g * 256 + colorRGB.b
			if rc.colKey ~= colKey then
				rc.colKey = colKey
				if DoesWindowNameExist(rw .. "Arrow") then
					WindowSetTintColor(rw .. "Arrow", colorRGB.r, colorRGB.g, colorRGB.b)
				end
				if DoesWindowNameExist(rw .. "Dist") then
					LabelSetTextColor(rw .. "Dist", colorRGB.r, colorRGB.g, colorRGB.b)
				end
			end
			if rc.dTxt ~= dTxt then
				rc.dTxt = dTxt
				local dW = W(dTxt)
				if DoesWindowNameExist(rw .. "Dist") then
					LabelSetText(rw .. "Dist", dW)
				end
				if DoesWindowNameExist(rw .. "DistShadow") then
					LabelSetText(rw .. "DistShadow", dW)
				end
			end
			SetShowingIfChanged(rw, true)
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
				local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
				local dTxt = isEn and string.format("PT %d", tileDist) or string.format("PT目標 %d", tileDist)

				PartySync._RingSlotCache = PartySync._RingSlotCache or {}
				local rc = PartySync._RingSlotCache[slotIdx]
				if not rc then
					rc = {}
					PartySync._RingSlotCache[slotIdx] = rc
				end
				local ipx = math.floor(px + 0.5)
				local ipy = math.floor(py + 0.5)
				if rc.scale ~= finalScale then
					rc.scale = finalScale
					WindowSetScale(rw, finalScale)
				end
				if rc.px ~= ipx or rc.py ~= ipy or rc.anchorWin ~= anchorWin then
					rc.px = ipx; rc.py = ipy; rc.anchorWin = anchorWin
					WindowClearAnchors(rw)
					WindowAddAnchor(rw, "center", anchorWin, "center", px, py)
				end
				if math.abs(rot - (PartySync.ArrowState[angKey] or -999)) >= 1.0 and DoesWindowNameExist(rw .. "Arrow") then
					DynamicImageSetRotation(rw .. "Arrow", rot)
					PartySync.ArrowState[angKey] = rot
				end
				local colKey = colorRGB.r * 65536 + colorRGB.g * 256 + colorRGB.b
				if rc.colKey ~= colKey then
					rc.colKey = colKey
					if DoesWindowNameExist(rw .. "Arrow") then
						WindowSetTintColor(rw .. "Arrow", colorRGB.r, colorRGB.g, colorRGB.b)
					end
					if DoesWindowNameExist(rw .. "Dist") then
						LabelSetTextColor(rw .. "Dist", colorRGB.r, colorRGB.g, colorRGB.b)
					end
				end
				if rc.dTxt ~= dTxt then
					rc.dTxt = dTxt
					local dW = W(dTxt)
					if DoesWindowNameExist(rw .. "Dist") then
						LabelSetText(rw .. "Dist", dW)
					end
					if DoesWindowNameExist(rw .. "DistShadow") then
						LabelSetText(rw .. "DistShadow", dW)
					end
				end
				SetShowingIfChanged(rw, visible ~= false)
				return
			end
		end
	end

	HideRingSlot(slotIdx)
end

function PartySync.UpdateFieldArrows()
	local cfg = PartySync.Config
	local partyCount = GetPartyCount()
	local soloPinActive = (partyCount <= 0)
		and ((not cfg.FocusHUDPartyOnly) or (TacticalFocusHUD.SoloTempOpen == true))
		and (PartySync.SelfPinnedId > 0)

	if not cfg.FieldArrowEnabled or (partyCount <= 0 and not soloPinActive) then
		if PartySync._ArrowsCreated then
			DetachOverheadSlot(1)
			DetachOverheadSlot(2)
			HideRingSlot(1)
			HideRingSlot(2)
		end
		return
	end

	PartySync.EnsureFieldArrowPool()

	local sf = (partyCount > 0) and PartySync.SharedFocus or nil
	local sharedId = (sf and tonumber(sf.enemyId)) or 0
	local selfId   = (partyCount > 0)
		and ((PartySync.SelfPinnedId > 0) and PartySync.SelfPinnedId or PartySync.SelfEnemyId)
		or PartySync.SelfPinnedId
	local curTgt   = (TargetWindow and tonumber(TargetWindow.TargetId)) or 0

	if sharedId > 0 then
		local isSynced = (curTgt == sharedId) or (selfId == sharedId and selfId > 0)
		local col = isSynced and { r = 255, g = 225, b = 72 } or { r = 255, g = 96, b = 68 }
		local tag = isSynced and "SYNC!" or "PT FOCUS"
		local mult = isSynced and 1.15 or 1.00
		RenderTargetArrowsForSlot(1, sharedId, tag, col, mult, { x = sf.wx or 0, y = sf.wy or 0 }, sf.callerName)
	else
		DetachOverheadSlot(1)
		HideRingSlot(1)
	end

	if cfg.ShowSelfFocusArrow and selfId > 0 and selfId ~= sharedId then
		local col  = { r = 75, g = 222, b = 255 }
		local tag  = (PartySync.SelfPinnedId > 0) and "PIN FOCUS" or "FOCUS"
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

local function IsReachableAliveEnemy(eid)
	eid = tonumber(eid) or 0
	if eid <= 0 or eid == GetPlayerId() then return false end
	if HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(eid) then
		return false
	end
	local known = ((IsMobile and IsMobile(eid)) == true)
		or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[eid] ~= nil)
	if not known then return false end
	local _, isDead = PartyWindow.GetMobileHpPct(eid)
	return (not isDead)
end

function PartySync.ResolveEffectivePartyFocusId()
	local sf = PartySync.SharedFocus
	if sf and sf.enemyId and IsReachableAliveEnemy(sf.enemyId) then
		return tonumber(sf.enemyId)
	end
	for mid, on in pairs(PartySync.Config.CallerMarks) do
		if on then
			local t = PartySync.GetMemberEffectiveTarget(mid)
			if t and t.enemyId and IsReachableAliveEnemy(t.enemyId) then
				return tonumber(t.enemyId)
			end
		end
	end
	local leaderId = GetPartyLeaderId()
	if leaderId > 0 and leaderId ~= GetPlayerId() then
		local t = PartySync.GetMemberEffectiveTarget(leaderId)
		if t and t.enemyId and IsReachableAliveEnemy(t.enemyId) then
			return tonumber(t.enemyId)
		end
	end
	return 0
end

function PartySync.HasActivePartyFocus()
	return PartySync.ResolveEffectivePartyFocusId() > 0
end

function PartySync.IsPartyFocusSynced()
	local fId = PartySync.ResolveEffectivePartyFocusId()
	if fId <= 0 then return false end
	local curTgt = (WindowData and WindowData.CurrentTarget and (WindowData.CurrentTarget.HasTarget ~= false) and tonumber(WindowData.CurrentTarget.TargetId))
		or (TargetWindow and tonumber(TargetWindow.TargetId))
		or 0
	return (curTgt == fId)
end

function Actions.TargetPartyFocus()
	local fId = PartySync.ResolveEffectivePartyFocusId()
	if fId > 0 then
		return PartySync.RequestAssist(fId, true)
	end
	return false
end

function Actions.CreatePartyFocusMacro()
	if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.EnsurePartyFocusSampleMacro then
		Artemis.MacroStudio.EnsurePartyFocusSampleMacro(false)
	end
end

function Actions.TogglePartyWindow()
	local cfg = PartySync.Config
	if GetPartyCount() == 0 and not cfg.ShowSoloDock then
		cfg.DockVisible = true
		PartyWindow.SoloTempOpen = not PartyWindow.SoloTempOpen
	else
		PartyWindow.SoloTempOpen = false
		cfg.DockVisible = not cfg.DockVisible
	end
	PartyWindow.SaveSettings()
	PartyWindow.ReflowDock()
end

function Actions.ToggleTacticalFocusHUD()
	local cfg = PartySync.Config
	if GetPartyCount() == 0 and cfg.FocusHUDPartyOnly then
		cfg.ShowFocusHUD = true
		TacticalFocusHUD.SoloTempOpen = not TacticalFocusHUD.SoloTempOpen
	else
		TacticalFocusHUD.SoloTempOpen = false
		cfg.ShowFocusHUD = not cfg.ShowFocusHUD
	end
	PartyWindow.SaveSettings()
	TacticalFocusHUD.Refresh()
end

PartySync.CALL_TARGET_ACTION_ID     = 5778
PartySync.CALL_TARGET_ICON_ID       = 890076
PartySync.ASSIST_FOCUS_ACTION_ID    = 5779
PartySync.ASSIST_FOCUS_ICON_ID      = 890077
PartySync.TOGGLE_DOCK_ACTION_ID     = 5780
PartySync.TOGGLE_DOCK_ICON_ID       = 890086
PartySync.MACRO_PT_ATTACK_ICON_ID   = 890078

local function EnsureActionInGroupIndex(grpIdx, actId)
	if not ActionsWindow or not ActionsWindow.Groups or not ActionsWindow.Groups[grpIdx] then return end
	local idxList = ActionsWindow.Groups[grpIdx].index
	if type(idxList) ~= "table" then return end
	for i = 1, #idxList do
		if idxList[i] == actId then return end
	end
	idxList[#idxList + 1] = actId
end

function PartySync.RegisterActionData()
	if not ActionsWindow or type(ActionsWindow.ActionData) ~= "table" then return end
	local uType = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 56

	ActionsWindow.ActionData[PartySync.CALL_TARGET_ACTION_ID] = {
		type           = uType,
		inActionWindow = true,
		iconId         = PartySync.CALL_TARGET_ICON_ID,
		nameString     = W("PT目標コール送信"),
		detailString   = W("現在の敵ターゲット（または固定中の目標）をパーティ共有目標としてコール送信します。FOCUS HUD の [Call] ボタンと同じ動作をホットキーやマクロから即座に実行できます。"),
		callback       = L"script Actions.CallPartyTarget()",
		searchKeywords = "call party target focus share broadcast コール パーティ 目標 共有 ターゲット 送信 pt 標的 callpartytarget 5778",
	}
	ActionsWindow.ActionData[PartySync.ASSIST_FOCUS_ACTION_ID] = {
		type           = uType,
		inActionWindow = true,
		iconId         = PartySync.ASSIST_FOCUS_ICON_ID,
		nameString     = W("PT共有目標へアシスト照準"),
		detailString   = W("パーティ共有目標（または注視リーダーの標的）へ即座にターゲットを合わせます。FOCUS HUD の [合わせる] ボタンと同じ動作をホットキーやマクロから即座に実行できます。"),
		callback       = L"script Actions.TargetPartyFocus()",
		searchKeywords = "assist party focus target shared sync アシスト パーティ 共有 目標 照準 ターゲット pt 合わせる 同調 targetpartyfocus 5779",
	}
	ActionsWindow.ActionData[PartySync.TOGGLE_DOCK_ACTION_ID] = {
		type           = uType,
		inActionWindow = true,
		iconId         = PartySync.TOGGLE_DOCK_ICON_ID,
		nameString     = W("パーティドック開閉"),
		detailString   = W("Artemis パーティ管理ドックの表示・非表示を切り替えます。"),
		callback       = L"script Actions.TogglePartyWindow()",
		searchKeywords = "party dock window toggle パーティ ドック 開閉 表示 pt togglepartywindow 5780",
	}

	EnsureActionInGroupIndex(6, PartySync.CALL_TARGET_ACTION_ID)
	EnsureActionInGroupIndex(6, PartySync.ASSIST_FOCUS_ACTION_ID)
	EnsureActionInGroupIndex(16, PartySync.TOGGLE_DOCK_ACTION_ID)
end

PartySync.RegisterHotbarActions = PartySync.RegisterActionData

function PartySync.BeginDragFocusAction(actionId)
	PartySync.RegisterActionData()
	if not ActionsWindow or not ActionsWindow.ActionData or not DragSlotSetActionMouseClickData then return end
	local act = ActionsWindow.ActionData[actionId]
	if act then
		if ActionsWindow.RecordDraggedAction then
			ActionsWindow.RecordDraggedAction(actionId, act, actionId)
		end
		pcall(DragSlotSetActionMouseClickData, act.type, actionId, act.iconId)
	end
end

----------------------------------------------------------------
-- 16. Event Handlers & Fast/Slow Scheduler Loop
----------------------------------------------------------------
local function RefreshPartySlotsForMobileId(mobId)
	if mobId <= 0 then return end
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

-- R-01-103 / BUG-577 (ML-10): Pure MobileStatus.Event handler records per-stat timestamps ONLY for active party members
function PartyWindow.OnMobileStatusUpdated()
	local mobId = WindowData and WindowData.UpdateInstanceId and tonumber(WindowData.UpdateInstanceId) or 0
	if mobId > 0 and PartyWindow.MobileSlotIdx and PartyWindow.MobileSlotIdx[mobId] then
		local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
		if ms then
			local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			if (tonumber(ms.MaxHealth) or 0) > 0 then
				PartyWindow.LiveHpAt[mobId] = now
			end
			if (tonumber(ms.MaxMana) or 0) > 0 then
				PartyWindow.LiveMpAt[mobId] = now
			end
			if (tonumber(ms.MaxStamina) or 0) > 0 then
				PartyWindow.LiveSpAt[mobId] = now
			end
		end
		RefreshPartySlotsForMobileId(mobId)
	end
end

-- R-01-103: Separate handler for HealthBarColor / MobileName so auxiliary updates never stamp Live*At
function PartyWindow.OnMobileAuxUpdated()
	local mobId = WindowData and WindowData.UpdateInstanceId and tonumber(WindowData.UpdateInstanceId) or 0
	if mobId > 0 then
		RefreshPartySlotsForMobileId(mobId)
	end
end

-- R-01-103: Instant self-row refresh on PlayerStatus.Event
function PartyWindow.OnPlayerStatusUpdated()
	local myId = GetPlayerId()
	if myId > 0 then
		local slotIdx = PartyWindow.MobileSlotIdx[myId]
		if slotIdx then
			PartyHealthBar.RefreshSlot(slotIdx)
		end
	end
end

-- R-01-103: Re-ensure registration and refresh immediately on ENABLE/DISABLE_HEALTHBAR_WINDOW
function PartyWindow.OnHealthBarStateChanged()
	local mobId = WindowData and WindowData.UpdateInstanceId and tonumber(WindowData.UpdateInstanceId) or 0
	if mobId > 0 then
		local slotIdx = PartyWindow.MobileSlotIdx[mobId]
		if slotIdx then
			PartyWindow.EnsureMobileRegistered(mobId)
			PartyHealthBar.RefreshSlot(slotIdx)
		end
	end
end

----------------------------------------------------------------
-- BUG-045: Lightweight Silent PT Telemetry Broadcast Engine
--   - @ART:EDBF:<enemyId>:<DS|SPL|CS|CURSE>:<durSec>
--   - @ART:DBF:<myId>:<buffId>:<remainSec> / @ART:DBFC:<myId>:<buffId>
--   - @ART:AGGRO:<myId>:<attackerId>:<myHpPct>
--   Verified Artemis peers only; zero chat pollution; solo/login5s/restore guarded.
----------------------------------------------------------------
PartySync.Telemetry = PartySync.Telemetry or {
	Initialized          = false,
	LocalDebuffListeners = {},
	LastDbfSentAt        = {},
	LastAggroSentAt      = -999,
	LastEdbgSentAt       = {},
	PendingDSUntil       = 0,
	PendingSpell         = nil, -- { spellId, code, targetId, confirmAt, expireAt }
	LastDamagedEnemyId   = 0,
	LastDamagedEnemyAt   = -999,
	PrevCursorTarget     = false,
	WeaponSplinterCache  = { id = 0, isSplinter = false, checkedAt = -999 },
}

local TELEM_SELF_DEBUFF_IDS = {
	[1027] = true, -- Mortal Strike
	[1016] = true, -- Corpse Skin
	[1043] = true, -- Curse
	[1044] = true, -- Mass Curse
	[1122] = true, -- Splintering Effect
	[1015] = true, -- Blood Oath
	[1037] = true, -- Paralyze
	[1107] = true, -- Paralyze (alt)
	[1108] = true, -- Paralyze (alt2)
	[1038] = true, -- Poison
	[1039] = true, -- Bleed
}

local TELEM_FAIL_TIDS = {
	[502632] = true, [500641] = true, [502644] = true, [502630] = true,
	[502625] = true, [502800] = true, [500237] = true, [502803] = true,
	[500643] = true, [1019045] = true, [1061689] = true,
}

function PartySync.Telemetry.RegisterLocalDebuffListener(id, fn)
	if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return end
	PartySync.Telemetry.LocalDebuffListeners[id] = fn
end

function PartySync.Telemetry.UnregisterLocalDebuffListener(id)
	if type(id) == "string" then
		PartySync.Telemetry.LocalDebuffListeners[id] = nil
	end
end

local function CanSendPartyTelemetry()
	if (tonumber(PartySync.Config.SyncPeerMode) or 0) == 0 then return false end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if now <= 5.0 then return false end
	if BuffDebuff and BuffDebuff.IsRestoring == true then return false end
	if GetPartyCount() <= 1 then return false end
	return true
end

local function EmitEnemyDebuff(enemyId, code, durSec)
	enemyId = tonumber(enemyId) or 0
	if enemyId <= 0 or not PartySync.IsEnemyCandidate(enemyId, false) then return end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local key = tostring(enemyId) .. ":" .. tostring(code)
	local edbgTbl = PartySync.Telemetry.LastEdbgSentAt
	if (now - (edbgTbl[key] or -999)) < 1.2 then
		return
	end
	if not edbgTbl[key] then
		local cnt = 0
		for k, ts in pairs(edbgTbl) do
			if (now - (tonumber(ts) or 0)) > 15.0 then
				edbgTbl[k] = nil
			else
				cnt = cnt + 1
			end
		end
		if cnt >= 64 then
			PartySync.Telemetry.LastEdbgSentAt = {}
			edbgTbl = PartySync.Telemetry.LastEdbgSentAt
		end
	end
	edbgTbl[key] = now

	-- Notify local extensions immediately (works in 1on1 / solo too)
	for _, fn in pairs(PartySync.Telemetry.LocalDebuffListeners) do
		pcall(fn, enemyId, code, tonumber(durSec) or 0, GetPlayerId())
	end

	-- Broadcast silently to verified Artemis party peers when in party
	if CanSendPartyTelemetry() then
		PartySync.BroadcastArtPacket(string.format("EDBF:%d:%s:%d", enemyId, tostring(code), tonumber(durSec) or 0), false)
	end
end

local function HasEquippedSplinteringWeapon()
	local T = PartySync.Telemetry
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local eq = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[GetPlayerId()]
	local slots = { 1, 2 } -- EQPOS_RIGHTHAND=1, EQPOS_LEFTHAND=2
	for _, slotIdx in ipairs(slots) do
		local wId = 0
		if EquipmentData and EquipmentData.GetWeaponAbilityId then
			local slotTbl = eq and eq[slotIdx]
			wId = slotTbl and tonumber(slotTbl.slotId) or 0
		elseif eq and eq[slotIdx] then
			wId = tonumber(eq[slotIdx].slotId) or 0
		end
		if wId > 0 then
			if T.WeaponSplinterCache.id == wId and (now - (T.WeaponSplinterCache.checkedAt or -999)) < 3.0 then
				if T.WeaponSplinterCache.isSplinter then return true end
			else
				local found = false
				local ip = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[wId]
				if ip and type(ip.PropertiesTids) == "table" then
					for _, tid in ipairs(ip.PropertiesTids) do
						if tonumber(tid) == 1154670 then found = true; break end
					end
				end
				if not found and ip and type(ip.PropertiesList) == "table" then
					for _, wLine in ipairs(ip.PropertiesList) do
						local s = (Artemis and Artemis.UTF8 and Artemis.UTF8.FromWString and Artemis.UTF8.FromWString(wLine)) or tostring(wLine or "")
						local low = s:lower()
						if low:find("splintering", 1, true) or s:find("破砕", 1, true) or s:find("破片", 1, true) then
							found = true
							break
						end
					end
				end
				T.WeaponSplinterCache = { id = wId, isSplinter = found, checkedAt = now }
				if found then return true end
			end
		end
	end
	return false
end

local function ResolveRecentEnemyId()
	local T = PartySync.Telemetry
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if T.LastDamagedEnemyId > 0 and (now - (T.LastDamagedEnemyAt or -999)) <= 2.5 then
		return T.LastDamagedEnemyId
	end
	local curTgt = (TargetWindow and tonumber(TargetWindow.TargetId))
		or (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
	return curTgt
end

local function ResolveAttackerIdByName(attackerName)
	if not attackerName or attackerName == "" then return 0 end
	local wantLow = TrimString(attackerName):lower()
	if wantLow == "" then return 0 end
	if WindowData and WindowData.MobileName then
		for mid, entry in pairs(WindowData.MobileName) do
			local nid = tonumber(mid)
			if nid and nid > 0 and nid ~= GetPlayerId() and type(entry) == "table" and entry.MobName then
				local nStr = (Artemis and Artemis.UTF8 and Artemis.UTF8.FromWString and Artemis.UTF8.FromWString(entry.MobName)) or tostring(entry.MobName or "")
				if TrimString(nStr):lower() == wantLow then
					return nid
				end
			end
		end
	end
	return 0
end

local function BroadcastSelfAggro(attackerId)
	if not CanSendPartyTelemetry() then return end
	local T = PartySync.Telemetry
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if (now - (T.LastAggroSentAt or -999)) < 2.0 then return end
	T.LastAggroSentAt = now
	local myId = GetPlayerId()
	local curHp = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentHealth)) or 100
	local maxHp = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.MaxHealth)) or 100
	local hpPct = (maxHp > 0) and math.floor(Clamp((curHp / maxHp) * 100, 0, 100) + 0.5) or 100
	PartySync.BroadcastArtPacket(string.format("AGGRO:%d:%d:%d", myId, tonumber(attackerId) or 0, hpPct), false)
end

function PartySync.Telemetry.OnSelfBuffEvent(buffId, isRemoved, buffData, timerSec, isRestoring)
	buffId = tonumber(buffId) or 0
	if buffId <= 0 or isRestoring then return end
	local T = PartySync.Telemetry
	-- Cancel pending CS / Curse enemy debuff if Magic Reflection bounced it back onto self
	if not isRemoved and (buffId == 1016 or buffId == 1043 or buffId == 1044) and T.PendingSpell then
		T.PendingSpell = nil
	end
	if not TELEM_SELF_DEBUFF_IDS[buffId] then return end
	if not CanSendPartyTelemetry() then return end

	local myId = GetPlayerId()
	if myId <= 0 then return end
	if isRemoved then
		PartySync.BroadcastArtPacket(string.format("DBFC:%d:%d", myId, buffId), false)
	else
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		if (now - (T.LastDbfSentAt[buffId] or -999)) < 4.0 then return end
		T.LastDbfSentAt[buffId] = now
		local rem = math.max(0, math.floor((tonumber(timerSec) or 0) + 0.5))
		PartySync.BroadcastArtPacket(string.format("DBF:%d:%d:%d", myId, buffId, rem), false)
	end
end

function PartySync.Telemetry.OnTextArrived()
	if not SystemData then return end
	local T   = PartySync.Telemetry
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local tid = tonumber(SystemData.TextID) or 0
	local canSend = CanSendPartyTelemetry()
	local hasPending = (T.PendingSpell ~= nil)
	local hasDs = (tid >= 1063089 and tid <= 1063095 and now <= (T.PendingDSUntil or 0))
	local hasSpl = (tid == 1060159)

	-- BUG-577 (PB-15): Exit before UTF-8 conversion when telemetry sending is disabled and no local debuff check applies
	if not canSend and not hasPending and not hasDs and not hasSpl then
		return
	end

	-- 1. Cancel pending CS / Curse on spell failure / resist / reflection
	if hasPending and TELEM_FAIL_TIDS[tid] then
		T.PendingSpell = nil
	end

	-- 2. Death Strike (Spell 502) hit Cliloc range 1063089..1063095
	if hasDs then
		T.PendingDSUntil = 0
		local enemyId = ResolveRecentEnemyId()
		if enemyId > 0 then
			EmitEnemyDebuff(enemyId, "DS", 5)
		end
	end

	-- 3. Splintering Weapon (Cliloc 1060159 "Your target is bleeding!" while wielding Splintering weapon and NOT Bleed Attack SPM 2)
	if hasSpl then
		local lastSpm = (Interface and tonumber(Interface.LastSpecialMove)) or 0
		if lastSpm ~= 2 and HasEquippedSplinteringWeapon() then
			local enemyId = ResolveRecentEnemyId()
			if enemyId > 0 then
				EmitEnemyDebuff(enemyId, "SPL", 4)
			end
		end
	end

	-- 4. Self Aggro ("<Name> is attacking you!" / "<Name>があなたを攻撃") — decode UTF-8 ONLY when party telemetry is active
	if canSend and SystemData.Text then
		local txt = (Artemis and Artemis.UTF8 and Artemis.UTF8.FromWString and Artemis.UTF8.FromWString(SystemData.Text)) or tostring(SystemData.Text or "")
		if txt ~= "" then
			local attackerName = string.match(txt, "^(.+) is attacking you!")
				or string.match(txt, "^(.+)があなたを攻撃")
			if attackerName then
				local attId = ResolveAttackerIdByName(attackerName)
				BroadcastSelfAggro(attId)
			end
		end
	end
end

function PartySync.Telemetry.OnFastTick(now)
	local T = PartySync.Telemetry
	local curTarget = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
	if T.PrevCursorTarget and not curTarget and T.PendingSpell and (T.PendingSpell.targetId or 0) <= 0 then
		local tgt = (WindowData and WindowData.Cursor and tonumber(WindowData.Cursor.lastTarget))
			or (TargetWindow and tonumber(TargetWindow.TargetId)) or 0
		if tgt > 0 then
			T.PendingSpell.targetId  = tgt
			T.PendingSpell.confirmAt = now + 0.35
		end
	end
	T.PrevCursorTarget = curTarget

	local ps = T.PendingSpell
	if ps then
		if now > (ps.expireAt or 0) then
			T.PendingSpell = nil
		elseif (ps.targetId or 0) > 0 and ps.confirmAt and now >= ps.confirmAt then
			local eid, code = ps.targetId, ps.code
			T.PendingSpell = nil
			EmitEnemyDebuff(eid, code, 0)
		end
	end
end

function PartySync.Telemetry.Initialize()
	local T = PartySync.Telemetry
	if T.Initialized then return end
	T.Initialized = true

	if BuffDebuff and BuffDebuff.RegisterListener then
		BuffDebuff.RegisterListener("PartySyncTelemetry", T.OnSelfBuffEvent)
	end

	local function TrackSpellCast(spellId, targetId)
		spellId = tonumber(spellId) or 0
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		if spellId == 502 then -- Death Strike (NOT 504 Ki Attack!)
			T.PendingDSUntil = now + 10.0
		elseif spellId == 103 or spellId == 27 or spellId == 46 then
			local code = (spellId == 103) and "CS" or "CURSE"
			local tid  = tonumber(targetId) or 0
			T.PendingSpell = {
				spellId   = spellId,
				code      = code,
				targetId  = tid,
				confirmAt = (tid > 0) and (now + 0.35) or nil,
				expireAt  = now + 8.0,
			}
		end
	end

	if type(UserActionCastSpell) == "function" then
		local prev = UserActionCastSpell
		UserActionCastSpell = function(spellId, ...)
			TrackSpellCast(spellId, 0)
			return prev(spellId, ...)
		end
	end
	if type(UserActionCastSpellOnId) == "function" then
		local prev = UserActionCastSpellOnId
		UserActionCastSpellOnId = function(spellId, targetId, ...)
			TrackSpellCast(spellId, targetId)
			return prev(spellId, targetId, ...)
		end
	end
	if type(HandleSingleLeftClkTarget) == "function" then
		local prev = HandleSingleLeftClkTarget
		HandleSingleLeftClkTarget = function(targetId, ...)
			local nid = tonumber(targetId) or 0
			if nid > 0 and T.PendingSpell and (T.PendingSpell.targetId or 0) <= 0 then
				local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
				T.PendingSpell.targetId  = nid
				T.PendingSpell.confirmAt = now + 0.35
			end
			return prev(targetId, ...)
		end
	end
	if DamageWindow and type(DamageWindow.Init) == "function" then
		local prevDmg = DamageWindow.Init
		DamageWindow.Init = function(mobileId, amount, ...)
			local nid = tonumber(mobileId) or 0
			local myId = GetPlayerId()
			local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			if nid > 0 then
				if nid == myId then
					BroadcastSelfAggro(0)
				elseif PartySync.IsEnemyCandidate(nid, false) then
					T.LastDamagedEnemyId = nid
					T.LastDamagedEnemyAt = now
				end
			end
			return prevDmg(mobileId, amount, ...)
		end
	end
end

function PartyWindow.OnTextArrived()
	if not SystemData then return end
	if PartySync.Telemetry and PartySync.Telemetry.OnTextArrived then
		pcall(PartySync.Telemetry.OnTextArrived)
	end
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
	if PartySync.Telemetry and PartySync.Telemetry.OnFastTick then
		pcall(PartySync.Telemetry.OnFastTick, now)
	end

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
				local focusHudActive = TacticalFocusHUD and ((not PartySync.Config.FocusHUDPartyOnly) or TacticalFocusHUD.SoloTempOpen)
				if GetPartyCount() > 0 or focusHudActive then
					PartyWindow.EnsureMobileRegistered(curTgt)
				end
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

-- R-01-98: Detect killed / vanished self targets and send @ART:CLR
function PartySync.ValidateSelfTargets(now)
	now = now or ((Interface and tonumber(Interface.TimeSinceLogin)) or 0)
	local myId = GetPlayerId()
	if myId <= 0 then return end
	local changed = false

	if PartySync.SelfEnemyId > 0 then
		local eid = PartySync.SelfEnemyId
		local _, isDead = PartyWindow.GetMobileHpPct(eid)
		local aliveInSight = (not IsMobile) or IsMobile(eid)
		if isDead then
			PartySync.ClearMemberEnemyIfDead(myId, eid)
			changed = true
		elseif not aliveInSight then
			if (PartySync.SelfEnemyMissingAt or 0) <= 0 then
				PartySync.SelfEnemyMissingAt = now
			elseif (now - PartySync.SelfEnemyMissingAt) >= 1.5 then
				PartySync.ClearMemberEnemyIfDead(myId, eid)
				changed = true
			end
		else
			PartySync.SelfEnemyMissingAt = 0
		end
	else
		PartySync.SelfEnemyMissingAt = 0
	end

	if PartySync.SelfPinnedId > 0 then
		local pid = PartySync.SelfPinnedId
		local _, isDead = PartyWindow.GetMobileHpPct(pid)
		local aliveInSight = (not IsMobile) or IsMobile(pid)
		if isDead then
			PartySync.ClearMemberEnemyIfDead(myId, pid)
			changed = true
		elseif not aliveInSight then
			if (PartySync.SelfPinnedMissingAt or 0) <= 0 then
				PartySync.SelfPinnedMissingAt = now
			elseif (now - PartySync.SelfPinnedMissingAt) >= 8.0 then
				PartySync.ClearMemberEnemyIfDead(myId, pid)
				changed = true
			end
		else
			PartySync.SelfPinnedMissingAt = 0
		end
	else
		PartySync.SelfPinnedMissingAt = 0
	end

	if changed then
		local mySlot = PartyWindow.MobileSlotIdx[myId]
		if mySlot then PartyHealthBar.RefreshSlot(mySlot) end
		TacticalFocusHUD.Refresh()
		PartySync.UpdateFieldArrows()
	end
end

-- R-01-98: Prune stale remote targets (2.0s after vanishing from sight, or 22s TTL if never seen)
function PartySync.PruneStaleRemoteTargets(now)
	now = now or ((Interface and tonumber(Interface.TimeSinceLogin)) or 0)
	local changed = false
	for mid, rec in pairs(PartySync.MemberTargets) do
		if type(rec) == "table" and (tonumber(rec.enemyId) or 0) > 0 then
			local eid = tonumber(rec.enemyId)
			local _, isDead = PartyWindow.GetMobileHpPct(eid)
			local inSight = (IsMobile and IsMobile(eid)) == true
			local shouldDrop = false
			if isDead then
				shouldDrop = true
			elseif inSight then
				rec.seenInSight = true
				rec.missingAt = 0
			else
				if rec.seenInSight then
					if (tonumber(rec.missingAt) or 0) <= 0 then
						rec.missingAt = now
					elseif (now - rec.missingAt) >= 2.0 then
						shouldDrop = true
					end
				elseif (tonumber(rec.updatedAt) or 0) > 0 and (now - rec.updatedAt) >= 22.0 then
					shouldDrop = true
				end
			end
			if shouldDrop then
				PartySync.MemberTargets[mid] = nil
				if PartySync.SharedFocus and (PartySync.SharedFocus.callerId == mid or PartySync.SharedFocus.enemyId == eid) then
					PartySync.SharedFocus = nil
				end
				changed = true
			end
		end
	end

	local sf = PartySync.SharedFocus
	if sf and (tonumber(sf.enemyId) or 0) > 0 then
		local sfId = tonumber(sf.enemyId)
		local _, sfDead = PartyWindow.GetMobileHpPct(sfId)
		local sfInSight = (IsMobile and IsMobile(sfId)) == true
		if sfDead then
			PartySync.SharedFocus = nil
			changed = true
		elseif sfInSight then
			sf.seenInSight = true
			sf.missingAt = 0
		elseif sf.seenInSight then
			if (tonumber(sf.missingAt) or 0) <= 0 then
				sf.missingAt = now
			elseif (now - sf.missingAt) >= 2.0 then
				PartySync.SharedFocus = nil
				changed = true
			end
		elseif (tonumber(sf.updatedAt) or 0) > 0 and (now - sf.updatedAt) >= 22.0 then
			PartySync.SharedFocus = nil
			changed = true
		end
	end

	if changed then
		TacticalFocusHUD.Refresh()
		PartySync.UpdateFieldArrows()
	end
end

function PartyWindow.OnSlowTick()
	PartyInviteToast.EnforceEnginePopupFlag()
	local myId = GetPlayerId()
	local nowTick = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	PartySync.ValidateSelfTargets(nowTick)
	PartySync.PruneStaleRemoteTargets(nowTick)
	-- R-01-96: One-time handshake PING retry after 6s for any still-unverified party member
	if myId > 0 and (PartySync.Config.SyncPeerMode or 0) ~= 0 and GetPartyCount() > 1 then
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		PartySync.PingRetriedPeers = PartySync.PingRetriedPeers or {}
		local needRetry = false
		for i = 1, GetPartyCount() do
			local mid = PartyWindow.SlotMobileId[i] or 0
			if mid > 0 and mid ~= myId and not PartySync.VerifiedPeers[mid] and not PartySync.PingRetriedPeers[mid] then
				local pingedAt = tonumber(PartySync.PingedPeers[mid]) or 0
				if pingedAt > 0 and (now - pingedAt) >= 6.0 then
					PartySync.PingedPeers[mid] = nil
					PartySync.PingRetriedPeers[mid] = true
					needRetry = true
				end
			end
		end
		if needRetry then
			PartySync.BroadcastArtPacket("@ART:PING:" .. tostring(myId), true)
		end
		-- R-01-103: Request vitals via @ART:VREQ (10s interval, max 2 attempts) for verified peers still missing MP/ST
		PartySync.VitalReqMeta = PartySync.VitalReqMeta or {}
		for i = 1, GetPartyCount() do
			local mid = PartyWindow.SlotMobileId[i] or 0
			if mid > 0 and mid ~= myId and PartySync.VerifiedPeers[mid] == true then
				local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mid]
				local missingMpSp = (not ms) or ((tonumber(ms.MaxMana) or 0) <= 0) or ((tonumber(ms.MaxStamina) or 0) <= 0)
				local hasPv = PartySync.PeerVitals and PartySync.PeerVitals[mid] and (tonumber(PartySync.PeerVitals[mid].maxHp) or 0) > 0
				if missingMpSp and not hasPv then
					local meta = PartySync.VitalReqMeta[mid] or { count = 0, lastAt = -999 }
					if meta.count < 2 and (now - meta.lastAt) >= 10.0 then
						meta.count = meta.count + 1
						meta.lastAt = now
						PartySync.VitalReqMeta[mid] = meta
						SendTargetedTellToSlot(i, "@ART:VREQ:" .. tostring(myId))
					end
				end
			end
		end
	end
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

function PartyWindow.ResetPositionsToCenter()
	PartySync.Config.DockPosSaved     = false
	PartySync.Config.FocusHUDPosSaved = false
	if WindowUtils and WindowUtils.openWindows then
		WindowUtils.openWindows[PartyWindow.DOCK_WIN]      = nil
		WindowUtils.openWindows[TacticalFocusHUD.WIN_NAME] = nil
	end
	PartyWindow.ApplyDockPosition()
	TacticalFocusHUD.ApplyPosition()
	PartyWindow.SaveSettings()
end

function PartyWindow.SaveAllPositionsIfVisible()
	local savedDock = PartyWindow.SaveDockPosition(false)
	local savedHud  = TacticalFocusHUD.SavePosition(false)
	return savedDock or savedHud
end

function PartyWindow.RestoreSavedPositions()
	if WindowUtils and WindowUtils.openWindows then
		WindowUtils.openWindows[PartyWindow.DOCK_WIN]      = nil
		WindowUtils.openWindows[TacticalFocusHUD.WIN_NAME] = nil
	end
	if DoesWindowNameExist(PartyWindow.DOCK_WIN) then
		PartyWindow.ApplyDockPosition()
	end
	if DoesWindowNameExist(TacticalFocusHUD.WIN_NAME) then
		TacticalFocusHUD.ApplyPosition()
	end
end

function PartyWindow.OnCharacterSettingsUpdated()
	PartyWindow.LoadSettings()
	PartyWindow.RestoreSavedPositions()
	if DoesWindowNameExist(PartyWindow.DOCK_WIN) then
		PartyWindow.SetBarStyle(PartyWindow.GetBarStyle())
	end
	if TacticalFocusHUD and TacticalFocusHUD.Refresh then
		TacticalFocusHUD.Refresh()
	end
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

	local dockWin = PartyWindow.DOCK_WIN
	local dockMoving = DoesWindowNameExist(dockWin) and WindowGetMoving and WindowGetMoving(dockWin)
	if PartyWindow._DockDragging or dockMoving then
		local startX, startY = PartyWindow._DockDragStartX, PartyWindow._DockDragStartY
		PartyWindow._DockDragging   = false
		PartyWindow._DockDragStartX = nil
		PartyWindow._DockDragStartY = nil
		if dockMoving and WindowSetMoving then
			WindowSetMoving(dockWin, false)
		end
		if DoesWindowNameExist(dockWin) and WindowGetShowing(dockWin) then
			local sx, sy = WindowGetScreenPosition(dockWin)
			local moved = (startX == nil or startY == nil) or (sx and sy and (math.abs(sx - startX) >= 2 or math.abs(sy - startY) >= 2))
			PartyWindow.SaveDockPosition(moved == true)
		end
	end

	local fhudWin = TacticalFocusHUD.WIN_NAME
	local fhudMoving = DoesWindowNameExist(fhudWin) and WindowGetMoving and WindowGetMoving(fhudWin)
	if TacticalFocusHUD._Dragging or fhudMoving then
		local startX, startY = TacticalFocusHUD._DragStartX, TacticalFocusHUD._DragStartY
		TacticalFocusHUD._Dragging   = false
		TacticalFocusHUD._DragStartX = nil
		TacticalFocusHUD._DragStartY = nil
		if fhudMoving and WindowSetMoving then
			WindowSetMoving(fhudWin, false)
		end
		if DoesWindowNameExist(fhudWin) and WindowGetShowing(fhudWin) then
			local sx, sy = WindowGetScreenPosition(fhudWin)
			local moved = (startX == nil or startY == nil) or (sx and sy and (math.abs(sx - startX) >= 2 or math.abs(sy - startY) >= 2))
			TacticalFocusHUD.SavePosition(moved == true)
		end
	end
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
	if WindowUtils and WindowUtils.openWindows then
		WindowUtils.openWindows[PartyWindow.DOCK_WIN]      = nil
		WindowUtils.openWindows[TacticalFocusHUD.WIN_NAME] = nil
	end
	PartyInviteToast.EnforceEnginePopupFlag()
	PartyWindow.RegisterSettingsSchema()
	PartySync.RegisterHotbarActions()
	if PartySync.Telemetry and PartySync.Telemetry.Initialize then
		pcall(PartySync.Telemetry.Initialize)
	end
	PartyWindow.InstallSilentLootToggleHook()

	-- Ensure WaypointList & PlayerStatus are registered
	if WindowData and WindowData.WaypointList and WindowData.WaypointList.Type then
		pcall(RegisterWindowData, WindowData.WaypointList.Type, 0)
	end
	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Type then
		pcall(RegisterWindowData, WindowData.PlayerStatus.Type, 0)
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
		if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Event then
			WindowRegisterEventHandler(lWin, WindowData.PlayerStatus.Event, "PartyWindow.OnPlayerStatusUpdated")
		end
		if WindowData and WindowData.MobileStatus and WindowData.MobileStatus.Event then
			WindowRegisterEventHandler(lWin, WindowData.MobileStatus.Event, "PartyWindow.OnMobileStatusUpdated")
		end
		if WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor.Event then
			WindowRegisterEventHandler(lWin, WindowData.HealthBarColor.Event, "PartyWindow.OnMobileAuxUpdated")
		end
		if WindowData and WindowData.MobileName and WindowData.MobileName.Event then
			WindowRegisterEventHandler(lWin, WindowData.MobileName.Event, "PartyWindow.OnMobileAuxUpdated")
		end
		if SystemData.Events.ENABLE_HEALTHBAR_WINDOW then
			WindowRegisterEventHandler(lWin, SystemData.Events.ENABLE_HEALTHBAR_WINDOW, "PartyWindow.OnHealthBarStateChanged")
		end
		if SystemData.Events.DISABLE_HEALTHBAR_WINDOW then
			WindowRegisterEventHandler(lWin, SystemData.Events.DISABLE_HEALTHBAR_WINDOW, "PartyWindow.OnHealthBarStateChanged")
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

	PartyWindow.BuildDockWindow()
	PartyWindow.EnsurePoolAllocated()
	TacticalFocusHUD.Build()
	PartySync.EnsureFieldArrowPool()

	PartyWindow.SyncRosterAndLayout()
	TacticalFocusHUD.Refresh()
	PartySync.UpdateFieldArrows()
	if Artemis.Theme and Artemis.Theme.Listeners then
		Artemis.Theme.Listeners["PartyWindow"] = PartyWindow.ApplyTheme
	end
	PartyWindow.ApplyTheme()

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("PartyWindowFastTick", "fast", PartyWindow.OnFastTick)
		Artemis.Scheduler.Register("PartyWindowSlowTick", "slow", PartyWindow.OnSlowTick)
	end
end

function PartyWindow.ApplyTheme()
	local p = GetPartyThemePalette()
	if DoesWindowNameExist(PartyWindow.DOCK_WIN) then
		PartyWindow.ApplyDockVisualState()
	end
	for i = 1, PartyWindow.MAX_MEMBERS do
		local barWin = PartyWindow.BAR_PREFIX .. tostring(i)
		if DoesWindowNameExist(barWin) then
			ApplySlotStaticTheme(barWin, p)
		end
		local c = PartyWindow.SlotCache[i]
		if c then
			c.nameColorKey = nil
			c.stateStr     = nil
			c.lowerKey     = nil
			c.bdrKey       = nil
		end
		if (PartyWindow.SlotMobileId[i] or 0) > 0 then
			PartyHealthBar.RefreshSlot(i)
		end
	end
	if TacticalFocusHUD and TacticalFocusHUD.ApplyTheme then
		TacticalFocusHUD.ApplyTheme()
	end
	if TacticalFocusHUD and TacticalFocusHUD.Refresh then
		TacticalFocusHUD.Refresh()
	end
end

function PartyWindow.Shutdown()
	PartyWindow._HoverMobileId = 0
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
		Artemis.MobileArrow.Hide(nil, "party")
	end
	PartyWindow.SaveAllPositionsIfVisible()
	PartyWindow.SaveSettings()
	DetachOverheadSlot(1)
	DetachOverheadSlot(2)
	if Artemis.Theme and Artemis.Theme.Listeners then
		Artemis.Theme.Listeners["PartyWindow"] = nil
	end
	if Artemis.Scheduler and Artemis.Scheduler.Unregister then
		pcall(Artemis.Scheduler.Unregister, "PartyWindowFastTick")
		pcall(Artemis.Scheduler.Unregister, "PartyWindowSlowTick")
	end
	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[PartyWindow.DOCK_WIN]     = nil
		SnapUtils.SnappableWindows[TacticalFocusHUD.WIN_NAME] = nil
	end
end

function PartyWindow.RefreshLanguageUI()
	for i = 1, PartyWindow.MAX_MEMBERS do
		local c = PartyWindow.SlotCache[i]
		if c then
			c.stateStr = nil
			c.lowerKey = nil
			c.nameStr  = nil
		end
	end
	if DoesWindowNameExist(PartyWindow.DOCK_WIN) then
		PartyWindow.ApplyDockVisualState()
		for i = 1, PartyWindow.MAX_MEMBERS do
			local mid = PartyWindow.SlotMobileId[i] or 0
			if mid > 0 then
				PartyHealthBar.RefreshSlot(i)
			end
		end
	end
	if TacticalFocusHUD and TacticalFocusHUD.Refresh then
		TacticalFocusHUD.Refresh()
	end
end

----------------------------------------------------------------
-- 18. Automated In-Engine Self-Test Suite (Callable from E2E / TestStudio)
----------------------------------------------------------------
function PartyWindow.RunSelfTestSuite()
	local res = {
		passed        = true,
		checks        = 0,
		overflowCount = 0,
		failures      = {},
	}

	local function Check(cond, label)
		res.checks = res.checks + 1
		if not cond then
			res.passed = false
			res.failures[#res.failures + 1] = tostring(label)
		end
	end

	WindowData = WindowData or {}
	WindowData.PlayerStatus = WindowData.PlayerStatus or {
		PlayerId = 1001, CurrentHealth = 120, MaxHealth = 120,
		CurrentMana = 100, MaxMana = 100, CurrentStamina = 100, MaxStamina = 100,
	}
	WindowData.PartyMember    = WindowData.PartyMember or { NUM_PARTY_MEMBERS = 0, partyLeaderId = 0 }
	WindowData.MobileName     = WindowData.MobileName or {}
	WindowData.MobileStatus   = WindowData.MobileStatus or {}
	WindowData.HealthBarColor = WindowData.HealthBarColor or {}
	WindowData.Cursor         = WindowData.Cursor or { target = false, lastTarget = 0 }

	PartyWindow.Initialize()

	local dockWin = PartyWindow.DOCK_WIN
	local fhudWin = TacticalFocusHUD.WIN_NAME

	-- 1. Solo Auto-Hide & Temporary [PT] Toggle Verification
	PartySync.Config.DockVisible       = true
	PartySync.Config.ShowSoloDock      = false
	PartySync.Config.ShowFocusHUD      = true
	PartySync.Config.FocusHUDPartyOnly = true
	PartyWindow.SoloTempOpen           = false
	TacticalFocusHUD.SoloTempOpen      = false
	WindowData.PartyMember.NUM_PARTY_MEMBERS = 0
	PartyWindow.SyncRosterAndLayout()

	Check(DoesWindowNameExist(dockWin) == true, "DOCK_EXISTS")
	Check(DoesWindowNameExist(fhudWin) == true, "FHUD_EXISTS")
	Check(DoesWindowNameExist("PartyHealthBar_1") == true, "BAR1_EXISTS")
	Check(DoesWindowNameExist("PartyHealthBar_10") == true, "BAR10_EXISTS")
	Check(WindowGetShowing(dockWin) == false, "SOLO_DOCK_HIDDEN")
	Check(WindowGetShowing(fhudWin) == false, "SOLO_FHUD_HIDDEN")

	Actions.TogglePartyWindow()
	Check(WindowGetShowing(dockWin) == true, "SOLO_TEMP_OPEN_DOCK")
	Actions.TogglePartyWindow()
	Check(WindowGetShowing(dockWin) == false, "SOLO_TEMP_CLOSE_DOCK")

	-- 2. 2-Member Party Formation, Z-Order Layer Proof & Lower Hit Strip Input Proof
	if TestStudio and TestStudio.StartPartyMock then
		TestStudio.StartPartyMock(2)
	end
	Check(WindowGetShowing(dockWin) == true, "PT2_DOCK_SHOWN")
	Check(WindowGetShowing(fhudWin) == true, "PT2_FHUD_SHOWN")
	Check(WindowGetShowing("PartyHealthBar_1") == true, "PT2_BAR1_SHOWN")
	Check(WindowGetShowing("PartyHealthBar_2") == true, "PT2_BAR2_SHOWN")
	Check(WindowGetShowing("PartyHealthBar_3") == false, "PT2_BAR3_HIDDEN")

	if WindowGetLayer and Window and Window.Layers then
		local dockLayer = WindowGetLayer(dockWin)
		local bar1Layer = WindowGetLayer("PartyHealthBar_1")
		Check(dockLayer == Window.Layers.BACKGROUND, "DOCK_LAYER_BACKGROUND")
		Check(bar1Layer == Window.Layers.DEFAULT and bar1Layer > dockLayer, "BAR_LAYER_ABOVE_DOCK")
	end
	if WindowGetHandleInput and DoesWindowNameExist("PartyHealthBar_1Lower") then
		Check(WindowGetHandleInput("PartyHealthBar_1Lower") == true, "LOWER_STRIP_HANDLES_INPUT")
	end

	local dx, dy = WindowGetScreenPosition(dockWin)
	local dw, dh = WindowGetDimensions(dockWin)
	local fhw, fhh = WindowGetDimensions(fhudWin)
	local b1x, b1y = WindowGetScreenPosition("PartyHealthBar_1")
	local b2x, b2y = WindowGetScreenPosition("PartyHealthBar_2")
	local barW = PartyWindow.BASE_BAR_W
	local barH = PartyWindow.BASE_BAR_H_FULL
	Check(dw == PartyWindow.DOCK_MIN_W and fhw == 258 and fhh == 94, "BUG148_DOCK_AND_FHUD_WIDTH")
	Check(b1x >= dx and (b1x + barW) <= (dx + dw + 1), "PT2_BAR1_INSIDE_DOCK_X")
	Check(b2y >= (b1y + barH), "PT2_BAR2_BELOW_BAR1")
	Check((dy + dh) >= (b2y + barH), "PT2_DOCK_COVERS_HEIGHT")

	-- BUG-142: Live 2-style switch verification (Standard 246x56 <-> Compact 238x48, no /reloadui)
	local origStyle = PartyWindow.GetBarStyle()
	PartyWindow.SetBarStyle(PartyWindow.BAR_STYLES.STANDARD)
	Check(PartyWindow.BASE_BAR_W == 246 and PartyWindow.BASE_BAR_H_FULL == 56 and PartyWindow.DOCK_MIN_W == 258, "BUG142_STANDARD_STYLE_DIMS")
	PartyWindow.SetBarStyle(PartyWindow.BAR_STYLES.COMPACT)
	Check(PartyWindow.BASE_BAR_W == 238 and PartyWindow.BASE_BAR_H_FULL == 48 and PartyWindow.DOCK_MIN_W == 250, "BUG142_COMPACT_STYLE_DIMS")
	PartyWindow.SetBarStyle(origStyle)

	-- BUG-084: Verify Name vs StateTag horizontal non-overlap (0px collision)
	if DoesWindowNameExist("PartyHealthBar_1Name") and DoesWindowNameExist("PartyHealthBar_1StateTag") then
		local nx = select(1, WindowGetScreenPosition("PartyHealthBar_1Name")) or 0
		local stx = select(1, WindowGetScreenPosition("PartyHealthBar_1StateTag")) or 0
		local nScale = (WindowGetScale and WindowGetScale("PartyHealthBar_1Name")) or 1.0
		local nw = (select(1, WindowGetDimensions("PartyHealthBar_1Name")) or 0) * nScale
		Check((nx + nw) <= (stx + 2), "BUG084_NAME_STATETAG_ZERO_OVERLAP")
	end

	-- 3. 6-Member 2-Column (5x2) Grid & Pull-out / Re-dock Verification
	PartySync.Config.DockColumns = 2
	if TestStudio and TestStudio.StartPartyMock then
		TestStudio.StartPartyMock(6)
	end
	PartyWindow.ReflowDock()
	Check(WindowGetShowing("PartyHealthBar_6") == true, "PT6_BAR6_SHOWN")
	local c1x = select(1, WindowGetScreenPosition("PartyHealthBar_1")) or 0
	local c2x = select(1, WindowGetScreenPosition("PartyHealthBar_4")) or 0
	Check(c2x >= (c1x + barW), "PT6_2COL_NON_OVERLAP")

	local m2 = PartyWindow.SlotMobileId[2] or 0
	PartyWindow.DetachMemberBar(m2, false)
	Check(PartyWindow.IsMemberDetached(m2) == true, "MEMBER_DETACHED")
	PartyWindow.RedockMemberBar(m2)
	Check(PartyWindow.IsMemberDetached(m2) == false, "MEMBER_REDOCKED")
	PartySync.Config.DockColumns = 1
	PartyWindow.ReflowDock()

	-- 4. Silent @ART:CALL Sync, SharedFocus & Anti-Misfire Cursor Guard
	PartySync.Config.AutoAssistMode = 3
	WindowData.Cursor.target = true
	local handled = PartySync.HandleIncomingArtLine("[Sir Roland [Leader]]: @ART:CALL:990201:42:1460:1630:Honor:Ancient Wyrm")
	Check(handled == true, "ART_CALL_PARSED")
	Check(PartySync.SharedFocus ~= nil and PartySync.SharedFocus.enemyId == 990201, "SHARED_FOCUS_SET")
	Check(PartySync.PendingAssistId == 990201, "CURSOR_MISFIRE_GUARD_QUEUED")
	WindowData.Cursor.target = false
	PartySync.Config.AutoAssistMode = 0

	-- 5. PartyInviteToast & Mode 3 0ms Harassment Blocker
	WindowData.PartyInviteName = W("TestInviter")
	PartySync.Config.InviteMode = 1
	PartyInviteToast.OnShowPartyInvite()
	Check(DoesWindowNameExist(PartyInviteToast.WIN_NAME) and WindowGetShowing(PartyInviteToast.WIN_NAME) == true, "INVITE_TOAST_MODE1_SHOWN")
	PartyInviteToast.OnClosePartyInvite()
	Check(WindowGetShowing(PartyInviteToast.WIN_NAME) == false, "INVITE_TOAST_CLOSED")

	PartySync.Config.InviteMode = 3
	PartyInviteToast.OnShowPartyInvite()
	Check(WindowGetShowing(PartyInviteToast.WIN_NAME) == false, "INVITE_MODE3_SILENT_BLOCK")
	PartySync.Config.InviteMode = 1

	-- 6. C++ Font Width Audit across Dock & FocusHUD Buttons in both JA and EN modes (Zero Overflow)
	local AUI = Artemis.UI
	local function AuditPartyBtns(langTag)
		if AUI and AUI.Buttons and LabelGetTextDimensions then
			for btnName, meta in pairs(AUI.Buttons) do
				if (string.find(btnName, dockWin, 1, true) == 1 or string.find(btnName, fhudWin, 1, true) == 1)
					and not meta.isIconButton
					and DoesWindowNameExist(btnName .. "Label")
				then
					local tw = tonumber((LabelGetTextDimensions(btnName .. "Label"))) or 0
					local sc = tonumber(meta.fontScale) or AUI.DEFAULT_BUTTON_SCALE or 0.85
					local bw = tonumber(meta.width) or 40
					if (tw * sc) > (bw + 2) then
						res.overflowCount = res.overflowCount + 1
						res.failures[#res.failures + 1] = "BTN_OVERFLOW_" .. langTag .. ":" .. tostring(btnName)
					end
				end
			end
		end
	end
	AuditPartyBtns("JA")
	if Artemis and Artemis.Locale and Artemis.Locale.SetLang then
		Artemis.Locale.SetLang("en")
		PartyWindow.RefreshLanguageUI()
		AuditPartyBtns("EN")
		Artemis.Locale.SetLang("ja")
		PartyWindow.RefreshLanguageUI()
	end
	Check(res.overflowCount == 0, "ZERO_BUTTON_TEXT_OVERFLOW_JA_AND_EN")

	-- 7. Disband Party -> Verify Automatic Clean Solo Hide
	if TestStudio and TestStudio.StopPartyMock then
		TestStudio.StopPartyMock()
	end
	Check(WindowGetShowing(dockWin) == false, "DISBAND_DOCK_AUTO_HIDDEN")
	Check(WindowGetShowing(fhudWin) == false, "DISBAND_FHUD_AUTO_HIDDEN")
	Check(WindowGetShowing("PartyHealthBar_1") == false, "DISBAND_BAR1_HIDDEN")

	-- 8. BUG-083: First-Time Centered Side-by-Side Layout, Drag Persistence, Disband->Re-Form Restore, Hidden Shutdown & Non-Pollution
	local prevDockSaved  = PartySync.Config.DockPosSaved
	local prevFocusSaved = PartySync.Config.FocusHUDPosSaved
	local prevDockX      = PartySync.Config.DockX
	local prevDockY      = PartySync.Config.DockY
	local prevFocusX     = PartySync.Config.FocusHUDX
	local prevFocusY     = PartySync.Config.FocusHUDY

	-- 8a. First-time (unsaved) party formation -> centered side-by-side non-overlapping placement
	PartySync.Config.DockPosSaved     = false
	PartySync.Config.FocusHUDPosSaved = false
	if TestStudio and TestStudio.StartPartyMock then
		TestStudio.StartPartyMock(2)
	end
	local bsTest = GetBaseScale()
	local cdx, cdy = WindowGetScreenPosition(dockWin)
	local cdw = select(1, WindowGetDimensions(dockWin)) or 276
	local cfx, cfy = WindowGetScreenPosition(fhudWin)
	local cdxUi = math.floor(((cdx or 0) / bsTest) + 0.5)
	local cdyUi = math.floor(((cdy or 0) / bsTest) + 0.5)
	local cfxUi = math.floor(((cfx or 0) / bsTest) + 0.5)
	local cfyUi = math.floor(((cfy or 0) / bsTest) + 0.5)
	local dockVisW = cdw * (PartySync.Config.DockScale or 1.0)
	Check(cfxUi >= math.floor(cdxUi + dockVisW + 10), "FIRST_SHOW_CENTERED_SIDE_BY_SIDE_NO_OVERLAP")
	Check(math.abs(cfyUi - cdyUi) <= 2, "FIRST_SHOW_CENTERED_TOP_ALIGNED")
	Check(PartySync.Config.DockPosSaved == false and PartySync.Config.FocusHUDPosSaved == false, "UNMOVED_REMAINS_UNSAVED")

	-- BUG-084: Verify unified RED enemy HP color constant
	local er = PartyWindow.ENEMY_HP_COLOR
	Check(er and er.r == 232 and er.g == 64 and er.b == 64, "BUG084_UNIFIED_RED_ENEMY_HP_COLOR")

	-- 8b. Simulate user drag move + save + SnapUtils.EndWindowSnap non-pollution
	WindowClearAnchors(dockWin)
	WindowAddAnchor(dockWin, "topleft", "Root", "topleft", 310, 240)
	PartyWindow.SaveDockPosition(true)
	WindowClearAnchors(fhudWin)
	WindowAddAnchor(fhudWin, "topleft", "Root", "topleft", 640, 290)
	TacticalFocusHUD.SavePosition(true)
	Check(PartySync.Config.DockPosSaved == true and PartySync.Config.FocusHUDPosSaved == true, "USER_DRAG_SETS_POS_SAVED")
	if SnapUtils and SnapUtils.EndWindowSnap then
		pcall(SnapUtils.EndWindowSnap, dockWin)
		pcall(SnapUtils.EndWindowSnap, fhudWin)
	end
	if WindowUtils and WindowUtils.openWindows then
		Check(WindowUtils.openWindows[dockWin] == nil, "DOCK_NOT_IN_OPEN_WINDOWS")
		Check(WindowUtils.openWindows[fhudWin] == nil, "FHUD_NOT_IN_OPEN_WINDOWS")
	end

	-- 8c. Disband -> hidden Shutdown safety -> re-form party restores moved positions
	if TestStudio and TestStudio.StopPartyMock then
		TestStudio.StopPartyMock()
	end
	local savedDockXBeforeHide  = PartySync.Config.DockX
	local savedDockYBeforeHide  = PartySync.Config.DockY
	local savedFocusXBeforeHide = PartySync.Config.FocusHUDX
	local savedFocusYBeforeHide = PartySync.Config.FocusHUDY
	PartyWindow.SaveAllPositionsIfVisible()
	Check(PartySync.Config.DockX == savedDockXBeforeHide and PartySync.Config.DockY == savedDockYBeforeHide, "HIDDEN_SHUTDOWN_PRESERVES_DOCK_POS")
	Check(PartySync.Config.FocusHUDX == savedFocusXBeforeHide and PartySync.Config.FocusHUDY == savedFocusYBeforeHide, "HIDDEN_SHUTDOWN_PRESERVES_FHUD_POS")

	if TestStudio and TestStudio.StartPartyMock then
		TestStudio.StartPartyMock(2)
	end
	local rdx, rdy = WindowGetScreenPosition(dockWin)
	local rfx, rfy = WindowGetScreenPosition(fhudWin)
	Check(math.abs(math.floor(((rdx or 0) / bsTest) + 0.5) - savedDockXBeforeHide) <= 2, "REFORM_RESTORES_DOCK_X")
	Check(math.abs(math.floor(((rdy or 0) / bsTest) + 0.5) - savedDockYBeforeHide) <= 2, "REFORM_RESTORES_DOCK_Y")
	Check(math.abs(math.floor(((rfx or 0) / bsTest) + 0.5) - savedFocusXBeforeHide) <= 2, "REFORM_RESTORES_FHUD_X")
	Check(math.abs(math.floor(((rfy or 0) / bsTest) + 0.5) - savedFocusYBeforeHide) <= 2, "REFORM_RESTORES_FHUD_Y")

	-- 8d. ResetPositionsToCenter clears PosSaved and restores clean test state
	PartyWindow.ResetPositionsToCenter()
	Check(PartySync.Config.DockPosSaved == false and PartySync.Config.FocusHUDPosSaved == false, "RESET_CENTER_CLEARS_POS_SAVED")
	if TestStudio and TestStudio.StopPartyMock then
		TestStudio.StopPartyMock()
	end

	-- Restore caller's prior position config
	PartySync.Config.DockPosSaved     = prevDockSaved
	PartySync.Config.FocusHUDPosSaved = prevFocusSaved
	PartySync.Config.DockX            = prevDockX
	PartySync.Config.DockY            = prevDockY
	PartySync.Config.FocusHUDX        = prevFocusX
	PartySync.Config.FocusHUDY        = prevFocusY
	-- 9. BUG-565: Default-OFF / Zero-Send / Self-Echo / One-Time Migration Regression Self-Test
	if PartySync.RunBug565SelfTest then
		local b565 = PartySync.RunBug565SelfTest()
		Check(b565 and b565.failed == 0 and (b565.passed or 0) >= 5, "BUG565_REGRESSION_SELF_TEST")
		if b565 and b565.checks then
			for _, ck in ipairs(b565.checks) do
				if not ck.ok then
					res.failures[#res.failures + 1] = "BUG565:" .. tostring(ck.name)
				end
			end
		end
	end

	-- 10. BUG-591: Unreceived 0xA2/0xA3 Mana/Stamina 100% Fallback & Live/Dead Regression Self-Test
	if PartyWindow.RunBug591SelfTest then
		local b591 = PartyWindow.RunBug591SelfTest()
		Check(b591 and b591.failed == 0 and (b591.passed or 0) >= 6, "BUG591_REGRESSION_SELF_TEST")
		if b591 and b591.checks then
			for _, ck in ipairs(b591.checks) do
				if not ck.ok then
					res.failures[#res.failures + 1] = "BUG591:" .. tostring(ck.name)
				end
			end
		end
	end

	PartyWindow.SaveSettings()
	PartyWindow.RestoreSavedPositions()

	return res
end

----------------------------------------------------------------
-- BUG-565: Regression Self-Test (Default OFF / Zero-Send / Self-Echo / Migration)
----------------------------------------------------------------
function PartySync.RunBug565SelfTest()
	local results = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			results.passed = results.passed + 1
			table.insert(results.checks, { name = name, ok = true })
		else
			results.failed = results.failed + 1
			table.insert(results.checks, { name = name, ok = false })
		end
	end

	-- Save live environment (deep-copy Config keys so Case 4 LoadSettings has zero side effects)
	local origSendChat        = SendChat
	local origConfigBackup    = {}
	for k, v in pairs(PartySync.Config) do
		origConfigBackup[k] = v
	end
	local origSyncPeerMode    = PartySync.Config.SyncPeerMode
	local origVerified        = PartySync.VerifiedPeers
	local origPinged          = PartySync.PingedPeers
	local origPendingAt       = PartySync.PendingHandshakeAt
	local origSlotMobileId    = PartyWindow.SlotMobileId
	local origMobileSlotIdx   = PartyWindow.MobileSlotIdx
	local origSelfEnemyId     = PartySync.SelfEnemyId
	local origSelfPinnedId    = PartySync.SelfPinnedId
	local origWindowData      = WindowData
	local origDS              = Artemis and Artemis.DataStore

	local okRun, runErr = pcall(function()
		local sentLog = {}
		SendChat = function(ch, msg)
			table.insert(sentLog, { ch = ch, msg = msg })
		end

		local MY_ID    = 1586626
		local OTHER_ID = 999001

		WindowData = {
			PlayerStatus = {
				PlayerId       = MY_ID,
				CurrentHealth  = 120, MaxHealth  = 130,
				CurrentMana    = 100, MaxMana    = 100,
				CurrentStamina = 50,  MaxStamina = 50,
			},
			PartyMember = {
				NUM_PARTY_MEMBERS = 2,
				partyLeaderId     = MY_ID,
				[1] = { memberId = MY_ID,    name = W("Lieselotte") },
				[2] = { memberId = OTHER_ID, name = W("Alice") },
			},
			MobileName = {
				[MY_ID]    = { MobName = W("Lieselotte") },
				[OTHER_ID] = { MobName = W("Alice") },
			},
		}
		PartyWindow.SlotMobileId  = { [1] = MY_ID, [2] = OTHER_ID }
		PartyWindow.MobileSlotIdx = { [MY_ID] = 1, [OTHER_ID] = 2 }
		PartySync.SelfEnemyId     = 0
		PartySync.SelfPinnedId    = 0

		-- Case 1: Default SyncPeerMode is 0 (OFF) on clean install / default table
		local emptyStore = {}
		Artemis.DataStore = {
			LoadBoolean = function(k, def) if emptyStore[k] == nil then return def end return emptyStore[k] == true end,
			LoadNumber  = function(k, def) if emptyStore[k] == nil then return def end return tonumber(emptyStore[k]) end,
			LoadString  = function(k, def) if emptyStore[k] == nil then return def end return tostring(emptyStore[k]) end,
			SaveBoolean = function(k, v) emptyStore[k] = (v == true) end,
			SaveNumber  = function(k, v) emptyStore[k] = tonumber(v) or 0 end,
			SaveString  = function(k, v) emptyStore[k] = tostring(v or "") end,
		}
		PartySync.Config.SyncPeerMode = PartySync.DEFAULT_SYNC_PEER_MODE
		PartyWindow.LoadSettings()
		assertCheck(PartySync.DEFAULT_SYNC_PEER_MODE == 0 and PartySync.Config.SyncPeerMode == 0, "CASE1_DEFAULT_SYNC_PEER_MODE_OFF")

		-- Case 2: SyncPeerMode == 0 produces 0 SendChat calls on all send/reply paths
		PartySync.Config.SyncPeerMode = 0
		PartySync.VerifiedPeers       = { [OTHER_ID] = true }
		PartySync.PingedPeers         = {}
		PartySync.PendingHandshakeAt  = 0
		sentLog = {}
		local bSent = PartySync.BroadcastArtPacket("@ART:PING:" .. tostring(MY_ID), true)
		SendTargetedTellToSlot(2, "@ART:PONG:" .. tostring(MY_ID))
		PartySync.SchedulePeerHandshake(true)
		PartySync.HandleIncomingArtLine("[Alice]: @ART:PING:" .. tostring(OTHER_ID))
		PartySync.HandleIncomingArtLine("[Alice]: @ART:VREQ:" .. tostring(OTHER_ID))
		assertCheck(bSent == 0 and #sentLog == 0 and PartySync.PendingHandshakeAt == 0 and CanSendPartyTelemetry() == false, "CASE2_MODE0_ZERO_SENDCHAT")

		-- Case 3: SyncPeerMode == 1 (ON) in 2-member PT rejects self-echo and replies to valid peer PING
		PartySync.Config.SyncPeerMode = 1
		PartySync.VerifiedPeers       = {}
		PartySync.PingedPeers         = {}
		sentLog = {}
		PartySync.HandleIncomingArtLine("[Lieselotte]: @ART:PING:" .. tostring(MY_ID))
		PartySync.HandleIncomingArtLine("[Lieselotte]: @ART:PING:0")
		assertCheck(#sentLog == 0 and PartySync.VerifiedPeers[OTHER_ID] == nil and PartySync.VerifiedPeers[MY_ID] == nil, "CASE3A_SELF_ECHO_ZERO_SEND_AND_NO_MISVERIFY")

		sentLog = {}
		PartySync.HandleIncomingArtLine("[Alice]: @ART:PING:" .. tostring(OTHER_ID))
		assertCheck(PartySync.VerifiedPeers[OTHER_ID] == true and #sentLog >= 1, "CASE3B_REAL_PEER_PING_VERIFIES_AND_REPLIES")

		-- Case 4: One-time migration resets legacy 1 -> 0 once, then preserves user-chosen 1
		local memStore = {
			[SAVE_PREFIX .. "SyncPeerMode"] = 1,
		}
		Artemis.DataStore = {
			LoadBoolean = function(k, def)
				if memStore[k] == nil then return def end
				return memStore[k] == true
			end,
			LoadNumber = function(k, def)
				if memStore[k] == nil then return def end
				return tonumber(memStore[k])
			end,
			LoadString = function(k, def)
				if memStore[k] == nil then return def end
				return tostring(memStore[k])
			end,
			SaveBoolean = function(k, v) memStore[k] = (v == true) end,
			SaveNumber  = function(k, v) memStore[k] = tonumber(v) or 0 end,
			SaveString  = function(k, v) memStore[k] = tostring(v or "") end,
		}
		PartySync.Config.SyncPeerMode = 1
		PartyWindow.LoadSettings()
		local afterFirstLoad = PartySync.Config.SyncPeerMode
		local migFlag = memStore[SAVE_PREFIX .. "SyncPeerDefaultOffMigratedV1"]
		-- User explicitly turns SyncPeerMode ON (1) after migration
		memStore[SAVE_PREFIX .. "SyncPeerMode"] = 1
		PartySync.Config.SyncPeerMode = 0
		PartyWindow.LoadSettings()
		local afterUserOnLoad = PartySync.Config.SyncPeerMode
		assertCheck(afterFirstLoad == 0 and migFlag == true and afterUserOnLoad == 1, "CASE4_ONE_TIME_MIGRATION_AND_PRESERVE_USER_ON")
	end)

	-- Restore live environment unconditionally
	SendChat = origSendChat
	for k, v in pairs(origConfigBackup) do
		PartySync.Config[k] = v
	end
	if PartyWindow.ApplyStyleConstants then
		PartyWindow.ApplyStyleConstants(PartySync.Config.BarStyle)
	end
	PartySync.VerifiedPeers       = origVerified
	PartySync.PingedPeers         = origPinged
	PartySync.PendingHandshakeAt  = origPendingAt
	PartyWindow.SlotMobileId      = origSlotMobileId
	PartyWindow.MobileSlotIdx     = origMobileSlotIdx
	PartySync.SelfEnemyId         = origSelfEnemyId
	PartySync.SelfPinnedId        = origSelfPinnedId
	WindowData                    = origWindowData
	if Artemis then Artemis.DataStore = origDS end

	if not okRun then
		results.failed = results.failed + 1
		table.insert(results.checks, { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false })
	end
	return results
end

----------------------------------------------------------------
-- BUG-591: Regression Self-Test (Unreceived 0xA2/0xA3 100% Fallback / Live 0% & 50% / Dead 0px / PeerVitals)
----------------------------------------------------------------
function PartyWindow.RunBug591SelfTest()
	local results = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			results.passed = results.passed + 1
			table.insert(results.checks, { name = name, ok = true })
		else
			results.failed = results.failed + 1
			table.insert(results.checks, { name = name, ok = false })
		end
	end

	local origWindowData = WindowData
	local origPeerVitals = PartySync.PeerVitals
	local origLiveHpAt   = PartyWindow.LiveHpAt
	local origLiveMpAt   = PartyWindow.LiveMpAt
	local origLiveSpAt   = PartyWindow.LiveSpAt

	local okRun, runErr = pcall(function()
		local OTHER_ID = 999591
		WindowData = {
			MobileStatus = {},
		}
		PartySync.PeerVitals = {}
		PartyWindow.LiveHpAt = {}
		PartyWindow.LiveMpAt = {}
		PartyWindow.LiveSpAt = {}

		-- Case A: Unreceived 0xA2/0xA3 (MaxMana=0, MaxStamina=0, alive, no PeerVitals) -> 100% (1/1)
		WindowData.MobileStatus[OTHER_ID] = {
			CurrentHealth = 100, MaxHealth = 100,
			CurrentMana = 0, MaxMana = 0,
			CurrentStamina = 0, MaxStamina = 0,
			IsDead = false,
		}
		local cHp, mHp, cMp, mMp, cSp, mSp, dead = PartyHealthBar.ResolveMemberVitals(OTHER_ID, false)
		assertCheck(cHp == 100 and mHp == 100 and cMp == 1 and mMp == 1 and cSp == 1 and mSp == 1 and dead == false, "CASE_A_UNRECEIVED_ALIVE_100_PCT")

		-- Case B1: Received 0xA2/0xA3 with real 0% (OOM / out of stamina) -> exact 0/120 & 0/150
		WindowData.MobileStatus[OTHER_ID] = {
			CurrentHealth = 80, MaxHealth = 100,
			CurrentMana = 0, MaxMana = 120,
			CurrentStamina = 0, MaxStamina = 150,
			IsDead = false,
		}
		cHp, mHp, cMp, mMp, cSp, mSp, dead = PartyHealthBar.ResolveMemberVitals(OTHER_ID, false)
		assertCheck(cMp == 0 and mMp == 120 and cSp == 0 and mSp == 150 and dead == false, "CASE_B1_RECEIVED_REAL_ZERO")

		-- Case B2: Received 0xA2/0xA3 with partial values (50%) -> exact 60/120 & 75/150
		WindowData.MobileStatus[OTHER_ID] = {
			CurrentHealth = 95, MaxHealth = 100,
			CurrentMana = 60, MaxMana = 120,
			CurrentStamina = 75, MaxStamina = 150,
			IsDead = false,
		}
		cHp, mHp, cMp, mMp, cSp, mSp, dead = PartyHealthBar.ResolveMemberVitals(OTHER_ID, false)
		assertCheck(cMp == 60 and mMp == 120 and cSp == 75 and mSp == 150 and dead == false, "CASE_B2_RECEIVED_PARTIAL_50_PCT")

		-- Case C: Dead member (IsDead=true, 0/0 MP/SP) -> no 100% fallback, stays empty (0/0, isDead=true)
		WindowData.MobileStatus[OTHER_ID] = {
			CurrentHealth = 0, MaxHealth = 100,
			CurrentMana = 0, MaxMana = 0,
			CurrentStamina = 0, MaxStamina = 0,
			IsDead = true,
		}
		cHp, mHp, cMp, mMp, cSp, mSp, dead = PartyHealthBar.ResolveMemberVitals(OTHER_ID, false)
		assertCheck(dead == true and cMp == 0 and mMp == 0 and cSp == 0 and mSp == 0, "CASE_C_DEAD_EMPTY_NO_FALLBACK")

		-- Case D: PeerVitals present while MobileStatus MaxMana/MaxStamina=0 -> uses PeerVitals, not 1/1
		WindowData.MobileStatus[OTHER_ID] = {
			CurrentHealth = 90, MaxHealth = 100,
			CurrentMana = 0, MaxMana = 0,
			CurrentStamina = 0, MaxStamina = 0,
			IsDead = false,
		}
		PartySync.PeerVitals[OTHER_ID] = {
			curHp = 90, maxHp = 100,
			curMp = 40, maxMp = 100,
			curSp = 30, maxSp = 100,
			updatedAt = 10,
		}
		cHp, mHp, cMp, mMp, cSp, mSp, dead = PartyHealthBar.ResolveMemberVitals(OTHER_ID, false)
		assertCheck(cMp == 40 and mMp == 100 and cSp == 30 and mSp == 100 and dead == false, "CASE_D_PEER_VITALS_TAKES_PRIORITY")

		-- Case E: Out-of-sight member with no MobileStatus and no PeerVitals -> not falsely marked dead
		WindowData.MobileStatus[OTHER_ID] = nil
		PartySync.PeerVitals[OTHER_ID] = nil
		cHp, mHp, cMp, mMp, cSp, mSp, dead = PartyHealthBar.ResolveMemberVitals(OTHER_ID, false)
		assertCheck(dead == false and mHp == 0, "CASE_E_OOS_NIL_MS_NOT_FALSE_DEAD")
	end)

	WindowData           = origWindowData
	PartySync.PeerVitals = origPeerVitals
	PartyWindow.LiveHpAt = origLiveHpAt
	PartyWindow.LiveMpAt = origLiveMpAt
	PartyWindow.LiveSpAt = origLiveSpAt

	if not okRun then
		results.failed = results.failed + 1
		table.insert(results.checks, { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false })
	end
	return results
end
