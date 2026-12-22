----------------------------------------------------------------
-- Artemis System Monitor Gump
-- File: Modules/SystemMonitor.lua
--
-- Features:
-- 1. 3D Analog & Digital Instrument Cluster for FPS, WD (WindowData),
--    Frame Time (ms), ActionGate Queue, and Lua Console Health.
-- 2. Extensible Plugin Registry: Call Artemis.SystemMonitor.RegisterGauge(spec)
--    to add new monitoring pods dynamically with zero XML changes.
-- 3. Smooth 36-step Rotating Needle & Glowing Perimeter Arc (128x128 1:1
--    slices from ui_gauge_needle_atlas) + 6:00 Recessed Digital LCD Readout.
-- 4. Pure 3D Icon Header Bar: Add/Select Gauges, Horizontal/Vertical Layout,
--    Frame/Frameless Floating Mode, Position Pin Lock, and Close.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.SystemMonitor = Artemis.SystemMonitor or {}

local Mon = Artemis.SystemMonitor
Mon.WindowName       = "ArtemisSystemMonitor"
Mon.VISIBLE_KEY      = "ArtemisSysMon_Visible"
Mon.POS_LOCK_KEY     = "ArtemisSysMon_PosLocked"
Mon.LAYOUT_KEY       = "ArtemisSysMon_Layout"      -- "horiz" or "vert"
Mon.FRAMELESS_KEY    = "ArtemisSysMon_Frameless"
Mon.SCALE_KEY        = "ArtemisSysMon_ScalePct"
Mon.OPACITY_KEY      = "ArtemisSysMon_BgOpacityPct"  -- -1 = Auto (Frameless: 0% clear BG, Framed: Theme sync), or 0..100
Mon.MIN_SCALE_PCT    = 50
Mon.MAX_SCALE_PCT    = 120
Mon.SCALE_CHOICES    = { 50, 60, 70, 80, 90, 95, 100, 110 }
Mon.OPACITY_CHOICES  = { -1, 0, 25, 50, 75, 100 }

Mon.POD_W            = 132
Mon.POD_H            = 152
Mon.POD_GAP          = 6
Mon.HEADER_H         = 24
Mon.PAD_X            = 6
Mon.PAD_Y            = 6
Mon.ATLAS_COLS       = 6
Mon.ATLAS_FRAMES     = 36
Mon.CELL_PX          = 128

Mon.Gauges           = Mon.Gauges or {}
Mon.GaugeById        = Mon.GaugeById or {}
Mon.PodState         = Mon.PodState or {}
Mon.PodByWindow      = Mon.PodByWindow or {}
Mon.SmoothedDeltaMs  = 16.7
Mon.IsMouseOverCluster = false

