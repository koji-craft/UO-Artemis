----------------------------------------------------------------
-- Artemis Mouse Hover Target (Pinco-style Shift+Hover / Always)
-- File: Modules/HoverTarget.lua
--
-- Features (BUG-616 / R-01-728):
--   1. Default OFF (0.00ms — completely unregistered from Scheduler when OFF)
--   2. Uses native UOSA.exe API IsShiftDown() for Shift+Hover mode
--   3. Supports both 3D world hover (ItemProperties.CurrentHover) and
--      UI mobile bar hover (Target Dock / Pet Dock / MobileHealthBar /
--      PartyHealthBar / OverheadText) with 0 extra WindowData registrations
--   4. ActionMode: "switch_only" (safe default; never misfires precast)
--      vs "switch_and_cast" (releases active target cursor on hover with
--      150ms debounce + cursor-clear guard)
--   5. TargetScope: "all" / "hostile" / "friendly" with always-on safety
--      guards (self, dead, invulnerable, dragging, text input focus)
--   6. Hotbar Toggle Action 5214 (Icon 890100) remembering LastActiveMode
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.HoverTarget = Artemis.HoverTarget or {}

local HT = Artemis.HoverTarget

HT.SCHEDULER_KEY        = "HoverTargetTick"
HT.PRECAST_DEBOUNCE_SEC = 0.15
HT.SWITCH_DEBOUNCE_SEC  = 0.04

-- Per-character persistence keys
HT.KEY_MODE        = "ArtemisHoverTarget_Mode"
HT.KEY_LAST_ACTIVE = "ArtemisHoverTarget_LastActiveMode"
HT.KEY_ACTION_MODE = "ArtemisHoverTarget_ActionMode"
HT.KEY_SCOPE       = "ArtemisHoverTarget_TargetScope"

-- Runtime settings (safe defaults)
HT.Settings = HT.Settings or {
	Mode           = "off",         -- "off" | "shift" | "always"
	LastActiveMode = "shift",       -- "shift" | "always"
	ActionMode     = "switch_only", -- "switch_only" | "switch_and_cast"
	TargetScope    = "all",         -- "all" | "hostile" | "friendly"
}

-- Runtime state (zero allocation on steady ticks)
HT._initialized        = HT._initialized        or false
HT._schedulerActive    = HT._schedulerActive    or false
HT._uiHoverMobId       = HT._uiHoverMobId       or 0
HT._lastCastMobId      = HT._lastCastMobId      or 0
HT._lastCastAt         = HT._lastCastAt         or 0
HT._lastSwitchMobId    = HT._lastSwitchMobId    or 0
HT._lastSwitchAt       = HT._lastSwitchAt       or 0
HT._waitingCursorClear = HT._waitingCursorClear or false

----------------------------------------------------------------
-- 1. UTF-8 / Clock / Persistence Helpers
----------------------------------------------------------------
local function W(str)
	if type(str) == "wstring" then
		return str
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return towstring(tostring(str or ""))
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

local function GetNow()
	if Artemis and Artemis.DataStore and Artemis.DataStore.Now then
		return tonumber(Artemis.DataStore.Now()) or 0
	end
	if Interface and Interface.TimeSinceLogin then
		return tonumber(Interface.TimeSinceLogin) or 0
	end
	return 0
end

local function LoadStr(key, defaultVal)
	local val = nil
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadString then
		val = Artemis.DataStore.LoadString(key, defaultVal)
	elseif Interface and Interface.LoadString then
		val = Interface.LoadString(key, defaultVal)
	end
	if type(val) == "wstring" then
		val = S(val)
	end
	if type(val) ~= "string" or val == "" then
		return defaultVal
	end
	return val
end

local function SaveStr(key, val)
	local s = tostring(val or "")
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
		Artemis.DataStore.SaveString(key, s)
	elseif Interface and Interface.SaveString then
		Interface.SaveString(key, s)
	end
end

local function NormalizeMode(val)
	local s = string.lower(tostring(val or "off"))
	if s == "shift" or s == "always" or s == "off" then
		return s
	end
	return "off"
end

local function NormalizeActiveMode(val)
	local s = string.lower(tostring(val or "shift"))
	if s == "always" then
		return "always"
	end
	return "shift"
end

local function NormalizeActionMode(val)
	local s = string.lower(tostring(val or "switch_only"))
	if s == "switch_and_cast" then
		return "switch_and_cast"
	end
	return "switch_only"
end

local function NormalizeScope(val)
	local s = string.lower(tostring(val or "all"))
	if s == "hostile" or s == "friendly" or s == "all" then
		return s
	end
	return "all"
