----------------------------------------------------------------
-- Artemis AutoTarget Module (Native Reimplementation of Action 5702)
-- File: Modules/AutoTarget.lua
--
-- Features:
-- 1. Out-of-Range Spell Pre-Casting (TargetType Virtualization):
--    Virtualizes TARGETTYPE_CURRENT / TARGETTYPE_OBJECT_ID spell slots to
--    TARGETTYPE_CURSOR in C++ while keeping logical TargetType/Id in Lua so
--    casting starts even when out of range and waits cleanly for range entry.
--    Restores all C++ TargetTypes cleanly on Disable() and Shutdown().
-- 2. In-Range Cursor Auto-Fire (50ms Artemis.Scheduler FastTick):
--    Automatically fires HandleSingleLeftClkTarget(targetId) the instant the
--    target enters valid spell range while a spell cursor is open, respecting
--    beneficial/harmful/cursorOnly/picker guards.
-- 3. O(1) Full SpellProperties Table & Mis-Target Protection (CheckTarget):
--    Covers Magery, Necromancy, Chivalry, Bushido, Ninjitsu, Spellweaving,
--    Mysticism, and Mastery with Range Protection, -1 Tile Safety Margin,
--    Dead/Invulnerable Protection (Resurrection-aware), and Notoriety Guard.
-- 4. Out-of-Range Target Auto Re-Engager (150ms):
--    Re-acquires a lost mobile target automatically when it returns within
--    18 tiles (respecting manual ClearTarget).
-- 5. Full Global Compatibility: AutoTarget = Artemis.AutoTarget
--    Existing hotbar buttons running `script AutoTarget.Toggle()` work 1:1.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.AutoTarget = Artemis.AutoTarget or {}
AutoTarget = Artemis.AutoTarget

local AT = Artemis.AutoTarget

AT.ACTION_ID = 5702
AT.ICON_ID   = 890003

-- Persistent Settings
AT.Enabled               = false
AT.EnableRangeProtection = true
AT.ReduceRangeByOne      = true
AT.EnableDeadProtection  = true
AT.EnableNotoProtection  = true
AT.EnableReEngager       = true

