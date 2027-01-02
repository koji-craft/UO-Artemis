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
	-- [BUG-342] Avoid colliding with SkillsWindow's Root handler for SkillDynamicData.Event;
	-- SkillsWindow.UpdateSkill() dispatches Magery/Chivalry updates to HealthBarManager.SkillUpdate().
	if (not SkillsWindow or not SkillsWindow.UpdateSkill) and WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData.Event then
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
MobileHealthBar._WindowGen = MobileHealthBar._WindowGen or {}
MobileHealthBar._NextWindowGen = MobileHealthBar._NextWindowGen or 0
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

-- BUG-145 Plan A: Modern Notoriety Outer 1px Frame & Name Text Palette unified with PlayerHUD / TargetWindow
-- [2]=Blue (Innocent), [3]=Green (Friend/Pet), [4]/[5]=Grey (CanAttack/Criminal),
-- [6]=Orange (Enemy), [7]=Red (Murderer), [8]=Yellow (Invulnerable)
MobileHealthBar.NOTO_FRAME_COLORS = {
	[1] = { r = 156, g = 163, b = 175, a = 0.96 }, -- NONE (#9CA3AF)
	[2] = { r = 0,   g = 130, b = 255, a = 1.00 }, -- INNOCENT (Default UI Official Aura Blue #0082FF — BUG-149)
	[3] = { r = 34,  g = 197, b = 94,  a = 1.00 }, -- FRIEND / Pet (#22C55E)
	[4] = { r = 156, g = 163, b = 175, a = 0.98 }, -- CANATTACK (#9CA3AF)
	[5] = { r = 156, g = 163, b = 175, a = 0.98 }, -- CRIMINAL (#9CA3AF)
	[6] = { r = 245, g = 158, b = 11,  a = 1.00 }, -- ENEMY (#F59E0B)
	[7] = { r = 239, g = 68,  b = 68,  a = 1.00 }, -- MURDERER (#EF4444)
	[8] = { r = 250, g = 204, b = 21,  a = 1.00 }, -- INVULNERABLE (#FACC15)
}
MobileHealthBar.NOTO_NAME_COLORS = {
	[1] = { r = 225, g = 225, b = 225 }, -- NONE (#E1E1E1)
	[2] = { r = 128, g = 200, b = 255 }, -- INNOCENT (NameColor.TextColors[2] #80C8FF — BUG-201)
	[3] = { r = 74,  g = 222, b = 128 }, -- FRIEND / Pet (#4ADE80)
	[4] = { r = 216, g = 220, b = 228 }, -- CANATTACK (#D8DCE4)
	[5] = { r = 216, g = 220, b = 228 }, -- CRIMINAL (#D8DCE4)
	[6] = { r = 248, g = 166, b = 68  }, -- ENEMY (Vivid Orange #F8A644 — BUG-201)
	[7] = { r = 255, g = 88,  b = 88  }, -- MURDERER (Vivid Red #FF5858 — BUG-201)
	[8] = { r = 255, g = 236, b = 56  }, -- INVULNERABLE (Vivid Yellow #FFEC38 — BUG-201)
}
MobileHealthBar.HONOR_FRAME_COLOR  = { r = 192, g = 132, b = 252, a = 1.00 } -- Honor (#C084FC)
MobileHealthBar.HONOR_NAME_COLOR   = { r = 233, g = 213, b = 255 }           -- Honor Name (#E9D5FF)
MobileHealthBar.FLAGGED_NAME_COLOR = { r = 255, g = 64,  b = 224 }           -- AttackAll Flagged Highlight

-- Unified HP Bar Palettes (matching PlayerHUD.BAR_PALETTES & TargetWindow)
MobileHealthBar.HP_BAR_PALETTES = {
	NORMAL = {
		border = { r = 62,  g = 22,  b = 26,  a = 1.00 }, -- #3E161A
		track  = { r = 28,  g = 12,  b = 16,  a = 0.98 }, -- #1C0C10
		fill   = { r = 206, g = 36,  b = 46,  a = 1.00 }, -- #CE242E
		gloss  = { r = 255, g = 195, b = 200, a = 0.20 },
		spark  = { r = 255, g = 226, b = 226, a = 0.90 },
	},
	POISON = {
		border = { r = 26,  g = 76,  b = 38,  a = 1.00 }, -- #1A4C26
		track  = { r = 12,  g = 32,  b = 18,  a = 0.98 }, -- #0C2012
		fill   = { r = 44,  g = 178, b = 72,  a = 1.00 }, -- #2CB248
		gloss  = { r = 200, g = 255, b = 210, a = 0.22 },
		spark  = { r = 220, g = 255, b = 225, a = 0.92 },
	},
	CURSED = {
		border = { r = 84,  g = 62,  b = 18,  a = 1.00 }, -- #543E12
		track  = { r = 34,  g = 24,  b = 9,   a = 0.98 }, -- #221809
		fill   = { r = 216, g = 162, b = 24,  a = 1.00 }, -- #D8A218
		gloss  = { r = 255, g = 240, b = 180, a = 0.22 },
		spark  = { r = 255, g = 246, b = 195, a = 0.92 },
	},
	DEAD = {
		border = { r = 42,  g = 22,  b = 26,  a = 0.90 },
		track  = { r = 18,  g = 12,  b = 14,  a = 0.95 },
		fill   = { r = 90,  g = 24,  b = 28,  a = 0.75 },
		gloss  = { r = 180, g = 120, b = 125, a = 0.10 },
		spark  = { r = 200, g = 160, b = 160, a = 0.40 },
	},
	DISABLED = {
		border = { r = 36,  g = 42,  b = 52,  a = 0.85 },
		track  = { r = 16,  g = 20,  b = 28,  a = 0.90 },
		fill   = { r = 64,  g = 70,  b = 78,  a = 0.65 },
		gloss  = { r = 180, g = 190, b = 205, a = 0.10 },
		spark  = { r = 200, g = 210, b = 225, a = 0.40 },
	},
}

-- Fixed Modern Dark Card Palette (Excluded from 7-Theme Light/Dark Presets)
MobileHealthBar.FIXED_STYLE = {
	WindowBG       = { r = 12,  g = 16,  b = 23,  a = 0.93 }, -- #0C1017 unified with TargetWindow / PlayerHUD
	WindowBGTarget = { r = 22,  g = 28,  b = 42,  a = 0.96 }, -- subtle lift when actively targeted
	WindowBorder   = { r = 78,  g = 88,  b = 104, a = 0.96 }, -- #4E5868 fallback
	WindowAccent   = { r = 78,  g = 88,  b = 104, a = 0.00 }, -- hidden (no double top accent line)
	TextPrimary    = { r = 229, g = 231, b = 235 },
	TextSecondary  = { r = 203, g = 213, b = 225 },
	ActionBtnBG    = { r = 20,  g = 28,  b = 41,  a = 0.94 }, -- #141C29 subtle dark slate
	ActionBtnBdr   = { r = 58,  g = 71,  b = 92,  a = 0.92 }, -- #3A475C subtle border
	ActionHoverBG  = { r = 34,  g = 58,  b = 92,  a = 0.96 }, -- blue-slate hover for [▶]
	ActionHoverBdr = { r = 96,  g = 165, b = 250, a = 1.00 },
	CloseHoverBG   = { r = 128, g = 28,  b = 38,  a = 0.96 }, -- crimson hover for [X]
	CloseHoverBdr  = { r = 248, g = 113, b = 113, a = 1.00 },
	CloseText      = { r = 159, g = 176, b = 200 },           -- #9FB0C8 understated text
	GaugeBG        = { r = 28,  g = 12,  b = 16,  a = 0.98 }, -- #1C0C10
	GaugeBorder    = { r = 62,  g = 22,  b = 26,  a = 1.00 }, -- #3E161A
	HPNormal       = { r = 206, g = 36,  b = 46,  a = 1.00 }, -- #CE242E
	HPPoison       = { r = 44,  g = 178, b = 72,  a = 1.00 }, -- #2CB248
	HPCursed       = { r = 216, g = 162, b = 24,  a = 1.00 }, -- #D8A218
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

-- [BUG-052] Bring the entire host dock (header + all docked sibling bars) to the front as one unified Z-order group
function MobileHealthBar.BringHostDockToFront(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or MobileHealthBar.Handled[mobileId] ~= false then
		return
	end
	if PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) and PetWindow.BringDockGroupToFront then
		PetWindow.BringDockGroupToFront()
		return
	end
	if MobilesOnScreen and MobilesOnScreen.BringDockForMobileToFront then
		MobilesOnScreen.BringDockForMobileToFront(mobileId)
	end
end

function MobileHealthBar.OnQuickSpellCast(mobileId, btnIndex)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or MobileHealthBar.windowDisabled[mobileId] then
		return
	end
	MobileHealthBar.BringHostDockToFront(mobileId)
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

function MobileHealthBar.OnQuickSpellMouseOver(wnd, btnIndex, mobileId)
	local mid = tonumber(mobileId) or 0
	if mid > 0 and not MobileHealthBar.windowDisabled[mid] then
		MobileHealthBar.mouseOverId = mid
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Show then
			Artemis.MobileArrow.Show(mid, "mhb")
		end
	end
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

MobileHealthBar._DestroyedAt = MobileHealthBar._DestroyedAt or {}

function MobileHealthBar.HasWindow(mobileId)
	return MobileHealthBar.hasWindow[mobileId] == true
		and DoesWindowNameExist(MobileHealthBar.GetWindowName(mobileId))
end

-- [BUG-635] Purge ghost state (hasWindow/Handled set while real C++ window no longer exists).
-- Preserves PetWindow._UserExtractedPets & _ExtractedPetPos so extracted pets self-heal in place.
function MobileHealthBar.PurgeOrphanState(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if DoesWindowNameExist(windowName) then
		return false
	end
	if MobileHealthBar.hasWindow[mobileId] ~= nil
		or MobileHealthBar.Handled[mobileId] ~= nil
		or (MobileHealthBar._WindowGen and MobileHealthBar._WindowGen[mobileId] ~= nil)
	then
		if MobileHealthBar._StatusCache then
			MobileHealthBar._StatusCache[mobileId] = nil
		end
		if MobileHealthBar._PetInvisibleSince then
			MobileHealthBar._PetInvisibleSince[mobileId] = nil
		end
		MobileHealthBar.UnregisterHealthBar(windowName, mobileId)
		return true
	end
	return false
end

function MobileHealthBar.SaveExtractedPetPos(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not PetWindow or MobileHealthBar.Handled[mobileId] ~= true then
		return
	end
	if not IsOwnPetMobile(mobileId) then
		return
	end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) or not WindowGetScreenPosition then
		return
	end
	local sx, sy = WindowGetScreenPosition(windowName)
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	if sx and sy then
		local ux = math.floor((sx / baseScale) + 0.5)
		local uy = math.floor((sy / baseScale) + 0.5)
		if ux >= 0 and uy >= 0 and ux < 3000 and uy < 2000 then
			PetWindow._ExtractedPetPos = PetWindow._ExtractedPetPos or {}
			PetWindow._ExtractedPetPos[mobileId] = { x = ux, y = uy }
		end
	end
end

function MobileHealthBar.RestoreExtractedPetBar(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	local destroyedAt = MobileHealthBar._DestroyedAt and MobileHealthBar._DestroyedAt[mobileId]
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if destroyedAt and (nowT - destroyedAt) < 0.05 and DoesWindowNameExist(windowName) then
		if PetWindow then PetWindow._needSync = true end
		return false
	end
	MobileHealthBar.PurgeOrphanState(mobileId)
	MobileHealthBar.CreateHealthBar(mobileId, "pinned")
	return MobileHealthBar.HasWindow(mobileId)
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
			and "元のドックへ戻す（対象外・範囲外は閉じる）"
			or  "バーの左ドラッグまたはクリックで個別配置"
	end
	-- [BUG-635] Defensive check: ensure red [X] icon never lingers when switched back to docked "▶"
	if not isExtracted then
		if btnMeta and btnMeta.isCloseIconBtn then
			btnMeta.isCloseIconBtn = false
		end
		if not (btnMeta and btnMeta.hasInlineIcon) and DoesWindowNameExist(btnName .. "Icon") then
			WindowSetShowing(btnName .. "Icon", false)
		end
		if DoesWindowNameExist(btnName .. "Label") then
			WindowSetShowing(btnName .. "Label", true)
		end
	end
end

function MobileHealthBar.ExtractBar(mobileId, startDragAtCursor, grabOffX, grabOffY)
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
	if SnapUtils and SnapUtils.SnappableWindows then
		if MobileHealthBar.Handled[mobileId] == true then
			SnapUtils.SnappableWindows[windowName] = true
		else
			SnapUtils.SnappableWindows[windowName] = nil
		end
	end
	if (PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId)) or IsOwnPetMobile(mobileId) then
		if PetWindow then
			PetWindow._UserExtractedPets = PetWindow._UserExtractedPets or {}
			PetWindow._UserExtractedPets[mobileId] = true
		end
	end
	if PetWindow and PetWindow.RemoveFromDock then
		PetWindow.RemoveFromDock(mobileId)
	end
	if PetWindow and PetWindow.UpdateAnchors then
		PetWindow.UpdateAnchors()
	end
	if MobilesOnScreen and MobilesOnScreen.MarkPriorityMobile then
		MobilesOnScreen.MarkPriorityMobile(mobileId, 30)
	end
	if MobilesOnScreen and MobilesOnScreen.RemoveFromDockLists then
		MobilesOnScreen.RemoveFromDockLists(mobileId, false)
	end
	if MobilesOnScreen and MobilesOnScreen.HandleAnchors then
		MobilesOnScreen.HandleAnchors()
	end

	MobileHealthBar.UpdateActionButtonVisual(mobileId)
	-- [BUG-052] Extracted standalone bar becomes popable and rises to top of DEFAULT layer
	if WindowSetPopable then
		pcall(WindowSetPopable, windowName, true)
	end
	if Artemis and Artemis.UI and Artemis.UI.RaiseWindowInDefaultLayer then
		Artemis.UI.RaiseWindowInDefaultLayer(windowName)
	end
	WindowSetShowing(windowName, true)

	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	WindowClearAnchors(windowName)
	if startDragAtCursor and SystemData and SystemData.MousePosition then
		local offX = tonumber(grabOffX) or (MobileHealthBar.BAR_WIDTH - 14)
		local offY = tonumber(grabOffY) or 10
		local mx = math.max(10, (SystemData.MousePosition.x / baseScale) - offX)
		local my = math.max(10, (SystemData.MousePosition.y / baseScale) - offY)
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
	MobileHealthBar.UpdateName(mobileId)
end

-- [BUG-633] Unified close/redock for extracted bars ([X] button & right-click close):
-- Immediately returns active pets to PetWindow and matching visible mobiles/bosses to MobilesOnScreen
-- without 15s banishment; closes only when out-of-range, dead, non-matching, or docks are hidden.
function MobileHealthBar.CloseOrRedockExtractedBar(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if mobileId == playerId then
		return MobileHealthBar.CloseWindowByMobileId(mobileId, true)
	end
	if IsOwnPetMobile(mobileId) then
		local mountedId = (PetWindow and PetWindow.GetMountedMobileId and PetWindow.GetMountedMobileId())
			or (WindowData and tonumber(WindowData.MountedObjId)) or 0
		if mountedId ~= mobileId then
			if PetWindow and PetWindow.IsShowing and PetWindow.IsShowing() and PetWindow.RedockPet then
				if PetWindow.RedockPet(mobileId) then
					return true
				end
			elseif GetHUDSetting("ShowMobilesOnScreen", true) and MobilesOnScreen and MobilesOnScreen.RedockMobile then
				if not MobilesOnScreen.CanRedockMobile or MobilesOnScreen.CanRedockMobile(mobileId) then
					MobilesOnScreen.RedockMobile(mobileId)
					return true
				end
			end
		end
	elseif GetHUDSetting("ShowMobilesOnScreen", true) and MobilesOnScreen and MobilesOnScreen.CanRedockMobile and MobilesOnScreen.RedockMobile then
		if MobilesOnScreen.CanRedockMobile(mobileId) then
			MobilesOnScreen.RedockMobile(mobileId)
			return true
		end
	end
	return MobileHealthBar.CloseWindowByMobileId(mobileId, true)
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
	-- Currently extracted -> [X] immediately redocks (or closes if out-of-range/non-dockable)
	MobileHealthBar.CloseOrRedockExtractedBar(mobileId)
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

	-- [BUG-635] Purge any stale ghost flags before recreating if real C++ window is missing
	if not DoesWindowNameExist(windowName) and (MobileHealthBar.hasWindow[mobileId] or MobileHealthBar.Handled[mobileId] ~= nil) then
		MobileHealthBar.PurgeOrphanState(mobileId)
	end

	if not DoesWindowNameExist(windowName) then
		-- [BUG-648] Always clear stale _StatusCache before creating a new bar window (prevents 100% red bar stick)
		if MobileHealthBar._StatusCache then
			MobileHealthBar._StatusCache[mobileId] = nil
		end
		local barGen = nil
		UI.CreateWindow({
			name      = windowName,
			width     = MobileHealthBar.BAR_WIDTH,
			height    = MobileHealthBar.BAR_HEIGHT,
			point     = "topleft",
			x         = 200,
			y         = 200,
			visible   = not isDockMode, -- BUG-428: Keep docked bars hidden until HandleAnchors/PetWindow anchors them
			movable   = false,
			popable   = not isDockMode,
			savePos   = false,
			bg        = style.WindowBG,
			border    = style.WindowBorder,
			accent    = style.WindowAccent,
			onShutdown = function()
				if barGen and MobileHealthBar._WindowGen and MobileHealthBar._WindowGen[mobileId] == barGen then
					MobileHealthBar.UnregisterHealthBar(windowName, mobileId)
				end
			end,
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
			isScaleLocked = function()
				if MobileHealthBar.Handled[mobileId] == false then
					if PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) and PetWindow.Locked == true then
						return true
					end
					-- [BUG-636] Respect MobilesOnScreen dock.locked when Ctrl+Wheeling on a docked target bar
					if MobilesOnScreen and MobilesOnScreen.GetDockForMobile then
						local hostDock = MobilesOnScreen.GetDockForMobile(mobileId)
						if hostDock and hostDock.locked == true then
							return true
						end
					end
				end
				return false
			end,
			onCtrlWheel = function(_, delta)
				local steps = { 65, 70, 80, 90, 100, 110, 120, 130, 140, 150 }
				if MobileHealthBar.Handled[mobileId] == false then
					if PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) and PetWindow.ApplyScale then
						local nextPct = UI.StepChoiceValue(PetWindow.GetScalePct and PetWindow.GetScalePct() or 100, steps, delta)
						if nextPct then PetWindow.ApplyScale(nextPct, true) end
						return
					elseif MobilesOnScreen and MobilesOnScreen.SetDockScaleForMobile then
						local curPct = MobileHealthBar.GetEffectiveScalePctForMobile(mobileId)
						local nextPct = UI.StepChoiceValue(curPct, steps, delta)
						if nextPct then MobilesOnScreen.SetDockScaleForMobile(mobileId, nextPct) end
						return
					end
				end
				local nextPct = UI.StepChoiceValue(MobileHealthBar.GetScalePct(), steps, delta)
				if nextPct then
					MobileHealthBar.SetAllScalePct(nextPct)
				end
			end,
		})

		WindowSetId(windowName, mobileId)

		-- BUG-145 Plan A: Crisp 1px NameColor outer border + #0C1017 dark card (no 2px double top accent line)
		if DoesWindowNameExist(windowName .. "BG") then
			WindowClearAnchors(windowName .. "BG")
			WindowAddAnchor(windowName .. "BG", "topleft", windowName, "topleft", 1, 1)
			WindowAddAnchor(windowName .. "BG", "bottomright", windowName, "bottomright", -1, -1)
		end
		if DoesWindowNameExist(windowName .. "BGStripe") then
			WindowSetShowing(windowName .. "BGStripe", false)
		end
		if DoesWindowNameExist(windowName .. "Accent") then
			WindowSetShowing(windowName .. "Accent", false)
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
				noStripe    = true,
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
					MobileHealthBar.OnQuickSpellMouseOver(qBtnName, bIdx, mobileId)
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

		-- Top-Right Subtle Dark Extract [▶] / Close [X] Button (x=161, y=3, w=16, h=15)
		UI.CreateButton(windowName, windowName .. "CloseBtn", {
			text        = isDockMode and "▶" or "X",
			x           = MobileHealthBar.BAR_WIDTH - 19,
			y           = 3,
			width       = 16,
			height      = 15,
			style       = "ghost",
			noStripe    = true,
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
			onHover     = function()
				if not MobileHealthBar.windowDisabled[mobileId] then
					MobileHealthBar.mouseOverId = mobileId
					if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Show then
						Artemis.MobileArrow.Show(mobileId, "mhb")
					end
				end
			end,
			onHoverEnd  = function()
				MobileHealthBar.OnMouseOverEnd()
			end,
		})

		-- Center-Bottom Modern Gloss + Spark HP Bar (x=20, y=20, w=136, h=14)
		local hpGaugeName = windowName .. "HPGauge"
		UI.CreateGauge(windowName, hpGaugeName, {
			x         = 20,
			y         = 20,
			width     = 136,
			height    = 14,
			bg        = style.GaugeBG,
			border    = style.GaugeBorder,
			fillColor = style.HPNormal,
			fontScale = 0.68,
		})
		-- Top 44% gloss highlight strip + 2px right-edge leading spark (both DEFAULT layer, below OVERLAY HPPercentLabel)
		local glossName = hpGaugeName .. "Gloss"
		if not DoesWindowNameExist(glossName) then
			CreateWindowFromTemplate(glossName, "ArtemisOverlayRectTemplate", hpGaugeName)
			if DoesWindowNameExist(glossName) then
				WindowSetLayer(glossName, Window.Layers.DEFAULT)
				WindowSetHandleInput(glossName, false)
				WindowClearAnchors(glossName)
				WindowAddAnchor(glossName, "topleft", hpGaugeName .. "Fill", "topleft", 0, 0)
				WindowAddAnchor(glossName, "topright", hpGaugeName .. "Fill", "topright", 0, 0)
				WindowSetDimensions(glossName, 134, 5)
				WindowSetTintColor(glossName, 255, 195, 200)
				WindowSetAlpha(glossName, 0.20)
			end
		end
		local sparkName = hpGaugeName .. "Spark"
		if not DoesWindowNameExist(sparkName) then
			CreateWindowFromTemplate(sparkName, "ArtemisOverlayRectTemplate", hpGaugeName)
			if DoesWindowNameExist(sparkName) then
				WindowSetLayer(sparkName, Window.Layers.DEFAULT)
				WindowSetHandleInput(sparkName, false)
				WindowClearAnchors(sparkName)
				WindowAddAnchor(sparkName, "topright", hpGaugeName .. "Fill", "topright", 0, 0)
				WindowSetDimensions(sparkName, 2, 12)
				WindowSetTintColor(sparkName, 255, 226, 226)
				WindowSetAlpha(sparkName, 0.90)
				WindowSetShowing(sparkName, false)
			end
		end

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

		-- [BUG-635] Never mark hasWindow/Handled=true if C++ failed to create the real window
		if not DoesWindowNameExist(windowName) then
			return
		end
		MobileHealthBar.RegisterHealthBar(windowName, mobileId)
		barGen = MobileHealthBar._WindowGen and MobileHealthBar._WindowGen[mobileId] or nil
	end

	if not DoesWindowNameExist(windowName) then
		return
	end

	if isDockMode then
		if MobileHealthBar.Handled[mobileId] == nil then
			MobileHealthBar.Handled[mobileId] = false
		end
		if MobileHealthBar.Handled[mobileId] == false and SnapUtils and SnapUtils.SnappableWindows then
			SnapUtils.SnappableWindows[windowName] = nil
		end
	else
		local wasDocked = (MobileHealthBar.Handled[mobileId] == false)
		MobileHealthBar.Handled[mobileId] = true
		-- [BUG-635] Record direct 3D-world pet bar extraction so mount/dismount preserves extracted state
		if IsOwnPetMobile(mobileId) and PetWindow then
			PetWindow._UserExtractedPets = PetWindow._UserExtractedPets or {}
			PetWindow._UserExtractedPets[mobileId] = true
		end
		if SnapUtils and SnapUtils.SnappableWindows then
			SnapUtils.SnappableWindows[windowName] = true
		end
		if MobilesOnScreen and MobilesOnScreen.RemoveFromDockLists then
			MobilesOnScreen.RemoveFromDockLists(mobileId, false)
		end
		if wasDocked and MobilesOnScreen and MobilesOnScreen.HandleAnchors then
			MobilesOnScreen.HandleAnchors()
		end
		WindowSetShowing(windowName, true)

		local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		WindowClearAnchors(windowName)
		local savedPetPos = isPinnedNoDrag and PetWindow and PetWindow._ExtractedPetPos and PetWindow._ExtractedPetPos[mobileId]
		if savedPetPos and savedPetPos.x and savedPetPos.y then
			WindowAddAnchor(windowName, "topleft", "Root", "topleft", math.max(10, savedPetPos.x), math.max(10, savedPetPos.y))
		elseif SystemData and SystemData.MousePosition then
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

	-- [BUG-052] Ensure popable matches current docked vs extracted state (covers reused windows too)
	if WindowSetPopable and DoesWindowNameExist(windowName) then
		pcall(WindowSetPopable, windowName, MobileHealthBar.Handled[mobileId] == true)
	end
	if MobileHealthBar.Handled[mobileId] == true then
		if DoesWindowNameExist(windowName) and not WindowGetShowing(windowName) then
			WindowSetShowing(windowName, true)
		end
		if Artemis and Artemis.UI and Artemis.UI.RaiseWindowInDefaultLayer then
			Artemis.UI.RaiseWindowInDefaultLayer(windowName)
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
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] == nil
		and Artemis and Artemis.DataStore and Artemis.DataStore.EnsureMobileNamePopulated then
		Artemis.DataStore.EnsureMobileNamePopulated(mobileId)
	end
	pcall(RegisterWindowData, WindowData.HealthBarColor.Type, mobileId)

	MobileHealthBar.hasWindow[mobileId] = true
	MobileHealthBar._NextWindowGen = (MobileHealthBar._NextWindowGen or 0) + 1
	MobileHealthBar._WindowGen[mobileId] = MobileHealthBar._NextWindowGen
	if MobileHealthBar._StatusCache then
		MobileHealthBar._StatusCache[mobileId] = nil
	end
	MobileHealthBar.windowDisabled[mobileId] = false
	MobileHealthBar.CreateTime[mobileId] = (Interface and Interface.TimeSinceLogin) or 0
	MobileHealthBar.RegisterTime[mobileId] = MobileHealthBar.CreateTime[mobileId]

	if SnapUtils and SnapUtils.SnappableWindows then
		if MobileHealthBar.Handled[mobileId] == true then
			SnapUtils.SnappableWindows[windowName] = true
		else
			SnapUtils.SnappableWindows[windowName] = nil
		end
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

	MobileHealthBar.hasWindow[mobileId] = nil
	MobileHealthBar._WindowGen[mobileId] = nil
	if MobileHealthBar._StatusCache then
		MobileHealthBar._StatusCache[mobileId] = nil
	end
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
	if MobileHealthBar._ZeroMaxSince then
		MobileHealthBar._ZeroMaxSince[mobileId] = nil
	end
	if MobileHealthBar._DamageWatch then
		MobileHealthBar._DamageWatch[mobileId] = nil
	end

	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	local targetId = (TargetWindow and TargetWindow.TargetId) or 0
	local isParty = (PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobileId)) or false
	local isOwnPet = IsOwnPetMobile(mobileId)

	if playerId ~= mobileId and targetId ~= mobileId and not isParty then
		local needStatus = (OverheadText and OverheadText.NeedsMobileStatus and OverheadText.NeedsMobileStatus(mobileId)) or false
		local needName   = (OverheadText and OverheadText.ActiveIdList and OverheadText.ActiveIdList[mobileId]) or DoesWindowNameExist("OverheadTextWindow_" .. tostring(mobileId))
		if not needStatus then
			if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileStatusToGC then
				Artemis.DataStore.HandOffMobileStatusToGC(mobileId, true)
			else
				pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mobileId)
			end
			-- [BUG-641] Protect HealthBarColor while still needed by own pet / live subscribers
			if not isOwnPet then
				pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, mobileId)
			end
		end
		if not needName then
			if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileNameToGC then
				Artemis.DataStore.HandOffMobileNameToGC(mobileId, true)
			else
				pcall(UnregisterWindowData, WindowData.MobileName.Type, mobileId)
			end
		end
	end

	if windowName and windowName ~= "" and SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[windowName] = nil
	end
	if windowName and windowName ~= "" and Artemis.UI then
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
		if Artemis.UI._LabelColorKey then
			Artemis.UI._LabelColorKey[windowName .. "Name"] = nil
			Artemis.UI._LabelColorKey[windowName .. "HPPercentLabel"] = nil
			Artemis.UI._LabelColorKey[windowName .. "TrainLabel"] = nil
		end
		if Artemis.UI.Gauges then
			Artemis.UI.Gauges[windowName .. "HPGauge"] = nil
			Artemis.UI.Gauges[windowName .. "TrainGauge"] = nil
		end
		-- BUG-577 (ML-05): Sweep any remaining label color cache / UI records belonging to this healthbar
		if Artemis.UI.CleanupWindowRecords then
			pcall(Artemis.UI.CleanupWindowRecords, windowName)
		end
	end
	if MobileHealthBar._extractedOnMouseDown == mobileId then
		MobileHealthBar._extractedOnMouseDown = nil
	end
	if MobileHealthBar.mouseOverId == mobileId then
		MobileHealthBar.OnMouseOverEnd()
	end
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
		Artemis.MobileArrow.Hide(mobileId, "mhb", true)
	end
end

function MobileHealthBar.CloseWindowByMobileId(mobileId, skipIgnore, skipReanchor, tempHide15s)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	if MobileHealthBar._PendingDockDrag and MobileHealthBar._PendingDockDrag.mobileId == mobileId then
		MobileHealthBar.CancelPendingDockDrag()
	end
	if MobileHealthBar._ActiveDragExtractedId == mobileId then
		MobileHealthBar.OnGlobalDragMouseUp()
	end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if PetWindow and PetWindow._UserExtractedPets then
		PetWindow._UserExtractedPets[mobileId] = nil
	end
	if MobileHealthBar._PetInvisibleSince then
		MobileHealthBar._PetInvisibleSince[mobileId] = nil
	end
	if PetWindow and PetWindow.RemoveFromDock then
		PetWindow.RemoveFromDock(mobileId)
	end
	-- [BUG-633] Abolish automatic 15s dock banishment on normal close; only set ExplicitlyClosed when explicitly requested via menu (tempHide15s == true)
	if MobilesOnScreen and MobilesOnScreen.RemoveFromDockLists then
		MobilesOnScreen.RemoveFromDockLists(mobileId, tempHide15s == true)
	end
	if MobileHealthBar._StatusCache then
		MobileHealthBar._StatusCache[mobileId] = nil
	end
	MobileHealthBar.UnregisterHealthBar(windowName, mobileId)
	if DoesWindowNameExist(windowName) then
		MobileHealthBar._DestroyedAt = MobileHealthBar._DestroyedAt or {}
		MobileHealthBar._DestroyedAt[mobileId] = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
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
					local TF = Artemis and Artemis.TargetFilter
					local isDead
					if TF and TF.IsMobileTrulyDead then
						isDead = TF.IsMobileTrulyDead(mobId, mData)
					else
						isDead = (mData and mData.IsDead == true) or false
					end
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
	local rawNoto = nil
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].Notoriety ~= nil then
		rawNoto = (tonumber(WindowData.MobileName[mobileId].Notoriety) or 0) + 1
	elseif WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].Notoriety ~= nil then
		rawNoto = (tonumber(WindowData.MobileStatus[mobileId].Notoriety) or 0) + 1
	end
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	local isDead = ms and (ms.IsDead == true or ((tonumber(ms.MaxHealth) or 0) > 0 and (tonumber(ms.CurrentHealth) or 0) <= 0))
	local invulIdx = (NameColor and NameColor.Notoriety and NameColor.Notoriety.INVULNERABLE) or 8
	if rawNoto == invulIdx and not (isDead and IsOwnPetMobile(mobileId)) then
		return rawNoto
	end
	if IsOwnPetMobile(mobileId) and PetWindow and PetWindow.GetPlayerNotorietyIndex then
		return PetWindow.GetPlayerNotorietyIndex()
	end
	return rawNoto or 1
end

function MobileHealthBar.ResolveNameTextColor(mobileId, notoIdx)
	if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.IsMobileFlagged and Artemis.SmartTarget.IsMobileFlagged(mobileId) then
		return MobileHealthBar.FLAGGED_NAME_COLOR
	end
	if Interface and Interface.CurrentHonor == mobileId then
		return MobileHealthBar.HONOR_NAME_COLOR
	end
	return MobileHealthBar.NOTO_NAME_COLORS[notoIdx] or MobileHealthBar.NOTO_NAME_COLORS[1]
end

-- BUG-201 / BUG-057: Force UOSA C++ TextRenderer glyph vertex cache rebuild on label color change
local function ApplyLabelColorForced(lblName, r, g, b, forceRebuild)
	if not lblName or not DoesWindowNameExist(lblName) then return end
	local cr = tonumber(r) or 225
	local cg = tonumber(g) or 225
	local cb = tonumber(b) or 225
	if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
		Artemis.UI.ForceLabelColor(lblName, cr, cg, cb, forceRebuild == true)
		return
	end
	local nudgeR = (cr < 255) and (cr + 1) or (cr - 1)
	LabelSetTextColor(lblName, nudgeR, cg, cb)
	LabelSetTextColor(lblName, cr, cg, cb)
	if LabelGetText and LabelSetText then
		local curW = LabelGetText(lblName)
		if curW and curW ~= L"" then
			LabelSetText(lblName, L"")
			LabelSetText(lblName, curW)
		end
	end
end

function MobileHealthBar.RefreshNameColor(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) or not DoesWindowNameExist(windowName .. "Name") then return end
	local notoIdx = MobileHealthBar.GetNotorietyIndex(mobileId)
	local textCol = MobileHealthBar.ResolveNameTextColor(mobileId, notoIdx)
	ApplyLabelColorForced(windowName .. "Name", textCol.r, textCol.g, textCol.b, true)
end

function MobileHealthBar.UpdateName(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) then return end

	local notoIdx = MobileHealthBar.GetNotorietyIndex(mobileId)
	local textCol = MobileHealthBar.ResolveNameTextColor(mobileId, notoIdx)
	local nameLbl = windowName .. "Name"
	local hasNameLbl = DoesWindowNameExist(nameLbl)

	-- BUG-201: Set default text color BEFORE FitTextToLabel/LabelSetText so newly generated glyphs use the target color
	if hasNameLbl then
		LabelSetTextColor(nameLbl, textCol.r, textCol.g, textCol.b)
	end

	local mobNameW = nil
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].MobName then
		mobNameW = WindowData.MobileName[mobileId].MobName
	elseif WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].MobName then
		mobNameW = WindowData.MobileStatus[mobileId].MobName
	end

	local isPet = IsOwnPetMobile(mobileId)
		or (PetWindow and PetWindow.IsActivePet and PetWindow.IsActivePet[mobileId] == true)
		or (PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) == true)
		or (Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.IsPetMobile and Artemis.MonsterNameReplacer.IsPetMobile(mobileId, nil, false) == true)
	local mnrScope = (MobileHealthBar.Handled[mobileId] == false) and "dock" or "healthbar"
	if mobNameW and wstring.len(mobNameW) > 0 then
		if Artemis and Artemis.ResolvePlayerStreamerAlias then
			mobNameW = Artemis.ResolvePlayerStreamerAlias(mobNameW, mobileId)
		end
		if not isPet and Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.Resolve then
			mobNameW = Artemis.MonsterNameReplacer.Resolve(mobNameW, mobileId, mnrScope, false)
		end
		if WindowUtils and WindowUtils.FitTextToLabel then
			WindowUtils.FitTextToLabel(nameLbl, mobNameW)
		else
			LabelSetText(nameLbl, mobNameW)
		end
	elseif ItemProperties and ItemProperties.GetObjectProperties then
		local propName = ItemProperties.GetObjectProperties(mobileId, 1, "MobileHealthBar.UpdateName")
		if propName and propName ~= "" then
			local wProp = (type(propName) == "wstring") and propName or Artemis.W(tostring(propName))
			if Artemis and Artemis.ResolvePlayerStreamerAlias then
				wProp = Artemis.ResolvePlayerStreamerAlias(wProp, mobileId)
			end
			if not isPet and Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.Resolve then
				wProp = Artemis.MonsterNameReplacer.Resolve(wProp, mobileId, mnrScope, false)
			end
			if WindowUtils and WindowUtils.FitTextToLabel then
				WindowUtils.FitTextToLabel(nameLbl, wProp)
			else
				LabelSetText(nameLbl, wProp)
			end
		end
	end

	-- BUG-201: Guarantee glyph vertex color rebuild even if FitTextToLabel early-returned on identical text
	if hasNameLbl then
		ApplyLabelColorForced(nameLbl, textCol.r, textCol.g, textCol.b, true)
	end

	-- Hide 3 Quick-Cast Buttons on Invulnerable NPCs/decorative pets (Default UI behavior; keep visible on normal own pets)
	local invulNoto = (NameColor and NameColor.Notoriety and NameColor.Notoriety.INVULNERABLE) or 8
	local showQuickBtns = (notoIdx ~= invulNoto)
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
	local notoChanged = (MobileHealthBar.LastNoto[mobileId] ~= notoIdx)
	MobileHealthBar.LastNoto[mobileId] = notoIdx
	local frameCol = MobileHealthBar.ResolveNotoFrameColor(mobileId, notoIdx)
	local isCurrentTarget = (mobileId > 0 and MobileHealthBar.GetActiveTargetId() == mobileId)
	local style = MobileHealthBar.FIXED_STYLE

	-- BUG-145 Plan A: Unified #0C1017 modern dark card background (subtle slate lift when actively targeted)
	Artemis.UI.ApplyStyle(windowName .. "BG", isCurrentTarget and style.WindowBGTarget or style.WindowBG)

	-- Always keep the crisp 1px outer border in the mobile's modern Notoriety color (or Honor purple)
	Artemis.UI.ApplyStyle(windowName .. "Border", frameCol)

	-- BUG-201: Keep name text color in sync whenever notoriety changed before UpdateStatus runs
	if notoChanged and DoesWindowNameExist(windowName .. "Name") then
		local textCol = MobileHealthBar.ResolveNameTextColor(mobileId, notoIdx)
		ApplyLabelColorForced(windowName .. "Name", textCol.r, textCol.g, textCol.b, true)
	end

	-- Keep legacy 2px double top accent line hidden for clean 1px TargetWindow parity
	if DoesWindowNameExist(windowName .. "Accent") then
		WindowSetShowing(windowName .. "Accent", false)
	end
end

function MobileHealthBar.ResolveBarPalette(mobileId, curHealth, maxHealth, notoIdx, isDisabled, isDead)
	local P = MobileHealthBar.HP_BAR_PALETTES
	if isDisabled then
		return P.DISABLED, "DISABLED"
	elseif isDead then
		return P.DEAD, "DEAD"
	end
	local visualState = 0
	if Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileVisualState then
		visualState = Artemis.DataStore.GetMobileVisualState(mobileId)
	elseif WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[mobileId] then
		visualState = tonumber(WindowData.HealthBarColor[mobileId].VisualStateId) or 0
	end
	local invulNoto = (NameColor and NameColor.Notoriety and NameColor.Notoriety.INVULNERABLE) or 8
	local isInvul = (notoIdx == invulNoto)
	if visualState == 1 then
		return P.POISON, "POISON"
	elseif visualState == 2 or isInvul then
		return P.CURSED, isInvul and "INVUL" or "MORTAL"
	end
	return P.NORMAL, "HP"
end

function MobileHealthBar.ResolveBarColorAndTag(mobileId, curHealth, maxHealth, notoIdx)
	local pal, tag = MobileHealthBar.ResolveBarPalette(mobileId, curHealth, maxHealth, notoIdx, false, false)
	return pal.fill, tag
end

-- [BUG-643] Persistent dead-state memory for own pets (never cleared by {0/0, IsDead=false} placeholders;
-- cleared ONLY upon explicit alive/resurrected proof: MaxHealth > 0 and CurrentHealth > 0 and IsDead ~= true)
MobileHealthBar._KnownDeadPet = MobileHealthBar._KnownDeadPet or {}

function MobileHealthBar.IsKnownDeadPet(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	if MobileHealthBar._KnownDeadPet[mobileId] == true then return true end
	if PetWindow and PetWindow._PetDeadState and PetWindow._PetDeadState[mobileId] == true then return true end
	return false
end

local function SyncKnownDeadPetState(mobileId, mData, isDead)
	if not IsOwnPetMobile(mobileId) then return isDead end
	local maxH = (mData and tonumber(mData.MaxHealth)) or 0
	local curH = (mData and tonumber(mData.CurrentHealth)) or 0
	if isDead == true or (maxH > 0 and curH <= 0) then
		MobileHealthBar._KnownDeadPet[mobileId] = true
		if PetWindow and PetWindow._PetDeadState then
			PetWindow._PetDeadState[mobileId] = true
		end
		return true
	elseif maxH > 0 and curH > 0 and (not mData or mData.IsDead ~= true) then
		MobileHealthBar._KnownDeadPet[mobileId] = nil
		if PetWindow and PetWindow._PetDeadState then
			PetWindow._PetDeadState[mobileId] = false
		end
		return false
	elseif maxH <= 0 and MobileHealthBar.IsKnownDeadPet(mobileId) then
		return true
	end
	return isDead
end

local function IsMobileConfirmedDead(mobileId, mData)
	if MobileHealthBar.IsKnownDeadPet(mobileId) then
		return true
	end
	local ms = mData or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId])
	if type(ms) == "table" then
		if ms.IsDead == true then return true end
		local maxH = tonumber(ms.MaxHealth) or 0
		local curH = tonumber(ms.CurrentHealth) or 0
		if maxH > 0 and curH <= 0 then return true end
	end
	return false
end

function MobileHealthBar.UpdateStatus(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) then return end

	if not MobileHealthBar._InUpdateStatus then
		MobileHealthBar._InUpdateStatus = true
		MobileHealthBar.UpdateHealthBarState(mobileId)
		MobileHealthBar._InUpdateStatus = false
	end
	if not MobileHealthBar.hasWindow[mobileId] or not DoesWindowNameExist(windowName) then
		return
	end

	local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	local curHealth = (mData and tonumber(mData.CurrentHealth)) or 0
	local maxHealth = (mData and tonumber(mData.MaxHealth)) or 0
	local TF = Artemis and Artemis.TargetFilter
	local isDead
	if TF and TF.IsMobileTrulyDead then
		isDead = TF.IsMobileTrulyDead(mobileId, mData)
	else
		isDead = (mData and mData.IsDead == true) or false
	end
	-- [BUG-643] Synchronize persistent dead-pet memory & block 0/0 placeholder from rendering fake 100% red bar
	isDead = SyncKnownDeadPetState(mobileId, mData, isDead)
	local notoIdx = MobileHealthBar.GetNotorietyIndex(mobileId)
	if MobileHealthBar.LastNoto[mobileId] ~= notoIdx then
		local textCol = MobileHealthBar.ResolveNameTextColor(mobileId, notoIdx)
		if DoesWindowNameExist(windowName .. "Name") then
			ApplyLabelColorForced(windowName .. "Name", textCol.r, textCol.g, textCol.b, true)
		end
		MobileHealthBar.RefreshTargetHighlight(mobileId)
	end

	-- [BUG-634] Never let AutoCloseDeadBars destroy a user-extracted / currently mounted pet bar while mounted (IsMobile==false)
	local isMountedOrExtractedPet = (PetWindow and PetWindow._UserExtractedPets and PetWindow._UserExtractedPets[mobileId] == true)
		or (WindowData and tonumber(WindowData.MountedObjId) == mobileId)
	if isDead and (GetHUDSetting("AutoCloseDeadBars", false) or MobileHealthBar.Handled[mobileId] == false)
		and not IsOwnPetMobile(mobileId) and not isMountedOrExtractedPet then
		if TargetWindow and not TargetWindow._InUpdateMobile and TargetWindow.UpdateMobile
			and tonumber(TargetWindow.TargetId) == tonumber(mobileId)
		then
			pcall(TargetWindow.UpdateMobile)
		end
		MobileHealthBar.CloseWindowByMobileId(mobileId, true)
		return
	end

	-- [BUG-092 / BUG-648] Dirty-check (gen, curHealth, maxHealth, visState, disabled, isDead, notoIdx)
	-- Matching sc.gen == curGen guarantees recreated windows NEVER skip initial draw due to stale cache!
	local visState = (Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileVisualState and Artemis.DataStore.GetMobileVisualState(mobileId))
		or (WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[mobileId] and tonumber(WindowData.HealthBarColor[mobileId].VisualStateId)) or 0
	local isDis = (MobileHealthBar.windowDisabled[mobileId] == true)
	local curGen = (MobileHealthBar._WindowGen and MobileHealthBar._WindowGen[mobileId]) or 0
	MobileHealthBar._StatusCache = MobileHealthBar._StatusCache or {}
	local sc = MobileHealthBar._StatusCache[mobileId]
	if sc and sc.gen == curGen and sc.cur == curHealth and sc.max == maxHealth and sc.vis == visState
		and sc.dis == isDis and sc.dead == isDead and sc.noto == notoIdx
	then
		return
	end
	MobileHealthBar._StatusCache[mobileId] = {
		gen  = curGen,
		cur  = curHealth,
		max  = maxHealth,
		vis  = visState,
		dis  = isDis,
		dead = isDead,
		noto = notoIdx,
	}

	local invulNoto = (NameColor and NameColor.Notoriety and NameColor.Notoriety.INVULNERABLE) or 8
	local isInvul = (not isDis) and (not isDead) and (notoIdx == invulNoto)

	local pct = 100
	if isDead then
		pct = 0
	elseif isInvul then
		pct = 100
	elseif maxHealth > 0 then
		pct = math.max(0, math.min(100, math.floor((curHealth / maxHealth) * 100 + 0.5)))
	end

	local barPal = MobileHealthBar.ResolveBarPalette(mobileId, curHealth, maxHealth, notoIdx, isDis, isDead)
	local isSubPctAlive = (not isDis) and (not isDead) and (not isInvul) and (maxHealth > 0) and (curHealth <= 0)
	local centerText = tostring(pct) .. "%"
	if isDead then
		centerText = "0%"
	elseif isDis then
		centerText = "--"
	elseif isInvul then
		centerText = "100%"
	elseif isSubPctAlive then
		centerText = (maxHealth == 25) and "<4%" or "<1%"
	end

	local hpGaugeName = windowName .. "HPGauge"
	local safeMax = math.max(1, maxHealth)
	local displayCur = isDead and 0 or (isInvul and safeMax or (isSubPctAlive and math.max(0.5, safeMax * 0.025) or curHealth))
	-- BUG-421 / BUG-643: Unreceived HP placeholder (maxHealth <= 0) while alive & enabled -> full 100% bar (NEVER when dead!)
	if not isDis and not isDead and maxHealth <= 0 then
		displayCur = 1
		safeMax = 1
	end
	Artemis.UI.UpdateGauge(hpGaugeName, displayCur, safeMax, nil, barPal.fill)
	if DoesWindowNameExist(hpGaugeName .. "Border") then
		Artemis.UI.ApplyStyle(hpGaugeName .. "Border", barPal.border)
	end
	if DoesWindowNameExist(hpGaugeName .. "BG") then
		Artemis.UI.ApplyStyle(hpGaugeName .. "BG", barPal.track)
	end
	local ratio = math.max(0.0, math.min(1.0, (tonumber(displayCur) or 0) / safeMax))
	local fillW = math.floor(134 * ratio + 0.5)
	if DoesWindowNameExist(hpGaugeName .. "Gloss") then
		WindowSetShowing(hpGaugeName .. "Gloss", fillW > 0)
		if fillW > 0 then
			WindowSetDimensions(hpGaugeName .. "Gloss", fillW, 5)
			Artemis.UI.ApplyStyle(hpGaugeName .. "Gloss", barPal.gloss)
		end
	end
	if DoesWindowNameExist(hpGaugeName .. "Spark") then
		local showSpark = (not isDis and not isDead and ratio > 0.01 and ratio < 0.995 and fillW >= 4)
		WindowSetShowing(hpGaugeName .. "Spark", showSpark)
		if showSpark then
			Artemis.UI.ApplyStyle(hpGaugeName .. "Spark", barPal.spark)
		end
	end

	local pctLbl = windowName .. "HPPercentLabel"
	if DoesWindowNameExist(pctLbl) then
		local gb = math.max(120, math.min(255, math.floor(255 * (pct / 100))))
		LabelSetTextColor(pctLbl, 255, gb, gb)
		LabelSetText(pctLbl, Artemis.W(centerText))
		ApplyLabelColorForced(pctLbl, 255, gb, gb, false)
	end

	MobileHealthBar.UpdateDistance(mobileId)
	-- BUG-449: Keep TargetWindow HP/state in 0ms lockstep whenever MobileHealthBar updates
	if TargetWindow and not TargetWindow._InUpdateMobile and TargetWindow.UpdateMobile
		and tonumber(TargetWindow.TargetId) == tonumber(mobileId)
	then
		pcall(TargetWindow.UpdateMobile)
	end
end

function MobileHealthBar.UpdateHealthBarColor(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	MobileHealthBar.UpdateStatus(mobileId)
end

function MobileHealthBar.UpdateHealthBarState(mobileId)
	if not MobileHealthBar.hasWindow[mobileId] then return end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if not DoesWindowNameExist(windowName) then
		-- [BUG-635] Self-heal ghost state if real C++ window vanished while hasWindow/Handled stayed set
		if MobileHealthBar.PurgeOrphanState(mobileId) and IsOwnPetMobile(mobileId) and PetWindow then
			if PetWindow._UserExtractedPets and PetWindow._UserExtractedPets[mobileId]
				and PetWindow.IsPetVisibleOnScreen and PetWindow.IsPetVisibleOnScreen(mobileId)
			then
				MobileHealthBar.RestoreExtractedPetBar(mobileId)
			else
				PetWindow._needSync = true
			end
		end
		return
	end

	local enabled = true
	if IsHealthBarEnabled then
		enabled = (IsHealthBarEnabled(mobileId) == true)
	end

	-- Hide / close own pet HP bar immediately when mounted or out of screen range (never show faded "--" bar)
	if IsOwnPetMobile(mobileId) then
		-- [BUG-055] Immediately evict docked invulnerable decorative pets (e.g. A Pet Parrot) once Notoriety == 7 arrives
		if PetWindow and PetWindow.IsInvulnerablePet and PetWindow.IsInvulnerablePet(mobileId, false) then
			if MobileHealthBar.Handled[mobileId] == false then
				MobileHealthBar.CloseWindowByMobileId(mobileId, true)
				return
			end
		end
		local petVisible = enabled
		if PetWindow and PetWindow.IsPetVisibleOnScreen then
			petVisible = PetWindow.IsPetVisibleOnScreen(mobileId)
		end
		if not petVisible and IsMobile and IsMobile(mobileId) == true then
			local curTgt = WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId) or 0
			local dist = GetDistanceFromPlayer and GetDistanceFromPlayer(mobileId) or 99
			if curTgt == mobileId and dist >= 0 and dist < 22 then
				petVisible = true
			end
		end
		if not petVisible then
			if MobileHealthBar.Handled[mobileId] == false then
				-- [BUG-633] Close immediately when mounted / despawned / out-of-range, but allow a 0.45s grace window
				-- if IsMobile==true and dist<22 and not mounted (prevents transient IsHealthBarEnabled==false flicker from wiping docked pet bar)
				local mountedId = (PetWindow and PetWindow.GetMountedMobileId and PetWindow.GetMountedMobileId())
					or (WindowData and tonumber(WindowData.MountedObjId)) or 0
				local isAliveMob = (IsMobile and IsMobile(mobileId) == true)
				local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobileId)) or 99
				if mountedId == mobileId or (not isAliveMob) or dist < 0 or dist >= 22 then
					if MobileHealthBar._PetInvisibleSince then
						MobileHealthBar._PetInvisibleSince[mobileId] = nil
					end
					MobileHealthBar.CloseWindowByMobileId(mobileId, true)
					return
				else
					local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
					MobileHealthBar._PetInvisibleSince = MobileHealthBar._PetInvisibleSince or {}
					local firstAt = MobileHealthBar._PetInvisibleSince[mobileId]
					if not firstAt then
						MobileHealthBar._PetInvisibleSince[mobileId] = now
						return
					elseif (now - firstAt) >= 0.45 then
						MobileHealthBar._PetInvisibleSince[mobileId] = nil
						MobileHealthBar.CloseWindowByMobileId(mobileId, true)
						return
					else
						return
					end
				end
			else
				-- [BUG-643] Extracted pet bar: hide ONLY when mounted; keep semi-transparent (alpha 0.52) when simply out-of-range!
				local mountedId = (PetWindow and PetWindow.GetMountedMobileId and PetWindow.GetMountedMobileId())
					or (WindowData and tonumber(WindowData.MountedObjId)) or 0
				if mountedId == mobileId then
					MobileHealthBar.SaveExtractedPetPos(mobileId)
					MobileHealthBar.windowDisabled[mobileId] = true
					if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
						Artemis.MobileArrow.Hide(mobileId, "mhb", true)
					end
					WindowSetShowing(windowName, false)
					return
				else
					local wasDisabled = (MobileHealthBar.windowDisabled[mobileId] == true)
					MobileHealthBar.windowDisabled[mobileId] = true
					if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
						Artemis.MobileArrow.Hide(mobileId, "mhb", true)
					end
					WindowSetAlpha(windowName, 0.52)
					if not WindowGetShowing(windowName) then
						WindowSetShowing(windowName, true)
					end
					if not wasDisabled then
						if MobileHealthBar._StatusCache then
							MobileHealthBar._StatusCache[mobileId] = nil
						end
						if not MobileHealthBar._InUpdateStatus then
							MobileHealthBar.UpdateStatus(mobileId)
						end
					end
					MobileHealthBar.UpdateDistance(mobileId)
					return
				end
			end
		else
			if MobileHealthBar._PetInvisibleSince then
				MobileHealthBar._PetInvisibleSince[mobileId] = nil
			end
			if MobileHealthBar.Handled[mobileId] == true
				and (not WindowGetShowing(windowName) or MobileHealthBar.windowDisabled[mobileId] == true)
			then
				MobileHealthBar.windowDisabled[mobileId] = false
				WindowSetAlpha(windowName, 1.0)
				WindowSetShowing(windowName, true)
				if MobileHealthBar._StatusCache then
					MobileHealthBar._StatusCache[mobileId] = nil
				end
				-- [BUG-641 Trigger B / BUG-643] Re-subscribe Packet 0x34 ONLY for alive pets (never wipe dead 0/25 d1 to 0/0!)
				if not IsMobileConfirmedDead(mobileId, nil)
					and Artemis and Artemis.DataStore and Artemis.DataStore.RefreshMobileStatusSubscription
				then
					Artemis.DataStore.RefreshMobileStatusSubscription(mobileId, "mhb_reenable")
				end
				if not MobileHealthBar._InUpdateStatus then
					MobileHealthBar.UpdateStatus(mobileId)
				end
				MobileHealthBar.UpdateName(mobileId)
				return
			end
		end
	end

	-- [BUG-634 / BUG-641 / BUG-643] Guarantee any hidden extracted bar re-shows when enabled & re-subscribes 0x34 (alive only)
	if enabled and (MobileHealthBar.windowDisabled[mobileId] == true
		or (MobileHealthBar.Handled[mobileId] == true and not WindowGetShowing(windowName))) then
		local wasDisabledOrHidden = (MobileHealthBar.windowDisabled[mobileId] == true) or not WindowGetShowing(windowName)
		MobileHealthBar.windowDisabled[mobileId] = false
		WindowSetAlpha(windowName, 1.0)
		if wasDisabledOrHidden and not IsMobileConfirmedDead(mobileId, nil)
			and Artemis and Artemis.DataStore and Artemis.DataStore.RefreshMobileStatusSubscription
		then
			Artemis.DataStore.RefreshMobileStatusSubscription(mobileId, "mhb_reenable")
		end
		if MobileHealthBar.Handled[mobileId] == true and not WindowGetShowing(windowName) then
			WindowSetShowing(windowName, true)
			if MobileHealthBar._StatusCache then
				MobileHealthBar._StatusCache[mobileId] = nil
			end
			if not MobileHealthBar._InUpdateStatus then
				MobileHealthBar.UpdateStatus(mobileId)
			end
			MobileHealthBar.UpdateName(mobileId)
		end
	elseif not enabled and MobileHealthBar.windowDisabled[mobileId] == false then
		MobileHealthBar.windowDisabled[mobileId] = true
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
			Artemis.MobileArrow.Hide(mobileId, "mhb", true)
		end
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
	local gCur = pctNum and math.max(0, math.min(1000, math.floor(pctNum * 10 + 0.5))) or 0
	local fillCol, lblTxt, lblCol
	local burstPrefix = (info.isBurst == true) and "★" or ""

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
		fillCol = (info.isBurst == true) and { r = 250, g = 214, b = 72, a = 0.98 } or { r = 56, g = 232, b = 255, a = 0.98 }
		lblTxt  = (pctNum ~= nil) and (burstPrefix .. info.rankArrows .. string.format("%.1f%%", pctNum)) or (burstPrefix .. info.rankArrows .. "訓練UP")
		lblCol  = (info.isBurst == true) and { r = 253, g = 224, b = 71 } or { r = 125, g = 242, b = 255 }
	elseif info.isBurst then
		fillCol = { r = 234, g = 179, b = 28, a = 0.95 }
		lblTxt  = (pctNum ~= nil) and string.format("★%.1f%%", pctNum) or "★バースト中"
		lblCol  = { r = 253, g = 224, b = 71 }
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
		LabelSetTextColor(lWin, lblCol.r, lblCol.g, lblCol.b)
		LabelSetText(lWin, Artemis.W(lblTxt))
		ApplyLabelColorForced(lWin, lblCol.r, lblCol.g, lblCol.b, false)
	end

	if heightChanged and PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobileId) and PetWindow.UpdateAnchors then
		PetWindow.UpdateAnchors()
	end
end

-- [BUG-636] Left-drag extraction for docked HP bars (8px threshold, 0.00ms/F when idle,
-- dedicated hidden 1x1 listener window for L_BUTTON_UP_PROCESSED — never registers on "Root"!)
MobileHealthBar.DRAG_EVT_WIN           = "ArtemisMobileBarDragListener"
MobileHealthBar._PendingDockDrag       = nil
MobileHealthBar._ActiveDragExtractedId = nil
MobileHealthBar._DragMouseUpRegistered = false

function MobileHealthBar.RegisterDragMouseUpListener()
	if MobileHealthBar._DragMouseUpRegistered then return end
	if not (SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED and WindowRegisterEventHandler) then
		return
	end
	local evWin = MobileHealthBar.DRAG_EVT_WIN
	if not DoesWindowNameExist(evWin) and CreateWindowFromTemplate then
		pcall(CreateWindowFromTemplate, evWin, "ArtemisSolidRectTemplate", "Root")
	end
	if DoesWindowNameExist(evWin) then
		if WindowSetDimensions then pcall(WindowSetDimensions, evWin, 1, 1) end
		if WindowSetHandleInput then pcall(WindowSetHandleInput, evWin, false) end
		if WindowSetShowing then pcall(WindowSetShowing, evWin, false) end
		if WindowUnregisterEventHandler then
			pcall(WindowUnregisterEventHandler, evWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
		end
		pcall(WindowRegisterEventHandler, evWin, SystemData.Events.L_BUTTON_UP_PROCESSED, "MobileHealthBar.OnGlobalDragMouseUp")
		MobileHealthBar._DragMouseUpRegistered = true
	end
end

function MobileHealthBar.UnregisterDragMouseUpListener(destroyWin)
	local evWin = MobileHealthBar.DRAG_EVT_WIN
	if MobileHealthBar._DragMouseUpRegistered then
		if evWin and DoesWindowNameExist(evWin)
			and SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED
			and WindowUnregisterEventHandler
		then
			pcall(WindowUnregisterEventHandler, evWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
		end
		MobileHealthBar._DragMouseUpRegistered = false
	end
	if destroyWin and evWin and DoesWindowNameExist(evWin) and DestroyWindow then
		pcall(DestroyWindow, evWin)
	end
end

function MobileHealthBar.CancelPendingDockDrag()
	MobileHealthBar._PendingDockDrag = nil
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("MobileHealthBarDockDragWatch")
	end
	if not MobileHealthBar._ActiveDragExtractedId then
		MobileHealthBar.UnregisterDragMouseUpListener(false)
	end
end

function MobileHealthBar.OnGlobalDragMouseUp()
	MobileHealthBar._PendingDockDrag = nil
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("MobileHealthBarDockDragWatch")
	end
	local dragId = MobileHealthBar._ActiveDragExtractedId
	MobileHealthBar._ActiveDragExtractedId = nil
	if dragId and dragId > 0 then
		local windowName = MobileHealthBar.GetWindowName(dragId)
		if DoesWindowNameExist(windowName) then
			WindowSetMoving(windowName, false)
			if SnapUtils and SnapUtils.CurWindow == windowName and SnapUtils.EndWindowSnap then
				pcall(SnapUtils.EndWindowSnap)
			end
			MobileHealthBar.SaveExtractedPetPos(dragId)
		end
	end
	MobileHealthBar.UnregisterDragMouseUpListener(false)
end

function MobileHealthBar.OnPendingDockDragTick()
	local pd = MobileHealthBar._PendingDockDrag
	if not pd or not pd.mobileId then
		MobileHealthBar.CancelPendingDockDrag()
		return
	end
	local mobId = pd.mobileId
	local isItemDragging = (SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE)
	local isTargetCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	local bWin = MobileHealthBar.GetWindowName(mobId)
	if (Artemis and Artemis.UILock)
		or isItemDragging
		or isTargetCursor
		or MobileHealthBar.Handled[mobId] ~= false
		or not DoesWindowNameExist(bWin)
	then
		MobileHealthBar.CancelPendingDockDrag()
		return
	end
	local mp = SystemData and SystemData.MousePosition
	if not mp then
		MobileHealthBar.CancelPendingDockDrag()
		return
	end
	local dx = (tonumber(mp.x) or pd.startMX) - pd.startMX
	local dy = (tonumber(mp.y) or pd.startMY) - pd.startMY
	if (dx * dx + dy * dy) >= 64 then -- 8px drag threshold
		MobileHealthBar._PendingDockDrag = nil
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
			Artemis.Scheduler.Unregister("MobileHealthBarDockDragWatch")
		end
		local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local effScale  = MobileHealthBar.GetEffectiveScaleForMobile(mobId)
		local scaleRatio = effScale / baseScale
		local maxOffX = math.max(16, (MobileHealthBar.BAR_WIDTH * scaleRatio) - 14)
		local maxOffY = math.max(10, (MobileHealthBar.BAR_HEIGHT * scaleRatio) - 6)
		local grabOffX, grabOffY = nil, nil
		if pd.barSX and pd.barSY then
			grabOffX = math.max(8, math.min(maxOffX, (pd.startMX - pd.barSX) / baseScale))
			grabOffY = math.max(4, math.min(maxOffY, (pd.startMY - pd.barSY) / baseScale))
		end
		MobileHealthBar._ActiveDragExtractedId = mobId
		MobileHealthBar.ExtractBar(mobId, true, grabOffX, grabOffY)
	end
end

function MobileHealthBar.OnBarLButtonDown(mobileId, wnd, flags, x, y)
	if flags == SystemData.ButtonFlags.ALT then
		MobileHealthBar.CancelPendingDockDrag()
		MobileHealthBar.CloseWindowByMobileId(mobileId)
		return
	end
	if flags == SystemData.ButtonFlags.CONTROL and MobileHealthBar.Handled[mobileId] == false then
		MobileHealthBar.CancelPendingDockDrag()
		MobileHealthBar.ExtractBar(mobileId, true)
		return
	end
	if MobileHealthBar.Handled[mobileId] == false then
		MobileHealthBar.BringHostDockToFront(mobileId)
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
	elseif MobileHealthBar.Handled[mobileId] == false then
		-- [BUG-636] Arm 8px left-drag extraction on plain click (never interferes with item drop / target cursor / UILock)
		local isItemDragging = (SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE)
		local isTargetCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
		local noMod = (flags == nil or flags == 0)
		local mp = SystemData and SystemData.MousePosition
		if noMod and not (Artemis and Artemis.UILock) and not isItemDragging and not isTargetCursor and mp then
			local windowName = MobileHealthBar.GetWindowName(mobileId)
			local barSX, barSY = nil, nil
			if DoesWindowNameExist(windowName) and WindowGetScreenPosition then
				barSX, barSY = WindowGetScreenPosition(windowName)
			end
			MobileHealthBar._PendingDockDrag = {
				mobileId = mobileId,
				startMX  = tonumber(mp.x) or 0,
				startMY  = tonumber(mp.y) or 0,
				barSX    = barSX,
				barSY    = barSY,
				armedAt  = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
			}
			MobileHealthBar.RegisterDragMouseUpListener()
			if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
				Artemis.Scheduler.Register("MobileHealthBarDockDragWatch", "frame", MobileHealthBar.OnPendingDockDragTick)
			end
		end
	end
end

function MobileHealthBar.OnBarLButtonUp(mobileId, wnd, flags, x, y)
	if MobileHealthBar._ActiveDragExtractedId == mobileId then
		MobileHealthBar.OnGlobalDragMouseUp()
	else
		MobileHealthBar.CancelPendingDockDrag()
	end
	local windowName = MobileHealthBar.GetWindowName(mobileId)
	if DoesWindowNameExist(windowName) then
		WindowSetMoving(windowName, false)
		MobileHealthBar.SaveExtractedPetPos(mobileId)
	end
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		if DragSlotDropObjectToObject then
			DragSlotDropObjectToObject(mobileId)
		end
	end
end

function MobileHealthBar.OnBarLButtonDblClk(mobileId, wnd, flags, x, y)
	MobileHealthBar.CancelPendingDockDrag()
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
		str = W("✎ モンスター名を日本語登録..."),
		flags = 0,
		returnCode = 4115,
		param = mobileId,
	})
	table.insert(items, {
		str = W("このHPバーを閉じる"),
		flags = 0,
		returnCode = 4105,
		param = mobileId,
	})
	if not IsOwnPetMobile(mobileId) then
		table.insert(items, {
			str = W("一時的に非表示 (15秒)"),
			flags = 0,
			returnCode = 4108,
			param = mobileId,
		})
	end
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
		str = W((rcClose and "★ " or "    ") .. "引き抜きバーを右クリックでドックへ戻す / 閉じる"),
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
	if isDocked then
		MobileHealthBar.BringHostDockToFront(mobileId)
	end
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
		MobileHealthBar.CloseOrRedockExtractedBar(mobileId)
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

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("✎ モンスター名を日本語登録..."),
		0, 4115, mobileId, false
	)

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
		W((rcClose and "★ " or "    ") .. "引き抜きバーを右クリックでドックへ戻す / 閉じる"),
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
	if not IsOwnPetMobile(mobileId) then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("一時的に非表示 (15秒)"),
			0, 4108, mobileId, false
		)
	end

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
			MobileHealthBar.CloseWindowByMobileId(mobileId, true)
		end
	elseif code == 4108 then
		if mobileId > 0 then
			MobileHealthBar.CloseWindowByMobileId(mobileId, false, false, true)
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
	elseif code == 4115 then
		if Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.OpenRegisterDialogForObject then
			Artemis.MonsterNameReplacer.OpenRegisterDialogForObject(mobileId)
		end
	end
end

function MobileHealthBar.OnBarMouseOver(mobileId, wnd)
	if not MobileHealthBar.windowDisabled[mobileId] then
		MobileHealthBar.mouseOverId = mobileId
		if Artemis and Artemis.HoverTarget and Artemis.HoverTarget.SetUiHoverMobile then
			Artemis.HoverTarget.SetUiHoverMobile(mobileId)
		end
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Show then
			Artemis.MobileArrow.Show(mobileId, "mhb")
		end
		if ItemProperties and ItemProperties.SetActiveItem then
			ItemProperties.SetActiveItem({
				windowName = wnd,
				itemId     = mobileId,
				itemType   = WindowData.ItemProperties.TYPE_ITEM,
			})
		end
	end
end

function MobileHealthBar.OnMouseOverEnd()
	local prevMob = MobileHealthBar.mouseOverId
	if Artemis and Artemis.HoverTarget and Artemis.HoverTarget.ClearUiHoverMobile then
		Artemis.HoverTarget.ClearUiHoverMobile(prevMob)
	end
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
		Artemis.MobileArrow.Hide(prevMob, "mhb")
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	MobileHealthBar.mouseOverId = 0
end

-- [BUG-641 Trigger C] Record damage-hit timestamp + HP for open healthbars / current target (O(1))
function MobileHealthBar.OnMobileDamaged(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	local isTracked = (MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[mobileId] == true)
		or (TargetWindow and TargetWindow.HasTarget and tonumber(TargetWindow.TargetId) == mobileId)
	if not isTracked then return end
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	local curH = (ms and tonumber(ms.CurrentHealth)) or 0
	local maxH = (ms and tonumber(ms.MaxHealth)) or 0
	local now  = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	MobileHealthBar._DamageWatch = MobileHealthBar._DamageWatch or {}
	local existing = MobileHealthBar._DamageWatch[mobileId]
	-- Keep first hit timestamp while HP stays frozen so consecutive hits still trigger 0.6s stall recovery
	if not existing or existing.hitCur ~= curH or existing.hitMax ~= maxH then
		MobileHealthBar._DamageWatch[mobileId] = { at = now, hitCur = curH, hitMax = maxH }
	end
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
			if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.OnCurrentTargetUpdated then
				Artemis.MobileArrow.OnCurrentTargetUpdated()
			end
		end

		-- [BUG-641] 20Hz O(1) integer-diff HP sync + nil instant re-subscribe + stall auto-recovery
		-- Zero string/table alloc & zero UI calls when unchanged; rescues dropped MobileStatus.Event within <=50ms.
		local DS         = Artemis and Artemis.DataStore
		local TF         = Artemis and Artemis.TargetFilter
		local msTbl      = WindowData and WindowData.MobileStatus
		local hbColTbl   = WindowData and WindowData.HealthBarColor
		local statusCache = MobileHealthBar._StatusCache
		local dmgWatch   = MobileHealthBar._DamageWatch
		local zeroSince  = MobileHealthBar._ZeroMaxSince
		local now        = (Interface and tonumber(Interface.TimeSinceLogin)) or 0

		for mobId, active in pairs(MobileHealthBar.hasWindow) do
			if active and MobileHealthBar.windowDisabled[mobId] ~= true then
				local bWin = MobileHealthBar.GetWindowName(mobId)
				if DoesWindowNameExist(bWin) and WindowGetShowing(bWin) then
					local ms = msTbl and msTbl[mobId]
					if ms == nil and IsMobile and IsMobile(mobId) == true and RegisterWindowData and msTbl then
						pcall(RegisterWindowData, msTbl.Type, mobId)
						ms = msTbl[mobId]
					end
					local curH = (ms and tonumber(ms.CurrentHealth)) or 0
					local maxH = (ms and tonumber(ms.MaxHealth)) or 0
					local isDead
					if TF and TF.IsMobileTrulyDead then
						isDead = TF.IsMobileTrulyDead(mobId, ms)
					else
						isDead = (ms and ms.IsDead == true) or false
					end
					-- [BUG-643] Honor persistent dead-pet memory so 0/0 placeholders stay dead & never trigger Trigger A/C 0x34 reset
					isDead = SyncKnownDeadPetState(mobId, ms, isDead)
					local vis = (DS and DS.GetMobileVisualState and DS.GetMobileVisualState(mobId))
						or (hbColTbl and hbColTbl[mobId] and tonumber(hbColTbl[mobId].VisualStateId)) or 0
					local noto = MobileHealthBar.GetNotorietyIndex(mobId)
					local curGen = (MobileHealthBar._WindowGen and MobileHealthBar._WindowGen[mobId]) or 0
					local sc = statusCache and statusCache[mobId]
					if not sc or sc.gen ~= curGen or sc.cur ~= curH or sc.max ~= maxH or sc.vis ~= vis
						or sc.dis ~= false or sc.dead ~= isDead or sc.noto ~= noto
					then
						MobileHealthBar.UpdateStatus(mobId)
					end

					-- Stall recovery triggers (only for alive on-screen mobiles within 18 tiles; NEVER for dead pets!)
					if not isDead and not MobileHealthBar.IsKnownDeadPet(mobId) and IsMobile and IsMobile(mobId) == true then
						-- Trigger A: MaxHealth == 0 stalled >= 1.5s
						if maxH > 0 then
							if zeroSince and zeroSince[mobId] then
								zeroSince[mobId] = nil
							end
						else
							if not zeroSince then
								MobileHealthBar._ZeroMaxSince = {}
								zeroSince = MobileHealthBar._ZeroMaxSince
							end
							local firstAt = zeroSince[mobId]
							if not firstAt then
								zeroSince[mobId] = now
							elseif (now - firstAt) >= 1.5 then
								zeroSince[mobId] = now
								if DS and DS.RefreshMobileStatusSubscription then
									DS.RefreshMobileStatusSubscription(mobId, "mhb_zero_max")
								end
							end
						end

						-- Trigger C: Post-damage HP unchanged >= 0.6s
						local dw = dmgWatch and dmgWatch[mobId]
						if dw then
							if maxH > 0 and curH ~= dw.hitCur then
								dmgWatch[mobId] = nil
							elseif (now - (dw.at or now)) >= 0.6
								and (maxH <= 0 or (curH == dw.hitCur and curH > 0))
							then
								dmgWatch[mobId] = nil
								if DS and DS.RefreshMobileStatusSubscription then
									DS.RefreshMobileStatusSubscription(mobId, "mhb_dmg_stall")
								end
							end
						end
					else
						if zeroSince and zeroSince[mobId] then zeroSince[mobId] = nil end
						if dmgWatch and dmgWatch[mobId] then dmgWatch[mobId] = nil end
					end
				end
			end
		end

		-- [BUG-092 / BUG-635] Throttle per-bar distance/state polling from 20Hz to 5Hz (0.20s) + self-heal ghost bars
		MobileHealthBar._DistAccum = (MobileHealthBar._DistAccum or 0) + 1
		if MobileHealthBar._DistAccum >= 4 then
			MobileHealthBar._DistAccum = 0
			local orphanIds = nil
			for mobId, active in pairs(MobileHealthBar.hasWindow) do
				if active then
					local bWin = MobileHealthBar.GetWindowName(mobId)
					if not DoesWindowNameExist(bWin) then
						orphanIds = orphanIds or {}
						orphanIds[#orphanIds + 1] = mobId
					else
						local isHiddenExtracted = (MobileHealthBar.Handled[mobId] == true and not WindowGetShowing(bWin))
						if (MobileHealthBar.Handled[mobId] == true and IsOwnPetMobile(mobId))
							or MobileHealthBar.windowDisabled[mobId] == true
							or isHiddenExtracted then
							MobileHealthBar.UpdateHealthBarState(mobId)
						end
						MobileHealthBar.UpdateDistance(mobId)
						if MobileHealthBar.TrainFlashing[mobId] then
							MobileHealthBar.UpdatePetTrainingBar(mobId)
						end
					end
				end
			end
			if orphanIds then
				for i = 1, #orphanIds do
					local oid = orphanIds[i]
					MobileHealthBar.PurgeOrphanState(oid)
					if IsOwnPetMobile(oid) and PetWindow then
						if PetWindow._UserExtractedPets and PetWindow._UserExtractedPets[oid]
							and PetWindow.IsPetVisibleOnScreen and PetWindow.IsPetVisibleOnScreen(oid)
						then
							MobileHealthBar.RestoreExtractedPetBar(oid)
						else
							PetWindow._needSync = true
						end
					end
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

function MobileHealthBar.Shutdown()
	MobileHealthBar._PendingDockDrag       = nil
	MobileHealthBar._ActiveDragExtractedId = nil
	MobileHealthBar._ZeroMaxSince          = {}
	MobileHealthBar._DamageWatch           = {}
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("MobileHealthBarFast")
		Artemis.Scheduler.Unregister("MobileHealthBarDockDragWatch")
	end
	MobileHealthBar.UnregisterDragMouseUpListener(true)
end

-- [BUG-636] Regression Self-Test:
--   1. MobilesOnScreen dock header Ctrl+Wheel zooms scalePct & respects dock.locked
--   2. Docked bar <8px click does not extract; >=8px left-drag extracts with grab offset & cleans up on release
--   3. Target cursor / item drag / Artemis.UILock never arm _PendingDockDrag
function MobileHealthBar.RunDockUxSelfTest()
	local failures = {}
	local function check(cond, msg)
		if not cond then
			failures[#failures + 1] = msg
		end
	end

	-- Case 1: MobilesOnScreen dock Ctrl+Wheel & isScaleLocked
	if MobilesOnScreen and MobilesOnScreen.Docks and MobilesOnScreen.Docks[1]
		and Artemis and Artemis.UI and Artemis.UI.Windows
	then
		local d = MobilesOnScreen.Docks[1]
		local dWin = MobilesOnScreen.GetDockWindowName(d.id)
		local winMeta = Artemis.UI.Windows[dWin]
		if winMeta and type(winMeta.isScaleLocked) == "function" and type(winMeta.onCtrlWheel) == "function" then
			local origScale = d.scalePct
			local origLock  = d.locked
			local origSave  = MobilesOnScreen.SaveDocksConfig
			MobilesOnScreen.SaveDocksConfig = function() end
			local ok1, err1 = pcall(function()
				d.locked = false
				d.scalePct = 90
				check(winMeta.isScaleLocked() == false, "BUG636 Case1a: unlocked dock isScaleLocked==false")
				winMeta.onCtrlWheel(dWin, 1)
				check(d.scalePct == 100, "BUG636 Case1b: Ctrl+Wheel up 90->100")
				d.locked = true
				check(winMeta.isScaleLocked() == true, "BUG636 Case1c: locked dock isScaleLocked==true")
				winMeta.onCtrlWheel(dWin, 1)
				check(d.scalePct == 100, "BUG636 Case1d: locked dock ignores Ctrl+Wheel")
			end)
			MobilesOnScreen.SaveDocksConfig = origSave
			d.locked = origLock
			if origScale then MobilesOnScreen.ApplyDockScale(d.id, origScale, false) end
			if not ok1 then failures[#failures + 1] = "Case1 runtime error: " .. tostring(err1) end
		end
	end

	-- Case 2 & 3: Left-drag 8px threshold, guard blocking & cleanup
	local MOCK_ID = 99963601
	local origDoes     = DoesWindowNameExist
	local origGetPos   = WindowGetScreenPosition
	local origSetMov   = WindowSetMoving
	local origExtract  = MobileHealthBar.ExtractBar
	local origSingle   = HandleSingleLeftClkTarget
	local origMousePos = SystemData and SystemData.MousePosition
	local origDragItem = SystemData and SystemData.DragItem
	local origCursor   = WindowData and WindowData.Cursor
	local origUILock   = Artemis and Artemis.UILock
	local origRegL     = MobileHealthBar.RegisterDragMouseUpListener
	local origUnregL   = MobileHealthBar.UnregisterDragMouseUpListener
	local origSchedReg = Artemis and Artemis.Scheduler and Artemis.Scheduler.Register
	local origSchedUn  = Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister

	local extractedCalls = 0
	local frameWatchActive = false
	local movingState = nil

	local ok23, err23 = pcall(function()
		local bWin = MobileHealthBar.GetWindowName(MOCK_ID)
		DoesWindowNameExist = function(w)
			if w == bWin then return true end
			return origDoes and origDoes(w) or false
		end
		WindowGetScreenPosition = function(w)
			if w == bWin then return 100, 200 end
			return origGetPos and origGetPos(w)
		end
		WindowSetMoving = function(w, m)
			if w == bWin then movingState = (m == true) end
		end
		HandleSingleLeftClkTarget = function() end
		MobileHealthBar.RegisterDragMouseUpListener = function() MobileHealthBar._DragMouseUpRegistered = true end
		MobileHealthBar.UnregisterDragMouseUpListener = function() MobileHealthBar._DragMouseUpRegistered = false end
		if Artemis and Artemis.Scheduler then
			Artemis.Scheduler.Register = function(name)
				if name == "MobileHealthBarDockDragWatch" then frameWatchActive = true end
			end
			Artemis.Scheduler.Unregister = function(name)
				if name == "MobileHealthBarDockDragWatch" then frameWatchActive = false end
			end
		end
		MobileHealthBar.ExtractBar = function(id)
			if id == MOCK_ID then
				extractedCalls = extractedCalls + 1
				MobileHealthBar.Handled[MOCK_ID] = true
				movingState = true
			end
		end

		MobileHealthBar.hasWindow[MOCK_ID] = true
		MobileHealthBar.Handled[MOCK_ID]   = false
		MobileHealthBar.windowDisabled[MOCK_ID] = false
		Artemis.UILock = false
		SystemData.DragItem = { DragType = 0, TYPE_NONE = 0 }
		WindowData.Cursor   = { target = false }
		SystemData.MousePosition = { x = 140, y = 212 }

		-- Case 2a: Sub-8px jitter (dx=3, dy=2 -> dist^2=13 < 64) does NOT extract
		MobileHealthBar.OnBarLButtonDown(MOCK_ID, bWin, 0, 40, 12)
		check(MobileHealthBar._PendingDockDrag ~= nil and frameWatchActive == true, "BUG636 Case2a1: armed on plain docked press")
		SystemData.MousePosition = { x = 143, y = 214 }
		MobileHealthBar.OnPendingDockDragTick()
		check(extractedCalls == 0 and MobileHealthBar.Handled[MOCK_ID] == false, "BUG636 Case2a2: <8px click does not extract")
		MobileHealthBar.OnGlobalDragMouseUp()
		check(MobileHealthBar._PendingDockDrag == nil and frameWatchActive == false, "BUG636 Case2a3: release cancels frame watch")

		-- Case 2b: >=8px drag (dx=12, dy=0 -> dist^2=144 >= 64) extracts & cleans up on release
		SystemData.MousePosition = { x = 140, y = 212 }
		MobileHealthBar.OnBarLButtonDown(MOCK_ID, bWin, 0, 40, 12)
		SystemData.MousePosition = { x = 152, y = 212 }
		MobileHealthBar.OnPendingDockDragTick()
		check(extractedCalls == 1 and MobileHealthBar.Handled[MOCK_ID] == true and frameWatchActive == false,
			"BUG636 Case2b1: >=8px drag triggers ExtractBar & stops frame watch")
		MobileHealthBar.OnGlobalDragMouseUp()
		check(movingState == false and MobileHealthBar._ActiveDragExtractedId == nil and MobileHealthBar._DragMouseUpRegistered == false,
			"BUG636 Case2b2: global mouseup stops moving & unregisters listener")

		-- Case 3: Guards block arming when target cursor / item drag / UILock active
		MobileHealthBar.Handled[MOCK_ID] = false
		WindowData.Cursor = { target = true }
		MobileHealthBar.OnBarLButtonDown(MOCK_ID, bWin, 0, 40, 12)
		check(MobileHealthBar._PendingDockDrag == nil, "BUG636 Case3a: target cursor blocks drag arm")

		WindowData.Cursor = { target = false }
		SystemData.DragItem = { DragType = 1, TYPE_NONE = 0 }
		MobileHealthBar.OnBarLButtonDown(MOCK_ID, bWin, 0, 40, 12)
		check(MobileHealthBar._PendingDockDrag == nil, "BUG636 Case3b: item drag blocks drag arm")

		SystemData.DragItem = { DragType = 0, TYPE_NONE = 0 }
		Artemis.UILock = true
		MobileHealthBar.OnBarLButtonDown(MOCK_ID, bWin, 0, 40, 12)
		check(MobileHealthBar._PendingDockDrag == nil, "BUG636 Case3c: UILock blocks drag arm")
	end)

	DoesWindowNameExist                           = origDoes
	WindowGetScreenPosition                       = origGetPos
	WindowSetMoving                               = origSetMov
	MobileHealthBar.ExtractBar                    = origExtract
	HandleSingleLeftClkTarget                     = origSingle
	MobileHealthBar.RegisterDragMouseUpListener   = origRegL
	MobileHealthBar.UnregisterDragMouseUpListener = origUnregL
	if Artemis and Artemis.Scheduler then
		Artemis.Scheduler.Register   = origSchedReg
		Artemis.Scheduler.Unregister = origSchedUn
	end
	if SystemData then
		SystemData.MousePosition = origMousePos
		SystemData.DragItem      = origDragItem
	end
	if WindowData then WindowData.Cursor = origCursor end
	if Artemis then Artemis.UILock = origUILock end
	MobileHealthBar._PendingDockDrag       = nil
	MobileHealthBar._ActiveDragExtractedId = nil
	MobileHealthBar.hasWindow[MOCK_ID]     = nil
	MobileHealthBar.Handled[MOCK_ID]       = nil
	MobileHealthBar.windowDisabled[MOCK_ID] = nil

	if not ok23 then failures[#failures + 1] = "Case2/3 runtime error: " .. tostring(err23) end
	return (#failures == 0), failures
end

-- [BUG-641] 4-Layer Boss/Pet HP Sync Regression Self-Test:
--   1. RecoverStaleMobileStatusRef never fabricates MobName/Notoriety into {MaxHealth=0} placeholder
--   2. MobileHealthBar.FastTick rescues dropped MobileStatus.Event (100->45) & re-subscribes nil MobileStatus
--   3. DS.RefreshMobileStatusSubscription sends Unregister->Register once, preserves KnownMobileMeta & honors 3.0s cooldown
--   4. DS.WarmOnScreenMobiles restricts pre-warm to combat-critical mobiles (skips unrelated crowd mobs)
--   5. ForceReleaseMobileStatus protects own pets & live bars and stops at nil (no count+2 over-unregister)
function MobileHealthBar.RunHpSyncSelfTest()
	local failures = {}
	local function check(cond, msg)
		if not cond then
			failures[#failures + 1] = msg
		end
	end
	local DS = Artemis and Artemis.DataStore
	if not DS then
		return false, { "DataStore unavailable" }
	end

	local MOCK_BOSS   = 99964101
	local MOCK_PET    = 99964102
	local MOCK_CROWD  = 99964103
	local MOCK_UNPROT = 99964104

	local origReg      = RegisterWindowData
	local origUnreg    = UnregisterWindowData
	local origIsMob    = IsMobile
	local origDist     = GetDistanceFromPlayer
	local origAllMobs  = GetAllMobileTargets
	local origDoes     = DoesWindowNameExist
	local origGetShow  = WindowGetShowing
	local origUpdStat  = MobileHealthBar.UpdateStatus
	local origNow      = DS.Now
	local origTime     = Interface and Interface.TimeSinceLogin

	local regCounts    = {}
	local unregCounts  = {}
	local updatedIds   = {}
	local simNow       = 1000.0

	local ok, err = pcall(function()
		DS.Now = function() return simNow end
		if Interface then Interface.TimeSinceLogin = simNow end
		IsMobile = function(id)
			if id == MOCK_BOSS or id == MOCK_PET or id == MOCK_CROWD then return true end
			if id == MOCK_UNPROT then return false end
			return origIsMob and origIsMob(id) or false
		end
		GetDistanceFromPlayer = function(id)
			if id == MOCK_BOSS or id == MOCK_PET or id == MOCK_CROWD then return 6 end
			if id == MOCK_UNPROT then return 99 end
			return origDist and origDist(id) or 99
		end
		RegisterWindowData = function(t, id)
			if WindowData and WindowData.MobileStatus and t == WindowData.MobileStatus.Type then
				regCounts[id] = (regCounts[id] or 0) + 1
				WindowData.MobileStatus[id] = WindowData.MobileStatus[id]
					or { CurrentHealth = 0, MaxHealth = 0, MobName = L"", Notoriety = 0 }
				return
			end
			if origReg then return origReg(t, id) end
		end
		UnregisterWindowData = function(t, id)
			if WindowData and WindowData.MobileStatus and t == WindowData.MobileStatus.Type then
				unregCounts[id] = (unregCounts[id] or 0) + 1
				WindowData.MobileStatus[id] = nil
				return
			end
			if origUnreg then return origUnreg(t, id) end
		end
		local bossWin = MobileHealthBar.GetWindowName(MOCK_BOSS)
		DoesWindowNameExist = function(w)
			if w == bossWin then return true end
			return origDoes and origDoes(w) or false
		end
		WindowGetShowing = function(w)
			if w == bossWin then return true end
			return origGetShow and origGetShow(w) or false
		end
		MobileHealthBar.UpdateStatus = function(id)
			if id == MOCK_BOSS then
				updatedIds[id] = (updatedIds[id] or 0) + 1
				local ms = WindowData.MobileStatus[id]
				MobileHealthBar._StatusCache = MobileHealthBar._StatusCache or {}
				MobileHealthBar._StatusCache[id] = {
					cur  = ms and tonumber(ms.CurrentHealth) or 0,
					max  = ms and tonumber(ms.MaxHealth) or 0,
					vis  = 0,
					dis  = false,
					dead = false,
					noto = 1,
				}
				return
			end
			if origUpdStat then return origUpdStat(id) end
		end

		-- Case 1: RecoverStaleMobileStatusRef must NOT fabricate MobName/Notoriety into {MaxHealth=0}
		WindowData.MobileName = WindowData.MobileName or {}
		WindowData.MobileName[MOCK_BOSS] = { MobName = L"NL Boss", Notoriety = 6 }
		WindowData.MobileStatus[MOCK_BOSS] = { CurrentHealth = 0, MaxHealth = 0, MobName = L"", Notoriety = 0 }
		local entry = { awaitingAsync = true, ownedRef = true, extraRefs = 0, registeredAt = 990 }
		DS.RecoverStaleMobileStatusRef(MOCK_BOSS, entry)
		check(WindowData.MobileStatus[MOCK_BOSS].MobName == L"", "BUG641 Case1a: MobName not fabricated")
		check((tonumber(WindowData.MobileStatus[MOCK_BOSS].Notoriety) or 0) == 0, "BUG641 Case1b: Notoriety not fabricated")
		check(DS.HasValidMobileHealth(WindowData.MobileStatus[MOCK_BOSS]) == false, "BUG641 Case1c: HasValidMobileHealth==false")
		check(entry.awaitingAsync == true, "BUG641 Case1d: awaitingAsync stays true")

		-- Case 2: FastTick rescues dropped event (100 -> 45) & nil MobileStatus re-subscribes immediately
		MobileHealthBar.hasWindow[MOCK_BOSS] = true
		MobileHealthBar.windowDisabled[MOCK_BOSS] = false
		MobileHealthBar._StatusCache = MobileHealthBar._StatusCache or {}
		MobileHealthBar._StatusCache[MOCK_BOSS] = { gen = 0, cur = 100, max = 100, vis = 0, dis = false, dead = false, noto = 1 }
		WindowData.MobileStatus[MOCK_BOSS] = { CurrentHealth = 45, MaxHealth = 100, MobName = L"NL Boss", Notoriety = 6, IsDead = false }
		updatedIds[MOCK_BOSS] = 0
		MobileHealthBar.FastTick()
		check(updatedIds[MOCK_BOSS] == 1 and MobileHealthBar._StatusCache[MOCK_BOSS].cur == 45,
			"BUG641 Case2a: FastTick syncs 100->45 without event")
		WindowData.MobileStatus[MOCK_BOSS] = nil
		regCounts[MOCK_BOSS] = 0
		MobileHealthBar.FastTick()
		check((regCounts[MOCK_BOSS] or 0) >= 1 and WindowData.MobileStatus[MOCK_BOSS] ~= nil,
			"BUG641 Case2b: FastTick re-subscribes nil MobileStatus")

		-- Case 3: RefreshMobileStatusSubscription 0x34 resend + KnownMobileMeta preservation + 3.0s cooldown + 0.6s dmg stall
		DS._LastStatusRefreshAt[MOCK_BOSS] = nil
		DS._StatusRefreshGlobalTimes = {}
		DS.KnownMobileMeta[MOCK_BOSS] = nil
		WindowData.MobileStatus[MOCK_BOSS] = { CurrentHealth = 100, MaxHealth = 100, MobName = L"NL Boss", Notoriety = 6, IsDead = false }
		MobileHealthBar._StatusCache[MOCK_BOSS] = { gen = 0, cur = 100, max = 100, vis = 0, dis = false, dead = false, noto = 1 }
		regCounts[MOCK_BOSS] = 0
		unregCounts[MOCK_BOSS] = 0
		MobileHealthBar.OnMobileDamaged(MOCK_BOSS)
		simNow = 1000.7
		if Interface then Interface.TimeSinceLogin = simNow end
		MobileHealthBar.FastTick()
		check((unregCounts[MOCK_BOSS] or 0) == 1 and (regCounts[MOCK_BOSS] or 0) == 1,
			"BUG641 Case3a: 0.6s damage stall fires 1 Unregister->Register")
		check(DS.KnownMobileMeta[MOCK_BOSS] ~= nil and DS.KnownMobileMeta[MOCK_BOSS].mobName == L"NL Boss",
			"BUG641 Case3b: KnownMobileMeta preserved before reset")
		check(DS.RefreshMobileStatusSubscription(MOCK_BOSS, "cooldown_test") == false,
			"BUG641 Case3c: 3.0s per-mobile cooldown blocks immediate retry")

		-- Case 4: WarmOnScreenMobiles skips unrelated crowd mob, warms own pet
		WindowData.MobileStatus[MOCK_CROWD] = nil
		WindowData.MobileStatus[MOCK_PET] = nil
		DS.Managed.MobileStatus[MOCK_CROWD] = nil
		DS.Managed.MobileStatus[MOCK_PET] = nil
		regCounts[MOCK_CROWD] = 0
		regCounts[MOCK_PET] = 0
		if PetWindow then
			PetWindow.KnownPetLookup = PetWindow.KnownPetLookup or {}
			PetWindow.KnownPetLookup[MOCK_PET] = true
		end
		GetAllMobileTargets = function() return { MOCK_CROWD, MOCK_PET } end
		DS.WarmOnScreenMobiles(2)
		check((regCounts[MOCK_CROWD] or 0) == 0, "BUG641 Case4a: WarmOnScreenMobiles skips crowd mob")
		check((regCounts[MOCK_PET] or 0) == 1, "BUG641 Case4b: WarmOnScreenMobiles warms own pet")

		-- Case 5: ForceReleaseMobileStatus protects pet/live bar & stops immediately on nil (no count+2)
		unregCounts[MOCK_PET] = 0
		WindowData.MobileStatus[MOCK_PET] = { CurrentHealth = 50, MaxHealth = 100 }
		check(DS._ForceReleaseMobileStatus(MOCK_PET, 2) == false and (unregCounts[MOCK_PET] or 0) == 0,
			"BUG641 Case5a: protected pet never released by ForceReleaseMobileStatus")
		unregCounts[MOCK_UNPROT] = 0
		WindowData.MobileStatus[MOCK_UNPROT] = { CurrentHealth = 10, MaxHealth = 100 }
		DS._ForceReleaseMobileStatus(MOCK_UNPROT, 3)
		check((unregCounts[MOCK_UNPROT] or 0) == 1,
			"BUG641 Case5b: ForceReleaseMobileStatus stops at nil without count+2 over-unregister")
	end)

	-- Restore all originals & purge mock state
	RegisterWindowData         = origReg
	UnregisterWindowData       = origUnreg
	IsMobile                   = origIsMob
	GetDistanceFromPlayer      = origDist
	GetAllMobileTargets        = origAllMobs
	DoesWindowNameExist        = origDoes
	WindowGetShowing           = origGetShow
	MobileHealthBar.UpdateStatus = origUpdStat
	DS.Now                     = origNow
	if Interface then Interface.TimeSinceLogin = origTime end

	for _, mid in ipairs({ MOCK_BOSS, MOCK_PET, MOCK_CROWD, MOCK_UNPROT }) do
		if WindowData and WindowData.MobileStatus then WindowData.MobileStatus[mid] = nil end
		if WindowData and WindowData.MobileName then WindowData.MobileName[mid] = nil end
		if DS.Managed and DS.Managed.MobileStatus then DS.Managed.MobileStatus[mid] = nil end
		if DS.KnownMobileMeta then DS.KnownMobileMeta[mid] = nil end
		if DS._LastStatusRefreshAt then DS._LastStatusRefreshAt[mid] = nil end
		MobileHealthBar.hasWindow[mid] = nil
		MobileHealthBar.windowDisabled[mid] = nil
		if MobileHealthBar._StatusCache then MobileHealthBar._StatusCache[mid] = nil end
		if MobileHealthBar._ZeroMaxSince then MobileHealthBar._ZeroMaxSince[mid] = nil end
		if MobileHealthBar._DamageWatch then MobileHealthBar._DamageWatch[mid] = nil end
		if PetWindow and PetWindow.KnownPetLookup then PetWindow.KnownPetLookup[mid] = nil end
	end
	DS._StatusRefreshGlobalTimes = {}

	if not ok then failures[#failures + 1] = "BUG641 runtime error: " .. tostring(err) end
	return (#failures == 0), failures
end

-- [BUG-643] Dead Bonded Pet 100% Protection & Out-of-Range Extracted Pet Bar Self-Test
function MobileHealthBar.RunDeadPetAndRangeSelfTest()
	local failures = {}
	local function check(cond, msg)
		if not cond then failures[#failures + 1] = msg end
	end
	local DS = Artemis and Artemis.DataStore
	local MOCK_PET = 99964301
	local bWin = MobileHealthBar.GetWindowName(MOCK_PET)

	local origDoes       = DoesWindowNameExist
	local origGetShow    = WindowGetShowing
	local origSetShow    = WindowSetShowing
	local origSetAlpha   = WindowSetAlpha
	local origIsVis      = PetWindow and PetWindow.IsPetVisibleOnScreen
	local origGetMount   = PetWindow and PetWindow.GetMountedMobileId
	local origIsInvul    = PetWindow and PetWindow.IsInvulnerablePet
	local origSavePos    = MobileHealthBar.SaveExtractedPetPos
	local origRefresh    = DS and DS.RefreshMobileStatusSubscription
	local origIsHbEn     = IsHealthBarEnabled
	local origIsMob      = IsMobile
	local origDist       = GetDistanceFromPlayer
	local origUpdGauge   = Artemis and Artemis.UI and Artemis.UI.UpdateGauge
	local origUpdName    = MobileHealthBar.UpdateName
	local origTfIsOwnPet = Artemis and Artemis.TargetFilter and Artemis.TargetFilter.IsOwnPet

	local winShown   = true
	local winAlpha   = 1.0
	local refreshCnt = 0
	local lastGaugeCur, lastGaugeMax = nil, nil
	local mockVisible = true
	local mockMounted = 0

	local ok, err = pcall(function()
		if Artemis and Artemis.TargetFilter then
			Artemis.TargetFilter.IsOwnPet = function(id)
				if id == MOCK_PET then return true end
				return origTfIsOwnPet and origTfIsOwnPet(id) or false
			end
		end
		DoesWindowNameExist = function(w)
			if w == bWin or w == (bWin .. "HPGauge") then return true end
			return origDoes and origDoes(w) or false
		end
		WindowGetShowing = function(w)
			if w == bWin then return winShown end
			return origGetShow and origGetShow(w) or false
		end
		WindowSetShowing = function(w, s)
			if w == bWin then winShown = (s == true); return end
			if origSetShow then origSetShow(w, s) end
		end
		WindowSetAlpha = function(w, a)
			if w == bWin then winAlpha = a; return end
			if origSetAlpha then origSetAlpha(w, a) end
		end
		if PetWindow then
			PetWindow.KnownPetLookup = PetWindow.KnownPetLookup or {}
			PetWindow.KnownPetLookup[MOCK_PET] = true
			PetWindow._PetDeadState = PetWindow._PetDeadState or {}
			PetWindow._PetDeadState[MOCK_PET] = nil
			PetWindow.IsPetVisibleOnScreen = function(id)
				if id == MOCK_PET then return mockVisible end
				return origIsVis and origIsVis(id) or false
			end
			PetWindow.GetMountedMobileId = function() return mockMounted end
			PetWindow.IsInvulnerablePet = function(id)
				if id == MOCK_PET then return false end
				return origIsInvul and origIsInvul(id, false) or false
			end
		end
		MobileHealthBar.SaveExtractedPetPos = function() end
		MobileHealthBar.UpdateName = function() end
		if DS then
			DS.RefreshMobileStatusSubscription = function(id)
				if id == MOCK_PET then refreshCnt = refreshCnt + 1; return true end
				return origRefresh and origRefresh(id) or false
			end
		end
		IsHealthBarEnabled = function(id)
			if id == MOCK_PET then return mockVisible end
			return origIsHbEn and origIsHbEn(id) or false
		end
		IsMobile = function(id)
			if id == MOCK_PET then return mockVisible end
			return origIsMob and origIsMob(id) or false
		end
		GetDistanceFromPlayer = function(id)
			if id == MOCK_PET then return mockVisible and 5 or 30 end
			return origDist and origDist(id) or 99
		end
		if Artemis and Artemis.UI then
			Artemis.UI.UpdateGauge = function(name, cur, max)
				if name == (bWin .. "HPGauge") then
					lastGaugeCur = cur
					lastGaugeMax = max
					return
				end
				if origUpdGauge then origUpdGauge(name, cur, max) end
			end
		end

		MobileHealthBar.hasWindow[MOCK_PET]      = true
		MobileHealthBar.Handled[MOCK_PET]        = true
		MobileHealthBar.windowDisabled[MOCK_PET] = false
		MobileHealthBar._KnownDeadPet[MOCK_PET]  = nil
		MobileHealthBar._StatusCache             = MobileHealthBar._StatusCache or {}
		MobileHealthBar._StatusCache[MOCK_PET]   = nil
		WindowData = WindowData or {}
		WindowData.MobileStatus = WindowData.MobileStatus or {}

		-- Case 1: Dead pet (0/25, IsDead=true) goes out-of-range (NOT mounted) -> stays visible at alpha 0.52,
		-- then returns on-screen -> does NOT call RefreshMobileStatusSubscription and stays 0% DEAD
		WindowData.MobileStatus[MOCK_PET] = { CurrentHealth = 0, MaxHealth = 25, IsDead = true }
		MobileHealthBar.UpdateStatus(MOCK_PET)
		check(MobileHealthBar._KnownDeadPet[MOCK_PET] == true and lastGaugeCur == 0,
			"BUG643 Case1a: dead pet recorded in _KnownDeadPet & gauge=0")

		mockVisible = false
		mockMounted = 0
		MobileHealthBar.UpdateHealthBarState(MOCK_PET)
		check(winShown == true and math.abs(winAlpha - 0.52) < 0.02 and MobileHealthBar.windowDisabled[MOCK_PET] == true,
			"BUG643 Case1b: out-of-range extracted pet bar stays visible at alpha=0.52")

		mockVisible = true
		refreshCnt  = 0
		MobileHealthBar.UpdateHealthBarState(MOCK_PET)
		check(winShown == true and math.abs(winAlpha - 1.0) < 0.02 and refreshCnt == 0 and lastGaugeCur == 0,
			"BUG643 Case1c: dead pet return skips 0x34 reset & keeps 0% DEAD")

		-- Case 2: Dead pet receives {0/0, IsDead=false} placeholder -> MUST stay 0% (not fake 100%),
		-- then resurrection {10/25, IsDead=false} -> clears _KnownDeadPet & updates to 10/25
		WindowData.MobileStatus[MOCK_PET] = { CurrentHealth = 0, MaxHealth = 0, IsDead = false }
		MobileHealthBar._StatusCache[MOCK_PET] = nil
		MobileHealthBar.UpdateStatus(MOCK_PET)
		check(MobileHealthBar._KnownDeadPet[MOCK_PET] == true and lastGaugeCur == 0,
			"BUG643 Case2a: 0/0 placeholder does not clear _KnownDeadPet or flash 100%")

		WindowData.MobileStatus[MOCK_PET] = { CurrentHealth = 10, MaxHealth = 25, IsDead = false }
		MobileHealthBar._StatusCache[MOCK_PET] = nil
		MobileHealthBar.UpdateStatus(MOCK_PET)
		check(MobileHealthBar._KnownDeadPet[MOCK_PET] == nil and lastGaugeCur == 10 and lastGaugeMax == 25,
			"BUG643 Case2b: resurrection clears _KnownDeadPet & renders 10/25")

		-- Case 3: Mounted extracted pet -> hidden (winShown == false); unmounted out-of-range -> visible (0.52)
		mockVisible = false
		mockMounted = MOCK_PET
		MobileHealthBar.UpdateHealthBarState(MOCK_PET)
		check(winShown == false and MobileHealthBar.windowDisabled[MOCK_PET] == true,
			"BUG643 Case3: mounted extracted pet bar is hidden")

		-- [BUG-648] Case 4: Recreated window with stale _StatusCache (old _WindowGen) MUST NOT skip initial 0/25D draw!
		mockMounted = 0
		mockVisible = true
		winShown = true
		MobileHealthBar.windowDisabled[MOCK_PET] = false
		MobileHealthBar._WindowGen[MOCK_PET] = 101
		WindowData.MobileStatus[MOCK_PET] = { CurrentHealth = 0, MaxHealth = 25, IsDead = true }
		MobileHealthBar._StatusCache[MOCK_PET] = { gen = 100, cur = 0, max = 25, vis = 0, dis = false, dead = true, noto = 1 }
		lastGaugeCur, lastGaugeMax = 999, 999 -- simulate fresh bar default 100% red gauge
		MobileHealthBar.UpdateStatus(MOCK_PET)
		check(lastGaugeCur == 0 and lastGaugeMax == 25 and MobileHealthBar._StatusCache[MOCK_PET].gen == 101,
			"BUG648 Case4a: _WindowGen mismatch forces fresh 0% DEAD draw instead of skipping")

		-- UnregisterHealthBar must also clear _StatusCache[MOCK_PET] & _WindowGen[MOCK_PET]
		DoesWindowNameExist = origDoes
		MobileHealthBar.UnregisterHealthBar(bWin, MOCK_PET)
		check(MobileHealthBar._StatusCache[MOCK_PET] == nil and MobileHealthBar._WindowGen[MOCK_PET] == nil,
			"BUG648 Case4b: UnregisterHealthBar clears _StatusCache and _WindowGen")
	end)

	-- Restore originals & clean mock data
	if Artemis and Artemis.TargetFilter then
		Artemis.TargetFilter.IsOwnPet = origTfIsOwnPet
	end
	DoesWindowNameExist              = origDoes
	WindowGetShowing                 = origGetShow
	WindowSetShowing                 = origSetShow
	WindowSetAlpha                   = origSetAlpha
	if PetWindow then
		PetWindow.IsPetVisibleOnScreen = origIsVis
		PetWindow.GetMountedMobileId   = origGetMount
		PetWindow.IsInvulnerablePet    = origIsInvul
		if PetWindow.KnownPetLookup then PetWindow.KnownPetLookup[MOCK_PET] = nil end
		if PetWindow._PetDeadState then PetWindow._PetDeadState[MOCK_PET] = nil end
	end
	MobileHealthBar.SaveExtractedPetPos = origSavePos
	MobileHealthBar.UpdateName          = origUpdName
	if DS then DS.RefreshMobileStatusSubscription = origRefresh end
	IsHealthBarEnabled = origIsHbEn
	IsMobile           = origIsMob
	GetDistanceFromPlayer = origDist
	if Artemis and Artemis.UI then Artemis.UI.UpdateGauge = origUpdGauge end
	MobileHealthBar.hasWindow[MOCK_PET]      = nil
	MobileHealthBar.Handled[MOCK_PET]        = nil
	MobileHealthBar.windowDisabled[MOCK_PET] = nil
	MobileHealthBar._KnownDeadPet[MOCK_PET]  = nil
	if MobileHealthBar._WindowGen then MobileHealthBar._WindowGen[MOCK_PET] = nil end
	if MobileHealthBar._StatusCache then MobileHealthBar._StatusCache[MOCK_PET] = nil end
	if WindowData and WindowData.MobileStatus then WindowData.MobileStatus[MOCK_PET] = nil end

	if not ok then failures[#failures + 1] = "BUG643 runtime error: " .. tostring(err) end
	return (#failures == 0), failures
end
