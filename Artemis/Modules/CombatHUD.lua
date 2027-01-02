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
	[1] = { r = 225, g = 225, b = 225 }, -- NONE (Default UI GREY/SYS)
	[2] = { r = 128, g = 200, b = 255 }, -- INNOCENT (Default UI BLUE)
	[3] = { r = 0,   g = 180, b = 0   }, -- FRIEND (Default UI GREEN)
	[4] = { r = 225, g = 225, b = 225 }, -- CANATTACK (Default UI GREY/SYS)
	[5] = { r = 225, g = 225, b = 225 }, -- CRIMINAL (Default UI GREY/SYS)
	[6] = { r = 242, g = 159, b = 77  }, -- ENEMY (Default UI ORANGE)
	[7] = { r = 255, g = 64,  b = 64  }, -- MURDERER (Default UI RED)
	[8] = { r = 255, g = 255, b = 0   }, -- INVULNERABLE (Default UI YELLOW)
}

NameColor.BorderColors = {
	[1] = { r = 225, g = 225, b = 225, a = 0.95 },
	[2] = { r = 128, g = 200, b = 255, a = 0.95 },
	[3] = { r = 0,   g = 180, b = 0,   a = 0.95 },
	[4] = { r = 225, g = 225, b = 225, a = 0.95 },
	[5] = { r = 225, g = 225, b = 225, a = 0.95 },
	[6] = { r = 242, g = 159, b = 77,  a = 0.95 },
	[7] = { r = 255, g = 64,  b = 64,  a = 0.95 },
	[8] = { r = 255, g = 255, b = 0,   a = 0.95 },
}

NameColor.AuraColors = {
	[1] = { r = 225, g = 225, b = 225 }, -- NONE (Default UI GREY/SYS)
	[2] = { r = 0,   g = 130, b = 255 }, -- INNOCENT (Default UI BLUE)
	[3] = { r = 0,   g = 255, b = 0   }, -- FRIEND (Default UI GREEN)
	[4] = { r = 70,  g = 70,  b = 70  }, -- CANATTACK (Default UI GREY/SYS)
	[5] = { r = 70,  g = 70,  b = 70  }, -- CRIMINAL (Default UI GREY/SYS)
	[6] = { r = 242, g = 159, b = 77  }, -- ENEMY (Default UI ORANGE)
	[7] = { r = 255, g = 0,   b = 0   }, -- MURDERER (Default UI RED)
	[8] = { r = 255, g = 255, b = 0   }, -- INVULNERABLE (Default UI YELLOW)
}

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
	[1] = { r = 255, g = 0,   b = 0, a = 0.96 }, -- Default (Default UI Red)
	[2] = { r = 0,   g = 255, b = 0, a = 0.96 }, -- Poison (Default UI Green)
	[3] = { r = 255, g = 255, b = 0, a = 0.96 }, -- Cursed / Paralyzed / Invulnerable (Default UI Yellow)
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
	MobileBarScalePct   = 90,
	TargetHUDScalePct   = 90,
	TargetLocked        = false,
	TargetFrameMode     = "both", -- "both" or "hp_only"
	ShowTargetButtons   = true,
	BuffBarScalePct     = 90,
	BuffExpandDir       = "right", -- "right", "left", "down"
	BuffMaxPerRow       = 8,
}

function CombatHUD.GetSetting(key)
	-- BUG-077: RestoreTargetHUD toggle removed from settings; always return true so legacy OFF profiles recover automatically
	if key == "ShowTargetHUD" then
		return true
	end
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
-- 5. TargetWindow (Modern Flat Twin of PlayerHUD — BUG-133)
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
TargetWindow.WIDTH = 278
TargetWindow.HEIGHT = 70
TargetWindow.BAR_MAX_W = 198
TargetWindow.BAR_H = 20
TargetWindow.PORT_DIAM = 50
TargetWindow.SCALE_PRESETS = { 50, 60, 70, 80, 90, 100, 110 }

TargetWindow.Buttons = TargetWindow.Buttons or {}
TargetWindow.PreviousTargets = TargetWindow.PreviousTargets or {}
TargetWindow.KnownPlayers = TargetWindow.KnownPlayers or {}
TargetWindow.KnownTamable = TargetWindow.KnownTamable or {}
TargetWindow.RegisterTime = TargetWindow.RegisterTime or {}
TargetWindow.CurrentCreature = nil
TargetWindow.Locked = false
TargetWindow.LastBarPalette = nil
TargetWindow.LastFrameColSig = nil
TargetWindow.LastFillW = -1
TargetWindow.LastHPValStr = nil
TargetWindow.LastDist = -999
TargetWindow.LastUsingPaperdollTex = false
TargetWindow.ButtonRefreshAccum = 0
TargetWindow.LastNameW = nil
TargetWindow.LastNameCol = nil

