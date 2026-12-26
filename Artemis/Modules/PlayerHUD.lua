----------------------------------------------------------------
-- Artemis Modern Flat Player Status HUD (BUG-129)
-- File: Modules/PlayerHUD.lua
--
-- Features:
-- 1. Modern Unified Flat Dark Chrome (fixed high-contrast dark palette,
--    independent of the 7 UI gump themes):
--    - Dominant 22px HP bar (Crimson / Poison Green / Mortal Amber)
--      + 15px Mana (Royal Blue) & Stamina (Warm Amber) bars with gloss & spark
-- 2. Dynamic Notoriety-Linked Circular Portrait Ring & Left Accent Bar:
--    - Green (Friend), Blue (Innocent), Red (Murderer), Orange (Enemy),
--      Grey (Criminal / CanAttack / None), Yellow (Invulnerable)
-- 3. Real-Time 3-Way Layout Switching (No /reloadui, per-character saved):
--    - "standard_slots" (default, 306x70): Portrait + 3 bars + 3 Spell Slots
--    - "standard_clean" (278x70): Portrait + 3 bars (Spell Slots hidden)
--    - "compact" (268x52 / 222x48): Left Notoriety Accent + Top HP + Side-by-Side MP/ST
--    - Plus independent Portrait ON/OFF toggle across all 3 layouts
-- 4. 3 Right-Side Quick-Cast Spell Slots (Slot1..3):
--    - Auto-defaults by skill (Chivalry vs Magery) on first run
--    - Left-click: Cast assigned spell (Self-Cast or Cursor Cast)
--    - Drag & Drop: Drop any spell from Spellbook / Hotbar / Palette onto a slot
--    - Right-click: School-grouped Spell Picker, Self-Cast toggle, Reset, or Clear
-- 5. Enhanced Right-Click Menu:
--    - Layout switcher, Portrait ON/OFF, Resize 50%..110% (7 steps),
--      Pull-out Compact HP Bar, Character Sheet, Paperdoll, Backpack
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.PlayerHUD = Artemis.PlayerHUD or {}

local HUD = Artemis.PlayerHUD
HUD.WindowName        = "ArtemisPlayerHUD"
HUD.SCALE_SAVE_KEY    = "ArtemisPlayerHUD_ScalePct"
HUD.FRAME_MODE_KEY    = "ArtemisPlayerHUD_FrameColorMode" -- kept for backward compatibility
HUD.LAYOUT_MODE_KEY   = "ArtemisPlayerHUD_LayoutMode"     -- legacy migration key
HUD.LEGACY_SHARED_KEY = "ArtemisHUD_StyleMode"            -- BUG-194 legacy shared key (auto-migrated)
HUD.STYLE_MODE_KEY    = "ArtemisPlayerHUD_StyleMode"      -- BUG-206 independent PlayerHUD style: "classic" | "tactical"
HUD.SHOW_SLOTS_KEY    = "ArtemisPlayerHUD_ShowSlots"      -- BUG-194: 1 or 0
HUD.SHOW_PORTRAIT_KEY = "ArtemisPlayerHUD_ShowPortrait"   -- 1 or 0
HUD.SLOT_SPELL_PREFIX = "ArtemisPlayerHUD_Slot"
HUD.SCALE_MIN         = 50
HUD.SCALE_MAX         = 110
HUD.SCALE_PRESETS     = { 50, 60, 70, 80, 90, 100, 110 }

HUD.STYLE_MODES = {
	CLASSIC  = "classic",
	TACTICAL = "tactical",
}
-- Backward-compat aliases
HUD.LAYOUT_MODES = {
	STANDARD_SLOTS = "standard_slots",
	STANDARD_CLEAN = "standard_clean",
	COMPACT        = "compact",
}

HUD.WIDTH  = 276
HUD.HEIGHT = 68

-- Cached live state (zero-allocation 50ms fast-tick diffing)
HUD.RegisteredPlayerId  = 0
HUD.LastPortraitSig     = ""
HUD.LastNotoIdx         = -1
HUD.LastVisualState     = -1
HUD.LastLayoutSig       = ""
HUD.CurrentStyleMode    = "classic"
HUD.CurrentLayoutMode   = "classic"
HUD.CurrentShowSlots    = true
HUD.CurrentShowPortrait = true
HUD.LastTextCache       = {}
HUD.BarGeom             = {
	HP   = { maxW = 170, h = 15 },
	Mana = { maxW = 170, h = 15 },
	Stam = { maxW = 170, h = 15 },
}
HUD.BarStateCache = {
	HP   = { fillW = -1, spark = nil, state = -1 },
	Mana = { fillW = -1, spark = nil, state = -1 },
	Stam = { fillW = -1, spark = nil, state = -1 },
}
HUD.SlotRenderCache  = {}
HUD.SpellMetaCache   = nil
HUD.ActiveMenuSlot   = 0

-- BUG-194: High-Contrast Dark Steel Bevel & Tactical Chrome Palette (immune to 7-theme changes)
HUD.CHROME = {
	OUTER_EDGE      = { r = 0,   g = 0,   b = 0,   a = 0.98 },
	BORDER_CLASSIC  = { r = 92,  g = 118, b = 148, a = 1.00 },
	BORDER_TACTICAL = { r = 74,  g = 88,  b = 108, a = 1.00 },
	TOP_HI          = { r = 138, g = 166, b = 198, a = 0.34 },
	BG              = { r = 9,   g = 13,  b = 20,  a = 0.96 },
	PORT_WELL       = { r = 9,   g = 13,  b = 20,  a = 1.00 },
	DIVIDER         = { r = 52,  g = 66,  b = 88,  a = 0.85 },
	SLOT_BORDER     = { r = 74,  g = 92,  b = 118, a = 1.00 },
	SLOT_BG         = { r = 18,  g = 24,  b = 36,  a = 0.96 },
	SLOT_HOVER_B    = { r = 116, g = 168, b = 245, a = 1.00 },
	SLOT_HOVER_G    = { r = 30,  g = 42,  b = 64,  a = 1.00 },
	SELF_DOT_ON     = { r = 52,  g = 211, b = 153, a = 0.95 },
	SELF_DOT_OFF    = { r = 96,  g = 165, b = 250, a = 0.85 },
}

-- BUG-194: High-Contrast Bar Palettes (Smooth 4x32 Gradient Overlay, No Step-Line Gloss)
HUD.BAR_PALETTES = {
	HP_NORMAL = {
		border = { r = 54,  g = 18,  b = 22,  a = 1.00 },
		track  = { r = 24,  g = 10,  b = 14,  a = 1.00 },
		fill   = { r = 204, g = 34,  b = 46,  a = 1.00 },
		gloss  = { r = 255, g = 255, b = 255, a = 1.00 },
		spark  = { r = 255, g = 226, b = 226, a = 0.85 },
	},
	HP_POISON = {
		border = { r = 22,  g = 68,  b = 34,  a = 1.00 },
		track  = { r = 10,  g = 28,  b = 16,  a = 1.00 },
		fill   = { r = 38,  g = 162, b = 66,  a = 1.00 },
		gloss  = { r = 255, g = 255, b = 255, a = 1.00 },
		spark  = { r = 215, g = 255, b = 224, a = 0.88 },
	},
	HP_MORTAL = {
		border = { r = 84,  g = 60,  b = 16,  a = 1.00 },
		track  = { r = 32,  g = 22,  b = 8,   a = 1.00 },
		fill   = { r = 186, g = 134, b = 20,  a = 1.00 },
		gloss  = { r = 255, g = 255, b = 255, a = 1.00 },
		spark  = { r = 255, g = 244, b = 195, a = 0.88 },
	},
	MANA = {
		border = { r = 20,  g = 42,  b = 78,  a = 1.00 },
		track  = { r = 10,  g = 20,  b = 38,  a = 1.00 },
		fill   = { r = 42,  g = 108, b = 214, a = 1.00 },
		gloss  = { r = 255, g = 255, b = 255, a = 1.00 },
		spark  = { r = 210, g = 242, b = 255, a = 0.85 },
	},
	STAM_CLASSIC = {
		border = { r = 68,  g = 70,  b = 18,  a = 1.00 },
		track  = { r = 26,  g = 28,  b = 9,   a = 1.00 },
		fill   = { r = 146, g = 148, b = 30,  a = 1.00 },
		gloss  = { r = 255, g = 255, b = 255, a = 1.00 },
		spark  = { r = 246, g = 250, b = 190, a = 0.85 },
	},
	STAM_TACTICAL = {
		border = { r = 80,  g = 58,  b = 16,  a = 1.00 },
		track  = { r = 32,  g = 22,  b = 8,   a = 1.00 },
		fill   = { r = 184, g = 132, b = 18,  a = 1.00 },
		gloss  = { r = 255, g = 255, b = 255, a = 1.00 },
		spark  = { r = 255, g = 244, b = 190, a = 0.85 },
	},
}
HUD.BAR_PALETTES.STAM = HUD.BAR_PALETTES.STAM_CLASSIC

