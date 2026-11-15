----------------------------------------------------------------
-- Artemis Core: UTF-8 / WString & Safe Settings Persistence
-- File: Core/UTF8.lua
--
-- Provides:
-- 1. Artemis.W(str): UTF-8 string -> UTF-16 wstring converter
-- 2. Artemis.S(wstr): UTF-16 wstring -> UTF-8 string converter
-- 3. TinyXML profile corruption (60KB reset) sanitizer
-- 4. Interface.Save* / Load* compatibility API
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.Version = "0.1.0-alpha"
Artemis.Name = "Artemis"

Interface = Interface or {}
Interface.DestroyWindowOnClose = Interface.DestroyWindowOnClose or {}
Interface.OnCloseCallBack = Interface.OnCloseCallBack or {}

InterfaceCore = InterfaceCore or {}
if type(InterfaceCore.scale) ~= "number" or InterfaceCore.scale <= 0 then
	InterfaceCore.scale = 1.0
end

----------------------------------------------------------------
-- 1. UTF-8 <-> UTF-16 WString Conversion
----------------------------------------------------------------
function Artemis.W(str)
	if not str then
		return L""
	end
	if type(str) == "wstring" then
		return str
	end
	str = tostring(str)
	if str == "" then
		return L""
	end
	if Artemis.Locale and Artemis.Locale.Translate then
		str = Artemis.Locale.Translate(str)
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

function Artemis.S(val)
	if val == nil then
		return ""
	end
	if type(val) == "string" then
		return val
	end
	if type(val) == "wstring" then
		local len = wstring.len(val)
		if not len or len <= 0 then
			return ""
		end
		local parts = {}
		for i = 1, len do
			local cp = wstring.byte(val, i)
			if cp and cp > 0 then
				if cp < 0x80 then
					table.insert(parts, string.char(cp))
				elseif cp < 0x800 then
					local b1 = 0xC0 + math.floor(cp / 64)
					local b2 = 0x80 + (cp % 64)
					table.insert(parts, string.char(b1, b2))
				elseif cp < 0x10000 then
					local b1 = 0xE0 + math.floor(cp / 4096)
					local b2 = 0x80 + (math.floor(cp / 64) % 64)
					local b3 = 0x80 + (cp % 64)
					table.insert(parts, string.char(b1, b2, b3))
				end
			end
		end
		return table.concat(parts)
	end
	return tostring(val)
end

-- Aliases so both short (Artemis.W / Artemis.S) and explicit names work everywhere
Artemis.WStringToUTF8 = Artemis.S
Artemis.UTF8ToWString = Artemis.W

-- Legacy CustomMod.W alias so shared snippets work seamlessly
CustomMod = CustomMod or {}
CustomMod.W = Artemis.W

----------------------------------------------------------------
-- 2. TinyXML Profile Corruption (60KB Reset) Sanitizer
----------------------------------------------------------------
function Interface.SanitizeWStringForXml(wstr, maxLen)
	if type(wstr) ~= type(L"") then
		return L""
	end
	local n = wstring.len(wstr)
	if n == 0 then
		return L""
	end
	local dirty = false
	for i = 1, n do
		local c = wstring.byte(wstr, i)
		if not c or (c < 0x20 and c ~= 0x09) or (c >= 0xD800 and c <= 0xDFFF) or c >= 0xFFFD then
			dirty = true
			break
		end
	end
	local limit = maxLen or 40
	if not dirty and n <= limit then
		return wstr
	end
	local clean = L""
	local count = 0
	for i = 1, n do
		local c = wstring.byte(wstr, i)
		if c and (c == 0x09 or (c >= 0x20 and (c < 0xD800 or c > 0xDFFF) and c < 0xFFFD)) then
			clean = clean .. wstring.sub(wstr, i, i)
			count = count + 1
			if count >= limit then
				break
			end
		end
	end
	return clean
end

function Interface.SanitizeUIVariablesInMemory()
	if SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.UIVariables then
		local vars = SystemData.Settings.Interface.UIVariables
		local mutated = false

		if vars.StringNames and vars.StringValues then
			for i = #vars.StringNames, 1, -1 do
				local sn = tostring(vars.StringNames[i] or "")
				local sv = vars.StringValues[i]
				if type(sv) ~= "string"
					or sv == ""
					or sv == "__EMPTY__"
					or sn == "Artemis_BuffSnapshot"
					or string.sub(sn, 1, 25) == "TreasureHunt_ScannedRunes" then
					table.remove(vars.StringNames, i)
					table.remove(vars.StringValues, i)
					mutated = true
				elseif string.len(sv) > 120 then
					vars.StringValues[i] = string.sub(sv, 1, 120)
				end
			end
		end

		if vars.NumberNames and vars.NumberValues then
			-- Keep at most 48 most-recently-saved container positions (plus player backpack)
			-- so historical monster corpse / treasure chest positions never bloat character XML saves.
			local keepBagIds = {}
			local keepCount  = 0
			local MAX_BAG_POS = 48
			if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
				local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
				local bpId = bpSlot and tonumber(bpSlot.objectId) or 0
				if bpId > 0 then
					keepBagIds[tostring(bpId)] = true
					keepCount = 1
				end
			end
			if ContainerWindow and ContainerWindow.OpenContainers then
				for cid, info in pairs(ContainerWindow.OpenContainers) do
					if type(info) == "table" and not info.isCorpse then
						local scid = tostring(cid)
						if not keepBagIds[scid] then
							keepBagIds[scid] = true
							keepCount = keepCount + 1
						end
					end
				end
			end

			local totalBagPosEntries = 0
			for i = #vars.NumberNames, 1, -1 do
				local nn = tostring(vars.NumberNames[i] or "")
				if string.sub(nn, 1, 18) == "Artemis_BagPosV2X_" or string.sub(nn, 1, 18) == "Artemis_BagPosV2Y_" then
					totalBagPosEntries = totalBagPosEntries + 1
					local bagIdStr = string.sub(nn, 19)
					if bagIdStr ~= "" and not keepBagIds[bagIdStr] and keepCount < MAX_BAG_POS then
						keepBagIds[bagIdStr] = true
						keepCount = keepCount + 1
					end
				end
			end

			if totalBagPosEntries > (MAX_BAG_POS * 2) or #vars.NumberNames > 0 then
				for i = #vars.NumberNames, 1, -1 do
					local nn = tostring(vars.NumberNames[i] or "")
					if string.sub(nn, 1, 25) == "TreasureHunt_ScannedRunes" then
						table.remove(vars.NumberNames, i)
						table.remove(vars.NumberValues, i)
						mutated = true
					elseif totalBagPosEntries > (MAX_BAG_POS * 2)
						and (string.sub(nn, 1, 18) == "Artemis_BagPosV2X_" or string.sub(nn, 1, 18) == "Artemis_BagPosV2Y_") then
						local bagIdStr = string.sub(nn, 19)
						if not keepBagIds[bagIdStr] then
							table.remove(vars.NumberNames, i)
							table.remove(vars.NumberValues, i)
							mutated = true
						end
					end
				end
			end
		end

		if mutated and Artemis and Artemis.DataStore and Artemis.DataStore.InvalidateVarIndex then
			Artemis.DataStore.InvalidateVarIndex()
		end
	end
	if type(UIVariables) ~= "table" or type(UIVariables.WStrings) ~= "table" then
		return
	end
	local emptyKeys = {}
	for k, v in pairs(UIVariables.WStrings) do
		if type(v) == type(L"") then
			local cleaned = Interface.SanitizeWStringForXml(v, 40)
			if cleaned == L"" then
				table.insert(emptyKeys, k)
			elseif cleaned ~= v then
				UIVariables.WStrings[k] = cleaned
			end
		else
			table.insert(emptyKeys, k)
		end
	end
	for i = 1, #emptyKeys do
		UIVariables.WStrings[emptyKeys[i]] = nil
	end
end

----------------------------------------------------------------
-- 3. Settings Save / Load API (Compatible with Cepa / Onion)
----------------------------------------------------------------
function Interface.DeleteSetting(settingName)
	if not settingName or type(UIVariables) ~= "table" then
		return
	end
	if UIVariables.Numbers then UIVariables.Numbers[settingName] = nil end
	if UIVariables.Strings then UIVariables.Strings[settingName] = nil end
	if UIVariables.WStrings then UIVariables.WStrings[settingName] = nil end
	if UIVariables.Booleans then UIVariables.Booleans[settingName] = nil end
	if UIVariables.Colors then UIVariables.Colors[settingName] = nil end
	if UIVariables.Positions then UIVariables.Positions[settingName] = nil end
end

function Interface.SaveBoolean(settingName, settingValue)
	if not settingName or type(UIVariables) ~= "table" or not UIVariables.Booleans then
		return
	end
	UIVariables.Booleans[settingName] = (settingValue == true)
end

function Interface.LoadBoolean(settingName, defaultValue)
	if settingName and type(UIVariables) == "table" and UIVariables.Booleans and UIVariables.Booleans[settingName] ~= nil then
		return UIVariables.Booleans[settingName]
	end
	return defaultValue
end

function Interface.SaveNumber(settingName, settingValue)
	if not settingName or type(UIVariables) ~= "table" or not UIVariables.Numbers then
		return
	end
	local num = tonumber(settingValue)
	if num ~= nil then
		UIVariables.Numbers[settingName] = num
	end
end

function Interface.LoadNumber(settingName, defaultValue)
	if settingName and type(UIVariables) == "table" and UIVariables.Numbers and UIVariables.Numbers[settingName] ~= nil then
		return UIVariables.Numbers[settingName]
	end
	return defaultValue
end

function Interface.SaveString(settingName, settingValue)
	if not settingName or type(UIVariables) ~= "table" or not UIVariables.Strings then
		return
	end
	if settingValue == nil or settingValue == "" then
		UIVariables.Strings[settingName] = nil
		return
	end
	UIVariables.Strings[settingName] = tostring(settingValue)
end

function Interface.LoadString(settingName, defaultValue)
	if settingName and type(UIVariables) == "table" and UIVariables.Strings and UIVariables.Strings[settingName] ~= nil then
		return UIVariables.Strings[settingName]
	end
	return defaultValue
end

function Interface.SaveWString(settingName, settingValue)
	if not settingName or type(UIVariables) ~= "table" or not UIVariables.WStrings then
		return
	end
	local wstr = Artemis.W(settingValue)
	wstr = Interface.SanitizeWStringForXml(wstr, 40)
	if wstr == L"" then
		UIVariables.WStrings[settingName] = nil
		return
	end
	UIVariables.WStrings[settingName] = wstr
end

function Interface.LoadWString(settingName, defaultValue)
	if settingName and type(UIVariables) == "table" and UIVariables.WStrings and UIVariables.WStrings[settingName] ~= nil then
		return UIVariables.WStrings[settingName]
	end
	return defaultValue
end

function Interface.SaveColor(settingName, colorValue)
	if not settingName or type(colorValue) ~= "table" or type(UIVariables) ~= "table" or not UIVariables.Colors then
		return
	end
	UIVariables.Colors[settingName] = {
		r = tonumber(colorValue.r) or 255,
		g = tonumber(colorValue.g) or 255,
		b = tonumber(colorValue.b) or 255,
		a = tonumber(colorValue.a) or 255,
	}
end

function Interface.LoadColor(settingName, defaultValue)
	if settingName and type(UIVariables) == "table" and UIVariables.Colors and UIVariables.Colors[settingName] ~= nil then
		return UIVariables.Colors[settingName]
	end
	return defaultValue
end

----------------------------------------------------------------
-- 4. Bilingual (JP / EN) Localization Engine (Embedded in UTF8.lua
--    so in-game ReloadUI always loads it without client restart)
----------------------------------------------------------------
Artemis.Locale = Artemis.Locale or {}
local Loc = Artemis.Locale
Loc.SAVE_KEY = "ArtemisLanguageMode"
Loc.CurrentLang = Loc.CurrentLang or nil