-- Runtime State
AT.Initialized           = false
AT.HooksInstalled        = false
AT.VirtualTargetTypes    = {} -- ["hb_slot_sub"] = logical TargetType
AT.VirtualTargetIds      = {} -- ["hb_slot_sub"] = logical TargetId
AT.RangeFallbackTT       = {} -- [BUG-173] ["hb_slot_0"] = logical TargetType temporarily virtualized to CURSOR while out of range (when AT.Enabled == false)
AT.RangeFallbackTID      = {} -- [BUG-173] ["hb_slot_0"] = logical TargetId temporarily virtualized to CURSOR while out of range
AT.PendingCast           = nil -- { spellId, targetType, targetId, expiresAt, cursorSeen, awaitOldCursorClose }
AT._PrevCursorUp         = false
AT.LastFireAt            = 0
AT.LastReEngageAt        = 0
AT.ReEngageAccum         = 0
AT.LastValidTargetId     = 0
AT.LostOutOfRange        = false
AT.ManualClearedAt       = 0
AT.DynamicSpellCache     = {} -- fallback O(1) cache from SpellsInfo

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function NowSec()
	return (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or (Interface and tonumber(Interface.TimeSinceLogin))
		or 0
end

local function SlotKey(hbId, itemIndex, subIndex)
	return tostring(tonumber(hbId) or 0) .. "_" .. tostring(tonumber(itemIndex) or 0) .. "_" .. tostring(tonumber(subIndex) or 0)
end

----------------------------------------------------------------
-- 1. O(1) SpellProperties Catalog (All 8 Magic Schools)
--    range: max tiles (0 = self/no-range)
--    harmful: offensive spell (blocked on Blue/Green/PT/Pet/Invul)
--    beneficial: helpful spell (never auto-fired on enemies)
--    cursorOnly: ground/item/area cursor spell (never auto-fired)
--    notarget: no target cursor at all
--    resurrection: only allowed on dead targets
----------------------------------------------------------------
AT.SpellProperties = {
	-- Magery (1..64)
	[1]  = { range = 12, harmful = true  }, -- Clumsy
	[2]  = { range = 0,  notarget = true }, -- Create Food
	[3]  = { range = 12, harmful = true  }, -- Feeblemind
	[4]  = { range = 12, beneficial = true }, -- Heal
	[5]  = { range = 12, harmful = true  }, -- Magic Arrow
	[6]  = { range = 12, beneficial = true }, -- Night Sight
	[7]  = { range = 0,  notarget = true }, -- Reactive Armor
	[8]  = { range = 12, harmful = true  }, -- Weaken
	[9]  = { range = 12, beneficial = true }, -- Agility
	[10] = { range = 12, beneficial = true }, -- Cunning
	[11] = { range = 12, beneficial = true }, -- Cure
	[12] = { range = 12, harmful = true  }, -- Harm
	[13] = { range = 12, cursorOnly = true }, -- Magic Trap
	[14] = { range = 12, cursorOnly = true }, -- Magic Untrap
	[15] = { range = 0,  notarget = true }, -- Protection
	[16] = { range = 12, beneficial = true }, -- Strength
	[17] = { range = 12, beneficial = true }, -- Bless
	[18] = { range = 12, harmful = true  }, -- Fireball
	[19] = { range = 12, cursorOnly = true }, -- Magic Lock
	[20] = { range = 12, harmful = true  }, -- Poison
	[21] = { range = 12, cursorOnly = true }, -- Telekinesis
	[22] = { range = 11, cursorOnly = true }, -- Teleport
	[23] = { range = 12, cursorOnly = true }, -- Unlock
	[24] = { range = 12, cursorOnly = true }, -- Wall of Stone
	[25] = { range = 12, beneficial = true }, -- Arch Cure
	[26] = { range = 12, beneficial = true }, -- Arch Protection
	[27] = { range = 12, harmful = true  }, -- Curse
	[28] = { range = 12, cursorOnly = true }, -- Fire Field
	[29] = { range = 12, beneficial = true }, -- Greater Heal
	[30] = { range = 12, harmful = true  }, -- Lightning
	[31] = { range = 12, harmful = true  }, -- Mana Drain
	[32] = { range = 12, cursorOnly = true }, -- Recall
	[33] = { range = 12, cursorOnly = true }, -- Blade Spirits
	[34] = { range = 12, cursorOnly = true }, -- Dispel Field
	[35] = { range = 0,  notarget = true }, -- Incognito
	[36] = { range = 0,  notarget = true }, -- Magic Reflection
	[37] = { range = 12, harmful = true  }, -- Mind Blast
	[38] = { range = 12, harmful = true  }, -- Paralyze
	[39] = { range = 12, cursorOnly = true }, -- Poison Field
	[40] = { range = 0,  notarget = true }, -- Summon Creature
	[41] = { range = 12, harmful = true  }, -- Dispel
	[42] = { range = 12, harmful = true  }, -- Energy Bolt
	[43] = { range = 12, harmful = true  }, -- Explosion
	[44] = { range = 12, beneficial = true }, -- Invisibility
	[45] = { range = 12, cursorOnly = true }, -- Mark
	[46] = { range = 12, harmful = true  }, -- Mass Curse
	[47] = { range = 12, cursorOnly = true }, -- Paralyze Field
	[48] = { range = 12, cursorOnly = true }, -- Reveal
	[49] = { range = 12, harmful = true  }, -- Chain Lightning
	[50] = { range = 12, cursorOnly = true }, -- Energy Field
	[51] = { range = 12, harmful = true  }, -- Flame Strike
	[52] = { range = 12, cursorOnly = true }, -- Gate Travel
	[53] = { range = 12, harmful = true  }, -- Mana Vampire
	[54] = { range = 12, cursorOnly = true }, -- Mass Dispel
	[55] = { range = 12, harmful = true  }, -- Meteor Swarm
	[56] = { range = 0,  notarget = true }, -- Polymorph
	[57] = { range = 0,  notarget = true }, -- Earthquake
	[58] = { range = 12, cursorOnly = true }, -- Energy Vortex
	[59] = { range = 1,  beneficial = true, resurrection = true }, -- Resurrection
	[60] = { range = 0,  notarget = true }, -- Air Elemental
	[61] = { range = 0,  notarget = true }, -- Summon Daemon
	[62] = { range = 0,  notarget = true }, -- Earth Elemental
	[63] = { range = 0,  notarget = true }, -- Fire Elemental
	[64] = { range = 0,  notarget = true }, -- Water Elemental

	-- Necromancy (101..117)
	[101] = { range = 12, cursorOnly = true }, -- Animate Dead
	[102] = { range = 12, harmful = true  }, -- Blood Oath
	[103] = { range = 12, harmful = true  }, -- Corpse Skin
	[104] = { range = 0,  notarget = true }, -- Curse Weapon
	[105] = { range = 12, harmful = true  }, -- Evil Omen
	[106] = { range = 0,  notarget = true }, -- Horrific Beast
	[107] = { range = 0,  notarget = true }, -- Lich Form
	[108] = { range = 12, harmful = true  }, -- Mind Rot
	[109] = { range = 12, harmful = true  }, -- Pain Spike
	[110] = { range = 12, harmful = true  }, -- Poison Strike
	[111] = { range = 12, harmful = true  }, -- Strangle
	[112] = { range = 0,  notarget = true }, -- Summon Familiar
	[113] = { range = 0,  notarget = true }, -- Vampiric Embrace
	[114] = { range = 12, harmful = true  }, -- Vengeful Spirit
	[115] = { range = 0,  notarget = true }, -- Wither
	[116] = { range = 0,  notarget = true }, -- Wraith Form
	[117] = { range = 0,  notarget = true }, -- Exorcism

	-- Chivalry (201..210)
	[201] = { range = 12, beneficial = true }, -- Cleanse by Fire
	[202] = { range = 2,  beneficial = true }, -- Close Wounds
	[203] = { range = 0,  notarget = true }, -- Consecrate Weapon
	[204] = { range = 0,  notarget = true }, -- Dispel Evil
	[205] = { range = 0,  notarget = true }, -- Divine Fury
	[206] = { range = 0,  notarget = true }, -- Enemy of One
	[207] = { range = 0,  notarget = true }, -- Holy Light
	[208] = { range = 0,  notarget = true }, -- Noble Sacrifice
	[209] = { range = 12, beneficial = true }, -- Remove Curse
	[210] = { range = 12, cursorOnly = true }, -- Sacred Journey

	-- Bushido (401..406)
	[401] = { range = 0, notarget = true }, -- Honorable Execution
	[402] = { range = 0, notarget = true }, -- Confidence
	[403] = { range = 0, notarget = true }, -- Evasion
	[404] = { range = 0, notarget = true }, -- Counter Attack
	[405] = { range = 0, notarget = true }, -- Lightning Strike
	[406] = { range = 0, notarget = true }, -- Momentum Strike

	-- Ninjitsu (501..508)
	[501] = { range = 0, notarget = true }, -- Focus Attack
	[502] = { range = 0, notarget = true }, -- Death Strike
	[503] = { range = 0, notarget = true }, -- Animal Form
	[504] = { range = 0, notarget = true }, -- Ki Attack
	[505] = { range = 0, notarget = true }, -- Surprise Attack
	[506] = { range = 0, notarget = true }, -- Backstab
	[507] = { range = 11, cursorOnly = true }, -- Shadowjump
	[508] = { range = 0, notarget = true }, -- Mirror Image

	-- Spellweaving (601..616)
	[601] = { range = 0,  notarget = true }, -- Arcane Circle
	[602] = { range = 10, beneficial = true }, -- Gift of Renewal
	[603] = { range = 0,  notarget = true }, -- Immolating Weapon
	[604] = { range = 0,  notarget = true }, -- Attunement
	[605] = { range = 0,  notarget = true }, -- Thunderstorm
	[606] = { range = 10, cursorOnly = true }, -- Nature's Fury
	[607] = { range = 0,  notarget = true }, -- Summon Fey
	[608] = { range = 0,  notarget = true }, -- Summon Fiend
	[609] = { range = 0,  notarget = true }, -- Reaper Form
	[610] = { range = 10, cursorOnly = true }, -- Wildfire
	[611] = { range = 0,  notarget = true }, -- Essence of Wind
	[612] = { range = 10, harmful = true  }, -- Dryad Allure
	[613] = { range = 0,  notarget = true }, -- Ethereal Voyage
	[614] = { range = 10, harmful = true  }, -- Word of Death
	[615] = { range = 10, beneficial = true }, -- Gift of Life
	[616] = { range = 0,  notarget = true }, -- Arcane Empowerment

	-- Mysticism (678..693)
	[678] = { range = 12, harmful = true  }, -- Nether Bolt
	[679] = { range = 0,  notarget = true }, -- Healing Stone
	[680] = { range = 12, harmful = true  }, -- Purge Magic
	[681] = { range = 0,  notarget = true }, -- Enchant
	[682] = { range = 12, harmful = true  }, -- Sleep
	[683] = { range = 12, harmful = true  }, -- Eagle Strike
	[684] = { range = 12, cursorOnly = true }, -- Animated Weapon
	[685] = { range = 0,  notarget = true }, -- Stone Form
	[686] = { range = 12, cursorOnly = true }, -- Spell Trigger
	[687] = { range = 12, harmful = true  }, -- Mass Sleep
	[688] = { range = 12, beneficial = true }, -- Cleansing Winds
	[689] = { range = 12, harmful = true  }, -- Bombard
	[690] = { range = 12, harmful = true  }, -- Spell Plague
	[691] = { range = 12, harmful = true  }, -- Hail Storm
	[692] = { range = 12, harmful = true  }, -- Nether Cyclone
	[693] = { range = 12, cursorOnly = true }, -- Rising Colossus

	-- Skill Masteries (701..745)
	[701] = { range = 0,  notarget = true }, -- Inspire
	[702] = { range = 0,  notarget = true }, -- Invigorate
	[703] = { range = 0,  notarget = true }, -- Resilience
	[704] = { range = 0,  notarget = true }, -- Perseverance
	[705] = { range = 10, harmful = true  }, -- Tribulation
	[706] = { range = 10, harmful = true  }, -- Despair
	[707] = { range = 10, harmful = true  }, -- Death Ray
	[708] = { range = 0,  notarget = true }, -- Ethereal Burst
	[709] = { range = 10, cursorOnly = true }, -- Nether Blast
	[710] = { range = 0,  notarget = true }, -- Mystic Weapon
	[711] = { range = 10, harmful = true  }, -- Command Undead
	[712] = { range = 10, harmful = true  }, -- Conduit
	[713] = { range = 10, harmful = true  }, -- Mana Shield
	[714] = { range = 0,  notarget = true }, -- Summon Reaper
	[715] = { range = 0,  notarget = true }, -- Enchanted Summoning
	[716] = { range = 0,  notarget = true }, -- Anticipate Hit
	[717] = { range = 0,  notarget = true }, -- Warcry
	[718] = { range = 0,  notarget = true }, -- Intuition
	[719] = { range = 0,  notarget = true }, -- Rejuvenate
	[720] = { range = 0,  notarget = true }, -- Holy Fist
	[721] = { range = 0,  notarget = true }, -- Shadow
	[722] = { range = 0,  notarget = true }, -- White Tiger Form
	[723] = { range = 0,  notarget = true }, -- Flaming Shot
	[724] = { range = 0,  notarget = true }, -- Playing the Odds
	[725] = { range = 0,  notarget = true }, -- Thrust
	[726] = { range = 0,  notarget = true }, -- Pierce
	[727] = { range = 0,  notarget = true }, -- Stagger
	[728] = { range = 0,  notarget = true }, -- Toughness
	[729] = { range = 0,  notarget = true }, -- Onslaught
	[730] = { range = 0,  notarget = true }, -- Focused Eye
	[731] = { range = 0,  notarget = true }, -- Elemental Fury
	[732] = { range = 0,  notarget = true }, -- Called Shot
	[733] = { range = 0,  notarget = true }, -- Saving Throw
	[734] = { range = 0,  notarget = true }, -- Shield Bash
	[735] = { range = 0,  notarget = true }, -- Bodyguard
	[736] = { range = 0,  notarget = true }, -- Heightened Senses
	[737] = { range = 0,  notarget = true }, -- Tolerance
	[738] = { range = 0,  notarget = true }, -- Injected Strike
	[739] = { range = 0,  notarget = true }, -- Potency
	[740] = { range = 0,  notarget = true }, -- Rampage
	[741] = { range = 0,  notarget = true }, -- Fists of Fury
	[742] = { range = 0,  notarget = true }, -- Knockout
	[743] = { range = 10, beneficial = true }, -- Whispering
	[744] = { range = 0,  notarget = true }, -- Combat Training
	[745] = { range = 0,  notarget = true }, -- Boarding
}

function AT.GetSpellInfo(spellId)
	spellId = tonumber(spellId) or 0
	if spellId <= 0 then return nil end
	local info = AT.SpellProperties[spellId]
	if info then return info end

	local cached = AT.DynamicSpellCache[spellId]
	if cached ~= nil then
		return (cached ~= false) and cached or nil
	end

	if SpellsInfo and SpellsInfo.SpellsData then
		for _, val in pairs(SpellsInfo.SpellsData) do
			if val and tonumber(val.id) == spellId then
				local built = {
					range      = tonumber(val.distance) or 12,
					notarget   = (val.notarget == true),
					cursorOnly = (val.cursorOnly == true),
					harmful    = (val.noSelf == true),
				}
				AT.DynamicSpellCache[spellId] = built
				return built
			end
		end
	end
	AT.DynamicSpellCache[spellId] = false
	return nil
end

function AT.GetSpellRange(spellId)
	local info = AT.GetSpellInfo(spellId)
	if not info or info.notarget then return -1 end
	return tonumber(info.range) or -1
end

----------------------------------------------------------------
-- 2. Settings Persistence
----------------------------------------------------------------
function AT.LoadSettings()
	if not Interface or not Interface.LoadBoolean then return end
	AT.Enabled               = Interface.LoadBoolean("Artemis_AutoTarget_Enabled", false)
	AT.EnableRangeProtection = Interface.LoadBoolean("Artemis_AutoTarget_RangeProt", true)
	AT.ReduceRangeByOne      = Interface.LoadBoolean("Artemis_AutoTarget_ReduceRange1", true)
	AT.EnableDeadProtection  = Interface.LoadBoolean("Artemis_AutoTarget_DeadProt", true)
	AT.EnableNotoProtection  = Interface.LoadBoolean("Artemis_AutoTarget_NotoProt", true)
	AT.EnableReEngager       = Interface.LoadBoolean("Artemis_AutoTarget_ReEngager", true)
end

function AT.SaveSettings()
	if not Interface or not Interface.SaveBoolean then return end
	Interface.SaveBoolean("Artemis_AutoTarget_Enabled", AT.Enabled == true)
	Interface.SaveBoolean("Artemis_AutoTarget_RangeProt", AT.EnableRangeProtection == true)
	Interface.SaveBoolean("Artemis_AutoTarget_ReduceRange1", AT.ReduceRangeByOne == true)
	Interface.SaveBoolean("Artemis_AutoTarget_DeadProt", AT.EnableDeadProtection == true)
	Interface.SaveBoolean("Artemis_AutoTarget_NotoProt", AT.EnableNotoProtection == true)
	Interface.SaveBoolean("Artemis_AutoTarget_ReEngager", AT.EnableReEngager == true)
end

function AT.IsEnabled()
	return AT.Enabled == true
end

----------------------------------------------------------------
-- 3. TargetType Virtualization (Out-of-Range Spell Pre-Casting)
----------------------------------------------------------------
local function IsVirtualizableSpellSlot(hbId, itemIndex, subIndex)
	if not UserActionGetType or not UserActionGetId or not SystemData or not SystemData.UserAction then
		return false
	end
	local actType = UserActionGetType(hbId, itemIndex, subIndex or 0)
	if actType ~= SystemData.UserAction.TYPE_SPELL then
		return false
	end
	local spellId = tonumber((UserActionGetId(hbId, itemIndex, subIndex or 0))) or 0
	local info = AT.GetSpellInfo(spellId)
	if info and (info.notarget or info.cursorOnly) then
		return false
	end
	return true
end

function AT.VirtualizeSlot(hbId, itemIndex, subIndex)
	subIndex = tonumber(subIndex) or 0
	if subIndex ~= 0 then return false end
	if not AT.Enabled or not AT._RawGetTargetType or not AT._RawSetTargetType then
		return false
	end
	if not HotbarHasItem or not HotbarHasItem(hbId, itemIndex) then
		return false
	end
	if not IsVirtualizableSpellSlot(hbId, itemIndex, 0) then
		return false
	end

	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	if not TT then return false end
	local key = SlotKey(hbId, itemIndex, 0)

	local rawTT = tonumber(AT._RawGetTargetType(hbId, itemIndex, 0)) or 0
	-- [BUG-173] If slot was temporarily in RangeFallback (CURSOR in C++), promote its logical TT/TID into VirtualTargetTypes
	local rfTT = AT.RangeFallbackTT[key]
	if rfTT and rfTT > 0 then
		rawTT = rfTT
		local rfTid = tonumber(AT.RangeFallbackTID[key]) or 0
		AT.RangeFallbackTT[key]  = nil
		AT.RangeFallbackTID[key] = nil
		if rfTT == TT.TARGETTYPE_OBJECT_ID and rfTid > 0 then
			AT.VirtualTargetIds[key] = rfTid
			if Interface and Interface.SaveNumber then
				Interface.SaveNumber("AT_TID_" .. key, rfTid)
			end
		end
	end
	if rawTT == TT.TARGETTYPE_CURRENT or rawTT == TT.TARGETTYPE_OBJECT_ID then
		AT.VirtualTargetTypes[key] = rawTT
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber("AT_TT_" .. key, rawTT)
		end
		if rawTT == TT.TARGETTYPE_OBJECT_ID and AT._RawGetTargetId and not AT.VirtualTargetIds[key] then
			local rawTid = tonumber(AT._RawGetTargetId(hbId, itemIndex, 0)) or 0
			AT.VirtualTargetIds[key] = rawTid
			if Interface and Interface.SaveNumber then
				Interface.SaveNumber("AT_TID_" .. key, rawTid)
			end
		end
		pcall(AT._RawSetTargetType, hbId, itemIndex, 0, TT.TARGETTYPE_CURSOR)
		return true
	elseif rawTT == TT.TARGETTYPE_CURSOR and AT.VirtualTargetTypes[key] == nil and Interface and Interface.LoadNumber then
		-- [BUG-266] Crash recovery: if C++ slot remained CURSOR because Shutdown() did not run,
		-- restore the original logical TargetType / TargetId from persistent AT_TT_* / AT_TID_* settings.
		local savedTT = tonumber(Interface.LoadNumber("AT_TT_" .. key, 0)) or 0
		if savedTT == TT.TARGETTYPE_CURRENT or savedTT == TT.TARGETTYPE_OBJECT_ID then
			AT.VirtualTargetTypes[key] = savedTT
			if savedTT == TT.TARGETTYPE_OBJECT_ID then
				local savedTid = tonumber(Interface.LoadNumber("AT_TID_" .. key, 0)) or 0
				if savedTid > 0 then
					AT.VirtualTargetIds[key] = savedTid
				end
			end
			if HotbarSystem and HotbarSystem.UpdateTargetTypeIndicator then
				local elem = "Hotbar" .. tostring(hbId) .. "Button" .. tostring(itemIndex)
				if DoesWindowNameExist and DoesWindowNameExist(elem) then
					pcall(HotbarSystem.UpdateTargetTypeIndicator, elem, hbId, itemIndex, 0)
				end
			end
			return true
		end
	end
	return false
end

function AT.RestoreSlot(hbId, itemIndex, subIndex)
	subIndex = tonumber(subIndex) or 0
	if subIndex ~= 0 or not AT._RawSetTargetType then return false end
	local key = SlotKey(hbId, itemIndex, 0)
	local logicalTT = AT.VirtualTargetTypes[key]
	if logicalTT == nil and Interface and Interface.LoadNumber then
		local saved = Interface.LoadNumber("AT_TT_" .. key, 0)
		if saved and saved > 0 then logicalTT = saved end
	end
	if logicalTT and logicalTT > 0 then
		if HotbarHasItem and HotbarHasItem(hbId, itemIndex) and IsVirtualizableSpellSlot(hbId, itemIndex, 0) then
			pcall(AT._RawSetTargetType, hbId, itemIndex, 0, logicalTT)
			local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
			if TT and logicalTT == TT.TARGETTYPE_OBJECT_ID and AT._RawSetTargetId then
				local logicalTid = AT.VirtualTargetIds[key]
				if logicalTid == nil and Interface and Interface.LoadNumber then
					logicalTid = Interface.LoadNumber("AT_TID_" .. key, 0)
				end
				if logicalTid and logicalTid > 0 then
					pcall(AT._RawSetTargetId, hbId, itemIndex, 0, logicalTid)
				end
			end
		end
		AT.VirtualTargetTypes[key] = nil
		AT.VirtualTargetIds[key]   = nil
		if Interface and Interface.DeleteSetting then
			Interface.DeleteSetting("AT_TT_" .. key)
			Interface.DeleteSetting("AT_TID_" .. key)
		end
		if HotbarSystem and HotbarSystem.UpdateTargetTypeIndicator then
			local elem = "Hotbar" .. tostring(hbId) .. "Button" .. tostring(itemIndex)
			if DoesWindowNameExist and DoesWindowNameExist(elem) then
				pcall(HotbarSystem.UpdateTargetTypeIndicator, elem, hbId, itemIndex, 0)
			end
		end
		return true
	end
	return false
end

function AT.VirtualizeAllHotbars()
	if not AT.Enabled or not SystemData or not SystemData.Hotbar or not SystemData.Hotbar.HotbarIds then
		return
	end
	local maxSlots = (Hotbar and tonumber(Hotbar.NUM_BUTTONS)) or 12
	for _, hbId in ipairs(SystemData.Hotbar.HotbarIds) do
		for slot = 1, maxSlots do
			AT.VirtualizeSlot(hbId, slot, 0)
		end
	end
end

function AT.RestoreAllHotbars()
	if not SystemData or not SystemData.Hotbar or not SystemData.Hotbar.HotbarIds then
		AT.VirtualTargetTypes = {}
		AT.VirtualTargetIds   = {}
		return
	end
	local maxSlots = (Hotbar and tonumber(Hotbar.NUM_BUTTONS)) or 12
	for _, hbId in ipairs(SystemData.Hotbar.HotbarIds) do
		for slot = 1, maxSlots do
			AT.RestoreSlot(hbId, slot, 0)
		end
	end
	AT.VirtualTargetTypes = {}
	AT.VirtualTargetIds   = {}
end

function AT.InstallTargetTypeHooks()
	if AT.HooksInstalled then return end
	if type(UserActionGetTargetType) ~= "function" or type(UserActionSetTargetType) ~= "function" then
		return
	end
	AT._RawGetTargetType = UserActionGetTargetType
	AT._RawSetTargetType = UserActionSetTargetType
	AT._RawGetTargetId   = UserActionGetTargetId
	AT._RawSetTargetId   = UserActionSetTargetId

	UserActionGetTargetType = function(hbId, itemIndex, subIndex)
		subIndex = tonumber(subIndex) or 0
		if subIndex == 0 then
			local key = SlotKey(hbId, itemIndex, 0)
			if AT.Enabled then
				local vtt = AT.VirtualTargetTypes[key]
				if vtt and vtt > 0 then
					return vtt
				end
			else
				local rftt = AT.RangeFallbackTT[key]
				if rftt and rftt > 0 then
					return rftt
				end
			end
		end
		return AT._RawGetTargetType(hbId, itemIndex, subIndex)
	end

	UserActionSetTargetType = function(hbId, itemIndex, subIndex, targetType)
		subIndex = tonumber(subIndex) or 0
		local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
		local key = SlotKey(hbId, itemIndex, 0)
		if subIndex == 0 then
			-- Clear any transient RangeFallback when user explicitly changes TargetType
			AT.RangeFallbackTT[key]  = nil
			AT.RangeFallbackTID[key] = nil
			if AT.InvalidateRangeSyncCache then AT.InvalidateRangeSyncCache(hbId, itemIndex) end
		end
		if AT.Enabled and subIndex == 0 and TT and IsVirtualizableSpellSlot(hbId, itemIndex, 0) then
			if targetType == TT.TARGETTYPE_CURRENT or targetType == TT.TARGETTYPE_OBJECT_ID then
				AT.VirtualTargetTypes[key] = targetType
				if Interface and Interface.SaveNumber then
					Interface.SaveNumber("AT_TT_" .. key, targetType)
				end
				if targetType ~= TT.TARGETTYPE_OBJECT_ID then
					AT.VirtualTargetIds[key] = nil
					if Interface and Interface.DeleteSetting then
						Interface.DeleteSetting("AT_TID_" .. key)
					end
				end
				return AT._RawSetTargetType(hbId, itemIndex, 0, TT.TARGETTYPE_CURSOR)
			else
				AT.VirtualTargetTypes[key] = nil
				AT.VirtualTargetIds[key]   = nil
				if Interface and Interface.DeleteSetting then
					Interface.DeleteSetting("AT_TT_" .. key)
					Interface.DeleteSetting("AT_TID_" .. key)
				end
			end
		elseif not AT.Enabled and subIndex == 0 then
			-- [BUG-266] Clear any residual AT_TT_* / AT_TID_* when user explicitly changes TargetType while OFF
			AT.VirtualTargetTypes[key] = nil
			AT.VirtualTargetIds[key]   = nil
			if Interface and Interface.DeleteSetting then
				Interface.DeleteSetting("AT_TT_" .. key)
				Interface.DeleteSetting("AT_TID_" .. key)
			end
		end
		return AT._RawSetTargetType(hbId, itemIndex, subIndex, targetType)
	end

	if type(AT._RawGetTargetId) == "function" then
		UserActionGetTargetId = function(hbId, itemIndex, subIndex)
			subIndex = tonumber(subIndex) or 0
			if subIndex == 0 then
				local key = SlotKey(hbId, itemIndex, 0)
				if AT.Enabled then
					local vtid = AT.VirtualTargetIds[key]
					if vtid and vtid > 0 then
						return vtid
					end
				else
					local rftid = AT.RangeFallbackTID[key]
					if rftid and rftid > 0 then
						return rftid
					end
				end
			end
			return AT._RawGetTargetId(hbId, itemIndex, subIndex)
		end
	end

	if type(AT._RawSetTargetId) == "function" then
		UserActionSetTargetId = function(hbId, itemIndex, subIndex, targetId)
			subIndex = tonumber(subIndex) or 0
			if subIndex == 0 then
				local key = SlotKey(hbId, itemIndex, 0)
				if AT.Enabled and AT.VirtualTargetTypes[key] then
					AT.VirtualTargetIds[key] = tonumber(targetId) or 0
					if Interface and Interface.SaveNumber then
						Interface.SaveNumber("AT_TID_" .. key, AT.VirtualTargetIds[key])
					end
				elseif not AT.Enabled and AT.RangeFallbackTT[key] then
					AT.RangeFallbackTID[key] = tonumber(targetId) or 0
				end
				if AT.InvalidateRangeSyncCache then AT.InvalidateRangeSyncCache(hbId, itemIndex) end
			end
			return AT._RawSetTargetId(hbId, itemIndex, subIndex, targetId)
		end
	end

	AT.HooksInstalled = true
end

----------------------------------------------------------------
-- 4. Target Validation & Protection Guards (CheckTarget)
----------------------------------------------------------------
local function GetNotorietyIdx(mobileId)
	if MobileHealthBar and MobileHealthBar.GetNotorietyIndex then
		return tonumber(MobileHealthBar.GetNotorietyIndex(mobileId)) or 1
	end
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].Notoriety ~= nil then
		return (tonumber(WindowData.MobileName[mobileId].Notoriety) or 0) + 1
	end
	if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].Notoriety ~= nil then
		return (tonumber(WindowData.MobileStatus[mobileId].Notoriety) or 0) + 1
	end
	return 1
