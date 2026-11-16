----------------------------------------------------------------
-- Artemis Combat HUD, Mobile Health Bars, Target HUD & Buff Bar
-- File: Modules/CombatHUD.lua
--
-- Implements Category 6 (Status, Combat HUD & Buffs):
-- 1. NameColor & HealthBarColor (Notoriety & Status visual states)
-- 2. HealthBarManager & MobileHealthBar (Pulled Mobile HP Bars)
-- 3. TargetWindow (Current Target HUD with HP%, Status & Distance)
-- 4. PartyHealthBar (Party Member HP/Mana/Stam + 1-click Heal/Cure)
-- 5. BuffDebuff (Buff/Debuff Icon Cards with live countdown timers)
-- 6. Artemis.Settings ("Status" module integration)
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.CombatHUD = Artemis.CombatHUD or {}

local CombatHUD = Artemis.CombatHUD
CombatHUD.SCALE_PRESETS = { 70, 80, 90, 100 }

----------------------------------------------------------------
-- 1. NameColor & HealthBarColor (Global C++ / Native Compatibility)
----------------------------------------------------------------
NameColor = NameColor or {}
NameColor.Notoriety = {
	NONE         = 1,
	INNOCENT     = 2,
	FRIEND       = 3,
	CANATTACK    = 4,
	CRIMINAL     = 5,
	ENEMY        = 6,
	MURDERER     = 7,
	INVULNERABLE = 8,
}

NameColor.TextColors = {
	[1] = { r = 215, g = 222, b = 232 }, -- NONE (Slate Grey)
	[2] = { r = 96,  g = 195, b = 255 }, -- INNOCENT (Sky Blue)
	[3] = { r = 60,  g = 228, b = 64  }, -- FRIEND (UO Vivid Green)
	[4] = { r = 203, g = 213, b = 225 }, -- CANATTACK (Neutral Grey)
	[5] = { r = 180, g = 190, b = 205 }, -- CRIMINAL (Criminal Grey)
	[6] = { r = 251, g = 146, b = 60  }, -- ENEMY (Vibrant Orange)
	[7] = { r = 248, g = 113, b = 113 }, -- MURDERER (Crimson Red)
	[8] = { r = 250, g = 204, b = 21  }, -- INVULNERABLE (Amber Gold)
}

NameColor.BorderColors = {
	[1] = { r = 71,  g = 85,  b = 105, a = 0.95 },
	[2] = { r = 38,  g = 142, b = 218, a = 0.95 },
	[3] = { r = 28,  g = 180, b = 36,  a = 0.95 },
	[4] = { r = 100, g = 116, b = 139, a = 0.95 },
	[5] = { r = 120, g = 132, b = 152, a = 0.95 },
	[6] = { r = 217, g = 119, b = 36,  a = 0.95 },
	[7] = { r = 210, g = 52,  b = 62,  a = 0.95 },
	[8] = { r = 202, g = 158, b = 18,  a = 0.95 },
}

NameColor.AuraColors = NameColor.TextColors

function NameColor.UpdateLabelNameColor(windowTextName, visualStateId)
	if not windowTextName or not DoesWindowNameExist(windowTextName) then
		return
	end
	local col = NameColor.TextColors[tonumber(visualStateId) or 1] or NameColor.TextColors[1]
	LabelSetTextColor(windowTextName, col.r, col.g, col.b)
end

function NameColor.UpdateEditBoxNameColor(windowTextName, visualStateId)
	if not windowTextName or not DoesWindowNameExist(windowTextName) then
		return
	end
	local col = NameColor.TextColors[tonumber(visualStateId) or 1] or NameColor.TextColors[1]
	TextEditBoxSetTextColor(windowTextName, col.r, col.g, col.b)
end

HealthBarColor = HealthBarColor or {}
HealthBarColor.HealthVisualState = { Default = 1, Poison = 2, Cursed = 3 }
HealthBarColor.BarColor = {
	[1] = { r = 16,  g = 185, b = 129, a = 0.95 }, -- Default (Emerald)
	[2] = { r = 34,  g = 197, b = 94,  a = 0.95 }, -- Poison (Neon Green)
	[3] = { r = 234, g = 179, b = 8,   a = 0.95 }, -- Cursed / Paralyzed / Yellow (Amber Gold)
}

function HealthBarColor.UpdateHealthBarColor(windowTintName, visualStateId)
	if not windowTintName or not DoesWindowNameExist(windowTintName) then
		return
	end
	local idx = (tonumber(visualStateId) or 0) + 1
	local hue = HealthBarColor.BarColor[idx] or HealthBarColor.BarColor[1]
	WindowSetTintColor(windowTintName, hue.r, hue.g, hue.b)
end

-- PetWindow & MobilesOnScreen tables
PetWindow = PetWindow or {}
MobilesOnScreen = MobilesOnScreen or {}
MobilesOnScreen.isDirty = false

function MobilesOnScreen.IsPet(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	if type(IsObjectIdPet) == "function" then
		local ok, res = pcall(IsObjectIdPet, mobileId)
		if ok and res == true then
			return true
		end
	end
	if PetWindow and PetWindow.IsActivePet and PetWindow.IsActivePet[mobileId] then
		return true
	end
	if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].MyPet == true then
		return true
	end
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for i = 1, #WindowData.Pets.PetId do
			if tonumber(WindowData.Pets.PetId[i]) == mobileId then
				return true
			end
		end
	end
	return false
end

-- Safe helper for Interface.GetMobileData
if Interface and not Interface.GetMobileData then
	function Interface.GetMobileData(mobileId, doNotRelease)
		if not mobileId or mobileId == 0 or not WindowData or not WindowData.MobileStatus then
			return nil
		end
		return WindowData.MobileStatus[mobileId]
	end
end

----------------------------------------------------------------
-- 2. Settings & Persistence Helpers ("Status" Module)
----------------------------------------------------------------
CombatHUD.Defaults = {
	ShowTargetHUD       = true,
	ShowBuffBar         = true,
	ShowPetWindow       = true,
	PetWindowLocked     = false,
	PetWindowCollapsed  = false,
	ShowMobilesOnScreen = true,
	MoSLocked           = false,
	MoSCollapsed        = false,
	MoSSortByDistance   = false,
	MoSDockspotLocked   = false,
	MoSCloseLimit       = 8,
	MoSQuickSpell1      = 0, -- 0 = Auto (Heal / Close Wounds)
	MoSQuickSpell2      = 0, -- 0 = Auto (Cure / Cleanse By Fire)
	MoSQuickSpell3      = 0, -- 0 = Auto (Greater Heal / Remove Curse)
	RightClickCloseBar  = true,
	AutoCloseDeadBars   = false,
	MobileBarScalePct   = 100,
	TargetHUDScalePct   = 100,
	TargetLocked        = false,
	TargetFrameMode     = "both", -- "both" or "hp_only"
	ShowTargetButtons   = true,
	BuffBarScalePct     = 100,
	BuffExpandDir       = "right", -- "right", "left", "down"
	BuffMaxPerRow       = 8,
}

function CombatHUD.GetSetting(key)
	local saveKey = "ArtemisCombatHUD_" .. tostring(key)
	local defVal = CombatHUD.Defaults[key]
	if type(defVal) == "boolean" then
		if Interface and Interface.LoadBoolean then
			local v = Interface.LoadBoolean(saveKey, defVal)
			if v ~= nil then return v end
		end
		return defVal
	elseif type(defVal) == "number" then
		if Interface and Interface.LoadNumber then
			local v = Interface.LoadNumber(saveKey, defVal)
			if v ~= nil then return tonumber(v) or defVal end
		end
		return defVal
	elseif type(defVal) == "string" then
		if Interface and Interface.LoadString then
			local v = Interface.LoadString(saveKey, defVal)
			if v ~= nil and v ~= "" then return tostring(v) end
		end
		return defVal
	end
	return defVal
end

function CombatHUD.SetSetting(key, val)
	local saveKey = "ArtemisCombatHUD_" .. tostring(key)
	local defVal = CombatHUD.Defaults[key]
	if type(defVal) == "boolean" then
		if Interface and Interface.SaveBoolean then
			Interface.SaveBoolean(saveKey, val == true)
		end
	elseif type(defVal) == "number" then
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber(saveKey, tonumber(val) or defVal)
		end
	elseif type(defVal) == "string" then
		if Interface and Interface.SaveString then
			Interface.SaveString(saveKey, tostring(val))
		end
	end
end


----------------------------------------------------------------
-- 5. TargetWindow (Ornate 3D Medallion & Portrait Current Target Gump)
----------------------------------------------------------------
TargetWindow = TargetWindow or {}
TargetWindow.WindowName = "TargetWindow"
TargetWindow.TargetId = 0
TargetWindow.TargetType = 0
TargetWindow.HasTarget = false
TargetWindow.MOBILE_TYPE = 2
TargetWindow.OBJECT_TYPE = 3
TargetWindow.CORPSE_TYPE = 4
TargetWindow.MobileType = 2
TargetWindow.ObjectType = 3
TargetWindow.CorpseType = 4
TargetWindow.WIDTH = 296
TargetWindow.HEIGHT = 76
TargetWindow.BAR_MAX_W = 212
TargetWindow.BAR_H = 18

TargetWindow.Buttons = TargetWindow.Buttons or {}
TargetWindow.PreviousTargets = TargetWindow.PreviousTargets or {}
TargetWindow.KnownPlayers = TargetWindow.KnownPlayers or {}
TargetWindow.KnownTamable = TargetWindow.KnownTamable or {}
TargetWindow.RegisterTime = TargetWindow.RegisterTime or {}
TargetWindow.CurrentCreature = nil
TargetWindow.Locked = false
TargetWindow.LastHPTexture = ""
TargetWindow.LastDist = -999
TargetWindow.LastUsingPaperdollTex = false
TargetWindow.ButtonRefreshAccum = 0
TargetWindow.LastNameW = nil
TargetWindow.LastNameCol = nil

TargetWindow.NotorietyFrameColors = {
	[1] = { r = 192, g = 204, b = 220 }, -- NONE (Silver-Grey)
	[2] = { r = 72,  g = 188, b = 255 }, -- INNOCENT (Royal Sky Blue)
	[3] = { r = 60,  g = 228, b = 64  }, -- FRIEND (UO Vivid Green)
	[4] = { r = 192, g = 204, b = 220 }, -- CANATTACK (Silver-Grey)
	[5] = { r = 175, g = 188, b = 205 }, -- CRIMINAL (Criminal Grey)
	[6] = { r = 255, g = 148, b = 48  }, -- ENEMY (Fiery Amber-Orange)
	[7] = { r = 255, g = 64,  b = 68  }, -- MURDERER (Crimson Red)
	[8] = { r = 255, g = 215, b = 68  }, -- INVULNERABLE (Royal Gold)
}
TargetWindow.AntiqueGoldColor = { r = 218, g = 172, b = 78 }
TargetWindow.HonorPurpleColor = { r = 192, g = 108, b = 255 }

TargetWindow.TextLabels = {
	"NameShadow",   "NameText",
	"Name2Shadow",  "Name2Text",
	"DistShadow",   "DistText",
	"HPValOutline", "HPValShadow", "HPValText",
}

function TargetWindow.SetOutlinedLabel(win, baseName, wStrOrStr, colR, colG, colB, useFit)
	local W = (Artemis and Artemis.W) or StringToWString
	local wStr = (type(wStrOrStr) == "wstring") and wStrOrStr or W(tostring(wStrOrStr or ""))
	local outlineName = win .. baseName .. "Outline"
	local shadowName  = win .. baseName .. "Shadow"
	local textName    = win .. baseName .. "Text"
	if DoesWindowNameExist(outlineName) then
		if useFit and WindowUtils and WindowUtils.FitTextToLabel then
			WindowUtils.FitTextToLabel(outlineName, wStr)
		else
			LabelSetText(outlineName, wStr)
		end
		LabelSetTextColor(outlineName, 0, 0, 0)
	end
	if DoesWindowNameExist(shadowName) then
		if useFit and WindowUtils and WindowUtils.FitTextToLabel then
			WindowUtils.FitTextToLabel(shadowName, wStr)
		else
			LabelSetText(shadowName, wStr)
		end
		LabelSetTextColor(shadowName, 0, 0, 0)
	end
	if DoesWindowNameExist(textName) then
		if useFit and WindowUtils and WindowUtils.FitTextToLabel then
			WindowUtils.FitTextToLabel(textName, wStr)
		else
			LabelSetText(textName, wStr)
		end
		if colR and colG and colB then
			LabelSetTextColor(textName, colR, colG, colB)
		end
	end
end

function TargetWindow.GetWinScale()
	local pct = TargetWindow.GetScalePct()
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	return baseScale * (pct / 100.0)
end

function TargetWindow.SetTargetName(win, wStrOrStr, colR, colG, colB)
	local W = (Artemis and Artemis.W) or StringToWString
	local wStr = (type(wStrOrStr) == "wstring") and wStrOrStr or W(tostring(wStrOrStr or ""))
	TargetWindow.LastNameW = wStr
	TargetWindow.LastNameCol = { r = colR or 255, g = colG or 255, b = colB or 255 }

	local text1   = win .. "NameText"
	local shadow1 = win .. "NameShadow"
	local text2   = win .. "Name2Text"
	local shadow2 = win .. "Name2Shadow"
	if not DoesWindowNameExist(text1) then return end

	local winScale = TargetWindow.GetWinScale()
	local hasDist = (TargetWindow.LastDist and TargetWindow.LastDist >= 0)
	local visW1 = hasDist and 124 or 170
	local visW2 = 208

	-- First test if it fits on a single line at 0.90 scale
	local sc1 = 0.90
	local unscaledW1 = math.floor(visW1 / sc1 + 0.5)
	local unscaledH1 = math.floor(18 / sc1 + 0.5)
	WindowSetDimensions(text1, unscaledW1, unscaledH1)
	WindowSetDimensions(shadow1, unscaledW1, unscaledH1)
	WindowSetScale(text1, winScale * sc1)
	WindowSetScale(shadow1, winScale * sc1)
	LabelSetWordWrap(text1, false)
	LabelSetWordWrap(shadow1, false)
	LabelSetText(text1, wStr)
	local fullTextW = LabelGetTextDimensions(text1) or 0

	if fullTextW <= unscaledW1 or not DoesWindowNameExist(text2) then
		-- Fits on 1 line: center vertically in the upper header compartment (y=15)
		WindowClearAnchors(text1)
		WindowAddAnchor(text1, "topleft", win, "topleft", 78, 15)
		WindowClearAnchors(shadow1)
		WindowAddAnchor(shadow1, "topleft", win, "topleft", 79, 16)
		LabelSetText(shadow1, wStr)
		LabelSetTextColor(shadow1, 0, 0, 0)
		LabelSetText(text1, wStr)
		LabelSetTextColor(text1, colR or 255, colG or 255, colB or 255)
		if DoesWindowNameExist(text2) then
			LabelSetText(text2, L"")
			WindowSetShowing(text2, false)
		end
		if DoesWindowNameExist(shadow2) then
			LabelSetText(shadow2, L"")
			WindowSetShowing(shadow2, false)
		end
		return
	end

	-- Long name: use 2 lines at 0.82 scale (Line 1 at y=9, Line 2 at y=26 spanning full 208px width!)
	local sc2 = 0.82
	local line1MaxW = math.floor(visW1 / sc2 + 0.5)
	local line2MaxW = math.floor(visW2 / sc2 + 0.5)
	local lineH = math.floor(16 / sc2 + 0.5)

	WindowSetDimensions(text1, line1MaxW, lineH)
	WindowSetDimensions(shadow1, line1MaxW, lineH)
	WindowSetScale(text1, winScale * sc2)
	WindowSetScale(shadow1, winScale * sc2)

	-- Check if 0.82 scale alone makes it fit on 1 line
	LabelSetText(text1, wStr)
	local sc2FullW = LabelGetTextDimensions(text1) or 0
	if sc2FullW <= line1MaxW then
		WindowClearAnchors(text1)
		WindowAddAnchor(text1, "topleft", win, "topleft", 78, 18)
		WindowClearAnchors(shadow1)
		WindowAddAnchor(shadow1, "topleft", win, "topleft", 79, 19)
		LabelSetText(shadow1, wStr)
		LabelSetTextColor(shadow1, 0, 0, 0)
		LabelSetText(text1, wStr)
		LabelSetTextColor(text1, colR or 255, colG or 255, colB or 255)
		WindowSetShowing(text2, false)
		WindowSetShowing(shadow2, false)
		return
	end

	-- Split across Line 1 and Line 2 (prefer word boundary on spaces, fallback to char boundary)
	WindowClearAnchors(text1)
	WindowAddAnchor(text1, "topleft", win, "topleft", 78, 9)
	WindowClearAnchors(shadow1)
	WindowAddAnchor(shadow1, "topleft", win, "topleft", 79, 10)

	WindowSetDimensions(text2, line2MaxW, lineH)
	WindowSetDimensions(shadow2, line2MaxW, lineH)
	WindowSetScale(text2, winScale * sc2)
	WindowSetScale(shadow2, winScale * sc2)
	WindowClearAnchors(text2)
	WindowAddAnchor(text2, "topleft", win, "topleft", 78, 26)
	WindowClearAnchors(shadow2)
	WindowAddAnchor(shadow2, "topleft", win, "topleft", 79, 27)
	WindowSetShowing(text2, true)
	WindowSetShowing(shadow2, true)

	local totalLen = wstring.len(wStr)
	local fitIdx = 1
	for i = 1, totalLen do
		LabelSetText(text1, wstring.sub(wStr, 1, i))
		local tx = LabelGetTextDimensions(text1) or 0
		if tx > line1MaxW then
			break
		end
		fitIdx = i
	end

	local spaceChar = W(" ")
	local splitSpace = nil
	if fitIdx < totalLen and wstring.sub(wStr, fitIdx + 1, fitIdx + 1) == spaceChar then
		splitSpace = fitIdx + 1
	else
		local minSearch = math.max(1, math.floor(fitIdx * 0.45))
		for i = fitIdx, minSearch, -1 do
			if wstring.sub(wStr, i, i) == spaceChar then
				splitSpace = i
				break
			end
		end
	end

	local line1, line2
	if splitSpace then
		line1 = wstring.sub(wStr, 1, splitSpace - 1)
		line2 = wstring.sub(wStr, splitSpace + 1)
	else
		line1 = wstring.sub(wStr, 1, fitIdx)
		line2 = wstring.sub(wStr, fitIdx + 1)
	end
	while wstring.len(line2) > 0 and wstring.sub(line2, 1, 1) == spaceChar do
		line2 = wstring.sub(line2, 2)
	end

	LabelSetText(shadow1, line1)
	LabelSetTextColor(shadow1, 0, 0, 0)
	LabelSetText(text1, line1)
	LabelSetTextColor(text1, colR or 255, colG or 255, colB or 255)

	if WindowUtils and WindowUtils.FitTextToLabel then
		WindowUtils.FitTextToLabel(shadow2, line2)
		WindowUtils.FitTextToLabel(text2, line2)
	else
		LabelSetText(shadow2, line2)
		LabelSetText(text2, line2)
	end
	LabelSetTextColor(shadow2, 0, 0, 0)
	LabelSetTextColor(text2, colR or 255, colG or 255, colB or 255)
