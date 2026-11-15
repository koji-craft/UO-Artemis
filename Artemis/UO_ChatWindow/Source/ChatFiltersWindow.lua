----------------------------------------------------------------
-- UO_Artemis Pure-Lua Chat Filters Window
-- File: UO_ChatWindow/Source/ChatFiltersWindow.lua
--
-- Features:
--   * Modern Flat Dark UI (Core/Primitives.xml) matching PlayerHUD & ChatFontWindow
--   * 13 Fixed Pooled Channel Rows (Zero <ListBox> virtual scroll overhead, O(1) updates)
--   * Top Target-Tab Selector Bar (switch & edit filters for any Chat/Journal/Custom tab)
--   * Japanese + English + Slash Command display with live Channel Color Swatches
--   * System & GM channels included with clear status badges ([標準ON] / [常時ON])
--   * 1-Click Instant Apply + Bulk Presets (All ON / All OFF / Reset to Default)
--   * UTF-8 -> UTF-16 safe conversion via Artemis.W (Rule 3 compliant)
----------------------------------------------------------------

ChatFiltersWindow = ChatFiltersWindow or {}

-- Keep legacy global table reference so ChatOptionsWindow.lua never hits a nil error
ChatFiltersWindowList = ChatFiltersWindowList or { numVisibleRows = 13 }

ChatFiltersWindow.TID = {
    ChatFilters = 1111674,
    Accept      = 1013076,
}

ChatFiltersWindow.channelListData     = ChatFiltersWindow.channelListData     or {}
ChatFiltersWindow.channelListOrder    = ChatFiltersWindow.channelListOrder    or {}
ChatFiltersWindow.channelFiltersState = ChatFiltersWindow.channelFiltersState or {}

local UI_FONT_SCALE   = 0.78
local hoveredRowIdx   = nil
local targetWndNum    = 1
local targetTabIdx    = 1
local tabDescriptorList = {}

----------------------------------------------------------------
-- Safe UTF-8 -> wstring Helper (Rule 3)
----------------------------------------------------------------
local function W(str)
    if type(str) == "wstring" then
        return str
    end
    if type(str) ~= "string" then
        str = tostring(str or "")
    end
    if Artemis and Artemis.W then
        return Artemis.W(str)
    elseif CustomMod and CustomMod.W then
        return CustomMod.W(str)
    end
    return StringToWString(str)
end

local function S(wstr)
    if type(wstr) == "string" then
        return wstr
    end
    if type(wstr) == "wstring" then
        if Artemis and Artemis.S then
            return Artemis.S(wstr)
        elseif WStringToString then
            return WStringToString(wstr)
        end
    end
    return tostring(wstr or "")
end

----------------------------------------------------------------
-- 13 Channel Definitions (Fixed Pooled Order)
----------------------------------------------------------------
local CHANNEL_CATALOG = nil

local function GetChannelCatalog()
    if CHANNEL_CATALOG then
        return CHANNEL_CATALOG
    end
    local F = (SystemData and SystemData.ChatLogFilters) or {}
    CHANNEL_CATALOG = {
        {
            id       = F.SYSTEM or 1,
            label    = "システム通知 (System)",
            cmd      = "標準ON",
            desc     = "システムメッセージ・スキル上昇・ターゲット通知などを表示します（初期値: ON）",
            alwaysOn = false,
            isSystem = true,
        },
        {
            id       = F.SAY or 2,
            label    = "通常発言 (Say)",
            cmd      = "/s",
            desc     = "周囲のプレイヤーやNPCの通常発言を表示します（コマンド: /s または直接入力）",
            alwaysOn = false,
        },
        {
            id       = F.PARTY or 9,
            label    = "パーティ (Party)",
            cmd      = "/p",
            desc     = "パーティメンバー間の会話と通知を表示します（コマンド: /p）",
            alwaysOn = false,
        },
        {
            id       = F.GUILD or 10,
            label    = "ギルド (Guild)",
            cmd      = "/g",
            desc     = "ギルドメンバー間の会話を表示します（コマンド: /g）",
            alwaysOn = false,
        },
        {
            id       = F.ALLIANCE or 11,
            label    = "同盟 (Alliance)",
            cmd      = "/a",
            desc     = "同盟ギルド間の会話を表示します（コマンド: /a）",
            alwaysOn = false,
        },
        {
            id       = F.CUSTOM or 4,
            label    = "全体チャット (Chat Channel)",
            cmd      = "/c",
            desc     = "General / Help 等のチャットチャンネル発言を表示します（コマンド: /c）",
            alwaysOn = false,
        },
        {
            id       = F.PRIVATE or 3,
            label    = "プライベート受信 (Private)",
            cmd      = "PM",
            desc     = "個別メッセージ（プライベートメッセージ）を表示します",
            alwaysOn = false,
        },
        {
            id       = F.WHISPER or 7,
            label    = "ささやき (Whisper)",
            cmd      = "/w",
            desc     = "隣接距離でのささやき発言を表示します（コマンド: /w）",
            alwaysOn = false,
        },
        {
            id       = F.YELL or 8,
            label    = "叫び (Yell)",
            cmd      = "/y",
            desc     = "広範囲への叫び発言を表示します（コマンド: /y）",
            alwaysOn = false,
        },
        {
            id       = F.EMOTE or 5,
            label    = "感情表現 (Emote)",
            cmd      = "/e",
            desc     = "エモート（感情表現テキスト）を表示します（コマンド: /e）",
            alwaysOn = false,
        },
        {
            id       = F.GESTURE or 6,
            label    = "ジェスチャー (Gesture)",
            cmd      = "動作",
            desc     = "お辞儀・敬礼などの動作エモートを表示します",
            alwaysOn = false,
        },
        {
            id       = F.GLOBAL_CHAT or 14,
            label    = "グローバルチャット (GChat)",
            cmd      = "/x",
            desc     = "グローバルチャット（フレンド間クロスシャード会話）を表示します（コマンド: /x）",
            alwaysOn = false,
        },
        {
            id       = F.GM or 13,
            label    = "GM連絡・サポート (GM)",
            cmd      = "/gm",
            desc     = "GM（ゲームマスター）からの重要連絡を表示します（事故防止のため全タブ常時ON）",
            alwaysOn = true,
        },
    }
    return CHANNEL_CATALOG