end

local function IsMobileDead(mobileId)
	local mStat = (Artemis.DataStore and Artemis.DataStore.GetMobileStatus and Artemis.DataStore.GetMobileStatus(mobileId, false))
		or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId])
	if Artemis and Artemis.TargetFilter and Artemis.TargetFilter.IsMobileTrulyDead then
		return Artemis.TargetFilter.IsMobileTrulyDead(mobileId, mStat)
	end
	if mStat and (mStat.IsDead == true or ((tonumber(mStat.MaxHealth) or 0) > 0 and (tonumber(mStat.CurrentHealth) or 0) <= 0)) then
		return true
	end
	return false
end

-- [BUG-173] Determine whether a TARGETTYPE_CURRENT / TARGETTYPE_OBJECT_ID spell slot
-- should fall back to TARGETTYPE_CURSOR so casting starts cleanly instead of failing out-of-range.
function AT.ShouldFallbackToCursor(spellId, logicalTT, logicalTid)
	spellId = tonumber(spellId) or 0
	if spellId <= 0 then return false end
	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	if not TT then return false end
	if logicalTT ~= TT.TARGETTYPE_CURRENT and logicalTT ~= TT.TARGETTYPE_OBJECT_ID then
		return false
	end
	local info = AT.GetSpellInfo(spellId)
	if info and (info.notarget or info.cursorOnly) then
		return false
	end

	local targetId = 0
	if logicalTT == TT.TARGETTYPE_CURRENT then
		local ct = WindowData and WindowData.CurrentTarget
		local hasTgt = ct and (ct.HasTarget == true or ct.HasTarget == 1)
		targetId = (hasTgt and tonumber(ct.TargetId)) or 0
	else
		targetId = tonumber(logicalTid) or 0
	end
	if targetId <= 0 then
		return true
	end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if targetId == playerId and playerId > 0 then
		-- [BUG-360] Never auto-fire a harmful spell onto self via CurrentTarget (e.g. after self-Invisibility/Heal).
		-- Fall back to TARGETTYPE_CURSOR so the player can pick an enemy manually.
		if info and info.harmful == true and logicalTT == TT.TARGETTYPE_CURRENT then
			return true
		end
		return false
	end
	if DoesPlayerHaveItem and DoesPlayerHaveItem(targetId) == true then
		return false
	end

	local isRes = (info and info.resurrection == true)
	if IsMobile and IsMobile(targetId) then
		local dead = IsMobileDead(targetId)
		if isRes then
			if not dead then return true end
		else
			if dead then return true end
		end
	end

	local maxRange = AT.GetSpellRange and tonumber(AT.GetSpellRange(spellId)) or ((info and tonumber(info.range)) or 12)
	-- BUG-176: OSI Magery targeted spells reject at distance 11+ ("ターゲットが遠すぎます。"); cap effective range to 10 tiles
	if spellId >= 1 and spellId <= 64 and maxRange > 10 then
		maxRange = 10
	end
	if maxRange > 0 and GetDistanceFromPlayer then
		local dist = tonumber(GetDistanceFromPlayer(targetId)) or -1
		if dist < 0 or dist > maxRange then
			return true
		end
	end
	return false