end

function TargetWindow.UpdateBarFill(fillWin, sparkWin, curVal, maxVal)
	if not DoesWindowNameExist(fillWin) then return 0 end
	local ratio = math.max(0.0, math.min(1.0, (tonumber(curVal) or 0) / math.max(1, tonumber(maxVal) or 1)))
	local fillW = math.floor(TargetWindow.BAR_MAX_W * ratio + 0.5)
	if fillW <= 0 then
		WindowSetShowing(fillWin, false)
		if sparkWin and DoesWindowNameExist(sparkWin) then
			WindowSetShowing(sparkWin, false)
		end
	else
		WindowSetShowing(fillWin, true)
		WindowSetDimensions(fillWin, fillW, TargetWindow.BAR_H)
		if sparkWin and DoesWindowNameExist(sparkWin) then
			WindowSetShowing(sparkWin, ratio > 0.02 and ratio < 0.995)
		end
	end
	return ratio
end

function TargetWindow.GetScalePct()
	local pct = tonumber(CombatHUD.GetSetting("TargetHUDScalePct")) or 100
	if pct < 70 or pct > 100 then pct = 100 end
	return pct
end

function TargetWindow.SetScalePct(pct)
	pct = math.max(70, math.min(100, math.floor((tonumber(pct) or 100) + 0.5)))
	CombatHUD.SetSetting("TargetHUDScalePct", pct)
	local win = TargetWindow.WindowName
	if DoesWindowNameExist(win) then
		local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local winScale = baseScale * (pct / 100.0)
		WindowSetScale(win, winScale)

		local scDist = 0.84
		for _, sfx in ipairs({ "DistShadow", "DistText" }) do
			local lbl = win .. sfx
			if DoesWindowNameExist(lbl) then
				WindowSetDimensions(lbl, math.floor(46 / scDist + 0.5), math.floor(18 / scDist + 0.5))
				WindowSetScale(lbl, winScale * scDist)
			end
		end

		for _, sfx in ipairs({ "HPValOutline", "HPValShadow", "HPValText" }) do
			local lbl = win .. sfx
			if DoesWindowNameExist(lbl) then
				WindowSetDimensions(lbl, 212, 18)
				WindowSetScale(lbl, winScale)
			end
		end

		if TargetWindow.LastNameW and TargetWindow.LastNameCol then
			TargetWindow.SetTargetName(
				win,
				TargetWindow.LastNameW,
				TargetWindow.LastNameCol.r,
				TargetWindow.LastNameCol.g,
				TargetWindow.LastNameCol.b
			)
		end

		for i = 1, #TargetWindow.Buttons do
			local slot = TargetWindow.Buttons[i]
			if DoesWindowNameExist(slot) then
				WindowSetScale(slot, winScale * 0.72)
			end
		end
	end
end

function TargetWindow.ApplyFrameColors(notoCol)
	local win = TargetWindow.WindowName
	if not DoesWindowNameExist(win) then return end
	notoCol = notoCol or TargetWindow.NotorietyFrameColors[1]
	local mode = CombatHUD.GetSetting("TargetFrameMode")
	if DoesWindowNameExist(win .. "HPFrame") then
		WindowSetTintColor(win .. "HPFrame", notoCol.r, notoCol.g, notoCol.b)
	end
	if DoesWindowNameExist(win .. "OuterFrame") then
		if mode == "hp_only" then
			local gold = TargetWindow.AntiqueGoldColor
			WindowSetTintColor(win .. "OuterFrame", gold.r, gold.g, gold.b)
		else
			WindowSetTintColor(win .. "OuterFrame", notoCol.r, notoCol.g, notoCol.b)
		end
	end
end

function TargetWindow.ApplyLockState()
	local win = TargetWindow.WindowName
	local isLocked = (CombatHUD.GetSetting("TargetLocked") == true)
	TargetWindow.Locked = isLocked
	if DoesWindowNameExist(win) then
		WindowSetMovable(win, not isLocked)
		if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
			Artemis.UI.Windows[win].movable = not isLocked
		end
	end
	local lockBtn = win .. "LockBtn"
	if DoesWindowNameExist(lockBtn) and Artemis.UI and Artemis.UI.UpdateIconButton then
		Artemis.UI.UpdateIconButton(lockBtn, {
			icon    = isLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
			style   = isLocked and "active" or "ghost",
			tooltip = isLocked
				and "位置ロック: ON (固定中)\nクリックでターゲットガンプの移動ロックを解除します。"
				or  "位置ロック: OFF (移動可能)\nクリックでターゲットガンプの現在位置をピン留め固定します。",
		})
	end
end

function TargetWindow.ToggleLock()
	local cur = (CombatHUD.GetSetting("TargetLocked") == true)
	CombatHUD.SetSetting("TargetLocked", not cur)
	TargetWindow.ApplyLockState()
end

function TargetWindow.Initialize()
	local UI = Artemis.UI
	local win = TargetWindow.WindowName

	-- Clean up legacy window name if it existed prior to reload
	if DoesWindowNameExist("ArtemisTargetHUD") then
		DestroyWindow("ArtemisTargetHUD")
	end
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end

	CreateWindowFromTemplate(win, "ArtemisTargetHUDTemplate", "Root")
	WindowSetDimensions(win, TargetWindow.WIDTH, TargetWindow.HEIGHT)

	-- Restore saved position (migrating from ArtemisTargetHUD if needed)
	local posKeyX = "ArtemisPosV3_" .. win .. "_X"
	local posKeyY = "ArtemisPosV3_" .. win .. "_Y"
	local savedX = (Interface and Interface.LoadNumber) and Interface.LoadNumber(posKeyX, nil) or nil
	local savedY = (Interface and Interface.LoadNumber) and Interface.LoadNumber(posKeyY, nil) or nil
	if savedX == nil or savedY == nil then
		savedX = (Interface and Interface.LoadNumber) and Interface.LoadNumber("ArtemisPosV3_ArtemisTargetHUD_X", nil) or nil
		savedY = (Interface and Interface.LoadNumber) and Interface.LoadNumber("ArtemisPosV3_ArtemisTargetHUD_Y", nil) or nil
	end

	if savedX ~= nil and savedY ~= nil and savedX >= 0 and savedY >= 0 and savedX < 3000 and savedY < 2000 then
		UI.Anchor(win, "topleft", "Root", "topleft", savedX, savedY)
	else
		UI.Anchor(win, "top", "Root", "top", 0, 44)
	end

	UI.Windows[win] = {
		name      = win,
		movable   = not (CombatHUD.GetSetting("TargetLocked") == true),
		savePos   = true,
		onLButtonDown = function()
			if TargetWindow.TargetId ~= 0 and HandleSingleLeftClkTarget then
				HandleSingleLeftClkTarget(TargetWindow.TargetId)
			end
		end,
		onLButtonUp = function()
			if TargetWindow.TargetId ~= 0 and SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
				if DragSlotDropObjectToObject then
					DragSlotDropObjectToObject(TargetWindow.TargetId)
				end
			end
		end,
		onLButtonDblClk = function()
			TargetWindow.OnItemDblClicked()
		end,
		onRClick = function(winName, flags)
			TargetWindow.OpenContextMenu(winName, flags)
		end,
		onMouseOver = function()
			if TargetWindow.TargetId ~= 0 and ItemProperties and ItemProperties.SetActiveItem then
				ItemProperties.SetActiveItem({
					windowName = win,
					itemId     = TargetWindow.TargetId,
					itemType   = WindowData.ItemProperties.TYPE_ITEM,
				})
			end
		end,
		onMouseOverEnd = function()
			if ItemProperties and ItemProperties.ClearMouseOverItem then
				ItemProperties.ClearMouseOverItem()
			end
		end,
	}

	-- Register CurrentTarget & Mobile/Object/Paperdoll events first so nothing can skip them
	if WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.Type then
		pcall(RegisterWindowData, WindowData.CurrentTarget.Type, 0)
		WindowRegisterEventHandler(win, WindowData.CurrentTarget.Event, "TargetWindow.UpdateTarget")
		WindowRegisterEventHandler(win, WindowData.MobileStatus.Event, "TargetWindow.MobileStatusUpdate")
		WindowRegisterEventHandler(win, WindowData.MobileName.Event, "TargetWindow.HandleUpdateNameEvent")
		if WindowData.ObjectInfo and WindowData.ObjectInfo.Event then
			WindowRegisterEventHandler(win, WindowData.ObjectInfo.Event, "TargetWindow.UpdateObjectInfo")
		end
		if WindowData.Paperdoll and WindowData.Paperdoll.Event then
			WindowRegisterEventHandler(win, WindowData.Paperdoll.Event, "TargetWindow.OnPaperdollUpdated")
		end
		WindowRegisterEventHandler(win, WindowData.HealthBarColor.Event, "TargetWindow.HandleTintHealthBarEvent")
	end

	-- Style glowing leading-edge meniscus spark
	UI.ApplyStyle(win .. "HPSpark", { r = 255, g = 240, b = 185, a = 0.92 })

	-- Header Position Lock 3D Pin Button
	UI.CreateIconButton(win, win .. "LockBtn", {
		icon     = "ui_icon_pos_unlocked",
		iconSize = 13,
		x        = 251,
		y        = 10,
		width    = 18,
		height   = 16,
		style    = "ghost",
		onClick  = function()
			TargetWindow.ToggleLock()
		end,
	})

	-- Header Close / Clear Button [X]
	UI.CreateButton(win, win .. "ClearBtn", {
		text      = "X",
		x         = 271,
		y         = 10,
		width     = 17,
		height    = 16,
		style     = "ghost",
		fontScale = 0.68,
		tooltip   = "ターゲット表示を閉じます",
		onClick   = function()
			TargetWindow.ClearPreviousTarget()
			WindowSetShowing(win, false)
		end,
	})

	if DoesWindowNameExist(win .. "Name2Text") then
		WindowSetShowing(win .. "Name2Text", false)
	end
	if DoesWindowNameExist(win .. "Name2Shadow") then
		WindowSetShowing(win .. "Name2Shadow", false)
	end

	TargetWindow.ApplyLockState()
	TargetWindow.ApplyFrameColors(TargetWindow.NotorietyFrameColors[1])
	TargetWindow.SetScalePct(TargetWindow.GetScalePct())
	WindowSetShowing(win, false)

	if WindowData and WindowData.CurrentTarget and (tonumber(WindowData.CurrentTarget.TargetId) or 0) ~= 0 then
		TargetWindow.UpdateTarget()
	end
end

function TargetWindow.ReleaseRegisteredPaperdoll()
	local prevPdId = TargetWindow.RegisteredPaperdollId
	TargetWindow.RegisteredPaperdollId = nil
	if prevPdId and prevPdId ~= 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll.Type then
		local playerId = (WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if prevPdId ~= playerId and not DoesWindowNameExist("PaperdollWindow" .. tostring(prevPdId)) then
			pcall(UnregisterWindowData, WindowData.Paperdoll.Type, prevPdId)
		end
	end
end

function TargetWindow.DestroyActionButtons()
	for i = 1, #TargetWindow.Buttons do
		if DoesWindowNameExist(TargetWindow.Buttons[i]) then
			DestroyWindow(TargetWindow.Buttons[i])
		end
	end
	TargetWindow.Buttons = {}
end

function TargetWindow.ClearPreviousTarget()
	local win = TargetWindow.WindowName
	local prevId = TargetWindow.TargetId
	local prevType = TargetWindow.TargetType
	TargetWindow.DestroyActionButtons()
	TargetWindow.ReleaseRegisteredPaperdoll()
	TargetWindow.TargetId = 0
	TargetWindow.TargetType = 0
	TargetWindow.HasTarget = false
	TargetWindow.CurrentCreature = nil
	TargetWindow.LastDist = -999
	TargetWindow.LastUsingPaperdollTex = false
	TargetWindow.PortraitRetryTicks = 0
	TargetWindow.LastNameW = nil
	TargetWindow.LastNameCol = nil

	if prevId and prevId ~= 0 then
		if prevType == TargetWindow.MOBILE_TYPE then
			if MobileHealthBar and MobileHealthBar.hasWindow[prevId] then
				MobileHealthBar.RefreshTargetHighlight(prevId)
			else
				local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
				local isParty = (PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(prevId)) or false
				if prevId ~= playerId and not isParty then
					local hasOverhead = DoesWindowNameExist("OverheadTextWindow_" .. tostring(prevId))
						or (OverheadBar and OverheadBar.HasWindow and OverheadBar.HasWindow(prevId))
					if not hasOverhead then
						pcall(UnregisterWindowData, WindowData.MobileName.Type, prevId)
					end
					if not (OverheadText and OverheadText.NeedsMobileStatus and OverheadText.NeedsMobileStatus(prevId)) then
						pcall(UnregisterWindowData, WindowData.MobileStatus.Type, prevId)
						pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, prevId)
					end
				end
			end
			TargetWindow.RegisterTime[prevId] = nil
			local max = #TargetWindow.PreviousTargets
			if TargetWindow.PreviousTargets[max] ~= prevId then
				table.insert(TargetWindow.PreviousTargets, prevId)
				if #TargetWindow.PreviousTargets > 50 then
					table.remove(TargetWindow.PreviousTargets, 1)
				end
			end
		elseif prevType == TargetWindow.OBJECT_TYPE or prevType == TargetWindow.CORPSE_TYPE then
			if TargetWindow.RegisteredObjInfo and TargetWindow.RegisteredObjInfo[prevId] then
				TargetWindow.RegisteredObjInfo[prevId] = nil
				if not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(prevId) then
					pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, prevId)
				end
			end
			if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[prevId] then
				pcall(UnregisterWindowData, WindowData.MobileStatus.Type, prevId)
			end
		end
	end

	if DoesWindowNameExist(win) then
		if DoesWindowNameExist(win .. "Portrait") then
			WindowSetShowing(win .. "Portrait", false)
		end
		if DoesWindowNameExist(win .. "Object") then
			WindowSetShowing(win .. "Object", false)
		end
		if DoesWindowNameExist(win .. "Name2Text") then
			WindowSetShowing(win .. "Name2Text", false)
		end
		if DoesWindowNameExist(win .. "Name2Shadow") then
			WindowSetShowing(win .. "Name2Shadow", false)
		end
	end
end

function TargetWindow.BindMonsterPortrait(pWin, id)
	if UpdatePortrait then
		pcall(UpdatePortrait, "target_portrait", true, id)
	end
	if DoesWindowNameExist(pWin) then
		local sc = 48.0 / 58.0
		WindowSetDimensions(pWin, 48, 48)
		DynamicImageSetTextureDimensions(pWin, 48, 48)
		DynamicImageSetTextureScale(pWin, sc)
		DynamicImageSetTexture(pWin, "target_portrait", 3, 3)
		DynamicImageSetTextureScale(pWin, sc)
		WindowSetTintColor(pWin, 255, 255, 255)
		WindowSetAlpha(pWin, 1.0)
		WindowSetShowing(pWin, true)
	end
end

function TargetWindow.OnPaperdollUpdated()
	local updId = WindowData and tonumber(WindowData.UpdateInstanceId) or 0
	if TargetWindow.HasTarget and TargetWindow.TargetType == TargetWindow.MOBILE_TYPE and TargetWindow.TargetId ~= 0 then
		if updId == 0 or updId == TargetWindow.TargetId then
			TargetWindow.UpdatePortraitOrIcon(TargetWindow.TargetId, TargetWindow.MOBILE_TYPE)
		end
	end
end

function TargetWindow.UpdatePortraitOrIcon(id, tType)
	local win = TargetWindow.WindowName
	if not DoesWindowNameExist(win) or not id or id == 0 then return end
	local pWin = win .. "Portrait"

	if tType == TargetWindow.MOBILE_TYPE then
		local usedPaperdoll = false
		local hasPd = (WindowData and WindowData.CurrentTarget and (WindowData.CurrentTarget.HasPaperdoll == true or WindowData.CurrentTarget.HasPaperdoll == 1)) or false
		if hasPd then
			if TargetWindow.RegisteredPaperdollId ~= id and WindowData and WindowData.Paperdoll and WindowData.Paperdoll.Type then
				TargetWindow.ReleaseRegisteredPaperdoll()
				pcall(RegisterWindowData, WindowData.Paperdoll.Type, id)
				TargetWindow.RegisteredPaperdollId = id
			end
			local textureData = SystemData and SystemData.PaperdollTexture and SystemData.PaperdollTexture[id]
			if textureData ~= nil and DoesWindowNameExist(pWin) then
				local cx, cy, sc, sliceSz
				if tonumber(textureData.IsLegacy) == 1 then
					cx = -88 - (tonumber(textureData.xOffset) or 0)
					cy = 14 - (tonumber(textureData.yOffset) or 0)
					sliceSz = 60
					sc = 48.0 / 60.0
				else
					cx = -11 - (tonumber(textureData.xOffset) or 0)
					cy = -191 - (tonumber(textureData.yOffset) or 0)
					sliceSz = 111
					sc = 48.0 / 111.0
				end
				local tx = math.max(0, math.floor(cx - sliceSz * 0.5 + 0.5))
				local ty = math.max(0, math.floor(cy - sliceSz * 0.5 + 0.5))
				WindowSetDimensions(pWin, 48, 48)
				DynamicImageSetTextureDimensions(pWin, 48, 48)
				DynamicImageSetTextureScale(pWin, sc)
				DynamicImageSetTexture(pWin, "paperdoll_texture" .. tostring(id), tx, ty)
				DynamicImageSetTextureScale(pWin, sc)
				WindowSetTintColor(pWin, 255, 255, 255)
				WindowSetAlpha(pWin, 1.0)
				WindowSetShowing(pWin, true)
				usedPaperdoll = true
				TargetWindow.PortraitRetryTicks = 0
			end
		end
		if not usedPaperdoll then
			TargetWindow.BindMonsterPortrait(pWin, id)
			TargetWindow.PortraitRetryTicks = 2
		end
		TargetWindow.LastUsingPaperdollTex = usedPaperdoll
		WindowSetShowing(win .. "Object", false)
	elseif tType == TargetWindow.CORPSE_TYPE then
		TargetWindow.BindMonsterPortrait(pWin, id)
		TargetWindow.PortraitRetryTicks = 2
		TargetWindow.LastUsingPaperdollTex = false
		WindowSetShowing(win .. "Object", false)
	elseif tType == TargetWindow.OBJECT_TYPE then
		if UpdatePortrait then
			pcall(UpdatePortrait, "target_portrait", false, 0)
		end
		TargetWindow.PortraitRetryTicks = 0
		WindowSetShowing(pWin, false)
		local itemData = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
		if itemData and EquipmentData and EquipmentData.UpdateItemIcon and DoesWindowNameExist(win .. "Object") then
			pcall(EquipmentData.UpdateItemIcon, win .. "Object", itemData)
			local h = itemData.hue
			if h and ((tonumber(h.r) or 0) > 0 or (tonumber(h.g) or 0) > 0 or (tonumber(h.b) or 0) > 0) then
				WindowSetTintColor(win .. "Object", tonumber(h.r) or 255, tonumber(h.g) or 255, tonumber(h.b) or 255)
			else
				WindowSetTintColor(win .. "Object", 255, 255, 255)
			end
			WindowSetShowing(win .. "Object", true)
		else
			WindowSetShowing(win .. "Object", false)
		end
	end
