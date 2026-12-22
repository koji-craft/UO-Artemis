----------------------------------------------------------------
-- UO_Artemis Pure-Lua Chat & System/Journal Log Window
-- File: UO_ChatWindow/Source/ChatWindow.lua
--
-- Architecture ("Plan A"):
--   1. Replaces buggy C++ <LogDisplay> and <DockableWindow> with a
--      pure-Lua <ScrollWindow> + pooled <Label> renderer.
--   2. Toggling timestamps ([HH:MM:SS]), changing fonts/sizes, or
--      resizing the window re-wraps every line cleanly inside the
--      frame with zero overflow or text misalignment.
--   3. Supports multi-tab switching in 1 window ("システム", "ログ",
--      and custom tabs) PLUS one-click separation ([分離]) into a
--      secondary window and re-merging ([結合]) back into the main
--      window.
--   4. Intuitive bottom-right resize grip ([↘]) matching Artemis
--      Containers & Hotbars.
--   5. Independent frame/background opacity control (0%..95%) and
--      optional auto-hide fade while keeping text 100% crisp.
--   6. Cleanly integrated bottom chat input bar ([▼] [Channel] [EditBox]).
----------------------------------------------------------------

ChatWindow = ChatWindow or {}

----------------------------------------------------------------
-- Saved Variables & Version
----------------------------------------------------------------
ChatWindow.Settings = ChatWindow.Settings or {}
ChatWindow.history = nil
ChatWindow.SelectedTabNumber = 1
ChatWindow.BaseVersion = 2.0
ChatWindow.CurrentVersion = 2.0

----------------------------------------------------------------
-- UTF-8 -> WString Safe Helper (Prevents Japanese Mojibake)
----------------------------------------------------------------
local function W(str)
    if type(str) == "wstring" then
        return str
    end
    if Artemis and type(Artemis.W) == "function" then
        return Artemis.W(tostring(str or ""))
    end
    if CustomMod and type(CustomMod.W) == "function" then
        return CustomMod.W(tostring(str or ""))
    end
    return StringToWString(tostring(str or ""))
end

----------------------------------------------------------------
-- Constants
----------------------------------------------------------------
local WINDOW_MIN_ALPHA         = 0.0
local WINDOW_FULL_ALPHA        = 1.0
local DEFAULT_WINDOW_MAX_ALPHA = 0.72
local MIN_WINDOW_WIDTH         = 300
local MIN_WINDOW_HEIGHT        = 140
local MAX_TABS_PER_WINDOW      = 6
local MAX_TOTAL_TABS           = 6
local MAX_LOG_BUFFER           = 350
local MAX_POOL_LINES           = 100

ChatWindow.FADE_OUT_DELAY   = 2.0
ChatWindow.FADE_IN_DELAY    = 0.5
ChatWindow.SAVE_DELAY       = 5.0
ChatWindow.ALPHA_FADE_TIMER = 2

ChatWindow.dockableWindowData = ChatWindow.dockableWindowData or {}
ChatWindow.windowLocked       = false -- Position Lock (Pins window position on screen)
ChatWindow.sizeLocked         = false -- Size Lock (Locks window dimensions / hides resize grip)
ChatWindow.autohide           = false
ChatWindow.styleMode          = "standard" -- "standard" (Slim Dark Frame) | "glass" (Seamless Glass)
ChatWindow.STYLE_SAVE_KEY     = "ArtemisChatWindow_StyleMode"
ChatWindow.topWindow          = "ChatWindow"
ChatWindow.firstGChatSelect   = true
ChatWindow.activeWindow       = 1

-- [BUG-342] Dedicated virtual filter IDs & high-contrast colors for Skill Gain (sky blue) / Loss (coral red)
ChatWindow.FILTER_SKILL_GAIN  = 201
ChatWindow.FILTER_SKILL_LOSS  = 202
ChatWindow.COLOR_SKILL_GAIN   = { r = 96,  g = 196, b = 255 } -- #60C4FF
ChatWindow.COLOR_SKILL_LOSS   = { r = 255, g = 112, b = 112 } -- #FF7070

-- Fixed Modern Dark Chrome Palette (Unified with Backpack BUG-060 / Map BUG-128 / Status HUD BUG-129)
ChatWindow.DARK_CHROME = {
    BORDER        = { r = 78,  g = 88,  b = 104 }, -- #4E5868
    BG            = { r = 12,  g = 16,  b = 23  }, -- #0C1017
    HEADER_BG     = { r = 12,  g = 15,  b = 22  }, -- #0C0F16
    INPUT_BG      = { r = 9,   g = 13,  b = 20  }, -- #090D14
    DIVIDER       = { r = 45,  g = 56,  b = 74  }, -- #2D384A
    TOOL_BG       = { r = 22,  g = 29,  b = 43  }, -- #161D2B
    TOOL_BORDER   = { r = 60,  g = 74,  b = 98  }, -- #3C4A62
    TAB_ACCENT    = { r = 56,  g = 189, b = 248 }, -- #38BDF8
    TAB_ACT_BG    = { r = 22,  g = 40,  b = 58  }, -- subtle cyan-tinted highlight
    TAB_ACT_TXT   = { r = 241, g = 245, b = 249 }, -- #F1F5F9
    TAB_INACT_TXT = { r = 148, g = 163, b = 184 }, -- #94A3B8
    TS_COLOR      = { r = 126, g = 143, b = 166 }, -- #7E8FA6
    FOCUS_BORDER  = { r = 56,  g = 189, b = 248 }, -- #38BDF8
}

ChatWindow.TID = {
    Chat              = 3000131,
    Journal           = 3000129,
    System            = 1078905,
    TextColors        = 1111678,
    RenameTabDesc     = 1111679,
    Rename            = 1111680,
    Cancel            = 1006045,
    Opacity           = 1111681,
    TabOptions        = 1111682,
    Background        = 1111683,
    AutoHide          = 1111684,
    ShowTimestamp     = 1111685,
    Font              = 1111686,
    NewTab            = 1111687,
    RenameTab         = 1111688,
    RemoveTab         = 1111689,
    SetOpacity        = 1111690,
    ChatFilters       = 1111674,
    UnlockWindow      = 1111696,
    LockWindow        = 1111697,
    ChatButtonTooltip = 1111847,
    ChatButtonOk      = 1006044,
    FadeOutOpacity    = 1112104,
    FadeInOpacity     = 1112105,
}

----------------------------------------------------------------
-- Internal State
----------------------------------------------------------------
local lastChatWindowName  = "ChatWindow"
local menuTargetWndIdx    = 1
local menuTargetTabIdx    = 1
local curChannel          = nil
local prevChannel         = nil
local whisperTarget       = nil
local replyIndex          = 1
local bDirty              = false
local fDirtyDelay         = 0.0
local isResizingWndIdx    = nil

local c_TELL_TARGET_COMMAND = L"/tell"
local c_REPLY_COMMAND       = L"/reply"

-- Ring buffer of entries synced from C++ "Chat" TextLog
ChatWindow.LogEntries      = {}
ChatWindow.LastTextLogCount = 0
ChatWindow.FirstEntrySig    = nil
ChatWindow.LastEntrySig     = nil

-- Lookup from logical tabWindow name -> tab table
ChatWindow.TabByLogDisplay = {}

-- Windows table: ChatWindow.Windows[wndIdx]
ChatWindow.Windows = ChatWindow.Windows or {}

----------------------------------------------------------------
-- DataStore Persistence Helpers (ASCII keys)
----------------------------------------------------------------
local function SaveBool(key, val)
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
        Artemis.DataStore.SaveBoolean(key, val == true)
    elseif Interface and Interface.SaveBoolean then
        Interface.SaveBoolean(key, val == true)
    end
end

local function LoadBool(key, defVal)
    if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
        local v = Artemis.DataStore.LoadBoolean(key, defVal)
        if v ~= nil then return v end
    elseif Interface and Interface.LoadBoolean then
        local v = Interface.LoadBoolean(key, defVal)
        if v ~= nil then return v end
    end
    return defVal
end

local function SaveNum(key, val)
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
        Artemis.DataStore.SaveNumber(key, tonumber(val) or 0)
    elseif Interface and Interface.SaveNumber then
        Interface.SaveNumber(key, tonumber(val) or 0)
    end
end

local function LoadNum(key, defVal)
    if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
        local v = Artemis.DataStore.LoadNumber(key, defVal)
        if v ~= nil then return tonumber(v) or defVal end
    elseif Interface and Interface.LoadNumber then
        local v = Interface.LoadNumber(key, defVal)
        if v ~= nil then return tonumber(v) or defVal end
    end
    return defVal
end

local function SaveStr(key, val)
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
        Artemis.DataStore.SaveString(key, tostring(val or ""))
    elseif Interface and Interface.SaveString then
        Interface.SaveString(key, tostring(val or ""))
    end
end

local function LoadStr(key, defVal)
    if Artemis and Artemis.DataStore and Artemis.DataStore.LoadString then
        local v = Artemis.DataStore.LoadString(key, defVal)
        if v ~= nil and v ~= "" then return v end
    elseif Interface and Interface.LoadString then
        local v = Interface.LoadString(key, defVal)
        if v ~= nil and v ~= "" then return v end
    end
    return defVal
end

local function SaveWStr(key, val)
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveWString then
        Artemis.DataStore.SaveWString(key, W(val))
    elseif Interface and Interface.SaveWString then
        Interface.SaveWString(key, W(val))
    end
end

local function LoadWStr(key, defVal)
    if Artemis and Artemis.DataStore and Artemis.DataStore.LoadWString then
        local v = Artemis.DataStore.LoadWString(key, defVal)
        if v ~= nil and v ~= L"" then return v end
    elseif Interface and Interface.LoadWString then
        local v = Interface.LoadWString(key, defVal)
        if v ~= nil and v ~= L"" then return v end
    end
    return defVal
end

local function SaveCol(key, col)
    if type(col) ~= "table" then return end
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveColor then
        Artemis.DataStore.SaveColor(key, { r = col.r or 255, g = col.g or 255, b = col.b or 255, a = 255 })
    elseif Interface and Interface.SaveColor then
        Interface.SaveColor(key, { r = col.r or 255, g = col.g or 255, b = col.b or 255, a = 255 })
    end
end

local function LoadCol(key, defCol)
    if Artemis and Artemis.DataStore and Artemis.DataStore.LoadColor then
        local c = Artemis.DataStore.LoadColor(key, nil)
        if type(c) == "table" and c.r ~= nil and c.g ~= nil and c.b ~= nil then
            return { r = tonumber(c.r) or 255, g = tonumber(c.g) or 255, b = tonumber(c.b) or 255 }
        end
    elseif Interface and Interface.LoadColor then
        local c = Interface.LoadColor(key, nil)
        if type(c) == "table" and c.r ~= nil and c.g ~= nil and c.b ~= nil then
            return { r = tonumber(c.r) or 255, g = tonumber(c.g) or 255, b = tonumber(c.b) or 255 }
        end
    end
    return defCol
end

----------------------------------------------------------------
-- UI Helper Functions (Flat Button Styling & Sizing)
----------------------------------------------------------------
local MENU_FONT_SCALE = 0.78

local function StyleFlatButton(btnName, w, h, labelWStr, bgR, bgG, bgB, bgAlpha, bdrR, bdrG, bdrB, bdrAlpha, txtR, txtG, txtB, fontScale)
    if not btnName or not DoesWindowExist(btnName) then return end
    if w and h then
        local curW, curH = WindowGetDimensions(btnName)
        if not curW or not curH or math.abs(curW - w) >= 1 or math.abs(curH - h) >= 1 then
            WindowSetDimensions(btnName, w, h)
        end
    else
        w, h = WindowGetDimensions(btnName)
    end
    if DoesWindowExist(btnName .. "Strike") then
        WindowSetShowing(btnName .. "Strike", false)
    end
    if DoesWindowExist(btnName .. "BG") then
        WindowSetTintColor(btnName .. "BG", bgR or 28, bgG or 34, bgB or 46)
        WindowSetAlpha(btnName .. "BG", bgAlpha or 0.90)
    end
    if DoesWindowExist(btnName .. "BGStripe") then
        WindowSetShowing(btnName .. "BGStripe", false)
    end
    if DoesWindowExist(btnName .. "Border") then
        WindowSetTintColor(btnName .. "Border", bdrR or 68, bdrG or 82, bdrB or 106)
        WindowSetAlpha(btnName .. "Border", bdrAlpha or 0.90)
    end
    if DoesWindowExist(btnName .. "Icon") then
        WindowSetShowing(btnName .. "Icon", false)
    end
    local lblName = btnName .. "Label"
    if DoesWindowExist(lblName) then
        WindowSetShowing(lblName, true)
        local sc = tonumber(fontScale) or MENU_FONT_SCALE
        WindowClearAnchors(lblName)
        WindowAddAnchor(lblName, "center", btnName, "center", 0, 1)
        WindowSetDimensions(
            lblName,
            math.floor(math.max(10, (w or 36) - 2) / sc + 0.5),
            math.floor(math.max(10, (h or 20) - 2) / sc + 0.5)
        )
        WindowSetScale(lblName, sc)
        LabelSetFont(lblName, "UO_DefaultText", WindowUtils.FONT_DEFAULT_TEXT_LINESPACING)
        if labelWStr ~= nil then
            LabelSetText(lblName, W(labelWStr))
        end
        LabelSetTextColor(lblName, txtR or 220, txtG or 228, txtB or 240)
        WindowSetAlpha(lblName, 1.0)
        WindowSetFontAlpha(lblName, 1.0)
    end
end

local function StyleHeaderIconButton(btnName, w, h, iconTex, bgR, bgG, bgB, bgAlpha, bdrR, bdrG, bdrB, bdrAlpha, icR, icG, icB, icAlpha, iconSz)
    if not btnName or not DoesWindowExist(btnName) then return end
    w = w or 18
    h = h or 18
    iconSz = iconSz or 14
    WindowSetDimensions(btnName, w, h)
    if DoesWindowExist(btnName .. "BG") then
        WindowSetTintColor(btnName .. "BG", bgR or 22, bgG or 29, bgB or 43)
        WindowSetAlpha(btnName .. "BG", bgAlpha or 0.90)
    end
    if DoesWindowExist(btnName .. "BGStripe") then
        WindowSetShowing(btnName .. "BGStripe", false)
    end
    if DoesWindowExist(btnName .. "Border") then
        WindowSetTintColor(btnName .. "Border", bdrR or 60, bdrG or 74, bdrB or 98)
        WindowSetAlpha(btnName .. "Border", bdrAlpha or 0.92)
    end
    if DoesWindowExist(btnName .. "Label") then
        LabelSetText(btnName .. "Label", L"")
        WindowSetShowing(btnName .. "Label", false)
    end
    local iconElem = btnName .. "Icon"
    if DoesWindowExist(iconElem) then
        DynamicImageSetTexture(iconElem, iconTex, 0, 0)
        DynamicImageSetTextureScale(iconElem, iconSz / 64.0)
        WindowSetDimensions(iconElem, iconSz, iconSz)
        WindowSetTintColor(iconElem, icR or 255, icG or 255, icB or 255)
        WindowSetAlpha(iconElem, icAlpha or 1.0)
        WindowSetShowing(iconElem, true)
    end
end

local function IsTextInputWindowActive()
    if not DoesWindowExist("ChatWindowContainerTextInput") then
        return false
    end
    return WindowHasFocus("ChatWindowContainerTextInput") == true
end

local function IsMouseInsideWindow(wndName)
    if not wndName or not DoesWindowExist(wndName) or not WindowGetShowing(wndName) then
        return false
    end
    local mp = SystemData and SystemData.MousePosition
    if not mp or type(mp.x) ~= "number" or type(mp.y) ~= "number" then
        return false
    end
    local sx, sy = WindowGetScreenPosition(wndName)
    local w, h = WindowGetDimensions(wndName)
    if type(sx) ~= "number" or type(sy) ~= "number" or type(w) ~= "number" or type(h) ~= "number" then
        return false
    end
    local sc = (WindowGetScale and tonumber(WindowGetScale(wndName))) or 1.0
    if sc <= 0 then sc = 1.0 end
    return (mp.x >= sx and mp.x <= sx + w * sc and mp.y >= sy and mp.y <= sy + h * sc)
end

function ChatWindow.GetStyleMode()
    if ChatWindow.styleMode == "glass" or ChatWindow.styleMode == "standard" then
        return ChatWindow.styleMode
    end
    return "standard"
end

function ChatWindow.IsGlassMode()
    return ChatWindow.GetStyleMode() == "glass"
end

function ChatWindow.IsChromeVisible(wndNum)
    if not ChatWindow.IsGlassMode() then
        return true
    end
    local idx = wndNum or 1
    local wnd = ChatWindow.Windows[idx]
    if not wnd then return true end
    if wnd.isMouseOver == true then return true end
    if idx == 1 and IsTextInputWindowActive() then return true end
    if idx == 1 and DoesWindowExist("ChatChannelSelectionWindow") and WindowGetShowing("ChatChannelSelectionWindow") then
        return true
    end
    if isResizingWndIdx == idx or ChatWindow._TabDrag ~= nil then return true end
    return false
end

function ChatWindow.SetStyleMode(mode)
    mode = (mode == "glass") and "glass" or "standard"
    ChatWindow.styleMode = mode
    SaveStr(ChatWindow.STYLE_SAVE_KEY, mode)
    ChatWindow.RefreshInputBarStyle()
    ChatWindow.RefreshAllWindows(false)
    if ArtemisChatCopy and ArtemisChatCopy.StyleHeaderCopyButtons then
        pcall(ArtemisChatCopy.StyleHeaderCopyButtons)
    end
end

local function IsSlashCommandInChannel(slashCommand, channel)
    return (slashCommand ~= nil and
            channel ~= nil and
            channel.slashCmds ~= nil and
            channel.slashCmds[slashCommand] == 1)
end

local function FindWindowIndexFromChild(childName)
    local wndName = childName
    while wndName ~= nil and wndName ~= "" and wndName ~= "NONE" and wndName ~= "Root" and DoesWindowExist(wndName) do
        for idxW, wnd in pairs(ChatWindow.Windows) do
            if wnd and wnd.wndName == wndName then
                return idxW
            end
        end
        wndName = WindowGetParent(wndName)
    end
    return nil
end

local function GetMouseOverChatWindowIndex()
    if SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name then
        local idx = FindWindowIndexFromChild(SystemData.MouseOverWindow.name)
        if idx then return idx end
    end
    if SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name then
        local idx = FindWindowIndexFromChild(SystemData.ActiveWindow.name)
        if idx then return idx end
    end
    return ChatWindow.activeWindow or 1
end

local function GetMouseOverChatWindow()
    local idx = GetMouseOverChatWindowIndex()
    return ChatWindow.Windows[idx] or ChatWindow.Windows[1]
end

local function CanRemoveTab(wndNum, tabIdx)
    local wnd = ChatWindow.Windows[wndNum]
    if not wnd or not wnd.Tabs or not wnd.Tabs[tabIdx] then
        return false
    end
    local tab = wnd.Tabs[tabIdx]
    -- Protect the 2 core tabs (1 = System, 2 = Journal)
    if tab.tabId == 1 or tab.tabId == 2 then
        return false
    end
    return true
end

----------------------------------------------------------------
-- Active Tab & LogDisplay Bridge Functions
----------------------------------------------------------------
function ChatWindow.GetActiveTab(wndNum)
    wndNum = tonumber(wndNum) or ChatWindow.activeWindow or 1
    local wnd = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    if not wnd or not wnd.Tabs then return nil end
    return wnd.Tabs[wnd.activeTab or 1] or wnd.Tabs[1]
end

local function ResolveTabByLogDisplay(logDisplayName)
    if logDisplayName and ChatWindow.TabByLogDisplay[logDisplayName] then
        return ChatWindow.TabByLogDisplay[logDisplayName]
    end
    return ChatWindow.GetActiveTab(ChatWindow.activeWindow or 1)
end

function LogDisplaySetFilterState(logDisplayName, logName, filterId, enabled)
    local tab = ResolveTabByLogDisplay(logDisplayName)
    if not tab or filterId == nil then return end
    tab.Filters = tab.Filters or {}
    local gmFilterId = SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.GM
    if gmFilterId and filterId == gmFilterId then
        tab.Filters[filterId] = true
    else
        tab.Filters[filterId] = (enabled == true)
    end
    bDirty = true
    ChatWindow.RefreshAllWindows(false)
end

function LogDisplayGetFilterState(logDisplayName, logName, filterId)
    local tab = ResolveTabByLogDisplay(logDisplayName)
    if not tab or filterId == nil then return true end
    -- [BUG-342] Virtual skill gain/loss filters follow SYSTEM filter visibility on every tab (Chat / Journal)
    if filterId == ChatWindow.FILTER_SKILL_GAIN or filterId == ChatWindow.FILTER_SKILL_LOSS then
        local sysFilterId = SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM
        if sysFilterId ~= nil then
            filterId = sysFilterId
        else
            return true
        end
    end
    local gmFilterId = SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.GM
    if gmFilterId and filterId == gmFilterId then
        return true
    end
    if tab.Filters and tab.Filters[filterId] ~= nil then
        return tab.Filters[filterId] == true
    end
    local chInfo = ChatSettings and ChatSettings.Channels and ChatSettings.Channels[filterId]
    if tab.defaultLog == "Journal" then
        return chInfo and (chInfo.isOnAlways or chInfo.isOnJournal) or true
    else
        return chInfo and (chInfo.isOnAlways or chInfo.isOnChat) or false
    end
end

function LogDisplaySetFilterColor(logDisplayName, logName, filterId, r, g, b)
    if filterId == nil then return end
    r = math.floor(tonumber(r) or 255)
    g = math.floor(tonumber(g) or 255)
    b = math.floor(tonumber(b) or 255)
    ChatSettings.ChannelColors[filterId] = { r = r, g = g, b = b }
    SaveCol("ArtemisChat_Col_" .. tostring(filterId), ChatSettings.ChannelColors[filterId])
    bDirty = true
    ChatWindow.RefreshAllWindows(false)
    ChatWindow.RefreshInputBarStyle()
    if DoesWindowExist("ChatFiltersWindow") and WindowGetShowing("ChatFiltersWindow") and ChatFiltersWindow and ChatFiltersWindow.Refresh then
        ChatFiltersWindow.Refresh()
    end
end

function LogDisplayGetFilterColor(logDisplayName, logName, filterId)
    if filterId == ChatWindow.FILTER_SKILL_GAIN then
        local c = ChatWindow.COLOR_SKILL_GAIN or { r = 96, g = 196, b = 255 }
        return c.r, c.g, c.b
    elseif filterId == ChatWindow.FILTER_SKILL_LOSS then
        local c = ChatWindow.COLOR_SKILL_LOSS or { r = 255, g = 112, b = 112 }
        return c.r, c.g, c.b
    end
    local col = (ChatSettings and ChatSettings.ChannelColors and ChatSettings.ChannelColors[filterId])
             or (ChatSettings and ChatSettings.Channels and ChatSettings.Channels[filterId] and ChatSettings.Channels[filterId].defaultColor)
             or { r = 255, g = 255, b = 255 }
    return col.r or 255, col.g or 255, col.b or 255
end

function LogDisplaySetFont(logDisplayName, fontName)
    if not fontName or fontName == "" then return end
    local tab = ResolveTabByLogDisplay(logDisplayName)
    if tab then
        tab.font = fontName
    end
    -- Sync font across all tabs and clear lineCache so every line re-applies LabelSetFont immediately
    for _, wnd in pairs(ChatWindow.Windows) do
        if wnd then
            wnd.lineCache = {}
            if wnd.Tabs then
                for _, t in ipairs(wnd.Tabs) do
                    t.font = fontName
                end
            end
        end
    end
    SaveStr("ArtemisChat_DefaultFont", fontName)
    bDirty = true
    ChatWindow.RefreshAllWindows(true)
    ChatWindow.SaveSettings()
    if DoesWindowExist("ChatFontWindow") and WindowGetShowing("ChatFontWindow") and ChatFontWindow and ChatFontWindow.Refresh then
        ChatFontWindow.Refresh()
    end
end

function LogDisplayGetFont(logDisplayName)
    local tab = ResolveTabByLogDisplay(logDisplayName)
    if tab and tab.font and tab.font ~= "" then
        return tab.font
    end
    return LoadStr("ArtemisChat_DefaultFont", "UO_Chat_UMEGOTHIC_13pt")