end

-- [BUG-176] Hybrid One-Shot Current-Target Cast (when AutoTarget is OFF):
-- Temporarily starts cast in CURSOR mode so mid-cast movement past 10 tiles never causes C++ misfire;
-- when cursor pops, fires once immediately if target is still <= 10 tiles & alive, otherwise keeps cursor open.
function AT.PrepareOneShotCurrentCast(hbId, itemIndex, spellId, logicalTT, logicalTid)
	if AT.Enabled or not AT._RawGetTargetType or not AT._RawSetTargetType then
		return false
	end
	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	if not TT or (logicalTT ~= TT.TARGETTYPE_CURRENT and logicalTT ~= TT.TARGETTYPE_OBJECT_ID) then
		return false
	end
	if not IsVirtualizableSpellSlot(hbId, itemIndex, 0) then
		return false
	end
	if AT.SetRangeFallback(hbId, itemIndex, true) then
		local curUpNow = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
		AT.PendingOneShotCurrent = {
			spellId             = tonumber(spellId) or 0,
			targetType          = logicalTT,
			targetId            = tonumber(logicalTid) or 0,
			expiresAt           = NowSec() + 6.0,
			cursorSeen          = false,
			awaitOldCursorClose = curUpNow,
		}
		return true
	end
	return false
end

