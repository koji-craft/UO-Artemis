----------------------------------------------------------------
-- Artemis Entertainment & Adventure Hub Module
-- File: Modules/EntertainmentHub.lua
--
-- Built 100% in Lua via Artemis.UI (Zero XML!).
-- Complete 14-Feature Entertainment & Adventure Suite:
-- 1. ControlBar [★ 遊] Entry + Action ID 5705 (Hotbar Draggable)
--    + Right-Click Quick Context Menu + Real Item Use Trigger (Dice / Tarot / Instruments)
--    + TargetWindow Right-Click Bestiary Integration + Combat Auto-Mute Safety Guard.
-- 2. Tab 1 [◆ リザルト]: Live Combat Combo Counter Banner, Max Single Hit,
--    Near-Death Saves, Session Gold Delta & GP/h, and Overall Adventure Rank (S+..C).
-- 3. Tab 2 [◆ 図鑑/鑑定]:
--    - 24-Monster Britannia Bestiary (Auto-discovery & kill/study rank via Target/Damage/Corpse,
--      UO Miniature TileArt, 1-Click Habitat Map Navigation)
--    - Profile-Copy-Safe Hybrid Storage: 1-Click switch between [共有(引継)] and
--      [キャラID別(独立)] + 2-Step Safe Bestiary Reset button!
--    - Legendary Loot Spotlight FX (Auto-appraises Artifacts/Slayers/High-Prop Equipment
--      with Golden Spotlight Toast + 6-Row Legendary Find History).
-- 4. Tab 3 [★ タロット]: Britannia Gypsy 3-Card Tarot Spread with UO TileArt,
--    Daily Deterministic Reading & Free Shuffle, Lucky Dungeon (1-Click Map Nav) & UO Hue.
-- 5. Tab 4 [♦ カジノ盤]: Real UO Overhead/Chat Dice Roll Auto-Leaderboard +
--    3 Switchable Tavern Games: [♦ HIGH & LOW] / [★ 3リール・スロット] / [■ 秘宝絵合わせ].
-- 6. Tab 5 [■ 名所/実績]: 12 Real-Coordinate Britannia Landmarks & Shrines Stamp Rally
--    (with 1-Click Map Navigation) + 12 Play Achievement Trophies & Gold Toast Banner.
-- 7. Tab 6 [♪ 音楽/相棒]:
--    - Bard's Jukebox & Sound Mixer (Live BGM/SE Volume & 6 Real UO Instrument Jam Pads)
--    - Desktop Companion Familiar HUD ("ArtemisCompanionHUD": Wisp / Mini Dragon / Slime /
--      Unicorn with Bond Level/XP & reactive HP/Poison/Weight/Combo speech bubbles)
--    - Real Pet Personality Overhead Talk (4 selectable personalities for tamed pets).
-- 8. Tab 7 [♥ 撮影/RP]: Zero-Misfire Local/Public RP Emote Pad +
--    Cinematic Screenshot Studio (Letterbox, Location Watermark & Safe HUD Restore).
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.Entertainment = Artemis.Entertainment or {}

local Ent = Artemis.Entertainment

Ent.ACTION_ID           = 5705
Ent.ICON_ID             = 890066
Ent.WindowName          = "ArtemisEntertainmentHub"
Ent.ComboBannerName     = "ArtemisComboBanner"
Ent.ToastBannerName     = "ArtemisAchieveToast"
Ent.PhotoOverlayName    = "ArtemisPhotoOverlay"
Ent.CompanionWindowName = "ArtemisCompanionHUD"

-- Persistent Feature Switches
Ent.ComboFXEnabled       = true
Ent.ToastFXEnabled       = true
Ent.CombatMuteEnabled    = true
Ent.ItemTriggerEnabled   = true
Ent.DiceHookEnabled      = true
Ent.BestiaryEnabled      = true
Ent.LegendaryLootEnabled = true
Ent.CompanionEnabled     = false
Ent.PetTalkEnabled       = true

-- UI & Sub-Mode State
Ent.ActiveTab            = "summary"
Ent.BestiarySubMode      = "monsters" -- "monsters" or "loot"
Ent.BestiaryPage         = 1          -- 1..4 (6 rows per page = 24 monsters)
Ent.BestiarySaveMode     = "shared"   -- "shared" (profile-copy carries over) or "char" (per PlayerId)
Ent.BestiaryResetPending = false
Ent.BestiaryResetExpire  = 0
Ent.CasinoGameMode       = "highlow"  -- "highlow", "slots", "memory"
Ent.StampSubMode         = "stamps"   -- "stamps" or "achievements"
Ent.StampPage            = 1          -- 1 or 2 (6 rows per page = 12 items)
Ent.EmotePublicMode      = false      -- false = Safe Local Overhead, true = Public Say
Ent.PhotoLetterbox       = true
Ent.PhotoWatermark       = true
Ent.PhotoHideHUD         = true
Ent.PhotoActive          = false
Ent.SavedHUDStates       = {}
Ent.AutoHiddenByWar      = false

-- Live Combat & Session Statistics
Ent.COMBO_WINDOW_SEC     = 5.0
Ent.SessionStartSec      = 0
Ent.InitialGold          = nil
Ent.LastGold             = 0
Ent.GoldGained           = 0
Ent.CurrentCombo         = 0
Ent.MaxCombo             = 0
Ent.ComboDamage          = 0
Ent.ComboTimer           = 0
Ent.TotalDamageDealt     = 0
Ent.TotalDamageTaken     = 0
Ent.MaxSingleHit         = 0
Ent.NearDeathArmed       = false
Ent.NearDeathSaves       = 0

-- Toast Notification Queue (Pooled single banner)
Ent.ToastQueue           = {}
Ent.ToastRemain          = 0
Ent.ToastTotal           = 4.2

-- Chat Log Incremental Cursor for Real UO Dice Roll Detection
Ent.LastChatCount        = -1
Ent.DiceEntries          = {}
Ent.MAX_DICE_ENTRIES     = 12

-- Tavern Casino State (High & Low + 3-Reel Slots + Memory Match)
Ent.TavernChips          = 1000
Ent.TavernBet            = 100
Ent.TavernBaseRoll       = 7
Ent.TavernDie1           = 3
Ent.TavernDie2           = 4
Ent.TavernStreak         = 0
Ent.TavernBestStreak     = 0
Ent.TavernLastMsg        = "親の出目に対して [HIGH (8以上)] [SEVEN (7)] [LOW (6以下)] を予想！"

-- 3-Reel Slot Machine State
Ent.SlotReelIdx          = { 1, 2, 3 }
Ent.SlotSpinTimer        = 0
Ent.SlotSpinStep         = 0
Ent.SlotLastMsg          = "リールを回して同じ絵柄を揃えよう！ドラゴン3揃いで15倍JACKPOT！"

-- Relic Memory Match State (8 cards = 4 pairs)
Ent.MemoryCards          = {}
Ent.MemoryFirstPick      = nil
Ent.MemorySecondPick     = nil
Ent.MemoryHideTimer      = 0
Ent.MemoryMoves          = 0
Ent.MemoryMatches        = 0
Ent.MemoryLastMsg        = "伏せられた8枚の秘宝カードをめくって4ペアを揃えよう！"

-- Tarot State
Ent.TarotDrawn           = false
Ent.TarotCards           = {}
Ent.TarotSummary         = nil

-- Stamps, Achievements, Bestiary & Legendary Loot Tables
Ent.UnlockedStamps       = {}
Ent.UnlockedAchieves     = {}
Ent.BestiaryState        = {} -- [idx 1..24] = 0 (unseen), 1 (discovered), 2 (studied/damaged), 3 (mastered/slain)
Ent.BestiaryDamageAcc    = {} -- [idx 1..24] = session damage dealt
Ent.LastObservedTargetId = 0
Ent.SeenLegendaryItems   = {}
Ent.LegendaryHistory     = {}
Ent.MAX_LEGEND_HISTORY   = 12

-- Companion Familiar & Real Pet Talk State
Ent.CompanionSkinIdx     = 1  -- 1=Wisp, 2=Dragon, 3=Slime, 4=Unicorn
Ent.CompanionBondXP      = 0
Ent.CompanionLastLine    = "★ こんにちはご主人！今日も良き冒険を！"
Ent.CompanionAlertCol    = nil
Ent.CompanionLastWarnSec = 0
Ent.PetPersonality       = 1  -- 1=忠犬系, 2=ツンデレ系, 3=歴戦の相棒系, 4=癒やし系
Ent.PetLastTalkSec       = 0
Ent.BardPlayCount        = 0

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

local function FormatInt(n)
	local num = math.floor((tonumber(n) or 0) + 0.5)
	local neg = (num < 0)
	if neg then num = -num end
	local str = tostring(num)
	local k
	while true do
		str, k = string.gsub(str, "^(%d+)(%d%d%d)", "%1,%2")
		if k == 0 then break end
	end
	return neg and ("-" .. str) or str
end

local function FormatDuration(sec)
	local total = math.max(0, math.floor(tonumber(sec) or 0))
	local h = math.floor(total / 3600)
	local m = math.floor((total % 3600) / 60)
	local s = total % 60
	return string.format("%02d:%02d:%02d", h, m, s)
end

----------------------------------------------------------------
-- 1. Static Master Catalogs
----------------------------------------------------------------
Ent.Tabs = {
	{ id = "summary",  label = "◆ リザルト" },
	{ id = "bestiary", label = "◆ 図鑑/鑑定" },
	{ id = "tarot",    label = "★ タロット" },
	{ id = "dice",     label = "♦ カジノ盤" },
	{ id = "stamps",   label = "■ 名所/実績" },
	{ id = "bards",    label = "♪ 音楽/相棒" },
	{ id = "emote",    label = "♥ 撮影/RP"   },
}

-- 24 Iconic Britannia Monsters (Specific names placed before generic names for accurate matching)
Ent.BestiaryCatalog = {
	{ id = "ancient_wyrm", name = "古代竜 (Ancient Wyrm)",         tile = 8406, hue = 1154, spot = { name = "ダスタード最深部", x = 1176, y = 2637, facet = 1 }, lore = "最強クラスのブレスと魔法を操る古の巨竜。最高峰の戦利品を秘める", keys = { "ancient wyrm", "古代竜", "エンシェントワーム", "shadow wyrm", "white wyrm" } },
	{ id = "dragon",       name = "ドラゴン (Dragon / Drake)",     tile = 8406, hue = 0,    spot = { name = "ダスタード入口",   x = 1176, y = 2637, facet = 1 }, lore = "ブリタニアを象徴する竜族。火炎ブレスと高い物理攻撃力を持つ",   keys = { "dragon", "drake", "ドラゴン", "ドレイク", "wyvern" } },
	{ id = "balron",       name = "バルロン (Balron)",             tile = 8403, hue = 1175, spot = { name = "ヒスロス最深部",   x = 4721, y = 3824, facet = 1 }, lore = "深淵を統べる上位悪魔。大剣の一撃と高位の黒魔法は脅威そのもの",   keys = { "balron", "バルロン" } },
	{ id = "daemon",       name = "デーモン (Daemon)",             tile = 8403, hue = 33,   spot = { name = "ヒスロス入口",     x = 4721, y = 3824, facet = 1 }, lore = "異界より召喚されし悪魔。悪魔特効の武器や呪文が有効",             keys = { "daemon", "demon", "デーモン", "悪魔", "succubus" } },
	{ id = "lich_lord",    name = "リッチロード (Lich Lord)",       tile = 8429, hue = 1266, spot = { name = "ディシート深部",   x = 4111, y = 434,  facet = 1 }, lore = "死霊魔術の極致に達した上位不死王。銀・アンデッド特効が有効",     keys = { "lich lord", "リッチロード", "ancient lich", "古代リッチ" } },
	{ id = "lich",         name = "リッチ (Lich)",                 tile = 8429, hue = 0,    spot = { name = "ディシート入口",   x = 4111, y = 434,  facet = 1 }, lore = "高位の魔道士がアンデッドと化した姿。多彩な攻撃呪文と秘薬を持つ", keys = { "lich", "リッチ", "skeletal mage" } },
	{ id = "titan",        name = "タイタン (Titan / Cyclops)",     tile = 8435, hue = 0,    spot = { name = "デスパイス深部",   x = 1298, y = 1082, facet = 1 }, lore = "巨体と魔力を兼ね備えた巨人族。魔法と豪腕の双方に警戒せよ",       keys = { "titan", "cyclops", "タイタン", "サイクロプス" } },
	{ id = "blood_elem",   name = "血エレメンタル (Blood Elem)",   tile = 8419, hue = 33,   spot = { name = "シェイム最深部",   x = 511,  y = 1565, facet = 1 }, lore = "濃密な魔力の血塊から生まれた上位精霊。シェイム深層の強敵",       keys = { "blood elemental", "血エレ", "ブラッドエレメンタル", "poison elemental", "毒エレ" } },
	{ id = "earth_elem",   name = "エレメンタル (Elemental)",      tile = 8419, hue = 0,    spot = { name = "シェイム入口",     x = 511,  y = 1565, facet = 1 }, lore = "大地・火・水・風の四大精霊。鉱石や宝石・秘薬を宿す自然の化身",   keys = { "elemental", "エレメンタル", "土エレ", "火エレ", "水エレ", "風エレ", "dull copper", "valorite" } },
	{ id = "elder_gazer",  name = "エルダーゲイザー (Elder Gazer)", tile = 8423, hue = 1152, spot = { name = "コブトス深部",     x = 2498, y = 921,  facet = 1 }, lore = "無数の魔眼から高位呪文を連射する古の凝視者",                     keys = { "elder gazer", "エルダーゲイザー" } },
	{ id = "gazer",        name = "ゲイザー (Gazer)",              tile = 8423, hue = 0,    spot = { name = "コブトス中層",     x = 2498, y = 921,  facet = 1 }, lore = "空中に浮かぶ邪眼の魔物。麻痺や攻撃魔法を放つため接近戦が吉",     keys = { "gazer", "ゲイザー", "ガザー" } },
	{ id = "ogre_lord",    name = "オーガロード (Ogre Lord)",       tile = 8415, hue = 1161, spot = { name = "デスパイス下層",   x = 1298, y = 1082, facet = 1 }, lore = "巨大な棍棒を振るうオーガ族の統率者。一撃の重さは侮れない",       keys = { "ogre lord", "オーガロード", "arctic ogre lord" } },
	{ id = "ogre_ettin",   name = "オーガ / エティン (Ogre/Ettin)", tile = 8408, hue = 0,    spot = { name = "デスパイス上層",   x = 1298, y = 1082, facet = 1 }, lore = "駆け出しから熟練まで多くの冒険者が剣を交える亜人巨漢族",         keys = { "ogre", "ettin", "オーガ", "エティン" } },
	{ id = "troll",        name = "トロール (Troll)",              tile = 8427, hue = 0,    spot = { name = "デスパイス中層",   x = 1298, y = 1082, facet = 1 }, lore = "森や洞窟に潜む再生力高き亜人。斧や棍棒を振るって襲いかかる",     keys = { "troll", "トロール", "frost troll" } },
	{ id = "gargoyle",     name = "ガーゴイル (Gargoyle)",         tile = 8410, hue = 0,    spot = { name = "ヒスロス上層",     x = 4721, y = 3824, facet = 1 }, lore = "翼を持つ魔族の戦士。つるはし等の希少な道具を落とすこともある",   keys = { "gargoyle", "ガーゴイル", "stone gargoyle", "fire gargoyle" } },
	{ id = "harpy",        name = "ハーピー (Harpy)",              tile = 8412, hue = 0,    spot = { name = "コブトス表層",     x = 2498, y = 921,  facet = 1 }, lore = "矢羽根の材料となる羽根を落とす怪鳥。群れでの急襲に注意",         keys = { "harpy", "ハーピー", "stone harpy" } },
	{ id = "lizardman",    name = "リザードマン (Lizardman)",       tile = 8414, hue = 0,    spot = { name = "ロング入口",       x = 2043, y = 238,  facet = 1 }, lore = "槍と盾を操る爬虫類人。皮革集めや武芸の鍛錬相手として有名",       keys = { "lizardman", "リザードマン" } },
	{ id = "orc",          name = "オーク族 (Orc / Orcish Mage)",  tile = 8416, hue = 0,    spot = { name = "コブトス周辺砦",   x = 2498, y = 921,  facet = 1 }, lore = "砦を築き集団で行動する蛮族。オークメイジやブルートに要注意",     keys = { "orc", "オーク", "orcish" } },
	{ id = "skeleton",     name = "スケルトン (Skeleton / Knight)", tile = 8422, hue = 0,    spot = { name = "ディシート表層",   x = 4111, y = 434,  facet = 1 }, lore = "墓場や迷宮を彷徨う骸骨兵。ボーンアーマーや骨素材をドロップ",     keys = { "skeleton", "skeletal", "スケルトン", "ボーンナイト", "bone knight", "bone magi" } },
	{ id = "zombie",       name = "ゾンビ / マミー (Zombie/Mummy)", tile = 8428, hue = 0,    spot = { name = "ディシート中層",   x = 4111, y = 434,  facet = 1 }, lore = "怨念によって蘇った死体と古代のミイラ。炎や銀武器に弱い",         keys = { "zombie", "mummy", "ゾンビ", "マミー", "ghoul", "グール", "rotting corpse", "spectre", "wraith", "shade" } },
	{ id = "kraken",       name = "クラーケン / 海獣 (Kraken)",    tile = 9678, hue = 1154, spot = { name = "シェイム水脈",     x = 511,  y = 1565, facet = 1 }, lore = "大洋と深底湖を支配する巨大触手怪獣。釣り人や航海者の宿敵",       keys = { "kraken", "クラーケン", "sea serpent", "シーサーペント", "leviathan", "water elemental" } },
	{ id = "terathan",     name = "テラサン / オフィディアン",     tile = 9620, hue = 0,    spot = { name = "イルシェナー武勇", x = 528,  y = 216,  facet = 2 }, lore = "終わりなき抗争を続ける蜘蛛人と蛇人の二大勢力",                   keys = { "terathan", "ophidian", "テラサン", "オフィディアン" } },
	{ id = "tokuno_elite", name = "徳之諸島・妖魔 (Hiryu / Oni)",  tile = 9743, hue = 1161, spot = { name = "ファンダンサー道場", x = 977,  y = 342,  facet = 4 }, lore = "東方の島々に棲まう飛竜・鬼・ヨモツ戦士・クーシーなどの神秘生物", keys = { "hiryu", "oni", "yomotsu", "ronin", "cu sidhe", "ヒリュウ", "飛竜", "鬼", "クーシー", "浪人", "kitsune", "kappa" } },
	{ id = "wisp_fey",     name = "ウィスプ / 妖精族 (Wisp / Fey)", tile = 8448, hue = 1153, spot = { name = "霊性の神殿周辺",   x = 1600, y = 2490, facet = 1 }, lore = "高次の知性を持つ光の球体と妖精族。カルマと霊性に深く関わる",     keys = { "wisp", "pixie", "unicorn", "kirin", "ki-rin", "ウィスプ", "ピクシー", "ユニコーン", "キリン" } },
}

-- 3-Reel Slot Machine Symbols
Ent.SlotSymbols = {
	{ id = "dragon", name = "★ 黄金竜",   tile = 8406, hue = 1266, mult3 = 15, mult2 = 3 },
	{ id = "crown",  name = "★ 財宝山",   tile = 3823, hue = 0,    mult3 = 8,  mult2 = 2 },
	{ id = "pearl",  name = "◆ 蒼黒真珠", tile = 3962, hue = 1154, mult3 = 6,  mult2 = 2 },
	{ id = "rune",   name = "◆ 神秘ルーン", tile = 7956, hue = 1152, mult3 = 5,  mult2 = 2 },
	{ id = "tarot",  name = "♦ 運命札",   tile = 4779, hue = 0,    mult3 = 4,  mult2 = 2 },
	{ id = "dice",   name = "♦ 勝負賽",   tile = 4007, hue = 0,    mult3 = 3,  mult2 = 2 },
}

-- Memory Match Relic Pairs (4 Pairs = 8 Cards)
Ent.MemoryRelicPool = {
	{ pairId = 1, name = "黄金コイン", tile = 3823, hue = 0    },
	{ pairId = 2, name = "運命タロット", tile = 4779, hue = 1266 },
	{ pairId = 3, name = "神秘ルーン", tile = 7956, hue = 1152 },
	{ pairId = 4, name = "竜の秘宝像", tile = 8406, hue = 1154 },
}

