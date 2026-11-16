----------------------------------------------------------------
-- Artemis Mobile Health Bar & HealthBarManager Module
-- File: Modules/MobileHealthBar.lua
--
-- Standalone module separated from CombatHUD:
-- 1. HealthBarManager (Root Drag & Party/Mobile HealthBar Coordinator)
-- 2. MobileHealthBar (Pulled & Docked Mobile HP Bars, 3 Quick-Cast Buttons,
--    Distance Updates, Context Menu, and Scale Management)
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.MobileHealthBar = Artemis.MobileHealthBar or {}
Artemis.CombatHUD = Artemis.CombatHUD or {}

local CombatHUD = Artemis.CombatHUD
CombatHUD.SCALE_PRESETS = { 70, 80, 90, 100, 115, 130, 145 }

local function GetHUDSetting(key, fallback)
	if CombatHUD and CombatHUD.GetSetting then
		local v = CombatHUD.GetSetting(key)
		if v ~= nil then return v end
	end
	return fallback
end

local function SetHUDSetting(key, val)
	if CombatHUD and CombatHUD.SetSetting then
		CombatHUD.SetSetting(key, val)
	end
end

local function IsOwnPetMobile(mobileId)
	if Artemis.TargetFilter and Artemis.TargetFilter.IsOwnPet then
		return Artemis.TargetFilter.IsOwnPet(mobileId)
	end
	if MobilesOnScreen and MobilesOnScreen.IsPet then
		return MobilesOnScreen.IsPet(mobileId)
	end
	return false
end

----------------------------------------------------------------
-- 1. HealthBarManager (Root Drag & Party Coordinator)
----------------------------------------------------------------
HealthBarManager = HealthBarManager or {}
HealthBarManager.partyMemberIndex = HealthBarManager.partyMemberIndex or {}
HealthBarManager.MAX_PARTY_MEMBERS = 10
HealthBarManager.SpellSchools = { MAGERY = 25, CHIVALRY = 51 }
HealthBarManager.UseSchool = HealthBarManager.SpellSchools.MAGERY
HealthBarManager.CappedNumServerHealthBars = 24
HealthBarManager.NumHealthBars = 0
HealthBarManager.LastHandledHealthBar = 0

function HealthBarManager.Initialize()
	if WindowData and WindowData.PartyMember and WindowData.PartyMember.Type then
		pcall(RegisterWindowData, WindowData.PartyMember.Type, 0)
	end
	WindowRegisterEventHandler("Root", SystemData.Events.BEGIN_DRAG_HEALTHBAR_WINDOW, "HealthBarManager.OnBeginDragHealthBar")
	WindowRegisterEventHandler("Root", SystemData.Events.END_DRAG_HEALTHBAR_WINDOW, "HealthBarManager.OnEndDragHealthBar")
	if WindowData and WindowData.PartyMember and WindowData.PartyMember.Event then
		WindowRegisterEventHandler("Root", WindowData.PartyMember.Event, "HealthBarManager.HandlePartyMemberUpdate")
	end
	if WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData.Event then
		WindowRegisterEventHandler("Root", WindowData.SkillDynamicData.Event, "HealthBarManager.SkillUpdate")
	end

	for i = 1, HealthBarManager.MAX_PARTY_MEMBERS do
		HealthBarManager.partyMemberIndex[i] = 0
		if WindowData and WindowData.PartyMember and WindowData.PartyMember.NUM_PARTY_MEMBERS and i <= WindowData.PartyMember.NUM_PARTY_MEMBERS then
			HealthBarManager.partyMemberIndex[i] = WindowData.PartyMember[i].memberId or 0
		end
	end

	HealthBarManager.HandlePartyMemberUpdate()
	HealthBarManager.SkillUpdate()
end

function HealthBarManager.OnBeginDragHealthBar(id)
	local mobileId = (SystemData and SystemData.ActiveMobile and SystemData.ActiveMobile.Id) or 0
	if id ~= nil and tonumber(id) and tonumber(id) > 0 then
		mobileId = tonumber(id)
	end
	if not mobileId or mobileId <= 0 then
		return
	end

	if HealthBarManager.IsPartyMember(mobileId) and PartyHealthBar and PartyHealthBar.CreateHealthBar then
		WindowUtils.BeginDrag(PartyHealthBar.CreateHealthBar, mobileId)
	else
		WindowUtils.BeginDrag(MobileHealthBar.CreateHealthBar, mobileId)
	end
end

function HealthBarManager.OnEndDragHealthBar()
	if WindowUtils and WindowUtils.EndDrag then
		WindowUtils.EndDrag()
	end
end

function HealthBarManager.IsPartyMember(mobileId)
	if not mobileId or mobileId <= 0 or not WindowData or not WindowData.PartyMember then
		return false
	end
	local count = tonumber(WindowData.PartyMember.NUM_PARTY_MEMBERS) or 0
	for i = 1, count do
		local entry = WindowData.PartyMember[i]
		if entry and entry.memberId == mobileId then
			return true
		end
	end
	return false
end

function HealthBarManager.GetMemberIndex(mobileId)
	for i = 1, HealthBarManager.MAX_PARTY_MEMBERS do
		if HealthBarManager.partyMemberIndex[i] == mobileId then
			return i
		end
	end
	return 0
end

function HealthBarManager.HandlePartyMemberUpdate()
	if not WindowData or not WindowData.PartyMember then
		return
	end
	local numMembers = tonumber(WindowData.PartyMember.NUM_PARTY_MEMBERS) or 0
	for i = HealthBarManager.MAX_PARTY_MEMBERS, 1, -1 do
		if i <= numMembers and WindowData.PartyMember[i] then
			local mobileId = tonumber(WindowData.PartyMember[i].memberId) or 0
			HealthBarManager.partyMemberIndex[i] = mobileId
			if mobileId > 0 then
				if PartyHealthBar and not PartyHealthBar.HasWindowByIndex(i) then
					PartyHealthBar.CreateHealthBar(mobileId, true)
				end
				if MobileHealthBar and MobileHealthBar.HasWindow(mobileId) then
					MobileHealthBar.CloseWindowByMobileId(mobileId)
				end
			end
		else
			HealthBarManager.partyMemberIndex[i] = 0
		end
		if PartyHealthBar and PartyHealthBar.RefreshHealthBar then
			PartyHealthBar.RefreshHealthBar(i, HealthBarManager.partyMemberIndex[i])
		end
	end
end

function HealthBarManager.SkillUpdate()
	if not WindowData or not WindowData.SkillDynamicData then
		return
	end
	local mageryData = WindowData.SkillDynamicData[HealthBarManager.SpellSchools.MAGERY]
	local chivalryData = WindowData.SkillDynamicData[HealthBarManager.SpellSchools.CHIVALRY]
	if not mageryData or not chivalryData then
		return
	end
	if (tonumber(mageryData.TempSkillValue) or 0) >= (tonumber(chivalryData.TempSkillValue) or 0) then
		HealthBarManager.UseSchool = HealthBarManager.SpellSchools.MAGERY
	else
		HealthBarManager.UseSchool = HealthBarManager.SpellSchools.CHIVALRY
	end
end

function HealthBarManager.UpdateRemovedHealthBarCount(mobileId)
	if HealthBarManager.NumHealthBars > 0 then
		HealthBarManager.NumHealthBars = HealthBarManager.NumHealthBars - 1
	end
end

----------------------------------------------------------------
-- 2. MobileHealthBar (Default UI Dark Style + Artemis Interface)
----------------------------------------------------------------
MobileHealthBar = MobileHealthBar or {}
Artemis.MobileHealthBar = MobileHealthBar

MobileHealthBar.hasWindow = MobileHealthBar.hasWindow or {}
MobileHealthBar.windowDisabled = MobileHealthBar.windowDisabled or {}
MobileHealthBar.Handled = MobileHealthBar.Handled or {}
MobileHealthBar.CreateTime = MobileHealthBar.CreateTime or {}
MobileHealthBar.RegisterTime = MobileHealthBar.RegisterTime or {}
MobileHealthBar.CheckStatus = MobileHealthBar.CheckStatus or {}
MobileHealthBar.LastDist = MobileHealthBar.LastDist or {}
MobileHealthBar.LastNoto = MobileHealthBar.LastNoto or {}
MobileHealthBar.TrainExpanded = MobileHealthBar.TrainExpanded or {}
MobileHealthBar.TrainFlashing = MobileHealthBar.TrainFlashing or {}
MobileHealthBar.LastTrainSig = MobileHealthBar.LastTrainSig or {}
MobileHealthBar._lastTargetId = MobileHealthBar._lastTargetId or 0
MobileHealthBar.mouseOverId = 0
MobileHealthBar.BAR_WIDTH = 180
MobileHealthBar.BAR_HEIGHT = 40
MobileHealthBar.BAR_HEIGHT_TRAIN = 50