function AT.SetRangeFallback(hbId, itemIndex, enable)
	if not AT._RawGetTargetType or not AT._RawSetTargetType then return false end
	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	if not TT then return false end
	local key = SlotKey(hbId, itemIndex, 0)
	if enable then
		if AT.RangeFallbackTT[key] then return true end
		local rawTT = tonumber(AT._RawGetTargetType(hbId, itemIndex, 0)) or 0
		if rawTT == TT.TARGETTYPE_CURRENT or rawTT == TT.TARGETTYPE_OBJECT_ID then
			AT.RangeFallbackTT[key] = rawTT
			if rawTT == TT.TARGETTYPE_OBJECT_ID and AT._RawGetTargetId then
				AT.RangeFallbackTID[key] = tonumber(AT._RawGetTargetId(hbId, itemIndex, 0)) or 0
			end
			pcall(AT._RawSetTargetType, hbId, itemIndex, 0, TT.TARGETTYPE_CURSOR)
			return true
		end
		return false
	else
		local savedTT = AT.RangeFallbackTT[key]
		if savedTT and savedTT > 0 then
			if HotbarHasItem and HotbarHasItem(hbId, itemIndex) and IsVirtualizableSpellSlot(hbId, itemIndex, 0) then
				pcall(AT._RawSetTargetType, hbId, itemIndex, 0, savedTT)
				if savedTT == TT.TARGETTYPE_OBJECT_ID and AT._RawSetTargetId then
					local savedTid = tonumber(AT.RangeFallbackTID[key]) or 0
					if savedTid > 0 then
						pcall(AT._RawSetTargetId, hbId, itemIndex, 0, savedTid)
					end
				end
			end
			AT.RangeFallbackTT[key]  = nil
			AT.RangeFallbackTID[key] = nil
		end
		return false
	end
end

-- BUG-574: Per-slot & per-tick range-sync cache so 20Hz spell loops do 0 C++ calls when target & distance are unchanged
-- Preserves 100% BUG-173 responsiveness (any target switch, 1-tile move, death/res, or slot TargetType edit triggers immediate evaluation).
AT._RangeSyncCache = AT._RangeSyncCache or {}
AT._TickTgtId      = -1
AT._TickTgtDead    = -1
AT._TickTgtDist    = -999
AT._TickPlayerId   = 0
AT._TickActive     = false

function AT.InvalidateRangeSyncCache(hbId, itemIndex)
	if hbId and itemIndex then
		AT._RangeSyncCache[(tonumber(hbId) or 0) * 100 + (tonumber(itemIndex) or 0)] = nil
	else
		AT._RangeSyncCache = {}
	end
end

function AT.BeginRangeSyncTick()
	if AT.Enabled then
		AT._TickActive = false
		return
	end
	local ct = WindowData and WindowData.CurrentTarget
	local hasTgt = ct and (ct.HasTarget == true or ct.HasTarget == 1)
	local tid = (hasTgt and tonumber(ct.TargetId)) or 0
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local dead = 0
	local dist = -1
	if tid > 0 then
		if IsMobile and IsMobile(tid) and IsMobileDead(tid) then
			dead = 1
		end
		if GetDistanceFromPlayer then
			dist = math.floor((tonumber(GetDistanceFromPlayer(tid)) or -1) + 0.5)
		end
	end
	AT._TickPlayerId = pid
	AT._TickTgtId    = tid
	AT._TickTgtDead  = dead
	AT._TickTgtDist  = dist
	AT._TickActive   = true
end

function AT.EndRangeSyncTick()
	AT._TickActive = false
end

function AT.SyncOutOfRangeFallback(hbId, itemIndex, spellId)
	if AT.Enabled or not AT._RawGetTargetType or not AT._RawSetTargetType then
		return false
	end
	local nHb = tonumber(hbId) or 0
	local nSl = tonumber(itemIndex) or 0
	local intKey = nHb * 100 + nSl
	local nSpell = tonumber(spellId) or 0
	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	if not TT then return false end

	local curTgtId, curTgtDead, curTgtDist
	if AT._TickActive then
		curTgtId   = AT._TickTgtId
		curTgtDead = AT._TickTgtDead
		curTgtDist = AT._TickTgtDist
	else
		local ct = WindowData and WindowData.CurrentTarget
		local hasTgt = ct and (ct.HasTarget == true or ct.HasTarget == 1)
		curTgtId   = (hasTgt and tonumber(ct.TargetId)) or 0
		curTgtDead = (curTgtId > 0 and IsMobile and IsMobile(curTgtId) and IsMobileDead(curTgtId)) and 1 or 0
		curTgtDist = (curTgtId > 0 and GetDistanceFromPlayer and math.floor((tonumber(GetDistanceFromPlayer(curTgtId)) or -1) + 0.5)) or -1
	end

	local cached = AT._RangeSyncCache[intKey]
	if cached and (nSpell == 0 or cached.spellId == nSpell) then
		if not cached.eligible then
			return false
		end
		local fbActive = (AT.RangeFallbackTT[cached.key] ~= nil)
		if cached.logTT == TT.TARGETTYPE_CURRENT then
			if cached.lastTgtId == curTgtId and cached.lastTgtDead == curTgtDead
				and cached.lastTgtDist == curTgtDist and cached.lastFallback == fbActive then
				return fbActive
			end
		elseif cached.logTT == TT.TARGETTYPE_OBJECT_ID then
			local oTid = cached.logTid or 0
			local oDead = (oTid > 0 and IsMobile and IsMobile(oTid) and IsMobileDead(oTid)) and 1 or 0
			local oDist = (oTid > 0 and GetDistanceFromPlayer and math.floor((tonumber(GetDistanceFromPlayer(oTid)) or -1) + 0.5)) or -1
			if cached.lastObjDead == oDead and cached.lastObjDist == oDist and cached.lastFallback == fbActive then
				return fbActive
			end
			cached.lastObjDead = oDead
			cached.lastObjDist = oDist
		end
	end

	if not HotbarHasItem or not HotbarHasItem(hbId, itemIndex) then
		AT._RangeSyncCache[intKey] = { eligible = false, spellId = nSpell }
		return false
	end
	local key = (cached and cached.key) or SlotKey(hbId, itemIndex, 0)
	if not IsVirtualizableSpellSlot(hbId, itemIndex, 0) then
		if AT.RangeFallbackTT[key] then
			AT.SetRangeFallback(hbId, itemIndex, false)
		end
		AT._RangeSyncCache[intKey] = { eligible = false, spellId = nSpell, key = key }
		return false
	end
	if nSpell <= 0 then
		nSpell = (UserActionGetId and tonumber((UserActionGetId(hbId, itemIndex, 0)))) or 0
	end
	local logTT  = AT.RangeFallbackTT[key] or tonumber((AT._RawGetTargetType(hbId, itemIndex, 0))) or 0
	local logTid = AT.RangeFallbackTID[key] or (AT._RawGetTargetId and tonumber((AT._RawGetTargetId(hbId, itemIndex, 0)))) or 0
	if logTT ~= TT.TARGETTYPE_CURRENT and logTT ~= TT.TARGETTYPE_OBJECT_ID then
		if AT.RangeFallbackTT[key] then
			AT.SetRangeFallback(hbId, itemIndex, false)
		end
		AT._RangeSyncCache[intKey] = { eligible = false, spellId = nSpell, key = key, logTT = logTT }
		return false
	end
	local shouldFb = AT.ShouldFallbackToCursor(nSpell, logTT, logTid)
	local resultFb = false
	if shouldFb then
		AT.SetRangeFallback(hbId, itemIndex, true)
		resultFb = true
	else
		if AT.RangeFallbackTT[key] then
			AT.SetRangeFallback(hbId, itemIndex, false)
		end
		resultFb = false
	end
	local rec = cached or {}
	rec.eligible     = true
	rec.spellId      = nSpell
	rec.key          = key
	rec.logTT        = logTT
	rec.logTid       = logTid
	rec.lastTgtId    = curTgtId
	rec.lastTgtDead  = curTgtDead
	rec.lastTgtDist  = curTgtDist
	rec.lastFallback = resultFb
	AT._RangeSyncCache[intKey] = rec
	return resultFb
