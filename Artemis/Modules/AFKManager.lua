----------------------------------------------------------------
-- Artemis Hide-Safe AFK & Anti-Disconnect Action Module
-- File: Modules/AFKManager.lua
--
-- Features:
-- 1. Action ID 5704 (Icon 890005) registered in ActionsWindow ("行動")
--    and draggable onto any Hotbar slot (also compatible with Cepa's
--    OverheadBar.ToggleAFK() callback).
-- 2. Hide-Safe Silent Keep-Alive Engine:
--    Uses unguarded 0xB8 Character Profile Request (REQUEST_OPEN_CHAR_PROFILE)
--    and Profile Update (UpdateCharProfile) packets. Unlike speech/cast/skill
--    calls (which either break Hiding or are blocked by UOSA.exe's C++ input
--    guard 0x004c2be0 inside Lua timers), 0xB8 sends real bi-directional
--    packets from any timer, makes zero sound, and NEVER breaks Hiding/Stealth!
-- 3. Automatic Initial Hiding (Skill 21) when toggled ON from a Hotbar/UI click.
-- 4. Client-Only Local Overhead Timer ([AFK MM:SS]) via SendOverheadText.
-- 5. Artemis Floating AFK Status Banner ("ArtemisAFKBanner") + ControlBar
--    [AFK] quick button + Hotbar Slot live timer & right-click context menu.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.AFK = Artemis.AFK or {}

local AFK = Artemis.AFK

AFK.ACTION_ID     = 5704
AFK.ICON_ID       = 890005
AFK.BannerName    = "ArtemisAFKBanner"

-- Runtime State
AFK.Enabled                    = false
AFK.Elapsed                    = 0
AFK.KeepAliveDelta             = 0
AFK.OverheadDelta              = 0
AFK.AutoHideDelta              = 0
AFK.KeepAliveCount             = 0
AFK.AckCount                   = 0
AFK.WaitingProfileAck          = false
AFK.VendorSearchState          = "UNKNOWN" -- "UNKNOWN" | "CHECKING" | "UNAVAILABLE" | "READY"
AFK.VendorSearchAlarmFired     = false
AFK.VendorSearchWasUnavailable = false
AFK.VendorSearchProbeDelta     = 0
AFK.VendorSearchPrevCombatWait = false
AFK._AlarmTimerIds             = {}

-- Configurable Settings (Persisted via Interface.SaveBoolean / SaveNumber)
AFK.KeepAliveInterval          = 180 -- Default 180s (3 minutes)
AFK.OverheadInterval           = 15  -- Every 15s local overhead text
AFK.AutoHideInterval           = 12  -- Every 12s auto-hide check
AFK.AutoHide                   = true
AFK.ShowOverhead               = true
AFK.ChatLog                    = true
AFK.ShowBanner                 = true
AFK.VendorSearchAlarm          = true

local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	return StringToWString(tostring(str or ""))
end

----------------------------------------------------------------
-- 1. Settings Persistence & Player State Helpers
----------------------------------------------------------------
function AFK.LoadSettings()
	if not Interface then return end
	if Interface.LoadBoolean then
		AFK.AutoHide          = Interface.LoadBoolean("Artemis_AFK_AutoHide", true)
		AFK.ShowOverhead      = Interface.LoadBoolean("Artemis_AFK_ShowOverhead", true)
		AFK.ChatLog           = Interface.LoadBoolean("Artemis_AFK_ChatLog", true)
		AFK.ShowBanner        = Interface.LoadBoolean("Artemis_AFK_ShowBanner", true)
		AFK.VendorSearchAlarm = Interface.LoadBoolean("Artemis_AFK_VendorAlarm", true)
	end
	if Interface.LoadNumber then
		local iv = tonumber(Interface.LoadNumber("Artemis_AFK_Interval", 180)) or 180
		if iv < 30 then iv = 30 elseif iv > 600 then iv = 600 end
		AFK.KeepAliveInterval = iv
	end
end

function AFK.SaveSettings()
	if not Interface then return end
	if Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_AFK_AutoHide", AFK.AutoHide == true)
		Interface.SaveBoolean("Artemis_AFK_ShowOverhead", AFK.ShowOverhead == true)
		Interface.SaveBoolean("Artemis_AFK_ChatLog", AFK.ChatLog == true)
		Interface.SaveBoolean("Artemis_AFK_ShowBanner", AFK.ShowBanner == true)
		Interface.SaveBoolean("Artemis_AFK_VendorAlarm", AFK.VendorSearchAlarm == true)
	end
	if Interface.SaveNumber then
		Interface.SaveNumber("Artemis_AFK_Interval", tonumber(AFK.KeepAliveInterval) or 180)
	end
end

function AFK.IsPlayerHidden()
	-- 1012 = Hidden/Stealth, 1036 = Invisibility, 1149 = Shadowjump
	if BuffDebuff and BuffDebuff.BuffWindowId then
		if BuffDebuff.BuffWindowId[1012] or BuffDebuff.BuffWindowId[1036] or BuffDebuff.BuffWindowId[1149] then
			return true
		end
	end
	if WindowData and WindowData.BuffDebuff then
		if WindowData.BuffDebuff[1012] or WindowData.BuffDebuff[1036] or WindowData.BuffDebuff[1149] then
			return true
		end
	end
	return false
end

function AFK.FormatTimeString(sec)
	local totalSec = math.max(0, math.floor(tonumber(sec) or AFK.Elapsed or 0))
	local mins = math.floor(totalSec / 60)
	local secs = totalSec % 60
	return string.format("%02d:%02d", mins, secs)
end

function AFK.FormatTimeWString(sec)
	return StringToWString(AFK.FormatTimeString(sec))
end

----------------------------------------------------------------
-- 1.5 Vendor Search Availability Monitor & 1-Time Alarm (BUG-485)
----------------------------------------------------------------
local function GetCombatLogoutRemainSec()
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local canLogoutAt = (Interface and tonumber(Interface.CanLogout)) or 0
	local rem = canLogoutAt - now
	if rem > 1.0 then
		return math.ceil(rem)
	end
	return 0
end

local function IsVendorSearchMaintWaitActive()
	local vs = Artemis and Artemis.VendorSearch
	return (vs and vs.State and vs.State.maintWaitActive == true) == true
end

-- BUG-571: Detect already-open server Vendor Search gumps (999112 search / 999113 results)
local function IsVendorSearchGumpOpen()
	if not GumpData or not GumpData.Gumps or not DoesWindowNameExist then
		return false
	end
	local g912 = GumpData.Gumps[999112]
	if g912 and type(g912.windowName) == "string" and g912.windowName ~= "" and DoesWindowNameExist(g912.windowName) then
		return true
	end
	local g913 = GumpData.Gumps[999113]
	if g913 and type(g913.windowName) == "string" and g913.windowName ~= "" and DoesWindowNameExist(g913.windowName) then
		return true
	end
	return false
end