Loc.ExactMap = {
	-- SafeCall / Debug Console
	["状態診断"] = "Diagnostics",
	["現在のメモリ・WindowData登録数・プレイヤー座標を出力します"] = "Print current memory, WindowData counts & player coordinates",
	["クリア"] = "Clear",
	["X 閉じる"] = "X Close",
	["▶ 実行"] = "▶ Run",
	["この機能は現在未実装です"] = "This feature is not yet implemented",

	-- ControlBar & Viewport Panel
	["Bar/呪文"] = "Bars/Spell",
	["画面/枠"] = "Viewport",
	["システム監視ガンプを開閉します"] = "Toggle System Monitor Gump",
	["・左クリック: システム監視ガンプの表示 / 非表示"] = "- L-Click: Show / Hide System Monitor Gump",
	["・右クリック: 監視メーターの追加・レイアウト設定メニュー"] = "- R-Click: Add Gauges & Layout Settings Menu",
	["監視メーターの追加・ON/OFF切替メニューを開きます"] = "Open menu to add or toggle monitoring gauges",
	["(FPS / WD / FRAME ms / ACT GATE / CONSOLE 等)"] = "(FPS / WD / FRAME ms / ACT GATE / CONSOLE, etc.)",
	["監視メーターの並び方向を切り替えます [現在: 横並び配置]"] = "Switch monitor layout orientation [Current: Horizontal]",
	["監視メーターの並び方向を切り替えます [現在: 縦並び配置]"] = "Switch monitor layout orientation [Current: Vertical]",
	["・左クリック: 横並び配置 ⇔ 縦並び配置を切替"] = "- L-Click: Toggle Horizontal <-> Vertical Layout",
	["背景パネル枠の表示/非表示を切り替えます [現在: 標準パネル枠あり]"] = "Toggle outer frame visibility [Current: Framed]",
	["背景パネル枠の表示/非表示を切り替えます [現在: 枠なしフローティング]"] = "Toggle outer frame visibility [Current: Frameless]",
	["(枠なしにすると3Dメーター計器のみが画面上に浮かびます)"] = "(When frameless, floats 3D circular gauges directly on screen)",
	["システム監視ガンプを閉じます"] = "Close System Monitor Gump",
	["(上部コントロールバーの『FPS | WD』横アイコンクリックでいつでも再表示できます)"] = "(Click the System Monitor icon next to FPS | WD on the top bar to reopen)",
	["左クリック: システム監視ガンプの画面上の位置固定 (ピン留め) を ON / OFF 切替"] = "L-Click: Toggle screen position lock (pin) for the System Monitor Gump ON / OFF",
	["★ 表示する監視メーターの追加・選択"] = "★ Select & Add Monitoring Gauges",
	["FPS (フレームレート監視: 0〜120)"] = "FPS (Framerate Monitor: 0-120)",
	["WD (WindowData メモリ保持数: 0〜200)"] = "WD (WindowData Memory Load: 0-200)",
	["FRAME ms (1フレーム応答時間: 0〜50ms)"] = "FRAME ms (Frame Time Latency: 0-50ms)",
	["ACT GATE (行動キュー・自動回収待機数: 0〜15)"] = "ACT GATE (ActionGate & Loot Queue: 0-15)",
	["CONSOLE (Luaエラー・システム診断監視)"] = "CONSOLE (Lua Errors & System Health)",
	["配置方向: 縦並び ➔ 横並びにする"] = "Layout: Vertical -> Horizontal",
	["配置方向: 横並び ➔ 縦並びにする"] = "Layout: Horizontal -> Vertical",
	["枠なしフローティング計器モード (3Dメーターのみ表示)"] = "Frameless Floating Gauges Mode (3D Dials Only)",
	["枠なし・背景透明モード (メーターはそのままで背景だけ透明)"] = "Frameless & Clear Background Mode (Keep Meters Crisp, Transparent BG)",
	["・左クリック: メーター本体はそのままで外枠と文字盤背景を透明化 ON / OFF"] = "- L-Click: Toggle Clear Background ON / OFF (Keep Meters 100% Crisp)",
	["・右クリック: 背景の不透明度（自動 / 0%〜100%）を直接選択"] = "- R-Click: Select Background Opacity (Auto / 0%-100%)",
	["システム監視 (FPS)"] = "System Monitor (FPS)",
	["① システム監視ガジェット（FPS / WD）の表示"] = "1. Show System Monitor Gadget (FPS / WD)",
	["② 枠なし・背景透明モード"] = "2. Frameless & Clear Background Mode",
	["③ ガジェット背景の不透明度（透過設定）"] = "3. Gadget Background Opacity (Transparency)",
	["④ ガジェットの表示倍率（拡大・縮小）"] = "4. Gadget Display Scale (50%-110%)",
	["⑤ メーターの並び方向"] = "5. Gauge Layout Orientation",
	["⑥ 位置固定ロック（ピン留め）"] = "6. Position Pin Lock",
	["⑦ 表示する監視メーターの追加・選択"] = "7. Select Active Monitoring Gauges",
	["自動"] = "Auto",
	["横並び"] = "Horizontal",
	["縦並び"] = "Vertical",
	["メーター選択"] = "Select Gauges",
	["[位置ロック] システム監視ガンプの位置を固定 (ピン留め)"] = "[Pos Lock] Pin System Monitor Position",
	["今すぐ手動メモリ掃除 (WindowData GC) を実行"] = "Run Manual Memory Cleanup (WindowData GC) Now",
	["システム監視ガンプを隠す (Close)"] = "Hide System Monitor Gump (Close)",
	["システム監視モニター (FPS / WD)"] = "System Monitor (FPS / WD)",
	["システム監視ガンプを表示"] = "Show System Monitor Gump",
	["FPS・WD(メモリ保持数)等を3Dアナログ＆デジタルメーターでリアルタイム監視します"] = "Monitor FPS, WD (memory count), frame time, and queues with 3D analog & digital gauges",
	["枠なしフローティング計器モード"] = "Frameless Floating Gauges Mode",
	["外枠パネルを隠し、3Dメーター計器のみを画面上に浮かべて表示します"] = "Hide the outer panel frame so only the 3D circular gauges float on screen",
	["メインバックパックを開閉します (Alt+I)"] = "Toggle Main Backpack (Alt+I)",
	["ペーパードールを開閉します (Alt+P)"] = "Toggle Paperdoll (Alt+P)",
	["ホットバー管理・呪文クイックパレット・スキル/マクロ/アクションを開閉します"] = "Open Hotbar Manager, Spell Palette & Skills/Macros/Actions",
	["ウィンドウ枠ロック＆フィールド画面サイズ（ワイド/正方形プリセット）設定を開閉します"] = "Open Window Lock & Game Viewport Size Presets",
	["インゲーム・デバッグコンソール＆Lua実行画面を開閉します"] = "Toggle In-Game Debug Console & Lua Runner",
	["UIを即時リロードします (/reloadui)"] = "Reload UI immediately (/reloadui)",
	["安全にログアウトします（別UIへの切替はUOUILauncherから行ってください）"] = "Log out safely (Use UOUILauncher to switch UI packages)",
	["表示言語を英語 (EN) に切り替えます / Switch to English"] = "Switch UI language to English (EN)",
	["表示言語を日本語 (JP) に切り替えます / Switch to Japanese"] = "Switch UI language to Japanese (JP)",
	["画面ロック・スナップ吸着 ＆ フィールドサイズ設定"] = "Window Lock, Snapping & Game Viewport Size Settings",
	["設定パネルを閉じます"] = "Close Settings Panel",
	["全画面 (Full)"] = "Full Screen",
	["クライアント画面全体にフィールドを表示します (100%)"] = "Render the game field across 100% of the client window",
	["16:9 WQHD特大 (2560x1440時に右320px・下180pxのUI余白)"] = "16:9 WQHD XL (Leaves 320px right & 180px bottom UI dock on 2560x1440)",
	["16:9 FullHD大 (WQHD/4K環境でのFHDフィールド固定に最適)"] = "16:9 FullHD (Ideal fixed 1920x1080 field on WQHD / 4K monitors)",
	["16:9 ワイド大 (1920x1080時に右320px・下180pxのUI余白)"] = "16:9 Wide Large (Leaves 320px right & 180px bottom UI dock on 1920x1080)",
	["16:9 ワイド中 (右480px・下270pxの広いUIドック領域)"] = "16:9 Wide Medium (Leaves spacious 480px right & 270px bottom UI dock)",
	["16:9 ノート・サブモニター定番サイズ"] = "16:9 Standard Laptop / Secondary Monitor Size",
	["16:9 HD定番サイズ (周囲に十分なUI配置スペースを確保)"] = "16:9 HD Standard (Leaves ample UI dock space around the field)",
	["4:3 クラシック定番サイズ"] = "4:3 Classic Standard Viewport Size",
	["正方形・超特大 (WQHD縦100%使用・横に1120pxの広大なUI領域)"] = "Square XXL (Uses 100% of WQHD height with 1120px side UI dock)",
	["正方形・WUXGA/WQHD大 (高解像度モニター向けの大型正方形)"] = "Square XL (Large square viewport for WUXGA / WQHD monitors)",
	["正方形・特大 (フルHD縦100%使用・横に840pxの広大なUI領域)"] = "Square Large (Uses 100% of FullHD height with 840px side UI dock)",
	["正方形・大 (上下に80pxのホットバー余白を残す大型正方形)"] = "Square Mid-Large (Leaves 80px top/bottom margin for hotbars on FullHD)",
	["正方形・準大 (フルHDの横幅ちょうど半分を使う正方形)"] = "Square Half-FHD (Uses exactly half the width of a 1920x1080 screen)",
	["正方形・中 (1600x900縦100% / フルHDでも扱いやすい万能サイズ)"] = "Square Medium (Versatile 900x900 square for 1600x900 or FullHD)",
	["正方形・標準 (東西南北の視認性とUI配置のバランスに優れた定番)"] = "Square Standard (Balanced N/S/E/W sight range and UI dock space)",
	["正方形・小 (多数のバッグやガンプを並べる生産・作業・戦闘向け)"] = "Square Compact (Maximizes UI space for crafting, bags & multi-gump combat)",
	["左上寄せ"] = "Top-Left",
	["フィールドを左上に配置し、右側と下側にUIスペースを作ります"] = "Anchor field to Top-Left, leaving UI space on the right and bottom",
	["左中央"] = "Mid-Left",
	["フィールドを左端・上下中央に配置し、右側にUIスペースを作ります"] = "Anchor field to Mid-Left, leaving UI space on the right",
	["中央寄せ"] = "Center",
	["フィールドを画面中央に配置し、左右均等にUIスペースを作ります"] = "Center the field, leaving equal UI space on both left and right sides",
	["上中央"] = "Top-Center",
	["フィールドを上端・左右中央に配置し、左右と下側にUIスペースを作ります"] = "Anchor field to Top-Center, leaving UI space on left, right, and bottom",
	["右上寄せ"] = "Top-Right",
	["フィールドを右上に配置し、左側と下側にUIスペースを作ります"] = "Anchor field to Top-Right, leaving UI space on the left and bottom",
	["全ガンプ固定: ON"] = "Lock Windows: ON",
	["全ガンプ固定: OFF"] = "Lock Windows: OFF",
	["ONにすると現在の全ガンプ（PD・バッグ・ホットバー・HUD等）の座標を記憶し、誤ドラッグ移動やウィンドウリサイズ時の位置ズレ・座標上書きを完全に防ぎます"] = "When ON, locks all window positions (PD, bags, hotbars, HUD) to prevent accidental dragging or resize shifts",
	["スナップ吸着: ON"] = "Window Snap: ON",
	["スナップ吸着: OFF"] = "Window Snap: OFF",
	["ONにするとPD・バックパック・コンテナ・HUD・ホットバー等をドラッグ移動した際、近くのウィンドウ端へピタッと吸着（スナップ）します"] = "When ON, dragging windows (PD, bags, HUD, hotbars) automatically snaps them to nearby window edges",
	["ガンプ位置復元"] = "Restore Positions",
	["万が一ウィンドウリサイズ等でPDやバッグの位置がズレた場合、記憶されている元の座標へ一括で戻します"] = "Restore all open windows (PD, bags, HUD) to their saved coordinates at once",
	["はみ出し防止: ON"] = "Screen Clamp: ON",
	["はみ出し防止: OFF"] = "Screen Clamp: OFF",
	["ONにするとPD・バックパック・ステータス・上部バー等がクライアント画面の枠外へはみ出ないよう自動で画面内に収めます"] = "When ON, automatically keeps all windows inside the client screen boundaries",
	["上バー余白: ON"] = "Top Margin: ON",
	["上バー余白: OFF"] = "Top Margin: OFF",
	["ONにするとフィールド上端に50pxの余白を作り、上部コントロールバーとフィールドが重ならないようにします"] = "When ON, reserves a 50px margin at the top so the control bar does not overlap the game field",
	["境界枠ガイド: ON"] = "Border Guide: ON",
	["境界枠ガイド: OFF"] = "Border Guide: OFF",
	["フィールド画面と黒いUI余白の境界線（水色ガイドライン）を表示/非表示にします（ON時は境界枠にもガンプが吸着します）"] = "Show or hide the cyan border guide around the game viewport (windows also snap to this guide when ON)",
	["■ フィールド配置位置（余白を作る方向）"] = "■ Game Viewport Position (Margin Direction)",
	["■ 定番・ワイド画面（全画面 / WQHD / FullHD / 16:9 / 4:3）"] = "■ Standard & Widescreen Presets (Full / WQHD / FHD / 16:9 / 4:3)",
	["■ 正方形パターン（1:1 東西南北の視界均等・UI配置用）"] = "■ Square Viewport Presets (1:1 Equal Sight Range & UI Dock)",
	["※PD・バッグ・各パネルをドラッグすると近くの枠へピタッと吸着します"] = "* Dragging Paperdoll, bags, or panels snaps them to nearby edges",

	-- Main Menu (ESC Menu)
	["メインメニュー"] = "Main Menu",
	["メニューを閉じます (Esc / 右クリック)"] = "Close Menu (Esc / Right-Click)",
	["ユーザー設定"] = "User Settings",
	["統合設定メニューを開閉します"] = "Open Unified Settings Menu",
	["マクロ"] = "Macros",
	["マクロ一覧・編集画面を開閉します"] = "Open Macros Window",
	["アクション"] = "Actions",
	["アクション一覧画面を開閉します"] = "Open Actions Window",
	["エージェント"] = "Agents",
	["オーガナイザー・エージェント設定を開きます"] = "Open Organizer & Agents Settings",
	["ウルティマ ストア"] = "Ultima Store",
	["ウルティマ ストアを開きます"] = "Open Ultima Store",
	["ヘルプ"] = "Help",
	["ゲーム内ヘルプメニューを開きます"] = "Open In-Game Help Menu",
	["バグレポート"] = "Bug Report",
	["バグ報告・サポート画面を開きます"] = "Open Bug Report Window",
	["UIリロード"] = "Reload UI",
	["ログアウト"] = "Log Out",
	["キャラクター選択画面へログアウトします"] = "Log out to character selection",
	["スマートログアウト（キャラ変更 / シャード変更 / アカウント切替を選択）"] = "Smart Logout (Choose Character / Shard / Account Switch)",
	["ログアウト先の選択"] = "Select Logout Destination",
	["スマートログアウト（戦闘クールダウン）"] = "Smart Logout (Combat Cooldown)",
	["戻り先の画面を選択してください（PW再入力不要）"] = "Choose destination screen (No password re-entry needed)",
	["キャラクター変更（同シャード）"] = "Switch Character (Same Shard)",
	["同じシャードのキャラクター選択画面へ直接移動します"] = "Return directly to Character Selection on the same shard",
	["シャード変更（別シャードへ）"] = "Switch Shard (Server List)",
	["シャード（サーバー）選択画面へ直接移動します"] = "Return directly to the Shard (Server) Selection screen",
	["アカウント切替（ID選択画面へ）"] = "Switch Account (ID Selection)",
	["アカウントID選択プルダウン画面へ戻ります"] = "Return to the Account ID dropdown selection screen",
	["安全退避クールダウン"] = "Safe Logout Cooldown",
	["自動キャラ変更 予約待機中"] = "Auto Character Switch Armed",
	["0秒になったら自動でキャラ変更（推奨）"] = "Auto-Switch Character at 0s (Recommended)",
	["今すぐシャード変更（別シャードは即入場可）"] = "Switch Shard Now (Other Shards Ready)",
	["今すぐ強制（キャラ変更）"] = "Force Now (Char Select)",
	["今すぐ強制（ID切替）"] = "Force Now (Account ID)",
	["待機予約をキャンセルして閉じる"] = "Cancel Standby & Close",
	["キャンセル"] = "Cancel",
	["ゲーム終了"] = "Exit Game",
	["本当に終了しますか？"] = "Confirm Exit?",
	["クライアントを終了します（誤操作防止のため2回クリックで確定）"] = "Exit client (Click twice to confirm)",

	-- Unified Settings Window (Headers & Categories)
	["クリックで即時反映・保存されます（各項目にカーソルを合わせると詳細説明を表示）"] = "Click to apply & save immediately (Hover over any row for details)",
	["クリックで即時反映・保存（項目ホバーで詳細表示）"] = "Click to apply & save (Hover for details)",
	["サイズ:"] = "Scale:",
	["⑧ ユーザー設定画面の表示サイズ（縮小）"] = "8. User Settings Window Scale",
	["狭い画面やフィールド確認中でも邪魔にならないよう縮小（60〜100%）"] = "Shrink settings menu (60%-100%) to keep field visible",
	["設定画面を閉じます"] = "Close Settings Window",
	["■ Artemis UI 設定"] = "■ Artemis UI Settings",
	["■ UO 本体設定"] = "■ UO Client Settings",
	["設定項目"] = "Settings",
	["ON (有効)"] = "ON (Enabled)",
	["OFF (無効)"] = "OFF (Disabled)",
	["開く"] = "Open",
	["コンテナ / バックパック"] = "Containers & Bags",
	["バックパック / コンテナ"] = "Containers & Bags",
	["コンテナ / バックパック設定（全バッグ共通・即時反映）"] = "Container & Backpack Settings (Applied Immediately)",
	["ペーパードール"] = "Paperdoll",
	["ペーパードール設定（立ち絵サイズ・関連ウィンドウ）"] = "Paperdoll Settings (Avatar Scale & Sub-Windows)",
	["画面・ウィンドウ制御"] = "Screen & Window Lock",
	["画面・ウィンドウ制御（位置ロック・スナップ・フィールド領域）"] = "Screen & Window Control (Lock, Snap & Viewport)",
	["ステータス / ホットバー"] = "Status & Hotbars",
	["ステータス・ホットバー管理（一括ロック・サイズ倍率）"] = "Status HUD & Hotbars (Batch Lock & Scale)",
	["チャット / 自動回収"] = "Chat & Auto-Loot",
	["チャット・ジャーナル・自動回収フィルタ設定"] = "Chat, Journal & Auto-Loot Filter Settings",
	["グラフィック・表示"] = "Graphics & Display",
	["グラフィック・フィールド表示設定（UOクライアント標準設定）"] = "Graphics & Field Display Settings (UO Client)",
	["サウンド・音量"] = "Sound & Volume",
	["サウンド・音量設定（マスター / 効果音 / BGM / 足音）"] = "Sound & Volume Settings (Master / SFX / BGM / Footsteps)",
	["ゲーム操作・安全設定"] = "Gameplay & Safety",
	["ゲーム操作・ターゲット・誤攻撃防止設定"] = "Gameplay, Targeting & Friendly-Fire Prevention",
	["キー割り当て"] = "Keybindings",
	["キーボードショートカット・マウスホイール割り当て"] = "Keyboard Shortcuts & Mouse Wheel Bindings",

	-- Settings Window: Category 1 (ContainerManager registered schema)
	["① 空きマスと使用中マスの明暗差"] = "1. Empty vs. Occupied Slot Contrast",
	["アイテムがあるマスを明るく浮き彫り表示"] = "Highlight occupied item slots with raised contrast",
	["空きマスのトーンを落とし、アイテムが入っているマスをタイル状に浮き上がらせて視認性を高めます。"] = "Dim empty grid slots and raise occupied slots like tiles for clearer visual separation.",
	["② アイテム種別ごとの枠線カラー"] = "2. Category / Rarity Border Colors",
	["金貨・小袋・装備などの種別で枠を色分け"] = "Color-code slot borders by gold, bags, potions & magic gear",
	["金貨・小袋・消耗品・色付きマジック装備などの種別に応じてスロット枠線を自動で色分けします。"] = "Automatically color-code grid slot borders for gold, sub-containers, consumables, and hued magic items.",
	["③ マウスホバー時のスポットライト"] = "3. Mouseover Slot Spotlight",
	["カーソル下のグリッドマスを明るく強調"] = "Brightly spotlight the grid slot under the cursor",
	["マウスカーソルが乗っているグリッドマスを明るくハイライト表示します。"] = "Brightly highlight the grid slot currently under your mouse cursor.",
	["④ 新規入手アイテムの「NEW」強調"] = "4. Highlight Newly Acquired Items",
	["新しく入ったアイテムを緑枠でハイライト"] = "Highlight newly added items with a mint-green border",
	["コンテナを開いている間に新しく入ったアイテムをミントグリーン枠で強調します（マウスホバーで解除）。"] = "Highlight newly added items with a neon mint-green frame while the bag is open (clears on mouseover).",
	["⑤ メインバッグの2段組み分割表示"] = "5. Split Main Backpack (Upper / Lower)",
	["上段を固定し、下段のみをスクロール表示"] = "Pin upper rows and scroll only the lower section",
	["自分のメインバックパックを上段（常時固定エリア）と下段（スクロールエリア）の2段組みに分割します。"] = "Split your main backpack into a permanently pinned upper section and a scrollable lower section.",
	["⑥ 2段組み表示の上段固定行数"] = "6. Pinned Upper Section Rows",
	["スクロールせず常時固定する上段の行数"] = "Number of permanently pinned upper rows (2 to 4 rows)",
	["メインバックパックの2段組み表示時に、上段に常時固定表示する行数（2行 / 3行 / 4行）を切り替えます。"] = "Select how many rows (2, 3, or 4 rows) remain pinned in the upper section when Split Backpack is enabled.",

	-- Settings Window: Category 2 (PaperdollManager registered schema + SettingsMenu actions)
	["① ペーパードール全体の表示倍率"] = "1. Paperdoll Window Scale",
	["ウィンドウ全体の縮小・等倍サイズ設定"] = "Overall display scale of the Paperdoll window (70% to 100%)",
	["ペーパードールウィンドウ全体の表示サイズを 0.70（70%）〜 1.00（100% 標準）の7段階で調整します。"] = "Adjust the overall Paperdoll window scale in 7 steps from 70% to 100% (standard).",
	["② 立ち絵（3Dアバター）の表示倍率"] = "2. Character 3D Avatar Scale",
	["足元基準で中央キャラクターのみサイズ調整"] = "Resize the central character avatar anchored at the feet (0.5 to 1.0)",
	["元の等倍を 1.0 として、足元位置を基準に中央の3Dキャラクター立ち絵を 0.5〜1.0（標準 0.8）でリサイズします。"] = "Resize the central 3D character avatar from 0.5 to 1.0 (default 0.8), anchored at the character's feet.",
	["③ キャラクタープロパティ画面"] = "3. Character Properties Sheet",
	["ステータス・抵抗・戦闘プロパティ一覧"] = "Detailed stats, resistances, hit/defense chance & casting stats",
	["ステータス・5属性抵抗・命中/回避・速度・FC/FCR等の詳細な戦闘プロパティ一覧ウィンドウを開閉します。"] = "Open or close the detailed Character Properties sheet (stats, 5 resistances, HCI/DCI, SSI, FC/FCR, LMC/LRC).",
	["プロパティ開閉"] = "Toggle Stats",
	["④ スキル一覧画面"] = "4. Skills Window",
	["スキルの確認・使用・ロック切替画面"] = "View skills, use active skills, and toggle skill locks",
	["全スキルの現在値/上限値確認・スキル使用・ホットバー登録・上昇/下降/ロック設定ウィンドウを開閉します。"] = "Open or close the Skills window to view real/modified skill values, use active skills, drag to hotbars, or change locks.",
	["スキル一覧開閉"] = "Toggle Skills",

	-- Settings Window: Category 3 (System / Screen & Window Lock)
	["① 全ガンプ位置固定ロック"] = "1. Lock All Window Positions",
	["全ウィンドウの座標を記憶し誤移動を防止"] = "Lock all window coordinates to prevent accidental dragging in combat",
	["ONにすると現在の全ウィンドウ座標を記憶し、戦闘中の誤ドラッグによる位置ズレを防止します。"] = "When ON, memorizes all current window coordinates and prevents accidental dragging during combat.",
	["② ウィンドウ移動時のスナップ吸着"] = "2. Window Edge Snapping",
	["ドラッグ移動時に他ウィンドウの端へ吸着"] = "Snap windows to edges and corners of nearby windows while dragging",
	["ウィンドウをドラッグ移動する際、他のウィンドウの端や角へ自動的にピタッと吸着させます。"] = "Automatically snap windows to the edges and corners of nearby windows while dragging.",
	["③ 画面外はみ出し自動クランプ補正"] = "3. Auto Clamp Windows to Screen",
	["ウィンドウが画面外へ消えるのを自動防止"] = "Automatically keep windows inside the client screen boundaries",
	["クライアント画面サイズ変更時や移動時に、ガンプが画面外へ飛び出さないよう自動で画面内へ引き戻します。"] = "Automatically pull windows back inside the client screen if they go out of bounds during move or resize.",
	["④ フィールド上部のバー余白確保"] = "4. Reserve Top 50px Bar Margin",
	["上端50pxを空けて上部バーとの重なり防止"] = "Leave 50px at top of screen when using reduced viewport presets",
	["縮小フィールド表示時に、画面上端50pxを空けて上部コントロールバーと描画領域が重ならないようにします。"] = "Leave a 50px margin at the top of the screen when using reduced viewport presets so the top bar does not overlap.",
	["⑤ フィールド描画サイズ詳細設定"] = "5. Game Viewport Size Presets",
	["ワイド・正方形プリセットと配置位置の選択"] = "Select 16:9 widescreen or square viewport size and anchor position",
	["16:9 ワイド画面や正方形フィールドサイズ・配置アンカー（左上/中央など）の詳細設定パネルを開きます。"] = "Open the detailed Viewport Panel to choose 16:9 widescreen or 1:1 square field presets and anchor positions.",
	["画面設定を開く"] = "Open Viewport",

	-- Settings Window: Category 4 (Status & Hotbars)
	["① 全ホットバーの一括ロック切替"] = "1. Toggle All Hotbars Lock",
	["全ホットバーのアイコン固定を一括切替"] = "Lock or unlock item/spell slots across all open hotbars at once",
	["現在開いているすべてのホットバーのアイコン固定（誤ドラッグ防止ロック）を一括で切り替えます。"] = "Toggle slot lock across all currently open hotbars at once to prevent accidental icon dragging.",
	["一括ロック切替"] = "Toggle Locks",
	["② 全ホットバーの表示サイズ倍率"] = "2. All Hotbars Display Scale",
	["全ホットバーのサイズ（80〜110%）を統一"] = "Unify the display scale (80% to 110%) of all open hotbars",
	["現在開いているすべてのホットバーの表示サイズ倍率（80% 〜 110%）を一括で揃えます。"] = "Unify the display scale (80% to 110%) across all currently open hotbars at once.",
	["③ ホットバー管理・呪文パレット"] = "3. Hotbar Manager & Spell Palette",
	["バーの追加・2x6配置・全8系統呪文一覧"] = "Create hotbars, 2x6 layouts, and open all 8 spell school palettes",
	["ホットバーの新規追加・削除・2x6塊配置・全8系統の呪文クイックパレット画面を開閉します。"] = "Open the Hotbar Manager & Spell Quick-Palette to add/delete bars, spawn 2x6 blocks, and drag spells from all 8 schools.",
	["パレットを開く"] = "Open Palette",
	["④ カレントターゲットHUDの表示"] = "4. Show Current Target HUD",
	["選択中ターゲットのHPバー・距離を表示"] = "Display the active target's HP gauge and distance at top of screen",
	["現在ターゲット中の対象（モンスター・プレイヤー・死体）のHPバーと距離を画面上部に表示します。"] = "Display the currently targeted mobile's or corpse's HP bar and distance at the top of the screen.",
	["⑤ 引き抜きHPバーの表示サイズ倍率"] = "5. Mobile Healthbar Scale",
	["敵・ペット・味方HPバーの倍率（70〜100%）"] = "Display scale (70% to 100%) for pulled-out mobile healthbars",
	["フィールドから引き抜いたモンスター・ペット・味方のHPバーの表示サイズ倍率（70% 〜 100%）を一括設定します。"] = "Set the display scale (70% to 100%) for all pulled-out enemy, pet, and friendly healthbars.",
	["⑥ HPバーを右クリックで即座に閉じる"] = "6. Right-Click to Close Healthbars",
	["ON: 右クリックで即クローズ / Shift+右でメニュー"] = "ON: Right-click closes bar (Shift+Right-click for menu)",
	["ONにすると引き抜きHPバーを右クリックで即座に閉じます（Shift+右クリックでメニュー表示）。OFFの時は右クリックでメニューを開きます。"] = "When ON, right-clicking a pulled healthbar closes it immediately (use Shift+Right-click for menu). When OFF, right-click opens the menu.",
	["ONの時は右クリックで即座にHPバーを閉じます（Shift+右クリックでメニュー表示）。OFFの時は右クリックでメニューを開きます。"] = "When ON, right-clicking a pulled healthbar closes it immediately (use Shift+Right-click for menu). When OFF, right-click opens the menu.",
	["⑦ 画面外・死亡のHPバーを一括整理"] = "7. Clean Up Out-of-Range / Dead Bars",
	["視界外（グレーアウト）や死亡済みのHPバーを消去"] = "Close all greyed-out or dead mobile healthbars at once",
	["現在視界外に出てグレーアウトしているHPバーや、すでに討伐済みのモンスターのHPバーを一括で閉じます。"] = "Close all pulled healthbars that are currently out of range (greyed-out) or already dead.",
	["一括クローズ"] = "Clean Up Bars",

	-- Settings Window: Category 5..7 (UOGraphics / UOSound / UOGameOptions)
	["① 最大フレームレート（FPS上限）"] = "1. Max Framerate Limit (FPS)",
	["描画フレームレートの上限（30〜200）"] = "Maximum rendering framerate limit (30 to 200 FPS)",
	["クライアントの最大描画フレームレート（30 〜 200 FPS）を設定します。高リフレッシュレート環境にも対応します。"] = "Set the client's maximum rendering framerate (30 to 200 FPS), supporting high-refresh-rate monitors.",
	["② 透過円（壁・屋根の半透明化）"] = "2. Circle of Transparency",
	["自キャラ周囲の壁や屋根を半透明に透過"] = "Make walls and roofs around your character semi-transparent",
	["キャラクター周囲の壁や屋根を半透明にし、建物の裏側に隠れたモンスターやアイテムを見やすくします。"] = "Make walls and roofs around your character semi-transparent so hidden monsters and items are easy to see.",
	["③ 木の葉の表示"] = "3. Display Tree Foliage",
	["OFFで樹木の葉を隠しフィールド視認性向上"] = "Turn OFF to hide tree canopies and improve field visibility",
	["OFFにすると森や樹木の葉を非表示にし、フィールド上のモンスターや通路の視認性を大幅に向上させます。"] = "Turn OFF to hide tree foliage and canopies, greatly improving visibility of monsters and paths in forests.",
	["④ 影の表示"] = "4. Render Shadows",
	["建物・樹木・キャラクターの影描画切替"] = "Toggle shadow rendering for buildings, trees, and mobiles",
	["フィールド上の建物・樹木・キャラクターの影描画の ON / OFF を切り替えます。"] = "Toggle shadow rendering for buildings, trees, and characters on the game field.",
	["⑤ 垂直同期"] = "5. Enable VSync",
	["画面の横ズレ（ティアリング）を抑止"] = "Synchronize frame pacing with monitor refresh to prevent tearing",
	["モニターのリフレッシュレートと描画タイミングを同期させ、画面のチラつきやティアリングを抑えます。"] = "Synchronize frame rendering with your monitor's refresh rate to eliminate screen tearing.",
	["⑥ 家の中の全アイテム表示"] = "6. Display All House Contents",
	["ハウス内の全内装・コンテナ類を描画"] = "Render all interior items and containers inside custom houses",
	["カスタマイズハウス内のすべての内装・装飾品・コンテナ類を省略せず描画します。"] = "Render all interior decorations and containers inside custom houses without culling.",
	["① マスター音量の有効化"] = "1. Enable Master Audio",
	["ゲーム全体のサウンド出力 ON / OFF"] = "Toggle all game audio output ON or OFF",
	["ゲーム全体のサウンド出力（効果音・BGM・足音すべて）の ON / OFF を一括で切り替えます。"] = "Toggle all game audio output (sound effects, music, and footsteps) ON or OFF at once.",
	["② マスター音量レベル"] = "2. Master Volume Level",
	["ゲーム全体の基本音量（0%〜100%）"] = "Overall master volume level (0% to 100%)",
	["ゲーム全体の基本音量レベルを 0% 〜 100% の範囲で調整します。"] = "Adjust the overall master audio volume level from 0% to 100%.",
	["③ 効果音の有効化"] = "3. Enable Sound Effects (SFX)",
	["呪文・打撃・環境音などの効果音切替"] = "Toggle spell, combat, and ambient sound effects",
	["呪文詠唱・武器打撃音・環境音などの効果音（SE）の ON / OFF を切り替えます。"] = "Toggle spellcasting, weapon hit, and ambient sound effects (SFX) ON or OFF.",
	["④ 効果音レベル"] = "4. Sound Effects Volume",
	["効果音の音量バランス（0%〜100%）"] = "Sound effects volume balance (0% to 100%)",
	["効果音（SE）の音量レベルを 0% 〜 100% の範囲で調整します。"] = "Adjust the sound effects (SFX) volume level from 0% to 100%.",
	["⑤ BGMの有効化"] = "5. Enable Music (BGM)",
	["街・フィールド・戦闘BGMの再生切替"] = "Toggle town, field, and combat background music",
	["街・フィールド・戦闘BGM（音楽）の再生 ON / OFF を切り替えます。"] = "Toggle town, field, and combat background music (BGM) ON or OFF.",
	["⑥ BGM音量レベル"] = "6. Music Volume Level",
	["BGMの音量バランス（0%〜100%）"] = "Background music volume balance (0% to 100%)",
	["BGM（音楽）の音量レベルを 0% 〜 100% の範囲で調整します。"] = "Adjust the background music (BGM) volume level from 0% to 100%.",
	["⑦ 足音の再生"] = "7. Play Footstep Sounds",
	["歩行・騎乗移動時の足音効果音切替"] = "Toggle walking and riding footstep sound effects",
	["キャラクターの歩行時や騎乗移動時の足音効果音の ON / OFF を切り替えます。"] = "Toggle footstep sound effects when walking or riding.",
	["① 常時走る"] = "1. Always Run",
	["カーソルが近くても常に走り状態で移動"] = "Always run even when the mouse cursor is close to your character",
	["ONにすると、マウス移動時にカーソルをキャラクターの近くに置いても常に走り状態で移動します。"] = "When ON, your character always runs during mouse movement even when the cursor is close to your character.",
	["② 犯罪行為の確認警告"] = "2. Query Before Criminal Actions",
	["犯罪になる行動の前に警告画面を表示"] = "Show a confirmation prompt before performing criminal actions",
	["青ネームや灰ネームへの犯罪行動になる操作を行う前に、確認ダイアログを表示して誤操作を防ぎます。"] = "Show a confirmation dialog before performing actions that would flag you as a criminal.",
	["③ ペットへの誤攻撃防止"] = "3. Prevent Friendly-Fire on Pets",
	["戦闘中の自ペット・味方ペット誤攻撃抑止"] = "Block accidental double-click attacks on your own or friendly pets",
	["戦闘モード中に自分のペットや味方ペットを誤ってダブルクリック攻撃してしまうのを防ぎます。"] = "Prevent accidentally attacking your own pets or friendly pets via double-click while in War mode.",
	["④ パーティメンバーへの誤攻撃防止"] = "4. Prevent Friendly-Fire on Party",
	["戦闘中のパーティメンバー誤攻撃抑止"] = "Block accidental double-click attacks on party members",
	["戦闘モード中にパーティメンバーを誤ってダブルクリック攻撃してしまうのを防ぎます。"] = "Prevent accidentally attacking party members via double-click while in War mode.",
	["⑤ 味方ギルドへの誤攻撃防止"] = "5. Prevent Friendly-Fire on Guild",
	["戦闘中の自ギルド・同盟メンバー誤攻撃抑止"] = "Block accidental double-click attacks on guild and alliance members",
	["戦闘モード中に自ギルドおよび同盟ギルドメンバーを誤ってダブルクリック攻撃するのを防ぎます。"] = "Prevent accidentally attacking your own guild or alliance members via double-click while in War mode.",
	["⑥ Shift＋ドラッグで個数分割"] = "6. Hold Shift to Unstack Items",
	["個数指定ウィンドウ実装後に有効化"] = "Hold Shift while dragging to split stacks (Not yet implemented)",
	["ONにすると通常ドラッグで全数移動し、Shift＋ドラッグで個数指定ダイアログを開きます（現在未実装）。"] = "When ON, normal drag moves the full stack and Shift+Drag opens the quantity split dialog (Not yet implemented).",
	["⑦ 死体名の自動表示"] = "7. Automatically Show Corpse Names",
	["頭上テキスト機能実装後に有効化"] = "Automatically display corpse names overhead (Not yet implemented)",
	["モンスターやプレイヤーの死体が生成された際、自動的に死体名を頭上に表示します（現在未実装）。"] = "Automatically display corpse names overhead when a monster or player dies (Not yet implemented).",

	-- Hotbar Manager, Spell Palette & Native Hotbar.lua Tooltips/Menus
	["ホットバー管理 ＆ 呪文・技能クイックパレット"] = "Hotbar Manager & Spell / Ability Quick-Palette",
	["■ 各種アクション・スキル・マクロ画面を開く (アイコンをホットバーへドラッグ登録可能)"] = "■ Open Skills, Actions, Macros & Abilities (Drag icons onto any hotbar)",
	["スキル一覧 (Artemis)"] = "Skills List (Artemis)",
	["標準スキル窓 (アイコン)"] = "Standard Skills (Icons)",
	["アクション一覧"] = "Actions Window",
	["マクロ作成・一覧"] = "Macros Window",
	["特技・種族特性"] = "Weapon & Racial Abils",
	["■ ホットバー作成・削除・ロック・一括サイズ制御 (各バー右クリックでも枠数変更・個別削除可能)"] = "■ Create, Delete, Lock & Scale Hotbars (Right-click any bar for slot count & delete)",
	["+ 横12枠"] = "+ 12 Horiz",
	["+ 縦12枠"] = "+ 12 Vert",
	["+ 横6枠"] = "+ 6 Horiz",
	["+ 2x6塊"] = "+ 2x6 Block",
	["+ 3x4塊"] = "+ 3x4 Block",
	["全バー -5%"] = "All Bars -5%",
	["全バー +5%"] = "All Bars +5%",
	["全バー ロック切替"] = "Toggle All Locks",
	["全バー ロック中 (解除)"] = "All Locked (Unlock)",
	["- 末尾バー削除 (1本消す)"] = "- Delete Last Bar",
	["全枠アイコン消去"] = "Clear All Slots",
	["全バー初期化 (1本に戻す)"] = "Reset Bars (Keep 1)",
	["■ 呪文クイックパレット (スペルブックを開かずにホットバーへドラッグ登録 / クリックで即詠唱)"] = "■ Spell Quick-Palette (Drag onto any hotbar without a spellbook, or click to cast)",
	["魔法 1-4"] = "Magery 1-4",
	["魔法 5-8"] = "Magery 5-8",
	["ネクロ"] = "Necromancy",
	["騎士道"] = "Chivalry",
	["武士道"] = "Bushido",
	["忍術"] = "Ninjitsu",
	["織成呪文"] = "Spellweaving",
	["神秘呪文"] = "Mysticism",
	["ドラッグでホットバーへ登録 / クリックで詠唱"] = "Drag to register on hotbar / Click to cast",
	["※呪文名ボタンまたは左アイコンをそのままホットバーの空き枠へドラッグ＆ドロップすると登録できます"] = "* Drag any spell button or icon directly onto an empty hotbar slot to assign it",
	["ロック (取っ手を残して移動・枠変更を固定)"] = "Lock Slots & Position (Keep Handle Visible)",
	["完全ロック (取っ手も隠す)"] = "Full Lock (Hide Handle)",
	["取っ手を左端/上端に戻す"] = "Move Handle to Left / Top Edge",
	["取っ手を右端/下端に移す"] = "Move Handle to Right / Bottom Edge",
	["クリック: ホットバーを展開する (スロットを表示)"] = "Click: Expand Hotbar (Show Slots)",
	["クリック: ホットバーを折りたたむ (取っ手のみに最小化)"] = "Click: Collapse Hotbar (Minimize to Handle)",
	["現在: ロック中 (黄) — 左クリックで解除 / 右クリックで詳細ロック設定"] = "Status: LOCKED (Gold) — Left-click to unlock / Right-click for lock options",
	["現在: ロック解除 (青) — 左クリックで固定ロック / 右クリックで取っ手非表示ロック"] = "Status: UNLOCKED (Blue) — Left-click to lock / Right-click to lock & hide handle",
	["ドラッグ: 枠数 (1〜12枠) と縦横の向きを自由に変更"] = "Drag: Resize slot count (1 to 12) and horizontal/vertical orientation",
	["キー割り当てを解除"] = "Clear Keybinding",
	["100% (標準 44px)"] = "100% (Default 44px)",
	["この倍率を全ホットバーに適用"] = "Apply This Scale to All Hotbars",
	["スロット数・向き変更"] = "Change Slot Count & Orientation",
	["呪文パレット＆バー管理を開く"] = "Open Spell Palette & Hotbar Manager",
	["全ホットバーを初期化 (全消去)"] = "Reset All Hotbars (Keep 1)",

	-- ContainerManager Buttons, Tooltips & Context Menus
	["1段(通常)"] = "1-Tier",
	["100% (標準)"] = "100% (Default)",
	["この倍率を全バッグに適用 (標準に設定)"] = "Apply This Scale to All Bags (Set as Default)",
	["1. SA Grid (モダン枠 + グリッド)"] = "1. SA Grid (Modern Frame + Grid)",
	["2. 2D Free (2Dカバン自由配置)"] = "2. 2D Free (Classic 2D Gump Freeform)",
	["3. List (リスト一覧表示)"] = "3. List (Scrollable Item List)",
	["上段固定: 2行"] = "Pinned Upper: 2 Rows",
	["上段固定: 3行 (標準)"] = "Pinned Upper: 3 Rows (Default)",
	["上段固定: 4行"] = "Pinned Upper: 4 Rows",
	["[Lock] カバンアート保護ロック切替"] = "[Lock] Toggle 2D Bag Art Protection Lock",
	["[位置ロック] ガンプ位置を固定"] = "[Pos Lock] Pin Container Window Position",
	["[サイズロック] バッグの枠サイズを固定"] = "[Size Lock] Lock Container Window Size",
	["[表示ロック] カバンアート保護ロック"] = "[Bag Lock] 2D Bag Art Protection Lock",
	["[既定] このモードを通常袋の標準にする"] = "[Default] Set This Mode as Default for Bags",
	["バッグを閉じる (Close)"] = "Close Container",
	["2段組み表示: ON -> OFF (通常1段)にする"] = "Split Backpack: Turn OFF (Single Grid)",
	["2段組み表示: OFF -> ON (2段組み)にする"] = "Split Backpack: Turn ON (Upper + Lower)",
	["上段の固定行数: 2行"] = "Pinned Upper Rows: 2 Rows",
	["上段の固定行数: 3行 (標準)"] = "Pinned Upper Rows: 3 Rows (Default)",
	["上段の固定行数: 4行"] = "Pinned Upper Rows: 4 Rows",
	["下段を一番下 (末尾) へ移動"] = "Jump Lower Grid to Bottom",
	["下段を一番上 (先頭) へ移動"] = "Jump Lower Grid to Top",
	["左クリック: 2段組み表示 ON / OFF 切替"] = "Left-click: Toggle Split Backpack ON / OFF",
	["右クリック: 上段の固定行数変更 (2行 / 3行 / 4行)・下段の先頭/末尾ジャンプ"] = "Right-click: Change pinned upper rows (2/3/4) or jump lower grid to top/bottom",
	["左クリック: 3モード順送り切替 (SA Grid -> 2D Free -> List)"] = "Left-click: Cycle view modes (SA Grid -> 2D Free -> List)",
	["右クリック: モード直接選択メニュー (袋単位で記憶・Cepaと共有)"] = "Right-click: Select view mode & scale (Saved per bag & shared with Cepa)",
	["[LOCKED] カバンアート座標保護: 有効"] = "[LOCKED] 2D Bag Art Coordinate Protection: ON",
	["[Lock:OFF] カバンアート座標保護: 無効"] = "[Lock:OFF] 2D Bag Art Coordinate Protection: OFF",
	["バックパック表示・中身ロック [保護中 (LOCK)]"] = "Backpack Display & Contents Lock [Protected (LOCK)]",
	["バックパック表示・中身ロック [解除中 (FREE)]"] = "Backpack Display & Contents Lock [Unlocked (FREE)]",
	["左クリック: 表示モードと中身の保護ロックを ON / OFF 切替"] = "L-Click: Toggle display mode & contents protection lock ON / OFF",
	["ONにすると『2D Freeform』に固定され、誤ドラッグやGrid移動によるカバンアート崩壊を防止します。"] = "When ON, locks the bag in 2D Freeform mode and prevents accidental drags from disturbing 2D bag art.",
	["バックパックのサイズ固定 [固定中 (LOCK)]"] = "Backpack Size Lock [Locked (LOCK)]",
	["バックパックのサイズ固定 [変更可 (FREE)]"] = "Backpack Size Lock [Resizable (FREE)]",
	["左クリック: バックパックのウィンドウサイズ (列数×行数) 固定を ON / OFF 切替"] = "L-Click: Toggle container window size (columns x rows) lock ON / OFF",
	["ONにすると右下のリサイズグリップが非表示になり、誤操作による枠サイズ変更を防ぎます。"] = "When ON, hides the bottom-right resize grip and prevents accidental window resizing.",
	["ガンプの位置固定 [ピン留め中 (LOCK)]"] = "Gump Position Lock [Pinned (LOCK)]",
	["ガンプの位置固定 [移動可 (FREE)]"] = "Gump Position Lock [Movable (FREE)]",
	["左クリック: このコンテナの画面上の位置固定 (ピン留め) を ON / OFF 切替"] = "L-Click: Toggle screen position lock (pin) for this container ON / OFF",
	["ONにすると誤ドラッグによるウィンドウ移動を防ぎます。"] = "When ON, pins this container in place and prevents accidental window dragging.",
	["クリックでON/OFF切替。"] = "Click to toggle ON / OFF.",
	["ONにすると『2D Freeform』に固定され、誤ドラッグやGrid移動による"] = "When ON, locks the bag in 2D Freeform mode and prevents accidental drags",
	["1ドット単位のカバンアート座標 (X, Y) 崩壊を100%防止します。"] = "from disturbing pixel-arranged 2D bag art coordinates (X, Y).",
	["[Loot] ActionGate 一括回収 (Loot All)"] = "[Loot] ActionGate Auto-Loot All Items",
	["コンテナ内の全アイテムを ActionGate キューに登録し、"] = "Queues all items in this container into ActionGate and safely loots them",
	["0.65秒間隔で安全・確実にバックパックへ回収します。"] = "into your main backpack at 0.65s intervals.",
	["ウィンドウサイズ変更 (Resize)"] = "Resize Container Window",
	["ドラッグしてグリッドの列数・行数、またはリストの横幅・高さを自由に変更できます。"] = "Drag to resize the number of grid columns/rows or list width/height.",
	["サイズはこのコンテナごとに自動保存されます。"] = "Dimensions are saved automatically per container.",

	-- PaperdollManager Buttons, Tooltips, Slots & Sub-Windows
	["スキル"] = "Skills",
	["プロパティ"] = "Stats",
	["称号"] = "Titles",
	["保険"] = "Insured",
	["ブレス"] = "Blessed",
	["スキル一覧を開閉"] = "Toggle Skills Window",
	["キャラクタープロパティを開閉"] = "Toggle Character Properties",
	["称号メニューを開く"] = "Open Titles Menu",
	["ペーパードールを閉じる (Close)"] = "Close Paperdoll",
	["バックパック (Backpack)"] = "Backpack",
	["クリックでバックパックを開閉します。アイテムをドラッグしてこのボタン上で離すとバッグへ収納します。"] = "Click to toggle your main backpack. Drop an item onto this button to place it in your backpack.",
	["スキル一覧 (Skills)"] = "Skills Window",
	["キャラクターのスキル一覧・上昇/下降/ロック設定・能動スキル使用ウィンドウを開閉します。"] = "Open or close the Skills window to view values, toggle locks, and use active skills.",
	["キャラクタープロパティ (Status / Properties)"] = "Character Properties (Status & Combat Stats)",
	["ステータス・5属性抵抗・命中/回避・速度・FC/FCR・マナコスト等の全戦闘プロパティ一覧を開閉します。"] = "Open or close the full combat properties sheet (Stats, Resists, HCI/DCI, SSI, FC/FCR, LMC/LRC).",
	["称号メニュー (Titles Menu)"] = "Titles Menu",
	["プレイヤーの頭上称号・ペーパードール称号・特技マスター称号等の選択メニューを開きます。"] = "Open the server Titles Menu to select your Overhead, Paperdoll, Mastery, Guild, or Reward titles.",
	["左クリック: 立ち絵サイズを 0.5 〜 1.0 (0.1刻み) で順送り切替"] = "Left-click: Cycle 3D avatar scale from 0.5 to 1.0 (step 0.1)",
	["右クリック: ★ PD表示倍率 (70%〜100%) および立ち絵サイズ選択メニューを開く"] = "Right-click: Open Paperdoll window scale (70%-100%) & avatar scale menu",
	["キャラクター特性・武器特技 (Abilities)"] = "Weapon & Racial Abilities",
	["装備中の武器のプライマリ／セカンダリ特技および種族特性パネルを開閉します。"] = "Open or close the equipped weapon's Primary/Secondary abilities and Racial abilities panel.",
	["キャラクタープロフィール (Profile)"] = "Character Profile",
	["キャラクターのプロフィール画面を開閉します。"] = "Open or close the character profile window.",
	["キャラクタープロパティ (Character Properties)"] = "Character Properties",
	["基本ステータス・能力値"] = "Core Attributes & Vitals",
	["5属性抵抗 (現在値 / 上限)"] = "Elemental Resistances (Cur / Cap)",
	["所持重量・ペット枠"] = "Weight & Followers",
	["近接・防御・自動回復"] = "Combat, Defense & Regen",
	["近接戦闘・防御補正"] = "Melee Combat & Defense",
	["自動回復 (現在値 / 上限)"] = "Regeneration (Cur / Cap)",
	["魔法詠唱・コスト軽減"] = "Spellcasting & Cost Reduction",
	["幸運・所持金・奉納点"] = "Luck, Gold & Tithing",
	["STR (筋力)"] = "Strength (STR)",
	["  └ 装備補正 (STR+)"] = "  └ Equip Bonus (STR+)",
	["DEX (敏捷)"] = "Dexterity (DEX)",
	["  └ 装備補正 (DEX+)"] = "  └ Equip Bonus (DEX+)",
	["INT (知力)"] = "Intelligence (INT)",
	["  └ 装備補正 (INT+)"] = "  └ Equip Bonus (INT+)",
	["HP (ヒットポイント)"] = "Hit Points (HP)",
	["  └ HP上限増加 (HPI)"] = "  └ HP Increase (HPI)",
	["スタミナ (Stamina)"] = "Stamina",
	["  └ スタミナ増加"] = "  └ Stamina Increase",
	["マナ (Mana)"] = "Mana",
	["  └ マナ増加"] = "  └ Mana Increase",
	["ステータス合計"] = "Total Stats / Cap",
	["ステータス上限"] = "Stat Cap",
	["物理抵抗 (Phys)"] = "Physical Resist",
	["炎抵抗 (Fire)"] = "Fire Resist",
	["冷気抵抗 (Cold)"] = "Cold Resist",
	["毒抵抗 (Poison)"] = "Poison Resist",
	["エネ抵抗 (Energy)"] = "Energy Resist",
	["回避率 (DCI)"] = "Defense Chance (DCI)",
	["物理反射 (RPD)"] = "Reflect Physical",
	["HP / STAM / MR回復"] = "HP / Stam / Mana Regen",
	["HP/STAM/マナ回復"] = "HP / Stam / Mana Regen",
	["HP回復 (HP Regen)"] = "HP Regeneration",
	["スタミナ回復 (Stam)"] = "Stamina Regeneration",
	["マナ回復 (Mana Regen)"] = "Mana Regeneration",
	["重量 (Weight)"] = "Weight",
	["ペット枠 (Follow)"] = "Followers",
	["武器ダメージ"] = "Weapon Damage",
	["命中率 (HCI)"] = "Hit Chance (HCI)",
	["速度増加 (SSI)"] = "Swing Speed (SSI)",
	["ダメージ増加 (DI)"] = "Damage Increase (DI)",
	["ファストキャスト(FC)"] = "Faster Casting (FC)",
	["キャスト回復 (FCR)"] = "Cast Recovery (FCR)",
	["魔法ダメージ (SDI)"] = "Spell Damage (SDI)",
	["マナコスト (LMC)"] = "Lower Mana Cost",
	["秘薬コスト (LRC)"] = "Lower Reagent Cost",
	["POT強化 (EP)"] = "Enhance Potions",
	["幸運 (Luck)"] = "Luck",
	["所持金 (Gold)"] = "Gold",
	["奉納点 (Tithing)"] = "Tithing Points",
	["武器特技・種族特性 (Abilities)"] = "Weapon & Racial Abilities",
	["プライマリ特技 (Primary)"] = "Primary Weapon Ability",
	["セカンダリ特技 (Secondary)"] = "Secondary Weapon Ability",
	["種族特性 (Racial Abilities)"] = "Racial Abilities",
	["習得済のみ"] = "Trained Only",
	["全スキル"] = "All Skills",
	["実質値(Mod)"] = "Modified",
	["基本値(Real)"] = "Real Base",
	["< 前へ"] = "< Prev",
	["次へ >"] = "Next >",
	["クリックでスキル使用 / ドラッグでホットバーへ登録"] = "Click to use skill / Drag to assign to hotbar",
	["プロフィール情報を取得中..."] = "Loading character profile...",
	["(プロフィール未設定)"] = "(No profile text set)",

	-- PlayerHUD & CombatHUD Context Menus & Tooltips
	["ネーム色フレーム連動範囲"] = "Notoriety Frame Color Mode",
	["外枠＋HP枠をネーム色にする"] = "Tint Outer + HP Frame by Notoriety",
	["HP枠のみネーム色（外枠は金）"] = "Tint HP Frame Only (Gold Outer)",
	["自分のコンパクトHPバーを引き抜く"] = "Pull Out Self Compact HP Bar",
	["ペーパードールを開く (PD)"] = "Open Paperdoll (PD)",
	["バックパックを開く (Bag)"] = "Open Backpack (Bag)",
	["キャラクターシート (詳細ステータス)"] = "Character Sheet (Detailed Stats)",
	["クリックで戦闘モード (War / Peace) を切り替えます"] = "Click to toggle War / Peace mode",
	["ターゲット表示を閉じます"] = "Clear and close Target HUD",
	["対象サーバーメニューを開く"] = "Open Server Context Menu",
	["NPC / 対象のメニューを開く"] = "Open Target / NPC Context Menu",
	["右クリックで即座に閉じる"] = "Right-Click to Close Immediately",
	["画面外・死亡のHPバーを一括整理"] = "Clean Up Out-of-Range / Dead Bars",
	["すべての引き抜きHPバーを閉じる"] = "Close All Mobile Healthbars",
	["このHPバーを閉じる"] = "Close This Healthbar",
	["ターゲット対象メニューを開く"] = "Open Target Context Menu",
	["ターゲットのメニューを開く"] = "Open Target Context Menu",
	["ターゲットHPバーを引き抜く"] = "Pull Out Target Healthbar",
	["ターゲットのHPバーを引き抜く"] = "Pull Out Target Healthbar",
	["ターゲットHUDを隠す"] = "Hide Target HUD",
	["クリックで回復呪文 (Greater Heal / Close Wounds) を詠唱"] = "Click to cast Greater Heal / Close Wounds",
	["クリックで解毒呪文 (Arch Cure / Cleanse by Fire) を詠唱"] = "Click to cast Arch Cure / Cleanse by Fire",

	-- Buff / Debuff Bar Menus
	["バフの伸びる向き (回転)"] = "Buff Bar Direction (Rotate)",
	["デバフの伸びる向き (回転)"] = "Debuff Bar Direction (Rotate)",
	["バフ枠の向き (上下左右に回転)"] = "Buff Bar Direction (Rotate)",
	["デバフ枠の向き (上下左右に回転)"] = "Debuff Bar Direction (Rotate)",
	["左方向へ伸ばす (横)"] = "Expand Left (Horizontal)",
	["右方向へ伸ばす (横)"] = "Expand Right (Horizontal)",
	["上方向へ伸ばす (縦)"] = "Expand Up (Vertical)",
	["下方向へ伸ばす (縦)"] = "Expand Down (Vertical)",
	["左方向へ伸ばす (←)"] = "Expand Left (←)",
	["上方向へ伸ばす (↑)"] = "Expand Up (↑)",
	["右方向へ伸ばす (→)"] = "Expand Right (→)",
	["下方向へ伸ばす (↓)"] = "Expand Down (↓)",
	["位置をロックする"] = "Lock Position",

	-- Runebook / Runic Atlas
	["トランメル"] = "Trammel",
	["フェルッカ"] = "Felucca",
	["マラス"] = "Malas",
	["徳之諸島"] = "Tokuno",
	["テルマー"] = "Ter Mur",
	["書名変更"] = "Rename",
	["ルニックアトラスの名前を変更します。"] = "Rename this Runic Atlas.",
	["ルーンブックの名前を変更します。"] = "Rename this Runebook.",
	["◀ 前頁"] = "◀ Prev",
	["前の見開きページ（前の16ルーン）へ戻ります。"] = "Turn to the previous spread (previous 16 runes).",
	["次頁 ▶"] = "Next ▶",
	["次の見開きページ（次の16ルーン）へ進みます。"] = "Turn to the next spread (next 16 runes).",
	["閉じます（本の上で右クリックでも閉じられます）。"] = "Close book (You can also right-click anywhere on the book to close).",
	["デフォルトに設定"] = "Set Default",
	["選択中のルーンをデフォルト指定にします。"] = "Set the currently selected rune as the default destination.",
	["ルーン名変更"] = "Rename Rune",
	["選択中のルーンの名前を変更します。"] = "Rename the currently selected rune.",
	["▲ 上へ移動"] = "▲ Move Up",
	["選択中のルーンを1つ上へ移動します。"] = "Move the selected rune up one slot.",
	["▼ 下へ移動"] = "▼ Move Down",
	["選択中のルーンを1つ下へ移動します。"] = "Move the selected rune down one slot.",
	["ルーンを取る"] = "Drop Rune",
	["選択中のルーンを本から取り出します。"] = "Remove the selected rune from the book.",
	["Recall (詠唱)"] = "Recall (Spell)",
	["魔法詠唱で選択中のルーンへリコールします。"] = "Cast the Recall spell to travel to the selected rune.",
	["Recall (チャージ)"] = "Recall (Charge)",
	["チャージを消費して選択中のルーンへリコールします。"] = "Expend a book charge to Recall to the selected rune.",
	["選択中のルーンへムーンゲートを開きます（Magery 66.0以上）。"] = "Cast Gate Travel to open a moongate to the selected rune (Magery 66.0+).",
	["騎士道のSacred Journeyで選択中のルーンへ移動します（Chivalry 15.0以上）。"] = "Cast Sacred Journey to travel to the selected rune (Chivalry 15.0+).",
	["選択中: ---"] = "Selected: ---",
	["選択中: デフォルト (宛先クリックで選択)"] = "Selected: Default (Click a rune row to select)",
	["選択中: (宛先行をクリックしてください)"] = "Selected: (Click a destination row)",

	-- Criminal Dialog
	["警告：犯罪行為の確認"] = "Warning: Criminal Action",
	["この行動をとると犯罪者（灰色）フラグが付く可能性があります。実行しますか？"] = "This may flag you as a Criminal (Grey). Proceed?",
	["実行する (OK)"] = "Proceed (OK)",
	["キャンセル"] = "Cancel",

	-- ChatWindow Header Tooltips & Menus
	["左クリック: タブ切替 / 右クリック: チャットメニュー"] = "L-Click: Switch Tab / R-Click: Chat Menu",
	["新規タブを追加 (+)"] = "Add New Tab (+)",
	["左クリックで新しいカスタムログタブを追加します（最大6タブ）。"] = "L-Click to add a new custom log tab (up to 6 tabs).",
	["左クリックで [HH:MM:SS] 時刻表示の ON / OFF を切り替えます。"] = "L-Click to toggle [HH:MM:SS] timestamps ON / OFF.",
	["左クリック: フォント選択ウィンドウを開く/閉じる"] = "L-Click: Open/Close Font Selector",
	["右クリック: 文字サイズ(10pt -> 11pt -> 13pt -> 15pt -> 18pt)を即時切替"] = "R-Click: Cycle Font Size (10pt -> 11pt -> 13pt -> 15pt -> 18pt)",
	["左クリック: 透過度プリセット切替 (72% / 50% / 25% / 0% / 92%)"] = "L-Click: Cycle Opacity Presets (72% / 50% / 25% / 0% / 92%)",
	["右クリック: 詳細スライダー設定を開く"] = "R-Click: Open Detailed Opacity Slider",
	["チャンネル設定 (フィルター / 文字色)"] = "Channel Settings (Filters / Text Colors)",
	["左クリック: 表示チャンネル(フィルター)設定を開く"] = "L-Click: Open Channel Filter Settings",
	["右クリック: チャンネル文字色(ギルド・同盟・発言等)設定を開く"] = "R-Click: Open Channel Text Color Settings",
	["ウィンドウを結合"] = "Merge Windows",
	["分離しているタブをメインのチャットウィンドウへ統合します。"] = "Merge detached tabs back into the main chat window.",
	["タブを別ウィンドウに分離"] = "Detach Tab to Separate Window",
	["現在選択中のタブ（ログ等）を独立した2つ目のウィンドウに分離して同時表示します。"] = "Detach the active tab into a second independent window.",
	["ウィンドウロック [固定中 (LOCK)]"] = "Window Lock [Locked (LOCK)]",
	["ウィンドウロック [移動・リサイズ可 (FREE)]"] = "Window Lock [Movable & Resizable (FREE)]",
	["左クリックでウィンドウの移動・リサイズロックを切り替えます。"] = "L-Click to lock or unlock window movement and resizing.",
	["チャットの位置固定 [ピン留め中 (LOCK)]"] = "Chat Position Lock [Pinned (LOCK)]",
	["チャットの位置固定 [移動可 (FREE)]"] = "Chat Position Lock [Movable (FREE)]",
	["左クリック: チャットウィンドウの位置固定 (ピン留め) を切り替えます"] = "L-Click: Toggle chat window position lock (pin) ON / OFF",
	["チャットのサイズ固定 [固定中 (LOCK)]"] = "Chat Size Lock [Locked (LOCK)]",
	["チャットのサイズ固定 [変更可 (FREE)]"] = "Chat Size Lock [Resizable (FREE)]",
	["左クリック: チャットウィンドウのサイズ変更ロックを切り替えます"] = "L-Click: Toggle chat window size lock ON / OFF",
	["チャットの位置固定 (ピン留め): ON (LOCK)"] = "Chat Position Lock (Pin): ON (LOCK)",
	["チャットの位置固定 (ピン留め): OFF (FREE)"] = "Chat Position Lock (Pin): OFF (FREE)",
	["チャットのサイズ固定: ON (LOCK)"] = "Chat Size Lock: ON (LOCK)",
	["チャットのサイズ固定: OFF (FREE)"] = "Chat Size Lock: OFF (FREE)",
	["チャットウィンドウ位置固定 (ピン留め)"] = "Lock Chat Window Position (Pin)",
	["誤ドラッグによるチャットウィンドウの移動を防止します"] = "Prevent accidental dragging of the chat window",
	["チャットウィンドウサイズ固定"] = "Lock Chat Window Size",
	["右下のリサイズグリップを非表示にし、誤操作によるサイズ変更を防止します"] = "Hide the bottom-right resize grip and prevent accidental resizing",
	["ウィンドウサイズ変更 (↘)"] = "Resize Window (↘)",
	["ドラッグして右・下方向へウィンドウを広げます。文字の折り返しも自動で追従します。"] = "Drag to resize the window right/down. Text word-wrapping updates automatically.",
	["発言チャンネル切替"] = "Switch Chat Channel",
	["左クリック: 発言チャンネル一覧メニュー"] = "L-Click: Channel List Menu",
	["右クリック: 発言チャンネルを順番に切替 (Say/Party/Guild/Alliance/Chat)"] = "R-Click: Cycle Channel (Say/Party/Guild/Alliance/Chat)",
	["システム"] = "System",
	["ログ"] = "Journal",
	["ハイド維持AFK (自動切断防止)"] = "Hide-Safe AFK (Anti-Disconnect)",
	["・左クリック: AFK ON/OFF 切替 (開始時ハイド対応)"] = "- Left-click: Toggle AFK ON/OFF (Auto-Hide on start)",
	["・ドラッグ: ホットバーへAFK行動を登録"] = "- Drag: Assign AFK action to any hotbar slot",
	["・右クリック: AFK詳細設定メニューを開く"] = "- Right-click: Open AFK configuration menu",
	["★ AFK行動 (ドラッグ登録)"] = "★ AFK Action (Drag to Bar)",
	["★ AFK稼働中 (ドラッグ登録)"] = "★ AFK Active (Drag to Bar)",
	["・ホットバーへドラッグ＆ドロップすると登録できます"] = "- Drag & drop onto any hotbar slot to assign",
	["・左クリックで今すぐ ON/OFF 切替 / 右クリックでAFK詳細設定"] = "- Left-click: Toggle ON/OFF / Right-click: AFK Settings",
	["AFKモードを解除する (現在: ON)"] = "Disable AFK Mode (Current: ON)",
	["AFKモードを開始する (現在: OFF)"] = "Enable AFK Mode (Current: OFF)",
	["今すぐ Keep-Alive を手動送信 (通信テスト)"] = "Send Keep-Alive Packet Now (Test Ping)",
	["開始時にハイド (Hiding) を自動実行"] = "Auto-Execute Hiding Skill on AFK Start",
	["頭上にAFK経過時間を表示 (自分のみ・ハイド解除なし)"] = "Show Local Overhead AFK Timer (Client-Only)",
	["チャットに通信維持 (Keep-Alive) 確認ログを表示"] = "Show Keep-Alive Packet Log in System Chat",
	["画面上部にAFK稼働バナーを表示"] = "Show Top AFK Status Banner While Active",
	["60秒 (1分間隔)"] = "60s (Every 1 min)",
	["120秒 (2分間隔)"] = "120s (Every 2 min)",
	["180秒 (3分間隔・推奨)"] = "180s (Every 3 min - Recommended)",
	["240秒 (4分間隔)"] = "240s (Every 4 min)",
	["1枠AFKボタンを画面上に新規作成"] = "Spawn 1-Slot Floating AFK Button",
	["通信"] = "Ping",
	["AFK解除"] = "Stop AFK",
	["今すぐ無音Keep-Aliveパケット(0xB8)を手動送信します（ハイドは解除されません）"] = "Send a silent Keep-Alive packet (0xB8) immediately without breaking Hiding.",
	["クリックでAFKモードを解除します（右クリックでAFK詳細設定）"] = "Click to stop AFK mode (Right-click for AFK settings).",
	["位置ロック: ON (固定中)\nクリックでターゲットガンプの移動ロックを解除します。"] = "Position Lock: ON (Pinned)\nClick to unlock target gump movement.",
	["位置ロック: OFF (移動可能)\nクリックでターゲットガンプの現在位置をピン留め固定します。"] = "Position Lock: OFF (Movable)\nClick to pin and lock target gump position.",
	["外枠＋内リング＋HP枠をネーム色にする"] = "Tint Outer Frame + Inner Ring + HP Frame by Notoriety",
	["内リング＋HP枠のみネーム色 (外枠は金)"] = "Tint Inner Ring + HP Frame Only (Gold Outer Frame)",
	["NPC/ペット操作アイコンを上部に表示"] = "Show NPC / Pet Action Icons Above Target",
	["ターゲットガンプの位置をロック"] = "Lock Target Gump Position",
	["ターゲット上部にNPC/ペット操作ボタンを表示する"] = "Show NPC / Pet Action Buttons Above Target Gump",
	["銀行員・ペット・テイム可能生物・パーティ対象をターゲットした際、ターゲットガンプ上部にワンクリック操作アイコンを表示します。"] = "Display 1-click quick action icons above the target gump when targeting Bankers, Pets, Tamables, or Party members.",
	["現在ターゲット中の対象（モンスター・プレイヤー・死体・オブジェクト）のキャラクター肖像・HPバー・距離を画面上部に表示します。"] = "Display the current target's character portrait, 3D HP bar, and distance at the top of the screen.",

	-- Overhead Sub-Tabs & Per-Target Controls
	["自分"] = "Self",
	["他プレイヤー"] = "Other Players",
	["モンスター・NPC"] = "Monsters / NPCs",
	["共通・ハンドル"] = "Common / Handles",
	["対象別（自分 / 他プレイヤー / モンスター・NPC）の頭上表示・ゲージ・ハンドル設定"] = "Per-Target Overhead Text, Status Gauges, Cast Bars & Object Handles",
	["詠唱のみ"] = "Words Only",
	["呪文名併記"] = "+Spell Name",
	["HPのみ"] = "HP Only",
	["① 頭上チャットの表示（自分）"] = "1. Overhead Chat (Self)",
	["② 呪文詠唱の頭上表示（自分）"] = "2. Overhead Spell Chants (Self)",
	["③ 自分の名前を頭上表示"] = "3. Show Self Name",
	["④ 名前の上下位置（全対象共通）"] = "4. Name Vertical Position (Shared)",
	["⑤ 名前の文字サイズ（全対象共通）"] = "5. Name Font Size (Shared)",
	["⑥ ステータスバー（HP / マナ / スタミナ）"] = "6. Status Bars (HP / Mana / Stam)",
	["⑦ ステータスバーの上下位置（自分）"] = "7. Status Bar Vertical Position (Self)",
	["⑧ 頭上「詠唱中ゲージ」の表示（自分）"] = "8. Overhead Cast Progress Bar (Self)",
	["① 頭上チャットの表示（他プレイヤー）"] = "1. Overhead Chat (Other Players)",
	["② 呪文詠唱の頭上表示（他プレイヤー）"] = "2. Overhead Spell Chants (Other Players)",
	["③ プレイヤー名の自動表示"] = "3. Auto-Show Player Names",
	["③ 他プレイヤー名の頭上表示"] = "3. Show Other Player Names",
	["⑥ ステータスバー（HPのみ）"] = "6. Status Bar (HP Only)",
	["⑦ ステータスバーの上下位置（他プレイヤー）"] = "7. Status Bar Vertical Position (Players)",
	["⑧ 頭上「詠唱中ゲージ」の表示（他プレイヤー）"] = "8. Overhead Cast Progress Bar (Players)",
	["① 頭上チャットの表示（モンスター・NPC）"] = "1. Overhead Chat (Monsters / NPCs)",
	["② 呪文詠唱の頭上表示（モンスター・NPC）"] = "2. Overhead Spell Chants (Monsters / NPCs)",
	["③ モンスター・NPC名の自動表示"] = "3. Auto-Show Monster / NPC Names",
	["⑦ 死体名の自動表示"] = "7. Auto-Show Corpse Names",
	["◀ 足元"] = "◀ Feet",
	["頭の上 ▶"] = "Above Head ▶",
	["標準"] = "Reset",
	["頭上 (0)"] = "Head (0)",
	["足元（-100）〜頭の上（+40）の範囲で高さを調整"] = "Adjust vertical offset from Feet (-100) to Above Head (+40)",
	["足元（-100）〜頭の上（+40）で高さを共通調整"] = "Adjust Name height from Feet (-100) to Above Head (+40) for all targets",
	["名前のフォントサイズ倍率（全対象共通）"] = "Character Name font size scale (80% - 130%) shared across all targets",
	["パワーワード表示と [呪文名] の併記切替"] = "Toggle powerwords and [Spell Name] annotation",
	["① 頭上チャットの表示時間"] = "1. Overhead Chat Duration",
	["② 呪文詠唱の頭上表示時間"] = "2. Overhead Spell Chant Duration",
	["③ 呪文詠唱の表示秒数（スライダー）"] = "3. Spell Chant Seconds (Slider)",
	["④ 与ダメ・被ダメ数字の表示"] = "4. Floating Damage Numbers",
	["⑤ 毒スリップエモートの非表示"] = "5. Hide Poison Tick Emotes",
	["⑥ 頭上文字・ゲージの表示倍率"] = "6. Overhead Text & Bar Scale",
	["⑦ Ctrl+Shift ハンドル対象"] = "7. Ctrl+Shift Handle Filter",
	["⑧ Ctrl+Shift ハンドルの倍率"] = "8. Ctrl+Shift Handle Scale",
	["詠唱バー連動"] = "Cast Bar Sync",
	["スライダー"] = "Slider",
	["発言と共通"] = "Same as Chat",
	["◀ 0.20秒"] = "◀ 0.20s",
	["4.00秒 ▶"] = "4.00s ▶",
	["通常発言・エモートの吹き出しが消えるまでの秒数"] = "Seconds before regular chat and emotes fade out",
	["詠唱バー連動 / スライダー秒数指定 / 発言と共通 から選択"] = "Choose Cast Bar Sync, Slider (0.20-4.00s), or Same as Chat",
	["0.20秒 〜 4.00秒（操作すると『スライダー』選択へ自動切替）"] = "0.20s to 4.00s (Moving slider switches mode to Slider)",
	["★ 遊"] = "★Fun",
	["★遊●"] = "★Fun●",
	["エンタメ / 遊び"] = "Fun & Adventure",
	["★ ARTEMIS エンタメ＆冒険ハブ"] = "★ ARTEMIS Entertainment & Adventure Hub",
	["◆ リザルト"] = "◆ Summary",
	["◆ 図鑑/鑑定"] = "◆ Bestiary",
	["★ タロット"] = "★ Tarot",
	["♦ カジノ盤"] = "♦ Casino",
	["■ 名所/実績"] = "■ Stamps",
	["♪ 音楽/相棒"] = "♪ Bard/Pet",
	["♥ 撮影/RP"] = "♥ Photo/RP",
	["◆ 冒険リザルト"] = "◆ Summary",
	["★ タロット運勢"] = "★ Tarot",
	["♦ 酒場ダイス"] = "♦ Dice",
	["■ 名所＆実績"] = "■ Stamps",
	["♪ エモート＆撮影"] = "♪ Emote/Photo",
	["戦時保護: ON"] = "Combat Guard: ON",
	["戦時保護: OFF"] = "Combat Guard: OFF",
	["★ フォト撮影"] = "★ Photo",
	["★ ハブを開く"] = "★ Open Hub",
	["◆ モンスター図鑑"] = "◆ Bestiary",
	["★ 神引き戦利品"] = "★ Legendary Loot",
	["保存: 共有(引継)"] = "Save: Shared",
	["保存: キャラ別"] = "Save: Per-Char",
	["初期化"] = "Reset",
	["本当に?"] = "Confirm?",
	["♦ H&L勝負"] = "♦ High & Low",
	["★ スロット"] = "★ Slots",
	["■ 絵合わせ"] = "■ Memory Match",
	["◆ モンスター図鑑・エンタメハブで開く"] = "◆ Open in Monster Bestiary / Hub",
	["① エンタメ＆冒険ハブを開く"] = "1. Open Entertainment & Adventure Hub",
	["② 戦闘コンボ＆ダメージランク演出"] = "2. Combat Combo & Rank Banner FX",
	["③ 名所踏破スタンプ・実績解除ポップアップ"] = "3. Landmark Stamp & Achievement Toast FX",
	["④ 戦時・戦闘中の自動退避＆視界保護"] = "4. Auto-Hide Hub in War / Combat Mode",
	["⑤ 実物アイテム（サイコロ・タロット）連動起動"] = "5. Real Item (Dice/Tarot/Instrument) Trigger",
	["⑥ 酒場ダイス出目ログの自動集計"] = "6. Tavern Dice Roll Log Scanner",
	["⑦ モンスター図鑑自動記録 ＆ 神引き戦利品スポットライト"] = "7. Monster Bestiary & Legendary Loot Spotlight",
	["⑧ デスクトップ相棒マスコット常駐 ＆ 愛馬・ペット頭上トーク"] = "8. Desktop Companion HUD & Pet Overhead Talk",
	["Recall (詠唱)"] = "Recall (Spell)",
	["Recall (チャージ)"] = "Recall (Charge)",
	["移動アクション [Wクリック: Recall詠唱]"] = "Travel Actions [Dbl-Click: Recall Spell]",
	["移動アクション [Wクリック: Recallチャージ]"] = "Travel Actions [Dbl-Click: Recall Charge]",
	["移動アクション [Wクリック: Gate Travel]"] = "Travel Actions [Dbl-Click: Gate Travel]",
	["移動アクション [Wクリック: Sacred Journey]"] = "Travel Actions [Dbl-Click: Sacred Journey]",
	["魔法詠唱で選択中のルーンへリコールします。"] = "Cast Recall spell to travel to the selected rune.",
	["チャージを消費して選択中のルーンへリコールします。"] = "Spend 1 book charge to Recall to the selected rune.",
	["選択中のルーンへムーンゲートを開きます（Magery 66.0以上）。"] = "Open a Moongate to the selected rune (Magery 66.0+).",
	["騎士道のSacred Journeyで選択中のルーンへ移動します（Chivalry 15.0以上）。"] = "Cast Chivalry Sacred Journey to travel to the selected rune (Chivalry 15.0+).",
	["魔法詠唱で選択中のルーンへリコールします。 [現在: 移動先Wクリック時のデフォルト]"] = "Cast Recall spell to travel to the selected rune. [Active Default on Row Double-Click]",
	["チャージを消費して選択中のルーンへリコールします。 [現在: 移動先Wクリック時のデフォルト]"] = "Spend 1 book charge to Recall to the selected rune. [Active Default on Row Double-Click]",
	["選択中のルーンへムーンゲートを開きます（Magery 66.0以上）。 [現在: 移動先Wクリック時のデフォルト]"] = "Open a Moongate to the selected rune (Magery 66.0+). [Active Default on Row Double-Click]",
	["騎士道のSacred Journeyで選択中のルーンへ移動します（Chivalry 15.0以上）。 [現在: 移動先Wクリック時のデフォルト]"] = "Cast Chivalry Sacred Journey to travel to the selected rune (Chivalry 15.0+). [Active Default on Row Double-Click]",

	-- Idle Disconnect Warning, Network Disconnect Smart Reconnect & Session Guard Settings
	["画面・ウィンドウ制御（位置ロック・システム監視・共有テンプレ・切断防止＆再接続）"] = "Screen & Window Control (Position Lock, System Monitor, Shared Layouts & Session Guard)",
	["切断防止・再接続"] = "Anti-Idle & Reconnect",
	["無操作警告（約19分）受信時の動作（モダン警告窓／自動通信維持／自動AFK）、通信切断画面からのスマート再接続、AFK切断防止の詳細を設定します。"] = "Configure idle warning behavior (~19 min: Modern Modal / Auto Keep-Alive / Auto AFK), Smart Reconnect on disconnect, and AFK anti-idle options.",
	["⚠ 無操作による自動切断の警告"] = "⚠ Idle Auto-Disconnect Warning",
	["⚠ 無操作による自動切断の警告 [プレビュー]"] = "⚠ Idle Auto-Disconnect Warning [Preview]",
	["警告を閉じて切断回避通信(0xB8)を送信します"] = "Close warning and send Keep-Alive packet (0xB8)",
	["長時間操作がないため、このまま何もしないと約1分後にサーバーから自動切断されます。\n（下のボタンまたは [X] で閉じると通信を送信して継続します）"] = "Due to inactivity, you will be automatically disconnected in about 1 minute.\n(Click below or close with [X] to send Keep-Alive and stay connected)",
	["自動切断までの猶予目安"] = "Estimated Time Until Disconnect",
	["まもなく自動切断"] = "Disconnecting Soon",
	["プレイを継続する（切断回避通信を送信）"] = "Continue Playing (Send Keep-Alive)",
	["無音・ハイド維持のままサーバーへ応答パケット(0xB8)を即時送信し、自動切断タイマーをリセットします"] = "Immediately sends a silent, Hide-safe packet (0xB8) to reset the server idle timer",
	["このままAFKモードをON（自動切断防止）"] = "Enable AFK Mode Now (Prevent Disconnect)",
	["ハイド維持AFKモードを有効化し、今後も定期的にKeep-Alive通信を自動送信して切断を防ぎます"] = "Enables Hide-Safe AFK Mode to periodically send Keep-Alive packets automatically",
	["スマートログアウト選択を開く..."] = "Open Smart Logout Options...",
	["一度切断回避通信を送信した上で、キャラ変更・シャード変更・アカウント切替の選択画面を開きます"] = "Sends Keep-Alive once and opens Character / Shard / Account switch options",
	["ネットワーク切断（接続が終了しました）"] = "Network Disconnected (Connection Closed)",
	["ネットワーク切断（無操作タイムアウト）"] = "Network Disconnected (Idle Timeout)",
	["ネットワークエラー（接続失敗）"] = "Network Error (Connection Failed)",
	["ログアウト通知（キャラクター転送）"] = "Logout Notice (Character Transfer)",
	["サーバーとの接続が切断されました。"] = "Your connection to the server was lost.",
	["無操作状態が続いたため、サーバーから自動切断されました。"] = "You were automatically disconnected due to extended inactivity.",
	["ゲームサーバーへ接続できませんでした。しばらく待ってから再試行してください。"] = "Could not connect to the game server. Please wait a moment and try again.",
	["キャラクター転送プロセスの完了のため、サーバーからログアウトされました。"] = "Logged out from the server to complete the character transfer process.",
	["下のボタンからPW入力不要で目的の画面へ再接続できます"] = "Reconnect directly to your destination below without re-entering password",
	["同シャードのキャラ選択へ再接続（PW入力不要）"] = "Reconnect to Character Select (No Password)",
	["パスワード入力とシャード選択を自動スキップし、同じシャードのキャラクター選択画面へ直行します（前キャラ残留時も自動リトライ対応）"] = "Skips password and shard screens to jump straight to Character Select on the same shard (auto-retries if character is still lingering)",
	["シャード選択画面へ移動"] = "Go to Shard Selection",
	["パスワード入力を自動スキップし、シャード（サーバー）選択画面へ移動します"] = "Skips password entry and proceeds to the Shard Selection screen",
	["アカウントID選択画面へ戻る"] = "Return to Account Selection",
	["最初のアカウントID選択プルダウン画面へ戻ります"] = "Returns to the initial Account ID selection screen",
	["ログイン（アカウントID選択）画面へ戻ります"] = "Returns to the Login (Account ID selection) screen",
	["ログイン画面へ戻る (OK)"] = "Return to Login Screen (OK)",
	["ログイン画面（アカウント名・パスワード入力画面）へ戻ります"] = "Returns to the Login screen (Account Name & Password)",
	["[切断防止] サーバー無操作警告を検知 ➔ 無音Keep-Alive(0xB8)を自動送信して接続を維持しました。"] = "[Anti-Idle] Idle warning detected ➔ Auto-sent silent Keep-Alive (0xB8) to stay connected.",
	["[切断防止] 継続応答パケット(0xB8)をサーバーへ送信し、自動切断タイマーをリセットしました。"] = "[Anti-Idle] Sent Keep-Alive packet (0xB8) to reset the server idle disconnect timer.",
	["[切断防止] サーバー無操作警告を検知 ➔ 自動でAFKモード(自動切断防止)を有効化しました。"] = "[Anti-Idle] Idle warning detected ➔ Automatically enabled AFK Mode (anti-disconnect).",
	["[切断回避 通信送信完了]"] = "[Keep-Alive Sent]",
	["無操作警告(19分)受信時の動作"] = "On Idle Warning (~19m)",
	["モダン警告ダイアログを表示 (残り60秒ゲージ・推奨)"] = "Show Modern Warning Modal (60s Gauge, Recommended)",
	["自動でKeep-Alive送信 (ポップアップなし・無音維持)"] = "Auto-Send Keep-Alive (No Popup, Silent)",
	["自動でAFKモードをONにする"] = "Auto-Enable AFK Mode",
	["モダン警告ダイアログを表示"] = "Show Modern Warning Modal",
	["自動でKeep-Alive送信 (ポップアップなし)"] = "Auto-Send Keep-Alive (No Popup)",
	["自動でAFKモードをON"] = "Auto-Enable AFK Mode",
	["[切断防止設定] 無操作警告(19分)受信時の動作: "] = "[Anti-Idle] On Idle Warning (~19m): ",
	["警告窓を表示"] = "Show Warning",
	["自動通信維持"] = "Auto Keep-Alive",
	["自動AFK移行"] = "Auto AFK",
	["スマート再接続"] = "Smart Reconnect",
	["両方表示"] = "Both",
	["バナーのみ"] = "Banner Only",
	["頭上のみ"] = "Overhead Only",
	["非表示"] = "Hidden",
	["プレビュー表示"] = "Preview Modal",
	["① 無操作警告（約19分）受信時の動作"] = "1. Action on Idle Warning (~19 min)",
	["残り60秒カウント警告窓 / ポップアップなし自動維持 / 自動AFK移行"] = "60s Countdown Modal / Silent Auto Keep-Alive / Auto-Enable AFK",
	["② 通信切断時のダイアログ表示方式"] = "2. Disconnect Dialog Style",
	["PW再入力不要のスマート再接続（キャラ選択直行）と標準画面を切替"] = "Switch between passwordless Smart Reconnect and Classic dialog",
	["③ ハイド維持AFKモード（自動切断防止）"] = "3. Hide-Safe AFK Mode (Prevent Auto-Disconnect)",
	["無音通信(0xB8)でハイド・ステルスを破らず自動切断を常時防止"] = "Continuously prevent idle disconnect via silent 0xB8 packets without breaking Hide",
	["④ AFK中の Keep-Alive 自動送信間隔"] = "4. AFK Keep-Alive Interval",
	["60秒 〜 240秒間隔（サーバー無操作閾値19分より十分短い3分が推奨）"] = "60s to 240s interval (180s / 3 min recommended vs ~19m server timeout)",
	["⑤ AFK開始時の自動ハイド (Hiding) ＆ 再ハイド"] = "5. Auto-Hide on AFK Start & Re-Hide",
	["AFK開始時および姿が現れた際に自動で Hiding スキルを実行"] = "Automatically use Hiding skill on AFK start and whenever revealed",
	["⑥ AFK稼働バナー ＆ 自キャラ頭上タイマー表示"] = "6. AFK Status Banner & Local Overhead Timer",
	["画面上部バナーと自分だけに見える頭上 [AFK MM:SS] 表示の切替"] = "Choose top AFK status banner and/or client-local overhead [AFK MM:SS] display",
	["⑦ 無操作警告ダイアログのプレビュー確認"] = "7. Preview Idle Disconnect Warning Modal",
	["19分待たずに刷新後の60秒カウントダウン警告窓をその場で確認"] = "Test and preview the 60s countdown Idle Warning modal immediately without waiting 19 min",
}