-- Vivid NameColor Outer Frame Palette (1..8 = C++ Notoriety + 1)
-- [2]=Blue (Innocent), [3]=Green (Friend/Guild/Ally), [4]/[5]=Grey (CanAttack/Criminal),
-- [6]=Orange (Enemy), [7]=Red (Murderer), [8]=Yellow (Invulnerable)
MobileHealthBar.NOTO_FRAME_COLORS = {
	[1] = { r = 136, g = 148, b = 166, a = 0.96 }, -- NONE
	[2] = { r = 42,  g = 168, b = 255, a = 1.00 }, -- INNOCENT (青)
	[3] = { r = 36,  g = 224, b = 68,  a = 1.00 }, -- FRIEND (緑)
	[4] = { r = 168, g = 180, b = 196, a = 0.98 }, -- CANATTACK (灰)
	[5] = { r = 168, g = 180, b = 196, a = 0.98 }, -- CRIMINAL (灰)
	[6] = { r = 255, g = 142, b = 24,  a = 1.00 }, -- ENEMY (オレンジ)
	[7] = { r = 246, g = 46,  b = 46,  a = 1.00 }, -- MURDERER (赤)
	[8] = { r = 250, g = 204, b = 21,  a = 1.00 }, -- INVULNERABLE (黄)
}
MobileHealthBar.HONOR_FRAME_COLOR = { r = 196, g = 88, b = 248, a = 1.00 } -- Honor (紫)
MobileHealthBar.FLAGGED_NAME_COLOR = { r = 255, g = 64, b = 224 } -- AttackAll Flagged Test Highlight (ネオンマゼンタ)

-- Default UI Dark Pitch-Black / Charcoal Palette (Excluded from Gump Color Presets)
MobileHealthBar.FIXED_STYLE = {
	WindowBG       = { r = 6,   g = 8,   b = 10,  a = 0.90 },
	WindowBorder   = { r = 100, g = 114, b = 132, a = 0.95 },
	WindowAccent   = { r = 148, g = 163, b = 184, a = 0.95 },
	TextPrimary    = { r = 244, g = 247, b = 250 },
	TextSecondary  = { r = 240, g = 244, b = 248 },
	ActionBtnBG    = { r = 28,  g = 34,  b = 42,  a = 0.92 },
	ActionBtnBdr   = { r = 148, g = 163, b = 184, a = 0.92 },
	ActionHoverBG  = { r = 64,  g = 82,  b = 108, a = 0.96 },
	ActionHoverBdr = { r = 226, g = 232, b = 240, a = 1.00 },
	CloseHoverBG   = { r = 136, g = 26,  b = 34,  a = 0.96 },
	CloseHoverBdr  = { r = 248, g = 113, b = 113, a = 1.00 },
	CloseText      = { r = 244, g = 247, b = 250 },
	GaugeBG        = { r = 18,  g = 12,  b = 12,  a = 0.96 },
	GaugeBorder    = { r = 52,  g = 42,  b = 42,  a = 0.92 },
	HPNormal       = { r = 188, g = 20,  b = 20,  a = 0.96 }, -- Default UI Crimson Red
	HPPoison       = { r = 28,  g = 178, b = 64,  a = 0.96 }, -- Default UI Poison Green
	HPCursed       = { r = 220, g = 168, b = 18,  a = 0.96 }, -- Default UI Amber Gold
	-- 3 Left Quick-Cast Buttons (Red / Green / Blue)
	QuickBtns = {
		[1] = {
			name   = "RedBtn",
			y      = 3,
			bg     = { r = 198, g = 24,  b = 24,  a = 0.95 },
			border = { r = 90,  g = 18,  b = 18,  a = 0.98 },
			hover  = { r = 245, g = 56,  b = 56,  a = 1.00 },
		},
		[2] = {
			name   = "GreenBtn",
			y      = 15,
			bg     = { r = 24,  g = 182, b = 46,  a = 0.95 },
			border = { r = 16,  g = 84,  b = 26,  a = 0.98 },
			hover  = { r = 52,  g = 228, b = 78,  a = 1.00 },
		},
		[3] = {
			name   = "BlueBtn",
			y      = 27,
			bg     = { r = 32,  g = 98,  b = 235, a = 0.95 },
			border = { r = 18,  g = 46,  b = 112, a = 0.98 },
			hover  = { r = 72,  g = 148, b = 255, a = 1.00 },
		},
	},
}

MobileHealthBar.QuickSpellChoices = {
	{ id = 0,   label = "自動 (魔法 / 騎士道 自動判定)" },
	-- Magery Healing / Support
	{ id = 4,   label = "[魔法] Heal (ヒール)" },
	{ id = 11,  label = "[魔法] Cure (キュア)" },
	{ id = 29,  label = "[魔法] Greater Heal (グレーターヒール)" },
	{ id = 17,  label = "[魔法] Bless (ブレス)" },
	{ id = 15,  label = "[魔法] Protection (プロテクション)" },
	{ id = 59,  label = "[魔法] Resurrection (リザレクション)" },
	-- Magery Attack / Debuff
	{ id = 5,   label = "[魔法] Magic Arrow (マジックアロー)" },
	{ id = 12,  label = "[魔法] Harm (ハーム)" },
	{ id = 18,  label = "[魔法] Fireball (ファイアボール)" },
	{ id = 30,  label = "[魔法] Lightning (ライトニング)" },
	{ id = 42,  label = "[魔法] Energy Bolt (エネルギーボルト)" },
	{ id = 51,  label = "[魔法] Flame Strike (フレイムストライク)" },
	{ id = 27,  label = "[魔法] Curse (カース)" },
	{ id = 38,  label = "[魔法] Paralyze (パラライズ)" },
	-- Chivalry
	{ id = 202, label = "[騎士] Close Wounds (クロースウーンズ)" },
	{ id = 201, label = "[騎士] Cleanse by Fire (クレンズバイファイア)" },
	{ id = 209, label = "[騎士] Remove Curse (リムーブカース)" },
	-- Necromancy
	{ id = 104, label = "[霊媒] Evil Omen (イビルオーメン)" },
	{ id = 105, label = "[霊媒] Pain Spike (ペインスパイク)" },
	{ id = 102, label = "[霊媒] Corpse Skin (コープススキン)" },
	-- Spellweaving / Mysticism
	{ id = 603, label = "[織成] Gift of Renewal (ギフトオブリニューアル)" },
	{ id = 614, label = "[織成] Word of Death (ワードオブデス)" },
	{ id = 683, label = "[神秘] Cleansing Winds (クレンジングウィンド)" },
	{ id = 684, label = "[神秘] Bombard (ボンバード)" },
}

function MobileHealthBar.ResolveQuickSpellId(btnIndex)
	local key = "MoSQuickSpell" .. tostring(btnIndex)
	local customId = tonumber(GetHUDSetting(key, 0)) or 0
	if customId > 0 then
		return customId
	end
	local useChiv = (HealthBarManager and HealthBarManager.UseSchool == HealthBarManager.SpellSchools.CHIVALRY)
	if btnIndex == 1 then
		return useChiv and 202 or 4   -- Close Wounds / Heal
	elseif btnIndex == 2 then
		return useChiv and 201 or 11  -- Cleanse by Fire / Cure
	else
		return useChiv and 209 or 29  -- Remove Curse / Greater Heal
	end
end

function MobileHealthBar.GetQuickSpellName(spellId)
	for i = 1, #MobileHealthBar.QuickSpellChoices do
		local c = MobileHealthBar.QuickSpellChoices[i]
		if c.id == spellId and spellId > 0 then
			return c.label
		end
	end
	return "Spell #" .. tostring(spellId)
end

function MobileHealthBar.OnQuickSpellCast(mobileId, btnIndex)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or MobileHealthBar.windowDisabled[mobileId] then
		return
	end
	local spellId = MobileHealthBar.ResolveQuickSpellId(btnIndex)
	if spellId and spellId > 0 and UserActionCastSpellOnId then
		UserActionCastSpellOnId(spellId, mobileId)
	end
end

function MobileHealthBar.OpenQuickSpellMenu(mobileId, btnIndex)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()
	local W = (Artemis and Artemis.W) or StringToWString
	local key = "MoSQuickSpell" .. tostring(btnIndex)
	local curSaved = tonumber(GetHUDSetting(key, 0)) or 0

	for i = 1, #MobileHealthBar.QuickSpellChoices do
		local item = MobileHealthBar.QuickSpellChoices[i]
		local prefix = (curSaved == item.id) and "★ " or "    "
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(prefix .. item.label),
			0,
			5000 + item.id,
			btnIndex,
			false
		)
	end

	ContextMenu.ActivateLuaContextMenu(function(returnCode, param)
		local code = tonumber(returnCode) or 0
		local bIdx = tonumber(param) or 1
		if code >= 5000 then
			local newSpellId = code - 5000
			SetHUDSetting("MoSQuickSpell" .. tostring(bIdx), newSpellId)
		end
	end)
end

function MobileHealthBar.OnQuickSpellMouseOver(wnd, btnIndex)
	local spellId = MobileHealthBar.ResolveQuickSpellId(btnIndex)
	local spellName = MobileHealthBar.GetQuickSpellName(spellId)
	local colorNames = { [1] = "クイック詠唱 [赤・上]", [2] = "クイック詠唱 [緑・中]", [3] = "クイック詠唱 [青・下]" }
	local W = (Artemis and Artemis.W) or StringToWString
	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = wnd,
			itemId     = 5100 + btnIndex,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			title      = W(colorNames[btnIndex] or "クイック詠唱"),
			body       = W("現在の割当: " .. spellName .. "\n\n[左クリック] この対象に即時詠唱\n[右クリック] 割り当てる呪文を変更"),
		})
	end
