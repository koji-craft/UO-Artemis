----------------------------------------------------------------
-- Artemis Clean Overhead Text, Status Micro-Bars & Cast Gauges
-- File: Modules/OverheadText.lua
--
-- Overrides Source/OverheadText.lua (preserved untouched as Default UI baseline).
-- Features:
--   1. 3-Target Separated Overhead Controls ("self" / "player" / "npc"):
--      - Overhead Chat ON/OFF per target group
--      - Overhead Spell Chant Mode (Hidden / Powerword Only / +[SpellName]) per group
--      - Overhead Name Display Mode (Hidden / Approaching / Always) per group
--      - Overhead Status Micro-Bars: Self (OFF / HP / HP+Mana+Stam), Others (HP ON/OFF)
--      - Overhead Cast Progress Bar ("詠唱中ゲージ") for Self & Other Players
--   2. Active-Set O(active) chat, fade & cast-bar timers (0.00ms/frame when idle)
--   3. Frame-rate independent delta-time (dt) name fade, chat lifetime & cast gauge
--   4. Pull-out MobileHealthBar drag, click-target, context menu & Changeling ID
--   5. One-shot cached QuestMarker & Mobile Group classification with clean GC
----------------------------------------------------------------

OverheadText = {}

OverheadText.LISTENER_WIN      = "OverheadTextEventListener"
OverheadText.HOST_WIN_W        = 90
OverheadText.HOST_WIN_H        = 30
OverheadText.BAR_OUTER_W       = 86
OverheadText.BAR_INNER_W       = 84
OverheadText.BAR_ROW_H         = 5
OverheadText.BAR_POOL_MAX       = 64
OverheadText.BASE_SCREEN_Y       = 44   -- SelfHeadTracker Root-mode baseline (paired with AnchorSelfHostToRoot; do NOT change)
OverheadText.OTHER_BASE_SCREEN_Y = 0    -- BUG-256: Standard world-attached baseline for NPCs / Other PCs / non-Root fallback (matches Default UI y=0)
OverheadText.BASE_OFFSET_MIN    = -80  -- Down toward torso/feet (+124px)
OverheadText.BASE_OFFSET_MAX    = 40   -- Above head (+4px)
OverheadText.BaseOffsetY        = 0    -- Unified offset shared across Self / Other Players / Monsters & NPCs
OverheadText.BAR_BASE_SCREEN_Y  = 44   -- Legacy alias kept in sync with BASE_SCREEN_Y
OverheadText.BAR_OFFSET_MIN     = -80
OverheadText.BAR_OFFSET_MAX     = 40
OverheadText.NAME_POOL_MAX      = 80
OverheadText.NAME_BASE_SCREEN_Y = 44   -- Legacy alias kept in sync with BASE_SCREEN_Y
OverheadText.NAME_OFFSET_MIN    = -80
OverheadText.NAME_OFFSET_MAX    = 40
OverheadText.NameOffsetY        = 0    -- Legacy mirror of BaseOffsetY
OverheadText.NameScalePct       = 100  -- Shared Name Font Scale % (80..130)
OverheadText.CAST_OUTER_W       = 86   -- BUG-127: Unified slim width matching HP bar (BAR_OUTER_W)
OverheadText.CAST_OUTER_H       = 7    -- BUG-127: Unified slim height matching 1-row HP bar (7px)
OverheadText.CAST_INNER_W       = 84
OverheadText.CAST_INNER_H       = 5

OverheadText.QuestMarkers         = {}
OverheadText.PendingQuestCheckIds = {}
OverheadText.ActiveIdList         = {}
OverheadText.ActiveChatIds        = {}
OverheadText.ActiveFadeIds        = {}
OverheadText.ActiveCasts          = {}
OverheadText.RegisteredStatusIds  = {}
OverheadText.GroupCache           = {}
OverheadText.GroupFinal           = {}
OverheadText.OtherPlayerPets      = {}
OverheadText.PropsChecked         = {}
OverheadText.PendingPropsIds      = {}
OverheadText.OplQueue             = {}   -- [BUG-090] Rate-limited OPL registration queue
OverheadText.OplQueueLookup       = {}
OverheadText.OplQueueHead         = 1
OverheadText.OplQueueTail         = 0
OverheadText.OPL_QUEUE_MAX        = 24
OverheadText.OPL_TICK_BUDGET      = 4
OverheadText.LastTeleportAt       = -999 -- [BUG-090] Timestamp of latest teleport / gate / facet transition
OverheadText.LastSeenNameAt       = {}   -- [BUG-090] [mobileId] = timestamp when approach fade completed
OverheadText.NameRenderCache      = {}   -- [BUG-090] [mobileId] = last rendered name state (dedup 3x rebuild)
OverheadText.TELEPORT_BURST_SEC   = 2.5
OverheadText.CROWD_FADE_CAP       = 12
OverheadText.NAME_RESEEN_CD_SEC   = 20.0
OverheadText.BarCache             = {}
OverheadText.FreeBarSlots         = {}
OverheadText.AllocatedBarCount    = 0
OverheadText.MobileBarSlot        = {}
OverheadText.BarSlotOwner         = {}
OverheadText.StyledBarHolders     = {}
OverheadText.FreeNameSlots        = {}
OverheadText.AllocatedNameCount   = 0
OverheadText.MobileNameSlot       = {}
OverheadText.NameSlotOwner        = {}
OverheadText.NameAnchorCache      = {}
OverheadText.StyledWindows        = {}
OverheadText.FadeTimeId           = {}
OverheadText.TimePassed           = {}
OverheadText.ChatData             = {}
OverheadText.LastSeeName          = {}
OverheadText.NameParsed           = {}
OverheadText.ShapeshifterTag      = {}

OverheadText.AlphaStart         = 1.0
OverheadText.FadeStartTime      = 4.0
OverheadText.FadeSpeedPerSec    = 1.25 -- 0.8s smooth fade regardless of 30..200 FPS
OverheadText.OverheadAlive      = 10.0
OverheadText.SPELL_ALIVE_CASTBAR = 0   -- Sync with Spell Cast Bar / Spell Cast Speed
OverheadText.SPELL_ALIVE_SLIDER  = 1   -- Custom Slider (0.20s .. 4.00s)
OverheadText.SPELL_ALIVE_CHAT    = 2   -- Same as Regular Overhead Chat (OverheadAlive)
OverheadText.SPELL_TIME_MIN      = 0.20
OverheadText.SPELL_TIME_MAX      = 4.00
OverheadText.SpellAliveMode      = 0
OverheadText.SpellAliveSec       = 1.50
OverheadText.MaxOverheadHeight  = 150
OverheadText.QuestMarkerDelta   = 0
OverheadText.PropsCheckDelta    = 0
OverheadText.SelfCheckDelta     = 0
OverheadText.SelfCenterDelta    = 0
OverheadText.SelfReattachDelta  = 99
OverheadText.LastKnownPlayerId  = 0
OverheadText.SelfAutoDx         = 0
OverheadText.SelfAutoDy         = 0
OverheadText.SelfLastWx         = nil
OverheadText.SelfLastWy         = nil
OverheadText.SelfCalibrated     = false
OverheadText.PrevTargetCursor   = false
OverheadText.LastRequestedSpell = { id = 0, time = -999 }

OverheadText.FontIndex       = 1
OverheadText.NameFontIndex   = 1
OverheadText.SpellsFontIndex = 1
OverheadText.DamageFontIndex = 1

OverheadText.OverhedTextSize    = 1.0
OverheadText.clickableNames     = true
OverheadText.ShowSpellName      = true
OverheadText.DisableOtherSpells = false
OverheadText.FilterPoisonSpam   = false
OverheadText.mouseOverId        = 0
OverheadText.EventsInitialized  = false

-- Per-Target Group Configuration (BUG-125):
--   spellMode : 0 = Hidden, 1 = Show Chant, 3 = Show Spell Name (no brackets), 2 = Show Both
--   nameMode  : 0 = Hidden, 1 = Approaching (fade), 2 = Always
--   statusMode: 0 = OFF,    1 = HP Only (7px 1-row; legacy 2 auto-migrates to 1)
--   barOffsetY: Legacy mirror of OverheadText.BaseOffsetY (-80 .. +40)
OverheadText.GroupSettings = {
	self = {
		chat       = true,
		spellMode  = 2,
		nameMode   = 0,
		statusMode = 0,
		barOffsetY = 0,
		castBar    = true,
	},
	player = {
		chat       = true,
		spellMode  = 2,
		nameMode   = 1,
		hpBar      = false,
		barOffsetY = 0,
		castBar    = true,
	},
	npc = {
		chat      = true,
		spellMode = 2,
		nameMode  = 1,
		hpBar     = false,
	},
}

OverheadText.GetsOverhead = {
	[1]  = false, -- System
	[2]  = true,  -- Say
	[3]  = false, -- Private
	[4]  = false, -- Custom
	[5]  = true,  -- Emote
	[6]  = true,  -- Gesture
	[7]  = true,  -- Whisper
	[8]  = true,  -- Yell
	[9]  = false, -- Party
	[10] = false, -- Guild
	[11] = false, -- Alliance
	[12] = false, -- Faction
}

local FIZZLE_TIDS = {
	[502630]  = true, -- More reagents are needed for this spell.
	[502632]  = true, -- The spell fizzles.
	[500641]  = true, -- Your concentration is disturbed, thus ruining thy spell.
	[502625]  = true, -- Insufficient mana for this spell.
	[501078]  = true, -- You must be holding a weapon.
	[1063218] = true, -- You cannot use that ability in this form.
	[500946]  = true, -- You cannot cast this in town!
}

local WORDLESS_CAST_SPELLS = {
	[402] = { name = "Confidence",     color = { r = 95,  g = 240, b = 155 }, notarget = true  },
	[403] = { name = "Evasion",        color = { r = 90,  g = 215, b = 255 }, notarget = true  },
	[404] = { name = "Counter Attack", color = { r = 245, g = 185, b = 55  }, notarget = true  },
	[503] = { name = "Animal Form",    color = { r = 95,  g = 240, b = 155 }, notarget = true  },
	[507] = { name = "Mirror Image",   color = { r = 90,  g = 215, b = 255 }, notarget = true  },
	[508] = { name = "Shadowjump",     color = { r = 192, g = 110, b = 255 }, notarget = false },
}

local SpellByIdCache = nil

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then return Artemis.W(tostring(str or "")) end
	return StringToWString(tostring(str or ""))
end

local function GetPlayerId()
	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId then
		return tonumber(WindowData.PlayerStatus.PlayerId) or 0
	end
	return 0
end

-- BUG-346: Distinguish non-mobile world objects (chests, doors, signs, traps, etc.)
-- from mobiles. In UO, item serials are >= 0x40000000 and IsMobile(id) is always false
-- for them even while directly on screen, whereas off-screen mobiles (< 0x40000000)
-- had isWorldObject == false recorded at creation so they still sweep immediately.
local function IsNonMobileWorldObject(id)
	local numId = tonumber(id) or 0
	if numId <= 0 or numId == GetPlayerId() then
		return false
	end
	if numId >= 0x40000000 then
		return true
	end
	local cData = OverheadText.ChatData and OverheadText.ChatData[numId]
	if cData and cData.isWorldObject ~= nil then
		return cData.isWorldObject == true
	end
	return (IsMobile ~= nil and not IsMobile(numId))
end

local function NowTime()
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

-- Tightly sizes a centered <Label autoresize="false"> and forces UOSA's C++ textRenderer
-- (0x008f5880) to recompute glyph X centering inside the final scaled width (avoids UOSA
-- ProcessAnchors 0x008e9373 double-scaling bug when scale ~= 1.0).
local function FitCenteredLabel(lbl, wText, maxW, minW, minH, padX)
	maxW = maxW or 420
	minW = minW or 24
	minH = minH or 18
	padX = padX or 6
	if not lbl or not DoesWindowNameExist(lbl) then
		return minW, minH
	end
	if not wText or wText == L"" then
		LabelSetText(lbl, L"")
		return minW, minH
	end

	local wasShowing = WindowGetShowing(lbl)
	if not wasShowing then
		WindowSetShowing(lbl, true)
	end

	WindowSetDimensions(lbl, maxW, 180)
	LabelSetText(lbl, wText)
	local x, y = LabelGetTextDimensions(lbl)
	local rawX = tonumber(x) or 0
	local rawY = tonumber(y) or 0
	if rawX <= 2 then
		local charLen = (wstring and wstring.len and wstring.len(wText)) or 8
		rawX = math.min(maxW - padX, math.max(36, charLen * 10))
	end
	if rawY <= 2 then
		rawY = 18
	end

	local finalW = math.min(maxW, math.max(math.ceil(rawX) + padX, minW))
	if (finalW % 2) ~= 0 then
		finalW = finalW + 1
	end
	local finalH = math.max(math.ceil(rawY) + 2, minH)
	WindowSetDimensions(lbl, finalW, finalH)
	LabelSetText(lbl, L"")
	LabelSetText(lbl, wText)

	if not wasShowing then
		WindowSetShowing(lbl, false)
	end
	return finalW, finalH
end

local function ApplyLabelColorGuaranteed(lbl, r, g, b)
	if not lbl or not DoesWindowNameExist(lbl) then
		return
	end
	r = tonumber(r) or 215
	g = tonumber(g) or 222
	b = tonumber(b) or 232
	-- Force UOSA C++ Label::SetTextColor (0x008F5455) past its (m_textColor == newColor) early-return
	-- guard when LabelSetFont (0x008F597D) has recreated m_textRenderer with default white (255,255,255).
	LabelSetTextColor(lbl, (r == 1) and 2 or 1, g, b)
	LabelSetTextColor(lbl, r, g, b)
end

local function ResolveNameColorRGB(mobileId, notoIdx)
	if Interface and mobileId == Interface.CurrentHonor then
		return 163, 73, 164
	end
	if NameColor and NameColor.TextColors then
		local c = NameColor.TextColors[notoIdx] or NameColor.TextColors[1]
		if c then
			return tonumber(c.r) or 225, tonumber(c.g) or 225, tonumber(c.b) or 225
		end
	end
	return 225, 225, 225
end

local function RefitExistingNameLabel(mobileId, nameSlot)
	if not nameSlot or not DoesWindowNameExist(nameSlot) then
		return
	end
	local txt = LabelGetText(nameSlot) or L""
	if txt == L"" then
		return
	end
	local cr, cg, cb = LabelGetTextColor(nameSlot)
	if cr and cg and cb then
		ApplyLabelColorGuaranteed(nameSlot, cr, cg, cb)
	end
	local _, nameH = FitCenteredLabel(nameSlot, txt, 420, 24, 18, 6)
	if cr and cg and cb then
		ApplyLabelColorGuaranteed(nameSlot, cr, cg, cb)
	end
	local nCache = OverheadText.NameAnchorCache[mobileId]
	if nCache then
		nCache.nameH = nameH
	end
end