-- Bard Instruments Catalog
Ent.BardInstruments = {
	{ id = "lute",       name = "♪ リュート",     types = { 3763, 3764 }, tile = 3763, lyric = "♪ 軽やかで温かみのあるリュートの弦音が響き渡った ♪" },
	{ id = "harp",       name = "♪ ハープ",       types = { 3762 },       tile = 3762, lyric = "♪ 清らかな竪琴のアルペジオが風に乗って流れた ♪" },
	{ id = "lapharp",    name = "♪ ラップハープ", types = { 3761 },       tile = 3761, lyric = "♪ 優美な小型ハープの調べが周囲を包み込んだ ♪" },
	{ id = "drum",       name = "♪ ドラム",       types = { 3740 },       tile = 3740, lyric = "♪ 勇壮な戦太鼓のリズムが冒険者の鼓動を高鳴らせた！ ♪" },
	{ id = "tambourine", name = "♪ タンバリン",   types = { 3741, 3742 }, tile = 3741, lyric = "♪ 陽気なタンバリンの鈴音が酒場の空気を明るく彩った！ ♪" },
	{ id = "flute",      name = "♪ 竹笛・フルート", types = { 10245 },    tile = 10245, lyric = "♪ 澄み切った笛の音がブリタニアの空へ吸い込まれていった ♪" },
}

-- Desktop Companion Familiar Skins
Ent.CompanionSkins = {
	{ idx = 1, name = "ウィスプ",   fullName = "導きのウィスプ",   tile = 8448, hue = 1153, greet = "★ ピピッ…マナの波長が良好です、ご主人！" },
	{ idx = 2, name = "チビ竜",     fullName = "紅蓮のチビ竜",     tile = 8406, hue = 33,   greet = "★ キュルル！お宝の匂いがする方向へ飛ぼう！" },
	{ idx = 3, name = "スライム",   fullName = "癒やしスライム",   tile = 8424, hue = 68,   greet = "♪ ぷるぷるっ！今日も無理せず楽しく狩りしようね！" },
	{ idx = 4, name = "ユニコーン", fullName = "聖なるユニコーン", tile = 8478, hue = 1154, greet = "◆ 聖なる加護があなたの旅路とともにありますように。" },
}

-- Real Tamed Pet Personalities
Ent.PetPersonalities = {
	{
		idx   = 1,
		name  = "① 忠犬系",
		hue   = 68,
		lines = {
			combat  = "*「ご主人様！背中はお任せください、一歩も引きません！」*",
			victory = "*「やりましたねご主人様！次の獲物も追いかけましょう！」*",
			lowhp   = "*「くっ…まだ戦えますが、少し包帯をいただけると嬉しいです…！」*",
			idle    = "*「しっぽを振りながら、嬉しそうにご主人の顔を覗き込んでいる♪」*",
		},
	},
	{
		idx   = 2,
		name  = "② ツンデレ系",
		hue   = 1161,
		lines = {
			combat  = "*「べ、別にあんたを守るために前に出てるんじゃないからね！」*",
			victory = "*「ふん、あたしにかかればこんな敵は朝飯前よ！」*",
			lowhp   = "*「ちょ、ちょっと！回復が遅いんじゃないの！？痛いんだから！」*",
			idle    = "*「そっぽを向きつつも、ご主人から離れないよう歩調を合わせている…」*",
		},
	},
	{
		idx   = 3,
		name  = "③ 歴戦の相棒",
		hue   = 1154,
		lines = {
			combat  = "*「いい太刀筋だ相棒！そのまま一気に押し切るぞ！」*",
			victory = "*「ふっ、悪くない連携だったな。戦利品を確かめようぜ。」*",
			lowhp   = "*「少し深手を負ったか…相棒、立て直しの合図を頼む。」*",
			idle    = "*「静かに周囲の気配を警戒し、歴戦の貫禄を漂わせている。」*",
		},
	},
	{
		idx   = 4,
		name  = "④ 癒やし系",
		hue   = 1266,
		lines = {
			combat  = "*「きゅるるんっ！わるいモンスターはぽかぽかするよ〜！」*",
			victory = "*「わーい勝ったよ♪ ご褒美のお肉かリンゴちょうだい♪」*",
			lowhp   = "*「うぅ〜いたいよぉ…なでなで＆回復してほしいな…」*",
			idle    = "*「ご主人の足元でうとうとと気持ちよさそうに居眠りしている♪」*",
		},
	},
}

Ent.TarotDeck = {
	{ id = 1,  name = "I. 謙譲 (Humility)",       tile = 4779, up = "初心に返ることで思わぬ幸運が舞い込む暗示",       rev = "慢心に注意。足元の装備耐久と秘薬を確認吉" },
	{ id = 2,  name = "II. 誠実 (Honesty)",       tile = 4773, up = "魔法と知性が冴え渡る日。新戦術の試行に最適",     rev = "鑑定ミスや掘り出し物の見落としに気をつけて" },
	{ id = 3,  name = "III. 慈悲 (Compassion)",   tile = 4774, up = "仲間や愛馬との絆が最大の武器になる吉兆",         rev = "回復タイミングは早めを意識すると安定します" },
	{ id = 4,  name = "IV. 武勇 (Valor)",         tile = 4776, up = "強敵との真っ向勝負に勝機あり！大物狙いの好機",   rev = "深追いは禁物。退き際を見極めれば無傷で凱旋" },
	{ id = 5,  name = "V. 正義 (Justice)",        tile = 4779, up = "努力が正統な戦利品として報われる黄金の導き",     rev = "偏った狩場より普段行かない場所にお宝の気配" },
	{ id = 6,  name = "VI. 犠牲 (Sacrifice)",     tile = 4773, up = "先行投資や装備新調が大きなリターンを生む日",     rev = "無理な連戦は避け、こまめな銀行帰還が吉" },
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

Ent.Landmarks = {
	{ id = "brit_bank",   name = "ブリテイン第一銀行前",       x = 1434, y = 1699, facet = 1, anyMainFacet = true, radius = 24, desc = "冒険者たちが集うブリタニア経済の中心地" },
	{ id = "bucs_tavern", name = "バッカニアーズ・デン酒場",   x = 2706, y = 2163, facet = 1, anyMainFacet = true, radius = 28, desc = "海賊と勝負師が集う無法島の酒場街" },
	{ id = "sh_humility", name = "謙譲の神殿 (Humility)",      x = 4273, y = 3697, facet = 1, anyMainFacet = true, radius = 24, desc = "黒き岩島に佇む八徳・謙譲の聖地" },
	{ id = "sh_honesty",  name = "誠実の神殿 (Honesty)",       x = 4209, y = 564,  facet = 1, anyMainFacet = true, radius = 24, desc = "氷島ダガーアイランドの誠実の聖地" },
	{ id = "sh_compass",  name = "慈悲の神殿 (Compassion)",    x = 1858, y = 875,  facet = 1, anyMainFacet = true, radius = 24, desc = "ブリテイン北東砂漠に建つ慈悲の聖地" },
	{ id = "sh_valor",    name = "武勇の神殿 (Valor)",         x = 2492, y = 3931, facet = 1, anyMainFacet = true, radius = 24, desc = "南海の孤島に聳える武勇の聖地" },
	{ id = "sh_justice",  name = "正義の神殿 (Justice)",       x = 1301, y = 634,  facet = 1, anyMainFacet = true, radius = 24, desc = "ユーの深き森のほとりに眠る正義の聖地" },
	{ id = "sh_sacrif",   name = "犠牲の神殿 (Sacrifice)",     x = 3355, y = 290,  facet = 1, anyMainFacet = true, radius = 24, desc = "ベスパー北方の湖畔に輝く犠牲の聖地" },
	{ id = "sh_honor",    name = "名誉の神殿 (Honor)",         x = 1727, y = 3528, facet = 1, anyMainFacet = true, radius = 24, desc = "トリンシック西方の密林にある名誉の聖地" },
	{ id = "sh_spirit",   name = "霊性の神殿 (Spirituality)",  x = 1600, y = 2490, facet = 1, anyMainFacet = true, radius = 24, desc = "ブリテイン南の湖に囲まれた霊性の聖地" },
	{ id = "luna_city",   name = "聖騎士の都ルナ中央広場",     x = 989,  y = 519,  facet = 3, anyMainFacet = false, radius = 28, desc = "マラス大陸の交易と騎士道の城塞都市" },
	{ id = "zento_bank",  name = "徳之諸島・禅都銀行前",       x = 735,  y = 1255, facet = 4, anyMainFacet = false, radius = 26, desc = "桜舞う東方諸島の中心都市・禅都" },
}

Ent.Achievements = {
	{ id = "combo_5",     name = "初陣の連撃",     desc = "戦闘で 5 HIT コンボを達成する" },
	{ id = "combo_15",    name = "怒涛の連撃王",   desc = "戦闘で 15 HIT コンボを達成する" },
	{ id = "heavy_80",    name = "剛腕の一撃",     desc = "単発 80 ダメージ以上を叩き出す" },
	{ id = "phoenix",     name = "不死鳥の生還",   desc = "HP 15% 以下の危機から HP 80% 以上へ生還" },
	{ id = "gold_10k",    name = "黄金の探求者",   desc = "1セッションで +10,000 GP 以上を獲得" },
	{ id = "gold_100k",   name = "大富豪の凱旋",   desc = "1セッションで +100,000 GP 以上を獲得" },
	{ id = "tarot_1",     name = "運命の旅人",     desc = "ジプシーのタロット占いを実行する" },
	{ id = "casino_3",    name = "酒場の勝負師",   desc = "カジノミニゲームで勝利・ペア達成する" },
	{ id = "stamp_3",     name = "旅する巡礼者",   desc = "ブリタニア名所スタンプを 3箇所 集める" },
	{ id = "bestiary_5",  name = "博物学者の眼",   desc = "モンスター図鑑に 5種 以上を登録する" },
	{ id = "loot_legend", name = "伝説の鑑定士",   desc = "神引き戦利品または吟遊詩人演奏を達成する" },
	{ id = "photo_1",     name = "記憶の記録者",   desc = "シネマティック・フォトまたはAFKを起動する" },
}

Ent.Emotes = {
	{ label = "★ 乾杯！",       hue = 68,   msg = "*高々とジョッキを掲げて乾杯した！*" },
	{ label = "★ 拍手喝采",     hue = 1152, msg = "*惜しみない拍手を送った！*" },
	{ label = "◆ 優雅な一礼",   hue = 1153, msg = "*胸に手を当てて優雅に一礼した。*" },
	{ label = "▲ 勝利の歓声",   hue = 1266, msg = "*武器を高く掲げて勝利の鬨を上げた！*" },
	{ label = "♥ 心からの感謝", hue = 68,   msg = "*深々と頭を下げて感謝を伝えた！*" },
	{ label = "♦ 1d100勝負",    hue = 1161, isRoll100 = true },
	{ label = "○ 静かな瞑想",   hue = 1154, msg = "*静かに目を閉じ、マナの流れに意識を集中させた…*" },
	{ label = "♪ 旅路の祝福",   hue = 1266, msg = "*良き戦利品と安全な旅路に祝福を祈った！*" },
}

----------------------------------------------------------------
-- 2. Settings & Profile-Copy-Safe Bestiary Persistence
----------------------------------------------------------------
function Ent.IsInCombatDanger()
	local ps = WindowData and WindowData.PlayerStatus
	if ps and ps.InWarMode == true then
		return true
	end
	if Interface and Interface.IsFighting and (tonumber(Interface.TimeSinceLogin) or 0) < (tonumber(Interface.IsFightingLastTime) or 0) then
		return true
	end
	return false
end

function Ent.GetBestiaryStorageKey()
	if Ent.BestiarySaveMode == "char" then
		local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if pid > 0 then
			return "Artemis_Bestiary_C_" .. tostring(pid)
		end
	end
	return "Artemis_Bestiary_Shared"
end

function Ent.LoadBestiaryData()
	Ent.BestiaryState = {}
	local n = #Ent.BestiaryCatalog
	local key = Ent.GetBestiaryStorageKey()
	local packed = (Interface and Interface.LoadString and Interface.LoadString(key, "")) or ""
	for i = 1, n do
		local ch = string.sub(packed, i, i)
		local v = tonumber(ch) or 0
		if v < 0 or v > 3 then v = 0 end
		Ent.BestiaryState[i] = v
	end
end

function Ent.SaveBestiaryData()
	if not Interface or not Interface.SaveString then return end
	local chars = {}
	for i = 1, #Ent.BestiaryCatalog do
		local v = math.max(0, math.min(3, math.floor(tonumber(Ent.BestiaryState[i]) or 0)))
		chars[i] = tostring(v)
	end
	local key = Ent.GetBestiaryStorageKey()
	Interface.SaveString(key, table.concat(chars, ""))
end

function Ent.ResetActiveBestiaryData()
	for i = 1, #Ent.BestiaryCatalog do
		Ent.BestiaryState[i] = 0
		Ent.BestiaryDamageAcc[i] = 0
	end
	Ent.SaveBestiaryData()
	if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
		WindowUtils.ChatPrint(
			W("[Artemis モンスター図鑑] 現在のモード（" .. (Ent.BestiarySaveMode == "char" and "キャラID別独立" or "全キャラ共有") .. "）の図鑑記録を初期化しました。"),
			SystemData.ChatLogFilters.SYSTEM
		)
	end
	Ent.RefreshBestiaryTab()
end

function Ent.CountBestiaryDiscovered()
	local cnt = 0
	local mastered = 0
	for i = 1, #Ent.BestiaryCatalog do
		local lv = tonumber(Ent.BestiaryState[i]) or 0
		if lv >= 1 then cnt = cnt + 1 end
		if lv >= 3 then mastered = mastered + 1 end
	end
	return cnt, mastered
end

function Ent.LoadSettings()
	if not Interface then return end
	if Interface.LoadBoolean then
		Ent.ComboFXEnabled       = Interface.LoadBoolean("Artemis_Opt_Entertainment_ComboFX", true)
		Ent.ToastFXEnabled       = Interface.LoadBoolean("Artemis_Opt_Entertainment_ToastFX", true)
		Ent.CombatMuteEnabled    = Interface.LoadBoolean("Artemis_Opt_Entertainment_CombatMute", true)
		Ent.ItemTriggerEnabled   = Interface.LoadBoolean("Artemis_Opt_Entertainment_ItemTrigger", true)
		Ent.DiceHookEnabled      = Interface.LoadBoolean("Artemis_Opt_Entertainment_DiceHook", true)
		Ent.BestiaryEnabled      = Interface.LoadBoolean("Artemis_Opt_Entertainment_Bestiary", true)
		Ent.LegendaryLootEnabled = Interface.LoadBoolean("Artemis_Opt_Entertainment_LegendLoot", true)
		Ent.CompanionEnabled     = Interface.LoadBoolean("Artemis_Opt_Entertainment_Companion", false)
		Ent.PetTalkEnabled       = Interface.LoadBoolean("Artemis_Opt_Entertainment_PetTalk", true)
		Ent.PhotoLetterbox       = Interface.LoadBoolean("Artemis_Ent_PhotoLetterbox", true)
		Ent.PhotoWatermark       = Interface.LoadBoolean("Artemis_Ent_PhotoWatermark", true)
		Ent.PhotoHideHUD         = Interface.LoadBoolean("Artemis_Ent_PhotoHideHUD", true)
	end
	if Interface.LoadString then
		local bMode = Interface.LoadString("Artemis_Ent_BestiarySaveMode", "shared")
		Ent.BestiarySaveMode = (bMode == "char") and "char" or "shared"
	end
	if Interface.LoadNumber then
		Ent.TavernChips      = math.max(0, tonumber(Interface.LoadNumber("Artemis_Ent_TavernChips", 1000)) or 1000)
		Ent.TavernBestStreak = math.max(0, tonumber(Interface.LoadNumber("Artemis_Ent_TavernBestStreak", 0)) or 0)
		Ent.CompanionSkinIdx = math.max(1, math.min(4, math.floor(tonumber(Interface.LoadNumber("Artemis_Ent_CompanionSkin", 1)) or 1)))
		Ent.CompanionBondXP  = math.max(0, math.floor(tonumber(Interface.LoadNumber("Artemis_Ent_CompanionXP", 0)) or 0))
		Ent.PetPersonality   = math.max(1, math.min(4, math.floor(tonumber(Interface.LoadNumber("Artemis_Ent_PetPersonality", 1)) or 1)))
	end

	for _, lm in ipairs(Ent.Landmarks) do
		Ent.UnlockedStamps[lm.id] = (Interface.LoadBoolean and Interface.LoadBoolean("Artemis_Stamp_" .. lm.id, false)) == true
	end
	for _, ac in ipairs(Ent.Achievements) do
		Ent.UnlockedAchieves[ac.id] = (Interface.LoadBoolean and Interface.LoadBoolean("Artemis_Ach_" .. ac.id, false)) == true
	end

	Ent.LoadBestiaryData()
end

function Ent.SaveSettings()
	if not Interface then return end
	if Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_Opt_Entertainment_ComboFX", Ent.ComboFXEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_ToastFX", Ent.ToastFXEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_CombatMute", Ent.CombatMuteEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_ItemTrigger", Ent.ItemTriggerEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_DiceHook", Ent.DiceHookEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_Bestiary", Ent.BestiaryEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_LegendLoot", Ent.LegendaryLootEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_Companion", Ent.CompanionEnabled == true)
		Interface.SaveBoolean("Artemis_Opt_Entertainment_PetTalk", Ent.PetTalkEnabled == true)
		Interface.SaveBoolean("Artemis_Ent_PhotoLetterbox", Ent.PhotoLetterbox == true)
		Interface.SaveBoolean("Artemis_Ent_PhotoWatermark", Ent.PhotoWatermark == true)
		Interface.SaveBoolean("Artemis_Ent_PhotoHideHUD", Ent.PhotoHideHUD == true)
	end
	if Interface.SaveString then
		Interface.SaveString("Artemis_Ent_BestiarySaveMode", Ent.BestiarySaveMode or "shared")
	end
	if Interface.SaveNumber then
		Interface.SaveNumber("Artemis_Ent_TavernChips", math.floor(Ent.TavernChips or 1000))
		Interface.SaveNumber("Artemis_Ent_TavernBestStreak", math.floor(Ent.TavernBestStreak or 0))
		Interface.SaveNumber("Artemis_Ent_CompanionSkin", math.floor(Ent.CompanionSkinIdx or 1))
		Interface.SaveNumber("Artemis_Ent_CompanionXP", math.floor(Ent.CompanionBondXP or 0))
		Interface.SaveNumber("Artemis_Ent_PetPersonality", math.floor(Ent.PetPersonality or 1))
	end
	Ent.UpdateCompanionVisibility()
	Ent.UpdateControlBarVisual()
end