Loc.PatternRules = {
	{ "^残り (%d+) 秒$", "Remaining %1s" },
	{ "^検知時刻: (.+)  |  PW再入力不要で目的の画面へ直行できます$", "Detected: %1  |  Reconnect directly without re-entering password" },
	{ "^検知時刻: (.+)  |  ログイン画面へ戻って再接続してください$", "Detected: %1  |  Return to Login screen to reconnect" },
	{ "^タイムスタンプ切替 %[現在: (.+)%]$", "Toggle Timestamp [Current: %1]" },
	{ "^フォント・文字サイズ %[現在: (.+)%]$", "Font & Text Size [Current: %1]" },
	{ "^背景の透過度 %[現在: (%d+)%%%]$", "Background Opacity [Current: %1%%]" },
	{ "^タブ(%d+)$", "Tab %1" },
	{ "^ステータスHUD 表示倍率 %((.+)%)$", "Status HUD Scale (%1)" },
	{ "^システム監視 表示倍率 %((.+)%)$", "System Monitor Scale (%1)" },
	{ "^システム監視 背景の不透明度 %((.+)%)$", "System Monitor Background Opacity (%1)" },
	{ "^ターゲットHUD 表示倍率 %((.+)%)$", "Target HUD Scale (%1)" },
	{ "^HPバー 表示倍率 %((.+)%)$", "Healthbar Scale (%1)" },
	{ "^バフバー 表示倍率 %((.+)%)$", "Buff Bar Scale (%1)" },
	{ "^デバフバー 表示倍率 %((.+)%)$", "Debuff Bar Scale (%1)" },
	{ "^バフ枠 表示倍率 %((.+)%)$", "Buff Bar Scale (%1)" },
	{ "^デバフ枠 表示倍率 %((.+)%)$", "Debuff Bar Scale (%1)" },
	{ "^バッグ表示倍率 %((.+)%)$", "Bag Scale (%1)" },
	{ "^ペーパードール表示倍率 %((.+)%)$", "Paperdoll Scale (%1)" },
	{ "^PD表示倍率 %((.+)%) / 立ち絵サイズ %((.+)%)$", "PD Scale (%1) / Avatar Scale (%2)" },
	{ "^PD表示倍率 %((.+)%)$", "Paperdoll Scale (%1)" },
	{ "^PD立ち絵サイズ %((.+)%)$", "Avatar Scale (%1)" },
	{ "^ホットバー倍率 %((.+)%)$", "Hotbar Scale (%1)" },
	{ "^サイズ倍率 %((.+)%)$", "Scale (%1)" },
	{ "^(.+) %(標準%)$", "%1 (Default)" },
	{ "^(.+) %(等倍%)$", "%1 (1.0x)" },
	{ "^像:(.+)$", "Av:%1" },
	{ "^横 (%d+)スロット$", "Horiz %1 Slots" },
	{ "^縦 (%d+)スロット$", "Vert %1 Slots" },
	{ "^バックパック %((%d+)%)$", "Backpack (%1)" },
	{ "^バックパック 2段組みグリッド %(ON %(上段(%d+)行固定 %+ 下段スクロール%)%)$", "Backpack Split Grid (ON: %1 Pinned Rows + Scroll)" },
	{ "^バックパック 2段組みグリッド %(OFF %(通常1段グリッド%)%)$", "Backpack Split Grid (OFF: Single Grid)" },
	{ "^%[2段組み%] ON / OFF 切替 %(現在: ON%)$", "[Split Grid] Toggle ON / OFF (Current: ON)" },
	{ "^%[2段組み%] ON / OFF 切替 %(現在: OFF%)$", "[Split Grid] Toggle ON / OFF (Current: OFF)" },
	{ "^表示モード切替 %((.+)%)$", "Switch View Mode (%1)" },
	{ "^(%d+)段:(%d+)行$", "Split:%2R" },
	{ "^(%d+)行$", "%1 Rows" },
	{ "^画面全体: (.+)$", "Client Screen: %1" },
	{ "^フィールド: (.+)$", "Game Viewport: %1" },
	{ "^現在: (%d+)本$", "Active: %1 Bars" },
	{ "^Page (%d+/%d+)  %(合計 Real: (.+)%)$", "Page %1  (Total Real: %2)" },
	{ "^残り時間: (%d+)秒$", "Remaining: %1s" },
	{ "^アトラス  残り: (.+)$", "Atlas Charges: %1" },
	{ "^ルーンブック  残り: (.+)$", "Runebook Charges: %1" },
	{ "^アトラス  (.+)$", "Atlas  %1" },
	{ "^ルーンブック  (.+)$", "Runebook  %1" },
	{ "^残り: (.+)$", "Charges: %1" },
	{ "^選択中: (.+)$", "Selected: %1" },
	{ "^Keep%-Alive 送信間隔 %((.+)秒%)$", "Keep-Alive Interval (%1s)" },
	{ "^● AFK 切断防止 %[(.+)%] %[ハイド維持中%]$", "● AFK Active [%1] [Hidden]" },
	{ "^● AFK 切断防止 %[(.+)%] %[離席中%]$", "● AFK Active [%1] [Visible]" },
	{ "^Keep%-Alive: 送信 #(%d+) %(応答 #(%d+)%) | 次回 (%d+)秒後$", "Keep-Alive: TX #%1 (ACK #%2) | Next in %3s" },
	{ "^足元下 %((.+)%)$", "Below Feet (%1)" },
	{ "^足元 %((.+)%)$", "Feet (%1)" },
	{ "^胴体 %((.+)%)$", "Torso (%1)" },
	{ "^頭付近 %((.+)%)$", "Near Head (%1)" },
	{ "^頭の上 %((.+)%)$", "Above Head (%1)" },
	{ "^連動 %((.+)秒%)$", "Sync (%1s)" },
	{ "^共通 %((.+)秒%)$", "Chat (%1s)" },
	{ "^([%d%.]+)秒$", "%1s" },
	{ "^クリック: ルーン選択 / ダブルクリック: (.+) で移動$", "Click: Select Rune / Double-Click: Travel via %1" },
	{ "^✓ デフォルト移動方式に設定中（移動先のダブルクリックで (.+) を実行）$", "✓ Active Default Travel Method (Double-clicking a destination runs %1)" },
	{ "^クリックして「(.+)」をデフォルト移動方式に設定（移動先のダブルクリック時に使用）$", "Click to set '%1' as Default Travel Method (used on destination double-click)" },
}