-- Exact physical X & Y pixel center of the 3D game viewport where Self stands (ndc == 0.0).
-- Compensates both UOSA MobilePos (0x0043a510) sticky mount bounding-box X offset and
-- UOSA Mobile::GetOverheadWorldPos (0x0043a460) High-Water Mark [esi+0xcc] Z inflation!
local function GetViewportCenterScreenXY()
	local sw, sh = 0, 0
	if SystemData and SystemData.screenResolution then
		sw = tonumber(SystemData.screenResolution.x) or 0
		sh = tonumber(SystemData.screenResolution.y) or 0
	end
	if (sw <= 0 or sh <= 0) and DoesWindowNameExist("Root") then
		local rw, rh = WindowGetDimensions("Root")
		local rs = (WindowGetScale and tonumber(WindowGetScale("Root"))) or (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
		sw = (tonumber(rw) or 0) * rs
		sh = (tonumber(rh) or 0) * rs
	end
	if sw <= 0 or sh <= 0 then
		return 0, 0, 1080
	end

	local vpEnabled = not (SystemData and SystemData.Settings and SystemData.Settings.Resolution and SystemData.Settings.Resolution.viewportEnabled == false)
	if vpEnabled and DoesWindowNameExist("ResizeWindow") and WindowGetScreenPosition and WindowGetDimensions then
		local okP, rwX, rwY = pcall(WindowGetScreenPosition, "ResizeWindow")
		local okD, rwW, rwH = pcall(WindowGetDimensions, "ResizeWindow")
		local rwScale = (WindowGetScale and tonumber(WindowGetScale("ResizeWindow"))) or (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
		if rwScale <= 0 then rwScale = 1.0 end
		if okP and okD and rwW and rwW > 100 and rwH and rwH > 100 then
			local physW = rwW * rwScale
			local physH = rwH * rwScale
			return (rwX or 0) + physW * 0.5, (rwY or 0) + physH * 0.5, sh
		end
	end

	local vpPosX, vpPosY   = 0.0, 0.0
	local vpSizeX, vpSizeY = 1.0, 1.0
	local res              = SystemData and SystemData.Settings and SystemData.Settings.Resolution
	if res and res.viewportEnabled == true and res.viewportSize and res.viewportPos then
		vpSizeX = math.max(0.1, math.min(1.0, tonumber(res.viewportSize.x) or 1.0))
		vpSizeY = math.max(0.1, math.min(1.0, tonumber(res.viewportSize.y) or 1.0))
		vpPosX  = math.max(0.0, math.min(1.0 - vpSizeX, tonumber(res.viewportPos.x) or 0.0))
		vpPosY  = math.max(0.0, math.min(1.0 - vpSizeY, tonumber(res.viewportPos.y) or 0.0))
	end
	return sw * (vpPosX + 0.5 * vpSizeX), sh * (vpPosY + 0.5 * vpSizeY), sh
end

local function GetViewportCenterScreenX()
	local cx = GetViewportCenterScreenXY()
	return cx
end

local function IsSelfReadyInWorld(playerId)
	playerId = tonumber(playerId) or 0
	if playerId <= 0 then
		return false
	end
	if IsMobile and not IsMobile(playerId) then
		return false
	end
	return true
end

local function IsWindowProjectedFromOrigin(winName)
	if not winName or not DoesWindowNameExist(winName) or not WindowGetShowing(winName) then
		return false
	end
	if not WindowGetScreenPosition then
		return true
	end
	local wx, wy = WindowGetScreenPosition(winName)
	wx = tonumber(wx) or 0
	wy = tonumber(wy) or 0
	return (wx > 4 or wy > 4)
end

local function IsSelfHostProjected(playerId, hostWin)
	if not IsSelfReadyInWorld(playerId) or (IsPlayerDead and IsPlayerDead()) then
		return false
	end
	hostWin = hostWin or ("OverheadTextWindow_" .. tostring(playerId))
	return IsWindowProjectedFromOrigin(hostWin)
end

----------------------------------------------------------------
-- Self overhead stack: Root-anchored placement (High-Water-Mark immune)
-- The self host window (OverheadTextWindow_<pid>) and the self bar holder are NOT
-- attached to the player world object. Instead they are anchored on Root at the
-- position where an UNLATCHED world attachment would be, as computed every frame
-- by Modules/SelfHeadTracker.lua (zoom-linked, immune to the UOSA bounding-box
-- High-Water Mark that jumps +30..+66% after riding / casting).
-- Other players / NPCs keep the native AttachWindowToWorldObject behaviour.
----------------------------------------------------------------
OverheadText.SELF_ROOT_ANCHOR = true
OverheadText.SELF_ROOT_HOST   = "ArtemisSelfOverheadHost"
OverheadText.SELF_BAR_HOLDER  = "ArtemisSelfOverheadBarHolder" -- [BUG-474] Dedicated non-world-attached bar holder for Self
OverheadText.SelfRootWins     = {}   -- [winName] = true while the window is Root-anchored for self
OverheadText.SelfAnchorCache  = {}   -- [winName] = { x, y, rs } last applied physical target
OverheadText._SelfHostPid     = 0
OverheadText._SelfHostWin     = nil
OverheadText._SelfRootSynced  = false

local function EnsureSelfRootHost()
	local win = OverheadText.SELF_ROOT_HOST
	if not DoesWindowNameExist(win) then
		pcall(CreateWindowFromTemplate, win, "ArtemisFieldOverlayHostTemplate", "Root")
		if not DoesWindowNameExist(win) then
			return nil
		end
		WindowSetAlpha(win, 0.0)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, win, false) end
	end
	local hSc = tonumber(OverheadText.OverhedTextSize) or 1.0
	if hSc <= 0 then hSc = 1.0 end
	local curSc = (WindowGetScale and tonumber(WindowGetScale(win))) or 0
	if math.abs(curSc - hSc) > 0.001 then
		WindowSetScale(win, hSc)
	end
	local cw, ch = WindowGetDimensions(win)
	if cw ~= OverheadText.HOST_WIN_W or ch ~= OverheadText.HOST_WIN_H then
		WindowSetDimensions(win, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
	end
	if not WindowGetShowing(win) then
		WindowSetShowing(win, true)
	end
	return win
end

local function SelfRootScale()
	local rs = nil
	if WindowGetScale and DoesWindowNameExist and DoesWindowNameExist("Root") then
		rs = tonumber(WindowGetScale("Root"))
	end
	if not rs or rs <= 0 then
		rs = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	end
	if not rs or rs <= 0 then
		rs = 1.0
	end
	return rs
end

local function IsSelfRootMode(mobileId)
	if not OverheadText.SELF_ROOT_ANCHOR then
		return false
	end
	-- Requires a valid tracker sample; until then (login, loading, unprojected) the native
	-- world attachment is used, and PositionSelfStack converts the windows once valid.
	if not (SelfHead and SelfHead.ENABLED == true and SelfHead.IsValid and SelfHead.IsValid()) then
		return false
	end
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	return pid > 0 and mobileId == pid
end
OverheadText.IsSelfRootMode = IsSelfRootMode

local function AnchorSelfHostToRoot(win, force)
	if not win or not DoesWindowNameExist(win) then
		return false
	end
	if not SelfHead.IsValid() then
		return false
	end
	-- Always use the unified OverheadText.OverhedTextSize for both hostWin and holderWin
	-- so they ALWAYS receive the exact same (px, py) and never drift relative to each other!
	local hSc = tonumber(OverheadText.OverhedTextSize) or 1.0
	if hSc <= 0 then hSc = 1.0 end
	local baseY = tonumber(OverheadText.BASE_SCREEN_Y) or 44
	local px, py = SelfHead.GetHostBottomCenterPhys(hSc, baseY)
	px = math.floor(px + 0.5)
	py = math.floor(py + 0.5)
	local rs = SelfRootScale()
	local c = OverheadText.SelfAnchorCache[win]
	if not c then
		c = { x = -99999, y = -99999, rs = -1 }
		OverheadText.SelfAnchorCache[win] = c
	end
	if not force and c.x == px and c.y == py and c.rs == rs then
		return true
	end
	c.x, c.y, c.rs = px, py, rs
	WindowClearAnchors(win)
	-- WAR/UOSA anchor semantics: (point on relativeTo = Root topleft) <- (point on win = bottom)
	WindowAddAnchor(win, "topleft", "Root", "bottom", px / rs, py / rs)
	return true
end

-- [BUG-474] Resolve the single canonical anchor host for ALL self overhead elements
-- (selfHolder, nameSlot, castWin, chat1..3) so they can never split across two hosts.
local function ResolveSelfAnchorTarget(playerId)
	if IsSelfRootMode(playerId) then
		local sh = EnsureSelfRootHost()
		if sh then
			return sh
		end
	end
	local nativeWin = "OverheadTextWindow_" .. tostring(playerId)
	if DoesWindowNameExist(nativeWin) then
		return nativeWin
	end
	return nil
end

local function SyncSelfBarHolderAnchor(playerId, holderWin, force)
	if not holderWin or not DoesWindowNameExist(holderWin) then
		return false
	end
	local anchorTarget = ResolveSelfAnchorTarget(playerId)
	if not anchorTarget then
		return false
	end
	local cache = OverheadText.BarCache[playerId]
	if not cache then
		cache = {}
		OverheadText.BarCache[playerId] = cache
	end
	if anchorTarget == OverheadText.SELF_ROOT_HOST then
		AnchorSelfHostToRoot(anchorTarget, false)
	end
	if force or cache.anchorTarget ~= anchorTarget then
		WindowClearAnchors(holderWin)
		WindowAddAnchor(holderWin, "bottom", anchorTarget, "bottom", 0, 0)
		cache.anchorTarget = anchorTarget
		OverheadText.SelfRootWins[holderWin] = (anchorTarget == OverheadText.SELF_ROOT_HOST) or nil
		return true
	end
	return false
end

-- [BUG-474] Called when SelfHeadTracker transitions Valid: true -> false (recall/gate/dungeon load).
-- Resets _SelfRootSynced & anchor caches so all self overhead elements stay unified on fallback host
-- and cleanly re-sync back to ArtemisSelfOverheadHost once SelfHead.Valid returns to true.
function OverheadText.OnSelfHeadInvalidated()
	OverheadText._SelfRootSynced = false
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid <= 0 then
		return
	end
	local holder = OverheadText.MobileBarSlot[pid]
	if holder then
		OverheadText.SelfRootWins[holder]    = nil
		OverheadText.SelfAnchorCache[holder] = nil
	end
	if OverheadText.BarCache[pid] then
		OverheadText.BarCache[pid].anchorTarget = nil
		OverheadText.BarCache[pid].offsetY      = nil
	end
	if OverheadText.NameAnchorCache[pid] then
		OverheadText.NameAnchorCache[pid].anchorTarget = nil
		OverheadText.NameAnchorCache[pid].offsetY      = nil
	end
	local nativeWin = "OverheadTextWindow_" .. tostring(pid)
	if DoesWindowNameExist(nativeWin) and OverheadText.UpdateOverheadAnchors then
		OverheadText.UpdateOverheadAnchors(pid)
	end
end

-- Single entry point for every host / bar-holder world attachment in this module.
-- NOTE: UOSA C++ hard-drives OverheadTextWindow_<pid> back to the mobile's 3D world position
-- every frame even after DetachWindowFromWorldObject. Therefore, for Self we leave
-- OverheadTextWindow_<pid> attached and instead anchor the entire self stack (SELF_BAR_HOLDER,
-- nameSlot, castWin, chat1..3) to our single canonical anchorTarget (ArtemisSelfOverheadHost
-- when SelfHead is valid, or OverheadTextWindow_<pid> as fallback).
local function AttachHostForMobile(mobileId, win)
	if not win or not DoesWindowNameExist(win) then
		return
	end
	-- [BUG-474] Structural guard: self dedicated bar holder MUST NEVER touch AttachWindowToWorldObject
	if win == OverheadText.SELF_BAR_HOLDER then
		SyncSelfBarHolderAnchor(mobileId, win, true)
		return
	end
	local isNativeOhWin = (string.sub(win, 1, 19) == "OverheadTextWindow_")
	if IsSelfRootMode(mobileId) and not isNativeOhWin then
		if DetachWindowFromWorldObject then
			pcall(DetachWindowFromWorldObject, mobileId, win)
		end
		local selfHost = EnsureSelfRootHost()
		OverheadText.SelfRootWins[win] = true
		if selfHost then
			AnchorSelfHostToRoot(selfHost, false)
			WindowClearAnchors(win)
			WindowAddAnchor(win, "bottom", selfHost, "bottom", 0, 0)
		else
			AnchorSelfHostToRoot(win, true)
		end
		return
	end
	if OverheadText.SelfRootWins[win] then
		OverheadText.SelfRootWins[win]    = nil
		OverheadText.SelfAnchorCache[win] = nil
		WindowClearAnchors(win)
	end
	AttachWindowToWorldObject(mobileId, win)
end
OverheadText.AttachHostForMobile = AttachHostForMobile

-- Called every frame by SelfHeadTracker after it updated the zoom scale
function OverheadText.PositionSelfStack()
	if not OverheadText.SELF_ROOT_ANCHOR or OverheadText.IsShuttingDown then
		return
	end
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid <= 0 or not SelfHead or not SelfHead.IsValid() then
		if OverheadText._SelfRootSynced then
			OverheadText.OnSelfHeadInvalidated()
		end
		return
	end
	if OverheadText._SelfHostPid ~= pid then
		OverheadText._SelfHostPid    = pid
		OverheadText._SelfHostWin    = "OverheadTextWindow_" .. tostring(pid)
		OverheadText._SelfRootSynced = false
	end

	local selfHost = EnsureSelfRootHost()
	if not selfHost then
		return
	end
	AnchorSelfHostToRoot(selfHost, false)

	local converted = not OverheadText._SelfRootSynced
	local holder = OverheadText.MobileBarSlot[pid]
	local bCache = OverheadText.BarCache[pid]
	local nCache = OverheadText.NameAnchorCache[pid]
	if holder and DoesWindowNameExist(holder) then
		if (not OverheadText.SelfRootWins[holder]) or (not bCache) or (bCache.anchorTarget ~= selfHost) then
			WindowSetScale(holder, OverheadText.OverhedTextSize)
			WindowSetDimensions(holder, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
			SyncSelfBarHolderAnchor(pid, holder, true)
			converted = true
		end
	end
	if nCache and nCache.anchorTarget ~= selfHost then
		converted = true
	end
	if converted and DoesWindowNameExist(OverheadText._SelfHostWin) then
		OverheadText._SelfRootSynced = true
		-- Force holderWin, barsWin, nameSlot, castWin, chat1..3 to unify on ArtemisSelfOverheadHost
		if OverheadText.BarCache[pid] then
			OverheadText.BarCache[pid].offsetY      = nil
			OverheadText.BarCache[pid].anchorTarget = nil
		end
		if OverheadText.NameAnchorCache[pid] then
			OverheadText.NameAnchorCache[pid].offsetY      = nil
			OverheadText.NameAnchorCache[pid].anchorTarget = nil
		end
		OverheadText.UpdateOverheadAnchors(pid)
	end
end

local function EnsureSelfHostAttached(playerId, hostWin)
	if not IsSelfReadyInWorld(playerId) then
		return false
	end
	hostWin = hostWin or ("OverheadTextWindow_" .. tostring(playerId))
	if not DoesWindowNameExist(hostWin) then
		return false
	end
	WindowSetScale(hostWin, OverheadText.OverhedTextSize)
	WindowSetDimensions(hostWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
	AttachHostForMobile(playerId, hostWin)
	if not WindowGetShowing(hostWin) then
		WindowSetShowing(hostWin, true)
	end
	return true
end

local function GetEffectiveMobileScreenDx(mobileId)
	local playerId = GetPlayerId()
	if playerId > 0 and mobileId == playerId then
		return OverheadText.SelfAutoDx or 0
	end
	return 0
end

local function GetEffectiveMobileScreenDy(mobileId)
	local playerId = GetPlayerId()
	if playerId > 0 and mobileId == playerId then
		return OverheadText.SelfAutoDy or 0
	end
	return 0
end

local function IsPlayerCurrentlyMounted()
	if WindowData and WindowData.PlayerEquipmentSlot then
		local ridingSlot = (EquipmentData and EquipmentData.EQPOS_RIDING) or 25
		local slotData   = WindowData.PlayerEquipmentSlot[ridingSlot]
		if slotData and (tonumber(slotData.objectId) or 0) > 0 then
			return true
		end
	end
	return false
end

local function RefreshSelfAutoCenterDx(dt)
	local playerId = GetPlayerId()
	if playerId <= 0 or not WindowGetScreenPosition then
		return
	end

	-- Root-anchored self stack (SelfHeadTracker): no world attachment, no after-the-fact correction
	if IsSelfRootMode(playerId) then
		if (OverheadText.SelfAutoDx or 0) ~= 0 or (OverheadText.SelfAutoDy or 0) ~= 0 then
			OverheadText.SelfAutoDx = 0
			OverheadText.SelfAutoDy = 0
			OverheadText.UpdateOverheadAnchors(playerId)
		end
		return
	end

	local nowClock  = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local selfReady = IsSelfReadyInWorld(playerId) and not (IsPlayerDead and IsPlayerDead())
	local gs        = OverheadText.GroupSettings.self
	local hostWin   = "OverheadTextWindow_" .. tostring(playerId)

	-- Track player world coordinates & mount state so we NEVER recalibrate or rewrite anchors while moving!
	local pl = WindowData and WindowData.PlayerLocation
	local px = (pl and tonumber(pl.x)) or 0
	local py = (pl and tonumber(pl.y)) or 0
	local pz = (pl and tonumber(pl.z)) or 0
	local pf = (pl and tonumber(pl.facet)) or 0
	local isMounted = IsPlayerCurrentlyMounted()

	if OverheadText.SelfLastPx ~= nil then
		local distMoved = math.max(math.abs(px - (OverheadText.SelfLastPx or px)), math.abs(py - (OverheadText.SelfLastPy or py)))
		if distMoved > 0 or pz ~= OverheadText.SelfLastPz or pf ~= OverheadText.SelfLastPf then
			OverheadText.SelfLastMoveAt = nowClock
			if pf ~= OverheadText.SelfLastPf or distMoved >= 16 then
				-- Teleport / Recall / Gate: allow fresh calibration once settled at destination
				OverheadText.SelfCalibrated        = false
				OverheadText.SelfLastWx            = nil
				OverheadText.SelfLastWy            = nil
				OverheadText.SelfLastCalibBottomY  = nil
				OverheadText.SelfLastCalibCenterX  = nil
				OverheadText.LastTeleportAt        = nowClock
			end
		end
	end
	OverheadText.SelfLastPx = px
	OverheadText.SelfLastPy = py
	OverheadText.SelfLastPz = pz
	OverheadText.SelfLastPf = pf

	local isMovingOrSettling = ((nowClock - (OverheadText.SelfLastMoveAt or -99)) < 0.40)

	-- Self-heal detached / unprojected OverheadTextWindow_<playerId> (e.g. Login packet race, Recall, Gate)
	if DoesWindowNameExist(hostWin) and selfReady then
		local cData    = OverheadText.ChatData[playerId]
		local selfCast = OverheadText.ActiveCasts[playerId]
		local needHost = ((gs.nameMode or 0) >= 2)
			or ((gs.statusMode or 0) > 0)
			or (selfCast ~= nil and selfCast.showBar == true)
			or (cData ~= nil and (cData.numVisibleChat or 0) > 0)

		if needHost then
			if not IsWindowProjectedFromOrigin(hostWin) then
				OverheadText.SelfUnprojectedTicks = (OverheadText.SelfUnprojectedTicks or 0) + 1
				OverheadText.SelfReattachDelta    = (OverheadText.SelfReattachDelta or 0) + dt
				-- Only hide or reattach if unprojected for >= 0.30s continuously (never blink on a single frame!)
				if OverheadText.SelfUnprojectedTicks >= 6 and OverheadText.SelfReattachDelta >= 0.30 then
					OverheadText.SelfReattachDelta = 0
					OverheadText.SelfCalibrated    = false
					EnsureSelfHostAttached(playerId, hostWin)
				end
				return
			else
				OverheadText.SelfUnprojectedTicks = 0
				OverheadText.SelfReattachDelta    = 0
				if (gs.nameMode or 0) >= 2 then
					local selfNameSlot = OverheadText.MobileNameSlot[playerId]
					if not selfNameSlot or not DoesWindowNameExist(selfNameSlot) or (LabelGetText(selfNameSlot) or L"") == L"" then
						OverheadText.ApplyNamePolicy(playerId)
					elseif not WindowGetShowing(selfNameSlot) then
						WindowSetShowing(selfNameSlot, true)
						WindowSetFontAlpha(selfNameSlot, 1.0)
					end
				end
			end
		end
	end

	-- BUG-200: Run calibration & High-Water Mark drift tracking at 20Hz (synced with FieldEffectManager cameraZoom!)
	OverheadText.SelfCenterDelta = (OverheadText.SelfCenterDelta or 0) + dt
	if OverheadText.SelfCenterDelta < 0.05 then
		return
	end
	OverheadText.SelfCenterDelta = 0

	-- Never recalibrate while walking/riding or immediately after Recall/Gate before mount slot & 3D scene settle
	if isMovingOrSettling or ((nowClock - (OverheadText.LastTeleportAt or -999)) < 0.55) then
		OverheadText.SelfLastWx = nil
		OverheadText.SelfLastWy = nil
		return
	end

	local vpCenterX, vpCenterY, scrH = GetViewportCenterScreenXY()
	if vpCenterX <= 0 or vpCenterY <= 0 then
		return
	end
	local selfWin  = IsWindowProjectedFromOrigin(hostWin) and hostWin or OverheadText.MobileBarSlot[playerId]
	if not selfWin or not IsWindowProjectedFromOrigin(selfWin) then
		return
	end

	local wx, wy = WindowGetScreenPosition(selfWin)
	wx = tonumber(wx) or 0
	wy = tonumber(wy) or 0
	if wx <= 10 and wy <= 10 then
		return
	end

	local winScale = (WindowGetScale and tonumber(WindowGetScale(selfWin))) or OverheadText.OverhedTextSize or 1.0
	local feState  = Artemis and Artemis.FieldEffect and Artemis.FieldEffect.State
	local rawZoom  = (Artemis and Artemis.Camera and tonumber(Artemis.Camera.CurrentZoom))
		or (feState and tonumber(feState.cameraZoom))
		or (ViewportGuide and ViewportGuide.State and tonumber(ViewportGuide.State.LiveCameraZoom))
		or 16.0
	local zoom     = math.max(9.0, math.min(26.0, rawZoom))
	local zoomKey  = math.floor(zoom * 2 + 0.5)

	local projK
	if isMounted then
		local mk = feState and tonumber(feState.mountCalibConst)
		projK = (mk and mk >= 0.80 and mk <= 1.35) and mk or 1.21
	else
		projK = 0.945
	end
	local projKKey = math.floor(projK * 100 + 0.5)
	local calibSig = string.format("%d:%d:%d:%s:%d:%.2f:%d", math.floor(vpCenterX), math.floor(vpCenterY), math.floor(scrH or 0), tostring(isMounted), projKKey, winScale, zoomKey)

	local attachedCenterX = wx + (OverheadText.HOST_WIN_W * 0.5 * winScale)
	local attachedBottomY = wy + (OverheadText.HOST_WIN_H * winScale)

	-- BUG-200: Even when SelfCalibrated == true, detect UOSA 0x0043a510 High-Water Mark jump (+38px on spellcast)
	-- or reset (-38px on Recall/mount) whenever the stationary host window shifts >= 4px vertically or horizontally!
	local alreadyLocked = (OverheadText.SelfCalibrated == true and OverheadText.SelfCalibSig == calibSig)
	if alreadyLocked then
		local prevBottomY = OverheadText.SelfLastCalibBottomY
		local prevCenterX = OverheadText.SelfLastCalibCenterX
		if prevBottomY ~= nil and prevCenterX ~= nil
			and math.abs(attachedBottomY - prevBottomY) < 4.0
			and math.abs(attachedCenterX - prevCenterX) < 4.0 then
			return
		end
	end

	local wasStationary = (wx == OverheadText.SelfLastWx and wy == OverheadText.SelfLastWy)
	OverheadText.SelfLastWx = wx
	OverheadText.SelfLastWy = wy

	-- Require 2 consecutive stationary 20Hz ticks (0.10s) so camera zoom / spell animation frames settle first
	if not wasStationary then
		return
	end

	-- BUG-200: Bidirectional invariant target height (attachedBottomY + SelfAutoDy == targetBottomY).
	-- Pulls UP (< 0) when UOSA 0x0043a5d0 resets [esi+0xcc] low right after Recall, and pulls DOWN (> 0)
	-- when UOSA 0x0043a510 latches [esi+0xcc] high after spellcast/combat, so screen Y NEVER changes!
	-- Also cancels (44 * winScale) so changing overhead text scale keeps the exact same clearance above hat.
	local headSpanPx     = projK * (tonumber(scrH) or 1080) / zoom
	local expectedHeadPx = (headSpanPx * 1.42) + (44.0 * winScale) - 28.0
	local targetBottomY  = vpCenterY - expectedHeadPx
	local rawDx          = math.floor((vpCenterX - attachedCenterX) + 0.5)
	local rawDy          = math.floor((targetBottomY - attachedBottomY) + 0.5)
	if rawDy < -96 then rawDy = -96 end
	if rawDy > 180 then rawDy = 180 end

	local nextDx = (math.abs(rawDx) <= 40) and rawDx or 0
	local nextDy = rawDy
	OverheadText.SelfCalibrated       = true
	OverheadText.SelfCalibSig         = calibSig
	OverheadText.SelfLastCalibBottomY = attachedBottomY
	OverheadText.SelfLastCalibCenterX = attachedCenterX
	if (not alreadyLocked and (nextDx ~= OverheadText.SelfAutoDx or nextDy ~= OverheadText.SelfAutoDy))
		or math.abs(nextDx - (OverheadText.SelfAutoDx or 0)) >= 2
		or math.abs(nextDy - (OverheadText.SelfAutoDy or 0)) >= 2 then
		OverheadText.SelfAutoDx = nextDx
		OverheadText.SelfAutoDy = nextDy
		OverheadText.UpdateOverheadAnchors(playerId)
	end
end

local function EnsureSpellDictionary()
	TextParsing = TextParsing or {}
	TextParsing.Heal     = TextParsing.Heal     or { r = 95,  g = 240, b = 155 }
	TextParsing.Curse    = TextParsing.Curse    or { r = 255, g = 115, b = 165 }
	TextParsing.Paralyze = TextParsing.Paralyze or { r = 90,  g = 215, b = 255 }
	TextParsing.Neutral  = TextParsing.Neutral  or { r = 225, g = 235, b = 255 }

	if SpellsInfo and not SpellsInfo.SpellsData and SpellsInfo.Initialize then
		pcall(SpellsInfo.Initialize)
	end
	if not SpellByIdCache and SpellsInfo and type(SpellsInfo.SpellsData) == "table" then
		SpellByIdCache = {}
		for _, entry in pairs(SpellsInfo.SpellsData) do
			if type(entry) == "table" and entry.id and not SpellByIdCache[entry.id] then
				SpellByIdCache[entry.id] = entry
			end
		end
	end
end

local function GetEstimatedOtherPlayerSpellSpeed(spellId)
	spellId = tonumber(spellId) or 0
	local speed    = 1.25
	local forceCap = true
	local estFC    = 2

	if spellId >= 1 and spellId <= 8 then
		speed = 0.50
	elseif spellId >= 9 and spellId <= 16 then
		speed = 0.75
	elseif spellId >= 17 and spellId <= 24 then
		speed = 1.00
	elseif spellId >= 25 and spellId <= 32 then
		speed = 1.25
	elseif spellId == 33 then
		speed = 5.00
		forceCap = false
	elseif spellId >= 34 and spellId <= 40 then
		speed = 1.50
	elseif spellId >= 41 and spellId <= 48 then
		speed = 1.75
	elseif spellId == 57 then
		-- BUG-166 / BUG-175: Earthquake synced to real server impact timing (base 3.45s -> FC2 = 2.95s)
		speed = 3.45
	elseif spellId >= 49 and spellId <= 64 then
		speed = 2.00
	elseif spellId == 104 or spellId == 105 or spellId == 109 then
		speed = 1.00
	elseif spellId == 101 or spellId == 102 or spellId == 108 or spellId == 115 then
		speed = 1.50
	elseif spellId == 103 or spellId == 110 or spellId == 117 then
		speed = 2.00
	elseif spellId == 111 then
		speed = 2.50
	elseif spellId >= 101 and spellId <= 117 then
		speed = 4.00
	elseif spellId == 204 then
		speed = 0.25
		forceCap = false
		estFC = 4
	elseif spellId == 203 or spellId == 206 then
		speed = 0.50
		forceCap = false
		estFC = 4
	elseif spellId == 201 or spellId == 205 then
		speed = 1.00
		forceCap = false
		estFC = 4
	elseif spellId == 202 or spellId == 208 or spellId == 209 or spellId == 210 then
		speed = 1.50
		forceCap = false
		estFC = 4
	elseif spellId == 207 then
		speed = 1.75
		forceCap = false
		estFC = 4
	elseif spellId == 601 then
		speed = 0.50
	elseif spellId == 603 or spellId == 604 then
		speed = 1.00
	elseif spellId == 605 or spellId == 606 then
		speed = 1.50
	elseif spellId == 607 or spellId == 608 then
		speed = 2.00
	elseif spellId == 609 or spellId == 610 then
		speed = 2.50
	elseif spellId == 602 or spellId == 611 or spellId == 612 then
		speed = 3.00
	elseif spellId == 613 or spellId == 614 then
		speed = 3.50
	elseif spellId == 615 or spellId == 616 then
		speed = 4.00
	elseif spellId == 678 then
		speed = 0.50
	elseif spellId >= 680 and spellId <= 681 then
		speed = 0.75
	elseif spellId >= 682 and spellId <= 683 then
		speed = 1.00
	elseif spellId >= 684 and spellId <= 685 then
		speed = 1.25
	elseif spellId == 679 or spellId == 686 then
		speed = 5.50
	elseif spellId == 687 then
		speed = 1.50
	elseif spellId >= 688 and spellId <= 689 then
		speed = 1.75
	elseif spellId >= 690 and spellId <= 691 then
		speed = 2.00
	elseif spellId >= 692 and spellId <= 693 then
		speed = 2.25
	end

	if forceCap and estFC > 2 then
		estFC = 2
	end
	return math.max(0.25, speed - (estFC * 0.25))
end

----------------------------------------------------------------
-- 1. Mobile Group Classification ("self" / "player" / "npc")
----------------------------------------------------------------
function OverheadText.NeedsMobileStatus(mobileId)
	return (mobileId ~= nil and OverheadText.RegisteredStatusIds[mobileId] == true)
end

local function EnsureMobileStatusSubscription(mobileId)
	if not mobileId or mobileId <= 0 or not WindowData then return end
	if OverheadText.RegisteredStatusIds[mobileId] then return end
	if WindowData.MobileStatus and WindowData.MobileStatus.Type then
		pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)
	end
	if WindowData.HealthBarColor and WindowData.HealthBarColor.Type then
		pcall(RegisterWindowData, WindowData.HealthBarColor.Type, mobileId)
	end
	OverheadText.RegisteredStatusIds[mobileId] = true
end

local function ReleaseMobileStatusSubscription(mobileId)
	if not mobileId or not OverheadText.RegisteredStatusIds[mobileId] then return end
	OverheadText.RegisteredStatusIds[mobileId] = nil

	local playerId        = GetPlayerId()
	local currentTargetId = (TargetWindow and TargetWindow.TargetId) or (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId) or 0
	local inUse = (mobileId == playerId)
		or (mobileId == currentTargetId)
		or (MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[mobileId])
		or (PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobileId))
	if not inUse and WindowData then
		local onScreen = (Artemis and Artemis.DataStore and Artemis.DataStore.IsMobileOnScreen and Artemis.DataStore.IsMobileOnScreen(mobileId)) or false
		if WindowData.MobileStatus and WindowData.MobileStatus.Type then
			if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileStatusToGC then
				Artemis.DataStore.HandOffMobileStatusToGC(mobileId, true)
			elseif not onScreen then
				pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mobileId)
			end
		end
		if not onScreen and WindowData.HealthBarColor and WindowData.HealthBarColor.Type then
			pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, mobileId)
			WindowData.HealthBarColor[mobileId] = nil
		end
	end
end

local PET_PROP_TIDS = {
	[502006]  = true, -- (tame)
	[1049608] = true, -- (bonded)
	[1049646] = true, -- (summoned)
	[1062613] = true, -- pet/follower marker
}

local NPC_PROP_TIDS = {
	[1007148] = true, -- Guard
	[1030521] = true, -- Invulnerable
	[1072269] = true, -- Quest Giver
	[1062449] = true, -- Shop Name: ~1_val~ (Player Vendor)
	[1062450] = true, -- Commission Vendor
	[1062451] = true, -- Vendor rental/shop info
	[1156445] = true, -- Vendor shop info
	[1043301] = true, -- ~1_NAME~ the ~2_TITLE~ (NPC profession title)
	[1151602] = true, -- Mannequin
	[1153253] = true, -- Steward
}

local function IsMyPet(mobileId, mStat)
	if not mobileId or mobileId <= 0 then return false end
	if mStat and mStat.MyPet == true then return true end
	if IsObjectIdPet and IsObjectIdPet(mobileId) == true then return true end
	if WindowData and WindowData.Pets and WindowData.Pets.PetId then
		for i = 1, #WindowData.Pets.PetId do
			if tonumber(WindowData.Pets.PetId[i]) == mobileId then
				return true
			end
		end
	end
	return false
end

local function ResolveMobileNotoriety(mobileId)
	local nData = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
	if nData and nData.Notoriety ~= nil then
		local n = (tonumber(nData.Notoriety) or 0) + 1
		if n > 1 then
			return n
		end
	end
	local mStat = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	if mStat and mStat.Notoriety ~= nil then
		local n = (tonumber(mStat.Notoriety) or 0) + 1
		if n > 1 then
			return n
		end
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileStatus then
		local dsStat = Artemis.DataStore.GetMobileStatus(mobileId, false)
		if dsStat and dsStat.Notoriety ~= nil then
			local n = (tonumber(dsStat.Notoriety) or 0) + 1
			if n > 1 then
				return n
			end
		end
	end
	return 1
end

local function CleanupPendingPropsCheck(mobileId)
	if not mobileId then return end
	OverheadText.PendingPropsIds[mobileId] = nil
	OverheadText.OplQueueLookup[mobileId]  = nil
	if ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[mobileId] then
		local isHovered = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover == mobileId)
		if not isHovered and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.Type then
			pcall(UnregisterWindowData, WindowData.ItemProperties.Type, mobileId)
		end
		ItemProperties.PendingRegisteredProps[mobileId] = nil
	end
end

-- [BUG-090] Enqueue an OPL check without firing RegisterWindowData synchronously during 80-mobile gate bursts.
local function EnqueueOplCheck(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	if OverheadText.PropsChecked[mobileId] ~= nil
		or OverheadText.PendingPropsIds[mobileId] ~= nil
		or OverheadText.OplQueueLookup[mobileId] then
		return
	end
	local qSize = (OverheadText.OplQueueTail or 0) - (OverheadText.OplQueueHead or 1) + 1
	if qSize >= (OverheadText.OPL_QUEUE_MAX or 24) then
		return
	end
	local tail = (OverheadText.OplQueueTail or 0) + 1
	OverheadText.OplQueueTail = tail
	OverheadText.OplQueue[tail] = mobileId
	OverheadText.OplQueueLookup[mobileId] = true
end

-- [BUG-090] Read already-populated ItemProperties from memory WITHOUT issuing RegisterWindowData.
local function GetExistingMobilePropsData(mobileId)
	if WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobileId] then
		local d = WindowData.ItemProperties[mobileId]
		if d.PropertiesTids and #d.PropertiesTids > 0 then
			return d
		end
	end
	if ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[mobileId] then
		local c = ItemProperties.CachedObjectProps[mobileId]
		if c.PropertiesTids and #c.PropertiesTids > 0 then
			return c
		end
	end
	return nil
end

local function IsVendorOrShopMobile(mobileId)
	if not mobileId or mobileId <= 0 or not WindowData or not WindowData.ObjectInfo then
		return false
	end
	local obj = WindowData.ObjectInfo[mobileId]
	return (obj ~= nil and (obj.sellContainerId ~= nil or (obj.shopName ~= nil and obj.shopName ~= L"")))
end

-- [BUG-254 / BUG-255] Human NPC profession suffix detector (Title Case " The " & lowercase " the " aware).
-- UOSA normalizes MobileName to Title Case ("Carlin The Guard", "Gareth The Beggar"), so match " the "
-- case-insensitively against the known NPC profession dictionary while rejecting players via:
--   1. Guild tags [ABC]
--   2. Fame prefixes "Lord " / "Lady "
--   3. Capitalized " The Bard" (known collision with player reward title "Migon The Bard")
local AMBIGUOUS_CAP_PLAYER_TITLES = {
	["the bard"] = true,
}

local FALLBACK_HUMAN_NPC_SUFFIXES = {
	["the beggar"] = true, ["the wandering healer"] = true, ["the healer"] = true,
	["the peasant"] = true, ["the townsfolk"] = true, ["the citizen"] = true,
	["the guard"] = true, ["the brigand"] = true, ["the bandit"] = true,
	["the evil mage"] = true, ["the executioner"] = true, ["the wanderer"] = true,
	["the shepherd"] = true, ["the prisoner"] = true, ["the captive"] = true,
	["the noble"] = true, ["the escort"] = true, ["the farmer"] = true,
	["the thief"] = true, ["the rogue"] = true, ["the assassin"] = true,
	["the gypsy"] = true, ["the seeker of adventure"] = true, ["the messenger"] = true,
}

local JP_HUMAN_NPC_TOKENS_RAW = {
	"物乞い", "ヒーラー", "放浪のヒーラー", "貴族", "農民", "護衛",
	"町人", "ガード", "山賊", "盗賊", "旅人",
}
local _jpHumanNpcTokensW = nil

local function GetJpHumanNpcTokensW()
	if _jpHumanNpcTokensW == nil then
		_jpHumanNpcTokensW = {}
		for i = 1, #JP_HUMAN_NPC_TOKENS_RAW do
			_jpHumanNpcTokensW[i] = W(JP_HUMAN_NPC_TOKENS_RAW[i])
		end
	end
	return _jpHumanNpcTokensW
end

local function IsHumanNpcProfessionName(trimmedStr, rawWName)
	if not trimmedStr or trimmedStr == "" then return false end
	local norm = string.gsub(trimmedStr, "[\r\n]+", " ")
	norm = string.gsub(norm, "%s+", " ")
	norm = string.gsub(norm, "^%s*(.-)%s*$", "%1")
	if norm == "" then return false end

	-- Guild tag [ABC] identifies a player character, never a town/field human NPC
	if string.find(norm, "%[[%w%-%.%!]+%]") then
		return false
	end

	local normLow = string.lower(norm)
	-- Fame prefixes ("Lord ...", "Lady ...") identify titled player characters
	if string.find(normLow, "^lord%s+") or string.find(normLow, "^lady%s+") then
		return false
	end

	-- 1. English " the <profession>" tail match (handles UOSA Title Case "Carlin The Guard" & lowercase "the guard")
	local lastThe = nil
	local searchFrom = 1
	while true do
		local p = string.find(normLow, " the ", searchFrom, true)
		if not p then break end
		lastThe = p
		searchFrom = p + 5
	end
	if lastThe then
		local tailLow = string.sub(normLow, lastThe + 1)
		tailLow = string.gsub(tailLow, "[%s%.!]+$", "")
		if tailLow ~= "" then
			local isCapThe = (string.sub(norm, lastThe, lastThe + 4) == " The ")
			if not (isCapThe and AMBIGUOUS_CAP_PLAYER_TITLES[tailLow]) then
				if TargetFilter and TargetFilter.TownNpcSuffixSet and TargetFilter.TownNpcSuffixSet[tailLow] then
					return true
				end
				if FALLBACK_HUMAN_NPC_SUFFIXES[tailLow] then
					return true
				end
			end
		end
	end

	-- 2. Japanese client human NPC profession tokens (only when non-ASCII and no guild tag)
	if rawWName and wstring and wstring.find and string.find(norm, "[\128-\255]") then
		local jpList = GetJpHumanNpcTokensW()
		for i = 1, #jpList do
			if wstring.find(rawWName, jpList[i]) then
				return true
			end
		end
	end
	return false
end

