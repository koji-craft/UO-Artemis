----------------------------------------------------------------
-- Artemis Next-Gen Hotbar, Spell Palette & Action/Macro Manager
-- File: Modules/HotbarManager.lua
--
-- Features:
-- 1. Full C++ Hotbar (Hotbar1..N), Spellbook, Skills, Actions & Macro compatibility
--    (100% shared profile data with Cepa / Onion / default_fixed).
-- 2. Individual Hotbar Scale (50% ~ 150% via Ctrl+Wheel or Right-Click Menu)
--    & 1-click All-Hotbars Uniform Scale.
-- 3. 1-click Hotbar Layout Presets (Horizontal/Vertical 1..12 slots, 2x6 / 3x4 blocks).
-- 4. [Bar/呪文] Quick-Palette Panel: Drag any spell (Magery, Necro, Chivalry,
--    Bushido, Ninjitsu, Spellweaving, Mysticism) directly onto any Hotbar
--    even without opening a physical spellbook, or open Skills/Actions/Macros!
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.HotbarManager = Artemis.HotbarManager or {}

local HM = Artemis.HotbarManager
HM.PanelName = "ArtemisHotbarPanel"
HM.ActiveSchool = 1

HM.SCHOOLS = {
	{ id = 1, label = "魔法 1-4", title = "魔法 第1〜第4サークル (Magery Circles 1-4)", startId = 1,   endId = 32  },
	{ id = 2, label = "魔法 5-8", title = "魔法 第5〜第8サークル (Magery Circles 5-8)", startId = 33,  endId = 64  },
	{ id = 3, label = "ネクロ",   title = "ネクロマンシー (Necromancy 101-117)",        startId = 101, endId = 117 },
	{ id = 4, label = "騎士道",   title = "騎士道 (Chivalry 201-210)",                  startId = 201, endId = 210 },
	{ id = 5, label = "武士道",   title = "武士道 (Bushido 401-406)",                   startId = 401, endId = 406 },
	{ id = 6, label = "忍術",     title = "忍術 (Ninjitsu 501-508)",                    startId = 501, endId = 508 },
	{ id = 7, label = "織成呪文", title = "織成呪文 (Spellweaving 601-616)",            startId = 601, endId = 616 },
	{ id = 8, label = "神秘呪文", title = "神秘呪文 (Mysticism 678-693)",               startId = 678, endId = 693 },
}

----------------------------------------------------------------
-- 1. Safe Fallbacks & Core Native Subsystem Initialization
----------------------------------------------------------------
function HM.EnsureGlobals()
	Interface = Interface or {}
	Interface.CurrentSpell = Interface.CurrentSpell or {
		IsSpell = false, ready = false, UnlaggedSpeed = 0,
		ActualSpeed = 0, casting = false, SpellId = 0, CheckFizzle = false
	}
	Interface.SpellRecovery = Interface.SpellRecovery or 0
	Interface.ArcaneFocusLevel = Interface.ArcaneFocusLevel or 0
	Interface.LastSpecialMove = Interface.LastSpecialMove or 0
	Interface.LastSpecialMoveTime = Interface.LastSpecialMoveTime or 0
	Interface.BackPackItems = Interface.BackPackItems or {}
	Interface.Clock = Interface.Clock or { DD = 1, MM = 1, YYYY = 2026, h = 0, m = 0, s = 0, Timestamp = 0 }
	Interface.ItemsCooldown = Interface.ItemsCooldown or {}
	Interface.SkillsCooldown = Interface.SkillsCooldown or {}
	Interface.SpellsCooldown = Interface.SpellsCooldown or {}
	Interface.SpecialsCooldown = Interface.SpecialsCooldown or {}
	Interface.VirtuesCooldown = Interface.VirtuesCooldown or {}
	Interface.DestroyWindowOnClose = Interface.DestroyWindowOnClose or {}
	Interface.OnCloseCallBack = Interface.OnCloseCallBack or {}
	if not Interface.SpecialMoveUseRequest then
		Interface.SpecialMoveUseRequest = function()
			if GameData and GameData.UseRequests and GameData.UseRequests.UseSpecialMove then
				Interface.LastSpecialMove = GameData.UseRequests.UseSpecialMove
			end
		end
	end
	if not Interface.OnSpecialMoveUsedSuccessfully then
		Interface.OnSpecialMoveUsedSuccessfully = function() end
	end
	if not Interface.ReloadSettings then
		Interface.ReloadSettings = function() end
	end

	BuffDebuff = BuffDebuff or {}
	BuffDebuff.BuffWindowId = BuffDebuff.BuffWindowId or {}
	BuffDebuff.Timers = BuffDebuff.Timers or {}

	MapWindow = MapWindow or { Big = false }
	Cooldown = Cooldown or { Frames = 12 }
	CharacterSheet = CharacterSheet or { Caps = {}, CapsBonus = {} }
	SettingsWindow = SettingsWindow or { Keybindings = {}, UpdateKeyBindings = function() end }
	MobilesOnScreen = MobilesOnScreen or { IsPet = function() return false end }
	TargetWindow = TargetWindow or { Buttons = {}, KnownPlayers = {}, KnownTamable = {} }

	Organizer = Organizer or {}
	Organizer.Organizers = Organizer.Organizers or 1
	Organizer.Undresses = Organizer.Undresses or 1
	Organizer.Restocks = Organizer.Restocks or 1
	Organizer.Buys = Organizer.Buys or 1
	Organizer.Sells = Organizer.Sells or 1
	Organizer.Scavengers = Organizer.Scavengers or 1
	Organizer.ActiveOrganizer = Organizer.ActiveOrganizer or 1
	Organizer.ActiveUndress = Organizer.ActiveUndress or 1
	Organizer.Organizers_Desc = Organizer.Organizers_Desc or { [1] = L"" }
	Organizer.Undresses_Desc = Organizer.Undresses_Desc or { [1] = L"" }
	Organizer.Restocks_Desc = Organizer.Restocks_Desc or { [1] = L"" }
	Organizer.Buys_Desc = Organizer.Buys_Desc or { [1] = L"" }
	Organizer.Sells_Desc = Organizer.Sells_Desc or { [1] = L"" }
	Organizer.Scavengers_Desc = Organizer.Scavengers_Desc or { [1] = L"" }