function Loc.GetLang()
	if Loc.CurrentLang then
		return Loc.CurrentLang
	end
	if Interface and Interface.LoadString then
		local saved = Interface.LoadString(Loc.SAVE_KEY, "ja")
		if saved == "en" or saved == "ja" then
			Loc.CurrentLang = saved
			return saved
		end
	end
	if type(UIVariables) == "table" and type(UIVariables.Strings) == "table" then
		local s = UIVariables.Strings[Loc.SAVE_KEY]
		if s == "en" or s == "ja" then
			Loc.CurrentLang = s
			return s
		end
	end
	Loc.CurrentLang = "ja"
	return "ja"
end

function Loc.IsEnglish()
	return Loc.GetLang() == "en"
end

function Loc.TranslateSingle(line)
	if type(line) ~= "string" or line == "" then
		return line
	end

	-- 1. Direct match in ExactMap
	local exact = Loc.ExactMap[line]
	if exact then
		return exact
	end

	-- 2. Handle trailing " [現在未実装]" suffix added by UIBuilder on unimplemented buttons/rows
	local hasUnimplSuffix = false
	local working = line
	if string.sub(working, -16) == " [現在未実装]" then
		hasUnimplSuffix = true
		working = string.sub(working, 1, -17)
	end

	-- 3. Handle bracketed tooltip headers "【...】" from SettingsMenu
	local bracketInner = string.match(working, "^【(.+)】$")
	if bracketInner then
		local trInner = Loc.TranslateSingle(bracketInner)
		local res = "[" .. trInner .. "]"
		if hasUnimplSuffix then
			res = res .. " [Not Implemented]"
		end
		return res
	end

	-- 4. Handle leading context-menu prefixes ("★ " or "    " or "  ")
	local leadPrefix = ""
	if string.sub(working, 1, 4) == "★ " then
		leadPrefix = "★ "
		working = string.sub(working, 5)
	elseif string.sub(working, 1, 4) == "    " then
		leadPrefix = "    "
		working = string.sub(working, 5)
	elseif string.sub(working, 1, 2) == "  " then
		leadPrefix = "  "
		working = string.sub(working, 3)
	end

	local mapped = Loc.ExactMap[working]
	if not mapped then
		for i = 1, #Loc.PatternRules do
			local pat, repl = Loc.PatternRules[i][1], Loc.PatternRules[i][2]
			if string.find(working, pat) then
				mapped = string.gsub(working, pat, repl)
				break
			end
		end
	end

	local finalStr = leadPrefix .. (mapped or working)
	if hasUnimplSuffix then
		finalStr = finalStr .. " [Not Implemented]"
	end
	return finalStr