end

function LogDisplaySetShowTimestamp(logDisplayName, showTimestamp)
    local tab = ResolveTabByLogDisplay(logDisplayName)
    if tab and tab.wndNum and ChatWindow.Windows[tab.wndNum] then
        ChatWindow.Windows[tab.wndNum].showTimestamp = (showTimestamp == true)
    elseif ChatWindow.Windows[1] then
        ChatWindow.Windows[1].showTimestamp = (showTimestamp == true)
    end
    bDirty = true
    ChatWindow.RefreshAllWindows(false)
end

function LogDisplayGetShowTimestamp(logDisplayName)
    local tab = ResolveTabByLogDisplay(logDisplayName)
    if tab and tab.wndNum and ChatWindow.Windows[tab.wndNum] then
        return ChatWindow.Windows[tab.wndNum].showTimestamp == true
    end
    return (ChatWindow.Windows[1] and ChatWindow.Windows[1].showTimestamp == true) or false
end

function LogDisplayScrollToBottom(logDisplayName)
    local tab = ResolveTabByLogDisplay(logDisplayName)
    if tab and tab.wndNum then
        ChatWindow.ScrollToBottom(tab.wndNum)
    else
        ChatWindow.ScrollToBottom(1)
    end
end

function LogDisplaySetTextFadeTime(logDisplayName, visibleTime)
    -- Pure-Lua ScrollWindow keeps text readable; no C++ LogDisplay fade needed
end

function LogDisplayAddLog(logDisplayName, logName, addExisting)
    -- Handled by ChatWindow.SyncLogEntries()
end

function LogDisplayRemoveLog(logDisplayName, logName)
    -- Handled by pure-Lua renderer
end

function LogSetLimit(logDisplayName, limit)
    -- Handled by pure-Lua ring buffer
end

----------------------------------------------------------------
-- Default Tab Creation Helper
----------------------------------------------------------------
local function BuildDefaultFilters(isJournal)
    local filters = {}
    if ChatSettings and ChatSettings.Channels then
        for channelId, chData in pairs(ChatSettings.Channels) do
            if isJournal then
                filters[channelId] = (chData.isOnAlways or chData.isOnJournal) == true
            else
                filters[channelId] = (chData.isOnAlways or chData.isOnChat) == true
            end
        end
    end
    return filters
end

local function CreateTabData(tabId, labelWStr, defaultLog, fontName, filters)
    local logDispName = "ArtemisChatTab_" .. tostring(tabId)
    local tab = {
        tabId      = tabId,
        labelName  = W(labelWStr),
        tabButton  = "",
        tabWindow  = logDispName,
        defaultLog = defaultLog or "Chat",
        font       = fontName or "UO_Chat_UMEGOTHIC_13pt",
        Filters    = filters or BuildDefaultFilters(defaultLog == "Journal"),
        wndNum     = 1,
    }
    ChatWindow.TabByLogDisplay[logDispName] = tab
    return tab
end

local function InitWindowStruct(wndNum, wndName)
    ChatWindow.dockableWindowData[wndNum] = {
        fadeInTimer          = 0,
        fadeOutTimer         = 0,
        idxRootWindow        = wndNum,
        isContextMenuShowing = false,
        isWindowAlphaMin     = false,
        isUndocking          = false,
    }
    local wnd = {
        wndNum         = wndNum,
        wndName        = wndName,
        Tabs           = {},
        numTabs        = 0,
        activeTab      = 1,
        resizeButton   = wndName .. "ResizeButton",
        background     = wndName .. "Background",
        showTimestamp  = LoadBool("ArtemisChat_Wnd" .. wndNum .. "_TS", false),
        windowMinAlpha = LoadNum("ArtemisChat_Wnd" .. wndNum .. "_MinAlpha", WINDOW_MIN_ALPHA),
        windowMaxAlpha = LoadNum("ArtemisChat_Wnd" .. wndNum .. "_MaxAlpha", DEFAULT_WINDOW_MAX_ALPHA),
        isMouseOver    = false,
        poolCount      = 0,
        lineCache      = {},
        lastW          = 0,
        lastH          = 0,
    }
    ChatWindow.Windows[wndNum] = wnd
    return wnd
end

----------------------------------------------------------------
-- Font Line-Height, Runtime Probe, & Metrics Helper
----------------------------------------------------------------
local customFontsLoadedOnce = false
local resolvedFontCache     = {}

function ChatWindow.EnsureCustomFontsLoaded()
    if customFontsLoadedOnce then return end
    customFontsLoadedOnce = true
    if LoadResources then
        local customUiName = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.customUiName) or "Artemis"
        if customUiName == "" then customUiName = "Artemis" end
        local baseUiDir = (SystemData and SystemData.Directories and SystemData.Directories.Interface) or "UserInterface"
        local customRootPath = baseUiDir .. "/" .. customUiName
        pcall(LoadResources, "Data/Interface/InterfaceCore", customRootPath, "UO_ChatWindow/Source/ChatFonts.xml")
    end
end

function ChatWindow.ResolveEngineFont(fontName, useCleanLightFont)
    ChatWindow.EnsureCustomFontsLoaded()
    fontName = string.gsub(tostring(fontName or "UO_Chat_UMEGOTHIC_13pt"), "_Clean$", "")

    local isClean     = (useCleanLightFont == true)
    local isArial     = (string.find(fontName, "ArialUni", 1, true) ~= nil)
    local sizeTag     = "13pt"
    local lineSpacing = 14
    local minLineH    = 15
    local fallbackFont = fontName

    if string.find(fontName, "10pt", 1, true) then
        sizeTag      = "10pt"
        lineSpacing  = 11
        minLineH     = 12
        fallbackFont = isClean and "Arial_Black_12" or "Arial_Black_Shadow_12"
    elseif string.find(fontName, "11pt", 1, true) then
        sizeTag      = "11pt"
        lineSpacing  = 12
        minLineH     = 13
        fallbackFont = isClean and "Arial_Black_12" or "Arial_Black_Shadow_12"
    elseif string.find(fontName, "13pt", 1, true) then
        sizeTag      = "13pt"
        lineSpacing  = 14
        minLineH     = 15
        fallbackFont = "UO_NeueText_18pt"
    elseif string.find(fontName, "15pt", 1, true) then
        sizeTag      = "15pt"
        lineSpacing  = 16
        minLineH     = 17
        fallbackFont = isClean and "UO_CondensedText_15pt" or fontName
    elseif string.find(fontName, "18pt", 1, true) then
        sizeTag      = "18pt"
        lineSpacing  = 19
        minLineH     = 20
        fallbackFont = isClean and (isArial and "UO_Book_18pt" or "UO_DefaultText") or fontName
    else
        fontName     = "UO_Chat_UMEGOTHIC_13pt"
        sizeTag      = "13pt"
        lineSpacing  = 14
        minLineH     = 15
        fallbackFont = "UO_NeueText_18pt"
    end

    local targetFont = isClean
        and ("UO_Chat_" .. (isArial and "ArialUni_" or "UMEGOTHIC_") .. sizeTag .. "_Clean")
        or fontName
    local cacheKey = targetFont

    if resolvedFontCache[cacheKey] then
        return resolvedFontCache[cacheKey], lineSpacing, minLineH
    end

    -- Built-in shadowed 15pt / 18pt fonts are always present in FontsJPN.xml
    if fallbackFont == targetFont then
        resolvedFontCache[cacheKey] = targetFont
        return targetFont, lineSpacing, minLineH
    end

    -- Runtime probe: verify custom font (10pt..13pt or *_Clean shadowless font) is registered in C++ FontManager;
    -- if not yet registered, fall back to built-in shadowless/shadowed font in FontsJPN.xml
    local probeLbl = "CenterScreenTextMeasureLabel"
    if DoesWindowExist(probeLbl) then
        local refFont = (sizeTag == "18pt") and "Arial_Black_12" or "UO_Chat_UMEGOTHIC_18pt"
        local refLine = (sizeTag == "18pt") and 13 or 20
        LabelSetFont(probeLbl, refFont, refLine)
        LabelSetText(probeLbl, L"WMWMWM")
        local wRef, hRef = LabelGetTextDimensions(probeLbl)
        LabelSetFont(probeLbl, targetFont, lineSpacing)
        local wTest, hTest = LabelGetTextDimensions(probeLbl)
        LabelSetText(probeLbl, L"")
        if (tonumber(hTest) or 0) > 0 and ((tonumber(hTest) or 0) ~= (tonumber(hRef) or 0) or (tonumber(wTest) or 0) ~= (tonumber(wRef) or 0)) then
            resolvedFontCache[cacheKey] = targetFont
            return targetFont, lineSpacing, minLineH
        else
            return fallbackFont, lineSpacing, minLineH
        end
    end

    return targetFont, lineSpacing, minLineH
end

local function GetFontMetrics(fontName, useCleanLightFont)
    return ChatWindow.ResolveEngineFont(fontName, useCleanLightFont)
end

local function GetFontSizeLabel(fontName)
    fontName = tostring(fontName or "UO_Chat_UMEGOTHIC_13pt")
    if string.find(fontName, "10pt", 1, true) then
        return "最小(10pt)"
    elseif string.find(fontName, "11pt", 1, true) then
        return "極小(11pt)"
    elseif string.find(fontName, "13pt", 1, true) then
        return "小(13pt)"
    elseif string.find(fontName, "15pt", 1, true) then
        return "中(15pt)"
    elseif string.find(fontName, "18pt", 1, true) then
        return "大(18pt)"
    else
        return "小(13pt)"
    end
end

----------------------------------------------------------------
-- Pure-Lua TextLog Sync & Window Rendering
----------------------------------------------------------------
ChatWindow._NextEntrySeq = ChatWindow._NextEntrySeq or 0

local function MakeLogEntrySig(ts, filterId, text)
    return tostring(filterId or 0) .. ":" .. WStringToString(ts or L"") .. ":" .. WStringToString(text or L"")
end

local function AppendBufferedLogEntry(ts, filterId, text)
    ChatWindow._NextEntrySeq = (ChatWindow._NextEntrySeq or 0) + 1
    table.insert(ChatWindow.LogEntries, {
        seq      = ChatWindow._NextEntrySeq,
        ts       = ts or L"",
        filterId = filterId,
        text     = text,
        _hCache  = {},
    })
    if #ChatWindow.LogEntries > MAX_LOG_BUFFER then
        table.remove(ChatWindow.LogEntries, 1)
    end
end

function ChatWindow.SyncLogEntries()
    local numEntries = TextLogGetNumEntries("Chat") or 0
    if numEntries <= 0 then
        if #ChatWindow.LogEntries > 0 then
            ChatWindow.LogEntries = {}
            ChatWindow.LastTextLogCount = 0
            ChatWindow.FirstEntrySig = nil
            ChatWindow.LastEntrySig = nil
            return true
        end
        return false
    end

    local ts0, f0, t0 = TextLogGetEntry("Chat", 0)
    local tsL, fL, tL = TextLogGetEntry("Chat", numEntries - 1)
    local firstSig = MakeLogEntrySig(ts0, f0, t0)
    local lastSig  = MakeLogEntrySig(tsL, fL, tL)

    if numEntries == ChatWindow.LastTextLogCount
       and firstSig == ChatWindow.FirstEntrySig
       and lastSig == ChatWindow.LastEntrySig then
        return false
    end

    -- Case 1: Pure append without ring rotation
    if numEntries > ChatWindow.LastTextLogCount
       and ChatWindow.LastTextLogCount > 0
       and firstSig == ChatWindow.FirstEntrySig then
        for idx = ChatWindow.LastTextLogCount, numEntries - 1 do
            local ts, filterId, text = TextLogGetEntry("Chat", idx)
            if filterId ~= nil and text ~= nil then
                AppendBufferedLogEntry(ts, filterId, text)
            end
        end
    else
        -- Case 2 [BUG-092]: Ring buffer rotated — reverse-scan from tail for previous LastEntrySig to append ONLY new lines
        -- preserving seq & _hCache of all existing entries (avoids 350-entry wipe & 100-line re-wrap storm).
        local matchedTailIdx = nil
        if ChatWindow.LastEntrySig and #ChatWindow.LogEntries > 0 then
            local minScan = math.max(0, numEntries - MAX_LOG_BUFFER)
            for idx = numEntries - 1, minScan, -1 do
                local ts, filterId, text = TextLogGetEntry("Chat", idx)
                if MakeLogEntrySig(ts, filterId, text) == ChatWindow.LastEntrySig then
                    matchedTailIdx = idx
                    break
                end
            end
        end

        if matchedTailIdx ~= nil then
            for idx = matchedTailIdx + 1, numEntries - 1 do
                local ts, filterId, text = TextLogGetEntry("Chat", idx)
                if filterId ~= nil and text ~= nil then
                    AppendBufferedLogEntry(ts, filterId, text)
                end
            end
        else
            -- Case 3: Full sync fallback (initial load, /reloadui, or >MAX_LOG_BUFFER burst)
            -- BUG-438: Preserve per-tab clearAfterSeq cutoffs across full rebuild via clearAtLastSig
            local sigToNewSeq = {}
            local hasClearedTab = false
            for _, wnd in pairs(ChatWindow.Windows or {}) do
                if wnd and wnd.Tabs then
                    for _, t in ipairs(wnd.Tabs) do
                        if t and (tonumber(t.clearAfterSeq) or 0) > 0 then
                            hasClearedTab = true
                            break
                        end
                    end
                end
                if hasClearedTab then break end
            end

            ChatWindow.LogEntries = {}
            local startIdx = math.max(0, numEntries - MAX_LOG_BUFFER)
            for idx = startIdx, numEntries - 1 do
                local ts, filterId, text = TextLogGetEntry("Chat", idx)
                if filterId ~= nil and text ~= nil then
                    AppendBufferedLogEntry(ts, filterId, text)
                    if hasClearedTab then
                        sigToNewSeq[MakeLogEntrySig(ts, filterId, text)] = ChatWindow._NextEntrySeq
                    end
                end
            end

            if hasClearedTab then
                for _, wnd in pairs(ChatWindow.Windows or {}) do
                    if wnd and wnd.Tabs then
                        for _, t in ipairs(wnd.Tabs) do
                            if t and (tonumber(t.clearAfterSeq) or 0) > 0 then
                                local newSeq = t.clearAtLastSig and sigToNewSeq[t.clearAtLastSig]
                                if newSeq then
                                    t.clearAfterSeq = newSeq
                                else
                                    t.clearAfterSeq = 0
                                    t.clearAtLastSig = nil
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    ChatWindow.LastTextLogCount = numEntries
    ChatWindow.FirstEntrySig    = firstSig
    ChatWindow.LastEntrySig     = lastSig
    return true
end

local function FormatTimestampBracket(entry)
    if not entry or not entry.ts or entry.ts == L"" then
        return L""
    end
    local firstChar = wstring.sub(entry.ts, 1, 1)
    if firstChar == L"[" then
        return entry.ts
    end
    return L"[" .. entry.ts .. L"]"
end

local function EstimateTimestampWidth(fontName)
    local f = tostring(fontName or "")
    if string.find(f, "18pt", 1, true) then return 88 end
    if string.find(f, "15pt", 1, true) then return 76 end
    if string.find(f, "13pt", 1, true) then return 68 end
    if string.find(f, "11pt", 1, true) then return 60 end
    if string.find(f, "10pt", 1, true) then return 56 end
    return 68
end

local function FormatEntryWithTimestamp(entry, showTS)
    if not showTS or not entry.ts or entry.ts == L"" then
        return entry.text
    end
    return FormatTimestampBracket(entry) .. L" " .. entry.text
end