end

local function ResetRuntimeState()
	HT._uiHoverMobId       = 0
	HT._lastCastMobId      = 0
	HT._lastCastAt         = 0
	HT._lastSwitchMobId    = 0
	HT._lastSwitchAt       = 0
	HT._waitingCursorClear = false
end

local function SyncScheduler()
	local shouldRun = (HT.Settings.Mode ~= "off")
	if shouldRun then
		if not HT._schedulerActive then
			if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
				Artemis.Scheduler.Register(HT.SCHEDULER_KEY, "fast", HT.OnFastTick)
				HT._schedulerActive = true
			end
		end
	else
		if HT._schedulerActive then
			if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
				Artemis.Scheduler.Unregister(HT.SCHEDULER_KEY)
			end
			HT._schedulerActive = false
		end
		ResetRuntimeState()
	end
end

----------------------------------------------------------------
-- 2. Settings Load / Mutators
----------------------------------------------------------------
function HT.LoadSettings()
	HT.Settings.Mode           = NormalizeMode(LoadStr(HT.KEY_MODE, "off"))
	HT.Settings.LastActiveMode = NormalizeActiveMode(LoadStr(HT.KEY_LAST_ACTIVE, "shift"))
	HT.Settings.ActionMode     = NormalizeActionMode(LoadStr(HT.KEY_ACTION_MODE, "switch_only"))
	HT.Settings.TargetScope    = NormalizeScope(LoadStr(HT.KEY_SCOPE, "all"))
	if HT.Settings.Mode ~= "off" then
		HT.Settings.LastActiveMode = HT.Settings.Mode
	end
end

function HT.GetMode()
	return HT.Settings.Mode or "off"
end

function HT.GetActionMode()
	return HT.Settings.ActionMode or "switch_only"
end

function HT.GetTargetScope()
	return HT.Settings.TargetScope or "all"
end

function HT.SetSetting(key, val)
	if key == "Mode" then
		local m = NormalizeMode(val)
		HT.Settings.Mode = m
		SaveStr(HT.KEY_MODE, m)
		if m ~= "off" then
			HT.Settings.LastActiveMode = m
			SaveStr(HT.KEY_LAST_ACTIVE, m)
		end
		SyncScheduler()
	elseif key == "ActionMode" then
		local am = NormalizeActionMode(val)
		HT.Settings.ActionMode = am
		SaveStr(HT.KEY_ACTION_MODE, am)
	elseif key == "TargetScope" then
		local sc = NormalizeScope(val)
		HT.Settings.TargetScope = sc
		SaveStr(HT.KEY_SCOPE, sc)
	end
end

----------------------------------------------------------------
-- 3. Lightweight UI Hover Notification API (O(1))
----------------------------------------------------------------
function HT.SetUiHoverMobile(mobId)
	if HT.Settings.Mode == "off" then
		return
	end
	local id = tonumber(mobId) or 0
	if id > 0 then
		HT._uiHoverMobId = id
	end
end

function HT.ClearUiHoverMobile(mobId)
	if HT._uiHoverMobId == 0 then
		return
	end
	local id = tonumber(mobId) or 0
	if id <= 0 or HT._uiHoverMobId == id then
		HT._uiHoverMobId = 0
	end
end

----------------------------------------------------------------
-- 4. Safety Guards (Drag / Text Focus / World vs UI / TargetScope)
----------------------------------------------------------------
local function IsDraggingItem()
	if SystemData and SystemData.DragItem then
		local noneType = SystemData.DragItem.TYPE_NONE or 0
		if (tonumber(SystemData.DragItem.DragType) or 0) ~= noneType then
			return true
		end
	end
	return false
end

local function IsTextInputFocused()
	if SingleLineTextEntry and SingleLineTextEntry.IsAnyOpen and SingleLineTextEntry.IsAnyOpen() == true then
		return true
	end
	if WindowHasFocus then
		if DoesWindowNameExist and DoesWindowNameExist("ChatWindowContainerTextInput")
			and WindowHasFocus("ChatWindowContainerTextInput") == true
		then
			return true
		end
		if DoesWindowNameExist and DoesWindowNameExist("ChatWindowRenameWindowText")
			and WindowHasFocus("ChatWindowRenameWindowText") == true
		then
			return true
		end
		if DoesWindowNameExist and DoesWindowNameExist("RenameWindowTextEntryBox")
			and WindowHasFocus("RenameWindowTextEntryBox") == true
		then
			return true
		end
	end
	if ChatWindow and ChatWindow.IsAnyTextInputFocused and ChatWindow.IsAnyTextInputFocused() == true then
		return true
	end
	if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.IsSearchFocused and Artemis.MacroStudio.IsSearchFocused() == true then
		return true
	end
	return false