end

function TargetWindow.UpdateTarget()
	local win = TargetWindow.WindowName
	if not DoesWindowNameExist(win) then return end

	if not CombatHUD.GetSetting("ShowTargetHUD") then
		TargetWindow.ClearPreviousTarget()
		WindowSetShowing(win, false)
		return
	end

	local newId = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
	local tType = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetType)) or 0

	if SmartTarget and SmartTarget.SuppressIntermediateTargetId and SmartTarget.SuppressIntermediateTargetId ~= 0 then
		if newId ~= SmartTarget.SuppressIntermediateTargetId then
			return
		end
	end

	if TargetWindow.TargetId ~= newId or TargetWindow.TargetType ~= tType then
		TargetWindow.ClearPreviousTarget()
	end

	if not WindowData or not WindowData.CurrentTarget or not WindowData.CurrentTarget.HasTarget or newId == 0 then
		TargetWindow.LastPolledTargetId = 0
		WindowSetShowing(win, false)
		return
	end

	TargetWindow.LastPolledTargetId = newId
	TargetWindow.TargetId = newId
	TargetWindow.TargetType = tType
	TargetWindow.HasTarget = true
	WindowSetShowing(win, true)

	if tType == TargetWindow.MOBILE_TYPE then
		if not (WindowData.MobileName and WindowData.MobileName[newId]) then
			pcall(RegisterWindowData, WindowData.MobileName.Type, newId)
		end
		pcall(RegisterWindowData, WindowData.MobileStatus.Type, newId)
		pcall(RegisterWindowData, WindowData.HealthBarColor.Type, newId)
		TargetWindow.RegisterTime[newId] = (Interface and Interface.TimeSinceLogin) or 0

		if CreaturesDB and CreaturesDB.GetName then
			local cName = CreaturesDB.GetName(newId)
			TargetWindow.CurrentCreature = cName and CreaturesDB[cName] or nil
		end

		TargetWindow.UpdatePortraitOrIcon(newId, tType)
		TargetWindow.UpdateMobile()
		TargetWindow.UpdateButtons()

		if MobileHealthBar and MobileHealthBar.hasWindow[newId] then
			MobileHealthBar.RefreshTargetHighlight(newId)
		end

		local max = #TargetWindow.PreviousTargets
		if TargetWindow.PreviousTargets[max] ~= newId then
			table.insert(TargetWindow.PreviousTargets, newId)
			if #TargetWindow.PreviousTargets > 50 then
				table.remove(TargetWindow.PreviousTargets, 1)
			end
		end
	elseif tType == TargetWindow.CORPSE_TYPE then
		TargetWindow.RegisteredObjInfo = TargetWindow.RegisteredObjInfo or {}
		if not (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[newId]) then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, newId)
			TargetWindow.RegisteredObjInfo[newId] = true
		end
		TargetWindow.UpdatePortraitOrIcon(newId, tType)
		TargetWindow.UpdateObjectOrCorpse(newId, "CORPSE")
	elseif tType == TargetWindow.OBJECT_TYPE then
		TargetWindow.RegisteredObjInfo = TargetWindow.RegisteredObjInfo or {}
		if not (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[newId]) then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, newId)
			TargetWindow.RegisteredObjInfo[newId] = true
		end
		TargetWindow.UpdatePortraitOrIcon(newId, tType)
		TargetWindow.UpdateObjectOrCorpse(newId, "OBJECT")
	else
		WindowSetShowing(win, false)
	end
end

function TargetWindow.UpdateMobile()
	local id = TargetWindow.TargetId
	local win = TargetWindow.WindowName
	if id == 0 or not DoesWindowNameExist(win) then return end

	-- Refresh portrait if target paperdoll texture just became available
	local hasPd = WindowData and WindowData.CurrentTarget and (WindowData.CurrentTarget.HasPaperdoll == true or WindowData.CurrentTarget.HasPaperdoll == 1)
	if not TargetWindow.LastUsingPaperdollTex and hasPd then
		if SystemData and SystemData.PaperdollTexture and SystemData.PaperdollTexture[id] ~= nil then
			TargetWindow.UpdatePortraitOrIcon(id, TargetWindow.MOBILE_TYPE)
		end
	end

	local notoIdx = MobileHealthBar.GetNotorietyIndex(id)
	local textCol = NameColor.TextColors[notoIdx] or NameColor.TextColors[1]
	local frameCol = TargetWindow.NotorietyFrameColors[notoIdx] or TargetWindow.NotorietyFrameColors[1]

	if Interface and Interface.CurrentHonor == id then
		textCol = TargetWindow.HonorPurpleColor
		frameCol = TargetWindow.HonorPurpleColor
	end

	TargetWindow.ApplyFrameColors(frameCol)
	TargetWindow.UpdateDistance(true)

	local mobNameW = (WindowData.MobileName and WindowData.MobileName[id] and WindowData.MobileName[id].MobName)
		or (WindowData.MobileStatus and WindowData.MobileStatus[id] and WindowData.MobileStatus[id].MobName)
	if mobNameW and wstring.len(mobNameW) > 0 then
		if Artemis and Artemis.ResolvePlayerStreamerAlias then
			mobNameW = Artemis.ResolvePlayerStreamerAlias(mobNameW, id)
		end
		TargetWindow.SetTargetName(win, mobNameW, textCol.r, textCol.g, textCol.b)
	end

	local mData = (Interface and Interface.GetMobileData and Interface.GetMobileData(id, true))
		or (WindowData.MobileStatus and WindowData.MobileStatus[id])
	local curHealth = (mData and tonumber(mData.CurrentHealth)) or 100
	local maxHealth = (mData and tonumber(mData.MaxHealth)) or 100
	local isDead = (mData and mData.IsDead == true) or false
	if maxHealth <= 0 then maxHealth = 100 end

	local pct = 0
	if not isDead then
		pct = math.max(0, math.min(100, math.floor((curHealth / maxHealth) * 100 + 0.5)))
	else
		curHealth = 0
	end
	if HotbarSystem then
		HotbarSystem.CurrentTargLife = pct
	end

	local visualState = 0
	if WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[id] then
		visualState = tonumber(WindowData.HealthBarColor[id].VisualStateId) or 0
	end
	local isInvul = (notoIdx == NameColor.Notoriety.INVULNERABLE)

	local hpTex = "target_hud_hp_fill"
	if visualState == 1 then
		hpTex = "target_hud_hp_poison"
	elseif visualState == 2 or isInvul then
		hpTex = "target_hud_hp_mortal"
	end

	if hpTex ~= TargetWindow.LastHPTexture then
		TargetWindow.LastHPTexture = hpTex
		if DoesWindowNameExist(win .. "HPFill") then
			DynamicImageSetTexture(win .. "HPFill", hpTex, 0, 0)
		end
	end

	local valText = tostring(pct) .. "%"
	if isDead then
		valText = "0% (DEAD)"
	elseif isInvul then
		valText = "100% (INVUL)"
		curHealth = maxHealth
	elseif maxHealth ~= 255 and maxHealth ~= 100 and maxHealth ~= 25 then
		valText = string.format("%d / %d", curHealth, maxHealth)
	end

	TargetWindow.UpdateBarFill(win .. "HPFill", win .. "HPSpark", curHealth, maxHealth)
	TargetWindow.SetOutlinedLabel(win, "HPVal", valText, 255, 255, 255, false)
end

function TargetWindow.UpdateObjectOrCorpse(id, tag)
	local win = TargetWindow.WindowName
	if not DoesWindowNameExist(win) then return end

	TargetWindow.UpdateDistance(true)

	local obj = WindowData.ObjectInfo and WindowData.ObjectInfo[id]
	local nameW = (obj and obj.name and wstring.len(obj.name) > 0) and obj.name or Artemis.W(tag)
	TargetWindow.SetTargetName(win, nameW, 255, 218, 110)

	local frameCol = (tag == "CORPSE") and { r = 185, g = 195, b = 212 } or TargetWindow.AntiqueGoldColor
	TargetWindow.ApplyFrameColors(frameCol)

	if TargetWindow.LastHPTexture ~= "target_hud_hp_mortal" then
		TargetWindow.LastHPTexture = "target_hud_hp_mortal"
		if DoesWindowNameExist(win .. "HPFill") then
			DynamicImageSetTexture(win .. "HPFill", "target_hud_hp_mortal", 0, 0)
		end
	end

	TargetWindow.UpdateBarFill(win .. "HPFill", win .. "HPSpark", (tag == "CORPSE") and 0 or 100, 100)
	TargetWindow.SetOutlinedLabel(win, "HPVal", tag, 255, 235, 175, false)
end

function TargetWindow.UpdateObjectInfo()
	if not WindowData or WindowData.UpdateInstanceId ~= TargetWindow.TargetId then
		return
	end
	if TargetWindow.TargetType == TargetWindow.CORPSE_TYPE then
		TargetWindow.UpdatePortraitOrIcon(TargetWindow.TargetId, TargetWindow.CORPSE_TYPE)
		TargetWindow.UpdateObjectOrCorpse(TargetWindow.TargetId, "CORPSE")
	elseif TargetWindow.TargetType == TargetWindow.OBJECT_TYPE then
		TargetWindow.UpdatePortraitOrIcon(TargetWindow.TargetId, TargetWindow.OBJECT_TYPE)
		TargetWindow.UpdateObjectOrCorpse(TargetWindow.TargetId, "OBJECT")
	end
end

function TargetWindow.UpdateDistance(skipNameRelayout)
	local win = TargetWindow.WindowName
	if not TargetWindow.HasTarget or TargetWindow.TargetId == 0 or not DoesWindowNameExist(win .. "DistText") then
		return
	end
	local oldHasDist = (TargetWindow.LastDist and TargetWindow.LastDist >= 0) or false
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if TargetWindow.TargetId == playerId or (DoesPlayerHaveItem and DoesPlayerHaveItem(TargetWindow.TargetId)) then
		if TargetWindow.LastDist ~= -1 then
			TargetWindow.LastDist = -1
			TargetWindow.SetOutlinedLabel(win, "Dist", "", 185, 225, 255, false)
		end
	else
		local dist = GetDistanceFromPlayer and GetDistanceFromPlayer(TargetWindow.TargetId) or -1
		if dist and dist >= 0 and dist <= 40 then
			if TargetWindow.LastDist ~= dist then
				TargetWindow.LastDist = dist
				TargetWindow.SetOutlinedLabel(win, "Dist", tostring(dist) .. "m", 185, 225, 255, false)
			end
		else
			if TargetWindow.LastDist ~= -1 then
				TargetWindow.LastDist = -1
				TargetWindow.SetOutlinedLabel(win, "Dist", "", 185, 225, 255, false)
			end
		end
	end
	local newHasDist = (TargetWindow.LastDist and TargetWindow.LastDist >= 0) or false
	if not skipNameRelayout and oldHasDist ~= newHasDist and TargetWindow.LastNameW and TargetWindow.LastNameCol then
		TargetWindow.SetTargetName(
			win,
			TargetWindow.LastNameW,
			TargetWindow.LastNameCol.r,
			TargetWindow.LastNameCol.g,
			TargetWindow.LastNameCol.b
		)
	end
end

function TargetWindow.GetActionsList(mobileId)
	local items = {}
	if not ContextMenu or not ContextMenu.DefaultValues or not mobileId or mobileId == 0 then
		return items
	end
	if IsBanker and IsBanker(mobileId) then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.OpenBankbox })
	end
	if IsBodDealer and IsBodDealer(mobileId) then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.BodRequest })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.Bribe })
	end
	if IsPartyMember and IsPartyMember(mobileId) then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.RemovePartyMember })
	elseif IsPlayer and IsPlayer(mobileId) then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.AddPartyMember })
	end
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId) then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetGuard })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetFollow })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetKill })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetStay })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetStop })
	elseif TargetWindow.KnownTamable[mobileId] == true then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.Tame })
	elseif TargetWindow.KnownTamable[mobileId] == nil and IsTamable and IsTamable(mobileId) then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.Tame })
	end
	return items
end