function AFK.CancelPendingAlarmTimers()
	if AFK._AlarmTimerIds and Artemis and Artemis.Scheduler and Artemis.Scheduler.CancelAfter then
		for i = 1, #AFK._AlarmTimerIds do
			pcall(Artemis.Scheduler.CancelAfter, AFK._AlarmTimerIds[i])
		end
	end
	AFK._AlarmTimerIds = {}
end

function AFK.PlayVendorSearchReadyAlarm()
	if not AFK.VendorSearchAlarm or type(PlaySound) ~= "function" then
		return
	end
	AFK.CancelPendingAlarmTimers()

	local function playChime(soundId)
		local loc = WindowData and WindowData.PlayerLocation
		local px = (loc and tonumber(loc.x)) or 0
		local py = (loc and tonumber(loc.y)) or 0
		local pz = (loc and tonumber(loc.z)) or 0
		pcall(PlaySound, 1, soundId, px, py, pz)
	end

	-- Ascending 3-tone chime (498 -> +0.14s 503 -> +0.28s 531)
	playChime(498)
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.After then
		local t1 = Artemis.Scheduler.After(0.14, function()
			if AFK.Enabled then playChime(503) end
		end)
		local t2 = Artemis.Scheduler.After(0.28, function()
			if AFK.Enabled then playChime(531) end
		end)
		if t1 then AFK._AlarmTimerIds[#AFK._AlarmTimerIds + 1] = t1 end
		if t2 then AFK._AlarmTimerIds[#AFK._AlarmTimerIds + 1] = t2 end
	end
end

function AFK.ProbeVendorSearch()
	if not AFK.Enabled then return false end
	if DoesWindowNameExist and DoesWindowNameExist("ContextMenu") and WindowGetShowing and WindowGetShowing("ContextMenu") then
		return false
	end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId <= 0 then return false end
	if ContextMenu and ContextMenu.RequestSilentProbe then
		AFK.VendorSearchProbeDelta = 0
		return ContextMenu.RequestSilentProbe(playerId, 2.5) == true
	end
	return false
end

local function ApplyVendorSearchAvailability(isReady)
	if not AFK.Enabled then return end
	local prevState = AFK.VendorSearchState
	if isReady then
		local becameReady = (prevState == "UNAVAILABLE") or (AFK.VendorSearchWasUnavailable == true)
		AFK.VendorSearchState = "READY"
		AFK.VendorSearchProbeDelta = 0
		if becameReady and not AFK.VendorSearchAlarmFired then
			AFK.VendorSearchAlarmFired = true
			AFK.VendorSearchWasUnavailable = false
			AFK.PlayVendorSearchReadyAlarm()
			if AFK.ChatLog and WindowUtils and WindowUtils.ChatPrint then
				WindowUtils.ChatPrint(
					W("[AFKログ] ベンダー検索が可能になりました！"),
					SystemData.ChatLogFilters.SYSTEM
				)
			end
		end
	else
		AFK.VendorSearchState = "UNAVAILABLE"
		AFK.VendorSearchWasUnavailable = true
		AFK.VendorSearchAlarmFired = false
	end
	AFK.UpdateBannerUI()
end

function AFK.OnPlayerContextMenuUpdated(menuItems)
	if not AFK.Enabled or type(menuItems) ~= "table" or #menuItems == 0 then return end
	local isSelfMenu = false
	local isReady = false
	for i = 1, #menuItems do
		local item = menuItems[i]
		if item then
			local rc  = tonumber(item.returnCode) or 0
			local tid = tonumber(item.tid) or 0
			if rc == 1016 or tid == 1154679 then
				isSelfMenu = true
				local flg = math.floor(tonumber(item.flags) or 0)
				if (flg % 2) == 0 then
					isReady = true
				end
				break
			elseif rc == 520 or rc == 508 or rc == 416 or rc == 418
				or rc == 915 or rc == 918 or rc == 1013 or rc == 1014
				or rc == 801 or rc == 1010 or tid == 3006123 or tid == 3006145 then
				isSelfMenu = true
			end
		end
	end
	-- BUG-571: Guard against foreign (NPC/pet/object) context menus overwriting self Vendor Search state
	if not isSelfMenu then return end
	ApplyVendorSearchAvailability(isReady)
end

function AFK.NotifyVendorSearchReady()
	if not AFK.Enabled then return end
	ApplyVendorSearchAvailability(true)
end

----------------------------------------------------------------
-- 2. Hide-Safe Silent Keep-Alive Engine (0xB8 Profile Packets)
----------------------------------------------------------------
function AFK.SendSilentKeepAlive(isManual)
	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	if playerId == 0 then
		return
	end

	AFK.KeepAliveCount    = (AFK.KeepAliveCount or 0) + 1
	AFK.WaitingProfileAck = true
	local countStr = StringToWString(tostring(AFK.KeepAliveCount))
	local timeStr  = AFK.FormatTimeWString(AFK.Elapsed)

	-- Packet 1: Unguarded Character Profile Request (0xB8 Mode 0)
	-- Has ZERO C++ input-context guard (0x004f0170), sends a real packet to the
	-- UO server from any Lua timer, makes no sound, and never breaks Hiding!
	if SystemData and SystemData.ActiveObject and SystemData.Events and SystemData.Events.REQUEST_OPEN_CHAR_PROFILE then
		local prevActiveId = SystemData.ActiveObject.Id
		SystemData.ActiveObject.Id = playerId
		BroadcastEvent(SystemData.Events.REQUEST_OPEN_CHAR_PROFILE)
		SystemData.ActiveObject.Id = prevActiveId
	end

	-- Packet 2: Unguarded Character Profile Update (0xB8 Mode 1)
	-- Only sent when neither ProfileWindow nor ArtemisProfileWindow is open so we
	-- never clobber user edits.
	local sentUpdate = false
	local profileOpen = (DoesWindowNameExist("ProfileWindow") and WindowGetShowing("ProfileWindow"))
		or (DoesWindowNameExist("ArtemisProfileWindow") and WindowGetShowing("ArtemisProfileWindow"))
	if not profileOpen and UpdateCharProfile and WindowData.CharProfile and WindowData.CharProfile.Id == playerId and WindowData.CharProfile.Info then
		UpdateCharProfile(playerId, WindowData.CharProfile.Info)
		sentUpdate = true
	end

	if (AFK.ChatLog or isManual) and WindowUtils and WindowUtils.ChatPrint then
		local modeDetail = sentUpdate and W("0xB8 ProfileReq+Update送信") or W("0xB8 ProfileReq送信")
		WindowUtils.ChatPrint(
			W("[AFKログ] KeepAlive送信 #") .. countStr .. W(" (経過 ") .. timeStr .. W(" / ") .. modeDetail .. W(")"),
			SystemData.ChatLogFilters.SYSTEM
		)
	end

	AFK.UpdateBannerUI()
end

function AFK.OnUpdateCharProfile()
	if not AFK.WaitingProfileAck then
		return
	end
	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	if playerId == 0 then
		return
	end
	if WindowData.CharProfile and WindowData.CharProfile.Id == playerId then
		AFK.WaitingProfileAck = false
		AFK.AckCount = (AFK.AckCount or 0) + 1

		local profileOpen = (DoesWindowNameExist("ProfileWindow") and WindowGetShowing("ProfileWindow"))
			or (DoesWindowNameExist("ArtemisProfileWindow") and WindowGetShowing("ArtemisProfileWindow"))
		local sentWrite = false
		if not profileOpen and UpdateCharProfile and WindowData.CharProfile.Info then
			UpdateCharProfile(playerId, WindowData.CharProfile.Info)
			sentWrite = true
		end

		if AFK.ChatLog and WindowUtils and WindowUtils.ChatPrint then
			local countStr = StringToWString(tostring(AFK.KeepAliveCount or 1))
			local timeStr  = AFK.FormatTimeWString(AFK.Elapsed)
			local writeStr = sentWrite and W(" + 0xB8 ProfileUpdate送信完了") or L""
			WindowUtils.ChatPrint(
				W("[AFKログ] サーバー応答確認 #") .. countStr .. W(" (経過 ") .. timeStr .. W(" / UPDATE_CHAR_PROFILE受信") .. writeStr .. W(")"),
				SystemData.ChatLogFilters.SYSTEM
			)
		end

		AFK.UpdateBannerUI()
	end
end

function AFK.ShowLocalOverhead()
	if not AFK.ShowOverhead or not WindowUtils or not WindowUtils.SendOverheadText then
		return
	end
	local timeStr  = AFK.FormatTimeWString(AFK.Elapsed)
	local stateStr = AFK.IsPlayerHidden() and W(" (ハイド維持中)") or W(" (離席中)")
	-- Client-side only overhead text (never sends speech packet to server -> never breaks Hiding)
	WindowUtils.SendOverheadText(W("[AFK ") .. timeStr .. stateStr .. W("]"), 1152, true)
end

----------------------------------------------------------------
-- 3. Toggle AFK & Initial Hiding Execution
----------------------------------------------------------------
function AFK.TryExecuteHiding(isInitial)
	-- BUG-028: Only run Hiding on explicit user-triggered AFK start (C++ blocks timer skill calls)
	if not isInitial or not AFK.AutoHide or AFK.IsPlayerHidden() then
		return false
	end
	-- Skip if character has 0 Hiding skill (ServerId 21)
	if WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData[21] then
		local dyn = WindowData.SkillDynamicData[21]
		local val = math.max(tonumber(dyn.TempSkillValue) or 0, tonumber(dyn.RealSkillValue) or 0)
		if val <= 0 then
			return false
		end
	end
	local isDead    = IsPlayerDead and IsPlayerDead()
	local isCasting = Interface and Interface.CurrentSpell and Interface.CurrentSpell.casting
	local hasCursor = WindowData and WindowData.Cursor and WindowData.Cursor.target == true
	if isDead or isCasting or hasCursor then
		return false
	end

	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode and UserActionToggleWarMode then
		pcall(UserActionToggleWarMode)
	end
	if UserActionUseSkill then
		-- Suppress pre-call Lua cooldown hook; real C++-accepted Hiding fires SKILL_USE_REQUEST
		local prevSuppress = HotbarSystem and HotbarSystem._SuppressSkillCd
		if HotbarSystem then HotbarSystem._SuppressSkillCd = true end
		pcall(UserActionUseSkill, 21) -- ServerId 21 = Hiding
		if HotbarSystem then HotbarSystem._SuppressSkillCd = prevSuppress end
		if isInitial and AFK.ChatLog and WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFKログ] 開始時ハイド実行 (UserActionUseSkill(21))"),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
		return true
	end
	return false
end

function AFK.SetEnabled(enable)
	AFK.Enabled                    = (enable == true)
	AFK.Elapsed                    = 0
	AFK.KeepAliveDelta             = 0
	AFK.OverheadDelta              = 0
	AFK.AutoHideDelta              = 0
	AFK.KeepAliveCount             = 0
	AFK.AckCount                   = 0
	AFK.WaitingProfileAck          = false
	AFK.VendorSearchState          = "UNKNOWN"
	AFK.VendorSearchAlarmFired     = false
	AFK.VendorSearchWasUnavailable = false
	AFK.VendorSearchProbeDelta     = 0
	AFK.VendorSearchPrevCombatWait = false
	AFK.CancelPendingAlarmTimers()

	if AFK.Enabled then
		-- Execute initial Hiding immediately while still inside the Hotbar/Button UserAction context
		AFK.TryExecuteHiding(true)
		AFK.SendSilentKeepAlive(false)
		AFK.ShowLocalOverhead()

		-- BUG-485: Initialize Vendor Search availability monitor
		local gumpOpen = GumpData and GumpData.Gumps and GumpData.Gumps[999112] ~= nil
		local combatRem = GetCombatLogoutRemainSec()
		AFK.VendorSearchPrevCombatWait = (combatRem > 0)
		if gumpOpen then
			AFK.VendorSearchState = "READY"
		else
			AFK.VendorSearchState = "CHECKING"
			if combatRem > 0 then
				AFK.VendorSearchWasUnavailable = true
			end
			AFK.ProbeVendorSearch()
		end

		if WindowUtils and WindowUtils.ChatPrint then
			local autoHideMsg = AFK.AutoHide and W("ON") or W("OFF")
			local ivMsg = StringToWString(tostring(AFK.KeepAliveInterval))
			WindowUtils.ChatPrint(
				W("[AFKモード] ON (ハイド維持・自動切断防止 / 送信間隔: ") .. ivMsg .. W("秒 / 開始時ハイド: ") .. autoHideMsg .. W(")"),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	else
		if WindowUtils and WindowUtils.SendOverheadText then
			WindowUtils.SendOverheadText(W("[AFK 解除]"), 68, true)
		end
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(W("[AFKモード] OFF"), SystemData.ChatLogFilters.SYSTEM)
		end
	end

	AFK.UpdateAllVisuals()
end

function AFK.Toggle()
	AFK.SetEnabled(not AFK.Enabled)
end

----------------------------------------------------------------
-- 4. Periodic 1-Second Tick (Zero Per-Frame Overhead!)
----------------------------------------------------------------
function AFK.OnOneSecondTick()
	if not AFK.Enabled then
		return
	end

	local dt = 1.0
	AFK.Elapsed                = AFK.Elapsed + dt
	AFK.KeepAliveDelta         = AFK.KeepAliveDelta + dt
	AFK.OverheadDelta          = AFK.OverheadDelta + dt
	AFK.VendorSearchProbeDelta = (AFK.VendorSearchProbeDelta or 0) + dt

	-- 1. Periodic Silent Server Keep-Alive (0xB8)
	local didKeepAlive = false
	if AFK.KeepAliveDelta >= (AFK.KeepAliveInterval or 180) then
		AFK.KeepAliveDelta = 0
		AFK.SendSilentKeepAlive(false)
		didKeepAlive = true
	end

	-- 2. Periodic Local Client-Only Overhead Timer
	if AFK.OverheadDelta >= (AFK.OverheadInterval or 15) then
		AFK.OverheadDelta = 0
		AFK.ShowLocalOverhead()
	end

	-- 3. [BUG-485 / BUG-571] Vendor Search Availability Monitor (zero polling once READY; shares VendorSearchManager maint probe)
	if AFK.VendorSearchState ~= "READY" and IsVendorSearchGumpOpen() then
		AFK.NotifyVendorSearchReady()
	end
	local inCombatWait = (GetCombatLogoutRemainSec() > 0)
	if AFK.VendorSearchPrevCombatWait and not inCombatWait then
		-- Combat logout cooldown just cleared -> probe immediately
		AFK.VendorSearchProbeDelta = 999
	elseif (not AFK.VendorSearchPrevCombatWait) and inCombatWait then
		-- Re-entered combat during AFK -> mark unavailable so next clearance alerts once
		AFK.VendorSearchState          = "UNAVAILABLE"
		AFK.VendorSearchWasUnavailable = true
		AFK.VendorSearchAlarmFired     = false
	end
	AFK.VendorSearchPrevCombatWait = inCombatWait

	if AFK.VendorSearchState == "CHECKING" then
		if AFK.VendorSearchProbeDelta >= 3 then
			AFK.ProbeVendorSearch()
		end
	elseif AFK.VendorSearchState == "UNAVAILABLE" then
		if not IsVendorSearchMaintWaitActive() and AFK.VendorSearchProbeDelta >= 15 then
			AFK.ProbeVendorSearch()
		end
	elseif AFK.VendorSearchState == "READY" then
		if didKeepAlive and not IsVendorSearchMaintWaitActive() then
			AFK.ProbeVendorSearch()
		end
	end

	-- BUG-028: Periodic timer-based re-hide removed.
	-- UOSA.exe C++ input guard (0x004c2be0) blocks UserActionUseSkill from Lua timers 100%,
	-- so calling it every 12s had zero server effect while triggering fake skill cooldowns.

	AFK.UpdateAllVisuals()
end

----------------------------------------------------------------
-- 5. Floating Status Banner ("ArtemisAFKBanner") & Visual Sync
----------------------------------------------------------------
function AFK.CreateBanner()
	local UI = Artemis.UI
	if not UI then return end
	local win = AFK.BannerName
	if DoesWindowNameExist(win) then return end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	UI.CreateWindow({
		name     = win,
		width    = 438,
		height   = 74,
		point    = "top",
		x        = 0,
		y        = 52,
		visible  = false,
		movable  = true,
		savePos  = true,
		noStripe = true,
		accent   = { r = 16, g = 185, b = 129, a = 1.0 },
		border   = { r = 28, g = 140, b = 105, a = 0.95 },
		onRClick = function()
			AFK.OpenStandaloneContextMenu()
		end,
	})

	UI.CreateLabel(win, win .. "Title", {
		text      = "● AFK 切断防止稼働中 [00:00]",
		x         = 12,
		y         = 7,
		width     = 288,
		height    = 18,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 52, g = 211, b = 153 },
	})

	UI.CreateLabel(win, win .. "Sub", {
		text      = "Keep-Alive(0xB8): 送信 #0 / 応答 #0 | 次回: 180秒後",
		x         = 12,
		y         = 28,
		width     = 288,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 175, g = 190, b = 210 },
	})

	UI.CreateLabel(win, win .. "VendorStatus", {
		text      = "ベンダー検索: 確認中...",
		x         = 12,
		y         = 49,
		width     = 288,
		height    = 18,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 160, g = 180, b = 205 },
	})

	UI.CreateButton(win, win .. "BtnPing", {
		text      = "通信",
		x         = 306,
		y         = 23,
		width     = 54,
		height    = 28,
		fontScale = 0.80,
		style     = "primary",
		noStripe  = true,
		tooltip   = "今すぐ無音Keep-Aliveパケット(0xB8)を手動送信します（ハイドは解除されません）",
		onClick   = function()
			AFK.KeepAliveDelta = 0
			AFK.SendSilentKeepAlive(true)
		end,
		onRClick  = function()
			AFK.OpenStandaloneContextMenu()
		end,
	})

	UI.CreateButton(win, win .. "BtnStop", {
		text      = "AFK解除",
		x         = 364,
		y         = 23,
		width     = 64,
		height    = 28,
		fontScale = 0.80,
		style     = "danger",
		noStripe  = true,
		tooltip   = "クリックでAFKモードを解除します（右クリックでAFK詳細設定）",
		onClick   = function()
			AFK.SetEnabled(false)
		end,
		onRClick  = function()
			AFK.OpenStandaloneContextMenu()
		end,
	})
