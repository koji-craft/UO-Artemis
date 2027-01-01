----------------------------------------------------------------
-- Artemis Unified Flat-Dark Character Abilities Window
-- File: Modules/CharacterAbilities.lua
--
-- Unifies C++ CharacterAbilities (Alt+B / Action 5010),
-- Paperdoll [Abil], and HotbarManager into a single pooled
-- flat-dark window with:
--   1. Top pinned Primary & Secondary Weapon Ability cards
--   2. Live LMC & 3.0s consecutive double-mana penalty display
--   3. 31 Weapon Special Moves encyclopedia (4 filter tabs + MP sort)
--   4. Racial Abilities tab (Active vs Passive)
--   5. Zero LegacyBook gump decompression & zero row-destroy churn
----------------------------------------------------------------

CharacterAbilities = {}

CharacterAbilities.TID = {
	CharacterAbilities = 1112228,
	WEAPON             = 1112229,
	RACIAL             = 1112230,
	Weapon             = 1062759,
	Active             = 1112231,
	Index              = 3010003,
	Passive            = 1112232,
	PrimaryAbility     = 1062105,
	SecondaryAbility   = 1062106,
}

CharacterAbilities.WEAPONABILITY_OFFSET = 1000
CharacterAbilities.RACIALABILITY_OFFSET = 3000
CharacterAbilities.WEAPONABILITY_MAX    = 31
CharacterAbilities.ROWS_PER_PAGE        = 10

CharacterAbilities.MaxRacialAbilities = 0
CharacterAbilities.CurrentTab         = 1
CharacterAbilities.CurrentPage        = 1
CharacterAbilities.MaxPages           = 1
CharacterAbilities.SortByMana         = false
CharacterAbilities.ActiveArmedIndex   = 0 -- 0=none, 1=primary, 2=secondary
CharacterAbilities.ManaBefore         = 0
CharacterAbilities.NeedsRefresh       = true
CharacterAbilities.Initialized        = false
CharacterAbilities.HoveredSlotKey     = nil
CharacterAbilities.LastCooldownTenth  = -1
CharacterAbilities.SelectedDetailId   = 0
CharacterAbilities.LastVisibleRows    = 0

-- Pooled slot metadata keyed by button window name
CharacterAbilities.SlotMeta     = {}
CharacterAbilities.FilteredList = {}

-- Exact Racial Ability IDs (3001..3025 from GameData.uop) with numeric effects & Character Properties reflection notes
local RACIAL_PROPERTY_GUIDE = {
	-- Human (3001..3004)
	[3001] = {
		race     = "人間",
		effect   = "最大所持重量 +60 ストーン",
		propNote = "ステータス画面の「重量 (最大値)」に常時自動合算されています。",
	},
	[3002] = {
		race     = "人間",
		effect   = "HP自動回復 +2 (常時ボーナス)",
		propNote = "装備品のHP回復上限 (18) とは別枠の種族ボーナスとして常時適用されます。",
	},
	[3003] = {
		race     = "人間",
		effect   = "伐採 (木材+2)・採掘 (鉱石+1)・解体 (皮革+1) の採取量増加",
		propNote = "ステータス数値項目はなく、資源採取アクション時に常時自動で適用されます。",
	},
	[3004] = {
		race     = "人間",
		effect   = "リアル値 20.0 未満の全スキルを「基本値 20.0」相当として判定",
		propNote = "スキル一覧の数値表示自体は変化しませんが、成功率・効果判定時に常時自動適用されます。",
	},
	-- Elf (3011..3016)
	[3011] = {
		race     = "エルフ",
		effect   = "常時 暗視 (Night Sight) 状態",
		propNote = "ステータス数値項目はなく、暗所・ダンジョンでも常に明るい視界が維持されます。",
	},
	[3012] = {
		race     = "エルフ",
		effect   = "エネルギー属性抵抗の最大上限 +5 (基本上限 70 → 75)",
		propNote = "ステータス画面の「エネ抵抗」上限値に常時反映されています。",
	},
	[3013] = {
		race     = "エルフ",
		effect   = "採掘・伐採等で色付き素材・特殊資源を発見する確率が上昇",
		propNote = "ステータス数値項目はなく、資源採取アクション時に常時自動で適用されます。",
	},
	[3014] = {
		race     = "エルフ",
		effect   = "他者から Tracking (追跡) スキルで探知されにくくなる",
		propNote = "ステータス数値項目はなく、受動判定として常時自動適用されます。",
	},
	[3015] = {
		race     = "エルフ",
		effect   = "周囲に隠れている対象 (Hiding / Stealth) を自動発見する確率が上昇",
		propNote = "ステータス数値項目はなく、移動・待機中の受動探知判定に常時自動適用されます。",
	},
	[3016] = {
		race     = "エルフ",
		effect   = "最大マナ (Max Mana) +20 ボーナス",
		propNote = "ステータス画面の「マナ (最大値)」に常時自動合算されています。",
	},
	-- Gargoyle (3021..3025)
	[3021] = {
		race     = "ガーゴイル",
		effect   = "歩行モード ⇔ 飛行モードの切替 (騎乗並みの高速移動・飛行地形の通過)",
		propNote = "発動型特性：行クリックで発動、ドラッグでホットバー登録可 (重傷時等は離陸不可)。",
	},
	[3022] = {
		race     = "ガーゴイル",
		effect   = "減少HP 20%ごとに 武器ダメージ+15% (最大+60%) / 魔法ダメージ+3% (最大+12%)",
		propNote = "被ダメージ時に動的発動し、装備品の武器ダメージ・魔法ダメージ上限とは別枠で加算されます。",
	},
	[3023] = {
		race     = "ガーゴイル",
		effect   = "練成 (Imbuing) の成功率上昇 ＆ 生産品の高品質・強化成功率ボーナス",
		propNote = "ステータス数値項目はなく、練成・生産アクション時に常時自動適用されます。",
	},
	[3024] = {
		race     = "ガーゴイル",
		effect   = "投擲 (Throwing) 使用時に命中率 +5% ボーナス ＆ 距離ペナルティ軽減",
		propNote = "投擲武器の命中判定時に自動適用されます (装備の命中率上限45%枠内)。",
	},
	[3025] = {
		race     = "ガーゴイル",
		effect   = "神秘呪文 (Mysticism) の基本値 30.0 保証 ＆ マナ自動回復 +2 ボーナス",
		propNote = "マナ回復 +2 が常時適用され、神秘スキル未習得でも初級神秘呪文を扱えます。",
	},
}

-- Accurate UO weapon category classifications for encyclopedia filtering
local MELEE_SPM_SET = {
	[1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true,
	[7] = true, [8] = true, [9] = true, [11] = true, [12] = true, [13] = true,
	[14] = true, [15] = true, [16] = true, [17] = true, [18] = true, [19] = true,
	[20] = true, [21] = true, [23] = true, [24] = true, [27] = true, [29] = true,
}

local RANGED_SPM_SET = {
	[1] = true, [3] = true, [6] = true, [7] = true, [9] = true, [10] = true,
	[11] = true, [22] = true, [23] = true, [25] = true, [26] = true, [27] = true,
	[28] = true, [30] = true, [31] = true,
}

local BUSHIDO_NINJITSU_SET = {
	[14] = true, [15] = true, [16] = true, [17] = true, [18] = true,
	[19] = true, [20] = true, [21] = true, [22] = true, [23] = true,
}

CharacterAbilities.TABS = {
	{ id = 1, label = "全SPM(31)", tip = "全31種の武器スペシャルムーブ (SPM) 一覧を表示します" },
	{ id = 2, label = "近接特技",   tip = "剣術・棍術・槍術・格闘で使用できる近接系SPMを表示します" },
	{ id = 3, label = "弓・投擲",   tip = "弓術・投擲武器で使用できる遠距離系SPMを表示します" },
	{ id = 4, label = "武士・忍術", tip = "武士道または忍術スキル (50以上) を必要とするSPMを表示します" },
	{ id = 5, label = "種族特性",   tip = "人間・エルフ・ガーゴイル固有の種族特性を表示します" },
}

local function W(text)
	if type(text) == "wstring" then
		return text
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(text or ""))
	end
	if CustomMod and CustomMod.W then
		return CustomMod.W(tostring(text or ""))
	end
	return StringToWString(tostring(text or ""))
end

local function SetRectTint(winName, r, g, b, a)
	if DoesWindowNameExist(winName) then
		WindowSetTintColor(winName, r, g, b)
		if a ~= nil then
			WindowSetAlpha(winName, a)
		end
	end
end

local function SetRectCol(winName, col, fallbackR, fallbackG, fallbackB, fallbackA)
	if col then
		SetRectTint(winName, col.r, col.g, col.b, col.a or fallbackA)
	else
		SetRectTint(winName, fallbackR, fallbackG, fallbackB, fallbackA)
	end
end

local function SetTextCol(lblName, r, g, b)
	if not DoesWindowNameExist(lblName) then return end
	if Artemis and Artemis.Theme and Artemis.Theme.AdaptRGB and Artemis.Config and Artemis.Config.Theme and Artemis.Config.Theme.IsLightTheme then
		r, g, b = Artemis.Theme.AdaptRGB(r, g, b)
	end
	LabelSetTextColor(lblName, r, g, b)
end

local function GetEquippedRawId(slotIndex)
	local rawId = 0
	if EquipmentData and EquipmentData.GetWeaponAbilityId then
		rawId = tonumber(EquipmentData.GetWeaponAbilityId(slotIndex)) or 0
	elseif GetWeaponAbilityId then
		rawId = tonumber(GetWeaponAbilityId(slotIndex)) or 0
	end
	return rawId
end

local function IsPosLocked()
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		return Artemis.DataStore.LoadBoolean("CharacterAbilities_PosLocked", false) == true
	end
	return false
end

local function SyncPosLockVisual()
	local win = "CharacterAbilities"
	local btn = win .. "BtnPosLock"
	if not DoesWindowNameExist(win) then return end

	local locked = IsPosLocked()
	WindowSetMovable(win, not locked)

	if DoesWindowNameExist(btn) then
		local iconTex = locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked"
		if DoesWindowNameExist(btn .. "Icon") then
			DynamicImageSetTexture(btn .. "Icon", iconTex, 0, 0)
			DynamicImageSetTextureDimensions(btn .. "Icon", 64, 64)
			DynamicImageSetTextureScale(btn .. "Icon", 1.0)
			WindowSetDimensions(btn .. "Icon", 16, 16)
			WindowSetShowing(btn .. "Icon", true)
		end
		if DoesWindowNameExist(btn .. "Label") then
			LabelSetText(btn .. "Label", L"")
			WindowSetShowing(btn .. "Label", false)
		end
		if locked then
			SetRectTint(btn .. "BG", 58, 44, 16, 0.94)
			SetRectTint(btn .. "Border", 235, 185, 65, 0.98)
		else
			local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
			SetRectCol(btn .. "BG", T.BtnNormalBG, 18, 26, 38, 0.90)
			SetRectCol(btn .. "Border", T.BtnNormalBorder, 64, 92, 128, 0.92)
		end
		if Artemis and Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[btn] then
			local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
			Artemis.UI.Buttons[btn].icon = iconTex
			Artemis.UI.Buttons[btn].bg = locked and { r = 58, g = 44, b = 16, a = 0.94 } or (T.BtnNormalBG or { r = 18, g = 26, b = 38, a = 0.90 })
			Artemis.UI.Buttons[btn].border = locked and { r = 235, g = 185, b = 65, a = 0.98 } or (T.BtnNormalBorder or { r = 64, g = 92, b = 128, a = 0.92 })
		end
	end