function TargetWindow.UpdateButtons()
	TargetWindow.DestroyActionButtons()
	if not CombatHUD.GetSetting("ShowTargetButtons") then
		return
	end
	local id = TargetWindow.TargetId
	local win = TargetWindow.WindowName
	if not id or id == 0 or not DoesWindowNameExist(win) or not WindowGetShowing(win) or (IsMobile and not IsMobile(id)) then
		return
	end

	local menuItems = TargetWindow.GetActionsList(id)
	local tscale = WindowGetScale(win) or 1.0
	for i = 1, #menuItems do
		local retCode = menuItems[i].returnCode
		if retCode then
			local iconId = 10000000 + retCode
			local name, x, y = GetIconData(iconId)
			if name and name ~= "" then
				local newWidth, newHeight = UOGetTextureSize("icon" .. tostring(iconId))
				local scale = 0.9
				local slot = win .. tostring(iconId) .. "Button"
				CreateWindowFromTemplate(slot, "TargetWindowBigButtonTemplate", "Root")
				if #TargetWindow.Buttons <= 0 then
					WindowAddAnchor(slot, "bottomleft", win, "topleft", 68, -2)
				else
					WindowAddAnchor(slot, "topright", TargetWindow.Buttons[#TargetWindow.Buttons], "topleft", 4, 0)
				end
				table.insert(TargetWindow.Buttons, slot)
				ButtonSetDisabledFlag(slot, false)
				WindowSetShowing(slot .. "Disabled", false)

				if newWidth and newHeight then
					DynamicImageSetTextureDimensions(slot .. "Icon", newWidth * scale, newHeight * scale)
					WindowSetDimensions(slot .. "Icon", newWidth * scale, newHeight * scale)
				end
				DynamicImageSetTexture(slot .. "Icon", name, x or 0, y or 0)
				DynamicImageSetTextureScale(slot .. "Icon", scale)
				WindowSetId(slot, retCode)
				WindowSetScale(slot, tscale * 0.72)
			end
		end
	end
	TargetWindow.RefreshButtons()
end

function TargetWindow.RefreshButtons()
	local id = TargetWindow.TargetId
	if not id or id == 0 then return end
	local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(id)) or 0
	for i = 1, #TargetWindow.Buttons do
		local slot = TargetWindow.Buttons[i]
		if DoesWindowNameExist(slot) then
			local code = WindowGetId(slot)
			if code == 110 or code == 111 or code == 120 then
				local dis = (dist > 8)
				ButtonSetDisabledFlag(slot, dis)
				WindowSetShowing(slot .. "Disabled", dis)
			elseif code == 301 then
				local dis = (dist > 3)
				if not dis and TargetWindow.CurrentCreature and TargetWindow.CurrentCreature.tamable and WindowData and WindowData.SkillsCSV and WindowData.SkillDynamicData then
					local serverId = WindowData.SkillsCSV[4] and WindowData.SkillsCSV[4].ServerId
					local skillData = serverId and WindowData.SkillDynamicData[serverId]
					local skillLevel = skillData and ((tonumber(skillData.TempSkillValue) or 0) / 10) or 120
					if skillLevel < TargetWindow.CurrentCreature.tamable then
						dis = true
					end
				end
				ButtonSetDisabledFlag(slot, dis)
				WindowSetShowing(slot .. "Disabled", dis)
			end
		end
	end
end

function TargetWindow.ButtonsUse()
	local activeName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not activeName then return end
	local wind = string.gsub(activeName, "Label", "")
	wind = string.gsub(wind, "Icon", "")
	if not DoesWindowNameExist(wind) or ButtonGetDisabledFlag(wind) then
		return
	end
	if TargetWindow.TargetId ~= 0 and ContextMenu and ContextMenu.RequestContextAction then
		ContextMenu.RequestContextAction(TargetWindow.TargetId, WindowGetId(wind))
	end
end

function TargetWindow.OnItemDblClicked()
	local id = TargetWindow.TargetId
	if not id or id == 0 then return end
	if IsMobile and IsMobile(id) then
		if IsBanker and IsBanker(id) and ContextMenu and ContextMenu.RequestContextAction then
			ContextMenu.RequestContextAction(id, ContextMenu.DefaultValues.OpenBankbox)
		elseif IsVendor and IsVendor(id) and ContextMenu and ContextMenu.RequestContextAction then
			ContextMenu.RequestContextAction(id, ContextMenu.DefaultValues.VendorBuy)
		elseif IsOldQuestGiver and IsOldQuestGiver(id) and ContextMenu and ContextMenu.RequestContextAction then
			ContextMenu.RequestContextAction(id, ContextMenu.DefaultValues.NPCTalk)
		elseif UserActionUseItem then
			UserActionUseItem(id, false)
		end
	elseif UserActionUseItem then
		UserActionUseItem(id, false)
	end
end

function TargetWindow.MobileStatusUpdate()
	if WindowData.UpdateInstanceId == TargetWindow.TargetId then
		TargetWindow.UpdateMobile()
	end
end

function TargetWindow.HandleUpdateNameEvent()
	if WindowData.UpdateInstanceId == TargetWindow.TargetId then
		TargetWindow.UpdateMobile()
	end
end

function TargetWindow.HandleTintHealthBarEvent()
	if WindowData.UpdateInstanceId == TargetWindow.TargetId then
		TargetWindow.UpdateMobile()
	end
end

function TargetWindow.BuildSettingsSubMenuItems()
	local W = (Artemis and Artemis.W) or StringToWString
	local curPct = TargetWindow.GetScalePct()
	local curMode = CombatHUD.GetSetting("TargetFrameMode")
	local showBtns = (CombatHUD.GetSetting("ShowTargetButtons") == true)
	local isLocked = (CombatHUD.GetSetting("TargetLocked") == true)
	local items = {}

	if TargetWindow.TargetId ~= 0 then
		table.insert(items, {
			str = W("ターゲットのHPバーを引き抜く"),
			flags = 0,
			returnCode = 4301,
			param = TargetWindow.TargetId,
		})
	end
	table.insert(items, {
		str = W((isLocked and "★ " or "    ") .. "ターゲットガンプの位置をロック"),
		flags = 0,
		returnCode = 4314,
		param = 0,
	})
	table.insert(items, {
		str = W((showBtns and "★ " or "    ") .. "NPC/ペット操作アイコンを上部に表示"),
		flags = 0,
		returnCode = 4313,
		param = 0,
	})
	table.insert(items, {
		str = W(((curMode == "both") and "★ " or "    ") .. "枠色連動: 外枠＋内リング＋HP枠"),
		flags = 0,
		returnCode = 4311,
		param = "both",
	})
	table.insert(items, {
		str = W(((curMode == "hp_only") and "★ " or "    ") .. "枠色連動: 内リング＋HP枠のみ (外枠は金)"),
		flags = 0,
		returnCode = 4312,
		param = "hp_only",
	})
	for i = 1, #CombatHUD.SCALE_PRESETS do
		local pct = CombatHUD.SCALE_PRESETS[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(items, {
			str = W(prefix .. "表示倍率: " .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = 4200 + pct,
			param = pct,
		})
	end
	return items
end

function TargetWindow.OnContextMenuSelection(returnCode, param)
	local code = tonumber(returnCode) or 0
	if code > 4200 and code <= 4300 then
		TargetWindow.SetScalePct(code - 4200)
	elseif code == 4311 then
		CombatHUD.SetSetting("TargetFrameMode", "both")
		TargetWindow.UpdateTarget()
	elseif code == 4312 then
		CombatHUD.SetSetting("TargetFrameMode", "hp_only")
		TargetWindow.UpdateTarget()
	elseif code == 4313 then
		CombatHUD.SetSetting("ShowTargetButtons", not (CombatHUD.GetSetting("ShowTargetButtons") == true))
		TargetWindow.UpdateButtons()
	elseif code == 4314 then
		TargetWindow.ToggleLock()
	elseif code == 4301 and tonumber(param) and tonumber(param) > 0 then
		MobileHealthBar.CreateHealthBar(tonumber(param), "pinned")
	elseif code == 4302 and tonumber(param) and tonumber(param) > 0 then
		if ContextMenu and ContextMenu.RequestServerContextMenu then
			ContextMenu.RequestServerContextMenu(tonumber(param))
		elseif RequestContextMenu then
			RequestContextMenu(tonumber(param))
		end
	end
end

function TargetWindow.OpenSettingsMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()
	local W = (Artemis and Artemis.W) or StringToWString
	local curPct = TargetWindow.GetScalePct()

	local scaleSub = {}
	for i = 1, #CombatHUD.SCALE_PRESETS do
		local pct = CombatHUD.SCALE_PRESETS[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(scaleSub, {
			str = W(prefix .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = 4200 + pct,
			param = pct,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ターゲットHUD 表示倍率 (" .. tostring(curPct) .. "%)"),
		0, 0, "null", false, scaleSub
	)

	local curMode = CombatHUD.GetSetting("TargetFrameMode")
	local frameSub = {
		{
			str = W(((curMode == "both") and "★ " or "    ") .. "外枠＋内リング＋HP枠をネーム色にする"),
			flags = 0,
			returnCode = 4311,
			param = "both",
		},
		{
			str = W(((curMode == "hp_only") and "★ " or "    ") .. "内リング＋HP枠のみネーム色 (外枠は金)"),
			flags = 0,
			returnCode = 4312,
			param = "hp_only",
		},
	}
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ネーム色フレーム連動範囲"),
		0, 0, "null", false, frameSub
	)

	local showBtns = (CombatHUD.GetSetting("ShowTargetButtons") == true)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((showBtns and "★ " or "    ") .. "NPC/ペット操作アイコンを上部に表示"),
		0, 4313, 0, false
	)

	local isLocked = (CombatHUD.GetSetting("TargetLocked") == true)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((isLocked and "★ " or "    ") .. "ターゲットガンプの位置をロック"),
		0, 4314, 0, false
	)

	if TargetWindow.TargetId ~= 0 then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("ターゲットのHPバーを引き抜く"),
			0, 4301, TargetWindow.TargetId, false
		)
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("ターゲットのメニューを開く"),
			0, 4302, TargetWindow.TargetId, false
		)
	end

	ContextMenu.ActivateLuaContextMenu(TargetWindow.OnContextMenuSelection)
end

function TargetWindow.OpenContextMenu(winName, flags)
	local tid = TargetWindow.TargetId or 0
	local isMod = (flags == SystemData.ButtonFlags.SHIFT) or (flags == SystemData.ButtonFlags.CONTROL)
	if not isMod and tid ~= 0 and ContextMenu and ContextMenu.RequestServerContextMenu then
		local W = (Artemis and Artemis.W) or StringToWString
		ContextMenu.RequestServerContextMenu(
			tid,
			{
				text = W("⚙ ターゲットHUD設定・HPバー引抜"),
				flags = 0,
				returnCode = -999,
				subMenu = TargetWindow.BuildSettingsSubMenuItems(),
			},
			TargetWindow.OnContextMenuSelection,
			TargetWindow.OpenSettingsMenu
		)
		return
	end
	TargetWindow.OpenSettingsMenu()
end

----------------------------------------------------------------
-- 6. PartyHealthBar (Party Member HP/Mana/Stam + Heal/Cure)
----------------------------------------------------------------
PartyHealthBar = PartyHealthBar or {}
PartyHealthBar.hasWindow = {}
PartyHealthBar.windowDisabled = {}
PartyHealthBar.WIDTH = 204
PartyHealthBar.HEIGHT = 56

function PartyHealthBar.HasWindow(mobileId)
	return PartyHealthBar.hasWindow[mobileId] == true
end

function PartyHealthBar.HasWindowByIndex(memberIndex)
	return DoesWindowNameExist("PartyHealthBar_" .. tostring(memberIndex))
end

function PartyHealthBar.GetWindowName(mobileId)
	local idx = HealthBarManager.GetMemberIndex(mobileId)
	return "PartyHealthBar_" .. tostring(idx)
end

function PartyHealthBar.CreateHealthBar(mobileId, useDefaultPos)
	local memberIndex = HealthBarManager.GetMemberIndex(mobileId)
	if memberIndex <= 0 then return end

	local windowName = "PartyHealthBar_" .. tostring(memberIndex)
	local UI = Artemis.UI
	local theme = Artemis.Config.Theme

	if not DoesWindowNameExist(windowName) then
		UI.CreateWindow({
			name      = windowName,
			width     = PartyHealthBar.WIDTH,
			height    = PartyHealthBar.HEIGHT,
			point     = "topleft",
			x         = 24,
			y         = 210 + (memberIndex - 1) * 62,
			visible   = true,
			movable   = true,
			savePos   = true,
			accent    = { r = 16, g = 185, b = 129, a = 1.0 },
			onLButtonDown = function()
				local mid = WindowGetId(windowName)
				if mid and mid > 0 and not PartyHealthBar.windowDisabled[mid] and HandleSingleLeftClkTarget then
					HandleSingleLeftClkTarget(mid)
				end
			end,
			onLButtonUp = function()
				local mid = WindowGetId(windowName)
				if mid and mid > 0 and SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
					if DragSlotDropObjectToObject then
						DragSlotDropObjectToObject(mid)
					end
				end
			end,
			onLButtonDblClk = function()
				local mid = WindowGetId(windowName)
				if mid and mid > 0 and not PartyHealthBar.windowDisabled[mid] and UserActionUseItem then
					UserActionUseItem(mid, false)
				end
			end,
			onRClick = function()
				local mid = WindowGetId(windowName)
				if mid and mid > 0 then
					if ContextMenu and ContextMenu.RequestServerContextMenu then
						ContextMenu.RequestServerContextMenu(mid)
					elseif RequestContextMenu then
						RequestContextMenu(mid)
					end
				end
			end,
		})

		UI.CreateLabel(windowName, windowName .. "Name", {
			text      = string.format("[P%d] Member", memberIndex),
			x         = 6,
			y         = 4,
			width     = 148,
			height    = 16,
			wordWrap  = false,
			color     = theme.TextPrimary,
			fontScale = 0.74,
		})

		-- Quick Heal [H] & Cure [C] Buttons
		UI.CreateButton(windowName, windowName .. "BtnHeal", {
			text      = "H",
			x         = PartyHealthBar.WIDTH - 42,
			y         = 4,
			width     = 18,
			height    = 16,
			style     = "primary",
			fontScale = 0.72,
			tooltip   = "クリックで回復呪文 (Greater Heal / Close Wounds) を詠唱",
			onClick   = function()
				local mid = WindowGetId(windowName)
				if mid and mid > 0 and UserActionCastSpellOnId then
					local spellId = (HealthBarManager.UseSchool == HealthBarManager.SpellSchools.CHIVALRY) and 201 or 29
					UserActionCastSpellOnId(spellId, mid)
				end
			end,
		})

		UI.CreateButton(windowName, windowName .. "BtnCure", {
			text      = "C",
			x         = PartyHealthBar.WIDTH - 22,
			y         = 4,
			width     = 18,
			height    = 16,
			style     = "default",
			fontScale = 0.72,
			tooltip   = "クリックで解毒呪文 (Arch Cure / Cleanse by Fire) を詠唱",
			onClick   = function()
				local mid = WindowGetId(windowName)
				if mid and mid > 0 and UserActionCastSpellOnId then
					local spellId = (HealthBarManager.UseSchool == HealthBarManager.SpellSchools.CHIVALRY) and 200 or 25
					UserActionCastSpellOnId(spellId, mid)
				end
			end,
		})

		-- HP Bar
		UI.CreateGauge(windowName, windowName .. "HPGauge", {
			x         = 6,
			y         = 21,
			width     = PartyHealthBar.WIDTH - 12,
			height    = 14,
			leftText  = "HP",
			rightText = "100%",
			fillColor = theme.HPNormal,
			fontScale = 0.72,
		})

		-- Mana & Stamina Mini Bars (Side by side)
		UI.CreateGauge(windowName, windowName .. "ManaGauge", {
			x         = 6,
			y         = 37,
			width     = 94,
			height    = 13,
			leftText  = "MP",
			rightText = "",
			fillColor = theme.ManaBar,
			fontScale = 0.68,
		})

		UI.CreateGauge(windowName, windowName .. "StamGauge", {
			x         = 104,
			y         = 37,
			width     = 94,
			height    = 13,
			leftText  = "SP",
			rightText = "",
			fillColor = theme.StamBar,
			fontScale = 0.68,
		})

		WindowRegisterEventHandler(windowName, WindowData.MobileStatus.Event, "PartyHealthBar.HandleMobileStatusUpdate")
		WindowRegisterEventHandler(windowName, WindowData.MobileName.Event, "PartyHealthBar.HandleMobileNameUpdate")
		WindowRegisterEventHandler(windowName, WindowData.HealthBarColor.Event, "PartyHealthBar.HandleHealthBarColorUpdate")
		WindowRegisterEventHandler(windowName, SystemData.Events.ENABLE_HEALTHBAR_WINDOW, "PartyHealthBar.HandleHealthBarStateUpdate")
		WindowRegisterEventHandler(windowName, SystemData.Events.DISABLE_HEALTHBAR_WINDOW, "PartyHealthBar.HandleHealthBarStateUpdate")
	end

	PartyHealthBar.RefreshHealthBar(memberIndex, mobileId)
end

function PartyHealthBar.RefreshHealthBar(memberIndex, mobileId)
	local windowName = "PartyHealthBar_" .. tostring(memberIndex)
	if not DoesWindowNameExist(windowName) then return end

	local prevId = WindowGetId(windowName)
	if prevId and prevId ~= 0 and prevId ~= mobileId then
		PartyHealthBar.hasWindow[prevId] = nil
		PartyHealthBar.windowDisabled[prevId] = nil
		local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
		if prevId ~= playerId and (not TargetWindow or TargetWindow.TargetId ~= prevId) and not MobileHealthBar.HasWindow(prevId) then
			pcall(UnregisterWindowData, WindowData.MobileStatus.Type, prevId)
			pcall(UnregisterWindowData, WindowData.MobileName.Type, prevId)
			pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, prevId)
		end
	end

	WindowSetId(windowName, mobileId or 0)
	if mobileId and mobileId > 0 then
		pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)
		pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
		pcall(RegisterWindowData, WindowData.HealthBarColor.Type, mobileId)
		PartyHealthBar.hasWindow[mobileId] = true
		PartyHealthBar.windowDisabled[mobileId] = false
		PartyHealthBar.UpdateName(mobileId)
		PartyHealthBar.UpdateStatus(mobileId)
		PartyHealthBar.UpdateHealthBarState(mobileId)
		WindowSetShowing(windowName, true)
	else
		WindowSetShowing(windowName, false)
	end
end

function PartyHealthBar.HandleMobileStatusUpdate()
	PartyHealthBar.UpdateStatus(WindowData.UpdateInstanceId)
end

function PartyHealthBar.HandleMobileNameUpdate()
	PartyHealthBar.UpdateName(WindowData.UpdateInstanceId)
end

function PartyHealthBar.HandleHealthBarColorUpdate()
	PartyHealthBar.UpdateStatus(WindowData.UpdateInstanceId)
end

function PartyHealthBar.HandleHealthBarStateUpdate()
	local mid = WindowGetId(SystemData.ActiveWindow.name)
	PartyHealthBar.UpdateHealthBarState(mid)
end

function PartyHealthBar.UpdateName(mobileId)
	if not PartyHealthBar.hasWindow[mobileId] then return end
	local idx = HealthBarManager.GetMemberIndex(mobileId)
	local windowName = "PartyHealthBar_" .. tostring(idx)
	if not DoesWindowNameExist(windowName) then return end

	local data = WindowData.MobileName and WindowData.MobileName[mobileId]
	if data and data.MobName then
		local labelW = Artemis.W(string.format("%d. ", idx)) .. data.MobName
		if WindowUtils and WindowUtils.FitTextToLabel then
			WindowUtils.FitTextToLabel(windowName .. "Name", labelW)
		else
			LabelSetText(windowName .. "Name", labelW)
		end
		NameColor.UpdateLabelNameColor(windowName .. "Name", (tonumber(data.Notoriety) or 0) + 1)
	end
end

function PartyHealthBar.UpdateStatus(mobileId)
	if not PartyHealthBar.hasWindow[mobileId] then return end
	local idx = HealthBarManager.GetMemberIndex(mobileId)
	local windowName = "PartyHealthBar_" .. tostring(idx)
	if not DoesWindowNameExist(windowName) then return end

	local mData = WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	if not mData then return end

	local curHP = tonumber(mData.CurrentHealth) or 0
	local maxHP = math.max(1, tonumber(mData.MaxHealth) or 100)
	local pct = math.floor((curHP / maxHP) * 100 + 0.5)
	local fillCol, leftTag = MobileHealthBar.ResolveBarColorAndTag(mobileId, curHP, maxHP, NameColor.Notoriety.FRIEND)

	if DoesWindowNameExist(windowName .. "HPGaugeLeftText") then
		LabelSetText(windowName .. "HPGaugeLeftText", Artemis.W(leftTag))
	end
	Artemis.UI.UpdateGauge(windowName .. "HPGauge", curHP, maxHP, tostring(pct) .. "%", fillCol)
	Artemis.UI.UpdateGauge(windowName .. "ManaGauge", tonumber(mData.CurrentMana) or 0, math.max(1, tonumber(mData.MaxMana) or 100), "", Artemis.Config.Theme.ManaBar)
	Artemis.UI.UpdateGauge(windowName .. "StamGauge", tonumber(mData.CurrentStamina) or 0, math.max(1, tonumber(mData.MaxStamina) or 100), "", Artemis.Config.Theme.StamBar)
end

function PartyHealthBar.UpdateHealthBarState(mobileId)
	if not PartyHealthBar.hasWindow[mobileId] then return end
	local idx = HealthBarManager.GetMemberIndex(mobileId)
	local windowName = "PartyHealthBar_" .. tostring(idx)
	if not DoesWindowNameExist(windowName) then return end

	local enabled = (not IsHealthBarEnabled) or (IsHealthBarEnabled(mobileId) == true)
	PartyHealthBar.windowDisabled[mobileId] = not enabled
	WindowSetAlpha(windowName, enabled and 1.0 or 0.5)
end

----------------------------------------------------------------
-- 7. AdvancedBuff & BuffDebuff (Original Vine Bracket Dockspots)
----------------------------------------------------------------
AdvancedBuff = AdvancedBuff or {}
AdvancedBuff.WindowNameGood = "AdvancedBuffGood"
AdvancedBuff.WindowNameEvil = "AdvancedBuffEvil"
AdvancedBuff.GoodLocked = false
AdvancedBuff.EvilLocked = false

-- Directions:
-- 1: ___| (Good: expand Left,  timer bottom)
-- 2: |___ (Evil: expand Right, timer bottom)
-- 3: |_   (Good: expand Up,    timer left)
-- 4: _|   (Evil: expand Up,    timer right)
-- 5: |--- (Good: expand Right, timer top)
-- 6: ---| (Evil: expand Left,  timer top)
-- 7: |-   (Evil: expand Down,  timer left)
-- 8: -|   (Good: expand Down,  timer right)
AdvancedBuff.GoodDirection = 1
AdvancedBuff.EvilDirection = 2

AdvancedBuff.ReverseOrderGood = {}
AdvancedBuff.ReverseOrderEvil = {}
AdvancedBuff.TableOrderGood = {}
AdvancedBuff.TableOrderEvil = {}
AdvancedBuff.PrevIconsGood = 0
AdvancedBuff.PrevIconsEvil = 0

function AdvancedBuff.ApplyLockButtonTexture(windowName, isLocked)
	local lockBtn = windowName .. "Lock"
	if not DoesWindowNameExist(lockBtn) then return end
	local texture = "UO_Core"
	if isLocked then
		ButtonSetTexture(lockBtn, InterfaceCore.ButtonStates.STATE_NORMAL, texture, 69, 341)
		ButtonSetTexture(lockBtn, InterfaceCore.ButtonStates.STATE_NORMAL_HIGHLITE, texture, 92, 341)
		ButtonSetTexture(lockBtn, InterfaceCore.ButtonStates.STATE_PRESSED, texture, 92, 341)
		ButtonSetTexture(lockBtn, InterfaceCore.ButtonStates.STATE_PRESSED_HIGHLITE, texture, 92, 341)
	else
		ButtonSetTexture(lockBtn, InterfaceCore.ButtonStates.STATE_NORMAL, texture, 117, 341)
		ButtonSetTexture(lockBtn, InterfaceCore.ButtonStates.STATE_NORMAL_HIGHLITE, texture, 142, 341)
		ButtonSetTexture(lockBtn, InterfaceCore.ButtonStates.STATE_PRESSED, texture, 142, 341)
		ButtonSetTexture(lockBtn, InterfaceCore.ButtonStates.STATE_PRESSED_HIGHLITE, texture, 142, 341)
	end
end

