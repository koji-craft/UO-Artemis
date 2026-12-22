----------------------------------------------------------------
-- Artemis High-Resolution Open-Book Spellbook System
-- File: Modules/Spellbook.lua (Priority Override of Source/Spellbook.lua)
--
-- Covers all 8 UO Spellbook schools with bespoke 760x500 (1:1 scale)
-- 32-bit BGRA top-down open-book bindings & warm antique parchment UI:
--   1:   Magery        (artemis_book_magery)
--   101: Necromancy    (artemis_book_necro)
--   201: Chivalry      (artemis_book_chivalry + 3D Tithing readout/drag)
--   401: Bushido       (artemis_book_bushido)
--   501: Ninjitsu      (artemis_book_ninjitsu)
--   601: Spellweaving  (artemis_book_weaving)
--   678: Mysticism     (artemis_book_mysticism)
--   701: Mastery       (artemis_book_mastery + pooled Index/Active + Switch btn)
----------------------------------------------------------------

Spellbook = {}

----------------------------------------------------------------
-- Constants & Mastery Tables
----------------------------------------------------------------

Spellbook.BOOK_W = 760
Spellbook.BOOK_H = 500
Spellbook.MAX_CACHED_CLOSED_BOOKS = 3

Spellbook.uniqueOrdinals = { L"st", L"nd", L"rd" }
Spellbook.bardMasteries = { GetStringFromTid(1044082), GetStringFromTid(1044069), GetStringFromTid(1044075) }

Spellbook.TID = { Active = 1156227, Index = 1156226, Passive = 1112232 }

Spellbook.TID_MASTERY_DISCORD       = 1151945
Spellbook.TID_MASTERY_PROVOCATION   = 1151946
Spellbook.TID_MASTERY_PEACEMAKING   = 1151947
Spellbook.TID_MASTERY_MAGERY        = 1155771
Spellbook.TID_MASTERY_MYSTICISM     = 1155772
Spellbook.TID_MASTERY_NECRO         = 1155773
Spellbook.TID_MASTERY_SPELLWEAVING  = 1155774
Spellbook.TID_MASTERY_BUSHIDO       = 1155775
Spellbook.TID_MASTERY_CHIVALRY      = 1155776
Spellbook.TID_MASTERY_NINJITSU      = 1155777
Spellbook.TID_MASTERY_FENCING       = 1155778
Spellbook.TID_MASTERY_MACE          = 1155779
Spellbook.TID_MASTERY_SWORDS        = 1155780
Spellbook.TID_MASTERY_THROWING      = 1155781
Spellbook.TID_MASTERY_PARRY         = 1155782
Spellbook.TID_MASTERY_POISON        = 1155783
Spellbook.TID_MASTERY_WRESTILING    = 1155784
Spellbook.TID_MASTERY_ANIMAL_TAMING = 1155785
Spellbook.TID_MASTERY_ARCHERY       = 1155786

Spellbook.MASTERY_COUNT = 45
Spellbook.ActiveMastery = 0
Spellbook.MasteryBookTIDs = {
	Spellbook.TID_MASTERY_PROVOCATION,
	Spellbook.TID_MASTERY_PEACEMAKING,
	Spellbook.TID_MASTERY_DISCORD,
	Spellbook.TID_MASTERY_MAGERY,
	Spellbook.TID_MASTERY_MYSTICISM,
	Spellbook.TID_MASTERY_NECRO,
	Spellbook.TID_MASTERY_SPELLWEAVING,
	Spellbook.TID_MASTERY_BUSHIDO,
	Spellbook.TID_MASTERY_CHIVALRY,
	Spellbook.TID_MASTERY_NINJITSU,
	Spellbook.TID_MASTERY_FENCING,
	Spellbook.TID_MASTERY_MACE,
	Spellbook.TID_MASTERY_SWORDS,
	Spellbook.TID_MASTERY_THROWING,
	Spellbook.TID_MASTERY_PARRY,
	Spellbook.TID_MASTERY_POISON,
	Spellbook.TID_MASTERY_WRESTILING,
	Spellbook.TID_MASTERY_ANIMAL_TAMING,
	Spellbook.TID_MASTERY_ARCHERY,
}
Spellbook.MAX_MASTERY_SPELL_COUNT = 3

Spellbook.ActiveMasteryIndex = {
	[1151945] = { SpellA = 705, SpellB = 706, Passive = 0 },
	[1151946] = { SpellA = 701, SpellB = 702, Passive = 0 },
	[1151947] = { SpellA = 703, SpellB = 704, Passive = 0 },
	[1155771] = { SpellA = 707, SpellB = 708, Passive = 715 },
	[1155772] = { SpellA = 709, SpellB = 710, Passive = 715 },
	[1155773] = { SpellA = 711, SpellB = 712, Passive = 715 },
	[1155774] = { SpellA = 713, SpellB = 714, Passive = 715 },
	[1155775] = { SpellA = 716, SpellB = 717, Passive = 718 },
	[1155776] = { SpellA = 719, SpellB = 720, Passive = 718 },
	[1155777] = { SpellA = 721, SpellB = 722, Passive = 718 },
	[1155778] = { SpellA = 725, SpellB = 726, Passive = 733 },
	[1155779] = { SpellA = 727, SpellB = 728, Passive = 733 },
	[1155780] = { SpellA = 729, SpellB = 730, Passive = 733 },
	[1155781] = { SpellA = 731, SpellB = 732, Passive = 718 },
	[1155782] = { SpellA = 734, SpellB = 735, Passive = 736 },
	[1155783] = { SpellA = 737, SpellB = 738, Passive = 739 },
	[1155784] = { SpellA = 740, SpellB = 741, Passive = 742 },
	[1155785] = { SpellA = 743, SpellB = 744, Passive = 745 },
	[1155786] = { SpellA = 723, SpellB = 724, Passive = 733 },
}

Spellbook.PassiveSpellSet = {
	[715] = true,
	[718] = true,
	[733] = true,
	[736] = true,
	[739] = true,
	[742] = true,
	[745] = true,
}

Spellbook.UpdateMasteryBook = 0
Spellbook.baseTid = 1028319

Spellbook.numSpellsPerTab = {
	[1]    = 8, -- Magery
	[101]  = 8, -- Necromancy
	[201]  = 8, -- Chivalry
	[401]  = 8, -- Bushido
	[501]  = 8, -- Ninjitsu
	[601]  = 8, -- Spellweaving
	[678]  = 8, -- Mysticism
	[701]  = 8, -- Mastery / Bard
	[1001] = 8, -- Weapons Abilities fallback
}

Spellbook.MAX_SPELLS_PER_TAB = 8
Spellbook.tithId = 44
Spellbook.OpenSpellbooks = Spellbook.OpenSpellbooks or {}

----------------------------------------------------------------
-- Warm Antique Parchment Palette (Unified with Runebook & Atlas)
----------------------------------------------------------------
local PAL = {
	inkPrimary       = { r = 42,  g = 20,  b = 4 },
	inkHover         = { r = 24,  g = 8,   b = 0 },
	inkMantra        = { r = 46,  g = 88,  b = 34 },
	inkSubtle        = { r = 104, g = 66,  b = 26 },
	inkUnowned       = { r = 140, g = 116, b = 86 },
	ruleLine         = { r = 148, g = 108, b = 58,  a = 0.48 },
	rowRuleLine      = { r = 156, g = 118, b = 68,  a = 0.24 },

	rowHoverBg       = { r = 228, g = 182, b = 88,  a = 0.44 },
	rowHoverBorder   = { r = 168, g = 106, b = 28,  a = 0.86 },

	iconBorder       = { r = 138, g = 96,  b = 44,  a = 0.88 },
	iconBorderDim    = { r = 154, g = 128, b = 96,  a = 0.45 },
	iconBg           = { r = 46,  g = 30,  b = 16,  a = 0.90 },
	iconBgDim        = { r = 188, g = 168, b = 138, a = 0.36 },
	iconAlert        = { r = 246, g = 198, b = 62,  a = 0.92 },

	tabIdleBg        = { r = 234, g = 212, b = 170, a = 0.62 },
	tabIdleBorder    = { r = 158, g = 116, b = 56,  a = 0.76 },
	tabIdleText      = { r = 64,  g = 32,  b = 8 },

	tabActiveBg      = { r = 224, g = 172, b = 68,  a = 0.90 },
	tabActiveBorder  = { r = 158, g = 92,  b = 14,  a = 0.96 },
	tabActiveText    = { r = 26,  g = 8,   b = 0 },

	tabHoverBg       = { r = 238, g = 196, b = 106, a = 0.86 },
	tabHoverBorder   = { r = 172, g = 106, b = 22,  a = 0.94 },

	navDisabledBg    = { r = 226, g = 210, b = 182, a = 0.24 },
	navDisabledBord  = { r = 158, g = 128, b = 88,  a = 0.34 },
	navDisabledText  = { r = 140, g = 116, b = 86 },

	lockOffBg        = { r = 98,  g = 68,  b = 38,  a = 0.86 },
	lockOffBorder    = { r = 182, g = 138, b = 68,  a = 0.92 },
	lockOffHoverBg   = { r = 122, g = 86,  b = 46,  a = 0.94 },
	lockOffHoverBord = { r = 218, g = 170, b = 78,  a = 0.98 },

	lockOnBg         = { r = 136, g = 82,  b = 22,  a = 0.90 },
	lockOnBorder     = { r = 232, g = 180, b = 58,  a = 0.96 },
	lockOnHoverBg    = { r = 158, g = 98,  b = 28,  a = 0.96 },
	lockOnHoverBord  = { r = 248, g = 202, b = 82,  a = 1.00 },

	closeBg          = { r = 148, g = 46,  b = 36,  a = 0.86 },
	closeBorder      = { r = 198, g = 126, b = 88,  a = 0.92 },
	closeHoverBg     = { r = 182, g = 52,  b = 38,  a = 0.95 },
	closeHoverBorder = { r = 238, g = 178, b = 124, a = 1.00 },

	plaqueBg         = { r = 228, g = 200, b = 148, a = 0.46 },
	plaqueBorder     = { r = 158, g = 112, b = 50,  a = 0.76 },
}

----------------------------------------------------------------
-- Per-School Open-Book Geometry & Metadata (760x500 1:1 Scale)
----------------------------------------------------------------
Spellbook.SCHOOL_META = {
	[1] = {
		tex         = "artemis_book_magery",
		title       = "魔道書 (Magery)",
		tidTitle    = 1002106,
		totalSpells = 64,
		isCircle    = true,
		lx = 78, lw = 280, rx = 402, rw = 280,
		hdrY = 40, rowY0 = 75, rowH = 67, rowGap = 5, footY = 426,
	},
	[101] = {
		tex         = "artemis_book_necro",
		title       = "ネクロマンシー呪文書",
		tidTitle    = 1061677,
		totalSpells = 17,
		lx = 78, lw = 278, rx = 402, rw = 278,
		hdrY = 42, rowY0 = 75, rowH = 67, rowGap = 5, footY = 425,
	},
	[201] = {
		tex         = "artemis_book_chivalry",
		title       = "騎士道呪文書",
		tidTitle    = 1061666,
		totalSpells = 10,
		hasTithing  = true,
		lx = 78, lw = 276, rx = 402, rw = 276,
		hdrY = 42, rowY0 = 75, rowH = 67, rowGap = 5, footY = 425,
	},
	[401] = {
		tex         = "artemis_book_bushido",
		title       = "武士道の書",
		tidTitle    = 1070814,
		totalSpells = 6,
		lx = 76, lw = 282, rx = 402, rw = 282,
		hdrY = 40, rowY0 = 78, rowH = 72, rowGap = 8, footY = 426,
	},
	[501] = {
		tex         = "artemis_book_ninjitsu",
		title       = "忍術の書",
		tidTitle    = 1070815,
		totalSpells = 8,
		lx = 78, lw = 280, rx = 402, rw = 280,
		hdrY = 44, rowY0 = 78, rowH = 70, rowGap = 7, footY = 425,
	},
	[601] = {
		tex         = "artemis_book_weaving",
		title       = "織成呪文書",
		tidTitle    = 1031600,
		totalSpells = 16,
		lx = 86, lw = 268, rx = 402, rw = 268,
		hdrY = 42, rowY0 = 75, rowH = 67, rowGap = 5, footY = 425,
	},
	[678] = {
		tex         = "artemis_book_mysticism",
		title       = "神秘呪文書",
		tidTitle    = 1031677,
		totalSpells = 16,
		lx = 88, lw = 266, rx = 402, rw = 264,
		hdrY = 44, rowY0 = 75, rowH = 67, rowGap = 5, footY = 424,
	},
	[701] = {
		tex         = "artemis_book_mastery",
		title       = "マスタリー索引",
		rightTitle  = "発動中マスタリー",
		tidTitle    = 1028794,
		isMastery   = true,
		lx = 82, lw = 272, rx = 402, rw = 270,
		hdrY = 42, rowY0 = 74, rowH = 54, rowGap = 2, footY = 418,
	},
	[1001] = {
		tex         = "artemis_book_mastery",
		title       = "ウェポンアビリティ",
		tidTitle    = 1044566,
		totalSpells = 32,
		lx = 82, lw = 272, rx = 402, rw = 270,
		hdrY = 42, rowY0 = 75, rowH = 67, rowGap = 5, footY = 425,
	},
}

