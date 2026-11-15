----------------------------------------------------------------
-- Artemis Weapon & Racial Abilities Info Override
-- File: Modules/AbilitiesInfo.lua
--
-- Overrides Source/AbilitiesInfo.lua (kept untouched as Default UI baseline)
-- with complete 31-SPM skill requirement parameters (including Stealth 80
-- for Shadow Strike, Bushido/Ninjitsu 50 for Feint, Poisoned Weapon note
-- for Infectious Strike), safe CSV initialization, and LMC breakdown.
----------------------------------------------------------------

AbilitiesInfo = {}

AbilitiesInfo.Data = {
	[1]  = { name = "Armor Ignore",       Mana = 30 },
	[2]  = { name = "Bleed Attack",       Mana = 30 },
	[3]  = { name = "Concussion Blow",    Mana = 20 },
	[4]  = { name = "Crushing Blow",      Mana = 20 },
	[5]  = { name = "Disarm",             Mana = 20 },
	[6]  = { name = "Dismount",           Mana = 35 },
	[7]  = { name = "Double Strike",      Mana = 30 },
	[8]  = { name = "Infectious Strike",  Mana = 20 },
	[9]  = { name = "Mortal Strike",      Mana = 30 },
	[10] = { name = "Moving Shot",        Mana = 20 },
	[11] = { name = "Paralyzing Blow",    Mana = 30 },
	[12] = { name = "Shadow Strike",      Mana = 20 },
	[13] = { name = "Whirlwind Attack",   Mana = 15 },
	[14] = { name = "Riding Swipe",       Mana = 25 },
	[15] = { name = "Frenzied Whirlwind", Mana = 5  },
	[16] = { name = "Block",              Mana = 20 },
	[17] = { name = "Defense Mastery",    Mana = 20 },
	[18] = { name = "Nerve Strike",       Mana = 30 },
	[19] = { name = "Talon Strike",       Mana = 20 },
	[20] = { name = "Feint",              Mana = 30 },
	[21] = { name = "Dual Wield",         Mana = 20 },
	[22] = { name = "Double Shot",        Mana = 35 },
	[23] = { name = "Armor Pierce",       Mana = 30 },
	[24] = { name = "Bladeweave",         Mana = 15 },
	[25] = { name = "Force Arrow",        Mana = 20 },
	[26] = { name = "Lightning Arrow",    Mana = 15 },
	[27] = { name = "Psychic Attack",     Mana = 25 },
	[28] = { name = "Serpent Arrow",      Mana = 25 },
	[29] = { name = "Force of Nature",    Mana = 30 },
	[30] = { name = "Infused Throw",      Mana = 25 },
	[31] = { name = "Mystic Arc",         Mana = 20 },
}

AbilitiesInfo.MessageToID = {
	[1060077] = 1,  -- The blow penetrated your armor!
	[1060160] = 2,  -- You are bleeding!
	[1060166] = 3,  -- You feel disoriented!
	[1060091] = 4,  -- You take extra damage from the crushing attack!
	[1060093] = 5,  -- Your weapon has been disarmed!
	[1060083] = 6,  -- You fall off of your mount and take damage!
	[1060085] = 7,  -- Your attacker strikes with lightning speed!
	[1060081] = 8,  -- The poison seems extra effective!
	[1060087] = 9,  -- You have been mortally wounded!
	-- NO MOVING SHOT
	[1060164] = 11, -- The attack has temporarily paralyzed you!
	[1060079] = 12, -- You are dazed by the attack and your attacker vanishes!
	[1060162] = 13, -- You are struck by the whirling attack and take damage!
	-- NO RIDING SWIPE
	-- NO FRENZIED WHIRLWIND
	[1063346] = 16, -- Your attack was blocked!
	-- NO DEFENSE MASTERY
	[1063357] = 18, -- Your attacker dealt a crippling nerve strike!
	[1063359] = 19, -- Your attacker delivers a talon strike!
	[1063361] = 20, -- You were deceived by an attacker's feint!
	-- NO DUAL WIELD
	[1063349] = 22, -- You're attacked with a barrage of shots!
	[1063351] = 23, -- Your attacker pierced your armor!
	-- NO BLADEWEAVE
	[1074382] = 25, -- You are struck by a force arrow!
	-- NO LIGHTNING ARROW
	[1074384] = 27, -- Your mind is attacked by psychic force!
	-- NO SERPENT ARROW
	[1074375] = 29, -- You are assaulted with great force!
	[1149564] = 30, -- You are struck by the infused projectile and take damage!
	[1149566] = 31, -- You take extra damage from the mystic arc!
}