function Ent.RegisterSettingsSchema()
	if not Artemis.Settings or not Artemis.Settings.RegisterModule then
		return
	end
	Artemis.Settings.RegisterModule("Entertainment", {
		title = "エンタメ / 遊び",
		order = 7,
	}, {
		{
			key      = "ComboFX",
			label    = "① 戦闘コンボ＆ダメージランク演出",
			desc     = "連続ヒット時に画面脇へコンボ数・累計ダメージ・ランク評価バナーを表示します。",
			type     = "boolean",
			default  = true,
			onChange = function(v)
				Ent.ComboFXEnabled = (v == true)
				if not Ent.ComboFXEnabled and DoesWindowNameExist(Ent.ComboBannerName) then
					WindowSetShowing(Ent.ComboBannerName, false)
				end
				Ent.RefreshHubUI()
			end,
		},
		{
			key      = "ToastFX",
			label    = "② 実績・スタンプ・図鑑発見ポップアップ",
			desc     = "名所到達・実績解除・新モンスター発見・神引き戦利品鑑定時に黄金トーストを表示します。",
			type     = "boolean",
			default  = true,
			onChange = function(v)
				Ent.ToastFXEnabled = (v == true)
				Ent.RefreshHubUI()
			end,
		},
		{
			key      = "CombatMute",
			label    = "③ 戦時・戦闘中の自動退避＆通知保護",
			desc     = "Warモード突入時や戦闘中はハブ画面を自動で一時退避し、非戦闘通知を戦闘後まで保留します。",
			type     = "boolean",
			default  = true,
			onChange = function(v)
				Ent.CombatMuteEnabled = (v == true)
				Ent.RefreshHubUI()
			end,
		},
		{
			key      = "Bestiary",
			label    = "④ モンスター図鑑＆神引き戦利品鑑定",
			desc     = "ターゲットしたモンスターの図鑑自動登録と、高強度マジック品・AFの神引きスポットライト鑑定を有効化します。",
			type     = "boolean",
			default  = true,
			onChange = function(v)
				Ent.BestiaryEnabled = (v == true)
				Ent.LegendaryLootEnabled = (v == true)
				Ent.RefreshHubUI()
			end,
		},
		{
			key      = "Companion",
			label    = "⑤ デスクトップ相棒マスコット常駐",
			desc     = "画面上にウィスプやチビ竜などの相棒マスコットを表示し、HP低下・毒・重量超過を吹き出しで知らせます。",
			type     = "boolean",
			default  = false,
			onChange = function(v)
				Ent.CompanionEnabled = (v == true)
				Ent.UpdateCompanionVisibility()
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
-- 4. Achievement & Landmark Stamp Unlock Engine + Toast Banner
----------------------------------------------------------------
function Ent.CountUnlockedStamps()
	local cnt = 0
	for _, lm in ipairs(Ent.Landmarks) do
		if Ent.UnlockedStamps[lm.id] then cnt = cnt + 1 end
	end
	return cnt
end

function Ent.CountUnlockedAchievements()
	local cnt = 0
	for _, ac in ipairs(Ent.Achievements) do
		if Ent.UnlockedAchieves[ac.id] then cnt = cnt + 1 end
	end
	return cnt
end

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
	if Ent.PhotoActive then return end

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

function Ent.UnlockAchievement(achId)
	if not achId or Ent.UnlockedAchieves[achId] then
		return false
	end
	local found = nil
	for _, ac in ipairs(Ent.Achievements) do
		if ac.id == achId then
			found = ac
			break
		end
	end
	if not found then return false end

	Ent.UnlockedAchieves[achId] = true
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_Ach_" .. achId, true)
	end

	Ent.AddCompanionXP(15, "★ 実績解除おめでとうございます！ [" .. found.name .. "]")
	Ent.PushToast("★ プレイ実績解除！ [" .. found.name .. "]", found.desc, 4644, 1266, "stamps")
	if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
		WindowUtils.ChatPrint(
			W("[Artemis 実績解除] ★ " .. found.name .. " — " .. found.desc),
			SystemData.ChatLogFilters.SYSTEM
		)
	end
	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) then
		Ent.RefreshHubUI()
	end
	return true
end

function Ent.UnlockLandmarkStamp(lm)
	if not lm or Ent.UnlockedStamps[lm.id] then
		return false
	end
	Ent.UnlockedStamps[lm.id] = true
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_Stamp_" .. lm.id, true)
	end

	Ent.AddCompanionXP(20, "■ 名所 [" .. lm.name .. "] に到着しましたね♪")
	Ent.PushToast("■ ブリタニア名所踏破！ [" .. lm.name .. "]", "御朱印スタンプ帳に刻まれました！", 7956, 1152, "stamps")
	if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
		WindowUtils.ChatPrint(
			W("[Artemis 名所スタンプ] ■ " .. lm.name .. " を踏破しました！"),
			SystemData.ChatLogFilters.SYSTEM
		)
	end

	local totalStamps = Ent.CountUnlockedStamps()
	if totalStamps >= 3 then Ent.UnlockAchievement("stamp_3") end

	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) then
		Ent.RefreshHubUI()
	end
	return true
end

----------------------------------------------------------------
-- 5. Monster Bestiary & Legendary Loot Spotlight Engine
----------------------------------------------------------------
function Ent.MatchBestiaryIndexByName(rawName)
	if not rawName or rawName == "" then return nil end
	local low = string.lower(tostring(rawName))
	for idx, entry in ipairs(Ent.BestiaryCatalog) do
		for _, kw in ipairs(entry.keys) do
			if string.find(low, kw, 1, true) then
				return idx
			end
		end
	end
	return nil
end

function Ent.RecordMonsterProgress(mobIdx, newMinLevel, dmgDealt)
	if not Ent.BestiaryEnabled or not mobIdx then return end
	local entry = Ent.BestiaryCatalog[mobIdx]
	if not entry then return end

	local curLv = tonumber(Ent.BestiaryState[mobIdx]) or 0
	if dmgDealt and dmgDealt > 0 then
		Ent.BestiaryDamageAcc[mobIdx] = (Ent.BestiaryDamageAcc[mobIdx] or 0) + dmgDealt
		if Ent.BestiaryDamageAcc[mobIdx] >= 80 and newMinLevel < 2 then
			newMinLevel = 2
		end
	end

	if newMinLevel > curLv then
		Ent.BestiaryState[mobIdx] = newMinLevel
		Ent.SaveBestiaryData()
		Ent.AddCompanionXP(12, "◆ 図鑑更新！ [" .. entry.name .. "] を記録しました！")

		if curLv == 0 then
			Ent.PushToast(
				"◆ 新モンスター発見！ [" .. entry.name .. "]",
				"モンスター図鑑に登録されました！",
				entry.tile,
				entry.hue,
				"bestiary"
			)
			if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
				WindowUtils.ChatPrint(
					W("[Artemis モンスター図鑑] ◆ 新規発見: " .. entry.name .. " を図鑑に登録しました！"),
					SystemData.ChatLogFilters.SYSTEM
				)
			end
		elseif newMinLevel >= 3 then
			Ent.PushToast(
				"★ モンスター討伐MASTER！ [" .. entry.name .. "]",
				"図鑑の討伐研究ランクが ★MASTER になりました！",
				entry.tile,
				1266,
				"bestiary"
			)
		end

		local discCnt = Ent.CountBestiaryDiscovered()
		if discCnt >= 5 then
			Ent.UnlockAchievement("bestiary_5")
		end

		if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) and Ent.ActiveTab == "bestiary" then
			Ent.RefreshBestiaryTab()
		end
	end
end

function Ent.InspectMobileOrCorpseForBestiary(objectId, isCorpse, dmgDealt)
	if not Ent.BestiaryEnabled or not objectId or objectId <= 0 then return end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if objectId == playerId then return end

	local nameStr = ""
	local isDead = (isCorpse == true)
	if isCorpse then
		local obj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
		if obj and obj.name then
			nameStr = S(obj.name)
		end
	else
		if WindowData and WindowData.MobileName and WindowData.MobileName[objectId] and WindowData.MobileName[objectId].MobName then
			nameStr = S(WindowData.MobileName[objectId].MobName)
		elseif WindowData and WindowData.MobileStatus and WindowData.MobileStatus[objectId] and WindowData.MobileStatus[objectId].MobName then
			nameStr = S(WindowData.MobileStatus[objectId].MobName)
		end
		local mStat = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[objectId]
		if mStat and (mStat.IsDead == true or (tonumber(mStat.MaxHealth) or 0) > 0 and (tonumber(mStat.CurrentHealth) or 100) <= 0) then
			isDead = true
		end
	end

	if nameStr == "" then return end
	local mobIdx = Ent.MatchBestiaryIndexByName(nameStr)
	if mobIdx then
		local targetLevel = isDead and 3 or 1
		Ent.RecordMonsterProgress(mobIdx, targetLevel, dmgDealt or 0)
		return mobIdx
	end
	return nil
end

function Ent.EvaluateItemForLegendarySpotlight(itemId)
	if not Ent.LegendaryLootEnabled or not itemId or itemId <= 0 then return end
	if Ent.SeenLegendaryItems[itemId] then return end

	local props = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[itemId]
	if not props or not props.PropertiesList or #props.PropertiesList < 2 then
		return
	end

	local itemObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
	if ItemProperties and ItemProperties.IsKnownConsumableOrStackable and ItemProperties.IsKnownConsumableOrStackable(itemObj) then
		Ent.SeenLegendaryItems[itemId] = false
		return
	end

	local itemName = S(props.PropertiesList[1])
	if itemName == "" and itemObj and itemObj.name then
		itemName = S(itemObj.name)
	end
	if itemName == "" then return end

	local score = 0
	local highlights = {}
	local isArtifact = false

	-- Check TIDs if present
	if props.PropertiesTids then
		for i = 1, #props.PropertiesTids do
			local tid = tonumber(props.PropertiesTids[i]) or 0
			if tid == 1061078 or tid == 1151477 or tid == 1061280 then -- Artifact Rarity / Legendary Artifact
				score = score + 120
				isArtifact = true
				table.insert(highlights, "アーティファクト")
			elseif tid == 1060482 then -- Spell Channeling
				score = score + 35
				table.insert(highlights, "魔道武器")
			elseif tid >= 1060400 and tid <= 1060486 then
				score = score + 18
			end
		end
	end

	-- Scan property lines for legendary/artifact/slayer/high-end markers
	for i = 2, #props.PropertiesList do
		local lineStr = S(props.PropertiesList[i])
		local low = string.lower(lineStr)
		if string.find(lineStr, "アーティファクト", 1, true)
			or string.find(lineStr, "伝説級", 1, true)
			or string.find(low, "artifact", 1, true)
			or string.find(low, "legendary", 1, true)
		then
			score = score + 110
			isArtifact = true
			if #highlights < 3 then table.insert(highlights, "伝説級/AF") end
		elseif string.find(lineStr, "特効", 1, true) or string.find(low, "slayer", 1, true) then
			score = score + 55
			if #highlights < 3 then table.insert(highlights, "特効(Slayer)") end
		elseif string.find(lineStr, "速度", 1, true) or string.find(low, "swing speed", 1, true) then
			score = score + 30
			if #highlights < 3 then table.insert(highlights, "速度+") end
		elseif string.find(lineStr, "マナコスト", 1, true) or string.find(low, "lower mana", 1, true)
			or string.find(lineStr, "秘薬コスト", 1, true) or string.find(low, "lower reagent", 1, true)
		then
			score = score + 28
			if #highlights < 3 then table.insert(highlights, "コスト軽減") end
		elseif string.find(lineStr, "命中", 1, true) or string.find(lineStr, "回避", 1, true)
			or string.find(low, "hit chance", 1, true) or string.find(low, "defense chance", 1, true)
		then
			score = score + 25
		end
	end

	if #props.PropertiesList >= 9 then
		score = score + 45
	elseif #props.PropertiesList >= 7 then
		score = score + 20
	end

	Ent.SeenLegendaryItems[itemId] = true
	if score < 100 then
		return
	end

	local objType = (itemObj and tonumber(itemObj.objectType)) or 3823
	local hueId   = (itemObj and tonumber(itemObj.hueId)) or 1266
	local tierStr = (isArtifact or score >= 150) and "★ MYTHIC ARTIFACT" or "◆ LEGENDARY GEAR"
	local noteStr = (#highlights > 0) and table.concat(highlights, " / ") or string.format("高強度マジック (%d行)", #props.PropertiesList)

	table.insert(Ent.LegendaryHistory, 1, {
		itemId  = itemId,
		name    = itemName,
		tier    = tierStr,
		note    = noteStr,
		score   = score,
		tile    = objType,
		hue     = hueId,
	})
	while #Ent.LegendaryHistory > Ent.MAX_LEGEND_HISTORY do
		table.remove(Ent.LegendaryHistory)
	end

	Ent.UnlockAchievement("loot_legend")
	Ent.AddCompanionXP(25, "★ うわぁっ！ご主人、すごいお宝 [" .. itemName .. "] です！！")
	Ent.PushToast(
		"★ 神引き戦利品スポットライト！ [" .. tierStr .. "]",
		itemName .. " (" .. noteStr .. ")",
		objType,
		hueId,
		"bestiary"
	)

	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) and Ent.ActiveTab == "bestiary" then
		Ent.RefreshBestiaryTab()
	end
end

----------------------------------------------------------------
-- 6. Live Combat Combo Banner & Hooks
----------------------------------------------------------------
function Ent.EnsureComboBanner()
	local cWin = Ent.ComboBannerName
	if DoesWindowNameExist(cWin) then return end
	local UI = Artemis.UI
	if not UI then return end

	UI.CreateWindow({
		name     = cWin,
		width    = 238,
		height   = 60,
		point    = "right",
		x        = -24,
		y        = -110,
		visible  = false,
		movable  = true,
		savePos  = true,
		bg       = { r = 16, g = 20, b = 30, a = 0.92 },
		border   = { r = 251, g = 146, b = 60, a = 0.96 },
		accent   = { r = 250, g = 204, b = 21, a = 1.0 },
		onRClick = function()
			WindowSetShowing(cWin, false)
		end,
	})

	UI.CreateLabel(cWin, cWin .. "ComboMain", {
		text      = "2 HIT COMBO!",
		x         = 12,
		y         = 6,
		width     = 214,
		height    = 22,
		fontScale = 0.92,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateLabel(cWin, cWin .. "ComboSub", {
		text      = "TOTAL 0 DMG [GOOD]",
		x         = 12,
		y         = 26,
		width     = 214,
		height    = 18,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 226, g = 232, b = 240 },
	})

	UI.CreateGauge(cWin, cWin .. "TimerBar", {
		x         = 12,
		y         = 45,
		width     = 214,
		height    = 8,
		fontScale = 0.65,
		fillColor = { r = 251, g = 146, b = 60, a = 0.95 },
	})
end

local function GetComboTierInfo(combo)
	if combo >= 20 then
		return "LEGENDARY!!", { r = 255, g = 88, b = 96 }
	elseif combo >= 12 then
		return "AWESOME!", { r = 251, g = 146, b = 60 }
	elseif combo >= 6 then
		return "GREAT!", { r = 250, g = 204, b = 21 }
	elseif combo >= 3 then
		return "GOOD", { r = 56, g = 189, b = 248 }
	end
	return "HIT", { r = 203, g = 213, b = 225 }
end

function Ent.UpdateComboBannerVisual()
	if not Ent.ComboFXEnabled or Ent.PhotoActive or Ent.CurrentCombo < 2 then
		if DoesWindowNameExist(Ent.ComboBannerName) then
			WindowSetShowing(Ent.ComboBannerName, false)
		end
		return
	end

	Ent.EnsureComboBanner()
	local cWin = Ent.ComboBannerName
	if not DoesWindowNameExist(cWin) then return end

	local tierName, col = GetComboTierInfo(Ent.CurrentCombo)
	Artemis.UI.SetText(cWin .. "ComboMain", string.format("★ %d HIT COMBO!", Ent.CurrentCombo), col)
	Artemis.UI.SetText(cWin .. "ComboSub", string.format("累計 %s DMG [%s]", FormatInt(Ent.ComboDamage), tierName), { r = 226, g = 232, b = 240 })
	Artemis.UI.UpdateGauge(cWin .. "TimerBar", Ent.ComboTimer, Ent.COMBO_WINDOW_SEC, "", col)
	WindowSetAlpha(cWin, 1.0)
	if not WindowGetShowing(cWin) then
		WindowSetShowing(cWin, true)
	end
end

function Ent.OnDamageObserved(mobileId, amount)
	local dmg = tonumber(amount) or 0
	if dmg <= 0 then return end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local isPet = (MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId)) == true

	if mobileId == playerId then
		Ent.TotalDamageTaken = Ent.TotalDamageTaken + dmg
		if Ent.PhotoActive then
			Ent.ExitPhotoMode()
		end
		return
	elseif isPet then
		-- Pet took heavy damage -> trigger pet lowhp line occasionally
		if dmg >= 25 then
			Ent.TriggerPetTalk("lowhp", false)
		end
		return
	end

	-- Outgoing damage hit on monster/enemy!
	Ent.TotalDamageDealt = Ent.TotalDamageDealt + dmg
	if dmg > Ent.MaxSingleHit then
		Ent.MaxSingleHit = dmg
		if dmg >= 80 then
			Ent.UnlockAchievement("heavy_80")
		end
	end

	if Ent.ComboTimer > 0 then
		Ent.CurrentCombo = Ent.CurrentCombo + 1
		Ent.ComboDamage  = Ent.ComboDamage + dmg
	else
		Ent.CurrentCombo = 1
		Ent.ComboDamage  = dmg
	end
	Ent.ComboTimer = Ent.COMBO_WINDOW_SEC

	if Ent.CurrentCombo > Ent.MaxCombo then
		Ent.MaxCombo = Ent.CurrentCombo
	end
	if Ent.CurrentCombo >= 5 then
		Ent.UnlockAchievement("combo_5")
	end
	if Ent.CurrentCombo >= 15 then
		Ent.UnlockAchievement("combo_15")
	end
	if Ent.CurrentCombo == 8 then
		Ent.TriggerPetTalk("combat", false)
	end

	Ent.InspectMobileOrCorpseForBestiary(mobileId, false, dmg)
	Ent.UpdateComboBannerVisual()
end

function Ent.OnPlayerUsedItem(itemId)
	local info = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId])
		or (Artemis.DataStore and Artemis.DataStore.GetObjectInfo and Artemis.DataStore.GetObjectInfo(itemId, false))
	local objType = info and tonumber(info.objectType) or 0
	if objType <= 0 then return end

	-- 0x0FA7 (4007): UO Dice and Cup
	if objType == 4007 then
		Ent.CasinoGameMode = "highlow"
		Ent.OpenTab("dice")
	-- 0x12A5..0x12AC (4773..4780): UO Tarot Cards
	elseif objType >= 4773 and objType <= 4780 then
		Ent.OpenTab("tarot")
		if not Ent.TarotDrawn then
			Ent.DrawTarot(false)
		end
	else
		-- Musical Instruments (Lute, Harp, Drum, Tambourine, Bamboo Flute)
		for _, inst in ipairs(Ent.BardInstruments) do
			for _, tId in ipairs(inst.types) do
				if objType == tId then
					Ent.BardPlayCount = Ent.BardPlayCount + 1
					Ent.UnlockAchievement("loot_legend")
					Ent.OpenTab("bards")
					return
				end
			end
		end
	end
end

function Ent.InstallHooks()
	-- 1. Wrap DamageWindow.Init cleanly
	if DamageWindow and DamageWindow.Init and not Ent.DamageHooked then
		local origDamageInit = DamageWindow.Init
		DamageWindow.Init = function(...)
			local mId = Damage and Damage.mobileId
			local amt = Damage and Damage.damageNumber
			origDamageInit(...)
			if mId and amt then
				pcall(Ent.OnDamageObserved, mId, amt)
			end
		end
		Ent.DamageHooked = true
	end

	-- 2. Wrap Interface.ItemUseRequest for real in-game Dice, Tarot & Instrument item triggers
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

	-- 3. Wrap ItemProperties.UpdateItemPropertiesData for zero-overhead Legendary Loot Spotlight
	if ItemProperties and ItemProperties.UpdateItemPropertiesData and not Ent.LootPropHooked then
		local origUpdateProps = ItemProperties.UpdateItemPropertiesData
		ItemProperties.UpdateItemPropertiesData = function(...)
			origUpdateProps(...)
			if Ent.LegendaryLootEnabled and ItemProperties.CurrentItemData and ItemProperties.CurrentItemData.itemType == (WindowData and WindowData.ItemProperties and WindowData.ItemProperties.TYPE_ITEM) then
				local hId = tonumber(ItemProperties.CurrentItemData.itemId) or 0
				if hId > 0 then
					pcall(Ent.EvaluateItemForLegendarySpotlight, hId)
				end
			end
		end
		Ent.LootPropHooked = true
	end

	-- 4. Wrap TargetWindow context menu to add 1-click "★ モンスター図鑑で確認"
	if TargetWindow and TargetWindow.BuildSettingsSubMenuItems and TargetWindow.OnContextMenuSelection and not Ent.TargetMenuHooked then
		local origBuildSub = TargetWindow.BuildSettingsSubMenuItems
		TargetWindow.BuildSettingsSubMenuItems = function(...)
			local items = origBuildSub(...) or {}
			if TargetWindow.TargetId and TargetWindow.TargetId ~= 0 then
				table.insert(items, 1, {
					str        = W("◆ モンスター図鑑・エンタメハブで開く"),
					flags      = 0,
					returnCode = 4399,
					param      = TargetWindow.TargetId,
				})
			end
			return items
		end

		local origTargetSel = TargetWindow.OnContextMenuSelection
		TargetWindow.OnContextMenuSelection = function(returnCode, param, ...)
			if tonumber(returnCode) == 4399 then
				local tId = tonumber(param) or 0
				if tId > 0 then
					local mIdx = Ent.InspectMobileOrCorpseForBestiary(tId, false, 0)
					if mIdx then
						Ent.BestiarySubMode = "monsters"
						Ent.BestiaryPage = math.floor((mIdx - 1) / 6) + 1
					end
				end
				Ent.OpenTab("bestiary")
				return
			end
			return origTargetSel(returnCode, param, ...)
		end
		Ent.TargetMenuHooked = true
	end
end

----------------------------------------------------------------
-- 7. Tavern Casino Logic (Dice Board + High/Low + 3-Reel Slots + Memory Match)
----------------------------------------------------------------
local function ClassifyDiceHand(d1, d2)
	local total = d1 + d2
	if d1 == 1 and d2 == 1 then
		return "【ピンゾロ!】"
	elseif d1 == 6 and d2 == 6 then
		return "【MAX 12ゾロ!】"
	elseif d1 == d2 then
		return string.format("【%dゾロ】", d1)
	elseif total == 7 then
		return "【ラッキー7】"
	end
	return ""
end

function Ent.RecordDiceRoll(rollerName, d1, d2, tsStr)
	d1 = tonumber(d1) or 0
	d2 = tonumber(d2) or 0
	if d1 < 1 or d1 > 100 or d2 < 1 or d2 > 100 then return end

	local name = tostring(rollerName or "冒険者")
	name = string.gsub(name, "^%*+", "")
	name = string.gsub(name, "%*+$", "")
	name = string.gsub(name, "^%s+", "")
	name = string.gsub(name, "%s+$", "")
	if name == "" then name = "冒険者" end

	table.insert(Ent.DiceEntries, 1, {
		name  = name,
		d1    = d1,
		d2    = d2,
		total = d1 + d2,
		hand  = ClassifyDiceHand(d1, d2),
		time  = tsStr or "",
	})
	while #Ent.DiceEntries > Ent.MAX_DICE_ENTRIES do
		table.remove(Ent.DiceEntries)
	end

	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) and Ent.ActiveTab == "dice" then
		Ent.RefreshDiceTab()
	end
end