end

local function GetParentScale()
	if DoesWindowNameExist("CharacterAbilities") and WindowGetScale then
		local s = tonumber(WindowGetScale("CharacterAbilities"))
		if s and s > 0.1 then
			return s
		end
	end
	if InterfaceCore and tonumber(InterfaceCore.scale) and tonumber(InterfaceCore.scale) > 0.1 then
		return tonumber(InterfaceCore.scale)
	end
	return 1.0
end

local function SetupScaledLabel(lblName, visualW, visualH, fontScale, text)
	if not DoesWindowNameExist(lblName) then return end
	local sc = tonumber(fontScale) or 0.78
	local pScale = GetParentScale()
	WindowSetDimensions(
		lblName,
		math.floor(visualW / sc + 0.5),
		math.floor(visualH / sc + 0.5)
	)
	WindowSetScale(lblName, sc * pScale)
	if text ~= nil then
		LabelSetText(lblName, W(text))
	end
end

local function CleanTidWString(tid)
	if not tid or tid == 0 or not GetStringFromTid then
		return L""
	end
	local raw = GetStringFromTid(tid)
	if not raw then
		return L""
	end
	local cleaned = wstring.gsub(raw, L"%s*~[^~]+~", L"")
	cleaned = wstring.gsub(cleaned, L"~[^~]+~", L"")
	if WindowUtils and WindowUtils.translateMarkup then
		cleaned = WindowUtils.translateMarkup(cleaned)
	end
	return cleaned
end

local function FormatWeaponsCompact(weapons)
	if not weapons or weapons == "" then
		return ""
	end
	local s = tostring(weapons)
	s = string.gsub(s, "%s*<[Bb][Rr]%s*/?>%s*", ", ")
	s = string.gsub(s, "^[,%s]+", "")
	s = string.gsub(s, "[,%s]+$", "")
	return s
end

local function SetMeasuredWrappedLabel(lblName, parentName, relX, relY, visualW, fontScale, wtext)
	if not DoesWindowNameExist(lblName) then
		return 18
	end
	local sc        = tonumber(fontScale) or 0.78
	local pScale    = GetParentScale()
	local unscaledW = math.floor(visualW / sc + 0.5)

	WindowSetScale(lblName, pScale)
	LabelSetFont(lblName, "UO_DefaultText", (WindowUtils and WindowUtils.FONT_DEFAULT_TEXT_LINESPACING) or 18)
	WindowSetDimensions(lblName, unscaledW, 0)
	LabelSetText(lblName, wtext or L"")

	local _, textH  = LabelGetTextDimensions(lblName)
	local _, winH   = WindowGetDimensions(lblName)
	local unscaledH = math.max(tonumber(textH) or 0, tonumber(winH) or 0, 18)
	WindowSetDimensions(lblName, unscaledW, unscaledH + 4)
	WindowSetScale(lblName, sc * pScale)

	WindowClearAnchors(lblName)
	WindowAddAnchor(lblName, "topleft", parentName, "topleft", relX, relY)

	return math.ceil((unscaledH + 2) * sc)
end

local function RegisterArtemisButton(btnName, w, h, opts)
	if not DoesWindowNameExist(btnName) then return end
	WindowSetDimensions(btnName, w, h)
	if DoesWindowNameExist(btnName .. "Strike") then
		WindowSetShowing(btnName .. "Strike", false)
	end
	if opts.icon then
		if DoesWindowNameExist(btnName .. "Label") then
			LabelSetText(btnName .. "Label", L"")
			WindowSetShowing(btnName .. "Label", false)
		end
		if DoesWindowNameExist(btnName .. "Icon") then
			local iconSz = opts.iconSize or 16
			DynamicImageSetTexture(btnName .. "Icon", opts.icon, 0, 0)
			DynamicImageSetTextureDimensions(btnName .. "Icon", 64, 64)
			DynamicImageSetTextureScale(btnName .. "Icon", 1.0)
			WindowSetDimensions(btnName .. "Icon", iconSz, iconSz)
			WindowSetShowing(btnName .. "Icon", true)
		end
	else
		local lbl = btnName .. "Label"
		if DoesWindowNameExist(lbl) then
			local sc = opts.fontScale or 0.76
			local pScale = GetParentScale()
			WindowClearAnchors(lbl)
			WindowAddAnchor(lbl, "center", btnName, "center", 0, opts.labelOffsetY or 0)
			WindowSetDimensions(
				lbl,
				math.floor(math.max(10, w - 4) / sc + 0.5),
				math.floor(math.max(10, h - 4) / sc + 0.5)
			)
			WindowSetScale(lbl, sc * pScale)
			LabelSetText(lbl, W(opts.text or ""))
			LabelSetTextColor(lbl, 235, 242, 255)
			WindowSetShowing(lbl, true)
		end
	end

	local bg  = opts.bg     or { r = 20, g = 28, b = 42, a = 0.92 }
	local bdr = opts.border or { r = 64, g = 96, b = 138, a = 0.94 }
	local hBg = opts.hoverBg or { r = 34, g = 52, b = 80, a = 0.98 }
	local hBd = opts.hoverBorder or { r = 105, g = 205, b = 255, a = 1.0 }
	SetRectTint(btnName .. "BG", bg.r, bg.g, bg.b, bg.a)
	SetRectTint(btnName .. "Border", bdr.r, bdr.g, bdr.b, bdr.a)

	if Artemis and Artemis.UI and Artemis.UI.Buttons then
		Artemis.UI.Buttons[btnName] = {
			name           = btnName,
			text           = opts.text,
			icon           = opts.icon,
			iconSize       = opts.iconSize or 16,
			iconSourceSize = 64,
			style          = opts.style or "default",
			hasCustomBg    = true,
			bg             = bg,
			border         = bdr,
			hoverBg        = hBg,
			hoverBorder    = hBd,
			tooltip        = opts.tooltip,
			onClick        = opts.onClick,
			onRClick       = opts.onRClick,
		}
	end
end

local function SyncPaperdollHeaderButton(isShowing)
	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId then
		local pid = WindowData.PlayerStatus.PlayerId
		local pdWin = "PaperdollWindow" .. tostring(pid)
		if DoesWindowNameExist(pdWin .. "ToggleCharacterAbilities") and ButtonSetPressedFlag then
			ButtonSetPressedFlag(pdWin .. "ToggleCharacterAbilities", isShowing == true)
		end
		if PaperdollWindow and PaperdollWindow.UpdateHeaderControls then
			pcall(PaperdollWindow.UpdateHeaderControls, pid)
		end
	end
end

----------------------------------------------------------------
-- Lifecycle: Initialize / Shutdown / Open / Close / Toggle
----------------------------------------------------------------
function CharacterAbilities.ApplyFrameChrome()
	local win = "CharacterAbilities"
	if not DoesWindowNameExist(win) then return end
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	SetRectCol(win .. "Border",     T.WindowBorder, 54, 78, 110, 0.96)
	SetRectCol(win .. "BG",         T.WindowBG,     11, 15, 23,  0.95)
	SetRectCol(win .. "HeaderBG",   T.HeaderBG,     16, 23, 35,  0.98)
	SetRectCol(win .. "Accent",     T.WindowAccent, 68, 170, 240, 0.95)
	SetRectCol(win .. "ColHdrBG",   T.CardBG,       18, 26, 39,  0.95)
	SetRectCol(win .. "FooterLine", T.Divider,      44, 62, 86,  0.85)
	SetTextCol(win .. "Title", 255, 215, 90)
	SetTextCol(win .. "ColHdrLeft", 155, 175, 205)
	SetTextCol(win .. "ColHdrMid", 155, 175, 205)
	SetTextCol(win .. "ColHdrRight", 155, 175, 205)
	SetTextCol(win .. "HintLbl", 145, 165, 190)
	SetTextCol(win .. "PageLbl", 215, 228, 245)

	local dCard = win .. "DetailCard"
	if DoesWindowNameExist(dCard) then
		SetRectCol(dCard .. "Border",     T.BtnPrimaryBorder, 76, 152, 225, 0.98)
		SetRectCol(dCard .. "BG",         T.CardBG,           14, 21, 33,   0.98)
		SetRectCol(dCard .. "AccentBar",  T.WindowAccent,     56, 189, 248, 1.0)
		SetRectCol(dCard .. "IconBorder", T.SlotOccupiedBorder, 68, 128, 190, 0.96)
		SetRectTint(dCard .. "IconBG", 10, 15, 24, 0.98)
		SetRectCol(dCard .. "Divider",    T.Divider,          44, 66, 94,   0.90)
		SetRectCol(dCard .. "ExtraBG",    T.SlotBG,           10, 16, 26,   0.94)
		SetTextCol(dCard .. "Title", 255, 220, 100)
		SetTextCol(dCard .. "Badge", 125, 215, 255)
		SetTextCol(dCard .. "Desc",  232, 240, 252)
		SetTextCol(dCard .. "Extra", 155, 228, 192)
	end

	for _, bName in ipairs({ win .. "BtnSort", win .. "BtnPrev", win .. "BtnNext" }) do
		if DoesWindowNameExist(bName) then
			SetRectCol(bName .. "BG", T.BtnNormalBG, 20, 28, 42, 0.92)
			SetRectCol(bName .. "Border", T.BtnNormalBorder, 64, 96, 138, 0.94)
			SetTextCol(bName .. "Label", 235, 242, 255)
			if Artemis and Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[bName] then
				Artemis.UI.Buttons[bName].bg          = T.BtnNormalBG     or { r = 20, g = 28, b = 42, a = 0.92 }
				Artemis.UI.Buttons[bName].border      = T.BtnNormalBorder or { r = 64, g = 96, b = 138, a = 0.94 }
				Artemis.UI.Buttons[bName].hoverBg     = T.BtnHoverBG      or { r = 34, g = 52, b = 80, a = 0.98 }
				Artemis.UI.Buttons[bName].hoverBorder = T.BtnHoverBorder  or { r = 105, g = 205, b = 255, a = 1.0 }
			end
		end
	end
	SyncPosLockVisual()
end

function CharacterAbilities.ApplyTheme()
	CharacterAbilities.ApplyFrameChrome()
	CharacterAbilities.Refresh()
end