end

function AFK.UpdateBannerUI()
	local win = AFK.BannerName
	if not AFK.Enabled or not AFK.ShowBanner then
		if DoesWindowNameExist(win) then
			WindowSetShowing(win, false)
		end
		return
	end

	if not DoesWindowNameExist(win) then
		AFK.CreateBanner()
	end
	if not DoesWindowNameExist(win) then return end

	WindowSetShowing(win, true)

	local UI      = Artemis.UI
	local theme   = (Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (theme.IsLightTheme == true)

	local timeStr  = AFK.FormatTimeString(AFK.Elapsed)
	local hidden   = AFK.IsPlayerHidden()
	local stateTag = hidden and " [ハイド維持中]" or " [離席中]"
	local titleCol = hidden
		and (isLight and { r = 5, g = 122, b = 85 } or { r = 52, g = 211, b = 153 })
		or  (isLight and { r = 166, g = 98, b = 0 } or { r = 251, g = 191, b = 36 })

	local titleStr = string.format("● AFK 切断防止 [%s]%s", timeStr, stateTag)
	if UI.FitTextToWidth then
		titleStr = UI.FitTextToWidth(titleStr, nil, 0.80, 286)
	end
	UI.SetText(win .. "Title", titleStr, titleCol)

	local remSec = math.max(0, math.ceil((AFK.KeepAliveInterval or 180) - (AFK.KeepAliveDelta or 0)))
	local subStr = string.format("Keep-Alive: 送信 #%d (応答 #%d) | 次回 %d秒後", AFK.KeepAliveCount or 0, AFK.AckCount or 0, remSec)
	if UI.FitTextToWidth then
		subStr = UI.FitTextToWidth(subStr, nil, 0.72, 286)
	end
	UI.SetText(win .. "Sub", subStr, theme.TextSecondary or (isLight and { r = 82, g = 68, b = 46 } or { r = 175, g = 190, b = 210 }))

	if DoesWindowNameExist(win .. "VendorStatus") then
		local vsStr, vsCol
		if AFK.VendorSearchState == "READY" then
			vsStr = "★ ベンダー検索可能"
			vsCol = isLight and { r = 5, g = 122, b = 85 } or { r = 52, g = 211, b = 153 }
		elseif AFK.VendorSearchState == "UNAVAILABLE" then
			local combatRem = GetCombatLogoutRemainSec()
			if combatRem > 0 then
				vsStr = string.format("ベンダー検索: 待機中 (解除まで約%d秒)", combatRem)
			else
				vsStr = "ベンダー検索: 待機中..."
			end
			vsCol = isLight and { r = 166, g = 98, b = 0 } or { r = 251, g = 191, b = 36 }
		else
			vsStr = "ベンダー検索: 確認中..."
			vsCol = theme.TextSecondary or (isLight and { r = 92, g = 78, b = 56 } or { r = 160, g = 180, b = 205 })
		end
		if UI.FitTextToWidth then
			vsStr = UI.FitTextToWidth(vsStr, nil, 0.78, 286)
		end
		UI.SetText(win .. "VendorStatus", vsStr, vsCol)
	end
end

function AFK.UpdateHotbarSlots()
	if not HotbarSystem or not HotbarSystem.SpecialActions then return end
	local slots = HotbarSystem.SpecialActions[AFK.ACTION_ID]
	if type(slots) ~= "table" then return end

	local timeW = AFK.Enabled and AFK.FormatTimeWString(AFK.Elapsed) or L""

	for element, _ in pairs(slots) do
		if element and DoesWindowNameExist(element) then
			if HotbarSystem.SetSlotAlert then
				HotbarSystem.SetSlotAlert(element, false)
			elseif DoesWindowNameExist(element .. "Alert") then
				WindowSetShowing(element .. "Alert", false)
			end
			if DoesWindowNameExist(element .. "BandageTime") then
				LabelSetText(element .. "BandageTime", timeW)
				if AFK.Enabled then
					LabelSetTextColor(element .. "BandageTime", 80, 255, 180)
				end
			end
			if HotbarSystem.SetSlotFilter then
				if AFK.Enabled then
					HotbarSystem.SetSlotFilter(element, "afk_active", true, { priority = 15, r = 16, g = 185, b = 129, alpha = 0.24 })
				else
					HotbarSystem.SetSlotFilter(element, "afk_active", false)
				end
			end
		end
	end
end

function AFK.UpdateControlBarAndPalette()
	-- Sync ControlBar [AFK] button
	local cbWin = (Artemis.ControlBar and Artemis.ControlBar.WindowName) or "ArtemisControlBar"
	local cbBtn = cbWin .. "BtnAFK"
	if DoesWindowNameExist(cbBtn) and Artemis.UI then
		if AFK.Enabled then
			Artemis.UI.SetButtonStyle(cbBtn, "success", "AFK●")
		else
			Artemis.UI.SetButtonStyle(cbBtn, "default", "AFK")
		end
	end

	-- Sync HotbarManager [AFKモード] button
	local hmWin = (Artemis.HotbarManager and Artemis.HotbarManager.PanelName) or "ArtemisHotbarPanel"
	local hmBtn = hmWin .. "BtnAFKAction"
	if DoesWindowNameExist(hmBtn) and Artemis.UI then
		if AFK.Enabled then
			Artemis.UI.SetButtonStyle(hmBtn, "success", "★ AFK稼働中 (ドラッグ登録)")
		else
			Artemis.UI.SetButtonStyle(hmBtn, "primary", "★ AFK行動 (ドラッグ登録)")
		end
	end
end

function AFK.UpdateAllVisuals()
	AFK.UpdateBannerUI()
	AFK.UpdateHotbarSlots()
	AFK.UpdateControlBarAndPalette()
	if not AFK._RefreshingSettingsUI
		and Artemis.SettingsMenu
		and Artemis.SettingsMenu.RefreshUI
		and DoesWindowNameExist
		and DoesWindowNameExist("SettingsWindow")
		and WindowGetShowing
		and WindowGetShowing("SettingsWindow")
	then
		AFK._RefreshingSettingsUI = true
		pcall(Artemis.SettingsMenu.RefreshUI)
		AFK._RefreshingSettingsUI = false
	end
end

----------------------------------------------------------------
-- 6. Drag-and-Drop Action Helper & 1-Slot Blockbar Spawner
----------------------------------------------------------------
function AFK.BeginDragAction()
	AFK.RegisterActionData()
	if DragSlotSetActionMouseClickData and SystemData and SystemData.UserAction then
		DragSlotSetActionMouseClickData(
			SystemData.UserAction.TYPE_SPEECH_USER_COMMAND,
			AFK.ACTION_ID,
			AFK.ICON_ID
		)
	end
end

function AFK.SpawnAFKBlockbar()
	AFK.RegisterActionData()
	if not HotbarSystem or not HotbarSystem.SpawnNewHotbar then return end
	local newId = HotbarSystem.SpawnNewHotbar(nil, 1)
	if not newId then return end

	local barName = "Hotbar" .. tostring(newId)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(barName .. "_IsBlockbar", false)
	end
	if Artemis.HotbarManager and Artemis.HotbarManager.ApplyHotbarLayout then
		Artemis.HotbarManager.ApplyHotbarLayout(newId, 1, false)
	end

	if HotbarCreateNewAction and SystemData and SystemData.UserAction then
		pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, AFK.ACTION_ID, AFK.ICON_ID, newId, 1)
	end
	if UserActionSpeechSetText then
		pcall(UserActionSpeechSetText, newId, 1, 0, L"script Artemis.AFK.Toggle()")
	end
	if Hotbar and Hotbar.SetHotbarItem then
		pcall(Hotbar.SetHotbarItem, newId, 1)
	end
	AFK.UpdateHotbarSlots()
