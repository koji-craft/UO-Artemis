----------------------------------------------------------------
-- Artemis Adventure Journal & Utility Tools Hub Module
-- File: Modules/EntertainmentHub.lua
--
-- Built 100% in Lua via Artemis.UI (Zero XML!).
-- Streamlined Adventure & Utility Suite:
-- 1. ControlBar [ツール] Entry + Action ID 5705 (Hotbar Draggable)
--    + Right-Click Quick Context Menu + Real Tarot Item Trigger
--    + Combat Auto-Mute Safety Guard.
-- 2. Tab 1 [◆ アイテム鑑定]:
--    - UO Imbuing Weight (錬成強度) & Property Intensity (達成率% + 進捗バー) Appraiser
--    - 2 Appraisal Actions: Target Single Item / Drag & Drop
--    - Supports Japanese & English OPL, auto-detects Equipment Type & Caps.
-- 3. Tab 2 [★ タロット]: Britannia Gypsy 3-Card Tarot Spread with UO TileArt,
--    Daily Deterministic Reading & Free Shuffle, Lucky Dungeon (1-Click Map Nav) & UO Hue.
-- 4. Tab 3 [⚙ 辞書・時計]: Live Monster Name Japanese Dictionary & Britannia
--    Astronomical Clock / Dual Moon Phase quick-control hub.
--
-- Memory & Performance Design:
-- - Zero background Bestiary/Loot polling hooks (0.00ms idle overhead).
-- - Lazy UI construction + fixed pooled rows (0 CreateWindow on tab/page switch).
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.Entertainment = Artemis.Entertainment or {}
Artemis.EntertainmentHub = Artemis.Entertainment -- Compatibility alias (BUG-311)

local Ent = Artemis.Entertainment
ArtemisEnt = Ent -- Global 1-dot alias required for UOSA C++ WindowRegisterEventHandler

Ent.ACTION_ID        = 5705
Ent.ICON_ID          = 890094 -- BUG-512: Dedicated 64x64 full-bleed ARTEMIS Tools icon (replaces white orb 890066)
Ent.WindowName       = "ArtemisEntertainmentHub"
Ent.ToastBannerName  = "ArtemisAchieveToast"

-- Persistent Feature Switches
Ent.ToastFXEnabled       = true
Ent.CombatMuteEnabled    = false
Ent.ItemTriggerEnabled   = true

-- UI & Sub-Mode State
Ent.ActiveTab            = "appraise"
Ent.AppraiseTargetMode   = nil -- nil | "single"
Ent.AppraiseResult       = nil
Ent.AppraiseStatusMsg    = "［単体鑑定］またはアイテムをドロップして鑑定してください。"

Ent.AutoHiddenByWar      = false
Ent.ManualOpenSafeUntil  = 0

-- Toast Notification Queue (Pooled single banner)
Ent.ToastQueue           = {}
Ent.ToastRemain          = 0
Ent.ToastTotal           = 4.2

-- Tarot State
Ent.TarotDrawn           = false
Ent.TarotCards           = {}
Ent.TarotSummary         = nil

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function S(val)
	if type(val) == "string" then return val end
	if Artemis and Artemis.S then
		return Artemis.S(val)
	end
	if val and WStringToString then
		return WStringToString(val)
	end
	return ""
end

----------------------------------------------------------------
-- 1. Static Master Catalogs
----------------------------------------------------------------
Ent.Tabs = {
	{ id = "appraise",  group = "play", label = "アイテム鑑定",       enLabel = "Item Appraisal",    tooltip = "装備のUO錬成強度・達成率の単体鑑定を行います" },
	{ id = "rare_drop", group = "play", label = "レア発見辞書",       enLabel = "Rare Drop Dict",    tooltip = "レアアイテム発見時の10秒虹色ビネット・30秒枠強調・マスター＆ユーザー2層辞書を管理します" },
	{ id = "dict",      group = "play", label = "日本語辞書",         enLabel = "JP Dictionary",     tooltip = "モンスター名・死体名の日本語辞書置換のON/OFF・再読込・適用範囲・管理画面を操作します" },
	{ id = "clock",    group = "play", label = "天体時計",           enLabel = "Chrono Clock",      tooltip = "ブリタニア時刻・Trammel/Felucca月齢・天体時計ガジェットの表示設定を行います" },
	{ id = "tarot",    group = "play", label = "タロット占い",       enLabel = "Tarot Reading",     tooltip = "ジプシーの3枚タロット占い・今日の運勢・ラッキー狩場ナビを開きます" },
	{ id = "sysinfo",  group = "pc",   label = "PC情報・2GB監視",    enLabel = "PC Info & 2GB Mem", tooltip = "Vulkan稼働状態・GPU/VRAM・32bit仮想空間(上限2048MB)・GC掃除・常駐窓表示を行います" },
	{ id = "sysmeter", group = "pc",   label = "3Dシステムメーター", enLabel = "3D System Meter",   tooltip = "3Dタコメーター（FPS/WD/応答時間/Luaヒープ等）の表示・レイアウト・各計器ON/OFFを設定します" },
	{ id = "bench",    group = "pc",   label = "描画ベンチマーク",   enLabel = "Render Benchmark",  tooltip = "10秒3ステージの描画ベンチマークを実行してDX9/Vulkanのフレーム性能を測定します" },
}

Ent.MoonPhaseNamesJp = {
	[0] = "新月",
	[1] = "三日月",
	[2] = "上弦の月",
	[3] = "十三夜",
	[4] = "満月",
	[5] = "十八夜",
	[6] = "下弦の月",
	[7] = "有明の月",
}

Ent.MoonPhaseNamesEn = {
	[0] = "New Moon",
	[1] = "Waxing Crescent",
	[2] = "First Quarter",
	[3] = "Waxing Gibbous",
	[4] = "Full Moon",
	[5] = "Waning Gibbous",
	[6] = "Last Quarter",
	[7] = "Waning Crescent",
}

Ent.MnrScopeDefs = {
	{ key = "dock",      label = "ドック" },
	{ key = "overhead",  label = "頭上" },
	{ key = "objhandle", label = "ハンドル" },
	{ key = "targethud", label = "タゲHUD" },
	{ key = "healthbar", label = "単体バー" },
}

Ent.TarotDeck = {
	{ id = 1,  name = "I. 謙譲 (Humility)",       tile = 4779, up = "初心に返ることで思わぬ幸運が舞い込む暗示",       rev = "慢心に注意。足元の装備耐久と秘薬を確認吉" },
	{ id = 2,  name = "II. 誠実 (Honesty)",       tile = 4773, up = "魔法と知性が冴え渡る日。新戦術の試行に最適",     rev = "鑑定ミスや掘り出し物の見落としに気をつけて" },
	{ id = 3,  name = "III. 慈悲 (Compassion)",   tile = 4774, up = "仲間や愛馬との絆が最大の武器になる吉兆",         rev = "回復タイミングは早めを意識すると安定します" },
	{ id = 4,  name = "IV. 武勇 (Valor)",         tile = 4776, up = "強敵との真っ向勝負に勝機あり！大物狙いの好機",   rev = "深追いは禁物。退き際を見極めれば無傷で凱旋" },
	{ id = 5,  name = "V. 正義 (Justice)",        tile = 4779, up = "努力が正統な戦利品として報われる黄金の導き",     rev = "偏った狩場より普段行かない場所にお宝の気配" },
	{ id = 6,  name = "VI. 献身 (Sacrifice)",     tile = 4773, up = "先行投資や装備新調が大きなリターンを生む日",     rev = "無理な連戦は避け、こまめな銀行帰還が吉" },
	{ id = 7,  name = "VII. 名誉 (Honor)",        tile = 4774, up = "一騎討ちで真価を発揮！徳と名声が高まる好日",     rev = "囲まれる前に各個撃破の立ち回りを心がけて" },
	{ id = 8,  name = "VIII. 霊性 (Spirituality)", tile = 4776, up = "直感が的中する神秘の日。レア遭遇率が上昇中",     rev = "迷った時は最初の直感を信じて扉を開けよう" },
	{ id = 9,  name = "IX. 運命の輪 (Fortune)",   tile = 4779, up = "思わぬ神引き・大逆転のチャンスが到来！",         rev = "波が激しい日。調子が良いうちに利益確定を" },
	{ id = 10, name = "X. 太陽 (The Sun)",        tile = 4773, up = "すべてが順風満帆！金運・戦闘運ともに最高潮",     rev = "小さな幸運を積み重ねることで大金に繋がる日" },
	{ id = 11, name = "XI. 星 (The Star)",        tile = 4774, up = "長年の目標やスキル上げが大きく前進する吉日",     rev = "焦らずマイペースな旅路が最高の癒やしを生む" },
	{ id = 12, name = "XII. 世界 (The World)",    tile = 4776, up = "完全調和の最高カード！ブリタニア中が味方する",   rev = "あと一歩で完成。仕上げのひと振りを大切に" },
}

Ent.LuckySpots = {
	{ name = "デスパイス (Despise)",         x = 1298, y = 1082, facet = 1, mob = "土エレ・トロール・オーガ系" },
	{ name = "シェイム (Shame)",             x = 511,  y = 1565, facet = 1, mob = "エレメンタル・メイジ系" },
	{ name = "ロング (Wrong)",               x = 2043, y = 238,  facet = 1, mob = "リザードマン・処刑人系" },
	{ name = "コブトス (Covetous)",          x = 2498, y = 921,  facet = 1, mob = "ハーピー・ゲイザー・不死系" },
	{ name = "ヒスロス (Hythloth)",          x = 4721, y = 3824, facet = 1, mob = "デーモン・ガーゴイル悪魔系" },
	{ name = "ダスタード (Destard)",         x = 1176, y = 2637, facet = 1, mob = "ドラゴン・ドレイク爬虫類系" },
	{ name = "ディシート (Deceit)",          x = 4111, y = 434,  facet = 1, mob = "スケルトン・リッチ不死系" },
	{ name = "ドゥーム (Doom 入口)",         x = 2367, y = 1268, facet = 3, mob = "ボス・高難度アンデッド系" },
	{ name = "イルシェナー・武勇ゲート前",   x = 528,  y = 216,  facet = 2, mob = "チャンピオン・亜人系" },
	{ name = "徳之諸島・ファンダンサー道場", x = 977,  y = 342,  facet = 4, mob = "忍・悪魔・東方モンスター系" },
}

Ent.LuckyColors = {
	{ name = "ロイヤルブルー",   hue = 1154, rgb = { r = 68,  g = 152, b = 255 } },
	{ name = "ピュアホワイト",   hue = 1153, rgb = { r = 242, g = 246, b = 255 } },
	{ name = "ブレイズオレンジ", hue = 1161, rgb = { r = 255, g = 142, b = 36  } },
	{ name = "アイスグリーン",   hue = 1152, rgb = { r = 92,  g = 238, b = 208 } },
	{ name = "クリムゾンレッド", hue = 33,   rgb = { r = 238, g = 64,  b = 72  } },
	{ name = "アンティーク金",   hue = 1266, rgb = { r = 248, g = 204, b = 56  } },
	{ name = "アメジスト紫",     hue = 1168, rgb = { r = 192, g = 112, b = 255 } },
	{ name = "エメラルド翠",     hue = 68,   rgb = { r = 56,  g = 224, b = 104 } },
}

----------------------------------------------------------------
-- 2. Settings Persistence
----------------------------------------------------------------
function Ent.IsInCombatDanger()
	local ps = WindowData and WindowData.PlayerStatus
	if not ps then return false end
	if ps.InWarMode == true then return true end
	local curHp = tonumber(ps.CurrentHealth) or 0
	local maxHp = tonumber(ps.MaxHealth) or 0
	if maxHp > 0 and curHp > 0 and (curHp / maxHp) < 0.72 then
		return true
	end
	return false
end

function Ent.LoadSettings()
	if not Interface then return end
	if Interface.LoadBoolean then
		Ent.ToastFXEnabled       = Interface.LoadBoolean("Artemis_Opt_Entertainment_ToastFX", true)
		Ent.CombatMuteEnabled    = Interface.LoadBoolean("Artemis_Opt_Entertainment_CombatMute", false)
		if not Interface.LoadBoolean("Artemis_Ent_MigratedCombatMuteOff_v1", false) then
			Ent.CombatMuteEnabled = false
			if Interface.SaveBoolean then
				Interface.SaveBoolean("Artemis_Opt_Entertainment_CombatMute", false)
				Interface.SaveBoolean("Artemis_Ent_MigratedCombatMuteOff_v1", true)
			end
		end
		Ent.ItemTriggerEnabled   = Interface.LoadBoolean("Artemis_Opt_Entertainment_ItemTrigger", true)
	end
end

function Ent.SaveSettings()
	if not Interface then return end
	if Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_Opt_Entertainment_ToastFX", Ent.ToastFXEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_CombatMute", Ent.CombatMuteEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_ItemTrigger", Ent.ItemTriggerEnabled == true)
	end
	Ent.UpdateControlBarVisual()
end

function Ent.RegisterSettingsSchema()
	if not Artemis.Settings or not Artemis.Settings.RegisterModule then
		return
	end
	Artemis.Settings.RegisterModule("Entertainment", {
		title = "冒険手帳・便利ツール",
		order = 7,
	}, {
		{
			key      = "CombatMute",
			label    = "① 戦時・戦闘中の自動退避＆通知保護",
			desc     = "Warモード突入時や戦闘中はハブ画面を自動で一時退避し、非戦闘通知を戦闘後まで保留します。",
			type     = "boolean",
			default  = false,
			onChange = function(v)
				Ent.CombatMuteEnabled = (v == true)
				Ent.RefreshHubUI()
			end,
		},
	})
end

----------------------------------------------------------------
-- 3. TileArt Helper & Card Drag Binding
----------------------------------------------------------------
local function ApplyTileArtToIconButton(btnName, objectType, hueId)
	if not btnName or not DoesWindowNameExist(btnName) then return end
	local iconElem = btnName .. "Icon"
	if not DoesWindowNameExist(iconElem) then return end

	if EquipmentData and EquipmentData.UpdateItemIcon and objectType and objectType > 0 then
		pcall(EquipmentData.UpdateItemIcon, iconElem, {
			objectType = tonumber(objectType) or 0,
			hueId      = tonumber(hueId) or 0,
		})
		WindowClearAnchors(iconElem)
		WindowAddAnchor(iconElem, "center", btnName, "center", 0, 0)
		WindowSetShowing(iconElem, true)
	end
end

local function BindInnerCardDragToHub(cardName)
	local UI = Artemis.UI
	if UI and UI.Cards and UI.Cards[cardName] then
		UI.Cards[cardName].handleInput = true
	end
	if WindowSetHandleInput and cardName and DoesWindowNameExist(cardName) then
		WindowSetHandleInput(cardName, true)
	end
end


