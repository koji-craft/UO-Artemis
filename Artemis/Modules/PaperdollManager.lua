----------------------------------------------------------------
-- Artemis Module: PaperdollManager.lua
-- 1. 3D (SA) Full-Body Avatar + Left/Right 19 Equipment Slots
-- 2. 5 Footer Action Buttons:
--    [Bag]   Backpack Toggle & Drag-Drop Target
--    [Skill] Skills Window (Active Skill Use / Drag / Lock Toggle)
--    [Prop]  Character Properties / Combat Stats Sheet
--    [Abil]  Weapon Primary/Secondary & Racial Abilities Panel
--    [Prof]  Character Profile Viewer
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.PaperdollManager = Artemis.PaperdollManager or {}

PaperdollWindow = PaperdollWindow or {}
PaperdollWindow.OpenPaperdolls        = PaperdollWindow.OpenPaperdolls        or {}
PaperdollWindow.RegisteredSlotObjects = PaperdollWindow.RegisteredSlotObjects or {}
PaperdollWindow.ActivePaperdollImage  = PaperdollWindow.ActivePaperdollImage  or 0
PaperdollWindow.ActivePaperdollObject = PaperdollWindow.ActivePaperdollObject or 0
PaperdollWindow.PendingReopen         = PaperdollWindow.PendingReopen         or {}
PaperdollWindow.DurabilityCache       = PaperdollWindow.DurabilityCache       or {}
PaperdollWindow.BlockClosing          = false

PaperdollWindow.HUMAN    = 1
PaperdollWindow.ELF      = 2
PaperdollWindow.GARGOYLE = 3

-- 3D Avatar Scale Configuration (1.0 = original full size; default = 0.8; adjustable 0.5 .. 1.0 in 0.1 steps)
PaperdollWindow.DEFAULT_AVATAR_SCALE = 0.8
PaperdollWindow.AVATAR_SCALE_MIN     = 0.5
PaperdollWindow.AVATAR_SCALE_MAX     = 1.0
PaperdollWindow.AVATAR_SCALE_STEP    = 0.1
PaperdollWindow.AVATAR_SCALE_CHOICES = { 0.5, 0.6, 0.7, 0.8, 0.9, 1.0 }

-- Paperdoll Window Scale Configuration (0.70 .. 1.00, step 0.05, default 1.00)
PaperdollWindow.DEFAULT_WINDOW_SCALE = 1.00
PaperdollWindow.WINDOW_SCALE_MIN     = 0.70
PaperdollWindow.WINDOW_SCALE_MAX     = 1.00
PaperdollWindow.WINDOW_SCALE_CHOICES = { 0.70, 0.75, 0.80, 0.85, 0.90, 0.95, 1.00 }

PaperdollWindow.PAPERDOLLSLOTID = {
    HEAD      = 1,
    NECK      = 2,
    TORSO     = 3,
    RIGHTHAND = 4,
    LEFTHAND  = 5,
    HANDS     = 6,
    EARRINGS  = 7,
    BRACELET  = 8,
    RING      = 9,
    ARMS      = 10,
    KILT      = 11,
    TALISMAN  = 12,
    FEET      = 13,
    TALONS    = 13,
    SHIRT     = 14,
    WAIST     = 15,
    SKIRT     = 16,
    WINGARMOR = 17,
    CLOAK     = 18,
    PANTS     = 19,
}

PaperdollWindow.BlankSlot = {
    [1]  = { name = "頭 (Head)",                   tid = 1079897, descTid = 1079916 },
    [2]  = { name = "首 (Neck)",                   tid = 1079898, descTid = 1079916 },
    [3]  = { name = "胴鎧 (Chest Armor)",          tid = 1079899, descTid = 1079916 },
    [4]  = { name = "右手・主武器 (Right Hand)",   tid = 1079900, descTid = 1079917 },
    [5]  = { name = "左手・盾/両手 (Left Hand)",   tid = 1079901, descTid = 1079918 },
    [6]  = { name = "手・グローブ (Hands)",        tid = 1079902, descTid = 1079916 },
    [7]  = { name = "耳飾り (Earrings)",           tid = 1079903, descTid = 1079919 },
    [8]  = { name = "腕輪 (Bracelet)",             tid = 1079904, descTid = 1079916 },
    [9]  = { name = "指輪 (Ring)",                 tid = 1079905, descTid = 1079920 },
    [10] = { name = "腕鎧 (Arms)",                 tid = 1079906, descTid = 1079917 },
    [11] = { name = "脚鎧 (Legs / Kilt)",          tid = 1079907, descTid = 1079916, tidTwo = 1115375 },
    [12] = { name = "タリスマン・護符 (Talisman)", tid = 1079908, descTid = 1079921 },
    [13] = { name = "足・靴 (Feet / Talons)",      tid = 1079909, descTid = nil,     tidTwo = 1115377 },
    [14] = { name = "シャツ (Shirt)",              tid = 1079910, descTid = nil },
    [15] = { name = "帯・エプロン (Waist)",        tid = 1079911, descTid = nil },
    [16] = { name = "スカート (Skirt)",            tid = 1079912, descTid = nil },
    [17] = { name = "ローブ・外套 (Torso Outer)",  tid = 1079913, descTid = nil,     tidTwo = 1115376 },
    [18] = { name = "背中・マント/矢筒 (Cloak/Quiver)", tid = 1079914, descTid = nil },
    [19] = { name = "ズボン (Pants)",              tid = 1079915, descTid = nil },
}

local function W(str)
    if Artemis and Artemis.W then
        return Artemis.W(str)
    end
    return towstring(str or "")
end

----------------------------------------------------------------
-- 1. Global Action Helper (Alt+P & ControlBar [PD] Button)
----------------------------------------------------------------
Actions = Actions or {}

function Actions.TogglePaperdollWindow()
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if not playerId or playerId == 0 then
        return
    end
    local windowName = "PaperdollWindow" .. playerId
    if DoesWindowNameExist(windowName) then
        DestroyWindow(windowName)
        Artemis.DataStore.SaveBoolean("PaperdollOpen", false)
    else
        UserActionUseItem(playerId, true)
        Artemis.DataStore.SaveBoolean("PaperdollOpen", true)
    end
end

----------------------------------------------------------------
-- 1b. 3D Avatar Scale & PD Window Scale Settings & Helpers
----------------------------------------------------------------
local function NormalizeAvatarScale(val)
    local n = tonumber(val) or PaperdollWindow.DEFAULT_AVATAR_SCALE
    n = math.floor(n * 10 + 0.5) / 10
    if n < PaperdollWindow.AVATAR_SCALE_MIN then n = PaperdollWindow.AVATAR_SCALE_MIN end
    if n > PaperdollWindow.AVATAR_SCALE_MAX then n = PaperdollWindow.AVATAR_SCALE_MAX end
    return n
end

local function NormalizeWindowScale(val)
    local n = tonumber(val) or PaperdollWindow.DEFAULT_WINDOW_SCALE
    n = math.floor(n * 20 + 0.5) / 20
    if n < PaperdollWindow.WINDOW_SCALE_MIN then n = PaperdollWindow.WINDOW_SCALE_MIN end
    if n > PaperdollWindow.WINDOW_SCALE_MAX then n = PaperdollWindow.WINDOW_SCALE_MAX end
    return n
end

function PaperdollWindow.GetAvatarScale()
    local raw = nil
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        raw = Artemis.Settings.Get("Paperdoll", "AvatarScale", nil)
    end
    if raw == nil and Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
        raw = Artemis.DataStore.LoadNumber("Paperdoll_AvatarScale", PaperdollWindow.DEFAULT_AVATAR_SCALE)
    end
    return NormalizeAvatarScale(raw)
end

function PaperdollWindow.GetWindowScale()
    local raw = nil
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        raw = Artemis.Settings.Get("Paperdoll", "WindowScale", nil)
    end
    if raw == nil and Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
        raw = Artemis.DataStore.LoadNumber("Paperdoll_WindowScale", PaperdollWindow.DEFAULT_WINDOW_SCALE)
    end
    return NormalizeWindowScale(raw)
end

function PaperdollWindow.RefreshAllOpenPaperdolls()
    if not PaperdollWindow.OpenPaperdolls then return end
    local winScale = PaperdollWindow.GetWindowScale()
    for id, isOpen in pairs(PaperdollWindow.OpenPaperdolls) do
        if isOpen then
            local winName = "PaperdollWindow" .. tostring(id)
            if DoesWindowNameExist(winName) then
                WindowSetScale(winName, winScale)
                PaperdollWindow.UpdateHeaderControls(id)
                PaperdollWindow.UpdatePaperdoll(winName, id)
            end
        end
    end
end

function PaperdollWindow.ApplyTheme()
    PaperdollWindow.RefreshAllOpenPaperdolls()
    if DoesWindowNameExist("ArtemisPropWindow") and WindowGetShowing("ArtemisPropWindow") then
        PaperdollWindow.RefreshPropWindow()
    end
    if DoesWindowNameExist("ArtemisSkillsWindow") and WindowGetShowing("ArtemisSkillsWindow") then
        PaperdollWindow.RefreshSkillsWindow()
    end
    if DoesWindowNameExist("CharacterAbilities") and WindowGetShowing("CharacterAbilities") and CharacterAbilities and CharacterAbilities.Refresh then
        CharacterAbilities.Refresh()
    end
end

function PaperdollWindow.SetAvatarScale(newScale)
    local s = NormalizeAvatarScale(newScale)
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
        Artemis.DataStore.SaveNumber("Paperdoll_AvatarScale", s)
    end
    if Artemis and Artemis.Settings and Artemis.Settings.Set then
        Artemis.Settings.Set("Paperdoll", "AvatarScale", s)
    else
        PaperdollWindow.RefreshAllOpenPaperdolls()
    end
end

function PaperdollWindow.SetWindowScale(newScale)
    local s = NormalizeWindowScale(newScale)
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
        Artemis.DataStore.SaveNumber("Paperdoll_WindowScale", s)
    end
    if Artemis and Artemis.Settings and Artemis.Settings.Set then
        Artemis.Settings.Set("Paperdoll", "WindowScale", s)
    else
        PaperdollWindow.RefreshAllOpenPaperdolls()
    end
end

function PaperdollWindow.OnAvatarScaleBtnClick()
    local cur = PaperdollWindow.GetAvatarScale()
    local nextVal = math.floor((cur + PaperdollWindow.AVATAR_SCALE_STEP) * 10 + 0.5) / 10
    if nextVal > (PaperdollWindow.AVATAR_SCALE_MAX + 0.01) then
        nextVal = PaperdollWindow.AVATAR_SCALE_MIN
    end
    PaperdollWindow.SetAvatarScale(nextVal)
end

function PaperdollWindow.OnAvatarScaleBtnRightClick()
    PaperdollWindow.BlockClosing = true
    if not ContextMenu then return end
    local curAvatar = PaperdollWindow.GetAvatarScale()
    local curWin    = PaperdollWindow.GetWindowScale()
    local curWinPct = math.floor(curWin * 100 + 0.5)
    local curAvPct  = math.floor(curAvatar * 100 + 0.5)

    local winScaleSub = {
        { str = W("70%"),         flags = 0, returnCode = "pd_win_scale_70",  param = 0.70, pressed = (curWinPct == 70)  },
        { str = W("75%"),         flags = 0, returnCode = "pd_win_scale_75",  param = 0.75, pressed = (curWinPct == 75)  },
        { str = W("80%"),         flags = 0, returnCode = "pd_win_scale_80",  param = 0.80, pressed = (curWinPct == 80)  },
        { str = W("85%"),         flags = 0, returnCode = "pd_win_scale_85",  param = 0.85, pressed = (curWinPct == 85)  },
        { str = W("90%"),         flags = 0, returnCode = "pd_win_scale_90",  param = 0.90, pressed = (curWinPct == 90)  },
        { str = W("95%"),         flags = 0, returnCode = "pd_win_scale_95",  param = 0.95, pressed = (curWinPct == 95)  },
        { str = W("100% (標準)"), flags = 0, returnCode = "pd_win_scale_100", param = 1.00, pressed = (curWinPct == 100) },
    }

    local avatarSub = {}
    for _, choice in ipairs(PaperdollWindow.AVATAR_SCALE_CHOICES) do
        local isCur = (math.abs(curAvatar - choice) < 0.04)
        local pct   = math.floor(choice * 100 + 0.5)
        local suffix = ""
        if math.abs(choice - 0.8) < 0.04 then
            suffix = " (標準)"
        elseif math.abs(choice - 1.0) < 0.04 then
            suffix = " (等倍)"
        end
        table.insert(avatarSub, {
            str        = W(string.format("%.1f (%d%%%s)", choice, pct, suffix)),
            flags      = 0,
            returnCode = "pd_scale_" .. string.format("%.1f", choice),
            param      = choice,
            pressed    = isCur,
        })
    end

    ContextMenu.CleanUp()
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ PD表示倍率 (" .. tostring(curWinPct) .. "%)"), 0, 0, curWin, false, winScaleSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ PD立ち絵サイズ (" .. tostring(curAvPct) .. "%)"), 0, 0, curAvatar, false, avatarSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("スキル一覧を開閉"), 0, "pd_toggle_skills", 0, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("キャラクタープロパティを開閉"), 0, "pd_toggle_props", 0, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("称号メニューを開く"), 0, "pd_open_titles", 0, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("忠誠度・カルマメニューを開く"), 0, "pd_open_loyalty", 0, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("ペーパードールを閉じる (Close)"), 0, "pd_close_window", 0, false)
    ContextMenu.ActivateLuaContextMenu(PaperdollWindow.AvatarScaleContextMenuCallback)
end

function PaperdollWindow.AvatarScaleContextMenuCallback(returnCode, param)
    if type(returnCode) == "string" then
        if string.sub(returnCode, 1, 13) == "pd_win_scale_" then
            local pct = tonumber(string.sub(returnCode, 14))
            local num = tonumber(param) or (pct and (pct / 100.0))
            if num then
                PaperdollWindow.SetWindowScale(num)
            end
        elseif string.sub(returnCode, 1, 9) == "pd_scale_" then
            local num = tonumber(param) or tonumber(string.sub(returnCode, 10))
            if num then
                PaperdollWindow.SetAvatarScale(num)
            end
        elseif returnCode == "pd_toggle_skills" then
            PaperdollWindow.ToggleSkillsWindow()
        elseif returnCode == "pd_toggle_props" then
            PaperdollWindow.ToggleCharacterSheet()
        elseif returnCode == "pd_open_titles" then
            PaperdollWindow.OpenTitlesMenu()
        elseif returnCode == "pd_open_loyalty" then
            PaperdollWindow.OpenLoyaltyRatingMenu()
        elseif returnCode == "pd_close_window" then
            local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
            if playerId ~= 0 and DoesWindowNameExist("PaperdollWindow" .. playerId) then
                Artemis.DataStore.SaveBoolean("PaperdollOpen", false)
                DestroyWindow("PaperdollWindow" .. playerId)
            end
        end
    end
end

function PaperdollWindow.RegisterSettingsModule()
    if not (Artemis and Artemis.Settings and Artemis.Settings.RegisterModule) then
        return
    end
    Artemis.Settings.RegisterModule("Paperdoll", {
        title = "ペーパードール",
        order = 20,
    }, {
        {
            key       = "WindowScale",
            label     = "① ペーパードール全体の表示倍率",
            shortDesc = "ウィンドウ全体の縮小・等倍サイズ設定",
            desc      = "ペーパードールウィンドウ全体の表示サイズを 0.70（70%）〜 1.00（100% 標準）の7段階で調整します。",
            type      = "number",
            default   = PaperdollWindow.DEFAULT_WINDOW_SCALE,
            choices   = PaperdollWindow.WINDOW_SCALE_CHOICES,
            onChange  = function(val)
                if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
                    Artemis.DataStore.SaveNumber("Paperdoll_WindowScale", NormalizeWindowScale(val))
                end
                PaperdollWindow.RefreshAllOpenPaperdolls()
            end,
        },
        {
            key       = "AvatarScale",
            label     = "② 立ち絵（3Dアバター）の表示倍率",
            shortDesc = "足元基準で中央キャラクターのみサイズ調整",
            desc      = "元の等倍を 1.0 として、足元位置を基準に中央の3Dキャラクター立ち絵を 0.5〜1.0（標準 0.8）でリサイズします。",
            type      = "number",
            default   = PaperdollWindow.DEFAULT_AVATAR_SCALE,
            choices   = PaperdollWindow.AVATAR_SCALE_CHOICES,
            onChange  = function(val)
                if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
                    Artemis.DataStore.SaveNumber("Paperdoll_AvatarScale", NormalizeAvatarScale(val))
                end
                PaperdollWindow.RefreshAllOpenPaperdolls()
            end,
        },
    })
end

----------------------------------------------------------------
-- 2. Styling & Header / Footer Controls
----------------------------------------------------------------
function PaperdollWindow.StyleButton(btnName, bgCol, borderCol, labelCol, labelStr, iconTex, iconTint)
    if not DoesWindowNameExist(btnName) then return end
    local bw, bh = WindowGetDimensions(btnName)
    if DoesWindowNameExist(btnName .. "Border") and borderCol then
        WindowSetTintColor(btnName .. "Border", borderCol.r, borderCol.g, borderCol.b)
        WindowSetAlpha(btnName .. "Border", borderCol.a or 0.95)
    end
    if DoesWindowNameExist(btnName .. "Bg") and bgCol then
        WindowSetTintColor(btnName .. "Bg", bgCol.r, bgCol.g, bgCol.b)
        WindowSetAlpha(btnName .. "Bg", bgCol.a or 0.92)
    end
    local iconElem = btnName .. "Icon"
    if iconTex and iconTex ~= "" and DoesWindowNameExist(iconElem) then
        DynamicImageSetTexture(iconElem, iconTex, 0, 0)
        DynamicImageSetTextureScale(iconElem, 20.0 / 64.0)
        WindowSetDimensions(iconElem, 20, 20)
        if iconTint then
            WindowSetTintColor(iconElem, iconTint.r or 255, iconTint.g or 255, iconTint.b or 255)
            WindowSetAlpha(iconElem, iconTint.a or 1.0)
        else
            WindowSetTintColor(iconElem, 255, 255, 255)
            WindowSetAlpha(iconElem, 1.0)
        end
        WindowSetShowing(iconElem, true)
        if DoesWindowNameExist(btnName .. "Label") then
            LabelSetText(btnName .. "Label", L"")
            WindowSetShowing(btnName .. "Label", false)
        end
        return
    elseif DoesWindowNameExist(iconElem) then
        WindowSetShowing(iconElem, false)
    end
    if DoesWindowNameExist(btnName .. "Label") then
        WindowSetShowing(btnName .. "Label", true)
        local sc = 0.85
        local winScale = PaperdollWindow.GetWindowScale and PaperdollWindow.GetWindowScale() or 1.0
        if bw and bh and bw > 4 and bh > 4 then
            WindowSetDimensions(
                btnName .. "Label",
                math.floor((bw - 4) / sc + 0.5),
                math.floor((bh - 4) / sc + 0.5)
            )
        end
        WindowSetScale(btnName .. "Label", sc * winScale)
        if labelStr ~= nil then
            LabelSetText(btnName .. "Label", W(labelStr))
        end
        if labelCol then
            LabelSetTextColor(btnName .. "Label", labelCol.r, labelCol.g, labelCol.b)
        end
    end
end

function PaperdollWindow.StyleActionBtn(btnName, labelStr, isActive, isAccent, iconTex)
    if not DoesWindowNameExist(btnName) then return end
    local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local actTxt = T.IsLightTheme and (T.BtnTextPrimary or { r = 32, g = 12, b = 0 }) or { r = 240, g = 246, b = 252 }
    local nrmTxt = T.IsLightTheme and (T.BtnTextNormal  or { r = 48, g = 24, b = 6 }) or { r = 215, g = 224, b = 236 }
    WindowSetDimensions(btnName, 28, 22)
    if isActive then
        PaperdollWindow.StyleButton(
            btnName,
            T.BtnPrimaryBG     or { r = 28, g = 74, b = 128, a = 0.96 },
            T.BtnPrimaryBorder or { r = 95, g = 180, b = 255, a = 1.00 },
            actTxt,
            labelStr,
            iconTex,
            { r = 255, g = 255, b = 255, a = 1.0 }
        )
    elseif isAccent then
        PaperdollWindow.StyleButton(
            btnName,
            { r = 24, g = 56, b = 42, a = 0.94 },
            { r = 72, g = 168, b = 115, a = 0.95 },
            { r = 195, g = 245, b = 215 },
            labelStr,
            iconTex,
            { r = 255, g = 255, b = 255, a = 1.0 }
        )
    else
        PaperdollWindow.StyleButton(
            btnName,
            T.BtnNormalBG     or { r = 22, g = 30, b = 44, a = 0.94 },
            T.BtnNormalBorder or { r = 68, g = 90, b = 122, a = 0.95 },
            nrmTxt,
            labelStr,
            iconTex,
            { r = 245, g = 248, b = 255, a = 0.96 }
        )
    end
end

function PaperdollWindow.UpdateHeaderControls(id)
    local windowName = "PaperdollWindow" .. id
    if not DoesWindowNameExist(windowName) then return end
    local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local wBorder = T.WindowBorder or { r = 52, g = 68, b = 92, a = 0.95 }
    local cBg     = T.ChromeBG     or { r = 12, g = 16, b = 24, a = 0.92 }
    local hBg     = T.HeaderBG     or { r = 14, g = 20, b = 30, a = 0.95 }
    local pdBgAlpha = T.IsLightTheme
        and math.max(0.84, math.min(0.96, cBg.a or 0.92))
        or math.max(0.52, math.min(0.96, (cBg.a or 0.92) - 0.34))

    if DoesWindowNameExist(windowName .. "ChromeBorder") then
        WindowSetTintColor(windowName .. "ChromeBorder", wBorder.r, wBorder.g, wBorder.b)
        WindowSetAlpha(windowName .. "ChromeBorder", T.IsLightTheme and 0.90 or 0.72)
    end
    if DoesWindowNameExist(windowName .. "ChromeBg") then
        WindowSetTintColor(windowName .. "ChromeBg", cBg.r, cBg.g, cBg.b)
        WindowSetAlpha(windowName .. "ChromeBg", pdBgAlpha)
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe(windowName .. "ChromeBg", 1.0, pdBgAlpha)
        end
    end

    if DoesWindowNameExist(windowName .. "HeaderBarBorder") then
        WindowSetTintColor(windowName .. "HeaderBarBorder", wBorder.r, wBorder.g, wBorder.b)
        WindowSetAlpha(windowName .. "HeaderBarBorder", wBorder.a or 0.95)
    end
    if DoesWindowNameExist(windowName .. "HeaderBarBg") then
        WindowSetTintColor(windowName .. "HeaderBarBg", hBg.r, hBg.g, hBg.b)
        WindowSetAlpha(windowName .. "HeaderBarBg", hBg.a or 0.95)
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe(windowName .. "HeaderBarBg", 1.0, hBg.a or 0.95)
        end
    end

    if DoesWindowNameExist(windowName .. "FooterBarBorder") then
        WindowSetTintColor(windowName .. "FooterBarBorder", wBorder.r, wBorder.g, wBorder.b)
        WindowSetAlpha(windowName .. "FooterBarBorder", wBorder.a or 0.95)
    end
    if DoesWindowNameExist(windowName .. "FooterBarBg") then
        WindowSetTintColor(windowName .. "FooterBarBg", hBg.r, hBg.g, hBg.b)
        WindowSetAlpha(windowName .. "FooterBarBg", hBg.a or 0.95)
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe(windowName .. "FooterBarBg", 1.0, hBg.a or 0.95)
        end
    end
    if DoesWindowNameExist(windowName .. "TitleName") then
        local nameSc   = 0.78
        local winScale = PaperdollWindow.GetWindowScale and PaperdollWindow.GetWindowScale() or 1.0
        local titleCol = T.IsLightTheme and (T.TextPrimary or { r = 52, g = 24, b = 4 }) or { r = 255, g = 220, b = 110 }
        WindowSetDimensions(
            windowName .. "TitleName",
            math.floor(320 / nameSc + 0.5),
            math.floor(60 / nameSc + 0.5)
        )
        WindowSetScale(windowName .. "TitleName", nameSc * winScale)
        LabelSetTextColor(windowName .. "TitleName", titleCol.r, titleCol.g, titleCol.b)
    end

    PaperdollWindow.StyleButton(
        windowName .. "CloseButton",
        { r = 115, g = 28, b = 36, a = 0.95 },
        { r = 235, g = 85, b = 85, a = 1.00 },
        { r = 255, g = 220, b = 220 },
        "X"
    )

    -- Check which sub-windows are currently open
    local bagOpen = false
    local pdData = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[id]
    if pdData and pdData.backpackId and pdData.backpackId ~= 0 then
        local bpWin = "ContainerWindow_" .. pdData.backpackId
        bagOpen = DoesWindowNameExist(bpWin) and WindowGetShowing(bpWin)
    end
    local skillOpen = DoesWindowNameExist("ArtemisSkillsWindow")  and WindowGetShowing("ArtemisSkillsWindow")
    local propOpen  = DoesWindowNameExist("ArtemisPropWindow")    and WindowGetShowing("ArtemisPropWindow")
    local abilOpen  = DoesWindowNameExist("CharacterAbilities")   and WindowGetShowing("CharacterAbilities")
    local profOpen  = DoesWindowNameExist("ArtemisProfileWindow") and WindowGetShowing("ArtemisProfileWindow")

    if DoesWindowNameExist(windowName .. "ToggleInventory") and ButtonSetPressedFlag then
        ButtonSetPressedFlag(windowName .. "ToggleInventory", bagOpen == true)
    end
    if DoesWindowNameExist(windowName .. "ToggleCharacterAbilities") and ButtonSetPressedFlag then
        ButtonSetPressedFlag(windowName .. "ToggleCharacterAbilities", abilOpen == true)
    end
    if DoesWindowNameExist(windowName .. "ToggleProfile") and ButtonSetPressedFlag then
        ButtonSetPressedFlag(windowName .. "ToggleProfile", profOpen == true)
    end

    local titlesBtn = windowName .. "ToggleTitles"
    if not DoesWindowNameExist(titlesBtn) and DoesWindowNameExist(windowName .. "ToggleCharacterSheet") then
        pcall(CreateWindowFromTemplate, titlesBtn, "PaperdollActionBtnTemplate", windowName)
        if DoesWindowNameExist(titlesBtn) then
            WindowSetDimensions(titlesBtn, 28, 22)
            WindowClearAnchors(titlesBtn)
            WindowAddAnchor(titlesBtn, "topright", windowName .. "ToggleCharacterSheet", "topleft", 4, 0)
            WindowRegisterCoreEventHandler(titlesBtn, "OnLButtonUp", "PaperdollWindow.OpenTitlesMenu")
            WindowRegisterCoreEventHandler(titlesBtn, "OnRButtonUp", "PaperdollWindow.OnAvatarScaleBtnRightClick")
            WindowRegisterCoreEventHandler(titlesBtn, "OnMouseOver", "PaperdollWindow.OnMouseOverActionBtn")
            WindowRegisterCoreEventHandler(titlesBtn, "OnMouseOverEnd", "PaperdollWindow.OnMouseOverActionBtnEnd")
        end
    end
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if DoesWindowNameExist(titlesBtn) and playerId ~= 0 then
        WindowSetShowing(titlesBtn, id == playerId)
    end

    PaperdollWindow.StyleActionBtn(windowName .. "ToggleSkills",         "スキル",     skillOpen, false, "ui_icon_pd_skills")
    PaperdollWindow.StyleActionBtn(windowName .. "ToggleCharacterSheet", "プロパティ", propOpen,  false, "ui_icon_pd_stats")
    PaperdollWindow.StyleActionBtn(titlesBtn,                            "称号",       false,     false, "ui_icon_pd_titles")

    if DoesWindowNameExist(windowName .. "AvatarScaleBtn") then
        WindowSetShowing(windowName .. "AvatarScaleBtn", false)
    end