end

function Loc.Translate(str)
	if type(str) ~= "string" or str == "" or Loc.GetLang() ~= "en" then
		return str
	end
	local exact = Loc.ExactMap[str]
	if exact then
		return exact
	end
	if string.find(str, "\n", 1, true) then
		local lines = {}
		local pos = 1
		while true do
			local nl = string.find(str, "\n", pos, true)
			if nl then
				table.insert(lines, Loc.TranslateSingle(string.sub(str, pos, nl - 1)))
				pos = nl + 1
			else
				table.insert(lines, Loc.TranslateSingle(string.sub(str, pos)))
				break
			end
		end
		return table.concat(lines, "\n")
	end
	return Loc.TranslateSingle(str)
end

function Loc.SetLang(lang)
	lang = (lang == "en") and "en" or "ja"
	Loc.CurrentLang = lang
	if Interface and Interface.SaveString then
		Interface.SaveString(Loc.SAVE_KEY, lang)
	elseif type(UIVariables) == "table" then
		UIVariables.Strings = UIVariables.Strings or {}
		UIVariables.Strings[Loc.SAVE_KEY] = lang
	end
	Loc.ApplyLanguageChange()
end

function Loc.Toggle()
	local nextLang = (Loc.GetLang() == "en") and "ja" or "en"
	Loc.SetLang(nextLang)
	return nextLang