Interface = Interface or {}
Interface.DestroyWindowOnClose = Interface.DestroyWindowOnClose or {}

local function LoadSavedForceNum(key, fallback)
	if Interface and Interface.LoadNumber then
		local ok, v = pcall(Interface.LoadNumber, key, fallback)
		if ok and type(v) == "number" then
			return v
		end
	end
	return fallback
end

local function SaveForceNum(key, val)
	if Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, key, val)
	end
end

Interface.ForceEnchant      = Interface.ForceEnchant      or LoadSavedForceNum("Artemis_ForceEnchant", 0)
Interface.ForceFamiliar     = Interface.ForceFamiliar     or LoadSavedForceNum("Artemis_ForceFamiliar", 0)
Interface.ForceAnimal       = Interface.ForceAnimal       or LoadSavedForceNum("Artemis_ForceAnimal", 0)
Interface.ForceSpellTrigger = Interface.ForceSpellTrigger or LoadSavedForceNum("Artemis_ForceSpellTrigger", 0)
Interface.ForcePolymorph    = Interface.ForcePolymorph    or LoadSavedForceNum("Artemis_ForcePolymorph", 0)

Spellbook.LastMasteryBookId = Spellbook.LastMasteryBookId or LoadSavedForceNum("Artemis_LastMasteryBookId", 0)

local function RecordLastMasteryBookId(id)
	local numId = tonumber(id) or 0
	if numId <= 0 then return end
	Spellbook.LastMasteryBookId = numId
	if Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, "Artemis_LastMasteryBookId", numId)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		pcall(Artemis.DataStore.SaveNumber, "Artemis_LastMasteryBookId", numId)
	end
end

Spellbook.Init = false
Spellbook.AnimWin = ""
Spellbook.startStart = false
Spellbook.endStart = false
Spellbook.delta = 0

----------------------------------------------------------------
-- Internal Helpers (UTF-8 Safe Text, Styling, Position Lock, Pool GC)
----------------------------------------------------------------

local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	return StringToWString(tostring(str or ""))
end

local function ApplyRectColor(winName, col)
	if not winName or not col or not DoesWindowNameExist(winName) then return end
	WindowSetTintColor(winName, col.r or 255, col.g or 255, col.b or 255)
	WindowSetAlpha(winName, col.a or 1.0)
end

local function ApplyHeaderBtnVisual(btnWin, bgCol, borderCol, textCol)
	if not btnWin or not DoesWindowNameExist(btnWin) then return end
	ApplyRectColor(btnWin .. "BG", bgCol)
	ApplyRectColor(btnWin .. "Border", borderCol)
	if textCol and DoesWindowNameExist(btnWin .. "Label") then
		LabelSetTextColor(btnWin .. "Label", textCol.r or 42, textCol.g or 20, textCol.b or 4)
	end
end

local function SetupHeaderIconButton(btnWin, w, h, iconTex, iconSz, labelStr, fontScale)
	if not btnWin or not DoesWindowNameExist(btnWin) then return end
	WindowSetDimensions(btnWin, w, h)
	local iconWin = btnWin .. "Icon"
	local lblWin  = btnWin .. "Label"
	if iconTex and iconTex ~= "" then
		if DoesWindowNameExist(iconWin) then
			WindowSetDimensions(iconWin, iconSz, iconSz)
			DynamicImageSetTexture(iconWin, iconTex, 0, 0)
			DynamicImageSetTextureDimensions(iconWin, 64, 64)
			DynamicImageSetTextureScale(iconWin, 1.0)
			WindowSetTintColor(iconWin, 255, 255, 255)
			WindowSetAlpha(iconWin, 1.0)
			WindowSetShowing(iconWin, true)
		end
		if DoesWindowNameExist(lblWin) then
			LabelSetText(lblWin, L"")
			WindowSetShowing(lblWin, false)
		end
	else
		if DoesWindowNameExist(iconWin) then
			WindowSetShowing(iconWin, false)
		end
		if DoesWindowNameExist(lblWin) then
			WindowSetDimensions(lblWin, math.max(8, w - 4), math.max(8, h - 2))
			WindowSetScale(lblWin, (WindowGetScale(btnWin) or 1.0) * (fontScale or 0.84))
			LabelSetText(lblWin, W(labelStr or ""))
			WindowSetShowing(lblWin, true)
		end
	end
end

local function GetSchoolMeta(firstSpellNum)
	return Spellbook.SCHOOL_META[tonumber(firstSpellNum) or 1] or Spellbook.SCHOOL_META[1]
end

local function GetDialogFromActive()
	local active = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if active and string.find(active, "^Spellbook_%d+$") then
		return active
	end
	local dlg = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog()
	if dlg and string.find(dlg, "^Spellbook_%d+") then
		local baseId = string.match(dlg, "^(Spellbook_%d+)")
		if baseId and DoesWindowNameExist(baseId) then
			return baseId
		end
		return dlg
	end
	if active then
		local baseId = string.match(active, "^(Spellbook_%d+)")
		if baseId and DoesWindowNameExist(baseId) then
			return baseId
		end
	end
	return dlg
end

local function GetPosLockKey(firstSpellNum)
	return "ArtemisSpellbook_PosLock_" .. tostring(firstSpellNum or 0)
end

local function IsSchoolPosLocked(firstSpellNum)
	if not firstSpellNum or firstSpellNum <= 0 then return false end
	if Interface and Interface.LoadBoolean then
		local ok, v = pcall(Interface.LoadBoolean, GetPosLockKey(firstSpellNum), false)
		if ok then return v == true end
	end
	return false
end

local function SetSchoolPosLocked(firstSpellNum, locked)
	if not firstSpellNum or firstSpellNum <= 0 then return end
	if Interface and Interface.SaveBoolean then
		pcall(Interface.SaveBoolean, GetPosLockKey(firstSpellNum), locked == true)
	end
end

function Spellbook.SyncPosLockButton(dialogWin, isHovered)
	if not dialogWin or not DoesWindowNameExist(dialogWin) then return end
	local id = WindowGetId(dialogWin)
	local data = id and WindowData.Spellbook and WindowData.Spellbook[id]
	local firstNum = (data and data.firstSpellNum) or (Spellbook[id] and Spellbook[id].firstSpellNum) or 1
	local locked = IsSchoolPosLocked(firstNum)

	WindowSetMovable(dialogWin, not locked)

	local btn = dialogWin .. "BtnPosLock"
	if DoesWindowNameExist(btn) then
		SetupHeaderIconButton(btn, 21, 21, locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked", 15, nil, nil)
		if locked then
			ApplyHeaderBtnVisual(btn, isHovered and PAL.lockOnHoverBg or PAL.lockOnBg, isHovered and PAL.lockOnHoverBord or PAL.lockOnBorder)
		else
			ApplyHeaderBtnVisual(btn, isHovered and PAL.lockOffHoverBg or PAL.lockOffBg, isHovered and PAL.lockOffBorder or PAL.lockOffBorder)
		end
	end
end

local function SaveBookPositionForSchool(dialogWin)
	if not dialogWin or not DoesWindowNameExist(dialogWin) then return end
	local id = WindowGetId(dialogWin)
	local firstNum = (Spellbook[id] and Spellbook[id].firstSpellNum)
		or (id and WindowData.Spellbook and WindowData.Spellbook[id] and WindowData.Spellbook[id].firstSpellNum)
		or 0
	if firstNum > 0 then
		WindowUtils.SaveWindowPosition(dialogWin, false, "ArtemisSpellbook_" .. tostring(firstNum))
	end
	WindowUtils.SaveWindowPosition(dialogWin, false, "LEGACY_Spellbook_GUMP")
end

local function RestoreBookPositionForSchool(dialogWin, firstNum)
	if not dialogWin or not DoesWindowNameExist(dialogWin) then return end
	if firstNum and firstNum > 0 and WindowUtils.CanRestorePosition("ArtemisSpellbook_" .. tostring(firstNum)) then
		WindowUtils.RestoreWindowPosition(dialogWin, false, "ArtemisSpellbook_" .. tostring(firstNum))
	else
		WindowUtils.RestoreWindowPosition(dialogWin, false, "LEGACY_Spellbook_GUMP")
	end
end

local function EvictOldClosedSpellbooks(keepWin)
	local closedList = {}
	for winName, _ in pairs(Spellbook.OpenSpellbooks) do
		if winName ~= keepWin and DoesWindowNameExist(winName) and not WindowGetShowing(winName) then
			local bid = WindowGetId(winName)
			local closedAt = (bid and Spellbook[bid] and Spellbook[bid].closedAt) or 0
			table.insert(closedList, { win = winName, t = closedAt })
		end
	end
	if #closedList > Spellbook.MAX_CACHED_CLOSED_BOOKS then
		table.sort(closedList, function(a, b) return a.t < b.t end)
		local toEvict = #closedList - Spellbook.MAX_CACHED_CLOSED_BOOKS
		for i = 1, toEvict do
			local targetWin = closedList[i].win
			if DoesWindowNameExist(targetWin) then
				DestroyWindow(targetWin)
			end
		end
	end
end

function Spellbook.CloseBook(dialogWin)
	dialogWin = dialogWin or GetDialogFromActive()
	if not dialogWin or not DoesWindowNameExist(dialogWin) then return end

	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end

	SaveBookPositionForSchool(dialogWin)
	WindowSetShowing(dialogWin, false)

	local id = WindowGetId(dialogWin)
	if id and Spellbook[id] then
		Spellbook[id].closedAt = (Interface and Interface.TimeSinceLogin) or 0
	end
	EvictOldClosedSpellbooks(dialogWin)
	if PaperdollWindow and PaperdollWindow.UpdateHeaderControls and WindowData and WindowData.PlayerStatus then
		local pid = tonumber(WindowData.PlayerStatus.PlayerId) or 0
		if pid > 0 then pcall(PaperdollWindow.UpdateHeaderControls, pid) end
	end
end

local function SetSpellRowHoverState(rowWin, isHovered)
	if not rowWin or not DoesWindowNameExist(rowWin) then return end
	local hb = rowWin .. "HoverBorder"
	local bg = rowWin .. "HoverBG"
	if DoesWindowNameExist(hb) then
		ApplyRectColor(hb, PAL.rowHoverBorder)
		WindowSetShowing(hb, isHovered == true)
	end
	if DoesWindowNameExist(bg) then
		ApplyRectColor(bg, PAL.rowHoverBg)
		WindowSetShowing(bg, isHovered == true)
	end
end

local function BuildSpellSubline(abilityId, powerword, tithingcost, minskill, manacost)
	if Spellbook.PassiveSpellSet[abilityId] then
		return W("[パッシブ (常時効果)]"), PAL.inkSubtle
	end

	if abilityId > 0 and abilityId < 65 and SpellsInfo and SpellsInfo.GetMinSkill then
		minskill = SpellsInfo.GetMinSkill(abilityId)
	elseif abilityId >= 101 and abilityId <= 200 and SpellsInfo and SpellsInfo.GetMinSkill then
		minskill = SpellsInfo.GetMinSkill(abilityId)
	end

	if powerword ~= nil and powerword ~= "" then
		if manacost and manacost > 0 then
			return StringToWString(powerword) .. W(string.format("  (MP %d)", manacost)), PAL.inkMantra
		end
		return StringToWString(powerword), PAL.inkMantra
	end

	local parts = {}
	if manacost and manacost > 0 then
		table.insert(parts, string.format("MP %d", manacost))
	end
	if tithingcost and tithingcost > 0 then
		if abilityId >= 701 then
			table.insert(parts, string.format("維持 %d", tithingcost))
		else
			table.insert(parts, string.format("奉納 %d", tithingcost))
		end
	end
	if minskill and minskill > 0 then
		table.insert(parts, string.format("必要 %.1f", minskill))
	end

	if #parts > 0 then
		return W(table.concat(parts, " / ")), PAL.inkSubtle
	end
	return L"", PAL.inkSubtle
end

local function CountOwnedSpells(data, maxCount)
	if not data or not data.spells then return 0 end
	local owned = 0
	local limit = maxCount or #data.spells
	for i = 1, limit do
		if data.spells[i] == 1 then
			owned = owned + 1
		end
	end
	return owned
end

----------------------------------------------------------------
-- Lifecycle: Initialize / Shown / Update / Shutdown
----------------------------------------------------------------

function Spellbook.Initialize()
	local this = SystemData.ActiveWindow.name
	if Spellbook.OpenSpellbooks[this] and DoesWindowNameExist(this) then
		WindowSetShowing(this, true)
		Spellbook.Init = true
		local id = WindowGetId(this)
		if id and id > 0 and Spellbook[id] then
			Spellbook[id].closedAt = nil
			if Spellbook.IsMasteryBook(id) or (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id] and tonumber(WindowData.ObjectInfo[id].objectType) == 8794) then
				RecordLastMasteryBookId(id)
				Spellbook.UpdateMasteryBook = 1
			end
			if WindowData.Spellbook[id] and WindowData.Spellbook[id].firstSpellNum and WindowData.Spellbook[id].firstSpellNum > 0 then
				WindowData.UpdateInstanceId = id
				Spellbook.UpdateSpells()
			end
		end
		if PaperdollWindow and PaperdollWindow.UpdateHeaderControls and WindowData and WindowData.PlayerStatus then
			local pid = tonumber(WindowData.PlayerStatus.PlayerId) or 0
			if pid > 0 then pcall(PaperdollWindow.UpdateHeaderControls, pid) end
		end
		return
	end

	Spellbook.Init = false
	local id = SystemData.DynamicWindowId
	WindowSetId(this, id)
	WindowSetDimensions(this, Spellbook.BOOK_W, Spellbook.BOOK_H)
	WindowUtils.RestoreWindowPosition(this, false, "LEGACY_Spellbook_GUMP")

	Spellbook[id] = {
		activeTab          = 1,
		tabsCreated        = false,
		numTabs            = 0,
		firstSpellNum      = 0,
		positionRestored   = false,
		slotOwned          = {},
		masteryPoolCreated = false,
		activeMasteryTid   = -1,
		masteryPollAccum   = 0,
	}

	Spellbook.UpdateMasteryBook = 1

	Interface.DestroyWindowOnClose[this] = true
	WindowRegisterEventHandler(this, WindowData.Spellbook.Event, "Spellbook.UpdateSpells")
	WindowRegisterEventHandler(this, WindowData.PlayerStatus.Event, "Spellbook.UpdateTithing")
	if Artemis and Artemis.DataStore and Artemis.DataStore.Acquire then
		Artemis.DataStore:Acquire("Spellbook", id, "Spellbook")
		if not Spellbook._PlayerStatusAcquired then
			Spellbook._PlayerStatusAcquired = true
			Artemis.DataStore:Acquire("PlayerStatus", 0, "Spellbook")
		end
	else
		RegisterWindowData(WindowData.Spellbook.Type, id)
		RegisterWindowData(WindowData.PlayerStatus.Type, 0)
	end
	Spellbook.OpenSpellbooks[this] = true
	Spellbook.EnsureSchedulerTasks()
	-- BUG-351: Restore persisted Spellbook scale (0.70..1.30) from Artemis.DataStore
	local savedSc = (Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber and Artemis.DataStore.LoadNumber("Artemis_Spellbook_Scale", nil)) or nil
	if savedSc and tonumber(savedSc) and tonumber(savedSc) >= 0.70 and tonumber(savedSc) <= 1.30 then
		WindowSetScale(this, tonumber(savedSc))
	else
		WindowUtils.LoadScale(this)
	end

	-- Initialize static header chrome buttons immediately
	SetupHeaderIconButton(this .. "BtnClose", 21, 21, "ui_icon_sysmon_close", 15, nil, nil)
	ApplyHeaderBtnVisual(this .. "BtnClose", PAL.closeBg, PAL.closeBorder)
	SetupHeaderIconButton(this .. "BtnPrevPage", 58, 22, nil, 0, "◀ 前頁", 0.82)
	SetupHeaderIconButton(this .. "BtnNextPage", 58, 22, nil, 0, "次頁 ▶", 0.82)
	SetupHeaderIconButton(this .. "BtnSwitchMastery", 88, 21, nil, 0, "マスタリー切替", 0.78)
	ApplyHeaderBtnVisual(this .. "BtnSwitchMastery", PAL.tabIdleBg, PAL.tabIdleBorder, PAL.tabIdleText)
	WindowSetShowing(this .. "BtnSwitchMastery", false)
	WindowSetShowing(this .. "Chrome", false)

	if WindowData.Spellbook[id] and WindowData.Spellbook[id].firstSpellNum and WindowData.Spellbook[id].firstSpellNum > 0 then
		WindowData.UpdateInstanceId = id
		Spellbook.UpdateSpells()
	end
