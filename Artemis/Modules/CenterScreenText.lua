----------------------------------------------------------------
-- Artemis Modern CenterScreenText Banner (R-02)
-- High-contrast translucent center-screen alert & announcement banner
-- Features:
--   - 4 configurable screen positions:
--       "topcenter" (中央上・標準) | "center" (中央) | "topright" (右上) | "topleft" (左上)
--   - 6 configurable scale steps:
--       50% | 60% | 70% | 80% | 90% | 100% (標準)
--   - 3 severity tiers: danger (Crimson), warn (Amber), info (Cyan)
--   - Zero-cost idle state, input pass-through (handleinput="false")
--   - Full backward compatibility with CenterScreenText API & FieldEffectManager
----------------------------------------------------------------

Artemis = Artemis or {}
CenterScreenText = CenterScreenText or {}
local CST = CenterScreenText

local W = function(s)
	if Artemis and Artemis.W then return Artemis.W(s) end
	return StringToWString(tostring(s or ""))
end

CST.SAVE_KEY_POS   = "ArtemisCenterScreen_Pos"
CST.SAVE_KEY_SCALE = "ArtemisCenterScreen_Scale"

CST.VALID_POSITIONS = {
	topcenter = true,
	center    = true,
	topright  = true,
	topleft   = true,
}

CST.VALID_SCALES = {
	[50] = true, [60] = true, [70] = true, [80] = true, [90] = true, [100] = true,
}

CST.Position   = "topcenter" -- "topcenter" | "center" | "topright" | "topleft"
CST.ScalePct   = 100         -- 50 | 60 | 70 | 80 | 90 | 100
CST.HideTimer  = 0
CST.IsShowing  = false
CST.Initialized = false
CST.SettingsLoaded = false

-- Severity color palettes: { bg = {r,g,b}, border = {r,g,b}, title = {r,g,b}, sub = {r,g,b} }
CST.SEVERITY_STYLES = {
	danger = {
		bg     = { 44, 12, 16 },
		border = { 240, 90, 90 },
		title  = { 255, 110, 110 },
		sub    = { 245, 224, 224 },
	},
	warn = {
		bg     = { 40, 29, 12 },
		border = { 240, 180, 76 },
		title  = { 255, 212, 108 },
		sub    = { 245, 238, 222 },
	},
	info = {
		bg     = { 12, 28, 46 },
		border = { 88, 178, 255 },
		title  = { 124, 212, 255 },
		sub    = { 228, 238, 250 },
	},
}

