----------------------------------------------------------------
-- Artemis Hide-Safe AFK & Anti-Disconnect Action Module
-- File: Modules/AFKManager.lua
--
-- Features:
-- 1. Action ID 5704 (Icon 890005) registered in ActionsWindow ("行動")
--    and draggable onto any Hotbar slot (also compatible with Cepa's
--    OverheadBar.ToggleAFK() callback).
-- 2. Hide-Safe Silent Keep-Alive Engine:
--    Uses unguarded 0xB8 Character Profile Request (REQUEST_OPEN_CHAR_PROFILE)
--    and Profile Update (UpdateCharProfile) packets. Unlike speech/cast/skill
--    calls (which either break Hiding or are blocked by UOSA.exe's C++ input
--    guard 0x004c2be0 inside Lua timers), 0xB8 sends real bi-directional
--    packets from any timer, makes zero sound, and NEVER breaks Hiding/Stealth!
-- 3. Automatic Initial Hiding (Skill 21) when toggled ON from a Hotbar/UI click.
-- 4. Client-Only Local Overhead Timer ([AFK MM:SS]) via SendOverheadText.
-- 5. Artemis Floating AFK Status Banner ("ArtemisAFKBanner") + ControlBar
--    [AFK] quick button + Hotbar Slot live timer & right-click context menu.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.AFK = Artemis.AFK or {}

local AFK = Artemis.AFK

AFK.ACTION_ID     = 5704
AFK.ICON_ID       = 890005
AFK.BannerName    = "ArtemisAFKBanner"

-- Runtime State
AFK.Enabled           = false
AFK.Elapsed           = 0
AFK.KeepAliveDelta    = 0
AFK.OverheadDelta     = 0
AFK.AutoHideDelta     = 0
AFK.KeepAliveCount    = 0
AFK.AckCount          = 0
AFK.WaitingProfileAck = false

-- Configurable Settings (Persisted via Interface.SaveBoolean / SaveNumber)
AFK.KeepAliveInterval = 180 -- Default 180s (3 minutes)
AFK.OverheadInterval  = 15  -- Every 15s local overhead text
AFK.AutoHideInterval  = 12  -- Every 12s auto-hide check
AFK.AutoHide          = true
AFK.ShowOverhead      = true
AFK.ChatLog           = true
AFK.ShowBanner        = true

local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	return StringToWString(tostring(str or ""))
end

----------------------------------------------------------------
-- 1. Settings Persistence & Player State Helpers
----------------------------------------------------------------
function AFK.LoadSettings()
	if not Interface then return end
	if Interface.LoadBoolean then
		AFK.AutoHide     = Interface.LoadBoolean("Artemis_AFK_AutoHide", true)
		AFK.ShowOverhead = Interface.LoadBoolean("Artemis_AFK_ShowOverhead", true)
		AFK.ChatLog      = Interface.LoadBoolean("Artemis_AFK_ChatLog", true)
		AFK.ShowBanner   = Interface.LoadBoolean("Artemis_AFK_ShowBanner", true)
	end
	if Interface.LoadNumber then
		local iv = tonumber(Interface.LoadNumber("Artemis_AFK_Interval", 180)) or 180
		if iv < 30 then iv = 30 elseif iv > 600 then iv = 600 end
		AFK.KeepAliveInterval = iv
	end
end

function AFK.SaveSettings()
	if not Interface then return end
	if Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_AFK_AutoHide", AFK.AutoHide == true)
		Interface.SaveBoolean("Artemis_AFK_ShowOverhead", AFK.ShowOverhead == true)
		Interface.SaveBoolean("Artemis_AFK_ChatLog", AFK.ChatLog == true)
		Interface.SaveBoolean("Artemis_AFK_ShowBanner", AFK.ShowBanner == true)
	end
	if Interface.SaveNumber then
		Interface.SaveNumber("Artemis_AFK_Interval", tonumber(AFK.KeepAliveInterval) or 180)
	end
end

