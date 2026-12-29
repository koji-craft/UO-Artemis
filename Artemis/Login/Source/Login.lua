----------------------------------------------------------------
-- Global Variables
----------------------------------------------------------------

Login = {}
Login.FavoriteShards = {}
-- BUG-619: Legacy read-only migration thresholds (NEVER written to UserSettings.xml anymore)
Login.FAV_MAGIC_OFFSET = 1000
Login.FAV_SHARDS_FILE          = "logs/ArtemisFavShards.dat"
Login.FAV_SHARDS_FILE_FALLBACK = "UserInterface/Artemis/artemis_fav_shards.dat"
Login.DEFAULT_ATLAS_PLAYER_ICON = 22
Login.DEFAULT_RADAR_WAYPOINT_DEFS = {
    [4]  = { icon = 23, toggle = true  },
    [5]  = { icon = 32, toggle = true  },
    [6]  = { icon = 14, toggle = true  },
    [7]  = { icon = 2,  toggle = false },
    [8]  = { icon = 2,  toggle = false },
    [9]  = { icon = 5,  toggle = false },
    [10] = { icon = 11, toggle = false },
    [11] = { icon = 29, toggle = true  },
    [12] = { icon = 17, toggle = true  },
    [13] = { icon = 26, toggle = false },
}

-- BUG-364: Pre-Game Login Screen EN Localization (self-contained before Core/UTF8.lua loads)
Login.ExactMap = {
    ["現地時間"] = "Local",
    ["★ お気に入り解除 (クリックで解除)"] = "* Remove Favorite (Click to unpin)",
    ["☆ お気に入り登録 (一覧の最上部に固定)"] = "+ Add Favorite (Pin to top of list)",
    ["(未記録)"] = "(None)",
    ["配信ログイン設定"] = "Streamer Setup",
    ["エイリアス未入力時はプリセット名 (Account 1〜8 / Character 1〜7) を表示"] = "Blank alias defaults to preset name (Account 1-8 / Character 1-7)",
    ["アカウント枠:"] = "Account Slot:",
    ["表示エイリアス:"] = "Display Alias:",
    ["実アカウントID:"] = "Real Account ID:",
    ["パスワード:"] = "Password:",
    ["キャラ設定シャード:"] = "Char Alias Shard:",
    ["保存・適用"] = "Save & Apply",
    ["マッピング確認"] = "View Mapping",
    ["枠消去"] = "Clear Slot",
    ["エイリアス ⇔ 実名 マッピング確認"] = "Alias <-> Real Name Mapping",
    ["枠をクリックすると下のキャラ対応一覧が切り替わります（PWは非表示）"] = "Click a slot to inspect character aliases below (PW hidden)",
    ["【アカウント対応一覧 (枠1〜枠8)】"] = "[Account Mapping (Slots 1-8)]",
    ["【キャラ対応 (Slot 1〜7)】"] = "[Character Mapping (Slots 1-7)]",
    ["配信モード: ON"] = "Streamer: ON",
    ["配信モード: OFF"] = "Streamer: OFF",
    ["● 配信モード: ON"] = "* Streamer: ON",
    ["状態: ID・PW 登録済"] = "Status: ID & PW Saved",
    ["状態: IDのみ登録済"] = "Status: ID Saved",
    ["状態: 未設定"] = "Status: Empty",
    ["★登録済 (変更時のみ上書き)"] = "*Saved (Enter only to change)",
    ["未登録 (伏字で入力)"] = "Not set (Masked input)",
    ["★保持済 (変更時のみ上書き)"] = "*Stored (Enter only to change)",
    ["(空き枠・非表示)"] = "(Empty Slot - Hidden)",
    ["(空き枠・キャラ不在)"] = "(Empty Slot - No Char)",
    ["実名表示: 全表示中"] = "Real Names: Visible",
    ["実名表示: マスク中"] = "Real Names: Masked",
    ["● 実名表示: 全表示中"] = "* Real Names: Visible",
    [" (プリセット)"] = " (Preset)",
    [" [PW:保持済]"] = " [PW:Saved]",
    [" [PW:未設定]"] = " [PW:None]",
    ["(空き枠 / キャラ不在)"] = "(Empty Slot / No Char)",
    ["配信ログインモードのON/OFF切替（ID・PW・キャラ名をエイリアス保護）"] = "Toggle Streamer Login Mode (masks Account ID, PW & Character names)",
    ["アカウント(最大8枠)とキャラのエイリアス・PW設定画面を開く"] = "Open Account (up to 8 slots) & Character Alias / PW settings",
    ["ログインするアカウント枠（エイリアス）を切り替え"] = "Switch active Account Slot (Alias) to log in",
    ["設定するアカウント枠（1〜8）を切り替え"] = "Switch Account Slot (1-8) to configure",
    ["画面に表示する仮のアカウント名（未入力時は Account 1〜8）"] = "Display alias shown on screen (defaults to Account 1-8)",
    ["実際のUOアカウントID（伏字入力・簡易暗号化してPC内に保存）"] = "Real UO Account ID (masked input, lightly obfuscated locally)",
    ["ログイン用パスワード（伏字入力・簡易暗号化してPC内に保存）"] = "Login password (masked input, lightly obfuscated locally)",
    ["キャラエイリアスを設定する対象シャードを切り替え"] = "Switch shard for configuring character aliases",
    ["キャラ選択画面の表示名（未入力時は Character 1〜7）"] = "Display name on Character Select (defaults to Character 1-7)",
    ["現在の枠の設定を簡易暗号化してPC内に保存・即時反映"] = "Save current slot locally (obfuscated) & apply immediately",
    ["エイリアスと実ID・実キャラ名のマッピング対応表を表示"] = "Show alias-to-real Account ID & Character mapping table",
    ["現在選択している枠の登録データを消去"] = "Clear saved data for the selected slot",
    ["設定画面を閉じる"] = "Close settings window",
    ["実アカウントID・実キャラ名の伏字解除とマスク表示を切り替え"] = "Toggle masking / revealing real Account IDs & Character names",
    -- SmartRelogin
    ["メモ未設定（右の [メモ編集] から用途メモを登録できます）"] = "No memo set (Click [Edit Memo] to add a note)",
    ["ログイン成功時、または [＋登録] ボタンでアカウントとメモを保存します"] = "Accounts & memos save on login or via [+ Save]",
    ["あり"] = "Yes",
    ["保存済みアカウント一覧を開きます"] = "Open / close saved accounts list",
    ["・ログイン成功時にアカウントとパスワードを自動保存します"] = "- Accounts & passwords are saved automatically on login",
    ["・登録済み: 0件（ログインすると自動で保存されます）"] = "- Saved: 0 (auto-saved after login)",
    ["＋登録"] = "+ Add",
    ["現在入力中のアカウントID・パスワード・表示メモを保存します"] = "Save current Account ID, password & display memo",
    ["現在選択中のアカウントID・メモ・保存パスワードを削除して切り替えます"] = "Delete selected Account ID, memo & saved password",
    ["● PW保存済"] = "* PW Saved",
    ["メモ未設定"] = "No Memo",
    ["ログインで自動保存"] = "Auto-saves on login",
    ["[▼]選択 / 新規ID入力"] = "[v] Pick / Enter ID",
    ["ID・PW入力で自動保存"] = "Auto-saves on login",
    ["メモ編集"] = "Memo",
    ["登録されたアカウントはありません。"] = "No saved accounts yet.",
    ["IDとPWを入力してログインすると自動保存されます。"] = "Enter ID & PW and log in to auto-save.",
    ["クリックして選択（PW保存済み: そのままログイン可能）"] = "Click to select (PW saved: ready to log in)",
    ["クリックしてIDを自動入力し、パスワード欄へフォーカスします"] = "Click to fill ID and focus password field",
    ["先にID欄を入力"] = "Enter ID first",
    ["登録アカウントのメモ編集"] = "Edit Account Memo",
    ["現在のIDをリストに登録"] = "Save Current ID to List",
    ["表示メモ（任意: Main / Vendor / 生産用 など）:"] = "Display Memo (Optional: Main / Vendor / Crafter):",
    ["※ID・パスワード・メモは簡易暗号化してこのPC内に保存されます。共有PCではパスワード保存を使わないでください"] = "* ID, password & memo are lightly obfuscated locally. Do not save passwords on shared PCs.",
    ["✓ メモを保存しました"] = "+ Memo saved",
    ["✓ IDを保存しました"] = "+ ID saved",
    ["✓ 削除して別IDへ切替済"] = "+ Deleted & switched ID",
    ["✓ アカウントを削除しました"] = "+ Account deleted",
    ["認証情報を自動照合しています..."] = "Verifying credentials...",
    ["キャラクター選択画面へ移動中..."] = "Opening Character Select...",
    ["シャード選択画面へ移動中..."] = "Opening Shard Select...",
    ["ログインサーバーへ自動接続しています..."] = "Connecting to Login Server...",
    ["前のキャラクターの退避完了を待機中..."] = "Waiting for previous character to log out...",
    ["前のキャラクターがまだワールドに残留しています（野外ログアウト時は最大5分）。元のキャラで入り直すか、しばらく待ってから選択してください。"] = "Previous character is still in the world (up to 5 min outside inn). Re-enter that character or wait.",
    ["自動入場待機を中止しました。元のキャラで入り直すか、しばらく待ってから選択してください。"] = "Canceled auto-retry. Re-enter your previous character or wait a moment.",
    ["⚠ ネットワークエラー"] = "! Network Error",
    ["［OK］を押すと最初のID入力画面へ戻ります。"] = "Press [OK] to return to the Account Login screen.",
    ["OK （ID入力画面へ戻る）"] = "OK (Back to Login)",
    ["ダイアログを閉じて続行します（Enter / Esc でも確定）"] = "Close dialog and continue (Enter / Esc)",
    ["取り込み可能な通常登録アカウントが見つかりません（先に通常画面で＋登録してください）。"] = "No normal saved accounts found to import (save an account first).",
    ["配信ログインモード（ID・キャラ名のエイリアス保護）の ON / OFF を切り替えます"] = "Toggle Streamer Login Mode (ID & Character alias masking) ON / OFF",
    ["配信ログイン用のエイリアス・アカウント枠設定を開閉します"] = "Open / close Streamer Login alias & slot configuration",
    ["通常登録から一括取込"] = "Import Saved Accts",
    ["通常モード（SmartRelogin）に登録済みのID・PW・メモを配信枠1〜8へ一括で取り込みます"] = "Bulk-import saved SmartRelogin accounts (ID/PW/Memo) into Streamer Slots 1-8",
    ["現在の枠の設定を簡易暗号化してPC内に保存し、配信モード(ON)として即時反映します"] = "Save current slot locally (obfuscated) & immediately enable Streamer Mode",
    ["エイリアスと実名・実IDの対応一覧を確認します"] = "Inspect alias-to-real Account ID & Character name mapping",
    ["選択中のアカウント枠の登録内容を消去します"] = "Clear saved data for the currently selected slot",
    ["実アカウントID・実キャラ名のマスク表示／全表示を切り替えます"] = "Toggle masking / revealing real Account IDs & Character names",
    ["マッピング確認ウィンドウを閉じます"] = "Close Mapping window",
    ["＋ 新しいアカウントを手入力..."] = "+ New Account...",
    ["入力欄をクリアして新しいアカウントIDを直接手入力します"] = "Clear fields to type a new Account ID manually",
    ["登録・保存"] = "Save",
    ["アカウントIDと表示メモを保存します（Enterキーでも確定）"] = "Save Account ID and memo (Enter confirms)",
    ["登録せずに閉じます"] = "Close without saving",
    ["◀ ID選択へ戻る"] = "< Back to Login",
    ["アカウントID選択画面へ戻ります"] = "Return to Account Login screen",
    ["◀ シャード選択"] = "< Shards",
    ["ID・PWの再入力なしでシャード（サーバー）選択画面へ戻ります"] = "Return to Shard Select without re-entering ID/PW",
    ["◀ ID切替"] = "< Switch ID",
    ["この案内メッセージを閉じます"] = "Close this notice",
    ["中止してID選択へ戻る"] = "Cancel & Back to Login",
    ["自動遷移を中止してアカウントID選択画面へ戻ります"] = "Cancel auto-login and return to Account Login",
    ["待機を中止してキャラ選択へ戻る"] = "Cancel Wait & Back to Chars",
    ["自動再試行を中止し、ID・PW再入力なしでキャラ選択画面へ戻ります"] = "Stop auto-retry and return to Character Select",
    ["ダイアログを閉じてID入力画面へ戻ります（Enter / Esc でも確定）"] = "Close dialog and return to Login screen (Enter / Esc)",
    ["⚠ 接続タイムアウト（自動切断）"] = "! Connection Timed Out",
    ["一定時間操作がなかったため、サーバーとの接続がタイムアウト（切断）しました。"] = "Disconnected due to inactivity timeout.",
    ["［OK］を押すと最初のID入力画面からすぐに再ログインできます。"] = "Press [OK] to return to Login and reconnect immediately.",
    ["⚠ アイドルタイムアウト予告"] = "! Idle Timeout Warning",
    ["一定時間操作がない状態が続いています。このまま放置すると約1分後にサーバーとの接続が切断されます。"] = "You have been idle. Your session will disconnect in about 1 minute unless you act.",
    ["［OK］を押して操作を続けてください。"] = "Press [OK] to keep your session active.",
    ["OK （閉じる）"] = "OK (Close)",
    ["⚠ ログイン認証エラー"] = "! Login Authentication Error",
    ["⚠ ネットワーク・接続エラー"] = "! Network / Connection Error",
    ["アカウントIDまたはパスワードをご確認の上、もう一度ログインしてください。"] = "Please verify your Account ID and Password and try again.",
    ["［OK］を押すと最初のID入力画面から再試行できます。"] = "Press [OK] to return to Login and try again.",
    ["閉じる"] = "Close",
    ["なし"] = "None",
    ["削除"] = "Del",
    ["●PW済"] = "*PW OK",
    ["登録メモ: "] = "Memo: ",
    ["対象ID: "] = "Account: ",
    [" エイリアス:"] = " Alias:",
    [" (配信モード保護中)"] = " (Streamer Protected)",
    ["実名: "] = "Real: ",
    ["   ⇔   実ID: "] = "  <->  Real ID: ",
    ["   ⇔   実キャラ名: "] = "  <->  Real Char: ",
    ["◀ 前へ"] = "< Prev",
    ["次へ ▶"] = "Next >",
    ["設定ウィンドウを閉じます"] = "Close settings window",
    ["キャンセル"] = "Cancel",
    ["メモ: "] = "Memo: ",
    -- E2E test sample aliases
    ["配信メイン枠"] = "Stream Main",
    ["バード専用枠"] = "Bard Slot",
    ["トレハン調査枠"] = "T-Hunt Slot",
    ["トレハン調査員"] = "T-Hunter",
    ["開錠メイジ"] = "Lockpick Mage",
    -- BUG-553: CustomUiButton tooltip (shared User Data vs UOUILauncher.exe UI_Profiles separation)
    ["【カスタムUI切替（UO標準）】"] = "[Custom UI Switch (UO Standard)]",
    ["■ このボタンから切り替えた場合"] = "- Switching here:",
    ["・全UIで同じ設定フォルダ（User Data）を共有したまま切り替わります。"] = "  All UIs share the same User Data folder directly.",
    ["・他UIへ戻した際、ウィンドウ配置・ズーム・コンテナ等の設定が混ざり、元UIの表示が崩れる原因になります。"] = "  Layout, zoom, and container settings may mix and alter your other UI.",
    ["■ ランチャー（UOUILauncher.exe）から切り替えた場合【推奨】"] = "- Switching via UOUILauncher.exe (Recommended):",
    ["・UIごとに専用プロファイル（UI_Profiles）を自動退避・入れ替えします。"] = "  Automatically backs up and swaps per-UI profiles (UI_Profiles).",
    ["・他UIへ戻しても元の配置や設定をそのまま安全に復元できます。"] = "  Returning to your previous UI restores its original layout and settings safely.",
}

Login.PatternRules = {
    { "^枠 (%d+) / (%d+)$", "Slot %1 / %2" },
    { "^空欄時: Account (.+)$", "If blank: Account %1" },
    { "^未同期 %(空欄時: Character (.+)%)$", "Unsynced (If blank: Character %1)" },
    { "^枠 (%d+) の設定を簡易暗号化してPC内に保存し、適用しました。$", "Saved & applied Slot %1 locally." },
    { "^枠 (%d+) の登録データを消去しました。$", "Cleared saved data for Slot %1." },
    { "^メモ: (.+)$", "Memo: %1" },
    { "^・登録済み: (%d+)件（パスワード保存済み: (%d+)件）$", "- Saved: %1 accounts (Password saved: %2)" },
    { "^・読込エラー: (.+)$", "- Load Error: %1" },
    { "^登録 (%d+)件$", "%1 Saved" },
    { "^(%d+) / (%d+) ページ$", "Page %1 / %2" },
    { "^対象シャード: (.+) へ自動接続しています%.%.%.$", "Auto-connecting to shard: %1..." },
    { "^自動再試行 (%d+) / (%d+) 回目 （次回確認まで (%d+) 秒）$", "Auto-Retry %1 / %2 (Next check in %3s)" },
    { "^自動再試行 (%d+) / (%d+) 回目 （サーバーへ接続確認中%.%.%.）$", "Auto-Retry %1 / %2 (Checking server...)" },
    { "^対象シャード: (.+) ／ 最大待機残り 約 (%d+) 秒$", "Target Shard: %1 / Max wait ~%2s left" },
    { "^アカウント枠 %((%d+)/(%d+)登録%):$", "Account Slots (%1/%2 saved):" },
    { "^通常登録アカウント (%d+) 件を配信枠へ取り込み、配信モード%(ON%)に反映しました。$", "Imported %1 saved account(s) into Streamer Slots & enabled Streamer Mode." },
    { "^アカウント枠 (%d+) を直接開きます（●＝ID登録済）$", "Open Account Slot %1 directly (* = ID saved)" },
    { "^枠 (%d+) の設定を簡易暗号化してPC内に保存し、配信モード%(ON%)として即時反映しました。$", "Saved Slot %1 locally and enabled Streamer Mode (ON)." },
    { "^【削除対象: Slot (.+) / $", "[Delete Target: Slot %1 / " },
    { "^ %(枠(%d+)%)$", " (Slot %1)" },
    { "^ %(空欄: Char (.+)%)$", " (Blank: Char %1)" },
    { "^枠(%d+): (.+)$", "Slot %1: %2" },
    { "^枠(%d+): $", "Slot %1: " },
    { "^対象ID: (.+)$", "Account: %1" },
    { "^登録メモ: (.+)$", "Memo: %1" },
}

local LOGIN_EN_ASCII_MAP = {
    { "〜", "-" }, { "—", "-" }, { "・", "-" }, { "｜", "|" }, { "／", "/" },
    { "⇔", "<->" }, { "（", "(" }, { "）", ")" }, { "【", "[" }, { "】", "]" },
    { "［", "[" }, { "］", "]" }, { "「", "'" }, { "」", "'" }, { "、", ", " },
    { "。", "." }, { "：", ": " }, { "　", " " }, { "★", "*" }, { "☆", "+" },
    { "●", "*" }, { "✓", "+" }, { "⚠", "!" }, { "◀", "<" }, { "▼", "v" },
    { "▶", ">" },
    { "＋", "+" }, { "＝", "=" },
}

function Login.IsEnglish()
    local langTbl = SystemData and SystemData.Settings and SystemData.Settings.Language
    if langTbl and langTbl.type ~= nil then
        local jpnId = langTbl.LANGUAGE_JPN
        return not (jpnId ~= nil and langTbl.type == jpnId)
    end
    return false
end

function Login.SanitizeEnglishText(str)
    if type(str) ~= "string" or str == "" or not string.find(str, "[\128-\255]") then
        return str
    end
    local out = str
    for i = 1, #LOGIN_EN_ASCII_MAP do
        local a, b = LOGIN_EN_ASCII_MAP[i][1], LOGIN_EN_ASCII_MAP[i][2]
        if string.find(out, a, 1, true) then
            out = string.gsub(out, a, b)
        end
    end
    return out
end

function Login.TranslateSingle(line)
    if type(line) ~= "string" or line == "" then return line end
    local ex = Login.ExactMap[line]
    if ex then return ex end
    for i = 1, #Login.PatternRules do
        local pat, repl = Login.PatternRules[i][1], Login.PatternRules[i][2]
        if string.find(line, pat) then
            return string.gsub(line, pat, repl)
        end
    end
    return line
end

function Login.Translate(str)
    if type(str) ~= "string" or str == "" or not Login.IsEnglish() then
        return str
    end
    local res = Login.ExactMap[str]
    if not res then
        if string.find(str, "\n", 1, true) then
            local parts = {}
            local pos = 1
            while true do
                local nl = string.find(str, "\n", pos, true)
                if nl then
                    table.insert(parts, Login.TranslateSingle(string.sub(str, pos, nl - 1)))
                    pos = nl + 1
                else
                    table.insert(parts, Login.TranslateSingle(string.sub(str, pos)))
                    break
                end
            end
            res = table.concat(parts, "\n")
        else
            res = Login.TranslateSingle(str)
        end
    end
    return Login.SanitizeEnglishText(res)
end

-- UTF-8 string to UTF-16 wstring converter (avoids UO Lua parser Latin-1 garbling)
function Login.W(str)
    if type(str) == "wstring" then return str end
    if type(str) ~= "string" or str == "" then return L"" end
    if Login.IsEnglish() then
        str = Login.Translate(str)
    end
    local codes = {}
    local i = 1
    local len = string.len(str)
    while i <= len do
        local c = string.byte(str, i)
        if c < 128 then
            table.insert(codes, c)
            i = i + 1
        elseif c >= 192 and c < 224 then
            local c2 = string.byte(str, i + 1) or 128
            table.insert(codes, (c - 192) * 64 + (c2 - 128))
            i = i + 2
        elseif c >= 224 and c < 240 then
            local c2 = string.byte(str, i + 1) or 128
            local c3 = string.byte(str, i + 2) or 128
            table.insert(codes, (c - 224) * 4096 + (c2 - 128) * 64 + (c3 - 128))
            i = i + 3
        else
            i = i + 4
        end
    end
    local res = L""
    for idx = 1, #codes do
        res = res .. wstring.char(codes[idx])
    end
    return res
end