-- Complete alert catalog (server events + combat warnings)
CST.ALERT_DEFS = {
	-- Danger (Crimson)
	bloodoath    = { cat = "status", sev = "danger", dur = 3.6, pulse = true,  title = "BLOOD OATH — ブラッドオース反射注意！",      sub = "直接攻撃でダメージ反射が発生します（解除まで注意）" },
	lowhp        = { cat = "status", sev = "danger", dur = 3.0, pulse = true,  title = "LOW LIFE — HP低下警告！",                    sub = "残HPが危険水域です。回復または離脱してください" },
	lowhppet     = { cat = "status", sev = "danger", dur = 3.0, pulse = true,  title = "LOW PET LIFE — ペットHP低下！",              sub = "ペットの残HPが危険水域です。回復してください" },
	disarmed     = { cat = "status", sev = "danger", dur = 3.2, pulse = true,  title = "DISARMED — 武装解除されました！",            sub = "武器が解除されました。再装備してください" },
	battlelost   = { cat = "system", sev = "danger", dur = 4.0, pulse = false, title = "BATTLE LOST — 戦闘敗北",                     sub = "戦線から撤退しました" },

	-- Warning / System (Amber)
	serverdown   = { cat = "system", sev = "warn",   dur = 5.0, pulse = true,  title = "SERVER SHUTDOWN — サーバー再起動まもなく",    sub = "安全な場所へ移動し、ログアウトの準備をしてください", soundM = 1065, soundF = 793 },
	gmarrived    = { cat = "system", sev = "warn",   dur = 5.0, pulse = true,  title = "GM ARRIVED — GMが到着しました",              sub = "チャットウィンドウを確認してください", soundM = 1055, soundF = 784 },
	webbed       = { cat = "status", sev = "warn",   dur = 3.2, pulse = false, title = "WEBBED — 蜘蛛の巣に拘束されました！",        sub = "一時的に移動が制限されています", soundM = 327, soundF = 327 },
	stoned       = { cat = "status", sev = "warn",   dur = 3.2, pulse = false, title = "STONED — 石化状態！",                        sub = "一時的に行動が制限されています" },
	slowed       = { cat = "status", sev = "warn",   dur = 3.0, pulse = false, title = "SLOWED DOWN — 移動速度低下",                 sub = "移動速度が低下しています" },
	panic        = { cat = "status", sev = "warn",   dur = 3.2, pulse = false, title = "PANIC / FEAR — 恐怖状態！",                  sub = "一時的に行動が制限されています" },
	backpackfull = { cat = "system", sev = "warn",   dur = 3.5, pulse = false, title = "BACKPACK FULL — バックパックが満杯です",     sub = "所持アイテム数または重量が上限に達しました" },
	gorgon       = { cat = "system", sev = "warn",   dur = 3.5, pulse = false, title = "GORGON LENSES — ゴーゴンレンズ消失",         sub = "ゴーゴンレンズのチャージが切れました", soundM = 62, soundF = 62 },
	machete      = { cat = "system", sev = "warn",   dur = 3.5, pulse = false, title = "BONE MACHETE — 骨マチェット破損",            sub = "骨マチェットが壊れました", soundM = 567, soundF = 567 },
	honorwearoff = { cat = "system", sev = "warn",   dur = 3.5, pulse = false, title = "HONOR WEARS OFF — 名誉の徳が切れました",     sub = "必要に応じて名誉を再宣言してください", soundM = 1383, soundF = 1383 },

	-- Info / Combat / Reward (Cyan)
	artifact     = { cat = "system", sev = "info",   dur = 4.5, pulse = true,  title = "ARTIFACT — アーティファクトを獲得！",        sub = "バックパックまたは銀行ボックスを確認してください", soundM = 1097, soundF = 823 },
	battlebegin  = { cat = "system", sev = "info",   dur = 3.5, pulse = false, title = "BATTLE BEGINS — 戦闘開始！",                 sub = "エンカウントが開始されました", soundM = 1098, soundF = 824 },
	beacon       = { cat = "system", sev = "info",   dur = 4.0, pulse = false, title = "BEACON — ビーコン検知",                      sub = "目標のビーコンが展開されました", soundM = 323, soundF = 323 },
	free         = { cat = "status", sev = "info",   dur = 2.5, pulse = false, title = "YOU ARE FREE — 拘束が解除されました",        sub = "通常通り移動できます" },
	splintering  = { cat = "combat", sev = "info",   dur = 3.2, pulse = true,  title = "SPLINTERING — 破片残留発動！",               sub = "対象の武器・防具に破片ダメージが発生しました" },
	corpseskin   = { cat = "combat", sev = "info",   dur = 3.2, pulse = true,  title = "CORPSE SKIN — コープスキン検知",             sub = "炎抵抗低下デバフ（コープスキン）を検知しました" },
}

----------------------------------------------------------------
-- Settings Persistence (Position & Scale)
----------------------------------------------------------------
function CST.LoadSettings()
	if CST.SettingsLoaded then return end
	CST.SettingsLoaded = true
	if Interface and Interface.LoadSetting then
		local pos = Interface.LoadSetting(CST.SAVE_KEY_POS, "topcenter")
		if type(pos) == "string" and CST.VALID_POSITIONS[pos] then
			CST.Position = pos
		end
		local sc = tonumber(Interface.LoadSetting(CST.SAVE_KEY_SCALE, 100)) or 100
		if CST.VALID_SCALES[sc] then
			CST.ScalePct = sc
		end
	end
	if Artemis and Artemis.FieldEffects and Artemis.FieldEffects.Settings then
		Artemis.FieldEffects.Settings.centerScreenPos   = CST.Position
		Artemis.FieldEffects.Settings.centerScreenScale = CST.ScalePct
	end
end

function CST.SaveSettings()
	if Interface and Interface.SaveSetting then
		pcall(Interface.SaveSetting, CST.SAVE_KEY_POS, CST.Position)
		pcall(Interface.SaveSetting, CST.SAVE_KEY_SCALE, CST.ScalePct)
	end
	if Artemis and Artemis.FieldEffects and Artemis.FieldEffects.Settings then
		Artemis.FieldEffects.Settings.centerScreenPos   = CST.Position
		Artemis.FieldEffects.Settings.centerScreenScale = CST.ScalePct
	end