local W = function(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	return StringToWString(tostring(str or ""))
end

----------------------------------------------------------------
-- 1. Settings Persistence Helpers
----------------------------------------------------------------
function Mon.LoadBool(key, defaultVal)
	if Interface and Interface.LoadBoolean then
		local v = Interface.LoadBoolean(key, defaultVal)
		if v ~= nil then return v == true end
	end
	return defaultVal == true
end

function Mon.SaveBool(key, val)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(key, val == true)
	end
end

function Mon.LoadStr(key, defaultVal)
	if Interface and Interface.LoadString then
		local v = Interface.LoadString(key, defaultVal)
		if v and v ~= "" then return v end
	end
	return defaultVal
end

function Mon.SaveStr(key, val)
	if Interface and Interface.SaveString then
		Interface.SaveString(key, tostring(val or ""))
	end
end

function Mon.LoadNum(key, defaultVal)
	if Interface and Interface.LoadNumber then
		local v = Interface.LoadNumber(key, defaultVal)
		if v ~= nil then return tonumber(v) or defaultVal end
	end
	return defaultVal
end

function Mon.SaveNum(key, val)
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(key, tonumber(val) or 0)
	end
end

Mon._GaugeEnabledCache = Mon._GaugeEnabledCache or {}

function Mon.IsGaugeEnabled(gaugeId)
	local cached = Mon._GaugeEnabledCache[gaugeId]
	if cached ~= nil then return cached end
	local spec = Mon.GaugeById[gaugeId]
	if not spec then return false end
	local val = Mon.LoadBool("ArtemisSysMon_Gauge_" .. tostring(gaugeId), spec.defaultEnabled == true)
	Mon._GaugeEnabledCache[gaugeId] = val
	return val
end

function Mon.SetGaugeEnabled(gaugeId, enabled)
	if not Mon.GaugeById[gaugeId] then return end
	local val = (enabled == true)
	Mon._GaugeEnabledCache[gaugeId] = val
	Mon.SaveBool("ArtemisSysMon_Gauge_" .. tostring(gaugeId), val)
	-- Ensure at least 1 gauge remains enabled so the cluster is never empty
	local anyActive = false
	for i = 1, #Mon.Gauges do
		if Mon.IsGaugeEnabled(Mon.Gauges[i].id) then
			anyActive = true
			break
		end
	end
	if not anyActive then
		Mon.SaveBool("ArtemisSysMon_Gauge_fps", true)
	end
	Mon.RebuildClusterLayout()
	Mon.UpdateNow(true)
end

----------------------------------------------------------------
-- 2. Extensible Gauge Registration API
-- Anyone can call Artemis.SystemMonitor.RegisterGauge(spec)
----------------------------------------------------------------
function Mon.RegisterGauge(spec)
	if type(spec) ~= "table" or not spec.id then
		return
	end
	local id = tostring(spec.id)
	local entry = {
		id             = id,
		order          = tonumber(spec.order) or (#Mon.Gauges + 1) * 10,
		unitLabel      = spec.unitLabel or string.upper(id),
		menuTitle      = spec.menuTitle or id,
		dialTexture    = spec.dialTexture or "ui_gauge_tacho_fps",
		defaultEnabled = (spec.defaultEnabled == true),
		minVal         = tonumber(spec.minVal) or 0,
		maxVal         = tonumber(spec.maxVal) or 100,
		sampleFn       = spec.sampleFn,
		tooltipFn      = spec.tooltipFn,
		tooltipSpecFn  = spec.tooltipSpecFn,
		onDblClick     = spec.onDblClick,
	}

	if Mon.GaugeById[id] then
		for i = 1, #Mon.Gauges do
			if Mon.Gauges[i].id == id then
				Mon.Gauges[i] = entry
				break
			end
		end
	else
		table.insert(Mon.Gauges, entry)
	end
	Mon.GaugeById[id] = entry

	table.sort(Mon.Gauges, function(a, b)
		if a.order ~= b.order then
			return a.order < b.order
		end
		return a.id < b.id
	end)

	if DoesWindowNameExist(Mon.WindowName) then
		Mon.RebuildClusterLayout()
		Mon.UpdateNow(true)
	end
end

----------------------------------------------------------------
-- 3. Built-in Default & Optional Gauges Registration
----------------------------------------------------------------
function Mon.RegisterBuiltInGauges()
	-- Gauge 1: FPS (Frames Per Second) [Default: ON]
	Mon.RegisterGauge({
		id             = "fps",
		order          = 10,
		unitLabel      = "FPS",
		menuTitle      = "FPS (フレームレート監視: 0〜120)",
		dialTexture    = "ui_gauge_tacho_fps",
		defaultEnabled = true,
		minVal         = 0,
		maxVal         = 120,
		sampleFn       = function()
			local fps = (Artemis.Scheduler and tonumber(Artemis.Scheduler.CurrentFPS)) or 60
			local dtMs = (Artemis.Scheduler and tonumber(Artemis.Scheduler.AvgFrameMs)) or (1000.0 / math.max(1, fps))
			local col, subCol, stateTag
			if fps >= 50 then
				col      = { r = 72,  g = 248, b = 188 } -- Neon Emerald-Cyan
				subCol   = { r = 155, g = 230, b = 200 }
				stateTag = "OK"
			elseif fps >= 30 then
				col      = { r = 255, g = 200, b = 64  } -- Vivid Amber
				subCol   = { r = 255, g = 215, b = 120 }
				stateTag = "WARN"
			else
				col      = { r = 255, g = 72,  b = 76  } -- Crimson Redline
				subCol   = { r = 255, g = 135, b = 135 }
				stateTag = "LOW"
			end
			return {
				value     = fps,
				valueText = string.format("%d", fps),
				subText   = string.format("%.1fms | %s", dtMs, stateTag),
				color     = col,
				subColor  = subCol,
			}
		end,
		tooltipSpecFn  = function()
			local fps   = (Artemis.Scheduler and tonumber(Artemis.Scheduler.CurrentFPS)) or 60
			local dtMs  = (Artemis.Scheduler and tonumber(Artemis.Scheduler.AvgFrameMs)) or (1000.0 / math.max(1, fps))
			local maxMs = (Artemis.Scheduler and tonumber(Artemis.Scheduler.MaxFrameMs)) or dtMs
			local badgeText, badgeCol
			if fps >= 50 then
				badgeText = "● 快適 (SMOOTH)"
				badgeCol  = { r = 72,  g = 248, b = 188 }
			elseif fps >= 30 then
				badgeText = "▲ やや低下 (FAIR)"
				badgeCol  = { r = 255, g = 200, b = 64  }
			else
				badgeText = "■ 描画負荷高 (LOW)"
				badgeCol  = { r = 255, g = 82,  b = 86  }
			end
			return {
				title      = "FPS — 描画フレームレート監視",
				badge      = badgeText,
				badgeColor = badgeCol,
				accent     = badgeCol,
				rows       = {
					{ kind = "note", text = "1秒間に画面を何回描き直せているかを表す滑らかさの指標です（数値が高いほど快適）。" },
					{ kind = "section", left = "■ 現在の描画パフォーマンス", right = string.format("%d FPS", fps), rightColor = badgeCol },
					{ kind = "kv", left = "1フレームあたりの処理時間 (平均 / 最大スパイク)", right = string.format("%.1f ms / %.1f ms", dtMs, maxMs), rightColor = { r = 225, g = 240, b = 255 } },
					{ kind = "kv", left = "メーター目盛り範囲 (12時方向 = 60 FPS)", right = "0 〜 120 FPS", rightColor = { r = 175, g = 195, b = 220 } },
					{ kind = "section", left = "■ 判定目安" },
					{ kind = "kv", left = "緑ゾーン (快適・滑らか)", right = "50 FPS 以上", rightColor = { r = 72, g = 248, b = 188 } },
					{ kind = "kv", left = "黄ゾーン (やや負荷あり)", right = "30 〜 49 FPS", rightColor = { r = 255, g = 200, b = 64 } },
					{ kind = "kv", left = "赤ゾーン (カクつき・高負荷)", right = "29 FPS 以下", rightColor = { r = 255, g = 96, b = 96 } },
					{ kind = "divider" },
					{ kind = "note", text = "● 右クリック : 監視メーターの追加・並び方向・表示サイズ変更", color = { r = 165, g = 205, b = 245 } },
				},
			}
		end,
	})

	-- Gauge 2: WD (WindowData Memory Load) [Default: ON]
	Mon.RegisterGauge({
		id             = "wd",
		order          = 20,
		unitLabel      = "WD (MEM)",
		menuTitle      = "WD (WindowData メモリ保持数: 0〜200)",
		dialTexture    = "ui_gauge_tacho_wd",
		defaultEnabled = true,
		minVal         = 0,
		maxVal         = 200,
		sampleFn       = function()
			local diag = (Artemis.DataStore and Artemis.DataStore.GetDiagnostics and Artemis.DataStore.GetDiagnostics()) or {}
			local mCnt    = (diag.transientMobileStatus ~= nil) and tonumber(diag.transientMobileStatus) or (tonumber(diag.mobileStatus) or 0)
			local nCnt    = (diag.transientMobileNames  ~= nil) and tonumber(diag.transientMobileNames)  or (tonumber(diag.mobileNames)  or 0)
			local oTotal  = tonumber(diag.objectInfo)   or 0
			local oCache  = (diag.transientObjectInfo ~= nil) and tonumber(diag.transientObjectInfo) or oTotal
			local total   = mCnt + nCnt + oCache

			local col, subCol
			if total <= 80 then
				col    = { r = 76,  g = 210, b = 255 } -- Cool Sapphire Cyan
				subCol = { r = 165, g = 215, b = 245 }
			elseif total <= 125 then
				col    = { r = 255, g = 196, b = 64  } -- Warning Amber Gold
				subCol = { r = 255, g = 215, b = 125 }
			else
				col    = { r = 255, g = 68,  b = 72  } -- High-Load Redline
				subCol = { r = 255, g = 140, b = 140 }
			end
			return {
				value     = total,
				valueText = string.format("%d", total),
				subText   = string.format("M:%d N:%d O:%d", mCnt, nCnt, oCache),
				color     = col,
				subColor  = subCol,
			}
		end,
		tooltipSpecFn  = function()
			local diag = (Artemis.DataStore and Artemis.DataStore.GetDiagnostics and Artemis.DataStore.GetDiagnostics()) or {}
			local mTotal  = tonumber(diag.mobileStatus) or 0
			local nTotal  = tonumber(diag.mobileNames)  or 0
			local mActive = tonumber(diag.activeMobileStatus) or 0
			local nActive = tonumber(diag.activeMobileNames)  or 0
			local mCnt    = (diag.transientMobileStatus ~= nil) and tonumber(diag.transientMobileStatus) or mTotal
			local nCnt    = (diag.transientMobileNames  ~= nil) and tonumber(diag.transientMobileNames)  or nTotal
			local oTotal  = tonumber(diag.objectInfo)   or 0
			local oActive = tonumber(diag.activeObjectInfo) or 0
			local oBag    = tonumber(diag.bagObjectInfo) or 0
			local oEquip  = tonumber(diag.equipObjectInfo) or 0
			local oOther  = tonumber(diag.otherActiveObjectInfo) or math.max(0, oActive - oBag - oEquip)
			local oCache  = (diag.transientObjectInfo ~= nil) and tonumber(diag.transientObjectInfo) or oTotal
			local iProps  = tonumber(diag.itemProps) or 0
			local total   = mCnt + nCnt + oCache
			local actMob  = math.max(mActive, nActive)

			local badgeText, badgeCol
			if total <= 80 then
				badgeText = "● 安全圏 (0〜80)"
				badgeCol  = { r = 76,  g = 210, b = 255 }
			elseif total <= 125 then
				badgeText = "▲ やや増加 (81〜125)"
				badgeCol  = { r = 255, g = 196, b = 64  }
			else
				badgeText = "■ 高負荷・掃除推奨 (126〜)"
				badgeCol  = { r = 255, g = 82,  b = 86  }
			end

			return {
				title      = "WD (MEM) — 読込データ(メモリ)監視",
				badge      = badgeText,
				badgeColor = badgeCol,
				accent     = badgeCol,
				rows       = {
					{ kind = "note", text = "画面表示用にメモリへ読み込んでいる「モブやアイテムの情報」の件数です。\n不要データが数千件溜まると動作低下や強制終了の原因になるため、自動掃除しています。" },
					{
						kind       = "section",
						left       = "■ メーター表示値 : 一時キャッシュ (自動掃除の対象)",
						right      = string.format("合計 %d 件", total),
						rightColor = badgeCol,
					},
					{ kind = "kv", left = "M : モンスター・NPCのHP情報  (画面外30秒で解放)",   right = string.format("%d 件", mCnt),   rightColor = { r = 140, g = 225, b = 255 } },
					{ kind = "kv", left = "N : モンスター・NPCの名前・カルマ  (画面外45秒で解放)", right = string.format("%d 件", nCnt),   rightColor = { r = 140, g = 225, b = 255 } },
					{ kind = "kv", left = "O : 一時取得・解放待ちアイテム  (未参照25秒で解放)",  right = string.format("%d 件", oCache), rightColor = (oCache > 50) and { r = 255, g = 205, b = 80 } or { r = 140, g = 225, b = 255 } },
					{
						kind       = "section",
						left       = "■ 常時保持データ : 表示中のため保護 (メーター除外・安全)",
						right      = string.format("小計 %d 件", oActive + actMob),
						rightColor = { r = 120, g = 235, b = 180 },
					},
					{ kind = "kv", left = "現在画面内にいるモブ・NPC・自キャラ (保護中)", right = string.format("%d 体", actMob), rightColor = { r = 205, g = 225, b = 240 } },
					{ kind = "kv", left = "開いているカバン内のアイテム (Grid / List)", right = string.format("%d 件", oBag),   rightColor = { r = 205, g = 225, b = 240 } },
					{ kind = "kv", left = "ペーパードールで装備中のアイテム",           right = string.format("%d 件", oEquip), rightColor = { r = 205, g = 225, b = 240 } },
					{ kind = "kv", left = "ホットバー登録・ターゲット中 その他",         right = string.format("%d 件", oOther), rightColor = { r = 205, g = 225, b = 240 } },
					{
						kind       = "section",
						left       = "■ クライアント全体の保持総数 (参考値)",
						right      = string.format("総計 %d 件", mTotal + nTotal + oTotal),
						rightColor = { r = 220, g = 228, b = 240 },
					},
					{ kind = "kv", left = "アイテム情報 (ObjectInfo) 総計  [一時 O ＋ 常時保持]", right = string.format("%d 件", oTotal), rightColor = { r = 185, g = 200, b = 220 } },
					{ kind = "kv", left = "アイテム詳細プロパティ (ツールチップ用キャッシュ)",    right = string.format("%d 件", iProps), rightColor = { r = 185, g = 200, b = 220 } },
					{ kind = "divider" },
					{ kind = "note", text = "● ダブルクリック : 不要な一時データを今すぐ手動掃除 (GC実行)\n● 右クリック     : 監視メーターの追加・並び方向・サイズ設定", color = { r = 165, g = 210, b = 250 } },
				},
			}
		end,
		onDblClick     = function()
			if Artemis.DataStore and Artemis.DataStore.RunGarbageCollection then
				Artemis.DataStore.RunGarbageCollection(true)
				Mon.UpdateNow(true)
				if Mon.RefreshActiveTooltip then
					Mon.RefreshActiveTooltip()
				end
			end
		end,
	})

	-- Gauge 2.5 (BUG-221): VA MB (32-bit Virtual Address Space: 1500..2048 MB) [Optional: OFF by default, 2.5s throttled]
	Mon.RegisterGauge({
		id             = "va_mem",
		order          = 25,
		unitLabel      = "VA MB",
		menuTitle      = "VA MB (32bit仮想空間: 1500〜2048MB)",
		dialTexture    = "ui_gauge_tacho_va",
		defaultEnabled = false,
		minVal         = 1500,
		maxVal         = 2048,
		sampleFn       = function()
			local SI = Artemis and Artemis.SystemInfo
			-- 2.5s lightweight throttle so 3D meter stays live even when ARTEMIS Tools window is closed (0 I/O when OFF/hidden)
			local nowClk = (os and os.clock and os.clock()) or nil
			if nowClk then
				if (nowClk - (Mon._lastVaTelePoll or -999.0)) >= 2.5 then
					Mon._lastVaTelePoll = nowClk
					if SI and SI.ReadTelemetryStore then
						pcall(SI.ReadTelemetryStore)
					end
				end
			else
				if (Mon._vaTeleElapsed or 999.0) >= 2.5 then
					Mon._vaTeleElapsed = 0.0
					if SI and SI.ReadTelemetryStore then
						pcall(SI.ReadTelemetryStore)
					end
				end
			end

			local own = SI and SI.Telemetry and SI.Telemetry.ownProc
			local virtMB = (own and tonumber(own.virtMB)) or 0
			if virtMB <= 0 then
				return {
					value     = 1500,
					valueText = "--",
					subText   = "NO LNCH",
					color     = { r = 148, g = 163, b = 184 },
					subColor  = { r = 148, g = 163, b = 184 },
				}
			end

			local rounded = math.floor(virtMB + 0.5)
			local pct = math.floor((virtMB / 2048.0) * 100.0 + 0.5)
			local col, subCol, tag
			if virtMB < 1800 then
				col    = { r = 72,  g = 248, b = 188 } -- Safe Emerald-Cyan
				subCol = { r = 155, g = 230, b = 200 }
				tag    = "OK"
			elseif virtMB < 1850 then
				col    = { r = 255, g = 200, b = 64  } -- Warning Amber
				subCol = { r = 255, g = 215, b = 120 }
				tag    = "WARN"
			else
				col    = { r = 255, g = 72,  b = 76  } -- Critical Redline (Restart Recommended)
				subCol = { r = 255, g = 140, b = 140 }
				tag    = "CRIT"
			end
			return {
				value     = virtMB,
				valueText = string.format("%d", rounded),
				subText   = string.format("%d%% | %s", pct, tag),
				color     = col,
				subColor  = subCol,
			}
		end,
		tooltipSpecFn  = function()
			local SI = Artemis and Artemis.SystemInfo
			local own = SI and SI.Telemetry and SI.Telemetry.ownProc
			local virtMB = (own and tonumber(own.virtMB)) or 0
			local wsMB   = (own and tonumber(own.wsMB)) or 0
			local privMB = (own and tonumber(own.privMB)) or 0

			if virtMB <= 0 then
				local grayCol = { r = 148, g = 163, b = 184 }
				return {
					title      = "VA MB — 32bit 仮想アドレス空間監視 (対2GB)",
					badge      = "○ ランチャー未接続",
					badgeColor = grayCol,
					accent     = grayCol,
					rows       = {
						{ kind = "note", text = "UOSA.exe (32bit) の仮想アドレス空間使用量（上限 2,048 MB）を監視します。\n※ UOUILauncher.exe 起動中にリアルタイム計測されます。" },
						{ kind = "kv", left = "針目盛り範囲 (1,500 MB 以下は 0% 待機)", right = "1,500 〜 2,048 MB", rightColor = { r = 175, g = 195, b = 220 } },
						{ kind = "divider" },
						{ kind = "note", text = "● ダブルクリック : PC情報・2GB監視を開く\n● 右クリック     : 計器・サイズ変更", color = { r = 165, g = 205, b = 245 } },
					},
				}
			end

			local rounded = math.floor(virtMB + 0.5)
			local remain  = math.max(0, 2048 - rounded)
			local pct     = math.floor((virtMB / 2048.0) * 100.0 + 0.5)
			local badgeText, badgeCol
			if virtMB < 1800 then
				badgeText = "● 安全圏 (OK)"
				badgeCol  = { r = 72,  g = 248, b = 188 }
			elseif virtMB < 1850 then
				badgeText = "▲ 注意域 (WARN)"
				badgeCol  = { r = 255, g = 200, b = 64  }
			else
				badgeText = "■ 危険・再起動推奨 (CRIT)"
				badgeCol  = { r = 255, g = 82,  b = 86  }
			end

			return {
				title      = "VA MB — 32bit 仮想アドレス空間監視 (対2GB)",
				badge      = badgeText,
				badgeColor = badgeCol,
				accent     = badgeCol,
				rows       = {
					{ kind = "note", text = "32bit クライアント (UOSA.exe) の仮想メモリ使用量です。2,048 MB に近づくとクラッシュの危険が高まります。" },
					{ kind = "section", left = "■ 現在の仮想アドレス空間 (VA)", right = string.format("%d MB / 2,048 MB (%d%%)", rounded, pct), rightColor = badgeCol },
					{ kind = "kv", left = "2GB 上限までの残り余裕", right = string.format("%d MB", remain), rightColor = badgeCol },
					{ kind = "kv", left = "物理メモリ (Working Set / Private)", right = string.format("%d MB / %d MB", math.floor(wsMB + 0.5), math.floor(privMB + 0.5)), rightColor = { r = 205, g = 225, b = 245 } },
					{ kind = "kv", left = "針目盛り範囲 (1,500 MB 以下は 0% 待機)", right = "1,500 〜 2,048 MB", rightColor = { r = 175, g = 195, b = 220 } },
					{ kind = "section", left = "■ 判定目安" },
					{ kind = "kv", left = "緑ゾーン (安全)", right = "1,799 MB 以下", rightColor = { r = 72, g = 248, b = 188 } },
					{ kind = "kv", left = "黄ゾーン (注意)", right = "1,800 〜 1,849 MB", rightColor = { r = 255, g = 200, b = 64 } },
					{ kind = "kv", left = "赤ゾーン (危険・クライアント再起動推奨)", right = "1,850 MB 以上", rightColor = { r = 255, g = 96, b = 96 } },
					{ kind = "divider" },
					{ kind = "note", text = "● ダブルクリック : PC情報・2GB監視を開く\n● 右クリック     : 計器・サイズ変更", color = { r = 165, g = 205, b = 245 } },
				},
			}
		end,
		onDblClick     = function()
			if Artemis.Entertainment and Artemis.Entertainment.OpenTab then
				Artemis.Entertainment.OpenTab("sysinfo")
			elseif Artemis.SystemInfo and Artemis.SystemInfo.ToggleWindow then
				Artemis.SystemInfo.ToggleWindow()
			end
		end,
	})

	-- Gauge 3: Frame Time (ms) [Optional: OFF by default, 1-click toggleable]
	Mon.RegisterGauge({
		id             = "ft",
		order          = 30,
		unitLabel      = "FRAME ms",
		menuTitle      = "FRAME ms (1フレーム応答時間: 0〜50ms)",
		dialTexture    = "ui_gauge_tacho_wd",
		defaultEnabled = false,
		minVal         = 0,
		maxVal         = 50,
		sampleFn       = function()
			local dtMs = (Artemis.Scheduler and tonumber(Artemis.Scheduler.AvgFrameMs)) or 16.7
			local col, subCol, tag
			if dtMs <= 20.0 then
				col    = { r = 76,  g = 225, b = 255 }
				subCol = { r = 165, g = 220, b = 245 }
				tag    = "SMOOTH"
			elseif dtMs <= 33.3 then
				col    = { r = 255, g = 196, b = 64  }
				subCol = { r = 255, g = 215, b = 125 }
				tag    = "SPIKE"
			else
				col    = { r = 255, g = 68,  b = 72  }
				subCol = { r = 255, g = 140, b = 140 }
				tag    = "HEAVY"
			end
			return {
				value     = dtMs,
				valueText = string.format("%.1f", dtMs),
				subText   = string.format("Frame | %s", tag),
				color     = col,
				subColor  = subCol,
			}
		end,
		tooltipSpecFn  = function()
			local dtMs  = (Artemis.Scheduler and tonumber(Artemis.Scheduler.AvgFrameMs)) or 16.7
			local maxMs = (Artemis.Scheduler and tonumber(Artemis.Scheduler.MaxFrameMs)) or dtMs
			local col  = (dtMs <= 20.0 and { r = 76, g = 225, b = 255 }) or (dtMs <= 33.3 and { r = 255, g = 196, b = 64 }) or { r = 255, g = 82, b = 86 }
			local tag  = (dtMs <= 20.0 and "● 快適 (SMOOTH)") or (dtMs <= 33.3 and "▲ スパイク (SPIKE)") or "■ 重い (HEAVY)"
			return {
				title      = "FRAME ms — 1フレーム応答時間監視",
				badge      = tag,
				badgeColor = col,
				accent     = col,
				rows       = {
					{ kind = "note", text = "画面1コマを描くのにかかった時間(ミリ秒)です。数値が小さいほど軽快に動作しています。" },
					{ kind = "section", left = "■ 現在の応答時間 (平均 / 最大スパイク)", right = string.format("%.1f ms / %.1f ms", dtMs, maxMs), rightColor = col },
					{ kind = "kv", left = "60 FPS 安定時の基準値", right = "16.67 ms", rightColor = { r = 175, g = 195, b = 220 } },
					{ kind = "kv", left = "赤ライン (処理落ち・引っかかり検知)", right = "33.3 ms 超", rightColor = { r = 255, g = 96, b = 96 } },
				},
			}
		end,
	})

	-- Gauge 4: ActionGate Queue & Cooldown Load [Optional: OFF by default, 1-click toggleable]
	Mon.RegisterGauge({
		id             = "gate",
		order          = 40,
		unitLabel      = "ACT GATE",
		menuTitle      = "ACT GATE (行動キュー・自動回収待機数: 0〜15)",
		dialTexture    = "ui_gauge_tacho_fps",
		defaultEnabled = false,
		minVal         = 0,
		maxVal         = 15,
		sampleFn       = function()
			local qLen = 0
			local waitSec = 0.0
			if Artemis.ActionGate then
				if type(Artemis.ActionGate.Queue) == "table" then
					qLen = #Artemis.ActionGate.Queue
				end
				local now = (Interface and Interface.TimeSinceLogin) or 0
				local nextAt = tonumber(Artemis.ActionGate.NextActionTime) or 0
				if nextAt > now then
					waitSec = nextAt - now
				end
			end
			local col, subCol, subStr
			if qLen == 0 and waitSec <= 0.05 then
				col    = { r = 72,  g = 248, b = 188 }
				subCol = { r = 155, g = 230, b = 200 }
				subStr = "READY (0.0s)"
			elseif qLen <= 5 then
				col    = { r = 255, g = 205, b = 72  }
				subCol = { r = 255, g = 220, b = 135 }
				subStr = string.format("WAIT %.2fs", waitSec)
			else
				col    = { r = 255, g = 88,  b = 72  }
				subCol = { r = 255, g = 150, b = 140 }
				subStr = string.format("LOOT Q:%d", qLen)
			end
			return {
				value     = qLen + (waitSec > 0 and 1 or 0),
				valueText = string.format("%d", qLen),
				subText   = subStr,
				color     = col,
				subColor  = subCol,
			}
		end,
		tooltipSpecFn  = function()
			local qLen = (Artemis.ActionGate and type(Artemis.ActionGate.Queue) == "table" and #Artemis.ActionGate.Queue) or 0
			local waitSec = 0.0
			if Artemis.ActionGate then
				local now = (Interface and Interface.TimeSinceLogin) or 0
				local nextAt = tonumber(Artemis.ActionGate.NextActionTime) or 0
				if nextAt > now then waitSec = nextAt - now end
			end
			local col = (qLen == 0 and { r = 72, g = 248, b = 188 }) or { r = 255, g = 205, b = 72 }
			return {
				title      = "ACT GATE — 自動回収・行動キュー監視",
				badge      = (qLen == 0) and "● 待機なし (READY)" or string.format("▲ 実行中 (%d件)", qLen),
				badgeColor = col,
				accent     = col,
				rows       = {
					{ kind = "note", text = "一括回収 (Loot All) や連続アイテム移動時に、サーバーの速度制限に引っかからないよう順番に送る待機列です。" },
					{ kind = "section", left = "■ 現在の送信キュー状況" },
					{ kind = "kv", left = "順番待ちアクション数", right = string.format("%d 件", qLen), rightColor = col },
					{ kind = "kv", left = "次の送信までのクールダウン", right = string.format("%.2f 秒", waitSec), rightColor = { r = 205, g = 225, b = 240 } },
				},
			}
		end,
	})

	-- Gauge 5: Lua Console Error & Diagnostic Monitor [Optional: OFF by default, 1-click toggleable]
	Mon.RegisterGauge({
		id             = "err",
		order          = 50,
		unitLabel      = "CONSOLE",
		menuTitle      = "CONSOLE (Luaエラー・システム診断監視)",
		dialTexture    = "ui_gauge_tacho_wd",
		defaultEnabled = false,
		minVal         = 0,
		maxVal         = 10,
		sampleFn       = function()
			local errCnt = (Artemis.Debug and tonumber(Artemis.Debug.ErrorCount)) or 0
			local col, subCol, subStr
			if errCnt == 0 then
				col    = { r = 76,  g = 215, b = 255 }
				subCol = { r = 165, g = 220, b = 245 }
				subStr = "0 ERR | CLEAN"
			else
				col    = { r = 255, g = 72,  b = 76  }
				subCol = { r = 255, g = 145, b = 145 }
				subStr = string.format("ERR:%d (DBLCLK)", errCnt)
			end
			return {
				value     = errCnt,
				valueText = string.format("%d", errCnt),
				subText   = subStr,
				color     = col,
				subColor  = subCol,
			}
		end,
		tooltipSpecFn  = function()
			local errCnt = (Artemis.Debug and tonumber(Artemis.Debug.ErrorCount)) or 0
			local col = (errCnt == 0) and { r = 76, g = 215, b = 255 } or { r = 255, g = 82, b = 86 }
			return {
				title      = "CONSOLE — Luaエラー・診断監視",
				badge      = (errCnt == 0) and "● 正常 (CLEAN)" or string.format("■ エラー %d件", errCnt),
				badgeColor = col,
				accent     = col,
				rows       = {
					{ kind = "note", text = "UI内部で発生したスクリプトエラーの件数を監視します。" },
					{ kind = "kv", left = "検出された Lua エラー数", right = string.format("%d 件", errCnt), rightColor = col },
					{ kind = "divider" },
					{ kind = "note", text = "● ダブルクリック : デバッグコンソール画面を開閉", color = { r = 165, g = 210, b = 250 } },
				},
			}
		end,
		onDblClick     = function()
			if Artemis.Debug and Artemis.Debug.ToggleConsole then
				Artemis.Debug.ToggleConsole()
			end
		end,
	})
end

----------------------------------------------------------------
-- 4. Window Creation, Dynamic Pod Layout & 3D Icon Header Bar
----------------------------------------------------------------
function Mon.CreateHeaderIconBtn(btnName, clickFn, overFn, overEndFn, rClickFn)
	local win = Mon.WindowName
	if not DoesWindowNameExist(btnName) then
		CreateWindowFromTemplate(btnName, "ArtemisHeaderIconButtonTemplate", win)
	end
	WindowSetDimensions(btnName, 22, 19)
	if DoesWindowNameExist(btnName .. "Label") then
		LabelSetText(btnName .. "Label", L"")
		WindowSetShowing(btnName .. "Label", false)
	end
	if DoesWindowNameExist(btnName .. "Icon") then
		DynamicImageSetTextureDimensions(btnName .. "Icon", 64, 64)
		DynamicImageSetTextureScale(btnName .. "Icon", 1.0)
		WindowSetDimensions(btnName .. "Icon", 16, 16)
		WindowSetShowing(btnName .. "Icon", true)
	end
	if Artemis.UI and Artemis.UI.Buttons then
		Artemis.UI.Buttons[btnName] = {
			name            = btnName,
			parentWindow    = win,
			rootWindow      = win,
			isIconButton    = true,
			hasCustomBg     = true,
			hasCustomBorder = true,
			iconSize        = 16,
			iconSourceSize  = 64,
			style           = "default",
			bg              = { r = 24, g = 34, b = 48, a = 0.92 },
			border          = { r = 70, g = 92, b = 120, a = 0.95 },
			hoverBg         = { r = 42, g = 64, b = 96, a = 0.98 },
			hoverBorder     = { r = 255, g = 255, b = 255, a = 1.0 },
			onClick         = clickFn,
			onRClick        = rClickFn or function() Mon.OpenContextMenu() end,
			onHover         = overFn,
			onHoverEnd      = overEndFn,
		}
	end
end

function Mon.Initialize()
	Mon.RegisterBuiltInGauges()

	local UI = Artemis.UI
	local win = Mon.WindowName

	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
	if Mon.TooltipWindowName and DoesWindowNameExist(Mon.TooltipWindowName) then
		DestroyWindow(Mon.TooltipWindowName)
	end
	Mon.ActiveTooltipPod  = nil
	Mon.ActiveTooltipSpec = nil

	local isVis = Mon.LoadBool(Mon.VISIBLE_KEY, false)
	local isLocked = Mon.LoadBool(Mon.POS_LOCK_KEY, false)

	UI.CreateWindow({
		name           = win,
		width          = 282,
		height         = 186,
		point          = "topleft",
		x              = 12,
		y              = 200,
		visible        = isVis,
		movable        = not isLocked,
		savePos        = true,
		onRClick       = function() Mon.OpenContextMenu() end,
		onMouseOver    = function()
			Mon.IsMouseOverCluster = true
			Mon.ApplyHeaderVisibility()
		end,
		onMouseOverEnd = function()
			Mon.IsMouseOverCluster = false
			Mon.ApplyHeaderVisibility()
		end,
		isScaleLocked = function()
			return Mon.LoadBool(Mon.POS_LOCK_KEY, false) == true
		end,
		onCtrlWheel = function(_, delta)
			local nextPct = UI.StepChoiceValue(Mon.GetSavedScalePct(), Mon.SCALE_CHOICES, delta)
			if nextPct then
				Mon.ApplyScale(nextPct)
			end
		end,
	})

	-- Register in SnapUtils so the system monitor gump snaps cleanly to HUD / Bags / Viewport
	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[win] = true
	end

	-- Create Compact Header Title
	UI.CreateLabel(win, win .. "Title", {
		text      = "SYSTEM",
		x         = 8,
		y         = 4,
		width     = 90,
		height    = 18,
		font      = "UO_GoldButtonText",
		fontScale = 0.72,
		color     = { r = 240, g = 210, b = 120 },
	})

	-- 1. [Add Gauge] 3D Icon Button (ui_icon_sysmon_add)
	Mon.CreateHeaderIconBtn(
		win .. "BtnAddGauge",
		function() Mon.OpenContextMenu() end,
		function() Mon.OnAddGaugeMouseOver() end,
		function() Mon.OnHeaderBtnMouseOverEnd() end
	)

	-- 2. [Layout Switch] 3D Icon Button (ui_icon_sysmon_layout)
	Mon.CreateHeaderIconBtn(
		win .. "BtnLayout",
		function() Mon.ToggleLayoutMode() end,
		function() Mon.OnLayoutMouseOver() end,
		function() Mon.OnHeaderBtnMouseOverEnd() end
	)

	-- 3. [Frame & Transparency Toggle] 3D Icon Button (ui_icon_sysmon_frame)
	Mon.CreateHeaderIconBtn(
		win .. "BtnFrame",
		function() Mon.ToggleFramelessMode() end,
		function() Mon.OnFrameMouseOver() end,
		function() Mon.OnHeaderBtnMouseOverEnd() end,
		function() Mon.OpenOpacityQuickMenu() end
	)

	-- 4. [Position Lock] 3D Icon Button (ui_icon_pos_locked / ui_icon_pos_unlocked)
	Mon.CreateHeaderIconBtn(
		win .. "BtnPosLock",
		function() Mon.TogglePosLock() end,
		function() Mon.OnPosLockMouseOver() end,
		function() Mon.OnHeaderBtnMouseOverEnd() end
	)

	-- 5. [Close] 3D Icon Button (ui_icon_sysmon_close)
	Mon.CreateHeaderIconBtn(
		win .. "BtnClose",
		function() Mon.OnCloseClick() end,
		function() Mon.OnCloseMouseOver() end,
		function() Mon.OnHeaderBtnMouseOverEnd() end
	)

	Mon.RebuildClusterLayout()
	Mon.ApplyScale(Mon.GetSavedScalePct())
	Mon.UpdateNow(true)

	-- Register FastTick (50ms / 20Hz) for smooth needle sweep & live telemetry
	if Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("SystemMonitorTach", "fast", Mon.OnFastTick)
	end

	-- Register SettingsMenu integration if available
	if Artemis.Settings and Artemis.Settings.RegisterModule then
		Artemis.Settings.RegisterModule("SystemMonitor", {
			title = "システム監視モニター (FPS / WD)",
			order = 6,
		}, {
			{
				key      = "ShowTachometer",
				label    = "システム監視ガンプを表示",
				desc     = "FPS・WD(メモリ保持数)等を3Dアナログ＆デジタルメーターでリアルタイム監視します",
				type     = "boolean",
				default  = Mon.LoadBool(Mon.VISIBLE_KEY, false),
				onChange = function(val)
					Mon.SetVisible(val == true)
				end,
			},
			{
				key      = "FramelessMode",
				label    = "枠なしフローティング計器モード",
				desc     = "外枠パネルを隠し、3Dメーター計器のみを画面上に浮かべて表示します",
				type     = "boolean",
				default  = Mon.LoadBool(Mon.FRAMELESS_KEY, false),
				onChange = function(val)
					Mon.SaveBool(Mon.FRAMELESS_KEY, val == true)
					Mon.RebuildClusterLayout()
				end,
			},
		})
	end
end

function Mon.EnsurePodCreated(gaugeSpec)
	local win = Mon.WindowName
	local podName = win .. "Pod_" .. gaugeSpec.id
	if not DoesWindowNameExist(podName) then
		CreateWindowFromTemplate(podName, "ArtemisTachometerPodTemplate", win)
	end
	Mon.PodByWindow[podName] = gaugeSpec.id

	local st = Mon.PodState[gaugeSpec.id]
	if not st then
		st = {
			podName       = podName,
			currentRatio  = 0.0,
			targetRatio   = 0.0,
			lastFrameIdx  = -1,
			lastValueText = "",
			lastSubText   = "",
			lastUnitText  = "",
			lastR         = -1,
			lastG         = -1,
			lastB         = -1,
		}
		Mon.PodState[gaugeSpec.id] = st
	else
		st.podName = podName
	end

	-- Configure 2-Layer Dial Textures (128x128 1:1):
	--   DialBG = Circular interior dark background disc (transparent/hidden when BG opacity is 0%)
	--   Dial   = 100% Opaque 3D metallic bezel, colored scale ticks/arcs, center cap & LCD border
	local baseTex = gaugeSpec.dialTexture or "ui_gauge_tacho_fps"
	local ringTex = gaugeSpec.dialRingTexture
	if not ringTex then
		if baseTex == "ui_gauge_tacho_wd" then
			ringTex = "ui_gauge_tacho_wd_ring"
		elseif baseTex == "ui_gauge_tacho_va" then
			ringTex = "ui_gauge_tacho_va_ring"
		elseif baseTex == "ui_gauge_tacho_fps" then
			ringTex = "ui_gauge_tacho_fps_ring"
		else
			ringTex = baseTex
		end
	end
	if DoesWindowNameExist(podName .. "DialBG") then
		DynamicImageSetTextureDimensions(podName .. "DialBG", Mon.CELL_PX, Mon.CELL_PX)
		DynamicImageSetTextureScale(podName .. "DialBG", 1.0)
		DynamicImageSetTexture(podName .. "DialBG", baseTex, 0, 0)
	end
	if DoesWindowNameExist(podName .. "Dial") then
		DynamicImageSetTextureDimensions(podName .. "Dial", Mon.CELL_PX, Mon.CELL_PX)
		DynamicImageSetTextureScale(podName .. "Dial", 1.0)
		DynamicImageSetTexture(podName .. "Dial", ringTex, 0, 0)
		WindowSetAlpha(podName .. "Dial", 1.0)
	end

	-- Configure Needle Atlas Slice (128x128 1:1)
	if DoesWindowNameExist(podName .. "Needle") then
		DynamicImageSetTextureDimensions(podName .. "Needle", Mon.CELL_PX, Mon.CELL_PX)
		DynamicImageSetTextureScale(podName .. "Needle", 1.0)
	end

	-- Set Unit Label inside upper dial
	local uStr = W(gaugeSpec.unitLabel or string.upper(gaugeSpec.id))
	if DoesWindowNameExist(podName .. "UnitShadow") then
		LabelSetText(podName .. "UnitShadow", uStr)
		LabelSetTextColor(podName .. "UnitShadow", 0, 0, 0)
	end
	if DoesWindowNameExist(podName .. "UnitText") then
		LabelSetText(podName .. "UnitText", uStr)
		LabelSetTextColor(podName .. "UnitText", 185, 215, 245)
	end

	return podName
end

function Mon.RebuildClusterLayout()
	local win = Mon.WindowName
	if not DoesWindowNameExist(win) then return end

	local layout    = Mon.LoadStr(Mon.LAYOUT_KEY, "horiz")
	local frameless = Mon.LoadBool(Mon.FRAMELESS_KEY, false)
	local isLocked  = Mon.LoadBool(Mon.POS_LOCK_KEY, false)

	local activeSpecs = {}
	for i = 1, #Mon.Gauges do
		local g = Mon.Gauges[i]
		local podName = Mon.EnsurePodCreated(g)
		if Mon.IsGaugeEnabled(g.id) then
			table.insert(activeSpecs, g)
			WindowSetShowing(podName, true)
		else
			WindowSetShowing(podName, false)
		end
	end

	local count = math.max(1, #activeSpecs)
	local totalW, totalH
	if layout == "vert" then
		totalW = Mon.PAD_X * 2 + Mon.POD_W
		totalH = Mon.HEADER_H + Mon.PAD_Y + count * Mon.POD_H + (count - 1) * Mon.POD_GAP + Mon.PAD_Y
	else
		totalW = Mon.PAD_X * 2 + count * Mon.POD_W + (count - 1) * Mon.POD_GAP
		totalH = Mon.HEADER_H + Mon.PAD_Y + Mon.POD_H + Mon.PAD_Y
	end

	-- Ensure minimum width for header icon buttons when 1 pod is shown in vertical mode
	local winW = math.max(144, totalW)
	local winH = totalH
	WindowSetDimensions(win, winW, winH)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].width  = winW
		Artemis.UI.Windows[win].height = winH
	end

	-- Position each active pod
	local T       = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local cardBdr = T.CardBorder or { r = 46, g = 62, b = 86 }
	local cardBg  = T.GaugeBG    or T.SlotBG or { r = 12, g = 16, b = 24 }
	local txAcc   = T.IsLightTheme and { r = 238, g = 212, b = 152 } or (T.TextAccent or { r = 185, g = 215, b = 245 })
	for idx, g in ipairs(activeSpecs) do
		local podName = win .. "Pod_" .. g.id
		local px, py
		if layout == "vert" then
			px = math.floor((winW - Mon.POD_W) * 0.5)
			py = Mon.HEADER_H + Mon.PAD_Y + (idx - 1) * (Mon.POD_H + Mon.POD_GAP)
		else
			px = Mon.PAD_X + (idx - 1) * (Mon.POD_W + Mon.POD_GAP)
			py = Mon.HEADER_H + Mon.PAD_Y
		end
		WindowClearAnchors(podName)
		WindowAddAnchor(podName, "topleft", win, "topleft", px, py)

		-- Style Pod Card Backing (hidden in frameless mode); UnitText & SubText sit on dark GaugeBG
		if DoesWindowNameExist(podName .. "CardBorder") then
			WindowSetShowing(podName .. "CardBorder", not frameless)
			WindowSetTintColor(podName .. "CardBorder", cardBdr.r, cardBdr.g, cardBdr.b)
		end
		if DoesWindowNameExist(podName .. "CardBG") then
			WindowSetShowing(podName .. "CardBG", not frameless)
			WindowSetTintColor(podName .. "CardBG", cardBg.r, cardBg.g, cardBg.b)
		end
		if DoesWindowNameExist(podName .. "UnitText") then
			LabelSetTextColor(podName .. "UnitText", txAcc.r, txAcc.g, txAcc.b)
		end
	end

	-- Position All 5 3D Icon Header Buttons from Right to Left
	local rightX = winW - 4
	local btnOrder = { "BtnClose", "BtnPosLock", "BtnFrame", "BtnLayout", "BtnAddGauge" }
	for _, bSuffix in ipairs(btnOrder) do
		local bName = win .. bSuffix
		if DoesWindowNameExist(bName) then
			rightX = rightX - 22
			WindowClearAnchors(bName)
			WindowAddAnchor(bName, "topleft", win, "topleft", rightX, 3)
			rightX = rightX - 2
		end
	end
	if DoesWindowNameExist(win .. "Title") then
		WindowSetShowing(win .. "Title", rightX >= 60 and not frameless)
	end

	-- Update All 5 Header Icon Button Visuals, Scale & Opacity
	Mon.UpdateHeaderIconsVisual(isLocked, layout, frameless)
	Mon.ApplyScale(Mon.GetSavedScalePct(), true)
	Mon.ApplyHeaderVisibility()
	if Mon.ActiveTooltipPod then
		Mon.RefreshActiveTooltip()
	end
end

function Mon.StyleHeaderIconButton(btn, iconTex, bgR, bgG, bgB, bdrR, bdrG, bdrB)
	if not DoesWindowNameExist(btn) then return end
	if DoesWindowNameExist(btn .. "Icon") then
		DynamicImageSetTexture(btn .. "Icon", iconTex, 0, 0)
		DynamicImageSetTextureDimensions(btn .. "Icon", 64, 64)
		DynamicImageSetTextureScale(btn .. "Icon", 1.0)
		WindowSetDimensions(btn .. "Icon", 16, 16)
		WindowSetTintColor(btn .. "Icon", 255, 255, 255)
		WindowSetAlpha(btn .. "Icon", 1.0)
		WindowSetShowing(btn .. "Icon", true)
	end
	if DoesWindowNameExist(btn .. "BG") then
		WindowSetTintColor(btn .. "BG", bgR, bgG, bgB)
		WindowSetAlpha(btn .. "BG", 0.92)
	end
	if DoesWindowNameExist(btn .. "Border") then
		WindowSetTintColor(btn .. "Border", bdrR, bdrG, bdrB)
		WindowSetAlpha(btn .. "Border", 0.95)
	end
	if Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[btn] then
		Artemis.UI.Buttons[btn].icon   = iconTex
		Artemis.UI.Buttons[btn].bg     = { r = bgR, g = bgG, b = bgB, a = 0.92 }
		Artemis.UI.Buttons[btn].border = { r = bdrR, g = bdrG, b = bdrB, a = 0.95 }
	end
end

function Mon.UpdateHeaderIconsVisual(isLocked, layout, frameless)
	local win = Mon.WindowName
	if not DoesWindowNameExist(win) then return end

	if isLocked == nil then isLocked = Mon.LoadBool(Mon.POS_LOCK_KEY, false) end
	if layout == nil then layout = Mon.LoadStr(Mon.LAYOUT_KEY, "horiz") end
	if frameless == nil then frameless = Mon.LoadBool(Mon.FRAMELESS_KEY, false) end

	if Artemis.UI and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].movable = not isLocked
	end
	WindowSetMovable(win, not isLocked and not (Artemis and Artemis.UILock))

	local T      = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local btnBg  = T.BtnNormalBG      or { r = 24, g = 34, b = 48 }
	local btnBdr = T.BtnNormalBorder  or { r = 70, g = 92, b = 120 }
	local priBg  = T.BtnPrimaryBG     or { r = 20, g = 42, b = 64 }
	local priBdr = T.BtnPrimaryBorder or { r = 64, g = 155, b = 220 }

	-- 1. Add Gauge Button (Primary Theme Accent)
	Mon.StyleHeaderIconButton(
		win .. "BtnAddGauge",
		"ui_icon_sysmon_add",
		priBg.r, priBg.g, priBg.b,
		priBdr.r, priBdr.g, priBdr.b
	)

	-- 2. Layout Button (Highlights when in Vertical Mode)
	if layout == "vert" then
		Mon.StyleHeaderIconButton(
			win .. "BtnLayout",
			"ui_icon_sysmon_layout",
			priBg.r, priBg.g, priBg.b,
			priBdr.r, priBdr.g, priBdr.b
		)
	else
		Mon.StyleHeaderIconButton(
			win .. "BtnLayout",
			"ui_icon_sysmon_layout",
			btnBg.r, btnBg.g, btnBg.b,
			btnBdr.r, btnBdr.g, btnBdr.b
		)
	end

	-- 3. Frame Button (Highlights in Gold when Frameless Floating Mode is ON)
	if frameless then
		Mon.StyleHeaderIconButton(
			win .. "BtnFrame",
			"ui_icon_sysmon_frame",
			82, 58, 16,
			240, 190, 68
		)
	else
		Mon.StyleHeaderIconButton(
			win .. "BtnFrame",
			"ui_icon_sysmon_frame",
			btnBg.r, btnBg.g, btnBg.b,
			btnBdr.r, btnBdr.g, btnBdr.b
		)
	end

	-- 4. Position Lock Button (Gold when Locked, Theme Normal when Unlocked)
	if isLocked then
		Mon.StyleHeaderIconButton(
			win .. "BtnPosLock",
			"ui_icon_pos_locked",
			96, 68, 16,
			245, 196, 72
		)
	else
		Mon.StyleHeaderIconButton(
			win .. "BtnPosLock",
			"ui_icon_pos_unlocked",
			btnBg.r, btnBg.g, btnBg.b,
			btnBdr.r, btnBdr.g, btnBdr.b
		)
	end

	-- 5. Close Button (Crimson Accent)
	Mon.StyleHeaderIconButton(
		win .. "BtnClose",
		"ui_icon_sysmon_close",
		52, 20, 24,
		175, 68, 76
	)
end

function Mon.UpdatePosLockVisual(isLocked)
	Mon.UpdateHeaderIconsVisual(isLocked, nil, nil)
end

function Mon.GetSavedOpacityPct()
	local raw = tonumber(Mon.LoadNum(Mon.OPACITY_KEY, -1))
	if raw == nil or raw < 0 then
		return -1
	end
	local pct = math.floor(raw + 0.5)
	if pct < 0 then pct = 0 end
	if pct > 100 then pct = 100 end
	return pct
end

function Mon.GetEffectiveOpacity()
	local savedPct  = Mon.GetSavedOpacityPct()
	local frameless = Mon.LoadBool(Mon.FRAMELESS_KEY, false)
	local themeBgA  = (Artemis and Artemis.Theme and tonumber(Artemis.Theme.BgOpacity)) or 0.92

	local dialBgAlpha, panelAlpha
	if savedPct >= 0 then
		dialBgAlpha = math.max(0.0, math.min(1.0, savedPct / 100.0))
		panelAlpha  = (frameless or savedPct == 0) and 0.0 or dialBgAlpha
	else
		if frameless then
			dialBgAlpha = 0.0
			panelAlpha  = 0.0
		else
			panelAlpha  = math.max(0.0, math.min(1.0, themeBgA))
			dialBgAlpha = (themeBgA >= 0.90) and 1.00 or math.max(0.0, (themeBgA - 0.35) / 0.55)
		end
	end
	return dialBgAlpha, panelAlpha, savedPct
end

function Mon.SetOpacityPct(pct)
	local n = tonumber(pct)
	local clean
	if n == nil or n < 0 then
		clean = -1
	else
		clean = math.max(0, math.min(100, math.floor(n + 0.5)))
	end
	Mon.SaveNum(Mon.OPACITY_KEY, clean)
	Mon.RebuildClusterLayout()
	if Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI
		and DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function Mon.ApplyHeaderVisibility()
	local win = Mon.WindowName
	if not DoesWindowNameExist(win) then return end
	local frameless = Mon.LoadBool(Mon.FRAMELESS_KEY, false)
	local T         = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local dialBgAlpha, panelAlpha = Mon.GetEffectiveOpacity()
	local showOuterPanel = (not frameless) and (panelAlpha > 0.01)

	if DoesWindowNameExist(win .. "Border") then
		WindowSetShowing(win .. "Border", showOuterPanel)
		if showOuterPanel then
			WindowSetAlpha(win .. "Border", math.min(0.95, panelAlpha * 1.05))
		end
	end
	if DoesWindowNameExist(win .. "BG") then
		WindowSetShowing(win .. "BG", showOuterPanel)
		if showOuterPanel then
			WindowSetAlpha(win .. "BG", panelAlpha)
			if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
				Artemis.Theme.ApplyStripe(win .. "BG", 1.0, panelAlpha)
			end
		elseif DoesWindowNameExist(win .. "BGStripe") then
			WindowSetShowing(win .. "BGStripe", false)
		end
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetShowing(win .. "Accent", showOuterPanel)
		if showOuterPanel then
			WindowSetAlpha(win .. "Accent", math.min(1.0, panelAlpha * 1.15))
		end
	end
	if DoesWindowNameExist(win .. "Title") then
		local showTitle = WindowGetShowing(win .. "Title") and showOuterPanel
		WindowSetShowing(win .. "Title", showTitle)
		if showTitle and WindowSetFontAlpha then
			WindowSetFontAlpha(win .. "Title", 1.0)
		end
	end

	-- Keep the meter itself (3D bezel, colored ticks/arcs, needle, and numbers) 100% crisp & opaque;
	-- apply transparency ONLY to the circular interior background (DialBG) and outer card backing!
	local showDialBg = (dialBgAlpha > 0.01)
	for i = 1, #Mon.Gauges do
		local podName = win .. "Pod_" .. Mon.Gauges[i].id
		if DoesWindowNameExist(podName) then
			if DoesWindowNameExist(podName .. "DialBG") then
				WindowSetShowing(podName .. "DialBG", showDialBg)
				if showDialBg then
					WindowSetAlpha(podName .. "DialBG", dialBgAlpha)
				end
			end
			if DoesWindowNameExist(podName .. "Dial") then
				WindowSetAlpha(podName .. "Dial", 1.0)
			end
			if DoesWindowNameExist(podName .. "Needle") then
				WindowSetAlpha(podName .. "Needle", 1.0)
			end
			if DoesWindowNameExist(podName .. "CardBorder") then
				WindowSetShowing(podName .. "CardBorder", showOuterPanel)
				if showOuterPanel then
					WindowSetAlpha(podName .. "CardBorder", math.min(0.88, panelAlpha))
				end
			end
			if DoesWindowNameExist(podName .. "CardBG") then
				WindowSetShowing(podName .. "CardBG", showOuterPanel)
				if showOuterPanel then
					WindowSetAlpha(podName .. "CardBG", panelAlpha * (T.IsLightTheme and 0.90 or 0.85))
				end
			end
			if WindowSetFontAlpha then
				for _, lblSfx in ipairs({ "UnitText", "ValueText", "SubText", "UnitShadow", "ValueShadow", "SubShadow" }) do
					if DoesWindowNameExist(podName .. lblSfx) then
						WindowSetFontAlpha(podName .. lblSfx, 1.0)
					end
				end
			end
		end
	end

	local hdrBtns = { "BtnAddGauge", "BtnLayout", "BtnFrame", "BtnPosLock", "BtnClose" }
	for _, b in ipairs(hdrBtns) do
		local bName = win .. b
		if DoesWindowNameExist(bName) then
			WindowSetShowing(bName, true)
			if DoesWindowNameExist(bName .. "BG") then
				WindowSetAlpha(bName .. "BG", 0.92)
			end
			if DoesWindowNameExist(bName .. "Border") then
				WindowSetAlpha(bName .. "Border", 0.95)
			end
			if DoesWindowNameExist(bName .. "Icon") then
				WindowSetAlpha(bName .. "Icon", 1.0)
			end
		end
	end
end

----------------------------------------------------------------
-- 5. Real-Time Needle Animation & Telemetry Update (FastTick)
----------------------------------------------------------------
function Mon.SetNeedleFrame(podName, st, frameIdx, colR, colG, colB)
	local needleWin = podName .. "Needle"
	if not DoesWindowNameExist(needleWin) then return end

	frameIdx = math.max(0, math.min(Mon.ATLAS_FRAMES - 1, math.floor(frameIdx + 0.5)))
	if st.lastFrameIdx ~= frameIdx then
		st.lastFrameIdx = frameIdx
		local col = frameIdx % Mon.ATLAS_COLS
		local row = math.floor(frameIdx / Mon.ATLAS_COLS)
		DynamicImageSetTexture(needleWin, "ui_gauge_needle_atlas", col * Mon.CELL_PX, row * Mon.CELL_PX)
	end

	colR = tonumber(colR) or 72
	colG = tonumber(colG) or 240
	colB = tonumber(colB) or 200
	if st.lastR ~= colR or st.lastG ~= colG or st.lastB ~= colB then
		st.lastR, st.lastG, st.lastB = colR, colG, colB
		WindowSetTintColor(needleWin, colR, colG, colB)
	end
end

function Mon.UpdateNow(instantNeedle)
	local win = Mon.WindowName
	if not DoesWindowNameExist(win) or not WindowGetShowing(win) then
		return
	end

	for i = 1, #Mon.Gauges do
		local g = Mon.Gauges[i]
		if Mon.IsGaugeEnabled(g.id) and type(g.sampleFn) == "function" then
			local st = Mon.PodState[g.id]
			if st and DoesWindowNameExist(st.podName) then
				local ok, sample = pcall(g.sampleFn)
				if ok and type(sample) == "table" then
					local rawVal = tonumber(sample.value) or 0
					local span = math.max(0.001, (g.maxVal or 100) - (g.minVal or 0))
					local targetRatio = math.max(0.0, math.min(1.0, (rawVal - (g.minVal or 0)) / span))
					st.targetRatio = targetRatio

					if instantNeedle then
						st.currentRatio = targetRatio
					else
						-- Smooth stepper-motor needle damping
						st.currentRatio = st.currentRatio + (targetRatio - st.currentRatio) * 0.38
						if math.abs(targetRatio - st.currentRatio) < 0.004 then
							st.currentRatio = targetRatio
						end
					end

					local frameIdx = st.currentRatio * (Mon.ATLAS_FRAMES - 1)
					local c = sample.color or { r = 72, g = 240, b = 200 }
					Mon.SetNeedleFrame(st.podName, st, frameIdx, c.r, c.g, c.b)

					-- Update 6:00 Digital LCD Value Text (Dirty-Checked)
					local valStr = tostring(sample.valueText or rawVal)
					if st.lastValueText ~= valStr then
						st.lastValueText = valStr
						local wVal = W(valStr)
						if DoesWindowNameExist(st.podName .. "ValueShadow") then
							LabelSetText(st.podName .. "ValueShadow", wVal)
						end
						if DoesWindowNameExist(st.podName .. "ValueText") then
							LabelSetText(st.podName .. "ValueText", wVal)
						end
					end
					local vr, vg, vb = c.r or 120, c.g or 245, c.b or 255
					if (st.lastVR ~= vr or st.lastVG ~= vg or st.lastVB ~= vb) and DoesWindowNameExist(st.podName .. "ValueText") then
						st.lastVR, st.lastVG, st.lastVB = vr, vg, vb
						LabelSetTextColor(st.podName .. "ValueText", vr, vg, vb)
					end

					-- Update Bottom Sub-Telemetry Text (Dirty-Checked)
					local subStr = tostring(sample.subText or "")
					if st.lastSubText ~= subStr then
						st.lastSubText = subStr
						local wSub = W(subStr)
						if DoesWindowNameExist(st.podName .. "SubShadow") then
							LabelSetText(st.podName .. "SubShadow", wSub)
						end
						if DoesWindowNameExist(st.podName .. "SubText") then
							LabelSetText(st.podName .. "SubText", wSub)
						end
					end
					if sample.subColor and DoesWindowNameExist(st.podName .. "SubText") then
						local sr, sg, sb = sample.subColor.r or 175, sample.subColor.g or 195, sample.subColor.b or 220
						if st.lastSR ~= sr or st.lastSG ~= sg or st.lastSB ~= sb then
							st.lastSR, st.lastSG, st.lastSB = sr, sg, sb
							LabelSetTextColor(st.podName .. "SubText", sr, sg, sb)
						end
					end
				end
			end
		end
	end
end

function Mon.OnFastTick(dt)
	if Artemis.Scheduler and tonumber(Artemis.Scheduler.AvgFrameMs) then
		Mon.SmoothedDeltaMs = tonumber(Artemis.Scheduler.AvgFrameMs)
	end
	Mon._vaTeleElapsed = (Mon._vaTeleElapsed or 999.0) + math.min(0.25, math.max(0.01, tonumber(dt) or ((tonumber(Mon.SmoothedDeltaMs) or 50.0) * 0.001)))
	Mon.UpdateNow(false)

	if Mon.ActiveTooltipPod then
		if not DoesWindowNameExist(Mon.WindowName) or not WindowGetShowing(Mon.WindowName) then
			Mon.HideStructuredTooltip()
		else
			local overWin = SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name or ""
			if overWin ~= "" and string.find(overWin, Mon.WindowName, 1, true) ~= 1 then
				Mon.HideStructuredTooltip()
			else
				local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
				if (now - (Mon.LastTooltipRefreshAt or 0)) >= 0.40 then
					Mon.RefreshActiveTooltip()
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 6. Interactive Handlers, Wide Telemetry Tooltip, Scale & Menu
----------------------------------------------------------------
Mon.TooltipWindowName  = "ArtemisSysMonTooltip"
Mon.TIP_W              = 544
Mon.TIP_MAX_ROWS       = 18
Mon.ActiveTooltipPod   = nil
Mon.ActiveTooltipSpec  = nil
Mon.LastTooltipRefreshAt = 0

function Mon.EnsureTooltipWindow()
	local UI = Artemis.UI
	local tipWin = Mon.TooltipWindowName
	if DoesWindowNameExist(tipWin) then
		return tipWin
	end

	CreateWindowFromTemplate(tipWin, "ArtemisTelemetryTooltipTemplate", "Root")
	WindowSetDimensions(tipWin, Mon.TIP_W, 260)
	UI.ApplyStyle(tipWin .. "Border",     { r = 74,  g = 112, b = 156, a = 0.98 })
	UI.ApplyStyle(tipWin .. "BG",         { r = 10,  g = 14,  b = 22,  a = 0.96 })
	UI.ApplyStyle(tipWin .. "HeaderBG",   { r = 18,  g = 28,  b = 44,  a = 0.96 })
	UI.ApplyStyle(tipWin .. "HeaderLine", { r = 68,  g = 175, b = 235, a = 0.95 })

	UI.CreateLabel(tipWin, tipWin .. "Title", {
		text      = "",
		x         = 14,
		y         = 7,
		width     = 346,
		height    = 20,
		align     = "left",
		wordWrap  = false,
		fontScale = 0.84,
		color     = { r = 245, g = 222, b = 145 },
	})
	UI.CreateLabel(tipWin, tipWin .. "Badge", {
		text      = "",
		x         = 362,
		y         = 7,
		width     = 168,
		height    = 20,
		align     = "right",
		wordWrap  = false,
		fontScale = 0.80,
		color     = { r = 76, g = 210, b = 255 },
	})

	for i = 1, Mon.TIP_MAX_ROWS do
		local rPrefix = tipWin .. "Row" .. i
		CreateWindowFromTemplate(rPrefix .. "SecBG", "ArtemisOverlayRectTemplate", tipWin)
		WindowSetDimensions(rPrefix .. "SecBG", Mon.TIP_W - 20, 22)
		UI.ApplyStyle(rPrefix .. "SecBG", { r = 22, g = 34, b = 52, a = 0.90 })
		WindowSetShowing(rPrefix .. "SecBG", false)

		UI.CreateDivider(tipWin, rPrefix .. "Line", {
			x      = 12,
			y      = 0,
			width  = Mon.TIP_W - 24,
			height = 1,
			color  = { r = 54, g = 74, b = 102, a = 0.85 },
		})
		WindowSetShowing(rPrefix .. "Line", false)

		UI.CreateLabel(tipWin, rPrefix .. "Left", {
			text      = "",
			x         = 16,
			y         = 0,
			width     = Mon.TIP_W - 32,
			height    = 20,
			align     = "left",
			wordWrap  = true,
			fontScale = 0.80,
			color     = { r = 215, g = 226, b = 240 },
		})
		WindowSetShowing(rPrefix .. "Left", false)

		UI.CreateLabel(tipWin, rPrefix .. "Right", {
			text      = "",
			x         = 334,
			y         = 0,
			width     = 196,
			height    = 20,
			align     = "right",
			wordWrap  = false,
			fontScale = 0.83,
			color     = { r = 240, g = 246, b = 255 },
		})
		WindowSetShowing(rPrefix .. "Right", false)
	end

	WindowSetShowing(tipWin, false)
	return tipWin
end

function Mon.HideStructuredTooltip()
	Mon.ActiveTooltipPod  = nil
	Mon.ActiveTooltipSpec = nil
	if DoesWindowNameExist(Mon.TooltipWindowName) then
		WindowSetShowing(Mon.TooltipWindowName, false)
	end
end

function Mon.AnchorStructuredTooltip(podName, tipW, tipH)
	local tipWin = Mon.TooltipWindowName
	if not DoesWindowNameExist(tipWin) or not DoesWindowNameExist(podName) then
		return
	end
	local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local screenW = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x and SystemData.screenResolution.x > 100)
		and (SystemData.screenResolution.x / scale) or 1920
	local screenH = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y and SystemData.screenResolution.y > 100)
		and (SystemData.screenResolution.y / scale) or 1080

	local sx, sy = WindowGetScreenPosition(podName)
	local pw, ph = WindowGetDimensions(podName)
	local podScale = WindowGetScale(podName) or scale
	local uiPodX = (tonumber(sx) or 100) / scale
	local uiPodY = (tonumber(sy) or 200) / scale
	local uiPodW = ((tonumber(pw) or Mon.POD_W) * (podScale / scale))
	local uiPodH = ((tonumber(ph) or Mon.POD_H) * (podScale / scale))

	local tx = uiPodX
	if tx + tipW > screenW - 10 then
		tx = math.max(10, screenW - tipW - 10)
	end
	if tx < 10 then tx = 10 end

	-- Prefer opening above the gauge when near bottom half of screen; otherwise below
	local ty = uiPodY - tipH - 8
	if ty < 10 then
		ty = uiPodY + uiPodH + 8
	end
	if ty + tipH > screenH - 10 then
		ty = math.max(10, screenH - tipH - 10)
	end

	WindowClearAnchors(tipWin)
	WindowAddAnchor(tipWin, "topleft", "Root", "topleft", math.floor(tx + 0.5), math.floor(ty + 0.5))