end

function Spellbook.OnShown()
	local this = SystemData.ActiveWindow.name
	local id = WindowGetId(this)
	if id and id > 0 and Spellbook[id] then
		Spellbook[id].closedAt = nil
	end
	WindowAssignFocus(this, true)
	if Spellbook.SyncPosLockButton then
		Spellbook.SyncPosLockButton(this, false)
	end
end

function Spellbook.EnsureSchedulerTasks()
	if Spellbook._SchedulerRegistered or not (Artemis and Artemis.Scheduler and Artemis.Scheduler.Register) then
		return
	end
	Spellbook._SchedulerRegistered = true

	-- Lightweight cast icon stop check (early-returns in O(1) when no cast animation is playing)
	Artemis.Scheduler.Register("SpellbookCastAnim", "fast", function(dt)
		if not Spellbook.endStart then return end
		Spellbook.delta = (Spellbook.delta or 0) - (tonumber(dt) or 0.05)
		if Spellbook.delta <= 0 then
			if Spellbook.AnimWin and DoesWindowNameExist(Spellbook.AnimWin) then
				WindowStopScaleAnimation(Spellbook.AnimWin)
				WindowSetShowing(Spellbook.AnimWin, false)
			end
			Spellbook.endStart = false
		end
	end)

	-- 1s Mastery active-school sync (replaces 60Hz per-window OnUpdate; zero work when closed)
	Artemis.Scheduler.Register("SpellbookMastery1s", "1s", function()
		if not Spellbook.OpenSpellbooks or next(Spellbook.OpenSpellbooks) == nil then
			return
		end
		for winName in pairs(Spellbook.OpenSpellbooks) do
			if DoesWindowNameExist(winName) and WindowGetShowing(winName) then
				local bid = WindowGetId(winName)
				if bid and Spellbook.IsMasteryBook(bid) and Spellbook[bid] then
					Spellbook.OnMasteryUpdate(winName, true)
				end
			end
		end
	end)
end

function Spellbook.OnUpdate()
	-- Retained as safe no-op stub; per-frame OnUpdate is removed from Modules/Spellbook.xml
end

function Spellbook.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	local this = SystemData.ActiveWindow.name
	local id = WindowGetId(this)
	SaveBookPositionForSchool(this)
	if id and id > 0 then
		for i = 1, Spellbook.MAX_SPELLS_PER_TAB do
			local btnName = "Spellbook_" .. id .. "TabWindowButton" .. i
			if HotbarSystem and HotbarSystem.UnregisterSpellIcon then
				HotbarSystem.UnregisterSpellIcon(btnName)
			end
		end
		if Spellbook[id] and Spellbook[id].legacyTextureId then
			ReleaseGumpArt(Spellbook[id].legacyTextureId)
		end
		if Artemis and Artemis.DataStore and Artemis.DataStore.Release then
			Artemis.DataStore:Release("Spellbook", id, "Spellbook")
		else
			UnregisterWindowData(WindowData.Spellbook.Type, id)
		end
		Spellbook[id] = nil
	end
	Spellbook.OpenSpellbooks[this] = nil
	Interface.DestroyWindowOnClose[this] = nil
end

----------------------------------------------------------------
-- MouseWheel: Page Turn (Normal) / Scale (Ctrl+Wheel)
----------------------------------------------------------------

function Spellbook.SetBookScale(dialogWin, newScale)
	if not dialogWin or not DoesWindowNameExist(dialogWin) then return end
	local s = math.floor(((tonumber(newScale) or 1.0) * 20) + 0.5) / 20
	s = math.max(0.70, math.min(1.30, s))
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_Spellbook_Scale", s)
	end
	for openWin, _ in pairs(Spellbook.OpenSpellbooks) do
		if DoesWindowNameExist(openWin) then
			WindowSetScale(openWin, s)
			SetupHeaderIconButton(openWin .. "BtnPrevPage", 58, 22, nil, 0, "◀ 前頁", 0.82)
			SetupHeaderIconButton(openWin .. "BtnNextPage", 58, 22, nil, 0, "次頁 ▶", 0.82)
			SetupHeaderIconButton(openWin .. "BtnSwitchMastery", 88, 21, nil, 0, "マスタリー切替", 0.78)
			local oid = WindowGetId(openWin)
			if oid and oid > 0 and Spellbook[oid] then
				local fNum = Spellbook[oid].firstSpellNum or (WindowData and WindowData.Spellbook and WindowData.Spellbook[oid] and WindowData.Spellbook[oid].firstSpellNum) or 1
				if Spellbook.ApplySchoolGeometry then
					pcall(Spellbook.ApplySchoolGeometry, openWin, oid, fNum)
				end
				if Spellbook.IsMasteryBook(oid) and Spellbook.UpdateMasteryBook then
					pcall(Spellbook.UpdateMasteryBook, oid, openWin)
				elseif Spellbook.ShowTab and Spellbook[oid].activeTab then
					pcall(Spellbook.ShowTab, Spellbook[oid].activeTab, openWin)
				end
			end
		end
	end
end

function Spellbook.OnMouseWheel(x, y, delta, flags)
	local this = GetDialogFromActive()
	if not this or not DoesWindowNameExist(this) then return end

	local UI = Artemis and Artemis.UI
	local isCtrl = (UI and UI.IsCtrlWheel and UI.IsCtrlWheel(flags)) or (flags == SystemData.ButtonFlags.CONTROL)
	if isCtrl then
		if UI and UI.IsGlobalFrameLocked and UI.IsGlobalFrameLocked() then
			return
		end
		local id = WindowGetId(this)
		local firstNum = (id and Spellbook[id] and Spellbook[id].firstSpellNum)
			or (id and WindowData and WindowData.Spellbook and WindowData.Spellbook[id] and WindowData.Spellbook[id].firstSpellNum)
			or 0
		if firstNum > 0 and IsSchoolPosLocked(firstNum) then
			return
		end
		local d = tonumber(delta) or 0
		if d == 0 then return end
		local cur = tonumber(WindowGetScale(this)) or 1.0
		local step = (d > 0) and 0.05 or -0.05
		local nextSc = math.max(0.70, math.min(1.30, math.floor(((cur + step) * 20) + 0.5) / 20))
		if math.abs(nextSc - cur) >= 0.005 then
			Spellbook.SetBookScale(this, nextSc)
		end
		return
	end

	local id = WindowGetId(this)
	if not id or not Spellbook[id] or Spellbook.IsMasteryBook(id) then
		return
	end

	local numTabs = Spellbook[id].numTabs or 0
	if numTabs <= 1 then return end

	local cur = Spellbook[id].activeTab or 1
	if delta < 0 and cur < numTabs then
		Spellbook.ShowTab(cur + 1, this)
	elseif delta > 0 and cur > 1 then
		Spellbook.ShowTab(cur - 1, this)
	end
end

----------------------------------------------------------------
-- Right-Click Context Menus (Polymorph / Familiar / Animal Form / Enchant / Spell Trigger)
----------------------------------------------------------------

function Spellbook.SpellContextCallback(returnCode, param)
	if type(returnCode) ~= "string" then
		if Hotbar and Hotbar.ContextMenuCallback then
			Hotbar.ContextMenuCallback(returnCode, param)
		end
		return
	end

	local ench = string.match(returnCode, "^enchant(%d+)$")
	if ench then
		Interface.ForceEnchant = tonumber(ench) or 0
		SaveForceNum("Artemis_ForceEnchant", Interface.ForceEnchant)
		return
	end

	local fam = string.match(returnCode, "^familiar(%d+)$")
	if fam then
		Interface.ForceFamiliar = tonumber(fam) or 0
		SaveForceNum("Artemis_ForceFamiliar", Interface.ForceFamiliar)
		return
	end

	local anim = string.match(returnCode, "^animalForm(%d+)$")
	if anim then
		Interface.ForceAnimal = tonumber(anim) or 0
		SaveForceNum("Artemis_ForceAnimal", Interface.ForceAnimal)
		return
	end

	local trig = string.match(returnCode, "^spellTrigger(%d+)$")
	if trig then
		Interface.ForceSpellTrigger = tonumber(trig) or 0
		SaveForceNum("Artemis_ForceSpellTrigger", Interface.ForceSpellTrigger)
		return
	end

	local poly = string.match(returnCode, "^polymorph(%d+)$")
	if poly then
		Interface.ForcePolymorph = tonumber(poly) or 0
		SaveForceNum("Artemis_ForcePolymorph", Interface.ForcePolymorph)
		return
	end

	if Hotbar and Hotbar.ContextMenuCallback then
		Hotbar.ContextMenuCallback(returnCode, param)
	end
end