-- Returns (arrived: boolean, kind: "pet" | "npc" | "other")
-- [BUG-090] allowRegisterNow == true ONLY when invoked from the rate-limited 0.25s OPL queue drain (max 4/tick).
local function InspectMobilePropsForNPC(mobileId, allowRegisterNow)
	if OverheadText.PropsChecked[mobileId] ~= nil then
		return true, OverheadText.PropsChecked[mobileId]
	end
	if not ItemProperties or not ItemProperties.GetObjectPropertiesArray then
		return true, "other"
	end

	local data = GetExistingMobilePropsData(mobileId)
	if not data then
		if allowRegisterNow == true then
			data = ItemProperties.GetObjectPropertiesArray(mobileId, "OverheadText classify")
			if not data or not data.PropertiesTids or #data.PropertiesTids <= 0 then
				if not OverheadText.PendingPropsIds[mobileId] then
					OverheadText.PendingPropsIds[mobileId] = NowTime()
				end
				return false, "other"
			end
		else
			EnqueueOplCheck(mobileId)
			return false, "other"
		end
	end

	OverheadText.PendingPropsIds[mobileId] = nil
	OverheadText.OplQueueLookup[mobileId]  = nil

	-- 1. Check PET / SUMMON signals FIRST (before species Cliloc / line-1 checks!)
	--    so both English-named ("White Album"), Japanese-named ("悪魔"), and default species pets
	--    ("クーシー" / "a cu sidhe") with (tame)/(bonded)/(summoned) are reliably detected as "pet".
	for i = 1, #data.PropertiesTids do
		local tid = tonumber(data.PropertiesTids[i])
		if tid and PET_PROP_TIDS[tid] then
			OverheadText.PropsChecked[mobileId] = "pet"
			return true, "pet"
		end
	end
	if data.PropertiesList then
		local wTame1 = W("（ペット）") -- loc-skip:opl-match
		local wTame2 = W("(ペット)") -- loc-skip:opl-match
		local wBond1 = W("（親愛化）") -- loc-skip:opl-match
		local wBond2 = W("(親愛化)") -- loc-skip:opl-match
		local wSum1  = W("（召喚）") -- loc-skip:opl-match
		local wSum2  = W("(召喚)") -- loc-skip:opl-match
		for i = 1, #data.PropertiesList do
			local wLine = data.PropertiesList[i]
			if wLine then
				if wstring and wstring.find and (
					wstring.find(wLine, wTame1)
					or wstring.find(wLine, wTame2)
					or wstring.find(wLine, wBond1)
					or wstring.find(wLine, wBond2)
					or wstring.find(wLine, wSum1)
					or wstring.find(wLine, wSum2)
				) then
					OverheadText.PropsChecked[mobileId] = "pet"
					return true, "pet"
				end
				local rawLineStr = (Artemis and Artemis.S and Artemis.S(wLine)) or WStringToString(wLine) or ""
				local sLow = string.lower(rawLineStr)
				if string.find(sLow, "(tame)", 1, true)
					or string.find(sLow, "(bonded)", 1, true)
					or string.find(sLow, "(summoned)", 1, true) then
					OverheadText.PropsChecked[mobileId] = "pet"
					return true, "pet"
				end
			end
		end
	end

	-- 2. Non-pet NPC / Monster / Vendor / QuestGiver signals
	local firstPropTid = tonumber(data.PropertiesTids[1])
	if firstPropTid and firstPropTid ~= 1050045 and firstPropTid ~= 1050044 and firstPropTid ~= 1061139 then
		-- In UO OPL (Packet 0xD6), PlayerMobile line 1 is always Cliloc 1050045 or 1050044 (~1_PREFIX~~2_NAME~~3_SUFFIX~).
		-- Any species / creature Cliloc TID on line 1 (e.g. 1018263 etc.) without pet markers is a wild Monster/NPC.
		OverheadText.PropsChecked[mobileId] = "npc"
		return true, "npc"
	end

	local qTids = ItemPropertiesInfo and ItemPropertiesInfo.QuestGiverTid
	for i = 1, #data.PropertiesTids do
		local tid = tonumber(data.PropertiesTids[i])
		if tid and (NPC_PROP_TIDS[tid] or (qTids and qTids[tid])) then
			OverheadText.PropsChecked[mobileId] = "npc"
			return true, "npc"
		end
	end

	if data.PropertiesList then
		local wShop    = W("店名") -- loc-skip:opl-match
		local wVendor  = W("ベンダー") -- loc-skip:opl-match
		local wBarkeep = W("バーテンダー") -- loc-skip:opl-match
		local wSteward = W("執事") -- loc-skip:opl-match
		local wManneq  = W("マネキン") -- loc-skip:opl-match
		for i = 1, #data.PropertiesList do
			local wLine = data.PropertiesList[i]
			if wLine then
				if wstring and wstring.find and (
					wstring.find(wLine, wShop)
					or wstring.find(wLine, wVendor)
					or wstring.find(wLine, wBarkeep)
					or wstring.find(wLine, wSteward)
					or wstring.find(wLine, wManneq)
				) then
					OverheadText.PropsChecked[mobileId] = "npc"
					return true, "npc"
				end
				local rawLineStr = (Artemis and Artemis.S and Artemis.S(wLine)) or WStringToString(wLine) or ""
				local trimmedLine = string.gsub(rawLineStr, "^%s*(.-)%s*$", "%1")
				local sLow = string.lower(trimmedLine)
				if i == 1 and sLow ~= "" then
					if IsHumanNpcProfessionName(trimmedLine, wLine) then
						OverheadText.PropsChecked[mobileId] = "npc"
						return true, "npc"
					end
					local cleanProp = string.gsub(sLow, "%s*%(paragon%)%s*", "")
					cleanProp = string.gsub(cleanProp, "%s*%(renowned%)%s*", "")
					cleanProp = string.gsub(cleanProp, "%s*%[renowned%]%s*", "")
					cleanProp = string.gsub(cleanProp, "%s*%(パラゴン%)%s*", "")
					cleanProp = string.gsub(cleanProp, "%s*（パラゴン）%s*", "")
					cleanProp = string.gsub(cleanProp, "^%s*(.-)%s*$", "%1")
					local strippedA = string.gsub(cleanProp, "^an?%s+", "")
					strippedA = string.gsub(strippedA, "^the%s+", "")
					local normType = (CreaturesDB and CreaturesDB.NameToType and CreaturesDB.NameToType(strippedA)) or strippedA
					local isPlayerFormatTid = (firstPropTid == 1050045 or firstPropTid == 1050044)
					if string.sub(sLow, 1, 2) == "a "
						or string.sub(sLow, 1, 3) == "an "
						or string.sub(sLow, 1, 4) == "the "
						or (CreaturesDB and (CreaturesDB[sLow] ~= nil or CreaturesDB[cleanProp] ~= nil or CreaturesDB[strippedA] ~= nil or CreaturesDB[normType] ~= nil or (CreaturesDB.Birds and CreaturesDB.Birds[strippedA])))
						or (TargetFilter and TargetFilter.WildAnimalNames and (TargetFilter.WildAnimalNames[sLow] or TargetFilter.WildAnimalNames[cleanProp] or TargetFilter.WildAnimalNames[strippedA]))
						or (TargetFilter and TargetFilter.IsInMonsterDictionary and TargetFilter.IsInMonsterDictionary(sLow, cleanProp))
						or (not isPlayerFormatTid and string.find(rawLineStr, "[\128-\255]") and not string.find(rawLineStr, "%[[%w%-%.%!]+%]"))
					then
						OverheadText.PropsChecked[mobileId] = "npc"
						return true, "npc"
					end
				end
				-- NOTE: Never match generic " the " substring here! Player Reward/Fame titles
				-- ("Mini Go The Lightbringer", "Lord Nopopon The Slayer Of The Pumpkin King", "Migon The Bard")
				-- contain " the "; NPC profession titles are already matched via Cliloc TID 1043301 & INVULNERABLE.
				if string.find(sLow, "shop name:", 1, true)
					or string.find(sLow, "vendor", 1, true)
					or string.find(sLow, "barkeep", 1, true)
					or string.find(sLow, "steward", 1, true)
					or string.find(sLow, "mannequin", 1, true)
					or string.find(sLow, "quest giver", 1, true) then
					OverheadText.PropsChecked[mobileId] = "npc"
					return true, "npc"
				end
			end
		end
	end

	OverheadText.PropsChecked[mobileId] = "other"
	return true, "other"
end