end

function CST.GetPosition()
	CST.LoadSettings()
	return CST.Position
end

function CST.SetPosition(posKey)
	CST.LoadSettings()
	if type(posKey) ~= "string" or not CST.VALID_POSITIONS[posKey] then
		posKey = "topcenter"
	end
	CST.Position = posKey
	CST.SaveSettings()
	CST.ApplyLayout()
end

function CST.GetScalePct()
	CST.LoadSettings()
	return CST.ScalePct
end

function CST.SetScalePct(scalePct)
	CST.LoadSettings()
	local sc = math.floor(tonumber(scalePct) or 100)
	if not CST.VALID_SCALES[sc] then
		sc = 100
	end
	CST.ScalePct = sc
	CST.SaveSettings()
	CST.ApplyLayout()
end

----------------------------------------------------------------
-- Layout Application (Position x Scale)
----------------------------------------------------------------
function CST.ApplyLayout()
	CST.LoadSettings()
	local banner = "CenterScreenTextBanner"
	if not DoesWindowNameExist(banner) then return end

	local scale = (tonumber(CST.ScalePct) or 100) / 100.0
	WindowSetScale(banner, scale)
	WindowClearAnchors(banner)

	local parentWin = DoesWindowNameExist("ResizeWindow") and "ResizeWindow" or "CenterScreenText"
	local pos = CST.Position or "topcenter"

	if pos == "center" then
		WindowAddAnchor(banner, "center", parentWin, "center", 0, -64)
	elseif pos == "topright" then
		WindowAddAnchor(banner, "topright", parentWin, "topright", -24, 84)
	elseif pos == "topleft" then
		WindowAddAnchor(banner, "topleft", parentWin, "topleft", 24, 84)
	else
		-- "topcenter" (Default)
		WindowAddAnchor(banner, "top", parentWin, "top", 0, 84)
	end
end

local function SetLabelColorForced(win, col)
	if not DoesWindowNameExist(win) or not col then return end
	local r, g, b = col[1] or 255, col[2] or 255, col[3] or 255
	LabelSetTextColor(win, (r == 255) and 254 or (r + 1), g, b)
	LabelSetTextColor(win, r, g, b)
end

----------------------------------------------------------------
-- Core Banner Display
----------------------------------------------------------------
function CST.ShowBanner(titleStr, subStr, severity, durationSec, shouldPulse)
	CST.LoadSettings()
	if not DoesWindowNameExist("CenterScreenText") then
		pcall(CreateWindow, "CenterScreenText", true)
	end
	local banner = "CenterScreenTextBanner"
	if not DoesWindowNameExist(banner) then return end

	CST.ApplyLayout()

	local st = CST.SEVERITY_STYLES[severity] or CST.SEVERITY_STYLES.info
	if DoesWindowNameExist(banner .. "BG") then
		WindowSetTintColor(banner .. "BG", st.bg[1], st.bg[2], st.bg[3])
		WindowSetAlpha(banner .. "BG", 0.86)
	end
	if DoesWindowNameExist(banner .. "TopLine") then
		WindowSetTintColor(banner .. "TopLine", st.border[1], st.border[2], st.border[3])
		WindowSetAlpha(banner .. "TopLine", 0.88)
	end
	if DoesWindowNameExist(banner .. "BotLine") then
		WindowSetTintColor(banner .. "BotLine", st.border[1], st.border[2], st.border[3])
		WindowSetAlpha(banner .. "BotLine", 0.88)
	end

	local titleW = W(titleStr or "")
	local subW   = W(subStr or "")

	if DoesWindowNameExist(banner .. "TitleShadow") then
		LabelSetText(banner .. "TitleShadow", titleW)
		LabelSetTextColor(banner .. "TitleShadow", 0, 0, 0)
	end
	if DoesWindowNameExist(banner .. "Title") then
		LabelSetText(banner .. "Title", titleW)
		SetLabelColorForced(banner .. "Title", st.title)
	end
	if DoesWindowNameExist(banner .. "SubShadow") then
		LabelSetText(banner .. "SubShadow", subW)
		LabelSetTextColor(banner .. "SubShadow", 0, 0, 0)
	end
	if DoesWindowNameExist(banner .. "Sub") then
		LabelSetText(banner .. "Sub", subW)
		SetLabelColorForced(banner .. "Sub", st.sub)
	end

	WindowSetShowing(banner, true)
	WindowStopAlphaAnimation(banner)
	WindowSetAlpha(banner, 1.0)
	if shouldPulse then
		WindowStartAlphaAnimation(banner, Window.AnimationType.LOOP, 0.72, 1.0, 0.55, false, 0, 3)
	else
		WindowStartAlphaAnimation(banner, Window.AnimationType.SINGLE_NO_RESET, 0.25, 1.0, 0.22, false, 0, 1)
	end

	CST.HideTimer = tonumber(durationSec) or 3.2
	CST.IsShowing = true