function CharacterAbilities.ApplyLabelMetrics()
	local win = "CharacterAbilities"
	if not DoesWindowNameExist(win) then return end
	local pScale = GetParentScale()

	SetupScaledLabel(win .. "Title",       150, 20, 0.88, "武器特技・種族特性")
	if DoesWindowNameExist(win .. "LmcBadge") then
		WindowClearAnchors(win .. "LmcBadge")
		WindowAddAnchor(win .. "LmcBadge", "topleft", win, "topleft", 154, 8)
		if WindowSetHandleInput then
			pcall(WindowSetHandleInput, win .. "LmcBadge", true)
		end
	end
	SetupScaledLabel(win .. "LmcBadge",    262, 17, 0.75)
	SetupScaledLabel(win .. "ColHdrLeft",  222, 15, 0.75)
	SetupScaledLabel(win .. "ColHdrMid",   148, 15, 0.75)
	SetupScaledLabel(win .. "ColHdrRight", 110, 15, 0.75)
	SetupScaledLabel(win .. "HintLbl",     352, 18, 0.75, "左クリック:発動 / ドラッグ:Bar登録 / Ctrl+左:単発枠")
	SetupScaledLabel(win .. "PageLbl",      64, 17, 0.80)

	-- Active Card label dimensions & scales (264px card -> 188px text width from x=68 to x=256)
	for i = 1, 2 do
		local card = win .. "ActiveCard" .. i
		if DoesWindowNameExist(card) then
			SetupScaledLabel(card .. "RoleLbl", 188, 16, 0.74)
			SetupScaledLabel(card .. "Name",    188, 20, 0.84)
			SetupScaledLabel(card .. "SubText", 188, 17, 0.76)
		end
	end

	-- 5 Tab labels (104x24 tab -> centered horizontally & vertically above bottom SelectedBar)
	for i = 1, 5 do
		local tabBtn = win .. "TabButton" .. i
		local tabLbl = tabBtn .. "Label"
		local tInfo  = CharacterAbilities.TABS[i]
		if DoesWindowNameExist(tabLbl) and tInfo then
			local sc = 0.78
			WindowClearAnchors(tabLbl)
			WindowAddAnchor(tabLbl, "center", tabBtn, "center", 0, -1)
			WindowSetDimensions(tabLbl, math.floor(100 / sc + 0.5), 22)
			WindowSetScale(tabLbl, sc * pScale)
			LabelSetText(tabLbl, W(tInfo.label))
		end
	end

	-- 10 Pooled row label dimensions & scales (536px row: Name x=38..260, Tag x=264..414, Cost x=416..526)
	for r = 1, CharacterAbilities.ROWS_PER_PAGE do
		local rowWin = win .. "Row" .. r
		if DoesWindowNameExist(rowWin) then
			SetupScaledLabel(rowWin .. "Name", 222, 19, 0.82)
			SetupScaledLabel(rowWin .. "Tag",  150, 17, 0.76)
			SetupScaledLabel(rowWin .. "Cost", 110, 17, 0.78)
		end
	end

	-- Pooled DetailCard header labels (Title x=46..314, Badge x=320..500, CloseBtn x=508..528)
	local dCard = win .. "DetailCard"
	if DoesWindowNameExist(dCard) then
		SetupScaledLabel(dCard .. "Title", 268, 20, 0.85)
		SetupScaledLabel(dCard .. "Badge", 180, 17, 0.74)
	end

	-- Re-sync text button label scales if UI scale changed
	for _, bCfg in ipairs({
		{ name = win .. "BtnSort", w = 72, h = 20, sc = 0.76, oy = 0 },
		{ name = win .. "BtnPrev", w = 52, h = 22, sc = 0.76, oy = 0 },
		{ name = win .. "BtnNext", w = 52, h = 22, sc = 0.76, oy = 0 },
	}) do
		local lbl = bCfg.name .. "Label"
		if DoesWindowNameExist(lbl) then
			WindowClearAnchors(lbl)
			WindowAddAnchor(lbl, "center", bCfg.name, "center", 0, bCfg.oy)
			WindowSetDimensions(
				lbl,
				math.floor((bCfg.w - 4) / bCfg.sc + 0.5),
				math.floor((bCfg.h - 4) / bCfg.sc + 0.5)
			)
			WindowSetScale(lbl, bCfg.sc * pScale)
		end
	end
end

function CharacterAbilities.Initialize()
	local win = "CharacterAbilities"
	if not DoesWindowNameExist(win) then return end

	if AbilitiesInfo and AbilitiesInfo.EnsureSkillData then
		pcall(AbilitiesInfo.EnsureSkillData)
	end

	CharacterAbilities.ApplyFrameChrome()

	-- Interactive Header & Footer Buttons
	RegisterArtemisButton(win .. "BtnSort", 72, 20, {
		text      = "ID順",
		fontScale = 0.76,
		tooltip   = "SPM一覧の並び順を [標準ID順] ⇔ [消費MPが低い順] で切り替えます",
		onClick   = function()
			CharacterAbilities.SortByMana = not CharacterAbilities.SortByMana
			CharacterAbilities.CurrentPage = 1
			CharacterAbilities.Refresh()
		end,
	})

	RegisterArtemisButton(win .. "BtnPosLock", 22, 20, {
		icon     = IsPosLocked() and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
		iconSize = 16,
		tooltip  = "ウィンドウ位置ロックの ON / OFF を切り替えます",
		onClick  = function()
			local nextLock = not IsPosLocked()
			if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("CharacterAbilities_PosLocked", nextLock)
			end
			SyncPosLockVisual()
		end,
	})

	RegisterArtemisButton(win .. "BtnClose", 22, 20, {
		icon        = "ui_icon_sysmon_close",
		iconSize    = 16,
		bg          = { r = 48, g = 18, b = 22, a = 0.92 },
		border      = { r = 155, g = 58, b = 64, a = 0.95 },
		hoverBg     = { r = 86, g = 26, b = 32, a = 0.98 },
		hoverBorder = { r = 255, g = 105, b = 110, a = 1.0 },
		tooltip     = "特技・種族特性ウィンドウを閉じます (右クリックでも閉じられます)",
		onClick     = function() CharacterAbilities.Close() end,
	})

	RegisterArtemisButton(win .. "BtnPrev", 52, 22, {
		text      = "◀ 前",
		fontScale = 0.76,
		tooltip   = "前のページを表示します (マウスホイール上でも切替可)",
		onClick   = function() CharacterAbilities.ChangePage(-1) end,
	})

	RegisterArtemisButton(win .. "BtnNext", 52, 22, {
		text      = "次 ▶",
		fontScale = 0.76,
		tooltip   = "次のページを表示します (マウスホイール下でも切替可)",
		onClick   = function() CharacterAbilities.ChangePage(1) end,
	})

	if DoesWindowNameExist(win .. "DetailCardCloseBtn") then
		RegisterArtemisButton(win .. "DetailCardCloseBtn", 20, 20, {
			icon        = "ui_icon_sysmon_close",
			iconSize    = 14,
			bg          = { r = 42, g = 18, b = 24, a = 0.92 },
			border      = { r = 140, g = 58, b = 66, a = 0.95 },
			hoverBg     = { r = 82, g = 26, b = 34, a = 0.98 },
			hoverBorder = { r = 255, g = 105, b = 110, a = 1.0 },
			tooltip     = "詳細説明パネルを閉じます (選択中の行を再クリックしても閉じられます)",
			onClick     = function() CharacterAbilities.CloseDetailCard() end,
		})
	end
	if DoesWindowNameExist(win .. "DetailCard") then
		WindowSetShowing(win .. "DetailCard", false)
		if WindowSetHandleInput then
			pcall(WindowSetHandleInput, win .. "DetailCard", true)
		end
	end

	-- Guarantee hit-testing is enabled on all pooled cards & rows (including live sessions before XML reload)
	for i = 1, 2 do
		local card = win .. "ActiveCard" .. i
		if DoesWindowNameExist(card) then
			WindowSetDimensions(card, 264, 80)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, card, true) end
		end
		if DoesWindowNameExist(card .. "Btn") then
			WindowSetDimensions(card .. "Btn", 264, 80)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, card .. "Btn", true) end
		end
	end
	for r = 1, CharacterAbilities.ROWS_PER_PAGE do
		local rowWin = win .. "Row" .. r
		if DoesWindowNameExist(rowWin) then
			WindowSetDimensions(rowWin, 536, 31)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, rowWin, true) end
		end
		if DoesWindowNameExist(rowWin .. "Btn") then
			WindowSetDimensions(rowWin .. "Btn", 536, 31)
			if WindowSetHandleInput then pcall(WindowSetHandleInput, rowWin .. "Btn", true) end
		end
	end

	CharacterAbilities.ApplyLabelMetrics()

	if not CharacterAbilities.Initialized then
		WindowRegisterEventHandler(win, WindowData.PlayerStatus.Event, "CharacterAbilities.UpdateRacialTab")
		if WindowData and WindowData.SkillDynamicData then
			WindowRegisterEventHandler(win, WindowData.SkillDynamicData.Event, "CharacterAbilities.OnSkillUpdated")
		end
		WindowRegisterEventHandler(win, SystemData.Events.ABILITY_DISPLAY_ACTIVE, "CharacterAbilities.ActivateWeaponAbility")
		WindowRegisterEventHandler(win, SystemData.Events.ABILITY_RESET, "CharacterAbilities.ResetWeaponAbility")
		CharacterAbilities.Initialized = true
	end

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[win] = true
	end

	if WindowUtils and WindowUtils.RestoreWindowPosition then
		pcall(WindowUtils.RestoreWindowPosition, win)
	end
	SyncPosLockVisual()

	CharacterAbilities.NeedsRefresh = true
	if WindowGetShowing(win) then
		CharacterAbilities.Refresh()
	end
end

function CharacterAbilities.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
	if DoesWindowNameExist("CharacterAbilities") and WindowUtils and WindowUtils.SaveWindowPosition then
		pcall(WindowUtils.SaveWindowPosition, "CharacterAbilities")
	end
end

function CharacterAbilities.Close()
	if DoesWindowNameExist("CharacterAbilities") then
		if WindowUtils and WindowUtils.SaveWindowPosition then
			pcall(WindowUtils.SaveWindowPosition, "CharacterAbilities")
		end
		WindowSetShowing("CharacterAbilities", false)
	end
end

function CharacterAbilities.Toggle()
	local win = "CharacterAbilities"
	if not DoesWindowNameExist(win) then
		pcall(CreateWindow, win, false)
	end
	if not DoesWindowNameExist(win) then return end
	local nextShow = not WindowGetShowing(win)
	if not nextShow and WindowUtils and WindowUtils.SaveWindowPosition then
		pcall(WindowUtils.SaveWindowPosition, win)
	end
	WindowSetShowing(win, nextShow)
	if nextShow then
		CharacterAbilities.Refresh()
	end
end

function CharacterAbilities.OnShown()
	CharacterAbilities.ApplyLabelMetrics()
	SyncPosLockVisual()
	CharacterAbilities.Refresh()
	SyncPaperdollHeaderButton(true)
end

function CharacterAbilities.OnHidden()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		pcall(ItemProperties.ClearMouseOverItem)
	end
	SyncPaperdollHeaderButton(false)
end

----------------------------------------------------------------
-- Rendering: Header, Active Cards, Tabs, & 10 Pooled Rows
----------------------------------------------------------------
function CharacterAbilities.UpdateLmcHeaderBadge()
	local win = "CharacterAbilities"
	local lbl = win .. "LmcBadge"
	if not DoesWindowNameExist(lbl) then return end

	local cdLeft = (Interface and tonumber(Interface.LastSpecialMoveTime)) or 0
	if cdLeft > 0.04 then
		LabelSetText(lbl, W(string.format("連続使用MP2倍中: 残り %.1f秒", cdLeft)))
		SetTextCol(lbl, 255, 115, 85)
		return
	end

	local itemLmc, skillBonus = 0, 0
	if AbilitiesInfo and AbilitiesInfo.GetLmcBreakdown then
		itemLmc, skillBonus = AbilitiesInfo.GetLmcBreakdown()
	end
	local totalLmc = itemLmc + skillBonus
	if skillBonus > 0 then
		LabelSetText(lbl, W(string.format("マナ軽減 計%d%% (装備%d%%+スキル%d%%)", totalLmc, itemLmc, skillBonus)))
	else
		LabelSetText(lbl, W(string.format("マナ軽減: %d%% (スキルボーナスなし)", itemLmc)))
	end
	SetTextCol(lbl, 125, 210, 255)
end

