# UO_Artemis — Modern Custom UI for Ultima Online Enhanced Client (JP / EN)

**Version**: `v1.0.0` (Build `2026.12.24` — Community Release)  
**Official Promo Videos (YouTube)**: [日本語版 PV (3:50)](https://youtu.be/BzcZKrFODmo) ｜ [English PV (3:50)](https://youtu.be/Am17CkiIKoM)  
**Official Discord (Support, Feedback & Community)**: https://discord.gg/9eWT9d6BaD  
**Official X (Updates & Feedback)**: [@uo_koji](https://x.com/uo_koji)  
**Official note (Japanese Guides & Dev Log)**: [こーじのUOノート｜note](https://note.com/koji_uo)  
**Optional Creator Support**: [OFUSE (JP)](https://ofuse.me/kojikmrk) ｜ [Ko-fi (Global)](https://ko-fi.com/kojikmrk)

> **EN Summary**: `UO_Artemis` is a free, community-made modern Custom UI package built from the ground up for the **Ultima Online Enhanced Client (`UOSA.exe`)**. Designed for new, returning, and veteran players alike, it offers crisp readability, 7 built-in themes, 1-click Japanese / English switching, zero-modification preservation of the original `Source/` UI, and an **optional** companion launcher (`UOUILauncher.exe`) that safeguards your existing UI profiles and helps monitor 32-bit client health.

`UO_Artemis` は、**Ultima Online Enhanced Client（`UOSA.exe`）** の魅力を初心者・復帰勢・ベテランのすべてへ快適に届けるために設計されたカスタムUIパッケージです。標準 `Default UI` や他のカスタムUI（`Cepa` / `Onion` / `default_fixed` 等）のプロファイルを一切壊さず共存・切り替えできる独立アーキテクチャを採用しています。

---

## 1. 配布形式と動作仕様 / Distribution & Technical Notes

用途に合わせて **純正 UI 単体版** と **任意ランチャー同梱版** の 2 系統を用意しています。

| 配布パッケージ | ダウンロード / Download | 内容物 | こんな方におすすめ |
| :--- | :--- | :--- | :--- |
| **`UO_Artemis.zip`** *(推奨 / Recommended)* | [**Download (Launcher版)**](https://uo-link-tracker.uo-artemis-pro-worker.workers.dev/uo-artemis-dl?src=github) | `Artemis/` UI 一式 ＋ **任意ランチャー `UOUILauncher.exe`** | 1クリック自動導入・既存UIプロファイル保護・32bitメモリ監視・DXVK (Vulkan) 最適化・自動アップデートを使いたい方 |
| **`UO_Artemis_UI_Only.zip`** *(純正 UI 単体 / Pure UI Only)* | [**Download (Pure UI版)**](https://uo-link-tracker.uo-artemis-pro-worker.workers.dev/uo-artemis-ui-dl?src=github) | `Artemis/` UI 一式のみ（**`.exe` / `.dll` を一切含まない純粋な Lua / XML / DDS 構成**） | 実行ファイルを使わず、標準の `UserInterface\` フォルダへ手動配置して使いたい方 |

- **動作範囲・仕様について / Scope & Technical Notes**:
  - **UI 本体 (`Artemis/`)**: Enhanced Client 公式のカスタムUI機構（Lua / XML API）の範囲内でのみ動作します。クライアント本体の改ざん・通信パケット介入・自動操作マクロ（ボット化）は行いません。
  - **任意ランチャー (`UOUILauncher.exe`)**: OS レベルでのプロファイル退避・ウィンドウ誤操作ロック・32bit 仮想メモリ監視・終了補助のみを行う独立ユーティリティです。ゲームメモリの書き換え・DLL インジェクション・パケット改変・自動操作入力は行いません。
  - 各リリースの ZIP および `UOUILauncher.exe` の **SHA-256 チェックサム（`SHA256SUMS.txt`）** を GitHub Releases に公開しています（VirusTotal 等での検証も可能です）。
  - **ログイン情報の保存に関するご注意 / Login Credential Storage Notice**: カスタムログイン画面（アカウント切替／配信ログインモード）の保存機能は、UOSA Lua 環境の仕様上、**簡易暗号化（難読化）した状態でこの PC 内の `UserInterface\Artemis\*.dat`（および `logs\*.dat`）へ保存**します。強固な暗号化ではないため、**共有 PC ではパスワード保存を使わないでください**。また **`UserInterface\Artemis\*.dat` ファイルを第三者へ渡さないでください**。*(Credentials are stored lightly obfuscated locally in `UserInterface\Artemis\*.dat` / `logs\*.dat`; do not save passwords on shared PCs and never share your `*.dat` files.)*

---

## 2. 導入方法 / How to Install

### A. おすすめ：ワンクリック導入（`UO_Artemis.zip` / `UOUILauncher.exe`）
1. GitHub Releases から **`UO_Artemis.zip`** をダウンロードし、任意のフォルダへ解凍します。
2. 中の **`UOUILauncher.exe`** を起動します。
3. 未導入の場合は PC 内の UO Enhanced Client フォルダを自動検出し、確認画面で **［はい / Yes］** を押すだけで `UserInterface\Artemis\` への配置・既存プロファイル自動保護・カスタムログイン画面ブリッジ設定・ショートカット作成まで完了します。
4. ランチャーから **`Artemis`** を選んで起動するだけです（既存 UI へいつでもワンクリックで戻せます）。

### B. ランチャーを使わない手動導入（`UO_Artemis_UI_Only.zip` — Pure Lua/XML/DDS）
1. GitHub Releases から **`UO_Artemis_UI_Only.zip`** をダウンロードして解凍します。
2. 解凍した `Artemis` フォルダを `<UO Enhanced Client>\UserInterface\Artemis\` へ配置します。
3. UO 起動後の「カスタムUI選択」で `Artemis` を指定します。
4. *(任意 / Optional)* カスタムログイン画面（`Login\`）も有効化したい場合は、`Artemis\InterfaceCore.lua`（1ファイルのみ）を `<UO本体>\Data\Interface\InterfaceCore\InterfaceCore.lua` へコピーします（元ファイルは事前バックアップ推奨。`<UO本体>\Data\Interface\Login\` 自体は書き換えません）。不要になった場合は同ファイルを `.bak` から復元または削除してください。

### C. 他 UI（Pinco's UI / Default UI 等）へ戻す・併用する場合のご注意 / Switching Back & Coexistence with Other UIs
- **ランチャー経由の安全な切替・原状回復**: `UOUILauncher.exe` から他 UI へ切り替えた際や「導入前の初期状態へ復元」を実行した際は、`UI_Profiles` の退避・復元と同時に `Data\Interface\InterfaceCore\InterfaceCore.lua` も自動で `.bak` 復元（または削除）されます。また、最新版 `InterfaceCore.lua` 自体も `Artemis` 以外の UI では公式バニラ動作へフォールバックするよう設計されています。
- **Vulkan (DXVK) の扱い**: ランチャーは `d3d9.dll` を起動・切替時に勝手に変更せず、`dxvk.conf` も既定 OFF（明示 ON 時も既存ファイルを `.artemis.bak` へ退避）の非破壊設計です。
- **他 UI 専用ランチャーとの併用について**: Pinco's UI 等の他 UI 専用ランチャー側が行う独自更新や描画設定の変更までは当ツール側で把握・保証できません。他 UI へ戻す際は、事前に `UOUILauncher.exe` で UI 切替（または初期復元）を行ってください。
  - *(EN) Switching to another UI or clicking "Restore Initial Backup" in `UOUILauncher.exe` automatically swaps `UI_Profiles` and restores/removes `Data\Interface\InterfaceCore\InterfaceCore.lua`. The latest `InterfaceCore.lua` also falls back to vanilla behavior for non-Artemis UIs. Because we cannot guarantee or control modifications made by third-party UI launchers (e.g., Pinco's UI launcher auto-updates or DXVK tweaks), please switch back via `UOUILauncher.exe` before using another UI's launcher.*

---

## 3. 主な特徴 / Key Highlights

- **モダンな視認性 ＆ 全7テーマ・日英ワンクリック切替**: ダーク〜ライト羊皮紙まで 7 テーマ対応。日本語 `[JP]` ⇔ 英語 `[EN]` を即時切替可能。
- **独自ユーティリティ群**: スマートベンダー検索（オークション即決表示・中古判定・続き検索）、コンテナ検索＆ルートフィルター、統合トレハン地図ナビ（3×3 DIGグリッド）、動物学ダッシュボード、CC 互換本ガンプ、3D フィールドエフェクト、配信ログインモード（Streamer Mode）等。
- **任意ランチャー（`UOUILauncher.exe`）の安全・快適機能**: UI 別プロファイル完全隔離＆世代バックアップ、32bit VA メモリ監視＆4窓グラフ、画面サイズ誤ドラッグ固定、DXVK (Vulkan) 自動導入＆省VAチューニング、4方向エッジドロワー＆UOウィンドウ切替、マルチ同時起動＆ログイン画面重複BGM自動消音。

---

## 4. 動作環境 / System Requirements

| 項目 / Item | 最低動作環境 / Minimum | 推奨動作環境 / Recommended |
| :--- | :--- | :--- |
| **OS** | Windows 10 / 11 (64-bit) | Windows 11 (64-bit) |
| **Client** | Ultima Online Enhanced Client (`UOSA.exe`) Latest | Same (DXVK / Vulkan supported) |
| **CPU** | Intel Core i3 / AMD Ryzen 3 or higher | Intel Core i5 / AMD Ryzen 5 or higher |
| **RAM** | 4 GB+ | 8 GB+ (16 GB+ for multi-client) |
| **GPU** | DirectX 9.0c compatible GPU | DirectX 11 / Vulkan GPU (2GB+ VRAM) |
| **Resolution** | `1280 × 720`+ | **`1920 × 1080` (Full HD)+** |
| **Runtime** | .NET Framework 4.8 (Built into Windows 10/11) | Same *(only needed for optional launcher)* |

---

## 5. 権利表記・免責事項 / Legal & Disclaimer

- *Ultima Online*（ウルティマ オンライン）および関連する名称・画像・データ等の著作権・商標権は、**Electronic Arts Inc.** および **Broadsword Online Games** に帰属します。
- **`UO_Artemis`** は個人のファン活動として制作された非公式のカスタムUIパッケージであり、Electronic Arts Inc. および Broadsword Online Games とは一切関係ありません。
- 本パッケージは現状有姿（AS-IS）で提供され、利用により生じたいかなる損害についても開発者は責任を負いかねます。自己責任のもとでご利用ください。

> *Ultima Online* is a registered trademark of Electronic Arts Inc. and Broadsword Online Games. `UO_Artemis` is an unofficial, free fan-made Custom UI package for the UO Enhanced Client (`UOSA.exe`) and is not affiliated with, endorsed by, or sponsored by Electronic Arts Inc. or Broadsword Online Games. Provided "AS-IS" without warranty of any kind.
