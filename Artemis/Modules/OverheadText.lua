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
OverheadText.BAR_BASE_SCREEN_Y  = 44   -- Calibrated for Max Zoom-Out so 0 ("頭上標準") sits cleanly above head without body overlap
OverheadText.BAR_OFFSET_MIN     = -100 -- Feet ("足元", +144px downward on screen)
OverheadText.BAR_OFFSET_MAX     = 40   -- Above Head ("頭の上", +4px upward on screen)
OverheadText.NAME_POOL_MAX      = 80
OverheadText.NAME_BASE_SCREEN_Y = 22   -- Calibrated for Max Zoom-Out so 0 sits cleanly above 3-row status bar (+25..+44px)
OverheadText.NAME_OFFSET_MIN    = -100 -- Feet ("足元", +146px downward on screen)
OverheadText.NAME_OFFSET_MAX    = 40   -- Above Head ("頭の上", -28px upward on screen)
OverheadText.NameOffsetY       = 0    -- Shared across Self / Other Players / Monsters & NPCs
OverheadText.NameScalePct      = 100  -- Shared Name Font Scale % (80..130)
OverheadText.CAST_OUTER_W      = 120
OverheadText.CAST_INNER_W      = 118
OverheadText.CAST_INNER_H      = 14

OverheadText.QuestMarkers         = {}
OverheadText.PendingQuestCheckIds = {}
OverheadText.ActiveIdList         = {}
OverheadText.ActiveChatIds        = {}
OverheadText.ActiveFadeIds        = {}
OverheadText.ActiveCasts          = {}
OverheadText.RegisteredStatusIds  = {}
OverheadText.GroupCache           = {}
OverheadText.GroupFinal           = {}
OverheadText.PropsChecked         = {}
OverheadText.PendingPropsIds      = {}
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

-- Per-Target Group Configuration:
--   spellMode : 0 = Hidden, 1 = Powerword Only, 2 = Powerword + [SpellName]
--   nameMode  : 0 = Hidden, 1 = Approaching (fade), 2 = Always
--   statusMode: 0 = OFF,    1 = HP Only,            2 = HP + Mana + Stamina (Self only)
--   barOffsetY: -100 (Feet / 足元) .. 0 (Head / 標準) .. +40 (Above Head / 頭の上)
OverheadText.GroupSettings = {
	self = {
		chat       = true,
		spellMode  = 2,
		nameMode   = 0,
		statusMode = 2,
		barOffsetY = 0,
		castBar    = true,
	},
	player = {
		chat       = true,
		spellMode  = 2,
		nameMode   = 1,
		hpBar      = true,
		barOffsetY = 0,
		castBar    = true,
	},
	npc = {
		chat      = true,
		spellMode = 2,
		nameMode  = 1,
		hpBar     = true,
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

local function NowTime()
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

-- Tightly sizes a centered <Label autoresize="false"> and forces UOSA's C++ textRenderer
-- (0x008f5880) to recompute glyph X centering inside the final scaled width (avoids UOSA
-- ProcessAnchors 0x008e9373 double-scaling bug when scale ~= 1.0).
local function FitCenteredLabel(lbl, wText, maxW, minW, minH, padX)
	maxW = maxW or 420
	minW = minW or 64
	minH = minH or 26
	padX = padX or 36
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
		rawX = math.min(maxW - padX, math.max(72, charLen * 11))
	end
	if rawY <= 2 then
		rawY = 22
	end

	local finalW = math.min(maxW, math.max(math.ceil(rawX) + padX, minW))
	if (finalW % 2) ~= 0 then
		finalW = finalW + 1
	end
	local finalH = math.max(math.ceil(rawY) + 8, minH)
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
		return 192, 108, 255
	end
	if NameColor and NameColor.TextColors then
		local c = NameColor.TextColors[notoIdx] or NameColor.TextColors[1]
		if c then
			return tonumber(c.r) or 215, tonumber(c.g) or 222, tonumber(c.b) or 232
		end
	end
	return 215, 222, 232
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
	local _, nameH = FitCenteredLabel(nameSlot, txt, 420, 64, 26, 36)
	if cr and cg and cb then
		ApplyLabelColorGuaranteed(nameSlot, cr, cg, cb)
	end
	local nCache = OverheadText.NameAnchorCache[mobileId]
	if nCache then
		nCache.nameH = nameH
	end
end

-- Exact physical X pixel center of the 3D game viewport where Self stands (ndcX == 0.0).
-- Compensates UOSA MobilePos (0x0043a510) sticky mount bounding-box X offset after riding
-- asymmetric mounts (e.g., Swamp Dragon tail shifting cachedBBoxMid +15..18px right).
local function GetViewportCenterScreenX()
	local sw = 0
	if SystemData and SystemData.screenResolution then
		sw = tonumber(SystemData.screenResolution.x) or 0
	end
	if sw <= 0 and DoesWindowNameExist("Root") then
		local rw = WindowGetDimensions("Root")
		local rs = (WindowGetScale and tonumber(WindowGetScale("Root"))) or (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
		sw = (tonumber(rw) or 0) * rs
	end
	if sw <= 0 then
		return 0
	end

	local vpPosX  = 0.0
	local vpSizeX = 1.0
	local res     = SystemData and SystemData.Settings and SystemData.Settings.Resolution
	if res and res.viewportEnabled == true and res.viewportSize and res.viewportPos then
		vpSizeX = math.max(0.1, math.min(1.0, tonumber(res.viewportSize.x) or 1.0))
		vpPosX  = math.max(0.0, math.min(1.0 - vpSizeX, tonumber(res.viewportPos.x) or 0.0))
	end
	return sw * (vpPosX + 0.5 * vpSizeX)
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

local function EnsureSelfHostAttached(playerId, hostWin)
	if not IsSelfReadyInWorld(playerId) then
		return false
	end
	hostWin = hostWin or ("OverheadTextWindow_" .. tostring(playerId))
	if not DoesWindowNameExist(hostWin) then
		return false
	end
	AttachWindowToWorldObject(playerId, hostWin)
	WindowSetScale(hostWin, OverheadText.OverhedTextSize)
	WindowSetDimensions(hostWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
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

local function RefreshSelfAutoCenterDx(dt)
	local playerId = GetPlayerId()
	if playerId <= 0 or not WindowGetScreenPosition then
		return
	end

	local selfReady = IsSelfReadyInWorld(playerId) and not (IsPlayerDead and IsPlayerDead())
	local gs        = OverheadText.GroupSettings.self
	local hostWin   = "OverheadTextWindow_" .. tostring(playerId)

	-- Self-heal detached / unprojected OverheadTextWindow_<playerId> (e.g. Login packet race, Recall, Gate)
	if DoesWindowNameExist(hostWin) and selfReady then
		local cData    = OverheadText.ChatData[playerId]
		local needHost = ((gs.nameMode or 0) >= 2)
			or ((gs.statusMode or 0) > 0)
			or (OverheadText.ActiveCasts[playerId] ~= nil)
			or (cData ~= nil and (cData.numVisibleChat or 0) > 0)

		if needHost then
			if not IsWindowProjectedFromOrigin(hostWin) then
				local selfNameSlot = OverheadText.MobileNameSlot[playerId]
				if selfNameSlot and DoesWindowNameExist(selfNameSlot) and WindowGetShowing(selfNameSlot) then
					WindowSetShowing(selfNameSlot, false)
				end
				OverheadText.SelfCalibrated    = false
				OverheadText.SelfReattachDelta = (OverheadText.SelfReattachDelta or 0) + dt
				if OverheadText.SelfReattachDelta >= 0.10 then
					OverheadText.SelfReattachDelta = 0
					EnsureSelfHostAttached(playerId, hostWin)
				end
				return
			else
				OverheadText.SelfReattachDelta = 0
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

	if OverheadText.SelfCalibrated then
		OverheadText.SelfCenterDelta = (OverheadText.SelfCenterDelta or 0) + dt
		if OverheadText.SelfCenterDelta < 0.12 then
			return
		end
		OverheadText.SelfCenterDelta = 0
	end

	local selfWin = hostWin
	if not IsWindowProjectedFromOrigin(selfWin) then
		selfWin = OverheadText.MobileBarSlot[playerId]
		if not IsWindowProjectedFromOrigin(selfWin) then
			return
		end
	end

	local wx, wy = WindowGetScreenPosition(selfWin)
	wx = tonumber(wx) or 0
	wy = tonumber(wy) or 0
	if wx <= 10 and wy <= 10 then
		return
	end

	local wasStationary = (wx == OverheadText.SelfLastWx and wy == OverheadText.SelfLastWy)
	OverheadText.SelfLastWx = wx
	OverheadText.SelfLastWy = wy

	if OverheadText.SelfCalibrated and not wasStationary then
		return
	end

	local vpCenterX = GetViewportCenterScreenX()
	if vpCenterX <= 0 then
		return
	end

	local winScale        = (WindowGetScale and tonumber(WindowGetScale(selfWin))) or OverheadText.OverhedTextSize or 1.0
	local attachedCenterX = wx + (OverheadText.HOST_WIN_W * 0.5 * winScale)
	local rawDx           = math.floor((vpCenterX - attachedCenterX) + 0.5)

	if math.abs(rawDx) <= 32 then
		OverheadText.SelfCalibrated = true
		if rawDx ~= OverheadText.SelfAutoDx then
			OverheadText.SelfAutoDx = rawDx
			OverheadText.UpdateOverheadAnchors(playerId)
		end
	elseif OverheadText.SelfAutoDx ~= 0 then
		OverheadText.SelfAutoDx = 0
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
		if WindowData.MobileStatus and WindowData.MobileStatus.Type then
			pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mobileId)
		end
		if WindowData.HealthBarColor and WindowData.HealthBarColor.Type then
			pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, mobileId)
		end
	end
end

local NPC_PROP_TIDS = {
	[502006]  = true, -- (tame)
	[1049608] = true, -- (bonded)
	[1049646] = true, -- (summoned)
	[1062613] = true, -- pet/follower marker
	[1062449] = true, -- Shop Name: ~1_val~ (Player Vendor)
	[1062450] = true, -- Commission Vendor
	[1062451] = true, -- Vendor rental/shop info
	[1156445] = true, -- Vendor shop info
	[1043301] = true, -- ~1_NAME~ the ~2_TITLE~ (NPC profession title)
	[1151602] = true, -- Mannequin
	[1153253] = true, -- Steward
}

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
	if ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[mobileId] then
		local isHovered = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover == mobileId)
		if not isHovered and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.Type then
			pcall(UnregisterWindowData, WindowData.ItemProperties.Type, mobileId)
		end
		ItemProperties.PendingRegisteredProps[mobileId] = nil
	end
end

local function IsVendorOrShopMobile(mobileId)
	if not mobileId or mobileId <= 0 or not WindowData or not WindowData.ObjectInfo then
		return false
	end
	local hadObj = (WindowData.ObjectInfo[mobileId] ~= nil)
	if not hadObj and WindowData.ObjectInfo.Type then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, mobileId)
	end
	local obj = WindowData.ObjectInfo[mobileId]
	local isVend = (obj ~= nil and (obj.sellContainerId ~= nil or (obj.shopName ~= nil and obj.shopName ~= L"")))
	if not hadObj and WindowData.ObjectInfo.Type then
		pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, mobileId)
	end
	return isVend
