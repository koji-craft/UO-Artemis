----------------------------------------------------------------
-- UO_Artemis Pure-Lua Chat Font Selection Window
-- File: UO_ChatWindow/Source/ChatFontWindow.lua
--
-- Features:
--   * Modern Flat Dark UI (Core/Primitives.xml) matching PlayerHUD & ChatWindow
--   * 5 Font Sizes (10pt / 11pt / 13pt [Default] / 15pt / 18pt) x 2 Families
--   * Per-row live glyph sample ("あいう ABC 123") + bottom full-line preview
--   * 1-click instant switching & DataStore persistence
--   * UTF-8 -> UTF-16 safe conversion via Artemis.W (Rule 3 compliant)
----------------------------------------------------------------

ChatFontWindow = ChatFontWindow or {}

ChatFontWindow.TID = {
    ChatFont = 1111686,
    Close    = 1052061,
}

local UI_FONT_SCALE = 0.78
local hoveredRowIdx = nil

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

----------------------------------------------------------------
-- Flat Button & Label Styling Helpers (Rule 5)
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

local function GetActiveTabWindowName()
    local wndNum = (ChatWindow and ChatWindow.GetCurrentTabID and ChatWindow.GetCurrentTabID()) or 1
    local activeTab = (ChatWindow and ChatWindow.GetActiveTab and ChatWindow.GetActiveTab(wndNum))
        or (ChatWindow and ChatWindow.Windows and ChatWindow.Windows[wndNum] and ChatWindow.Windows[wndNum].Tabs and ChatWindow.Windows[wndNum].Tabs[1])
        or (ChatWindow and ChatWindow.Windows and ChatWindow.Windows[1] and ChatWindow.Windows[1].Tabs and ChatWindow.Windows[1].Tabs[1])
    return (activeTab and activeTab.tabWindow) or "ArtemisChatTab_1"
end

local function ResolveFontForDisplay(fontName, isLight)
    if ChatWindow and ChatWindow.ResolveEngineFont then
        return ChatWindow.ResolveEngineFont(fontName, isLight == true)
    end
    return fontName or "UO_Chat_UMEGOTHIC_13pt", 14
end