end

function AT.RestoreAllRangeFallbacks()
	AT._RangeSyncCache = {}
	if not AT.RangeFallbackTT or next(AT.RangeFallbackTT) == nil then
		AT.RangeFallbackTT  = {}
		AT.RangeFallbackTID = {}
		return
	end
	local keys = {}
	for k in pairs(AT.RangeFallbackTT) do
		keys[#keys + 1] = k
	end
	for i = 1, #keys do
		local k = keys[i]
		local hbStr, slStr = string.match(k, "^(%d+)_(%d+)_")
		local hbId = tonumber(hbStr) or 0
		local slId = tonumber(slStr) or 0
		if hbId > 0 and slId > 0 then
			AT.SetRangeFallback(hbId, slId, false)
		else
			AT.RangeFallbackTT[k]  = nil
			AT.RangeFallbackTID[k] = nil
		end
	end
	AT.RangeFallbackTT  = {}
	AT.RangeFallbackTID = {}
end

local function IsOwnPetOrParty(mobileId)
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId) then
		return true
	end
	if IsPartyMember and IsPartyMember(mobileId) then
		return true
	end
	if HealthBarManager and HealthBarManager.IsPartyMember and HealthBarManager.IsPartyMember(mobileId) then
		return true
	end
	return false
end

function AT.CheckTarget(targetId, spellId, allowExplicitSelf)
	targetId = tonumber(targetId) or 0
	if targetId <= 0 then return false end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local info = AT.GetSpellInfo(spellId)

	-- [BUG-360] Self-harm guard: never auto-fire a harmful spell onto self unless the slot is explicitly TARGETTYPE_SELF
	-- (preserves PvP self-Magic Arrow paralyze-break while preventing accidental self-nuke when CurrentTarget == playerId).
	if playerId > 0 and targetId == playerId and info and info.harmful == true and allowExplicitSelf ~= true then
		return false
	end

	-- 1. Range Protection (player self & backpack items bypass distance check)
	if AT.EnableRangeProtection and targetId ~= playerId then
		local inBag = (DoesPlayerHaveItem and DoesPlayerHaveItem(targetId) == true)
		if not inBag then
			local maxRange = (info and tonumber(info.range)) or 12
			if maxRange > 0 then
				local effRange = maxRange
				if AT.ReduceRangeByOne and effRange > 1 then
					effRange = effRange - 1
				end
				local dist = (GetDistanceFromPlayer and tonumber(GetDistanceFromPlayer(targetId))) or -1
				if dist < 0 or dist > effRange then
					return false
				end
			end
		end
	end

	-- 2. Dead & Invulnerable Protection
	if AT.EnableDeadProtection and targetId ~= playerId and IsMobile and IsMobile(targetId) then
		local isDead = IsMobileDead(targetId)
		local isRes  = (info and info.resurrection == true)
		if isRes then
			if not isDead then return false end
		else
			if isDead then return false end
		end

		local noto = GetNotorietyIdx(targetId)
		local invulIdx = (NameColor and NameColor.Notoriety and NameColor.Notoriety.INVULNERABLE) or 8
		if noto == invulIdx and info and info.harmful then
			return false
		end
	end

	-- 3. Beneficial / Harmful Notoriety Guard
	if info and targetId ~= playerId and IsMobile and IsMobile(targetId) then
		local noto = GetNotorietyIdx(targetId)
		local NC = NameColor and NameColor.Notoriety
		local nInn  = (NC and NC.INNOCENT)  or 2
		local nFrd  = (NC and NC.FRIEND)    or 3
		local nAtk  = (NC and NC.CANATTACK) or 4
		local nCrim = (NC and NC.CRIMINAL)  or 5
		local nEne  = (NC and NC.ENEMY)     or 6
		local nMurd = (NC and NC.MURDERER)  or 7

		if info.beneficial then
			-- Never auto-cast heals/cures/buffs onto enemies or attackable monsters
			if noto == nAtk or noto == nCrim or noto == nEne or noto == nMurd then
				if not IsOwnPetOrParty(targetId) then
					return false
				end
			end
		elseif info.harmful and AT.EnableNotoProtection then
			-- Never auto-cast offensive spells onto Innocent (Blue), Friend (Green), own pets, or party members
			if noto == nInn or noto == nFrd or IsOwnPetOrParty(targetId) then
				return false
			end
		end
	end

	return true
end

----------------------------------------------------------------
-- 5. Cast Tracking, Cursor Auto-Fire & Re-Engager (50ms FastTick)
----------------------------------------------------------------
AT.YieldPredicates = AT.YieldPredicates or {}

function AT.RegisterYieldPredicate(id, fn)
	if type(id) == "string" and id ~= "" and type(fn) == "function" then
		AT.YieldPredicates[id] = fn
	end
end

function AT.UnregisterYieldPredicate(id)
	if type(id) == "string" then
		AT.YieldPredicates[id] = nil
	end
end

function AT.GetLogicalTarget(hbId, itemIndex, subIndex)
	subIndex = tonumber(subIndex) or 0
	local key = SlotKey(hbId, itemIndex, subIndex)
	local vTT = AT.VirtualTargetTypes and AT.VirtualTargetTypes[key]
	if vTT ~= nil then
		local vId = (AT.VirtualTargetIds and tonumber(AT.VirtualTargetIds[key])) or 0
		return tonumber(vTT) or 0, vId
	end
	local rfTT = AT.RangeFallbackTT and AT.RangeFallbackTT[key]
	if rfTT ~= nil then
		local rfId = (AT.RangeFallbackTID and tonumber(AT.RangeFallbackTID[key])) or 0
		return tonumber(rfTT) or 0, rfId
	end
	local rawTT = (AT._RawGetTargetType and tonumber(AT._RawGetTargetType(hbId, itemIndex, subIndex)))
		or (UserActionGetTargetType and tonumber(UserActionGetTargetType(hbId, itemIndex, subIndex)))
		or 0
	local rawId = (AT._RawGetTargetId and tonumber(AT._RawGetTargetId(hbId, itemIndex, subIndex)))
		or (UserActionGetTargetId and tonumber(UserActionGetTargetId(hbId, itemIndex, subIndex)))
		or 0
	return rawTT, rawId
end

local function IsExternalPickerActive()
	if Actions and Actions.ActionEditRequest and Actions.ActionEditRequest.ActionId then
		return true
	end
	if Artemis.MacroStudio and (Artemis.MacroStudio._PendingTargetNode or Artemis.MacroStudio._PendingCatalogTargetStep) then
		return true
	end
	if Artemis.AnimalLore and Artemis.AnimalLore.IsPickingTarget then
		return true
	end
	if Artemis.OneOnReferee and Artemis.OneOnReferee.IsPickingTarget then
		return true
	end
	if Artemis.Agents and Artemis.Agents.PendingTargetRequest then
		return true
	end
	if AT.YieldPredicates then
		for _, fn in pairs(AT.YieldPredicates) do
			if type(fn) == "function" then
				local okY, yielded = pcall(fn)
				if okY and yielded == true then
					return true
				end
			end
		end
	end
	return false
end

function AT.OnSpellCast(spellId, logicalTargetType, logicalTargetId)
	spellId = tonumber(spellId) or 0
	if spellId <= 0 then return end
	local info = AT.GetSpellInfo(spellId)
	if info and (info.notarget or info.cursorOnly) then
		AT.PendingCast = nil
		return
	end
	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	local effTT = tonumber(logicalTargetType)
	if effTT == nil then
		-- Triggered from raw C++ hotkey / macro without explicit slot metadata: default to Current Target
		effTT = (TT and TT.TARGETTYPE_CURRENT) or 3
	end
	local curUpNow = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
	AT.PendingCast = {
		spellId             = spellId,
		targetType          = effTT,
		targetId            = tonumber(logicalTargetId) or 0,
		expiresAt           = NowSec() + 12.0,
		cursorSeen          = false,
		awaitOldCursorClose = curUpNow,
	}