function OverheadText.GetMobileGroup(mobileId)
	mobileId = tonumber(mobileId) or 0
	local playerId = GetPlayerId()
	if playerId > 0 and mobileId == playerId then
		return "self"
	end

	-- Invulnerable mobiles (Town Vendors, Bankers, Player Vendors, Quest NPCs) are ALWAYS "npc",
	-- even if an earlier packet arrived before Notoriety settled.
	local noto = ResolveMobileNotoriety(mobileId)
	if NameColor and NameColor.Notoriety and noto == NameColor.Notoriety.INVULNERABLE then
		CleanupPendingPropsCheck(mobileId)
		OverheadText.OtherPlayerPets[mobileId] = nil
		OverheadText.GroupCache[mobileId] = "npc"
		OverheadText.GroupFinal[mobileId] = true
		return "npc"
	end

	if OverheadText.GroupFinal[mobileId] and OverheadText.GroupCache[mobileId] then
		return OverheadText.GroupCache[mobileId]
	end

	-- 1. Definite Player signals
	if (IsPartyMember and IsPartyMember(mobileId))
		or (TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[mobileId] == true) then
		CleanupPendingPropsCheck(mobileId)
		OverheadText.OtherPlayerPets[mobileId] = nil
		OverheadText.GroupCache[mobileId] = "player"
		OverheadText.GroupFinal[mobileId] = true
		return "player"
	end

	-- 2. Definite Own Pet / Summon signals (synchronous C++ checks; NEVER treated as other player's pet!)
	local mStat = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	if IsMyPet(mobileId, mStat) then
		CleanupPendingPropsCheck(mobileId)
		OverheadText.OtherPlayerPets[mobileId] = nil
		OverheadText.GroupCache[mobileId] = "npc"
		OverheadText.GroupFinal[mobileId] = true
		return "npc"
	end

	-- NOTE: Never reject mStat.Race == 0 as "npc"!
	-- In UO's protocol, the short 0x11 status packet sent for other players on screen does NOT
	-- include Race (so mStat.Race is 0 for all other players until their paperdoll is opened).
	local nData    = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
	local rawWName = (nData and nData.MobName ~= nil and nData.MobName ~= L"") and nData.MobName
		or (mStat and mStat.MobName ~= nil and mStat.MobName ~= L"" and mStat.MobName)
		or nil

	if rawWName then
		local rawStr  = (Artemis and Artemis.S and Artemis.S(rawWName)) or WStringToString(rawWName) or ""
		local trimmed = string.gsub(rawStr, "^%s*(.-)%s*$", "%1")
		local low     = string.lower(trimmed)

		if low ~= "" then
			-- 2a. Explicit other-player pet/summon markers in MobName (own pets already returned above)
			if string.find(low, "(tame)", 1, true)
				or string.find(low, "(bonded)", 1, true)
				or string.find(low, "(summoned)", 1, true)
				or (wstring and wstring.find and (
					wstring.find(rawWName, W("（ペット）"))
					or wstring.find(rawWName, W("(ペット)"))
					or wstring.find(rawWName, W("（親愛化）"))
					or wstring.find(rawWName, W("(親愛化)"))
					or wstring.find(rawWName, W("（召喚）"))
					or wstring.find(rawWName, W("(召喚)"))
				)) then
				CleanupPendingPropsCheck(mobileId)
				OverheadText.OtherPlayerPets[mobileId] = true
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end

			-- 2b. Explicit non-pet NPC/Vendor/Special-Monster keywords
			if string.find(low, "(changeling)", 1, true)
				or string.find(low, "mannequin", 1, true)
				or string.find(low, "steward", 1, true)
				or string.find(low, "barkeep", 1, true)
				or string.find(low, "myrmidex", 1, true)
				or string.find(low, "zipactriotl", 1, true)
				or string.find(low, "kotl ", 1, true)
				or string.find(low, "jukari", 1, true)
				or string.find(low, "kurak", 1, true)
				or string.find(low, "barrab", 1, true)
				or string.find(low, "barako", 1, true)
				or string.find(low, "urali", 1, true)
				or string.find(low, "sakkhra", 1, true)
				or (wstring and wstring.find and (
					wstring.find(rawWName, W("ベンダー"))
					or wstring.find(rawWName, W("マネキン"))
					or wstring.find(rawWName, W("執事"))
				)) then
				CleanupPendingPropsCheck(mobileId)
				OverheadText.OtherPlayerPets[mobileId] = nil
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end

			-- 2c. Guild tag [ABC] on a non-invulnerable mobile with settled notoriety
			if NameColor and NameColor.Notoriety and noto ~= NameColor.Notoriety.NONE
				and string.find(trimmed, "%[[%w%-%.%!]+%]") then
				CleanupPendingPropsCheck(mobileId)
				OverheadText.OtherPlayerPets[mobileId] = nil
				OverheadText.GroupCache[mobileId] = "player"
				OverheadText.GroupFinal[mobileId] = true
				return "player"
			end

			-- 2d. [BUG-254] Non-invulnerable human NPCs ("Gareth the beggar", "Sarah the wandering healer", etc.)
			if IsHumanNpcProfessionName(trimmed, rawWName) then
				CleanupPendingPropsCheck(mobileId)
				OverheadText.OtherPlayerPets[mobileId] = nil
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end

			local isKnownCreature = false
			local cleanLow = string.gsub(low, "%s*%(paragon%)%s*", "")
			cleanLow = string.gsub(cleanLow, "%s*%(renowned%)%s*", "")
			cleanLow = string.gsub(cleanLow, "%s*%[renowned%]%s*", "")
			cleanLow = string.gsub(cleanLow, "%s*%(パラゴン%)%s*", "")
			cleanLow = string.gsub(cleanLow, "%s*（パラゴン）%s*", "")
			cleanLow = string.gsub(cleanLow, "^%s*(.-)%s*$", "%1")
			local strippedA = string.gsub(cleanLow, "^an?%s+", "")
			strippedA = string.gsub(strippedA, "^the%s+", "")
			local normType = (CreaturesDB and CreaturesDB.NameToType and CreaturesDB.NameToType(strippedA)) or strippedA
			if CreaturesDB then
				if CreaturesDB[low] ~= nil or CreaturesDB[cleanLow] ~= nil or CreaturesDB[strippedA] ~= nil or CreaturesDB[normType] ~= nil then
					isKnownCreature = true
				elseif CreaturesDB.Birds and CreaturesDB.Birds[strippedA] then
					isKnownCreature = true
				end
			end
			if not isKnownCreature and TargetFilter then
				if TargetFilter.WildAnimalNames and (TargetFilter.WildAnimalNames[low] or TargetFilter.WildAnimalNames[cleanLow] or TargetFilter.WildAnimalNames[strippedA]) then
					isKnownCreature = true
				elseif TargetFilter.AlwaysSummonNames and (TargetFilter.AlwaysSummonNames[low] or TargetFilter.AlwaysSummonNames[cleanLow] or TargetFilter.AlwaysSummonNames[strippedA]) then
					isKnownCreature = true
				elseif TargetFilter.IsInMonsterDictionary and TargetFilter.IsInMonsterDictionary(low, cleanLow) then
					isKnownCreature = true
				end
			end
			if not isKnownCreature and string.find(trimmed, "[\128-\255]") and not string.find(trimmed, "%[[%w%-%.%!]+%]") then
				-- Localized non-ASCII MobName (e.g. Japanese "ヒグマ", "オーク", "悪魔") is an NPC/Monster/Animal or a Japanese-named Pet
				isKnownCreature = true
			end

			if isKnownCreature
				or string.sub(low, 1, 2) == "a "
				or string.sub(low, 1, 3) == "an "
				or string.sub(low, 1, 4) == "the " then
				-- Creature/Japanese-named mobile: check OPL for (tame)/(bonded)/(summoned) when player vs NPC
				-- name modes differ, so other players' pets ("悪魔", "クーシー", "a cu sidhe") follow player.nameMode!
				local facet = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
				local isWildRedNonFel = (NameColor and NameColor.Notoriety and facet ~= 0 and noto == NameColor.Notoriety.MURDERER)
				local modesDiffer = (OverheadText.GroupSettings.player.nameMode ~= OverheadText.GroupSettings.npc.nameMode)
				if modesDiffer and not isWildRedNonFel and not IsVendorOrShopMobile(mobileId) then
					local propsArrived, propKind = InspectMobilePropsForNPC(mobileId)
					if propKind == "pet" then
						OverheadText.OtherPlayerPets[mobileId] = true
						OverheadText.GroupCache[mobileId] = "npc"
						OverheadText.GroupFinal[mobileId] = true
						return "npc"
					elseif propsArrived then
						OverheadText.OtherPlayerPets[mobileId] = nil
						OverheadText.GroupCache[mobileId] = "npc"
						OverheadText.GroupFinal[mobileId] = true
						return "npc"
					else
						-- OPL still arriving (< 0.25s): provisionally treat Innocent/Friend creature as other player's pet to prevent flash
						if NameColor and NameColor.Notoriety and (noto == NameColor.Notoriety.INNOCENT or noto == NameColor.Notoriety.FRIEND) then
							OverheadText.OtherPlayerPets[mobileId] = true
						else
							OverheadText.OtherPlayerPets[mobileId] = nil
						end
						OverheadText.GroupCache[mobileId] = "npc"
						return "npc"
					end
				end
				CleanupPendingPropsCheck(mobileId)
				OverheadText.OtherPlayerPets[mobileId] = nil
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end
		end

		if NameColor and NameColor.Notoriety and noto ~= NameColor.Notoriety.NONE then
			-- In non-Felucca facets (facet ~= 0), Murderer (7) mobiles are wild Monsters/NPCs.
			-- NOTE: Do not shortcut CANATTACK (Grey) here because summoned/tamed pets can be Grey and must check OPL.
			local facet = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
			if facet ~= 0 and noto == NameColor.Notoriety.MURDERER then
				CleanupPendingPropsCheck(mobileId)
				OverheadText.OtherPlayerPets[mobileId] = nil
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end

			if IsVendorOrShopMobile(mobileId) then
				CleanupPendingPropsCheck(mobileId)
				OverheadText.OtherPlayerPets[mobileId] = nil
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end

			local propsArrived, propKind = InspectMobilePropsForNPC(mobileId)
			if propKind == "pet" then
				OverheadText.OtherPlayerPets[mobileId] = true
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			elseif propKind == "npc" then
				OverheadText.OtherPlayerPets[mobileId] = nil
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end

			if facet ~= 0 and noto == NameColor.Notoriety.CANATTACK and propsArrived then
				OverheadText.OtherPlayerPets[mobileId] = nil
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end

			-- [BUG-299] Align with TargetFilter across ALL facets (including Felucca):
			-- Criminal (5), CanAttack Grey (4), or Murderer (7) mobiles with a multi-word name (or known monster prefix)
			-- and no definite PC signal (PT / KnownPlayers / [Guild] already returned above, plus exclude Lord/Lady fame titles)
			-- are article-less dungeon monsters (e.g. "Skeletal Mare", "Skeletal Grimalkin"), never Player Characters.
			local isHostileOrCrimNoto = (noto == NameColor.Notoriety.MURDERER
				or noto == NameColor.Notoriety.CANATTACK
				or noto == NameColor.Notoriety.CRIMINAL)
			local isPlayerFameTitle = (string.find(low, "^lord%s+") ~= nil) or (string.find(low, "^lady%s+") ~= nil)
			if isHostileOrCrimNoto and (not isPlayerFameTitle) and trimmed ~= ""
				and (string.find(low, "%s") ~= nil
					or (TargetFilter and TargetFilter.IsMonsterPrefixName and TargetFilter.IsMonsterPrefixName(low))) then
				if propsArrived or noto == NameColor.Notoriety.MURDERER then
					CleanupPendingPropsCheck(mobileId)
					OverheadText.OtherPlayerPets[mobileId] = nil
					OverheadText.GroupCache[mobileId] = "npc"
					OverheadText.GroupFinal[mobileId] = true
					return "npc"
				else
					-- Provisionally classify as "npc" (never "player") while waiting briefly for OPL pet check
					OverheadText.OtherPlayerPets[mobileId] = nil
					OverheadText.GroupCache[mobileId] = "npc"
					return "npc"
				end
			end

			OverheadText.OtherPlayerPets[mobileId] = nil
			OverheadText.GroupCache[mobileId] = "player"
			local stPopulated = (Artemis and Artemis.DataStore and Artemis.DataStore.IsMobileStatusPopulated)
				and Artemis.DataStore.IsMobileStatusPopulated(mStat)
				or (mStat ~= nil and ((tonumber(mStat.MaxHealth) or 0) > 0 or (tonumber(mStat.Notoriety) or 0) > 0))
			if propsArrived and stPopulated and trimmed ~= "" then
				OverheadText.GroupFinal[mobileId] = true
			end
			return "player"
		end

		-- Name has arrived and passed all monster/NPC checks, but Notoriety is still settling (NONE):
		-- provisionally treat as "player" (without locking GroupFinal or requesting OPL yet).
		OverheadText.OtherPlayerPets[mobileId] = nil
		OverheadText.GroupCache[mobileId] = "player"
		return "player"
	end

	-- Before MobName arrives on Frame 0, if Notoriety is already Innocent/Friend/Enemy, provisionally treat as "player"
	if NameColor and NameColor.Notoriety and (
		noto == NameColor.Notoriety.INNOCENT
		or noto == NameColor.Notoriety.FRIEND
		or noto == NameColor.Notoriety.ENEMY
	) then
		OverheadText.GroupCache[mobileId] = "player"
		return "player"
	end

	return OverheadText.GroupCache[mobileId] or "npc"
end

----------------------------------------------------------------
-- 2. Saved Settings & Engine Synchronization
----------------------------------------------------------------
function OverheadText.LoadSavedPreferences()
	local gs = OverheadText.GroupSettings
	if Interface and Interface.LoadBoolean then
		OverheadText.clickableNames     = Interface.LoadBoolean("Artemis_OverheadClickableNames", true)
		OverheadText.FilterPoisonSpam   = Interface.LoadBoolean("Artemis_OverheadFilterPoisonSpam", false)

		local legacySpellName           = Interface.LoadBoolean("Artemis_OverheadShowSpellName", true)
		local legacyDisableOther        = Interface.LoadBoolean("Artemis_OverheadDisableOtherSpells", false)
		local defSelfSpell              = legacySpellName and 2 or 1
		local defOtherSpell             = legacyDisableOther and 0 or defSelfSpell

		gs.self.chat    = Interface.LoadBoolean("Artemis_OH_self_chat", true)
		gs.self.castBar = Interface.LoadBoolean("Artemis_OH_self_castBar", true)

		gs.player.chat    = Interface.LoadBoolean("Artemis_OH_player_chat", true)
		gs.player.hpBar   = Interface.LoadBoolean("Artemis_OH_player_hpBar", false)
		gs.player.castBar = Interface.LoadBoolean("Artemis_OH_player_castBar", true)

		gs.npc.chat  = Interface.LoadBoolean("Artemis_OH_npc_chat", true)
		gs.npc.hpBar = Interface.LoadBoolean("Artemis_OH_npc_hpBar", false)

		if Interface.LoadNumber then
			local function clampSpellMode(val, defVal)
				local n = math.floor((tonumber(val) or defVal) + 0.5)
				if n < 0 or n > 3 then return defVal end
				return n
			end
			gs.self.spellMode   = clampSpellMode(Interface.LoadNumber("Artemis_OH_self_spellMode", defSelfSpell), defSelfSpell)
			gs.self.nameMode    = tonumber(Interface.LoadNumber("Artemis_OH_self_nameMode", 0)) or 0
			local rawSelfStatus = tonumber(Interface.LoadNumber("Artemis_OH_self_statusMode", 0)) or 0
			-- BUG-125: Migrate legacy 3-row HP+MP+ST (statusMode == 2) safely to 1-row HP Only (1)
			if rawSelfStatus >= 2 then
				rawSelfStatus = 1
				if Interface.SaveNumber then
					Interface.SaveNumber("Artemis_OH_self_statusMode", 1)
				end
			end
			gs.self.statusMode = (rawSelfStatus > 0) and 1 or 0

			gs.player.spellMode = clampSpellMode(Interface.LoadNumber("Artemis_OH_player_spellMode", defOtherSpell), defOtherSpell)
			gs.player.nameMode  = tonumber(Interface.LoadNumber("Artemis_OH_player_nameMode", 1)) or 1

			gs.npc.spellMode = clampSpellMode(Interface.LoadNumber("Artemis_OH_npc_spellMode", defOtherSpell), defOtherSpell)
			gs.npc.nameMode  = tonumber(Interface.LoadNumber("Artemis_OH_npc_nameMode", 1)) or 1
		end
	end

	if Interface and Interface.LoadNumber then
		local pct = tonumber(Interface.LoadNumber("Artemis_OverheadScalePct", 100)) or 100
		if pct < 60 or pct > 160 then pct = 100 end
		OverheadText.OverhedTextSize = pct / 100.0

		-- BUG-125: Spell overhead duration is always cast-duration dependent (independent from Say fade time)
		OverheadText.SpellAliveMode = OverheadText.SPELL_ALIVE_CASTBAR

		-- BUG-126: Unified overhead scale (NameScalePct locked to 100 to eliminate 90%x90%=81% double-scaling)
		OverheadText.NameScalePct = 100

		-- One-time migration to Max-Zoom-Out calibrated 0 baseline
		if Interface.LoadBoolean and Interface.SaveBoolean and not Interface.LoadBoolean("Artemis_OH_ZoomOutBaseV2", false) then
			Interface.SaveBoolean("Artemis_OH_ZoomOutBaseV2", true)
			if Interface.SaveNumber then
				Interface.SaveNumber("Artemis_OH_self_barOffsetY", 0)
				Interface.SaveNumber("Artemis_OH_player_barOffsetY", 0)
				Interface.SaveNumber("Artemis_OH_NameOffsetY", 0)
			end
		end

		-- One-time migration to default Overhead Status Bars OFF
		if Interface.LoadBoolean and Interface.SaveBoolean and not Interface.LoadBoolean("Artemis_OH_DefaultBarsOffV1", false) then
			Interface.SaveBoolean("Artemis_OH_DefaultBarsOffV1", true)
			gs.self.statusMode = 0
			gs.player.hpBar    = false
			gs.npc.hpBar       = false
			if Interface.SaveNumber then
				Interface.SaveNumber("Artemis_OH_self_statusMode", 0)
			end
			Interface.SaveBoolean("Artemis_OH_player_hpBar", false)
			Interface.SaveBoolean("Artemis_OH_npc_hpBar", false)
		end

		-- BUG-125: Unified single baseline offset (Artemis_OH_BaseOffsetY, -80..+40) with one-time legacy migration
		local baseOff = 0
		if Interface.LoadBoolean and Interface.SaveBoolean and not Interface.LoadBoolean("Artemis_OH_BaseOffsetV3", false) then
			Interface.SaveBoolean("Artemis_OH_BaseOffsetV3", true)
			local legSelf = math.floor((tonumber(Interface.LoadNumber("Artemis_OH_self_barOffsetY", 0)) or 0) + 0.5)
			local legName = math.floor((tonumber(Interface.LoadNumber("Artemis_OH_NameOffsetY", 0)) or 0) + 0.5)
			baseOff = (legSelf ~= 0) and legSelf or legName
			baseOff = math.max(OverheadText.BASE_OFFSET_MIN, math.min(OverheadText.BASE_OFFSET_MAX, baseOff))
			if Interface.SaveNumber then
				Interface.SaveNumber("Artemis_OH_BaseOffsetY", baseOff)
			end
		else
			baseOff = math.floor((tonumber(Interface.LoadNumber("Artemis_OH_BaseOffsetY", 0)) or 0) + 0.5)
			baseOff = math.max(OverheadText.BASE_OFFSET_MIN, math.min(OverheadText.BASE_OFFSET_MAX, baseOff))
		end
		-- One-time migration for zoom-linked SelfHeadTracker baseline (clears obsolete negative offsets like -22)
		if Interface.LoadBoolean and Interface.SaveBoolean and not Interface.LoadBoolean("Artemis_OH_SelfHeadBaseV4", false) then
			Interface.SaveBoolean("Artemis_OH_SelfHeadBaseV4", true)
			baseOff = 0
			if Interface.SaveNumber then
				Interface.SaveNumber("Artemis_OH_BaseOffsetY", 0)
			end
		end
		OverheadText.BaseOffsetY = baseOff
		OverheadText.NameOffsetY = baseOff
		gs.self.barOffsetY       = baseOff
		gs.player.barOffsetY     = baseOff
	end

	OverheadText.ShowSpellName      = (gs.self.spellMode == 2 or gs.self.spellMode == 3 or gs.player.spellMode == 2 or gs.player.spellMode == 3 or gs.npc.spellMode == 2 or gs.npc.spellMode == 3)
	OverheadText.DisableOtherSpells = (gs.player.spellMode == 0 and gs.npc.spellMode == 0)
	Interface.ShowSpellName         = OverheadText.ShowSpellName
	Interface.DisableSpells         = OverheadText.DisableOtherSpells
	Interface.noPoisonOthers        = not OverheadText.FilterPoisonSpam
end

-- BUG-125: Visual cast progress gauge is shown ONLY when spellMode is 3 ("Show Spell Name") or 2 ("Show Both") AND castBar == true.
-- Note: Internal ActiveCasts tracking & OnCastStarted/OnCastEnded hooks ALWAYS run regardless of visual visibility!
local function IsGroupCastBarVisible(group)
	if group ~= "self" and group ~= "player" then return false end
	local cfg = OverheadText.GroupSettings and OverheadText.GroupSettings[group]
	if not cfg then return false end
	local sm = tonumber(cfg.spellMode) or 2
	return (sm == 2 or sm == 3) and (cfg.castBar == true)
end
OverheadText.IsGroupCastBarVisible = IsGroupCastBarVisible
OverheadText.IsGroupCastBarEnabled = IsGroupCastBarVisible

function OverheadText.SyncEngineFlags()
	local gs = OverheadText.GroupSettings
	local anyOverheadChat = gs.self.chat or gs.player.chat or gs.npc.chat
		or (gs.self.spellMode > 0) or (gs.player.spellMode > 0) or (gs.npc.spellMode > 0)
		or IsGroupCastBarVisible("self") or IsGroupCastBarVisible("player")

	local changed = false
	if SystemData and SystemData.Settings and SystemData.Settings.Interface then
		if SystemData.Settings.Interface.OverheadChat ~= anyOverheadChat then
			SystemData.Settings.Interface.OverheadChat = anyOverheadChat
			changed = true
		end
	end

	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	if go then
		local snNone = (go.SHOWNAMES_NONE ~= nil)        and go.SHOWNAMES_NONE        or 1
		local snAppr = (go.SHOWNAMES_APPROACHING ~= nil) and go.SHOWNAMES_APPROACHING or 2
		local snAll  = (go.SHOWNAMES_ALL ~= nil)         and go.SHOWNAMES_ALL         or 3

		local desiredShowNames = snNone
		if gs.self.nameMode == 2 or gs.player.nameMode == 2 or gs.npc.nameMode == 2 or gs.player.hpBar or gs.npc.hpBar then
			desiredShowNames = snAll
		elseif gs.player.nameMode == 1 or gs.npc.nameMode == 1 then
			desiredShowNames = snAppr
		end

		if go.showNames ~= desiredShowNames then
			go.showNames = desiredShowNames
			changed = true
		end
	end

	if changed then
		if Login and type(Login.org_UserSettingsChanged) == "function" then
			pcall(Login.org_UserSettingsChanged)
		elseif type(UserSettingsChanged) == "function" then
			pcall(UserSettingsChanged)
		end
	end
end

function OverheadText.GetGroupSetting(group, key)
	local g = OverheadText.GroupSettings[group]
	if not g then return nil end
	return g[key]
end

function OverheadText.SetGroupSetting(group, key, value)
	local g = OverheadText.GroupSettings[group]
	if not g or g[key] == nil then return end

	local saveKey = "Artemis_OH_" .. tostring(group) .. "_" .. tostring(key)
	if type(g[key]) == "boolean" then
		g[key] = (value == true)
		if Interface and Interface.SaveBoolean then
			Interface.SaveBoolean(saveKey, g[key])
		end
	else
		local numVal = math.floor((tonumber(value) or 0) + 0.5)
		if group == "self" and key == "statusMode" then
			-- BUG-125: Self overhead bar is strictly 0 (OFF) or 1 (HP Only 7px)
			numVal = (numVal > 0) and 1 or 0
		elseif key == "spellMode" then
			if numVal < 0 or numVal > 3 then numVal = 2 end
		end
		g[key] = numVal
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber(saveKey, g[key])
		end
	end

	local gs = OverheadText.GroupSettings
	OverheadText.ShowSpellName      = (gs.self.spellMode == 2 or gs.self.spellMode == 3 or gs.player.spellMode == 2 or gs.player.spellMode == 3 or gs.npc.spellMode == 2 or gs.npc.spellMode == 3)
	OverheadText.DisableOtherSpells = (gs.player.spellMode == 0 and gs.npc.spellMode == 0)
	Interface.ShowSpellName         = OverheadText.ShowSpellName
	Interface.DisableSpells         = OverheadText.DisableOtherSpells

	OverheadText.SyncEngineFlags()
	OverheadText.EnsureSelfWindow()
	OverheadText.RefreshAllLiveWindows()
end

function OverheadText.SetFilterPoisonSpam(enabled)
	OverheadText.FilterPoisonSpam = (enabled == true)
	Interface.noPoisonOthers      = not OverheadText.FilterPoisonSpam
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_OverheadFilterPoisonSpam", OverheadText.FilterPoisonSpam)
	end
end

-- BUG-125: Always cast-duration dependent (legacy getters/setters retained as safe compat stubs)
function OverheadText.GetSpellAliveMode()
	return OverheadText.SPELL_ALIVE_CASTBAR
end

function OverheadText.SetSpellAliveMode(_)
	OverheadText.SpellAliveMode = OverheadText.SPELL_ALIVE_CASTBAR
end

function OverheadText.GetSpellAliveSec()
	return tonumber(OverheadText.SpellAliveSec) or 1.50
end

function OverheadText.SetSpellAliveSec(_, _)
	OverheadText.SpellAliveMode = OverheadText.SPELL_ALIVE_CASTBAR
end

function OverheadText.SetScalePct(pct)
	local cleanPct = math.max(70, math.min(150, math.floor((tonumber(pct) or 100) + 0.5)))
	OverheadText.OverhedTextSize = cleanPct / 100.0
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_OverheadScalePct", cleanPct)
	end
	OverheadText.StyledWindows    = {}
	OverheadText.StyledBarHolders = {}
	OverheadText.BarCache         = {}
	OverheadText.NameAnchorCache  = {}
	OverheadText.SelfCalibrated   = false
	OverheadText.SelfLastWx       = nil
	OverheadText.SelfLastWy       = nil

	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		local windowName = "OverheadTextWindow_" .. tostring(mobileId)
		if DoesWindowNameExist(windowName) then
			WindowSetScale(windowName, OverheadText.OverhedTextSize)
			WindowSetDimensions(windowName, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
			for idx = 1, 3 do
				local lbl = windowName .. "Chat" .. idx
				if DoesWindowNameExist(lbl) and WindowGetShowing(lbl) then
					local txt        = LabelGetText(lbl) or L""
					local cr, cg, cb = LabelGetTextColor(lbl)
					FitCenteredLabel(lbl, txt, 420, 32, 18, 16)
					LabelSetTextColor(lbl, cr or 240, cg or 244, cb or 250)
				end
			end
		end
	end

	OverheadText.RefreshAllLiveWindows()
end

function OverheadText.GetScalePct()
	return math.floor((tonumber(OverheadText.OverhedTextSize) or 1.0) * 100 + 0.5)
end

local function GetRootScale()
	local rs = nil
	if WindowGetScale and DoesWindowNameExist and DoesWindowNameExist("Root") then
		rs = tonumber(WindowGetScale("Root"))
	end
	if not rs or rs <= 0 then
		rs = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	end
	if not rs or rs <= 0 then
		rs = 1.0
	end
	return rs
end

local function GetEffectiveNameScale()
	-- BUG-126: Single unified scale across HP bar, Name, Cast gauge, Chat & Damage numbers
	return tonumber(OverheadText.OverhedTextSize) or 1.0
end

local function GetEffectiveBaseScreenY(mobileId, hostScale)
	local dy = 0
	if mobileId then
		local screenDy = GetEffectiveMobileScreenDy(mobileId)
		if screenDy ~= 0 then
			local sc = math.max(0.1, tonumber(hostScale) or tonumber(OverheadText.OverhedTextSize) or 1.0)
			dy = screenDy / sc
		end
	end
	local baseY = (mobileId and IsSelfRootMode(mobileId))
		and (OverheadText.BASE_SCREEN_Y or 44)
		or (OverheadText.OTHER_BASE_SCREEN_Y or 0)
	return math.floor((baseY - (OverheadText.BaseOffsetY or 0) + dy) + 0.5)
end

function OverheadText.GetBaseOffsetY()
	return tonumber(OverheadText.BaseOffsetY) or 0
end

function OverheadText.RefreshAllOverheadAnchors()
	local playerId = GetPlayerId()
	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		local nameSlot   = OverheadText.MobileNameSlot[mobileId]
		local windowName = "OverheadTextWindow_" .. tostring(mobileId)
		if nameSlot and DoesWindowNameExist(nameSlot) and DoesWindowNameExist(windowName) then
			local cData = OverheadText.ChatData[mobileId]
			if cData and cData.showName then
				local shouldShow
				if mobileId == playerId then
					shouldShow = IsSelfHostProjected(playerId, windowName)
				else
					shouldShow = WindowGetShowing(windowName)
				end
				if shouldShow and not WindowGetShowing(nameSlot) then
					WindowSetShowing(nameSlot, true)
					WindowSetFontAlpha(nameSlot, OverheadText.FadeTimeId[mobileId] or 1.0)
				elseif not shouldShow and WindowGetShowing(nameSlot) then
					WindowSetShowing(nameSlot, false)
				end
			end
		end
		OverheadText.UpdateOverheadAnchors(mobileId)
	end
end

function OverheadText.SetBaseOffsetY(val, forceRefresh)
	local cleanVal = math.floor((tonumber(val) or 0) + 0.5)
	cleanVal = math.max(OverheadText.BASE_OFFSET_MIN, math.min(OverheadText.BASE_OFFSET_MAX, cleanVal))
	if OverheadText.BaseOffsetY == cleanVal and not forceRefresh then return end

	OverheadText.BaseOffsetY = cleanVal
	OverheadText.NameOffsetY = cleanVal
	if OverheadText.GroupSettings then
		if OverheadText.GroupSettings.self   then OverheadText.GroupSettings.self.barOffsetY   = cleanVal end
		if OverheadText.GroupSettings.player then OverheadText.GroupSettings.player.barOffsetY = cleanVal end
	end
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_OH_BaseOffsetY", cleanVal)
	end

	OverheadText.EnsureSelfWindow()
	OverheadText.RefreshAllOverheadAnchors()
end

-- Legacy compatibility wrappers (all delegate to unified BaseOffsetY)
function OverheadText.GetNameOffsetY()
	return OverheadText.GetBaseOffsetY()
end

function OverheadText.RefreshAllNameAnchors()
	OverheadText.RefreshAllOverheadAnchors()
end

function OverheadText.SetNameOffsetY(val)
	OverheadText.SetBaseOffsetY(val)
end

function OverheadText.GetNameScalePct()
	-- BUG-126: Unified with OverheadText.GetScalePct()
	return OverheadText.GetScalePct()
end

function OverheadText.SetNameScalePct(_)
	-- BUG-126: Legacy compatibility stub (Name scale is unified with SetScalePct to prevent double-scaling)
	OverheadText.NameScalePct = 100
end

function OverheadText.GetBarOffsetY(_)
	return OverheadText.GetBaseOffsetY()
end

function OverheadText.RefreshGroupBarAnchors(_)
	OverheadText.RefreshAllOverheadAnchors()
end

function OverheadText.SetBarOffsetY(_, val)
	OverheadText.SetBaseOffsetY(val)
end

function OverheadText.ResetAllOffsets()
	OverheadText.NameAnchorCache = {}
	OverheadText.BarCache        = {}
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_OH_ZoomOutBaseV2", true)
		Interface.SaveBoolean("Artemis_OH_BaseOffsetV3", true)
	end
	OverheadText.SetBaseOffsetY(0, true)
end

function OverheadText.SetClickableNames(enabled)
	OverheadText.clickableNames = (enabled == true)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_OverheadClickableNames", OverheadText.clickableNames)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean and (not Interface or Interface.SaveBoolean ~= Artemis.DataStore.SaveBoolean) then
		Artemis.DataStore.SaveBoolean("Artemis_OverheadClickableNames", OverheadText.clickableNames)
	end
	if not WindowSetHandleInput then return end
	local playerId = GetPlayerId()
	local touched = {}
	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		local lbl = OverheadText.MobileNameSlot[mobileId] or ("OverheadTextWindow_" .. tostring(mobileId) .. "Name")
		if DoesWindowNameExist(lbl) then
			WindowSetHandleInput(lbl, (mobileId ~= playerId) and OverheadText.clickableNames)
			touched[lbl] = true
		end
	end
	for mobileId, lbl in pairs(OverheadText.MobileNameSlot or {}) do
		if lbl and not touched[lbl] and DoesWindowNameExist(lbl) then
			WindowSetHandleInput(lbl, (mobileId ~= playerId) and OverheadText.clickableNames)
			touched[lbl] = true
		end
	end
	for lbl, ownerId in pairs(OverheadText.NameSlotOwner or {}) do
		if lbl and not touched[lbl] and DoesWindowNameExist(lbl) then
			WindowSetHandleInput(lbl, (ownerId ~= playerId) and OverheadText.clickableNames)
			touched[lbl] = true
		end
	end
	for i = 1, #(OverheadText.FreeNameSlots or {}) do
		local lbl = OverheadText.FreeNameSlots[i]
		if lbl and not touched[lbl] and DoesWindowNameExist(lbl) then
			WindowSetHandleInput(lbl, false)
		end
	end
end

function OverheadText.SetShowSpellName(enabled)
	local mode = (enabled == true) and 2 or 1
	OverheadText.SetGroupSetting("self",   "spellMode", mode)
	OverheadText.SetGroupSetting("player", "spellMode", mode)
	OverheadText.SetGroupSetting("npc",    "spellMode", mode)
end

function OverheadText.SetDisableOtherSpells(enabled)
	local mode = (enabled == true) and 0 or 2
	OverheadText.SetGroupSetting("player", "spellMode", mode)
	OverheadText.SetGroupSetting("npc",    "spellMode", mode)
end

----------------------------------------------------------------
-- 3. Sub-Window Styling, Pooled Status Micro-Bars & Cast Bar
----------------------------------------------------------------
local function StyleBarHolder(holderWin)
	if not holderWin or not DoesWindowNameExist(holderWin) then return end
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local ohScale   = OverheadText.OverhedTextSize or 1.0
	local cacheKey  = string.format("%.3f", baseScale * ohScale)
	if OverheadText.StyledBarHolders[holderWin] == cacheKey then
		return
	end
	OverheadText.StyledBarHolders[holderWin] = cacheKey

	local barsWin = holderWin .. "Bars"
	if DoesWindowNameExist(barsWin) then
		WindowSetTintColor(barsWin .. "Border",  10, 14, 22)
		WindowSetAlpha(barsWin .. "Border",      0.92)
		WindowSetTintColor(barsWin .. "BG",      14, 18, 28)
		WindowSetAlpha(barsWin .. "BG",          0.88)
		WindowSetTintColor(barsWin .. "HPTrack", 32, 16, 22)
		WindowSetAlpha(barsWin .. "HPTrack",     0.88)
		WindowSetTintColor(barsWin .. "MPTrack", 14, 24, 42)
		WindowSetAlpha(barsWin .. "MPTrack",     0.88)
		WindowSetTintColor(barsWin .. "STTrack", 34, 28, 12)
		WindowSetAlpha(barsWin .. "STTrack",     0.88)
		WindowSetTintColor(barsWin .. "MPFill",  0, 124, 246)
		WindowSetAlpha(barsWin .. "MPFill",      0.96)
		WindowSetTintColor(barsWin .. "STFill",  255, 255, 0)
		WindowSetAlpha(barsWin .. "STFill",      0.96)
	end
end

local function StyleOverheadSubWindows(mobileId, windowName)
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local ohScale   = OverheadText.OverhedTextSize or 1.0
	local cacheKey  = string.format("%.3f", baseScale * ohScale)
	if OverheadText.StyledWindows[mobileId] == cacheKey then
		return
	end
	OverheadText.StyledWindows[mobileId] = cacheKey

	local castWin = windowName .. "Cast"
	if DoesWindowNameExist(castWin) then
		WindowSetDimensions(castWin, OverheadText.CAST_OUTER_W, OverheadText.CAST_OUTER_H)
		WindowSetTintColor(castWin .. "Border", 12, 18, 28)
		WindowSetAlpha(castWin .. "Border",     0.95)
		WindowSetTintColor(castWin .. "BG",     16, 22, 34)
		WindowSetAlpha(castWin .. "BG",         0.90)
		-- BUG-127: Pure progress bar (hide legacy label/shadow nodes if present)
		if DoesWindowNameExist(castWin .. "Label") then
			WindowSetShowing(castWin .. "Label", false)
		end
		if DoesWindowNameExist(castWin .. "Shadow") then
			WindowSetShowing(castWin .. "Shadow", false)
		end
	end
end

local function ReleaseBarHolder(mobileId)
	local holderWin = OverheadText.MobileBarSlot[mobileId]
	OverheadText.BarCache[mobileId] = nil
	if not holderWin then
		return false
	end

	OverheadText.MobileBarSlot[mobileId] = nil
	OverheadText.BarSlotOwner[holderWin] = nil

	if DoesWindowNameExist(holderWin) then
		WindowSetShowing(holderWin, false)
		local barsWin = holderWin .. "Bars"
		if DoesWindowNameExist(barsWin) then
			WindowSetShowing(barsWin, false)
		end
		OverheadText.SelfRootWins[holderWin]    = nil
		OverheadText.SelfAnchorCache[holderWin] = nil
		WindowClearAnchors(holderWin)
		-- [BUG-474] Dedicated self holder is never world-attached and must never enter shared FreeBarSlots
		if holderWin ~= OverheadText.SELF_BAR_HOLDER then
			pcall(DetachWindowFromWorldObject, mobileId, holderWin)
			table.insert(OverheadText.FreeBarSlots, holderWin)
		end
	end
	return true
end

local function AcquireBarHolder(mobileId)
	local existing = OverheadText.MobileBarSlot[mobileId]
	if existing and DoesWindowNameExist(existing) then
		return existing, false
	end

	-- [BUG-474] Dedicated non-world-attached bar holder for Self (never shared with OverheadBarHolder_1..64)
	local playerId = GetPlayerId()
	if playerId > 0 and mobileId == playerId then
		local holderWin = OverheadText.SELF_BAR_HOLDER
		if not DoesWindowNameExist(holderWin) then
			CreateWindowFromTemplate(holderWin, "OverheadStatusBarWindow", "Root")
		end
		if not DoesWindowNameExist(holderWin) then
			return nil, false
		end
		OverheadText.MobileBarSlot[mobileId] = holderWin
		OverheadText.BarSlotOwner[holderWin] = mobileId
		OverheadText.BarCache[mobileId]      = nil
		WindowSetScale(holderWin, OverheadText.OverhedTextSize)
		WindowSetDimensions(holderWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
		SyncSelfBarHolderAnchor(mobileId, holderWin, true)
		StyleBarHolder(holderWin)
		return holderWin, true
	end

	local holderWin = nil
	local freeCount = #OverheadText.FreeBarSlots
	if freeCount > 0 then
		holderWin = OverheadText.FreeBarSlots[freeCount]
		OverheadText.FreeBarSlots[freeCount] = nil
	elseif OverheadText.AllocatedBarCount < OverheadText.BAR_POOL_MAX then
		OverheadText.AllocatedBarCount = OverheadText.AllocatedBarCount + 1
		holderWin = "OverheadBarHolder_" .. tostring(OverheadText.AllocatedBarCount)
		CreateWindowFromTemplate(holderWin, "OverheadStatusBarWindow", "Root")
	else
		-- Pool saturated (64 simultaneous mobile bars): evict a non-self NPC or oldest slot
		local victimId = nil
		for _, ownerId in pairs(OverheadText.BarSlotOwner) do
			if ownerId ~= playerId and OverheadText.GetMobileGroup(ownerId) == "npc" then
				victimId = ownerId
				break
			end
		end
		if not victimId then
			for _, ownerId in pairs(OverheadText.BarSlotOwner) do
				if ownerId ~= playerId then
					victimId = ownerId
					break
				end
			end
		end
		if victimId then
			ReleaseBarHolder(victimId)
			local n = #OverheadText.FreeBarSlots
			if n > 0 then
				holderWin = OverheadText.FreeBarSlots[n]
				OverheadText.FreeBarSlots[n] = nil
			end
		end
	end

	if not holderWin or not DoesWindowNameExist(holderWin) then
		return nil, false
	end

	OverheadText.MobileBarSlot[mobileId] = holderWin
	OverheadText.BarSlotOwner[holderWin] = mobileId
	OverheadText.BarCache[mobileId]      = nil

	WindowSetScale(holderWin, OverheadText.OverhedTextSize)
	WindowSetDimensions(holderWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
	AttachHostForMobile(mobileId, holderWin)
	StyleBarHolder(holderWin)
	return holderWin, true
end

local function ReleaseNameSlot(mobileId)
	local nameSlot = OverheadText.MobileNameSlot[mobileId]
	OverheadText.NameAnchorCache[mobileId] = nil

	local legacyLbl = "OverheadTextWindow_" .. tostring(mobileId) .. "Name"
	if DoesWindowNameExist(legacyLbl) and WindowGetShowing(legacyLbl) then
		WindowSetShowing(legacyLbl, false)
	end

	if not nameSlot then
		return false
	end

	OverheadText.MobileNameSlot[mobileId] = nil
	OverheadText.NameSlotOwner[nameSlot]  = nil

	if DoesWindowNameExist(nameSlot) then
		WindowClearAnchors(nameSlot)
		WindowSetShowing(nameSlot, false)
		LabelSetText(nameSlot, L"")
		WindowSetId(nameSlot, 0)
		table.insert(OverheadText.FreeNameSlots, nameSlot)
	end
	return true
end

local function AcquireNameSlot(mobileId)
	local existing = OverheadText.MobileNameSlot[mobileId]
	if existing and DoesWindowNameExist(existing) then
		return existing, false
	end

	local nameSlot  = nil
	local freeCount = #OverheadText.FreeNameSlots
	if freeCount > 0 then
		nameSlot = OverheadText.FreeNameSlots[freeCount]
		OverheadText.FreeNameSlots[freeCount] = nil
	elseif OverheadText.AllocatedNameCount < OverheadText.NAME_POOL_MAX then
		OverheadText.AllocatedNameCount = OverheadText.AllocatedNameCount + 1
		nameSlot = "OverheadNameSlot_" .. tostring(OverheadText.AllocatedNameCount)
		CreateWindowFromTemplate(nameSlot, "OverheadNameLabelTemplate", "Root")
	else
		local playerId        = GetPlayerId()
		local currentTargetId = (TargetWindow and TargetWindow.TargetId) or (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId) or 0
		local victimId        = nil
		for _, ownerId in pairs(OverheadText.NameSlotOwner) do
			if ownerId ~= playerId and ownerId ~= currentTargetId and OverheadText.GetMobileGroup(ownerId) == "npc" then
				victimId = ownerId
				break
			end
		end
		if not victimId then
			for _, ownerId in pairs(OverheadText.NameSlotOwner) do
				if ownerId ~= playerId and ownerId ~= currentTargetId then
					victimId = ownerId
					break
				end
			end
		end
		if victimId then
			ReleaseNameSlot(victimId)
			local n = #OverheadText.FreeNameSlots
			if n > 0 then
				nameSlot = OverheadText.FreeNameSlots[n]
				OverheadText.FreeNameSlots[n] = nil
			end
		end
	end

	if not nameSlot or not DoesWindowNameExist(nameSlot) then
		return nil, false
	end

	OverheadText.MobileNameSlot[mobileId]  = nameSlot
	OverheadText.NameSlotOwner[nameSlot]   = mobileId
	OverheadText.NameAnchorCache[mobileId] = nil

	local legacyLbl = "OverheadTextWindow_" .. tostring(mobileId) .. "Name"
	if DoesWindowNameExist(legacyLbl) and WindowGetShowing(legacyLbl) then
		WindowSetShowing(legacyLbl, false)
	end

	WindowSetId(nameSlot, mobileId)
	if WindowSetHandleInput then
		WindowSetHandleInput(nameSlot, (mobileId ~= GetPlayerId()) and (OverheadText.clickableNames == true))
	end
	local nameFontEntry = (FontSelector and FontSelector.Fonts and (FontSelector.Fonts[OverheadText.NameFontIndex] or FontSelector.Fonts[1])) or nil
	local fontName      = (nameFontEntry and nameFontEntry.fontName) or "UO_Overhead_Chat"
	LabelSetFont(nameSlot, fontName, WindowUtils and WindowUtils.FONT_DEFAULT_TEXT_LINESPACING or 20)
	return nameSlot, true
end

function OverheadText.GetNameLabelWindow(mobileId)
	return OverheadText.MobileNameSlot[mobileId] or ("OverheadTextWindow_" .. tostring(mobileId) .. "Name")
end

local function ResolveOverheadHPColor(mobileId, isSelf)
	local visualState = 0
	if Artemis and Artemis.DataStore then
		if isSelf and Artemis.DataStore.GetPlayerVisualState then
			visualState = Artemis.DataStore.GetPlayerVisualState()
		elseif Artemis.DataStore.GetMobileVisualState then
			visualState = Artemis.DataStore.GetMobileVisualState(mobileId)
		end
	elseif WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[mobileId] then
		visualState = tonumber(WindowData.HealthBarColor[mobileId].VisualStateId) or 0
	end
	if visualState == 1 then
		return 0, 255, 0 -- Poison Green
	elseif visualState == 2 then
		return 255, 255, 0 -- Cursed / Mortal Yellow
	end
	-- BUG-139: Unify normal overhead HP bar color to Red across all targets (Self / Innocent / Friend / Pet / Enemy / NPC)
	return 255, 0, 0
end

local function SetSingleBarFill(fillWin, ratio)
	if not DoesWindowNameExist(fillWin) then return -1 end
	local w = math.floor(OverheadText.BAR_INNER_W * math.max(0.0, math.min(1.0, ratio)) + 0.5)
	if w <= 0 then
		WindowSetShowing(fillWin, false)
	else
		WindowSetShowing(fillWin, true)
		WindowSetDimensions(fillWin, w, OverheadText.BAR_ROW_H)
	end
	return w
end

function OverheadText.UpdateStatusBars(mobileId)
	local group       = OverheadText.GetMobileGroup(mobileId)
	local gs          = OverheadText.GroupSettings
	local prevHolder  = OverheadText.MobileBarSlot[mobileId]
	local wasVis      = (prevHolder ~= nil and DoesWindowNameExist(prevHolder) and WindowGetShowing(prevHolder))

	-- Case A: Self (BUG-125: Unified 7px 1-row HP Only — OFF / HP)
	if group == "self" then
		local mode  = (gs.self.statusMode or 0) > 0 and 1 or 0
		local ps    = WindowData and WindowData.PlayerStatus
		local maxHP = ps and tonumber(ps.MaxHealth) or 0
		if mode <= 0 or not ps or maxHP <= 0 or (IsPlayerDead and IsPlayerDead()) then
			if ReleaseBarHolder(mobileId) or wasVis then
				OverheadText.UpdateOverheadAnchors(mobileId)
			end
			return
		end

		local holderWin = AcquireBarHolder(mobileId)
		if not holderWin then return end
		local barsWin = holderWin .. "Bars"
		if not DoesWindowNameExist(barsWin) then return end
		StyleBarHolder(holderWin)

		local curHP         = tonumber(ps.CurrentHealth) or 0
		local hpR, hpG, hpB = ResolveOverheadHPColor(mobileId, true)
		local hpColorKey    = hpR * 65536 + hpG * 256 + hpB
		local cache         = OverheadText.BarCache[mobileId]
		if not cache then
			cache = {}
			OverheadText.BarCache[mobileId] = cache
		end

		local modeChanged = (cache.mode ~= 1)
		if modeChanged then
			cache.mode = 1
			cache.barH = 7
			WindowSetDimensions(barsWin, OverheadText.BAR_OUTER_W, 7)
			WindowSetShowing(barsWin .. "MPTrack", false)
			WindowSetShowing(barsWin .. "MPFill",  false)
			WindowSetShowing(barsWin .. "STTrack", false)
			WindowSetShowing(barsWin .. "STFill",  false)
		end

		if cache.hpColorKey ~= hpColorKey then
			cache.hpColorKey = hpColorKey
			WindowSetTintColor(barsWin .. "HPFill", hpR, hpG, hpB)
			WindowSetAlpha(barsWin .. "HPFill", 0.96)
		end

		local hpW = math.floor(OverheadText.BAR_INNER_W * math.max(0.0, math.min(1.0, curHP / maxHP)) + 0.5)
		if cache.hpW ~= hpW then
			cache.hpW = hpW
			SetSingleBarFill(barsWin .. "HPFill", curHP / maxHP)
		end

		-- [BUG-092] Skip redundant WindowSetScale / WindowSetDimensions when holder geometry unchanged
		local curScale = OverheadText.OverhedTextSize
		if cache.appliedScale ~= curScale or cache.appliedW ~= OverheadText.HOST_WIN_W or cache.appliedH ~= OverheadText.HOST_WIN_H then
			cache.appliedScale = curScale
			cache.appliedW     = OverheadText.HOST_WIN_W
			cache.appliedH     = OverheadText.HOST_WIN_H
			WindowSetScale(holderWin, curScale)
			WindowSetDimensions(holderWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
		end

		local holderScale      = (WindowGetScale and tonumber(WindowGetScale(holderWin))) or curScale or 1.0
		local selfAnchorTarget = ResolveSelfAnchorTarget(mobileId)
		local holderReanchored = false
		if holderWin == OverheadText.SELF_BAR_HOLDER and selfAnchorTarget and cache.anchorTarget ~= selfAnchorTarget then
			holderReanchored = SyncSelfBarHolderAnchor(mobileId, holderWin, true)
		end
		local screenOffsetY = GetEffectiveBaseScreenY(mobileId, holderScale)
		local screenDx      = GetEffectiveMobileScreenDx(mobileId)
		local offsetChanged = (cache.offsetY ~= screenOffsetY) or (cache.screenDx ~= screenDx) or (cache.holderScale ~= holderScale) or holderReanchored
		if offsetChanged then
			local barAnchorX  = screenDx / math.max(0.1, holderScale)
			cache.offsetY     = screenOffsetY
			cache.screenDx    = screenDx
			cache.holderScale = holderScale
			WindowClearAnchors(barsWin)
			WindowAddAnchor(barsWin, "bottom", holderWin, "bottom", barAnchorX, screenOffsetY)
		end

		if not WindowGetShowing(barsWin) then
			WindowSetShowing(barsWin, true)
		end
		if not wasVis then
			WindowSetShowing(holderWin, true)
		end
		if not wasVis or modeChanged or offsetChanged then
			OverheadText.UpdateOverheadAnchors(mobileId)
		end
		return
	end

	-- Case B: Other Players & Monsters/NPCs (HP Only)
	local showHP = (group == "player" and gs.player.hpBar == true) or (group == "npc" and gs.npc.hpBar == true)
	if not showHP then
		ReleaseMobileStatusSubscription(mobileId)
		if ReleaseBarHolder(mobileId) or wasVis then
			OverheadText.UpdateOverheadAnchors(mobileId)
		end
		return
	end

	-- [BUG-254 / BUG-299] Prevent Frame 0 / pre-OPL provisional "player" HP bar flicker on NPCs
	-- until both MobName and GroupFinal[mobileId] == true have settled.
	if group == "player" and gs.player.hpBar == true and gs.npc.hpBar ~= true
		and not (IsPartyMember and IsPartyMember(mobileId))
		and not (TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[mobileId] == true) then
		local nData0 = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
		local mStat0 = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
		local hasName0 = (nData0 and nData0.MobName ~= nil and nData0.MobName ~= L"")
			or (mStat0 and mStat0.MobName ~= nil and mStat0.MobName ~= L"")
		if (not hasName0) or (not OverheadText.GroupFinal[mobileId]) then
			if hasName0 then
				-- Keep MobileStatus subscribed while awaiting OPL+Status settlement so guildless PCs finalize promptly
				EnsureMobileStatusSubscription(mobileId)
			end
			if ReleaseBarHolder(mobileId) or wasVis then
				OverheadText.UpdateOverheadAnchors(mobileId)
			end
			return
		end
	end

	-- Hide HP bar while notoriety is still unset (NONE) on Frame 0, and on invulnerable yellow
	-- NPCs (bankers, town vendors, player vendors, quest givers) so towns stay uncluttered.
	-- NOTE: Do NOT call ReleaseMobileStatusSubscription here while the mobile is on screen!
	local noto = ResolveMobileNotoriety(mobileId)
	if NameColor and NameColor.Notoriety and (noto == NameColor.Notoriety.INVULNERABLE or noto == NameColor.Notoriety.NONE) then
		if ReleaseBarHolder(mobileId) or wasVis then
			OverheadText.UpdateOverheadAnchors(mobileId)
		end
		return
	end

	EnsureMobileStatusSubscription(mobileId)
	local mData  = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	local maxHP  = mData and tonumber(mData.MaxHealth) or 0
	local isDead = (mData and mData.IsDead == true) or false
	if not mData or maxHP <= 0 or isDead then
		if ReleaseBarHolder(mobileId) or wasVis then
			OverheadText.UpdateOverheadAnchors(mobileId)
		end
		return
	end

	local holderWin = AcquireBarHolder(mobileId)
	if not holderWin then return end
	local barsWin = holderWin .. "Bars"
	if not DoesWindowNameExist(barsWin) then return end
	StyleBarHolder(holderWin)

	local curHP         = tonumber(mData.CurrentHealth) or 0
	local hpR, hpG, hpB = ResolveOverheadHPColor(mobileId, false)
	local hpColorKey    = hpR * 65536 + hpG * 256 + hpB
	local cache         = OverheadText.BarCache[mobileId]
	if not cache then
		cache = {}
		OverheadText.BarCache[mobileId] = cache
	end

	local modeChanged = (cache.mode ~= 1)
	if modeChanged then
		cache.mode = 1
		WindowSetDimensions(barsWin, OverheadText.BAR_OUTER_W, 7)
		WindowSetShowing(barsWin .. "MPTrack", false)
		WindowSetShowing(barsWin .. "MPFill",  false)
		WindowSetShowing(barsWin .. "STTrack", false)
		WindowSetShowing(barsWin .. "STFill",  false)
	end

	if cache.hpColorKey ~= hpColorKey then
		cache.hpColorKey = hpColorKey
		WindowSetTintColor(barsWin .. "HPFill", hpR, hpG, hpB)
		WindowSetAlpha(barsWin .. "HPFill", 0.96)
	end

	local hpW = math.floor(OverheadText.BAR_INNER_W * math.max(0.0, math.min(1.0, curHP / maxHP)) + 0.5)
	if cache.hpW ~= hpW then
		cache.hpW = hpW
		SetSingleBarFill(barsWin .. "HPFill", curHP / maxHP)
	end

	-- [BUG-092] Skip redundant WindowSetScale / WindowSetDimensions when holder geometry unchanged
	local curScale = OverheadText.OverhedTextSize
	if cache.appliedScale ~= curScale or cache.appliedW ~= OverheadText.HOST_WIN_W or cache.appliedH ~= OverheadText.HOST_WIN_H then
		cache.appliedScale = curScale
		cache.appliedW     = OverheadText.HOST_WIN_W
		cache.appliedH     = OverheadText.HOST_WIN_H
		WindowSetScale(holderWin, curScale)
		WindowSetDimensions(holderWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
	end

	local holderScale   = (WindowGetScale and tonumber(WindowGetScale(holderWin))) or curScale or 1.0
	local screenOffsetY = GetEffectiveBaseScreenY(mobileId, holderScale)
	local screenDx      = GetEffectiveMobileScreenDx(mobileId)
	local offsetChanged = (cache.offsetY ~= screenOffsetY) or (cache.screenDx ~= screenDx)
	if offsetChanged then
		local barAnchorX  = screenDx / math.max(0.1, holderScale)
		cache.offsetY     = screenOffsetY
		cache.screenDx    = screenDx
		WindowClearAnchors(barsWin)
		WindowAddAnchor(barsWin, "bottom", holderWin, "bottom", barAnchorX, screenOffsetY)
	end

	if not WindowGetShowing(barsWin) then
		WindowSetShowing(barsWin, true)
	end
	if not wasVis then
		WindowSetShowing(holderWin, true)
	end
	-- BUG-125: Reset back to 7px before Pro hook so leaving a party or disabling Pro MP bar cleanly restores 1-row height
	if cache.barH and cache.barH > 7 then
		WindowSetDimensions(barsWin, OverheadText.BAR_OUTER_W, 7)
		WindowSetShowing(barsWin .. "MPTrack", false)
		WindowSetShowing(barsWin .. "MPFill",  false)
	end
	if OverheadText.DispatchHook then
		local isPartyMob = (group == "party") or (IsPartyMember and IsPartyMember(mobileId) == true) or false
		OverheadText.DispatchHook("OnUpdateStatusBars", mobileId, holderWin, group, isPartyMob)
	end
	-- BUG-125: Read actual post-hook bar height (7px standard vs 13px Pro PT HP+MP bar) so bottom-up stack never overlaps!
	local _, postDimH = WindowGetDimensions(barsWin)
	local actualBarH  = (postDimH and tonumber(postDimH) and tonumber(postDimH) > 0) and math.floor(tonumber(postDimH) + 0.5) or 7
	local heightChanged = (cache.barH ~= actualBarH)
	cache.barH = actualBarH
	if not wasVis or modeChanged or offsetChanged or heightChanged then
		OverheadText.UpdateOverheadAnchors(mobileId)
	end
end

local function CompactOverheadChatLines(mobileId)
	local cData = OverheadText.ChatData[mobileId]
	if not cData then return end

	cData.maxLife   = cData.maxLife   or {}
	cData.castSync  = cData.castSync  or {}
	cData.hasTarget = cData.hasTarget or {}

	local windowName = "OverheadTextWindow_" .. tostring(mobileId)
	local survivors  = {}

	for idx = 1, 3 do
		if cData.timePassed[idx] ~= nil then
			local lbl = windowName .. "Chat" .. idx
			local txt = (DoesWindowNameExist(lbl) and LabelGetText(lbl)) or L""
			if txt ~= L"" then
				local r, g, b = 240, 244, 250
				if DoesWindowNameExist(lbl) then
					local cr, cg, cb = LabelGetTextColor(lbl)
					r, g, b = cr or 240, cg or 244, cb or 250
				end
				table.insert(survivors, {
					text       = txt,
					r          = r,
					g          = g,
					b          = b,
					timePassed = cData.timePassed[idx],
					maxLife    = cData.maxLife[idx],
					castSync   = cData.castSync[idx],
					hasTarget  = cData.hasTarget[idx],
				})
			end
		end
	end

	for idx = 1, 3 do
		local lbl = windowName .. "Chat" .. idx
		local s   = survivors[idx]
		if s then
			cData.timePassed[idx] = s.timePassed
			cData.maxLife[idx]    = s.maxLife
			cData.castSync[idx]   = s.castSync
			cData.hasTarget[idx]  = s.hasTarget
			if DoesWindowNameExist(lbl) then
				FitCenteredLabel(lbl, s.text, 420, 32, 18, 16)
				LabelSetTextColor(lbl, s.r, s.g, s.b)
				WindowSetShowing(lbl, true)
			end
		else
			cData.timePassed[idx] = nil
			cData.maxLife[idx]    = nil
			cData.castSync[idx]   = nil
			cData.hasTarget[idx]  = nil
			if DoesWindowNameExist(lbl) then
				WindowSetShowing(lbl, false)
				LabelSetText(lbl, L"")
			end
		end
	end

	cData.numVisibleChat = #survivors
	if cData.numVisibleChat <= 0 then
		OverheadText.ActiveChatIds[mobileId] = nil
		-- BUG-346: Immediately release host window & state for non-mobile world objects once all chat lines expire
		if IsNonMobileWorldObject(mobileId) and OverheadText.CleanupMobile then
			OverheadText.CleanupMobile(mobileId, true)
		end
	end
end

local function HasCastSyncedChat(mobileId)
	local cData = OverheadText.ChatData[mobileId]
	if not cData or not cData.castSync then return false end
	return (cData.castSync[1] == true or cData.castSync[2] == true or cData.castSync[3] == true)
end

local function ShortenCastSyncedChat(mobileId, remainSec)
	local cData = OverheadText.ChatData[mobileId]
	if not cData or not cData.castSync then return end

	local expiredNow = false
	for idx = 1, 3 do
		if cData.castSync[idx] == true and cData.timePassed[idx] ~= nil then
			if remainSec <= 0 then
				cData.timePassed[idx] = nil
				cData.castSync[idx]   = nil
				expiredNow = true
			else
				local curElapsed   = cData.timePassed[idx] or 0
				local curMax       = cData.maxLife[idx]
				local targetExpire = curElapsed + remainSec
				if not curMax or curMax <= 0 or targetExpire < curMax then
					cData.maxLife[idx] = targetExpire
				end
				cData.hasTarget[idx] = false
			end
		end
	end
	if expiredNow then
		CompactOverheadChatLines(mobileId)
	end
end

-- BUG-045: Generic OverheadText lifecycle hook registry for extensions
OverheadText.Hooks = OverheadText.Hooks or {}
function OverheadText.RegisterHook(eventName, id, fn)
	if type(eventName) ~= "string" or eventName == "" or type(id) ~= "string" or id == "" or type(fn) ~= "function" then return end
	OverheadText.Hooks[eventName] = OverheadText.Hooks[eventName] or {}
	OverheadText.Hooks[eventName][id] = fn
end
function OverheadText.UnregisterHook(eventName, id)
	if OverheadText.Hooks[eventName] and type(id) == "string" then
		OverheadText.Hooks[eventName][id] = nil
	end
end
function OverheadText.DispatchHook(eventName, ...)
	local bucket = OverheadText.Hooks and OverheadText.Hooks[eventName]
	if not bucket then return end
	for _, fn in pairs(bucket) do
		pcall(fn, ...)
	end
end

function OverheadText.StartCastBar(mobileId, spellId, spellName, duration, spellColor, isNoTarget)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end

	-- If replacing an existing cast on the same mobile, clear any superseded cast-synced chant
	if OverheadText.ActiveCasts[mobileId] then
		ShortenCastSyncedChat(mobileId, 0)
	end

	local group = OverheadText.GetMobileGroup(mobileId)
	if group ~= "self" and group ~= "player" then
		return
	end

	-- BUG-125: Separate internal cast tracking (ActiveCasts + hooks) from visual cast gauge rendering
	local showBar = IsGroupCastBarVisible(group)

	-- [BUG-092] Cap concurrent non-self / non-current-target cast gauges to 8 in EM crowds
	local playerId = GetPlayerId()
	local curTgtId = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
	if showBar and mobileId ~= playerId and mobileId ~= curTgtId and not OverheadText.ActiveCasts[mobileId] then
		local otherVisCnt = 0
		for cid, c in pairs(OverheadText.ActiveCasts) do
			if cid ~= playerId and cid ~= curTgtId and c and c.showBar then
				otherVisCnt = otherVisCnt + 1
			end
		end
		if otherVisCnt >= (OverheadText.MAX_OTHER_CAST_BARS or 8) then
			showBar = false
		end
	end

	local dur = math.max(0.25, tonumber(duration) or 1.25)
	local col = spellColor or { r = 56, g = 189, b = 248 }
	local r   = math.min(255, math.max(45, tonumber(col.r) or 56))
	local g   = math.min(255, math.max(45, tonumber(col.g) or 189))
	local b   = math.min(255, math.max(45, tonumber(col.b) or 248))

	OverheadText.ActiveCasts[mobileId] = {
		spellId       = tonumber(spellId) or 0,
		name          = tostring(spellName or "Casting"),
		elapsed       = 0,
		duration      = dur,
		r             = r,
		g             = g,
		b             = b,
		hasTarget     = (isNoTarget ~= true),
		showBar       = showBar,
		state         = "casting",
		holdTimer     = 0,
		lastFillW     = -1,
	}

	local windowName = "OverheadTextWindow_" .. tostring(mobileId)
	local castWin    = windowName .. "Cast"
	if showBar then
		if not DoesWindowNameExist(windowName) then
			SystemData.DynamicWindowId = mobileId
			CreateWindowFromTemplate(windowName, "OverheadTextWindow", "Root")
			AttachHostForMobile(mobileId, windowName)
		end
		StyleOverheadSubWindows(mobileId, windowName)
		if DoesWindowNameExist(castWin) then
			WindowSetDimensions(castWin, OverheadText.CAST_OUTER_W, OverheadText.CAST_OUTER_H)
			WindowSetTintColor(castWin .. "Border", math.floor(r * 0.65), math.floor(g * 0.65), math.floor(b * 0.65))
			WindowSetTintColor(castWin .. "Fill", r, g, b)
			WindowSetAlpha(castWin .. "Fill", 0.92)
			WindowSetDimensions(castWin .. "Fill", 2, OverheadText.CAST_INNER_H)
			WindowSetShowing(castWin .. "Fill", true)
			if not WindowGetShowing(castWin) then
				WindowSetShowing(castWin, true)
				OverheadText.UpdateOverheadAnchors(mobileId)
			end
		end
	else
		if DoesWindowNameExist(castWin) and WindowGetShowing(castWin) then
			WindowSetShowing(castWin, false)
			OverheadText.UpdateOverheadAnchors(mobileId)
		end
	end

	if OverheadText.DispatchHook then
		OverheadText.DispatchHook("OnCastStarted", mobileId, tonumber(spellId) or 0, tostring(spellName or "Casting"), dur, group)
	end
end

function OverheadText.FizzleCastBar(mobileId)
	ShortenCastSyncedChat(mobileId, 0.42)

	local cast = OverheadText.ActiveCasts[mobileId]
	if not cast or cast.state == "fizzle" then return end

	cast.state     = "fizzle"
	cast.holdTimer = 0.42

	if cast.showBar then
		local castWin = "OverheadTextWindow_" .. tostring(mobileId) .. "Cast"
		if DoesWindowNameExist(castWin) then
			WindowSetTintColor(castWin .. "Border", 220, 48, 48)
			WindowSetTintColor(castWin .. "Fill",   220, 48, 48)
			WindowSetDimensions(castWin .. "Fill",  OverheadText.CAST_INNER_W, OverheadText.CAST_INNER_H)
			WindowSetShowing(castWin .. "Fill",     true)
		end
	end
end

function OverheadText.HideCastBar(mobileId)
	local prevCast = OverheadText.ActiveCasts[mobileId]
	OverheadText.ActiveCasts[mobileId] = nil
	ShortenCastSyncedChat(mobileId, 0)
	local castWin = "OverheadTextWindow_" .. tostring(mobileId) .. "Cast"
	if DoesWindowNameExist(castWin) and WindowGetShowing(castWin) then
		WindowSetShowing(castWin, false)
		OverheadText.UpdateOverheadAnchors(mobileId)
	end
	if prevCast and OverheadText.DispatchHook then
		local grp = OverheadText.GetMobileGroup and OverheadText.GetMobileGroup(mobileId) or "other"
		OverheadText.DispatchHook("OnCastEnded", mobileId, prevCast.spellId or 0, prevCast.name or "", prevCast.duration or 0, grp)
	end
end

function OverheadText.OnPlayerSpellRequest(spellId)
	spellId = tonumber(spellId) or 0
	if spellId <= 0 then return end

	EnsureSpellDictionary()
	OverheadText.LastRequestedSpell.id   = spellId
	OverheadText.LastRequestedSpell.time = NowTime()

	-- Wordless Bushido / Ninjitsu spells do not emit an overhead powerword;
	-- always start internal cast tracking (visual gauge renders only if IsGroupCastBarVisible("self") is true).
	local wl = WORDLESS_CAST_SPELLS[spellId]
	if wl then
		local playerId = GetPlayerId()
		if playerId > 0 then
			local dur = (SpellsInfo and SpellsInfo.GetSpellSpeed and SpellsInfo.GetSpellSpeed(spellId)) or 0.5
			OverheadText.StartCastBar(playerId, spellId, wl.name, dur, wl.color, wl.notarget)
		end
	end
end

----------------------------------------------------------------
-- 4. Event Registration, Self Provisioning & Lifecycle
----------------------------------------------------------------
function OverheadText.EnsureSelfWindow()
	local playerId = GetPlayerId()
	if playerId <= 0 then return end

	if OverheadText.LastKnownPlayerId ~= playerId then
		OverheadText.LastKnownPlayerId   = playerId
		OverheadText.GroupCache[playerId] = nil
		OverheadText.GroupFinal[playerId] = nil
		OverheadText.SelfCalibrated       = false
		OverheadText.SelfReattachDelta    = 99
	end

	local gs       = OverheadText.GroupSettings.self
	local selfCast = OverheadText.ActiveCasts[playerId]
	local needSelf = (gs.nameMode == 2) or (gs.statusMode > 0) or (selfCast ~= nil and selfCast.showBar == true)
	local winName  = "OverheadTextWindow_" .. tostring(playerId)

	if needSelf then
		-- Wait until the local player's 3D Mobile object actually exists in C++ scene
		if not IsSelfReadyInWorld(playerId) then
			local earlySlot = OverheadText.MobileNameSlot[playerId]
			if earlySlot and DoesWindowNameExist(earlySlot) and WindowGetShowing(earlySlot) then
				WindowSetShowing(earlySlot, false)
			end
			return
		end

		local createdNew = false
		if not DoesWindowNameExist(winName) then
			OverheadText.SelfCalibrated    = false
			OverheadText.SelfReattachDelta = 99
			OverheadText.SelfLastWx        = nil
			OverheadText.SelfLastWy        = nil
			SystemData.DynamicWindowId     = playerId
			CreateWindowFromTemplate(winName, "OverheadTextWindow", "Root")
			createdNew = true
		end
		if DoesWindowNameExist(winName) then
			local wasProjected = IsWindowProjectedFromOrigin(winName)
			if createdNew or not wasProjected then
				EnsureSelfHostAttached(playerId, winName)
			end

			local selfNameSlot = OverheadText.MobileNameSlot[playerId]
			if (gs.nameMode or 0) >= 2 then
				local nameBroken = createdNew
					or not selfNameSlot
					or not DoesWindowNameExist(selfNameSlot)
					or (wasProjected and not WindowGetShowing(selfNameSlot))
					or (LabelGetText(selfNameSlot) or L"") == L""
				if nameBroken then
					OverheadText.ApplyNamePolicy(playerId)
				end
			elseif selfNameSlot or (OverheadText.ChatData[playerId] and OverheadText.ChatData[playerId].showName) then
				OverheadText.ApplyNamePolicy(playerId)
			end

			OverheadText.UpdateStatusBars(playerId)
			local selfHolder = OverheadText.MobileBarSlot[playerId]
			if selfHolder and DoesWindowNameExist(selfHolder) then
				if selfHolder == OverheadText.SELF_BAR_HOLDER then
					SyncSelfBarHolderAnchor(playerId, selfHolder, false)
					if not WindowGetShowing(selfHolder) then
						WindowSetShowing(selfHolder, true)
					end
				elseif not IsWindowProjectedFromOrigin(selfHolder) then
					AttachHostForMobile(playerId, selfHolder)
					WindowSetShowing(selfHolder, true)
				end
			end
		end
	elseif DoesWindowNameExist(winName) then
		OverheadText.UpdateStatusBars(playerId)
		local cData = OverheadText.ChatData[playerId]
		if not cData or (cData.numVisibleChat or 0) <= 0 then
			OverheadText.HideName(playerId)
		end
	else
		ReleaseBarHolder(playerId)
	end
end

function OverheadText.InitializeEvents()
	OverheadText.IsShuttingDown = false
	EnsureSpellDictionary()
	OverheadText.LoadSavedPreferences()
	OverheadText.SyncEngineFlags()

	if not OverheadText.EventsInitialized then
		WindowRegisterEventHandler("Root", WindowData.MobileName.Event, "OverheadText.HandleMobileNameUpdate")
		WindowRegisterEventHandler("Root", SystemData.Events.SHOWNAMES_UPDATED, "OverheadText.HandleSettingsUpdate")
		WindowRegisterEventHandler("Root", SystemData.Events.SHOWNAMES_FLASH_TEMP, "OverheadText.HandleFlashTempNames")
		WindowRegisterEventHandler("Root", SystemData.Events.USER_SETTINGS_UPDATED, "OverheadText.UpdateSettings")

		if not DoesWindowNameExist(OverheadText.LISTENER_WIN) then
			pcall(CreateWindow, OverheadText.LISTENER_WIN, false)
		end
		if DoesWindowNameExist(OverheadText.LISTENER_WIN) then
			WindowSetShowing(OverheadText.LISTENER_WIN, false)
			if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Event then
				WindowRegisterEventHandler(OverheadText.LISTENER_WIN, WindowData.PlayerStatus.Event, "OverheadText.HandlePlayerStatusUpdate")
			end
			if WindowData and WindowData.MobileStatus and WindowData.MobileStatus.Event then
				WindowRegisterEventHandler(OverheadText.LISTENER_WIN, WindowData.MobileStatus.Event, "OverheadText.HandleMobileStatusUpdate")
			end
			if WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor.Event then
				WindowRegisterEventHandler(OverheadText.LISTENER_WIN, WindowData.HealthBarColor.Event, "OverheadText.HandleHealthBarColorUpdate")
			end
			if SystemData and SystemData.Events and SystemData.Events.TEXT_ARRIVED then
				WindowRegisterEventHandler(OverheadText.LISTENER_WIN, SystemData.Events.TEXT_ARRIVED, "OverheadText.HandleTextArrived")
			end
			if SystemData and SystemData.Events and SystemData.Events.VIEWPORT_CHANGED then
				WindowRegisterEventHandler(OverheadText.LISTENER_WIN, SystemData.Events.VIEWPORT_CHANGED, "OverheadText.UpdateSettings")
			end
		end

		OverheadText.EventsInitialized = true
	end

	OverheadText.UpdateSettings()
	OverheadText.EnsureSelfWindow()
end

local function GetEffectiveNameMode(mobileId)
	local group = OverheadText.GetMobileGroup(mobileId)
	if group == "self" then
		return OverheadText.GroupSettings.self.nameMode or 0
	elseif group == "player" or OverheadText.OtherPlayerPets[mobileId] == true then
		return OverheadText.GroupSettings.player.nameMode or 1
	else
		return OverheadText.GroupSettings.npc.nameMode or 1
	end
end

local function ArmNameFade(mobileId)
	OverheadText.FadeTimeId[mobileId] = OverheadText.AlphaStart
	OverheadText.TimePassed[mobileId] = 0
	if GetEffectiveNameMode(mobileId) == 1 then
		OverheadText.ActiveFadeIds[mobileId] = true
	else
		OverheadText.ActiveFadeIds[mobileId] = nil
	end
end

-- [BUG-090] Count currently fading other-player / other-player-pet names to cap crowd name bursts.
local function CountActiveCrowdPlayerFades()
	local cnt = 0
	local playerId = GetPlayerId()
	for mobId, _ in pairs(OverheadText.ActiveFadeIds) do
		if mobId ~= playerId then
			local grp = OverheadText.GroupCache[mobId]
			if grp == "player" or OverheadText.OtherPlayerPets[mobId] == true then
				cnt = cnt + 1
			end
		end
	end
	return cnt
end

function OverheadText.ApplyNamePolicy(mobileId, forceShow)
	local cData = OverheadText.ChatData[mobileId]
	if not cData then return end

	local group    = OverheadText.GetMobileGroup(mobileId)
	local otherPet = (OverheadText.OtherPlayerPets[mobileId] == true)
	local mode     = GetEffectiveNameMode(mobileId)
	if mode <= 0 then
		cData.showName  = false
		cData.tempFlash = nil
		OverheadText.HideName(mobileId)
		return
	end

	local playerId = GetPlayerId()
	local isOtherPlayerOrPet = (mobileId ~= playerId) and (group == "player" or otherPet)
	local isParty = (IsPartyMember and IsPartyMember(mobileId)) == true

	-- [BUG-090] Suppress approach (mode == 1) name storm on gate/teleport entry, dense crowds (>12), or recent fade (<20s)
	if mode == 1 and not forceShow and isOtherPlayerOrPet and not isParty then
		local alreadyFading = (cData.showName == true and OverheadText.ActiveFadeIds[mobileId] == true and OverheadText.MobileNameSlot[mobileId] ~= nil)
		if not alreadyFading then
			local now = NowTime()
			local lastSeen = OverheadText.LastSeenNameAt[mobileId]
			if lastSeen and (now - lastSeen) < (OverheadText.NAME_RESEEN_CD_SEC or 20.0) then
				cData.showName = false
				OverheadText.HideName(mobileId)
				return
			end
			if (now - (OverheadText.LastTeleportAt or -999)) < (OverheadText.TELEPORT_BURST_SEC or 2.5) then
				cData.showName = false
				OverheadText.HideName(mobileId)
				return
			end
			if CountActiveCrowdPlayerFades() >= (OverheadText.CROWD_FADE_CAP or 12) then
				cData.showName = false
				OverheadText.HideName(mobileId)
				return
			end
		end
	end

	-- [BUG-090] Deduplicate Initialize -> OnShown -> HandleMobileNameUpdate triple call when already active under same policy
	local wasShowing = (cData.showName == true)
	local prevRC     = OverheadText.NameRenderCache[mobileId]
	local samePolicy = wasShowing and (prevRC ~= nil) and (prevRC.group == group) and (prevRC.mode == mode) and (prevRC.otherPet == otherPet)
		and (OverheadText.MobileNameSlot[mobileId] ~= nil)

	cData.showName = true
	local hostWin  = "OverheadTextWindow_" .. tostring(mobileId)
	if mobileId == playerId and DoesWindowNameExist(hostWin) and not IsWindowProjectedFromOrigin(hostWin) then
		EnsureSelfHostAttached(playerId, hostWin)
	end
	OverheadText.UpdateName(mobileId)

	if not samePolicy or forceShow then
		local lbl = OverheadText.MobileNameSlot[mobileId]
		local hostVis
		if mobileId == playerId then
			hostVis = IsSelfHostProjected(playerId, hostWin)
		else
			hostVis = DoesWindowNameExist(hostWin) and WindowGetShowing(hostWin)
		end
		if lbl and DoesWindowNameExist(lbl) then
			WindowSetShowing(lbl, hostVis)
			WindowSetFontAlpha(lbl, 1.0)
		end
		ArmNameFade(mobileId)
		OverheadText.UpdateOverheadAnchors(mobileId)
	end
end

function OverheadText.RefreshAllLiveWindows()
	local gs = OverheadText.GroupSettings
	-- Re-validate mobile groups against full live packet data whenever settings change
	OverheadText.GroupFinal      = {}
	OverheadText.GroupCache      = {}
	OverheadText.OtherPlayerPets = {}
	OverheadText.NameRenderCache = {}
	OverheadText.LastSeenNameAt  = {}
	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		local group = OverheadText.GetMobileGroup(mobileId)
		local visCast = IsGroupCastBarVisible(group)
		local activeCast = OverheadText.ActiveCasts[mobileId]
		if activeCast then
			activeCast.showBar = visCast
		end
		if not visCast then
			local castWin = "OverheadTextWindow_" .. tostring(mobileId) .. "Cast"
			if DoesWindowNameExist(castWin) and WindowGetShowing(castWin) then
				WindowSetShowing(castWin, false)
			end
		end
		OverheadText.ApplyNamePolicy(mobileId, true)
		OverheadText.UpdateStatusBars(mobileId)
		OverheadText.UpdateOverheadAnchors(mobileId)
	end
end

function OverheadText.Initialize()
	if OverheadText.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return
	end
	local this     = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local mobileId = SystemData.DynamicWindowId
	if not this or not mobileId then return end

	local playerId   = GetPlayerId()
	local isWorldObj = (mobileId ~= playerId) and ((tonumber(mobileId) or 0) >= 0x40000000 or (IsMobile ~= nil and not IsMobile(mobileId)))

	WindowSetId(this, mobileId)
	OverheadText.ActiveIdList[mobileId] = true
	OverheadText.BarCache[mobileId]     = nil
	OverheadText.StyledWindows[mobileId] = nil
	OverheadText.ChatData[mobileId] = {
		numVisibleChat = 0,
		timePassed     = { [1] = nil, [2] = nil, [3] = nil },
		maxLife        = { [1] = nil, [2] = nil, [3] = nil },
		castSync       = { [1] = nil, [2] = nil, [3] = nil },
		hasTarget      = { [1] = nil, [2] = nil, [3] = nil },
		showName       = (not isWorldObj) and (GetEffectiveNameMode(mobileId) > 0),
		isWorldObject  = isWorldObj,
	}

	if not isWorldObj then
		RegisterWindowData(WindowData.MobileName.Type, mobileId)
	end

	WindowSetShowing(this .. "Name",  false)
	WindowSetShowing(this .. "Cast",  false)
	WindowSetShowing(this .. "Chat1", false)
	WindowSetShowing(this .. "Chat2", false)
	WindowSetShowing(this .. "Chat3", false)
	WindowSetScale(this, OverheadText.OverhedTextSize)
	WindowSetDimensions(this, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)

	if not isWorldObj and mobileId ~= playerId then
		OverheadText.PendingQuestCheckIds[mobileId] = true
	end

	StyleOverheadSubWindows(mobileId, this)
	if not isWorldObj then
		OverheadText.ApplyNamePolicy(mobileId)
		OverheadText.UpdateStatusBars(mobileId)
	end
end

function OverheadText.CleanupMobile(mobileId, destroyHostWindow)
	if OverheadText.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return
	end
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end

	-- Capture non-mobile classification before clearing ChatData
	local wasWorldObj = IsNonMobileWorldObject(mobileId)

	OverheadText.FadeTimeId[mobileId]           = nil
	OverheadText.TimePassed[mobileId]           = nil
	OverheadText.ActiveIdList[mobileId]         = nil
	OverheadText.ActiveChatIds[mobileId]        = nil
	OverheadText.ActiveFadeIds[mobileId]        = nil
	OverheadText.ActiveCasts[mobileId]          = nil
	OverheadText.PendingQuestCheckIds[mobileId] = nil
	OverheadText.ChatData[mobileId]             = nil
	OverheadText.LastSeeName[mobileId]          = nil
	OverheadText.NameParsed[mobileId]           = nil
	OverheadText.BarCache[mobileId]             = nil
	OverheadText.StyledWindows[mobileId]        = nil
	OverheadText.GroupCache[mobileId]           = nil
	OverheadText.GroupFinal[mobileId]           = nil
	OverheadText.OtherPlayerPets[mobileId]      = nil
	OverheadText.PropsChecked[mobileId]         = nil
	OverheadText.NameAnchorCache[mobileId]      = nil
	OverheadText.NameRenderCache[mobileId]      = nil
	CleanupPendingPropsCheck(mobileId)
	if OverheadText.DispatchHook then
		OverheadText.DispatchHook("OnCleanupMobile", mobileId)
	end

	if OverheadText.mouseOverId == mobileId then
		OverheadText.NameOnMouseOverEnd()
	end

	local hostWin = "OverheadTextWindow_" .. tostring(mobileId)
	pcall(DetachWindowFromWorldObject, mobileId, hostWin)
	OverheadText.SelfRootWins[hostWin]    = nil
	OverheadText.SelfAnchorCache[hostWin] = nil
	ReleaseBarHolder(mobileId)
	ReleaseNameSlot(mobileId)

	local qWin = "QuestMarker_" .. tostring(mobileId)
	if DoesWindowNameExist(qWin) then
		pcall(DetachWindowFromWorldObject, mobileId, qWin)
		DestroyWindow(qWin)
	end
	OverheadText.QuestMarkers[mobileId] = nil
	if OverheadText._LastStatName then
		OverheadText._LastStatName[mobileId] = nil
	end
	if OverheadText.ShapeshifterTag then
		OverheadText.ShapeshifterTag[mobileId] = nil
	end

	if not wasWorldObj then
		ReleaseMobileStatusSubscription(mobileId)

		local playerId        = GetPlayerId()
		local currentTargetId = (TargetWindow and TargetWindow.TargetId) or (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId) or 0
		local inUse = (mobileId == playerId)
			or (mobileId == currentTargetId)
			or (MobileHealthBar and ((MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[mobileId] == true) or (MobileHealthBar.HasWindow and MobileHealthBar.HasWindow(mobileId))))
			or (PartyHealthBar and ((PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobileId)) or (PartyHealthBar.HasWindowById and PartyHealthBar.HasWindowById(mobileId))))
			or (MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId))
		if not inUse then
			if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileNameToGC then
				Artemis.DataStore.HandOffMobileNameToGC(mobileId, true)
			elseif WindowData and WindowData.MobileName and WindowData.MobileName.Type then
				pcall(UnregisterWindowData, WindowData.MobileName.Type, mobileId)
			end
		elseif Artemis and Artemis.DataStore and Artemis.DataStore.RecordMobileMeta and WindowData and WindowData.MobileName then
			Artemis.DataStore.RecordMobileMeta(mobileId, WindowData.MobileName[mobileId])
		end

		if DamageWindow and DamageWindow.DamageArray and not inUse then
			DamageWindow.DamageArray[mobileId] = nil
		end
	end

	if destroyHostWindow and DoesWindowNameExist(hostWin) then
		DestroyWindow(hostWin)
	end
end

function OverheadText.SweepOffScreenMobiles()
	if OverheadText.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return
	end
	local playerId = GetPlayerId()
	local toClean = {}
	for mobId, _ in pairs(OverheadText.ActiveIdList) do
		if mobId ~= playerId then
			local onScreen = (Artemis and Artemis.DataStore and Artemis.DataStore.IsMobileOnScreen and Artemis.DataStore.IsMobileOnScreen(mobId)) or false
			if not onScreen then
				-- BUG-346: Non-mobile world objects (chests, doors, signs, traps) always return
				-- IsMobileOnScreen == false even while on screen. Preserve them while their
				-- overhead chat lines are active; CompactOverheadChatLines cleans them up on expiry.
				local keepWorldObjChat = false
				if IsNonMobileWorldObject(mobId) and OverheadText.ActiveChatIds[mobId] == true then
					local cData = OverheadText.ChatData[mobId]
					if cData and (tonumber(cData.numVisibleChat) or 0) > 0 then
						keepWorldObjChat = true
					end
				end
				if not keepWorldObjChat then
					toClean[mobId] = true
				end
			end
		end
	end
	for mobId, _ in pairs(OverheadText.RegisteredStatusIds) do
		if mobId ~= playerId and not toClean[mobId] then
			local onScreen = (Artemis and Artemis.DataStore and Artemis.DataStore.IsMobileOnScreen and Artemis.DataStore.IsMobileOnScreen(mobId)) or false
			if not onScreen then
				toClean[mobId] = true
			end
		end
	end
	for mobId, _ in pairs(toClean) do
		OverheadText.CleanupMobile(mobId, true)
	end
	-- R-01-102: Prune off-screen GroupCache/GroupFinal entries during high-density EM events (50+ players)
	if OverheadText.GroupCache then
		for mobId, _ in pairs(OverheadText.GroupCache) do
			if mobId ~= playerId and not OverheadText.ActiveIdList[mobId] then
				local onScreen = (Artemis and Artemis.DataStore and Artemis.DataStore.IsMobileOnScreen and Artemis.DataStore.IsMobileOnScreen(mobId)) or false
				if not onScreen then
					OverheadText.GroupCache[mobId] = nil
					if OverheadText.GroupFinal then OverheadText.GroupFinal[mobId] = nil end
					if OverheadText.OtherPlayerPets then OverheadText.OtherPlayerPets[mobId] = nil end
					if OverheadText._LastStatName then OverheadText._LastStatName[mobId] = nil end
					if OverheadText.ShapeshifterTag then OverheadText.ShapeshifterTag[mobId] = nil end
				end
			end
		end
	end
	-- [BUG-090] Prune expired LastSeenNameAt entries (> 30s) so table stays bounded
	if OverheadText.LastSeenNameAt then
		local now = NowTime()
		for mobId, ts in pairs(OverheadText.LastSeenNameAt) do
			if (now - (tonumber(ts) or 0)) > 30.0 then
				OverheadText.LastSeenNameAt[mobId] = nil
			end
		end
	end
end

-- Called from Core/Boot.lua:Interface.Shutdown() BEFORE C++ destroys Root and child windows.
-- Detaches all world-object attachments while all sibling pool windows are still 100% valid,
-- then marks OverheadText.IsShuttingDown = true so C++ OnShutdown callbacks are instant no-ops!
function OverheadText.PrepareForShutdown()
	OverheadText.IsShuttingDown = true
	OverheadText._LastStatName = {}
	OverheadText.ShapeshifterTag = {}
	if OverheadText.SELF_ROOT_HOST and DoesWindowNameExist(OverheadText.SELF_ROOT_HOST) then
		pcall(WindowClearAnchors, OverheadText.SELF_ROOT_HOST)
	end
	if OverheadText.SELF_BAR_HOLDER and DoesWindowNameExist(OverheadText.SELF_BAR_HOLDER) then
		pcall(WindowSetShowing, OverheadText.SELF_BAR_HOLDER, false)
		pcall(WindowClearAnchors, OverheadText.SELF_BAR_HOLDER)
	end
	if SelfHead and SelfHead.PrepareForShutdown then
		pcall(SelfHead.PrepareForShutdown)
	end
	if DetachWindowFromWorldObject then
		for mobId, _ in pairs(OverheadText.ActiveIdList) do
			local hostWin = "OverheadTextWindow_" .. tostring(mobId)
			pcall(DetachWindowFromWorldObject, mobId, hostWin)
			local qWin = "QuestMarker_" .. tostring(mobId)
			pcall(DetachWindowFromWorldObject, mobId, qWin)
		end
		for mobId, holderWin in pairs(OverheadText.MobileBarSlot) do
			if holderWin and holderWin ~= OverheadText.SELF_BAR_HOLDER then
				pcall(DetachWindowFromWorldObject, mobId, holderWin)
			end
		end
		if OverheadText.ActiveChatIds then
			for mobId, _ in pairs(OverheadText.ActiveChatIds) do
				local hostWin = "OverheadTextWindow_" .. tostring(mobId)
				pcall(DetachWindowFromWorldObject, mobId, hostWin)
			end
		end
	end
	for _, nameSlot in pairs(OverheadText.MobileNameSlot) do
		if nameSlot and DoesWindowNameExist(nameSlot) then
			pcall(WindowClearAnchors, nameSlot)
		end
	end
	if UnregisterWindowData and WindowData then
		for mobId, _ in pairs(OverheadText.RegisteredStatusIds) do
			if WindowData.MobileStatus and WindowData.MobileStatus.Type then
				pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mobId)
			end
			if WindowData.HealthBarColor and WindowData.HealthBarColor.Type then
				pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, mobId)
			end
		end
		for mobId, _ in pairs(OverheadText.PendingPropsIds) do
			if WindowData.ItemProperties and WindowData.ItemProperties.Type then
				pcall(UnregisterWindowData, WindowData.ItemProperties.Type, mobId)
			end
		end
	end
	OverheadText.ActiveIdList         = {}
	OverheadText.ActiveChatIds        = {}
	OverheadText.ActiveFadeIds        = {}
	OverheadText.ActiveCasts          = {}
	OverheadText.PendingQuestCheckIds = {}
	OverheadText.PendingPropsIds      = {}
	OverheadText.OplQueue             = {}
	OverheadText.OplQueueLookup       = {}
	OverheadText.OplQueueHead         = 1
	OverheadText.OplQueueTail         = 0
	OverheadText.LastSeenNameAt       = {}
	OverheadText.NameRenderCache      = {}
	OverheadText.OtherPlayerPets      = {}
	OverheadText.RegisteredStatusIds  = {}
	OverheadText.MobileBarSlot        = {}
	OverheadText.BarSlotOwner         = {}
	OverheadText.MobileNameSlot       = {}
	OverheadText.NameSlotOwner        = {}
	OverheadText.FreeBarSlots         = {}
	OverheadText.FreeNameSlots        = {}
	OverheadText.AllocatedBarCount    = 0
	OverheadText.AllocatedNameCount   = 0
end

function OverheadText.Shutdown()
	if OverheadText.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return
	end
	local this     = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local mobileId = this and WindowGetId(this) or nil
	if not mobileId then return end
	OverheadText.CleanupMobile(mobileId, false)
end

function OverheadText.HandleMobileNameUpdate()
	local id = WindowData and WindowData.UpdateInstanceId
	if id and Artemis and Artemis.DataStore and Artemis.DataStore.RecordMobileMeta and WindowData and WindowData.MobileName then
		Artemis.DataStore.RecordMobileMeta(id, WindowData.MobileName[id])
	end
	local prevGroup = id and OverheadText.GroupCache[id] or nil
	if id and prevGroup == "player" and not (IsPartyMember and IsPartyMember(id))
		and not (TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[id] == true) then
		OverheadText.GroupFinal[id] = nil
	end
	if not id or not OverheadText.ActiveIdList[id] then return end
	local newGroup = OverheadText.GetMobileGroup(id)
	local forceShow = false
	if prevGroup ~= newGroup then
		OverheadText.ActiveFadeIds[id] = nil
		OverheadText.LastSeenNameAt[id] = nil
		local cData = OverheadText.ChatData[id]
		if cData then
			cData.tempFlash = nil
		end
		if GetEffectiveNameMode(id) == 2 then
			forceShow = true
		end
	end
	OverheadText.ApplyNamePolicy(id, forceShow)
	OverheadText.UpdateStatusBars(id)
end

function OverheadText.HandlePlayerStatusUpdate()
	local playerId = GetPlayerId()
	if playerId <= 0 then return end
	if OverheadText.LastKnownPlayerId ~= playerId or not OverheadText.ActiveIdList[playerId] then
		OverheadText.EnsureSelfWindow()
	else
		local hostWin = "OverheadTextWindow_" .. tostring(playerId)
		if DoesWindowNameExist(hostWin) and not IsWindowProjectedFromOrigin(hostWin) then
			OverheadText.EnsureSelfWindow()
		else
			OverheadText.UpdateStatusBars(playerId)
		end
	end
end

function OverheadText.HandleMobileStatusUpdate()
	local id = WindowData and WindowData.UpdateInstanceId
	if not id then return end
	local mStat = WindowData.MobileStatus and WindowData.MobileStatus[id]
	if mStat then
		if Artemis and Artemis.DataStore and Artemis.DataStore.RecordMobileMeta then
			Artemis.DataStore.RecordMobileMeta(id, mStat)
		end
		local nData = WindowData.MobileName and WindowData.MobileName[id]
		if nData then
			if (not nData.MobName or nData.MobName == L"") and mStat.MobName and mStat.MobName ~= L"" then
				nData.MobName = mStat.MobName
			end
			if (tonumber(nData.Notoriety) or 0) <= 0 and (tonumber(mStat.Notoriety) or 0) > 0 then
				nData.Notoriety = mStat.Notoriety
			end
		end
	end
	if mStat and mStat.MyPet == true and OverheadText.OtherPlayerPets[id] then
		OverheadText.OtherPlayerPets[id] = nil
		OverheadText.GroupFinal[id] = nil
	end
	-- [BUG-092 / BUG-577] Do NOT invalidate GroupFinal on every HP packet; record _LastStatName only for tracked mobiles
	local statNameChanged = false
	if (OverheadText.ActiveIdList[id] or OverheadText.GroupCache[id] == "player")
		and mStat and mStat.MobName and mStat.MobName ~= L"" then
		OverheadText._LastStatName = OverheadText._LastStatName or {}
		if OverheadText._LastStatName[id] ~= mStat.MobName then
			OverheadText._LastStatName[id] = mStat.MobName
			statNameChanged = true
		end
	end
	if (statNameChanged or OverheadText.PropsChecked[id] == nil)
		and OverheadText.GroupCache[id] == "player"
		and not (IsPartyMember and IsPartyMember(id))
		and not (TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[id] == true) then
		OverheadText.GroupFinal[id] = nil
	end
	if not OverheadText.ActiveIdList[id] then return end

	local prevGroup    = OverheadText.GroupCache[id]
	local prevOtherPet = (OverheadText.OtherPlayerPets[id] == true)
	local newGroup     = OverheadText.GetMobileGroup(id)
	local newOtherPet  = (OverheadText.OtherPlayerPets[id] == true)
	local cData        = OverheadText.ChatData[id]
	local mode         = GetEffectiveNameMode(id)

	if newGroup ~= prevGroup
		or newOtherPet ~= prevOtherPet
		or (mode == 2 and (not cData or not cData.showName or OverheadText.ActiveFadeIds[id] ~= nil or not OverheadText.MobileNameSlot[id]))
		or (mode <= 0 and cData and cData.showName) then
		OverheadText.ApplyNamePolicy(id)
	elseif cData and cData.showName then
		OverheadText.UpdateName(id)
	end
	OverheadText.UpdateStatusBars(id)
end

function OverheadText.HandleHealthBarColorUpdate()
	local id = WindowData and WindowData.UpdateInstanceId
	if not id or not OverheadText.ActiveIdList[id] then return end
	local cData = OverheadText.ChatData[id]
	if cData and cData.showName then
		OverheadText.UpdateName(id)
	end
	OverheadText.UpdateStatusBars(id)
end

function OverheadText.HandleTextArrived()
	if not SystemData then return end
	-- BUG-414: Forward system text BEFORE cast-active early return so post-cast cure/heal messages unstick VisualStateId
	if Artemis and Artemis.DataStore and Artemis.DataStore.OnSystemTextArrived then
		pcall(Artemis.DataStore.OnSystemTextArrived, SystemData.TextID, SystemData.Text, SystemData.TextSourceID)
	end
	local playerId = GetPlayerId()
	if playerId <= 0 or (not OverheadText.ActiveCasts[playerId] and not HasCastSyncedChat(playerId)) then return end

	if SystemData.TextSourceID == -1 or SystemData.TextSourceID == playerId then
		local tid = tonumber(SystemData.TextID) or 0
		if FIZZLE_TIDS[tid] then
			OverheadText.FizzleCastBar(playerId)
			return
		end
		if SystemData.Text then
			local txt = string.lower(WStringToString(SystemData.Text) or "")
			if string.find(txt, "fizzle", 1, true)
				or string.find(txt, "disturbed", 1, true)
				or string.find(txt, "insufficient mana", 1, true)
				or string.find(txt, "more reagents", 1, true) then
				OverheadText.FizzleCastBar(playerId)
			end
		end
	end
end

function OverheadText.HandleSettingsUpdate()
	OverheadText.RefreshAllLiveWindows()
end

function OverheadText.HandleFlashTempNames()
	local playerId = GetPlayerId()
	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		if mobileId ~= playerId then
			local cData = OverheadText.ChatData[mobileId]
			if cData then
				local effMode = GetEffectiveNameMode(mobileId)
				cData.showName  = true
				cData.tempFlash = (effMode ~= 2) and true or nil
				OverheadText.UpdateName(mobileId)
				local lbl     = OverheadText.MobileNameSlot[mobileId]
				local hostWin = "OverheadTextWindow_" .. tostring(mobileId)
				local hostVis = DoesWindowNameExist(hostWin) and WindowGetShowing(hostWin)
				if lbl and DoesWindowNameExist(lbl) then
					WindowSetShowing(lbl, hostVis)
					WindowSetFontAlpha(lbl, 1.0)
				end
				OverheadText.FadeTimeId[mobileId]    = OverheadText.AlphaStart
				OverheadText.TimePassed[mobileId]    = 0
				OverheadText.ActiveFadeIds[mobileId] = (effMode ~= 2) and true or nil
				OverheadText.UpdateOverheadAnchors(mobileId)
			end
		end
	end
end

function OverheadText.UpdateSettings()
	local userSetting = SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.OverheadChatFadeDelay
	if userSetting == 1 then
		OverheadText.OverheadAlive = 5
	elseif userSetting == 2 then
		OverheadText.OverheadAlive = 10
	elseif userSetting == 3 then
		OverheadText.OverheadAlive = 30
	elseif userSetting == 4 then
		OverheadText.OverheadAlive = 60
	elseif userSetting == 5 then
		OverheadText.OverheadAlive = 300
	elseif userSetting == 6 then
		OverheadText.OverheadAlive = 0
	else
		OverheadText.OverheadAlive = 8
	end

	-- Recalibrate Self viewport X center whenever resolution / game-window viewport / UI scale updates
	OverheadText.SelfCalibrated = false
	OverheadText.SelfLastWx     = nil
	OverheadText.SelfLastWy     = nil
end

----------------------------------------------------------------
-- 5. Quest Giver Detection & Shapeshifter Name Tagging
----------------------------------------------------------------
local function CheckQuestMarkerOnce(mobileId, data)
	OverheadText.PendingQuestCheckIds[mobileId] = nil
	if OverheadText.QuestMarkers[mobileId] ~= nil then
		return
	end
	if mobileId == GetPlayerId() or not data or not NameColor or not NameColor.Notoriety then
		OverheadText.QuestMarkers[mobileId] = -1
		return
	end
	local noto = ResolveMobileNotoriety(mobileId)
	if noto ~= NameColor.Notoriety.INVULNERABLE and noto ~= NameColor.Notoriety.INNOCENT then
		OverheadText.QuestMarkers[mobileId] = -1
		return
	end
	-- [BUG-090] Exclude players, guild-tagged players, and other players' pets before issuing ItemProperties OPL checks!
	if noto ~= NameColor.Notoriety.INVULNERABLE then
		if (IsPartyMember and IsPartyMember(mobileId))
			or (TargetWindow and TargetWindow.KnownPlayers and TargetWindow.KnownPlayers[mobileId] == true)
			or OverheadText.OtherPlayerPets[mobileId] == true
			or OverheadText.GetMobileGroup(mobileId) == "player" then
			OverheadText.QuestMarkers[mobileId] = -1
			return
		end
		if data.MobName and data.MobName ~= L"" then
			local nmStr = (Artemis and Artemis.S and Artemis.S(data.MobName)) or WStringToString(data.MobName) or ""
			if string.find(nmStr, "%[[%w%-%.%!]+%]") then
				OverheadText.QuestMarkers[mobileId] = -1
				return
			end
		end
	end
	local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobileId)) or 99
	if dist < 0 or dist > 20 then
		return
	end

	local isQuestGiver = (IsOldQuestGiver and IsOldQuestGiver(mobileId)) == true
	if not isQuestGiver and ItemProperties and ItemProperties.GetObjectPropertiesTid and ItemPropertiesInfo and ItemPropertiesInfo.QuestGiverTid then
		local props = ItemProperties.GetObjectPropertiesTid(mobileId, 2, "Overhead Text - Quest Marker")
		if type(props) == "table" then
			for _, tid in pairs(props) do
				if ItemPropertiesInfo.QuestGiverTid[tid] then
					isQuestGiver = true
					break
				end
			end
		end
	end

	if isQuestGiver then
		local qWin = "QuestMarker_" .. mobileId
		if not DoesWindowNameExist(qWin) then
			pcall(CreateWindowFromTemplate, qWin, "QuestMarker", "Root")
			if DoesWindowNameExist(qWin) then
				AttachWindowToWorldObject(mobileId, qWin)
			end
		end
		OverheadText.QuestMarkers[mobileId] = qWin
	else
		OverheadText.QuestMarkers[mobileId] = -1
	end