function AFK.IsPlayerHidden()
	if BuffDebuff and BuffDebuff.BuffWindowId then
		-- 1012 = Hidden/Stealth, 1036 = Invisibility, 1149 = Shadowjump
		if BuffDebuff.BuffWindowId[1012] or BuffDebuff.BuffWindowId[1036] or BuffDebuff.BuffWindowId[1149] then
			return true
		end
	end
	return false
end

function AFK.FormatTimeString(sec)
	local totalSec = math.max(0, math.floor(tonumber(sec) or AFK.Elapsed or 0))
	local mins = math.floor(totalSec / 60)
	local secs = totalSec % 60
	return string.format("%02d:%02d", mins, secs)
end

function AFK.FormatTimeWString(sec)
	return StringToWString(AFK.FormatTimeString(sec))
end

----------------------------------------------------------------
-- 2. Hide-Safe Silent Keep-Alive Engine (0xB8 Profile Packets)
----------------------------------------------------------------
function AFK.SendSilentKeepAlive(isManual)
	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	if playerId == 0 then
		return
	end

	AFK.KeepAliveCount    = (AFK.KeepAliveCount or 0) + 1
	AFK.WaitingProfileAck = true
	local countStr = StringToWString(tostring(AFK.KeepAliveCount))
	local timeStr  = AFK.FormatTimeWString(AFK.Elapsed)

	-- Packet 1: Unguarded Character Profile Request (0xB8 Mode 0)
	-- Has ZERO C++ input-context guard (0x004f0170), sends a real packet to the
	-- UO server from any Lua timer, makes no sound, and never breaks Hiding!
	if SystemData and SystemData.ActiveObject and SystemData.Events and SystemData.Events.REQUEST_OPEN_CHAR_PROFILE then
		local prevActiveId = SystemData.ActiveObject.Id
		SystemData.ActiveObject.Id = playerId
		BroadcastEvent(SystemData.Events.REQUEST_OPEN_CHAR_PROFILE)
		SystemData.ActiveObject.Id = prevActiveId
	end

	-- Packet 2: Unguarded Character Profile Update (0xB8 Mode 1)
	-- Only sent when neither ProfileWindow nor ArtemisProfileWindow is open so we
	-- never clobber user edits.
	local sentUpdate = false
	local profileOpen = (DoesWindowNameExist("ProfileWindow") and WindowGetShowing("ProfileWindow"))
		or (DoesWindowNameExist("ArtemisProfileWindow") and WindowGetShowing("ArtemisProfileWindow"))
	if not profileOpen and UpdateCharProfile and WindowData.CharProfile and WindowData.CharProfile.Id == playerId and WindowData.CharProfile.Info then
		UpdateCharProfile(playerId, WindowData.CharProfile.Info)
		sentUpdate = true
	end

	if (AFK.ChatLog or isManual) and WindowUtils and WindowUtils.ChatPrint then
		local modeDetail = sentUpdate and W("0xB8 ProfileReq+Update送信") or W("0xB8 ProfileReq送信")
		WindowUtils.ChatPrint(
			W("[AFKログ] KeepAlive送信 #") .. countStr .. W(" (経過 ") .. timeStr .. W(" / ") .. modeDetail .. W(")"),
			SystemData.ChatLogFilters.SYSTEM
		)
	end

	AFK.UpdateBannerUI()
end

function AFK.OnUpdateCharProfile()
	if not AFK.WaitingProfileAck then
		return
	end
	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	if playerId == 0 then
		return
	end
	if WindowData.CharProfile and WindowData.CharProfile.Id == playerId then
		AFK.WaitingProfileAck = false
		AFK.AckCount = (AFK.AckCount or 0) + 1

		local profileOpen = (DoesWindowNameExist("ProfileWindow") and WindowGetShowing("ProfileWindow"))
			or (DoesWindowNameExist("ArtemisProfileWindow") and WindowGetShowing("ArtemisProfileWindow"))
		local sentWrite = false
		if not profileOpen and UpdateCharProfile and WindowData.CharProfile.Info then
			UpdateCharProfile(playerId, WindowData.CharProfile.Info)
			sentWrite = true
		end

		if AFK.ChatLog and WindowUtils and WindowUtils.ChatPrint then
			local countStr = StringToWString(tostring(AFK.KeepAliveCount or 1))
			local timeStr  = AFK.FormatTimeWString(AFK.Elapsed)
			local writeStr = sentWrite and W(" + 0xB8 ProfileUpdate送信完了") or L""
			WindowUtils.ChatPrint(
				W("[AFKログ] サーバー応答確認 #") .. countStr .. W(" (経過 ") .. timeStr .. W(" / UPDATE_CHAR_PROFILE受信") .. writeStr .. W(")"),
				SystemData.ChatLogFilters.SYSTEM
			)
		end

		AFK.UpdateBannerUI()
	end