function AdvancedBuff.Initialize()
	-- Clean up legacy custom pill if it existed from a prior reload
	if DoesWindowNameExist("ArtemisBuffBar") then
		DestroyWindow("ArtemisBuffBar")
	end

	if not DoesWindowNameExist(AdvancedBuff.WindowNameGood) then
		CreateWindowFromTemplate(AdvancedBuff.WindowNameGood, "AdvancedBuff", "Root")
	end
	if WindowGetAnchorCount(AdvancedBuff.WindowNameGood) > 0 then
		WindowClearAnchors(AdvancedBuff.WindowNameGood)
	end
	WindowSetOffsetFromParent(AdvancedBuff.WindowNameGood, 451, 125)
	if WindowUtils and WindowUtils.RestoreWindowPosition then
		WindowUtils.RestoreWindowPosition(AdvancedBuff.WindowNameGood)
	end
	if WindowUtils and WindowUtils.LoadScale then
		WindowUtils.LoadScale(AdvancedBuff.WindowNameGood)
	end

	if not DoesWindowNameExist(AdvancedBuff.WindowNameEvil) then
		CreateWindowFromTemplate(AdvancedBuff.WindowNameEvil, "AdvancedBuff", "Root")
	end
	if WindowGetAnchorCount(AdvancedBuff.WindowNameEvil) > 0 then
		WindowClearAnchors(AdvancedBuff.WindowNameEvil)
	end
	WindowSetOffsetFromParent(AdvancedBuff.WindowNameEvil, 585, 125)
	if WindowUtils and WindowUtils.RestoreWindowPosition then
		WindowUtils.RestoreWindowPosition(AdvancedBuff.WindowNameEvil)
	end
	if WindowUtils and WindowUtils.LoadScale then
		WindowUtils.LoadScale(AdvancedBuff.WindowNameEvil)
	end

	if Interface and Interface.LoadBoolean then
		AdvancedBuff.GoodLocked = Interface.LoadBoolean("AdvancedBuffGoodLocked", AdvancedBuff.GoodLocked)
		AdvancedBuff.EvilLocked = Interface.LoadBoolean("AdvancedBuffEvilLocked", AdvancedBuff.EvilLocked)
	end

	WindowSetMovable(AdvancedBuff.WindowNameGood, not AdvancedBuff.GoodLocked)
	WindowSetMovable(AdvancedBuff.WindowNameEvil, not AdvancedBuff.EvilLocked)
	AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameGood, AdvancedBuff.GoodLocked)
	AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameEvil, AdvancedBuff.EvilLocked)

	if Interface and Interface.LoadNumber then
		AdvancedBuff.GoodDirection = tonumber(Interface.LoadNumber("AdvancedBuffGoodDirection", AdvancedBuff.GoodDirection)) or 1
		AdvancedBuff.EvilDirection = tonumber(Interface.LoadNumber("AdvancedBuffEvilDirection", AdvancedBuff.EvilDirection)) or 2
	end
	if AdvancedBuff.GoodDirection ~= 1 and AdvancedBuff.GoodDirection ~= 3 and AdvancedBuff.GoodDirection ~= 5 and AdvancedBuff.GoodDirection ~= 8 then
		AdvancedBuff.GoodDirection = 1
	end
	if AdvancedBuff.EvilDirection ~= 2 and AdvancedBuff.EvilDirection ~= 4 and AdvancedBuff.EvilDirection ~= 6 and AdvancedBuff.EvilDirection ~= 7 then
		AdvancedBuff.EvilDirection = 2
	end

	AdvancedBuff.UpdateDirections()
end

function AdvancedBuff.Shutdown()
	if BuffDebuff and BuffDebuff.SaveStateToSettings and not BuffDebuff.IsShuttingDown then
		pcall(BuffDebuff.SaveStateToSettings)
	end
	if BuffDebuff then
		BuffDebuff.IsShuttingDown = true
	end
	if WindowUtils and WindowUtils.SaveWindowPosition then
		WindowUtils.SaveWindowPosition(AdvancedBuff.WindowNameGood)
		WindowUtils.SaveWindowPosition(AdvancedBuff.WindowNameEvil)
	end
end

function AdvancedBuff.UpdateDirections(isRotating)
	-- GOOD (Green Vine Dockspot)
	local goodWin = AdvancedBuff.WindowNameGood
	if DoesWindowNameExist(goodWin) then
		local goodX, goodY = WindowGetOffsetFromParent(goodWin .. "Context")
		if AdvancedBuff.GoodDirection == 1 then
			DynamicImageSetTexture(goodWin .. "Image", "AdvancedBuffDockspot", 3, 0)
			WindowSetDimensions(goodWin, 106, 71)
			DynamicImageSetTextureDimensions(goodWin .. "Image", 97, 52)
			WindowSetDimensions(goodWin .. "Image", 97, 52)
			WindowClearAnchors(goodWin .. "Image")
			WindowAddAnchor(goodWin .. "Image", "topright", goodWin, "topright", 0, 10)

			WindowClearAnchors(goodWin .. "Context")
			WindowAddAnchor(goodWin .. "Context", "bottomright", goodWin, "bottomright", -3, -11)
			WindowSetTintColor(goodWin .. "Image", 170, 254, 141)

			WindowClearAnchors(goodWin .. "Lock")
			WindowAddAnchor(goodWin .. "Lock", "topleft", goodWin .. "Context", "topright", -5, -5)
		elseif AdvancedBuff.GoodDirection == 3 then
			DynamicImageSetTexture(goodWin .. "Image", "AdvancedBuffDockspot", 107, 1)
			WindowSetDimensions(goodWin, 71, 106)
			DynamicImageSetTextureDimensions(goodWin .. "Image", 52, 97)
			WindowSetDimensions(goodWin .. "Image", 52, 97)
			WindowClearAnchors(goodWin .. "Image")
			WindowAddAnchor(goodWin .. "Image", "bottomleft", goodWin, "bottomleft", 0, 0)

			WindowClearAnchors(goodWin .. "Context")
			WindowAddAnchor(goodWin .. "Context", "bottomleft", goodWin, "bottomleft", 3, -2)
			WindowSetTintColor(goodWin .. "Image", 170, 254, 141)

			WindowClearAnchors(goodWin .. "Lock")
			WindowAddAnchor(goodWin .. "Lock", "topright", goodWin .. "Context", "topleft", 5, -5)
		elseif AdvancedBuff.GoodDirection == 5 then
			DynamicImageSetTexture(goodWin .. "Image", "AdvancedBuffDockspot", 121, 112)
			WindowSetDimensions(goodWin, 106, 71)
			DynamicImageSetTextureDimensions(goodWin .. "Image", 97, 52)
			WindowSetDimensions(goodWin .. "Image", 97, 52)
			WindowClearAnchors(goodWin .. "Image")
			WindowAddAnchor(goodWin .. "Image", "topleft", goodWin, "topleft", 0, 0)

			WindowClearAnchors(goodWin .. "Context")
			WindowAddAnchor(goodWin .. "Context", "topleft", goodWin, "topleft", 2, 3)
			WindowSetTintColor(goodWin .. "Image", 170, 254, 141)

			WindowClearAnchors(goodWin .. "Lock")
			WindowAddAnchor(goodWin .. "Lock", "topright", goodWin .. "Context", "topleft", 5, -5)
		elseif AdvancedBuff.GoodDirection == 8 then
			DynamicImageSetTexture(goodWin .. "Image", "AdvancedBuffDockspot", 55, 121)
			WindowSetDimensions(goodWin, 71, 106)
			DynamicImageSetTextureDimensions(goodWin .. "Image", 52, 97)
			WindowSetDimensions(goodWin .. "Image", 52, 97)
			WindowClearAnchors(goodWin .. "Image")
			WindowAddAnchor(goodWin .. "Image", "topright", goodWin, "topright", 0, 0)

			WindowClearAnchors(goodWin .. "Context")
			WindowAddAnchor(goodWin .. "Context", "topright", goodWin, "topright", -2, 2)
			WindowSetTintColor(goodWin .. "Image", 170, 254, 141)

			WindowClearAnchors(goodWin .. "Lock")
			WindowAddAnchor(goodWin .. "Lock", "topleft", goodWin .. "Context", "topright", -5, -5)
		end

		AdvancedBuff.HandleReAnchorBuffGood(1)
		if isRotating and isRotating == 0 then
			local goodX_new, goodY_new = WindowGetOffsetFromParent(goodWin .. "Context")
			local gx, gy = WindowGetOffsetFromParent(goodWin)
			WindowClearAnchors(goodWin)
			WindowSetOffsetFromParent(goodWin, gx - (goodX_new - goodX), gy - (goodY_new - goodY))
			if WindowUtils and WindowUtils.SaveWindowPosition then
				WindowUtils.SaveWindowPosition(goodWin)
			end
		end
	end

	-- EVIL (Orange-Red Vine Dockspot)
	local evilWin = AdvancedBuff.WindowNameEvil
	if DoesWindowNameExist(evilWin) then
		local evilX, evilY = WindowGetOffsetFromParent(evilWin .. "Context")
		if AdvancedBuff.EvilDirection == 2 then
			DynamicImageSetTexture(evilWin .. "Image", "AdvancedBuffDockspot", 1, 56)
			WindowSetDimensions(evilWin, 106, 71)
			DynamicImageSetTextureDimensions(evilWin .. "Image", 97, 52)
			WindowSetDimensions(evilWin .. "Image", 97, 52)
			WindowClearAnchors(evilWin .. "Image")
			WindowAddAnchor(evilWin .. "Image", "topleft", evilWin, "topleft", 0, 10)

			WindowClearAnchors(evilWin .. "Context")
			WindowAddAnchor(evilWin .. "Context", "bottomleft", evilWin, "bottomleft", 2, -11)
			WindowSetTintColor(evilWin .. "Image", 255, 149, 152)

			WindowClearAnchors(evilWin .. "Lock")
			WindowAddAnchor(evilWin .. "Lock", "topright", evilWin .. "Context", "topleft", 5, -5)
		elseif AdvancedBuff.EvilDirection == 4 then
			DynamicImageSetTexture(evilWin .. "Image", "AdvancedBuffDockspot", 162, 1)
			WindowSetDimensions(evilWin, 71, 106)
			DynamicImageSetTextureDimensions(evilWin .. "Image", 52, 97)
			WindowSetDimensions(evilWin .. "Image", 52, 97)
			WindowClearAnchors(evilWin .. "Image")
			WindowAddAnchor(evilWin .. "Image", "bottomright", evilWin, "bottomright", 0, 0)

			WindowClearAnchors(evilWin .. "Context")
			WindowAddAnchor(evilWin .. "Context", "bottomright", evilWin, "bottomright", -3, -2)
			WindowSetTintColor(evilWin .. "Image", 255, 149, 152)

			WindowClearAnchors(evilWin .. "Lock")
			WindowAddAnchor(evilWin .. "Lock", "topleft", evilWin .. "Context", "topright", -5, -5)
		elseif AdvancedBuff.EvilDirection == 6 then
			DynamicImageSetTexture(evilWin .. "Image", "AdvancedBuffDockspot", 116, 166)
			WindowSetDimensions(evilWin, 106, 71)
			DynamicImageSetTextureDimensions(evilWin .. "Image", 97, 52)
			WindowSetDimensions(evilWin .. "Image", 97, 52)
			WindowClearAnchors(evilWin .. "Image")
			WindowAddAnchor(evilWin .. "Image", "topright", evilWin, "topright", 0, 0)

			WindowClearAnchors(evilWin .. "Context")
			WindowAddAnchor(evilWin .. "Context", "topright", evilWin, "topright", -2, 3)
			WindowSetTintColor(evilWin .. "Image", 255, 149, 152)

			WindowClearAnchors(evilWin .. "Lock")
			WindowAddAnchor(evilWin .. "Lock", "topleft", evilWin .. "Context", "topright", -5, -5)
		elseif AdvancedBuff.EvilDirection == 7 then
			DynamicImageSetTexture(evilWin .. "Image", "AdvancedBuffDockspot", 0, 121)
			WindowSetDimensions(evilWin, 71, 106)
			DynamicImageSetTextureDimensions(evilWin .. "Image", 52, 97)
			WindowSetDimensions(evilWin .. "Image", 52, 97)
			WindowClearAnchors(evilWin .. "Image")
			WindowAddAnchor(evilWin .. "Image", "topleft", evilWin, "topleft", 0, 0)

			WindowClearAnchors(evilWin .. "Context")
			WindowAddAnchor(evilWin .. "Context", "topleft", evilWin, "topleft", 3, 3)
			WindowSetTintColor(evilWin .. "Image", 255, 149, 152)

			WindowClearAnchors(evilWin .. "Lock")
			WindowAddAnchor(evilWin .. "Lock", "topright", evilWin .. "Context", "topleft", 5, -5)
		end

		AdvancedBuff.HandleReAnchorBuffEvil(1)
		if isRotating and isRotating == 1 then
			local evilX_new, evilY_new = WindowGetOffsetFromParent(evilWin .. "Context")
			local gx, gy = WindowGetOffsetFromParent(evilWin)
			WindowClearAnchors(evilWin)
			WindowSetOffsetFromParent(evilWin, gx - (evilX_new - evilX), gy - (evilY_new - evilY))
			if WindowUtils and WindowUtils.SaveWindowPosition then
				WindowUtils.SaveWindowPosition(evilWin)
			end
		end
	end
end

function AdvancedBuff.RotateGood()
	if AdvancedBuff.GoodDirection == 1 then
		AdvancedBuff.GoodDirection = 3
	elseif AdvancedBuff.GoodDirection == 3 then
		AdvancedBuff.GoodDirection = 5
	elseif AdvancedBuff.GoodDirection == 5 then
		AdvancedBuff.GoodDirection = 8
	else
		AdvancedBuff.GoodDirection = 1
	end
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("AdvancedBuffGoodDirection", AdvancedBuff.GoodDirection)
	end
	AdvancedBuff.UpdateDirections(0)
end

function AdvancedBuff.RotateEvil()
	if AdvancedBuff.EvilDirection == 2 then
		AdvancedBuff.EvilDirection = 7
	elseif AdvancedBuff.EvilDirection == 7 then
		AdvancedBuff.EvilDirection = 6
	elseif AdvancedBuff.EvilDirection == 6 then
		AdvancedBuff.EvilDirection = 4
	else
		AdvancedBuff.EvilDirection = 2
	end
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("AdvancedBuffEvilDirection", AdvancedBuff.EvilDirection)
	end
	AdvancedBuff.UpdateDirections(1)
end

function AdvancedBuff.Rotate()
	local windowname = (WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog())
		or (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
	if string.find(windowname, "Good") then
		AdvancedBuff.RotateGood()
	else
		AdvancedBuff.RotateEvil()
	end
end

function AdvancedBuff.LockTooltip()
	if not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
	local windowname = (WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog()) or ""
	local isLocked = string.find(windowname, "Good") and AdvancedBuff.GoodLocked or AdvancedBuff.EvilLocked
	local tid = isLocked and 1111696 or 1111697
	Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(tid))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function AdvancedBuff.LockMe()
	local windowname = (WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog()) or ""
	if string.find(windowname, "Good") then
		AdvancedBuff.GoodLocked = not AdvancedBuff.GoodLocked
		if Interface and Interface.SaveBoolean then
			Interface.SaveBoolean("AdvancedBuffGoodLocked", AdvancedBuff.GoodLocked)
		end
		WindowSetMovable(AdvancedBuff.WindowNameGood, not AdvancedBuff.GoodLocked)
		AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameGood, AdvancedBuff.GoodLocked)
	else
		AdvancedBuff.EvilLocked = not AdvancedBuff.EvilLocked
		if Interface and Interface.SaveBoolean then
			Interface.SaveBoolean("AdvancedBuffEvilLocked", AdvancedBuff.EvilLocked)
		end
		WindowSetMovable(AdvancedBuff.WindowNameEvil, not AdvancedBuff.EvilLocked)
		AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameEvil, AdvancedBuff.EvilLocked)
	end
end

function AdvancedBuff.ContextToolsTooltip()
	if not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
	Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(1151586))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function AdvancedBuff.OnLButtonDown()
	local activeName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if activeName == AdvancedBuff.WindowNameGood then
		WindowSetMoving(AdvancedBuff.WindowNameGood, not AdvancedBuff.GoodLocked)
	elseif activeName == AdvancedBuff.WindowNameEvil then
		WindowSetMoving(AdvancedBuff.WindowNameEvil, not AdvancedBuff.EvilLocked)
	end
end