end

local SHAPESHIFTER_NAMES = {
	{ pattern = L"Changeling", suffix = L" (Changeling)" },
	{ pattern = L"Irk",        suffix = L" (Irk)" },
	{ pattern = L"Guile",      suffix = L" (Guile)" },
	{ pattern = L"Spite",      suffix = L" (Spite)" },
	{ pattern = L"Travesty",   suffix = L" (Travesty)" },
}

function OverheadText.ChangelingNameCheck(data, windowName, mobileId, skipLabelSet)
	if not mobileId or not data or not data.MobName then return end
	local labelName = (windowName == "TargetWindow") and "TargetWindowName" or OverheadText.GetNameLabelWindow(mobileId)
	local sfind     = wstring.find
	local curText   = (DoesWindowNameExist(labelName) and LabelGetText(labelName)) or L""

	if windowName ~= "TargetWindow" and not OverheadText.ShapeshifterTag[mobileId] then
		for _, entry in ipairs(SHAPESHIFTER_NAMES) do
			if sfind(curText, entry.pattern) or sfind(data.MobName, entry.pattern) then
				OverheadText.ShapeshifterTag[mobileId] = entry
				break
			end
		end
	end

	local tagEntry = OverheadText.ShapeshifterTag[mobileId]
	if tagEntry and not sfind(data.MobName, tagEntry.pattern) then
		data.MobName = data.MobName .. tagEntry.suffix
		if WindowData and WindowData.CurrentTarget and mobileId == WindowData.CurrentTarget.TargetId and TargetWindow and TargetWindow.UpdateTarget then
			pcall(TargetWindow.UpdateTarget)
		end
	end

	local display = data.MobName
	if mobileId == GetPlayerId() and Artemis and Artemis.ResolvePlayerStreamerAlias then
		display = Artemis.ResolvePlayerStreamerAlias(display, mobileId)
	elseif Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.Resolve then
		local mnrScope = (windowName == "TargetWindow") and "targethud" or "overhead"
		display = Artemis.MonsterNameReplacer.Resolve(display, mobileId, mnrScope, false)
	end
	if sfind(wstring.sub(display, 3), L" The ") then
		display = wstring.gsub(display, L" The ", L"\nThe ", 1)
	end
	if not skipLabelSet and DoesWindowNameExist(labelName) then
		if windowName == "TargetWindow" then
			LabelSetText(labelName, display)
		else
			FitCenteredLabel(labelName, display, 420, 24, 18, 6)
		end
	end
	return display
