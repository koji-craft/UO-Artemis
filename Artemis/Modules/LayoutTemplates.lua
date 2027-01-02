----------------------------------------------------------------
-- Artemis Default Layout Presets & Initial Character Profile (Free Core)
-- File: Modules/LayoutTemplates.lua
--
-- Scope (Free Core):
--   - Brand-new character first-login layout initialization (1280x720)
--   - Existing character profile detection (IsExistingCharacterProfile)
--   - Built-in factory resolution presets (1280x720 / 1920x1080)
--   - Core window layout engine (_ApplyLayoutCore) shared with Pro extension
--
-- Cross-Account 5-Slot Shared Templates (Save / Apply / Hotbar Keys & Items /
-- Shared Macros / Agents / Theme Sync) are provided by ProModules/LayoutTemplatesPro.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.LayoutTemplates = Artemis.LayoutTemplates or {}

local LT = Artemis.LayoutTemplates

LT.NUM_SLOTS          = 5
LT.SyncHotbars        = true
LT.SyncTheme          = true
LT._ApplyPassSeq      = 0
LT.LastUndoSnapshot   = LT.LastUndoSnapshot or nil
LT.LastUndoMeta       = LT.LastUndoMeta or nil

LT.DEFAULT_NAMES = {
	[1] = "標準 1280x720 (初期推奨)",
	[2] = "快適 1920x1080 (FullHD)",
	[3] = "カスタム枠 3 (戦士・近接など)",
	[4] = "カスタム枠 4 (メイジ・神秘など)",
	[5] = "カスタム枠 5 (テイマー・生産など)",
}

----------------------------------------------------------------
-- 1. Core Helpers
----------------------------------------------------------------
local function W(str)
	if type(str) == "wstring" then
		return str
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function NotifyUser(msg, isWarn)
	local textW = W(msg)
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, textW, isWarn and 33 or 1152, true)
	end
	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, W("[画面テンプレ] " .. tostring(msg)), SystemData.ChatLogFilters.SYSTEM)
	end
end

local function StrToBool(v, def)
	if v == "1" or v == "true" or v == true then return true end
	if v == "0" or v == "false" or v == false then return false end
	return def == true
end

local function NumOrNil(v)
	local n = tonumber(v)
	return n
end

local function RoundInt(v, fallback)
	local n = tonumber(v)
	if not n then return fallback or 0 end
	return math.floor(n + 0.5)
end

----------------------------------------------------------------
-- 2. Character-Independent ID & Window Position Helpers
----------------------------------------------------------------
function LT.GetCurrentPlayerId()
	local pid = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)
	return (pid and pid > 0) and pid or 0
end

function LT.GetCurrentBackpackId()
	if ContainerWindow and tonumber(ContainerWindow.PlayerBackpack) and tonumber(ContainerWindow.PlayerBackpack) > 0 then
		return tonumber(ContainerWindow.PlayerBackpack)
	end
	local eqPos = (EquipmentData and EquipmentData.EQPOS_BACKPACK) or 21
	if WindowData and WindowData.PlayerEquipmentSlot and WindowData.PlayerEquipmentSlot[eqPos] then
		local bid = tonumber(WindowData.PlayerEquipmentSlot[eqPos].objectId)
		if bid and bid > 0 then
			return bid
		end
	end
	return 0
end

local function GetUIScale()
	return (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
end

local function FindWindowPosIndex(alias)
	local wp = SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions
	if wp and wp.Names then
		for i, name in pairs(wp.Names) do
			if name == alias then
				return i, wp
			end
		end
	end
	return nil, wp
end

function LT.WriteWindowGeometry(realWinName, rec, opts)
	if not realWinName or realWinName == "" or not rec then return end
	opts = opts or {}
	local x = RoundInt(rec.x, 0)
	local y = RoundInt(rec.y, 0)
	local w = RoundInt(rec.w, 0)
	local h = RoundInt(rec.h, 0)
	local sc = tonumber(rec.scale) or 1.0

	if rec.hasPos then
		-- Write into ArtemisPosV3_ for Artemis.UI windows
		if opts.saveArtemisPos ~= false and Interface and Interface.SaveNumber then
			pcall(Interface.SaveNumber, "ArtemisPosV3_" .. realWinName .. "_X", x)
			pcall(Interface.SaveNumber, "ArtemisPosV3_" .. realWinName .. "_Y", y)
		end

		-- Write into C++ SystemData.Settings.Interface.WindowPositions for WindowUtils windows
		if opts.saveNativePos ~= false then
			local idx, wp = FindWindowPosIndex(realWinName)
			if wp and wp.Names and wp.WindowPosX and wp.WindowPosY then
				if idx == nil then
					idx = #wp.Names + 1
					wp.Names[idx] = realWinName
				end
				wp.WindowPosX[idx] = x
				wp.WindowPosY[idx] = y
				if opts.saveSize == true and w > 0 and h > 0 and wp.WindowWidth and wp.WindowHeight then
					wp.WindowWidth[idx]  = w
					wp.WindowHeight[idx] = h
				elseif wp.WindowWidth and wp.WindowHeight and wp.WindowWidth[idx] == nil then
					wp.WindowWidth[idx]  = 0
					wp.WindowHeight[idx] = 0
				end
			end
		end
	end

	if opts.saveScaleKey and sc > 0 and Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, realWinName .. "SC", sc)
	end

	if DoesWindowNameExist(realWinName) then
		if opts.applySize == true and w > 0 and h > 0 then
			WindowSetDimensions(realWinName, w, h)
		end
		if opts.applyScale == true and sc > 0 then
			if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[realWinName] and Artemis.UI.SetWindowScale then
				Artemis.UI.SetWindowScale(realWinName, sc, true)
			else
				WindowSetScale(realWinName, sc)
			end
			if WindowUtils and WindowUtils.SaveScale then
				pcall(WindowUtils.SaveScale, realWinName)
			end
		end
		if rec.hasPos and opts.applyAnchor ~= false then
			WindowClearAnchors(realWinName)
			WindowAddAnchor(realWinName, "topleft", "Root", "topleft", x, y)
		end
		if opts.applyOpen == true then
			WindowSetShowing(realWinName, rec.open == true)
		end
	end
end

----------------------------------------------------------------
-- 3. Cross-Account TextLog File Store I/O
----------------------------------------------------------------
function LT.MakeEmptySlot(slotIdx)
	return {
		index    = slotIdx,
		hasData  = false,
		name     = LT.DEFAULT_NAMES[slotIdx] or ("テンプレート " .. tostring(slotIdx)),
		summary  = "未保存（『現在配置で更新』で現在の画面配置・倍率を記憶）",
		savedAt  = "",
		kv       = {},
		wins     = {},
		mos      = {},
		hotbars  = {},
		hbMacros = {},
	}
end

function LT.MakeFactoryPresetSlot(slotIdx)
	slotIdx = tonumber(slotIdx) or 1
	local allNoto = (Artemis.TargetFilter and Artemis.TargetFilter.DEFAULT_DOCK_ALL_NOTO) or "0111111101110011111011000"
	if slotIdx == 1 then
		return {
			index   = 1,
			hasData = true,
			name    = LT.DEFAULT_NAMES[1],
			summary = "解像度:1280x720 / 重なりゼロ初期配置 (PD:65% / BP:5x7分割 / Map:Mini / バー2本・13アイコン)",
			savedAt = "初期プリセット",
			kv = {
				ScreenResW             = "1280",
				ScreenResH             = "720",
				ViewportPresetId       = "full",
				ViewportAnchorId       = "topleft",
				ViewportEnabled        = "1",
				ViewportPosX           = "0.0000",
				ViewportPosY           = "0.0000",
				ViewportSizeX          = "1.0000",
				ViewportSizeY          = "1.0000",
				TopBarOffset           = "0",
				ShowViewportGuide      = "0",
				MouseWheelMode         = "zoom",
				ThemePresetId          = "blue",
				ThemeBgOpacity         = "0.9200",
				ThemeSpotlight         = "1",
				ThemeBorderContrast    = "1.0000",
				UILock                 = "0",
				SnapEnabled            = "1",
				ClampToScreen          = "0",
				SysMon_Visible         = "0",
				SysMon_ScalePct        = "95",
				SysMon_OpacityPct      = "0",
				SysMon_Layout          = "horiz",
				SysMon_Frameless       = "0",
				SysMon_PosLocked       = "0",
				SysMon_G_fps           = "1",
				SysMon_G_va_mem        = "1",
				SysMon_G_wd            = "1",
				SysMon_G_err           = "0",
				SysMon_G_ft            = "0",
				SysMon_G_gate          = "0",
				SysMon_G_luamem        = "0",
				Map_SizeMode           = "Mini",
				Map_Width              = "220",
				Map_Height             = "222",
				Map_TextSizeLevel      = "2",
				Map_Tilt               = "0",
				Map_CenterOnPlayer     = "1",
				Map_ClickThrough       = "0",
				Map_AutoWarShrink      = "0",
				Map_ShowPinLabels      = "1",
				SubMap_Mode            = "RadarWide",
				PD_WindowScale         = "0.6500",
				PD_AvatarScale         = "0.8000",
				BP_Mode                = "SA_Grid",
				Cnt_DefMode            = "SA_Grid",
				Cnt_CrpMode            = "SA_Grid",
				Cnt_DefScale           = "1.0000",
				Cnt_CorpseBaseX        = "140",
				Cnt_CorpseBaseY        = "120",
				BP_GridCols            = "5",
				BP_GridRows            = "7",
				BP_ListW               = "336",
				BP_ListH               = "350",
				BP_SplitEnabled        = "1",
				BP_SplitTopRows        = "3",
				BP_SizeLock            = "0",
				BP_PosLock             = "0",
				BP_ArtLock             = "0",
				PlayerHUD_ScalePct     = "90",
				PlayerHUD_FrameCol     = "both",
				PlayerHUD_LayoutMode   = "classic",
				PlayerHUD_ShowPortrait = "1",
				ShowTargetHUD          = "1",
				TargetHUDScalePct      = "90",
				TargetLocked           = "0",
				TargetFrameMode        = "both",
				ShowTargetButtons      = "1",
				ShowBuffBar            = "1",
				Buff_GoodLocked        = "0",
				Buff_EvilLocked        = "0",
				Buff_GoodDir           = "1",
				Buff_EvilDir           = "6",
				MobileBarScalePct      = "90",
				Overhead_ScalePct      = "100",
				Overhead_BaseOffY      = "0",
				ShowDamageNumbers      = "1",
				ShowPetWindow          = "1",
				Pet_ScalePct           = "90",
				Pet_PosX               = "900",
				Pet_PosY               = "368",
				Pet_Locked             = "0",
				Pet_Collapsed          = "0",
				Pet_BorderColor        = "1",
				ShowMobilesOnScreen    = "1",
				Party_DockVisible      = "1",
				Party_ShowSoloDock     = "0",
				Party_DockLocked       = "0",
				Party_DockCollapsed    = "0",
				Party_DockColumns      = "1",
				Party_DockScale        = "1.0000",
				Party_BarStyle         = "compact",
				Party_BorderCol        = "1",
				Party_LowerStrip       = "0",
				Party_DockX            = "22",
				Party_DockY            = "196",
				Party_DockPosSaved     = "0",
				Party_ShowFocusHUD     = "1",
				Party_FocusLocked      = "0",
				Party_FocusScale       = "1.0000",
				Party_FocusX           = "270",
				Party_FocusY           = "196",
				Party_FocusPosSaved    = "0",
				Party_ArrowScale       = "1.0000",
				Party_RingRadius       = "88",
				Chat_Locked            = "0",
				Chat_SizeLocked        = "0",
				Chat_AutoHide          = "0",
				Chat_StyleMode         = "standard",
				Chat_DefaultFont       = "UO_Chat_UMEGOTHIC_13pt",
				Chat_TabCount          = "2",
				Chat_W1_X              = "0",
				Chat_W1_Y              = "225",
				Chat_W1_W              = "300",
				Chat_W1_H              = "366",
				Chat_T1_F              = "UO_Chat_UMEGOTHIC_13pt",
				Chat_T1_W              = "1",
				Chat_T2_F              = "UO_Chat_UMEGOTHIC_13pt",
				Chat_T2_W              = "1",
				Hub_ActionsScale       = "0.8500",
				Hub_AgentScale         = "1.0000",
				Hub_LoreScale          = "1.0000",
				Hub_MacroScale         = "1.0000",
				Hub_SettingsScale      = "1.0000",
				HB_HasKeyMap           = "0",
				ControlBarDockMode     = "top",
				ControlBar_Visible     = "1",
				ControlBar_IconOnly    = "0",
				ControlBar_Show_crest     = "1",
				ControlBar_Show_pd        = "1",
				ControlBar_Show_props     = "1",
				ControlBar_Show_skills    = "1",
				ControlBar_Show_map       = "1",
				ControlBar_Show_guild     = "1",
				ControlBar_Show_hotbar    = "1",
				ControlBar_Show_objhandle = "1",
				ControlBar_Show_bag       = "0",
				ControlBar_Show_party     = "0",
				ControlBar_Show_viewport  = "0",
				ControlBar_Show_fun       = "0",
				ControlBar_Show_agent     = "0",
				ControlBar_Show_va        = "1",
				ControlBar_Show_tacho     = "0",
				ControlBar_Show_sysinfo   = "0",
				ControlBar_Show_clock     = "0",
				ControlBar_Show_inbox     = "1",
				ControlBar_Show_debug     = "0",
				ControlBar_Show_reload    = "0",
				ControlBar_Show_settings  = "0",
				ControlBar_Show_logout    = "1",
			},
			wins = {
				ControlBar    = { x = 117,  y = 6,   w = 1046, h = 32, scale = 1.00, open = true,  hasPos = true },
				SystemMonitor = { x = 0,    y = 0,   w = 420, h = 188, scale = 0.95, open = false, hasPos = true },
				MapWindow     = { x = 0,    y = 0,   w = 220, h = 222, scale = 1.00, open = true,  hasPos = true },
				TargetWindow  = { x = 510,  y = 44,  w = 290, h = 88,  scale = 0.90, open = false, hasPos = true },
				BuffGood      = { x = 946,  y = 40,  w = 96,  h = 66,  scale = 1.00, open = true,  hasPos = true },
				BuffEvil      = { x = 946,  y = 106, w = 96,  h = 66,  scale = 1.00, open = true,  hasPos = true },
				PlayerHUD     = { x = 778,  y = 176, w = 292, h = 74,  scale = 0.90, open = true,  hasPos = true },
				PetWindow     = { x = 900,  y = 368, w = 180, h = 24,  scale = 0.90, open = true,  hasPos = true },
				CHAR_PD       = { x = 1046, y = 0,   w = 360, h = 560, scale = 0.65, open = true,  hasPos = true },
				CHAR_BP       = { x = 1069, y = 364, w = 248, h = 385, scale = 0.85, open = true,  hasPos = true },
			},
			mos = {
				[1] = {
					id            = 1,
					name          = "default",
					noto          = allNoto,
					locked        = false,
					collapsed     = false,
					sortByDist    = false,
					maxLimit      = 6,
					showFollowers = false,
					enabled       = true,
					x             = 900,
					y             = 404,
					scalePct      = 90,
					borderColor   = 1,
				},
			},
			hotbars = {
				[1] = {
					origId         = 1,
					x              = 428,
					y              = 583,
					w              = 548,
					h              = 44,
					slots          = 12,
					isVertical     = false,
					scale          = 1.00,
					locked         = false,
					lockWithHandle = false,
					isBlockbar     = false,
					closed         = false,
					keys           = {},
					keyDisps       = {},
				},
				[2] = {
					origId         = 2,
					x              = 428,
					y              = 627,
					w              = 548,
					h              = 44,
					slots          = 12,
					isVertical     = false,
					scale          = 1.00,
					locked         = false,
					lockWithHandle = false,
					isBlockbar     = false,
					closed         = false,
					keys           = {},
					keyDisps       = {},
				},
			},
		}
	elseif slotIdx == 2 then
		return {
			index   = 2,
			hasData = true,
			name    = LT.DEFAULT_NAMES[2],
			summary = "解像度:1920x1080 / 中央1080x1080ビューポート＋左右サイドUI (PD:75% / BP:5x7分割 / Map:Std / バー2本・13アイコン)",
			savedAt = "初期プリセット",
			kv = {
				ScreenResW             = "1920",
				ScreenResH             = "1080",
				ViewportPresetId       = "1080x1080",
				ViewportAnchorId       = "center",
				ViewportEnabled        = "1",
				ViewportPosX           = "0.2196",
				ViewportPosY           = "0.0000",
				ViewportSizeX          = "0.5607",
				ViewportSizeY          = "1.0000",
				TopBarOffset           = "0",
				ShowViewportGuide      = "0",
				MouseWheelMode         = "zoom",
				ThemePresetId          = "blue",
				ThemeBgOpacity         = "0.9200",
				ThemeSpotlight         = "1",
				ThemeBorderContrast    = "1.0000",
				UILock                 = "0",
				SnapEnabled            = "1",
				ClampToScreen          = "0",
				SysMon_Visible         = "1",
				SysMon_ScalePct        = "95",
				SysMon_OpacityPct      = "0",
				SysMon_Layout          = "horiz",
				SysMon_Frameless       = "0",
				SysMon_PosLocked       = "0",
				SysMon_G_fps           = "1",
				SysMon_G_va_mem        = "1",
				SysMon_G_wd            = "1",
				SysMon_G_err           = "0",
				SysMon_G_ft            = "0",
				SysMon_G_gate          = "0",
				SysMon_G_luamem        = "0",
				Map_SizeMode           = "Std",
				Map_Width              = "420",
				Map_Height             = "361",
				Map_TextSizeLevel      = "2",
				Map_Tilt               = "0",
				Map_CenterOnPlayer     = "1",
				Map_ClickThrough       = "0",
				Map_AutoWarShrink      = "0",
				Map_ShowPinLabels      = "1",
				SubMap_Mode            = "RadarWide",
				PD_WindowScale         = "0.7500",
				PD_AvatarScale         = "0.8000",
				BP_Mode                = "SA_Grid",
				Cnt_DefMode            = "SA_Grid",
				Cnt_CrpMode            = "SA_Grid",
				Cnt_DefScale           = "1.0000",
				Cnt_CorpseBaseX        = "140",
				Cnt_CorpseBaseY        = "120",
				BP_GridCols            = "5",
				BP_GridRows            = "7",
				BP_ListW               = "336",
				BP_ListH               = "350",
				BP_SplitEnabled        = "1",
				BP_SplitTopRows        = "3",
				BP_SizeLock            = "0",
				BP_PosLock             = "0",
				BP_ArtLock             = "0",
				PlayerHUD_ScalePct     = "90",
				PlayerHUD_FrameCol     = "both",
				PlayerHUD_LayoutMode   = "classic",
				PlayerHUD_ShowPortrait = "1",
				ShowTargetHUD          = "1",
				TargetHUDScalePct      = "90",
				TargetLocked           = "0",
				TargetFrameMode        = "both",
				ShowTargetButtons      = "1",
				ShowBuffBar            = "1",
				Buff_GoodLocked        = "0",
				Buff_EvilLocked        = "0",
				Buff_GoodDir           = "1",
				Buff_EvilDir           = "6",
				MobileBarScalePct      = "90",
				Overhead_ScalePct      = "100",
				Overhead_BaseOffY      = "0",
				ShowDamageNumbers      = "1",
				ShowPetWindow          = "1",
				Pet_ScalePct           = "90",
				Pet_PosX               = "1546",
				Pet_PosY               = "420",
				Pet_Locked             = "0",
				Pet_Collapsed          = "0",
				Pet_BorderColor        = "1",
				ShowMobilesOnScreen    = "1",
				Party_DockVisible      = "1",
				Party_ShowSoloDock     = "0",
				Party_DockLocked       = "0",
				Party_DockCollapsed    = "0",
				Party_DockColumns      = "1",
				Party_DockScale        = "1.0000",
				Party_BarStyle         = "compact",
				Party_BorderCol        = "1",
				Party_LowerStrip       = "0",
				Party_DockX            = "22",
				Party_DockY            = "196",
				Party_DockPosSaved     = "0",
				Party_ShowFocusHUD     = "1",
				Party_FocusLocked      = "0",
				Party_FocusScale       = "1.0000",
				Party_FocusX           = "270",
				Party_FocusY           = "196",
				Party_FocusPosSaved    = "0",
				Party_ArrowScale       = "1.0000",
				Party_RingRadius       = "88",
				Chat_Locked            = "0",
				Chat_SizeLocked        = "0",
				Chat_AutoHide          = "0",
				Chat_StyleMode         = "standard",
				Chat_DefaultFont       = "UO_Chat_UMEGOTHIC_13pt",
				Chat_TabCount          = "2",
				Chat_W1_X              = "0",
				Chat_W1_Y              = "582",
				Chat_W1_W              = "420",
				Chat_W1_H              = "403",
				Chat_T1_F              = "UO_Chat_UMEGOTHIC_13pt",
				Chat_T1_W              = "1",
				Chat_T2_F              = "UO_Chat_UMEGOTHIC_13pt",
				Chat_T2_W              = "1",
				Hub_ActionsScale       = "0.8500",
				Hub_AgentScale         = "1.0000",
				Hub_LoreScale          = "1.0000",
				Hub_MacroScale         = "1.0000",
				Hub_SettingsScale      = "1.0000",
				HB_HasKeyMap           = "0",
				ControlBarDockMode     = "top",
				ControlBar_Visible     = "1",
				ControlBar_IconOnly    = "0",
				ControlBar_Show_crest     = "1",
				ControlBar_Show_pd        = "1",
				ControlBar_Show_props     = "1",
				ControlBar_Show_skills    = "1",
				ControlBar_Show_map       = "1",
				ControlBar_Show_guild     = "1",
				ControlBar_Show_hotbar    = "1",
				ControlBar_Show_objhandle = "1",
				ControlBar_Show_bag       = "0",
				ControlBar_Show_party     = "0",
				ControlBar_Show_viewport  = "0",
				ControlBar_Show_fun       = "0",
				ControlBar_Show_agent     = "0",
				ControlBar_Show_va        = "1",
				ControlBar_Show_tacho     = "0",
				ControlBar_Show_sysinfo   = "0",
				ControlBar_Show_clock     = "0",
				ControlBar_Show_inbox     = "1",
				ControlBar_Show_debug     = "0",
				ControlBar_Show_reload    = "0",
				ControlBar_Show_settings  = "0",
				ControlBar_Show_logout    = "1",
			},
			wins = {
				ControlBar    = { x = 437,  y = 6,   w = 1046, h = 32, scale = 1.00, open = true,  hasPos = true },
				SystemMonitor = { x = 0,    y = 0,   w = 420, h = 188, scale = 0.95, open = true,  hasPos = true },
				MapWindow     = { x = 0,    y = 217, w = 420, h = 361, scale = 1.00, open = true,  hasPos = true },
				TargetWindow  = { x = 853,  y = 106, w = 290, h = 88,  scale = 0.90, open = false, hasPos = true },
				BuffGood      = { x = 1380, y = 79,  w = 96,  h = 66,  scale = 1.00, open = true,  hasPos = true },
				BuffEvil      = { x = 1380, y = 145, w = 96,  h = 66,  scale = 1.00, open = true,  hasPos = true },
				PlayerHUD     = { x = 1230, y = 248, w = 292, h = 74,  scale = 0.90, open = true,  hasPos = true },
				PetWindow     = { x = 1546, y = 420, w = 180, h = 24,  scale = 0.90, open = true,  hasPos = true },
				CHAR_PD       = { x = 1650, y = 0,   w = 360, h = 560, scale = 0.75, open = true,  hasPos = true },
				CHAR_BP       = { x = 1708, y = 420, w = 248, h = 385, scale = 0.85, open = true,  hasPos = true },
			},
			mos = {
				[1] = {
					id            = 1,
					name          = "default",
					noto          = allNoto,
					locked        = false,
					collapsed     = false,
					sortByDist    = false,
					maxLimit      = 6,
					showFollowers = false,
					enabled       = true,
					x             = 1546,
					y             = 522,
					scalePct      = 90,
					borderColor   = 1,
				},
			},
			hotbars = {
				[1] = {
					origId         = 1,
					x              = 718,
					y              = 747,
					w              = 548,
					h              = 44,
					slots          = 12,
					isVertical     = false,
					scale          = 1.00,
					locked         = false,
					lockWithHandle = false,
					isBlockbar     = false,
					closed         = false,
					keys           = {},
					keyDisps       = {},
				},
				[2] = {
					origId         = 2,
					x              = 718,
					y              = 791,
					w              = 548,
					h              = 44,
					slots          = 12,
					isVertical     = false,
					scale          = 1.00,
					locked         = false,
					lockWithHandle = false,
					isBlockbar     = false,
					closed         = false,
					keys           = {},
					keyDisps       = {},
				},
			},
		}
	end
	return LT.MakeEmptySlot(slotIdx)
end

function LT.ReapplyAsyncCharWindows(slot)
	if not slot or type(slot.wins) ~= "table" then return end
	local kv   = slot.kv or {}
	local wins = slot.wins

	local prevAllow = Artemis._AllowPositionSaveDuringLock
	Artemis._AllowPositionSaveDuringLock = true

	-- Re-verify Paperdoll position & scale after async server gump creation
	local pid = LT.GetCurrentPlayerId()
	if pid > 0 and wins.CHAR_PD then
		local pdWin = "PaperdollWindow" .. tostring(pid)
		local pdScale = tonumber(kv.PD_WindowScale) or tonumber(wins.CHAR_PD.scale) or 1.0
		if wins.CHAR_PD.hasPos and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_PaperdollPosX", RoundInt(wins.CHAR_PD.x, 0))
			Artemis.DataStore.SaveNumber("Artemis_PaperdollPosY", RoundInt(wins.CHAR_PD.y, 0))
		end
		LT.WriteWindowGeometry(pdWin, wins.CHAR_PD, { applyAnchor = false, applyScale = false })
		if wins.CHAR_PD.open and DoesWindowNameExist(pdWin) then
			WindowSetScale(pdWin, pdScale)
			if wins.CHAR_PD.hasPos then
				WindowClearAnchors(pdWin)
				WindowAddAnchor(pdWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_PD.x, 0), RoundInt(wins.CHAR_PD.y, 0))
			end
			WindowSetShowing(pdWin, true)
		end
	end

	-- Re-verify Primary Backpack position & scale after async server container creation
	local bpId = LT.GetCurrentBackpackId()
	if bpId > 0 and wins.CHAR_BP then
		local bpWin = "ContainerWindow_" .. tostring(bpId)
		local bpScale = tonumber(wins.CHAR_BP.scale) or 1.0
		if wins.CHAR_BP.hasPos and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_BagPosV2X_" .. tostring(bpId), RoundInt(wins.CHAR_BP.x, 0))
			Artemis.DataStore.SaveNumber("Artemis_BagPosV2Y_" .. tostring(bpId), RoundInt(wins.CHAR_BP.y, 0))
			Artemis.DataStore.SaveNumber("Artemis_PrimaryBpPosX", RoundInt(wins.CHAR_BP.x, 0))
			Artemis.DataStore.SaveNumber("Artemis_PrimaryBpPosY", RoundInt(wins.CHAR_BP.y, 0))
		end
		if bpScale > 0 and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_BagScale_" .. tostring(bpId), bpScale)
		end
		if kv.BP_GridCols and kv.BP_GridRows and ContainerWindow and ContainerWindow.SaveGridDimensions then
			pcall(ContainerWindow.SaveGridDimensions, bpId, tonumber(kv.BP_GridCols) or 5, tonumber(kv.BP_GridRows) or 4)
		end
		if kv.BP_Mode and Artemis.DataStore and Artemis.DataStore.SaveString then
			Artemis.DataStore.SaveString("Artemis_BagMode_" .. tostring(bpId), kv.BP_Mode)
			if ContainerWindow and ContainerWindow.HybridModes then
				ContainerWindow.HybridModes[bpId] = kv.BP_Mode
			end
		end
		LT.WriteWindowGeometry(bpWin, wins.CHAR_BP, { saveSize = true, applyAnchor = false, applyScale = false })
		if wins.CHAR_BP.open and DoesWindowNameExist(bpWin) then
			if bpScale > 0 then
				WindowSetScale(bpWin, bpScale)
			end
			if ContainerWindow and ContainerWindow.ApplyLayoutForMode then
				pcall(ContainerWindow.ApplyLayoutForMode, bpId)
			end
			if wins.CHAR_BP.hasPos then
				WindowClearAnchors(bpWin)
				WindowAddAnchor(bpWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_BP.x, 0), RoundInt(wins.CHAR_BP.y, 0))
			end
			WindowSetShowing(bpWin, true)
		end
	end

	Artemis._AllowPositionSaveDuringLock = prevAllow