end

----------------------------------------------------------------
-- 3. Equipped Item Icon Helper (Matches Backpack 54x54 Grid Slot Size)
----------------------------------------------------------------
function PaperdollWindow.StyleEquipSlotBox(element, hasItem)
    if not element or not DoesWindowNameExist(element) then return end
    local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local occBdr  = T.SlotOccupiedBorder or { r = 88,  g = 128, b = 182, a = 0.95 }
    local empBdr  = T.SlotEmptyBorder    or { r = 46,  g = 60,  b = 82,  a = 0.78 }
    local sBg     = T.SlotBG             or { r = 14,  g = 20,  b = 30,  a = 0.92 }
    local spotCol = T.SlotSpotlight      or { r = 187, g = 203, b = 227, a = 0.96 }
    local spotA   = (T.SlotSpotlightAlpha ~= nil) and T.SlotSpotlightAlpha or 0.96

    if DoesWindowNameExist(element .. "Border") then
        if hasItem then
            WindowSetTintColor(element .. "Border", occBdr.r, occBdr.g, occBdr.b)
            WindowSetAlpha(element .. "Border", 0.95)
        else
            WindowSetTintColor(element .. "Border", empBdr.r, empBdr.g, empBdr.b)
            WindowSetAlpha(element .. "Border", 0.76)
        end
    end
    if DoesWindowNameExist(element .. "SlotBg") then
        local slotAlpha = hasItem and 0.92 or 0.65
        WindowSetTintColor(element .. "SlotBg", sBg.r, sBg.g, sBg.b)
        WindowSetAlpha(element .. "SlotBg", slotAlpha)
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe(element .. "SlotBg", 0.75, slotAlpha)
        end
    end
    if DoesWindowNameExist(element .. "GradGlow") then
        if hasItem and spotA > 0.01 then
            WindowSetTintColor(element .. "GradGlow", spotCol.r, spotCol.g, spotCol.b)
            WindowSetAlpha(element .. "GradGlow", spotA)
            WindowSetShowing(element .. "GradGlow", true)
        else
            WindowSetShowing(element .. "GradGlow", false)
        end
    end
end

function PaperdollWindow.SetSlotItemIcon(elementIcon, item)
    if not elementIcon or not DoesWindowNameExist(elementIcon) or not item then
        return false
    end
    if EquipmentData and EquipmentData.UpdateItemIcon and ((item.objectType and item.objectType > 0) or (item.iconName and item.iconName ~= "")) then
        local w, h = EquipmentData.UpdateItemIcon(elementIcon, item)
        if w and w > 0 and h and h > 0 then
            return true
        end
    end
    local w = tonumber(item.newWidth) or 0
    local h = tonumber(item.newHeight) or 0
    local iconName = item.iconName or ""

    if iconName ~= "" and w > 0 and h > 0 then
        local baseScale = tonumber(item.iconScale) or 1.0
        WindowSetDimensions(elementIcon, w, h)
        DynamicImageSetTextureDimensions(elementIcon, w, h)
        DynamicImageSetTexture(elementIcon, iconName, 0, 0)
        DynamicImageSetCustomShader(elementIcon, "UOSpriteUIShader", { item.hueId or 0, item.objectType or 0 })
        DynamicImageSetTextureScale(elementIcon, baseScale)
        if item.hue and ((tonumber(item.hue.r) or 0) > 0 or (tonumber(item.hue.g) or 0) > 0 or (tonumber(item.hue.b) or 0) > 0) then
            WindowSetTintColor(elementIcon, tonumber(item.hue.r) or 255, tonumber(item.hue.g) or 255, tonumber(item.hue.b) or 255)
            local a = tonumber(item.hue.a) or 0
            WindowSetAlpha(elementIcon, (a > 0) and (a / 255) or 1.0)
        else
            WindowSetTintColor(elementIcon, 255, 255, 255)
            WindowSetAlpha(elementIcon, 1.0)
        end
        return true
    end
    return false
end

function PaperdollWindow.ApplyEmptySlotTexture(windowName, index, race)
    local button = windowName .. "ItemSlotButton" .. tostring(index)
    if not DoesWindowNameExist(button) then return end

    local tex = "slot_" .. tostring(index)
    if race == PaperdollWindow.GARGOYLE then
        if index == PaperdollWindow.PAPERDOLLSLOTID.SHIRT
            or index == PaperdollWindow.PAPERDOLLSLOTID.PANTS
            or index == PaperdollWindow.PAPERDOLLSLOTID.HEAD then
            tex = ""
        elseif index == PaperdollWindow.PAPERDOLLSLOTID.KILT then
            tex = "slot_11_garg"
        elseif index == PaperdollWindow.PAPERDOLLSLOTID.WINGARMOR then
            tex = "slot_16_garg"
        elseif index == PaperdollWindow.PAPERDOLLSLOTID.TALONS then
            tex = "slot_13_garg"
        end
    end

    ButtonSetTexture(button, InterfaceCore.ButtonStates.STATE_NORMAL, tex, 0, 0)
    ButtonSetTexture(button, InterfaceCore.ButtonStates.STATE_NORMAL_HIGHLITE, tex, 0, 0)
    ButtonSetTexture(button, InterfaceCore.ButtonStates.STATE_PRESSED, tex, 0, 0)
    ButtonSetTexture(button, InterfaceCore.ButtonStates.STATE_DISABLED, tex, 0, 0)
end

----------------------------------------------------------------
-- 4. Paperdoll Window Lifecycle (Initialize / Shutdown / Update)
----------------------------------------------------------------
function PaperdollWindow.Initialize()
    local id = SystemData.Paperdoll.Id
    if not id or id == 0 then return end

    local windowName = "PaperdollWindow" .. id
    WindowSetId(windowName, id)
    WindowSetScale(windowName, PaperdollWindow.GetWindowScale())
    if DoesWindowNameExist(windowName .. "ToggleInventory") then
        WindowSetId(windowName .. "ToggleInventory", id)
    end

    RegisterWindowData(WindowData.Paperdoll.Type, id)
    RegisterWindowData(WindowData.PlayerStatus.Type, 0)
    RegisterWindowData(WindowData.MobileStatus.Type, id)

    WindowRegisterEventHandler(windowName, WindowData.Paperdoll.Event, "PaperdollWindow.HandleUpdatePaperdollEvent")
    WindowRegisterEventHandler(windowName, WindowData.ObjectInfo.Event, "PaperdollWindow.HandleUpdateObjectEvent")
    WindowRegisterEventHandler(windowName, SystemData.Events.UPDATE_CHAR_PROFILE, "PaperdollWindow.UpdateCharProfile")

    PaperdollWindow.OpenPaperdolls[id] = true
    if PaperdollWindow.PendingReopen then
        PaperdollWindow.PendingReopen[id] = nil
    end

    -- Display 3-line character name & titles in the bottom box
    PaperdollWindow.SavedTitles = PaperdollWindow.SavedTitles or {}
    if SystemData.Paperdoll.Name and SystemData.Paperdoll.Name ~= L"" then
        PaperdollWindow.SavedTitles[id] = SystemData.Paperdoll.Name
    end
    local rawTitle = PaperdollWindow.SavedTitles[id] or (WindowData.MobileStatus and WindowData.MobileStatus[id] and WindowData.MobileStatus[id].MobileName)
    if rawTitle and rawTitle ~= L"" then
        local multiLineName = wstring.gsub(rawTitle, L", ", L"<BR>")
        LabelSetText(windowName .. "TitleName", multiLineName)
    else
        LabelSetText(windowName .. "TitleName", W("Paperdoll"))
    end

    local playerId = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    local isPlayer = (id == playerId)

    -- Restore saved screen position for player paperdoll
    if isPlayer then
        Artemis.DataStore.SaveBoolean("PaperdollOpen", true)
        local savedX = Artemis.DataStore.LoadNumber("Artemis_PaperdollPosX", -9999)
        local savedY = Artemis.DataStore.LoadNumber("Artemis_PaperdollPosY", -9999)
        if savedX >= 0 and savedY >= 0 then
            WindowClearAnchors(windowName)
            WindowAddAnchor(windowName, "topleft", "Root", "topleft", savedX, savedY)
        end
    end

    -- Hide player-only buttons on other mobiles' paperdolls
    if DoesWindowNameExist(windowName .. "ToggleSkills") then
        WindowSetShowing(windowName .. "ToggleSkills", isPlayer)
    end
    if DoesWindowNameExist(windowName .. "ToggleCharacterSheet") then
        WindowSetShowing(windowName .. "ToggleCharacterSheet", isPlayer)
    end
    if DoesWindowNameExist(windowName .. "ToggleTitles") then
        WindowSetShowing(windowName .. "ToggleTitles", isPlayer)
    end
    if DoesWindowNameExist(windowName .. "ToggleCharacterAbilities") then
        WindowSetShowing(windowName .. "ToggleCharacterAbilities", isPlayer)
    end

    PaperdollWindow.UpdateHeaderControls(id)
    PaperdollWindow.UpdatePaperdoll(windowName, id)
    WindowSetShowing(windowName, true)
    if Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OnPaperdollOpened then
        pcall(Artemis.OneOnReferee.OnPaperdollOpened, id, windowName)
    end
end

function PaperdollWindow.SavePlayerPaperdollPosition(windowName)
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if not playerId or playerId == 0 then return end
    windowName = windowName or ("PaperdollWindow" .. tostring(playerId))
    if windowName ~= ("PaperdollWindow" .. tostring(playerId)) or not DoesWindowNameExist(windowName) then
        return
    end
    if Artemis and Artemis.UILock and not Artemis._AllowPositionSaveDuringLock then
        return
    end
    local sx, sy = WindowGetScreenPosition(windowName)
    if sx and sy then
        local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
        local ux = math.floor((sx / scale) + 0.5)
        local uy = math.floor((sy / scale) + 0.5)
        if ux >= 0 and uy >= 0 and ux < 3000 and uy < 2000 then
            Artemis.DataStore.SaveNumber("Artemis_PaperdollPosX", ux)
            Artemis.DataStore.SaveNumber("Artemis_PaperdollPosY", uy)
        end
    end
end

function PaperdollWindow.Shutdown()
    local activeWnd = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
    local id = (activeWnd and WindowGetId(activeWnd)) or 0
    if id == 0 and WindowUtils and WindowUtils.GetActiveDialog then
        id = WindowGetId(WindowUtils.GetActiveDialog()) or 0
    end
    if not id or id == 0 then return end

    local windowName = "PaperdollWindow" .. id
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0

    if id == playerId and DoesWindowNameExist(windowName) and not (Artemis and Artemis._SuppressTemplateCloseSave) then
        PaperdollWindow.SavePlayerPaperdollPosition(windowName)
    end
    if Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OnPaperdollShutdown then
        pcall(Artemis.OneOnReferee.OnPaperdollShutdown, id, windowName)
    end

    if PaperdollWindow.RegisteredSlotObjects[id] then
        local toRelease = PaperdollWindow.RegisteredSlotObjects[id]
        PaperdollWindow.RegisteredSlotObjects[id] = nil
        for slotIndex, itemId in pairs(toRelease) do
            if itemId and itemId ~= 0 and (not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(itemId, nil)) then
                pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, itemId)
            end
        end
    end

    if id ~= playerId then
        if WindowData and WindowData.Paperdoll and WindowData.Paperdoll[id] then
            pcall(UnregisterWindowData, WindowData.Paperdoll.Type, id)
        end
        if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[id] then
            pcall(UnregisterWindowData, WindowData.MobileStatus.Type, id)
        end
    end

    if PaperdollWindow.ActivePaperdollImage == id then
        PaperdollWindow.ActivePaperdollImage  = 0
        PaperdollWindow.ActivePaperdollObject = 0
    end

    if ItemProperties and ItemProperties.GetCurrentWindow and ItemProperties.GetCurrentWindow() == windowName then
        ItemProperties.ClearMouseOverItem()
    end

    if ClosePaperdoll then
        pcall(ClosePaperdoll, id)
    end
    PaperdollWindow.OpenPaperdolls[id] = nil
end

function PaperdollWindow.HandleUpdatePaperdollEvent()
    local windowName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
    local id = WindowData and WindowData.UpdateInstanceId
    if windowName and id then
        PaperdollWindow.UpdatePaperdoll(windowName, id)
        if Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OnPaperdollUpdated then
            pcall(Artemis.OneOnReferee.OnPaperdollUpdated, id)
        end
    end
end

function PaperdollWindow.HandleUpdateObjectEvent()
    local windowName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not windowName or not DoesWindowNameExist(windowName) then return end
    local paperdollId = WindowGetId(windowName)
    local updateId = WindowData and WindowData.UpdateInstanceId
    if not paperdollId or not updateId or not WindowData.Paperdoll or not WindowData.Paperdoll[paperdollId] then
        return
    end
    local pdData = WindowData.Paperdoll[paperdollId]
    local numSlots = tonumber(pdData.numSlots) or 19
    for index = 1, numSlots do
        local slotEntry = pdData[index]
        if slotEntry and slotEntry.slotId == updateId then
            local elementIcon = windowName .. "ItemSlotButton" .. tostring(index) .. "SquareIcon"
            local item = WindowData.ObjectInfo and WindowData.ObjectInfo[updateId]
            if item then
                if PaperdollWindow.SetSlotItemIcon(elementIcon, item) then
                    WindowSetShowing(elementIcon, true)
                end
            end
            break
        end
    end
end

function PaperdollWindow.ExtractSlotMetadata(objectId, ignoreOptimistic)
    local meta = {
        ready         = false,
        hasDurability = false,
        dur           = nil,
        isInsured     = false,
        isBlessed     = false,
        isCursed      = false,
        containerQty  = nil,
    }
    if not objectId or objectId == 0 or not WindowData or not WindowData.ItemProperties then
        meta.ready = true
        return meta
    end

    local needUnreg = false
    if not WindowData.ItemProperties[objectId] then
        pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
        needUnreg = true
    end

    local data = WindowData.ItemProperties[objectId]
    if data and data.PropertiesTids and #data.PropertiesTids > 0 then
        meta.ready = true

        -- 1. Scan PropertiesTids for Insured / Blessed / Cursed / Container / Ninja Belt
        local hasNinjaBelt = false
        local hasContainerTid = false
        for i = 1, #data.PropertiesTids do
            local tid = tonumber(data.PropertiesTids[i]) or 0
            if tid == 1061682 then
                meta.isInsured = true
            elseif tid == 1038021 or tid == 1075210 or tid == 1155536 then
                meta.isBlessed = true
            elseif tid == 1049643 then
                meta.isCursed = true
            elseif tid == 1030128 or tid == 1030203 then
                hasNinjaBelt = true
            elseif tid == 1072241 or tid == 1073839 or tid == 1073840 or tid == 1073841 then
                hasContainerTid = true
            end
        end

        -- Fallback text check on PropertiesList for custom/localized Blessed/Insured
        if not meta.isInsured and not meta.isBlessed and data.PropertiesList then
            for i = 1, #data.PropertiesList do
                local lineW = data.PropertiesList[i]
                if lineW and wstring and wstring.find then
                    local low = wstring.lower(lineW)
                    if wstring.find(low, L"insured") or wstring.find(lineW, W("保険")) then
                        meta.isInsured = true
                    elseif wstring.find(low, L"blessed") or wstring.find(lineW, W("ブレス")) then
                        meta.isBlessed = true
                    end
                end
            end
        end

        -- 2. Scan PropertiesTidsParams for Durability (@1060639), Quiver Ammo (@1075085), Container Contents (@1072241/1073839/1073840/1073841)
        local params = data.PropertiesTidsParams
        local ammoQty = nil
        local contQty = nil
        local beltQty = nil
        if params then
            for i = 1, #params do
                local p = params[i]
                local pStr = (p ~= nil) and tostring(p) or ""
                if string.sub(pStr, 1, 1) == "@" then
                    local tidNum = tonumber(string.sub(pStr, 2))
                    if tidNum == 1060639 then
                        local curVal = tonumber(tostring(params[i + 1] or ""))
                        local maxVal = tonumber(tostring(params[i + 2] or ""))
                        if curVal and maxVal and maxVal > 0 then
                            meta.hasDurability = true
                            meta.dur = { Current = curVal, Max = maxVal }
                        end
                    elseif tidNum == 1075085 then
                        -- Quiver Ammo: ~1_val~/~2_val~
                        local raw = string.gsub(tostring(params[i + 1] or ""), ",", "")
                        local q = tonumber(raw)
                        if q ~= nil then
                            ammoQty = q
                        end
                    elseif tidNum == 1072241 or tidNum == 1073839 or tidNum == 1073840 or tidNum == 1073841 then
                        -- Container Contents: ~1_COUNT~...
                        local raw = string.gsub(tostring(params[i + 1] or ""), ",", "")
                        local q = tonumber(raw)
                        if q ~= nil then
                            contQty = q
                        end
                    elseif hasNinjaBelt and tidNum == 1060584 then
                        local raw = string.gsub(tostring(params[i + 1] or ""), ",", "")
                        local q = tonumber(raw)
                        if q ~= nil then
                            beltQty = q
                        end
                    end
                end
            end
        end

        -- Also check if ContainerWindow has live ContainedItems sum (e.g. open Quiver / Pouch)
        local liveContSum = nil
        if (ammoQty ~= nil or hasContainerTid) and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId] then
            local cData = WindowData.ContainerWindow[objectId]
            if cData.ContainedItems and cData.numItems and cData.numItems > 0 then
                local totalStack = 0
                for k = 1, cData.numItems do
                    local cEntry = cData.ContainedItems[k]
                    local cObjId = cEntry and cEntry.objectId or 0
                    local cInfo  = (cObjId ~= 0 and WindowData.ObjectInfo) and WindowData.ObjectInfo[cObjId] or nil
                    if cInfo and cInfo.quantity and cInfo.quantity > 0 then
                        totalStack = totalStack + cInfo.quantity
                    else
                        totalStack = totalStack + 1
                    end
                end
                liveContSum = totalStack
            elseif cData.numItems == 0 then
                liveContSum = 0
            end
        end

        if ammoQty ~= nil then
            meta.containerQty = ammoQty
        elseif liveContSum ~= nil then
            meta.containerQty = liveContSum
        elseif contQty ~= nil then
            meta.containerQty = contQty
        elseif beltQty ~= nil then
            meta.containerQty = beltQty
        end
    end

    if needUnreg then
        pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
    end

    if not ignoreOptimistic and PaperdollWindow.InsureOptimistic and PaperdollWindow.InsureOptimistic[objectId] then
        local opt = PaperdollWindow.InsureOptimistic[objectId]
        local now = (Interface and Interface.TimeSinceLogin) or 0
        if now <= (opt.expireAt or 0) then
            meta.isInsured = (opt.isInsured == true)
        else
            PaperdollWindow.InsureOptimistic[objectId] = nil
        end
    end

    return meta
end

function PaperdollWindow.ComputeDurabilityBarColor(ratio)
    local r, g, b
    if ratio >= 0.5 then
        -- 0.5 .. 1.0: Smooth gradient from Yellow-Orange (250, 195, 25) to Vivid Green (35, 220, 75)
        local t = (ratio - 0.5) / 0.5
        r = math.floor(250 + (35 - 250) * t + 0.5)
        g = math.floor(195 + (220 - 195) * t + 0.5)
        b = math.floor(25  + (75 - 25)  * t + 0.5)
    else
        -- 0.0 .. 0.5: Smooth gradient from Vivid Red (245, 40, 40) to Yellow-Orange (250, 195, 25)
        local t = math.max(0.0, ratio / 0.5)
        r = math.floor(245 + (250 - 245) * t + 0.5)
        g = math.floor(40  + (195 - 40)  * t + 0.5)
        b = math.floor(40  + (25 - 40)   * t + 0.5)
    end
    return r, g, b
end