end

function MobileHealthBar.GetWindowName(mobileId)
	return "MobileHealthBar_" .. tostring(mobileId)
end

function MobileHealthBar.HasWindow(mobileId)
	return MobileHealthBar.hasWindow[mobileId] == true
end

function MobileHealthBar.GetScalePct()
	local pct = tonumber(GetHUDSetting("MobileBarScalePct", 100)) or 100
	if pct < 65 or pct > 150 then pct = 100 end
	return pct
end

function MobileHealthBar.GetTargetScale()
	local pct = MobileHealthBar.GetScalePct()
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	return baseScale * (pct / 100.0)
end

function MobileHealthBar.GetEffectiveScalePctForMobile(mobileId)
	if mobileId and MobileHealthBar.Handled[mobileId] == false then
		if PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) and PetWindow.GetScalePct then
			return PetWindow.GetScalePct()
		end
		if MobilesOnScreen and MobilesOnScreen.GetDockScalePctForMobile then
			local dpct = MobilesOnScreen.GetDockScalePctForMobile(mobileId)
			if dpct and dpct > 0 then
				return dpct
			end
		end
	end
	return MobileHealthBar.GetScalePct()
end

function MobileHealthBar.GetEffectiveScaleForMobile(mobileId)
	if mobileId and MobileHealthBar.Handled[mobileId] == false then
		if PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) and PetWindow.GetEffectiveScale then
			return PetWindow.GetEffectiveScale()
		end
		if MobilesOnScreen and MobilesOnScreen.GetDockScaleForMobile then
			local ds = MobilesOnScreen.GetDockScaleForMobile(mobileId)
			if ds and ds > 0 then
				return ds
			end
		end
	end
	return MobileHealthBar.GetTargetScale()
end

function MobileHealthBar.ApplyWindowScaleSafe(winName, targetScale, force)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(winName, targetScale, force ~= false)
	else
		WindowSetScale(winName, targetScale)
	end
end

function MobileHealthBar.SetAllScalePct(pct)
	pct = math.max(65, math.min(150, math.floor((tonumber(pct) or 100) + 0.5)))
	SetHUDSetting("MobileBarScalePct", pct)
	local targetScale = MobileHealthBar.GetTargetScale()
	for mobId, active in pairs(MobileHealthBar.hasWindow) do
		if active and MobileHealthBar.Handled[mobId] == true then
			local wnd = MobileHealthBar.GetWindowName(mobId)
			MobileHealthBar.ApplyWindowScaleSafe(wnd, targetScale, true)
		end
	end
	if MobilesOnScreen and MobilesOnScreen.HandleAnchors then
		MobilesOnScreen.HandleAnchors()
	end
end

function MobileHealthBar.UpdateActionButtonVisual(mobileId)
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	local btnName = windowName .. "CloseBtn"
	if not DoesWindowNameExist(btnName) then
		return
	end
	local style = MobileHealthBar.FIXED_STYLE
	local isExtracted = (MobileHealthBar.Handled[mobileId] == true)
	if Artemis.UI and Artemis.UI.SetButtonText then
		Artemis.UI.SetButtonText(btnName, isExtracted and "X" or "▶", style.CloseText)
	end
	local btnMeta = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[btnName]
	if btnMeta then
		btnMeta.hoverBg     = isExtracted and style.CloseHoverBG or style.ActionHoverBG
		btnMeta.hoverBorder = isExtracted and style.CloseHoverBdr or style.ActionHoverBdr
		btnMeta.tooltip     = isExtracted
			and "HPバーを閉じる（稼働中ペットはペットドックへ戻す）"
			or  "ドックから引き抜いて個別配置する（ドラッグまたはクリック）"
	end
end

function MobileHealthBar.ExtractBar(mobileId, startDragAtCursor)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not MobileHealthBar.hasWindow[mobileId] then
		return
	end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) then
		return
	end

	local prevScreenX, prevScreenY = nil, nil
	if WindowGetScreenPosition then
		prevScreenX, prevScreenY = WindowGetScreenPosition(windowName)
	end

	MobileHealthBar.Handled[mobileId] = true
	if PetWindow and PetWindow.RemoveFromDock then
		PetWindow.RemoveFromDock(mobileId)
	end
	if PetWindow and PetWindow.UpdateAnchors then
		PetWindow.UpdateAnchors()
	end
	if MobilesOnScreen and MobilesOnScreen.RemoveFromDockLists then
		MobilesOnScreen.RemoveFromDockLists(mobileId)
	end
	if MobilesOnScreen and MobilesOnScreen.HandleAnchors then
		MobilesOnScreen.HandleAnchors()
	end

	MobileHealthBar.UpdateActionButtonVisual(mobileId)
	WindowSetShowing(windowName, true)

	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	WindowClearAnchors(windowName)
	if startDragAtCursor and SystemData and SystemData.MousePosition then
		local mx = math.max(10, (SystemData.MousePosition.x / baseScale) - (MobileHealthBar.BAR_WIDTH - 14))
		local my = math.max(10, (SystemData.MousePosition.y / baseScale) - 10)
		WindowAddAnchor(windowName, "topleft", "Root", "topleft", mx, my)
		if not (Artemis and Artemis.UILock) then
			WindowSetMoving(windowName, true)
			if SnapUtils and SnapUtils.StartWindowSnap and SnapUtils.CurWindow ~= windowName then
				pcall(SnapUtils.StartWindowSnap, windowName)
			end
		end
	else
		local px = (prevScreenX and prevScreenX > 0) and ((prevScreenX / baseScale) + 28) or 260
		local py = (prevScreenY and prevScreenY > 0) and ((prevScreenY / baseScale) + 12) or 220
		WindowAddAnchor(windowName, "topleft", "Root", "topleft", math.max(10, px), math.max(10, py))
	end
end