function ChatWindow.RenderWindow(wndNum, forceScrollBottom)
    local wnd = ChatWindow.Windows[wndNum]
    if not wnd or not wnd.wndName or not DoesWindowExist(wnd.wndName) then
        return
    end

    local tab = wnd.Tabs[wnd.activeTab or 1] or wnd.Tabs[1]
    if not tab then return end

    local scrollWin   = wnd.wndName .. "Scroll"
    local scrollChild = scrollWin .. "ScrollChild"
    local scrollbar   = scrollWin .. "Scrollbar"
    if not DoesWindowExist(scrollWin) or not DoesWindowExist(scrollChild) then
        return
    end

    local winW, winH = WindowGetDimensions(wnd.wndName)
    winW = math.max(MIN_WINDOW_WIDTH, tonumber(winW) or 500)
    winH = math.max(MIN_WINDOW_HEIGHT, tonumber(winH) or 225)

    -- Explicitly size and anchor ScrollWindow flush between header (26px) and bottom input bar (27px)
    local topMargin      = 27
    local bottomReserved = (wndNum == 1) and 28 or 5
    local scrollW        = math.max(160, winW - 8)
    local scrollH        = math.max(50, winH - topMargin - bottomReserved)
    local wrapW          = math.max(120, scrollW - 16)

    if wnd.lastScrollW ~= scrollW or wnd.lastScrollH ~= scrollH then
        WindowClearAnchors(scrollWin)
        WindowAddAnchor(scrollWin, "topleft", wnd.wndName, "topleft", 5, topMargin)
        WindowSetDimensions(scrollWin, scrollW, scrollH)
        wnd.lastScrollW = scrollW
        wnd.lastScrollH = scrollH
    end

    -- Check scroll position before updating
    local curOff        = ScrollWindowGetOffset(scrollWin) or 0
    local oldTotalMax   = VerticalScrollbarGetMaxScrollPosition(scrollbar) or 0
    local oldPageSize   = (VerticalScrollbarGetPageSize and VerticalScrollbarGetPageSize(scrollbar)) or scrollH
    local oldTrueMaxOff = math.max(0, oldTotalMax - oldPageSize)
    local shouldScrollBottom = (forceScrollBottom == true) or (oldTrueMaxOff <= 4) or ((oldTrueMaxOff - curOff) <= 48)

    -- Collect matching entries for this tab's channel filters (last MAX_POOL_LINES)
    -- BUG-438: Non-destructive per-tab clearAfterSeq cutoff (O(1) early break on cleared tabs)
    local matched = {}
    local entries = ChatWindow.LogEntries
    local totalEntries = #entries
    local showTS = (wnd.showTimestamp == true)
    local clearAfterSeq = tonumber(tab.clearAfterSeq) or 0

    for i = totalEntries, 1, -1 do
        local e = entries[i]
        if e then
            if clearAfterSeq > 0 and (tonumber(e.seq) or 0) <= clearAfterSeq then
                break
            end
            if LogDisplayGetFilterState(tab.tabWindow, "Chat", e.filterId) then
                table.insert(matched, 1, e)
                if #matched >= MAX_POOL_LINES then
                    break
                end
            end
        end
    end

    local sizerName = scrollChild .. "Sizer"
    local lineParent = DoesWindowExist(sizerName) and sizerName or scrollChild

    local useLightSurface = false
    wnd.lastLightSurface  = false

    local fontName, lineSpacing, minLineH = GetFontMetrics(tab.font, useLightSurface)
    local tsCol  = ChatWindow.DARK_CHROME.TS_COLOR
    local tsW    = showTS and EstimateTimestampWidth(fontName) or 0
    local bodyX  = showTS and (tsW + 4) or 0
    local bodyW  = math.max(80, wrapW - bodyX)
    local hKey   = fontName .. ":" .. tostring(bodyW) .. ":" .. (showTS and "1" or "0")
    local totalY = 2
    local count  = #matched
    wnd.lineCache    = wnd.lineCache    or {}
    wnd.createdSlots = wnd.createdSlots or {}
    wnd.visibleSlots = wnd.visibleSlots or {}

    -- [BUG-092 / BUG-131] Ring-mapped 2-label row pool (muted #7E8FA6 timestamp + channel-colored body)
    local usedSlots = {}
    for i = 1, count do
        local entry    = matched[i]
        local seq      = entry.seq or i
        local slotIdx  = ((seq - 1) % MAX_POOL_LINES) + 1
        while usedSlots[slotIdx] do
            slotIdx = (slotIdx % MAX_POOL_LINES) + 1
        end
        usedSlots[slotIdx] = true

        local rowName  = wnd.wndName .. "Row" .. slotIdx
        local tsLbl    = rowName .. "TS"
        local bodyLbl  = rowName .. "Text"
        if not wnd.createdSlots[slotIdx] then
            if not DoesWindowExist(rowName) then
                CreateWindowFromTemplate(rowName, "ArtemisChatRowTemplate", lineParent)
            end
            wnd.createdSlots[slotIdx] = true
            if slotIdx > (wnd.poolCount or 0) then
                wnd.poolCount = slotIdx
            end
        end

        local r, g, b = LogDisplayGetFilterColor(tab.tabWindow, "Chat", entry.filterId)
        local cache   = wnd.lineCache[slotIdx]
        local lineH   = minLineH

        if cache and cache.seq == seq and cache.font == fontName and cache.bodyW == bodyW and cache.showTS == showTS and cache.h then
            lineH = cache.h
            if cache.r ~= r or cache.g ~= g or cache.b ~= b then
                if DoesWindowExist(bodyLbl) then
                    LabelSetTextColor(bodyLbl, r, g, b)
                end
                cache.r, cache.g, cache.b = r, g, b
            end
        else
            local tsText  = showTS and FormatTimestampBracket(entry) or L""
            local hasTS   = (showTS and tsText ~= L"")
            local curBodyX = hasTS and bodyX or 0
            local curBodyW = hasTS and bodyW or wrapW
            local cachedH  = entry._hCache and entry._hCache[hKey]

            if DoesWindowExist(tsLbl) then
                if hasTS then
                    WindowSetDimensions(tsLbl, tsW, minLineH + 2)
                    LabelSetFont(tsLbl, fontName, lineSpacing)
                    LabelSetText(tsLbl, tsText)
                    LabelSetTextColor(tsLbl, tsCol.r, tsCol.g, tsCol.b)
                    WindowSetAlpha(tsLbl, 0.92)
                    WindowSetFontAlpha(tsLbl, 0.92)
                    WindowSetShowing(tsLbl, true)
                else
                    WindowSetShowing(tsLbl, false)
                end
            end

            if DoesWindowExist(bodyLbl) then
                LabelSetText(bodyLbl, L"")
                WindowClearAnchors(bodyLbl)
                WindowAddAnchor(bodyLbl, "topleft", rowName, "topleft", curBodyX, 0)
                WindowSetDimensions(bodyLbl, curBodyW, cachedH or minLineH)
                LabelSetFont(bodyLbl, fontName, lineSpacing)
                LabelSetText(bodyLbl, entry.text or L"")
                LabelSetTextColor(bodyLbl, r, g, b)
                WindowSetAlpha(bodyLbl, 1.0)
                WindowSetFontAlpha(bodyLbl, 1.0)

                if cachedH then
                    lineH = cachedH
                else
                    local _, textH = LabelGetTextDimensions(bodyLbl)
                    lineH = math.max(tonumber(textH) or 0, minLineH)
                    WindowSetDimensions(bodyLbl, curBodyW, lineH)
                    if entry._hCache then
                        entry._hCache[hKey] = lineH
                    end
                end
            end
            WindowSetDimensions(rowName, wrapW, lineH)

            cache = {
                seq    = seq,
                font   = fontName,
                bodyW  = bodyW,
                showTS = showTS,
                r      = r,
                g      = g,
                b      = b,
                h      = lineH,
                y      = nil,
            }
            wnd.lineCache[slotIdx] = cache
        end

        if cache.y ~= totalY then
            WindowClearAnchors(rowName)
            WindowAddAnchor(rowName, "topleft", lineParent, "topleft", 4, totalY)
            cache.y = totalY
        end
        if not wnd.visibleSlots[slotIdx] then
            WindowSetShowing(rowName, true)
            wnd.visibleSlots[slotIdx] = true
        end
        totalY = totalY + lineH + 2
    end

    -- Hide only previously-visible slots that are no longer used
    for slotIdx, _ in pairs(wnd.visibleSlots) do
        if not usedSlots[slotIdx] then
            local rowName = wnd.wndName .. "Row" .. slotIdx
            if DoesWindowExist(rowName) then
                WindowSetShowing(rowName, false)
            end
            wnd.visibleSlots[slotIdx] = nil
        end
    end

    local contentH = math.max(scrollH, totalY + 4)
    if DoesWindowExist(sizerName) then
        WindowSetShowing(sizerName, true)
        WindowSetDimensions(sizerName, wrapW + 4, contentH)
    end
    WindowSetDimensions(scrollChild, wrapW + 4, contentH)
    ScrollWindowUpdateScrollRect(scrollWin)

    local newTotalMax   = VerticalScrollbarGetMaxScrollPosition(scrollbar) or 0
    local newPageSize   = (VerticalScrollbarGetPageSize and VerticalScrollbarGetPageSize(scrollbar)) or scrollH
    local newTrueMaxOff = math.max(0, newTotalMax - newPageSize)
    if shouldScrollBottom then
        ScrollWindowSetOffset(scrollWin, newTotalMax)
    elseif curOff > newTrueMaxOff then
        ScrollWindowSetOffset(scrollWin, newTrueMaxOff)
    end
end

function ChatWindow.RefreshAllWindows(forceScrollBottom)
    for idxW, wnd in pairs(ChatWindow.Windows) do
        if wnd and wnd.wndName and DoesWindowExist(wnd.wndName) then
            ChatWindow.UpdateWindowChrome(idxW)
            ChatWindow.RenderWindow(idxW, forceScrollBottom)
        end
    end
end

----------------------------------------------------------------
-- BUG-438: Non-Destructive Per-Tab / All-Tab Display Clear & Restore
-- Never calls TextLogClear("Chat") so MessageConsole / TradeWindow /
-- PartyWindow / AnimalLoreManager cursors remain 100% unaffected.
----------------------------------------------------------------
function ChatWindow.ClearTabLog(wndNum, tabIdx)
    ChatWindow.SyncLogEntries()
    local wIdx = tonumber(wndNum) or ChatWindow.activeWindow or 1
    local wnd = ChatWindow.Windows[wIdx]
    if not wnd or not wnd.Tabs then return end
    local tIdx = tonumber(tabIdx) or wnd.activeTab or 1
    local tab = wnd.Tabs[tIdx]
    if not tab then return end
    tab.clearAfterSeq  = ChatWindow._NextEntrySeq or 0
    tab.clearAtLastSig = ChatWindow.LastEntrySig
    if wnd.activeTab == tIdx then
        ChatWindow.RenderWindow(wIdx, true)
    end
end

function ChatWindow.ClearAllTabsLog()
    ChatWindow.SyncLogEntries()
    local cutoff  = ChatWindow._NextEntrySeq or 0
    local lastSig = ChatWindow.LastEntrySig
    for _, wnd in pairs(ChatWindow.Windows or {}) do
        if wnd and wnd.Tabs then
            for _, t in ipairs(wnd.Tabs) do
                if t then
                    t.clearAfterSeq  = cutoff
                    t.clearAtLastSig = lastSig
                end
            end
        end
    end
    ChatWindow.RefreshAllWindows(true)
end

function ChatWindow.RestoreTabLog(wndNum, tabIdx)
    local wIdx = tonumber(wndNum) or ChatWindow.activeWindow or 1
    local wnd = ChatWindow.Windows[wIdx]
    if not wnd or not wnd.Tabs then return end
    local tIdx = tonumber(tabIdx) or wnd.activeTab or 1
    local tab = wnd.Tabs[tIdx]
    if not tab then return end
    tab.clearAfterSeq  = 0
    tab.clearAtLastSig = nil
    if wnd.activeTab == tIdx then
        ChatWindow.RenderWindow(wIdx, true)
    end
end

----------------------------------------------------------------
-- Window Chrome, Header Buttons, & Opacity Styling
----------------------------------------------------------------
function ChatWindow.ApplyWindowOpacity(wndNum, alphaOverride)
    local wnd = ChatWindow.Windows[wndNum]
    if not wnd or not wnd.wndName or not DoesWindowExist(wnd.wndName) then return end

    local isGlass    = ChatWindow.IsGlassMode()
    local chromeVis  = ChatWindow.IsChromeVisible(wndNum)
    local maxAlpha   = tonumber(wnd.windowMaxAlpha) or DEFAULT_WINDOW_MAX_ALPHA
    local minAlpha   = tonumber(wnd.windowMinAlpha) or 0.0

    local bgAlpha = tonumber(alphaOverride)
    if bgAlpha == nil then
        if isGlass and not chromeVis then
            bgAlpha = (maxAlpha <= 0.02) and 0.0 or math.min(maxAlpha, 0.56)
        elseif ChatWindow.autohide and not wnd.isMouseOver and not IsTextInputWindowActive() then
            bgAlpha = minAlpha
        else
            bgAlpha = maxAlpha
        end
    end
    bgAlpha = math.max(0.0, math.min(0.96, bgAlpha))
    wnd.currentBgAlpha = bgAlpha

    local C      = ChatWindow.DARK_CHROME
    local chatBg = C.BG
    local wBdr   = C.BORDER
    local hBg    = C.HEADER_BG
    local hLine  = C.DIVIDER

    local prefix = wnd.wndName
    if DoesWindowExist(prefix .. "Border") then
        WindowSetTintColor(prefix .. "Border", wBdr.r, wBdr.g, wBdr.b)
        if isGlass and not chromeVis then
            WindowSetAlpha(prefix .. "Border", (bgAlpha > 0.02) and 0.24 or 0.0)
        else
            WindowSetAlpha(prefix .. "Border", bgAlpha > 0.02 and math.min(0.96, bgAlpha + 0.22) or 0.0)
        end
    end
    if DoesWindowExist(prefix .. "BG") then
        WindowSetTintColor(prefix .. "BG", chatBg.r, chatBg.g, chatBg.b)
        WindowSetAlpha(prefix .. "BG", bgAlpha)
    end
    if DoesWindowExist(prefix .. "BGStripe") then
        WindowSetShowing(prefix .. "BGStripe", false)
    end
    if DoesWindowExist(prefix .. "Background") then
        WindowSetTintColor(prefix .. "Background", chatBg.r, chatBg.g, chatBg.b)
        WindowSetAlpha(prefix .. "Background", 0.0)
    end
    if DoesWindowExist(prefix .. "HeaderBG") then
        local hdrAlpha
        if isGlass and not chromeVis then
            hdrAlpha = 0.0
        else
            hdrAlpha = bgAlpha > 0.02 and math.min(0.96, bgAlpha + 0.18) or 0.0
        end
        WindowSetTintColor(prefix .. "HeaderBG", hBg.r, hBg.g, hBg.b)
        WindowSetAlpha(prefix .. "HeaderBG", hdrAlpha)
    end
    if DoesWindowExist(prefix .. "HeaderBGStripe") then
        WindowSetShowing(prefix .. "HeaderBGStripe", false)
    end
    if DoesWindowExist(prefix .. "HeaderLine") then
        WindowSetTintColor(prefix .. "HeaderLine", hLine.r, hLine.g, hLine.b)
        if isGlass and not chromeVis then
            WindowSetAlpha(prefix .. "HeaderLine", 0.0)
        else
            WindowSetAlpha(prefix .. "HeaderLine", bgAlpha > 0.02 and math.min(0.95, bgAlpha + 0.18) or 0.0)
        end
    end

    -- Slim Scrollbar & Glass Mode visibility
    local scrollbar = prefix .. "ScrollScrollbar"
    if DoesWindowExist(scrollbar) then
        if isGlass and not chromeVis then
            WindowSetAlpha(scrollbar, 0.0)
        else
            WindowSetAlpha(scrollbar, 0.90)
        end
    end
end

-- BUG-363: Auto-localize unrenamed default Tab 1 (システム <-> System) & Tab 2 (ログ <-> Journal)
local function ResolveTabDisplayName(tabId, rawLabelW)
    local s = ""
    if rawLabelW and rawLabelW ~= L"" then
        if Artemis and Artemis.S then
            s = Artemis.S(rawLabelW) or ""
        elseif WStringToString then
            s = WStringToString(rawLabelW) or ""
        end
    end
    if tabId == 1 and (s == "" or s == "システム" or s == "System") then
        return W("システム")
    elseif tabId == 2 and (s == "" or s == "ログ" or s == "Journal" or s == "Log") then
        return W("ログ")
    end
    return rawLabelW
end

function ChatWindow.UpdateWindowChrome(wndNum)
    local wnd = ChatWindow.Windows[wndNum]
    if not wnd or not wnd.wndName or not DoesWindowExist(wnd.wndName) then return end

    local C         = ChatWindow.DARK_CHROME
    local toolBg    = C.TOOL_BG
    local toolBdr   = C.TOOL_BORDER
    local accentCol = C.TAB_ACCENT
    local isGlass   = ChatWindow.IsGlassMode()
    local chromeVis = ChatWindow.IsChromeVisible(wndNum)

    local prefix = wnd.wndName
    local winW, winH = WindowGetDimensions(prefix)
    winW = math.max(MIN_WINDOW_WIDTH, tonumber(winW) or 500)
    winH = math.max(MIN_WINDOW_HEIGHT, tonumber(winH) or 225)
    wnd.lastW = winW
    wnd.lastH = winH

    ChatWindow.ApplyWindowOpacity(wndNum)

    -- Movable & Resize Grip visibility based on Position Lock, Size Lock & Glass idle state
    local posUnlocked  = (ChatWindow.windowLocked ~= true) and not (Artemis and Artemis.UILock)
    local sizeUnlocked = (ChatWindow.sizeLocked ~= true) and not (Artemis and Artemis.UILock)
    if isResizingWndIdx ~= wndNum then
        WindowSetMovable(prefix, posUnlocked)
    end
    if DoesWindowExist(prefix .. "ResizeButton") then
        local showGrip = sizeUnlocked and chromeVis
        WindowSetShowing(prefix .. "ResizeButton", showGrip)
        if showGrip then
            if Window and Window.Layers and Window.Layers.POPUP then
                WindowSetLayer(prefix .. "ResizeButton", Window.Layers.POPUP)
            end
            StyleFlatButton(prefix .. "ResizeButton", 16, 18, "↘",
                toolBg.r, toolBg.g, toolBg.b, 0.72,
                toolBdr.r, toolBdr.g, toolBdr.b, 0.65,
                182, 198, 220, 0.85)
        end
    end

    -- Header Right-Side Compact Dark Tool Buttons (18x18 each: Copy + Pin)
    local btnLock     = prefix .. "BtnLock"
    local btnSizeLock = prefix .. "BtnSizeLock"
    local btnSplit    = prefix .. "BtnSplit"
    local btnFilter   = prefix .. "BtnFilter"
    local btnAlpha    = prefix .. "BtnAlpha"
    local btnFont     = prefix .. "BtnFont"
    local btnTS       = prefix .. "BtnTS"

    if DoesWindowExist(btnLock) then
        WindowSetShowing(btnLock, chromeVis)
        if chromeVis then
            if ChatWindow.windowLocked then
                StyleHeaderIconButton(btnLock, 18, 18, "ui_icon_pos_locked", 54, 34, 18, 0.94, 235, 175, 55, 0.96, 255, 255, 255, 1.0, 14)
            else
                StyleHeaderIconButton(btnLock, 18, 18, "ui_icon_pos_unlocked", toolBg.r, toolBg.g, toolBg.b, 0.92, toolBdr.r, toolBdr.g, toolBdr.b, 0.92, 226, 234, 246, 0.96, 14)
            end
        end
    end

    -- Sync Copy Button glass visibility if present
    local copyBtn = prefix .. "ArtemisCopyBtn"
    if DoesWindowExist(copyBtn) then
        WindowSetShowing(copyBtn, chromeVis)
        if chromeVis and ArtemisChatCopy and ArtemisChatCopy.StyleHeaderCopyButton then
            pcall(ArtemisChatCopy.StyleHeaderCopyButton, wndNum)
        end
    end

    -- Legacy header buttons (removed from XML; kept hidden for compatibility)
    if DoesWindowExist(btnSizeLock) then WindowSetShowing(btnSizeLock, false) end
    if DoesWindowExist(btnSplit)    then WindowSetShowing(btnSplit, false) end
    if DoesWindowExist(btnFilter)   then WindowSetShowing(btnFilter, false) end
    if DoesWindowExist(btnAlpha)    then WindowSetShowing(btnAlpha, false) end
    if DoesWindowExist(btnFont)     then WindowSetShowing(btnFont, false) end
    if DoesWindowExist(btnTS)       then WindowSetShowing(btnTS, false) end

    -- Borderless Modern Underline Header Tabs (1..MAX_TABS_PER_WINDOW)
    local rightReserved = 48
    local availTabArea  = math.max(80, winW - rightReserved - 10)
    local numTabs       = math.min(#wnd.Tabs, MAX_TABS_PER_WINDOW)
    wnd.numTabs         = numTabs
    local tabWidth      = math.max(46, math.min(72, math.floor((availTabArea - (numTabs * 2)) / math.max(1, numTabs))))

    local actTabBg    = C.TAB_ACT_BG
    local actTabTxt   = C.TAB_ACT_TXT
    local inactTabTxt = C.TAB_INACT_TXT

    local lastTabBtn = nil
    for i = 1, MAX_TABS_PER_WINDOW do
        local tabBtn = prefix .. "Tab" .. i
        if DoesWindowExist(tabBtn) then
            if i <= numTabs then
                local tab = wnd.Tabs[i]
                tab.tabButton = tabBtn
                tab.wndNum    = wndNum
                local isActive = (i == (wnd.activeTab or 1))
                local tabX     = 5 + (i - 1) * (tabWidth + 2)
                WindowSetId(tabBtn, i)
                WindowSetShowing(tabBtn, true)
                WindowClearAnchors(tabBtn)
                WindowAddAnchor(tabBtn, "topleft", prefix, "topleft", tabX, 1)

                local dispTabName = ResolveTabDisplayName(tab.tabNum, tab.labelName)
                if isActive then
                    local bgA = (isGlass and not chromeVis) and 0.16 or 0.42
                    StyleFlatButton(tabBtn, tabWidth, 24, dispTabName,
                        actTabBg.r, actTabBg.g, actTabBg.b, bgA,
                        0, 0, 0, 0.0,
                        actTabTxt.r, actTabTxt.g, actTabTxt.b, 0.76)
                    if DoesWindowExist(tabBtn .. "Accent") then
                        WindowClearAnchors(tabBtn .. "Accent")
                        WindowAddAnchor(tabBtn .. "Accent", "bottomleft", tabBtn, "bottomleft", 2, 0)
                        WindowAddAnchor(tabBtn .. "Accent", "bottomright", tabBtn, "bottomright", -2, 0)
                        WindowSetDimensions(tabBtn .. "Accent", math.max(10, tabWidth - 4), 2)
                        WindowSetTintColor(tabBtn .. "Accent", accentCol.r, accentCol.g, accentCol.b)
                        WindowSetAlpha(tabBtn .. "Accent", (isGlass and not chromeVis) and 0.65 or 1.0)
                        WindowSetShowing(tabBtn .. "Accent", true)
                    end
                else
                    StyleFlatButton(tabBtn, tabWidth, 24, dispTabName,
                        0, 0, 0, 0.0,
                        0, 0, 0, 0.0,
                        inactTabTxt.r, inactTabTxt.g, inactTabTxt.b, 0.74)
                    if DoesWindowExist(tabBtn .. "Label") then
                        WindowSetFontAlpha(tabBtn .. "Label", (isGlass and not chromeVis) and 0.62 or 0.92)
                    end
                    if DoesWindowExist(tabBtn .. "Accent") then
                        WindowSetShowing(tabBtn .. "Accent", false)
                    end
                end
                if DoesWindowExist(tabBtn .. "Label") then
                    WindowClearAnchors(tabBtn .. "Label")
                    WindowAddAnchor(tabBtn .. "Label", "center", tabBtn, "center", 0, 0)
                end
                lastTabBtn = tabBtn
            else
                WindowSetShowing(tabBtn, false)
            end
        end
    end

    -- Position "+" Add Tab Button right after the last visible tab (hidden when idle in Glass mode)
    local btnAdd = prefix .. "BtnAddTab"
    if DoesWindowExist(btnAdd) then
        local totalTabsCount = 0
        for _, w in pairs(ChatWindow.Windows) do
            if w and w.Tabs then totalTabsCount = totalTabsCount + #w.Tabs end
        end
        if chromeVis and lastTabBtn and totalTabsCount < MAX_TOTAL_TABS and numTabs < MAX_TABS_PER_WINDOW then
            local addX = 5 + numTabs * (tabWidth + 2) + 2
            WindowClearAnchors(btnAdd)
            WindowAddAnchor(btnAdd, "topleft", prefix, "topleft", addX, 4)
            StyleFlatButton(btnAdd, 18, 18, "+", toolBg.r, toolBg.g, toolBg.b, 0.86, toolBdr.r, toolBdr.g, toolBdr.b, 0.85, 215, 225, 240, 0.76)
            WindowSetShowing(btnAdd, true)
        else
            WindowSetShowing(btnAdd, false)
        end
    end
end

----------------------------------------------------------------
-- Integrated Flush Chat Input Bar & Color-Linked Channel Pill
----------------------------------------------------------------
local function GetShortChannelPillText(activeCh)
    if activeCh == SystemData.ChatLogFilters.TELL_SEND and whisperTarget then
        local raw = (Artemis and Artemis.S and Artemis.S(whisperTarget)) or tostring(whisperTarget)
        if string.len(raw) > 8 then raw = string.sub(raw, 1, 8) end
        return raw .. " ▾"
    end
    local f = SystemData and SystemData.ChatLogFilters or {}
    if activeCh == f.SAY          then return "SAY ▾" end
    if activeCh == f.PARTY        then return "PARTY ▾" end
    if activeCh == f.GUILD        then return "GUILD ▾" end
    if activeCh == f.ALLIANCE     then return "ALLY ▾" end
    if activeCh == f.YELL         then return "YELL ▾" end
    if activeCh == f.EMOTE        then return "EMOTE ▾" end
    if activeCh == f.WHISPER      then return "WHISP ▾" end
    if activeCh == f.GLOBAL_CHAT  then return "GCHAT ▾" end
    if activeCh == f.CUSTOM       then return "CHAT ▾" end
    if activeCh == f.GM           then return "GM ▾" end
    return "SAY ▾"
end

function ChatWindow.RefreshInputBarStyle()
    if not DoesWindowExist("ChatWindowContainer") then return end

    local C         = ChatWindow.DARK_CHROME
    local isGlass   = ChatWindow.IsGlassMode()
    local chromeVis = ChatWindow.IsChromeVisible(1)
    local hasFocus  = IsTextInputWindowActive()

    local activeCh = curChannel or prevChannel or SystemData.ChatLogFilters.SAY
    if not ChatSettings.Channels[activeCh] then
        activeCh = SystemData.ChatLogFilters.SAY
    end

    local col = ChatSettings.ChannelColors[activeCh]
             or (ChatSettings.Channels[activeCh] and ChatSettings.Channels[activeCh].defaultColor)
             or { r = 215, g = 215, b = 1 }

    -- BUG-459: Strict diff cache — avoid calling C++ UI/EditBox setters when nothing changed
    local hideChrome = (isGlass and not chromeVis)
    local cr, cg, cb = tonumber(col.r) or 215, tonumber(col.g) or 215, tonumber(col.b) or 1

    -- Flush 1px top divider line between log area and bottom input bar
    if DoesWindowExist("ChatWindowContainerBorder") then
        local br, bg, bb, ba
        if hasFocus then
            br, bg, bb, ba = C.FOCUS_BORDER.r, C.FOCUS_BORDER.g, C.FOCUS_BORDER.b, 0.90
        elseif hideChrome then
            br, bg, bb, ba = C.DIVIDER.r, C.DIVIDER.g, C.DIVIDER.b, 0.0
        else
            br, bg, bb, ba = C.DIVIDER.r, C.DIVIDER.g, C.DIVIDER.b, 0.92
        end
        local borderKey = string.format("%d,%d,%d,%.2f", br, bg, bb, ba)
        if ChatWindow._LastBorderKey ~= borderKey then
            ChatWindow._LastBorderKey = borderKey
            WindowSetTintColor("ChatWindowContainerBorder", br, bg, bb)
            WindowSetAlpha("ChatWindowContainerBorder", ba)
        end
    end
    if DoesWindowExist("ChatWindowContainerBG") then
        local igr, igg, igb = C.INPUT_BG.r, C.INPUT_BG.g, C.INPUT_BG.b
        local iga = hideChrome and 0.0 or (hasFocus and 0.96 or 0.88)
        local bgKey = string.format("%d,%d,%d,%.2f", igr, igg, igb, iga)
        if ChatWindow._LastBgKey ~= bgKey then
            ChatWindow._LastBgKey = bgKey
            WindowSetTintColor("ChatWindowContainerBG", igr, igg, igb)
            WindowSetAlpha("ChatWindowContainerBG", iga)
        end
    end

    -- Unified Color-Linked Channel Pill ([SAY ▾] / [PARTY ▾] / [GUILD ▾] / [ALLY ▾] ...)
    if DoesWindowExist("ChatWindowContainerChannelBtn") then
        local pillText = GetShortChannelPillText(activeCh)
        local pillW = math.max(50, math.min(82, string.len(pillText) * 6 + 14))
        local pillKey = string.format("%s|%d|%d,%d,%d|%d|%d", pillText, pillW, cr, cg, cb, hideChrome and 1 or 0, hasFocus and 1 or 0)
        if ChatWindow._LastPillKey ~= pillKey then
            ChatWindow._LastPillKey = pillKey
            local pillBgR = math.max(12, math.floor(cr * 0.16))
            local pillBgG = math.max(14, math.floor(cg * 0.16))
            local pillBgB = math.max(20, math.floor(cb * 0.16))
            if hideChrome then
                StyleFlatButton("ChatWindowContainerChannelBtn", pillW, 18, pillText,
                    pillBgR, pillBgG, pillBgB, 0.0,
                    cr, cg, cb, 0.0,
                    cr, cg, cb, 0.70)
                if DoesWindowExist("ChatWindowContainerChannelBtnLabel") then
                    WindowSetFontAlpha("ChatWindowContainerChannelBtnLabel", 0.58)
                end
            else
                StyleFlatButton("ChatWindowContainerChannelBtn", pillW, 18, pillText,
                    pillBgR, pillBgG, pillBgB, hasFocus and 0.95 or 0.86,
                    cr, cg, cb, hasFocus and 0.95 or 0.65,
                    cr, cg, cb, 0.72)
            end
        end
    end
    if not ChatWindow._LastChannelLblHidden and DoesWindowExist("ChatWindowContainerChannelLabel") then
        ChatWindow._LastChannelLblHidden = true
        WindowSetShowing("ChatWindowContainerChannelLabel", false)
    end
    if DoesWindowExist("ChatWindowContainerTextInput") then
        if TextEditBoxSetFont then
            -- BUG-117 / BUG-131 / BUG-459: 13pt UMEGOTHIC preserves Japanese cursor accuracy;
            -- NEVER call TextEditBoxSetFont while focused (resets C++ caret/scroll/IME). Defer until focus leaves.
            local inpFont = ChatWindow.ResolveEngineFont("UO_Chat_UMEGOTHIC_13pt", false)
            if hasFocus then
                if ChatWindow._LastInputFont ~= inpFont then
                    ChatWindow._PendingInputFont = inpFont
                else
                    ChatWindow._PendingInputFont = nil
                end
            else
                local wantFont = ChatWindow._PendingInputFont or inpFont
                if ChatWindow._LastInputFont ~= wantFont then
                    local ok = pcall(TextEditBoxSetFont, "ChatWindowContainerTextInput", wantFont)
                    if ok then
                        ChatWindow._LastInputFont = wantFont
                    end
                end
                ChatWindow._PendingInputFont = nil
            end
        end
        local colorKey = string.format("%d,%d,%d", cr, cg, cb)
        if ChatWindow._LastInputColor ~= colorKey then
            ChatWindow._LastInputColor = colorKey
            TextEditBoxSetTextColor("ChatWindowContainerTextInput", cr, cg, cb)
        end
    end
end

function ChatWindow.ApplyTheme()
    ChatWindow.RefreshInputBarStyle()
    ChatWindow.RefreshAllWindows(false)
end

----------------------------------------------------------------
-- Initialization & Shutdown
----------------------------------------------------------------
-- BUG-354: Check whether any EditBox other than ChatWindowContainerTextInput currently holds focus
local function HasAnyOtherEditFocus()
    if not WindowHasFocus then
        return false
    end
    if DoesWindowExist("ChatWindowRenameWindowText") and WindowHasFocus("ChatWindowRenameWindowText") == true then
        return true
    end
    if Artemis and Artemis.UI and type(Artemis.UI.Edits) == "table" then
        for inputName, _ in pairs(Artemis.UI.Edits) do
            if type(inputName) == "string" and DoesWindowExist(inputName) and WindowHasFocus(inputName) == true then
                return true
            end
        end
    end
    return false
end

-- BUG-354: UOSA.exe CEditBox::OnSetFocus (0x8fd925) early-returns if bFocus == bHasFocus,
-- so calling WindowAssignFocus(eb, false) on an initially unfocused EditBox skips DisableIME (0xbd9320).
-- Synchronously pulsing true -> false guarantees ImmAssociateContext(hwnd, NULL) runs on world entry / reloadui.
function ChatWindow.ForceDetachIME()
    if not WindowAssignFocus or not DoesWindowExist("ChatWindowContainerTextInput") then
        return
    end
    pcall(WindowAssignFocus, "ChatWindowContainerTextInput", true)
    pcall(WindowAssignFocus, "ChatWindowContainerTextInput", false)
    ChatWindow._LastInputFocus = false
end

function ChatWindow.Initialize()
    -- BUG-459: Reset input bar diff cache on init/recreate
    ChatWindow._LastInputFont        = nil
    ChatWindow._PendingInputFont     = nil
    ChatWindow._LastInputColor       = nil
    ChatWindow._LastPillKey          = nil
    ChatWindow._LastBorderKey        = nil
    ChatWindow._LastBgKey            = nil
    ChatWindow._LastChannelLblHidden = nil
    ChatSettings.SetupChannelColorDefaults(false)

    -- Restore saved channel colors from DataStore
    if ChatSettings and ChatSettings.Channels then
        for chId, chData in pairs(ChatSettings.Channels) do
            local savedCol = LoadCol("ArtemisChat_Col_" .. tostring(chId), nil)
            if savedCol then
                ChatSettings.ChannelColors[chId] = savedCol
            end
        end
    end

    -- Setup Integrated Chat Input Bar inside ChatWindow's bottom footer
    if not DoesWindowExist("ChatWindowContainer") then
        CreateWindow("ChatWindowContainer", true)
    end
    WindowSetParent("ChatWindowContainer", "ChatWindow")
    WindowClearAnchors("ChatWindowContainer")
    WindowAddAnchor("ChatWindowContainer", "bottomleft", "ChatWindow", "bottomleft", 1, -1)
    WindowAddAnchor("ChatWindowContainer", "bottomright", "ChatWindow", "bottomright", -20, -1)
    WindowSetShowing("ChatWindowContainer", true)
    WindowSetAlpha("ChatWindowContainer", 1.0)
    WindowSetAlpha("ChatWindowContainerTextInput", 1.0)

    -- Create hidden compatibility button in case external scripts query it
    if not DoesWindowExist("ChatWindowInputTextButton") then
        CreateWindowFromTemplate("ChatWindowInputTextButton", "ChatWindowInputTextButton", "Root")
    end
    WindowSetShowing("ChatWindowInputTextButton", false)

    -- Rename Dialog
    if not DoesWindowExist("ChatWindowRenameWindow") then
        CreateWindow("ChatWindowRenameWindow", false)
    end
    LabelSetText("ChatWindowRenameWindowLabel", GetStringFromTid(ChatWindow.TID.RenameTabDesc))
    ButtonSetText("ChatWindowRenameWindowRenameButton", GetStringFromTid(ChatWindow.TID.Rename))
    ButtonSetText("ChatWindowRenameWindowCancelButton", GetStringFromTid(ChatWindow.TID.Cancel))
    WindowSetShowing("ChatWindowRenameWindow", false)

    -- Opacity Dialog
    if not DoesWindowExist("ChatWindowSetOpacityWindow") then
        CreateWindowFromTemplate("ChatWindowSetOpacityWindow", "ChatWindowSetOpacityWindow", "Root")
    end
    LabelSetText("ChatWindowSetOpacityWindowLabelMinAlpha", GetStringFromTid(ChatWindow.TID.FadeOutOpacity))
    LabelSetText("ChatWindowSetOpacityWindowLabelMaxAlpha", GetStringFromTid(ChatWindow.TID.FadeInOpacity))
    ButtonSetText("ChatWindowSetOpacityWindowOKButton", GetStringFromTid(ChatWindow.TID.ChatButtonOk))
    WindowSetShowing("ChatWindowSetOpacityWindow", false)
    WindowUtils.SetWindowTitle("ChatWindowSetOpacityWindow", GetStringFromTid(ChatWindow.TID.Opacity))
    if Interface and Interface.OnCloseCallBack then
        Interface.OnCloseCallBack["ChatWindowSetOpacityWindow"] = ChatWindow.CloseSetOpacityWindow
    end

    -- Legacy context menu items (kept for compatibility)
    if not DoesWindowExist("ChatWindowContextAutoHide") then
        CreateWindowFromTemplate("ChatWindowContextAutoHide", "ChatContextMenuItemCheckBox", "Root")
        LabelSetText("ChatWindowContextAutoHideLabel", GetStringFromTid(ChatWindow.TID.AutoHide))
        WindowRegisterCoreEventHandler("ChatWindowContextAutoHide", "OnLButtonUp", "ChatWindow.ToggleAutoHide")
        WindowSetShowing("ChatWindowContextAutoHide", false)
    end
    if not DoesWindowExist("ChatWindowContextShowTimestamp") then
        CreateWindowFromTemplate("ChatWindowContextShowTimestamp", "ChatContextMenuItemCheckBox", "Root")
        LabelSetText("ChatWindowContextShowTimestampLabel", GetStringFromTid(ChatWindow.TID.ShowTimestamp))
        WindowRegisterCoreEventHandler("ChatWindowContextShowTimestamp", "OnLButtonUp", "ChatWindow.ToggleTimestamp")
        WindowSetShowing("ChatWindowContextShowTimestamp", false)
    end
    if not DoesWindowExist("ChatWindowTabMenuDivider") then
        CreateWindowFromTemplate("ChatWindowTabMenuDivider", "ChatContextMenuItemDivider", "Root")
        WindowSetShowing("ChatWindowTabMenuDivider", false)
    end

    -- Initialize Channel Selection Popup
    ChatWindow.InitializeChannelMenuSelectionWindow()

    -- Load Windows & Tabs Settings
    ChatWindow.LoadSettings()

    -- Register Event Handlers
    WindowRegisterEventHandler("ChatWindow", SystemData.Events.CHAT_ENTER_START,       "ChatWindow.OnEnterChatText")
    WindowRegisterEventHandler("ChatWindow", SystemData.Events.TEXT_ARRIVED,           "ChatWindow.UpdateNewTextAlert")
    WindowRegisterEventHandler("ChatWindow", SystemData.Events.USER_SETTINGS_UPDATED,  "ChatWindow.ResetScrollLimits")
    WindowRegisterEventHandler("ChatWindow", SystemData.Events.L_BUTTON_DOWN_PROCESSED,"ChatWindow.OnLButtonDownProcessed")
    WindowRegisterEventHandler("ChatWindow", SystemData.Events.L_BUTTON_UP_PROCESSED,  "ChatWindow.OnGlobalLButtonUp")
    WindowRegisterEventHandler("ChatWindow", SystemData.Events.R_BUTTON_DOWN_PROCESSED,"ChatWindow.OnRButtonDownProcessed")
    WindowRegisterEventHandler("ChatWindow", SystemData.Events.GHAT_ROSTER_UPDATE,     "ChatWindow.OnGChatRosterUpdate")

    -- Restore input history
    if GameData and GameData.ChatData and GameData.ChatData.history then
        TextEditBoxSetHistory("ChatWindowContainerTextInput", GameData.ChatData.history)
    end

    -- Initialize default channel to SAY
    curChannel  = SystemData.ChatLogFilters.SAY
    prevChannel = SystemData.ChatLogFilters.SAY
    ChatWindow.SwitchToChatChannel(curChannel, ChatSettings.Channels[curChannel].labelText, L"")
    ChatWindow.ForceDetachIME()
    ChatWindow._PostLoginImeDetachTimer = 0.60
    ChatWindow.RefreshInputBarStyle()

    -- Sync existing "Chat" TextLog entries and render all windows
    ChatWindow.SyncLogEntries()
    ChatWindow.RefreshAllWindows(true)
    ChatWindow.LockWindow(ChatWindow.windowLocked)

    -- Register module options in Artemis.Settings if available
    if Artemis and Artemis.Settings and Artemis.Settings.RegisterModule then
        Artemis.Settings.RegisterModule("ChatLog", {
            title = "チャット・システムログ",
            order = 4,
        }, {
            {
                key      = "ShowTimestamp",
                label    = "タイムスタンプ表示 ([HH:MM:SS])",
                desc     = "チャット・システムログの先頭に時刻を表示します",
                type     = "boolean",
                default  = (ChatWindow.Windows[1] and ChatWindow.Windows[1].showTimestamp) or false,
                onChange = function(val)
                    for _, w in pairs(ChatWindow.Windows) do
                        if w then w.showTimestamp = (val == true) end
                    end
                    ChatWindow.RefreshAllWindows(false)
                    ChatWindow.SaveSettings()
                end,
            },
            {
                key      = "WindowLocked",
                label    = "チャットウィンドウ位置固定 (ピン留め)",
                desc     = "誤ドラッグによるチャットウィンドウの移動を防止します",
                type     = "boolean",
                default  = ChatWindow.windowLocked == true,
                onChange = function(val)
                    ChatWindow.LockWindow(val == true)
                    ChatWindow.SaveSettings()
                end,
            },
            {
                key      = "WindowSizeLocked",
                label    = "チャットウィンドウサイズ固定",
                desc     = "右下のリサイズグリップを非表示にし、誤操作によるサイズ変更を防止します",
                type     = "boolean",
                default  = ChatWindow.sizeLocked == true,
                onChange = function(val)
                    ChatWindow.LockWindowSize(val == true)
                    ChatWindow.SaveSettings()
                end,
            },
            {
                key      = "AutoHideFrame",
                label    = "マウスアウト時の背景自動フェード",
                desc     = "マウスが離れた際に枠と背景を最小透過度へフェードします（文字は常時くっきり表示）",
                type     = "boolean",
                default  = ChatWindow.autohide == true,
                onChange = function(val)
                    ChatWindow.autohide = (val == true)
                    ChatWindow.RefreshAllWindows(false)
                    ChatWindow.SaveSettings()
                end,
            },
        })
    end
end

function ChatWindow.EnsureVisibleAfterBoot()
    if not DoesWindowExist("ChatWindow") then
        CreateWindow("ChatWindow", true)
    end
    if not DoesWindowExist("ChatFiltersWindow") then
        CreateWindow("ChatFiltersWindow", false)
    end
    if not DoesWindowExist("ChatOptionsWindow") then
        CreateWindow("ChatOptionsWindow", false)
    end
    WindowSetShowing("ChatWindow", true)
    WindowSetAlpha("ChatWindow", 1.0)
    -- Re-apply topleft anchor after boot so legacy ModSettings.xml bottomleft anchors cannot override it
    if ChatWindow.ApplySavedGeometryForWindow then
        ChatWindow.ApplySavedGeometryForWindow(1, "ChatWindow", 8, -115, 500, 225)
        if ChatWindow.Windows and ChatWindow.Windows[2] and ChatWindow.Windows[2].wndName and DoesWindowExist(ChatWindow.Windows[2].wndName) then
            ChatWindow.ApplySavedGeometryForWindow(2, ChatWindow.Windows[2].wndName, 516, -115, 460, 225)
        end
    end
    if DoesWindowExist("ChatWindowContainer") then
        WindowSetParent("ChatWindowContainer", "ChatWindow")
        WindowClearAnchors("ChatWindowContainer")
        WindowAddAnchor("ChatWindowContainer", "bottomleft", "ChatWindow", "bottomleft", 1, -1)
        WindowAddAnchor("ChatWindowContainer", "bottomright", "ChatWindow", "bottomright", -20, -1)
        WindowSetShowing("ChatWindowContainer", true)
        WindowSetAlpha("ChatWindowContainer", 1.0)
    end
    ChatWindow.RefreshInputBarStyle()
    ChatWindow.RefreshAllWindows(true)
    if BuffDebuff and BuffDebuff.RestoreStateFromSettings then
        pcall(BuffDebuff.RestoreStateFromSettings)
    end
end

function ChatWindow.Shutdown()
    ChatWindow._LastInputFont        = nil
    ChatWindow._PendingInputFont     = nil
    ChatWindow._LastInputColor       = nil
    ChatWindow._LastPillKey          = nil
    ChatWindow._LastBorderKey        = nil
    ChatWindow._LastBgKey            = nil
    ChatWindow._LastChannelLblHidden = nil
    if ChatWindow.CancelTabDrag then
        ChatWindow.CancelTabDrag()
    end
    ChatWindow.SaveSettings()
    if GameData and GameData.ChatData and DoesWindowExist("ChatWindowContainerTextInput") then
        GameData.ChatData.history = TextEditBoxGetHistory("ChatWindowContainerTextInput")
    end
end

----------------------------------------------------------------
-- Settings Load & Save
----------------------------------------------------------------
local function GetActualScreenResolution()
    if Artemis and Artemis.ControlBar and Artemis.ControlBar.GetScreenResolution then
        local sw, sh = Artemis.ControlBar.GetScreenResolution()
        if type(sw) == "number" and type(sh) == "number" and sw >= 300 and sh >= 200 then
            return sw, sh
        end
    end
    local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 0
    local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 0
    if (sw < 300 or sh < 200) and GetScreenResolution then
        local gx, gy = GetScreenResolution()
        if type(gx) == "table" then
            sw = tonumber(gx.x or gx.width or gx[1]) or sw
            sh = tonumber(gx.y or gx.height or gx[2]) or sh
        else
            sw = tonumber(gx) or sw
            sh = tonumber(gy) or sh
        end
    end
    local screenX = math.max(800, sw >= 300 and sw or 1920)
    local screenY = math.max(600, sh >= 200 and sh or 1080)
    return screenX, screenY
end

local function GetSavedGeometrySignature()
    return table.concat({
        tostring(LoadNum("ArtemisChat_TabCount", -1)),
        tostring(LoadNum("ArtemisChat_Wnd1_X", -9999)),
        tostring(LoadNum("ArtemisChat_Wnd1_Y", -9999)),
        tostring(LoadNum("ArtemisChat_Wnd1_W", -1)),
        tostring(LoadNum("ArtemisChat_Wnd1_H", -1)),
        tostring(LoadNum("ArtemisChat_Wnd2_X", -9999)),
        tostring(LoadNum("ArtemisChat_Wnd2_Y", -9999)),
        tostring(LoadNum("ArtemisChat_Tab2_Wnd", 1)),
    }, "|")
end

local function ApplySavedWindowGeometry(wndNum, wndName, defX, defY, defW, defH)
    local screenX, screenY = GetActualScreenResolution()

    local w = LoadNum("ArtemisChat_Wnd" .. wndNum .. "_W", defW)
    local h = LoadNum("ArtemisChat_Wnd" .. wndNum .. "_H", defH)
    w = math.max(MIN_WINDOW_WIDTH, math.min(screenX - 40, w))
    h = math.max(MIN_WINDOW_HEIGHT, math.min(screenY - 40, h))
    WindowSetDimensions(wndName, w, h)

    local scale = WindowGetScale(wndName) or 1.0
    if scale <= 0 then scale = 1.0 end

    local x = LoadNum("ArtemisChat_Wnd" .. wndNum .. "_X", -9999)
    local y = LoadNum("ArtemisChat_Wnd" .. wndNum .. "_Y", -9999)
    if x > -9000 and y > -9000 then
        if wndNum == 1 then
            ChatWindow._SynthesizedDefaultPosThisBoot = false
        end
        -- Preserve valid edge positions (including x = 0 / -1 border snap and y = 0)
        x = math.max(-16, math.min(math.max(0, screenX - 60), x))
        y = math.max(-8, math.min(math.max(0, screenY - 50), y))
    else
        if wndNum == 1 then
            ChatWindow._SynthesizedDefaultPosThisBoot = true
        end
        x = tonumber(defX) or 8
        if defY and defY < 0 then
            y = math.max(40, screenY - h + defY)
        else
            y = tonumber(defY) or math.max(40, screenY - h - 115)
        end
    end

    local topX = math.floor(x / scale + 0.5)
    local topY = math.floor(y / scale + 0.5)
    local wnd = ChatWindow.Windows and ChatWindow.Windows[wndNum]
    if wnd then
        wnd.savedW   = w
        wnd.savedH   = h
        wnd.savedX   = x
        wnd.savedY   = y
        wnd.lastTopX = topX
        wnd.lastTopY = topY
    end

    -- Always anchor to "topleft" of Root so resizing from bottom-right only extends downward/rightward!
    ChatWindow._AnchorsReady = false
    WindowClearAnchors(wndName)
    WindowAddAnchor(wndName, "topleft", "Root", "topleft", topX, topY)
end
ChatWindow.ApplySavedGeometryForWindow = ApplySavedWindowGeometry

function ChatWindow.LoadSettings()
    -- Destroy any existing secondary windows on reload
    for idxW = #ChatWindow.Windows, 2, -1 do
        local w = ChatWindow.Windows[idxW]
        if w and w.wndName and DoesWindowExist(w.wndName) then
            DestroyWindow(w.wndName)
        end
        ChatWindow.Windows[idxW] = nil
    end

    ChatWindow.TabByLogDisplay = {}
    ChatWindow.windowLocked = LoadBool("ArtemisChat_Locked", false)
    ChatWindow.sizeLocked   = LoadBool("ArtemisChat_SizeLocked", false)
    ChatWindow.autohide     = LoadBool("ArtemisChat_AutoHide", false)
    local savedStyle        = LoadStr(ChatWindow.STYLE_SAVE_KEY, "standard")
    ChatWindow.styleMode    = (savedStyle == "glass") and "glass" or "standard"

    local fontScaleMigrated = LoadBool("ArtemisChat_FontScaleV2", false)
    local defaultFont = LoadStr("ArtemisChat_DefaultFont", "UO_Chat_UMEGOTHIC_13pt")
    if not fontScaleMigrated or string.find(tostring(defaultFont), "21pt", 1, true) or defaultFont == "UO_Chat_UMEGOTHIC_18pt" or defaultFont == "UO_Chat_UMEGOTHIC_15pt" then
        defaultFont = "UO_Chat_UMEGOTHIC_13pt"
        SaveStr("ArtemisChat_DefaultFont", defaultFont)
    end

    local wnd1 = InitWindowStruct(1, "ChatWindow")
    WindowSetId("ChatWindow", 1)
    ApplySavedWindowGeometry(1, "ChatWindow", 8, -115, 500, 225)

    local totalTabs = math.max(2, math.min(MAX_TOTAL_TABS, LoadNum("ArtemisChat_TabCount", 2)))
    local allTabs = {}

    for tId = 1, totalTabs do
        local isSys     = (tId == 1)
        local isJournal = (tId == 2)
        local defTitle  = isSys and W("システム") or (isJournal and W("ログ") or W("タブ" .. tId))
        local defLog    = isJournal and "Journal" or "Chat"
        local savedName = LoadWStr("ArtemisChat_Tab" .. tId .. "_Name", defTitle)
        if isSys or isJournal then
            savedName = ResolveTabDisplayName(tId, savedName)
        end
        local savedFont = LoadStr("ArtemisChat_Tab" .. tId .. "_Font", defaultFont)

        -- Remove discontinued 21pt and step down old default on first V2 migration
        if string.find(tostring(savedFont), "21pt", 1, true) or savedFont == "Runic" then
            if string.find(tostring(savedFont), "ArialUni", 1, true) then
                savedFont = "UO_Chat_ArialUni_13pt"
            else
                savedFont = "UO_Chat_UMEGOTHIC_13pt"
            end
            SaveStr("ArtemisChat_Tab" .. tId .. "_Font", savedFont)
        elseif not fontScaleMigrated then
            if string.find(tostring(savedFont), "ArialUni", 1, true) then
                savedFont = "UO_Chat_ArialUni_13pt"
            else
                savedFont = "UO_Chat_UMEGOTHIC_13pt"
            end
            SaveStr("ArtemisChat_Tab" .. tId .. "_Font", savedFont)
        end

        local filters = BuildDefaultFilters(isJournal)
        local gmFilterId = SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.GM
        if ChatSettings and ChatSettings.Channels then
            for chId, _ in pairs(ChatSettings.Channels) do
                if gmFilterId and chId == gmFilterId then
                    filters[chId] = true
                else
                    local fKey = "ArtemisChat_Tab" .. tId .. "_F_" .. tostring(chId)
                    filters[chId] = LoadBool(fKey, filters[chId])
                end
            end
        end

        local tab = CreateTabData(tId, savedName, defLog, savedFont, filters)
        local targetWnd = LoadNum("ArtemisChat_Tab" .. tId .. "_Wnd", 1)
        tab.wndNum = (targetWnd >= 2) and 2 or 1
        table.insert(allTabs, tab)
    end

    -- Ensure Window 1 has at least 1 tab
    local wnd1HasTab = false
    for _, tab in ipairs(allTabs) do
        if tab.wndNum == 1 then
            wnd1HasTab = true
            break
        end
    end
    if not wnd1HasTab and allTabs[1] then
        allTabs[1].wndNum = 1
    end

    -- Assign tabs to Window 1 and (if any tab is separated) Window 2
    for _, tab in ipairs(allTabs) do
        if tab.wndNum == 1 then
            table.insert(wnd1.Tabs, tab)
        else
            local wnd2 = ChatWindow.Windows[2]
            if not wnd2 then
                local wndName2 = "ChatWindow2"
                if not DoesWindowExist(wndName2) then
                    CreateWindowFromTemplate(wndName2, "ChatWindowTemplate", "Root")
                end
                WindowSetId(wndName2, 2)
                wnd2 = InitWindowStruct(2, wndName2)
                ApplySavedWindowGeometry(2, wndName2, 516, -115, 460, 225)
            end
            tab.wndNum = 2
            table.insert(wnd2.Tabs, tab)
        end
    end

    for idxW, wnd in pairs(ChatWindow.Windows) do
        wnd.numTabs   = #wnd.Tabs
        local savedAct = LoadNum("ArtemisChat_Wnd" .. idxW .. "_ActiveTab", 1)
        wnd.activeTab = math.max(1, math.min(#wnd.Tabs, savedAct))
    end

    SaveBool("ArtemisChat_FontScaleV2", true)
    ChatWindow._LoadedSignature      = GetSavedGeometrySignature()
    ChatWindow._SettingsLoaded       = true
    ChatWindow._UserModifiedGeometry = false
    ChatWindow._AnchorsReady         = false
    fDirtyDelay = ChatWindow.SAVE_DELAY
    bDirty = false
end

function ChatWindow.OnCharacterSettingsUpdated()
    if ChatWindow._UserModifiedGeometry then
        return
    end
    local curSig = GetSavedGeometrySignature()
    if not ChatWindow._SettingsLoaded or curSig ~= ChatWindow._LoadedSignature then
        ChatWindow.LoadSettings()
        ChatWindow.RefreshInputBarStyle()
        ChatWindow.RefreshAllWindows(true)
        ChatWindow.LockWindow(ChatWindow.windowLocked)
    else
        ApplySavedWindowGeometry(1, "ChatWindow", 8, -115, 500, 225)
        if ChatWindow.Windows and ChatWindow.Windows[2] and ChatWindow.Windows[2].wndName and DoesWindowExist(ChatWindow.Windows[2].wndName) then
            ApplySavedWindowGeometry(2, ChatWindow.Windows[2].wndName, 516, -115, 460, 225)
        end
    end
end

function ChatWindow.SaveSettings()
    bDirty = false
    if not ChatWindow._SettingsLoaded then
        return
    end
    -- [BUG-403] Never flush synthesized default coordinates before initial profile check completes
    local initDone = (not Artemis or not Artemis.LayoutTemplates) or (Artemis.LayoutTemplates._InitialProfileCheckedThisBoot == true)
    if not initDone and ChatWindow._SynthesizedDefaultPosThisBoot and not (Interface and Interface.IsShuttingDown) then
        return
    end

    SaveBool("ArtemisChat_Locked", ChatWindow.windowLocked == true)
    SaveBool("ArtemisChat_SizeLocked", ChatWindow.sizeLocked == true)
    SaveBool("ArtemisChat_AutoHide", ChatWindow.autohide == true)
    SaveStr(ChatWindow.STYLE_SAVE_KEY, ChatWindow.GetStyleMode())

    local orderedTabs = {}
    for idxW, wnd in ipairs(ChatWindow.Windows) do
        if wnd and wnd.wndName and DoesWindowExist(wnd.wndName) then
            local w, h = WindowGetDimensions(wnd.wndName)
            local x, y
            if WindowGetScreenPosition then
                local sx, sy = WindowGetScreenPosition(wnd.wndName)
                sx = tonumber(sx)
                sy = tonumber(sy)
                if sx ~= nil and sy ~= nil and (ChatWindow._AnchorsReady or sx ~= 0 or sy ~= 0) then
                    x = math.floor(sx + 0.5)
                    y = math.floor(sy + 0.5)
                    local scale = WindowGetScale(wnd.wndName) or 1.0
                    if scale <= 0 then scale = 1.0 end
                    wnd.lastTopX = math.floor(x / scale + 0.5)
                    wnd.lastTopY = math.floor(y / scale + 0.5)
                end
            end
            if type(w) ~= "number" or w <= 0 then w = wnd.savedW or 500 end
            if type(h) ~= "number" or h <= 0 then h = wnd.savedH or 225 end
            if type(x) ~= "number" then x = (wnd.savedX ~= nil) and wnd.savedX or 8 end
            if type(y) ~= "number" then y = (wnd.savedY ~= nil) and wnd.savedY or 700 end

            wnd.savedW = w
            wnd.savedH = h
            wnd.savedX = x
            wnd.savedY = y

            SaveNum("ArtemisChat_Wnd" .. idxW .. "_W", w)
            SaveNum("ArtemisChat_Wnd" .. idxW .. "_H", h)
            SaveNum("ArtemisChat_Wnd" .. idxW .. "_X", x)
            SaveNum("ArtemisChat_Wnd" .. idxW .. "_Y", y)
            SaveBool("ArtemisChat_Wnd" .. idxW .. "_TS", wnd.showTimestamp == true)
            SaveNum("ArtemisChat_Wnd" .. idxW .. "_MinAlpha", wnd.windowMinAlpha or 0.0)
            SaveNum("ArtemisChat_Wnd" .. idxW .. "_MaxAlpha", wnd.windowMaxAlpha or DEFAULT_WINDOW_MAX_ALPHA)
            SaveNum("ArtemisChat_Wnd" .. idxW .. "_ActiveTab", wnd.activeTab or 1)

            if wnd.Tabs then
                for _, tab in ipairs(wnd.Tabs) do
                    tab.wndNum = idxW
                    table.insert(orderedTabs, tab)
                end
            end
        end
    end

    table.sort(orderedTabs, function(a, b)
        return (a.tabId or 99) < (b.tabId or 99)
    end)

    SaveNum("ArtemisChat_TabCount", #orderedTabs)
    for idx, tab in ipairs(orderedTabs) do
        tab.tabId = idx
        SaveWStr("ArtemisChat_Tab" .. idx .. "_Name", tab.labelName)
        SaveStr("ArtemisChat_Tab" .. idx .. "_Font", tab.font or "UO_Chat_UMEGOTHIC_13pt")
        SaveNum("ArtemisChat_Tab" .. idx .. "_Wnd", tab.wndNum or 1)
        if tab.Filters and ChatSettings and ChatSettings.Channels then
            for chId, _ in pairs(ChatSettings.Channels) do
                SaveBool("ArtemisChat_Tab" .. idx .. "_F_" .. tostring(chId), tab.Filters[chId] == true)
            end
        end
    end
end

----------------------------------------------------------------
-- Tab Switching, Separation (分離), Merging (結合), Add/Rename/Remove
----------------------------------------------------------------
function ChatWindow.ShowTab(wndNum, tabNum)
    local wnd = ChatWindow.Windows[wndNum]
    if not wnd or not wnd.Tabs then return end
    tabNum = math.max(1, math.min(#wnd.Tabs, tonumber(tabNum) or 1))
    wnd.activeTab = tabNum
    ChatWindow.activeWindow = wndNum
    ChatWindow.UpdateWindowChrome(wndNum)
    ChatWindow.RenderWindow(wndNum, true)
    bDirty = true
    if ChatFiltersWindow and ChatFiltersWindow.TabChanged then
        ChatFiltersWindow.TabChanged()
    end
end

function ChatWindow.OnSelectTab()
    if ChatWindow._TabDrag then
        local wasActive = (ChatWindow._TabDrag.active == true)
        ChatWindow.FinishTabDrag(false)
        if wasActive then
            return
        end
    end
    if ChatWindow._SuppressTabClickOnce then
        ChatWindow._SuppressTabClickOnce = false
        return
    end
    local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not btnName then return end
    local wndNum = FindWindowIndexFromChild(btnName) or 1
    local tabIdx = WindowGetId(btnName) or 1
    ChatWindow.ShowTab(wndNum, tabIdx)
end

----------------------------------------------------------------
-- Tab Drag-to-Separate & Drag-to-ReMerge (BUG-062)
-- (Zero overhead when idle; disabled while windowLocked == true)
----------------------------------------------------------------
local TAB_DRAG_GHOST = "ArtemisChatTabDragGhost"
local TAB_DRAG_THRESHOLD = 12

local function EnsureTabDragGhost()
    if not DoesWindowExist(TAB_DRAG_GHOST) then
        CreateWindowFromTemplate(TAB_DRAG_GHOST, TAB_DRAG_GHOST, "Root")
    end
    return DoesWindowExist(TAB_DRAG_GHOST)
end

local function HideTabDragGhost()
    if DoesWindowExist(TAB_DRAG_GHOST) then
        WindowSetShowing(TAB_DRAG_GHOST, false)
    end
end

local function RestoreChatWindowsMovable()
    local unlocked = (ChatWindow.windowLocked ~= true) and not (Artemis and Artemis.UILock)
    for _, wnd in pairs(ChatWindow.Windows) do
        if wnd and wnd.wndName and DoesWindowExist(wnd.wndName) then
            WindowSetMoving(wnd.wndName, false)
            WindowSetMovable(wnd.wndName, unlocked)
        end
    end
end

local function IsPointInsideWindow(wndName, px, py, pad)
    if not wndName or not DoesWindowExist(wndName) then return false end
    local sx, sy = WindowGetScreenPosition(wndName)
    local ww, wh = WindowGetDimensions(wndName)
    local sc = WindowGetScale(wndName) or 1.0
    if sc <= 0 then sc = 1.0 end
    if type(sx) ~= "number" or type(sy) ~= "number" or type(ww) ~= "number" or type(wh) ~= "number" then
        return false
    end
    local p = tonumber(pad) or 0
    local x1 = sx - p
    local y1 = sy - p
    local x2 = sx + (ww * sc) + p
    local y2 = sy + (wh * sc) + p
    return (px >= x1 and px <= x2 and py >= y1 and py <= y2)
end

function ChatWindow.CancelTabDrag()
    if ChatWindow._TabDrag then
        ChatWindow._TabDrag = nil
        HideTabDragGhost()
        RestoreChatWindowsMovable()
    end
end

function ChatWindow.OnTabLButtonDown()
    if isResizingWndIdx then return end
    if ChatWindow.windowLocked == true or (Artemis and Artemis.UILock) then
        return
    end
    local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not btnName then return end
    local wndNum = FindWindowIndexFromChild(btnName) or 1
    local tabIdx = WindowGetId(btnName) or 1
    local wnd = ChatWindow.Windows[wndNum]
    local tab = wnd and wnd.Tabs and wnd.Tabs[tabIdx]
    if not wnd or not tab then return end

    -- Lock parent window movability while evaluating tab drag so the whole window does not move
    if wnd.wndName and DoesWindowExist(wnd.wndName) then
        WindowSetMoving(wnd.wndName, false)
        WindowSetMovable(wnd.wndName, false)
    end

    local mx = (SystemData and SystemData.MousePosition and SystemData.MousePosition.x) or 0
    local my = (SystemData and SystemData.MousePosition and SystemData.MousePosition.y) or 0
    ChatWindow._TabDrag = {
        wndNum  = wndNum,
        tabIdx  = tabIdx,
        tabName = tab.labelName or W("タブ"),
        startX  = mx,
        startY  = my,
        active  = false,
        action  = "none",
    }
end

function ChatWindow.UpdateTabDrag()
    local drag = ChatWindow._TabDrag
    if not drag then return end
    if ChatWindow.windowLocked == true or (Artemis and Artemis.UILock) then
        ChatWindow.CancelTabDrag()
        return
    end
    local wnd = ChatWindow.Windows[drag.wndNum]
    if not wnd or not wnd.wndName or not DoesWindowExist(wnd.wndName) then
        ChatWindow.CancelTabDrag()
        return
    end

    WindowSetMoving(wnd.wndName, false)
    WindowSetMovable(wnd.wndName, false)

    local mx = (SystemData and SystemData.MousePosition and SystemData.MousePosition.x) or drag.startX
    local my = (SystemData and SystemData.MousePosition and SystemData.MousePosition.y) or drag.startY
    local dx = mx - drag.startX
    local dy = my - drag.startY
    if not drag.active then
        if (dx * dx + dy * dy) < (TAB_DRAG_THRESHOLD * TAB_DRAG_THRESHOLD) then
            return
        end
        drag.active = true
        ChatWindow.HideTooltip()
    end

    -- Determine drop action
    local action = "none"
    local hintText = ""
    if drag.wndNum == 1 then
        if wnd.Tabs and #wnd.Tabs >= 2 then
            local outsideWin = not IsPointInsideWindow("ChatWindow", mx, my, 4)
            local sx, sy = WindowGetScreenPosition("ChatWindow")
            local sc = WindowGetScale("ChatWindow") or 1.0
            local outsideHeader = (type(sy) == "number") and (my < sy - 18 or my > sy + (28 * sc) + 20)
            if outsideWin or outsideHeader then
                action = "separate"
                hintText = "離して別ウィンドウへ分離"
            else
                hintText = "窓の外へドラッグして分離"
            end
        else
            hintText = "最後の1タブは分離できません"
        end
    else
        if IsPointInsideWindow("ChatWindow", mx, my, 12) then
            action = "merge"
            hintText = "ドロップしてメインへ結合"
        else
            hintText = "メイン窓へドロップして結合"
        end
    end
    drag.action = action

    if EnsureTabDragGhost() then
        local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
        local bgCol  = T.HeaderBG         or { r = 18, g = 24, b = 36 }
        local bdrCol = (action == "separate" or action == "merge")
            and (T.BtnPrimaryBorder or { r = 95, g = 185, b = 255 })
            or  (T.WindowBorder     or { r = 82, g = 100, b = 128 })
        local accCol = (action == "merge")
            and { r = 95, g = 230, b = 155 }
            or  (T.WindowAccent or { r = 240, g = 198, b = 82 })

        if DoesWindowExist(TAB_DRAG_GHOST .. "Border") then
            WindowSetTintColor(TAB_DRAG_GHOST .. "Border", bdrCol.r, bdrCol.g, bdrCol.b)
            WindowSetAlpha(TAB_DRAG_GHOST .. "Border", 0.98)
        end
        if DoesWindowExist(TAB_DRAG_GHOST .. "BG") then
            WindowSetTintColor(TAB_DRAG_GHOST .. "BG", bgCol.r, bgCol.g, bgCol.b)
            WindowSetAlpha(TAB_DRAG_GHOST .. "BG", 0.94)
        end
        if DoesWindowExist(TAB_DRAG_GHOST .. "Accent") then
            WindowSetTintColor(TAB_DRAG_GHOST .. "Accent", accCol.r, accCol.g, accCol.b)
            WindowSetAlpha(TAB_DRAG_GHOST .. "Accent", 1.0)
        end
        if DoesWindowExist(TAB_DRAG_GHOST .. "Title") then
            LabelSetText(TAB_DRAG_GHOST .. "Title", drag.tabName)
            LabelSetTextColor(TAB_DRAG_GHOST .. "Title", 255, 245, 205)
        end
        if DoesWindowExist(TAB_DRAG_GHOST .. "Hint") then
            LabelSetText(TAB_DRAG_GHOST .. "Hint", W(hintText))
            if action == "separate" then
                LabelSetTextColor(TAB_DRAG_GHOST .. "Hint", 135, 215, 255)
            elseif action == "merge" then
                LabelSetTextColor(TAB_DRAG_GHOST .. "Hint", 130, 240, 175)
            else
                LabelSetTextColor(TAB_DRAG_GHOST .. "Hint", 180, 192, 210)
            end
        end

        local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or WindowGetScale(TAB_DRAG_GHOST) or 1.0
        if uiScale <= 0 then uiScale = 1.0 end
        local gx = math.floor((mx + 14) / uiScale + 0.5)
        local gy = math.floor((my - 10) / uiScale + 0.5)
        WindowClearAnchors(TAB_DRAG_GHOST)
        WindowAddAnchor(TAB_DRAG_GHOST, "topleft", "Root", "topleft", gx, gy)
        WindowSetShowing(TAB_DRAG_GHOST, true)
    end
end

function ChatWindow.FinishTabDrag(cancelled)
    local drag = ChatWindow._TabDrag
    if not drag then return end
    ChatWindow._TabDrag = nil
    HideTabDragGhost()
    RestoreChatWindowsMovable()

    if cancelled or not drag.active then
        return
    end

    local mx = (SystemData and SystemData.MousePosition and SystemData.MousePosition.x) or drag.startX
    local my = (SystemData and SystemData.MousePosition and SystemData.MousePosition.y) or drag.startY
    ChatWindow._SuppressTabClickOnce = true

    if drag.action == "separate" then
        ChatWindow.SeparateActiveTab(drag.wndNum, drag.tabIdx, mx, my)
    elseif drag.action == "merge" then
        ChatWindow.MoveTabToMainWindow(drag.wndNum, drag.tabIdx)
    end
end

function ChatWindow.MoveTabToMainWindow(sourceWndNum, tabIdx)
    sourceWndNum = tonumber(sourceWndNum) or 2
    if sourceWndNum <= 1 then return end
    local wndSrc  = ChatWindow.Windows[sourceWndNum]
    local wndMain = ChatWindow.Windows[1]
    if not wndSrc or not wndMain or not wndSrc.Tabs or #wndSrc.Tabs == 0 then return end

    if #wndSrc.Tabs <= 1 then
        ChatWindow.MergeSecondaryWindow(sourceWndNum)
        return
    end

    tabIdx = tonumber(tabIdx) or wndSrc.activeTab or 1
    if tabIdx < 1 or tabIdx > #wndSrc.Tabs then tabIdx = 1 end

    local movingTab = table.remove(wndSrc.Tabs, tabIdx)
    if not movingTab then return end
    movingTab.wndNum = 1
    table.insert(wndMain.Tabs, movingTab)
    wndMain.numTabs   = #wndMain.Tabs
    wndMain.activeTab = #wndMain.Tabs

    wndSrc.numTabs   = #wndSrc.Tabs
    wndSrc.activeTab = math.max(1, math.min(#wndSrc.Tabs, wndSrc.activeTab or 1))

    ChatWindow.activeWindow = 1
    ChatWindow._UserModifiedGeometry = true
    ChatWindow.RefreshAllWindows(true)
    ChatWindow.SaveSettings()
    if ChatFiltersWindow and ChatFiltersWindow.TabChanged then
        ChatFiltersWindow.TabChanged()
    end
end

function ChatWindow.SeparateActiveTab(wndNum, tabIdx, dropX, dropY)
    wndNum = tonumber(wndNum) or ChatWindow.activeWindow or 1
    local wnd = ChatWindow.Windows[wndNum]
    if not wnd or not wnd.Tabs or #wnd.Tabs < 2 then
        return
    end
    tabIdx = tonumber(tabIdx) or wnd.activeTab or #wnd.Tabs
    if tabIdx < 1 or tabIdx > #wnd.Tabs then
        tabIdx = #wnd.Tabs
    end

    local movingTab = table.remove(wnd.Tabs, tabIdx)
    if not movingTab then return end
    wnd.numTabs = #wnd.Tabs
    if wnd.activeTab > #wnd.Tabs then
        wnd.activeTab = math.max(1, #wnd.Tabs)
    end

    -- Create or reuse Window 2 ("ChatWindow2")
    local wnd2 = ChatWindow.Windows[2]
    if not wnd2 or not DoesWindowExist(wnd2.wndName) then
        local wndName2 = "ChatWindow2"
        if not DoesWindowExist(wndName2) then
            CreateWindowFromTemplate(wndName2, "ChatWindowTemplate", "Root")
        end
        WindowSetId(wndName2, 2)
        wnd2 = InitWindowStruct(2, wndName2)
        wnd2.showTimestamp  = wnd.showTimestamp
        wnd2.windowMinAlpha = wnd.windowMinAlpha
        wnd2.windowMaxAlpha = wnd.windowMaxAlpha

        -- Position at drag drop coordinates if provided; otherwise saved or next to Window 1
        local savedX = LoadNum("ArtemisChat_Wnd2_X", -9999)
        if type(dropX) == "number" and type(dropY) == "number" then
            local _, h1 = WindowGetDimensions(wnd.wndName)
            local w2 = LoadNum("ArtemisChat_Wnd2_W", 460)
            local h2 = LoadNum("ArtemisChat_Wnd2_H", tonumber(h1) or 225)
            local screenX, screenY = GetActualScreenResolution()
            w2 = math.max(MIN_WINDOW_WIDTH, math.min(screenX - 40, w2))
            h2 = math.max(MIN_WINDOW_HEIGHT, math.min(screenY - 40, h2))
            local scale = WindowGetScale(wndName2) or 1.0
            if scale <= 0 then scale = 1.0 end
            local newX = math.max(4, math.min(math.max(4, screenX - w2 - 8), math.floor(dropX - 60 + 0.5)))
            local newY = math.max(4, math.min(math.max(4, screenY - h2 - 8), math.floor(dropY - 12 + 0.5)))
            WindowSetDimensions(wndName2, w2, h2)
            WindowClearAnchors(wndName2)
            WindowAddAnchor(wndName2, "topleft", "Root", "topleft", math.floor(newX / scale + 0.5), math.floor(newY / scale + 0.5))
            wnd2.savedW = w2
            wnd2.savedH = h2
            wnd2.savedX = newX
            wnd2.savedY = newY
            wnd2.lastTopX = math.floor(newX / scale + 0.5)
            wnd2.lastTopY = math.floor(newY / scale + 0.5)
            ChatWindow._UserModifiedGeometry = true
        elseif savedX > -9000 then
            ApplySavedWindowGeometry(2, wndName2, 516, -115, 460, 225)
        else
            local w1, h1 = WindowGetDimensions(wnd.wndName)
            local x1, y1 = WindowGetScreenPosition(wnd.wndName)
            local screenX, _ = GetActualScreenResolution()
            local scale = WindowGetScale(wndName2) or 1.0
            if scale <= 0 then scale = 1.0 end
            local newX = (x1 or 8) + (w1 or 500) + 8
            if newX + 460 > (screenX or 1920) then
                newX = math.max(8, (x1 or 8))
                y1 = math.max(40, (y1 or 600) - (h1 or 225) - 8)
            end
            WindowSetDimensions(wndName2, 460, h1 or 225)
            WindowClearAnchors(wndName2)
            WindowAddAnchor(wndName2, "topleft", "Root", "topleft", newX / scale, (y1 or 600) / scale)
        end
    end

    movingTab.wndNum = 2
    table.insert(wnd2.Tabs, movingTab)
    wnd2.numTabs   = #wnd2.Tabs
    wnd2.activeTab = #wnd2.Tabs

    ChatWindow.RefreshAllWindows(true)
    ChatWindow.SaveSettings()
    if ChatFiltersWindow and ChatFiltersWindow.TabChanged then
        ChatFiltersWindow.TabChanged()
    end
end

function ChatWindow.MergeSecondaryWindow(sourceWndNum)
    sourceWndNum = tonumber(sourceWndNum) or 2
    if sourceWndNum <= 1 then sourceWndNum = 2 end
    local wndSrc  = ChatWindow.Windows[sourceWndNum]
    local wndMain = ChatWindow.Windows[1]
    if not wndSrc or not wndMain then return end

    -- Save Window 2's geometry before destroying so next separation remembers it
    if wndSrc.wndName and DoesWindowExist(wndSrc.wndName) then
        local w, h = WindowGetDimensions(wndSrc.wndName)
        local x, y = WindowGetScreenPosition(wndSrc.wndName)
        SaveNum("ArtemisChat_Wnd" .. sourceWndNum .. "_W", w or 460)
        SaveNum("ArtemisChat_Wnd" .. sourceWndNum .. "_H", h or 225)
        SaveNum("ArtemisChat_Wnd" .. sourceWndNum .. "_X", x or 516)
        SaveNum("ArtemisChat_Wnd" .. sourceWndNum .. "_Y", y or 700)
    end

    for _, tab in ipairs(wndSrc.Tabs or {}) do
        tab.wndNum = 1
        table.insert(wndMain.Tabs, tab)
    end
    wndMain.numTabs   = #wndMain.Tabs
    wndMain.activeTab = #wndMain.Tabs

    if wndSrc.wndName and DoesWindowExist(wndSrc.wndName) then
        DestroyWindow(wndSrc.wndName)
    end
    ChatWindow.Windows[sourceWndNum] = nil
    ChatWindow.activeWindow = 1

    ChatWindow.RefreshAllWindows(true)
    ChatWindow.SaveSettings()
    if ChatFiltersWindow and ChatFiltersWindow.TabChanged then
        ChatFiltersWindow.TabChanged()
    end
end

function ChatWindow.OnSplitOrMergeButton()
    local wndNum = GetMouseOverChatWindowIndex()
    local wnd    = ChatWindow.Windows[wndNum]
    if not wnd then return end

    if wndNum > 1 then
        ChatWindow.MergeSecondaryWindow(wndNum)
    elseif #wnd.Tabs >= 2 then
        ChatWindow.SeparateActiveTab(wndNum, wnd.activeTab)
    elseif ChatWindow.Windows[2] then
        ChatWindow.MergeSecondaryWindow(2)
    end
end

function ChatWindow.OnAddTabButton()
    local wndNum = GetMouseOverChatWindowIndex()
    ChatWindow.AddNewCustomTab(wndNum)
end

function ChatWindow.AddNewCustomTab(wndNum)
    wndNum = tonumber(wndNum) or ChatWindow.activeWindow or 1
    local wnd = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    if not wnd then return end

    local totalTabs = 0
    for _, w in pairs(ChatWindow.Windows) do
        if w and w.Tabs then totalTabs = totalTabs + #w.Tabs end
    end
    if totalTabs >= MAX_TOTAL_TABS or #wnd.Tabs >= MAX_TABS_PER_WINDOW then
        return
    end

    local newTabId = totalTabs + 1
    local activeTab = ChatWindow.GetActiveTab(wndNum)
    local fontName = (activeTab and activeTab.font) or LoadStr("ArtemisChat_DefaultFont", "UO_Chat_UMEGOTHIC_13pt")
    local newTab = CreateTabData(newTabId, W("タブ" .. newTabId), "Journal", fontName, BuildDefaultFilters(true))
    newTab.wndNum = wndNum
    table.insert(wnd.Tabs, newTab)
    wnd.numTabs   = #wnd.Tabs
    wnd.activeTab = #wnd.Tabs

    ChatWindow.RefreshAllWindows(true)
    ChatWindow.SaveSettings()
    if ChatFiltersWindow and ChatFiltersWindow.TabChanged then
        ChatFiltersWindow.TabChanged()
    end
end

function ChatWindow.OnNewWindow()
    ChatWindow.HideMenu()
    ChatWindow.AddNewCustomTab(menuTargetWndIdx or ChatWindow.activeWindow or 1)
end

function ChatWindow.OnRenameTab()
    ChatWindow.HideMenu()
    local wndNum = menuTargetWndIdx or ChatWindow.activeWindow or 1
    local wnd    = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    if not wnd or not wnd.Tabs then return end
    local tabIdx = menuTargetTabIdx or wnd.activeTab or 1
    local tab    = wnd.Tabs[tabIdx] or wnd.Tabs[1]
    if not tab then return end

    menuTargetWndIdx = wndNum
    menuTargetTabIdx = tabIdx

    WindowSetShowing("ChatWindowRenameWindow", true)
    TextEditBoxSetText("ChatWindowRenameWindowText", tab.labelName or W("タブ"))
    WindowSetTintColor("ChatWindowRenameWindowText", 255, 255, 255)
    WindowAssignFocus("ChatWindowRenameWindowText", true)
end

function ChatWindow.OnRename()
    local newName = TextEditBoxGetText("ChatWindowRenameWindowText")
    WindowAssignFocus("ChatWindowRenameWindowText", false)
    WindowSetShowing("ChatWindowRenameWindow", false)
    if not newName or newName == L"" then return end

    local wndNum = menuTargetWndIdx or ChatWindow.activeWindow or 1
    local wnd    = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    if not wnd or not wnd.Tabs then return end
    local tabIdx = menuTargetTabIdx or wnd.activeTab or 1
    local tab    = wnd.Tabs[tabIdx] or wnd.Tabs[1]
    if not tab then return end

    tab.labelName = newName
    ChatWindow.UpdateWindowChrome(wndNum)
    ChatWindow.SaveSettings()
    if ChatFiltersWindow and ChatFiltersWindow.TabChanged then
        ChatFiltersWindow.TabChanged()
    end
end

function ChatWindow.OnCancelRename()
    WindowAssignFocus("ChatWindowRenameWindowText", false)
    WindowSetShowing("ChatWindowRenameWindow", false)
end

function ChatWindow.OnRenameTextChanged(text)
    WindowSetTintColor("ChatWindowRenameWindowText", 255, 255, 255)
end

function ChatWindow.OnRemoveTab()
    ChatWindow.HideMenu()
    local wndNum = menuTargetWndIdx or ChatWindow.activeWindow or 1
    local wnd    = ChatWindow.Windows[wndNum]
    if not wnd or not wnd.Tabs then return end
    local tabIdx = menuTargetTabIdx or wnd.activeTab or 1
    if not CanRemoveTab(wndNum, tabIdx) then return end

    local removed = table.remove(wnd.Tabs, tabIdx)
    if removed and removed.tabWindow then
        ChatWindow.TabByLogDisplay[removed.tabWindow] = nil
    end

    if #wnd.Tabs == 0 and wndNum > 1 then
        if wnd.wndName and DoesWindowExist(wnd.wndName) then
            DestroyWindow(wnd.wndName)
        end
        ChatWindow.Windows[wndNum] = nil
        ChatWindow.activeWindow = 1
    else
        wnd.numTabs   = #wnd.Tabs
        wnd.activeTab = math.max(1, math.min(#wnd.Tabs, wnd.activeTab or 1))
    end

    ChatWindow.RefreshAllWindows(true)
    ChatWindow.SaveSettings()
    if ChatFiltersWindow and ChatFiltersWindow.TabChanged then
        ChatFiltersWindow.TabChanged()
    end
end

----------------------------------------------------------------
-- Header Quick Button Handlers (TS, Font, Opacity, Filter, Lock)
----------------------------------------------------------------
function ChatWindow.OnTSButtonClicked()
    local wndNum = GetMouseOverChatWindowIndex()
    local wnd    = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    if not wnd then return end
    wnd.showTimestamp = not (wnd.showTimestamp == true)
    ChatWindow.UpdateWindowChrome(wndNum)
    ChatWindow.RenderWindow(wndNum, false)
    ChatWindow.SaveSettings()
    if ChatWindow.OnHeaderBtnMouseOver then
        ChatWindow.OnHeaderBtnMouseOver()
    end
end

function ChatWindow.ToggleTimestamp()
    local wndNum = menuTargetWndIdx or ChatWindow.activeWindow or 1
    local wnd    = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    if not wnd then return end
    wnd.showTimestamp = not (wnd.showTimestamp == true)
    if DoesWindowExist("ChatWindowContextShowTimestampButton") then
        ButtonSetPressedFlag("ChatWindowContextShowTimestampButton", wnd.showTimestamp)
    end
    ChatWindow.UpdateWindowChrome(wndNum)
    ChatWindow.RenderWindow(wndNum, false)
    ChatWindow.SaveSettings()
end

function ChatWindow.OnFontButtonClicked()
    ChatWindow.activeWindow = GetMouseOverChatWindowIndex()
    menuTargetWndIdx = ChatWindow.activeWindow
    ChatWindow.OnViewChatFonts()
end

function ChatWindow.OnFontSizeCycle()
    local wndNum = GetMouseOverChatWindowIndex()
    ChatWindow.activeWindow = wndNum
    local tab = ChatWindow.GetActiveTab(wndNum)
    if not tab then return end

    local curFont = tostring(tab.font or "UO_Chat_UMEGOTHIC_13pt")
    local isArial = string.find(curFont, "ArialUni", 1, true) ~= nil
    local prefix  = isArial and "UO_Chat_ArialUni_" or "UO_Chat_UMEGOTHIC_"
    local nextFont
    if string.find(curFont, "10pt", 1, true) then
        nextFont = prefix .. "11pt"
    elseif string.find(curFont, "11pt", 1, true) then
        nextFont = prefix .. "13pt"
    elseif string.find(curFont, "13pt", 1, true) then
        nextFont = prefix .. "15pt"
    elseif string.find(curFont, "15pt", 1, true) then
        nextFont = prefix .. "18pt"
    else
        nextFont = prefix .. "10pt"
    end
    LogDisplaySetFont(tab.tabWindow, nextFont)
    ChatWindow.SaveSettings()
    if ChatWindow.OnHeaderBtnMouseOver then
        ChatWindow.OnHeaderBtnMouseOver()
    end
end

function ChatWindow.OnAlphaButtonCycle()
    local wndNum = GetMouseOverChatWindowIndex()
    local wnd    = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    if not wnd then return end

    local cur = tonumber(wnd.windowMaxAlpha) or DEFAULT_WINDOW_MAX_ALPHA
    local presets = { 0.72, 0.50, 0.25, 0.0, 0.92 }
    local nextAlpha = presets[1]
    for i = 1, #presets do
        if math.abs(cur - presets[i]) < 0.08 then
            nextAlpha = presets[(i % #presets) + 1]
            break
        end
    end
    wnd.windowMaxAlpha = nextAlpha
    if wnd.windowMinAlpha > wnd.windowMaxAlpha then
        wnd.windowMinAlpha = wnd.windowMaxAlpha
    end
    ChatWindow.ApplyWindowOpacity(wndNum, nextAlpha)
    ChatWindow.SaveSettings()
    if ChatWindow.OnHeaderBtnMouseOver then
        ChatWindow.OnHeaderBtnMouseOver()
    end
end

function ChatWindow.OnFilterButtonClicked()
    ChatWindow.activeWindow = GetMouseOverChatWindowIndex()
    menuTargetWndIdx = ChatWindow.activeWindow
    ChatWindow.OnViewChatFilters()
end

function ChatWindow.OnColorButtonClicked()
    ChatWindow.activeWindow = GetMouseOverChatWindowIndex()
    menuTargetWndIdx = ChatWindow.activeWindow
    ChatWindow.OnViewChatOptions()
end

function ChatWindow.LockWindow(isLocked)
    ChatWindow.windowLocked = (isLocked == true)
    if ChatWindow.windowLocked and ChatWindow.CancelTabDrag then
        ChatWindow.CancelTabDrag()
    end
    for idxW, _ in pairs(ChatWindow.Windows) do
        ChatWindow.UpdateWindowChrome(idxW)
    end
    bDirty = true
end

function ChatWindow.OnLockButtonClicked()
    ChatWindow.LockWindow(not ChatWindow.windowLocked)
    ChatWindow.SaveSettings()
    if ChatWindow.OnHeaderBtnMouseOver then
        ChatWindow.OnHeaderBtnMouseOver()
    end
end

function ChatWindow.LockWindowSize(isSizeLocked)
    ChatWindow.sizeLocked = (isSizeLocked == true)
    for idxW, _ in pairs(ChatWindow.Windows) do
        ChatWindow.UpdateWindowChrome(idxW)
    end
    bDirty = true
end

function ChatWindow.OnSizeLockButtonClicked()
    ChatWindow.LockWindowSize(not ChatWindow.sizeLocked)
    ChatWindow.SaveSettings()
    if ChatWindow.OnHeaderBtnMouseOver then
        ChatWindow.OnHeaderBtnMouseOver()
    end
end

function ChatWindow.ToggleAutoHide()
    ChatWindow.autohide = not (ChatWindow.autohide == true)
    if DoesWindowExist("ChatWindowContextAutoHideButton") then
        ButtonSetPressedFlag("ChatWindowContextAutoHideButton", ChatWindow.autohide)
    end
    for idxW, _ in pairs(ChatWindow.Windows) do
        ChatWindow.ApplyWindowOpacity(idxW)
    end
    ChatWindow.SaveSettings()
end

----------------------------------------------------------------
-- Tooltips & MouseOver Handlers
----------------------------------------------------------------
function ChatWindow.OnMouseOver()
    local wndNum = GetMouseOverChatWindowIndex()
    local wnd    = ChatWindow.Windows[wndNum]
    if not wnd then return end
    local wasOver = (wnd.isMouseOver == true)
    wnd.isMouseOver = true
    if ChatWindow.IsGlassMode() then
        if not wasOver then
            ChatWindow.UpdateWindowChrome(wndNum)
            if wndNum == 1 then
                ChatWindow.RefreshInputBarStyle()
            end
        end
    elseif ChatWindow.autohide then
        ChatWindow.ApplyWindowOpacity(wndNum, wnd.windowMaxAlpha)
    end
end

function ChatWindow.OnMouseOverEnd()
    for idxW, wnd in pairs(ChatWindow.Windows) do
        if wnd then
            local overIdx = (SystemData and SystemData.MouseOverWindow and FindWindowIndexFromChild(SystemData.MouseOverWindow.name)) or nil
            local stillInside = (overIdx == idxW) or IsMouseInsideWindow(wnd.wndName)
            if not stillInside then
                local wasOver = (wnd.isMouseOver == true)
                wnd.isMouseOver = false
                if ChatWindow.IsGlassMode() then
                    if wasOver then
                        ChatWindow.UpdateWindowChrome(idxW)
                        if idxW == 1 then
                            ChatWindow.RefreshInputBarStyle()
                        end
                    end
                elseif ChatWindow.autohide and not IsTextInputWindowActive() then
                    ChatWindow.ApplyWindowOpacity(idxW, wnd.windowMinAlpha)
                end
            end
        end
    end
end

function ChatWindow.ShowTooltip(btnName, titleStr, line1Str, line2Str)
    if not btnName then return end
    local wTitle = titleStr and W(titleStr) or L""
    local wLine1 = line1Str and W(line1Str) or L""
    local wLine2 = line2Str and W(line2Str) or L""

    if ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties then
        ItemProperties.SetActiveItem({
            windowName = btnName,
            itemId     = 999999,
            itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
            title      = wTitle,
            body       = wLine1,
            myTarget   = wLine2,
        })
    elseif Tooltips and Tooltips.CreateTextOnlyTooltip then
        local combined = wTitle
        if wLine1 ~= L"" then combined = combined .. L"\n" .. wLine1 end
        if wLine2 ~= L"" then combined = combined .. L"\n" .. wLine2 end
        Tooltips.CreateTextOnlyTooltip(btnName, combined)
        if Tooltips.Finalize then Tooltips.Finalize() end
        if Tooltips.AnchorTooltip then Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP) end
    end
end

function ChatWindow.HideTooltip()
    if ItemProperties and ItemProperties.ClearMouseOverItem then
        ItemProperties.ClearMouseOverItem()
    elseif Tooltips and Tooltips.ClearTooltip then
        Tooltips.ClearTooltip()
    end
end

function ChatWindow.OnTabMouseOver()
    ChatWindow.OnMouseOver()
    local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not btnName then return end
    local wndNum = FindWindowIndexFromChild(btnName) or 1
    local tabIdx = WindowGetId(btnName) or 1
    local wnd    = ChatWindow.Windows[wndNum]
    local tab    = wnd and wnd.Tabs and wnd.Tabs[tabIdx]
    if not tab then return end

    local dragLine = ChatWindow.windowLocked
        and "右クリック: チャットメニューを開く（位置固定中はドラッグ分離OFF）"
        or  "右クリック: メニュー / 窓外へドラッグ: 別窓へ分離・メインへ結合"
    ChatWindow.ShowTooltip(
        btnName,
        ResolveTabDisplayName(tab.tabNum, tab.labelName),
        "左クリック: 表示タブ切替",
        dragLine
    )
end

function ChatWindow.OnTabMouseOverEnd()
    ChatWindow.HideTooltip()
end

function ChatWindow.OnHeaderBtnMouseOver()
    ChatWindow.OnMouseOver()
    local btnName = (SystemData.ActiveWindow and SystemData.ActiveWindow.name)
                 or (SystemData.MouseOverWindow and SystemData.MouseOverWindow.name)
    if not btnName then return end
    local wndNum = FindWindowIndexFromChild(btnName) or 1
    local wnd    = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    local tab    = ChatWindow.GetActiveTab(wndNum)
    local btnId  = WindowGetId(btnName)

    local title, line1, line2
    if btnId == 10 then
        title = "新規タブを追加 (+)"
        line1 = "左クリック: 新しいカスタムログタブを追加します（最大6タブ）"
    elseif btnId == 11 then
        local stateStr = (wnd and wnd.showTimestamp) and "ON" or "OFF"
        title = "タイムスタンプ切替 [現在: " .. stateStr .. "]"
        line1 = "左クリック: [HH:MM:SS] 時刻表示の ON / OFF を切り替えます"
    elseif btnId == 12 then
        local szStr = GetFontSizeLabel(tab and tab.font)
        title = "フォント・文字サイズ [現在: " .. szStr .. "]"
        line1 = "左クリック: フォント・文字サイズ選択ウィンドウを開く"
        line2 = "右クリック: 文字サイズ(10pt -> 11pt -> 13pt -> 15pt -> 18pt)を即時切替"
    elseif btnId == 13 then
        local pct = math.floor(((wnd and wnd.windowMaxAlpha) or DEFAULT_WINDOW_MAX_ALPHA) * 100 + 0.5)
        title = "背景の透過度 [現在: " .. tostring(pct) .. "%]"
        line1 = "左クリック: 透過度プリセット切替 (72% / 50% / 25% / 0% / 92%)"
        line2 = "右クリック: 詳細透過度スライダー設定を開く"
    elseif btnId == 14 then
        title = "チャンネル設定 (フィルター / 文字色)"
        line1 = "左クリック: 表示チャンネル(フィルター)設定を開く"
        line2 = "右クリック: チャンネル文字色(ギルド・同盟・発言等)設定を開く"
    elseif btnId == 15 then
        if wndNum > 1 or (wnd and #wnd.Tabs < 2 and ChatWindow.Windows[2]) then
            title = "ウィンドウを結合"
            line1 = "左クリック: 分離しているタブをメインウィンドウへ統合します"
        else
            title = "タブを別ウィンドウに分離"
            line1 = "左クリック: 現在選択中のタブを独立した2つ目のウィンドウに分離します"
        end
    elseif btnId == 16 then
        local lockStr = ChatWindow.windowLocked and "ピン留め中 (LOCK)" or "移動可 (FREE)"
        title = "チャットの位置固定 [" .. lockStr .. "]"
        line1 = "左クリック: チャットウィンドウの位置固定 (ピン留め) を切り替えます"
    elseif btnId == 17 then
        local szStr = ChatWindow.sizeLocked and "固定中 (LOCK)" or "変更可 (FREE)"
        title = "チャットのサイズ固定 [" .. szStr .. "]"
        line1 = "左クリック: チャットウィンドウのサイズ変更ロックを切り替えます"
    end

    if title then
        ChatWindow.ShowTooltip(btnName, title, line1, line2)
    end
end

function ChatWindow.OnHeaderBtnMouseOverEnd()
    ChatWindow.HideTooltip()
end

function ChatWindow.OnResizeBtnMouseOver()
    ChatWindow.OnMouseOver()
    local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if btnName then
        local wndNum = FindWindowIndexFromChild(btnName) or 1
        local wnd    = ChatWindow.Windows[wndNum]
        if wnd and wnd.wndName and DoesWindowExist(wnd.wndName) then
            -- Temporarily disable parent window m_movable while hovering the resize button
            -- so clicking the resize grip never triggers whole-window dragging in C++!
            WindowSetMoving(wnd.wndName, false)
            WindowSetMovable(wnd.wndName, false)
        end
    end
    if not btnName then return end
    ChatWindow.ShowTooltip(
        btnName,
        "ウィンドウサイズ変更 (↘)",
        "ドラッグ: 左上を固定したまま右・下方向へウィンドウを広げます",
        "文字の折り返し幅も自動で追従します"
    )
end

function ChatWindow.OnResizeBtnMouseOverEnd()
    if not isResizingWndIdx then
        local unlocked = (ChatWindow.windowLocked ~= true)
        for _, wnd in pairs(ChatWindow.Windows) do
            if wnd and wnd.wndName and DoesWindowExist(wnd.wndName) then
                WindowSetMovable(wnd.wndName, unlocked)
            end
        end
    end
    ChatWindow.HideTooltip()
end

function ChatWindow.OnInputTextButtonMouseOver()
    local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not btnName then return end
    ChatWindow.ShowTooltip(
        btnName,
        "発言チャンネル切替",
        "左クリック: 発言チャンネル選択メニューを開く",
        "右クリック: 発言チャンネルを順番に切替 (Say/Party/Guild/Alliance/Chat)"
    )
end

----------------------------------------------------------------
-- Intuitive Bottom-Right Resizing & Window Dragging
-- (Top-Left corner stays 100% fixed; only right & bottom extend)
----------------------------------------------------------------
function ChatWindow.OnWindowLButtonDown()
    local wndNum = GetMouseOverChatWindowIndex()
    ChatWindow.activeWindow = wndNum
    if isResizingWndIdx then
        local wnd = ChatWindow.Windows[isResizingWndIdx]
        if wnd and wnd.wndName and DoesWindowExist(wnd.wndName) then
            WindowSetMoving(wnd.wndName, false)
            WindowSetMovable(wnd.wndName, false)
        end
    end
end

function ChatWindow.OnResizeBegin(flags, x, y)
    if ChatWindow.sizeLocked or (Artemis and Artemis.UILock) then return end
    local wndNum = GetMouseOverChatWindowIndex()
    local wnd    = ChatWindow.Windows[wndNum]
    if not wnd or not wnd.wndName or not DoesWindowExist(wnd.wndName) then return end

    -- Prevent C++ from moving the window when dragging the bottom-right resize grip
    WindowSetMoving(wnd.wndName, false)
    WindowSetMovable(wnd.wndName, false)

    local scale = WindowGetScale(wnd.wndName) or 1.0
    if scale <= 0 then scale = 1.0 end
    local sx, sy = WindowGetScreenPosition(wnd.wndName)
    local curW, curH = WindowGetDimensions(wnd.wndName)

    wnd.resizeScale  = scale
    wnd.resizeTopX   = math.floor((tonumber(sx) or 8) / scale + 0.5)
    wnd.resizeTopY   = math.floor((tonumber(sy) or 600) / scale + 0.5)
    wnd.resizeStartW = tonumber(curW) or 500
    wnd.resizeStartH = tonumber(curH) or 225
    wnd.resizeMouseX = (SystemData and SystemData.MousePosition and SystemData.MousePosition.x) or 0
    wnd.resizeMouseY = (SystemData and SystemData.MousePosition and SystemData.MousePosition.y) or 0

    -- Pin top-left corner so expanding height only grows downward
    WindowClearAnchors(wnd.wndName)
    WindowAddAnchor(wnd.wndName, "topleft", "Root", "topleft", wnd.resizeTopX, wnd.resizeTopY)

    isResizingWndIdx = wndNum
end

function ChatWindow.OnResizeEnd()
    if not isResizingWndIdx then return end
    local wndNum = isResizingWndIdx
    isResizingWndIdx = nil

    local wnd = ChatWindow.Windows[wndNum]
    if wnd and wnd.wndName and DoesWindowExist(wnd.wndName) then
        if wnd.resizeTopX and wnd.resizeTopY then
            local scale = WindowGetScale(wnd.wndName) or 1.0
            if scale <= 0 then scale = 1.0 end
            wnd.lastTopX = wnd.resizeTopX
            wnd.lastTopY = wnd.resizeTopY
            wnd.savedX   = wnd.resizeTopX * scale
            wnd.savedY   = wnd.resizeTopY * scale
            WindowClearAnchors(wnd.wndName)
            WindowAddAnchor(wnd.wndName, "topleft", "Root", "topleft", wnd.resizeTopX, wnd.resizeTopY)
        end
        WindowSetMoving(wnd.wndName, false)
        WindowSetMovable(wnd.wndName, ChatWindow.windowLocked ~= true)
    end

    ChatWindow._UserModifiedGeometry = true
    ChatWindow.UpdateWindowChrome(wndNum)
    ChatWindow.RenderWindow(wndNum, true)
    ChatWindow.SaveSettings()
end

function ChatWindow.OnGlobalLButtonUp()
    if ChatWindow._TabDrag then
        ChatWindow.FinishTabDrag(false)
        return
    end
    if isResizingWndIdx then
        ChatWindow.OnResizeEnd()
        return
    end
    -- If the user finished dragging/moving a window, normalize its anchor to "topleft" and save immediately
    local initDone = (not Artemis or not Artemis.LayoutTemplates) or (Artemis.LayoutTemplates._InitialProfileCheckedThisBoot == true)
    if not ChatWindow.windowLocked and initDone then
        local anyMoved = false
        for _, wnd in pairs(ChatWindow.Windows) do
            if wnd and wnd.wndName and DoesWindowExist(wnd.wndName) then
                if WindowGetMoving and WindowGetMoving(wnd.wndName) then
                    WindowSetMoving(wnd.wndName, false)
                end
                local sx, sy = WindowGetScreenPosition(wnd.wndName)
                if type(sx) == "number" and type(sy) == "number" and (ChatWindow._AnchorsReady or sx ~= 0 or sy ~= 0) then
                    local scale = WindowGetScale(wnd.wndName) or 1.0
                    if scale <= 0 then scale = 1.0 end
                    local topX = math.floor(sx / scale + 0.5)
                    local topY = math.floor(sy / scale + 0.5)
                    if wnd.lastTopX ~= topX or wnd.lastTopY ~= topY or wnd.savedX ~= math.floor(sx + 0.5) or wnd.savedY ~= math.floor(sy + 0.5) then
                        wnd.lastTopX = topX
                        wnd.lastTopY = topY
                        wnd.savedX   = math.floor(sx + 0.5)
                        wnd.savedY   = math.floor(sy + 0.5)
                        ChatWindow._UserModifiedGeometry = true
                        WindowClearAnchors(wnd.wndName)
                        WindowAddAnchor(wnd.wndName, "topleft", "Root", "topleft", topX, topY)
                        anyMoved = true
                    end
                end
            end
        end
        if anyMoved then
            ChatWindow.SaveSettings()
        end
    end
end

function ChatWindow.UpdateResizeButtons()
    for idxW, _ in pairs(ChatWindow.Windows) do
        ChatWindow.UpdateWindowChrome(idxW)
    end
end

----------------------------------------------------------------
-- Right-Click Context Menu (ContextMenu + Dialog Openers)
----------------------------------------------------------------
function ChatWindow.OnOpenChatMenu()
    local activeName = (SystemData.ActiveWindow and SystemData.ActiveWindow.name)
                    or (SystemData.MouseOverWindow and SystemData.MouseOverWindow.name)
                    or "ChatWindow"
    local wndNum = FindWindowIndexFromChild(activeName) or 1
    local wnd    = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    if not wnd then return end

    ChatWindow.activeWindow = wndNum
    menuTargetWndIdx        = wndNum

    -- If right-clicked directly on a Tab button, select that tab
    if string.find(activeName, "Tab%d$") then
        local tIdx = WindowGetId(activeName)
        if tIdx and tIdx >= 1 and tIdx <= #wnd.Tabs then
            ChatWindow.ShowTab(wndNum, tIdx)
            menuTargetTabIdx = tIdx
        else
            menuTargetTabIdx = wnd.activeTab or 1
        end
    else
        menuTargetTabIdx = wnd.activeTab or 1
    end

    lastChatWindowName = wnd.wndName .. "Tab" .. tostring(menuTargetTabIdx)
    local tab = wnd.Tabs[menuTargetTabIdx] or wnd.Tabs[1]

    if ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString then
        ContextMenu.CleanUp()

        -- [Group 1: Tab Operations]
        ContextMenu.CreateLuaContextMenuItemWithString(W("新規タブを追加 (+)"), 0, "add_tab", wndNum, false)
        if wndNum > 1 then
            ContextMenu.CreateLuaContextMenuItemWithString(W("このタブをメインへ戻す"), 0, "return_single_tab", wndNum, false)
            ContextMenu.CreateLuaContextMenuItemWithString(W("メインウィンドウにすべて結合する"), 0, "merge_tab", wndNum, false)
        elseif #wnd.Tabs >= 2 then
            ContextMenu.CreateLuaContextMenuItemWithString(W("このタブを別ウィンドウに分離する"), 0, "split_tab", wndNum, false)
        end
        ContextMenu.CreateLuaContextMenuItemWithString(W("タブの名前を変更..."), 0, "rename_tab", wndNum, false)
        local canDel = CanRemoveTab(wndNum, menuTargetTabIdx)
        ContextMenu.CreateLuaContextMenuItemWithString(W("このタブを削除"), canDel and 0 or 1, "remove_tab", wndNum, false)

        -- BUG-438: Non-destructive display clear & restore
        ContextMenu.CreateLuaContextMenuItemWithString(W("このタブの表示をクリア"), 0, "clear_tab_log", wndNum, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("全タブの表示をクリア"), 0, "clear_all_logs", wndNum, false)
        if tab and (tonumber(tab.clearAfterSeq) or 0) > 0 then
            ContextMenu.CreateLuaContextMenuItemWithString(W("クリア前の履歴を再表示"), 0, "restore_tab_log", wndNum, false)
        end

        -- [Group 2: Display & Channel Settings]
        ContextMenu.CreateLuaContextMenuItemWithString(W("表示チャンネル設定 (フィルター)..."), 0, "open_filters", wndNum, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("チャンネル文字色の変更..."), 0, "open_colors", wndNum, false)

        local tsLabel = W("タイムスタンプ表示 ([HH:MM:SS]): " .. (wnd.showTimestamp and "ON" or "OFF"))
        ContextMenu.CreateLuaContextMenuItemWithString(tsLabel, 0, "toggle_ts", wndNum, wnd.showTimestamp == true)

        local curFont = (tab and tab.font) or "UO_Chat_UMEGOTHIC_13pt"
        local fontSub = {
            { str = W("ゴシック - 最小 (10pt)"), flags = 0, returnCode = "font_gothic_10", param = wndNum, pressed = (curFont == "UO_Chat_UMEGOTHIC_10pt") },
            { str = W("ゴシック - 極小 (11pt)"), flags = 0, returnCode = "font_gothic_11", param = wndNum, pressed = (curFont == "UO_Chat_UMEGOTHIC_11pt") },
            { str = W("ゴシック - 小 (13pt・標準)"), flags = 0, returnCode = "font_gothic_13", param = wndNum, pressed = (curFont == "UO_Chat_UMEGOTHIC_13pt") },
            { str = W("ゴシック - 中 (15pt)"), flags = 0, returnCode = "font_gothic_15", param = wndNum, pressed = (curFont == "UO_Chat_UMEGOTHIC_15pt") },
            { str = W("ゴシック - 大 (18pt)"), flags = 0, returnCode = "font_gothic_18", param = wndNum, pressed = (curFont == "UO_Chat_UMEGOTHIC_18pt") },
            { str = W("Arial - 最小 (10pt)"), flags = 0, returnCode = "font_arial_10", param = wndNum, pressed = (curFont == "UO_Chat_ArialUni_10pt") },
            { str = W("Arial - 極小 (11pt)"), flags = 0, returnCode = "font_arial_11", param = wndNum, pressed = (curFont == "UO_Chat_ArialUni_11pt") },
            { str = W("Arial - 小 (13pt)"), flags = 0, returnCode = "font_arial_13", param = wndNum, pressed = (curFont == "UO_Chat_ArialUni_13pt") },
            { str = W("Arial - 中 (15pt)"), flags = 0, returnCode = "font_arial_15", param = wndNum, pressed = (curFont == "UO_Chat_ArialUni_15pt") },
            { str = W("Arial - 大 (18pt)"), flags = 0, returnCode = "font_arial_18", param = wndNum, pressed = (curFont == "UO_Chat_ArialUni_18pt") },
            { str = W("フォント一覧ウィンドウを開く..."), flags = 0, returnCode = "open_font_win", param = wndNum, pressed = false },
        }
        ContextMenu.CreateLuaContextMenuItemWithString(W("フォント・文字サイズ"), 0, 0, "null", false, fontSub)

        local curAlphaPct = math.floor(((wnd.windowMaxAlpha or DEFAULT_WINDOW_MAX_ALPHA) * 100) + 0.5)
        local alphaSub = {
            { str = W("不透過・濃 (90%)"), flags = 0, returnCode = "alpha_90", param = wndNum, pressed = (math.abs(curAlphaPct - 90) <= 5) },
            { str = W("標準ダーク (72%)"), flags = 0, returnCode = "alpha_72", param = wndNum, pressed = (math.abs(curAlphaPct - 72) <= 5) },
            { str = W("半透明 (50%)"), flags = 0, returnCode = "alpha_50", param = wndNum, pressed = (math.abs(curAlphaPct - 50) <= 5) },
            { str = W("薄め (25%)"), flags = 0, returnCode = "alpha_25", param = wndNum, pressed = (math.abs(curAlphaPct - 25) <= 5) },
            { str = W("完全透過・枠なし (0%)"), flags = 0, returnCode = "alpha_0", param = wndNum, pressed = (curAlphaPct <= 3) },
            { str = W("マウスアウト自動フェード: " .. (ChatWindow.autohide and "ON" or "OFF")), flags = 0, returnCode = "toggle_autohide", param = wndNum, pressed = (ChatWindow.autohide == true) },
            { str = W("透過度スライダー設定を開く..."), flags = 0, returnCode = "open_opacity_win", param = wndNum, pressed = false },
        }
        ContextMenu.CreateLuaContextMenuItemWithString(W("背景・枠の透過度 (" .. tostring(curAlphaPct) .. "%)"), 0, 0, "null", false, alphaSub)

        local curStyle = ChatWindow.GetStyleMode()
        local styleSub = {
            { str = W("スリムダーク枠 (標準)"), flags = 0, returnCode = "style_standard", param = wndNum, pressed = (curStyle == "standard") },
            { str = W("シームレス・グラス (ホバー時のみ枠表示)"), flags = 0, returnCode = "style_glass", param = wndNum, pressed = (curStyle == "glass") },
        }
        ContextMenu.CreateLuaContextMenuItemWithString(W("表示スタイル切替"), 0, 0, "null", false, styleSub)

        -- [Group 3: Window Lock]
        local posLockLabel  = W("チャットの位置固定 (ピン留め): " .. (ChatWindow.windowLocked and "ON" or "OFF"))
        local sizeLockLabel = W("チャットのサイズ固定: " .. (ChatWindow.sizeLocked and "ON" or "OFF"))
        ContextMenu.CreateLuaContextMenuItemWithString(posLockLabel, 0, "toggle_lock", wndNum, ChatWindow.windowLocked == true)
        ContextMenu.CreateLuaContextMenuItemWithString(sizeLockLabel, 0, "toggle_size_lock", wndNum, ChatWindow.sizeLocked == true)

        ContextMenu.ActivateLuaContextMenu(ChatWindow.ContextMenuCallback)
    end
end

function ChatWindow.ContextMenuCallback(returnCode, param)
    local wndNum = tonumber(param) or menuTargetWndIdx or ChatWindow.activeWindow or 1
    ChatWindow.activeWindow = wndNum
    menuTargetWndIdx = wndNum
    local wnd = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    local tab = ChatWindow.GetActiveTab(wndNum)

    if returnCode == "toggle_ts" then
        ChatWindow.ToggleTimestamp()
    elseif returnCode == "font_gothic_10" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_UMEGOTHIC_10pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "font_gothic_11" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_UMEGOTHIC_11pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "font_gothic_13" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_UMEGOTHIC_13pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "font_gothic_15" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_UMEGOTHIC_15pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "font_gothic_18" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_UMEGOTHIC_18pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "font_arial_10" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_ArialUni_10pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "font_arial_11" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_ArialUni_11pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "font_arial_13" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_ArialUni_13pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "font_arial_15" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_ArialUni_15pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "font_arial_18" and tab then
        LogDisplaySetFont(tab.tabWindow, "UO_Chat_ArialUni_18pt")
        ChatWindow.SaveSettings()
    elseif returnCode == "open_font_win" then
        ChatWindow.OnViewChatFonts()
    elseif returnCode == "open_filters" then
        ChatWindow.OnViewChatFilters()
    elseif returnCode == "open_colors" then
        ChatWindow.OnViewChatOptions()
    elseif returnCode == "alpha_90" and wnd then
        wnd.windowMaxAlpha = 0.90
        ChatWindow.ApplyWindowOpacity(wndNum, 0.90)
        ChatWindow.SaveSettings()
    elseif returnCode == "alpha_72" and wnd then
        wnd.windowMaxAlpha = 0.72
        ChatWindow.ApplyWindowOpacity(wndNum, 0.72)
        ChatWindow.SaveSettings()
    elseif returnCode == "alpha_50" and wnd then
        wnd.windowMaxAlpha = 0.50
        ChatWindow.ApplyWindowOpacity(wndNum, 0.50)
        ChatWindow.SaveSettings()
    elseif returnCode == "alpha_25" and wnd then
        wnd.windowMaxAlpha = 0.25
        ChatWindow.ApplyWindowOpacity(wndNum, 0.25)
        ChatWindow.SaveSettings()
    elseif returnCode == "alpha_0" and wnd then
        wnd.windowMaxAlpha = 0.0
        wnd.windowMinAlpha = 0.0
        ChatWindow.ApplyWindowOpacity(wndNum, 0.0)
        ChatWindow.SaveSettings()
    elseif returnCode == "toggle_autohide" then
        ChatWindow.ToggleAutoHide()
    elseif returnCode == "open_opacity_win" then
        ChatWindow.OnWindowOptionsSetAlpha()
    elseif returnCode == "split_tab" then
        ChatWindow.SeparateActiveTab(wndNum, menuTargetTabIdx)
    elseif returnCode == "return_single_tab" then
        ChatWindow.MoveTabToMainWindow(wndNum, menuTargetTabIdx)
    elseif returnCode == "merge_tab" then
        ChatWindow.MergeSecondaryWindow(wndNum)
    elseif returnCode == "add_tab" then
        ChatWindow.AddNewCustomTab(wndNum)
    elseif returnCode == "rename_tab" then
        ChatWindow.OnRenameTab()
    elseif returnCode == "remove_tab" then
        ChatWindow.OnRemoveTab()
    elseif returnCode == "clear_tab_log" then
        ChatWindow.ClearTabLog(wndNum, menuTargetTabIdx)
    elseif returnCode == "clear_all_logs" then
        ChatWindow.ClearAllTabsLog()
    elseif returnCode == "restore_tab_log" then
        ChatWindow.RestoreTabLog(wndNum, menuTargetTabIdx)
    elseif returnCode == "toggle_lock" then
        ChatWindow.OnLockButtonClicked()
    elseif returnCode == "toggle_size_lock" then
        ChatWindow.OnSizeLockButtonClicked()
    elseif returnCode == "style_standard" then
        ChatWindow.SetStyleMode("standard")
    elseif returnCode == "style_glass" then
        ChatWindow.SetStyleMode("glass")
    end
end

----------------------------------------------------------------
-- Sub-Dialog Openers (Filters, Colors, Fonts, Opacity)
----------------------------------------------------------------
function ChatWindow.GetCurrentTabName()
    local wnd = ChatWindow.Windows[ChatWindow.activeWindow or 1] or ChatWindow.Windows[1]
    return (wnd and wnd.wndName) or "ChatWindow"
end

function ChatWindow.GetCurrentTabID()
    return ChatWindow.activeWindow or 1
end

function ChatWindow.GetMenuTab()
    return ChatWindow.GetActiveTab(ChatWindow.activeWindow or 1)
end

function ChatWindow.OnViewChatOptions()
    ChatWindow.HideMenu()
    WindowSetShowing("ChatOptionsWindow", true)
end

function ChatWindow.OnViewChatFilters()
    ChatWindow.HideMenu()
    if not DoesWindowExist("ChatFiltersWindow") then
        CreateWindow("ChatFiltersWindow", false)
    end
    WindowSetShowing("ChatFiltersWindow", true)
    if ChatFiltersWindow and ChatFiltersWindow.Refresh then
        ChatFiltersWindow.Refresh()
    end
end

function ChatWindow.OnViewChatFonts()
    ChatWindow.HideMenu()
    if not DoesWindowExist("ChatFontWindow") then
        CreateWindow("ChatFontWindow", false)
    end
    WindowSetShowing("ChatFontWindow", true)
    if ChatFontWindow and ChatFontWindow.Refresh then
        ChatFontWindow.Refresh()
    end
end

function ChatWindow.OnWindowOptionsSetAlpha()
    ChatWindow.HideMenu()
    local wndNum = ChatWindow.activeWindow or 1
    local wnd    = ChatWindow.Windows[wndNum] or ChatWindow.Windows[1]
    if not wnd then return end

    SliderBarSetCurrentPosition("ChatWindowSetOpacityWindowSliderMinAlpha", wnd.windowMinAlpha or 0.0)
    SliderBarSetCurrentPosition("ChatWindowSetOpacityWindowSliderMaxAlpha", wnd.windowMaxAlpha or DEFAULT_WINDOW_MAX_ALPHA)
    WindowSetShowing("ChatWindowSetOpacityWindow", true)
end

function ChatWindow.OnSlideWindowOptionsMinAlpha(slidePos)
    local maxAlpha = SliderBarGetCurrentPosition("ChatWindowSetOpacityWindowSliderMaxAlpha")
    if slidePos > maxAlpha then
        SliderBarSetCurrentPosition("ChatWindowSetOpacityWindowSliderMinAlpha", maxAlpha)
        slidePos = maxAlpha
    end
    for idxW, wnd in pairs(ChatWindow.Windows) do
        wnd.windowMinAlpha = slidePos
        ChatWindow.ApplyWindowOpacity(idxW, slidePos)
    end
end

function ChatWindow.OnSlideWindowOptionsMaxAlpha(slidePos)
    local minAlpha = SliderBarGetCurrentPosition("ChatWindowSetOpacityWindowSliderMinAlpha")
    if slidePos < minAlpha then
        SliderBarSetCurrentPosition("ChatWindowSetOpacityWindowSliderMaxAlpha", minAlpha)
        slidePos = minAlpha
    end
    for idxW, wnd in pairs(ChatWindow.Windows) do
        wnd.windowMaxAlpha = slidePos
        ChatWindow.ApplyWindowOpacity(idxW, slidePos)
    end
end

function ChatWindow.CloseSetOpacityWindow()
    for idxW, wnd in pairs(ChatWindow.Windows) do
        ChatWindow.ApplyWindowOpacity(idxW)
    end
    ChatWindow.SaveSettings()
end

----------------------------------------------------------------
-- Update Loop & Overhead Text Event Handler
----------------------------------------------------------------
function ChatWindow.OnUpdate(elapsedTime)
    -- [BUG-092] Run OnUpdate only once per frame from main "ChatWindow" (never duplicate from separated windows)
    local activeWnd = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if activeWnd and activeWnd ~= "ChatWindow" then
        return
    end
    local initDone = (not Artemis or not Artemis.LayoutTemplates) or (Artemis.LayoutTemplates._InitialProfileCheckedThisBoot == true)

    -- 0a. Active tab drag-to-separate / merge tracking (zero cost when idle)
    if ChatWindow._TabDrag then
        ChatWindow.UpdateTabDrag()
    end

    -- 0b. [BUG-354] One-shot post-world-entry IME detach pulse (~0.6s after Initialize)
    --     Catches delayed login-transition focus restoration; zero cost once consumed.
    if ChatWindow._PostLoginImeDetachTimer then
        local dtIme = tonumber(elapsedTime) or 0.016
        ChatWindow._PostLoginImeDetachTimer = ChatWindow._PostLoginImeDetachTimer - dtIme
        if ChatWindow._PostLoginImeDetachTimer <= 0 then
            ChatWindow._PostLoginImeDetachTimer = nil
            if not IsTextInputWindowActive() and not HasAnyOtherEditFocus() then
                ChatWindow.ForceDetachIME()
                ChatWindow.RefreshInputBarStyle()
            end
        end
    end

    -- 0. Ensure integrated ChatWindowContainer stays visible & anchored to ChatWindow
    --    (protects against legacy ModSettings.xml hiding or mis-anchoring it after OnInitialize)
    if DoesWindowExist("ChatWindowContainer") and not WindowGetShowing("ChatWindowContainer") then
        WindowSetParent("ChatWindowContainer", "ChatWindow")
        WindowClearAnchors("ChatWindowContainer")
        WindowAddAnchor("ChatWindowContainer", "bottomleft", "ChatWindow", "bottomleft", 1, -1)
        WindowAddAnchor("ChatWindowContainer", "bottomright", "ChatWindow", "bottomright", -20, -1)
        WindowSetShowing("ChatWindowContainer", true)
        WindowSetAlpha("ChatWindowContainer", 1.0)
        ChatWindow.RefreshInputBarStyle()
    end

    -- 1. Handle live bottom-right resize dragging (top-left stays fixed, only right & bottom grow)
    if isResizingWndIdx then
        local rWnd = ChatWindow.Windows[isResizingWndIdx]
        if rWnd and rWnd.wndName and DoesWindowExist(rWnd.wndName) then
            WindowSetMoving(rWnd.wndName, false)
            WindowSetMovable(rWnd.wndName, false)
            local scale = rWnd.resizeScale or 1.0
            local mx = (SystemData and SystemData.MousePosition and SystemData.MousePosition.x) or rWnd.resizeMouseX or 0
            local my = (SystemData and SystemData.MousePosition and SystemData.MousePosition.y) or rWnd.resizeMouseY or 0
            local dx = (mx - (rWnd.resizeMouseX or mx)) / scale
            local dy = (my - (rWnd.resizeMouseY or my)) / scale

            local screenX, screenY = GetActualScreenResolution()
            local maxW = math.max(MIN_WINDOW_WIDTH, (screenX / scale) - (rWnd.resizeTopX or 0) - 8)
            local maxH = math.max(MIN_WINDOW_HEIGHT, (screenY / scale) - (rWnd.resizeTopY or 0) - 8)

            local newW = math.max(MIN_WINDOW_WIDTH, math.min(maxW, math.floor((rWnd.resizeStartW or 500) + dx + 0.5)))
            local newH = math.max(MIN_WINDOW_HEIGHT, math.min(maxH, math.floor((rWnd.resizeStartH or 225) + dy + 0.5)))

            WindowClearAnchors(rWnd.wndName)
            WindowAddAnchor(rWnd.wndName, "topleft", "Root", "topleft", rWnd.resizeTopX or 8, rWnd.resizeTopY or 600)
            if math.abs(newW - (rWnd.lastW or 0)) >= 1 or math.abs(newH - (rWnd.lastH or 0)) >= 1 then
                WindowSetDimensions(rWnd.wndName, newW, newH)
                ChatWindow.UpdateWindowChrome(isResizingWndIdx)
                ChatWindow.RenderWindow(isResizingWndIdx, true)
            end
        end
    end

    -- 2. Check if a chat window was moved by C++ native dragging or SnapUtils
    if initDone and not isResizingWndIdx and not ChatWindow.windowLocked and ChatWindow._AnchorsReady then
        for _, wnd in pairs(ChatWindow.Windows) do
            if wnd and wnd.wndName and DoesWindowExist(wnd.wndName) and not (WindowGetMoving and WindowGetMoving(wnd.wndName)) then
                local sx, sy = WindowGetScreenPosition(wnd.wndName)
                if type(sx) == "number" and type(sy) == "number" then
                    local scale = WindowGetScale(wnd.wndName) or 1.0
                    if scale <= 0 then scale = 1.0 end
                    local topX = math.floor(sx / scale + 0.5)
                    local topY = math.floor(sy / scale + 0.5)
                    if wnd.lastTopX ~= topX or wnd.lastTopY ~= topY then
                        wnd.lastTopX = topX
                        wnd.lastTopY = topY
                        wnd.savedX   = math.floor(sx + 0.5)
                        wnd.savedY   = math.floor(sy + 0.5)
                        ChatWindow._UserModifiedGeometry = true
                        WindowClearAnchors(wnd.wndName)
                        WindowAddAnchor(wnd.wndName, "topleft", "Root", "topleft", topX, topY)
                        bDirty = true
                    end
                end
            end
        end
    end

    -- 2b. Check if text input box focus changed or slash command typed
    local inputFocused = IsTextInputWindowActive()
    if inputFocused then
        ChatWindow.DoChatTextReplacement()
    end
    if ChatWindow._LastInputFocus ~= inputFocused then
        ChatWindow._LastInputFocus = inputFocused
        if ChatWindow.IsGlassMode() then
            ChatWindow.UpdateWindowChrome(1)
        elseif ChatWindow.autohide then
            ChatWindow.ApplyWindowOpacity(1)
        end
        ChatWindow.RefreshInputBarStyle()
    end

    -- 3. [BUG-092] 10Hz (0.10s) batched "Chat" TextLog sync & render (coalesces EM event message bursts)
    local dt = tonumber(elapsedTime) or 0.016
    ChatWindow._LogRenderAccum = (ChatWindow._LogRenderAccum or 0) + dt
    local pollInterval = (ChatWindow._DirtyLog or ChatWindow.IsGlassMode()) and 0.10 or 0.25
    if ChatWindow._LogRenderAccum >= pollInterval then
        ChatWindow._LogRenderAccum = 0
        if ChatWindow.IsGlassMode() then
            local overIdx = (SystemData and SystemData.MouseOverWindow and FindWindowIndexFromChild(SystemData.MouseOverWindow.name)) or nil
            for idxW, wnd in pairs(ChatWindow.Windows) do
                if wnd and wnd.wndName then
                    local nowOver = (overIdx == idxW) or IsMouseInsideWindow(wnd.wndName)
                    if (wnd.isMouseOver == true) ~= nowOver then
                        wnd.isMouseOver = nowOver
                        ChatWindow.UpdateWindowChrome(idxW)
                        if idxW == 1 then
                            ChatWindow.RefreshInputBarStyle()
                        end
                    end
                end
            end
        end
        local wasDirty = (ChatWindow._DirtyLog == true)
        ChatWindow._DirtyLog = false
        local logUpdated = ChatWindow.SyncLogEntries()
        if logUpdated or wasDirty then
            for idxW, _ in pairs(ChatWindow.Windows) do
                ChatWindow.RenderWindow(idxW, false)
            end
        end
    end

    -- 4. Periodic deferred save
    if fDirtyDelay > 0 then
        fDirtyDelay = math.max(0, fDirtyDelay - dt)
    elseif bDirty and initDone then
        ChatWindow.SaveSettings()
    end

    -- [BUG-403] Arm anchor readiness at the end of the first OnUpdate tick to prevent same-frame false drift
    ChatWindow._AnchorsReady = true
end

function ChatWindow.UpdateNewTextAlert(wndNum)
    if (SystemData.Settings.Interface.OverheadChat or SystemData.TextAlwaysShow) and SystemData.TextSourceID ~= -1 then
        if OverheadText and OverheadText.ShowOverheadText then
            OverheadText.ShowOverheadText()
        end
    end
    -- [BUG-092] Mark dirty for 10Hz batch render instead of synchronously re-rendering on every packet
    ChatWindow._DirtyLog = true
end

function ChatWindow.ScrollToBottom(windowId)
    windowId = tonumber(windowId) or 1
    if windowId <= 0 then
        windowId = GetMouseOverChatWindowIndex()
    end
    ChatWindow.RenderWindow(windowId, true)
end

function ChatWindow.UpdateChatSettings()
    ChatWindow.ResetScrollLimits()
end

function ChatWindow.ResetScrollLimits()
    ChatWindow.RefreshAllWindows(false)
end

----------------------------------------------------------------
-- Chat Input & Channel Switching Functions
----------------------------------------------------------------
function ChatWindow.Print(text, channelId)
    local validId = ChatSettings.Channels[SystemData.ChatLogFilters.SAY].id
    local logName = "Chat"
    if channelId and ChatSettings.Channels[channelId] ~= nil then
        validId = ChatSettings.Channels[channelId].id
        logName = ChatSettings.Channels[channelId].logName
    end
    TextLogAddEntry(logName, validId, text)
end

-- [BUG-342] Color-coded Skill Gain (sky blue) / Skill Loss (coral red) chat notification
-- Writes directly to C++ TextLog("Chat") with virtual filter ID 201/202 for Journal, ChatCopy, and /reloadui persistence.
local _skillFiltersRegistered = false
function ChatWindow.AddSkillChangeMessage(textW, isIncrease)
    if not textW or textW == L"" then return end
    local filterId = isIncrease and ChatWindow.FILTER_SKILL_GAIN or ChatWindow.FILTER_SKILL_LOSS
    local wroteVirtual = false

    if TextLogAddEntry then
        if not _skillFiltersRegistered then
            _skillFiltersRegistered = true
            if TextLogAddFilterType then
                pcall(TextLogAddFilterType, "Chat", ChatWindow.FILTER_SKILL_GAIN, L"")
                pcall(TextLogAddFilterType, "Chat", ChatWindow.FILTER_SKILL_LOSS, L"")
            end
        end
        local beforeNum = (TextLogGetNumEntries and TextLogGetNumEntries("Chat")) or -1
        local okAdd = pcall(TextLogAddEntry, "Chat", filterId, textW)
        if okAdd then
            local afterNum = (TextLogGetNumEntries and TextLogGetNumEntries("Chat")) or -1
            if afterNum > beforeNum then
                wroteVirtual = true
            elseif afterNum > 0 and TextLogGetEntry then
                local _, lastF = TextLogGetEntry("Chat", afterNum - 1)
                if lastF == filterId then
                    wroteVirtual = true
                end
            end
        end
    end

    if wroteVirtual then
        ChatWindow._DirtyLog = true
        if ChatWindow.SyncLogEntries then
            local updated = ChatWindow.SyncLogEntries()
            if updated then
                ChatWindow._DirtyLog = false
                for idxW, _ in pairs(ChatWindow.Windows) do
                    ChatWindow.RenderWindow(idxW, false)
                end
            end
        end
        return
    end

    if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
        PrintWStringToChatWindow(textW, SystemData.ChatLogFilters.SYSTEM)
    end
end
ChatWindow.AddStatChangeMessage = ChatWindow.AddSkillChangeMessage
function ChatWindow.AddWarningMessage(textW)
    return ChatWindow.AddSkillChangeMessage(textW, false)
end

function ChatWindow.UpdateCurrentChannel(icurChannel)
    if icurChannel ~= nil then
        prevChannel = icurChannel
        curChannel  = icurChannel
    end
end

function ChatWindow.FormatWhisperPrompt(iwhisperTarget)
    whisperTarget = iwhisperTarget
    local replacement = { iwhisperTarget, nil }
    return GetFormatStringFromTable("ChatStrings", StringTables.Chat.CHAT_CHANNEL_REPLACE_TELL, replacement)
end

function ChatWindow.SwitchToChatChannel(ichannelIdx, ichannelPrompt, iexistingText)
    if ichannelIdx == SystemData.ChatLogFilters.TELL_SEND and whisperTarget == nil then
        return
    end
    if not ichannelIdx or not ChatSettings.Channels[ichannelIdx] then
        ichannelIdx = SystemData.ChatLogFilters.SAY
        ichannelPrompt = ChatSettings.Channels[ichannelIdx].labelText
    end

    ChatWindow.UpdateCurrentChannel(ichannelIdx)

    local channelColor = ChatSettings.ChannelColors[ichannelIdx]
                      or ChatSettings.Channels[ichannelIdx].defaultColor
                      or { r = 215, g = 215, b = 1 }

    if DoesWindowExist("ChatWindowContainerTextInput") then
        TextEditBoxSetTextColor("ChatWindowContainerTextInput", channelColor.r, channelColor.g, channelColor.b)
        if iexistingText ~= nil then
            TextEditBoxSetText("ChatWindowContainerTextInput", iexistingText)
        else
            TextEditBoxSetText("ChatWindowContainerTextInput", L"")
        end
    end

    if DoesWindowExist("ChatWindowContainerChannelLabel") then
        LabelSetTextColor("ChatWindowContainerChannelLabel", channelColor.r, channelColor.g, channelColor.b)
        LabelSetText("ChatWindowContainerChannelLabel", ichannelPrompt or L"[SAY]:")
    end

    ChatWindow.RefreshInputBarStyle()
end

function ChatWindow.SwitchChannelWithExistingText(existingText)
    -- [BUG-405] Auto-reveal hidden ChatWindow (and detached windows) when user presses Enter so IME focus is never trapped invisibly
    local wasHidden = (DoesWindowExist("ChatWindow") and not WindowGetShowing("ChatWindow"))
    if wasHidden then
        WindowSetShowing("ChatWindow", true)
        if ChatWindow.Windows then
            for _, w in pairs(ChatWindow.Windows) do
                if w and w.wndName and DoesWindowExist(w.wndName) then
                    WindowSetShowing(w.wndName, true)
                end
            end
        end
        if ChatWindow.SyncLogEntries then pcall(ChatWindow.SyncLogEntries) end
        if ChatWindow.RefreshAllWindows then pcall(ChatWindow.RefreshAllWindows, true) end
    end
    WindowSetShowing("ChatWindowContainer", true)
    WindowSetShowing("ChatWindowContainerTextInput", true)
    WindowAssignFocus("ChatWindowContainerTextInput", true)

    if existingText == nil then
        existingText = L""
    end

    local targetCh = curChannel or prevChannel or SystemData.ChatLogFilters.SAY
    if targetCh == SystemData.ChatLogFilters.TELL_SEND and whisperTarget ~= nil then
        ChatWindow.SwitchToChatChannel(targetCh, ChatWindow.FormatWhisperPrompt(whisperTarget), existingText)
    elseif targetCh == SystemData.ChatLogFilters.GLOBAL_CHAT then
        ChatWindow.SwitchToGChatSelectedChannel(existingText)
    else
        if not ChatSettings.Channels[targetCh] then
            targetCh = SystemData.ChatLogFilters.SAY
        end
        ChatWindow.SwitchToChatChannel(targetCh, ChatSettings.Channels[targetCh].labelText, existingText)
    end
    WindowAssignFocus("ChatWindowContainerTextInput", true)
    ChatWindow._LastInputFocus = true
    if ChatWindow.IsGlassMode() then
        ChatWindow.UpdateWindowChrome(1)
    end
    ChatWindow.RefreshInputBarStyle()
end

function ChatWindow.OnEnterChatText()
    if not IsTextInputWindowActive() then
        ChatWindow.SwitchChannelWithExistingText(L"")
    end
end

function ChatWindow.ToggleInputText()
    if IsTextInputWindowActive() then
        ChatWindow.OnKeyEscape()
    else
        ChatWindow.OnEnterChatText()
    end
end

function ChatWindow.OnInputTextChanged()
    if IsTextInputWindowActive() then
        -- BUG-459: Channel switch via prefix (/p, /g, etc.) already triggers RefreshInputBarStyle inside SwitchToChatChannel.
        -- Do not call RefreshInputBarStyle unconditionally on every keystroke.
        ChatWindow.DoChatTextReplacement()
    end
end

function ChatWindow.OnKeyEnter()
    local chatChannel = L""
    local chatText    = (ChatWindowContainerTextInput and ChatWindowContainerTextInput.Text) or TextEditBoxGetText("ChatWindowContainerTextInput") or L""
    local activeCh    = curChannel or prevChannel or SystemData.ChatLogFilters.SAY

    if activeCh ~= nil and ChatSettings.Channels[activeCh] then
        chatChannel = ChatSettings.Channels[activeCh].serverCmd or L"/say"
        if activeCh == SystemData.ChatLogFilters.TELL_SEND then
            if whisperTarget ~= nil then
                chatChannel = chatChannel .. L" " .. whisperTarget
            else
                chatText = L""
            end
        end
    end

    if chatText ~= nil and chatText ~= L"" then
        SendChat(chatChannel, chatText)
    end

    ChatWindow.ResetTextBox()
    WindowAssignFocus("ChatWindowContainerTextInput", false)
    ChatWindow._LastInputFocus = false
    if ChatWindow.IsGlassMode() then
        ChatWindow.UpdateWindowChrome(1)
    elseif ChatWindow.autohide then
        ChatWindow.ApplyWindowOpacity(1)
    end
    ChatWindow.RefreshInputBarStyle()
end

function ChatWindow.OnKeyEscape()
    if ChatWindow._TabDrag then
        ChatWindow.CancelTabDrag()
        return
    end
    local hadText = false
    if DoesWindowExist("ChatWindowContainerTextInput") then
        local txt = TextEditBoxGetText("ChatWindowContainerTextInput")
        if txt ~= nil and txt ~= L"" then
            hadText = true
        end
    end
    ChatWindow.ResetTextBox()
    WindowAssignFocus("ChatWindowContainerTextInput", false)
    ChatWindow._LastInputFocus = false
    if ChatWindow.IsGlassMode() then
        ChatWindow.UpdateWindowChrome(1)
    elseif ChatWindow.autohide then
        ChatWindow.ApplyWindowOpacity(1)
    end
    ChatWindow.RefreshInputBarStyle()
    -- If the chat input box was empty when ESC was pressed, also toggle the ESC Main Menu!
    if not hadText and Actions and Actions.ToggleMainMenu then
        pcall(Actions.ToggleMainMenu)
    end
end

function ChatWindow.OnKeyTab()
    if curChannel == SystemData.ChatLogFilters.TELL_SEND then
        replyIndex = replyIndex + 1
        if replyIndex > SystemData.UserInput.ReplyListSize or SystemData.UserInput.ReplyToPlayerName[replyIndex] == L"" then
            replyIndex = 1
        end
        local newTarget = SystemData.UserInput.ReplyToPlayerName[replyIndex]
        if newTarget ~= L"" then
            prevChannel   = SystemData.ChatLogFilters.TELL_SEND
            whisperTarget = newTarget
            ChatWindow.SwitchChannelWithExistingText(ChatWindowContainerTextInput.Text)
        end
    else
        -- Cycle standard channels on Tab when not in whisper mode
        ChatWindow.OnCycleInputChannel()
    end
end

function ChatWindow.OnCycleInputChannel()
    local cycleOrder = {
        SystemData.ChatLogFilters.SAY,
        SystemData.ChatLogFilters.PARTY,
        SystemData.ChatLogFilters.GUILD,
        SystemData.ChatLogFilters.ALLIANCE,
        SystemData.ChatLogFilters.CUSTOM,
        SystemData.ChatLogFilters.YELL,
    }
    local activeCh = curChannel or prevChannel or SystemData.ChatLogFilters.SAY
    local nextCh   = cycleOrder[1]
    for i = 1, #cycleOrder do
        if cycleOrder[i] == activeCh then
            nextCh = cycleOrder[(i % #cycleOrder) + 1]
            break
        end
    end
    local existing = (ChatWindowContainerTextInput and ChatWindowContainerTextInput.Text) or L""
    ChatWindow.SwitchToChatChannel(nextCh, ChatSettings.Channels[nextCh].labelText, existing)
end

function ChatWindow.ResetTextBox()
    if DoesWindowExist("ChatWindowContainerTextInput") then
        TextEditBoxSetText("ChatWindowContainerTextInput", L"")
    end
    local activeCh = curChannel or prevChannel or SystemData.ChatLogFilters.SAY
    if not ChatSettings.Channels[activeCh] then
        activeCh = SystemData.ChatLogFilters.SAY
    end
    curChannel  = activeCh
    prevChannel = activeCh
    ChatWindow.RefreshInputBarStyle()
end

function ChatWindow.DoChatTextReplacement()
    if not ChatWindowContainerTextInput or not ChatWindowContainerTextInput.Text then return end
    local text = ChatWindowContainerTextInput.Text
    local spaceIdx = wstring.find(text, L" ", 1)

    if spaceIdx ~= nil and spaceIdx ~= 1 then
        local firstWord  = wstring.sub(text, 1, spaceIdx)
        local restOfLine = wstring.sub(text, spaceIdx + 1)

        if wstring.find(firstWord, L"/", 1) ~= 1 then return end

        for ixChannel, curCh in pairs(ChatSettings.Channels) do
            if IsSlashCommandInChannel(firstWord, curCh) then
                if ixChannel == SystemData.ChatLogFilters.TELL_SEND then
                    ChatWindow.HandleTellCommand(text, firstWord, spaceIdx, restOfLine)
                elseif firstWord == c_REPLY_COMMAND .. L" " and SystemData.UserInput.ReplyToPlayerName[replyIndex] ~= L"" then
                    ChatWindow.HandleTellCommand(text, firstWord, spaceIdx, restOfLine)
                elseif ixChannel == SystemData.ChatLogFilters.GLOBAL_CHAT then
                    ChatWindow.SwitchToGChatSelectedChannel(restOfLine)
                else
                    ChatWindow.SwitchToChatChannel(ixChannel, curCh.labelText, restOfLine)
                end
                return
            end
        end
    end
end

function ChatWindow.HandleTellCommand(itext, ifirstWord, ispaceIdx, iexistingText)
    local cursorPos     = ChatWindowContainerTextInput.CursorPos or wstring.len(itext)
    local textToExamine = wstring.sub(itext, 1, cursorPos)
    local space2Idx     = nil
    local whisperPrompt = nil
    local sendTell      = false

    if cursorPos > ispaceIdx + 1 then
        space2Idx = wstring.find(textToExamine, L" ", ispaceIdx + 1)
    end

    if space2Idx ~= nil and ifirstWord ~= c_TELL_TARGET_COMMAND then
        whisperPrompt = ChatWindow.FormatWhisperPrompt(wstring.sub(itext, ispaceIdx + 1, space2Idx - 1))
        iexistingText = wstring.sub(itext, cursorPos + 1)
        sendTell      = true
    elseif ifirstWord == c_TELL_TARGET_COMMAND .. L" " then
        whisperPrompt = ChatWindow.FormatWhisperPrompt(GameData.Player.Target.name)
        sendTell      = true
    elseif ifirstWord == c_REPLY_COMMAND .. L" " and SystemData.UserInput.ReplyToPlayerName[replyIndex] ~= L"" then
        whisperPrompt = ChatWindow.FormatWhisperPrompt(SystemData.UserInput.ReplyToPlayerName[replyIndex])
        sendTell      = true
    end

    if sendTell == true then
        ChatWindow.SwitchToChatChannel(SystemData.ChatLogFilters.TELL_SEND, whisperPrompt, iexistingText)
    end
end

----------------------------------------------------------------
-- Channel Selection Popup Menu
----------------------------------------------------------------
local function ApplyChannelButtonColor(btnName, chId, labelWStr)
    if not DoesWindowExist(btnName) then return end
    local col = ChatSettings.ChannelColors[chId]
             or (ChatSettings.Channels[chId] and ChatSettings.Channels[chId].defaultColor)
             or { r = 215, g = 215, b = 1 }
    WindowSetId(btnName, chId)
    if labelWStr then
        ButtonSetText(btnName, labelWStr)
    end
    ButtonSetTextColor(btnName, Button.ButtonState.NORMAL, col.r, col.g, col.b)
    ButtonSetTextColor(btnName, Button.ButtonState.HIGHLIGHTED, col.r, col.g, col.b)
    ButtonSetTextColor(btnName, Button.ButtonState.PRESSED, col.r, col.g, col.b)
    ButtonSetTextColor(btnName, Button.ButtonState.PRESSED_HIGHLIGHTED, col.r, col.g, col.b)
end

function ChatWindow.InitializeChannelMenuSelectionWindow()
    if not DoesWindowExist("ChatChannelSelectionWindow") then
        CreateWindow("ChatChannelSelectionWindow", false)
    end
    WindowSetShowing("ChatChannelSelectionWindow", false)

    ApplyChannelButtonColor("ChatChannelSelectionWindowSayButton",      SystemData.ChatLogFilters.SAY,      L"/Say")
    ApplyChannelButtonColor("ChatChannelSelectionWindowYellButton",     SystemData.ChatLogFilters.YELL,     L"/Yell")
    ApplyChannelButtonColor("ChatChannelSelectionWindowGuildButton",    SystemData.ChatLogFilters.GUILD,    L"/Guild")
    ApplyChannelButtonColor("ChatChannelSelectionWindowPartyButton",    SystemData.ChatLogFilters.PARTY,    L"/Party")
    ApplyChannelButtonColor("ChatChannelSelectionWindowAllianceButton", SystemData.ChatLogFilters.ALLIANCE, L"/Alliance")
    ApplyChannelButtonColor("ChatChannelSelectionWindowChatButton",     SystemData.ChatLogFilters.CUSTOM,   L"/Chat (Channel)")

    ChatWindow.firstGChatSelect = true
    ChatWindow.OnGChatRosterUpdate()
end

function ChatWindow.UpdateAllChannelColors()
    ApplyChannelButtonColor("ChatChannelSelectionWindowSayButton",      SystemData.ChatLogFilters.SAY)
    ApplyChannelButtonColor("ChatChannelSelectionWindowYellButton",     SystemData.ChatLogFilters.YELL)
    ApplyChannelButtonColor("ChatChannelSelectionWindowGuildButton",    SystemData.ChatLogFilters.GUILD)
    ApplyChannelButtonColor("ChatChannelSelectionWindowPartyButton",    SystemData.ChatLogFilters.PARTY)
    ApplyChannelButtonColor("ChatChannelSelectionWindowAllianceButton", SystemData.ChatLogFilters.ALLIANCE)
    ApplyChannelButtonColor("ChatChannelSelectionWindowChatButton",     SystemData.ChatLogFilters.CUSTOM)
    ChatWindow.RefreshInputBarStyle()
    ChatWindow.RefreshAllWindows(false)
end

function ChatWindow.OnOpenChannelMenu()
    if Tooltips and Tooltips.ClearTooltip then
        Tooltips.ClearTooltip()
    end
    if WindowGetShowing("ChatChannelSelectionWindow") == true then
        ChatWindow.HideChannelSelectionMenu()
    else
        WindowClearAnchors("ChatChannelSelectionWindow")
        WindowAddAnchor("ChatChannelSelectionWindow", "topleft", "ChatWindowContainer", "bottomleft", 0, -4)
        WindowSetShowing("ChatChannelSelectionWindow", true)
        WindowSetShowing("ChatChannelSelectionWindowSelection", false)
        WindowAssignFocus("ChatChannelSelectionWindow", true)
    end
end

function ChatWindow.HideChannelSelectionMenu()
    if DoesWindowExist("ChatChannelSelectionWindow") then
        WindowAssignFocus("ChatChannelSelectionWindow", false)
        WindowSetShowing("ChatChannelSelectionWindow", false)
    end
end

function ChatWindow.UpdateMenuSelection()
    local activeName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not activeName then return end
    local parentName = WindowGetParent(activeName)
    if not parentName or not DoesWindowExist(parentName .. "Selection") then return end
    WindowClearAnchors(parentName .. "Selection")
    WindowAddAnchor(parentName .. "Selection", "topleft", activeName, "topleft", -6, -4)
    WindowAddAnchor(parentName .. "Selection", "bottomright", activeName, "bottomright", -8, 4)
    WindowSetShowing(parentName .. "Selection", true)
end

function ChatWindow.SwitchToSelectedChannel()
    local windowId = WindowGetId(SystemData.ActiveWindow.name)
    if not windowId or not ChatSettings.Channels[windowId] then return end
    local chatChannelId = ChatSettings.Channels[windowId].id
    local existing = (ChatWindowContainerTextInput and ChatWindowContainerTextInput.Text) or L""
    ChatWindow.SwitchToChatChannel(chatChannelId, ChatSettings.Channels[chatChannelId].labelText, existing)
    ChatWindow.HideChannelSelectionMenu()
    WindowSetShowing("ChatWindowContainer", true)
    WindowAssignFocus("ChatWindowContainerTextInput", true)
    ChatWindow._LastInputFocus = true
    if ChatWindow.IsGlassMode() then
        ChatWindow.UpdateWindowChrome(1)
    end
    ChatWindow.RefreshInputBarStyle()
end

function ChatWindow.SwitchToGChatSelectedChannel(existingText)
    if existingText == nil then existingText = L"" end
    local chatChannelId = SystemData.ChatLogFilters.GLOBAL_CHAT
    WindowData.GChatIndex = ComboBoxGetSelectedMenuItem("ChatChannelSelectionWindowGChatActiveFriendSelectCombo")
    if (WindowData.GChatIndex <= 0) or (WindowData.GChatCount == 0) then
        return
    end
    if ChatWindow.firstGChatSelect then
        WindowData.GChatIndex = WindowData.GChatIndex - 1
        ChatWindow.firstGChatSelect = false
        ChatWindow.OnGChatRosterUpdate()
    end
    local friendName = L"[" .. towstring(WindowData.GChatNameList[WindowData.GChatIndex]) .. L"]:"
    ChatWindow.SwitchToChatChannel(chatChannelId, friendName, existingText)
    ChatWindow.HideChannelSelectionMenu()
    WindowSetShowing("ChatWindowContainer", true)
    WindowAssignFocus("ChatWindowContainerTextInput", true)
    ChatWindow.RefreshInputBarStyle()
    if GChatRoster and GChatRoster.SelectActiveFriend then
        GChatRoster.SelectActiveFriend(WindowData.GChatIndex)
    end
end

function ChatWindow.OnGChatRosterUpdate()
    if not DoesWindowExist("ChatChannelSelectionWindowGChatActiveFriendSelectCombo") then return end
    ComboBoxClearMenuItems("ChatChannelSelectionWindowGChatActiveFriendSelectCombo")
    if ChatWindow.firstGChatSelect then
        ComboBoxAddMenuItem("ChatChannelSelectionWindowGChatActiveFriendSelectCombo", L"")
    end
    if WindowData and WindowData.GChatCount and WindowData.GChatCount > 0 and WindowData.GChatNameList then
        for i = 1, WindowData.GChatCount do
            local friendName = WindowData.GChatNameList[i]
            if friendName then
                ComboBoxAddMenuItem("ChatChannelSelectionWindowGChatActiveFriendSelectCombo", friendName)
            end
        end
        if WindowData.GChatIndex and WindowData.GChatIndex > 0 and not ChatWindow.firstGChatSelect then
            ComboBoxSetSelectedMenuItem("ChatChannelSelectionWindowGChatActiveFriendSelectCombo", WindowData.GChatIndex)
        end
    else
        ChatWindow.firstGChatSelect = true
        if curChannel == SystemData.ChatLogFilters.GLOBAL_CHAT then
            ChatWindow.ResetTextBox()
        end
    end
end

function ChatWindow.OnLButtonDownProcessed()
    local overName = (SystemData.MouseOverWindow and SystemData.MouseOverWindow.name) or ""
    if string.find(overName, "ChatChannelSelectionWindow", 1, true)
       or string.find(overName, "ChatWindowContainerChannel", 1, true) then
        return
    end
    if SystemData.InputProcessed and SystemData.InputProcessed.LButtonDown == false then
        ChatWindow.HideMenu()
    end
end

function ChatWindow.OnRButtonDownProcessed()
    ChatWindow.HideMenu()
end

function ChatWindow.HideMenu()
    ChatWindow.HideChannelSelectionMenu()
end

----------------------------------------------------------------
-- Legacy Compatibility Stubs
----------------------------------------------------------------
function ChatWindow.PerformFadeIn(rootWindowIndex)
    ChatWindow.ApplyWindowOpacity(rootWindowIndex or 1)
end

function ChatWindow.PerformFadeOut(rootWindowIndex)
    ChatWindow.ApplyWindowOpacity(rootWindowIndex or 1)
end

function ChatWindow.OnDock(parentWindowName, childWindowName) end
function ChatWindow.OnUnDock(parentWindowName, childWindowName) end
function ChatWindow.OnSetTopDockWindow(newTopWindowName) end
function ChatWindow.OnSizeUpdated(width, height) end
function ChatWindow.OnSetMoving(bMoving) end
function ChatWindow.OnHotSpotMouseOver(hotSpotText, type, value) end
function ChatWindow.OnHotSpotClicked(hotSpotText, type, value) end

if Interface then
    function Interface.EnsureChatTimestampFix()
        -- Pure-Lua ScrollWindow renderer handles timestamps natively with zero wrapping bugs
    end
end