Login.TID = {}
Login.TID.LABEL_1 = 1077841     -- Login to Ultima Online
Login.TID.LABEL_2 = 1077842     -- Account Name
Login.TID.LABEL_3 = 3000103     -- Password
Login.TID.LABEL_4 = 1077843     -- LOGIN
Login.TID.LABEL_5 = 1077844     -- SELECT SERVER
Login.TID.LABEL_6 = 3005087     -- Shard
Login.TID.LABEL_7 = 1077845     -- Latency
Login.TID.LABEL_8 = 1113984     -- Population
Login.TID.LABEL_9 = 1006044     -- OK
Login.TID.LABEL_10 = 1153390    -- CONTINUE
Login.TID.LABEL_11 = 1060051    -- CANCEL
Login.TID.LABEL_12 = 1077849    -- SELECT CHARACTER
Login.TID.LABEL_13 = 1077850    -- PLAY NOW
Login.TID.LABEL_14 = 1077851    -- DELETE
Login.TID.LABEL_15 = 1077852    -- CREATE
Login.TID.LABEL_16 = 1077900    -- Your account has been blocked.
Login.TID.LABEL_17 = 1077853    -- You do not have any free character slots.
Login.TID.LABEL_18 = 3000012    -- Another character from this account is currently online in this world.  You must either log in as that character or wait for it to time out.
Login.TID.LABEL_19 = 1077854    -- You used an invalid name.
Login.TID.LABEL_20 = 1077855    -- YOU MUST SELECT A SERVER!
Login.TID.LABEL_21 = 1077856    -- No character to login with.
Login.TID.LABEL_22 = 1077857    -- YOU CANNOT CREATE ANY MORE CHARACTERS!
Login.TID.LABEL_23 = 3002002    -- DELETE CONFIRM WINDOW TITLE
Login.TID.LABEL_24 = 3001033    -- CHARACTER DELETE WINDOW TEXT
Login.TID.LABEL_QUIT = 3000124      -- Quit
Login.TID.LABEL_CREDITS = 3000123             -- Credits
Login.TID.LABEL_ACCOUNT = 3000099             -- Account
Login.TID.LABEL_UOCOM = 1078985               -- uo.com
Login.TID.LABEL_NETWORK_ERROR = 1077864       -- Network Error
Login.TID.LABEL_CUSTOMUI = 1079522            -- Unload Custom UI
Login.TID.LABEL_HELP = 1061037                -- Help
Login.TID.LABEL_ORDER_PLAYERS = 1079813       -- Order list by most players online
Login.TID.LABEL_CHARTRANSFER_LOGIN_ERROR = 1062849     -- You cannot currently log into this shard because a character transfer is in progress...
Login.TID.LABEL_OUTOFSYNC_LOGIN_ERROR = 3000013        -- An error has occurred in the synchronization between the login servers and this world.  Please close your client and try again.
Login.TID.LABEL_SERVERCOMM_LOGIN_ERROR = 3000037       -- There is some problem communicating with Origin. Please restart Ultima Online and try again.
Login.TID.LABEL_ALREADYPLAYING_LOGIN_ERROR = 3000006   -- This character already exists.\nPlaying...
Login.TID.LABEL_CHARDOESNTEXIST_LOGIN_ERROR = 3000009  -- This character does not exist anymore.  You will have to recreate it.
Login.TID.LABEL_CHGCHAR_NOT_OLD_ENOUGH = 3000021  -- That character is not old enough to delete. The character must be 7 days old before it can be deleted.
Login.TID.LABEL_CHGCHAR_BACKING_UP = 3000021      -- That character is currently queued for backup and cannot be deleted.
Login.TID.LABEL_CHGCHAR_OTHER_PROBLEM = 3000023   -- Couldn't carry out your request.
Login.TID.LABEL_CHGCHAR_CHAR_IN_USE = 3000020     -- That character is being played right now.
Login.TID.LABEL_CHGCHAR_DOESNT_EXIST = 3000019    -- That character does not exist.
Login.TID.LABEL_AUTOSELECTSHARD = 1114033 -- Help me pick a shard!
Login.TID.LABEL_SELECTLOCATION = 1114060 -- SELECT A LOCATION
Login.TID.LABEL_RECOMMENDEDSHARD = 1114056 -- Based on your location and shard populations, we have selected the following shard for you.  Be sure to remember the shard name for future reference.
Login.TID.LABEL_EJ_CHAR_CAP = 1158412 -- Endless Journey accounts may only create up to two characters per server. 
Login.TID.LABEL_CHAR_CREATION_WAIT_SHORT = 1161061 -- NLS Login queue for character creation 
Login.TID.LABEL_CHAR_CREATION_WAIT_LONG = 1161062 -- 
Login.TID.LABEL_ACCOUNT_SUSPENDED_ERROR = 1163180 -- 
Login.TID.LABEL_ACCOUNT_SUSPENDED_WEEK_ERROR = 1165542 -- 
Login.TID.LABEL_UNDERAGE_ACCOUNT = 1165452 -- 
Login.TID.LABEL_AGE_VERIFICATION_REQUIRED = 1165453 -- 

-- *** TODO - The Japanese Login Error Message was changed while KR is still in Beta
---           they may want to change it back to 3000033 when we are ready for general release to Japan.
--Login.TID.LABEL_GENERAL_LOGIN_ERROR = 3000033 -- We were unable to authenticate your login. Usually this..
Login.TID.LABEL_GENERAL_LOGIN_ERROR = 1078991 -- We were unable to authenticate your login. Usually this..

Login.TID.LABEL_TIME_OUT = 1078859            -- Log in time out.
Login.TID.LABEL_CONNECTION_FAILED = 3000016   -- Couldn't connect to Ultima Online. Please try again in a few moments.
Login.TID.LABEL_CONNECTION_LOST = 3000004     -- Connection lost

Login.STAGE_SPLASH            = 1
Login.STAGE_ACCOUNTPASSWORD   = 2
Login.STAGE_EULA              = 3
Login.STAGE_SERVERSELECT      = 4
Login.STAGE_CHARACTERSELECT   = 5
Login.STAGE_CHARACTERCREATION = 6
Login.STAGE_CREDITS           = 7
Login.STAGE_AUTOSELECTSHARD   = 8

-- Used for the return values in the PKT_CHG_CHAR_RESULT
Login.CHGCHAR_DOESNT_EXIST  = 0x01
Login.CHGCHAR_CHAR_IN_USE   = 0x02
Login.CHGCHAR_NOT_OLD_ENOUGH= 0x03
Login.CHGCHAR_BACKING_UP    = 0x04
Login.CHGCHAR_OTHER_PROBLEM = 0xFF

Login.LoginStages = {}
Login.LoginStages[Login.STAGE_SPLASH] = {}
Login.LoginStages[Login.STAGE_SPLASH].VisibleWindows = { "Splash" }
Login.LoginStages[Login.STAGE_SPLASH].SplashImages = {}
Login.LoginStages[Login.STAGE_SPLASH].SplashImages.CurImage = "EnglishSplash"
Login.LoginStages[Login.STAGE_SPLASH].SplashImages[SystemData.Settings.Language.LANGUAGE_JPN] = "JapaneseSplash"

Login.LoginStages[Login.STAGE_SPLASH].SplashImages.NewLegacyImageENG = "EnglishSplashNLS"
Login.LoginStages[Login.STAGE_SPLASH].SplashImages.NewLegacyImageJPN = "JapaneseSplashNLS"
Login.LoginStages[Login.STAGE_SPLASH].Delay = 4.0 -- time splash screen is displayed in seconds
Login.LoginStages[Login.STAGE_SPLASH].Timer = 0.0 -- timer for splash screen

-- USERNAME/ACCOUNT STAGE VALUES
Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD] = {}
Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].VisibleWindows = { "Login", "LoginWindow", "InternalLoginConfig", "LoginBuild" }
if (SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_JPN) then
    Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].LoginBG = "login_background1_jp"    
else
    Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].LoginBG = "login_background1"
end
Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Account = ""
Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Password = ""
Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].SortedShardList = {}

-- SERVER SELECT STAGE VALUES
Login.LoginStages[Login.STAGE_SERVERSELECT] = {}
Login.LoginStages[Login.STAGE_SERVERSELECT].VisibleWindows = { "Login", "ServerSelectWindow", "LoginBuild" }
if (SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_JPN) then
    Login.LoginStages[Login.STAGE_SERVERSELECT].LoginBG = "login_background1_jp"   
else
    Login.LoginStages[Login.STAGE_SERVERSELECT].LoginBG = "login_background1"
end

Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum = nil
Login.LoginStages[Login.STAGE_SERVERSELECT].NumShards = 0
Login.LoginStages[Login.STAGE_SERVERSELECT].Timer = 0.0
Login.LoginStages[Login.STAGE_SERVERSELECT].ShardUpdateDelay = 2.0

Login.LoginStages[Login.STAGE_EULA] = {}
Login.LoginStages[Login.STAGE_EULA].VisibleWindows = { "EULAWindow" }
Login.LoginStages[Login.STAGE_EULA].LoginBG = "login_background1"
Login.LoginStages[Login.STAGE_EULA].Accepted = false

-- CHARACTER SELECT STAGE VALUES
Login.LoginStages[Login.STAGE_CHARACTERSELECT] = {}
Login.LoginStages[Login.STAGE_CHARACTERSELECT].VisibleWindows = { "Login", "CharacterSelectWindow", "LoginBuild" }
if (SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_JPN) then
    Login.LoginStages[Login.STAGE_CHARACTERSELECT].LoginBG = "login_background1_jp"    
else
    Login.LoginStages[Login.STAGE_CHARACTERSELECT].LoginBG = "login_background1"
end
Login.LoginStages[Login.STAGE_CHARACTERSELECT].CurCharNum = nil
Login.LoginStages[Login.STAGE_CHARACTERSELECT].NumChars = 0
Login.LoginStages[Login.STAGE_CHARACTERSELECT].MaxChars = 7
Login.MaxPossibleChars = 7

-- CHARACTER CREATION STAGE VALUES
Login.LoginStages[Login.STAGE_CHARACTERCREATION] = {}
Login.LoginStages[Login.STAGE_CHARACTERCREATION].VisibleWindows = { "CharacterCreation", "LoginBuild" }
if (SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_JPN) then
    Login.LoginStages[Login.STAGE_CHARACTERCREATION].LoginBG = "login_background1_jp"  
else
    Login.LoginStages[Login.STAGE_CHARACTERCREATION].LoginBG = "login_background1"
end

-- CREDITS STAGE VALUES
Login.LoginStages[Login.STAGE_CREDITS] = {}
Login.LoginStages[Login.STAGE_CREDITS].VisibleWindows = { "Credits" }
Login.LoginStages[Login.STAGE_CREDITS].LastStage = nil

-- AUTO SELECT SHARD STAGE VALUES
Login.LoginStages[Login.STAGE_AUTOSELECTSHARD] = {}
Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].VisibleWindows = { "AutoSelectShardWindow", "LoginBuild" }
Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation = 1
Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].ShardLocations = { "US East", "US West", "Japan", "Europe", "Korea", "Taiwan", "Australia" }

Login.EnglishProductionShardTimeZones = {0,5,8}
Login.JapaneseProductionShardTimeZones = {246,247}
Login.TestShardTimeZones = {50}

Login.ProductionShards = {}
Login.ProductionShards[1] = { 0, 1, 3, 6, 8, 14 }               -- US East (excluding 12)
Login.ProductionShards[2] = { 2, 5, 7, 9, 10 }                  -- US West (excluding 45)
Login.ProductionShards[3] = { 16, 18, 20, 21, 22, 23, 27, 31 }  -- Japan
Login.ProductionShards[4] = { 24, 25 }                          -- Europe
Login.ProductionShards[5] = { 28, 29 }                          -- Korea
Login.ProductionShards[6] = { 26 }                              -- Taiwan
Login.ProductionShards[7] = { 19 }                              -- Australia

Login.SEVENTH_ANNIVERSARY_ENTITLEMENT = 32
Login.TENTH_ANNIVERSARY_SEVENTH_CHARACTER_SLOT_ENTITLEMENT = 4096

Login.TipoftheDayIndex = 0

Login.CurLoginStage = nil
Login.LastLoginStage = nil
Login.CurStageData = nil

Login.TermsAccepted = false

function Login.Initialize()
    if( IsInternalBuild() ) then
        LoadResources( "Data/Interface/Login/Source", "", "InternalLogin.xml" )
        CreateWindow("InternalLoginConfig",true)
        Login.LoginStages[Login.STAGE_SPLASH].Delay = 1.0
    end

    WindowRegisterEventHandler("Login", SystemData.Events.LOGIN_DELAY, "Login.HandleLoginDelay")
    WindowRegisterEventHandler("Login", SystemData.Events.LOGIN_REJECT, "Login.HandleLoginRejected")
    WindowRegisterEventHandler("Login", SystemData.Events.LOGIN_FAILED, "Login.HandleLoginFailed")
    WindowRegisterEventHandler("Login", SystemData.Events.LOGIN_CONNECT_FAILED, "Login.HandleLoginConnectFailed")
    WindowRegisterEventHandler("Login", SystemData.Events.LOGIN_CONNECT_LOST, "Login.HandleLoginConnectLost")    
    WindowRegisterEventHandler("Login", SystemData.Events.UPDATE_SHARDLIST, "Login.HandleUpdateShardList")
    WindowRegisterEventHandler("Login", SystemData.Events.UPDATE_CHARLIST, "Login.HandleUpdateCharList")
    WindowRegisterEventHandler("Login", SystemData.Events.CHG_CHAR_RESULT, "Login.HandleChangeCharResult")
       
    CreateWindow("LoginBackground",false)    
    CreateWindow("Login_QuitButton",false)
    CreateWindow("CreditsButton",false)  
    CreateWindow("AccountButton",false)
    CreateWindow("UOComButton",false)    
    CreateWindow("CustomUiButton",false)
    CreateWindow("HelpButton",false)
    CreateWindow("CustomUiWindow",false)
    CreateWindow("LoginBuild", false)
    CreateWindow("AutoSelectShardWindow", false)
    
    CreateWindow("Splash",false)
    CreateWindow("Credits",false)
    CreateWindow("EULAWindow",false)
    CreateWindow("StreamerLoginBar", false)
    CreateWindow("StreamerLoginConfigWindow", false)
    CreateWindow("StreamerLoginMappingWindow", false)

    WindowSetAlpha("LoginWindow", 0.8)  

    ButtonSetDisabledFlag("EULAWindowAgreeButton", true)
    ButtonSetStayDownFlag("EULAWindowCheckButton", true)
    Login.TermsAccepted = false
    -- EULA WINDOW TEXT
    local buffer, buffer2, buffer3, buffer4  
    if (SystemData.Login.isEU)then

        LabelSetText("EULAWindowTextHeader",GetStringFromTid(1158469)..GetStringFromTid(1158472))
        LabelSetText("EULAWindowCheckButtonText",GetStringFromTid(1158467))
        
    else

        LabelSetText("EULAWindowTextHeader",GetStringFromTid(1158469)..GetStringFromTid(1158470)..GetStringFromTid(1158472))
        LabelSetText("EULAWindowCheckButtonText",GetStringFromTid(1158468))
    end
    
    -- CUSTOM UI INIT
    Interface.OnCloseCallBack["CustomUiWindow"] = Login.ResetCustomUiComboBox
    WindowUtils.SetWindowTitle("CustomUiWindow",GetStringFromTid(Login.TID.LABEL_CUSTOMUI))
    LabelSetText( "CustomUiWindowCustomSkinsLabel", GetStringFromTid(1079523) ) -- "Use Custom UI:"
    local skinItr
    for skinItr = 1, #SystemData.CustomUIList do
        local text = SystemData.CustomUIList[skinItr]
        if text == "" then
            ComboBoxAddMenuItem( "CustomUiWindowCustomSkinsCombo", GetStringFromTid(3000094) ) -- "Default"
        else
            ComboBoxAddMenuItem( "CustomUiWindowCustomSkinsCombo", StringToWString(text) )
        end
        
        if( SystemData.Settings.Interface.customUiName == SystemData.CustomUIList[skinItr] ) then
            ComboBoxSetSelectedMenuItem("CustomUiWindowCustomSkinsCombo", skinItr )
        end     
    end   
    ButtonSetText("CustomUiWindowOkayButton",GetStringFromTid(UO_Login_StandardDialog.TID_OKAY))
    ButtonSetText("CustomUiWindowCancelButton",GetStringFromTid(UO_Login_StandardDialog.TID_CANCEL))
    
    -- LOGIN WINDOW ELEMENTS
    LabelSetText ("LoginWindowUsernamePrompt", GetStringFromTid(Login.TID.LABEL_2))
    LabelSetText ("LoginWindowPasswordPrompt", GetStringFromTid(Login.TID.LABEL_3))
    ButtonSetText("LoginWindowLoginButton", GetStringFromTid(Login.TID.LABEL_4))

    Login.InitStreamerLoginSystem()

    -- Guard UserSettingsChanged in Login UI: in UOSA.exe, C++ UserSettingsChanged() (0x0052f70b -> 0x00497440)
    -- calls SaveCharacterSettings (0x00494270) BEFORE SaveUserSettings (0x004936d0).
    -- Calling UserSettingsChanged() while in LoginState (isConnected == false) overwrites character.xml
    -- with the empty post-logout / initial memory state!
    -- [BUG-572] Preserve the C++ original once in _G._ArtemisOrigUserSettingsChanged so relogin (which reloads
    -- Login.lua and resets Login = {}) never captures the wrapper and never self-recurses.
    if type(UserSettingsChanged) == "function" then
        if not _G._ArtemisOrigUserSettingsChanged or UserSettingsChanged ~= _G._ArtemisGuardedUserSettingsChanged then
            _G._ArtemisOrigUserSettingsChanged = UserSettingsChanged
        end
        Login.org_UserSettingsChanged = _G._ArtemisOrigUserSettingsChanged
        if not _G._ArtemisUserSettingsGuarded or UserSettingsChanged ~= _G._ArtemisGuardedUserSettingsChanged then
            _G._ArtemisGuardedUserSettingsChanged = _G._ArtemisGuardedUserSettingsChanged or function(...)
                if (SystemData and SystemData.PlayState and SystemData.PlayState.isConnected)
                    or (InterfaceCore and InterfaceCore.IsInGame) then
                    local origFn = _G._ArtemisOrigUserSettingsChanged
                    if type(origFn) == "function" then
                        return origFn(...)
                    end
                end
                return false
            end
            _G._ArtemisUserSettingsGuarded = true
            UserSettingsChanged = _G._ArtemisGuardedUserSettingsChanged
        end
    end

    if Login.StreamerMode then
        Login.ApplyStreamerAccountStageUI()
    elseif (UserData.Settings.Login.lastUserName) then
        TextEditBoxSetText("Username", StringToWString(UserData.Settings.Login.lastUserName))
    end
    ButtonSetText("Login_QuitButton",GetStringFromTid(Login.TID.LABEL_QUIT))
    ButtonSetText("CreditsButton",GetStringFromTid(Login.TID.LABEL_CREDITS))
    ButtonSetText("AccountButton",GetStringFromTid(Login.TID.LABEL_ACCOUNT))
    ButtonSetText("UOComButton",GetStringFromTid(Login.TID.LABEL_UOCOM))
    ButtonSetText("HelpButton",GetStringFromTid(Login.TID.LABEL_HELP))
    ButtonSetText("CustomUiButton",GetStringFromTid(Login.TID.LABEL_CUSTOMUI))
    
    local  verMajor, verMinor, verSub, verBuild = GetBuildVersion()
    if DoesWindowNameExist("LoginBuildArtemisVersion") then
        LabelSetText("LoginBuildArtemisVersion", L"Artemis v1.0.0 (Build 2026.12.30.0643)")
        LabelSetTextColor("LoginBuildArtemisVersion", 96, 196, 255)
    end
    LabelSetText("LoginBuildVersion", L"UOSA Client Build: " .. verMajor .. L"." .. verMinor .. L"." .. verSub .. L"." .. verBuild)
    LabelSetTextColor("LoginBuildVersion", 205, 214, 226)
    
    UOBuildTableFromCSV("Data/GameData/tipoftheday.csv", "TipoftheDayCSV")
    Login.TipoftheDayIndex = GetRandomNumber( table.getn( WindowData.TipoftheDayCSV ) ) + 1
    --LabelSetText( "LoginTipoftheDayText", L"Helpful Hint:  "..GetStringFromTid( WindowData.TipoftheDayCSV[Login.TipoftheDayIndex].TipTID ) )
    UOUnloadCSVTable("TipoftheDayCSV")

    -- SERVER SELECT WINDOW ELEMENTS
    LabelSetText("ServerSelectWindowTitle", GetStringFromTid(Login.TID.LABEL_5))
    if DoesWindowNameExist("ServerSelectWindowFavHeader") then
        LabelSetText("ServerSelectWindowFavHeader", Login.W("★"))
    end
    LabelSetText("ServerSelectWindowNameHeader", GetStringFromTid(Login.TID.LABEL_6))
    if DoesWindowNameExist("ServerSelectWindowTimeHeader") then
        if SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_JPN then
            LabelSetText("ServerSelectWindowTimeHeader", Login.W("現地時間"))
        else
            LabelSetText("ServerSelectWindowTimeHeader", L"Local Time")
        end
    end
    LabelSetText("ServerSelectWindowLatencyHeader", GetStringFromTid(Login.TID.LABEL_7))
    LabelSetText("ServerSelectWindowPopulationHeader", GetStringFromTid(Login.TID.LABEL_8))
    ButtonSetText("ServerSelectWindowOKButton", GetStringFromTid(Login.TID.LABEL_9))
    Login.LoadFavoriteShards()

    -- NDA WINDOW ELEMENTS
    ButtonSetText("EULAWindowAgreeButton", GetStringFromTid(Login.TID.LABEL_10))
    ButtonSetText("EULAWindowDisagreeButton", GetStringFromTid(Login.TID.LABEL_11))

    -- CHARACTER SELECT WINDOW ELEMENTS
    LabelSetText("CharacterSelectWindowTitle", GetStringFromTid(Login.TID.LABEL_12))
    ButtonSetText("CharacterSelectWindowPlayNowButton", GetStringFromTid(Login.TID.LABEL_13))
    ButtonSetText("CharacterSelectWindowDeleteCharacterButton", GetStringFromTid(Login.TID.LABEL_14))
    ButtonSetText("CharacterSelectWindowCreateCharacterButton", GetStringFromTid(Login.TID.LABEL_15))
    ButtonSetDisabledFlag("CharacterSelectWindowCreateCharacterButton", true)
    
    -- AUTO SELECT SHARD WINDOW ELEMENTS
    LabelSetText("AutoSelectShardWindowTitle", GetStringFromTid(Login.TID.LABEL_SELECTLOCATION))
    ButtonSetText("AutoSelectShardWindowOkayButton",GetStringFromTid(UO_Login_StandardDialog.TID_OKAY))
    ButtonSetText("AutoSelectShardWindowCancelButton",GetStringFromTid(UO_Login_StandardDialog.TID_CANCEL))

    -- Create the initial character items and hide them
    for i=1, Login.LoginStages[Login.STAGE_CHARACTERSELECT].MaxChars + 1 do
        local currentCharacterWindowName = "Character_"..i
        CreateWindowFromTemplate( currentCharacterWindowName, "CharacterListItemTemplate", "CharacterSelectContent" )
        WindowSetShowing(currentCharacterWindowName, false)
    end

    -- if the current resolution is taller than the height of the background then stretch the image
    local maxWidth, maxHeight = WindowGetDimensions("LoginBackground")
    
    local textureHeight = SystemData.screenResolution.y/InterfaceCore.scale
    local textureWidth = textureHeight*maxWidth/maxHeight
    
    DynamicImageSetTextureDimensions("LoginBackground",textureWidth,textureHeight)
    WindowSetDimensions("LoginBackground",textureWidth,textureHeight)
    DynamicImageSetTextureScale("LoginBackground",textureHeight/maxHeight)

    if( IsLoginBefore() ) then
        Login.ShowCommonBackground()
        Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
    else
        Login.SetStage(Login.STAGE_SPLASH)
    end
    
   -- CJT - this gets recalculated after you actually log in each time
   Login.MaxPossibleChars = 5


end

function Login.SetStage(curStage)
--    Debug.Print("Login.SetStage: "..curStage)
    
    if( Login.CurStageData ~= nil and Login.CurStageData.Shutdown ~= nil ) then
        Login.CurStageData.Shutdown()
    end    
    
    Login.LastLoginStage = Login.CurLoginStage
    Login.CurLoginStage = curStage
    Login.CurStageData = Login.LoginStages[Login.CurLoginStage]
    
    WindowSetShowing("Splash", false)
    WindowSetShowing("Login", false)
    WindowSetShowing("LoginWindow", false)
    WindowSetShowing("EULAWindow", false)
    WindowSetShowing("ServerSelectWindow", false)
    WindowSetShowing("CharacterSelectWindow", false)
    WindowSetShowing("CharacterCreation", false)
    CharacterCreation.HideColorPickerWindows()
    WindowSetShowing("Credits", false)    
    WindowSetShowing("AutoSelectShardWindow", false)
    
    if( DoesWindowNameExist("InternalLoginConfig") ) then
        WindowSetShowing("InternalLoginConfig", false)
    end    
    
    for index, windowName in pairs(Login.CurStageData.VisibleWindows) do
        if( DoesWindowNameExist(windowName) ) then
            WindowSetShowing(windowName, true)
        end
    end
    
    if( Login.CurStageData.Initialize ~= nil ) then
        Login.CurStageData.Initialize()
    end
    
    if( Login.LoginStages[curStage].LoginBG ~= nil ) then
        DynamicImageSetTexture("LoginBackground", Login.LoginStages[curStage].LoginBG, 0, 0) 
    end