-- Unified Modern Notoriety Palette (Synced with PlayerHUD.NotorietyColors — BUG-133)
TargetWindow.NotorietyFrameColors = {
	[1] = { r = 156, g = 163, b = 175 }, -- NONE (#9CA3AF Grey)
	[2] = { r = 0,   g = 130, b = 255 }, -- INNOCENT (Default UI Official Aura Blue #0082FF — BUG-149)
	[3] = { r = 34,  g = 197, b = 94  }, -- FRIEND (#22C55E Green)
	[4] = { r = 156, g = 163, b = 175 }, -- CANATTACK (#9CA3AF Grey)
	[5] = { r = 156, g = 163, b = 175 }, -- CRIMINAL (#9CA3AF Grey)
	[6] = { r = 245, g = 158, b = 11  }, -- ENEMY (#F59E0B Orange)
	[7] = { r = 239, g = 68,  b = 68  }, -- MURDERER (#EF4444 Red)
	[8] = { r = 250, g = 204, b = 21  }, -- INVULNERABLE / OBJECT (#FACC15 Yellow)
}
TargetWindow.AntiqueGoldColor  = { r = 250, g = 204, b = 21 }
TargetWindow.HonorPurpleColor  = { r = 192, g = 112, b = 250 }
TargetWindow.InnocentNameColor = { r = 128, g = 216, b = 255 } -- BUG-206: Bright sky blue (#80D8FF) + 360-deg black outline
TargetWindow.LEGACY_SHARED_KEY = "ArtemisHUD_StyleMode"
TargetWindow.STYLE_MODE_KEY    = "ArtemisTargetHUD_StyleMode" -- BUG-206: Independent Target HUD style
TargetWindow.CurrentStyleMode  = "classic"

TargetWindow.BarPalettes = {
	normal = {
		fill   = { r = 204, g = 34,  b = 46  }, -- Deep Crimson (BUG-194)
		track  = { r = 24,  g = 10,  b = 14  },
		border = { r = 54,  g = 18,  b = 22  },
		spark  = { r = 255, g = 216, b = 220 },
	},
	poison = {
		fill   = { r = 38,  g = 162, b = 66  }, -- Deep Emerald (BUG-194)
		track  = { r = 10,  g = 28,  b = 16  },
		border = { r = 22,  g = 68,  b = 34  },
		spark  = { r = 215, g = 255, b = 224 },
	},
	mortal = {
		fill   = { r = 186, g = 134, b = 20  }, -- Deep Amber (BUG-194)
		track  = { r = 32,  g = 22,  b = 8   },
		border = { r = 84,  g = 60,  b = 16  },
		spark  = { r = 255, g = 242, b = 198 },
	},
	object = {
		fill   = { r = 186, g = 138, b = 22  },
		track  = { r = 32,  g = 22,  b = 8   },
		border = { r = 92,  g = 68,  b = 18  },
		spark  = { r = 255, g = 244, b = 205 },
	},
	corpse = {
		fill   = { r = 75,  g = 85,  b = 99  },
		track  = { r = 22,  g = 27,  b = 36  },
		border = { r = 55,  g = 65,  b = 81  },
		spark  = { r = 205, g = 214, b = 228 },
	},
}

-- BUG-210: Single-label UO_Overhead_Chat (zero duplicate *Outline labels; bar value inside HPBox)
TargetWindow.TextLabels = {
	"NameText",
	"Name2Text",
	"DistText",
	"HPBoxValText",
}

function TargetWindow.ForceLabelColor(lbl, r, g, b)
	if not lbl or not DoesWindowNameExist(lbl) then return end
	r = tonumber(r) or 255
	g = tonumber(g) or 255
	b = tonumber(b) or 255
	-- BUG-206 / BUG-057: Force glyph vertex color rebuild via Artemis.UI.ForceLabelColor (with L"" bounce fallback)
	if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
		Artemis.UI.ForceLabelColor(lbl, r, g, b, true)
		return
	end
	local dummyR = (r == 1) and 2 or 1
	LabelSetTextColor(lbl, dummyR, g, b)
	LabelSetTextColor(lbl, r, g, b)
	if LabelGetText and LabelSetText then
		local curW = LabelGetText(lbl)
		if curW and curW ~= L"" then
			LabelSetText(lbl, L"")
			LabelSetText(lbl, curW)
		end
	end
end

function TargetWindow.SetOutlinedLabel(win, baseName, wStrOrStr, colR, colG, colB, useFit)
	local W = (Artemis and Artemis.W) or StringToWString
	local wStr = (type(wStrOrStr) == "wstring") and wStrOrStr or W(tostring(wStrOrStr or ""))
	-- BUG-210: Bar value label is a direct child of HPBox; UO_Overhead_Chat provides built-in 360-deg outline
	local textName = (baseName == "HPVal") and (win .. "HPBoxValText") or (win .. baseName .. "Text")
	if DoesWindowNameExist(textName) then
		if colR and colG and colB then
			LabelSetTextColor(textName, colR, colG, colB)
		end
		if useFit and WindowUtils and WindowUtils.FitTextToLabel then
			WindowUtils.FitTextToLabel(textName, wStr)
		else
			LabelSetText(textName, wStr)
		end
		if colR and colG and colB then
			TargetWindow.ForceLabelColor(textName, colR, colG, colB)
		end
		WindowSetAlpha(textName, 1.0)
		WindowSetShowing(textName, true)
	end
end

function TargetWindow.GetWinScale()
	local pct = TargetWindow.GetScalePct()
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	return baseScale * (pct / 100.0)
end

TargetWindow.FullOPLNameCache  = TargetWindow.FullOPLNameCache  or {}
TargetWindow._FullOPLCacheCnt  = TargetWindow._FullOPLCacheCnt  or 0
TargetWindow.OwnedItemPropsRef = TargetWindow.OwnedItemPropsRef or {}
TargetWindow.PendingOPLNameId  = 0

-- BUG-577 (ML-15): Bounded cache sweeper for KnownPlayers / KnownTamable / FullOPLNameCache
function TargetWindow.PruneTargetCaches()
	local isOnScreen = Artemis and Artemis.DataStore and Artemis.DataStore.IsMobileOnScreen
	local curTgt = tonumber(TargetWindow.TargetId) or 0
	local function pruneMap(tbl, limit)
		if type(tbl) ~= "table" then return 0 end
		local cnt = 0
		for _ in pairs(tbl) do cnt = cnt + 1 end
		if cnt <= limit then return cnt end
		for mid, _ in pairs(tbl) do
			if mid ~= curTgt and (not isOnScreen or not isOnScreen(mid)) then
				tbl[mid] = nil
				cnt = cnt - 1
			end
		end
		if cnt > limit then
			for mid, _ in pairs(tbl) do
				if mid ~= curTgt then
					tbl[mid] = nil
					cnt = cnt - 1
					if cnt <= math.floor(limit * 0.5) then break end
				end
			end
		end
		return cnt
	end
	pruneMap(TargetWindow.KnownPlayers, 256)
	pruneMap(TargetWindow.KnownTamable, 256)
	TargetWindow._FullOPLCacheCnt = pruneMap(TargetWindow.FullOPLNameCache, 256)
end

local TRUNCATED_29_SUFFIX_FIXES = {
	{ tail = " drago",    add = "n" },
	{ tail = " gargoyl",  add = "e" },
	{ tail = " elementa", add = "l" },
	{ tail = " oversee",  add = "r" },
	{ tail = " behemot",  add = "h" },
	{ tail = " nightmar", add = "e" },
	{ tail = " Minota",   add = "ur" },
}

function TargetWindow.ResolveFullMobileName(id, mobNameW)
	if not mobNameW or wstring.len(mobNameW) == 0 then
		return mobNameW
	end
	local W = (Artemis and Artemis.W) or StringToWString
	local rawLen = wstring.len(mobNameW)

	-- 1. Check cached OPL full name for this mobile ID
	local cached = id and TargetWindow.FullOPLNameCache and TargetWindow.FullOPLNameCache[id]
	if cached and wstring.len(cached) > rawLen then
		return cached
	end

	-- 2. Inspect WindowData.ItemProperties (OPL Line 1) to recover characters beyond the 29-char MobileName packet limit
	if id and id ~= 0 and WindowData and WindowData.ItemProperties then
		local propData = WindowData.ItemProperties[id]
		if not propData and rawLen >= 28 and WindowData.ItemProperties.Type then
			pcall(RegisterWindowData, WindowData.ItemProperties.Type, id)
			TargetWindow.OwnedItemPropsRef[id] = true
			TargetWindow.PendingOPLNameId = id
			propData = WindowData.ItemProperties[id]
		end
		if propData and propData.PropertiesList and propData.PropertiesList[1] then
			local line1W = propData.PropertiesList[1]
			if WindowUtils and WindowUtils.translateMarkup then
				local okM, trW = pcall(WindowUtils.translateMarkup, line1W)
				if okM and trW then line1W = trW end
			end
			local sOpl = WStringToString and WStringToString(line1W) or ""
			if sOpl and sOpl ~= "" then
				sOpl = string.gsub(sOpl, "<[^>]+>", "")
				sOpl = string.gsub(sOpl, "%s*%([tT][aA][mM][eE]%)%s*$", "")
				sOpl = string.gsub(sOpl, "%s*%([bB][oO][nN][dD][eE][dD]%)%s*$", "")
				sOpl = string.gsub(sOpl, "%s*%([sS][uU][mM][mM][oO][nN][eE][dD]%)%s*$", "")
				sOpl = string.gsub(sOpl, "^%s+", "")
				sOpl = string.gsub(sOpl, "%s+$", "")
				local sMob = WStringToString and WStringToString(mobNameW) or ""
				sMob = string.gsub(sMob, "^%s+", "")
				sMob = string.gsub(sMob, "%s+$", "")
				if #sMob >= 20 and #sOpl > #sMob then
					local lowOpl = string.lower(sOpl)
					local lowMob = string.lower(sMob)
					local pos = string.find(lowOpl, lowMob, 1, true)
					if pos then
						local completed = string.sub(sOpl, pos)
						local fullW = W(completed)
						if not TargetWindow.FullOPLNameCache[id] then
							if (TargetWindow._FullOPLCacheCnt or 0) >= 256 then
								TargetWindow.PruneTargetCaches()
							end
							TargetWindow._FullOPLCacheCnt = (TargetWindow._FullOPLCacheCnt or 0) + 1
						end
						TargetWindow.FullOPLNameCache[id] = fullW
						if TargetWindow.PendingOPLNameId == id then
							TargetWindow.PendingOPLNameId = 0
						end
						return fullW
					end
				end
			end
		end
	end

	-- 3. Instant 0-frame suffix completion when packet hit the 29-char ASCII limit before OPL arrives
	if rawLen >= 28 and WStringToString then
		local sMob = WStringToString(mobNameW) or ""
		local lowMob = string.lower(sMob)
		for i = 1, #TRUNCATED_29_SUFFIX_FIXES do
			local rule = TRUNCATED_29_SUFFIX_FIXES[i]
			local tLow = string.lower(rule.tail)
			if #lowMob >= #tLow and string.sub(lowMob, -#tLow) == tLow then
				return mobNameW .. W(rule.add)
			end
		end
	end

	return mobNameW
end

function TargetWindow.SetTargetName(win, wStrOrStr, colR, colG, colB)
	local W = (Artemis and Artemis.W) or StringToWString
	local wStr
	if type(wStrOrStr) == "wstring" then
		wStr = (Artemis and Artemis.RepairUtf8MojibakeW) and Artemis.RepairUtf8MojibakeW(wStrOrStr) or wStrOrStr
	else
		wStr = W(tostring(wStrOrStr or ""))
	end
	local r = tonumber(colR) or 255
	local g = tonumber(colG) or 255
	local b = tonumber(colB) or 255
	TargetWindow.LastNameW = wStr
	TargetWindow.LastNameCol = { r = r, g = g, b = b }

	local text1 = win .. "NameText"
	local text2 = win .. "Name2Text"
	if not DoesWindowNameExist(text1) then return end

	local winScale = TargetWindow.GetWinScale()
	local isTactical = (TargetWindow.GetStyleMode and TargetWindow.GetStyleMode() == "tactical")
	local hasDist = (TargetWindow.LastDist and TargetWindow.LastDist >= 0)
	local nameX = isTactical and 66 or 74
	local visW1 = isTactical and (hasDist and 126 or 162) or 178
	local visW2 = isTactical and 166 or 202
	local alignMode = isTactical and "leftcenter" or "center"
	if LabelSetTextAlign then
		pcall(LabelSetTextAlign, text1, alignMode)
		if DoesWindowNameExist(text2) then pcall(LabelSetTextAlign, text2, alignMode) end
	end

	-- 1. Try crisp 1-line display with single-label built-in 360-deg outlined UO_Overhead_Chat (BUG-210)
	local tryScales = isTactical and { 0.88, 0.80, 0.72 } or { 0.92, 0.84, 0.74 }
	for _, scTry in ipairs(tryScales) do
		local unscaledW1 = math.floor(visW1 / scTry + 0.5)
		local unscaledH1 = math.max(24, math.floor(24 / scTry + 0.5))
		WindowSetDimensions(text1, unscaledW1, unscaledH1)
		WindowSetScale(text1, winScale * scTry)
		LabelSetWordWrap(text1, false)
		LabelSetTextColor(text1, r, g, b)
		LabelSetText(text1, wStr)
		local fullTextW = LabelGetTextDimensions(text1) or 0

		if fullTextW <= unscaledW1 or not DoesWindowNameExist(text2) then
			local y1 = isTactical and 7 or 25
			WindowClearAnchors(text1)
			WindowAddAnchor(text1, "topleft", win, "topleft", nameX, y1)
			WindowSetShowing(text1, true)
			LabelSetTextColor(text1, r, g, b)
			LabelSetText(text1, wStr)
			TargetWindow.ForceLabelColor(text1, r, g, b)
			if DoesWindowNameExist(text2) then
				LabelSetText(text2, L"")
				WindowSetShowing(text2, false)
			end
			return
		end
	end

	-- 2. Long name fallback: clean 2-line wrap (BUG-210)
	local sc2 = isTactical and 0.72 or 0.74
	local line1MaxW = math.floor(visW1 / sc2 + 0.5)
	local line2MaxW = math.floor(visW2 / sc2 + 0.5)
	local lineH = math.max(24, math.floor(20 / sc2 + 0.5))

	WindowSetDimensions(text1, line1MaxW, lineH)
	WindowSetScale(text1, winScale * sc2)
	LabelSetWordWrap(text1, false)
	WindowClearAnchors(text1)
	WindowAddAnchor(text1, "topleft", win, "topleft", nameX, isTactical and 2 or 22)
	WindowSetShowing(text1, true)

	WindowSetDimensions(text2, line2MaxW, lineH)
	WindowSetScale(text2, winScale * sc2)
	LabelSetWordWrap(text2, false)
	WindowClearAnchors(text2)
	WindowAddAnchor(text2, "topleft", win, "topleft", nameX, isTactical and 15 or 35)
	WindowSetShowing(text2, true)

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
		local minSearch = math.max(1, math.floor(fitIdx * 0.35))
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

	LabelSetText(text2, line2)
	local tx2 = LabelGetTextDimensions(text2) or 0
	if tx2 > line2MaxW then
		local ellW = W("...")
		local len2 = wstring.len(line2)
		for k = len2 - 1, 1, -1 do
			local cand = wstring.sub(line2, 1, k) .. ellW
			LabelSetText(text2, cand)
			if (LabelGetTextDimensions(text2) or 0) <= line2MaxW then
				line2 = cand
				break
			end
		end
	end

	LabelSetTextColor(text1, r, g, b)
	LabelSetText(text1, line1)
	TargetWindow.ForceLabelColor(text1, r, g, b)

	LabelSetTextColor(text2, r, g, b)
	LabelSetText(text2, line2)
	TargetWindow.ForceLabelColor(text2, r, g, b)
end

function TargetWindow.ApplyBarPalette(kind)
	kind = kind or "normal"
	if TargetWindow.LastBarPalette == kind then
		return
	end
	local pal = TargetWindow.BarPalettes[kind] or TargetWindow.BarPalettes.normal
	TargetWindow.LastBarPalette = kind
	local box = TargetWindow.WindowName .. "HPBox"
	if not DoesWindowNameExist(box) then return end
	if DoesWindowNameExist(box .. "Border") then
		WindowSetTintColor(box .. "Border", pal.border.r, pal.border.g, pal.border.b)
		WindowSetAlpha(box .. "Border", 0.96)
	end
	if DoesWindowNameExist(box .. "Track") then
		WindowSetTintColor(box .. "Track", pal.track.r, pal.track.g, pal.track.b)
		WindowSetAlpha(box .. "Track", 0.96)
	end
	if DoesWindowNameExist(box .. "Fill") then
		WindowSetTintColor(box .. "Fill", pal.fill.r, pal.fill.g, pal.fill.b)
		WindowSetAlpha(box .. "Fill", 0.98)
	end
	if DoesWindowNameExist(box .. "Gloss") then
		WindowSetTintColor(box .. "Gloss", 255, 255, 255)
		WindowSetAlpha(box .. "Gloss", 1.0)
	end
	if DoesWindowNameExist(box .. "Spark") then
		WindowSetTintColor(box .. "Spark", pal.spark.r, pal.spark.g, pal.spark.b)
		WindowSetAlpha(box .. "Spark", 0.85)
	end
end

function TargetWindow.UpdateBarFill(curVal, maxVal)
	local box = TargetWindow.WindowName .. "HPBox"
	local fillWin  = box .. "Fill"
	local glossWin = box .. "Gloss"
	local sparkWin = box .. "Spark"
	if not DoesWindowNameExist(fillWin) then return 0 end
	local ratio = math.max(0.0, math.min(1.0, (tonumber(curVal) or 0) / math.max(1, tonumber(maxVal) or 1)))
	local fillW = math.floor(TargetWindow.BAR_MAX_W * ratio + 0.5)
	if TargetWindow.LastFillW ~= fillW then
		TargetWindow.LastFillW = fillW
		if fillW <= 0 then
			WindowSetShowing(fillWin, false)
			if DoesWindowNameExist(glossWin) then WindowSetShowing(glossWin, false) end
			if DoesWindowNameExist(sparkWin) then WindowSetShowing(sparkWin, false) end
		else
			WindowSetShowing(fillWin, true)
			WindowSetDimensions(fillWin, fillW, TargetWindow.BAR_H)
			if DoesWindowNameExist(glossWin) then
				WindowSetShowing(glossWin, fillW >= 4)
			end
			if DoesWindowNameExist(sparkWin) then
				WindowSetShowing(sparkWin, ratio > 0.02 and ratio < 0.995)
				WindowSetDimensions(sparkWin, 2, TargetWindow.BAR_H)
			end
		end
	end
	return ratio
end

function TargetWindow.EnsureStyleMigrated()
	if TargetWindow._StyleMigrated then return end
	TargetWindow._StyleMigrated = true
	if not Interface or not Interface.LoadString then return end
	local saved = Interface.LoadString(TargetWindow.STYLE_MODE_KEY, "")
	if saved == "classic" or saved == "tactical" then
		return
	end
	-- BUG-206: Auto-migrate from legacy shared key (ArtemisHUD_StyleMode) on first run
	local shared = Interface.LoadString(TargetWindow.LEGACY_SHARED_KEY, "")
	local style = (shared == "tactical") and "tactical" or "classic"
	if Interface.SaveString then
		Interface.SaveString(TargetWindow.STYLE_MODE_KEY, style)
	end
end

function TargetWindow.GetStyleMode()
	TargetWindow.EnsureStyleMigrated()
	if Interface and Interface.LoadString then
		local m = Interface.LoadString(TargetWindow.STYLE_MODE_KEY, "classic")
		if m == "tactical" or m == "classic" then return m end
	end
	return "classic"
end

function TargetWindow.SetStyleMode(mode)
	mode = (mode == "tactical") and "tactical" or "classic"
	if Interface and Interface.SaveString then
		Interface.SaveString(TargetWindow.STYLE_MODE_KEY, mode)
	end
	TargetWindow.CurrentStyleMode = mode
	TargetWindow.ApplyStyleLayout()
	TargetWindow.LastFrameColSig = nil
	TargetWindow.LastHPValStr = nil
	TargetWindow.LastDist = -999
	TargetWindow.LastFillW = -1
	if TargetWindow.HasTarget and TargetWindow.TargetId ~= 0 then
		TargetWindow.UpdateTarget()
	end
end

function TargetWindow.ApplyStyleLayout()
	local win = TargetWindow.WindowName
	if not DoesWindowNameExist(win) then return end

	local mode = TargetWindow.GetStyleMode()
	TargetWindow.CurrentStyleMode = mode
	local isTactical = (mode == "tactical")

	-- BUG-206: Transparent parent container in Classic (290x88) allows floating Distance above steel frame & +6px protruding 72px medallion!
	local winW = isTactical and 278 or 290
	local winH = isTactical and 64  or 88
	TargetWindow.WIDTH  = winW
	TargetWindow.HEIGHT = winH
	WindowSetDimensions(win, winW, winH)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].width  = winW
		Artemis.UI.Windows[win].height = winH
	end

	-- Steel Bevel 9-Slice Frame (Classic) vs Sharp Dark Rect Chrome (Tactical)
	if DoesWindowNameExist(win .. "SteelFrame") then
		WindowSetShowing(win .. "SteelFrame", not isTactical)
		if not isTactical then
			WindowClearAnchors(win .. "SteelFrame")
			WindowAddAnchor(win .. "SteelFrame", "topleft", win, "topleft", 28, 20)
			WindowSetDimensions(win .. "SteelFrame", 262, 60)
			WindowSetTintColor(win .. "SteelFrame", 255, 255, 255)
			WindowSetAlpha(win .. "SteelFrame", 1.0)
		end
	end
	local rectParts = { "OuterEdge", "Border", "InnerGlow", "BG" }
	for i = 1, #rectParts do
		local rp = win .. rectParts[i]
		if DoesWindowNameExist(rp) then
			WindowSetShowing(rp, isTactical)
		end
	end
	if isTactical then
		if DoesWindowNameExist(win .. "OuterEdge") then
			WindowSetTintColor(win .. "OuterEdge", 0, 0, 0)
			WindowSetAlpha(win .. "OuterEdge", 0.98)
		end
		if DoesWindowNameExist(win .. "BG") then
			WindowSetTintColor(win .. "BG", 9, 13, 20)
			WindowSetAlpha(win .. "BG", 0.96)
		end
	end
	if DoesWindowNameExist(win .. "NotoAccent") then
		WindowSetShowing(win .. "NotoAccent", isTactical)
		WindowSetDimensions(win .. "NotoAccent", 4, math.max(10, winH - 4))
	end
	if DoesWindowNameExist(win .. "TitleSep") then
		WindowSetShowing(win .. "TitleSep", isTactical)
		if isTactical then
			WindowClearAnchors(win .. "TitleSep")
			WindowAddAnchor(win .. "TitleSep", "topleft", win, "topleft", 64, 31)
			WindowSetDimensions(win .. "TitleSep", 206, 1)
			WindowSetTintColor(win .. "TitleSep", 60, 76, 98)
			WindowSetAlpha(win .. "TitleSep", 0.90)
		end
	end

	-- Portrait geometry (BUG-206: Giant 72px protruding medallion centered at (36,50) in Classic vs 54px in Tactical)
	local wellDiam = isTactical and 48 or 62
	local portDiam = isTactical and 44 or 58
	local ringDiam = isTactical and 54 or 72
	local portX    = isTactical and 9  or 5
	local portY    = isTactical and 8  or 19
	TargetWindow.PORT_DIAM = portDiam
	if DoesWindowNameExist(win .. "PortraitWell") then
		WindowClearAnchors(win .. "PortraitWell")
		WindowAddAnchor(win .. "PortraitWell", "topleft", win, "topleft", portX, portY)
		WindowSetDimensions(win .. "PortraitWell", wellDiam, wellDiam)
	end
	if DoesWindowNameExist(win .. "Portrait") then
		WindowSetDimensions(win .. "Portrait", portDiam, portDiam)
	end
	if DoesWindowNameExist(win .. "PortraitRing") then
		WindowClearAnchors(win .. "PortraitRing")
		WindowAddAnchor(win .. "PortraitRing", "center", win .. "PortraitWell", "center", 0, 0)
		WindowSetDimensions(win .. "PortraitRing", ringDiam, ringDiam)
		DynamicImageSetTextureDimensions(win .. "PortraitRing", 128, 128)
		DynamicImageSetTextureScale(win .. "PortraitRing", 1.0)
		DynamicImageSetTexture(win .. "PortraitRing", isTactical and "artemis_hud_ring_aa" or "artemis_hud_medallion_ring", 0, 0)
	end

	-- Compact top-right [Lock][X] button positions (unobtrusive 15x15 inside steel plate in Classic, 18x18 in Tactical)
	local btnSz = isTactical and 18 or 15
	local lockX = isTactical and 232 or 252
	local clrX  = isTactical and 252 or 269
	local btnY  = isTactical and 7   or 24
	if DoesWindowNameExist(win .. "LockBtn") then
		WindowClearAnchors(win .. "LockBtn")
		WindowAddAnchor(win .. "LockBtn", "topleft", win, "topleft", lockX, btnY)
		WindowSetDimensions(win .. "LockBtn", btnSz, btnSz)
	end
	if DoesWindowNameExist(win .. "ClearBtn") then
		WindowClearAnchors(win .. "ClearBtn")
		WindowAddAnchor(win .. "ClearBtn", "topleft", win, "topleft", clrX, btnY)
		WindowSetDimensions(win .. "ClearBtn", btnSz, btnSz)
		if DoesWindowNameExist(win .. "ClearBtnLabel") then
			WindowSetDimensions(win .. "ClearBtnLabel", btnSz - 2, btnSz - 2)
		end
	end

	-- HP Bar geometry (20px at y=51 in Classic vs oversized 24px at y=34 in Tactical)
	local barX = isTactical and 64  or 74
	local barY = isTactical and 34  or 51
	local barW = isTactical and 206 or 204
	local barH = isTactical and 24  or 20
	TargetWindow.BAR_MAX_W = barW - 2
	TargetWindow.BAR_H     = barH - 2
	if DoesWindowNameExist(win .. "HPBox") then
		WindowClearAnchors(win .. "HPBox")
		WindowAddAnchor(win .. "HPBox", "topleft", win, "topleft", barX, barY)
		WindowSetDimensions(win .. "HPBox", barW, barH)
	end

	TargetWindow.SetScalePct(TargetWindow.GetScalePct())
end

function TargetWindow.GetScalePct()
	local pct = tonumber(CombatHUD.GetSetting("TargetHUDScalePct")) or 100
	if pct < 50 or pct > 110 then pct = 100 end
	return pct
end

function TargetWindow.SetScalePct(pct)
	pct = math.max(50, math.min(110, math.floor((tonumber(pct) or 100) + 0.5)))
	CombatHUD.SetSetting("TargetHUDScalePct", pct)
	local win = TargetWindow.WindowName
	if DoesWindowNameExist(win) then
		local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local winScale = baseScale * (pct / 100.0)
		WindowSetScale(win, winScale)
		if DoesWindowNameExist(win .. "HPBox") then
			WindowSetScale(win .. "HPBox", winScale)
		end
		local isTactical = (TargetWindow.GetStyleMode() == "tactical")

		local scDist = 0.76
		local distLbl = win .. "DistText"
		if DoesWindowNameExist(distLbl) then
			local dW = math.floor((isTactical and 40 or 186) / scDist + 0.5)
			local dH = math.max(22, math.floor(20 / scDist + 0.5))
			WindowClearAnchors(distLbl)
			if isTactical then
				WindowAddAnchor(distLbl, "topleft", win, "topleft", 190, 8)
				if LabelSetTextAlign then pcall(LabelSetTextAlign, distLbl, "rightcenter") end
			else
				-- BUG-206 / BUG-210: Floating Distance centered cleanly ABOVE the steel frame (y=1 inside 290x88 transparent parent!)
				WindowAddAnchor(distLbl, "topleft", win, "topleft", 74, 1)
				if LabelSetTextAlign then pcall(LabelSetTextAlign, distLbl, "center") end
			end
			WindowSetDimensions(distLbl, dW, dH)
			WindowSetScale(distLbl, winScale * scDist)
			WindowSetAlpha(distLbl, 1.0)
			WindowSetShowing(distLbl, true)
		end

		local scVal = isTactical and 0.92 or 0.82
		local valLbl = win .. "HPBoxValText"
		if DoesWindowNameExist(valLbl) then
			-- BUG-210: Direct child of HPBox anchored center->center for zero bar occlusion at all scales
			local barW = isTactical and 206 or 204
			local barH = isTactical and 24  or 20
			local vW = math.floor(barW / scVal + 0.5)
			local vH = math.max(24, math.floor((barH + 6) / scVal + 0.5))
			WindowClearAnchors(valLbl)
			WindowAddAnchor(valLbl, "center", win .. "HPBox", "center", 0, 0)
			WindowSetDimensions(valLbl, vW, vH)
			WindowSetScale(valLbl, winScale * scVal)
			WindowSetAlpha(valLbl, 1.0)
			WindowSetShowing(valLbl, true)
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
	local isTactical = (TargetWindow.GetStyleMode() == "tactical")
	local sig = string.format("%s:%d:%d:%d", isTactical and "T" or "C", notoCol.r or 156, notoCol.g or 163, notoCol.b or 175)
	if TargetWindow.LastFrameColSig == sig then return end
	TargetWindow.LastFrameColSig = sig

	if DoesWindowNameExist(win .. "Border") then
		if isTactical then
			WindowSetTintColor(win .. "Border", 74, 88, 108)
			WindowSetAlpha(win .. "Border", 1.0)
		else
			-- Plan 2: Steel blue-grey bevel frame (keeps plate calm while medallion ring glows with notoriety)
			WindowSetTintColor(win .. "Border", 92, 118, 148)
			WindowSetAlpha(win .. "Border", 1.0)
		end
	end
	if DoesWindowNameExist(win .. "InnerGlow") then
		WindowSetTintColor(win .. "InnerGlow", 138, 166, 198)
		WindowSetAlpha(win .. "InnerGlow", isTactical and 0.22 or 0.34)
	end
	if DoesWindowNameExist(win .. "NotoAccent") then
		WindowSetTintColor(win .. "NotoAccent", notoCol.r, notoCol.g, notoCol.b)
		WindowSetAlpha(win .. "NotoAccent", 0.98)
	end
	if DoesWindowNameExist(win .. "PortraitRing") then
		WindowSetTintColor(win .. "PortraitRing", notoCol.r, notoCol.g, notoCol.b)
		WindowSetAlpha(win .. "PortraitRing", 1.0)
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

-- BUG-581: Session/character-switch stale target prevention helpers
function TargetWindow.ResetSessionCaches()
	TargetWindow.PreviousTargets    = {}
	TargetWindow.KnownPlayers       = {}
	TargetWindow.KnownTamable       = {}
	TargetWindow.FullOPLNameCache   = {}
	TargetWindow._FullOPLCacheCnt   = 0
	TargetWindow.PendingOPLNameId   = 0
	TargetWindow.LastPolledTargetId = 0
end

function TargetWindow.IsTargetEntityValid(tid, tType)
	tid = tonumber(tid) or 0
	if tid == 0 then return false end
	tType = tonumber(tType) or 0
	if tType == TargetWindow.MOBILE_TYPE then
		if type(IsMobile) == "function" then
			local ok, res = pcall(IsMobile, tid)
			if ok and res ~= true then return false end
		end
	elseif tType == TargetWindow.OBJECT_TYPE or tType == TargetWindow.CORPSE_TYPE then
		if type(IsValidObject) == "function" then
			local ok, res = pcall(IsValidObject, tid)
			if ok and res ~= true then return false end
		end
	end
	return true
end

function TargetWindow.ForceClearStaleTarget(clearCaches)
	if clearCaches then
		TargetWindow.ResetSessionCaches()
	end
	if SmartTarget and SmartTarget.ClearTarget then
		pcall(SmartTarget.ClearTarget)
	else
		if HandleSingleLeftClkTarget then
			pcall(HandleSingleLeftClkTarget, 0)
		end
		if WindowData and WindowData.CurrentTarget then
			WindowData.CurrentTarget.TargetId     = 0
			WindowData.CurrentTarget.TargetType   = 0
			WindowData.CurrentTarget.HasTarget    = false
			WindowData.CurrentTarget.HasPaperdoll = false
		end
		if TargetWindow.ClearPreviousTarget then
			pcall(TargetWindow.ClearPreviousTarget)
		end
	end
	TargetWindow.LastPolledTargetId = 0
	if TargetWindow.WindowName and DoesWindowNameExist(TargetWindow.WindowName) then
		WindowSetShowing(TargetWindow.WindowName, false)
	end
end

function TargetWindow.Shutdown()
	-- Record last active character ID before teardown so next login can detect character switch
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 then
		_G._ArtemisLastSessionPlayerId = pid
	end

	-- Keep target intact across intentional same-character /reloadui
	if _G._ArtemisTargetKeepOnReload == true then
		return
	end

	-- R-01-82 safety: NEVER call C++ UnregisterWindowData / HandleSingleLeftClkTarget during Interface.Shutdown()
	if WindowData and WindowData.CurrentTarget then
		WindowData.CurrentTarget.TargetId     = 0
		WindowData.CurrentTarget.TargetType   = 0
		WindowData.CurrentTarget.HasTarget    = false
		WindowData.CurrentTarget.HasPaperdoll = false
	end

	TargetWindow.TargetId              = 0
	TargetWindow.TargetType            = 0
	TargetWindow.HasTarget             = false
	TargetWindow.CurrentCreature       = nil
	TargetWindow.RegisteredPaperdollId = nil
	TargetWindow.LastDist              = -999
	TargetWindow.LastUsingPaperdollTex = false
	TargetWindow.PortraitRetryTicks    = 0
	TargetWindow.LastNameW             = nil
	TargetWindow.LastNameCol           = nil
	TargetWindow.LastFillW             = -1
	TargetWindow.LastHPValStr          = nil
	TargetWindow.LastFrameColSig       = nil
	TargetWindow._SyncHpCur            = nil
	TargetWindow._SyncHpMax            = nil
	TargetWindow._SyncHpDead           = nil
	TargetWindow._SyncHpVis            = nil
	TargetWindow._SyncHpNoto           = nil
	TargetWindow.ResetSessionCaches()

	if TargetWindow.WindowName and DoesWindowNameExist(TargetWindow.WindowName) then
		WindowSetShowing(TargetWindow.WindowName, false)
	end
end

function TargetWindow.Initialize()
	-- BUG-581: Consume one-shot /reloadui keep flag at startup
	local keepOnReload = (_G._ArtemisTargetKeepOnReload == true)
	_G._ArtemisTargetKeepOnReload = nil
	TargetWindow._BootKeepOnReload   = keepOnReload
	TargetWindow._SessionCharChecked = false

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
		UI.Anchor(win, "topleft", "Root", "topleft", 420, 52)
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
		isScaleLocked = function()
			return CombatHUD.GetSetting("TargetLocked") == true
		end,
		onCtrlWheel = function(_, delta)
			local nextPct = UI.StepChoiceValue(TargetWindow.GetScalePct(), TargetWindow.SCALE_PRESETS, delta)
			if nextPct then
				TargetWindow.SetScalePct(nextPct)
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

	-- Fixed Modern Flat Dark Plate & Circular Well / Soft-Bloom Ring Setup
	if DoesWindowNameExist(win .. "BG") then
		WindowSetTintColor(win .. "BG", 12, 16, 23)
		WindowSetAlpha(win .. "BG", 0.95)
	end
	if DoesWindowNameExist(win .. "PortraitWell") then
		WindowSetDimensions(win .. "PortraitWell", 56, 56)
		DynamicImageSetTextureDimensions(win .. "PortraitWell", 128, 128)
		DynamicImageSetTextureScale(win .. "PortraitWell", 1.0)
		DynamicImageSetTexture(win .. "PortraitWell", "artemis_hud_circle_aa", 0, 0)
		WindowSetTintColor(win .. "PortraitWell", 11, 15, 22)
		WindowSetAlpha(win .. "PortraitWell", 1.0)
	end
	if DoesWindowNameExist(win .. "PortraitRing") then
		WindowClearAnchors(win .. "PortraitRing")
		WindowAddAnchor(win .. "PortraitRing", "center", win .. "PortraitWell", "center", 0, 0)
		WindowSetDimensions(win .. "PortraitRing", 64, 64)
		DynamicImageSetTextureDimensions(win .. "PortraitRing", 128, 128)
		DynamicImageSetTextureScale(win .. "PortraitRing", 1.0)
		DynamicImageSetTexture(win .. "PortraitRing", "artemis_hud_ring_aa", 0, 0)
		WindowSetShowing(win .. "PortraitRing", true)
	end

	TargetWindow.LastBarPalette  = nil
	TargetWindow.LastFrameColSig = nil
	TargetWindow.LastFillW       = -1
	TargetWindow.LastHPValStr    = nil
	TargetWindow._SyncHpCur      = nil
	TargetWindow._SyncHpMax      = nil
	TargetWindow._SyncHpDead     = nil
	TargetWindow._SyncHpVis      = nil
	TargetWindow._SyncHpNoto     = nil
	TargetWindow._InUpdateMobile = false
	TargetWindow.ApplyBarPalette("normal")

	-- Header Position Lock Pin Button (18x18 compact dark)
	UI.CreateIconButton(win, win .. "LockBtn", {
		icon     = "ui_icon_pos_unlocked",
		iconSize = 13,
		x        = 232,
		y        = 7,
		width    = 18,
		height   = 18,
		style    = "ghost",
		noStripe = true,
		bg       = { r = 20, g = 27, b = 40, a = 0.92 },
		border   = { r = 71, g = 85, b = 105, a = 0.92 },
		onClick  = function()
			TargetWindow.ToggleLock()
		end,
	})

	-- Header Close / Clear Button [×] (18x18 compact dark red)
	UI.CreateButton(win, win .. "ClearBtn", {
		text      = "×",
		x         = 252,
		y         = 7,
		width     = 18,
		height    = 18,
		style     = "ghost",
		noStripe  = true,
		bg        = { r = 35, g = 18, b = 22, a = 0.92 },
		border    = { r = 127, g = 29, b = 29, a = 0.95 },
		textColor = { r = 248, g = 160, b = 160 },
		fontScale = 0.78,
		tooltip   = "現在のターゲットを解除して閉じます",
		onClick   = function()
			if Actions and Actions.ClearTarget then
				Actions.ClearTarget()
			else
				TargetWindow.ClearPreviousTarget()
				WindowSetShowing(win, false)
			end
		end,
	})

	if DoesWindowNameExist(win .. "Name2Text") then
		WindowSetShowing(win .. "Name2Text", false)
	end

	TargetWindow.ApplyLockState()
	TargetWindow.ApplyStyleLayout()
	TargetWindow.ApplyFrameColors(TargetWindow.NotorietyFrameColors[1])
	WindowSetShowing(win, false)

	-- BUG-581: Prevent stale target carry-over across logout / character switch / disconnect
	local curPlayerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local lastPid     = tonumber(_G._ArtemisLastSessionPlayerId) or 0
	local charSwitched = (curPlayerId > 0 and lastPid > 0 and curPlayerId ~= lastPid)
	if curPlayerId > 0 then
		_G._ArtemisLastSessionPlayerId = curPlayerId
		TargetWindow._SessionCharChecked = true
	end

	if not keepOnReload or charSwitched then
		TargetWindow.ResetSessionCaches()
	end

	local rawTid  = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
	local rawType = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetType)) or 0
	if rawTid ~= 0 then
		if (not keepOnReload) or charSwitched or (not TargetWindow.IsTargetEntityValid(rawTid, rawType)) then
			TargetWindow.ForceClearStaleTarget(not keepOnReload or charSwitched)
		else
			TargetWindow.UpdateTarget()
		end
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
	TargetWindow.LastFillW = -1
	TargetWindow.LastHPValStr = nil
	TargetWindow.LastFrameColSig = nil
	TargetWindow._SyncHpCur = nil
	TargetWindow._SyncHpMax = nil
	TargetWindow._SyncHpDead = nil
	TargetWindow._SyncHpVis = nil
	TargetWindow._SyncHpNoto = nil

	if prevId and prevId ~= 0 then
		if prevType == TargetWindow.MOBILE_TYPE then
			if MobileHealthBar and MobileHealthBar.hasWindow[prevId] then
				MobileHealthBar.RefreshTargetHighlight(prevId)
			end
			local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
			local isParty = (PartyHealthBar and PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(prevId)) or false
			local ownedName   = TargetWindow.OwnedMobileNameRef and TargetWindow.OwnedMobileNameRef[prevId]
			local ownedStatus = TargetWindow.OwnedMobileStatusRef and TargetWindow.OwnedMobileStatusRef[prevId]
			local ownedHbCol  = TargetWindow.OwnedHealthBarColorRef and TargetWindow.OwnedHealthBarColorRef[prevId]
			local ownedProps  = TargetWindow.OwnedItemPropsRef and TargetWindow.OwnedItemPropsRef[prevId]
			if TargetWindow.OwnedMobileNameRef then TargetWindow.OwnedMobileNameRef[prevId] = nil end
			if TargetWindow.OwnedMobileStatusRef then TargetWindow.OwnedMobileStatusRef[prevId] = nil end
			if TargetWindow.OwnedHealthBarColorRef then TargetWindow.OwnedHealthBarColorRef[prevId] = nil end
			if TargetWindow.OwnedItemPropsRef then TargetWindow.OwnedItemPropsRef[prevId] = nil end
			if TargetWindow.PendingOPLNameId == prevId then TargetWindow.PendingOPLNameId = 0 end
			if ownedProps and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.Type then
				if WindowData.ItemProperties.CurrentHover ~= prevId then
					pcall(UnregisterWindowData, WindowData.ItemProperties.Type, prevId)
				end
			end

			if prevId ~= playerId and not isParty then
				local hasOverhead = (OverheadText and OverheadText.ActiveIdList and OverheadText.ActiveIdList[prevId] == true)
					or DoesWindowNameExist("OverheadTextWindow_" .. tostring(prevId))
					or (OverheadBar and OverheadBar.HasWindow and OverheadBar.HasWindow(prevId))
				local hasMhb = (MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[prevId] == true) or false
				if ownedName then
					if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileNameToGC then
						Artemis.DataStore.HandOffMobileNameToGC(prevId, true)
					elseif not hasOverhead and not hasMhb then
						pcall(UnregisterWindowData, WindowData.MobileName.Type, prevId)
					end
				end
				if ownedStatus then
					if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileStatusToGC then
						Artemis.DataStore.HandOffMobileStatusToGC(prevId, true)
					elseif not (OverheadText and OverheadText.NeedsMobileStatus and OverheadText.NeedsMobileStatus(prevId)) and not hasMhb then
						pcall(UnregisterWindowData, WindowData.MobileStatus.Type, prevId)
					end
				end
				if ownedHbCol and not (OverheadText and OverheadText.NeedsMobileStatus and OverheadText.NeedsMobileStatus(prevId)) and not hasMhb then
					pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, prevId)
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
				-- [BUG-641] Never unregister MobileStatus if still protected by an open bar / pet / on-screen mobile
				local dsProt = Artemis and Artemis.DataStore and Artemis.DataStore.IsMobileProtected and Artemis.DataStore.IsMobileProtected(prevId)
				if not dsProt then
					pcall(UnregisterWindowData, WindowData.MobileStatus.Type, prevId)
				end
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
		local diam = TargetWindow.PORT_DIAM or 50
		WindowSetDimensions(pWin, diam, diam)
		if CircleImageSetTextureScale then
			pcall(CircleImageSetTextureScale, pWin, diam / 56.0)
		end
		if CircleImageSetTexture then
			pcall(CircleImageSetTexture, pWin, "target_portrait", 32, 32)
		end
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
	local diam = TargetWindow.PORT_DIAM or 50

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
				local isLeg = tonumber(textureData.IsLegacy) or 0
				local xOff  = tonumber(textureData.xOffset) or 0
				local yOff  = tonumber(textureData.yOffset) or 0
				local ox, oy, sc
				if isLeg == 1 then
					ox = -88 - xOff
					oy = 14 - yOff
					sc = diam / 58.0
				else
					ox = -11 - xOff
					oy = -191 - yOff
					sc = diam / 104.0
				end
				WindowSetDimensions(pWin, diam, diam)
				if CircleImageSetTextureScale then
					pcall(CircleImageSetTextureScale, pWin, sc)
				end
				if CircleImageSetTexture then
					pcall(CircleImageSetTexture, pWin, "paperdoll_texture" .. tostring(id), ox, oy)
				end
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
	if SmartTarget and SmartTarget.IsClearingTarget then return end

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
		if WindowGetShowing(win) then
			WindowSetShowing(win, false)
		end
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.OnCurrentTargetUpdated then
			Artemis.MobileArrow.OnCurrentTargetUpdated()
		end
		return
	end

	TargetWindow.LastPolledTargetId = newId
	TargetWindow.TargetId = newId
	TargetWindow.TargetType = tType
	TargetWindow.HasTarget = true
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.OnCurrentTargetUpdated then
		Artemis.MobileArrow.OnCurrentTargetUpdated()
	end
	if not WindowGetShowing(win) then
		WindowSetShowing(win, true)
	end

	if tType == TargetWindow.MOBILE_TYPE then
		TargetWindow.OwnedMobileNameRef     = TargetWindow.OwnedMobileNameRef or {}
		TargetWindow.OwnedMobileStatusRef   = TargetWindow.OwnedMobileStatusRef or {}
		TargetWindow.OwnedHealthBarColorRef = TargetWindow.OwnedHealthBarColorRef or {}
		if not (WindowData.MobileName and WindowData.MobileName[newId]) then
			if Artemis and Artemis.DataStore and Artemis.DataStore.EnsureMobileNamePopulated then
				local _, didReg = Artemis.DataStore.EnsureMobileNamePopulated(newId)
				if didReg then
					TargetWindow.OwnedMobileNameRef[newId] = true
				end
			else
				pcall(RegisterWindowData, WindowData.MobileName.Type, newId)
				TargetWindow.OwnedMobileNameRef[newId] = true
			end
		end
		if not TargetWindow.OwnedMobileStatusRef[newId] then
			pcall(RegisterWindowData, WindowData.MobileStatus.Type, newId)
			TargetWindow.OwnedMobileStatusRef[newId] = true
		end
		if not TargetWindow.OwnedHealthBarColorRef[newId] then
			pcall(RegisterWindowData, WindowData.HealthBarColor.Type, newId)
			TargetWindow.OwnedHealthBarColorRef[newId] = true
		end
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

local function UpdateMobileCore()
	local id = tonumber(TargetWindow.TargetId) or 0
	local win = TargetWindow.WindowName
	if id == 0 or not DoesWindowNameExist(win) then return end

	-- Refresh portrait if target paperdoll texture just became available
	local hasPd = WindowData and WindowData.CurrentTarget and (WindowData.CurrentTarget.HasPaperdoll == true or WindowData.CurrentTarget.HasPaperdoll == 1)
	if not TargetWindow.LastUsingPaperdollTex and hasPd then
		if SystemData and SystemData.PaperdollTexture and SystemData.PaperdollTexture[id] ~= nil then
			pcall(TargetWindow.UpdatePortraitOrIcon, id, TargetWindow.MOBILE_TYPE)
		end
	end

	local notoIdx = (MobileHealthBar and MobileHealthBar.GetNotorietyIndex and MobileHealthBar.GetNotorietyIndex(id)) or 1
	local textCol = (notoIdx == 2 and TargetWindow.InnocentNameColor)
		or NameColor.TextColors[notoIdx]
		or NameColor.TextColors[1]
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
		local okRes, resolved = pcall(TargetWindow.ResolveFullMobileName, id, mobNameW)
		if okRes and resolved and wstring.len(resolved) > 0 then
			mobNameW = resolved
		end
		if Artemis and Artemis.ResolvePlayerStreamerAlias then
			mobNameW = Artemis.ResolvePlayerStreamerAlias(mobNameW, id)
		end
		if Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.Resolve then
			mobNameW = Artemis.MonsterNameReplacer.Resolve(mobNameW, id, "targethud", false)
		end
		pcall(TargetWindow.SetTargetName, win, mobNameW, textCol.r, textCol.g, textCol.b)
	end

	local rawMs = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[id]
	local mData = rawMs
		or (Interface and Interface.GetMobileData and Interface.GetMobileData(id, true))
	local rawMaxHp = (mData and tonumber(mData.MaxHealth)) or 0
	local curHealth = (mData and tonumber(mData.CurrentHealth)) or 100
	local maxHealth = (mData and tonumber(mData.MaxHealth)) or 100
	local TF = Artemis and Artemis.TargetFilter
	local isDead
	if TF and TF.IsMobileTrulyDead then
		isDead = TF.IsMobileTrulyDead(id, mData)
	else
		isDead = (mData and mData.IsDead == true) or false
	end
	-- [BUG-643] Protect dead own pets from flashing fake 100% red bar when MobileStatus is 0/0 placeholder
	if not isDead and rawMaxHp <= 0 and MobileHealthBar and MobileHealthBar.IsKnownDeadPet and MobileHealthBar.IsKnownDeadPet(id) then
		isDead = true
	end
	-- BUG-421: Unreceived HP placeholder (MaxHealth <= 0) while alive -> full 100/100 bar
	if not isDead and rawMaxHp <= 0 then
		curHealth = 100
		maxHealth = 100
	elseif maxHealth <= 0 then
		maxHealth = 100
	end

	local pct = 0
	if not isDead then
		pct = math.max(0, math.min(100, math.floor((curHealth / maxHealth) * 100 + 0.5)))
	else
		curHealth = 0
	end
	if HotbarSystem then
		HotbarSystem.CurrentTargLife = (not isDead and pct <= 0) and 1 or pct
	end

	local visualState = 0
	if Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileVisualState then
		visualState = Artemis.DataStore.GetMobileVisualState(id)
	elseif WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[id] then
		visualState = tonumber(WindowData.HealthBarColor[id].VisualStateId) or 0
	end
	local isInvul = (notoIdx == NameColor.Notoriety.INVULNERABLE)

	local palKind = "normal"
	if visualState == 1 then
		palKind = "poison"
	elseif visualState == 2 or isInvul then
		palKind = "mortal"
	end
	TargetWindow.ApplyBarPalette(palKind)

	local W = (Artemis and Artemis.W) or StringToWString
	local isTactical = (TargetWindow.GetStyleMode() == "tactical")
	local hasRealHP = (maxHealth ~= 255 and maxHealth ~= 100 and maxHealth ~= 25)
	local isSubPctAlive = (not isDead) and (not isInvul) and (curHealth <= 0)
	local baseVal
	if isDead then
		baseVal = "0% (DEAD)"
	elseif isInvul then
		baseVal = "100% (INVUL)"
		curHealth = maxHealth
	elseif isSubPctAlive then
		local lowLabel = (maxHealth == 25) and "<4%" or "<1%"
		baseVal = isTactical and lowLabel or ("Health: " .. lowLabel)
	elseif isTactical then
		if hasRealHP then
			baseVal = string.format("%d%%  %d/%d", pct, curHealth, maxHealth)
		else
			baseVal = tostring(pct) .. "%"
		end
	else
		if hasRealHP then
			baseVal = string.format("Health: %d%% (%d/%d)", pct, curHealth, maxHealth)
		else
			baseVal = string.format("Health: %d%%", pct)
		end
	end

	local valW
	if not isDead and not isInvul and visualState == 1 then
		valW = W(baseVal) .. W(" (毒)")
	elseif not isDead and not isInvul and visualState == 2 then
		valW = W(baseVal) .. W(" (モータル)")
	else
		valW = W(baseVal)
	end

	local fillCur = isSubPctAlive and math.max(0.5, maxHealth * 0.025) or curHealth
	TargetWindow.UpdateBarFill(fillCur, maxHealth)
	local valSig = palKind .. ":" .. baseVal
	if TargetWindow.LastHPValStr ~= valSig then
		TargetWindow.LastHPValStr = valSig
		TargetWindow.SetOutlinedLabel(win, "HPVal", valW, 255, 255, 255, false)
	end

	-- BUG-449: Cache raw numeric MobileStatus fields for O(1) FastTick diff sync (zero allocation)
	TargetWindow._SyncHpCur  = (rawMs and tonumber(rawMs.CurrentHealth)) or -1
	TargetWindow._SyncHpMax  = (rawMs and tonumber(rawMs.MaxHealth)) or -1
	TargetWindow._SyncHpDead = (rawMs and rawMs.IsDead == true) and 1 or 0
	TargetWindow._SyncHpVis  = visualState or 0
	TargetWindow._SyncHpNoto = notoIdx or 0
end

function TargetWindow.UpdateMobile()
	if TargetWindow._InUpdateMobile then return end
	TargetWindow._InUpdateMobile = true
	pcall(UpdateMobileCore)
	TargetWindow._InUpdateMobile = false
end

TargetWindow.UpdateStatus = TargetWindow.UpdateMobile

function TargetWindow.UpdateObjectOrCorpse(id, tag)
	local win = TargetWindow.WindowName
	if not DoesWindowNameExist(win) then return end

	TargetWindow.UpdateDistance(true)

	local obj = WindowData.ObjectInfo and WindowData.ObjectInfo[id]
	local nameW = (obj and obj.name and wstring.len(obj.name) > 0) and obj.name or Artemis.W(tag)
	if Artemis and Artemis.RepairUtf8MojibakeW then
		nameW = Artemis.RepairUtf8MojibakeW(nameW)
	end
	if tag == "CORPSE" and Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.Resolve then
		nameW = Artemis.MonsterNameReplacer.Resolve(nameW, id, "targethud", true)
	end

	local isCorpse = (tag == "CORPSE")
	local nameCol  = isCorpse and { r = 200, g = 208, b = 220 } or { r = 250, g = 204, b = 21 }
	local frameCol = isCorpse and TargetWindow.NotorietyFrameColors[1] or TargetWindow.NotorietyFrameColors[8]
	TargetWindow.SetTargetName(win, nameW, nameCol.r, nameCol.g, nameCol.b)
	TargetWindow.ApplyFrameColors(frameCol)

	TargetWindow.ApplyBarPalette(isCorpse and "corpse" or "object")
	TargetWindow.UpdateBarFill(100, 100)
	local valSig = "tag:" .. tostring(tag)
	if TargetWindow.LastHPValStr ~= valSig then
		TargetWindow.LastHPValStr = valSig
		TargetWindow.SetOutlinedLabel(win, "HPVal", tag, 255, 255, 255, false)
	end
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
				local isTactical = (TargetWindow.GetStyleMode() == "tactical")
				local dStr = isTactical and (tostring(dist) .. "m") or ("Distance: " .. tostring(dist))
				TargetWindow.SetOutlinedLabel(win, "Dist", dStr, 235, 242, 255, false)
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

local VENDOR_TITLE_KEYWORDS = {
	"the provisioner", "the mage", "the necromancer", "the blacksmith", "the tailor", "the tinker",
	"the carpenter", "the bowyer", "the jeweler", "the jeweller", "the alchemist", "the herbalist",
	"the scribe", "the butcher", "the baker", "the cook", "the innkeeper",
	"the tavernkeeper", "the barkeep", "the waiter", "the cobbler", "the furtrader",
	"the tanner", "the leatherworker", "the weaver", "the armourer", "the armorer", "the weaponsmith",
	"the shipwright", "the mapmaker", "the architect", "the real estate broker",
	"the bard", "the animal trainer", "the farmer", "the fisherman", "the glassblower",
	"the stonecrafter", "the beekeeper", "the variety dealer", "the mystic", "the artificer",
	"the guildmaster", "the guildmistress", "the instructor", "the veterinarian",
	"the rancher", "the miller", "themiller", "the vintner", "the healer", "the wandering healer",
	"the keeper of chivalry", "the arcanist", "the monk", "the fortune teller", "thefortune teller",
	"the hairstylist", "the custom hairstylist",
}

function TargetWindow.IsVendorNPC(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if mobileId == playerId then return false end
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId) then
		return false
	end
	if IsBanker and IsBanker(mobileId) then
		return false
	end
	-- [BUG-633] Hostile / attackable / criminal / enemy / murderer mobiles (e.g. red bosses) are NEVER vendor NPCs
	local notoIdx = (MobileHealthBar and MobileHealthBar.GetNotorietyIndex and MobileHealthBar.GetNotorietyIndex(mobileId)) or 1
	if NameColor and NameColor.Notoriety then
		if notoIdx == NameColor.Notoriety.CANATTACK
			or notoIdx == NameColor.Notoriety.CRIMINAL
			or notoIdx == NameColor.Notoriety.ENEMY
			or notoIdx == NameColor.Notoriety.MURDERER
		then
			return false
		end
	end
	if IsVendor and IsVendor(mobileId) then
		return true
	end
	if WindowData and WindowData.ObjectInfo then
		local obj = WindowData.ObjectInfo[mobileId]
		-- [BUG-633] UOSA returns sellContainerId == 0 (non-nil!) for normal mobiles; require strictly > 0
		if obj and ((tonumber(obj.sellContainerId) or 0) > 0 or (obj.shopName ~= nil and obj.shopName ~= L"")) then
			return true
		end
	end
	if notoIdx == NameColor.Notoriety.INVULNERABLE then
		local mobNameW = (WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].MobName)
			or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].MobName)
		if mobNameW and WStringToString then
			local sLow = string.lower(WStringToString(mobNameW) or "")
			for i = 1, #VENDOR_TITLE_KEYWORDS do
				if string.find(sLow, VENDOR_TITLE_KEYWORDS[i], 1, true) then
					return true
				end
			end
		end
		local propData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mobileId]
		if propData and propData.PropertiesList and WStringToString then
			for i = 1, #propData.PropertiesList do
				local pLine = propData.PropertiesList[i]
				if pLine then
					local pLow = string.lower(WStringToString(pLine) or "")
					for k = 1, #VENDOR_TITLE_KEYWORDS do
						if string.find(pLow, VENDOR_TITLE_KEYWORDS[k], 1, true) then
							return true
						end
					end
				end
			end
		end
	end
	return false
end

function TargetWindow.GetActionsList(mobileId)
	local items = {}
	if not ContextMenu or not ContextMenu.DefaultValues or not mobileId or mobileId == 0 then
		return items
	end
	local okBank, isBank = false, false
	if IsBanker then okBank, isBank = pcall(IsBanker, mobileId) end
	if okBank and isBank then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.OpenBankbox })
	elseif TargetWindow.IsVendorNPC(mobileId) then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.VendorBuy })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.VendorSell })
	end
	if IsBodDealer then
		local okBod, isBod = pcall(IsBodDealer, mobileId)
		if okBod and isBod then
			table.insert(items, { returnCode = ContextMenu.DefaultValues.BodRequest })
			table.insert(items, { returnCode = ContextMenu.DefaultValues.Bribe })
		end
	end
	local okParty, isParty = false, false
	if IsPartyMember then okParty, isParty = pcall(IsPartyMember, mobileId) end
	if okParty and isParty then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.RemovePartyMember })
	elseif IsPlayer then
		local okPl, isPl = pcall(IsPlayer, mobileId)
		if okPl and isPl then
			table.insert(items, { returnCode = ContextMenu.DefaultValues.AddPartyMember })
		end
	end
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId) then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetGuard })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetFollow })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetKill })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetStay })
		table.insert(items, { returnCode = ContextMenu.DefaultValues.PetStop })
	elseif TargetWindow.KnownTamable[mobileId] == true then
		table.insert(items, { returnCode = ContextMenu.DefaultValues.Tame })
	elseif TargetWindow.KnownTamable[mobileId] == nil and IsTamable then
		local okTm, isTm = pcall(IsTamable, mobileId)
		if okTm and isTm then
			table.insert(items, { returnCode = ContextMenu.DefaultValues.Tame })
		end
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
		elseif TargetWindow.IsVendorNPC(id) and ContextMenu and ContextMenu.RequestContextAction then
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
	local instId = tonumber(WindowData and WindowData.UpdateInstanceId)
	local tgtId = tonumber(TargetWindow.TargetId)
	if instId and tgtId and instId == tgtId then
		pcall(TargetWindow.UpdateMobile)
		if #TargetWindow.Buttons <= 0 then
			TargetWindow.UpdateButtons()
		end
	end