end

local function InspectMobilePropsForNPC(mobileId)
	if OverheadText.PropsChecked[mobileId] ~= nil then
		return true, (OverheadText.PropsChecked[mobileId] == "npc")
	end
	if not ItemProperties or not ItemProperties.GetObjectPropertiesArray then
		return true, false
	end

	local data = ItemProperties.GetObjectPropertiesArray(mobileId, "OverheadText classify")
	if not data or not data.PropertiesTids or #data.PropertiesTids <= 0 then
		if not OverheadText.PendingPropsIds[mobileId] then
			OverheadText.PendingPropsIds[mobileId] = NowTime()
		end
		return false, false
	end

	OverheadText.PendingPropsIds[mobileId] = nil
	local qTids = ItemPropertiesInfo and ItemPropertiesInfo.QuestGiverTid
	for i = 1, #data.PropertiesTids do
		local tid = data.PropertiesTids[i]
		if NPC_PROP_TIDS[tid] or (qTids and qTids[tid]) then
			OverheadText.PropsChecked[mobileId] = "npc"
			return true, true
		end
	end

	if data.PropertiesList then
		local wShop    = W("店名")
		local wVendor  = W("ベンダー")
		local wBarkeep = W("バーテンダー")
		local wSteward = W("執事")
		local wManneq  = W("マネキン")
		local wTame1   = W("（ペット）")
		local wTame2   = W("(ペット)")
		local wBond1   = W("（親愛化）")
		local wBond2   = W("(親愛化)")
		local wSum1    = W("（召喚）")
		local wSum2    = W("(召喚)")
		for i = 1, #data.PropertiesList do
			local wLine = data.PropertiesList[i]
			if wLine then
				if wstring and wstring.find and (
					wstring.find(wLine, wShop)
					or wstring.find(wLine, wVendor)
					or wstring.find(wLine, wBarkeep)
					or wstring.find(wLine, wSteward)
					or wstring.find(wLine, wManneq)
					or wstring.find(wLine, wTame1)
					or wstring.find(wLine, wTame2)
					or wstring.find(wLine, wBond1)
					or wstring.find(wLine, wBond2)
					or wstring.find(wLine, wSum1)
					or wstring.find(wLine, wSum2)
				) then
					OverheadText.PropsChecked[mobileId] = "npc"
					return true, true
				end
				local sLow = string.lower(WStringToString(wLine) or "")
				if string.find(sLow, "shop name:", 1, true)
					or string.find(sLow, " the ", 1, true)
					or string.find(sLow, "(tame)", 1, true)
					or string.find(sLow, "(bonded)", 1, true)
					or string.find(sLow, "(summoned)", 1, true)
					or string.find(sLow, "vendor", 1, true)
					or string.find(sLow, "barkeep", 1, true)
					or string.find(sLow, "steward", 1, true)
					or string.find(sLow, "mannequin", 1, true)
					or string.find(sLow, "quest giver", 1, true) then
					OverheadText.PropsChecked[mobileId] = "npc"
					return true, true
				end
			end
		end
	end

	OverheadText.PropsChecked[mobileId] = "other"
	return true, false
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
		OverheadText.GroupCache[mobileId] = "player"
		OverheadText.GroupFinal[mobileId] = true
		return "player"
	end

	-- 2. Definite Pet / Summon / Vendor signals (synchronous C++ checks)
	local mStat = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	if (mStat and mStat.MyPet == true)
		or (IsObjectIdPet and IsObjectIdPet(mobileId) == true)
		or IsVendorOrShopMobile(mobileId) then
		CleanupPendingPropsCheck(mobileId)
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
		local rawStr  = WStringToString(rawWName) or ""
		local trimmed = string.gsub(rawStr, "^%s*(.-)%s*$", "%1")
		local low     = string.lower(trimmed)

		if low ~= "" then
			local isKnownCreature = false
			if CreaturesDB then
				if CreaturesDB[low] ~= nil then
					isKnownCreature = true
				elseif CreaturesDB.Birds then
					local strippedA = string.gsub(low, "^an? ", "")
					if CreaturesDB.Birds[strippedA] then
						isKnownCreature = true
					end
				end
			end
			if not isKnownCreature and TargetFilter and TargetFilter.WildAnimalNames and TargetFilter.WildAnimalNames[low] then
				isKnownCreature = true
			end

			if isKnownCreature
				or string.sub(low, 1, 2) == "a "
				or string.sub(low, 1, 3) == "an "
				or string.sub(low, 1, 4) == "the "
				or string.find(low, " the ", 1, true)
				or string.find(low, "(tame)", 1, true)
				or string.find(low, "(bonded)", 1, true)
				or string.find(low, "(summoned)", 1, true)
				or string.find(low, "(changeling)", 1, true)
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
					or wstring.find(rawWName, W("（ペット）"))
					or wstring.find(rawWName, W("(ペット)"))
					or wstring.find(rawWName, W("（親愛化）"))
					or wstring.find(rawWName, W("(親愛化)"))
					or wstring.find(rawWName, W("（召喚）"))
					or wstring.find(rawWName, W("(召喚)"))
				)) then
				CleanupPendingPropsCheck(mobileId)
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end

			-- Guild tag [ABC] on a non-invulnerable mobile with settled notoriety
			if NameColor and NameColor.Notoriety and noto ~= NameColor.Notoriety.NONE
				and string.find(trimmed, "%[[%w%-%.%!]+%]") then
				CleanupPendingPropsCheck(mobileId)
				OverheadText.GroupCache[mobileId] = "player"
				OverheadText.GroupFinal[mobileId] = true
				return "player"
			end
		end

		local propsArrived, isPropsNpc = InspectMobilePropsForNPC(mobileId)
		if isPropsNpc then
			OverheadText.GroupCache[mobileId] = "npc"
			OverheadText.GroupFinal[mobileId] = true
			return "npc"
		end

		if NameColor and NameColor.Notoriety and noto ~= NameColor.Notoriety.NONE then
			-- In non-Felucca facets (facet ~= 0), Murderer (7) and CanAttack Grey (4) non-Race>0 mobiles are Monsters/NPCs
			local facet   = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
			local raceVal = (mStat and tonumber(mStat.Race)) or 0
			if facet ~= 0 and raceVal <= 0 and (noto == NameColor.Notoriety.MURDERER or noto == NameColor.Notoriety.CANATTACK) then
				CleanupPendingPropsCheck(mobileId)
				OverheadText.GroupCache[mobileId] = "npc"
				OverheadText.GroupFinal[mobileId] = true
				return "npc"
			end
			OverheadText.GroupCache[mobileId] = "player"
			if propsArrived then
				OverheadText.GroupFinal[mobileId] = true
			end
			return "player"
		end

		-- Name has arrived and passed all monster/NPC checks, but Notoriety is still settling (NONE):
		-- provisionally treat as "player" (without locking GroupFinal) so player names never fade out as NPCs.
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
		gs.player.hpBar   = Interface.LoadBoolean("Artemis_OH_player_hpBar", true)
		gs.player.castBar = Interface.LoadBoolean("Artemis_OH_player_castBar", true)

		gs.npc.chat  = Interface.LoadBoolean("Artemis_OH_npc_chat", true)
		gs.npc.hpBar = Interface.LoadBoolean("Artemis_OH_npc_hpBar", true)

		if Interface.LoadNumber then
			gs.self.spellMode  = tonumber(Interface.LoadNumber("Artemis_OH_self_spellMode", defSelfSpell)) or defSelfSpell
			gs.self.nameMode   = tonumber(Interface.LoadNumber("Artemis_OH_self_nameMode", 0)) or 0
			gs.self.statusMode = tonumber(Interface.LoadNumber("Artemis_OH_self_statusMode", 2)) or 2
			local sOff         = math.floor((tonumber(Interface.LoadNumber("Artemis_OH_self_barOffsetY", 0)) or 0) + 0.5)
			gs.self.barOffsetY = math.max(OverheadText.BAR_OFFSET_MIN, math.min(OverheadText.BAR_OFFSET_MAX, sOff))

			gs.player.spellMode  = tonumber(Interface.LoadNumber("Artemis_OH_player_spellMode", defOtherSpell)) or defOtherSpell
			gs.player.nameMode   = tonumber(Interface.LoadNumber("Artemis_OH_player_nameMode", 1)) or 1
			local pOff           = math.floor((tonumber(Interface.LoadNumber("Artemis_OH_player_barOffsetY", 0)) or 0) + 0.5)
			gs.player.barOffsetY = math.max(OverheadText.BAR_OFFSET_MIN, math.min(OverheadText.BAR_OFFSET_MAX, pOff))

			gs.npc.spellMode = tonumber(Interface.LoadNumber("Artemis_OH_npc_spellMode", defOtherSpell)) or defOtherSpell
			gs.npc.nameMode  = tonumber(Interface.LoadNumber("Artemis_OH_npc_nameMode", 1)) or 1
		end
	end

	if Interface and Interface.LoadNumber then
		local pct = tonumber(Interface.LoadNumber("Artemis_OverheadScalePct", 100)) or 100
		if pct < 60 or pct > 160 then pct = 100 end
		OverheadText.OverhedTextSize = pct / 100.0

		local sMode = math.floor((tonumber(Interface.LoadNumber("Artemis_OH_SpellAliveMode", 0)) or 0) + 0.5)
		if sMode < 0 or sMode > 2 then sMode = 0 end
		OverheadText.SpellAliveMode = sMode

		local sCenti = math.floor((tonumber(Interface.LoadNumber("Artemis_OH_SpellAliveCentisec", 150)) or 150) + 0.5)
		sCenti = math.max(20, math.min(400, sCenti))
		OverheadText.SpellAliveSec = tonumber(string.format("%.2f", sCenti / 100.0)) or 1.50

		local nOff = math.floor((tonumber(Interface.LoadNumber("Artemis_OH_NameOffsetY", 0)) or 0) + 0.5)
		OverheadText.NameOffsetY = math.max(OverheadText.NAME_OFFSET_MIN, math.min(OverheadText.NAME_OFFSET_MAX, nOff))

		local nScale = math.floor((tonumber(Interface.LoadNumber("Artemis_OH_NameScalePct", 100)) or 100) + 0.5)
		if nScale < 60 or nScale > 160 then nScale = 100 end
		OverheadText.NameScalePct = nScale

		-- One-time migration to Max-Zoom-Out calibrated 0 baseline so previously zoomed-in offsets do not overlap body
		if Interface.LoadBoolean and Interface.SaveBoolean and not Interface.LoadBoolean("Artemis_OH_ZoomOutBaseV2", false) then
			Interface.SaveBoolean("Artemis_OH_ZoomOutBaseV2", true)
			gs.self.barOffsetY       = 0
			gs.player.barOffsetY     = 0
			OverheadText.NameOffsetY = 0
			if Interface.SaveNumber then
				Interface.SaveNumber("Artemis_OH_self_barOffsetY", 0)
				Interface.SaveNumber("Artemis_OH_player_barOffsetY", 0)
				Interface.SaveNumber("Artemis_OH_NameOffsetY", 0)
			end
		end
	end

	OverheadText.ShowSpellName      = (gs.self.spellMode == 2 or gs.player.spellMode == 2 or gs.npc.spellMode == 2)
	OverheadText.DisableOtherSpells = (gs.player.spellMode == 0 and gs.npc.spellMode == 0)
	Interface.ShowSpellName         = OverheadText.ShowSpellName
	Interface.DisableSpells         = OverheadText.DisableOtherSpells
	Interface.noPoisonOthers        = not OverheadText.FilterPoisonSpam