end

function AFK.ShowLocalOverhead()
	if not AFK.ShowOverhead or not WindowUtils or not WindowUtils.SendOverheadText then
		return
	end
	local timeStr  = AFK.FormatTimeWString(AFK.Elapsed)
	local stateStr = AFK.IsPlayerHidden() and W(" (ハイド維持中)") or W(" (離席中)")
	-- Client-side only overhead text (never sends speech packet to server -> never breaks Hiding)
	WindowUtils.SendOverheadText(W("[AFK ") .. timeStr .. stateStr .. W("]"), 1152, true)
end

----------------------------------------------------------------
-- 3. Toggle AFK & Initial Hiding Execution
----------------------------------------------------------------
function AFK.TryExecuteHiding(isInitial)
	if not AFK.AutoHide or AFK.IsPlayerHidden() then
		return false
	end
	local isDead    = IsPlayerDead and IsPlayerDead()
	local isCasting = Interface and Interface.CurrentSpell and Interface.CurrentSpell.casting
	local hasCursor = WindowData and WindowData.Cursor and WindowData.Cursor.target == true
	if isDead or isCasting or hasCursor then
		return false
	end

	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode and UserActionToggleWarMode then
		pcall(UserActionToggleWarMode)
	end
	if UserActionUseSkill then
		pcall(UserActionUseSkill, 21) -- ServerId 21 = Hiding
		if isInitial and AFK.ChatLog and WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFKログ] 開始時ハイド実行 (UserActionUseSkill(21))"),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
		return true
	end
	return false
end