end

function Login.ShowErrorMessage(bodyText,focusOnClose,callback)
    local okayButton = { textTid=UO_Login_StandardDialog.TID_OKAY, callback=callback }
    local windowData = 
    {
        windowName = "Login",
        titleTid = Login.TID.LABEL_NETWORK_ERROR,
        body = bodyText,
        focusOnClose = focusOnClose,
        buttons = { okayButton }
    }    
    local dialogWindowName = UO_Login_StandardDialog.CreateDialog(windowData)
    if (dialogWindowName and DoesWindowNameExist(dialogWindowName)) then
        WindowAssignFocus(dialogWindowName, true)
    else
        WindowAssignFocus("Login", true)
    end
end

function Login.ResetLoginStateAfterError()
    UndoLogin()
    ButtonSetDisabledFlag("LoginWindowLoginButton", false)
    if (Login.CurLoginStage ~= Login.STAGE_ACCOUNTPASSWORD) then
        Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
    end
end

function Login.HandleLoginFailed()    
    UndoLogin()
    ButtonSetDisabledFlag("LoginWindowLoginButton", false)

    if (SystemData.Login.statusCode == 2) then
        local curString = WindowUtils.translateMarkup(GetStringFromTid(Login.TID.LABEL_16))
        local callback = function () Login.ResetLoginStateAfterError() end
        Login.ShowErrorMessage(curString,"Username",callback)
    elseif (SystemData.Login.statusCode == 9) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_CHARTRANSFER_LOGIN_ERROR),"Username",callback)
    elseif (SystemData.Login.statusCode == 254) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_TIME_OUT),"Username",callback)
    elseif (SystemData.Login.statusCode == 255) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_SERVERCOMM_LOGIN_ERROR),"Username",callback)
    elseif (SystemData.Login.statusCode == 15) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_ACCOUNT_SUSPENDED_ERROR),"Username",callback)
    elseif (SystemData.Login.statusCode == 18) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_ACCOUNT_SUSPENDED_WEEK_ERROR),"Username",callback)
    elseif (SystemData.Login.statusCode == 16) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_UNDERAGE_ACCOUNT),"Username",callback)
    elseif (SystemData.Login.statusCode == 17) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_AGE_VERIFICATION_REQUIRED),"Username",callback)
    else
        TextEditBoxSetText("Password", L"")
        local callback = function () Login.ResetLoginStateAfterError() end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_GENERAL_LOGIN_ERROR), "Password", callback)
    end
end


function Login.HandleLoginDelay()
    --Debug.Print("HandleLoginDelay")
    if SystemData and SystemData.Login and SystemData.Login.loginDelay then
        minDelay = (SystemData.Login.loginDelay - 1) * 10
        maxDelay = SystemData.Login.loginDelay * 10
        --Debug.Print("SystemData.Login.loginDelay: "..SystemData.Login.loginDelay)
    else       
        minDelay = 0  -- Default or error handling value
        maxDelay = 0  -- Default or error handling value
       -- Debug.Print("SystemData.Login.loginDelay: nil"..SystemData.Login.loginDelay)
    end
end

function Login.HandleLoginRejected()    
    UndoLogin()
    ButtonSetDisabledFlag("LoginWindowLoginButton", false)

    if (SystemData.Login.statusCode == 1) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_CHARDOESNTEXIST_LOGIN_ERROR),"Username",callback)
    elseif (SystemData.Login.statusCode == 2) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_ALREADYPLAYING_LOGIN_ERROR),"Username",callback)
    elseif (SystemData.Login.statusCode == 3) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_17),"Username",callback)
    elseif (SystemData.Login.statusCode == 5) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_18),"Username",callback)
    elseif (SystemData.Login.statusCode == 10) then
        --local callback = function () WindowSetShowing ( "CharacterCreation", true); CharacterCreation.ShowApproveWindow() end
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        WindowSetShowing ( "CharacterCreation", false)
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_19),"ApproveNameWindowVal", callback)
        TextEditBoxSetText("ApproveNameWindowVal", L"")
    elseif (SystemData.Login.statusCode == 6) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_OUTOFSYNC_LOGIN_ERROR),"Username",callback)
    elseif(SystemData.Login.statusCode == 12)then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_EJ_CHAR_CAP),"Username",callback)
    elseif( SystemData.Login.statusCode == 13 or SystemData.Login.statusCode == 14) then
        local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
        --Debug.Print("HandleLoginRejected")
        if SystemData and SystemData.Login and SystemData.Login.loginDelay then
            minDelay = (SystemData.Login.loginDelay - 1) * 10
            maxDelay = SystemData.Login.loginDelay * 10
            --Debug.Print("SystemData.Login.loginDelay: "..SystemData.Login.loginDelay)
        else
            minDelay = 0  -- Default or error handling value
            maxDelay = 0  -- Default or error handling value
            --Debug.Print("SystemData.Login.loginDelay: nil"..SystemData.Login.loginDelay)
        end
        -- Determine the appropriate token for the message based on the status code
        local messageToken
        if SystemData.Login.statusCode == 13 then
            messageToken = Login.TID.LABEL_CHAR_CREATION_WAIT_SHORT
        else
            messageToken = Login.TID.LABEL_CHAR_CREATION_WAIT_LONG
        end

        -- Show error message with dynamic delay times
        Login.ShowErrorMessage(
            ReplaceTokens(GetStringFromTid(messageToken), {towstring(minDelay), towstring(maxDelay)}),
            "Username",
            callback
        )
    else
        TextEditBoxSetText("Password", L"")
        local callback = function () Login.ResetLoginStateAfterError() end
        Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_GENERAL_LOGIN_ERROR), "Password", callback)
    end
end

function Login.HandleLoginConnectFailed()    
    UndoLogin()
    ButtonSetDisabledFlag("LoginWindowLoginButton", false)
    local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
    Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_CONNECTION_FAILED),"Username",callback)
end

function Login.HandleLoginConnectLost()    
    UndoLogin()
    ButtonSetDisabledFlag("LoginWindowLoginButton", false)
    local callback = function () Login.SetStage(Login.STAGE_ACCOUNTPASSWORD) end
    Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_CONNECTION_LOST),"Username",callback)
end

function Login.UpdateTime(timePassed)
    if( Login.CurLoginStage == Login.STAGE_SPLASH ) then
        Login.CurStageData.Timer = Login.CurStageData.Timer + timePassed
        if ( Login.CurStageData.Timer > Login.CurStageData.Delay ) then
            Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
        end
    elseif( Login.CurLoginStage == Login.STAGE_SERVERSELECT ) then
        Login.CurStageData.Timer = Login.CurStageData.Timer + timePassed
        if ( Login.CurStageData.Timer > Login.CurStageData.ShardUpdateDelay ) then
            Login.UpdateServerPings()
            Login.CurStageData.Timer = 0.0
        end
    end
end

------------- SPLASH STAGE BEGIN ---------------

Login.LoginStages[Login.STAGE_SPLASH].Initialize = function ()
    WindowSetShowing("LoginBackground",false)   
    WindowSetShowing("Login_QuitButton",false)
    WindowSetShowing("CreditsButton",false)  
    WindowSetShowing("AccountButton",false)    
    WindowSetShowing("UOComButton",false)
    WindowSetShowing("CustomUiButton",false)
    WindowSetShowing("HelpButton",false)
    if DoesWindowNameExist("StreamerLoginBar") then
        WindowSetShowing("StreamerLoginBar", false)
    end
    if DoesWindowNameExist("StreamerLoginConfigWindow") then
        WindowSetShowing("StreamerLoginConfigWindow", false)
    end
    if DoesWindowNameExist("StreamerLoginMappingWindow") then
        WindowSetShowing("StreamerLoginMappingWindow", false)
    end

    -- set the splash image based on language
    if( Login.CurStageData.SplashImages[SystemData.Settings.Language.type] ~= nil ) then
        Login.CurStageData.SplashImages.CurImage = Login.CurStageData.SplashImages[SystemData.Settings.Language.type]
    end

    if(math.random(0,2) > 0) then
        Login.CurStageData.SplashImages.CurImage = Login.LoginStages[Login.STAGE_SPLASH].SplashImages.NewLegacyImageENG

        if(SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_JPN) then
            Login.CurStageData.SplashImages.CurImage = Login.LoginStages[Login.STAGE_SPLASH].SplashImages.NewLegacyImageJPN
        end
    end


    
    local maxWidth = 2048
    local maxHeight = 1024
    
    local textureHeight = SystemData.screenResolution.y/InterfaceCore.scale
    local textureWidth = textureHeight*maxWidth/maxHeight
    
    DynamicImageSetTextureDimensions("Splash",textureWidth,textureHeight)
    WindowSetDimensions("Splash",textureWidth,textureHeight)
    DynamicImageSetTexture("Splash", Login.CurStageData.SplashImages.CurImage, 0, 0 )
    DynamicImageSetTextureScale("Splash",textureHeight/maxHeight)
        
    Login.CurStageData.Timer = 0.0
end

Login.LoginStages[Login.STAGE_SPLASH].Shutdown = function ()
    --Loads the buttons and the back ground, quit button and left dragon image
    Login.ShowCommonBackground()
end

function Login.ShowCommonBackground()
    WindowSetShowing("LoginBackground",true)    
    WindowSetShowing("Login_QuitButton",true)
    WindowSetShowing("CreditsButton",true)      
    WindowSetShowing("AccountButton",true)    
    WindowSetShowing("UOComButton",true)
    WindowSetShowing("CustomUiButton",true)
    WindowSetShowing("HelpButton",true)
    if DoesWindowNameExist("StreamerLoginBar") then
        WindowSetShowing("StreamerLoginBar", true)
        Login.UpdateStreamerBarUI()
    end
end

--------  ACCOUNTPASSWORD STAGE BEGIN --------

Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Initialize = function ()
    UndoLogin()

    ButtonSetDisabledFlag("LoginWindowLoginButton", false)
    Login.ApplyStreamerAccountStageUI()
    
    if Login.StreamerMode then
        WindowAssignFocus("LoginWindow", true)
    elseif (UserData.Settings.Login.lastUserName ~= nil and
        UserData.Settings.Login.lastUserName ~= L"" and
        TextEditBoxGetText("Username") ~= nil and
        TextEditBoxGetText("Username") ~= L"") then
        WindowAssignFocus("Password", true)
    else
        WindowAssignFocus("Username", true)
    end
end

function Login.ToggleLogin()    
    if (ButtonGetDisabledFlag("LoginWindowLoginButton") == true) then
        return
    end
    if (DoesWindowNameExist("LoginDialog") == true) then
        return
    end

    UndoLogin()
    ButtonSetDisabledFlag("LoginWindowLoginButton", true)

    local resolvedAcct, resolvedPass = Login.ResolveLoginCredentials(Username.Text, Password.Text)
    Login.CurStageData.Account = resolvedAcct
    Login.CurStageData.Password = resolvedPass

    --Debug.Print("login request with username = "..username)
    TryLogin(Login.CurStageData.Account, Login.CurStageData.Password)        
    -- login progress resumes with either HandleLoginFailed, or UpdateShardList events
end

function Login.HandleUpdateShardList()
    if( SystemData.Login.accepted == true ) then
        Login.SetStage(Login.STAGE_SERVERSELECT)
    else
        Login.SetStage(Login.STAGE_EULA)
    end    
end

function Login.GoBackToSplash()
    Login.SetStage(Login.STAGE_SPLASH)
end

-------------- EULA STAGE BEGIN ----------------

Login.LoginStages[Login.STAGE_EULA].Initialize = function ()
    if( SystemData.Login.accepted == true ) then
        Login.SetStage(Login.STAGE_SERVERSELECT)
    end
end

function Login.ToggleEULAAgree()
    SetAgreementAccepted()
    SystemData.Login.accepted = true
    Login.SetStage(Login.STAGE_SERVERSELECT)        
end

--------- SERVER SELECT STAGE BEGIN -------------

--------- SERVER SELECT STAGE BEGIN -------------