end

local function GetMouseOverWindowName()
	local raw = SystemData and SystemData.MouseOverWindow
	if type(raw) == "table" then
		return tostring(raw.name or "")
	end
	return tostring(raw or "")
end

local function IsWorldOrOverlayWindow(overWin)
	if type(overWin) ~= "string" or overWin == "" or overWin == "Root"
		or overWin == "WorldView" or overWin == "ResizeWindow" or overWin == "ItemProperties"
	then
		return true
	end
	if string.find(overWin, "^ResizeWindow")
		or string.find(overWin, "^OverheadTextWindow_")
		or string.find(overWin, "^OverheadNameSlot_")
		or string.find(overWin, "^ObjectHandleWindow")
		or string.find(overWin, "^ArtemisField")
		or string.find(overWin, "^ArtemisCast")
		or string.find(overWin, "^ArtemisZoltraak")
		or string.find(overWin, "^DamageWindow")
	then
		return true
	end
	return false
end

local function IsMobileBarWindow(overWin)
	if type(overWin) ~= "string" or overWin == "" then
		return false
	end
	return (string.find(overWin, "^MobileHealthBar_") ~= nil)
		or (string.find(overWin, "^MoSDock_") ~= nil)
		or (string.find(overWin, "^MobilesOnScreen") ~= nil)
		or (string.find(overWin, "^PetWindow") ~= nil)
		or (string.find(overWin, "^PartyHealthBar_") ~= nil)
		or (string.find(overWin, "^PartyWindow") ~= nil)
		or (string.find(overWin, "^OverheadText") ~= nil)
		or (string.find(overWin, "^OverheadNameSlot_") ~= nil)
		or (string.find(overWin, "^TargetWindow") ~= nil)
		or (string.find(overWin, "^ObjectHandleWindow") ~= nil)
end

local function ExtractMobileIdFromOverWindow(overWin)
	if type(overWin) ~= "string" or overWin == "" then
		return 0
	end
	local mobBarId = string.match(overWin, "^MobileHealthBar_(%d+)")
	if mobBarId then
		return tonumber(mobBarId) or 0
	end
	local partySlot = string.match(overWin, "^PartyHealthBar_(%d+)")
	if partySlot and PartyWindow and PartyWindow.SlotMobileId then
		return tonumber(PartyWindow.SlotMobileId[tonumber(partySlot) or 0]) or 0
	end
	if string.find(overWin, "^OverheadNameSlot_") and OverheadText and OverheadText.NameSlotOwner then
		local ownerId = tonumber(OverheadText.NameSlotOwner[overWin]) or 0
		if ownerId > 0 then
			return ownerId
		end
	end
	local ohWinId = string.match(overWin, "^OverheadTextWindow_(%d+)")
	if ohWinId then
		return tonumber(ohWinId) or 0
	end
	local objHandleId = string.match(overWin, "^ObjectHandleWindow(%d+)")
	if objHandleId then
		local oid = tonumber(objHandleId) or 0
		if oid > 0 and (not IsMobile or IsMobile(oid) == true) then
			return oid
		end
	end
	return 0
end

local function IsPartyMemberMob(mobId)
	if HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobId) then
		return true
	end
	if PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobId) then
		return true
	end
	if IsPartyMember and IsPartyMember(mobId) then
		return true
	end
	return false
end

local function IsOwnPetMob(mobId)
	local TF = Artemis and Artemis.TargetFilter
	if TF and TF.IsOwnPet and TF.IsOwnPet(mobId) then
		return true
	end
	if IsObjectIdPet and IsObjectIdPet(mobId) == true then
		return true
	end
	local mStat = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
	if mStat and mStat.MyPet == true then
		return true
	end
	return false
end