end

----------------------------------------------------------------
-- Flat Button & Scaled Label Styling Helpers (Rule 5)
----------------------------------------------------------------
local function StyleFlatButton(btnName, w, h, labelStr, bgR, bgG, bgB, bgA, bdrR, bdrG, bdrB, bdrA, txtR, txtG, txtB, scale)
    if not btnName or not DoesWindowExist(btnName) then return end
    if w and h then
        WindowSetDimensions(btnName, w, h)
    else
        w, h = WindowGetDimensions(btnName)
    end
    if DoesWindowExist(btnName .. "Strike") then
        WindowSetShowing(btnName .. "Strike", false)
    end
    if DoesWindowExist(btnName .. "BG") then
        WindowSetTintColor(btnName .. "BG", bgR or 28, bgG or 34, bgB or 46)
        WindowSetAlpha(btnName .. "BG", bgA or 0.92)
    end
    if DoesWindowExist(btnName .. "BGStripe") then
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe(btnName .. "BG", 0.55, bgA or 0.92)
        else
            WindowSetShowing(btnName .. "BGStripe", false)
        end
    end
    if DoesWindowExist(btnName .. "Border") then
        WindowSetTintColor(btnName .. "Border", bdrR or 68, bdrG or 84, bdrB or 110)
        WindowSetAlpha(btnName .. "Border", bdrA or 0.92)
    end
    local lblName = btnName .. "Label"
    if DoesWindowExist(lblName) then
        local sc = tonumber(scale) or UI_FONT_SCALE
        WindowClearAnchors(lblName)
        WindowAddAnchor(lblName, "center", btnName, "center", 0, 1)
        WindowSetDimensions(
            lblName,
            math.floor(math.max(10, (w or 60) - 4) / sc + 0.5),
            math.floor(math.max(10, (h or 20) - 4) / sc + 0.5)
        )
        WindowSetScale(lblName, sc)
        LabelSetFont(lblName, "UO_DefaultText", WindowUtils.FONT_DEFAULT_TEXT_LINESPACING)
        if labelStr ~= nil then
            LabelSetText(lblName, W(labelStr))
        end
        LabelSetTextColor(lblName, txtR or 230, txtG or 236, txtB or 245)
        WindowSetAlpha(lblName, 1.0)
        WindowSetFontAlpha(lblName, 1.0)
    end
end

local function StyleScaledLabel(lblName, w, h, textStr, r, g, b, scale)
    if not lblName or not DoesWindowExist(lblName) then return end
    local sc = tonumber(scale) or UI_FONT_SCALE
    WindowSetDimensions(
        lblName,
        math.floor((w or 200) / sc + 0.5),
        math.floor((h or 20) / sc + 0.5)
    )
    WindowSetScale(lblName, sc)
    LabelSetFont(lblName, "UO_DefaultText", WindowUtils.FONT_DEFAULT_TEXT_LINESPACING)
    if textStr ~= nil then
        LabelSetText(lblName, W(textStr))
    end
    LabelSetTextColor(lblName, r or 220, g or 228, b or 240)
    WindowSetAlpha(lblName, 1.0)
    WindowSetFontAlpha(lblName, 1.0)
end

----------------------------------------------------------------
-- Target Tab Resolution & Tab Bar Management
----------------------------------------------------------------
local function CollectAllChatTabs()
    tabDescriptorList = {}
    if not ChatWindow or not ChatWindow.Windows then
        return tabDescriptorList
    end
    for wIdx = 1, 2 do
        local wnd = ChatWindow.Windows[wIdx]
        if wnd and wnd.Tabs then
            for tIdx, tab in ipairs(wnd.Tabs) do
                table.insert(tabDescriptorList, {
                    wndNum = wIdx,
                    tabIdx = tIdx,
                    tab    = tab,
                })
            end
        end
    end
    return tabDescriptorList
end

local function GetTargetTab()
    CollectAllChatTabs()
    if ChatWindow and ChatWindow.Windows then
        local wnd = ChatWindow.Windows[targetWndNum]
        if wnd and wnd.Tabs and wnd.Tabs[targetTabIdx] then
            return wnd.Tabs[targetTabIdx], targetWndNum, targetTabIdx
        end
        local actW = ChatWindow.activeWindow or 1
        local wndAct = ChatWindow.Windows[actW] or ChatWindow.Windows[1]
        if wndAct and wndAct.Tabs then
            local actT = wndAct.activeTab or 1
            local tab = wndAct.Tabs[actT] or wndAct.Tabs[1]
            if tab then
                targetWndNum = wndAct.wndNum or actW
                targetTabIdx = actT
                return tab, targetWndNum, targetTabIdx
            end
        end
    end
    return nil, 1, 1
end