----------------------------------------------------------------
-- Favorite Shards Persistence (.dat) & Legacy Waypoint Self-Heal (BUG-619 / BUG-620)
----------------------------------------------------------------
-- BUG-620: Pure string.find helpers (UOSA LuaPlus string.gmatch returns 0 tokens!)
function Login.SplitByPipe(str)
    local out = {}
    if type(str) ~= "string" or str == "" then return out end
    local pos = 1
    local len = string.len(str)
    while pos <= len do
        local sep = string.find(str, "|", pos, true)
        if sep then
            out[#out + 1] = string.sub(str, pos, sep - 1)
            pos = sep + 1
            if pos == len + 1 then
                out[#out + 1] = ""
            end
        else
            out[#out + 1] = string.sub(str, pos)
            break
        end
    end
    return out
end

function Login.ParseFavShardPayload(payload)
    local loadedTable = {}
    local count = 0
    if type(payload) ~= "string" or payload == "" or payload == "NONE" then
        return loadedTable, 0
    end
    local pos = 1
    while true do
        local sIdx, eIdx = string.find(payload, "%d+", pos)
        if not sIdx then break end
        local sid = tonumber(string.sub(payload, sIdx, eIdx))
        if sid and sid >= 0 and not loadedTable[sid] then
            loadedTable[sid] = true
            count = count + 1
        end
        pos = eIdx + 1
    end
    return loadedTable, count
end

-- BUG-620: UOSA C++ stores XML icon = displayIndex - 1 (displayIndex = xml_icon + 1).
-- Verify dynamically from uncontaminated RADAR[14] (official XML icon="22" -> displayIndex=23); default +1 for live UOSA.
function Login.ResolveWaypointDisplayOffset(dt)
    if type(dt) == "table" and type(dt.RADAR) == "table" and dt.RADAR[14] and type(dt.RADAR[14].displayIndex) == "number" then
        local r14 = dt.RADAR[14].displayIndex
        if r14 == 23 then return 1 end
        if r14 == 22 then return 0 end
    end
    return 1
end

function Login.ReadFavShardsFromFile(filePath)
    if not filePath or filePath == "" then return false, {}, 0 end
    if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
        return false, {}, 0
    end
    local logName = "ArtemisFavShardsLoader"
    pcall(TextLogDestroy, logName)
    pcall(TextLogCreate, logName, 64)
    if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
    pcall(TextLogLoadFromFile, logName, filePath)
    local okNum, count = pcall(TextLogGetNumEntries, logName)
    local foundRecord = false
    local loadedTable = {}
    local loadedCount = 0
    if okNum and type(count) == "number" and count > 0 then
        for i = 0, count - 1 do
            local okEntry, _, _, textW = pcall(TextLogGetEntry, logName, i)
            if okEntry and textW and textW ~= L"" then
                local rawLine = WStringToString(textW)
                local markerPos = string.find(rawLine, "FAV|", 1, true)
                if markerPos then
                    foundRecord = true
                    local payload = string.sub(rawLine, markerPos + 4)
                    payload = string.gsub(payload, "[\r\n%s]+$", "")
                    loadedTable, loadedCount = Login.ParseFavShardPayload(payload)
                end
            end
        end
    end
    pcall(TextLogDestroy, logName)
    return foundRecord, loadedTable, loadedCount
end

function Login.WriteFavShardsToFile(filePath, lineStr)
    if not filePath or filePath == "" then return false end
    if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
        return false
    end
    local logName = "ArtemisFavShardsSaver"
    pcall(TextLogDestroy, logName)
    pcall(TextLogCreate, logName, 64)
    if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
    if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
    if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
    if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
    if TextLogClear then pcall(TextLogClear, logName) end
    pcall(TextLogSetIncrementalSaving, logName, true, filePath)
    pcall(TextLogAddEntry, logName, 1, StringToWString(lineStr))
    pcall(TextLogDestroy, logName)
    return true
end

-- BUG-619 / BUG-620: Repair any legacy Artemis-contaminated WaypointDisplay entries (>= 2000 on ATLAS[14], >= 1000 on RADAR[4..13]).
-- Never touches normal/custom values (< 1000 / < 2000) and never calls UserSettingsChanged() on the Login screen.
function Login.HealContaminatedWaypoints(healAtlas, healRadar)
    if not (WindowData and WindowData.WaypointDisplay) then
        return 0
    end
    local doRegister = (WindowData.WaypointDisplay.Type ~= nil and RegisterWindowData ~= nil and UnregisterWindowData ~= nil)
    if doRegister then
        pcall(UnregisterWindowData, WindowData.WaypointDisplay.Type, 0)
        pcall(RegisterWindowData, WindowData.WaypointDisplay.Type, 0)
    end
    local healed = 0
    local dt = WindowData.WaypointDisplay.displayTypes
    if type(dt) == "table" and UOSetWaypointTypeDisplayInfo then
        local wpOffset = Login.ResolveWaypointDisplayOffset(dt)
        if healAtlas ~= false and type(dt.ATLAS) == "table" then
            local a14 = dt.ATLAS[14]
            if a14 and type(a14.displayIndex) == "number" and a14.displayIndex >= (Login.STREAMER_MAGIC_OFFSET or 2000) then
                pcall(UOSetWaypointTypeDisplayInfo, 14, "ATLAS", (Login.DEFAULT_ATLAS_PLAYER_ICON or 22) + wpOffset, true)
                healed = healed + 1
            end
        end
        if healRadar ~= false and type(dt.RADAR) == "table" then
            local radar = dt.RADAR
            local favOffset = Login.FAV_MAGIC_OFFSET or 1000
            for wtype = 4, 13 do
                local entry = radar[wtype]
                if entry and type(entry.displayIndex) == "number" and entry.displayIndex >= favOffset then
                    local def = Login.DEFAULT_RADAR_WAYPOINT_DEFS and Login.DEFAULT_RADAR_WAYPOINT_DEFS[wtype]
                    if def then
                        pcall(UOSetWaypointTypeDisplayInfo, wtype, "RADAR", def.icon + wpOffset, def.toggle)
                        healed = healed + 1
                    end
                end
            end
        end
    end
    if doRegister then
        pcall(UnregisterWindowData, WindowData.WaypointDisplay.Type, 0)
    end
    return healed
end

function Login.LoadFavoriteShards()
    -- 1. Load from BOTH primary & fallback .dat stores; prefer non-empty shard list
    local f1, t1, c1 = Login.ReadFavShardsFromFile(Login.FAV_SHARDS_FILE)
    local f2, t2, c2 = Login.ReadFavShardsFromFile(Login.FAV_SHARDS_FILE_FALLBACK)
    local loadedFromFile = (f1 == true or f2 == true)
    local loadedTable = {}
    local loadedCount = 0
    if c1 >= c2 and c1 > 0 then
        loadedTable, loadedCount = t1, c1
    elseif c2 > 0 then
        loadedTable, loadedCount = t2, c2
    end
    if loadedFromFile then
        Login.FavoriteShards = loadedTable
    end

    -- 2. Inspect legacy RADAR[4..13] WaypointDisplay:
    --    Migrate if .dat is missing OR if .dat only had FAV|NONE while legacy RADAR still holds shards;
    --    ALWAYS Self-Heal >= 1000 back to official Default UI values with displayIndex = xml_icon + offset.
    if WindowData and WindowData.WaypointDisplay then
        local doRegister = (WindowData.WaypointDisplay.Type ~= nil and RegisterWindowData ~= nil and UnregisterWindowData ~= nil)
        if doRegister then
            pcall(UnregisterWindowData, WindowData.WaypointDisplay.Type, 0)
            pcall(RegisterWindowData, WindowData.WaypointDisplay.Type, 0)
        end
        local dt = WindowData.WaypointDisplay.displayTypes
        local radar = dt and dt.RADAR
        if type(radar) == "table" then
            local wpOffset = Login.ResolveWaypointDisplayOffset(dt)
            local foundLegacy = false
            local legacyTable = {}
            local legacyCount = 0
            local favOffset = Login.FAV_MAGIC_OFFSET or 1000
            for chunkIdx = 1, 10 do
                local wtype = 3 + chunkIdx -- types 4..13 (covers shardNum 0..199)
                if radar[wtype] and type(radar[wtype].displayIndex) == "number" and radar[wtype].displayIndex >= favOffset then
                    foundLegacy = true
                    local mask = math.floor(radar[wtype].displayIndex - favOffset)
                    local baseShardId = (chunkIdx - 1) * 20
                    for bit = 0, 19 do
                        if (mask % 2) == 1 then
                            local sid = baseShardId + bit
                            if not legacyTable[sid] then
                                legacyTable[sid] = true
                                legacyCount = legacyCount + 1
                            end
                        end
                        mask = math.floor(mask / 2)
                    end
                    local def = Login.DEFAULT_RADAR_WAYPOINT_DEFS and Login.DEFAULT_RADAR_WAYPOINT_DEFS[wtype]
                    if def and UOSetWaypointTypeDisplayInfo then
                        pcall(UOSetWaypointTypeDisplayInfo, wtype, "RADAR", def.icon + wpOffset, def.toggle)
                    end
                end
            end
            if foundLegacy and ((not loadedFromFile) or (loadedCount == 0 and legacyCount > 0)) then
                Login.FavoriteShards = legacyTable
                Login.SaveFavoriteShards()
            end
        end
        if doRegister then
            pcall(UnregisterWindowData, WindowData.WaypointDisplay.Type, 0)
        end
    end
end

function Login.SaveFavoriteShards()
    -- BUG-619: Persist exclusively to dedicated .dat files; NEVER write to UserSettings.xml Waypoints.
    local ids = {}
    if type(Login.FavoriteShards) == "table" then
        for sid, enabled in pairs(Login.FavoriteShards) do
            if enabled == true and type(sid) == "number" and sid >= 0 then
                ids[#ids + 1] = math.floor(sid)
            end
        end
    end
    table.sort(ids)
    local payload = "NONE"
    if #ids > 0 then
        local parts = {}
        for i = 1, #ids do
            parts[i] = tostring(ids[i])
        end
        payload = table.concat(parts, ",")
    end
    local lineStr = "FAV|" .. payload
    Login.WriteFavShardsToFile(Login.FAV_SHARDS_FILE, lineStr)
    Login.WriteFavShardsToFile(Login.FAV_SHARDS_FILE_FALLBACK, lineStr)
end

function Login.IsFavoriteShard(serverId)
    return serverId ~= nil and Login.FavoriteShards[serverId] == true
end

function Login.OnFavButtonDblClk()
    -- Prevent double-clicking the favorite button from triggering shard login
end

function Login.FavButtonOnMouseOver()
    local buttonName = SystemData.ActiveWindow.name
    local serverId = WindowGetId(buttonName)
    local msg
    if SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_JPN then
        if Login.IsFavoriteShard(serverId) then
            msg = Login.W("★ お気に入り解除 (クリックで解除)")
        else
            msg = Login.W("☆ お気に入り登録 (一覧の最上部に固定)")
        end
    else
        if Login.IsFavoriteShard(serverId) then
            msg = L"Remove from Favorite Shards"
        else
            msg = L"Add to Favorite Shards (Pin to Top)"
        end
    end
    Tooltips.CreateTextOnlyTooltip(buttonName, msg)
    Tooltips.Finalize()
    Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_LEFT)
end

function Login.OnToggleFavoriteShard()
    local buttonName = SystemData.ActiveWindow.name
    local serverId = WindowGetId(buttonName)
    if serverId == nil or serverId < 0 then
        return
    end
    local prevSelected = Login.CurStageData and Login.CurStageData.CurShardNum or UserData.Settings.Login.lastShardSelected
    if Login.IsFavoriteShard(serverId) then
        Login.FavoriteShards[serverId] = nil
    else
        Login.FavoriteShards[serverId] = true
    end
    Login.SaveFavoriteShards()
    if prevSelected ~= nil then
        UserData.Settings.Login.lastShardSelected = prevSelected
    end
    local orderByRegion = true
    if Login.CurStageData and Login.CurStageData.LastOrderByRegion ~= nil then
        orderByRegion = Login.CurStageData.LastOrderByRegion
    end
    Login.DrawShardList(orderByRegion)
end

----------------------------------------------------------------
-- TimeZone / Local Time Helpers
----------------------------------------------------------------
function Login.GetShardRegionAndOffset(shard)
    if not shard then return "UTC", 0 end
    local serverId = shard.shardNum
    local tz = shard.timeZone or 0

    if Login.SearchShardNumTable(Login.ProductionShards[3], serverId) then
        return "JP", 9
    elseif Login.SearchShardNumTable(Login.ProductionShards[5], serverId) then
        return "KR", 9
    elseif Login.SearchShardNumTable(Login.ProductionShards[6], serverId) or tz == 248 then
        return "TW", 8
    elseif Login.SearchShardNumTable(Login.ProductionShards[7], serverId) or tz == 246 then
        return "OCE", 10
    elseif Login.SearchShardNumTable(Login.ProductionShards[4], serverId) then
        return "EU", 0
    elseif Login.SearchShardNumTable(Login.ProductionShards[1], serverId) then
        return "US-E", -5
    elseif Login.SearchShardNumTable(Login.ProductionShards[2], serverId) then
        return "US-W", -8
    end

    if tz == 50 then
        return "TC", -5
    elseif tz == 247 then
        return "JP", 9
    elseif tz == 0 then
        return "EU", 0
    elseif tz == 5 then
        return "US-E", -5
    elseif tz == 6 then
        return "US-C", -6
    elseif tz == 7 then
        return "US-M", -7
    elseif tz == 8 then
        return "US-W", -8
    elseif tz > 128 then
        local off = 256 - tz
        return string.format("UTC+%d", off), off
    else
        local off = -tz
        return string.format("UTC%d", off), off
    end
end

function Login.UnixTimeToMonthDayHourMin(epochSec)
    local days = math.floor(epochSec / 86400)
    local remSec = epochSec - (days * 86400)
    local hh = math.floor(remSec / 3600)
    local mm = math.floor((remSec % 3600) / 60)

    -- Howard Hinnant's civil_from_days algorithm (exact Gregorian date from days since 1970-01-01)
    local z = days + 719468
    local era = math.floor((z >= 0 and z or (z - 146096)) / 146097)
    local doe = z - (era * 146097)
    local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
    local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
    local mp = math.floor((5 * doy + 2) / 153)
    local day = doy - math.floor((153 * mp + 2) / 5) + 1
    local month = mp + (mp < 10 and 3 or -9)

    return month, day, hh, mm
end

function Login.GetShardLocalTimeText(shard)
    local regionTag, utcOffset = Login.GetShardRegionAndOffset(shard)
    if GetCurrentDateTime then
        local ok, utcTimestamp = pcall(GetCurrentDateTime)
        if ok and type(utcTimestamp) == "number" and utcTimestamp > 0 then
            local localSec = math.floor(utcTimestamp + (utcOffset * 3600))
            local month, day, hh, mm = Login.UnixTimeToMonthDayHourMin(localSec)
            return StringToWString(string.format("%02d/%02d %02d:%02d (%s)", month, day, hh, mm, regionTag))
        end
    end
    local sign = (utcOffset >= 0) and "+" or ""
    return StringToWString(string.format("%s (UTC%s%d)", regionTag, sign, utcOffset))
end

function Login.GetShardByServerId(serverId)
    if not Login.CurStageData or not Login.CurStageData.SortedShardList then return nil end
    for _, shard in pairs(Login.CurStageData.SortedShardList) do
        if shard.shardNum == serverId then
            return shard
        end
    end
    return nil
end

function Login.HideAllSortButtons()
    WindowSetShowing("ServerSelectWindowNameHeaderSortButton", false)
    if DoesWindowNameExist("ServerSelectWindowTimeHeaderSortButton") then
        WindowSetShowing("ServerSelectWindowTimeHeaderSortButton", false)
    end
    WindowSetShowing("ServerSelectWindowLatencyHeaderSortButton", false)
    WindowSetShowing("ServerSelectWindowPopulationHeaderSortButton", false)
end

function Login.DestroyAllShardListItems()
    local stageData = Login.LoginStages and Login.LoginStages[Login.STAGE_SERVERSELECT]
    local curNum = (Login.CurStageData and tonumber(Login.CurStageData.NumShards))
        or (stageData and tonumber(stageData.NumShards)) or 0
    local maxCreated = tonumber(Login.MaxCreatedShardRows) or 0
    local limit = math.max(curNum, maxCreated, 64)
    for i = 1, limit do
        local listItem = "shard_" .. i
        if DoesWindowNameExist and DoesWindowNameExist(listItem) then
            DestroyWindow(listItem)
        end
    end
    Login.MaxCreatedShardRows = 0
    if Login.CurStageData then
        Login.CurStageData.NumShards = 0
    end
end

Login.LoginStages[Login.STAGE_SERVERSELECT].Initialize = function ()
    -- BUG-568: Clean up any stale shard_* rows before rebuilding the list
    Login.DestroyAllShardListItems()

    Login.CurStageData.CurShardNum = nil
    Login.CurStageData.NumShards = 0
    Login.CurStageData.Timer = 0.0
    Login.CurStageData.SortedShardList = {}
    Login.CurStageData.LastOrderByRegion = true
    
    Login.LoadFavoriteShards()
    if Login.LearnShardListFromServer then
        Login.LearnShardListFromServer()
    end
    WindowAssignFocus("ServerSelectWindow",true)
    
    LabelSetText("ServerSelectWindowAutoSelectShard", GetStringFromTid(Login.TID.LABEL_AUTOSELECTSHARD) ) -- "Help me pick a shard!"

    ButtonSetDisabledFlag("ServerSelectWindowOKButton", true)

    -- BUG-568: Traverse shardList in stable ascending numeric key order & deduplicate by serverId (shardNum)
    local shardList = (SystemData and SystemData.Login and SystemData.Login.shardList) or {}
    local orderedKeys = {}
    local extraKeys = {}
    for k, _ in pairs(shardList) do
        if type(k) == "number" then
            table.insert(orderedKeys, k)
        else
            table.insert(extraKeys, k)
        end
    end
    table.sort(orderedKeys)
    for i = 1, #extraKeys do
        table.insert(orderedKeys, extraKeys[i])
    end

    local seenServerIds = {}
    for _, key in ipairs(orderedKeys) do
        local shard = shardList[key]
        if type(shard) == "table" then
            local serverId = tonumber(shard.shardNum)
            local rawName = (type(shard.shardName) == "string") and shard.shardName or ""
            local trimmedName = string.gsub(string.gsub(rawName, "^%s+", ""), "%s+$", "")

            if serverId ~= nil and serverId >= 0 and trimmedName ~= "" and not seenServerIds[serverId] then
                seenServerIds[serverId] = true
                Login.CurStageData.SortedShardList[Login.CurStageData.NumShards + 1] = shard
                Login.CurStageData.NumShards = Login.CurStageData.NumShards + 1
                if Login.CurStageData.NumShards > (Login.MaxCreatedShardRows or 0) then
                    Login.MaxCreatedShardRows = Login.CurStageData.NumShards
                end
                local currentServerListItem = "shard_" .. Login.CurStageData.NumShards
                if not DoesWindowNameExist(currentServerListItem) then
                    CreateWindowFromTemplate( currentServerListItem, "ServerListItemTemplate", "ServerSelectContent" )
                end
            end
        end
    end
    
    Login.InitialSort() 
end

function Login.InitialSort()
    table.sort (Login.CurStageData.SortedShardList, function (a,b)  return (a.shardName < b.shardName) end)
    Login.DrawShardList(true)
    Login.HideAllSortButtons()
end

function Login.SortByShardName()
    local isPressed = ButtonGetPressedFlag("ServerSelectWindowNameHeaderSortButton")
    ButtonSetPressedFlag("ServerSelectWindowNameHeaderSortButton", not isPressed)
    
    if (ButtonGetPressedFlag("ServerSelectWindowNameHeaderSortButton") == true) then
        table.sort (Login.CurStageData.SortedShardList, function (a,b)  return (a.shardName < b.shardName) end)
    else
        table.sort (Login.CurStageData.SortedShardList, function (a,b)  return (a.shardName > b.shardName) end)
    end
    
    Login.DrawShardList(false)
    
    Login.HideAllSortButtons()
    WindowSetShowing("ServerSelectWindowNameHeaderSortButton", true)
    
    if DoesWindowNameExist("ServerSelectWindowTimeHeaderSortButton") then
        ButtonSetPressedFlag("ServerSelectWindowTimeHeaderSortButton", false)
    end
    ButtonSetPressedFlag("ServerSelectWindowLatencyHeaderSortButton", false)
    ButtonSetPressedFlag("ServerSelectWindowPopulationHeaderSortButton", false)
end

function Login.SortByTimeZone()
    if not DoesWindowNameExist("ServerSelectWindowTimeHeaderSortButton") then return end
    local isPressed = ButtonGetPressedFlag("ServerSelectWindowTimeHeaderSortButton")
    ButtonSetPressedFlag("ServerSelectWindowTimeHeaderSortButton", not isPressed)

    if (ButtonGetPressedFlag("ServerSelectWindowTimeHeaderSortButton") == true) then
        table.sort(Login.CurStageData.SortedShardList, function(a, b)
            local _, offA = Login.GetShardRegionAndOffset(a)
            local _, offB = Login.GetShardRegionAndOffset(b)
            if offA == offB then
                return a.shardName < b.shardName
            end
            return offA > offB
        end)
    else
        table.sort(Login.CurStageData.SortedShardList, function(a, b)
            local _, offA = Login.GetShardRegionAndOffset(a)
            local _, offB = Login.GetShardRegionAndOffset(b)
            if offA == offB then
                return a.shardName > b.shardName
            end
            return offA < offB
        end)
    end

    Login.DrawShardList(false)

    Login.HideAllSortButtons()
    WindowSetShowing("ServerSelectWindowTimeHeaderSortButton", true)

    ButtonSetPressedFlag("ServerSelectWindowNameHeaderSortButton", false)
    ButtonSetPressedFlag("ServerSelectWindowLatencyHeaderSortButton", false)
    ButtonSetPressedFlag("ServerSelectWindowPopulationHeaderSortButton", false)
end

function Login.SortByLatency()
    local isPressed = ButtonGetPressedFlag("ServerSelectWindowLatencyHeaderSortButton")
    ButtonSetPressedFlag("ServerSelectWindowLatencyHeaderSortButton", not isPressed)

    if (ButtonGetPressedFlag("ServerSelectWindowLatencyHeaderSortButton") == true) then
        table.sort (Login.CurStageData.SortedShardList, function (a,b)  ashardLatency, apacketLoss = GetShardPingInfo(a.shardNum);
                                                                bshardLatency, bpacketLoss = GetShardPingInfo(b.shardNum);
                                                                if (ashardLatency ~= nil and bshardLatency ~= nil) then
                                                                    if ashardLatency == bshardLatency then
                                                                        return (a.shardName < b.shardName)
                                                                    end
                                                                    return (ashardLatency < bshardLatency)
                                                                else
                                                                    return false
                                                                end
                                                                end)
    else
        table.sort (Login.CurStageData.SortedShardList, function (a,b)  ashardLatency, apacketLoss = GetShardPingInfo(a.shardNum);
                                                                bshardLatency, bpacketLoss = GetShardPingInfo(b.shardNum);
                                                                if (ashardLatency ~= nil and bshardLatency ~= nil) then
                                                                    if ashardLatency == bshardLatency then
                                                                        return (a.shardName > b.shardName)
                                                                    end
                                                                    return (ashardLatency > bshardLatency)
                                                                else
                                                                    return false
                                                                end
                                                                end)
    end
    
    Login.DrawShardList(false)
    
    Login.HideAllSortButtons()
    WindowSetShowing("ServerSelectWindowLatencyHeaderSortButton", true)
    
    ButtonSetPressedFlag("ServerSelectWindowNameHeaderSortButton", false)
    if DoesWindowNameExist("ServerSelectWindowTimeHeaderSortButton") then
        ButtonSetPressedFlag("ServerSelectWindowTimeHeaderSortButton", false)
    end
    ButtonSetPressedFlag("ServerSelectWindowPopulationHeaderSortButton", false)
end

function Login.SortByPopulation()
    local isPressed = ButtonGetPressedFlag("ServerSelectWindowPopulationHeaderSortButton")
    ButtonSetPressedFlag("ServerSelectWindowPopulationHeaderSortButton", not isPressed)
    
    if (ButtonGetPressedFlag("ServerSelectWindowPopulationHeaderSortButton") == true) then
        table.sort (Login.CurStageData.SortedShardList, function (a,b)
                                                            if ( a.population == b.population ) then
                                                                local apct = a.percentFull or 0
                                                                local bpct = b.percentFull or 0
                                                                if apct == bpct then
                                                                    return (a.shardName < b.shardName)
                                                                end
                                                                return (apct > bpct)
                                                            else
                                                                return (a.population > b.population)
                                                            end
                                                        end)
    else
        table.sort (Login.CurStageData.SortedShardList, function (a,b)
                                                            if ( a.population == b.population ) then
                                                                local apct = a.percentFull or 0
                                                                local bpct = b.percentFull or 0
                                                                if apct == bpct then
                                                                    return (a.shardName > b.shardName)
                                                                end
                                                                return (apct < bpct)
                                                            else
                                                                return (a.population < b.population)
                                                            end
                                                        end)
    end
    
    Login.DrawShardList(false)
    
    Login.HideAllSortButtons()
    WindowSetShowing("ServerSelectWindowPopulationHeaderSortButton", true)
    
    ButtonSetPressedFlag("ServerSelectWindowNameHeaderSortButton", false)
    if DoesWindowNameExist("ServerSelectWindowTimeHeaderSortButton") then
        ButtonSetPressedFlag("ServerSelectWindowTimeHeaderSortButton", false)
    end
    ButtonSetPressedFlag("ServerSelectWindowLatencyHeaderSortButton", false)
end

function Login.SetRowSelectionState(listItem, isSelected)
    ButtonSetPressedFlag(listItem.."Name", isSelected)
    if DoesWindowNameExist(listItem.."LocalTime") then
        ButtonSetPressedFlag(listItem.."LocalTime", isSelected)
    end
    if DoesWindowNameExist(listItem.."LatencyText") then
        ButtonSetPressedFlag(listItem.."LatencyText", isSelected)
    end
    ButtonSetPressedFlag(listItem.."Population", isSelected)
end

function Login.DrawShardList(bOrderByRegion)
    Login.CurStageData.LastOrderByRegion = bOrderByRegion
    Login.CurStageData.CurShardNum = nil
    Login.CurStageData.NumShards = 0
    Login.CurStageData.Timer = 0.0
    
    local sortedShardList = Login.CurStageData.SortedShardList
    local previousServerListItem = nil  
    local currentShardWindowName = nil
    local favoriteShardList = {}
    local primaryProductionShardList = {}
    local remainingProductionShardList = {}
    local remainingTestShardList = {}
    
    local seenDrawIds = {}
    for index, shard in ipairs(sortedShardList) do
        local serverId = tonumber(shard and shard.shardNum)
        local shardName = shard and shard.shardName

        if (shardName ~= nil and shardName ~= "" and serverId ~= nil and serverId >= 0 and not seenDrawIds[serverId]) then
            seenDrawIds[serverId] = true
            local pct = shard.percentFull or 0
            local popLabel = "Low"
            if (shard.population == SystemData.Login.MEDIUM_POPULATION) then
                popLabel = "Medium"
            elseif (shard.population == SystemData.Login.HIGH_POPULATION) then
                popLabel = "High"
            end
            local population = StringToWString(string.format("%s (%d%%)", popLabel, pct))
            
            Login.CurStageData.NumShards = Login.CurStageData.NumShards + 1
            local currentServerListItem = "shard_"..Login.CurStageData.NumShards
            if not DoesWindowNameExist(currentServerListItem) then
                CreateWindowFromTemplate( currentServerListItem, "ServerListItemTemplate", "ServerSelectContent" )
                if Login.CurStageData.NumShards > (Login.MaxCreatedShardRows or 0) then
                    Login.MaxCreatedShardRows = Login.CurStageData.NumShards
                end
            end
            local isFav = Login.IsFavoriteShard(serverId)

            WindowClearAnchors(currentServerListItem)
            WindowSetShowing(currentServerListItem, false)

            if DoesWindowNameExist(currentServerListItem.."FavButton") then
                if isFav then
                    ButtonSetText(currentServerListItem.."FavButton", Login.W("★"))
                    ButtonSetPressedFlag(currentServerListItem.."FavButton", true)
                else
                    ButtonSetText(currentServerListItem.."FavButton", Login.W("☆"))
                    ButtonSetPressedFlag(currentServerListItem.."FavButton", false)
                end
                WindowSetId(currentServerListItem.."FavButton", serverId)
            end

            ButtonSetText(currentServerListItem.."Name", StringToWString(shardName))
            if DoesWindowNameExist(currentServerListItem.."LocalTime") then
                ButtonSetText(currentServerListItem.."LocalTime", Login.GetShardLocalTimeText(sortedShardList[index]))
                WindowSetId(currentServerListItem.."LocalTime", serverId)
            end
            if DoesWindowNameExist(currentServerListItem.."LatencyText") then
                ButtonSetText(currentServerListItem.."LatencyText", L"---")
                WindowSetId(currentServerListItem.."LatencyText", serverId)
            end
            ButtonSetText(currentServerListItem.."Population", population)
            
            Login.SetRowSelectionState(currentServerListItem, false)
            
            DynamicImageSetTexture(currentServerListItem.."Latency","Login_CoreTextures", 285, 444)

            -- 1. Favorite Shards are always pinned at the top of the list
            if isFav then
                table.insert(favoriteShardList, currentServerListItem)
            -- 2. Primary regional shards (or all non-test shards when custom-sorted)
            elseif ( ( bOrderByRegion == false and Login.SearchShardTimeZoneTable(Login.TestShardTimeZones, sortedShardList[index].timeZone) == false )
                    or
                 ( (SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_JPN) and
                 (Login.SearchShardTimeZoneTable(Login.JapaneseProductionShardTimeZones, sortedShardList[index].timeZone)) )
                    or
                  Login.SearchShardTimeZoneTable(Login.EnglishProductionShardTimeZones, sortedShardList[index].timeZone) ) then
                table.insert(primaryProductionShardList, currentServerListItem)
            -- 3. Remaining production shards & test shards
            elseif (Login.SearchShardTimeZoneTable(Login.TestShardTimeZones, sortedShardList[index].timeZone)) then
                table.insert(remainingTestShardList, currentServerListItem)
            else
                table.insert(remainingProductionShardList, currentServerListItem)
            end

            WindowSetId(currentServerListItem, serverId)
            WindowSetId(currentServerListItem.."Latency", serverId)

            if (serverId == UserData.Settings.Login.lastShardSelected) then
                Login.CurStageData.CurShardNum = serverId
                Login.SetRowSelectionState(currentServerListItem, true)
                ButtonSetDisabledFlag("ServerSelectWindowOKButton", false)  
                
                currentShardWindowName = currentServerListItem
            end
        end    
    end
    
    -- Anchor groups in order: Favorites -> Primary -> Remaining Production -> Test
    previousServerListItem = Login.DisplayRemainingShardList(favoriteShardList, previousServerListItem)
    previousServerListItem = Login.DisplayRemainingShardList(primaryProductionShardList, previousServerListItem)
    previousServerListItem = Login.DisplayRemainingShardList(remainingProductionShardList, previousServerListItem)
    previousServerListItem = Login.DisplayRemainingShardList(remainingTestShardList, previousServerListItem)
    
    Login.UpdateServerPings()    
    ScrollWindowUpdateScrollRect("ServerSelectScrollWindow")
    ScrollWindowSetOffset("ServerSelectScrollWindow", 0)
end

-- Convience method to display remaining items in shard list. Returns the last shardWindowName displayed
function Login.DisplayRemainingShardList(shardWindowNameList, previousServerListItem)
    for index, shardWindowName in ipairs(shardWindowNameList) do
        if previousServerListItem == nil then
            WindowAddAnchor( shardWindowName, "topleft", "ServerSelectContent", "topleft", 6, 5)
        else
            WindowAddAnchor( shardWindowName, "bottomleft", previousServerListItem, "topleft", 0, 0)
        end
        WindowSetShowing( shardWindowName, true)
        previousServerListItem = shardWindowName
    end
    return previousServerListItem
end

-- Convenience method to search ShardTimeZone tables
function Login.SearchShardTimeZoneTable(t, searchValue)
    for index, value in pairs(t) do
        if (value == searchValue) then
            return true
        end
    end
    return false
end

-- Convenience method to search ShardNum tables
function Login.SearchShardNumTable(t, searchValue)
    for index, value in pairs(t) do
        if (value == searchValue) then
            return true
        end
    end
    return false
end

Login.LoginStages[Login.STAGE_SERVERSELECT].Shutdown = function ()
    Login.DestroyAllShardListItems()
end

function Login.UpdateServerPings()
    for i=1, Login.CurStageData.NumShards do
        local currentServerListItem = "shard_"..i
        if( DoesWindowNameExist(currentServerListItem) == true ) then
            local serverNum = WindowGetId(currentServerListItem)
            local shard = Login.GetShardByServerId(serverNum)
            if shard and DoesWindowNameExist(currentServerListItem.."LocalTime") then
                ButtonSetText(currentServerListItem.."LocalTime", Login.GetShardLocalTimeText(shard))
            end

            local shardLatency, packetLoss = GetShardPingInfo(serverNum)
            if( shardLatency ~= nil and packetLoss ~= nil ) then
                if( packetLoss == 100 ) then
                    DynamicImageSetTexture(currentServerListItem.."Latency","Login_CoreTextures", 285, 444)
                    if DoesWindowNameExist(currentServerListItem.."LatencyText") then
                        ButtonSetText(currentServerListItem.."LatencyText", L"---")
                    end
                else
                    if( shardLatency <= 150 ) then
                        DynamicImageSetTexture(currentServerListItem.."Latency","Login_CoreTextures", 285, 431)
                    elseif(  shardLatency <= 300 ) then
                        DynamicImageSetTexture(currentServerListItem.."Latency","Login_CoreTextures", 285, 415)
                    else
                        DynamicImageSetTexture(currentServerListItem.."Latency","Login_CoreTextures", 285, 399)
                    end
                    if DoesWindowNameExist(currentServerListItem.."LatencyText") then
                        ButtonSetText(currentServerListItem.."LatencyText", StringToWString(tostring(shardLatency).." ms"))
                    end
                end
            end
        end
    end
end

function Login.ServerSelect()
    local activeWin = SystemData.ActiveWindow.name
    if activeWin and string.find(activeWin, "FavButton") then
        return
    end

    for i=1, Login.CurStageData.NumShards do
        local listItem = "shard_"..i
        Login.SetRowSelectionState(listItem, false)
    end
    
    local newServerListItem = activeWin
    if newServerListItem and not DoesWindowNameExist(newServerListItem.."Name") then
        newServerListItem = WindowGetParent(newServerListItem)
    end
    if not newServerListItem or not DoesWindowNameExist(newServerListItem) then
        return
    end

    Login.CurStageData.CurShardNum = WindowGetId(newServerListItem)
    UserData.Settings.Login.lastShardSelected = Login.CurStageData.CurShardNum

    Login.SetRowSelectionState(newServerListItem, true)
    
    ButtonSetDisabledFlag("ServerSelectWindowOKButton", false)  
end

function Login.LoginToSelectedSelect()
    local activeWin = SystemData.ActiveWindow.name
    if activeWin and string.find(activeWin, "FavButton") then
        return
    end
    if Login.CurStageData.CurShardNum == nil then
        return
    end
    ButtonSetDisabledFlag("ServerSelectWindowOKButton", true)

    SelectShard(Login.CurStageData.CurShardNum)

    -- login will continue when UpdateCharList event is received, or an error event
end

function Login.HandleUpdateCharList()
    -- recalculate Max Possible characters since we are now logged in and have entitlements
    --Debug.Print("Login.HandleUpdateCharList: Has 10th Anniv Xtra char: "..tostring(HasEntitlement(Login.TENTH_ANNIVERSARY_SEVENTH_CHARACTER_SLOT_ENTITLEMENT)))
    --Debug.Print("Login.HandleUpdateCharList: Has SEVENTH_ANNIVERSARY_ENTITLEMENT: "..tostring(HasEntitlement(Login.SEVENTH_ANNIVERSARY_ENTITLEMENT)))
    --Debug.Print("Login.HandleUpdateCharList: Has CharacterCreation.MondainsLegacyEntitlement: "..tostring(HasEntitlement(CharacterCreation.MondainsLegacyEntitlement)))

    Login.MaxPossibleChars = 5
    
    if(HasEntitlement(Login.TENTH_ANNIVERSARY_SEVENTH_CHARACTER_SLOT_ENTITLEMENT)) then
        Login.MaxPossibleChars = 7
    
    elseif ((HasEntitlement(Login.SEVENTH_ANNIVERSARY_ENTITLEMENT)) or (HasEntitlement(CharacterCreation.MondainsLegacyEntitlement))) then 
        Login.MaxPossibleChars = 6
    end
        
    --Debug.Print("Login.HandleUpdateCharList: Login.MaxPossibleChars: "..Login.MaxPossibleChars)

    Login.SetStage(Login.STAGE_CHARACTERSELECT)
end

function Login.GoBackToLogin()
    Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
end

function Login.GoToAutoSelectShard()
    Login.SetStage(Login.STAGE_AUTOSELECTSHARD)
end

function Login.LatencyOnMouseOver()
    local buttonName = SystemData.ActiveWindow.name
    local serverId = WindowGetId(buttonName)
    local shardLatency, packetLoss = GetShardPingInfo(serverId)
    local text = "---"
    if shardLatency ~= nil and packetLoss ~= nil then
        if packetLoss == 100 then
            text = "Timeout (Loss: 100%)"
        else
            text = string.format("%d ms (Loss: %d%%)", shardLatency, packetLoss)
        end
    end
    
    Tooltips.CreateTextOnlyTooltip(buttonName, StringToWString(text))
    Tooltips.Finalize()
    Tooltips.AnchorTooltip( Tooltips.ANCHOR_WINDOW_LEFT )
end

-- Functions to make selectable text light up
function Login.LitShardName() LabelSetTextColor( "ServerSelectWindowNameHeader", 250, 250, 0   ) end
function Login.DimShardName() LabelSetTextColor( "ServerSelectWindowNameHeader", 255, 255, 255 ) end
function Login.LitTimeHeader() LabelSetTextColor( "ServerSelectWindowTimeHeader", 250, 250, 0   ) end
function Login.DimTimeHeader() LabelSetTextColor( "ServerSelectWindowTimeHeader", 255, 255, 255 ) end
function Login.LitLatency() LabelSetTextColor( "ServerSelectWindowLatencyHeader", 250, 250, 0   ) end
function Login.DimLatency() LabelSetTextColor( "ServerSelectWindowLatencyHeader", 255, 255, 255 ) end
function Login.LitPopulation() LabelSetTextColor( "ServerSelectWindowPopulationHeader", 250, 250, 0   ) end
function Login.DimPopulation() LabelSetTextColor( "ServerSelectWindowPopulationHeader", 255, 255, 255 ) end
function Login.LitAutoSelectShard() LabelSetTextColor( "ServerSelectWindowAutoSelectShard", 250, 250, 0   ) end
function Login.DimAutoSelectShard() LabelSetTextColor( "ServerSelectWindowAutoSelectShard", 255, 255, 255 ) end

--------- CHAR SELECT STAGE BEGIN -------------

Login.LoginStages[Login.STAGE_CHARACTERSELECT].Initialize = function ()
    Login.CurStageData.CurCharNum = nil
    Login.CurStageData.NumChars = 0

    WindowAssignFocus("CharacterSelectWindow",true)

    ButtonSetDisabledFlag("CharacterSelectWindowDeleteCharacterButton", true)

    local previousCharacterWindowName=nil
    
    -- Create the initial character items and hide them
    for i=1, Login.CurStageData.MaxChars do
        local currentCharacterWindowName = "Character_"..i
        WindowSetShowing(currentCharacterWindowName, false)
    end    
    
    local firstCharacter = true
    local curShardId = Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum or UserData.Settings.Login.lastShardSelected or 16
    local curAcctSlot = Login.GetActiveOrMatchedAccountSlot()
    Login.SyncCharacterListWithStreamerData(curAcctSlot, curShardId)
    
    for index, item in pairs(SystemData.Login.charList) do
        local characterName = StringToWString(item.charName)
        local characterSlot = item.charSlot
        
        -- skip a slot if it's not in use
        if( characterSlot ~= -1 ) then
            Login.CurStageData.NumChars = Login.CurStageData.NumChars + 1
        
            local currentCharacterWindowName = "Character_"..index
            local slotNum = characterSlot + 1
            local displayName = characterName
            if Login.StreamerMode then
                displayName = Login.GetCharacterDisplayAlias(curAcctSlot, curShardId, slotNum)
            end
            
            WindowSetShowing(currentCharacterWindowName,true)
            LabelSetText(currentCharacterWindowName.."TextWindowName", displayName )
            
            WindowClearAnchors(currentCharacterWindowName)
            if( firstCharacter ) then
                WindowAddAnchor( currentCharacterWindowName, "topleft", "CharacterSelectContent", "topleft", 30, 10)
                firstCharacter = false
            else
                WindowAddAnchor( currentCharacterWindowName, "bottomleft", previousCharacterWindowName, "topleft", 0, 5)
            end

            WindowSetId(currentCharacterWindowName, characterSlot)          
            previousCharacterWindowName = currentCharacterWindowName

            if ((Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum == UserData.Settings.Login.lastShardSelected) and
                (characterSlot == UserData.Settings.Login.lastCharacterSelected)) then
                Login.CurStageData.CurCharNum = characterSlot
                ButtonSetPressedFlag(currentCharacterWindowName.."Background",true )
                ButtonSetDisabledFlag("CharacterSelectWindowDeleteCharacterButton", false)
            end
        end                 
    end

    --Debug.Print("NumChars: "..Login.CurStageData.NumChars)
    -- only allow create if they dont already have the max number of character created
    -- special case for seige (you can only have one char)
    if ( Login.CurStageData.NumChars < Login.CurStageData.MaxChars and
        not( (Login.CurStageData.NumChars >= 1) and IsOneCharPerAcct() )) then

        if ( Login.CurStageData.NumChars < Login.MaxPossibleChars) then
            ButtonSetDisabledFlag("CharacterSelectWindowCreateCharacterButton", false)
        end
    else
        ButtonSetDisabledFlag("CharacterSelectWindowCreateCharacterButton", true)
    end

    if Login.ApplyStreamerCharacterSelectButtons then
        Login.ApplyStreamerCharacterSelectButtons()
    end
        
    ScrollWindowUpdateScrollRect("CharacterSelectScrollWindow")
end

Login.LoginStages[Login.STAGE_CHARACTERSELECT].Shutdown = function ()
    for i=1, Login.CurStageData.MaxChars do
        local listItem = "Character_"..i
        ButtonSetPressedFlag(listItem.."Background",false)
    end
end

function Login.CharacterSelect()
    for i=1, Login.CurStageData.MaxChars do
        local listItem = "Character_"..i
        ButtonSetPressedFlag(listItem.."Background",false)
    end
    
    local newCharListItem = SystemData.ActiveWindow.name
    Login.CurStageData.CurCharNum = WindowGetId(newCharListItem)

    ButtonSetPressedFlag(newCharListItem.."Background",true)
    
    ButtonSetDisabledFlag("CharacterSelectWindowDeleteCharacterButton", Login.StreamerMode == true)
end

function Login.GoBackToServerSelect()
    UndoLogin()
    TryLogin(Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Account, Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Password)
end

function Login.OpenCharacterCreation()
    if Login.StreamerMode then return end
    if( ButtonGetDisabledFlag("CharacterSelectWindowCreateCharacterButton") == false ) then
    
        if (not HasEntitlement(CharacterCreation.MondainsLegacyEntitlement)) then
            ButtonSetDisabledFlag( "RaceUpButton", true)
            ButtonSetDisabledFlag( "RaceDownButton", true)
        end

        CharacterCreation.ResetSelections()
        Login.SetStage(Login.STAGE_CHARACTERCREATION)
        Login.ApplyStreamerCharacterCreationUI()
    end
end

function Login.DeleteSelectedCharacter()
    if Login.StreamerMode then return end
    if( ButtonGetDisabledFlag("CharacterSelectWindowDeleteCharacterButton") == false ) then        

        local okayButton = { textTid=UO_Login_StandardDialog.TID_OKAY, callback=Login.DeleteCharacterCallback }
        local cancelButton = { textTid=UO_Login_StandardDialog.TID_CANCEL }
        local DeleteConfirmWindow =
        {
            windowName = "DeleteConfirmWindow",
            titleTid = Login.TID.LABEL_23,
            bodyTid = Login.TID.LABEL_24,
            hasScrollbar = false,
            confirmationText = UO_Login_StandardTextConfirmation.ConfirmationText,
            buttons = { okayButton, cancelButton }
        }
        if Login.StreamerMode and Login.CurStageData and Login.CurStageData.CurCharNum ~= nil then
            local slotNum = Login.CurStageData.CurCharNum + 1
            local curShardId = Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum or UserData.Settings.Login.lastShardSelected or 16
            local curAcctSlot = Login.GetActiveOrMatchedAccountSlot()
            local dispAlias = Login.GetCharacterDisplayAlias(curAcctSlot, curShardId, slotNum)
            DeleteConfirmWindow.bodyTid = nil
            DeleteConfirmWindow.body = Login.W("【削除対象: Slot " .. tostring(slotNum) .. " / ") .. dispAlias .. Login.W("】\n") .. GetStringFromTid(Login.TID.LABEL_24)
        end

        UO_Login_StandardTextConfirmation.CreateDialog(DeleteConfirmWindow)
    end
end

function Login.DeleteCharacterCallback()
    if Login.CurStageData and Login.CurStageData.CurCharNum ~= nil then
        Login.OnStreamerCharacterDeleted(Login.CurStageData.CurCharNum)
    end
    DeleteCharacter(Login.CurStageData.CurCharNum)
end

function Login.StartGameWithSelectedCharacter()
    if( Login.CurStageData.CurCharNum ~= nil ) then
        -- BUG-207: Record 1-based selected character slot into SLM|STATE before entering world
        local cNum = tonumber(Login.CurStageData.CurCharNum)
        if cNum ~= nil and cNum >= 0 and cNum <= 6 then
            Login.StreamerActiveCharSlot = cNum + 1
            if Login.StreamerMode then
                if Login.SaveStreamerConfig then pcall(Login.SaveStreamerConfig) end
                if SmartRelogin and SmartRelogin.MirrorStreamerDataToPrimary then
                    pcall(SmartRelogin.MirrorStreamerDataToPrimary)
                end
            end
        end
        SelectCharacter(Login.CurStageData.CurCharNum)
        WindowSetShowing ( "CharacterSelectWindow", false)
    else
        local NoCharacterWindow =
        {
            windowName = "Login",
            bodyTid = Login.TID.LABEL_21,
        }

        UO_Login_StandardDialog.CreateDialog(NoCharacterWindow)        
    end
end

function Login.PlayNowMouseOut()
    ButtonSetPressedFlag("CharacterSelectWindowPlayNowButton", false)
end


function Login.HandleChangeCharResult()
        
        if(SystemData.Login.statusCode == Login.CHGCHAR_NOT_OLD_ENOUGH) then       
            Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_CHGCHAR_NOT_OLD_ENOUGH),"Can Not Preform")
        elseif (SystemData.Login.statusCode == Login.CHGCHAR_BACKING_UP) then
            Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_CHGCHAR_BACKING_UP ),"Can Not Preform")     
        elseif (SystemData.Login.statusCode == Login.CHGCHAR_CHAR_IN_USE) then
            Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_CHGCHAR_CHAR_IN_USE),"Can Not Preform")
        elseif (SystemData.Login.statusCode == Login.CHGCHAR_DOESNT_EXIST) then
            Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_CHGCHAR_DOESNT_EXIST),"Can Not Preform")
        else
            Login.ShowErrorMessage(GetStringFromTid(Login.TID.LABEL_CHGCHAR_OTHER_PROBLEM),"Can Not Preform")
        end 