----------------------------------------------------------------
-- Row Visual State Update
----------------------------------------------------------------
local function ApplyRowStyle(idx, isSelected, isHovered)
    local itemWindow = "ChatFontWindowItem" .. tostring(idx)
    if not DoesWindowExist(itemWindow) then return end

    local fontEntry = ChatSettings and ChatSettings.Fonts and ChatSettings.Fonts[idx]
    if not fontEntry then return end

    local T        = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local isLight  = (T.IsLightTheme == true)
    local priBg    = T.BtnPrimaryBG     or { r = 22, g = 40, b = 62 }
    local priBdr   = T.BtnPrimaryBorder or { r = 56, g = 189, b = 248 }
    local hovBg    = T.BtnHoverBG       or { r = 28, g = 38, b = 54 }
    local hovBdr   = T.BtnHoverBorder   or { r = 85, g = 130, b = 185 }
    local rowBg    = T.RowEvenBG        or { r = 16, g = 22, b = 30 }
    local rowBdr   = T.CardBorder       or { r = 42, g = 54, b = 72 }
    local txAccent = T.TextAccent       or { r = 125, g = 225, b = 255 }

    local selChkCol = isLight and (T.TextAccent     or { r = 128, g = 54, b = 0 })  or { r = 255, g = 220, b = 85 }
    local selLblCol = isLight and (T.BtnTextPrimary or { r = 32,  g = 12, b = 0 })  or { r = 255, g = 242, b = 185 }
    local hovLblCol = isLight and (T.TextPrimary    or { r = 36,  g = 16, b = 2 })  or { r = 240, g = 248, b = 255 }
    local nrmLblCol = isLight and (T.TextPrimary    or { r = 52,  g = 28, b = 8 })  or { r = 205, g = 214, b = 228 }
    local nrmSmpCol = isLight and (T.TextSecondary  or { r = 92,  g = 58, b = 22 }) or { r = 172, g = 184, b = 202 }

    if DoesWindowExist(itemWindow .. "Sample") then
        local engFont, lineSpacing = ResolveFontForDisplay(fontEntry.fontName, isLight)
        LabelSetFont(itemWindow .. "Sample", engFont, lineSpacing)
        LabelSetText(itemWindow .. "Sample", W("あいう ABC 123"))
    end

    if isSelected then
        if DoesWindowExist(itemWindow .. "Border") then
            WindowSetTintColor(itemWindow .. "Border", priBdr.r, priBdr.g, priBdr.b)
            WindowSetAlpha(itemWindow .. "Border", 0.98)
        end
        if DoesWindowExist(itemWindow .. "BG") then
            WindowSetTintColor(itemWindow .. "BG", priBg.r, priBg.g, priBg.b)
            WindowSetAlpha(itemWindow .. "BG", 0.95)
        end
        if DoesWindowExist(itemWindow .. "Accent") then
            local accBar = isLight and (T.WindowAccent or { r = 168, g = 98, b = 18 }) or { r = 245, g = 200, b = 75 }
            WindowSetTintColor(itemWindow .. "Accent", accBar.r, accBar.g, accBar.b)
            WindowSetAlpha(itemWindow .. "Accent", 1.0)
            WindowSetShowing(itemWindow .. "Accent", true)
        end
        if DoesWindowExist(itemWindow .. "Check") then
            WindowSetShowing(itemWindow .. "Check", true)
            StyleScaledLabel(itemWindow .. "Check", 20, 22, "✓", selChkCol.r, selChkCol.g, selChkCol.b, 0.85)
        end
        if DoesWindowExist(itemWindow .. "Label") then
            StyleScaledLabel(itemWindow .. "Label", 206, 22, fontEntry.shownName, selLblCol.r, selLblCol.g, selLblCol.b, 0.80)
        end
        if DoesWindowExist(itemWindow .. "Sample") then
            LabelSetTextColor(itemWindow .. "Sample", txAccent.r, txAccent.g, txAccent.b)
        end
    elseif isHovered then
        if DoesWindowExist(itemWindow .. "Border") then
            WindowSetTintColor(itemWindow .. "Border", hovBdr.r, hovBdr.g, hovBdr.b)
            WindowSetAlpha(itemWindow .. "Border", 0.92)
        end
        if DoesWindowExist(itemWindow .. "BG") then
            WindowSetTintColor(itemWindow .. "BG", hovBg.r, hovBg.g, hovBg.b)
            WindowSetAlpha(itemWindow .. "BG", 0.92)
        end
        if DoesWindowExist(itemWindow .. "Accent") then
            WindowSetTintColor(itemWindow .. "Accent", hovBdr.r, hovBdr.g, hovBdr.b)
            WindowSetAlpha(itemWindow .. "Accent", 0.85)
            WindowSetShowing(itemWindow .. "Accent", true)
        end
        if DoesWindowExist(itemWindow .. "Check") then
            WindowSetShowing(itemWindow .. "Check", false)
        end
        if DoesWindowExist(itemWindow .. "Label") then
            StyleScaledLabel(itemWindow .. "Label", 206, 22, fontEntry.shownName, hovLblCol.r, hovLblCol.g, hovLblCol.b, 0.80)
        end
        if DoesWindowExist(itemWindow .. "Sample") then
            LabelSetTextColor(itemWindow .. "Sample", hovLblCol.r, hovLblCol.g, hovLblCol.b)
        end
    else
        if DoesWindowExist(itemWindow .. "Border") then
            WindowSetTintColor(itemWindow .. "Border", rowBdr.r, rowBdr.g, rowBdr.b)
            WindowSetAlpha(itemWindow .. "Border", 0.82)
        end
        if DoesWindowExist(itemWindow .. "BG") then
            WindowSetTintColor(itemWindow .. "BG", rowBg.r, rowBg.g, rowBg.b)
            WindowSetAlpha(itemWindow .. "BG", 0.88)
        end
        if DoesWindowExist(itemWindow .. "Accent") then
            WindowSetShowing(itemWindow .. "Accent", false)
        end
        if DoesWindowExist(itemWindow .. "Check") then
            WindowSetShowing(itemWindow .. "Check", false)
        end
        if DoesWindowExist(itemWindow .. "Label") then
            StyleScaledLabel(itemWindow .. "Label", 206, 22, fontEntry.shownName, nrmLblCol.r, nrmLblCol.g, nrmLblCol.b, 0.80)
        end
        if DoesWindowExist(itemWindow .. "Sample") then
            LabelSetTextColor(itemWindow .. "Sample", nrmSmpCol.r, nrmSmpCol.g, nrmSmpCol.b)
        end
    end