end

function HM.Initialize()
	HM.EnsureGlobals()

	-- Build required CSV tables for PlayerStats, Skills, and Abilities
	pcall(UOBuildTableFromCSV, "Data/GameData/itemprop.csv", "PlayerItemPropCSV")
	pcall(UOBuildTableFromCSV, "Data/GameData/playerstats.csv", "PlayerStatsDataCSV")
	pcall(UOBuildTableFromCSV, "data/gamedata/skilldata.csv", "SkillsCSV")
	if WindowData and WindowData.PlayerStatsDataCSV and Spellbook and Spellbook.tithId and WindowData.PlayerStatsDataCSV[Spellbook.tithId] then
		WindowData.PlayerStatsDataCSV[Spellbook.tithId].iconId = 85800
	end

	-- Initialize WindowUtils, MiniTexturePack & EquipmentData
	if WindowUtils and WindowUtils.Initialize then
		pcall(WindowUtils.Initialize)
	end
	if MiniTexturePack and MiniTexturePack.Initialize then
		pcall(MiniTexturePack.Initialize)
	end
	if EquipmentData and EquipmentData.Initialize then
		pcall(EquipmentData.Initialize)
	end

	-- Create minimal hidden support windows required by Hotbar / Actions / Abilities
	-- (SkillsWindow, SkillsInfo, MacroWindow & 8 ActionEdit* windows are no longer pre-spawned at login)
	local supportWindows = {
		"ResizeWindow",
		"RenameWindow",
		"CharacterAbilities",
		"ActionsWindow",
	}
	for _, wName in ipairs(supportWindows) do
		if not DoesWindowNameExist(wName) then
			pcall(CreateWindow, wName, false)
		end
	end
	-- BUG-394: Unify ResizeWindow border visibility with ControlBar viewport preset & ShowViewportBorder setting
	-- (re-applying ControlBar preset also prevents ResizeWindow.Initialize from overwriting saved viewport with stale bounds)
	if Artemis and Artemis.ControlBar then
		if Artemis.ControlBar.InstallResizeWindowHook then
			pcall(Artemis.ControlBar.InstallResizeWindowHook)
		end
		if Artemis.ControlBar.ApplyViewportPreset then
			pcall(Artemis.ControlBar.ApplyViewportPreset, Artemis.ControlBar.CurrentPresetId, Artemis.ControlBar.CurrentAnchorId, false)
		elseif Artemis.ControlBar.SyncResizeWindowVisibility then
			pcall(Artemis.ControlBar.SyncResizeWindowVisibility)
		end
	elseif DoesWindowNameExist("ResizeWindow") then
		WindowSetShowing("ResizeWindow", false)
	end

	-- Install Artemis Hotbar enhancements before spawning hotbars
	HM.InstallHotbarHooks()

	-- Initialize C++ HotbarSystem (spawns all saved Hotbar1..N with slots & bindings!)
	if HotbarSystem and HotbarSystem.Initialize then
		pcall(HotbarSystem.Initialize)
	end
	if HotbarSystem and HotbarSystem.EnsureDefaultHotbar then
		pcall(HotbarSystem.EnsureDefaultHotbar)
	end

	-- Apply saved per-hotbar scales and spotlight backgrounds
	HM.StyleAllOpenHotbars()
	if not Artemis.DataStore.LoadBoolean("Artemis_AllHotbarsResetScale10", false) then
		Artemis.DataStore.SaveBoolean("Artemis_AllHotbarsResetScale10", true)
		HM.SetAllHotbarsScale(1.0)
	end
	HM._VerifiedDefaultHotbarOnTick = false

	-- Register keyboard toggle events
	if SystemData and SystemData.Events then
		if SystemData.Events.TOGGLE_BACKPACK_WINDOW then
			WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_BACKPACK_WINDOW, "Actions.ToggleInventoryWindow")
		end
		if SystemData.Events.TOGGLE_PAPERDOLL_CHARACTER_WINDOW then
			WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_PAPERDOLL_CHARACTER_WINDOW, "Actions.TogglePaperdollWindow")
		end
		if SystemData.Events.TOGGLE_SKILLS_WINDOW then
			WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_SKILLS_WINDOW, "PaperdollWindow.ToggleSkillsWindow")
		end
	end

	-- Register fast update tick for HotbarSystem & Cooldowns
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("ArtemisHotbarTick", "fast", HM.OnFastTick)
	end