end

function Mon.RenderStructuredTooltip(podName, data)
	if type(data) ~= "table" then return end
	local UI = Artemis.UI
	local tipWin = Mon.EnsureTooltipWindow()
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0

	local accent = data.accent or { r = 76, g = 210, b = 255 }
	UI.ApplyStyle(tipWin .. "Border",     { r = math.min(255, math.floor(accent.r * 0.55 + 32)), g = math.min(255, math.floor(accent.g * 0.55 + 42)), b = math.min(255, math.floor(accent.b * 0.55 + 58)), a = 0.98 })
	UI.ApplyStyle(tipWin .. "HeaderLine", { r = accent.r, g = accent.g, b = accent.b, a = 0.95 })

	LabelSetText(tipWin .. "Title", W(data.title or ""))
	UI.ApplyTextColor(tipWin .. "Title", data.titleColor or { r = 245, g = 224, b = 150 })

	LabelSetText(tipWin .. "Badge", W(data.badge or ""))
	UI.ApplyTextColor(tipWin .. "Badge", data.badgeColor or accent)

	local curY = 38
	local rows = data.rows or {}
	local count = math.min(#rows, Mon.TIP_MAX_ROWS)

	for i = 1, Mon.TIP_MAX_ROWS do
		local rPrefix  = tipWin .. "Row" .. i
		local secBG    = rPrefix .. "SecBG"
		local lineWin  = rPrefix .. "Line"
		local leftLbl  = rPrefix .. "Left"
		local rightLbl = rPrefix .. "Right"

		if i <= count then
			local r = rows[i]
			local kind = r.kind or "kv"

			if kind == "divider" then
				WindowSetShowing(secBG, false)
				WindowSetShowing(leftLbl, false)
				WindowSetShowing(rightLbl, false)
				curY = curY + 4
				UI.Anchor(lineWin, "topleft", tipWin, "topleft", 12, curY)
				WindowSetShowing(lineWin, true)
				curY = curY + 7

			elseif kind == "section" then
				WindowSetShowing(lineWin, false)
				curY = curY + 4
				UI.Anchor(secBG, "topleft", tipWin, "topleft", 10, curY)
				WindowSetDimensions(secBG, Mon.TIP_W - 20, 22)
				WindowSetShowing(secBG, true)

				local lSc = 0.80
				WindowSetScale(leftLbl, lSc * baseScale)
				local secLeftW = (r.right and r.right ~= "") and 312 or (Mon.TIP_W - 32)
				WindowSetDimensions(leftLbl, math.floor(secLeftW / lSc + 0.5), 24)
				if LabelSetWordWrap then LabelSetWordWrap(leftLbl, false) end
				LabelSetText(leftLbl, W(r.left or ""))
				UI.ApplyTextColor(leftLbl, r.leftColor or { r = 242, g = 214, b = 132 })
				UI.Anchor(leftLbl, "topleft", tipWin, "topleft", 16, curY + 3)
				WindowSetShowing(leftLbl, true)

				if r.right and r.right ~= "" then
					local rSc = 0.80
					WindowSetScale(rightLbl, rSc * baseScale)
					WindowSetDimensions(rightLbl, math.floor(196 / rSc + 0.5), 24)
					LabelSetText(rightLbl, W(r.right))
					UI.ApplyTextColor(rightLbl, r.rightColor or { r = 240, g = 246, b = 255 })
					UI.Anchor(rightLbl, "topleft", tipWin, "topleft", 334, curY + 3)
					WindowSetShowing(rightLbl, true)
				else
					WindowSetShowing(rightLbl, false)
				end
				curY = curY + 25

			elseif kind == "note" then
				WindowSetShowing(secBG, false)
				WindowSetShowing(lineWin, false)
				WindowSetShowing(rightLbl, false)

				local nSc = 0.79
				local noteW = Mon.TIP_W - 32
				WindowSetScale(leftLbl, nSc * baseScale)
				WindowSetDimensions(leftLbl, math.floor(noteW / nSc + 0.5), 120)
				if LabelSetWordWrap then LabelSetWordWrap(leftLbl, true) end
				LabelSetText(leftLbl, W(r.text or ""))
				UI.ApplyTextColor(leftLbl, r.color or { r = 198, g = 212, b = 230 })
				local _, rawH = LabelGetTextDimensions(leftLbl)
				local visH = math.max(17, math.ceil((tonumber(rawH) or 20) * nSc))
				WindowSetDimensions(leftLbl, math.floor(noteW / nSc + 0.5), math.ceil(visH / nSc) + 4)
				UI.Anchor(leftLbl, "topleft", tipWin, "topleft", 16, curY)
				WindowSetShowing(leftLbl, true)
				curY = curY + visH + 4

			else -- "kv"
				WindowSetShowing(secBG, false)
				WindowSetShowing(lineWin, false)

				local lSc = 0.79
				WindowSetScale(leftLbl, lSc * baseScale)
				WindowSetDimensions(leftLbl, math.floor(316 / lSc + 0.5), 22)
				if LabelSetWordWrap then LabelSetWordWrap(leftLbl, false) end
				LabelSetText(leftLbl, W(r.left or ""))
				UI.ApplyTextColor(leftLbl, r.leftColor or { r = 214, g = 225, b = 238 })
				UI.Anchor(leftLbl, "topleft", tipWin, "topleft", 22, curY)
				WindowSetShowing(leftLbl, true)

				local rSc = 0.82
				WindowSetScale(rightLbl, rSc * baseScale)
				WindowSetDimensions(rightLbl, math.floor(188 / rSc + 0.5), 22)
				LabelSetText(rightLbl, W(r.right or ""))
				UI.ApplyTextColor(rightLbl, r.rightColor or { r = 240, g = 246, b = 255 })
				UI.Anchor(rightLbl, "topleft", tipWin, "topleft", 342, curY)
				WindowSetShowing(rightLbl, true)

				curY = curY + 20
			end
		else
			WindowSetShowing(secBG, false)
			WindowSetShowing(lineWin, false)
			WindowSetShowing(leftLbl, false)
			WindowSetShowing(rightLbl, false)
		end
	end

	local tipH = curY + 8
	WindowSetScale(tipWin, baseScale)
	WindowSetScale(tipWin .. "Title", 0.84 * baseScale)
	WindowSetScale(tipWin .. "Badge", 0.80 * baseScale)
	WindowSetDimensions(tipWin, Mon.TIP_W, tipH)
	Mon.AnchorStructuredTooltip(podName, Mon.TIP_W, tipH)
	WindowSetShowing(tipWin, true)
end

function Mon.RefreshActiveTooltip()
	if not Mon.ActiveTooltipPod or not Mon.ActiveTooltipSpec then
		return
	end
	if type(Mon.ActiveTooltipSpec.tooltipSpecFn) == "function" then
		local ok, data = pcall(Mon.ActiveTooltipSpec.tooltipSpecFn)
		if ok and type(data) == "table" then
			Mon.LastTooltipRefreshAt = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			Mon.RenderStructuredTooltip(Mon.ActiveTooltipPod, data)
		end
	end
end

function Mon.SetVisible(vis)
	vis = (vis == true)
	Mon.SaveBool(Mon.VISIBLE_KEY, vis)
	if not vis then
		Mon.HideStructuredTooltip()
	end
	if DoesWindowNameExist(Mon.WindowName) then
		WindowSetShowing(Mon.WindowName, vis)
		if vis then
			Mon.RebuildClusterLayout()
			Mon.UpdateNow(true)
		end
	end
end

function Mon.ToggleWindow()
	local isVis = DoesWindowNameExist(Mon.WindowName) and WindowGetShowing(Mon.WindowName)
	Mon.SetVisible(not isVis)
end

function Mon.OnCloseClick()
	Mon.SetVisible(false)
end

function Mon.ToggleLayoutMode()
	local cur = Mon.LoadStr(Mon.LAYOUT_KEY, "horiz")
	local nextMode = (cur == "vert") and "horiz" or "vert"
	Mon.SaveStr(Mon.LAYOUT_KEY, nextMode)
	Mon.RebuildClusterLayout()
	Mon.OnLayoutMouseOver()
end

function Mon.ToggleFramelessMode()
	local cur = Mon.LoadBool(Mon.FRAMELESS_KEY, false)
	local nextFrameless = not cur
	Mon.SaveBool(Mon.FRAMELESS_KEY, nextFrameless)
	-- If turning frameless ON while background opacity was manually pinned to opaque (>= 95%), switch to Auto (0% clear BG)
	if nextFrameless and Mon.GetSavedOpacityPct() >= 95 then
		Mon.SaveNum(Mon.OPACITY_KEY, -1)
	end
	Mon.RebuildClusterLayout()
	Mon.OnFrameMouseOver()
	if Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI
		and DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function Mon.OpenOpacityQuickMenu()
	Mon.HideStructuredTooltip()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()
	local curOp = Mon.GetSavedOpacityPct()
	for _, op in ipairs(Mon.OPACITY_CHOICES) do
		local mark = (op == curOp) and "★ " or "    "
		local label
		if op < 0 then
			label = mark .. "背景の不透明度: 自動 (枠なし時0%完全透明 / 枠あり時テーマ連動)"
		elseif op == 0 then
			label = mark .. "背景の不透明度: 0% (背景を完全透明・メーターのみ表示)"
		elseif op == 100 then
			label = mark .. "背景の不透明度: 100% (黒カーボン背景・不透明)"
		else
			label = mark .. string.format("背景の不透明度: %d%% (スモーク半透明背景)", op)
		end
		ContextMenu.CreateLuaContextMenuItemWithString(W(label), 0, "opacity_" .. tostring(op), math.max(0, op), (op == curOp))
	end
	ContextMenu.ActivateLuaContextMenu(Mon.OnContextMenuSelect)
end

function Mon.TogglePosLock()
	local cur = Mon.LoadBool(Mon.POS_LOCK_KEY, false)
	local nextLock = not cur
	Mon.SaveBool(Mon.POS_LOCK_KEY, nextLock)
	Mon.UpdatePosLockVisual(nextLock)
	Mon.OnPosLockMouseOver()
end

function Mon.ShowHeaderTooltip(btnName, textStr)
	Mon.HideStructuredTooltip()
	Mon.IsMouseOverCluster = true
	Mon.ApplyHeaderVisibility()
	if not DoesWindowNameExist(btnName) then return end
	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", 255, 255, 255)
	end
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(btnName, W(textStr))
		if Tooltips.Finalize then Tooltips.Finalize() end
		if Tooltips.AnchorTooltip then Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP) end
	end