end
-------------- CREDITS STAGE BEGIN --------------

function Login.ShowCredits()
    if( Login.CurLoginStage == Login.STAGE_CREDITS ) then
        Login.SetStage(Login.LastLoginStage)
    else
        Login.SetStage(Login.STAGE_CREDITS)
    end
end

function Login.OpenAccountPage()
    OpenWebBrowser("https://accounts.eamythic.com/")
end

function Login.OpenUOCom()
    OpenWebBrowser("https://uo.com")    
end

function Login.OpenCustomUiWindow()
    WindowSetShowing("CustomUiWindow",true)
end

-- BUG-553: Explain the difference between switching Custom UI here (shared User Data)
-- vs switching via UOUILauncher.exe (automatic UI_Profiles separation & safe restore).
function Login.OnCustomUiButtonMouseOver()
    if not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
    local msg = Login.W(
        "【カスタムUI切替（UO標準）】\n"
        .. "■ このボタンから切り替えた場合\n"
        .. "・全UIで同じ設定フォルダ（User Data）を共有したまま切り替わります。\n"
        .. "・他UIへ戻した際、ウィンドウ配置・ズーム・コンテナ等の設定が混ざり、元UIの表示が崩れる原因になります。\n\n"
        .. "■ ランチャー（UOUILauncher.exe）から切り替えた場合【推奨】\n"
        .. "・UIごとに専用プロファイル（UI_Profiles）を自動退避・入れ替えします。\n"
        .. "・他UIへ戻しても元の配置や設定をそのまま安全に復元できます。"
    )
    Tooltips.CreateTextOnlyTooltip("CustomUiButton", msg)
    if Tooltips.Finalize then Tooltips.Finalize() end
    if Tooltips.AnchorTooltip and Tooltips.ANCHOR_WINDOW_LEFT then
        Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_LEFT)
    end
end

function Login.OpenHelpPage()
    OpenWebBrowser("https://uo.com/support-welcome/")
end

function Login.ResetCustomUiComboBox()
    local skinItr
    for skinItr = 1, #SystemData.CustomUIList do
        if( SystemData.Settings.Interface.customUiName == SystemData.CustomUIList[skinItr] ) then
            ComboBoxSetSelectedMenuItem("CustomUiWindowCustomSkinsCombo", skinItr )
        end     
    end   
end

function Login.OnCustomUiCancel()
    Login.ResetCustomUiComboBox()

    UO_LoginWindow.CloseDialog()
end

function Login.OnCustomUiOk()
    local skinIndex = ComboBoxGetSelectedMenuItem( "CustomUiWindowCustomSkinsCombo" )
    local skinName = SystemData.CustomUIList[skinIndex]
    
    if( skinName ~= SystemData.Settings.Interface.customUiName ) then
        SystemData.Settings.Interface.customUiName = skinName
        -- update in code
        UpdateCustomUI(skinName)
    end
    
    UO_LoginWindow.CloseDialog()
end

-------------- AUTO SELECT SHARD STAGE BEGIN --------------
Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].Initialize = function ()
    Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation = 1
    
    ButtonSetPressedFlag( "AutoSelectShardWindowEastCoastButton", true )
    ButtonSetPressedFlag( "AutoSelectShardWindowWestCoastButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowJapanButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowEuropeButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowKoreaButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowTaiwanButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowAustraliaButton", false )
end

Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].Shutdown = function ()

end

function Login.AutoSelectShard_Location_OnLButtonUp()
    local id = WindowGetId(SystemData.ActiveWindow.name)
    
    ButtonSetPressedFlag( "AutoSelectShardWindowEastCoastButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowWestCoastButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowJapanButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowEuropeButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowKoreaButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowTaiwanButton", false )
    ButtonSetPressedFlag( "AutoSelectShardWindowAustraliaButton", false )
    
    if(id == 1) then
        Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation = 1
        ButtonSetPressedFlag( "AutoSelectShardWindowEastCoastButton", true )
    elseif(id == 2) then
        Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation = 2
        ButtonSetPressedFlag( "AutoSelectShardWindowWestCoastButton", true )
    elseif(id == 3) then
        Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation = 3
        ButtonSetPressedFlag( "AutoSelectShardWindowJapanButton", true )
    elseif(id == 4) then
        Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation = 4
        ButtonSetPressedFlag( "AutoSelectShardWindowEuropeButton", true )
    elseif(id == 5) then
        Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation = 5
        ButtonSetPressedFlag( "AutoSelectShardWindowKoreaButton", true )
    elseif(id == 6) then
        Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation = 6
        ButtonSetPressedFlag( "AutoSelectShardWindowTaiwanButton", true )
    elseif(id == 7) then
        Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation = 7
        ButtonSetPressedFlag( "AutoSelectShardWindowAustraliaButton", true )
    end
end

function Login.AutoSelectShard_Location_OnMouseOver()
    local buttonName = SystemData.ActiveWindow.name
    local id = WindowGetId(buttonName)
    local text = Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].ShardLocations[id]
    
    Tooltips.CreateTextOnlyTooltip(buttonName, StringToWString(text))
    Tooltips.Finalize()
    Tooltips.AnchorTooltip( Tooltips.ANCHOR_WINDOW_LEFT )
end

function Login.OnAutoSelectShardOkayCallback(suggestedShardId)
    Login.SetStage(Login.STAGE_SERVERSELECT)
end

function Login.OnAutoSelectShardOkay()
    local shardList = Login.ProductionShards[Login.LoginStages[Login.STAGE_AUTOSELECTSHARD].SelectedLocation]
    local suggestedShardId = 0
    local suggestedShardName = ""
    local highestPopulation = -1

    for index, shard in pairs(SystemData.Login.shardList) do
        local serverId = SystemData.Login.shardList[index].shardNum
        local shardName =  SystemData.Login.shardList[index].shardName

        if ((shardName ~= nil) and (serverId ~= -1) and Login.SearchShardNumTable(shardList, serverId)) then
            local population = SystemData.Login.shardList[index].percentFull
            
            if (population > highestPopulation) then
                suggestedShardId = serverId
                suggestedShardName = shardName
                highestPopulation = population
            end
        end
    end
    
    CreateWindow("AutoSelectShardInfoTextWindow", true)
    LabelSetText("AutoSelectShardInfoTextWindowText", GetStringFromTid(Login.TID.LABEL_RECOMMENDEDSHARD))
    LabelSetText("AutoSelectShardInfoTextWindowShardName", StringToWString(suggestedShardName))
    ButtonSetText("AutoSelectShardInfoTextWindowOkayButton", GetStringFromTid(UO_Login_StandardDialog.TID_OKAY))
    WindowSetId("AutoSelectShardInfoTextWindowOkayButton", suggestedShardId)
    
    WindowSetShowing("AutoSelectShardWindow", false)
end

function Login.OnAutoSelectShardCancel()
    Login.SetStage(Login.STAGE_SERVERSELECT)
end

function Login.OnAutoSelectShardInfoTextOkay()
    local serverId = WindowGetId("AutoSelectShardInfoTextWindowOkayButton")
    SelectShard(serverId)
    
    DestroyWindow("AutoSelectShardInfoTextWindow")
end

function Login.OnHyperLinkClicked(link)
    OpenWebBrowser(WStringToString(link))
end

function Login.OnAccept()
    Login.TermsAccepted = not Login.TermsAccepted
    ButtonSetPressedFlag("EULAWindowCheckButton", Login.TermsAccepted )
    ButtonSetDisabledFlag("EULAWindowAgreeButton", not Login.TermsAccepted)
end

----------------------------------------------------------------
-- STREAMER LOGIN MODE (配信ログインモード)
-- Account (1..8) & Character (1..7) Alias / Preset / Password Protection
----------------------------------------------------------------
Login.MAX_STREAMER_ACCOUNTS = 8
Login.MAX_STREAMER_CHARS    = 7
Login.STREAMER_DUMMY_PASS   = "********"
Login.STREAMER_DATA_FILE          = "logs/StreamerLogin.dat"
Login.STREAMER_DATA_FILE_FALLBACK = "UserInterface/Artemis/artemis_streamer.dat"
-- BUG-619: Legacy read-only migration threshold (NEVER written to UserSettings.xml anymore)
Login.STREAMER_MAGIC_OFFSET = 2000

Login.StreamerMode            = false
Login.StreamerActiveAcctSlot  = 1
Login.StreamerLastMatchedSlot = nil
Login.StreamerCfgEditAcctSlot = 1
Login.StreamerCfgEditShardId  = 16
Login.StreamerMapRevealReal   = false
Login.StreamerAccounts        = {}
Login.LearnedShards           = {}

Login.KnownShardList = {
    { id = 16, name = "Sakura" },
    { id = 20, name = "Yamato" },
    { id = 21, name = "Asuka" },
    { id = 22, name = "Wakoku" },
    { id = 23, name = "Hokuto" },
    { id = 27, name = "Izumo" },
    { id = 31, name = "Mizuho" },
    { id = 18, name = "Mugen" },
    { id = 0,  name = "Atlantic" },
    { id = 1,  name = "Lake Superior" },
    { id = 2,  name = "Pacific" },
    { id = 3,  name = "Great Lakes" },
    { id = 5,  name = "Baja" },
    { id = 6,  name = "Chesapeake" },
    { id = 7,  name = "Napa Valley" },
    { id = 8,  name = "Catskills" },
    { id = 9,  name = "Sonoma" },
    { id = 10, name = "Lake Austin" },
    { id = 12, name = "Siege Perilous" },
    { id = 14, name = "Legends" },
    { id = 45, name = "Origin" },
    { id = 24, name = "Europa" },
    { id = 25, name = "Drachenfels" },
    { id = 19, name = "Oceania" },
    { id = 26, name = "Formosa" },
    { id = 28, name = "Arirang" },
    { id = 29, name = "Balhae" },
    { id = 47, name = "New Legacy S2" },
    { id = 54, name = "Test Center 1" },
    { id = 61, name = "JPN New Legacy S2" },
}

local STREAMER_CIPHER_KEY = { 0xA7, 0x5C, 0xE3, 0x91, 0x3D, 0x7A, 0xC4, 0x6E }

function Login.BitXor16(a, b)
    local res = 0
    local bitVal = 1
    for _ = 1, 16 do
        local ba = a % 2
        local bb = b % 2
        if ba ~= bb then
            res = res + bitVal
        end
        a = math.floor(a / 2)
        b = math.floor(b / 2)
        bitVal = bitVal * 2
        if a == 0 and b == 0 then break end
    end
    return res