end

function CST.HideBanner()
	local banner = "CenterScreenTextBanner"
	CST.HideTimer = 0
	CST.IsShowing = false
	if DoesWindowNameExist(banner) then
		WindowStopAlphaAnimation(banner)
		WindowSetAlpha(banner, 0)
		WindowSetShowing(banner, false)
	end
end

----------------------------------------------------------------
-- Alert Entry Point (Compatible with Default UI & FieldEffectManager)
----------------------------------------------------------------
function CST.ShowAlert(alertKey, isPreview)
	local k = tostring(alertKey or ""):lower()
	local def = CST.ALERT_DEFS[k] or CST.ALERT_DEFS.splintering

	-- Respect FieldEffectManager master/group toggles unless preview or system event
	if not isPreview and def.cat ~= "system" then
		local FE = Artemis and Artemis.FieldEffects
		local S = FE and FE.Settings
		if S then
			if not S.enabled or not S.centerScreenMaster then return end
			if def.cat == "status" and not S.centerScreenStatus then return end
			if def.cat == "combat" and not S.centerScreenCombat then return end
		end
	end

	CST.ShowBanner(def.title, def.sub, def.sev, def.dur, def.pulse)

	-- Optional sound cue for server/important notifications
	if not isPreview and def.soundM and type(PlaySound) == "function" and WindowData and WindowData.PlayerLocation then
		local sid = def.soundM
		if def.soundF and Interface and Interface.GetMobileData and WindowData.PlayerStatus then
			local md = Interface.GetMobileData(WindowData.PlayerStatus.PlayerId)
			if md and md.Gender == 1 then
				sid = def.soundF
			end
		end
		pcall(PlaySound, 1, sid, WindowData.PlayerLocation.x or 0, WindowData.PlayerLocation.y or 0, WindowData.PlayerLocation.z or 0)
	end

	-- Optional chat log mirror if enabled in FieldEffectManager
	local FE = Artemis and Artemis.FieldEffects
	if FE and FE.Settings and FE.Settings.chatLog and WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, W(def.title), SystemData.ChatLogFilters.SYSTEM)
	end
end

-- Native Default UI Compatibility Wrappers
function CST.SendCenterScreenTexture(message)
	CST.ShowAlert(message, false)
end

function CST.OnCorpseSkinDetected(mobId, isSelf)
	CST.ShowAlert("corpseskin", false)
end

function CST.CheckSplinteringFromText()
	local txtW = SystemData and SystemData.Text
	if not txtW then return end
	local ok, str = pcall(WStringToString, txtW)
	if ok and type(str) == "string" then
		local low = string.lower(str)
		if string.find(str, "破片", 1, true) or string.find(low, "splinter", 1, true) then
			CST.ShowAlert("splintering", false)
		end
	end
end

function CST.PreviewBanner(alertKey)
	CST.ShowAlert(alertKey or "bloodoath", true)
end

----------------------------------------------------------------
-- Lifecycle Handlers (Zero-Cost Idle Update)
----------------------------------------------------------------
function CST.Initialize()
	CST.Initialized = true
	CST.LoadSettings()
	CST.HideBanner()
	CST.ApplyLayout()
end

function CST.OnUpdate(timePassed)
	if not CST.IsShowing then return end
	local dt = tonumber(timePassed) or 0
	if dt <= 0 then return end
	CST.HideTimer = CST.HideTimer - dt
	if CST.HideTimer <= 0 then
		CST.HideBanner()
	end
end

Artemis.CenterScreenText = CST