function CharacterAbilities.OnLmcBadgeMouseOver()
	local win = "CharacterAbilities"
	local lbl = win .. "LmcBadge"
	if not ItemProperties or not ItemProperties.SetActiveItem then return end

	local itemLmc, skillBonus, skillSum = 0, 0, 0
	if AbilitiesInfo and AbilitiesInfo.GetLmcBreakdown then
		itemLmc, skillBonus, skillSum = AbilitiesInfo.GetLmcBreakdown()
	end
	local totalLmc = itemLmc + skillBonus
	local lines = {
		string.format("現在の合計マナ軽減率: -%d%%", totalLmc),
		string.format("・装備のマナコスト軽減: %d%%", itemLmc),
		string.format("・戦闘系スキル合計ボーナス: +%d%% (現在の対象スキル合計: %.1f)", skillBonus, tonumber(skillSum) or 0),
		"",
		"【スキル合計ボーナスとは】",
		"剣術・棍術・槍術・弓術・投擲・盾(受け流し)・武士道・忍術・",
		"毒・隠密・伐採の11スキル合計が 200.0以上で +5%、",
		"300.0以上で +10% の特技マナ軽減ボーナスが加算されます。",
		"※特技発動後 3.0秒以内に連続使用すると基本MPが2倍になります。",
	}
	ItemProperties.SetActiveItem({
		windowName = lbl,
		itemId     = 9901,
		itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
		title      = W("特技 (SPM) の消費マナ軽減内訳"),
		body       = W(table.concat(lines, "<BR>")),
	})
end

function CharacterAbilities.OnLmcBadgeMouseOverEnd()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
end

local function StyleActiveCard(slotIndex, isHovered)
	local win  = "CharacterAbilities"
	local card = win .. "ActiveCard" .. slotIndex
	if not DoesWindowNameExist(card) then return end

	local T       = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local isArmed = (CharacterAbilities.ActiveArmedIndex == slotIndex)
	if isArmed then
		SetRectTint(card .. "Border", 255, 198, 68, 1.0)
		SetRectTint(card .. "BG", isHovered and 88 or 68, isHovered and 34 or 24, 22, 0.97)
		SetRectTint(card .. "IconBorder", 255, 205, 85, 1.0)
		SetRectTint(card .. "IconBG", 32, 16, 16, 0.98)
	elseif isHovered then
		SetRectCol(card .. "Border", T.BtnHoverBorder, 110, 210, 255, 1.0)
		SetRectCol(card .. "BG", T.BtnHoverBG, 26, 40, 62, 0.97)
		SetRectCol(card .. "IconBorder", T.SlotHoverBorder, 110, 205, 255, 0.98)
		SetRectCol(card .. "IconBG", T.SlotBG, 14, 22, 34, 0.98)
	else
		if slotIndex == 1 then
			SetRectCol(card .. "Border", T.BtnPrimaryBorder, 62, 108, 162, 0.95)
		else
			SetRectCol(card .. "Border", T.SlotOccupiedBorder, 68, 92, 138, 0.95)
		end
		SetRectCol(card .. "BG", T.CardBG, 17, 25, 38, 0.95)
		SetRectCol(card .. "IconBorder", T.SlotOccupiedBorder, 58, 86, 122, 0.95)
		SetRectCol(card .. "IconBG", T.SlotBG, 10, 15, 24, 0.98)
	end
end

function CharacterAbilities.RenderActiveCards()
	local win = "CharacterAbilities"
	local curMana = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
	local penaltyActive = (Interface and (tonumber(Interface.LastSpecialMoveTime) or 0) > 0.04)

	for i = 1, 2 do
		local card  = win .. "ActiveCard" .. i
		local btn   = card .. "Btn"
		local rawId = GetEquippedRawId(i)
		if DoesWindowNameExist(card) then
			local abilityId = (rawId > 0) and (rawId + CharacterAbilities.WEAPONABILITY_OFFSET) or 0
			local icon, serverId, tid = 0, 0, 0
			if abilityId > 0 and GetAbilityData then
				icon, serverId, tid = GetAbilityData(abilityId)
			end
			local sq = card .. "SquareIcon"
			if DoesWindowNameExist(sq) then
				if icon and icon ~= 0 then
					local tex, tx, ty = GetIconData(icon)
					DynamicImageSetTextureDimensions(sq, 44, 44)
					WindowSetDimensions(sq, 44, 44)
					DynamicImageSetTexture(sq, tex or "", tx or 0, ty or 0)
					DynamicImageSetTextureScale(sq, 44.0 / 64.0)
					WindowSetTintColor(sq, 255, 255, 255)
					WindowSetAlpha(sq, 1.0)
					WindowSetShowing(sq, true)
				else
					WindowSetShowing(sq, false)
				end
			end

			local isArmed = (CharacterAbilities.ActiveArmedIndex == i)
			if isArmed then
				LabelSetText(card .. "RoleLbl", W("★ 発動待機中 (ARMED)"))
				LabelSetTextColor(card .. "RoleLbl", 255, 222, 85)
			elseif i == 1 then
				LabelSetText(card .. "RoleLbl", W("PRIMARY (第1特技)"))
				SetTextCol(card .. "RoleLbl", 120, 210, 255)
			else
				LabelSetText(card .. "RoleLbl", W("SECONDARY (第2特技)"))
				SetTextCol(card .. "RoleLbl", 168, 192, 255)
			end

			local nameW = (tid and tid ~= 0 and GetStringFromTid(tid))
				or W((AbilitiesInfo and AbilitiesInfo.Data and AbilitiesInfo.Data[rawId] and AbilitiesInfo.Data[rawId].name) or "なし")
			LabelSetText(card .. "Name", nameW)
			if isArmed then
				LabelSetTextColor(card .. "Name", 255, 245, 220)
			else
				SetTextCol(card .. "Name", 242, 247, 255)
			end

			local cost      = (AbilitiesInfo and AbilitiesInfo.GetManaCost and AbilitiesInfo.GetManaCost(rawId)) or 0
			local reqSkill  = (i == 1) and 70 or 90
			local canUse    = (rawId > 0)
			local failBadge = nil
			if rawId > 0 and AbilitiesInfo then
				if AbilitiesInfo.EvaluateRequirements then
					local ok, badge = AbilitiesInfo.EvaluateRequirements(rawId, i)
					canUse    = (ok ~= false)
					failBadge = badge
				elseif AbilitiesInfo.CanUse then
					canUse = (AbilitiesInfo.CanUse(rawId) ~= false)
				end
			end

			if rawId <= 0 then
				LabelSetText(card .. "SubText", W("--"))
				SetTextCol(card .. "SubText", 130, 145, 165)
			elseif not canUse then
				LabelSetText(card .. "SubText", W(string.format("MP:%2d %s", cost, failBadge or string.format("[要スキル%d]", reqSkill))))
				if isArmed then LabelSetTextColor(card .. "SubText", 230, 165, 85) else SetTextCol(card .. "SubText", 230, 165, 85) end
			elseif curMana < cost then
				LabelSetText(card .. "SubText", W(string.format("MP:%2d [MP不足]", cost)))
				if isArmed then LabelSetTextColor(card .. "SubText", 255, 115, 105) else SetTextCol(card .. "SubText", 255, 115, 105) end
			elseif penaltyActive then
				LabelSetText(card .. "SubText", W(string.format("MP:%2d [2倍中・可]", cost)))
				if isArmed then LabelSetTextColor(card .. "SubText", 255, 195, 90) else SetTextCol(card .. "SubText", 255, 195, 90) end
			else
				LabelSetText(card .. "SubText", W(string.format("MP:%2d [発動可]", cost)))
				if isArmed then LabelSetTextColor(card .. "SubText", 95, 232, 152) else SetTextCol(card .. "SubText", 95, 232, 152) end
			end

			WindowSetId(card, abilityId)
			if DoesWindowNameExist(btn) then
				WindowSetId(btn, abilityId)
			end
			local cardMeta = {
				kind       = "weapon_active",
				cardIndex  = i,
				rawId      = rawId,
				abilityId  = abilityId,
				weaponSlot = i,
				icon       = icon,
				canTrigger = (rawId > 0),
			}
			CharacterAbilities.SlotMeta[card] = cardMeta
			CharacterAbilities.SlotMeta[btn]  = cardMeta

			local isCardHovered = (CharacterAbilities.HoveredSlotKey == card or CharacterAbilities.HoveredSlotKey == btn)
			StyleActiveCard(i, isCardHovered)
		end
	end
end

local function StyleTabButtons()
	local win = "CharacterAbilities"
	local T   = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	for i = 1, 5 do
		local tabBtn = win .. "TabButton" .. i
		if DoesWindowNameExist(tabBtn) then
			local selected = (CharacterAbilities.CurrentTab == i)
			if selected then
				SetRectCol(tabBtn .. "Border", T.BtnPrimaryBorder, 88, 190, 255, 0.98)
				SetRectCol(tabBtn .. "BG", T.BtnPrimaryBG, 26, 46, 74, 0.98)
				SetRectTint(tabBtn .. "SelectedBar", 255, 210, 85, 1.0)
				WindowSetShowing(tabBtn .. "SelectedBar", true)
				if DoesWindowNameExist(tabBtn .. "Label") then
					if T.IsLightTheme then
						SetTextCol(tabBtn .. "Label", 255, 215, 85)
					else
						LabelSetTextColor(tabBtn .. "Label", 255, 228, 115)
					end
				end
			else
				SetRectCol(tabBtn .. "Border", T.BtnNormalBorder, 44, 62, 86, 0.92)
				SetRectCol(tabBtn .. "BG", T.BtnNormalBG, 15, 22, 33, 0.92)
				WindowSetShowing(tabBtn .. "SelectedBar", false)
				if DoesWindowNameExist(tabBtn .. "Label") then
					SetTextCol(tabBtn .. "Label", 180, 196, 218)
				end
			end
		end
	end
end