----------------------------------------------------------------
-- 4. Shared Discovery & Spotlight Toast Banner
----------------------------------------------------------------
function Ent.EnsureToastBanner()
	local bWin = Ent.ToastBannerName
	if DoesWindowNameExist(bWin) then return end
	local UI = Artemis.UI
	if not UI then return end

	UI.CreateWindow({
		name       = bWin,
		width      = 388,
		height     = 58,
		point      = "top",
		x          = 0,
		y          = 52,
		visible    = false,
		movable    = true,
		savePos    = true,
		bg         = { r = 18, g = 22, b = 32, a = 0.95 },
		border     = { r = 245, g = 192, b = 56, a = 0.98 },
		accent     = { r = 250, g = 204, b = 21, a = 1.0 },
		onRClick   = function()
			Ent.ToastRemain = 0
			WindowSetShowing(bWin, false)
		end,
	})

	UI.CreateIconButton(bWin, bWin .. "IconSlot", {
		x       = 10,
		y       = 9,
		width   = 40,
		height  = 40,
		style   = "active",
		tooltip = "クリックでエンタメ＆冒険ハブを開きます",
		onClick = function()
			Ent.OpenTab(Ent.ToastTargetTab or "stamps")
		end,
	})

	UI.CreateLabel(bWin, bWin .. "Header", {
		text      = "★ 実績解除！",
		x         = 58,
		y         = 8,
		width     = 316,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateLabel(bWin, bWin .. "Detail", {
		text      = "",
		x         = 58,
		y         = 29,
		width     = 316,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 241, g = 245, b = 249 },
	})
end

function Ent.PushToast(headerText, detailText, tileArtId, hueId, targetTab)
	if not Ent.ToastFXEnabled then return end
	if #Ent.ToastQueue >= 8 then return end
	table.insert(Ent.ToastQueue, {
		header = headerText,
		detail = detailText,
		tile   = tileArtId or 3823,
		hue    = hueId or 0,
		tab    = targetTab or "stamps",
	})
end

function Ent.ShowNextToast()
	if #Ent.ToastQueue == 0 then return end
	if Ent.CombatMuteEnabled and Ent.IsInCombatDanger() then
		return
	end

	local item = table.remove(Ent.ToastQueue, 1)
	if not item then return end

	Ent.EnsureToastBanner()
	local bWin = Ent.ToastBannerName
	if not DoesWindowNameExist(bWin) then return end

	Ent.ToastTargetTab = item.tab or "stamps"
	Artemis.UI.SetText(bWin .. "Header", item.header, { r = 250, g = 204, b = 21 })
	Artemis.UI.SetText(bWin .. "Detail", item.detail, { r = 241, g = 245, b = 249 })
	ApplyTileArtToIconButton(bWin .. "IconSlot", item.tile, item.hue)

	WindowSetAlpha(bWin, 1.0)
	WindowSetShowing(bWin, true)
	Ent.ToastRemain = Ent.ToastTotal
end

----------------------------------------------------------------
-- 5. Item Appraisal Engine (UO Imbuing Weight & Property Intensity)
----------------------------------------------------------------
Ent.APPRAISE_RULES = {
	-- Weapon & Combat Core (Exact UO Japanese Client OPL names + English patterns)
	{ key = "hll",        label = "ライフリーチ",      weight = 110, maxDefault = 50,  patterns = { "hit life leech", "ライフリーチ", "ライフ吸収" } },
	{ key = "hml",        label = "マナリーチ",        weight = 110, maxDefault = 50,  patterns = { "hit mana leech", "マナリーチ", "マナ吸収" } },
	{ key = "hsl",        label = "スタミナリーチ",    weight = 110, maxDefault = 50,  patterns = { "hit stamina leech", "スタミナリーチ", "スタミナ吸収" } },
	{ key = "hla",        label = "命中低下",          weight = 110, maxDefault = 50,  patterns = { "hit lower attack", "命中低下", "攻撃低下" } },
	{ key = "hld",        label = "回避低下",          weight = 130, maxDefault = 50,  patterns = { "hit lower defense", "回避低下" } },
	{ key = "h_light",    label = "ライトニング",      weight = 140, maxDefault = 50,  patterns = { "hit lightning", "ライトニング" } },
	{ key = "h_fball",    label = "ファイアボール",    weight = 140, maxDefault = 50,  patterns = { "hit fireball", "ファイアボール" } },
	{ key = "h_harm",     label = "ハーム",            weight = 110, maxDefault = 50,  patterns = { "hit harm", "ハーム" } },
	{ key = "h_arrow",    label = "マジックアロー",    weight = 120, maxDefault = 50,  patterns = { "hit magic arrow", "マジックアロー" } },
	{ key = "h_dispel",   label = "ディスペル",        weight = 100, maxDefault = 50,  patterns = { "hit dispel", "ディスペル" } },
	{ key = "h_afire",    label = "炎エリア",          weight = 100, maxDefault = 50,  patterns = { "hit fire area", "炎エリア" } },
	{ key = "h_acold",    label = "冷気エリア",        weight = 100, maxDefault = 50,  patterns = { "hit cold area", "冷気エリア" } },
	{ key = "h_apoi",     label = "毒エリア",          weight = 100, maxDefault = 50,  patterns = { "hit poison area", "毒エリア" } },
	{ key = "h_aene",     label = "エネルギーエリア",  weight = 100, maxDefault = 50,  patterns = { "hit energy area", "エネルギーエリア" } },
	{ key = "h_aphys",    label = "物理エリア",        weight = 100, maxDefault = 50,  patterns = { "hit physical area", "物理エリア" } },
	{ key = "ssi",        label = "速度",              weight = 110, maxDefault = 30,  maxWeapon = 30, maxJewelry = 10, maxArmor = 10, requirePct = true, patterns = { "swing speed increase", "速度" } },
	{ key = "di",         label = "武器ダメージ",      weight = 100, maxDefault = 50,  maxWeapon = 50, maxJewelry = 25, maxArmor = 25, requirePct = true, patterns = { "damage increase", "武器ダメージ" } },
	{ key = "hci",        label = "命中",              weight = 130, maxDefault = 15,  requirePct = true, patterns = { "hit chance increase", "命中" } },
	{ key = "dci",        label = "回避",              weight = 110, maxDefault = 15,  requirePct = true, patterns = { "defense chance increase", "回避" } },
	{ key = "sc",         label = "スペルチャネル",    weight = 100, maxDefault = 1,   isBool = true, patterns = { "spell channeling", "スペルチャネル", "魔法詠唱可" } },
	{ key = "ubws",       label = "最良武器スキル",    weight = 150, maxDefault = 1,   isBool = true, patterns = { "use best weapon skill", "最良武器スキル" } },
	{ key = "magewep",    label = "メイジ武器",        weight = 100, maxDefault = 1,   isBool = true, patterns = { "mage weapon", "メイジ武器", "魔道武器" } },
	{ key = "velocity",   label = "ベロシティ",        weight = 140, maxDefault = 50,  patterns = { "velocity", "ベロシティ" } },
	{ key = "balanced",   label = "バランス",          weight = 150, maxDefault = 1,   isBool = true, patterns = { "balanced", "バランス" } },
	-- Casting & Magic
	{ key = "fc",         label = "キャスト速度",      weight = 140, maxDefault = 1,   patterns = { "faster casting", "キャスト速度", "ファストキャスト" } },
	{ key = "fcr",        label = "キャストリカバリ",  weight = 120, maxDefault = 3,   patterns = { "faster cast recovery", "キャストリカバリ" } },
	{ key = "sdi",        label = "魔法ダメージ",      weight = 100, maxDefault = 12,  maxJewelry = 12, maxBook = 12, patterns = { "spell damage increase", "魔法ダメージ" } },
	{ key = "lmc",        label = "マナコスト",        weight = 110, maxDefault = 8,   allowNegative = true, patterns = { "lower mana cost", "マナコスト" } },
	{ key = "lrc",        label = "秘薬コスト",        weight = 100, maxDefault = 20,  allowNegative = true, patterns = { "lower reagent cost", "秘薬コスト" } },
	{ key = "cf",         label = "詠唱集中",          weight = 100, maxDefault = 3,   patterns = { "casting focus", "詠唱集中" } },
	-- BUG-453: Parenthesized elemental eaters MUST precede untyped "ヒットポイント変換" (eater_dmg)
	{ key = "eater_kin",  label = "物理イーター",      weight = 100, maxDefault = 15,  patterns = { "kinetic eater", "物理イーター", "ヒットポイント変換(物理)", "ヒットポイント変換（物理）" } },
	{ key = "eater_fire", label = "炎イーター",        weight = 100, maxDefault = 15,  patterns = { "fire eater", "炎イーター", "ヒットポイント変換(炎)", "ヒットポイント変換（炎）" } },
	{ key = "eater_cold", label = "冷気イーター",      weight = 100, maxDefault = 15,  patterns = { "cold eater", "冷気イーター", "ヒットポイント変換(冷気)", "ヒットポイント変換（冷気）" } },
	{ key = "eater_poi",  label = "毒イーター",        weight = 100, maxDefault = 15,  patterns = { "poison eater", "毒イーター", "ヒットポイント変換(毒)", "ヒットポイント変換（毒）" } },
	{ key = "eater_ene",  label = "エネルギーイーター",weight = 100, maxDefault = 15,  patterns = { "energy eater", "エネルギーイーター", "ヒットポイント変換(エネルギー)", "ヒットポイント変換（エネルギー）" } },
	{ key = "eater_dmg",  label = "ダメージイーター",  weight = 100, maxDefault = 15,  patterns = { "damage eater", "ダメージイーター", "ヒットポイント変換" } },
	{ key = "soulchg",    label = "ソウルチャージ",    weight = 100, maxDefault = 20,  patterns = { "soul charge", "ソウルチャージ" } },
	{ key = "resonate",   label = "共鳴",              weight = 100, maxDefault = 20,  patterns = { "resonance", "共鳴", "レゾナンス" } },
	{ key = "splinter",   label = "破砕武器",          weight = 110, maxDefault = 30,  patterns = { "splintering weapon", "破砕武器", "スプリンター", "破片残留" } },
	{ key = "h_fatigue",  label = "疲労",              weight = 110, maxDefault = 50,  patterns = { "hit fatigue", "疲労", "スタミナダウン" } },
	{ key = "h_mdrain",   label = "マナドレイン",      weight = 110, maxDefault = 50,  patterns = { "hit mana drain", "マナドレイン", "マナダウン" } },
	{ key = "h_curse",    label = "呪い",              weight = 110, maxDefault = 50,  patterns = { "hit curse", "呪い" } },
	{ key = "r_para",     label = "反撃麻痺",          weight = 100, maxDefault = 1,   isBool = true, patterns = { "reactive paralyze", "反撃麻痺" } },
	{ key = "blust",      label = "戦意高揚",          weight = 100, maxDefault = 1,   isBool = true, patterns = { "battle lust", "戦意高揚", "バトルラスト" } },
	-- Vitals & Stats
	{ key = "mr",         label = "マナ回復",          weight = 100, maxDefault = 3,   patterns = { "mana regeneration", "マナ回復" } },
	{ key = "hpr",        label = "HP回復",            weight = 100, maxDefault = 2,   patterns = { "hit point regeneration", "hp回復", "ヒットポイント回復" } },
	{ key = "sr",         label = "スタミナ回復",      weight = 100, maxDefault = 3,   patterns = { "stamina regeneration", "スタミナ回復" } },
	{ key = "hpi",        label = "ヒットポイント",    weight = 110, maxDefault = 5,   patterns = { "hit point increase", "hp増加", "hp:", "ヒットポイント" } },
	{ key = "si",         label = "スタミナ",          weight = 110, maxDefault = 8,   patterns = { "stamina increase", "スタミナ増加", "スタミナ:" } },
	{ key = "mi",         label = "マナ",              weight = 110, maxDefault = 8,   patterns = { "mana increase", "マナ増加", "マナ:" } },
	{ key = "str",        label = "STR",               weight = 110, maxDefault = 8,   patterns = { "strength bonus", "strボーナス", "str:" } },
	{ key = "dex",        label = "DEX",               weight = 110, maxDefault = 8,   patterns = { "dexterity bonus", "dexボーナス", "dex:" } },
	{ key = "int",        label = "INT",               weight = 110, maxDefault = 8,   patterns = { "intelligence bonus", "intボーナス", "int:" } },
	-- Utility
	{ key = "luck",       label = "幸運",              weight = 100, maxDefault = 100, patterns = { "luck", "幸運" } },
	{ key = "rpd",        label = "ダメージ反射",      weight = 100, maxDefault = 15,  patterns = { "reflect physical damage", "ダメージ反射" } },
	{ key = "ep",         label = "ポーション強化",    weight = 100, maxDefault = 25,  patterns = { "enhance potions", "ポーション強化", "ポーション効果" } },
	{ key = "lreq",       label = "装備条件緩和",      weight = 100, maxDefault = 100, allowNegative = true, patterns = { "lower requirements", "装備条件緩和" } },
	{ key = "selfrep",    label = "自己修復",          weight = 100, maxDefault = 5,   patterns = { "self repair", "自己修復", "耐久自動回復" } },
	{ key = "ns",         label = "Night Sight",       weight = 50,  maxDefault = 1,   isBool = true, patterns = { "night sight", "ナイトサイト", "夜間視力" } },
	-- Resistances
	{ key = "res_phys",   label = "物理抵抗",          weight = 100, maxDefault = 15,  isResist = true, patterns = { "physical resist", "物理抵抗" } },
	{ key = "res_fire",   label = "炎抵抗",            weight = 100, maxDefault = 15,  isResist = true, patterns = { "fire resist", "炎抵抗" } },
	{ key = "res_cold",   label = "冷気抵抗",          weight = 100, maxDefault = 15,  isResist = true, patterns = { "cold resist", "冷気抵抗" } },
	{ key = "res_poi",    label = "毒抵抗",            weight = 100, maxDefault = 15,  isResist = true, patterns = { "poison resist", "毒抵抗" } },
	{ key = "res_ene",    label = "エネルギー抵抗",    weight = 100, maxDefault = 15,  isResist = true, patterns = { "energy resist", "エネルギー抵抗" } },
}

local SUPER_SLAYER_KEYS = {
	"repond", "undead", "elemental", "demon", "daemon", "arachnid", "reptilian", "fey",
	"亜人", "アンデッド", "エレメンタル", "悪魔", "蜘蛛", "爬虫類", "妖精",
}

local function TrimStr(s)
	return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"))
end

-- Extract first numeric value; rejects negative penalties (e.g. FC -1) unless allowNegative (e.g. JP LMC -8%)
local function ExtractFirstPositiveNumber(str, allowNegative)
	local norm = string.gsub(string.gsub(tostring(str or ""), "－", "-"), "＋", "+")
	local sign, digits = string.match(norm, "([%+%-]?)(%d+)")
	if not digits then return 0 end
	local n = tonumber(digits) or 0
	if sign == "-" and not allowNegative then return 0 end
	return n
end

local function IsNonMagicMetaLine(low, raw)
	if string.find(low, "weapon speed", 1, true)
		or string.find(low, "weapon damage", 1, true)
		or string.find(low, "strength requirement", 1, true)
		or string.find(low, "durability", 1, true)
		or string.find(low, "weight:", 1, true)
		or string.find(low, "one-handed weapon", 1, true)
		or string.find(low, "two-handed weapon", 1, true)
		or string.find(low, "skill required", 1, true)
		or string.find(low, "insured", 1, true)
		or string.find(low, "blessed", 1, true)
		or string.find(raw, "武器速度", 1, true)
		or string.find(raw, "基礎ダメージ", 1, true)
		or string.find(raw, "必要STR", 1, true)
		or string.find(raw, "装備STR", 1, true)
		or string.find(low, "装備str", 1, true)
		or string.find(raw, "回避上限", 1, true)
		or string.find(low, "defense chance cap", 1, true)
		or string.find(raw, "必要str", 1, true)
		or string.find(raw, "耐久度", 1, true)
		or string.find(raw, "耐久性", 1, true)
		or string.find(raw, "重量:", 1, true)
		or string.find(raw, "片手武器", 1, true)
		or string.find(raw, "両手武器", 1, true)
		or string.find(raw, "使用スキル", 1, true)
		or string.find(raw, "アイテム保険", 1, true)
		or raw == "保険"
		or string.find(raw, "ブレス属性", 1, true)
		or string.find(raw, "ダメージタイプ", 1, true)
		or string.find(raw, "物理ダメージ", 1, true)
		or string.find(raw, "炎ダメージ", 1, true)
		or string.find(raw, "冷気ダメージ", 1, true)
		or string.find(raw, "毒ダメージ", 1, true)
		or string.find(raw, "エネルギーダメージ", 1, true)
	then
		return true
	end
	-- Weapon speed line like "速度 3s" / "speed 3.25s"
	if string.match(low, "%d+%.?%d*s$") then
		return true
	end
	return false
end

local function DetectEquipCategory(linesLower, linesRaw)
	local joined = table.concat(linesLower, "\n")
	local joinedRaw = table.concat(linesRaw, "\n")
	if string.find(joined, "two-handed weapon", 1, true)
		or string.find(joinedRaw, "両手武器", 1, true)
	then
		return "weapon_2h", "両手武器"
	end
	if string.find(joined, "one-handed weapon", 1, true)
		or string.find(joinedRaw, "片手武器", 1, true)
	then
		return "weapon_1h", "片手武器"
	end
	if string.find(joined, "weapon damage", 1, true)
		or string.find(joined, "weapon speed", 1, true)
		or string.find(joinedRaw, "基礎ダメージ", 1, true)
	then
		return "weapon_1h", "武器"
	end
	if string.find(joined, "spellbook", 1, true)
		or string.find(joined, "spells", 1, true)
		or string.find(joined, "スペルブック", 1, true)
		or string.find(joined, "秘術書", 1, true)
		or (string.find(joined, "呪文", 1, true) and string.find(joined, "個", 1, true))
	then
		return "spellbook", "スペルブック"
	end
	if string.find(joined, "shield", 1, true)
		or string.find(joined, "buckler", 1, true)
		or string.find(joined, "盾", 1, true)
	then
		return "shield", "盾"
	end
	local nameLow = linesLower[1] or ""
	-- BUG-348: Exclude Ringmail / armor piece names before checking jewelry so
	-- "Ringmail Tunic" / "リング チュニック" etc. are properly classified as armor.
	local isArmorPieceName = string.find(nameLow, "ringmail", 1, true)
		or string.find(nameLow, "リングメイル", 1, true)
		or string.find(nameLow, "チュニック", 1, true)
		or string.find(nameLow, "グローブ", 1, true)
		or string.find(nameLow, "スリーブ", 1, true)
		or string.find(nameLow, "レギンス", 1, true)
		or string.find(nameLow, "鎧", 1, true)
		or string.find(nameLow, "%f[%a]tunic%f[%A]")
		or string.find(nameLow, "%f[%a]gloves%f[%A]")
		or string.find(nameLow, "%f[%a]sleeves%f[%A]")
		or string.find(nameLow, "%f[%a]leggings%f[%A]")
	if not isArmorPieceName and (
		string.find(nameLow, "%f[%a]ring%f[%A]")
		or string.find(nameLow, "bracelet", 1, true)
		or string.find(nameLow, "earring", 1, true)
		or string.find(nameLow, "指輪", 1, true)
		or string.find(nameLow, "ブレスレット", 1, true)
		or string.find(nameLow, "腕輪", 1, true)
		or string.find(nameLow, "イヤリング", 1, true)
	) then
		return "jewelry", "アクセ"
	end
	if string.find(joined, "talisman", 1, true) or string.find(joined, "タリスマン", 1, true) then
		return "talisman", "タリスマン"
	end
	if string.find(joined, "durability", 1, true)
		or string.find(joined, "耐久度", 1, true)
		or string.find(joined, "physical resist", 1, true)
		or string.find(joined, "物理抵抗", 1, true)
	then
		return "armor", "防具"
	end
	return "item", "装備/その他"
end

-- BUG-451: Separate random loot intensity tiers (e.g. "アーティファクト (低級)", "Lesser Artifact")
-- from true named artifacts (e.g. "Artifact Rarity 10", "アーティファクト強度 10").
local EN_LOOT_TIERS = {
	["minor magic item"]   = true,
	["lesser magic item"]  = true,
	["greater magic item"] = true,
	["major magic item"]   = true,
	["minor artifact"]     = true,
	["lesser artifact"]    = true,
	["greater artifact"]   = true,
	["major artifact"]     = true,
	["legendary artifact"] = true,
	["mythic artifact"]    = true,
}

local function DetectLootTier(low, raw)
	local trimmed = TrimStr(raw)
	if trimmed == "" then return nil end
	local normLow = string.lower(TrimStr(low))
	if EN_LOOT_TIERS[normLow] then
		return trimmed
	end
	local normParen = string.gsub(string.gsub(trimmed, "（", "("), "）", ")")
	local afInner = string.match(normParen, "^アーティファクト%s*%(([^%)]+)%)$")
	if afInner and TrimStr(afInner) ~= "" then
		return trimmed
	end
	local mgInner = string.match(normParen, "^マジックアイテム%s*%(([^%)]+)%)$")
	if mgInner and TrimStr(mgInner) ~= "" then
		return trimmed
	end
	if trimmed == "低級アーティファクト" or trimmed == "中級アーティファクト"
		or trimmed == "上級アーティファクト" or trimmed == "伝説級アーティファクト"
		or trimmed == "神話級アーティファクト" or trimmed == "マイナーアーティファクト"
		or trimmed == "メジャーアーティファクト"
	then
		return trimmed
	end
	return nil
end

local function IsTrueArtifactLine(low, raw)
	local trimmed = TrimStr(raw)
	local normLow = string.lower(TrimStr(low))
	if normLow == "artifact" or trimmed == "アーティファクト" then
		return true
	end
	if string.find(normLow, "artifact rarity", 1, true)
		or string.find(normLow, "artifact level", 1, true)
		or string.find(trimmed, "アーティファクト強度", 1, true)
		or string.find(trimmed, "アーティファクトレベル", 1, true)
		or string.find(trimmed, "アーティファクト レベル", 1, true)
	then
		return true
	end
	return false
end

-- BUG-453: Detect armor material for Luck 150+ special tier (leather / iron / stone only; wood/bone/dragon -> other)
local function DetectArmorMaterial(nameLow, nameRaw)
	if string.find(nameLow, "wood", 1, true) or string.find(nameLow, "bark", 1, true)
		or string.find(nameLow, "bone", 1, true) or string.find(nameLow, "dragon", 1, true)
		or string.find(nameLow, "umbrascale", 1, true)
		or string.find(nameRaw, "ウッド", 1, true) or string.find(nameRaw, "ボーン", 1, true)
		or string.find(nameRaw, "ドラゴン", 1, true) or string.find(nameRaw, "アンブラスケイル", 1, true)
		or string.find(nameRaw, "木", 1, true) or string.find(nameRaw, "骨", 1, true)
	then
		return "other"
	end
	if string.find(nameLow, "stone", 1, true) or string.find(nameRaw, "ストーン", 1, true) or string.find(nameRaw, "石", 1, true) then
		return "stone"
	end
	if string.find(nameLow, "leather", 1, true) or string.find(nameLow, "studded", 1, true)
		or string.find(nameLow, "hide", 1, true)
		or string.find(nameRaw, "レザー", 1, true) or string.find(nameRaw, "スタッド", 1, true)
		or string.find(nameRaw, "ハイド", 1, true) or string.find(nameRaw, "皮", 1, true)
		or string.find(nameRaw, "革", 1, true)
	then
		return "leather"
	end
	if string.find(nameLow, "plate", 1, true) or string.find(nameLow, "chain", 1, true)
		or string.find(nameLow, "ringmail", 1, true) or string.find(nameLow, "iron", 1, true)
		or string.find(nameLow, "cuirass", 1, true) or string.find(nameLow, "vambraces", 1, true)
		or string.find(nameLow, "helm", 1, true) or string.find(nameLow, "bascinet", 1, true)
		or string.find(nameLow, "gorget", 1, true) or string.find(nameLow, "gauntlets", 1, true)
		or string.find(nameLow, "greaves", 1, true) or string.find(nameLow, "hauberk", 1, true)
		or string.find(nameRaw, "プレート", 1, true) or string.find(nameRaw, "チェーン", 1, true)
		or string.find(nameRaw, "リングメイル", 1, true) or string.find(nameRaw, "鉄", 1, true)
		or string.find(nameRaw, "ガントレット", 1, true) or string.find(nameRaw, "ヘルム", 1, true)
		or string.find(nameRaw, "ゴルゲット", 1, true) or string.find(nameRaw, "グリーブ", 1, true)
		or string.find(nameRaw, "キュイラス", 1, true) or string.find(nameRaw, "バンブレイス", 1, true)
		or string.find(nameRaw, "兜", 1, true) or string.find(nameRaw, "鎧", 1, true)
	then
		return "iron"
	end
	return "other"
end

local function IsMedableArmorName(nameLow, nameRaw)
	if string.find(nameLow, "studded", 1, true) or string.find(nameLow, "bone", 1, true)
		or string.find(nameLow, "wood", 1, true) or string.find(nameLow, "plate", 1, true)
		or string.find(nameLow, "chain", 1, true) or string.find(nameLow, "ringmail", 1, true)
		or string.find(nameLow, "stone", 1, true)
		or string.find(nameRaw, "スタッド", 1, true) or string.find(nameRaw, "ボーン", 1, true)
		or string.find(nameRaw, "ウッド", 1, true) or string.find(nameRaw, "プレート", 1, true)
		or string.find(nameRaw, "チェーン", 1, true) or string.find(nameRaw, "リングメイル", 1, true)
		or string.find(nameRaw, "ストーン", 1, true)
	then
		return false
	end
	if string.find(nameLow, "leather", 1, true) or string.find(nameLow, "cloth", 1, true)
		or string.find(nameLow, "robe", 1, true)
		or string.find(nameRaw, "レザー", 1, true) or string.find(nameRaw, "クロス", 1, true)
		or string.find(nameRaw, "ローブ", 1, true) or string.find(nameRaw, "クローク", 1, true)
		or string.find(nameRaw, "マント", 1, true)
	then
		return true
	end
	return false
end

local function BuildNegSet(negTags)
	local negSet = {}
	for _, t in ipairs(negTags or {}) do
		if t == "補強不可" then negSet.brittle = true
		elseif t == "短命" or t == "アンティーク" then negSet.antique = true
		elseif t == "修理不可" then negSet.unrepairable = true end
	end
	return negSet
end

local function IsWeaponCategory(cat)
	return cat == "weapon" or cat == "weapon_1h" or cat == "weapon_2h"
end
Ent.IsWeaponCategory = IsWeaponCategory

-- BUG-454: Weapon speed-based leech imbuing cap & target weapon matchers
local function GetWeaponLeechMax(weaponSpeed)
	local sp = tonumber(weaponSpeed)
	if not sp or sp <= 0 then return 50 end
	return math.min(100, math.floor(sp * 25))
end

local function IsFullSpearName(nameLow, nameRaw)
	if string.find(nameLow, "short spear", 1, true) or string.find(nameRaw, "ショートスピア", 1, true)
		or string.find(nameLow, "pilum", 1, true) or string.find(nameRaw, "ピルム", 1, true)
	then
		return false
	end
	return (string.find(nameLow, "spear", 1, true) ~= nil) or (string.find(nameRaw, "スピア", 1, true) ~= nil)
end

local function IsWarriorTargetWeapon(nameLow, nameRaw)
	if IsFullSpearName(nameLow, nameRaw) then return true end
	return string.find(nameLow, "longsword", 1, true) ~= nil or string.find(nameRaw, "ロングソード", 1, true) ~= nil
		or string.find(nameLow, "bladed staff", 1, true) ~= nil or string.find(nameRaw, "ブレードスタッフ", 1, true) ~= nil
		or string.find(nameLow, "hammer pick", 1, true) ~= nil or string.find(nameLow, "hammer-pick", 1, true) ~= nil or string.find(nameRaw, "ハンマーピック", 1, true) ~= nil
		or string.find(nameLow, "soul glaive", 1, true) ~= nil or string.find(nameRaw, "ソウルグレイブ", 1, true) ~= nil
		or string.find(nameLow, "composite bow", 1, true) ~= nil or string.find(nameRaw, "コンポジットボウ", 1, true) ~= nil or string.find(nameRaw, "コンポジット・ボウ", 1, true) ~= nil
end

local function IsPvpSplinterTargetWeapon(nameLow, nameRaw)
	if IsFullSpearName(nameLow, nameRaw) then return true end
	return string.find(nameLow, "bokuto", 1, true) ~= nil or string.find(nameRaw, "木刀", 1, true) ~= nil
		or string.find(nameLow, "butcher knife", 1, true) ~= nil or string.find(nameLow, "cleaver", 1, true) ~= nil or string.find(nameRaw, "肉切包丁", 1, true) ~= nil or string.find(nameRaw, "肉切り包丁", 1, true) ~= nil
		or string.find(nameLow, "war fork", 1, true) ~= nil or string.find(nameLow, "warfork", 1, true) ~= nil or string.find(nameRaw, "ウォーフォーク", 1, true) ~= nil
		or string.find(nameLow, "pickaxe", 1, true) ~= nil or string.find(nameLow, "pick axe", 1, true) ~= nil or string.find(nameRaw, "ツルハシ", 1, true) ~= nil or string.find(nameRaw, "つるはし", 1, true) ~= nil
end

local function ResolveRuleMax(rule, cat, weaponSpeed)
	if (rule.key == "hml" or rule.key == "hll") and weaponSpeed and IsWeaponCategory(cat) then
		return GetWeaponLeechMax(weaponSpeed)
	end
	if IsWeaponCategory(cat) and rule.maxWeapon then return rule.maxWeapon end
	if cat == "armor" and rule.maxArmor then return rule.maxArmor end
	if cat == "jewelry" and rule.maxJewelry then return rule.maxJewelry end
	if cat == "shield" and rule.maxShield then return rule.maxShield end
	if cat == "spellbook" and rule.maxBook then return rule.maxBook end
	return rule.maxDefault or 1
end

-- Official UO Max Imbuing Weight by Equipment Type & Quality (HQ = Exceptional, NQ = Normal)
local function ResolveMaxImbuingWeight(cat, isHQ)
	if cat == "weapon_2h" then
		return isHQ and 550 or 500
	elseif cat == "weapon_1h" or cat == "weapon" then
		return isHQ and 500 or 450
	elseif cat == "armor" or cat == "shield" then
		return isHQ and 450 or 400
	else
		-- Jewelry / Spellbook / Talisman
		return 500
	end
end

local function ResolveAppraiseGrade(totalWeight, maxTotalWeight)
	local cap = math.max(400, tonumber(maxTotalWeight) or 500)
	local ratio = (tonumber(totalWeight) or 0) / cap
	if ratio >= 1.10 then
		return "SS", { r = 255, g = 216, b = 72  }
	elseif ratio >= 0.95 then
		return "S",  { r = 255, g = 164, b = 64  }
	elseif ratio >= 0.75 then
		return "A",  { r = 96,  g = 224, b = 255 }
	elseif ratio >= 0.50 then
		return "B",  { r = 112, g = 232, b = 136 }
	else
		return "C",  { r = 168, g = 180, b = 196 }
	end
end

-- 5.2 Accessory 30-Skill Mastery & Endgame Appraisal Catalog (Imbuing Groups 1..5 / BUG-452)
Ent.SKILL_APPRAISE_CATALOG = {
	-- Group 1
	{ id = "swords",   grp = 1, name = "剣術",       rank = "A", role = "main",     tag = "[A:2way副武器に◎/マスはリアル]", tip = "2way副武器・命中/SPM◎。オンスロート等マスタリーはリアル値", patterns = { "swordsmanship", "剣術" } },
	{ id = "mace",     grp = 1, name = "棍術",       rank = "A", role = "main",     tag = "[A:2way副武器に◎/マスはリアル]", tip = "2way副武器・命中/SPM◎。Toughness/Stagger等マスタリーはリアル値", patterns = { "mace fighting", "棍術" } },
	{ id = "fencing",  grp = 1, name = "槍術",       rank = "A", role = "main",     tag = "[A:2way副武器に◎/マスはリアル]", tip = "2way副武器・命中/SPM◎。Pierce/Thrust等マスタリーはリアル値", patterns = { "fencing", "槍術" } },
	{ id = "magery",   grp = 1, name = "魔法",       rank = "S", role = "main",     tag = "[S:メイジ/対人中核◎]", tip = "メイジ・テイマー・対人全般で最優先枠。Death Ray等マスタリーはリアル値", patterns = { "magery", "魔法" } },
	{ id = "music",    grp = 1, name = "音楽",       rank = "B", role = "sub",      tag = "[B:バード2種〜需要あり]", tip = "バード系2種以上の同時付きで需要あり。マスタリー前提90はリアル必須", patterns = { "musicianship", "音楽" } },
	-- Group 2
	{ id = "wrestle",  grp = 2, name = "格闘",       rank = "A", role = "main",     tag = "[A:メイジ回避◎/マスはリアル]", tip = "メイジ被弾回避の枠節約◎。格闘マスタリーはリアル値", patterns = { "wrestling", "格闘" } },
	{ id = "tactics",  grp = 2, name = "戦術",       rank = "B", role = "sub",      tag = "[B:武器火力補助/リアル推奨]", tip = "通常物理火力補助。全武器マスタリー副次はリアル値（PvP2wayでは対象外）", patterns = { "tactics", "戦術" } },
	{ id = "taming",   grp = 2, name = "調教",       rank = "A", role = "real_req", tag = "[A:テイマー需要◎/マスはリアル]", tip = "メイジ・テイマー需要◎（テイム条件・絆・マスタリーはリアル必須）", patterns = { "animal taming", "taming", "調教", "テイム" } },
	{ id = "spirit",   grp = 2, name = "霊話",       rank = "A", role = "sub",      tag = "[A:メイジ/対人需要◎]", tip = "ネクロ火力/回復・対人魔法戦士向け◎。霊媒マスタリー副次はリアル値", patterns = { "spirit speak", "霊話" } },
	{ id = "provo",    grp = 2, name = "扇動",       rank = "B", role = "main",     tag = "[B:バード2種〜需要あり]", tip = "バード系2種以上の同時付きで需要あり。マスタリー維持・効果はリアル値必須", patterns = { "provocation", "扇動" } },
	-- Group 3
	{ id = "focus",    grp = 3, name = "集中",       rank = "A", role = "none",     tag = "[A:神秘/対人需要◎]", tip = "神秘・対人構成で需要◎（マスタリー影響なし）", patterns = { "focus", "集中" } },
	{ id = "parry",    grp = 3, name = "受け流し",   rank = "A", role = "main_opt", tag = "[A:戦士/魔法戦士◎(枠節約)]", tip = "ブロック率直結＆枠節約◎。盾マスタリー時のみリアル", patterns = { "parrying", "受け流し", "盾" } },
	{ id = "stealth",  grp = 3, name = "ステルス",   rank = "A", role = "none",     tag = "[A:対人忍者向け◎]", tip = "DS忍者メイジで実用枠◎（マスタリー影響なし・前提Hiding80リアル）", patterns = { "stealth", "隠密", "ステルス" } },
	{ id = "medit",    grp = 3, name = "瞑想",       rank = "B", role = "none",     tag = "[B:非依存/装備代用傾向]", tip = "完全マスタリー無関係。装備マナ回復で代替されやすい", patterns = { "meditation", "瞑想" } },
	{ id = "lore",     grp = 3, name = "動物学",     rank = "A", role = "sub",      tag = "[A:テイマー需要◎/マスはリアル]", tip = "制御率/獣医回復・メイジ・テイマー需要◎。調教マスタリー副次はリアル値", patterns = { "animal lore", "動物学" } },
	{ id = "disco",    grp = 3, name = "不調和",     rank = "B", role = "main",     tag = "[B:バード2種〜需要あり]", tip = "バード系2種以上の同時付きで需要あり。マスタリー維持・効果はリアル値必須", patterns = { "discordance", "不調和" } },
	-- Group 4
	{ id = "evalint",  grp = 4, name = "知性評価",   rank = "S", role = "sub",      tag = "[S:メイジ/対人中核◎]", tip = "魔法火力/回避の中核。魔法・格闘マスタリー副次はリアル値", patterns = { "evaluating intelligence", "evaluating int", "eval int", "知性評価", "評価" } },
	{ id = "anatomy",  grp = 4, name = "解剖学",     rank = "A", role = "sub",      tag = "[A:戦士火力/包帯◎]", tip = "戦士火力/包帯回復直結◎。格闘/毒マスタリー以外影響なし", patterns = { "anatomy", "解剖学" } },
	{ id = "mystic",   grp = 4, name = "神秘",       rank = "S", role = "main",     tag = "[S:メイジ・テイマー中核◎]", tip = "通常詠唱/コロッサスの中核◎。Nether Blast等マスタリーはリアル値", patterns = { "mysticism", "神秘" } },
	{ id = "bushido",  grp = 4, name = "武士道",     rank = "C", role = "main_opt", tag = "[C:Nerve Strike/マスがリアル依存]", tip = "Nerve Strike・武士マスタリーがリアル値依存のためアクセ需要は限定的", patterns = { "bushido", "武士道" } },
	{ id = "necro",    grp = 4, name = "霊媒",       rank = "S", role = "main_opt", tag = "[S:アクセ最適(変身枠節約)]", tip = "ヴァンプ化(99)/レイス化の枠節約に最強◎。マスタリー時のみリアル", patterns = { "necromancy", "霊媒", "ネクロマンシー" } },
	{ id = "vet",      grp = 4, name = "獣医学",     rank = "B", role = "none",     tag = "[B:テイマー補助/非依存]", tip = "完全マスタリー無関係。ペット包帯回復・解毒・蘇生補助", patterns = { "veterinary", "獣医学" } },
	{ id = "stealing", grp = 4, name = "窃盗",       rank = "C", role = "none",     tag = "[C:15以下は錬成可]", tip = "+19以下は錬成可/+20のみレア取得用の特別枠(A相当)", patterns = { "stealing", "窃盗" } },
	-- Group 5
	{ id = "resist",   grp = 5, name = "魔法抵抗",   rank = "S", role = "none",     tag = "[S:マスタリー無関係◎]", tip = "完全マスタリー無関係。最低抵抗値・呪文短縮に表示値フル有効", patterns = { "resisting spells", "magic resistance", "resistance", "魔法抵抗", "耐性" } },
	{ id = "healing",  grp = 5, name = "治療",       rank = "A", role = "none",     tag = "[A:戦士包帯/非依存◎]", tip = "完全マスタリー無関係。包帯回復量・解毒・蘇生に表示値フル有効", patterns = { "healing", "治療" } },
	{ id = "chivalry", grp = 5, name = "騎士道",     rank = "S", role = "main_opt", tag = "[S:アクセ最適(王道)]", tip = "リアル削り＋アクセ補完でEOO/DF/CW実用の王道◎", patterns = { "chivalry", "騎士道" } },
	{ id = "peace",    grp = 5, name = "沈静化",     rank = "B", role = "main",     tag = "[B:バード2種〜需要あり]", tip = "バード系2種以上の同時付きで需要あり。マスタリー維持・効果はリアル値必須", patterns = { "peacemaking", "沈静化" } },
	{ id = "archery",  grp = 5, name = "弓術",       rank = "A", role = "main",     tag = "[A:2way副武器に◎/マスはリアル]", tip = "2way副武器・命中/SPM◎。弓マスタリー・盾/武士副次はリアル値", patterns = { "archery", "弓術" } },
	{ id = "throwing", grp = 5, name = "投擲",       rank = "A", role = "main",     tag = "[A:2way副武器に◎/マスはリアル]", tip = "2way副武器・命中/SPM◎。投擲マスタリー・盾/武士副次はリアル値", patterns = { "throwing", "投擲" } },
	{ id = "ninjitsu", grp = 5, name = "忍術",       rank = "S", role = "main_opt", tag = "[S:DS忍者中核/枠節約◎]", tip = "DS忍者メイジ・アニマルフォーム・ミラーに最優先◎。マスタリーはリアル値", patterns = { "ninjitsu", "忍術" } },
}

local function MatchSkillCatalogEntry(rawName)
	local low = string.lower(TrimStr(rawName or ""))
	if low == "" then return nil end
	for _, entry in ipairs(Ent.SKILL_APPRAISE_CATALOG) do
		for _, pat in ipairs(entry.patterns) do
			if string.find(low, pat, 1, true) or string.find(rawName, pat, 1, true) then
				return entry
			end
		end
	end
	return nil
end

local function ScoreToCustomRank(score)
	if score >= 90 then
		return "SS", { r = 255, g = 216, b = 72  }
	elseif score >= 78 then
		return "S",  { r = 255, g = 164, b = 64  }
	elseif score >= 62 then
		return "A",  { r = 96,  g = 224, b = 255 }
	elseif score >= 45 then
		return "B",  { r = 112, g = 232, b = 136 }
	else
		return "C",  { r = 168, g = 180, b = 196 }
	end
end

local function IsLowAppraisalRank(rk)
	return rk == "B" or rk == "C"
end

-- BUG-452: Evaluates Accessories across 6 unified categories
-- (Imbue Base / PvP[3 internal] / Warrior / Mage-Tamer / Bard / Stealing+20)
local function ApplyNegativeSoftPenalty(score, mode, negSet)
	local s = score
	local cap = 100
	if negSet.brittle then
		s = s - 3
	end
	if negSet.antique and mode == "war" then
		s = s - 30
		if cap > 44 then cap = 44 end
	end
	if negSet.unrepairable then
		s = s - ((mode == "base") and 40 or 35)
		if cap > 44 then cap = 44 end
	end
	return math.max(0, math.min(cap, s))
end

local function GetEffectiveSkillRank(entry, val)
	if not entry then return "C" end
	if entry.id == "stealing" and (tonumber(val) or 0) >= 20 then
		return "A"
	end
	return entry.rank or "C"
end

function Ent.EvaluateJewelryCustomAppraisal(res)
	if not res or res.catKey ~= "jewelry" or res.isCursedEquip then return nil end
	local props = res.props or {}
	local hasResists = (res.resists and (tonumber(res.resists.count) or 0) > 0)
	if #props == 0 and not hasResists then return nil end

	-- Soft negative tag flags (Cursed is already hard-excluded above)
	local negSet = BuildNegSet(res.negTags)

	-- Index properties (including separated resists) and skills
	local byKey = {}
	local skills = {}
	local unknownSkillCount = 0
	local hasGrp1Wep, hasGrp5Ranged = false, false
	local hasOverCapNatural = false
	local goodBaseCoreCount = 0
	local junkPropCount = 0
	local nonJunkPropCount = 0
	local hasLowStealing = false

	local GOOD_BASE_KEYS = {
		di = true, hci = true, dci = true, fc = true, fcr = true, ep = true,
		lmc = true, lrc = true, mr = true, str = true, dex = true, int = true, sdi = true,
	}
	local JUNK_KEYS = { ns = true, lreq = true, selfrep = true }

	if hasResists then
		local rr = res.resists
		if rr.phys > 0 then byKey["res_phys"] = { val = rr.phys, maxVal = 15, pct = math.min(100, math.floor(rr.phys * 100 / 15)), isResist = true }; nonJunkPropCount = nonJunkPropCount + 1 end
		if rr.fire > 0 then byKey["res_fire"] = { val = rr.fire, maxVal = 15, pct = math.min(100, math.floor(rr.fire * 100 / 15)), isResist = true }; nonJunkPropCount = nonJunkPropCount + 1 end
		if rr.cold > 0 then byKey["res_cold"] = { val = rr.cold, maxVal = 15, pct = math.min(100, math.floor(rr.cold * 100 / 15)), isResist = true }; nonJunkPropCount = nonJunkPropCount + 1 end
		if rr.poi  > 0 then byKey["res_poi"]  = { val = rr.poi,  maxVal = 15, pct = math.min(100, math.floor(rr.poi  * 100 / 15)), isResist = true }; nonJunkPropCount = nonJunkPropCount + 1 end
		if rr.ene  > 0 then byKey["res_ene"]  = { val = rr.ene,  maxVal = 15, pct = math.min(100, math.floor(rr.ene  * 100 / 15)), isResist = true }; nonJunkPropCount = nonJunkPropCount + 1 end
	end
	for _, p in ipairs(props) do
		if p.skillEntry then
			local sid = p.skillEntry.id
			skills[sid] = p
			if sid == "swords" or sid == "mace" or sid == "fencing" then
				hasGrp1Wep = true
			elseif sid == "archery" or sid == "throwing" then
				hasGrp5Ranged = true
			end
			local effRank = GetEffectiveSkillRank(p.skillEntry, p.val)
			if (effRank == "S" or effRank == "A") and p.val >= 12 then
				goodBaseCoreCount = goodBaseCoreCount + 1
			end
			if sid == "stealing" and p.val <= 19 then
				hasLowStealing = true
			end
		elseif p.isSkill then
			-- Skill outside the 30-skill catalog (counted as unwanted in evalBuild)
			unknownSkillCount = unknownSkillCount + 1
		elseif p.ruleKey then
			byKey[p.ruleKey] = p
			if p.overCap and (p.ruleKey == "dci" or p.ruleKey == "hci" or p.ruleKey == "str" or p.ruleKey == "dex" or p.ruleKey == "int" or p.ruleKey == "sdi" or p.ruleKey == "mr") then
				hasOverCapNatural = true
			end
			if p.ruleKey == "mr" and p.val >= 3 then
				hasOverCapNatural = true
			end
			if JUNK_KEYS[p.ruleKey] then
				junkPropCount = junkPropCount + 1
			else
				nonJunkPropCount = nonJunkPropCount + 1
				if GOOD_BASE_KEYS[p.ruleKey] and p.pct >= 75 then
					goodBaseCoreCount = goodBaseCoreCount + 1
				end
			end
		else
			-- Other non-skill property (e.g. slayer)
			nonJunkPropCount = nonJunkPropCount + 1
		end
	end

	-- 1. Imbuing Base (Unimbued, Non-Artifact, Non-Cursed) Special Evaluation
	local baseJunkCount = junkPropCount + (hasLowStealing and 1 or 0)
	local baseScore, baseNote = 0, ""
	local ssiP = byKey["ssi"]
	if not res.isImbued and not res.isArtifact and not res.isCursedEquip then
		local n = res.propCount or #props
		if ssiP and ssiP.val >= 10 then
			if n == 1 then
				baseScore = 98
				baseNote  = "速度10単体・残り4枠フリー"
			elseif n == 2 and goodBaseCoreCount >= 1 then
				baseScore = 94
				baseNote  = "速度10+良1枠・残り3枠フリー"
			elseif n == 2 and baseJunkCount == 0 then
				baseScore = 88
				baseNote  = "速度10+1枠・残り3枠フリー"
			elseif n == 3 and goodBaseCoreCount >= 2 then
				baseScore = 86
				baseNote  = "速度10+良2枠・残り2枠フリー"
			end
		elseif hasOverCapNatural and n <= 3 and baseJunkCount == 0 then
			baseScore = (n == 1) and 86 or (82 + math.min(6, goodBaseCoreCount * 3))
			baseNote  = string.format("天然上限超え素材・残り%d枠", math.max(0, 5 - n))
		end
		if baseScore > 0 then
			baseScore = ApplyNegativeSoftPenalty(baseScore, "base", negSet)
		end
	end

	-- Helper to score a build profile (BUG-452: add -> deduct -> multiply -> SS cap -> round -> soft neg)
	local function evalBuild(propWeights, skillWeights, synergyFn, opts)
		opts = opts or {}
		local isPvp  = (opts.isPvp == true)
		local is2Way = (opts.is2Way == true)
		local ssFn   = opts.ssFn
		local mode   = opts.mode or "other"

		local total = 0
		local matched = 0
		local matchedNonJunkProps = 0
		local matchedSkills = 0
		local unwantedSkills = unknownSkillCount
		local asSkillSum = 0
		local reliedOnMasterySkill = false

		for k, p in pairs(byKey) do
			if not JUNK_KEYS[k] then
				if isPvp and k == "mr" then
					if p.val >= 3 then
						total = total + 12
						matched = matched + 1
					end
					matchedNonJunkProps = matchedNonJunkProps + 1 -- mr <= 2 is 0, never mismatch
				else
					local w = propWeights[k]
					if w then
						local mult
						if isPvp and k == "ep" and p.val >= 25 then
							mult = 1.5
						else
							mult = math.min(1.15, (p.val / math.max(1, p.maxVal)))
						end
						total = total + (w * mult)
						matched = matched + 1
						matchedNonJunkProps = matchedNonJunkProps + 1
					end
				end
			end
		end

		for sid, sp in pairs(skills) do
			local sw = skillWeights[sid]
			if sw then
				local mult = math.min(1.25, sp.val / 15.0)
				total = total + (sw * mult)
				matched = matched + 1
				matchedSkills = matchedSkills + 1
				local effRank = GetEffectiveSkillRank(sp.skillEntry, sp.val)
				if effRank == "S" or effRank == "A" then
					asSkillSum = asSkillSum + sp.val
				end
				if sp.skillEntry and (sp.skillEntry.role == "main" or sp.skillEntry.role == "sub") then
					reliedOnMasterySkill = true
				end
			else
				unwantedSkills = unwantedSkills + 1
			end
		end

		if synergyFn then
			total = total + (synergyFn(matched) or 0)
		end

		-- Deductions (non-skill junk -6, mismatched non-skill props incl. resists -4, unwanted skills -20 PvP / -18 PvM)
		total = total - (junkPropCount * 6)
		local mismatchProps = math.max(0, nonJunkPropCount - matchedNonJunkProps)
		total = total - (mismatchProps * 4)
		if isPvp then
			total = total - (unwantedSkills * 20)
			if matchedSkills == 0 and unwantedSkills > 0 then
				total = total - 10
			end
			if not byKey["fc"] then total = total - 8 end
			if not byKey["fcr"] then total = total - 8 end
		else
			total = total - (unwantedSkills * 18)
		end

		-- Multipliers (PvP missing EP / 2way missing DI)
		if isPvp then
			if not byKey["ep"] then
				total = total * 0.8
			end
			if is2Way and not byKey["di"] then
				total = total * 0.8
			end
		end

		-- SS unlock cap (89 = S max if condition unmet)
		local canSS = (ssFn ~= nil) and (ssFn(asSkillSum) == true)
		if not canSS and total > 89 then
			total = 89
		end
		if opts.maxCap and total > opts.maxCap then
			total = opts.maxCap
		end

		local rounded = math.floor(total + 0.5)
		return ApplyNegativeSoftPenalty(rounded, mode, negSet), reliedOnMasterySkill
	end

	-- 2. PvM Warrior (no SS, max 89; Antique -> -30 & cap C=44)
	local warScore, warTemp = evalBuild(
		{ hci = 24, ssi = 24, di = 22, dci = 20, dex = 16, ep = 16, str = 14, lmc = 12, mr = 10, fc = 8, fcr = 8 },
		{ chivalry = 22, necro = 22, resist = 20, parry = 18, anatomy = 16, healing = 16, swords = 12, mace = 12, fencing = 12, archery = 12, throwing = 12, tactics = 8, bushido = 6 },
		function(m) return (m >= 4 and byKey["hci"] and byKey["di"]) and 8 or 0 end,
		{ isPvp = false, mode = "war" }
	)

	-- 3. PvM Mage/Tamer (unified; BUG-488: LRC < 20 caps at 77 [A]; SS unlock: P1 taming+lore+magery+evalint>=45 OR P2 magery+evalint+mystic+focus>=45)
	local function sval(sid) return (skills[sid] and skills[sid].val) or 0 end
	local mtLrc = (byKey["lrc"] and tonumber(byKey["lrc"].val)) or 0
	local mtScore, mtTemp = evalBuild(
		{ fc = 24, fcr = 22, sdi = 20, lmc = 18, lrc = 18, dci = 16, mr = 16, int = 14, hpi = 12, cf = 14, res_phys = 6, res_fire = 6, res_cold = 6, res_poi = 6, res_ene = 6 },
		{ magery = 22, evalint = 22, mystic = 22, resist = 22, necro = 22, taming = 20, lore = 20, vet = 20, chivalry = 16, spirit = 16, wrestle = 16, medit = 10, focus = 10 },
		function()
			local b = 0
			if byKey["fc"] and byKey["fcr"] and byKey["fc"].val >= 1 and byKey["fcr"].val >= 3 then b = b + 10 end
			if skills["taming"] and skills["lore"] then b = b + 8 end
			return b
		end,
		{
			isPvp = false,
			mode = "other",
			maxCap = (mtLrc < 20) and 77 or nil,
			ssFn = function()
				local p1 = sval("taming") + sval("lore") + sval("magery") + sval("evalint")
				local p2 = sval("magery") + sval("evalint") + sval("mystic") + sval("focus")
				return p1 >= 45 or p2 >= 45
			end,
		}
	)

	-- 4. PvP 3 Builds (Internally scored separately, unified into "対人"; SS unlock: valid A/S sum >= 30)
	local pvpSSFn = function(asSum) return asSum >= 30 end
	local pvpMagWarScore = evalBuild(
		{ fc = 22, hci = 22, fcr = 20, dci = 20, sdi = 18, ep = 18, di = 16, lmc = 14, lrc = 8, dex = 12, int = 12 },
		{ resist = 22, magery = 20, evalint = 20, necro = 20, chivalry = 18, parry = 18, focus = 16, spirit = 16, wrestle = 16, swords = 16, mace = 16, fencing = 16, bushido = 6 },
		function()
			if (byKey["fc"] or byKey["fcr"]) and (byKey["hci"] or byKey["dci"]) and skills["parry"] then
				return 14
			elseif byKey["fc"] and byKey["fcr"] and byKey["hci"] and byKey["dci"] then
				return 10
			end
			return 0
		end,
		{ isPvp = true, mode = "other", ssFn = pvpSSFn }
	)

	local pvpNinjaScore = evalBuild(
		{ fc = 22, hci = 22, fcr = 20, dci = 18, sdi = 18, ep = 18, ssi = 14, lmc = 14, lrc = 8, dex = 12, int = 12 },
		{ ninjitsu = 24, resist = 22, magery = 20, evalint = 20, stealth = 20, wrestle = 16, focus = 14, swords = 14, fencing = 14 },
		function()
			if (skills["ninjitsu"] or skills["stealth"]) and (byKey["fc"] or byKey["fcr"]) and byKey["hci"] then
				return 14
			end
			return 0
		end,
		{ isPvp = true, mode = "other", ssFn = pvpSSFn }
	)

	local pvp2WayScore = evalBuild(
		{ hci = 22, ssi = 22, dci = 20, di = 20, ep = 20, dex = 16, str = 14, lmc = 12, fc = 12, fcr = 10 },
		{ resist = 20, chivalry = 20, swords = 20, mace = 20, fencing = 20, archery = 20, throwing = 20, parry = 18, anatomy = 16, healing = 16, bushido = 6 },
		function()
			if hasGrp1Wep and hasGrp5Ranged then
				return 22
			elseif byKey["hci"] and byKey["ssi"] and byKey["di"] and (byKey["ep"] or byKey["dci"]) then
				return 10
			end
			return 0
		end,
		{ isPvp = true, is2Way = true, mode = "other", ssFn = pvpSSFn }
	)

	local pvpScore = pvpMagWarScore
	local pvpSub = "魔法戦士"
	if pvpNinjaScore > pvpScore then
		pvpScore = pvpNinjaScore
		pvpSub   = "DS忍者"
	end
	if pvp2WayScore > pvpScore then
		pvpScore = pvp2WayScore
		pvpSub   = "2way戦士"
	end

	-- 5. Bard (new; 2+ of music/provo/disco/peace, no SS max 89)
	local bardCount = 0
	if skills["music"] then bardCount = bardCount + 1 end
	if skills["provo"] then bardCount = bardCount + 1 end
	if skills["disco"] then bardCount = bardCount + 1 end
	if skills["peace"] then bardCount = bardCount + 1 end
	local bardScore, bardNote = 0, ""
	if bardCount >= 2 then
		bardScore = evalBuild(
			{ fc = 12, fcr = 12, lmc = 10, lrc = 10, dci = 10, mr = 10, res_phys = 5, res_fire = 5, res_cold = 5, res_poi = 5, res_ene = 5 },
			{ music = 18, provo = 18, disco = 18, peace = 18 },
			function() return (bardCount >= 3) and 26 or 10 end,
			{ isPvp = false, mode = "other" }
		)
		bardNote = (bardCount >= 3) and "バード3種・需要あり" or "バード2種・少し需要あり"
	end

	-- 6. Stealing +20 (special tier: 72 A before soft negative penalty)
	local stealScore, stealNote = 0, ""
	if skills["stealing"] and skills["stealing"].val >= 20 then
		stealScore = ApplyNegativeSoftPenalty(72, "other", negSet)
		stealNote  = "レア取得用"
	end

	-- Assemble 6 unified categories and find best headline
	local cands = {
		{ key = "base",  label = "錬成ベース",       score = baseScore,  note = baseNote },
		{ key = "pvp",   label = "対人",             score = pvpScore,   note = pvpSub .. "向け" },
		{ key = "war",   label = "戦士",             score = warScore,   note = warTemp and "つなぎ優秀/最終はリアル推奨" or "最終装備適性" },
		{ key = "mt",    label = "メイジ・テイマー", score = mtScore,    note = mtTemp and "つなぎ優秀/最終はリアル推奨" or "最終装備適性" },
		{ key = "bard",  label = "バード",           score = bardScore,  note = bardNote },
		{ key = "steal", label = "窃盗(+20)",        score = stealScore, note = stealNote },
	}
	table.sort(cands, function(a, b) return a.score > b.score end)
	local best = cands[1]
	local rank, rankCol = ScoreToCustomRank(best.score)

	local summaryText, shortTag
	if IsLowAppraisalRank(rank) then
		summaryText = string.format("★ 独自査定: 評価%s(%d点)", rank, best.score)
		shortTag    = string.format("[評価%s]", rank)
	else
		local summaryParts = {}
		summaryParts[1] = string.format("%s: %s(%d点)", best.label, rank, best.score)
		if best.note and best.note ~= "" then
			summaryParts[1] = summaryParts[1] .. " [" .. best.note .. "]"
		end
		if cands[2] and cands[2].score >= 70 then
			local r2 = ScoreToCustomRank(cands[2].score)
			summaryParts[2] = string.format("%s: %s(%d)", cands[2].label, r2, cands[2].score)
		end
		summaryText = "★ 独自査定: " .. table.concat(summaryParts, " ｜ ")
		shortTag    = string.format("[%s:%s]", best.label, rank)
	end

	return {
		bestKey     = best.key,
		bestLabel   = best.label,
		bestScore   = best.score,
		bestRank    = rank,
		bestColor   = rankCol,
		bestNote    = best.note,
		isBase      = (best.key == "base" and baseScore >= 80),
		pvpScore    = pvpScore,
		pvpSub      = pvpSub,
		summaryText = summaryText,
		shortTag    = shortTag,
	}
end

-- BUG-453: Evaluates Armor across 4 axes (Warrior / Mage-Tamer / PvP / Luck 150+ special)
-- Event AF armor (75-90% total resist, cap+, LMC 8-10%, Shard Bound) serves as the SS benchmark.
function Ent.EvaluateArmorCustomAppraisal(res)
	if not res or res.catKey ~= "armor" or res.isCursedEquip or res.isArtifact then return nil end
	local props = res.props or {}
	local rr = res.resists or {}
	local totalResist = tonumber(res.totalResist) or 0
	if #props == 0 and totalResist <= 0 then return nil end

	local negSet = BuildNegSet(res.negTags)
	local v = {}
	for _, p in ipairs(props) do
		if p.ruleKey then
			v[p.ruleKey] = (v[p.ruleKey] or 0) + (tonumber(p.val) or 0)
		end
	end
	local si, dx, it, mi = v.si or 0, v.dex or 0, v.int or 0, v.mi or 0
	local st, hp = v.str or 0, v.hpi or 0
	local lmc, lrc = v.lmc or 0, v.lrc or 0
	local mr, hpr, sr = v.mr or 0, v.hpr or 0, v.sr or 0
	local ssi, di, hci, dci = v.ssi or 0, v.di or 0, v.hci or 0, v.dci or 0
	local sdi, fcr, cf, luck = v.sdi or 0, v.fcr or 0, v.cf or 0, v.luck or 0
	local eat = (v.eater_dmg or 0) + (v.eater_kin or 0) + (v.eater_fire or 0) + (v.eater_cold or 0) + (v.eater_poi or 0) + (v.eater_ene or 0)

	local capSum = tonumber(rr.capSum) or 0
	local rb = 0
	if totalResist >= 85 then rb = 18
	elseif totalResist >= 75 then rb = 14
	elseif totalResist >= 68 then rb = 10
	elseif totalResist >= 60 then rb = 5 end
	rb = rb + (capSum * 2)

	local lowCount = 0
	if (tonumber(rr.phys) or 0) <= 5 then lowCount = lowCount + 1 end
	if (tonumber(rr.fire) or 0) <= 5 then lowCount = lowCount + 1 end
	if (tonumber(rr.cold) or 0) <= 5 then lowCount = lowCount + 1 end
	if (tonumber(rr.poi)  or 0) <= 5 then lowCount = lowCount + 1 end
	if (tonumber(rr.ene)  or 0) <= 5 then lowCount = lowCount + 1 end
	local holePen = 0
	if lowCount >= 3 then holePen = 14
	elseif lowCount == 2 then holePen = 8 end

	-- 1. PvM Warrior (MR = 0; Antique -> -30 & cap C=44)
	local w = math.min(22, si * 2.0) + math.min(18, dx * 3.0) + math.min(20, (it + mi) * 1.5)
		+ math.min(18, lmc * 2.0) + math.min(16, st * 2.2) + math.min(16, hp * 2.2)
		+ math.min(12, hpr * 2.5) + math.min(12, sr * 2.5) + math.min(18, eat * 1.2)
		+ math.min(14, ssi * 1.4) + math.min(10, di * 0.4) + math.min(12, hci * 0.8) + math.min(12, dci * 0.8)
		+ rb - holePen
	if si >= 10 and dx >= 4 and (it + mi) >= 8 and lmc >= 5 then
		w = w + 14
	elseif si >= 10 and dx >= 4 and lmc >= 5 then
		w = w + 8
	elseif lmc >= 8 and si >= 8 and (it + mi) >= 10 then
		w = w + 10
	end
	if lmc == 0 then w = w * 0.75 end
	if si < 5 and dx < 3 then w = w * 0.80 end
	-- BUG-488: Warrior armor SS requires Stamina Increase >= 10 (si < 10 caps at 89 [S])
	if si < 10 and w > 89 then
		w = 89
	end
	local warScore = ApplyNegativeSoftPenalty(math.max(0, math.min(100, math.floor(w + 0.5))), "war", negSet)

	-- 2. PvM Mage/Tamer (BUG-488: MR<3 & LMC<8 caps at 44 [C]; LRC<20 caps at 77 [A]; MR<3 caps at 89 [S])
	local m = math.min(24, mr * 6.0) + math.min(24, lmc * 2.5) + ((mr >= 3 and lmc >= 8) and 8 or 0)
		+ math.min(14, lrc * 0.6) + math.min(10, it * 1.0) + math.min(10, mi * 0.8)
		+ math.min(8, hp * 1.0) + math.min(6, st * 0.8) + math.min(12, hpr * 3.0)
		+ math.min(12, sdi * 1.5) + math.min(12, fcr * 8.0) + math.min(10, cf * 3.0)
		+ math.min(18, eat * 1.2) + rb - holePen
	if (not res.isMedable) and not (lmc >= 8 and mr >= 3) then
		m = m - 8
	end
	if mr < 3 and lmc < 8 and m > 44 then
		m = 44
	elseif lrc < 20 and m > 77 then
		m = 77
	elseif mr < 3 and m > 89 then
		m = 89
	end
	local mtScore = ApplyNegativeSoftPenalty(math.max(0, math.min(100, math.floor(m + 0.5))), "other", negSet)

	-- 3. PvP (SS benchmark: MR>=3 required + LMC>=8 + stat4>=22; Antique = 0)
	local stat4 = st + hp + it + mi
	local pv = math.min(22, mr * 6.0) + ((mr >= 4) and 10 or 0) + math.min(24, lmc * 2.5)
		+ math.min(36, stat4 * 1.4) + ((hp >= 6) and 6 or 0) + ((st >= 5) and 6 or 0)
		+ math.min(20, eat * 1.2) + math.min(12, dci * 0.8) + math.min(10, hci * 0.7)
		+ math.min(10, cf * 3.0) + math.min(10, fcr * 6.0) + math.min(8, dx * 1.0)
		+ math.min(8, si * 0.8) + math.min(8, hpr * 2.0) + rb - holePen
	if mr >= 3 and lmc >= 8 and stat4 >= 22 then
		pv = pv + 12
	end
	if mr < 2 or lmc < 5 then
		pv = pv * 0.80
	end
	if mr < 3 and pv > 89 then
		pv = 89
	end
	local pvpScore = ApplyNegativeSoftPenalty(math.max(0, math.min(100, math.floor(pv + 0.5))), "other", negSet)

	-- 4. Luck 150+ special (leather / iron / stone only)
	local mat = res.armorMaterial or "other"
	local luckScore, luckNote = 0, ""
	if (mat == "leather" or mat == "iron" or mat == "stone") and luck >= 150 then
		luckScore = ApplyNegativeSoftPenalty(82, "other", negSet)
		luckNote  = "幸運150+素材/装備"
	end

	local cands = {
		{ key = "war",  label = "戦士",             score = warScore,  note = "" },
		{ key = "mt",   label = "メイジ・テイマー", score = mtScore,   note = "" },
		{ key = "pvp",  label = "対人",             score = pvpScore,  note = "" },
		{ key = "luck", label = "幸運",             score = luckScore, note = luckNote },
	}
	table.sort(cands, function(a, b) return a.score > b.score end)
	local best = cands[1]
	local rank, rankCol = ScoreToCustomRank(best.score)

	local sumStr, shortTag
	if IsLowAppraisalRank(rank) then
		sumStr   = string.format("★ 独自査定: 評価%s(%d点)", rank, best.score)
		shortTag = string.format("[評価%s]", rank)
	else
		local summaryParts = {}
		summaryParts[1] = string.format("%s: %s(%d点)", best.label, rank, best.score)
		if best.note and best.note ~= "" then
			summaryParts[1] = summaryParts[1] .. " [" .. best.note .. "]"
		end
		if cands[2] and cands[2].score >= 70 then
			local r2 = ScoreToCustomRank(cands[2].score)
			summaryParts[2] = string.format("%s: %s(%d)", cands[2].label, r2, cands[2].score)
		end
		sumStr   = "★ 独自査定: " .. table.concat(summaryParts, " ｜ ")
		shortTag = string.format("[%s:%s]", best.label, rank)
	end
	if res.hasSpecialArmorSkill then
		sumStr = sumStr .. "  [★特別:スキル付]"
	end

	return {
		bestKey     = best.key,
		bestLabel   = best.label,
		bestScore   = best.score,
		bestRank    = rank,
		bestColor   = rankCol,
		bestNote    = best.note,
		isBase      = false,
		summaryText = sumStr,
		shortTag    = shortTag,
	}
end

-- BUG-454: Evaluates Weapons across 2 strict axes (Warrior 6 weapons / PvP Splinter 25+); others -> C (0)
function Ent.EvaluateWeaponCustomAppraisal(res)
	if not res or (not IsWeaponCategory(res.catKey)) or res.isCursedEquip or res.isArtifact then return nil end
	local props = res.props or {}
	local negSet = BuildNegSet(res.negTags)
	local v = {}
	for _, p in ipairs(props) do
		if p.ruleKey then
			v[p.ruleKey] = (v[p.ruleKey] or 0) + (tonumber(p.val) or 0)
		end
	end
	local nameRaw = tostring(res.name or "")
	local nameLow = string.lower(nameRaw)
	local hmlMax = GetWeaponLeechMax(res.weaponSpeed)

	-- Axis 1: PvM Warrior (6 weapons only, Short Spear excluded)
	local warScore, warNote = 0, ""
	if IsWarriorTargetWeapon(nameLow, nameRaw) and (v.hld or 0) >= 50 and (v.hml or 0) >= hmlMax then
		if (v.h_fatigue or 0) > 0 or (v.h_mdrain or 0) > 0 then
			warScore = ApplyNegativeSoftPenalty(95, "war", negSet)
			warNote  = "回避低下+マナリーチMAX+ダウン"
		else
			warScore = ApplyNegativeSoftPenalty(84, "war", negSet)
			warNote  = "回避低下+マナリーチMAX"
		end
	end

	-- Axis 2: PvP Splintering 25%+
	local pvpScore, pvpNote = 0, ""
	if (v.splinter or 0) >= 25 then
		local hasHitSpell50 = (v.h_light or 0) >= 50 or (v.h_harm or 0) >= 50 or (v.h_fball or 0) >= 50 or (v.h_arrow or 0) >= 50
		local hasBrittle = (negSet.brittle == true)
		local rawPvp
		if (not hasBrittle) and hasHitSpell50 and IsPvpSplinterTargetWeapon(nameLow, nameRaw) then
			rawPvp  = 95
			pvpNote = "破片残留25+魔法50+指定武器"
		elseif (not hasBrittle) and hasHitSpell50 then
			rawPvp  = 84
			pvpNote = "破片残留25+魔法50"
		elseif hasHitSpell50 then
			rawPvp  = 68
			pvpNote = "破片残留25+魔法50(補強不可)"
		else
			rawPvp  = 52
			pvpNote = "破片残留25+"
		end
		pvpScore = ApplyNegativeSoftPenalty(rawPvp, "other", negSet)
	end

	local bestKey, bestLabel, bestScore, bestNote = "none", nil, 0, "対象外"
	if warScore >= pvpScore and warScore > 0 then
		bestKey, bestLabel, bestScore, bestNote = "war", "戦士", warScore, warNote
	elseif pvpScore > 0 then
		bestKey, bestLabel, bestScore, bestNote = "pvp", "対人", pvpScore, pvpNote
	end
	local rank, rankCol = ScoreToCustomRank(bestScore)
	if not bestLabel then
		return {
			bestKey     = "none",
			bestLabel   = nil,
			bestScore   = 0,
			bestRank    = "C",
			bestColor   = rankCol,
			bestNote    = "対象外",
			isBase      = false,
			summaryText = "★ 独自査定: 評価C(0点)",
			shortTag    = "[評価C]",
		}
	end
	local summaryText, shortTag
	if IsLowAppraisalRank(rank) then
		summaryText = string.format("★ 独自査定: 評価%s(%d点)", rank, bestScore)
		shortTag    = string.format("[評価%s]", rank)
	else
		summaryText = string.format("★ 独自査定: %s: %s(%d点) [%s]", bestLabel, rank, bestScore, bestNote)
		shortTag    = string.format("[%s:%s]", bestLabel, rank)
	end
	return {
		bestKey     = bestKey,
		bestLabel   = bestLabel,
		bestScore   = bestScore,
		bestRank    = rank,
		bestColor   = rankCol,
		bestNote    = bestNote,
		isBase      = false,
		summaryText = summaryText,
		shortTag    = shortTag,
	}
end

-- BUG-454: Simple Shield Appraisal (default C/ignore; HCI >= 5% -> S "命中盾")
function Ent.EvaluateShieldCustomAppraisal(res)
	if not res or res.catKey ~= "shield" or res.isCursedEquip or res.isArtifact then return nil end
	local hci = 0
	for _, p in ipairs(res.props or {}) do
		if p.ruleKey == "hci" then
			hci = hci + (tonumber(p.val) or 0)
		end
	end
	if hci >= 5 then
		local negSet = BuildNegSet(res.negTags)
		local score = ApplyNegativeSoftPenalty(84, "other", negSet)
		local rank, rankCol = ScoreToCustomRank(score)
		local summaryText, shortTag
		if IsLowAppraisalRank(rank) then
			summaryText = string.format("★ 独自査定: 評価%s(%d点)", rank, score)
			shortTag    = string.format("[評価%s]", rank)
		else
			summaryText = string.format("★ 独自査定: 命中盾: %s(%d点) [命中5%%+]", rank, score)
			shortTag    = string.format("[命中盾:%s]", rank)
		end
		return {
			bestKey     = "hci_shield",
			bestLabel   = "命中盾",
			bestScore   = score,
			bestRank    = rank,
			bestColor   = rankCol,
			bestNote    = "命中5%+",
			isBase      = false,
			summaryText = summaryText,
			shortTag    = shortTag,
		}
	end
	local _, cCol = ScoreToCustomRank(0)
	return {
		bestKey     = "none",
		bestLabel   = nil,
		bestScore   = 0,
		bestRank    = "C",
		bestColor   = cCol,
		bestNote    = "対象外",
		isBase      = false,
		summaryText = "★ 独自査定: 評価C(0点)",
		shortTag    = "[評価C]",
	}
end

function Ent.FetchItemOPLLines(objectId)
	objectId = tonumber(objectId) or 0
	if objectId <= 0 then return {}, 0, 0, 0 end

	local objType, hueId, parentCid = 0, 0, 0
	local existedObj = WindowData and WindowData.ObjectInfo and (WindowData.ObjectInfo[objectId] ~= nil)
	if not existedObj and RegisterWindowData and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo.Type then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
	end
	local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
	if objInfo then
		objType   = tonumber(objInfo.objectType) or 0
		hueId     = tonumber(objInfo.hueId) or 0
		parentCid = tonumber(objInfo.containerId) or 0
	end
	if not existedObj and UnregisterWindowData and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo.Type then
		pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objectId)
	end

	local rawList = nil
	if ItemProperties and ItemProperties.GetObjectProperties then
		local okP, list = pcall(ItemProperties.GetObjectProperties, objectId, nil, "EntertainmentHub.Appraise")
		if okP and type(list) == "table" and #list > 0 then
			rawList = list
		end
	end
	if not rawList and WindowData and WindowData.ItemProperties then
		local existedProp = (WindowData.ItemProperties[objectId] ~= nil)
		if not existedProp and RegisterWindowData and WindowData.ItemProperties.Type then
			pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
		end
		if WindowData.ItemProperties[objectId] and type(WindowData.ItemProperties[objectId].PropertiesList) == "table" then
			rawList = WindowData.ItemProperties[objectId].PropertiesList
		end
		if not existedProp and UnregisterWindowData and WindowData.ItemProperties.Type then
			pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
		end
	end

	local lines = {}
	if type(rawList) == "table" then
		for i = 1, #rawList do
			local str = TrimStr(S(rawList[i]))
			if str ~= "" then
				lines[#lines + 1] = str
			end
		end
	end
	if #lines == 0 and objInfo and objInfo.name then
		local nm = TrimStr(S(objInfo.name))
		if nm ~= "" then lines[1] = nm end
	end
	return lines, objType, hueId, parentCid
end

-- [BUG-061] Shared Appraisal Core: evaluate directly from pre-fetched OPL UTF-8 string lines (zero duplicate OPL fetch)
function Ent.AppraiseFromLines(lines, objectId, objType, hueId)
	if type(lines) ~= "table" or #lines == 0 then
		return nil
	end
	objectId = tonumber(objectId) or 0
	objType  = tonumber(objType) or 0
	hueId    = tonumber(hueId) or 0

	local linesLower = {}
	for i = 1, #lines do
		linesLower[i] = string.lower(lines[i])
	end

	local itemName = lines[1] or ("Item #" .. tostring(objectId))
	local catKey, catLabel = DetectEquipCategory(linesLower, lines)
	local props = {}
	local totalWeight = 0
	local propCount = 0
	local totalResist = 0
	local resists = { phys = 0, fire = 0, cold = 0, poi = 0, ene = 0, count = 0, weightSum = 0, capSum = 0 }
	local isArtifact = false
	local isShardBound = false
	local isMedable = (catKey == "armor") and IsMedableArmorName(linesLower[1] or "", itemName) or false
	local armorMaterial = (catKey == "armor") and DetectArmorMaterial(linesLower[1] or "", itemName) or nil
	local hasSpecialArmorSkill = false
	local weaponSpeed = nil
	if IsWeaponCategory(catKey) then
		for i = 2, #lines do
			local spStr = string.match(linesLower[i], "(%d+%.?%d*)%s*s%s*$")
			if spStr and (string.find(linesLower[i], "speed", 1, true) or string.find(lines[i], "速度", 1, true)) then
				local sp = tonumber(spStr)
				if sp and sp >= 1.0 and sp <= 10.0 then
					weaponSpeed = sp
					break
				end
			end
		end
	end
	local lootTier = nil
	local isImbued = false
	local isHQ = false
	local hasCursed = false
	local negTags = {}
	local seenKeys = {}

	for i = 2, #lines do
		local raw = lines[i]
		local low = linesLower[i]
		local tierLabel = DetectLootTier(low, raw)

		if string.find(low, "exceptional", 1, true) or string.find(raw, "高品質", 1, true) then
			isHQ = true
		elseif tierLabel then
			lootTier = tierLabel
		elseif IsTrueArtifactLine(low, raw) then
			isArtifact = true
		elseif low == "shard bound" or string.find(raw, "シャード帰属", 1, true) then
			isShardBound = true
		elseif low == "mage armor" or string.find(raw, "瞑想可", 1, true) then
			isMedable = true
		elseif string.find(low, "imbued", 1, true) or string.find(raw, "錬成済", 1, true) then
			isImbued = true
		elseif low == "prized" or string.find(raw, "プライズド", 1, true) then
			negTags[#negTags + 1] = "Prized"
		elseif low == "brittle" or string.find(raw, "補強不可", 1, true) then
			negTags[#negTags + 1] = "補強不可"
		elseif low == "antique" or string.find(raw, "短命", 1, true) or string.find(raw, "アンティーク", 1, true) then
			negTags[#negTags + 1] = "短命"
		elseif low == "cursed" or raw == "呪い" or string.find(raw, "呪われた", 1, true) then
			hasCursed = true
			negTags[#negTags + 1] = "呪い"
		elseif string.find(low, "cannot be repaired", 1, true) or string.find(raw, "修理不可", 1, true) then
			negTags[#negTags + 1] = "修理不可"
		elseif IsNonMagicMetaLine(low, raw) then
			-- Skip non-magic weapon speed / base damage / durability / weight / elemental damage split lines
		elseif string.find(low, "slayer", 1, true) or string.find(raw, "特効", 1, true) then
			local isSuper = false
			for _, sk in ipairs(SUPER_SLAYER_KEYS) do
				if string.find(low, sk, 1, true) or string.find(raw, sk, 1, true) then
					isSuper = true
					break
				end
			end
			local w = isSuper and 130 or 110
			props[#props + 1] = {
				label      = raw,
				val        = 1,
				maxVal     = 1,
				pct        = 100,
				weight     = w,
				baseWeight = w,
				isBool     = true,
			}
			totalWeight = totalWeight + w
			propCount = propCount + 1
		else
			local matchedRule = nil
			for _, rule in ipairs(Ent.APPRAISE_RULES) do
				if not seenKeys[rule.key] then
					for _, pat in ipairs(rule.patterns) do
						if string.find(low, pat, 1, true) or string.find(raw, pat, 1, true) then
							if rule.requirePct and not string.find(raw, "%", 1, true) then
								break
							end
							if rule.key == "hci" and (string.find(raw, "命中時", 1, true) or string.find(raw, "命中低下", 1, true) or string.find(raw, "追加効果", 1, true) or (string.find(low, "hit ", 1, true) and not string.find(low, "hit chance", 1, true))) then
								break
							end
							if rule.key == "di" and (string.find(low, "spell damage", 1, true) or string.find(low, "weapon damage", 1, true) or string.find(raw, "魔法ダメージ", 1, true) or string.find(raw, "基礎ダメージ", 1, true)) then
								break
							end
							if rule.key == "dci" and (string.find(low, "hit lower defense", 1, true) or string.find(raw, "回避低下", 1, true)) then
								break
							end
							if rule.key == "hpi" or rule.key == "si" or rule.key == "mi" or rule.key == "hpr" or rule.key == "sr" or rule.key == "mr" then
								if string.find(raw, "変換", 1, true) or string.find(low, "conversion", 1, true)
									or string.find(raw, "リーチ", 1, true) or string.find(low, "leech", 1, true)
									or string.find(raw, "ドレイン", 1, true) or string.find(low, "drain", 1, true)
									or string.find(raw, "コスト", 1, true) or string.find(low, "cost", 1, true)
									or string.find(raw, "吸収", 1, true)
									or string.find(raw, "ダウン", 1, true) or string.find(low, "fatigue", 1, true)
								then
									break
								end
							end
							if rule.key == "hpi" or rule.key == "si" or rule.key == "mi" then
								if string.find(raw, "回復", 1, true) or string.find(low, "regeneration", 1, true) then
									break
								end
							end
							matchedRule = rule
							break
						end
					end
				end
				if matchedRule then break end
			end

			if matchedRule then
				seenKeys[matchedRule.key] = true
				local maxV = ResolveRuleMax(matchedRule, catKey, weaponSpeed)
				local val  = matchedRule.isBool and 1 or ExtractFirstPositiveNumber(raw, matchedRule.allowNegative == true)
				if val > 0 then
					local rawRatio = val / math.max(1, maxV)
					local cappedRatio = math.min(1.0, rawRatio)
					local pct = math.floor(cappedRatio * 100 + 0.5)
					local w   = math.floor(cappedRatio * matchedRule.weight + 0.5)
					if matchedRule.isResist then
						totalResist = totalResist + val
						resists.count     = resists.count + 1
						resists.weightSum = resists.weightSum + w
						local capNorm = string.gsub(string.gsub(raw, "＋", "+"), "：", ":")
						local capLow = string.lower(capNorm)
						local capStr = string.match(capNorm, "上限%s*:?%s*%+?(%d+)")
							or string.match(capLow, "max%s*:?%s*%+?(%d+)")
							or string.match(capLow, "cap%s*:?%s*%+?(%d+)")
						if capStr then
							resists.capSum = (resists.capSum or 0) + (tonumber(capStr) or 0)
						end
						if matchedRule.key == "res_phys" then resists.phys = val
						elseif matchedRule.key == "res_fire" then resists.fire = val
						elseif matchedRule.key == "res_cold" then resists.cold = val
						elseif matchedRule.key == "res_poi"  then resists.poi  = val
						elseif matchedRule.key == "res_ene"  then resists.ene  = val end
						-- BUG-453: Separate armor resistances from totalWeight / propCount (jewelry & shield keep counting)
						if catKey ~= "armor" then
							totalWeight = totalWeight + w
							propCount   = propCount + 1
						end
					else
						local dispName = TrimStr(string.gsub(raw, "[:：]?%s*[%+%-]?%d+%%?%s*$", ""))
						if dispName == "" then dispName = matchedRule.label end
						local cTag = ""
						if catKey == "jewelry" then
							if matchedRule.key == "ssi" and val >= 10 then
								cTag = "[錬成不可・神ベース]"
							elseif matchedRule.key == "ns" or matchedRule.key == "lreq" or matchedRule.key == "selfrep" then
								cTag = "[枠圧迫]"
							end
						end
						props[#props + 1] = {
							ruleKey    = matchedRule.key,
							label      = dispName,
							val        = val,
							maxVal     = maxV,
							pct        = pct,
							overCap    = (val > maxV),
							weight     = w,
							baseWeight = matchedRule.weight,
							isBool     = (matchedRule.isBool == true),
							isResist   = false,
							customTag  = cTag,
						}
						totalWeight = totalWeight + w
						propCount   = propCount + 1
					end
				end
			else
				local normRaw = string.gsub(string.gsub(raw, "＋", "+"), "：", ":")
				local skName, skValStr = string.match(normRaw, "^(.-)%s*:?%s*%+(%d+)%s*$")
				local skVal = tonumber(skValStr) or 0
				if skName and skName ~= "" and skVal >= 1 and skVal <= 20
					and not string.find(low, "weight", 1, true)
					and not string.find(low, "durability", 1, true)
					and not string.find(low, "charges", 1, true)
					and not string.find(raw, "重量", 1, true)
					and not string.find(raw, "耐久", 1, true)
					and not string.find(raw, "チャージ", 1, true)
				then
					local skLow = string.lower(skName)
					local skEntry = MatchSkillCatalogEntry(skName)
					local isNonSkillLine = (not skEntry) and (
						string.find(skLow, "hit point", 1, true)
						or string.find(skLow, "stamina", 1, true)
						or string.find(skLow, "mana", 1, true)
						or (string.find(skLow, "resist", 1, true) and not string.find(skLow, "resisting", 1, true))
						or string.find(skLow, "conversion", 1, true)
						or string.find(skLow, "regeneration", 1, true)
						or string.find(skLow, "faster cast", 1, true)
						or string.find(skName, "ヒットポイント", 1, true)
						or string.find(skName, "スタミナ", 1, true)
						or string.find(skName, "マナ", 1, true)
						or (string.find(skName, "抵抗", 1, true) and not string.find(skName, "魔法抵抗", 1, true))
						or string.find(skName, "変換", 1, true)
						or string.find(skName, "回復", 1, true)
						or string.find(skName, "キャスト", 1, true)
					)
					if not isNonSkillLine then
						local maxV = 15
						local ratio = math.min(1.0, skVal / maxV)
						local pct   = math.floor(ratio * 100 + 0.5)
						local w     = math.floor(ratio * 140 + 0.5)
						local isJewelry = (catKey == "jewelry")
						if catKey == "armor" and skVal >= 15 then
							hasSpecialArmorSkill = true
						end
						local skTag = ""
						if isJewelry and skEntry then
							if skEntry.id == "stealing" and skVal >= 20 then
								skTag = "[A:+20 レア取得用◎]"
							else
								skTag = skEntry.tag or ""
							end
						end
						props[#props + 1] = {
							label      = TrimStr(skName),
							val        = skVal,
							maxVal     = maxV,
							pct        = pct,
							overCap    = (skVal > maxV),
							weight     = w,
							baseWeight = 140,
							isBool     = false,
							isSkill    = true,
							skillEntry = isJewelry and skEntry or nil,
							customTag  = skTag,
						}
						totalWeight = totalWeight + w
						propCount   = propCount + 1
					end
				end
			end
		end
	end

	table.sort(props, function(a, b)
		if a.weight ~= b.weight then return a.weight > b.weight end
		if a.pct ~= b.pct then return a.pct > b.pct end
		return (a.label or "") < (b.label or "")
	end)

	local maxTotalWeight = ResolveMaxImbuingWeight(catKey, isHQ)
	local isCursedEquip = hasCursed and (catKey ~= "item")
	local grade, gradeColor = ResolveAppraiseGrade(totalWeight, maxTotalWeight)
	if isCursedEquip then
		grade = "CURSED"
		gradeColor = { r = 224, g = 88, b = 88 }
	end
	local outObj = {
		objectId       = objectId,
		name           = itemName,
		objType        = objType,
		hueId          = hueId,
		catKey         = catKey,
		catLabel       = catLabel,
		isHQ           = isHQ,
		maxTotalWeight = maxTotalWeight,
		totalWeight    = totalWeight,
		propCount      = propCount,
		remainWeight   = math.max(0, maxTotalWeight - totalWeight),
		remainSlots    = math.max(0, 5 - propCount),
		totalResist    = totalResist,
		resists        = resists,
		isArtifact           = isArtifact,
		isShardBound         = isShardBound,
		isMedable            = isMedable,
		armorMaterial        = armorMaterial,
		hasSpecialArmorSkill = hasSpecialArmorSkill,
		weaponSpeed          = weaponSpeed,
		isCursedEquip        = isCursedEquip,
		lootTier             = lootTier,
		isImbued             = isImbued,
		negTags              = negTags,
		grade                = grade,
		gradeColor           = gradeColor,
		props                = props,
	}
	if not isCursedEquip and not isArtifact then
		if catKey == "jewelry" then
			outObj.customEval = Ent.EvaluateJewelryCustomAppraisal(outObj)
		elseif catKey == "armor" then
			outObj.customEval = Ent.EvaluateArmorCustomAppraisal(outObj)
		elseif IsWeaponCategory(catKey) then
			outObj.customEval = Ent.EvaluateWeaponCustomAppraisal(outObj)
		elseif catKey == "shield" then
			outObj.customEval = Ent.EvaluateShieldCustomAppraisal(outObj)
		end
	end
	return outObj
end

function Ent.AppraiseItemObject(objectId)
	local lines, objType, hueId = Ent.FetchItemOPLLines(objectId)
	if #lines == 0 then
		return nil
	end
	return Ent.AppraiseFromLines(lines, objectId, objType, hueId)
end

-- [BUG-061] Format 1-line equipment appraisal summary for ItemProperties tooltip (JP / EN)
local JEWELRY_LABEL_EN = {
	["錬成ベース"]       = "Imbue Base",
	["対人"]             = "PvP",
	["戦士"]             = "Warrior",
	["メイジ・テイマー"] = "Mage/Tamer",
	["バード"]           = "Bard",
	["窃盗(+20)"]        = "Stealing +20",
	["幸運"]             = "Luck",
	["命中盾"]           = "HCI Shield",
	["メイジ"]           = "Mage",
	["テイマー"]         = "Tamer",
}
local NEG_TAG_EN = {
	["補強不可"]     = "Brittle",
	["短命"]         = "Antique",
	["アンティーク"] = "Antique",
	["呪い"]         = "Cursed",
	["修理不可"]     = "Unrepairable",
	["Prized"]       = "Prized",
}

function Ent.FormatAppraisalTooltipLine(res, isEn)
	if not res then return nil, nil end
	local cat = res.catKey
	if (not IsWeaponCategory(cat)) and cat ~= "armor" and cat ~= "shield" and cat ~= "jewelry" then
		return nil, nil
	end
	if (res.propCount or 0) <= 0 and (res.totalWeight or 0) <= 0 and (res.totalResist or 0) <= 0 and not res.isArtifact and not res.isCursedEquip then
		return nil, nil
	end

	if res.isCursedEquip then
		local cTxt = isEn and "◆ Appraisal: [CURSED] Excluded" or "◆ 鑑定: [CURSED] 除外（呪い）"
		return cTxt, { r = 224, g = 88, b = 88 }
	end

	local maxW = math.max(1, tonumber(res.maxTotalWeight) or 500)
	local totW = tonumber(res.totalWeight) or 0
	local pct  = math.floor((totW / maxW) * 100 + 0.5)
	local remS = tonumber(res.remainSlots) or 0
	local text, col

	if res.isArtifact then
		if cat == "armor" or cat == "shield" then
			local tRes = tonumber(res.totalResist) or 0
			text = isEn
				and string.format("◆ Appraisal: [AF] Weight %d/%d (%d%%) · Res %d", totW, maxW, pct, tRes)
				or  string.format("◆ 鑑定: [AF] 強度 %d/%d (%d%%) · 抵抗計 %d", totW, maxW, pct, tRes)
		else
			text = isEn
				and string.format("◆ Appraisal: [AF] Weight %d/%d (%d%%) · Open %d", totW, maxW, pct, remS)
				or  string.format("◆ 鑑定: [AF] 強度 %d/%d (%d%%) · 残枠 %d", totW, maxW, pct, remS)
		end
		col = { r = 255, g = 216, b = 72 }
	elseif cat == "jewelry" and res.customEval then
		local ce = res.customEval
		local rk = tostring(ce.bestRank or "C")
		if IsLowAppraisalRank(rk) then
			text = isEn
				and string.format("◆ Appraisal: [Rank %s] Weight %d/%d · Open %d", rk, totW, maxW, remS)
				or  string.format("◆ 鑑定: [評価%s] 強度 %d/%d · 残枠 %d", rk, totW, maxW, remS)
			col = ce.bestColor or { r = 175, g = 185, b = 200 }
		elseif ce.isBase then
			local lbl = isEn and (JEWELRY_LABEL_EN[ce.bestLabel] or ce.bestLabel or "Jewelry") or (ce.bestLabel or "アクセ")
			local nat = tonumber(res.propCount) or 0
			text = isEn
				and string.format("◆ Appraisal: [%s:%s] Natural %d · Open %d", lbl, rk, nat, remS)
				or  string.format("◆ 鑑定: [%s:%s] 天然%d枠 · 残枠 %d", lbl, rk, nat, remS)
			col = { r = 255, g = 216, b = 72 }
		else
			local lbl = isEn and (JEWELRY_LABEL_EN[ce.bestLabel] or ce.bestLabel or "Jewelry") or (ce.bestLabel or "アクセ")
			text = isEn
				and string.format("◆ Appraisal: [%s:%s] Weight %d/%d · Open %d", lbl, rk, totW, maxW, remS)
				or  string.format("◆ 鑑定: [%s:%s] 強度 %d/%d · 残枠 %d", lbl, rk, totW, maxW, remS)
			col = ce.bestColor or { r = 72, g = 220, b = 255 }
		end
	elseif cat == "armor" and res.customEval then
		local ce = res.customEval
		local rk = tostring(ce.bestRank or "C")
		local tRes = tonumber(res.totalResist) or 0
		if IsLowAppraisalRank(rk) then
			text = isEn
				and string.format("◆ Appraisal: [Rank %s] Weight %d/%d · Res %d", rk, totW, maxW, tRes)
				or  string.format("◆ 鑑定: [評価%s] 強度 %d/%d · 抵抗計 %d", rk, totW, maxW, tRes)
		else
			local lbl = isEn and (JEWELRY_LABEL_EN[ce.bestLabel] or ce.bestLabel or "Armor") or (ce.bestLabel or "防具")
			text = isEn
				and string.format("◆ Appraisal: [%s:%s] Weight %d/%d · Res %d", lbl, rk, totW, maxW, tRes)
				or  string.format("◆ 鑑定: [%s:%s] 強度 %d/%d · 抵抗計 %d", lbl, rk, totW, maxW, tRes)
		end
		if res.hasSpecialArmorSkill then
			text = text .. (isEn and " · [Special]" or " · [特別]")
		end
		col = ce.bestColor or { r = 175, g = 185, b = 200 }
	elseif (IsWeaponCategory(cat) or cat == "shield") and res.customEval then
		local ce = res.customEval
		local rk = tostring(ce.bestRank or "C")
		if IsLowAppraisalRank(rk) then
			if cat == "shield" then
				local tRes = tonumber(res.totalResist) or 0
				text = isEn
					and string.format("◆ Appraisal: [Rank %s] Weight %d/%d · Res %d", rk, totW, maxW, tRes)
					or  string.format("◆ 鑑定: [評価%s] 強度 %d/%d · 抵抗計 %d", rk, totW, maxW, tRes)
			else
				text = isEn
					and string.format("◆ Appraisal: [Rank %s] Weight %d/%d · Open %d", rk, totW, maxW, remS)
					or  string.format("◆ 鑑定: [評価%s] 強度 %d/%d · 残枠 %d", rk, totW, maxW, remS)
			end
		elseif ce.bestLabel and ce.bestLabel ~= "" then
			local lbl = isEn and (JEWELRY_LABEL_EN[ce.bestLabel] or ce.bestLabel) or ce.bestLabel
			if cat == "shield" then
				local tRes = tonumber(res.totalResist) or 0
				text = isEn
					and string.format("◆ Appraisal: [%s:%s] Weight %d/%d · Res %d", lbl, rk, totW, maxW, tRes)
					or  string.format("◆ 鑑定: [%s:%s] 強度 %d/%d · 抵抗計 %d", lbl, rk, totW, maxW, tRes)
			else
				text = isEn
					and string.format("◆ Appraisal: [%s:%s] Weight %d/%d · Open %d", lbl, rk, totW, maxW, remS)
					or  string.format("◆ 鑑定: [%s:%s] 強度 %d/%d · 残枠 %d", lbl, rk, totW, maxW, remS)
			end
		else
			if cat == "shield" then
				local tRes = tonumber(res.totalResist) or 0
				text = isEn
					and string.format("◆ Appraisal: [%s] Weight %d/%d (%d%%) · Res %d", rk, totW, maxW, pct, tRes)
					or  string.format("◆ 鑑定: [%s] 強度 %d/%d (%d%%) · 抵抗計 %d", rk, totW, maxW, pct, tRes)
			else
				text = isEn
					and string.format("◆ Appraisal: [%s] Weight %d/%d (%d%%) · Open %d", rk, totW, maxW, pct, remS)
					or  string.format("◆ 鑑定: [%s] 強度 %d/%d (%d%%) · 残枠 %d", rk, totW, maxW, pct, remS)
			end
		end
		col = ce.bestColor or { r = 168, g = 180, b = 196 }
	elseif cat == "armor" or cat == "shield" then
		local grd = tostring(res.grade or "C")
		local grdDisp = IsLowAppraisalRank(grd) and (isEn and ("Rank " .. grd) or ("評価" .. grd)) or grd
		local tRes = tonumber(res.totalResist) or 0
		text = isEn
			and string.format("◆ Appraisal: [%s] Weight %d/%d (%d%%) · Res %d", grdDisp, totW, maxW, pct, tRes)
			or  string.format("◆ 鑑定: [%s] 強度 %d/%d (%d%%) · 抵抗計 %d", grdDisp, totW, maxW, pct, tRes)
		col = res.gradeColor or { r = 175, g = 185, b = 200 }
	else
		local grd = tostring(res.grade or "C")
		local grdDisp = IsLowAppraisalRank(grd) and (isEn and ("Rank " .. grd) or ("評価" .. grd)) or grd
		text = isEn
			and string.format("◆ Appraisal: [%s] Weight %d/%d (%d%%) · Open %d", grdDisp, totW, maxW, pct, remS)
			or  string.format("◆ 鑑定: [%s] 強度 %d/%d (%d%%) · 残枠 %d", grdDisp, totW, maxW, pct, remS)
		col = res.gradeColor or { r = 175, g = 185, b = 200 }
	end

	if res.negTags and #res.negTags > 0 then
		local tag = res.negTags[1]
		local dispTag = isEn and (NEG_TAG_EN[tag] or tag) or tag
		text = text .. " · " .. dispTag
	end
	return text, col
end

function Ent.AppraiseSingleItem(objectId)
	local res = Ent.AppraiseItemObject(objectId)
	if not res then
		Ent.AppraiseStatusMsg = "アイテム情報を取得できませんでした（アイテムが見える状態で再試行してください）。"
		Ent.RefreshAppraiseTab()
		return false
	end
	Ent.AppraiseResult     = res
	local capPct = math.floor(((tonumber(res.totalWeight) or 0) / math.max(1, tonumber(res.maxTotalWeight) or 500)) * 100 + 0.5)
	Ent.AppraiseStatusMsg  = string.format("鑑定完了 (%s / 達成率 %d%%)", res.grade, capPct)
	Ent.RefreshAppraiseTab()
	return true
end

function Ent.StartAppraiseTarget()
	if not RequestTargetInfo then
		Ent.AppraiseStatusMsg = "ターゲットAPIを利用できません。"
		Ent.RefreshAppraiseTab()
		return
	end
	Ent.AppraiseTargetMode = "single"
	local win = Ent.WindowName
	if DoesWindowNameExist(win) then
		pcall(WindowUnregisterEventHandler, win, SystemData.Events.TARGET_SEND_ID_CLIENT)
		pcall(WindowRegisterEventHandler, win, SystemData.Events.TARGET_SEND_ID_CLIENT, "ArtemisEnt.OnAppraiseTargetReceived")
	end
	Ent.AppraiseStatusMsg = "ターゲットカーソルで鑑定したいアイテムをクリックしてください…"
	Ent.RefreshAppraiseTab()
	pcall(RequestTargetInfo)
end

function Ent.OnAppraiseTargetReceived()
	Ent.AppraiseTargetMode = nil
	local win = Ent.WindowName
	if DoesWindowNameExist(win) then
		pcall(WindowUnregisterEventHandler, win, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	local objId = SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId) or 0
	if objId <= 0 then
		Ent.AppraiseStatusMsg = "鑑定ターゲットがキャンセルされました。"
		Ent.RefreshAppraiseTab()
		return
	end
	Ent.AppraiseSingleItem(objId)
end

function Ent.TryConsumeDraggedItemForAppraisal()
	if not (SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM) then
		return false
	end
	local cur     = (DragWindow and DragWindow.CurrentItem) or (DragWindow and DragWindow.LastDraggedItem) or nil
	local lastSrc = ContainerWindow and ContainerWindow.LastDraggedSource or nil
	local objId   = tonumber(SystemData.DragItem.itemId)
		or (cur and tonumber(cur.itemId))
		or (lastSrc and tonumber(lastSrc.objectId))
		or 0

	local droppedOk = false
	if DragSlotDropObjectToSource then
		local ok, res = pcall(DragSlotDropObjectToSource)
		droppedOk = (ok and res == true)
	end
	if not droppedOk and DragSlotDropObjectToObject and WindowData and WindowData.PlayerStatus and (tonumber(WindowData.PlayerStatus.PlayerId) or 0) > 0 then
		pcall(DragSlotDropObjectToObject, WindowData.PlayerStatus.PlayerId)
	end

	if objId > 0 then
		Ent.AppraiseSingleItem(objId)
		return true
	end
	return false
end

----------------------------------------------------------------
-- 6. Tarot Item Trigger Hooks (Zero Bestiary/Loot Polling)
----------------------------------------------------------------
function Ent.OnPlayerUsedItem(itemId)
	local info = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId])
		or (Artemis.DataStore and Artemis.DataStore.GetObjectInfo and Artemis.DataStore.GetObjectInfo(itemId, false))
	local objType = info and tonumber(info.objectType) or 0
	if objType <= 0 then return end

	-- 0x12A5..0x12AC (4773..4780): UO Tarot Cards
	if objType >= 4773 and objType <= 4780 then
		Ent.OpenTab("tarot")
		if not Ent.TarotDrawn then
			Ent.DrawTarot(false)
		end
	end
end

function Ent.InstallHooks()
	if Interface and Interface.ItemUseRequest and not Ent.ItemHooked then
		local origItemUse = Interface.ItemUseRequest
		Interface.ItemUseRequest = function(...)
			origItemUse(...)
			if Ent.ItemTriggerEnabled and not Ent.IsInCombatDanger() then
				local usedId = GameData and GameData.UseRequests and tonumber(GameData.UseRequests.UseItem) or 0
				if usedId > 0 then
					pcall(Ent.OnPlayerUsedItem, usedId)
				end
			end
		end
		Ent.ItemHooked = true
	end
end

----------------------------------------------------------------
-- 7. Gypsy Tarot Fortune
----------------------------------------------------------------
function Ent.DrawTarot(isDailyOfficial)
	local n = #Ent.TarotDeck
	local indices = {}
	for i = 1, n do indices[i] = i end

	local seedVal = math.floor(((tonumber(Interface and Interface.TimeSinceLogin) or 1) * 997) + 0.5)
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 777
	if isDailyOfficial then
		seedVal = pid * 31 + 20261113
	else
		seedVal = seedVal + math.random(1, 999999)
	end

	local function nextRand(maxN)
		seedVal = (seedVal * 1103515245 + 12345) % 2147483648
		return (seedVal % maxN) + 1
	end

	for i = n, 2, -1 do
		local j = isDailyOfficial and nextRand(i) or math.random(1, i)
		indices[i], indices[j] = indices[j], indices[i]
	end

	Ent.TarotCards = {}
	local upCount = 0
	for slot = 1, 3 do
		local card = Ent.TarotDeck[indices[slot]]
		local upright = isDailyOfficial and ((nextRand(10) > 3)) or (math.random(1, 10) > 3)
		if upright then upCount = upCount + 1 end
		Ent.TarotCards[slot] = {
			card    = card,
			upright = upright,
		}
	end

	local spotIdx  = isDailyOfficial and nextRand(#Ent.LuckySpots) or math.random(1, #Ent.LuckySpots)
	local colorIdx = isDailyOfficial and nextRand(#Ent.LuckyColors) or math.random(1, #Ent.LuckyColors)
	local stars    = 2 + upCount
	local rankNames = {
		[2] = "★★☆☆☆ 末吉 — 慎重な準備が吉を呼ぶ日",
		[3] = "★★★☆☆ 中吉 — 安定した戦果が期待できる好日",
		[4] = "★★★★☆ 吉 — 良き出会いと戦利品に恵まれる日！",
		[5] = "★★★★★ 大吉 — ブリタニアの祝福が宿る最高の日！",
	}

	Ent.TarotSummary = {
		starsText = rankNames[stars] or rankNames[4],
		advice    = Ent.TarotCards[3].upright and Ent.TarotCards[3].card.up or Ent.TarotCards[3].card.rev,
		spot      = Ent.LuckySpots[spotIdx],
		color     = Ent.LuckyColors[colorIdx],
		isDaily   = (isDailyOfficial == true),
	}
	Ent.TarotDrawn = true
	Ent.RefreshTarotTab()
end

function Ent.SetMapNavigation(x, y, facet, labelStr)
	if MapWindow and MapWindow.SetNavTarget then
		pcall(MapWindow.SetNavTarget, x, y, facet, labelStr)
		if Actions and Actions.ToggleMapWindow and (not DoesWindowNameExist("MapWindow") or not WindowGetShowing("MapWindow")) then
			pcall(Actions.ToggleMapWindow)
		end
		if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
			WindowUtils.ChatPrint(
				W(string.format("[Artemis ナビ設定] ★ %s (%d, %d) へ目的地を設定しました。", labelStr, x, y)),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	end
end

----------------------------------------------------------------
-- 8. Lazy 2-Pane Hub Window Builder (ARTEMIS Tools — BUG-080)
----------------------------------------------------------------
function Ent.EnsureHubWindow()
	local win = Ent.WindowName
	if DoesWindowNameExist(win) then
		if (not DoesWindowNameExist(win .. "Page_appraisePropRow9")
			or not DoesWindowNameExist(win .. "Page_appraiseResistBar")
			or not DoesWindowNameExist(win .. "Page_dict")
			or not DoesWindowNameExist(win .. "Page_clock")
			or not DoesWindowNameExist(win .. "Page_sysinfo")
			or not DoesWindowNameExist(win .. "Page_sysmeter")
			or DoesWindowNameExist(win .. "Page_tools")
			or DoesWindowNameExist(win .. "Page_emote")
			or DoesWindowNameExist(win .. "Page_appraiseBtnTargetContainer")
			or DoesWindowNameExist(win .. "BtnCombatGuard")
			or DoesWindowNameExist(win .. "Page_bestiary")
			or DoesWindowNameExist(win .. "Page_summary")) and DestroyWindow then
			pcall(DestroyWindow, win)
		else
			return
		end
	end
	local UI = Artemis.UI
	if not UI then return end
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local winW = 808
	local winH = 432

	UI.CreateWindow({
		name     = win,
		width    = winW,
		height   = winH,
		point    = "center",
		x        = 0,
		y        = 0,
		visible  = false,
		movable  = true,
		savePos  = true,
		onRClick = function()
			WindowSetShowing(win, false)
			Ent.UpdateControlBarVisual()
		end,
	})

	-- Clean Header Bar (Title + Close only; CombatGuard & Photo moved to Photo & RP page)
	UI.CreateLabel(win, win .. "Title", {
		text      = "★ ARTEMIS ツール",
		x         = 16,
		y         = 9,
		width     = 480,
		height    = 22,
		fontScale = 0.88,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = winW - 42,
		y       = 7,
		width   = 28,
		height  = 22,
		style   = "danger",
		tooltip = "ARTEMIS ツールを閉じます（右クリックでも閉じられます）",
		onClick = function()
			WindowSetShowing(win, false)
			Ent.UpdateControlBarVisual()
		end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", {
		x      = 14,
		y      = 35,
		width  = winW - 28,
		height = 1,
	})

	-- Left Flat-List Sidebar (x=12, y=42, width=168, height=378)
	local sideCard = win .. "SideNavCard"
	UI.CreateCard(win, sideCard, {
		x           = 12,
		y           = 42,
		width       = 168,
		height      = 378,
		handleInput = true,
	})
	BindInnerCardDragToHub(sideCard)

	UI.CreateLabel(sideCard, win .. "SideGrpPlay", {
		text      = "■ プレイ・便利ツール",
		x         = 10,
		y         = 10,
		width     = 148,
		height    = 18,
		fontScale = 0.68,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateDivider(sideCard, win .. "SideDiv", {
		x      = 10,
		y      = 226,
		width  = 148,
		height = 1,
	})

	UI.CreateLabel(sideCard, win .. "SideGrpPc", {
		text      = "■ PC監視・計測",
		x         = 10,
		y         = 234,
		width     = 148,
		height    = 18,
		fontScale = 0.68,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 52, g = 211, b = 153 },
	})

	local playIdx = 0
	local pcIdx   = 0
	for _, t in ipairs(Ent.Tabs) do
		local tabId = t.id
		local btnY
		if t.group == "pc" then
			pcIdx = pcIdx + 1
			btnY = 256 + (pcIdx - 1) * 32
		else
			playIdx = playIdx + 1
			btnY = 32 + (playIdx - 1) * 32
		end
		UI.CreateButton(sideCard, win .. "Tab_" .. tabId, {
			text      = t.label,
			x         = 6,
			y         = btnY,
			width     = 156,
			height    = 28,
			fontScale = 0.76,
			flatNav   = true,
			noStripe  = true,
			align     = "left",
			labelX    = 10,
			labelY    = 4,
			tooltip   = t.tooltip,
			style     = (tabId == Ent.ActiveTab) and "primary" or "default",
			onClick   = function()
				Ent.SelectTab(tabId)
			end,
		})
	end

	-- Create 8 Pooled Sub-Pages (612 x 378 at x=186, y=42) — 100% compatible with existing 612x378 builders!
	for _, t in ipairs(Ent.Tabs) do
		local pName = win .. "Page_" .. t.id
		UI.CreateCard(win, pName, {
			x           = 186,
			y           = 42,
			width       = 612,
			height      = 378,
			handleInput = true,
		})
		BindInnerCardDragToHub(pName)
		WindowSetShowing(pName, t.id == Ent.ActiveTab)
	end

	Ent.BuildAppraisePage(win .. "Page_appraise")
	if Artemis.RareDropAlert and Artemis.RareDropAlert.BuildHubPage then
		Artemis.RareDropAlert.BuildHubPage(win .. "Page_rare_drop")
	end
	Ent.BuildDictPage(win .. "Page_dict")
	Ent.BuildClockPage(win .. "Page_clock")
	Ent.BuildTarotPage(win .. "Page_tarot")
	Ent.BuildSysInfoPage(win .. "Page_sysinfo")
	Ent.BuildSysMeterPage(win .. "Page_sysmeter")
	if Artemis.RenderBench and Artemis.RenderBench.BuildBenchPage then
		Artemis.RenderBench.BuildBenchPage(win .. "Page_bench")
	end
	if UI.SetWindowScale then
		UI.SetWindowScale(win, 1.0, true)
	end
end

----------------------------------------------------------------
-- 10B. Tab 1: Item Appraisal (UO Imbuing Weight & Property Intensity)
----------------------------------------------------------------
Ent.APPRAISE_DETAIL_ROWS = 9

function Ent.BuildAppraisePage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	-- Top Action Bar (y=8, h=28; BUG-509 simplified to [単体鑑定] + [ドロップ鑑定] + hint label)
	UI.CreateButton(page, page .. "BtnTargetSingle", {
		text      = "単体鑑定",
		x         = 10,
		y         = 8,
		width     = 104,
		height    = 28,
		fontScale = 0.78,
		style     = "primary",
		tooltip   = "ターゲットカーソルで任意の装備をクリックして鑑定します。",
		onDrop    = function() Ent.TryConsumeDraggedItemForAppraisal() end,
		onClick   = function()
			if not Ent.TryConsumeDraggedItemForAppraisal() then
				Ent.StartAppraiseTarget()
			end
		end,
	})

	UI.CreateButton(page, page .. "BtnDropZone", {
		text      = "ドロップ鑑定",
		x         = 120,
		y         = 8,
		width     = 120,
		height    = 28,
		fontScale = 0.78,
		style     = "default",
		tooltip   = "アイテムを掴んでこのボタンの上で離すと即座に鑑定します（品物は元の場所へ安全に戻ります）。",
		onDrop    = function()
			Ent.TryConsumeDraggedItemForAppraisal()
		end,
		onClick   = function()
			if not Ent.TryConsumeDraggedItemForAppraisal() then
				Ent.StartAppraiseTarget()
			end
		end,
	})

	UI.CreateLabel(page, page .. "TopHint", {
		text      = "装備をクリック、またはドロップして強度・査定を確認",
		x         = 250,
		y         = 13,
		width     = 352,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	-- Single Item Detail View (Compact Summary y=38..94 + Optional 5-Resist Strip y=96..118 + 9 Pooled Prop Rows y=120..372)
	local sumCard = page .. "SummaryCard"
	UI.CreateCard(page, sumCard, {
		x      = 10,
		y      = 38,
		width  = 592,
		height = 56,
	})
	BindInnerCardDragToHub(sumCard)

	UI.CreateIconButton(sumCard, sumCard .. "Icon", {
		x      = 8,
		y      = 6,
		width  = 44,
		height = 44,
		style  = "active",
		onDrop = function() Ent.TryConsumeDraggedItemForAppraisal() end,
	})

	UI.CreateLabel(sumCard, sumCard .. "Name", {
		text      = "鑑定アイテム未選択",
		x         = 60,
		y         = 3,
		width     = 356,
		height    = 19,
		fontScale = 0.80,
		wordWrap  = false,
		color     = theme.TextPrimary,
	})

	UI.CreateLabel(sumCard, sumCard .. "Meta", {
		text      = Ent.AppraiseStatusMsg,
		x         = 60,
		y         = 22,
		width     = 356,
		height    = 16,
		fontScale = 0.70,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateLabel(sumCard, sumCard .. "SubInfo", {
		text      = "武器・防具・盾・アクセ・スペルブックのUO錬成強度と上限達成率を表示",
		x         = 60,
		y         = 39,
		width     = 356,
		height    = 15,
		fontScale = 0.68,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateLabel(sumCard, sumCard .. "Grade", {
		text      = "--",
		x         = 420,
		y         = 3,
		width     = 164,
		height    = 19,
		fontScale = 0.80,
		align     = "right",
		wordWrap  = false,
		color     = { r = 255, g = 216, b = 72 },
	})

	UI.CreateLabel(sumCard, sumCard .. "TotalWeight", {
		text      = "強度: 0 / 500",
		x         = 420,
		y         = 22,
		width     = 164,
		height    = 17,
		fontScale = 0.74,
		align     = "right",
		wordWrap  = false,
		color     = { r = 96, g = 224, b = 255 },
	})

	UI.CreateLabel(sumCard, sumCard .. "SlotsInfo", {
		text      = "枠: 0/5 | 余地: +500",
		x         = 420,
		y         = 39,
		width     = 164,
		height    = 15,
		fontScale = 0.68,
		align     = "right",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	-- Dedicated 1-Row Compact 5-Resistance Strip (saves 5 rows on Armor/Shields!)
	local resBar = page .. "ResistBar"
	UI.CreateCard(page, resBar, {
		x      = 10,
		y      = 96,
		width  = 592,
		height = 22,
	})
	BindInnerCardDragToHub(resBar)
	UI.CreateLabel(resBar, resBar .. "Text", {
		text      = "",
		x         = 10,
		y         = 3,
		width     = 470,
		height    = 16,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 160, g = 224, b = 255 },
	})
	UI.CreateLabel(resBar, resBar .. "Weight", {
		text      = "",
		x         = 482,
		y         = 3,
		width     = 102,
		height    = 16,
		fontScale = 0.72,
		align     = "right",
		wordWrap  = false,
		color     = { r = 255, g = 216, b = 72 },
	})
	WindowSetShowing(resBar, false)

	-- 9 Pooled Compact Property Intensity Rows (9 x 28px = 252px -> fits cleanly within y=120..372!)
	for r = 1, Ent.APPRAISE_DETAIL_ROWS do
		local row = page .. "PropRow" .. r
		UI.CreateCard(page, row, {
			x      = 10,
			y      = 120 + (r - 1) * 28,
			width  = 592,
			height = 26,
		})
		BindInnerCardDragToHub(row)

		UI.CreateLabel(row, row .. "Name", {
			text      = "--",
			x         = 8,
			y         = 4,
			width     = 186,
			height    = 18,
			fontScale = 0.74,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		UI.CreateLabel(row, row .. "ValPct", {
			text      = "",
			x         = 198,
			y         = 1,
			width     = 264,
			height    = 14,
			fontScale = 0.66,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		CreateWindowFromTemplate(row .. "BarBg", "ArtemisSolidRectTemplate", row)
		WindowClearAnchors(row .. "BarBg")
		WindowAddAnchor(row .. "BarBg", "topleft", row, "topleft", 198, 16)
		WindowSetDimensions(row .. "BarBg", 264, 7)
		WindowSetTintColor(row .. "BarBg", 22, 28, 38)
		WindowSetAlpha(row .. "BarBg", 0.95)
		WindowSetHandleInput(row .. "BarBg", false)

		CreateWindowFromTemplate(row .. "BarFill", "ArtemisSolidRectTemplate", row)
		WindowClearAnchors(row .. "BarFill")
		WindowAddAnchor(row .. "BarFill", "topleft", row, "topleft", 198, 16)
		WindowSetDimensions(row .. "BarFill", 2, 7)
		WindowSetTintColor(row .. "BarFill", 96, 224, 255)
		WindowSetAlpha(row .. "BarFill", 0.95)
		WindowSetHandleInput(row .. "BarFill", false)

		UI.CreateLabel(row, row .. "Weight", {
			text      = "",
			x         = 466,
			y         = 4,
			width     = 118,
			height    = 18,
			fontScale = 0.74,
			align     = "right",
			wordWrap  = false,
			color     = { r = 255, g = 216, b = 72 },
		})
	end
end

function Ent.RefreshAppraiseTab()
	local page = Ent.WindowName .. "Page_appraise"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	WindowSetShowing(page .. "SummaryCard", true)
	for r = 1, Ent.APPRAISE_DETAIL_ROWS do
		WindowSetShowing(page .. "PropRow" .. r, true)
	end

	local res = Ent.AppraiseResult
	local sumCard = page .. "SummaryCard"
	if not res then
		ApplyTileArtToIconButton(sumCard .. "Icon", 3823, 0)
		UI.SetText(sumCard .. "Name",        "アイテム鑑定（UO錬成強度 ＆ 独自アクセ査定）", theme.TextPrimary)
		UI.SetText(sumCard .. "Meta",        Ent.AppraiseStatusMsg or "", { r = 136, g = 212, b = 255 })
		UI.SetText(sumCard .. "SubInfo",     "単体鑑定・ドロップ鑑定＋6ビルド/錬成ベース自動査定対応", theme.TextSecondary)
		UI.SetText(sumCard .. "Grade",       "--", theme.TextSecondary)
		UI.SetText(sumCard .. "TotalWeight", "強度: -- / 500", theme.TextSecondary)
		UI.SetText(sumCard .. "SlotsInfo",   "枠: -- / 5", theme.TextSecondary)
		if DoesWindowNameExist(page .. "ResistBar") then WindowSetShowing(page .. "ResistBar", false) end
		for r = 1, Ent.APPRAISE_DETAIL_ROWS do
			local row = page .. "PropRow" .. r
			UI.SetText(row .. "Name",   "", theme.TextSecondary)
			UI.SetText(row .. "ValPct", "", theme.TextSecondary)
			UI.SetText(row .. "Weight", "", theme.TextSecondary)
			WindowSetShowing(row .. "BarBg",   false)
			WindowSetShowing(row .. "BarFill", false)
		end
		return
	end

	ApplyTileArtToIconButton(sumCard .. "Icon", res.objType > 0 and res.objType or 3823, res.hueId or 0)
	UI.SetText(sumCard .. "Name", res.name, theme.TextPrimary)

	local hasQuality = (res.catKey == "weapon_2h" or res.catKey == "weapon_1h" or res.catKey == "armor" or res.catKey == "shield")
	local catDisp = hasQuality and string.format("%s (%s)", res.catLabel, res.isHQ and "HQ" or "NQ") or res.catLabel
	local tags = { catDisp }
	if res.totalResist and res.totalResist > 0 then
		tags[#tags + 1] = string.format("合計抵抗 %d%%", res.totalResist)
	end
	if res.isArtifact then
		tags[#tags + 1] = "アーティファクト"
	elseif res.lootTier and res.lootTier ~= "" then
		tags[#tags + 1] = res.lootTier
	end
	if res.isShardBound then tags[#tags + 1] = "シャード帰属" end
	if res.hasSpecialArmorSkill then tags[#tags + 1] = "[★特別:スキル付]" end
	if res.isImbued then tags[#tags + 1] = "錬成済" end
	local hasNeg = (type(res.negTags) == "table" and #res.negTags > 0)
	if hasNeg then
		tags[#tags + 1] = "[!] " .. table.concat(res.negTags, "・")
	end
	UI.SetText(sumCard .. "Meta", table.concat(tags, " ｜ "), hasNeg and { r = 255, g = 144, b = 104 } or { r = 160, g = 216, b = 255 })

	if res.isCursedEquip then
		UI.SetText(sumCard .. "SubInfo", "呪い装備のため評価対象外", { r = 224, g = 88, b = 88 })
		UI.SetText(sumCard .. "Grade", "× CURSED (除外)", { r = 224, g = 88, b = 88 })
	elseif res.isArtifact then
		UI.SetText(sumCard .. "SubInfo", "固有アーティファクト（別枠表示）", { r = 255, g = 216, b = 72 })
		UI.SetText(sumCard .. "Grade", "★ AF", { r = 255, g = 216, b = 72 })
	elseif res.customEval then
		UI.SetText(sumCard .. "SubInfo", res.customEval.summaryText, res.customEval.bestColor)
		local rk = tostring(res.customEval.bestRank or "C")
		local gTxt
		if IsLowAppraisalRank(rk) then
			gTxt = string.format("★ 評価%s", rk)
		elseif res.customEval.bestLabel and res.customEval.bestLabel ~= "" then
			gTxt = string.format("★ %s (%s)", res.customEval.bestLabel, rk)
		else
			gTxt = string.format("★ %s", rk)
		end
		UI.SetText(sumCard .. "Grade", gTxt, res.customEval.bestColor)
	else
		local maxW = math.max(1, tonumber(res.maxTotalWeight) or 500)
		local pctW = math.floor(((tonumber(res.totalWeight) or 0) / maxW) * 100 + 0.5)
		local magicCnt = (type(res.props) == "table") and #res.props or 0
		UI.SetText(sumCard .. "SubInfo", string.format("上限達成率 %d%% ｜ 魔法 %d枠", pctW, magicCnt), theme.TextSecondary)
		local grd = tostring(res.grade or "C")
		local gTxt = IsLowAppraisalRank(grd) and string.format("★ 評価%s", grd) or string.format("★ %s", grd)
		UI.SetText(sumCard .. "Grade", gTxt, res.gradeColor)
	end

	UI.SetText(sumCard .. "TotalWeight", string.format("合計強度: %d / %d", res.totalWeight, res.maxTotalWeight or 500), res.gradeColor)
	UI.SetText(sumCard .. "SlotsInfo", string.format("枠: %d/5 ｜ 余地: +%d (%d枠)", res.propCount, res.remainWeight, res.remainSlots), theme.TextSecondary)

	-- Show 1-row 5-Resistance strip when item has resistances, otherwise start magic rows higher!
	local hasResBar = (res.resists and (tonumber(res.resists.count) or 0) > 0)
	local resBar = page .. "ResistBar"
	if DoesWindowNameExist(resBar) then
		if hasResBar then
			local rr = res.resists
			local rParts = {}
			if rr.phys > 0 then rParts[#rParts + 1] = string.format("物%d%%", rr.phys) end
			if rr.fire > 0 then rParts[#rParts + 1] = string.format("炎%d%%", rr.fire) end
			if rr.cold > 0 then rParts[#rParts + 1] = string.format("冷%d%%", rr.cold) end
			if rr.poi  > 0 then rParts[#rParts + 1] = string.format("毒%d%%", rr.poi)  end
			if rr.ene  > 0 then rParts[#rParts + 1] = string.format("エネ%d%%", rr.ene) end
			UI.SetText(resBar .. "Text", string.format("抵抗(%d種・計%d%%): %s", rr.count, res.totalResist or 0, table.concat(rParts, "  ")), { r = 148, g = 220, b = 255 })
			UI.SetText(resBar .. "Weight", string.format("抵抗強度 %d", rr.weightSum or 0), { r = 255, g = 216, b = 72 })
			WindowSetShowing(resBar, true)
		else
			WindowSetShowing(resBar, false)
		end
	end

	local rowStartY = hasResBar and 120 or 98
	local rowStepY  = hasResBar and 28  or 30
	local props = res.props or {}

	for r = 1, Ent.APPRAISE_DETAIL_ROWS do
		local row = page .. "PropRow" .. r
		WindowClearAnchors(row)
		WindowAddAnchor(row, "topleft", page, "topleft", 10, rowStartY + (r - 1) * rowStepY)
		local p = props[r]
		if p then
			local barCol = { r = 156, g = 172, b = 190 }
			if p.pct >= 100 then
				barCol = { r = 255, g = 212, b = 64 }
			elseif p.pct >= 80 then
				barCol = { r = 88, g = 220, b = 255 }
			elseif p.pct >= 50 then
				barCol = { r = 96, g = 224, b = 128 }
			end

			UI.SetText(row .. "Name", string.format("%d. %s", r, p.label), (p.pct >= 100) and barCol or theme.TextPrimary)
			local valText
			if p.isBool then
				valText = "固定特性 (100%)"
			elseif p.overCap then
				valText = string.format("%d / %d (MAX+)", p.val, p.maxVal)
			else
				valText = string.format("%d / %d (%d%%)", p.val, p.maxVal, p.pct)
			end
			if p.customTag and p.customTag ~= "" then
				valText = valText .. "  " .. p.customTag
			end
			local valCol = theme.TextSecondary
			local effSkRank = p.skillEntry and GetEffectiveSkillRank(p.skillEntry, p.val) or nil
			if effSkRank == "C" then
				valCol = { r = 255, g = 124, b = 104 }
			elseif effSkRank == "S" then
				valCol = { r = 255, g = 216, b = 72 }
			elseif effSkRank == "A" and p.skillEntry and p.skillEntry.id == "stealing" then
				valCol = { r = 96, g = 224, b = 255 }
			elseif p.customTag == "[錬成不可・神ベース]" then
				valCol = { r = 255, g = 216, b = 72 }
			end
			UI.SetText(row .. "ValPct", valText, valCol)
			UI.SetText(row .. "Weight", string.format("強度 %d", p.weight), barCol)

			local fillW = math.max(4, math.min(264, math.floor(264 * math.min(1.0, p.pct / 100.0) + 0.5)))
			WindowSetShowing(row .. "BarBg", true)
			WindowSetShowing(row .. "BarFill", true)
			WindowSetDimensions(row .. "BarFill", fillW, 7)
			WindowSetTintColor(row .. "BarFill", barCol.r, barCol.g, barCol.b)
		else
			UI.SetText(row .. "Name",   "", theme.TextSecondary)
			UI.SetText(row .. "ValPct", "", theme.TextSecondary)
			UI.SetText(row .. "Weight", "", theme.TextSecondary)
			WindowSetShowing(row .. "BarBg",   false)
			WindowSetShowing(row .. "BarFill", false)
		end
	end
end

----------------------------------------------------------------
-- 10C. Tab 3: Britannia Gypsy Tarot Fortune Page
----------------------------------------------------------------
function Ent.BuildTarotPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local positions = { "【第1札：現状・過去】", "【第2札：導きの八徳】", "【第3札：本日の結末】" }
	for i = 1, 3 do
		local cCard = page .. "Card" .. i
		UI.CreateCard(page, cCard, {
			x      = 12 + (i - 1) * 198,
			y      = 12,
			width  = 192,
			height = 158,
		})
		BindInnerCardDragToHub(cCard)

		UI.CreateLabel(cCard, cCard .. "Pos", {
			text      = positions[i],
			x         = 8,
			y         = 8,
			width     = 176,
			height    = 18,
			align     = "center",
			fontScale = 0.74,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateIconButton(cCard, cCard .. "Art", {
			x      = 68,
			y      = 32,
			width  = 56,
			height = 56,
			style  = "active",
		})
		ApplyTileArtToIconButton(cCard .. "Art", 4779, 0)

		UI.CreateLabel(cCard, cCard .. "Name", {
			text      = "？？？ (未開札)",
			x         = 8,
			y         = 96,
			width     = 176,
			height    = 22,
			align     = "center",
			fontScale = 0.80,
			wordWrap  = false,
			color     = { r = 250, g = 204, b = 21 },
		})

		UI.CreateLabel(cCard, cCard .. "Orient", {
			text      = "下のボタンで開札",
			x         = 8,
			y         = 122,
			width     = 176,
			height    = 20,
			align     = "center",
			fontScale = 0.74,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})
	end

	local res = page .. "ResultCard"
	UI.CreateCard(page, res, { x = 12, y = 178, width = 588, height = 142 })
	BindInnerCardDragToHub(res)

	UI.CreateLabel(res, res .. "Stars", {
		text      = "★ ジプシーのタロット占い — 本日のブリタニア運勢とラッキー狩場を占います",
		x         = 14,
		y         = 10,
		width     = 404,
		height    = 22,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	local realTarotOn = (not Artemis.Settings or not Artemis.Settings.Get) or (Artemis.Settings.Get("Entertainment", "TarotRealItemTrigger", true) ~= false)
	UI.CreateButton(res, res .. "BtnRealTarotLink", {
		text      = realTarotOn and "実物タロット連動: ON" or "実物タロット連動: OFF",
		x         = 424,
		y         = 7,
		width     = 152,
		height    = 22,
		fontScale = 0.72,
		noStripe  = true,
		style     = realTarotOn and "success" or "default",
		tooltip   = "ONにするとバックパック内の実物タロットカード（UOアイテム）をダブルクリックした際に自動でこの占い画面を開きます。",
		onClick   = function()
			local cur = (not Artemis.Settings or not Artemis.Settings.Get) or (Artemis.Settings.Get("Entertainment", "TarotRealItemTrigger", true) ~= false)
			local nxt = not cur
			if Artemis.Settings and Artemis.Settings.Set then
				Artemis.Settings.Set("Entertainment", "TarotRealItemTrigger", nxt)
			end
			UI.SetButtonStyle(res .. "BtnRealTarotLink", nxt and "success" or "default", nxt and "実物タロット連動: ON" or "実物タロット連動: OFF")
		end,
	})

	UI.CreateLabel(res, res .. "Advice", {
		text      = "「本日の運勢を占う」を押すと、3枚のカードから今日の導き・おすすめ狩場・ラッキーカラー（UO Hue）が明かされます。",
		x         = 14,
		y         = 36,
		width     = 560,
		height    = 22,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextPrimary,
	})

	UI.CreateDivider(res, res .. "Div", { x = 14, y = 62, width = 560, height = 1 })

	UI.CreateLabel(res, res .. "SpotLbl", {
		text      = "◆ ラッキー狩場: 未鑑定",
		x         = 14,
		y         = 72,
		width     = 432,
		height    = 22,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(res, res .. "BtnNavSpot", {
		text    = "★ 狩場へナビ",
		x       = 454,
		y       = 69,
		width   = 120,
		height  = 26,
		style   = "primary",
		tooltip = "占いで出たラッキー狩場の入口座標をワールドマップの目的地ナビ（★）に設定します",
		onClick = function()
			if Ent.TarotSummary and Ent.TarotSummary.spot then
				local sp = Ent.TarotSummary.spot
				Ent.SetMapNavigation(sp.x, sp.y, sp.facet, sp.name)
			end
		end,
	})

	UI.CreateDivider(res, res .. "HueSwatch", {
		x      = 14,
		y      = 106,
		width  = 22,
		height = 22,
		color  = { r = 68, g = 152, b = 255, a = 1.0 },
	})

	UI.CreateLabel(res, res .. "ColorLbl", {
		text      = "◆ ラッキーカラー ＆ 標的モンスター: 未鑑定",
		x         = 44,
		y         = 107,
		width     = 530,
		height    = 22,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextPrimary,
	})

	UI.CreateButton(page, page .. "BtnDailyDraw", {
		text    = "★ 本日の公式運勢を占う",
		x       = 12,
		y       = 330,
		width   = 212,
		height  = 34,
		style   = "primary",
		onClick = function()
			Ent.DrawTarot(true)
		end,
	})

	UI.CreateButton(page, page .. "BtnFreeDraw", {
		text    = "フリーシャッフル再占い",
		x       = 232,
		y       = 330,
		width   = 196,
		height  = 34,
		style   = "default",
		onClick = function()
			Ent.DrawTarot(false)
		end,
	})

	UI.CreateButton(page, page .. "BtnOverheadFortune", {
		text    = "頭上に運勢表示 (自分のみ)",
		x       = 436,
		y       = 330,
		width   = 164,
		height  = 34,
		style   = "success",
		onClick = function()
			if not Ent.TarotDrawn or not Ent.TarotSummary then
				Ent.DrawTarot(true)
			end
			if Ent.TarotSummary and WindowUtils and WindowUtils.SendOverheadText then
				WindowUtils.SendOverheadText(
					W(string.format("[タロット: %s | 狩場: %s]", Ent.TarotSummary.starsText, Ent.TarotSummary.spot.name)),
					Ent.TarotSummary.color.hue or 1152,
					true
				)
			end
		end,
	})
end

function Ent.RefreshTarotTab()
	local page = Ent.WindowName .. "Page_tarot"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	if not Ent.TarotDrawn or not Ent.TarotSummary then
		return
	end

	for i = 1, 3 do
		local cCard = page .. "Card" .. i
		local entry = Ent.TarotCards[i]
		if entry and entry.card then
			ApplyTileArtToIconButton(cCard .. "Art", entry.card.tile, entry.upright and 0 or 1154)
			UI.SetText(cCard .. "Name", entry.card.name, { r = 250, g = 204, b = 21 })
			UI.SetText(
				cCard .. "Orient",
				entry.upright and "▲ 正位置 (追い風)" or "▼ 逆位置 (慎重・転機)",
				entry.upright and { r = 52, g = 211, b = 153 } or { r = 251, g = 146, b = 60 }
			)
		end
	end

	local res = page .. "ResultCard"
	local sum = Ent.TarotSummary
	UI.SetText(res .. "Stars", sum.starsText, { r = 250, g = 204, b = 21 })
	UI.SetText(res .. "Advice", "お告げ: 「" .. sum.advice .. "」", theme.TextPrimary)
	UI.SetText(
		res .. "SpotLbl",
		string.format("◆ ラッキー狩場: %s (%d, %d)", sum.spot.name, sum.spot.x, sum.spot.y),
		theme.TextAccent
	)
	UI.ApplyStyle(res .. "HueSwatch", { r = sum.color.rgb.r, g = sum.color.rgb.g, b = sum.color.rgb.b, a = 1.0 })
	UI.SetText(
		res .. "ColorLbl",
		string.format("◆ ラッキー色: %s (Hue #%d)  |  好相性: %s", sum.color.name, sum.color.hue, sum.spot.mob),
		theme.TextPrimary
	)
end

----------------------------------------------------------------
-- 8D. Separated Dedicated Pages (BUG-080):
--     - Page_dict     : Monster Name Japanese Dictionary
--     - Page_clock    : Britannia Astronomical Clock
--     - Page_sysinfo  : PC Info & 2GB Memory Monitor
--     - Page_sysmeter : 3D System Meter Control & Per-Gauge Toggles
----------------------------------------------------------------
function Ent.BuildDictPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local mCard = page .. "MnrCard"
	UI.CreateCard(page, mCard, { x = 12, y = 12, width = 588, height = 228, handleInput = true })
	BindInnerCardDragToHub(mCard)

	UI.CreateLabel(mCard, mCard .. "Title", {
		text      = "◆ モンスター名 日本語辞書 (Monster Name Replacer)",
		x         = 14,
		y         = 12,
		width     = 560,
		height    = 22,
		fontScale = 0.86,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateLabel(mCard, mCard .. "Status", {
		text      = "辞書状態を読み込み中...",
		x         = 14,
		y         = 40,
		width     = 560,
		height    = 22,
		fontScale = 0.80,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
	})

	UI.CreateButton(mCard, mCard .. "BtnToggle", {
		text      = "日本語置換: OFF",
		x         = 14,
		y         = 72,
		width     = 146,
		height    = 32,
		fontScale = 0.78,
		style     = "default",
		tooltip   = "モンスター名・死体名の日本語辞書置換を全体ON/OFFします",
		onClick   = function()
			local MNR = Artemis and Artemis.MonsterNameReplacer
			if MNR and MNR.SetEnabled and MNR.IsEnabled then
				MNR.SetEnabled(not MNR.IsEnabled())
				Ent.RefreshDictTab()
			end
		end,
	})

	UI.CreateButton(mCard, mCard .. "BtnReload", {
		text      = "辞書を再読込",
		x         = 168,
		y         = 72,
		width     = 128,
		height    = 32,
		fontScale = 0.78,
		style     = "default",
		tooltip   = "外部辞書 (monster_names.txt) とゲーム内辞書を再読込して即時反映します",
		onClick   = function()
			local MNR = Artemis and Artemis.MonsterNameReplacer
			if MNR and MNR.ReloadDictionaries then
				MNR.ReloadDictionaries()
				Ent.RefreshDictTab()
			end
		end,
	})

	UI.CreateButton(mCard, mCard .. "BtnOpenMgr", {
		text      = "◆ 辞書登録・管理画面を開く",
		x         = 304,
		y         = 72,
		width     = 270,
		height    = 32,
		fontScale = 0.78,
		style     = "primary",
		tooltip   = "モンスター名日本語辞書の登録・編集・一覧管理ウィンドウを開閉します",
		onClick   = function()
			local MNR = Artemis and Artemis.MonsterNameReplacer
			if MNR and MNR.ToggleWindow then
				MNR.ToggleWindow()
				Ent.RefreshDictTab()
			end
		end,
	})

	UI.CreateLabel(mCard, mCard .. "ScopeLbl", {
		text      = "適用スコープ (1クリックで個別にON/OFF切替):",
		x         = 14,
		y         = 120,
		width     = 560,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	for idx, sc in ipairs(Ent.MnrScopeDefs) do
		local scKey = sc.key
		UI.CreateButton(mCard, mCard .. "Scope_" .. scKey, {
			text      = sc.label .. ": ON",
			x         = 14 + (idx - 1) * 114,
			y         = 148,
			width     = 108,
			height    = 32,
			fontScale = 0.74,
			style     = "success",
			tooltip   = sc.label .. " 表示に対するモンスター名日本語置換をON/OFFします",
			onClick   = function()
				local MNR = Artemis and Artemis.MonsterNameReplacer
				if MNR and MNR.ToggleScope then
					MNR.ToggleScope(scKey)
					Ent.RefreshDictTab()
				end
			end,
		})
	end

	UI.CreateLabel(mCard, mCard .. "TipLine", {
		text      = "※ monster_names.txt 編集後も［辞書を再読込］で即時反映できます。",
		x         = 14,
		y         = 190,
		width     = 560,
		height    = 30,
		fontScale = 0.70,
		wordWrap  = true,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	local infoCard = page .. "DictGuideCard"
	UI.CreateCard(page, infoCard, { x = 12, y = 250, width = 588, height = 116, handleInput = true })
	BindInnerCardDragToHub(infoCard)

	UI.CreateLabel(infoCard, infoCard .. "Hdr", {
		text      = "■ 日本語辞書の活用ヒント",
		x         = 14,
		y         = 10,
		width     = 560,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})
	UI.CreateLabel(infoCard, infoCard .. "Body", {
		text      = "・移動ターゲットドック・頭上名・オブジェクトハンドル・ターゲットHUD・単体HPバーの5か所へ個別に適用できます。\n・管理画面からゲーム内で新しいモンスター名・ボスの日本語訳をその場で登録／編集できます。\n・英語原文のまま見たい画面だけオフにすることで、視認性と英語検索性を両立できます。",
		x         = 14,
		y         = 34,
		width     = 560,
		height    = 72,
		fontScale = 0.74,
		wordWrap  = true,
		color     = theme.TextSecondary or { r = 186, g = 200, b = 220 },
	})
end

function Ent.RefreshDictTab()
	local page = Ent.WindowName .. "Page_dict"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local mCard = page .. "MnrCard"
	local MNR = Artemis and Artemis.MonsterNameReplacer
	if MNR then
		local enabled = (MNR.IsEnabled and MNR.IsEnabled()) == true
		local actCnt  = tonumber(MNR.ActiveCount) or 0
		local extCnt  = tonumber(MNR.ExternalCount) or 0
		local inCnt   = tonumber(MNR.InGameCount) or 0
		local stText = string.format(
			"状態: %s  |  有効辞書: %d件 (外部: %d / ゲーム内: %d)",
			enabled and "ON (日本語置換中)" or "OFF (英語原文)",
			actCnt, extCnt, inCnt
		)
		UI.SetText(mCard .. "Status", stText, enabled and { r = 52, g = 211, b = 153 } or { r = 203, g = 213, b = 225 })
		UI.SetButtonStyle(mCard .. "BtnToggle", enabled and "success" or "default", enabled and "日本語置換: ON" or "日本語置換: OFF")

		for _, sc in ipairs(Ent.MnrScopeDefs) do
			local on = (MNR.IsScopeEnabled and MNR.IsScopeEnabled(sc.key)) == true
			UI.SetButtonStyle(mCard .. "Scope_" .. sc.key, on and "success" or "default", sc.label .. (on and ": ON" or ": OFF"))
		end
		local mgrOpen = MNR.WINDOW_NAME and DoesWindowNameExist(MNR.WINDOW_NAME) and WindowGetShowing(MNR.WINDOW_NAME)
		UI.SetButtonStyle(mCard .. "BtnOpenMgr", mgrOpen and "success" or "primary", mgrOpen and "◆ 辞書管理画面を閉じる" or "◆ 辞書登録・管理画面を開く")
	else
		UI.SetText(mCard .. "Status", "モンスター名 日本語辞書モジュールは現在利用できません", { r = 248, g = 113, b = 113 })
	end
end

function Ent.BuildClockPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local cCard = page .. "ClockCard"
	UI.CreateCard(page, cCard, { x = 12, y = 12, width = 588, height = 242, handleInput = true })
	BindInnerCardDragToHub(cCard)

	UI.CreateLabel(cCard, cCard .. "Title", {
		text      = "★ ブリタニア天体時計・月齢 (Chrono Clock)",
		x         = 14,
		y         = 12,
		width     = 560,
		height    = 22,
		fontScale = 0.86,
		wordWrap  = false,
		color     = { r = 242, g = 212, b = 128 },
	})

	UI.CreateLabel(cCard, cCard .. "BritLine", {
		text      = "ブリタニア時刻を計算中...",
		x         = 14,
		y         = 44,
		width     = 560,
		height    = 24,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 248, g = 250, b = 252 },
	})

	UI.CreateLabel(cCard, cCard .. "MoonLine", {
		text      = "Trammel / Felucca 月齢 ＆ 現地時刻を計算中...",
		x         = 14,
		y         = 76,
		width     = 560,
		height    = 22,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 186, g = 200, b = 220 },
	})

	UI.CreateButton(cCard, cCard .. "BtnCompact", {
		text      = "表示形式: フル",
		x         = 14,
		y         = 118,
		width     = 182,
		height    = 32,
		fontScale = 0.76,
		style     = "default",
		tooltip   = "天体時計のフル表示 / コンパクト表示を切り替えます",
		onClick   = function()
			local CC = Artemis and Artemis.ChronoClock
			if CC and CC.ToggleCompactMode then
				CC.ToggleCompactMode()
				Ent.RefreshClockTab()
			end
		end,
	})

	UI.CreateButton(cCard, cCard .. "BtnFrameless", {
		text      = "枠なし表示: OFF",
		x         = 204,
		y         = 118,
		width     = 182,
		height    = 32,
		fontScale = 0.76,
		style     = "default",
		tooltip   = "天体時計のウィンドウ枠・ヘッダーを隠す枠なしフローティング表示を切り替えます",
		onClick   = function()
			local CC = Artemis and Artemis.ChronoClock
			if CC and CC.ToggleFramelessMode then
				CC.ToggleFramelessMode()
				Ent.RefreshClockTab()
			end
		end,
	})

	UI.CreateButton(cCard, cCard .. "BtnLock", {
		text      = "位置ロック: OFF",
		x         = 394,
		y         = 118,
		width     = 180,
		height    = 32,
		fontScale = 0.76,
		style     = "default",
		tooltip   = "天体時計ウィンドウのドラッグ移動ロックを切り替えます",
		onClick   = function()
			local CC = Artemis and Artemis.ChronoClock
			if CC and CC.TogglePosLock then
				CC.TogglePosLock()
				Ent.RefreshClockTab()
			end
		end,
	})

	UI.CreateButton(cCard, cCard .. "BtnToggleWin", {
		text      = "★ 天体時計ウィンドウを表示 / 非表示",
		x         = 14,
		y         = 166,
		width     = 560,
		height    = 36,
		fontScale = 0.82,
		style     = "primary",
		tooltip   = "ブリタニア天体時計・月齢ウィジェットを画面に表示／非表示します（ツール画面を閉じても常駐表示されます）",
		onClick   = function()
			local CC = Artemis and Artemis.ChronoClock
			if CC and CC.ToggleWindow then
				CC.ToggleWindow()
				Ent.RefreshClockTab()
			end
		end,
	})

	UI.CreateLabel(cCard, cCard .. "FootNote", {
		text      = "※ 画面を閉じても時計は常駐します（上部バーの時計ボタンからも開閉可）。",
		x         = 14,
		y         = 208,
		width     = 560,
		height    = 28,
		fontScale = 0.70,
		wordWrap  = true,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})
end

function Ent.RefreshClockTab()
	local page = Ent.WindowName .. "Page_clock"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local cCard = page .. "ClockCard"
	local CC = Artemis and Artemis.ChronoClock
	if CC and CC.ComputeBritanniaSnapshot then
		local okSnap, snap = pcall(CC.ComputeBritanniaSnapshot)
		if okSnap and snap then
			local remM = math.floor((tonumber(snap.remRealSec) or 0) / 60)
			local remS = math.floor((tonumber(snap.remRealSec) or 0) % 60)
			local perStr = isEn and (snap.periodEn or "") or (snap.periodJp or "")
			local skyStr = isEn and (snap.skyTagEn or "") or (snap.skyTagJp or "")
			local nxtStr = isEn and (snap.nextLabelEn or "") or (snap.nextLabelJp or "")
			local britStr = string.format(
				"ブリタニア: %02d:%02d (%d:%02d%s) · %s (%s)  |  %s %dm%02ds",
				snap.uoHour or 0, snap.uoMin or 0, snap.h12 or 12, snap.uoMin or 0, snap.ampm or "AM",
				perStr, skyStr, nxtStr, remM, remS
			)
			UI.SetText(cCard .. "BritLine", britStr, snap.skyCol or { r = 248, g = 250, b = 252 })

			local phaseTbl = isEn and Ent.MoonPhaseNamesEn or Ent.MoonPhaseNamesJp
			local tramName = phaseTbl[snap.tramPhase or 0] or "?"
			local felName  = phaseTbl[snap.felPhase or 0] or "?"
			local shardTag = ""
			if CC.GetCurrentShardName then
				local okS, sName = pcall(CC.GetCurrentShardName)
				if okS and type(sName) == "string" and sName ~= "" then
					shardTag = "  |  " .. sName
				end
			end
			local realTimeStr = ""
			if CC.ComputeZoneTime and CC.TZ_PROFILES and CC.TZ_PROFILES.JP then
				local jh, jm, js = CC.ComputeZoneTime(snap.utcDays, CC.TZ_PROFILES.JP, snap.utcSecOfDay)
				realTimeStr = string.format("  |  JST %02d:%02d:%02d", jh or 0, jm or 0, js or 0)
			end
			UI.SetText(cCard .. "MoonLine", string.format("Trammel: %s  /  Felucca: %s%s%s", tramName, felName, shardTag, realTimeStr))
		end

		local isCompact   = CC.LoadBool and CC.LoadBool(CC.COMPACT_KEY, false) == true
		local isFrameless = CC.LoadBool and CC.LoadBool(CC.FRAMELESS_KEY, false) == true
		local isLocked    = CC.LoadBool and CC.LoadBool(CC.POS_LOCK_KEY, false) == true
		local isOpen      = CC.WindowName and DoesWindowNameExist(CC.WindowName) and WindowGetShowing(CC.WindowName)

		UI.SetButtonStyle(cCard .. "BtnCompact",   isCompact and "primary" or "default",   isCompact and "表示形式: コンパクト" or "表示形式: フル")
		UI.SetButtonStyle(cCard .. "BtnFrameless", isFrameless and "success" or "default", isFrameless and "枠なし表示: ON" or "枠なし表示: OFF")
		UI.SetButtonStyle(cCard .. "BtnLock",      isLocked and "warning" or "default",    isLocked and "位置ロック: ON" or "位置ロック: OFF")
		UI.SetButtonStyle(cCard .. "BtnToggleWin", isOpen and "success" or "primary",      isOpen and "★ 天体時計ウィンドウを非表示にする" or "★ 天体時計ウィンドウを表示する")
	else
		UI.SetText(cCard .. "BritLine", "ブリタニア天体時計モジュールは現在利用できません", { r = 248, g = 113, b = 113 })
	end
end

function Ent.BuildSysInfoPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local sCard = page .. "SysCard"
	UI.CreateCard(page, sCard, { x = 12, y = 12, width = 588, height = 210, handleInput = true })
	BindInnerCardDragToHub(sCard)

	UI.CreateLabel(sCard, sCard .. "Title", {
		text      = "■ PC情報・2GBメモリ監視 (UOSA 32bit 上限 2,048 MB)",
		x         = 14,
		y         = 10,
		width     = 430,
		height    = 20,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateLabel(sCard, sCard .. "HealthBadge", {
		text      = "計測中...",
		x         = 448,
		y         = 10,
		width     = 126,
		height    = 20,
		align     = "right",
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 72, g = 248, b = 188 },
	})

	UI.CreateGauge(sCard, sCard .. "MemGauge", {
		x         = 14,
		y         = 38,
		width     = 560,
		height    = 24,
		fontScale = 0.78,
		leftText  = "仮想空間メモリ",
		rightText = "-- / 2048 MB",
	})

	UI.CreateLabel(sCard, sCard .. "ApiLine", {
		text      = "描画API: 確認中...",
		x         = 14,
		y         = 72,
		width     = 560,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 92, g = 232, b = 255 },
	})

	UI.CreateLabel(sCard, sCard .. "GpuLine", {
		text      = "GPU: 確認中...",
		x         = 14,
		y         = 96,
		width     = 560,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 226, g = 236, b = 248 },
	})

	UI.CreateLabel(sCard, sCard .. "VramLine", {
		text      = "VRAM / 解像度: 確認中...",
		x         = 14,
		y         = 120,
		width     = 560,
		height    = 20,
		fontScale = 0.75,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 186, g = 200, b = 220 },
	})

	UI.CreateLabel(sCard, sCard .. "MemLine", {
		text      = "RAM / Luaヒープ / WD: 確認中...",
		x         = 14,
		y         = 144,
		width     = 560,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 215, g = 228, b = 242 },
	})

	UI.CreateLabel(sCard, sCard .. "HintLine", {
		text      = "※ 2GB上限の常時監視は UOUILauncher.exe 起動時に自動連携されます。",
		x         = 14,
		y         = 170,
		width     = 560,
		height    = 30,
		fontScale = 0.70,
		wordWrap  = true,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	local aCard = page .. "SysActCard"
	UI.CreateCard(page, aCard, { x = 12, y = 232, width = 588, height = 134, handleInput = true })
	BindInnerCardDragToHub(aCard)

	UI.CreateLabel(aCard, aCard .. "Hdr", {
		text      = "■ 診断アクション ＆ 常駐監視ウィンドウ",
		x         = 14,
		y         = 10,
		width     = 560,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(aCard, aCard .. "BtnProbe", {
		text      = "Vulkan 実動テスト",
		x         = 14,
		y         = 38,
		width     = 274,
		height    = 32,
		fontScale = 0.78,
		style     = "primary",
		tooltip   = "DXVK SwapChain へのライブ応答をテストし、Vulkan 稼働状態を実証確認します",
		onClick   = function()
			local SI = Artemis and Artemis.SystemInfo
			if SI and SI.StartLiveVulkanProbe then
				SI.StartLiveVulkanProbe()
				Ent.RefreshSysInfoTab()
			end
		end,
	})

	UI.CreateButton(aCard, aCard .. "BtnGC", {
		text      = "メモリ一括掃除 (GC実行)",
		x         = 300,
		y         = 38,
		width     = 274,
		height    = 32,
		fontScale = 0.78,
		style     = "default",
		tooltip   = "Lua ガベージコレクションを即時実行し、不要キャッシュを解放してヒープ使用量を削減します",
		onClick   = function()
			local SI = Artemis and Artemis.SystemInfo
			if SI and SI.RunManualGC then
				SI.RunManualGC()
				Ent.RefreshSysInfoTab()
			end
		end,
	})

	UI.CreateButton(aCard, aCard .. "BtnToggleWin", {
		text      = "★ 常駐監視ウィンドウを表示 / 非表示",
		x         = 14,
		y         = 82,
		width     = 560,
		height    = 36,
		fontScale = 0.80,
		style     = "success",
		tooltip   = "PC情報・2GBメモリ監視の独立フローティング窓を表示／非表示します（ツール画面を閉じても常駐表示できます）",
		onClick   = function()
			local SI = Artemis and Artemis.SystemInfo
			if SI and SI.ToggleWindow then
				SI.ToggleWindow()
				Ent.RefreshSysInfoTab()
			end
		end,
	})
end

function Ent.RefreshSysInfoTab()
	local page = Ent.WindowName .. "Page_sysinfo"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local sCard = page .. "SysCard"
	local aCard = page .. "SysActCard"
	local SI = Artemis and Artemis.SystemInfo
	if not SI then
		UI.SetText(sCard .. "ApiLine", "PC情報・2GBメモリ監視モジュールは現在利用できません", { r = 248, g = 113, b = 113 })
		return
	end

	local vk = SI.DxvkState or {}
	if not vk.checked and SI.InspectClientSideVulkan then
		pcall(SI.InspectClientSideVulkan, true)
		vk = SI.DxvkState or {}
	end
	if SI.ReadTelemetryStore then
		pcall(SI.ReadTelemetryStore)
	end

	local tele = SI.Telemetry or {}
	local own  = tele.fresh and tele.ownProc or nil
	local luaKB = (SI.GetLuaHeapKB and SI.GetLuaHeapKB()) or 0
	local luaMB = luaKB / 1024.0
	local diag = (Artemis.DataStore and Artemis.DataStore.GetDiagnostics and Artemis.DataStore.GetDiagnostics()) or {}
	local wdCount = (tonumber(diag.mobileStatus) or 0) + (tonumber(diag.mobileNames) or 0) + (tonumber(diag.transientObjectInfo) or tonumber(diag.objectInfo) or 0)

	local maxVirt = tonumber(SI.MAX_VIRTUAL_MB) or 2048
	if own and (tonumber(own.virtMB) or 0) > 0 then
		local _, statusLabel, txtCol, barCol = SI.EvaluateProcessHealth(own.virtMB)
		UI.SetText(sCard .. "HealthBadge", statusLabel or "OK", txtCol or { r = 72, g = 248, b = 188 })
		local ratio = math.max(0.02, math.min(1.0, own.virtMB / maxVirt))
		local pctInt = math.floor(ratio * 100.0 + 0.5)
		UI.SetGauge(
			sCard .. "MemGauge",
			ratio,
			isEn and string.format("Virtual %d%%", pctInt) or string.format("仮想空間 %d%%", pctInt),
			string.format("%d / %d MB", own.virtMB, maxVirt),
			barCol
		)
		local gcNote = SI.LastGcFreedKB and string.format(" (-%dKB)", math.floor(SI.LastGcFreedKB + 0.5)) or ""
		UI.SetText(sCard .. "MemLine", string.format("RAM: %d MB  |  Lua: %.1f MB%s  |  WD: %d", own.wsMB or 0, luaMB, gcNote, wdCount))
	else
		local luaWarn = (luaMB >= 64.0)
		UI.SetText(sCard .. "HealthBadge",
			luaWarn and (isEn and "LUA HIGH" or "Lua高負荷") or (isEn and "STANDALONE OK" or "単体稼働 OK"),
			luaWarn and { r = 255, g = 202, b = 72 } or { r = 120, g = 232, b = 192 })
		local ratio = math.max(0.03, math.min(1.0, luaMB / 96.0))
		UI.SetGauge(
			sCard .. "MemGauge",
			ratio,
			isEn and "Lua VM Heap" or "Luaヒープメモリ",
			string.format("%.2f MB (%d KB)", luaMB, math.floor(luaKB + 0.5)),
			luaWarn and { r = 218, g = 152, b = 36 } or { r = 48, g = 172, b = 218 }
		)
		UI.SetText(sCard .. "MemLine", isEn
			and string.format("Lua: %.2f MB | WD: %d | Launch via UOUILauncher for 2GB VA", luaMB, wdCount)
			or  string.format("Luaヒープ: %.2f MB  |  WD: %d件  |  ※2GB監視はランチャー起動時連携", luaMB, wdCount))
	end

	local isVulkanActive = (vk.dllPresent and vk.vulkanBound and vk.swapchainReady) or (own and own.vkLoaded)
	local probeTag = ""
	if vk.liveProbeStatus == "probing" then
		probeTag = isEn and " [Probing...]" or " [実動テスト中...]"
	elseif vk.liveProbeStatus == "verified" then
		probeTag = isEn and " [LIVE VERIFIED]" or " [LIVE実証OK]"
	elseif vk.liveProbeStatus == "no_response" then
		probeTag = isEn and " [No Response]" or " [応答なし]"
	end
	local apiStr = isVulkanActive
		and string.format("%s: Vulkan (DXVK %s)%s", isEn and "API" or "描画API", tostring(vk.dxvkVersion or "-"), probeTag)
		or  string.format("%s: Direct3D 9 (Native)", isEn and "API" or "描画API")
	UI.SetText(sCard .. "ApiLine", apiStr, isVulkanActive and { r = 92, g = 242, b = 204 } or { r = 225, g = 205, b = 150 })

	local gpuStr = string.format("GPU: %s (%s)", (vk.gpuName and vk.gpuName ~= "-") and vk.gpuName or "Direct3D9 Adapter", tostring(vk.gpuDriver or "-"))
	UI.SetText(sCard .. "GpuLine", gpuStr)

	local resCfg = (SystemData and SystemData.Settings and SystemData.Settings.Resolution) or {}
	local fpsCap = tonumber(resCfg.framerateMax) or 60
	local vsyncOn = (resCfg.enableVSync == true) and "ON" or "OFF"
	local vramPart = (tonumber(vk.vramGiB) or 0) > 0
		and string.format("VRAM: %.2f GiB", tonumber(vk.vramGiB) or 0)
		or  (isEn and "VRAM: Native D3D9" or "VRAM: 標準D3D9")
	UI.SetText(sCard .. "VramLine", string.format("%s  |  %s: %d  |  VSync: %s", vramPart, isEn and "FPS Cap" or "FPS上限", fpsCap, vsyncOn))

	local isOpen = SI.WindowName and DoesWindowNameExist(SI.WindowName) and WindowGetShowing(SI.WindowName)
	UI.SetButtonStyle(aCard .. "BtnToggleWin", isOpen and "success" or "primary",
		isOpen and "★ 常駐監視ウィンドウを非表示にする" or "★ 常駐監視ウィンドウを表示する")
end

Ent.SYSMETER_GAUGE_SLOTS = 8

-- BUG-100 / BUG-221: Concise button labels (<= 31 half-width incl. ": OFF") + detailed tooltips per gauge ID
Ent.SYSMETER_GAUGE_META = {
	fps = {
		label   = "FPS (フレームレート)",
		tooltip = "FPS（描画フレームレート: 0〜120 FPS）の3Dメーター表示をON/OFFします。\n50 FPS以上=快適（緑）、30〜49=やや低下（黄）、29以下=高負荷（赤）。",
	},
	wd = {
		label   = "WD (データ保持数)",
		tooltip = "WD（WindowData 一時メモリ保持数: 0〜200件）の3Dメーター表示をON/OFFします。\nモブ・アイテム一時キャッシュ件数を監視（メーターWクリックで手動GC）。",
	},
	luamem = {
		label   = "LUA MB (Luaメモリ)",
		tooltip = "LUA MB（Lua VM 実メモリ使用量: 0〜80 MB）の3Dメーター表示をON/OFFします。\n35 MB未満=快適、55 MB以上=高負荷（メーターWクリックでLua GC手動実行）。",
	},
	ft = {
		label   = "FRAME ms (フレーム応答)",
		tooltip = "FRAME ms（1フレーム応答時間: 0〜50 ms）の3Dメーター表示をON/OFFします。\n60 FPS基準=16.7 ms、20 ms以下=快適、33.3 ms超=カクつき（赤）。",
	},
	gate = {
		label   = "ACT GATE (行動キュー)",
		tooltip = "ACT GATE（行動キュー・自動回収待機数: 0〜15件）の3Dメーター表示をON/OFFします。\n一括回収・補充・整理の送信待ち件数とクールダウンを監視します。",
	},
	err = {
		label   = "CONSOLE (診断・エラー)",
		tooltip = "CONSOLE（Luaエラー・システム診断監視: 0〜10件）の3Dメーター表示をON/OFFします。\nUI内部スクリプトエラー件数を監視（メーターWクリックでコンソール開閉）。",
	},
	va_mem = {
		label   = "VA MB (仮想メモリ 2GB)",
		tooltip = "VA MB（32bit 仮想空間使用量: 針目盛り 1500〜2048 MB）の3Dメーター表示をON/OFFします。\n1500 MB以下=針0%（緑）、1800 MB以上=注意（黄）、1850 MB以上=危険（赤・再起動推奨）。\n※UOUILauncher起動中にリアルタイム計測（メーターWクリックでPC情報・2GB監視を開く）。",
	},
}
Ent.SYSMETER_GAUGE_META.lua_mem     = Ent.SYSMETER_GAUGE_META.luamem
Ent.SYSMETER_GAUGE_META.luaheap     = Ent.SYSMETER_GAUGE_META.luamem
Ent.SYSMETER_GAUGE_META.frame_ms    = Ent.SYSMETER_GAUGE_META.ft
Ent.SYSMETER_GAUGE_META.frametime   = Ent.SYSMETER_GAUGE_META.ft
Ent.SYSMETER_GAUGE_META.action_gate = Ent.SYSMETER_GAUGE_META.gate
Ent.SYSMETER_GAUGE_META.console     = Ent.SYSMETER_GAUGE_META.err
Ent.SYSMETER_GAUGE_META.virtual_mem = Ent.SYSMETER_GAUGE_META.va_mem

function Ent.BuildSysMeterPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local topCard = page .. "MeterTopCard"
	UI.CreateCard(page, topCard, { x = 12, y = 8, width = 588, height = 132, handleInput = true })
	BindInnerCardDragToHub(topCard)

	UI.CreateLabel(topCard, topCard .. "Title", {
		text      = "■ 3Dシステムメーター (FPS / WD / VA仮想空間 / Luaヒープ)",
		x         = 14,
		y         = 8,
		width     = 560,
		height    = 18,
		fontScale = 0.82,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateLabel(topCard, topCard .. "Status", {
		text      = "3Dシステムメーター状態を読み込み中...",
		x         = 14,
		y         = 30,
		width     = 560,
		height    = 18,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
	})

	UI.CreateButton(topCard, topCard .. "BtnVisible", {
		text      = "3Dメーター表示: OFF",
		x         = 14,
		y         = 54,
		width     = 274,
		height    = 30,
		fontScale = 0.76,
		style     = "primary",
		tooltip   = "デスクトップ上に常駐する3Dタコメーター（FPS・WD数・応答時間等）の表示をON/OFFします",
		onClick   = function()
			local Mon = Artemis and Artemis.SystemMonitor
			if Mon and Mon.SetVisible then
				local isVis = (Mon.WindowName and DoesWindowNameExist(Mon.WindowName) and WindowGetShowing(Mon.WindowName)) == true
				Mon.SetVisible(not isVis)
				Ent.RefreshSysMeterTab()
			end
		end,
	})

	UI.CreateButton(topCard, topCard .. "BtnLayout", {
		text      = "配列: 横並び",
		x         = 300,
		y         = 54,
		width     = 274,
		height    = 30,
		fontScale = 0.76,
		style     = "default",
		tooltip   = "3Dメーターの並び方向（横並び / 縦並び）を切り替えます",
		onClick   = function()
			local Mon = Artemis and Artemis.SystemMonitor
			if Mon and Mon.ToggleLayoutMode then
				Mon.ToggleLayoutMode()
				Ent.RefreshSysMeterTab()
			end
		end,
	})

	UI.CreateButton(topCard, topCard .. "BtnFrameless", {
		text      = "枠なしモード: OFF",
		x         = 14,
		y         = 92,
		width     = 274,
		height    = 30,
		fontScale = 0.76,
		style     = "default",
		tooltip   = "外枠パネルを隠して3Dゲージ本体だけを透過表示する枠なしモードを切り替えます",
		onClick   = function()
			local Mon = Artemis and Artemis.SystemMonitor
			if Mon and Mon.ToggleFramelessMode then
				Mon.ToggleFramelessMode()
				Ent.RefreshSysMeterTab()
			end
		end,
	})

	UI.CreateButton(topCard, topCard .. "BtnLock", {
		text      = "位置ロック: OFF",
		x         = 300,
		y         = 92,
		width     = 274,
		height    = 30,
		fontScale = 0.76,
		style     = "default",
		tooltip   = "3Dシステムメーターのドラッグ移動ロックをON/OFFします",
		onClick   = function()
			local Mon = Artemis and Artemis.SystemMonitor
			if Mon and Mon.TogglePosLock then
				Mon.TogglePosLock()
				Ent.RefreshSysMeterTab()
			end
		end,
	})

	local gCard = page .. "MeterGaugeCard"
	UI.CreateCard(page, gCard, { x = 12, y = 148, width = 588, height = 222, handleInput = true })
	BindInnerCardDragToHub(gCard)

	UI.CreateLabel(gCard, gCard .. "Hdr", {
		text      = "■ 表示する個別計器 (クリックでON/OFF切替):",
		x         = 14,
		y         = 8,
		width     = 560,
		height    = 18,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 52, g = 211, b = 153 },
	})

	for idx = 1, Ent.SYSMETER_GAUGE_SLOTS do
		local slotIdx = idx
		local col = (idx - 1) % 2
		local row = math.floor((idx - 1) / 2)
		UI.CreateButton(gCard, gCard .. "Gauge_" .. slotIdx, {
			text      = "計器",
			x         = 14 + col * 284,
			y         = 32 + row * 38,
			width     = 276,
			height    = 32,
			fontScale = 0.74,
			style     = "default",
			tooltip   = "この3Dメーター計器の表示をON/OFFします",
			onClick   = function()
				local Mon = Artemis and Artemis.SystemMonitor
				if Mon and type(Mon.Gauges) == "table" and Mon.Gauges[slotIdx] and Mon.SetGaugeEnabled and Mon.IsGaugeEnabled then
					local gid = Mon.Gauges[slotIdx].id
					Mon.SetGaugeEnabled(gid, not Mon.IsGaugeEnabled(gid))
					Ent.RefreshSysMeterTab()
				end
			end,
		})
	end

	UI.CreateLabel(gCard, gCard .. "FootNote", {
		text      = "※ 画面を閉じても3Dメーターは常駐します（右クリックでサイズ・透過度を変更可）。",
		x         = 14,
		y         = 186,
		width     = 560,
		height    = 28,
		fontScale = 0.70,
		wordWrap  = true,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})
end

function Ent.RefreshSysMeterTab()
	local page = Ent.WindowName .. "Page_sysmeter"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local topCard = page .. "MeterTopCard"
	local gCard   = page .. "MeterGaugeCard"
	local Mon = Artemis and Artemis.SystemMonitor
	if not Mon then
		UI.SetText(topCard .. "Status", "3Dシステムメーターモジュールは現在利用できません", { r = 248, g = 113, b = 113 })
		return
	end

	local isVis = false
	if Mon.WindowName and DoesWindowNameExist(Mon.WindowName) then
		isVis = (WindowGetShowing(Mon.WindowName) == true)
	elseif Mon.LoadBool then
		isVis = (Mon.LoadBool(Mon.VISIBLE_KEY, false) == true)
	end
	local layout    = (Mon.LoadStr and Mon.LoadStr(Mon.LAYOUT_KEY, "horiz")) or "horiz"
	local frameless = (Mon.LoadBool and Mon.LoadBool(Mon.FRAMELESS_KEY, false)) == true
	local isLocked  = (Mon.LoadBool and Mon.LoadBool(Mon.POS_LOCK_KEY, false)) == true
	local gauges    = (type(Mon.Gauges) == "table") and Mon.Gauges or {}

	local activeCount = 0
	for i = 1, #gauges do
		if Mon.IsGaugeEnabled and Mon.IsGaugeEnabled(gauges[i].id) then
			activeCount = activeCount + 1
		end
	end

	local stLine = string.format(
		"状態: %s  |  配列: %s  |  有効計器: %d / %d",
		isVis and "表示中" or "非表示",
		(layout == "vert") and "縦並び" or "横並び",
		activeCount, #gauges
	)
	UI.SetText(topCard .. "Status", stLine, isVis and { r = 52, g = 211, b = 153 } or { r = 203, g = 213, b = 225 })
	UI.SetButtonStyle(topCard .. "BtnVisible",   isVis and "success" or "primary",     isVis and "3Dメーター表示: ON (表示中)" or "3Dメーター表示: OFF (非表示)")
	UI.SetButtonStyle(topCard .. "BtnLayout",    (layout == "vert") and "primary" or "default", (layout == "vert") and "配列: 縦並び" or "配列: 横並び")
	UI.SetButtonStyle(topCard .. "BtnFrameless", frameless and "success" or "default", frameless and "枠なしモード: ON" or "枠なしモード: OFF")
	UI.SetButtonStyle(topCard .. "BtnLock",      isLocked and "warning" or "default",  isLocked and "位置ロック: ON" or "位置ロック: OFF")

	for idx = 1, Ent.SYSMETER_GAUGE_SLOTS do
		local btnName = gCard .. "Gauge_" .. idx
		local g = gauges[idx]
		if g then
			WindowSetShowing(btnName, true)
			local on = (Mon.IsGaugeEnabled and Mon.IsGaugeEnabled(g.id)) == true
			local meta = Ent.SYSMETER_GAUGE_META and Ent.SYSMETER_GAUGE_META[g.id]
			local gTitle, tipText
			if meta then
				gTitle  = meta.label
				tipText = meta.tooltip
			else
				gTitle  = g.shortTitle or g.unitLabel or tostring(g.id)
				tipText = (type(g.menuTitle) == "string" and g.menuTitle ~= "")
					and (g.menuTitle .. " の3Dメーター表示をON/OFFします")
					or "この3Dメーター計器の表示をON/OFFします"
			end
			if UI.Buttons and UI.Buttons[btnName] then
				UI.Buttons[btnName].tooltip = tipText
			end
			UI.SetButtonStyle(btnName, on and "success" or "default", gTitle .. (on and ": ON" or ": OFF"))
		else
			WindowSetShowing(btnName, false)
		end
	end
end

-- Legacy alias kept safe for external callers
function Ent.RefreshToolsTab()
	Ent.RefreshDictTab()
	Ent.RefreshClockTab()
end

----------------------------------------------------------------
-- 9. Hub Navigation, Refresh & ControlBar Sync
----------------------------------------------------------------
function Ent.IsValidTabId(tabId)
	for _, t in ipairs(Ent.Tabs) do
		if t.id == tabId then return true end
	end
	return false
end

function Ent.SelectTab(tabId)
	if tabId == "tools" then
		tabId = "dict"
	end
	if not Ent.IsValidTabId(tabId) then
		tabId = "appraise"
	end
	Ent.ActiveTab = tabId
	Ent.EnsureHubWindow()
	local win = Ent.WindowName
	if not DoesWindowNameExist(win) then return end

	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	for _, t in ipairs(Ent.Tabs) do
		local isSel = (t.id == Ent.ActiveTab)
		local tabLbl = (isEn and t.enLabel) or t.label
		Artemis.UI.SetButtonStyle(win .. "Tab_" .. t.id, isSel and "primary" or "default", tabLbl)
		if DoesWindowNameExist(win .. "Page_" .. t.id) then
			WindowSetShowing(win .. "Page_" .. t.id, isSel)
		end
	end
	Ent.RefreshHubUI()
end

function Ent.OpenTab(tabId)
	if tabId == "tools" then
		tabId = "dict"
	end
	Ent.EnsureHubWindow()
	local win = Ent.WindowName
	if not DoesWindowNameExist(win) then return end
	Ent.AutoHiddenByWar = false
	Ent.ManualOpenSafeUntil = ((Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0) + 60.0
	WindowSetShowing(win, true)
	if Artemis.UI and Artemis.UI.BringToFront then
		Artemis.UI.BringToFront(win)
	end
	Ent.SelectTab(tabId or Ent.ActiveTab)
	Ent.UpdateControlBarVisual()
end

function Ent.ToggleHub()
	Ent.EnsureHubWindow()
	local win = Ent.WindowName
	if not DoesWindowNameExist(win) then return end

	local nextShow = not WindowGetShowing(win)
	Ent.AutoHiddenByWar = false
	if nextShow then
		Ent.ManualOpenSafeUntil = ((Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0) + 60.0
	end
	WindowSetShowing(win, nextShow)
	if nextShow then
		if Artemis.UI and Artemis.UI.BringToFront then
			Artemis.UI.BringToFront(win)
		end
		Ent.SelectTab(Ent.ActiveTab)
	end
	Ent.UpdateControlBarVisual()
end

function Ent.RefreshHubUI()
	local win = Ent.WindowName
	if not DoesWindowNameExist(win) or not WindowGetShowing(win) then
		return
	end
	if Ent.ActiveTab == "appraise" then
		Ent.RefreshAppraiseTab()
	elseif Ent.ActiveTab == "rare_drop" then
		if Artemis.RareDropAlert and Artemis.RareDropAlert.RefreshHubPage then
			Artemis.RareDropAlert.RefreshHubPage()
		end
	elseif Ent.ActiveTab == "dict" then
		Ent.RefreshDictTab()
	elseif Ent.ActiveTab == "clock" then
		Ent.RefreshClockTab()
	elseif Ent.ActiveTab == "tarot" then
		Ent.RefreshTarotTab()
	elseif Ent.ActiveTab == "sysinfo" then
		Ent.RefreshSysInfoTab()
	elseif Ent.ActiveTab == "sysmeter" then
		Ent.RefreshSysMeterTab()
	elseif Ent.ActiveTab == "bench" then
		if Artemis.RenderBench and Artemis.RenderBench.RefreshBenchPage then
			Artemis.RenderBench.RefreshBenchPage()
		end
	end
end

function Ent.UpdateControlBarVisual()
	local cbWin = (Artemis.ControlBar and Artemis.ControlBar.WindowName) or "ArtemisControlBar"
	local cbBtn = cbWin .. "BtnFun"
	if DoesWindowNameExist(cbBtn) and Artemis.UI then
		local isOpen = DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName)
		local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		local txt = isEn and (isOpen and "Tools●" or "Tools") or (isOpen and "ツール●" or "ツール")
		Artemis.UI.SetButtonStyle(cbBtn, isOpen and "active" or "primary", txt)
	end
end

----------------------------------------------------------------
-- 10. ActionsWindow Drag & Right-Click Quick Context Menu
----------------------------------------------------------------
function Ent.BuildTooltipStrings()
	local titleW = W("ARTEMIS ツール (Artemis Tools)")
	local bodyStr = "【ARTEMIS ツール】\n・アイテム鑑定（UO錬成強度＆各プロパティ達成率）\n・モンスター名 日本語辞書 ＆ ブリタニア天体時計・月齢\n・タロット占い\n・PC情報・2GBメモリ監視 ／ 3Dシステムメーター ／ 描画ベンチマーク\n\n[左クリック]: ARTEMIS ツールを開閉\n[右クリック]: クイック起動メニュー\n[ドラッグ]: ホットバーの空き枠へ登録"
	return titleW, W(bodyStr)
end

function Ent.RegisterActionData()
	if not ActionsWindow then return end
	ActionsWindow.ActionData = ActionsWindow.ActionData or {}
	local titleW, bodyW = Ent.BuildTooltipStrings()
	ActionsWindow.ActionData[Ent.ACTION_ID] = {
		type           = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 64,
		inActionWindow = true,
		iconId         = Ent.ICON_ID,
		nameString     = titleW,
		detailString   = bodyW,
		callback       = L"script Artemis.Entertainment.ToggleHub()",
	}

	if ActionsWindow.Groups then
		local function ensureInGroup(grpIdx)
			local grp = ActionsWindow.Groups[grpIdx]
			if grp and type(grp.index) == "table" then
				for _, id in ipairs(grp.index) do
					if id == Ent.ACTION_ID then return end
				end
				table.insert(grp.index, 1, Ent.ACTION_ID)
			end
		end
		ensureInGroup(1)
		ensureInGroup(15)
	end
end

function Ent.BeginDragAction()
	Ent.RegisterActionData()
	if DragSlotSetActionMouseClickData and SystemData and SystemData.UserAction then
		DragSlotSetActionMouseClickData(
			SystemData.UserAction.TYPE_SPEECH_USER_COMMAND,
			Ent.ACTION_ID,
			Ent.ICON_ID
		)
	end
end

function Ent.AppendSlotContextMenu(param)
	if not ContextMenu then return end
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ アイテム鑑定を開く"), 0, "artemis_ent_tab_appraise", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ 日本語辞書を開く"), 0, "artemis_ent_tab_dict", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 天体時計を開く"), 0, "artemis_ent_tab_clock", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ タロット占いを開く"), 0, "artemis_ent_tab_tarot", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("■ PC情報・2GB監視を開く"), 0, "artemis_ent_tab_sysinfo", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("■ 3Dシステムメーターを開く"), 0, "artemis_ent_tab_sysmeter", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("⚡ 描画ベンチマークを開く"), 0, "artemis_ent_tab_bench", param, false)

	local fxSub = {
		{ str = W("戦時・戦闘中の自動退避保護"),     flags = 0, returnCode = "artemis_ent_opt_guard",    param = param, pressed = Ent.CombatMuteEnabled },
		{ str = W("実物タロットカード連動起動"),     flags = 0, returnCode = "artemis_ent_opt_item",     param = param, pressed = Ent.ItemTriggerEnabled },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("⚙ ツール保護・連動 ON/OFF ▸"), 0, 0, param, false, fxSub)
end

function Ent.HandleContextMenuReturnCode(returnCode, param)
	if type(returnCode) ~= "string" or not string.find(returnCode, "^artemis_ent_") then
		return false
	end
	if returnCode == "artemis_ent_tab_appraise" or returnCode == "artemis_ent_tab_bestiary" then
		Ent.OpenTab("appraise")
	elseif returnCode == "artemis_ent_tab_dict" or returnCode == "artemis_ent_tab_tools" then
		Ent.OpenTab("dict")
	elseif returnCode == "artemis_ent_tab_clock" then
		Ent.OpenTab("clock")
	elseif returnCode == "artemis_ent_tab_tarot" then
		Ent.OpenTab("tarot")
		if not Ent.TarotDrawn then Ent.DrawTarot(true) end
	elseif returnCode == "artemis_ent_tab_sysinfo" then
		Ent.OpenTab("sysinfo")
	elseif returnCode == "artemis_ent_tab_sysmeter" then
		Ent.OpenTab("sysmeter")
	elseif returnCode == "artemis_ent_tab_bench" then
		Ent.OpenTab("bench")
	elseif returnCode == "artemis_ent_open_mnr" then
		if Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.ToggleWindow then
			Artemis.MonsterNameReplacer.ToggleWindow()
		end
	elseif returnCode == "artemis_ent_open_clock" then
		if Artemis and Artemis.ChronoClock and Artemis.ChronoClock.ToggleWindow then
			Artemis.ChronoClock.ToggleWindow()
		end
	elseif returnCode == "artemis_ent_opt_toast" then
		Ent.ToastFXEnabled = not Ent.ToastFXEnabled
		Ent.SaveSettings()
		Ent.RefreshHubUI()
	elseif returnCode == "artemis_ent_opt_bestiary" then
		Ent.BestiaryEnabled = not Ent.BestiaryEnabled
		Ent.LegendaryLootEnabled = Ent.BestiaryEnabled
		Ent.SaveSettings()
		Ent.RefreshHubUI()
	elseif returnCode == "artemis_ent_opt_guard" then
		Ent.CombatMuteEnabled = not Ent.CombatMuteEnabled
		Ent.SaveSettings()
		Ent.RefreshHubUI()
	elseif returnCode == "artemis_ent_opt_item" then
		Ent.ItemTriggerEnabled = not Ent.ItemTriggerEnabled
		Ent.SaveSettings()
		Ent.RefreshHubUI()
	end
	Ent.RegisterActionData()
	return true
end

function Ent.OpenContextMenu()
	if not ContextMenu then return end
	ContextMenu.CleanUp()
	Ent.AppendSlotContextMenu({ Standalone = true })
	ContextMenu.ActivateLuaContextMenu(Ent.HandleContextMenuReturnCode)
end

----------------------------------------------------------------
-- 11. Scheduler Ticks (Active-Set FastTick + Lightweight 1s Tick)
----------------------------------------------------------------
function Ent.OnFastTick(dt)
	-- Fast early-exit (0.00ms when no toast animation is active!)
	if Ent.ToastRemain <= 0 then
		return
	end

	local elapsed = tonumber(dt) or 0.05
	Ent.ToastRemain = Ent.ToastRemain - elapsed
	if Ent.ToastRemain <= 0 then
		Ent.ToastRemain = 0
		if DoesWindowNameExist(Ent.ToastBannerName) then
			WindowSetShowing(Ent.ToastBannerName, false)
		end
	elseif Ent.ToastRemain < 0.8 and DoesWindowNameExist(Ent.ToastBannerName) then
		WindowSetAlpha(Ent.ToastBannerName, math.max(0.1, Ent.ToastRemain / 0.8))
	end
end

function Ent.OnOneSecondTick()
	-- 1. Combat Safety Auto-Hide / Restore
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local inCombat = Ent.IsInCombatDanger()
	if Ent.CombatMuteEnabled and DoesWindowNameExist(Ent.WindowName) and now >= (Ent.ManualOpenSafeUntil or 0) then
		if inCombat and WindowGetShowing(Ent.WindowName) then
			Ent.AutoHiddenByWar = true
			WindowSetShowing(Ent.WindowName, false)
			Ent.UpdateControlBarVisual()
		elseif not inCombat and Ent.AutoHiddenByWar then
			Ent.AutoHiddenByWar = false
			WindowSetShowing(Ent.WindowName, true)
			Ent.RefreshHubUI()
			Ent.UpdateControlBarVisual()
		end
	end

	-- 2. Pop queued Toast if safe
	if Ent.ToastRemain <= 0 and #Ent.ToastQueue > 0 and (not Ent.CombatMuteEnabled or not inCombat) then
		Ent.ShowNextToast()
	end

	-- 3. Live update open Hub tabs (Clock / SysInfo / SysMeter only when visible; 0.00ms when closed)
	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) then
		if Ent.ActiveTab == "clock" then
			Ent.RefreshClockTab()
		elseif Ent.ActiveTab == "sysinfo" then
			Ent.RefreshSysInfoTab()
		elseif Ent.ActiveTab == "sysmeter" then
			Ent.RefreshSysMeterTab()
		end
	end
end

function Ent.ApplyTheme()
	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) then
		local win = Ent.WindowName
		local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		for _, t in ipairs(Ent.Tabs) do
			local isSel = (t.id == Ent.ActiveTab)
			local tabLbl = (isEn and t.enLabel) or t.label
			Artemis.UI.SetButtonStyle(win .. "Tab_" .. t.id, isSel and "primary" or "default", tabLbl)
		end
		Ent.RefreshHubUI()
	end
	Ent.UpdateControlBarVisual()
end

----------------------------------------------------------------
-- 12. Module Lifecycle Entry Points
----------------------------------------------------------------
function Ent.Initialize()
	Ent.LoadSettings()
	Ent.RegisterSettingsSchema()
	Ent.RegisterActionData()
	Ent.InstallHooks()

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("EntertainmentFast", "fast", Ent.OnFastTick)
		Artemis.Scheduler.Register("Entertainment1s", "1s", Ent.OnOneSecondTick)
	end

	Ent.UpdateControlBarVisual()
end

function Ent.Shutdown()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("EntertainmentFast")
		Artemis.Scheduler.Unregister("Entertainment1s")
	end
end