function PaperdollWindow.UpdatePaperdoll(windowName, paperdollId)
    if not windowName or not DoesWindowNameExist(windowName) then return end
    if paperdollId ~= WindowGetId(windowName) then return end

    WindowSetScale(windowName, PaperdollWindow.GetWindowScale())
    PaperdollWindow.UpdateHeaderControls(paperdollId)

    local mobileData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[paperdollId]
    local race   = (mobileData and tonumber(mobileData.Race)) or PaperdollWindow.HUMAN
    local gender = (mobileData and tonumber(mobileData.Gender)) or 0
    local playerId = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    local anyPendingProps = false

    -- 1. Update All 19 Equipment Slots
    local pdData = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    if pdData then
        local numSlots = tonumber(pdData.numSlots) or 19
        for index = 1, numSlots do
            local element            = windowName .. "ItemSlotButton" .. tostring(index)
            local elementIcon        = element .. "SquareIcon"
            local elementSquareDMG   = element .. "SquareDamage"
            local elementRoundDMG    = element .. "RoundDamage"
            local elementSquareBrk   = element .. "SquareBroken"
            local elementRoundBrk    = element .. "RoundBroken"
            local elementDurBarBg    = element .. "DurBarBg"
            local elementDurBarFill  = element .. "DurBarFill"
            local elementInsRing     = element .. "InsuredRing"
            local elementInsHole     = element .. "InsuredHole"
            local elementQtyLabel    = element .. "Quantity"

            if DoesWindowNameExist(element) then
                WindowSetShowing(elementSquareDMG, false)
                WindowSetShowing(elementRoundDMG, false)
                WindowSetShowing(elementSquareBrk, false)
                WindowSetShowing(elementRoundBrk, false)
                if DoesWindowNameExist(elementDurBarBg) then
                    WindowSetShowing(elementDurBarBg, false)
                end
                if DoesWindowNameExist(elementDurBarFill) then
                    WindowSetShowing(elementDurBarFill, false)
                end
                if DoesWindowNameExist(elementInsRing) then
                    WindowSetShowing(elementInsRing, false)
                end
                if DoesWindowNameExist(elementInsHole) then
                    WindowSetShowing(elementInsHole, false)
                end
                if DoesWindowNameExist(elementQtyLabel) then
                    LabelSetText(elementQtyLabel, L"")
                    WindowSetShowing(elementQtyLabel, false)
                end

                local slotEntry = pdData[index]
                local itemId = (slotEntry and tonumber(slotEntry.slotId)) or 0
                PaperdollWindow.StyleEquipSlotBox(element, itemId ~= 0)

                if itemId == 0 then
                    if paperdollId == playerId then
                        PaperdollWindow.DurabilityCache[index] = nil
                    end
                    if PaperdollWindow.RegisteredSlotObjects[paperdollId] and PaperdollWindow.RegisteredSlotObjects[paperdollId][index] then
                        local oldId = PaperdollWindow.RegisteredSlotObjects[paperdollId] and PaperdollWindow.RegisteredSlotObjects[paperdollId][index]
                        PaperdollWindow.RegisteredSlotObjects[paperdollId][index] = nil
                        if oldId and oldId ~= 0 and (not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(oldId, nil)) then
                            pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oldId)
                        end
                    end
                    WindowSetShowing(elementIcon, false)
                    PaperdollWindow.ApplyEmptySlotTexture(windowName, index, race)
                else
                    ButtonSetTexture(element, InterfaceCore.ButtonStates.STATE_NORMAL, "", 0, 0)
                    ButtonSetTexture(element, InterfaceCore.ButtonStates.STATE_NORMAL_HIGHLITE, "", 0, 0)
                    ButtonSetTexture(element, InterfaceCore.ButtonStates.STATE_PRESSED, "", 0, 0)
                    ButtonSetTexture(element, InterfaceCore.ButtonStates.STATE_DISABLED, "", 0, 0)

                    if not PaperdollWindow.RegisteredSlotObjects[paperdollId] then
                        PaperdollWindow.RegisteredSlotObjects[paperdollId] = {}
                    end
                    local prevId = PaperdollWindow.RegisteredSlotObjects[paperdollId][index]
                    PaperdollWindow.RegisteredSlotObjects[paperdollId][index] = itemId
                    if prevId and prevId ~= itemId and prevId ~= 0 and (not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(prevId, nil)) then
                        pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, prevId)
                    end
                    if not (WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]) then
                        pcall(RegisterWindowData, WindowData.ObjectInfo.Type, itemId)
                    end

                    local objInfo = WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
                    if objInfo and PaperdollWindow.SetSlotItemIcon(elementIcon, objInfo) then
                        -- Rendered from ObjectInfo at 1.0x backpack size
                    elseif slotEntry and PaperdollWindow.SetSlotItemIcon(elementIcon, slotEntry) then
                        -- Rendered from slotEntry at 1.0x backpack size
                    elseif objInfo and objInfo.objectType and objInfo.objectType > 0 and WindowUtils and WindowUtils.DrawObjectIcon then
                        WindowUtils.DrawObjectIcon(objInfo.objectType, objInfo.hueId or 0, elementIcon, 48, 48)
                    elseif slotEntry and slotEntry.objectType and slotEntry.objectType > 0 and WindowUtils and WindowUtils.DrawObjectIcon then
                        WindowUtils.DrawObjectIcon(slotEntry.objectType, slotEntry.hueId or 0, elementIcon, 48, 48)
                    end

                    WindowClearAnchors(elementIcon)
                    WindowAddAnchor(elementIcon, "center", element, "center", 1, 0)
                    WindowSetShowing(elementIcon, true)

                    -- Extract Slot Metadata (Durability, Insurance/Bless, Quiver/Container Quantity)
                    local meta = PaperdollWindow.ExtractSlotMetadata(itemId)
                    if not meta.ready then
                        anyPendingProps = true
                    end

                    -- (A) Left Vertical Durability Bar (Gradient Green -> Yellow/Orange -> Red, or Constant Green if no durability)
                    local maxBarH = 34
                    local ratio   = 1.0
                    if meta.hasDurability and meta.dur and meta.dur.Max > 0 then
                        ratio = math.max(0.0, math.min(1.0, meta.dur.Current / meta.dur.Max))
                        if paperdollId == playerId then
                            PaperdollWindow.DurabilityCache[index] = meta.dur
                        end
                    end
                    local fillH = math.max(2, math.floor(maxBarH * ratio + 0.5))
                    if meta.hasDurability and meta.dur and meta.dur.Current == 0 then
                        fillH = 2
                    end
                    local barR, barG, barB = PaperdollWindow.ComputeDurabilityBarColor(ratio)

                    if DoesWindowNameExist(elementDurBarBg) and DoesWindowNameExist(elementDurBarFill) then
                        WindowSetTintColor(elementDurBarBg, 8, 12, 18)
                        WindowSetAlpha(elementDurBarBg, 0.70)
                        WindowSetShowing(elementDurBarBg, true)

                        WindowSetDimensions(elementDurBarFill, 3, fillH)
                        WindowSetTintColor(elementDurBarFill, barR, barG, barB)
                        WindowSetAlpha(elementDurBarFill, 0.98)
                        WindowSetShowing(elementDurBarFill, true)
                    end

                    -- (B) Bottom-Right Insurance / Uninsured Shield Badge Icon (Click to Toggle Item Insurance)
                    if DoesWindowNameExist(elementInsRing) then
                        WindowSetId(elementInsRing, index)
                        if (meta.isInsured or meta.isBlessed) and not meta.isCursed then
                            -- Insured or Blessed: Blue 3D Shield Icon
                            DynamicImageSetTexture(elementInsRing, "ui_icon_pd_insured", 0, 0)
                        else
                            -- Uninsured (or Cursed): Red Warning 3D Shield Icon
                            DynamicImageSetTexture(elementInsRing, "ui_icon_pd_uninsured", 0, 0)
                        end
                        WindowSetTintColor(elementInsRing, 255, 255, 255)
                        WindowSetAlpha(elementInsRing, 1.0)
                        WindowSetShowing(elementInsRing, true)
                    end

                    -- (C) Bottom-Left Container / Quiver Quantity (only shown for container/ammo items)
                    if meta.containerQty ~= nil and DoesWindowNameExist(elementQtyLabel) then
                        LabelSetText(elementQtyLabel, W(tostring(meta.containerQty)))
                        LabelSetTextColor(elementQtyLabel, 255, 255, 255)
                        WindowSetShowing(elementQtyLabel, true)
                    end
                end
                WindowSetShowing(element, true)
            end
        end
    end
    PaperdollWindow.PendingDurabilityRefresh = anyPendingProps

    -- 2. Render 3D (SA) Full-Body Avatar Anchored to Bottom (Feet Baseline)
    local textureData = SystemData and SystemData.PaperdollTexture and SystemData.PaperdollTexture[paperdollId]
    if not textureData then return end

    local texWin  = windowName .. "Texture"
    local texName = "paperdoll_texture" .. paperdollId

    local raceAdjX = 5
    if race == PaperdollWindow.GARGOYLE then
        raceAdjX = (gender == 1) and -10 or 0
    else
        raceAdjX = (gender == 1) and -5 or 5
    end

    local winW = 336
    local winH = 500
    WindowSetDimensions(windowName, winW, winH)
    if DoesWindowNameExist(windowName .. "HeaderBar") then
        WindowSetDimensions(windowName .. "HeaderBar", winW, 28)
    end
    if DoesWindowNameExist(windowName .. "FooterBar") then
        WindowSetDimensions(windowName .. "FooterBar", winW, 66)
    end
    if DoesWindowNameExist(windowName .. "TitleName") then
        PaperdollWindow.SavedTitles = PaperdollWindow.SavedTitles or {}
        local rawTitle = PaperdollWindow.SavedTitles[paperdollId] or (mobileData and mobileData.MobileName)
        if rawTitle and rawTitle ~= L"" then
            if paperdollId == playerId and Artemis and Artemis.ResolvePlayerStreamerAlias then
                rawTitle = Artemis.ResolvePlayerStreamerAlias(rawTitle, paperdollId)
            end
            local multiLineName = wstring.gsub(rawTitle, L", ", L"<BR>")
            LabelSetText(windowName .. "TitleName", multiLineName)
        end
    end

    local rawW = tonumber(textureData.Width)  or 220
    local rawH = tonumber(textureData.Height) or 340
    local xOff = tonumber(textureData.xOffset) or -110
    local yOff = tonumber(textureData.yOffset) or -180

    -- Apply user-configurable 3D Avatar Scale (0.5 .. 1.0, step 0.1, default 0.8)
    -- In C++ PaperdollTexture, the avatar origin (0,0) is at pixel (-xOff, -yOff) inside the texture,
    -- and the feet are at dy = +184 below the origin (landing at y = -70 from window bottom at scale 1.0: yOff - 254 = (yOff - 184) - 70).
    -- Scaling (yOff - 184) by avatarScale cancels (-yOff + 184) * avatarScale, keeping the feet at y = -70 for all scales!
    local avatarScale = PaperdollWindow.GetAvatarScale()
    local dispW       = math.max(1, math.floor(rawW * avatarScale + 0.5))
    local dispH       = math.max(1, math.floor(rawH * avatarScale + 0.5))
    local anchorX     = math.floor(xOff * avatarScale + 0.5) + raceAdjX
    local anchorY     = math.floor((yOff - 184) * avatarScale + 0.5) - 70

    WindowSetShowing(texWin, true)
    WindowSetHandleInput(texWin, true)
    WindowSetDimensions(texWin, dispW, dispH)
    DynamicImageSetTextureScale(texWin, avatarScale)
    WindowClearAnchors(texWin)
    WindowAddAnchor(texWin, "bottom", windowName, "topleft", anchorX, anchorY)
    DynamicImageSetTexture(texWin, texName, 0, 0)
end

----------------------------------------------------------------
-- 5. Equipment Slot Mouse Handlers & 1-Click Insurance Toggle
--    (Zero-Cursor-Flicker Silent Background InsuranceMenu 999071)
----------------------------------------------------------------
PaperdollWindow.INSURANCE_GUMP_ID        = 999071
PaperdollWindow.InsurePendingItems       = PaperdollWindow.InsurePendingItems       or {}
PaperdollWindow.InsureScannedFromPage0   = PaperdollWindow.InsureScannedFromPage0   or {}
PaperdollWindow.InsureOptimistic         = PaperdollWindow.InsureOptimistic         or {}
PaperdollWindow.InsurePendingPropRefresh = PaperdollWindow.InsurePendingPropRefresh or {}
PaperdollWindow.InsurePhase              = PaperdollWindow.InsurePhase              or "idle"
PaperdollWindow.InsurePhaseTime          = PaperdollWindow.InsurePhaseTime          or 0
PaperdollWindow.InsureCurrentPage        = PaperdollWindow.InsureCurrentPage        or 0
PaperdollWindow.InsureToggledAny         = PaperdollWindow.InsureToggledAny         or false
PaperdollWindow.LastInsureClickItemId    = 0
PaperdollWindow.LastInsureClickTime      = -10
PaperdollWindow.PressedInsuredSlot       = nil