local function TryParseDiceLine(lineStr, tsStr)
	if not lineStr or lineStr == "" then return end
	local enName, e1, e2 = string.match(lineStr, "%*?([^%*]-)%s+rolls%s+a%s+(%d+)%s*,%s*(%d+)")
	if enName and e1 and e2 then
		Ent.RecordDiceRoll(enName, tonumber(e1), tonumber(e2), tsStr)
		return
	end
	if string.find(lineStr, "サイコロ", 1, true) or string.find(lineStr, "ダイス", 1, true) then
		local jpName, j1, j2 = string.match(lineStr, "%*?([^%*は]+)%s*は?.*?(%d+)[^%d]+(%d+)")
		if j1 and j2 then
			Ent.RecordDiceRoll(jpName or "冒険者", tonumber(j1), tonumber(j2), tsStr)
		end
	end
end

function Ent.ScanChatLogForDice()
	if not Ent.DiceHookEnabled or not TextLogGetNumEntries or not TextLogGetEntry then
		return
	end
	local count = TextLogGetNumEntries("Chat") or 0
	if Ent.LastChatCount < 0 then
		Ent.LastChatCount = count
		return
	end
	if count == Ent.LastChatCount then
		return
	end
	local startIdx = Ent.LastChatCount
	if count < startIdx then
		startIdx = math.max(0, count - 5)
	elseif (count - startIdx) > 15 then
		startIdx = count - 15
	end
	Ent.LastChatCount = count

	for idx = startIdx, count - 1 do
		local tsW, _, txtW = TextLogGetEntry("Chat", idx)
		if txtW then
			TryParseDiceLine(S(txtW), S(tsW))
		end
	end
end

function Ent.RollBackpackOrVirtualDice()
	local usedReal = false
	if WindowData and WindowData.ObjectInfo and UserActionUseItem then
		for itemId, info in pairs(WindowData.ObjectInfo) do
			if type(info) == "table" and tonumber(info.objectType) == 4007 and tonumber(itemId) and tonumber(itemId) > 0 then
				pcall(UserActionUseItem, tonumber(itemId), false)
				usedReal = true
				break
			end
		end
	end

	if not usedReal then
		local d1 = math.random(1, 6)
		local d2 = math.random(1, 6)
		local pName = "あなた(試振)"
		local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if pid > 0 and WindowData.MobileName and WindowData.MobileName[pid] and WindowData.MobileName[pid].MobName then
			local nm = S(WindowData.MobileName[pid].MobName)
			if nm ~= "" then pName = nm .. "(試振)" end
		end
		Ent.RecordDiceRoll(pName, d1, d2, "Local")
		if WindowUtils and WindowUtils.SendOverheadText then
			WindowUtils.SendOverheadText(
				W(string.format("[ローカルダイス: %d + %d = %d %s]", d1, d2, d1 + d2, ClassifyDiceHand(d1, d2))),
				1152,
				true
			)
		end
	end
end

function Ent.EnsureChipsForBet(betAmt)
	if Ent.TavernChips < betAmt then
		Ent.TavernChips = 500
		Ent.TavernLastMsg = "チップが尽きたため、酒場主人から無料チップ +500枚 が補充されました！"
		Ent.SlotLastMsg   = "チップが尽きたため、酒場主人から無料チップ +500枚 が補充されました！"
		Ent.SaveSettings()
		Ent.RefreshDiceTab()
		return false
	end
	return true
end

function Ent.PlayHighLow(choice)
	if not Ent.EnsureChipsForBet(Ent.TavernBet) then return end

	local d1 = math.random(1, 6)
	local d2 = math.random(1, 6)
	local total = d1 + d2
	Ent.TavernDie1 = d1
	Ent.TavernDie2 = d2
	Ent.TavernBaseRoll = total

	local won = false
	local mult = 2
	if choice == "high" and total >= 8 then
		won = true
		mult = 2
	elseif choice == "low" and total <= 6 then
		won = true
		mult = 2
	elseif choice == "seven" and total == 7 then
		won = true
		mult = 4
	end

	if won then
		Ent.TavernStreak = Ent.TavernStreak + 1
		if Ent.TavernStreak > Ent.TavernBestStreak then
			Ent.TavernBestStreak = Ent.TavernStreak
		end
		local bonus = math.min(Ent.TavernStreak - 1, 5) * 25
		local payout = (Ent.TavernBet * (mult - 1)) + bonus
		Ent.TavernChips = Ent.TavernChips + payout
		Ent.TavernLastMsg = string.format(
			"★ 的中！ 出目 [%d+%d=%d] ➔ +%s 枚獲得！ (%d連勝中!)",
			d1, d2, total, FormatInt(payout), Ent.TavernStreak
		)
		if Ent.TavernStreak >= 3 then
			Ent.UnlockAchievement("casino_3")
		end
	else
		Ent.TavernChips = math.max(0, Ent.TavernChips - Ent.TavernBet)
		Ent.TavernStreak = 0
		Ent.TavernLastMsg = string.format(
			"残念… 出目 [%d+%d=%d] でした（-%s 枚）。次の勝負に期待！",
			d1, d2, total, FormatInt(Ent.TavernBet)
		)
	end

	Ent.SaveSettings()
	Ent.RefreshDiceTab()
end

function Ent.SpinSlotMachine()
	if Ent.SlotSpinTimer > 0 then return end
	if not Ent.EnsureChipsForBet(Ent.TavernBet) then return end

	Ent.TavernChips = math.max(0, Ent.TavernChips - Ent.TavernBet)
	Ent.SlotSpinStep = 0
	Ent.SlotSpinTimer = 0.55
	Ent.SlotLastMsg = "★ リール回転中…！！"
	Ent.RefreshDiceTab()
end

function Ent.FinishSlotMachineSpin()
	local n = #Ent.SlotSymbols
	local r1 = math.random(1, n)
	local r2 = math.random(1, n)
	local r3 = math.random(1, n)
	Ent.SlotReelIdx = { r1, r2, r3 }

	local winMult = 0
	local matchedSym = nil
	if r1 == r2 and r2 == r3 then
		matchedSym = Ent.SlotSymbols[r1]
		winMult = matchedSym.mult3 or 5
	elseif r1 == r2 then
		matchedSym = Ent.SlotSymbols[r1]
		winMult = matchedSym.mult2 or 2
	elseif r2 == r3 then
		matchedSym = Ent.SlotSymbols[r2]
		winMult = matchedSym.mult2 or 2
	elseif r1 == r3 then
		matchedSym = Ent.SlotSymbols[r1]
		winMult = matchedSym.mult2 or 2
	end

	if winMult > 0 and matchedSym then
		local payout = Ent.TavernBet * winMult
		Ent.TavernChips = Ent.TavernChips + payout
		Ent.SlotLastMsg = string.format(
			"★ 大当たり！ [%s] 揃い (%d倍) ➔ +%s 枚獲得！！",
			matchedSym.name, winMult, FormatInt(payout)
		)
		Ent.UnlockAchievement("casino_3")
		Ent.AddCompanionXP(10, "★ スロット大当たり！お見事ですご主人！")
	else
		Ent.SlotLastMsg = string.format(
			"バラ目でした… [%s / %s / %s] もう1回スピン！",
			Ent.SlotSymbols[r1].name, Ent.SlotSymbols[r2].name, Ent.SlotSymbols[r3].name
		)
	end

	Ent.SaveSettings()
	Ent.RefreshDiceTab()
end

function Ent.InitMemoryMatchBoard()
	local deck = {}
	for _, item in ipairs(Ent.MemoryRelicPool) do
		table.insert(deck, { pairId = item.pairId, name = item.name, tile = item.tile, hue = item.hue, state = "hidden" })
		table.insert(deck, { pairId = item.pairId, name = item.name, tile = item.tile, hue = item.hue, state = "hidden" })
	end
	for i = #deck, 2, -1 do
		local j = math.random(1, i)
		deck[i], deck[j] = deck[j], deck[i]
	end
	Ent.MemoryCards      = deck
	Ent.MemoryFirstPick  = nil
	Ent.MemorySecondPick = nil
	Ent.MemoryHideTimer  = 0
	Ent.MemoryMoves      = 0
	Ent.MemoryMatches    = 0
	Ent.MemoryLastMsg    = "伏せられた8枚の秘宝カードをめくって4ペアを揃えよう！"
end

function Ent.OnMemoryCardClick(cardIdx)
	if #Ent.MemoryCards ~= 8 then
		Ent.InitMemoryMatchBoard()
	end
	if Ent.MemoryHideTimer > 0 then
		-- Instant resolve previous mismatch so click feels snappy
		if Ent.MemoryFirstPick and Ent.MemoryCards[Ent.MemoryFirstPick] then
			Ent.MemoryCards[Ent.MemoryFirstPick].state = "hidden"
		end
		if Ent.MemorySecondPick and Ent.MemoryCards[Ent.MemorySecondPick] then
			Ent.MemoryCards[Ent.MemorySecondPick].state = "hidden"
		end
		Ent.MemoryFirstPick  = nil
		Ent.MemorySecondPick = nil
		Ent.MemoryHideTimer  = 0
	end

	local c = Ent.MemoryCards[cardIdx]
	if not c or c.state ~= "hidden" then return end

	c.state = "open"
	if not Ent.MemoryFirstPick then
		Ent.MemoryFirstPick = cardIdx
		Ent.MemoryLastMsg = string.format("1枚目: [%s] — ペアになるもう1枚を選ぼう！", c.name)
	else
		Ent.MemorySecondPick = cardIdx
		Ent.MemoryMoves = Ent.MemoryMoves + 1
		local c1 = Ent.MemoryCards[Ent.MemoryFirstPick]
		if c1 and c1.pairId == c.pairId then
			c1.state = "matched"
			c.state  = "matched"
			Ent.MemoryFirstPick  = nil
			Ent.MemorySecondPick = nil
			Ent.MemoryMatches    = Ent.MemoryMatches + 1
			if Ent.MemoryMatches >= 4 then
				local bonus = math.max(150, 600 - (Ent.MemoryMoves - 4) * 50)
				Ent.TavernChips = Ent.TavernChips + bonus
				Ent.MemoryLastMsg = string.format("★ 全ペア制覇！ (%d手クリア) ➔ ボーナス +%s 枚獲得！", Ent.MemoryMoves, FormatInt(bonus))
				Ent.UnlockAchievement("casino_3")
				Ent.SaveSettings()
			else
				Ent.MemoryLastMsg = string.format("★ ペア成立！ [%s] （残り %d ペア）", c.name, 4 - Ent.MemoryMatches)
			end
		else
			Ent.MemoryHideTimer = 0.75
			Ent.MemoryLastMsg = string.format("不一致… [%s] と [%s] でした。場所を覚えよう！", c1 and c1.name or "", c.name)
		end
	end
	Ent.RefreshDiceTab()
end

----------------------------------------------------------------
-- 8. Companion Familiar HUD & Bard Jukebox & Real Pet Talk
----------------------------------------------------------------
function Ent.GetCompanionLevelInfo()
	local xp = math.max(0, tonumber(Ent.CompanionBondXP) or 0)
	local lv = math.floor(xp / 100) + 1
	local rem = xp % 100
	return lv, rem, 100
end

function Ent.AddCompanionXP(amount, lineText, alertColor)
	Ent.CompanionBondXP = (tonumber(Ent.CompanionBondXP) or 0) + (tonumber(amount) or 5)
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_Ent_CompanionXP", Ent.CompanionBondXP)
	end
	if lineText and lineText ~= "" then
		Ent.CompanionLastLine = lineText
		Ent.CompanionAlertCol = alertColor
	end
	if Ent.CompanionEnabled then
		Ent.RefreshCompanionHUD()
	end
end

function Ent.EnsureCompanionHUD()
	local cWin = Ent.CompanionWindowName
	if DoesWindowNameExist(cWin) then return end
	local UI = Artemis.UI
	if not UI then return end

	UI.CreateWindow({
		name     = cWin,
		width    = 254,
		height   = 56,
		point    = "bottomright",
		x        = -20,
		y        = -130,
		visible  = false,
		movable  = true,
		savePos  = true,
		bg       = { r = 15, g = 22, b = 34, a = 0.92 },
		border   = { r = 56, g = 189, b = 248, a = 0.94 },
		accent   = { r = 56, g = 189, b = 248, a = 1.0 },
		onRClick = function()
			Ent.OpenTab("bards")
		end,
	})

	UI.CreateIconButton(cWin, cWin .. "Avatar", {
		x       = 8,
		y       = 8,
		width   = 40,
		height  = 40,
		style   = "active",
		tooltip = "【相棒マスコット】\n・左クリック: 相棒を撫でて会話する (+親密度XP)\n・右クリック: 音楽＆相棒設定タブを開く",
		onClick = function()
			Ent.InteractWithCompanion()
		end,
		onRClick = function()
			Ent.OpenTab("bards")
		end,
	})

	UI.CreateLabel(cWin, cWin .. "Header", {
		text      = "★ 導きのウィスプ [Lv.1]",
		x         = 54,
		y         = 6,
		width     = 190,
		height    = 18,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 56, g = 189, b = 248 },
	})

	UI.CreateLabel(cWin, cWin .. "Speech", {
		text      = Ent.CompanionLastLine,
		x         = 54,
		y         = 25,
		width     = 192,
		height    = 24,
		fontScale = 0.72,
		wordWrap  = true,
		color     = { r = 241, g = 245, b = 249 },
	})
end

function Ent.RefreshCompanionHUD()
	local cWin = Ent.CompanionWindowName
	if not DoesWindowNameExist(cWin) then return end
	local UI = Artemis.UI
	local skin = Ent.CompanionSkins[Ent.CompanionSkinIdx] or Ent.CompanionSkins[1]
	local lv, rem = Ent.GetCompanionLevelInfo()

	ApplyTileArtToIconButton(cWin .. "Avatar", skin.tile, skin.hue)
	UI.SetText(
		cWin .. "Header",
		string.format("★ %s [Lv.%d / 絆%d%%]", skin.fullName, lv, rem),
		{ r = 56, g = 189, b = 248 }
	)
	UI.SetText(
		cWin .. "Speech",
		Ent.CompanionLastLine,
		Ent.CompanionAlertCol or { r = 241, g = 245, b = 249 }
	)
end

function Ent.UpdateCompanionVisibility()
	if Ent.CompanionEnabled and not Ent.PhotoActive then
		Ent.EnsureCompanionHUD()
		if DoesWindowNameExist(Ent.CompanionWindowName) then
			WindowSetShowing(Ent.CompanionWindowName, true)
			Ent.RefreshCompanionHUD()
		end
	elseif DoesWindowNameExist(Ent.CompanionWindowName) then
		WindowSetShowing(Ent.CompanionWindowName, false)
	end
end

function Ent.SetCompanionEnabled(enabled)
	Ent.CompanionEnabled = (enabled == true)
	Ent.UpdateCompanionVisibility()
	Ent.SaveSettings()
	Ent.RefreshHubUI()
end

function Ent.InteractWithCompanion()
	local skin = Ent.CompanionSkins[Ent.CompanionSkinIdx] or Ent.CompanionSkins[1]
	local tips = {
		skin.greet,
		"★ ヒント: モンスターをターゲットすると図鑑に自動登録されます！",
		"♪ ヒント: 上部 [★ 遊] 右クリックから全エンタメ機能を即起動できます！",
		"◆ ヒント: 八徳の神殿を巡ると名所御朱印スタンプが集まりますよ♪",
		"★ 今日もご主人と一緒にブリタニアを旅できて幸せです！",
	}
	local line = tips[math.random(1, #tips)]
	Ent.AddCompanionXP(10, line, { r = 250, g = 204, b = 21 })
	if WindowUtils and WindowUtils.SendOverheadText then
		WindowUtils.SendOverheadText(W("[" .. skin.name .. ": " .. line .. "]"), 1153, true)
	end
	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) and Ent.ActiveTab == "bards" then
		Ent.RefreshBardsTab()
	end
end

function Ent.PlayBardInstrument(instIdx)
	local inst = Ent.BardInstruments[instIdx]
	if not inst then return end

	local usedReal = false
	if WindowData and WindowData.ObjectInfo and UserActionUseItem then
		for itemId, info in pairs(WindowData.ObjectInfo) do
			if type(info) == "table" and tonumber(itemId) and tonumber(itemId) > 0 then
				local oType = tonumber(info.objectType) or 0
				for _, validType in ipairs(inst.types) do
					if oType == validType then
						pcall(UserActionUseItem, tonumber(itemId), false)
						usedReal = true
						break
					end
				end
				if usedReal then break end
			end
		end
	end

	Ent.BardPlayCount = Ent.BardPlayCount + 1
	Ent.UnlockAchievement("loot_legend")
	Ent.AddCompanionXP(8, inst.lyric, { r = 52, g = 211, b = 153 })

	if WindowUtils and WindowUtils.SendOverheadText then
		WindowUtils.SendOverheadText(W(inst.lyric), 1152, true)
	end
	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) and Ent.ActiveTab == "bards" then
		Ent.RefreshBardsTab()
	end
end

function Ent.TriggerPetTalk(situation, forceManual)
	if not forceManual and not Ent.PetTalkEnabled then return end
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	if not forceManual and (now - (Ent.PetLastTalkSec or 0)) < 18 then
		return
	end

	local ps = WindowData and WindowData.PlayerStatus
	local followers = ps and tonumber(ps.Followers) or 0
	if not forceManual and followers <= 0 then
		return
	end

	Ent.PetLastTalkSec = now
	local pStyle = Ent.PetPersonalities[Ent.PetPersonality] or Ent.PetPersonalities[1]
	local line = (pStyle.lines and pStyle.lines[situation or "idle"]) or pStyle.lines.idle
	if WindowUtils and WindowUtils.SendOverheadText then
		WindowUtils.SendOverheadText(W(line), pStyle.hue or 68, true)
	end
end

----------------------------------------------------------------
-- 9. Gypsy Tarot Fortune & Cinematic Photo Studio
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
	Ent.UnlockAchievement("tarot_1")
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

function Ent.EnsurePhotoOverlay()
	local pWin = Ent.PhotoOverlayName
	if DoesWindowNameExist(pWin) then return end
	local UI = Artemis.UI
	if not UI then return end

	local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local sw = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x and SystemData.screenResolution.x > 100) and math.floor(SystemData.screenResolution.x / scale) or 1920
	local sh = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y and SystemData.screenResolution.y > 100) and math.floor(SystemData.screenResolution.y / scale) or 1080

	UI.CreateWindow({
		name       = pWin,
		width      = sw,
		height     = sh,
		point      = "topleft",
		x          = 0,
		y          = 0,
		visible    = false,
		movable    = false,
		savePos    = false,
		showAccent = false,
		bg         = { r = 0, g = 0, b = 0, a = 0.0 },
		border     = { r = 0, g = 0, b = 0, a = 0.0 },
		onRClick   = function()
			Ent.ExitPhotoMode()
		end,
	})
	if WindowSetHandleInput then
		WindowSetHandleInput(pWin, false)
	end

	UI.CreateDivider(pWin, pWin .. "TopBar", {
		x      = 0,
		y      = 0,
		width  = sw,
		height = 64,
		color  = { r = 4, g = 6, b = 10, a = 0.94 },
	})

	UI.CreateDivider(pWin, pWin .. "BottomBar", {
		point         = "bottomleft",
		relativeTo    = pWin,
		relativePoint = "bottomleft",
		x             = 0,
		y             = 0,
		width         = sw,
		height        = 64,
		color         = { r = 4, g = 6, b = 10, a = 0.94 },
	})

	UI.CreateLabel(pWin, pWin .. "WatermarkLeft", {
		point         = "bottomleft",
		relativeTo    = pWin,
		relativePoint = "bottomleft",
		x             = 24,
		y             = -40,
		width         = 420,
		height        = 22,
		fontScale     = 0.84,
		wordWrap      = false,
		text          = "ULTIMA ONLINE  |  ARTEMIS CHRONICLES",
		color         = { r = 218, g = 182, b = 94 },
	})

	UI.CreateLabel(pWin, pWin .. "WatermarkRight", {
		point         = "bottomright",
		relativeTo    = pWin,
		relativePoint = "bottomright",
		x             = -24,
		y             = -40,
		width         = 520,
		height        = 22,
		align         = "right",
		fontScale     = 0.80,
		wordWrap      = false,
		text          = "",
		color         = { r = 203, g = 213, b = 225 },
	})

	if not DoesWindowNameExist(pWin .. "ExitHost") then
		UI.CreateWindow({
			name       = pWin .. "ExitHost",
			width      = 156,
			height     = 32,
			point      = "topright",
			x          = -16,
			y          = 14,
			visible    = false,
			movable    = false,
			savePos    = false,
			showAccent = false,
			bg         = { r = 14, g = 20, b = 30, a = 0.72 },
			border     = { r = 218, g = 182, b = 94, a = 0.85 },
		})
		UI.CreateButton(pWin .. "ExitHost", pWin .. "BtnExit", {
			text    = "★ 撮影終了 (復帰)",
			x       = 4,
			y       = 3,
			width   = 148,
			height  = 26,
			style   = "warning",
			tooltip = "シネマティック・フォトモードを終了し、元のUI表示に完全復帰します",
			onClick = function()
				Ent.ExitPhotoMode()
			end,
		})
	end