-- Structured extra skill / item requirement parameters for all 31 Weapon Special Moves
AbilitiesInfo.ExtraSkillReq = {
	[8]  = { mode = "note",                min = 0,  shortTag = "要:塗布毒", failBadge = nil,        desc = "武器への毒塗布が必要 (高Lv毒は毒スキル参照)" },
	[12] = { mode = "stealth",             min = 80, shortTag = "隠密80",    failBadge = "[要隠密80]", desc = "隠密 (Stealth) 80.0 以上" },
	[14] = { mode = "bushido",             min = 50, shortTag = "武士50",    failBadge = "[要武士50]", desc = "武士道 50.0 以上" },
	[15] = { mode = "bushido_or_ninjitsu", min = 50, shortTag = "武/忍50",   failBadge = "[要武/忍50]", desc = "武士道または忍術 50.0 以上" },
	[16] = { mode = "bushido_or_ninjitsu", min = 50, shortTag = "武/忍50",   failBadge = "[要武/忍50]", desc = "武士道または忍術 50.0 以上" },
	[17] = { mode = "bushido_or_ninjitsu", min = 50, shortTag = "武/忍50",   failBadge = "[要武/忍50]", desc = "武士道または忍術 50.0 以上" },
	[18] = { mode = "bushido",             min = 50, shortTag = "武士50",    failBadge = "[要武士50]", desc = "武士道 50.0 以上" },
	[19] = { mode = "ninjitsu",            min = 50, shortTag = "忍術50",    failBadge = "[要忍術50]", desc = "忍術 50.0 以上" },
	[20] = { mode = "bushido_or_ninjitsu", min = 50, shortTag = "武/忍50",   failBadge = "[要武/忍50]", desc = "武士道または忍術 50.0 以上" },
	[21] = { mode = "ninjitsu",            min = 50, shortTag = "忍術50",    failBadge = "[要忍術50]", desc = "忍術 50.0 以上" },
	[22] = { mode = "bushido_or_ninjitsu", min = 50, shortTag = "武/忍50",   failBadge = "[要武/忍50]", desc = "武士道または忍術 50.0 以上" },
	[23] = { mode = "bushido_or_ninjitsu", min = 50, shortTag = "武/忍50",   failBadge = "[要武/忍50]", desc = "武士道または忍術 50.0 以上" },
}

function AbilitiesInfo.isPrimary(abilityId)
	return EquipmentData and EquipmentData.CurrentWeaponAbilities and (abilityId == EquipmentData.CurrentWeaponAbilities[1])
end

function AbilitiesInfo.RequiresBushido(abilityId)
	local req = AbilitiesInfo.ExtraSkillReq[abilityId]
	return (req ~= nil and req.mode == "bushido")
end

function AbilitiesInfo.RequiresNinjitsu(abilityId)
	local req = AbilitiesInfo.ExtraSkillReq[abilityId]
	return (req ~= nil and req.mode == "ninjitsu")
end

function AbilitiesInfo.RequiresBushidoOrNinjitsu(abilityId)
	local req = AbilitiesInfo.ExtraSkillReq[abilityId]
	return (req ~= nil and req.mode == "bushido_or_ninjitsu")
end

function AbilitiesInfo.RequiresStealth(abilityId)
	local req = AbilitiesInfo.ExtraSkillReq[abilityId]
	return (req ~= nil and req.mode == "stealth")
end

function AbilitiesInfo.GetExtraReqInfo(abilityId)
	return abilityId and AbilitiesInfo.ExtraSkillReq[abilityId] or nil
end

function AbilitiesInfo.EnsureSkillData()
	if not WindowData then
		return false
	end
	if not WindowData.SkillsCSV or not WindowData.SkillsCSV[1] then
		if UOBuildTableFromCSV then
			pcall(UOBuildTableFromCSV, "data/gamedata/skilldata.csv", "SkillsCSV")
		end
	end
	if not WindowData.SkillsCSV or not WindowData.SkillsCSV[1] then
		return false
	end
	if WindowData.SkillDynamicData and RegisterWindowData then
		local checkIds = { 5, 9, 18, 30, 31, 39, 40, 42, 49, 50, 51, 54, 58 }
		for _, csvIdx in ipairs(checkIds) do
			local row = WindowData.SkillsCSV[csvIdx]
			local sid = row and row.ServerId
			if sid ~= nil and not WindowData.SkillDynamicData[sid] then
				pcall(RegisterWindowData, WindowData.SkillDynamicData.Type, sid)
			end
		end
	end
	return (WindowData.SkillDynamicData ~= nil)