end

----------------------------------------------------------------
-- 7. Hotbar Tooltip & Right-Click Context Menu Integration
----------------------------------------------------------------
function AFK.BuildTooltipStrings()
	local titleW = W("ハイド維持AFK (自動切断防止)")
	local statusLine
	if AFK.Enabled then
		local hStr = AFK.IsPlayerHidden() and "ハイド維持中" or "離席中"
		local vsTip = "確認中"
		if AFK.VendorSearchState == "READY" then
			vsTip = "利用可能"
		elseif AFK.VendorSearchState == "UNAVAILABLE" then
			vsTip = "待機中"
		end
		statusLine = string.format(
			"【現在: ● 稼働中 (%s / %s)】\nKeep-Alive送信: #%d回 (サーバー応答: #%d回)\nベンダー検索: %s",
			AFK.FormatTimeString(AFK.Elapsed),
			hStr,
			AFK.KeepAliveCount or 0,
			AFK.AckCount or 0,
			vsTip
		)
	else
		statusLine = "【現在: ○ 待機中 (OFF)】"
	end

	local cfgLine = string.format(
		"\n・送信間隔: %d秒ごと (0xB8 無音通信)\n・開始時ハイド: %s / 頭上表示: %s\n・チャット確認ログ: %s / 上部バナー: %s\n・ベンダー検索開通アラーム: %s\n\n[左クリック/キー]: AFK ON/OFF 切替\n[右クリック]: AFK詳細設定メニューを開く",
		AFK.KeepAliveInterval or 180,
		AFK.AutoHide and "ON" or "OFF",
		AFK.ShowOverhead and "ON" or "OFF",
		AFK.ChatLog and "ON" or "OFF",
		AFK.ShowBanner and "ON" or "OFF",
		AFK.VendorSearchAlarm and "ON" or "OFF"
	)
	return titleW, W(statusLine .. cfgLine)