end

function Mon.OnAddGaugeMouseOver()
	Mon.ShowHeaderTooltip(
		Mon.WindowName .. "BtnAddGauge",
		"監視メーターの追加・ON/OFF切替メニューを開きます\n(FPS / WD / FRAME ms / ACT GATE / CONSOLE 等)"
	)
end

function Mon.OnLayoutMouseOver()
	local layout = Mon.LoadStr(Mon.LAYOUT_KEY, "horiz")
	local stateStr = (layout == "vert") and "[現在: 縦並び配置]" or "[現在: 横並び配置]"
	Mon.ShowHeaderTooltip(
		Mon.WindowName .. "BtnLayout",
		"監視メーターの並び方向を切り替えます " .. stateStr .. "\n・左クリック: 横並び配置 ⇔ 縦並び配置を切替"
	)
end

function Mon.OnFrameMouseOver()
	local frameless = Mon.LoadBool(Mon.FRAMELESS_KEY, false)
	local dialBgA, _, savedOp = Mon.GetEffectiveOpacity()
	local effPct = math.floor(dialBgA * 100 + 0.5)
	local opTag = (savedOp < 0) and string.format("自動 %d%%", effPct) or string.format("%d%%", savedOp)
	local stateStr = frameless and "[現在: 枠なし・背景透明]" or "[現在: 標準パネル枠あり]"
	Mon.ShowHeaderTooltip(
		Mon.WindowName .. "BtnFrame",
		"枠なし・背景透明モードを切り替えます " .. stateStr .. " (背景不透明度: " .. opTag .. ")\n・左クリック: メーター本体はそのままで外枠と文字盤背景を透明化 ON / OFF\n・右クリック: 背景の不透明度（自動 / 0%〜100%）を直接選択"
	)