end

function OverheadText.SyncEngineFlags()
	local gs = OverheadText.GroupSettings
	local anyOverheadChat = gs.self.chat or gs.player.chat or gs.npc.chat
		or (gs.self.spellMode > 0) or (gs.player.spellMode > 0) or (gs.npc.spellMode > 0)
		or gs.self.castBar or gs.player.castBar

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

	if changed and UserSettingsChanged then
		pcall(UserSettingsChanged)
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
		g[key] = tonumber(value) or 0
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber(saveKey, g[key])
		end
	end

	OverheadText.ShowSpellName      = (OverheadText.GroupSettings.self.spellMode == 2 or OverheadText.GroupSettings.player.spellMode == 2 or OverheadText.GroupSettings.npc.spellMode == 2)
	OverheadText.DisableOtherSpells = (OverheadText.GroupSettings.player.spellMode == 0 and OverheadText.GroupSettings.npc.spellMode == 0)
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

function OverheadText.GetSpellAliveMode()
	return OverheadText.SpellAliveMode or 0
end

function OverheadText.SetSpellAliveMode(mode)
	local m = math.floor((tonumber(mode) or 0) + 0.5)
	if m < 0 or m > 2 then m = 0 end
	OverheadText.SpellAliveMode = m
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_OH_SpellAliveMode", m)
	end
end

function OverheadText.GetSpellAliveSec()
	return tonumber(OverheadText.SpellAliveSec) or 1.50
end

function OverheadText.SetSpellAliveSec(sec, autoSwitchToSlider)
	local raw   = tonumber(sec) or 1.50
	local steps = math.floor(((math.max(OverheadText.SPELL_TIME_MIN, math.min(OverheadText.SPELL_TIME_MAX, raw)) - OverheadText.SPELL_TIME_MIN) / 0.05) + 0.5)
	local clean = tonumber(string.format("%.2f", OverheadText.SPELL_TIME_MIN + steps * 0.05)) or 1.50
	clean       = math.max(OverheadText.SPELL_TIME_MIN, math.min(OverheadText.SPELL_TIME_MAX, clean))

	OverheadText.SpellAliveSec = clean
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_OH_SpellAliveCentisec", math.floor(clean * 100 + 0.5))
	end
	if autoSwitchToSlider and OverheadText.SpellAliveMode ~= OverheadText.SPELL_ALIVE_SLIDER then
		OverheadText.SetSpellAliveMode(OverheadText.SPELL_ALIVE_SLIDER)
	end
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