end

-- BUG-264: Query currently valid PendingCast spellId using AutoTarget's own clock
function AT.GetActivePendingSpellId()
	local pc = AT.PendingCast
	if not pc or (tonumber(pc.spellId) or 0) <= 0 then
		return 0
	end
	if NowSec() > (pc.expiresAt or 0) then
		AT.PendingCast = nil
		return 0
	end
	return tonumber(pc.spellId) or 0
end

-- BUG-264: Notify AutoTarget when another module (e.g. SmartTarget) consumes the active spell cursor
function AT.OnCursorConsumed(targetId)
	AT.PendingCast           = nil
	AT.PendingOneShotCurrent = nil
	AT.LastFireAt            = NowSec()
	local tid = tonumber(targetId) or 0
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if tid > 0 and tid ~= playerId and IsMobile and IsMobile(tid) then
		AT.LastValidTargetId = tid
		AT.LostOutOfRange    = false
	end
end

function AT.OnManualClearTarget()
	AT.LastValidTargetId = 0
	AT.LostOutOfRange    = false
	AT.ManualClearedAt   = NowSec()
end

function AT.ForceTarget(targetId, spellId, allowExplicitSelf)
	targetId = tonumber(targetId) or 0
	if targetId <= 0 then return false end
	if spellId and not AT.CheckTarget(targetId, spellId, allowExplicitSelf) then
		return false
	end
	if HandleSingleLeftClkTarget then
		pcall(HandleSingleLeftClkTarget, targetId)
		if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OnZoltraakTargetDispatched then
			pcall(Artemis.FieldEffect.OnZoltraakTargetDispatched, targetId, spellId)
		end
		AT.LastFireAt  = NowSec()
		AT.PendingCast = nil
		return true
	end
	return false
end

function AT.OnFastTick(dt)
	if Interface and Interface.IsShuttingDown then
		return
	end
	local now = NowSec()
	local cursorUp = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
	local prevCursorUp = (AT._PrevCursorUp == true)

	-- [BUG-264] Track cursor lifecycle on PendingCast & PendingOneShotCurrent so any manual click / ESC cancel /
	-- external consumption clears stale pending entries immediately when the cursor closes (true -> false).
	local function trackCursorLifecycle(pend)
		if not pend then return false end
		if pend.awaitOldCursorClose then
			if not cursorUp then
				pend.awaitOldCursorClose = false
			end
			return true
		end
		if cursorUp then
			pend.cursorSeen = true
		elseif pend.cursorSeen or prevCursorUp then
			-- Cursor was observed open for this cast and has now closed -> clear stale pending cast
			if pend.cursorSeen then
				return false
			end
		end
		return true
	end

	if AT.PendingCast and not trackCursorLifecycle(AT.PendingCast) then
		AT.PendingCast = nil
	end
	if AT.PendingOneShotCurrent and not trackCursorLifecycle(AT.PendingOneShotCurrent) then
		AT.PendingOneShotCurrent = nil
	end

	-- [BUG-176] One-shot hybrid CurrentTarget resolver when AutoTarget is OFF:
	-- Fires immediately on the first cursor frame if target is valid & <= 10 tiles;
	-- otherwise leaves the cursor open and waiting without auto-chasing.
	if not AT.Enabled then
		local osCast = AT.PendingOneShotCurrent
		if osCast then
			if now > (osCast.expiresAt or 0) then
				AT.PendingOneShotCurrent = nil
			elseif cursorUp and not osCast.awaitOldCursorClose and not IsExternalPickerActive() then
				AT.PendingOneShotCurrent = nil
				if not AT.ShouldFallbackToCursor(osCast.spellId, osCast.targetType, osCast.targetId) then
					local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
					local tid = 0
					if TT and osCast.targetType == TT.TARGETTYPE_OBJECT_ID then
						tid = tonumber(osCast.targetId) or 0
					else
						local ct = WindowData and WindowData.CurrentTarget
						if ct and (ct.HasTarget == true or ct.HasTarget == 1) then
							tid = tonumber(ct.TargetId) or 0
						end
					end
					if tid > 0 and HandleSingleLeftClkTarget then
						-- [BUG-360] Defense-in-depth self-harm guard on One-Shot CurrentTarget dispatch
						local pId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
						local osInfo = AT.GetSpellInfo(osCast.spellId)
						local isSelfHarmCurrent = (pId > 0 and tid == pId and osInfo and osInfo.harmful == true and TT and osCast.targetType == TT.TARGETTYPE_CURRENT)
						if not isSelfHarmCurrent then
							pcall(HandleSingleLeftClkTarget, tid)
							if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OnZoltraakTargetDispatched then
								pcall(Artemis.FieldEffect.OnZoltraakTargetDispatched, tid, osCast.spellId)
							end
						end
					end
				end
			end
		end
		AT._PrevCursorUp = cursorUp
		return
	end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0

	-- 1. Cursor Auto-Fire when a spell cursor is open
	if cursorUp and (now - AT.LastFireAt) >= 0.25 and not IsExternalPickerActive() then
		local pc = AT.PendingCast
		if pc and now > (pc.expiresAt or 0) then
			AT.PendingCast = nil
			pc = nil
		end
		if pc and not pc.awaitOldCursorClose and pc.spellId and pc.spellId > 0 then
			-- [BUG-265] When AutoTarget is ON, TARGETTYPE_CURSOR slots for targeted spells (excluding cursorOnly/notarget
			-- already filtered in OnSpellCast) also auto-fire onto CurrentTarget through AT.CheckTarget guards.
			local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
			local tType = pc.targetType
			local targetId = 0
			if TT and tType == TT.TARGETTYPE_SELF then
				targetId = playerId
			elseif TT and tType == TT.TARGETTYPE_OBJECT_ID then
				targetId = pc.targetId or 0
			else
				targetId = (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
			end
			local isExplicitSelf = (TT and tType == TT.TARGETTYPE_SELF) or false
			if targetId > 0 and AT.CheckTarget(targetId, pc.spellId, isExplicitSelf) then
				AT.ForceTarget(targetId, pc.spellId, isExplicitSelf)
				AT._PrevCursorUp = cursorUp
				return
			end
		end
	elseif not cursorUp and AT.PendingCast and now > (AT.PendingCast.expiresAt or 0) then
		AT.PendingCast = nil
	end

	AT._PrevCursorUp = cursorUp

	-- 2. Out-of-Range Target Auto Re-Engager (150ms interval)
	if not AT.EnableReEngager then return end
	AT.ReEngageAccum = (AT.ReEngageAccum or 0) + (tonumber(dt) or 0.05)
	if AT.ReEngageAccum < 0.15 then return end
	AT.ReEngageAccum = 0

	local curHas = (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget == true) or false
	local curId  = (curHas and tonumber(WindowData.CurrentTarget.TargetId)) or 0
	local curTyp = (curHas and tonumber(WindowData.CurrentTarget.TargetType)) or 0

	if curHas and curId > 0 and curTyp == 2 and curId ~= playerId then
		AT.LastValidTargetId = curId
		AT.LostOutOfRange    = false
	elseif (not curHas or curId == 0) and AT.LastValidTargetId > 0 then
		-- BUG-269: Suspend Re-Engager while MainMenuWindow is showing
		if DoesWindowNameExist and DoesWindowNameExist("MainMenuWindow") and WindowGetShowing and WindowGetShowing("MainMenuWindow") then
			return
		end
		local lastId = AT.LastValidTargetId
		local isMob  = (IsMobile and IsMobile(lastId) == true) or false
		local isDead = (isMob and IsMobileDead(lastId)) or false
		local dist   = (GetDistanceFromPlayer and tonumber(GetDistanceFromPlayer(lastId))) or -1

		if not AT.LostOutOfRange then
			-- Case A: Target had NOT been observed out-of-range yet.
			if isMob and isDead then
				-- Target died -> clean finish without re-engaging
				AT.LastValidTargetId = 0
				AT.LostOutOfRange    = false
			elseif isMob and dist >= 0 and dist <= 18 then
				-- Target is still alive & within 18 tiles while CurrentTarget vanished ->
				-- User manually cleared target (e.g. Esc key); never resurrect target!
				AT.LastValidTargetId = 0
				AT.LostOutOfRange    = false
			else
				-- Genuine out-of-range / offscreen loss (>18 tiles or despawned offscreen)
				AT.LostOutOfRange = true
			end
		else
			-- Case B: Genuine out-of-range loss previously observed; re-engage once on return <= 18 tiles
			if isMob and isDead then
				AT.LastValidTargetId = 0
				AT.LostOutOfRange    = false
			elseif not cursorUp and not IsExternalPickerActive() then
				if (now - AT.ManualClearedAt) < 1.0 or (now - AT.LastReEngageAt) < 0.4 then
					return
				end
				if isMob and dist >= 0 and dist <= 18 then
					AT.LastReEngageAt = now
					AT.LostOutOfRange = false
					if HandleSingleLeftClkTarget then
						pcall(HandleSingleLeftClkTarget, lastId)
					end
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 6. Toggle / Enable / Disable & Hotbar Integration
----------------------------------------------------------------
function AT.IsAutoTargetSlot(hotbarId, slot, subIndex)
	subIndex = tonumber(subIndex) or 0
	if not UserActionGetType or not UserActionGetId then return false end
	local okId, rawActId = pcall(UserActionGetId, hotbarId, slot, subIndex)
	local actId = (okId and tonumber(rawActId)) or 0
	if actId == AT.ACTION_ID then
		return true
	end
	local actType = UserActionGetType(hotbarId, slot, subIndex)
	if actType == SystemData.UserAction.TYPE_SPEECH_USER_COMMAND and UserActionSpeechGetText then
		local okSp, rawSp = pcall(UserActionSpeechGetText, hotbarId, slot, subIndex)
		if okSp and rawSp then
			local s = string.lower((Artemis and Artemis.S and Artemis.S(rawSp)) or WStringToString(rawSp) or "")
			if string.find(s, "autotarget.toggle", 1, true) then
				return true
			end
		end
	end
	return false
end

function AT.UpdateHotbarSlots()
	if not HotbarSystem or not HotbarSystem.SpecialActions then return end
	local map = HotbarSystem.SpecialActions[AT.ACTION_ID]
	if not map then return end
	local on = (AT.Enabled == true)
	for elem, _ in pairs(map) do
		if HotbarSystem.SetSlotAlert then
			HotbarSystem.SetSlotAlert(elem, on, 52, 211, 153, 0.32)
		elseif DoesWindowNameExist(elem .. "Alert") then
			WindowSetTintColor(elem .. "Alert", 52, 211, 153)
			WindowSetAlpha(elem .. "Alert", on and 0.32 or 0.0)
			WindowSetShowing(elem .. "Alert", on)
		end
	end
end

local function AnnounceState(enabled)
	local msg = enabled
		and "オートターゲット: ON (射程外詠唱待機・射程内自動発動・誤爆保護)"
		or  "オートターゲット: OFF (通常ターゲティング)"
	local hue = enabled and 68 or 1152
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, W(msg), hue, true)
	end
	if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
		pcall(WindowUtils.ChatPrint, W("[Artemis] " .. msg), SystemData.ChatLogFilters.SYSTEM)
	end