end

function Mon.OnPosLockMouseOver()
	local isLocked = Mon.LoadBool(Mon.POS_LOCK_KEY, false)
	local title = isLocked and "ガンプの位置固定 [ピン留め中 (LOCK)]" or "ガンプの位置固定 [移動可 (FREE)]"
	local body  = "左クリック: システム監視ガンプの画面上の位置固定 (ピン留め) を ON / OFF 切替"
	Mon.ShowHeaderTooltip(
		Mon.WindowName .. "BtnPosLock",
		title .. "\n" .. body
	)
end

function Mon.OnCloseMouseOver()
	Mon.ShowHeaderTooltip(
		Mon.WindowName .. "BtnClose",
		"システム監視ガンプを閉じます\n(上部コントロールバーの『FPS | WD』横アイコンクリックでいつでも再表示できます)"
	)
end

function Mon.OnHeaderBtnMouseOverEnd()
	Mon.IsMouseOverCluster = false
	Mon.UpdateHeaderIconsVisual()
	Mon.ApplyHeaderVisibility()
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
end

function Mon.OnPosLockMouseOverEnd()
	Mon.OnHeaderBtnMouseOverEnd()
end

function Mon.GetSavedScalePct()
	local pct = math.floor((tonumber(Mon.LoadNum(Mon.SCALE_KEY, 95)) or 95) + 0.5)
	if pct < Mon.MIN_SCALE_PCT or pct > Mon.MAX_SCALE_PCT then
		pct = 95
	end
	return pct