end

function AFK.ShowSlotTooltip(windowName, slotWindow, bindingText)
	if not ItemProperties or not ItemProperties.SetActiveItem then return false end
	local titleW, bodyW = AFK.BuildTooltipStrings()
	if bindingText and bindingText ~= L"" then
		bodyW = bodyW .. L"\n" .. bindingText
	end
	ItemProperties.SetActiveItem({
		windowName = windowName or slotWindow or "ActionsWindow",
		itemId     = AFK.ACTION_ID,
		detail     = ItemProperties.DETAIL_LONG,
		itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
		title      = titleW,
		body       = bodyW,
	})
	return true
end

function AFK.AppendSlotContextMenu(param)
	if not ContextMenu then return end
	param = param or {}

	local toggleLabel = AFK.Enabled
		and W("★ AFKモードを解除する (現在: ON)")
		or  W("★ AFKモードを開始する (現在: OFF)")
	ContextMenu.CreateLuaContextMenuItemWithString(toggleLabel, 0, "artemis_afk_toggle", param, AFK.Enabled == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 今すぐ Keep-Alive を手動送信 (通信テスト)"), 0, "artemis_afk_ping", param, false)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("開始時にハイド (Hiding) を自動実行"),
		0, "artemis_afk_autohide", param, AFK.AutoHide == true
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("頭上にAFK経過時間を表示 (自分のみ・ハイド解除なし)"),
		0, "artemis_afk_overhead", param, AFK.ShowOverhead == true
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("チャットに通信維持 (Keep-Alive) 確認ログを表示"),
		0, "artemis_afk_chatlog", param, AFK.ChatLog == true
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("画面上部にAFK稼働バナーを表示"),
		0, "artemis_afk_banner", param, AFK.ShowBanner == true
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ベンダー検索開通時にアラーム音を鳴らす (1回)"),
		0, "artemis_afk_vendor_alarm", param, AFK.VendorSearchAlarm == true
	)

	local curIv = tonumber(AFK.KeepAliveInterval) or 180
	local ivSub = {
		{ str = W("60秒 (1分間隔)"),          flags = 0, returnCode = "artemis_afk_iv_60",  param = param, pressed = (curIv == 60)  },
		{ str = W("120秒 (2分間隔)"),         flags = 0, returnCode = "artemis_afk_iv_120", param = param, pressed = (curIv == 120) },
		{ str = W("180秒 (3分間隔・推奨)"),   flags = 0, returnCode = "artemis_afk_iv_180", param = param, pressed = (curIv == 180) },
		{ str = W("240秒 (4分間隔)"),         flags = 0, returnCode = "artemis_afk_iv_240", param = param, pressed = (curIv == 240) },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ Keep-Alive 送信間隔 (" .. tostring(curIv) .. "秒)"),
		0, 0, param, false, ivSub
	)

	local SL = Artemis and Artemis.SmartLogout
	local curIwMode = (SL and SL.GetIdleWarnMode and SL.GetIdleWarnMode()) or "dialog"
	local iwSub = {
		{ str = W("モダン警告ダイアログを表示 (残り60秒ゲージ・推奨)"), flags = 0, returnCode = "artemis_afk_iw_dialog",         param = param, pressed = (curIwMode == "dialog") },
		{ str = W("自動でKeep-Alive送信 (ポップアップなし・無音維持)"),  flags = 0, returnCode = "artemis_afk_iw_auto_keepalive", param = param, pressed = (curIwMode == "auto_keepalive") },
		{ str = W("自動でAFKモードをONにする"),                          flags = 0, returnCode = "artemis_afk_iw_auto_afk",       param = param, pressed = (curIwMode == "auto_afk") },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ 無操作警告(19分)受信時の動作"),
		0, 0, param, false, iwSub
	)
	local feOn = Artemis and Artemis.FieldEffect and Artemis.FieldEffect.Settings and Artemis.FieldEffect.Settings.afkEffectEnabled
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ AFKフィールド保護オーラ表示 (エフェクト設定...)"),
		0, "artemis_afk_open_fieldeffect", param, feOn == true
	)