end

function HM.OnFastTick(elapsed)
	if not HM._VerifiedDefaultHotbarOnTick then
		HM._VerifiedDefaultHotbarOnTick = true
		if HotbarSystem and HotbarSystem.EnsureDefaultHotbar then
			pcall(HotbarSystem.EnsureDefaultHotbar)
		end
	end
	-- BUG-014: Use Scheduler's accumulated elapsed time instead of single-frame Interface.DeltaTime (fixes 3x-6x slowdown)
	local dt = tonumber(elapsed)
	if not dt or dt <= 0 then
		dt = (Interface and Interface.DeltaTime and Interface.DeltaTime > 0) and Interface.DeltaTime or 0.05
	end
	if dt < 0.001 then dt = 0.001 elseif dt > 0.25 then dt = 0.25 end
	if HotbarSystem and HotbarSystem.Update then
		pcall(HotbarSystem.Update, dt)
	end
	if HotbarSystem then
		if (HotbarSystem.GrapeDelayTime or 0) > 0 then HotbarSystem.GrapeDelayTime = math.max(0, HotbarSystem.GrapeDelayTime - dt) end
		if (HotbarSystem.AppleDelayTime or 0) > 0 then HotbarSystem.AppleDelayTime = math.max(0, HotbarSystem.AppleDelayTime - dt) end
		if (HotbarSystem.HealPotDelayTime or 0) > 0 then HotbarSystem.HealPotDelayTime = math.max(0, HotbarSystem.HealPotDelayTime - dt) end
		if (HotbarSystem.BandageDelayTime or 0) > 0 then HotbarSystem.BandageDelayTime = math.max(0, HotbarSystem.BandageDelayTime - dt) end
		if (HotbarSystem.StunTime or 0) > 0 then HotbarSystem.StunTime = math.max(0, HotbarSystem.StunTime - dt) end
		if (HotbarSystem.EvasionCooldown or 0) > 0 then HotbarSystem.EvasionCooldown = math.max(0, HotbarSystem.EvasionCooldown - dt) end
		if (HotbarSystem.AttunementCooldown or 0) > 0 then HotbarSystem.AttunementCooldown = math.max(0, HotbarSystem.AttunementCooldown - dt) end
		if (HotbarSystem.EtherealVoyageCooldown or 0) > 0 then HotbarSystem.EtherealVoyageCooldown = math.max(0, HotbarSystem.EtherealVoyageCooldown - dt) end
		if (HotbarSystem.ReflectionCooldown or 0) > 0 then HotbarSystem.ReflectionCooldown = math.max(0, HotbarSystem.ReflectionCooldown - dt) end
		if (not HotbarSystem.SkillDelayExpireAt or HotbarSystem.SkillDelayExpireAt <= 0) and (HotbarSystem.SkillDelayTime or 0) > 0 then
			HotbarSystem.SkillDelayTime = math.max(0, HotbarSystem.SkillDelayTime - dt)
		end
	end
end

----------------------------------------------------------------
-- 2. Per-Hotbar & All-Hotbar Scale, Layout Presets & Spotlight
----------------------------------------------------------------
function HM.GetHotbarIds()
	local ids = {}
	if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
		for _, id in pairs(SystemData.Hotbar.HotbarIds) do
			local hid = tonumber(id)
			if hid and not (HotbarSystem and HotbarSystem.IsInternalTempHotbar and HotbarSystem.IsInternalTempHotbar(hid)) then
				table.insert(ids, hid)
			end
		end
	else
		for i = 1, 20 do
			if DoesWindowNameExist("Hotbar" .. i) then
				table.insert(ids, i)
			end
		end
	end
	table.sort(ids)
	return ids
end

function HM.StyleHotbarWindow(hotbarId)
	local barName = "Hotbar" .. tostring(hotbarId)
	if not DoesWindowNameExist(barName) then return end

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[barName] = true
	end

	for slot = 1, 12 do
		local btn = barName .. "Button" .. slot
		local glowName = btn .. "ArtemisGlow"
		if DoesWindowNameExist(glowName) then
			pcall(DestroyWindow, glowName)
		end
	end
end

function HM.StyleAllOpenHotbars()
	for _, id in ipairs(HM.GetHotbarIds()) do
		HM.StyleHotbarWindow(id)
	end
end