end

function Loc.ApplyLanguageChange()
	-- 1. Re-translate all existing UIBuilder labels, buttons, and gauges in-place
	if Artemis.UI and Artemis.UI.RefreshAllLocalizedText then
		pcall(Artemis.UI.RefreshAllLocalizedText)
	end

	-- 2. Refresh Top ControlBar & Viewport Panel
	if Artemis.ControlBar then
		if Artemis.ControlBar.RefreshLanguageUI then
			pcall(Artemis.ControlBar.RefreshLanguageUI)
		end
		if Artemis.ControlBar.RefreshViewportPanelUI then
			pcall(Artemis.ControlBar.RefreshViewportPanelUI)
		end
	end

	-- 3. Refresh Unified Settings Window
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end

	-- 4. Refresh Escape Main Menu
	if Artemis.MainMenu and Artemis.MainMenu.RefreshLanguageUI then
		pcall(Artemis.MainMenu.RefreshLanguageUI)
	end

	-- 5. Refresh Hotbar Manager & Spell Quick-Palette Panel
	if Artemis.HotbarManager and Artemis.HotbarManager.RefreshPanelUI then
		pcall(Artemis.HotbarManager.RefreshPanelUI)
	end

	-- 6. Refresh all open Containers (Backpack title & Split button text)
	if ContainerWindow and ContainerWindow.OpenContainers then
		for cid, _ in pairs(ContainerWindow.OpenContainers) do
			local cWin = "ContainerWindow_" .. tostring(cid)
			if DoesWindowNameExist(cWin) then
				local winW = WindowGetDimensions(cWin)
				if ContainerWindow.UpdateHeaderControls then
					pcall(ContainerWindow.UpdateHeaderControls, cid, winW or 252)
				end
				if ContainerWindow.UpdateContents then
					pcall(ContainerWindow.UpdateContents, cid, false)
				end
			end
		end
	end

	-- 7. Refresh all open Paperdolls & Sub-windows (Properties, Skills, Abilities)
	if PaperdollWindow then
		if PaperdollWindow.RefreshAllOpenPaperdolls then
			pcall(PaperdollWindow.RefreshAllOpenPaperdolls)
		end
		if PaperdollWindow.RefreshPropWindow then
			pcall(PaperdollWindow.RefreshPropWindow)
		end
		if PaperdollWindow.RefreshSkillsWindow then
			pcall(PaperdollWindow.RefreshSkillsWindow)
		end
		if PaperdollWindow.RefreshAbilWindow then
			pcall(PaperdollWindow.RefreshAbilWindow)
		end
	end

	-- 8. Refresh PlayerHUD, AFKManager, SmartLogout & ChatWindow
	if Artemis.PlayerHUD and Artemis.PlayerHUD.Update then
		pcall(Artemis.PlayerHUD.Update)
	end
	if Artemis.AFK and Artemis.AFK.UpdateAllVisuals then
		pcall(Artemis.AFK.RegisterActionData)
		pcall(Artemis.AFK.UpdateAllVisuals)
	end
	if Artemis.SmartLogout and Artemis.SmartLogout.RefreshLanguageUI then
		pcall(Artemis.SmartLogout.RefreshLanguageUI)
	end
	if ChatWindow and ChatWindow.RefreshAllWindows then
		pcall(ChatWindow.RefreshAllWindows, false)
	end
end