end

local function GetTempSkillByCsvIndex(csvIdx)
	if not WindowData or not WindowData.SkillsCSV or not WindowData.SkillDynamicData then
		return 0
	end
	local row = WindowData.SkillsCSV[csvIdx]
	local sid = row and row.ServerId
	local dyn = (sid ~= nil) and WindowData.SkillDynamicData[sid] or nil
	return ((tonumber(dyn and dyn.TempSkillValue) or 0) / 10.0)
end

function AbilitiesInfo.IsExtraSkillMet(abilityId)
	local req = abilityId and AbilitiesInfo.ExtraSkillReq[abilityId] or nil
	if not req or req.mode == "note" then
		return true
	end
	if not AbilitiesInfo.EnsureSkillData() then
		return true
	end
	if req.mode == "stealth" then
		return GetTempSkillByCsvIndex(49) >= req.min
	elseif req.mode == "bushido" then
		return GetTempSkillByCsvIndex(9) >= req.min
	elseif req.mode == "ninjitsu" then
		return GetTempSkillByCsvIndex(39) >= req.min
	elseif req.mode == "bushido_or_ninjitsu" then
		return (GetTempSkillByCsvIndex(9) >= req.min) or (GetTempSkillByCsvIndex(39) >= req.min)
	end
	return true
end

function AbilitiesInfo.GetLmcBreakdown()
	AbilitiesInfo.EnsureSkillData()
	local itemLmc = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus["LowerManaCost"])) or 0
	local total = GetTempSkillByCsvIndex(50)
		+ GetTempSkillByCsvIndex(31)
		+ GetTempSkillByCsvIndex(18)
		+ GetTempSkillByCsvIndex(5)
		+ GetTempSkillByCsvIndex(40)
		+ GetTempSkillByCsvIndex(30)
		+ GetTempSkillByCsvIndex(49)
		+ GetTempSkillByCsvIndex(42)
		+ GetTempSkillByCsvIndex(9)
		+ GetTempSkillByCsvIndex(39)
		+ GetTempSkillByCsvIndex(54)
	local skillBonus = 0
	if total >= 300 then
		skillBonus = 10
	elseif total >= 200 then
		skillBonus = 5
	end
	return itemLmc, skillBonus, total
end

local function CheckWeaponHandProps(propList, mainReq, sworSkill, maceSkill, fenceSkill, archSkill, throSkill)
	if not propList then
		return true
	end
	local ubws = false
	for i = 1, table.getn(propList) do
		if propList[i] == 1060400 then -- Use Best Weapon Skill
			ubws = true
			break
		end
	end
	if ubws then
		if fenceSkill < mainReq and sworSkill < mainReq and maceSkill < mainReq then
			return false
		end
		return true
	end
	for i = 1, table.getn(propList) do
		local tid = propList[i]
		if tid == 1112075 then -- throwing
			if throSkill < mainReq then return false end
		elseif tid == 1061172 then -- swords
			if sworSkill < mainReq then return false end
		elseif tid == 1061173 then -- mace
			if maceSkill < mainReq then return false end
		elseif tid == 1061174 then -- fencing
			if fenceSkill < mainReq then return false end
		elseif tid == 1061175 then -- archery
			if archSkill < mainReq then return false end
		end
	end
	return true
end