function HM.SetHotbarScale(hotbarId, newScale)
	local barName = "Hotbar" .. tostring(hotbarId)
	if not DoesWindowNameExist(barName) then return end
	newScale = math.max(0.50, math.min(1.50, tonumber(newScale) or 1.0))
	WindowSetScale(barName, newScale)
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(barName .. "SC", newScale)
	end
	if WindowUtils and WindowUtils.SaveScale then
		pcall(WindowUtils.SaveScale, barName)
	end
	if Artemis and Artemis.ClampToScreen and Artemis.ControlBar and Artemis.ControlBar.ClampWindowToScreen then
		pcall(Artemis.ControlBar.ClampWindowToScreen, barName)
	end
end

function HM.SetAllHotbarsScale(newScale)
	newScale = math.max(0.50, math.min(1.50, tonumber(newScale) or 1.0))
	for _, id in ipairs(HM.GetHotbarIds()) do
		HM.SetHotbarScale(id, newScale)
	end
	HM.RefreshPanelUI()
end

function HM.AdjustAllHotbarsScale(delta)
	local ids = HM.GetHotbarIds()
	local baseScale = 1.0
	if #ids > 0 and DoesWindowNameExist("Hotbar" .. ids[1]) then
		baseScale = WindowGetScale("Hotbar" .. ids[1]) or 1.0
	end
	local nextScale = math.floor(((baseScale + delta) * 100) + 0.5) / 100
	HM.SetAllHotbarsScale(nextScale)
end

function HM.ApplyHotbarLayout(hotbarId, numSlots, isVertical)
	local barName = "Hotbar" .. tostring(hotbarId)
	if not DoesWindowNameExist(barName) or not Hotbar then return end
	numSlots = math.max(1, math.min(12, tonumber(numSlots) or 12))

	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(barName .. "Closed", false)
	end
	local locked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Locked) == true
	local handleOffset = locked and 0 or (Hotbar.HANDLE_OFFSET or 20)
	local btnSize = Hotbar.BUTTON_SIZE or 44

	local w, h
	if isVertical then
		w = btnSize
		h = (numSlots * btnSize) + handleOffset
	else
		w = (numSlots * btnSize) + handleOffset
		h = btnSize
	end

	WindowSetDimensions(barName, w, h)
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(barName .. "SizeW", w)
		Interface.SaveNumber(barName .. "SizeH", h)
	end
	if Hotbar.OnResizeEnd then
		Hotbar.OnResizeEnd(barName)
	end
	if Hotbar and Hotbar.SaveHotbarPosition then
		Hotbar.SaveHotbarPosition(barName, false)
	elseif WindowUtils and WindowUtils.SaveWindowPosition then
		WindowUtils.openWindows[barName] = true
		pcall(WindowUtils.SaveWindowPosition, barName, false)
	end
	if Artemis and Artemis.ClampToScreen and Artemis.ControlBar and Artemis.ControlBar.ClampWindowToScreen then
		pcall(Artemis.ControlBar.ClampWindowToScreen, barName)
	end
end

function HM.SpawnQuickHotbar(numSlots, isVertical)
	if not HotbarSystem or not HotbarSystem.SpawnNewHotbar then return end
	if HotbarSystem.AreHotbarsHidden and HotbarSystem.AreHotbarsHidden() then
		HotbarSystem.SetAllHotbarsHidden(false)
	end
	local newId = HotbarSystem.SpawnNewHotbar(nil, numSlots or 12)
	if newId then
		HM.StyleHotbarWindow(newId)
		HM.ApplyHotbarLayout(newId, numSlots or 12, isVertical == true)
	end
	HM.RefreshPanelUI()
	return newId
end

function HM.SpawnBlockHotbars(rows, cols)
	if not Hotbar or not Hotbar.CreateNew then return end
	if HotbarSystem and HotbarSystem.AreHotbarsHidden and HotbarSystem.AreHotbarsHidden() then
		HotbarSystem.SetAllHotbarsHidden(false)
	end
	local spec = towstring(tostring(cols) .. "x" .. tostring(rows))
	pcall(Hotbar.CreateNew, nil, spec)
	HM.StyleAllOpenHotbars()
	HM.RefreshPanelUI()
end

function HM.ToggleAllHotbarsLock()
	local ids = HM.GetHotbarIds()
	if #ids == 0 or not Hotbar or not Hotbar.SetLocked then return end
	local firstId = ids[1]
	local curLocked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[firstId] and SystemData.Hotbar[firstId].Locked) == true
	local nextLocked = not curLocked
	for _, id in ipairs(ids) do
		if SystemData and SystemData.Hotbar and SystemData.Hotbar[id] then
			if Interface and Interface.SaveBoolean then
				Interface.SaveBoolean("Hotbar" .. tostring(id) .. "LockWithHandle", false)
			end
			pcall(Hotbar.SetLocked, id, nextLocked)
			if Hotbar.ReloadHotbar then
				pcall(Hotbar.ReloadHotbar, id)
			end
		end
	end
	HM.RefreshPanelUI()
end