end

function OverheadText.UpdateName(mobileId)
	local cData = OverheadText.ChatData[mobileId]
	if not cData then
		return
	end

	local windowName = "OverheadTextWindow_" .. mobileId
	if not DoesWindowNameExist(windowName) then
		return
	end

	local playerId = GetPlayerId()
	local data     = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] or nil
	local mStat    = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] or nil

	if cData.showName == false then
		ReleaseNameSlot(mobileId)
		WindowSetScale(windowName, OverheadText.OverhedTextSize)
		WindowSetDimensions(windowName, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
		OverheadText.UpdateOverheadAnchors(mobileId)
		return
	end

	local rawMobName = (data and data.MobName ~= nil and data.MobName ~= L"") and data.MobName
		or (mStat and mStat.MobName ~= nil and mStat.MobName ~= L"" and mStat.MobName)
		or nil

	if rawMobName then
		if data and (data.MobName == nil or data.MobName == L"") then
			data.MobName = rawMobName
		end
		CheckQuestMarkerOnce(mobileId, data)

		local labelName = AcquireNameSlot(mobileId)
		if not labelName then
			labelName = windowName .. "Name"
		end

		local shouldShow
		if mobileId == playerId then
			shouldShow = IsSelfHostProjected(playerId, windowName)
		else
			shouldShow = WindowGetShowing(windowName)
		end
		local effNameScale = GetEffectiveNameScale()
		local notoIdx      = ResolveMobileNotoriety(mobileId)
		local display      = (data and OverheadText.ChangelingNameCheck(data, windowName, mobileId, true)) or rawMobName
		-- BUG-207: When data exists, ChangelingNameCheck already ran ResolvePlayerStreamerAlias (avoid double-resolution!)
		if not data and mobileId == playerId and Artemis and Artemis.ResolvePlayerStreamerAlias then
			display = Artemis.ResolvePlayerStreamerAlias(display, mobileId)
		elseif not data and Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.Resolve then
			display = Artemis.MonsterNameReplacer.Resolve(display, mobileId, "overhead", false)
		end

		local grpNow   = OverheadText.GroupCache[mobileId] or OverheadText.GetMobileGroup(mobileId)
		local modeNow  = GetEffectiveNameMode(mobileId)
		local oPetNow  = (OverheadText.OtherPlayerPets[mobileId] == true)
		local rc       = OverheadText.NameRenderCache[mobileId]
		if rc and rc.labelName == labelName and DoesWindowNameExist(labelName)
			and rc.display == display and rc.notoIdx == notoIdx and rc.effScale == effNameScale
			and rc.group == grpNow and rc.mode == modeNow and rc.otherPet == oPetNow
		then
			-- [BUG-090] Skip redundant FitCenteredLabel (3x LabelSetText + 2x Dimensions + 4x Color) when unchanged
			if WindowGetShowing(labelName) ~= shouldShow then
				WindowSetShowing(labelName, shouldShow)
			end
			OverheadText.NameParsed[mobileId] = true
			return
		end

		WindowSetScale(labelName, effNameScale)
		WindowSetShowing(labelName, shouldShow)
		WindowSetFontAlpha(labelName, OverheadText.FadeTimeId[mobileId] or 1.0)

		local nr, ng, nb   = ResolveNameColorRGB(mobileId, notoIdx)
		ApplyLabelColorGuaranteed(labelName, nr, ng, nb)

		local _, nameH = FitCenteredLabel(labelName, display, 420, 24, 18, 6)
		ApplyLabelColorGuaranteed(labelName, nr, ng, nb)

		OverheadText.NameRenderCache[mobileId] = {
			labelName = labelName,
			display   = display,
			notoIdx   = notoIdx,
			effScale  = effNameScale,
			group     = grpNow,
			mode      = modeNow,
			otherPet  = oPetNow,
		}

		local nCache = OverheadText.NameAnchorCache[mobileId]
		if not nCache then
			nCache = {}
			OverheadText.NameAnchorCache[mobileId] = nCache
		end
		nCache.nameH    = nameH
		nCache.effScale = effNameScale

		WindowSetScale(windowName, OverheadText.OverhedTextSize)
		WindowSetDimensions(windowName, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)

		OverheadText.NameParsed[mobileId] = true
		OverheadText.UpdateOverheadAnchors(mobileId)
	elseif mobileId ~= playerId and not OverheadText.ActiveChatIds[mobileId] and Artemis and Artemis.DataStore and Artemis.DataStore.IsMobileOnScreen and not Artemis.DataStore.IsMobileOnScreen(mobileId) then
		OverheadText.CleanupMobile(mobileId, true)
	end
end

----------------------------------------------------------------
-- 6. Per-Frame Delta-Time Update (Active-Set Only!)
----------------------------------------------------------------
function OverheadText.Update(timePassed)
	if OverheadText.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return
	end
	local dt = tonumber(timePassed) or 0
	if dt <= 0 then return end

	-- 0. Lightweight 0.5s Self Overhead Window keep-alive + Self viewport X auto-centering
	OverheadText.SelfCheckDelta = OverheadText.SelfCheckDelta + dt
	if OverheadText.SelfCheckDelta >= 0.5 then
		OverheadText.SelfCheckDelta = 0
		OverheadText.EnsureSelfWindow()
	end
	RefreshSelfAutoCenterDx(dt)

	-- 1. Active Spell Cast Progress Bars ("詠唱中ゲージ" for Self & Other Players)
	local curTargetCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
	local targetJustAppeared = (curTargetCursor and not OverheadText.PrevTargetCursor)
	OverheadText.PrevTargetCursor = curTargetCursor

	local playerId = GetPlayerId()
	if targetJustAppeared and playerId > 0 and not OverheadText.ActiveCasts[playerId] and HasCastSyncedChat(playerId) then
		local sc = OverheadText.ChatData[playerId]
		if sc and sc.hasTarget then
			for idx = 1, 3 do
				if sc.castSync[idx] == true and sc.hasTarget[idx] == true and (sc.timePassed[idx] or 0) >= 0.12 then
					ShortenCastSyncedChat(playerId, 0.16)
					break
				end
			end
		end
	end

	local curTgtId = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
	for mobileId, cast in pairs(OverheadText.ActiveCasts) do
		local windowName = "OverheadTextWindow_" .. tostring(mobileId)
		local castWin    = windowName .. "Cast"
		local hasVisBar  = (cast.showBar == true) and DoesWindowNameExist(castWin)
		if mobileId == playerId and IsPlayerDead and IsPlayerDead() then
			OverheadText.HideCastBar(mobileId)
		elseif cast.state == "casting" then
			cast.elapsed = cast.elapsed + dt

			-- On Self, if target cursor pops up after >= 0.12s for a targeted spell, snap to complete!
			if mobileId == playerId and targetJustAppeared and cast.hasTarget and cast.elapsed >= 0.12 then
				cast.elapsed = cast.duration
			end

			if cast.elapsed >= cast.duration then
				cast.state     = "done"
				cast.holdTimer = 0.16
				-- BUG-175: Notify EQ shockwave immediately on cast completion without waiting 0.16s holdTimer
				if mobileId == playerId and cast.spellId == 57 and Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OnMageryCastEnded then
					pcall(Artemis.FieldEffect.OnMageryCastEnded, mobileId, 57)
				end
				if hasVisBar then
					WindowSetTintColor(castWin .. "Border", 52, 211, 153)
					WindowSetTintColor(castWin .. "Fill",   34, 197, 94)
					WindowSetDimensions(castWin .. "Fill",  OverheadText.CAST_INNER_W, OverheadText.CAST_INNER_H)
				end
			elseif hasVisBar then
				-- [BUG-092] Throttle visual updates for non-self/non-target cast bars to 10Hz (0.10s)
				local isPriorityCast = (mobileId == playerId or mobileId == curTgtId)
				local allowVisual = isPriorityCast
				if not isPriorityCast then
					cast.visAccum = (cast.visAccum or 0) + dt
					if cast.visAccum >= 0.10 then
						cast.visAccum = 0
						allowVisual = true
					end
				end
				if allowVisual then
					local ratio = math.max(0.02, math.min(1.0, cast.elapsed / cast.duration))
					local fillW = math.max(2, math.floor(OverheadText.CAST_INNER_W * ratio + 0.5))
					if fillW ~= cast.lastFillW then
						cast.lastFillW = fillW
						WindowSetDimensions(castWin .. "Fill", fillW, OverheadText.CAST_INNER_H)
					end
				end
			end
		else
			cast.holdTimer = (cast.holdTimer or 0) - dt
			if cast.holdTimer <= 0 then
				OverheadText.HideCastBar(mobileId)
			end
		end
	end

	-- 2. Throttled 2.0s QuestMarker distance check, off-screen zombie cleanup & pending inspection
	OverheadText.QuestMarkerDelta = OverheadText.QuestMarkerDelta + dt
	if OverheadText.QuestMarkerDelta >= 2.0 then
		OverheadText.QuestMarkerDelta = 0
		OverheadText.SweepOffScreenMobiles()

		for mobileId, markerVal in pairs(OverheadText.QuestMarkers) do
			if markerVal ~= -1 then
				local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobileId)) or -1
				if dist > 20 or dist < 0 then
					local qWin = "QuestMarker_" .. mobileId
					if DoesWindowNameExist(qWin) then
						DetachWindowFromWorldObject(mobileId, qWin)
						DestroyWindow(qWin)
					end
					OverheadText.QuestMarkers[mobileId] = nil
	if OverheadText._LastStatName then
		OverheadText._LastStatName[mobileId] = nil
	end
	if OverheadText.ShapeshifterTag then
		OverheadText.ShapeshifterTag[mobileId] = nil
	end
					if OverheadText.ActiveIdList[mobileId] then
						OverheadText.PendingQuestCheckIds[mobileId] = true
					end
				end
			end
		end

		local qBudget = 4
		for mobileId, _ in pairs(OverheadText.PendingQuestCheckIds) do
			if not OverheadText.ActiveIdList[mobileId] then
				OverheadText.PendingQuestCheckIds[mobileId] = nil
			else
				local data = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
				if data then
					CheckQuestMarkerOnce(mobileId, data)
					qBudget = qBudget - 1
					if qBudget <= 0 then
						break
					end
				end
			end
		end
	end

	-- 2b. [BUG-090] Throttled 0.25s rate-limited ItemProperties queue drain (max 4 registrations/tick) & async check
	local hasQueuedOpl = ((OverheadText.OplQueueTail or 0) >= (OverheadText.OplQueueHead or 1))
	if hasQueuedOpl or next(OverheadText.PendingPropsIds) ~= nil then
		OverheadText.PropsCheckDelta = (OverheadText.PropsCheckDelta or 0) + dt
		if OverheadText.PropsCheckDelta >= 0.25 then
			OverheadText.PropsCheckDelta = 0
			local now = NowTime()

			-- Drain up to OPL_TICK_BUDGET (4) queued mobiles per 0.25s tick
			local regBudget = OverheadText.OPL_TICK_BUDGET or 4
			while regBudget > 0 and (OverheadText.OplQueueHead or 1) <= (OverheadText.OplQueueTail or 0) do
				local head = OverheadText.OplQueueHead
				local mobId = OverheadText.OplQueue[head]
				OverheadText.OplQueue[head] = nil
				OverheadText.OplQueueHead = head + 1
				if mobId then
					OverheadText.OplQueueLookup[mobId] = nil
					if OverheadText.ActiveIdList[mobId] and OverheadText.PropsChecked[mobId] == nil and not OverheadText.PendingPropsIds[mobId] then
						local prevGroup    = OverheadText.GroupCache[mobId]
						local prevOtherPet = (OverheadText.OtherPlayerPets[mobId] == true)
						local arrived, _   = InspectMobilePropsForNPC(mobId, true)
						regBudget = regBudget - 1
						if arrived then
							OverheadText.GroupFinal[mobId] = nil
							local newGroup    = OverheadText.GetMobileGroup(mobId)
							local newOtherPet = (OverheadText.OtherPlayerPets[mobId] == true)
							if newGroup ~= prevGroup or newOtherPet ~= prevOtherPet then
								if newGroup == "npc" then
									OverheadText.HideCastBar(mobId)
								end
								OverheadText.ApplyNamePolicy(mobId)
								OverheadText.UpdateStatusBars(mobId)
								OverheadText.UpdateOverheadAnchors(mobId)
							end
						end
					end
				end
			end
			if (OverheadText.OplQueueHead or 1) > (OverheadText.OplQueueTail or 0) then
				OverheadText.OplQueue     = {}
				OverheadText.OplQueueHead = 1
				OverheadText.OplQueueTail = 0
			end

			-- Check already-registered PendingPropsIds (reads only arrived cache; never re-registers!)
			for mobileId, reqTime in pairs(OverheadText.PendingPropsIds) do
				if not OverheadText.ActiveIdList[mobileId] then
					CleanupPendingPropsCheck(mobileId)
				else
					local prevGroup    = OverheadText.GroupCache[mobileId]
					local prevOtherPet = (OverheadText.OtherPlayerPets[mobileId] == true)
					local arrived, _   = InspectMobilePropsForNPC(mobileId, false)
					if arrived then
						OverheadText.GroupFinal[mobileId] = nil
						local newGroup    = OverheadText.GetMobileGroup(mobileId)
						local newOtherPet = (OverheadText.OtherPlayerPets[mobileId] == true)
						if newGroup ~= prevGroup or newOtherPet ~= prevOtherPet then
							if newGroup == "npc" then
								OverheadText.HideCastBar(mobileId)
							end
							OverheadText.ApplyNamePolicy(mobileId)
							OverheadText.UpdateStatusBars(mobileId)
							OverheadText.UpdateOverheadAnchors(mobileId)
						end
					elseif (now - (tonumber(reqTime) or now)) >= 2.0 then
						CleanupPendingPropsCheck(mobileId)
						OverheadText.PropsChecked[mobileId] = "timeout"
						OverheadText.GroupFinal[mobileId]   = nil
						local newGroup    = OverheadText.GetMobileGroup(mobileId)
						local newOtherPet = (OverheadText.OtherPlayerPets[mobileId] == true)
						OverheadText.GroupFinal[mobileId]   = true
						if newGroup ~= prevGroup or newOtherPet ~= prevOtherPet or GetEffectiveNameMode(mobileId) == 2 then
							if newGroup == "npc" then
								OverheadText.HideCastBar(mobileId)
							end
							OverheadText.ApplyNamePolicy(mobileId)
							OverheadText.UpdateStatusBars(mobileId)
							OverheadText.UpdateOverheadAnchors(mobileId)
						end
					end
				end
			end
		end
	end

	-- 3. Active Overhead Chat & Spell Chant Expiration (per-line lifetime + clean compaction!)
	for mobileId, _ in pairs(OverheadText.ActiveChatIds) do
		local cData = OverheadText.ChatData[mobileId]
		if not cData or cData.numVisibleChat <= 0 then
			OverheadText.ActiveChatIds[mobileId] = nil
		else
			local expiredAny = false
			local maxLifeTbl = cData.maxLife
			for idx = 1, 3 do
				local elapsed = cData.timePassed[idx]
				if elapsed ~= nil then
					elapsed = elapsed + dt
					local limit = (maxLifeTbl and maxLifeTbl[idx] ~= nil) and maxLifeTbl[idx] or OverheadText.OverheadAlive
					if limit > 0 and elapsed >= limit then
						cData.timePassed[idx] = nil
						expiredAny = true
					else
						cData.timePassed[idx] = elapsed
					end
				end
			end
			if expiredAny then
				CompactOverheadChatLines(mobileId)
			end
		end
	end

	-- 4. Per-Mobile Frame-Rate Independent Name Fade (iterates ONLY mobiles with nameMode == 1 or tempFlash!)
	for mobileId, _ in pairs(OverheadText.ActiveFadeIds) do
		local alpha       = OverheadText.FadeTimeId[mobileId]
		local cData       = OverheadText.ChatData[mobileId]
		local isTempFlash = (cData and cData.tempFlash == true)
		local effMode     = GetEffectiveNameMode(mobileId)
		if alpha == nil or not OverheadText.ActiveIdList[mobileId] or (effMode ~= 1 and not isTempFlash) then
			OverheadText.ActiveFadeIds[mobileId] = nil
			if isTempFlash and effMode <= 0 then
				cData.tempFlash = nil
				cData.showName  = false
				OverheadText.HideName(mobileId)
			end
		else
			local t = (OverheadText.TimePassed[mobileId] or 0) + dt
			OverheadText.TimePassed[mobileId] = t
			if t > OverheadText.FadeStartTime then
				alpha = alpha - (dt * OverheadText.FadeSpeedPerSec)
				OverheadText.FadeTimeId[mobileId] = alpha
				if alpha <= 0.02 then
					if cData then
						cData.tempFlash = nil
						cData.showName  = false
					end
					if effMode == 1 then
						OverheadText.LastSeenNameAt[mobileId] = NowTime()
					end
					OverheadText.HideName(mobileId)
				else
					local lbl = OverheadText.MobileNameSlot[mobileId]
					if lbl and DoesWindowNameExist(lbl) then
						WindowSetFontAlpha(lbl, alpha)
					end
				end
			end
		end
	end