local function GetEffectiveNameScreenOffsetY()
	local off  = tonumber(OverheadText.NameOffsetY) or 0
	local base = tonumber(OverheadText.NAME_BASE_SCREEN_Y) or 22
	return math.floor(base - (off * 1.24) + 0.5)
end

local function GetEffectiveNameScale()
	return (tonumber(OverheadText.OverhedTextSize) or 1.0) * ((tonumber(OverheadText.NameScalePct) or 100) / 100.0)
end

function OverheadText.GetNameOffsetY()
	return tonumber(OverheadText.NameOffsetY) or 0
end

function OverheadText.RefreshAllNameAnchors()
	local nameScreenY = GetEffectiveNameScreenOffsetY()
	local effScale    = GetEffectiveNameScale()
	local playerId    = GetPlayerId()
	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		local nameSlot   = OverheadText.MobileNameSlot[mobileId]
		local windowName = "OverheadTextWindow_" .. tostring(mobileId)
		if nameSlot and DoesWindowNameExist(nameSlot) and DoesWindowNameExist(windowName) then
			local screenDx    = GetEffectiveMobileScreenDx(mobileId)
			local nameAnchorX = screenDx / math.max(0.1, effScale)
			local curScale    = (WindowGetScale and tonumber(WindowGetScale(nameSlot))) or 1.0
			local nCache      = OverheadText.NameAnchorCache[mobileId]
			if not nCache then
				nCache = {}
				OverheadText.NameAnchorCache[mobileId] = nCache
			end
			if math.abs(curScale - effScale) > 0.001 or nCache.effScale ~= effScale then
				WindowSetScale(nameSlot, effScale)
				RefitExistingNameLabel(mobileId, nameSlot)
			end
			WindowClearAnchors(nameSlot)
			WindowAddAnchor(nameSlot, "bottom", windowName, "bottom", nameAnchorX, nameScreenY)
			nCache.offsetY  = nameScreenY
			nCache.effScale = effScale
			nCache.screenDx = screenDx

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

function OverheadText.SetNameOffsetY(val)
	local cleanVal = math.floor((tonumber(val) or 0) + 0.5)
	cleanVal = math.max(OverheadText.NAME_OFFSET_MIN, math.min(OverheadText.NAME_OFFSET_MAX, cleanVal))
	if OverheadText.NameOffsetY == cleanVal then return end

	OverheadText.NameOffsetY = cleanVal
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_OH_NameOffsetY", cleanVal)
	end

	OverheadText.EnsureSelfWindow()
	OverheadText.RefreshAllNameAnchors()
end

function OverheadText.GetNameScalePct()
	return math.floor((tonumber(OverheadText.NameScalePct) or 100) + 0.5)
end

function OverheadText.SetNameScalePct(pct)
	local cleanPct = math.max(60, math.min(160, math.floor((tonumber(pct) or 100) + 0.5)))
	if OverheadText.NameScalePct == cleanPct then return end

	OverheadText.NameScalePct    = cleanPct
	OverheadText.NameAnchorCache = {}
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_OH_NameScalePct", cleanPct)
	end

	OverheadText.EnsureSelfWindow()
	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		if OverheadText.ChatData[mobileId] and OverheadText.ChatData[mobileId].showName then
			OverheadText.UpdateName(mobileId)
		end
	end
end

local function GetEffectiveBarOffsetY(mobileId)
	local group = OverheadText.GetMobileGroup(mobileId)
	if group == "self" then
		return OverheadText.GroupSettings.self.barOffsetY or 0
	elseif group == "player" then
		return OverheadText.GroupSettings.player.barOffsetY or 0
	end
	return 0
end

local function GetEffectiveBarScreenOffsetY(mobileId)
	return (OverheadText.BAR_BASE_SCREEN_Y or 44) - GetEffectiveBarOffsetY(mobileId)
end

function OverheadText.GetBarOffsetY(group)
	local g = OverheadText.GroupSettings[group]
	return (g and tonumber(g.barOffsetY)) or 0
end

function OverheadText.RefreshGroupBarAnchors(group)
	local screenOffsetY = (OverheadText.BAR_BASE_SCREEN_Y or 44) - OverheadText.GetBarOffsetY(group)
	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		if OverheadText.GetMobileGroup(mobileId) == group then
			local holderWin = OverheadText.MobileBarSlot[mobileId]
			if holderWin and DoesWindowNameExist(holderWin) then
				local screenDx    = GetEffectiveMobileScreenDx(mobileId)
				local holderScale = (WindowGetScale and tonumber(WindowGetScale(holderWin))) or OverheadText.OverhedTextSize or 1.0
				local barAnchorX  = screenDx / math.max(0.1, holderScale)
				local barsWin     = holderWin .. "Bars"
				if DoesWindowNameExist(barsWin) then
					WindowClearAnchors(barsWin)
					WindowAddAnchor(barsWin, "bottom", holderWin, "bottom", barAnchorX, screenOffsetY)
				end
				if OverheadText.BarCache[mobileId] then
					OverheadText.BarCache[mobileId].offsetY  = screenOffsetY
					OverheadText.BarCache[mobileId].screenDx = screenDx
				end
			end
			OverheadText.UpdateOverheadAnchors(mobileId)
		end
	end
end

function OverheadText.SetBarOffsetY(group, val)
	local g = OverheadText.GroupSettings[group]
	if not g or (group ~= "self" and group ~= "player") then return end

	local cleanVal = math.floor((tonumber(val) or 0) + 0.5)
	cleanVal = math.max(OverheadText.BAR_OFFSET_MIN, math.min(OverheadText.BAR_OFFSET_MAX, cleanVal))
	if g.barOffsetY == cleanVal then return end

	g.barOffsetY = cleanVal
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_OH_" .. tostring(group) .. "_barOffsetY", cleanVal)
	end

	if group == "self" then
		OverheadText.EnsureSelfWindow()
	end
	OverheadText.RefreshGroupBarAnchors(group)
end

function OverheadText.ResetAllOffsets()
	local gs = OverheadText.GroupSettings
	if gs and gs.self then gs.self.barOffsetY = 0 end
	if gs and gs.player then gs.player.barOffsetY = 0 end
	OverheadText.NameOffsetY     = 0
	OverheadText.NameAnchorCache = {}
	OverheadText.BarCache        = {}

	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_OH_self_barOffsetY", 0)
		Interface.SaveNumber("Artemis_OH_player_barOffsetY", 0)
		Interface.SaveNumber("Artemis_OH_NameOffsetY", 0)
	end
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_OH_ZoomOutBaseV2", true)
	end

	OverheadText.EnsureSelfWindow()
	OverheadText.RefreshAllNameAnchors()
	OverheadText.RefreshGroupBarAnchors("self")
	OverheadText.RefreshGroupBarAnchors("player")
end

function OverheadText.SetClickableNames(enabled)
	OverheadText.clickableNames = (enabled == true)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_OverheadClickableNames", OverheadText.clickableNames)
	end
	local playerId = GetPlayerId()
	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		local lbl = OverheadText.MobileNameSlot[mobileId] or ("OverheadTextWindow_" .. tostring(mobileId) .. "Name")
		if DoesWindowNameExist(lbl) and WindowSetHandleInput then
			WindowSetHandleInput(lbl, (mobileId ~= playerId) and OverheadText.clickableNames)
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
		WindowSetTintColor(barsWin .. "MPFill",  56, 189, 248)
		WindowSetAlpha(barsWin .. "MPFill",      0.96)
		WindowSetTintColor(barsWin .. "STFill",  250, 204, 21)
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
		WindowSetTintColor(castWin .. "Border", 12, 18, 28)
		WindowSetAlpha(castWin .. "Border",     0.95)
		WindowSetTintColor(castWin .. "BG",     16, 22, 34)
		WindowSetAlpha(castWin .. "BG",         0.90)
		local lblScale = baseScale * ohScale * 0.72
		if DoesWindowNameExist(castWin .. "Label") then
			WindowSetScale(castWin .. "Label", lblScale)
		end
		if DoesWindowNameExist(castWin .. "Shadow") then
			WindowSetScale(castWin .. "Shadow", lblScale)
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
		pcall(DetachWindowFromWorldObject, mobileId, holderWin)
		table.insert(OverheadText.FreeBarSlots, holderWin)
	end
	return true