end

function Login.EncodeWStringHex(wstr, salt)
    if not wstr or wstr == L"" then return "-" end
    if type(wstr) == "string" then
        wstr = StringToWString(wstr)
    end
    local len = wstring.len(wstr)
    if len == 0 then return "-" end
    local s = tonumber(salt) or 1
    local parts = {}
    for i = 1, len do
        local code = wstring.byte(wstr, i) or 0
        local k1 = STREAMER_CIPHER_KEY[((i + s - 1) % #STREAMER_CIPHER_KEY) + 1]
        local k2 = STREAMER_CIPHER_KEY[((i * 3 + s) % #STREAMER_CIPHER_KEY) + 1]
        local mask = ((k1 * 256) + k2 + (i * 37) + (s * 97)) % 65536
        local enc = Login.BitXor16(code, mask)
        table.insert(parts, string.format("%04X", enc))
    end
    return table.concat(parts, "")
end

function Login.DecodeWStringHex(hexStr, salt)
    if not hexStr or hexStr == "" or hexStr == "-" then return L"" end
    local s = tonumber(salt) or 1
    local len = string.len(hexStr)
    if len < 4 or (len % 4) ~= 0 then return L"" end
    local out = L""
    local charIdx = 0
    for pos = 1, len, 4 do
        charIdx = charIdx + 1
        local sub = string.sub(hexStr, pos, pos + 3)
        local enc = tonumber(sub, 16)
        if not enc then return L"" end
        local k1 = STREAMER_CIPHER_KEY[((charIdx + s - 1) % #STREAMER_CIPHER_KEY) + 1]
        local k2 = STREAMER_CIPHER_KEY[((charIdx * 3 + s) % #STREAMER_CIPHER_KEY) + 1]
        local mask = ((k1 * 256) + k2 + (charIdx * 37) + (s * 97)) % 65536
        local code = Login.BitXor16(enc, mask)
        out = out .. wstring.char(code)
    end
    return out
end

function Login.EncodeStringHex(str, salt)
    if not str or str == "" then return "-" end
    return Login.EncodeWStringHex(StringToWString(str), salt)
end

function Login.DecodeStringHex(hexStr, salt)
    local w = Login.DecodeWStringHex(hexStr, salt)
    if not w or w == L"" then return "" end
    return WStringToString(w)
end

function Login.TrimWString(wstr)
    if not wstr then return L"" end
    if type(wstr) == "string" then
        if wstr == "" then return L"" end
        wstr = StringToWString(wstr)
    end
    if type(wstr) ~= "wstring" or wstr == L"" then return L"" end
    local len = wstring.len(wstr)
    if not len or len <= 0 then return L"" end
    local fullWidthSpace = Login.W("　")
    local first = 1
    while first <= len do
        local ch = wstring.sub(wstr, first, first)
        local code = wstring.byte(wstr, first) or 0
        if code > 32 and ch ~= fullWidthSpace then
            break
        end
        first = first + 1
    end
    if first > len then return L"" end
    local last = len
    while last >= first do
        local ch = wstring.sub(wstr, last, last)
        local code = wstring.byte(wstr, last) or 0
        if code > 32 and ch ~= fullWidthSpace then
            break
        end
        last = last - 1
    end
    return wstring.sub(wstr, first, last)
end

function Login.GetEditBoxWString(editName)
    local val = nil
    if DoesWindowNameExist(editName) and TextEditBoxGetText then
        local ok, res = pcall(TextEditBoxGetText, editName)
        if ok and type(res) == "wstring" and res ~= L"" then
            val = res
        end
    end
    if (not val or val == L"") and _G[editName] and type(_G[editName]) == "table" and type(_G[editName].Text) == "wstring" then
        val = _G[editName].Text
    end
    return Login.TrimWString(val or L"")
end

function Login.MaskSensitiveWString(wstr, revealFull)
    if not wstr or wstr == L"" then
        return Login.W("(未記録)")
    end
    if revealFull then
        return wstr
    end
    local len = wstring.len(wstr)
    if len <= 2 then
        return wstring.sub(wstr, 1, 1) .. L"***"
    elseif len <= 4 then
        return wstring.sub(wstr, 1, 1) .. L"***" .. wstring.sub(wstr, len, len)
    else
        return wstring.sub(wstr, 1, 2) .. L"****" .. wstring.sub(wstr, len - 1, len)
    end
end

function Login.InitEmptyStreamerTable()
    Login.StreamerAccounts = {}
    for s = 1, Login.MAX_STREAMER_ACCOUNTS do
        Login.StreamerAccounts[s] = {
            alias    = L"",
            realId   = "",
            password = "",
            shards   = {},
        }
    end
end

function Login.GetAccountPresetName(slot)
    return StringToWString("Account " .. tostring(slot or 1))
end

function Login.GetCharacterPresetName(charSlotNum)
    return StringToWString("Character " .. tostring(charSlotNum or 1))
end

function Login.GetAccountDisplayAlias(slot)
    local acct = Login.StreamerAccounts[slot]
    if acct and type(acct.alias) == "wstring" and acct.alias ~= L"" then
        return acct.alias
    end
    return Login.GetAccountPresetName(slot)
end

function Login.GetCharacterSlotRecord(acctSlot, shardId, charSlotNum, createIfMissing)
    local acct = Login.StreamerAccounts[acctSlot]
    if not acct then return nil end
    shardId = tonumber(shardId) or 16
    charSlotNum = tonumber(charSlotNum) or 1
    if not acct.shards[shardId] then
        if not createIfMissing then return nil end
        acct.shards[shardId] = {}
    end
    if not acct.shards[shardId][charSlotNum] and createIfMissing then
        acct.shards[shardId][charSlotNum] = { alias = L"", realName = L"" }
    end
    return acct.shards[shardId][charSlotNum]
end

function Login.GetCharacterDisplayAlias(acctSlot, shardId, charSlotNum)
    local rec = Login.GetCharacterSlotRecord(acctSlot, shardId, charSlotNum, false)
    if rec and type(rec.alias) == "wstring" and rec.alias ~= L"" then
        return rec.alias
    end
    -- Fallback 1: check any unlinked offline alias (realName == L"") for this slot on the same account
    local acct = Login.StreamerAccounts[acctSlot]
    if acct and acct.shards then
        for shId, shardSlots in pairs(acct.shards) do
            if shId ~= shardId and shardSlots[charSlotNum] then
                local r = shardSlots[charSlotNum]
                if type(r.alias) == "wstring" and r.alias ~= L"" and (not r.realName or r.realName == L"") then
                    return r.alias
                end
            end
        end
        -- Fallback 2: if the current shard has no aliases configured at all on any slot,
        -- fall back to any configured alias for this slot in the same account
        local curShardHasAnyAlias = false
        if acct.shards[shardId] then
            for c = 1, Login.MAX_STREAMER_CHARS do
                local cr = acct.shards[shardId][c]
                if cr and type(cr.alias) == "wstring" and cr.alias ~= L"" then
                    curShardHasAnyAlias = true
                    break
                end
            end
        end
        if not curShardHasAnyAlias then
            for shId, shardSlots in pairs(acct.shards) do
                if shId ~= shardId and shardSlots[charSlotNum] then
                    local r = shardSlots[charSlotNum]
                    if type(r.alias) == "wstring" and r.alias ~= L"" then
                        return r.alias
                    end
                end
            end
        end
    end
    return Login.GetCharacterPresetName(charSlotNum)
end

function Login.LearnShardListFromServer()
    if not SystemData or not SystemData.Login or not SystemData.Login.shardList then return false end
    local changed = false
    for _, shard in pairs(SystemData.Login.shardList) do
        local sId = tonumber(shard.shardNum)
        local sName = shard.shardName
        if sId and sId >= 0 and sName and sName ~= "" then
            if Login.LearnedShards[sId] ~= sName then
                Login.LearnedShards[sId] = sName
                changed = true
            end
        end
    end
    if changed then
        Login.SaveStreamerData()
    end
    return changed
end

function Login.GetShardNameById(shardId)
    shardId = tonumber(shardId) or 16
    if SystemData and SystemData.Login and SystemData.Login.shardList then
        for _, shard in pairs(SystemData.Login.shardList) do
            if shard.shardNum == shardId and shard.shardName and shard.shardName ~= "" then
                return shard.shardName
            end
        end
    end
    if Login.LearnedShards and Login.LearnedShards[shardId] and Login.LearnedShards[shardId] ~= "" then
        return Login.LearnedShards[shardId]
    end
    for _, item in ipairs(Login.KnownShardList) do
        if item.id == shardId then
            return item.name
        end
    end
    return "Shard #" .. tostring(shardId)
end

function Login.GetSelectableShardList()
    local list = {}
    local seen = {}
    if SystemData and SystemData.Login and SystemData.Login.shardList then
        for _, shard in pairs(SystemData.Login.shardList) do
            if shard.shardNum and shard.shardNum >= 0 and shard.shardName and shard.shardName ~= "" and not seen[shard.shardNum] then
                seen[shard.shardNum] = true
                table.insert(list, { id = shard.shardNum, name = shard.shardName })
            end
        end
    end
    if Login.LearnedShards then
        for sId, sName in pairs(Login.LearnedShards) do
            if not seen[sId] and sName and sName ~= "" then
                seen[sId] = true
                table.insert(list, { id = sId, name = sName })
            end
        end
    end
    for _, item in ipairs(Login.KnownShardList) do
        if not seen[item.id] then
            seen[item.id] = true
            table.insert(list, { id = item.id, name = item.name })
        end
    end
    return list
end

function Login.MigrateOrphanCharacterAliases(acctSlot, targetShardId)
    local acct = Login.StreamerAccounts[acctSlot]
    if not acct or not acct.shards then return false end
    if not acct.shards[targetShardId] then
        acct.shards[targetShardId] = {}
    end
    local targetSlots = acct.shards[targetShardId]
    local migrated = false
    for cSlot = 1, Login.MAX_STREAMER_CHARS do
        local tRec = targetSlots[cSlot]
        local tHasAlias = (tRec and type(tRec.alias) == "wstring" and tRec.alias ~= L"")
        if not tHasAlias then
            for otherShardId, otherSlots in pairs(acct.shards) do
                if otherShardId ~= targetShardId and otherSlots[cSlot] then
                    local oRec = otherSlots[cSlot]
                    if type(oRec.alias) == "wstring" and oRec.alias ~= L"" and (not oRec.realName or oRec.realName == L"") then
                        if not tRec then
                            tRec = { alias = oRec.alias, realName = L"" }
                            targetSlots[cSlot] = tRec
                        else
                            tRec.alias = oRec.alias
                        end
                        otherSlots[cSlot] = nil
                        migrated = true
                        break
                    end
                end
            end
        end
    end
    return migrated
end

function Login.ReadRawSlmLinesFromFile(filePath)
    local lines = {}
    local dataRecCount = 0
    if not filePath or filePath == "" then return lines, 0 end
    if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
        return lines, 0
    end
    local logName = "StreamerCfgLoader"
    pcall(TextLogDestroy, logName)
    pcall(TextLogCreate, logName, 512)
    if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
    pcall(TextLogLoadFromFile, logName, filePath)
    local okNum, count = pcall(TextLogGetNumEntries, logName)
    if okNum and type(count) == "number" and count > 0 then
        for i = 0, count - 1 do
            local okEntry, _, _, textW = pcall(TextLogGetEntry, logName, i)
            if okEntry and textW and textW ~= L"" then
                local rawLine = WStringToString(textW)
                local markerPos = string.find(rawLine, "SLM|", 1, true)
                if markerPos then
                    local payload = string.sub(rawLine, markerPos + 4)
                    payload = string.gsub(payload, "[\r\n%s]+$", "")
                    if payload ~= "" then
                        lines[#lines + 1] = payload
                        if string.find(payload, "^ACCT|") or string.find(payload, "^CHAR|") then
                            dataRecCount = dataRecCount + 1
                        end
                    end
                end
            end
        end
    end
    pcall(TextLogDestroy, logName)
    return lines, dataRecCount
end

function Login.HasAnyStreamerRecordsInMemory()
    if type(Login.StreamerAccounts) ~= "table" then return false end
    for s = 1, Login.MAX_STREAMER_ACCOUNTS do
        local acct = Login.StreamerAccounts[s]
        if acct then
            if (acct.alias and acct.alias ~= L"") or (acct.realId and acct.realId ~= "") or (acct.password and acct.password ~= "") then
                return true
            end
            if type(acct.shards) == "table" then
                for _, shardSlots in pairs(acct.shards) do
                    if type(shardSlots) == "table" then
                        for c = 1, Login.MAX_STREAMER_CHARS do
                            local rec = shardSlots[c]
                            if rec and ((rec.alias and rec.alias ~= L"") or (rec.realName and rec.realName ~= L"")) then
                                return true
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

function Login.LoadStreamerData()
    Login.InitEmptyStreamerTable()

    -- 1. BUG-620: Dual-path load (logs/StreamerLogin.dat + artemis_streamer.dat) using string.find SplitByPipe (NO string.gmatch!)
    local linesPri, dataPri = Login.ReadRawSlmLinesFromFile(Login.STREAMER_DATA_FILE)
    local linesFb,  dataFb  = Login.ReadRawSlmLinesFromFile(Login.STREAMER_DATA_FILE_FALLBACK)
    local chosenLines = linesPri
    if dataFb > dataPri or (dataFb == dataPri and #linesFb > #linesPri) then
        chosenLines = linesFb
    end
    local totalDatLines = #linesPri + #linesFb
    local loadedStateFromDat = false

    for i = 1, #chosenLines do
        local fields = Login.SplitByPipe(chosenLines[i])
        local recType = fields[1]
        if recType == "RESET" then
            Login.InitEmptyStreamerTable()
        elseif recType == "STATE" then
            loadedStateFromDat = true
            Login.StreamerMode = (tonumber(fields[2]) == 1)
            local actSlot = tonumber(fields[3]) or 1
            if actSlot >= 1 and actSlot <= Login.MAX_STREAMER_ACCOUNTS then
                Login.StreamerActiveAcctSlot = actSlot
            end
            local shId = tonumber(fields[4])
            if shId and shId >= 0 then
                Login.StreamerCfgEditShardId = shId
            end
            local charSlot = tonumber(fields[5])
            if charSlot and charSlot >= 1 and charSlot <= 7 then
                Login.StreamerActiveCharSlot = charSlot
            end
        elseif recType == "SHARD" then
            local shId = tonumber(fields[2])
            local shName = fields[3]
            if shId and shId >= 0 and shName and shName ~= "" then
                Login.LearnedShards[shId] = shName
            end
        elseif recType == "ACCT" then
            local slot = tonumber(fields[2])
            if slot and slot >= 1 and slot <= Login.MAX_STREAMER_ACCOUNTS then
                local acct = Login.StreamerAccounts[slot]
                acct.alias    = Login.DecodeWStringHex(fields[3], slot * 11 + 1)
                acct.realId   = Login.DecodeStringHex(fields[4], slot * 11 + 2)
                acct.password = Login.DecodeStringHex(fields[5], slot * 11 + 3)
            end
        elseif recType == "CHAR" then
            local slot = tonumber(fields[2])
            local shardId = tonumber(fields[3])
            local charSlotNum = tonumber(fields[4])
            if slot and slot >= 1 and slot <= Login.MAX_STREAMER_ACCOUNTS
               and shardId and shardId >= 0
               and charSlotNum and charSlotNum >= 1 and charSlotNum <= Login.MAX_STREAMER_CHARS then
                local saltBase = slot * 100 + (shardId % 50) * 10 + charSlotNum
                local rec = Login.GetCharacterSlotRecord(slot, shardId, charSlotNum, true)
                rec.alias    = Login.DecodeWStringHex(fields[5], saltBase + 1)
                rec.realName = Login.DecodeWStringHex(fields[6], saltBase + 2)
            end
        end
    end

    -- 2. BUG-619 / BUG-620: One-time migration from legacy ATLAS[14] >= 2000 ONLY when BOTH .dat files are completely empty,
    --    and ALWAYS Self-Heal contaminated ATLAS[14] back to official default (22 + offset, true).
    if WindowData and WindowData.WaypointDisplay then
        local doRegister = (WindowData.WaypointDisplay.Type ~= nil and RegisterWindowData ~= nil and UnregisterWindowData ~= nil)
        if doRegister then
            pcall(UnregisterWindowData, WindowData.WaypointDisplay.Type, 0)
            pcall(RegisterWindowData, WindowData.WaypointDisplay.Type, 0)
        end
        local dt = WindowData.WaypointDisplay.displayTypes
        local atlas = dt and dt.ATLAS
        if type(atlas) == "table" and atlas[14] and type(atlas[14].displayIndex) == "number"
           and atlas[14].displayIndex >= (Login.STREAMER_MAGIC_OFFSET or 2000) then
            local wpOffset = Login.ResolveWaypointDisplayOffset(dt)
            local val = math.floor(atlas[14].displayIndex - (Login.STREAMER_MAGIC_OFFSET or 2000))
            if totalDatLines == 0 and not loadedStateFromDat then
                Login.StreamerMode = ((val % 2) == 1)
                local slot = math.floor(val / 2)
                if slot >= 1 and slot <= Login.MAX_STREAMER_ACCOUNTS then
                    Login.StreamerActiveAcctSlot = slot
                end
                Login.SaveStreamerData(true)
            end
            if UOSetWaypointTypeDisplayInfo then
                pcall(UOSetWaypointTypeDisplayInfo, 14, "ATLAS", (Login.DEFAULT_ATLAS_PLAYER_ICON or 22) + wpOffset, true)
            end
        end
        if doRegister then
            pcall(UnregisterWindowData, WindowData.WaypointDisplay.Type, 0)
        end
    end

    -- 3. Auto-merge any unlinked offline aliases into shards that already have recorded real characters
    for s = 1, Login.MAX_STREAMER_ACCOUNTS do
        local acct = Login.StreamerAccounts[s]
        if acct and acct.shards then
            for shId, shardSlots in pairs(acct.shards) do
                local hasReal = false
                for c = 1, Login.MAX_STREAMER_CHARS do
                    if shardSlots[c] and shardSlots[c].realName and shardSlots[c].realName ~= L"" then
                        hasReal = true
                        break
                    end
                end
                if hasReal then
                    Login.MigrateOrphanCharacterAliases(s, shId)
                end
            end
        end
    end
end

function Login.SaveStreamerData(allowEmptyReset)
    -- BUG-620: Safety guard — refuse to overwrite existing ACCT/CHAR records on disk with an empty memory table
    -- unless explicitly requested (e.g. user clicked Clear Slot).
    if allowEmptyReset ~= true and not Login.HasAnyStreamerRecordsInMemory() then
        local _, diskDataPri = Login.ReadRawSlmLinesFromFile(Login.STREAMER_DATA_FILE)
        local _, diskDataFb  = Login.ReadRawSlmLinesFromFile(Login.STREAMER_DATA_FILE_FALLBACK)
        if (diskDataPri or 0) > 0 or (diskDataFb or 0) > 0 then
            return false
        end
    end

    -- BUG-619: Never write StreamerMode into UserSettings.xml Waypoints (ATLAS[14]);
    -- logs/StreamerLogin.dat (+ SmartRelogin artemis_streamer.dat mirror) is the sole persistent store.
    -- Mask lastUserName in UserSettings.xml when StreamerMode is active (use ASCII preset so WStringToString never corrupts Japanese)
    if Login.StreamerMode and UserData and UserData.Settings and UserData.Settings.Login then
        pcall(function()
            UserData.Settings.Login.lastUserName = "Account " .. tostring(Login.StreamerActiveAcctSlot or 1)
        end)
    end
    -- NOTE: Never call UserSettingsChanged() on the Login screen!
    -- Calling UserSettingsChanged() while in LoginState invokes SaveCharacterSettings (0x00494270)
    -- with empty post-logout Hotbars/Macros/WindowSettings/UIVariables and wipes character.xml!

    -- Save encrypted records into logs/StreamerLogin.dat
    if TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy then
        local logName = "StreamerCfgSaver"
        pcall(TextLogDestroy, logName)
        pcall(TextLogCreate, logName, 512)
        if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
        if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
        if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
        pcall(TextLogSetEnabled, logName, true)
        pcall(TextLogClear, logName)
        pcall(TextLogSetIncrementalSaving, logName, true, Login.STREAMER_DATA_FILE)

        pcall(TextLogAddEntry, logName, 1, StringToWString("SLM|RESET|1"))

        local stateLine = string.format("SLM|STATE|%d|%d|%d|%d",
            Login.StreamerMode and 1 or 0,
            Login.StreamerActiveAcctSlot or 1,
            Login.StreamerCfgEditShardId or 16,
            tonumber(Login.StreamerActiveCharSlot) or 0)
        pcall(TextLogAddEntry, logName, 1, StringToWString(stateLine))

        if Login.LearnedShards then
            for shId, shName in pairs(Login.LearnedShards) do
                if shId and shName and shName ~= "" then
                    local shLine = string.format("SLM|SHARD|%d|%s", shId, shName)
                    pcall(TextLogAddEntry, logName, 1, StringToWString(shLine))
                end
            end
        end

        for s = 1, Login.MAX_STREAMER_ACCOUNTS do
            local acct = Login.StreamerAccounts[s]
            if acct then
                if (acct.alias and acct.alias ~= L"") or (acct.realId and acct.realId ~= "") or (acct.password and acct.password ~= "") then
                    local encAlias = Login.EncodeWStringHex(acct.alias, s * 11 + 1)
                    local encId    = Login.EncodeStringHex(acct.realId, s * 11 + 2)
                    local encPass  = Login.EncodeStringHex(acct.password, s * 11 + 3)
                    local acctLine = string.format("SLM|ACCT|%d|%s|%s|%s", s, encAlias, encId, encPass)
                    pcall(TextLogAddEntry, logName, 1, StringToWString(acctLine))
                end
                if acct.shards then
                    for shardId, shardSlots in pairs(acct.shards) do
                        for cSlot = 1, Login.MAX_STREAMER_CHARS do
                            local rec = shardSlots[cSlot]
                            if rec and ((rec.alias and rec.alias ~= L"") or (rec.realName and rec.realName ~= L"")) then
                                local saltBase = s * 100 + (shardId % 50) * 10 + cSlot
                                local encCAlias = Login.EncodeWStringHex(rec.alias, saltBase + 1)
                                local encCReal  = Login.EncodeWStringHex(rec.realName, saltBase + 2)
                                local charLine  = string.format("SLM|CHAR|%d|%d|%d|%s|%s", s, shardId, cSlot, encCAlias, encCReal)
                                pcall(TextLogAddEntry, logName, 1, StringToWString(charLine))
                            end
                        end
                    end
                end
            end
        end

        pcall(TextLogDestroy, logName)
    end
end

function Login.InitStreamerLoginSystem()
    if UserData and UserData.Settings and UserData.Settings.Login and UserData.Settings.Login.lastShardSelected then
        local lastSh = tonumber(UserData.Settings.Login.lastShardSelected)
        if lastSh and lastSh >= 0 then
            Login.StreamerCfgEditShardId = lastSh
        end
    end
    Login.LoadStreamerData()
    Login.StreamerCfgEditAcctSlot = Login.StreamerActiveAcctSlot

    -- Initialize Config Window Static Labels
    if DoesWindowNameExist("StreamerLoginConfigWindow") then
        LabelSetText("StreamerCfgTitle", Login.W("配信ログイン設定"))
        LabelSetText("StreamerCfgDesc", Login.W("エイリアス未入力時はプリセット名 (Account 1〜8 / Character 1〜7) を表示"))
        LabelSetText("StreamerCfgAcctSlotTitle", Login.W("アカウント枠:"))
        LabelSetText("StreamerCfgAcctAliasLabel", Login.W("表示エイリアス:"))
        LabelSetText("StreamerCfgAcctRealIdLabel", Login.W("実アカウントID:"))
        LabelSetText("StreamerCfgAcctPassLabel", Login.W("パスワード:"))
        LabelSetText("StreamerCfgCharHeader", Login.W("キャラ設定シャード:"))
        for i = 1, Login.MAX_STREAMER_CHARS do
            LabelSetText("StreamerCfgCharSlot" .. i .. "Label", Login.W("Slot " .. i .. " エイリアス:"))
        end
        LabelSetText("StreamerCfgFeedbackLabel", L"")
        ButtonSetText("StreamerCfgSaveBtn", Login.W("保存・適用"))
        ButtonSetText("StreamerCfgMapBtn", Login.W("マッピング確認"))
        ButtonSetText("StreamerCfgClearBtn", Login.W("枠消去"))
        ButtonSetText("StreamerCfgCloseBtn", Login.W("閉じる"))
    end

    -- Initialize Mapping Window Static Labels
    if DoesWindowNameExist("StreamerLoginMappingWindow") then
        LabelSetText("StreamerMapTitle", Login.W("エイリアス ⇔ 実名 マッピング確認"))
        LabelSetText("StreamerMapDesc", Login.W("枠をクリックすると下のキャラ対応一覧が切り替わります（PWは非表示）"))
        LabelSetText("StreamerMapAcctHeader", Login.W("【アカウント対応一覧 (枠1〜枠8)】"))
        LabelSetText("StreamerMapCharHeader", Login.W("【キャラ対応 (Slot 1〜7)】"))
        ButtonSetText("StreamerMapCloseBtn", Login.W("閉じる"))
    end

    Login.UpdateStreamerBarUI()
    Login.RefreshStreamerConfigWindowUI()
    Login.RefreshStreamerMappingWindowUI()
end

function Login.UpdateStreamerBarUI()
    if not DoesWindowNameExist("StreamerLoginBar") then return end
    if Login.StreamerMode then
        ButtonSetText("StreamerLoginBarToggleBtn", Login.W("配信モード: ON"))
        ButtonSetPressedFlag("StreamerLoginBarToggleBtn", true)
    else
        ButtonSetText("StreamerLoginBarToggleBtn", Login.W("配信モード: OFF"))
        ButtonSetPressedFlag("StreamerLoginBarToggleBtn", false)
    end
    ButtonSetText("StreamerLoginBarConfigBtn", Login.W("配信ログイン設定"))
end

function Login.ApplyStreamerAccountStageUI()
    Login.UpdateStreamerBarUI()
    if DoesWindowNameExist("LoginWindowStreamerAccountBar") then
        WindowSetShowing("LoginWindowStreamerAccountBar", Login.StreamerMode)
    end
    if DoesWindowNameExist("UsernameBG") then
        WindowSetShowing("UsernameBG", not Login.StreamerMode)
    end
    if DoesWindowNameExist("Username") then
        WindowSetShowing("Username", not Login.StreamerMode)
    end
    if DoesWindowNameExist("LoginWindowPreviousButton") then
        WindowSetShowing("LoginWindowPreviousButton", not Login.StreamerMode)
    end
    if Login.StreamerMode then
        local slot = Login.StreamerActiveAcctSlot or 1
        local acct = Login.StreamerAccounts[slot]
        local dispAlias = Login.GetAccountDisplayAlias(slot)
        TextEditBoxSetText("Username", dispAlias)
        if acct and acct.password and acct.password ~= "" then
            TextEditBoxSetText("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
        else
            TextEditBoxSetText("Password", L"")
        end
        if DoesWindowNameExist("LoginWindowStreamerSlotLabel") then
            LabelSetText("LoginWindowStreamerSlotLabel",
                dispAlias .. Login.W(string.format(" (枠%d)", slot)))
        end
    else
        -- When turned OFF, clear dummy password if present
        if Password and Password.Text == StringToWString(Login.STREAMER_DUMMY_PASS) then
            TextEditBoxSetText("Password", L"")
        end
    end
end

function Login.StepActiveAccountSlot(delta)
    local cur = Login.StreamerActiveAcctSlot or 1
    -- If 2 or more slots have registered realId, cycle among registered slots for smooth login
    local regSlots = {}
    for s = 1, Login.MAX_STREAMER_ACCOUNTS do
        local a = Login.StreamerAccounts[s]
        if a and a.realId and a.realId ~= "" then
            table.insert(regSlots, s)
        end
    end
    if #regSlots >= 2 then
        local curIdx = 1
        for i, s in ipairs(regSlots) do
            if s == cur then
                curIdx = i
                break
            end
        end
        local nextIdx = ((curIdx - 1 + delta) % #regSlots) + 1
        Login.StreamerActiveAcctSlot = regSlots[nextIdx]
    else
        Login.StreamerActiveAcctSlot = ((cur - 1 + delta) % Login.MAX_STREAMER_ACCOUNTS) + 1
    end
    Login.StreamerCfgEditAcctSlot = Login.StreamerActiveAcctSlot
    Login.SaveStreamerData()
    Login.ApplyStreamerAccountStageUI()
end

function Login.OnStreamerCycleAccountPrev()
    Login.StepActiveAccountSlot(-1)
end

function Login.OnStreamerCycleAccountNext()
    Login.StepActiveAccountSlot(1)
end

function Login.ResolveLoginCredentials(userW, passW)
    local rawUser = WStringToString(userW or L"")
    local rawPass = WStringToString(passW or L"")
    local trimmedUserW = Login.TrimWString(userW or L"")

    -- Find matching slot
    local matchedSlot = nil
    if Login.StreamerMode then
        local activeSlot = Login.StreamerActiveAcctSlot or 1
        local activeAlias = Login.GetAccountDisplayAlias(activeSlot)
        local activePreset = Login.GetAccountPresetName(activeSlot)
        if trimmedUserW == activeAlias or trimmedUserW == activePreset then
            matchedSlot = activeSlot
        else
            for s = 1, Login.MAX_STREAMER_ACCOUNTS do
                local acct = Login.StreamerAccounts[s]
                if acct then
                    if trimmedUserW == Login.GetAccountDisplayAlias(s)
                       or trimmedUserW == Login.GetAccountPresetName(s)
                       or (acct.realId ~= "" and rawUser == acct.realId) then
                        matchedSlot = s
                        break
                    end
                end
            end
        end
    else
        -- Even in normal mode, check if rawUser matches a registered realId so Character Select knows the slot
        for s = 1, Login.MAX_STREAMER_ACCOUNTS do
            local acct = Login.StreamerAccounts[s]
            if acct and acct.realId ~= "" and acct.realId == rawUser then
                matchedSlot = s
                break
            end
        end
    end

    if matchedSlot then
        Login.StreamerLastMatchedSlot = matchedSlot
        Login.StreamerActiveAcctSlot  = matchedSlot
        local acct = Login.StreamerAccounts[matchedSlot]
        if Login.StreamerMode and acct and acct.realId and acct.realId ~= "" then
            local finalId = acct.realId
            local finalPass = rawPass
            if (rawPass == Login.STREAMER_DUMMY_PASS or rawPass == "") and acct.password and acct.password ~= "" then
                finalPass = acct.password
            end
            -- Ensure the UI box keeps showing the alias, never raw ID
            TextEditBoxSetText("Username", Login.GetAccountDisplayAlias(matchedSlot))
            if acct.password and acct.password ~= "" then
                TextEditBoxSetText("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
            end
            return finalId, finalPass
        end
    end

    return rawUser, rawPass
end

function Login.GetActiveOrMatchedAccountSlot()
    if Login.StreamerLastMatchedSlot and Login.StreamerLastMatchedSlot >= 1 and Login.StreamerLastMatchedSlot <= Login.MAX_STREAMER_ACCOUNTS then
        return Login.StreamerLastMatchedSlot
    end
    local curAcct = Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD] and Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Account or ""
    if curAcct ~= "" then
        for s = 1, Login.MAX_STREAMER_ACCOUNTS do
            local a = Login.StreamerAccounts[s]
            if a and a.realId == curAcct then
                Login.StreamerLastMatchedSlot = s
                return s
            end
        end
    end
    return Login.StreamerActiveAcctSlot or 1
end

function Login.FindCrossShardInheritedAlias(acctSlot, targetShardId, realNameW)
    if not realNameW or realNameW == L"" then return L"" end
    local acct = Login.StreamerAccounts[acctSlot]
    if not acct or not acct.shards then return L"" end
    for shId, shardSlots in pairs(acct.shards) do
        if shId ~= targetShardId then
            for cSlot = 1, Login.MAX_STREAMER_CHARS do
                local rec = shardSlots[cSlot]
                if rec and rec.realName == realNameW and rec.alias and rec.alias ~= L"" then
                    return rec.alias
                end
            end
        end
    end
    return L""
end

function Login.SyncCharacterListWithStreamerData(acctSlot, shardId)
    if not SystemData or not SystemData.Login or not SystemData.Login.charList then return end
    acctSlot = tonumber(acctSlot) or 1
    shardId  = tonumber(shardId) or 16
    local acct = Login.StreamerAccounts[acctSlot]
    if not acct then return end
    local curLoginAcct = Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD] and Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Account or ""
    if not Login.StreamerMode then
        if not acct.realId or acct.realId == "" or acct.realId ~= curLoginAcct then
            return
        end
    end
    Login.StreamerCfgEditAcctSlot = acctSlot
    Login.StreamerCfgEditShardId  = shardId
    if not acct.shards[shardId] then
        acct.shards[shardId] = {}
    end
    local shardTable = acct.shards[shardId]
    local dirty = Login.MigrateOrphanCharacterAliases(acctSlot, shardId)
    local activeSlots = {}

    for index, item in pairs(SystemData.Login.charList) do
        local cSlot = item.charSlot
        if cSlot ~= nil and cSlot ~= -1 then
            local slotNum = cSlot + 1
            activeSlots[slotNum] = true
            local realNameW = StringToWString(item.charName or "")
            local rec = shardTable[slotNum]
            if not rec then
                rec = { alias = L"", realName = realNameW }
                shardTable[slotNum] = rec
                dirty = true
            else
                if rec.realName ~= L"" and rec.realName ~= realNameW then
                    -- Different character now occupies this slot (due to transfer/deletion/recreation)
                    rec.alias = L""
                    rec.realName = realNameW
                    dirty = true
                elseif rec.realName ~= realNameW then
                    rec.realName = realNameW
                    dirty = true
                end
            end
            -- Cross-shard transfer alias inheritance if alias is unset
            if rec.alias == L"" then
                local inherited = Login.FindCrossShardInheritedAlias(acctSlot, shardId, realNameW)
                if inherited ~= L"" then
                    rec.alias = inherited
                    dirty = true
                end
            end
        end
    end

    -- Clear vacated slots (character transferred out or deleted)
    for cSlot = 1, Login.MAX_STREAMER_CHARS do
        if not activeSlots[cSlot] and shardTable[cSlot] and shardTable[cSlot].realName ~= L"" then
            shardTable[cSlot] = nil
            dirty = true
        end
    end

    if dirty then
        Login.SaveStreamerData()
    end
end

function Login.OnStreamerCharacterDeleted(charSlotZeroBased)
    local slotNum = (tonumber(charSlotZeroBased) or 0) + 1
    local acctSlot = Login.GetActiveOrMatchedAccountSlot()
    local shardId = Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum or UserData.Settings.Login.lastShardSelected or 16
    local acct = Login.StreamerAccounts[acctSlot]
    if acct and acct.shards and acct.shards[shardId] and acct.shards[shardId][slotNum] then
        acct.shards[shardId][slotNum] = nil
        Login.SaveStreamerData()
    end
end

function Login.ApplyStreamerCharacterSelectButtons()
    if Login.CurLoginStage ~= Login.STAGE_CHARACTERSELECT then return end
    if Login.StreamerMode then
        ButtonSetDisabledFlag("CharacterSelectWindowCreateCharacterButton", true)
        ButtonSetDisabledFlag("CharacterSelectWindowDeleteCharacterButton", true)
    else
        local canDelete = (Login.CurStageData and Login.CurStageData.CurCharNum ~= nil)
        ButtonSetDisabledFlag("CharacterSelectWindowDeleteCharacterButton", not canDelete)
        local numChars = (Login.CurStageData and Login.CurStageData.NumChars) or 0
        local maxChars = (Login.CurStageData and Login.CurStageData.MaxChars) or 7
        local canCreate = (numChars < maxChars and not ((numChars >= 1) and IsOneCharPerAcct()) and numChars < Login.MaxPossibleChars)
        ButtonSetDisabledFlag("CharacterSelectWindowCreateCharacterButton", not canCreate)
    end
end

function Login.RefreshCharacterSelectStreamerLabels()
    if Login.CurLoginStage ~= Login.STAGE_CHARACTERSELECT then return end
    if not SystemData or not SystemData.Login or not SystemData.Login.charList then return end
    local curShardId = Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum or UserData.Settings.Login.lastShardSelected or 16
    local curAcctSlot = Login.GetActiveOrMatchedAccountSlot()
    for index, item in pairs(SystemData.Login.charList) do
        if item.charSlot ~= -1 then
            local winName = "Character_" .. index .. "TextWindowName"
            if DoesWindowNameExist(winName) then
                local slotNum = item.charSlot + 1
                if Login.StreamerMode then
                    LabelSetText(winName, Login.GetCharacterDisplayAlias(curAcctSlot, curShardId, slotNum))
                else
                    LabelSetText(winName, StringToWString(item.charName))
                end
            end
        end
    end
    Login.ApplyStreamerCharacterSelectButtons()
end

function Login.ApplyStreamerCharacterCreationUI()
    if DoesWindowNameExist("ApproveNameWindowNameVal") then
        WindowSetAlpha("ApproveNameWindowNameVal", Login.StreamerMode and 0.02 or 1.0)
    end
    if DoesWindowNameExist("ApproveNameWindowNameLabel") and CharacterCreation and CharacterCreation.TID then
        if Login.StreamerMode then
            LabelSetText("ApproveNameWindowNameLabel", GetStringFromTid(CharacterCreation.TID.Name) .. Login.W(" (配信モード保護中)"))
        else
            LabelSetText("ApproveNameWindowNameLabel", GetStringFromTid(CharacterCreation.TID.Name))
        end
    end
end

function Login.OnToggleStreamerMode()
    Login.StreamerMode = not Login.StreamerMode
    Login.SaveStreamerData()
    Login.UpdateStreamerBarUI()
    if Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD then
        Login.ApplyStreamerAccountStageUI()
    elseif Login.CurLoginStage == Login.STAGE_CHARACTERSELECT then
        Login.RefreshCharacterSelectStreamerLabels()
    elseif Login.CurLoginStage == Login.STAGE_CHARACTERCREATION then
        Login.ApplyStreamerCharacterCreationUI()
    end
end

----------------------------------------------------------------
-- Streamer Login Config Window UI & Handlers
----------------------------------------------------------------
function Login.ToggleStreamerConfigWindow()
    if not DoesWindowNameExist("StreamerLoginConfigWindow") then return end
    local showing = WindowGetShowing("StreamerLoginConfigWindow")
    if showing then
        WindowSetShowing("StreamerLoginConfigWindow", false)
    else
        Login.StreamerCfgEditAcctSlot = Login.GetActiveOrMatchedAccountSlot()
        if Login.CurLoginStage == Login.STAGE_CHARACTERSELECT and Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum then
            Login.StreamerCfgEditShardId = Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum
        end
        LabelSetText("StreamerCfgFeedbackLabel", L"")
        Login.RefreshStreamerConfigWindowUI()
        WindowSetShowing("StreamerLoginConfigWindow", true)
    end
end

function Login.CloseStreamerConfigWindow()
    if DoesWindowNameExist("StreamerLoginConfigWindow") then
        WindowSetShowing("StreamerLoginConfigWindow", false)
    end
end

function Login.RefreshStreamerConfigWindowUI()
    if not DoesWindowNameExist("StreamerLoginConfigWindow") then return end
    local slot = Login.StreamerCfgEditAcctSlot or 1
    local shardId = Login.StreamerCfgEditShardId or 16
    local acct = Login.StreamerAccounts[slot]
    if not acct then return end

    LabelSetText("StreamerCfgSlotValue", Login.W(string.format("枠 %d / %d", slot, Login.MAX_STREAMER_ACCOUNTS)))
    local hasId = (acct.realId and acct.realId ~= "")
    local hasPw = (acct.password and acct.password ~= "")
    if hasId and hasPw then
        LabelSetText("StreamerCfgAcctStatus", Login.W("状態: ID・PW 登録済"))
        LabelSetTextColor("StreamerCfgAcctStatus", 120, 255, 160)
    elseif hasId then
        LabelSetText("StreamerCfgAcctStatus", Login.W("状態: IDのみ登録済"))
        LabelSetTextColor("StreamerCfgAcctStatus", 255, 220, 100)
    else
        LabelSetText("StreamerCfgAcctStatus", Login.W("状態: 未設定"))
        LabelSetTextColor("StreamerCfgAcctStatus", 180, 180, 180)
    end

    TextEditBoxSetText("StreamerCfgAcctAliasFieldEdit", (type(acct.alias) == "wstring" and acct.alias) or L"")
    LabelSetText("StreamerCfgAcctAliasHint", Login.W("空欄時: Account " .. tostring(slot)))

    -- Keep masked dummy bullets (********) in the box when registered so user sees it is saved
    if hasId then
        TextEditBoxSetText("StreamerCfgAcctRealIdFieldEdit", StringToWString(Login.STREAMER_DUMMY_PASS))
        LabelSetText("StreamerCfgAcctRealIdHint", Login.W("★登録済 (変更時のみ上書き)"))
        LabelSetTextColor("StreamerCfgAcctRealIdHint", 120, 255, 160)
    else
        TextEditBoxSetText("StreamerCfgAcctRealIdFieldEdit", L"")
        LabelSetText("StreamerCfgAcctRealIdHint", Login.W("未登録 (伏字で入力)"))
        LabelSetTextColor("StreamerCfgAcctRealIdHint", 200, 200, 200)
    end

    if hasPw then
        TextEditBoxSetText("StreamerCfgAcctPassFieldEdit", StringToWString(Login.STREAMER_DUMMY_PASS))
        LabelSetText("StreamerCfgAcctPassHint", Login.W("★保持済 (変更時のみ上書き)"))
        LabelSetTextColor("StreamerCfgAcctPassHint", 120, 255, 160)
    else
        TextEditBoxSetText("StreamerCfgAcctPassFieldEdit", L"")
        LabelSetText("StreamerCfgAcctPassHint", Login.W("未登録 (伏字で入力)"))
        LabelSetTextColor("StreamerCfgAcctPassHint", 200, 200, 200)
    end

    local shardName = Login.GetShardNameById(shardId)
    LabelSetText("StreamerCfgShardValue", StringToWString(shardName))

    local shardSynced = false
    for checkSlot = 1, Login.MAX_STREAMER_CHARS do
        local chkRec = Login.GetCharacterSlotRecord(slot, shardId, checkSlot, false)
        if chkRec and type(chkRec.realName) == "wstring" and chkRec.realName ~= L"" then
            shardSynced = true
            break
        end
    end

    for cSlot = 1, Login.MAX_STREAMER_CHARS do
        local rec = Login.GetCharacterSlotRecord(slot, shardId, cSlot, false)
        local cAlias = (rec and type(rec.alias) == "wstring" and rec.alias) or L""
        local hasAlias = (cAlias ~= L"")
        TextEditBoxSetText("StreamerCfgCharSlot" .. cSlot .. "FieldEdit", cAlias)
        local hasReal = (rec and type(rec.realName) == "wstring" and rec.realName ~= L"")
        local hintWin = "StreamerCfgCharSlot" .. cSlot .. "Hint"
        if hasReal then
            local maskedW = Login.MaskSensitiveWString(rec.realName, false)
            LabelSetText(hintWin, Login.W("実名: ") .. maskedW .. Login.W(" (空欄: Char " .. tostring(cSlot) .. ")"))
            LabelSetTextColor(hintWin, 140, 235, 210)
        elseif shardSynced then
            if hasAlias then
                LabelSetText(hintWin, Login.W("(空き枠・非表示)"))
                LabelSetTextColor(hintWin, 235, 185, 100)
            else
                LabelSetText(hintWin, Login.W("(空き枠・キャラ不在)"))
                LabelSetTextColor(hintWin, 135, 135, 145)
            end
        else
            LabelSetText(hintWin, Login.W("未同期 (空欄時: Character " .. tostring(cSlot) .. ")"))
            LabelSetTextColor(hintWin, 170, 190, 210)
        end
    end
end

function Login.OnStreamerCfgSlotPrev()
    Login.StreamerCfgEditAcctSlot = ((Login.StreamerCfgEditAcctSlot - 2) % Login.MAX_STREAMER_ACCOUNTS) + 1
    LabelSetText("StreamerCfgFeedbackLabel", L"")
    Login.RefreshStreamerConfigWindowUI()
    Login.RefreshStreamerMappingWindowUI()
end

function Login.OnStreamerCfgSlotNext()
    Login.StreamerCfgEditAcctSlot = (Login.StreamerCfgEditAcctSlot % Login.MAX_STREAMER_ACCOUNTS) + 1
    LabelSetText("StreamerCfgFeedbackLabel", L"")
    Login.RefreshStreamerConfigWindowUI()
    Login.RefreshStreamerMappingWindowUI()
end

function Login.StepStreamerCfgShard(delta)
    local list = Login.GetSelectableShardList()
    if #list == 0 then return end
    local curIdx = 1
    for i, item in ipairs(list) do
        if item.id == Login.StreamerCfgEditShardId then
            curIdx = i
            break
        end
    end
    local nextIdx = ((curIdx - 1 + delta) % #list) + 1
    Login.StreamerCfgEditShardId = list[nextIdx].id
    Login.RefreshStreamerConfigWindowUI()
    Login.RefreshStreamerMappingWindowUI()
end

function Login.OnStreamerCfgShardPrev()
    Login.StepStreamerCfgShard(-1)
end

function Login.OnStreamerCfgShardNext()
    Login.StepStreamerCfgShard(1)
end

function Login.OnStreamerCfgSave()
    local slot = Login.StreamerCfgEditAcctSlot or 1
    local shardId = Login.StreamerCfgEditShardId or 16
    local acct = Login.StreamerAccounts[slot]
    if not acct then return end

    local aliasW     = Login.GetEditBoxWString("StreamerCfgAcctAliasFieldEdit")
    local newRealIdW = Login.GetEditBoxWString("StreamerCfgAcctRealIdFieldEdit")
    local newPassW   = Login.GetEditBoxWString("StreamerCfgAcctPassFieldEdit")

    acct.alias = aliasW
    if newRealIdW ~= L"" then
        local idStr = WStringToString(newRealIdW)
        if idStr and idStr ~= "" and idStr ~= Login.STREAMER_DUMMY_PASS then
            acct.realId = idStr
        end
    end
    if newPassW ~= L"" then
        local pwStr = WStringToString(newPassW)
        if pwStr and pwStr ~= "" and pwStr ~= Login.STREAMER_DUMMY_PASS then
            acct.password = pwStr
        end
    end

    for cSlot = 1, Login.MAX_STREAMER_CHARS do
        local cAliasW = Login.GetEditBoxWString("StreamerCfgCharSlot" .. cSlot .. "FieldEdit")
        local rec = Login.GetCharacterSlotRecord(slot, shardId, cSlot, false)
        if cAliasW ~= L"" or (rec and rec.realName and rec.realName ~= L"") then
            rec = Login.GetCharacterSlotRecord(slot, shardId, cSlot, true)
            rec.alias = cAliasW
        elseif rec then
            rec.alias = L""
        end
    end

    Login.StreamerActiveAcctSlot = slot
    Login.SaveStreamerData()
    Login.RefreshStreamerConfigWindowUI()
    Login.RefreshStreamerMappingWindowUI()

    if Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD then
        Login.ApplyStreamerAccountStageUI()
    elseif Login.CurLoginStage == Login.STAGE_CHARACTERSELECT then
        Login.RefreshCharacterSelectStreamerLabels()
    end

    LabelSetText("StreamerCfgFeedbackLabel", Login.W(string.format("枠 %d の設定を簡易暗号化してPC内に保存し、適用しました。", slot)))
end

function Login.OnStreamerCfgClearSlot()
    local slot = Login.StreamerCfgEditAcctSlot or 1
    Login.StreamerAccounts[slot] = {
        alias    = L"",
        realId   = "",
        password = "",
        shards   = {},
    }
    Login.SaveStreamerData(true)
    Login.RefreshStreamerConfigWindowUI()
    Login.RefreshStreamerMappingWindowUI()
    if Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD then
        Login.ApplyStreamerAccountStageUI()
    elseif Login.CurLoginStage == Login.STAGE_CHARACTERSELECT then
        Login.RefreshCharacterSelectStreamerLabels()
    end
    LabelSetText("StreamerCfgFeedbackLabel", Login.W(string.format("枠 %d の登録データを消去しました。", slot)))
end

----------------------------------------------------------------
-- Streamer Mapping Confirmation Window UI & Handlers
----------------------------------------------------------------
function Login.ToggleStreamerMappingWindow()
    if not DoesWindowNameExist("StreamerLoginMappingWindow") then return end
    local showing = WindowGetShowing("StreamerLoginMappingWindow")
    if showing then
        WindowSetShowing("StreamerLoginMappingWindow", false)
    else
        Login.StreamerMapRevealReal = false
        Login.RefreshStreamerMappingWindowUI()
        WindowSetShowing("StreamerLoginMappingWindow", true)
    end
end

function Login.CloseStreamerMappingWindow()
    if DoesWindowNameExist("StreamerLoginMappingWindow") then
        WindowSetShowing("StreamerLoginMappingWindow", false)
    end
end

function Login.OnToggleStreamerMapReveal()
    Login.StreamerMapRevealReal = not Login.StreamerMapRevealReal
    Login.RefreshStreamerMappingWindowUI()
end

function Login.OnStreamerMapSelectAcct()
    local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not winName then return end
    local id = WindowGetId(winName)
    if id and id >= 1 and id <= Login.MAX_STREAMER_ACCOUNTS then
        Login.StreamerCfgEditAcctSlot = id
        Login.RefreshStreamerConfigWindowUI()
        Login.RefreshStreamerMappingWindowUI()
    end
end

function Login.RefreshStreamerMappingWindowUI()
    if not DoesWindowNameExist("StreamerLoginMappingWindow") then return end

    if Login.StreamerMapRevealReal then
        ButtonSetText("StreamerMapRevealBtn", Login.W("実名表示: 全表示中"))
        ButtonSetPressedFlag("StreamerMapRevealBtn", true)
    else
        ButtonSetText("StreamerMapRevealBtn", Login.W("実名表示: マスク中"))
        ButtonSetPressedFlag("StreamerMapRevealBtn", false)
    end

    local selectedSlot = Login.StreamerCfgEditAcctSlot or 1
    local shardId      = Login.StreamerCfgEditShardId or 16

    for s = 1, Login.MAX_STREAMER_ACCOUNTS do
        local rowWin = "StreamerMapAcctRow" .. s
        if DoesWindowNameExist(rowWin) then
            local acct = Login.StreamerAccounts[s]
            local dispAlias = Login.GetAccountDisplayAlias(s)
            local isPreset = (not acct or not acct.alias or acct.alias == L"")
            local presetTag = isPreset and Login.W(" (プリセット)") or L""
            local realIdW = (acct and acct.realId and acct.realId ~= "") and StringToWString(acct.realId) or L""
            local maskedId = Login.MaskSensitiveWString(realIdW, Login.StreamerMapRevealReal)
            local pwTag = (acct and acct.password and acct.password ~= "") and Login.W(" [PW:保持済]") or Login.W(" [PW:未設定]")
            local prefix = (s == selectedSlot) and Login.W("▶ ") or Login.W("   ")

            local lineText = prefix .. Login.W(string.format("枠%d: ", s)) .. dispAlias .. presetTag
                .. Login.W("   ⇔   実ID: ") .. maskedId .. pwTag
            LabelSetText(rowWin, lineText)

            if s == selectedSlot then
                LabelSetTextColor(rowWin, 120, 255, 160)
            elseif realIdW ~= L"" then
                LabelSetTextColor(rowWin, 255, 255, 255)
            else
                LabelSetTextColor(rowWin, 150, 150, 150)
            end
        end
    end

    LabelSetText("StreamerMapSlotValue", Login.W(string.format("枠 %d / %d", selectedSlot, Login.MAX_STREAMER_ACCOUNTS)))
    LabelSetText("StreamerMapShardValue", StringToWString(Login.GetShardNameById(shardId)))

    local mapShardSynced = false
    for checkSlot = 1, Login.MAX_STREAMER_CHARS do
        local chkRec = Login.GetCharacterSlotRecord(selectedSlot, shardId, checkSlot, false)
        if chkRec and type(chkRec.realName) == "wstring" and chkRec.realName ~= L"" then
            mapShardSynced = true
            break
        end
    end

    for cSlot = 1, Login.MAX_STREAMER_CHARS do
        local rowWin = "StreamerMapCharRow" .. cSlot
        if DoesWindowNameExist(rowWin) then
            local rec = Login.GetCharacterSlotRecord(selectedSlot, shardId, cSlot, false)
            local dispAlias = Login.GetCharacterDisplayAlias(selectedSlot, shardId, cSlot)
            local isPreset = (not rec or not rec.alias or rec.alias == L"")
            local presetTag = isPreset and Login.W(" (プリセット)") or L""
            local realNameW = (rec and rec.realName) or L""
            local maskedChar
            if realNameW == L"" and mapShardSynced then
                maskedChar = Login.W("(空き枠 / キャラ不在)")
            else
                maskedChar = Login.MaskSensitiveWString(realNameW, Login.StreamerMapRevealReal)
            end

            local lineText = Login.W(string.format("   Slot %d: ", cSlot)) .. dispAlias .. presetTag
                .. Login.W("   ⇔   実キャラ名: ") .. maskedChar
            LabelSetText(rowWin, lineText)

            if realNameW ~= L"" then
                LabelSetTextColor(rowWin, 255, 240, 180)
            elseif mapShardSynced and not isPreset then
                LabelSetTextColor(rowWin, 235, 185, 100)
            elseif not isPreset then
                LabelSetTextColor(rowWin, 255, 240, 180)
            else
                LabelSetTextColor(rowWin, 150, 150, 150)
            end
        end
    end
end

----------------------------------------------------------------
-- Concise 1-Line Tooltips for Streamer Login Mode Controls
----------------------------------------------------------------
function Login.OnStreamerControlMouseOver()
    local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not winName or not Tooltips then return end

    local msg = nil
    if winName == "StreamerLoginBarToggleBtn" then
        msg = Login.W("配信ログインモードのON/OFF切替（ID・PW・キャラ名をエイリアス保護）")
    elseif winName == "StreamerLoginBarConfigBtn" then
        msg = Login.W("アカウント(最大8枠)とキャラのエイリアス・PW設定画面を開く")
    elseif winName == "LoginWindowStreamerPrevBtn" or winName == "LoginWindowStreamerNextBtn" or winName == "LoginWindowStreamerSlotLabel" then
        msg = Login.W("ログインするアカウント枠（エイリアス）を切り替え")
    elseif string.find(winName, "StreamerCfgAcctSlot") or string.find(winName, "StreamerCfgSlot") then
        msg = Login.W("設定するアカウント枠（1〜8）を切り替え")
    elseif string.find(winName, "StreamerCfgAcctAlias") then
        msg = Login.W("画面に表示する仮のアカウント名（未入力時は Account 1〜8）")
    elseif string.find(winName, "StreamerCfgAcctRealId") then
        msg = Login.W("実際のUOアカウントID（伏字入力・簡易暗号化してPC内に保存）")
    elseif string.find(winName, "StreamerCfgAcctPass") then
        msg = Login.W("ログイン用パスワード（伏字入力・簡易暗号化してPC内に保存）")
    elseif string.find(winName, "StreamerCfgCharHeader") or string.find(winName, "StreamerCfgShard") then
        msg = Login.W("キャラエイリアスを設定する対象シャードを切り替え")
    elseif string.find(winName, "StreamerCfgCharSlot") then
        msg = Login.W("キャラ選択画面の表示名（未入力時は Character 1〜7）")
    elseif winName == "StreamerCfgSaveBtn" then
        msg = Login.W("現在の枠の設定を簡易暗号化してPC内に保存・即時反映")
    elseif winName == "StreamerCfgMapBtn" then
        msg = Login.W("エイリアスと実ID・実キャラ名のマッピング対応表を表示")
    elseif winName == "StreamerCfgClearBtn" then
        msg = Login.W("現在選択している枠の登録データを消去")
    elseif winName == "StreamerCfgCloseBtn" then
        msg = Login.W("設定画面を閉じる")
    elseif winName == "StreamerMapRevealBtn" then
        msg = Login.W("実アカウントID・実キャラ名の伏字解除とマスク表示を切り替え")
    end

    if msg then
        Tooltips.CreateTextOnlyTooltip(winName, msg)
        Tooltips.Finalize()
        Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
    end
end

----------------------------------------------------------------
-- BUG-568: Regression Self-Test (STAGE_SERVERSELECT Duplicate Shard Deduplication & Cleanup)
----------------------------------------------------------------
function Login.RunBug568ServerSelectDedupSelfTest()
    local res = { passed = 0, failed = 0, checks = {} }
    local function assertCheck(cond, name)
        if cond then
            res.passed = res.passed + 1
            res.checks[#res.checks + 1] = { name = name, ok = true }
        else
            res.failed = res.failed + 1
            res.checks[#res.checks + 1] = { name = name, ok = false }
        end
    end

    -- Save live globals
    local origCurStageData       = Login.CurStageData
    local origMaxCreated         = Login.MaxCreatedShardRows
    local origShardList          = SystemData and SystemData.Login and SystemData.Login.shardList
    local origDoesWinExist       = DoesWindowNameExist
    local origCreateWin          = CreateWindowFromTemplate
    local origDestroyWin         = DestroyWindow
    local origAssignFocus        = WindowAssignFocus
    local origLabelSetText       = LabelSetText
    local origBtnSetDisabled     = ButtonSetDisabledFlag
    local origBtnSetText         = ButtonSetText
    local origBtnSetPressed      = ButtonSetPressedFlag
    local origWinClearAnchors    = WindowClearAnchors
    local origWinAddAnchor       = WindowAddAnchor
    local origWinSetShowing      = WindowSetShowing
    local origWinSetId           = WindowSetId
    local origWinGetId           = WindowGetId
    local origDynImgSetTex       = DynamicImageSetTexture
    local origScrollRect         = ScrollWindowUpdateScrollRect
    local origScrollOffset       = ScrollWindowSetOffset
    local origGetPing            = GetShardPingInfo
    local origLoadFav            = Login.LoadFavoriteShards
    local origLearnShards        = Login.LearnShardListFromServer

    local okRun, runErr = pcall(function()
        local mockWindows = {}
        local mockIds     = {}
        local createCalls = 0

        DoesWindowNameExist      = function(n) return mockWindows[n] == true end
        CreateWindowFromTemplate = function(n) mockWindows[n] = true; createCalls = createCalls + 1 end
        DestroyWindow            = function(n) mockWindows[n] = nil; mockIds[n] = nil end
        WindowAssignFocus        = function() end
        LabelSetText             = function() end
        ButtonSetDisabledFlag    = function() end
        ButtonSetText            = function() end
        ButtonSetPressedFlag     = function() end
        WindowClearAnchors       = function() end
        WindowAddAnchor          = function() end
        WindowSetShowing         = function() end
        WindowSetId              = function(n, id) mockIds[n] = id end
        WindowGetId              = function(n) return mockIds[n] or 0 end
        DynamicImageSetTexture   = function() end
        ScrollWindowUpdateScrollRect = function() end
        ScrollWindowSetOffset    = function() end
        GetShardPingInfo         = function() return 45, 0 end
        Login.LoadFavoriteShards = function() end
        Login.LearnShardListFromServer = function() end

        Login.CurStageData = {}
        Login.MaxCreatedShardRows = 0
        SystemData = SystemData or {}
        SystemData.Login = SystemData.Login or { MEDIUM_POPULATION = 2, HIGH_POPULATION = 3 }
        SystemData.Settings = SystemData.Settings or { Language = { type = 1, LANGUAGE_JPN = 1 } }
        UserData = UserData or { Settings = { Login = { lastShardSelected = 61 } } }

        -- Inject duplicate shardNum=61 (JPN New Legacy S2) at indices 28 & 30 plus invalid rows
        SystemData.Login.shardList = {
            [28] = { shardNum = 61, shardName = "JPN New Legacy S2", timeZone = 247, population = 1, percentFull = 10 },
            [29] = { shardNum = 47, shardName = "New Legacy S2",     timeZone = 5,   population = 1, percentFull = 15 },
            [30] = { shardNum = 61, shardName = "JPN New Legacy S2", timeZone = 247, population = 1, percentFull = 10 },
            [31] = { shardNum = 54, shardName = "Test Center 1",     timeZone = 50,  population = 1, percentFull = 5  },
            [32] = { shardNum = -1, shardName = "InvalidMinusOne",   timeZone = 0,   population = 0, percentFull = 0  },
            [33] = { shardNum = 99, shardName = "   ",               timeZone = 0,   population = 0, percentFull = 0  },
        }

        -- First Initialize
        Login.LoginStages[Login.STAGE_SERVERSELECT].Initialize()
        local counts = {}
        for _, sh in ipairs(Login.CurStageData.SortedShardList or {}) do
            counts[sh.shardNum] = (counts[sh.shardNum] or 0) + 1
        end
        local activeWinCount = 0
        for wn, alive in pairs(mockWindows) do
            if alive and string.find(wn, "^shard_") then
                activeWinCount = activeWinCount + 1
            end
        end
        assertCheck(
            #(Login.CurStageData.SortedShardList or {}) == 3
                and Login.CurStageData.NumShards == 3
                and counts[61] == 1 and counts[47] == 1 and counts[54] == 1
                and activeWinCount == 3 and mockWindows["shard_4"] == nil,
            "CASE1_DEDUP_DUPLICATE_SHARD_61_AND_SKIP_INVALID"
        )

        -- Second Initialize without Shutdown (stale row cleanup safety)
        mockWindows["shard_9"] = true
        Login.MaxCreatedShardRows = 9
        Login.LoginStages[Login.STAGE_SERVERSELECT].Initialize()
        local activeWinCount2 = 0
        for wn, alive in pairs(mockWindows) do
            if alive and string.find(wn, "^shard_") then
                activeWinCount2 = activeWinCount2 + 1
            end
        end
        assertCheck(
            #(Login.CurStageData.SortedShardList or {}) == 3
                and Login.CurStageData.NumShards == 3
                and activeWinCount2 == 3 and mockWindows["shard_9"] == nil,
            "CASE2_REINIT_CLEANUP_STALE_SHARD_WINDOWS"
        )

        -- Shutdown cleans up all rows safely
        Login.LoginStages[Login.STAGE_SERVERSELECT].Shutdown()
        local remainAfterShutdown = 0
        for wn, alive in pairs(mockWindows) do
            if alive and string.find(wn, "^shard_") then
                remainAfterShutdown = remainAfterShutdown + 1
            end
        end
        assertCheck(remainAfterShutdown == 0 and Login.CurStageData.NumShards == 0, "CASE3_SHUTDOWN_DESTROYS_ALL_ROWS")
    end)

    -- Restore live globals unconditionally
    Login.CurStageData             = origCurStageData
    Login.MaxCreatedShardRows      = origMaxCreated
    if SystemData and SystemData.Login then
        SystemData.Login.shardList = origShardList
    end
    DoesWindowNameExist            = origDoesWinExist
    CreateWindowFromTemplate       = origCreateWin
    DestroyWindow                  = origDestroyWin
    WindowAssignFocus              = origAssignFocus
    LabelSetText                   = origLabelSetText
    ButtonSetDisabledFlag          = origBtnSetDisabled
    ButtonSetText                  = origBtnSetText
    ButtonSetPressedFlag           = origBtnSetPressed
    WindowClearAnchors             = origWinClearAnchors
    WindowAddAnchor                = origWinAddAnchor
    WindowSetShowing               = origWinSetShowing
    WindowSetId                    = origWinSetId
    WindowGetId                    = origWinGetId
    DynamicImageSetTexture         = origDynImgSetTex
    ScrollWindowUpdateScrollRect   = origScrollRect
    ScrollWindowSetOffset          = origScrollOffset
    GetShardPingInfo               = origGetPing
    Login.LoadFavoriteShards       = origLoadFav
    Login.LearnShardListFromServer = origLearnShards

    if not okRun then
        res.failed = res.failed + 1
        res.checks[#res.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false }
    end
    return res
end

-- BUG-619 / BUG-620: Regression Self-Test for Waypoint Self-Heal, +1 displayIndex offset, string.find parsers & empty-overwrite guard
function Login.RunBug619SelfTest()
    local failures = {}
    local function check(cond, msg)
        if not cond then
            failures[#failures + 1] = msg
        end
    end

    local origWP       = WindowData and WindowData.WaypointDisplay
    local origSetWp    = UOSetWaypointTypeDisplayInfo
    local origReg      = RegisterWindowData
    local origUnreg    = UnregisterWindowData
    local origReadFav  = Login.ReadFavShardsFromFile
    local origWriteFav = Login.WriteFavShardsToFile
    local origReadSlm  = Login.ReadRawSlmLinesFromFile
    local origTlCreate = TextLogCreate
    local origFav      = Login.FavoriteShards
    local origMode     = Login.StreamerMode
    local origSlot     = Login.StreamerActiveAcctSlot
    local origAccts    = Login.StreamerAccounts

    local calls = {}
    local writtenFavLines = {}

    local okRun, runErr = pcall(function()
        WindowData = WindowData or {}
        RegisterWindowData = nil
        UnregisterWindowData = nil
        TextLogCreate = nil -- Strictly isolate from disk I/O during self-test
        UOSetWaypointTypeDisplayInfo = function(wtype, mode, icon, toggle)
            calls[#calls + 1] = { wtype = wtype, mode = mode, icon = icon, toggle = toggle }
        end
        Login.ReadFavShardsFromFile = function() return false, {}, 0 end
        Login.WriteFavShardsToFile = function(path, lineStr)
            writtenFavLines[#writtenFavLines + 1] = { path = path, line = lineStr }
            return true
        end
        Login.ReadRawSlmLinesFromFile = function() return {}, 0 end

        -- Case 1: Live UOSA +1 offset (RADAR[14]=23): ATLAS[14]=2001 heals to (14, "ATLAS", 23, true) -> XML icon="22"
        calls = {}
        WindowData.WaypointDisplay = {
            displayTypes = {
                ATLAS = { [14] = { displayIndex = 2001 } },
                RADAR = { [14] = { displayIndex = 23 } },
            },
        }
        local h1 = Login.HealContaminatedWaypoints(true, true)
        check(h1 == 1 and #calls == 1 and calls[1].wtype == 14 and calls[1].mode == "ATLAS" and calls[1].icon == 23 and calls[1].toggle == true,
            "Case 1: ATLAS[14]=2001 healed to displayIndex=23 (XML icon=22)")

        -- Case 2: Contaminated RADAR[4]=1001 (shard 0) migrates to .dat and heals to (4, "RADAR", 24, true) -> XML icon="23"
        calls = {}
        writtenFavLines = {}
        Login.FavoriteShards = {}
        WindowData.WaypointDisplay = {
            displayTypes = {
                ATLAS = { [14] = { displayIndex = 23 } },
                RADAR = { [4] = { displayIndex = 1001 }, [14] = { displayIndex = 23 } },
            },
        }
        Login.LoadFavoriteShards()
        check(Login.FavoriteShards[0] == true, "Case 2a: Shard 0 migrated from RADAR[4]=1001")
        check(#writtenFavLines >= 1 and writtenFavLines[1].line == "FAV|0", "Case 2b: Migrated shard persisted as FAV|0")
        check(#calls == 1 and calls[1].wtype == 4 and calls[1].mode == "RADAR" and calls[1].icon == 24 and calls[1].toggle == true,
            "Case 2c: RADAR[4]=1001 healed to displayIndex=24 (XML icon=23)")

        -- Case 3: Normal/custom values (< 1000 / < 2000) are NEVER touched
        calls = {}
        WindowData.WaypointDisplay = {
            displayTypes = {
                ATLAS = { [14] = { displayIndex = 35 } },
                RADAR = { [4] = { displayIndex = 24 }, [5] = { displayIndex = 33 }, [14] = { displayIndex = 23 } },
            },
        }
        local h3 = Login.HealContaminatedWaypoints(true, true)
        check(h3 == 0 and #calls == 0, "Case 3: Normal/custom waypoint icons untouched")

        -- Case 4: SaveFavoriteShards & SaveStreamerData NEVER call UOSetWaypointTypeDisplayInfo with >= 1000
        calls = {}
        Login.FavoriteShards = { [16] = true, [20] = true }
        Login.SaveFavoriteShards()
        Login.StreamerMode = true
        Login.StreamerActiveAcctSlot = 2
        Login.SaveStreamerData(true)
        check(#calls == 0, "Case 4: SaveFavoriteShards and SaveStreamerData never write Waypoints")

        -- Case 5 (BUG-620): Pure string.find parsers (no string.gmatch) accurately parse FAV & SLM records
        local favTbl, favCnt = Login.ParseFavShardPayload("0,16,20,54,61")
        check(favCnt == 5 and favTbl[0] and favTbl[16] and favTbl[20] and favTbl[54] and favTbl[61],
            "Case 5a: ParseFavShardPayload restores all 5 shards without gmatch")
        local pFields = Login.SplitByPipe("ACCT|1|AA|BB|CC")
        check(#pFields == 5 and pFields[1] == "ACCT" and pFields[2] == "1" and pFields[5] == "CC",
            "Case 5b: SplitByPipe parses 5 pipe fields without gmatch")

        -- Case 6 (BUG-620): Empty-memory overwrite guard rejects wiping disk ACCT/CHAR records
        Login.InitEmptyStreamerTable()
        Login.ReadRawSlmLinesFromFile = function()
            return { "STATE|1|1|16|0", "ACCT|1|0041|0042|0043" }, 1
        end
        local savedOk = Login.SaveStreamerData()
        check(savedOk == false, "Case 6: SaveStreamerData refuses to overwrite disk ACCT/CHAR with empty memory")
    end)

    if WindowData then WindowData.WaypointDisplay = origWP end
    UOSetWaypointTypeDisplayInfo = origSetWp
    RegisterWindowData = origReg
    UnregisterWindowData = origUnreg
    Login.ReadFavShardsFromFile = origReadFav
    Login.WriteFavShardsToFile = origWriteFav
    Login.ReadRawSlmLinesFromFile = origReadSlm
    TextLogCreate = origTlCreate
    Login.FavoriteShards = origFav
    Login.StreamerMode = origMode
    Login.StreamerActiveAcctSlot = origSlot
    Login.StreamerAccounts = origAccts

    if not okRun then
        failures[#failures + 1] = "RUNTIME_ERROR: " .. tostring(runErr)
    end
    return (#failures == 0), failures
end