end

function AFK.HandleContextMenuReturnCode(returnCode, param)
	if type(returnCode) ~= "string" or not string.find(returnCode, "^artemis_afk_") then
		return false
	end

	if returnCode == "artemis_afk_toggle" then
		AFK.Toggle()
	elseif returnCode == "artemis_afk_ping" then
		AFK.KeepAliveDelta = 0
		AFK.SendSilentKeepAlive(true)
	elseif returnCode == "artemis_afk_autohide" then
		AFK.AutoHide = not AFK.AutoHide
		AFK.SaveSettings()
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFK設定] 開始時ハイド & 自動再ハイド: ") .. (AFK.AutoHide and W("ON") or W("OFF")),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif returnCode == "artemis_afk_overhead" then
		AFK.ShowOverhead = not AFK.ShowOverhead
		AFK.SaveSettings()
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFK設定] 頭上AFK経過時間表示: ") .. (AFK.ShowOverhead and W("ON") or W("OFF")),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif returnCode == "artemis_afk_chatlog" then
		AFK.ChatLog = not AFK.ChatLog
		AFK.SaveSettings()
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFK設定] チャット通信確認ログ: ") .. (AFK.ChatLog and W("ON") or W("OFF")),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif returnCode == "artemis_afk_banner" then
		AFK.ShowBanner = not AFK.ShowBanner
		AFK.SaveSettings()
		AFK.UpdateBannerUI()
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFK設定] 画面上部AFK稼働バナー表示: ") .. (AFK.ShowBanner and W("ON") or W("OFF")),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif returnCode == "artemis_afk_vendor_alarm" then
		AFK.VendorSearchAlarm = not AFK.VendorSearchAlarm
		AFK.SaveSettings()
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFK設定] ベンダー検索開通アラーム: ") .. (AFK.VendorSearchAlarm and W("ON") or W("OFF")),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif string.find(returnCode, "^artemis_afk_iv_") then
		local sec = tonumber(string.sub(returnCode, 16))
		if sec and sec >= 30 then
			AFK.KeepAliveInterval = sec
			AFK.KeepAliveDelta    = 0
			AFK.SaveSettings()
			AFK.UpdateBannerUI()
			if WindowUtils and WindowUtils.ChatPrint then
				WindowUtils.ChatPrint(
					W("[AFK設定] Keep-Alive 送信間隔: ") .. StringToWString(tostring(sec)) .. W("秒"),
					SystemData.ChatLogFilters.SYSTEM
				)
			end
		end
	elseif string.find(returnCode, "^artemis_afk_iw_") then
		local mode = string.sub(returnCode, 16)
		if Artemis and Artemis.SmartLogout and Artemis.SmartLogout.SetIdleWarnMode then
			Artemis.SmartLogout.SetIdleWarnMode(mode)
			if WindowUtils and WindowUtils.ChatPrint then
				local modeLabel = "モダン警告ダイアログを表示"
				if mode == "auto_keepalive" then
					modeLabel = "自動でKeep-Alive送信 (ポップアップなし)"
				elseif mode == "auto_afk" then
					modeLabel = "自動でAFKモードをON"
				end
				WindowUtils.ChatPrint(
					W("[切断防止設定] 無操作警告(19分)受信時の動作: ") .. W(modeLabel),
					SystemData.ChatLogFilters.SYSTEM
				)
			end
		end
	elseif returnCode == "artemis_afk_spawn_bar" then
		AFK.SpawnAFKBlockbar()
	elseif returnCode == "artemis_afk_open_fieldeffect" then
		if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OpenStudio then
			Artemis.FieldEffect.OpenStudio(5)
		end
	end

	AFK.RegisterActionData()
	return true