local function SyncTargetFromActiveChatWindow()
    if not ChatWindow or not ChatWindow.Windows then return end
    local actW = ChatWindow.activeWindow or 1
    local wnd  = ChatWindow.Windows[actW] or ChatWindow.Windows[1]
    if wnd and wnd.Tabs then
        targetWndNum = wnd.wndNum or actW
        targetTabIdx = math.max(1, math.min(#wnd.Tabs, wnd.activeTab or 1))
    end
end

local function GetChannelColorRGB(tabWindowName, channelId)
    local r, g, b = 215, 215, 1
    if LogDisplayGetFilterColor then
        r, g, b = LogDisplayGetFilterColor(tabWindowName, "Chat", channelId)
    elseif ChatSettings and ChatSettings.ChannelColors and ChatSettings.ChannelColors[channelId] then
        local c = ChatSettings.ChannelColors[channelId]
        r, g, b = c.r or 215, c.g or 215, c.b or 1
    elseif ChatSettings and ChatSettings.Channels and ChatSettings.Channels[channelId] and ChatSettings.Channels[channelId].defaultColor then
        local c = ChatSettings.Channels[channelId].defaultColor
        r, g, b = c.r or 215, c.g or 215, c.b or 1
    end
    return r, g, b
end

----------------------------------------------------------------
-- Build / Refresh Pooled Rows (13 Fixed Rows, Zero Allocation)
----------------------------------------------------------------
local function EnsureRowsCreated()
    local catalog = GetChannelCatalog()
    for idx = 1, #catalog do
        local itemWin = "ChatFiltersWindowItem" .. tostring(idx)
        if not DoesWindowExist(itemWin) then
            CreateWindowFromTemplate(itemWin, "ArtemisChatFilterRowTemplate", "ChatFiltersWindow")
        end
        WindowSetId(itemWin, idx)
        WindowSetDimensions(itemWin, 372, 25)
        WindowClearAnchors(itemWin)
        if idx == 1 then
            WindowAddAnchor(itemWin, "topleft", "ChatFiltersWindow", "topleft", 12, 76)
        else
            WindowAddAnchor(itemWin, "bottomleft", "ChatFiltersWindowItem" .. tostring(idx - 1), "topleft", 0, 3)
        end
    end
end

local function ApplyFilterRowStyle(idx, entry, isEnabled, isHovered, tabWindowName)
    local itemWin = "ChatFiltersWindowItem" .. tostring(idx)
    if not DoesWindowExist(itemWin) or not entry then return end

    local T        = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local isLight  = (T.IsLightTheme == true)
    local hovBg    = isLight and (T.GaugeBG   or { r = 38, g = 26, b = 22 }) or (T.BtnHoverBG     or { r = 28, g = 40, b = 58 })
    local hovBdr   = T.BtnHoverBorder   or { r = 95, g = 165, b = 235 }
    local rowBg    = isLight and { r = 18, g = 13, b = 12 }                  or (T.RowEvenBG      or { r = 14, g = 18, b = 26 })
    local rowBdr   = T.CardBorder       or { r = 38, g = 48, b = 64 }

    -- Always display exact Default UI channel colors (ChatSettings.ChannelColors) without AdaptRGB distortion
    local chR, chG, chB = GetChannelColorRGB(tabWindowName, entry.id)

    -- 1. Color Swatch Pill (always shows the channel's configured chat color)
    if DoesWindowExist(itemWin .. "SwatchBorder") then
        WindowSetTintColor(itemWin .. "SwatchBorder", 15, 20, 28)
        WindowSetAlpha(itemWin .. "SwatchBorder", isEnabled and 0.95 or 0.55)
    end
    if DoesWindowExist(itemWin .. "SwatchBG") then
        WindowSetTintColor(itemWin .. "SwatchBG", chR, chG, chB)
        WindowSetAlpha(itemWin .. "SwatchBG", isEnabled and 1.0 or 0.45)
    end

    -- 2. Checkbox Visuals
    local chkBorder = itemWin .. "CheckBorder"
    local chkBG     = itemWin .. "CheckBG"
    local chkMark   = itemWin .. "CheckMark"
    if isEnabled then
        local cbBdr = entry.alwaysOn and { r = 235, g = 180, b = 65 } or (isLight and { r = 215, g = 165, b = 85 } or { r = 72, g = 195, b = 255 })
        local cbBg  = entry.alwaysOn and { r = 56,  g = 38,  b = 14 } or (isLight and { r = 52,  g = 34,  b = 20 } or { r = 18, g = 52,  b = 82 })
        local cbTxt = entry.alwaysOn and { r = 255, g = 220, b = 95 } or (isLight and { r = 255, g = 230, b = 155 } or { r = 125, g = 235, b = 255 })
        if DoesWindowExist(chkBorder) then
            WindowSetTintColor(chkBorder, cbBdr.r, cbBdr.g, cbBdr.b)
            WindowSetAlpha(chkBorder, 0.98)
        end
        if DoesWindowExist(chkBG) then
            WindowSetTintColor(chkBG, cbBg.r, cbBg.g, cbBg.b)
            WindowSetAlpha(chkBG, 0.95)
        end
        if DoesWindowExist(chkMark) then
            WindowSetShowing(chkMark, true)
            StyleScaledLabel(chkMark, 16, 16, "✓", cbTxt.r, cbTxt.g, cbTxt.b, 0.78)
        end
    else
        local offBdr = isHovered and { r = 88, g = 112, b = 145 } or { r = 64, g = 72, b = 86 }
        local offBg  = { r = 12, g = 14, b = 18 }
        if DoesWindowExist(chkBorder) then
            WindowSetTintColor(chkBorder, offBdr.r, offBdr.g, offBdr.b)
            WindowSetAlpha(chkBorder, 0.85)
        end
        if DoesWindowExist(chkBG) then
            WindowSetTintColor(chkBG, offBg.r, offBg.g, offBg.b)
            WindowSetAlpha(chkBG, 0.90)
        end
        if DoesWindowExist(chkMark) then
            WindowSetShowing(chkMark, false)
        end
    end

    -- 3. Row Card Frame, Left Accent Bar, Label & Command Status Text
    --    Both channel name and status badge use the exact Default UI channel color (chR, chG, chB)
    local statusText
    if entry.alwaysOn then
        statusText = "[" .. entry.cmd .. "]  常時ON"
    elseif isEnabled then
        statusText = "[" .. entry.cmd .. "]   ON"
    else
        statusText = "[" .. entry.cmd .. "]  OFF"
    end

    if isHovered then
        if DoesWindowExist(itemWin .. "Border") then
            WindowSetTintColor(itemWin .. "Border", hovBdr.r, hovBdr.g, hovBdr.b)
            WindowSetAlpha(itemWin .. "Border", 0.96)
        end
        if DoesWindowExist(itemWin .. "BG") then
            WindowSetTintColor(itemWin .. "BG", hovBg.r, hovBg.g, hovBg.b)
            WindowSetAlpha(itemWin .. "BG", 0.95)
        end
        if DoesWindowExist(itemWin .. "Accent") then
            WindowSetTintColor(itemWin .. "Accent", chR, chG, chB)
            WindowSetAlpha(itemWin .. "Accent", 1.0)
            WindowSetShowing(itemWin .. "Accent", true)
        end
        StyleScaledLabel(itemWin .. "Label", 216, 21, entry.label, chR, chG, chB, 0.78)
        StyleScaledLabel(itemWin .. "CmdLabel", 108, 21, statusText, chR, chG, chB, 0.75)
    elseif isEnabled then
        local onBdr = isLight and (T.CardBorder or { r = 155, g = 122, b = 78 }) or { r = 52, g = 74, b = 104 }
        local onBg  = isLight and (T.TooltipBG  or { r = 26,  g = 18,  b = 18 }) or { r = 18, g = 26, b = 38 }
        if DoesWindowExist(itemWin .. "Border") then
            WindowSetTintColor(itemWin .. "Border", onBdr.r, onBdr.g, onBdr.b)
            WindowSetAlpha(itemWin .. "Border", 0.92)
        end
        if DoesWindowExist(itemWin .. "BG") then
            WindowSetTintColor(itemWin .. "BG", onBg.r, onBg.g, onBg.b)
            WindowSetAlpha(itemWin .. "BG", 0.94)
        end
        if DoesWindowExist(itemWin .. "Accent") then
            WindowSetTintColor(itemWin .. "Accent", chR, chG, chB)
            WindowSetAlpha(itemWin .. "Accent", 0.95)
            WindowSetShowing(itemWin .. "Accent", true)
        end
        StyleScaledLabel(itemWin .. "Label", 216, 21, entry.label, chR, chG, chB, 0.78)
        StyleScaledLabel(itemWin .. "CmdLabel", 108, 21, statusText, chR, chG, chB, 0.75)
    else
        local dimR = math.max(70, math.floor(chR * 0.52))
        local dimG = math.max(70, math.floor(chG * 0.52))
        local dimB = math.max(70, math.floor(chB * 0.52))
        if DoesWindowExist(itemWin .. "Border") then
            WindowSetTintColor(itemWin .. "Border", rowBdr.r, rowBdr.g, rowBdr.b)
            WindowSetAlpha(itemWin .. "Border", 0.68)
        end
        if DoesWindowExist(itemWin .. "BG") then
            WindowSetTintColor(itemWin .. "BG", rowBg.r, rowBg.g, rowBg.b)
            WindowSetAlpha(itemWin .. "BG", 0.85)
        end
        if DoesWindowExist(itemWin .. "Accent") then
            WindowSetShowing(itemWin .. "Accent", false)
        end
        StyleScaledLabel(itemWin .. "Label", 216, 21, entry.label, dimR, dimG, dimB, 0.78)
        StyleScaledLabel(itemWin .. "CmdLabel", 108, 21, statusText, dimR, dimG, dimB, 0.75)
    end
end

----------------------------------------------------------------
-- Main Refresh Function
----------------------------------------------------------------
function ChatFiltersWindow.Refresh()
    if not DoesWindowExist("ChatFiltersWindow") then return end
    EnsureRowsCreated()

    local T        = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local isLight  = (T.IsLightTheme == true)
    local wBg      = T.WindowBG         or { r = 12, g = 16, b = 22, a = 0.95 }
    local wBdr     = T.WindowBorder     or { r = 62, g = 76, b = 98, a = 0.96 }
    local hBg      = T.HeaderBG         or { r = 20, g = 26, b = 36, a = 0.98 }
    local hLine    = T.HeaderLine       or { r = 55, g = 70, b = 92, a = 0.92 }
    local wAcc     = T.WindowAccent     or { r = 56, g = 189, b = 248, a = 0.95 }
    local txAccent = T.TextAccent       or { r = 125, g = 215, b = 255 }
    local btnBg    = T.BtnNormalBG      or { r = 24, g = 36, b = 52 }
    local btnBdr   = T.BtnNormalBorder  or { r = 68, g = 105, b = 148 }
    local priBg    = T.BtnPrimaryBG     or { r = 28, g = 44, b = 64 }
    local priBdr   = T.BtnPrimaryBorder or { r = 78, g = 135, b = 195 }
    local closeBg  = T.CloseBtnBG       or { r = 58, g = 24, b = 30 }
    local closeBdr = T.CloseBtnBorder   or { r = 145, g = 62, b = 70 }
    local btnTxt   = isLight and (T.BtnTextNormal  or { r = 38, g = 18, b = 4 }) or { r = 220, g = 232, b = 248 }
    local priTxt   = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 242, g = 248, b = 255 }
    local subTxt   = T.TextSecondary    or (isLight and { r = 92, g = 58, b = 22 } or { r = 175, g = 190, b = 210 })

    -- 1. Window Chrome
    if DoesWindowExist("ChatFiltersWindowBorder") then
        WindowSetTintColor("ChatFiltersWindowBorder", wBdr.r, wBdr.g, wBdr.b)
        WindowSetAlpha("ChatFiltersWindowBorder", wBdr.a or 0.96)
    end
    if DoesWindowExist("ChatFiltersWindowBG") then
        WindowSetTintColor("ChatFiltersWindowBG", wBg.r, wBg.g, wBg.b)
        WindowSetAlpha("ChatFiltersWindowBG", wBg.a or 0.95)
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe("ChatFiltersWindowBG", 1.0, wBg.a or 0.95)
        end
    end
    if DoesWindowExist("ChatFiltersWindowHeaderBG") then
        WindowSetTintColor("ChatFiltersWindowHeaderBG", hBg.r, hBg.g, hBg.b)
        WindowSetAlpha("ChatFiltersWindowHeaderBG", hBg.a or 0.98)
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe("ChatFiltersWindowHeaderBG", 1.0, hBg.a or 0.98)
        end
    end
    if DoesWindowExist("ChatFiltersWindowAccent") then
        WindowSetTintColor("ChatFiltersWindowAccent", wAcc.r, wAcc.g, wAcc.b)
        WindowSetAlpha("ChatFiltersWindowAccent", wAcc.a or 0.95)
    end
    if DoesWindowExist("ChatFiltersWindowHeaderLine") then
        WindowSetTintColor("ChatFiltersWindowHeaderLine", hLine.r, hLine.g, hLine.b)
        WindowSetAlpha("ChatFiltersWindowHeaderLine", hLine.a or 0.92)
    end
    if DoesWindowExist("ChatFiltersWindowFooterLine") then
        WindowSetTintColor("ChatFiltersWindowFooterLine", hLine.r, hLine.g, hLine.b)
        WindowSetAlpha("ChatFiltersWindowFooterLine", hLine.a or 0.85)
    end

    StyleScaledLabel("ChatFiltersWindowTitleLabel", 346, 20, "CHAT FILTERS  /  チャット表示フィルター設定", txAccent.r, txAccent.g, txAccent.b, UI_FONT_SCALE)
    StyleFlatButton("ChatFiltersWindowCloseButton",   22, 18, "×",          closeBg.r, closeBg.g, closeBg.b, 0.94, closeBdr.r, closeBdr.g, closeBdr.b, 0.95, 255, 236, 238, UI_FONT_SCALE)
    StyleFlatButton("ChatFiltersWindowAllOnButton",   78, 24, "すべてON",     btnBg.r,   btnBg.g,   btnBg.b,   0.92, btnBdr.r,   btnBdr.g,   btnBdr.b,   0.92, btnTxt.r, btnTxt.g, btnTxt.b, UI_FONT_SCALE)
    StyleFlatButton("ChatFiltersWindowAllOffButton",  82, 24, "すべてOFF",    btnBg.r,   btnBg.g,   btnBg.b,   0.92, btnBdr.r,   btnBdr.g,   btnBdr.b,   0.92, btnTxt.r, btnTxt.g, btnTxt.b, UI_FONT_SCALE)
    StyleFlatButton("ChatFiltersWindowDefaultButton", 104, 24, "初期値に戻す", btnBg.r,   btnBg.g,   btnBg.b,   0.92, btnBdr.r,   btnBdr.g,   btnBdr.b,   0.92, btnTxt.r, btnTxt.g, btnTxt.b, UI_FONT_SCALE)
    StyleFlatButton("ChatFiltersWindowAcceptButton",  88, 24, "閉じる",       priBg.r,   priBg.g,   priBg.b,   0.94, priBdr.r,   priBdr.g,   priBdr.b,   0.95, priTxt.r, priTxt.g, priTxt.b, UI_FONT_SCALE)

    -- 2. Target Tab Selector Bar
    StyleScaledLabel("ChatFiltersWindowTabTitle", 56, 20, "対象タブ:", subTxt.r, subTxt.g, subTxt.b, 0.76)

    local activeTab = GetTargetTab()
    local totalTabs = math.max(1, #tabDescriptorList)
    local availW    = 316
    local gap       = 4
    local pillW     = math.max(46, math.min(88, math.floor((availW - (totalTabs - 1) * gap) / totalTabs)))

    for i = 1, 6 do
        local btnName = "ChatFiltersWindowTabBtn" .. tostring(i)
        if DoesWindowExist(btnName) then
            local desc = tabDescriptorList[i]
            if desc and desc.tab then
                local isTarget = (desc.wndNum == targetWndNum and desc.tabIdx == targetTabIdx)
                local rawNameW = W(desc.tab.labelName or W("タブ" .. tostring(i)))
                local dispNameW = isTarget and (W("▸ ") .. rawNameW) or rawNameW

                WindowClearAnchors(btnName)
                WindowAddAnchor(btnName, "topleft", "ChatFiltersWindow", "topleft", 68 + (i - 1) * (pillW + gap), 32)

                if isTarget then
                    local actBdr = isLight and (T.WindowAccent or { r = 168, g = 98, b = 18 }) or { r = 88, g = 198, b = 255 }
                    local actTxt = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 255, g = 242, b = 175 }
                    StyleFlatButton(btnName, pillW, 20, dispNameW, priBg.r, priBg.g, priBg.b, 0.96, actBdr.r, actBdr.g, actBdr.b, 0.98, actTxt.r, actTxt.g, actTxt.b, 0.74)
                else
                    StyleFlatButton(btnName, pillW, 20, dispNameW, btnBg.r, btnBg.g, btnBg.b, 0.84, btnBdr.r, btnBdr.g, btnBdr.b, 0.82, btnTxt.r, btnTxt.g, btnTxt.b, 0.74)
                end
                WindowSetShowing(btnName, true)
            else
                WindowSetShowing(btnName, false)
            end
        end
    end

    -- 3. Populate 13 Channel Rows & Count Active Filters
    local catalog       = GetChannelCatalog()
    local tabWindowName = (activeTab and activeTab.tabWindow) or "ArtemisChatTab_1"
    local enabledCount  = 0

    ChatFiltersWindow.channelListData     = {}
    ChatFiltersWindow.channelListOrder    = {}
    ChatFiltersWindow.channelFiltersState = {}

    for idx, entry in ipairs(catalog) do
        local isOn = true
        if entry.alwaysOn then
            isOn = true
        elseif LogDisplayGetFilterState then
            isOn = (LogDisplayGetFilterState(tabWindowName, "Chat", entry.id) == true)
        end
        if isOn then
            enabledCount = enabledCount + 1
        end

        local chR, chG, chB = GetChannelColorRGB(tabWindowName, entry.id)
        ChatFiltersWindow.channelListData[idx] = {
            channelName = W(entry.label),
            color       = { r = chR, g = chG, b = chB },
            logName     = "Chat",
            channelID   = entry.id,
        }
        ChatFiltersWindow.channelListOrder[idx]    = idx
        ChatFiltersWindow.channelFiltersState[idx] = isOn

        ApplyFilterRowStyle(idx, entry, isOn, hoveredRowIdx == idx, tabWindowName)
    end

    local tabTitleW = activeTab and W(activeTab.labelName or W("システム")) or W("システム")
    local subTextW  = W("編集中: [") .. tabTitleW .. W(string.format("] （表示: %d / %d） — クリックで即時ON/OFF", enabledCount, #catalog))
    StyleScaledLabel(
        "ChatFiltersWindowSubLabel",
        372,
        18,
        subTextW,
        subTxt.r,
        subTxt.g,
        subTxt.b,
        0.74
    )
end

ChatFiltersWindow.ApplyTheme          = ChatFiltersWindow.Refresh
ChatFiltersWindow.UpdateChatOptionRow = ChatFiltersWindow.Refresh

----------------------------------------------------------------
-- Window Lifecycle & Event Handlers
----------------------------------------------------------------
function ChatFiltersWindow.Initialize()
    SyncTargetFromActiveChatWindow()
    ChatFiltersWindow.Refresh()
    ChatFiltersWindow.Hide()
end

function ChatFiltersWindow.Hide()
    hoveredRowIdx = nil
    if ChatWindow and ChatWindow.HideTooltip then
        ChatWindow.HideTooltip()
    end
    if DoesWindowExist("ChatFiltersWindow") then
        WindowSetShowing("ChatFiltersWindow", false)
    end
end

function ChatFiltersWindow.OnShown()
    hoveredRowIdx = nil
    SyncTargetFromActiveChatWindow()
    ChatFiltersWindow.Refresh()
end

function ChatFiltersWindow.OnHidden()
    hoveredRowIdx = nil
    if ChatWindow and ChatWindow.HideTooltip then
        ChatWindow.HideTooltip()
    end
end

function ChatFiltersWindow.Shutdown()
end

function ChatFiltersWindow.TabChanged()
    if DoesWindowExist("ChatFiltersWindow") and WindowGetShowing("ChatFiltersWindow") then
        SyncTargetFromActiveChatWindow()
        ChatFiltersWindow.Refresh()
    end
end

function ChatFiltersWindow.SetDefaultFilters()
    if not ChatWindow or not ChatWindow.Windows or not ChatSettings or not ChatSettings.Channels then
        return
    end
    local chatTab = ChatWindow.Windows[1] and ChatWindow.Windows[1].Tabs[1]
    local journalTab = (ChatWindow.Windows[2] and ChatWindow.Windows[2].Tabs[1])
        or (ChatWindow.Windows[1] and ChatWindow.Windows[1].Tabs[2])

    for _, channelData in pairs(ChatSettings.Channels) do
        if channelData and channelData.logName == "Chat" then
            if chatTab then
                LogDisplaySetFilterState(chatTab.tabWindow, channelData.logName, channelData.id, (channelData.isOnAlways or channelData.isOnChat) == true)
            end
            if journalTab then
                LogDisplaySetFilterState(journalTab.tabWindow, channelData.logName, channelData.id, (channelData.isOnAlways or channelData.isOnJournal) == true)
            end
        end
    end
    if ChatWindow.SaveSettings then
        ChatWindow.SaveSettings()
    end
    if DoesWindowExist("ChatFiltersWindow") and WindowGetShowing("ChatFiltersWindow") then
        ChatFiltersWindow.Refresh()
    end
end

function ChatFiltersWindow.SetAllFiltersChanges()
    if ChatWindow and ChatWindow.SaveSettings then
        ChatWindow.SaveSettings()
    end
    ChatFiltersWindow.Hide()
end

----------------------------------------------------------------
-- User Interaction: Tab Switch, Row Toggle, Bulk Presets
----------------------------------------------------------------
function ChatFiltersWindow.OnSelectTargetTab()
    local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not btnName then return end
    local pillIdx = WindowGetId(btnName)
    CollectAllChatTabs()
    local desc = pillIdx and tabDescriptorList[pillIdx]
    if not desc then return end

    targetWndNum = desc.wndNum
    targetTabIdx = desc.tabIdx
    if ChatWindow and ChatWindow.ShowTab then
        ChatWindow.ShowTab(targetWndNum, targetTabIdx)
    end
    ChatFiltersWindow.Refresh()
end

function ChatFiltersWindow.OnToggleChannel()
    local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not winName then return end
    local idx = WindowGetId(winName)
    local catalog = GetChannelCatalog()
    local entry = idx and catalog[idx]
    if not entry then return end

    if entry.alwaysOn then
        return
    end

    local activeTab = GetTargetTab()
    if not activeTab or not activeTab.tabWindow then return end

    local curState = LogDisplayGetFilterState(activeTab.tabWindow, "Chat", entry.id)
    LogDisplaySetFilterState(activeTab.tabWindow, "Chat", entry.id, not curState)
    if ChatWindow and ChatWindow.SaveSettings then
        ChatWindow.SaveSettings()
    end
    ChatFiltersWindow.Refresh()
end

function ChatFiltersWindow.OnEnableAllClicked()
    local activeTab = GetTargetTab()
    if not activeTab or not activeTab.tabWindow then return end
    local catalog = GetChannelCatalog()
    for _, entry in ipairs(catalog) do
        LogDisplaySetFilterState(activeTab.tabWindow, "Chat", entry.id, true)
    end
    if ChatWindow and ChatWindow.SaveSettings then
        ChatWindow.SaveSettings()
    end
    ChatFiltersWindow.Refresh()
end

function ChatFiltersWindow.OnDisableAllClicked()
    local activeTab = GetTargetTab()
    if not activeTab or not activeTab.tabWindow then return end
    local catalog = GetChannelCatalog()
    for _, entry in ipairs(catalog) do
        if entry.alwaysOn then
            LogDisplaySetFilterState(activeTab.tabWindow, "Chat", entry.id, true)
        else
            LogDisplaySetFilterState(activeTab.tabWindow, "Chat", entry.id, false)
        end
    end
    if ChatWindow and ChatWindow.SaveSettings then
        ChatWindow.SaveSettings()
    end
    ChatFiltersWindow.Refresh()
end

function ChatFiltersWindow.OnResetDefaultClicked()
    local activeTab = GetTargetTab()
    if not activeTab or not activeTab.tabWindow then return end
    local isJournal = (activeTab.defaultLog == "Journal") or ((activeTab.tabId or 1) >= 2)
    local catalog = GetChannelCatalog()
    for _, entry in ipairs(catalog) do
        local chData = ChatSettings and ChatSettings.Channels and ChatSettings.Channels[entry.id]
        local defOn  = true
        if entry.alwaysOn or entry.isSystem then
            defOn = true
        elseif chData then
            if isJournal then
                defOn = (chData.isOnAlways or chData.isOnJournal) == true
            else
                defOn = (chData.isOnAlways or chData.isOnChat) == true
            end
        end
        LogDisplaySetFilterState(activeTab.tabWindow, "Chat", entry.id, defOn)
    end
    if ChatWindow and ChatWindow.SaveSettings then
        ChatWindow.SaveSettings()
    end
    ChatFiltersWindow.Refresh()
end

----------------------------------------------------------------
-- Hover & Tooltip Handlers
----------------------------------------------------------------
function ChatFiltersWindow.ItemMouseOver()
    local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not winName then return end
    local idx = WindowGetId(winName)
    local catalog = GetChannelCatalog()
    local entry = idx and catalog[idx]
    if not entry then return end

    local prevIdx = hoveredRowIdx
    hoveredRowIdx = idx

    local activeTab = GetTargetTab()
    local tabWindowName = (activeTab and activeTab.tabWindow) or "ArtemisChatTab_1"
    if prevIdx and prevIdx ~= idx and catalog[prevIdx] then
        local prevOn = (ChatFiltersWindow.channelFiltersState[prevIdx] ~= false)
        ApplyFilterRowStyle(prevIdx, catalog[prevIdx], prevOn, false, tabWindowName)
    end
    local curOn = (ChatFiltersWindow.channelFiltersState[idx] ~= false)
    ApplyFilterRowStyle(idx, entry, curOn, true, tabWindowName)

    if ChatWindow and ChatWindow.ShowTooltip then
        local actionHint = entry.alwaysOn and "このチャンネルは重要連絡のため常時表示されます" or "左クリック: このチャンネルの表示 ON / OFF を即時切替"
        ChatWindow.ShowTooltip(winName, entry.label, entry.desc, actionHint)
    end
end

function ChatFiltersWindow.ClearMouseOverItem()
    local prevIdx = hoveredRowIdx
    hoveredRowIdx = nil
    if ChatWindow and ChatWindow.HideTooltip then
        ChatWindow.HideTooltip()
    end
    if prevIdx then
        local catalog = GetChannelCatalog()
        local entry = catalog[prevIdx]
        if entry then
            local activeTab = GetTargetTab()
            local tabWindowName = (activeTab and activeTab.tabWindow) or "ArtemisChatTab_1"
            local prevOn = (ChatFiltersWindow.channelFiltersState[prevIdx] ~= false)
            ApplyFilterRowStyle(prevIdx, entry, prevOn, false, tabWindowName)
        end
    end
end

function ChatFiltersWindow.OnTabBtnMouseOver()
    local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not btnName then return end
    local pillIdx = WindowGetId(btnName)
    CollectAllChatTabs()
    local desc = pillIdx and tabDescriptorList[pillIdx]
    if not desc or not desc.tab then return end

    local T       = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local isLight = (T.IsLightTheme == true)
    local hovBg   = T.BtnHoverBG     or { r = 36, g = 56, b = 82 }
    local hovBdr  = T.BtnHoverBorder or { r = 95, g = 175, b = 245 }
    local hovTxt  = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 245, g = 250, b = 255 }

    local tabNameW  = W(desc.tab.labelName or W("タブ" .. tostring(pillIdx)))
    local isTarget  = (desc.wndNum == targetWndNum and desc.tabIdx == targetTabIdx)
    local dispNameW = isTarget and (W("▸ ") .. tabNameW) or tabNameW
    StyleFlatButton(btnName, nil, 20, dispNameW, hovBg.r, hovBg.g, hovBg.b, 0.98, hovBdr.r, hovBdr.g, hovBdr.b, 0.98, hovTxt.r, hovTxt.g, hovTxt.b, 0.74)
    if ChatWindow and ChatWindow.ShowTooltip then
        ChatWindow.ShowTooltip(
            btnName,
            W("対象タブ切替: [") .. tabNameW .. W("]"),
            W("左クリック: [") .. tabNameW .. W("] タブのフィルター設定を表示・編集します")
        )
    end
end

function ChatFiltersWindow.OnCloseBtnMouseOver()
    StyleFlatButton("ChatFiltersWindowCloseButton", 22, 18, "×", 88, 32, 38, 0.98, 215, 95, 105, 0.98, 255, 235, 235, UI_FONT_SCALE)
    if ChatWindow and ChatWindow.ShowTooltip then
        ChatWindow.ShowTooltip("ChatFiltersWindowCloseButton", "ウィンドウを閉じる (×)", "左クリック: チャットフィルター設定を閉じます（変更は自動保存済み）")
    end
end

function ChatFiltersWindow.OnAllOnBtnMouseOver()
    local T       = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local isLight = (T.IsLightTheme == true)
    local hovBg   = T.BtnHoverBG     or { r = 34, g = 52, b = 76 }
    local hovBdr  = T.BtnHoverBorder or { r = 95, g = 165, b = 235 }
    local hovTxt  = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 240, g = 248, b = 255 }
    StyleFlatButton("ChatFiltersWindowAllOnButton", 78, 24, "すべてON", hovBg.r, hovBg.g, hovBg.b, 0.96, hovBdr.r, hovBdr.g, hovBdr.b, 0.98, hovTxt.r, hovTxt.g, hovTxt.b, UI_FONT_SCALE)
    if ChatWindow and ChatWindow.ShowTooltip then
        ChatWindow.ShowTooltip("ChatFiltersWindowAllOnButton", "すべてON", "左クリック: 選択中タブの全チャンネルを表示(ON)にします")
    end
end

function ChatFiltersWindow.OnAllOffBtnMouseOver()
    local T       = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local isLight = (T.IsLightTheme == true)
    local hovBg   = T.BtnHoverBG     or { r = 34, g = 52, b = 76 }
    local hovBdr  = T.BtnHoverBorder or { r = 95, g = 165, b = 235 }
    local hovTxt  = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 240, g = 248, b = 255 }
    StyleFlatButton("ChatFiltersWindowAllOffButton", 82, 24, "すべてOFF", hovBg.r, hovBg.g, hovBg.b, 0.96, hovBdr.r, hovBdr.g, hovBdr.b, 0.98, hovTxt.r, hovTxt.g, hovTxt.b, UI_FONT_SCALE)
    if ChatWindow and ChatWindow.ShowTooltip then
        ChatWindow.ShowTooltip("ChatFiltersWindowAllOffButton", "すべてOFF", "左クリック: 常時表示(GM)以外のチャンネルをすべて非表示(OFF)にします")
    end
end

function ChatFiltersWindow.OnDefaultBtnMouseOver()
    local T       = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local isLight = (T.IsLightTheme == true)
    local hovBg   = T.BtnHoverBG     or { r = 34, g = 52, b = 76 }
    local hovBdr  = T.BtnHoverBorder or { r = 95, g = 165, b = 235 }
    local hovTxt  = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 240, g = 248, b = 255 }
    StyleFlatButton("ChatFiltersWindowDefaultButton", 104, 24, "初期値に戻す", hovBg.r, hovBg.g, hovBg.b, 0.96, hovBdr.r, hovBdr.g, hovBdr.b, 0.98, hovTxt.r, hovTxt.g, hovTxt.b, UI_FONT_SCALE)
    if ChatWindow and ChatWindow.ShowTooltip then
        ChatWindow.ShowTooltip("ChatFiltersWindowDefaultButton", "初期値に戻す", "左クリック: 選択中タブのフィルターを標準プリセットにリセットします")
    end
end

function ChatFiltersWindow.OnAcceptBtnMouseOver()
    local T       = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local isLight = (T.IsLightTheme == true)
    local hovBg   = T.BtnHoverBG     or { r = 38, g = 62, b = 92 }
    local hovBdr  = T.BtnHoverBorder or { r = 110, g = 185, b = 250 }
    local hovTxt  = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 255, g = 255, b = 255 }
    StyleFlatButton("ChatFiltersWindowAcceptButton", 88, 24, "閉じる", hovBg.r, hovBg.g, hovBg.b, 0.98, hovBdr.r, hovBdr.g, hovBdr.b, 0.98, hovTxt.r, hovTxt.g, hovTxt.b, UI_FONT_SCALE)
    if ChatWindow and ChatWindow.ShowTooltip then
        ChatWindow.ShowTooltip("ChatFiltersWindowAcceptButton", "閉じる", "左クリック: チャットフィルター設定を閉じます")
    end
end

function ChatFiltersWindow.OnBtnMouseOverEnd()
    if ChatWindow and ChatWindow.HideTooltip then
        ChatWindow.HideTooltip()
    end
    ChatFiltersWindow.Refresh()
end