function PaperdollWindow.ResolveSlotAndPaperdoll(activeName)
    local wnd = activeName or (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
    local slotIndex = (wnd ~= "" and WindowGetId(wnd)) or 0
    if (not slotIndex or slotIndex == 0) and wnd ~= "" then
        slotIndex = tonumber(string.match(wnd, "ItemSlotButton(%d+)")) or 0
    end
    local dialog = (WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog()) or nil
    if (not dialog or dialog == "") and wnd ~= "" then
        dialog = string.match(wnd, "^(PaperdollWindow%d+)")
    end
    local paperdollId = (dialog and dialog ~= "" and WindowGetId(dialog)) or 0
    if (not paperdollId or paperdollId == 0) and wnd ~= "" then
        paperdollId = tonumber(string.match(wnd, "^PaperdollWindow(%d+)")) or 0
    end
    return slotIndex, paperdollId, dialog
end

function PaperdollWindow.IsMouseOverInsuredBadge(dialog, slotIndex, paperdollId, localX, localY)
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if not dialog or dialog == "" or not slotIndex or slotIndex == 0 or paperdollId ~= playerId then
        return false
    end
    local element = dialog .. "ItemSlotButton" .. tostring(slotIndex)
    local elementInsRing = element .. "InsuredRing"
    if not DoesWindowNameExist(elementInsRing) or not WindowGetShowing(elementInsRing) then
        return false
    end
    local activeName = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
    if activeName == elementInsRing then
        return true
    end

    local bx, by = WindowGetScreenPosition(element)
    local rx, ry = WindowGetScreenPosition(elementInsRing)

    -- 1. Check screen position of InsuredRing vs SystemData.MousePosition (scale-invariant via rx - bx)
    local mx = SystemData and SystemData.MousePosition and SystemData.MousePosition.x
    local my = SystemData and SystemData.MousePosition and SystemData.MousePosition.y
    if mx and my and rx and ry then
        local rightEdge, bottomEdge
        if bx and by and (rx - bx) > 4 and (ry - by) > 4 then
            rightEdge  = bx + (rx - bx) * (42.0 / 27.0) + 2
            bottomEdge = by + (ry - by) * (42.0 / 27.0) + 2
        else
            local sc = WindowGetScale(dialog) or 1.0
            rightEdge  = rx + 16 * sc
            bottomEdge = ry + 16 * sc
        end
        if mx >= (rx - 3) and mx <= rightEdge and my >= (ry - 3) and my <= bottomEdge then
            return true
        end
    end

    -- 2. Fallback check using local (x, y) passed by OnLButtonDown/OnLButtonUp
    if type(localX) == "number" and type(localY) == "number" and localX >= 24 and localY >= 24 and localX <= 44 and localY <= 44 then
        return true
    end
    return false
end

function PaperdollWindow.GetInsuredHintString(itemId)
    if not itemId or itemId == 0 then
        return L""
    end
    local meta = PaperdollWindow.ExtractSlotMetadata(itemId)
    if meta.isBlessed and not meta.isInsured then
        return W("[右下盾アイコン: ブレス属性 (保険不要)]")
    elseif meta.isInsured then
        return W("[右下盾クリック: 保険を解除 (現在: 保険済)]")
    else
        return W("[右下盾クリック: 保険をかける (現在: 未保険)]")
    end
end

function PaperdollWindow.IsSilentInsuranceActive()
    return PaperdollWindow.InsurePhase ~= "idle"
end

function PaperdollWindow.IsInsuranceConfirmGump(gumpID, data)
    if not data or type(data) ~= "table" then
        return false
    end
    if type(data.Labels) == "table" then
        for _, ld in pairs(data.Labels) do
            if type(ld) == "table" and tonumber(ld.tid) == 1114300 then
                return true
            end
        end
    end
    return false
end

function PaperdollWindow.OnInsuranceGumpArrived(gumpID, data, isConfirm)
    if PaperdollWindow.InsurePhase == "idle" then
        return false
    end
    local winName = data and data.windowName
    if winName and winName ~= "" and DoesWindowNameExist(winName) then
        WindowSetShowing(winName, false)
    end
    return true
end

function PaperdollWindow.StartSilentInsuranceSession(now)
    now = now or ((Interface and Interface.TimeSinceLogin) or 0)
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if playerId == 0 then
        PaperdollWindow.InsurePhase = "idle"
        return false
    end

    if GumpData and GumpData.Gumps and GumpData.Gumps[PaperdollWindow.INSURANCE_GUMP_ID] and GumpsParsing and GumpsParsing.DestroyGump then
        pcall(GumpsParsing.DestroyGump, PaperdollWindow.INSURANCE_GUMP_ID)
    end

    PaperdollWindow.InsureScannedFromPage0 = {}
    for itemId, _ in pairs(PaperdollWindow.InsurePendingItems) do
        PaperdollWindow.InsureScannedFromPage0[itemId] = true
    end
    PaperdollWindow.InsurePhase       = "menu_active"
    PaperdollWindow.InsurePhaseTime   = now
    PaperdollWindow.InsureCurrentPage = 0
    PaperdollWindow.InsureToggledAny  = false

    if ContextMenu and ContextMenu.RequestContextAction then
        local code = (ContextMenu.DefaultValues and ContextMenu.DefaultValues.InsuranceMenu) or 416
        ContextMenu.RequestContextAction(playerId, code)
        return true
    elseif Actions and Actions.InsuranceMenu then
        Actions.InsuranceMenu()
        return true
    end

    PaperdollWindow.InsurePhase = "idle"
    return false
end

local function ClickGenericGumpReplyButton(gumpID, winName, winId, btnWin)
    if not GenericGumpOnClicked or not winName or winName == "" or not winId or winId == 0 or not btnWin or btnWin == "" or not DoesWindowNameExist(btnWin) then
        return false
    end
    GenericGumpOnClicked(winId, btnWin)
    if not DoesWindowNameExist(winName)
        or not (GumpData and GumpData.Gumps and GumpData.Gumps[gumpID])
        or not (GenericGump and GenericGump.GumpsList and GenericGump.GumpsList[winName])
    then
        return true
    end
    return false
end

local function GetGumpElementXY(elemWin, parentWin)
    if not elemWin or elemWin == "" or not DoesWindowNameExist(elemWin) then
        return nil, nil
    end
    if WindowGetAnchor then
        local ok, _, _, _, ax, ay = pcall(WindowGetAnchor, elemWin, 1)
        ax = ok and tonumber(ax) or nil
        ay = ok and tonumber(ay) or nil
        if ax and ay and (ax ~= 0 or ay ~= 0) then
            return ax, ay
        end
    end
    if WindowGetOffsetFromParent then
        local ok, ox, oy = pcall(WindowGetOffsetFromParent, elemWin)
        ox = ok and tonumber(ox) or nil
        oy = ok and tonumber(oy) or nil
        if ox and oy and (ox ~= 0 or oy ~= 0) then
            return ox, oy
        end
    end
    if WindowGetScreenPosition and parentWin and parentWin ~= "" and DoesWindowNameExist(parentWin) then
        local ex, ey = WindowGetScreenPosition(elemWin)
        local px, py = WindowGetScreenPosition(parentWin)
        local sc = (WindowGetScale and WindowGetScale(parentWin)) or 1.0
        if not sc or sc <= 0 then
            sc = 1.0
        end
        if ex and ey and px and py then
            return (ex - px) / sc, (ey - py) / sc
        end
    end
    return nil, nil
end

local function IsItemEquippedOnPaperdoll(playerId, itemSerial)
    if not playerId or playerId == 0 or not itemSerial or itemSerial == 0 then
        return false
    end
    local pdData = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[playerId]
    if not pdData then
        return true
    end
    local numSlots = tonumber(pdData.numSlots) or 19
    for idx = 1, numSlots do
        local entry = pdData[idx]
        if entry and tonumber(entry.slotId) == itemSerial then
            return true
        end
    end
    return false
end

function PaperdollWindow.ToggleSlotInsurance(paperdollId, slotIndex)
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if not paperdollId or paperdollId == 0 or paperdollId ~= playerId or not slotIndex or slotIndex == 0 then
        return false
    end
    local pdData = WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    local slotId = (pdData and pdData[slotIndex] and tonumber(pdData[slotIndex].slotId)) or 0
    if slotId == 0 then
        return false
    end

    local now = (Interface and Interface.TimeSinceLogin) or 0
    if PaperdollWindow.LastInsureClickItemId == slotId and (now - (PaperdollWindow.LastInsureClickTime or -10)) < 0.12 then
        return true
    end
    PaperdollWindow.LastInsureClickItemId = slotId
    PaperdollWindow.LastInsureClickTime   = now

    local rawMeta  = PaperdollWindow.ExtractSlotMetadata(slotId, true)
    local dispMeta = PaperdollWindow.ExtractSlotMetadata(slotId, false)
    if (rawMeta.isBlessed or rawMeta.isCursed) and not rawMeta.isInsured then
        return false
    end

    local dialog = "PaperdollWindow" .. tostring(paperdollId)
    local elementInsRing = dialog .. "ItemSlotButton" .. tostring(slotIndex) .. "InsuredRing"

    -- Immediate optimistic visual flip on the Shield Badge
    local nextInsured = not dispMeta.isInsured
    PaperdollWindow.InsureOptimistic[slotId] = {
        isInsured = nextInsured,
        expireAt  = now + 4.0,
    }
    if DoesWindowNameExist(elementInsRing) then
        DynamicImageSetTexture(elementInsRing, nextInsured and "ui_icon_pd_insured" or "ui_icon_pd_uninsured", 0, 0)
        WindowSetTintColor(elementInsRing, 255, 255, 255)
        WindowSetAlpha(elementInsRing, 1.0)
    end
    if ItemProperties and ItemProperties.CurrentItemData and ItemProperties.CurrentItemData.itemId == slotId then
        ItemProperties.CurrentItemData.myTarget = PaperdollWindow.GetInsuredHintString(slotId)
        if ItemProperties.UpdateItemPropertiesData then
            pcall(ItemProperties.UpdateItemPropertiesData)
        end
    end

    -- Toggle pending item entry (clicking twice before the gump toggles it cancels out cleanly)
    if PaperdollWindow.InsurePendingItems[slotId] then
        PaperdollWindow.InsurePendingItems[slotId]     = nil
        PaperdollWindow.InsureScannedFromPage0[slotId] = nil
    else
        PaperdollWindow.InsurePendingItems[slotId] = true
        if PaperdollWindow.InsurePhase == "menu_active" and PaperdollWindow.InsureCurrentPage == 0 then
            PaperdollWindow.InsureScannedFromPage0[slotId] = true
        end
    end

    if PaperdollWindow.InsurePhase == "idle" then
        if next(PaperdollWindow.InsurePendingItems) ~= nil then
            PaperdollWindow.StartSilentInsuranceSession(now)
        end
    else
        PaperdollWindow.ProcessInsuranceQueue(now)
    end
    return true
end

function PaperdollWindow.RefreshSingleInsuredBadge(paperdollId, targetItemId)
    if not paperdollId or paperdollId == 0 or not targetItemId or targetItemId == 0 then
        return
    end
    local dialog = "PaperdollWindow" .. tostring(paperdollId)
    if not DoesWindowNameExist(dialog) or not WindowGetShowing(dialog) then
        return
    end
    local pdData = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    if not pdData then
        return
    end
    local numSlots = tonumber(pdData.numSlots) or 19
    for index = 1, numSlots do
        local slotEntry = pdData[index]
        local slotId = (slotEntry and tonumber(slotEntry.slotId)) or 0
        if slotId == targetItemId then
            local elementInsRing = dialog .. "ItemSlotButton" .. tostring(index) .. "InsuredRing"
            if DoesWindowNameExist(elementInsRing) then
                local meta = PaperdollWindow.ExtractSlotMetadata(slotId)
                if (meta.isInsured or meta.isBlessed) and not meta.isCursed then
                    DynamicImageSetTexture(elementInsRing, "ui_icon_pd_insured", 0, 0)
                else
                    DynamicImageSetTexture(elementInsRing, "ui_icon_pd_uninsured", 0, 0)
                end
                WindowSetTintColor(elementInsRing, 255, 255, 255)
                WindowSetAlpha(elementInsRing, 1.0)
            end
            if ItemProperties and ItemProperties.CurrentItemData and ItemProperties.CurrentItemData.itemId == slotId then
                ItemProperties.CurrentItemData.myTarget = PaperdollWindow.GetInsuredHintString(slotId)
                if ItemProperties.UpdateItemPropertiesData then
                    pcall(ItemProperties.UpdateItemPropertiesData)
                end
            end
            break
        end
    end
end

function PaperdollWindow.ProcessInsuranceQueue(now)
    now = now or ((Interface and Interface.TimeSinceLogin) or 0)
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0

    -- 1. Silent Background InsuranceMenu (999071) & ItemInsuranceMenuConfirmGump (1114300) State Machine
    if PaperdollWindow.InsurePhase ~= "idle" and GumpData and GumpData.Gumps then
        -- 1A. Check if ItemInsuranceMenuConfirmGump (tid == 1114300) has arrived
        for gId, gData in pairs(GumpData.Gumps) do
            if PaperdollWindow.IsInsuranceConfirmGump(gId, gData) then
                local winName = gData.windowName
                if GumpsParsing and GumpsParsing.ToShow then
                    GumpsParsing.ToShow[gId] = 0
                end
                if winName and winName ~= "" and DoesWindowNameExist(winName) then
                    if WindowGetShowing(winName) then
                        WindowSetShowing(winName, false)
                    end
                    local winId = WindowGetId(winName) or 0
                    local acceptBtn = nil
                    if type(gData.Buttons) == "table" and #gData.Buttons >= 1 then
                        local bestX = -999999
                        for _, bWin in ipairs(gData.Buttons) do
                            if bWin and DoesWindowNameExist(bWin) then
                                local bx = nil
                                if WindowGetAnchor then
                                    local _, _, _, ax = WindowGetAnchor(bWin, 1)
                                    bx = tonumber(ax)
                                end
                                if not bx and WindowGetScreenPosition then
                                    bx = WindowGetScreenPosition(bWin)
                                end
                                if bx and bx >= bestX then
                                    bestX     = bx
                                    acceptBtn = bWin
                                end
                            end
                        end
                        acceptBtn = acceptBtn or gData.Buttons[#gData.Buttons]
                    end
                    if ClickGenericGumpReplyButton(gId, winName, winId, acceptBtn) then
                        for _, info in pairs(PaperdollWindow.InsurePendingPropRefresh) do
                            if info then
                                info.nextCheckAt   = now + 0.25
                                info.didReRegister = false
                            end
                        end
                        if next(PaperdollWindow.InsurePendingItems) ~= nil then
                            PaperdollWindow.StartSilentInsuranceSession(now)
                        else
                            PaperdollWindow.InsurePhase = "idle"
                        end
                        return
                    end
                end
            end
        end

        -- 1B. Process InsuranceMenu (Gump 999071) when in "menu_active"
        -- Coordinate layout in Gump 999071 (550x528 server coordinates):
        --   Top header (y < 55):           Auto-Renew checkbox at (x~400, y~16) -> NEVER click
        --   Item rows  (55 <= y < 365):    Up to 4 rows at y ~ 76, 156, 236, 316
        --                                  Item icon (Images or Buttons, x < 250) carries itemproperty serial
        --                                  Row checkbox button at (x >= 250, |btnY - itemY| <= 45)
        --   Page nav   (365 <= y < 445):   Prev Page (x < 250), Next Page (x >= 250, y~408)
        --   Footer     (y >= 445):         Cancel (x < 250, y~500), OK (x >= 250, y~500)
        if PaperdollWindow.InsurePhase == "menu_active" then
            local gumpId = PaperdollWindow.INSURANCE_GUMP_ID
            local gData  = GumpData.Gumps[gumpId]
            if gData and gData.windowName and DoesWindowNameExist(gData.windowName) and type(gData.Buttons) == "table" then
                local winName = gData.windowName
                if GumpsParsing and GumpsParsing.ToShow then
                    GumpsParsing.ToShow[gumpId] = 0
                end
                if WindowGetShowing(winName) then
                    WindowSetShowing(winName, false)
                end

                local winId   = WindowGetId(winName) or 0
                local numBtns = #gData.Buttons

                if winId ~= 0 and numBtns >= 3 and GenericGumpGetItemPropertiesId then
                    local rowCheckboxes = {}
                    local itemEntries   = {}
                    local seenSerials   = {}
                    local cancelBtn     = nil
                    local okBtn         = nil
                    local nextBtn       = nil

                    for b = 1, numBtns do
                        local btnWin = gData.Buttons[b]
                        if btnWin and DoesWindowNameExist(btnWin) then
                            local bx, by = GetGumpElementXY(btnWin, winName)
                            local itemSerial = GenericGumpGetItemPropertiesId(winId, btnWin) or 0
                            if itemSerial > 0 and not seenSerials[itemSerial] then
                                seenSerials[itemSerial] = true
                                table.insert(itemEntries, {
                                    serial = itemSerial,
                                    win    = btnWin,
                                    btnIdx = b,
                                    x      = bx or 0,
                                    y      = by or 0,
                                    isBtn  = true,
                                })
                            end
                            if bx and by then
                                if by >= 445 then
                                    if bx < 250 then
                                        cancelBtn = btnWin
                                    else
                                        okBtn = btnWin
                                    end
                                elseif by >= 365 and by < 445 then
                                    if bx >= 250 then
                                        nextBtn = btnWin
                                    end
                                elseif by >= 55 and by < 365 and bx >= 250 then
                                    table.insert(rowCheckboxes, {
                                        win    = btnWin,
                                        btnIdx = b,
                                        x      = bx,
                                        y      = by,
                                    })
                                end
                            end
                        end
                    end

                    if type(gData.Images) == "table" then
                        for i = 1, #gData.Images do
                            local imgField = gData.Images[i]
                            local imgWin   = (type(imgField) == "table" and imgField.windowName) or (type(imgField) == "string" and imgField) or nil
                            if imgWin and DoesWindowNameExist(imgWin) then
                                local itemSerial = GenericGumpGetItemPropertiesId(winId, imgWin) or 0
                                if itemSerial > 0 and not seenSerials[itemSerial] then
                                    seenSerials[itemSerial] = true
                                    local ix, iy = GetGumpElementXY(imgWin, winName)
                                    table.insert(itemEntries, {
                                        serial = itemSerial,
                                        win    = imgWin,
                                        x      = ix or 0,
                                        y      = iy or 0,
                                        isBtn  = false,
                                    })
                                end
                            end
                        end
                    end

                    table.sort(itemEntries, function(a, b) return (a.y or 0) < (b.y or 0) end)
                    table.sort(rowCheckboxes, function(a, b) return (a.y or 0) < (b.y or 0) end)

                    local anyEquipped = false
                    for idx, entry in ipairs(itemEntries) do
                        local itemSerial = entry.serial
                        if IsItemEquippedOnPaperdoll(playerId, itemSerial) then
                            anyEquipped = true
                        end
                        if PaperdollWindow.InsurePendingItems[itemSerial] then
                            local toggleBtn = nil
                            if entry.isBtn and entry.x >= 250 then
                                toggleBtn = entry.win
                            else
                                local bestDist = 999999
                                for _, cb in ipairs(rowCheckboxes) do
                                    local d = math.abs((cb.y or 0) - (entry.y or 0))
                                    if d <= 55 and d < bestDist then
                                        bestDist  = d
                                        toggleBtn = cb.win
                                    end
                                end
                                if not toggleBtn and rowCheckboxes[idx] then
                                    toggleBtn = rowCheckboxes[idx].win
                                end
                                if not toggleBtn and entry.btnIdx and gData.Buttons[entry.btnIdx + 1] then
                                    toggleBtn = gData.Buttons[entry.btnIdx + 1]
                                end
                            end
                            if ClickGenericGumpReplyButton(gumpId, winName, winId, toggleBtn) then
                                PaperdollWindow.InsurePendingItems[itemSerial]     = nil
                                PaperdollWindow.InsureScannedFromPage0[itemSerial] = nil
                                PaperdollWindow.InsureToggledAny                   = true
                                PaperdollWindow.InsurePhaseTime                    = now
                                PaperdollWindow.InsurePendingPropRefresh[itemSerial] = {
                                    nextCheckAt = now + 0.30,
                                    expireAt    = now + 3.00,
                                }
                            end
                            return
                        end
                    end

                    -- Only proceed once C++ [0x00e3a014] is populated (#itemEntries > 0 or gump has no item rows)
                    if #itemEntries > 0 or #rowCheckboxes == 0 then
                        if next(PaperdollWindow.InsurePendingItems) == nil then
                            if PaperdollWindow.InsureToggledAny and okBtn then
                                if ClickGenericGumpReplyButton(gumpId, winName, winId, okBtn) then
                                    PaperdollWindow.InsurePhase     = "waiting_confirm"
                                    PaperdollWindow.InsurePhaseTime = now
                                end
                            elseif cancelBtn then
                                if ClickGenericGumpReplyButton(gumpId, winName, winId, cancelBtn) then
                                    PaperdollWindow.InsurePhase = "idle"
                                end
                            elseif GenericGumpOnRClicked then
                                GenericGumpOnRClicked(winId)
                                PaperdollWindow.InsurePhase = "idle"
                            end
                            return
                        else
                            local curPage = PaperdollWindow.InsureCurrentPage or 0
                            if nextBtn and curPage < 5 and anyEquipped then
                                if ClickGenericGumpReplyButton(gumpId, winName, winId, nextBtn) then
                                    PaperdollWindow.InsureCurrentPage = curPage + 1
                                    PaperdollWindow.InsurePhaseTime   = now
                                end
                                return
                            else
                                -- Any item scanned since page 0 that was not in the gump is uninsurable; revert its optimistic badge
                                for pendingId, _ in pairs(PaperdollWindow.InsurePendingItems) do
                                    if PaperdollWindow.InsureScannedFromPage0[pendingId] or curPage == 0 then
                                        PaperdollWindow.InsurePendingItems[pendingId]     = nil
                                        PaperdollWindow.InsureScannedFromPage0[pendingId] = nil
                                        PaperdollWindow.InsureOptimistic[pendingId]       = nil
                                        if playerId ~= 0 then
                                            PaperdollWindow.RefreshSingleInsuredBadge(playerId, pendingId)
                                        end
                                    end
                                end
                                if PaperdollWindow.InsureToggledAny and okBtn then
                                    if ClickGenericGumpReplyButton(gumpId, winName, winId, okBtn) then
                                        PaperdollWindow.InsurePhase     = "waiting_confirm"
                                        PaperdollWindow.InsurePhaseTime = now
                                    end
                                elseif cancelBtn then
                                    if ClickGenericGumpReplyButton(gumpId, winName, winId, cancelBtn) then
                                        if next(PaperdollWindow.InsurePendingItems) ~= nil then
                                            PaperdollWindow.StartSilentInsuranceSession(now)
                                        else
                                            PaperdollWindow.InsurePhase = "idle"
                                        end
                                    end
                                elseif GenericGumpOnRClicked then
                                    GenericGumpOnRClicked(winId)
                                    PaperdollWindow.InsurePhase = "idle"
                                end
                                return
                            end
                        end
                    end
                end
            elseif (now - (PaperdollWindow.InsurePhaseTime or 0)) > 2.5 then
                PaperdollWindow.InsurePendingItems     = {}
                PaperdollWindow.InsureScannedFromPage0 = {}
                PaperdollWindow.InsurePhase            = "idle"
            end
        elseif PaperdollWindow.InsurePhase == "waiting_confirm" then
            if (now - (PaperdollWindow.InsurePhaseTime or 0)) > 0.65 then
                if next(PaperdollWindow.InsurePendingItems) ~= nil then
                    PaperdollWindow.StartSilentInsuranceSession(now)
                else
                    PaperdollWindow.InsurePhase = "idle"
                end
            end
        end
    end

    -- 2. Poll updated ItemProperties for recently toggled items to confirm server state
    if PaperdollWindow.InsurePendingPropRefresh and next(PaperdollWindow.InsurePendingPropRefresh) ~= nil then
        for itemId, info in pairs(PaperdollWindow.InsurePendingPropRefresh) do
            if info and now >= (info.nextCheckAt or 0) then
                local rawMeta = PaperdollWindow.ExtractSlotMetadata(itemId, true)
                local opt = PaperdollWindow.InsureOptimistic and PaperdollWindow.InsureOptimistic[itemId]
                if not ( rawMeta.ready and (not opt or rawMeta.isInsured == opt.isInsured) ) and not info.didReRegister then
                    info.didReRegister = true
                    if WindowData and WindowData.ItemProperties then
                        pcall(UnregisterWindowData, WindowData.ItemProperties.Type, itemId)
                        pcall(RegisterWindowData, WindowData.ItemProperties.Type, itemId)
                    end
                    rawMeta = PaperdollWindow.ExtractSlotMetadata(itemId, true)
                end
                if rawMeta.ready and (not opt or rawMeta.isInsured == opt.isInsured) then
                    if PaperdollWindow.InsureOptimistic then
                        PaperdollWindow.InsureOptimistic[itemId] = nil
                    end
                    PaperdollWindow.InsurePendingPropRefresh[itemId] = nil
                    if playerId ~= 0 then
                        PaperdollWindow.RefreshSingleInsuredBadge(playerId, itemId)
                    end
                elseif now >= (info.expireAt or 0) then
                    if PaperdollWindow.InsureOptimistic then
                        PaperdollWindow.InsureOptimistic[itemId] = nil
                    end
                    PaperdollWindow.InsurePendingPropRefresh[itemId] = nil
                    if playerId ~= 0 then
                        PaperdollWindow.RefreshSingleInsuredBadge(playerId, itemId)
                    end
                else
                    info.nextCheckAt = now + 0.35
                end
            end
        end
    end
end

function PaperdollWindow.OnInsuredRingLButtonDown(flags)
    local slotIndex, paperdollId, dialog = PaperdollWindow.ResolveSlotAndPaperdoll()
    if not paperdollId or paperdollId == 0 or not slotIndex or slotIndex == 0 then return end
    if (WindowData and WindowData.Cursor and WindowData.Cursor.target == true and PaperdollWindow.InsurePhase == "idle")
        or (SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM)
    then
        PaperdollWindow.SlotLButtonDown(flags)
        return
    end
    PaperdollWindow.PressedInsuredSlot = slotIndex
end

function PaperdollWindow.OnInsuredRingLButtonUp()
    local slotIndex, paperdollId, dialog = PaperdollWindow.ResolveSlotAndPaperdoll()
    PaperdollWindow.PressedInsuredSlot = nil
    if not paperdollId or paperdollId == 0 or not slotIndex or slotIndex == 0 then return end
    if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
        PaperdollWindow.SlotLButtonUp()
        return
    end
    PaperdollWindow.ToggleSlotInsurance(paperdollId, slotIndex)
end

function PaperdollWindow.OnInsuredRingRButtonDown()
    local slotIndex, paperdollId, _ = PaperdollWindow.ResolveSlotAndPaperdoll()
    if not paperdollId or paperdollId == 0 or not slotIndex or slotIndex == 0 then return end
    local pdData = WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    local slotId = (pdData and pdData[slotIndex] and pdData[slotIndex].slotId) or 0
    if slotId ~= 0 then
        PaperdollWindow.BlockClosing = true
        RequestContextMenu(slotId)
    end
end

function PaperdollWindow.OnInsuredRingMouseOver()
    local slotNum, paperdollId, dialog = PaperdollWindow.ResolveSlotAndPaperdoll()
    if not paperdollId or paperdollId == 0 or not slotNum or slotNum == 0 or not dialog then return end
    local pdData = WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    local slotId = (pdData and pdData[slotNum] and pdData[slotNum].slotId) or 0
    if slotId ~= 0 then
        local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
        ItemProperties.SetActiveItem({
            windowName = dialog,
            itemId     = slotId,
            itemType   = WindowData.ItemProperties.TYPE_ITEM,
            detail     = ItemProperties.DETAIL_LONG,
            data       = pdData[slotNum],
            myTarget   = (paperdollId == playerId) and PaperdollWindow.GetInsuredHintString(slotId) or L"",
        })
    end
end

function PaperdollWindow.OnInsuredRingMouseOverEnd()
    if ItemProperties and ItemProperties.ClearMouseOverItem then
        ItemProperties.ClearMouseOverItem()
    end
end

function PaperdollWindow.SlotLButtonDown(flags, x, y)
    local slotIndex, paperdollId, dialog = PaperdollWindow.ResolveSlotAndPaperdoll()
    if not paperdollId or paperdollId == 0 or not slotIndex or slotIndex == 0 then return end

    if OneOnReferee and OneOnReferee.PendingTargetSide and OneOnReferee.TryInterceptUIClick then
        if OneOnReferee.TryInterceptUIClick(paperdollId) then
            return
        end
    end

    local pdData = WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    local slotId = (pdData and pdData[slotIndex] and pdData[slotIndex].slotId) or 0
    if slotId == 0 then return end

    if WindowData.Cursor and WindowData.Cursor.target == true and PaperdollWindow.InsurePhase == "idle" then
        local needUnreg = not (WindowData.ObjectInfo and WindowData.ObjectInfo[slotId])
        if needUnreg then
            RegisterWindowData(WindowData.ObjectInfo.Type, slotId)
        end
        HandleSingleLeftClkTarget(slotId)
        if needUnreg then
            UnregisterWindowData(WindowData.ObjectInfo.Type, slotId)
        end
        return
    end

    if PaperdollWindow.IsMouseOverInsuredBadge(dialog, slotIndex, paperdollId, x, y) then
        PaperdollWindow.PressedInsuredSlot = slotIndex
        return
    end

    PaperdollWindow.PressedInsuredSlot = nil
    DragSlotSetObjectMouseClickData(slotId, SystemData.DragSource.SOURCETYPE_PAPERDOLL)
end

function PaperdollWindow.SlotLButtonUp(flags, x, y)
    local slotIndex, paperdollId, dialog = PaperdollWindow.ResolveSlotAndPaperdoll()
    if not paperdollId or paperdollId == 0 or not slotIndex or slotIndex == 0 then return end

    local pdData = WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    local objectId = (pdData and pdData[slotIndex] and pdData[slotIndex].slotId) or 0

    if SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
        PaperdollWindow.PressedInsuredSlot = nil
        if objectId ~= 0 then
            DragSlotDropObjectToPaperdollEquipment(objectId)
        else
            DragSlotDropObjectToPaperdoll(paperdollId)
        end
        return
    end

    if objectId ~= 0 and (PaperdollWindow.PressedInsuredSlot == slotIndex or PaperdollWindow.IsMouseOverInsuredBadge(dialog, slotIndex, paperdollId, x, y)) then
        PaperdollWindow.PressedInsuredSlot = nil
        PaperdollWindow.ToggleSlotInsurance(paperdollId, slotIndex)
    end
end

function PaperdollWindow.SlotLButtonDblClk(flags, x, y)
    local slotIndex, paperdollId, dialog = PaperdollWindow.ResolveSlotAndPaperdoll()
    if not paperdollId or paperdollId == 0 or not slotIndex or slotIndex == 0 then return end

    local pdData = WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    local slotId = (pdData and pdData[slotIndex] and pdData[slotIndex].slotId) or 0
    if slotId == 0 then return end

    if PaperdollWindow.IsMouseOverInsuredBadge(dialog, slotIndex, paperdollId, x, y) then
        PaperdollWindow.PressedInsuredSlot = nil
        PaperdollWindow.ToggleSlotInsurance(paperdollId, slotIndex)
        return
    end

    UserActionUseItem(slotId, false)
end

function PaperdollWindow.SlotRButtonDown()
    local slotIndex, paperdollId, _ = PaperdollWindow.ResolveSlotAndPaperdoll()
    if not paperdollId or paperdollId == 0 or not slotIndex or slotIndex == 0 then return end

    local pdData = WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    local slotId = (pdData and pdData[slotIndex] and pdData[slotIndex].slotId) or 0
    if slotId ~= 0 then
        PaperdollWindow.BlockClosing = true
        RequestContextMenu(slotId)
    else
        PaperdollWindow.OnAvatarScaleBtnRightClick()
    end
end

function PaperdollWindow.ItemMouseOver()
    local slotNum, paperdollId, dialog = PaperdollWindow.ResolveSlotAndPaperdoll()
    if not paperdollId or paperdollId == 0 or not slotNum or slotNum == 0 then return end

    local pdData = WindowData.Paperdoll and WindowData.Paperdoll[paperdollId]
    local slotId = (pdData and pdData[slotNum] and pdData[slotNum].slotId) or 0

    if slotId ~= 0 then
        local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
        ItemProperties.SetActiveItem({
            windowName = dialog,
            itemId     = slotId,
            itemType   = WindowData.ItemProperties.TYPE_ITEM,
            detail     = ItemProperties.DETAIL_LONG,
            data       = pdData[slotNum],
            myTarget   = (paperdollId == playerId) and PaperdollWindow.GetInsuredHintString(slotId) or L"",
        })
    else
        local info = PaperdollWindow.BlankSlot[slotNum]
        if info then
            local titleW = W(info.name)
            local bodyW  = L""
            if info.descTid and GetStringFromTid then
                bodyW = GetStringFromTid(info.descTid) or L""
            end
            ItemProperties.SetActiveItem({
                windowName = "EmptyPaperdollSlot" .. tostring(slotNum),
                itemId     = slotNum,
                itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
                binding    = L"",
                detail     = ItemProperties.DETAIL_LONG,
                title      = titleW,
                body       = bodyW,
            })
        end
    end
end

----------------------------------------------------------------
-- 6. Header & Footer Button Handlers
----------------------------------------------------------------
function PaperdollWindow.CloseButtonMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local btn = dialog .. "CloseButton"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
end

function PaperdollWindow.CloseButtonMouseOverEnd()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if id and id ~= 0 then
        PaperdollWindow.UpdateHeaderControls(id)
    end
    if ItemProperties and ItemProperties.ClearMouseOverItem then
        ItemProperties.ClearMouseOverItem()
    end
end

function PaperdollWindow.OnMouseOverActionBtn()
    local btnName = SystemData.ActiveWindow.name
    local dialog  = WindowUtils.GetActiveDialog()
    local id      = WindowGetId(dialog)
    if DoesWindowNameExist(btnName .. "Border") then
        WindowSetTintColor(btnName .. "Border", 255, 255, 255)
    end

    local title = ""
    local body  = ""
    if string.find(btnName, "ToggleInventory") then
        local playerId = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
        if id == playerId and ItemProperties and ItemProperties.OnPlayerBackpackMouseover then
            ItemProperties.OnPlayerBackpackMouseover()
            return
        end
        title = "バックパック (Backpack)"
        body  = "クリックでバックパックを開閉します。アイテムをドラッグしてこのボタン上で離すとバッグへ収納します。"
    elseif string.find(btnName, "ToggleSkills") then
        title = "スキル一覧 (Skills)"
        body  = "キャラクターのスキル一覧・上昇/下降/ロック設定・能動スキル使用ウィンドウを開閉します。"
    elseif string.find(btnName, "ToggleCharacterSheet") then
        title = "キャラクタープロパティ (Status / Properties)"
        body  = "ステータス・5属性抵抗・命中/回避・速度・FC/FCR・マナコスト等の全戦闘プロパティ一覧を開閉します。"
    elseif string.find(btnName, "ToggleTitles") then
        title = "称号メニュー (Titles Menu)"
        body  = "プレイヤーの頭上称号・ペーパードール称号・特技マスター称号等の選択メニューを開きます。"
    elseif string.find(btnName, "AvatarScaleBtn") then
        local curScale = PaperdollWindow.GetAvatarScale()
        local winScale = PaperdollWindow.GetWindowScale()
        title = string.format("PD表示倍率 (%d%%) / 立ち絵サイズ (%.1f)", math.floor(winScale * 100 + 0.5), curScale)
        body  = "左クリック: 立ち絵サイズを 0.5 〜 1.0 (0.1刻み) で順送り切替\n右クリック: ★ PD表示倍率 (70%〜100%) および立ち絵サイズ選択メニューを開く"
    elseif string.find(btnName, "ToggleCharacterAbilities") then
        title = "キャラクター特性・武器特技 (Abilities)"
        body  = "装備中の武器のプライマリ／セカンダリ特技および種族特性パネルを開閉します。"
    elseif string.find(btnName, "ToggleProfile") then
        title = "キャラクタープロフィール (Profile)"
        body  = "キャラクターのプロフィール画面を開閉します。"
    end

    if title ~= "" then
        ItemProperties.SetActiveItem({
            windowName = btnName,
            itemId     = id or 1,
            itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
            title      = W(title),
            body       = W(body),
        })
    end
end

function PaperdollWindow.OnMouseOverActionBtnEnd()
    PaperdollWindow.CloseButtonMouseOverEnd()
end

function PaperdollWindow.CloseWindow()
    if PaperdollWindow.BlockClosing then
        PaperdollWindow.BlockClosing = false
        return
    end
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if id == playerId then
        Artemis.DataStore.SaveBoolean("PaperdollOpen", false)
    end
    if Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OnPaperdollClosedByUser then
        pcall(Artemis.OneOnReferee.OnPaperdollClosedByUser, id)
    end
    if DoesWindowNameExist(dialog) then
        DestroyWindow(dialog)
    end
end

function PaperdollWindow.OnRightClickWindow()
    if PaperdollWindow.BlockClosing then
        PaperdollWindow.BlockClosing = false
        return
    end
    PaperdollWindow.OnAvatarScaleBtnRightClick()
end

----------------------------------------------------------------
-- 7. Action Button Implementations:
--    (1) Bag  (2) Skills  (3) Properties  (4) Abilities  (5) Profile
----------------------------------------------------------------

-- (1) [Bag] Backpack Toggle & Drag-Drop Target
function PaperdollWindow.ToggleInventoryWindow()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if not id or id == 0 then return end

    local playerId = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if WindowData.Cursor and WindowData.Cursor.target == true then
        local bpSlot = WindowData.PlayerEquipmentSlot and WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        if bpSlot and bpSlot.objectId then
            HandleSingleLeftClkTarget(bpSlot.objectId)
        end
    elseif SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
        DragSlotDropObjectToObject(playerId)
    else
        if id == playerId and Actions and Actions.ToggleInventoryWindow then
            Actions.ToggleInventoryWindow()
        elseif WindowData.Paperdoll and WindowData.Paperdoll[id] and WindowData.Paperdoll[id].backpackId then
            UserActionUseItem(WindowData.Paperdoll[id].backpackId, false)
        end
    end
    PaperdollWindow.UpdateHeaderControls(id)
end

-- (1b) [Bag] Right-Click -> Equipment Set Quick Dress / Undress / Snapshot Menu
function PaperdollWindow.OnInventoryBtnRightClick()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local playerId = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if id ~= playerId or not ContextMenu or not Artemis or not Artemis.Agents then
        PaperdollWindow.OnAvatarScaleBtnRightClick()
        return
    end

    local Ag = Artemis.Agents
    ContextMenu.CleanUp()
    for p = 1, (Ag.MAX_PROFILES or 5) do
        local prof = Ag.Profiles and Ag.Profiles.drs and Ag.Profiles.drs[p]
        local cnt  = (prof and prof.rules and #prof.rules) or 0
        local lbl  = string.format("★ 装備セット %d を着る: %s (%d部位)", p, (prof and prof.name) or ("セット" .. tostring(p)), cnt)
        ContextMenu.CreateLuaContextMenuItemWithString(W(lbl), 0, "pd_ag_dress_" .. tostring(p), p, (Ag.ActiveProfile and Ag.ActiveProfile.drs == p))
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("▼ 現在の装備セットを脱ぐ (バッグへ収納)"), 0, "pd_ag_undress", nil, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ 今の全身装備を選択中セットへ丸ごと記憶"), 0, "pd_ag_snap", nil, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("◆ エージェント管理 (装備セットタブ) を開く"), 0, "pd_ag_open", nil, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("⚙ PD表示倍率・立ち絵サイズ設定を開く"), 0, "pd_ag_scale", nil, false)

    ContextMenu.ActivateLuaContextMenu(function(code, param)
        if type(code) == "string" and string.find(code, "^pd_ag_dress_") then
            Ag.RunDress(tonumber(param) or 1)
        elseif code == "pd_ag_undress" then
            Ag.RunUndress(nil, false)
        elseif code == "pd_ag_snap" then
            Ag.SnapshotCurrentEquipment(nil)
        elseif code == "pd_ag_open" then
            Ag.OpenTab("drs")
        elseif code == "pd_ag_scale" then
            PaperdollWindow.OnAvatarScaleBtnRightClick()
        end
    end)
end

-- (1.5) [Titles] Player Titles Selection Menu (Server Context Action 918)
function PaperdollWindow.OpenTitlesMenu()
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if playerId == 0 and WindowUtils and WindowUtils.GetActiveDialog then
        local dlg = WindowUtils.GetActiveDialog()
        if dlg and DoesWindowNameExist(dlg) then
            playerId = WindowGetId(dlg) or 0
        end
    end
    if playerId == 0 then return end

    if ContextMenu and ContextMenu.RequestContextAction then
        local code = (ContextMenu.DefaultValues and ContextMenu.DefaultValues.TitlesMenu) or 918
        ContextMenu.RequestContextAction(playerId, code)
    elseif Actions and Actions.TitlesMenu then
        Actions.TitlesMenu()
    end
end

-- (1.6) [Loyalty / Karma / Fame] Server Context Action 915 (Gump ID 999060)
PaperdollWindow.LOYALTY_GUMP_ID        = 999060
PaperdollWindow.SilentLoyaltyFetch     = false
PaperdollWindow.SilentLoyaltyStartTime = 0
PaperdollWindow.PendingLoyaltyCloseAt  = nil
PaperdollWindow.LastLoyaltyFetchTime   = -999
PaperdollWindow.CachedFame             = nil
PaperdollWindow.CachedKarma            = nil

local function NormalizeAndExtractInt(str)
    if not str or str == "" then return nil end
    -- Replace common full-width signs/digits and strip HTML tags & thousand separators
    str = string.gsub(str, "<[^>]+>", "")
    str = string.gsub(str, "－", "-")
    str = string.gsub(str, "ー", "-")
    str = string.gsub(str, "＋", "+")
    str = string.gsub(str, ",", "")
    local sign, digits = string.match(str, "([%+%-]?)%s*(%d+)")
    if not digits then return nil end
    local num = tonumber((sign or "") .. digits)
    return num
end

function PaperdollWindow.LoadCachedKarmaFame()
    if PaperdollWindow.CachedFame == nil and Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
        local savedFame = Artemis.DataStore.LoadNumber("ArtemisProp_CachedFame", -999999)
        if savedFame and savedFame > -999999 then
            PaperdollWindow.CachedFame = savedFame
        end
    end
    if PaperdollWindow.CachedKarma == nil and Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
        local savedKarma = Artemis.DataStore.LoadNumber("ArtemisProp_CachedKarma", -999999)
        if savedKarma and savedKarma > -999999 then
            PaperdollWindow.CachedKarma = savedKarma
        end
    end
end

function PaperdollWindow.SaveCachedKarmaFame()
    if not (Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber) then return end
    if PaperdollWindow.CachedFame ~= nil then
        Artemis.DataStore.SaveNumber("ArtemisProp_CachedFame", PaperdollWindow.CachedFame)
    end
    if PaperdollWindow.CachedKarma ~= nil then
        Artemis.DataStore.SaveNumber("ArtemisProp_CachedKarma", PaperdollWindow.CachedKarma)
    end
end

function PaperdollWindow.OpenLoyaltyRatingMenu()
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if playerId == 0 then return end
    PaperdollWindow.SilentLoyaltyFetch    = false
    PaperdollWindow.PendingLoyaltyCloseAt = nil
    PaperdollWindow.LastLoyaltyFetchTime  = (Interface and Interface.TimeSinceLogin) or 0
    if ContextMenu and ContextMenu.RequestContextAction then
        local code = (ContextMenu.DefaultValues and ContextMenu.DefaultValues.LoyaltyRating) or 915
        ContextMenu.RequestContextAction(playerId, code)
    elseif Actions and Actions.LoyaltyRating then
        Actions.LoyaltyRating()
    end
end

function PaperdollWindow.RequestKarmaFameUpdate(silent)
    local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if playerId == 0 then return end

    -- If Gump 999060 is already open on screen, just parse it directly without closing the user's open gump
    if GumpData and GumpData.Gumps and GumpData.Gumps[PaperdollWindow.LOYALTY_GUMP_ID] then
        local existingWin = GumpData.Gumps[PaperdollWindow.LOYALTY_GUMP_ID].windowName
        if existingWin and DoesWindowNameExist(existingWin) and WindowGetShowing(existingWin) then
            PaperdollWindow.ExtractKarmaFameFromGump(PaperdollWindow.LOYALTY_GUMP_ID)
            PaperdollWindow.RefreshPropWindow()
            return
        end
    end

    local now = (Interface and Interface.TimeSinceLogin) or 0
    PaperdollWindow.SilentLoyaltyFetch     = (silent ~= false)
    PaperdollWindow.SilentLoyaltyStartTime = now
    PaperdollWindow.PendingLoyaltyCloseAt  = nil
    PaperdollWindow.LastLoyaltyFetchTime   = now

    if ContextMenu and ContextMenu.RequestContextAction then
        local code = (ContextMenu.DefaultValues and ContextMenu.DefaultValues.LoyaltyRating) or 915
        ContextMenu.RequestContextAction(playerId, code)
    elseif Actions and Actions.LoyaltyRating then
        Actions.LoyaltyRating()
    end
    PaperdollWindow.RefreshPropWindow()
end

function PaperdollWindow.ExtractKarmaFameFromGump(gumpId)
    gumpId = gumpId or PaperdollWindow.LOYALTY_GUMP_ID
    if not GumpData or not GumpData.Gumps or not GumpData.Gumps[gumpId] then
        return false
    end
    local gData = GumpData.Gumps[gumpId]
    local S = (Artemis and Artemis.S) or WStringToString
    local foundFame  = nil
    local foundKarma = nil
    local pending    = nil

    -- 1. Scan structured GumpData.Gumps[999060].Labels (ordered by numeric index)
    if type(gData.Labels) == "table" then
        local maxIdx = 0
        for k, _ in pairs(gData.Labels) do
            local nk = tonumber(k)
            if nk and nk > maxIdx then maxIdx = nk end
        end
        for i = 1, maxIdx do
            local ld = gData.Labels[i]
            if type(ld) == "table" then
                local tid = tonumber(ld.tid) or 0
                local parm1W = (type(ld.tidParms) == "table" and ld.tidParms[1]) or nil
                local parm1S = parm1W and S(parm1W) or ""
                local txtW   = nil
                if type(ld.windowName) == "string" and ld.windowName ~= "" and DoesWindowNameExist(ld.windowName) then
                    local lblWin = DoesWindowNameExist(ld.windowName .. "ChildLabel") and (ld.windowName .. "ChildLabel") or ld.windowName
                    txtW = LabelGetText(lblWin)
                end
                if (not txtW or txtW == L"") and tid > 0 and GetStringFromTid then
                    if type(ld.tidParms) == "table" and ReplaceTokens then
                        txtW = ReplaceTokens(GetStringFromTid(tid), ld.tidParms)
                    else
                        txtW = GetStringFromTid(tid)
                    end
                end
                local txtS    = txtW and S(txtW) or ""
                local txtLow  = string.lower(txtS)

                if tid == 1049595 then
                    -- "Fame: ~1_AMT~"
                    local n = NormalizeAndExtractInt(parm1S) or NormalizeAndExtractInt(txtS)
                    if n ~= nil then foundFame = n; pending = nil end
                elseif tid == 1049596 then
                    -- "Karma: ~1_AMT~"
                    local n = NormalizeAndExtractInt(parm1S) or NormalizeAndExtractInt(txtS)
                    if n ~= nil then foundKarma = n; pending = nil end
                elseif tid == 1095171 then
                    -- "Fame" header followed by "~1_VAL~ Points" (1095164)
                    pending = "fame"
                elseif tid == 1095172 then
                    -- "Karma" header followed by "~1_VAL~ Points" (1095164)
                    pending = "karma"
                elseif string.find(txtLow, "fame", 1, true) or string.find(txtS, "フェイム", 1, true) or string.find(txtS, "名声", 1, true) then
                    local n = NormalizeAndExtractInt(txtS) or NormalizeAndExtractInt(parm1S)
                    if n ~= nil then
                        foundFame = n
                        pending = nil
                    else
                        pending = "fame"
                    end
                elseif string.find(txtLow, "karma", 1, true) or string.find(txtS, "カルマ", 1, true) then
                    local n = NormalizeAndExtractInt(txtS) or NormalizeAndExtractInt(parm1S)
                    if n ~= nil then
                        foundKarma = n
                        pending = nil
                    else
                        pending = "karma"
                    end
                elseif pending ~= nil then
                    local n = NormalizeAndExtractInt(parm1S) or NormalizeAndExtractInt(txtS)
                    if n ~= nil then
                        if pending == "fame" then
                            foundFame = n
                        elseif pending == "karma" then
                            foundKarma = n
                        end
                        pending = nil
                    end
                end
            end
        end
    end

    -- 2. Fallback scan of GenericGump.LabelsByWindow[topWin] if either value was in a raw text label
    if (foundFame == nil or foundKarma == nil) and GenericGump and GenericGump.LabelsByWindow and gData.windowName then
        local lblList = GenericGump.LabelsByWindow[gData.windowName]
        if type(lblList) == "table" then
            pending = nil
            for _, tv in ipairs(lblList) do
                local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
                if wName and DoesWindowNameExist(wName) then
                    local lblWin = DoesWindowNameExist(wName .. "ChildLabel") and (wName .. "ChildLabel") or wName
                    local txtW = LabelGetText(lblWin)
                    if txtW and txtW ~= L"" then
                        local txtS   = S(txtW)
                        local txtLow = string.lower(txtS)
                        if string.find(txtLow, "fame", 1, true) or string.find(txtS, "フェイム", 1, true) or string.find(txtS, "名声", 1, true) then
                            local n = NormalizeAndExtractInt(txtS)
                            if n ~= nil then
                                if foundFame == nil then foundFame = n end
                                pending = nil
                            else
                                pending = "fame"
                            end
                        elseif string.find(txtLow, "karma", 1, true) or string.find(txtS, "カルマ", 1, true) then
                            local n = NormalizeAndExtractInt(txtS)
                            if n ~= nil then
                                if foundKarma == nil then foundKarma = n end
                                pending = nil
                            else
                                pending = "karma"
                            end
                        elseif pending ~= nil then
                            local n = NormalizeAndExtractInt(txtS)
                            if n ~= nil then
                                if pending == "fame" and foundFame == nil then
                                    foundFame = n
                                elseif pending == "karma" and foundKarma == nil then
                                    foundKarma = n
                                end
                                pending = nil
                            end
                        end
                    end
                end
            end
        end
    end

    local updated = false
    if foundFame ~= nil then
        PaperdollWindow.CachedFame = foundFame
        updated = true
    end
    if foundKarma ~= nil then
        PaperdollWindow.CachedKarma = foundKarma
        updated = true
    end
    if updated then
        PaperdollWindow.SaveCachedKarmaFame()
    end
    return (foundFame ~= nil and foundKarma ~= nil)
end

function PaperdollWindow.OnLoyaltyGumpArrived(gumpId, data)
    local now = (Interface and Interface.TimeSinceLogin) or 0
    PaperdollWindow.ExtractKarmaFameFromGump(gumpId)
    if PaperdollWindow.SilentLoyaltyFetch then
        local winName = data and data.windowName
        if winName and DoesWindowNameExist(winName) then
            WindowSetShowing(winName, false)
        end
        PaperdollWindow.PendingLoyaltyCloseAt = now + 0.08
        PaperdollWindow.RefreshPropWindow()
        return true
    end
    PaperdollWindow.RefreshPropWindow()
    return false
end

function PaperdollWindow.ProcessLoyaltyGump()
    local now = (Interface and Interface.TimeSinceLogin) or 0
    if PaperdollWindow.SilentLoyaltyFetch and (now - (PaperdollWindow.SilentLoyaltyStartTime or 0)) > 3.0 then
        PaperdollWindow.SilentLoyaltyFetch    = false
        PaperdollWindow.PendingLoyaltyCloseAt = nil
        PaperdollWindow.RefreshPropWindow()
        return
    end

    local gumpId = PaperdollWindow.LOYALTY_GUMP_ID
    local gData  = GumpData and GumpData.Gumps and GumpData.Gumps[gumpId]
    if not gData then return end

    local winName = gData.windowName
    if PaperdollWindow.SilentLoyaltyFetch then
        if GumpsParsing and GumpsParsing.ToShow then
            GumpsParsing.ToShow[gumpId] = 0
        end
        if winName and DoesWindowNameExist(winName) and WindowGetShowing(winName) then
            WindowSetShowing(winName, false)
        end
    end

    local bothFound = PaperdollWindow.ExtractKarmaFameFromGump(gumpId)
    if PaperdollWindow.SilentLoyaltyFetch then
        if bothFound or (PaperdollWindow.PendingLoyaltyCloseAt and now >= PaperdollWindow.PendingLoyaltyCloseAt) then
            if winName and DoesWindowNameExist(winName) then
                local wId = WindowGetId(winName)
                if wId and wId ~= 0 and GenericGumpOnRClicked then
                    pcall(GenericGumpOnRClicked, wId)
                end
            end
            if GumpsParsing and GumpsParsing.DestroyGump then
                pcall(GumpsParsing.DestroyGump, gumpId)
            end
            PaperdollWindow.SilentLoyaltyFetch    = false
            PaperdollWindow.PendingLoyaltyCloseAt = nil
            PaperdollWindow.RefreshPropWindow()
        end
    end
end

function PaperdollWindow.CycleStatLock(attrId)
    if attrId == nil or not WindowData or not WindowData.PlayerStatus or not WindowData.PlayerStatus.StatLock then
        return
    end
    local cur = tonumber(WindowData.PlayerStatus.StatLock[attrId]) or 0
    local nextLock = cur + 1
    if nextLock > 2 then
        nextLock = 0
    end
    WindowData.PlayerStatus.StatLock[attrId] = nextLock
    if UpdateStatLock then
        pcall(UpdateStatLock, attrId)
    end
    PaperdollWindow.RefreshPropWindow()
end

function PaperdollWindow.ShowStatLockTooltip(btnName, row)
    if not btnName or not row or not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
    local ps = WindowData and WindowData.PlayerStatus
    local lockState = (ps and ps.StatLock and row.statLockId ~= nil and tonumber(ps.StatLock[row.statLockId])) or 0
    local stateStr = (lockState == 0 and "上昇 (▲ UP)") or (lockState == 1 and "下降 (▼ DOWN)") or "ロック (🔒 LOCKED)"

    Tooltips.CreateTextOnlyTooltip(btnName, nil)
    Tooltips.SetTooltipText(1, 1, Artemis.W((row.label or "") .. " ステータスロック設定"))
    Tooltips.SetTooltipColor(1, 1, 255, 215, 90)
    Tooltips.SetTooltipText(2, 1, Artemis.W("現在の状態: " .. stateStr))
    if lockState == 0 then
        Tooltips.SetTooltipColor(2, 1, 85, 240, 145)
    elseif lockState == 1 then
        Tooltips.SetTooltipColor(2, 1, 255, 175, 75)
    else
        Tooltips.SetTooltipColor(2, 1, 170, 195, 225)
    end
    Tooltips.SetTooltipText(3, 1, Artemis.W("[左クリック] 上昇(▲) ➔ 下降(▼) ➔ ロック(🔒) を順番に切替"))
    Tooltips.SetTooltipColor(3, 1, 120, 215, 255)
    Tooltips.Finalize()
    Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

-- (2) [Prop] Character Properties / Status Sheet Window
function PaperdollWindow.ToggleCharacterSheet()
    PaperdollWindow.LoadCachedKarmaFame()
    local win = "ArtemisPropWindow"
    if DoesWindowNameExist(win) then
        local _, curH = WindowGetDimensions(win)
        if (tonumber(curH) or 0) ~= 576 or not DoesWindowNameExist(win .. "StatLock1") or not DoesWindowNameExist(win .. "BtnKarmaSync") then
            DestroyWindow(win)
        end
    end
    local openedNow = false
    if DoesWindowNameExist(win) then
        local nextShow = not WindowGetShowing(win)
        WindowSetShowing(win, nextShow)
        if nextShow then
            openedNow = true
            PaperdollWindow.RefreshPropWindow()
        end
    else
        openedNow = true
        PaperdollWindow.CreatePropWindow()
        PaperdollWindow.RefreshPropWindow()
    end
    if openedNow then
        local now = (Interface and Interface.TimeSinceLogin) or 0
        if (now - (PaperdollWindow.LastLoyaltyFetchTime or -999)) > 5.0 then
            PaperdollWindow.RequestKarmaFameUpdate(true)
        end
    end
    local playerId = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if playerId ~= 0 then
        PaperdollWindow.UpdateHeaderControls(playerId)
    end
end

PaperdollWindow.PropCaps = {
    Strength              = 150,
    Dexterity             = 150,
    Intelligence          = 150,
    StatCap               = 260,
    DamageChanceIncrease  = 100,
    HitChanceIncrease     = 45,
    SwingSpeedIncrease    = 60,
    LowerReagentCost      = 100,
    HitPointRegen         = 18,
    ManaRegen             = 30,
    ReflectPhysicalDamage = 105,
    EnhancePotions        = 50,
    DefenseChanceIncrease = 45,
    FasterCastRecovery    = 6,
    FasterCasting         = 4,
    LowerManaCost         = 40,
}

PaperdollWindow.PropSections = {
    { col = 1, y = 32,  height = 280, title = "基本ステータス・能力値 (▲/▼/🔒切替)", dividers = { 167, 281 } },
    { col = 1, y = 318, height = 132, title = "5属性抵抗 (現在値 / 上限)" },
    { col = 1, y = 456, height = 112, title = "所持重量・ペット枠・状態" },
    { col = 2, y = 32,  height = 152, title = "近接戦闘・防御補正" },
    { col = 2, y = 190, height = 92,  title = "自動回復 (現在値 / 上限)" },
    { col = 2, y = 288, height = 132, title = "魔法詠唱・コスト軽減" },
    { col = 2, y = 426, height = 142, title = "POT・幸運・資産・フェイム・カルマ" },
}

PaperdollWindow.PropRows = {
    -- Left Column (1): Core Stats & Vitals (2-line clear layout per stat + StatLock button + Stat Cap)
    -- Note: Sub-rows (isSub = true) intentionally do NOT have icons per user design!
    { col = 1, y = 56,  label = "STR (筋力)",           key = "Strength",          statId = 5,  statLockId = 0, icon = "ui_stat_str",       color = { r = 255, g = 215, b = 95  } },
    { col = 1, y = 73,  label = "└ 装備補正 (STR+)",    key = "IncreaseStr",       isSub = true },
    { col = 1, y = 92,  label = "DEX (敏捷)",           key = "Dexterity",         statId = 6,  statLockId = 1, icon = "ui_stat_dex",       color = { r = 130, g = 235, b = 155 } },
    { col = 1, y = 109, label = "└ 装備補正 (DEX+)",    key = "IncreaseDex",       isSub = true },
    { col = 1, y = 128, label = "INT (知力)",           key = "Intelligence",      statId = 7,  statLockId = 2, icon = "ui_stat_int",       color = { r = 125, g = 205, b = 255 } },
    { col = 1, y = 145, label = "└ 装備補正 (INT+)",    key = "IncreaseInt",       isSub = true },

    { col = 1, y = 171, label = "HP (ヒットポイント)",   key = "Health",            statId = 1,  icon = "ui_stat_hp",        color = { r = 255, g = 145, b = 135 } },
    { col = 1, y = 188, label = "└ HP上限増加 (HPI)",   key = "IncreaseHitPoints", isSub = true },
    { col = 1, y = 207, label = "スタミナ (Stamina)",   key = "Stamina",           statId = 2,  icon = "ui_stat_stam",      color = { r = 255, g = 230, b = 120 } },
    { col = 1, y = 224, label = "└ スタミナ増加",       key = "IncreaseStam",      isSub = true },
    { col = 1, y = 243, label = "マナ (Mana)",          key = "Mana",              statId = 3,  icon = "ui_stat_mana",      color = { r = 135, g = 205, b = 255 } },
    { col = 1, y = 260, label = "└ マナ増加",           key = "IncreaseMana",      isSub = true },

    { col = 1, y = 286, label = "ステータス合計",       key = "StatCap",           statId = 8,  icon = "ui_stat_statcap",   color = { r = 235, g = 242, b = 255 } },

    -- Left Column (2): 5 Elemental Resistances
    { col = 1, y = 342, label = "物理抵抗 (Phys)",      key = "PhysicalResist",    statId = 15, icon = "ui_stat_phys_res",   color = { r = 215, g = 220, b = 230 } },
    { col = 1, y = 362, label = "炎抵抗 (Fire)",        key = "FireResist",        statId = 16, icon = "ui_stat_fire_res",   color = { r = 255, g = 135, b = 105 } },
    { col = 1, y = 382, label = "冷気抵抗 (Cold)",      key = "ColdResist",        statId = 17, icon = "ui_stat_cold_res",   color = { r = 125, g = 205, b = 255 } },
    { col = 1, y = 402, label = "毒抵抗 (Poison)",      key = "PoisonResist",      statId = 18, icon = "ui_stat_poison_res", color = { r = 130, g = 235, b = 130 } },
    { col = 1, y = 422, label = "エネ抵抗 (Energy)",    key = "EnergyResist",      statId = 19, icon = "ui_stat_energy_res", color = { r = 215, g = 145, b = 255 } },

    -- Left Column (3): Weight, Followers, Notoriety & War Mode
    { col = 1, y = 480, label = "重量 (Weight)",        key = "Weight",            statId = 11, icon = "ui_stat_weight",    color = { r = 235, g = 242, b = 255 } },
    { col = 1, y = 502, label = "ペット枠 (Follow)",    key = "Followers",         statId = 13, icon = "ui_stat_followers", color = { r = 235, g = 242, b = 255 } },
    { col = 1, y = 524, label = "└ 善悪属性 (Noto)",    key = "Notoriety",         isSub = true },
    { col = 1, y = 544, label = "└ 戦闘態勢 (Mode)",    key = "WarMode",           isSub = true },

    -- Right Column (1): Melee Combat & Defense
    { col = 2, y = 56,  label = "武器ダメージ",         key = "Damage",                statId = 20, icon = "ui_stat_damage", color = { r = 255, g = 195, b = 110 } },
    { col = 2, y = 76,  label = "命中率 (HCI)",         key = "HitChanceIncrease",     statId = 21, icon = "ui_stat_hci",    suffix = "%" },
    { col = 2, y = 96,  label = "回避率 (DCI)",         key = "DefenseChanceIncrease", statId = 30, icon = "ui_stat_dci",    suffix = "%" },
    { col = 2, y = 116, label = "速度増加 (SSI)",       key = "SwingSpeedIncrease",    statId = 22, icon = "ui_stat_ssi",    suffix = "%" },
    { col = 2, y = 136, label = "ダメージ増加 (DI)",    key = "DamageChanceIncrease",  statId = 23, icon = "ui_stat_di",     suffix = "%" },
    { col = 2, y = 156, label = "物理反射 (RPD)",       key = "ReflectPhysicalDamage", statId = 28, icon = "ui_stat_rpd",    suffix = "%" },

    -- Right Column (2): Regeneration (1 dedicated row per vital)
    { col = 2, y = 214, label = "HP回復 (HP Regen)",    key = "HitPointRegen",     statId = 25, icon = "ui_stat_hp_regen"   },
    { col = 2, y = 234, label = "スタミナ回復 (Stam)",  key = "StamRegen",         statId = 26, icon = "ui_stat_stam_regen" },
    { col = 2, y = 254, label = "マナ回復 (Mana Regen)", key = "ManaRegen",        statId = 27, icon = "ui_stat_mana_regen" },

    -- Right Column (3): Magic & Cost Reduction
    { col = 2, y = 312, label = "ファストキャスト(FC)", key = "FasterCasting",      statId = 33, icon = "ui_stat_fc"  },
    { col = 2, y = 332, label = "キャスト回復 (FCR)",   key = "FasterCastRecovery", statId = 32, icon = "ui_stat_fcr" },
    { col = 2, y = 352, label = "魔法ダメージ (SDI)",   key = "SpellDamageIncrease", statId = 31, icon = "ui_stat_sdi", suffix = "%" },
    { col = 2, y = 372, label = "マナコスト (LMC)",     key = "LowerManaCost",      statId = 34, icon = "ui_stat_lmc", suffix = "%" },
    { col = 2, y = 392, label = "秘薬コスト (LRC)",     key = "LowerReagentCost",   statId = 24, icon = "ui_stat_lrc", suffix = "%" },

    -- Right Column (4): Potions, Luck, Gold, Tithing, Fame & Karma
    { col = 2, y = 449, label = "POT強化 (EP)",         key = "EnhancePotions",    statId = 29, icon = "ui_stat_ep",      suffix = "%" },
    { col = 2, y = 468, label = "幸運 (Luck)",          key = "Luck",              statId = 10, icon = "ui_stat_luck",    color = { r = 255, g = 225, b = 110 } },
    { col = 2, y = 487, label = "所持金 (Gold)",        key = "Gold",              statId = 12, icon = "ui_stat_gold"     },
    { col = 2, y = 506, label = "奉納点 (Tithing)",     key = "TithingPoints",     statId = 44, icon = "ui_stat_tithing"  },
    { col = 2, y = 525, label = "フェイム (Fame)",      key = "Fame",              isLoyalty = true, icon = "ui_stat_fame",  color = { r = 255, g = 215, b = 95  } },
    { col = 2, y = 544, label = "カルマ (Karma)",       key = "Karma",             isLoyalty = true, icon = "ui_stat_karma", color = { r = 125, g = 215, b = 255 } },
}

function PaperdollWindow.BeginPropStatDrag(row)
    if not row or row.isSub or not row.statId then return end
    if not DragSlotSetActionMouseClickData or not SystemData or not SystemData.UserAction then return end
    if (not WindowData or not WindowData.PlayerStatsDataCSV) and UOBuildTableFromCSV then
        pcall(UOBuildTableFromCSV, "Data/GameData/playerstats.csv", "PlayerStatsDataCSV")
    end
    local statId = tonumber(row.statId)
    if not statId then return end
    local csvEntry = WindowData and WindowData.PlayerStatsDataCSV and WindowData.PlayerStatsDataCSV[statId]
    local iconId = (csvEntry and tonumber(csvEntry.iconId)) or 745
    if statId == 44 and (not iconId or iconId == 0) then
        iconId = 85800
    end
    DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_PLAYER_STATS, statId, iconId)
end

function PaperdollWindow.ShowPropStatTooltip(btnName, row)
    if not btnName or not row or not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
    if row.isLoyalty then
        Tooltips.CreateTextOnlyTooltip(btnName, nil)
        Tooltips.SetTooltipText(1, 1, Artemis.W(row.label or ""))
        Tooltips.SetTooltipColor(1, 1, 255, 215, 90)
        Tooltips.SetTooltipText(2, 1, Artemis.W("[左クリック] サーバーから最新のフェイム・カルマ数値を再取得"))
        Tooltips.SetTooltipColor(2, 1, 120, 215, 255)
        Tooltips.SetTooltipText(3, 1, Artemis.W("[右クリック] 忠誠度・カルマ・都市忠誠度メニュー (Loyalty Rating) を開く"))
        Tooltips.SetTooltipColor(3, 1, 205, 215, 230)
        Tooltips.Finalize()
        Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
        return
    end
    if (not WindowData or not WindowData.PlayerStatsDataCSV) and UOBuildTableFromCSV then
        pcall(UOBuildTableFromCSV, "Data/GameData/playerstats.csv", "PlayerStatsDataCSV")
    end
    Tooltips.CreateTextOnlyTooltip(btnName, nil)
    Tooltips.SetTooltipText(1, 1, Artemis.W(row.label or ""))
    Tooltips.SetTooltipColor(1, 1, 255, 215, 90)
    Tooltips.SetTooltipText(2, 1, Artemis.W("[左ドラッグ] ホットバーに登録して数値を常時表示"))
    Tooltips.SetTooltipColor(2, 1, 120, 215, 255)

    local statId = tonumber(row.statId)
    local csvEntry = statId and WindowData and WindowData.PlayerStatsDataCSV and WindowData.PlayerStatsDataCSV[statId]
    local detailTid = csvEntry and tonumber(csvEntry.detailTid) or 0
    if detailTid and detailTid > 0 and GetStringFromTid then
        local descW = GetStringFromTid(detailTid)
        if descW and descW ~= L"" then
            Tooltips.SetTooltipText(3, 1, descW)
            Tooltips.SetTooltipColor(3, 1, 205, 215, 230)
        end
    end
    Tooltips.Finalize()
    Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

local function GetPropCapValue(statKey)
    local ps = WindowData and WindowData.PlayerStatus
    if ps and ps["Max" .. statKey] ~= nil then
        local m = tonumber(ps["Max" .. statKey])
        if m and m > 0 then
            return m
        end
    end
    local baseCap = (CharacterSheet and CharacterSheet.Caps and tonumber(CharacterSheet.Caps[statKey])) or PaperdollWindow.PropCaps[statKey]
    if not baseCap then
        return nil
    end
    local bonus = (CharacterSheet and CharacterSheet.CapsBonus and tonumber(CharacterSheet.CapsBonus[statKey])) or 0
    return baseCap + bonus
end

function PaperdollWindow.CreatePropWindow()
    local UI = Artemis.UI
    local win = "ArtemisPropWindow"
    if DoesWindowNameExist(win) then return end

    UI.CreateWindow({
        name    = win,
        width   = 620,
        height  = 576,
        point   = "topleft",
        x       = 660,
        y       = 78,
        visible = true,
        movable = true,
    })

    UI.CreateLabel(win, win .. "Title", {
        text      = "キャラクタープロパティ (Character Properties)",
        x         = 12,
        y         = 7,
        width     = 404,
        fontScale = 0.88,
        wordWrap  = false,
        color     = { r = 255, g = 215, b = 90 },
    })

    UI.CreateButton(win, win .. "BtnKarmaSync", {
        text      = "カルマ更新",
        x         = 420,
        y         = 5,
        width     = 76,
        height    = 20,
        fontScale = 0.74,
        style     = "default",
        tooltip   = "サーバーから最新のフェイム (Fame) ・カルマ (Karma) 数値をバックグラウンドで再取得します",
        onClick   = function()
            PaperdollWindow.RequestKarmaFameUpdate(true)
        end,
    })

    UI.CreateButton(win, win .. "BtnLoyaltyMenu", {
        text      = "忠誠度メニュー",
        x         = 500,
        y         = 5,
        width     = 84,
        height    = 20,
        fontScale = 0.72,
        style     = "primary",
        tooltip   = "サーバーの『忠誠度・カルマ・都市忠誠度メニュー (Loyalty Rating)』ガンプを開きます",
        onClick   = function()
            PaperdollWindow.OpenLoyaltyRatingMenu()
        end,
    })

    UI.CreateButton(win, win .. "BtnClose", {
        text    = "X",
        x       = 588,
        y       = 5,
        width   = 24,
        height  = 20,
        style   = "danger",
        onClick = function()
            WindowSetShowing(win, false)
            local pid = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
            if pid ~= 0 then PaperdollWindow.UpdateHeaderControls(pid) end
        end,
    })

    for sIdx, sec in ipairs(PaperdollWindow.PropSections) do
        local sx = (sec.col == 1) and 8 or 314
        UI.CreateCard(win, win .. "SecCard" .. sIdx, {
            x      = sx,
            y      = sec.y,
            width  = 298,
            height = sec.height,
        })
        UI.CreateLabel(win, win .. "SecHdr" .. sIdx, {
            text      = sec.title,
            x         = sx + 10,
            y         = sec.y + 4,
            width     = 278,
            height    = 18,
            fontScale = 0.80,
            wordWrap  = false,
            color     = (Artemis.Config and Artemis.Config.Theme and Artemis.Config.Theme.TextAccent) or { r = 110, g = 200, b = 255 },
        })
        UI.CreateDivider(win, win .. "SecHdrDiv" .. sIdx, {
            x      = sx + 8,
            y      = sec.y + 21,
            width  = 282,
            height = 1,
        })
        if sec.dividers then
            for dIdx, dy in ipairs(sec.dividers) do
                UI.CreateDivider(win, win .. "SecSubDiv" .. sIdx .. "_" .. dIdx, {
                    x      = sx + 10,
                    y      = dy,
                    width  = 278,
                    height = 1,
                })
            end
        end
    end

    for idx, row in ipairs(PaperdollWindow.PropRows) do
        local sx          = (row.col == 1) and 8 or 314
        local isSub       = (row.isSub == true)
        local hasStatLock = (row.statLockId ~= nil)
        local lblFont     = isSub and 0.77 or 0.84
        local valFont     = isSub and 0.80 or 0.86
        local lblCol      = isSub and { r = 138, g = 162, b = 192 } or { r = 188, g = 204, b = 226 }

        if not isSub and row.icon and (row.statId or row.isLoyalty) then
            UI.CreateIconButton(win, win .. "Icon" .. idx, {
                icon           = row.icon,
                x              = sx + 8,
                y              = row.y - 1,
                width          = 18,
                height         = 18,
                iconSize       = 16,
                iconSourceSize = 64,
                style          = "default",
                onMouseDown    = function()
                    if row.statId then
                        PaperdollWindow.BeginPropStatDrag(row)
                    end
                end,
                onClick        = function()
                    if row.isLoyalty then
                        PaperdollWindow.RequestKarmaFameUpdate(true)
                    end
                end,
                onRClick       = function()
                    if row.isLoyalty then
                        PaperdollWindow.OpenLoyaltyRatingMenu()
                    end
                end,
                onHover        = function(btnName)
                    PaperdollWindow.ShowPropStatTooltip(btnName, row)
                end,
            })
        end

        UI.CreateLabel(win, win .. "Lbl" .. idx, {
            text      = row.label,
            x         = isSub and (sx + 26) or (sx + 30),
            y         = row.y,
            width     = 192,
            height    = 18,
            fontScale = lblFont,
            wordWrap  = false,
            color     = lblCol,
        })

        -- For STR/DEX/INT rows with a StatLock button on the right (sx + 266..290),
        -- anchor the right-aligned 186px value box at sx + 74 (ends at sx + 260).
        -- For all other rows, anchor at sx + 102 (ends at sx + 288).
        UI.CreateLabel(win, win .. "Val" .. idx, {
            text      = "--",
            x         = hasStatLock and (sx + 74) or (sx + 102),
            y         = row.y,
            width     = 186,
            height    = 18,
            fontScale = valFont,
            align     = "right",
            wordWrap  = false,
            color     = row.color or { r = 238, g = 244, b = 255 },
        })

        if hasStatLock then
            local lockAttrId = row.statLockId
            UI.CreateIconButton(win, win .. "StatLock" .. idx, {
                icon      = "ui_icon_skill_up",
                x         = sx + 266,
                y         = row.y - 1,
                width     = 24,
                height    = 18,
                iconSize  = 14,
                style     = "success",
                onClick   = function()
                    PaperdollWindow.CycleStatLock(lockAttrId)
                end,
                onHover   = function(btnName)
                    PaperdollWindow.ShowStatLockTooltip(btnName, row)
                end,
            })
        end
    end
end

local NOTORIETY_PROP_LABELS = {
    [1] = { text = "灰 (無属性 / None)",       color = { r = 192, g = 204, b = 220 } },
    [2] = { text = "青 (善人 / Innocent)",     color = { r = 90,  g = 198, b = 255 } },
    [3] = { text = "緑 (同盟 / Friend)",       color = { r = 75,  g = 235, b = 95  } },
    [4] = { text = "灰 (攻撃可 / CanAttack)",  color = { r = 192, g = 204, b = 220 } },
    [5] = { text = "灰 (犯罪者 / Criminal)",   color = { r = 180, g = 192, b = 210 } },
    [6] = { text = "橙 (敵対 / Enemy)",        color = { r = 255, g = 155, b = 60  } },
    [7] = { text = "赤 (殺人者 / Murderer)",   color = { r = 255, g = 85,  b = 85  } },
    [8] = { text = "黄 (無敵 / Invulnerable)", color = { r = 255, g = 220, b = 75  } },
}

function PaperdollWindow.RefreshPropWindow()
    local win = "ArtemisPropWindow"
    if not DoesWindowNameExist(win) or not WindowGetShowing(win) then return end
    local ps = WindowData and WindowData.PlayerStatus
    if not ps then return end
    PaperdollWindow.LoadCachedKarmaFame()

    if DoesWindowNameExist(win .. "Title") then
        Artemis.UI.SetText(win .. "Title", "キャラクタープロパティ (Character Properties)", { r = 255, g = 215, b = 90 })
    end
    if DoesWindowNameExist(win .. "BtnKarmaSync") then
        Artemis.UI.SetButtonStyle(
            win .. "BtnKarmaSync",
            PaperdollWindow.SilentLoyaltyFetch and "primary" or "default",
            PaperdollWindow.SilentLoyaltyFetch and "取得中..." or "カルマ更新"
        )
    end
    if PaperdollWindow.PropSections then
        local hdrCol = (Artemis.Config and Artemis.Config.Theme and Artemis.Config.Theme.TextAccent) or { r = 110, g = 200, b = 255 }
        for sIdx, sec in ipairs(PaperdollWindow.PropSections) do
            if DoesWindowNameExist(win .. "SecHdr" .. sIdx) then
                Artemis.UI.SetText(win .. "SecHdr" .. sIdx, sec.title, hdrCol)
            end
        end
    end

    for idx, row in ipairs(PaperdollWindow.PropRows) do
        local isSub  = (row.isSub == true)
        local lblCol = isSub and { r = 138, g = 162, b = 192 } or { r = 188, g = 204, b = 226 }
        if DoesWindowNameExist(win .. "Lbl" .. idx) then
            Artemis.UI.SetText(win .. "Lbl" .. idx, row.label, lblCol)
        end

        if row.statLockId ~= nil and DoesWindowNameExist(win .. "StatLock" .. idx) then
            local lockState = (ps.StatLock and tonumber(ps.StatLock[row.statLockId])) or 0
            if lockState == 0 then
                Artemis.UI.UpdateIconButton(win .. "StatLock" .. idx, {
                    icon   = "ui_icon_skill_up",
                    bg     = { r = 16, g = 56, b = 38, a = 0.94 },
                    border = { r = 52, g = 195, b = 120, a = 0.96 },
                })
            elseif lockState == 1 then
                Artemis.UI.UpdateIconButton(win .. "StatLock" .. idx, {
                    icon   = "ui_icon_skill_down",
                    bg     = { r = 68, g = 38, b = 14, a = 0.94 },
                    border = { r = 225, g = 140, b = 48, a = 0.96 },
                })
            else
                local T = (Artemis.Config and Artemis.Config.Theme) or {}
                Artemis.UI.UpdateIconButton(win .. "StatLock" .. idx, {
                    icon   = "ui_icon_skill_lock",
                    bg     = T.BtnNormalBG     or { r = 24, g = 32, b = 46, a = 0.94 },
                    border = T.BtnNormalBorder or { r = 72, g = 96, b = 128, a = 0.95 },
                })
            end
        end

        local valStr   = "--"
        local valColor = row.color or { r = 238, g = 244, b = 255 }
        local k        = row.key

        if k == "Strength" or k == "Dexterity" or k == "Intelligence" then
            local cur = tonumber(ps[k]) or 0
            local cap = GetPropCapValue(k) or 150
            valStr = string.format("%d / %d", cur, cap)
        elseif k == "IncreaseStr" or k == "IncreaseDex" or k == "IncreaseInt" then
            local inc = tonumber(ps[k]) or 0
            valStr = string.format("%+d", inc)
            if inc > 0 then
                valColor = { r = 125, g = 220, b = 255 }
            elseif inc < 0 then
                valColor = { r = 255, g = 115, b = 115 }
            else
                valColor = { r = 130, g = 148, b = 170 }
            end
        elseif k == "Health" or k == "Stamina" or k == "Mana" then
            local cur = tonumber(ps["Current" .. k]) or 0
            local max = tonumber(ps["Max" .. k]) or 0
            valStr = string.format("%d / %d", cur, max)
        elseif k == "IncreaseHitPoints" then
            local incMax = tonumber(ps.IncreaseHitPointsMax) or tonumber(ps.IncreaseHitPoints) or 0
            valStr = string.format("%+d / 25", incMax)
            if incMax >= 25 then
                valColor = { r = 135, g = 240, b = 165 }
            elseif incMax > 0 then
                valColor = { r = 125, g = 220, b = 255 }
            elseif incMax < 0 then
                valColor = { r = 255, g = 115, b = 115 }
            else
                valColor = { r = 130, g = 148, b = 170 }
            end
        elseif k == "IncreaseStam" or k == "IncreaseMana" then
            local incMax = tonumber(ps[k .. "Max"]) or tonumber(ps[k]) or 0
            valStr = string.format("%+d", incMax)
            if incMax > 0 then
                valColor = { r = 125, g = 220, b = 255 }
            elseif incMax < 0 then
                valColor = { r = 255, g = 115, b = 115 }
            else
                valColor = { r = 130, g = 148, b = 170 }
            end
        elseif k == "StatCap" then
            local sum = (tonumber(ps.Strength) or 0) + (tonumber(ps.Dexterity) or 0) + (tonumber(ps.Intelligence) or 0)
            local cap = tonumber(ps.StatCap) or GetPropCapValue("StatCap") or 260
            valStr = string.format("%d / %d", sum, cap)
        elseif k == "PhysicalResist" or k == "FireResist" or k == "ColdResist" or k == "PoisonResist" or k == "EnergyResist" then
            local cur = tonumber(ps[k]) or 0
            local max = tonumber(ps["Max" .. k]) or 70
            valStr = string.format("%d / %d", cur, max)
        elseif k == "Damage" then
            valStr = string.format("%d - %d", tonumber(ps.MinDamage or ps.Damage) or 0, tonumber(ps.MaxDamage) or 0)
        elseif k == "Weight" then
            local cur = tonumber(ps.Weight) or 0
            local max = tonumber(ps.MaxWeight) or 0
            valStr = string.format("%d / %d", cur, max)
            if max > 0 and cur >= max then
                valColor = { r = 255, g = 95, b = 95 }
            end
        elseif k == "Followers" then
            valStr = string.format("%d / %d", tonumber(ps.Followers) or 0, tonumber(ps.MaxFollowers) or 5)
        elseif k == "Notoriety" then
            local pid = tonumber(ps.PlayerId) or 0
            local notoIdx = (Artemis and Artemis.PlayerHUD and Artemis.PlayerHUD.GetPlayerNotorietyIndex and Artemis.PlayerHUD.GetPlayerNotorietyIndex(pid)) or 2
            local nInfo = NOTORIETY_PROP_LABELS[notoIdx] or NOTORIETY_PROP_LABELS[2]
            valStr   = nInfo.text
            valColor = nInfo.color
        elseif k == "WarMode" then
            if ps.InWarMode == true then
                valStr   = "War (戦闘態勢)"
                valColor = { r = 255, g = 105, b = 95 }
            else
                valStr   = "Peace (非戦闘)"
                valColor = { r = 135, g = 225, b = 165 }
            end
        elseif k == "Fame" then
            if PaperdollWindow.CachedFame ~= nil then
                local f = tonumber(PaperdollWindow.CachedFame) or 0
                valStr = string.format("%d / 15000", f)
                if f >= 15000 then
                    valColor = { r = 135, g = 240, b = 165 }
                else
                    valColor = { r = 255, g = 215, b = 95 }
                end
            elseif PaperdollWindow.SilentLoyaltyFetch then
                valStr   = "取得中..."
                valColor = { r = 130, g = 195, b = 245 }
            else
                valStr   = "未取得 [更新]"
                valColor = { r = 140, g = 162, b = 190 }
            end
        elseif k == "Karma" then
            if PaperdollWindow.CachedKarma ~= nil then
                local km = tonumber(PaperdollWindow.CachedKarma) or 0
                if km == 0 then
                    valStr   = "0 / 15000"
                    valColor = { r = 200, g = 210, b = 225 }
                else
                    valStr = string.format("%+d / 15000", km)
                    if km >= 15000 then
                        valColor = { r = 135, g = 240, b = 165 }
                    elseif km > 0 then
                        valColor = { r = 125, g = 215, b = 255 }
                    else
                        valColor = { r = 255, g = 110, b = 110 }
                    end
                end
            elseif PaperdollWindow.SilentLoyaltyFetch then
                valStr   = "取得中..."
                valColor = { r = 130, g = 195, b = 245 }
            else
                valStr   = "未取得 [更新]"
                valColor = { r = 140, g = 162, b = 190 }
            end
        else
            local v   = ps[k]
            local cap = GetPropCapValue(k)
            local suf = row.suffix or ""
            if v ~= nil then
                local numV = tonumber(v) or 0
                if cap then
                    valStr = string.format("%d / %d%s", numV, cap, suf)
                    if numV >= cap and cap > 0 then
                        valColor = { r = 135, g = 240, b = 165 }
                    end
                else
                    valStr = tostring(v) .. suf
                end
            end
        end
        Artemis.UI.SetText(win .. "Val" .. idx, valStr, valColor)
    end
end

-- (3) [Abil] Unified Character Abilities (Delegates to Modules/CharacterAbilities.lua)
PaperdollWindow.WEAPONABILITY_OFFSET = 1000
PaperdollWindow.RACIALABILITY_OFFSET = 3000

function PaperdollWindow.ToggleCharacterAbilities()
    if DoesWindowNameExist("ArtemisAbilWindow") then
        pcall(DestroyWindow, "ArtemisAbilWindow")
    end
    if CharacterAbilities and CharacterAbilities.Toggle then
        CharacterAbilities.Toggle()
    else
        ToggleWindowByName("CharacterAbilities", "", nil)
    end
end

function PaperdollWindow.CreateAbilWindow()
    if CharacterAbilities and CharacterAbilities.Refresh then
        CharacterAbilities.Refresh()
    end
end

function PaperdollWindow.RefreshAbilWindow()
    if CharacterAbilities and CharacterAbilities.Refresh then
        CharacterAbilities.Refresh()
    end
end

function PaperdollWindow.OnAbilitySlotLButtonDown(flags)
    if CharacterAbilities and CharacterAbilities.ItemLButtonDown then
        CharacterAbilities.ItemLButtonDown(flags)
    end
end

function PaperdollWindow.OnAbilitySlotLButtonUp(flags)
    if CharacterAbilities and CharacterAbilities.ItemLButtonUp then
        CharacterAbilities.ItemLButtonUp(flags)
    end
end

function PaperdollWindow.OnAbilitySlotMouseOver()
    if CharacterAbilities and CharacterAbilities.ItemMouseOver then
        CharacterAbilities.ItemMouseOver()
    end
end

-- (4) [Skill] Artemis Skills Window (Unified Category Tabs + Live Search + Real Icons + Tracker & AutoLock)
PaperdollWindow.SkillsRegistered  = false
PaperdollWindow.SkillsCategory    = 1   -- 1:Learned, 2:All, 3:Combat, 4:Magic, 5:Trade, 6:Wild, 7:Thief, 8:Bard, 9:Misc, 10:Custom
PaperdollWindow.SkillsSortByVal   = true
PaperdollWindow.SkillsPage        = 1
PaperdollWindow.SKILLS_PER_PAGE   = 14
PaperdollWindow.SkillsSearchQuery = ""
PaperdollWindow.FilteredSkills    = {}
PaperdollWindow._RegisteredSkillsSearchWatcher = false

PaperdollWindow.SKILL_CATEGORIES = {
    { id = 1,  label = "習得済",   skills = nil, mode = "learned" },
    { id = 2,  label = "全58種",   skills = nil, mode = "all"     },
    { id = 3,  label = "戦闘",     skills = { 2, 5, 18, 21, 23, 31, 40, 50, 51, 58, 54 } },
    { id = 4,  label = "魔法",     skills = { 9, 13, 17, 32, 33, 34, 38, 39, 46, 47, 37, 26 } },
    { id = 5,  label = "生産",     skills = { 1, 6, 8, 11, 12, 14, 20, 27, 30, 35, 52, 55 } },
    { id = 6,  label = "野生",     skills = { 3, 4, 10, 19, 24, 56, 57 } },
    { id = 7,  label = "盗み",     skills = { 15, 25, 29, 42, 44, 45, 48, 49 } },
    { id = 8,  label = "音楽",     skills = { 16, 36, 41, 43 } },
    { id = 9,  label = "その他",   skills = { 7, 22, 28, 53 } },
    { id = 10, label = "★カスタム", skills = nil, mode = "custom" },
}

function PaperdollWindow.EnsureSkillsRegistered()
    if PaperdollWindow.SkillsRegistered then return end
    PaperdollWindow.SkillsRegistered = true
    if not WindowData or not WindowData.SkillsCSV or not WindowData.SkillsCSV[1] then
        pcall(UOBuildTableFromCSV, "data/gamedata/skilldata.csv", "SkillsCSV")
    end
    if Artemis and Artemis.DataStore and Artemis.DataStore.Acquire then
        for i = 0, 57 do
            Artemis.DataStore:Acquire("SkillDynamicData", i, "PaperdollSkills")
        end
        Artemis.DataStore:Acquire("SkillList", 0, "PaperdollSkills")
    else
        for i = 0, 57 do
            if not WindowData or not WindowData.SkillDynamicData or not WindowData.SkillDynamicData[i] then
                pcall(RegisterWindowData, WindowData.SkillDynamicData.Type, i)
            end
        end
        pcall(RegisterWindowData, WindowData.SkillList.Type, 0)
    end
end

function PaperdollWindow.SyncSkillsSearchInput(forceRefresh)
    local inputName = "ArtemisSkillsWindowSearchEditInput"
    if not DoesWindowNameExist(inputName) or not TextEditBoxGetText then
        return
    end
    local rawW = TextEditBoxGetText(inputName) or L""
    local curTxt = (Artemis and Artemis.S and Artemis.S(rawW)) or WStringToString(rawW)
    curTxt = tostring(curTxt or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if curTxt ~= (PaperdollWindow.SkillsSearchQuery or "") then
        PaperdollWindow.SkillsSearchQuery = curTxt
        PaperdollWindow.SkillsPage = 1
        PaperdollWindow.RefreshSkillsWindow()
    elseif forceRefresh then
        PaperdollWindow.RefreshSkillsWindow()
    end
end

function PaperdollWindow.ClearSkillsSearch()
    local inputName = "ArtemisSkillsWindowSearchEditInput"
    PaperdollWindow.SkillsSearchQuery = ""
    if DoesWindowNameExist(inputName) and TextEditBoxSetText then
        TextEditBoxSetText(inputName, L"")
        if WindowAssignFocus then
            WindowAssignFocus(inputName, false)
        end
    end
    PaperdollWindow.SkillsPage = 1
    PaperdollWindow.RefreshSkillsWindow()
end

function PaperdollWindow.IsCustomSkillPinned(csvIndex)
    local custom = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.CustomSkills) or {}
    for _, v in ipairs(custom) do
        if v == csvIndex then return true end
    end
    return false
end

function PaperdollWindow.ToggleCustomSkillPin(csvIndex)
    if not csvIndex or not SystemData or not SystemData.Settings or not SystemData.Settings.Interface then return end
    local custom = SystemData.Settings.Interface.CustomSkills or {}
    local newList = {}
    local removed = false
    for _, v in ipairs(custom) do
        if v == csvIndex then
            removed = true
        else
            table.insert(newList, v)
        end
    end
    if not removed then
        table.insert(newList, csvIndex)
    end
    SystemData.Settings.Interface.CustomSkills = newList
    PaperdollWindow.RefreshSkillsWindow()
    if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
        SkillsTracker.Update()
    end
end

function PaperdollWindow.OpenSkillRowContextMenu(entry)
    if not entry or not ContextMenu then return end
    ContextMenu.CleanUp()

    if entry.canUse then
        ContextMenu.CreateLuaContextMenuItemWithString(W("このスキルを使用"), 0, "use_skill", entry, false)
    end

    local nextStateLbl = (entry.state == 0 and "下降 (DN) に変更") or (entry.state == 1 and "ロック (LK) に変更") or "上昇 (UP) に変更"
    ContextMenu.CreateLuaContextMenuItemWithString(W("状態切替: " .. nextStateLbl), 0, "cycle_state", entry, false)

    if SkillsWindow and SkillsWindow.SkillTargetVals and SkillsWindow.SkillTargetVals[entry.csvIndex] then
        local tVal = SkillsWindow.SkillTargetVals[entry.csvIndex] / 10.0
        ContextMenu.CreateLuaContextMenuItemWithString(W(string.format("自動ロック目標値を解除 [現在: %.1f]", tVal)), 0, "clear_autolock", entry, false)
    else
        ContextMenu.CreateLuaContextMenuItemWithString(W("自動ロック目標値を設定 (Auto-Lock)..."), 0, "set_autolock", entry, false)
    end

    local isPinned = PaperdollWindow.IsCustomSkillPinned(entry.csvIndex)
    ContextMenu.CreateLuaContextMenuItemWithString(
        W(isPinned and "★ カスタム (トラッカー) 登録を解除" or "★ カスタム (トラッカー) に登録"),
        0, "toggle_custom", entry, false
    )

    ContextMenu.CreateLuaContextMenuItemWithString(W("スキル詳細・育成ガイドを開く"), 0, "open_info", entry, false)

    ContextMenu.ActivateLuaContextMenu(function(code, param)
        if not param then return end
        if code == "use_skill" then
            if param.canUse and UserActionUseSkill then
                UserActionUseSkill(param.serverId)
            end
        elseif code == "cycle_state" then
            PaperdollWindow.CycleSkillState(param)
        elseif code == "set_autolock" then
            if SkillsWindow and SkillsWindow.ContextMenuCallback then
                SkillsWindow.ContextMenuCallback("SetAutolock", param.csvIndex)
            end
        elseif code == "clear_autolock" then
            if SkillsWindow and SkillsWindow.ContextMenuCallback then
                SkillsWindow.ContextMenuCallback("ClearAutolock", param.csvIndex)
            end
        elseif code == "toggle_custom" then
            PaperdollWindow.ToggleCustomSkillPin(param.csvIndex)
        elseif code == "open_info" then
            if SkillsInfo and SkillsInfo.UpdateGump then
                SkillsInfo.UpdateGump(param.csvIndex)
            end
        end
    end)
end

function PaperdollWindow.OpenSkillsBulkMenu()
    if not ContextMenu then return end
    ContextMenu.CleanUp()
    ContextMenu.CreateLuaContextMenuItemWithString(W("全58スキルを一括ロック (Lock All)"), 0, "lock_all", nil, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("全58スキルを一括下降 (Down All)"), 0, "down_all", nil, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("今回のセッション上昇量 (+0.0) をリセット"), 0, "reset_gains", nil, false)
    ContextMenu.ActivateLuaContextMenu(function(code)
        if code == "lock_all" and SkillsWindow and SkillsWindow.SkillsLockLButtonUp then
            SkillsWindow.SkillsLockLButtonUp()
        elseif code == "down_all" and SkillsWindow and SkillsWindow.SkillsDownLButtonUp then
            SkillsWindow.SkillsDownLButtonUp()
        elseif code == "reset_gains" and SkillsWindow then
            SkillsWindow.SessionGains = {}
            PaperdollWindow.RefreshSkillsWindow()
            if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
                SkillsTracker.Update()
            end
        end
    end)
end

function PaperdollWindow.CycleSkillState(entry)
    if not entry or entry.serverId == nil or not WindowData or not WindowData.SkillDynamicData or not WindowData.SkillDynamicData[entry.serverId] then
        return
    end
    local curState = tonumber(WindowData.SkillDynamicData[entry.serverId].SkillState) or 0
    local nextState = curState + 1
    if nextState > 2 then nextState = 0 end
    WindowData.SkillDynamicData[entry.serverId].SkillState = nextState
    if ReturnWindowData and ReturnWindowData.SkillSystem then
        ReturnWindowData.SkillSystem.SkillId = entry.serverId
        ReturnWindowData.SkillSystem.SkillButtonState = nextState
        BroadcastEvent(SystemData.Events.SKILLS_ACTION_SKILL_STATE_CHANGE)
    end
    PaperdollWindow.RefreshSkillsWindow()
    if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.UpdateSkill then
        SkillsTracker.UpdateSkill(entry.serverId, entry.csvIndex)
    end
end

function PaperdollWindow.ToggleSkillsWindow()
    PaperdollWindow.EnsureSkillsRegistered()
    local win = "ArtemisSkillsWindow"
    if DoesWindowNameExist(win) then
        local curW, curH = WindowGetDimensions(win)
        local _, hdrH = WindowGetDimensions(win .. "ColHdrState")
        if (tonumber(curW) or 0) ~= 620 or (tonumber(curH) or 0) ~= 548 or not DoesWindowNameExist(win .. "SearchEditInput") or not DoesWindowNameExist(win .. "RowValReal1") or not DoesWindowNameExist(win .. "RowLock1Icon") or (tonumber(hdrH) or 0) ~= 18 then
            DestroyWindow(win)
        end
    end
    if DoesWindowNameExist(win) then
        local nextShow = not WindowGetShowing(win)
        WindowSetShowing(win, nextShow)
        if nextShow then
            PaperdollWindow.RefreshSkillsWindow()
        else
            if DoesWindowNameExist(win .. "SearchEditInput") and WindowAssignFocus then
                WindowAssignFocus(win .. "SearchEditInput", false)
            end
        end
    else
        PaperdollWindow.CreateSkillsWindow()
        PaperdollWindow.RefreshSkillsWindow()
    end
    local playerId = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if playerId ~= 0 then
        PaperdollWindow.UpdateHeaderControls(playerId)
    end
end

function PaperdollWindow.CreateSkillsWindow()
    local UI = Artemis.UI
    local win = "ArtemisSkillsWindow"
    if DoesWindowNameExist(win) then return end

    local isPosLocked = Artemis.DataStore and Artemis.DataStore.LoadBoolean("ArtemisSkills_PosLocked", false) or false

    UI.CreateWindow({
        name     = win,
        width    = 620,
        height   = 548,
        point    = "topleft",
        x        = 520,
        y        = 80,
        visible  = true,
        movable  = not isPosLocked,
        savePos  = true,
        onRClick = function() PaperdollWindow.OpenSkillsBulkMenu() end,
    })

    if SnapUtils and SnapUtils.SnappableWindows then
        SnapUtils.SnappableWindows[win] = true
    end

    UI.CreateLabel(win, win .. "Title", {
        text  = "スキル管理 (Skills)",
        x     = 10,
        y     = 7,
        width = 148,
        color = { r = 255, g = 215, b = 90 },
    })

    UI.CreateButton(win, win .. "BtnMode", {
        text      = "基準:リアル",
        x         = 160,
        y         = 5,
        width     = 88,
        height    = 20,
        fontScale = 0.76,
        style     = "default",
        tooltip   = "並び替え・抽出判定に使う基準値の切替\n・基準:リアル: 素のリアル値を基準に判定\n・基準:合計値: 装備補正込みの合計値を基準に判定",
        onClick   = function()
            if SkillsWindow and SkillsWindow.SkillValueTypeToggleLButtonUp then
                SkillsWindow.SkillValueTypeToggleLButtonUp()
            else
                PaperdollWindow.RefreshSkillsWindow()
            end
        end,
    })

    UI.CreateButton(win, win .. "BtnCap", {
        text      = "上限 ON",
        x         = 252,
        y         = 5,
        width     = 68,
        height    = 20,
        fontScale = 0.76,
        style     = "default",
        tooltip   = "スキル上限値 (100.0〜120.0) の表示 ON / OFF を切り替えます",
        onClick   = function()
            if SkillsWindow and SkillsWindow.SkillCapToggleLButtonUp then
                SkillsWindow.SkillCapToggleLButtonUp()
            else
                PaperdollWindow.RefreshSkillsWindow()
            end
        end,
    })

    UI.CreateButton(win, win .. "BtnSort", {
        text      = "数値順",
        x         = 324,
        y         = 5,
        width     = 60,
        height    = 20,
        fontScale = 0.76,
        style     = "default",
        tooltip   = "スキルの並び順を [スキル値が高い順] ⇔ [標準ID順] で切り替えます",
        onClick   = function()
            PaperdollWindow.SkillsSortByVal = not PaperdollWindow.SkillsSortByVal
            PaperdollWindow.RefreshSkillsWindow()
        end,
    })

    UI.CreateButton(win, win .. "BtnTracker", {
        text      = "★トラッカー",
        x         = 388,
        y         = 5,
        width     = 88,
        height    = 20,
        fontScale = 0.76,
        style     = "primary",
        tooltip   = "常時表示用の小型フローティング『スキルトラッカー』を ON / OFF します",
        onClick   = function()
            if SkillsWindow and SkillsWindow.SkillsTrackerToggleLButtonUp then
                SkillsWindow.SkillsTrackerToggleLButtonUp()
            end
        end,
    })

    UI.CreateButton(win, win .. "BtnBulk", {
        text      = "一括操作",
        x         = 480,
        y         = 5,
        width     = 68,
        height    = 20,
        fontScale = 0.76,
        style     = "default",
        tooltip   = "全スキル一括ロック / 一括下降 / セッション上昇量リセットメニューを開きます",
        onClick   = function() PaperdollWindow.OpenSkillsBulkMenu() end,
    })

    UI.CreateIconButton(win, win .. "BtnPosLock", {
        icon      = isPosLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
        x         = 566,
        y         = 5,
        width     = 22,
        height    = 20,
        iconSize  = 16,
        tooltip   = "スキル管理ウィンドウの位置固定 (ピン留め) ON / OFF",
        onClick   = function()
            local cur = Artemis.DataStore and Artemis.DataStore.LoadBoolean("ArtemisSkills_PosLocked", false) or false
            local nextLock = not cur
            if Artemis.DataStore then
                Artemis.DataStore.SaveBoolean("ArtemisSkills_PosLocked", nextLock)
            end
            if UI.Windows[win] then UI.Windows[win].movable = not nextLock end
            WindowSetMovable(win, not nextLock and not (Artemis and Artemis.UILock))
            PaperdollWindow.RefreshSkillsWindow()
        end,
    })

    UI.CreateIconButton(win, win .. "BtnClose", {
        icon      = "ui_icon_sysmon_close",
        x         = 591,
        y         = 5,
        width     = 22,
        height    = 20,
        iconSize  = 16,
        style     = "danger",
        tooltip   = "スキル管理ウィンドウを閉じる",
        onClick   = function()
            WindowSetShowing(win, false)
            local pid = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
            if pid ~= 0 then PaperdollWindow.UpdateHeaderControls(pid) end
        end,
    })

    -- 10 Category Filter Tabs (y = 32..54)
    local tabX = 8
    for idx, cat in ipairs(PaperdollWindow.SKILL_CATEGORIES) do
        local catId = cat.id
        local tabW = (idx == 10) and 71 or ((idx <= 2) and 58 or 56)
        UI.CreateButton(win, win .. "CatTab" .. idx, {
            text      = cat.label,
            x         = tabX,
            y         = 32,
            width     = tabW,
            height    = 20,
            fontScale = 0.74,
            style     = (PaperdollWindow.SkillsCategory == catId) and "primary" or "default",
            onClick   = function()
                PaperdollWindow.SkillsCategory = catId
                PaperdollWindow.SkillsPage = 1
                PaperdollWindow.RefreshSkillsWindow()
            end,
        })
        tabX = tabX + tabW + 3
    end

    -- Live Incremental Search Bar (y = 56..80)
    UI.CreateLabel(win, win .. "SearchLbl", {
        text      = "検索:",
        x         = 10,
        y         = 60,
        width     = 44,
        fontScale = 0.78,
        wordWrap  = false,
        color     = { r = 175, g = 200, b = 230 },
    })
    UI.CreateEditBox(win, win .. "SearchEdit", {
        x        = 52,
        y        = 56,
        width    = 344,
        height   = 24,
        maxChars = 64,
        onEnter  = function() PaperdollWindow.SyncSkillsSearchInput(true) end,
        onEscape = function() PaperdollWindow.ClearSkillsSearch() end,
    })
    if (PaperdollWindow.SkillsSearchQuery or "") ~= "" then
        UI.SetEditBoxText(win .. "SearchEdit", PaperdollWindow.SkillsSearchQuery)
    end
    UI.CreateButton(win, win .. "BtnClearSearch", {
        text      = "クリア",
        x         = 402,
        y         = 56,
        width     = 58,
        height    = 24,
        fontScale = 0.76,
        style     = "default",
        tooltip   = "検索ワードをクリアします (Escキーでも解除)",
        onClick   = function() PaperdollWindow.ClearSkillsSearch() end,
    })
    UI.CreateLabel(win, win .. "SearchHint", {
        text      = "日本語・英語名で即時抽出",
        x         = 468,
        y         = 60,
        width     = 144,
        align     = "right",
        fontScale = 0.72,
        wordWrap  = false,
        color     = { r = 135, g = 160, b = 195 },
    })

    if Artemis.Scheduler and Artemis.Scheduler.Register and not PaperdollWindow._RegisteredSkillsSearchWatcher then
        PaperdollWindow._RegisteredSkillsSearchWatcher = true
        Artemis.Scheduler.Register("PaperdollSkills.SearchPoll", "fast", function()
            if DoesWindowNameExist(win) and WindowGetShowing(win) then
                PaperdollWindow.SyncSkillsSearchInput(false)
            end
        end)
    end

    -- Column Header Bar (y = 84..102)
    UI.CreateCard(win, win .. "ColHeaderBg", {
        x      = 8,
        y      = 84,
        width  = 604,
        height = 18,
    })
    UI.CreateLabel(win, win .. "ColHdrLeft", {
        text      = "発動  ★  スキル名 / ランク称号",
        x         = 12,
        y         = 86,
        width     = 250,
        fontScale = 0.72,
        wordWrap  = false,
        color     = { r = 155, g = 185, b = 220 },
    })
    UI.CreateLabel(win, win .. "ColHdrGain", {
        text      = "今回変化",
        x         = 264,
        y         = 86,
        width     = 56,
        align     = "right",
        fontScale = 0.70,
        wordWrap  = false,
        color     = { r = 155, g = 185, b = 220 },
    })
    UI.CreateLabel(win, win .. "ColHdrVal", {
        text      = "リアル値 / 補正値 / 合計値 / 上限値",
        x         = 324,
        y         = 86,
        width     = 220,
        align     = "right",
        fontScale = 0.68,
        wordWrap  = false,
        color     = { r = 155, g = 185, b = 220 },
    })
    UI.CreateLabel(win, win .. "ColHdrState", {
        text      = "状態/詳細",
        x         = 544,
        y         = 86,
        width     = 62,
        align     = "right",
        fontScale = 0.70,
        wordWrap  = false,
        color     = { r = 155, g = 185, b = 220 },
    })

    -- 14 Skill Rows (y = 104..496, rowH = 28)
    local T = (Artemis.Config and Artemis.Config.Theme) or {}
    for row = 1, PaperdollWindow.SKILLS_PER_PAGE do
        local yPos = 104 + (row - 1) * 28
        local rowIdx = row

        UI.CreateDivider(win, win .. "RowBg" .. row, {
            x      = 8,
            y      = yPos,
            width  = 604,
            height = 26,
            layer  = "default",
            color  = (row % 2 == 1) and (T.RowOddBG or { r = 16, g = 23, b = 36, a = 0.70 }) or (T.RowEvenBG or { r = 12, g = 17, b = 27, a = 0.45 }),
        })

        -- Real Skill Icon Button (Left-click: Use Skill, Drag: Register to Hotbar)
        UI.CreateIconButton(win, win .. "RowUse" .. row, {
            icon        = "",
            x           = 12,
            y           = yPos + 1,
            width       = 24,
            height      = 24,
            iconSize    = 20,
            style       = "primary",
            onMouseDown = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry and entry.canUse and entry.serverId and DragSlotSetActionMouseClickData then
                    DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_SKILL, entry.serverId, entry.iconId or 0)
                end
            end,
            onClick     = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry and entry.canUse and entry.serverId then
                    UserActionUseSkill(entry.serverId)
                elseif entry then
                    PaperdollWindow.OpenSkillRowContextMenu(entry)
                end
            end,
            onRClick    = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry then PaperdollWindow.OpenSkillRowContextMenu(entry) end
            end,
            onHover     = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry and entry.serverId and ItemProperties and ItemProperties.SetActiveItem then
                    ItemProperties.SetActiveItem({
                        windowName = win,
                        itemId     = entry.serverId + 1,
                        itemType   = WindowData.ItemProperties.TYPE_ACTION,
                        actionType = SystemData.UserAction.TYPE_SKILL,
                        detail     = ItemProperties.DETAIL_LONG,
                    })
                end
            end,
            onHoverEnd  = function()
                if ItemProperties and ItemProperties.ClearMouseOverItem then
                    ItemProperties.ClearMouseOverItem()
                end
            end,
        })

        -- Custom / Tracker Pin Star Button [★]
        UI.CreateButton(win, win .. "RowStar" .. row, {
            text      = "★",
            x         = 40,
            y         = yPos + 2,
            width     = 22,
            height    = 22,
            fontScale = 0.72,
            style     = "default",
            tooltip   = "★カスタム（スキルトラッカー）へのピン留め登録 / 解除",
            onClick   = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry and entry.csvIndex then
                    PaperdollWindow.ToggleCustomSkillPin(entry.csvIndex)
                end
            end,
            onRClick  = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry then PaperdollWindow.OpenSkillRowContextMenu(entry) end
            end,
        })

        -- Skill Name + Rank Title Label
        UI.CreateLabel(win, win .. "RowName" .. row, {
            text      = "",
            x         = 66,
            y         = yPos + 4,
            width     = 218,
            height    = 20,
            fontScale = 0.84,
            wordWrap  = false,
            color     = { r = 230, g = 238, b = 250 },
        })

        -- Session Gain Indicator
        UI.CreateLabel(win, win .. "RowGain" .. row, {
            text      = "",
            x         = 284,
            y         = yPos + 4,
            width     = 42,
            height    = 20,
            align     = "right",
            fontScale = 0.78,
            wordWrap  = false,
            color     = { r = 85, g = 240, b = 145 },
        })

        -- Skill Value Readout (4 Fixed Monospace Columns + 3 Fixed Slashes: Real / Bonus / Total / Cap)
        local valCol = { r = 255, g = 225, b = 120 }
        local slashCol = { r = 140, g = 165, b = 200 }
        UI.CreateLabel(win, win .. "RowValReal" .. row, {
            text      = "",
            x         = 365,
            y         = yPos + 4,
            width     = 39,
            height    = 20,
            align     = "right",
            fontScale = 0.78,
            wordWrap  = false,
            color     = valCol,
        })
        UI.CreateLabel(win, win .. "RowSlash1_" .. row, {
            text      = "/",
            x         = 399,
            y         = yPos + 4,
            width     = 16,
            height    = 20,
            align     = "right",
            fontScale = 0.78,
            wordWrap  = false,
            color     = slashCol,
        })
        UI.CreateLabel(win, win .. "RowValBonus" .. row, {
            text      = "",
            x         = 411,
            y         = yPos + 4,
            width     = 39,
            height    = 20,
            align     = "right",
            fontScale = 0.78,
            wordWrap  = false,
            color     = valCol,
        })
        UI.CreateLabel(win, win .. "RowSlash2_" .. row, {
            text      = "/",
            x         = 445,
            y         = yPos + 4,
            width     = 16,
            height    = 20,
            align     = "right",
            fontScale = 0.78,
            wordWrap  = false,
            color     = slashCol,
        })
        UI.CreateLabel(win, win .. "RowValTotal" .. row, {
            text      = "",
            x         = 457,
            y         = yPos + 4,
            width     = 39,
            height    = 20,
            align     = "right",
            fontScale = 0.78,
            wordWrap  = false,
            color     = valCol,
        })
        UI.CreateLabel(win, win .. "RowSlash3_" .. row, {
            text      = "/",
            x         = 491,
            y         = yPos + 4,
            width     = 16,
            height    = 20,
            align     = "right",
            fontScale = 0.78,
            wordWrap  = false,
            color     = slashCol,
        })
        UI.CreateLabel(win, win .. "RowValCap" .. row, {
            text      = "",
            x         = 503,
            y         = yPos + 4,
            width     = 39,
            height    = 20,
            align     = "right",
            fontScale = 0.78,
            wordWrap  = false,
            color     = valCol,
        })

        -- Skill State Icon Button [UP / DN / LK]
        UI.CreateIconButton(win, win .. "RowLock" .. row, {
            icon      = "ui_icon_skill_up",
            x         = 550,
            y         = yPos + 2,
            width     = 32,
            height    = 22,
            iconSize  = 16,
            style     = "success",
            tooltip   = "左クリック: 上昇(UP) ➔ 下降(DN) ➔ ロック(LK) を切替\n右クリック: スキル操作メニュー",
            onClick   = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry then
                    PaperdollWindow.CycleSkillState(entry)
                end
            end,
            onRClick  = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry then
                    PaperdollWindow.OpenSkillRowContextMenu(entry)
                end
            end,
        })

        -- Skill Guide [?] Button (Opens SkillsInfo)
        UI.CreateButton(win, win .. "RowInfo" .. row, {
            text      = "?",
            x         = 585,
            y         = yPos + 2,
            width     = 23,
            height    = 22,
            fontScale = 0.76,
            style     = "default",
            tooltip   = "このスキルの詳細解説・必要ツール・育成ガイドを表示します",
            onClick   = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry and entry.csvIndex and SkillsInfo and SkillsInfo.UpdateGump then
                    SkillsInfo.UpdateGump(entry.csvIndex)
                end
            end,
            onRClick  = function()
                local entry = PaperdollWindow.FilteredSkills[(PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + rowIdx]
                if entry then
                    PaperdollWindow.OpenSkillRowContextMenu(entry)
                end
            end,
        })
    end

    -- Footer Page & Summary Bar (y = 516)
    UI.CreateButton(win, win .. "BtnPrev", {
        text      = "< 前へ",
        x         = 10,
        y         = 516,
        width     = 64,
        height    = 24,
        fontScale = 0.80,
        style     = "default",
        onClick   = function()
            if PaperdollWindow.SkillsPage > 1 then
                PaperdollWindow.SkillsPage = PaperdollWindow.SkillsPage - 1
                PaperdollWindow.RefreshSkillsWindow()
            end
        end,
    })

    UI.CreateLabel(win, win .. "PageInfo", {
        text      = "1 / 1",
        x         = 78,
        y         = 519,
        width     = 464,
        align     = "center",
        fontScale = 0.80,
        wordWrap  = false,
        color     = { r = 195, g = 215, b = 240 },
    })

    UI.CreateButton(win, win .. "BtnNext", {
        text      = "次へ >",
        x         = 546,
        y         = 516,
        width     = 64,
        height    = 24,
        fontScale = 0.80,
        style     = "default",
        onClick   = function()
            local maxPage = math.max(1, math.ceil(#PaperdollWindow.FilteredSkills / PaperdollWindow.SKILLS_PER_PAGE))
            if PaperdollWindow.SkillsPage < maxPage then
                PaperdollWindow.SkillsPage = PaperdollWindow.SkillsPage + 1
                PaperdollWindow.RefreshSkillsWindow()
            end
        end,
    })
end

function PaperdollWindow.RefreshSkillsWindow()
    local win = "ArtemisSkillsWindow"
    if not DoesWindowNameExist(win) or not WindowGetShowing(win) then return end
    local _, curH = WindowGetDimensions(win)
    local _, hdrH = WindowGetDimensions(win .. "ColHdrState")
    if (tonumber(curH) or 0) ~= 548 or not DoesWindowNameExist(win .. "SearchEditInput") or not DoesWindowNameExist(win .. "RowValReal1") or not DoesWindowNameExist(win .. "RowLock1Icon") or (tonumber(hdrH) or 0) ~= 18 then
        DestroyWindow(win)
        PaperdollWindow.CreateSkillsWindow()
    end

    local showReal = (SkillsWindow and SkillsWindow.SkillDataMode == 0)
    local showCap  = (SkillsWindow and SkillsWindow.SkillCapMode == 1)
    local trkOpen  = DoesWindowNameExist("SkillsTrackerWindow") and WindowGetShowing("SkillsTrackerWindow")
    local posLock  = Artemis.DataStore and Artemis.DataStore.LoadBoolean("ArtemisSkills_PosLocked", false) or false

    Artemis.UI.SetButtonStyle(win .. "BtnMode", showReal and "default" or "primary", showReal and "基準:リアル" or "基準:合計値")
    Artemis.UI.SetButtonStyle(win .. "BtnCap", showCap and "primary" or "default", showCap and "上限 ON" or "上限 OFF")
    Artemis.UI.SetButtonStyle(win .. "BtnSort", PaperdollWindow.SkillsSortByVal and "primary" or "default", PaperdollWindow.SkillsSortByVal and "数値順" or "名前順")
    Artemis.UI.SetButtonStyle(win .. "BtnTracker", trkOpen and "success" or "default", trkOpen and "★トラッカー中" or "★トラッカー")

    if DoesWindowNameExist(win .. "ColHdrGain") then
        WindowClearAnchors(win .. "ColHdrGain")
        WindowAddAnchor(win .. "ColHdrGain", "topleft", win, "topleft", 264, 86)
        WindowSetDimensions(win .. "ColHdrGain", math.floor(56 / 0.70 + 0.5), math.floor(20 / 0.70 + 0.5))
        WindowSetScale(win .. "ColHdrGain", 0.70)
    end
    if DoesWindowNameExist(win .. "ColHdrVal") then
        WindowClearAnchors(win .. "ColHdrVal")
        WindowAddAnchor(win .. "ColHdrVal", "topleft", win, "topleft", 324, 86)
        WindowSetDimensions(win .. "ColHdrVal", math.floor(220 / 0.68 + 0.5), math.floor(20 / 0.68 + 0.5))
        WindowSetScale(win .. "ColHdrVal", 0.68)
        Artemis.UI.SetText(win .. "ColHdrVal", showCap and "リアル値 / 補正値 / 合計値 / 上限値" or "リアル値 / 補正値 / 合計値")
    end
    if DoesWindowNameExist(win .. "ColHdrState") then
        WindowClearAnchors(win .. "ColHdrState")
        WindowAddAnchor(win .. "ColHdrState", "topleft", win, "topleft", 544, 86)
        WindowSetDimensions(win .. "ColHdrState", math.floor(62 / 0.70 + 0.5), 18)
        WindowSetScale(win .. "ColHdrState", 0.70)
        Artemis.UI.SetText(win .. "ColHdrState", "状態/詳細")
    end

    Artemis.UI.UpdateIconButton(win .. "BtnPosLock", {
        icon   = posLock and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
        bg     = posLock and { r = 96, g = 68, b = 16, a = 0.92 } or { r = 24, g = 34, b = 48, a = 0.92 },
        border = posLock and { r = 245, g = 196, b = 72, a = 0.96 } or { r = 70, g = 92, b = 120, a = 0.95 },
    })

    for idx, cat in ipairs(PaperdollWindow.SKILL_CATEGORIES) do
        Artemis.UI.SetButtonStyle(
            win .. "CatTab" .. idx,
            (PaperdollWindow.SkillsCategory == cat.id) and "primary" or "default",
            cat.label
        )
    end

    -- Build allowed CSV index filter for active category
    local catSpec = PaperdollWindow.SKILL_CATEGORIES[PaperdollWindow.SkillsCategory] or PaperdollWindow.SKILL_CATEGORIES[1]
    local allowedMap = nil
    if catSpec.skills then
        allowedMap = {}
        for _, cIdx in ipairs(catSpec.skills) do
            allowedMap[cIdx] = true
        end
    elseif catSpec.mode == "custom" then
        allowedMap = {}
        local custom = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.CustomSkills) or {}
        for _, cIdx in ipairs(custom) do
            allowedMap[cIdx] = true
        end
    end

    local qRaw = tostring(PaperdollWindow.SkillsSearchQuery or ""):gsub("^%s+", ""):gsub("%s+$", "")
    local qLower = (qRaw ~= "") and string.lower(qRaw) or ""
    if DoesWindowNameExist(win .. "BtnClearSearch") then
        Artemis.UI.SetButtonStyle(win .. "BtnClearSearch", (qLower ~= "") and "primary" or "default", "クリア")
    end

    local list = {}
    local allQueryMatches = {}
    local totalReal = 0
    local totalMod  = 0
    if WindowData and WindowData.SkillsCSV and WindowData.SkillDynamicData then
        for i = 1, 58 do
            local csv = WindowData.SkillsCSV[i]
            if csv and csv.ServerId ~= nil then
                local sid = csv.ServerId
                local dyn = WindowData.SkillDynamicData[sid]
                if dyn then
                    local realV = (tonumber(dyn.RealSkillValue) or 0) / 10.0
                    local tempV = (tonumber(dyn.TempSkillValue) or 0) / 10.0
                    local capV  = (tonumber(dyn.SkillCap) or 1000) / 10.0
                    local autoT = (SkillsWindow and SkillsWindow.SkillTargetVals and SkillsWindow.SkillTargetVals[i]) and (SkillsWindow.SkillTargetVals[i] / 10.0) or nil
                    totalReal = totalReal + realV
                    totalMod  = totalMod + tempV
                    local dispV = showReal and realV or tempV

                    local catInclude = false
                    if catSpec.mode == "learned" then
                        catInclude = (dispV > 0 or realV > 0)
                    elseif catSpec.mode == "all" then
                        catInclude = true
                    elseif allowedMap then
                        catInclude = (allowedMap[i] == true)
                    end

                    if catInclude or qLower ~= "" then
                        local nameW = (csv.NameTid and GetStringFromTid and GetStringFromTid(csv.NameTid)) or W(csv.SkillName or ("Skill " .. tostring(sid)))
                        local titleW = (SkillsWindow and SkillsWindow.GetSkillTitle and SkillsWindow.GetSkillTitle(tonumber(dyn.RealSkillValue) or 0)) or L""
                        local queryMatch = true
                        if qLower ~= "" then
                            local nameUtf8  = string.lower((Artemis and Artemis.S and Artemis.S(nameW)) or "")
                            local engName   = string.lower(tostring(csv.SkillName or ""))
                            local titleUtf8 = string.lower((Artemis and Artemis.S and Artemis.S(titleW)) or "")
                            queryMatch = (string.find(nameUtf8, qLower, 1, true) ~= nil)
                                or (string.find(engName, qLower, 1, true) ~= nil)
                                or (string.find(titleUtf8, qLower, 1, true) ~= nil)
                        end
                        if queryMatch then
                            local itemEntry = {
                                csvIndex   = i,
                                serverId   = sid,
                                iconId     = tonumber(csv.IconId) or 0,
                                dragIcon   = tonumber(csv.DragIcon) or 0,
                                nameW      = nameW,
                                titleW     = titleW,
                                realVal    = realV,
                                tempVal    = tempV,
                                dispVal    = dispV,
                                capVal     = capV,
                                autoTarget = autoT,
                                gainTenths = (SkillsWindow and SkillsWindow.SessionGains and SkillsWindow.SessionGains[sid]) or 0,
                                state      = tonumber(dyn.SkillState) or 0,
                                canUse     = (tonumber(csv.DragIcon) == 1) and ((UserActionIsSkillAvalible and UserActionIsSkillAvalible(sid)) == true),
                                isPinned   = PaperdollWindow.IsCustomSkillPinned(i),
                            }
                            if catInclude then
                                table.insert(list, itemEntry)
                            end
                            if qLower ~= "" then
                                table.insert(allQueryMatches, itemEntry)
                            end
                        end
                    end
                end
            end
        end
    end

    local usedCrossCatFallback = false
    if qLower ~= "" and #list == 0 and #allQueryMatches > 0 then
        list = allQueryMatches
        usedCrossCatFallback = true
    end
    if DoesWindowNameExist(win .. "SearchHint") then
        if qLower ~= "" then
            Artemis.UI.SetText(
                win .. "SearchHint",
                usedCrossCatFallback and string.format("全種横断一致: %d 件", #list) or string.format("検索一致: %d 件", #list),
                (#list > 0) and { r = 88, g = 210, b = 255 } or { r = 248, g = 113, b = 113 }
            )
        else
            Artemis.UI.SetText(win .. "SearchHint", "日本語・英語名で即時抽出", { r = 135, g = 160, b = 195 })
        end
    end

    if PaperdollWindow.SkillsSortByVal then
        table.sort(list, function(a, b)
            if a.dispVal ~= b.dispVal then
                return a.dispVal > b.dispVal
            end
            return a.csvIndex < b.csvIndex
        end)
    else
        table.sort(list, function(a, b)
            return a.csvIndex < b.csvIndex
        end)
    end

    PaperdollWindow.FilteredSkills = list
    local maxPage = math.max(1, math.ceil(#list / PaperdollWindow.SKILLS_PER_PAGE))
    if PaperdollWindow.SkillsPage > maxPage then
        PaperdollWindow.SkillsPage = maxPage
    end

    for row = 1, PaperdollWindow.SKILLS_PER_PAGE do
        local idx = (PaperdollWindow.SkillsPage - 1) * PaperdollWindow.SKILLS_PER_PAGE + row
        local entry = list[idx]
        if entry then
            WindowSetShowing(win .. "RowBg" .. row, true)
            WindowSetShowing(win .. "RowUse" .. row, true)
            WindowSetShowing(win .. "RowStar" .. row, true)
            WindowSetShowing(win .. "RowName" .. row, true)
            WindowSetShowing(win .. "RowGain" .. row, true)
            WindowSetShowing(win .. "RowValReal" .. row, true)
            WindowSetShowing(win .. "RowSlash1_" .. row, true)
            WindowSetShowing(win .. "RowValBonus" .. row, true)
            WindowSetShowing(win .. "RowSlash2_" .. row, true)
            WindowSetShowing(win .. "RowValTotal" .. row, true)
            WindowSetShowing(win .. "RowSlash3_" .. row, showCap)
            WindowSetShowing(win .. "RowValCap" .. row, showCap)
            WindowSetShowing(win .. "RowLock" .. row, true)
            WindowSetShowing(win .. "RowInfo" .. row, true)

            -- 1. Skill Icon Button (Real UO Icon)
            local rT = (Artemis.Config and Artemis.Config.Theme) or {}
            local useBtn = win .. "RowUse" .. row
            local iconElem = useBtn .. "Icon"
            if DoesWindowNameExist(iconElem) and entry.iconId > 0 and GetIconData then
                local tex, tx, ty = GetIconData(entry.iconId)
                if tex then
                    local iw, ih = 64, 64
                    if UOGetTextureSize then
                        local tw, th = UOGetTextureSize("icon" .. tostring(entry.iconId))
                        if tw and tw > 0 then iw = tw end
                        if th and th > 0 then ih = th end
                    end
                    DynamicImageSetTextureDimensions(iconElem, iw, ih)
                    DynamicImageSetTextureScale(iconElem, 1.0)
                    DynamicImageSetTexture(iconElem, tex, tx or 0, ty or 0)
                    WindowSetDimensions(iconElem, 20, 20)
                    WindowSetTintColor(iconElem, 255, 255, 255)
                    WindowSetAlpha(iconElem, entry.canUse and 1.0 or (rT.IsLightTheme and 0.58 or 0.45))
                    WindowSetShowing(iconElem, true)
                end
            end
            Artemis.UI.ApplyStyle(
                win .. "RowBg" .. row,
                (row % 2 == 1) and (rT.RowOddBG or { r = 16, g = 23, b = 36, a = 0.70 }) or (rT.RowEvenBG or { r = 12, g = 17, b = 27, a = 0.45 })
            )
            if entry.canUse then
                local useBg = rT.IsLightTheme
                    and (rT.GaugeBG or { r = 28, g = 22, b = 26, a = 0.96 })
                    or  (rT.BtnPrimaryBG or { r = 18, g = 42, b = 68, a = 0.94 })
                local useBdr = rT.IsLightTheme
                    and (rT.WindowAccent or rT.BtnPrimaryBorder or { r = 136, g = 44, b = 48, a = 1.0 })
                    or  (rT.BtnPrimaryBorder or { r = 56, g = 189, b = 248, a = 0.96 })
                Artemis.UI.UpdateIconButton(useBtn, {
                    bg     = { r = useBg.r,  g = useBg.g,  b = useBg.b,  a = 0.96 },
                    border = { r = useBdr.r, g = useBdr.g, b = useBdr.b, a = 1.00 },
                })
            else
                local empBg  = rT.SlotEmptyBG     or { r = 16, g = 20, b = 28, a = 0.75 }
                local empBdr = rT.SlotEmptyBorder or { r = 46, g = 56, b = 72, a = 0.70 }
                Artemis.UI.UpdateIconButton(useBtn, {
                    bg     = { r = empBg.r,  g = empBg.g,  b = empBg.b,  a = rT.IsLightTheme and 0.86 or 0.75 },
                    border = { r = empBdr.r, g = empBdr.g, b = empBdr.b, a = rT.IsLightTheme and 0.85 or 0.70 },
                })
            end

            -- 2. Custom Star Pin Button
            if entry.isPinned then
                Artemis.UI.SetButtonStyle(win .. "RowStar" .. row, "warning", "★")
            else
                Artemis.UI.SetButtonStyle(win .. "RowStar" .. row, "default", "☆")
            end

            -- 3. Skill Name + Rank Title
            local fullNameW = entry.nameW
            if entry.titleW and entry.titleW ~= L"" then
                fullNameW = fullNameW .. L" " .. entry.titleW
            end
            LabelSetText(win .. "RowName" .. row, fullNameW)
            local nr, ng, nb = 230, 238, 250
            if entry.realVal >= 100.0 then
                nr, ng, nb = 255, 222, 110
            elseif entry.dispVal >= 70.0 then
                nr, ng, nb = 175, 225, 255
            end
            if rT.IsLightTheme and Artemis.Theme and Artemis.Theme.AdaptRGB then
                nr, ng, nb = Artemis.Theme.AdaptRGB(nr, ng, nb)
            end
            LabelSetTextColor(win .. "RowName" .. row, nr, ng, nb)

            -- 4. Session Gain
            if entry.gainTenths > 0 then
                local gr, gg, gb = 85, 245, 145
                if rT.IsLightTheme and Artemis.Theme and Artemis.Theme.AdaptRGB then
                    gr, gg, gb = Artemis.Theme.AdaptRGB(gr, gg, gb)
                end
                Artemis.UI.SetText(win .. "RowGain" .. row, string.format("+%.1f", entry.gainTenths / 10.0))
                LabelSetTextColor(win .. "RowGain" .. row, gr, gg, gb)
            elseif entry.gainTenths < 0 then
                local gr, gg, gb = 255, 110, 110
                if rT.IsLightTheme and Artemis.Theme and Artemis.Theme.AdaptRGB then
                    gr, gg, gb = Artemis.Theme.AdaptRGB(gr, gg, gb)
                end
                Artemis.UI.SetText(win .. "RowGain" .. row, string.format("%.1f", entry.gainTenths / 10.0))
                LabelSetTextColor(win .. "RowGain" .. row, gr, gg, gb)
            else
                LabelSetText(win .. "RowGain" .. row, L"")
            end

            -- 5. Skill Value (4 Fixed Monospace Columns + 3 Fixed Slashes: リアル値 / 補正値 / 合計値 / 上限値)
            local yVal = 104 + (row - 1) * 28 + 4
            local xShift = showCap and 0 or 46
            local colElems = {
                { name = win .. "RowValReal" .. row,  x = 365 + xShift, w = 50, h = 18 },
                { name = win .. "RowSlash1_" .. row,  x = 399 + xShift, w = 20, h = 18 },
                { name = win .. "RowValBonus" .. row, x = 411 + xShift, w = 50, h = 18 },
                { name = win .. "RowSlash2_" .. row,  x = 445 + xShift, w = 20, h = 18 },
                { name = win .. "RowValTotal" .. row, x = 457 + xShift, w = 50, h = 18 },
                { name = win .. "RowSlash3_" .. row,  x = 491,          w = 20, h = 18 },
                { name = win .. "RowValCap" .. row,   x = 503,          w = 50, h = 18 },
            }
            for _, ce in ipairs(colElems) do
                if DoesWindowNameExist(ce.name) then
                    WindowClearAnchors(ce.name)
                    WindowAddAnchor(ce.name, "topleft", win, "topleft", ce.x, yVal)
                    WindowSetDimensions(ce.name, ce.w, ce.h)
                    WindowSetScale(ce.name, 0.78)
                end
            end

            local bonusV = entry.tempVal - entry.realVal
            local bonusStr
            if math.abs(bonusV) < 0.05 then
                bonusStr = "00.0"
            elseif bonusV > 0 then
                bonusStr = string.format("+%04.1f", bonusV)
            else
                bonusStr = string.format("-%04.1f", math.abs(bonusV))
            end

            Artemis.UI.SetText(win .. "RowValReal" .. row,  string.format("%.1f", entry.realVal))
            Artemis.UI.SetText(win .. "RowValBonus" .. row, bonusStr)
            Artemis.UI.SetText(win .. "RowValTotal" .. row, string.format("%.1f", entry.tempVal))
            Artemis.UI.SetText(win .. "RowValCap" .. row,   string.format("%.1f", entry.capVal))

            local vr, vg, vb = 240, 245, 255
            if entry.realVal >= entry.capVal and entry.capVal > 0 then
                vr, vg, vb = 255, 215, 85
            elseif entry.tempVal > entry.realVal then
                vr, vg, vb = 120, 230, 255
            end
            local sr, sg, sb = 140, 165, 200
            if rT.IsLightTheme and Artemis.Theme and Artemis.Theme.AdaptRGB then
                vr, vg, vb = Artemis.Theme.AdaptRGB(vr, vg, vb)
                local sec = rT.TextSecondary or { r = 124, g = 92, b = 52 }
                sr, sg, sb = sec.r, sec.g, sec.b
            end
            LabelSetTextColor(win .. "RowValReal" .. row,  vr, vg, vb)
            LabelSetTextColor(win .. "RowValBonus" .. row, vr, vg, vb)
            LabelSetTextColor(win .. "RowValTotal" .. row, vr, vg, vb)
            LabelSetTextColor(win .. "RowValCap" .. row,   vr, vg, vb)
            LabelSetTextColor(win .. "RowSlash1_" .. row,  sr, sg, sb)
            LabelSetTextColor(win .. "RowSlash2_" .. row,  sr, sg, sb)
            LabelSetTextColor(win .. "RowSlash3_" .. row,  sr, sg, sb)

            -- 6. UP / DN / LK State Icon Button
            if entry.state == 0 then
                Artemis.UI.UpdateIconButton(win .. "RowLock" .. row, {
                    icon   = "ui_icon_skill_up",
                    bg     = { r = 16, g = 56, b = 38, a = 0.94 },
                    border = { r = 52, g = 195, b = 120, a = 0.96 },
                })
            elseif entry.state == 1 then
                Artemis.UI.UpdateIconButton(win .. "RowLock" .. row, {
                    icon   = "ui_icon_skill_down",
                    bg     = { r = 68, g = 38, b = 14, a = 0.94 },
                    border = { r = 225, g = 140, b = 48, a = 0.96 },
                })
            else
                Artemis.UI.UpdateIconButton(win .. "RowLock" .. row, {
                    icon   = "ui_icon_skill_lock",
                    bg     = { r = 24, g = 32, b = 46, a = 0.94 },
                    border = { r = 72, g = 96, b = 128, a = 0.95 },
                })
            end
        else
            WindowSetShowing(win .. "RowBg" .. row, false)
            WindowSetShowing(win .. "RowUse" .. row, false)
            WindowSetShowing(win .. "RowStar" .. row, false)
            WindowSetShowing(win .. "RowName" .. row, false)
            WindowSetShowing(win .. "RowGain" .. row, false)
            WindowSetShowing(win .. "RowValReal" .. row, false)
            WindowSetShowing(win .. "RowSlash1_" .. row, false)
            WindowSetShowing(win .. "RowValBonus" .. row, false)
            WindowSetShowing(win .. "RowSlash2_" .. row, false)
            WindowSetShowing(win .. "RowValTotal" .. row, false)
            WindowSetShowing(win .. "RowSlash3_" .. row, false)
            WindowSetShowing(win .. "RowValCap" .. row, false)
            WindowSetShowing(win .. "RowLock" .. row, false)
            WindowSetShowing(win .. "RowInfo" .. row, false)
        end
    end

    local remReal = math.max(0.0, 720.0 - totalReal)
    local totalBonus = totalMod - totalReal
    local totalBonusStr = (math.abs(totalBonus) < 0.05) and "0.0" or ((totalBonus > 0) and string.format("+%.1f", totalBonus) or string.format("%.1f", totalBonus))
    Artemis.UI.SetText(
        win .. "PageInfo",
        string.format("Page %d/%d (%d件)  |  リアル: %.1f / 補正: %s / 合計: %.1f / 上限: 720.0 (残 %.1f)",
            PaperdollWindow.SkillsPage, maxPage, #list, totalReal, totalBonusStr, totalMod, remReal)
    )
end

-- (5) [Prof] Character Profile Viewer
function PaperdollWindow.ToggleProfile()
    local dialog = WindowUtils.GetActiveDialog()
    local paperdollId = WindowGetId(dialog)
    if not paperdollId or paperdollId == 0 then
        paperdollId = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    end

    local win = "ArtemisProfileWindow"
    if DoesWindowNameExist(win) and WindowGetShowing(win) then
        WindowSetShowing(win, false)
    else
        PaperdollWindow.CreateProfileWindow()
        WindowSetShowing(win, true)
        if SystemData and SystemData.ActiveObject then
            SystemData.ActiveObject.Id = paperdollId
        end
        if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.REQUEST_OPEN_CHAR_PROFILE then
            BroadcastEvent(SystemData.Events.REQUEST_OPEN_CHAR_PROFILE)
        end
        PaperdollWindow.UpdateCharProfile()
    end

    local playerId = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
    if playerId ~= 0 then
        PaperdollWindow.UpdateHeaderControls(playerId)
    end
end

function PaperdollWindow.CreateProfileWindow()
    local UI = Artemis.UI
    local win = "ArtemisProfileWindow"
    if DoesWindowNameExist(win) then return end

    UI.CreateWindow({
        name    = win,
        width   = 340,
        height  = 240,
        point   = "topleft",
        x       = 696,
        y       = 200,
        visible = true,
        movable = true,
    })

    UI.CreateLabel(win, win .. "Title", {
        text  = "キャラクタープロフィール (Profile)",
        x     = 10,
        y     = 7,
        width = 280,
        color = { r = 255, g = 215, b = 90 },
    })

    UI.CreateButton(win, win .. "BtnClose", {
        text    = "X",
        x       = 310,
        y       = 5,
        width   = 24,
        height  = 20,
        style   = "danger",
        onClick = function()
            WindowSetShowing(win, false)
            local pid = (WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
            if pid ~= 0 then PaperdollWindow.UpdateHeaderControls(pid) end
        end,
    })

    UI.CreateLabel(win, win .. "Age", {
        text  = "",
        x     = 12,
        y     = 36,
        width = 316,
        color = { r = 160, g = 210, b = 255 },
    })

    UI.CreateLabel(win, win .. "Body", {
        text  = "プロフィール情報を取得中...",
        x     = 12,
        y     = 62,
        width = 316,
        height = 165,
        color = { r = 230, g = 238, b = 250 },
    })
end

function PaperdollWindow.UpdateCharProfile()
    local win = "ArtemisProfileWindow"
    if not DoesWindowNameExist(win) then return end
    if WindowData and WindowData.CharProfile then
        if WindowData.CharProfile.Age then
            LabelSetText(win .. "Age", WindowData.CharProfile.Age)
        end
        if WindowData.CharProfile.Info and WindowData.CharProfile.Info ~= L"" then
            LabelSetText(win .. "Body", WindowData.CharProfile.Info)
        else
            LabelSetText(win .. "Body", W("(プロフィール未設定)"))
        end
    end
end

----------------------------------------------------------------
-- 8. Full-Body Avatar Mouse Interaction (Equip / Drag / Use / Tooltip)
----------------------------------------------------------------
function PaperdollWindow.GetMouseSlotId()
    local dialog = WindowUtils.GetActiveDialog()
    local paperdollId = WindowGetId(dialog)
    if not paperdollId or paperdollId == 0 then
        return 0, 0
    end
    local windowName = "PaperdollWindow" .. paperdollId
    local effScale = (WindowGetScale(windowName) or 1.0) * PaperdollWindow.GetAvatarScale()
    local slotId = GetPaperdollObject(paperdollId, effScale) or 0
    return paperdollId, slotId
end

function PaperdollWindow.OnMouseDrag()
    local dialog = WindowUtils.GetActiveDialog()
    if dialog and DoesWindowNameExist(dialog) then
        WindowSetMoving(dialog, true)
    end
end

function PaperdollWindow.OnMouseDragEnd()
    local dialog = WindowUtils.GetActiveDialog()
    if dialog and DoesWindowNameExist(dialog) then
        WindowSetMoving(dialog, false)
    end
end

function PaperdollWindow.OnSetMoving(isMoving)
    local dialog = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog() or nil
    if not dialog or dialog == "" then return end
    if isMoving then
        if Artemis and Artemis.UILock then
            if Artemis._RawWindowSetMoving then
                Artemis._RawWindowSetMoving(dialog, false)
            else
                WindowSetMoving(dialog, false)
            end
            if Artemis.ControlBar and Artemis.ControlBar.RestoreAllWindowPositions then
                Artemis.ControlBar.RestoreAllWindowPositions()
            end
            return
        end
        if Interface and Interface.EnableSnapping and SnapUtils and SnapUtils.AttachToMovingWindow then
            SnapUtils.AttachToMovingWindow(dialog)
        end
    else
        if SnapUtils and SnapUtils.CurWindow == dialog and SnapUtils.EndWindowSnap then
            SnapUtils.EndWindowSnap(dialog)
            SnapUtils.CurWindow = nil
        end
        if Artemis and Artemis.ClampToScreen and Artemis.ControlBar and Artemis.ControlBar.ClampWindowToScreen then
            pcall(Artemis.ControlBar.ClampWindowToScreen, dialog)
        end
        PaperdollWindow.SavePlayerPaperdollPosition(dialog)
        if WindowUtils and WindowUtils.SaveWindowPosition then
            if type(WindowUtils.openWindows) == "table" then
                WindowUtils.openWindows[dialog] = true
            end
            pcall(WindowUtils.SaveWindowPosition, dialog, false, dialog)
        end
        if Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.OnPaperdollMoved then
            pcall(Artemis.OneOnReferee.OnPaperdollMoved, dialog)
        end
    end
end

function PaperdollWindow.OnPaperdollTextureLButtonDown(flags)
    local paperdollId, slotId = PaperdollWindow.GetMouseSlotId()
    if not paperdollId or paperdollId == 0 then return end
    local windowName = "PaperdollWindow" .. paperdollId

    if OneOnReferee and OneOnReferee.PendingTargetSide and OneOnReferee.TryInterceptUIClick then
        if OneOnReferee.TryInterceptUIClick(paperdollId) then
            return
        end
    end

    if WindowData.Cursor and WindowData.Cursor.target == true and slotId ~= 0 then
        local needUnreg = not WindowData.ObjectInfo[slotId]
        if needUnreg then
            RegisterWindowData(WindowData.ObjectInfo.Type, slotId)
        end
        HandleSingleLeftClkTarget(slotId)
        if needUnreg then
            UnregisterWindowData(WindowData.ObjectInfo.Type, slotId)
        end
        return
    end

    if slotId ~= 0 then
        DragSlotSetObjectMouseClickData(slotId, SystemData.DragSource.SOURCETYPE_PAPERDOLL)
    else
        -- Dragging the background area around the avatar moves the Paperdoll window
        if DoesWindowNameExist(windowName) then
            WindowSetMoving(windowName, true)
        end
    end
end

function PaperdollWindow.OnPaperdollTextureLButtonUp()
    local paperdollId, slotId = PaperdollWindow.GetMouseSlotId()
    if not paperdollId or paperdollId == 0 then return end
    local windowName = "PaperdollWindow" .. paperdollId
    if DoesWindowNameExist(windowName) and WindowGetMoving and WindowGetMoving(windowName) then
        WindowSetMoving(windowName, false)
    end

    if SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
        if slotId ~= 0 then
            DragSlotDropObjectToPaperdollEquipment(slotId)
        else
            DragSlotDropObjectToPaperdoll(paperdollId)
        end
    end
end

function PaperdollWindow.OnPaperdollTextureLButtonDblClk()
    local _, slotId = PaperdollWindow.GetMouseSlotId()
    if slotId and slotId ~= 0 then
        UserActionUseItem(slotId, false)
    end
end

function PaperdollWindow.OnPaperdollTextureRButtonDown()
    local _, slotId = PaperdollWindow.GetMouseSlotId()
    if slotId and slotId ~= 0 then
        PaperdollWindow.BlockClosing = true
        RequestContextMenu(slotId)
    else
        PaperdollWindow.OnAvatarScaleBtnRightClick()
    end
end

function PaperdollWindow.OnPaperdollTextureMouseOver()
    local ok, paperdollId = pcall(PaperdollWindow.GetMouseSlotId)
    if ok and type(paperdollId) == "number" and paperdollId ~= 0 then
        PaperdollWindow.ActivePaperdollImage = paperdollId
    end
end

function PaperdollWindow.OnPaperdollTextureMouseEnd()
    PaperdollWindow.ActivePaperdollImage  = 0
    PaperdollWindow.ActivePaperdollObject = 0
    if ItemProperties and ItemProperties.ClearMouseOverItem then
        ItemProperties.ClearMouseOverItem()
    end
end

----------------------------------------------------------------
-- 9. FrameTick (0ms), FastTick (50ms) & SlowTick (500ms) Handlers
----------------------------------------------------------------
function Artemis.PaperdollManager.OnFrameTick()
    if PaperdollWindow.InsurePhase ~= "idle" then
        local now = (Interface and Interface.TimeSinceLogin) or 0
        PaperdollWindow.ProcessInsuranceQueue(now)
    end
end

function Artemis.PaperdollManager.OnFastTick()
    local now = (Interface and Interface.TimeSinceLogin) or 0

    -- Process 1-Click Item Insurance Toggle Queue & Property Confirmation
    if PaperdollWindow.InsurePhase ~= "idle"
        or (PaperdollWindow.InsurePendingPropRefresh and next(PaperdollWindow.InsurePendingPropRefresh) ~= nil)
    then
        PaperdollWindow.ProcessInsuranceQueue(now)
    end

    -- Process Loyalty Rating Gump (999060) for silent Karma/Fame auto-fetch or live snooping
    if PaperdollWindow.SilentLoyaltyFetch or (GumpData and GumpData.Gumps and GumpData.Gumps[PaperdollWindow.LOYALTY_GUMP_ID]) then
        PaperdollWindow.ProcessLoyaltyGump()
    end

    -- Auto-reopen player paperdoll on UI reload if PaperdollOpen was saved as true
    if Artemis.PaperdollManager.CheckInitialReopen then
        local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
        if playerId ~= 0 then
            Artemis.PaperdollManager.CheckInitialReopen = false
            if Artemis.DataStore and Artemis.DataStore.LoadBoolean("PaperdollOpen", false) then
                if not DoesWindowNameExist("PaperdollWindow" .. playerId) then
                    PaperdollWindow.PendingReopen[playerId] = {
                        attempts = 0,
                        reopenAt = now + 0.15,
                    }
                end
            end
        end
    end

    if PaperdollWindow.PendingReopen then
        for id, req in pairs(PaperdollWindow.PendingReopen) do
            if req then
                if PaperdollWindow.OpenPaperdolls[id] and DoesWindowNameExist("PaperdollWindow" .. id) then
                    PaperdollWindow.PendingReopen[id] = nil
                elseif now >= (req.reopenAt or 0) then
                    req.attempts = (req.attempts or 0) + 1
                    if UserActionUseItem then
                        pcall(UserActionUseItem, id, true)
                    end
                    if req.attempts >= 5 then
                        PaperdollWindow.PendingReopen[id] = nil
                    else
                        req.reopenAt = now + 0.50
                    end
                end
            end
        end
    end

    -- Live item tooltip when hovering over equipped items on the full-body avatar
    if PaperdollWindow.ActivePaperdollImage and PaperdollWindow.ActivePaperdollImage ~= 0 then
        local id = PaperdollWindow.ActivePaperdollImage
        local windowName = "PaperdollWindow" .. id
        if not DoesWindowNameExist(windowName) then
            PaperdollWindow.ActivePaperdollImage  = 0
            PaperdollWindow.ActivePaperdollObject = 0
            return
        end
        local effScale = (WindowGetScale(windowName) or 1.0) * PaperdollWindow.GetAvatarScale()
        local slotId = GetPaperdollObject(id, effScale) or 0
        if slotId ~= 0 and PaperdollWindow.ActivePaperdollObject ~= slotId then
            PaperdollWindow.ActivePaperdollObject = slotId
            ItemProperties.SetActiveItem({
                windowName = windowName,
                itemId     = slotId,
                itemType   = WindowData.ItemProperties.TYPE_ITEM,
                detail     = ItemProperties.DETAIL_LONG,
            })
        elseif slotId == 0 and PaperdollWindow.ActivePaperdollObject ~= 0 then
            PaperdollWindow.ActivePaperdollObject = 0
            if ItemProperties and ItemProperties.ClearMouseOverItem then
                ItemProperties.ClearMouseOverItem()
            end
        end
    end
end

PaperdollWindow.DurabilityTickCounter = 0

function Artemis.PaperdollManager.OnSlowTick()
    PaperdollWindow.DurabilityTickCounter = (PaperdollWindow.DurabilityTickCounter or 0) + 1
    if PaperdollWindow.PendingDurabilityRefresh or (PaperdollWindow.DurabilityTickCounter >= 4) then
        PaperdollWindow.DurabilityTickCounter = 0
        for id, isOpen in pairs(PaperdollWindow.OpenPaperdolls) do
            if isOpen then
                local winName = "PaperdollWindow" .. tostring(id)
                if DoesWindowNameExist(winName) and WindowGetShowing(winName) then
                    PaperdollWindow.UpdatePaperdoll(winName, id)
                end
            end
        end
    end
    if DoesWindowNameExist("ArtemisPropWindow") and WindowGetShowing("ArtemisPropWindow") then
        PaperdollWindow.RefreshPropWindow()
    end
    if DoesWindowNameExist("CharacterAbilities") and WindowGetShowing("CharacterAbilities") and CharacterAbilities and CharacterAbilities.Refresh then
        CharacterAbilities.Refresh()
    end
end

function Artemis.PaperdollManager.Initialize()
    PaperdollWindow.RegisterSettingsModule()
    if PaperdollWindow.EnsureSkillsRegistered then
        pcall(PaperdollWindow.EnsureSkillsRegistered)
    end

    -- Ensure 3D (SA) Paperdoll mode is active in UserSettings
    if SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.LegacyPaperdolls == true then
        SystemData.Settings.Interface.LegacyPaperdolls = false
        if UserSettingsChanged then
            pcall(UserSettingsChanged)
        end
    end
    Artemis.PaperdollManager.CheckInitialReopen = true
    if Artemis.Scheduler then
        Artemis.Scheduler.Register("PaperdollManagerFrameTick", "frame", Artemis.PaperdollManager.OnFrameTick)
        Artemis.Scheduler.Register("PaperdollManagerFastTick", "fast", Artemis.PaperdollManager.OnFastTick)
        Artemis.Scheduler.Register("PaperdollManagerSlowTick", "slow", Artemis.PaperdollManager.OnSlowTick)
    end
end

function Artemis.PaperdollManager.Shutdown()
    if Artemis.Scheduler then
        Artemis.Scheduler.Unregister("PaperdollManagerFrameTick")
        Artemis.Scheduler.Unregister("PaperdollManagerFastTick")
        Artemis.Scheduler.Unregister("PaperdollManagerSlowTick")
    end
end