end

function AFK.OpenStandaloneContextMenu()
	if not ContextMenu then return end
	ContextMenu.CleanUp()
	local param = { Standalone = true }
	AFK.AppendSlotContextMenu(param)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ 1枠AFKボタンを画面上に新規作成"),
		0, "artemis_afk_spawn_bar", param, false
	)
	ContextMenu.ActivateLuaContextMenu(AFK.HandleContextMenuReturnCode)
end

----------------------------------------------------------------
-- 8. ActionsWindow Registration & Cepa Compatibility Aliases
----------------------------------------------------------------
function AFK.RegisterActionData()
	if not ActionsWindow then return end
	ActionsWindow.ActionData = ActionsWindow.ActionData or {}

	local titleW, bodyW = AFK.BuildTooltipStrings()
	ActionsWindow.ActionData[AFK.ACTION_ID] = {
		type           = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 64,
		inActionWindow = true,
		iconId         = AFK.ICON_ID,
		nameString     = titleW,
		detailString   = bodyW,
		callback       = L"script Artemis.AFK.Toggle()",
	}

	if ActionsWindow.Groups then
		local function ensureInGroup(grpIdx, insertFirst)
			local grp = ActionsWindow.Groups[grpIdx]
			if grp and type(grp.index) == "table" then
				for _, id in ipairs(grp.index) do
					if id == AFK.ACTION_ID then
						return
					end
				end
				if insertFirst then
					table.insert(grp.index, 1, AFK.ACTION_ID)
				else
					table.insert(grp.index, AFK.ACTION_ID)
				end
			end
		end
		-- Group 1 (Items/Abilities - default open page) & Group 15 (Other)
		ensureInGroup(1, true)
		ensureInGroup(15, true)
	end
end

function AFK.Initialize()
	AFK.LoadSettings()
	AFK.RegisterActionData()

	-- Backward compatibility aliases for Hotbars shared with Cepa
	OverheadBar = OverheadBar or {}
	OverheadBar.ToggleAFK = AFK.Toggle
	Actions = Actions or {}
	Actions.ToggleAFK = AFK.Toggle

	-- Listen for server UPDATE_CHAR_PROFILE ack
	if SystemData and SystemData.Events and SystemData.Events.UPDATE_CHAR_PROFILE then
		WindowRegisterEventHandler("Root", SystemData.Events.UPDATE_CHAR_PROFILE, "Artemis.AFK.OnUpdateCharProfile")
	end

	-- Create hidden banner window ready for instant display
	AFK.CreateBanner()

	-- Register 1-second timer tick (zero per-frame overhead)
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("AFKManager1s", "1s", AFK.OnOneSecondTick)
	end

	-- Theme change listener for 7-theme live banner sync
	if Artemis.Theme and type(Artemis.Theme.Listeners) == "table" then
		Artemis.Theme.Listeners["AFKManager"] = function()
			if AFK.Enabled then
				AFK.UpdateBannerUI()
			end
		end
	end

	AFK.UpdateAllVisuals()
end

function AFK.Shutdown()
	AFK.CancelPendingAlarmTimers()
	AFK.VendorSearchState          = "UNKNOWN"
	AFK.VendorSearchAlarmFired     = false
	AFK.VendorSearchWasUnavailable = false
	if Artemis.Theme and type(Artemis.Theme.Listeners) == "table" then
		Artemis.Theme.Listeners["AFKManager"] = nil
	end
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("AFKManager1s")
	end
end