end

function Mon.ApplyScale(pct, skipSave)
	pct = math.max(Mon.MIN_SCALE_PCT, math.min(Mon.MAX_SCALE_PCT, math.floor((tonumber(pct) or 95) + 0.5)))
	if not skipSave then
		Mon.SaveNum(Mon.SCALE_KEY, pct)
	end
	local win = Mon.WindowName
	if not DoesWindowNameExist(win) then return end

	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local winScale  = baseScale * (pct / 100.0)
	if Artemis and Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, winScale, true)
	else
		WindowSetScale(win, winScale)
	end

	-- Keep digital numbers & labels crisp and unclipped across 50%..120%
	local unitRel = (pct <= 65) and 0.76 or 0.70
	local valRel  = (pct <= 65) and 0.98 or 0.90
	local subRel  = (pct <= 65) and 0.74 or 0.70
	local unitW   = math.floor(104 / unitRel + 0.5)
	local valW    = math.floor(72  / valRel  + 0.5)
	local subW    = math.floor(128 / subRel  + 0.5)

	for i = 1, #Mon.Gauges do
		local podName = win .. "Pod_" .. Mon.Gauges[i].id
		if DoesWindowNameExist(podName) then
			if DoesWindowNameExist(podName .. "UnitShadow") then
				WindowSetDimensions(podName .. "UnitShadow", unitW, 22)
				WindowSetScale(podName .. "UnitShadow", unitRel * winScale)
			end
			if DoesWindowNameExist(podName .. "UnitText") then
				WindowSetDimensions(podName .. "UnitText", unitW, 22)
				WindowSetScale(podName .. "UnitText", unitRel * winScale)
			end
			if DoesWindowNameExist(podName .. "ValueShadow") then
				WindowSetDimensions(podName .. "ValueShadow", valW, 22)
				WindowSetScale(podName .. "ValueShadow", valRel * winScale)
			end
			if DoesWindowNameExist(podName .. "ValueText") then
				WindowSetDimensions(podName .. "ValueText", valW, 22)
				WindowSetScale(podName .. "ValueText", valRel * winScale)
			end
			if DoesWindowNameExist(podName .. "SubShadow") then
				WindowSetDimensions(podName .. "SubShadow", subW, 22)
				WindowSetScale(podName .. "SubShadow", subRel * winScale)
			end
			if DoesWindowNameExist(podName .. "SubText") then
				WindowSetDimensions(podName .. "SubText", subW, 22)
				WindowSetScale(podName .. "SubText", subRel * winScale)
			end
		end
	end