local function ResolveMobileNameAndNoto(mobId, opts)
	local rawName = (type(opts) == "table" and opts.rawName) or nil
	local noto    = (type(opts) == "table" and tonumber(opts.noto)) or nil
	if rawName ~= nil and noto ~= nil then
		return tostring(rawName), noto
	end

	local DS = Artemis and Artemis.DataStore
	local st = (DS and DS.GetMobileStatus and DS.GetMobileStatus(mobId, false))
		or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId])
	local mobNameW = nil
	local rawNoto  = 0
	if DS and DS.ResolveMobileNameAndNoto then
		mobNameW, rawNoto = DS.ResolveMobileNameAndNoto(mobId, st)
	else
		local nameData = (DS and DS.GetMobileName and DS.GetMobileName(mobId, false))
			or (WindowData and WindowData.MobileName and WindowData.MobileName[mobId])
		mobNameW = (nameData and nameData.MobName) or (st and st.MobName) or nil
		rawNoto  = (nameData and tonumber(nameData.Notoriety)) or (st and tonumber(st.Notoriety)) or 0
	end
	local directName = WindowData and WindowData.MobileName and WindowData.MobileName[mobId]
	if directName then
		if (not mobNameW or mobNameW == L"" or mobNameW == "") and directName.MobName and directName.MobName ~= L"" and directName.MobName ~= "" then
			mobNameW = directName.MobName
		end
		if (tonumber(rawNoto) or 0) <= 0 and (tonumber(directName.Notoriety) or 0) > 0 then
			rawNoto = tonumber(directName.Notoriety)
		end
	end
	if rawName == nil then
		rawName = (mobNameW and mobNameW ~= L"" and mobNameW ~= "") and S(mobNameW) or ""
	end
	if noto == nil then
		noto = (rawNoto > 0) and (rawNoto + 1) or 0
	end
	return tostring(rawName or ""), noto
end

function HT.ResolveHoveredMobile(overWinOverride, worldHoverOverride)
	local overWin = (overWinOverride ~= nil) and tostring(overWinOverride) or GetMouseOverWindowName()

	-- 1. Direct extraction from hovered mobile UI element (works even if Mode was toggled ON while already hovering)
	local directUiId = ExtractMobileIdFromOverWindow(overWin)
	if directUiId > 0 and (not IsMobile or IsMobile(directUiId) == true) then
		return directUiId, "ui_direct"
	end

	-- 2. Live UI hover callback cache (MobileHealthBar / PartyHealthBar / OverheadText)
	if HT._uiHoverMobId > 0 then
		if IsMobileBarWindow(overWin) then
			local mid = HT._uiHoverMobId
			if not IsMobile or IsMobile(mid) == true then
				return mid, "ui"
			end
		end
		-- Mouse moved off mobile UI bar back to 3D world or another UI window -> clear stale cache
		HT._uiHoverMobId = 0
	end

	-- 3. Block 3D world hover while cursor is over unrelated UI windows (Backpack / Settings / Hotbar / Chat)
	if (not IsWorldOrOverlayWindow(overWin)) and (not IsMobileBarWindow(overWin)) then
		return 0, "ui_blocked"
	end

	-- 4. 3D field hover via existing ItemProperties.CurrentHover (0 extra WindowData registrations)
	local worldId = (worldHoverOverride ~= nil) and (tonumber(worldHoverOverride) or 0)
		or (tonumber(WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover) or 0)
	if worldId > 0 and (not IsMobile or IsMobile(worldId) == true) then
		return worldId, "world"
	end
	return 0, "none"
end