function HM.DeleteLastHotbar()
	local ids = HM.GetHotbarIds()
	if #ids > 1 then
		local lastId = ids[#ids]
		if HotbarSystem and HotbarSystem.DestroyHotbar then
			pcall(HotbarSystem.DestroyHotbar, lastId)
		end
	elseif #ids == 1 then
		-- Only 1 bar remains: clear its slots
		local onlyId = ids[1]
		for slot = 1, 12 do
			if Hotbar and Hotbar.ClearHotbarItem then
				pcall(Hotbar.ClearHotbarItem, onlyId, slot, true)
			end
			if HotbarClearItem then
				pcall(HotbarClearItem, onlyId, slot)
			end
		end
	end
	HM.RefreshPanelUI()
end

function HM.ClearAllHotbarSlots()
	local ids = HM.GetHotbarIds()
	for _, id in ipairs(ids) do
		for slot = 1, 12 do
			if Hotbar and Hotbar.ClearHotbarItem then
				pcall(Hotbar.ClearHotbarItem, id, slot, true)
			end
			if HotbarClearItem then
				pcall(HotbarClearItem, id, slot)
			end
		end
	end
	HM.RefreshPanelUI()
end

function HM.ResetAllHotbarsToClean()
	if HotbarSystem and HotbarSystem.ResetAllHotbarsToClean then
		pcall(HotbarSystem.ResetAllHotbarsToClean)
	end
	HM.RefreshPanelUI()
end

----------------------------------------------------------------
-- 3. Hooks into Hotbar.lua (Ctrl+Wheel Scale & Right-Click Menu)
----------------------------------------------------------------
function HM.InstallHotbarHooks()
	-- Cleanly integrated directly into Artemis's native Modules/Hotbar.lua & Modules/HotbarSystem.lua
	HM._HooksInstalled = true
end

----------------------------------------------------------------
-- 4. [Bar/呪文] Quick-Palette & Hotbar Manager Panel
----------------------------------------------------------------
function HM.TogglePanel()
	local win = HM.PanelName
	if not DoesWindowNameExist(win) then
		HM.CreatePanel()
	else
		local nextShow = not WindowGetShowing(win)
		WindowSetShowing(win, nextShow)
		if nextShow then
			HM.RefreshPanelUI()
		end
	end
end

function HM.CreatePanel()
	local UI = Artemis.UI
	local theme = Artemis.Config.Theme
	local win = HM.PanelName
	if DoesWindowNameExist(win) then return end

	UI.CreateWindow({
		name    = win,
		width   = 980,
		height  = 604,
		point   = "center",
		x       = 0,
		y       = 0,
		visible = true,
		movable = true,
		savePos = true,
	})

	-- Title & Close
	UI.CreateLabel(win, win .. "Title", {
		text     = "クイックパレット",
		x        = 14,
		y        = 8,
		width    = 910,
		wordWrap = false,
		color    = theme.TextAccent,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = 940,
		y       = 6,
		width   = 28,
		height  = 22,
		style   = "danger",
		onClick = function()
			WindowSetShowing(win, false)
		end,
	})

	-- Row 1: Window Openers (Skills / Actions / Macros)
	UI.CreateLabel(win, win .. "Sec1Lbl", {
		text     = "■ 各種アクション・スキル・マクロ画面を開く (アイコンをホットバーへドラッグ登録可能)",
		x        = 14,
		y        = 34,
		width    = 950,
		wordWrap = false,
		color    = theme.TextPrimary,
	})

	local row1Btns = {
		{ id = "BtnArtSkills", text = "スキル管理 (Skills)",   w = 160, fn = function() if PaperdollWindow and PaperdollWindow.ToggleSkillsWindow then PaperdollWindow.ToggleSkillsWindow() end end },
		{ id = "BtnStdSkills", text = "★スキルトラッカー表示", w = 166, fn = function() if SkillsWindow and SkillsWindow.SkillsTrackerToggleLButtonUp then SkillsWindow.SkillsTrackerToggleLButtonUp() end end },
		{ id = "BtnActions",   text = "アクション一覧",        w = 136, fn = function() if Actions and Actions.ToggleActionsWindow then Actions.ToggleActionsWindow() end end },
		{ id = "BtnMacros",    text = "マクロ作成・一覧",      w = 140, fn = function() if Actions and Actions.ToggleMacrosWindow then Actions.ToggleMacrosWindow() end end },
		{
			id       = "BtnAgentHub",
			text     = "★ エージェント管理",
			w        = 166,
			style    = "success",
			tooltip  = "エージェント統合管理（整理・補充・自動売買・装備セット・地面回収）\n・左クリック: エージェント管理画面を開閉\n・右クリック: ホットバー登録アイコン選択メニュー",
			fn       = function() if Artemis.Agents and Artemis.Agents.ToggleWindow then Artemis.Agents.ToggleWindow() end end,
			onRClick = function() if Artemis.Agents and Artemis.Agents.OpenHotbarDragMenu then Artemis.Agents.OpenHotbarDragMenu() end end,
		},
		{
			id      = "BtnToggleShowAll",
			text    = "全バー: 表示中",
			w       = 144,
			style   = "default",
			tooltip = "ホットバーの画面表示／非表示を一括切り替えします（非表示にしてもログイン後・/reloadui後も非表示を維持し、キーバインドとRG動作はそのまま機能します）。",
			fn      = function()
				if HotbarSystem and HotbarSystem.SetAllHotbarsHidden then
					HotbarSystem.SetAllHotbarsHidden(not HotbarSystem.AreHotbarsHidden())
				end
			end,
		},
	}
	local rx = 14
	for _, b in ipairs(row1Btns) do
		UI.CreateButton(win, win .. b.id, {
			text        = b.text,
			x           = rx,
			y           = 56,
			width       = b.w,
			height      = 26,
			style       = b.style or "primary",
			tooltip     = b.tooltip,
			onMouseDown = b.onMouseDown,
			onClick     = b.fn,
			onRClick    = b.onRClick,
		})
		rx = rx + b.w + 8
	end

	-- Row 2: Hotbar Spawner, Scale, Lock, Delete & Reset Controls
	UI.CreateLabel(win, win .. "Sec2Lbl", {
		text     = "■ ホットバー作成・削除・ロック・一括サイズ制御 (各バー右クリックでも枠数変更・個別削除可能)",
		x        = 14,
		y        = 92,
		width    = 950,
		wordWrap = false,
		color    = theme.TextPrimary,
	})

	local row2Btns = {
		{ id = "BtnAddH12",  text = "+ 横12枠",   w = 114, style = "success", fn = function() HM.SpawnQuickHotbar(12, false) end },
		{ id = "BtnAddV12",  text = "+ 縦12枠",   w = 114, style = "success", fn = function() HM.SpawnQuickHotbar(12, true)  end },
		{ id = "BtnAddH6",   text = "+ 横6枠",    w = 108, style = "success", fn = function() HM.SpawnQuickHotbar(6,  false) end },
		{ id = "BtnAdd2x6",  text = "+ 2x6塊",    w = 108, style = "success", fn = function() HM.SpawnBlockHotbars(2, 6)     end },
		{ id = "BtnAdd3x4",  text = "+ 3x4塊",    w = 108, style = "success", fn = function() HM.SpawnBlockHotbars(3, 4)     end },
		{ id = "BtnScMinus", text = "全バー -5%", w = 132, style = "default", fn = function() HM.AdjustAllHotbarsScale(-0.05) end },
		{ id = "BtnSc100",   text = "100%",       w = 94,  style = "default", fn = function() HM.SetAllHotbarsScale(1.00)    end },
		{ id = "BtnScPlus",  text = "全バー +5%", w = 132, style = "default", fn = function() HM.AdjustAllHotbarsScale(0.05)  end },
	}
	rx = 14
	for _, b in ipairs(row2Btns) do
		UI.CreateButton(win, win .. b.id, {
			text    = b.text,
			x       = rx,
			y       = 114,
			width   = b.w,
			height  = 26,
			style   = b.style,
			onClick = b.fn,
		})
		rx = rx + b.w + 6
	end

	-- Row 2B: Lock / Delete / Clear / Reset Controls
	local row2bBtns = {
		{ id = "BtnLockAll",  text = "全バー ロック切替",       w = 180, style = "primary", fn = function() HM.ToggleAllHotbarsLock()     end },
		{ id = "BtnDelLast",  text = "- 末尾バー削除 (1本消す)", w = 210, style = "danger",  fn = function() HM.DeleteLastHotbar()         end },
		{ id = "BtnClearAll", text = "全枠アイコン消去",         w = 176, style = "default", fn = function() HM.ClearAllHotbarSlots()      end },
		{ id = "BtnResetAll", text = "全バー初期化 (1本に戻す)", w = 214, style = "danger",  fn = function() HM.ResetAllHotbarsToClean()   end },
	}
	rx = 14
	for _, b in ipairs(row2bBtns) do
		UI.CreateButton(win, win .. b.id, {
			text    = b.text,
			x       = rx,
			y       = 144,
			width   = b.w,
			height  = 26,
			style   = b.style,
			onClick = b.fn,
		})
		rx = rx + b.w + 8
	end

	UI.CreateLabel(win, win .. "BarCountLbl", {
		text     = "現在: 1本",
		x        = rx + 4,
		y        = 148,
		width    = 140,
		wordWrap = false,
		color    = theme.TextAccent,
	})

	-- Row 3: Spell Quick-Palette School Tabs
	UI.CreateLabel(win, win .. "Sec3Lbl", {
		text     = "■ 呪文クイックパレット (スペルブックを開かずにホットバーへドラッグ登録 / クリックで即詠唱)",
		x        = 14,
		y        = 182,
		width    = 950,
		wordWrap = false,
		color    = theme.TextAccent,
	})

	for idx, sch in ipairs(HM.SCHOOLS) do
		local tabX = 14 + (idx - 1) * 119
		local schoolIdx = idx
		UI.CreateButton(win, win .. "SchoolTab" .. idx, {
			text    = sch.label,
			x       = tabX,
			y       = 204,
			width   = 114,
			height  = 26,
			style   = (idx == HM.ActiveSchool) and "primary" or "default",
			onClick = function()
				HM.ActiveSchool = schoolIdx
				HM.RefreshPanelUI()
			end,
		})
	end

	-- 32 Spell Slots (4 columns x 8 rows)
	for i = 1, 32 do
		local col = math.floor((i - 1) / 8)
		local row = (i - 1) % 8
		local sx = 14 + col * 240
		local sy = 240 + row * 40
		local slotIdx = i

		local iconBtn = win .. "SpellIcon" .. i
		CreateWindowFromTemplate(iconBtn, "ArtemisAbilitySlotTemplate", win)
		WindowSetDimensions(iconBtn, 38, 38)
		if DoesWindowNameExist(iconBtn .. "SquareIcon") then
			WindowSetDimensions(iconBtn .. "SquareIcon", 36, 36)
		end
		WindowClearAnchors(iconBtn)
		WindowAddAnchor(iconBtn, "topleft", win, "topleft", sx, sy)

		UI.CreateButton(win, win .. "SpellBtn" .. i, {
			text        = "",
			align       = "leftcenter",
			x           = sx + 40,
			y           = sy + 4,
			width       = 194,
			height      = 30,
			style       = "default",
			tooltip     = "ドラッグでホットバーへ登録 / クリックで詠唱",
			onMouseDown = function()
				HM.OnSpellSlotDrag(slotIdx)
			end,
			onClick     = function()
				HM.OnSpellSlotClick(slotIdx)
			end,
		})
	end

	UI.CreateLabel(win, win .. "FooterHint", {
		text     = "※呪文名ボタンまたは左アイコンをそのままホットバーの空き枠へドラッグ＆ドロップすると登録できます",
		x        = 14,
		y        = 568,
		width    = 950,
		wordWrap = false,
		color    = theme.TextSecondary,
	})

	-- Hook ArtemisAbilitySlotTemplate handlers so dragging the icon itself also drags the spell!
	HM.InstallSpellSlotIconHook()
	HM.RefreshPanelUI()
end

function HM.InstallSpellSlotIconHook()
	if not PaperdollWindow or HM._SpellIconHooked then return end
	HM._SpellIconHooked = true

	local origDown = PaperdollWindow.OnAbilitySlotLButtonDown
	local origUp   = PaperdollWindow.OnAbilitySlotLButtonUp
	local origOver = PaperdollWindow.OnAbilitySlotMouseOver

	PaperdollWindow.OnAbilitySlotLButtonDown = function(...)
		local wnd = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
		if wnd and string.find(wnd, "^" .. HM.PanelName .. "SpellIcon") then
			local spellId = WindowGetId(wnd)
			if spellId and spellId > 0 and GetAbilityData and DragSlotSetActionMouseClickData then
				local icon, serverId = GetAbilityData(spellId)
				if serverId and serverId > 0 then
					DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_SPELL, serverId, icon)
				end
			end
			return
		end
		if origDown then return origDown(...) end
	end

	PaperdollWindow.OnAbilitySlotLButtonUp = function(...)
		local wnd = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
		if wnd and string.find(wnd, "^" .. HM.PanelName .. "SpellIcon") then
			local spellId = WindowGetId(wnd)
			if spellId and spellId > 0 and UserActionCastSpell then
				UserActionCastSpell(spellId)
			end
			return
		end
		if origUp then return origUp(...) end
	end

	PaperdollWindow.OnAbilitySlotMouseOver = function(...)
		local wnd = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
		if wnd and string.find(wnd, "^" .. HM.PanelName .. "SpellIcon") then
			local spellId = WindowGetId(wnd)
			if spellId and spellId > 0 then
				ItemProperties.SetActiveItem({
					windowName = wnd,
					itemId     = spellId,
					itemType   = WindowData.ItemProperties.TYPE_ACTION,
					actionType = SystemData.UserAction.TYPE_SPELL,
					detail     = ItemProperties.DETAIL_LONG,
				})
			end
			return
		end
		if origOver then return origOver(...) end
	end
