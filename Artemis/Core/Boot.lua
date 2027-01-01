----------------------------------------------------------------
-- Artemis Micro-Kernel Bootstrap & Lifecycle Controller
-- File: Core/Boot.lua
--
-- Implements the Interface.* entry points invoked by UOSA.exe's
-- InterfaceCore.lua, coordinates module startup/shutdown, and
-- provides 1-click UI hot-swapping (Artemis <-> Cepa <-> Onion).
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.Version     = "1.0.0"
Artemis.Build       = "2027.01.02.0419"
Artemis.VersionFull = "v" .. Artemis.Version .. " (Build " .. Artemis.Build .. ")"
Interface = Interface or {}
Interface.DebugMode = false
Interface.LoadedSettings = true
Interface.TimeSinceLogin = 0
Interface.DeltaTime = 0
-- [BUG-405] Initialize saved action target IDs to 0 (prevents nil ~= 0 first-use bugs)
Interface.DefaultPet1    = Interface.DefaultPet1    or 0
Interface.DefaultPet2    = Interface.DefaultPet2    or 0
Interface.DefaultPet3    = Interface.DefaultPet3    or 0
Interface.DefaultPet4    = Interface.DefaultPet4    or 0
Interface.DefaultPet5    = Interface.DefaultPet5    or 0
Interface.DefaultObject1 = Interface.DefaultObject1 or 0
Interface.DefaultObject2 = Interface.DefaultObject2 or 0
Interface.DefaultObject3 = Interface.DefaultObject3 or 0
Interface.DefaultObject4 = Interface.DefaultObject4 or 0
Interface.DefaultObject5 = Interface.DefaultObject5 or 0
Interface.TrapBoxID      = Interface.TrapBoxID      or 0
Interface.LootBoxID      = Interface.LootBoxID      or 0

function Interface.LoadSavedActionTargets()
	local loadNum = (Interface and Interface.LoadNumber)
		or (Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber)
	if type(loadNum) ~= "function" then return end
	for i = 1, 5 do
		local pk = "DefaultPet" .. tostring(i)
		local okP, pv = pcall(loadNum, pk, 0)
		Interface[pk] = (okP and tonumber(pv)) or 0
		local okKey = "DefaultObject" .. tostring(i)
		local okO, ov = pcall(loadNum, okKey, 0)
		Interface[okKey] = (okO and tonumber(ov)) or 0
	end
	local okT, tv = pcall(loadNum, "TrapBoxID", 0)
	Interface.TrapBoxID = (okT and tonumber(tv)) or 0
	local okL, lv = pcall(loadNum, "LootBoxID", 0)
	Interface.LootBoxID = (okL and tonumber(lv)) or 0
end

----------------------------------------------------------------
-- 1. Instant UI Hot-Swap & Reload API
----------------------------------------------------------------
function Artemis.PreSaveSanitize()
	-- R-01-87: Ensure playerId is purged from C++ g_OpenPaperdollsMap before any save/reload/logout
	if ClosePaperdoll and WindowData and WindowData.PlayerStatus then
		local pid = tonumber(WindowData.PlayerStatus.PlayerId) or 0
		if pid > 0 then
			pcall(ClosePaperdoll, pid)
		end
	end
	-- BUG-458: Sync SkillsTrackerWindow live open state & position ONLY when visible and NOT shutting down.
	-- Never overwrite ShowTracker with false here (boot before restore / shutdown after destroy would wipe saved true).
	if not (Interface and Interface.IsShuttingDown) and DoesWindowNameExist and Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		local trkOpen = DoesWindowNameExist("SkillsTrackerWindow") and WindowGetShowing("SkillsTrackerWindow") == true
		if trkOpen then
			pcall(Artemis.DataStore.SaveBoolean, "ShowTracker", true)
			if Interface and Interface.SaveBoolean and Interface.SaveBoolean ~= Artemis.DataStore.SaveBoolean then
				pcall(Interface.SaveBoolean, "ShowTracker", true)
			end
			if WindowUtils and WindowUtils.SaveWindowPosition then
				pcall(WindowUtils.SaveWindowPosition, "SkillsTrackerWindow")
			end
		end
	end
	if BuffDebuff and BuffDebuff.SaveStateToSettings and not BuffDebuff.IsShuttingDown and BuffDebuff.TableOrder and #BuffDebuff.TableOrder > 0 then
		pcall(BuffDebuff.SaveStateToSettings)
	end
	if Interface and Interface.SanitizeUIVariablesInMemory then
		pcall(Interface.SanitizeUIVariablesInMemory)
	end
end

function Artemis.ReloadUI()
	-- BUG-189: Mark one-shot buff restore permission strictly for intentional /reloadui
	-- BUG-581: Mark one-shot target keep flag strictly for intentional /reloadui
	_G._ArtemisTargetKeepOnReload = true
	if BuffDebuff and BuffDebuff.MarkReloadRestoreAllowed then
		pcall(BuffDebuff.MarkReloadRestoreAllowed)
	end
	Artemis.PreSaveSanitize()
	if InterfaceCore and InterfaceCore.ReloadUI then
		InterfaceCore.ReloadUI()
	elseif BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.RELOAD_INTERFACE then
		BroadcastEvent(SystemData.Events.RELOAD_INTERFACE)
	end
end

-- BUG-189 / BUG-581: Also hook InterfaceCore.ReloadUI so chat '/reloadui' sets one-shot restore flags & saves state
if InterfaceCore and type(InterfaceCore.ReloadUI) == "function" and not InterfaceCore._ArtemisReloadHooked then
	InterfaceCore._ArtemisReloadHooked = true
	local _origInterfaceCoreReloadUI = InterfaceCore.ReloadUI
	InterfaceCore.ReloadUI = function(...)
		_G._ArtemisTargetKeepOnReload = true
		if BuffDebuff and BuffDebuff.MarkReloadRestoreAllowed then
			pcall(BuffDebuff.MarkReloadRestoreAllowed)
		end
		if BuffDebuff and BuffDebuff.SaveStateToSettings and not BuffDebuff.IsShuttingDown then
			pcall(BuffDebuff.SaveStateToSettings)
		end
		return _origInterfaceCoreReloadUI(...)
	end
end

function Artemis.SwitchToUI(targetUiName)
	-- Disabled in-game UI switching to protect per-UI User Data profiles managed by UOUILauncher.exe
	Artemis.Log("UI switching is managed by UOUILauncher.exe to protect per-UI profiles.")
end

-- Ensure /script Debug.ReloadUI() and /script CustomMod.Status() also work
if Debug and not Debug.ReloadUI then
	Debug.ReloadUI = Artemis.ReloadUI
end

CustomMod = CustomMod or {}
function CustomMod.Status()
	if Artemis.Debug and Artemis.Debug.DumpSystemStatus then
		Artemis.Debug.DumpSystemStatus()
		if not WindowGetShowing(Artemis.Debug.WindowName) then
			Artemis.Debug.ToggleConsole()
		end
	end
end
Artemis.Status = CustomMod.Status