-- Pure target eligibility gate (shared by OnFastTick and HT.RunSelfTest)
function HT.IsAllowedTarget(mobId, playerId, scope, opts)
	opts = opts or {}
	mobId = tonumber(mobId) or 0
	playerId = tonumber(playerId) or 0
	if mobId <= 0 or (playerId > 0 and mobId == playerId) then
		return false, "self_or_invalid"
	end

	if not opts.skipLiveChecks then
		if IsMobile and not IsMobile(mobId) then
			return false, "not_mobile"
		end
		if MobileHealthBar and MobileHealthBar.windowDisabled and MobileHealthBar.windowDisabled[mobId] == true then
			return false, "disabled_dead"
		end
	end

	local TF = Artemis and Artemis.TargetFilter
	if opts.isDead == true then
		return false, "dead"
	elseif opts.isDead == nil and (not opts.skipLiveChecks) and TF and TF.IsMobileTrulyDead and TF.IsMobileTrulyDead(mobId) then
		return false, "dead"
	end

	local rawName, noto = ResolveMobileNameAndNoto(mobId, opts)
	local invulNoto = (NameColor and NameColor.Notoriety and NameColor.Notoriety.INVULNERABLE) or 8
	if noto == 8 or noto == invulNoto then
		return false, "invul_noto"
	end

	local cls = opts.cls
	if not cls and TF and TF.GetMobileClassification then
		cls = TF.GetMobileClassification(mobId, rawName, noto, opts.skipLiveChecks and { skipLiveChecks = true, props = opts.props } or (opts.props and { props = opts.props } or nil))
	end
	if cls and cls.isInvulProp then
		return false, "invul_prop"
	end

	scope = NormalizeScope(scope or HT.Settings.TargetScope)
	if scope == "all" then
		return true, "all"
	end

	local isParty  = (opts.isParty ~= nil) and (opts.isParty == true) or ((not opts.skipLiveChecks) and IsPartyMemberMob(mobId))
	local isOwnPet = (opts.isOwnPet ~= nil) and (opts.isOwnPet == true) or ((not opts.skipLiveChecks) and IsOwnPetMob(mobId))
	local isTownOrNpcProtected = (cls ~= nil) and (cls.isTownNpc or cls.isGuard or cls.isQuestGiver)
	local isOtherPet = (not isOwnPet) and (cls ~= nil) and (cls.isControlled or cls.isFriend)
	local isHostileNoto = (noto == 4 or noto == 5 or noto == 6 or noto == 7) or (cls ~= nil and cls.isOrangeProp == true)
	local isFriendlyNoto = (noto == 2 or noto == 3)

	if scope == "hostile" then
		if isParty or isOwnPet or isOtherPet or isTownOrNpcProtected then
			return false, "hostile_excluded_ally_or_town"
		end
		if isHostileNoto then
			return true, "hostile"
		end
		return false, "hostile_not_hostile_noto"
	end

	if scope == "friendly" then
		if isTownOrNpcProtected or isHostileNoto then
			return false, "friendly_excluded_hostile_or_town"
		end
		if isParty or isOwnPet or isFriendlyNoto then
			return true, "friendly"
		end
		if cls and cls.isSummon and not isHostileNoto then
			return true, "friendly_summon"
		end
		return false, "friendly_not_friendly_noto"
	end

	return true, "all"
end