end

function LT._ApplyLayoutCore(slot, slotIdx, opts)
	opts = opts or {}
	slotIdx = tonumber(slotIdx) or 1
	if not slot or not slot.hasData then
		return false
	end

	local kv   = slot.kv or {}
	local wins = slot.wins or {}

	-- Temporarily unlock UILock while repositioning/resizing every live window
	local prevAllow = Artemis._AllowPositionSaveDuringLock
	Artemis._AllowPositionSaveDuringLock = true
	Artemis.UILock = false

	-- 1. Snap, Clamp & MouseWheelMode
	if kv.SnapEnabled ~= nil and Interface then
		Interface.EnableSnapping = StrToBool(kv.SnapEnabled, true)
		if Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "ArtemisSnapEnabled", Interface.EnableSnapping)
		end
	end
	if kv.ClampToScreen ~= nil then
		Artemis.ClampToScreen = StrToBool(kv.ClampToScreen, false)
		if Interface and Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "ArtemisClampToScreenV2", Artemis.ClampToScreen)
		end
	end
	if kv.MouseWheelMode and Artemis.SettingsMenu and Artemis.SettingsMenu.SetMouseWheelMode then
		pcall(Artemis.SettingsMenu.SetMouseWheelMode, kv.MouseWheelMode, false)
	end

	-- 2. Viewport Preset / Anchor / TopOffset / Raw Viewport
	local Bar = Artemis.ControlBar
	if Bar then
		if kv.TopBarOffset ~= nil then
			Bar.TopBarOffsetEnabled = StrToBool(kv.TopBarOffset, false)
		end
		if kv.ShowViewportBorder ~= nil then
			Bar.ShowViewportBorder = StrToBool(kv.ShowViewportBorder, true)
		end
		if kv.ShowViewportGuide ~= nil then
			Bar.ShowViewportGuide = StrToBool(kv.ShowViewportGuide, false)
		end
		if Bar.ApplyViewportPreset and kv.ViewportPresetId then
			pcall(Bar.ApplyViewportPreset, kv.ViewportPresetId, kv.ViewportAnchorId or "topleft", true)
		end
	end

	-- 3. Optional Gump Theme Sync (always restored on Undo)
	if (opts.forceRestoreTheme or opts.isUndo or LT.SyncTheme ~= false) and Artemis.Theme then
		local TM = Artemis.Theme
		if kv.ThemePresetId and TM.SetPreset then
			pcall(TM.SetPreset, kv.ThemePresetId)
		end
		if kv.ThemeBgOpacity and TM.SetBgOpacity then
			pcall(TM.SetBgOpacity, tonumber(kv.ThemeBgOpacity) or 0.92)
		end
		if kv.ThemeSpotlight ~= nil and TM.SetSpotlightEnabled then
			pcall(TM.SetSpotlightEnabled, StrToBool(kv.ThemeSpotlight, true))
		end
		if kv.ThemeBorderContrast and TM.SetBorderContrast then
			pcall(TM.SetBorderContrast, tonumber(kv.ThemeBorderContrast) or 1.0)
		end
	end

	-- 4. ControlBar & SystemMonitor
	if Bar then
		local cbCfg = {}
		local hasCbCfg = false
		if kv.ControlBar_Visible ~= nil then
			cbCfg.visible = StrToBool(kv.ControlBar_Visible, true)
			hasCbCfg = true
		end
		if kv.ControlBar_IconOnly ~= nil then
			cbCfg.iconOnly = StrToBool(kv.ControlBar_IconOnly, false)
			hasCbCfg = true
		end
		if type(Bar.ItemDefs) == "table" then
			local cbItems = {}
			local hasItems = false
			for _, def in ipairs(Bar.ItemDefs) do
				if def and def.id then
					local kVal = kv["ControlBar_Show_" .. tostring(def.id)]
					if kVal ~= nil then
						cbItems[def.id] = StrToBool(kVal, def.defaultShow == true)
						hasItems = true
					end
				end
			end
			if hasItems then
				cbCfg.items = cbItems
				hasCbCfg = true
			end
		end
		local hasDockMode = (kv.ControlBarDockMode == "top" or kv.ControlBarDockMode == "bottom")
		if hasDockMode then
			cbCfg.dockMode = kv.ControlBarDockMode
			hasCbCfg = true
		elseif wins.ControlBar then
			cbCfg.dockMode = "custom"
		end
		if hasCbCfg and Bar.ApplyConfigSnapshot then
			pcall(Bar.ApplyConfigSnapshot, cbCfg, true)
		elseif hasDockMode and Bar.SetDockMode then
			pcall(Bar.SetDockMode, kv.ControlBarDockMode, true)
		end
		if (not hasDockMode) and wins.ControlBar then
			if (not hasCbCfg) and Bar.SetDockMode then
				pcall(Bar.SetDockMode, "custom", true)
			end
			LT.WriteWindowGeometry("ArtemisControlBar", wins.ControlBar, { applyAnchor = true, applyScale = false })
		end
	elseif wins.ControlBar then
		LT.WriteWindowGeometry("ArtemisControlBar", wins.ControlBar, { applyAnchor = true, applyScale = false })
	end
	local Mon = Artemis.SystemMonitor
	if Mon then
		local mWin = Mon.WindowName or "ArtemisSystemMonitor"
		if kv.SysMon_Layout and Mon.SaveStr then
			Mon.SaveStr(Mon.LAYOUT_KEY, kv.SysMon_Layout)
		end
		if kv.SysMon_Frameless ~= nil and Mon.SaveBool then
			Mon.SaveBool(Mon.FRAMELESS_KEY, StrToBool(kv.SysMon_Frameless, false))
		end
		if kv.SysMon_PosLocked ~= nil and Mon.SaveBool then
			Mon.SaveBool(Mon.POS_LOCK_KEY, StrToBool(kv.SysMon_PosLocked, false))
		end
		if kv.SysMon_OpacityPct ~= nil and Mon.SaveNum then
			local opVal = tonumber(kv.SysMon_OpacityPct)
			if opVal == nil then opVal = -1 end
			Mon.SaveNum(Mon.OPACITY_KEY, opVal)
		end
		if type(Mon.Gauges) == "table" and Mon.SaveBool then
			for _, g in ipairs(Mon.Gauges) do
				local gk = g and g.id and kv["SysMon_G_" .. tostring(g.id)]
				if gk ~= nil then
					Mon.SaveBool("ArtemisSysMon_Gauge_" .. tostring(g.id), StrToBool(gk, g.defaultEnabled == true))
				end
			end
		end
		if wins.SystemMonitor then
			LT.WriteWindowGeometry(mWin, wins.SystemMonitor, { applyAnchor = true })
		end
		if kv.SysMon_ScalePct and Mon.ApplyScale then
			pcall(Mon.ApplyScale, tonumber(kv.SysMon_ScalePct) or 95)
		end
		if Mon.RebuildClusterLayout then
			pcall(Mon.RebuildClusterLayout)
		end
		if kv.SysMon_Visible ~= nil and Mon.SetVisible then
			pcall(Mon.SetVisible, StrToBool(kv.SysMon_Visible, true))
		end
		if Mon.UpdateNow then
			pcall(Mon.UpdateNow, true)
		end
	end

	-- 5. MapWindow & SubMapWindow
	if MapWindow then
		if kv.Map_Tilt ~= nil then
			local tiltVal = StrToBool(kv.Map_Tilt, false)
			if MapWindow.SetTilt then
				pcall(MapWindow.SetTilt, tiltVal, true)
			else
				MapWindow.Tilt = tiltVal
				if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
					Artemis.DataStore.SaveBoolean("MapWindowTilt", tiltVal)
					Artemis.DataStore.SaveBoolean("Map_Tilt", tiltVal)
				end
			end
		end
		if kv.Map_CenterOnPlayer ~= nil then
			MapWindow.CenterOnPlayer = StrToBool(kv.Map_CenterOnPlayer, true)
			if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("Map_CenterOnPlayer", MapWindow.CenterOnPlayer)
			end
		end
		if kv.Map_ClickThrough ~= nil then
			MapWindow.ClickThrough = StrToBool(kv.Map_ClickThrough, false)
			if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("MapClickThrough", MapWindow.ClickThrough)
				Artemis.DataStore.SaveBoolean("Map_ClickThrough", MapWindow.ClickThrough)
			end
		end
		MapWindow.AutoWarShrink = false
		MapWindow.InWarOverride = false
		if kv.Map_ShowPinLabels ~= nil then
			MapWindow.ShowPinLabels = StrToBool(kv.Map_ShowPinLabels, true)
			if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("MapShowPinLabels", MapWindow.ShowPinLabels)
				Artemis.DataStore.SaveBoolean("Map_ShowPinLabels", MapWindow.ShowPinLabels)
			end
		end
		if kv.Map_TextSizeLevel ~= nil and MapWindow.SetTextSizeLevel then
			pcall(MapWindow.SetTextSizeLevel, tonumber(kv.Map_TextSizeLevel) or 2, true)
		end
		if kv.Map_ZoomLevel ~= nil then
			MapWindow.ZoomLevel = tonumber(kv.Map_ZoomLevel) or MapWindow.ZoomLevel
		end
		if wins.MapWindow then
			LT.WriteWindowGeometry("MapWindow", wins.MapWindow, { saveSize = true, applySize = true, applyScale = true, saveScaleKey = true })
			-- BUG-128: Preserve exact free-resized MapWindow dimensions instead of clobbering via SetSizeMode
			local targetW = (tonumber(wins.MapWindow.w) or 0)
			local targetH = (tonumber(wins.MapWindow.h) or 0)
			if targetW < 220 and tonumber(kv.Map_Width) then targetW = tonumber(kv.Map_Width) end
			if targetH < 220 and tonumber(kv.Map_Height) then targetH = tonumber(kv.Map_Height) end
			if targetW >= 220 and targetH >= 220 then
				if MapWindow.SetWindowSize then
					pcall(MapWindow.SetWindowSize, targetW, targetH, true)
				elseif DoesWindowNameExist("MapWindow") then
					WindowSetDimensions("MapWindow", targetW, targetH)
				end
			elseif kv.Map_SizeMode and MapWindow.SetSizeMode then
				pcall(MapWindow.SetSizeMode, kv.Map_SizeMode, true)
			end
			if wins.MapWindow.hasPos and DoesWindowNameExist("MapWindow") then
				WindowClearAnchors("MapWindow")
				WindowAddAnchor("MapWindow", "topleft", "Root", "topleft", wins.MapWindow.x, wins.MapWindow.y)
				if Interface and Interface.SaveNumber then
					Interface.SaveNumber("ArtemisPosV3_MapWindow_X", RoundInt(wins.MapWindow.x, 0))
					Interface.SaveNumber("ArtemisPosV3_MapWindow_Y", RoundInt(wins.MapWindow.y, 0))
				end
			end
			if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("MapWindowOpen", wins.MapWindow.open == true)
			end
			if wins.MapWindow.open then
				if MapWindow.ActivateMap then pcall(MapWindow.ActivateMap) end
			else
				if MapWindow.CloseMap then pcall(MapWindow.CloseMap) end
			end
			if MapWindow.ApplyWindowChromeAndLayout then pcall(MapWindow.ApplyWindowChromeAndLayout) end
			if MapWindow.UpdateMap then pcall(MapWindow.UpdateMap, true) end
		end
		if wins.SubMapWindow then
			if kv.SubMap_Mode then
				MapWindow.SubMapMode = kv.SubMap_Mode
				if Artemis.DataStore and Artemis.DataStore.SaveString then
					Artemis.DataStore.SaveString("SubMap_Mode", kv.SubMap_Mode)
				end
			end
			if wins.SubMapWindow.open and MapWindow.CreateSubMapWindow then
				pcall(MapWindow.CreateSubMapWindow)
			end
			LT.WriteWindowGeometry("ArtemisSubMapWindow", wins.SubMapWindow, {
				saveSize   = true,
				applySize  = true,
				applyScale = true,
				applyOpen  = true,
			})
		end
	end

	-- 6. Paperdoll, Status Prop, Skills, SkillsTracker & CharacterAbilities
	local targetPdScale = tonumber(kv.PD_WindowScale) or (wins.CHAR_PD and tonumber(wins.CHAR_PD.scale)) or 1.0
	if PaperdollWindow then
		if PaperdollWindow.SetWindowScale then
			pcall(PaperdollWindow.SetWindowScale, targetPdScale)
		end
		if kv.PD_AvatarScale and PaperdollWindow.SetAvatarScale then
			pcall(PaperdollWindow.SetAvatarScale, tonumber(kv.PD_AvatarScale) or 0.75)
		end
	end
	if wins.CHAR_PD then
		if wins.CHAR_PD.hasPos and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_PaperdollPosX", RoundInt(wins.CHAR_PD.x, 0))
			Artemis.DataStore.SaveNumber("Artemis_PaperdollPosY", RoundInt(wins.CHAR_PD.y, 0))
		end
		if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
			Artemis.DataStore.SaveBoolean("PaperdollOpen", wins.CHAR_PD.open == true)
		end
		if Interface and Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "PaperdollOpen", wins.CHAR_PD.open == true)
		end
	end
	local pid = LT.GetCurrentPlayerId()
	if pid > 0 and wins.CHAR_PD then
		local pdWin = "PaperdollWindow" .. tostring(pid)
		LT.WriteWindowGeometry(pdWin, wins.CHAR_PD, {
			applyAnchor = true,
			applyScale  = false, -- Handled by PaperdollWindow.SetWindowScale above
		})
		local pdExists = DoesWindowNameExist(pdWin)
		local isPdOpen = pdExists and WindowGetShowing(pdWin)
		if wins.CHAR_PD.open then
			if pdExists then
				WindowSetScale(pdWin, targetPdScale)
				if wins.CHAR_PD.hasPos then
					WindowClearAnchors(pdWin)
					WindowAddAnchor(pdWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_PD.x, 0), RoundInt(wins.CHAR_PD.y, 0))
				end
				WindowSetShowing(pdWin, true)
			else
				if Actions and Actions.TogglePaperdollWindow then
					pcall(Actions.TogglePaperdollWindow)
				end
				if DoesWindowNameExist(pdWin) then
					WindowSetScale(pdWin, targetPdScale)
					if wins.CHAR_PD.hasPos then
						WindowClearAnchors(pdWin)
						WindowAddAnchor(pdWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_PD.x, 0), RoundInt(wins.CHAR_PD.y, 0))
					end
					WindowSetShowing(pdWin, true)
				end
			end
		elseif pdExists then
			-- R-01-85: Hide C++-managed Paperdoll window cleanly instead of raw DestroyWindow during ApplyTemplate
			Artemis._SuppressTemplateCloseSave = true
			if isPdOpen then
				WindowSetShowing(pdWin, false)
			end
			Artemis._SuppressTemplateCloseSave = false
		end
	end

	if wins.ArtemisPropWindow then
		LT.WriteWindowGeometry("ArtemisPropWindow", wins.ArtemisPropWindow, { applyAnchor = true, applyScale = true, applyOpen = true })
	end
	local skillsGeom = (wins.ArtemisSkillsWindow and (wins.ArtemisSkillsWindow.hasPos or wins.ArtemisSkillsWindow.open))
		and wins.ArtemisSkillsWindow
		or wins.SkillsWindow
	if skillsGeom then
		if skillsGeom.open and (not DoesWindowNameExist("ArtemisSkillsWindow")) and PaperdollWindow and PaperdollWindow.ToggleSkillsWindow then
			pcall(PaperdollWindow.ToggleSkillsWindow)
		end
		LT.WriteWindowGeometry("ArtemisSkillsWindow", skillsGeom, { applyAnchor = true, applyScale = true, applyOpen = true })
	end
	if wins.SkillsWindow then
		LT.WriteWindowGeometry("SkillsWindow", wins.SkillsWindow, { applyAnchor = true, applyScale = true, applyOpen = true })
	end
	if wins.CharacterAbilities then
		LT.WriteWindowGeometry("CharacterAbilities", wins.CharacterAbilities, { applyAnchor = true, applyScale = true, applyOpen = true })
	end
	if wins.SkillsTracker then
		local targetStScale = tonumber(kv.ST_Scale) or (wins.SkillsTracker and tonumber(wins.SkillsTracker.scale)) or nil
		if SkillsTracker then
			if kv.ST_ShowAll ~= nil then
				SkillsTracker.ShowAllMySkills = StrToBool(kv.ST_ShowAll, false)
				if Interface and Interface.SaveBoolean then
					pcall(Interface.SaveBoolean, "TrackerShowAllMySkills", SkillsTracker.ShowAllMySkills)
					pcall(Interface.SaveBoolean, "SkillsTrackerShowAllMySkills", SkillsTracker.ShowAllMySkills)
				end
			end
			if kv.ST_PosLocked ~= nil and Interface and Interface.SaveBoolean then
				pcall(Interface.SaveBoolean, "SkillsTracker_PosLocked", StrToBool(kv.ST_PosLocked, false))
			end
			if kv.ST_Frameless ~= nil and Interface and Interface.SaveBoolean then
				pcall(Interface.SaveBoolean, "SkillsTracker_Frameless", StrToBool(kv.ST_Frameless, false))
			end
			if targetStScale and targetStScale > 0 and SkillsTracker.SetWindowScale then
				pcall(SkillsTracker.SetWindowScale, targetStScale)
			end
		end
		if wins.SkillsTracker.open and not DoesWindowNameExist("SkillsTrackerWindow") and CreateWindow then
			pcall(CreateWindow, "SkillsTrackerWindow", true)
		end
		if Interface and Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "ShowTracker", wins.SkillsTracker.open == true)
		end
		if SkillsWindow then
			SkillsWindow.SkillsTrackerMode = (wins.SkillsTracker.open == true) and 1 or 0
		end
		LT.WriteWindowGeometry("SkillsTrackerWindow", wins.SkillsTracker, {
			applyAnchor  = true,
			applyScale   = true,
			saveScaleKey = true,
			applyOpen    = true,
		})
		if SkillsTracker then
			if targetStScale and targetStScale > 0 and SkillsTracker.SetWindowScale then
				pcall(SkillsTracker.SetWindowScale, targetStScale)
			else
				if SkillsTracker.ApplyChromeVisuals then pcall(SkillsTracker.ApplyChromeVisuals) end
				if SkillsTracker.Update then pcall(SkillsTracker.Update) end
			end
		end
	end

	-- 7. Primary Backpack & Container Modes / Grid / Split / Locks / Scale
	if kv.Cnt_DefScale and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_DefaultBagScale", tonumber(kv.Cnt_DefScale) or 1.0)
	end
	if kv.Cnt_CorpseBaseX and kv.Cnt_CorpseBaseY and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosX", RoundInt(kv.Cnt_CorpseBaseX, 140))
		Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosY", RoundInt(kv.Cnt_CorpseBaseY, 120))
	end
	if kv.Cnt_WorldBagBaseX and kv.Cnt_WorldBagBaseY and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_WorldBagBasePosX", RoundInt(kv.Cnt_WorldBagBaseX, 100))
		Artemis.DataStore.SaveNumber("Artemis_WorldBagBasePosY", RoundInt(kv.Cnt_WorldBagBaseY, 100))
	end
	if wins.CHAR_BP and Artemis.DataStore then
		if wins.CHAR_BP.hasPos and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_PrimaryBpPosX", RoundInt(wins.CHAR_BP.x, 0))
			Artemis.DataStore.SaveNumber("Artemis_PrimaryBpPosY", RoundInt(wins.CHAR_BP.y, 0))
		end
		if Artemis.DataStore.SaveBoolean then
			Artemis.DataStore.SaveBoolean("Artemis_BackpackOpen", wins.CHAR_BP.open == true)
			Artemis.DataStore.SaveBoolean("BackpackOpen", wins.CHAR_BP.open == true)
		end
	end
	if ContainerWindow then
		if kv.Cnt_DefMode and ContainerWindow.SetDefaultMode then
			pcall(ContainerWindow.SetDefaultMode, kv.Cnt_DefMode, false)
		end
		if kv.Cnt_CrpMode and ContainerWindow.SetDefaultMode then
			pcall(ContainerWindow.SetDefaultMode, kv.Cnt_CrpMode, true)
		end
		local bpId = LT.GetCurrentBackpackId()
		if bpId > 0 and wins.CHAR_BP then
			local bpWin   = "ContainerWindow_" .. tostring(bpId)
			local bpIdStr = tostring(bpId)
			local bpScale = (wins.CHAR_BP.scale and tonumber(wins.CHAR_BP.scale) and tonumber(wins.CHAR_BP.scale) > 0)
				and tonumber(wins.CHAR_BP.scale)
				or 1.0

			-- Pre-save dedicated DataStore keys BEFORE ToggleInventoryWindow (async server open)
			if wins.CHAR_BP.hasPos and Artemis.DataStore and Artemis.DataStore.SaveNumber then
				Artemis.DataStore.SaveNumber("Artemis_BagPosV2X_" .. bpIdStr, RoundInt(wins.CHAR_BP.x, 0))
				Artemis.DataStore.SaveNumber("Artemis_BagPosV2Y_" .. bpIdStr, RoundInt(wins.CHAR_BP.y, 0))
			end
			if Artemis.DataStore and Artemis.DataStore.SaveNumber then
				Artemis.DataStore.SaveNumber("Artemis_BagScale_" .. bpIdStr, bpScale)
			end

			LT.WriteWindowGeometry(bpWin, wins.CHAR_BP, { saveSize = true, applyAnchor = true })

			if kv.BP_GridCols and kv.BP_GridRows and ContainerWindow.SaveGridDimensions then
				pcall(ContainerWindow.SaveGridDimensions, bpId, tonumber(kv.BP_GridCols) or 5, tonumber(kv.BP_GridRows) or 4)
			end
			if kv.BP_ListW and kv.BP_ListH and ContainerWindow.SaveListDimensions then
				pcall(ContainerWindow.SaveListDimensions, bpId, tonumber(kv.BP_ListW) or 300, tonumber(kv.BP_ListH) or 360)
			end
			if kv.BP_SplitEnabled ~= nil and ContainerWindow.SetSplitConfig then
				pcall(ContainerWindow.SetSplitConfig, bpId, StrToBool(kv.BP_SplitEnabled, false), tonumber(kv.BP_SplitTopRows) or 2)
			end
			if kv.BP_SizeLock ~= nil then
				local szL = StrToBool(kv.BP_SizeLock, false)
				if ContainerWindow.SizeLocks then ContainerWindow.SizeLocks[bpId] = szL end
				if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
					Artemis.DataStore.SaveBoolean("Artemis_BagSizeLock_" .. bpIdStr, szL)
				end
			end
			if kv.BP_PosLock ~= nil then
				local psL = StrToBool(kv.BP_PosLock, false)
				if ContainerWindow.PosLocks then ContainerWindow.PosLocks[bpId] = psL end
				if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
					Artemis.DataStore.SaveBoolean("Artemis_BagPosLock_" .. bpIdStr, psL)
				end
			end
			if kv.BP_ArtLock ~= nil then
				local arL = StrToBool(kv.BP_ArtLock, false)
				if ContainerWindow.ArtLocks then ContainerWindow.ArtLocks[bpId] = arL end
				if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
					Artemis.DataStore.SaveBoolean("Artemis_BagArtLock_" .. bpIdStr, arL)
				end
			end
			if kv.BP_Mode then
				if ContainerWindow.HybridModes then
					ContainerWindow.HybridModes[bpId] = kv.BP_Mode
				end
				if Artemis.DataStore and Artemis.DataStore.SaveString then
					Artemis.DataStore.SaveString("Artemis_BagMode_" .. bpIdStr, kv.BP_Mode)
				end
			end

			local bpExists = DoesWindowNameExist(bpWin)
			local isBpOpen = bpExists and WindowGetShowing(bpWin)
			if wins.CHAR_BP.open then
				if not bpExists then
					if Actions and Actions.ToggleInventoryWindow then
						pcall(Actions.ToggleInventoryWindow)
					end
				elseif not isBpOpen then
					WindowSetShowing(bpWin, true)
				end
			elseif bpExists then
				-- R-01-85: Hide C++-managed Backpack container window cleanly instead of raw DestroyWindow during ApplyTemplate
				Artemis._SuppressTemplateCloseSave = true
				if isBpOpen then
					WindowSetShowing(bpWin, false)
				end
				Artemis._SuppressTemplateCloseSave = false
			end

			if DoesWindowNameExist(bpWin) then
				WindowSetScale(bpWin, bpScale)
				if WindowUtils and WindowUtils.SaveScale then
					pcall(WindowUtils.SaveScale, bpWin)
				end
				if ContainerWindow.ApplyContainerScale then
					pcall(ContainerWindow.ApplyContainerScale, bpId)
				end
				if ContainerWindow.ApplyLayoutForMode then
					pcall(ContainerWindow.ApplyLayoutForMode, bpId)
				end
				if wins.CHAR_BP.hasPos then
					WindowClearAnchors(bpWin)
					WindowAddAnchor(bpWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_BP.x, 0), RoundInt(wins.CHAR_BP.y, 0))
				end
				if ContainerWindow.UpdateContents then
					pcall(ContainerWindow.UpdateContents, bpId, false)
				end
			end
		end
	end

	-- 8. PlayerHUD ("ArtemisPlayerHUD")
	local PHUD = Artemis.PlayerHUD
	if wins.PlayerHUD then
		LT.WriteWindowGeometry("ArtemisPlayerHUD", wins.PlayerHUD, { applyAnchor = true, applyOpen = true })
	end
	if PHUD then
		if kv.PlayerHUD_LayoutMode and PHUD.SetLayoutMode then
			pcall(PHUD.SetLayoutMode, kv.PlayerHUD_LayoutMode)
		end
		if kv.PlayerHUD_ShowPortrait ~= nil and PHUD.SetShowPortrait then
			pcall(PHUD.SetShowPortrait, StrToBool(kv.PlayerHUD_ShowPortrait, true))
		end
		if kv.PlayerHUD_ScalePct and PHUD.SetWindowScalePct then
			pcall(PHUD.SetWindowScalePct, tonumber(kv.PlayerHUD_ScalePct) or 100)
		end
		if kv.PlayerHUD_FrameCol and PHUD.SetFrameColorMode then
			pcall(PHUD.SetFrameColorMode, kv.PlayerHUD_FrameCol)
		end
		if wins.PlayerHUD and wins.PlayerHUD.hasPos and DoesWindowNameExist("ArtemisPlayerHUD") then
			WindowClearAnchors("ArtemisPlayerHUD")
			WindowAddAnchor("ArtemisPlayerHUD", "topleft", "Root", "topleft", wins.PlayerHUD.x, wins.PlayerHUD.y)
			if Artemis.UI and Artemis.UI.SaveWindowPos then
				pcall(Artemis.UI.SaveWindowPos, "ArtemisPlayerHUD")
			end
		end
	end

	-- 9. CombatHUD, TargetWindow, AdvancedBuff, MobileHealthBar & OverheadText
	local CH = Artemis.CombatHUD
	if CH and CH.SetSetting then
		if kv.ShowTargetHUD ~= nil then pcall(CH.SetSetting, "ShowTargetHUD", StrToBool(kv.ShowTargetHUD, true)) end
		if kv.TargetLocked ~= nil then pcall(CH.SetSetting, "TargetLocked", StrToBool(kv.TargetLocked, false)) end
		if kv.TargetFrameMode then pcall(CH.SetSetting, "TargetFrameMode", kv.TargetFrameMode) end
		if kv.ShowTargetButtons ~= nil then pcall(CH.SetSetting, "ShowTargetButtons", StrToBool(kv.ShowTargetButtons, true)) end
		if kv.ShowBuffBar ~= nil then pcall(CH.SetSetting, "ShowBuffBar", StrToBool(kv.ShowBuffBar, true)) end
		if kv.TargetHUDScalePct then pcall(CH.SetSetting, "TargetHUDScalePct", tonumber(kv.TargetHUDScalePct) or 100) end
		if kv.MobileBarScalePct then pcall(CH.SetSetting, "MobileBarScalePct", tonumber(kv.MobileBarScalePct) or 100) end
	end
	if wins.TargetWindow then
		LT.WriteWindowGeometry("TargetWindow", wins.TargetWindow, { applyAnchor = true })
	end
	if TargetWindow then
		if kv.TargetHUDScalePct and TargetWindow.SetScalePct then
			pcall(TargetWindow.SetScalePct, tonumber(kv.TargetHUDScalePct) or 100)
		end
		if TargetWindow.ApplyLockState then pcall(TargetWindow.ApplyLockState) end
		if TargetWindow.ApplyFrameColors then pcall(TargetWindow.ApplyFrameColors) end
	end

	local goodWin = (AdvancedBuff and AdvancedBuff.WindowNameGood) or "AdvancedBuffGood"
	local evilWin = (AdvancedBuff and AdvancedBuff.WindowNameEvil) or "AdvancedBuffEvil"
	if wins.BuffGood then
		LT.WriteWindowGeometry(goodWin, wins.BuffGood, { applyAnchor = true, applyScale = true, saveScaleKey = true })
	end
	if wins.BuffEvil then
		LT.WriteWindowGeometry(evilWin, wins.BuffEvil, { applyAnchor = true, applyScale = true, saveScaleKey = true })
	end
	if AdvancedBuff then
		if kv.Buff_GoodLocked ~= nil then
			AdvancedBuff.GoodLocked = StrToBool(kv.Buff_GoodLocked, false)
			if Interface and Interface.SaveBoolean then pcall(Interface.SaveBoolean, "AdvancedBuffGoodLocked", AdvancedBuff.GoodLocked) end
		end
		if kv.Buff_EvilLocked ~= nil then
			AdvancedBuff.EvilLocked = StrToBool(kv.Buff_EvilLocked, false)
			if Interface and Interface.SaveBoolean then pcall(Interface.SaveBoolean, "AdvancedBuffEvilLocked", AdvancedBuff.EvilLocked) end
		end
		if kv.Buff_GoodDir then
			local gDir = tonumber(kv.Buff_GoodDir)
			if gDir ~= 1 and gDir ~= 3 and gDir ~= 5 and gDir ~= 8 then
				gDir = 5
			end
			AdvancedBuff.GoodDirection = gDir
			if Interface and Interface.SaveNumber then pcall(Interface.SaveNumber, "AdvancedBuffGoodDirection", AdvancedBuff.GoodDirection) end
		end
		if kv.Buff_EvilDir then
			local eDir = tonumber(kv.Buff_EvilDir)
			if eDir ~= 2 and eDir ~= 4 and eDir ~= 6 and eDir ~= 7 then
				eDir = 2
			end
			AdvancedBuff.EvilDirection = eDir
			if Interface and Interface.SaveNumber then pcall(Interface.SaveNumber, "AdvancedBuffEvilDirection", AdvancedBuff.EvilDirection) end
		end
		if AdvancedBuff.UpdateDirections then pcall(AdvancedBuff.UpdateDirections) end
		if AdvancedBuff.HandleReAnchorBuffGood then pcall(AdvancedBuff.HandleReAnchorBuffGood, 1) end
		if AdvancedBuff.HandleReAnchorBuffEvil then pcall(AdvancedBuff.HandleReAnchorBuffEvil, 1) end
	end

	if kv.MobileBarScalePct and MobileHealthBar and MobileHealthBar.SetAllScalePct then
		pcall(MobileHealthBar.SetAllScalePct, tonumber(kv.MobileBarScalePct) or 100)
	end
	if OverheadText then
		if kv.Overhead_ScalePct and OverheadText.SetScalePct then
			pcall(OverheadText.SetScalePct, tonumber(kv.Overhead_ScalePct) or 100)
		end
		-- BUG-125 / BUG-126: Restore unified Overhead_BaseOffY (with fallback from legacy Overhead_BarOffSelf / Overhead_NameOffY)
		local rawBaseOff = kv.Overhead_BaseOffY or kv.Overhead_BarOffSelf or kv.Overhead_NameOffY
		if rawBaseOff ~= nil and OverheadText.SetBaseOffsetY then
			pcall(OverheadText.SetBaseOffsetY, tonumber(rawBaseOff) or 0)
		end
	end
	if kv.ShowDamageNumbers ~= nil and DamageWindow and DamageWindow.SetEnabled then
		pcall(DamageWindow.SetEnabled, StrToBool(kv.ShowDamageNumbers, true))
	end

	-- 10. PetWindow & MobilesOnScreen Docks
	if PetWindow then
		if kv.Pet_Locked ~= nil then PetWindow.Locked = StrToBool(kv.Pet_Locked, false) end
		if kv.Pet_Collapsed ~= nil then PetWindow.Collapsed = StrToBool(kv.Pet_Collapsed, false) end
		if kv.Pet_BorderColor then PetWindow.BorderColor = tonumber(kv.Pet_BorderColor) or 1 end
		if kv.Pet_PosX and kv.Pet_PosY then
			PetWindow.PosX = tonumber(kv.Pet_PosX) or 20
			PetWindow.PosY = tonumber(kv.Pet_PosY) or 180
			if DoesWindowNameExist("PetWindow") then
				WindowClearAnchors("PetWindow")
				WindowAddAnchor("PetWindow", "topleft", "Root", "topleft", PetWindow.PosX, PetWindow.PosY)
			end
		end
		if wins.PetWindow then
			if wins.PetWindow.hasPos then
				PetWindow.PosX = tonumber(wins.PetWindow.x) or PetWindow.PosX
				PetWindow.PosY = tonumber(wins.PetWindow.y) or PetWindow.PosY
			end
			LT.WriteWindowGeometry("PetWindow", wins.PetWindow, { applyAnchor = true })
		end
		-- BUG-292: Apply scale without same-frame SyncPositionFromScreen reverse-read, then save template coords directly
		if kv.Pet_ScalePct and PetWindow.ApplyScale then
			pcall(PetWindow.ApplyScale, tonumber(kv.Pet_ScalePct) or 100, false, true)
		end
		if PetWindow.SaveConfig then pcall(PetWindow.SaveConfig, true) end
		if kv.ShowPetWindow ~= nil and PetWindow.SetShowing then
			pcall(PetWindow.SetShowing, StrToBool(kv.ShowPetWindow, true))
		end
		if PetWindow.RefreshVisuals then pcall(PetWindow.RefreshVisuals) end
	end

	if MobilesOnScreen and type(slot.mos) == "table" and #slot.mos > 0 then
		-- R-01-85: Detach any anchored MobileHealthBar_* children first, reuse existing MoSDock_<id> windows in-place,
		-- and only destroy obsolete docks via MobilesOnScreen.DestroyDockWindow (never DestroyWindow + CreateWindow same name in same frame!)
		if MobileHealthBar and type(MobileHealthBar.hasWindow) == "table" then
			for mobId, hasWin in pairs(MobileHealthBar.hasWindow) do
				if hasWin and not (MobileHealthBar.Handled and MobileHealthBar.Handled[mobId]) then
					local barWin = "MobileHealthBar_" .. tostring(mobId)
					if DoesWindowNameExist(barWin) then
						pcall(WindowClearAnchors, barWin)
						pcall(WindowSetShowing, barWin, false)
					end
				end
			end
		end
		local newDocks = {}
		local keepIds = {}
		local maxId = 0
		for i = 1, #slot.mos do
			local src = slot.mos[i]
			local copy = {
				id            = tonumber(src.id) or i,
				name          = tostring(src.name or "移動ターゲット"),
				noto          = tostring(src.noto or "1111111110000110011011100"),
				locked        = (src.locked == true),
				collapsed     = (src.collapsed == true),
				sortByDist    = (src.sortByDist == true),
				maxLimit      = tonumber(src.maxLimit) or 10,
				showFollowers = (src.showFollowers == true),
				enabled       = (src.enabled ~= false),
				x             = tonumber(src.x) or 20,
				y             = tonumber(src.y) or 320,
				scalePct      = tonumber(src.scalePct) or 100,
				borderColor   = tonumber(src.borderColor) or 1,
				priority      = tonumber(src.priority) or 0,
			}
			keepIds[copy.id] = true
			if copy.id > maxId then maxId = copy.id end
			newDocks[#newDocks + 1] = copy
		end
		if type(MobilesOnScreen.Docks) == "table" then
			for i = #MobilesOnScreen.Docks, 1, -1 do
				local oldD = MobilesOnScreen.Docks[i]
				if oldD and oldD.id and not keepIds[oldD.id] then
					if MobilesOnScreen.DestroyDockWindow then
						pcall(MobilesOnScreen.DestroyDockWindow, oldD.id)
					else
						local oldWin = "MoSDock_" .. tostring(oldD.id)
						if DoesWindowNameExist(oldWin) then pcall(DestroyWindow, oldWin) end
					end
				end
			end
		end
		MobilesOnScreen.Docks = newDocks
		MobilesOnScreen.NextDockId = math.max(tonumber(MobilesOnScreen.NextDockId) or 1, maxId + 1)
		-- BUG-292: Anchor & scale all docks first (persist=false, skipScreenSync=true), then persist template coords once without same-frame WindowGetScreenPosition overwrite
		for _, d in ipairs(newDocks) do
			local dWin = "MoSDock_" .. tostring(d.id)
			if not DoesWindowNameExist(dWin) and MobilesOnScreen.CreateDockWindow then
				pcall(MobilesOnScreen.CreateDockWindow, d)
			end
			if DoesWindowNameExist(dWin) then
				WindowClearAnchors(dWin)
				WindowAddAnchor(dWin, "topleft", "Root", "topleft", d.x, d.y)
				if DoesWindowNameExist(dWin .. "Title") and Artemis and Artemis.W then
					pcall(LabelSetText, dWin .. "Title", Artemis.W(d.name))
				end
			end
			if MobilesOnScreen.ApplyDockScale then
				pcall(MobilesOnScreen.ApplyDockScale, d.id, d.scalePct, false, true)
			end
		end
		if MobilesOnScreen.SaveDocksConfig then
			pcall(MobilesOnScreen.SaveDocksConfig, false, true)
		end
		if kv.ShowMobilesOnScreen ~= nil then
			local showMos = StrToBool(kv.ShowMobilesOnScreen, true)
			if CH and CH.SetSetting then pcall(CH.SetSetting, "ShowMobilesOnScreen", showMos) end
			if MobilesOnScreen.SetShowing then pcall(MobilesOnScreen.SetShowing, showMos) end
		end
		if MobilesOnScreen.RefreshLockAndCollapseVisuals then pcall(MobilesOnScreen.RefreshLockAndCollapseVisuals) end
		if MobilesOnScreen.ScanAndDockMobiles then pcall(MobilesOnScreen.ScanAndDockMobiles, true) end
	end

	-- 11. PartyWindow & TacticalFocusHUD
	if PartySync and type(PartySync.Config) == "table" then
		local pc = PartySync.Config
		local isInitialLogin = (opts and opts.isInitialLogin == true)
		if kv.Party_DockVisible ~= nil   then pc.DockVisible        = StrToBool(kv.Party_DockVisible, true) end
		if kv.Party_ShowSoloDock ~= nil  then pc.ShowSoloDock       = StrToBool(kv.Party_ShowSoloDock, false) end
		if kv.Party_DockLocked ~= nil    then pc.DockLocked         = StrToBool(kv.Party_DockLocked, false) end
		if kv.Party_DockCollapsed ~= nil then pc.DockCollapsed      = StrToBool(kv.Party_DockCollapsed, false) end
		if kv.Party_DockColumns          then pc.DockColumns        = tonumber(kv.Party_DockColumns) or 1 end
		if kv.Party_DockScale            then pc.DockScale          = tonumber(kv.Party_DockScale) or 1.0 end
		if kv.Party_BarStyle == "standard" or kv.Party_BarStyle == "compact" then
			pc.BarStyle = kv.Party_BarStyle
		end
		if kv.Party_BorderCol            then pc.DockBorderColorIdx = tonumber(kv.Party_BorderCol) or 1 end
		if kv.Party_LowerStrip           then pc.LowerStripMode     = (tonumber(kv.Party_LowerStrip) == 1) and 1 or 0 end
		if kv.Party_ShowFocusHUD ~= nil  then pc.ShowFocusHUD       = StrToBool(kv.Party_ShowFocusHUD, true) end
		if kv.Party_FocusLocked ~= nil   then pc.FocusHUDLocked     = StrToBool(kv.Party_FocusLocked, false) end
		if kv.Party_FocusScale           then pc.FocusHUDScale      = tonumber(kv.Party_FocusScale) or 1.0 end
		if kv.Party_ArrowScale           then pc.ArrowScale         = tonumber(kv.Party_ArrowScale) or 1.0 end
		if kv.Party_RingRadius           then pc.RingRadiusPx       = tonumber(kv.Party_RingRadius) or 68 end

		-- BUG-083: Only apply template Party/FocusHUD coordinates on explicit user template apply.
		-- On automatic brand-new character login (isInitialLogin), preserve PosSaved=false so both windows
		-- open centered side-by-side when the player first forms a party.
		if not isInitialLogin then
			if kv.Party_DockX and kv.Party_DockY then
				pc.DockX = tonumber(kv.Party_DockX) or pc.DockX
				pc.DockY = tonumber(kv.Party_DockY) or pc.DockY
				if kv.Party_DockPosSaved ~= nil then
					pc.DockPosSaved = StrToBool(kv.Party_DockPosSaved, true)
				else
					pc.DockPosSaved = true
				end
			end
			if kv.Party_FocusX and kv.Party_FocusY then
				pc.FocusHUDX = tonumber(kv.Party_FocusX) or pc.FocusHUDX
				pc.FocusHUDY = tonumber(kv.Party_FocusY) or pc.FocusHUDY
				if kv.Party_FocusPosSaved ~= nil then
					pc.FocusHUDPosSaved = StrToBool(kv.Party_FocusPosSaved, true)
				else
					pc.FocusHUDPosSaved = true
				end
			end
		end

		if WindowUtils and WindowUtils.openWindows then
			WindowUtils.openWindows["ArtemisPartyDockWindow"]  = nil
			WindowUtils.openWindows["ArtemisTacticalFocusHUD"] = nil
		end
		if PartyWindow then
			if PartyWindow.SetBarStyle and pc.BarStyle then pcall(PartyWindow.SetBarStyle, pc.BarStyle) end
			if PartyWindow.ApplyDockPosition then pcall(PartyWindow.ApplyDockPosition) end
			if PartyWindow.SetDockScale then pcall(PartyWindow.SetDockScale, pc.DockScale) end
			if PartyWindow.SaveSettings then pcall(PartyWindow.SaveSettings) end
			if PartyWindow.ApplyDockVisualState then pcall(PartyWindow.ApplyDockVisualState) end
			if PartyWindow.ReflowDock then pcall(PartyWindow.ReflowDock) end
		end
		if TacticalFocusHUD then
			if TacticalFocusHUD.ApplyPosition then pcall(TacticalFocusHUD.ApplyPosition) end
			if TacticalFocusHUD.Refresh then pcall(TacticalFocusHUD.Refresh) end
		end
	end

	-- 12. Hotbar 1..N Shapes, Positions, Locks, Scales, Key Remap & Slot Item Restoration
	local HM = Artemis.HotbarManager
	if (opts.isUndo or LT.SyncHotbars ~= false) and HM and HM.GetHotbarIds and type(slot.hotbars) == "table" and #slot.hotbars > 0 then
		local curIds = HM.GetHotbarIds()
		while #curIds < #slot.hotbars and HotbarSystem and HotbarSystem.SpawnNewHotbar do
			local nxtSpec = slot.hotbars[#curIds + 1]
			local spawned = HotbarSystem.SpawnNewHotbar(nil, (nxtSpec and nxtSpec.slots) or 12)
			if not spawned then break end
			curIds = HM.GetHotbarIds()
		end

		-- Trim trailing completely-empty hotbars if target character has extra empty bars
		if #curIds > #slot.hotbars and HotbarSystem and HotbarSystem.DestroyHotbar then
			local staticId = HotbarSystem.STATIC_HOTBAR_ID or 1
			local destroyedAny = false
			for k = #curIds, #slot.hotbars + 1, -1 do
				local tid = curIds[k]
				if tid and tid ~= staticId then
					local hasAnyIcon = false
					if HotbarHasItem then
						for s = 1, 12 do
							local okH, hasIt = pcall(HotbarHasItem, tid, s)
							if okH and hasIt == true then
								hasAnyIcon = true
								break
							end
						end
					end
					if not hasAnyIcon then
						pcall(HotbarSystem.DestroyHotbar, tid)
						destroyedAny = true
					end
				end
			end
			if destroyedAny then
				curIds = HM.GetHotbarIds()
			end
		end

		for k = 1, math.min(#slot.hotbars, #curIds) do
			local hb      = slot.hotbars[k]
			local tid     = curIds[k]
			local barName = "Hotbar" .. tostring(tid)
			if hb and DoesWindowNameExist(barName) then
				if Interface and Interface.SaveBoolean then
					pcall(Interface.SaveBoolean, barName .. "LockWithHandle", hb.lockWithHandle == true)
					pcall(Interface.SaveBoolean, barName .. "_IsBlockbar", hb.isBlockbar == true)
					pcall(Interface.SaveBoolean, barName .. "Closed", hb.closed == true)
				end
				if SystemData and SystemData.Hotbar and SystemData.Hotbar[tid] then
					SystemData.Hotbar[tid].Locked = (hb.locked == true)
				end
				if Hotbar and Hotbar.SetLocked then
					pcall(Hotbar.SetLocked, tid, hb.locked == true)
				end

				local hOff = ((not hb.locked) or hb.lockWithHandle) and ((Hotbar and Hotbar.HANDLE_OFFSET) or 20) or 0
				local btnSz = (Hotbar and Hotbar.BUTTON_SIZE) or 44
				local numSlots = math.max(1, math.min(12, RoundInt(hb.slots, 12)))
				local targetW = hb.isVertical and btnSz or ((numSlots * btnSz) + hOff)
				local targetH = hb.isVertical and ((numSlots * btnSz) + hOff) or btnSz

				WindowSetDimensions(barName, targetW, targetH)
				if Interface and Interface.SaveNumber then
					pcall(Interface.SaveNumber, barName .. "SizeW", targetW)
					pcall(Interface.SaveNumber, barName .. "SizeH", targetH)
				end
				if Hotbar and Hotbar.OnResizeEnd then
					pcall(Hotbar.OnResizeEnd, barName)
				end
				if HM.SetHotbarScale then
					pcall(HM.SetHotbarScale, tid, tonumber(hb.scale) or 1.0)
				end

				WindowClearAnchors(barName)
				WindowSetOffsetFromParent(barName, hb.x, hb.y)
				if Hotbar and Hotbar.SaveHotbarPosition then
					pcall(Hotbar.SaveHotbarPosition, barName, false, hb.x, hb.y)
				end
				WindowSetShowing(barName, hb.closed ~= true)
			end
		end
		if HM.StyleAllOpenHotbars then pcall(HM.StyleAllOpenHotbars) end
		if type(opts.onHotbarSync) == "function" then
			opts.onHotbarSync(slot, curIds)
		end

		if HM.RefreshPanelUI then pcall(HM.RefreshPanelUI) end
	end

	-- 13. ChatWindow 1 & 2 Settings
	do
		local DS = Artemis.DataStore
		local function saveChatBool(k, val)
			local b = (val == true)
			if DS and DS.SaveBoolean then pcall(DS.SaveBoolean, k, b) end
			if Interface and Interface.SaveBoolean then pcall(Interface.SaveBoolean, k, b) end
		end
		local function saveChatNum(k, val)
			local n = tonumber(val) or 0
			if DS and DS.SaveNumber then pcall(DS.SaveNumber, k, n) end
			if Interface and Interface.SaveNumber then pcall(Interface.SaveNumber, k, n) end
		end
		local function saveChatStr(k, val)
			local s = tostring(val or "")
			if DS and DS.SaveString then pcall(DS.SaveString, k, s) end
			if Interface and Interface.SaveString then pcall(Interface.SaveString, k, s) end
		end

		if kv.Chat_Locked ~= nil     then saveChatBool("ArtemisChat_Locked", StrToBool(kv.Chat_Locked, false)) end
		if kv.Chat_SizeLocked ~= nil then saveChatBool("ArtemisChat_SizeLocked", StrToBool(kv.Chat_SizeLocked, false)) end
		if kv.Chat_AutoHide ~= nil   then saveChatBool("ArtemisChat_AutoHide", StrToBool(kv.Chat_AutoHide, false)) end
		if kv.Chat_StyleMode ~= nil  then
			local sm = (tostring(kv.Chat_StyleMode) == "glass") and "glass" or "standard"
			saveChatStr("ArtemisChatWindow_StyleMode", sm)
		end
		if kv.Chat_DefaultFont then
			local df = tostring(kv.Chat_DefaultFont)
			if string.find(df, "^%d+$") then df = "UO_Chat_UMEGOTHIC_13pt" end
			saveChatStr("ArtemisChat_DefaultFont", df)
		end
		if kv.Chat_TabCount then saveChatNum("ArtemisChat_TabCount", tonumber(kv.Chat_TabCount) or 2) end
		for wIdx = 1, 2 do
			local pfx = "ArtemisChat_Wnd" .. tostring(wIdx) .. "_"
			if kv["Chat_W" .. wIdx .. "_X"] then saveChatNum(pfx .. "X", tonumber(kv["Chat_W" .. wIdx .. "_X"]) or 8) end
			if kv["Chat_W" .. wIdx .. "_Y"] then saveChatNum(pfx .. "Y", tonumber(kv["Chat_W" .. wIdx .. "_Y"]) or 520) end
			if kv["Chat_W" .. wIdx .. "_W"] then saveChatNum(pfx .. "W", tonumber(kv["Chat_W" .. wIdx .. "_W"]) or 380) end
			if kv["Chat_W" .. wIdx .. "_H"] then saveChatNum(pfx .. "H", tonumber(kv["Chat_W" .. wIdx .. "_H"]) or 192) end
		end
		for t = 1, 12 do
			if kv["Chat_T" .. t .. "_F"] then
				local tf = tostring(kv["Chat_T" .. t .. "_F"])
				if string.find(tf, "^%d+$") then tf = "UO_Chat_UMEGOTHIC_13pt" end
				saveChatStr("ArtemisChat_Tab" .. t .. "_Font", tf)
			end
			if kv["Chat_T" .. t .. "_W"] then saveChatNum("ArtemisChat_Tab" .. t .. "_Wnd", tonumber(kv["Chat_T" .. t .. "_W"]) or 1) end
		end
		if ChatWindow then
			-- R-01-85: Update ChatWindow in-place when split state (ChatWindow2 presence) has not changed
			-- to avoid same-frame DestroyWindow("ChatWindow2") + CreateWindow("ChatWindow2") corruption!
			local wantWin2 = false
			for t = 1, 12 do
				if tonumber(kv["Chat_T" .. t .. "_W"]) == 2 then
					wantWin2 = true
					break
				end
			end
			local hasWin2 = DoesWindowNameExist("ChatWindow2")
			if hasWin2 == wantWin2 and ChatWindow.ApplySavedGeometryForWindow then
				if kv.Chat_Locked ~= nil     then ChatWindow.windowLocked = StrToBool(kv.Chat_Locked, false) end
				if kv.Chat_SizeLocked ~= nil then ChatWindow.sizeLocked   = StrToBool(kv.Chat_SizeLocked, false) end
				if kv.Chat_AutoHide ~= nil   then ChatWindow.autohide     = StrToBool(kv.Chat_AutoHide, false) end
				if kv.Chat_StyleMode ~= nil  then ChatWindow.styleMode    = (tostring(kv.Chat_StyleMode) == "glass") and "glass" or "standard" end
				pcall(ChatWindow.ApplySavedGeometryForWindow, 1, "ChatWindow", 8, -115, 500, 225)
				if hasWin2 then
					pcall(ChatWindow.ApplySavedGeometryForWindow, 2, "ChatWindow2", 8, -360, 420, 190)
				end
			elseif ChatWindow.LoadSettings then
				pcall(ChatWindow.LoadSettings)
			end
			if ChatWindow.RefreshInputBarStyle then
				pcall(ChatWindow.RefreshInputBarStyle)
			end
			if ChatWindow.RefreshAllWindows then
				pcall(ChatWindow.RefreshAllWindows, true)
			end
		end
	end

	-- 14. Hub & Utility Windows (Saved Positions + Display Scales)
	local hubNames = {
		"SettingsWindow",
		"ArtemisMacroWindow",
		"ArtemisAgentWindow",
		"ActionsWindow",
		"ArtemisHotbarPanel",
		"ArtemisEntertainmentHub",
		"ArtemisAnimalLoreWindow",
		"ArtemisPetTrainingWindow",
		"ArtemisVendorSearchWindow",
		"ArtemisVendorResultsWindow",
		"ArtemisChronoClock",
		"ArtemisSystemInfoWindow",
	}
	for _, hw in ipairs(hubNames) do
		if wins[hw] then
			-- Save positions (keep SettingsWindow open while user is clicking inside it!)
			LT.WriteWindowGeometry(hw, wins[hw], {
				applyAnchor = true,
				applyOpen   = (hw == "ArtemisChronoClock" or hw == "ArtemisSystemInfoWindow"),
			})
		end
	end
	if kv.Hub_MacroScale and Artemis.MacroStudio and Artemis.MacroStudio.SetWindowScale then
		pcall(Artemis.MacroStudio.SetWindowScale, tonumber(kv.Hub_MacroScale) or 1.0, true)
	end
	if kv.Hub_AgentScale and Artemis.Agents and Artemis.Agents.SetWindowScale then
		pcall(Artemis.Agents.SetWindowScale, tonumber(kv.Hub_AgentScale) or 1.0)
	end
	if kv.Hub_ActionsScale and ActionsWindow and ActionsWindow.SetScale then
		pcall(ActionsWindow.SetScale, tonumber(kv.Hub_ActionsScale) or 0.85)
	end
	if kv.Hub_LoreScale and Artemis.AnimalLore and Artemis.AnimalLore.SetWindowScale then
		pcall(Artemis.AnimalLore.SetWindowScale, tonumber(kv.Hub_LoreScale) or 1.0)
	end
	if kv.Hub_SettingsScale and Artemis.SettingsMenu and Artemis.SettingsMenu.SetMenuScale then
		pcall(Artemis.SettingsMenu.SetMenuScale, tonumber(kv.Hub_SettingsScale) or 1.0)
	end

	-- 15. Finalize Global UILock State & Deferred Post-Apply Position Verification
	-- NOTE: Do NOT call Bar.SnapshotAllWindowPositions() in the same frame!
	-- In UOSA C++, WindowGetScreenPosition returns pre-anchor stale coordinates until the next render pass,
	-- which would overwrite WindowPositions / Artemis_PaperdollPosX/Y with old coordinates.
	local finalLock = StrToBool(kv.UILock, false)
	Artemis.UILock = finalLock
	if Bar then
		Bar.ViewportLocked = finalLock
		if Interface and Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "ArtemisViewportLocked", finalLock)
		end
		if Bar.RefreshViewportPanelUI then
			pcall(Bar.RefreshViewportPanelUI)
		end
	end
	Artemis._AllowPositionSaveDuringLock = prevAllow

	LT._ApplyPassSeq = (LT._ApplyPassSeq or 0) + 1
	local applySeq = LT._ApplyPassSeq
	if Artemis.Scheduler and Artemis.Scheduler.After then
		Artemis.Scheduler.After(0.25, function()
			if LT._ApplyPassSeq ~= applySeq then return end
			pcall(LT.ReapplyAsyncCharWindows, slot)
		end)
		Artemis.Scheduler.After(0.65, function()
			if LT._ApplyPassSeq ~= applySeq then return end
			pcall(LT.ReapplyAsyncCharWindows, slot)
			if Bar and Bar.SnapshotAllWindowPositions then
				local pAllow = Artemis._AllowPositionSaveDuringLock
				Artemis._AllowPositionSaveDuringLock = true
				pcall(Bar.SnapshotAllWindowPositions)
				Artemis._AllowPositionSaveDuringLock = pAllow
			end
			if UserSettingsChanged then
				if Artemis and Artemis.SanitizeAllMacroAndHotbarTargetTypes then
					pcall(Artemis.SanitizeAllMacroAndHotbarTargetTypes)
				end
				local okU, errU = pcall(UserSettingsChanged)
				if Artemis and Artemis.WriteLogoutTrace then
					local hbCnt = (SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds and #SystemData.Hotbar.HotbarIds) or 0
					local wpCnt = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions and SystemData.Settings.Interface.WindowPositions.Names and #SystemData.Settings.Interface.WindowPositions.Names) or 0
					Artemis.WriteLogoutTrace(string.format("TPL_USC_DEFERRED|ok=%s|err=%s|slot=%s|hbCnt=%d|wpCnt=%d", tostring(okU), tostring(errU or ""), tostring(slotIdx or 0), hbCnt, wpCnt))
				end
			end
		end)
		-- BUG-290: Extra +1.50s pass on initial login so primary backpack opened asynchronously (+0.35s + server RTT) snaps cleanly
		if opts.isInitialLogin == true then
			Artemis.Scheduler.After(1.50, function()
				if LT._ApplyPassSeq ~= applySeq then return end
				pcall(LT.ReapplyAsyncCharWindows, slot)
				if Bar and Bar.SnapshotAllWindowPositions then
					local pAllow = Artemis._AllowPositionSaveDuringLock
					Artemis._AllowPositionSaveDuringLock = true
					pcall(Bar.SnapshotAllWindowPositions)
					Artemis._AllowPositionSaveDuringLock = pAllow
				end
				if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.USER_SETTINGS_UPDATED then
					pcall(BroadcastEvent, SystemData.Events.USER_SETTINGS_UPDATED)
				end
				if UserSettingsChanged then
					if Artemis and Artemis.SanitizeAllMacroAndHotbarTargetTypes then
						pcall(Artemis.SanitizeAllMacroAndHotbarTargetTypes)
					end
					pcall(UserSettingsChanged)
				end
			end)
		end
	end

	LT._LastAppliedSlot = slotIdx

	if type(opts.onAfterLayout) == "function" then
		opts.onAfterLayout(slot, slotIdx)
	end

	if not opts.skipImmediateFlush and UserSettingsChanged then
		if Artemis and Artemis.SanitizeAllMacroAndHotbarTargetTypes then
			pcall(Artemis.SanitizeAllMacroAndHotbarTargetTypes)
		end
		local okU, errU = pcall(UserSettingsChanged)
		if Artemis and Artemis.WriteLogoutTrace then
			local hbCnt = (SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds and #SystemData.Hotbar.HotbarIds) or 0
			local wpCnt = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions and SystemData.Settings.Interface.WindowPositions.Names and #SystemData.Settings.Interface.WindowPositions.Names) or 0
			Artemis.WriteLogoutTrace(string.format("TPL_USC_IMMED|ok=%s|err=%s|slot=%s|hbCnt=%d|wpCnt=%d", tostring(okU), tostring(errU or ""), tostring(slotIdx or 0), hbCnt, wpCnt))
		end
	end

	return true
end

function LT.ApplyFactoryPreset(presetIdx, opts)
	opts = opts or {}
	presetIdx = (tonumber(presetIdx) == 2) and 2 or 1
	local presetSlot = LT.MakeFactoryPresetSlot(presetIdx)
	if not opts.isInitialLogin and not opts.isUndo and LT.CaptureUndoSnapshot then
		pcall(LT.CaptureUndoSnapshot, presetSlot.name, true)
	end
	local ok = LT._ApplyLayoutCore(presetSlot, presetIdx, {
		silent              = opts.silent,
		isInitialLogin      = opts.isInitialLogin,
		isUndo              = opts.isUndo,
		preserveHotbarKeys  = true,
		preserveHotbarItems = true,
		skipUnifiedExtras   = true,
		skipImmediateFlush  = opts.skipImmediateFlush,
	})
	if ok and not opts.silent then
		local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		NotifyUser(
			isEn
				and string.format("Applied default preset '%s' (hotbar icons and keybindings preserved).", tostring(presetSlot.name or ""))
				or string.format("初期推奨プリセット『%s』の配置を適用しました（ホットバーの登録アイコン・キー割当は保持されています）。", tostring(presetSlot.name or "")),
			false
		)
	end
	return ok
end

function LT.IsExistingCharacterProfile()
	local DS = Artemis.DataStore
	-- BUG-327: Detect ONLY pure pre-existing Artemis layout evidence (exclude non-Artemis data such as
	-- legacy multi-hotbars, hotbar items, macros, or Artemis_InitDefaultHotbarIcons_V1 so existing
	-- characters migrating from Default/Pinco/Onion/Cepa UI receive the initial Artemis layout preset
	-- while keeping all their existing hotbar icons, keybindings, and macros intact).
	if DS and DS.LoadBoolean then
		if DS.LoadBoolean("Artemis_InitLoginProfile_V1", false) == true then
			return true, "flag:InitLoginProfile"
		end
	end

	-- Pure pre-existing Artemis window position evidence (excluding positions auto-migrated/synthesized during this boot)
	if Interface and Interface.LoadNumber then
		local migMap = Hotbar and Hotbar._MigratedLegacyPosThisBoot
		local ignoreFreshHb1 = (HotbarSystem and HotbarSystem._CreatedFreshDefaultHotbar == true)
			or (Hotbar and Hotbar._SynthesizedDefaultPosHotbar1ThisBoot == true)
			or (migMap and migMap["Hotbar1"] == true)
		local ignoreFreshHb2 = (migMap and migMap["Hotbar2"] == true)
		if Interface.LoadNumber("ArtemisPosV3_ArtemisPlayerHUD_X", nil) ~= nil then
			return true, "pos:hud"
		end
		if (not ignoreFreshHb1) and Interface.LoadNumber("Hotbar1_ArtemisPosX", nil) ~= nil then
			return true, "pos:hb1"
		end
		if (not ignoreFreshHb2) and Interface.LoadNumber("Hotbar2_ArtemisPosX", nil) ~= nil then
			return true, "pos:hb2"
		end
		local ignoreFreshChat = (ChatWindow and ChatWindow._SynthesizedDefaultPosThisBoot == true)
		if (not ignoreFreshChat) and Interface.LoadNumber("ArtemisChat_Wnd1_X", nil) ~= nil then
			return true, "pos:chat"
		end
	end
	if DS and DS.LoadNumber then
		local ignoreFreshPd = (PaperdollWindow and PaperdollWindow._CreatedDefaultPosThisBoot == true)
		local pdx = DS.LoadNumber("Artemis_PaperdollPosX", -9999)
		local bpx = DS.LoadNumber("Artemis_PrimaryBpPosX", -9999)
		if ((not ignoreFreshPd) and pdx ~= nil and pdx >= 0) or (bpx ~= nil and bpx >= 0) then
			return true, "pos:pd_bp"
		end
	end
	return false, "fresh"
end

-- [BUG-403] Count real user macros excluding Artemis/Pro internal auto-generated runner macros
-- (e.g. StandbyGate_Auto created by RG.Initialize() before EnsureInitialCharacterProfile runs)
function LT.CountUserMacros()
	if not MacroSystemGetNumMacros then return 0 end
	local okCnt, rawCnt = pcall(MacroSystemGetNumMacros)
	local total = (okCnt and tonumber(rawCnt)) or 0
	if total <= 0 then return 0 end

	local barId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local MS = Artemis and Artemis.MacroStudio
	local fallbackInternal = {
		["StandbyGate_Auto"] = true,
		["NinjaBelt_Auto"]   = true,
		["AttackAll_Shared"] = true,
		["AttackAll_Auto"]   = true,
		["ArcaneEquip_Auto"] = true,
		["WWA_Auto"]          = true,
		["NinjaRange_Auto"]   = true,
		["Fukiya_Auto"]        = true,
		["ShurikenBelt_Auto"]  = true,
		["BandageSelf_Auto"]   = true,
		["BandageTarget_Auto"] = true,
	}

	local userCount = 0
	for mIdx = 1, total do
		local isInternal = false
		local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, mIdx)
		if nameW and nameW ~= L"" then
			local nameUtf8 = (Artemis and Artemis.UTF8 and Artemis.UTF8.FromWString and Artemis.UTF8.FromWString(nameW)) or tostring(nameW)
			local trimmed  = string.gsub(tostring(nameUtf8 or ""), "^%s*(.-)%s*$", "%1")
			if fallbackInternal[trimmed] or string.find(trimmed, "^__Artemis") or string.find(trimmed, "^SmartTarget_") then
				isInternal = true
			elseif MS and MS.IsInternalRunnerMacroName and MS.IsInternalRunnerMacroName(trimmed) then
				isInternal = true
			elseif MS and MS.InternalMacroPredicates then
				for _, fn in pairs(MS.InternalMacroPredicates) do
					if type(fn) == "function" then
						local okP, hidden = pcall(fn, mIdx, nameW)
						if okP and hidden == true then
							isInternal = true
							break
						end
					end
				end
			end
		end
		if not isInternal then
			userCount = userCount + 1
		end
	end
	return userCount
end

function LT.EnsureInitialCharacterProfile()
	LT._InitialProfileCheckedThisBoot = true
	local DS = Artemis.DataStore
	if not DS or not DS.LoadBoolean or not DS.SaveBoolean then
		return false
	end
	local isExisting, reason = LT.IsExistingCharacterProfile()
	if isExisting then
		DS.SaveBoolean("Artemis_InitLoginProfile_V1", true)
		if HotbarSystem then
			HotbarSystem._CreatedFreshDefaultHotbar = false
		end
		if Hotbar then
			Hotbar._SynthesizedDefaultPosHotbar1ThisBoot = false
			Hotbar._MigratedLegacyPosThisBoot = {}
		end
		if PaperdollWindow then
			PaperdollWindow._CreatedDefaultPosThisBoot = false
		end
		if ChatWindow then
			ChatWindow._SynthesizedDefaultPosThisBoot = false
		end
		if Artemis and Artemis.Log then
			Artemis.Log("LayoutTemplates: Initial profile skipped (" .. tostring(reason) .. ")")
		end
		if Artemis and Artemis.WriteLogoutTrace then
			pcall(Artemis.WriteLogoutTrace, "INIT_PROFILE|skipped|reason=" .. tostring(reason))
		end
		return false
	end

	DS.SaveBoolean("Artemis_InitLoginProfile_V1", true)

	-- BUG-288: Auto-select factory preset by live resolution (>= 1880x1000 -> Slot 2 [1920x1080], else Slot 1 [1280x720])
	local resW, resH = 0, 0
	if SystemData and SystemData.screenResolution then
		resW = tonumber(SystemData.screenResolution.x) or 0
		resH = tonumber(SystemData.screenResolution.y) or 0
	end
	if (resW <= 0 or resH <= 0) and WindowGetDimensions then
		local okD, rw, rh = pcall(WindowGetDimensions, "Root")
		if okD then
			resW = tonumber(rw) or 0
			resH = tonumber(rh) or 0
		end
	end
	local presetIdx = (resW >= 1880 and resH >= 1000) and 2 or 1

	-- BUG-331 / BUG-403: Measure real user macro count (excluding Pro/RG internal runner macros)
	-- BEFORE applying factory preset so starter macro/hotbar injection is never skipped.
	local prePresetMacros = LT.CountUserMacros()

	-- Brand-new or first-Artemis-login character: apply resolution-matched layout preset while preserving ALL pre-existing hotbar items & keybindings
	LT.ApplyFactoryPreset(presetIdx, {
		silent             = true,
		isInitialLogin     = true,
		skipImmediateFlush = true,
	})

	-- Resolve actual spawned Hotbar 1 & 2 IDs
	local bar1Id = (HotbarSystem and HotbarSystem.STATIC_HOTBAR_ID) or 1
	local bar2Id = nil
	local HM = Artemis.HotbarManager
	if HM and HM.GetHotbarIds then
		local okIds, curIds = pcall(HM.GetHotbarIds)
		if okIds and type(curIds) == "table" then
			if curIds[1] then bar1Id = tonumber(curIds[1]) or bar1Id end
			if curIds[2] then bar2Id = tonumber(curIds[2]) end
		end
	end

	-- BUG-327 / BUG-331 / BUG-403: Separate layout initialization from starter icon + mount-macro injection.
	-- Inject starter actions & "騎乗 / 下馬" ONLY when the character has 0 user macros and an empty Bar 1
	-- (protects experienced migrating characters' existing hotbar setups 100% untouched).
	local numMacros = prePresetMacros
	if numMacros == 0 then
		numMacros = LT.CountUserMacros()
	end
	local bar1Occupied = 0
	if HotbarHasItem then
		for s = 1, 12 do
			local okH, hasIt = pcall(HotbarHasItem, bar1Id, s)
			if okH and hasIt == true then
				bar1Occupied = bar1Occupied + 1
			end
		end
	end

	local starterInjected = false
	if HotbarSystem then
		HotbarSystem._CreatedFreshDefaultHotbar = false
		if numMacros == 0 and bar1Occupied == 0 and HotbarSystem.PopulateInitialHotbarActions then
			pcall(HotbarSystem.PopulateInitialHotbarActions, bar1Id, false, bar2Id, true)
			starterInjected = true
		end
	end
	if Hotbar then
		Hotbar._SynthesizedDefaultPosHotbar1ThisBoot = false
		Hotbar._MigratedLegacyPosThisBoot = {}
	end
	if PaperdollWindow then
		PaperdollWindow._CreatedDefaultPosThisBoot = false
	end
	if ChatWindow then
		ChatWindow._SynthesizedDefaultPosThisBoot = false
	end
	DS.SaveBoolean("Artemis_InitDefaultHotbarIcons_V1", true)
	if Interface and Interface.SaveBoolean then
		pcall(Interface.SaveBoolean, "Artemis_InitDefaultHotbarIcons_V1", true)
	end
	if Artemis and Artemis.Log then
		Artemis.Log(string.format(
			"LayoutTemplates: Initial profile applied -> Preset #%d (%dx%d, starter=%s, macros=%d, bar1Occ=%d)",
			tonumber(presetIdx) or 1, tonumber(resW) or 0, tonumber(resH) or 0,
			tostring(starterInjected), numMacros, bar1Occupied
		))
	end
	if Artemis and Artemis.WriteLogoutTrace then
		pcall(Artemis.WriteLogoutTrace, string.format(
			"INIT_PROFILE|applied|preset=%d|res=%dx%d|starter=%s|macros=%d|bar1Occ=%d",
			tonumber(presetIdx) or 1, tonumber(resW) or 0, tonumber(resH) or 0,
			tostring(starterInjected), numMacros, bar1Occupied
		))
	end
	return true
end

----------------------------------------------------------------
-- 5. Cross-Account 5-Slot Shared Templates Engine (Community Unlocked)
----------------------------------------------------------------
LT.FILE_PRIMARY       = LT.FILE_PRIMARY or "UserInterface/Artemis/artemis_layout_templates.dat"
LT.FILE_FALLBACK      = LT.FILE_FALLBACK or "logs/artemis_layout_templates.dat"
LT.SyncHotbarItems    = (LT.SyncHotbarItems ~= false)
LT.ClearEquipOnApply  = (LT.ClearEquipOnApply ~= false)
LT.SyncMacros         = (LT.SyncMacros ~= false)
LT.SyncAgents         = (LT.SyncAgents ~= false)
LT.Slots              = LT.Slots or nil
LT.ConfirmSaveSlot    = 0
LT.ConfirmSaveExpire  = 0

local function RawUtf8ToW(str)
	if not str then return L"" end
	if type(str) == "wstring" then return str end
	str = tostring(str)
	if str == "" then return L"" end
	if not (wstring and wstring.char) then
		return StringToWString(str)
	end
	local out = L""
	local i = 1
	local len = string.len(str)
	while i <= len do
		local b1 = string.byte(str, i)
		local cp = nil
		if b1 < 0x80 then
			cp = b1
			i = i + 1
		elseif b1 >= 0xC0 and b1 < 0xE0 and (i + 1 <= len) then
			local b2 = string.byte(str, i + 1)
			cp = (b1 - 0xC0) * 64 + (b2 - 0x80)
			i = i + 2
		elseif b1 >= 0xE0 and b1 < 0xF0 and (i + 2 <= len) then
			local b2 = string.byte(str, i + 1)
			local b3 = string.byte(str, i + 2)
			cp = (b1 - 0xE0) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80)
			i = i + 3
		elseif b1 >= 0xF0 and (i + 3 <= len) then
			i = i + 4
		else
			cp = b1
			i = i + 1
		end
		if cp and cp > 0 then
			out = out .. wstring.char(cp)
		end
	end
	return out
end

local function RawWToUtf8(val)
	if val == nil then return "" end
	if type(val) == "string" then return val end
	if Artemis and Artemis.S then
		return Artemis.S(val) or ""
	end
	if WStringToString then
		return WStringToString(val) or ""
	end
	return tostring(val)
end

local function S(val)
	if val == nil then return "" end
	if type(val) == "wstring" then
		if Artemis and Artemis.S then
			return Artemis.S(val) or ""
		end
		return WStringToString(val) or ""
	end
	return tostring(val)
end

local function NotifyUser(msg, isWarn)
	local textW = W(msg)
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, textW, isWarn and 33 or 1152, true)
	end
	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, W("[画面テンプレ] " .. tostring(msg)), SystemData.ChatLogFilters.SYSTEM)
	end
end

local function EscapeToken(str)
	str = tostring(str or "")
	return (string.gsub(str, "([^%w%-%._~])", function(c)
		return string.format("%%%02X", string.byte(c))
	end))
end

local function UnescapeToken(str)
	str = tostring(str or "")
	return (string.gsub(str, "%%(%x%x)", function(hex)
		local n = tonumber(hex, 16)
		return n and string.char(n) or ""
	end))
end

local function SplitByPipe(line)
	local out = {}
	line = tostring(line or "")
	local startPos = 1
	local len = string.len(line)
	while true do
		local p = string.find(line, "|", startPos, true)
		if not p then
			out[#out + 1] = string.sub(line, startPos, len)
			break
		end
		out[#out + 1] = string.sub(line, startPos, p - 1)
		startPos = p + 1
	end
	return out
end

local function NowSec()
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

local function FormatTimestampStr()
	if Interface and Interface.Clock and tonumber(Interface.Clock.YYYY) and tonumber(Interface.Clock.YYYY) > 2000 then
		local c = Interface.Clock
		return string.format(
			"%04d/%02d/%02d %02d:%02d",
			tonumber(c.YYYY) or 2026,
			tonumber(c.MM) or 1,
			tonumber(c.DD) or 1,
			tonumber(c.h) or 0,
			tonumber(c.m) or 0
		)
	end
	return "保存済"
end

local function BoolToStr(b)
	return (b == true) and "1" or "0"
end

local function StrToBool(v, def)
	if v == "1" or v == "true" or v == true then return true end
	if v == "0" or v == "false" or v == false then return false end
	return def == true
end

local function NumOrNil(v)
	local n = tonumber(v)
	return n
end

local function RoundInt(v, fallback)
	local n = tonumber(v)
	if not n then return fallback or 0 end
	return math.floor(n + 0.5)
end

local function FormatFloat(v, fallback)
	local n = tonumber(v)
	if not n then n = fallback or 1.0 end
	return string.format("%.4f", n)
end

local function GetUIScale()
	return (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
end

local function FindWindowPosIndex(alias)
	local wp = SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions
	if wp and wp.Names then
		for i, name in pairs(wp.Names) do
			if name == alias then
				return i, wp
			end
		end
	end
	return nil, wp
end

function LT.CaptureWindowGeometry(realWinName, fallbackScale)
	local exists  = (realWinName and realWinName ~= "" and DoesWindowNameExist(realWinName)) == true
	local showing = exists and (WindowGetShowing(realWinName) == true) or false
	local uiScale = GetUIScale()
	local hasPos  = false
	local x, y, w, h = 0, 0, 0, 0
	local sc = 0

	if exists then
		local dw, dh = WindowGetDimensions(realWinName)
		w = RoundInt(dw, 0)
		h = RoundInt(dh, 0)
		if WindowGetScale then
			local liveSc = tonumber(WindowGetScale(realWinName))
			if liveSc and liveSc > 0 then
				sc = liveSc
			end
		end
	end

	-- 1. Live screen position when window exists & is visible (or placed)
	if exists and showing and WindowGetScreenPosition then
		local sx, sy = WindowGetScreenPosition(realWinName)
		if sx ~= nil and sy ~= nil then
			x = RoundInt((tonumber(sx) or 0) / uiScale, 0)
			y = RoundInt((tonumber(sy) or 0) / uiScale, 0)
			hasPos = true
		end
	end

	-- 2. Saved ArtemisPosV3_<win>_X / Y
	if not hasPos and realWinName and realWinName ~= "" and Interface and Interface.LoadNumber then
		local ax = Interface.LoadNumber("ArtemisPosV3_" .. realWinName .. "_X", nil)
		local ay = Interface.LoadNumber("ArtemisPosV3_" .. realWinName .. "_Y", nil)
		if ax ~= nil and ay ~= nil then
			x = RoundInt(ax, 0)
			y = RoundInt(ay, 0)
			hasPos = true
		end
	end

	-- 3. Native SystemData.Settings.Interface.WindowPositions
	if realWinName and realWinName ~= "" then
		local idx, wp = FindWindowPosIndex(realWinName)
		if idx and wp then
			if not hasPos and wp.WindowPosX and wp.WindowPosY and wp.WindowPosX[idx] ~= nil and wp.WindowPosY[idx] ~= nil then
				x = RoundInt(wp.WindowPosX[idx], 0)
				y = RoundInt(wp.WindowPosY[idx], 0)
				hasPos = true
			end
			if (w <= 0 or h <= 0) and wp.WindowWidth and wp.WindowHeight then
				local ww = tonumber(wp.WindowWidth[idx]) or 0
				local wh = tonumber(wp.WindowHeight[idx]) or 0
				if ww > 0 and wh > 0 then
					w, h = RoundInt(ww, 0), RoundInt(wh, 0)
				end
			end
		end
	end

	if sc <= 0 then
		if realWinName and realWinName ~= "" and Interface and Interface.LoadNumber then
			sc = tonumber(Interface.LoadNumber(realWinName .. "SC", nil)) or 0
		end
	end
	if sc <= 0 then
		sc = tonumber(fallbackScale) or 1.0
	end

	return {
		x      = x,
		y      = y,
		w      = w,
		h      = h,
		scale  = sc,
		open   = showing,
		hasPos = hasPos,
	}
end

function LT.ReadStoreLines()
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return {}
	end
	local logName = "ArtemisLayoutTplReader"
	local function tryLoad(filePath)
		if not filePath or filePath == "" then return {} end
		local out = {}
		pcall(TextLogDestroy, logName)
		pcall(TextLogCreate, logName, 4096)
		pcall(TextLogSetEnabled, logName, true)
		pcall(TextLogLoadFromFile, logName, filePath)
		local okNum, count = pcall(TextLogGetNumEntries, logName)
		if okNum and type(count) == "number" and count > 0 then
			for i = 0, count - 1 do
				local okEntry, _, _, textW = pcall(TextLogGetEntry, logName, i)
				if okEntry and textW and textW ~= L"" then
					out[#out + 1] = WStringToString(textW)
				end
			end
		end
		pcall(TextLogDestroy, logName)
		return out
	end

	local primary = tryLoad(LT.FILE_PRIMARY)
	if #primary > 0 then
		return primary
	end
	return tryLoad(LT.FILE_FALLBACK)
end

function LT.WriteStoreLines(lines)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	local function writeOne(suffix, filePath)
		if not filePath or filePath == "" then return end
		local ln = "ArtemisLayoutTplWriter" .. suffix
		pcall(TextLogDestroy, ln)
		pcall(TextLogCreate, ln, 4096)
		if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, ln, false) end
		if TextLogSetShowLogName then pcall(TextLogSetShowLogName, ln, false) end
		if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, ln, false) end
		pcall(TextLogSetEnabled, ln, true)
		pcall(TextLogClear, ln)
		pcall(TextLogSetIncrementalSaving, ln, true, filePath)
		for i = 1, #lines do
			pcall(TextLogAddEntry, ln, 1, StringToWString(lines[i]))
		end
		pcall(TextLogDestroy, ln)
	end

	writeOne("P", LT.FILE_PRIMARY)
	writeOne("F", LT.FILE_FALLBACK)
	return true
end

function LT.LoadAll(forceReload)
	if LT.Slots ~= nil and not forceReload then
		return LT.Slots
	end

	local slots = {}
	for s = 1, LT.NUM_SLOTS do
		slots[s] = LT.MakeFactoryPresetSlot(s)
	end

	local rawLines = LT.ReadStoreLines()
	local hasAnySavedLine = (#rawLines > 0)
	local slotHadExplicitMeta = {}
	for i = 1, #rawLines do
		local raw = rawLines[i]
		local pos = string.find(raw, "ALT1|", 1, true)
		if pos then
			local payload = string.gsub(string.sub(raw, pos + 5), "[\r\n%s]+$", "")
			local f = SplitByPipe(payload)
			local kind = f[1]
			if kind == "RESET" then
				for s = 1, LT.NUM_SLOTS do
					slots[s] = LT.MakeEmptySlot(s)
				end
			elseif kind == "PREF" then
				local pk, pv = f[2], f[3]
				if pk == "SyncHotbars" then
					LT.SyncHotbars = StrToBool(pv, true)
				elseif pk == "SyncHotbarItems" then
					LT.SyncHotbarItems = StrToBool(pv, true)
				elseif pk == "ClearEquipOnApply" then
					LT.ClearEquipOnApply = StrToBool(pv, true)
				elseif pk == "SyncTheme" then
					LT.SyncTheme = StrToBool(pv, true)
				elseif pk == "SyncMacros" then
					LT.SyncMacros = StrToBool(pv, true)
				elseif pk == "SyncAgents" then
					LT.SyncAgents = StrToBool(pv, true)
				end
			elseif kind == "SLOT" then
				local sIdx = tonumber(f[2]) or 0
				local sub  = f[3]
				local slot = slots[sIdx]
				if slot then
					if sub == "META" then
						slotHadExplicitMeta[sIdx] = true
						slot.hasData = StrToBool(f[4], false)
						local nm = UnescapeToken(f[5] or "")
						if nm ~= "" then slot.name = nm end
						local sm = UnescapeToken(f[6] or "")
						if sm ~= "" then slot.summary = sm end
						slot.savedAt = UnescapeToken(f[7] or "")
						if slot.hasData then
							slot.kv      = {}
							slot.wins    = {}
							slot.mos     = {}
							slot.hotbars = {}
						end
					elseif sub == "KV" then
						local k = f[4] or ""
						if k ~= "" then
							slot.kv[k] = UnescapeToken(f[5] or "")
						end
					elseif sub == "WIN" then
						local wk = f[4] or ""
						if wk ~= "" then
							slot.wins[wk] = {
								x      = tonumber(f[5]) or 0,
								y      = tonumber(f[6]) or 0,
								w      = tonumber(f[7]) or 0,
								h      = tonumber(f[8]) or 0,
								scale  = tonumber(f[9]) or 1.0,
								open   = StrToBool(f[10], false),
								hasPos = StrToBool(f[11], true),
							}
						end
					elseif sub == "MOS" then
						local mIdx = tonumber(f[4]) or 0
						if mIdx > 0 then
							slot.mos[mIdx] = {
								id            = tonumber(f[5]) or mIdx,
								name          = UnescapeToken(f[6] or "移動ターゲット"),
								noto          = tostring(f[7] or "1111111110000110011011100"),
								locked        = StrToBool(f[8], false),
								collapsed     = StrToBool(f[9], false),
								sortByDist    = StrToBool(f[10], false),
								maxLimit      = tonumber(f[11]) or 10,
								showFollowers = StrToBool(f[12], false),
								enabled       = StrToBool(f[13], true),
								x             = tonumber(f[14]) or 20,
								y             = tonumber(f[15]) or 320,
								scalePct      = tonumber(f[16]) or 100,
								borderColor   = tonumber(f[17]) or 1,
							}
						end
					elseif sub == "HB" then
						local hIdx = tonumber(f[4]) or 0
						if hIdx > 0 then
							local prevHb = slot.hotbars[hIdx]
							slot.hotbars[hIdx] = {
								origId         = tonumber(f[5]) or hIdx,
								x              = tonumber(f[6]) or 40,
								y              = tonumber(f[7]) or 900,
								w              = tonumber(f[8]) or 548,
								h              = tonumber(f[9]) or 44,
								slots          = tonumber(f[10]) or 12,
								isVertical     = StrToBool(f[11], false),
								scale          = tonumber(f[12]) or 1.0,
								locked         = StrToBool(f[13], false),
								lockWithHandle = StrToBool(f[14], false),
								isBlockbar     = StrToBool(f[15], false),
								closed         = StrToBool(f[16], false),
								keys           = (prevHb and prevHb.keys) or {},
								keyDisps       = (prevHb and prevHb.keyDisps) or {},
								items          = (prevHb and prevHb.items) or {},
							}
						end
					elseif sub == "HBK" then
						local hIdx    = tonumber(f[4]) or 0
						local slotNum = tonumber(f[5]) or 0
						local keyStr  = UnescapeToken(f[6] or "")
						local dispStr = UnescapeToken(f[7] or "")
						if hIdx > 0 and slotNum >= 1 and slotNum <= 12 and keyStr ~= "" then
							if not slot.hotbars[hIdx] then
								slot.hotbars[hIdx] = {
									origId = hIdx, x = 40, y = 900, w = 548, h = 44,
									slots = 12, isVertical = false, scale = 1.0,
									locked = false, lockWithHandle = false, isBlockbar = false, closed = false,
									keys = {}, keyDisps = {}, items = {},
								}
							end
							slot.hotbars[hIdx].keys     = slot.hotbars[hIdx].keys or {}
							slot.hotbars[hIdx].keyDisps = slot.hotbars[hIdx].keyDisps or {}
							slot.hotbars[hIdx].keys[slotNum]     = keyStr
							slot.hotbars[hIdx].keyDisps[slotNum] = (dispStr ~= "") and dispStr or keyStr
						end
					elseif sub == "HBSLOT" then
						local hIdx    = tonumber(f[4]) or 0
						local slotNum = tonumber(f[5]) or 0
						local kindTag = f[6] or ""
						if hIdx > 0 and slotNum >= 1 and slotNum <= 12 and kindTag ~= "" then
							if not slot.hotbars[hIdx] then
								slot.hotbars[hIdx] = {
									origId = hIdx, x = 40, y = 900, w = 548, h = 44,
									slots = 12, isVertical = false, scale = 1.0,
									locked = false, lockWithHandle = false, isBlockbar = false, closed = false,
									keys = {}, keyDisps = {}, items = {},
								}
							end
							slot.hotbars[hIdx].items = slot.hotbars[hIdx].items or {}
							slot.hotbars[hIdx].items[slotNum] = {
								kind       = kindTag,
								actType    = tonumber(f[7]) or 0,
								actId      = tonumber(f[8]) or 0,
								iconId     = tonumber(f[9]) or 0,
								objType    = tonumber(f[10]) or 0,
								hueId      = tonumber(f[11]) or 0,
								targetType = (f[12] ~= nil and f[12] ~= "") and tonumber(f[12]) or nil,
								macroName  = UnescapeToken(f[13] or ""),
								speech     = UnescapeToken(f[14] or ""),
							}
						end
					elseif sub == "HBM" then
						local mIdx = tonumber(f[4]) or 0
						if mIdx > 0 then
							slot.hbMacros = slot.hbMacros or {}
							slot.hbMacros[mIdx] = {
								name          = UnescapeToken(f[5] or ""),
								iconId        = tonumber(f[6]) or 0,
								repeatEnabled = (f[7] == "1"),
								docChunks     = {},
								docRaw        = "",
							}
						end
					elseif sub == "HBMC" then
						local mIdx = tonumber(f[4]) or 0
						local cIdx = tonumber(f[5]) or 0
						if mIdx > 0 and cIdx > 0 then
							slot.hbMacros = slot.hbMacros or {}
							slot.hbMacros[mIdx] = slot.hbMacros[mIdx] or {
								name          = "",
								iconId        = 0,
								repeatEnabled = false,
								docChunks     = {},
								docRaw        = "",
							}
							slot.hbMacros[mIdx].docChunks = slot.hbMacros[mIdx].docChunks or {}
							slot.hbMacros[mIdx].docChunks[cIdx] = f[6] or ""
						end
					end
				end
			end
		end
	end

	-- R-01-93: Reassemble chunked embedded template macros
	for s = 1, LT.NUM_SLOTS do
		local sl = slots[s]
		if sl and type(sl.hbMacros) == "table" then
			local compacted = {}
			for mIdx, me in pairs(sl.hbMacros) do
				if type(me) == "table" and type(me.name) == "string" and me.name ~= "" then
					if type(me.docChunks) == "table" and #me.docChunks > 0 then
						me.docRaw = UnescapeToken(table.concat(me.docChunks, ""))
					end
					me.docChunks = nil
					compacted[#compacted + 1] = me
				end
			end
			sl.hbMacros = compacted
		end
	end

	-- Ensure Slot 1 (1280x720) & Slot 2 (1920x1080) always fall back to built-in factory presets when empty
	for s = 1, 2 do
		if not slots[s] or not slots[s].hasData then
			slots[s] = LT.MakeFactoryPresetSlot(s)
		end
	end

	LT.Slots = slots
	if not hasAnySavedLine then
		pcall(LT.SaveAll)
	end
	return LT.Slots
end

function LT.SaveAll()
	local slots = LT.LoadAll(false)
	local lines = {
		"ALT1|RESET",
		"ALT1|PREF|SyncHotbars|" .. BoolToStr(LT.SyncHotbars ~= false),
		"ALT1|PREF|SyncHotbarItems|" .. BoolToStr(LT.SyncHotbarItems ~= false),
		"ALT1|PREF|ClearEquipOnApply|" .. BoolToStr(LT.ClearEquipOnApply ~= false),
		"ALT1|PREF|SyncTheme|" .. BoolToStr(LT.SyncTheme ~= false),
		"ALT1|PREF|SyncMacros|" .. BoolToStr(LT.SyncMacros ~= false),
		"ALT1|PREF|SyncAgents|" .. BoolToStr(LT.SyncAgents ~= false),
	}

	for sIdx = 1, LT.NUM_SLOTS do
		local slot = slots[sIdx] or LT.MakeEmptySlot(sIdx)
		lines[#lines + 1] = string.format(
			"ALT1|SLOT|%d|META|%s|%s|%s|%s",
			sIdx,
			BoolToStr(slot.hasData),
			EscapeToken(slot.name or LT.DEFAULT_NAMES[sIdx]),
			EscapeToken(slot.summary or ""),
			EscapeToken(slot.savedAt or "")
		)

		if slot.hasData then
			local kvKeys = {}
			for k, _ in pairs(slot.kv or {}) do
				kvKeys[#kvKeys + 1] = k
			end
			table.sort(kvKeys)
			for _, k in ipairs(kvKeys) do
				lines[#lines + 1] = string.format(
					"ALT1|SLOT|%d|KV|%s|%s",
					sIdx,
					k,
					EscapeToken(tostring(slot.kv[k] or ""))
				)
			end

			local winKeys = {}
			for wk, _ in pairs(slot.wins or {}) do
				winKeys[#winKeys + 1] = wk
			end
			table.sort(winKeys)
			for _, wk in ipairs(winKeys) do
				local w = slot.wins[wk]
				lines[#lines + 1] = string.format(
					"ALT1|SLOT|%d|WIN|%s|%d|%d|%d|%d|%s|%s|%s",
					sIdx,
					wk,
					RoundInt(w.x, 0),
					RoundInt(w.y, 0),
					RoundInt(w.w, 0),
					RoundInt(w.h, 0),
					FormatFloat(w.scale, 1.0),
					BoolToStr(w.open),
					BoolToStr(w.hasPos ~= false)
				)
			end

			for mIdx = 1, #(slot.mos or {}) do
				local d = slot.mos[mIdx]
				if d then
					lines[#lines + 1] = string.format(
						"ALT1|SLOT|%d|MOS|%d|%d|%s|%s|%s|%s|%s|%d|%s|%s|%d|%d|%d|%d",
						sIdx,
						mIdx,
						RoundInt(d.id, mIdx),
						EscapeToken(d.name or "移動ターゲット"),
						tostring(d.noto or "1111111110000110011011100"),
						BoolToStr(d.locked),
						BoolToStr(d.collapsed),
						BoolToStr(d.sortByDist),
						RoundInt(d.maxLimit, 10),
						BoolToStr(d.showFollowers),
						BoolToStr(d.enabled ~= false),
						RoundInt(d.x, 20),
						RoundInt(d.y, 320),
						RoundInt(d.scalePct, 100),
						RoundInt(d.borderColor, 1)
					)
				end
			end

			for hIdx = 1, #(slot.hotbars or {}) do
				local hb = slot.hotbars[hIdx]
				if hb then
					lines[#lines + 1] = string.format(
						"ALT1|SLOT|%d|HB|%d|%d|%d|%d|%d|%d|%d|%s|%s|%s|%s|%s|%s",
						sIdx,
						hIdx,
						RoundInt(hb.origId, hIdx),
						RoundInt(hb.x, 40),
						RoundInt(hb.y, 900),
						RoundInt(hb.w, 548),
						RoundInt(hb.h, 44),
						RoundInt(hb.slots, 12),
						BoolToStr(hb.isVertical),
						FormatFloat(hb.scale, 1.0),
						BoolToStr(hb.locked),
						BoolToStr(hb.lockWithHandle),
						BoolToStr(hb.isBlockbar),
						BoolToStr(hb.closed)
					)
					if type(hb.keys) == "table" then
						for bSlot = 1, 12 do
							local kStr = hb.keys[bSlot]
							if kStr and kStr ~= "" then
								local dStr = (type(hb.keyDisps) == "table" and hb.keyDisps[bSlot] and hb.keyDisps[bSlot] ~= "")
									and hb.keyDisps[bSlot]
									or kStr
								lines[#lines + 1] = string.format(
									"ALT1|SLOT|%d|HBK|%d|%d|%s|%s",
									sIdx,
									hIdx,
									bSlot,
									EscapeToken(kStr),
									EscapeToken(dStr)
								)
							end
						end
					end
					if type(hb.items) == "table" then
						for bSlot = 1, 12 do
							local it = hb.items[bSlot]
							if it and it.kind and it.kind ~= "" then
								lines[#lines + 1] = string.format(
									"ALT1|SLOT|%d|HBSLOT|%d|%d|%s|%d|%d|%d|%d|%d|%s|%s|%s",
									sIdx,
									hIdx,
									bSlot,
									tostring(it.kind),
									RoundInt(it.actType, 0),
									RoundInt(it.actId, 0),
									RoundInt(it.iconId, 0),
									RoundInt(it.objType, 0),
									RoundInt(it.hueId, 0),
									(it.targetType ~= nil) and tostring(RoundInt(it.targetType, 0)) or "",
									EscapeToken(it.macroName or ""),
									EscapeToken(it.speech or "")
								)
							end
						end
					end
				end
			end
			-- R-01-93: Persist template-embedded hotbar user macros as pure-ASCII 360-char chunks
			if type(slot.hbMacros) == "table" and #slot.hbMacros > 0 then
				local CHUNK_LEN = 360
				for mIdx = 1, #slot.hbMacros do
					local me = slot.hbMacros[mIdx]
					if type(me) == "table" and type(me.name) == "string" and me.name ~= "" then
						lines[#lines + 1] = string.format(
							"ALT1|SLOT|%d|HBM|%d|%s|%d|%s",
							sIdx,
							mIdx,
							EscapeToken(me.name),
							RoundInt(me.iconId, 0),
							(me.repeatEnabled == true) and "1" or "0"
						)
						local escDoc = EscapeToken(me.docRaw or "")
						local docLen = string.len(escDoc)
						if docLen > 0 then
							local cIdx = 0
							for pos = 1, docLen, CHUNK_LEN do
								cIdx = cIdx + 1
								lines[#lines + 1] = string.format(
									"ALT1|SLOT|%d|HBMC|%d|%d|%s",
									sIdx,
									mIdx,
									cIdx,
									string.sub(escDoc, pos, math.min(docLen, pos + CHUNK_LEN - 1))
								)
							end
						end
					end
				end
			end
		end
	end

	return LT.WriteStoreLines(lines)
end

function LT.GetSlot(slotIdx)
	local slots = LT.LoadAll(false)
	return slots[tonumber(slotIdx) or 1] or LT.MakeEmptySlot(tonumber(slotIdx) or 1)
end

function LT.SetSyncHotbars(flag)
	LT.LoadAll(false)
	LT.SyncHotbars = (flag == true)
	LT.SaveAll()
end

function LT.SetSyncHotbarItems(flag)
	LT.LoadAll(false)
	LT.SyncHotbarItems = (flag == true)
	LT.SaveAll()
end

function LT.SetClearEquipOnApply(flag)
	LT.LoadAll(false)
	LT.ClearEquipOnApply = (flag == true)
	LT.SaveAll()
end

function LT.SetSyncTheme(flag)
	LT.LoadAll(false)
	LT.SyncTheme = (flag == true)
	LT.SaveAll()
end

function LT.SetSyncMacros(flag)
	LT.LoadAll(false)
	LT.SyncMacros = (flag == true)
	LT.SaveAll()
end

function LT.SetSyncAgents(flag)
	LT.LoadAll(false)
	LT.SyncAgents = (flag == true)
	LT.SaveAll()
end

function LT.IsSaveConfirmArmed(slotIdx)
	if LT.ConfirmSaveSlot ~= slotIdx then
		return false
	end
	if LT.ConfirmSaveExpire > 0 and NowSec() > LT.ConfirmSaveExpire then
		LT.ConfirmSaveSlot = 0
		return false
	end
	return true
end

function LT.PromptRenameSlot(slotIdx, onDone)
	slotIdx = tonumber(slotIdx) or 1
	local slot = LT.GetSlot(slotIdx)
	if not RenameWindow or not RenameWindow.Create then
		NotifyUser("名前変更ダイアログを利用できません。", true)
		return
	end
	RenameWindow.Create({
		title        = W(string.format("テンプレート %d の名前変更", slotIdx)),
		subtitle     = W("用途が分かりやすい名前を入力してください（例: 1920戦闘用 / 生産用 / 2アカ窓用）:"),
		text         = W(slot.name or LT.DEFAULT_NAMES[slotIdx]),
		maxChars     = 24,
		id           = slotIdx,
		callfunction = function(_, enteredW)
			local clean = string.gsub(S(enteredW), "^%s*(.-)%s*$", "%1")
			if clean == "" then
				clean = LT.DEFAULT_NAMES[slotIdx]
			end
			LT.LoadAll(true)
			local target = LT.GetSlot(slotIdx)
			target.name = clean
			LT.SaveAll()
			NotifyUser(string.format("スロット %d の名前を『%s』に変更しました。", slotIdx, clean), false)
			if type(onDone) == "function" then
				pcall(onDone)
			end
		end,
	})
end

----------------------------------------------------------------
-- 4. Snapshot Current Screen Layout & Scales into Slot 1..3
----------------------------------------------------------------
function LT.CaptureSnapshotIntoSlot(slot, captureOpts)
	local forUndo = (type(captureOpts) == "table" and captureOpts.forUndo == true)
	local kv      = {}
	local wins    = {}
	local mosList = {}
	local hbList  = {}

	-- Flush live positions first (temporarily allowing position save even if UILock is ON)
	local prevAllow = Artemis._AllowPositionSaveDuringLock
	Artemis._AllowPositionSaveDuringLock = true
	if Artemis.ControlBar and Artemis.ControlBar.SnapshotAllWindowPositions then
		pcall(Artemis.ControlBar.SnapshotAllWindowPositions)
	end
	if ChatWindow and ChatWindow.SaveSettings then
		pcall(ChatWindow.SaveSettings)
	end
	Artemis._AllowPositionSaveDuringLock = prevAllow

	-- 1. Viewport & Global Lock / Snap / Clamp / Wheel
	local Bar = Artemis.ControlBar
	local res = (SystemData and SystemData.Settings and SystemData.Settings.Resolution) or {}
	local sw  = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
	local sh  = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
	kv.ScreenResW        = tostring(sw)
	kv.ScreenResH        = tostring(sh)
	kv.ViewportPresetId  = tostring((Bar and Bar.CurrentPresetId) or "full")
	kv.ViewportAnchorId  = tostring((Bar and Bar.CurrentAnchorId) or "topleft")
	kv.TopBarOffset       = BoolToStr(Bar and Bar.TopBarOffsetEnabled)
	kv.ShowViewportBorder = BoolToStr((not Bar) or (Bar.ShowViewportBorder ~= false))
	kv.ShowViewportGuide  = BoolToStr(Bar and Bar.ShowViewportGuide)
	kv.ViewportEnabled   = BoolToStr(res.viewportEnabled ~= false)
	kv.ViewportSizeX     = FormatFloat(res.viewportSize and res.viewportSize.x, 1.0)
	kv.ViewportSizeY     = FormatFloat(res.viewportSize and res.viewportSize.y, 1.0)
	kv.ViewportPosX      = FormatFloat(res.viewportPos and res.viewportPos.x, 0.0)
	kv.ViewportPosY      = FormatFloat(res.viewportPos and res.viewportPos.y, 0.0)
	kv.UILock            = BoolToStr(Artemis.UILock == true)
	kv.SnapEnabled       = BoolToStr((Interface and Interface.EnableSnapping) ~= false)
	kv.ClampToScreen     = BoolToStr(Artemis.ClampToScreen == true)
	if Artemis.SettingsMenu and Artemis.SettingsMenu.GetMouseWheelMode then
		kv.MouseWheelMode = tostring(Artemis.SettingsMenu.GetMouseWheelMode() or "lock")
	end

	-- 2. Theme Settings
	local TM = Artemis.Theme
	if TM then
		kv.ThemePresetId       = tostring(TM.CurrentPresetId or "blue")
		kv.ThemeBgOpacity      = FormatFloat(TM.BgOpacity, 0.92)
		kv.ThemeSpotlight      = BoolToStr(TM.SpotlightEnabled ~= false)
		kv.ThemeBorderContrast = FormatFloat(TM.BorderContrast, 1.0)
	end

	-- 3. ControlBar & SystemMonitor
	wins.ControlBar = LT.CaptureWindowGeometry("ArtemisControlBar", 1.0)
	if Bar then
		if Bar.GetDockMode then
			kv.ControlBarDockMode = tostring(Bar.GetDockMode())
		end
		if Bar.GetBarVisible then
			kv.ControlBar_Visible = BoolToStr(Bar.GetBarVisible())
		end
		if Bar.GetIconOnlyMode then
			kv.ControlBar_IconOnly = BoolToStr(Bar.GetIconOnlyMode())
		end
		if type(Bar.ItemDefs) == "table" and Bar.IsItemShown then
			for _, def in ipairs(Bar.ItemDefs) do
				if def and def.id then
					kv["ControlBar_Show_" .. tostring(def.id)] = BoolToStr(Bar.IsItemShown(def.id))
				end
			end
		end
	end
	local Mon = Artemis.SystemMonitor
	if Mon then
		local monScalePct = (Mon.GetSavedScalePct and Mon.GetSavedScalePct()) or 95
		local monOpPct    = (Mon.GetSavedOpacityPct and Mon.GetSavedOpacityPct())
		if monOpPct == nil then monOpPct = -1 end
		wins.SystemMonitor = LT.CaptureWindowGeometry(Mon.WindowName or "ArtemisSystemMonitor", monScalePct / 100.0)
		kv.SysMon_ScalePct   = tostring(RoundInt(monScalePct, 95))
		kv.SysMon_OpacityPct = tostring(RoundInt(monOpPct, -1))
		kv.SysMon_Visible    = BoolToStr(DoesWindowNameExist(Mon.WindowName or "ArtemisSystemMonitor") and WindowGetShowing(Mon.WindowName or "ArtemisSystemMonitor"))
		kv.SysMon_Layout     = tostring((Mon.LoadStr and Mon.LoadStr(Mon.LAYOUT_KEY, "horiz")) or "horiz")
		kv.SysMon_Frameless  = BoolToStr(Mon.LoadBool and Mon.LoadBool(Mon.FRAMELESS_KEY, false))
		kv.SysMon_PosLocked  = BoolToStr(Mon.LoadBool and Mon.LoadBool(Mon.POS_LOCK_KEY, false))
		if type(Mon.Gauges) == "table" then
			for _, g in ipairs(Mon.Gauges) do
				if g and g.id then
					local gEn = (Mon.IsGaugeEnabled and Mon.IsGaugeEnabled(g.id))
					if gEn == nil then gEn = (g.defaultEnabled == true) end
					kv["SysMon_G_" .. tostring(g.id)] = BoolToStr(gEn)
				end
			end
		end
	end

	-- 4. MapWindow & SubMapWindow
	if MapWindow then
		wins.MapWindow = LT.CaptureWindowGeometry("MapWindow", 1.0)
		kv.Map_SizeMode       = tostring(MapWindow.SizeMode or (Artemis.DataStore and Artemis.DataStore.LoadString and Artemis.DataStore.LoadString("MapSizeMode", "Mini")) or "Mini")
		kv.Map_Tilt           = BoolToStr(MapWindow.Tilt == true)
		kv.Map_CenterOnPlayer = BoolToStr(MapWindow.CenterOnPlayer ~= false)
		kv.Map_ClickThrough   = BoolToStr(MapWindow.ClickThrough == true)
		kv.Map_AutoWarShrink  = "0"
		kv.Map_ShowPinLabels  = BoolToStr(MapWindow.ShowPinLabels ~= false)
		kv.Map_TextSizeLevel  = tostring(RoundInt(MapWindow.TextSizeLevel or 2, 2))
		if MapWindow.WindowWidth and MapWindow.WindowHeight then
			kv.Map_Width  = tostring(RoundInt(MapWindow.WindowWidth, 260))
			kv.Map_Height = tostring(RoundInt(MapWindow.WindowHeight, 260))
		end
		if MapWindow.ZoomLevel ~= nil then
			kv.Map_ZoomLevel = tostring(tonumber(MapWindow.ZoomLevel) or 0)
		end
		wins.SubMapWindow = LT.CaptureWindowGeometry("ArtemisSubMapWindow", 1.0)
		kv.SubMap_Mode    = tostring(MapWindow.SubMapMode or (Artemis.DataStore and Artemis.DataStore.LoadString and Artemis.DataStore.LoadString("SubMap_Mode", "world")) or "world")
	end

	-- 5. Paperdoll, Status Prop, Skills, SkillsTracker & CharacterAbilities
	local pid = LT.GetCurrentPlayerId()
	local pdWin = (pid > 0) and ("PaperdollWindow" .. tostring(pid)) or ""
	local pdScale = (PaperdollWindow and PaperdollWindow.GetWindowScale and PaperdollWindow.GetWindowScale()) or 1.0
	local pdAvScale = (PaperdollWindow and PaperdollWindow.GetAvatarScale and PaperdollWindow.GetAvatarScale()) or 0.75
	wins.CHAR_PD       = LT.CaptureWindowGeometry(pdWin, pdScale)
	if (not wins.CHAR_PD.hasPos) and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local sx = Artemis.DataStore.LoadNumber("Artemis_PaperdollPosX", -9999)
		local sy = Artemis.DataStore.LoadNumber("Artemis_PaperdollPosY", -9999)
		if sx >= 0 and sy >= 0 then
			wins.CHAR_PD.x      = RoundInt(sx, 0)
			wins.CHAR_PD.y      = RoundInt(sy, 0)
			wins.CHAR_PD.hasPos = true
			if wins.CHAR_PD.w <= 0 then wins.CHAR_PD.w = 360 end
			if wins.CHAR_PD.h <= 0 then wins.CHAR_PD.h = 560 end
		end
	end
	kv.PD_WindowScale  = FormatFloat(pdScale, 1.0)
	kv.PD_AvatarScale  = FormatFloat(pdAvScale, 0.75)

	wins.ArtemisPropWindow   = LT.CaptureWindowGeometry("ArtemisPropWindow", 1.0)
	wins.ArtemisSkillsWindow = LT.CaptureWindowGeometry("ArtemisSkillsWindow", 1.0)
	wins.SkillsWindow        = LT.CaptureWindowGeometry("SkillsWindow", 1.0)
	wins.CharacterAbilities  = LT.CaptureWindowGeometry("CharacterAbilities", 1.0)
	local stScale = (SkillsTracker and SkillsTracker.GetWindowScale and SkillsTracker.GetWindowScale()) or 1.0
	wins.SkillsTracker       = LT.CaptureWindowGeometry("SkillsTrackerWindow", stScale)
	if SkillsTracker then
		kv.ST_ShowAll   = BoolToStr(SkillsTracker.ShowAllMySkills == true)
		kv.ST_PosLocked = BoolToStr(Interface and Interface.LoadBoolean and Interface.LoadBoolean("SkillsTracker_PosLocked", false))
		kv.ST_Frameless = BoolToStr(Interface and Interface.LoadBoolean and Interface.LoadBoolean("SkillsTracker_Frameless", false))
		kv.ST_Scale     = FormatFloat(stScale, 1.0)
	end

	-- 6. Primary Character Backpack & Container Defaults
	local bpId    = LT.GetCurrentBackpackId()
	local bpWin   = (bpId > 0) and ("ContainerWindow_" .. tostring(bpId)) or ""
	local bpScale = (bpId > 0 and ContainerWindow and ContainerWindow.GetContainerScale and ContainerWindow.GetContainerScale(bpId)) or 1.0
	wins.CHAR_BP  = LT.CaptureWindowGeometry(bpWin, bpScale)
	if (not wins.CHAR_BP.hasPos) and bpId > 0 and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local bx = Artemis.DataStore.LoadNumber("Artemis_BagPosV2X_" .. tostring(bpId), -9999)
		local by = Artemis.DataStore.LoadNumber("Artemis_BagPosV2Y_" .. tostring(bpId), -9999)
		if bx >= 0 and by >= 0 then
			wins.CHAR_BP.x      = RoundInt(bx, 0)
			wins.CHAR_BP.y      = RoundInt(by, 0)
			wins.CHAR_BP.hasPos = true
		end
	end
	if Artemis.DataStore and Artemis.DataStore.LoadNumber then
		kv.Cnt_DefScale    = FormatFloat(Artemis.DataStore.LoadNumber("Artemis_DefaultBagScale", 1.0), 1.0)
		kv.Cnt_CorpseBaseX = tostring(RoundInt(Artemis.DataStore.LoadNumber("Artemis_CorpseBasePosX", 140), 140))
		kv.Cnt_CorpseBaseY = tostring(RoundInt(Artemis.DataStore.LoadNumber("Artemis_CorpseBasePosY", 120), 120))
		kv.Cnt_WorldBagBaseX = tostring(RoundInt(Artemis.DataStore.LoadNumber("Artemis_WorldBagBasePosX", 100), 100))
		kv.Cnt_WorldBagBaseY = tostring(RoundInt(Artemis.DataStore.LoadNumber("Artemis_WorldBagBasePosY", 100), 100))
	end
	if ContainerWindow then
		local bpMode = (bpId > 0 and ContainerWindow.HybridModes and ContainerWindow.HybridModes[bpId])
			or (bpId > 0 and Artemis.DataStore and Artemis.DataStore.LoadString and Artemis.DataStore.LoadString("Artemis_BagMode_" .. tostring(bpId), ""))
			or (ContainerWindow.GetDefaultMode and ContainerWindow.GetDefaultMode(false))
			or "SA_Grid"
		if bpMode == "" then
			bpMode = (ContainerWindow.GetDefaultMode and ContainerWindow.GetDefaultMode(false)) or "SA_Grid"
		end
		kv.BP_Mode      = tostring(bpMode)
		kv.Cnt_DefMode  = tostring((ContainerWindow.GetDefaultMode and ContainerWindow.GetDefaultMode(false)) or "SA_Grid")
		kv.Cnt_CrpMode  = tostring((ContainerWindow.GetDefaultMode and ContainerWindow.GetDefaultMode(true)) or "SA_Grid")
		if bpId > 0 then
			if ContainerWindow.GetSavedGridDimensions then
				local gc, gr = ContainerWindow.GetSavedGridDimensions(bpId)
				if gc and gr then
					kv.BP_GridCols = tostring(RoundInt(gc, 5))
					kv.BP_GridRows = tostring(RoundInt(gr, 5))
				end
			end
			if ContainerWindow.GetSavedListDimensions then
				local lw, lh = ContainerWindow.GetSavedListDimensions(bpId)
				if lw and lh then
					kv.BP_ListW = tostring(RoundInt(lw, 300))
					kv.BP_ListH = tostring(RoundInt(lh, 360))
				end
			end
			if ContainerWindow.IsSplitEnabled then
				kv.BP_SplitEnabled = BoolToStr(ContainerWindow.IsSplitEnabled(bpId))
			end
			if ContainerWindow.GetSplitTopRows then
				kv.BP_SplitTopRows = tostring(RoundInt(ContainerWindow.GetSplitTopRows(bpId), 2))
			end
			local szL = (ContainerWindow.SizeLocks and ContainerWindow.SizeLocks[bpId] ~= nil)
				and (ContainerWindow.SizeLocks[bpId] == true)
				or (Artemis.DataStore and Artemis.DataStore.LoadBoolean and Artemis.DataStore.LoadBoolean("Artemis_BagSizeLock_" .. tostring(bpId), false) == true)
			local psL = (ContainerWindow.PosLocks and ContainerWindow.PosLocks[bpId] ~= nil)
				and (ContainerWindow.PosLocks[bpId] == true)
				or (Artemis.DataStore and Artemis.DataStore.LoadBoolean and Artemis.DataStore.LoadBoolean("Artemis_BagPosLock_" .. tostring(bpId), false) == true)
			local arL = (ContainerWindow.ArtLocks and ContainerWindow.ArtLocks[bpId] ~= nil)
				and (ContainerWindow.ArtLocks[bpId] == true)
				or (Artemis.DataStore and Artemis.DataStore.LoadBoolean and Artemis.DataStore.LoadBoolean("Artemis_BagArtLock_" .. tostring(bpId), false) == true)
			kv.BP_SizeLock = BoolToStr(szL)
			kv.BP_PosLock  = BoolToStr(psL)
			kv.BP_ArtLock  = BoolToStr(arL)
		end
	end

	-- 7. PlayerHUD ("ArtemisPlayerHUD")
	local PHUD = Artemis.PlayerHUD
	local phudPct = (PHUD and PHUD.GetSavedScalePct and PHUD.GetSavedScalePct()) or 100
	wins.PlayerHUD            = LT.CaptureWindowGeometry("ArtemisPlayerHUD", phudPct / 100.0)
	kv.PlayerHUD_ScalePct     = tostring(RoundInt(phudPct, 100))
	kv.PlayerHUD_FrameCol     = tostring((PHUD and PHUD.GetFrameColorMode and PHUD.GetFrameColorMode()) or "both")
	kv.PlayerHUD_LayoutMode   = tostring((PHUD and PHUD.GetLayoutMode and PHUD.GetLayoutMode()) or "standard_slots")
	kv.PlayerHUD_ShowPortrait = BoolToStr((PHUD and PHUD.GetShowPortrait and PHUD.GetShowPortrait()) ~= false)

	-- 8. CombatHUD, TargetWindow, AdvancedBuff, MobileHealthBar & OverheadText
	local CH = Artemis.CombatHUD
	local tgtPct = (CH and CH.GetSetting and tonumber(CH.GetSetting("TargetHUDScalePct"))) or 100
	wins.TargetWindow     = LT.CaptureWindowGeometry("TargetWindow", tgtPct / 100.0)
	kv.ShowTargetHUD      = BoolToStr((CH and CH.GetSetting and CH.GetSetting("ShowTargetHUD")) ~= false)
	kv.TargetHUDScalePct  = tostring(RoundInt(tgtPct, 100))
	kv.TargetLocked       = BoolToStr(CH and CH.GetSetting and CH.GetSetting("TargetLocked") == true)
	kv.TargetFrameMode    = tostring((CH and CH.GetSetting and CH.GetSetting("TargetFrameMode")) or "notoriety")
	kv.ShowTargetButtons  = BoolToStr((CH and CH.GetSetting and CH.GetSetting("ShowTargetButtons")) ~= false)
	kv.ShowBuffBar        = BoolToStr((CH and CH.GetSetting and CH.GetSetting("ShowBuffBar")) ~= false)

	local goodWin = (AdvancedBuff and AdvancedBuff.WindowNameGood) or "AdvancedBuffGood"
	local evilWin = (AdvancedBuff and AdvancedBuff.WindowNameEvil) or "AdvancedBuffEvil"
	wins.BuffGood = LT.CaptureWindowGeometry(goodWin, 1.0)
	wins.BuffEvil = LT.CaptureWindowGeometry(evilWin, 1.0)
	if AdvancedBuff then
		local gDir = tonumber(AdvancedBuff.GoodDirection)
		if gDir ~= 1 and gDir ~= 3 and gDir ~= 5 and gDir ~= 8 then gDir = 5 end
		local eDir = tonumber(AdvancedBuff.EvilDirection)
		if eDir ~= 2 and eDir ~= 4 and eDir ~= 6 and eDir ~= 7 then eDir = 2 end
		kv.Buff_GoodLocked = BoolToStr(AdvancedBuff.GoodLocked == true)
		kv.Buff_EvilLocked = BoolToStr(AdvancedBuff.EvilLocked == true)
		kv.Buff_GoodDir    = tostring(gDir)
		kv.Buff_EvilDir    = tostring(eDir)
	end

	local mhbPct = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct())
		or (CH and CH.GetSetting and tonumber(CH.GetSetting("MobileBarScalePct")))
		or 100
	kv.MobileBarScalePct = tostring(RoundInt(mhbPct, 100))

	if OverheadText then
		local baseOff = (OverheadText.GetBaseOffsetY and OverheadText.GetBaseOffsetY())
			or (OverheadText.GetNameOffsetY and OverheadText.GetNameOffsetY()) or 0
		kv.Overhead_ScalePct = tostring(RoundInt(OverheadText.GetScalePct and OverheadText.GetScalePct(), 100))
		kv.Overhead_BaseOffY = tostring(RoundInt(baseOff, 0))
	end
	if DamageWindow then
		kv.ShowDamageNumbers = BoolToStr(DamageWindow.Enabled ~= false)
	end

	-- 9. PetWindow & MobilesOnScreen Docks
	if PetWindow then
		local petScale = tonumber(PetWindow.ScalePct) or 100
		wins.PetWindow     = LT.CaptureWindowGeometry("PetWindow", petScale / 100.0)
		kv.ShowPetWindow   = BoolToStr((PetWindow.IsShowing and PetWindow.IsShowing()) or ((CH and CH.GetSetting and CH.GetSetting("ShowPetWindow")) ~= false))
		kv.Pet_ScalePct    = tostring(RoundInt(petScale, 100))
		kv.Pet_PosX        = tostring(RoundInt(PetWindow.PosX or wins.PetWindow.x, 20))
		kv.Pet_PosY        = tostring(RoundInt(PetWindow.PosY or wins.PetWindow.y, 180))
		kv.Pet_Locked      = BoolToStr(PetWindow.Locked == true)
		kv.Pet_Collapsed   = BoolToStr(PetWindow.Collapsed == true)
		kv.Pet_BorderColor = tostring(RoundInt(PetWindow.BorderColor, 1))
	end

	kv.ShowMobilesOnScreen = BoolToStr((CH and CH.GetSetting and CH.GetSetting("ShowMobilesOnScreen")) ~= false)
	if MobilesOnScreen and type(MobilesOnScreen.Docks) == "table" then
		for i = 1, #MobilesOnScreen.Docks do
			local d = MobilesOnScreen.Docks[i]
			if d then
				local dWin = "MoSDock_" .. tostring(d.id)
				local dg   = LT.CaptureWindowGeometry(dWin, (tonumber(d.scalePct) or 100) / 100.0)
				mosList[#mosList + 1] = {
					id            = tonumber(d.id) or i,
					name          = tostring(d.name or "移動ターゲット"),
					noto          = tostring(d.noto or "1111111110000110011011100"),
					locked        = (d.locked == true),
					collapsed     = (d.collapsed == true),
					sortByDist    = (d.sortByDist == true),
					maxLimit      = tonumber(d.maxLimit) or 10,
					showFollowers = (d.showFollowers == true),
					enabled       = (d.enabled ~= false),
					x             = dg.hasPos and dg.x or (tonumber(d.x) or 20),
					y             = dg.hasPos and dg.y or (tonumber(d.y) or 320),
					scalePct      = tonumber(d.scalePct) or 100,
					borderColor   = tonumber(d.borderColor) or 1,
				}
			end
		end
	end

	-- 10. PartyWindow & TacticalFocusHUD
	if PartySync and type(PartySync.Config) == "table" then
		local pc = PartySync.Config
		local pdWin = "ArtemisPartyDockWindow"
		local fhWin = "ArtemisTacticalFocusHUD"
		local pdGeom = (DoesWindowNameExist(pdWin) and WindowGetShowing(pdWin)) and LT.CaptureWindowGeometry(pdWin, tonumber(pc.DockScale) or 1.0) or { hasPos = false }
		local fhGeom = (DoesWindowNameExist(fhWin) and WindowGetShowing(fhWin)) and LT.CaptureWindowGeometry(fhWin, tonumber(pc.FocusHUDScale) or 1.0) or { hasPos = false }
		kv.Party_DockVisible   = BoolToStr(pc.DockVisible ~= false)
		kv.Party_ShowSoloDock  = BoolToStr(pc.ShowSoloDock == true)
		kv.Party_DockLocked    = BoolToStr(pc.DockLocked == true)
		kv.Party_DockCollapsed = BoolToStr(pc.DockCollapsed == true)
		kv.Party_DockColumns   = tostring(RoundInt(pc.DockColumns, 1))
		kv.Party_DockScale     = FormatFloat(pc.DockScale, 1.0)
		kv.Party_BarStyle      = tostring(pc.BarStyle or "compact")
		kv.Party_BorderCol     = tostring(RoundInt(pc.DockBorderColorIdx, 1))
		kv.Party_DockPosSaved  = BoolToStr(pc.DockPosSaved == true or pdGeom.hasPos == true)
		kv.Party_DockX         = tostring(RoundInt(pdGeom.hasPos and pdGeom.x or pc.DockX, 24))
		kv.Party_DockY         = tostring(RoundInt(pdGeom.hasPos and pdGeom.y or pc.DockY, 140))
		kv.Party_LowerStrip    = tostring(tonumber(pc.LowerStripMode) or 0)
		kv.Party_ShowFocusHUD  = BoolToStr(pc.ShowFocusHUD ~= false)
		kv.Party_FocusLocked   = BoolToStr(pc.FocusHUDLocked == true)
		kv.Party_FocusScale    = FormatFloat(pc.FocusHUDScale, 1.0)
		kv.Party_FocusPosSaved = BoolToStr(pc.FocusHUDPosSaved == true or fhGeom.hasPos == true)
		kv.Party_FocusX        = tostring(RoundInt(fhGeom.hasPos and fhGeom.x or pc.FocusHUDX, 420))
		kv.Party_FocusY        = tostring(RoundInt(fhGeom.hasPos and fhGeom.y or pc.FocusHUDY, 64))
		kv.Party_ArrowScale    = FormatFloat(pc.ArrowScale, 1.0)
		kv.Party_RingRadius    = tostring(RoundInt(pc.RingRadiusPx, 68))
	end

	-- 11. Hotbar 1..N Shapes, Positions, Locks, Scales & Key Assignments (Slot icons intentionally discarded)
	-- Helper: Capture Hotbar Slot Contents (Classifies Actions, Macros by Name, Consumables, and Clearable Equipment)
	local hbMacrosList = {}
	local usedMacroNames = {}
	local macroIdToUniqueName = {}

	local function captureHotbarSlots(hbId, hbSeqIdx)
		local items = {}
		local count = 0
		if not (HotbarHasItem and UserActionGetType and UserActionGetId and SystemData and SystemData.UserAction) then
			return items, count
		end
		local UA = SystemData.UserAction
		for bSlot = 1, 12 do
			local okH, hasIt = pcall(HotbarHasItem, hbId, bSlot)
			if okH and hasIt == true then
				local okT, actType = pcall(UserActionGetType, hbId, bSlot, 0)
				local okI, actId   = pcall(UserActionGetId, hbId, bSlot, 0)
				actType = okT and tonumber(actType) or 0
				actId   = okI and tonumber(actId) or 0
				if actType > 0 then
					local okIc, iconId = pcall(UserActionGetIconId, hbId, bSlot, 0)
					iconId = okIc and tonumber(iconId) or 0
					local targetType = nil
					if UserActionHasTargetType and UserActionGetTargetType then
						local okHT, hasT = pcall(UserActionHasTargetType, hbId, bSlot, 0)
						if okHT and hasT == true then
							local okTT, ttVal = pcall(UserActionGetTargetType, hbId, bSlot, 0)
							if okTT and ttVal ~= nil then
								targetType = tonumber(ttVal)
							end
						end
					end

					if actType == UA.TYPE_MACRO_REFERENCE then
						-- R-01-92: Handle Action 5209 (AttackAll_Auto internal runner macro) first, preserving custom filter & maxCount
						local stInfo = (Artemis.SmartTarget and Artemis.SmartTarget.InspectSlot)
							and Artemis.SmartTarget.InspectSlot(hbId, bSlot, 0) or nil
						local aeqInfo = (not stInfo and Artemis.ArcaneEquip and Artemis.ArcaneEquip.InspectSlot)
							and Artemis.ArcaneEquip.InspectSlot(hbId, bSlot, 0) or nil
						if stInfo and stInfo.isRunner and stInfo.actionId == 5209
							and Artemis.SmartTarget.ACTION_DEFS and Artemis.SmartTarget.ACTION_DEFS[5209]
							and Artemis.SmartTarget.BuildCommandCallback then
							local cmdStr = Artemis.SmartTarget.BuildCommandCallback(
								Artemis.SmartTarget.ACTION_DEFS[5209],
								stInfo.noto,
								stInfo.count
							)
							items[bSlot] = {
								kind       = "SPEECH",
								actType    = UA.TYPE_SPEECH_USER_COMMAND,
								actId      = 5209,
								iconId     = 890002,
								objType    = 0,
								hueId      = 0,
								targetType = targetType,
								macroName  = "",
								speech     = cmdStr,
							}
							count = count + 1
						elseif aeqInfo and aeqInfo.isRunner then
							-- BUG-472: Export Action 5763 (ArcaneEquip_Auto) cleanly as a portable Action 5763 placeholder
							items[bSlot] = {
								kind       = "SPEECH",
								actType    = UA.TYPE_SPEECH_USER_COMMAND,
								actId      = 5763,
								iconId     = 890089,
								objType    = 0,
								hueId      = 0,
								targetType = targetType,
								macroName  = "",
								speech     = "script Artemis.ArcaneEquip.OnRawActionExecuted()",
							}
							count = count + 1
						elseif HotbarSystem and HotbarSystem.IsWwaRunnerSlot and HotbarSystem.IsWwaRunnerSlot(hbId, bSlot, 0) then
							-- BUG-479: Export Action 5769 (WWA_Auto) cleanly as a portable Action 5769 placeholder
							items[bSlot] = {
								kind       = "SPEECH",
								actType    = UA.TYPE_SPEECH_USER_COMMAND,
								actId      = 5769,
								iconId     = 890090,
								objType    = 0,
								hueId      = 0,
								targetType = targetType,
								macroName  = "",
								speech     = "script HotbarSystem.ArmWhirlwindAttack()",
							}
							count = count + 1
						elseif HotbarSystem and HotbarSystem.GetNinjaRunnerActionId and HotbarSystem.GetNinjaRunnerActionId(hbId, bSlot, 0) then
							-- BUG-489: Export Actions 5766/5767/5768 cleanly as portable action placeholders
							local nAid = HotbarSystem.GetNinjaRunnerActionId(hbId, bSlot, 0)
							local nDef = HotbarSystem.NINJA_RUNNER_DEFS and HotbarSystem.NINJA_RUNNER_DEFS[nAid]
							items[bSlot] = {
								kind       = "SPEECH",
								actType    = UA.TYPE_SPEECH_USER_COMMAND,
								actId      = nAid,
								iconId     = (nDef and nDef.iconId) or 890087,
								objType    = 0,
								hueId      = 0,
								targetType = targetType,
								macroName  = "",
								speech     = (nDef and nDef.speech) or "script HotbarSystem.UseNinjaByDistance(4)",
							}
							count = count + 1
						else
							-- R-01-93: Export & embed user macro (including unnamed & same-name duplicates) into slot.hbMacros
							local uniqueName = macroIdToUniqueName[actId]
							local effIconId  = iconId
							if not uniqueName and Artemis.MacroStudio and Artemis.MacroStudio.ExportLocalMacroEntryById then
								local fallbackNm = string.format("HB%d_Slot%d_Macro", tonumber(hbSeqIdx) or tonumber(hbId) or 1, bSlot)
								local entry = Artemis.MacroStudio.ExportLocalMacroEntryById(actId, true, fallbackNm)
								if entry and entry.name and entry.name ~= "" then
									local candName = entry.name
									if usedMacroNames[candName] then
										local suffix = 2
										while usedMacroNames[string.format("%s (%d)", entry.name, suffix)] do
											suffix = suffix + 1
										end
										candName = string.format("%s (%d)", entry.name, suffix)
										entry.name = candName
									end
									usedMacroNames[candName] = true
									macroIdToUniqueName[actId] = candName
									hbMacrosList[#hbMacrosList + 1] = entry
									uniqueName = candName
									if (tonumber(entry.iconId) or 0) > 0 then
										effIconId = tonumber(entry.iconId)
									end
								end
							end
							if not uniqueName and Artemis.MacroStudio and Artemis.MacroStudio.GetLocalMacroNameById then
								uniqueName = Artemis.MacroStudio.GetLocalMacroNameById(actId)
							end
							if uniqueName and uniqueName ~= "" then
								items[bSlot] = {
									kind       = "MACRO",
									actType    = actType,
									actId      = actId,
									iconId     = effIconId,
									objType    = 0,
									hueId      = 0,
									targetType = targetType,
									macroName  = uniqueName,
									speech     = "",
								}
								count = count + 1
							end
						end
					elseif actType == UA.TYPE_SPEECH_USER_COMMAND then
						local spStr = ""
						if UserActionSpeechGetText then
							local okSp, rawSp = pcall(UserActionSpeechGetText, hbId, bSlot, 0)
							if okSp and rawSp then
								spStr = RawWToUtf8(rawSp)
							end
						end
						items[bSlot] = {
							kind       = "SPEECH",
							actType    = actType,
							actId      = actId,
							iconId     = iconId,
							objType    = 0,
							hueId      = 0,
							targetType = targetType,
							macroName  = "",
							speech     = spStr,
						}
						count = count + 1
					elseif actType == UA.TYPE_USE_ITEM or actType == UA.TYPE_USE_OBJECTTYPE then
						local element = "Hotbar" .. tostring(hbId) .. "Button" .. tostring(bSlot)
						local objType, hueId = 0, 0
						local targetObj = nil
						if actType == UA.TYPE_USE_OBJECTTYPE then
							if UserActionUseObjectTypeGetObjectTypeHue and actId ~= 0 then
								local okO, oT, oH = pcall(UserActionUseObjectTypeGetObjectTypeHue, actId)
								if okO then
									objType = tonumber(oT) or 0
									hueId   = tonumber(oH) or 0
								end
							end
							if objType == 0 and actId >= 65536 then
								objType = math.floor(actId / 65536)
								hueId   = actId % 65536
							end
						else
							targetObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[actId]
							if targetObj then
								objType = tonumber(targetObj.objectType) or 0
								hueId   = tonumber(targetObj.hueId) or 0
							end
						end
						if (objType == 0 or hueId == 0) and HotbarSystem and HotbarSystem.GetSlotItemMeta then
							local mT, mH = HotbarSystem.GetSlotItemMeta(element)
							if objType == 0 and mT and mT > 0 then objType = mT end
							if hueId == 0 and mH and mH > 0 then hueId = mH end
						end
						if objType == 0 and iconId > 0 then
							objType = iconId
						end

						local info = nil
						if HotbarSystem and HotbarSystem.FindBestMatchingObjectInBackpack then
							local _, bestObj, bestInfo = HotbarSystem.FindBestMatchingObjectInBackpack(
								element,
								(actType == UA.TYPE_USE_OBJECTTYPE) and actId or 0,
								objType,
								hueId,
								(actType == UA.TYPE_USE_ITEM) and actId or 0,
								targetObj
							)
							if bestObj and not targetObj then targetObj = bestObj end
							info = bestInfo
						end
						if not info and actType == UA.TYPE_USE_ITEM and ItemProperties and ItemProperties.GetHotbarItemDisplayInfo then
							info = ItemProperties.GetHotbarItemDisplayInfo(actId, targetObj)
						end

						local isEquipOrCont = (objType == 8901)
							or (info and (info.isEquipment == true or info.isContainer == true))
						local isNonEquipCharged = (info and HotbarSystem and HotbarSystem.IsNonEquipmentChargedItem)
							and (HotbarSystem.IsNonEquipmentChargedItem(info, objType) == true)
						local qty = (targetObj and tonumber(targetObj.quantity)) or 1

						local kindTag = "EQUIP_CLEARABLE"
						if not isEquipOrCont then
							if actType == UA.TYPE_USE_OBJECTTYPE and objType > 0 then
								kindTag = "OBJTYPE"
							elseif actType == UA.TYPE_USE_ITEM and objType > 0 and (isNonEquipCharged or qty > 1) then
								kindTag = "OBJTYPE"
							end
						end

						items[bSlot] = {
							kind       = kindTag,
							actType    = actType,
							actId      = actId,
							iconId     = iconId,
							objType    = objType,
							hueId      = hueId,
							targetType = targetType,
							macroName  = "",
							speech     = "",
						}
						count = count + 1
					elseif actType == UA.TYPE_EQUIP_ITEMS
						or actType == UA.TYPE_UNEQUIP_ITEMS
						or actType == UA.TYPE_ARM_DISARM then
						-- R-01-91: Preserve equip-action icon frame (including slayer/talisman actId & iconId).
						-- HotbarCreateNewAction creates a clean empty equip-action slot (0 registered items) safely in C++.
						items[bSlot] = {
							kind       = "EQUIP_ACTION",
							actType    = actType,
							actId      = actId,
							iconId     = iconId,
							objType    = 0,
							hueId      = 0,
							targetType = targetType,
							macroName  = "",
							speech     = "",
						}
						count = count + 1
					elseif actType == UA.TYPE_TARGET_BY_OBJECT_ID then
						-- Character-specific TargetByObjectId cannot be copied safely across characters,
						-- but keep actId intact when capturing a same-character Undo snapshot (BUG-293).
						items[bSlot] = {
							kind       = "EQUIP_CLEARABLE",
							actType    = actType,
							actId      = forUndo and actId or 0,
							iconId     = iconId,
							objType    = 0,
							hueId      = 0,
							targetType = targetType,
							macroName  = "",
							speech     = "",
						}
						count = count + 1
					else
						items[bSlot] = {
							kind       = "ACTION",
							actType    = actType,
							actId      = actId,
							iconId     = iconId,
							objType    = 0,
							hueId      = 0,
							targetType = targetType,
							macroName  = "",
							speech     = "",
						}
						count = count + 1
					end
				end
			end
		end
		return items, count
	end

	local totalBoundKeys = 0
	local totalSavedItems = 0
	kv.HB_HasKeyMap = "1"
	kv.HB_HasItems  = "1"
	local HM = Artemis.HotbarManager
	if HM and HM.GetHotbarIds then
		local ids = HM.GetHotbarIds()
		for _, id in ipairs(ids) do
			local barName = "Hotbar" .. tostring(id)
			local w, h, slots, isVert = 548, 44, 12, false
			if Hotbar and Hotbar.ResolveSavedDimensions then
				w, h, slots, isVert = Hotbar.ResolveSavedDimensions(id)
			end
			if DoesWindowNameExist(barName) then
				local dw, dh = WindowGetDimensions(barName)
				if dw and dh and dw >= 20 and dh >= 20 and Hotbar and Hotbar.NormalizeDimensions then
					w, h, slots, isVert = Hotbar.NormalizeDimensions(id, dw, dh)
				end
			end
			local hx, hy = nil, nil
			if Interface and Interface.LoadNumber then
				hx = Interface.LoadNumber(barName .. "_ArtemisPosX", nil)
				hy = Interface.LoadNumber(barName .. "_ArtemisPosY", nil)
			end
			if (hx == nil or hy == nil) and DoesWindowNameExist(barName) and WindowGetScreenPosition then
				local sx, sy = WindowGetScreenPosition(barName)
				local uiScale = GetUIScale()
				hx = RoundInt((tonumber(sx) or 40) / uiScale, 40)
				hy = RoundInt((tonumber(sy) or 900) / uiScale, 900)
			end
			local sc = (DoesWindowNameExist(barName) and WindowGetScale and tonumber(WindowGetScale(barName)))
				or (Interface and Interface.LoadNumber and tonumber(Interface.LoadNumber(barName .. "SC", nil)))
				or 1.0
			local locked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[id] and SystemData.Hotbar[id].Locked) == true
			local lockH  = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(barName .. "LockWithHandle", false)) == true
			local isBlk  = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(barName .. "_IsBlockbar", false)) == true
			local closed = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(barName .. "Closed", false)) == true

			local keys     = {}
			local keyDisps = {}
			local hbData   = SystemData and SystemData.Hotbar and SystemData.Hotbar[id]
			local hbBackup = HotbarSystem and HotbarSystem.BindingsBackup and HotbarSystem.BindingsBackup[id]
			for bSlot = 1, 12 do
				local rawKeyW = (hbData and hbData.Bindings and hbData.Bindings[bSlot])
					or (hbBackup and hbBackup[bSlot])
					or nil
				local rawDispW = (hbData and hbData.BindingDisplayStrings and hbData.BindingDisplayStrings[bSlot]) or nil
				local kStr = (rawKeyW ~= nil) and RawWToUtf8(rawKeyW) or ""
				local dStr = (rawDispW ~= nil) and RawWToUtf8(rawDispW) or ""
				if kStr ~= "" then
					keys[bSlot]     = kStr
					keyDisps[bSlot] = (dStr ~= "") and dStr or kStr
					totalBoundKeys  = totalBoundKeys + 1
				end
			end

			local hbItems, hbItemCnt = {}, 0
			if forUndo or LT.SyncHotbarItems ~= false then
				hbItems, hbItemCnt = captureHotbarSlots(id, #hbList + 1)
				totalSavedItems = totalSavedItems + hbItemCnt
			end

			hbList[#hbList + 1] = {
				origId         = id,
				x              = RoundInt(hx, 40),
				y              = RoundInt(hy, 900),
				w              = RoundInt(w, 548),
				h              = RoundInt(h, 44),
				slots          = RoundInt(slots, 12),
				isVertical     = (isVert == true),
				scale          = sc,
				locked         = locked,
				lockWithHandle = lockH,
				isBlockbar     = isBlk,
				closed         = closed,
				keys           = keys,
				keyDisps       = keyDisps,
				items          = hbItems,
			}
		end
	end

	-- 12. ChatWindow 1 & 2 Settings
	do
		local DS = Artemis.DataStore
		local function loadChatBool(k, def)
			if DS and DS.LoadBoolean then
				local v = DS.LoadBoolean(k, nil)
				if v ~= nil then return v == true end
			end
			if Interface and Interface.LoadBoolean then
				local v = Interface.LoadBoolean(k, nil)
				if v ~= nil then return v == true end
			end
			return def == true
		end
		local function loadChatNum(k, def)
			if DS and DS.LoadNumber then
				local v = DS.LoadNumber(k, nil)
				if v ~= nil then return tonumber(v) end
			end
			if Interface and Interface.LoadNumber then
				local v = Interface.LoadNumber(k, nil)
				if v ~= nil then return tonumber(v) end
			end
			return def
		end
		local function loadChatStr(k, def)
			if DS and DS.LoadString then
				local v = DS.LoadString(k, nil)
				if v ~= nil and v ~= "" then return tostring(v) end
			end
			if Interface and Interface.LoadString then
				local v = Interface.LoadString(k, nil)
				if v ~= nil and v ~= "" then return tostring(v) end
			end
			return def
		end

		kv.Chat_Locked      = BoolToStr(loadChatBool("ArtemisChat_Locked", false))
		kv.Chat_SizeLocked  = BoolToStr(loadChatBool("ArtemisChat_SizeLocked", false))
		kv.Chat_AutoHide    = BoolToStr(loadChatBool("ArtemisChat_AutoHide", false))
		kv.Chat_StyleMode   = tostring(loadChatStr("ArtemisChatWindow_StyleMode", (ChatWindow and ChatWindow.GetStyleMode and ChatWindow.GetStyleMode()) or "standard"))
		kv.Chat_DefaultFont = tostring(loadChatStr("ArtemisChat_DefaultFont", "UO_Chat_UMEGOTHIC_13pt"))
		local tabCnt = RoundInt(loadChatNum("ArtemisChat_TabCount", 2), 2)
		kv.Chat_TabCount = tostring(tabCnt)
		for wIdx = 1, 2 do
			local pfx = "ArtemisChat_Wnd" .. tostring(wIdx) .. "_"
			local cwObj = ChatWindow and ChatWindow.Windows and ChatWindow.Windows[wIdx]
			local cx = loadChatNum(pfx .. "X", cwObj and cwObj.savedX or nil)
			local cy = loadChatNum(pfx .. "Y", cwObj and cwObj.savedY or nil)
			local cw = loadChatNum(pfx .. "W", cwObj and cwObj.savedW or nil)
			local ch = loadChatNum(pfx .. "H", cwObj and cwObj.savedH or nil)
			if cx ~= nil and cx > -9000 then kv["Chat_W" .. wIdx .. "_X"] = tostring(RoundInt(cx, 0)) end
			if cy ~= nil and cy > -9000 then kv["Chat_W" .. wIdx .. "_Y"] = tostring(RoundInt(cy, 0)) end
			if cw ~= nil and cw > 0 then kv["Chat_W" .. wIdx .. "_W"] = tostring(RoundInt(cw, 380)) end
			if ch ~= nil and ch > 0 then kv["Chat_W" .. wIdx .. "_H"] = tostring(RoundInt(ch, 192)) end
		end
		for t = 1, math.min(12, math.max(tabCnt, 6)) do
			local tf = loadChatStr("ArtemisChat_Tab" .. t .. "_Font", nil)
			local tw = loadChatNum("ArtemisChat_Tab" .. t .. "_Wnd", nil)
			if tf ~= nil and tf ~= "" then kv["Chat_T" .. t .. "_F"] = tostring(tf) end
			if tw ~= nil then kv["Chat_T" .. t .. "_W"] = tostring(RoundInt(tw, 1)) end
		end
	end

	-- 13. Hub & Utility Windows (Positions + Display Scales)
	local smScale = (Artemis.SettingsMenu and Artemis.SettingsMenu.GetMenuScale and Artemis.SettingsMenu.GetMenuScale()) or 1.0
	local msScale = (Artemis.MacroStudio and Artemis.MacroStudio.GetWindowScale and Artemis.MacroStudio.GetWindowScale()) or 1.0
	local agScale = (Artemis.Agents and Artemis.Agents.GetWindowScale and Artemis.Agents.GetWindowScale()) or 1.0
	local acScale = (ActionsWindow and tonumber(ActionsWindow.WindowScale)) or 0.85
	local alScale = (Artemis.AnimalLore and Artemis.AnimalLore.GetWindowScale and Artemis.AnimalLore.GetWindowScale()) or 1.0

	kv.Hub_SettingsScale = FormatFloat(smScale, 1.0)
	kv.Hub_MacroScale    = FormatFloat(msScale, 1.0)
	kv.Hub_AgentScale    = FormatFloat(agScale, 1.0)
	kv.Hub_ActionsScale  = FormatFloat(acScale, 0.85)
	kv.Hub_LoreScale     = FormatFloat(alScale, 1.0)

	wins.SettingsWindow          = LT.CaptureWindowGeometry("SettingsWindow", smScale)
	wins.ArtemisMacroWindow      = LT.CaptureWindowGeometry("ArtemisMacroWindow", msScale)
	wins.ArtemisAgentWindow      = LT.CaptureWindowGeometry("ArtemisAgentWindow", agScale)
	wins.ActionsWindow           = LT.CaptureWindowGeometry("ActionsWindow", acScale)
	wins.ArtemisHotbarPanel      = LT.CaptureWindowGeometry("ArtemisHotbarPanel", 1.0)
	wins.ArtemisEntertainmentHub = LT.CaptureWindowGeometry("ArtemisEntertainmentHub", 1.0)
	wins.ArtemisAnimalLoreWindow = LT.CaptureWindowGeometry("ArtemisAnimalLoreWindow", alScale)
	wins.ArtemisPetTrainingWindow = LT.CaptureWindowGeometry("ArtemisPetTrainingWindow", alScale)
	wins.ArtemisVendorSearchWindow  = LT.CaptureWindowGeometry("ArtemisVendorSearchWindow", 1.0)
	wins.ArtemisVendorResultsWindow = LT.CaptureWindowGeometry("ArtemisVendorResultsWindow", 1.0)
	wins.ArtemisChronoClock         = LT.CaptureWindowGeometry("ArtemisChronoClock", ((Artemis.ChronoClock and Artemis.ChronoClock.GetSavedScalePct and Artemis.ChronoClock.GetSavedScalePct()) or 100) / 100.0)
	wins.ArtemisSystemInfoWindow    = LT.CaptureWindowGeometry("ArtemisSystemInfoWindow", ((Artemis.SystemInfo and Artemis.SystemInfo.GetSavedScalePct and Artemis.SystemInfo.GetSavedScalePct()) or 100) / 100.0)

	slot.hasData  = true
	slot.kv       = kv
	slot.wins     = wins
	slot.mos      = mosList
	slot.hotbars  = hbList
	slot.hbMacros = hbMacrosList
	slot.savedAt  = FormatTimestampStr()

	local vpDisp = (kv.ViewportPresetId == "full") and "全画面" or kv.ViewportPresetId
	slot.summary = string.format(
		"保存済｜%s / PD%d%% / バー%d本(キー%d・中身%d)",
		vpDisp,
		RoundInt((tonumber(kv.PD_WindowScale) or 1.0) * 100, 100),
		#hbList,
		totalBoundKeys,
		totalSavedItems
	)
end

function LT.SaveTemplate(slotIdx, bypassConfirm)
	slotIdx = tonumber(slotIdx) or 1
	if slotIdx < 1 or slotIdx > LT.NUM_SLOTS then return false end

	LT.LoadAll(true)
	local slot = LT.GetSlot(slotIdx)

	-- 2-step confirmation if the slot already contains a saved template
	if slot.hasData and not bypassConfirm and not LT.IsSaveConfirmArmed(slotIdx) then
		LT.ConfirmSaveSlot   = slotIdx
		LT.ConfirmSaveExpire = NowSec() + 8.0
		NotifyUser(
			string.format("『%s』を上書き更新します。もう一度［もう一度で保存］を押すと現在の画面・ホットバー・マクロ・エージェントを全アカウント共有へ保存します。", slot.name),
			true
		)
		return false
	end

	LT.ConfirmSaveSlot   = 0
	LT.ConfirmSaveExpire = 0
	LT.CaptureSnapshotIntoSlot(slot)
	LT.SaveAll()

	local extras = {}
	if LT.SyncMacros ~= false and Artemis.MacroStudio and Artemis.MacroStudio.PushAllLocalMacrosToShared then
		local okM, addedM, updatedM = pcall(Artemis.MacroStudio.PushAllLocalMacrosToShared, true, true)
		if okM and ((tonumber(addedM) or 0) + (tonumber(updatedM) or 0)) > 0 then
			extras[#extras + 1] = string.format("マクロ%d件マージ", (tonumber(addedM) or 0) + (tonumber(updatedM) or 0))
		end
	end
	if LT.SyncAgents ~= false and Artemis.Agents and Artemis.Agents.SaveSharedAgents then
		local okA, savedOk, profCnt, ruleCnt = pcall(Artemis.Agents.SaveSharedAgents, true)
		if okA and savedOk then
			extras[#extras + 1] = string.format("エージェント%d枠/%dルール", tonumber(profCnt) or 0, tonumber(ruleCnt) or 0)
		end
	end

	local extraStr = (#extras > 0) and (" ＋ " .. table.concat(extras, " / ")) or ""
	NotifyUser(
		string.format("『%s』へ統合共有テンプレートを保存しました！（全アカウント共有%s）", slot.name, extraStr),
		false
	)
	return true
end

----------------------------------------------------------------
-- 5. Live Restoration of Slot 1..5 onto Any Character / Account
----------------------------------------------------------------
function LT.RestoreHotbarSlots(slotHotbars, curIds, clearEquip, slotHbMacros)
	if type(slotHotbars) ~= "table" or type(curIds) ~= "table" then
		return 0, 0, 0
	end
	if not (HotbarCreateNewAction and HotbarClearItem and SystemData and SystemData.UserAction) then
		return 0, 0, 0
	end

	-- R-01-93: Index template-embedded macros by unique name for instant cross-character registration
	local hbMacroByName = {}
	if type(slotHbMacros) == "table" then
		for mi = 1, #slotHbMacros do
			local me = slotHbMacros[mi]
			if type(me) == "table" and type(me.name) == "string" and me.name ~= "" then
				hbMacroByName[me.name] = me
			end
		end
	end

	local UA = SystemData.UserAction
	local restoredCnt = 0
	local clearedEquipCnt = 0
	local relinkedMacroCnt = 0

	for k = 1, math.min(#slotHotbars, #curIds) do
		local hb = slotHotbars[k]
		local tid = curIds[k]
		if hb and tid and type(hb.items) == "table" then
			for bSlot = 1, 12 do
				local element = "Hotbar" .. tostring(tid) .. "Button" .. tostring(bSlot)
				if HotbarSystem and HotbarSystem.ClearActionIcon then
					pcall(HotbarSystem.ClearActionIcon, element, tid, bSlot, 0, true)
				end
				pcall(HotbarClearItem, tid, bSlot)

				local it = hb.items[bSlot]
				if it and it.kind and it.kind ~= "" then
					local didPlace = false
					local itActType = tonumber(it.actType) or 0
					local isEquipAct = (itActType == UA.TYPE_EQUIP_ITEMS
						or itActType == UA.TYPE_UNEQUIP_ITEMS
						or itActType == UA.TYPE_ARM_DISARM)
					if it.kind == "EQUIP_ACTION"
						or (isEquipAct and (it.kind == "EQUIP_CLEARABLE" or it.kind == "ACTION")) then
						-- R-01-91: Always restore equip-action icon frame with empty registered item list (C++ safe)
						local actId  = tonumber(it.actId) or 0
						local iconId = tonumber(it.iconId) or 0
						if actId == 0 and iconId > 0 and iconId ~= 625 and iconId ~= 637 and iconId ~= 677 then
							local aData = ActionsWindow and ActionsWindow.ActionData
							if type(aData) == "table" then
								for candId, info in pairs(aData) do
									if type(candId) == "number" and candId >= 4000 and type(info) == "table"
										and info.type == itActType and info.iconId == iconId then
										actId = candId
										break
									end
								end
							end
						end
						if itActType > 0 then
							pcall(HotbarCreateNewAction, itActType, actId, iconId, tid, bSlot)
							didPlace = true
							clearedEquipCnt = clearedEquipCnt + 1
						end
					elseif it.kind == "EQUIP_CLEARABLE" then
						if clearEquip ~= false then
							clearedEquipCnt = clearedEquipCnt + 1
						else
							local actId  = tonumber(it.actId) or 0
							local iconId = tonumber(it.iconId) or 0
							if itActType > 0 and actId > 0 then
								pcall(HotbarCreateNewAction, itActType, actId, iconId, tid, bSlot)
								didPlace = true
							end
						end
					elseif it.kind == "MACRO" then
						if it.macroName and it.macroName ~= "" and Artemis.MacroStudio then
							local resolvedId, resolvedIcon = 0, 0
							local embeddedEntry = hbMacroByName[it.macroName]
							if embeddedEntry and Artemis.MacroStudio.EnsureTemplateMacroOnCharacter then
								resolvedId, resolvedIcon = Artemis.MacroStudio.EnsureTemplateMacroOnCharacter(embeddedEntry)
							elseif Artemis.MacroStudio.FindLocalMacroIdByName then
								resolvedId, resolvedIcon = Artemis.MacroStudio.FindLocalMacroIdByName(it.macroName)
							end
							if resolvedId and resolvedId > 0 then
								local useIcon = (resolvedIcon and resolvedIcon > 0) and resolvedIcon or (tonumber(it.iconId) or 0)
								pcall(HotbarCreateNewAction, UA.TYPE_MACRO_REFERENCE, resolvedId, useIcon, tid, bSlot)
								didPlace = true
								relinkedMacroCnt = relinkedMacroCnt + 1
								if HotbarSystem and HotbarSystem.UpdateMacroReferenceSlot then
									pcall(HotbarSystem.UpdateMacroReferenceSlot, resolvedId)
								end
							end
						end
					elseif it.kind == "OBJTYPE" then
						local oType = tonumber(it.objType) or 0
						local oHue  = tonumber(it.hueId) or 0
						if oType > 0 then
							-- R-01-85: Convert unsigned 32-bit packedId (>= 2^31) into exact signed 32-bit integer so x86 cvttsd2si never overflows to -2147483648
							local packedId = (oType * 65536) + (oHue % 65536)
							if packedId >= 2147483648 then
								packedId = packedId - 4294967296
							end
							if packedId ~= -2147483648 then
								pcall(HotbarCreateNewAction, UA.TYPE_USE_OBJECTTYPE, packedId, oType, tid, bSlot)
								didPlace = true
							end
						end
					elseif it.kind == "SPEECH" then
						local actId  = tonumber(it.actId) or 0
						local iconId = tonumber(it.iconId) or 0
						local parsedId, parsedNoto, parsedCount = nil, nil, nil
						if Artemis.SmartTarget and Artemis.SmartTarget.ParseCommandText and it.speech and it.speech ~= "" then
							parsedId, parsedNoto, parsedCount = Artemis.SmartTarget.ParseCommandText(it.speech)
						end
						-- R-01-92: Reconstruct Action 5209 (AttackAll_Auto) runner macro & slot with saved filter + maxCount
						if (actId == 5209 or parsedId == 5209)
							and Artemis.SmartTarget and Artemis.SmartTarget.EnsureSlotRunnerMacro then
							pcall(Artemis.SmartTarget.EnsureSlotRunnerMacro, tid, bSlot, parsedNoto, parsedCount)
							didPlace = true
						elseif actId == 5763
							and Artemis.ArcaneEquip and Artemis.ArcaneEquip.EnsureSlotRunnerMacro then
							-- BUG-472: Reconstruct Action 5763 (ArcaneEquip_Auto) runner macro & slot
							pcall(Artemis.ArcaneEquip.EnsureSlotRunnerMacro, tid, bSlot)
							didPlace = true
						elseif actId == 5769
							and HotbarSystem and HotbarSystem.EnsureWwaRunnerOnSlot then
							-- BUG-479: Reconstruct Action 5769 (WWA_Auto) runner macro & slot
							pcall(HotbarSystem.EnsureWwaRunnerOnSlot, tid, bSlot)
							didPlace = true
						elseif (actId == 5766 or actId == 5767 or actId == 5768)
							and HotbarSystem and HotbarSystem.EnsureNinjaRunnerOnSlot then
							-- BUG-489: Reconstruct Actions 5766/5767/5768 native runner macro & slot
							pcall(HotbarSystem.EnsureNinjaRunnerOnSlot, tid, bSlot, actId)
							didPlace = true
						else
							pcall(HotbarCreateNewAction, UA.TYPE_SPEECH_USER_COMMAND, actId, iconId, tid, bSlot)
							if UserActionSpeechSetText then
								if it.speech and it.speech ~= "" then
									pcall(UserActionSpeechSetText, tid, bSlot, 0, RawUtf8ToW(it.speech))
								elseif actId >= 5000 and ActionsWindow then
									local isPicker = (actId == 5207
										or (actId >= 5500 and actId < 5600)
										or (actId >= 5600 and actId < 5700)
										or (actId >= 5800 and actId < 5900)
										or actId == 5156
										or actId == 5736)
									if not isPicker then
										local aData = (ActionsWindow.GetActionDataForID and ActionsWindow.GetActionDataForID(actId))
											or (ActionsWindow.ActionData and ActionsWindow.ActionData[actId])
										if aData and aData.callback and aData.callback ~= L"" then
											pcall(UserActionSpeechSetText, tid, bSlot, 0, aData.callback)
										end
									end
								end
							end
							didPlace = true
						end
					elseif it.kind == "ACTION" then
						local actType = tonumber(it.actType) or 0
						local actId   = tonumber(it.actId) or 0
						local iconId  = tonumber(it.iconId) or 0
						if actType == UA.TYPE_TARGET_BY_OBJECT_ID then
							clearedEquipCnt = clearedEquipCnt + 1
						elseif actType > 0 then
							pcall(HotbarCreateNewAction, actType, actId, iconId, tid, bSlot)
							didPlace = true
						end
					end

					if didPlace then
						if it.targetType ~= nil and UserActionHasTargetType and UserActionSetTargetType then
							local okHT, hasT = pcall(UserActionHasTargetType, tid, bSlot, 0)
							if okHT and hasT == true then
								pcall(UserActionSetTargetType, tid, bSlot, 0, tonumber(it.targetType) or 0)
							end
						end
						if Hotbar and Hotbar.SetHotbarItem then
							pcall(Hotbar.SetHotbarItem, tid, bSlot)
						end
						restoredCnt = restoredCnt + 1
					end
				end
			end
		end
	end

	-- R-01-92: Clean up any AttackAll_Auto / ArcaneEquip_Auto runner macros orphaned by overwriting hotbar slots
	if Artemis.SmartTarget and Artemis.SmartTarget.CleanupOrphanedRunnerMacros then
		pcall(Artemis.SmartTarget.CleanupOrphanedRunnerMacros)
	end
	if Artemis.ArcaneEquip and Artemis.ArcaneEquip.CleanupOrphanedRunnerMacros then
		pcall(Artemis.ArcaneEquip.CleanupOrphanedRunnerMacros)
	end
	if HotbarSystem and HotbarSystem.CleanupOrphanedWwaRunnerMacros then
		pcall(HotbarSystem.CleanupOrphanedWwaRunnerMacros)
	end
	if HotbarSystem and HotbarSystem.CleanupOrphanedNinjaRunnerMacros then
		pcall(HotbarSystem.CleanupOrphanedNinjaRunnerMacros)
	end

	return restoredCnt, clearedEquipCnt, relinkedMacroCnt
end
function LT.RemapHotbarKeybindings(slotHotbars, curIds)
	if type(slotHotbars) ~= "table" or type(curIds) ~= "table" then return 0 end

	-- 1. Build lookup set of all key tokens saved in the template
	local usedKeysLower = {}
	for k = 1, #slotHotbars do
		local hb = slotHotbars[k]
		if hb and type(hb.keys) == "table" then
			for bSlot = 1, 12 do
				local kStr = hb.keys[bSlot]
				if type(kStr) == "string" and kStr ~= "" then
					usedKeysLower[string.lower(kStr)] = true
				end
			end
		end
	end

	-- 2. Clear ALL existing Hotbar key assignments across ALL hotbars on the target character
	--    (Existing slot icons/spells/items on the target character are untouched)
	local bindTypeHotbar = SystemData and SystemData.BindType and SystemData.BindType.BINDTYPE_HOTBAR
	for idx = 1, #curIds do
		local tid = curIds[idx]
		local barName = "Hotbar" .. tostring(tid)
		for bSlot = 1, 12 do
			if HotbarSystem and HotbarSystem.UnbindKey and bindTypeHotbar ~= nil then
				pcall(HotbarSystem.UnbindKey, tid, bSlot, bindTypeHotbar)
			elseif HotbarUpdateBinding then
				pcall(HotbarUpdateBinding, tid, bSlot, L"")
			end
			if SystemData and SystemData.Hotbar and SystemData.Hotbar[tid] then
				if type(SystemData.Hotbar[tid].Bindings) == "table" then
					SystemData.Hotbar[tid].Bindings[bSlot] = L""
				end
				if type(SystemData.Hotbar[tid].BindingDisplayStrings) == "table" then
					SystemData.Hotbar[tid].BindingDisplayStrings[bSlot] = L""
				end
			end
			if HotbarSystem and HotbarSystem.BindingsBackup and type(HotbarSystem.BindingsBackup[tid]) == "table" then
				HotbarSystem.BindingsBackup[tid][bSlot] = L""
			end
			if HotbarSystem and HotbarSystem.UpdateBinding then
				pcall(HotbarSystem.UpdateBinding, barName .. "Button" .. tostring(bSlot), L"", L"")
			end
		end
	end

	-- 3. Clear conflicting System/MMO keybindings (e.g. default W/A/S/D on brand-new characters)
	if next(usedKeysLower) ~= nil then
		if SystemData and SystemData.Settings and type(SystemData.Settings.Keybindings) == "table" then
			for actionName, boundW in pairs(SystemData.Settings.Keybindings) do
				if type(actionName) == "string" and boundW ~= nil then
					local bStr = RawWToUtf8(boundW)
					if bStr ~= "" and usedKeysLower[string.lower(bStr)] then
						SystemData.Settings.Keybindings[actionName] = L""
					end
				end
			end
		end
		if SettingsWindow and type(SettingsWindow.Keybindings) == "table" then
			for i = 1, #SettingsWindow.Keybindings do
				local entry = SettingsWindow.Keybindings[i]
				if type(entry) == "table" and type(entry.type) == "string" then
					local curW = entry.newValue or (SystemData and SystemData.Settings and SystemData.Settings.Keybindings and SystemData.Settings.Keybindings[entry.type])
					local bStr = curW and RawWToUtf8(curW) or ""
					if bStr ~= "" and usedKeysLower[string.lower(bStr)] then
						entry.newValue = L""
						if SystemData and SystemData.Settings and SystemData.Settings.Keybindings then
							SystemData.Settings.Keybindings[entry.type] = L""
						end
					end
				end
			end
		end

		-- 4. Clear conflicting Macro keybindings
		local macroBarId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
		local bindTypeMacro = SystemData and SystemData.BindType and SystemData.BindType.BINDTYPE_MACRO
		if MacroSystemGetNumMacros and UserActionMacroGetBinding and UserActionMacroUpdateBinding then
			local okCnt, rawCnt = pcall(MacroSystemGetNumMacros)
			local numMacros = (okCnt and tonumber(rawCnt)) or 0
			for mIdx = 1, numMacros do
				local okB, mKeyW = pcall(UserActionMacroGetBinding, macroBarId, mIdx)
				if okB and mKeyW ~= nil then
					local mKeyStr = RawWToUtf8(mKeyW)
					if mKeyStr ~= "" and usedKeysLower[string.lower(mKeyStr)] then
						if HotbarSystem and HotbarSystem.UnbindKey and bindTypeMacro ~= nil then
							pcall(HotbarSystem.UnbindKey, macroBarId, mIdx, bindTypeMacro)
						else
							pcall(UserActionMacroUpdateBinding, macroBarId, mIdx, L"")
						end
					end
				end
			end
		end
	end

	-- 5. Remap all saved Hotbar slot key assignments onto target Hotbars 1..N
	local remappedCount = 0
	local maxBars = math.min(#slotHotbars, #curIds)
	for k = 1, maxBars do
		local hb  = slotHotbars[k]
		local tid = curIds[k]
		local barName = "Hotbar" .. tostring(tid)
		if hb and type(hb.keys) == "table" then
			for bSlot = 1, 12 do
				local keyStr = hb.keys[bSlot]
				if type(keyStr) == "string" and keyStr ~= "" then
					local dispStr = (type(hb.keyDisps) == "table" and type(hb.keyDisps[bSlot]) == "string" and hb.keyDisps[bSlot] ~= "")
						and hb.keyDisps[bSlot]
						or keyStr
					local keyW   = RawUtf8ToW(keyStr)
					local shortW = RawUtf8ToW(dispStr)
					if HotbarSystem and HotbarSystem.BindKey and bindTypeHotbar ~= nil then
						pcall(HotbarSystem.BindKey, tid, bSlot, bindTypeHotbar, keyW, shortW)
					else
						if SystemData and SystemData.Hotbar and SystemData.Hotbar[tid] then
							if type(SystemData.Hotbar[tid].Bindings) == "table" then
								SystemData.Hotbar[tid].Bindings[bSlot] = keyW
							end
							if type(SystemData.Hotbar[tid].BindingDisplayStrings) == "table" then
								SystemData.Hotbar[tid].BindingDisplayStrings[bSlot] = shortW
							end
						end
						if HotbarUpdateBinding then
							pcall(HotbarUpdateBinding, tid, bSlot, keyW)
						end
						if HotbarSystem and HotbarSystem.UpdateBinding then
							pcall(HotbarSystem.UpdateBinding, barName .. "Button" .. tostring(bSlot), shortW, keyW)
						end
					end
					remappedCount = remappedCount + 1
				end
			end
		end
	end

	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.KEYBINDINGS_UPDATED then
		pcall(BroadcastEvent, SystemData.Events.KEYBINDINGS_UPDATED)
	end
	return remappedCount
end

local function FormatCurrentClockHMS()
	if GetCurrentDateTime then
		local ok, _, _, _, _, h, m, s = pcall(GetCurrentDateTime)
		if ok then
			return string.format("%02d:%02d:%02d", tonumber(h) or 0, tonumber(m) or 0, tonumber(s) or 0)
		end
	end
	if Interface and Interface.Clock then
		return string.format("%02d:%02d:%02d", tonumber(Interface.Clock.h) or 0, tonumber(Interface.Clock.m) or 0, tonumber(Interface.Clock.s) or 0)
	end
	return "00:00:00"
end

function LT.CaptureUndoSnapshot(appliedName, preserveHotbars)
	local snap = LT.MakeEmptySlot(0)
	snap.name = "Undo Snapshot"
	LT.CaptureSnapshotIntoSlot(snap, { forUndo = true })
	snap.hasData = true
	LT.LastUndoSnapshot = snap
	LT.LastUndoMeta = {
		appliedName     = tostring(appliedName or ""),
		appliedAt       = FormatCurrentClockHMS(),
		preserveHotbars = (preserveHotbars == true),
	}
	return true
end

function LT.UndoLastApply()
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	if not LT.LastUndoSnapshot or not LT.LastUndoSnapshot.hasData then
		NotifyUser(
			isEn
				and "No previous template apply snapshot is available to undo."
				or "取り消せる直前のテンプレート適用履歴がありません。",
			true
		)
		return false
	end

	local snap = LT.LastUndoSnapshot
	local meta = LT.LastUndoMeta or {}
	local preserveHb = (meta.preserveHotbars == true)

	local ok = LT.ApplyTemplate(0, {
		slotOverride        = snap,
		silent              = true,
		isUndo              = true,
		skipUnifiedExtras   = true,
		clearEquipOverride  = false,
		forceRestoreTheme   = true,
		preserveHotbarKeys  = preserveHb,
		preserveHotbarItems = preserveHb,
	})
	if ok then
		LT.LastUndoSnapshot = nil
		LT.LastUndoMeta = nil
		local targetName = (meta.appliedName and meta.appliedName ~= "") and meta.appliedName or (isEn and "Template" or "テンプレート")
		NotifyUser(
			isEn
				and string.format("Undid last template apply ('%s') and restored your previous environment.", targetName)
				or string.format("直前のテンプレート適用（『%s』）を取り消し、適用前の環境へ戻しました。", targetName),
			false
		)
		if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
			pcall(Artemis.SettingsMenu.RefreshUI)
		end
	end
	return ok
end

function LT.ApplyTemplate(slotIdx, opts)
	opts = opts or {}
	slotIdx = tonumber(slotIdx) or 1
	LT.ConfirmSaveSlot = 0
	LT.LoadAll(true)
	local slot = opts.slotOverride or LT.GetSlot(slotIdx)
	if not slot or not slot.hasData then
		if not opts.silent then
			NotifyUser(string.format("『%s』にはまだ配置が保存されていません。先に［現在環境で保存］を実行してください。", slot and slot.name or ("テンプレート " .. slotIdx)), true)
		end
		return false
	end

	-- BUG-293: Automatically capture a same-character Undo snapshot right before user-triggered apply
	if not opts.isInitialLogin and not opts.isUndo then
		local preserveHb = (opts.preserveHotbarKeys == true) and (opts.preserveHotbarItems == true)
		pcall(LT.CaptureUndoSnapshot, slot.name or ("テンプレート " .. tostring(slotIdx)), preserveHb)
	end

	local kv = slot.kv or {}

	-- 0. Unified Pipeline Step 1: Pull Shared Macros FIRST so Hotbar macro references can re-link by name!
	-- BUG-331: Never auto-pull shared macros on automatic initial character login (handled by PopulateInitialHotbarActions).
	local pulledMacros = 0
	if LT.SyncMacros ~= false and not opts.skipUnifiedExtras and not opts.isInitialLogin
		and Artemis.MacroStudio and Artemis.MacroStudio.PullAllSharedMacrosToCharacter
	then
		local okM, addM, updM = pcall(Artemis.MacroStudio.PullAllSharedMacrosToCharacter, true)
		if okM then
			pulledMacros = (tonumber(addM) or 0) + (tonumber(updM) or 0)
		end
	end

	local remappedKeys      = 0
	local didRemapKeys      = false
	local restoredItems     = 0
	local clearedEquips     = 0
	local relinkedMacros    = 0
	local didRestoreItems   = false
	local appliedAgentProfs = 0
	local appliedAgentRules = 0

	local coreOpts = {
		silent              = opts.silent,
		isInitialLogin      = opts.isInitialLogin,
		isUndo              = opts.isUndo,
		forceRestoreTheme   = opts.forceRestoreTheme,
		preserveHotbarKeys  = opts.preserveHotbarKeys,
		preserveHotbarItems = opts.preserveHotbarItems,
		skipUnifiedExtras   = opts.skipUnifiedExtras,
		skipImmediateFlush  = opts.skipImmediateFlush,
		onHotbarSync        = function(curSlot, curIds)
			-- Remap all Hotbar key assignments (wipes old hotbar keys + conflicts, preserves slot icons)
			local hasKeyMap = (kv.HB_HasKeyMap == "1") and (not opts.preserveHotbarKeys)
			if not hasKeyMap and not opts.preserveHotbarKeys then
				for k = 1, #curSlot.hotbars do
					local hb = curSlot.hotbars[k]
					if hb and type(hb.keys) == "table" and next(hb.keys) ~= nil then
						hasKeyMap = true
						break
					end
				end
			end
			if hasKeyMap then
				remappedKeys = LT.RemapHotbarKeybindings(curSlot.hotbars, curIds)
				didRemapKeys = true
			end

			-- Restore Hotbar Slot Contents (Actions, Scrolls/Consumables, Macro Name Re-link, Clear Equipment)
			local allowItems = (opts.isUndo == true) or (LT.SyncHotbarItems ~= false)
			local hasItemsMap = (kv.HB_HasItems == "1") and allowItems and (not opts.preserveHotbarItems)
			if not hasItemsMap and allowItems and (not opts.preserveHotbarItems) then
				for k = 1, #curSlot.hotbars do
					local hb = curSlot.hotbars[k]
					if hb and type(hb.items) == "table" and next(hb.items) ~= nil then
						hasItemsMap = true
						break
					end
				end
			end
			if hasItemsMap then
				local clearEquipFlag = (LT.ClearEquipOnApply ~= false)
				if opts.clearEquipOverride ~= nil then
					clearEquipFlag = (opts.clearEquipOverride == true)
				elseif opts.isUndo == true then
					clearEquipFlag = false
				end
				restoredItems, clearedEquips, relinkedMacros = LT.RestoreHotbarSlots(
					curSlot.hotbars,
					curIds,
					clearEquipFlag,
					curSlot.hbMacros
				)
				didRestoreItems = true
			end
		end,
		onAfterLayout       = function()
			-- 15.5 Unified Pipeline Step 4: Apply Shared Agent Rules (Preserves Character's Own bagId!)
			if LT.SyncAgents ~= false and not opts.skipUnifiedExtras
				and Artemis.Agents and Artemis.Agents.ApplySharedAgents
			then
				local okA, pCnt, rCnt = pcall(Artemis.Agents.ApplySharedAgents, true)
				if okA then
					appliedAgentProfs = tonumber(pCnt) or 0
					appliedAgentRules = tonumber(rCnt) or 0
				end
			end
		end,
	}

	local ok = LT._ApplyLayoutCore(slot, slotIdx, coreOpts)
	if not ok then return false end

	if not opts.silent then
		local parts = {}
		if didRemapKeys then
			parts[#parts + 1] = string.format("キー%d枠", remappedKeys)
		end
		if didRestoreItems then
			if clearedEquips > 0 then
				parts[#parts + 1] = string.format("アイコン%d個(装備%dクリア)", restoredItems, clearedEquips)
			else
				parts[#parts + 1] = string.format("アイコン%d個", restoredItems)
			end
		end
		if pulledMacros > 0 then
			parts[#parts + 1] = string.format("共有マクロ%d件", pulledMacros)
		end
		if appliedAgentProfs > 0 then
			parts[#parts + 1] = string.format("エージェント%d枠/%dルール", appliedAgentProfs, appliedAgentRules)
		end
		local detailStr = (#parts > 0) and ("（" .. table.concat(parts, " / ") .. "）") or ""
		NotifyUser(
			string.format("『%s』の統合共有テンプレートを適用しました！%s", slot.name, detailStr),
			false
		)
	end
	return true
end

function LT.ResetToFactoryPresets(applySlotIdx)
	LT.ConfirmSaveSlot = 0
	local nextSlots = {
		[1] = LT.MakeFactoryPresetSlot(1),
		[2] = LT.MakeFactoryPresetSlot(2),
	}
	for s = 3, LT.NUM_SLOTS do
		nextSlots[s] = (LT.Slots and LT.Slots[s] and LT.Slots[s].hasData) and LT.Slots[s] or LT.MakeEmptySlot(s)
	end
	LT.Slots = nextSlots
	LT.SaveAll()
	if applySlotIdx and (tonumber(applySlotIdx) == 1 or tonumber(applySlotIdx) == 2) then
		LT.ApplyTemplate(tonumber(applySlotIdx), {
			slotOverride        = LT.Slots[tonumber(applySlotIdx)],
			preserveHotbarKeys  = true,
			preserveHotbarItems = true,
			skipUnifiedExtras   = true,
		})
	else
		NotifyUser("スロット 1 (1280x720初期推奨) ＆ スロット 2 (1920x1080) を初期プリセットに復元しました。", false)
	end
end

----------------------------------------------------------------
-- 6. SettingsMenu Dynamic Category Registration ("★ Pro" Rail)
----------------------------------------------------------------
function LT.GetSettingsOptions()
	local list = {}
	local SM = Artemis.SettingsMenu
	local LT = Artemis.LayoutTemplates
	local numIcons = { "①", "②", "③", "④", "⑤" }
	local maxSlots = (LT and LT.NUM_SLOTS) or 5
	for sIdx = 1, maxSlots do
		local slotIdxCopy = sIdx
		local slot = (LT and LT.GetSlot and LT.GetSlot(slotIdxCopy)) or {
			name    = "テンプレート " .. tostring(slotIdxCopy),
			hasData = false,
			summary = "未保存（現在環境を丸ごと全アカウント共有へ記録可能）",
			savedAt = "",
		}
		local hasData  = (slot.hasData == true)
		local dispDesc = (hasData and slot.summary and slot.summary ~= "")
			and slot.summary
			or "未保存（［現在環境で保存］で画面・ホットバー・マクロ・エージェントを保存）"
		local savedLine = (hasData and slot.savedAt and slot.savedAt ~= "")
			and ("最終更新: " .. tostring(slot.savedAt) .. "\n")
			or ""

		table.insert(list, {
			key             = "TplSlot" .. tostring(slotIdxCopy),
			label           = string.format("%s %s", numIcons[slotIdxCopy] or "", tostring(slot.name or ("テンプレート " .. slotIdxCopy))),
			shortDesc       = dispDesc,
			desc            = savedLine
				.. "画面配置・サイズ・倍率・チャット窓・テーマ・ホットバーの【枠・キー割当・中身アイコン】に加え、共有マクロとエージェントルールを1クリックで全アカウント共有保存／復元します。\n"
				.. "※ホットバー上のマクロ（無名・同名含む）や一括攻撃フィルター設定はテンプレート本体へ直接保存され、装備・固有対象のみ安全クリアして別キャラへ自動登録＆反映されます。装備系アイコンは枠維持・直ドラッグ装備は空欄化、エージェントの格納先バッグIDはキャラ別維持されます。",
			type            = "choice_action",
			choices         = { "save" },
			choiceBtnWidth  = 124,
			choiceFontScale = 0.80,
			actionBtnWidth  = 92,
			actionFontScale = 0.82,
			getValue        = function()
				return "save"
			end,
			formatChoice    = function()
				if LT and LT.IsSaveConfirmArmed and LT.IsSaveConfirmArmed(slotIdxCopy) then
					return "もう一度で保存"
				end
				return "現在環境で保存"
			end,
			getChoiceStyle  = function()
				if LT and LT.IsSaveConfirmArmed and LT.IsSaveConfirmArmed(slotIdxCopy) then
					return "warning"
				end
				return "primary"
			end,
			formatChoiceTooltip = function()
				return string.format(
					"【%s を現在の環境で統合保存】\n現在の画面配置・倍率・ホットバー（キー割当＋中身）をこの枠へ保存し、チェックONの共有マクロ（マージ保存）とエージェントルールも全アカウント共有へ保存します。\n（保存済みの枠は誤上書き防止のため2回クリックで確定します）",
					tostring(slot.name or ("テンプレート " .. slotIdxCopy))
				)
			end,
			setValue        = function()
				if LT and LT.SaveTemplate then
					LT.SaveTemplate(slotIdxCopy, false)
				end
			end,
			actionText      = hasData and "一括適用" or "未保存",
			actionStyle     = hasData and "success" or "default",
			onAction        = function()
				if LT and LT.ApplyTemplate then
					LT.ApplyTemplate(slotIdxCopy)
					if SM and SM.RefreshUI then
						SM.RefreshUI()
					end
				end
			end,
		})
	end

	-- BUG-293: 1-Click Undo row right below Slot 5 for immediate rollback after accidental apply
	local isEnTop = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local canUndo = (LT and LT.LastUndoSnapshot ~= nil and LT.LastUndoSnapshot.hasData == true)
	local undoMeta = (LT and LT.LastUndoMeta) or {}
	local undoShort = ""
	if canUndo then
		undoShort = isEnTop
			and string.format("Revert to before apply (Last: '%s' %s)", tostring(undoMeta.appliedName or ""), tostring(undoMeta.appliedAt or ""))
			or string.format("適用前へ戻す（直前適用: 『%s』 %s）", tostring(undoMeta.appliedName or ""), tostring(undoMeta.appliedAt or ""))
	else
		undoShort = isEnTop
			and "Automatically captures a snapshot right before applying a template or preset"
			or "テンプレートや推奨プリセットを適用すると直前の状態が自動退避されます"
	end
	table.insert(list, {
		key         = "TplUndoLastApply",
		label       = isEnTop and "↩ Undo Last Template Apply" or "↩ 直前のテンプレート適用を取り消す (Undo)",
		shortDesc   = undoShort,
		desc        = isEnTop
			and "Restores your window layout, viewport, theme, hotbar layout/items, and keybindings to the exact state right before your last template or preset apply.\n* Newly merged shared macros are kept. Snapshot is held in session memory (cleared after Undo or logout)."
			or "直前に共有テンプレートや初期推奨プリセットを適用する前の状態（ウィンドウ配置・ビューポート・テーマ・ホットバー全枠＆中身・キー割当）へ1クリックで即時復元します。\n※共有マクロの新規追加分は保持されます。退避データはセッション内メモリ保持（復元後またはログアウト時にクリア）です。",
		type        = "action",
		actionText  = canUndo and (isEnTop and "Undo Now" or "元に戻す") or (isEnTop and "No Snapshot" or "退避なし"),
		actionStyle = canUndo and "warning" or "default",
		onAction    = function()
			if LT and LT.UndoLastApply then
				LT.UndoLastApply()
			end
		end,
	})

	table.insert(list, {
		key             = "TplRename",
		label           = "⑥ テンプレート名の変更（枠1〜5）",
		shortDesc       = "戦士用・メイジ用など用途別の名前に変更",
		desc            = "「戦士用(1920)」「メイジ用」「テイマー用」「サブ窓コンパクト」など、判別しやすい名前に変更します（全アカウント共有）。",
		type            = "choices",
		choices         = { 1, 2, 3, 4, 5 },
		choiceBtnWidth  = 64,
		choiceBtnGap    = 5,
		choiceFontScale = 0.78,
		getValue        = function()
			return 0
		end,
		formatChoice    = function(val)
			return string.format("枠%d", tonumber(val) or 1)
		end,
		setValue        = function(val)
			if LT and LT.PromptRenameSlot then
				LT.PromptRenameSlot(val, function()
					SM.RefreshUI()
				end)
			end
		end,
	})

	table.insert(list, {
		key       = "TplSyncHotbars",
		label     = "⑦ ホットバーの配置・倍率・キー割当も同期",
		shortDesc = "枠配置・倍率と全キー割当を再マップ",
		desc      = "ONにするとテンプレート保存時にホットバーの本数・座標・縦横向き・スロット数・ロック・表示倍率・各スロットのキー割当を保存し、適用時にすべて再マップします。※この同期オプション設定も全アカウント共通で保存されます。",
		type      = "boolean",
		getValue  = function()
			return (not LT) or (LT.SyncHotbars ~= false)
		end,
		setValue  = function(val)
			if LT and LT.SetSyncHotbars then
				LT.SetSyncHotbars(val == true)
			end
		end,
	})

	table.insert(list, {
		key       = "TplSyncHotbarItems",
		label     = "⑧ ホットバーの中身（アイコン）も保存・復元",
		shortDesc = "魔法・スキル・スクロール・マクロアイコンを自動復元",
		desc      = "ONにするとホットバー各スロットの魔法・スキル・SPM・スクロール・POT・非装備チャージ品・マクロアイコン（マクロ名で自動再リンク）もテンプレートへ保存／復元します。枠とキーだけ揃えたい場合はOFFにしてください。※この同期オプション設定も全アカウント共通で保存されます。",
		type      = "boolean",
		getValue  = function()
			return (not LT) or (LT.SyncHotbarItems ~= false)
		end,
		setValue  = function(val)
			if LT and LT.SetSyncHotbarItems then
				LT.SetSyncHotbarItems(val == true)
			end
		end,
	})

	table.insert(list, {
		key       = "TplClearEquipOnApply",
		label     = "⑨ 適用時に装備・個別アイテム登録を一律クリア",
		shortDesc = "直ドラッグ装備・バッグ・ルーンブックを空欄化（装備系アイコン枠は維持）",
		desc      = "ONにすると別キャラへ適用する際、キャラ固有のシリアルIDに依存する直ドラッグ装備（チャージ付き含む）・ルーンブック・バッグを空欄化します。なお装備系アイコン（装備登録/特効/タリスマン/装備解除/脱着）は登録済み装備のみクリアしてアイコン枠をそのまま残すため、右クリック『編集』からすぐ再登録できます。※この同期オプション設定も全アカウント共通で保存されます。",
		type      = "boolean",
		getValue  = function()
			return (not LT) or (LT.ClearEquipOnApply ~= false)
		end,
		setValue  = function(val)
			if LT and LT.SetClearEquipOnApply then
				LT.SetClearEquipOnApply(val == true)
			end
		end,
	})

	table.insert(list, {
		key       = "TplSyncMacros",
		label     = "⑩ 共有マクロも同時保存（マージ）・一括取込",
		shortDesc = "保存時は追加/同名更新のみ（削除同期なし）・キー割当除外",
		desc      = "ONにするとテンプレート保存時にこのキャラのマクロを全アカ共有へマージ保存し、適用時はホットバー復元より先に共有マクロを一括取込します（ホットバー上のマクロアイコンを自動再リンクできます）。※この同期オプション設定も全アカウント共通で保存されます。",
		type      = "boolean",
		getValue  = function()
			return (not LT) or (LT.SyncMacros ~= false)
		end,
		setValue  = function(val)
			if LT and LT.SetSyncMacros then
				LT.SetSyncMacros(val == true)
			end
		end,
	})

	table.insert(list, {
		key       = "TplSyncAgents",
		label     = "⑪ エージェントルールも同時保存・一括取込",
		shortDesc = "オーガナイズ/補充/売買/スカベンジャーを共有（バッグID・着替え除外）",
		desc      = "ONにするとエージェントのルール一覧・名前・マジック設定を全アカ共有へ保存／適用します。キャラ固有の格納先バッグIDは相手キャラ側の設定を維持し、着替え(Dress)は共有対象外とします。※この同期オプション設定も全アカウント共通で保存されます（ベンダー検索プリセットも常時全アカ共通）。",
		type      = "boolean",
		getValue  = function()
			return (not LT) or (LT.SyncAgents ~= false)
		end,
		setValue  = function(val)
			if LT and LT.SetSyncAgents then
				LT.SetSyncAgents(val == true)
			end
		end,
	})

	table.insert(list, {
		key       = "TplSyncTheme",
		label     = "⑫ ガンプ配色テーマもテンプレートに含める",
		shortDesc = "配色プリセット・背景不透明度・枠コントラストも同期",
		desc      = "ONにするとテンプレート読み込み時、ガンプの配色プリセットや背景不透明度も合わせて適用します。キャラごとに色分けしたい場合はOFFにしてください。※この同期オプション設定も全アカウント共通で保存されます。",
		type      = "boolean",
		getValue  = function()
			return (not LT) or (LT.SyncTheme ~= false)
		end,
		setValue  = function(val)
			if LT and LT.SetSyncTheme then
				LT.SetSyncTheme(val == true)
			end
		end,
	})

	table.insert(list, {
		key         = "TplReload",
		label       = "⑬ 共有テンプレートの再読込（2窓同期用）",
		shortDesc   = "多重起動の別クライアントで保存した最新状態を反映",
		desc        = "2アカウント同時起動中など、別ウィンドウ側で更新した共有テンプレート・共有マクロ・共有エージェントをディスクから再読込して最新状態を表示します。",
		type        = "action",
		actionText  = "再読込",
		actionStyle = "default",
		onAction    = function()
			if LT and LT.LoadAll then
				LT.LoadAll(true)
				if Artemis.MacroStudio and Artemis.MacroStudio.LoadSharedMacros then
					pcall(Artemis.MacroStudio.LoadSharedMacros, true)
				end
				if WindowUtils and WindowUtils.SendOverheadText then
					pcall(WindowUtils.SendOverheadText, Artemis.W("共有テンプレート・共有データを最新状態に再読込しました。"), 1152, true)
				end
			end
		end,
	})

	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	table.insert(list, {
		key             = "TplResetPresets",
		label           = isEn and "14. Restore Default Resolution Presets" or "⑭ 初期推奨プリセットの適用・復元",
		shortDesc       = isEn and "Apply default 1280x720 or 1920x1080 layout" or "1280x720 または 1920x1080 の標準配置に戻す",
		desc            = isEn
			and "Restores Slot 1 (1280x720 zero-overlap) and Slot 2 (1920x1080 center 1080x1080 viewport + side columns) to factory defaults and applies the selected resolution layout, scales, and 2-row hotbar placement immediately (existing hotbar icons and keybindings are preserved)."
			or "スロット1（標準 1280x720 重なりゼロ初期配置）およびスロット2（快適 1920x1080 中央1080x1080ビューポート＋左右サイドUI）を初期プリセットに復元し、選択した解像度の配置・倍率・2段ホットバー配置を今すぐ適用します（ホットバーの登録アイコン・キー割当は保持されます）。",
		type            = "choices",
		choices         = { 1, 2 },
		choiceBtnWidth  = 112,
		choiceBtnGap    = 6,
		choiceFontScale = 0.80,
		getValue        = function()
			return 0
		end,
		formatChoice    = function(val)
			local enNow = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
			if enNow then
				return (tonumber(val) == 1) and "Apply 1280x720" or "Apply 1920x1080"
			end
			return (tonumber(val) == 1) and "1280x720 適用" or "1920x1080 適用"
		end,
		setValue        = function(val)
			if LT and LT.ResetToFactoryPresets then
				LT.ResetToFactoryPresets(tonumber(val) or 1)
				SM.RefreshUI()
			end
		end,
	})
	return list
end

function LT.Initialize()
	pcall(LT.LoadAll, true)
end

function LT.Shutdown()
	LT.ConfirmSaveSlot = 0
end