function Spellbook.SpellContext()
	local this = GetDialogFromActive()
	if not this or not DoesWindowNameExist(this) then return end
	local id = WindowGetId(this)
	local data = id and WindowData.Spellbook[id]
	if not data or not Spellbook[id] then
		Spellbook.CloseBook(this)
		return
	end

	local index = WindowGetId(SystemData.ActiveWindow.name)
	local curSpell = 0
	if Spellbook.IsMasteryBook(id) then
		curSpell = index
	else
		if not Spellbook[id].slotOwned[index] then
			Spellbook.CloseBook(this)
			return
		end
		local page = Spellbook[id].activeTab or 1
		curSpell = (page - 1) * Spellbook.numSpellsPerTab[data.firstSpellNum] + index + data.firstSpellNum - 1
	end

	local icon, serverId = GetAbilityData(curSpell)
	if serverId ~= nil then
		if serverId == 681 then
			local press = Interface.ForceEnchant
			local subMenu = {
				{ str = GetStringFromTid(1080133), flags = 0, returnCode = "enchant0", pressed = (press == 0), false },
				{ str = GetStringFromTid(1079702), flags = 0, returnCode = "enchant1", pressed = (press == 1), false },
				{ str = GetStringFromTid(1079703), flags = 0, returnCode = "enchant2", pressed = (press == 2), false },
				{ str = GetStringFromTid(1079704), flags = 0, returnCode = "enchant3", pressed = (press == 3), false },
				{ str = GetStringFromTid(1079705), flags = 0, returnCode = "enchant4", pressed = (press == 4), false },
				{ str = GetStringFromTid(1079706), flags = 0, returnCode = "enchant5", pressed = (press == 5), false },
			}
			ContextMenu.CreateLuaContextMenuItemWithString(GetStringFromTid(1080133), 0, 0, "null", false, subMenu)
		elseif serverId == 112 then
			local press = Interface.ForceFamiliar
			if SpellsInfo.SumonFamiliarSkillRequirements(Interface.ForceFamiliar) == 1 then
				press = 0
			end
			local subMenu = {
				{ str = GetStringFromTid(1078861), flags = 0, returnCode = "familiar0", pressed = (press == 0), false },
				{ str = GetStringFromTid(1060146), flags = SpellsInfo.SumonFamiliarSkillRequirements(1), returnCode = "familiar1", pressed = (press == 1), false },
				{ str = GetStringFromTid(1060142), flags = SpellsInfo.SumonFamiliarSkillRequirements(2), returnCode = "familiar2", pressed = (press == 2), false },
				{ str = GetStringFromTid(1060143), flags = SpellsInfo.SumonFamiliarSkillRequirements(3), returnCode = "familiar3", pressed = (press == 3), false },
				{ str = GetStringFromTid(1060145), flags = SpellsInfo.SumonFamiliarSkillRequirements(4), returnCode = "familiar4", pressed = (press == 4), false },
				{ str = GetStringFromTid(1060144), flags = SpellsInfo.SumonFamiliarSkillRequirements(5), returnCode = "familiar5", pressed = (press == 5), false },
			}
			ContextMenu.CreateLuaContextMenuItemWithString(GetStringFromTid(1060147), 0, 0, "null", false, subMenu)
		elseif serverId == 503 then
			local press = Interface.ForceAnimal
			if SpellsInfo.AnimalFormSkillRequirements(Interface.ForceAnimal) == 1 then
				press = 0
			end
			local subMenu = {
				{ str = FormatProperly(GetStringFromTid(1078861)), flags = 0, returnCode = "animalForm0", pressed = (press == 0), false },
				{ str = FormatProperly(GetStringFromTid(1028485)), flags = SpellsInfo.AnimalFormSkillRequirements(1028485), returnCode = "animalForm1028485", pressed = (press == 1028485), false },
				{ str = FormatProperly(GetStringFromTid(1028483)), flags = SpellsInfo.AnimalFormSkillRequirements(1028483), returnCode = "animalForm1028483", pressed = (press == 1028483), false },
				{ str = FormatProperly(GetStringFromTid(1075971)), flags = SpellsInfo.AnimalFormSkillRequirements(1075971), returnCode = "animalForm1075971", pressed = (press == 1075971), false },
				{ str = FormatProperly(GetStringFromTid(1018280)), flags = SpellsInfo.AnimalFormSkillRequirements(1018280), returnCode = "animalForm1018280", pressed = (press == 1018280), false },
				{ str = FormatProperly(GetStringFromTid(1018264)), flags = SpellsInfo.AnimalFormSkillRequirements(1018264), returnCode = "animalForm1018264", pressed = (press == 1018264), false },
				{ str = FormatProperly(GetStringFromTid(1075972)), flags = SpellsInfo.AnimalFormSkillRequirements(1075972), returnCode = "animalForm1075972", pressed = (press == 1075972), false },
				{ str = FormatProperly(GetStringFromTid(1028496)), flags = SpellsInfo.AnimalFormSkillRequirements(1028496), returnCode = "animalForm1028496", pressed = (press == 1028496), false },
				{ str = FormatProperly(GetStringFromTid(1018114)), flags = SpellsInfo.AnimalFormSkillRequirements(1018114), returnCode = "animalForm1018114", pressed = (press == 1018114), false },
				{ str = FormatProperly(GetStringFromTid(1031670)), flags = SpellsInfo.AnimalFormSkillRequirements(1031670), returnCode = "animalForm1031670", pressed = (press == 1031670), false },
				{ str = FormatProperly(GetStringFromTid(1028438)), flags = SpellsInfo.AnimalFormSkillRequirements(1028438), returnCode = "animalForm1028438", pressed = (press == 1028438), false },
				{ str = FormatProperly(GetStringFromTid(1018273)), flags = SpellsInfo.AnimalFormSkillRequirements(1018273), returnCode = "animalForm1018273", pressed = (press == 1018273), false },
				{ str = FormatProperly(GetStringFromTid(1030083)), flags = SpellsInfo.AnimalFormSkillRequirements(1030083), returnCode = "animalForm1030083", pressed = (press == 1030083), false },
				{ str = FormatProperly(GetStringFromTid(1028482)), flags = SpellsInfo.AnimalFormSkillRequirements(1028482), returnCode = "animalForm1028482", pressed = (press == 1028482), false },
				{ str = FormatProperly(GetStringFromTid(1075202)), flags = SpellsInfo.AnimalFormSkillRequirements(1075202), returnCode = "animalForm1075202", pressed = (press == 1075202), false },
				{ str = FormatProperly(GetStringFromTid(1029632)), flags = SpellsInfo.AnimalFormSkillRequirements(1029632), returnCode = "animalForm1029632", pressed = (press == 1029632), false },
				{ str = FormatProperly(GetStringFromTid(1018214)), flags = SpellsInfo.AnimalFormSkillRequirements(1018214), returnCode = "animalForm1018214", pressed = (press == 1018214), false },
			}
			ContextMenu.CreateLuaContextMenuItemWithString(WindowUtils.translateMarkup(GetStringFromTid(1063394)), 0, 0, "null", false, subMenu)
		elseif serverId == 686 then
			local press = Interface.ForceSpellTrigger
			local subMenu = {
				{ str = FormatProperly(GetStringFromTid(1078861)), flags = 0, returnCode = "spellTrigger0", pressed = (press == 0), false },
			}
			local buttonId = 2
			local tempSubMenu = {}
			for _, tab in pairs(SpellsInfo.SpellsData) do
				if tab.id >= 678 and tab.id <= 700 and tab.spellTrigger then
					local _, _, tid, _, _, _, _, minskill = GetAbilityData(tab.id)
					local mainSkillLevel   = SpellsInfo.GetSkillLevel(37)
					local secondSkillLevel = math.max(SpellsInfo.GetSkillLevel(21), SpellsInfo.GetSkillLevel(26))
					local cando = 1
					if (minskill or 0) <= 20 or ((minskill or 0) <= mainSkillLevel and (minskill or 0) <= secondSkillLevel) then
						cando = 0
					end
					tempSubMenu[tab.id] = { str = FormatProperly(GetStringFromTid(tid)), flags = cando, returnCode = "spellTrigger" .. buttonId, pressed = (press == buttonId), false }
					buttonId = buttonId + 1
				end
			end
			for _, menu in pairsByKeys(tempSubMenu) do
				table.insert(subMenu, menu)
			end
			ContextMenu.CreateLuaContextMenuItemWithString(WindowUtils.translateMarkup(GetStringFromTid(1080151)), 0, 0, "null", false, subMenu)
		elseif serverId == 56 then
			local press = Interface.ForcePolymorph
			local subMenu = {
				{ str = FormatProperly(GetStringFromTid(1078861)), flags = 0, returnCode = "polymorph0",  pressed = (press == 0),  false },
				{ str = FormatProperly(GetStringFromTid(1015236)), flags = 0, returnCode = "polymorph1",  pressed = (press == 1),  false },
				{ str = FormatProperly(GetStringFromTid(1015237)), flags = 0, returnCode = "polymorph2",  pressed = (press == 2),  false },
				{ str = FormatProperly(GetStringFromTid(1015238)), flags = 0, returnCode = "polymorph3",  pressed = (press == 3),  false },
				{ str = FormatProperly(GetStringFromTid(1015239)), flags = 0, returnCode = "polymorph4",  pressed = (press == 4),  false },
				{ str = FormatProperly(GetStringFromTid(1015240)), flags = 0, returnCode = "polymorph5",  pressed = (press == 5),  false },
				{ str = FormatProperly(GetStringFromTid(1015241)), flags = 0, returnCode = "polymorph6",  pressed = (press == 6),  false },
				{ str = FormatProperly(GetStringFromTid(1015242)), flags = 0, returnCode = "polymorph7",  pressed = (press == 7),  false },
				{ str = FormatProperly(GetStringFromTid(1015243)), flags = 0, returnCode = "polymorph8",  pressed = (press == 8),  false },
				{ str = FormatProperly(GetStringFromTid(1015244)), flags = 0, returnCode = "polymorph9",  pressed = (press == 9),  false },
				{ str = FormatProperly(GetStringFromTid(1015254)), flags = 0, returnCode = "polymorph10", pressed = (press == 10), false },
				{ str = FormatProperly(GetStringFromTid(1015246)), flags = 0, returnCode = "polymorph11", pressed = (press == 11), false },
				{ str = FormatProperly(GetStringFromTid(1015247)), flags = 0, returnCode = "polymorph12", pressed = (press == 12), false },
				{ str = FormatProperly(GetStringFromTid(1015248)), flags = 0, returnCode = "polymorph13", pressed = (press == 13), false },
				{ str = FormatProperly(GetStringFromTid(1015249)), flags = 0, returnCode = "polymorph14", pressed = (press == 14), false },
				{ str = FormatProperly(GetStringFromTid(1015250)), flags = 0, returnCode = "polymorph15", pressed = (press == 15), false },
				{ str = FormatProperly(GetStringFromTid(1015251)), flags = 0, returnCode = "polymorph16", pressed = (press == 16), false },
				{ str = FormatProperly(GetStringFromTid(1015252)), flags = 0, returnCode = "polymorph17", pressed = (press == 17), false },
				{ str = FormatProperly(GetStringFromTid(1015253)), flags = 0, returnCode = "polymorph18", pressed = (press == 18), false },
			}
			ContextMenu.CreateLuaContextMenuItemWithString(WindowUtils.translateMarkup(GetStringFromTid(1015234)), 0, 0, "null", false, subMenu)
		else
			Spellbook.CloseBook(this)
			return
		end
		ContextMenu.ActivateLuaContextMenu(Spellbook.SpellContextCallback)
	else
		Spellbook.CloseBook(this)
	end
end

function Spellbook.OnKeyHide()
	if MainMenuWindow then
		MainMenuWindow.notnow = true
	end
	Spellbook.CloseBook(GetDialogFromActive())
end

function Spellbook.Hide()
	local active = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name or ""
	if string.find(active, "TabWindowButton%d+$") or string.find(active, "ScrollChildItem") then
		Spellbook.SpellContext()
		return
	end
	Spellbook.CloseBook(GetDialogFromActive())
end

function Spellbook.OnHeaderRButtonUp()
	Spellbook.CloseBook(GetDialogFromActive())
end

function Spellbook.OnTabWindowLButtonDown()
	local this = GetDialogFromActive()
	if not this or not DoesWindowNameExist(this) then return end
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return
	end
	local id = WindowGetId(this)
	local firstNum = (id and Spellbook[id] and Spellbook[id].firstSpellNum)
		or (id and WindowData.Spellbook and WindowData.Spellbook[id] and WindowData.Spellbook[id].firstSpellNum)
		or 1
	if not IsSchoolPosLocked(firstNum) then
		WindowSetMoving(this, true)
	end
end

function Spellbook.OnTabWindowLButtonUp()
	local this = GetDialogFromActive()
	if not this or not DoesWindowNameExist(this) then return end
	WindowSetMoving(this, false)
	SaveBookPositionForSchool(this)
end

----------------------------------------------------------------
-- Header Controls: Position Lock, Close, Prev/Next Page, Switch Mastery
----------------------------------------------------------------

function Spellbook.OnTogglePosLock()
	local this = GetDialogFromActive()
	if not this or not DoesWindowNameExist(this) then return end
	local id = WindowGetId(this)
	local firstNum = (Spellbook[id] and Spellbook[id].firstSpellNum)
		or (id and WindowData.Spellbook[id] and WindowData.Spellbook[id].firstSpellNum)
		or 1
	local nextLocked = not IsSchoolPosLocked(firstNum)
	SetSchoolPosLocked(firstNum, nextLocked)
	Spellbook.SyncPosLockButton(this, true)
	SaveBookPositionForSchool(this)
	Spellbook.OnPosLockMouseOver()
end

function Spellbook.OnPosLockMouseOver()
	local this = GetDialogFromActive()
	if not this or not DoesWindowNameExist(this) then return end
	local id = WindowGetId(this)
	local firstNum = (Spellbook[id] and Spellbook[id].firstSpellNum)
		or (id and WindowData.Spellbook[id] and WindowData.Spellbook[id].firstSpellNum)
		or 1
	local locked = IsSchoolPosLocked(firstNum)
	Spellbook.SyncPosLockButton(this, true)
	local msg = locked and "位置固定 ON (クリックでドラッグ移動を許可)" or "位置固定 OFF (クリックで現在の表示位置に固定)"
	Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W(msg))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function Spellbook.OnPosLockMouseOverEnd()
	local this = GetDialogFromActive()
	if this and DoesWindowNameExist(this) then
		Spellbook.SyncPosLockButton(this, false)
	end
	Tooltips.ClearTooltip()
end

function Spellbook.OnCloseClicked()
	Spellbook.CloseBook(GetDialogFromActive())