function MobileHealthBar.OnCloseOrRedockButton(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	if MobileHealthBar._extractedOnMouseDown == mobileId then
		MobileHealthBar._extractedOnMouseDown = nil
		local windowName = MobileHealthBar.GetWindowName(mobileId)
		if DoesWindowNameExist(windowName) then
			WindowSetMoving(windowName, false)
		end
		return
	end
	if MobileHealthBar.Handled[mobileId] ~= true then
		-- Fallback if mouseDown did not fire
		MobileHealthBar.ExtractBar(mobileId, false)
		return
	end
	-- Currently extracted -> [X] closes it (or re-docks if it's an active pet and PetWindow is enabled)
	if IsOwnPetMobile(mobileId) then
		local mountedId = (PetWindow and PetWindow.GetMountedMobileId and PetWindow.GetMountedMobileId())
			or (WindowData and tonumber(WindowData.MountedObjId)) or 0
		if mountedId ~= mobileId then
			if PetWindow and PetWindow.IsShowing and PetWindow.IsShowing() and PetWindow.RedockPet then
				if PetWindow.RedockPet(mobileId) then
					return
				end
			elseif GetHUDSetting("ShowMobilesOnScreen", true) and MobilesOnScreen and MobilesOnScreen.RedockMobile then
				MobilesOnScreen.RedockMobile(mobileId)
				return
			end
		end
	end
	MobileHealthBar.CloseWindowByMobileId(mobileId)
end

function MobileHealthBar.CreateHealthBar(mobileId, createMode)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return
	end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local isDockMode = ((createMode == "docked" or MobileHealthBar.Forced == true) and mobileId ~= playerId)
	local isPinnedNoDrag = (createMode == true or createMode == "pinned")

	local windowName = MobileHealthBar.GetWindowName(mobileId)
	local UI = Artemis.UI
	local style = MobileHealthBar.FIXED_STYLE

	if not DoesWindowNameExist(windowName) then
		UI.CreateWindow({
			name      = windowName,
			width     = MobileHealthBar.BAR_WIDTH,
			height    = MobileHealthBar.BAR_HEIGHT,
			point     = "topleft",
			x         = 200,
			y         = 200,
			visible   = true,
			movable   = false,
			savePos   = false,
			bg        = style.WindowBG,
			border    = style.WindowBorder,
			accent    = style.WindowAccent,
			onLButtonDown = function(wnd, flags, x, y)
				MobileHealthBar.OnBarLButtonDown(mobileId, wnd, flags, x, y)
			end,
			onLButtonUp = function(wnd, flags, x, y)
				MobileHealthBar.OnBarLButtonUp(mobileId, wnd, flags, x, y)
			end,
			onLButtonDblClk = function(wnd, flags, x, y)
				MobileHealthBar.OnBarLButtonDblClk(mobileId, wnd, flags, x, y)
			end,
			onRClick = function(wnd, flags, x, y)
				MobileHealthBar.OnBarRButtonUp(mobileId, wnd, flags, x, y)
			end,
			onMouseOver = function(wnd)
				MobileHealthBar.OnBarMouseOver(mobileId, wnd)
			end,
			onMouseOverEnd = function(wnd)
				MobileHealthBar.OnMouseOverEnd()
			end,
		})

		WindowSetId(windowName, mobileId)

		-- Inset inner background by 2px so $parentBorder forms a crisp, vivid 2px NameColor outer frame
		if DoesWindowNameExist(windowName .. "BG") then
			WindowClearAnchors(windowName .. "BG")
			WindowAddAnchor(windowName .. "BG", "topleft", windowName, "topleft", 2, 2)
			WindowAddAnchor(windowName .. "BG", "bottomright", windowName, "bottomright", -2, -2)
		end
		if DoesWindowNameExist(windowName .. "Accent") then
			WindowClearAnchors(windowName .. "Accent")
			WindowAddAnchor(windowName .. "Accent", "topleft", windowName, "topleft", 2, 2)
			WindowAddAnchor(windowName .. "Accent", "topright", windowName, "topright", -2, 2)
			WindowSetDimensions(windowName .. "Accent", 10, 2)
		end

		-- Left 3 Quick-Cast Spell Buttons (Red / Green / Blue, 11x11 at x=3, y=3/15/27)
		for bIdx = 1, 3 do
			local qb = style.QuickBtns[bIdx]
			local qBtnName = windowName .. qb.name
			UI.CreateButton(windowName, qBtnName, {
				text        = "",
				x           = 3,
				y           = qb.y,
				width       = 11,
				height      = 11,
				bg          = qb.bg,
				border      = qb.border,
				hoverBg     = qb.hover,
				hoverBorder = { r = 255, g = 255, b = 255, a = 1.0 },
				onClick     = function()
					MobileHealthBar.OnQuickSpellCast(mobileId, bIdx)
				end,
				onRClick    = function()
					MobileHealthBar.OpenQuickSpellMenu(mobileId, bIdx)
				end,
				onHover     = function()
					MobileHealthBar.OnQuickSpellMouseOver(qBtnName, bIdx)
				end,
				onHoverEnd  = function()
					MobileHealthBar.OnMouseOverEnd()
				end,
			})
		end

		-- Center-Top Mobile Name Label (x=17, y=2, w=142, h=16, centered)
		UI.CreateLabel(windowName, windowName .. "Name", {
			text      = "",
			x         = 17,
			y         = 2,
			width     = 142,
			height    = 16,
			align     = "center",
			wordWrap  = false,
			color     = style.TextPrimary,
			fontScale = 0.74,
		})

		-- Top-Right Extract [▶] / Close [X] Button (x=161, y=3, w=16, h=15)
		UI.CreateButton(windowName, windowName .. "CloseBtn", {
			text        = isDockMode and "▶" or "X",
			x           = MobileHealthBar.BAR_WIDTH - 19,
			y           = 3,
			width       = 16,
			height      = 15,
			style       = "ghost",
			bg          = style.ActionBtnBG,
			border      = style.ActionBtnBdr,
			hoverBg     = style.ActionHoverBG,
			hoverBorder = style.ActionHoverBdr,
			textColor   = style.CloseText,
			fontScale   = 0.65,
			onMouseDown = function()
				if MobileHealthBar.Handled[mobileId] ~= true then
					MobileHealthBar._extractedOnMouseDown = mobileId
					MobileHealthBar.ExtractBar(mobileId, true)
				end
			end,
			onClick     = function()
				MobileHealthBar.OnCloseOrRedockButton(mobileId)
			end,
		})

		-- Center-Bottom Red HP Bar (x=20, y=20, w=136, h=14)
		UI.CreateGauge(windowName, windowName .. "HPGauge", {
			x         = 20,
			y         = 20,
			width     = 136,
			height    = 14,
			bg        = style.GaugeBG,
			border    = style.GaugeBorder,
			fillColor = style.HPNormal,
			fontScale = 0.68,
		})

		-- Centered Percentage Text inside HP Bar (Default UI "100%")
		UI.CreateLabel(windowName, windowName .. "HPPercentLabel", {
			text      = "100%",
			x         = 20,
			y         = 19,
			width     = 136,
			height    = 15,
			align     = "center",
			wordWrap  = false,
			color     = { r = 255, g = 255, b = 255 },
			fontScale = 0.70,
		})

		-- Bottom-Right Distance Integer Label (Default UI "3", "6", "17")
		UI.CreateLabel(windowName, windowName .. "Distance", {
			text      = "",
			x         = 154,
			y         = 22,
			width     = 23,
			height    = 15,
			align     = "right",
			wordWrap  = false,
			color     = style.TextSecondary,
			fontScale = 0.70,
		})

		-- Integrated Pet Training Progress Gauge & Label (shown only on own pets when training data exists)
		UI.CreateGauge(windowName, windowName .. "TrainGauge", {
			x         = 18,
			y         = 39,
			width     = 104,
			height    = 6,
			bg        = { r = 10, g = 14, b = 22, a = 0.96 },
			border    = { r = 42, g = 60, b = 82, a = 0.92 },
			fillColor = { r = 38, g = 186, b = 232, a = 0.95 },
			fontScale = 0.56,
		})
		WindowSetShowing(windowName .. "TrainGauge", false)

		UI.CreateLabel(windowName, windowName .. "TrainLabel", {
			text      = "",
			x         = 124,
			y         = 36,
			width     = 52,
			height    = 12,
			align     = "right",
			wordWrap  = false,
			color     = { r = 125, g = 211, b = 252 },
			fontScale = 0.62,
		})
		WindowSetShowing(windowName .. "TrainLabel", false)

		MobileHealthBar.RegisterHealthBar(windowName, mobileId)
	end

	if isDockMode then
		if MobileHealthBar.Handled[mobileId] == nil then
			MobileHealthBar.Handled[mobileId] = false
		end
	else
		local wasDocked = (MobileHealthBar.Handled[mobileId] == false)
		MobileHealthBar.Handled[mobileId] = true
		if MobilesOnScreen and MobilesOnScreen.RemoveFromDockLists then
			MobilesOnScreen.RemoveFromDockLists(mobileId)
		end
		if wasDocked and MobilesOnScreen and MobilesOnScreen.HandleAnchors then
			MobilesOnScreen.HandleAnchors()
		end
		WindowSetShowing(windowName, true)

		local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		WindowClearAnchors(windowName)
		if SystemData and SystemData.MousePosition then
			local mx = math.max(10, (SystemData.MousePosition.x / baseScale) - (MobileHealthBar.BAR_WIDTH * 0.4))
			local my = math.max(10, (SystemData.MousePosition.y / baseScale) - 14)
			WindowAddAnchor(windowName, "topleft", "Root", "topleft", mx, my)
		else
			WindowAddAnchor(windowName, "topleft", "Root", "topleft", 260, 220)
		end
		if not isPinnedNoDrag and not (Artemis and Artemis.UILock) then
			WindowSetMoving(windowName, true)
			if SnapUtils and SnapUtils.StartWindowSnap and SnapUtils.CurWindow ~= windowName then
				pcall(SnapUtils.StartWindowSnap, windowName)
			end
		end
	end

	-- Apply effective scale (per-dock scale when docked, global bar scale when extracted)
	local winScale = MobileHealthBar.GetEffectiveScaleForMobile(mobileId)
	MobileHealthBar.ApplyWindowScaleSafe(windowName, winScale, true)

	MobileHealthBar.UpdateActionButtonVisual(mobileId)
	MobileHealthBar.UpdateName(mobileId)
	MobileHealthBar.UpdateStatus(mobileId)
	MobileHealthBar.UpdateHealthBarColor(mobileId)
	MobileHealthBar.UpdateHealthBarState(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] or not DoesWindowNameExist(windowName) then
		return
	end
	MobileHealthBar.RefreshTargetHighlight(mobileId)
	MobileHealthBar.UpdatePetTrainingBar(mobileId)
end

function MobileHealthBar.RegisterHealthBar(windowName, mobileId)
	mobileId = tonumber(mobileId) or WindowGetId(windowName) or 0
	if mobileId <= 0 then return end

	WindowRegisterEventHandler(windowName, WindowData.MobileStatus.Event, "MobileHealthBar.HandleMobileStatusUpdate")
	WindowRegisterEventHandler(windowName, WindowData.MobileName.Event, "MobileHealthBar.HandleMobileNameUpdate")
	WindowRegisterEventHandler(windowName, WindowData.HealthBarColor.Event, "MobileHealthBar.HandleHealthBarColorUpdate")
	WindowRegisterEventHandler(windowName, SystemData.Events.ENABLE_HEALTHBAR_WINDOW, "MobileHealthBar.HandleHealthBarStateUpdate")
	WindowRegisterEventHandler(windowName, SystemData.Events.DISABLE_HEALTHBAR_WINDOW, "MobileHealthBar.HandleHealthBarStateUpdate")

	pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)
	pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
	pcall(RegisterWindowData, WindowData.HealthBarColor.Type, mobileId)

	MobileHealthBar.hasWindow[mobileId] = true
	MobileHealthBar.windowDisabled[mobileId] = false
	MobileHealthBar.CreateTime[mobileId] = (Interface and Interface.TimeSinceLogin) or 0
	MobileHealthBar.RegisterTime[mobileId] = MobileHealthBar.CreateTime[mobileId]

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[windowName] = true
	end
end

function MobileHealthBar.UnregisterHealthBar(windowName, mobileId)
	mobileId = tonumber(mobileId) or (DoesWindowNameExist(windowName) and WindowGetId(windowName)) or 0
	if mobileId <= 0 then
		local idStr = string.match(tostring(windowName or ""), "^MobileHealthBar_(%d+)$")
		if idStr then mobileId = tonumber(idStr) or 0 end
	end
	if mobileId <= 0 then return end

	if DoesWindowNameExist(windowName) then
		WindowUnregisterEventHandler(windowName, WindowData.MobileStatus.Event)
		WindowUnregisterEventHandler(windowName, WindowData.MobileName.Event)
		WindowUnregisterEventHandler(windowName, WindowData.HealthBarColor.Event)
		WindowUnregisterEventHandler(windowName, SystemData.Events.ENABLE_HEALTHBAR_WINDOW)
		WindowUnregisterEventHandler(windowName, SystemData.Events.DISABLE_HEALTHBAR_WINDOW)
	end

	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	local targetId = (TargetWindow and TargetWindow.TargetId) or 0
	local isParty = (PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobileId)) or false

	if playerId ~= mobileId and targetId ~= mobileId and not isParty then
		local needStatus = (OverheadText and OverheadText.NeedsMobileStatus and OverheadText.NeedsMobileStatus(mobileId)) or false
		local needName   = (OverheadText and OverheadText.ActiveIdList and OverheadText.ActiveIdList[mobileId]) or DoesWindowNameExist("OverheadTextWindow_" .. tostring(mobileId))
		if not needStatus then
			pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mobileId)
			pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, mobileId)
		end
		if not needName then
			pcall(UnregisterWindowData, WindowData.MobileName.Type, mobileId)
		end
	end

	MobileHealthBar.hasWindow[mobileId] = nil
	MobileHealthBar.windowDisabled[mobileId] = nil
	MobileHealthBar.Handled[mobileId] = nil
	MobileHealthBar.CheckStatus[mobileId] = nil
	MobileHealthBar.CreateTime[mobileId] = nil
	MobileHealthBar.RegisterTime[mobileId] = nil
	MobileHealthBar.LastDist[mobileId] = nil
	MobileHealthBar.LastNoto[mobileId] = nil
	MobileHealthBar.TrainExpanded[mobileId] = nil
	MobileHealthBar.TrainFlashing[mobileId] = nil
	MobileHealthBar.LastTrainSig[mobileId] = nil

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[windowName] = nil
	end
	if Artemis.UI then
		if Artemis.UI.Windows then
			Artemis.UI.Windows[windowName] = nil
		end
		if Artemis.UI.Buttons then
			for bIdx = 1, 3 do
				local qb = MobileHealthBar.FIXED_STYLE.QuickBtns[bIdx]
				if qb then
					Artemis.UI.Buttons[windowName .. qb.name] = nil
				end
			end
			Artemis.UI.Buttons[windowName .. "CloseBtn"] = nil
		end
		if Artemis.UI.Labels then
			Artemis.UI.Labels[windowName .. "Name"] = nil
			Artemis.UI.Labels[windowName .. "HPPercentLabel"] = nil
			Artemis.UI.Labels[windowName .. "Distance"] = nil
			Artemis.UI.Labels[windowName .. "TrainLabel"] = nil
		end
		if Artemis.UI.Gauges then
			Artemis.UI.Gauges[windowName .. "HPGauge"] = nil
			Artemis.UI.Gauges[windowName .. "TrainGauge"] = nil
		end
	end
	if MobileHealthBar._extractedOnMouseDown == mobileId then
		MobileHealthBar._extractedOnMouseDown = nil
	end
	if MobileHealthBar.mouseOverId == mobileId then
		MobileHealthBar.OnMouseOverEnd()
	end