end

----------------------------------------------------------------
-- Build / Refresh Rows & Preview
----------------------------------------------------------------
local function EnsureRowsCreated()
    if not ChatSettings or not ChatSettings.Fonts then return end
    if ChatWindow and ChatWindow.EnsureCustomFontsLoaded then
        ChatWindow.EnsureCustomFontsLoaded()
    end

    local size = #ChatSettings.Fonts
    for idx = 1, size do
        local itemWindow = "ChatFontWindowItem" .. tostring(idx)
        if not DoesWindowExist(itemWindow) then
            CreateWindowFromTemplate(itemWindow, "ArtemisChatFontRowTemplate", "ChatFontWindow")
        end
        WindowSetId(itemWindow, idx)
        WindowSetDimensions(itemWindow, 356, 26)
        WindowClearAnchors(itemWindow)
        if idx == 1 then
            WindowAddAnchor(itemWindow, "topleft", "ChatFontWindow", "topleft", 12, 52)
        else
            WindowAddAnchor(itemWindow, "bottomleft", "ChatFontWindowItem" .. tostring(idx - 1), "topleft", 0, 3)
        end

        local sampleLbl = itemWindow .. "Sample"
        if DoesWindowExist(sampleLbl) then
            local engFont, lineSpacing = ResolveFontForDisplay(ChatSettings.Fonts[idx].fontName)
            WindowSetScale(sampleLbl, 1.0)
            WindowSetDimensions(sampleLbl, 118, 22)
            LabelSetFont(sampleLbl, engFont, lineSpacing)
            LabelSetText(sampleLbl, W("あいう ABC 123"))
            WindowSetAlpha(sampleLbl, 1.0)
            WindowSetFontAlpha(sampleLbl, 1.0)
        end
    end
end