end

function HM.GetSpellIdForSlot(slotIdx)
	local sch = HM.SCHOOLS[HM.ActiveSchool] or HM.SCHOOLS[1]
	local spellId = sch.startId + (slotIdx - 1)
	if spellId > sch.endId then
		return nil
	end
	return spellId
end

function HM.OnSpellSlotDrag(slotIdx)
	local spellId = HM.GetSpellIdForSlot(slotIdx)
	if not spellId or not GetAbilityData or not DragSlotSetActionMouseClickData then return end
	local icon, serverId = GetAbilityData(spellId)
	if serverId and serverId > 0 and icon and icon > 0 then
		DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_SPELL, serverId, icon)
	end
end

function HM.OnSpellSlotClick(slotIdx)
	local spellId = HM.GetSpellIdForSlot(slotIdx)
	if not spellId or not UserActionCastSpell then return end
	UserActionCastSpell(spellId)
end

-- BUG-284: Cached English spell names from SpellsInfo.SpellsData (all 8 tabs / 137 spells, O(1) lookup)
HM._EnglishSpellNameById = nil

function HM.EnsureEnglishSpellNames()
	if HM._EnglishSpellNameById then
		return HM._EnglishSpellNameById
	end
	if SpellsInfo and not SpellsInfo.SpellsData and type(SpellsInfo.Initialize) == "function" then
		TextParsing = TextParsing or {}
		TextParsing.Heal     = TextParsing.Heal     or { r = 63,  g = 199, b = 73  }
		TextParsing.Curse    = TextParsing.Curse    or { r = 192, g = 69,  b = 192 }
		TextParsing.Paralyze = TextParsing.Paralyze or { r = 245, g = 155, b = 33  }
		TextParsing.Neutral  = TextParsing.Neutral  or { r = 200, g = 200, b = 200 }
		pcall(SpellsInfo.Initialize)
	end
	local map = {}
	local hasExplicitName = {}
	if SpellsInfo and type(SpellsInfo.SpellsData) == "table" then
		for key, entry in pairs(SpellsInfo.SpellsData) do
			if type(entry) == "table" and type(entry.id) == "number" and entry.id > 0 then
				local id = entry.id
				local explicit = (type(entry.name) == "string" and entry.name ~= "")
				local nm = explicit and entry.name or (type(key) == "string" and key or nil)
				if nm and (not map[id] or (explicit and not hasExplicitName[id])) then
					map[id] = nm
					if explicit then
						hasExplicitName[id] = true
					end
				end
			end
		end
	end
	HM._EnglishSpellNameById = map
	return map
