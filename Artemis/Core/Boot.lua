----------------------------------------------------------------
-- Artemis Micro-Kernel Bootstrap & Lifecycle Controller
-- File: Core/Boot.lua
--
-- Implements the Interface.* entry points invoked by UOSA.exe's
-- InterfaceCore.lua, coordinates module startup/shutdown, and
-- provides 1-click UI hot-swapping (Artemis <-> Cepa <-> Onion).
----------------------------------------------------------------

Artemis = Artemis or {}
Interface = Interface or {}
Interface.DebugMode = false
Interface.LoadedSettings = true
Interface.TimeSinceLogin = 0
Interface.DeltaTime = 0

----------------------------------------------------------------
-- 1. Instant UI Hot-Swap & Reload API
----------------------------------------------------------------
function Artemis.PreSaveSanitize()
	if BuffDebuff and BuffDebuff.SaveStateToSettings and not BuffDebuff.IsShuttingDown and BuffDebuff.TableOrder and #BuffDebuff.TableOrder > 0 then
		pcall(BuffDebuff.SaveStateToSettings)
	end
	if Interface and Interface.SanitizeUIVariablesInMemory then
		pcall(Interface.SanitizeUIVariablesInMemory)
	end
end

function Artemis.ReloadUI()
	Artemis.PreSaveSanitize()
	if InterfaceCore and InterfaceCore.ReloadUI then
		InterfaceCore.ReloadUI()
	elseif BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.RELOAD_INTERFACE then
		BroadcastEvent(SystemData.Events.RELOAD_INTERFACE)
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
	if SystemData and SystemData.Settings and SystemData.Settings.Interface then
		if not SystemData.Settings.Interface.LegacyContainers then
			SystemData.Settings.Interface.LegacyContainers = true
			if UserSettingsChanged then
				pcall(UserSettingsChanged)
			end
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
-- 3. Root Event Handlers & C++ Callbacks
----------------------------------------------------------------
function Interface.RetrieveCharacterSettings()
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
	if ChatWindow and ChatWindow.OnCharacterSettingsUpdated then
		pcall(ChatWindow.OnCharacterSettingsUpdated)
	end
	if SkillsWindow and SkillsWindow.OnCharacterSettingsUpdated then
		pcall(SkillsWindow.OnCharacterSettingsUpdated)
	end
	if HotbarSystem then
		if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds and HotbarSystem.SpawnNewHotbar then
			for _, hotbarId in pairs(SystemData.Hotbar.HotbarIds) do
				local hid = tonumber(hotbarId)
				if hid and not DoesWindowNameExist("Hotbar" .. tostring(hid)) then
					pcall(HotbarSystem.SpawnNewHotbar, hid)
				end
			end
		end
		if HotbarSystem.EnsureDefaultHotbar then
			pcall(HotbarSystem.EnsureDefaultHotbar)
		end
	end
	Artemis.PreSaveSanitize()
end

function Interface.UpdateWindowsSettings()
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
	end
end

function Interface.SpellUseRequest()
	if GameData and GameData.UseRequests and GameData.UseRequests.UseSpellcast and GameData.UseRequests.UseSpellcast ~= 0 then
		Interface.LastSpell = GameData.UseRequests.UseSpellcast
		if OverheadText and OverheadText.OnPlayerSpellRequest then
			pcall(OverheadText.OnPlayerSpellRequest, Interface.LastSpell)
		end
	end
end

function Interface.SkillUseRequest()
	-- Post-action notification from C++; never call UserActionUseSkill here to avoid recursion
end