function ChatFontWindow.Refresh()
    if not DoesWindowExist("ChatFontWindow") then return end
    EnsureRowsCreated()

    local T        = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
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
    local inpBg    = T.InputBG          or { r = 8,  g = 12, b = 18 }
    local cardBdr  = T.CardBorder       or { r = 52, g = 68, b = 92 }

    -- Window Frame Chrome
    if DoesWindowExist("ChatFontWindowBorder") then
        WindowSetTintColor("ChatFontWindowBorder", wBdr.r, wBdr.g, wBdr.b)
        WindowSetAlpha("ChatFontWindowBorder", wBdr.a or 0.96)
    end
    if DoesWindowExist("ChatFontWindowBG") then
        WindowSetTintColor("ChatFontWindowBG", wBg.r, wBg.g, wBg.b)
        WindowSetAlpha("ChatFontWindowBG", wBg.a or 0.95)
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe("ChatFontWindowBG", 1.0, wBg.a or 0.95)
        end
    end
    if DoesWindowExist("ChatFontWindowHeaderBG") then
        WindowSetTintColor("ChatFontWindowHeaderBG", hBg.r, hBg.g, hBg.b)
        WindowSetAlpha("ChatFontWindowHeaderBG", hBg.a or 0.98)
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe("ChatFontWindowHeaderBG", 1.0, hBg.a or 0.98)
        end
    end
    if DoesWindowExist("ChatFontWindowAccent") then
        WindowSetTintColor("ChatFontWindowAccent", wAcc.r, wAcc.g, wAcc.b)
        WindowSetAlpha("ChatFontWindowAccent", wAcc.a or 0.95)
    end
    if DoesWindowExist("ChatFontWindowHeaderLine") then
        WindowSetTintColor("ChatFontWindowHeaderLine", hLine.r, hLine.g, hLine.b)
        WindowSetAlpha("ChatFontWindowHeaderLine", hLine.a or 0.92)
    end

    local isLight  = (T.IsLightTheme == true)
    local btnTxt   = isLight and (T.BtnTextNormal  or { r = 38, g = 18, b = 4 }) or { r = 220, g = 232, b = 248 }
    local priTxt   = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 242, g = 248, b = 255 }
    local subTxt   = T.TextSecondary or (isLight and { r = 92, g = 58, b = 22 } or { r = 175, g = 190, b = 210 })
    local closeBg  = T.BtnDangerBG     or { r = 124, g = 28, b = 38 }
    local closeBdr = T.BtnDangerBorder or { r = 248, g = 113, b = 113 }

    StyleScaledLabel("ChatFontWindowTitleLabel", 330, 20, "CHAT FONT  /  フォント・文字サイズ設定", txAccent.r, txAccent.g, txAccent.b, UI_FONT_SCALE)
    StyleFlatButton("ChatFontWindowCloseButton", 22, 18, "×", closeBg.r, closeBg.g, closeBg.b, 0.94, closeBdr.r, closeBdr.g, closeBdr.b, 0.95, 255, 236, 238, UI_FONT_SCALE)
    StyleFlatButton("ChatFontWindowDefaultButton", 140, 24, "標準 (13pt) に戻す", btnBg.r, btnBg.g, btnBg.b, 0.92, btnBdr.r, btnBdr.g, btnBdr.b, 0.92, btnTxt.r, btnTxt.g, btnTxt.b, UI_FONT_SCALE)
    StyleFlatButton("ChatFontWindowAcceptButton", 110, 24, "閉じる", priBg.r, priBg.g, priBg.b, 0.94, priBdr.r, priBdr.g, priBdr.b, 0.95, priTxt.r, priTxt.g, priTxt.b, UI_FONT_SCALE)

    -- Active Font Lookup
    local tabWindowName = GetActiveTabWindowName()
    local curFont = (LogDisplayGetFont and LogDisplayGetFont(tabWindowName)) or "UO_Chat_UMEGOTHIC_13pt"
    local curShownName = curFont

    local size = (ChatSettings and ChatSettings.Fonts and #ChatSettings.Fonts) or 0
    for idx = 1, size do
        local isSel = (ChatSettings.Fonts[idx].fontName == curFont)
        if isSel then
            curShownName = ChatSettings.Fonts[idx].shownName
        end
        ApplyRowStyle(idx, isSel, hoveredRowIdx == idx)
    end

    StyleScaledLabel(
        "ChatFontWindowSubLabel",
        356,
        18,
        "現在: " .. tostring(curShownName) .. "  (クリックで即時切替)",
        subTxt.r, subTxt.g, subTxt.b,
        0.76
    )

    -- Live Preview Box
    local chatBg = T.ChatBG or inpBg
    if DoesWindowExist("ChatFontWindowPreviewBorder") then
        WindowSetTintColor("ChatFontWindowPreviewBorder", cardBdr.r, cardBdr.g, cardBdr.b)
        WindowSetAlpha("ChatFontWindowPreviewBorder", 0.92)
    end
    if DoesWindowExist("ChatFontWindowPreviewBG") then
        WindowSetTintColor("ChatFontWindowPreviewBG", chatBg.r, chatBg.g, chatBg.b)
        WindowSetAlpha("ChatFontWindowPreviewBG", 0.96)
    end
    StyleScaledLabel(
        "ChatFontWindowPreviewTitle",
        340,
        16,
        "PREVIEW / 実寸表示プレビュー (" .. tostring(curShownName) .. ")",
        subTxt.r, subTxt.g, subTxt.b,
        0.72
    )
    if DoesWindowExist("ChatFontWindowPreviewSample") then
        local engFont, lineSpacing = ResolveFontForDisplay(curFont, isLight)
        WindowSetScale("ChatFontWindowPreviewSample", 1.0)
        WindowSetDimensions("ChatFontWindowPreviewSample", 340, 24)
        LabelSetFont("ChatFontWindowPreviewSample", engFont, lineSpacing)
        LabelSetText("ChatFontWindowPreviewSample", W("[12:34:56] [Artemis]: チャット文字サイズの表示サンプル (123 ABC)"))
        LabelSetTextColor("ChatFontWindowPreviewSample", txAccent.r, txAccent.g, txAccent.b)
        WindowSetAlpha("ChatFontWindowPreviewSample", 1.0)
        WindowSetFontAlpha("ChatFontWindowPreviewSample", 1.0)
    end
end

ChatFontWindow.ApplyTheme = ChatFontWindow.Refresh

----------------------------------------------------------------
-- Lifecycle & Event Handlers
----------------------------------------------------------------
function ChatFontWindow.Initialize()
    hoveredRowIdx = nil
    ChatFontWindow.Refresh()
end

function ChatFontWindow.OnShown()
    hoveredRowIdx = nil
    ChatFontWindow.Refresh()
end

function ChatFontWindow.Shutdown()
    hoveredRowIdx = nil
end

function ChatFontWindow.SetFontToSelection()
    local activeName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not activeName then return end
    local fontIndex = WindowGetId(activeName)
    if not fontIndex or not ChatSettings or not ChatSettings.Fonts or not ChatSettings.Fonts[fontIndex] then
        return
    end

    local selectedFont = ChatSettings.Fonts[fontIndex].fontName
    local tabWindowName = GetActiveTabWindowName()
    LogDisplaySetFont(tabWindowName, selectedFont)
    if ChatWindow and ChatWindow.SaveSettings then
        ChatWindow.SaveSettings()
    end
    ChatFontWindow.Refresh()
end

function ChatFontWindow.ResetToDefaultFont()
    local tabWindowName = GetActiveTabWindowName()
    LogDisplaySetFont(tabWindowName, "UO_Chat_UMEGOTHIC_13pt")
    if ChatWindow and ChatWindow.SaveSettings then
        ChatWindow.SaveSettings()
    end
    ChatFontWindow.Refresh()
end

function ChatFontWindow.CloseFontWindow()
    hoveredRowIdx = nil
    if ChatWindow and ChatWindow.HideTooltip then
        ChatWindow.HideTooltip()
    elseif Tooltips and Tooltips.ClearTooltip then
        Tooltips.ClearTooltip()
    end
    if DoesWindowExist("ChatFontWindow") then
        WindowSetShowing("ChatFontWindow", false)
    end
end

function ChatFontWindow.ItemMouseOver()
    local activeName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not activeName then return end
    local fontIndex = WindowGetId(activeName)
    if not fontIndex then return end
    hoveredRowIdx = fontIndex
    ChatFontWindow.Refresh()
    if ChatWindow and ChatWindow.ShowTooltip and ChatSettings and ChatSettings.Fonts and ChatSettings.Fonts[fontIndex] then
        ChatWindow.ShowTooltip(
            activeName,
            ChatSettings.Fonts[fontIndex].shownName,
            "左クリック: このフォント・文字サイズを即時適用します"
        )
    end
end

function ChatFontWindow.ClearMouseOverItem()
    hoveredRowIdx = nil
    if ChatWindow and ChatWindow.HideTooltip then
        ChatWindow.HideTooltip()
    end
    ChatFontWindow.Refresh()
end

function ChatFontWindow.OnCloseBtnMouseOver()
    StyleFlatButton("ChatFontWindowCloseButton", 22, 18, "×", 88, 32, 38, 0.98, 215, 95, 105, 0.98, 255, 235, 235, UI_FONT_SCALE)
    if ChatWindow and ChatWindow.ShowTooltip then
        ChatWindow.ShowTooltip("ChatFontWindowCloseButton", "ウィンドウを閉じる (×)", "左クリック: フォント設定ウィンドウを閉じます")
    end
end

function ChatFontWindow.OnDefaultBtnMouseOver()
    StyleFlatButton("ChatFontWindowDefaultButton", 140, 24, "標準 (13pt) に戻す", 34, 52, 76, 0.96, 95, 165, 235, 0.98, 240, 248, 255, UI_FONT_SCALE)
    if ChatWindow and ChatWindow.ShowTooltip then
        ChatWindow.ShowTooltip("ChatFontWindowDefaultButton", "標準サイズに戻す", "左クリック: ゴシック - 小 (13pt・標準) にリセットします")
    end
end

function ChatFontWindow.OnAcceptBtnMouseOver()
    StyleFlatButton("ChatFontWindowAcceptButton", 110, 24, "閉じる", 38, 62, 92, 0.98, 110, 185, 250, 0.98, 255, 255, 255, UI_FONT_SCALE)
    if ChatWindow and ChatWindow.ShowTooltip then
        ChatWindow.ShowTooltip("ChatFontWindowAcceptButton", "閉じる", "左クリック: フォント設定ウィンドウを閉じます")
    end
end

function ChatFontWindow.OnBtnMouseOverEnd()
    if ChatWindow and ChatWindow.HideTooltip then
        ChatWindow.HideTooltip()
    end
    ChatFontWindow.Refresh()
end