end

local function AcquireBarHolder(mobileId)
	local existing = OverheadText.MobileBarSlot[mobileId]
	if existing and DoesWindowNameExist(existing) then
		return existing, false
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
		local playerId = GetPlayerId()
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

	AttachWindowToWorldObject(mobileId, holderWin)
	WindowSetScale(holderWin, OverheadText.OverhedTextSize)
	WindowSetDimensions(holderWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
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
	if WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[mobileId] then
		visualState = tonumber(WindowData.HealthBarColor[mobileId].VisualStateId) or 0
	end
	if visualState == 1 then
		return 34, 197, 94 -- Poison Neon Green
	elseif visualState == 2 then
		return 234, 179, 8 -- Mortal / Cursed Gold
	end

	if isSelf then
		return 225, 62, 72 -- Ruby Red (matches PlayerHUD HP crystal bar)
	end

	local notoIdx = ResolveMobileNotoriety(mobileId)

	if NameColor and NameColor.Notoriety then
		if notoIdx == NameColor.Notoriety.INVULNERABLE then
			return 250, 204, 21 -- Invulnerable Amber Gold
		elseif notoIdx == NameColor.Notoriety.FRIEND or (MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId)) then
			return 16, 185, 129 -- Friendly / Pet Emerald
		elseif notoIdx == NameColor.Notoriety.INNOCENT then
			return 56, 189, 248 -- Innocent Sky Blue
		end
	end
	return 225, 62, 72 -- Hostile / Neutral Crimson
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

	-- Case A: Self (OFF / HP Only / HP + Mana + Stamina)
	if group == "self" then
		local mode  = gs.self.statusMode or 0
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

		local curHP = tonumber(ps.CurrentHealth) or 0
		local curMP = tonumber(ps.CurrentMana) or 0
		local maxMP = math.max(1, tonumber(ps.MaxMana) or 1)
		local curST = tonumber(ps.CurrentStamina) or 0
		local maxST = math.max(1, tonumber(ps.MaxStamina) or 1)

		local hpR, hpG, hpB = ResolveOverheadHPColor(mobileId, true)
		local hpColorKey    = hpR * 65536 + hpG * 256 + hpB
		local cache         = OverheadText.BarCache[mobileId]
		if not cache then
			cache = {}
			OverheadText.BarCache[mobileId] = cache
		end

		local modeChanged = (cache.mode ~= mode)
		local isThree     = (mode >= 2)
		if modeChanged then
			cache.mode = mode
			WindowSetDimensions(barsWin, OverheadText.BAR_OUTER_W, isThree and 19 or 7)
			WindowSetShowing(barsWin .. "MPTrack", isThree)
			WindowSetShowing(barsWin .. "STTrack", isThree)
			if not isThree then
				WindowSetShowing(barsWin .. "MPFill", false)
				WindowSetShowing(barsWin .. "STFill", false)
			end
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

		if isThree then
			local mpW = math.floor(OverheadText.BAR_INNER_W * math.max(0.0, math.min(1.0, curMP / maxMP)) + 0.5)
			if cache.mpW ~= mpW then
				cache.mpW = mpW
				SetSingleBarFill(barsWin .. "MPFill", curMP / maxMP)
			end
			local stW = math.floor(OverheadText.BAR_INNER_W * math.max(0.0, math.min(1.0, curST / maxST)) + 0.5)
			if cache.stW ~= stW then
				cache.stW = stW
				SetSingleBarFill(barsWin .. "STFill", curST / maxST)
			end
		end

		WindowSetScale(holderWin, OverheadText.OverhedTextSize)
		WindowSetDimensions(holderWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)

		local screenOffsetY = GetEffectiveBarScreenOffsetY(mobileId)
		local screenDx      = GetEffectiveMobileScreenDx(mobileId)
		local offsetChanged = (cache.offsetY ~= screenOffsetY) or (cache.screenDx ~= screenDx)
		if offsetChanged then
			local holderScale = (WindowGetScale and tonumber(WindowGetScale(holderWin))) or OverheadText.OverhedTextSize or 1.0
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

	-- Hide HP bar while notoriety is still unset (NONE) on Frame 0, and on invulnerable yellow
	-- NPCs (bankers, town vendors, player vendors, quest givers) so towns stay uncluttered.
	local noto = ResolveMobileNotoriety(mobileId)
	if NameColor and NameColor.Notoriety and (noto == NameColor.Notoriety.INVULNERABLE or noto == NameColor.Notoriety.NONE) then
		if noto == NameColor.Notoriety.INVULNERABLE then
			ReleaseMobileStatusSubscription(mobileId)
		end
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

	WindowSetScale(holderWin, OverheadText.OverhedTextSize)
	WindowSetDimensions(holderWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)

	local screenOffsetY = GetEffectiveBarScreenOffsetY(mobileId)
	local screenDx      = GetEffectiveMobileScreenDx(mobileId)
	local offsetChanged = (cache.offsetY ~= screenOffsetY) or (cache.screenDx ~= screenDx)
	if offsetChanged then
		local holderScale = (WindowGetScale and tonumber(WindowGetScale(holderWin))) or OverheadText.OverhedTextSize or 1.0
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
	if not wasVis or modeChanged or offsetChanged then
		OverheadText.UpdateOverheadAnchors(mobileId)
	end
end

local function SetCastBarLabel(castWin, str, r, g, b)
	local wStr = W(str)
	if DoesWindowNameExist(castWin .. "Shadow") then
		LabelSetText(castWin .. "Shadow", wStr)
		LabelSetTextColor(castWin .. "Shadow", 0, 0, 0)
	end
	if DoesWindowNameExist(castWin .. "Label") then
		LabelSetText(castWin .. "Label", wStr)
		LabelSetTextColor(castWin .. "Label", r or 255, g or 255, b or 255)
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

function OverheadText.StartCastBar(mobileId, spellId, spellName, duration, spellColor, isNoTarget)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end

	-- If replacing an existing cast on the same mobile, clear any superseded cast-synced chant
	if OverheadText.ActiveCasts[mobileId] then
		ShortenCastSyncedChat(mobileId, 0)
	end

	local group = OverheadText.GetMobileGroup(mobileId)
	if group == "self" then
		if not OverheadText.GroupSettings.self.castBar then return end
	elseif group == "player" then
		if not OverheadText.GroupSettings.player.castBar then return end
	else
		return
	end

	local windowName = "OverheadTextWindow_" .. tostring(mobileId)
	if not DoesWindowNameExist(windowName) then
		SystemData.DynamicWindowId = mobileId
		CreateWindowFromTemplate(windowName, "OverheadTextWindow", "Root")
		AttachWindowToWorldObject(mobileId, windowName)
	end
	StyleOverheadSubWindows(mobileId, windowName)

	local castWin = windowName .. "Cast"
	if not DoesWindowNameExist(castWin) then return end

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
		state         = "casting",
		holdTimer     = 0,
		lastFillW     = -1,
		lastSecTenths = -1,
	}

	WindowSetTintColor(castWin .. "Border", math.floor(r * 0.65), math.floor(g * 0.65), math.floor(b * 0.65))
	WindowSetTintColor(castWin .. "Fill", r, g, b)
	WindowSetAlpha(castWin .. "Fill", 0.92)
	WindowSetDimensions(castWin .. "Fill", 2, OverheadText.CAST_INNER_H)
	WindowSetShowing(castWin .. "Fill", true)
	SetCastBarLabel(castWin, string.format("%s %.1fs", tostring(spellName or "Spell"), dur), 248, 250, 255)

	if not WindowGetShowing(castWin) then
		WindowSetShowing(castWin, true)
		OverheadText.UpdateOverheadAnchors(mobileId)
	end
end