----------------------------------------------------------------
-- 2. Viewport & Hardware Death Shader Fix
----------------------------------------------------------------
function Artemis.InitializeViewportAndEngineFixes()
	-- Fix diagonal screen corruption on player death with modern GPU drivers
	if SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
		SystemData.Settings.GameOptions.useHardwareDeathEffect = false
	end

	-- Ensure base UI scale is locked to 1.0 (100%)
	if SystemData and SystemData.Settings and SystemData.Settings.Interface then
		SystemData.Settings.Interface.customUiScale = 1.0
	end
	if InterfaceCore then
		InterfaceCore.scale = 1.0
	end
	if ScaleInterface then
		pcall(ScaleInterface, 1.0)
	end

	-- Keep LegacyContainers=true in C++ while Artemis is active so every open container
	-- always has both freeformcontainer_texture<id> AND WindowData.ContainerWindow[id] ready for instant 4-mode switching!
	-- BUG-552: Capture raw LegacyContainers value BEFORE overriding to true in memory so we can restore it on save/logout
	-- without polluting character XML when the user switches back to Default UI or another custom UI.
	-- NOTE (R-01-73): Never call UserSettingsChanged() here during login initialization; if C++ LoadCharacterSettings
	-- failed or is still initializing, flushing settings here would overwrite the character profile XML with defaults.
	-- NOTE (BUG-022): Do NOT overwrite SystemData.Settings.Resolution.enableVSync here so the user's saved VSync choice in UserSettings.xml is preserved across logins & /reloadui.
	if SystemData and SystemData.Settings and SystemData.Settings.Interface then
		if Artemis._BootLegacyContainersRaw == nil then
			Artemis._BootLegacyContainersRaw = (SystemData.Settings.Interface.LegacyContainers == true)
		end
		if not SystemData.Settings.Interface.LegacyContainers then
			SystemData.Settings.Interface.LegacyContainers = true
		end
	end

	-- Ensure full-screen or saved viewport is active so the game world renders cleanly
	if UpdateViewport then
		local vx, vy, px, py = 1.0, 1.0, 0.0, 0.0
		if SystemData and SystemData.Settings and SystemData.Settings.Resolution and SystemData.Settings.Resolution.viewportEnabled then
			local sz = SystemData.Settings.Resolution.viewportSize
			local pos = SystemData.Settings.Resolution.viewportPos
			if sz and sz.x and sz.y and sz.x > 0.1 and sz.y > 0.1 then
				vx, vy = sz.x, sz.y
			end
			if pos and pos.x and pos.y then
				px, py = pos.x, pos.y
			end
		end
		pcall(UpdateViewport, vx, vy, px, py)
	end
end

