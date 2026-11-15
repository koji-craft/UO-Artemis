----------------------------------------------------------------
-- Artemis Pattern-B Ornate Dark Fantasy Player Status HUD
-- File: Modules/PlayerHUD.lua
--
-- Implements the Pattern-B Ornate Dark Fantasy RPG Status HUD:
-- 1. 3D Medallion Emblems (Ruby Heart HP, Sapphire Orb MANA, Winged Lightning STAM)
-- 2. 3D Cylindrical Crystal/Potion Gauge Bars (234x18) with 25% ticks & glowing meniscus
-- 3. Dynamic Notoriety-Colored Frame (Blue / Orange / Red / Grey / Green / Gold)
-- 4. Ornate Gilded PEACE (3D Shield) / WAR (3D Crossed Swords) toggle button
-- 5. Three Footer Plaques with 3D Icons (Weight / Pet / Gold)
-- 6. Right-click menu for Scale (70%..100%), Frame Color Mode & Quick Actions
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.PlayerHUD = Artemis.PlayerHUD or {}

local HUD = Artemis.PlayerHUD
HUD.WindowName = "ArtemisPlayerHUD"
HUD.SCALE_SAVE_KEY = "ArtemisPlayerHUD_ScalePct"
HUD.FRAME_MODE_KEY = "ArtemisPlayerHUD_FrameColorMode" -- "both" or "hp_only"
HUD.SCALE_PRESETS = { 70, 80, 90, 100 }
HUD.BAR_MAX_W = 234
HUD.BAR_H = 18

HUD.RegisteredPlayerId = 0
HUD.LastWarMode = nil
HUD.LastHPTexture = ""
HUD.LastNotoIdx = -1
HUD.LastFrameMode = ""

-- Vivid Metallic Notoriety Frame Colors (for white/silver frame textures)
HUD.NotorietyFrameColors = {
	[1] = { r = 192, g = 204, b = 220 }, -- NONE (Silver-Grey)
	[2] = { r = 72,  g = 188, b = 255 }, -- INNOCENT (Royal Sky Blue)
	[3] = { r = 60,  g = 228, b = 64  }, -- FRIEND (UO Vivid Green)
	[4] = { r = 192, g = 204, b = 220 }, -- CANATTACK (Silver-Grey)
	[5] = { r = 175, g = 188, b = 205 }, -- CRIMINAL (Criminal Grey)
	[6] = { r = 255, g = 148, b = 48  }, -- ENEMY (Fiery Amber-Orange)
	[7] = { r = 255, g = 64,  b = 68  }, -- MURDERER (Crimson Red)
	[8] = { r = 255, g = 215, b = 68  }, -- INVULNERABLE (Royal Gold)
}

HUD.AntiqueGoldColor = { r = 218, g = 172, b = 78 }

HUD.TextLabels = {
	"HPValOutline",   "HPValShadow",   "HPValText",
	"ManaValOutline", "ManaValShadow", "ManaValText",
	"StamValOutline", "StamValShadow", "StamValText",
}
HUD.LastTextCache = {}