function AbilitiesInfo.EvaluateRequirements(abilityId, forcedSlotIndex)
	if not abilityId then
		return false, "[不可]"
	end
	if not AbilitiesInfo.EnsureSkillData() then
		return true, nil
	end

	local playerId  = WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId
	local paperdoll = (playerId and WindowData.Paperdoll) and WindowData.Paperdoll[playerId] or nil

	local sworSkillLevel    = GetTempSkillByCsvIndex(50)
	local maceSkillLevel    = GetTempSkillByCsvIndex(31)
	local fenceSkillLevel   = GetTempSkillByCsvIndex(18)
	local archSkillLevel    = GetTempSkillByCsvIndex(5)
	local throSkillLevel    = GetTempSkillByCsvIndex(54)
	local tactSkillLevel    = GetTempSkillByCsvIndex(51)
	local bushSkillLevel    = GetTempSkillByCsvIndex(9)
	local ninjSkillLevel    = GetTempSkillByCsvIndex(39)
	local stealthSkillLevel = GetTempSkillByCsvIndex(49)
	local wresSkillLevel    = GetTempSkillByCsvIndex(58)

	local mainSlotId = paperdoll and paperdoll[4] and paperdoll[4].slotId or 0
	local offSlotId  = paperdoll and paperdoll[10] and paperdoll[10].slotId or 0
	local propMhand  = (mainSlotId ~= 0 and ItemProperties and ItemProperties.GetObjectPropertiesTid) and ItemProperties.GetObjectPropertiesTid(mainSlotId, nil, "Abilities Info - check main hand") or nil
	local propOhand  = (offSlotId ~= 0 and ItemProperties and ItemProperties.GetObjectPropertiesTid) and ItemProperties.GetObjectPropertiesTid(offSlotId, nil, "Abilities Info - check off-hand") or nil

	local mainReq = 70
	if forcedSlotIndex == 2 or (forcedSlotIndex ~= 1 and not AbilitiesInfo.isPrimary(abilityId)) then
		mainReq = 90
	end
	local baseFailBadge = string.format("[要スキル%d]", mainReq)

	-- 1. Unarmed Wrestling or Tactics/Bushido/Ninjitsu base threshold
	if mainSlotId == 0 and offSlotId == 0 then
		if wresSkillLevel < mainReq then
			return false, baseFailBadge
		end
	elseif tactSkillLevel < mainReq and bushSkillLevel < mainReq and ninjSkillLevel < mainReq then
		return false, baseFailBadge
	end

	-- 2. Equipped weapon required skill (70 / 90)
	if paperdoll then
		if propMhand then
			if not CheckWeaponHandProps(propMhand, mainReq, sworSkillLevel, maceSkillLevel, fenceSkillLevel, archSkillLevel, throSkillLevel) then
				return false, baseFailBadge
			end
		elseif propOhand then
			if not CheckWeaponHandProps(propOhand, mainReq, sworSkillLevel, maceSkillLevel, fenceSkillLevel, archSkillLevel, throSkillLevel) then
				return false, baseFailBadge
			end
		end
	end

	-- 3. Ability-specific extra skill requirement (Stealth 80 / Bushido 50 / Ninjitsu 50)
	local extra = AbilitiesInfo.ExtraSkillReq[abilityId]
	if extra then
		if extra.mode == "stealth" and stealthSkillLevel < extra.min then
			return false, extra.failBadge
		elseif extra.mode == "bushido" and bushSkillLevel < extra.min then
			return false, extra.failBadge
		elseif extra.mode == "ninjitsu" and ninjSkillLevel < extra.min then
			return false, extra.failBadge
		elseif extra.mode == "bushido_or_ninjitsu" and bushSkillLevel < extra.min and ninjSkillLevel < extra.min then
			return false, extra.failBadge
		end
	end

	return true, nil
end

function AbilitiesInfo.CanUse(abilityId)
	local ok = AbilitiesInfo.EvaluateRequirements(abilityId, nil)
	return ok
end

function AbilitiesInfo.GetRequirementFailureBadge(abilityId, slotIndex)
	local ok, badge = AbilitiesInfo.EvaluateRequirements(abilityId, slotIndex)
	if ok then
		return nil
	end
	return badge
end

function AbilitiesInfo.GetManaCost(abilityId, ignorePenalty)
	if not abilityId or not AbilitiesInfo.Data[abilityId] then
		return
	end

	local manaCost = AbilitiesInfo.Data[abilityId].Mana
	local itemLmc, skillBonus = AbilitiesInfo.GetLmcBreakdown()
	local lmcRatio = (itemLmc + skillBonus) / 100.0
	if not ignorePenalty and Interface and (tonumber(Interface.LastSpecialMoveTime) or 0) > 0 then
		manaCost = manaCost * 2
	end
	return math.max(1, math.ceil(manaCost - math.floor(manaCost * lmcRatio)))
end