end

function HM.GetEnglishSpellName(spellId)
	if not spellId then return nil end
	local map = HM.EnsureEnglishSpellNames()
	return map and map[spellId] or nil
end

function HM.RefreshPanelUI()
	local win = HM.PanelName
	if not DoesWindowNameExist(win) or not WindowGetShowing(win) then return end

	for idx, sch in ipairs(HM.SCHOOLS) do
		Artemis.UI.SetButtonStyle(win .. "SchoolTab" .. idx, (idx == HM.ActiveSchool) and "primary" or "default", sch.label)
	end

	local ids = HM.GetHotbarIds()
	if #ids > 0 and DoesWindowNameExist("Hotbar" .. ids[1]) then
		local sc = WindowGetScale("Hotbar" .. ids[1]) or 1.0
		Artemis.UI.SetButtonStyle(win .. "BtnSc100", (math.abs(sc - 1.0) < 0.02) and "primary" or "default", string.format("%d%%", math.floor(sc * 100 + 0.5)))

		local isLocked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[ids[1]] and SystemData.Hotbar[ids[1]].Locked) == true
		if DoesWindowNameExist(win .. "BtnLockAll") then
			Artemis.UI.SetButtonStyle(win .. "BtnLockAll", isLocked and "success" or "primary", isLocked and "全バー ロック中 (解除)" or "全バー ロック切替")
		end
	end
	if DoesWindowNameExist(win .. "BarCountLbl") then
		LabelSetText(win .. "BarCountLbl", Artemis.W(string.format("現在: %d本", #ids)))
	end
	if DoesWindowNameExist(win .. "BtnToggleShowAll") and HotbarSystem and HotbarSystem.AreHotbarsHidden then
		local hidden = HotbarSystem.AreHotbarsHidden()
		Artemis.UI.SetButtonStyle(win .. "BtnToggleShowAll", hidden and "warning" or "primary", hidden and "全バー: 非表示中" or "全バー: 表示中")
	end

	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	for i = 1, 32 do
		local spellId = HM.GetSpellIdForSlot(i)
		local iconBtn = win .. "SpellIcon" .. i
		local textBtn = win .. "SpellBtn" .. i
		if spellId and GetAbilityData then
			local icon, serverId, tid = GetAbilityData(spellId)
			if icon and icon > 0 then
				WindowSetShowing(iconBtn, true)
				WindowSetShowing(textBtn, true)
				WindowSetId(iconBtn, spellId)
				WindowSetTintColor(iconBtn .. "Border", 64, 120, 195)
				WindowSetTintColor(iconBtn .. "Bg", 16, 22, 34)

				local tex, tx, ty = GetIconData(icon)
				if tex and tex ~= "" then
					local sq = iconBtn .. "SquareIcon"
					WindowSetDimensions(sq, 36, 36)
					DynamicImageSetTextureDimensions(sq, 36, 36)
					DynamicImageSetTexture(sq, tex, tx or 0, ty or 0)
					DynamicImageSetTextureScale(sq, 36.0 / 64.0)
				end
				local nameW = nil
				if isEn then
					local enName = HM.GetEnglishSpellName(spellId)
					if enName and enName ~= "" then
						nameW = Artemis.W(enName)
					end
				end
				if not nameW then
					nameW = (tid and GetStringFromTid and GetStringFromTid(tid)) or Artemis.W("Spell " .. tostring(spellId))
				end
				LabelSetText(textBtn .. "Label", L" " .. nameW)
			else
				WindowSetShowing(iconBtn, false)
				WindowSetShowing(textBtn, false)
			end
		else
			WindowSetShowing(iconBtn, false)
			WindowSetShowing(textBtn, false)
		end
	end
end