end

function Ent.GetCurrentLocationText()
	local pl = WindowData and WindowData.PlayerLocation
	local px = pl and tonumber(pl.x) or 0
	local py = pl and tonumber(pl.y) or 0
	local pf = pl and tonumber(pl.facet) or 0
	local facetNames = {
		[0] = "Felucca",
		[1] = "Trammel",
		[2] = "Ilshenar",
		[3] = "Malas",
		[4] = "Tokuno",
		[5] = "Ter Mur",
	}
	return string.format("%s (%d, %d)", facetNames[pf] or "Britannia", px, py)
end

function Ent.EnterPhotoMode()
	if Ent.PhotoActive then
		Ent.ExitPhotoMode()
		return
	end
	if Ent.IsInCombatDanger() then
		if WindowUtils and WindowUtils.SendOverheadText then
			WindowUtils.SendOverheadText(W("[戦闘中はフォトモードを起動できません]"), 33, true)
		end
		return
	end

	Ent.EnsurePhotoOverlay()
	local pWin = Ent.PhotoOverlayName
	if not DoesWindowNameExist(pWin) then return end

	local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local sw = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x and SystemData.screenResolution.x > 100) and math.floor(SystemData.screenResolution.x / scale) or 1920
	local sh = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y and SystemData.screenResolution.y > 100) and math.floor(SystemData.screenResolution.y / scale) or 1080
	WindowSetDimensions(pWin, sw, sh)
	WindowSetDimensions(pWin .. "TopBar", sw, 64)
	WindowSetDimensions(pWin .. "BottomBar", sw, 64)

	WindowSetShowing(pWin .. "TopBar", Ent.PhotoLetterbox == true)
	WindowSetShowing(pWin .. "BottomBar", Ent.PhotoLetterbox == true)
	WindowSetShowing(pWin .. "WatermarkLeft", Ent.PhotoWatermark == true)
	WindowSetShowing(pWin .. "WatermarkRight", Ent.PhotoWatermark == true)
	Artemis.UI.SetText(pWin .. "WatermarkRight", Ent.GetCurrentLocationText(), { r = 203, g = 213, b = 225 })

	Ent.SavedHUDStates = {}
	local candidates = {
		"ArtemisControlBar",
		"ArtemisPlayerHUD",
		"TargetWindow",
		"ArtemisSystemMonitor",
		"ArtemisAFKBanner",
		"SkillsTrackerWindow",
		"MapWindow",
		Ent.WindowName,
		Ent.ComboBannerName,
		Ent.ToastBannerName,
		Ent.CompanionWindowName,
	}
	if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
		for _, hid in pairs(SystemData.Hotbar.HotbarIds) do
			table.insert(candidates, "Hotbar" .. tostring(hid))
		end
	end

	if Ent.PhotoHideHUD then
		for _, wName in ipairs(candidates) do
			if DoesWindowNameExist(wName) and WindowGetShowing(wName) then
				Ent.SavedHUDStates[wName] = true
				WindowSetShowing(wName, false)
			end
		end
	elseif DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) then
		Ent.SavedHUDStates[Ent.WindowName] = true
		WindowSetShowing(Ent.WindowName, false)
	end

	Ent.PhotoActive = true
	WindowSetShowing(pWin, true)
	if DoesWindowNameExist(pWin .. "ExitHost") then
		WindowSetShowing(pWin .. "ExitHost", true)
	end
	Ent.UnlockAchievement("photo_1")
end

function Ent.ExitPhotoMode()
	if not Ent.PhotoActive then return end
	Ent.PhotoActive = false

	local pWin = Ent.PhotoOverlayName
	if DoesWindowNameExist(pWin) then
		WindowSetShowing(pWin, false)
	end
	if DoesWindowNameExist(pWin .. "ExitHost") then
		WindowSetShowing(pWin .. "ExitHost", false)
	end

	for wName, wasVisible in pairs(Ent.SavedHUDStates) do
		if wasVisible and DoesWindowNameExist(wName) then
			WindowSetShowing(wName, true)
		end
	end
	Ent.SavedHUDStates = {}
	Ent.UpdateCompanionVisibility()
	Ent.UpdateControlBarVisual()
end

----------------------------------------------------------------
-- 10. Adventure Rank Calculator & Lazy 7-Tab Hub Builder
----------------------------------------------------------------
function Ent.ComputeAdventureRank()
	local bCnt = Ent.CountBestiaryDiscovered()
	local score = 0
	score = score + math.min(400, math.floor(Ent.TotalDamageDealt / 50))
	score = score + (Ent.MaxCombo * 18)
	score = score + math.min(400, math.floor(math.max(0, Ent.GoldGained) / 250))
	score = score + (Ent.CountUnlockedStamps() * 40)
	score = score + (Ent.CountUnlockedAchievements() * 35)
	score = score + (bCnt * 25)
	score = score + (Ent.NearDeathSaves * 60)

	if score >= 900 then
		return "S+", "神話級の英雄 (Mythic Hero)", { r = 255, g = 208, b = 48 }
	elseif score >= 550 then
		return "S", "ブリタニアの覇者 (Grand Champion)", { r = 251, g = 146, b = 60 }
	elseif score >= 300 then
		return "A", "熟練の冒険者 (Veteran Adventurer)", { r = 56, g = 189, b = 248 }
	elseif score >= 120 then
		return "B", "気鋭の旅人 (Rising Explorer)", { r = 52, g = 211, b = 153 }
	end
	return "C", "旅立ちの冒険者 (Novice Wayfarer)", { r = 203, g = 213, b = 225 }
end