function Interface.VirtueUseRequest()
	-- Post-action notification from C++; never call UserActionUseVirtue here to avoid recursion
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
	if SystemData and SystemData.Events and SystemData.Events.OBJECT_DELAY_TIME and Artemis.ActionGate then
		ArtemisActionGate = Artemis.ActionGate
		WindowRegisterEventHandler("Root", SystemData.Events.OBJECT_DELAY_TIME, "ArtemisActionGate.OnObjectDelayEvent")
	end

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
	if GGManager and GGManager.Initialize then
		Artemis.SafeCall("GGManager.Init", GGManager.Initialize)
	end
	if LegacyRunebookLoader and LegacyRunebookLoader.Initialize then
		Artemis.SafeCall("LegacyRunebookLoader.Init", LegacyRunebookLoader.Initialize)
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
			end
			return origToggleWindowByName(wndName, ...)
		end
	end

	-- Initialize Kernel Subsystems (DebugConsole is built lazily on first open)
	if Artemis.DataStore and Artemis.DataStore.Initialize then
		Artemis.SafeCall("DataStore.Init", Artemis.DataStore.Initialize)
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
	if Artemis.SystemMonitor and Artemis.SystemMonitor.Initialize then
		Artemis.SafeCall("SystemMonitor.Init", Artemis.SystemMonitor.Initialize)
	end
	if Artemis.ContainerFilter and Artemis.ContainerFilter.Initialize then
		Artemis.SafeCall("ContainerFilter.Init", Artemis.ContainerFilter.Initialize)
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
	if Artemis.CombatHUD and Artemis.CombatHUD.Initialize then
		Artemis.SafeCall("CombatHUD.Init", Artemis.CombatHUD.Initialize)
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
	if Artemis.OneOnReferee and Artemis.OneOnReferee.Initialize then
		Artemis.SafeCall("OneOnReferee.Init", Artemis.OneOnReferee.Initialize)
	end
	if Artemis.VeteranReward and Artemis.VeteranReward.Initialize then
		Artemis.SafeCall("VeteranReward.Init", Artemis.VeteranReward.Initialize)
	end
	if Artemis.AnimalLore and Artemis.AnimalLore.Initialize then
		Artemis.SafeCall("AnimalLore.Init", Artemis.AnimalLore.Initialize)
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
	if Artemis.Theme and Artemis.Theme.ApplyAllLiveWindows then
		Artemis.SafeCall("Theme.ApplyOnBoot", Artemis.Theme.ApplyAllLiveWindows)
	end

	-- Register GenericGump UTF-8 label fixer and GumpsParsing on FastTick
	if Artemis.Scheduler and GenericGump and GenericGump.FixGarbledLabels then
		Artemis.Scheduler.Register("GenericGumpFix", "fast", function()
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
	end

	Artemis.Log("Artemis v" .. tostring(Artemis.Version) .. " Kernel & Combat HUD initialized.")
end

----------------------------------------------------------------
-- 5. Per-Frame Update & Shutdown (Called by InterfaceCore.lua)
----------------------------------------------------------------
function Interface.Update(timePassed)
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

	if ChatTS and ChatTS.OnSourceChatLogUpdated then
		pcall(ChatTS.OnSourceChatLogUpdated)
	end
end

function Interface.Shutdown()
	Artemis.PreSaveSanitize()
	if DamageWindow and DamageWindow.Shutdown then
		pcall(DamageWindow.Shutdown)
	end
	if ObjectHandleWindow and ObjectHandleWindow.DestroyObjectHandles then
		pcall(ObjectHandleWindow.DestroyObjectHandles)
	end
	if Artemis.CombatHUD and Artemis.CombatHUD.Shutdown then
		pcall(Artemis.CombatHUD.Shutdown)
	end
	if Artemis.PetWindow and Artemis.PetWindow.Shutdown then
		pcall(Artemis.PetWindow.Shutdown)
	end
	if Artemis.PartyWindow and Artemis.PartyWindow.Shutdown then
		pcall(Artemis.PartyWindow.Shutdown)
	end
	if Artemis.MobilesOnScreen and Artemis.MobilesOnScreen.Shutdown then
		pcall(Artemis.MobilesOnScreen.Shutdown)
	end
	if Artemis.SmartTarget and Artemis.SmartTarget.Shutdown then
		pcall(Artemis.SmartTarget.Shutdown)
	end
	if Artemis.TargetFilter and Artemis.TargetFilter.Shutdown then
		pcall(Artemis.TargetFilter.Shutdown)
	end
	if Artemis.ContainerFilter and Artemis.ContainerFilter.Shutdown then
		pcall(Artemis.ContainerFilter.Shutdown)
	end
	if Artemis.Entertainment and Artemis.Entertainment.Shutdown then
		pcall(Artemis.Entertainment.Shutdown)
	end
	if Artemis.Agents and Artemis.Agents.Shutdown then
		pcall(Artemis.Agents.Shutdown)
	end
	if Artemis.MacroStudio and Artemis.MacroStudio.Shutdown then
		pcall(Artemis.MacroStudio.Shutdown)
	end
	if Artemis.ActionEditor and Artemis.ActionEditor.Close then
		pcall(Artemis.ActionEditor.Close)
	end
	if SkillsWindow and SkillsWindow.Shutdown then
		pcall(SkillsWindow.Shutdown)
	end
	if Artemis.SmartLogout and Artemis.SmartLogout.Shutdown then
		pcall(Artemis.SmartLogout.Shutdown)
	end
	if Artemis.VeteranReward and Artemis.VeteranReward.Shutdown then
		pcall(Artemis.VeteranReward.Shutdown)
	end
	if Artemis.AnimalLore and Artemis.AnimalLore.Shutdown then
		pcall(Artemis.AnimalLore.Shutdown)
	end
	if Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.Shutdown then
		pcall(Artemis.TreasureHuntNavi.Shutdown)
	end
	if Artemis.OneOnReferee and Artemis.OneOnReferee.Shutdown then
		pcall(Artemis.OneOnReferee.Shutdown)
	end
	if Artemis.LayoutTemplates and Artemis.LayoutTemplates.Shutdown then
		pcall(Artemis.LayoutTemplates.Shutdown)
	end
	if HotbarSystem and HotbarSystem.Shutdown then
		pcall(HotbarSystem.Shutdown)
	end
	if EquipmentData and EquipmentData.Shutdown then
		pcall(EquipmentData.Shutdown)
	end
	if ChatTS and ChatTS.Shutdown then
		pcall(ChatTS.Shutdown)
	end
	if Artemis.DataStore and Artemis.DataStore.Shutdown then
		pcall(Artemis.DataStore.Shutdown)
	end
end