end

function Spellbook.OnCloseMouseOver()
	local btn = SystemData.ActiveWindow.name
	ApplyHeaderBtnVisual(btn, PAL.closeHoverBg, PAL.closeHoverBorder)
	Tooltips.CreateTextOnlyTooltip(btn, W("閉じます（本の上で右クリック・Escでも閉じられます）"))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function Spellbook.OnCloseMouseOverEnd()
	local btn = SystemData.ActiveWindow.name
	ApplyHeaderBtnVisual(btn, PAL.closeBg, PAL.closeBorder)
	Tooltips.ClearTooltip()
end

function Spellbook.OnPrevPageClicked()
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	if id and Spellbook[id] and (Spellbook[id].activeTab or 1) > 1 then
		Spellbook.ShowTab(Spellbook[id].activeTab - 1, this)
	end
end

function Spellbook.OnNextPageClicked()
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	if id and Spellbook[id] and (Spellbook[id].activeTab or 1) < (Spellbook[id].numTabs or 1) then
		Spellbook.ShowTab(Spellbook[id].activeTab + 1, this)
	end
end

function Spellbook.OnPrevPageMouseOver()
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	local canPrev = id and Spellbook[id] and (Spellbook[id].activeTab or 1) > 1
	if canPrev then
		ApplyHeaderBtnVisual(SystemData.ActiveWindow.name, PAL.tabHoverBg, PAL.tabHoverBorder, PAL.inkHover)
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("前のページへ戻ります（マウスホイール上回転でも切替可）"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function Spellbook.OnPrevPageMouseOverEnd()
	local this = GetDialogFromActive()
	if this then
		Spellbook.SyncFooterButtons(this)
	end
	Tooltips.ClearTooltip()
end

function Spellbook.OnNextPageMouseOver()
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	local canNext = id and Spellbook[id] and (Spellbook[id].activeTab or 1) < (Spellbook[id].numTabs or 1)
	if canNext then
		ApplyHeaderBtnVisual(SystemData.ActiveWindow.name, PAL.tabHoverBg, PAL.tabHoverBorder, PAL.inkHover)
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("次のページへ進みます（マウスホイール下回転でも切替可）"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function Spellbook.OnNextPageMouseOverEnd()
	local this = GetDialogFromActive()
	if this then
		Spellbook.SyncFooterButtons(this)
	end
	Tooltips.ClearTooltip()
end

function Spellbook.SyncFooterButtons(this)
	if not this or not DoesWindowNameExist(this) then return end
	local id = WindowGetId(this)
	if not id or not Spellbook[id] then return end

	local numTabs = Spellbook[id].numTabs or 0
	local isMastery = Spellbook.IsMasteryBook(id)
	local showNav = (not isMastery) and (numTabs > 1)

	WindowSetShowing(this .. "BtnPrevPage", showNav)
	WindowSetShowing(this .. "BtnNextPage", showNav)
	WindowSetShowing(this .. "PageFooterLabel", not isMastery)

	if not isMastery then
		local cur = Spellbook[id].activeTab or 1
		local firstNum = Spellbook[id].firstSpellNum or 1
		local meta = GetSchoolMeta(firstNum)
		if showNav then
			local canPrev = (cur > 1)
			local canNext = (cur < numTabs)
			if canPrev then
				ApplyHeaderBtnVisual(this .. "BtnPrevPage", PAL.tabIdleBg, PAL.tabIdleBorder, PAL.tabIdleText)
			else
				ApplyHeaderBtnVisual(this .. "BtnPrevPage", PAL.navDisabledBg, PAL.navDisabledBord, PAL.navDisabledText)
			end
			if canNext then
				ApplyHeaderBtnVisual(this .. "BtnNextPage", PAL.tabIdleBg, PAL.tabIdleBorder, PAL.tabIdleText)
			else
				ApplyHeaderBtnVisual(this .. "BtnNextPage", PAL.navDisabledBg, PAL.navDisabledBord, PAL.navDisabledText)
			end

			local footerStr
			if meta.isCircle then
				footerStr = string.format("第 %d / %d サークル", cur, numTabs)
			else
				footerStr = string.format("ページ %d / %d", cur, numTabs)
			end
			LabelSetText(this .. "PageFooterLabel", W(footerStr))
			LabelSetTextColor(this .. "PageFooterLabel", PAL.inkSubtle.r, PAL.inkSubtle.g, PAL.inkSubtle.b)
		else
			LabelSetText(this .. "PageFooterLabel", W("左クリック: 発動 / ドラッグ: 登録"))
			LabelSetTextColor(this .. "PageFooterLabel", PAL.inkSubtle.r, PAL.inkSubtle.g, PAL.inkSubtle.b)
		end
	end
end

function Spellbook.OnSwitchMasteryClicked()
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	if id and id > 0 and RequestContextMenu then
		Spellbook.UpdateMasteryBook = 1
		RequestContextMenu(id)
	end
end

function Spellbook.OnSwitchMasteryMouseOver()
	local btn = SystemData.ActiveWindow.name
	ApplyHeaderBtnVisual(btn, PAL.tabHoverBg, PAL.tabHoverBorder, PAL.inkHover)
	Tooltips.CreateTextOnlyTooltip(btn, W("マスタリーの書のコンテキストメニューを開き、発動マスタリーを切り替えます。"))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function Spellbook.OnSwitchMasteryMouseOverEnd()
	local btn = SystemData.ActiveWindow.name
	ApplyHeaderBtnVisual(btn, PAL.tabIdleBg, PAL.tabIdleBorder, PAL.tabIdleText)
	Tooltips.ClearTooltip()
end

----------------------------------------------------------------
-- Chivalry Tithing Readout & 3D Tithing Icon
----------------------------------------------------------------

function Spellbook.UpdateTithing()
	for winName, _ in pairs(Spellbook.OpenSpellbooks) do
		if DoesWindowNameExist(winName) then
			local id = WindowGetId(winName)
			local data = id and WindowData.Spellbook and WindowData.Spellbook[id]
			if data and data.firstSpellNum == 201 and WindowData.PlayerStatus then
				local tithingName = winName .. "Tithing"
				if DoesWindowNameExist(tithingName) then
					local tithVal = tonumber(WindowData.PlayerStatus.TithingPoints) or 0
					local formatted = WindowUtils.AddCommasToNumber(tostring(tithVal))
					LabelSetText(tithingName, W("奉納: ") .. towstring(formatted))
					LabelSetTextColor(tithingName, PAL.inkPrimary.r, PAL.inkPrimary.g, PAL.inkPrimary.b)
				end
			end
		end
	end
end

function Spellbook.SetMiniIconStats(iconWindow, iconId)
	local sq = iconWindow .. "SquareIcon"
	if not DoesWindowNameExist(sq) then return end
	WindowSetDimensions(sq, 20, 20)
	DynamicImageSetTexture(sq, "ui_stat_tithing", 0, 0)
	DynamicImageSetTextureDimensions(sq, 64, 64)
	DynamicImageSetTextureScale(sq, 1.0)
	WindowSetTintColor(sq, 255, 255, 255)
	WindowSetAlpha(sq, 1.0)
end

function Spellbook.TithLButtonDown(flags)
	local this = GetDialogFromActive()
	if not this then return end
	WindowSetMoving(this, false)
	local windowId = WindowGetId(this)
	if WindowData.Spellbook[windowId] and WindowData.Spellbook[windowId].firstSpellNum == 201 then
		local id = Spellbook.tithId
		local iconId = (WindowData.PlayerStatsDataCSV and WindowData.PlayerStatsDataCSV[id] and WindowData.PlayerStatsDataCSV[id].iconId) or 85800
		if flags == SystemData.ButtonFlags.CONTROL and QuickStats then
			local label = "QuickStat_" .. (#QuickStats.Labels + 1)
			local l = QuickStats.DoesLabelExist(id)
			if l > 0 and DoesWindowNameExist("QuickStat_" .. l) then
				label = "QuickStat_" .. l
			else
				local lab = {
					attribute = id, frame = true, icon = true, name = true, cap = true, locked = false,
					BGColor = { r = 0, g = 0, b = 0 },
					frameColor = { r = 255, g = 255, b = 255 },
					valueTextColor = { r = 255, g = 255, b = 255 },
					nameTextColor = { r = 243, g = 227, b = 49 },
				}
				table.insert(QuickStats.Labels, lab)
				CreateWindowFromTemplate(label, "QuickStatTemplate", "Root")
				WindowSetId(label, #QuickStats.Labels)
				WindowUtils.openWindows[label] = true
				QuickStats.UpdateLabel(label)
				SnapUtils.SnappableWindows[label] = true
			end
			local scaleFactor = 1 / InterfaceCore.scale
			local propWindowWidth = 380
			local propWindowHeight = 30
			local mouseX = SystemData.MousePosition.x - 30
			local propWindowX = (mouseX + (propWindowWidth / scaleFactor) > SystemData.screenResolution.x) and (mouseX - (propWindowWidth / scaleFactor)) or mouseX
			local mouseY = SystemData.MousePosition.y - 15
			local propWindowY = (mouseY + (propWindowHeight / scaleFactor) > SystemData.screenResolution.y) and (mouseY - (propWindowHeight / scaleFactor)) or mouseY
			WindowSetOffsetFromParent(label, propWindowX * scaleFactor, propWindowY * scaleFactor)
			QuickStats.InMovement[label] = true
			WindowSetMoving(label, true)
			SnapUtils.StartWindowSnap(label)
		else
			DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_PLAYER_STATS, id, iconId)
		end
	end
end

function Spellbook.TithMouseOver()
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	if WindowData.Spellbook[id] and WindowData.Spellbook[id].firstSpellNum == 201 then
		local buttonName = SystemData.ActiveWindow.name
		local msg = GetStringFromTid(1112081) .. L"\n" .. W("[左ドラッグ] ホットバーへ奉納点モニターを登録")
		Tooltips.CreateTextOnlyTooltip(buttonName, msg)
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

----------------------------------------------------------------
-- Warm Parchment Circle / Page Tabs
----------------------------------------------------------------

function Spellbook.CreateTabs(parent, numTabs, meta)
	if numTabs <= 1 then return end

	local availW = (meta.rw or 274) - 48
	local gap = (numTabs >= 6) and 2 or 4
	local tabW = math.min(58, math.floor((availW - (numTabs - 1) * gap) / numTabs))
	local tabH = 21

	for i = 1, numTabs do
		local tabName = parent .. "TabButton" .. i
		if not DoesWindowNameExist(tabName) then
			CreateWindowFromTemplate(tabName, "SpellbookTabButton", parent)
		end
		WindowSetId(tabName, i)
		WindowSetDimensions(tabName, tabW, tabH)
		if DoesWindowNameExist(tabName .. "Label") then
			WindowSetDimensions(tabName .. "Label", tabW - 2, tabH - 2)
			WindowSetScale(tabName .. "Label", (WindowGetScale(parent) or 1.0) * (meta.isCircle and 0.86 or 0.80))
			if meta.isCircle then
				LabelSetText(tabName .. "Label", StringToWString(tostring(i)))
			else
				LabelSetText(tabName .. "Label", W(string.format("第%d頁", i)))
			end
		end
		WindowClearAnchors(tabName)
		local tx = meta.rx + (i - 1) * (tabW + gap)
		WindowAddAnchor(tabName, "topleft", parent, "topleft", tx, meta.hdrY)
		WindowSetShowing(tabName, true)
	end
end

function Spellbook.CreateTabsLarge(parent, numTabs)
	local id = WindowGetId(parent)
	local firstNum = (id and Spellbook[id] and Spellbook[id].firstSpellNum) or 1
	Spellbook.CreateTabs(parent, numTabs, GetSchoolMeta(firstNum))
end

function Spellbook.UnselectAllTabs(parent, numTabs)
	if numTabs <= 1 then return end
	for i = 1, numTabs do
		local tabName = parent .. "TabButton" .. i
		if DoesWindowNameExist(tabName) then
			ApplyHeaderBtnVisual(tabName, PAL.tabIdleBg, PAL.tabIdleBorder, PAL.tabIdleText)
			ButtonSetDisabledFlag(tabName, false)
		end
	end
end

function Spellbook.SelectTab(parent, tabNum)
	local id = WindowGetId(parent)
	if id and Spellbook[id] and (Spellbook[id].numTabs or 0) <= 1 then return end
	local tabName = parent .. "TabButton" .. tostring(tabNum)
	if DoesWindowNameExist(tabName) then
		ApplyHeaderBtnVisual(tabName, PAL.tabActiveBg, PAL.tabActiveBorder, PAL.tabActiveText)
	end
end

function Spellbook.ToggleTab()
	local btn = SystemData.ActiveWindow.name
	local tabClicked = WindowGetId(btn)
	if not tabClicked or tabClicked <= 0 then
		tabClicked = tonumber(string.match(btn, "(%d+)$"))
	end
	if tabClicked and tabClicked > 0 then
		Spellbook.ShowTab(tabClicked, GetDialogFromActive())
	end
end

function Spellbook.OnTabMouseOver()
	local btn = SystemData.ActiveWindow.name
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	local tabIdx = WindowGetId(btn)
	if not id or not Spellbook[id] or not tabIdx then return end

	if Spellbook[id].activeTab ~= tabIdx then
		ApplyHeaderBtnVisual(btn, PAL.tabHoverBg, PAL.tabHoverBorder, PAL.inkHover)
	end

	local meta = GetSchoolMeta(Spellbook[id].firstSpellNum)
	local tipText
	if meta.isCircle then
		local sStart = (tabIdx - 1) * 8 + 1
		local sEnd   = tabIdx * 8
		tipText = string.format("第 %d サークル (呪文 %d〜%d)", tabIdx, sStart, sEnd)
	else
		tipText = string.format("第 %d ページを表示", tabIdx)
	end
	Tooltips.CreateTextOnlyTooltip(btn, W(tipText))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function Spellbook.OnTabMouseOverEnd()
	local btn = SystemData.ActiveWindow.name
	local this = GetDialogFromActive()
	if this then
		local id = WindowGetId(this)
		local tabIdx = WindowGetId(btn)
		if id and Spellbook[id] and tabIdx then
			if Spellbook[id].activeTab == tabIdx then
				ApplyHeaderBtnVisual(btn, PAL.tabActiveBg, PAL.tabActiveBorder, PAL.tabActiveText)
			else
				ApplyHeaderBtnVisual(btn, PAL.tabIdleBg, PAL.tabIdleBorder, PAL.tabIdleText)
			end
		end
	end
	Tooltips.ClearTooltip()
end

----------------------------------------------------------------
-- Apply Per-School Open-Book Layout & Geometry
----------------------------------------------------------------

function Spellbook.ApplySchoolGeometry(this, id, firstSpellNum)
	local meta = GetSchoolMeta(firstSpellNum)
	local uiScale = WindowGetScale(this) or 1.0

	WindowSetDimensions(this, Spellbook.BOOK_W, Spellbook.BOOK_H)

	-- 1. Crisp 1:1 Open-Book Binding Texture (Zero legacy RequestGumpArt stretch!)
	local bookImg = this .. "LegacyBook"
	WindowSetDimensions(bookImg, Spellbook.BOOK_W, Spellbook.BOOK_H)
	DynamicImageSetTexture(bookImg, meta.tex, 0, 0)
	DynamicImageSetTextureDimensions(bookImg, Spellbook.BOOK_W, Spellbook.BOOK_H)
	DynamicImageSetTextureScale(bookImg, 1.0)
	WindowClearAnchors(bookImg)
	WindowAddAnchor(bookImg, "topleft", this, "topleft", 0, 0)
	WindowSetShowing(bookImg, true)

	local divY = meta.hdrY + 25

	-- 2. Left Page Header
	WindowClearAnchors(this .. "TitleLabel")
	WindowAddAnchor(this .. "TitleLabel", "topleft", this, "topleft", meta.lx, meta.hdrY + 1)
	WindowSetDimensions(this .. "TitleLabel", meta.hasTithing and 112 or (meta.lw - 106), 22)
	WindowSetScale(this .. "TitleLabel", uiScale * 0.90)
	LabelSetText(this .. "TitleLabel", W(meta.title))
	LabelSetTextColor(this .. "TitleLabel", PAL.inkPrimary.r, PAL.inkPrimary.g, PAL.inkPrimary.b)

	WindowClearAnchors(this .. "SubInfoLabel")
	WindowAddAnchor(this .. "SubInfoLabel", "topleft", this, "topleft", meta.lx + meta.lw - 104, meta.hdrY + 3)
	WindowSetDimensions(this .. "SubInfoLabel", 104, 20)
	WindowSetScale(this .. "SubInfoLabel", uiScale * 0.80)
	WindowSetShowing(this .. "SubInfoLabel", (not meta.hasTithing) and (not meta.isMastery))

	WindowClearAnchors(this .. "Tithing")
	WindowAddAnchor(this .. "Tithing", "topleft", this, "topleft", meta.lx + 114, meta.hdrY + 3)
	WindowSetDimensions(this .. "Tithing", meta.lw - 138, 20)
	WindowSetScale(this .. "Tithing", uiScale * 0.82)
	WindowSetShowing(this .. "Tithing", meta.hasTithing == true)

	WindowClearAnchors(this .. "SquareIcon")
	WindowAddAnchor(this .. "SquareIcon", "topleft", this, "topleft", meta.lx + meta.lw - 20, meta.hdrY + 1)
	WindowSetDimensions(this .. "SquareIcon", 20, 20)
	WindowSetShowing(this .. "SquareIcon", meta.hasTithing == true)

	WindowClearAnchors(this .. "LeftHeaderLine")
	WindowAddAnchor(this .. "LeftHeaderLine", "topleft", this, "topleft", meta.lx, divY)
	WindowSetDimensions(this .. "LeftHeaderLine", meta.lw, 1)
	ApplyRectColor(this .. "LeftHeaderLine", PAL.ruleLine)

	-- 3. Right Page Header (Tabs / Right Title / Switch Mastery / 3D Lock Pin / 3D Close)
	WindowClearAnchors(this .. "RightTitleLabel")
	WindowAddAnchor(this .. "RightTitleLabel", "topleft", this, "topleft", meta.rx, meta.hdrY + 1)
	WindowSetDimensions(this .. "RightTitleLabel", meta.rw - 140, 22)
	WindowSetScale(this .. "RightTitleLabel", uiScale * 0.90)
	if meta.isMastery then
		LabelSetText(this .. "RightTitleLabel", W(meta.rightTitle or "発動中マスタリー"))
		LabelSetTextColor(this .. "RightTitleLabel", PAL.inkPrimary.r, PAL.inkPrimary.g, PAL.inkPrimary.b)
		WindowSetShowing(this .. "RightTitleLabel", true)
	elseif (Spellbook[id] and (Spellbook[id].numTabs or 0) <= 1) then
		LabelSetText(this .. "RightTitleLabel", W("秘伝一覧"))
		LabelSetTextColor(this .. "RightTitleLabel", PAL.inkSubtle.r, PAL.inkSubtle.g, PAL.inkSubtle.b)
		WindowSetShowing(this .. "RightTitleLabel", true)
	else
		WindowSetShowing(this .. "RightTitleLabel", false)
	end

	local closeX = meta.rx + meta.rw - 21
	local lockX  = closeX - 23

	WindowClearAnchors(this .. "BtnPosLock")
	WindowAddAnchor(this .. "BtnPosLock", "topleft", this, "topleft", lockX, meta.hdrY)

	WindowClearAnchors(this .. "BtnClose")
	WindowAddAnchor(this .. "BtnClose", "topleft", this, "topleft", closeX, meta.hdrY)

	if meta.isMastery then
		WindowClearAnchors(this .. "BtnSwitchMastery")
		WindowAddAnchor(this .. "BtnSwitchMastery", "topleft", this, "topleft", lockX - 92, meta.hdrY)
		SetupHeaderIconButton(this .. "BtnSwitchMastery", 88, 21, nil, 0, "マスタリー切替", 0.76)
		ApplyHeaderBtnVisual(this .. "BtnSwitchMastery", PAL.tabIdleBg, PAL.tabIdleBorder, PAL.tabIdleText)
		WindowSetShowing(this .. "BtnSwitchMastery", true)
	else
		WindowSetShowing(this .. "BtnSwitchMastery", false)
	end

	WindowClearAnchors(this .. "RightHeaderLine")
	WindowAddAnchor(this .. "RightHeaderLine", "topleft", this, "topleft", meta.rx, divY)
	WindowSetDimensions(this .. "RightHeaderLine", meta.rw, 1)
	ApplyRectColor(this .. "RightHeaderLine", PAL.ruleLine)

	-- 4. Position 8 Spell Entries (1..4 on Left Page, 5..8 on Right Page)
	if not meta.isMastery then
		for i = 1, Spellbook.MAX_SPELLS_PER_TAB do
			local btn = this .. "TabWindowButton" .. i
			if DoesWindowNameExist(btn) then
				local isRight = (i > 4)
				local rowIdx  = isRight and (i - 5) or (i - 1)
				local bx      = isRight and meta.rx or meta.lx
				local bw      = isRight and meta.rw or meta.lw
				local by      = meta.rowY0 + rowIdx * (meta.rowH + meta.rowGap)

				WindowSetDimensions(btn, bw, meta.rowH)
				WindowClearAnchors(btn)
				WindowAddAnchor(btn, "topleft", this .. "TabWindow", "topleft", bx, by)

				local textW = math.max(120, bw - 62)
				if DoesWindowNameExist(btn .. "Desc") then
					WindowSetDimensions(btn .. "Desc", textW, 22)
					WindowSetScale(btn .. "Desc", uiScale * 0.92)
				end
				if DoesWindowNameExist(btn .. "WordPower") then
					WindowSetDimensions(btn .. "WordPower", textW, 20)
					WindowSetScale(btn .. "WordPower", uiScale * 0.80)
				end
				if DoesWindowNameExist(btn .. "Alert") then
					ApplyRectColor(btn .. "Alert", PAL.iconAlert)
					WindowSetShowing(btn .. "Alert", false)
				end
				if DoesWindowNameExist(btn .. "RowLine") then
					ApplyRectColor(btn .. "RowLine", PAL.rowRuleLine)
					WindowSetShowing(btn .. "RowLine", (rowIdx < 3))
				end
				SetSpellRowHoverState(btn, false)
			end
		end
	else
		-- 5. Mastery Scroll Windows inside Left & Right Parchment Bounds
		local scrollH = (meta.footY + 20) - (divY + 6)
		WindowClearAnchors(this .. "LeftScrollWindow")
		WindowAddAnchor(this .. "LeftScrollWindow", "topleft", this, "topleft", meta.lx, divY + 6)
		WindowSetDimensions(this .. "LeftScrollWindow", meta.lw, scrollH)

		WindowClearAnchors(this .. "RightScrollWindow")
		WindowAddAnchor(this .. "RightScrollWindow", "topleft", this, "topleft", meta.rx, divY + 6)
		WindowSetDimensions(this .. "RightScrollWindow", meta.rw, scrollH)
	end

	-- 6. Footer Navigation Bar
	WindowClearAnchors(this .. "BtnPrevPage")
	WindowAddAnchor(this .. "BtnPrevPage", "topleft", this, "topleft", meta.lx, meta.footY)
	SetupHeaderIconButton(this .. "BtnPrevPage", 58, 22, nil, 0, "◀ 前頁", 0.80)

	WindowClearAnchors(this .. "BtnNextPage")
	WindowAddAnchor(this .. "BtnNextPage", "topleft", this, "topleft", meta.rx + meta.rw - 58, meta.footY)
	SetupHeaderIconButton(this .. "BtnNextPage", 58, 22, nil, 0, "次頁 ▶", 0.80)

	WindowClearAnchors(this .. "PageFooterLabel")
	WindowAddAnchor(this .. "PageFooterLabel", "topleft", this, "topleft", meta.rx, meta.footY + 2)
	WindowSetDimensions(this .. "PageFooterLabel", meta.rw - 62, 20)
	WindowSetScale(this .. "PageFooterLabel", uiScale * 0.80)

	Spellbook.SyncPosLockButton(this, false)
end

----------------------------------------------------------------
-- UpdateSpells & ShowTab
----------------------------------------------------------------

function Spellbook.UpdateSpells()
	local this = SystemData.ActiveWindow.name
	local windowId = WindowGetId(this)
	local id = WindowData.UpdateInstanceId
	if windowId ~= id then
		return
	end

	local data = WindowData.Spellbook[id]
	if not (data and data.firstSpellNum and Spellbook.numSpellsPerTab[data.firstSpellNum] and Spellbook[id] and Spellbook[id].activeTab) then
		return
	end

	local firstNum = data.firstSpellNum
	local meta = GetSchoolMeta(firstNum)
	Spellbook[id].firstSpellNum = firstNum
	if firstNum == 701 or Spellbook.IsMasteryBook(id) or (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id] and tonumber(WindowData.ObjectInfo[id].objectType) == 8794) then
		RecordLastMasteryBookId(id)
	end
	if PaperdollWindow and PaperdollWindow.UpdateHeaderControls and WindowData and WindowData.PlayerStatus then
		local pid = tonumber(WindowData.PlayerStatus.PlayerId) or 0
		if pid > 0 then pcall(PaperdollWindow.UpdateHeaderControls, pid) end
	end

	-- Do not pop a cached closed spellbook back open on background WindowData.Spellbook.Event
	-- (e.g., Sacred Journey / facet transfer server spellbook refresh).
	if Spellbook[id].closedAt ~= nil and not WindowGetShowing(this) then
		return
	end

	if not Spellbook[id].positionRestored then
		Spellbook[id].positionRestored = true
		RestoreBookPositionForSchool(this, firstNum)
	end

	WindowSetShowing(this, true)
	WindowSetShowing(this .. "Chrome", false)

	if meta.tidTitle then
		WindowUtils.SetActiveDialogTitle(GetStringFromTid(meta.tidTitle))
	end

	if not Spellbook[id].tabsCreated then
		local numTabs = 0
		local step = Spellbook.numSpellsPerTab[firstNum]
		for i = firstNum, firstNum + 100, step do
			local _, _, tid = GetAbilityData(i)
			if tid ~= nil and tid > 0 then
				numTabs = numTabs + 1
			else
				break
			end
		end
		Spellbook[id].numTabs = numTabs

		Spellbook.ApplySchoolGeometry(this, id, firstNum)

		if not Spellbook.IsMasteryBook(id) then
			Spellbook.CreateTabs(this, numTabs, meta)
		end

		Spellbook[id].tabsCreated = true
	else
		Spellbook.ApplySchoolGeometry(this, id, firstNum)
	end

	-- Update Left Page Header SubInfo / Tithing
	if firstNum == 201 then
		local tithVal = (WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.TithingPoints)) or 0
		local formatted = WindowUtils.AddCommasToNumber(tostring(tithVal))
		LabelSetText(this .. "Tithing", W("奉納: ") .. towstring(formatted))
		LabelSetTextColor(this .. "Tithing", PAL.inkPrimary.r, PAL.inkPrimary.g, PAL.inkPrimary.b)
		Spellbook.SetMiniIconStats(this, 0)
	elseif not Spellbook.IsMasteryBook(id) and meta.totalSpells then
		local owned = CountOwnedSpells(data, meta.totalSpells)
		LabelSetText(this .. "SubInfoLabel", W(string.format("収録: %d / %d", owned, meta.totalSpells)))
		LabelSetTextColor(this .. "SubInfoLabel", PAL.inkSubtle.r, PAL.inkSubtle.g, PAL.inkSubtle.b)
	end

	if not Spellbook.IsMasteryBook(id) then
		WindowSetShowing(this .. "LeftScrollWindow", false)
		WindowSetShowing(this .. "RightScrollWindow", false)
		WindowSetShowing(this .. "TabWindow", true)
		Spellbook.ShowTab(Spellbook[id].activeTab, this)
	else
		WindowSetShowing(this .. "TabWindow", false)
		WindowSetShowing(this .. "LeftScrollWindow", true)
		WindowSetShowing(this .. "RightScrollWindow", true)
		Spellbook.SyncFooterButtons(this)
		Spellbook.InitMasteryIndexTab(this)
		Spellbook.OnMasteryUpdate(this, true)
	end
end

function Spellbook.ShowTab(tabnum, explicitDialog)
	local this = explicitDialog or GetDialogFromActive()
	if not this or not DoesWindowNameExist(this) then return end

	local id = WindowGetId(this)
	local data = id and WindowData.Spellbook[id]
	if not data or not Spellbook[id] then return end

	tabnum = math.max(1, math.min(tonumber(tabnum) or 1, math.max(1, Spellbook[id].numTabs or 1)))

	if data.firstSpellNum == 201 then
		Spellbook.SetMiniIconStats(this, 0)
		WindowSetShowing(this .. "SquareIcon", true)
	else
		WindowSetShowing(this .. "SquareIcon", false)
	end

	Spellbook.UnselectAllTabs(this, Spellbook[id].numTabs)
	Spellbook.SelectTab(this, tabnum)
	Spellbook[id].activeTab = tabnum

	local spellsPerTab = Spellbook.numSpellsPerTab[data.firstSpellNum] or 8
	local pageOffset = (tabnum - 1) * spellsPerTab

	for i = 1, Spellbook.MAX_SPELLS_PER_TAB do
		local buttonName = "Spellbook_" .. id .. "TabWindowButton" .. i
		local iconName   = buttonName .. "SquareIcon"
		local labelName  = buttonName .. "Desc"
		local wordName   = buttonName .. "WordPower"
		local abilityId  = data.firstSpellNum + pageOffset + i - 1

		local icon, serverId, tid, _, _, powerword, tithingcost, minskill, manacost = GetAbilityData(abilityId)
		if icon ~= nil and icon ~= 0 and tid ~= nil and tid > 0 and i <= spellsPerTab then
			local texture, x, y = GetIconData(icon)
			DynamicImageSetTexture(iconName, texture, x, y)
			DynamicImageSetTextureDimensions(iconName, 42, 42)
			WindowSetDimensions(iconName, 42, 42)
			DynamicImageSetTextureScale(iconName, 42.0 / 64.0)

			local isOwned = (data.spells and data.spells[pageOffset + i] == 1)
			Spellbook[id].slotOwned[i] = isOwned

			local subTextW, subColor = BuildSpellSubline(abilityId, powerword, tithingcost, minskill, manacost)
			LabelSetText(labelName, GetStringFromTid(tid))
			LabelSetText(wordName, subTextW)

			-- Never set C++ ButtonSetDisabledFlag(true) so hover tooltips & right-click close always work!
			ButtonSetDisabledFlag(buttonName, false)

			if isOwned then
				ApplyRectColor(buttonName .. "IconBorder", PAL.iconBorder)
				ApplyRectColor(buttonName .. "IconBG", PAL.iconBg)
				WindowSetTintColor(iconName, 255, 255, 255)
				WindowSetAlpha(iconName, 1.0)
				LabelSetTextColor(labelName, PAL.inkPrimary.r, PAL.inkPrimary.g, PAL.inkPrimary.b)
				LabelSetTextColor(wordName, subColor.r, subColor.g, subColor.b)
			else
				ApplyRectColor(buttonName .. "IconBorder", PAL.iconBorderDim)
				ApplyRectColor(buttonName .. "IconBG", PAL.iconBgDim)
				WindowSetTintColor(iconName, 195, 180, 155)
				WindowSetAlpha(iconName, 0.38)
				LabelSetTextColor(labelName, PAL.inkUnowned.r, PAL.inkUnowned.g, PAL.inkUnowned.b)
				LabelSetTextColor(wordName, PAL.inkUnowned.r, PAL.inkUnowned.g, PAL.inkUnowned.b)
			end

			SetSpellRowHoverState(buttonName, false)
			WindowSetShowing(buttonName, true)
			WindowSetShowing(labelName, true)
			Spellbook.RegisterSpellIcon(id, i, serverId)
		else
			Spellbook[id].slotOwned[i] = false
			WindowSetShowing(buttonName, false)
			WindowSetShowing(labelName, false)
			HotbarSystem.UnregisterSpellIcon(buttonName)
		end
	end

	Spellbook.SyncFooterButtons(this)
end

----------------------------------------------------------------
-- Mastery Book: Pooled Index & Active Mastery Spread
----------------------------------------------------------------

local function PopulateMasteryRow(rowWin, abilityId, rowWidth, uiScale)
	local icon, _, tid, _, _, powerword, tithingcost, minskill, manacost = GetAbilityData(abilityId)
	if not (icon ~= nil and icon ~= 0 and tid ~= nil and tid > 0) then
		WindowSetShowing(rowWin, false)
		return false
	end

	WindowSetDimensions(rowWin, rowWidth, 54)
	local textW = math.max(100, rowWidth - 54)
	if DoesWindowNameExist(rowWin .. "Desc") then
		WindowSetDimensions(rowWin .. "Desc", textW, 20)
		WindowSetScale(rowWin .. "Desc", uiScale * 0.88)
	end
	if DoesWindowNameExist(rowWin .. "WordPower") then
		WindowSetDimensions(rowWin .. "WordPower", textW, 18)
		WindowSetScale(rowWin .. "WordPower", uiScale * 0.76)
	end

	local iconName = rowWin .. "SquareIcon"
	local iconTexture, x, y = GetIconData(icon)
	DynamicImageSetTexture(iconName, iconTexture, x, y)
	DynamicImageSetTextureDimensions(iconName, 36, 36)
	WindowSetDimensions(iconName, 36, 36)
	DynamicImageSetTextureScale(iconName, 36.0 / 64.0)
	WindowSetTintColor(iconName, 255, 255, 255)
	WindowSetAlpha(iconName, 1.0)

	ApplyRectColor(rowWin .. "IconBorder", PAL.iconBorder)
	ApplyRectColor(rowWin .. "IconBG", PAL.iconBg)
	if DoesWindowNameExist(rowWin .. "Disabled") then
		WindowSetShowing(rowWin .. "Disabled", false)
	end
	if DoesWindowNameExist(rowWin .. "RowLine") then
		ApplyRectColor(rowWin .. "RowLine", PAL.rowRuleLine)
	end
	SetSpellRowHoverState(rowWin, false)

	local subTextW, subColor = BuildSpellSubline(abilityId, powerword, tithingcost, minskill, manacost)
	LabelSetText(rowWin .. "Desc", GetStringFromTid(tid))
	LabelSetTextColor(rowWin .. "Desc", PAL.inkPrimary.r, PAL.inkPrimary.g, PAL.inkPrimary.b)
	LabelSetText(rowWin .. "WordPower", subTextW)
	LabelSetTextColor(rowWin .. "WordPower", subColor.r, subColor.g, subColor.b)

	WindowSetId(rowWin, abilityId)
	WindowSetId(iconName, abilityId)
	WindowSetShowing(rowWin, true)
	return true
end

function Spellbook.InitMasteryIndexTab(explicitDialog)
	local this = explicitDialog or GetDialogFromActive()
	if not this or not DoesWindowNameExist(this) then return end

	local id = WindowGetId(this)
	local data = id and WindowData.Spellbook[id]
	if not data or not Spellbook[id] then return end

	local meta = GetSchoolMeta(701)
	local uiScale = WindowGetScale(this) or 1.0
	local rowW = meta.lw - 20

	-- 1. Left Page Scroll Header & Pooled 45 Mastery Entries (Created ONCE per book!)
	local leftScrollWindow = this .. "LeftScrollWindow"
	local leftParent       = leftScrollWindow .. "ScrollChild"
	local leftHdr          = leftParent .. "Index"
	WindowSetDimensions(leftHdr, rowW - 4, 20)
	WindowSetScale(leftHdr, uiScale * 0.80)
	LabelSetText(leftHdr, W("— 全マスタリー能力一覧 —"))
	LabelSetTextColor(leftHdr, PAL.inkSubtle.r, PAL.inkSubtle.g, PAL.inkSubtle.b)

	if not Spellbook[id].masteryPoolCreated then
		WindowClearAnchors(leftParent)
		WindowAddAnchor(leftParent, "topleft", leftScrollWindow, "topleft", 0, 0)

		local baseLeftItem = leftParent .. "ItemAll"
		local prevLeftWin = nil
		local shownCount = 0

		for i = 1, Spellbook.MASTERY_COUNT do
			local abilityId = data.firstSpellNum + i - 1
			local curWin = baseLeftItem .. i
			if not DoesWindowNameExist(curWin) then
				CreateWindowFromTemplate(curWin, "SpellbookSpellDef", leftParent)
			end
			if PopulateMasteryRow(curWin, abilityId, rowW, uiScale) then
				WindowClearAnchors(curWin)
				if not prevLeftWin then
					WindowAddAnchor(curWin, "topleft", leftParent, "topleft", 0, 24)
				else
					WindowAddAnchor(curWin, "bottomleft", prevLeftWin, "topleft", 0, 2)
				end
				prevLeftWin = curWin
				shownCount = shownCount + 1
			end
		end

		WindowSetDimensions(leftParent, rowW, 28 + shownCount * 56)
		ScrollWindowUpdateScrollRect(leftScrollWindow)

		-- Pre-create pooled Right Page Active Mastery slots (1..3)
		local rightParent = this .. "RightScrollWindowScrollChild"
		for i = 1, Spellbook.MAX_MASTERY_SPELL_COUNT do
			local actWin = rightParent .. "ItemActive" .. i
			if not DoesWindowNameExist(actWin) then
				CreateWindowFromTemplate(actWin, "SpellbookSpellDef", rightParent)
			end
			WindowSetShowing(actWin, false)
		end

		Spellbook[id].masteryPoolCreated = true
	end

	-- 2. Right Page Active Mastery Plaque & Pooled Active Spells (1..3)
	local rightScrollWindow = this .. "RightScrollWindow"
	local rightParent       = rightScrollWindow .. "ScrollChild"
	local rightRowW         = meta.rw - 18

	WindowClearAnchors(rightParent)
	WindowAddAnchor(rightParent, "topleft", rightScrollWindow, "topleft", 0, 0)

	if DoesWindowNameExist(rightParent .. "ActiveBannerBorder") then
		WindowSetDimensions(rightParent .. "ActiveBannerBorder", rightRowW, 44)
		ApplyRectColor(rightParent .. "ActiveBannerBorder", PAL.plaqueBorder)
	end
	if DoesWindowNameExist(rightParent .. "ActiveBannerBG") then
		WindowSetDimensions(rightParent .. "ActiveBannerBG", rightRowW - 2, 42)
		ApplyRectColor(rightParent .. "ActiveBannerBG", PAL.plaqueBg)
	end

	local activeLbl = rightParent .. "Active"
	WindowSetDimensions(activeLbl, rightRowW - 12, 38)
	WindowSetScale(activeLbl, uiScale * 0.86)

	local activeMasteryTid = Spellbook.ActiveMastery or 0
	local masteryData = (activeMasteryTid > 0) and Spellbook.ActiveMasteryIndex[activeMasteryTid] or nil

	if activeMasteryTid > 0 and masteryData then
		LabelSetText(activeLbl, W("現在選択中:\n") .. GetStringFromTid(activeMasteryTid))
		LabelSetTextColor(activeLbl, PAL.inkPrimary.r, PAL.inkPrimary.g, PAL.inkPrimary.b)
	else
		LabelSetText(activeLbl, W("現在発動中のマスタリーを確認中\n(右上の [マスタリー切替] で変更可)"))
		LabelSetTextColor(activeLbl, PAL.inkSubtle.r, PAL.inkSubtle.g, PAL.inkSubtle.b)
	end

	local prevRightWin = nil
	local activeCount = 0
	for i = 1, Spellbook.MAX_MASTERY_SPELL_COUNT do
		local actWin = rightParent .. "ItemActive" .. i
		local abilityId = 0
		if masteryData then
			if i == 1 then
				abilityId = masteryData.SpellA or 0
			elseif i == 2 then
				abilityId = masteryData.SpellB or 0
			else
				abilityId = masteryData.Passive or 0
			end
		end

		if abilityId > 0 and PopulateMasteryRow(actWin, abilityId, rightRowW, uiScale) then
			WindowClearAnchors(actWin)
			if not prevRightWin then
				WindowAddAnchor(actWin, "topleft", rightParent, "topleft", 2, 54)
			else
				WindowAddAnchor(actWin, "bottomleft", prevRightWin, "topleft", 0, 6)
			end
			prevRightWin = actWin
			activeCount = activeCount + 1
		elseif DoesWindowNameExist(actWin) then
			WindowSetShowing(actWin, false)
		end
	end

	WindowSetDimensions(rightParent, rightRowW, 60 + activeCount * 62)
	ScrollWindowUpdateScrollRect(rightScrollWindow)
end

----------------------------------------------------------------
-- Casting, Hotbar Dragging & Rich Spell Tooltips
----------------------------------------------------------------

function Spellbook.SpellLButtonDown(flags)
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	local data = id and WindowData.Spellbook[id]
	if not data or not Spellbook[id] then return end

	local index = WindowGetId(SystemData.ActiveWindow.name)
	local curSpell = 0

	if not Spellbook.IsMasteryBook(id) then
		if not Spellbook[id].slotOwned[index] then
			return
		end
		local page = Spellbook[id].activeTab or 1
		curSpell = (page - 1) * Spellbook.numSpellsPerTab[data.firstSpellNum] + index + data.firstSpellNum - 1
	else
		curSpell = index
	end

	if Spellbook.PassiveSpellSet[curSpell] then
		return
	end

	local icon, serverId = GetAbilityData(curSpell)
	WindowSetMoving(this, false)
	if flags == SystemData.ButtonFlags.CONTROL then
		local blockBar = HotbarSystem.GetNextHotbarId()
		Interface.SaveBoolean("Hotbar" .. blockBar .. "_IsBlockbar", true)
		HotbarSystem.SpawnNewHotbar()
		HotbarSystem.SetActionOnHotbar(SystemData.UserAction.TYPE_SPELL, serverId or curSpell, icon, blockBar, 1)

		local scaleFactor = 1 / InterfaceCore.scale
		local propWindowWidth = Hotbar.BUTTON_SIZE
		local propWindowHeight = Hotbar.BUTTON_SIZE

		local mouseX = SystemData.MousePosition.x - 30
		local propWindowX = (mouseX + (propWindowWidth / scaleFactor) > SystemData.screenResolution.x) and (mouseX - (propWindowWidth / scaleFactor)) or mouseX
		local mouseY = SystemData.MousePosition.y - 15
		local propWindowY = (mouseY + (propWindowHeight / scaleFactor) > SystemData.screenResolution.y) and (mouseY - (propWindowHeight / scaleFactor)) or mouseY

		WindowSetOffsetFromParent("Hotbar" .. blockBar, propWindowX * scaleFactor, propWindowY * scaleFactor)
		WindowSetMoving("Hotbar" .. blockBar, true)
	elseif serverId ~= nil then
		DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_SPELL, serverId, icon)
	end