local function BuildFilteredEntries()
	local list = {}
	local tab  = CharacterAbilities.CurrentTab

	if tab == 5 then
		local maxRacial = (GetMaxRacialAbilities and GetMaxRacialAbilities()) or 0
		CharacterAbilities.MaxRacialAbilities = maxRacial
		for i = 1, maxRacial do
			local rId = GetRacialAbilityId(i)
			local abilityId = rId + CharacterAbilities.RACIALABILITY_OFFSET
			local icon, serverId, tid, desctid = GetAbilityData(abilityId)
			table.insert(list, {
				kind      = "racial",
				index     = i,
				rawId     = rId,
				abilityId = abilityId,
				icon      = icon,
				serverId  = tonumber(serverId) or 0,
				tid       = tid,
				desctid   = desctid,
			})
		end
	else
		local priId = GetEquippedRawId(1)
		local secId = GetEquippedRawId(2)

		for rawId = 1, CharacterAbilities.WEAPONABILITY_MAX do
			local match = true
			if tab == 2 then
				match = (MELEE_SPM_SET[rawId] == true)
			elseif tab == 3 then
				match = (RANGED_SPM_SET[rawId] == true)
			elseif tab == 4 then
				match = (BUSHIDO_NINJITSU_SET[rawId] == true)
			end
			if match then
				local abilityId = rawId + CharacterAbilities.WEAPONABILITY_OFFSET
				local icon, serverId, tid, desctid = GetAbilityData(abilityId)
				local baseMp = (AbilitiesInfo and AbilitiesInfo.Data and AbilitiesInfo.Data[rawId] and AbilitiesInfo.Data[rawId].Mana) or 0
				local curMp  = (AbilitiesInfo and AbilitiesInfo.GetManaCost and AbilitiesInfo.GetManaCost(rawId)) or baseMp
				local eqSlot = (rawId == priId and 1) or (rawId == secId and 2) or 0
				table.insert(list, {
					kind       = "spm",
					rawId      = rawId,
					abilityId  = abilityId,
					icon       = icon,
					tid        = tid,
					desctid    = desctid,
					baseMp     = baseMp,
					curMp      = curMp,
					weaponSlot = eqSlot,
				})
			end
		end

		if CharacterAbilities.SortByMana then
			table.sort(list, function(a, b)
				if a.curMp ~= b.curMp then
					return a.curMp < b.curMp
				end
				return a.rawId < b.rawId
			end)
		end
	end

	CharacterAbilities.FilteredList = list
	CharacterAbilities.MaxPages = math.max(1, math.ceil(#list / CharacterAbilities.ROWS_PER_PAGE))
	if CharacterAbilities.CurrentPage > CharacterAbilities.MaxPages then
		CharacterAbilities.CurrentPage = CharacterAbilities.MaxPages
	end
	if CharacterAbilities.CurrentPage < 1 then
		CharacterAbilities.CurrentPage = 1
	end
end

local function StyleListRow(rowIndex, entry, isHovered)
	local win        = "CharacterAbilities"
	local rowWin     = win .. "Row" .. rowIndex
	if not DoesWindowNameExist(rowWin) or not entry then return end

	local T          = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local eqSlot     = entry.weaponSlot or 0
	local isArmed    = (eqSlot > 0 and CharacterAbilities.ActiveArmedIndex == eqSlot)
	local isSelected = (CharacterAbilities.SelectedDetailId ~= 0 and entry.abilityId == CharacterAbilities.SelectedDetailId)

	if isArmed then
		SetRectTint(rowWin .. "Border", 255, 198, 68, 0.98)
		SetRectTint(rowWin .. "BG", isHovered and 84 or 64, 28, 22, 0.96)
		SetRectTint(rowWin .. "IconBorder", 255, 200, 80, 0.98)
	elseif isSelected then
		SetRectTint(rowWin .. "Border", 82, 205, 255, 0.98)
		SetRectTint(rowWin .. "BG", isHovered and 34 or 24, isHovered and 56 or 42, isHovered and 86 or 68, 0.97)
		SetRectTint(rowWin .. "IconBorder", 95, 215, 255, 0.98)
	elseif isHovered then
		SetRectCol(rowWin .. "Border", T.BtnHoverBorder, 95, 190, 250, 0.98)
		SetRectCol(rowWin .. "BG", T.BtnHoverBG, 28, 44, 68, 0.96)
		SetRectCol(rowWin .. "IconBorder", T.SlotHoverBorder, 105, 195, 250, 0.96)
	elseif eqSlot == 1 then
		SetRectCol(rowWin .. "Border", T.BtnPrimaryBorder, 68, 138, 205, 0.92)
		SetRectCol(rowWin .. "BG", T.SlotOccupiedBG, 20, 34, 54, 0.94)
		SetRectCol(rowWin .. "IconBorder", T.BtnPrimaryBorder, 78, 150, 220, 0.95)
	elseif eqSlot == 2 then
		SetRectCol(rowWin .. "Border", T.SlotOccupiedBorder, 74, 118, 185, 0.90)
		SetRectCol(rowWin .. "BG", T.SlotOccupiedBG, 19, 30, 48, 0.94)
		SetRectCol(rowWin .. "IconBorder", T.SlotOccupiedBorder, 78, 128, 195, 0.95)
	else
		local even = (rowIndex % 2 == 0)
		SetRectCol(rowWin .. "Border", T.CardBorder, 34, 48, 68, 0.85)
		SetRectCol(rowWin .. "BG", even and T.RowOddBG or T.RowEvenBG, even and 17 or 14, even and 24 or 19, even and 36 or 29, 0.92)
		SetRectCol(rowWin .. "IconBorder", T.SlotEmptyBorder, 48, 66, 92, 0.90)
	end
	SetRectTint(rowWin .. "IconBG", 10, 14, 22, 0.96)
end

local function PositionFooterAndWindow(win, footerY)
	local fy = math.max(505, math.floor(tonumber(footerY) or 505))
	local anchors = {
		{ name = win .. "FooterLine", x = 10,  y = fy },
		{ name = win .. "HintLbl",    x = 12,  y = fy + 8 },
		{ name = win .. "BtnPrev",    x = 374, y = fy + 6 },
		{ name = win .. "PageLbl",    x = 428, y = fy + 8 },
		{ name = win .. "BtnNext",    x = 494, y = fy + 6 },
	}
	for _, a in ipairs(anchors) do
		if DoesWindowNameExist(a.name) then
			WindowClearAnchors(a.name)
			WindowAddAnchor(a.name, "topleft", win, "topleft", a.x, a.y)
		end
	end
	WindowSetDimensions(win, 556, fy + 37)
end

function CharacterAbilities.CloseDetailCard()
	if CharacterAbilities.SelectedDetailId ~= 0 then
		CharacterAbilities.SelectedDetailId = 0
		CharacterAbilities.Refresh()
	end
end

function CharacterAbilities.RenderDetailCard(visibleRows)
	local win   = "CharacterAbilities"
	local dCard = win .. "DetailCard"
	if not DoesWindowNameExist(win) or not DoesWindowNameExist(dCard) then
		return
	end

	local id = tonumber(CharacterAbilities.SelectedDetailId) or 0
	if id <= 0 or not GetAbilityData then
		WindowSetShowing(dCard, false)
		PositionFooterAndWindow(win, 505)
		return
	end

	local icon, serverId, tid, desctid, weapons = GetAbilityData(id)
	if (not tid or tid == 0) and (not desctid or desctid == 0) then
		CharacterAbilities.SelectedDetailId = 0
		WindowSetShowing(dCard, false)
		PositionFooterAndWindow(win, 505)
		return
	end

	-- Icon
	local sq = dCard .. "SquareIcon"
	if DoesWindowNameExist(sq) and icon and icon ~= 0 then
		local tex, tx, ty = GetIconData(icon)
		DynamicImageSetTextureDimensions(sq, 26, 26)
		WindowSetDimensions(sq, 26, 26)
		DynamicImageSetTexture(sq, tex or "", tx or 0, ty or 0)
		DynamicImageSetTextureScale(sq, 26.0 / 64.0)
		WindowSetTintColor(sq, 255, 255, 255)
		WindowSetAlpha(sq, 0.98)
		WindowSetShowing(sq, true)
	elseif DoesWindowNameExist(sq) then
		WindowSetShowing(sq, false)
	end

	-- Title & Category Badge
	local titleW = (tid and tid ~= 0 and GetStringFromTid(tid)) or W("Ability #" .. tostring(id))
	local badgeStr = ""
	local extraLines = {}

	if id > CharacterAbilities.RACIALABILITY_OFFSET and id < CharacterAbilities.RACIALABILITY_OFFSET + 1000 then
		local guide = RACIAL_PROPERTY_GUIDE[id]
		local raceName = (guide and guide.race) or "種族"
		local kindName = (serverId and serverId ~= 0) and "発動特性 (Active)" or "常時特性 (Passive)"
		badgeStr = raceName .. " / " .. kindName
		if guide then
			table.insert(extraLines, "◆ 具体的な効果: " .. guide.effect)
			table.insert(extraLines, "◆ プロパティ反映: " .. guide.propNote)
		elseif serverId and serverId ~= 0 then
			table.insert(extraLines, "◆ 操作: 行クリックで発動 / ドラッグでホットバーへ登録できます。")
		else
			table.insert(extraLines, "◆ プロパティ反映: 常時パッシブ特性として自動的に適用されます。")
		end
	elseif id > CharacterAbilities.WEAPONABILITY_OFFSET and id < CharacterAbilities.WEAPONABILITY_OFFSET + 1000 then
		local rawId  = id - CharacterAbilities.WEAPONABILITY_OFFSET
		badgeStr = string.format("武器特技 SPM #%02d", rawId)
		local baseMp = (AbilitiesInfo and AbilitiesInfo.Data and AbilitiesInfo.Data[rawId] and AbilitiesInfo.Data[rawId].Mana) or 0
		local curMp  = (AbilitiesInfo and AbilitiesInfo.GetManaCost and AbilitiesInfo.GetManaCost(rawId)) or baseMp
		local itemLmc, skillBonus = 0, 0
		if AbilitiesInfo and AbilitiesInfo.GetLmcBreakdown then
			itemLmc, skillBonus = AbilitiesInfo.GetLmcBreakdown()
		end
		local reqTxt = "武器 & 戦術 70.0 (第1) / 90.0 (第2)"
		if AbilitiesInfo then
			local extraReq = AbilitiesInfo.GetExtraReqInfo and AbilitiesInfo.GetExtraReqInfo(rawId)
			if extraReq and extraReq.desc then
				reqTxt = reqTxt .. " + " .. extraReq.desc
			elseif AbilitiesInfo.RequiresBushido and AbilitiesInfo.RequiresBushido(rawId) then
				reqTxt = reqTxt .. " + 武士道 50.0"
			elseif AbilitiesInfo.RequiresNinjitsu and AbilitiesInfo.RequiresNinjitsu(rawId) then
				reqTxt = reqTxt .. " + 忍術 50.0"
			elseif AbilitiesInfo.RequiresBushidoOrNinjitsu and AbilitiesInfo.RequiresBushidoOrNinjitsu(rawId) then
				reqTxt = reqTxt .. " + 武士道または忍術 50.0"
			end
		end
		local totalLmc = itemLmc + skillBonus
		local lmcDetail = (skillBonus > 0)
			and string.format("マナ軽減 計%d%% [装備%d%%+スキル%d%%]", totalLmc, itemLmc, skillBonus)
			or string.format("マナ軽減 %d%%", itemLmc)
		table.insert(extraLines, string.format("◆ 消費MP: %d MP (基本 %d MP / %s)\n◆ 条件: %s", curMp, baseMp, lmcDetail, reqTxt))
		local compactWpn = FormatWeaponsCompact(weapons)
		if compactWpn ~= "" then
			table.insert(extraLines, "◆ 対応武器: " .. compactWpn)
		end
	end

	LabelSetText(dCard .. "Title", titleW)
	SetTextCol(dCard .. "Title", 255, 220, 100)
	LabelSetText(dCard .. "Badge", W(badgeStr))
	SetTextCol(dCard .. "Badge", 125, 215, 255)

	-- Official Cliloc Description
	local descW = CleanTidWString(desctid)
	if descW == L"" then
		descW = W("詳細説明データはありません。")
	end
	local descScreenH = SetMeasuredWrappedLabel(dCard .. "Desc", dCard, 12, 44, 512, 0.78, descW)
	SetTextCol(dCard .. "Desc", 232, 240, 252)

	-- Property / Supplement Box
	local extraTopY   = 44 + descScreenH + 6
	local extraW      = W(table.concat(extraLines, "\n"))
	local extraScreenH = SetMeasuredWrappedLabel(dCard .. "Extra", dCard, 18, extraTopY + 5, 500, 0.75, extraW)
	SetTextCol(dCard .. "Extra", 155, 228, 192)

	local extraBoxH = extraScreenH + 10
	if DoesWindowNameExist(dCard .. "ExtraBG") then
		WindowClearAnchors(dCard .. "ExtraBG")
		WindowAddAnchor(dCard .. "ExtraBG", "topleft", dCard, "topleft", 12, extraTopY)
		WindowSetDimensions(dCard .. "ExtraBG", 512, extraBoxH)
	end

	local cardH   = extraTopY + extraBoxH + 8
	local rowsCnt = math.max(1, tonumber(visibleRows) or 1)
	local detailY = 172 + (rowsCnt * 33) + 4

	WindowClearAnchors(dCard)
	WindowAddAnchor(dCard, "topleft", win, "topleft", 10, detailY)
	WindowSetDimensions(dCard, 536, cardH)
	WindowSetShowing(dCard, true)

	local footerY = math.max(505, detailY + cardH + 6)
	PositionFooterAndWindow(win, footerY)
end

function CharacterAbilities.RenderRows()
	local win     = "CharacterAbilities"
	local tab     = CharacterAbilities.CurrentTab
	local curMana = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0

	if tab == 5 then
		LabelSetText(win .. "ColHdrLeft",  W("種族特性名"))
		LabelSetText(win .. "ColHdrMid",   W("種別"))
		LabelSetText(win .. "ColHdrRight", W("操作 / 解説"))
		WindowSetShowing(win .. "BtnSort", false)
		if DoesWindowNameExist(win .. "HintLbl") then
			LabelSetText(win .. "HintLbl", W("左クリック:詳細説明を表示 (再クリックで閉じる) / 右クリック:メニュー"))
		end
	else
		LabelSetText(win .. "ColHdrLeft",  W("No. / 特技名"))
		LabelSetText(win .. "ColHdrMid",   W("状態 / 追加条件"))
		LabelSetText(win .. "ColHdrRight", W("消費MP (基本)"))
		WindowSetShowing(win .. "BtnSort", true)
		if DoesWindowNameExist(win .. "BtnSortLabel") then
			LabelSetText(win .. "BtnSortLabel", W(CharacterAbilities.SortByMana and "低MP順" or "ID順"))
			SetTextCol(win .. "BtnSortLabel", 235, 242, 255)
		end
		if DoesWindowNameExist(win .. "HintLbl") then
			LabelSetText(win .. "HintLbl", W("左クリック:発動 (未装備行は詳細表示) / ドラッグ:Bar / Ctrl+左:単発枠"))
		end
	end

	local startIdx    = ((CharacterAbilities.CurrentPage - 1) * CharacterAbilities.ROWS_PER_PAGE) + 1
	local list        = CharacterAbilities.FilteredList
	local visibleRows = 0

	for r = 1, CharacterAbilities.ROWS_PER_PAGE do
		local rowWin = win .. "Row" .. r
		local btn    = rowWin .. "Btn"
		local entry  = list[startIdx + r - 1]

		if DoesWindowNameExist(rowWin) then
			if entry then
				visibleRows = visibleRows + 1
				WindowSetShowing(rowWin, true)
				local sq = rowWin .. "SquareIcon"
				if DoesWindowNameExist(sq) and entry.icon and entry.icon ~= 0 then
					local tex, tx, ty = GetIconData(entry.icon)
					DynamicImageSetTextureDimensions(sq, 25, 25)
					WindowSetDimensions(sq, 25, 25)
					DynamicImageSetTexture(sq, tex or "", tx or 0, ty or 0)
					DynamicImageSetTextureScale(sq, 25.0 / 64.0)
					WindowSetTintColor(sq, 255, 255, 255)
					WindowSetAlpha(sq, 0.96)
					WindowSetShowing(sq, true)
				elseif DoesWindowNameExist(sq) then
					WindowSetShowing(sq, false)
				end

				local isSelected = (CharacterAbilities.SelectedDetailId ~= 0 and entry.abilityId == CharacterAbilities.SelectedDetailId)

				if entry.kind == "racial" then
					local rName = (entry.tid and entry.tid ~= 0 and GetStringFromTid(entry.tid)) or W("Racial " .. tostring(entry.index))
					LabelSetText(rowWin .. "Name", rName)
					if entry.serverId ~= 0 then
						SetTextCol(rowWin .. "Name", isSelected and 255 or 240, isSelected and 236 or 246, isSelected and 150 or 255)
						LabelSetText(rowWin .. "Tag", W("発動特性 (Active)"))
						SetTextCol(rowWin .. "Tag", 95, 230, 150)
						LabelSetText(rowWin .. "Cost", W(isSelected and "▼ [発動/Bar]" or "[発動/Bar可]"))
						SetTextCol(rowWin .. "Cost", 120, 215, 255)
					else
						SetTextCol(rowWin .. "Name", isSelected and 255 or 222, isSelected and 236 or 232, isSelected and 150 or 246)
						LabelSetText(rowWin .. "Tag", W("常時特性 (Passive)"))
						SetTextCol(rowWin .. "Tag", 150, 175, 205)
						if isSelected then
							LabelSetText(rowWin .. "Cost", W("▼ 解説表示中"))
							SetTextCol(rowWin .. "Cost", 110, 220, 255)
						else
							LabelSetText(rowWin .. "Cost", W("自動 [詳細]"))
							SetTextCol(rowWin .. "Cost", 145, 188, 228)
						end
					end

					WindowSetId(rowWin, entry.abilityId)
					if DoesWindowNameExist(btn) then
						WindowSetId(btn, entry.abilityId)
					end
					local rowMeta = {
						kind       = "racial",
						rowIndex   = r,
						entry      = entry,
						abilityId  = entry.abilityId,
						serverId   = entry.serverId,
						icon       = entry.icon,
						canTrigger = (entry.serverId ~= 0),
					}
					CharacterAbilities.SlotMeta[rowWin] = rowMeta
					CharacterAbilities.SlotMeta[btn]    = rowMeta
				else
					local spmName = (entry.tid and entry.tid ~= 0 and GetStringFromTid(entry.tid))
						or W((AbilitiesInfo and AbilitiesInfo.Data and AbilitiesInfo.Data[entry.rawId] and AbilitiesInfo.Data[entry.rawId].name) or "")
					local numPrefix = W(string.format("%02d. ", entry.rawId))
					LabelSetText(rowWin .. "Name", numPrefix .. spmName)

					local isArmedRow = (entry.weaponSlot > 0 and CharacterAbilities.ActiveArmedIndex == entry.weaponSlot)
					if isArmedRow then
						LabelSetTextColor(rowWin .. "Name", 255, 238, 165)
					elseif isSelected then
						SetTextCol(rowWin .. "Name", 255, 236, 150)
					elseif entry.weaponSlot == 1 then
						SetTextCol(rowWin .. "Name", 255, 232, 130)
					elseif entry.weaponSlot == 2 then
						SetTextCol(rowWin .. "Name", 165, 225, 255)
					else
						SetTextCol(rowWin .. "Name", 226, 235, 248)
					end

					-- Build requirement / equipped tag
					local tagParts    = {}
					local extraUnmet  = false
					if entry.weaponSlot == 1 then
						table.insert(tagParts, "[装備:P]")
					elseif entry.weaponSlot == 2 then
						table.insert(tagParts, "[装備:S]")
					end
					if AbilitiesInfo then
						local extraReq = AbilitiesInfo.GetExtraReqInfo and AbilitiesInfo.GetExtraReqInfo(entry.rawId)
						if extraReq and extraReq.shortTag then
							table.insert(tagParts, extraReq.shortTag)
							if AbilitiesInfo.IsExtraSkillMet and not AbilitiesInfo.IsExtraSkillMet(entry.rawId) then
								extraUnmet = true
							end
						elseif AbilitiesInfo.RequiresBushido and AbilitiesInfo.RequiresBushido(entry.rawId) then
							table.insert(tagParts, "武士50")
						elseif AbilitiesInfo.RequiresNinjitsu and AbilitiesInfo.RequiresNinjitsu(entry.rawId) then
							table.insert(tagParts, "忍術50")
						elseif AbilitiesInfo.RequiresBushidoOrNinjitsu and AbilitiesInfo.RequiresBushidoOrNinjitsu(entry.rawId) then
							table.insert(tagParts, "武/忍50")
						end
					end
					if isSelected and #tagParts == 0 then
						table.insert(tagParts, "▼ 解説中")
					end
					local tagStr = (#tagParts > 0) and table.concat(tagParts, " ") or "-"
					LabelSetText(rowWin .. "Tag", W(tagStr))
					if isArmedRow then
						LabelSetTextColor(rowWin .. "Tag", 255, 220, 95)
					elseif extraUnmet then
						SetTextCol(rowWin .. "Tag", 240, 168, 88)
					elseif isSelected and entry.weaponSlot == 0 then
						SetTextCol(rowWin .. "Tag", 110, 220, 255)
					elseif entry.weaponSlot == 1 then
						SetTextCol(rowWin .. "Tag", 255, 215, 95)
					elseif entry.weaponSlot == 2 then
						SetTextCol(rowWin .. "Tag", 125, 210, 255)
					elseif #tagParts > 0 then
						SetTextCol(rowWin .. "Tag", 220, 180, 115)
					else
						SetTextCol(rowWin .. "Tag", 110, 130, 155)
					end

					LabelSetText(rowWin .. "Cost", W(string.format("%2d MP (%2d)", entry.curMp, entry.baseMp)))
					if isArmedRow then
						LabelSetTextColor(rowWin .. "Cost", 255, 225, 110)
					elseif curMana >= entry.curMp then
						SetTextCol(rowWin .. "Cost", 115, 225, 255)
					else
						SetTextCol(rowWin .. "Cost", 235, 120, 110)
					end

					WindowSetId(rowWin, entry.abilityId)
					if DoesWindowNameExist(btn) then
						WindowSetId(btn, entry.abilityId)
					end
					local rowMeta = {
						kind       = "spm_row",
						rowIndex   = r,
						entry      = entry,
						rawId      = entry.rawId,
						abilityId  = entry.abilityId,
						weaponSlot = entry.weaponSlot,
						icon       = entry.icon,
						canTrigger = (entry.weaponSlot == 1 or entry.weaponSlot == 2),
					}
					CharacterAbilities.SlotMeta[rowWin] = rowMeta
					CharacterAbilities.SlotMeta[btn]    = rowMeta
				end

				local isRowHovered = (CharacterAbilities.HoveredSlotKey == rowWin or CharacterAbilities.HoveredSlotKey == btn)
				StyleListRow(r, entry, isRowHovered)
			else
				WindowSetShowing(rowWin, false)
				CharacterAbilities.SlotMeta[rowWin] = nil
				CharacterAbilities.SlotMeta[btn]    = nil
			end
		end
	end

	CharacterAbilities.LastVisibleRows = visibleRows
	CharacterAbilities.RenderDetailCard(visibleRows)

	-- Footer pagination controls
	if DoesWindowNameExist(win .. "PageLbl") then
		LabelSetText(win .. "PageLbl", W(string.format("%d / %d", CharacterAbilities.CurrentPage, CharacterAbilities.MaxPages)))
	end
	local showPager = (CharacterAbilities.MaxPages > 1)
	if DoesWindowNameExist(win .. "BtnPrev") then
		WindowSetShowing(win .. "BtnPrev", showPager)
		WindowSetAlpha(win .. "BtnPrev", (CharacterAbilities.CurrentPage > 1) and 1.0 or 0.40)
	end
	if DoesWindowNameExist(win .. "BtnNext") then
		WindowSetShowing(win .. "BtnNext", showPager)
		WindowSetAlpha(win .. "BtnNext", (CharacterAbilities.CurrentPage < CharacterAbilities.MaxPages) and 1.0 or 0.40)
	end
end

function CharacterAbilities.Refresh()
	local win = "CharacterAbilities"
	if not DoesWindowNameExist(win) then return end
	if not WindowGetShowing(win) then
		CharacterAbilities.NeedsRefresh = true
		return
	end
	-- [BUG-631] Self-heal stale weapon ability cache on open/refresh if live C++ weapon abilities drifted
	if not CharacterAbilities._SyncingWeaponAbilities
		and GetWeaponAbilityId and EquipmentData and EquipmentData.CurrentWeaponAbilities
		and EquipmentData.UpdateWeaponAbilities
	then
		local ok1, l1 = pcall(GetWeaponAbilityId, 1)
		local ok2, l2 = pcall(GetWeaponAbilityId, 2)
		local n1 = ok1 and tonumber(l1) or nil
		local n2 = ok2 and tonumber(l2) or nil
		if (n1 ~= nil and n1 ~= EquipmentData.CurrentWeaponAbilities[1])
			or (n2 ~= nil and n2 ~= EquipmentData.CurrentWeaponAbilities[2])
		then
			CharacterAbilities._SyncingWeaponAbilities = true
			pcall(EquipmentData.UpdateWeaponAbilities, true, true)
			CharacterAbilities._SyncingWeaponAbilities = false
		end
	end
	CharacterAbilities.NeedsRefresh = false
	CharacterAbilities.UpdateLmcHeaderBadge()
	CharacterAbilities.RenderActiveCards()
	StyleTabButtons()
	BuildFilteredEntries()
	CharacterAbilities.RenderRows()
end

----------------------------------------------------------------
-- Tab, Pagination, & Event Callbacks
----------------------------------------------------------------
function CharacterAbilities.ToggleTab()
	local activeName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local tabId = activeName and WindowGetId(activeName) or 1
	if tabId >= 1 and tabId <= 5 and tabId ~= CharacterAbilities.CurrentTab then
		CharacterAbilities.CurrentTab       = tabId
		CharacterAbilities.CurrentPage      = 1
		CharacterAbilities.SelectedDetailId = 0
		CharacterAbilities.Refresh()
	end
end

function CharacterAbilities.UnselectAllTabs()
	-- Kept for external compatibility
end

function CharacterAbilities.SelectTab(_, tabNum)
	local t = tonumber(tabNum) or 1
	if t >= 1 and t <= 5 then
		if t ~= CharacterAbilities.CurrentTab then
			CharacterAbilities.SelectedDetailId = 0
		end
		CharacterAbilities.CurrentTab  = t
		CharacterAbilities.CurrentPage = 1
		CharacterAbilities.Refresh()
	end
end

function CharacterAbilities.OnTabMouseOver()
	local activeName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not activeName then return end
	local tabId = WindowGetId(activeName)
	local tInfo = CharacterAbilities.TABS[tabId]
	if tabId ~= CharacterAbilities.CurrentTab then
		SetRectTint(activeName .. "Border", 95, 175, 235, 0.96)
		SetRectTint(activeName .. "BG", 24, 38, 58, 0.96)
	end
	if tInfo and ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = activeName,
			itemId     = tabId,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			title      = W(tInfo.label),
			body       = W(tInfo.tip),
		})
	end
end

function CharacterAbilities.OnTabMouseOverEnd()
	StyleTabButtons()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
end

function CharacterAbilities.ChangePage(delta)
	local nextPage = CharacterAbilities.CurrentPage + (tonumber(delta) or 0)
	if nextPage < 1 then nextPage = 1 end
	if nextPage > CharacterAbilities.MaxPages then nextPage = CharacterAbilities.MaxPages end
	if nextPage ~= CharacterAbilities.CurrentPage then
		CharacterAbilities.CurrentPage = nextPage
		CharacterAbilities.RenderRows()
	end
end

function CharacterAbilities.OnMouseWheel(x, y, delta)
	if (tonumber(delta) or 0) > 0 then
		CharacterAbilities.ChangePage(-1)
	elseif (tonumber(delta) or 0) < 0 then
		CharacterAbilities.ChangePage(1)
	end
end

function CharacterAbilities.InitWeaponTab()
	CharacterAbilities.Refresh()
end

function CharacterAbilities.ShutdownWeaponTab()
end

function CharacterAbilities.InitRacialTab()
	CharacterAbilities.Refresh()
end

function CharacterAbilities.ShutdownRacialTab()
end

function CharacterAbilities.UpdateWeaponAbilities()
	if CharacterAbilities.ActiveArmedIndex ~= 0 then
		CharacterAbilities.ActiveArmedIndex = 0
		CharacterAbilities.ManaBefore       = 0
		if Interface then
			Interface.LastSpecialMove = 0
		end
	end
	CharacterAbilities.Refresh()
end

function CharacterAbilities.UpdateRacialTab()
	-- Also refreshes live Mana / LMC readiness when PlayerStatus updates while open
	CharacterAbilities.Refresh()
end

function CharacterAbilities.OnSkillUpdated()
	CharacterAbilities.Refresh()
end

function CharacterAbilities.OnCooldownTick(remainingSec)
	local tenth = math.ceil((tonumber(remainingSec) or 0) * 10)
	if tenth == CharacterAbilities.LastCooldownTenth then
		return
	end
	CharacterAbilities.LastCooldownTenth = tenth
	if DoesWindowNameExist("CharacterAbilities") and WindowGetShowing("CharacterAbilities") then
		if tenth <= 0 then
			CharacterAbilities.Refresh()
		else
			CharacterAbilities.UpdateLmcHeaderBadge()
		end
	end
end

function CharacterAbilities.ActivateWeaponAbility()
	if not GameData or not GameData.Abilities then return end
	local abilityId = GameData.Abilities.ActiveAbility
	local actType   = GameData.Abilities.ActiveAbilityType

	if actType == SystemData.UserAction.TYPE_WEAPON_ABILITY then
		local abilityIndex = 0
		if abilityId == GetEquippedRawId(1) then
			abilityIndex = 1
		elseif abilityId == GetEquippedRawId(2) then
			abilityIndex = 2
		end

		if GameData.UseRequests then
			GameData.UseRequests.UseSpecialMove = abilityId
		end
		if Interface and Interface.SpecialMoveUseRequest then
			pcall(Interface.SpecialMoveUseRequest)
		elseif Interface then
			Interface.LastSpecialMove = abilityId
		end
		CharacterAbilities.ManaBefore       = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.CurrentMana)) or 0
		CharacterAbilities.ActiveArmedIndex = abilityIndex
		CharacterAbilities.Refresh()
	end