function AFK.SetEnabled(enable)
	AFK.Enabled           = (enable == true)
	AFK.Elapsed           = 0
	AFK.KeepAliveDelta    = 0
	AFK.OverheadDelta     = 0
	AFK.AutoHideDelta     = 0
	AFK.KeepAliveCount    = 0
	AFK.AckCount          = 0
	AFK.WaitingProfileAck = false

	if AFK.Enabled then
		-- Execute initial Hiding immediately while still inside the Hotbar/Button UserAction context
		AFK.TryExecuteHiding(true)
		AFK.SendSilentKeepAlive(false)
		AFK.ShowLocalOverhead()

		if WindowUtils and WindowUtils.ChatPrint then
			local autoHideMsg = AFK.AutoHide and W("ON") or W("OFF")
			local ivMsg = StringToWString(tostring(AFK.KeepAliveInterval))
			WindowUtils.ChatPrint(
				W("[AFKモード] ON (ハイド維持・自動切断防止 / 送信間隔: ") .. ivMsg .. W("秒 / 開始時ハイド: ") .. autoHideMsg .. W(")"),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	else
		if WindowUtils and WindowUtils.SendOverheadText then
			WindowUtils.SendOverheadText(W("[AFK 解除]"), 68, true)
		end
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(W("[AFKモード] OFF"), SystemData.ChatLogFilters.SYSTEM)
		end
	end

	AFK.UpdateAllVisuals()
end

function AFK.Toggle()
	AFK.SetEnabled(not AFK.Enabled)
end

----------------------------------------------------------------
-- 4. Periodic 1-Second Tick (Zero Per-Frame Overhead!)
----------------------------------------------------------------
function AFK.OnOneSecondTick()
	if not AFK.Enabled then
		return
	end

	local dt = 1.0
	AFK.Elapsed        = AFK.Elapsed + dt
	AFK.KeepAliveDelta = AFK.KeepAliveDelta + dt
	AFK.OverheadDelta  = AFK.OverheadDelta + dt

	-- 1. Periodic Silent Server Keep-Alive (0xB8)
	if AFK.KeepAliveDelta >= (AFK.KeepAliveInterval or 180) then
		AFK.KeepAliveDelta = 0
		AFK.SendSilentKeepAlive(false)
	end

	-- 2. Periodic Local Client-Only Overhead Timer
	if AFK.OverheadDelta >= (AFK.OverheadInterval or 15) then
		AFK.OverheadDelta = 0
		AFK.ShowLocalOverhead()
	end

	-- 3. Optional Auto Re-Hide Attempt if revealed
	if AFK.AutoHide then
		if AFK.IsPlayerHidden() then
			AFK.AutoHideDelta = 0
		else
			AFK.AutoHideDelta = AFK.AutoHideDelta + dt
			if AFK.AutoHideDelta >= (AFK.AutoHideInterval or 12) then
				AFK.AutoHideDelta = 0
				AFK.TryExecuteHiding(false)
			end
		end
	end

	AFK.UpdateAllVisuals()
end

----------------------------------------------------------------
-- 5. Floating Status Banner ("ArtemisAFKBanner") & Visual Sync
----------------------------------------------------------------
function AFK.CreateBanner()
	local UI = Artemis.UI
	if not UI then return end
	local win = AFK.BannerName
	if DoesWindowNameExist(win) then return end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	UI.CreateWindow({
		name     = win,
		width    = 396,
		height   = 58,
		point    = "top",
		x        = 0,
		y        = 52,
		visible  = false,
		movable  = true,
		savePos  = true,
		accent   = { r = 16, g = 185, b = 129, a = 1.0 },
		border   = { r = 28, g = 140, b = 105, a = 0.95 },
		onRClick = function()
			AFK.OpenStandaloneContextMenu()
		end,
	})

	UI.CreateLabel(win, win .. "Title", {
		text      = "● AFK 切断防止稼働中 [00:00]",
		x         = 12,
		y         = 8,
		width     = 240,
		height    = 20,
		fontScale = 0.82,
		wordWrap  = false,
		color     = { r = 52, g = 211, b = 153 },
	})

	UI.CreateLabel(win, win .. "Sub", {
		text      = "Keep-Alive(0xB8): 送信 #0 / 応答 #0 | 次回: 180秒後",
		x         = 12,
		y         = 31,
		width     = 248,
		height    = 18,
		fontScale = 0.74,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 175, g = 190, b = 210 },
	})

	UI.CreateButton(win, win .. "BtnPing", {
		text      = "通信",
		x         = 264,
		y         = 15,
		width     = 54,
		height    = 28,
		fontScale = 0.80,
		style     = "primary",
		tooltip   = "今すぐ無音Keep-Aliveパケット(0xB8)を手動送信します（ハイドは解除されません）",
		onClick   = function()
			AFK.KeepAliveDelta = 0
			AFK.SendSilentKeepAlive(true)
		end,
		onRClick  = function()
			AFK.OpenStandaloneContextMenu()
		end,
	})

	UI.CreateButton(win, win .. "BtnStop", {
		text      = "AFK解除",
		x         = 322,
		y         = 15,
		width     = 64,
		height    = 28,
		fontScale = 0.80,
		style     = "danger",
		tooltip   = "クリックでAFKモードを解除します（右クリックでAFK詳細設定）",
		onClick   = function()
			AFK.SetEnabled(false)
		end,
		onRClick  = function()
			AFK.OpenStandaloneContextMenu()
		end,
	})
end