end

function Spellbook.SpellLButtonUp()
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return
	end
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	local data = id and WindowData.Spellbook[id]
	if not data or not Spellbook[id] then return end

	local index = WindowGetId(SystemData.ActiveWindow.name)
	local curSpell = 0

	if not Spellbook.IsMasteryBook(id) then
		if not Spellbook[id].slotOwned[index] then
			return
		end
		local page = Spellbook[id].activeTab or 1
		curSpell = (page - 1) * Spellbook.numSpellsPerTab[data.firstSpellNum] + index + data.firstSpellNum - 1
	else
		curSpell = index
	end

	if Spellbook.PassiveSpellSet[curSpell] then
		return
	end

	local _, serverId = GetAbilityData(curSpell)
	if serverId ~= nil then
		UserActionCastSpell(serverId)
		SystemData.ActiveWindow.name = this
	end
end

function Spellbook.SpellMouseOver()
	if CharacterSheet and CharacterSheet.UpdateStatus then
		CharacterSheet.UpdateStatus()
	end

	local activeBtn = SystemData.ActiveWindow.name
	local this = GetDialogFromActive()
	if not this then return end
	local id = WindowGetId(this)
	local index = WindowGetId(activeBtn)
	local data = id and WindowData.Spellbook[id]
	if not data or not Spellbook[id] then return end

	local curSpell = 0
	if not Spellbook.IsMasteryBook(id) then
		if Spellbook[id].slotOwned[index] then
			SetSpellRowHoverState(activeBtn, true)
		end
		local page = Spellbook[id].activeTab or 1
		curSpell = (page - 1) * Spellbook.numSpellsPerTab[data.firstSpellNum] + index + data.firstSpellNum - 1
	else
		SetSpellRowHoverState(activeBtn, true)
		curSpell = index
	end

	local _, serverId, _, _, reagents, _, tithingcost, minskill, manacost = GetAbilityData(curSpell)
	local reagentsStr = L""
	local tithingStr  = L""
	local minskillStr = L"<BR>"
	local manacostStr = L""

	if reagents ~= nil and reagents ~= "" then
		reagentsStr = L"<BR>== " .. GetStringFromTid(1002127) .. L" ==<BR>" .. StringToWString(reagents)
	end

	if tithingcost ~= nil and tithingcost > 0 then
		if serverId >= 201 and serverId <= 210 then
			tithingStr = L"<BR>" .. GetStringFromTid(1062099) .. StringToWString(tostring(tithingcost))
		elseif serverId >= 701 and serverId <= 706 then
			tithingStr = L"<BR>" .. GetStringFromTid(1115718) .. StringToWString(tostring(tithingcost))
		elseif serverId == 707 or serverId == 721 or serverId == 725 or serverId == 728 or serverId == 730 or serverId == 736 then
			tithingStr = L"<BR>" .. GetStringFromTid(1115718) .. StringToWString(tostring(tithingcost))
		elseif serverId == 719 or serverId == 720 then
			tithingStr = L"<BR>" .. GetStringFromTid(1062099) .. StringToWString(tostring(tithingcost))
		end
	end

	local skillId = 0
	local skillLevel = 0
	if curSpell > 0 and curSpell < 65 then
		minskill = SpellsInfo.GetMinSkill(curSpell)
		skillId = 32
	elseif curSpell >= 101 and curSpell <= 200 then
		minskill = SpellsInfo.GetMinSkill(curSpell)
		skillId = 38
	elseif curSpell >= 201 and curSpell <= 300 then
		skillId = 13
	elseif curSpell >= 401 and curSpell <= 500 then
		skillId = 9
	elseif curSpell >= 501 and curSpell <= 600 then
		skillId = 39
	elseif curSpell >= 601 and curSpell <= 677 then
		skillId = 46
	elseif curSpell >= 678 and curSpell <= 700 then
		skillId = 37
	end

	if curSpell < 701 and skillId > 0 then
		skillLevel = SpellsInfo.GetSkillLevel(skillId)
	end

	if minskill ~= nil then
		minskillStr = minskillStr .. L"<BR>" .. GetStringFromTid(1062101) .. L" " .. StringToWString(tostring(minskill))
	end

	if WindowData.PlayerStatus and WindowData.PlayerStatus["Race"] == 1 and skillLevel < 20 then
		skillLevel = 20
	end
	local spelldamage = L""

	if skillId > 0 then
		minskill = minskill or 0
		local maxskill = SpellsInfo.GetMaxSkill(minskill, curSpell)
		if maxskill > minskill then
			minskillStr = minskillStr .. L"<BR>Max Skill: " .. StringToWString(tostring(maxskill))
		end

		local variation = SpellsInfo.GetVariation(curSpell)
		local success = (variation and variation > 0) and (((skillLevel - minskill) * 100) / variation) or 100
		if skillLevel < minskill then
			success = 0
		elseif variation and skillLevel > minskill + variation then
			success = 100
		end
		success = string.format("%1.1f", success)

		minskillStr = minskillStr .. L"<BR><BR>Success Chance: " .. StringToWString(tostring(success)) .. L"%<BR>"
		local spellspeed = SpellsInfo.GetSpellSpeed(curSpell)
		if spellspeed then
			minskillStr = minskillStr .. L"<BR>Casting Speed: " .. spellspeed .. L"s<BR>"
		end
		spelldamage = SpellsInfo.GetSpellDamage(curSpell)
	end

	if manacost ~= nil then
		local lmcPct = tonumber(WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus["LowerManaCost"]) or 0
		local lmcMana = math.floor(manacost - (manacost * (lmcPct / 100)))
		if BuffDebuff and BuffDebuff.BuffWindowId and BuffDebuff.BuffWindowId[1104] then
			lmcMana = 0
		end
		manacostStr = L"<BR>" .. GetStringFromTid(1062100) .. L" " .. StringToWString(tostring(lmcMana)) .. L" (" .. StringToWString(tostring(manacost)) .. L")"
	end

	local itemData = {
		windowName = this,
		itemId     = curSpell,
		itemType   = WindowData.ItemProperties.TYPE_ACTION,
		actionType = SystemData.UserAction.TYPE_SPELL,
		detail     = ItemProperties.DETAIL_LONG,
		title      = L"",
		body       = reagentsStr .. tithingStr .. minskillStr .. spelldamage .. manacostStr,
	}
	ItemProperties.SetActiveItem(itemData)