end

function TargetWindow.HandleUpdateNameEvent()
	local instId = tonumber(WindowData and WindowData.UpdateInstanceId)
	local tgtId = tonumber(TargetWindow.TargetId)
	if instId and tgtId and instId == tgtId then
		pcall(TargetWindow.UpdateMobile)
		if #TargetWindow.Buttons <= 0 then
			TargetWindow.UpdateButtons()
		end
	end
end

function TargetWindow.HandleTintHealthBarEvent()
	local instId = tonumber(WindowData and WindowData.UpdateInstanceId)
	local tgtId = tonumber(TargetWindow.TargetId)
	if instId and tgtId and instId == tgtId then
		pcall(TargetWindow.UpdateMobile)
	end
end

function TargetWindow.BuildSettingsSubMenuItems()
	local W = (Artemis and Artemis.W) or StringToWString
	local curPct = TargetWindow.GetScalePct()
	local curStyle = TargetWindow.GetStyleMode()
	local showBtns = (CombatHUD.GetSetting("ShowTargetButtons") == true)
	local isLocked = (CombatHUD.GetSetting("TargetLocked") == true)
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local items = {}

	table.insert(items, {
		str = W(((curStyle == "classic") and "★ " or "    ") .. (isEn and "Style: Neo Classic (Medallion & Top Dist)" or "スタイル: ネオ・クラシック（大径メダリオン＆上端距離）")),
		flags = 0,
		returnCode = 4321,
		param = "classic",
	})
	table.insert(items, {
		str = W(((curStyle == "tactical") and "★ " or "    ") .. (isEn and "Style: Tactical Sharp (Large HP)" or "スタイル: タクティカル・シャープ（特大HP＆発光バー）")),
		flags = 0,
		returnCode = 4322,
		param = "tactical",
	})

	if TargetWindow.TargetId ~= 0 then
		table.insert(items, {
			str = W("ターゲットのHPバーを引き抜く"),
			flags = 0,
			returnCode = 4301,
			param = TargetWindow.TargetId,
		})
		table.insert(items, {
			str = W("✎ モンスター名を日本語登録..."),
			flags = 0,
			returnCode = 4315,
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
	for i = 1, #TargetWindow.SCALE_PRESETS do
		local pct = TargetWindow.SCALE_PRESETS[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(items, {
			str = W(prefix .. "表示倍率: " .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = 4100 + pct,
			param = pct,
		})
	end
	return items
end

function TargetWindow.OnContextMenuSelection(returnCode, param)
	local code = tonumber(returnCode) or 0
	if code >= 4150 and code <= 4210 then
		TargetWindow.SetScalePct(code - 4100)
	elseif code > 4210 and code <= 4300 then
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
	elseif code == 4321 then
		TargetWindow.SetStyleMode("classic")
	elseif code == 4322 then
		TargetWindow.SetStyleMode("tactical")
	elseif code == 4301 and tonumber(param) and tonumber(param) > 0 then
		MobileHealthBar.CreateHealthBar(tonumber(param), "pinned")
	elseif code == 4302 and tonumber(param) and tonumber(param) > 0 then
		if ContextMenu and ContextMenu.RequestServerContextMenu then
			ContextMenu.RequestServerContextMenu(tonumber(param))
		elseif RequestContextMenu then
			RequestContextMenu(tonumber(param))
		end
	elseif code == 4315 then
		if Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.OpenRegisterDialogForObject then
			Artemis.MonsterNameReplacer.OpenRegisterDialogForObject(tonumber(param) or TargetWindow.TargetId, TargetWindow.LastNameW)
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
	local curStyle = TargetWindow.GetStyleMode()
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(((curStyle == "classic") and "★ " or "    ") .. (isEn and "Style: Neo Classic (Medallion & Top Dist)" or "スタイル: ネオ・クラシック（大径メダリオン＆上端距離）")),
		0, 4321, "classic", false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(((curStyle == "tactical") and "★ " or "    ") .. (isEn and "Style: Tactical Sharp (Large HP)" or "スタイル: タクティカル・シャープ（特大HP＆発光バー）")),
		0, 4322, "tactical", false
	)

	local scaleSub = {}
	for i = 1, #TargetWindow.SCALE_PRESETS do
		local pct = TargetWindow.SCALE_PRESETS[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(scaleSub, {
			str = W(prefix .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = 4100 + pct,
			param = pct,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ターゲットHUD 表示倍率 (" .. tostring(curPct) .. "%)"),
		0, 0, "null", false, scaleSub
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
			W("✎ モンスター名を日本語登録..."),
			0, 4315, TargetWindow.TargetId, false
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
	return (PartyHealthBar.hasWindow ~= nil and PartyHealthBar.hasWindow[mobileId] == true) or false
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
			if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileStatusToGC then
				Artemis.DataStore.HandOffMobileStatusToGC(prevId, true)
			else
				pcall(UnregisterWindowData, WindowData.MobileStatus.Type, prevId)
			end
			if Artemis and Artemis.DataStore and Artemis.DataStore.HandOffMobileNameToGC then
				Artemis.DataStore.HandOffMobileNameToGC(prevId, true)
			else
				pcall(UnregisterWindowData, WindowData.MobileName.Type, prevId)
			end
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
AdvancedBuff.GoodDirection = 5
AdvancedBuff.EvilDirection = 2
AdvancedBuff.SCALE_PRESETS = { 60, 70, 80, 90, 100, 110, 120, 130 }

AdvancedBuff.ReverseOrderGood = {}
AdvancedBuff.ReverseOrderEvil = {}
AdvancedBuff.TableOrderGood = {}
AdvancedBuff.TableOrderEvil = {}
AdvancedBuff.PrevIconsGood = 0
AdvancedBuff.PrevIconsEvil = 0

function AdvancedBuff.ApplyLockButtonTexture(windowName, isLocked)
	if type(windowName) ~= "string" or windowName == "" then return end
	if DoesWindowNameExist(windowName .. "Context") then
		WindowSetShowing(windowName .. "Context", false)
	end
	if DoesWindowNameExist(windowName .. "Lock") then
		WindowSetShowing(windowName .. "Lock", false)
	end
	local imgWin = windowName .. "Image"
	if DoesWindowNameExist(imgWin) then
		WindowSetTintColor(imgWin, 255, 255, 255)
		-- BUG-557: Raise locked alpha from 0.16 -> 0.42 so the L-arrow stays clearly visible over roofs/terrain
		WindowSetAlpha(imgWin, isLocked and 0.42 or 0.92)
	end
end

function AdvancedBuff.OnMouseOver()
	local activeName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if activeName ~= AdvancedBuff.WindowNameGood and activeName ~= AdvancedBuff.WindowNameEvil then
		return
	end
	local isGood = (activeName == AdvancedBuff.WindowNameGood)
	local isLocked = isGood and AdvancedBuff.GoodLocked or AdvancedBuff.EvilLocked
	local imgWin = activeName .. "Image"
	if DoesWindowNameExist(imgWin) then
		WindowSetAlpha(imgWin, isLocked and 0.85 or 1.0)
	end
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		local W = (Artemis and Artemis.W) or StringToWString
		local label = isGood and "バフ枠" or "デバフ枠"
		local tip = isLocked
			and (label .. "（位置ロック中）\n右クリックでロック解除・回転・倍率変更")
			or  (label .. "\n左ドラッグで移動 / 右クリックでロック・回転・倍率変更")
		Tooltips.CreateTextOnlyTooltip(activeName, W(tip))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function AdvancedBuff.OnMouseOverEnd()
	local activeName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if activeName == AdvancedBuff.WindowNameGood then
		AdvancedBuff.ApplyLockButtonTexture(activeName, AdvancedBuff.GoodLocked)
	elseif activeName == AdvancedBuff.WindowNameEvil then
		AdvancedBuff.ApplyLockButtonTexture(activeName, AdvancedBuff.EvilLocked)
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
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
	WindowSetOffsetFromParent(AdvancedBuff.WindowNameGood, 272, 52)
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
	WindowSetOffsetFromParent(AdvancedBuff.WindowNameEvil, 272, 100)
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
		AdvancedBuff.GoodDirection = tonumber(Interface.LoadNumber("AdvancedBuffGoodDirection", AdvancedBuff.GoodDirection)) or 5
		AdvancedBuff.EvilDirection = tonumber(Interface.LoadNumber("AdvancedBuffEvilDirection", AdvancedBuff.EvilDirection)) or 2
	end
	if AdvancedBuff.GoodDirection ~= 1 and AdvancedBuff.GoodDirection ~= 3 and AdvancedBuff.GoodDirection ~= 5 and AdvancedBuff.GoodDirection ~= 8 then
		AdvancedBuff.GoodDirection = 5
	end
	if AdvancedBuff.EvilDirection ~= 2 and AdvancedBuff.EvilDirection ~= 4 and AdvancedBuff.EvilDirection ~= 6 and AdvancedBuff.EvilDirection ~= 7 then
		AdvancedBuff.EvilDirection = 2
	end

	AdvancedBuff.UpdateDirections()
end

function AdvancedBuff.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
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
	-- BUG-557: Guard against invalid imported direction numbers (Good: 1/3/5/8 -> default 5, Evil: 2/4/6/7 -> default 2)
	local gDir = tonumber(AdvancedBuff.GoodDirection)
	if gDir ~= 1 and gDir ~= 3 and gDir ~= 5 and gDir ~= 8 then
		AdvancedBuff.GoodDirection = 5
	end
	local eDir = tonumber(AdvancedBuff.EvilDirection)
	if eDir ~= 2 and eDir ~= 4 and eDir ~= 6 and eDir ~= 7 then
		AdvancedBuff.EvilDirection = 2
	end

	-- GOOD (BUG-137: Modern Slim L-Rail A-2 18x72 + Soft-Bloom Node, 256x256 Atlas)
	local goodWin = AdvancedBuff.WindowNameGood
	if DoesWindowNameExist(goodWin) then
		local goodX, goodY = WindowGetOffsetFromParent(goodWin .. "Context")
		local img = goodWin .. "Image"
		if AdvancedBuff.GoodDirection == 1 then
			WindowSetDimensions(goodWin, 96, 66)
			DynamicImageSetTextureDimensions(img, 96, 40)
			WindowSetDimensions(img, 96, 40)
			DynamicImageSetTextureScale(img, 1.0)
			DynamicImageSetTexture(img, "ArtemisBuffArrowDock", 0, 0)
			WindowClearAnchors(img)
			WindowAddAnchor(img, "bottomright", goodWin, "bottomright", 0, 0)

			WindowClearAnchors(goodWin .. "Context")
			WindowAddAnchor(goodWin .. "Context", "bottomright", goodWin, "bottomright", -6, -6)
			WindowSetTintColor(img, 255, 255, 255)
		elseif AdvancedBuff.GoodDirection == 3 then
			WindowSetDimensions(goodWin, 66, 96)
			DynamicImageSetTextureDimensions(img, 40, 96)
			WindowSetDimensions(img, 40, 96)
			DynamicImageSetTextureScale(img, 1.0)
			DynamicImageSetTexture(img, "ArtemisBuffArrowDock", 0, 92)
			WindowClearAnchors(img)
			WindowAddAnchor(img, "bottomleft", goodWin, "bottomleft", 0, 0)

			WindowClearAnchors(goodWin .. "Context")
			WindowAddAnchor(goodWin .. "Context", "bottomleft", goodWin, "bottomleft", 6, -6)
			WindowSetTintColor(img, 255, 255, 255)
		elseif AdvancedBuff.GoodDirection == 5 then
			WindowSetDimensions(goodWin, 96, 66)
			DynamicImageSetTextureDimensions(img, 96, 40)
			WindowSetDimensions(img, 96, 40)
			DynamicImageSetTextureScale(img, 1.0)
			DynamicImageSetTexture(img, "ArtemisBuffArrowDock", 100, 0)
			WindowClearAnchors(img)
			WindowAddAnchor(img, "topleft", goodWin, "topleft", 0, 0)

			WindowClearAnchors(goodWin .. "Context")
			WindowAddAnchor(goodWin .. "Context", "topleft", goodWin, "topleft", 6, 6)
			WindowSetTintColor(img, 255, 255, 255)
		elseif AdvancedBuff.GoodDirection == 8 then
			WindowSetDimensions(goodWin, 66, 96)
			DynamicImageSetTextureDimensions(img, 40, 96)
			WindowSetDimensions(img, 40, 96)
			DynamicImageSetTextureScale(img, 1.0)
			DynamicImageSetTexture(img, "ArtemisBuffArrowDock", 44, 92)
			WindowClearAnchors(img)
			WindowAddAnchor(img, "topright", goodWin, "topright", 0, 0)

			WindowClearAnchors(goodWin .. "Context")
			WindowAddAnchor(goodWin .. "Context", "topright", goodWin, "topright", -6, 6)
			WindowSetTintColor(img, 255, 255, 255)
		end

		AdvancedBuff.ApplyLockButtonTexture(goodWin, AdvancedBuff.GoodLocked)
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

	-- EVIL (BUG-137: Modern Slim L-Rail A-2 18x72 + Soft-Bloom Node, 256x256 Atlas)
	local evilWin = AdvancedBuff.WindowNameEvil
	if DoesWindowNameExist(evilWin) then
		local evilX, evilY = WindowGetOffsetFromParent(evilWin .. "Context")
		local img = evilWin .. "Image"
		if AdvancedBuff.EvilDirection == 2 then
			WindowSetDimensions(evilWin, 96, 66)
			DynamicImageSetTextureDimensions(img, 96, 40)
			WindowSetDimensions(img, 96, 40)
			DynamicImageSetTextureScale(img, 1.0)
			DynamicImageSetTexture(img, "ArtemisBuffArrowDock", 0, 44)
			WindowClearAnchors(img)
			WindowAddAnchor(img, "bottomleft", evilWin, "bottomleft", 0, 0)

			WindowClearAnchors(evilWin .. "Context")
			WindowAddAnchor(evilWin .. "Context", "bottomleft", evilWin, "bottomleft", 6, -6)
			WindowSetTintColor(img, 255, 255, 255)
		elseif AdvancedBuff.EvilDirection == 4 then
			WindowSetDimensions(evilWin, 66, 96)
			DynamicImageSetTextureDimensions(img, 40, 96)
			WindowSetDimensions(img, 40, 96)
			DynamicImageSetTextureScale(img, 1.0)
			DynamicImageSetTexture(img, "ArtemisBuffArrowDock", 88, 92)
			WindowClearAnchors(img)
			WindowAddAnchor(img, "bottomright", evilWin, "bottomright", 0, 0)

			WindowClearAnchors(evilWin .. "Context")
			WindowAddAnchor(evilWin .. "Context", "bottomright", evilWin, "bottomright", -6, -6)
			WindowSetTintColor(img, 255, 255, 255)
		elseif AdvancedBuff.EvilDirection == 6 then
			WindowSetDimensions(evilWin, 96, 66)
			DynamicImageSetTextureDimensions(img, 96, 40)
			WindowSetDimensions(img, 96, 40)
			DynamicImageSetTextureScale(img, 1.0)
			DynamicImageSetTexture(img, "ArtemisBuffArrowDock", 100, 44)
			WindowClearAnchors(img)
			WindowAddAnchor(img, "topright", evilWin, "topright", 0, 0)

			WindowClearAnchors(evilWin .. "Context")
			WindowAddAnchor(evilWin .. "Context", "topright", evilWin, "topright", -6, 6)
			WindowSetTintColor(img, 255, 255, 255)
		elseif AdvancedBuff.EvilDirection == 7 then
			WindowSetDimensions(evilWin, 66, 96)
			DynamicImageSetTextureDimensions(img, 40, 96)
			WindowSetDimensions(img, 40, 96)
			DynamicImageSetTextureScale(img, 1.0)
			DynamicImageSetTexture(img, "ArtemisBuffArrowDock", 132, 92)
			WindowClearAnchors(img)
			WindowAddAnchor(img, "topleft", evilWin, "topleft", 0, 0)

			WindowClearAnchors(evilWin .. "Context")
			WindowAddAnchor(evilWin .. "Context", "topleft", evilWin, "topleft", 6, 6)
			WindowSetTintColor(img, 255, 255, 255)
		end

		AdvancedBuff.ApplyLockButtonTexture(evilWin, AdvancedBuff.EvilLocked)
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

	-- 1. Quick 90-degree rotate + explicit 4-direction submenu
	ContextMenu.CreateLuaContextMenuItemWithString(W("90° 回転"), 0, isGood and 4505 or 4506, 0, false)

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

	-- 2. Resize (60% - 130%)
	local scaleSub = {}
	for i = 1, #AdvancedBuff.SCALE_PRESETS do
		local pct = AdvancedBuff.SCALE_PRESETS[i]
		local prefix = (math.abs(pct - curPct) <= 4) and "★ " or "    "
		table.insert(scaleSub, {
			str = W(prefix .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = (isGood and 4600 or 4800) + pct,
			param = pct,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((isGood and "バフ枠" or "デバフ枠") .. " 表示倍率 (" .. tostring(curPct) .. "%)"),
		0, 0, "null", false, scaleSub
	)

	-- 3. Position Lock
	local isLocked = isGood and AdvancedBuff.GoodLocked or AdvancedBuff.EvilLocked
	local lockStr = isLocked
		and "★ [位置ロック] 固定中・レール控えめ表示（解除する）"
		or  "    [位置ロック] 枠を固定してレールを控えめ表示"
	ContextMenu.CreateLuaContextMenuItemWithString(W(lockStr), 0, isGood and 4501 or 4502, 0, false)

	if clickedBuffId and tonumber(clickedBuffId) and tonumber(clickedBuffId) > 0 then
		ContextMenu.CreateLuaContextMenuItemWithString(W("このアイコン表示を消去"), 0, 4951, tonumber(clickedBuffId), false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("全バフ・デバフ表示をリセット"), 0, 4952, 0, false)

	ContextMenu.ActivateLuaContextMenu(function(returnCode, param)
		local code = tonumber(returnCode) or 0
		if code == 4501 then
			AdvancedBuff.GoodLocked = not AdvancedBuff.GoodLocked
			if Interface and Interface.SaveBoolean then
				Interface.SaveBoolean("AdvancedBuffGoodLocked", AdvancedBuff.GoodLocked)
			end
			WindowSetMovable(AdvancedBuff.WindowNameGood, not AdvancedBuff.GoodLocked)
			AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameGood, AdvancedBuff.GoodLocked)
		elseif code == 4502 then
			AdvancedBuff.EvilLocked = not AdvancedBuff.EvilLocked
			if Interface and Interface.SaveBoolean then
				Interface.SaveBoolean("AdvancedBuffEvilLocked", AdvancedBuff.EvilLocked)
			end
			WindowSetMovable(AdvancedBuff.WindowNameEvil, not AdvancedBuff.EvilLocked)
			AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameEvil, AdvancedBuff.EvilLocked)
		elseif code == 4505 then
			AdvancedBuff.RotateGood()
		elseif code == 4506 then
			AdvancedBuff.RotateEvil()
		elseif code == 4511 or code == 4513 or code == 4515 or code == 4518 then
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
		elseif code >= 4650 and code <= 4750 then
			local pct = code - 4600
			local bScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
			if DoesWindowNameExist(AdvancedBuff.WindowNameGood) then
				WindowSetScale(AdvancedBuff.WindowNameGood, bScale * (pct / 100.0))
				if WindowUtils and WindowUtils.SaveScale then
					WindowUtils.SaveScale(AdvancedBuff.WindowNameGood)
				end
			end
			BuffDebuff.UpdateTimer(0)
		elseif code >= 4850 and code <= 4950 then
			local pct = code - 4800
			local bScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
			if DoesWindowNameExist(AdvancedBuff.WindowNameEvil) then
				WindowSetScale(AdvancedBuff.WindowNameEvil, bScale * (pct / 100.0))
				if WindowUtils and WindowUtils.SaveScale then
					WindowUtils.SaveScale(AdvancedBuff.WindowNameEvil)
				end
			end
			BuffDebuff.UpdateTimer(0)
		elseif code == 4951 and tonumber(param) then
			BuffDebuff.HandleBuffRemoved(tonumber(param))
		elseif code == 4952 then
			BuffDebuff.ClearAllBuffs()
		end
	end)
end

-- BUG-351: Unified Ctrl+MouseWheel scaling for Good / Evil Buff bars (respects Artemis.UILock & bar lock)
function AdvancedBuff.OnMouseWheel(x, y, delta, flags)
	local UI = Artemis and Artemis.UI
	if not UI or not UI.IsCtrlWheel or not UI.IsCtrlWheel(flags) then
		return
	end
	if UI.IsGlobalFrameLocked and UI.IsGlobalFrameLocked() then
		return
	end
	local actWin = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not actWin then return end
	local topWin = (WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(actWin)) or actWin
	local isGood = (topWin == AdvancedBuff.WindowNameGood)
	local isEvil = (topWin == AdvancedBuff.WindowNameEvil)
	if not isGood and not isEvil then return end
	if (isGood and AdvancedBuff.GoodLocked) or (isEvil and AdvancedBuff.EvilLocked) then
		return
	end
	local bScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local curScale = tonumber(WindowGetScale(topWin)) or bScale
	local curPct = math.floor(((curScale / bScale) * 100.0) + 0.5)
	local nextPct = UI.StepChoiceValue(curPct, AdvancedBuff.SCALE_PRESETS, delta)
	if not nextPct then return end
	WindowSetScale(topWin, bScale * (nextPct / 100.0))
	if WindowUtils and WindowUtils.SaveScale then
		WindowUtils.SaveScale(topWin)
	end
	if BuffDebuff and BuffDebuff.UpdateTimer then
		BuffDebuff.UpdateTimer(0)
	end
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
					WindowAddAnchor(iconName, "bottomright", AdvancedBuff.WindowNameGood, "bottomright", -19, -18)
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
					WindowAddAnchor(iconName, "bottomleft", AdvancedBuff.WindowNameGood, "bottomleft", 18, -19)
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
					WindowAddAnchor(iconName, "topleft", AdvancedBuff.WindowNameGood, "topleft", 19, 18)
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
					WindowAddAnchor(iconName, "topright", AdvancedBuff.WindowNameGood, "topright", -18, 19)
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
					WindowAddAnchor(iconName, "bottomleft", AdvancedBuff.WindowNameEvil, "bottomleft", 19, -18)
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
					WindowAddAnchor(iconName, "bottomright", AdvancedBuff.WindowNameEvil, "bottomright", -18, -19)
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
					WindowAddAnchor(iconName, "topright", AdvancedBuff.WindowNameEvil, "topright", -19, 18)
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
					WindowAddAnchor(iconName, "topleft", AdvancedBuff.WindowNameEvil, "topleft", 18, 19)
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

function BuffDebuff.MarkReloadRestoreAllowed()
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId <= 0 then return end
	BuffDebuff.AllowRestoreNextLoad = true
	local DS = Artemis and Artemis.DataStore
	if DS then
		if DS.SaveBoolean then DS.SaveBoolean("Artemis_Buff_AllowRestore", true) end
		if DS.SaveNumber then DS.SaveNumber("Artemis_Buff_PlayerId", playerId) end
	end
	if ChatWindow and type(ChatWindow.Settings) == "table" then
		ChatWindow.Settings.ArtemisBuffs = nil
		if type(ChatWindow.Settings.ArtemisBuffsByPlayer) ~= "table" then
			ChatWindow.Settings.ArtemisBuffsByPlayer = {}
		end
		local key = tostring(playerId)
		local entry = ChatWindow.Settings.ArtemisBuffsByPlayer[key]
		if type(entry) ~= "table" then
			entry = { playerId = playerId, count = 0, list = {} }
			ChatWindow.Settings.ArtemisBuffsByPlayer[key] = entry
		end
		entry.playerId     = playerId
		entry.allowRestore = true
	end
end

function BuffDebuff.SaveStateToSettings()
	if BuffDebuff.IsShuttingDown or BuffDebuff.IsRestoring then return end
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.SaveNumber then return end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId <= 0 then return end
	DS.SaveNumber("Artemis_Buff_PlayerId", playerId)

	local prevCount = tonumber(DS.LoadNumber("Artemis_Buff_Count", 0)) or 0
	local count = 0
	local savedList = {}

	for i = 1, #BuffDebuff.TableOrder do
		local buffId = tonumber(BuffDebuff.TableOrder[i]) or 0
		local bData  = buffId > 0 and BuffDebuff.BuffData[buffId]
		-- [BUG-648] Never persist transient bandage-in-progress buffs (1069 Healing / 1101 Veterinary)
		-- across /reloadui; HasTimer=false snapshots would zombie-lock bandage macros permanently.
		if bData and BuffDebuff.BuffWindowId[buffId] == true and buffId ~= 1069 and buffId ~= 1101 then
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
				if WindowUtils and WindowUtils.translateMarkup then
					if nameW ~= L"" then nameW = WindowUtils.translateMarkup(nameW) end
					if tipW  ~= L"" then tipW  = WindowUtils.translateMarkup(tipW)  end
				end
				local nameUtf8 = (Artemis and Artemis.S and Artemis.S(nameW)) or ""
				local tipUtf8  = (Artemis and Artemis.S and Artemis.S(tipW)) or ""
				if DS.SaveWString then
					local safeNameW = (nameW ~= L"") and wstring.gsub(nameW, L"\n", L"\\n") or L""
					local safeTipW  = (tipW  ~= L"") and wstring.gsub(tipW,  L"\n", L"\\n") or L""
					DS.SaveWString("Artemis_Buff_Name_" .. count, safeNameW)
					DS.SaveWString("Artemis_Buff_Tip_" .. count, safeTipW)
				end

				savedList[count] = {
					id     = buffId,
					iconId = iconId,
					hasT   = hasT and 1 or 0,
					rem    = hasT and rem or 0,
					max    = hasT and maxT or 0,
					good   = bData.good and 1 or 0,
					name   = nameUtf8,
					tip    = tipUtf8,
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

	-- Mirror into per-player ChatWindow.Settings map (BUG-189: isolate per character ID & purge legacy shared slot)
	if ChatWindow and type(ChatWindow.Settings) == "table" then
		ChatWindow.Settings.ArtemisBuffs = nil
		if type(ChatWindow.Settings.ArtemisBuffsByPlayer) ~= "table" then
			ChatWindow.Settings.ArtemisBuffsByPlayer = {}
		end
		ChatWindow.Settings.ArtemisBuffsByPlayer[tostring(playerId)] = {
			playerId     = playerId,
			count        = count,
			list         = savedList,
			allowRestore = (BuffDebuff.AllowRestoreNextLoad == true),
		}
	end
end

function BuffDebuff.ClearSavedState(targetPlayerId)
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.SaveNumber then return end
	local prevCount = tonumber(DS.LoadNumber("Artemis_Buff_Count", 0)) or 0
	DS.SaveNumber("Artemis_Buff_Count", 0)
	if DS.SaveBoolean then
		DS.SaveBoolean("Artemis_Buff_AllowRestore", false)
	end
	BuffDebuff.AllowRestoreNextLoad = false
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
		local pid = tonumber(targetPlayerId) or (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if pid > 0 and type(ChatWindow.Settings.ArtemisBuffsByPlayer) == "table" then
			ChatWindow.Settings.ArtemisBuffsByPlayer[tostring(pid)] = nil
		end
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
	if not DS or not DS.LoadNumber then return true end

	-- BUG-189: Must wait until curPlayerId > 0 is confirmed; never bypass when PlayerId == 0
	local curPlayerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if curPlayerId <= 0 then
		return false
	end

	-- Purge legacy shared slot so stale cross-character snapshots can never leak
	local byPlayer = nil
	if ChatWindow and type(ChatWindow.Settings) == "table" then
		ChatWindow.Settings.ArtemisBuffs = nil
		if type(ChatWindow.Settings.ArtemisBuffsByPlayer) == "table" then
			byPlayer = ChatWindow.Settings.ArtemisBuffsByPlayer[tostring(curPlayerId)]
		end
	end

	-- BUG-189: One-shot /reloadui restore gate — consume immediately so normal login / x-close never restores ghost buffs
	local dsAllow = (DS.LoadBoolean and DS.LoadBoolean("Artemis_Buff_AllowRestore", false)) == true
	local cwAllow = (type(byPlayer) == "table" and byPlayer.allowRestore == true)
	if DS.SaveBoolean then
		DS.SaveBoolean("Artemis_Buff_AllowRestore", false)
	end
	if type(byPlayer) == "table" then
		byPlayer.allowRestore = false
	end
	BuffDebuff.AllowRestoreNextLoad = false

	if not dsAllow and not cwAllow then
		return true
	end

	local count = tonumber(DS.LoadNumber("Artemis_Buff_Count", 0)) or 0
	local savedPlayerId = tonumber(DS.LoadNumber("Artemis_Buff_PlayerId", 0)) or 0
	local fallbackList = nil
	local fullTextById = {}

	if type(byPlayer) == "table" and (tonumber(byPlayer.count) or 0) > 0 and type(byPlayer.list) == "table" then
		for _, item in ipairs(byPlayer.list) do
			if type(item) == "table" and tonumber(item.id) then
				fullTextById[tonumber(item.id)] = item
			end
		end
		if count <= 0 or savedPlayerId ~= curPlayerId then
			count = tonumber(byPlayer.count) or 0
			savedPlayerId = tonumber(byPlayer.playerId) or 0
			fallbackList = byPlayer.list
		end
	end

	if count <= 0 then return true end

	-- Strict playerId match required (BUG-189)
	if savedPlayerId <= 0 or curPlayerId <= 0 or savedPlayerId ~= curPlayerId then
		return true
	end

	BuffDebuff.IsRestoring = true
	local restoredAny = false
	local purgedTransientBandage = false
	for idx = 1, count do
		local fb = fallbackList and fallbackList[idx]
		local buffId = (fb and tonumber(fb.id)) or tonumber(DS.LoadNumber("Artemis_Buff_Id_" .. idx, 0)) or 0
		local iconName = "BuffDebuffIcon" .. tostring(buffId)
		-- [BUG-648] Purge any legacy saved zombie bandage buffs (1069 / 1101) on restore
		if buffId == 1069 or buffId == 1101 then
			purgedTransientBandage = true
		elseif buffId > 0 and (BuffDebuff.BuffWindowId[buffId] ~= true or not DoesWindowNameExist(iconName)) then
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
					local fullEntry = fullTextById[buffId]
					local W = (Artemis and Artemis.W) or StringToWString
					local nameW = L""
					local tipW  = L""
					if fullEntry and type(fullEntry.name) == "string" and fullEntry.name ~= "" then
						nameW = W(fullEntry.name)
					else
						nameW = (DS.LoadWString and DS.LoadWString("Artemis_Buff_Name_" .. idx, L"")) or L""
						if nameW ~= L"" then nameW = wstring.gsub(nameW, L"\\n", L"\n") end
					end
					if fullEntry and type(fullEntry.tip) == "string" and fullEntry.tip ~= "" then
						tipW = W(fullEntry.tip)
					else
						tipW = (DS.LoadWString and DS.LoadWString("Artemis_Buff_Tip_" .. idx, L"")) or L""
						if tipW ~= L"" then tipW = wstring.gsub(tipW, L"\\n", L"\n") end
					end
					if WindowUtils and WindowUtils.translateMarkup then
						if nameW ~= L"" then nameW = WindowUtils.translateMarkup(nameW) end
						if tipW  ~= L"" then tipW  = WindowUtils.translateMarkup(tipW)  end
					end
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
	if purgedTransientBandage then
		-- Immediately overwrite saved state so purged zombie 1069/1101 never re-appears on subsequent /reloadui
		BuffDebuff.SaveStateToSettings()
	end
	if restoredAny then
		AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameGood, AdvancedBuff.GoodLocked)
		AdvancedBuff.HandleReAnchorBuffGood(1)
		AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameEvil, AdvancedBuff.EvilLocked)
		AdvancedBuff.HandleReAnchorBuffEvil(1)
		BuffDebuff.UpdateTimer(0)
	end
	return true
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

	-- BUG-189: Deferred to Tick1s() so curPlayerId > 0 is guaranteed before one-shot /reloadui restore check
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

	if WindowData.BuffDebuff.IsBeingRemoved == true then
		if BuffDebuff.BuffWindowId[buffId] == true and BuffDebuff.BuffData[buffId] ~= nil then
			if buffId == 1043 then -- Curse removes Clumsy/Feeblemind/Weaken
				if BuffDebuff.ReverseOrder[1040] ~= nil then BuffDebuff.HandleBuffRemoved(1040) end
				if BuffDebuff.ReverseOrder[1041] ~= nil then BuffDebuff.HandleBuffRemoved(1041) end
				if BuffDebuff.ReverseOrder[1042] ~= nil then BuffDebuff.HandleBuffRemoved(1042) end
			end
			BuffDebuff.HandleBuffRemoved(buffId)
		else
			-- BUG-493: Late removal packet after client timer expiry (Tick1s) or missing BuffData
			-- must never write an IsBeingRemoved=true ghost back into BuffData; clean state & notify listeners.
			if buffId == 1043 then
				if BuffDebuff.ReverseOrder[1040] ~= nil then BuffDebuff.HandleBuffRemoved(1040) end
				if BuffDebuff.ReverseOrder[1041] ~= nil then BuffDebuff.HandleBuffRemoved(1041) end
				if BuffDebuff.ReverseOrder[1042] ~= nil then BuffDebuff.HandleBuffRemoved(1042) end
			end
			BuffDebuff.ReverseOrder[buffId] = nil
			BuffDebuff.BuffWindowId[buffId] = false
			BuffDebuff.BuffData[buffId] = nil
			BuffDebuff.Timers[buffId] = nil
			BuffDebuff.MaxTimers[buffId] = nil
			BuffDebuff.ActiveBuffs[buffId] = nil
			BuffDebuff.Fade[buffId] = nil
			BuffDebuff.NotifyListeners(buffId, true, nil, 0, false)
		end
		return
	end

	local buffData = {}
	if not BuffDebuff.retrieveBuffData(buffData) then
		return
	end
	BuffDebuff.BuffData[buffId] = buffData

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

-- BUG-045: Generic Buff/Debuff listener API for telemetry & extensions
BuffDebuff.Listeners = BuffDebuff.Listeners or {}
function BuffDebuff.RegisterListener(id, fn)
	if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return end
	BuffDebuff.Listeners[id] = fn
end
function BuffDebuff.UnregisterListener(id)
	if type(id) == "string" then
		BuffDebuff.Listeners[id] = nil
	end
end
function BuffDebuff.NotifyListeners(buffId, isRemoved, buffData, timerSec, isRestoring)
	for _, fn in pairs(BuffDebuff.Listeners) do
		pcall(fn, buffId, isRemoved == true, buffData, tonumber(timerSec) or 0, isRestoring == true)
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
			if not isRestore and HotbarSystem.OnBandageBuffAdded then
				HotbarSystem.OnBandageBuffAdded(buffId, true, tSec)
			end
		end
	else
		BuffDebuff.Timers[buffId] = nil
		BuffDebuff.MaxTimers[buffId] = nil
		if HotbarSystem and (buffId == 1069 or buffId == 1101) and not isRestore and HotbarSystem.OnBandageBuffAdded then
			HotbarSystem.OnBandageBuffAdded(buffId, false, 0)
		end
	end
	BuffDebuff.UpdateTimer(0)
	if not isRestore then
		BuffDebuff.SaveStateToSettings()
	end
	BuffDebuff.NotifyListeners(buffId, false, buffData, BuffDebuff.Timers[buffId] or 0, isRestore == true)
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
		AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameGood, AdvancedBuff.GoodLocked)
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
		AdvancedBuff.ApplyLockButtonTexture(AdvancedBuff.WindowNameEvil, AdvancedBuff.EvilLocked)
		AdvancedBuff.HandleReAnchorBuffEvil(1)
	end

	for i = #BuffDebuff.TableOrder, 1, -1 do
		if BuffDebuff.TableOrder[i] == buffId then
			table.remove(BuffDebuff.TableOrder, i)
		end
	end

	if HotbarSystem then
		if buffId == 1094 then HotbarSystem.EvasionCooldown = 20 end
		if buffId == 1069 or buffId == 1101 then
			HotbarSystem.BandageDelayTime = 0
			if HotbarSystem.OnBandageBuffRemoved then
				HotbarSystem.OnBandageBuffRemoved(buffId)
			end
		end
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
	if BuffDebuff._TimerLabelCache then BuffDebuff._TimerLabelCache[buffId] = nil end
	if BuffDebuff._TimerUrgentCache then BuffDebuff._TimerUrgentCache[buffId] = nil end
	if BuffDebuff._TimerScaleCache then BuffDebuff._TimerScaleCache[buffId] = nil end

	if DoesWindowNameExist(iconName) then
		if WindowUtils and WindowUtils.SaveWindowPosition then
			WindowUtils.SaveWindowPosition(iconName)
		end
		DestroyWindow(iconName)
	end

	if not BuffDebuff.IsShuttingDown then
		BuffDebuff.SaveStateToSettings()
	end
	BuffDebuff.NotifyListeners(buffId, true, nil, 0, false)
end

function BuffDebuff.UpdateTimer(timePassed)
	BuffDebuff._TimerLabelCache  = BuffDebuff._TimerLabelCache  or {}
	BuffDebuff._TimerUrgentCache = BuffDebuff._TimerUrgentCache or {}
	BuffDebuff._TimerScaleCache  = BuffDebuff._TimerScaleCache  or {}
	local lblCache   = BuffDebuff._TimerLabelCache
	local urgCache   = BuffDebuff._TimerUrgentCache
	local scaleCache = BuffDebuff._TimerScaleCache

	local endNumber = #AdvancedBuff.TableOrderGood
	local goodScale = (DoesWindowNameExist(AdvancedBuff.WindowNameGood) and WindowGetScale(AdvancedBuff.WindowNameGood)) or 1.0
	for i = 1, endNumber do
		local buffId = AdvancedBuff.TableOrderGood[i]
		local iconName = "BuffDebuffIcon" .. tostring(buffId)
		if DoesWindowNameExist(iconName) then
			local timerStr = ""
			local rem = tonumber(BuffDebuff.Timers[buffId]) or 0
			if rem > 0 then
				local min = math.floor(rem / 60)
				if min >= 60 then
					local prefix = ((min / 60) - math.floor(min / 60) > 0) and ">" or ""
					local h = math.floor(min / 60)
					timerStr = prefix .. tostring(h) .. "h"
				elseif min > 0 then
					local prefix = (rem - (min * 60) > 0) and ">" or ""
					timerStr = prefix .. tostring(min) .. "m"
				else
					timerStr = tostring(rem) .. "s"
				end
			end
			local lblWin = iconName .. "TimerLabel"
			if lblCache[buffId] ~= timerStr then
				lblCache[buffId] = timerStr
				LabelSetText(lblWin, (timerStr ~= "") and StringToWString(timerStr) or L"")
			end
			local isUrgent = (rem > 0 and rem <= 10)
			if urgCache[buffId] ~= isUrgent then
				urgCache[buffId] = isUrgent
				if isUrgent then
					LabelSetTextColor(lblWin, 255, 115, 95)
				else
					LabelSetTextColor(lblWin, 255, 250, 195)
				end
			end
			BuffDebuff.UpdateRadialWedge(iconName, buffId, rem, true)
			if scaleCache[buffId] ~= goodScale then
				scaleCache[buffId] = goodScale
				WindowSetScale(iconName, goodScale)
			end
		end
	end

	endNumber = #AdvancedBuff.TableOrderEvil
	local evilScale = (DoesWindowNameExist(AdvancedBuff.WindowNameEvil) and WindowGetScale(AdvancedBuff.WindowNameEvil)) or 1.0
	for i = 1, endNumber do
		local buffId = AdvancedBuff.TableOrderEvil[i]
		local iconName = "BuffDebuffIcon" .. tostring(buffId)
		if DoesWindowNameExist(iconName) then
			local timerStr = ""
			local customTimerW = nil
			local rem = tonumber(BuffDebuff.Timers[buffId]) or 0
			if rem > 0 then
				local min = math.floor(rem / 60)
				if min >= 60 then
					local prefix = ((min / 60) - math.floor(min / 60) > 0) and ">" or ""
					local h = math.floor(min / 60)
					timerStr = prefix .. tostring(h) .. "h"
				elseif min > 0 then
					timerStr = tostring(min) .. "m"
				else
					timerStr = tostring(rem) .. "s"
				end
			end
			if buffId == 1070 or buffId == 1071 or buffId == 1072 or buffId == 1073 then
				local bData = BuffDebuff.BuffData[buffId]
				if bData and bData.ToolTipWStringVector and bData.ToolTipWStringVector[1] then
					customTimerW = bData.ToolTipWStringVector[1]
					local colonPos = wstring.find(customTimerW, L":", -7)
					if colonPos then
						customTimerW = wstring.sub(customTimerW, colonPos + 2)
					end
				end
			end
			local lblWin = iconName .. "TimerLabel"
			if customTimerW ~= nil then
				if lblCache[buffId] ~= customTimerW then
					lblCache[buffId] = customTimerW
					LabelSetText(lblWin, customTimerW)
				end
			elseif lblCache[buffId] ~= timerStr then
				lblCache[buffId] = timerStr
				LabelSetText(lblWin, (timerStr ~= "") and StringToWString(timerStr) or L"")
			end
			local isUrgent = (rem > 0 and rem <= 10)
			if urgCache[buffId] ~= isUrgent then
				urgCache[buffId] = isUrgent
				if isUrgent then
					LabelSetTextColor(lblWin, 255, 115, 95)
				else
					LabelSetTextColor(lblWin, 255, 240, 210)
				end
			end
			BuffDebuff.UpdateRadialWedge(iconName, buffId, rem, false)
			if scaleCache[buffId] ~= evilScale then
				scaleCache[buffId] = evilScale
				WindowSetScale(iconName, evilScale)
			end
		end
	end
end

function BuffDebuff.Tick1s()
	if not BuffDebuff.RestoredOnTick then
		local curPid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if curPid > 0 then
			BuffDebuff.RestoredOnTick = true
			pcall(BuffDebuff.RestoreStateFromSettings)
		end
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
	-- BUG-577 (PB-13): Removed 3-second full SaveStateToSettings() churn (HandleBuffAdded/Removed, PreSaveSanitize, Shutdown save on demand).
	-- Periodically prune TargetWindow caches every 30s to keep memory bounded.
	BuffDebuff._CachePruneSec = (BuffDebuff._CachePruneSec or 0) + 1
	if BuffDebuff._CachePruneSec >= 30 then
		BuffDebuff._CachePruneSec = 0
		if TargetWindow and TargetWindow.PruneTargetCaches then
			TargetWindow.PruneTargetCaches()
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
				tooltip = "画面内のモバイルをフィルター別に自動一覧表示する移動ターゲットドック（標準1ドック：全部・展開状態）を表示します。",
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
				label   = "移動ターゲットドックをデフォルト1個（全部・展開状態）に戻す",
				btnText = "デフォルトに戻す",
				tooltip = "移動ターゲットドックを初期構成の1個（全部・折りたたまない展開状態）にリセットします。",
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
	-- BUG-581: Deferred character-switch check once PlayerStatus.PlayerId becomes valid after login
	if TargetWindow and TargetWindow._SessionCharChecked ~= true then
		local curPid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if curPid > 0 then
			local lastPid = tonumber(_G._ArtemisLastSessionPlayerId) or 0
			_G._ArtemisLastSessionPlayerId = curPid
			TargetWindow._SessionCharChecked = true
			if lastPid > 0 and curPid ~= lastPid then
				TargetWindow.ForceClearStaleTarget(true)
			end
		end
	end

	if TargetWindow and CombatHUD.GetSetting("ShowTargetHUD") and not (SmartTarget and SmartTarget.IsClearingTarget) then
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
			-- BUG-449 / BUG-641: Lightweight O(1) integer-diff HP/state sync + nil re-subscribe + stall recovery
			local tid = tonumber(TargetWindow.TargetId) or 0
			if tid ~= 0 then
				local DS = Artemis and Artemis.DataStore
				local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[tid]
				if ms == nil and IsMobile and IsMobile(tid) == true and RegisterWindowData and WindowData and WindowData.MobileStatus then
					pcall(RegisterWindowData, WindowData.MobileStatus.Type, tid)
					ms = WindowData.MobileStatus[tid]
				end
				local rawCur = (ms and tonumber(ms.CurrentHealth)) or -1
				local rawMax = (ms and tonumber(ms.MaxHealth)) or -1
				local rawDead = (ms and ms.IsDead == true) and 1 or 0
				local rawVis = 0
				if DS and DS.GetMobileVisualState then
					rawVis = DS.GetMobileVisualState(tid) or 0
				elseif WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[tid] then
					rawVis = tonumber(WindowData.HealthBarColor[tid].VisualStateId) or 0
				end
				local rawNoto = (MobileHealthBar and MobileHealthBar.GetNotorietyIndex and MobileHealthBar.GetNotorietyIndex(tid)) or 1
				if TargetWindow._SyncHpCur ~= rawCur
					or TargetWindow._SyncHpMax ~= rawMax
					or TargetWindow._SyncHpDead ~= rawDead
					or TargetWindow._SyncHpVis ~= rawVis
					or TargetWindow._SyncHpNoto ~= rawNoto
				then
					pcall(TargetWindow.UpdateMobile)
				end
				-- [BUG-641 / BUG-643] Recover stalled TargetWindow HP (skip dead pets so confirmed 0/25 d1 is never wiped to 0/0)
				local isKnownDeadPet = (MobileHealthBar and MobileHealthBar.IsKnownDeadPet and MobileHealthBar.IsKnownDeadPet(tid)) == true
				if rawDead == 0 and not isKnownDeadPet and IsMobile and IsMobile(tid) == true then
					local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
					if rawMax > 0 then
						TargetWindow._ZeroMaxId = nil
						TargetWindow._ZeroMaxSince = nil
					else
						if TargetWindow._ZeroMaxId ~= tid then
							TargetWindow._ZeroMaxId = tid
							TargetWindow._ZeroMaxSince = now
						elseif (now - (TargetWindow._ZeroMaxSince or now)) >= 1.5 then
							TargetWindow._ZeroMaxSince = now
							if DS and DS.RefreshMobileStatusSubscription then
								DS.RefreshMobileStatusSubscription(tid, "target_zero_max")
							end
						end
					end
					if MobileHealthBar and MobileHealthBar._DamageWatch and MobileHealthBar._DamageWatch[tid] then
						local dw = MobileHealthBar._DamageWatch[tid]
						local liveCur = (ms and tonumber(ms.CurrentHealth)) or 0
						local liveMax = (ms and tonumber(ms.MaxHealth)) or 0
						if liveMax > 0 and liveCur ~= dw.hitCur then
							MobileHealthBar._DamageWatch[tid] = nil
						elseif (now - (dw.at or now)) >= 0.6
							and (liveMax <= 0 or (liveCur == dw.hitCur and liveCur > 0))
						then
							MobileHealthBar._DamageWatch[tid] = nil
							if DS and DS.RefreshMobileStatusSubscription then
								DS.RefreshMobileStatusSubscription(tid, "target_dmg_stall")
							end
						end
					end
				else
					TargetWindow._ZeroMaxId = nil
					TargetWindow._ZeroMaxSince = nil
				end
			end
			if TargetWindow.PendingOPLNameId == TargetWindow.TargetId and WindowData and WindowData.ItemProperties then
				local pData = WindowData.ItemProperties[TargetWindow.TargetId]
				if pData and pData.PropertiesList and pData.PropertiesList[1] then
					TargetWindow.PendingOPLNameId = 0
					TargetWindow.UpdateMobile()
				end
			end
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
	if TargetWindow and TargetWindow.Shutdown then
		pcall(TargetWindow.Shutdown)
	end
	if BuffDebuff and BuffDebuff.Shutdown then
		pcall(BuffDebuff.Shutdown)
	end
end