function AFK.UpdateBannerUI()
	local win = AFK.BannerName
	if not AFK.Enabled or not AFK.ShowBanner then
		if DoesWindowNameExist(win) then
			WindowSetShowing(win, false)
		end
		return
	end

	if not DoesWindowNameExist(win) then
		AFK.CreateBanner()
	end
	if not DoesWindowNameExist(win) then return end

	WindowSetShowing(win, true)

	local timeStr = AFK.FormatTimeString(AFK.Elapsed)
	local hidden  = AFK.IsPlayerHidden()
	local stateTag = hidden and " [ハイド維持中]" or " [離席中]"
	local titleCol = hidden and { r = 52, g = 211, b = 153 } or { r = 251, g = 191, b = 36 }

	Artemis.UI.SetText(
		win .. "Title",
		string.format("● AFK 切断防止 [%s]%s", timeStr, stateTag),
		titleCol
	)

	local remSec = math.max(0, math.ceil((AFK.KeepAliveInterval or 180) - (AFK.KeepAliveDelta or 0)))
	Artemis.UI.SetText(
		win .. "Sub",
		string.format("Keep-Alive: 送信 #%d (応答 #%d) | 次回 %d秒後", AFK.KeepAliveCount or 0, AFK.AckCount or 0, remSec)
	)
end

function AFK.UpdateHotbarSlots()
	if not HotbarSystem or not HotbarSystem.SpecialActions then return end
	local slots = HotbarSystem.SpecialActions[AFK.ACTION_ID]
	if type(slots) ~= "table" then return end

	local timeW = AFK.Enabled and AFK.FormatTimeWString(AFK.Elapsed) or L""

	for element, _ in pairs(slots) do
		if element and DoesWindowNameExist(element) then
			if DoesWindowNameExist(element .. "Alert") then
				WindowSetShowing(element .. "Alert", AFK.Enabled == true)
			end
			if DoesWindowNameExist(element .. "BandageTime") then
				LabelSetText(element .. "BandageTime", timeW)
				if AFK.Enabled then
					LabelSetTextColor(element .. "BandageTime", 80, 255, 180)
				end
			end
			if HotbarSystem.SetSlotFilter then
				if AFK.Enabled then
					HotbarSystem.SetSlotFilter(element, "afk_active", true, { priority = 15, r = 16, g = 185, b = 129, alpha = 0.24 })
				else
					HotbarSystem.SetSlotFilter(element, "afk_active", false)
				end
			end
		end
	end
end

function AFK.UpdateControlBarAndPalette()
	-- Sync ControlBar [AFK] button
	local cbWin = (Artemis.ControlBar and Artemis.ControlBar.WindowName) or "ArtemisControlBar"
	local cbBtn = cbWin .. "BtnAFK"
	if DoesWindowNameExist(cbBtn) and Artemis.UI then
		if AFK.Enabled then
			Artemis.UI.SetButtonStyle(cbBtn, "success", "AFK●")
		else
			Artemis.UI.SetButtonStyle(cbBtn, "default", "AFK")
		end
	end

	-- Sync HotbarManager [AFKモード] button
	local hmWin = (Artemis.HotbarManager and Artemis.HotbarManager.PanelName) or "ArtemisHotbarPanel"
	local hmBtn = hmWin .. "BtnAFKAction"
	if DoesWindowNameExist(hmBtn) and Artemis.UI then
		if AFK.Enabled then
			Artemis.UI.SetButtonStyle(hmBtn, "success", "★ AFK稼働中 (ドラッグ登録)")
		else
			Artemis.UI.SetButtonStyle(hmBtn, "primary", "★ AFK行動 (ドラッグ登録)")
		end
	end
end

function AFK.UpdateAllVisuals()
	AFK.UpdateBannerUI()
	AFK.UpdateHotbarSlots()
	AFK.UpdateControlBarAndPalette()
	if not AFK._RefreshingSettingsUI
		and Artemis.SettingsMenu
		and Artemis.SettingsMenu.RefreshUI
		and DoesWindowNameExist
		and DoesWindowNameExist("SettingsWindow")
		and WindowGetShowing
		and WindowGetShowing("SettingsWindow")
	then
		AFK._RefreshingSettingsUI = true
		pcall(Artemis.SettingsMenu.RefreshUI)
		AFK._RefreshingSettingsUI = false
	end
end

----------------------------------------------------------------
-- 6. Drag-and-Drop Action Helper & 1-Slot Blockbar Spawner
----------------------------------------------------------------
function AFK.BeginDragAction()
	AFK.RegisterActionData()
	if DragSlotSetActionMouseClickData and SystemData and SystemData.UserAction then
		DragSlotSetActionMouseClickData(
			SystemData.UserAction.TYPE_SPEECH_USER_COMMAND,
			AFK.ACTION_ID,
			AFK.ICON_ID
		)
	end