-- Dynamic Notoriety Ring & Accent Colors (5+ NameColor states)
-- 1=NONE(Grey), 2=INNOCENT(Blue), 3=FRIEND(Green), 4=CANATTACK(Grey),
-- 5=CRIMINAL(Grey), 6=ENEMY(Orange), 7=MURDERER(Red), 8=INVULNERABLE(Yellow)
HUD.NotorietyColors = {
	[1] = { r = 156, g = 163, b = 175 }, -- NONE (Grey)
	[2] = { r = 0,   g = 130, b = 255 }, -- INNOCENT (Default UI Official Aura Blue #0082FF — BUG-149)
	[3] = { r = 34,  g = 197, b = 94  }, -- FRIEND / Guild / Ally (Green)
	[4] = { r = 156, g = 163, b = 175 }, -- CANATTACK (Grey)
	[5] = { r = 156, g = 163, b = 175 }, -- CRIMINAL (Grey)
	[6] = { r = 245, g = 158, b = 11  }, -- ENEMY (Orange)
	[7] = { r = 239, g = 68,  b = 68  }, -- MURDERER (Red)
	[8] = { r = 250, g = 204, b = 21  }, -- INVULNERABLE (Yellow)
}
HUD.NotorietyFrameColors = HUD.NotorietyColors -- backward-compat alias

-- BUG-210: Tuned scales for built-in 360-deg outlined UO_Overhead_Chat direct-child bar labels
HUD.LabelScales = {
	HPTag          = 0.78,
	HPBoxValText   = 0.78,
	ManaTag        = 0.78,
	ManaBoxValText = 0.78,
	StamTag        = 0.78,
	StamBoxValText = 0.78,
	Slot1Empty     = 1.00,
	Slot2Empty     = 1.00,
	Slot3Empty     = 1.00,
}
HUD.TextLabels = {
	"HPTag",   "HPBoxValText",
	"ManaTag", "ManaBoxValText",
	"StamTag", "StamBoxValText",
	"Slot1Empty", "Slot2Empty", "Slot3Empty",
}

-- Default quick-cast spells on first run (slot 1, 2, 3)
HUD.DEFAULT_SPELLS_MAGERY   = { 29,  11,  17  } -- Greater Heal, Cure, Bless
HUD.DEFAULT_SPELLS_CHIVALRY = { 202, 201, 209 } -- Close Wounds, Cleanse by Fire, Remove Curse

-- Curated Spell Picker Catalog (grouped by school for Slot right-click menu)
HUD.SPELL_PICKER_SCHOOLS = {
	{
		schoolLabel = "魔法 (Magery)",
		spells = {
			{ id = 29, name = "Greater Heal",     selfDefault = true  },
			{ id = 4,  name = "Heal",             selfDefault = true  },
			{ id = 11, name = "Cure",             selfDefault = true  },
			{ id = 25, name = "Arch Cure",        selfDefault = true  },
			{ id = 17, name = "Bless",            selfDefault = true  },
			{ id = 36, name = "Magic Reflection", selfDefault = false },
			{ id = 15, name = "Protection",       selfDefault = false },
			{ id = 7,  name = "Reactive Armor",   selfDefault = false },
			{ id = 44, name = "Invisibility",     selfDefault = true  },
			{ id = 22, name = "Teleport",         selfDefault = false },
		},
	},
	{
		schoolLabel = "騎士道 (Chivalry)",
		spells = {
			{ id = 202, name = "Close Wounds",     selfDefault = true  },
			{ id = 201, name = "Cleanse by Fire",  selfDefault = true  },
			{ id = 209, name = "Remove Curse",     selfDefault = true  },
			{ id = 203, name = "Consecrate Weapon",selfDefault = false },
			{ id = 205, name = "Divine Fury",      selfDefault = false },
			{ id = 206, name = "Enemy of One",     selfDefault = false },
			{ id = 208, name = "Noble Sacrifice",  selfDefault = false },
		},
	},
	{
		schoolLabel = "武士道 / 忍術 (Bushido / Ninjitsu)",
		spells = {
			{ id = 402, name = "Confidence",       selfDefault = false },
			{ id = 403, name = "Evasion",          selfDefault = false },
			{ id = 404, name = "Counter Attack",   selfDefault = false },
			{ id = 405, name = "Lightning Strike", selfDefault = false },
			{ id = 406, name = "Momentum Strike",  selfDefault = false },
			{ id = 508, name = "Mirror Image",     selfDefault = false },
		},
	},
	{
		schoolLabel = "ネクロマンシー (Necromancy)",
		spells = {
			{ id = 104, name = "Curse Weapon",     selfDefault = false },
			{ id = 113, name = "Vampiric Embrace", selfDefault = false },
			{ id = 116, name = "Wraith Form",      selfDefault = false },
			{ id = 107, name = "Lich Form",        selfDefault = false },
			{ id = 106, name = "Horrific Beast",   selfDefault = false },
		},
	},
	{
		schoolLabel = "神秘 / 織成 (Mysticism / Spellweaving)",
		spells = {
			{ id = 688, name = "Cleansing Winds",     selfDefault = true  },
			{ id = 679, name = "Healing Stone",       selfDefault = false },
			{ id = 685, name = "Stone Form",          selfDefault = false },
			{ id = 681, name = "Enchant",             selfDefault = false },
			{ id = 602, name = "Gift of Renewal",     selfDefault = true  },
			{ id = 604, name = "Attune Weapon",       selfDefault = false },
			{ id = 615, name = "Gift of Life",        selfDefault = true  },
			{ id = 616, name = "Arcane Empowerment",  selfDefault = false },
		},
	},
}

----------------------------------------------------------------
-- 1. Helpers (Player ID, Colors, Spell Metadata, Settings)
----------------------------------------------------------------
local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function ApplyColor(elemName, col)
	if not elemName or not col or not DoesWindowNameExist(elemName) then
		return
	end
	WindowSetTintColor(elemName, col.r, col.g, col.b)
	if col.a ~= nil then
		WindowSetAlpha(elemName, col.a)
	end
end

function HUD.GetPlayerId()
	local st = Artemis.DataStore and Artemis.DataStore.GetPlayerStatus and Artemis.DataStore.GetPlayerStatus() or nil
	local pid = (st and tonumber(st.playerId)) or (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	return pid
end

function HUD.EnsurePlayerRegistered(playerId)
	if not playerId or playerId <= 0 or HUD.RegisteredPlayerId == playerId then
		return
	end
	if RegisterWindowData and WindowData then
		if WindowData.MobileName and WindowData.MobileName.Type then
			pcall(RegisterWindowData, WindowData.MobileName.Type, playerId)
		end
		if WindowData.MobileStatus and WindowData.MobileStatus.Type then
			pcall(RegisterWindowData, WindowData.MobileStatus.Type, playerId)
		end
		if WindowData.HealthBarColor and WindowData.HealthBarColor.Type then
			pcall(RegisterWindowData, WindowData.HealthBarColor.Type, playerId)
		end
		if WindowData.Paperdoll and WindowData.Paperdoll.Type then
			pcall(RegisterWindowData, WindowData.Paperdoll.Type, playerId)
		end
		HUD.RegisteredPlayerId = playerId
		HUD.LastPortraitSig = ""
		HUD.UpdatePortrait(playerId, true)
	end
end

function HUD.GetPlayerNotorietyIndex(playerId)
	if playerId and playerId > 0 and WindowData then
		if WindowData.MobileName and WindowData.MobileName[playerId] and WindowData.MobileName[playerId].Notoriety ~= nil then
			local n = (tonumber(WindowData.MobileName[playerId].Notoriety) or 0) + 1
			if n >= 1 and n <= 8 then
				return n
			end
		end
		if WindowData.MobileStatus and WindowData.MobileStatus[playerId] and WindowData.MobileStatus[playerId].Notoriety ~= nil then
			local n = (tonumber(WindowData.MobileStatus[playerId].Notoriety) or 0) + 1
			if n >= 1 and n <= 8 then
				return n
			end
		end
	end
	return 2 -- INNOCENT (Blue) default until server delivers MobileName
end

function HUD.GetNotorietyColor(notoIdx)
	return HUD.NotorietyColors[tonumber(notoIdx) or 2] or HUD.NotorietyColors[2]
end

-- Backward-compatible API (preserved for LayoutTemplates / external callers)
function HUD.GetFrameColorMode()
	if Interface and Interface.LoadString then
		local m = Interface.LoadString(HUD.FRAME_MODE_KEY, "both")
		if m == "hp_only" or m == "both" then
			return m
		end
	end
	return "both"
end

function HUD.SetFrameColorMode(mode)
	mode = (mode == "hp_only") and "hp_only" or "both"
	if Interface and Interface.SaveString then
		Interface.SaveString(HUD.FRAME_MODE_KEY, mode)
	end
	HUD.LastNotoIdx = -1
	HUD.Update()
end

function HUD.EnsureStyleMigrated()
	if HUD._StyleMigrated then return end
	HUD._StyleMigrated = true
	if not Interface or not Interface.LoadString then return end
	local savedStyle = Interface.LoadString(HUD.STYLE_MODE_KEY, "")
	if savedStyle == HUD.STYLE_MODES.CLASSIC or savedStyle == HUD.STYLE_MODES.TACTICAL then
		return
	end
	-- BUG-206: Auto-migrate from legacy shared key (ArtemisHUD_StyleMode) or legacy layout key
	local sharedStyle = Interface.LoadString(HUD.LEGACY_SHARED_KEY, "")
	local style = HUD.STYLE_MODES.CLASSIC
	local showSlots = nil
	if sharedStyle == HUD.STYLE_MODES.CLASSIC or sharedStyle == HUD.STYLE_MODES.TACTICAL then
		style = sharedStyle
	else
		local legacy = Interface.LoadString(HUD.LAYOUT_MODE_KEY, "")
		showSlots = 1
		if legacy == HUD.LAYOUT_MODES.COMPACT then
			style = HUD.STYLE_MODES.TACTICAL
			showSlots = 0
		elseif legacy == HUD.LAYOUT_MODES.STANDARD_CLEAN then
			style = HUD.STYLE_MODES.CLASSIC
			showSlots = 0
		end
	end
	if Interface.SaveString then Interface.SaveString(HUD.STYLE_MODE_KEY, style) end
	if showSlots ~= nil and Interface.SaveNumber then Interface.SaveNumber(HUD.SHOW_SLOTS_KEY, showSlots) end
end

function HUD.GetStyleMode()
	HUD.EnsureStyleMigrated()
	if Interface and Interface.LoadString then
		local m = Interface.LoadString(HUD.STYLE_MODE_KEY, HUD.STYLE_MODES.CLASSIC)
		if m == HUD.STYLE_MODES.CLASSIC or m == HUD.STYLE_MODES.TACTICAL then
			return m
		end
	end
	return HUD.STYLE_MODES.CLASSIC
end

function HUD.SetStyleMode(mode)
	mode = (mode == HUD.STYLE_MODES.TACTICAL) and HUD.STYLE_MODES.TACTICAL or HUD.STYLE_MODES.CLASSIC
	if Interface and Interface.SaveString then
		Interface.SaveString(HUD.STYLE_MODE_KEY, mode)
	end
	HUD.LastLayoutSig = ""
	HUD.ApplyLayout()
	HUD.Update()
end

function HUD.GetShowSlots()
	HUD.EnsureStyleMigrated()
	if Interface and Interface.LoadNumber then
		local v = tonumber(Interface.LoadNumber(HUD.SHOW_SLOTS_KEY, 1))
		if v ~= nil then
			return v ~= 0
		end
	end
	return true
end

function HUD.SetShowSlots(show)
	local flag = (show == true or show == 1) and 1 or 0
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(HUD.SHOW_SLOTS_KEY, flag)
	end
	HUD.LastLayoutSig = ""
	HUD.ApplyLayout()
	HUD.Update()
end

-- Backward-compatible wrappers
function HUD.GetLayoutMode()
	return HUD.GetStyleMode()
end

function HUD.SetLayoutMode(mode)
	if mode == HUD.LAYOUT_MODES.COMPACT or mode == HUD.STYLE_MODES.TACTICAL then
		HUD.SetStyleMode(HUD.STYLE_MODES.TACTICAL)
	elseif mode == HUD.LAYOUT_MODES.STANDARD_CLEAN then
		HUD.SetShowSlots(false)
		HUD.SetStyleMode(HUD.STYLE_MODES.CLASSIC)
	else
		HUD.SetShowSlots(true)
		HUD.SetStyleMode(HUD.STYLE_MODES.CLASSIC)
	end
end

function HUD.GetShowPortrait()
	if Interface and Interface.LoadNumber then
		local v = tonumber(Interface.LoadNumber(HUD.SHOW_PORTRAIT_KEY, 1))
		if v ~= nil then
			return v ~= 0
		end
	end
	return true
end

function HUD.SetShowPortrait(show)
	local flag = (show == true or show == 1) and 1 or 0
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(HUD.SHOW_PORTRAIT_KEY, flag)
	end
	HUD.LastLayoutSig = ""
	HUD.LastPortraitSig = ""
	HUD.ApplyLayout()
	HUD.Update()
end

function HUD.GetSavedScalePct()
	local raw = (Interface and Interface.LoadNumber) and Interface.LoadNumber(HUD.SCALE_SAVE_KEY, 90) or 90
	local pct = tonumber(raw) or 90
	if pct < HUD.SCALE_MIN or pct > HUD.SCALE_MAX then
		pct = 90
	end
	return pct
end

function HUD.SetWindowScalePct(pct)
	pct = math.max(HUD.SCALE_MIN, math.min(HUD.SCALE_MAX, math.floor((tonumber(pct) or 90) + 0.5)))
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(HUD.SCALE_SAVE_KEY, pct)
	end
	local win = HUD.WindowName
	if DoesWindowNameExist(win) then
		local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local winScale = baseScale * (pct / 100.0)
		WindowSetScale(win, winScale)
		local boxes = { "HPBox", "ManaBox", "StamBox", "Slot1", "Slot2", "Slot3" }
		for i = 1, #boxes do
			local b = win .. boxes[i]
			if DoesWindowNameExist(b) then
				WindowSetScale(b, winScale)
			end
		end
		for i = 1, #HUD.TextLabels do
			local suffix = HUD.TextLabels[i]
			local lbl = win .. suffix
			if DoesWindowNameExist(lbl) then
				local relSc = (HUD.LabelScales and HUD.LabelScales[suffix]) or 1.0
				WindowSetScale(lbl, winScale * relSc)
			end
		end
	end
end

----------------------------------------------------------------
-- 2. Spell Metadata, Default Skill Detection & Slot Persistence
----------------------------------------------------------------
function HUD.BuildSpellMetaCache()
	if HUD.SpellMetaCache then
		return HUD.SpellMetaCache
	end
	local cache = {}
	-- Seed from curated picker list first
	for _, group in ipairs(HUD.SPELL_PICKER_SCHOOLS) do
		for _, sp in ipairs(group.spells) do
			cache[sp.id] = {
				name        = sp.name,
				notarget    = (sp.selfDefault == false and sp.id ~= 22),
				selfDefault = sp.selfDefault,
			}
		end
	end
	-- Overlay authoritative SpellsInfo.SpellsData (includes exact notarget / cursorOnly flags)
	if SpellsInfo and SpellsInfo.SpellsData then
		for key, sData in pairs(SpellsInfo.SpellsData) do
			if type(sData) == "table" and tonumber(sData.id) and tonumber(sData.id) > 0 then
				local sid = tonumber(sData.id)
				local existing = cache[sid]
				cache[sid] = {
					name        = tostring(sData.name or (existing and existing.name) or key),
					notarget    = (sData.notarget == true),
					cursorOnly  = (sData.cursorOnly == true),
					selfDefault = (existing and existing.selfDefault ~= nil) and existing.selfDefault or (sData.notarget ~= true and sData.cursorOnly ~= true),
				}
			end
		end
	end
	HUD.SpellMetaCache = cache
	return cache
end

function HUD.GetSpellMeta(spellId)
	spellId = tonumber(spellId) or 0
	if spellId <= 0 then
		return nil
	end
	local cache = HUD.BuildSpellMetaCache()
	local meta = cache[spellId]
	if meta then
		return meta
	end
	-- Dynamic fallback via GetAbilityData TID
	local nameStr = "Spell #" .. tostring(spellId)
	if GetAbilityData then
		local _, _, tid = GetAbilityData(spellId)
		if tid and GetStringFromTid then
			local wName = GetStringFromTid(tid)
			if wName and wName ~= L"" then
				local sName = (Artemis and Artemis.S and Artemis.S(wName)) or (WStringToString and WStringToString(wName)) or ""
				if sName ~= "" then
					nameStr = sName
				end
			end
		end
	end
	local entry = { name = nameStr, notarget = false, cursorOnly = false, selfDefault = true }
	cache[spellId] = entry
	return entry
end

function HUD.DetectDefaultSchool()
	if HealthBarManager and HealthBarManager.SpellSchools and HealthBarManager.UseSchool == HealthBarManager.SpellSchools.CHIVALRY then
		return "chivalry"
	end
	if WindowData and WindowData.SkillDynamicData then
		-- UO server skill IDs: Magery = 25, Chivalry = 51 (stored in tenths, e.g., 400 = 40.0)
		local chivData = WindowData.SkillDynamicData[51]
		local mageData = WindowData.SkillDynamicData[25]
		local chivVal = chivData and (tonumber(chivData.TempSkillValue) or tonumber(chivData.RealSkillValue) or 0) or 0
		local mageVal = mageData and (tonumber(mageData.TempSkillValue) or tonumber(mageData.RealSkillValue) or 0) or 0
		if chivVal >= 400 and chivVal >= mageVal then
			return "chivalry"
		end
	end
	return "magery"
end

function HUD.GetDefaultSpellForSlot(slotIdx)
	slotIdx = tonumber(slotIdx) or 1
	local school = HUD.DetectDefaultSchool()
	local defs = (school == "chivalry") and HUD.DEFAULT_SPELLS_CHIVALRY or HUD.DEFAULT_SPELLS_MAGERY
	return defs[slotIdx] or 0
end

function HUD.GetSpellSlotConfig(slotIdx)
	slotIdx = math.max(1, math.min(3, tonumber(slotIdx) or 1))
	local spellKey = HUD.SLOT_SPELL_PREFIX .. tostring(slotIdx) .. "_Spell"
	local selfKey  = HUD.SLOT_SPELL_PREFIX .. tostring(slotIdx) .. "_Self"

	local savedSpell = (Interface and Interface.LoadNumber) and Interface.LoadNumber(spellKey, -1) or -1
	savedSpell = tonumber(savedSpell) or -1

	local spellId
	if savedSpell < 0 then
		-- First run / Auto mode
		spellId = HUD.GetDefaultSpellForSlot(slotIdx)
	else
		spellId = savedSpell -- 0 = explicitly cleared, >0 = assigned
	end

	local meta = HUD.GetSpellMeta(spellId)
	local defaultSelf = (meta and meta.notarget ~= true and meta.cursorOnly ~= true and meta.selfDefault ~= false) and 1 or 0
	local savedSelf = (Interface and Interface.LoadNumber) and Interface.LoadNumber(selfKey, -1) or -1
	savedSelf = tonumber(savedSelf) or -1

	local selfCast
	if meta and (meta.notarget == true or meta.cursorOnly == true) then
		selfCast = false
	elseif savedSelf < 0 then
		selfCast = (defaultSelf == 1)
	else
		selfCast = (savedSelf ~= 0)
	end

	return spellId, selfCast, (savedSpell < 0)
end

function HUD.SetSpellSlotConfig(slotIdx, spellId, selfCast)
	slotIdx = math.max(1, math.min(3, tonumber(slotIdx) or 1))
	spellId = tonumber(spellId) or 0
	local spellKey = HUD.SLOT_SPELL_PREFIX .. tostring(slotIdx) .. "_Spell"
	local selfKey  = HUD.SLOT_SPELL_PREFIX .. tostring(slotIdx) .. "_Self"

	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(spellKey, spellId)
		if selfCast ~= nil then
			Interface.SaveNumber(selfKey, selfCast and 1 or 0)
		elseif spellId > 0 then
			local meta = HUD.GetSpellMeta(spellId)
			local autoSelf = (meta and meta.notarget ~= true and meta.cursorOnly ~= true and meta.selfDefault ~= false) and 1 or 0
			Interface.SaveNumber(selfKey, autoSelf)
		else
			Interface.SaveNumber(selfKey, -1)
		end
	end
	HUD.SlotRenderCache[slotIdx] = nil
	HUD.RefreshSpellSlots()
end

----------------------------------------------------------------
-- 3. Dynamic Layout Engine (BUG-194: Neo Classic vs Tactical Sharp x Portrait x 3-Slots)
----------------------------------------------------------------
function HUD.ComputeLayoutSpec(mode, showPortrait, showSlots)
	mode = mode or HUD.GetStyleMode()
	if mode == HUD.LAYOUT_MODES.COMPACT then
		mode = HUD.STYLE_MODES.TACTICAL
	elseif mode ~= HUD.STYLE_MODES.TACTICAL then
		mode = HUD.STYLE_MODES.CLASSIC
	end
	if showPortrait == nil then
		showPortrait = HUD.GetShowPortrait()
	end
	if showSlots == nil then
		showSlots = HUD.GetShowSlots()
	end

	if mode == HUD.STYLE_MODES.TACTICAL then
		-- Plan 3: Tactical Sharp (4px Notoriety Bar + Oversized 24px HP + Side-by-Side 20px MP/ST)
		if showPortrait then
			return {
				mode = mode, showPortrait = true, showSlots = showSlots, showNotoAccent = true,
				winW = showSlots and 278 or 250, winH = 62,
				portX = 9, portY = 7, ringDiam = 54, wellDiam = 48, portDiam = 44,
				hp   = { x = 64,  y = 7,  w = 178, h = 24 },
				mana = { x = 64,  y = 34, w = 87,  h = 20 },
				stam = { x = 155, y = 34, w = 87,  h = 20 },
				divX = 246, slotX = 250, slotYs = { 4, 22, 40 },
				compactSideBySide = true,
			}
		else
			return {
				mode = mode, showPortrait = false, showSlots = showSlots, showNotoAccent = true,
				winW = showSlots and 224 or 196, winH = 62,
				portX = 0, portY = 0, ringDiam = 0, wellDiam = 0, portDiam = 0,
				hp   = { x = 10,  y = 7,  w = 178, h = 24 },
				mana = { x = 10,  y = 34, w = 87,  h = 20 },
				stam = { x = 101, y = 34, w = 87,  h = 20 },
				divX = 192, slotX = 196, slotYs = { 4, 22, 40 },
				compactSideBySide = true,
			}
		end
	end

	-- Plan 2 (Default): Neo Classic (BUG-206 / BUG-209: Transparent parent + Rounded Steel Bevel 9-slice + Giant 72px Protruding Medallion, all 3 bars cleanly inside inner steel cavity)
	if showPortrait then
		local winW = showSlots and 292 or 264
		return {
			mode = mode, showPortrait = true, showSlots = showSlots, showNotoAccent = false,
			useSteelFrame = true,
			winW = winW, winH = 74,
			frame = { x = 28, y = 5, w = winW - 28, h = 64 },
			-- Medallion center (36, 37) -> 72px ring at (0, 1) protrudes above & below steel frame (y=5..69)
			portX = 5, portY = 6, ringDiam = 72, wellDiam = 62, portDiam = 58,
			hp   = { x = 76, y = 12, w = 176, h = 16 },
			mana = { x = 76, y = 29, w = 176, h = 16 },
			stam = { x = 76, y = 46, w = 176, h = 16 },
			divX = 256, divY = 12, divH = 50,
			slotX = 260, slotYs = { 11, 29, 47 },
			compactSideBySide = false,
		}
	else
		local winW = showSlots and 220 or 192
		return {
			mode = mode, showPortrait = false, showSlots = showSlots, showNotoAccent = true,
			useSteelFrame = true,
			winW = winW, winH = 68,
			frame = { x = 0, y = 2, w = winW, h = 64 },
			accentX = 4, accentY = 6, accentH = 56,
			portX = 0, portY = 0, ringDiam = 0, wellDiam = 0, portDiam = 0,
			hp   = { x = 11, y = 9,  w = 172, h = 16 },
			mana = { x = 11, y = 26, w = 172, h = 16 },
			stam = { x = 11, y = 43, w = 172, h = 16 },
			divX = 186, divY = 9, divH = 50,
			slotX = 190, slotYs = { 8, 26, 44 },
			compactSideBySide = false,
		}
	end
end

local function PositionBarBox(win, boxPrefix, key, geom, isTactical)
	local box = win .. boxPrefix
	if not DoesWindowNameExist(box) then return end
	WindowClearAnchors(box)
	WindowAddAnchor(box, "topleft", win, "topleft", geom.x, geom.y)
	WindowSetDimensions(box, geom.w, geom.h)

	local innerW = math.max(10, geom.w - 2)
	local innerH = math.max(6,  geom.h - 2)
	HUD.BarGeom[key] = { maxW = innerW, h = innerH }
	HUD.BarStateCache[key] = { fillW = -1, spark = nil, state = -1 }

	if DoesWindowNameExist(box .. "Spark") then
		WindowSetDimensions(box .. "Spark", 2, innerH)
	end

	-- BUG-194: Hide left HP/Mana/ST tags in both Neo Classic & Tactical Sharp for zero eye-travel centered numerals
	local tagName = win .. key .. "Tag"
	if DoesWindowNameExist(tagName) then
		WindowSetShowing(tagName, false)
	end

	-- BUG-210: Direct child label inside *Box guarantees rendering above Fill/Gloss/Spark (zero sibling occlusion!)
	local valName = win .. boxPrefix .. "ValText"
	local valSc
	if isTactical then
		valSc = (key == "HP") and 0.94 or 0.82
	else
		valSc = 0.78
	end
	HUD.LabelScales[boxPrefix .. "ValText"] = valSc

	local lblW = math.floor(math.max(40, geom.w - 4) / valSc + 0.5)
	local lblH = math.max(24, math.floor((geom.h + 6) / valSc + 0.5))

	if DoesWindowNameExist(valName) then
		WindowClearAnchors(valName)
		WindowAddAnchor(valName, "center", box, "center", 0, 0)
		WindowSetDimensions(valName, lblW, lblH)
		WindowSetAlpha(valName, 1.0)
		WindowSetShowing(valName, true)
	end
end

function HUD.ApplyLayout()
	local win = HUD.WindowName
	if not DoesWindowNameExist(win) then return end

	local mode = HUD.GetStyleMode()
	local showPortrait = HUD.GetShowPortrait()
	local showSlots    = HUD.GetShowSlots()
	HUD.CurrentStyleMode    = mode
	HUD.CurrentLayoutMode   = mode
	HUD.CurrentShowPortrait = showPortrait
	HUD.CurrentShowSlots    = showSlots
	local sig = mode .. "|" .. (showPortrait and "1" or "0") .. "|" .. (showSlots and "1" or "0")
	if HUD.LastLayoutSig == sig then
		return
	end
	HUD.LastLayoutSig = sig

	local isTactical = (mode == HUD.STYLE_MODES.TACTICAL)
	local spec = HUD.ComputeLayoutSpec(mode, showPortrait, showSlots)
	HUD.WIDTH  = spec.winW
	HUD.HEIGHT = spec.winH
	WindowSetDimensions(win, spec.winW, spec.winH)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].width  = spec.winW
		Artemis.UI.Windows[win].height = spec.winH
	end

	-- 0. Chrome frame styling (BUG-206: Rounded Steel Bevel 9-slice on transparent parent for Classic vs Sharp Dark Rect for Tactical)
	local useSteel = (spec.useSteelFrame == true)
	if DoesWindowNameExist(win .. "SteelFrame") then
		WindowSetShowing(win .. "SteelFrame", useSteel)
		if useSteel and spec.frame then
			WindowClearAnchors(win .. "SteelFrame")
			WindowAddAnchor(win .. "SteelFrame", "topleft", win, "topleft", spec.frame.x, spec.frame.y)
			WindowSetDimensions(win .. "SteelFrame", spec.frame.w, spec.frame.h)
			WindowSetTintColor(win .. "SteelFrame", 255, 255, 255)
			WindowSetAlpha(win .. "SteelFrame", 1.0)
		end
	end
	local rectParts = { "OuterEdge", "Border", "TopHi", "BG" }
	for i = 1, #rectParts do
		local rp = win .. rectParts[i]
		if DoesWindowNameExist(rp) then
			WindowSetShowing(rp, not useSteel)
		end
	end
	if not useSteel then
		ApplyColor(win .. "OuterEdge", HUD.CHROME.OUTER_EDGE)
		ApplyColor(win .. "Border",    HUD.CHROME.BORDER_TACTICAL)
		ApplyColor(win .. "TopHi",     HUD.CHROME.TOP_HI)
		ApplyColor(win .. "BG",        HUD.CHROME.BG)
	end

	-- 1. Left 4px Notoriety Accent Bar
	if DoesWindowNameExist(win .. "NotoAccent") then
		WindowSetShowing(win .. "NotoAccent", spec.showNotoAccent == true)
		if spec.showNotoAccent then
			WindowClearAnchors(win .. "NotoAccent")
			WindowAddAnchor(win .. "NotoAccent", "topleft", win, "topleft", spec.accentX or 2, spec.accentY or 2)
			WindowSetDimensions(win .. "NotoAccent", 4, spec.accentH or math.max(10, spec.winH - 4))
		end
	end

	-- 2. Circular Portrait Well / Avatar / Medallion Ring Overlay
	local ringW = win .. "PortraitRing"
	local wellW = win .. "PortraitWell"
	local portW = win .. "Portrait"
	if spec.showPortrait then
		if DoesWindowNameExist(wellW) then
			WindowClearAnchors(wellW)
			WindowAddAnchor(wellW, "topleft", win, "topleft", spec.portX, spec.portY)
			WindowSetDimensions(wellW, spec.wellDiam, spec.wellDiam)
			DynamicImageSetTextureDimensions(wellW, 128, 128)
			DynamicImageSetTextureScale(wellW, 1.0)
			DynamicImageSetTexture(wellW, "artemis_hud_circle_aa", 0, 0)
			WindowSetShowing(wellW, true)
		end
		if DoesWindowNameExist(portW) then
			WindowSetDimensions(portW, spec.portDiam, spec.portDiam)
			WindowSetShowing(portW, true)
		end
		if DoesWindowNameExist(ringW) then
			WindowClearAnchors(ringW)
			WindowAddAnchor(ringW, "center", wellW, "center", 0, 0)
			WindowSetDimensions(ringW, spec.ringDiam, spec.ringDiam)
			DynamicImageSetTextureDimensions(ringW, 128, 128)
			DynamicImageSetTextureScale(ringW, 1.0)
			DynamicImageSetTexture(ringW, useSteel and "artemis_hud_medallion_ring" or "artemis_hud_ring_aa", 0, 0)
			WindowSetShowing(ringW, true)
		end
		HUD.LastPortraitSig = ""
	else
		if DoesWindowNameExist(ringW) then WindowSetShowing(ringW, false) end
		if DoesWindowNameExist(wellW) then WindowSetShowing(wellW, false) end
		if DoesWindowNameExist(portW) then WindowSetShowing(portW, false) end
	end

	-- 3. Bars (HP / Mana / Stamina) & Style-Specific Stamina Palette
	PositionBarBox(win, "HPBox",   "HP",   spec.hp,   isTactical)
	PositionBarBox(win, "ManaBox", "Mana", spec.mana, isTactical)
	PositionBarBox(win, "StamBox", "Stam", spec.stam, isTactical)
	if HUD.StyleBarBoxStatic then
		HUD.StyleBarBoxStatic(win, "StamBox", isTactical and HUD.BAR_PALETTES.STAM_TACTICAL or HUD.BAR_PALETTES.STAM_CLASSIC)
	end

	-- 4. Right-Side Divider & 3 Spell Slots
	local divW = win .. "SlotsDivider"
	if DoesWindowNameExist(divW) then
		WindowSetShowing(divW, spec.showSlots == true)
		if spec.showSlots and spec.divX then
			WindowClearAnchors(divW)
			WindowAddAnchor(divW, "topleft", win, "topleft", spec.divX, spec.divY or 6)
			WindowSetDimensions(divW, 1, spec.divH or math.max(40, spec.winH - 12))
		end
	end
	local slotYs = spec.slotYs or { 6, 25, 44 }
	for i = 1, 3 do
		local sWin = win .. "Slot" .. tostring(i)
		if DoesWindowNameExist(sWin) then
			WindowSetShowing(sWin, spec.showSlots == true)
			if spec.showSlots and spec.slotX then
				WindowClearAnchors(sWin)
				WindowAddAnchor(sWin, "topleft", win, "topleft", spec.slotX, slotYs[i])
			end
		end
	end

	-- Force refresh of text, notoriety tint, portrait, and spell slots
	HUD.LastTextCache = {}
	HUD._LastBarState = nil
	HUD.LastNotoIdx = -1
	HUD.LastVisualState = -1
	HUD.SlotRenderCache = {}
	HUD.SetWindowScalePct(HUD.GetSavedScalePct())
	HUD.RefreshSpellSlots()
end

----------------------------------------------------------------
-- 4. Circular Portrait Rendering & Notoriety Sync
----------------------------------------------------------------
function HUD.UpdatePortrait(playerId, force)
	local win = HUD.WindowName
	local pWin = win .. "Portrait"
	if not DoesWindowNameExist(pWin) then return end
	if not HUD.CurrentShowPortrait then
		WindowSetShowing(pWin, false)
		return
	end

	playerId = tonumber(playerId) or HUD.GetPlayerId()
	if not playerId or playerId <= 0 then
		WindowSetShowing(pWin, false)
		return
	end

	local mode = HUD.CurrentStyleMode
	local diam = (mode == HUD.STYLE_MODES.TACTICAL) and 44 or 58
	local textureData = SystemData and SystemData.PaperdollTexture and SystemData.PaperdollTexture[playerId]

	if textureData ~= nil then
		local isLeg = tonumber(textureData.IsLegacy) or 0
		local xOff  = tonumber(textureData.xOffset) or 0
		local yOff  = tonumber(textureData.yOffset) or 0
		local sig   = string.format("pd:%d:%d:%d:%d:%d", playerId, diam, isLeg, xOff, yOff)
		if not force and HUD.LastPortraitSig == sig then
			return
		end
		HUD.LastPortraitSig = sig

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
			pcall(CircleImageSetTexture, pWin, "paperdoll_texture" .. tostring(playerId), ox, oy)
		end
		WindowSetTintColor(pWin, 255, 255, 255)
		WindowSetAlpha(pWin, 1.0)
		WindowSetShowing(pWin, true)
		return
	end

	local fallbackSig = string.format("mob:%d:%d", playerId, diam)
	if not force and HUD.LastPortraitSig == fallbackSig then
		return
	end
	HUD.LastPortraitSig = fallbackSig

	if UpdatePortrait then
		pcall(UpdatePortrait, "status_portrait", true, playerId)
	end
	WindowSetDimensions(pWin, diam, diam)
	if CircleImageSetTextureScale then
		pcall(CircleImageSetTextureScale, pWin, diam / 56.0)
	end
	if CircleImageSetTexture then
		pcall(CircleImageSetTexture, pWin, "status_portrait", 32, 32)
	end
	WindowSetTintColor(pWin, 255, 255, 255)
	WindowSetAlpha(pWin, 1.0)
	WindowSetShowing(pWin, true)
end

function HUD.OnPaperdollUpdated()
	local updId = WindowData and tonumber(WindowData.UpdateInstanceId) or 0
	local pid = HUD.GetPlayerId()
	if pid > 0 and (updId == 0 or updId == pid) then
		HUD.UpdatePortrait(pid, true)
	end
end
_G.ArtemisPlayerHUDOnPaperdollUpdated = HUD.OnPaperdollUpdated

function HUD.UpdateNotorietyColors(notoIdx)
	local win = HUD.WindowName
	local col = HUD.GetNotorietyColor(notoIdx)
	if DoesWindowNameExist(win .. "PortraitRing") then
		WindowSetTintColor(win .. "PortraitRing", col.r, col.g, col.b)
		WindowSetAlpha(win .. "PortraitRing", 1.0)
	end
	if DoesWindowNameExist(win .. "NotoAccent") then
		WindowSetTintColor(win .. "NotoAccent", col.r, col.g, col.b)
		WindowSetAlpha(win .. "NotoAccent", 0.96)
	end
end

----------------------------------------------------------------
-- 5. Modern Flat Bar Rendering (Diff-Cached, Zero Allocation)
----------------------------------------------------------------
local function StyleBarBoxStatic(win, boxPrefix, pal)
	local box = win .. boxPrefix
	ApplyColor(box .. "Border", pal.border)
	ApplyColor(box .. "Track",  pal.track)
	ApplyColor(box .. "Fill",   pal.fill)
	ApplyColor(box .. "Gloss",  pal.gloss)
	ApplyColor(box .. "Spark",  pal.spark)
end
HUD.StyleBarBoxStatic = StyleBarBoxStatic

local function SetBarValueText(win, key, str)
	if HUD.LastTextCache[key] == str then
		return
	end
	HUD.LastTextCache[key] = str
	local wStr = W(str)
	local tx = win .. key .. "BoxValText"
	if DoesWindowNameExist(tx) then
		LabelSetTextColor(tx, 255, 255, 255)
		LabelSetText(tx, wStr)
		if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
			Artemis.UI.ForceLabelColor(tx, 255, 255, 255, true)
		end
		WindowSetAlpha(tx, 1.0)
		WindowSetShowing(tx, true)
	end
end

local function UpdateBarFillBox(win, boxPrefix, key, curVal, maxVal)
	local geom  = HUD.BarGeom[key]
	local state = HUD.BarStateCache[key]
	if not geom or not state then return end

	local box = win .. boxPrefix
	local fillWin  = box .. "Fill"
	local glossWin = box .. "Gloss"
	local sparkWin = box .. "Spark"
	if not DoesWindowNameExist(fillWin) then return end

	local cur = tonumber(curVal) or 0
	local mx  = math.max(1, tonumber(maxVal) or 1)
	local ratio = math.max(0.0, math.min(1.0, cur / mx))
	local fillW = math.floor(geom.maxW * ratio + 0.5)
	local showSpark = (ratio > 0.02 and ratio < 0.995 and fillW >= 4)

	if state.fillW ~= fillW then
		state.fillW = fillW
		if fillW <= 0 then
			WindowSetShowing(fillWin, false)
			if DoesWindowNameExist(glossWin) then WindowSetShowing(glossWin, false) end
		else
			WindowSetShowing(fillWin, true)
			WindowSetDimensions(fillWin, fillW, geom.h)
			if DoesWindowNameExist(glossWin) then
				WindowSetShowing(glossWin, true)
			end
		end
	end
	if state.spark ~= showSpark then
		state.spark = showSpark
		if DoesWindowNameExist(sparkWin) then
			WindowSetShowing(sparkWin, showSpark)
		end
	end
end

----------------------------------------------------------------
-- 6. Right-Side 3 Quick-Cast Spell Slots (Render / Cast / D&D / Picker)
----------------------------------------------------------------
function HUD.RefreshSpellSlots()
	local win = HUD.WindowName
	if not DoesWindowNameExist(win) then return end
	if not HUD.GetShowSlots() then
		return
	end

	for i = 1, 3 do
		local sWin = win .. "Slot" .. tostring(i)
		if DoesWindowNameExist(sWin) then
			local spellId, selfCast = HUD.GetSpellSlotConfig(i)
			local sig = tostring(spellId) .. "|" .. (selfCast and "1" or "0")
			if HUD.SlotRenderCache[i] ~= sig then
				HUD.SlotRenderCache[i] = sig
				ApplyColor(sWin .. "Border", HUD.CHROME.SLOT_BORDER)
				ApplyColor(sWin .. "BG",     HUD.CHROME.SLOT_BG)

				local iconWin  = sWin .. "Icon"
				local emptyWin = sWin .. "Empty"
				local dotWin   = sWin .. "SelfDot"

				local rendered = false
				if spellId > 0 and GetAbilityData and GetIconData then
					local iconId = GetAbilityData(spellId)
					if iconId and iconId > 0 then
						local tex, tx, ty = GetIconData(iconId)
						if tex and tex ~= "" and DoesWindowNameExist(iconWin) then
							WindowSetDimensions(iconWin, 16, 16)
							DynamicImageSetTextureDimensions(iconWin, 16, 16)
							DynamicImageSetTexture(iconWin, tex, tx or 0, ty or 0)
							DynamicImageSetTextureScale(iconWin, 16.0 / 64.0)
							WindowSetTintColor(iconWin, 255, 255, 255)
							WindowSetAlpha(iconWin, 1.0)
							WindowSetShowing(iconWin, true)
							rendered = true
						end
					end
				end

				if rendered then
					if DoesWindowNameExist(emptyWin) then
						WindowSetShowing(emptyWin, false)
					end
					if DoesWindowNameExist(dotWin) then
						WindowSetShowing(dotWin, true)
						ApplyColor(dotWin, selfCast and HUD.CHROME.SELF_DOT_ON or HUD.CHROME.SELF_DOT_OFF)
					end
				else
					if DoesWindowNameExist(iconWin) then
						WindowSetShowing(iconWin, false)
					end
					if DoesWindowNameExist(emptyWin) then
						LabelSetText(emptyWin, W("+"))
						LabelSetTextColor(emptyWin, 140, 158, 184)
						WindowSetShowing(emptyWin, true)
					end
					if DoesWindowNameExist(dotWin) then
						WindowSetShowing(dotWin, false)
					end
				end
			end
		end
	end
end

function HUD.CastSpellSlot(slotIdx)
	local spellId, selfCast = HUD.GetSpellSlotConfig(slotIdx)
	if not spellId or spellId <= 0 then
		HUD.OpenSpellSlotMenu(slotIdx)
		return
	end
	local meta = HUD.GetSpellMeta(spellId)
	local pid  = HUD.GetPlayerId()
	local isNoTarget = (meta and (meta.notarget == true or meta.cursorOnly == true))

	if selfCast and not isNoTarget and pid > 0 and UserActionCastSpellOnId then
		UserActionCastSpellOnId(spellId, pid)
	elseif UserActionCastSpell then
		UserActionCastSpell(spellId)
	end
end

local function ResolveSlotIndexFromActive()
	local active = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name or ""
	if active ~= "" and DoesWindowNameExist(active) then
		local id = tonumber(WindowGetId(active)) or 0
		if id >= 1 and id <= 3 then
			return id, active
		end
		local idxStr = string.match(active, "Slot([1-3])$")
		if idxStr then
			return tonumber(idxStr), active
		end
	end
	return 0, active
end

function HUD.OnSpellSlotLButtonUp()
	local slotIdx = ResolveSlotIndexFromActive()
	if slotIdx < 1 or slotIdx > 3 then return end

	-- 1. Check if player is dropping a dragged Spell onto this slot!
	if SystemData and SystemData.DragItem then
		local dt = SystemData.DragItem.DragType
		if dt == SystemData.DragItem.TYPE_ACTION then
			local at = SystemData.DragItem.actionType
			local aid = tonumber(SystemData.DragItem.actionId) or 0
			if SystemData.UserAction and at == SystemData.UserAction.TYPE_SPELL and aid > 0 then
				HUD.SetSpellSlotConfig(slotIdx, aid, nil)
				local meta = HUD.GetSpellMeta(aid)
				local spName = (meta and meta.name) or ("Spell #" .. tostring(aid))
				if WindowUtils and WindowUtils.SendOverheadText then
					pcall(WindowUtils.SendOverheadText, W("スロット" .. tostring(slotIdx) .. ": " .. spName), 1152, true)
				end
				return
			end
			return
		elseif dt == SystemData.DragItem.TYPE_ITEM then
			local pid = HUD.GetPlayerId()
			if pid > 0 and DragSlotDropObjectToObject then
				DragSlotDropObjectToObject(pid)
			end
			return
		end
	end

	-- 2. Normal left-click: cast assigned spell (or open picker if empty)
	HUD.CastSpellSlot(slotIdx)
end

function HUD.OnSpellSlotRButtonUp()
	local slotIdx = ResolveSlotIndexFromActive()
	if slotIdx < 1 or slotIdx > 3 then return end
	HUD.OpenSpellSlotMenu(slotIdx)
end

function HUD.OnSpellSlotMouseOver()
	local slotIdx, sWin = ResolveSlotIndexFromActive()
	if slotIdx < 1 or slotIdx > 3 or sWin == "" then return end

	ApplyColor(sWin .. "Border", HUD.CHROME.SLOT_HOVER_B)
	ApplyColor(sWin .. "BG",     HUD.CHROME.SLOT_HOVER_G)

	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		local spellId, selfCast = HUD.GetSpellSlotConfig(slotIdx)
		local msg
		if spellId > 0 then
			local meta = HUD.GetSpellMeta(spellId)
			local spName = (meta and meta.name) or ("Spell #" .. tostring(spellId))
			local modeTag
			if meta and (meta.notarget == true or meta.cursorOnly == true) then
				modeTag = "即時詠唱"
			elseif selfCast then
				modeTag = "自分へ自動詠唱 (Self)"
			else
				modeTag = "カーソル詠唱 (Target)"
			end
			msg = string.format(
				"スロット %d: %s [%s]\n左クリック: 詠唱 / 右クリック: 呪文変更 / D&D: 呪文登録",
				slotIdx, spName, modeTag
			)
		else
			msg = string.format(
				"スロット %d (未割り当て)\n左/右クリックで呪文を選択、または呪文アイコンをドラッグ＆ドロップ",
				slotIdx
			)
		end
		Tooltips.CreateTextOnlyTooltip(sWin, W(msg))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function HUD.OnSpellSlotMouseOverEnd()
	local slotIdx, sWin = ResolveSlotIndexFromActive()
	if slotIdx >= 1 and slotIdx <= 3 and sWin ~= "" then
		ApplyColor(sWin .. "Border", HUD.CHROME.SLOT_BORDER)
		ApplyColor(sWin .. "BG",     HUD.CHROME.SLOT_BG)
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

function HUD.OpenSpellSlotMenu(slotIdx)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	slotIdx = math.max(1, math.min(3, tonumber(slotIdx) or 1))
	HUD.ActiveMenuSlot = slotIdx
	ContextMenu.CleanUp()

	local curSpellId, curSelfCast = HUD.GetSpellSlotConfig(slotIdx)
	local curMeta = HUD.GetSpellMeta(curSpellId)
	local curName = (curSpellId > 0 and curMeta and curMeta.name) or "(なし)"

	-- Header info (disabled)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("【呪文スロット " .. tostring(slotIdx) .. "】現在: " .. curName),
		1, 0, "null", false
	)

	-- School-grouped submenus
	for gIdx, group in ipairs(HUD.SPELL_PICKER_SCHOOLS) do
		local sub = {}
		for _, sp in ipairs(group.spells) do
			local prefix = (sp.id == curSpellId) and "★ " or "    "
			table.insert(sub, {
				str        = W(prefix .. sp.name),
				flags      = 0,
				returnCode = 4000 + sp.id,
				param      = { slot = slotIdx, spellId = sp.id, selfDefault = sp.selfDefault },
			})
		end
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(group.schoolLabel),
			0, 0, "null", false, sub
		)
	end

	-- Self-Cast Toggle (only meaningful for targeted spells)
	if curSpellId > 0 and curMeta and curMeta.notarget ~= true and curMeta.cursorOnly ~= true then
		local toggleLabel = curSelfCast
			and "自分へ自動詠唱 (Self-Cast): ON → OFF (カーソル詠唱)"
			or  "自分へ自動詠唱 (Self-Cast): OFF → ON (自分へ即時)"
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(toggleLabel),
			0, 4901, { slot = slotIdx, spellId = curSpellId, nextSelf = not curSelfCast }, false
		)
	end

	-- Reset to auto-default & Clear slot
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("初期設定へ戻す (スキル自動判定)"),
		0, 4902, { slot = slotIdx }, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("このスロットを空にする (クリア)"),
		0, 4903, { slot = slotIdx }, false
	)

	ContextMenu.ActivateLuaContextMenu(HUD.OnSpellSlotMenuSelection)