function AdvancedBuff.OnRButtonUp()
	local windowname = (WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog())
		or (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
	local isGood = (string.find(windowname, "Good") ~= nil)
	AdvancedBuff.OpenContextMenu(isGood)
end

function AdvancedBuff.OpenContextMenu(isGood, clickedBuffId)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()
	local W = (Artemis and Artemis.W) or StringToWString
	local targetWin = isGood and AdvancedBuff.WindowNameGood or AdvancedBuff.WindowNameEvil
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local curScale = (DoesWindowNameExist(targetWin) and WindowGetScale(targetWin)) or baseScale
	local curPct = math.floor((curScale / baseScale) * 100 + 0.5)

	if isGood then
		local curDir = AdvancedBuff.GoodDirection
		local dirSub = {
			{ str = W(((curDir == 1) and "★ " or "    ") .. "左方向へ伸ばす (←)"), flags = 0, returnCode = 4511, param = 1 },
			{ str = W(((curDir == 3) and "★ " or "    ") .. "上方向へ伸ばす (↑)"), flags = 0, returnCode = 4513, param = 3 },
			{ str = W(((curDir == 5) and "★ " or "    ") .. "右方向へ伸ばす (→)"), flags = 0, returnCode = 4515, param = 5 },
			{ str = W(((curDir == 8) and "★ " or "    ") .. "下方向へ伸ばす (↓)"), flags = 0, returnCode = 4518, param = 8 },
		}
		ContextMenu.CreateLuaContextMenuItemWithString(W("バフ枠の向き (上下左右に回転)"), 0, 0, "null", false, dirSub)
	else
		local curDir = AdvancedBuff.EvilDirection
		local dirSub = {
			{ str = W(((curDir == 2) and "★ " or "    ") .. "右方向へ伸ばす (→)"), flags = 0, returnCode = 4522, param = 2 },
			{ str = W(((curDir == 7) and "★ " or "    ") .. "下方向へ伸ばす (↓)"), flags = 0, returnCode = 4527, param = 7 },
			{ str = W(((curDir == 6) and "★ " or "    ") .. "左方向へ伸ばす (←)"), flags = 0, returnCode = 4526, param = 6 },
			{ str = W(((curDir == 4) and "★ " or "    ") .. "上方向へ伸ばす (↑)"), flags = 0, returnCode = 4524, param = 4 },
		}
		ContextMenu.CreateLuaContextMenuItemWithString(W("デバフ枠の向き (上下左右に回転)"), 0, 0, "null", false, dirSub)
	end

	local scaleSub = {}
	for i = 1, #CombatHUD.SCALE_PRESETS do
		local pct = CombatHUD.SCALE_PRESETS[i]
		local prefix = (math.abs(pct - curPct) <= 4) and "★ " or "    "
		table.insert(scaleSub, {
			str = W(prefix .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = (isGood and 4600 or 4700) + pct,
			param = pct,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((isGood and "バフ枠" or "デバフ枠") .. " 表示倍率 (" .. tostring(curPct) .. "%)"),
		0, 0, "null", false, scaleSub
	)

	if clickedBuffId and tonumber(clickedBuffId) and tonumber(clickedBuffId) > 0 then
		ContextMenu.CreateLuaContextMenuItemWithString(W("このアイコン表示を消去"), 0, 4801, tonumber(clickedBuffId), false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("全バフ・デバフ表示をリセット"), 0, 4802, 0, false)

	ContextMenu.ActivateLuaContextMenu(function(returnCode, param)
		local code = tonumber(returnCode) or 0
		if code == 4511 or code == 4513 or code == 4515 or code == 4518 then
			AdvancedBuff.GoodDirection = tonumber(param) or 1
			if Interface and Interface.SaveNumber then
				Interface.SaveNumber("AdvancedBuffGoodDirection", AdvancedBuff.GoodDirection)
			end
			AdvancedBuff.UpdateDirections(0)
		elseif code == 4522 or code == 4527 or code == 4526 or code == 4524 then
			AdvancedBuff.EvilDirection = tonumber(param) or 2
			if Interface and Interface.SaveNumber then
				Interface.SaveNumber("AdvancedBuffEvilDirection", AdvancedBuff.EvilDirection)
			end
			AdvancedBuff.UpdateDirections(1)
		elseif code > 4600 and code <= 4700 then
			local pct = code - 4600
			local bScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
			if DoesWindowNameExist(AdvancedBuff.WindowNameGood) then
				WindowSetScale(AdvancedBuff.WindowNameGood, bScale * (pct / 100.0))
				if WindowUtils and WindowUtils.SaveScale then
					WindowUtils.SaveScale(AdvancedBuff.WindowNameGood)
				end
			end
			BuffDebuff.UpdateTimer(0)
		elseif code > 4700 and code <= 4800 then
			local pct = code - 4700
			local bScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
			if DoesWindowNameExist(AdvancedBuff.WindowNameEvil) then
				WindowSetScale(AdvancedBuff.WindowNameEvil, bScale * (pct / 100.0))
				if WindowUtils and WindowUtils.SaveScale then
					WindowUtils.SaveScale(AdvancedBuff.WindowNameEvil)
				end
			end
			BuffDebuff.UpdateTimer(0)
		elseif code == 4801 and tonumber(param) then
			BuffDebuff.HandleBuffRemoved(tonumber(param))
		elseif code == 4802 then
			BuffDebuff.ClearAllBuffs()
		end
	end)
end

function AdvancedBuff.AnchorTimerInsideIcon(iconName)
	local lbl = iconName .. "TimerLabel"
	if not DoesWindowNameExist(lbl) then return end
	WindowClearAnchors(lbl)
	WindowSetDimensions(lbl, 38, 13)
	WindowAddAnchor(lbl, "bottom", iconName, "bottom", 0, 0)
	LabelSetTextAlign(lbl, "center")
end

function AdvancedBuff.HandleReAnchorBuffGood(position)
	position = tonumber(position) or 1
	local endIcons = #AdvancedBuff.TableOrderGood
	if endIcons <= 0 then return end

	if AdvancedBuff.GoodDirection == 1 then
		for i = position, endIcons do
			local buffId = AdvancedBuff.TableOrderGood[i]
			local iconName = "BuffDebuffIcon" .. tostring(buffId)
			if DoesWindowNameExist(iconName) then
				WindowClearAnchors(iconName)
				AdvancedBuff.ReverseOrderGood[buffId] = i
				if i == 1 then
					WindowAddAnchor(iconName, "topright", AdvancedBuff.WindowNameGood, "topright", -20, 5)
				else
					WindowAddAnchor(iconName, "topleft", "BuffDebuffIcon" .. tostring(AdvancedBuff.TableOrderGood[i - 1]), "topright", -5, 0)
				end
				AdvancedBuff.AnchorTimerInsideIcon(iconName)
			end
		end
		AdvancedBuff.PrevIconsGood = endIcons
	elseif AdvancedBuff.GoodDirection == 3 then
		for i = position, endIcons do
			local buffId = AdvancedBuff.TableOrderGood[i]
			local iconName = "BuffDebuffIcon" .. tostring(buffId)
			if DoesWindowNameExist(iconName) then
				WindowClearAnchors(iconName)
				AdvancedBuff.ReverseOrderGood[buffId] = i
				if i == 1 then
					WindowAddAnchor(iconName, "bottomleft", AdvancedBuff.WindowNameGood, "bottomleft", 18, -18)
				else
					WindowAddAnchor(iconName, "topleft", "BuffDebuffIcon" .. tostring(AdvancedBuff.TableOrderGood[i - 1]), "bottomleft", 0, -5)
				end
				AdvancedBuff.AnchorTimerInsideIcon(iconName)
			end
		end
		AdvancedBuff.PrevIconsGood = endIcons
	elseif AdvancedBuff.GoodDirection == 5 then
		for i = position, endIcons do
			local buffId = AdvancedBuff.TableOrderGood[i]
			local iconName = "BuffDebuffIcon" .. tostring(buffId)
			if DoesWindowNameExist(iconName) then
				WindowClearAnchors(iconName)
				AdvancedBuff.ReverseOrderGood[buffId] = i
				if i == 1 then
					WindowAddAnchor(iconName, "topleft", AdvancedBuff.WindowNameGood, "topleft", 20, 20)
				else
					WindowAddAnchor(iconName, "topright", "BuffDebuffIcon" .. tostring(AdvancedBuff.TableOrderGood[i - 1]), "topleft", 5, 0)
				end
				AdvancedBuff.AnchorTimerInsideIcon(iconName)
			end
		end
		AdvancedBuff.PrevIconsGood = endIcons
	elseif AdvancedBuff.GoodDirection == 8 then
		for i = position, endIcons do
			local buffId = AdvancedBuff.TableOrderGood[i]
			local iconName = "BuffDebuffIcon" .. tostring(buffId)
			if DoesWindowNameExist(iconName) then
				WindowClearAnchors(iconName)
				AdvancedBuff.ReverseOrderGood[buffId] = i
				if i == 1 then
					WindowAddAnchor(iconName, "topright", AdvancedBuff.WindowNameGood, "topright", -20, 20)
				else
					WindowAddAnchor(iconName, "bottomleft", "BuffDebuffIcon" .. tostring(AdvancedBuff.TableOrderGood[i - 1]), "topleft", 0, 5)
				end
				AdvancedBuff.AnchorTimerInsideIcon(iconName)
			end
		end
		AdvancedBuff.PrevIconsGood = endIcons
	end
end

function AdvancedBuff.HandleReAnchorBuffEvil(position)
	position = tonumber(position) or 1
	local endIcons = #AdvancedBuff.TableOrderEvil
	if endIcons <= 0 then return end

	if AdvancedBuff.EvilDirection == 2 then
		for i = position, endIcons do
			local buffId = AdvancedBuff.TableOrderEvil[i]
			local iconName = "BuffDebuffIcon" .. tostring(buffId)
			if DoesWindowNameExist(iconName) then
				WindowClearAnchors(iconName)
				AdvancedBuff.ReverseOrderEvil[buffId] = i
				if i == 1 then
					WindowAddAnchor(iconName, "topleft", AdvancedBuff.WindowNameEvil, "topleft", 20, 5)
				else
					WindowAddAnchor(iconName, "topright", "BuffDebuffIcon" .. tostring(AdvancedBuff.TableOrderEvil[i - 1]), "topleft", 5, 0)
				end
				AdvancedBuff.AnchorTimerInsideIcon(iconName)
			end
		end
		AdvancedBuff.PrevIconsEvil = endIcons
	elseif AdvancedBuff.EvilDirection == 4 then
		for i = position, endIcons do
			local buffId = AdvancedBuff.TableOrderEvil[i]
			local iconName = "BuffDebuffIcon" .. tostring(buffId)
			if DoesWindowNameExist(iconName) then
				WindowClearAnchors(iconName)
				AdvancedBuff.ReverseOrderEvil[buffId] = i
				if i == 1 then
					WindowAddAnchor(iconName, "bottomright", AdvancedBuff.WindowNameEvil, "bottomright", -18, -18)
				else
					WindowAddAnchor(iconName, "topleft", "BuffDebuffIcon" .. tostring(AdvancedBuff.TableOrderEvil[i - 1]), "bottomleft", 0, -5)
				end
				AdvancedBuff.AnchorTimerInsideIcon(iconName)
			end
		end
		AdvancedBuff.PrevIconsEvil = endIcons
	elseif AdvancedBuff.EvilDirection == 6 then
		for i = position, endIcons do
			local buffId = AdvancedBuff.TableOrderEvil[i]
			local iconName = "BuffDebuffIcon" .. tostring(buffId)
			if DoesWindowNameExist(iconName) then
				WindowClearAnchors(iconName)
				AdvancedBuff.ReverseOrderEvil[buffId] = i
				if i == 1 then
					WindowAddAnchor(iconName, "topright", AdvancedBuff.WindowNameEvil, "topright", -20, 20)
				else
					WindowAddAnchor(iconName, "topleft", "BuffDebuffIcon" .. tostring(AdvancedBuff.TableOrderEvil[i - 1]), "topright", -5, 0)
				end
				AdvancedBuff.AnchorTimerInsideIcon(iconName)
			end
		end
		AdvancedBuff.PrevIconsEvil = endIcons
	elseif AdvancedBuff.EvilDirection == 7 then
		for i = position, endIcons do
			local buffId = AdvancedBuff.TableOrderEvil[i]
			local iconName = "BuffDebuffIcon" .. tostring(buffId)
			if DoesWindowNameExist(iconName) then
				WindowClearAnchors(iconName)
				AdvancedBuff.ReverseOrderEvil[buffId] = i
				if i == 1 then
					WindowAddAnchor(iconName, "topright", AdvancedBuff.WindowNameEvil, "topright", -12, 18)
				else
					WindowAddAnchor(iconName, "bottomleft", "BuffDebuffIcon" .. tostring(AdvancedBuff.TableOrderEvil[i - 1]), "topleft", 0, 5)
				end
				AdvancedBuff.AnchorTimerInsideIcon(iconName)
			end
		end
		AdvancedBuff.PrevIconsEvil = endIcons
	end
end

----------------------------------------------------------------
-- BuffDebuff (Original Icon & Timer Logic)
----------------------------------------------------------------
BuffDebuff = BuffDebuff or {}
BuffDebuff.BuffData = {}
BuffDebuff.Timers = {}
BuffDebuff.MaxTimers = {}
BuffDebuff.BuffWindowId = {}
BuffDebuff.TableOrder = {}
BuffDebuff.ReverseOrder = {}
BuffDebuff.MaxLength = 6
BuffDebuff.Gap = 2
BuffDebuff.DeltaTime = 0
BuffDebuff.TID = { timeleft = 1075611 }
BuffDebuff.IconSize = 38
BuffDebuff.ActiveBuffs = {}
BuffDebuff.Fade = {}
BuffDebuff.FadeRaising = {}
BuffDebuff.ServerIdToIconId = {}

-- Updates the analog clock / pie-wedge radial overlay inside the buff icon
function BuffDebuff.UpdateRadialWedge(iconName, buffId, rem, isGood)
	local radWin = iconName .. "Radial"
	if not DoesWindowNameExist(radWin) then return end

	local bData = BuffDebuff.BuffData[buffId]
	local maxT  = tonumber(BuffDebuff.MaxTimers[buffId]) or 0
	if not bData or not bData.HasTimer or rem <= 0 or maxT <= 0 then
		WindowSetShowing(radWin, false)
		return
	end

	local ratio = rem / maxT
	if ratio < 0 then ratio = 0 end
	if ratio > 1 then ratio = 1 end

	-- 60-frame 1:1 38x38 analog clock atlas (10 cols x 6 rows, 48x48 stride)
	-- Frame 0 = 100% remaining, Frame 59 = ~1.6% remaining
	local frameIdx = math.floor((1.0 - ratio) * 59 + 0.5)
	if frameIdx < 0 then frameIdx = 0 end
	if frameIdx > 59 then frameIdx = 59 end

	local col = frameIdx % 10
	local row = math.floor(frameIdx / 10)
	local tx  = col * 48
	local ty  = row * 48

	WindowSetShowing(radWin, true)
	WindowSetDimensions(radWin, 38, 38)
	DynamicImageSetTextureDimensions(radWin, 38, 38)
	DynamicImageSetTexture(radWin, "buff_clock_atlas", tx, ty)
	DynamicImageSetTextureScale(radWin, 1.0)
	if rem <= 10 then
		WindowSetTintColor(radWin, 255, 165, 150)
	else
		WindowSetTintColor(radWin, 255, 255, 255)
	end
	WindowSetAlpha(radWin, 0.96)
end

BuffDebuff.Good = {
	[1005] = true, [1010] = true, [1011] = true, [1014] = true, [1020] = true,
	[1021] = true, [1024] = true, [1025] = true, [1026] = true, [1028] = true,
	[1029] = true, [1030] = true, [1031] = true, [1034] = true, [1035] = true,
	[1036] = true, [1045] = true, [1046] = true, [1047] = true, [1048] = true,
	[1050] = true, [1052] = true, [1055] = true, [1056] = true, [1057] = true,
	[1058] = true, [1061] = true, [1062] = true, [1065] = true, [1066] = true,
	[1067] = true, [1069] = true, [1070] = true, [1073] = true, [1074] = true,
	[1075] = true, [1078] = true, [1079] = true, [1082] = true, [1083] = true,
	[1085] = true, [1086] = true, [1087] = true, [1088] = true, [1089] = true,
	[1124] = true, [1090] = true, [1091] = true, [1092] = true, [1093] = true,
	[1094] = true, [1095] = true, [1096] = true, [1097] = true, [1098] = true,
	[1099] = true, [1100] = true, [1101] = true, [1102] = true, [1103] = true,
	[1104] = true, [1126] = true, [1128] = true, [1129] = true, [1130] = true,
	[1132] = true, [1133] = true, [1135] = true, [1136] = true, [1138] = true,
	[1140] = true, [1141] = true, [1142] = true, [1143] = true, [1145] = true,
	[1146] = true, [1147] = true, [1148] = true, [1149] = true, [1150] = true,
	[1151] = true, [1152] = true, [1153] = true, [1154] = true, [1156] = true,
	[1157] = true, [1158] = true, [1159] = true, [1160] = true, [1162] = true,
	[1163] = true, [1166] = true, [1167] = true, [1169] = true, [1170] = true,
	[1171] = true, [1172] = true, [1173] = true, [1174] = true, [1175] = true,
	[1179] = true, [1180] = true, [1181] = true, [1182] = true, [1183] = true,
	[1184] = true, [1186] = true, [1187] = true, [1188] = true, [1190] = true,
	[1191] = true, [1192] = true, [1196] = true, [1199] = true, [1200] = true,
	[1201] = true,
}

BuffDebuff.Neutral = {
	[1012] = true, [1013] = true, [1032] = true, [1033] = true, [1054] = true,
	[1068] = true, [1008] = true,
}

function BuffDebuff.BuildIconLookup()
	BuffDebuff.ServerIdToIconId = {}
	if not WindowData or not WindowData.BuffDataCSV then return end
	for i = 1, #WindowData.BuffDataCSV do
		local row = WindowData.BuffDataCSV[i]
		if row and row.ServerId and row.IconId then
			local sid = tonumber(row.ServerId)
			local iid = tonumber(row.IconId)
			if sid and iid then
				BuffDebuff.ServerIdToIconId[sid] = iid
			end
		end
	end
end

function BuffDebuff.SaveStateToSettings()
	if BuffDebuff.IsShuttingDown or BuffDebuff.IsRestoring then return end
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.SaveNumber then return end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId > 0 then
		DS.SaveNumber("Artemis_Buff_PlayerId", playerId)
	end

	local prevCount = tonumber(DS.LoadNumber("Artemis_Buff_Count", 0)) or 0
	local count = 0
	local savedList = {}

	for i = 1, #BuffDebuff.TableOrder do
		local buffId = tonumber(BuffDebuff.TableOrder[i]) or 0
		local bData  = buffId > 0 and BuffDebuff.BuffData[buffId]
		if bData and BuffDebuff.BuffWindowId[buffId] == true then
			local hasT = (bData.HasTimer == true)
			local rem  = math.floor(tonumber(BuffDebuff.Timers[buffId]) or 0)
			local maxT = math.floor(tonumber(BuffDebuff.MaxTimers[buffId]) or rem)
			if not hasT or rem > 0 then
				count = count + 1
				local iconId = tonumber(BuffDebuff.ServerIdToIconId[buffId]) or -1
				DS.SaveNumber("Artemis_Buff_Id_" .. count, buffId)
				DS.SaveNumber("Artemis_Buff_Icon_" .. count, iconId)
				DS.SaveNumber("Artemis_Buff_HasT_" .. count, hasT and 1 or 0)
				DS.SaveNumber("Artemis_Buff_Rem_" .. count, hasT and rem or 0)
				DS.SaveNumber("Artemis_Buff_Max_" .. count, hasT and maxT or 0)
				DS.SaveNumber("Artemis_Buff_Good_" .. count, bData.good and 1 or 0)

				local nameW = L""
				for n = 1, (tonumber(bData.NameVectorSize) or 0) do
					if bData.NameWStringVector and bData.NameWStringVector[n] then
						nameW = nameW .. bData.NameWStringVector[n]
					end
				end
				local tipW = L""
				for t = 1, (tonumber(bData.ToolTipVectorSize) or 0) do
					if bData.ToolTipWStringVector and bData.ToolTipWStringVector[t] then
						tipW = tipW .. bData.ToolTipWStringVector[t]
					end
				end
				if DS.SaveWString then
					DS.SaveWString("Artemis_Buff_Name_" .. count, nameW)
					DS.SaveWString("Artemis_Buff_Tip_" .. count, tipW)
				end

				savedList[count] = {
					id     = buffId,
					iconId = iconId,
					hasT   = hasT and 1 or 0,
					rem    = hasT and rem or 0,
					max    = hasT and maxT or 0,
					good   = bData.good and 1 or 0,
				}
			end
		end
	end

	DS.SaveNumber("Artemis_Buff_Count", count)

	-- Clean up any leftover higher indices
	for idx = count + 1, prevCount do
		if DS.DeleteSetting then
			DS.DeleteSetting("Artemis_Buff_Id_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Icon_" .. idx)
			DS.DeleteSetting("Artemis_Buff_HasT_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Rem_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Max_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Good_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Name_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Tip_" .. idx)
		end
	end

	-- Mirror into ChatWindow.Settings (SavedVariables.lua written on every ReloadUI)
	if ChatWindow and type(ChatWindow.Settings) == "table" then
		ChatWindow.Settings.ArtemisBuffs = {
			playerId = playerId,
			count    = count,
			list     = savedList,
		}
	end
end

function BuffDebuff.ClearSavedState()
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.SaveNumber then return end
	local prevCount = tonumber(DS.LoadNumber("Artemis_Buff_Count", 0)) or 0
	DS.SaveNumber("Artemis_Buff_Count", 0)
	if DS.DeleteSetting then
		DS.DeleteSetting("Artemis_BuffSnapshot")
		for idx = 1, math.max(prevCount, 16) do
			DS.DeleteSetting("Artemis_Buff_Id_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Icon_" .. idx)
			DS.DeleteSetting("Artemis_Buff_HasT_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Rem_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Max_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Good_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Name_" .. idx)
			DS.DeleteSetting("Artemis_Buff_Tip_" .. idx)
		end
	end
	if ChatWindow and type(ChatWindow.Settings) == "table" then
		ChatWindow.Settings.ArtemisBuffs = nil
	end
end

function BuffDebuff.ClearAllBuffs()
	BuffDebuff.IsShuttingDown = true
	for i = #BuffDebuff.TableOrder, 1, -1 do
		local bid = BuffDebuff.TableOrder[i]
		if bid then
			BuffDebuff.HandleBuffRemoved(bid)
		end
	end
	BuffDebuff.IsShuttingDown = false
	BuffDebuff.ClearSavedState()
end

function BuffDebuff.RestoreStateFromSettings()
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.LoadNumber then return end

	local count = tonumber(DS.LoadNumber("Artemis_Buff_Count", 0)) or 0
	local savedPlayerId = tonumber(DS.LoadNumber("Artemis_Buff_PlayerId", 0)) or 0
	local fallbackList = nil

	if count <= 0 and ChatWindow and type(ChatWindow.Settings) == "table" and type(ChatWindow.Settings.ArtemisBuffs) == "table" then
		local ab = ChatWindow.Settings.ArtemisBuffs
		if (tonumber(ab.count) or 0) > 0 and type(ab.list) == "table" then
			count = tonumber(ab.count) or 0
			savedPlayerId = tonumber(ab.playerId) or savedPlayerId
			fallbackList = ab.list
		end
	end

	if count <= 0 then return end

	local curPlayerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if savedPlayerId > 0 and curPlayerId > 0 and savedPlayerId ~= curPlayerId then
		BuffDebuff.ClearSavedState()
		return
	end

	BuffDebuff.IsRestoring = true
	local restoredAny = false
	for idx = 1, count do
		local fb = fallbackList and fallbackList[idx]
		local buffId = (fb and tonumber(fb.id)) or tonumber(DS.LoadNumber("Artemis_Buff_Id_" .. idx, 0)) or 0
		local iconName = "BuffDebuffIcon" .. tostring(buffId)
		if buffId > 0 and (BuffDebuff.BuffWindowId[buffId] ~= true or not DoesWindowNameExist(iconName)) then
			local savedIcon = (fb and tonumber(fb.iconId)) or tonumber(DS.LoadNumber("Artemis_Buff_Icon_" .. idx, -1)) or -1
			local hasTimer  = ((fb and tonumber(fb.hasT)) or tonumber(DS.LoadNumber("Artemis_Buff_HasT_" .. idx, 0))) == 1
			local remSec    = (fb and tonumber(fb.rem)) or tonumber(DS.LoadNumber("Artemis_Buff_Rem_" .. idx, 0)) or 0
			local maxSec    = (fb and tonumber(fb.max)) or tonumber(DS.LoadNumber("Artemis_Buff_Max_" .. idx, remSec)) or remSec
			local isGood    = (((fb and tonumber(fb.good)) or tonumber(DS.LoadNumber("Artemis_Buff_Good_" .. idx, 1))) == 1) or (BuffDebuff.Good[buffId] == true) or (BuffDebuff.Neutral[buffId] == true)

			if not hasTimer or remSec > 0 then
				if savedIcon and savedIcon > 0 then
					BuffDebuff.ServerIdToIconId[buffId] = savedIcon
				end
				local textureId = BuffDebuff.ServerIdToIconId[buffId] or -1
				if textureId == -1 and CSVUtilities and CSVUtilities.getRowIdWithColumnValue and WindowData.BuffDataCSV then
					local rowServerNum = CSVUtilities.getRowIdWithColumnValue(WindowData.BuffDataCSV, "ServerId", buffId)
					if rowServerNum and WindowData.BuffDataCSV[rowServerNum] and WindowData.BuffDataCSV[rowServerNum].IconId then
						textureId = tonumber(WindowData.BuffDataCSV[rowServerNum].IconId) or -1
						if textureId > 0 then
							BuffDebuff.ServerIdToIconId[buffId] = textureId
						end
					end
				end
				if textureId and textureId ~= -1 then
					local nameW = (DS.LoadWString and DS.LoadWString("Artemis_Buff_Name_" .. idx, L"")) or L""
					local tipW  = (DS.LoadWString and DS.LoadWString("Artemis_Buff_Tip_" .. idx, L"")) or L""
					BuffDebuff.BuffData[buffId] = {
						abilityId           = buffId,
						TimerSeconds        = remSec,
						HasTimer            = hasTimer,
						NameVectorSize      = (nameW ~= L"") and 1 or 0,
						ToolTipVectorSize   = (tipW ~= L"") and 1 or 0,
						IsBeingRemoved      = false,
						NameWStringVector    = (nameW ~= L"") and { [1] = nameW } or {},
						ToolTipWStringVector = (tipW ~= L"") and { [1] = tipW } or {},
						good                = isGood,
					}
					if hasTimer and maxSec > 0 then
						BuffDebuff.MaxTimers[buffId] = maxSec
					end
					BuffDebuff.CreateNewBuff(buffId, true)
					restoredAny = true
				end
			end
		end
	end
	BuffDebuff.IsRestoring = false
	if restoredAny then
		AdvancedBuff.HandleReAnchorBuffGood(1)
		AdvancedBuff.HandleReAnchorBuffEvil(1)
		BuffDebuff.UpdateTimer(0)
		BuffDebuff.SaveStateToSettings()
	end
end

function BuffDebuff.Initialize()
	BuffDebuff.IsShuttingDown = false
	BuffDebuff.IsRestoring    = false
	BuffDebuff.RestoredOnTick = false
	pcall(UOBuildTableFromCSV, "Data/GameData/buffdata.csv", "BuffDataCSV")
	BuffDebuff.BuildIconLookup()

	if not DoesWindowNameExist("BuffDebuff") then
		pcall(CreateWindow, "BuffDebuff", false)
	end

	AdvancedBuff.Initialize()

	if WindowData and WindowData.BuffDebuff and WindowData.BuffDebuff.Type then
		pcall(RegisterWindowData, WindowData.BuffDebuff.Type, 0)
		WindowRegisterEventHandler("BuffDebuff", WindowData.BuffDebuff.Event, "BuffDebuff.ShouldCreateNewBuff")
	end

	-- Restore any active buffs/transformations across UI /reload
	BuffDebuff.RestoreStateFromSettings()
end

function BuffDebuff.retrieveBuffData(buffData)
	if not buffData or not WindowData or not WindowData.BuffDebuff or not WindowData.BuffDebuffSystem then
		return false
	end
	local buffId = tonumber(WindowData.BuffDebuffSystem.CurrentBuffId) or 0
	if buffId == 0 then
		return false
	end

	buffData.abilityId = buffId
	buffData.TimerSeconds = tonumber(WindowData.BuffDebuff.TimerSeconds) or 0
	buffData.HasTimer = (WindowData.BuffDebuff.HasTimer == true)
	buffData.NameVectorSize = tonumber(WindowData.BuffDebuff.NameVectorSize) or 0
	buffData.ToolTipVectorSize = tonumber(WindowData.BuffDebuff.ToolTipVectorSize) or 0
	buffData.IsBeingRemoved = (WindowData.BuffDebuff.IsBeingRemoved == true)
	buffData.NameWStringVector = WindowData.BuffDebuff.NameWStringVector or {}
	buffData.ToolTipWStringVector = WindowData.BuffDebuff.ToolTipWStringVector or {}

	if BuffDebuff.Good[buffId] or BuffDebuff.Neutral[buffId] then
		buffData.good = true
	else
		buffData.good = false
	end
	return true
end

function BuffDebuff.ShouldCreateNewBuff()
	if not WindowData or not WindowData.BuffDebuffSystem then return end
	local buffId = tonumber(WindowData.BuffDebuffSystem.CurrentBuffId) or 0
	if buffId <= 0 then return end

	if WindowData.BuffDebuff.IsBeingRemoved == false and CenterScreenText and CenterScreenText.SendCenterScreenTexture then
		if buffId == 1002 then CenterScreenText.SendCenterScreenTexture("disarmed") end
		if buffId == 1107 then CenterScreenText.SendCenterScreenTexture("webbed") end
		if buffId == 1108 then CenterScreenText.SendCenterScreenTexture("stoned") end
		if buffId == 1110 or buffId == 1111 or buffId == 1122 then CenterScreenText.SendCenterScreenTexture("slowed") end
		if buffId == 1109 then CenterScreenText.SendCenterScreenTexture("panic") end
	end

	local buffData = {}
	if not BuffDebuff.retrieveBuffData(buffData) then
		return
	end
	BuffDebuff.BuffData[buffId] = buffData

	if WindowData.BuffDebuff.IsBeingRemoved == true then
		if BuffDebuff.BuffWindowId[buffId] == true then
			if buffId == 1043 then -- Curse removes Clumsy/Feeblemind/Weaken
				if BuffDebuff.ReverseOrder[1040] ~= nil then BuffDebuff.HandleBuffRemoved(1040) end
				if BuffDebuff.ReverseOrder[1041] ~= nil then BuffDebuff.HandleBuffRemoved(1041) end
				if BuffDebuff.ReverseOrder[1042] ~= nil then BuffDebuff.HandleBuffRemoved(1042) end
			end
			BuffDebuff.HandleBuffRemoved(buffId)
		end
	else
		local textureId = BuffDebuff.ServerIdToIconId[buffId] or -1
		if textureId == -1 and CSVUtilities and CSVUtilities.getRowIdWithColumnValue and WindowData.BuffDataCSV then
			local rowServerNum = CSVUtilities.getRowIdWithColumnValue(WindowData.BuffDataCSV, "ServerId", buffId)
			if rowServerNum and WindowData.BuffDataCSV[rowServerNum] and WindowData.BuffDataCSV[rowServerNum].IconId then
				textureId = tonumber(WindowData.BuffDataCSV[rowServerNum].IconId) or -1
				if textureId > 0 then
					BuffDebuff.ServerIdToIconId[buffId] = textureId
				end
			end
		end
		if textureId and textureId ~= -1 then
			BuffDebuff.CreateNewBuff()
		else
			BuffDebuff.BuffData[buffId] = nil
		end
	end
end

function BuffDebuff.CreateNewBuff(targetBuffId, isRestore)
	local buffId = tonumber(targetBuffId) or (WindowData and WindowData.BuffDebuffSystem and tonumber(WindowData.BuffDebuffSystem.CurrentBuffId)) or 0
	local buffData = BuffDebuff.BuffData[buffId]
	if not buffData then return end

	if not isRestore then
		if not DoesWindowNameExist("CircleEffect_a") then
			pcall(CreateWindowFromTemplate, "CircleEffect_a", "CursorWarningEffect", "Root")
			if DoesWindowNameExist("CircleEffect_a") then
				WindowSetShowing("CircleEffect_a", false)
				WindowClearAnchors("CircleEffect_a")
			end
		end

		if DoesWindowNameExist("CircleEffect_a") and not WindowGetShowing("CircleEffect_a") and not BuffDebuff.ActiveBuffs[buffId] then
			WindowSetShowing("CircleEffect_a", true)
			WindowClearAnchors("CircleEffect_a")
			if BuffDebuff.Good[buffId] then
				WindowSetTintColor("CircleEffect_a", 0, 255, 0)
				WindowSetScale("CircleEffect_a", WindowGetScale(AdvancedBuff.WindowNameGood))
				WindowAddAnchor("CircleEffect_a", "center", AdvancedBuff.WindowNameGood .. "Context", "center", 0, 0)
			elseif BuffDebuff.Neutral[buffId] then
				WindowSetTintColor("CircleEffect_a", 0, 204, 255)
				WindowSetScale("CircleEffect_a", WindowGetScale(AdvancedBuff.WindowNameGood))
				WindowAddAnchor("CircleEffect_a", "center", AdvancedBuff.WindowNameGood .. "Context", "center", 0, 0)
			else
				WindowSetTintColor("CircleEffect_a", 255, 0, 0)
				WindowSetScale("CircleEffect_a", WindowGetScale(AdvancedBuff.WindowNameEvil))
				WindowAddAnchor("CircleEffect_a", "center", AdvancedBuff.WindowNameEvil .. "Context", "center", 0, 0)
			end
			AnimatedImageStartAnimation("CircleEffect_a", 1, false, true, 0.0)
		end
	end

	local iconName = "BuffDebuffIcon" .. tostring(buffId)
	if BuffDebuff.BuffWindowId[buffId] ~= true or not DoesWindowNameExist(iconName) then
		-- Clean up any stale ordering entry if window was missing
		for i = #AdvancedBuff.TableOrderGood, 1, -1 do
			if AdvancedBuff.TableOrderGood[i] == buffId then
				table.remove(AdvancedBuff.TableOrderGood, i)
			end
		end
		for i = #AdvancedBuff.TableOrderEvil, 1, -1 do
			if AdvancedBuff.TableOrderEvil[i] == buffId then
				table.remove(AdvancedBuff.TableOrderEvil, i)
			end
		end
		for i = #BuffDebuff.TableOrder, 1, -1 do
			if BuffDebuff.TableOrder[i] == buffId then
				table.remove(BuffDebuff.TableOrder, i)
			end
		end

		if buffData.good then
			table.insert(AdvancedBuff.TableOrderGood, buffId)
			if not DoesWindowNameExist(iconName) then
				CreateWindowFromTemplate(iconName, "BuffDebuffTemplate", "Root")
			end
		else
			table.insert(AdvancedBuff.TableOrderEvil, buffId)
			if not DoesWindowNameExist(iconName) then
				CreateWindowFromTemplate(iconName, "BuffDebuffTemplate", "Root")
			end
		end
		table.insert(BuffDebuff.TableOrder, buffId)

		local scale = buffData.good and WindowGetScale(AdvancedBuff.WindowNameGood) or WindowGetScale(AdvancedBuff.WindowNameEvil)
		WindowSetScale(iconName, scale or 1.0)
		WindowSetId(iconName, buffId)

		if buffData.good then
			local numIcons = #AdvancedBuff.TableOrderGood
			AdvancedBuff.ReverseOrderGood[buffId] = numIcons
			AdvancedBuff.HandleReAnchorBuffGood(numIcons)
		else
			local numIcons = #AdvancedBuff.TableOrderEvil
			AdvancedBuff.ReverseOrderEvil[buffId] = numIcons
			AdvancedBuff.HandleReAnchorBuffEvil(numIcons)
		end

		BuffDebuff.BuffWindowId[buffId] = true
		BuffDebuff.UpdateStatus(buffId)
	else
		BuffDebuff.UpdateStatus(buffId)
	end

	-- Reset any low-time alpha blinking when a buff is created or refreshed
	local texWin = iconName .. "TextureIcon"
	if BuffDebuff.Fade[buffId] and DoesWindowNameExist(texWin) then
		BuffDebuff.Fade[buffId] = false
		WindowStopAlphaAnimation(texWin)
	end

	if not isRestore then
		if buffId == 1015 then
			if CenterScreenText and CenterScreenText.SendCenterScreenTexture then
				CenterScreenText.SendCenterScreenTexture("bloodoath")
			end
			if TriggerActionSettings and TriggerActionSettings.OnBloodOathTriggered then
				TriggerActionSettings.OnBloodOathTriggered()
			end
		end
		if buffId == 1016 and CenterScreenText and CenterScreenText.OnCorpseSkinDetected then
			local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
			CenterScreenText.OnCorpseSkinDetected(playerId, true)
		end
		if buffId == 1017 and not buffData.HasTimer and Interface and (tonumber(Interface.TimeSinceLogin) or 0) > 5 then
			if CenterScreenText and CenterScreenText.SendCenterScreenTexture then
				CenterScreenText.SendCenterScreenTexture("panic")
			end
		end
	end

	if buffData.HasTimer == true then
		local tSec = tonumber(buffData.TimerSeconds) or 0
		BuffDebuff.Timers[buffId] = tSec
		local prevMax = tonumber(BuffDebuff.MaxTimers[buffId]) or 0
		if not isRestore then
			if tSec > prevMax or prevMax <= 0 then
				BuffDebuff.MaxTimers[buffId] = tSec
			end
		elseif prevMax <= 0 then
			BuffDebuff.MaxTimers[buffId] = tSec
		end
		if HotbarSystem and (buffId == 1069 or buffId == 1101) then
			HotbarSystem.BandageDelayTime = tonumber(BuffDebuff.Timers[buffId]) or 0
		end
	else
		BuffDebuff.Timers[buffId] = nil
		BuffDebuff.MaxTimers[buffId] = nil
	end
	BuffDebuff.UpdateTimer(0)
	if not isRestore then
		BuffDebuff.SaveStateToSettings()
	end
end

function BuffDebuff.HandleBuffRemoved(buffId)
	if not buffId or not BuffDebuff.BuffData[buffId] then
		return
	end
	local iconName = "BuffDebuffIcon" .. tostring(buffId)

	if BuffDebuff.BuffData[buffId].good then
		local position = AdvancedBuff.ReverseOrderGood[buffId]
		if position then
			table.remove(AdvancedBuff.TableOrderGood, position)
		else
			for i = #AdvancedBuff.TableOrderGood, 1, -1 do
				if AdvancedBuff.TableOrderGood[i] == buffId then
					table.remove(AdvancedBuff.TableOrderGood, i)
				end
			end
		end
		AdvancedBuff.ReverseOrderGood = {}
		for i, id in ipairs(AdvancedBuff.TableOrderGood) do
			AdvancedBuff.ReverseOrderGood[id] = i
		end
		AdvancedBuff.HandleReAnchorBuffGood(1)
	else
		local position = AdvancedBuff.ReverseOrderEvil[buffId]
		if position then
			table.remove(AdvancedBuff.TableOrderEvil, position)
		else
			for i = #AdvancedBuff.TableOrderEvil, 1, -1 do
				if AdvancedBuff.TableOrderEvil[i] == buffId then
					table.remove(AdvancedBuff.TableOrderEvil, i)
				end
			end
		end
		AdvancedBuff.ReverseOrderEvil = {}
		for i, id in ipairs(AdvancedBuff.TableOrderEvil) do
			AdvancedBuff.ReverseOrderEvil[id] = i
		end
		AdvancedBuff.HandleReAnchorBuffEvil(1)
	end

	for i = #BuffDebuff.TableOrder, 1, -1 do
		if BuffDebuff.TableOrder[i] == buffId then
			table.remove(BuffDebuff.TableOrder, i)
		end
	end

	if HotbarSystem then
		if buffId == 1094 then HotbarSystem.EvasionCooldown = 20 end
		if buffId == 1069 or buffId == 1101 then HotbarSystem.BandageDelayTime = 0 end
		if buffId == 1021 then HotbarSystem.AttunementCooldown = 120 end
		if buffId == 1024 then HotbarSystem.EtherealVoyageCooldown = 300 end
	end

	BuffDebuff.ReverseOrder[buffId] = nil
	BuffDebuff.BuffWindowId[buffId] = false
	BuffDebuff.BuffData[buffId] = nil
	BuffDebuff.Timers[buffId] = nil
	BuffDebuff.MaxTimers[buffId] = nil
	BuffDebuff.ActiveBuffs[buffId] = nil
	BuffDebuff.Fade[buffId] = nil

	if DoesWindowNameExist(iconName) then
		if WindowUtils and WindowUtils.SaveWindowPosition then
			WindowUtils.SaveWindowPosition(iconName)
		end
		DestroyWindow(iconName)
	end

	if not BuffDebuff.IsShuttingDown then
		BuffDebuff.SaveStateToSettings()
	end
end

function BuffDebuff.UpdateTimer(timePassed)
	local endNumber = #AdvancedBuff.TableOrderGood
	local goodScale = (DoesWindowNameExist(AdvancedBuff.WindowNameGood) and WindowGetScale(AdvancedBuff.WindowNameGood)) or 1.0
	for i = 1, endNumber do
		local buffId = AdvancedBuff.TableOrderGood[i]
		local iconName = "BuffDebuffIcon" .. tostring(buffId)
		if DoesWindowNameExist(iconName) then
			local timer = L""
			local rem = tonumber(BuffDebuff.Timers[buffId]) or 0
			if rem > 0 then
				local min = math.floor(rem / 60)
				if min >= 60 then
					local prefix = ((min / 60) - math.floor(min / 60) > 0) and ">" or ""
					local h = math.floor(min / 60)
					timer = StringToWString(prefix .. tostring(h) .. "h")
				elseif min > 0 then
					local prefix = (rem - (min * 60) > 0) and ">" or ""
					timer = StringToWString(prefix .. tostring(min) .. "m")
				else
					timer = StringToWString(tostring(rem) .. "s")
				end
			end
			local lblWin = iconName .. "TimerLabel"
			LabelSetText(lblWin, timer)
			if rem > 0 and rem <= 10 then
				LabelSetTextColor(lblWin, 255, 115, 95)
			else
				LabelSetTextColor(lblWin, 255, 250, 195)
			end
			BuffDebuff.UpdateRadialWedge(iconName, buffId, rem, true)
			WindowSetScale(iconName, goodScale)
		end
	end

	endNumber = #AdvancedBuff.TableOrderEvil
	local evilScale = (DoesWindowNameExist(AdvancedBuff.WindowNameEvil) and WindowGetScale(AdvancedBuff.WindowNameEvil)) or 1.0
	for i = 1, endNumber do
		local buffId = AdvancedBuff.TableOrderEvil[i]
		local iconName = "BuffDebuffIcon" .. tostring(buffId)
		if DoesWindowNameExist(iconName) then
			local timer = L""
			local rem = tonumber(BuffDebuff.Timers[buffId]) or 0
			if rem > 0 then
				local min = math.floor(rem / 60)
				if min >= 60 then
					local prefix = ((min / 60) - math.floor(min / 60) > 0) and ">" or ""
					local h = math.floor(min / 60)
					timer = StringToWString(prefix .. tostring(h) .. "h")
				elseif min > 0 then
					timer = StringToWString(tostring(min) .. "m")
				else
					timer = StringToWString(tostring(rem) .. "s")
				end
			end
			if buffId == 1070 or buffId == 1071 or buffId == 1072 or buffId == 1073 then
				local bData = BuffDebuff.BuffData[buffId]
				if bData and bData.ToolTipWStringVector and bData.ToolTipWStringVector[1] then
					timer = bData.ToolTipWStringVector[1]
					local colonPos = wstring.find(timer, L":", -7)
					if colonPos then
						timer = wstring.sub(timer, colonPos + 2)
					end
				end
			end
			local lblWin = iconName .. "TimerLabel"
			LabelSetText(lblWin, timer)
			if rem > 0 and rem <= 10 then
				LabelSetTextColor(lblWin, 255, 115, 95)
			else
				LabelSetTextColor(lblWin, 255, 240, 210)
			end
			BuffDebuff.UpdateRadialWedge(iconName, buffId, rem, false)
			WindowSetScale(iconName, evilScale)
		end
	end
end

function BuffDebuff.Tick1s()
	if not BuffDebuff.RestoredOnTick then
		BuffDebuff.RestoredOnTick = true
		pcall(BuffDebuff.RestoreStateFromSettings)
	end
	if not BuffDebuff.Timers then return end
	local expiredBuffs = {}
	for buffId, rem in pairs(BuffDebuff.Timers) do
		local sec = tonumber(rem) or 0
		if sec > 0 then
			sec = sec - 1
			if sec > 0 then
				BuffDebuff.Timers[buffId] = sec
				local texWin = "BuffDebuffIcon" .. tostring(buffId) .. "TextureIcon"
				if DoesWindowNameExist(texWin) then
					if sec < 10 and not BuffDebuff.Fade[buffId] then
						BuffDebuff.Fade[buffId] = true
						WindowStartAlphaAnimation(texWin, Window.AnimationType.LOOP, 0.1, 0.8, 0.8, false, 0, 0)
					elseif sec >= 10 and BuffDebuff.Fade[buffId] then
						BuffDebuff.Fade[buffId] = false
						WindowStopAlphaAnimation(texWin)
					end
				end
			else
				BuffDebuff.Timers[buffId] = 0
				table.insert(expiredBuffs, buffId)
			end
		end
	end
	for i = 1, #expiredBuffs do
		BuffDebuff.HandleBuffRemoved(expiredBuffs[i])
	end
	BuffDebuff.UpdateTimer(1.0)
	if #BuffDebuff.TableOrder > 0 then
		BuffDebuff.SaveTickCounter = ((BuffDebuff.SaveTickCounter or 0) + 1)
		if BuffDebuff.SaveTickCounter >= 3 then
			BuffDebuff.SaveTickCounter = 0
			BuffDebuff.SaveStateToSettings()
		end
	end
end

function BuffDebuff.Update(timePassed)
	local dt = tonumber(timePassed) or 0
	if dt <= 0 then
		dt = 0.05
	end
	BuffDebuff.DeltaTime = (BuffDebuff.DeltaTime or 0) + dt
	while BuffDebuff.DeltaTime >= 1.0 do
		BuffDebuff.DeltaTime = BuffDebuff.DeltaTime - 1.0
		BuffDebuff.Tick1s()
	end
end

function BuffDebuff.UpdateStatus(iconId)
	local buffId = tonumber(iconId) or 0
	if buffId <= 0 then return end
	local iconTextureName = "BuffDebuffIcon" .. tostring(buffId) .. "TextureIcon"
	if not DoesWindowNameExist(iconTextureName) then return end

	local textureId = BuffDebuff.ServerIdToIconId[buffId] or -1
	if textureId == -1 and CSVUtilities and CSVUtilities.getRowIdWithColumnValue and WindowData.BuffDataCSV then
		local rowServerNum = CSVUtilities.getRowIdWithColumnValue(WindowData.BuffDataCSV, "ServerId", buffId)
		if rowServerNum and WindowData.BuffDataCSV[rowServerNum] then
			textureId = tonumber(WindowData.BuffDataCSV[rowServerNum].IconId) or -1
			if textureId > 0 then
				BuffDebuff.ServerIdToIconId[buffId] = textureId
			end
		end
	end
	if textureId and textureId ~= -1 then
		local texture, x, y = GetIconData(textureId)
		if texture then
			DynamicImageSetTexture(iconTextureName, texture, x or 0, y or 0)
		end
	end
end

function BuffDebuff.MouseOver()
	local wnd = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not wnd then return end
	local buffId = WindowGetId(wnd)
	local data = buffId and BuffDebuff.BuffData[buffId]
	if not data then return end

	local nameString = L""
	for i = 1, (tonumber(data.NameVectorSize) or 0) do
		if data.NameWStringVector[i] then
			nameString = nameString .. data.NameWStringVector[i]
		end
	end

	local tooltipString = L""
	for i = 1, (tonumber(data.ToolTipVectorSize) or 0) do
		if data.ToolTipWStringVector[i] then
			tooltipString = tooltipString .. data.ToolTipWStringVector[i]
		end
	end

	local titleW = (WindowUtils and WindowUtils.translateMarkup) and WindowUtils.translateMarkup(nameString) or nameString
	local bodyW  = (WindowUtils and WindowUtils.translateMarkup) and WindowUtils.translateMarkup(tooltipString) or tooltipString

	local rem = tonumber(BuffDebuff.Timers[buffId]) or 0
	if data.HasTimer and rem > 0 then
		if ReplaceTokens and GetStringFromTid then
			local timeText = ReplaceTokens(GetStringFromTid(BuffDebuff.TID.timeleft), { towstring(tostring(rem)) })
			bodyW = bodyW .. L"\n" .. timeText
		else
			bodyW = bodyW .. Artemis.W("\n残り時間: " .. tostring(rem) .. "秒")
		end
	end

	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = "BuffDebuffIcon" .. tostring(buffId),
			itemId     = buffId,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			binding    = L"",
			detail     = nil,
			title      = titleW,
			body       = bodyW,
		})
	end
end

function BuffDebuff.OnIconRButtonUp()
	local wnd = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local buffId = wnd and WindowGetId(wnd)
	local isGood = true
	if buffId and BuffDebuff.BuffData[buffId] then
		isGood = (BuffDebuff.BuffData[buffId].good == true)
	end
	AdvancedBuff.OpenContextMenu(isGood, buffId)
end

function BuffDebuff.Shutdown()
	-- Save active buffs/transformations BEFORE AdvancedBuff.Shutdown destroys the icon windows
	pcall(BuffDebuff.SaveStateToSettings)
	BuffDebuff.IsShuttingDown = true
	if AdvancedBuff and AdvancedBuff.Shutdown then
		pcall(AdvancedBuff.Shutdown)
	end
	if WindowData and WindowData.BuffDebuff and WindowData.BuffDebuff.Type then
		pcall(UnregisterWindowData, WindowData.BuffDebuff.Type, 0)
	end
	pcall(UOUnloadCSVTable, "BuffDataCSV")
end

----------------------------------------------------------------
-- 8. CombatHUD Module Lifecycle & Settings Registration
----------------------------------------------------------------
function CombatHUD.RegisterSettings()
	if not Artemis.Settings or not Artemis.Settings.RegisterModule then
		return
	end
	Artemis.Settings.RegisterModule("Status", {
		order = 3,
		label = "ステータス・戦闘HUD",
		description = "カレントターゲットHUD、移動ターゲットドックUI（複数ドック対応）、引き抜きHPバーの表示と動作を設定します。",
		options = {
			{
				type  = "header",
				label = "戦闘HUD・移動ターゲットドック表示設定",
			},
			{
				key     = "ShowTargetHUD",
				type    = "toggle",
				label   = "カレントターゲットHUDを表示する",
				tooltip = "現在ターゲット中の対象（モンスター・プレイヤー・死体・オブジェクト）のキャラクター肖像・HPバー・距離を画面上部に表示します。",
				get     = function() return CombatHUD.GetSetting("ShowTargetHUD") end,
				set     = function(val)
					CombatHUD.SetSetting("ShowTargetHUD", val == true)
					if TargetWindow and TargetWindow.UpdateTarget then
						TargetWindow.UpdateTarget()
					end
				end,
			},
			{
				key     = "ShowTargetButtons",
				type    = "toggle",
				label   = "ターゲット上部にNPC/ペット操作ボタンを表示する",
				tooltip = "銀行員・ペット・テイム可能生物・パーティ対象をターゲットした際、ターゲットガンプ上部にワンクリック操作アイコンを表示します。",
				get     = function() return CombatHUD.GetSetting("ShowTargetButtons") end,
				set     = function(val)
					CombatHUD.SetSetting("ShowTargetButtons", val == true)
					if TargetWindow and TargetWindow.UpdateButtons then
						TargetWindow.UpdateButtons()
					end
				end,
			},
			{
				key     = "ShowMobilesOnScreen",
				type    = "toggle",
				label   = "移動ターゲットドックUI (MobilesOnScreen) を表示する",
				tooltip = "画面内のモバイルをフィルター別に自動一覧表示する移動ターゲットドック（標準2ドック：全部 / 自分のペットのみ）を表示します。",
				get     = function() return CombatHUD.GetSetting("ShowMobilesOnScreen") end,
				set     = function(val)
					if MobilesOnScreen and MobilesOnScreen.SetShowing then
						MobilesOnScreen.SetShowing(val == true)
					else
						CombatHUD.SetSetting("ShowMobilesOnScreen", val == true)
					end
				end,
			},
			{
				key     = "AddMoSDockBtn",
				type    = "button",
				label   = "新しい移動ターゲットドックを追加（例：赤・オレンジのみ）",
				btnText = "＋ 新規ドック追加",
				tooltip = "新しい移動ターゲットドックを作成し、専用のターゲットフィルターを設定します。",
				onClick = function()
					if MobilesOnScreen and MobilesOnScreen.CreateNewDock then
						MobilesOnScreen.CreateNewDock("赤・オレンジ", "0000011000000000011011100")
					end
				end,
			},
			{
				key     = "ResetMoSDocksBtn",
				type    = "button",
				label   = "移動ターゲットドックをデフォルト2個（全部 / 自分のペットのみ）に戻す",
				btnText = "デフォルトに戻す",
				tooltip = "移動ターゲットドックを初期構成の2個（全部 / 自分のペットのみ）にリセットします。",
				onClick = function()
					if MobilesOnScreen and MobilesOnScreen.ResetToDefaultDocks then
						MobilesOnScreen.ResetToDefaultDocks()
					end
				end,
			},
			{
				type  = "header",
				label = "引き抜きHPバー (MobileHealthBar) 動作設定",
			},
			{
				key     = "RightClickCloseBar",
				type    = "toggle",
				label   = "引き抜きHPバーを右クリックで即座に閉じる",
				tooltip = "ONの時は引き抜いたHPバーを右クリックで即座に閉じます（Shift+右クリックまたはドック内バーはメニュー表示）。",
				get     = function() return CombatHUD.GetSetting("RightClickCloseBar") end,
				set     = function(val)
					CombatHUD.SetSetting("RightClickCloseBar", val == true)
				end,
			},
			{
				key     = "AutoCloseDeadBars",
				type    = "toggle",
				label   = "死亡したモンスターのHPバーを自動で閉じる",
				tooltip = "引き抜いたモンスターやNPCが死亡した際、自動的にHPバーを閉じて画面を整理します（ペットは閉じません）。",
				get     = function() return CombatHUD.GetSetting("AutoCloseDeadBars") end,
				set     = function(val)
					CombatHUD.SetSetting("AutoCloseDeadBars", val == true)
				end,
			},
			{
				key     = "CleanBarsBtn",
				type    = "button",
				label   = "画面外・死亡の引き抜きHPバーを一括整理",
				btnText = "一括クローズ",
				tooltip = "現在視界外（グレーアウト）または死亡している引き抜きHPバーをすべて閉じます。",
				onClick = function()
					if MobileHealthBar and MobileHealthBar.CloseAllHealthbars then
						MobileHealthBar.CloseAllHealthbars(true)
					end
				end,
			},
		},
	})
end

function CombatHUD.FastTick()
	if TargetWindow and CombatHUD.GetSetting("ShowTargetHUD") then
		local ct = WindowData and WindowData.CurrentTarget
		local rawId = (ct and (ct.HasTarget == true or ct.HasTarget == 1) and tonumber(ct.TargetId)) or 0
		if TargetWindow.LastPolledTargetId ~= rawId then
			TargetWindow.LastPolledTargetId = rawId
			if rawId ~= TargetWindow.TargetId then
				TargetWindow.UpdateTarget()
			end
		end
	end
	if TargetWindow and TargetWindow.HasTarget then
		TargetWindow.UpdateDistance()
		if (TargetWindow.PortraitRetryTicks or 0) > 0 then
			TargetWindow.PortraitRetryTicks = TargetWindow.PortraitRetryTicks - 1
			if (TargetWindow.TargetType == TargetWindow.MOBILE_TYPE and not TargetWindow.LastUsingPaperdollTex)
				or TargetWindow.TargetType == TargetWindow.CORPSE_TYPE then
				TargetWindow.BindMonsterPortrait(TargetWindow.WindowName .. "Portrait", TargetWindow.TargetId)
			end
		end
		if TargetWindow.TargetType == TargetWindow.MOBILE_TYPE and TargetWindow.TargetId ~= 0 then
			local hasPd = WindowData and WindowData.CurrentTarget and (WindowData.CurrentTarget.HasPaperdoll == true or WindowData.CurrentTarget.HasPaperdoll == 1)
			if not TargetWindow.LastUsingPaperdollTex and hasPd then
				if SystemData and SystemData.PaperdollTexture and SystemData.PaperdollTexture[TargetWindow.TargetId] ~= nil then
					TargetWindow.UpdatePortraitOrIcon(TargetWindow.TargetId, TargetWindow.MOBILE_TYPE)
				end
			end
			TargetWindow.ButtonRefreshAccum = (TargetWindow.ButtonRefreshAccum or 0) + 1
			if TargetWindow.ButtonRefreshAccum >= 20 then
				TargetWindow.ButtonRefreshAccum = 0
				if #TargetWindow.Buttons <= 0 then
					TargetWindow.UpdateButtons()
				else
					TargetWindow.RefreshButtons()
				end
			end
		end
	end
end

function CombatHUD.Initialize()
	CombatHUD.RegisterSettings()
	Artemis.SafeCall("TargetWindow.Init", TargetWindow.Initialize)
	Artemis.SafeCall("BuffDebuff.Init", BuffDebuff.Initialize)

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("CombatHUDFast", "fast", CombatHUD.FastTick)
		Artemis.Scheduler.Register("BuffDebuffTick1s", "fast", BuffDebuff.Update)
	end
end

function CombatHUD.Shutdown()
	if BuffDebuff and BuffDebuff.Shutdown then
		pcall(BuffDebuff.Shutdown)
	end
end