end

function Mon.OnPodLButtonDown(flags, x, y)
	Mon.IsMouseOverCluster = true
	local win = Mon.WindowName
	local isLocked = Mon.LoadBool(Mon.POS_LOCK_KEY, false)
	if not isLocked and not (Artemis and Artemis.UILock) and DoesWindowNameExist(win) then
		Mon.HideStructuredTooltip()
		WindowSetMoving(win, true)
		if Artemis.UI and Artemis.UI.Windows[win] then
			Artemis.UI.Windows[win].wasDragged = true
		end
		if SnapUtils and SnapUtils.StartWindowSnap then
			pcall(SnapUtils.StartWindowSnap, win)
		end
	end
end

function Mon.OnPodLButtonUp(flags, x, y)
	local win = Mon.WindowName
	if DoesWindowNameExist(win) then
		WindowSetMoving(win, false)
		if Artemis.UI and Artemis.UI.Windows[win] and Artemis.UI.Windows[win].wasDragged then
			Artemis.UI.Windows[win].wasDragged = false
			Artemis.UI.SaveWindowPos(win)
		end
	end
end

function Mon.OnPodDblClk()
	local activeWin = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local gId = activeWin and Mon.PodByWindow[activeWin]
	local spec = gId and Mon.GaugeById[gId]
	if spec and type(spec.onDblClick) == "function" then
		pcall(spec.onDblClick)
	end