end

function MobileHealthBar.CloseWindowByMobileId(mobileId, skipIgnore, skipReanchor)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if PetWindow and PetWindow.RemoveFromDock then
		PetWindow.RemoveFromDock(mobileId)
	end
	if MobilesOnScreen and MobilesOnScreen.RemoveFromDockLists then
		MobilesOnScreen.RemoveFromDockLists(mobileId, not skipIgnore)
	end
	MobileHealthBar.UnregisterHealthBar(windowName, mobileId)
	if DoesWindowNameExist(windowName) then
		DestroyWindow(windowName)
	end
	if not skipReanchor then
		if PetWindow and PetWindow.UpdateAnchors then
			PetWindow.UpdateAnchors()
		end
		if MobilesOnScreen and MobilesOnScreen.HandleAnchors then
			MobilesOnScreen.HandleAnchors()
		end
	end
	return true
end

function MobileHealthBar.CloseWindow()
	local wnd = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not wnd then return end
	local mobileId = WindowGetId(wnd)
	if not mobileId or mobileId == 0 then
		local dlg = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog()
		if dlg then mobileId = WindowGetId(dlg) end
	end
	if mobileId and mobileId > 0 then
		MobileHealthBar.CloseWindowByMobileId(mobileId)
	end
end

function MobileHealthBar.CloseAllHealthbars(onlyDisabledOrDead, includePets)
	local toClose = {}
	for mobId, active in pairs(MobileHealthBar.hasWindow) do
		if active and MobileHealthBar.Handled[mobId] == true then
			local isPet = IsOwnPetMobile(mobId)
			if not isPet or includePets then
				if not onlyDisabledOrDead then
					table.insert(toClose, mobId)
				else
					local isDisabled = MobileHealthBar.windowDisabled[mobId] == true
					local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
					local isDead = mData and mData.IsDead == true
					local notMobile = (IsMobile and not IsMobile(mobId)) or false
					if isDisabled or isDead or notMobile then
						table.insert(toClose, mobId)
					end
				end
			end
		end
	end
	for i = 1, #toClose do
		MobileHealthBar.CloseWindowByMobileId(toClose[i], true, true)
	end
	if #toClose > 0 then
		if MobilesOnScreen and MobilesOnScreen.HandleAnchors then
			MobilesOnScreen.HandleAnchors()
		end
	end
end

function MobileHealthBar.HandleMobileStatusUpdate()
	local id = WindowData and WindowData.UpdateInstanceId
	if id then
		MobileHealthBar.UpdateStatus(id)
	end
end

function MobileHealthBar.HandleMobileNameUpdate()
	local id = WindowData and WindowData.UpdateInstanceId
	if id then
		MobileHealthBar.UpdateName(id)
	end
end

function MobileHealthBar.HandleHealthBarColorUpdate()
	local id = WindowData and WindowData.UpdateInstanceId
	if id then
		MobileHealthBar.UpdateHealthBarColor(id)
	end
end

function MobileHealthBar.HandleHealthBarStateUpdate()
	local wnd = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local id = wnd and WindowGetId(wnd)
	if id and id > 0 then
		MobileHealthBar.UpdateHealthBarState(id)
	end
end

function MobileHealthBar.GetNotorietyIndex(mobileId)
	if IsOwnPetMobile(mobileId) and PetWindow and PetWindow.GetPlayerNotorietyIndex then
		return PetWindow.GetPlayerNotorietyIndex()
	end
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].Notoriety ~= nil then
		return (tonumber(WindowData.MobileName[mobileId].Notoriety) or 0) + 1
	end
	if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].Notoriety ~= nil then
		return (tonumber(WindowData.MobileStatus[mobileId].Notoriety) or 0) + 1
	end
	return 1
end

function MobileHealthBar.ResolveNameTextColor(mobileId, notoIdx)
	if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.IsMobileFlagged and Artemis.SmartTarget.IsMobileFlagged(mobileId) then
		return MobileHealthBar.FLAGGED_NAME_COLOR
	end
	if Interface and Interface.CurrentHonor == mobileId then
		return { r = 163, g = 73, b = 164 }
	end
	return (NameColor and NameColor.TextColors and NameColor.TextColors[notoIdx]) or { r = 215, g = 222, b = 232 }
end

function MobileHealthBar.RefreshNameColor(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) or not DoesWindowNameExist(windowName .. "Name") then return end
	local notoIdx = MobileHealthBar.GetNotorietyIndex(mobileId)
	local textCol = MobileHealthBar.ResolveNameTextColor(mobileId, notoIdx)
	LabelSetTextColor(windowName .. "Name", textCol.r, textCol.g, textCol.b)
end