end

function CharacterAbilities.ResetWeaponAbility()
	local wasArmed   = (tonumber(CharacterAbilities.ActiveArmedIndex) or 0) > 0
	local lastMove   = Interface and tonumber(Interface.LastSpecialMove) or 0
	local manaBefore = tonumber(CharacterAbilities.ManaBefore) or 0

	CharacterAbilities.ActiveArmedIndex = 0
	CharacterAbilities.ManaBefore       = 0
	if Interface then
		Interface.LastSpecialMove = 0
	end

	if wasArmed and lastMove > 0 and manaBefore > 0 and AbilitiesInfo and AbilitiesInfo.GetManaCost and WindowData and WindowData.PlayerStatus then
		local now           = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		local lastSpellTime = (OverheadText and OverheadText.LastRequestedSpell and tonumber(OverheadText.LastRequestedSpell.time)) or -999
		local playerId      = tonumber(WindowData.PlayerStatus.PlayerId) or 0
		local isCastingSpell = (playerId > 0 and OverheadText and OverheadText.ActiveCasts and OverheadText.ActiveCasts[playerId] ~= nil)
			or ((now - lastSpellTime) >= 0 and (now - lastSpellTime) <= 2.5)
		local feState = Artemis and Artemis.FieldEffect and Artemis.FieldEffect.State
		local recentTeleport = feState and (
			((feState.clock or 0) < (feState.moveLockUntilTime or -999))
			or (((feState.clock or 0) - (feState.lastTeleportTime or -999)) <= 2.5)
			or (((feState.clock or 0) - (feState.lastSpellRequestTime or -999)) <= 2.5)
		)

		if not isCastingSpell and not recentTeleport then
			local lmcMana = AbilitiesInfo.GetManaCost(lastMove) or 0
			local curMana = tonumber(WindowData.PlayerStatus.CurrentMana) or 0
			if (manaBefore - curMana) >= math.max(1, lmcMana - 2) then
				if Interface.OnSpecialMoveUsedSuccessfully then
					pcall(Interface.OnSpecialMoveUsedSuccessfully, lastMove)
				end
				Interface.LastSpecialMoveTime = 3.0
				CharacterAbilities.LastCooldownTenth = -1
			end
		end
	end
	CharacterAbilities.Refresh()