----------------------------------------------------------------
-- 5. Core FastTick Evaluation (O(1) per tick)
----------------------------------------------------------------
function HT.EvaluateTick(opts)
	opts = opts or {}
	local mode = NormalizeMode(opts.mode or HT.Settings.Mode)
	if mode == "off" then
		return "off", 0
	end

	local isShift = opts.isShiftDown
	if isShift == nil then
		isShift = (type(IsShiftDown) == "function") and (IsShiftDown() == true) or false
	end
	if mode == "shift" and not isShift then
		return "no_shift", 0
	end

	local dragging = (opts.isDragging ~= nil) and (opts.isDragging == true) or ((not opts.skipLiveChecks) and IsDraggingItem())
	if dragging then
		return "dragging", 0
	end

	local textFocused = (opts.isTextFocused ~= nil) and (opts.isTextFocused == true) or ((not opts.skipLiveChecks) and IsTextInputFocused())
	if textFocused then
		return "text_focus", 0
	end

	local cursorActive = opts.cursorActive
	if cursorActive == nil then
		cursorActive = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
	end
	if not cursorActive then
		HT._waitingCursorClear = false
	end

	local actionMode = NormalizeActionMode(opts.actionMode or HT.Settings.ActionMode)
	if cursorActive then
		if actionMode == "switch_only" then
			return "blocked_precast", 0
		end
		if HT._waitingCursorClear then
			return "waiting_cursor_clear", 0
		end
	end

	local mobId = opts.mobId
	if mobId == nil then
		mobId = HT.ResolveHoveredMobile()
	end
	mobId = tonumber(mobId) or 0
	if mobId <= 0 then
		return "no_hover", 0
	end

	local playerId = (opts.playerId ~= nil) and (tonumber(opts.playerId) or 0)
		or ((WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0)

	local allowed, reason = HT.IsAllowedTarget(mobId, playerId, opts.scope or HT.Settings.TargetScope, opts)
	if not allowed then
		return "filtered:" .. tostring(reason), mobId
	end

	local now = (opts.now ~= nil) and (tonumber(opts.now) or 0) or GetNow()
	local customTargetFn = opts.targetFn
	local rawClickFn = customTargetFn or HandleSingleLeftClkTarget

	if cursorActive then
		if type(rawClickFn) ~= "function" then
			return "no_api", mobId
		end
		if mobId == HT._lastCastMobId and (now - (HT._lastCastAt or 0)) < HT.PRECAST_DEBOUNCE_SEC then
			return "debounced_cast", mobId
		end
		pcall(rawClickFn, mobId)
		HT._lastCastMobId      = mobId
		HT._lastCastAt         = now
		HT._waitingCursorClear = true
		return "cast", mobId
	end

	local curTargetId = (opts.currentTargetId ~= nil) and (tonumber(opts.currentTargetId) or 0)
		or ((WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0)
	local hasTarget = (opts.currentTargetId ~= nil) and (curTargetId > 0)
		or ((WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget == true) or false)
	if hasTarget and curTargetId == mobId then
		return "already_targeted", mobId
	end
	if mobId == HT._lastSwitchMobId and (now - (HT._lastSwitchAt or 0)) < HT.SWITCH_DEBOUNCE_SEC then
		return "debounced_switch", mobId
	end

	if type(customTargetFn) == "function" then
		pcall(customTargetFn, mobId)
	elseif Artemis and Artemis.SmartTarget and Artemis.SmartTarget.ApplyTarget then
		-- Use SmartTarget.ApplyTarget so TargetWindow HUD, 3D Target Ring, and MobileHealthBar highlights sync immediately
		pcall(Artemis.SmartTarget.ApplyTarget, mobId)
	elseif type(rawClickFn) == "function" then
		pcall(rawClickFn, mobId)
	else
		return "no_api", mobId
	end
	HT._lastSwitchMobId = mobId
	HT._lastSwitchAt    = now
	return "switched", mobId
end

function HT.OnFastTick()
	if HT.Settings.Mode == "off" then
		return
	end
	HT.EvaluateTick()
end

----------------------------------------------------------------
-- 6. Hotbar Action 5214: One-Click OFF <-> Active Mode Toggle
----------------------------------------------------------------
local function PrintSystemNotice(msgJp)
	local lineW = W(msgJp)
	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, lineW, SystemData.ChatLogFilters.SYSTEM)
	end
end

function HT.ToggleAction()
	local cur = HT.Settings.Mode or "off"
	local nextMode
	if cur == "off" then
		nextMode = NormalizeActiveMode(HT.Settings.LastActiveMode)
	else
		HT.Settings.LastActiveMode = NormalizeActiveMode(cur)
		SaveStr(HT.KEY_LAST_ACTIVE, HT.Settings.LastActiveMode)
		nextMode = "off"
	end

	HT.SetSetting("Mode", nextMode)

	if nextMode == "shift" then
		PrintSystemNotice("[ホバータゲ] Shift+ホバー: ON")
	elseif nextMode == "always" then
		PrintSystemNotice("[ホバータゲ] 常にホバー: ON")
	else
		PrintSystemNotice("[ホバータゲ] OFF")
	end

	if Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI
		and DoesWindowNameExist and DoesWindowNameExist("SettingsWindow")
		and WindowGetShowing and WindowGetShowing("SettingsWindow")
	then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
	return nextMode
end

----------------------------------------------------------------
-- 7. Lifecycle (Initialize / Shutdown)
----------------------------------------------------------------
function HT.Initialize()
	HT.LoadSettings()
	ResetRuntimeState()
	SyncScheduler()
	HT._initialized = true
end

function HT.Shutdown()
	if HT._schedulerActive then
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
			Artemis.Scheduler.Unregister(HT.SCHEDULER_KEY)
		end
		HT._schedulerActive = false
	end
	ResetRuntimeState()
	HT._initialized = false
end

----------------------------------------------------------------
-- 8. Regression Self-Test Suite (BUG-616: 6 Cases)
----------------------------------------------------------------
function HT.RunSelfTest()
	local failures = {}
	local function check(cond, msg)
		if not cond then
			failures[#failures + 1] = msg
		end
	end

	local savedSettings = {
		Mode           = HT.Settings.Mode,
		LastActiveMode = HT.Settings.LastActiveMode,
		ActionMode     = HT.Settings.ActionMode,
		TargetScope    = HT.Settings.TargetScope,
	}
	local savedState = {
		uiHoverMobId       = HT._uiHoverMobId,
		lastCastMobId      = HT._lastCastMobId,
		lastCastAt         = HT._lastCastAt,
		lastSwitchMobId    = HT._lastSwitchMobId,
		lastSwitchAt       = HT._lastSwitchAt,
		waitingCursorClear = HT._waitingCursorClear,
	}

	local firedIds = {}
	local function mockTarget(id)
		firedIds[#firedIds + 1] = id
	end

	ResetRuntimeState()

	-- Case 1: Mode="off" does nothing even when Shift is held
	local res1 = HT.EvaluateTick({
		skipLiveChecks = true, mode = "off", actionMode = "switch_only", scope = "all",
		isShiftDown = true, cursorActive = false, mobId = 501, playerId = 100,
		rawName = "Orc", noto = 7, currentTargetId = 0, now = 10.0, targetFn = mockTarget,
	})
	check(res1 == "off" and #firedIds == 0, "Case 1: Mode=off must not fire even with Shift")

	-- Case 2: Mode="shift" blocks when Shift is up, switches when Shift is down, skips if already targeted
	local res2a = HT.EvaluateTick({
		skipLiveChecks = true, mode = "shift", actionMode = "switch_only", scope = "all",
		isShiftDown = false, cursorActive = false, mobId = 501, playerId = 100,
		rawName = "Orc", noto = 7, currentTargetId = 0, now = 10.1, targetFn = mockTarget,
	})
	check(res2a == "no_shift" and #firedIds == 0, "Case 2a: Mode=shift without Shift must not fire")

	local res2b = HT.EvaluateTick({
		skipLiveChecks = true, mode = "shift", actionMode = "switch_only", scope = "all",
		isShiftDown = true, cursorActive = false, mobId = 501, playerId = 100,
		rawName = "Orc", noto = 7, currentTargetId = 0, now = 10.2, targetFn = mockTarget,
	})
	check(res2b == "switched" and #firedIds == 1 and firedIds[1] == 501, "Case 2b: Mode=shift with Shift switches target")

	local res2c = HT.EvaluateTick({
		skipLiveChecks = true, mode = "shift", actionMode = "switch_only", scope = "all",
		isShiftDown = true, cursorActive = false, mobId = 501, playerId = 100,
		rawName = "Orc", noto = 7, currentTargetId = 501, now = 10.5, targetFn = mockTarget,
	})
	check(res2c == "already_targeted" and #firedIds == 1, "Case 2c: Already targeted mobile issues 0 API calls")

	-- Case 3: ActionMode="switch_only" never fires when Cursor.target==true (precast safety)
	local res3 = HT.EvaluateTick({
		skipLiveChecks = true, mode = "always", actionMode = "switch_only", scope = "all",
		isShiftDown = true, cursorActive = true, mobId = 502, playerId = 100,
		rawName = "Lich", noto = 7, currentTargetId = 0, now = 11.0, targetFn = mockTarget,
	})
	check(res3 == "blocked_precast" and #firedIds == 1, "Case 3: switch_only must block precast release")

	-- Case 4: ActionMode="switch_and_cast" fires once on Cursor.target==true and waits for cursor clear / debounce
	local res4a = HT.EvaluateTick({
		skipLiveChecks = true, mode = "always", actionMode = "switch_and_cast", scope = "all",
		isShiftDown = false, cursorActive = true, mobId = 502, playerId = 100,
		rawName = "Lich", noto = 7, currentTargetId = 0, now = 11.1, targetFn = mockTarget,
	})
	local res4b = HT.EvaluateTick({
		skipLiveChecks = true, mode = "always", actionMode = "switch_and_cast", scope = "all",
		isShiftDown = false, cursorActive = true, mobId = 502, playerId = 100,
		rawName = "Lich", noto = 7, currentTargetId = 0, now = 11.15, targetFn = mockTarget,
	})
	check(res4a == "cast" and res4b == "waiting_cursor_clear" and #firedIds == 2 and firedIds[2] == 502, "Case 4: switch_and_cast fires once and blocks duplicate while cursor active")

	-- Clear cursor state before Case 5
	HT._waitingCursorClear = false

	-- Case 5: TargetScope hostile/friendly + dead/invul/self/dragging/text-focus safety guards
	check(HT.IsAllowedTarget(100, 100, "all", { skipLiveChecks = true, rawName = "Me", noto = 2 }) == false, "Case 5a: Exclude self")
	check(HT.IsAllowedTarget(503, 100, "all", { skipLiveChecks = true, rawName = "Orc", noto = 7, isDead = true }) == false, "Case 5b: Exclude dead")
	check(HT.IsAllowedTarget(504, 100, "all", { skipLiveChecks = true, rawName = "Banker", noto = 8 }) == false, "Case 5c: Exclude invul noto 8")
	check(HT.IsAllowedTarget(505, 100, "hostile", { skipLiveChecks = true, rawName = "Lich", noto = 7 }) == true, "Case 5d: Hostile allows red")
	check(HT.IsAllowedTarget(506, 100, "hostile", { skipLiveChecks = true, rawName = "Alice", noto = 2 }) == false, "Case 5e: Hostile excludes blue")
	check(HT.IsAllowedTarget(507, 100, "hostile", { skipLiveChecks = true, rawName = "Pet", noto = 4, isOwnPet = true }) == false, "Case 5f: Hostile excludes own pet")
	check(HT.IsAllowedTarget(508, 100, "friendly", { skipLiveChecks = true, rawName = "Ally", noto = 3 }) == true, "Case 5g: Friendly allows green")
	check(HT.IsAllowedTarget(509, 100, "friendly", { skipLiveChecks = true, rawName = "Lich", noto = 7 }) == false, "Case 5h: Friendly excludes red")
	check(HT.IsAllowedTarget(510, 100, "friendly", { skipLiveChecks = true, rawName = "Denby The Noble", noto = 2, cls = { isTownNpc = true } }) == false, "Case 5i: Friendly excludes town NPC")
	local res5Drag = HT.EvaluateTick({
		skipLiveChecks = true, mode = "always", actionMode = "switch_only", scope = "all",
		isDragging = true, cursorActive = false, mobId = 511, playerId = 100,
		rawName = "Orc", noto = 7, currentTargetId = 0, now = 12.0, targetFn = mockTarget,
	})
	check(res5Drag == "dragging", "Case 5j: Dragging blocks hover target")
	local res5Text = HT.EvaluateTick({
		skipLiveChecks = true, mode = "always", actionMode = "switch_only", scope = "all",
		isTextFocused = true, cursorActive = false, mobId = 511, playerId = 100,
		rawName = "Orc", noto = 7, currentTargetId = 0, now = 12.1, targetFn = mockTarget,
	})
	check(res5Text == "text_focus", "Case 5k: Text input focus blocks hover target")

	-- Case 6: ToggleAction preserves LastActiveMode across off <-> shift and off <-> always
	HT.Settings.Mode = "off"
	HT.Settings.LastActiveMode = "shift"
	local m1 = HT.ToggleAction()
	check(m1 == "shift" and HT.Settings.Mode == "shift", "Case 6a: Toggle off -> shift")
	local m2 = HT.ToggleAction()
	check(m2 == "off" and HT.Settings.LastActiveMode == "shift", "Case 6b: Toggle shift -> off keeps LastActiveMode=shift")
	HT.Settings.Mode = "always"
	local m3 = HT.ToggleAction()
	check(m3 == "off" and HT.Settings.LastActiveMode == "always", "Case 6c: Toggle always -> off keeps LastActiveMode=always")
	local m4 = HT.ToggleAction()
	check(m4 == "always" and HT.Settings.Mode == "always", "Case 6d: Toggle off -> always restores LastActiveMode=always")

	-- Case 7: ResolveHoveredMobile accepts ResizeWindow / ItemProperties / OverheadNameSlot / MobileHealthBar and blocks SettingsWindow
	local rMob1, rSrc1 = HT.ResolveHoveredMobile("ResizeWindow", 601)
	check(rMob1 == 601 and rSrc1 == "world", "Case 7a: 3D world over ResizeWindow resolves CurrentHover")
	local rMob2, rSrc2 = HT.ResolveHoveredMobile("ItemProperties", 602)
	check(rMob2 == 602 and rSrc2 == "world", "Case 7b: 3D world over ItemProperties tooltip resolves CurrentHover")
	local rMob3, rSrc3 = HT.ResolveHoveredMobile("MobileHealthBar_603HPBar", 0)
	check(rMob3 == 603 and rSrc3 == "ui_direct", "Case 7c: MobileHealthBar child resolves mobile ID directly")
	local rMob4, rSrc4 = HT.ResolveHoveredMobile("SettingsWindowRow1", 604)
	check(rMob4 == 0 and rSrc4 == "ui_blocked", "Case 7d: Unrelated UI window SettingsWindow blocks 3D hover")

	-- Restore saved settings and runtime state cleanly
	HT.Settings.Mode           = savedSettings.Mode
	HT.Settings.LastActiveMode = savedSettings.LastActiveMode
	HT.Settings.ActionMode     = savedSettings.ActionMode
	HT.Settings.TargetScope    = savedSettings.TargetScope
	SaveStr(HT.KEY_MODE, HT.Settings.Mode)
	SaveStr(HT.KEY_LAST_ACTIVE, HT.Settings.LastActiveMode)
	SyncScheduler()
	HT._uiHoverMobId       = savedState.uiHoverMobId
	HT._lastCastMobId      = savedState.lastCastMobId
	HT._lastCastAt         = savedState.lastCastAt
	HT._lastSwitchMobId    = savedState.lastSwitchMobId
	HT._lastSwitchAt       = savedState.lastSwitchAt
	HT._waitingCursorClear = savedState.waitingCursorClear

	return (#failures == 0), failures
end