end

function HUD.OnSpellSlotMenuSelection(returnCode, param)
	local code = tonumber(returnCode) or 0
	local slotIdx = (type(param) == "table" and tonumber(param.slot)) or HUD.ActiveMenuSlot or 1
	if code >= 4001 and code <= 4899 then
		local spId = (type(param) == "table" and tonumber(param.spellId)) or (code - 4000)
		local selfDef = (type(param) == "table") and param.selfDefault or nil
		HUD.SetSpellSlotConfig(slotIdx, spId, selfDef)
	elseif code == 4901 and type(param) == "table" then
		HUD.SetSpellSlotConfig(slotIdx, tonumber(param.spellId) or 0, param.nextSelf == true)
	elseif code == 4902 then
		HUD.SetSpellSlotConfig(slotIdx, -1, nil)
	elseif code == 4903 then
		HUD.SetSpellSlotConfig(slotIdx, 0, false)
	end
end

----------------------------------------------------------------
-- 7. HUD Right-Click Context Menu (Layout / Portrait / Scale 50%..110% / Actions)
----------------------------------------------------------------
function HUD.BuildSettingsSubMenuItems()
	local curStyle  = HUD.GetStyleMode()
	local showSlots = HUD.GetShowSlots()
	local showPort  = HUD.GetShowPortrait()
	local curPct    = HUD.GetSavedScalePct()
	local isEn      = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	local items = {
		{
			str        = W(((curStyle == HUD.STYLE_MODES.CLASSIC) and "★ " or "    ") .. (isEn and "Style: Neo Classic (Steel Bevel)" or "スタイル: ネオ・クラシック（重厚ベベル枠）")),
			flags      = 0,
			returnCode = 3301,
			param      = HUD.STYLE_MODES.CLASSIC,
		},
		{
			str        = W(((curStyle == HUD.STYLE_MODES.TACTICAL) and "★ " or "    ") .. (isEn and "Style: Tactical Sharp (Large HP)" or "スタイル: タクティカル・シャープ（特大HP＆発光バー）")),
			flags      = 0,
			returnCode = 3303,
			param      = HUD.STYLE_MODES.TACTICAL,
		},
		{
			str        = W(isEn
				and ("Show 3 Quick Spell Slots [" .. (showSlots and "ON" or "OFF") .. "]")
				or  ("呪文ショートカット3枠を表示 [" .. (showSlots and "ON" or "OFF") .. "]")),
			flags      = 0,
			returnCode = 3305,
			param      = not showSlots,
		},
		{
			str        = W(isEn
				and ("Show Portrait [" .. (showPort and "ON" or "OFF") .. "]")
				or  (showPort and "ポートレート表示: ON → OFF にする" or "ポートレート表示: OFF → ON にする")),
			flags      = 0,
			returnCode = 3310,
			param      = not showPort,
		},
	}

	for i = 1, #HUD.SCALE_PRESETS do
		local pct = HUD.SCALE_PRESETS[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(items, {
			str        = W(prefix .. "表示倍率: " .. tostring(pct) .. "%"),
			flags      = 0,
			returnCode = 3500 + pct,
			param      = pct,
		})
	end

	table.insert(items, {
		str        = W("自分のコンパクトHPバーを引き抜く"),
		flags      = 0,
		returnCode = 3101,
		param      = 0,
	})
	table.insert(items, {
		str        = W("キャラクターシート (詳細ステータス)"),
		flags      = 0,
		returnCode = 3104,
		param      = 0,
	})
	return items
end

function HUD.OpenSettingsMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()

	local curStyle  = HUD.GetStyleMode()
	local showSlots = HUD.GetShowSlots()
	local showPort  = HUD.GetShowPortrait()
	local curPct    = HUD.GetSavedScalePct()
	local isEn      = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(((curStyle == HUD.STYLE_MODES.CLASSIC) and "★ " or "    ") .. (isEn and "Style: Neo Classic (Steel Bevel)" or "スタイル: ネオ・クラシック（重厚ベベル枠）")),
		0, 3301, HUD.STYLE_MODES.CLASSIC, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(((curStyle == HUD.STYLE_MODES.TACTICAL) and "★ " or "    ") .. (isEn and "Style: Tactical Sharp (Large HP)" or "スタイル: タクティカル・シャープ（特大HP＆発光バー）")),
		0, 3303, HUD.STYLE_MODES.TACTICAL, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn
			and ("Show 3 Quick Spell Slots [" .. (showSlots and "ON" or "OFF") .. "]")
			or  ("呪文ショートカット3枠を表示 [" .. (showSlots and "ON" or "OFF") .. "]")),
		0, 3305, not showSlots, false
	)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn
			and ("Show Portrait [" .. (showPort and "ON" or "OFF") .. "]")
			or  (showPort and "ポートレート表示: ON → OFF にする" or "ポートレート表示: OFF → ON にする")),
		0, 3310, not showPort, false
	)

	local scaleSubMenu = {}
	for i = 1, #HUD.SCALE_PRESETS do
		local pct = HUD.SCALE_PRESETS[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(scaleSubMenu, {
			str        = W(prefix .. tostring(pct) .. "%"),
			flags      = 0,
			returnCode = 3500 + pct,
			param      = pct,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ステータスHUD 表示倍率 (" .. tostring(curPct) .. "%)"),
		0, 0, "null", false, scaleSubMenu
	)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("自分のコンパクトHPバーを引き抜く"),
		0, 3101, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ペーパードールを開く (PD)"),
		0, 3102, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("バックパックを開く (Bag)"),
		0, 3103, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("キャラクターシート (詳細ステータス)"),
		0, 3104, 0, false
	)

	ContextMenu.ActivateLuaContextMenu(HUD.OnContextMenuSelection)
end

function HUD.OpenContextMenu(winName, flags)
	local pid = HUD.GetPlayerId()
	local isMod = (flags == SystemData.ButtonFlags.SHIFT) or (flags == SystemData.ButtonFlags.CONTROL)
	if not isMod and pid > 0 and ContextMenu and ContextMenu.RequestServerContextMenu then
		ContextMenu.RequestServerContextMenu(
			pid,
			{
				text       = W("⚙ ステータスHUD設定 (表示切替・サイズ)"),
				flags      = 0,
				returnCode = -999,
				subMenu    = HUD.BuildSettingsSubMenuItems(),
			},
			HUD.OnContextMenuSelection,
			nil
		)
		return
	end
	HUD.OpenSettingsMenu()
end

function HUD.OnContextMenuSelection(returnCode, param)
	local code = tonumber(returnCode) or 0
	if code >= 3550 and code <= 3610 then
		HUD.SetWindowScalePct(tonumber(param) or (code - 3500))
		return
	elseif code == 3301 then
		HUD.SetStyleMode(HUD.STYLE_MODES.CLASSIC)
		return
	elseif code == 3302 then
		HUD.SetShowSlots(false)
		HUD.SetStyleMode(HUD.STYLE_MODES.CLASSIC)
		return
	elseif code == 3303 then
		HUD.SetStyleMode(HUD.STYLE_MODES.TACTICAL)
		return
	elseif code == 3305 then
		HUD.SetShowSlots(param == true)
		return
	elseif code == 3310 then
		HUD.SetShowPortrait(param == true)
		return
	elseif code == 3201 then
		HUD.SetFrameColorMode("both")
		return
	elseif code == 3202 then
		HUD.SetFrameColorMode("hp_only")
		return
	end

	local pid = HUD.GetPlayerId()
	if code == 3101 then
		if pid > 0 and MobileHealthBar and MobileHealthBar.CreateHealthBar then
			MobileHealthBar.CreateHealthBar(pid, true)
		end
	elseif code == 3102 then
		if Artemis.PaperdollManager and Artemis.PaperdollManager.TogglePlayerPaperdoll then
			Artemis.PaperdollManager.TogglePlayerPaperdoll()
		elseif pid > 0 and UserActionUseItem then
			UserActionUseItem(pid, true)
		end
	elseif code == 3103 then
		if Actions and Actions.ToggleInventoryWindow then
			Actions.ToggleInventoryWindow()
		end
	elseif code == 3104 then
		if Artemis.MainMenu and Artemis.MainMenu.ToggleWindow then
			Artemis.MainMenu.ToggleWindow()
		end
	end
end

----------------------------------------------------------------
-- 8. Initialization & FastTick Update Loop
----------------------------------------------------------------
function HUD.Initialize()
	local UI = Artemis.UI
	local win = HUD.WindowName

	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
	HUD.LastTextCache      = {}
	HUD.LastNotoIdx        = -1
	HUD.LastVisualState    = -1
	HUD.LastLayoutSig      = ""
	HUD.LastPortraitSig    = ""
	HUD.RegisteredPlayerId = 0
	HUD.SlotRenderCache    = {}

	CreateWindowFromTemplate(win, "ArtemisPlayerHUDTemplate", "Root")
	WindowSetMovable(win, true)
	if WindowData and WindowData.Paperdoll and WindowData.Paperdoll.Event then
		WindowRegisterEventHandler(win, WindowData.Paperdoll.Event, "ArtemisPlayerHUDOnPaperdollUpdated")
	end

	-- Restore saved position or default anchor (x=12, y=52 for 1280x720 minimum spec)
	local posKeyX = "ArtemisPosV3_" .. win .. "_X"
	local posKeyY = "ArtemisPosV3_" .. win .. "_Y"
	local savedX = (Interface and Interface.LoadNumber) and Interface.LoadNumber(posKeyX, nil) or nil
	local savedY = (Interface and Interface.LoadNumber) and Interface.LoadNumber(posKeyY, nil) or nil

	if savedX ~= nil and savedY ~= nil and savedX >= 0 and savedY >= 0 and savedX < 3000 and savedY < 2000 then
		UI.Anchor(win, "topleft", "Root", "topleft", savedX, savedY)
	else
		UI.Anchor(win, "topleft", "Root", "topleft", 12, 52)
	end

	-- Apply fixed modern dark steel chrome styling
	ApplyColor(win .. "OuterEdge",    HUD.CHROME.OUTER_EDGE)
	ApplyColor(win .. "Border",       HUD.CHROME.BORDER_CLASSIC)
	ApplyColor(win .. "TopHi",        HUD.CHROME.TOP_HI)
	ApplyColor(win .. "BG",           HUD.CHROME.BG)
	ApplyColor(win .. "PortraitWell", HUD.CHROME.PORT_WELL)
	ApplyColor(win .. "SlotsDivider", HUD.CHROME.DIVIDER)

	StyleBarBoxStatic(win, "HPBox",   HUD.BAR_PALETTES.HP_NORMAL)
	StyleBarBoxStatic(win, "ManaBox", HUD.BAR_PALETTES.MANA)
	StyleBarBoxStatic(win, "StamBox", HUD.BAR_PALETTES.STAM_CLASSIC)

	if DoesWindowNameExist(win .. "HPTag")   then LabelSetText(win .. "HPTag",   W("HP")) end
	if DoesWindowNameExist(win .. "ManaTag") then LabelSetText(win .. "ManaTag", W("MP")) end
	if DoesWindowNameExist(win .. "StamTag") then LabelSetText(win .. "StamTag", W("ST")) end

	UI.Windows[win] = {
		name      = win,
		width     = HUD.WIDTH,
		height    = HUD.HEIGHT,
		movable   = true,
		savePos   = true,
		onLButtonDown = function()
			local pid = HUD.GetPlayerId()
			if pid > 0 and HandleSingleLeftClkTarget then
				HandleSingleLeftClkTarget(pid)
			end
		end,
		onLButtonUp = function()
			local pid = HUD.GetPlayerId()
			if pid > 0 and SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
				if DragSlotDropObjectToObject then
					DragSlotDropObjectToObject(pid)
				end
			end
		end,
		onLButtonDblClk = function()
			local pid = HUD.GetPlayerId()
			if pid > 0 and UserActionUseItem then
				UserActionUseItem(pid, false)
			end
		end,
		onRClick = function(winName, flags)
			HUD.OpenContextMenu(winName, flags)
		end,
		onMouseOver = function()
			local pid = HUD.GetPlayerId()
			if pid > 0 and ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties then
				ItemProperties.SetActiveItem({
					windowName = win,
					itemId     = pid,
					itemType   = WindowData.ItemProperties.TYPE_ITEM,
				})
			end
		end,
		onMouseOverEnd = function()
			if ItemProperties and ItemProperties.ClearMouseOverItem then
				ItemProperties.ClearMouseOverItem()
			end
		end,
		onCtrlWheel = function(_, delta)
			local nextPct = UI.StepChoiceValue(HUD.GetSavedScalePct(), HUD.SCALE_PRESETS, delta)
			if nextPct then
				HUD.SetWindowScalePct(nextPct)
			end
		end,
	}

	-- Apply active layout, portrait, spell slots & saved scale (50%..110%)
	HUD.ApplyLayout()
	WindowSetShowing(win, true)

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("PlayerHUDUpdate", "fast", HUD.Update)
	end

	HUD.Update()
end

function HUD.Update()
	local win = HUD.WindowName
	if not DoesWindowNameExist(win) or not WindowData or not WindowData.PlayerStatus then
		return
	end
	-- BUG-577 (PB-12): Read WindowData.PlayerStatus directly instead of allocating an 18-key table at 20Hz
	local ps  = WindowData.PlayerStatus
	local pid = tonumber(ps.PlayerId) or 0
	if pid > 0 then
		HUD.EnsurePlayerRegistered(pid)
		HUD.UpdatePortrait(pid, false)
	end

	-- 1. Dynamic Notoriety Color (Green / Blue / Red / Orange / Grey / Yellow)
	local notoIdx = HUD.GetPlayerNotorietyIndex(pid)
	if notoIdx ~= HUD.LastNotoIdx then
		HUD.LastNotoIdx = notoIdx
		HUD.UpdateNotorietyColors(notoIdx)
	end

	-- 2. HP Visual State (Normal Crimson / Poison Green / Mortal Amber)
	local visualState = 0
	if Artemis and Artemis.DataStore and Artemis.DataStore.GetPlayerVisualState then
		visualState = Artemis.DataStore.GetPlayerVisualState()
	elseif pid > 0 and WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[pid] then
		visualState = tonumber(WindowData.HealthBarColor[pid].VisualStateId) or 0
	end
	if visualState ~= HUD.LastVisualState then
		HUD.LastVisualState = visualState
		local hpPal = HUD.BAR_PALETTES.HP_NORMAL
		if visualState == 1 then
			hpPal = HUD.BAR_PALETTES.HP_POISON
		elseif visualState == 2 then
			hpPal = HUD.BAR_PALETTES.HP_MORTAL
		end
		StyleBarBoxStatic(win, "HPBox", hpPal)
	end

	-- 3. Update Bar Fills & Compact / Standard Numeric Text (dirty-gated per bar, 0 string allocs when unchanged)
	local curHP   = tonumber(ps.CurrentHealth)  or 0
	local maxHP   = tonumber(ps.MaxHealth)      or 0
	local curMana = tonumber(ps.CurrentMana)    or 0
	local maxMana = tonumber(ps.MaxMana)        or 0
	local curStam = tonumber(ps.CurrentStamina) or 0
	local maxStam = tonumber(ps.MaxStamina)     or 0

	local isTactical = (HUD.CurrentStyleMode == HUD.STYLE_MODES.TACTICAL)
	local bs = HUD._LastBarState
	if not bs then
		bs = {}
		HUD._LastBarState = bs
	end
	if bs.isTactical ~= isTactical or bs.curHP ~= curHP or bs.maxHP ~= maxHP then
		bs.curHP = curHP
		bs.maxHP = maxHP
		UpdateBarFillBox(win, "HPBox", "HP", curHP, maxHP)
		SetBarValueText(win, "HP", isTactical and string.format("%d / %d", curHP, maxHP) or string.format("%d/%d", curHP, maxHP))
	end
	if bs.isTactical ~= isTactical or bs.curMana ~= curMana or bs.maxMana ~= maxMana then
		bs.curMana = curMana
		bs.maxMana = maxMana
		UpdateBarFillBox(win, "ManaBox", "Mana", curMana, maxMana)
		SetBarValueText(win, "Mana", isTactical and tostring(curMana) or string.format("%d/%d", curMana, maxMana))
	end
	if bs.isTactical ~= isTactical or bs.curStam ~= curStam or bs.maxStam ~= maxStam then
		bs.curStam = curStam
		bs.maxStam = maxStam
		UpdateBarFillBox(win, "StamBox", "Stam", curStam, maxStam)
		SetBarValueText(win, "Stam", isTactical and tostring(curStam) or string.format("%d/%d", curStam, maxStam))
	end
	bs.isTactical = isTactical
end

----------------------------------------------------------------
-- 9. Live In-Game Self-Test Suite (BUG-129)
----------------------------------------------------------------
function HUD.RunSelfTestSuite()
	local passed, failed = 0, 0
	local function check(name, cond, detail)
		if cond then
			passed = passed + 1
		else
			failed = failed + 1
			if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
				pcall(PrintWStringToChatWindow, W("[PlayerHUD SelfTest FAIL] " .. tostring(name) .. " : " .. tostring(detail)), SystemData.ChatLogFilters.SYSTEM)
			end
		end
	end

	-- 1. All 3 layouts x Portrait ON/OFF geometry specs
	local s1 = HUD.ComputeLayoutSpec(HUD.LAYOUT_MODES.STANDARD_SLOTS, true)
	local s2 = HUD.ComputeLayoutSpec(HUD.LAYOUT_MODES.STANDARD_CLEAN, true)
	local s3 = HUD.ComputeLayoutSpec(HUD.LAYOUT_MODES.COMPACT, true)
	local s4 = HUD.ComputeLayoutSpec(HUD.LAYOUT_MODES.COMPACT, false)
	check("standard_slots_size", s1.winW == 306 and s1.winH == 70 and s1.showSlots == true, tostring(s1.winW) .. "x" .. tostring(s1.winH))
	check("standard_clean_size", s2.winW == 278 and s2.winH == 70 and s2.showSlots == false, tostring(s2.winW) .. "x" .. tostring(s2.winH))
	check("compact_port_size",   s3.winW == 268 and s3.winH == 52 and s3.compactSideBySide == true, tostring(s3.winW) .. "x" .. tostring(s3.winH))
	check("compact_noport_size", s4.winW == 222 and s4.winH == 48 and s4.showNotoAccent == true, tostring(s4.winW) .. "x" .. tostring(s4.winH))

	-- 2. Scale presets 50%..110%
	check("scale_bounds", HUD.SCALE_MIN == 50 and HUD.SCALE_MAX == 110 and #HUD.SCALE_PRESETS == 7, tostring(#HUD.SCALE_PRESETS))

	-- 3. Five core Notoriety colors distinct (Green / Blue / Red / Orange / Grey)
	local cGreen  = HUD.GetNotorietyColor(3)
	local cBlue   = HUD.GetNotorietyColor(2)
	local cRed    = HUD.GetNotorietyColor(7)
	local cOrange = HUD.GetNotorietyColor(6)
	local cGrey   = HUD.GetNotorietyColor(5)
	check("noto_5colors",
		cGreen.g > 180 and cBlue.b > 200 and cRed.r > 200 and cOrange.r > 200 and cOrange.g > 120 and cGrey.r == 156,
		"notoriety RGB mismatch"
	)

	-- 4. Window, labels & slot elements exist live
	local win = HUD.WindowName
	check("hud_window_exists", DoesWindowNameExist(win), win)
	check("hud_labels_visible",
		WindowGetShowing(win .. "HPBoxValText")
			and WindowGetShowing(win .. "ManaBoxValText") and WindowGetShowing(win .. "StamBoxValText"),
		"one or more bar labels hidden"
	)
	check("slot_1_2_3_exist",
		DoesWindowNameExist(win .. "Slot1") and DoesWindowNameExist(win .. "Slot2") and DoesWindowNameExist(win .. "Slot3"),
		"missing slot windows"
	)

	-- 5. Default spell resolution for all 3 slots
	local sp1 = HUD.GetDefaultSpellForSlot(1)
	local sp2 = HUD.GetDefaultSpellForSlot(2)
	local sp3 = HUD.GetDefaultSpellForSlot(3)
	check("default_spells_valid", sp1 > 0 and sp2 > 0 and sp3 > 0, string.format("%d/%d/%d", sp1, sp2, sp3))

	local summary = string.format("[PlayerHUD SelfTest] PASS=%d / FAIL=%d (Layout=%s, Portrait=%s, Scale=%d%%)",
		passed, failed, tostring(HUD.GetLayoutMode()), HUD.GetShowPortrait() and "ON" or "OFF", HUD.GetSavedScalePct())
	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, W(summary), SystemData.ChatLogFilters.SYSTEM)
	end
	return passed, failed
end

function HUD.DumpDebug()
	local win = HUD.WindowName
	local names = { win, win .. "HPBox", win .. "HPBoxValText", win .. "ManaBox", win .. "ManaBoxValText", win .. "StamBox", win .. "StamBoxValText" }
	for _, n in ipairs(names) do
		local ex = DoesWindowNameExist(n)
		local sh = ex and WindowGetShowing(n) or false
		local sx, sy = ex and WindowGetScreenPosition(n) or -1, -1
		local w, h = ex and WindowGetDimensions(n) or -1, -1
		local sc = ex and WindowGetScale(n) or -1
		local txt = ""
		if ex and (string.find(n, "Tag") or string.find(n, "ValText")) and LabelGetText then
			local wTxt = LabelGetText(n)
			txt = (Artemis and Artemis.S and Artemis.S(wTxt)) or tostring(wTxt)
		end
		local line = string.format("[PHUD] %s ex=%s sh=%s pos=%.0f,%.0f sz=%.0fx%.0f sc=%.2f txt='%s'", n, tostring(ex), tostring(sh), tonumber(sx) or -1, tonumber(sy) or -1, tonumber(w) or -1, tonumber(h) or -1, tonumber(sc) or -1, txt)
		if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
			pcall(PrintWStringToChatWindow, W(line), SystemData.ChatLogFilters.SYSTEM)
		end
	end
end