end

----------------------------------------------------------------
-- Slot Click, Drag, Single-Slot Spawn, Context Menu, & Tooltips
----------------------------------------------------------------
local function SpawnSingleSlotAbilityBar(actionType, actionId, iconAbilityId)
	if not HotbarSystem or not HotbarSystem.SpawnNewHotbar or not HotbarSystem.SetActionOnHotbar then
		return
	end
	local nextId = HotbarSystem.GetNextHotbarId and HotbarSystem.GetNextHotbarId() or nil
	if nextId and Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Hotbar" .. tostring(nextId) .. "_IsBlockbar", true)
	end
	local barId = HotbarSystem.SpawnNewHotbar(nil, 1)
	if not barId then return end
	HotbarSystem.SetActionOnHotbar(actionType, actionId, iconAbilityId, barId, 1)

	local barName = "Hotbar" .. tostring(barId)
	if DoesWindowNameExist(barName) and SystemData and SystemData.MousePosition then
		local scaleFactor = 1.0 / ((InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0)
		local btnSize = (Hotbar and tonumber(Hotbar.BUTTON_SIZE)) or 50
		local mx = (tonumber(SystemData.MousePosition.x) or 200) - 24
		local my = (tonumber(SystemData.MousePosition.y) or 200) - 24
		local maxW = (SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
		local maxH = (SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
		if mx + (btnSize / scaleFactor) > maxW then mx = maxW - (btnSize / scaleFactor) end
		if my + (btnSize / scaleFactor) > maxH then my = maxH - (btnSize / scaleFactor) end
		WindowClearAnchors(barName)
		WindowAddAnchor(barName, "topleft", "Root", "topleft", math.max(0, mx) * scaleFactor, math.max(0, my) * scaleFactor)
		if Hotbar and Hotbar.SaveHotbarPosition then
			pcall(Hotbar.SaveHotbarPosition, barName)
		end
	end
end

function CharacterAbilities.ItemLButtonDown(flags)
	local btnName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local meta    = btnName and CharacterAbilities.SlotMeta[btnName] or nil
	if DoesWindowNameExist("CharacterAbilities") then
		WindowSetMoving("CharacterAbilities", false)
	end
	if flags == SystemData.ButtonFlags.CONTROL then
		return
	end

	if meta then
		if (meta.kind == "weapon_active" or meta.kind == "spm_row") and (meta.weaponSlot == 1 or meta.weaponSlot == 2) and meta.abilityId > 0 then
			DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_WEAPON_ABILITY, meta.weaponSlot, meta.abilityId)
		elseif meta.kind == "racial" and meta.serverId and meta.serverId ~= 0 then
			DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_RACIAL_ABILITY, meta.serverId, meta.abilityId)
		end
		return
	end

	-- Fallback by ID if called externally
	local iconId = btnName and WindowGetId(btnName) or 0
	if iconId > CharacterAbilities.WEAPONABILITY_OFFSET and iconId < CharacterAbilities.WEAPONABILITY_OFFSET + 1000 then
		for i = 1, 2 do
			if (GetEquippedRawId(i) + CharacterAbilities.WEAPONABILITY_OFFSET) == iconId then
				DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_WEAPON_ABILITY, i, iconId)
				break
			end
		end
	elseif iconId > CharacterAbilities.RACIALABILITY_OFFSET and iconId < CharacterAbilities.RACIALABILITY_OFFSET + 1000 then
		local _, serverId = GetAbilityData(iconId)
		if serverId and serverId ~= 0 then
			DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_RACIAL_ABILITY, serverId, iconId)
		end
	end
end