function OverheadText.FizzleCastBar(mobileId)
	ShortenCastSyncedChat(mobileId, 0.42)

	local cast = OverheadText.ActiveCasts[mobileId]
	if not cast or cast.state == "fizzle" then return end

	cast.state     = "fizzle"
	cast.holdTimer = 0.42

	local castWin = "OverheadTextWindow_" .. tostring(mobileId) .. "Cast"
	if DoesWindowNameExist(castWin) then
		WindowSetTintColor(castWin .. "Border", 220, 48, 48)
		WindowSetTintColor(castWin .. "Fill",   220, 48, 48)
		WindowSetDimensions(castWin .. "Fill",  OverheadText.CAST_INNER_W, OverheadText.CAST_INNER_H)
		WindowSetShowing(castWin .. "Fill",     true)
		SetCastBarLabel(castWin, "Fizzle!", 255, 210, 210)
	end
end

function OverheadText.HideCastBar(mobileId)
	OverheadText.ActiveCasts[mobileId] = nil
	ShortenCastSyncedChat(mobileId, 0)
	local castWin = "OverheadTextWindow_" .. tostring(mobileId) .. "Cast"
	if DoesWindowNameExist(castWin) and WindowGetShowing(castWin) then
		WindowSetShowing(castWin, false)
		OverheadText.UpdateOverheadAnchors(mobileId)
	end
end

function OverheadText.OnPlayerSpellRequest(spellId)
	spellId = tonumber(spellId) or 0
	if spellId <= 0 then return end

	EnsureSpellDictionary()
	OverheadText.LastRequestedSpell.id   = spellId
	OverheadText.LastRequestedSpell.time = NowTime()

	-- Wordless Bushido / Ninjitsu spells do not emit an overhead powerword, so start Self Cast Bar directly
	local wl = WORDLESS_CAST_SPELLS[spellId]
	if wl and OverheadText.GroupSettings.self.castBar then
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
	local needSelf = (gs.nameMode == 2) or (gs.statusMode > 0) or (OverheadText.ActiveCasts[playerId] ~= nil)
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
			if selfHolder and DoesWindowNameExist(selfHolder) and not IsWindowProjectedFromOrigin(selfHolder) then
				AttachWindowToWorldObject(playerId, selfHolder)
				WindowSetShowing(selfHolder, true)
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
	elseif group == "player" then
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

function OverheadText.ApplyNamePolicy(mobileId)
	local cData = OverheadText.ChatData[mobileId]
	if not cData then return end

	local mode = GetEffectiveNameMode(mobileId)
	if mode <= 0 then
		cData.showName = false
		OverheadText.HideName(mobileId)
	else
		cData.showName = true
		local playerId = GetPlayerId()
		local hostWin  = "OverheadTextWindow_" .. tostring(mobileId)
		if mobileId == playerId and DoesWindowNameExist(hostWin) and not IsWindowProjectedFromOrigin(hostWin) then
			EnsureSelfHostAttached(playerId, hostWin)
		end
		OverheadText.UpdateName(mobileId)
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
	OverheadText.GroupFinal = {}
	OverheadText.GroupCache = {}
	for mobileId, _ in pairs(OverheadText.ActiveIdList) do
		local group = OverheadText.GetMobileGroup(mobileId)
		if (group == "self" and not gs.self.castBar)
			or (group == "player" and not gs.player.castBar)
			or group == "npc" then
			OverheadText.HideCastBar(mobileId)
		end
		OverheadText.ApplyNamePolicy(mobileId)
		OverheadText.UpdateStatusBars(mobileId)
		OverheadText.UpdateOverheadAnchors(mobileId)
	end
end

function OverheadText.Initialize()
	local this     = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local mobileId = SystemData.DynamicWindowId
	if not this or not mobileId then return end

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
		showName       = (GetEffectiveNameMode(mobileId) > 0),
	}

	RegisterWindowData(WindowData.MobileName.Type, mobileId)
	local playerId = GetPlayerId()
	if mobileId ~= playerId then
		EnsureMobileStatusSubscription(mobileId)
	end

	WindowSetShowing(this .. "Name",  false)
	WindowSetShowing(this .. "Cast",  false)
	WindowSetShowing(this .. "Chat1", false)
	WindowSetShowing(this .. "Chat2", false)
	WindowSetShowing(this .. "Chat3", false)
	WindowSetScale(this, OverheadText.OverhedTextSize)
	WindowSetDimensions(this, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)

	if mobileId ~= playerId then
		OverheadText.PendingQuestCheckIds[mobileId] = true
	end

	StyleOverheadSubWindows(mobileId, this)
	OverheadText.ApplyNamePolicy(mobileId)
	OverheadText.UpdateStatusBars(mobileId)
end

function OverheadText.Shutdown()
	local this     = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local mobileId = this and WindowGetId(this) or nil
	if not mobileId then return end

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
	OverheadText.PropsChecked[mobileId]         = nil
	CleanupPendingPropsCheck(mobileId)

	if OverheadText.mouseOverId == mobileId then
		OverheadText.NameOnMouseOverEnd()
	end

	DetachWindowFromWorldObject(mobileId, "OverheadTextWindow_" .. mobileId)
	ReleaseBarHolder(mobileId)
	ReleaseNameSlot(mobileId)

	local qWin = "QuestMarker_" .. mobileId
	if DoesWindowNameExist(qWin) then
		DetachWindowFromWorldObject(mobileId, qWin)
		DestroyWindow(qWin)
	end
	OverheadText.QuestMarkers[mobileId] = nil

	ReleaseMobileStatusSubscription(mobileId)

	local playerId        = GetPlayerId()
	local currentTargetId = (TargetWindow and TargetWindow.TargetId) or (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId) or 0
	local inUse = (mobileId == playerId)
		or (mobileId == currentTargetId)
		or (MobileHealthBar and MobileHealthBar.HasWindow and MobileHealthBar.HasWindow(mobileId))
		or (PartyHealthBar and PartyHealthBar.HasWindowById and PartyHealthBar.HasWindowById(mobileId))
		or (MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId))
	if not inUse then
		UnregisterWindowData(WindowData.MobileName.Type, mobileId)
	end

	if DamageWindow and DamageWindow.DamageArray and not inUse then
		DamageWindow.DamageArray[mobileId] = nil
	end
end

function OverheadText.HandleMobileNameUpdate()
	local id = WindowData and WindowData.UpdateInstanceId
	if not id or not OverheadText.ActiveIdList[id] then return end
	OverheadText.GetMobileGroup(id)
	OverheadText.ApplyNamePolicy(id)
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
	if not id or not OverheadText.ActiveIdList[id] then return end

	local prevGroup = OverheadText.GroupCache[id]
	local newGroup  = OverheadText.GetMobileGroup(id)
	local cData     = OverheadText.ChatData[id]
	local mode      = GetEffectiveNameMode(id)

	if newGroup ~= prevGroup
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
				cData.showName = true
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
				OverheadText.ActiveFadeIds[mobileId] = (GetEffectiveNameMode(mobileId) ~= 2) and true or nil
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
	end
	if sfind(wstring.sub(display, 3), L" The ") then
		display = wstring.gsub(display, L" The ", L"\nThe ", 1)
	end
	if not skipLabelSet and DoesWindowNameExist(labelName) then
		if windowName == "TargetWindow" then
			LabelSetText(labelName, display)
		else
			FitCenteredLabel(labelName, display, 420, 64, 26, 36)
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
		WindowSetScale(labelName, effNameScale)
		WindowSetShowing(labelName, shouldShow)
		WindowSetFontAlpha(labelName, OverheadText.FadeTimeId[mobileId] or 1.0)

		local notoIdx      = ResolveMobileNotoriety(mobileId)
		local nr, ng, nb   = ResolveNameColorRGB(mobileId, notoIdx)
		ApplyLabelColorGuaranteed(labelName, nr, ng, nb)

		local display  = (data and OverheadText.ChangelingNameCheck(data, windowName, mobileId, true)) or rawMobName
		if mobileId == playerId and Artemis and Artemis.ResolvePlayerStreamerAlias then
			display = Artemis.ResolvePlayerStreamerAlias(display, mobileId)
		end
		local _, nameH = FitCenteredLabel(labelName, display, 420, 64, 26, 36)
		ApplyLabelColorGuaranteed(labelName, nr, ng, nb)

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
	elseif mobileId ~= playerId and data == nil and mStat == nil then
		ReleaseBarHolder(mobileId)
		ReleaseNameSlot(mobileId)
		DestroyWindow(windowName)
		local qWin = "QuestMarker_" .. mobileId
		if DoesWindowNameExist(qWin) then
			DetachWindowFromWorldObject(mobileId, qWin)
			DestroyWindow(qWin)
		end
		OverheadText.QuestMarkers[mobileId] = nil
	end