end

function AFK.SpawnAFKBlockbar()
	AFK.RegisterActionData()
	if not HotbarSystem or not HotbarSystem.SpawnNewHotbar then return end
	local newId = HotbarSystem.SpawnNewHotbar(nil, 1)
	if not newId then return end

	local barName = "Hotbar" .. tostring(newId)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(barName .. "_IsBlockbar", false)
	end
	if Artemis.HotbarManager and Artemis.HotbarManager.ApplyHotbarLayout then
		Artemis.HotbarManager.ApplyHotbarLayout(newId, 1, false)
	end

	if HotbarCreateNewAction and SystemData and SystemData.UserAction then
		pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, AFK.ACTION_ID, AFK.ICON_ID, newId, 1)
	end
	if UserActionSpeechSetText then
		pcall(UserActionSpeechSetText, newId, 1, 0, L"script Artemis.AFK.Toggle()")
	end
	if Hotbar and Hotbar.SetHotbarItem then
		pcall(Hotbar.SetHotbarItem, newId, 1)
	end
	AFK.UpdateHotbarSlots()
end

----------------------------------------------------------------
-- 7. Hotbar Tooltip & Right-Click Context Menu Integration
----------------------------------------------------------------
function AFK.BuildTooltipStrings()
	local titleW = W("ハイド維持AFK (自動切断防止)")
	local statusLine
	if AFK.Enabled then
		local hStr = AFK.IsPlayerHidden() and "ハイド維持中" or "離席中"
		statusLine = string.format(
			"【現在: ● 稼働中 (%s / %s)】\nKeep-Alive送信: #%d回 (サーバー応答: #%d回)",
			AFK.FormatTimeString(AFK.Elapsed),
			hStr,
			AFK.KeepAliveCount or 0,
			AFK.AckCount or 0
		)
	else
		statusLine = "【現在: ○ 待機中 (OFF)】"
	end

	local cfgLine = string.format(
		"\n・送信間隔: %d秒ごと (0xB8 無音通信)\n・開始時ハイド: %s / 頭上表示: %s\n・チャット確認ログ: %s / 上部バナー: %s\n\n[左クリック/キー]: AFK ON/OFF 切替\n[右クリック]: AFK詳細設定メニューを開く",
		AFK.KeepAliveInterval or 180,
		AFK.AutoHide and "ON" or "OFF",
		AFK.ShowOverhead and "ON" or "OFF",
		AFK.ChatLog and "ON" or "OFF",
		AFK.ShowBanner and "ON" or "OFF"
	)
	return titleW, W(statusLine .. cfgLine)
end

function AFK.ShowSlotTooltip(windowName, slotWindow, bindingText)
	if not ItemProperties or not ItemProperties.SetActiveItem then return false end
	local titleW, bodyW = AFK.BuildTooltipStrings()
	if bindingText and bindingText ~= L"" then
		bodyW = bodyW .. L"\n" .. bindingText
	end
	ItemProperties.SetActiveItem({
		windowName = windowName or slotWindow or "ActionsWindow",
		itemId     = AFK.ACTION_ID,
		detail     = ItemProperties.DETAIL_LONG,
		itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
		title      = titleW,
		body       = bodyW,
	})
	return true
end