function Ent.EnsureHubWindow()
	local win = Ent.WindowName
	if DoesWindowNameExist(win) then
		if not DoesWindowNameExist(win .. "Page_bestiary") and DestroyWindow then
			pcall(DestroyWindow, win)
		else
			return
		end
	end
	local UI = Artemis.UI
	if not UI then return end
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local winW = 640
	local winH = 468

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

	-- Header Bar
	UI.CreateLabel(win, win .. "Title", {
		text      = "★ ARTEMIS エンタメ＆冒険ハブ",
		x         = 16,
		y         = 9,
		width     = 310,
		height    = 22,
		fontScale = 0.88,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(win, win .. "BtnCombatGuard", {
		text    = "戦時保護: ON",
		x       = 338,
		y       = 7,
		width   = 132,
		height  = 22,
		style   = "success",
		tooltip = "ONにすると、Warモード突入時や戦闘開始時にこのウィンドウを自動で一時退避し、PvPやボス戦の視界を保護します",
		onClick = function()
			Ent.CombatMuteEnabled = not Ent.CombatMuteEnabled
			Ent.SaveSettings()
			Ent.RefreshHubUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnQuickPhoto", {
		text    = "★ フォト撮影",
		x       = 476,
		y       = 7,
		width   = 114,
		height  = 22,
		style   = "primary",
		tooltip = "ワンクリックでシネマティック・フォトモード（映画風黒帯＆座標スタンプ撮影）を開始します",
		onClick = function()
			Ent.EnterPhotoMode()
		end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = 596,
		y       = 7,
		width   = 28,
		height  = 22,
		style   = "danger",
		tooltip = "エンタメ＆冒険ハブを閉じます（右クリックでも閉じられます）",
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

	-- 7 Tab Buttons across 612px (7 * 84 + 6 * 4 = 612px)
	for idx, t in ipairs(Ent.Tabs) do
		local tabId = t.id
		UI.CreateButton(win, win .. "Tab_" .. tabId, {
			text      = t.label,
			x         = 14 + (idx - 1) * 88,
			y         = 42,
			width     = 84,
			height    = 28,
			fontScale = 0.78,
			style     = (tabId == Ent.ActiveTab) and "primary" or "default",
			onClick   = function()
				Ent.SelectTab(tabId)
			end,
		})
	end

	-- Create 7 Pooled Sub-Pages (612 x 378 at x=14, y=76) with handleInput=true so child buttons receive clicks!
	for _, t in ipairs(Ent.Tabs) do
		local pName = win .. "Page_" .. t.id
		UI.CreateCard(win, pName, {
			x           = 14,
			y           = 76,
			width       = 612,
			height      = 378,
			handleInput = true,
		})
		BindInnerCardDragToHub(pName)
		WindowSetShowing(pName, t.id == Ent.ActiveTab)
	end

	Ent.BuildSummaryPage(win .. "Page_summary")
	Ent.BuildBestiaryPage(win .. "Page_bestiary")
	Ent.BuildTarotPage(win .. "Page_tarot")
	Ent.BuildDicePage(win .. "Page_dice")
	Ent.BuildStampsPage(win .. "Page_stamps")
	Ent.BuildBardsPage(win .. "Page_bards")
	Ent.BuildEmotePage(win .. "Page_emote")
end

----------------------------------------------------------------
-- 10A. Tab 1: Adventure Summary & Combo FX Page
----------------------------------------------------------------
function Ent.BuildSummaryPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local hero = page .. "HeroCard"
	UI.CreateCard(page, hero, { x = 12, y = 12, width = 588, height = 74 })
	BindInnerCardDragToHub(hero)

	UI.CreateIconButton(hero, hero .. "Icon", {
		x      = 12,
		y      = 11,
		width  = 52,
		height = 52,
		style  = "active",
	})
	ApplyTileArtToIconButton(hero .. "Icon", 3823, 0)

	UI.CreateLabel(hero, hero .. "RankBadge", {
		text      = "RANK C",
		x         = 76,
		y         = 10,
		width     = 140,
		height    = 28,
		fontScale = 1.05,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateLabel(hero, hero .. "RankTitle", {
		text      = "旅立ちの冒険者",
		x         = 212,
		y         = 13,
		width     = 360,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextPrimary,
	})

	UI.CreateGauge(hero, hero .. "CompGauge", {
		x         = 76,
		y         = 44,
		width     = 498,
		height    = 18,
		leftText  = "コレクション総合達成率 (図鑑＋名所スタンプ＋実績)",
		rightText = "0 / 48",
		fillColor = { r = 56, g = 189, b = 248, a = 0.95 },
	})

	local cardDefs = {
		{ id = "Combo",  title = "最大コンボ / 現在連撃" },
		{ id = "Dealt",  title = "累計与ダメージ / 最大単発" },
		{ id = "Gold",   title = "セッション獲得ゴールド収支" },
		{ id = "Pace",   title = "時給換算ペース / 稼働時間" },
		{ id = "Taken",  title = "モンスター図鑑 / 神引き鑑定数" },
		{ id = "Trophy", title = "名所スタンプ / 解除済み実績" },
	}
	for i, cd in ipairs(cardDefs) do
		local col = (i - 1) % 2
		local row = math.floor((i - 1) / 2)
		local cName = page .. "Stat_" .. cd.id
		UI.CreateCard(page, cName, {
			x      = 12 + col * 298,
			y      = 96 + row * 74,
			width  = 290,
			height = 66,
		})
		BindInnerCardDragToHub(cName)

		UI.CreateLabel(cName, cName .. "Lbl", {
			text      = cd.title,
			x         = 12,
			y         = 8,
			width     = 266,
			height    = 18,
			fontScale = 0.74,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})
		UI.CreateLabel(cName, cName .. "Val", {
			text      = "--",
			x         = 12,
			y         = 30,
			width     = 266,
			height    = 24,
			fontScale = 0.86,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})
	end

	UI.CreateButton(page, page .. "BtnToggleCombo", {
		text    = "コンボ演出: ON",
		x       = 12,
		y       = 330,
		width   = 138,
		height  = 34,
		style   = "success",
		tooltip = "連続攻撃ヒット時に画面脇へコンボカウンターを表示する機能を ON/OFF します",
		onClick = function()
			Ent.ComboFXEnabled = not Ent.ComboFXEnabled
			if not Ent.ComboFXEnabled and DoesWindowNameExist(Ent.ComboBannerName) then
				WindowSetShowing(Ent.ComboBannerName, false)
			end
			Ent.SaveSettings()
			Ent.RefreshSummaryTab()
		end,
	})

	UI.CreateButton(page, page .. "BtnOverheadSummary", {
		text    = "頭上に戦果表示 (自分のみ)",
		x       = 156,
		y       = 330,
		width   = 176,
		height  = 34,
		style   = "primary",
		tooltip = "現在のランク・最大コンボ・獲得GPを自分の画面の頭上にのみプレビュー表示します（周囲には発言されません）",
		onClick = function()
			local rk = Ent.ComputeAdventureRank()
			if WindowUtils and WindowUtils.SendOverheadText then
				WindowUtils.SendOverheadText(
					W(string.format("[本日の戦果: ランク%s | 最大%dHIT | +%sgp]", rk, Ent.MaxCombo, FormatInt(Ent.GoldGained))),
					1266,
					true
				)
			end
		end,
	})

	UI.CreateButton(page, page .. "BtnLogSummary", {
		text    = "システムログに出力",
		x       = 338,
		y       = 330,
		width   = 140,
		height  = 34,
		style   = "default",
		tooltip = "本日の詳細な冒険リザルトをチャットウィンドウのシステムログ欄に出力します",
		onClick = function()
			local rk, rTitle = Ent.ComputeAdventureRank()
			local bCnt = Ent.CountBestiaryDiscovered()
			if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
				WindowUtils.ChatPrint(
					W(string.format(
						"[冒険リザルト] ランク %s (%s) | 与ダメ:%s (最大%d / %dHIT) | 獲得GP:+%s | 図鑑:%d/24 | 生還:%d回",
						rk, rTitle, FormatInt(Ent.TotalDamageDealt), Ent.MaxSingleHit, Ent.MaxCombo, FormatInt(Ent.GoldGained), bCnt, Ent.NearDeathSaves
					)),
					SystemData.ChatLogFilters.SYSTEM
				)
			end
		end,
	})

	UI.CreateButton(page, page .. "BtnResetSession", {
		text    = "記録リセット",
		x       = 484,
		y       = 330,
		width   = 116,
		height  = 34,
		style   = "danger",
		tooltip = "今回のセッションの戦闘数値・ゴールド収支・経過時間を0から計測し直します（図鑑・スタンプ・実績は消えません）",
		onClick = function()
			Ent.SessionStartSec  = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
			local ps = WindowData and WindowData.PlayerStatus
			Ent.InitialGold      = ps and tonumber(ps.Gold) or nil
			Ent.GoldGained       = 0
			Ent.CurrentCombo     = 0
			Ent.MaxCombo         = 0
			Ent.ComboDamage      = 0
			Ent.ComboTimer       = 0
			Ent.TotalDamageDealt = 0
			Ent.TotalDamageTaken = 0
			Ent.MaxSingleHit     = 0
			Ent.NearDeathSaves   = 0
			Ent.RefreshSummaryTab()
		end,
	})
end

function Ent.RefreshSummaryTab()
	local win = Ent.WindowName
	local page = win .. "Page_summary"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local rk, rTitle, rCol = Ent.ComputeAdventureRank()
	local hero = page .. "HeroCard"
	UI.SetText(hero .. "RankBadge", "RANK " .. rk, rCol)
	UI.SetText(hero .. "RankTitle", rTitle, theme.TextPrimary)

	local bCnt, bMaster = Ent.CountBestiaryDiscovered()
	local stampsCnt = Ent.CountUnlockedStamps()
	local achCnt    = Ent.CountUnlockedAchievements()
	local totalDone = bCnt + stampsCnt + achCnt
	local totalMax  = #Ent.BestiaryCatalog + #Ent.Landmarks + #Ent.Achievements
	UI.UpdateGauge(
		hero .. "CompGauge",
		totalDone,
		totalMax,
		string.format("%d / %d (%d%%)", totalDone, totalMax, math.floor((totalDone * 100) / math.max(1, totalMax) + 0.5)),
		rCol
	)

	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local elapsed = math.max(1, now - (Ent.SessionStartSec or 0))
	local gph = math.floor((Ent.GoldGained * 3600) / elapsed + 0.5)
	local curGold = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.Gold)) or 0

	UI.SetText(page .. "Stat_ComboVal",  string.format("%d HIT  (現在: %d HIT)", Ent.MaxCombo, Ent.CurrentCombo), { r = 250, g = 204, b = 21 })
	UI.SetText(page .. "Stat_DealtVal",  string.format("%s dmg  (最大単発: %d)", FormatInt(Ent.TotalDamageDealt), Ent.MaxSingleHit), theme.TextPrimary)
	UI.SetText(page .. "Stat_GoldVal",   string.format("+%s gp  (所持: %s)", FormatInt(Ent.GoldGained), FormatInt(curGold)), { r = 52, g = 211, b = 153 })
	UI.SetText(page .. "Stat_PaceVal",   string.format("%s gp/h  (%s)", FormatInt(gph), FormatDuration(elapsed)), theme.TextAccent)
	UI.SetText(page .. "Stat_TakenVal",  string.format("図鑑 %d/24 (討伐%d) | 神引き %d件", bCnt, bMaster, #Ent.LegendaryHistory), { r = 56, g = 189, b = 248 })
	UI.SetText(page .. "Stat_TrophyVal", string.format("名所 %d/%d  |  実績 %d/%d", stampsCnt, #Ent.Landmarks, achCnt, #Ent.Achievements), { r = 250, g = 204, b = 21 })

	UI.SetButtonStyle(
		page .. "BtnToggleCombo",
		Ent.ComboFXEnabled and "success" or "default",
		Ent.ComboFXEnabled and "コンボ演出: ON" or "コンボ演出: OFF"
	)
end

----------------------------------------------------------------
-- 10B. Tab 2: Monster Bestiary & Legendary Loot Spotlight Page
----------------------------------------------------------------
function Ent.BuildBestiaryPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	-- Sub-Mode & Profile Storage Mode Header Controls
	UI.CreateButton(page, page .. "BtnModeMonsters", {
		text    = "◆ モンスター図鑑 (0/24)",
		x       = 12,
		y       = 10,
		width   = 176,
		height  = 28,
		style   = "primary",
		tooltip = "ブリタニアを代表する24種のモンスター図鑑を表示します（ターゲットや戦闘・死体確認で自動登録）",
		onClick = function()
			Ent.BestiarySubMode = "monsters"
			Ent.RefreshBestiaryTab()
		end,
	})

	UI.CreateButton(page, page .. "BtnModeLoot", {
		text    = "★ 神引き戦利品 (0)",
		x       = 192,
		y       = 10,
		width   = 146,
		height  = 28,
		style   = "default",
		tooltip = "神引き鑑定スポットライトが検知したアーティファクト・高強度マジック装備の履歴を表示します",
		onClick = function()
			Ent.BestiarySubMode = "loot"
			Ent.RefreshBestiaryTab()
		end,
	})

	UI.CreateButton(page, page .. "BtnSaveMode", {
		text    = "保存: 共有(引継)",
		x       = 342,
		y       = 10,
		width   = 118,
		height  = 28,
		style   = "success",
		tooltip = "【プロファイルコピー対応】\n・共有(引継): 別キャラへプロファイルフォルダをコピーした際、図鑑達成状況もそのまま引き継ぎます\n・キャラ別(独立): プロファイルをコピーしてもキャラIDごとに独立して0から図鑑埋めを楽しめます",
		onClick = function()
			Ent.BestiarySaveMode = (Ent.BestiarySaveMode == "shared") and "char" or "shared"
			Ent.LoadBestiaryData()
			Ent.SaveSettings()
			Ent.RefreshBestiaryTab()
		end,
	})

	UI.CreateButton(page, page .. "BtnPageSwitch", {
		text    = "頁 1/4 ▸",
		x       = 464,
		y       = 10,
		width   = 68,
		height  = 28,
		style   = "default",
		tooltip = "図鑑ページを切り替えます（全4ページ・24種）",
		onClick = function()
			Ent.BestiaryPage = (Ent.BestiaryPage % 4) + 1
			Ent.RefreshBestiaryTab()
		end,
	})

	UI.CreateButton(page, page .. "BtnResetBestiary", {
		text    = "初期化",
		x       = 536,
		y       = 10,
		width   = 64,
		height  = 28,
		style   = "danger",
		tooltip = "ホットバーやウィンドウ配置を一切壊さず、現在選択中のモンスター図鑑データだけを0にリセットします（2段階確認つき）",
		onClick = function()
			local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
			if Ent.BestiaryResetPending and now <= Ent.BestiaryResetExpire then
				Ent.BestiaryResetPending = false
				Ent.ResetActiveBestiaryData()
			else
				Ent.BestiaryResetPending = true
				Ent.BestiaryResetExpire  = now + 4.0
				Ent.RefreshBestiaryTab()
			end
		end,
	})

	-- 6 Pooled Rows for Monsters or Legendary Loot
	for r = 1, 6 do
		local rowCard = page .. "BestiaryRow" .. r
		UI.CreateCard(page, rowCard, {
			x      = 12,
			y      = 46 + (r - 1) * 53,
			width  = 588,
			height = 48,
		})
		BindInnerCardDragToHub(rowCard)

		UI.CreateIconButton(rowCard, rowCard .. "Icon", {
			x      = 6,
			y      = 4,
			width  = 40,
			height = 40,
			style  = "active",
		})

		UI.CreateLabel(rowCard, rowCard .. "Badge", {
			text      = "[未発見]",
			x         = 52,
			y         = 6,
			width     = 96,
			height    = 18,
			fontScale = 0.74,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateLabel(rowCard, rowCard .. "Title", {
			text      = "--",
			x         = 150,
			y         = 5,
			width     = 342,
			height    = 20,
			fontScale = 0.80,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		UI.CreateLabel(rowCard, rowCard .. "Desc", {
			text      = "--",
			x         = 52,
			y         = 26,
			width     = 440,
			height    = 18,
			fontScale = 0.72,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateButton(rowCard, rowCard .. "BtnAct", {
			text    = "★ 生息地",
			x       = 498,
			y       = 10,
			width   = 80,
			height  = 28,
			style   = "primary",
			tooltip = "このモンスターの主な生息ダンジョンをワールドマップの目的地ナビに設定します",
			onClick = function() end,
		})
	end
end

function Ent.RefreshBestiaryTab()
	local page = Ent.WindowName .. "Page_bestiary"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local bCnt = Ent.CountBestiaryDiscovered()
	UI.SetButtonStyle(
		page .. "BtnModeMonsters",
		(Ent.BestiarySubMode == "monsters") and "primary" or "default",
		string.format("◆ モンスター図鑑 (%d/%d)", bCnt, #Ent.BestiaryCatalog)
	)
	UI.SetButtonStyle(
		page .. "BtnModeLoot",
		(Ent.BestiarySubMode == "loot") and "primary" or "default",
		string.format("★ 神引き戦利品 (%d)", #Ent.LegendaryHistory)
	)
	UI.SetButtonStyle(
		page .. "BtnSaveMode",
		(Ent.BestiarySaveMode == "shared") and "success" or "warning",
		(Ent.BestiarySaveMode == "shared") and "保存: 共有(引継)" or "保存: キャラ別"
	)
	UI.SetButtonStyle(
		page .. "BtnPageSwitch",
		"default",
		string.format("頁 %d/4 ▸", Ent.BestiaryPage)
	)

	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local isConfirm = Ent.BestiaryResetPending and now <= Ent.BestiaryResetExpire
	UI.SetButtonStyle(
		page .. "BtnResetBestiary",
		isConfirm and "warning" or "danger",
		isConfirm and "本当に?" or "初期化"
	)

	if Ent.BestiarySubMode == "monsters" then
		local offset = (Ent.BestiaryPage - 1) * 6
		for r = 1, 6 do
			local rowCard = page .. "BestiaryRow" .. r
			local idx = offset + r
			local m = Ent.BestiaryCatalog[idx]
			if m then
				WindowSetShowing(rowCard, true)
				local lv = tonumber(Ent.BestiaryState[idx]) or 0
				ApplyTileArtToIconButton(rowCard .. "Icon", m.tile, (lv > 0) and m.hue or 900)

				local badgeTxt = "○ 未遭遇"
				local badgeCol = theme.TextSecondary
				if lv >= 3 then
					badgeTxt = "★★★ MASTER"
					badgeCol = { r = 250, g = 204, b = 21 }
				elseif lv == 2 then
					badgeTxt = "★★☆ 交戦済"
					badgeCol = { r = 56, g = 189, b = 248 }
				elseif lv == 1 then
					badgeTxt = "★☆☆ 発見済"
					badgeCol = { r = 52, g = 211, b = 153 }
				end

				UI.SetText(rowCard .. "Badge", badgeTxt, badgeCol)
				UI.SetText(
					rowCard .. "Title",
					string.format("#%02d  %s", idx, m.name),
					(lv > 0) and theme.TextPrimary or theme.TextSecondary
				)
				UI.SetText(
					rowCard .. "Desc",
					(lv > 0) and (m.lore .. " 【生息: " .. m.spot.name .. "】") or ("未発見モンスター（生息ヒント: " .. m.spot.name .. " 周辺でターゲットすると登録）"),
					theme.TextSecondary
				)
				WindowSetShowing(rowCard .. "BtnAct", true)
				UI.SetButtonStyle(rowCard .. "BtnAct", "primary", "★ 生息地")
				if UI.Buttons[rowCard .. "BtnAct"] then
					UI.Buttons[rowCard .. "BtnAct"].onClick = function()
						Ent.SetMapNavigation(m.spot.x, m.spot.y, m.spot.facet, m.spot.name)
					end
				end
			else
				WindowSetShowing(rowCard, false)
			end
		end
	else
		-- Legendary Loot Spotlight History
		for r = 1, 6 do
			local rowCard = page .. "BestiaryRow" .. r
			local item = Ent.LegendaryHistory[r]
			WindowSetShowing(rowCard, true)
			if item then
				ApplyTileArtToIconButton(rowCard .. "Icon", item.tile, item.hue)
				UI.SetText(rowCard .. "Badge", "★ 神引き", { r = 250, g = 204, b = 21 })
				UI.SetText(rowCard .. "Title", item.name .. "  [" .. item.tier .. "]", { r = 250, g = 204, b = 21 })
				UI.SetText(rowCard .. "Desc", string.format("鑑定スコア: %d pts  |  特徴: %s", item.score, item.note), theme.TextPrimary)
				WindowSetShowing(rowCard .. "BtnAct", true)
				UI.SetButtonStyle(rowCard .. "BtnAct", "success", "頭上自慢")
				if UI.Buttons[rowCard .. "BtnAct"] then
					UI.Buttons[rowCard .. "BtnAct"].onClick = function()
						if WindowUtils and WindowUtils.SendOverheadText then
							WindowUtils.SendOverheadText(
								W(string.format("[★神引き鑑定: %s (%s)]", item.name, item.note)),
								1266,
								true
							)
						end
					end
				end
			else
				ApplyTileArtToIconButton(rowCard .. "Icon", 3823, 0)
				UI.SetText(rowCard .. "Badge", string.format("履歴 #%d", r), theme.TextSecondary)
				UI.SetText(rowCard .. "Title", "-- 神引きアイテム待機中 --", theme.TextSecondary)
				UI.SetText(rowCard .. "Desc", "アーティファクト・特効武器・高強度マジック装備にカーソルを合わせると自動鑑定されます", theme.TextSecondary)
				WindowSetShowing(rowCard .. "BtnAct", false)
			end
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
		width     = 560,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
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
-- 10D. Tab 4: Tavern Casino (Dice Board + High/Low + 3-Reel Slots + Memory Match)
----------------------------------------------------------------
function Ent.BuildDicePage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	-- Left Pane: Real UO Dice Roll Auto-Leaderboard
	local left = page .. "BoardCard"
	UI.CreateCard(page, left, { x = 12, y = 12, width = 292, height = 352 })
	BindInnerCardDragToHub(left)

	UI.CreateLabel(left, left .. "Title", {
		text      = "♦ 酒場ダイス出目ボード (自動検出)",
		x         = 10,
		y         = 10,
		width     = 272,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateLabel(left, left .. "Sub", {
		text      = "周囲のUO公式サイコロ発言を自動集計します",
		x         = 10,
		y         = 30,
		width     = 272,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	for r = 1, 6 do
		local rCard = left .. "Row" .. r
		UI.CreateCard(left, rCard, {
			x      = 10,
			y      = 54 + (r - 1) * 38,
			width  = 272,
			height = 34,
		})
		BindInnerCardDragToHub(rCard)

		UI.CreateLabel(rCard, rCard .. "Text", {
			text      = string.format("#%d  -- 待機中 --", r),
			x         = 8,
			y         = 7,
			width     = 256,
			height    = 20,
			fontScale = 0.74,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})
	end

	UI.CreateButton(left, left .. "BtnRoll", {
		text    = "♦ サイコロを振る",
		x       = 10,
		y       = 292,
		width   = 176,
		height  = 48,
		style   = "primary",
		tooltip = "カバン内に実物の『サイコロとカップ』があれば使用し、無い場合はローカル2d6試振を行います",
		onClick = function()
			Ent.RollBackpackOrVirtualDice()
		end,
	})

	UI.CreateButton(left, left .. "BtnClear", {
		text    = "クリア",
		x       = 192,
		y       = 292,
		width   = 90,
		height  = 48,
		style   = "default",
		tooltip = "ダイス集計履歴をクリアします",
		onClick = function()
			Ent.DiceEntries = {}
			Ent.RefreshDiceTab()
		end,
	})

	-- Right Pane: 3-in-1 Tavern Mini-Game Board (High & Low / 3-Reel Slots / Relic Memory Match)
	local right = page .. "CasinoCard"
	UI.CreateCard(page, right, { x = 312, y = 12, width = 288, height = 352 })
	BindInnerCardDragToHub(right)

	-- 3 Mini-Game Mode Buttons
	local gModes = {
		{ id = "highlow", label = "♦ H&L勝負" },
		{ id = "slots",   label = "★ スロット" },
		{ id = "memory",  label = "■ 絵合わせ" },
	}
	for idx, gm in ipairs(gModes) do
		local mId = gm.id
		UI.CreateButton(right, right .. "Mode_" .. mId, {
			text    = gm.label,
			x       = 10 + (idx - 1) * 90,
			y       = 8,
			width   = 86,
			height  = 24,
			style   = (mId == Ent.CasinoGameMode) and "primary" or "default",
			onClick = function()
				Ent.CasinoGameMode = mId
				if mId == "memory" and #Ent.MemoryCards ~= 8 then
					Ent.InitMemoryMatchBoard()
				end
				Ent.RefreshDiceTab()
			end,
		})
	end

	UI.CreateLabel(right, right .. "Chips", {
		text      = "所持チップ: 1,000 枚 (最高 0連勝)",
		x         = 12,
		y         = 36,
		width     = 264,
		height    = 18,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 52, g = 211, b = 153 },
	})

	-- Sub-Panel 1: High & Low
	local hlPane = right .. "PaneHL"
	UI.CreateCard(right, hlPane, { x = 8, y = 58, width = 272, height = 284 })
	BindInnerCardDragToHub(hlPane)

	UI.CreateIconButton(hlPane, hlPane .. "DiceIcon", { x = 12, y = 12, width = 48, height = 48, style = "active" })
	ApplyTileArtToIconButton(hlPane .. "DiceIcon", 4007, 0)

	UI.CreateLabel(hlPane, hlPane .. "RollBig", {
		text      = "出目合計: 7  [3 + 4]",
		x         = 68,
		y         = 10,
		width     = 194,
		height    = 24,
		fontScale = 0.88,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateLabel(hlPane, hlPane .. "StreakLbl", {
		text      = "現在 0 連勝中  (賭け: 100枚)",
		x         = 68,
		y         = 36,
		width     = 194,
		height    = 18,
		fontScale = 0.74,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	for idx, bVal in ipairs({ 50, 100, 250 }) do
		UI.CreateButton(hlPane, hlPane .. "Bet_" .. bVal, {
			text    = "賭 " .. tostring(bVal),
			x       = 10 + (idx - 1) * 86,
			y       = 68,
			width   = 80,
			height  = 24,
			style   = (bVal == Ent.TavernBet) and "primary" or "default",
			onClick = function()
				Ent.TavernBet = bVal
				Ent.RefreshDiceTab()
			end,
		})
	end

	UI.CreateButton(hlPane, hlPane .. "BtnHigh", {
		text    = "▲ HIGH\n(8〜12・2倍)",
		x       = 10,
		y       = 100,
		width   = 80,
		height  = 52,
		style   = "primary",
		onClick = function() Ent.PlayHighLow("high") end,
	})
	UI.CreateButton(hlPane, hlPane .. "BtnSeven", {
		text    = "★ SEVEN\n(7ピタ・4倍)",
		x       = 96,
		y       = 100,
		width   = 80,
		height  = 52,
		style   = "warning",
		onClick = function() Ent.PlayHighLow("seven") end,
	})
	UI.CreateButton(hlPane, hlPane .. "BtnLow", {
		text    = "▼ LOW\n(2〜6・2倍)",
		x       = 182,
		y       = 100,
		width   = 80,
		height  = 52,
		style   = "success",
		onClick = function() Ent.PlayHighLow("low") end,
	})

	UI.CreateLabel(hlPane, hlPane .. "ResultMsg", {
		text      = Ent.TavernLastMsg,
		x         = 10,
		y         = 162,
		width     = 252,
		height    = 110,
		fontScale = 0.74,
		wordWrap  = true,
		color     = theme.TextPrimary,
	})

	-- Sub-Panel 2: 3-Reel Britannia Slot Machine
	local slPane = right .. "PaneSlots"
	UI.CreateCard(right, slPane, { x = 8, y = 58, width = 272, height = 284 })
	BindInnerCardDragToHub(slPane)

	for r = 1, 3 do
		local rBox = slPane .. "Reel" .. r
		UI.CreateCard(slPane, rBox, {
			x      = 10 + (r - 1) * 86,
			y      = 10,
			width  = 80,
			height = 92,
		})
		BindInnerCardDragToHub(rBox)

		UI.CreateIconButton(rBox, rBox .. "Icon", {
			x      = 16,
			y      = 8,
			width  = 48,
			height = 48,
			style  = "active",
		})
		ApplyTileArtToIconButton(rBox .. "Icon", 8406, 1266)

		UI.CreateLabel(rBox, rBox .. "Lbl", {
			text      = "★ 黄金竜",
			x         = 4,
			y         = 62,
			width     = 72,
			height    = 20,
			align     = "center",
			fontScale = 0.72,
			wordWrap  = false,
			color     = { r = 250, g = 204, b = 21 },
		})
	end

	UI.CreateButton(slPane, slPane .. "BtnSpin", {
		text    = "★ スロットを回す！ (賭けチップ消費)",
		x       = 10,
		y       = 112,
		width   = 252,
		height  = 42,
		style   = "warning",
		tooltip = "3つのリールをスピンします！3つ揃いで最大15倍、2つペアでも2〜3倍配当！",
		onClick = function()
			Ent.SpinSlotMachine()
		end,
	})

	UI.CreateLabel(slPane, slPane .. "PayTable", {
		text      = "【配当】竜3揃:15倍 / 財宝3揃:8倍 / 真珠3揃:6倍 / ペア:2〜3倍",
		x         = 10,
		y         = 162,
		width     = 252,
		height    = 20,
		fontScale = 0.70,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateLabel(slPane, slPane .. "SlotMsg", {
		text      = Ent.SlotLastMsg,
		x         = 10,
		y         = 188,
		width     = 252,
		height    = 84,
		fontScale = 0.74,
		wordWrap  = true,
		color     = theme.TextPrimary,
	})

	-- Sub-Panel 3: Britannia Relic Memory Match (4x2 Grid)
	local mmPane = right .. "PaneMemory"
	UI.CreateCard(right, mmPane, { x = 8, y = 58, width = 272, height = 284 })
	BindInnerCardDragToHub(mmPane)

	for i = 1, 8 do
		local col = (i - 1) % 4
		local row = math.floor((i - 1) / 4)
		local mSlot = mmPane .. "Card" .. i
		local idxCopy = i
		UI.CreateIconButton(mmPane, mSlot, {
			x       = 12 + col * 64,
			y       = 12 + row * 68,
			width   = 56,
			height  = 58,
			style   = "default",
			tooltip = "クリックで秘宝カードをめくります",
			onClick = function()
				Ent.OnMemoryCardClick(idxCopy)
			end,
		})
	end

	UI.CreateButton(mmPane, mmPane .. "BtnResetMem", {
		text    = "■ シャッフルして新しく始める",
		x       = 12,
		y       = 154,
		width   = 248,
		height  = 30,
		style   = "primary",
		onClick = function()
			Ent.InitMemoryMatchBoard()
			Ent.RefreshDiceTab()
		end,
	})

	UI.CreateLabel(mmPane, mmPane .. "MemMsg", {
		text      = Ent.MemoryLastMsg,
		x         = 12,
		y         = 192,
		width     = 248,
		height    = 80,
		fontScale = 0.74,
		wordWrap  = true,
		color     = theme.TextPrimary,
	})
end

function Ent.RefreshDiceTab()
	local page = Ent.WindowName .. "Page_dice"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	-- Left Dice Leaderboard
	local left = page .. "BoardCard"
	local maxTotal = 0
	for i = 1, math.min(6, #Ent.DiceEntries) do
		if Ent.DiceEntries[i].total > maxTotal then
			maxTotal = Ent.DiceEntries[i].total
		end
	end

	for r = 1, 6 do
		local rCard = left .. "Row" .. r
		local e = Ent.DiceEntries[r]
		if e then
			local isTop = (e.total == maxTotal and maxTotal > 0)
			local crown = isTop and "★ " or ""
			UI.SetText(
				rCard .. "Text",
				string.format("%s%s : [%d+%d=%d] %s", crown, e.name, e.d1, e.d2, e.total, e.hand),
				isTop and { r = 250, g = 204, b = 21 } or theme.TextPrimary
			)
		else
			UI.SetText(rCard .. "Text", string.format("#%d  -- ダイスロール待機中 --", r), theme.TextSecondary)
		end
	end

	-- Right Mini-Game Switcher
	local right = page .. "CasinoCard"
	UI.SetButtonStyle(right .. "Mode_highlow", (Ent.CasinoGameMode == "highlow") and "primary" or "default", "♦ H&L勝負")
	UI.SetButtonStyle(right .. "Mode_slots",   (Ent.CasinoGameMode == "slots") and "primary" or "default",   "★ スロット")
	UI.SetButtonStyle(right .. "Mode_memory",  (Ent.CasinoGameMode == "memory") and "primary" or "default",  "■ 絵合わせ")

	UI.SetText(
		right .. "Chips",
		string.format("所持チップ: %s 枚 (H&L最高 %d連勝)", FormatInt(Ent.TavernChips), Ent.TavernBestStreak),
		{ r = 52, g = 211, b = 153 }
	)

	local hlPane = right .. "PaneHL"
	local slPane = right .. "PaneSlots"
	local mmPane = right .. "PaneMemory"
	WindowSetShowing(hlPane, Ent.CasinoGameMode == "highlow")
	WindowSetShowing(slPane, Ent.CasinoGameMode == "slots")
	WindowSetShowing(mmPane, Ent.CasinoGameMode == "memory")

	if Ent.CasinoGameMode == "highlow" then
		UI.SetText(
			hlPane .. "RollBig",
			string.format("出目合計: %d  [%d + %d]", Ent.TavernBaseRoll, Ent.TavernDie1, Ent.TavernDie2),
			{ r = 250, g = 204, b = 21 }
		)
		UI.SetText(
			hlPane .. "StreakLbl",
			string.format("現在 %d 連勝中  (賭け: %d枚)", Ent.TavernStreak, Ent.TavernBet),
			theme.TextSecondary
		)
		for _, bVal in ipairs({ 50, 100, 250 }) do
			UI.SetButtonStyle(hlPane .. "Bet_" .. bVal, (bVal == Ent.TavernBet) and "primary" or "default", "賭 " .. tostring(bVal))
		end
		UI.SetText(hlPane .. "ResultMsg", Ent.TavernLastMsg, theme.TextPrimary)
	elseif Ent.CasinoGameMode == "slots" then
		for r = 1, 3 do
			local sym = Ent.SlotSymbols[Ent.SlotReelIdx[r] or 1] or Ent.SlotSymbols[1]
			local rBox = slPane .. "Reel" .. r
			ApplyTileArtToIconButton(rBox .. "Icon", sym.tile, sym.hue)
			UI.SetText(rBox .. "Lbl", sym.name, { r = 250, g = 204, b = 21 })
		end
		UI.SetButtonStyle(
			slPane .. "BtnSpin",
			(Ent.SlotSpinTimer > 0) and "default" or "warning",
			(Ent.SlotSpinTimer > 0) and "★ 回転中... ★" or string.format("★ スロットを回す！ (賭け: %d枚)", Ent.TavernBet)
		)
		UI.SetText(slPane .. "SlotMsg", Ent.SlotLastMsg, theme.TextPrimary)
	elseif Ent.CasinoGameMode == "memory" then
		if #Ent.MemoryCards ~= 8 then
			Ent.InitMemoryMatchBoard()
		end
		for i = 1, 8 do
			local c = Ent.MemoryCards[i]
			local mSlot = mmPane .. "Card" .. i
			if c and (c.state == "open" or c.state == "matched") then
				ApplyTileArtToIconButton(mSlot, c.tile, c.hue)
			else
				ApplyTileArtToIconButton(mSlot, 4084, 1154) -- Face-down mystery book/card icon
			end
		end
		UI.SetText(
			mmPane .. "MemMsg",
			string.format("手数: %d回  |  ペア達成: %d / 4\n%s", Ent.MemoryMoves, Ent.MemoryMatches, Ent.MemoryLastMsg),
			theme.TextPrimary
		)
	end
end

----------------------------------------------------------------
-- 10E. Tab 5: Britannia Landmarks Stamp Book & Achievements
----------------------------------------------------------------
function Ent.BuildStampsPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	UI.CreateButton(page, page .. "BtnModeStamps", {
		text    = "■ ブリタニア名所スタンプ帳",
		x       = 12,
		y       = 10,
		width   = 236,
		height  = 28,
		style   = "primary",
		onClick = function()
			Ent.StampSubMode = "stamps"
			Ent.StampPage = 1
			Ent.RefreshStampsTab()
		end,
	})

	UI.CreateButton(page, page .. "BtnModeAchieves", {
		text    = "★ プレイ実績トロフィー",
		x       = 254,
		y       = 10,
		width   = 216,
		height  = 28,
		style   = "default",
		onClick = function()
			Ent.StampSubMode = "achievements"
			Ent.StampPage = 1
			Ent.RefreshStampsTab()
		end,
	})

	UI.CreateButton(page, page .. "BtnPageSwitch", {
		text    = "ページ 1/2 ▸",
		x       = 478,
		y       = 10,
		width   = 122,
		height  = 28,
		style   = "default",
		onClick = function()
			Ent.StampPage = (Ent.StampPage == 1) and 2 or 1
			Ent.RefreshStampsTab()
		end,
	})

	for r = 1, 6 do
		local rowCard = page .. "ItemRow" .. r
		UI.CreateCard(page, rowCard, {
			x      = 12,
			y      = 46 + (r - 1) * 53,
			width  = 588,
			height = 48,
		})
		BindInnerCardDragToHub(rowCard)

		UI.CreateLabel(rowCard, rowCard .. "Badge", {
			text      = "[未達成]",
			x         = 10,
			y         = 14,
			width     = 84,
			height    = 20,
			fontScale = 0.78,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateLabel(rowCard, rowCard .. "Title", {
			text      = "--",
			x         = 98,
			y         = 6,
			width     = 390,
			height    = 20,
			fontScale = 0.80,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		UI.CreateLabel(rowCard, rowCard .. "Desc", {
			text      = "--",
			x         = 98,
			y         = 26,
			width     = 390,
			height    = 18,
			fontScale = 0.72,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateButton(rowCard, rowCard .. "BtnNav", {
			text    = "★ ナビ",
			x       = 496,
			y       = 10,
			width   = 82,
			height  = 28,
			style   = "primary",
			tooltip = "この名所の座標をワールドマップの目的地ナビに設定します",
			onClick = function() end,
		})
	end
end

function Ent.RefreshStampsTab()
	local page = Ent.WindowName .. "Page_stamps"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local sCnt = Ent.CountUnlockedStamps()
	local aCnt = Ent.CountUnlockedAchievements()

	UI.SetButtonStyle(
		page .. "BtnModeStamps",
		(Ent.StampSubMode == "stamps") and "primary" or "default",
		string.format("■ 名所スタンプ帳 (%d/%d)", sCnt, #Ent.Landmarks)
	)
	UI.SetButtonStyle(
		page .. "BtnModeAchieves",
		(Ent.StampSubMode == "achievements") and "primary" or "default",
		string.format("★ 実績トロフィー (%d/%d)", aCnt, #Ent.Achievements)
	)
	UI.SetButtonStyle(
		page .. "BtnPageSwitch",
		"default",
		string.format("ページ %d/2 ▸", Ent.StampPage)
	)

	local offset = (Ent.StampPage - 1) * 6
	for r = 1, 6 do
		local rowCard = page .. "ItemRow" .. r
		local idx = offset + r
		if Ent.StampSubMode == "stamps" then
			local lm = Ent.Landmarks[idx]
			if lm then
				WindowSetShowing(rowCard, true)
				local done = Ent.UnlockedStamps[lm.id] == true
				UI.SetText(
					rowCard .. "Badge",
					done and "★ 押印済" or "○ 未踏破",
					done and { r = 52, g = 211, b = 153 } or theme.TextSecondary
				)
				UI.SetText(
					rowCard .. "Title",
					string.format("%s  (%d, %d)", lm.name, lm.x, lm.y),
					done and { r = 250, g = 204, b = 21 } or theme.TextPrimary
				)
				UI.SetText(rowCard .. "Desc", lm.desc, theme.TextSecondary)
				WindowSetShowing(rowCard .. "BtnNav", true)
				if UI.Buttons[rowCard .. "BtnNav"] then
					UI.Buttons[rowCard .. "BtnNav"].onClick = function()
						Ent.SetMapNavigation(lm.x, lm.y, lm.facet, lm.name)
					end
				end
			else
				WindowSetShowing(rowCard, false)
			end
		else
			local ac = Ent.Achievements[idx]
			if ac then
				WindowSetShowing(rowCard, true)
				local done = Ent.UnlockedAchieves[ac.id] == true
				UI.SetText(
					rowCard .. "Badge",
					done and "★ 解除済" or "○ 未解除",
					done and { r = 250, g = 204, b = 21 } or theme.TextSecondary
				)
				UI.SetText(
					rowCard .. "Title",
					ac.name,
					done and { r = 52, g = 211, b = 153 } or theme.TextPrimary
				)
				UI.SetText(rowCard .. "Desc", ac.desc, theme.TextSecondary)
				WindowSetShowing(rowCard .. "BtnNav", false)
			else
				WindowSetShowing(rowCard, false)
			end
		end
	end
end

----------------------------------------------------------------
-- 10F. Tab 6: Bard's Jukebox, Companion Familiar & Real Pet Talk
----------------------------------------------------------------
function Ent.BuildBardsPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	-- Upper Card: Bard's Jukebox & Real Instrument Jam Pad
	local jCard = page .. "JukeboxCard"
	UI.CreateCard(page, jCard, { x = 12, y = 10, width = 588, height = 166 })
	BindInnerCardDragToHub(jCard)

	UI.CreateLabel(jCard, jCard .. "Title", {
		text      = "♪ 吟遊詩人ジュークボックス ＆ 実物楽器セッションパッド",
		x         = 12,
		y         = 8,
		width     = 380,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateButton(jCard, jCard .. "BtnToggleBGM", {
		text    = "BGM: ON",
		x       = 402,
		y       = 6,
		width   = 86,
		height  = 24,
		style   = "success",
		tooltip = "UOクライアントのBGM再生をワンクリックで ON / OFF します",
		onClick = function()
			local snd = SystemData and SystemData.Settings and SystemData.Settings.Sound
			if snd and snd.music then
				snd.music.enabled = not (snd.music.enabled ~= false)
				if UserSettingsChanged then pcall(UserSettingsChanged) end
				Ent.RefreshBardsTab()
			end
		end,
	})

	UI.CreateButton(jCard, jCard .. "BtnToggleSE", {
		text    = "効果音: ON",
		x       = 494,
		y       = 6,
		width   = 84,
		height  = 24,
		style   = "success",
		tooltip = "UOクライアントの効果音（楽器音・戦闘音）をワンクリックで ON / OFF します",
		onClick = function()
			local snd = SystemData and SystemData.Settings and SystemData.Settings.Sound
			if snd and snd.effects then
				snd.effects.enabled = not (snd.effects.enabled ~= false)
				if UserSettingsChanged then pcall(UserSettingsChanged) end
				Ent.RefreshBardsTab()
			end
		end,
	})

	-- Volume Preset Buttons
	UI.CreateLabel(jCard, jCard .. "VolLbl", {
		text      = "BGM音量:",
		x         = 12,
		y         = 38,
		width     = 76,
		height    = 20,
		fontScale = 0.74,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})
	for idx, pct in ipairs({ 0, 25, 50, 75, 100 }) do
		local pVal = pct
		UI.CreateButton(jCard, jCard .. "VolBGM_" .. pct, {
			text    = tostring(pct) .. "%",
			x       = 88 + (idx - 1) * 54,
			y       = 35,
			width   = 50,
			height  = 22,
			style   = "default",
			onClick = function()
				local snd = SystemData and SystemData.Settings and SystemData.Settings.Sound
				if snd and snd.music then
					snd.music.enabled = (pVal > 0)
					snd.music.volume  = pVal / 100.0
					if UserSettingsChanged then pcall(UserSettingsChanged) end
					Ent.RefreshBardsTab()
				end
			end,
		})
	end

	UI.CreateLabel(jCard, jCard .. "PlayStat", {
		text      = "セッション演奏回数: 0回",
		x         = 372,
		y         = 38,
		width     = 206,
		height    = 20,
		align     = "right",
		fontScale = 0.74,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	-- 6 Instrument Jam Buttons (with UO Instrument TileArt + Label)
	for idx, inst in ipairs(Ent.BardInstruments) do
		local iCopy = idx
		local bx = 12 + (idx - 1) * 95
		local bName = jCard .. "Inst_" .. idx
		UI.CreateCard(jCard, bName, {
			x      = bx,
			y      = 66,
			width  = 90,
			height = 90,
		})
		BindInnerCardDragToHub(bName)

		UI.CreateIconButton(bName, bName .. "Art", {
			x       = 23,
			y       = 6,
			width   = 44,
			height  = 44,
			style   = "active",
			tooltip = inst.name .. " を奏でます（カバン内に実物楽器があれば実際にUO楽器音を鳴らします！）",
			onClick = function()
				Ent.PlayBardInstrument(iCopy)
			end,
		})
		ApplyTileArtToIconButton(bName .. "Art", inst.tile, 0)

		UI.CreateButton(bName, bName .. "Btn", {
			text      = inst.name,
			x         = 4,
			y         = 56,
			width     = 82,
			height    = 28,
			fontScale = 0.70,
			style     = "primary",
			tooltip   = inst.lyric,
			onClick   = function()
				Ent.PlayBardInstrument(iCopy)
			end,
		})
	end

	-- Lower Left Card: Desktop Companion Familiar HUD
	local cCard = page .. "CompCard"
	UI.CreateCard(page, cCard, { x = 12, y = 184, width = 290, height = 182 })
	BindInnerCardDragToHub(cCard)

	UI.CreateLabel(cCard, cCard .. "Title", {
		text      = "★ デスクトップ相棒マスコット",
		x         = 12,
		y         = 8,
		width     = 266,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(cCard, cCard .. "BtnToggleComp", {
		text    = "相棒マスコット常駐: OFF",
		x       = 12,
		y       = 32,
		width   = 266,
		height  = 28,
		style   = "default",
		tooltip = "ONにすると画面上に小さな相棒マスコット（移動可能）が常駐し、HP低下・毒・重量超過・戦果に反応して喋ります",
		onClick = function()
			Ent.SetCompanionEnabled(not Ent.CompanionEnabled)
		end,
	})

	for idx, sk in ipairs(Ent.CompanionSkins) do
		local sIdx = idx
		UI.CreateButton(cCard, cCard .. "Skin_" .. idx, {
			text      = sk.name,
			x         = 12 + (idx - 1) * 67,
			y         = 66,
			width     = 64,
			height    = 26,
			fontScale = 0.72,
			style     = (idx == Ent.CompanionSkinIdx) and "primary" or "default",
			onClick   = function()
				Ent.CompanionSkinIdx = sIdx
				Ent.CompanionLastLine = sk.greet
				Ent.SaveSettings()
				Ent.RefreshBardsTab()
			end,
		})
	end

	UI.CreateGauge(cCard, cCard .. "BondGauge", {
		x         = 12,
		y         = 100,
		width     = 266,
		height    = 18,
		leftText  = "相棒Lv.1 親密度",
		rightText = "0 / 100",
		fillColor = { r = 56, g = 189, b = 248, a = 0.95 },
	})

	UI.CreateButton(cCard, cCard .. "BtnPetComp", {
		text    = "★ 相棒を撫でて会話する (+10 XP)",
		x       = 12,
		y       = 128,
		width   = 266,
		height  = 40,
		style   = "primary",
		onClick = function()
			Ent.InteractWithCompanion()
		end,
	})

	-- Lower Right Card: Real Tamed Pet Personality Talk
	local pCard = page .. "PetTalkCard"
	UI.CreateCard(page, pCard, { x = 310, y = 184, width = 290, height = 182 })
	BindInnerCardDragToHub(pCard)

	UI.CreateLabel(pCard, pCard .. "Title", {
		text      = "♥ 連れ歩きペットの頭上トーク",
		x         = 12,
		y         = 8,
		width     = 266,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 52, g = 211, b = 153 },
	})

	UI.CreateButton(pCard, pCard .. "BtnTogglePetTalk", {
		text    = "実ペット吹き出し会話: ON",
		x       = 12,
		y       = 32,
		width   = 266,
		height  = 28,
		style   = "success",
		tooltip = "連れている愛馬やペットが戦闘中・被弾時・休憩時に自分の画面にだけ見える頭上セリフを喋ります（他人のログは汚しません）",
		onClick = function()
			Ent.PetTalkEnabled = not Ent.PetTalkEnabled
			Ent.SaveSettings()
			Ent.RefreshBardsTab()
		end,
	})

	for idx, pp in ipairs(Ent.PetPersonalities) do
		local pIdx = idx
		local col = (idx - 1) % 2
		local row = math.floor((idx - 1) / 2)
		UI.CreateButton(pCard, pCard .. "Style_" .. idx, {
			text      = pp.name,
			x         = 12 + col * 136,
			y         = 66 + row * 28,
			width     = 130,
			height    = 24,
			fontScale = 0.74,
			style     = (idx == Ent.PetPersonality) and "primary" or "default",
			onClick   = function()
				Ent.PetPersonality = pIdx
				Ent.SaveSettings()
				Ent.RefreshBardsTab()
			end,
		})
	end

	UI.CreateButton(pCard, pCard .. "BtnTestPetTalk", {
		text    = "♥ 今すぐ愛馬・ペットと会話する",
		x       = 12,
		y       = 128,
		width   = 266,
		height  = 40,
		style   = "success",
		tooltip = "選択中の性格（口調）でペットのローカル頭上セリフを今すぐプレビュー再生します",
		onClick = function()
			local modes = { "idle", "combat", "victory" }
			Ent.TriggerPetTalk(modes[math.random(1, #modes)], true)
		end,
	})
end

function Ent.RefreshBardsTab()
	local page = Ent.WindowName .. "Page_bards"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local jCard = page .. "JukeboxCard"
	local snd = (SystemData and SystemData.Settings and SystemData.Settings.Sound) or {}
	local bgmOn = (snd.music and snd.music.enabled) ~= false
	local seOn  = (snd.effects and snd.effects.enabled) ~= false
	local bgmVol = math.floor(((snd.music and tonumber(snd.music.volume)) or 0.5) * 100 + 0.5)

	UI.SetButtonStyle(jCard .. "BtnToggleBGM", bgmOn and "success" or "default", bgmOn and "BGM: ON" or "BGM: OFF")
	UI.SetButtonStyle(jCard .. "BtnToggleSE",  seOn and "success" or "default",  seOn and "効果音: ON" or "効果音: OFF")
	UI.SetText(jCard .. "PlayStat", string.format("セッション演奏回数: %d回", Ent.BardPlayCount), theme.TextAccent)

	for _, pct in ipairs({ 0, 25, 50, 75, 100 }) do
		local isNear = (math.abs(bgmVol - pct) <= 12)
		UI.SetButtonStyle(jCard .. "VolBGM_" .. pct, isNear and "primary" or "default", tostring(pct) .. "%")
	end

	local cCard = page .. "CompCard"
	UI.SetButtonStyle(
		cCard .. "BtnToggleComp",
		Ent.CompanionEnabled and "success" or "default",
		Ent.CompanionEnabled and "相棒マスコット常駐: ON" or "相棒マスコット常駐: OFF"
	)
	for idx, sk in ipairs(Ent.CompanionSkins) do
		UI.SetButtonStyle(cCard .. "Skin_" .. idx, (idx == Ent.CompanionSkinIdx) and "primary" or "default", sk.name)
	end
	local lv, rem, maxRem = Ent.GetCompanionLevelInfo()
	local curSkin = Ent.CompanionSkins[Ent.CompanionSkinIdx] or Ent.CompanionSkins[1]
	UI.UpdateGauge(
		cCard .. "BondGauge",
		rem,
		maxRem,
		string.format("%s Lv.%d (%d/%d)", curSkin.fullName, lv, rem, maxRem),
		{ r = 56, g = 189, b = 248 }
	)

	local pCard = page .. "PetTalkCard"
	UI.SetButtonStyle(
		pCard .. "BtnTogglePetTalk",
		Ent.PetTalkEnabled and "success" or "default",
		Ent.PetTalkEnabled and "実ペット吹き出し会話: ON" or "実ペット吹き出し会話: OFF"
	)
	for idx, pp in ipairs(Ent.PetPersonalities) do
		UI.SetButtonStyle(pCard .. "Style_" .. idx, (idx == Ent.PetPersonality) and "primary" or "default", pp.name)
	end
end

----------------------------------------------------------------
-- 10G. Tab 7: RP Emote Pad & Cinematic Screenshot Studio
----------------------------------------------------------------
function Ent.TriggerEmote(em)
	if not em then return end
	local outText = em.msg
	if em.isRoll100 then
		local r100 = math.random(1, 100)
		outText = string.format("*運命のダイス (1d100) を振って [%d] を出した！*", r100)
	end

	if Ent.EmotePublicMode and SendChat and ChatSettings and ChatSettings.Channels and SystemData and SystemData.ChatLogFilters then
		local sayCh = ChatSettings.Channels[SystemData.ChatLogFilters.SAY]
		if sayCh and sayCh.serverCmd then
			SendChat(sayCh.serverCmd, W("/s " .. outText))
			return
		end
	end

	if WindowUtils and WindowUtils.SendOverheadText then
		WindowUtils.SendOverheadText(W(outText), em.hue or 1152, true)
	end
end

function Ent.BuildEmotePage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	local eCard = page .. "EmoteCard"
	UI.CreateCard(page, eCard, { x = 12, y = 12, width = 588, height = 196 })
	BindInnerCardDragToHub(eCard)

	UI.CreateLabel(eCard, eCard .. "Title", {
		text      = "♥ ロールプレイ＆酒場エモートパッド",
		x         = 14,
		y         = 10,
		width     = 310,
		height    = 20,
		fontScale = 0.82,
		wordWrap  = false,
		color     = theme.TextAccent,
	})

	UI.CreateButton(eCard, eCard .. "BtnScope", {
		text    = "出力先: 自分のみ頭上 (誤爆防止)",
		x       = 334,
		y       = 7,
		width   = 242,
		height  = 26,
		style   = "success",
		tooltip = "【安全設計】既定は自分の画面にだけ頭上表示されます。クリックで周囲への白チャ発言（RPイベント用）と切り替えられます",
		onClick = function()
			Ent.EmotePublicMode = not Ent.EmotePublicMode
			Ent.RefreshEmoteTab()
		end,
	})

	for idx, em in ipairs(Ent.Emotes) do
		local col = (idx - 1) % 4
		local row = math.floor((idx - 1) / 4)
		local eItem = em
		UI.CreateButton(eCard, eCard .. "Emote_" .. idx, {
			text    = eItem.label,
			x       = 14 + col * 142,
			y       = 44 + row * 72,
			width   = 134,
			height  = 60,
			style   = "default",
			tooltip = eItem.isRoll100 and "1〜100の乱数ダイスを振って頭上に表示します" or eItem.msg,
			onClick = function()
				Ent.TriggerEmote(eItem)
			end,
		})
	end

	local pCard = page .. "PhotoCard"
	UI.CreateCard(page, pCard, { x = 12, y = 218, width = 588, height = 146 })
	BindInnerCardDragToHub(pCard)

	UI.CreateLabel(pCard, pCard .. "Title", {
		text      = "★ シネマティック・フォトスタジオ (記念スクリーンショット撮影)",
		x         = 14,
		y         = 10,
		width     = 560,
		height    = 20,
		fontScale = 0.82,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateLabel(pCard, pCard .. "Desc", {
		text      = "邪魔なUIを一時的に隠し、映画風の上下黒帯と現在地ウォーターマークを添えて記念撮影できます（被弾時は即時自動解除）。",
		x         = 14,
		y         = 34,
		width     = 560,
		height    = 20,
		fontScale = 0.74,
		wordWrap  = false,
		color     = theme.TextSecondary,
	})

	UI.CreateButton(pCard, pCard .. "BtnOptBars", {
		text    = "上下黒帯: ON",
		x       = 14,
		y       = 64,
		width   = 178,
		height  = 28,
		style   = "success",
		onClick = function()
			Ent.PhotoLetterbox = not Ent.PhotoLetterbox
			Ent.SaveSettings()
			Ent.RefreshEmoteTab()
		end,
	})

	UI.CreateButton(pCard, pCard .. "BtnOptMark", {
		text    = "現在地スタンプ: ON",
		x       = 202,
		y       = 64,
		width   = 184,
		height  = 28,
		style   = "success",
		onClick = function()
			Ent.PhotoWatermark = not Ent.PhotoWatermark
			Ent.SaveSettings()
			Ent.RefreshEmoteTab()
		end,
	})

	UI.CreateButton(pCard, pCard .. "BtnOptHideHUD", {
		text    = "周囲HUD一時隠蔽: ON",
		x       = 396,
		y       = 64,
		width   = 178,
		height  = 28,
		style   = "success",
		onClick = function()
			Ent.PhotoHideHUD = not Ent.PhotoHideHUD
			Ent.SaveSettings()
			Ent.RefreshEmoteTab()
		end,
	})

	UI.CreateButton(pCard, pCard .. "BtnStartPhoto", {
		text    = "★ シネマティック・フォトモードを開始する",
		x       = 14,
		y       = 102,
		width   = 560,
		height  = 34,
		style   = "primary",
		tooltip = "画面右上の『★ 撮影終了 (復帰)』ボタンまたは右クリックでいつでも元のUI状態に戻ります",
		onClick = function()
			Ent.EnterPhotoMode()
		end,
	})
end

function Ent.RefreshEmoteTab()
	local page = Ent.WindowName .. "Page_emote"
	if not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI

	local eCard = page .. "EmoteCard"
	if Ent.EmotePublicMode then
		UI.SetButtonStyle(eCard .. "BtnScope", "warning", "出力先: 周囲に白チャ発言 (RP用)")
	else
		UI.SetButtonStyle(eCard .. "BtnScope", "success", "出力先: 自分のみ頭上 (誤爆防止)")
	end

	local pCard = page .. "PhotoCard"
	UI.SetButtonStyle(pCard .. "BtnOptBars",    Ent.PhotoLetterbox and "success" or "default", Ent.PhotoLetterbox and "上下黒帯: ON" or "上下黒帯: OFF")
	UI.SetButtonStyle(pCard .. "BtnOptMark",    Ent.PhotoWatermark and "success" or "default", Ent.PhotoWatermark and "現在地スタンプ: ON" or "現在地スタンプ: OFF")
	UI.SetButtonStyle(pCard .. "BtnOptHideHUD", Ent.PhotoHideHUD and "success" or "default",   Ent.PhotoHideHUD and "周囲HUD一時隠蔽: ON" or "周囲HUD一時隠蔽: OFF")
end

----------------------------------------------------------------
-- 11. Hub Navigation, Refresh & ControlBar Sync
----------------------------------------------------------------
function Ent.SelectTab(tabId)
	Ent.ActiveTab = tabId or "summary"
	Ent.EnsureHubWindow()
	local win = Ent.WindowName
	if not DoesWindowNameExist(win) then return end

	for _, t in ipairs(Ent.Tabs) do
		local isSel = (t.id == Ent.ActiveTab)
		Artemis.UI.SetButtonStyle(win .. "Tab_" .. t.id, isSel and "primary" or "default", t.label)
		if DoesWindowNameExist(win .. "Page_" .. t.id) then
			WindowSetShowing(win .. "Page_" .. t.id, isSel)
		end
	end
	Ent.RefreshHubUI()
end

function Ent.OpenTab(tabId)
	Ent.EnsureHubWindow()
	local win = Ent.WindowName
	if not DoesWindowNameExist(win) then return end
	Ent.AutoHiddenByWar = false
	WindowSetShowing(win, true)
	Ent.SelectTab(tabId or Ent.ActiveTab)
	Ent.UpdateControlBarVisual()
end

function Ent.ToggleHub()
	if Ent.PhotoActive then
		Ent.ExitPhotoMode()
		return
	end
	Ent.EnsureHubWindow()
	local win = Ent.WindowName
	if not DoesWindowNameExist(win) then return end

	local nextShow = not WindowGetShowing(win)
	Ent.AutoHiddenByWar = false
	WindowSetShowing(win, nextShow)
	if nextShow then
		Ent.SelectTab(Ent.ActiveTab)
	end
	Ent.UpdateControlBarVisual()
end

function Ent.RefreshHubUI()
	local win = Ent.WindowName
	if not DoesWindowNameExist(win) or not WindowGetShowing(win) then
		return
	end
	Artemis.UI.SetButtonStyle(
		win .. "BtnCombatGuard",
		Ent.CombatMuteEnabled and "success" or "default",
		Ent.CombatMuteEnabled and "戦時保護: ON" or "戦時保護: OFF"
	)

	if Ent.ActiveTab == "summary" then
		Ent.RefreshSummaryTab()
	elseif Ent.ActiveTab == "bestiary" then
		Ent.RefreshBestiaryTab()
	elseif Ent.ActiveTab == "tarot" then
		Ent.RefreshTarotTab()
	elseif Ent.ActiveTab == "dice" then
		Ent.RefreshDiceTab()
	elseif Ent.ActiveTab == "stamps" then
		Ent.RefreshStampsTab()
	elseif Ent.ActiveTab == "bards" then
		Ent.RefreshBardsTab()
	elseif Ent.ActiveTab == "emote" then
		Ent.RefreshEmoteTab()
	end
end

function Ent.UpdateControlBarVisual()
	local cbWin = (Artemis.ControlBar and Artemis.ControlBar.WindowName) or "ArtemisControlBar"
	local cbBtn = cbWin .. "BtnFun"
	if DoesWindowNameExist(cbBtn) and Artemis.UI then
		local isOpen = DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName)
		local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		local txt = isEn and (isOpen and "★Fun●" or "★Fun") or (isOpen and "★遊●" or "★ 遊")
		Artemis.UI.SetButtonStyle(cbBtn, isOpen and "active" or "primary", txt)
	end
end

----------------------------------------------------------------
-- 12. ActionsWindow Drag & Right-Click Quick Context Menu
----------------------------------------------------------------
function Ent.BuildTooltipStrings()
	local bCnt = Ent.CountBestiaryDiscovered()
	local titleW = W("エンタメ＆冒険ハブ (Artemis Fun Hub)")
	local bodyStr = string.format(
		"【全14種のエンタメ機能収録】\n・冒険リザルト＆連撃コンボ演出 (%s)\n・モンスター図鑑 (%d/24) ＆神引き戦利品鑑定\n・ジプシーの3枚タロット運勢＆ラッキー狩場ナビ\n・酒場ダイス自動集計＆H&L・3リールスロット・絵合わせ\n・名所御朱印スタンプ (%d/%d) ＆実績トロフィー (%d/%d)\n・吟遊詩人ジュークボックス＆相棒マスコット＆ペット会話\n・誤爆ゼロ頭上エモート＆シネマティック撮影\n\n[左クリック]: エンタメ＆冒険ハブを開閉\n[右クリック]: クイック起動＆演出ON/OFFメニュー\n[ドラッグ]: ホットバーの空き枠へ登録",
		Ent.ComboFXEnabled and "ON" or "OFF",
		bCnt,
		Ent.CountUnlockedStamps(), #Ent.Landmarks,
		Ent.CountUnlockedAchievements(), #Ent.Achievements
	)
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
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ 冒険リザルト＆コンボ記録を開く"), 0, "artemis_ent_tab_summary", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("◆ モンスター図鑑＆神引き鑑定を開く"), 0, "artemis_ent_tab_bestiary", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ ジプシーのタロット運勢を占う"), 0, "artemis_ent_tab_tarot", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("♦ 酒場カジノ (ダイス/スロット/絵合わせ)"), 0, "artemis_ent_tab_dice", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("■ ブリタニア名所スタンプ＆実績を開く"), 0, "artemis_ent_tab_stamps", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("♪ 音楽ジュークボックス＆相棒・ペット会話"), 0, "artemis_ent_tab_bards", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("♥ エモート＆フォトスタジオを開く"), 0, "artemis_ent_tab_emote", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ シネマティック・フォト撮影を即時開始"), 0, "artemis_ent_photo_now", param, false)

	local fxSub = {
		{ str = W("戦闘コンボ演出バナー"),           flags = 0, returnCode = "artemis_ent_opt_combo",     param = param, pressed = Ent.ComboFXEnabled },
		{ str = W("名所・実績・図鑑ポップアップ"),   flags = 0, returnCode = "artemis_ent_opt_toast",     param = param, pressed = Ent.ToastFXEnabled },
		{ str = W("モンスター図鑑＆神引き戦利品鑑定"), flags = 0, returnCode = "artemis_ent_opt_bestiary",  param = param, pressed = Ent.BestiaryEnabled },
		{ str = W("デスクトップ相棒マスコット常駐"), flags = 0, returnCode = "artemis_ent_opt_companion", param = param, pressed = Ent.CompanionEnabled },
		{ str = W("連れ歩きペットの頭上トーク"),     flags = 0, returnCode = "artemis_ent_opt_pettalk",   param = param, pressed = Ent.PetTalkEnabled },
		{ str = W("戦時・戦闘中の自動退避保護"),     flags = 0, returnCode = "artemis_ent_opt_guard",     param = param, pressed = Ent.CombatMuteEnabled },
		{ str = W("実物小道具(賽/札/楽器)連動起動"), flags = 0, returnCode = "artemis_ent_opt_item",      param = param, pressed = Ent.ItemTriggerEnabled },
		{ str = W("酒場ダイス出目の自動集計"),       flags = 0, returnCode = "artemis_ent_opt_dice",      param = param, pressed = Ent.DiceHookEnabled },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("⚙ エンタメ演出・常駐 ON/OFF ▸"), 0, 0, param, false, fxSub)
end

function Ent.HandleContextMenuReturnCode(returnCode, param)
	if type(returnCode) ~= "string" or not string.find(returnCode, "^artemis_ent_") then
		return false
	end
	if returnCode == "artemis_ent_tab_summary" then
		Ent.OpenTab("summary")
	elseif returnCode == "artemis_ent_tab_bestiary" then
		Ent.OpenTab("bestiary")
	elseif returnCode == "artemis_ent_tab_tarot" then
		Ent.OpenTab("tarot")
		if not Ent.TarotDrawn then Ent.DrawTarot(true) end
	elseif returnCode == "artemis_ent_tab_dice" then
		Ent.OpenTab("dice")
	elseif returnCode == "artemis_ent_tab_stamps" then
		Ent.OpenTab("stamps")
	elseif returnCode == "artemis_ent_tab_bards" then
		Ent.OpenTab("bards")
	elseif returnCode == "artemis_ent_tab_emote" then
		Ent.OpenTab("emote")
	elseif returnCode == "artemis_ent_photo_now" then
		Ent.EnterPhotoMode()
	elseif returnCode == "artemis_ent_opt_combo" then
		Ent.ComboFXEnabled = not Ent.ComboFXEnabled
		if not Ent.ComboFXEnabled and DoesWindowNameExist(Ent.ComboBannerName) then
			WindowSetShowing(Ent.ComboBannerName, false)
		end
		Ent.SaveSettings()
		Ent.RefreshHubUI()
	elseif returnCode == "artemis_ent_opt_toast" then
		Ent.ToastFXEnabled = not Ent.ToastFXEnabled
		Ent.SaveSettings()
		Ent.RefreshHubUI()
	elseif returnCode == "artemis_ent_opt_bestiary" then
		Ent.BestiaryEnabled = not Ent.BestiaryEnabled
		Ent.LegendaryLootEnabled = Ent.BestiaryEnabled
		Ent.SaveSettings()
		Ent.RefreshHubUI()
	elseif returnCode == "artemis_ent_opt_companion" then
		Ent.SetCompanionEnabled(not Ent.CompanionEnabled)
	elseif returnCode == "artemis_ent_opt_pettalk" then
		Ent.PetTalkEnabled = not Ent.PetTalkEnabled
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
	elseif returnCode == "artemis_ent_opt_dice" then
		Ent.DiceHookEnabled = not Ent.DiceHookEnabled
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
-- 13. Scheduler Ticks (Active-Set FastTick + Lightweight 1s Tick)
----------------------------------------------------------------
function Ent.OnFastTick(dt)
	-- Fast early-exit (0.00ms when no animation/timer is active!)
	if Ent.ComboTimer <= 0 and Ent.ToastRemain <= 0 and Ent.SlotSpinTimer <= 0 and Ent.MemoryHideTimer <= 0 then
		return
	end

	local elapsed = tonumber(dt) or 0.05

	-- 1. Combo Banner Timer
	if Ent.ComboTimer > 0 then
		Ent.ComboTimer = Ent.ComboTimer - elapsed
		if Ent.ComboTimer <= 0 then
			Ent.ComboTimer   = 0
			if Ent.CurrentCombo >= 4 then
				Ent.TriggerPetTalk("victory", false)
			end
			Ent.CurrentCombo = 0
			Ent.ComboDamage  = 0
			if DoesWindowNameExist(Ent.ComboBannerName) then
				WindowSetShowing(Ent.ComboBannerName, false)
			end
		elseif Ent.ComboFXEnabled and DoesWindowNameExist(Ent.ComboBannerName) and WindowGetShowing(Ent.ComboBannerName) then
			local _, col = GetComboTierInfo(Ent.CurrentCombo)
			Artemis.UI.UpdateGauge(Ent.ComboBannerName .. "TimerBar", Ent.ComboTimer, Ent.COMBO_WINDOW_SEC, "", col)
			if Ent.ComboTimer < 1.0 then
				WindowSetAlpha(Ent.ComboBannerName, math.max(0.15, Ent.ComboTimer))
			end
		end
	end

	-- 2. Toast Banner Fade Timer
	if Ent.ToastRemain > 0 then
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

	-- 3. Slot Machine Reel Spin Animation
	if Ent.SlotSpinTimer > 0 then
		Ent.SlotSpinTimer = Ent.SlotSpinTimer - elapsed
		Ent.SlotSpinStep = (Ent.SlotSpinStep or 0) + 1
		if Ent.SlotSpinTimer <= 0 then
			Ent.SlotSpinTimer = 0
			Ent.FinishSlotMachineSpin()
		elseif (Ent.SlotSpinStep % 2) == 0 then
			local n = #Ent.SlotSymbols
			Ent.SlotReelIdx = { math.random(1, n), math.random(1, n), math.random(1, n) }
			Ent.RefreshDiceTab()
		end
	end

	-- 4. Memory Match Mismatch Flip-Back Timer
	if Ent.MemoryHideTimer > 0 then
		Ent.MemoryHideTimer = Ent.MemoryHideTimer - elapsed
		if Ent.MemoryHideTimer <= 0 then
			Ent.MemoryHideTimer = 0
			if Ent.MemoryFirstPick and Ent.MemoryCards[Ent.MemoryFirstPick] then
				Ent.MemoryCards[Ent.MemoryFirstPick].state = "hidden"
			end
			if Ent.MemorySecondPick and Ent.MemoryCards[Ent.MemorySecondPick] then
				Ent.MemoryCards[Ent.MemorySecondPick].state = "hidden"
			end
			Ent.MemoryFirstPick  = nil
			Ent.MemorySecondPick = nil
			Ent.RefreshDiceTab()
		end
	end
end

function Ent.OnOneSecondTick()
	-- 1. Combat Safety Auto-Hide / Restore
	local inCombat = Ent.IsInCombatDanger()
	if Ent.PhotoActive and inCombat then
		Ent.ExitPhotoMode()
	end
	if Ent.CombatMuteEnabled and DoesWindowNameExist(Ent.WindowName) then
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

	-- 3. Observe CurrentTarget for Bestiary auto-discovery & corpse mastery
	if Ent.BestiaryEnabled and WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget then
		local tId   = tonumber(WindowData.CurrentTarget.TargetId) or 0
		local tType = tonumber(WindowData.CurrentTarget.TargetType) or 0
		if tId > 0 then
			if tType == 2 then -- MOBILE_TYPE
				Ent.InspectMobileOrCorpseForBestiary(tId, false, 0)
			elseif tType == 4 then -- CORPSE_TYPE
				Ent.InspectMobileOrCorpseForBestiary(tId, true, 0)
			end
		end
	end

	-- 4. Player Gold Delta, Near-Death Survival & Companion Reactive Warnings
	local now = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	local ps = WindowData and WindowData.PlayerStatus
	if ps then
		local g = tonumber(ps.Gold)
		if g and g >= 0 then
			if Ent.InitialGold == nil then
				Ent.InitialGold = g
				Ent.LastGold    = g
			else
				if g > Ent.LastGold then
					local diff = g - Ent.LastGold
					Ent.GoldGained = Ent.GoldGained + diff
					if Ent.GoldGained >= 10000 then Ent.UnlockAchievement("gold_10k") end
					if Ent.GoldGained >= 100000 then Ent.UnlockAchievement("gold_100k") end
					if diff >= 500 and Ent.CompanionEnabled then
						Ent.AddCompanionXP(3, string.format("★ +%s GP 獲得！順調ですねご主人♪", FormatInt(diff)), { r = 52, g = 211, b = 153 })
					end
				end
				Ent.LastGold = g
			end
		end

		local curHP = tonumber(ps.CurrentHealth) or 0
		local maxHP = tonumber(ps.MaxHealth) or 0
		if maxHP > 20 and curHP > 0 then
			local ratio = curHP / maxHP
			if ratio <= 0.15 then
				Ent.NearDeathArmed = true
			elseif Ent.NearDeathArmed and ratio >= 0.80 then
				Ent.NearDeathArmed = false
				Ent.NearDeathSaves = Ent.NearDeathSaves + 1
				Ent.UnlockAchievement("phoenix")
			end

			-- Companion Familiar Reactive Status Check (at most once every 10s)
			if Ent.CompanionEnabled and (now - (Ent.CompanionLastWarnSec or 0)) >= 10 then
				local pId = tonumber(ps.PlayerId) or 0
				local visState = (pId > 0 and WindowData.HealthBarColor and WindowData.HealthBarColor[pId] and tonumber(WindowData.HealthBarColor[pId].VisualStateId)) or 0
				local curW = tonumber(ps.Weight) or 0
				local maxW = tonumber(ps.MaxWeight) or 0
				if ratio <= 0.35 then
					Ent.CompanionLastWarnSec = now
					Ent.CompanionLastLine = string.format("★ ご主人！HPが %d%% です！早めの回復を！", math.floor(ratio * 100 + 0.5))
					Ent.CompanionAlertCol = { r = 248, g = 113, b = 113 }
					Ent.RefreshCompanionHUD()
				elseif visState == 1 then
					Ent.CompanionLastWarnSec = now
					Ent.CompanionLastLine = "★ 毒を受けています！解毒呪文かオレンジPOTを！"
					Ent.CompanionAlertCol = { r = 52, g = 211, b = 153 }
					Ent.RefreshCompanionHUD()
				elseif maxW > 50 and curW >= (maxW * 0.92) then
					Ent.CompanionLastWarnSec = now
					Ent.CompanionLastLine = string.format("◆ 荷物が重そうです (%d/%d)…銀行へ送りますか？", curW, maxW)
					Ent.CompanionAlertCol = { r = 251, g = 191, b = 36 }
					Ent.RefreshCompanionHUD()
				end
			end
		elseif curHP <= 0 then
			Ent.NearDeathArmed = false
		end
	end

	-- 5. AFK Achievement Check
	if Artemis.AFK and Artemis.AFK.Enabled and not Ent.UnlockedAchieves["photo_1"] then
		Ent.UnlockAchievement("photo_1")
	end

	-- 6. Britannia Landmark Proximity Check
	local pl = WindowData and WindowData.PlayerLocation
	if pl then
		local px = tonumber(pl.x) or 0
		local py = tonumber(pl.y) or 0
		local pf = tonumber(pl.facet) or -1
		if px > 0 and py > 0 and pf >= 0 then
			for _, lm in ipairs(Ent.Landmarks) do
				if not Ent.UnlockedStamps[lm.id] then
					local facetOk = (pf == lm.facet) or (lm.anyMainFacet and (pf == 0 or pf == 1))
					if facetOk then
						local dx = px - lm.x
						local dy = py - lm.y
						local r  = lm.radius or 24
						if (dx * dx + dy * dy) <= (r * r) then
							Ent.UnlockLandmarkStamp(lm)
						end
					end
				end
			end
		end
	end

	-- 7. Incremental Dice Roll Chat Scanner
	Ent.ScanChatLogForDice()

	-- 8. Live update Summary or Bestiary reset button expiry if open
	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) then
		if Ent.ActiveTab == "summary" then
			Ent.RefreshSummaryTab()
		elseif Ent.ActiveTab == "bestiary" and Ent.BestiaryResetPending and now > Ent.BestiaryResetExpire then
			Ent.BestiaryResetPending = false
			Ent.RefreshBestiaryTab()
		end
	end
end

function Ent.ApplyTheme()
	if DoesWindowNameExist(Ent.WindowName) and WindowGetShowing(Ent.WindowName) then
		Ent.RefreshHubUI()
	end
	if DoesWindowNameExist(Ent.CompanionWindowName) and WindowGetShowing(Ent.CompanionWindowName) then
		Ent.RefreshCompanionHUD()
	end
	Ent.UpdateControlBarVisual()
end

----------------------------------------------------------------
-- 14. Module Lifecycle Entry Points
----------------------------------------------------------------
function Ent.Initialize()
	Ent.SessionStartSec = (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
	Ent.LoadSettings()
	Ent.RegisterSettingsSchema()
	Ent.RegisterActionData()
	Ent.InstallHooks()
	Ent.UpdateCompanionVisibility()

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("EntertainmentFast", "fast", Ent.OnFastTick)
		Artemis.Scheduler.Register("Entertainment1s", "1s", Ent.OnOneSecondTick)
	end

	Ent.UpdateControlBarVisual()
end

function Ent.Shutdown()
	if Ent.PhotoActive then
		Ent.ExitPhotoMode()
	end
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("EntertainmentFast")
		Artemis.Scheduler.Unregister("Entertainment1s")
	end
end