----------------------------------------------------------------
-- 2B. BUG-045: Generic Extension Registry (defined in Core/SafeCall.lua before ProModules/*)
----------------------------------------------------------------
Artemis.Extensions = Artemis.Extensions or {}

----------------------------------------------------------------
-- 3. Root Event Handlers & C++ Callbacks
----------------------------------------------------------------
-- BUG-552: Preserve original LegacyContainers preference so Artemis never contaminates other UIs' character XML.
function Artemis.CaptureOriginalLegacyContainers(fromCharacterSettings)
	local DS = Artemis and Artemis.DataStore
	local iface = SystemData and SystemData.Settings and SystemData.Settings.Interface
	if not DS or not DS.LoadBoolean or not DS.SaveBoolean then
		if Artemis._OrigLegacyContainers == nil then
			Artemis._OrigLegacyContainers = false
		end
		return Artemis._OrigLegacyContainers
	end

	local recorded = (DS.LoadBoolean("Artemis_OrigLegacyRecorded", false) == true)
	local origVal = false
	if recorded then
		origVal = (DS.LoadBoolean("Artemis_OrigLegacyContainers", false) == true)
	else
		local rawLeg = (Artemis._BootLegacyContainersRaw == true)
			or (fromCharacterSettings and iface and iface.LegacyContainers == true)
		local defBagMode = (DS.LoadString and DS.LoadString("Artemis_DefaultBagMode", "SA_Grid")) or "SA_Grid"
		-- Existing chars previously polluted by older Artemis default back to false unless 2D_Freeform is their default bag mode
		if rawLeg and defBagMode == "2D_Freeform" then
			origVal = true
		else
			origVal = false
		end
		DS.SaveBoolean("Artemis_OrigLegacyContainers", origVal)
		DS.SaveBoolean("Artemis_OrigLegacyRecorded", true)
	end
	Artemis._OrigLegacyContainers = origVal
	if iface then
		iface.LegacyContainers = true
	end
	return origVal
end

function Artemis.GetRestoreLegacyContainersValue()
	if Artemis._OrigLegacyContainers ~= nil then
		return (Artemis._OrigLegacyContainers == true)
	end
	local DS = Artemis and Artemis.DataStore
	if DS and DS.LoadBoolean and DS.LoadBoolean("Artemis_OrigLegacyRecorded", false) == true then
		local v = (DS.LoadBoolean("Artemis_OrigLegacyContainers", false) == true)
		Artemis._OrigLegacyContainers = v
		return v
	end
	local defBagMode = (DS and DS.LoadString and DS.LoadString("Artemis_DefaultBagMode", "SA_Grid")) or "SA_Grid"
	return (defBagMode == "2D_Freeform")
end

function Artemis.RestoreOriginalLegacyContainersForSave()
	local iface = SystemData and SystemData.Settings and SystemData.Settings.Interface
	if iface then
		iface.LegacyContainers = Artemis.GetRestoreLegacyContainersValue()
	end
end

function Artemis.FlushUserSettingsWithCleanLegacy(keepRestored)
	local iface = SystemData and SystemData.Settings and SystemData.Settings.Interface
	local prevLeg = iface and iface.LegacyContainers
	if iface then
		iface.LegacyContainers = Artemis.GetRestoreLegacyContainersValue()
	end
	local okUsc, errUsc = false, "no_fn"
	if Login and type(Login.org_UserSettingsChanged) == "function" then
		okUsc, errUsc = pcall(Login.org_UserSettingsChanged)
	elseif type(UserSettingsChanged) == "function" then
		okUsc, errUsc = pcall(UserSettingsChanged)
	end
	if not keepRestored and iface and prevLeg ~= nil then
		iface.LegacyContainers = prevLeg
	end
	return okUsc, errUsc
end

-- BUG-086 / BUG-344: Safe one-time V2 migration of UO Particle Filter to 1 (Self: stops other players' EQ screen shake
-- while keeping DH chest trap particles & player's own UO spells visible). Preserves explicit user choices 2 (Party) / 4 (No Loc).
-- Must ONLY run inside Interface.RetrieveCharacterSettings() AFTER character settings load (respects BUG-022 & R-01-73).
function Artemis.ApplyInitialParticleFilterDefaultOnce()
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.LoadBoolean or not DS.SaveBoolean then return end
	if DS.LoadBoolean("Artemis_ParticleFilterMigratedV2", false) then return end
	local res = SystemData and SystemData.Settings and SystemData.Settings.Resolution
	if not res then return end

	local cur = tonumber(res.particleFilter)
	if cur == nil or cur == 3 or cur == 0 then
		res.particleFilter = 1
		Artemis.FlushUserSettingsWithCleanLegacy(false)
	end
	DS.SaveBoolean("Artemis_ParticleFilterMigratedV1", true)
	DS.SaveBoolean("Artemis_ParticleFilterMigratedV2", true)
end

function Interface.RetrieveCharacterSettings()
	if Artemis.CaptureOriginalLegacyContainers then
		pcall(Artemis.CaptureOriginalLegacyContainers, true)
	end
	if Artemis.ApplyInitialParticleFilterDefaultOnce then
		pcall(Artemis.ApplyInitialParticleFilterDefaultOnce)
	end
	if Artemis.Theme and Artemis.Theme.LoadSavedSettings then
		pcall(Artemis.Theme.LoadSavedSettings)
		local curSig = Artemis.Theme.GetSettingsSignature and Artemis.Theme.GetSettingsSignature() or nil
		if Artemis.Theme.ApplyAllLiveWindows and (not curSig or curSig ~= Artemis.Theme._LastAppliedSignature) then
			pcall(Artemis.Theme.ApplyAllLiveWindows)
		end
	end
	if Artemis.VeteranReward and Artemis.VeteranReward.OnCharacterSettingsReady then
		pcall(Artemis.VeteranReward.OnCharacterSettingsReady, true)
	end
	if Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnCharacterSettingsReady then
		pcall(Artemis.TreasureHuntNavi.OnCharacterSettingsReady)
	end
	if Artemis.OneOnReferee and Artemis.OneOnReferee.OnCharacterSettingsReady then
		pcall(Artemis.OneOnReferee.OnCharacterSettingsReady)
	end
	if Artemis.Extensions and Artemis.Extensions.RunHook then
		Artemis.Extensions.RunHook("OnCharacterSettingsReady")
	end
	if ChatWindow and ChatWindow.OnCharacterSettingsUpdated then
		pcall(ChatWindow.OnCharacterSettingsUpdated)
	end
	if SkillsWindow and SkillsWindow.OnCharacterSettingsUpdated then
		pcall(SkillsWindow.OnCharacterSettingsUpdated)
	end
	if HotbarSystem then
		if HotbarSystem.PurgeInternalTempHotbars then
			pcall(HotbarSystem.PurgeInternalTempHotbars)
		end
		if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds and HotbarSystem.SpawnNewHotbar then
			for _, hotbarId in pairs(SystemData.Hotbar.HotbarIds) do
				local hid = tonumber(hotbarId)
				local isTemp = HotbarSystem.IsInternalTempHotbar and HotbarSystem.IsInternalTempHotbar(hid)
				if hid and not isTemp then
					local barWin = "Hotbar" .. tostring(hid)
					if SystemData.Hotbar[hid] ~= nil then
						if not DoesWindowNameExist(barWin) then
							pcall(HotbarSystem.SpawnNewHotbar, hid)
						end
					elseif DoesWindowNameExist(barWin) then
						-- BUG-190: Purge orphaned zombie hotbar window whose C++ SystemData.Hotbar[hid] is nil
						pcall(DestroyWindow, barWin)
					end
				end
			end
		end
		if HotbarSystem.EnsureDefaultHotbar then
			pcall(HotbarSystem.EnsureDefaultHotbar)
		end
		if HotbarSystem.ApplyAllHotbarsVisibility then
			pcall(HotbarSystem.ApplyAllHotbarsVisibility)
		end
	end
	if Artemis.LayoutTemplates and Artemis.LayoutTemplates.EnsureInitialCharacterProfile then
		-- BUG-551: Reload saved viewport settings (including custom manual ResizeWindow rect) BEFORE initial profile check
		if Artemis.ControlBar and Artemis.ControlBar.OnCharacterSettingsReady then
			pcall(Artemis.ControlBar.OnCharacterSettingsReady)
		end
		pcall(Artemis.LayoutTemplates.EnsureInitialCharacterProfile)
	elseif Artemis.ControlBar and Artemis.ControlBar.OnCharacterSettingsReady then
		pcall(Artemis.ControlBar.OnCharacterSettingsReady)
	end
	if PartyWindow and PartyWindow.OnCharacterSettingsUpdated then
		pcall(PartyWindow.OnCharacterSettingsUpdated)
	end
	if MobilesOnScreen then
		if MobilesOnScreen.OnCharacterSettingsUpdated then
			pcall(MobilesOnScreen.OnCharacterSettingsUpdated)
		end
		if MobilesOnScreen.ScanAndDockMobiles then
			pcall(MobilesOnScreen.ScanAndDockMobiles, true)
		end
	end
	if PetWindow and PetWindow.UpdatePet then
		pcall(PetWindow.UpdatePet)
	end
	-- [BUG-405] Restore DefaultPet1..5, DefaultObject1..5, TrapBoxID, LootBoxID BEFORE ContainerManager.OnCharacterSettingsReady
	-- so LoginSubBagScan accurately skips the player's saved TrapBoxID.
	if Interface and Interface.LoadSavedActionTargets then
		pcall(Interface.LoadSavedActionTargets)
	end
	-- [BUG-388] Re-evaluate PD & Backpack open states after CHARACTER_SETTINGS_UPDATED finishes loading UIVariables
	if Artemis.PaperdollManager and Artemis.PaperdollManager.OnCharacterSettingsReady then
		pcall(Artemis.PaperdollManager.OnCharacterSettingsReady)
	end
	if Artemis.ContainerManager and Artemis.ContainerManager.OnCharacterSettingsReady then
		pcall(Artemis.ContainerManager.OnCharacterSettingsReady)
	end
	Artemis.PreSaveSanitize()
end

function Interface.UpdateWindowsSettings()
	-- [BUG-403] Suppress early WINDOWS_SETTINGS_UPDATED coordinate flush before initial profile check finishes
	local initDone = (not Artemis or not Artemis.LayoutTemplates) or (Artemis.LayoutTemplates._InitialProfileCheckedThisBoot == true)
	if not initDone and not (Interface and Interface.IsShuttingDown) then
		Artemis.PreSaveSanitize()
		return
	end
	if Hotbar and Hotbar.SaveAllHotbarPositions then
		pcall(Hotbar.SaveAllHotbarPositions)
	end
	if ChatWindow and ChatWindow.SaveSettings then
		pcall(ChatWindow.SaveSettings)
	end
	if PartyWindow and PartyWindow.SaveAllPositionsIfVisible then
		pcall(PartyWindow.SaveAllPositionsIfVisible)
	end
	if WindowUtils and WindowUtils.SendWindowSettings then
		pcall(WindowUtils.SendWindowSettings)
	end
	Artemis.PreSaveSanitize()
end

function Interface.ItemUseRequest()
	if GameData and GameData.UseRequests and GameData.UseRequests.UseItem and GameData.UseRequests.UseItem ~= 0 then
		local usedId = GameData.UseRequests.UseItem
		Interface.LastItem = usedId
		if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnBookItemUsed then
			pcall(Artemis.RunebookManager.OnBookItemUsed, usedId)
		end
		if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.TrackItemUseForBooks then
			pcall(Artemis.TreasureHuntNavi.TrackItemUseForBooks, usedId)
		end
		if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnDigToolItemUsed then
			pcall(Artemis.TreasureHuntNavi.OnDigToolItemUsed, usedId)
		end
		if MapWindow and MapWindow.DeathLocation and MapWindow.ClearDeathLocation then
			local ps = WindowData and WindowData.PlayerStatus
			local pl = WindowData and WindowData.PlayerLocation
			local dl = MapWindow.DeathLocation
			local curHp = tonumber(ps and ps.CurrentHealth) or 0
			local maxHp = tonumber(ps and ps.MaxHealth) or 0
			local engineDead = (IsPlayerDead and select(2, pcall(IsPlayerDead)) == true) or false
			if curHp > 0 and maxHp > 0 and not engineDead and pl and pl.x and pl.y and dl.x and dl.y and (pl.facet or 0) == (dl.facet or 0) then
				local dist = math.max(
					math.abs((tonumber(pl.x) or 0) - (tonumber(dl.x) or 0)),
					math.abs((tonumber(pl.y) or 0) - (tonumber(dl.y) or 0))
				)
				if dist <= 10 then
					local needUnreg = false
					if WindowData and WindowData.ObjectInfo and not WindowData.ObjectInfo[usedId] and RegisterWindowData then
						pcall(RegisterWindowData, WindowData.ObjectInfo.Type, usedId)
						needUnreg = true
					end
					local objInfo  = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[usedId]
					local objType  = tonumber(objInfo and objInfo.objectType) or 0
					local cData    = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[usedId]
					local openInfo = ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[usedId]
					local isCorpse = (objType == 8198)
						or (cData and cData.isCorpse == true)
						or (openInfo and openInfo.isCorpse == true)
					if needUnreg and UnregisterWindowData then
						pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, usedId)
					end
					local inBp = (ContainerWindow and ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(usedId)) == true
					if isCorpse then
						dl.corpseInteracted = true
						pcall(MapWindow.ClearDeathLocation)
					elseif not inBp and objType == 0 then
						dl.corpseInteracted = true
					end
				end
			end
		end
	end
end

function Interface.SpellUseRequest()
	if GameData and GameData.UseRequests and GameData.UseRequests.UseSpellcast and GameData.UseRequests.UseSpellcast ~= 0 then
		Interface.LastSpell = GameData.UseRequests.UseSpellcast
		if OverheadText and OverheadText.OnPlayerSpellRequest then
			pcall(OverheadText.OnPlayerSpellRequest, Interface.LastSpell)
		end
		if Artemis and Artemis.AutoTarget and Artemis.AutoTarget.OnSpellCast and not Artemis.AutoTarget.PendingCast then
			pcall(Artemis.AutoTarget.OnSpellCast, Interface.LastSpell)
		end
	end
end

function Interface.SkillUseRequest()
	-- Post-action notification from C++; never call UserActionUseSkill here to avoid recursion
	local skId = GameData and GameData.UseRequests and tonumber(GameData.UseRequests.UseSkill)
	if skId and skId >= 0 and HotbarSystem and HotbarSystem.OnSkillRequested then
		pcall(HotbarSystem.OnSkillRequested, skId, nil, true)
	end
	if skId == 14 and Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OnSkillUsed then
		pcall(Artemis.FieldEffect.OnSkillUsed, skId, nil)
	end
end

function Interface.VirtueUseRequest()
	-- Post-action notification from C++; never call UserActionUseVirtue here to avoid recursion
	if HotbarSystem and HotbarSystem.OnVirtueUseRequest then
		pcall(HotbarSystem.OnVirtueUseRequest)
	end
end

function Interface.OnDebugPrint()
	if DebugData and DebugData.DebugString and Artemis.Debug then
		Artemis.Debug.PushLog("INFO", DebugData.DebugString)
	end
end

function Interface.EnsureChatTimestampFix()
	if ChatTS and ChatTS.OnSourceChatLogUpdated then
		pcall(ChatTS.OnSourceChatLogUpdated)
	end
end

----------------------------------------------------------------
-- 4. Main Play Window Set Startup (Called by InterfaceCore.lua)
----------------------------------------------------------------
function Interface.CreatePlayWindowSet()
	Interface.IsShuttingDown = false
	Artemis.SafeCall("SanitizeOnBoot", Artemis.PreSaveSanitize)
	Artemis.SafeCall("EngineFixes", Artemis.InitializeViewportAndEngineFixes)

	-- Create essential C++ bridge windows
	if not DoesWindowNameExist("CenterScreenText") then
		pcall(CreateWindow, "CenterScreenText", true)
	end
	if not DoesWindowNameExist("ContextMenu") then
		pcall(CreateWindow, "ContextMenu", false)
	end
	if not DoesWindowNameExist("ItemProperties") then
		pcall(CreateWindow, "ItemProperties", false)
	end

	-- Register core root events
	WindowRegisterEventHandler("Root", SystemData.Events.CHARACTER_SETTINGS_UPDATED, "Interface.RetrieveCharacterSettings")
	WindowRegisterEventHandler("Root", SystemData.Events.WINDOWS_SETTINGS_UPDATED, "Interface.UpdateWindowsSettings")
	WindowRegisterEventHandler("Root", SystemData.Events.ITEM_USE_REQUEST, "Interface.ItemUseRequest")
	WindowRegisterEventHandler("Root", SystemData.Events.SPELL_USE_REQUEST, "Interface.SpellUseRequest")
	WindowRegisterEventHandler("Root", SystemData.Events.SKILL_USE_REQUEST, "Interface.SkillUseRequest")
	WindowRegisterEventHandler("Root", SystemData.Events.VIRTUE_USE_REQUEST, "Interface.VirtueUseRequest")
	WindowRegisterEventHandler("Root", SystemData.Events.DEBUGPRINT_TO_CONSOLE, "Interface.OnDebugPrint")
	-- BUG-302: OBJECT_DELAY_TIME handler is centralized solely in Core/ActionGateEngine.lua (removed duplicate Root registration)

	-- Register standard C++ client window toggle shortcuts not handled by HotbarManager
	if SystemData and SystemData.Events then
		if SystemData.Events.TOGGLE_WORLD_MAP_WINDOW then
			WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_WORLD_MAP_WINDOW, "Actions.ToggleMapWindow")
		end
		if SystemData.Events.TOGGLE_GUILD_WINDOW then
			WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_GUILD_WINDOW, "Actions.ToggleGuildWindow")
		end
		if SystemData.Events.TOGGLE_QUEST_LOG_WINDOW then
			WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_QUEST_LOG_WINDOW, "Actions.ToggleQuestWindow")
		end
		if SystemData.Events.TOGGLE_VIRTUES_WINDOW then
			WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_VIRTUES_WINDOW, "Actions.ToggleVirtuesWindow")
		end
		if SystemData.Events.TOGGLE_HELP_WINDOW then
			WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_HELP_WINDOW, "Actions.ToggleHelpWindow")
		end
	end

	-- Initialize GenericGump / LegacyRunebook Managers
	if GenericGump and GenericGump.RestoreCrashProbeIfSaved then
		Artemis.SafeCall("GenericGump.RestoreProbe", GenericGump.RestoreCrashProbeIfSaved)
	end
	if GGManager and GGManager.Initialize then
		Artemis.SafeCall("GGManager.Init", GGManager.Initialize)
	end
	if LegacyRunebookLoader and LegacyRunebookLoader.Initialize then
		Artemis.SafeCall("LegacyRunebookLoader.Init", LegacyRunebookLoader.Initialize)
	end
	if Artemis.Scheduler and TrackingPointer and TrackingPointer.UpdateAll then
		Artemis.Scheduler.Register("TrackingPointer", "frame", TrackingPointer.UpdateAll)
	end

	-- Route global ToggleWindowByName("SettingsWindow" / "MainMenuWindow") to lazy builders
	if type(ToggleWindowByName) == "function" and not Artemis._WrappedToggleWindowByName then
		local origToggleWindowByName = ToggleWindowByName
		Artemis._WrappedToggleWindowByName = true
		ToggleWindowByName = function(wndName, ...)
			if wndName == "SettingsWindow" and Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.Toggle then
				return Artemis.SettingsMenu.Toggle()
			elseif wndName == "MainMenuWindow" and Artemis and Artemis.MainMenu and Artemis.MainMenu.Toggle then
				return Artemis.MainMenu.Toggle()
			elseif (wndName == "VendorSearch" or wndName == "ArtemisVendorSearchWindow") and Artemis and Artemis.VendorSearch and Artemis.VendorSearch.Toggle then
				return Artemis.VendorSearch.Toggle()
			elseif wndName == "CharacterSheet" and PaperdollWindow and PaperdollWindow.ToggleCharacterSheet then
				return PaperdollWindow.ToggleCharacterSheet()
			end
			return origToggleWindowByName(wndName, ...)
		end
	end

	-- Initialize Kernel Subsystems (DebugConsole is built lazily on first open)
	if Artemis.DataStore and Artemis.DataStore.Initialize then
		Artemis.SafeCall("DataStore.Init", Artemis.DataStore.Initialize)
	end
	if Interface and Interface.LoadSavedActionTargets then
		Artemis.SafeCall("ActionTargets.Load", Interface.LoadSavedActionTargets)
	end
	if Artemis.Theme and Artemis.Theme.LoadSavedSettings then
		Artemis.SafeCall("Theme.LoadSaved", Artemis.Theme.LoadSavedSettings)
	end
	if Artemis.ActionGate and Artemis.ActionGate.Initialize then
		Artemis.SafeCall("ActionGate.Init", Artemis.ActionGate.Initialize)
	end

	-- Initialize Modules (ControlBar ALWAYS first so UI switching is guaranteed!)
	if Artemis.ControlBar and Artemis.ControlBar.Initialize then
		Artemis.SafeCall("ControlBar.Init", Artemis.ControlBar.Initialize)
	end
	if Artemis.MessageConsole and Artemis.MessageConsole.Initialize then
		Artemis.SafeCall("MessageConsole.Init", Artemis.MessageConsole.Initialize)
	end
	if Artemis.SystemMonitor and Artemis.SystemMonitor.Initialize then
		Artemis.SafeCall("SystemMonitor.Init", Artemis.SystemMonitor.Initialize)
	end
	if Artemis.SystemInfo and Artemis.SystemInfo.Initialize then
		Artemis.SafeCall("SystemInfo.Init", Artemis.SystemInfo.Initialize)
	end
	if Artemis.ChronoClock and Artemis.ChronoClock.Initialize then
		Artemis.SafeCall("ChronoClock.Init", Artemis.ChronoClock.Initialize)
	end
	if Artemis.LapTimer and Artemis.LapTimer.Initialize then
		Artemis.SafeCall("LapTimer.Init", Artemis.LapTimer.Initialize)
	end
	if Artemis.ContainerFilter and Artemis.ContainerFilter.Initialize then
		Artemis.SafeCall("ContainerFilter.Init", Artemis.ContainerFilter.Initialize)
	end
	if Artemis.ContainerSearch and Artemis.ContainerSearch.Initialize then
		Artemis.SafeCall("ContainerSearch.Init", Artemis.ContainerSearch.Initialize)
	end
	if Artemis.RareDropAlert and Artemis.RareDropAlert.Initialize then
		Artemis.SafeCall("RareDropAlert.Init", Artemis.RareDropAlert.Initialize)
	end
	if Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.Initialize then
		Artemis.SafeCall("JewelryBoxFilter.Init", Artemis.JewelryBoxFilter.Initialize)
	end
	if Artemis.ContainerManager and Artemis.ContainerManager.Initialize then
		Artemis.SafeCall("ContainerManager.Init", Artemis.ContainerManager.Initialize)
	end
	if Artemis.PaperdollManager and Artemis.PaperdollManager.Initialize then
		Artemis.SafeCall("PaperdollManager.Init", Artemis.PaperdollManager.Initialize)
	end
	if Artemis.PlayerHUD and Artemis.PlayerHUD.Initialize then
		Artemis.SafeCall("PlayerHUD.Init", Artemis.PlayerHUD.Initialize)
	end
	if Artemis.TargetFilter and Artemis.TargetFilter.Initialize then
		Artemis.SafeCall("TargetFilter.Init", Artemis.TargetFilter.Initialize)
	end
	if Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.Initialize then
		Artemis.SafeCall("MonsterNameReplacer.Init", Artemis.MonsterNameReplacer.Initialize)
	end
	if Artemis.CombatHUD and Artemis.CombatHUD.Initialize then
		Artemis.SafeCall("CombatHUD.Init", Artemis.CombatHUD.Initialize)
	end
	if Artemis.MobileArrow and Artemis.MobileArrow.Initialize then
		Artemis.SafeCall("MobileArrow.Init", Artemis.MobileArrow.Initialize)
	end
	if Artemis.MobileHealthBar and Artemis.MobileHealthBar.Initialize then
		Artemis.SafeCall("MobileHealthBar.Init", Artemis.MobileHealthBar.Initialize)
	end
	if Artemis.PetWindow and Artemis.PetWindow.Initialize then
		Artemis.SafeCall("PetWindow.Init", Artemis.PetWindow.Initialize)
	end
	if Artemis.MobilesOnScreen and Artemis.MobilesOnScreen.Initialize then
		Artemis.SafeCall("MobilesOnScreen.Init", Artemis.MobilesOnScreen.Initialize)
	end
	if Artemis.PlayerSpotter and Artemis.PlayerSpotter.Initialize then
		Artemis.SafeCall("PlayerSpotter.Init", Artemis.PlayerSpotter.Initialize)
	end
	if Artemis.HoverTarget and Artemis.HoverTarget.Initialize then
		Artemis.SafeCall("HoverTarget.Init", Artemis.HoverTarget.Initialize)
	end
	if Artemis.SmartTarget and Artemis.SmartTarget.Initialize then
		Artemis.SafeCall("SmartTarget.Init", Artemis.SmartTarget.Initialize)
	end
	if Artemis.PartyWindow and Artemis.PartyWindow.Initialize then
		Artemis.SafeCall("PartyWindow.Init", Artemis.PartyWindow.Initialize)
	end
	if OverheadText and OverheadText.InitializeEvents then
		Artemis.SafeCall("OverheadText.Init", OverheadText.InitializeEvents)
	end
	if DamageWindow and DamageWindow.Initialize then
		Artemis.SafeCall("DamageWindow.Init", DamageWindow.Initialize)
	end
	if ObjectHandleWindow and ObjectHandleWindow.Initialize then
		Artemis.SafeCall("ObjectHandle.Init", ObjectHandleWindow.Initialize)
	end
	if Artemis.AFK and Artemis.AFK.Initialize then
		Artemis.SafeCall("AFKManager.Init", Artemis.AFK.Initialize)
	end
	if Artemis.Entertainment and Artemis.Entertainment.Initialize then
		Artemis.SafeCall("Entertainment.Init", Artemis.Entertainment.Initialize)
	end
	if Artemis.AutoTarget and Artemis.AutoTarget.Initialize then
		Artemis.SafeCall("AutoTarget.Init", Artemis.AutoTarget.Initialize)
	end
	if Artemis.HotbarManager and Artemis.HotbarManager.Initialize then
		Artemis.SafeCall("HotbarManager.Init", Artemis.HotbarManager.Initialize)
	end
	if SkillsWindow and SkillsWindow.Initialize then
		Artemis.SafeCall("SkillsWindow.Init", SkillsWindow.Initialize)
	end
	if Shopkeeper and Shopkeeper.Initialize then
		Artemis.SafeCall("Shopkeeper.Init", Shopkeeper.Initialize)
	end
	if Artemis.Agents and Artemis.Agents.Initialize then
		Artemis.SafeCall("AgentManager.Init", Artemis.Agents.Initialize)
	end
	if Artemis.MacroStudio and Artemis.MacroStudio.Initialize then
		Artemis.SafeCall("MacroStudio.Init", Artemis.MacroStudio.Initialize)
	end
	if ActionsWindow and ActionsWindow.UpdateIcons then
		Artemis.SafeCall("ActionsWindow.UpdateIcons", ActionsWindow.UpdateIcons)
	end
	if Artemis.RunebookManager and Artemis.RunebookManager.Initialize then
		Artemis.SafeCall("RunebookManager.Init", Artemis.RunebookManager.Initialize)
	end
	if Artemis.MapManager and Artemis.MapManager.Initialize then
		Artemis.SafeCall("MapManager.Init", Artemis.MapManager.Initialize)
		if Actions and Artemis.MapManager.ToggleMap then
			Actions.ToggleMapWindow = function()
				Artemis.MapManager.ToggleMap()
			end
		end
	end
	if Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.Initialize then
		Artemis.SafeCall("TreasureHuntNavi.Init", Artemis.TreasureHuntNavi.Initialize)
	end
	if Artemis.BoatAutopilot and Artemis.BoatAutopilot.Initialize then
		Artemis.SafeCall("BoatAutopilot.Init", Artemis.BoatAutopilot.Initialize)
	end
	if Artemis.NinjaBeltCrafter and Artemis.NinjaBeltCrafter.Initialize then
		Artemis.SafeCall("NinjaBeltCrafter.Init", Artemis.NinjaBeltCrafter.Initialize)
	end
	if Artemis.ChatCopy and Artemis.ChatCopy.Initialize then
		Artemis.SafeCall("ChatCopyOverlay.Init", Artemis.ChatCopy.Initialize)
	end
	if Artemis.OneOnReferee and Artemis.OneOnReferee.Initialize then
		Artemis.SafeCall("OneOnReferee.Init", Artemis.OneOnReferee.Initialize)
	end
	if Artemis.VeteranReward and Artemis.VeteranReward.Initialize then
		Artemis.SafeCall("VeteranReward.Init", Artemis.VeteranReward.Initialize)
	end
	if Artemis.AnimalLore and Artemis.AnimalLore.Initialize then
		Artemis.SafeCall("AnimalLore.Init", Artemis.AnimalLore.Initialize)
	end
	if Artemis.VendorSearch and Artemis.VendorSearch.Initialize then
		Artemis.SafeCall("VendorSearch.Init", Artemis.VendorSearch.Initialize)
	end
	if Artemis.EquipPropCopy and Artemis.EquipPropCopy.Initialize then
		Artemis.SafeCall("EquipPropCopy.Init", Artemis.EquipPropCopy.Initialize)
	end
	if Artemis.ArcaneEquip and Artemis.ArcaneEquip.Initialize then
		Artemis.SafeCall("ArcaneEquip.Init", Artemis.ArcaneEquip.Initialize)
	end
	if Artemis.FieldEffect and Artemis.FieldEffect.Initialize then
		Artemis.SafeCall("FieldEffect.Init", Artemis.FieldEffect.Initialize)
	end
	if Artemis.CombatVignetteAndCompass and Artemis.CombatVignetteAndCompass.Initialize then
		Artemis.SafeCall("CombatVignetteAndCompass.Init", Artemis.CombatVignetteAndCompass.Initialize)
	end
	if Artemis.WorldAtmosphere and Artemis.WorldAtmosphere.Initialize then
		Artemis.SafeCall("WorldAtmosphere.Init", Artemis.WorldAtmosphere.Initialize)
	end
	if Artemis.LayoutTemplates and Artemis.LayoutTemplates.Initialize then
		Artemis.SafeCall("LayoutTemplates.Init", Artemis.LayoutTemplates.Initialize)
	end
	if Artemis.SettingsMenu and Artemis.SettingsMenu.Initialize then
		Artemis.SafeCall("SettingsMenu.Init", Artemis.SettingsMenu.Initialize)
	end
	if Artemis.SmartLogout and Artemis.SmartLogout.Initialize then
		Artemis.SafeCall("SmartLogout.Init", Artemis.SmartLogout.Initialize)
	end
	if Artemis.MainMenu and Artemis.MainMenu.Initialize then
		Artemis.SafeCall("MainMenu.Init", Artemis.MainMenu.Initialize)
	end
	if Artemis.TestStudio and Artemis.TestStudio.Initialize then
		Artemis.SafeCall("TestStudio.Init", Artemis.TestStudio.Initialize)
	end
	if Artemis.Extensions and Artemis.Extensions.RunHook then
		Artemis.Extensions.RunHook("Initialize")
	end
	if Artemis.Theme and Artemis.Theme.GetSettingsSignature then
		Artemis.Theme._LastAppliedSignature = Artemis.Theme.GetSettingsSignature()
	end

	-- Register GenericGump UTF-8 label fixer and GumpsParsing on frame (when pending) + FastTick (dirty-gated)
	if Artemis.Scheduler and GenericGump and GenericGump.FixGarbledLabels then
		Artemis.Scheduler.Register("GenericGumpFrame", "frame", function()
			if GenericGump.HasPendingLabels
				or (GenericGump.LastGump and GenericGump.LastGump ~= "")
				or (GenericGump.PendingRefreshedGumps and next(GenericGump.PendingRefreshedGumps) ~= nil)
			then
				if GumpsParsing and GumpsParsing.CheckGumpType then
					GumpsParsing.CheckGumpType(0)
				elseif GenericGump.HasPendingLabels then
					GenericGump.FixGarbledLabels()
				end
			end
		end)
		Artemis.Scheduler.Register("GenericGumpFix", "fast", function()
			local needWork = (GenericGump.IsDirty == true)
				or (GenericGump.HasPendingLabels == true)
				or (GenericGump.LastGump ~= nil and GenericGump.LastGump ~= "")
				or (GenericGump.PendingRefreshedGumps ~= nil and next(GenericGump.PendingRefreshedGumps) ~= nil)
				or (PaperdollWindow and PaperdollWindow.IsSilentInsuranceActive and PaperdollWindow.IsSilentInsuranceActive() == true)
				or (Artemis.VeteranReward and Artemis.VeteranReward.OnGumpTick ~= nil)
			if not needWork and GumpData and GumpData.Gumps and GumpsParsing and GumpsParsing.ParsedGumps then
				for gId, _ in pairs(GumpData.Gumps) do
					if not GumpsParsing.ParsedGumps[gId] then
						needWork = true
						break
					end
				end
			end
			if not needWork then return end
			if GumpsParsing and GumpsParsing.CheckGumpType then
				GumpsParsing.CheckGumpType(0)
			elseif GenericGump.HasPendingLabels then
				GenericGump.FixGarbledLabels()
			end
		end)
	end

	-- Register 1Hz Wall-Clock Synchronizer via C++ GetCurrentDateTime()
	local function SyncSystemClock()
		if GetCurrentDateTime then
			local ok, ts, yyyy, mm, dd, h, m, s = pcall(GetCurrentDateTime)
			if ok and ts then
				Interface.Clock = Interface.Clock or {}
				Interface.Clock.Timestamp = tonumber(ts) or 0
				Interface.Clock.YYYY      = 1900 + (tonumber(yyyy) or 0)
				Interface.Clock.MM        = 1 + (tonumber(mm) or 0)
				Interface.Clock.DD        = tonumber(dd) or 1
				Interface.Clock.h         = tonumber(h) or 0
				Interface.Clock.m         = tonumber(m) or 0
				Interface.Clock.s         = tonumber(s) or 0
			end
		end
	end
	SyncSystemClock()
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("SystemClockSync", "slow", SyncSystemClock)
		-- BUG-290: 1-shot safety net in case CHARACTER_SETTINGS_UPDATED is delayed or missed on brand-new character login
		if Artemis.Scheduler.After then
			Artemis.Scheduler.After(1.2, function()
				if Artemis.LayoutTemplates
					and not Artemis.LayoutTemplates._InitialProfileCheckedThisBoot
					and Artemis.LayoutTemplates.EnsureInitialCharacterProfile then
					if HotbarSystem and HotbarSystem.EnsureDefaultHotbar and not DoesWindowNameExist("Hotbar1") then
						pcall(HotbarSystem.EnsureDefaultHotbar)
					end
					pcall(Artemis.LayoutTemplates.EnsureInitialCharacterProfile)
				end
				-- BUG-458 / BUG-466: Only run once playerId > 0 so early boot never prematurely locks charSettingsSynced
				local pidBoot = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
				if pidBoot > 0 and SkillsWindow then
					if SkillsWindow.OnCharacterSettingsUpdated and not SkillsWindow._CharSettingsSynced then
						pcall(SkillsWindow.OnCharacterSettingsUpdated)
					elseif SkillsWindow.TryRestoreTracker then
						pcall(SkillsWindow.TryRestoreTracker, "boot_1.2s")
					end
				end
			end)
		end
	end

	Artemis.Log("Artemis v" .. tostring(Artemis.Version) .. " Kernel & Combat HUD initialized.")
end

----------------------------------------------------------------
-- 5. Per-Frame Update & Shutdown (Called by InterfaceCore.lua)
----------------------------------------------------------------
Artemis.LOGOUT_TRACE_FILE          = "logs/artemis_logout_trace.txt"
Artemis.LOGOUT_TRACE_FILE_FALLBACK = "UserInterface/Artemis/artemis_logout_trace.txt"
Artemis._LogoutTraceLines          = Artemis._LogoutTraceLines or {}

function Artemis.FlushLogoutTrace()
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return
	end
	if type(Artemis._LogoutTraceLines) ~= "table" or #Artemis._LogoutTraceLines == 0 then
		return
	end
	local function flushFile(logName, filePath)
		if not filePath or filePath == "" then return end
		pcall(TextLogDestroy, logName)
		pcall(TextLogCreate, logName, 256)
		if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
		if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
		if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
		pcall(TextLogSetEnabled, logName, true)
		pcall(TextLogClear, logName)
		pcall(TextLogSetIncrementalSaving, logName, true, filePath)
		for i = 1, #Artemis._LogoutTraceLines do
			pcall(TextLogAddEntry, logName, 1, StringToWString(Artemis._LogoutTraceLines[i]))
		end
		pcall(TextLogSetEnabled, logName, false)
		pcall(TextLogDestroy, logName)
	end

	flushFile("ArtemisLogoutTraceL", Artemis.LOGOUT_TRACE_FILE)
	flushFile("ArtemisLogoutTraceU", Artemis.LOGOUT_TRACE_FILE_FALLBACK)
end

function Artemis.WriteLogoutTrace(stepTag, resetLog, flushNow)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return
	end
	if resetLog then
		Artemis._LogoutTraceLines = {}
	end
	local tsStr = "00:00:00"
	if GetCurrentDateTime then
		local ok, _, yyyy, mm, dd, h, m, s = pcall(GetCurrentDateTime)
		if ok then
			tsStr = string.format("%04d-%02d-%02d %02d:%02d:%02d", 1900 + (tonumber(yyyy) or 0), 1 + (tonumber(mm) or 0), tonumber(dd) or 1, tonumber(h) or 0, tonumber(m) or 0, tonumber(s) or 0)
		end
	end
	local line = string.format("[%s] %s", tsStr, tostring(stepTag or ""))
	Artemis._LogoutTraceLines[#Artemis._LogoutTraceLines + 1] = line
	if #Artemis._LogoutTraceLines > 160 then
		table.remove(Artemis._LogoutTraceLines, 1)
	end
	-- During Interface.Shutdown(), buffer in memory (O(1)) and flush once at INTERFACE_SHUTDOWN_DONE
	-- instead of rewriting two files synchronously on every step (O(N^2)).
	if flushNow == true or not (Interface and Interface.IsShuttingDown) then
		Artemis.FlushLogoutTrace()
	end
end

function Interface.Update(timePassed)
	if Interface.IsShuttingDown then
		return
	end
	local dt = tonumber(timePassed) or 0
	Interface.DeltaTime = dt
	Interface.TimeSinceLogin = Interface.TimeSinceLogin + dt

	if Interface.LastSpecialMoveTime and Interface.LastSpecialMoveTime > 0 then
		Interface.LastSpecialMoveTime = math.max(0, Interface.LastSpecialMoveTime - dt)
		if CharacterAbilities and CharacterAbilities.OnCooldownTick then
			pcall(CharacterAbilities.OnCooldownTick, Interface.LastSpecialMoveTime)
		end
	end

	-- Note: InterfaceCore.Update(timePassed) already calls WindowUtils.Update(timePassed)
	-- (which includes SnapUtils.SnapUpdate) right before Interface.Update(timePassed).
	if not (WindowUtils and WindowUtils.Update) and SnapUtils and SnapUtils.SnapUpdate then
		pcall(SnapUtils.SnapUpdate, dt)
	end

	if Artemis.Scheduler and Artemis.Scheduler.Update then
		Artemis.Scheduler.Update(dt)
	end

	if DamageWindow and DamageWindow.UpdateTime then
		pcall(DamageWindow.UpdateTime, dt)
	end
	if OverheadText and OverheadText.Update then
		pcall(OverheadText.Update, dt)
	end
	if ObjectHandleWindow and ObjectHandleWindow.UpdateActive then
		pcall(ObjectHandleWindow.UpdateActive, dt)
	end
	if Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.Update then
		pcall(Artemis.TreasureHuntNavi.Update, dt)
	end
	if Artemis.OneOnReferee and Artemis.OneOnReferee.Update then
		pcall(Artemis.OneOnReferee.Update, dt)
	end
	if Artemis.VendorSearch and Artemis.VendorSearch.Update then
		pcall(Artemis.VendorSearch.Update, dt)
	end
	if Artemis.Extensions and Artemis.Extensions.RunHook then
		Artemis.Extensions.RunHook("Update", dt)
	end

	if ChatTS and ChatTS.OnSourceChatLogUpdated then
		pcall(ChatTS.OnSourceChatLogUpdated)
	end
end

function Interface.Shutdown()
	Interface.IsShuttingDown = true
	if BuffDebuff then
		BuffDebuff.IsShuttingDown = true
	end
	local alreadyFlushedByLogout = (Artemis.SmartLogout and Artemis.SmartLogout._PendingLogoutCommitted == true)
	Artemis.WriteLogoutTrace("INTERFACE_SHUTDOWN_BEGIN|flushed=" .. tostring(alreadyFlushedByLogout), not alreadyFlushedByLogout)

	local function RunShutdownStep(stepName, fn)
		if type(fn) ~= "function" then return end
		Artemis.WriteLogoutTrace("SHUTDOWN_STEP|" .. stepName .. "|BEGIN")
		local ok, err = pcall(fn)
		if ok then
			Artemis.WriteLogoutTrace("SHUTDOWN_STEP|" .. stepName .. "|END")
		else
			Artemis.WriteLogoutTrace("SHUTDOWN_STEP|" .. stepName .. "|ERR|" .. tostring(err))
		end
	end

	-- 1. Stop Scheduler & ActionGate first so no frame/fast/slow callbacks fire during teardown
	if Artemis.Scheduler and Artemis.Scheduler.Shutdown then
		RunShutdownStep("Scheduler.Shutdown", Artemis.Scheduler.Shutdown)
	end
	if Artemis.ActionGate and Artemis.ActionGate.StopAll then
		RunShutdownStep("ActionGate.StopAll", function() Artemis.ActionGate.StopAll("interface_shutdown") end)
	end
	if Artemis.Extensions and Artemis.Extensions.RunHook then
		RunShutdownStep("Extensions.Shutdown", function() Artemis.Extensions.RunHook("Shutdown") end)
	end

	-- 2. Detach world-object windows (OverheadText pool & FieldEffect probes) while all Root children are still 100% alive!
	if OverheadText and OverheadText.PrepareForShutdown then
		RunShutdownStep("OverheadText.PrepareForShutdown", OverheadText.PrepareForShutdown)
	end
	if Artemis.FieldEffect and Artemis.FieldEffect.Shutdown then
		RunShutdownStep("FieldEffect.Shutdown", Artemis.FieldEffect.Shutdown)
	end
	if Artemis.CombatVignetteAndCompass and Artemis.CombatVignetteAndCompass.Shutdown then
		RunShutdownStep("CombatVignetteAndCompass.Shutdown", Artemis.CombatVignetteAndCompass.Shutdown)
	end
	if Artemis.WorldAtmosphere and Artemis.WorldAtmosphere.Shutdown then
		RunShutdownStep("WorldAtmosphere.Shutdown", Artemis.WorldAtmosphere.Shutdown)
	end
	if Artemis.PlayerSpotter and Artemis.PlayerSpotter.Shutdown then
		RunShutdownStep("PlayerSpotter.Shutdown", Artemis.PlayerSpotter.Shutdown)
	end
	if Artemis.HoverTarget and Artemis.HoverTarget.Shutdown then
		RunShutdownStep("HoverTarget.Shutdown", Artemis.HoverTarget.Shutdown)
	end
	if Artemis.MobileArrow and Artemis.MobileArrow.Shutdown then
		RunShutdownStep("MobileArrow.Shutdown", Artemis.MobileArrow.Shutdown)
	end

	-- 3. Save settings (skip redundant save if SmartLogout.TriggerLogout already flushed moments ago)
	if not alreadyFlushedByLogout then
		-- [BUG-388] One-way protection for live open PD / Backpack on disconnect / non-SmartLogout exit
		RunShutdownStep("PreserveLivePdBpOpenState", function()
			if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
				if pid > 0 then
					local pdWin = "PaperdollWindow" .. tostring(pid)
					if DoesWindowNameExist(pdWin) and WindowGetShowing(pdWin) then
						Artemis.DataStore.SaveBoolean("PaperdollOpen", true)
					end
				end
				local bpId = (ContainerWindow and tonumber(ContainerWindow.PlayerBackpack)) or 0
				if bpId > 0 then
					local bpWin = "ContainerWindow_" .. tostring(bpId)
					if DoesWindowNameExist(bpWin) and WindowGetShowing(bpWin) then
						Artemis.DataStore.SaveBoolean("Artemis_BackpackOpen", true)
						Artemis.DataStore.SaveBoolean("BackpackOpen", true)
					end
				end
				-- [BUG-460] One-way protection for live open SkillsTrackerWindow on non-SmartLogout exit
				if DoesWindowNameExist("SkillsTrackerWindow") and WindowGetShowing("SkillsTrackerWindow") then
					Artemis.DataStore.SaveBoolean("ShowTracker", true)
					if Interface and Interface.SaveBoolean and Interface.SaveBoolean ~= Artemis.DataStore.SaveBoolean then
						Interface.SaveBoolean("ShowTracker", true)
					end
				end
			end
		end)
		if Hotbar and Hotbar.SaveAllHotbarPositions then
			RunShutdownStep("Hotbar.SaveAllHotbarPositions", Hotbar.SaveAllHotbarPositions)
		end
		if ChatWindow and ChatWindow.SaveSettings then
			RunShutdownStep("ChatWindow.SaveSettings", ChatWindow.SaveSettings)
		end
		RunShutdownStep("Artemis.PreSaveSanitize", Artemis.PreSaveSanitize)
	end

	-- BUG-552: Always restore original LegacyContainers value before C++ SaveCharacterSettings on exit
	if Artemis.RestoreOriginalLegacyContainersForSave then
		RunShutdownStep("Artemis.RestoreOriginalLegacyContainersForSave", Artemis.RestoreOriginalLegacyContainersForSave)
	end

	if DamageWindow and DamageWindow.Shutdown then
		RunShutdownStep("DamageWindow.Shutdown", DamageWindow.Shutdown)
	end
	if ObjectHandleWindow and ObjectHandleWindow.DestroyObjectHandles then
		RunShutdownStep("ObjectHandleWindow.DestroyObjectHandles", ObjectHandleWindow.DestroyObjectHandles)
	end
	if Artemis.CombatHUD and Artemis.CombatHUD.Shutdown then
		RunShutdownStep("CombatHUD.Shutdown", Artemis.CombatHUD.Shutdown)
	end
	if Artemis.PetWindow and Artemis.PetWindow.Shutdown then
		RunShutdownStep("PetWindow.Shutdown", Artemis.PetWindow.Shutdown)
	end
	if Artemis.PartyWindow and Artemis.PartyWindow.Shutdown then
		RunShutdownStep("PartyWindow.Shutdown", Artemis.PartyWindow.Shutdown)
	end
	if Artemis.MobilesOnScreen and Artemis.MobilesOnScreen.Shutdown then
		RunShutdownStep("MobilesOnScreen.Shutdown", Artemis.MobilesOnScreen.Shutdown)
	end
	if Artemis.AutoTarget and Artemis.AutoTarget.Shutdown then
		RunShutdownStep("AutoTarget.Shutdown", Artemis.AutoTarget.Shutdown)
	end
	if Artemis.SmartTarget and Artemis.SmartTarget.Shutdown then
		RunShutdownStep("SmartTarget.Shutdown", Artemis.SmartTarget.Shutdown)
	end
	if Artemis.TargetFilter and Artemis.TargetFilter.Shutdown then
		RunShutdownStep("TargetFilter.Shutdown", Artemis.TargetFilter.Shutdown)
	end
	if Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.Shutdown then
		RunShutdownStep("MonsterNameReplacer.Shutdown", Artemis.MonsterNameReplacer.Shutdown)
	end
	if Artemis.JewelryBoxFilter and Artemis.JewelryBoxFilter.Shutdown then
		RunShutdownStep("JewelryBoxFilter.Shutdown", Artemis.JewelryBoxFilter.Shutdown)
	end
	if Artemis.ContainerSearch and Artemis.ContainerSearch.Shutdown then
		RunShutdownStep("ContainerSearch.Shutdown", Artemis.ContainerSearch.Shutdown)
	end
	if Artemis.ContainerFilter and Artemis.ContainerFilter.Shutdown then
		RunShutdownStep("ContainerFilter.Shutdown", Artemis.ContainerFilter.Shutdown)
	end
	if Artemis.Entertainment and Artemis.Entertainment.Shutdown then
		RunShutdownStep("Entertainment.Shutdown", Artemis.Entertainment.Shutdown)
	end
	if Artemis.Agents and Artemis.Agents.Shutdown then
		RunShutdownStep("Agents.Shutdown", Artemis.Agents.Shutdown)
	end
	if Artemis.MacroStudio and Artemis.MacroStudio.Shutdown then
		RunShutdownStep("MacroStudio.Shutdown", Artemis.MacroStudio.Shutdown)
	end
	if Artemis.ActionEditor and Artemis.ActionEditor.Close then
		RunShutdownStep("ActionEditor.Close", Artemis.ActionEditor.Close)
	end
	if SkillsWindow and SkillsWindow.Shutdown then
		RunShutdownStep("SkillsWindow.Shutdown", SkillsWindow.Shutdown)
	end
	if Artemis.SmartLogout and Artemis.SmartLogout.Shutdown then
		RunShutdownStep("SmartLogout.Shutdown", Artemis.SmartLogout.Shutdown)
	end
	if Artemis.MessageConsole and Artemis.MessageConsole.Shutdown then
		RunShutdownStep("MessageConsole.Shutdown", Artemis.MessageConsole.Shutdown)
	end
	if Artemis.SystemInfo and Artemis.SystemInfo.Shutdown then
		RunShutdownStep("SystemInfo.Shutdown", Artemis.SystemInfo.Shutdown)
	end
	if Artemis.ChronoClock and Artemis.ChronoClock.Shutdown then
		RunShutdownStep("ChronoClock.Shutdown", Artemis.ChronoClock.Shutdown)
	end
	if Artemis.LapTimer and Artemis.LapTimer.Shutdown then
		RunShutdownStep("LapTimer.Shutdown", Artemis.LapTimer.Shutdown)
	end
	if Artemis.RareDropAlert and Artemis.RareDropAlert.Shutdown then
		RunShutdownStep("RareDropAlert.Shutdown", Artemis.RareDropAlert.Shutdown)
	end
	if Artemis.VeteranReward and Artemis.VeteranReward.Shutdown then
		RunShutdownStep("VeteranReward.Shutdown", Artemis.VeteranReward.Shutdown)
	end
	if Artemis.AnimalLore and Artemis.AnimalLore.Shutdown then
		RunShutdownStep("AnimalLore.Shutdown", Artemis.AnimalLore.Shutdown)
	end
	if Artemis.VendorSearch and Artemis.VendorSearch.Shutdown then
		RunShutdownStep("VendorSearch.Shutdown", Artemis.VendorSearch.Shutdown)
	end
	if Artemis.EquipPropCopy and Artemis.EquipPropCopy.Shutdown then
		RunShutdownStep("EquipPropCopy.Shutdown", Artemis.EquipPropCopy.Shutdown)
	end
	if Artemis.ArcaneEquip and Artemis.ArcaneEquip.Shutdown then
		RunShutdownStep("ArcaneEquip.Shutdown", Artemis.ArcaneEquip.Shutdown)
	end
	if Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.Shutdown then
		RunShutdownStep("TreasureHuntNavi.Shutdown", Artemis.TreasureHuntNavi.Shutdown)
	end
	if Artemis.BoatAutopilot and Artemis.BoatAutopilot.Shutdown then
		RunShutdownStep("BoatAutopilot.Shutdown", Artemis.BoatAutopilot.Shutdown)
	end
	if Artemis.ChatCopy and Artemis.ChatCopy.Shutdown then
		RunShutdownStep("ChatCopyOverlay.Shutdown", Artemis.ChatCopy.Shutdown)
	end
	if Artemis.OneOnReferee and Artemis.OneOnReferee.Shutdown then
		RunShutdownStep("OneOnReferee.Shutdown", Artemis.OneOnReferee.Shutdown)
	end
	if Artemis.LayoutTemplates and Artemis.LayoutTemplates.Shutdown then
		RunShutdownStep("LayoutTemplates.Shutdown", Artemis.LayoutTemplates.Shutdown)
	end
	if HotbarSystem and HotbarSystem.Shutdown then
		RunShutdownStep("HotbarSystem.Shutdown", HotbarSystem.Shutdown)
	end
	if EquipmentData and EquipmentData.Shutdown then
		RunShutdownStep("EquipmentData.Shutdown", EquipmentData.Shutdown)
	end
	if ChatTS and ChatTS.Shutdown then
		RunShutdownStep("ChatTS.Shutdown", ChatTS.Shutdown)
	end
	if Artemis.DataStore and Artemis.DataStore.Shutdown then
		RunShutdownStep("DataStore.Shutdown", Artemis.DataStore.Shutdown)
	end

	-- R-01-82: Neutralize all remaining Source/ & UO_ChatWindow/Source/ XML OnShutdown callbacks
	-- so C++ RootWindow->Destroy() (0x8db4db) executes ZERO Lua teardown code on half-destroyed sibling windows!
	local noop = function() end
	local shutdownTables = {
		ChatWindow,
		ChatOptionsWindow,
		ChatFiltersWindow,
		ChatFontWindow,
		DebugWindow,
		ResizeWindow,
		LegacyRunebook,
		BookTemplate,
		PropertiesInfo,
	}
	for _, tbl in ipairs(shutdownTables) do
		if type(tbl) == "table" and type(tbl.Shutdown) == "function" then
			tbl.Shutdown = noop
		end
	end

	Artemis.WriteLogoutTrace("INTERFACE_SHUTDOWN_DONE|AWAITING_CPP_ROOT_DESTROY", false, true)
end