function HUD.GetPlayerId()
	local st = Artemis.DataStore and Artemis.DataStore.GetPlayerStatus and Artemis.DataStore.GetPlayerStatus() or nil
	local pid = (st and tonumber(st.playerId)) or (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	return pid
end

function HUD.EnsurePlayerRegistered(playerId)
	if not playerId or playerId <= 0 or HUD.RegisteredPlayerId == playerId then
		return
	end
	if RegisterWindowData and WindowData then
		if WindowData.MobileName and WindowData.MobileName.Type then
			pcall(RegisterWindowData, WindowData.MobileName.Type, playerId)
		end
		if WindowData.MobileStatus and WindowData.MobileStatus.Type then
			pcall(RegisterWindowData, WindowData.MobileStatus.Type, playerId)
		end
		if WindowData.HealthBarColor and WindowData.HealthBarColor.Type then
			pcall(RegisterWindowData, WindowData.HealthBarColor.Type, playerId)
		end
		HUD.RegisteredPlayerId = playerId
	end
end

function HUD.GetPlayerNotorietyIndex(playerId)
	if playerId and playerId > 0 and WindowData then
		if WindowData.MobileName and WindowData.MobileName[playerId] and WindowData.MobileName[playerId].Notoriety ~= nil then
			local n = (tonumber(WindowData.MobileName[playerId].Notoriety) or 0) + 1
			if n >= 2 and n <= 8 then
				return n
			end
		end
		if WindowData.MobileStatus and WindowData.MobileStatus[playerId] and WindowData.MobileStatus[playerId].Notoriety ~= nil then
			local n = (tonumber(WindowData.MobileStatus[playerId].Notoriety) or 0) + 1
			if n >= 2 and n <= 8 then
				return n
			end
		end
	end
	-- Default to 2 (INNOCENT / Blue Name) until server sends MobileName
	return 2
end

function HUD.GetFrameColorMode()
	if Interface and Interface.LoadString then
		local m = Interface.LoadString(HUD.FRAME_MODE_KEY, "both")
		if m == "hp_only" or m == "both" then
			return m
		end
	end
	return "both"
end

function HUD.SetFrameColorMode(mode)
	mode = (mode == "hp_only") and "hp_only" or "both"
	if Interface and Interface.SaveString then
		Interface.SaveString(HUD.FRAME_MODE_KEY, mode)
	end
	HUD.LastNotoIdx = -1
	HUD.Update()
end

function HUD.GetSavedScalePct()
	local raw = (Interface and Interface.LoadNumber) and Interface.LoadNumber(HUD.SCALE_SAVE_KEY, 100) or 100
	local pct = tonumber(raw) or 100
	if pct < 70 or pct > 100 then
		pct = 100
	end
	return pct
end

function HUD.SetWindowScalePct(pct)
	pct = math.max(70, math.min(100, math.floor((tonumber(pct) or 100) + 0.5)))
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(HUD.SCALE_SAVE_KEY, pct)
	end
	local win = HUD.WindowName
	if DoesWindowNameExist(win) then
		local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local winScale = baseScale * (pct / 100.0)
		WindowSetScale(win, winScale)
		for i = 1, #HUD.TextLabels do
			local lbl = win .. HUD.TextLabels[i]
			if DoesWindowNameExist(lbl) then
				WindowSetScale(lbl, winScale)
			end
		end
	end
end

function HUD.SetOutlinedLabel(win, baseName, str, colR, colG, colB)
	local s = tostring(str or "")
	local cacheKey = string.format("%s|%d,%d,%d", s, colR or 255, colG or 255, colB or 255)
	if HUD.LastTextCache[baseName] == cacheKey then
		return
	end
	HUD.LastTextCache[baseName] = cacheKey

	local W = (Artemis and Artemis.W) or StringToWString
	local wStr = W(s)
	local outlineName = win .. baseName .. "Outline"
	local shadowName  = win .. baseName .. "Shadow"
	local textName    = win .. baseName .. "Text"
	if DoesWindowNameExist(outlineName) then
		LabelSetText(outlineName, wStr)
		LabelSetTextColor(outlineName, 0, 0, 0)
	end
	if DoesWindowNameExist(shadowName) then
		LabelSetText(shadowName, wStr)
		LabelSetTextColor(shadowName, 0, 0, 0)
	end
	if DoesWindowNameExist(textName) then
		LabelSetText(textName, wStr)
		if colR and colG and colB then
			LabelSetTextColor(textName, colR, colG, colB)
		end
	end
end

function HUD.UpdateBarFill(fillWin, sparkWin, curVal, maxVal)
	if not DoesWindowNameExist(fillWin) then return 0 end
	local ratio = math.max(0.0, math.min(1.0, (tonumber(curVal) or 0) / math.max(1, tonumber(maxVal) or 1)))
	local fillW = math.floor(HUD.BAR_MAX_W * ratio + 0.5)
	if fillW <= 0 then
		WindowSetShowing(fillWin, false)
		if sparkWin and DoesWindowNameExist(sparkWin) then
			WindowSetShowing(sparkWin, false)
		end
	else
		WindowSetShowing(fillWin, true)
		WindowSetDimensions(fillWin, fillW, HUD.BAR_H)
		if sparkWin and DoesWindowNameExist(sparkWin) then
			WindowSetShowing(sparkWin, ratio > 0.02 and ratio < 0.995)
		end
	end
	return ratio
end

function HUD.OnWarButtonLButtonUp()
	if UserActionToggleWarMode then
		UserActionToggleWarMode()
	end
end

function HUD.OnWarButtonMouseOver()
	local win = HUD.WindowName .. "BtnWar"
	if DoesWindowNameExist(win .. "Icon") then
		WindowSetTintColor(win .. "Icon", 255, 255, 255)
		WindowSetAlpha(win .. "Icon", 1.0)
	end
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(win, Artemis.W("クリックで戦闘モード (War / Peace) を切り替えます"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function HUD.OnWarButtonMouseOverEnd()
	local win = HUD.WindowName .. "BtnWar"
	if DoesWindowNameExist(win .. "Icon") then
		WindowSetAlpha(win .. "Icon", 0.96)
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

function HUD.BuildSettingsSubMenuItems()
	local W = (Artemis and Artemis.W) or StringToWString
	local curPct = HUD.GetSavedScalePct()
	local curMode = HUD.GetFrameColorMode()
	local items = {
		{
			str = W("自分のコンパクトHPバーを引き抜く"),
			flags = 0,
			returnCode = 3101,
			param = 0,
		},
		{
			str = W("キャラクターシート (詳細ステータス)"),
			flags = 0,
			returnCode = 3104,
			param = 0,
		},
		{
			str = W(((curMode == "both") and "★ " or "    ") .. "枠色連動: 外枠＋HP枠をネーム色にする"),
			flags = 0,
			returnCode = 3201,
			param = "both",
		},
		{
			str = W(((curMode == "hp_only") and "★ " or "    ") .. "枠色連動: HP枠のみネーム色（外枠は金）"),
			flags = 0,
			returnCode = 3202,
			param = "hp_only",
		},
	}
	for i = 1, #HUD.SCALE_PRESETS do
		local pct = HUD.SCALE_PRESETS[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(items, {
			str = W(prefix .. "表示倍率: " .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = 3000 + pct,
			param = pct,
		})
	end
	return items
end

function HUD.OpenSettingsMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()
	local W = (Artemis and Artemis.W) or StringToWString
	local curPct = HUD.GetSavedScalePct()

	local scaleSubMenu = {}
	for i = 1, #HUD.SCALE_PRESETS do
		local pct = HUD.SCALE_PRESETS[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(scaleSubMenu, {
			str = W(prefix .. tostring(pct) .. "%"),
			flags = 0,
			returnCode = 3000 + pct,
			param = pct,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ステータスHUD 表示倍率 (" .. tostring(curPct) .. "%)"),
		0, 0, "null", false, scaleSubMenu
	)

	local curMode = HUD.GetFrameColorMode()
	local frameSubMenu = {
		{
			str = W(((curMode == "both") and "★ " or "    ") .. "外枠＋HP枠をネーム色にする"),
			flags = 0,
			returnCode = 3201,
			param = "both",
		},
		{
			str = W(((curMode == "hp_only") and "★ " or "    ") .. "HP枠のみネーム色（外枠は金）"),
			flags = 0,
			returnCode = 3202,
			param = "hp_only",
		},
	}
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ネーム色フレーム連動範囲"),
		0, 0, "null", false, frameSubMenu
	)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("自分のコンパクトHPバーを引き抜く"),
		0, 3101, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ペーパードールを開く (PD)"),
		0, 3102, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("バックパックを開く (Bag)"),
		0, 3103, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("キャラクターシート (詳細ステータス)"),
		0, 3104, 0, false
	)

	ContextMenu.ActivateLuaContextMenu(HUD.OnContextMenuSelection)
end

function HUD.OpenContextMenu(winName, flags)
	local pid = HUD.GetPlayerId()
	local isMod = (flags == SystemData.ButtonFlags.SHIFT) or (flags == SystemData.ButtonFlags.CONTROL)
	if not isMod and pid > 0 and ContextMenu and ContextMenu.RequestServerContextMenu then
		local W = (Artemis and Artemis.W) or StringToWString
		ContextMenu.RequestServerContextMenu(
			pid,
			{
				text = W("⚙ ステータスHUD設定・HPバー引抜"),
				flags = 0,
				returnCode = -999,
				subMenu = HUD.BuildSettingsSubMenuItems(),
			},
			HUD.OnContextMenuSelection,
			nil
		)
		return
	end
	HUD.OpenSettingsMenu()
end

function HUD.OnContextMenuSelection(returnCode, param)
	local code = tonumber(returnCode) or 0
	if code > 3000 and code <= 3100 then
		HUD.SetWindowScalePct(tonumber(param) or (code - 3000))
		return
	elseif code == 3201 then
		HUD.SetFrameColorMode("both")
		return
	elseif code == 3202 then
		HUD.SetFrameColorMode("hp_only")
		return
	end

	local pid = HUD.GetPlayerId()
	if code == 3101 then
		if pid > 0 and MobileHealthBar and MobileHealthBar.CreateHealthBar then
			MobileHealthBar.CreateHealthBar(pid, true)
		end
	elseif code == 3102 then
		if Artemis.PaperdollManager and Artemis.PaperdollManager.TogglePlayerPaperdoll then
			Artemis.PaperdollManager.TogglePlayerPaperdoll()
		elseif pid > 0 and UserActionUseItem then
			UserActionUseItem(pid, false)
		end
	elseif code == 3103 then
		if Actions and Actions.ToggleInventoryWindow then
			Actions.ToggleInventoryWindow()
		end
	elseif code == 3104 then
		if Artemis.MainMenu and Artemis.MainMenu.ToggleWindow then
			Artemis.MainMenu.ToggleWindow()
		end
	end
end

function HUD.Initialize()
	local UI = Artemis.UI
	local win = HUD.WindowName

	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
	HUD.LastTextCache = {}
	HUD.LastHPTexture = ""
	HUD.LastNotoIdx = -1
	CreateWindowFromTemplate(win, "ArtemisPlayerHUDTemplate", "Root")
	WindowSetDimensions(win, 280, 80)
	WindowSetMovable(win, true)

	-- Restore saved position or default anchor (x=24, y=64)
	local posKeyX = "ArtemisPosV3_" .. win .. "_X"
	local posKeyY = "ArtemisPosV3_" .. win .. "_Y"
	local savedX = (Interface and Interface.LoadNumber) and Interface.LoadNumber(posKeyX, nil) or nil
	local savedY = (Interface and Interface.LoadNumber) and Interface.LoadNumber(posKeyY, nil) or nil

	if savedX ~= nil and savedY ~= nil and savedX >= 0 and savedY >= 0 and savedX < 3000 and savedY < 2000 then
		UI.Anchor(win, "topleft", "Root", "topleft", savedX, savedY)
	else
		UI.Anchor(win, "topleft", "Root", "topleft", 24, 64)
	end

	UI.Windows[win] = {
		name      = win,
		movable   = true,
		savePos   = true,
		onLButtonDown = function()
			local pid = HUD.GetPlayerId()
			if pid > 0 and HandleSingleLeftClkTarget then
				HandleSingleLeftClkTarget(pid)
			end
		end,
		onLButtonUp = function()
			local pid = HUD.GetPlayerId()
			if pid > 0 and SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
				if DragSlotDropObjectToObject then
					DragSlotDropObjectToObject(pid)
				end
			end
		end,
		onLButtonDblClk = function()
			local pid = HUD.GetPlayerId()
			if pid > 0 and UserActionUseItem then
				UserActionUseItem(pid, false)
			end
		end,
		onRClick = function(winName, flags)
			HUD.OpenContextMenu(winName, flags)
		end,
	}

	-- Style glowing leading-edge meniscus sparks
	UI.ApplyStyle(win .. "HPSpark",   { r = 255, g = 240, b = 185, a = 0.92 })
	UI.ApplyStyle(win .. "ManaSpark", { r = 215, g = 245, b = 255, a = 0.92 })
	UI.ApplyStyle(win .. "StamSpark", { r = 255, g = 250, b = 120, a = 0.94 })

	-- Apply saved scale (70%..100%)
	HUD.SetWindowScalePct(HUD.GetSavedScalePct())

	WindowSetShowing(win, true)

	-- Register on 50ms FastTick for responsive combat feedback
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("PlayerHUDUpdate", "fast", HUD.Update)
	end

	HUD.Update()
end

function HUD.Update()
	local win = HUD.WindowName
	if not DoesWindowNameExist(win) or not Artemis.DataStore then
		return
	end
	local st = Artemis.DataStore.GetPlayerStatus()
	local pid = tonumber(st.playerId) or 0
	if pid > 0 then
		HUD.EnsurePlayerRegistered(pid)
	end

	-- 1. Update Notoriety-Colored HP Frame & Outer Frame (Blue / Orange / Red / Grey / Green / Gold)
	local notoIdx = HUD.GetPlayerNotorietyIndex(pid)
	local frameMode = HUD.GetFrameColorMode()
	if notoIdx ~= HUD.LastNotoIdx or frameMode ~= HUD.LastFrameMode then
		HUD.LastNotoIdx = notoIdx
		HUD.LastFrameMode = frameMode
		local notoCol = HUD.NotorietyFrameColors[notoIdx] or HUD.NotorietyFrameColors[2]
		if DoesWindowNameExist(win .. "HPFrame") then
			WindowSetTintColor(win .. "HPFrame", notoCol.r, notoCol.g, notoCol.b)
		end
		if DoesWindowNameExist(win .. "OuterFrame") then
			if frameMode == "hp_only" then
				WindowSetTintColor(win .. "OuterFrame", HUD.AntiqueGoldColor.r, HUD.AntiqueGoldColor.g, HUD.AntiqueGoldColor.b)
			else
				WindowSetTintColor(win .. "OuterFrame", notoCol.r, notoCol.g, notoCol.b)
			end
		end
	end

	-- 2. Check Poison / Mortal visual state for HP Fill Texture
	local visualState = 0
	if pid > 0 and WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[pid] then
		visualState = tonumber(WindowData.HealthBarColor[pid].VisualStateId) or 0
	end

	local hpTex = "hud_pat_b_hp_fill"
	if visualState == 1 then
		hpTex = "hud_pat_b_hp_poison"
	elseif visualState == 2 then
		hpTex = "hud_pat_b_hp_mortal"
	end

	if hpTex ~= HUD.LastHPTexture then
		HUD.LastHPTexture = hpTex
		if DoesWindowNameExist(win .. "HPFill") then
			DynamicImageSetTexture(win .. "HPFill", hpTex, 0, 0)
		end
	end

	-- 3. Update Centered HP / Mana / Stamina 3D Crystal Gauge Fills & Values
	HUD.UpdateBarFill(win .. "HPFill", win .. "HPSpark", st.curHealth, st.maxHealth)
	HUD.SetOutlinedLabel(win, "HPVal", string.format("%d / %d", st.curHealth, st.maxHealth), 255, 255, 255)

	HUD.UpdateBarFill(win .. "ManaFill", win .. "ManaSpark", st.curMana, st.maxMana)
	HUD.SetOutlinedLabel(win, "ManaVal", string.format("%d / %d", st.curMana, st.maxMana), 255, 255, 255)

	HUD.UpdateBarFill(win .. "StamFill", win .. "StamSpark", st.curStamina, st.maxStamina)
	HUD.SetOutlinedLabel(win, "StamVal", string.format("%d / %d", st.curStamina, st.maxStamina), 255, 255, 255)
end