end

function OverheadText.ShowName(mobileId)
	local cData = OverheadText.ChatData[mobileId]
	if not cData or GetEffectiveNameMode(mobileId) <= 0 then
		OverheadText.HideName(mobileId)
		return
	end
	cData.showName = true
	local playerId   = GetPlayerId()
	local windowName = "OverheadTextWindow_" .. mobileId
	if mobileId == playerId and DoesWindowNameExist(windowName) and not IsWindowProjectedFromOrigin(windowName) then
		EnsureSelfHostAttached(playerId, windowName)
	end
	OverheadText.UpdateName(mobileId)
	ArmNameFade(mobileId)
	local hostVis
	if mobileId == playerId then
		hostVis = IsSelfHostProjected(playerId, windowName)
	else
		hostVis = DoesWindowNameExist(windowName) and WindowGetShowing(windowName)
	end
	local lbl = OverheadText.MobileNameSlot[mobileId]
	if lbl and DoesWindowNameExist(lbl) then
		WindowSetShowing(lbl, hostVis)
		WindowSetFontAlpha(lbl, 1.0)
	end
	OverheadText.UpdateOverheadAnchors(mobileId)
end

function OverheadText.HideName(mobileId)
	OverheadText.FadeTimeId[mobileId]      = nil
	OverheadText.TimePassed[mobileId]      = nil
	OverheadText.ActiveFadeIds[mobileId]   = nil
	OverheadText.NameRenderCache[mobileId] = nil

	ReleaseNameSlot(mobileId)
	OverheadText.UpdateOverheadAnchors(mobileId)
end

-- BUG-125 / BUG-126 / BUG-127: Pure bottom-up zero-overlap compact stack layout calculator (2px tight gaps, 7px slim cast bar)
-- Note: OverheadNameSlot_N is parented to "Root" (scale = rootScale), whereas barsWin/castWin/chat1
-- are parented to holderWin/windowName (scale = hostScale). UOSA ProcessAnchors multiplies each
-- window's anchor offset by its PARENT's scale, so nameAnchorY MUST convert via (hostScale / rootScale)!
function OverheadText.ComputeStackLayout(baseY, hostScale, effNameScale, barsVisible, barH, nameVisible, nameH, castVisible, rootScaleOpt)
	local hScale = math.max(0.1, tonumber(hostScale) or 1.0)
	local rScale = math.max(0.1, tonumber(rootScaleOpt) or 1.0)
	local nScale = math.max(0.1, tonumber(effNameScale) or hScale)
	local cursorY = math.floor((tonumber(baseY) or 44) + 0.5)

	local barY = cursorY
	if barsVisible then
		local bh = (tonumber(barH) and tonumber(barH) > 0) and math.floor(tonumber(barH) + 0.5) or 7
		cursorY = cursorY - bh - 2
	end

	-- Convert hostScale-local cursorY into Root-parented anchor coordinates so physical bottom == cursorY * hostScale
	local nameAnchorY = math.floor(cursorY * (hScale / rScale) + 0.5)
	if nameVisible then
		local nh = (tonumber(nameH) and tonumber(nameH) > 0) and tonumber(nameH) or 20
		local nameHInHost = math.floor(nh * (nScale / hScale) + 0.5)
		cursorY = cursorY - nameHInHost - 2
	end

	local castY = cursorY
	if castVisible then
		local ch = (tonumber(OverheadText.CAST_OUTER_H) and tonumber(OverheadText.CAST_OUTER_H) > 0) and math.floor(tonumber(OverheadText.CAST_OUTER_H) + 0.5) or 7
		cursorY = cursorY - ch - 2
	end

	local chat1Y = cursorY
	return barY, nameAnchorY, castY, chat1Y
end