function MobileHealthBar.UpdateName(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) then return end

	local notoIdx = MobileHealthBar.GetNotorietyIndex(mobileId)
	local textCol = MobileHealthBar.ResolveNameTextColor(mobileId, notoIdx)

	local mobNameW = nil
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].MobName then
		mobNameW = WindowData.MobileName[mobileId].MobName
	elseif WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].MobName then
		mobNameW = WindowData.MobileStatus[mobileId].MobName
	end

	if mobNameW and wstring.len(mobNameW) > 0 then
		if Artemis and Artemis.ResolvePlayerStreamerAlias then
			mobNameW = Artemis.ResolvePlayerStreamerAlias(mobNameW, mobileId)
		end
		if WindowUtils and WindowUtils.FitTextToLabel then
			WindowUtils.FitTextToLabel(windowName .. "Name", mobNameW)
		else
			LabelSetText(windowName .. "Name", mobNameW)
		end
	elseif ItemProperties and ItemProperties.GetObjectProperties then
		local propName = ItemProperties.GetObjectProperties(mobileId, 1, "MobileHealthBar.UpdateName")
		if propName and propName ~= "" then
			local wProp = (type(propName) == "wstring") and propName or Artemis.W(tostring(propName))
			if Artemis and Artemis.ResolvePlayerStreamerAlias then
				wProp = Artemis.ResolvePlayerStreamerAlias(wProp, mobileId)
			end
			if WindowUtils and WindowUtils.FitTextToLabel then
				WindowUtils.FitTextToLabel(windowName .. "Name", wProp)
			else
				LabelSetText(windowName .. "Name", wProp)
			end
		end
	end

	if DoesWindowNameExist(windowName .. "Name") then
		LabelSetTextColor(windowName .. "Name", textCol.r, textCol.g, textCol.b)
	end

	-- Hide 3 Quick-Cast Buttons on Invulnerable NPCs (Default UI behavior; always keep visible on own pets)
	local invulNoto = (NameColor and NameColor.Notoriety and NameColor.Notoriety.INVULNERABLE) or 8
	local showQuickBtns = (notoIdx ~= invulNoto) or IsOwnPetMobile(mobileId)
	for bIdx = 1, 3 do
		local qb = MobileHealthBar.FIXED_STYLE.QuickBtns[bIdx]
		if qb and DoesWindowNameExist(windowName .. qb.name) then
			WindowSetShowing(windowName .. qb.name, showQuickBtns)
		end
	end

	MobileHealthBar.RefreshTargetHighlight(mobileId)
	MobileHealthBar.UpdateStatus(mobileId)
end

function MobileHealthBar.GetActiveTargetId()
	if WindowData and WindowData.CurrentTarget then
		local tid = tonumber(WindowData.CurrentTarget.TargetId) or 0
		if tid > 0 then return tid end
	end
	if TargetWindow then
		local tid = tonumber(TargetWindow.TargetId) or 0
		if tid > 0 then return tid end
	end
	return 0
end

function MobileHealthBar.ResolveNotoFrameColor(mobileId, notoIdx)
	if Interface and Interface.CurrentHonor == mobileId then
		return MobileHealthBar.HONOR_FRAME_COLOR
	end
	local preset = MobileHealthBar.NOTO_FRAME_COLORS[notoIdx]
	if preset then
		return preset
	end
	local txt = (NameColor and NameColor.TextColors and NameColor.TextColors[notoIdx])
	if txt then
		return {
			r = tonumber(txt.r) or 148,
			g = tonumber(txt.g) or 163,
			b = tonumber(txt.b) or 184,
			a = 1.0,
		}
	end
	return MobileHealthBar.NOTO_FRAME_COLORS[1]
end

function MobileHealthBar.RefreshTargetHighlight(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) then return end

	local notoIdx = MobileHealthBar.GetNotorietyIndex(mobileId)
	MobileHealthBar.LastNoto[mobileId] = notoIdx
	local frameCol = MobileHealthBar.ResolveNotoFrameColor(mobileId, notoIdx)
	local isCurrentTarget = (mobileId > 0 and MobileHealthBar.GetActiveTargetId() == mobileId)

	-- Subtle notoriety-tinted dark card background; slightly brighter when actively targeted
	local tintWeight = isCurrentTarget and 0.115 or 0.060
	local baseOffset = isCurrentTarget and 12 or 6
	local tintedBg = {
		r = math.min(255, math.floor(baseOffset + (tonumber(frameCol.r) or 180) * tintWeight)),
		g = math.min(255, math.floor((baseOffset + 2) + (tonumber(frameCol.g) or 180) * tintWeight)),
		b = math.min(255, math.floor((baseOffset + 4) + (tonumber(frameCol.b) or 180) * tintWeight)),
		a = isCurrentTarget and 0.94 or 0.90,
	}
	Artemis.UI.ApplyStyle(windowName .. "BG", tintedBg)

	-- Always keep the 2px outer border in the mobile's vivid NameColor (Blue / Red / Orange / Green / Grey / Yellow)
	Artemis.UI.ApplyStyle(windowName .. "Border", frameCol)

	-- Show an inner bright gold-white top highlight strip when this mobile is the active target
	if DoesWindowNameExist(windowName .. "Accent") then
		if isCurrentTarget then
			WindowSetShowing(windowName .. "Accent", true)
			Artemis.UI.ApplyStyle(windowName .. "Accent", { r = 255, g = 246, b = 168, a = 1.0 })
		else
			WindowSetShowing(windowName .. "Accent", false)
		end
	end
end

function MobileHealthBar.ResolveBarColorAndTag(mobileId, curHealth, maxHealth, notoIdx)
	local style = MobileHealthBar.FIXED_STYLE
	local visualState = 0
	if WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[mobileId] then
		visualState = tonumber(WindowData.HealthBarColor[mobileId].VisualStateId) or 0
	end

	local invulNoto = (NameColor and NameColor.Notoriety and NameColor.Notoriety.INVULNERABLE) or 8
	local isInvul = (notoIdx == invulNoto)
	if visualState == 1 then
		return style.HPPoison, "POISON"
	elseif visualState == 2 or isInvul then
		return style.HPCursed, isInvul and "INVUL" or "PARA"
	end

	return style.HPNormal, "HP"
end

function MobileHealthBar.UpdateStatus(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) then return end

	MobileHealthBar.UpdateHealthBarState(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] or not DoesWindowNameExist(windowName) then
		return
	end

	local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	local curHealth = (mData and tonumber(mData.CurrentHealth)) or 0
	local maxHealth = (mData and tonumber(mData.MaxHealth)) or 0
	local isDead = (mData and mData.IsDead == true) or false
	local notoIdx = MobileHealthBar.GetNotorietyIndex(mobileId)
	if MobileHealthBar.LastNoto[mobileId] ~= notoIdx then
		local textCol = MobileHealthBar.ResolveNameTextColor(mobileId, notoIdx)
		if DoesWindowNameExist(windowName .. "Name") then
			LabelSetTextColor(windowName .. "Name", textCol.r, textCol.g, textCol.b)
		end
		MobileHealthBar.RefreshTargetHighlight(mobileId)
	end

	if isDead and (GetHUDSetting("AutoCloseDeadBars", false) or MobileHealthBar.Handled[mobileId] == false) and not IsOwnPetMobile(mobileId) then
		MobileHealthBar.CloseWindowByMobileId(mobileId, true)
		return
	end

	local pct = 100
	if maxHealth > 0 then
		pct = math.max(0, math.min(100, math.floor((curHealth / maxHealth) * 100 + 0.5)))
	elseif isDead then
		pct = 0
	end

	local fillCol = MobileHealthBar.ResolveBarColorAndTag(mobileId, curHealth, maxHealth, notoIdx)
	local centerText = tostring(pct) .. "%"

	if MobileHealthBar.windowDisabled[mobileId] then
		centerText = "--"
		fillCol = { r = 64, g = 70, b = 78, a = 0.65 }
	elseif isDead then
		centerText = "0%"
		fillCol = { r = 90, g = 24, b = 28, a = 0.75 }
	end

	Artemis.UI.UpdateGauge(windowName .. "HPGauge", curHealth, math.max(1, maxHealth), nil, fillCol)

	local pctLbl = windowName .. "HPPercentLabel"
	if DoesWindowNameExist(pctLbl) then
		LabelSetText(pctLbl, Artemis.W(centerText))
		local gb = math.max(120, math.min(255, math.floor(255 * (pct / 100))))
		LabelSetTextColor(pctLbl, 255, gb, gb)
	end

	MobileHealthBar.UpdateDistance(mobileId)
end