end

----------------------------------------------------------------
-- 6. Per-Frame Delta-Time Update (Active-Set Only!)
----------------------------------------------------------------
function OverheadText.Update(timePassed)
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

	for mobileId, cast in pairs(OverheadText.ActiveCasts) do
		local windowName = "OverheadTextWindow_" .. tostring(mobileId)
		local castWin    = windowName .. "Cast"
		if not DoesWindowNameExist(castWin) then
			OverheadText.ActiveCasts[mobileId] = nil
		elseif mobileId == playerId and IsPlayerDead and IsPlayerDead() then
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
				WindowSetTintColor(castWin .. "Border", 52, 211, 153)
				WindowSetTintColor(castWin .. "Fill",   34, 197, 94)
				WindowSetDimensions(castWin .. "Fill",  OverheadText.CAST_INNER_W, OverheadText.CAST_INNER_H)
				SetCastBarLabel(castWin, cast.name, 235, 255, 245)
			else
				local ratio = math.max(0.02, math.min(1.0, cast.elapsed / cast.duration))
				local fillW = math.max(2, math.floor(OverheadText.CAST_INNER_W * ratio + 0.5))
				if fillW ~= cast.lastFillW then
					cast.lastFillW = fillW
					WindowSetDimensions(castWin .. "Fill", fillW, OverheadText.CAST_INNER_H)
				end
				local remTenths = math.max(0, math.ceil((cast.duration - cast.elapsed) * 10 - 0.001))
				if remTenths ~= cast.lastSecTenths then
					cast.lastSecTenths = remTenths
					SetCastBarLabel(castWin, string.format("%s %.1fs", cast.name, remTenths / 10.0), 248, 250, 255)
				end
			end
		else
			cast.holdTimer = (cast.holdTimer or 0) - dt
			if cast.holdTimer <= 0 then
				OverheadText.HideCastBar(mobileId)
			end
		end
	end

	-- 2. Throttled 2.0s QuestMarker distance check & pending inspection
	OverheadText.QuestMarkerDelta = OverheadText.QuestMarkerDelta + dt
	if OverheadText.QuestMarkerDelta >= 2.0 then
		OverheadText.QuestMarkerDelta = 0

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
					if OverheadText.ActiveIdList[mobileId] then
						OverheadText.PendingQuestCheckIds[mobileId] = true
					end
				end
			end
		end

		for mobileId, _ in pairs(OverheadText.PendingQuestCheckIds) do
			if OverheadText.ActiveIdList[mobileId] then
				local data = WindowData and WindowData.MobileName and WindowData.MobileName[mobileId]
				if data then
					CheckQuestMarkerOnce(mobileId, data)
				end
			else
				OverheadText.PendingQuestCheckIds[mobileId] = nil
			end
		end
	end

	-- 2b. Throttled 0.25s async ItemProperties resolution for non-finalized humanoid mobiles (0.00ms when empty)
	if next(OverheadText.PendingPropsIds) ~= nil then
		OverheadText.PropsCheckDelta = (OverheadText.PropsCheckDelta or 0) + dt
		if OverheadText.PropsCheckDelta >= 0.25 then
			OverheadText.PropsCheckDelta = 0
			local now = NowTime()
			for mobileId, reqTime in pairs(OverheadText.PendingPropsIds) do
				if not OverheadText.ActiveIdList[mobileId] then
					CleanupPendingPropsCheck(mobileId)
				else
					local prevGroup = OverheadText.GroupCache[mobileId]
					local arrived, _ = InspectMobilePropsForNPC(mobileId)
					if arrived then
						OverheadText.GroupFinal[mobileId] = nil
						local newGroup = OverheadText.GetMobileGroup(mobileId)
						if newGroup ~= prevGroup then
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
						local newGroup = OverheadText.GetMobileGroup(mobileId)
						OverheadText.GroupFinal[mobileId]   = true
						if newGroup ~= prevGroup or GetEffectiveNameMode(mobileId) == 2 then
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

	-- 4. Per-Mobile Frame-Rate Independent Name Fade (iterates ONLY mobiles with nameMode == 1!)
	for mobileId, _ in pairs(OverheadText.ActiveFadeIds) do
		local alpha = OverheadText.FadeTimeId[mobileId]
		if alpha == nil or not OverheadText.ActiveIdList[mobileId] or GetEffectiveNameMode(mobileId) ~= 1 then
			OverheadText.ActiveFadeIds[mobileId] = nil
		else
			local t = (OverheadText.TimePassed[mobileId] or 0) + dt
			OverheadText.TimePassed[mobileId] = t
			if t > OverheadText.FadeStartTime then
				alpha = alpha - (dt * OverheadText.FadeSpeedPerSec)
				OverheadText.FadeTimeId[mobileId] = alpha
				if alpha <= 0.02 then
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
	OverheadText.FadeTimeId[mobileId]    = nil
	OverheadText.TimePassed[mobileId]    = nil
	OverheadText.ActiveFadeIds[mobileId] = nil

	ReleaseNameSlot(mobileId)
	OverheadText.UpdateOverheadAnchors(mobileId)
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

	-- Stack CastBar -> Chat1 -> Chat2 -> Chat3 cleanly above the head on OverheadTextWindow.
	-- Both Status Bars (OverheadBarHolder_N) and Names (OverheadNameSlot_N) live in standalone
	-- pooled Root windows so lowering either toward torso/feet (-100..+40) NEVER distorts
	-- OverheadTextWindow bounds or pushes Cast/Chat into the sky, while preserving 100% clickability!
	local prevWin   = windowName
	local prevPoint = "bottom"
	local gapY      = 0

	if barsVisible then
		WindowSetScale(holderWin, OverheadText.OverhedTextSize)
		WindowSetDimensions(holderWin, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
		StyleBarHolder(holderWin)
		local screenOffsetY = GetEffectiveBarScreenOffsetY(mobileId)
		local barsWin       = holderWin .. "Bars"
		if DoesWindowNameExist(barsWin) then
			local cache = OverheadText.BarCache[mobileId]
			if not cache or cache.offsetY ~= screenOffsetY or cache.screenDx ~= screenDx then
				local holderScale = (WindowGetScale and tonumber(WindowGetScale(holderWin))) or OverheadText.OverhedTextSize or 1.0
				local barAnchorX  = screenDx / math.max(0.1, holderScale)
				WindowClearAnchors(barsWin)
				WindowAddAnchor(barsWin, "bottom", holderWin, "bottom", barAnchorX, screenOffsetY)
				if cache then
					cache.offsetY  = screenOffsetY
					cache.screenDx = screenDx
				end
			end
		end
		local barH = (OverheadText.BarCache[mobileId] and OverheadText.BarCache[mobileId].mode == 2) and 19 or 7
		gapY = math.min(gapY, (screenOffsetY - barH) - 2)
	end

	if nameSlot and DoesWindowNameExist(nameSlot) then
		local nameScreenY  = GetEffectiveNameScreenOffsetY()
		local effNameScale = GetEffectiveNameScale()
		local curNameScale = (WindowGetScale and tonumber(WindowGetScale(nameSlot))) or 1.0
		local nCache       = OverheadText.NameAnchorCache[mobileId]
		if not nCache then
			nCache = {}
			OverheadText.NameAnchorCache[mobileId] = nCache
		end
		local scaleChanged  = (math.abs(curNameScale - effNameScale) > 0.001) or (nCache.effScale ~= effNameScale)
		local anchorChanged = scaleChanged or (nCache.offsetY ~= nameScreenY) or (nCache.screenDx ~= screenDx)
		if scaleChanged then
			WindowSetScale(nameSlot, effNameScale)
			RefitExistingNameLabel(mobileId, nameSlot)
		end
		if anchorChanged then
			local nameAnchorX = screenDx / math.max(0.1, effNameScale)
			nCache.offsetY    = nameScreenY
			nCache.effScale   = effNameScale
			nCache.screenDx   = screenDx
			WindowClearAnchors(nameSlot)
			WindowAddAnchor(nameSlot, "bottom", windowName, "bottom", nameAnchorX, nameScreenY)
		end
		if nameVisible then
			local nameH   = nCache.nameH or 26
			local scaleR  = effNameScale / math.max(0.1, tonumber(OverheadText.OverhedTextSize) or 1.0)
			local scaledH = math.floor(nameH * scaleR + 0.5)
			gapY = math.min(gapY, (nameScreenY - scaledH) - 4)
		end
	end

	if castVisible then
		WindowClearAnchors(castWin)
		WindowAddAnchor(castWin, prevPoint, prevWin, "bottom", hostAnchorX, gapY)
		prevWin   = castWin
		prevPoint = "top"
		gapY      = -4
	end

	if DoesWindowNameExist(chat1) then
		local chat1AnchorX = (prevWin == windowName) and hostAnchorX or 0
		WindowClearAnchors(chat1)
		WindowAddAnchor(chat1, prevPoint, prevWin, "bottom", chat1AnchorX, gapY)
	end
	if DoesWindowNameExist(chat2) then
		WindowClearAnchors(chat2)
		WindowAddAnchor(chat2, "top", chat1, "bottom", 0, -2)
	end
	if DoesWindowNameExist(chat3) then
		WindowClearAnchors(chat3)
		WindowAddAnchor(chat3, "top", chat2, "bottom", 0, -2)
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
local function ResolveNameEventMobileId()
	local this = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not this then return 0, nil end
	local id = WindowGetId(this)
	if id and id ~= 0 then
		return id, this
	end
	local parent = WindowGetParent(this)
	return (parent and WindowGetId(parent)) or 0, this
end

function OverheadText.NameOnLClick()
	local mobileId = ResolveNameEventMobileId()
	if not mobileId or mobileId == 0 then return end

	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		HandleSingleLeftClkTarget(mobileId)
		return
	end

	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE and IsMobile(mobileId) then
		if HealthBarManager and HealthBarManager.OnBeginDragHealthBar then
			HealthBarManager.OnBeginDragHealthBar(mobileId)
		end
	end
end

function OverheadText.OnLButtonUp()
	local mobileId = ResolveNameEventMobileId()
	if not mobileId or mobileId == 0 then return end

	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		DragSlotDropObjectToObject(mobileId)
	end
end

function OverheadText.NameOnDblClick()
	local mobileId = ResolveNameEventMobileId()
	if mobileId and mobileId ~= 0 then
		UserActionUseItem(mobileId, false)
	end
end

function OverheadText.NameOnRClick()
	local mobileId = ResolveNameEventMobileId()
	if mobileId and mobileId ~= 0 and IsMobile(mobileId) then
		if not SystemData.DragItem or SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE then
			RequestContextMenu(mobileId)
		end
	end
end

function OverheadText.NameOnMouseOver()
	local mobileId, this = ResolveNameEventMobileId()
	if not mobileId or mobileId == 0 or not this or not ItemProperties then return end

	ItemProperties.SetActiveItem({
		windowName = this,
		itemId     = mobileId,
		itemType   = WindowData.ItemProperties.TYPE_ITEM,
	})
	OverheadText.mouseOverId = mobileId
end

function OverheadText.NameOnMouseOverEnd()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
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
	local isSpell = (spell ~= nil)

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

	-- Resolve spell cast duration & trigger Overhead Cast Progress Bar ("詠唱中ゲージ")
	local spellCastDur      = 1.25
	local spellHasTarget    = false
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
			spellCastDur   = (SpellsInfo and SpellsInfo.GetSpellSpeed and SpellsInfo.GetSpellSpeed(reqId)) or 1.25
			spellHasTarget = (resolvedEntry.notarget ~= true)
			if groupCfg.castBar then
				OverheadText.StartCastBar(sourceId, reqId, resolvedEntry.name or spell.name, spellCastDur, resolvedEntry.color or spell.color, resolvedEntry.notarget == true)
			elseif OverheadText.SpellAliveMode == OverheadText.SPELL_ALIVE_CASTBAR then
				ShortenCastSyncedChat(sourceId, 0)
			end
		elseif group == "player" then
			spellCastDur = GetEstimatedOtherPlayerSpellSpeed(spell.id)
			if groupCfg.castBar then
				OverheadText.StartCastBar(sourceId, spell.id, spell.name, spellCastDur, spell.color, true)
			elseif OverheadText.SpellAliveMode == OverheadText.SPELL_ALIVE_CASTBAR then
				ShortenCastSyncedChat(sourceId, 0)
			end
		else
			spellCastDur = GetEstimatedOtherPlayerSpellSpeed(spell.id)
		end
		if Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OnOverheadText then
			pcall(Artemis.OneOnReferee.OnOverheadText, sourceId, trimmed, resolvedSpellForReferee, spellCastDur)
		end
	end

	-- Per-Group Filtering for Spell Chant vs Regular Chat
	if isSpell then
		if (groupCfg.spellMode or 2) <= 0 then
			return
		end
	else
		if not groupCfg.chat then
			return
		end
	end

	local displayWText = rawWText
	if isSpell and (groupCfg.spellMode or 2) >= 2 and spell.name and not string.find(senderText, "%[", 1, true) then
		displayWText = rawWText .. W(" [" .. tostring(spell.name) .. "]")
	end

	local windowName = "OverheadTextWindow_" .. sourceId
	if not DoesWindowNameExist(windowName) then
		SystemData.DynamicWindowId = sourceId
		CreateWindowFromTemplate(windowName, "OverheadTextWindow", "Root")
		AttachWindowToWorldObject(sourceId, windowName)
		WindowSetScale(windowName, OverheadText.OverhedTextSize)
		WindowSetDimensions(windowName, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
		OverheadText.ApplyNamePolicy(sourceId)
		OverheadText.UpdateStatusBars(sourceId)
	end

	if not OverheadText.ChatData[sourceId] then
		OverheadText.ActiveIdList[sourceId] = true
		OverheadText.ChatData[sourceId] = {
			numVisibleChat = 0,
			timePassed     = { [1] = nil, [2] = nil, [3] = nil },
			maxLife        = { [1] = nil, [2] = nil, [3] = nil },
			castSync       = { [1] = nil, [2] = nil, [3] = nil },
			hasTarget      = { [1] = nil, [2] = nil, [3] = nil },
			showName       = (GetEffectiveNameMode(sourceId) > 0),
		}
	end

	-- Re-attach if C++ temporarily detached/hid player/object overhead window across Login/Recall/Gate/Teleport
	if not WindowGetShowing(windowName) or (sourceId == playerId and not IsWindowProjectedFromOrigin(windowName)) then
		AttachWindowToWorldObject(sourceId, windowName)
		WindowSetShowing(windowName, true)
	end
	WindowSetScale(windowName, OverheadText.OverhedTextSize)
	WindowSetDimensions(windowName, OverheadText.HOST_WIN_W, OverheadText.HOST_WIN_H)
	local srcHolder = OverheadText.MobileBarSlot[sourceId]
	if srcHolder and DoesWindowNameExist(srcHolder) and (not WindowGetShowing(srcHolder) or (sourceId == playerId and not IsWindowProjectedFromOrigin(srcHolder))) then
		AttachWindowToWorldObject(sourceId, srcHolder)
		WindowSetShowing(srcHolder, true)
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

	-- Compute per-line lifetime: Regular Chat vs Spell Chant (0 = CastBar Sync, 1 = Slider 0.20..4.00s, 2 = Same as Chat)
	local lineMaxLife   = OverheadText.OverheadAlive
	local lineCastSync  = false
	local lineHasTarget = false
	if isSpell then
		local sMode = OverheadText.SpellAliveMode or 0
		if sMode == OverheadText.SPELL_ALIVE_CASTBAR then
			lineMaxLife   = math.max(0.25, spellCastDur) + 0.16
			lineCastSync  = (group == "self" or group == "player")
			lineHasTarget = (group == "self" and spellHasTarget)
		elseif sMode == OverheadText.SPELL_ALIVE_SLIDER then
			lineMaxLife = math.max(OverheadText.SPELL_TIME_MIN, math.min(OverheadText.SPELL_TIME_MAX, tonumber(OverheadText.SpellAliveSec) or 1.50))
		else
			lineMaxLife = OverheadText.OverheadAlive
		end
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
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local id         = windowName and WindowGetId(windowName) or 0
	if id ~= 0 then
		OverheadText.ChatData[id]      = nil
		OverheadText.ActiveChatIds[id] = nil
	end
end
