# UO_Artemis プロジェクト引き継ぎ・進行状況サマリー

## 1. プロジェクト概要とフォルダ構成
- **プロジェクト名**: **`UO_Artemis`**（UO Enhanced Client `UOSA.exe` 向け次世代カスタムUIパッケージ）
- **マスター作業フォルダ**: `G:\マイドライブ\UO_Artemis`
- **UO クライアント展開先**: `C:\Program Files (x86)\Electronic Arts\Ultima Online Enhanced\UserInterface\Artemis`
- **UI プロファイル独立保管庫**: `C:\Users\koji0\Documents\EA Games\ウルティマ オンライン ステイジアン アビス\UI_Profiles\Artemis`
- **全アカウント共有データ保管先**: `C:\Users\koji0\Documents\EA Games\ウルティマ オンライン ステイジアン アビス\User Data\ArtemisShared\`（共有マクロライブラリ・共有画面テンプレート・セッション状態等）
- **UI 切替ランチャー**: [`G:\マイドライブ\UO_Artemis\UOUILauncher.exe`](file:///G:/マイドライブ/UO_Artemis/UOUILauncher.exe)（ソース：[`UOUILauncher.cs`](file:///G:/マイドライブ/UO_Artemis/UOUILauncher.cs)）
  - `Artemis` / `Cepa` / `Onion` / `default_fixed` / `Default` のプロファイル完全分離スワップ起動
  - カスタムログイン画面ブリッジ（`<UO本体>\Data\Interface\InterfaceCore\InterfaceCore.lua`）のワンクリック自動配置＆原状回復
  - 初回（1窓目限定）起動時の 3D パースペクティブ・アルテミスカード投げ上げ演出
  - ゲーム終了時の DXVK / Vulkan デッドロック（フリーズ）を回避する `WM_CLOSE` 安全終了ブリッジ監視
- **Default UI 比較・記事用アーカイブ**: [`G:\マイドライブ\UO_Artemis\DefaultUI_vs_Artemis_Comparison.md`](file:///G:/マイドライブ/UO_Artemis/DefaultUI_vs_Artemis_Comparison.md)（全60章収録・新機能実装時は必ずチャット提示＋本ファイルへ追記）
- **プロジェクト絶対規約**: [`G:\マイドライブ\UO_Artemis\GEMINI.md`](file:///G:/マイドライブ/UO_Artemis/GEMINI.md)

---

## 2. アーキテクチャ原則（`Source/` 原本保護 ＆ `Modules/`・`Bridge/` 優先オーバーライド）
- **`Source/` 配下の完全原本保持（規約6）**:
  - `Source/` 配下の Default UI 標準ファイル（`.lua` / `.xml`）には直接手を加えず、無改変の原本として保持する。
  - **Lua スクリプト (`<Script>`)**: [`Interface.xml`](file:///G:/マイドライブ/UO_Artemis/Interface.xml) 内の `Source/*.lua` の読込順を維持したまま、後段の `Priority Overrides` セクション（`Modules/*.lua` / `Bridge/*.lua`）で上書きする。
  - **XML 定義 (`<Include>`)**: C++ XML パーサーの同名 `<Window>` 二重定義競合を防ぐため、`Source/*.xml` はディスク上に原本のまま残しつつ、`Interface.xml` の `<Include>` 指定先を `Modules/*.xml` へ切り替える。
- **UTF-8（BOMなし）＆ 日本語文字化け防止（規約3）**:
  - 全 `.lua` / `.xml` は UTF-8（BOMなし）で保存し、日本語・非ASCII文字を UI API に渡す際は必ず `Artemis.W("...")`（または `CustomMod.W` / `Login.W`）を通す。

---

## 3. 実装済みモジュール一覧（全60機能セクション完了）

### A. マイクロカーネル・設定・テーマ基盤 (`Core/` & `Config/`)
- [`Core/Primitives.xml`](file:///G:/マイドライブ/UO_Artemis/Core/Primitives.xml): フラットスレートUIプリミティブ（`ArtemisSolidRectTemplate`, `ArtemisFlatButtonTemplate`, `DragWindowTemplate`, `GenericQuantityWindowTemplate`, カレントターゲット3Dメダリオン等）
- [`Core/UTF8.lua`](file:///G:/マイドライブ/UO_Artemis/Core/UTF8.lua): UTF-8 ⇔ UTF-16 変換（`Artemis.W` / `Artemis.S`）および終了時プロファイル破損防止サニタイザ
- [`Core/ThemeManager.lua`](file:///G:/マイドライブ/UO_Artemis/Core/ThemeManager.lua): 全ガンプ一括リアルタイム着せ替えエンジン（ダークスレート／ネイビー／フォレスト／クリムゾン／ロイヤルパープル／羊皮紙ベージュ等＋スモーク透過制御）
- [`Core/UIBuilder.lua`](file:///G:/マイドライブ/UO_Artemis/Core/UIBuilder.lua): 宣言的 Lua UI 生成エンジン＆ウィンドウ位置・ロック管理
- [`Core/DataStore.lua`](file:///G:/マイドライブ/UO_Artemis/Core/DataStore.lua): モジュール別オプション設定スキーマ・永続化・変更コールバック管理
- [`Core/Scheduler.lua`](file:///G:/マイドライブ/UO_Artemis/Core/Scheduler.lua), [`Core/SafeCall.lua`](file:///G:/マイドライブ/UO_Artemis/Core/SafeCall.lua), [`Core/ActionGateEngine.lua`](file:///G:/マイドライブ/UO_Artemis/Core/ActionGateEngine.lua)（600ms サーバーアクションキュー制御）, [`Core/Boot.lua`](file:///G:/マイドライブ/UO_Artemis/Core/Boot.lua)
- [`Config/CombatTuning.lua`](file:///G:/マイドライブ/UO_Artemis/Config/CombatTuning.lua), [`Config/PetLoreCAHData.lua`](file:///G:/マイドライブ/UO_Artemis/Config/PetLoreCAHData.lua)（UO-CAH 準拠ペット育成・能力上限データベース）

### B. C++ エンジンブリッジ & Default UI 優先オーバーライド (`Bridge/` & `Modules/`)
- [`Bridge/ItemPropertiesBridge.lua`](file:///G:/マイドライブ/UO_Artemis/Bridge/ItemPropertiesBridge.lua): OPLツールチップ描画、フィールドホバー時の名前・称号（Default UI / `Onion` 完全準拠カラーパイプライン）、タイルアートキャッシュ（`EquipmentData.UpdateItemIcon`）、通貨オブジェクト（Gold/Silver/Copper）数量別スタック外見エイリアス同期
- [`Bridge/DragBridge.lua`](file:///G:/マイドライブ/UO_Artemis/Bridge/DragBridge.lua): アイテム・アクションのドラッグ描画（`DragWindow`）および数量指定分割ポップアップ（`GenericQuantityWindow`：`[1個]` `[10個]` `[半分]` `[全部]` クイックボタン付）
- [`Bridge/ContextMenuBridge.lua`](file:///G:/マイドライブ/UO_Artemis/Bridge/ContextMenuBridge.lua): 1引数 C++ 仕様準拠 `RequestContextMenu` ディスパッチ、サーバー連動・動的キャラクターメニュー＋Artemis設定統合メニュー
- [`Bridge/GenericGumpBridge.lua`](file:///G:/マイドライブ/UO_Artemis/Bridge/GenericGumpBridge.lua): サーバー汎用ガンプ（`GenericGump`）の UTF-8 `xmfhtmltok` デコード、ルニックアトラス・動物学・年次褒賞・保険・忠誠度・SOS 等の自動解析フック
- **Default UI 優先オーバーライド群 (`Modules/`)**:
  - [`Modules/WindowFrameTemplates.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/WindowFrameTemplates.xml), [`Modules/WindowUtils.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/WindowUtils.lua), [`Modules/UO_DefaultWindow.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/UO_DefaultWindow.lua), [`Modules/ContainersInfo.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/ContainersInfo.lua), [`Modules/LegacyRunebook.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/LegacyRunebook.lua)
  - [`Modules/SingleLineTextEntry.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/SingleLineTextEntry.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/SingleLineTextEntry.lua) ＆ [`Modules/RenameWindow.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/RenameWindow.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/RenameWindow.lua): 面積56%削減フラットダーク共通テキスト・数値入力ポップアップ（ルーンブック連続改名リオープン対応）

### C. 戦闘・ステータス・ターゲット・パーティ・頭上 HUD (`Modules/`)
- [`Modules/PlayerHUD.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/PlayerHUD.lua): プレイヤーステータス HUD（パターンA/B/Cの3種デザイン、立体ステータスアイコン8種、OPLホバー連携）
- [`Modules/CombatHUD.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/CombatHUD.lua): 3D黒曜石メダリオン＆全対象確実ポートレート表示カレントターゲットガンプ（`TargetWindow`）、秒数カウントダウン付きバフ/デバフバー
- [`Modules/TargetFilter.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/TargetFilter.lua), [`Modules/MobileHealthBar.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/MobileHealthBar.lua), [`Modules/PetWindow.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/PetWindow.lua), [`Modules/MobilesOnScreen.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/MobilesOnScreen.lua), [`Modules/SmartTarget.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/SmartTarget.lua): ターゲットフィルター共通基盤、ペット専用ドック（育成進捗ゲージ統合）、複数移動ターゲットドック、8種ショートカットアクション、スマートターゲット
- [`Modules/PartyWindow.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/PartyWindow.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/PartyWindow.lua): 統合パーティ管理ドック・2段固定カプセルHPバー・無音ターゲット共有・オートアシスト・3層フィールド矢印・4段階勧誘ブロッカー
- [`Modules/OverheadText.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/OverheadText.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/OverheadText.lua), [`Modules/DamageWindow.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/DamageWindow.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/DamageWindow.lua), [`Modules/ObjectHandle.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/ObjectHandle.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/ObjectHandle.lua): 頭上テキスト・フローティングダメージ・`Ctrl+Shift` オブジェクトハンドル v2（テーマ非依存半透明プレート・重なり自動縦ずらし・開封死体チェック・特殊宝箱識別・空箱自動除外）

### D. キャラクター・インベントリ・ホットバー・マクロ・スキル・魔導書 (`Modules/`)
- [`Modules/PaperdollManager.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/PaperdollManager.lua): ペーパードール＆装備スロット管理（3D保険盾バッジ1クリック保険ON/OFF切替、称号メニューボタン、全32項目専用3Dアイコン付き統合プロパティ画面 `ArtemisPropWindow`、STR/DEX/INTロック切替、カルマ/フェイム無音自動取得、プロフィール編集統合）
- [`Modules/ContainerManager.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/ContainerManager.lua) & [`Modules/ContainerFilter.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/ContainerFilter.lua): 4モード切替コンテナ（SA Grid / 2D Grid / 2D Freeform / List）、位置・サイズ・2D表示保護の3連独立3Dロック、2層コンテナ＆戦利品フィルター
- [`Modules/HotbarManager.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/HotbarManager.lua), [`Modules/Hotbar.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/Hotbar.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/Hotbar.lua), [`Modules/HotbarSystem.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/HotbarSystem.lua): 44×44px フラットホットバー、吸着スナップ＆分離、呪文クイックパレット、32項目ステータス常時数値モニター
- [`Modules/MacroStudio.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/MacroStudio.lua), [`Modules/ActionsWindow.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/ActionsWindow.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/ActionsWindow.lua), [`Modules/ActionEditWindow.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/ActionEditWindow.lua): 統合マクロスタジオ（自由拡縮・D&Dアイコン割当・一覧検索・最大2段ネスト条件分岐フローチャート・全アカウント共有マクロライブラリ）、行動カタログ＆アクション詳細エディタ
- [`Modules/SkillsWindow.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/SkillsWindow.lua), [`Modules/SkillsTracker.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/SkillsTracker.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/SkillsTracker.lua), [`Modules/SkillsInfo.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/SkillsInfo.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/SkillsInfo.lua): 全10タブ高密度スキル管理（`ArtemisSkillsWindow`）、7サブカラム完全等幅スキルトラッカー、3Dスキル状態アイコン、スキル詳細ガイド
- [`Modules/Spellbook.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/Spellbook.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/Spellbook.lua), [`Modules/CharacterAbilities.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/CharacterAbilities.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/CharacterAbilities.lua), [`Modules/AbilitiesInfo.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/AbilitiesInfo.lua): 全8系統高精細見開き魔導書UI、武器特技SPM全31種図鑑＆LMC計算機

### E. マップ・トレハン・自動化エージェント・特化スイート・システム (`Modules/` & `Login/` & `UO_ChatWindow/`)
- [`Modules/MapManager.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/MapManager.lua): 2窓同時ワールドマップ、全3Dアイコン上部メニュー＆マルチライン解説ツールチップ、目的地ナビゲーション
- [`Modules/TreasureHuntNavi.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/TreasureHuntNavi.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/TreasureHuntNavi.lua): 統合トレハンナビ（宝の地図・竜の巣・SOS・海図 `CourseMap` 一括管理、大陸到達性判定つき最短経路探索、1クリック移動・発掘・帰還、3種地面マーカー）
- [`Modules/RunebookManager.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/RunebookManager.lua): ルーンブック＆ルニックアトラス高精細トップダウン見開きブックUI
- [`Modules/AgentManager.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/AgentManager.lua), [`Modules/Shopkeeper.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/Shopkeeper.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/Shopkeeper.lua), [`Modules/TradeWindow.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/TradeWindow.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/TradeWindow.lua): 統合エージェントスイート（整理・補充・自動売買・装備セット・地面回収）、NPCベンダー売買UI、プレイヤー間トレードウィンドウ（`TradeWindow`：最後の1桁欠落＆`ScanQuantities`クラッシュ修正、自枠ドラッグ引き戻し、カンマ桁区切り、クイック金額ボタン、1.5秒すり替え防止ロック）
- [`Modules/AnimalLoreManager.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/AnimalLoreManager.lua): 動物学ロア1画面厳選・色/模様可視化・ピン留め差分比較・UO-CAH育成プランナー
- [`Modules/VeteranRewardManager.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/VeteranRewardManager.lua): 年次褒賞（長期報奨）管理・セッション維持パーキング＆オリジナル切替
- [`Modules/OneOnReferee.xml`](file:///G:/マイドライブ/UO_Artemis/Modules/OneOnReferee.xml) / [`.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/OneOnReferee.lua): 1対1アリーナ審判・観戦スイート『OneOnレフリー』（対向HP＆ハイウォーターマーク、UO固有1%生存クランプ・KO＆決まり手判定、4部位装備監視＆非破壊モダンPD演出）
- [`Modules/EntertainmentHub.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/EntertainmentHub.lua), [`Modules/AFKManager.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/AFKManager.lua), [`Modules/SmartLogout.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/SmartLogout.lua), [`Login/Modules/SmartRelogin.lua`](file:///G:/マイドライブ/UO_Artemis/Login/Modules/SmartRelogin.lua): エンタメ＆冒険ハブ、ハイド維持・無音通信AFK、無操作自動切断60秒前警告＆自動回避、スマート再ログイン・戦闘後0秒退避・残留待ち自動リトライ・アカウント選択プルダウン
- [`Modules/ControlBar.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/ControlBar.lua), [`Modules/SystemMonitor.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/SystemMonitor.lua), [`Modules/LayoutTemplates.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/LayoutTemplates.lua), [`Modules/SettingsMenu.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/SettingsMenu.lua), [`Modules/MainMenu.lua`](file:///G:/マイドライブ/UO_Artemis/Modules/MainMenu.lua): 上部コントロールバー、3Dタコメーター監視ガジェット（50%縮小＆スモーク透過対応）、全アカウント共有画面テンプレート（3枠）、統合設定メニュー、ESCメインメニュー
- [`UO_ChatWindow/`](file:///G:/マイドライブ/UO_Artemis/UO_ChatWindow/Source/ChatWindow.lua): Pure Lua チャット＆ジャーナルログ、5段階フォント選択（`ChatFontWindow`）、チャンネル・フィルター設定（`ChatFiltersWindow`）

---

## 4. 今後の未実装・拡張候補モジュール（ロードマップ）

### 【カテゴリA】C++ エンジンが要求する専用ウィンドウで現在 `Interface.xml` 未搭載のもの
1. **染色タブ・色選択ピッカー (`HuePickerWindow` / `HuesInfo` / `ColorPickerWindow`)**: 染め桶（Dye Tub）使用時の色選択UI
2. **画面中央アナウンス＆汎用クエリ (`CenterScreenText` / `QueryWindow` / `StaticTextWindow` / `HighlightEffect`)**: システム中央通知・汎用確認枠
3. **追跡（Tracking）方向ポインター (`TrackingPointer`)**: トラッキング対象の方角矢印表示
4. **ハウスカスタマイズ (`CustomizeHouseWindow` / `UO_Housing_Templates`)**: カスタムハウス建築・改装パレットUI
5. **種族変更・顔パーツ選択 (`RaceChange` / `FaceSelectionWindow`)** および **バグ報告 (`BugReportWindow`)**

### 【カテゴリB】サーバー汎用ガンプ（`GenericGump`）の専用カスタムUI化候補
1. **ベンダー検索 (`VendorSearch`, Gump `999112 / 999113 / 999115`)**: 検索条件プリセット、単価ソート、マップ連携
2. **クリスタルポータル (`CrystalPortal`, Gump `9083`)**: 各ファセットの街銀行・ダンジョンへの1クリック転送パレット
3. **生産・クラフト＆練成・BOD (`CraftingMenu` `460/685`, `Imbuing` `999059`, `BOD` `455/456`)**: レシピ検索、お気に入り、連続作成支援

---

## 5. 新しい会話開始時の手順
`UO_Artemis` プロジェクトで新しい会話を開始した際は、チャット欄で `@PROJECT_HANDOVER.md` をメンションするか、「`PROJECT_HANDOVER.md` を読んで続きから進めて」と指示するだけで、ここまでの全経緯を引き継いで即座に作業を再開できます。