end

function AT.Enable(silent)
	AT.InstallTargetTypeHooks()
	AT.Enabled = true
	AT.SaveSettings()
	AT.VirtualizeAllHotbars()
	AT.UpdateHotbarSlots()
	if not silent then
		AnnounceState(true)
	end
end

function AT.Disable(silent)
	AT.Enabled           = false
	AT.PendingCast       = nil
	AT.LastValidTargetId = 0
	AT.LostOutOfRange    = false
	AT.RestoreAllHotbars()
	AT.SaveSettings()
	AT.UpdateHotbarSlots()
	if not silent then
		AnnounceState(false)
	end
end

function AT.Toggle()
	if AT.Enabled then
		AT.Disable(false)
	else
		AT.Enable(false)
	end
end

----------------------------------------------------------------
-- 7. ActionsWindow Registration & Hotbar Context Menu
----------------------------------------------------------------
function AT.RegisterActionData()
	if not ActionsWindow then return end
	ActionsWindow.ActionData = ActionsWindow.ActionData or {}
	local speechCmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 56
	ActionsWindow.ActionData[AT.ACTION_ID] = {
		type           = speechCmdType,
		inActionWindow = true,
		iconId         = AT.ICON_ID,
		nameString     = W("オートターゲット切替 (AutoTarget)"),
		detailString   = W("射程外詠唱待機・射程内自動発動・射程/死亡/カルマ誤爆保護・18マス自動再捕捉を行うオートターゲットの ON / OFF を切り替えます。右クリックから各保護設定を変更できます。"),
		callback       = L"script AutoTarget.Toggle()",
		searchKeywords = "autotarget auto target オートターゲット 自動照準 射程外詠唱 詠唱待機 誤爆保護 再捕捉 5702",
	}
	if ActionsWindow.Groups then
		local function ensureInGroup(grpIdx)
			local grp = ActionsWindow.Groups[grpIdx]
			if grp and type(grp.index) == "table" then
				for _, id in ipairs(grp.index) do
					if id == AT.ACTION_ID then return end
				end
				table.insert(grp.index, 1, AT.ACTION_ID)
			end
		end
		ensureInGroup(2)
		ensureInGroup(6)
	end
end

function AT.AppendSlotContextMenu(param)
	if not ContextMenu then return end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(AT.Enabled and "★ オートターゲットを OFF にする" or "★ オートターゲットを ON にする"),
		0, "artemis_at_toggle", param, false
	)
	local sub = {
		{ str = W("① 射程外保護 (射程内で自動発動)"),       flags = 0, returnCode = "artemis_at_opt_range",   param = param, pressed = AT.EnableRangeProtection },
		{ str = W("② 射程 -1 マス安全マージン"),             flags = 0, returnCode = "artemis_at_opt_reduce1", param = param, pressed = AT.ReduceRangeByOne },
		{ str = W("③ 死亡・無敵ターゲット保護"),             flags = 0, returnCode = "artemis_at_opt_dead",    param = param, pressed = AT.EnableDeadProtection },
		{ str = W("④ 青・緑・PT・自ペット誤爆保護"),         flags = 0, returnCode = "artemis_at_opt_noto",    param = param, pressed = AT.EnableNotoProtection },
		{ str = W("⑤ 射程外ロスト後の自動再捕捉 (18マス)"),  flags = 0, returnCode = "artemis_at_opt_reeng",   param = param, pressed = AT.EnableReEngager },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("⚙ 呪文オート発動設定 ▸"), 0, 0, param, false, sub)
end

function AT.HandleContextMenuReturnCode(returnCode, param)
	if type(returnCode) ~= "string" or not string.find(returnCode, "^artemis_at_") then
		return false
	end
	if returnCode == "artemis_at_toggle" then
		AT.Toggle()
	elseif returnCode == "artemis_at_opt_range" then
		AT.EnableRangeProtection = not AT.EnableRangeProtection
		AT.SaveSettings()
	elseif returnCode == "artemis_at_opt_reduce1" then
		AT.ReduceRangeByOne = not AT.ReduceRangeByOne
		AT.SaveSettings()
	elseif returnCode == "artemis_at_opt_dead" then
		AT.EnableDeadProtection = not AT.EnableDeadProtection
		AT.SaveSettings()
	elseif returnCode == "artemis_at_opt_noto" then
		AT.EnableNotoProtection = not AT.EnableNotoProtection
		AT.SaveSettings()
	elseif returnCode == "artemis_at_opt_reeng" then
		AT.EnableReEngager = not AT.EnableReEngager
		AT.SaveSettings()
	elseif returnCode == "artemis_at_open_cfg" then
		if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
			Artemis.SettingsMenu.OpenCategory("Status", "autotarget")
		elseif Artemis.SettingsMenu and Artemis.SettingsMenu.Show then
			if Artemis.SettingsMenu.ActiveSubTabs then
				Artemis.SettingsMenu.ActiveSubTabs.Status = "autotarget"
			end
			Artemis.SettingsMenu.Show("Status")
		end
	end
	return true
end

----------------------------------------------------------------
-- 8. Module Lifecycle
----------------------------------------------------------------
function AT.Initialize()
	if AT.Initialized then return end
	AT.LoadSettings()
	AT.InstallTargetTypeHooks()
	AT.RegisterActionData()

	if AT.Enabled then
		AT.VirtualizeAllHotbars()
	else
		-- [BUG-266] Crash recovery when starting with AutoTarget OFF: restore any leftover AT_TT_* slots in C++
		AT.RestoreAllHotbars()
	end
	AT.UpdateHotbarSlots()

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("AutoTargetFast", "fast", AT.OnFastTick)
	end
	AT.Initialized = true
end

function AT.Shutdown()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("AutoTargetFast")
	end
	-- Always restore C++ TargetTypes cleanly on shutdown so character XML never persists virtualized CURSOR states
	AT.RestoreAllRangeFallbacks()
	AT.RestoreAllHotbars()
	AT.PendingCast           = nil
	AT.PendingOneShotCurrent = nil
	AT._PrevCursorUp         = false
	AT.LastValidTargetId     = 0
	AT.LostOutOfRange        = false
	AT.Initialized = false
end