end

function Mon.OnPodRButtonUp()
	Mon.OpenContextMenu()
end

function Mon.OnPodMouseOver()
	Mon.IsMouseOverCluster = true
	Mon.ApplyHeaderVisibility()
	local activeWin = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local gId = activeWin and Mon.PodByWindow[activeWin]
	local spec = gId and Mon.GaugeById[gId]
	if not spec then return end

	if type(spec.tooltipSpecFn) == "function" then
		if Tooltips and Tooltips.ClearTooltip then
			Tooltips.ClearTooltip()
		end
		local ok, data = pcall(spec.tooltipSpecFn)
		if ok and type(data) == "table" then
			Mon.ActiveTooltipPod   = activeWin
			Mon.ActiveTooltipSpec  = spec
			Mon.LastTooltipRefreshAt = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			Mon.RenderStructuredTooltip(activeWin, data)
		end
		return
	end

	if type(spec.tooltipFn) == "function" then
		Mon.HideStructuredTooltip()
		local ok, tipText = pcall(spec.tooltipFn)
		if ok and tipText and Tooltips and Tooltips.CreateTextOnlyTooltip then
			Tooltips.CreateTextOnlyTooltip(activeWin, W(tipText))
			if Tooltips.Finalize then Tooltips.Finalize() end
			if Tooltips.AnchorTooltip then Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP) end
		end
	end
end

function Mon.OnPodMouseOverEnd()
	Mon.IsMouseOverCluster = false
	Mon.ApplyHeaderVisibility()
	Mon.HideStructuredTooltip()
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

function Mon.OpenContextMenu()
	Mon.HideStructuredTooltip()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()

	-- 1. Toggleable Gauges Submenu / Direct Items
	local gaugeSub = {}
	for i = 1, #Mon.Gauges do
		local g = Mon.Gauges[i]
		local en = Mon.IsGaugeEnabled(g.id)
		table.insert(gaugeSub, {
			str        = W((en and "★ " or "    ") .. g.menuTitle),
			flags      = 0,
			returnCode = "toggle_gauge_" .. g.id,
			param      = g.id,
			pressed    = en,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 表示する監視メーターの追加・選択"), 0, 0, "null", false, gaugeSub)

	-- 2. Background-Only Opacity / Transparency Submenu (Meter ring, ticks, needle & text stay 100% opaque)
	local dialBgA, _, curOp = Mon.GetEffectiveOpacity()
	local effOpPct = math.floor(dialBgA * 100 + 0.5)
	local opTitleSuffix = (curOp < 0) and string.format("自動 %d%%", effOpPct) or string.format("%d%%", curOp)
	local opSub = {}
	for _, op in ipairs(Mon.OPACITY_CHOICES) do
		local mark = (op == curOp) and "★ " or "    "
		local label
		if op < 0 then
			label = mark .. "自動 (枠なし時:0%完全透明 / 枠あり時:テーマ連動)"
		elseif op == 0 then
			label = mark .. "0% (背景を完全透明・メーターのみくっきり表示)"
		elseif op == 100 then
			label = mark .. "100% (黒カーボン背景・不透明)"
		else
			label = mark .. tostring(op) .. "% (スモーク半透明背景)"
		end
		table.insert(opSub, {
			str        = W(label),
			flags      = 0,
			returnCode = "opacity_" .. tostring(op),
			param      = math.max(0, op),
			pressed    = (op == curOp),
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("システム監視 背景の不透明度 (" .. opTitleSuffix .. ")"), 0, 0, "null", false, opSub)

	-- 3. Scale Submenu (50% .. 110%)
	local curPct = Mon.GetSavedScalePct()
	local scaleSub = {}
	for _, pct in ipairs(Mon.SCALE_CHOICES) do
		local mark = (pct == curPct) and "★ " or "    "
		local tag  = (pct == 95) and " (標準)" or ((pct == 50) and " (最小)" or "")
		table.insert(scaleSub, {
			str        = W(mark .. tostring(pct) .. "%" .. tag),
			flags      = 0,
			returnCode = "scale_" .. tostring(pct),
			param      = pct,
			pressed    = (pct == curPct),
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("システム監視 表示倍率 (" .. tostring(curPct) .. "%)"), 0, 0, "null", false, scaleSub)

	-- 4. Layout & Chrome Options
	local layout    = Mon.LoadStr(Mon.LAYOUT_KEY, "horiz")
	local frameless = Mon.LoadBool(Mon.FRAMELESS_KEY, false)
	local isLocked  = Mon.LoadBool(Mon.POS_LOCK_KEY, false)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W((layout == "vert") and "配置方向: 縦並び ➔ 横並びにする" or "配置方向: 横並び ➔ 縦並びにする"),
		0, "toggle_layout", 0, (layout == "vert")
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("枠なし・背景透明モード (メーターはそのままで背景だけ透明)"),
		0, "toggle_frameless", 0, frameless
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("[位置ロック] システム監視ガンプの位置を固定 (ピン留め)"),
		0, "toggle_poslock", 0, isLocked
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ システム情報・多窓メモリ監視 (SystemInfo) を開閉"),
		0, "open_sysinfo", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ ブリタニア天体時計・月齢 (ChronoClock) を開閉"),
		0, "open_chronoclock", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("今すぐ手動メモリ掃除 (WindowData GC) を実行"),
		0, "run_gc_now", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("システム監視ガンプを隠す (Close)"),
		0, "close_mon", 0, false
	)

	ContextMenu.ActivateLuaContextMenu(Mon.OnContextMenuSelect)
end

function Mon.OnContextMenuSelect(returnCode, param)
	if type(returnCode) ~= "string" then return end

	if string.find(returnCode, "^toggle_gauge_") then
		local gId = tostring(param or string.sub(returnCode, 14))
		Mon.SetGaugeEnabled(gId, not Mon.IsGaugeEnabled(gId))
	elseif string.find(returnCode, "^opacity_") then
		local op = tonumber(string.sub(returnCode, 9))
		if op == nil then op = tonumber(param) end
		if op ~= nil then Mon.SetOpacityPct(op) end
	elseif string.find(returnCode, "^scale_") then
		local pct = tonumber(param) or tonumber(string.sub(returnCode, 7))
		if pct then
			Mon.ApplyScale(pct)
			if Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI
				and DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
				pcall(Artemis.SettingsMenu.RefreshUI)
			end
		end
	elseif returnCode == "toggle_layout" then
		Mon.ToggleLayoutMode()
	elseif returnCode == "toggle_frameless" then
		Mon.ToggleFramelessMode()
	elseif returnCode == "toggle_poslock" then
		Mon.TogglePosLock()
	elseif returnCode == "open_sysinfo" then
		if Artemis.SystemInfo and Artemis.SystemInfo.ToggleWindow then
			Artemis.SystemInfo.ToggleWindow()
		end
	elseif returnCode == "open_chronoclock" then
		if Artemis.ChronoClock and Artemis.ChronoClock.ToggleWindow then
			Artemis.ChronoClock.ToggleWindow()
		end
	elseif returnCode == "run_gc_now" then
		if Artemis.DataStore and Artemis.DataStore.RunGarbageCollection then
			Artemis.DataStore.RunGarbageCollection(true)
			Mon.UpdateNow(true)
			Mon.RefreshActiveTooltip()
		end
	elseif returnCode == "close_mon" then
		Mon.SetVisible(false)
	end
end