----------------------------------------------------------------
-- BUG-571: Regression Self-Test (Silent Probe Reply / Timeout / Greyed / Open Gump Sync)
----------------------------------------------------------------
function AFK.RunBug571VendorProbeSelfTest()
	local res = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			res.passed = res.passed + 1
			res.checks[#res.checks + 1] = { name = name, ok = true }
		else
			res.failed = res.failed + 1
			res.checks[#res.checks + 1] = { name = name, ok = false }
		end
	end

	-- Save live environment
	local origEnabled        = AFK.Enabled
	local origState          = AFK.VendorSearchState
	local origWasUnavail     = AFK.VendorSearchWasUnavailable
	local origAlarmFired     = AFK.VendorSearchAlarmFired
	local origProbeDelta     = AFK.VendorSearchProbeDelta
	local origPrevCombat     = AFK.VendorSearchPrevCombatWait
	local origKeepDelta      = AFK.KeepAliveDelta
	local origOverDelta      = AFK.OverheadDelta
	local origElapsed        = AFK.Elapsed
	local origChatLog        = AFK.ChatLog
	local origPlayAlarm      = AFK.PlayVendorSearchReadyAlarm
	local origUpdateBanner   = AFK.UpdateBannerUI
	local origUpdateVisuals  = AFK.UpdateAllVisuals
	local origReqCtxMenu     = RequestContextMenu
	local origTime           = Interface and Interface.TimeSinceLogin
	local origPlayerId       = WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId
	local origCM             = WindowData and WindowData.ContextMenu
	local origGumps          = GumpData and GumpData.Gumps
	local origDoesWinExist   = DoesWindowNameExist
	local origWinShowing     = WindowGetShowing
	local origPsp            = ContextMenu and ContextMenu.PendingSilentProbe
	local origSupCnt         = ContextMenu and ContextMenu.SilentSuppressCount
	local origSupOwner       = ContextMenu and ContextMenu.SilentSuppressOwnerId
	local origHideExp        = ContextMenu and ContextMenu.HideMenuExpireAt

	local okRun, runErr = pcall(function()
		local MY_ID = 777123
		local alarmCount = 0
		AFK.Enabled                    = true
		AFK.ChatLog                    = false
		AFK.PlayVendorSearchReadyAlarm = function() alarmCount = alarmCount + 1 end
		AFK.UpdateBannerUI             = function() end
		AFK.UpdateAllVisuals           = function() end
		RequestContextMenu             = function() end

		Interface = Interface or {}
		Interface.TimeSinceLogin = 100.0
		WindowData = WindowData or {}
		WindowData.PlayerStatus = WindowData.PlayerStatus or {}
		WindowData.PlayerStatus.PlayerId = MY_ID
		WindowData.ContextMenu = { hideMenu = 0, objectId = 0, menuItems = {} }
		DoesWindowNameExist = function(n) return n == "MockVSGump999112" end
		WindowGetShowing    = function() return false end

		-- Case 1: Silent probe reply (hideMenu 1 -> 0, ContextMenu.Show() NOT called) -> auto READY + alarm + SilentSuppressCount == 0
		AFK.VendorSearchState          = "UNAVAILABLE"
		AFK.VendorSearchWasUnavailable = true
		AFK.VendorSearchAlarmFired     = false
		ContextMenu.SilentSuppressCount   = 0
		ContextMenu.SilentSuppressOwnerId = 0
		ContextMenu.HideMenuExpireAt      = 0
		ContextMenu.PendingSilentProbe    = nil
		local sent1 = AFK.ProbeVendorSearch()
		-- Simulate UOSA.exe C++ 0x004F0B8A updating menuItems & clearing hideMenu to 0 without firing OnShown
		Interface.TimeSinceLogin = 100.4
		WindowData.ContextMenu.objectId  = MY_ID
		WindowData.ContextMenu.menuItems = {
			{ returnCode = 520,  tid = 3006123, flags = 0 },
			{ returnCode = 1016, tid = 1154679, flags = 0 },
		}
		WindowData.ContextMenu.hideMenu = 0
		ContextMenu.OnFastTick()
		assertCheck(
			sent1 == true
				and AFK.VendorSearchState == "READY"
				and AFK.VendorSearchAlarmFired == true
				and alarmCount == 1
				and (ContextMenu.SilentSuppressCount or 0) == 0
				and ContextMenu.PendingSilentProbe == nil,
			"CASE1_SILENT_PROBE_DIRECT_DETECT_READY_AND_ALARM"
		)

		-- Case 2: Timeout without server reply (now > expireAt) -> PendingSilentProbe cleared, remains UNAVAILABLE (no false READY)
		AFK.VendorSearchState          = "UNAVAILABLE"
		AFK.VendorSearchWasUnavailable = true
		AFK.VendorSearchAlarmFired     = false
		Interface.TimeSinceLogin = 200.0
		AFK.ProbeVendorSearch()
		Interface.TimeSinceLogin = 203.0 -- > 200.0 + 2.5
		ContextMenu.OnFastTick()
		assertCheck(
			ContextMenu.PendingSilentProbe == nil
				and (ContextMenu.SilentSuppressCount or 0) == 0
				and AFK.VendorSearchState == "UNAVAILABLE"
				and AFK.VendorSearchAlarmFired == false,
			"CASE2_TIMEOUT_NO_FALSE_READY"
		)

		-- Case 3: Greyed-out reply (flags = 1) keeps UNAVAILABLE & no alarm
		AFK.VendorSearchState          = "UNAVAILABLE"
		AFK.VendorSearchWasUnavailable = true
		AFK.VendorSearchAlarmFired     = false
		Interface.TimeSinceLogin = 300.0
		AFK.ProbeVendorSearch()
		Interface.TimeSinceLogin = 300.3
		WindowData.ContextMenu.objectId  = MY_ID
		WindowData.ContextMenu.menuItems = {
			{ returnCode = 520,  tid = 3006123, flags = 0 },
			{ returnCode = 1016, tid = 1154679, flags = 1 },
		}
		WindowData.ContextMenu.hideMenu = 0
		ContextMenu.OnFastTick()
		assertCheck(
			AFK.VendorSearchState == "UNAVAILABLE"
				and AFK.VendorSearchAlarmFired == false
				and (ContextMenu.SilentSuppressCount or 0) == 0,
			"CASE3_GREYED_OUT_STAYS_UNAVAILABLE"
		)

		-- Case 4: Open server Vendor Search gump (999112) syncs to READY on OnOneSecondTick
		AFK.VendorSearchState          = "UNAVAILABLE"
		AFK.VendorSearchWasUnavailable = true
		AFK.VendorSearchAlarmFired     = false
		AFK.KeepAliveDelta             = 0
		AFK.OverheadDelta              = 0
		AFK.VendorSearchProbeDelta     = 0
		GumpData = GumpData or { Gumps = {} }
		GumpData.Gumps = { [999112] = { windowName = "MockVSGump999112" } }
		AFK.OnOneSecondTick(1)
		assertCheck(
			AFK.VendorSearchState == "READY" and AFK.VendorSearchAlarmFired == true,
			"CASE4_OPEN_VENDOR_GUMP_SYNCS_READY"
		)
	end)

	-- Restore live environment unconditionally
	AFK.Enabled                    = origEnabled
	AFK.VendorSearchState          = origState
	AFK.VendorSearchWasUnavailable = origWasUnavail
	AFK.VendorSearchAlarmFired     = origAlarmFired
	AFK.VendorSearchProbeDelta     = origProbeDelta
	AFK.VendorSearchPrevCombatWait = origPrevCombat
	AFK.KeepAliveDelta             = origKeepDelta
	AFK.OverheadDelta              = origOverDelta
	AFK.Elapsed                    = origElapsed
	AFK.ChatLog                    = origChatLog
	AFK.PlayVendorSearchReadyAlarm = origPlayAlarm
	AFK.UpdateBannerUI             = origUpdateBanner
	AFK.UpdateAllVisuals           = origUpdateVisuals
	RequestContextMenu             = origReqCtxMenu
	if Interface and origTime ~= nil then Interface.TimeSinceLogin = origTime end
	if WindowData and WindowData.PlayerStatus then WindowData.PlayerStatus.PlayerId = origPlayerId end
	if WindowData then WindowData.ContextMenu = origCM end
	if GumpData then GumpData.Gumps = origGumps end
	DoesWindowNameExist = origDoesWinExist
	WindowGetShowing    = origWinShowing
	if ContextMenu then
		ContextMenu.PendingSilentProbe    = origPsp
		ContextMenu.SilentSuppressCount   = origSupCnt
		ContextMenu.SilentSuppressOwnerId = origSupOwner
		ContextMenu.HideMenuExpireAt      = origHideExp
	end

	if not okRun then
		res.failed = res.failed + 1
		res.checks[#res.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false }
	end
	return res
end