function OverheadText.UpdateOverheadAnchors(mobileId)
	local windowName = "OverheadTextWindow_" .. mobileId
	if not DoesWindowNameExist(windowName) then return end

	local holderWin = OverheadText.MobileBarSlot[mobileId]
	local nameSlot  = OverheadText.MobileNameSlot[mobileId]
	local castWin   = windowName .. "Cast"
	local chat1     = windowName .. "Chat1"
	local chat2     = windowName .. "Chat2"
	local chat3     = windowName .. "Chat3"

	local playerId = GetPlayerId()
	if WindowSetHandleInput and nameSlot and DoesWindowNameExist(nameSlot) then
		WindowSetHandleInput(nameSlot, (mobileId ~= playerId) and OverheadText.clickableNames)
	end
	WindowSetScale(windowName, OverheadText.OverhedTextSize)
	WindowSetDimensions(windowName, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
	StyleOverheadSubWindows(mobileId, windowName)

	local cData       = OverheadText.ChatData[mobileId]
	local barsVisible = (holderWin ~= nil and DoesWindowNameExist(holderWin) and WindowGetShowing(holderWin))
	local nameVisible = (nameSlot ~= nil and DoesWindowNameExist(nameSlot) and WindowGetShowing(nameSlot) and cData and cData.showName == true)
	local castVisible = DoesWindowNameExist(castWin) and WindowGetShowing(castWin)

	local screenDx    = GetEffectiveMobileScreenDx(mobileId)
	local hostScale   = (WindowGetScale and tonumber(WindowGetScale(windowName))) or OverheadText.OverhedTextSize or 1.0
	local hostAnchorX = screenDx / math.max(0.1, hostScale)
	local baseY       = GetEffectiveBaseScreenY(mobileId, hostScale)

	local barH = 7
	local barsWin = holderWin and (holderWin .. "Bars") or nil
	if barsVisible then
		local bCache = OverheadText.BarCache[mobileId]
		local curScale = OverheadText.OverhedTextSize
		if not bCache or bCache.appliedScale ~= curScale or bCache.appliedW ~= OverheadText.HOST_WIN_W or bCache.appliedH ~= OverheadText.HOST_WIN_H then
			WindowSetScale(holderWin, curScale)
			WindowSetDimensions(holderWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
			if bCache then
				bCache.appliedScale = curScale
				bCache.appliedW     = OverheadText.HOST_WIN_W
				bCache.appliedH     = OverheadText.HOST_WIN_H
			end
		end
		StyleBarHolder(holderWin)
		if barsWin and DoesWindowNameExist(barsWin) then
			local _, dimH = WindowGetDimensions(barsWin)
			if dimH and tonumber(dimH) and tonumber(dimH) > 0 then
				barH = math.floor(tonumber(dimH) + 0.5)
			elseif bCache and bCache.barH and bCache.barH > 0 then
				barH = bCache.barH
			end
			if bCache then
				bCache.barH = barH
			end
		end
	end

	local effNameScale = GetEffectiveNameScale()
	local nCache       = OverheadText.NameAnchorCache[mobileId]
	if nameSlot and DoesWindowNameExist(nameSlot) then
		if not nCache then
			nCache = {}
			OverheadText.NameAnchorCache[mobileId] = nCache
		end
		local curNameScale = (WindowGetScale and tonumber(WindowGetScale(nameSlot))) or 1.0
		if math.abs(curNameScale - effNameScale) > 0.001 or nCache.effScale ~= effNameScale then
			WindowSetScale(nameSlot, effNameScale)
			RefitExistingNameLabel(mobileId, nameSlot)
		end
	end
	local nameH = (nCache and nCache.nameH) or 20

	-- BUG-125 / BUG-126: Single unified bottom-up stack with Root-parent scale compensation
	local rootScale = GetRootScale()
	local barY, nameAnchorY, castY, chat1Y = OverheadText.ComputeStackLayout(
		baseY, hostScale, effNameScale, barsVisible, barH, nameVisible, nameH, castVisible, rootScale
	)

	-- [BUG-474] Determine the single canonical anchorTarget FIRST so selfHolder, barsWin, nameSlot,
	-- castWin, and chat1..3 ALWAYS share the exact same host (ArtemisSelfOverheadHost or OverheadTextWindow_<pid>).
	local playerId = GetPlayerId()
	local isSelfMobile = (playerId > 0 and mobileId == playerId)
	local anchorTarget = windowName
	if isSelfMobile then
		anchorTarget = ResolveSelfAnchorTarget(mobileId) or windowName
	end

	local holderReanchored = false
	if barsVisible and holderWin == OverheadText.SELF_BAR_HOLDER then
		holderReanchored = SyncSelfBarHolderAnchor(mobileId, holderWin, false)
	end

	if barsVisible and barsWin and DoesWindowNameExist(barsWin) then
		local cache = OverheadText.BarCache[mobileId]
		local holderScale = (WindowGetScale and tonumber(WindowGetScale(holderWin))) or hostScale
		if not cache or holderReanchored or cache.offsetY ~= barY or cache.screenDx ~= screenDx or cache.holderScale ~= holderScale or cache.anchorTarget ~= anchorTarget then
			local barAnchorX  = screenDx / math.max(0.1, holderScale)
			WindowClearAnchors(barsWin)
			WindowAddAnchor(barsWin, "bottom", holderWin, "bottom", barAnchorX, barY)
			if cache then
				cache.offsetY      = barY
				cache.screenDx     = screenDx
				cache.holderScale  = holderScale
				cache.anchorTarget = anchorTarget
			end
		end
	end

	if nameSlot and DoesWindowNameExist(nameSlot) then
		local anchorChanged = (nCache.offsetY ~= nameAnchorY) or (nCache.effScale ~= effNameScale) or (nCache.rootScale ~= rootScale) or (nCache.screenDx ~= screenDx) or (nCache.anchorTarget ~= anchorTarget)
		if anchorChanged then
			local nameAnchorX   = screenDx / math.max(0.1, rootScale)
			nCache.offsetY      = nameAnchorY
			nCache.effScale     = effNameScale
			nCache.rootScale    = rootScale
			nCache.screenDx     = screenDx
			nCache.anchorTarget = anchorTarget
			WindowClearAnchors(nameSlot)
			WindowAddAnchor(nameSlot, "bottom", anchorTarget, "bottom", nameAnchorX, nameAnchorY)
		end
	end

	if castVisible then
		WindowClearAnchors(castWin)
		WindowAddAnchor(castWin, "bottom", anchorTarget, "bottom", hostAnchorX, castY)
	end

	if DoesWindowNameExist(chat1) and WindowGetShowing(chat1) then
		WindowClearAnchors(chat1)
		WindowAddAnchor(chat1, "bottom", anchorTarget, "bottom", hostAnchorX, chat1Y)
	end
	if DoesWindowNameExist(chat2) and WindowGetShowing(chat2) then
		WindowClearAnchors(chat2)
		WindowAddAnchor(chat2, "top", chat1, "bottom", 0, -1)
	end
	if DoesWindowNameExist(chat3) and WindowGetShowing(chat3) then
		WindowClearAnchors(chat3)
		WindowAddAnchor(chat3, "top", chat2, "bottom", 0, -1)
	end
end

function OverheadText.OnShown()
	local this     = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local mobileId = this and WindowGetId(this) or nil
	if not mobileId then return end

	OverheadText.ApplyNamePolicy(mobileId)
	OverheadText.UpdateStatusBars(mobileId)
end

function OverheadText.OnHidden()
	local this     = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local mobileId = this and WindowGetId(this) or nil
	if not mobileId then return end

	local playerId = GetPlayerId()
	if mobileId == playerId then
		OverheadText.SelfCalibrated    = false
		OverheadText.SelfReattachDelta = 99
	end

	local nameSlot = OverheadText.MobileNameSlot[mobileId]
	if nameSlot and DoesWindowNameExist(nameSlot) and WindowGetShowing(nameSlot) then
		WindowSetShowing(nameSlot, false)
	end
end

----------------------------------------------------------------
-- 7. Mouse Interactions on Overhead Mobile Name
----------------------------------------------------------------
-- [BUG-610] Detect whether UOSA's 3D scene picker is actively focusing a 3D world object
-- (even when a prior UI SetActiveItem wrote WorldObject=false and C++ only updated CurrentHover).
local function IsActiveWorldHover(ip)
	if not ip then return false end
	if ip.WorldObject == true or ip.WorldObject == 1 then
		return true
	end
	if ItemProperties then
		if ItemProperties._IsWorldHoverTooltip == true then
			return true
		end
		if ItemProperties._WorldHoverItemData ~= nil and ItemProperties.CurrentItemData == ItemProperties._WorldHoverItemData then
			return true
		end
		if ItemProperties.GetCurrentWindow and ItemProperties.GetCurrentWindow() == nil then
			return true
		end
	end
	return false
end

-- [BUG-469 / BUG-610] Resolve click target for overhead name label: prioritize any 3D world object (mobile OR 3D item
-- such as City Stone / Chest / Door / Moongate) focused behind the label before falling back to labelId.
local function ResolveNameEventTarget()
	local this = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local labelId = 0
	if this then
		labelId = tonumber(WindowGetId(this)) or 0
		if labelId == 0 then
			local parent = WindowGetParent(this)
			labelId = (parent and tonumber(WindowGetId(parent))) or 0
		end
	end

	-- Priority 1: If UOSA's C++ 3D scene picker (0x00524ab6 -> 0x004c5bf0) is actively
	-- focusing a 3D world object (mobile OR 3D item) behind this background-layer name label,
	-- and it is not the player themselves, prioritize that 3D world object!
	local ip = WindowData and WindowData.ItemProperties
	if IsActiveWorldHover(ip) then
		local worldHover = tonumber(ip.CurrentHover) or 0
		local playerId   = GetPlayerId()
		if worldHover > 0 and worldHover ~= labelId and worldHover ~= playerId then
			local isWorldMob = (IsMobile ~= nil) and (IsMobile(worldHover) == true)
			return worldHover, this, (not isWorldMob)
		end
	end

	return labelId, this, false
end

function OverheadText.NameOnLClick()
	if OverheadText.clickableNames == false then return end
	local targetId = ResolveNameEventTarget()
	if not targetId or targetId == 0 then return end

	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		HandleSingleLeftClkTarget(targetId)
		return
	end

	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE and IsMobile and IsMobile(targetId) then
		HandleSingleLeftClkTarget(targetId)
		if HealthBarManager and HealthBarManager.OnBeginDragHealthBar then
			HealthBarManager.OnBeginDragHealthBar(targetId)
		end
	end
end

function OverheadText.OnLButtonUp()
	if OverheadText.clickableNames == false then return end
	local targetId = ResolveNameEventTarget()
	if not targetId or targetId == 0 then return end

	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		DragSlotDropObjectToObject(targetId)
	end
end

function OverheadText.NameOnDblClick()
	if OverheadText.clickableNames == false then return end
	local targetId = ResolveNameEventTarget()
	if targetId and targetId ~= 0 then
		UserActionUseItem(targetId, false)
	end
end

function OverheadText.NameOnRClick()
	if OverheadText.clickableNames == false then return end
	local targetId = ResolveNameEventTarget()
	if targetId and targetId ~= 0 then
		if not SystemData.DragItem or SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE then
			RequestContextMenu(targetId)
		end
	end
end

function OverheadText.NameOnMouseOver()
	if OverheadText.clickableNames == false then return end
	local this = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not this or not ItemProperties then return end
	local mobileId = tonumber(WindowGetId(this)) or 0
	if mobileId == 0 then
		local parent = WindowGetParent(this)
		mobileId = (parent and tonumber(WindowGetId(parent))) or 0
	end
	if mobileId <= 0 then return end

	-- [BUG-610] Preserve active 3D world object hover (e.g. City Stone / Chest behind neighboring NPC name label)
	local ip = WindowData and WindowData.ItemProperties
	if IsActiveWorldHover(ip) then
		local worldHover = tonumber(ip.CurrentHover) or 0
		local playerId   = GetPlayerId()
		if worldHover > 0 and worldHover ~= mobileId and worldHover ~= playerId then
			return
		end
	end

	ItemProperties.SetActiveItem({
		windowName = this,
		itemId     = mobileId,
		itemType   = WindowData.ItemProperties.TYPE_ITEM,
	})
	OverheadText.mouseOverId = mobileId
	if Artemis and Artemis.HoverTarget and Artemis.HoverTarget.SetUiHoverMobile then
		Artemis.HoverTarget.SetUiHoverMobile(mobileId)
	end
end

function OverheadText.NameOnMouseOverEnd()
	local prevMob = OverheadText.mouseOverId
	if Artemis and Artemis.HoverTarget and Artemis.HoverTarget.ClearUiHoverMobile then
		Artemis.HoverTarget.ClearUiHoverMobile(prevMob)
	end
	-- [BUG-610] Do not wipe an active 3D world object tooltip (e.g. City Stone) when leaving an adjacent NPC label
	local ip = WindowData and WindowData.ItemProperties
	local preserveWorld = IsActiveWorldHover(ip) and (tonumber(ip and ip.CurrentHover) or 0) > 0
	if (not preserveWorld) and ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	OverheadText.mouseOverId = 0
end

----------------------------------------------------------------
-- 8. Overhead Chat, Emote, Spell Mantra & Cast Bar Trigger
----------------------------------------------------------------
function OverheadText.ShowOverheadText()
	if not SystemData or SystemData.TextSourceID == -1 or not SystemData.Text then
		return
	end

	local channelId = SystemData.TextChannelID or 2
	if not OverheadText.GetsOverhead[channelId] then
		return
	end

	EnsureSpellDictionary()

	local rawWText   = SystemData.Text
	local senderText = WStringToString(rawWText) or ""

	if OverheadText.FilterPoisonSpam then
		local find = string.find
		if find(senderText, " looks ill.*")
			or find(senderText, " looks extremely ill. *")
			or find(senderText, " stumbles around in confusion and pain. *")
			or find(senderText, " is wracked with extreme pain. *")
			or find(senderText, " begins to spasm uncontrollably. *")
			or find(senderText, " seems resistant to the poison *")
			or senderText == "* The poison seems to have no effect. *" then
			return
		end
	end

	local sourceId = SystemData.TextSourceID
	local playerId = GetPlayerId()
	local group    = OverheadText.GetMobileGroup(sourceId)
	local groupCfg = OverheadText.GroupSettings[group] or OverheadText.GroupSettings.npc

	local trimmed = string.gsub(senderText, "^%s*(.-)%s*$", "%1")
	local spell   = (SpellsInfo and SpellsInfo.SpellsData) and (SpellsInfo.SpellsData[senderText] or SpellsInfo.SpellsData[trimmed]) or nil
	-- BUG-125: Guard against name==nil ability registrations (e.g. "Confidence") spoken in regular chat
	local isSpell = (spell ~= nil and spell.name ~= nil and spell.name ~= "")

	-- Detect overhead *fizzles* emote on casting mobiles
	if not isSpell and (OverheadText.ActiveCasts[sourceId] or (Artemis and Artemis.OneOnReferee)) then
		local lowTxt = string.lower(trimmed)
		if string.find(lowTxt, "fizzle", 1, true) then
			if OverheadText.ActiveCasts[sourceId] then
				OverheadText.FizzleCastBar(sourceId)
			end
			if Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OnFizzle then
				pcall(Artemis.OneOnReferee.OnFizzle, sourceId)
			end
		end
	end

	-- Resolve spell cast duration & trigger internal Cast Tracking (+ visual gauge when enabled)
	local spellCastDur      = 1.25
	local spellHasTarget    = false
	local resolvedSpellName = isSpell and tostring(spell.name) or nil
	if isSpell then
		local resolvedSpellForReferee = spell
		if group == "self" then
			local reqId         = spell.id
			local resolvedEntry = spell
			if OverheadText.LastRequestedSpell.id > 0 and (NowTime() - OverheadText.LastRequestedSpell.time) <= 1.5 then
				reqId = OverheadText.LastRequestedSpell.id
				if SpellByIdCache and SpellByIdCache[reqId] then
					resolvedEntry = SpellByIdCache[reqId]
				end
			end
			resolvedSpellForReferee = resolvedEntry or spell
			if resolvedEntry and resolvedEntry.name and resolvedEntry.name ~= "" then
				resolvedSpellName = tostring(resolvedEntry.name)
			end
			spellCastDur   = (SpellsInfo and SpellsInfo.GetSpellSpeed and SpellsInfo.GetSpellSpeed(reqId)) or 1.25
			if reqId == 57 then
				-- BUG-166 / BUG-175: Earthquake synced to real server impact timing (base 3.45s -> FC2 = 2.95s)
				local fc = math.min(2, math.max(0, tonumber(WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus["FasterCasting"]) or 0))
				spellCastDur = 3.45 - (fc * 0.25)
			end
			spellHasTarget = (resolvedEntry.notarget ~= true)
			-- BUG-044 Layer 2: Lock camera zoom probe for scroll / runebook / atlas / macro self-casts
			if Artemis and Artemis.Camera and Artemis.Camera.LockZoomForAnimation then
				local lockDur = math.max(1.6, math.min(5.2, (tonumber(spellCastDur) or 1.25) + 0.90))
				pcall(Artemis.Camera.LockZoomForAnimation, lockDur, true)
			end
			-- BUG-125: Always start internal cast tracking so PvPStarter, zoom lock, SPM guard & cast-sync chat stay intact
			OverheadText.StartCastBar(sourceId, reqId, resolvedSpellName or spell.name, spellCastDur, resolvedEntry.color or spell.color, resolvedEntry.notarget == true)
		elseif group == "player" then
			spellCastDur = GetEstimatedOtherPlayerSpellSpeed(spell.id)
			OverheadText.StartCastBar(sourceId, spell.id, spell.name, spellCastDur, spell.color, true)
		else
			spellCastDur = GetEstimatedOtherPlayerSpellSpeed(spell.id)
		end
		if Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OnOverheadText then
			pcall(Artemis.OneOnReferee.OnOverheadText, sourceId, trimmed, resolvedSpellForReferee, spellCastDur)
		end
	end
	if OverheadText.DispatchHook and SystemData and SystemData.Text then
		OverheadText.DispatchHook("OnTextArrived", tonumber(SystemData.TextID) or 0, sourceId, SystemData.Text)
	end

	-- BUG-185: Self overhead "*evades*" text ON/OFF control (runs AFTER DispatchHook so katana parry VFX ALWAYS fires!)
	local isSelfEvades = (sourceId == playerId and trimmed and string.lower(trimmed) == "*evades*")
	if isSelfEvades then
		local feSet = Artemis and Artemis.FieldEffect and Artemis.FieldEffect.Settings
		if feSet and feSet.evasionShowEvadesText == false then
			return
		end
	end

	-- Per-Group Filtering for Spell Chant vs Regular Chat
	if isSpell then
		if (tonumber(groupCfg.spellMode) or 2) <= 0 then
			return
		end
	elseif not isSelfEvades then
		if not groupCfg.chat then
			return
		end
	end

	-- BUG-125: 4-mode spell formatting (0=Hidden, 1=Show Chant, 3=Show Spell Name [no brackets], 2=Show Both)
	local displayWText = rawWText
	if isSpell then
		local spMode = tonumber(groupCfg.spellMode) or 2
		if spMode == 3 and resolvedSpellName and resolvedSpellName ~= "" then
			displayWText = W(resolvedSpellName)
		elseif spMode == 2 and resolvedSpellName and resolvedSpellName ~= "" and not string.find(senderText, "%[", 1, true) then
			displayWText = rawWText .. W(" [" .. resolvedSpellName .. "]")
		end
	end

	local isWorldObj = IsNonMobileWorldObject(sourceId)
	local windowName = "OverheadTextWindow_" .. sourceId
	if not DoesWindowNameExist(windowName) then
		SystemData.DynamicWindowId = sourceId
		CreateWindowFromTemplate(windowName, "OverheadTextWindow", "Root")
		AttachHostForMobile(sourceId, windowName)
		WindowSetScale(windowName, OverheadText.OverhedTextSize)
		WindowSetDimensions(windowName, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
		if not isWorldObj then
			OverheadText.ApplyNamePolicy(sourceId)
			OverheadText.UpdateStatusBars(sourceId)
		end
	end

	if not OverheadText.ChatData[sourceId] then
		OverheadText.ActiveIdList[sourceId] = true
		OverheadText.ChatData[sourceId] = {
			numVisibleChat = 0,
			timePassed     = { [1] = nil, [2] = nil, [3] = nil },
			maxLife        = { [1] = nil, [2] = nil, [3] = nil },
			castSync       = { [1] = nil, [2] = nil, [3] = nil },
			hasTarget      = { [1] = nil, [2] = nil, [3] = nil },
			showName       = (not isWorldObj) and (GetEffectiveNameMode(sourceId) > 0),
			isWorldObject  = isWorldObj,
		}
	end

	-- Re-attach if C++ temporarily detached/hid player/object overhead window across Login/Recall/Gate/Teleport
	if not WindowGetShowing(windowName) or (sourceId == playerId and not IsWindowProjectedFromOrigin(windowName)) then
		AttachHostForMobile(sourceId, windowName)
		WindowSetShowing(windowName, true)
	end
	WindowSetScale(windowName, OverheadText.OverhedTextSize)
	WindowSetDimensions(windowName, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
	local srcHolder = OverheadText.MobileBarSlot[sourceId]
	if srcHolder and DoesWindowNameExist(srcHolder) then
		if srcHolder == OverheadText.SELF_BAR_HOLDER then
			SyncSelfBarHolderAnchor(sourceId, srcHolder, false)
			if not WindowGetShowing(srcHolder) then
				WindowSetShowing(srcHolder, true)
			end
		elseif not WindowGetShowing(srcHolder) or (sourceId == playerId and not IsWindowProjectedFromOrigin(srcHolder)) then
			AttachHostForMobile(sourceId, srcHolder)
			WindowSetShowing(srcHolder, true)
		end
	end
	local srcNameSlot = OverheadText.MobileNameSlot[sourceId]
	if srcNameSlot and DoesWindowNameExist(srcNameSlot)
		and OverheadText.ChatData[sourceId] and OverheadText.ChatData[sourceId].showName
		and not WindowGetShowing(srcNameSlot) then
		local canShowName = (sourceId == playerId) and IsSelfHostProjected(playerId, windowName) or WindowGetShowing(windowName)
		if canShowName then
			WindowSetShowing(srcNameSlot, true)
		end
	end

	local cData = OverheadText.ChatData[sourceId]
	cData.maxLife   = cData.maxLife   or {}
	cData.castSync  = cData.castSync  or {}
	cData.hasTarget = cData.hasTarget or {}

	-- Shift existing chat lines upward (Chat1 -> Chat2 -> Chat3) along with their individual lifetimes
	if cData.numVisibleChat > 0 then
		local maxTarget = math.min(3, cData.numVisibleChat + 1)
		for i = maxTarget, 2, -1 do
			local oldLbl = windowName .. "Chat" .. (i - 1)
			local newLbl = windowName .. "Chat" .. i
			if DoesWindowNameExist(oldLbl) and DoesWindowNameExist(newLbl) then
				local prevTxt = LabelGetText(oldLbl) or L""
				local r, g, b = LabelGetTextColor(oldLbl)
				FitCenteredLabel(newLbl, prevTxt, 420, 32, 18, 16)
				LabelSetTextColor(newLbl, r or 255, g or 255, b or 255)
				WindowSetShowing(newLbl, prevTxt ~= L"")
				cData.timePassed[i] = cData.timePassed[i - 1]
				cData.maxLife[i]    = cData.maxLife[i - 1]
				cData.castSync[i]   = cData.castSync[i - 1]
				cData.hasTarget[i]  = cData.hasTarget[i - 1]
			end
		end
	end

	-- BUG-125: Per-line lifetime — Spells are ALWAYS cast-duration dependent (100% independent of Say fade time)
	local lineMaxLife   = OverheadText.OverheadAlive
	local lineCastSync  = false
	local lineHasTarget = false
	if isSpell then
		lineMaxLife   = math.max(0.25, spellCastDur) + 0.16
		lineCastSync  = (group == "self" or group == "player")
		lineHasTarget = (group == "self" and spellHasTarget)
	elseif isWorldObj and (tonumber(lineMaxLife) or 0) <= 0 then
		-- BUG-346: Safety cap when OverheadChatFadeDelay == 6 (infinite / OverheadAlive == 0)
		-- so world objects (chests, doors, signs) cannot leak windows after moving off-screen.
		lineMaxLife = 10.0
	end

	if cData.numVisibleChat < 3 then
		cData.numVisibleChat = cData.numVisibleChat + 1
	end
	cData.timePassed[1] = 0
	cData.maxLife[1]    = lineMaxLife
	cData.castSync[1]   = lineCastSync
	cData.hasTarget[1]  = lineHasTarget
	OverheadText.ActiveChatIds[sourceId] = true

	-- Resolve overhead text color
	local defaultCol = (ChatSettings and ChatSettings.ChannelColors and ChatSettings.ChannelColors[channelId]) or { r = 240, g = 244, b = 250 }
	local colR, colG, colB = defaultCol.r or 240, defaultCol.g or 244, defaultCol.b or 250

	if type(SystemData.TextColor) == "table" then
		colR = tonumber(SystemData.TextColor.r) or colR
		colG = tonumber(SystemData.TextColor.g) or colG
		colB = tonumber(SystemData.TextColor.b) or colB
	elseif type(SystemData.TextColor) == "number" and SystemData.TextColor ~= 0 and HueRGBAValue then
		local hr, hg, hb = HueRGBAValue(SystemData.TextColor)
		if hr and hg and hb then
			colR, colG, colB = hr, hg, hb
		end
	end

	-- Highlight recognized spell chants with school/effect tint when spoken in standard/grey speech hue
	if isSpell and spell.color and (SystemData.TextColor == 0 or SystemData.TextColor == 946) then
		colR = spell.color.r or colR
		colG = spell.color.g or colG
		colB = spell.color.b or colB
	elseif trimmed and string.lower(trimmed) == "*evades*" then
		-- BUG-184: Highlight Bushido Evasion damage-cut (*evades*) in crisp ice cyan
		colR, colG, colB = 96, 224, 255
	end

	local chat1 = windowName .. "Chat1"
	if DoesWindowNameExist(chat1) then
		FitCenteredLabel(chat1, displayWText, 420, 32, 18, 16)
		LabelSetTextColor(chat1, colR, colG, colB)
		WindowSetShowing(chat1, true)
	end

	OverheadText.UpdateOverheadAnchors(sourceId)
end

function OverheadText.OnOverheadChatShutdown()
	if Interface and Interface.IsShuttingDown then return end
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local id         = windowName and WindowGetId(windowName) or 0
	if id ~= 0 then
		OverheadText.ChatData[id]      = nil
		OverheadText.ActiveChatIds[id] = nil
	end
end

-- BUG-125: Non-destructive self-test suite (/script OverheadText.RunSelfTestSuite())
function OverheadText.RunSelfTestSuite()
	local passCnt, failCnt = 0, 0
	local fails = {}
	local function Check(cond, name)
		if cond then
			passCnt = passCnt + 1
		else
			failCnt = failCnt + 1
			fails[#fails + 1] = name
		end
	end

	local gs = OverheadText.GroupSettings
	local origSelfSpell   = gs.self.spellMode
	local origSelfCastBar = gs.self.castBar
	local origSelfStatus  = gs.self.statusMode
	local origPlSpell     = gs.player.spellMode
	local origPlCastBar   = gs.player.castBar
	local origBaseOff     = OverheadText.BaseOffsetY

	-- 1. Cast gauge visual visibility matrix (visible ONLY when spellMode is 2 or 3 AND castBar == true)
	gs.self.castBar = true
	gs.self.spellMode = 0; Check(OverheadText.IsGroupCastBarVisible("self") == false, "BUG125_CastBarHidden_Mode0")
	gs.self.spellMode = 1; Check(OverheadText.IsGroupCastBarVisible("self") == false, "BUG125_CastBarHidden_Mode1")
	gs.self.spellMode = 3; Check(OverheadText.IsGroupCastBarVisible("self") == true,  "BUG125_CastBarVisible_Mode3")
	gs.self.spellMode = 2; Check(OverheadText.IsGroupCastBarVisible("self") == true,  "BUG125_CastBarVisible_Mode2")
	gs.self.castBar = false
	gs.self.spellMode = 3; Check(OverheadText.IsGroupCastBarVisible("self") == false, "BUG125_CastBarHidden_ToggleOff")
	Check(OverheadText.IsGroupCastBarVisible("npc") == false, "BUG125_CastBarAlwaysOff_NPC")

	-- 2. Internal cast tracking & OnCastStarted / OnCastEnded hooks fire even when visual gauge is OFF
	gs.player.spellMode = 1
	gs.player.castBar   = false
	local mockMobId = 999888777
	OverheadText.GroupCache[mockMobId] = "player"
	OverheadText.GroupFinal[mockMobId] = true
	local hookStarted, hookEnded = 0, 0
	OverheadText.RegisterHook("OnCastStarted", "_BUG125_Test", function(id) if id == mockMobId then hookStarted = hookStarted + 1 end end)
	OverheadText.RegisterHook("OnCastEnded",   "_BUG125_Test", function(id) if id == mockMobId then hookEnded   = hookEnded + 1   end end)
	OverheadText.StartCastBar(mockMobId, 203, "Close Wounds", 0.5, nil, true)
	local tracked = OverheadText.ActiveCasts[mockMobId]
	Check(tracked ~= nil and tracked.showBar == false and hookStarted == 1, "BUG125_HiddenCastStillTracksAndHooks")
	OverheadText.FizzleCastBar(mockMobId)
	Check(tracked and tracked.state == "fizzle", "BUG125_HiddenCastFizzlesCleanly")
	OverheadText.HideCastBar(mockMobId)
	Check(OverheadText.ActiveCasts[mockMobId] == nil and hookEnded == 1, "BUG125_HiddenCastEndsAndHooks")
	OverheadText.UnregisterHook("OnCastStarted", "_BUG125_Test")
	OverheadText.UnregisterHook("OnCastEnded",   "_BUG125_Test")
	OverheadText.GroupCache[mockMobId] = nil
	OverheadText.GroupFinal[mockMobId] = nil

	-- 3. Bottom-up zero-overlap compact stack layout math (BUG-127: 86x7 slim cast bar & 2px tight gaps, -15px total height)
	Check(OverheadText.CAST_OUTER_W == 86 and OverheadText.CAST_OUTER_H == 7 and OverheadText.CAST_INNER_W == 84 and OverheadText.CAST_INNER_H == 5, "BUG127_SlimCastBar_86x7")
	local b1, n1, c1, ch1 = OverheadText.ComputeStackLayout(44, 1.0, 1.0, true, 7, true, 20, true, 1.0)
	Check(b1 == 44 and n1 == 35 and c1 == 13 and ch1 == 4, "BUG127_Stack_AllOn_7px_Compact")
	local b2, n2, c2, ch2 = OverheadText.ComputeStackLayout(44, 1.0, 1.0, true, 13, true, 20, true, 1.0)
	Check(b2 == 44 and n2 == 29 and c2 == 7 and ch2 == -2, "BUG127_Stack_ProPT_13px_Compact")
	local b3, n3, c3, ch3 = OverheadText.ComputeStackLayout(44, 1.0, 1.0, false, 7, false, 20, false, 1.0)
	Check(b3 == 44 and n3 == 44 and c3 == 44 and ch3 == 44, "BUG125_Stack_AllOff_ZeroGap")
	-- BUG-126 / BUG-127: 90% scale at -80 (baseY=174 with SelfAutoDy) -> physical name bottom (nScaled * rootScale) stays cleanly ABOVE bar top
	local b90, n90, _, _ = OverheadText.ComputeStackLayout(174, 0.9, 0.9, true, 7, true, 20, true, 1.0)
	local barTop90 = (b90 - 7) * 0.9
	local nameBot90 = n90 * 1.0
	Check(nameBot90 < barTop90 - 1.0 and math.abs((barTop90 - nameBot90) - 1.8) <= 0.8, "BUG126_Stack_90pct_AtMinus80_NoInversion")
	-- BUG-126 / BUG-127: 130% scale at -80 with Root scale 0.8 -> physical name bottom stays cleanly above bar top
	local b130, n130, _, _ = OverheadText.ComputeStackLayout(159, 1.3, 1.3, true, 7, true, 20, true, 0.8)
	local barTop130 = (b130 - 7) * 1.3
	local nameBot130 = n130 * 0.8
	Check(nameBot130 < barTop130 - 1.5, "BUG126_Stack_130pct_Root08_NoOverlap")

	-- 4. Spell alive mode always cast-duration dependent
	Check(OverheadText.GetSpellAliveMode() == OverheadText.SPELL_ALIVE_CASTBAR, "BUG125_AlwaysCastDuration")

	-- 5. [BUG-474] Dedicated self bar holder isolation & bidirectional SelfHead invalidation sync
	Check(OverheadText.SELF_BAR_HOLDER == "ArtemisSelfOverheadBarHolder", "BUG474_SelfBarHolderConstant")
	local selfNotInFree = true
	for i = 1, #OverheadText.FreeBarSlots do
		if OverheadText.FreeBarSlots[i] == OverheadText.SELF_BAR_HOLDER then
			selfNotInFree = false
			break
		end
	end
	Check(selfNotInFree, "BUG474_SelfBarHolderNotInFreePool")
	local origSynced = OverheadText._SelfRootSynced
	local pidTest = GetPlayerId()
	if pidTest > 0 then
		local origBC = OverheadText.BarCache[pidTest]
		local origNC = OverheadText.NameAnchorCache[pidTest]
		OverheadText._SelfRootSynced = true
		OverheadText.BarCache[pidTest] = { anchorTarget = OverheadText.SELF_ROOT_HOST, offsetY = 44 }
		OverheadText.NameAnchorCache[pidTest] = { anchorTarget = OverheadText.SELF_ROOT_HOST, offsetY = 35 }
		local savedValid = SelfHead and SelfHead.Valid
		if SelfHead then SelfHead.Valid = false end
		OverheadText.OnSelfHeadInvalidated()
		Check(OverheadText._SelfRootSynced == false, "BUG474_InvalidationClearsSynced")
		local expectedFallback = DoesWindowNameExist("OverheadTextWindow_" .. tostring(pidTest)) and ("OverheadTextWindow_" .. tostring(pidTest)) or nil
		local curBarTgt  = OverheadText.BarCache[pidTest] and OverheadText.BarCache[pidTest].anchorTarget
		local curNameTgt = OverheadText.NameAnchorCache[pidTest] and OverheadText.NameAnchorCache[pidTest].anchorTarget
		Check(curBarTgt == nil or curBarTgt == expectedFallback, "BUG474_BarCacheFallbackUnified")
		Check(curNameTgt == nil or curNameTgt == expectedFallback, "BUG474_NameCacheFallbackUnified")
		if SelfHead then SelfHead.Valid = savedValid end
		OverheadText.BarCache[pidTest]        = origBC
		OverheadText.NameAnchorCache[pidTest] = origNC
		OverheadText._SelfRootSynced          = origSynced
		if DoesWindowNameExist("OverheadTextWindow_" .. tostring(pidTest)) then
			OverheadText.UpdateOverheadAnchors(pidTest)
		end
	end

	-- Restore state cleanly
	gs.self.spellMode      = origSelfSpell
	gs.self.castBar        = origSelfCastBar
	gs.self.statusMode     = origSelfStatus
	gs.player.spellMode    = origPlSpell
	gs.player.castBar      = origPlCastBar
	OverheadText.BaseOffsetY = origBaseOff
	OverheadText.NameOffsetY = origBaseOff

	local msg = string.format("[OverheadText SelfTest] PASS=%d FAIL=%d%s", passCnt, failCnt, (failCnt > 0) and (" (" .. table.concat(fails, ", ") .. ")") or "")
	if Debug and Debug.Print then Debug.Print(msg) end
	if Artemis and Artemis.Log then pcall(Artemis.Log, msg) end
	return failCnt == 0, passCnt, failCnt, fails
end

----------------------------------------------------------------
-- [BUG-610] Regression Self-Test: 3D World Item Hover Priority Behind Overhead NPC Label
----------------------------------------------------------------
function OverheadText.RunBug610SelfTest()
	local results = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			results.passed = results.passed + 1
			results.checks[#results.checks + 1] = { name = name, ok = true }
		else
			results.failed = results.failed + 1
			results.checks[#results.checks + 1] = { name = name, ok = false }
		end
	end

	local origClickable  = OverheadText.clickableNames
	local origMouseOver  = OverheadText.mouseOverId
	local origActiveWin  = SystemData and SystemData.ActiveWindow
	local origDragItem   = SystemData and SystemData.DragItem
	local origWinGetId   = WindowGetId
	local origWinGetPar  = WindowGetParent
	local origIsMobile   = IsMobile
	local origSingleClk  = HandleSingleLeftClkTarget
	local origUseItem    = UserActionUseItem
	local origIP         = WindowData and WindowData.ItemProperties
	local origCursor     = WindowData and WindowData.Cursor
	local origCurItem    = ItemProperties and ItemProperties.CurrentItemData
	local origIsWorldTip = ItemProperties and ItemProperties._IsWorldHoverTooltip
	local origLastWorld  = ItemProperties and ItemProperties._LastWorldHoverId
	local origSetActive  = ItemProperties and ItemProperties.SetActiveItem
	local origClearHover = ItemProperties and ItemProperties.ClearMouseOverItem
	local origHBM        = HealthBarManager

	local okRun, runErr = pcall(function()
		local npcId       = 100101
		local cityStoneId = 200202
		OverheadText.clickableNames = true
		SystemData = SystemData or {}
		SystemData.ActiveWindow = { name = "OverheadNameSlot_MockNPC" }
		SystemData.DragItem = { DragType = 0, TYPE_NONE = 0, TYPE_ITEM = 1 }
		WindowData = WindowData or {}
		WindowData.Cursor = { target = false }
		WindowData.ItemProperties = {
			WorldObject  = false,
			CurrentHover = cityStoneId,
			CurrentType  = 1,
			TYPE_ITEM    = 1,
			TYPE_NONE    = 0,
		}
		WindowGetId = function(w)
			if w == "OverheadNameSlot_MockNPC" then return npcId end
			return 0
		end
		WindowGetParent = function() return "" end
		IsMobile = function(id) return id == npcId end

		local leftClickedId = 0
		local usedItemId    = 0
		local setActiveCalls = 0
		local clearHoverCalls = 0
		HandleSingleLeftClkTarget = function(id) leftClickedId = id end
		UserActionUseItem = function(id) usedItemId = id end
		HealthBarManager = nil

		if ItemProperties then
			ItemProperties._WorldHoverItemData  = ItemProperties._WorldHoverItemData or { itemId = 0, itemType = 0 }
			ItemProperties._WorldHoverItemData.itemId = cityStoneId
			ItemProperties.CurrentItemData      = ItemProperties._WorldHoverItemData
			ItemProperties._IsWorldHoverTooltip = false -- Simulate WorldObject=false & flag unset, only _WorldHoverItemData active
			ItemProperties.SetActiveItem = function() setActiveCalls = setActiveCalls + 1 end
			ItemProperties.ClearMouseOverItem = function() clearHoverCalls = clearHoverCalls + 1 end
		end

		-- Case 1: WorldObject == false but _WorldHoverItemData active -> ResolveNameEventTarget returns CityStone (isWorldItem=true)
		local resolvedId, _, isWorldItem = ResolveNameEventTarget()
		assertCheck(resolvedId == cityStoneId and isWorldItem == true, "CASE1_BUG610_RESOLVES_CITY_STONE_WHEN_WORLDOBJ_FALSE")

		-- Case 2: NameOnLClick does NOT select neighboring NPC into Target HUD
		OverheadText.NameOnLClick()
		assertCheck(leftClickedId == 0, "CASE2_BUG610_LCLICK_NO_NPC_FALLBACK")

		-- Case 3: NameOnDblClick opens City Stone (not neighboring NPC)
		OverheadText.NameOnDblClick()
		assertCheck(usedItemId == cityStoneId, "CASE3_BUG610_DBLCLICK_USES_CITY_STONE")

		-- Case 4: NameOnMouseOver does NOT overwrite active 3D City Stone hover with neighboring NPC
		OverheadText.NameOnMouseOver()
		assertCheck(setActiveCalls == 0, "CASE4_BUG610_MOUSEOVER_PRESERVES_3D_HOVER")

		-- Case 5: NameOnMouseOverEnd does NOT wipe active 3D City Stone hover tooltip
		OverheadText.NameOnMouseOverEnd()
		assertCheck(clearHoverCalls == 0, "CASE5_BUG610_MOUSEOVEREND_PRESERVES_3D_TOOLTIP")

		-- Case 6: Pure NPC label hover (no 3D item behind) still selects NPC & sets tooltip normally
		WindowData.ItemProperties.CurrentHover = 0
		if ItemProperties then
			ItemProperties.CurrentItemData = { windowName = "OverheadNameSlot_MockNPC", itemId = npcId }
			ItemProperties._IsWorldHoverTooltip = false
		end
		local npcResolvedId, _, npcIsWorldItem = ResolveNameEventTarget()
		OverheadText.NameOnMouseOver()
		OverheadText.NameOnLClick()
		assertCheck(npcResolvedId == npcId and npcIsWorldItem == false and setActiveCalls == 1 and leftClickedId == npcId, "CASE6_BUG610_PURE_NPC_LABEL_STILL_WORKS")
	end)

	OverheadText.clickableNames = origClickable
	OverheadText.mouseOverId    = origMouseOver
	if SystemData then
		SystemData.ActiveWindow = origActiveWin
		SystemData.DragItem     = origDragItem
	end
	WindowGetId               = origWinGetId
	WindowGetParent           = origWinGetPar
	IsMobile                  = origIsMobile
	HandleSingleLeftClkTarget = origSingleClk
	UserActionUseItem         = origUseItem
	HealthBarManager          = origHBM
	if WindowData then
		WindowData.ItemProperties = origIP
		WindowData.Cursor         = origCursor
	end
	if ItemProperties then
		ItemProperties.CurrentItemData      = origCurItem
		ItemProperties._IsWorldHoverTooltip = origIsWorldTip
		ItemProperties._LastWorldHoverId    = origLastWorld
		ItemProperties.SetActiveItem        = origSetActive
		ItemProperties.ClearMouseOverItem   = origClearHover
	end

	if not okRun then
		results.failed = results.failed + 1
		results.checks[#results.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false }
	end
	return results
end