end

function Spellbook.SpellMouseOverEnd()
	local activeBtn = SystemData.ActiveWindow.name
	if activeBtn then
		SetSpellRowHoverState(activeBtn, false)
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
end

function Spellbook.RegisterSpellIcon(spellbookId, buttonId, serverId)
	local buttonName = "Spellbook_" .. spellbookId .. "TabWindowButton" .. buttonId
	HotbarSystem.RegisterSpellIcon(buttonName, serverId)
end

function Spellbook.ShutdownSpellIcon()
	if Interface and Interface.IsShuttingDown then return end
	HotbarSystem.UnregisterSpellIcon(SystemData.ActiveWindow.name)
end

function Spellbook.IsMasteryBook(id)
	return (WindowData.Spellbook[id] ~= nil and WindowData.Spellbook[id].firstSpellNum == 701)
end

function Spellbook.OnMasteryUpdate(windowName, allowPeriodicScan)
	if not windowName or not DoesWindowNameExist(windowName) then return end
	local objectId = WindowGetId(windowName)
	if not Spellbook.IsMasteryBook(objectId) then return end

	if Spellbook.UpdateMasteryBook == 0 and not allowPeriodicScan then
		return
	end

	local currentMastery = 0
	if Spellbook.UpdateMasteryBook ~= 0 and Spellbook.UpdateMasteryBook ~= 1 then
		for i = 1, #Spellbook.MasteryBookTIDs do
			if Spellbook.MasteryBookTIDs[i] == Spellbook.UpdateMasteryBook then
				currentMastery = Spellbook.UpdateMasteryBook
				break
			end
		end
	end
	Spellbook.UpdateMasteryBook = 0

	if currentMastery == 0 then
		local acquiredTemp = false
		if not WindowData.ObjectInfo[objectId] then
			if Artemis and Artemis.DataStore and Artemis.DataStore.Acquire then
				Artemis.DataStore:Acquire("ObjectInfo", objectId, "SpellbookMastery")
			else
				RegisterWindowData(WindowData.ObjectInfo.Type, objectId)
			end
			acquiredTemp = true
		end

		local props = ItemProperties.GetObjectPropertiesArray(objectId, "Spellbook.OnMasteryUpdate")
		if not props or not props.PropertiesTids then
			if acquiredTemp then
				if Artemis and Artemis.DataStore and Artemis.DataStore.Release then
					Artemis.DataStore:Release("ObjectInfo", objectId, "SpellbookMastery")
				elseif not ContainerWindow or ContainerWindow.CanUnregisterObjectInfo(objectId) then
					UnregisterWindowData(WindowData.ObjectInfo.Type, objectId)
				end
			end
			return
		end

		for j = 1, #props.PropertiesTids do
			local indexTID = props.PropertiesTids[j]
			for i = 1, #Spellbook.MasteryBookTIDs do
				if Spellbook.MasteryBookTIDs[i] == indexTID then
					currentMastery = indexTID
					break
				end
			end
			if currentMastery ~= 0 then
				break
			end
		end

		if acquiredTemp then
			if Artemis and Artemis.DataStore and Artemis.DataStore.Release then
				Artemis.DataStore:Release("ObjectInfo", objectId, "SpellbookMastery")
			elseif not ContainerWindow or ContainerWindow.CanUnregisterObjectInfo(objectId) then
				UnregisterWindowData(WindowData.ObjectInfo.Type, objectId)
			end
		end
	end

	local bookState = Spellbook[objectId]
	local prevMastery = (bookState and bookState.activeMasteryTid) or Spellbook.ActiveMastery
	if currentMastery ~= prevMastery or currentMastery ~= Spellbook.ActiveMastery then
		Spellbook.ActiveMastery = currentMastery
		if bookState then
			bookState.activeMasteryTid = currentMastery
		end
		Spellbook.InitMasteryIndexTab(windowName)
	end
end