function CharacterAbilities.ItemLButtonUp(flags)
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return
	end
	local btnName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local meta    = btnName and CharacterAbilities.SlotMeta[btnName] or nil

	if meta then
		if meta.kind == "weapon_active" then
			if (meta.weaponSlot == 1 or meta.weaponSlot == 2) and meta.abilityId > 0 then
				if flags == SystemData.ButtonFlags.CONTROL then
					SpawnSingleSlotAbilityBar(SystemData.UserAction.TYPE_WEAPON_ABILITY, meta.weaponSlot, meta.abilityId)
				else
					UserActionUseWeaponAbility(meta.weaponSlot)
				end
			end
		elseif meta.kind == "spm_row" then
			if (meta.weaponSlot == 1 or meta.weaponSlot == 2) and meta.abilityId > 0 then
				if flags == SystemData.ButtonFlags.CONTROL then
					SpawnSingleSlotAbilityBar(SystemData.UserAction.TYPE_WEAPON_ABILITY, meta.weaponSlot, meta.abilityId)
				else
					UserActionUseWeaponAbility(meta.weaponSlot)
					if CharacterAbilities.SelectedDetailId ~= 0 and CharacterAbilities.SelectedDetailId ~= meta.abilityId then
						CharacterAbilities.SelectedDetailId = meta.abilityId
						CharacterAbilities.Refresh()
					end
				end
			elseif meta.abilityId and meta.abilityId > 0 then
				if CharacterAbilities.SelectedDetailId == meta.abilityId then
					CharacterAbilities.SelectedDetailId = 0
				else
					CharacterAbilities.SelectedDetailId = meta.abilityId
				end
				CharacterAbilities.Refresh()
			end
		elseif meta.kind == "racial" then
			if meta.serverId and meta.serverId ~= 0 then
				if flags == SystemData.ButtonFlags.CONTROL then
					SpawnSingleSlotAbilityBar(SystemData.UserAction.TYPE_RACIAL_ABILITY, meta.serverId, meta.abilityId)
				else
					UserActionUseRacialAbility(meta.serverId)
					CharacterAbilities.SelectedDetailId = meta.abilityId
					CharacterAbilities.Refresh()
				end
			elseif meta.abilityId and meta.abilityId > 0 then
				if CharacterAbilities.SelectedDetailId == meta.abilityId then
					CharacterAbilities.SelectedDetailId = 0
				else
					CharacterAbilities.SelectedDetailId = meta.abilityId
				end
				CharacterAbilities.Refresh()
			end
		end
		return
	end

	-- Fallback by ID
	local iconId = btnName and WindowGetId(btnName) or 0
	if iconId > CharacterAbilities.WEAPONABILITY_OFFSET and iconId < CharacterAbilities.WEAPONABILITY_OFFSET + 1000 then
		for i = 1, 2 do
			if (GetEquippedRawId(i) + CharacterAbilities.WEAPONABILITY_OFFSET) == iconId then
				UserActionUseWeaponAbility(i)
				break
			end
		end
	elseif iconId > CharacterAbilities.RACIALABILITY_OFFSET and iconId < CharacterAbilities.RACIALABILITY_OFFSET + 1000 then
		local _, serverId = GetAbilityData(iconId)
		if serverId and serverId ~= 0 then
			UserActionUseRacialAbility(serverId)
		end
	end
end

function CharacterAbilities.ItemRButtonUp()
	local btnName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local meta    = btnName and CharacterAbilities.SlotMeta[btnName] or nil

	if meta and meta.abilityId and meta.abilityId > 0 and ContextMenu then
		ContextMenu.CleanUp()
		local isShowingThis = (CharacterAbilities.SelectedDetailId == meta.abilityId)
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(isShowingThis and "詳細説明パネルを閉じる" or "詳細説明を表示"),
			0,
			"toggle_detail",
			meta,
			false
		)
		if meta.weaponSlot == 1 or meta.weaponSlot == 2 then
			local slotTitle = (meta.weaponSlot == 1) and "プライマリ特技を発動" or "セカンダリ特技を発動"
			ContextMenu.CreateLuaContextMenuItemWithString(W(slotTitle), 0, "use_wpn", meta, false)
			ContextMenu.CreateLuaContextMenuItemWithString(W("単発ホットバースロットを作成"), 0, "spawn_wpn", meta, false)
			ContextMenu.CreateLuaContextMenuItemWithString(W("★ SPM フィールドエフェクト設定を開く..."), 0, "open_fx_studio", meta, false)
		elseif meta.kind == "racial" and meta.serverId and meta.serverId ~= 0 then
			ContextMenu.CreateLuaContextMenuItemWithString(W("種族特性を発動"), 0, "use_racial", meta, false)
			ContextMenu.CreateLuaContextMenuItemWithString(W("単発ホットバースロットを作成"), 0, "spawn_racial", meta, false)
		else
			ContextMenu.CreateLuaContextMenuItemWithString(W("★ SPM フィールドエフェクト設定を開く..."), 0, "open_fx_studio", meta, false)
		end
		ContextMenu.CreateLuaContextMenuItemWithString(W("ウィンドウを閉じる"), 0, "close_win", nil, false)
		ContextMenu.ActivateLuaContextMenu(function(code, p)
			if code == "toggle_detail" and p and p.abilityId then
				if CharacterAbilities.SelectedDetailId == p.abilityId then
					CharacterAbilities.SelectedDetailId = 0
				else
					CharacterAbilities.SelectedDetailId = p.abilityId
				end
				CharacterAbilities.Refresh()
			elseif code == "use_wpn" and p and p.weaponSlot then
				UserActionUseWeaponAbility(p.weaponSlot)
			elseif code == "spawn_wpn" and p and p.weaponSlot then
				SpawnSingleSlotAbilityBar(SystemData.UserAction.TYPE_WEAPON_ABILITY, p.weaponSlot, p.abilityId)
			elseif code == "open_fx_studio" then
				if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OpenStudio then
					Artemis.FieldEffect.OpenStudio(3)
				end
			elseif code == "use_racial" and p and p.serverId then
				UserActionUseRacialAbility(p.serverId)
			elseif code == "spawn_racial" and p and p.serverId then
				SpawnSingleSlotAbilityBar(SystemData.UserAction.TYPE_RACIAL_ABILITY, p.serverId, p.abilityId)
			elseif code == "close_win" then
				CharacterAbilities.Close()
			end
		end)
		return
	end

	CharacterAbilities.Close()
end

function CharacterAbilities.ItemMouseOver()
	local btnName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	CharacterAbilities.HoveredSlotKey = btnName

	local meta = CharacterAbilities.SlotMeta[btnName]
	if meta then
		if meta.kind == "weapon_active" then
			StyleActiveCard(meta.cardIndex, true)
		elseif meta.rowIndex and meta.entry then
			StyleListRow(meta.rowIndex, meta.entry, true)
		end
	end

	local id = WindowGetId(btnName)
	if not id or id <= 0 or not GetAbilityData or not ItemProperties then
		return
	end

	local icon, serverId, tid, desctid, weapons = GetAbilityData(id)
	local extraLines = {}

	if id > CharacterAbilities.WEAPONABILITY_OFFSET and id < CharacterAbilities.WEAPONABILITY_OFFSET + 1000 then
		local rawId  = id - CharacterAbilities.WEAPONABILITY_OFFSET
		local baseMp = (AbilitiesInfo and AbilitiesInfo.Data and AbilitiesInfo.Data[rawId] and AbilitiesInfo.Data[rawId].Mana) or 0
		local curMp  = (AbilitiesInfo and AbilitiesInfo.GetManaCost and AbilitiesInfo.GetManaCost(rawId)) or baseMp
		local itemLmc, skillBonus = 0, 0
		if AbilitiesInfo and AbilitiesInfo.GetLmcBreakdown then
			itemLmc, skillBonus = AbilitiesInfo.GetLmcBreakdown()
		end
		local totalLmc = itemLmc + skillBonus
		if skillBonus > 0 then
			table.insert(extraLines, string.format("消費マナ: %d MP (基本 %d MP / マナ軽減 計%d%% [装備%d%%+スキル%d%%])", curMp, baseMp, totalLmc, itemLmc, skillBonus))
		else
			table.insert(extraLines, string.format("消費マナ: %d MP (基本 %d MP / マナ軽減 %d%%)", curMp, baseMp, itemLmc))
		end

		local reqTxt = "必要スキル: 武器 & 戦術 70.0 (第1) / 90.0 (第2)"
		if AbilitiesInfo then
			local extraReq = AbilitiesInfo.GetExtraReqInfo and AbilitiesInfo.GetExtraReqInfo(rawId)
			if extraReq and extraReq.desc then
				reqTxt = reqTxt .. " + " .. extraReq.desc
			elseif AbilitiesInfo.RequiresBushido and AbilitiesInfo.RequiresBushido(rawId) then
				reqTxt = reqTxt .. " + 武士道 50.0"
			elseif AbilitiesInfo.RequiresNinjitsu and AbilitiesInfo.RequiresNinjitsu(rawId) then
				reqTxt = reqTxt .. " + 忍術 50.0"
			elseif AbilitiesInfo.RequiresBushidoOrNinjitsu and AbilitiesInfo.RequiresBushidoOrNinjitsu(rawId) then
				reqTxt = reqTxt .. " + 武士道または忍術 50.0"
			end
		end
		table.insert(extraLines, reqTxt)

		if meta and (meta.weaponSlot == 1 or meta.weaponSlot == 2) then
			table.insert(extraLines, "[左クリック] 発動待機切替 / [右クリック] 詳細説明・メニュー")
		else
			table.insert(extraLines, "[左クリック] ウィンドウ内に詳細説明を表示")
		end
	elseif id > CharacterAbilities.RACIALABILITY_OFFSET and id < CharacterAbilities.RACIALABILITY_OFFSET + 1000 then
		local guide = RACIAL_PROPERTY_GUIDE[id]
		if guide then
			table.insert(extraLines, "効果数値: " .. guide.effect)
			table.insert(extraLines, "プロパティ反映: " .. guide.propNote)
		end
		if serverId and serverId ~= 0 then
			table.insert(extraLines, "[左クリック] 発動＋詳細表示 / [ドラッグ] Bar登録")
		else
			table.insert(extraLines, "[左クリック] ウィンドウ内に詳細説明を表示")
		end
	end

	local bodyW = L""
	if #extraLines > 0 then
		bodyW = W("<BR>" .. table.concat(extraLines, "<BR>"))
	end
	local compactWpn = FormatWeaponsCompact(weapons)
	if compactWpn ~= "" then
		local wpnHdr = GetStringFromTid(CharacterAbilities.TID.Weapon)
		bodyW = bodyW .. W("<BR><BR>== ") .. wpnHdr .. W(" ==<BR>") .. W(compactWpn)
	end

	ItemProperties.SetActiveItem({
		windowName = btnName,
		itemId     = id,
		itemType   = WindowData.ItemProperties.TYPE_ACTION,
		actionType = SystemData.UserAction.TYPE_SPELL,
		detail     = ItemProperties.DETAIL_LONG,
		body       = bodyW,
	})
end

function CharacterAbilities.ItemMouseOverEnd()
	local prev = CharacterAbilities.HoveredSlotKey
	CharacterAbilities.HoveredSlotKey = nil
	if prev and CharacterAbilities.SlotMeta[prev] then
		local meta = CharacterAbilities.SlotMeta[prev]
		if meta.kind == "weapon_active" then
			StyleActiveCard(meta.cardIndex, false)
		elseif meta.rowIndex and meta.entry then
			StyleListRow(meta.rowIndex, meta.entry, false)
		end
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
end