function MobileHealthBar.UpdateHealthBarColor(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	MobileHealthBar.UpdateStatus(mobileId)
end

function MobileHealthBar.UpdateHealthBarState(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) then return end

	local enabled = true
	if IsHealthBarEnabled then
		enabled = (IsHealthBarEnabled(mobileId) == true)
	end

	-- Hide / close own pet HP bar immediately when mounted or out of screen range (never show faded "--" bar)
	if IsOwnPetMobile(mobileId) then
		local petVisible = enabled
		if petVisible and PetWindow and PetWindow.IsPetVisibleOnScreen then
			petVisible = PetWindow.IsPetVisibleOnScreen(mobileId)
		end
		if not petVisible then
			if MobileHealthBar.Handled[mobileId] == false then
				MobileHealthBar.CloseWindowByMobileId(mobileId, true)
				return
			else
				MobileHealthBar.windowDisabled[mobileId] = true
				WindowSetShowing(windowName, false)
				return
			end
		elseif MobileHealthBar.Handled[mobileId] == true and not WindowGetShowing(windowName) then
			MobileHealthBar.windowDisabled[mobileId] = false
			WindowSetAlpha(windowName, 1.0)
			WindowSetShowing(windowName, true)
		end
	end

	if enabled and MobileHealthBar.windowDisabled[mobileId] == true then
		MobileHealthBar.windowDisabled[mobileId] = false
		WindowSetAlpha(windowName, 1.0)
	elseif not enabled and MobileHealthBar.windowDisabled[mobileId] == false then
		MobileHealthBar.windowDisabled[mobileId] = true
		WindowSetAlpha(windowName, 0.52)
	end
	MobileHealthBar.UpdateDistance(mobileId)
end

function MobileHealthBar.UpdateDistance(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	local distLabel = windowName .. "Distance"
	if not DoesWindowNameExist(distLabel) then return end

	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	if mobileId == playerId or MobileHealthBar.windowDisabled[mobileId] or (IsMobile and not IsMobile(mobileId)) then
		if MobileHealthBar.LastDist[mobileId] ~= -1 then
			MobileHealthBar.LastDist[mobileId] = -1
			LabelSetText(distLabel, L"")
		end
		return
	end

	local dist = GetDistanceFromPlayer and GetDistanceFromPlayer(mobileId) or -1
	if dist and dist >= 0 and dist <= 40 then
		if MobileHealthBar.LastDist[mobileId] ~= dist then
			MobileHealthBar.LastDist[mobileId] = dist
			LabelSetText(distLabel, Artemis.W(tostring(dist)))
		end
	else
		if MobileHealthBar.LastDist[mobileId] ~= -1 then
			MobileHealthBar.LastDist[mobileId] = -1
			LabelSetText(distLabel, L"")
		end
	end
end

function MobileHealthBar.UpdatePetTrainingBar(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not MobileHealthBar.hasWindow[mobileId] then
		return
	end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) then
		return
	end

	local gWin = windowName .. "TrainGauge"
	local lWin = windowName .. "TrainLabel"
	if not DoesWindowNameExist(gWin) or not DoesWindowNameExist(lWin) then
		return
	end

	local info = nil
	if IsOwnPetMobile(mobileId) and Artemis.AnimalLore and Artemis.AnimalLore.GetPetTrainingDisplayInfo then
		info = Artemis.AnimalLore.GetPetTrainingDisplayInfo(mobileId)
	end

	if not info then
		MobileHealthBar.TrainFlashing[mobileId] = nil
		MobileHealthBar.LastTrainSig[mobileId] = nil
		if MobileHealthBar.TrainExpanded[mobileId] then
			MobileHealthBar.TrainExpanded[mobileId] = false
			WindowSetShowing(gWin, false)
			WindowSetShowing(lWin, false)
			WindowSetDimensions(windowName, MobileHealthBar.BAR_WIDTH, MobileHealthBar.BAR_HEIGHT)
			if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[windowName] then
				Artemis.UI.Windows[windowName].height = MobileHealthBar.BAR_HEIGHT
			end
			local winScale = MobileHealthBar.GetEffectiveScaleForMobile(mobileId)
			MobileHealthBar.ApplyWindowScaleSafe(windowName, winScale, true)
			if PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) and PetWindow.UpdateAnchors then
				PetWindow.UpdateAnchors()
			end
		end
		return
	end

	MobileHealthBar.TrainFlashing[mobileId] = (info.isFlashing == true) or nil

	local pctNum = tonumber(info.pct)
	local gCur = pctNum and math.max(0, math.min(1000, math.floor(pctNum * 10 + 0.5))) or 500
	local fillCol, lblTxt, lblCol

	if info.isMax then
		gCur = 1000
		fillCol = { r = 245, g = 190, b = 28, a = 0.98 }
		lblTxt  = "100%MAX"
		lblCol  = { r = 250, g = 204, b = 21 }
	elseif info.isStalled then
		fillCol = { r = 242, g = 108, b = 24, a = 0.96 }
		lblTxt  = (pctNum ~= nil) and string.format("!%.1f%%", pctNum) or "!上限注意"
		lblCol  = { r = 251, g = 146, b = 60 }
	elseif info.isFlashing then
		fillCol = { r = 56, g = 232, b = 255, a = 0.98 }
		lblTxt  = (pctNum ~= nil) and (info.rankArrows .. string.format("%.1f%%", pctNum)) or (info.rankArrows .. "訓練UP")
		lblCol  = { r = 125, g = 242, b = 255 }
	else
		fillCol = { r = 38, g = 186, b = 232, a = 0.94 }
		lblTxt  = (pctNum ~= nil) and string.format("%.1f%%", pctNum) or "訓練中"
		lblCol  = { r = 148, g = 218, b = 248 }
	end

	local heightChanged = false
	if not MobileHealthBar.TrainExpanded[mobileId] then
		MobileHealthBar.TrainExpanded[mobileId] = true
		heightChanged = true
		WindowSetDimensions(windowName, MobileHealthBar.BAR_WIDTH, MobileHealthBar.BAR_HEIGHT_TRAIN)
		if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[windowName] then
			Artemis.UI.Windows[windowName].height = MobileHealthBar.BAR_HEIGHT_TRAIN
		end
		WindowSetShowing(gWin, true)
		WindowSetShowing(lWin, true)
		local winScale = MobileHealthBar.GetEffectiveScaleForMobile(mobileId)
		MobileHealthBar.ApplyWindowScaleSafe(windowName, winScale, true)
	end

	local sig = tostring(gCur) .. "|" .. lblTxt .. "|" .. tostring(fillCol.r)
	if heightChanged or MobileHealthBar.LastTrainSig[mobileId] ~= sig then
		MobileHealthBar.LastTrainSig[mobileId] = sig
		Artemis.UI.UpdateGauge(gWin, gCur, 1000, nil, fillCol)
		LabelSetText(lWin, Artemis.W(lblTxt))
		LabelSetTextColor(lWin, lblCol.r, lblCol.g, lblCol.b)
	end

	if heightChanged and PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) and PetWindow.UpdateAnchors then
		PetWindow.UpdateAnchors()
	end
end

function MobileHealthBar.OnBarLButtonDown(mobileId, wnd, flags, x, y)
	if flags == SystemData.ButtonFlags.ALT then
		MobileHealthBar.CloseWindowByMobileId(mobileId)
		return
	end
	if flags == SystemData.ButtonFlags.CONTROL and MobileHealthBar.Handled[mobileId] == false then
		MobileHealthBar.ExtractBar(mobileId, true)
		return
	end
	if not MobileHealthBar.windowDisabled[mobileId] and HandleSingleLeftClkTarget then
		HandleSingleLeftClkTarget(mobileId)
	end
	if MobileHealthBar.Handled[mobileId] == true and not (Artemis and Artemis.UILock) then
		local windowName = MobileHealthBar.GetWindowName(mobileId)
		WindowSetMoving(windowName, true)
		if SnapUtils and SnapUtils.StartWindowSnap and SnapUtils.CurWindow ~= windowName then
			pcall(SnapUtils.StartWindowSnap, windowName)
		end
	end
end

function MobileHealthBar.OnBarLButtonUp(mobileId, wnd, flags, x, y)
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if DoesWindowNameExist(windowName) then
		WindowSetMoving(windowName, false)
	end
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		if DragSlotDropObjectToObject then
			DragSlotDropObjectToObject(mobileId)
		end
	end
end

function MobileHealthBar.OnBarLButtonDblClk(mobileId, wnd, flags, x, y)
	if not MobileHealthBar.windowDisabled[mobileId] and UserActionUseItem then
		UserActionUseItem(mobileId, false)
	end
end