function AFK.AppendSlotContextMenu(param)
	if not ContextMenu then return end
	param = param or {}

	local toggleLabel = AFK.Enabled
		and W("★ AFKモードを解除する (現在: ON)")
		or  W("★ AFKモードを開始する (現在: OFF)")
	ContextMenu.CreateLuaContextMenuItemWithString(toggleLabel, 0, "artemis_afk_toggle", param, AFK.Enabled == true)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 今すぐ Keep-Alive を手動送信 (通信テスト)"), 0, "artemis_afk_ping", param, false)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("開始時にハイド (Hiding) を自動実行"),
		0, "artemis_afk_autohide", param, AFK.AutoHide == true
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("頭上にAFK経過時間を表示 (自分のみ・ハイド解除なし)"),
		0, "artemis_afk_overhead", param, AFK.ShowOverhead == true
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("チャットに通信維持 (Keep-Alive) 確認ログを表示"),
		0, "artemis_afk_chatlog", param, AFK.ChatLog == true
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("画面上部にAFK稼働バナーを表示"),
		0, "artemis_afk_banner", param, AFK.ShowBanner == true
	)

	local curIv = tonumber(AFK.KeepAliveInterval) or 180
	local ivSub = {
		{ str = W("60秒 (1分間隔)"),          flags = 0, returnCode = "artemis_afk_iv_60",  param = param, pressed = (curIv == 60)  },
		{ str = W("120秒 (2分間隔)"),         flags = 0, returnCode = "artemis_afk_iv_120", param = param, pressed = (curIv == 120) },
		{ str = W("180秒 (3分間隔・推奨)"),   flags = 0, returnCode = "artemis_afk_iv_180", param = param, pressed = (curIv == 180) },
		{ str = W("240秒 (4分間隔)"),         flags = 0, returnCode = "artemis_afk_iv_240", param = param, pressed = (curIv == 240) },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ Keep-Alive 送信間隔 (" .. tostring(curIv) .. "秒)"),
		0, 0, param, false, ivSub
	)

	local SL = Artemis and Artemis.SmartLogout
	local curIwMode = (SL and SL.GetIdleWarnMode and SL.GetIdleWarnMode()) or "dialog"
	local iwSub = {
		{ str = W("モダン警告ダイアログを表示 (残り60秒ゲージ・推奨)"), flags = 0, returnCode = "artemis_afk_iw_dialog",         param = param, pressed = (curIwMode == "dialog") },
		{ str = W("自動でKeep-Alive送信 (ポップアップなし・無音維持)"),  flags = 0, returnCode = "artemis_afk_iw_auto_keepalive", param = param, pressed = (curIwMode == "auto_keepalive") },
		{ str = W("自動でAFKモードをONにする"),                          flags = 0, returnCode = "artemis_afk_iw_auto_afk",       param = param, pressed = (curIwMode == "auto_afk") },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ 無操作警告(19分)受信時の動作"),
		0, 0, param, false, iwSub
	)
end

function AFK.HandleContextMenuReturnCode(returnCode, param)
	if type(returnCode) ~= "string" or not string.find(returnCode, "^artemis_afk_") then
		return false
	end

	if returnCode == "artemis_afk_toggle" then
		AFK.Toggle()
	elseif returnCode == "artemis_afk_ping" then
		AFK.KeepAliveDelta = 0
		AFK.SendSilentKeepAlive(true)
	elseif returnCode == "artemis_afk_autohide" then
		AFK.AutoHide = not AFK.AutoHide
		AFK.SaveSettings()
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFK設定] 開始時ハイド & 自動再ハイド: ") .. (AFK.AutoHide and W("ON") or W("OFF")),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif returnCode == "artemis_afk_overhead" then
		AFK.ShowOverhead = not AFK.ShowOverhead
		AFK.SaveSettings()
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFK設定] 頭上AFK経過時間表示: ") .. (AFK.ShowOverhead and W("ON") or W("OFF")),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif returnCode == "artemis_afk_chatlog" then
		AFK.ChatLog = not AFK.ChatLog
		AFK.SaveSettings()
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFK設定] チャット通信確認ログ: ") .. (AFK.ChatLog and W("ON") or W("OFF")),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif returnCode == "artemis_afk_banner" then
		AFK.ShowBanner = not AFK.ShowBanner
		AFK.SaveSettings()
		AFK.UpdateBannerUI()
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(
				W("[AFK設定] 画面上部AFK稼働バナー表示: ") .. (AFK.ShowBanner and W("ON") or W("OFF")),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif string.find(returnCode, "^artemis_afk_iv_") then
		local sec = tonumber(string.sub(returnCode, 16))
		if sec and sec >= 30 then
			AFK.KeepAliveInterval = sec
			AFK.KeepAliveDelta    = 0
			AFK.SaveSettings()
			AFK.UpdateBannerUI()
			if WindowUtils and WindowUtils.ChatPrint then
				WindowUtils.ChatPrint(
					W("[AFK設定] Keep-Alive 送信間隔: ") .. StringToWString(tostring(sec)) .. W("秒"),
					SystemData.ChatLogFilters.SYSTEM
				)
			end
		end
	elseif string.find(returnCode, "^artemis_afk_iw_") then
		local mode = string.sub(returnCode, 16)
		if Artemis and Artemis.SmartLogout and Artemis.SmartLogout.SetIdleWarnMode then
			Artemis.SmartLogout.SetIdleWarnMode(mode)
			if WindowUtils and WindowUtils.ChatPrint then
				local modeLabel = "モダン警告ダイアログを表示"
				if mode == "auto_keepalive" then
					modeLabel = "自動でKeep-Alive送信 (ポップアップなし)"
				elseif mode == "auto_afk" then
					modeLabel = "自動でAFKモードをON"
				end
				WindowUtils.ChatPrint(
					W("[切断防止設定] 無操作警告(19分)受信時の動作: ") .. W(modeLabel),
					SystemData.ChatLogFilters.SYSTEM
				)
			end
		end
	elseif returnCode == "artemis_afk_spawn_bar" then
		AFK.SpawnAFKBlockbar()
	end

	AFK.RegisterActionData()
	return true
end

function AFK.OpenStandaloneContextMenu()
	if not ContextMenu then return end
	ContextMenu.CleanUp()
	local param = { Standalone = true }
	AFK.AppendSlotContextMenu(param)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ 1枠AFKボタンを画面上に新規作成"),
		0, "artemis_afk_spawn_bar", param, false
	)
	ContextMenu.ActivateLuaContextMenu(AFK.HandleContextMenuReturnCode)