function MobileHealthBar.BuildBarSettingsSubMenuItems(mobileId)
	local W = (Artemis and Artemis.W) or StringToWString
	local curPct = MobileHealthBar.GetEffectiveScalePctForMobile(mobileId)
	local rcClose = GetHUDSetting("RightClickCloseBar", true)
	local isDocked = (MobileHealthBar.Handled[mobileId] == false)
	local items = {}
	if IsOwnPetMobile(mobileId) and Artemis.AnimalLore then
		local showGauge = Artemis.AnimalLore.GetShowPetBarGauge and Artemis.AnimalLore.GetShowPetBarGauge()
		table.insert(items, {
			str = W("◆ 動物学 (Animal Lore) スキルを発動"),
			flags = 0,
			returnCode = 4110,
			param = mobileId,
		})
		table.insert(items, {
			str = W((showGauge and "★ " or "    ") .. "ペットHPバーに育成ゲージを統合表示"),
			flags = 0,
			returnCode = 4111,
			param = mobileId,
		})
		table.insert(items, {
			str = W("⚙ ペット / 動物学・育成の設定を開く"),
			flags = 0,
			returnCode = 4112,
			param = mobileId,
		})
	end
	if isDocked then
		table.insert(items, {
			str = W("▶ ドックから引き抜いて個別配置する"),
			flags = 0,
			returnCode = 4106,
			param = mobileId,
		})
	else
		table.insert(items, {
			str = W("◀ ドックへ戻す"),
			flags = 0,
			returnCode = 4107,
			param = mobileId,
		})
	end
	table.insert(items, {
		str = W("このHPバーを閉じる"),
		flags = 0,
		returnCode = 4105,
		param = mobileId,
	})
	table.insert(items, {
		str = W("画面外・死亡のHPバーを一括整理"),
		flags = 0,
		returnCode = 4103,
		param = mobileId,
	})
	table.insert(items, {
		str = W("すべての引き抜きHPバーを閉じる"),
		flags = 0,
		returnCode = 4104,
		param = mobileId,
	})
	table.insert(items, {
		str = W((rcClose and "★ " or "    ") .. "引き抜きHPバーを右クリックで即座に閉じる"),
		flags = 0,
		returnCode = 4102,
		param = mobileId,
	})
	local presets = (CombatHUD and CombatHUD.SCALE_PRESETS) or { 70, 80, 90, 100, 115, 130, 145 }
	local scaleLabelPrefix = isDocked and "ドック連動サイズ: " or "HPバー表示倍率: "
	for i = 1, #presets do
		local pct = presets[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(items, {
			str = W(prefix .. scaleLabelPrefix .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = 4200 + pct,
			param = mobileId,
		})
	end
	return items
end

function MobileHealthBar.OnBarRButtonUp(mobileId, wnd, flags, x, y)
	local isShift = (flags == SystemData.ButtonFlags.SHIFT) or (flags == SystemData.ButtonFlags.CONTROL)
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local isDocked = (MobileHealthBar.Handled[mobileId] == false)
	if mobileId == playerId or isShift or isDocked or not GetHUDSetting("RightClickCloseBar", true) then
		if not MobileHealthBar.windowDisabled[mobileId] and ContextMenu and ContextMenu.RequestServerContextMenu then
			local W = (Artemis and Artemis.W) or StringToWString
			ContextMenu.RequestServerContextMenu(
				mobileId,
				{
					text = W("⚙ HPバー設定・操作"),
					flags = 0,
					returnCode = -999,
					subMenu = MobileHealthBar.BuildBarSettingsSubMenuItems(mobileId),
				},
				MobileHealthBar.OnBarContextMenuSelection,
				function() MobileHealthBar.OpenBarContextMenu(mobileId) end
			)
			return
		end
		MobileHealthBar.OpenBarContextMenu(mobileId)
	else
		MobileHealthBar.CloseWindowByMobileId(mobileId)
	end
end

function MobileHealthBar.OpenBarContextMenu(mobileId)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()
	local W = (Artemis and Artemis.W) or StringToWString
	local curPct = MobileHealthBar.GetEffectiveScalePctForMobile(mobileId)
	local isDocked = (MobileHealthBar.Handled[mobileId] == false)

	if IsOwnPetMobile(mobileId) and Artemis.AnimalLore then
		local showGauge = Artemis.AnimalLore.GetShowPetBarGauge and Artemis.AnimalLore.GetShowPetBarGauge()
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("◆ 動物学 (Animal Lore) スキルを発動"),
			0, 4110, mobileId, false
		)
		ContextMenu.CreateLuaContextMenuItemWithString(
			W((showGauge and "★ " or "    ") .. "ペットHPバーに育成ゲージを統合表示"),
			0, 4111, mobileId, false
		)
	end

	if isDocked then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("▶ ドックから引き抜いて個別配置する"),
			0, 4106, mobileId, false
		)
	else
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("◀ ドックへ戻す"),
			0, 4107, mobileId, false
		)
	end

	local scaleSub = {}
	local presets = (CombatHUD and CombatHUD.SCALE_PRESETS) or { 70, 80, 90, 100, 115, 130, 145 }
	for i = 1, #presets do
		local pct = presets[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(scaleSub, {
			str = W(prefix .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = 4200 + pct,
			param = mobileId,
		})
	end
	local scaleMenuLabel = isDocked
		and ("ドック＆枠 表示サイズ (" .. tostring(curPct) .. "%)")
		or  ("HPバー 表示倍率 (" .. tostring(curPct) .. "%)")
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(scaleMenuLabel),
		0, 0, "null", false, scaleSub
	)

	if not MobileHealthBar.windowDisabled[mobileId] then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("NPC / 対象のメニューを開く"),
			0, 4101, mobileId, false
		)
	end

	local rcClose = GetHUDSetting("RightClickCloseBar", true)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((rcClose and "★ " or "    ") .. "引き抜きバーを右クリックで即座に閉じる"),
		0, 4102, mobileId, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("画面外・死亡のHPバーを一括整理"),
		0, 4103, mobileId, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("すべての引き抜きHPバーを閉じる"),
		0, 4104, mobileId, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("このHPバーを閉じる"),
		0, 4105, mobileId, false
	)

	ContextMenu.ActivateLuaContextMenu(MobileHealthBar.OnBarContextMenuSelection)
end

function MobileHealthBar.OnBarContextMenuSelection(returnCode, param)
	local code = tonumber(returnCode) or 0
	local mobileId = tonumber(param) or 0
	if code > 4200 and code <= 4400 then
		local newPct = code - 4200
		if mobileId > 0 and MobileHealthBar.Handled[mobileId] == false then
			if PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) and PetWindow.ApplyScale then
				PetWindow.ApplyScale(newPct, true)
			elseif MobilesOnScreen and MobilesOnScreen.SetDockScaleForMobile then
				MobilesOnScreen.SetDockScaleForMobile(mobileId, newPct)
			end
		else
			MobileHealthBar.SetAllScalePct(newPct)
		end
	elseif code == 4101 then
		if mobileId > 0 then
			if ContextMenu and ContextMenu.RequestServerContextMenu then
				ContextMenu.RequestServerContextMenu(mobileId)
			elseif RequestContextMenu then
				RequestContextMenu(mobileId)
			end
		end
	elseif code == 4102 then
		local cur = GetHUDSetting("RightClickCloseBar", true)
		SetHUDSetting("RightClickCloseBar", not cur)
	elseif code == 4103 then
		MobileHealthBar.CloseAllHealthbars(true)
	elseif code == 4104 then
		MobileHealthBar.CloseAllHealthbars(false)
	elseif code == 4105 then
		if mobileId > 0 then
			MobileHealthBar.CloseWindowByMobileId(mobileId)
		end
	elseif code == 4106 then
		if mobileId > 0 then
			MobileHealthBar.ExtractBar(mobileId, false)
		end
	elseif code == 4107 then
		if mobileId > 0 then
			if IsOwnPetMobile(mobileId) and PetWindow and PetWindow.IsShowing and PetWindow.IsShowing() and PetWindow.RedockPet then
				if PetWindow.RedockPet(mobileId) then
					return
				end
			end
			if MobilesOnScreen and MobilesOnScreen.RedockMobile then
				MobilesOnScreen.RedockMobile(mobileId)
			else
				MobileHealthBar.Handled[mobileId] = false
				MobileHealthBar.UpdateActionButtonVisual(mobileId)
			end
		end
	elseif code == 4110 then
		if Artemis.AnimalLore and Artemis.AnimalLore.RequestAnimalLoreSkill then
			Artemis.AnimalLore.RequestAnimalLoreSkill(mobileId)
		end
	elseif code == 4111 then
		if Artemis.AnimalLore and Artemis.AnimalLore.GetShowPetBarGauge and Artemis.AnimalLore.SetShowPetBarGauge then
			Artemis.AnimalLore.SetShowPetBarGauge(not Artemis.AnimalLore.GetShowPetBarGauge())
		end
	elseif code == 4112 then
		if Artemis.SettingsMenu then
			if not DoesWindowNameExist("SettingsWindow") or not WindowGetShowing("SettingsWindow") then
				Artemis.SettingsMenu.Toggle()
			end
			if Artemis.SettingsMenu.SelectCategory then
				Artemis.SettingsMenu.SelectCategory("PetLore")
			end
		end
	end
end

function MobileHealthBar.OnBarMouseOver(mobileId, wnd)
	if not MobileHealthBar.windowDisabled[mobileId] and ItemProperties and ItemProperties.SetActiveItem then
		MobileHealthBar.mouseOverId = mobileId
		ItemProperties.SetActiveItem({
			windowName = wnd,
			itemId     = mobileId,
			itemType   = WindowData.ItemProperties.TYPE_ITEM,
		})
	end
end

function MobileHealthBar.OnMouseOverEnd()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	MobileHealthBar.mouseOverId = 0
end

function MobileHealthBar.FastTick()
	if MobileHealthBar and MobileHealthBar.hasWindow then
		local curTargetId = MobileHealthBar.GetActiveTargetId()
		if curTargetId ~= MobileHealthBar._lastTargetId then
			local prevId = MobileHealthBar._lastTargetId
			MobileHealthBar._lastTargetId = curTargetId
			if prevId and prevId > 0 and MobileHealthBar.hasWindow[prevId] then
				MobileHealthBar.RefreshTargetHighlight(prevId)
			end
			if curTargetId > 0 and MobileHealthBar.hasWindow[curTargetId] then
				MobileHealthBar.RefreshTargetHighlight(curTargetId)
			end
		end
		for mobId, active in pairs(MobileHealthBar.hasWindow) do
			if active then
				if MobileHealthBar.Handled[mobId] == true and IsOwnPetMobile(mobId) then
					MobileHealthBar.UpdateHealthBarState(mobId)
				end
				MobileHealthBar.UpdateDistance(mobId)
				if MobileHealthBar.TrainFlashing[mobId] then
					MobileHealthBar.UpdatePetTrainingBar(mobId)
				end
			end
		end
	end
end

function MobileHealthBar.Initialize()
	Artemis.SafeCall("HealthBarManager.Init", HealthBarManager.Initialize)
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("MobileHealthBarFast", "fast", MobileHealthBar.FastTick)
	end
end