end

----------------------------------------------------------------
-- 8. ActionsWindow Registration & Cepa Compatibility Aliases
----------------------------------------------------------------
function AFK.RegisterActionData()
	if not ActionsWindow then return end
	ActionsWindow.ActionData = ActionsWindow.ActionData or {}

	local titleW, bodyW = AFK.BuildTooltipStrings()
	ActionsWindow.ActionData[AFK.ACTION_ID] = {
		type           = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 64,
		inActionWindow = true,
		iconId         = AFK.ICON_ID,
		nameString     = titleW,
		detailString   = bodyW,
		callback       = L"script Artemis.AFK.Toggle()",
	}

	if ActionsWindow.Groups then
		local function ensureInGroup(grpIdx, insertFirst)
			local grp = ActionsWindow.Groups[grpIdx]
			if grp and type(grp.index) == "table" then
				for _, id in ipairs(grp.index) do
					if id == AFK.ACTION_ID then
						return
					end
				end
				if insertFirst then
					table.insert(grp.index, 1, AFK.ACTION_ID)
				else
					table.insert(grp.index, AFK.ACTION_ID)
				end
			end
		end
		-- Group 1 (Items/Abilities - default open page) & Group 15 (Other)
		ensureInGroup(1, true)
		ensureInGroup(15, true)
	end
end

function AFK.Initialize()
	AFK.LoadSettings()
	AFK.RegisterActionData()

	-- Backward compatibility aliases for Hotbars shared with Cepa
	OverheadBar = OverheadBar or {}
	OverheadBar.ToggleAFK = AFK.Toggle
	Actions = Actions or {}
	Actions.ToggleAFK = AFK.Toggle

	-- Listen for server UPDATE_CHAR_PROFILE ack
	if SystemData and SystemData.Events and SystemData.Events.UPDATE_CHAR_PROFILE then
		WindowRegisterEventHandler("Root", SystemData.Events.UPDATE_CHAR_PROFILE, "Artemis.AFK.OnUpdateCharProfile")
	end

	-- Create hidden banner window ready for instant display
	AFK.CreateBanner()

	-- Register 1-second timer tick (zero per-frame overhead)
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("AFKManager1s", "1s", AFK.OnOneSecondTick)
	end

	AFK.UpdateAllVisuals()
end

function AFK.Shutdown()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("AFKManager1s")
	end
end
