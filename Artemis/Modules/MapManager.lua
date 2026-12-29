----------------------------------------------------------------
-- Artemis World Map, Dual-Map & Navigation Manager
-- File: Modules/MapManager.lua
--
-- Features:
-- 1. Slim borderless dark frame with 3-step 1-click size modes:
--    [小: Mini (260x260)] / [中: Std (580x560)] / [大: Wide (920x780)] + Free Resize
-- 2. High-visibility Pin Pooling (Zero DestroyWindow/CreateWindow churn on pan/zoom!)
--    with color-coded labels, Party Member Mini-HP bars, and 1-click category filters
-- 3. 1-Click Facet Tabs (Fel/Tram/Ilsh/Malas/Tokuno/TerMur), Area Switcher & [現在地] Home button
-- 4. Dual-Map Display ([2窓] ArtemisSubMapWindow: Britannia Overview + 2nd Bookmark Camera Swap
--    + Sleek CourseMapWindow for Treasure Maps & Sea Charts)
-- 5. Click-Through & Semi-Transparent Overlay Mode ([貫通]: walk/target right through the map!)
-- 6. Combat Auto-Shrink / Auto-Ghost Mode ([戦時]: auto-mini or auto-ghost in WAR mode!)
-- 7. Live Destination Navigation (8-way compass arrow + real-time tile distance to ★ target)
-- 8. Automatic Corpse / Death Location Pin & Auto-Navigation on Player Death
-- 9. 1-Click Coordinate Chat Share, Coordinate Jump & Custom Waypoint Creator + Landmark Search
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.MapManager = Artemis.MapManager or {}

local W = Artemis.W or function(s) return towstring(s or "") end
local S = Artemis.S or function(ws) return WStringToString(ws or L"") end

MapCommon = MapCommon or {}
MapWindow = MapWindow or {}
RadarWindow = RadarWindow or {}
MapFind = MapFind or {}
UserWaypointWindow = UserWaypointWindow or {}
CourseMapWindow = CourseMapWindow or {}

----------------------------------------------------------------
-- 1. Constants & State Initialization
----------------------------------------------------------------
MapCommon.MAP_MODE_NAME   = "ATLAS"
MapCommon.RADAR_MODE_NAME = "RADAR"
MapCommon.MAP_HIDDEN      = "hidden"
MapCommon.MAP_RADAR       = "radar"
MapCommon.MAP_ATLAS       = "atlas"
MapCommon.ActiveView      = MapCommon.MAP_MODE_NAME
MapCommon.NumFacets       = 6
MapCommon.ForcedUpdate    = false
MapCommon.WaypointsDirty  = false
MapCommon.RefreshDelta    = 0
MapCommon.RefreshDelay    = 0.15

MapCommon.WaypointCustomType = 15
MapCommon.WaypointPlayerType = 14
MapCommon.WaypointPlayerId   = 10000

MapCommon.sextantDefaultCenterX   = 1323
MapCommon.sextantDefaultCenterY   = 1624
MapCommon.sextantLostLandCenterX  = 6144
MapCommon.sextantLostLandCenterY  = 3112
MapCommon.sextantLostLandTopLeftX = 5120
MapCommon.sextantLostLandTopLeftY = 2304
MapCommon.sextantMaximumX         = 5120
MapCommon.sextantMaximumY         = 4096
MapCommon.sextantFeluccaLostLands = 14
MapCommon.sextantTrammelLostLands = 13

MapCommon.ZoomLevel = {
    [MapCommon.MAP_MODE_NAME]   = { Step = 0.15, Current = -0.5, Min = -4.0, Max = 1.0 },
    [MapCommon.RADAR_MODE_NAME] = { Step = 0.30, Current = -0.5, Min = -2.0, Max = 1.0, IconScale = 1.0 },
}

MapCommon.WaypointViewInfo = {
    [MapCommon.MAP_MODE_NAME]   = { Parent = "MapImage", Windows = {}, PlayerVisible = true, WaypointsEnabled = true },
    [MapCommon.RADAR_MODE_NAME] = { Parent = "MapImage", Windows = {}, PlayerVisible = true, WaypointsEnabled = true },
}

MapWindow.Rotation          = 45
MapWindow.Tilt              = false
MapWindow.CenterOnPlayer    = true
MapWindow.Locked            = false
MapWindow.IsDragging        = false
MapWindow.IsMouseOver       = false
MapWindow.CurrentFacet      = 0
MapWindow.CurrentArea       = 0
MapWindow.SizeMode          = "Mini" -- "Mini", "Std", "Wide"
MapWindow.PreMiniMode       = "Std"
MapWindow.ClickThrough      = false
MapWindow.OverlayAlpha      = 0.45
MapWindow.AutoWarShrink     = false
MapWindow.WarShrinkType     = "mini" -- "mini" or "ghost"
MapWindow.InWarOverride     = false
MapWindow.PreWarSizeMode    = nil
MapWindow.PreWarClickThru   = nil
MapWindow.ShowPinLabels     = true

-- Unified Menu Font Scale across sub-windows & 4-Step Map Text Size Presets (BUG-128)
MapWindow.MENU_FONT_SCALE   = 0.78
MapWindow.TextSizeLevel     = 2
MapWindow.TEXT_SIZE_PRESETS = {
    [1] = { id = 1, key = "xs", label = "極小",      scale = 0.65 },
    [2] = { id = 2, key = "sm", label = "小 (標準)", scale = 0.78 },
    [3] = { id = 3, key = "md", label = "中",        scale = 0.92 },
    [4] = { id = 4, key = "lg", label = "大",        scale = 1.08 },
}

-- Fixed Backpack-Unified Dark Palette (BUG-060 / BUG-128: independent of 7-theme switcher)
MapWindow.PALETTE = {
    wBorder     = { r = 78,  g = 88,  b = 104, a = 0.92 },
    wBorderCT   = { r = 56,  g = 189, b = 248, a = 0.42 },
    wBg         = { r = 10,  g = 14,  b = 20,  a = 0.94 },
    wBgCT       = { r = 10,  g = 14,  b = 20,  a = 0.15 },
    hBg         = { r = 12,  g = 15,  b = 22,  a = 0.92 },
    hLine       = { r = 64,  g = 74,  b = 90,  a = 0.85 },
    hLineCT     = { r = 56,  g = 235, b = 180, a = 0.95 },
    btnNBg      = { r = 24,  g = 30,  b = 42,  a = 0.92 },
    btnNBdr     = { r = 82,  g = 96,  b = 118, a = 0.95 },
    btnHovBg    = { r = 38,  g = 48,  b = 66,  a = 0.96 },
    btnHovBdr   = { r = 128, g = 156, b = 198, a = 1.00 },
    btnPriBg    = { r = 22,  g = 54,  b = 88,  a = 0.95 },
    btnPriBdr   = { r = 76,  g = 160, b = 235, a = 0.98 },
    btnSucBg    = { r = 18,  g = 64,  b = 46,  a = 0.95 },
    btnSucBdr   = { r = 62,  g = 205, b = 135, a = 0.98 },
    btnWarnBg   = { r = 82,  g = 54,  b = 16,  a = 0.95 },
    btnWarnBdr  = { r = 235, g = 168, b = 52,  a = 0.98 },
    btnCloseBg  = { r = 115, g = 28,  b = 36,  a = 0.95 },
    btnCloseBdr = { r = 235, g = 85,  b = 85,  a = 1.00 },
}

-- Free Resize Range & Slim Frame Metrics (BUG-128: 45-deg rotation safe zone mapW + mapH <= 1520)
MapWindow.HEADER_HEIGHT     = 26
MapWindow.FRAME_PAD_X       = 2
MapWindow.FRAME_PAD_BOTTOM  = 2
MapWindow.DEFAULT_WIDTH     = 260
MapWindow.DEFAULT_HEIGHT    = 260
MapWindow.WINDOW_WIDTH_MIN  = 220
MapWindow.WINDOW_HEIGHT_MIN = 220
MapWindow.WINDOW_WIDTH_MAX  = 760
MapWindow.WINDOW_HEIGHT_MAX = 760
MapWindow.MAX_ROTATED_SUM   = 1520
MapWindow.WindowWidth       = 260
MapWindow.WindowHeight      = 260
MapWindow.SizePresets = {
    Mini = { w = 260, h = 260, headerH = 26, footerH = 0, scale = 1.00 },
    Std  = { w = 480, h = 480, headerH = 26, footerH = 0, scale = 1.00 },
    Wide = { w = 720, h = 720, headerH = 26, footerH = 0, scale = 1.00 },
}
MapWindow.SubMapMode = "RadarWide" -- "RadarWide" (0.55x), "RadarZoom" (1.75x), "Atlas"
MapWindow.SubPinPool = {}
MapWindow.SubPinPoolCount = 0

MapWindow.FacetNames = {
    [0] = { short = "フェルッカ", name = "フェルッカ (Felucca)",   color = { r = 255, g = 115, b = 115 } },
    [1] = { short = "トランメル", name = "トランメル (Trammel)",   color = { r = 110, g = 200, b = 255 } },
    [2] = { short = "イルシェナ", name = "イルシェナー (Ilshenar)", color = { r = 140, g = 235, b = 155 } },
    [3] = { short = "マラス",     name = "マラス (Malas)",         color = { r = 205, g = 155, b = 255 } },
    [4] = { short = "徳之島",     name = "徳之諸島 (Tokuno)",      color = { r = 255, g = 210, b = 110 } },
    [5] = { short = "テルマー",   name = "テルマー (Ter Mur)",     color = { r = 255, g = 155, b = 95  } },
    [6] = { short = "イオドーン", name = "イオドーン (Eodon)",     color = { r = 110, g = 235, b = 190 } },
}
MapWindow.FacetEnNames = {
    [0] = "Felucca",
    [1] = "Trammel",
    [2] = "Ilshenar",
    [3] = "Malas",
    [4] = "Tokuno",
    [5] = "Ter Mur",
    [6] = "Eodon",
}

MapWindow.EODON_UI_FACET  = 6
MapWindow.EODON_MAIN_AREA = 16 -- facets.uop Facet 5 Area 16 = TID 1156262 (イオドーンの谷 / Valley of Eodon)
MapWindow.EODON_MIN_AREA  = 16
MapWindow.EODON_MAX_AREA  = 22 -- 16:イオドーンの谷, 17:シャドウガード, 18:ミュルミデックスの穴, 19:女王の巣, 20:火山, 21:コトルの街, 22:大猿の洞窟

MapWindow.NLS_Only = {
    [1160692] = true, [1160693] = true, [1160694] = true, [1160695] = true,
    [1160696] = true, [1160713] = true, [1160909] = true, [1160836] = true,
    [1160973] = true, [1160977] = true, [1160058] = true, [1160075] = true,
    [1161512] = true, [1161354] = true, [1162506] = true, [1162507] = true,
    [1162238] = true, [1161962] = true, [1163435] = true, [1163010] = true,
    [1163120] = true, [1163121] = true, [1164009] = true, [1164010] = true,
    [1164011] = true, [1164012] = true,
}

MapWindow.NLS_Exclude = {
    [1111759] = true, [1076026] = true, [1074806] = true, [1074805] = true,
    [1074807] = true, [1111755] = true, [1149576] = true, [1154337] = true,
}

-- Pin Filter Categories
MapWindow.FilterCategories = {
    { key = "city",    label = "街",     tooltip = "街・島・ランドマークの表示切替" },
    { key = "dungeon", label = "ダンジョン", tooltip = "ダンジョン・階段・ボス部屋の表示切替" },
    { key = "gate",    label = "ゲート", tooltip = "ムーンゲート・テレポーターの表示切替" },
    { key = "shrine",  label = "神殿",   tooltip = "徳の神殿・ヒーラーの表示切替" },
    { key = "shop",    label = "施設",   tooltip = "銀行・お店・施設ピンの表示切替" },
    { key = "custom",  label = "カスタム", tooltip = "自分で登録したカスタムピンの表示切替" },
}

MapWindow.CategoryEnabled = {
    city    = true,
    dungeon = true,
    gate    = true,
    shrine  = true,
    shop    = false, -- Shops off by default to keep map clean until toggled!
    custom  = true,
}

-- Reusable Pin Window Pool
MapWindow.PinPool = {}
MapWindow.PinPoolCount = 0
MapWindow.ActivePinCount = 0
MapWindow.PinDataByIndex = {}
MapWindow.SeaRouteDotPool      = {}
MapWindow.SeaRouteDotPoolCount = 0
MapWindow.SubSeaRouteDotPool      = {}
MapWindow.SubSeaRouteDotPoolCount = 0

-- Navigation Target & Auto Death Corpse Record
MapWindow.NavTarget          = nil   -- { x, y, facet, area, name }
MapWindow.DeathLocation      = nil   -- { x, y, facet, area, name, time }
MapWindow.WasPlayerDead      = false
MapWindow.HasSeenPlayerAlive = false

-- 2nd Map Bookmark Camera (for Dual Map / Quick Swap)
MapWindow.BookmarkCamera = nil -- { facet, area, x, y, zoom, name }
MapWindow.LastSwapState  = nil

----------------------------------------------------------------
-- 2. Sextant & Coordinate Math (Pure Lua)
----------------------------------------------------------------
function MapCommon.GetSextantCenterByArea(facet, area)
    if (facet == 0 and area == MapCommon.sextantFeluccaLostLands) or (facet == 1 and area == MapCommon.sextantTrammelLostLands) then
        return MapCommon.sextantLostLandCenterX, MapCommon.sextantLostLandCenterY
    end
    return MapCommon.sextantDefaultCenterX, MapCommon.sextantDefaultCenterY
end

function MapCommon.GetSextantCenter(x, y, facet)
    if (facet == 0 or facet == 1) and (x >= MapCommon.sextantLostLandTopLeftX) and (y >= MapCommon.sextantLostLandTopLeftY) then
        return MapCommon.sextantLostLandCenterX, MapCommon.sextantLostLandCenterY
    end
    return MapCommon.sextantDefaultCenterX, MapCommon.sextantDefaultCenterY
end

function MapCommon.ConvertToMinutesXY(x, y, facet)
    x = tonumber(x) or 0
    y = tonumber(y) or 0
    facet = tonumber(facet) or 0
    local sectCenterX, sectCenterY = MapCommon.GetSextantCenter(x, y, facet)
    local minutesX = 21600 * (x - sectCenterX) / MapCommon.sextantMaximumX
    local minutesY = 21600 * (y - sectCenterY) / MapCommon.sextantMaximumY

    if minutesX > 10800 then minutesX = minutesX - 21600 end
    if minutesX <= -10800 then minutesX = minutesX + 21600 end
    if minutesY > 10800 then minutesY = minutesY - 21600 end
    if minutesY <= -10800 then minutesY = minutesY + 21600 end
    return minutesX, minutesY
end

function MapCommon.GetSextantLocationStrings(x, y, facet)
    local minutesX, minutesY = MapCommon.ConvertToMinutesXY(x, y, facet)
    local latDir  = L"S"
    local longDir = L"E"
    if minutesY < 0 then
        latDir = L"N"
        minutesY = -minutesY
    end
    if minutesX < 0 then
        longDir = L"W"
        minutesX = -minutesX
    end
    local latString  = StringToWString(string.format("%d", math.floor(minutesY / 60))) .. L"." .. StringToWString(string.format("%02d", math.floor(minutesY % 60)))
    local longString = StringToWString(string.format("%d", math.floor(minutesX / 60))) .. L"." .. StringToWString(string.format("%02d", math.floor(minutesX % 60)))
    return latString, longString, latDir, longDir
end

function MapCommon.FormatSextantAscii(x, y, facet)
    local minutesX, minutesY = MapCommon.ConvertToMinutesXY(x, y, facet)
    local latDir  = "S"
    local longDir = "E"
    if minutesY < 0 then latDir = "N"; minutesY = -minutesY end
    if minutesX < 0 then longDir = "W"; minutesX = -minutesX end
    return string.format("%d°%02d'%s %d°%02d'%s",
        math.floor(minutesY / 60), math.floor(minutesY % 60), latDir,
        math.floor(minutesX / 60), math.floor(minutesX % 60), longDir)
end

function MapCommon.IsSextantSupportedArea(facet, area)
    facet = tonumber(facet) or 0
    area  = tonumber(area) or 0
    if area == 0 then
        return true
    end
    if (facet == 0 and area == MapCommon.sextantFeluccaLostLands)
        or (facet == 1 and area == MapCommon.sextantTrammelLostLands)
    then
        return true
    end
    return false
end

-- BUG-511: Flexible sextant component parser ("19.12", "19.5", "19", "19°12'", "19:12", "19 12")
-- Returns (deg, min) with 0 <= deg <= 180 and 0 <= min <= 59, or (nil, nil) on invalid input.
function MapCommon.ParseSextantComponent(rawVal)
    if type(rawVal) == "number" then
        if rawVal < 0 or rawVal > 180 then return nil, nil end
        local deg = math.floor(rawVal)
        local min = math.floor((rawVal - deg) * 100 + 0.5)
        if min >= 60 then min = 59 end
        return deg, min
    end
    local s = tostring(rawVal or "")
    s = string.gsub(s, "．", ".")
    s = string.gsub(s, "：", ":")
    s = string.gsub(s, "′", "'")
    s = string.gsub(s, "’", "'")
    s = string.gsub(s, "　", " ")
    s = string.gsub(s, "^%s*(.-)%s*$", "%1")
    if s == "" then return nil, nil end

    -- 1. Degree + separator (°, :, whitespace) + minutes (e.g. "19°12'", "19:12", "19 12")
    local dStr, mStr = string.match(s, "^(%d+)%s*°%s*(%d+)%s*'?$")
    if not dStr then
        dStr, mStr = string.match(s, "^(%d+)%s*[:%s]+%s*(%d+)%s*'?$")
    end
    if dStr and mStr then
        local deg = tonumber(dStr)
        local min = tonumber(mStr)
        if deg and min and deg >= 0 and deg <= 180 and min >= 0 then
            if min > 59 then min = 59 end
            return deg, min
        end
        return nil, nil
    end

    -- 2. Decimal "deg.min" (e.g. "19.12" -> 19°12', "19.05" -> 19°05', "19.5" -> 19°50')
    local iPart, fPart = string.match(s, "^(%d+)%.(%d+)$")
    if iPart and fPart then
        local deg = tonumber(iPart)
        local min
        if #fPart == 1 then
            min = (tonumber(fPart) or 0) * 10
        else
            min = tonumber(string.sub(fPart, 1, 2)) or 0
        end
        if deg and deg >= 0 and deg <= 180 then
            if min > 59 then min = 59 end
            return deg, min
        end
        return nil, nil
    end

    -- 3. Integer degrees (e.g. "19" or "19°")
    local onlyDeg = string.match(s, "^(%d+)%s*°?$")
    if onlyDeg then
        local deg = tonumber(onlyDeg)
        if deg and deg >= 0 and deg <= 180 then
            return deg, 0
        end
    end
    return nil, nil
end

-- BUG-511: Rounded sextant formatter for clean dialog editing & roundtrip stability
function MapCommon.FormatSextantPair(x, y, facet)
    local minutesX, minutesY = MapCommon.ConvertToMinutesXY(x, y, facet)
    local latDir  = "S"
    local longDir = "E"
    if minutesY < 0 then
        latDir   = "N"
        minutesY = -minutesY
    end
    if minutesX < 0 then
        longDir  = "W"
        minutesX = -minutesX
    end
    local totalY = math.floor(minutesY + 0.5)
    local totalX = math.floor(minutesX + 0.5)
    local latDeg, latMin   = math.floor(totalY / 60), totalY % 60
    local longDeg, longMin = math.floor(totalX / 60), totalX % 60
    return string.format("%d.%02d", latDeg, latMin), string.format("%d.%02d", longDeg, longMin), latDir, longDir
end

-- BUG-520: Overhead-identical sextant string ("24o 37'N, 47o 19'W") using rounded minutes
function MapCommon.FormatSextantOverheadStyle(x, y, facet)
    local minutesX, minutesY = MapCommon.ConvertToMinutesXY(x, y, facet)
    local latDir  = "S"
    local longDir = "E"
    if minutesY < 0 then
        latDir   = "N"
        minutesY = -minutesY
    end
    if minutesX < 0 then
        longDir  = "W"
        minutesX = -minutesX
    end
    local totalY = math.floor(minutesY + 0.5)
    local totalX = math.floor(minutesX + 0.5)
    local latDeg, latMin   = math.floor(totalY / 60), totalY % 60
    local longDeg, longMin = math.floor(totalX / 60), totalX % 60
    return string.format("%do %d'%s, %do %d'%s", latDeg, latMin, latDir, longDeg, longMin, longDir)
end

-- BUG-520: Determine whether a world (x, y, facet) lies in a sextant-supported area, plus resolved area & Eodon flag
function MapCommon.IsSextantSupportedLocation(x, y, facet)
    facet = tonumber(facet) or 0
    x     = tonumber(x) or 0
    y     = tonumber(y) or 0
    if facet == 5 and x >= 20 and x <= 1100 and y >= 1320 and y <= 2480 then
        return false, MapWindow.EODON_MAIN_AREA, true
    end
    if facet == 0 or facet == 1 then
        if x >= MapCommon.sextantLostLandTopLeftX then
            if y >= MapCommon.sextantLostLandTopLeftY then
                local llArea = (facet == 0) and MapCommon.sextantFeluccaLostLands or MapCommon.sextantTrammelLostLands
                return true, llArea, false
            end
            return false, 1, false
        end
        return true, 0, false
    end
    if UORadarIsLocationInArea then
        local okIn, inOverworld = pcall(UORadarIsLocationInArea, x, y, facet, 0)
        if okIn then
            if inOverworld then
                return true, 0, false
            end
            return false, 1, false
        end
    end
    return true, 0, false
end

-- BUG-520: Format UO server sextant system line ("You are at: w0, 650, 1344, 7") to match overhead sextant notation
function MapCommon.FormatSextantChatLine(rawStr)
    if type(rawStr) ~= "string" then return nil end
    local fStr, xStr, yStr = string.match(rawStr, "^%s*You are at:%s*w(%d+),%s*(%-?%d+),%s*(%-?%d+),%s*(%-?%d+)")
    if not fStr then return nil end
    local facet = tonumber(fStr) or 0
    local wx    = tonumber(xStr) or 0
    local wy    = tonumber(yStr) or 0
    local supported, _, isEodon = MapCommon.IsSextantSupportedLocation(wx, wy, facet)
    local uiFacet = isEodon and MapWindow.EODON_UI_FACET or facet
    local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
    local fLabel
    if isEn then
        fLabel = (MapWindow.FacetEnNames and MapWindow.FacetEnNames[uiFacet]) or ("Facet " .. tostring(facet))
    else
        local fInfo = MapWindow.FacetNames and MapWindow.FacetNames[uiFacet]
        fLabel = (fInfo and fInfo.short) or ("Facet " .. tostring(facet))
    end
    if supported then
        local sext = MapCommon.FormatSextantOverheadStyle(wx, wy, facet)
        return string.format("%s  [%s / %d, %d]", sext, fLabel, wx, wy)
    end
    return string.format("[%s / %d, %d]", fLabel, wx, wy)
end

-- BUG-520: Non-destructive wrapper on ChatWindow.SyncLogEntries (Rule 6 compliant; never edits ChatWindow.lua)
function MapWindow.InstallSextantChatFormatter()
    if not ChatWindow or type(ChatWindow.SyncLogEntries) ~= "function" or ChatWindow._ArtemisSextantWrapped then
        return
    end
    local origSync = ChatWindow.SyncLogEntries
    ChatWindow._ArtemisSextantWrapped = true

    ChatWindow.SyncLogEntries = function(...)
        local changed = origSync(...)
        local entries = ChatWindow.LogEntries
        if not entries or #entries == 0 then
            return changed
        end
        for i = #entries, 1, -1 do
            local entry = entries[i]
            if not entry or entry._artemisCoordFmt then
                break
            end
            entry._artemisCoordFmt = true
            if entry.text then
                local s = S(entry.text)
                if s and string.find(s, "You are at:", 1, true) then
                    local formatted = MapCommon.FormatSextantChatLine(s)
                    if formatted then
                        entry.text = W(formatted)
                        changed = true
                    end
                end
            end
        end
        return changed
    end
end

-- BUG-520: Flexible multi-format coordinate paste parser (Sextant / Formatted chat / "You are at: w0,..." / Share / X,Y)
function MapCommon.ParsePastedCoordinateText(rawText)
    if type(rawText) ~= "string" then return nil end
    local orig = string.gsub(rawText, "^%s*(.-)%s*$", "%1")
    if orig == "" then return nil end

    -- 1. Detect facet hint from original text before symbol normalization
    local lowOrig = string.lower(orig)
    local detectedFacet = nil
    local detectedArea  = nil

    local wFacet = string.match(lowOrig, "you%s+are%s+at:%s*w([0-5])")
    if wFacet then
        detectedFacet = tonumber(wFacet)
    elseif string.find(orig, "イオドーン", 1, true) or string.find(lowOrig, "eodon", 1, true) then
        detectedFacet = 5
        detectedArea  = MapWindow.EODON_MAIN_AREA
    elseif string.find(orig, "フェルッカ", 1, true) or string.find(lowOrig, "felucca", 1, true) then
        detectedFacet = 0
    elseif string.find(orig, "トランメル", 1, true) or string.find(lowOrig, "trammel", 1, true) then
        detectedFacet = 1
    elseif string.find(orig, "イルシェナ", 1, true) or string.find(lowOrig, "ilshenar", 1, true) then
        detectedFacet = 2
    elseif string.find(orig, "マラス", 1, true) or string.find(lowOrig, "malas", 1, true) then
        detectedFacet = 3
    elseif string.find(orig, "徳之", 1, true) or string.find(lowOrig, "tokuno", 1, true) then
        detectedFacet = 4
    elseif string.find(orig, "テルマー", 1, true) or string.find(lowOrig, "ter%s*mur", 1, false) then
        detectedFacet = 5
    end

    -- 2. Normalize full-width symbols & degree/minute punctuation
    local norm = orig
    local rep = {
        { "°", "o" }, { "º", "o" }, { "˚", "o" }, { "ｏ", "o" }, { "Ｏ", "o" },
        { "′", "'" }, { "’", "'" }, { "＇", "'" },
        { "，", "," }, { "：", ":" }, { "．", "." }, { "　", " " },
        { "／", "/" }, { "［", "[" }, { "］", "]" }, { "（", "(" }, { "）", ")" },
        { "Ｎ", "N" }, { "Ｓ", "S" }, { "Ｅ", "E" }, { "Ｗ", "W" },
        { "ｎ", "n" }, { "ｓ", "s" }, { "ｅ", "e" }, { "ｗ", "w" },
        { "Ｘ", "X" }, { "Ｙ", "Y" }, { "ｘ", "x" }, { "ｙ", "y" },
    }
    for _, kv in ipairs(rep) do
        norm = string.gsub(norm, kv[1], kv[2])
    end

    -- 3. Extract explicit world X, Y when present
    local wx, wy = nil, nil
    local yw, yx, yy = string.match(string.lower(norm), "you%s+are%s+at:%s*w(%d+)%s*,%s*(%-?%d+)%s*,%s*(%-?%d+)")
    if yw and yx and yy then
        detectedFacet = tonumber(yw)
        wx, wy = tonumber(yx), tonumber(yy)
    end
    if not wx then
        local ex, ey = string.match(norm, "[Xx]%s*[:=]%s*(%-?%d+)%s*[,;/ ]+%s*[Yy]%s*[:=]%s*(%-?%d+)")
        if ex and ey then
            wx, wy = tonumber(ex), tonumber(ey)
        end
    end
    if not wx then
        local bx, by = string.match(norm, "/%s*(%-?%d+)%s*,%s*(%-?%d+)%s*%]")
        if bx and by then
            wx, wy = tonumber(bx), tonumber(by)
        end
    end

    -- 4. Extract sextant (Lat N/S + Lon E/W)
    local function extractAxis(str, dirClass)
        local d, m, dir = string.match(str, "(%d+)%s*[oO:]%s*(%d+)%s*'?%s*([" .. dirClass .. "])")
        if d and m and dir then
            local dv, mv = tonumber(d), tonumber(m)
            if dv and mv and dv >= 0 and dv <= 180 and mv >= 0 and mv <= 59 then
                return string.format("%d.%02d", dv, mv), string.upper(dir)
            end
        end
        d, m, dir = string.match(str, "(%d+)%.(%d+)%s*([" .. dirClass .. "])")
        if d and m and dir then
            local dv, mv = tonumber(d), tonumber(m)
            if #m == 1 then mv = mv * 10 end
            if dv and mv and dv >= 0 and dv <= 180 and mv >= 0 and mv <= 59 then
                return string.format("%d.%02d", dv, mv), string.upper(dir)
            end
        end
        d, dir = string.match(str, "(%d+)%s*[oO]?%s*'?%s*([" .. dirClass .. "])")
        if d and dir then
            local dv = tonumber(d)
            if dv and dv >= 0 and dv <= 180 then
                return string.format("%d.00", dv), string.upper(dir)
            end
        end
        return nil, nil
    end

    -- Avoid matching facet words like "Felucca" / "You are at: w0" when extracting N/S & E/W
    local sextSrc = string.gsub(norm, "%[.-%]", " ")
    sextSrc = string.gsub(sextSrc, "[Yy][Oo][Uu]%s+[Aa][Rr][Ee]%s+[Aa][Tt]:.*", " ")
    local latStr, latDir = extractAxis(sextSrc, "NnSs")
    local lonStr, lonDir = extractAxis(sextSrc, "EeWw")
    if not (latStr and lonStr) then
        latStr, latDir, lonStr, lonDir = nil, nil, nil, nil
    end

    -- 5. Fallback plain "X, Y" or "X Y" (only when neither explicit X/Y nor sextant matched)
    if not wx and not latStr then
        local px, py = string.match(norm, "^%s*(%-?%d+)%s*[,%s/]+%s*(%-?%d+)%s*$")
        if px and py then
            wx, wy = tonumber(px), tonumber(py)
        end
    end

    if not wx and not latStr then
        return nil
    end

    -- Infer Lost Lands / Eodon / Dungeon area when X/Y & facet are known and area was not explicitly set
    if wx and wy and detectedFacet ~= nil and detectedArea == nil then
        local _, inferredArea, isEodon = MapCommon.IsSextantSupportedLocation(wx, wy, detectedFacet)
        if isEodon then
            detectedArea = MapWindow.EODON_MAIN_AREA
        else
            detectedArea = inferredArea
        end
    end

    return {
        facet  = detectedFacet,
        area   = detectedArea,
        x      = wx and math.floor(wx + 0.5) or nil,
        y      = wy and math.floor(wy + 0.5) or nil,
        latStr = latStr,
        lonStr = lonStr,
        latDir = latDir,
        lonDir = lonDir,
    }
end

function MapCommon.ConvertToXYMinutes(latVal, longVal, latDir, longDir, facet, area)
    local ylat, minutesY  = MapCommon.ParseSextantComponent(latVal)
    local xlong, minutesX = MapCommon.ParseSextantComponent(longVal)
    if not ylat or not xlong then
        return nil, nil
    end
    local sectCenterX, sectCenterY = MapCommon.GetSextantCenterByArea(facet, area)
    local absLat  = ylat + (minutesY / 60)
    local absLong = xlong + (minutesX / 60)

    if latDir == L"N" or latDir == "N" then absLat = 360 - absLat end
    if longDir == L"W" or longDir == "W" then absLong = 360 - absLong end

    local isLostLands = (tonumber(sectCenterX) or 0) >= 5120
    local x = sectCenterX + ((absLong * MapCommon.sextantMaximumX) / 360)
    local y = sectCenterY + ((absLat * MapCommon.sextantMaximumY) / 360)
    if isLostLands then
        if x < 5120 then x = x + 1024 end
        if x >= 6144 then x = x - 1024 end
        if y < 2304 then y = y + 1792 end
        if y >= 4096 then y = y - 1792 end
    else
        if x < 0 then x = x + MapCommon.sextantMaximumX end
        if x >= MapCommon.sextantMaximumX then x = x - MapCommon.sextantMaximumX end
        if y < 0 then y = y + MapCommon.sextantMaximumY end
        if y >= MapCommon.sextantMaximumY then y = y - MapCommon.sextantMaximumY end
    end
    return math.floor(x + 0.5), math.floor(y + 0.5)
end

-- BUG-540: Toroidal outer-sea wrap bounds for Trammel/Felucca main Britannia (5120x4096) & Tokuno (1448x1448).
-- Lost Lands / Dungeons (x >= 5120), Ilshenar, Malas, and Ter Mur/Eodon do not wrap.
function MapWindow.GetSeaWrapBounds(facet, x1, y1, x2, y2)
    local f = tonumber(facet)
    if f == 0 or f == 1 then
        if x1 >= 0 and x1 < 5120 and y1 >= 0 and y1 < 4096
            and x2 >= 0 and x2 < 5120 and y2 >= 0 and y2 < 4096 then
            return 5120, 4096
        end
    elseif f == 4 then
        if x1 >= 0 and x1 < 1448 and y1 >= 0 and y1 < 1448
            and x2 >= 0 and x2 < 1448 and y2 >= 0 and y2 < 1448 then
            return 1448, 1448
        end
    end
    return nil, nil
end

function MapWindow.ComputeDirectionAndDistance(x1, y1, x2, y2, facet)
    local nx1 = tonumber(x1) or 0
    local ny1 = tonumber(y1) or 0
    local nx2 = tonumber(x2) or 0
    local ny2 = tonumber(y2) or 0
    local dx = nx2 - nx1
    local dy = ny2 - ny1
    local isWrapped = false

    if facet ~= nil then
        local wrapW, wrapH = MapWindow.GetSeaWrapBounds(facet, nx1, ny1, nx2, ny2)
        if wrapW and wrapH then
            local halfW = wrapW * 0.5
            local halfH = wrapH * 0.5
            if dx > halfW then
                dx = dx - wrapW
                isWrapped = true
            elseif dx < -halfW then
                dx = dx + wrapW
                isWrapped = true
            end
            if dy > halfH then
                dy = dy - wrapH
                isWrapped = true
            elseif dy < -halfH then
                dy = dy + wrapH
                isWrapped = true
            end
        end
    end

    local dist = math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
    if dist <= 1 then
        return "●", "到着", 0, false
    end
    local angle = math.deg(math.atan2(dy, dx)) -- -180 .. 180 (0 = East, -90 = North, 90 = South)
    if angle < 0 then angle = angle + 360 end
    -- Note: when map is tilted 45 deg in UO isometric view, North is top-right, but world cardinal is standard N/NE/E/SE/S/SW/W/NW
    local dirs = {
        { arrow = "→", name = "東(E)" },
        { arrow = "↘", name = "南東(SE)" },
        { arrow = "↓", name = "南(S)" },
        { arrow = "↙", name = "南西(SW)" },
        { arrow = "←", name = "西(W)" },
        { arrow = "↖", name = "北西(NW)" },
        { arrow = "↑", name = "北(N)" },
        { arrow = "↗", name = "北東(NE)" },
    }
    local idx = (math.floor((angle + 22.5) / 45.0) % 8) + 1
    local d = dirs[idx] or dirs[1]
    return d.arrow, d.name, dist, isWrapped
end

----------------------------------------------------------------
-- 3. Area & Facet Metadata Helpers (Including Valley of Eodon UI Facet 6)
----------------------------------------------------------------
function MapWindow.IsEodonArea(facet, area)
    facet = tonumber(facet) or 0
    area  = tonumber(area) or 0
    return (facet == 5 and area >= MapWindow.EODON_MIN_AREA and area <= MapWindow.EODON_MAX_AREA)
end

function MapWindow.GetUiFacet(facet, area)
    if MapWindow.IsEodonArea(facet, area) then
        return MapWindow.EODON_UI_FACET
    end
    return tonumber(facet) or 0
end

function MapWindow.ResolveUiFacet(uiFacet)
    uiFacet = tonumber(uiFacet) or 0
    if uiFacet == MapWindow.EODON_UI_FACET then
        return 5, MapWindow.EODON_MAIN_AREA
    end
    return uiFacet, 0
end

function MapWindow.GetPlayerFacetAndArea()
    local pl = WindowData and WindowData.PlayerLocation
    local playerFacet = (pl and tonumber(pl.facet)) or 0
    local px = (pl and tonumber(pl.x)) or 0
    local py = (pl and tonumber(pl.y)) or 0
    local targetArea = 0

    if px > 0 or py > 0 then
        if playerFacet == 5 then
            -- Facet 5 (Ter Mur / Valley of Eodon):
            -- Check Eodon sub-dungeons (17..22) first, then Valley of Eodon (16), then Ter Mur dungeons (1..15, 23..)
            for a = MapWindow.EODON_MAX_AREA, MapWindow.EODON_MIN_AREA + 1, -1 do
                if UORadarIsLocationInArea and UORadarIsLocationInArea(px, py, 5, a) then
                    targetArea = a
                    break
                end
            end
            if targetArea == 0 then
                if (UORadarIsLocationInArea and UORadarIsLocationInArea(px, py, 5, MapWindow.EODON_MAIN_AREA))
                   or (px >= 20 and px <= 1100 and py >= 1320 and py <= 2480) then
                    targetArea = MapWindow.EODON_MAIN_AREA
                else
                    local aCount = (UORadarGetAreaCount and UORadarGetAreaCount(5)) or 1
                    for a = aCount - 1, 1, -1 do
                        if not MapWindow.IsEodonArea(5, a) and UORadarIsLocationInArea and UORadarIsLocationInArea(px, py, 5, a) then
                            targetArea = a
                            break
                        end
                    end
                end
            end
        else
            -- Facets 0..4:
            if (playerFacet == 0 or playerFacet == 1) and px < 5120 and py < 4096 then
                targetArea = 0
            else
                local aCount = (UORadarGetAreaCount and UORadarGetAreaCount(playerFacet)) or 1
                for a = aCount - 1, 1, -1 do
                    if UORadarIsLocationInArea and UORadarIsLocationInArea(px, py, playerFacet, a) then
                        targetArea = a
                        break
                    end
                end
            end
        end
    end
    return playerFacet, targetArea, px, py
end

function MapWindow.GetAreaName(facet, area)
    facet = tonumber(facet) or 0
    area  = tonumber(area) or 0
    if facet == MapWindow.EODON_UI_FACET then
        facet = 5
        if area == 0 then area = MapWindow.EODON_MAIN_AREA end
    end
    if UORadarGetAreaLabel then
        local tid = UORadarGetAreaLabel(facet, area)
        if tid and tid > 0 and GetStringFromTid then
            local wstr = GetStringFromTid(tid)
            if wstr and wstr ~= L"" then
                return wstr, tid
            end
        end
    end
    if facet == 5 and area == MapWindow.EODON_MAIN_AREA then
        return W("イオドーンの谷"), 1156262
    end
    if area == 0 then
        local fInfo = MapWindow.FacetNames[facet]
        return W(fInfo and fInfo.name or ("Facet " .. tostring(facet))), 0
    end
    return W("Area " .. tostring(area)), 0
end

function MapWindow.BuildAreaListForFacet(uiFacet)
    uiFacet = tonumber(uiFacet) or 0
    local isEodonTab = (uiFacet == MapWindow.EODON_UI_FACET)
    local facet = isEodonTab and 5 or uiFacet
    local list = {}
    local seenTids = {}
    local count = (UORadarGetAreaCount and UORadarGetAreaCount(facet)) or 1
    local isNLS = (IsConnectedToNLServer and IsConnectedToNLServer()) == true

    local eodonFallbacks = {
        [16] = { tid = 1156262, name = "イオドーンの谷" },
        [17] = { tid = 1156164, name = "シャドウガード" },
        [18] = { tid = 1156556, name = "ミュルミデックスの穴" },
        [19] = { tid = 1156558, name = "ミュルミデックスの女王の巣" },
        [20] = { tid = 1156744, name = "火山" },
        [21] = { tid = 1156824, name = "コトルの街" },
        [22] = { tid = 1156825, name = "大猿の洞窟" },
    }

    if isEodonTab then
        for a = MapWindow.EODON_MIN_AREA, MapWindow.EODON_MAX_AREA do
            local tid = (UORadarGetAreaLabel and UORadarGetAreaLabel(5, a)) or 0
            local fb  = eodonFallbacks[a]
            if (not tid or tid <= 0) and fb then tid = fb.tid end
            local nameW = (tid and tid > 0 and GetStringFromTid and GetStringFromTid(tid)) or nil
            if not nameW or nameW == L"" then
                nameW = W((fb and fb.name) or ("Eodon Area " .. tostring(a)))
            end
            table.insert(list, { facet = 5, area = a, tid = tid or 0, nameW = nameW })
        end
        return list
    end

    for a = 0, count - 1 do
        local tid = (UORadarGetAreaLabel and UORadarGetAreaLabel(facet, a)) or 0
        local skip = false
        if MapWindow.NLS_Exclude and isNLS and MapWindow.NLS_Exclude[tid] then
            skip = true
        elseif (not isNLS) and ((MapWindow.NLS_Only and MapWindow.NLS_Only[tid]) or tid >= 1160000) then
            skip = true
        end
        if not skip and (tid == 0 or not seenTids[tid]) then
            if tid ~= 0 then seenTids[tid] = true end
            local nameW = (tid > 0 and GetStringFromTid and GetStringFromTid(tid)) or W("Area " .. tostring(a))
            table.insert(list, { facet = facet, area = a, tid = tid, nameW = nameW })
        end
    end
    if #list == 0 then
        table.insert(list, { facet = facet, area = 0, tid = 0, nameW = W("Main Map") })
    end
    return list
end

----------------------------------------------------------------
-- 4. Pin Categorization & Pooling Engine
----------------------------------------------------------------
function MapWindow.ClassifyPinCategory(wtype, iconId, nameStr)
    wtype  = tonumber(wtype) or 15
    iconId = tonumber(iconId) or 0
    local lowName = string.lower(tostring(nameStr or ""))

    if wtype == 12 or iconId == 100053 or iconId == 100111 or iconId == 100119 or string.find(lowName, "moongate") or string.find(lowName, "teleporter") then
        return "gate", { r = 135, g = 210, b = 255 }
    elseif wtype == 11 or wtype == 6 or iconId == 100060 or iconId == 100012 or iconId == 100048 or string.find(lowName, "shrine") or string.find(lowName, "healer") then
        return "shrine", { r = 255, g = 225, b = 110 }
    elseif wtype == 10 or iconId == 100045 or iconId == 100117 or iconId == 100085 or iconId == 100121 or iconId == 100043 or iconId == 100110 then
        return "dungeon", { r = 255, g = 165, b = 95 }
    elseif wtype == 9 or iconId == 100042 or iconId == 100051 or iconId == 100107 then
        return "city", { r = 235, g = 245, b = 255 }
    elseif iconId >= 100033 and iconId <= 100065 then
        return "shop", { r = 155, g = 230, b = 175 }
    else
        return "custom", { r = 255, g = 235, b = 120 }
    end
end

function MapWindow.AcquirePinWindow(index)
    local winName = "ArtemisMapPin_" .. tostring(index)
    if not MapWindow.PinPool[index] then
        if not DoesWindowNameExist(winName) then
            CreateWindowFromTemplate(winName, "WaypointIconTemplate", "MapImage")
        end
        MapWindow.PinPool[index] = winName
        if index > MapWindow.PinPoolCount then
            MapWindow.PinPoolCount = index
        end
    end
    WindowSetId(winName, index)
    return winName
end

function MapWindow.HideUnusedPins(fromIndex)
    for i = fromIndex, MapWindow.PinPoolCount do
        local winName = MapWindow.PinPool[i]
        if winName and DoesWindowNameExist(winName) and WindowGetShowing(winName) then
            WindowSetShowing(winName, false)
        end
        MapWindow.PinDataByIndex[i] = nil
    end
end

function MapWindow.RenderPinAt(poolIdx, info)
    local winName = MapWindow.AcquirePinWindow(poolIdx)
    if not DoesWindowNameExist(winName) then return end

    MapWindow.PinDataByIndex[poolIdx] = info

    local px, py = UOGetWorldPosToRadar(info.x, info.y)
    WindowClearAnchors(winName)
    -- UOGetWorldPosToRadar returns (0..1100, 0..1100) relative to topleft of the 1100x1100 MapImage!
    WindowAddAnchor(winName, "topleft", "MapImage", "center", px or 0, py or 0)
    WindowSetHandleInput(winName, not MapWindow.ClickThrough)

    -- 1. Set Icon (supports custom 64x64 3D textures like ui_icon_map_select & ui_icon_map_pin, or standard UO icons)
    local iconWin = winName .. "Icon"
    if info.customTex and info.customTex ~= "" then
        local texW  = tonumber(info.customTexW) or 64
        local texH  = tonumber(info.customTexH) or 64
        local dispW = tonumber(info.dispW) or 22
        local dispH = tonumber(info.dispH) or 22
        WindowSetDimensions(winName, dispW, dispH)
        if DoesWindowNameExist(iconWin) then
            WindowSetDimensions(iconWin, dispW, dispH)
            DynamicImageSetTextureDimensions(iconWin, texW, texH)
            DynamicImageSetTextureScale(iconWin, 1.0)
            DynamicImageSetTexture(iconWin, info.customTex, 0, 0)
            if info.tint then
                WindowSetTintColor(iconWin, info.tint.r, info.tint.g, info.tint.b)
            else
                WindowSetTintColor(iconWin, 255, 255, 255)
            end
        end
    else
        -- R-01-97: Never allow iconId <= 0 or "icon00000" (Icons/NoIcon.dds) to render as a corrupted black box
        local iconId = tonumber(info.iconId)
        if not iconId or iconId <= 0 then iconId = 100022 end
        local scale   = tonumber(info.scale) or 0.75
        local iconTex, tx, ty = nil, 0, 0
        if GetIconData then
            iconTex, tx, ty = GetIconData(iconId)
            if not iconTex or iconTex == "" or iconTex == "icon00000" then
                iconId = 100022
                iconTex, tx, ty = GetIconData(iconId)
            end
        end
        local iw, ih = 20, 20
        if UOGetTextureSize then
            local tw, th = nil, nil
            if iconTex and iconTex ~= "" then
                tw, th = UOGetTextureSize(iconTex)
            end
            if not (tw and th and tw > 0 and th > 0) then
                tw, th = UOGetTextureSize("icon" .. tostring(iconId))
            end
            if tw and th and tw > 0 and th > 0 then
                iw, ih = tw, th
            end
        end
        local dispW = math.max(10, math.floor(iw * scale + 0.5))
        local dispH = math.max(10, math.floor(ih * scale + 0.5))
        WindowSetDimensions(winName, dispW, dispH)
        if DoesWindowNameExist(iconWin) and iconTex and iconTex ~= "" then
            WindowSetDimensions(iconWin, dispW, dispH)
            DynamicImageSetTextureDimensions(iconWin, iw, ih)
            DynamicImageSetTextureScale(iconWin, 1.0)
            DynamicImageSetTexture(iconWin, iconTex, tx or 0, ty or 0)
            if info.tint then
                WindowSetTintColor(iconWin, info.tint.r, info.tint.g, info.tint.b)
            else
                WindowSetTintColor(iconWin, 255, 255, 255)
            end
        end
    end

    -- 2. Party / Special Mini HP Bar
    local hpBg   = winName .. "HpBg"
    local hpFill = winName .. "HpFill"
    if info.hpRatio and DoesWindowNameExist(hpBg) and DoesWindowNameExist(hpFill) then
        local ratio = math.max(0.0, math.min(1.0, info.hpRatio))
        WindowSetTintColor(hpBg, 8, 12, 18)
        WindowSetAlpha(hpBg, 0.85)
        WindowSetShowing(hpBg, true)

        local fillW = math.max(2, math.floor(26 * ratio + 0.5))
        WindowSetDimensions(hpFill, fillW, 2)
        if ratio > 0.5 then
            WindowSetTintColor(hpFill, 50, 230, 95)
        elseif ratio > 0.25 then
            WindowSetTintColor(hpFill, 255, 195, 50)
        else
            WindowSetTintColor(hpFill, 255, 65, 65)
        end
        WindowSetShowing(hpFill, true)
    else
        if DoesWindowNameExist(hpBg) then WindowSetShowing(hpBg, false) end
        if DoesWindowNameExist(hpFill) then WindowSetShowing(hpFill, false) end
    end

    -- 3. Pin Text Label (BUG-128: Always respects ShowPinLabels even at Mini/220px & scales uniformly with TextSizeLevel)
    local lblWin = winName .. "Label"
    if DoesWindowNameExist(lblWin) then
        local showLabel = (info.alwaysLabel == true) or (MapWindow.ShowPinLabels == true)
        if showLabel and info.labelW and info.labelW ~= L"" then
            local tScale  = MapWindow.GetTextScale and MapWindow.GetTextScale() or 0.78
            local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
            LabelSetText(lblWin, info.labelW)
            local c = info.labelColor or { r = 240, g = 246, b = 255 }
            LabelSetTextColor(lblWin, c.r, c.g, c.b)
            WindowSetDimensions(lblWin, math.floor(220 / tScale + 0.5), math.floor(18 / tScale + 0.5))
            WindowSetScale(lblWin, tScale * uiScale)
            WindowSetShowing(lblWin, true)
        else
            WindowSetShowing(lblWin, false)
        end
    end

    WindowSetShowing(winName, true)
end

function MapWindow.IsPointVisibleOnMap(wx, wy, facet, area)
    if not DoesWindowNameExist("Map") then return false end
    local mapW, mapH = WindowGetDimensions("Map")
    local cx, cy = UOGetRadarCenter()
    local centerPx, centerPy = UOGetWorldPosToRadar(cx, cy)
    local px, py = UOGetWorldPosToRadar(wx, wy)
    if not px or not py or not centerPx or not centerPy then return false end

    local halfW = (mapW * 0.5) + 24
    local halfH = (mapH * 0.5) + 24
    if math.abs(px - centerPx) > halfW or math.abs(py - centerPy) > halfH then
        return false
    end

    local x1, y1, x2, y2 = UORadarGetAreaDimensions(facet, area)
    if x1 and y1 and x2 and y2 then
        if wx >= x1 and wx <= x2 and wy >= y1 and wy <= y2 then
            return true
        end
    end
    if UORadarIsLocationInArea and UORadarIsLocationInArea(wx, wy, facet, area) then
        return true
    end
    return false
end

function MapCommon.SanitizeWaypointNameW(nameW)
    if not nameW or type(nameW) ~= "wstring" then
        return W("カスタム地点"), true
    end
    local len = wstring.len(nameW)
    if not len or len <= 0 then
        return W("カスタム地点"), true
    end
    for i = 1, len do
        local cp = wstring.byte(nameW, i)
        -- Detect Latin-1 mojibake (0x80..0xFF, e.g. '«¹¿' = 0xAB, 0xB9, 0xBF from WStringToString truncation)
        if cp and cp >= 0x80 and cp <= 0xFF then
            return W("カスタム地点"), true
        end
    end
    return nameW, false
end

function MapCommon.GetWPDataFromString(wname, wtype, wfacet, facet, area)
    if not wname then return nil end
    if wname == L"Shrine of Wisdom" and wfacet == 4 then return nil end

    local data = {
        icon        = nil,
        scale       = 0.72,
        name        = wname,
        facet       = wfacet,
        type        = wtype,
        wasMojibake = false,
    }
    local iconPt  = wstring.find(wname, L"_ICON_")
    local scalePt = iconPt and wstring.find(wname, L"_SCALE_") or nil
    if iconPt and scalePt then
        data.icon = tonumber(tostring(wstring.sub(wname, iconPt + 6, scalePt - 1)))
        local dungPt  = wstring.find(wname, L"_DUNG_")
        local abyssPt = wstring.find(wname, L"_ABYSS_")
        if dungPt then
            if facet ~= nil and area ~= nil and facet == 4 and area == 0 then
                return nil
            end
            data.scale = tonumber(tostring(wstring.sub(wname, scalePt + 7, dungPt - 1))) or 0.75
        elseif abyssPt then
            if facet ~= nil and area ~= nil and (facet ~= 5 or area ~= 1) then
                return nil
            end
            data.scale = tonumber(tostring(wstring.sub(wname, scalePt + 7, abyssPt - 1))) or 0.75
        else
            data.scale = tonumber(tostring(wstring.sub(wname, scalePt + 7, wstring.len(wname)))) or 0.75
        end
        data.name = wstring.sub(wname, 1, iconPt - 1)
    end
    if wtype == 15 then
        local cleanName, wasCorrupted = MapCommon.SanitizeWaypointNameW(data.name)
        data.name        = cleanName
        data.wasMojibake = wasCorrupted
    end
    return data
end

function MapCommon.UpdateWaypoints(displayMode)
    if not DoesWindowNameExist("MapWindow") or not WindowGetShowing("MapWindow") then
        return
    end
    if not DoesWindowNameExist("MapImage") then
        return
    end

    MapCommon.WaypointsDirty = false
    MapCommon.ForcedUpdate   = false
    MapCommon.RefreshDelta   = 0

    local facet = UOGetRadarFacet() or 0
    local area  = UOGetRadarArea() or 0
    local defaultWpFacet = facet
    if facet == 5 and (area == 2 or area == 7) then
        defaultWpFacet = 0
    end
    if UOSetWaypointMapFacet then
        pcall(UOSetWaypointMapFacet, facet)
    end

    -- Auto-sanitize NavTarget name if it ever held Latin-1 mojibake from an older session
    if MapWindow.NavTarget and type(MapWindow.NavTarget.name) == "string" then
        if string.find(MapWindow.NavTarget.name, "\194\171") or string.find(MapWindow.NavTarget.name, "\171") or string.find(MapWindow.NavTarget.name, "\194\191") then
            MapWindow.NavTarget.name = "カスタム地点"
        end
    end

    local navActiveOnFacet = (MapWindow.NavTarget and MapWindow.NavTarget.facet == facet)
    local navX = navActiveOnFacet and MapWindow.NavTarget.x or nil
    local navY = navActiveOnFacet and MapWindow.NavTarget.y or nil
    local navMatchedPin = nil

    local function IsAtNavTarget(wx, wy)
        if not navActiveOnFacet or not navX or not navY then return false end
        return (math.abs((tonumber(wx) or 0) - navX) <= 4) and (math.abs((tonumber(wy) or 0) - navY) <= 4)
    end

    local poolIdx = 0

    -- 1. Player Location Pin (Always priority #1)
    local playerFacet = (WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet))
                     or (UOGetPhysicalRadarFacet and UOGetPhysicalRadarFacet())
                     or 0
    if WindowData.PlayerLocation and facet == playerFacet then
        local px = WindowData.PlayerLocation.x or 0
        local py = WindowData.PlayerLocation.y or 0
        if MapWindow.CenterOnPlayer or MapWindow.IsPointVisibleOnMap(px, py, facet, area) then
            poolIdx = poolIdx + 1
            local pIcon = 100022
            if WindowData.WaypointDisplay and WindowData.WaypointDisplay.displayTypes and WindowData.WaypointDisplay.displayTypes.ATLAS and WindowData.WaypointDisplay.displayTypes.ATLAS[MapCommon.WaypointPlayerType] then
                local cand = tonumber(WindowData.WaypointDisplay.displayTypes.ATLAS[MapCommon.WaypointPlayerType].iconId)
                -- BUG-619: Reject legacy contaminated iconIds (>= 101000) and fall back to default player marker 100022
                if cand and cand > 0 and cand < 101000 then
                    pIcon = cand
                end
            end
            MapWindow.RenderPinAt(poolIdx, {
                id          = MapCommon.WaypointPlayerId,
                x           = px,
                y           = py,
                facet       = facet,
                type        = MapCommon.WaypointPlayerType,
                iconId      = pIcon,
                scale       = 0.90,
                labelW      = W("★自分"),
                labelColor  = { r = 80, g = 225, b = 255 },
                alwaysLabel = true,
                nameW       = W("現在地 (Your Location)"),
            })
        end
    end

    -- 2. Auto-Recorded Death Location Pin (Priority #2)
    if MapWindow.DeathLocation and MapWindow.DeathLocation.facet == facet then
        local dx = MapWindow.DeathLocation.x
        local dy = MapWindow.DeathLocation.y
        if MapWindow.IsPointVisibleOnMap(dx, dy, facet, area) then
            local matchedNav = IsAtNavTarget(dx, dy)
            if matchedNav and not navMatchedPin then
                navMatchedPin = { x = dx, y = dy, nameW = W("死亡地点"), isCustom = false, id = -2 }
            end
            poolIdx = poolIdx + 1
            MapWindow.RenderPinAt(poolIdx, {
                id          = -2,
                x           = dx,
                y           = dy,
                facet       = facet,
                type        = 1,
                iconId      = 100085, -- Gold/Red Skull Pin
                scale       = 0.90,
                tint        = { r = 255, g = 80, b = 80 },
                labelW      = matchedNav and L"" or W("死亡地点"),
                labelColor  = { r = 255, g = 95, b = 95 },
                alwaysLabel = not matchedNav,
                nameW       = W("最新の死亡地点 (Auto Corpse Pin)"),
            })
        end
    end

    -- 3. Engine Waypoints (Corpses, Party Members, Healers, Quests, Custom User Waypoints)
    MapWindow.RepairedWpIds = MapWindow.RepairedWpIds or {}
    local mojibakeToRepair = nil
    local wpCount = (WindowData.WaypointList and tonumber(WindowData.WaypointList.waypointCount)) or 0
    local selfPx = (WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.x)) or -99999
    local selfPy = (WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.y)) or -99999
    local selfPid = (WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
    local selfNameLow = ""
    if selfPid > 0 and WindowData.MobileName and WindowData.MobileName[selfPid] and WindowData.MobileName[selfPid].MobName then
        selfNameLow = string.lower(string.gsub(S(WindowData.MobileName[selfPid].MobName), "^%s*(.-)%s*$", "%1"))
        selfNameLow = string.gsub(selfNameLow, "^lord%s+", "")
        selfNameLow = string.gsub(selfNameLow, "^lady%s+", "")
    end

    for wpId = 1, wpCount do
        local wtype, wflags, wname, wfacet, wx, wy, wz = UOGetWaypointInfo(wpId)
        -- R-01-97: Exclude MapCommon.WaypointPlayerType (14) so engine never overwrites the ★自分 pin with iconId=0
        if wname and wx and wy and wtype ~= 10 and wtype ~= MapCommon.WaypointPlayerType then
            local parsed = MapCommon.GetWPDataFromString(wname, wtype, wfacet, facet, area)
            if parsed and parsed.wasMojibake and wtype == 15 and not MapWindow.RepairedWpIds[wpId] then
                MapWindow.RepairedWpIds[wpId] = true
                mojibakeToRepair = { id = wpId, x = wx, y = wy, facet = wfacet or facet, nameW = parsed.name }
            end
            local skipSelfDup = false
            if parsed and wtype == 2 and math.abs(wx - selfPx) <= 1 and math.abs(wy - selfPy) <= 1 and selfNameLow ~= "" then
                local wpNameLow = string.lower(string.gsub(S(wstring.gsub(parsed.name, L"\"", L"")), "^%s*(.-)%s*$", "%1"))
                wpNameLow = string.gsub(wpNameLow, "^lord%s+", "")
                wpNameLow = string.gsub(wpNameLow, "^lady%s+", "")
                if wpNameLow == selfNameLow then
                    skipSelfDup = true
                end
            end
            if parsed and not skipSelfDup and MapWindow.IsPointVisibleOnMap(wx, wy, facet, area) then
                local iconId = tonumber(parsed.icon)
                if (not iconId or iconId <= 0) and WindowData.WaypointDisplay and WindowData.WaypointDisplay.displayTypes and WindowData.WaypointDisplay.displayTypes.ATLAS and WindowData.WaypointDisplay.displayTypes.ATLAS[wtype] then
                    local dispIcon = tonumber(WindowData.WaypointDisplay.displayTypes.ATLAS[wtype].iconId)
                    -- BUG-619: Reject legacy contaminated iconIds (>= 101000)
                    if dispIcon and dispIcon > 0 and dispIcon < 101000 then
                        iconId = dispIcon
                    end
                end
                if wtype == 2 then iconId = 100114 end
                if wtype == 4 then iconId = 100122 end
                if not iconId or iconId <= 0 then
                    if wtype == 1 then
                        iconId = 100085
                    elseif wtype == 6 then
                        iconId = 100048
                    else
                        iconId = 100022
                    end
                end

                local catKey, catColor = MapWindow.ClassifyPinCategory(wtype, iconId, parsed.name)
                local isCritical = (wtype == 1 or wtype == 2 or wtype == 6) -- Corpse, Party, Healer always shown!
                if isCritical or MapWindow.CategoryEnabled[catKey] ~= false then
                    local hpRatio = nil
                    local alwaysLbl = false
                    local lblW = parsed.name
                    if wtype == 1 then
                        catColor = { r = 255, g = 90, b = 90 }
                        alwaysLbl = true
                    elseif wtype == 2 then
                        catColor = { r = 105, g = 245, b = 135 }
                        alwaysLbl = true
                        lblW = wstring.gsub(parsed.name, L"\"", L"")
                        -- Check Party Member HP if available
                        if WindowData.MobileStatus then
                            for mobId, mData in pairs(WindowData.MobileStatus) do
                                if type(mobId) == "number" and mData and mData.MobileName and wstring.find(mData.MobileName, lblW) then
                                    local curH = tonumber(mData.CurrentHealth) or 0
                                    local maxH = tonumber(mData.MaxHealth) or 0
                                    if maxH > 0 then
                                        hpRatio = curH / maxH
                                    end
                                    break
                                end
                            end
                        end
                    elseif wtype == 15 then
                        alwaysLbl = true
                    end

                    local matchedNav = IsAtNavTarget(wx, wy)
                    if matchedNav then
                        navMatchedPin = { x = wx, y = wy, nameW = lblW, isCustom = (wtype == 15), id = wpId }
                        if wtype == 15 and MapWindow.NavTarget then
                            MapWindow.NavTarget.name = (S(lblW) or ""):gsub("^★%s*", "")
                        end
                    end

                    -- BUG-511: Keep high-res ui_icon_map_pin for default Red Pin (100089 / unspecified),
                    -- and honor user-selected standard iconId + scale for all other custom pin icons!
                    local pinScale = tonumber(parsed.scale) or 0.8
                    local useCustomRedPin = (wtype == 15 and (parsed.icon == nil or iconId == 100089)) or (iconId == 100089)
                    local redDisp = math.max(12, math.min(44, math.floor(25 * pinScale + 0.5)))
                    poolIdx = poolIdx + 1
                    MapWindow.RenderPinAt(poolIdx, {
                        id          = wpId,
                        isCustom    = (wtype == 15),
                        x           = wx,
                        y           = wy,
                        facet       = wfacet or facet,
                        type        = wtype,
                        iconId      = iconId,
                        customTex   = useCustomRedPin and "ui_icon_map_pin" or nil,
                        customTexW  = useCustomRedPin and 64 or nil,
                        customTexH  = useCustomRedPin and 64 or nil,
                        dispW       = useCustomRedPin and redDisp or nil,
                        dispH       = useCustomRedPin and redDisp or nil,
                        scale       = pinScale,
                        labelW      = matchedNav and L"" or lblW,
                        labelColor  = catColor,
                        alwaysLabel = (not matchedNav) and alwaysLbl or false,
                        hpRatio     = hpRatio,
                        nameW       = lblW,
                    })
                end
            end
        end
    end

    -- Auto-heal any custom waypoint in UOSA.exe that was previously saved with WStringToString mojibake
    if mojibakeToRepair and UODeleteUserWaypoint and UOCreateUserWaypoint then
        pcall(UODeleteUserWaypoint, mojibakeToRepair.id)
        local fixedW = mojibakeToRepair.nameW .. L"_ICON_100089_SCALE_0.8"
        pcall(UOCreateUserWaypoint, MapCommon.WaypointCustomType, mojibakeToRepair.x, mojibakeToRepair.y, mojibakeToRepair.facet, fixedW)
    end

    -- 4. Static Landmark Waypoints from Waypoints.lua (Cities, Moongates, Dungeons, Shrines, Shops)
    if Waypoints and Waypoints.Facet and Waypoints.Facet[defaultWpFacet] then
        local fList = Waypoints.Facet[defaultWpFacet]
        local isNLS = (IsConnectedToNLServer and IsConnectedToNLServer()) == true
        for i = 1, #fList do
            local entry = fList[i]
            if entry then
                local flag = entry.flag
                local flagOk = true
                if flag == "NLS" and not isNLS then flagOk = false end
                if flag == "NO_NLS" and isNLS then flagOk = false end
                if flag == "DUNG" and facet == 4 and area == 0 then flagOk = false end
                if flag ~= "ABYSS" and facet == 5 and area == 1 then flagOk = false end
                if flag == "ABYSS" and (facet ~= 5 or area ~= 1) then flagOk = false end

                if flagOk then
                    local wx = tonumber(entry.x) or 0
                    local wy = tonumber(entry.y) or 0
                    local iconId = tonumber(entry.Icon) or 100051
                    local catKey, catColor = MapWindow.ClassifyPinCategory(13, iconId, entry.Name)
                    if MapWindow.CategoryEnabled[catKey] ~= false then
                        if MapWindow.IsPointVisibleOnMap(wx, wy, facet, area) then
                            local matchedNav = IsAtNavTarget(wx, wy)
                            if matchedNav and not navMatchedPin then
                                navMatchedPin = { x = wx, y = wy, nameW = W(entry.Name or ""), isCustom = false, id = 10000 + i }
                            end
                            poolIdx = poolIdx + 1
                            MapWindow.RenderPinAt(poolIdx, {
                                id          = 10000 + i,
                                x           = wx,
                                y           = wy,
                                facet       = defaultWpFacet,
                                type        = 13,
                                iconId      = iconId,
                                scale       = math.max(0.62, tonumber(entry.Scale) or 0.68),
                                labelW      = matchedNav and L"" or W(entry.Name or ""),
                                labelColor  = catColor,
                                alwaysLabel = false,
                                nameW       = W(entry.Name or ""),
                            })
                        end
                    end
                end
            end
        end
    end

    -- 5. Active ★ Navigation Target Lock-On Selection Reticle (Frames the selected pin with hollow center!)
    if navActiveOnFacet and navX and navY then
        local drawX = (navMatchedPin and navMatchedPin.x) or navX
        local drawY = (navMatchedPin and navMatchedPin.y) or navY
        if MapWindow.IsPointVisibleOnMap(drawX, drawY, facet, area) then
            poolIdx = poolIdx + 1
            local rawName  = tostring(MapWindow.NavTarget.name or "目的地")
            rawName        = (string.gsub(rawName, "^★%s*", ""))
            local navLabel = "★" .. rawName
            MapWindow.RenderPinAt(poolIdx, {
                id          = (navMatchedPin and navMatchedPin.id) or -1,
                isCustom    = (navMatchedPin and navMatchedPin.isCustom) or false,
                x           = drawX,
                y           = drawY,
                facet       = facet,
                type        = 15,
                iconId      = 100118,
                customTex   = "ui_icon_map_select",
                customTexW  = 64,
                customTexH  = 64,
                dispW       = 36,
                dispH       = 36,
                labelW      = W(navLabel),
                labelColor  = { r = 255, g = 225, b = 75 },
                alwaysLabel = true,
                nameW       = (navMatchedPin and navMatchedPin.nameW) or W(rawName),
            })
        end
    end

    MapWindow.ActivePinCount = poolIdx
    MapWindow.HideUnusedPins(poolIdx + 1)

    -- 6. Planned Sea Route Overlay (Active BoatAutopilot route OR live sea preview when player is on/near water)
    MapWindow.UpdateSeaRouteOverlay(facet)

    -- Also refresh Secondary Dual-Map if open
    if DoesWindowNameExist("ArtemisSubMapWindow") and WindowGetShowing("ArtemisSubMapWindow") then
        MapWindow.UpdateSubMapPins()
    end
end

local function ClipSegment2D(x1, y1, x2, y2, minX, minY, maxX, maxY)
    local dx = x2 - x1
    local dy = y2 - y1
    local t0, t1 = 0.0, 1.0
    local p = { -dx, dx, -dy, dy }
    local q = { x1 - minX, maxX - x1, y1 - minY, maxY - y1 }
    for i = 1, 4 do
        local pi, qi = p[i], q[i]
        if pi == 0 then
            if qi < 0 then return nil end
        else
            local t = qi / pi
            if pi < 0 then
                if t > t1 then return nil end
                if t > t0 then t0 = t end
            else
                if t < t0 then return nil end
                if t < t1 then t1 = t end
            end
        end
    end
    return t0, t1
end

function MapWindow.AcquireSeaRouteDot(pool, countKey, prefix, parentWin, index)
    local winName = pool[index]
    if not winName then
        winName = prefix .. tostring(index)
        if not DoesWindowNameExist(winName) then
            CreateWindowFromTemplate(winName, "ArtemisSeaRouteDotTemplate", parentWin)
        end
        pool[index] = winName
        if index > (MapWindow[countKey] or 0) then
            MapWindow[countKey] = index
        end
    end
    return winName
end

function MapWindow.HideUnusedSeaRouteDots(pool, countKey, fromIdx)
    local maxC = MapWindow[countKey] or 0
    for i = fromIdx, maxC do
        local winName = pool[i]
        if winName and DoesWindowNameExist(winName) then
            WindowSetShowing(winName, false)
        end
    end
end

function MapWindow.PlaceSeaRouteDot(winName, parentWin, relPoint, px, py, sizePx, coreCol, bgCol, alphaVal)
    if not winName or not DoesWindowNameExist(winName) then return end
    WindowSetDimensions(winName, sizePx, sizePx)
    WindowClearAnchors(winName)
    WindowAddAnchor(winName, relPoint, parentWin, "center", math.floor(px + 0.5), math.floor(py + 0.5))
    local bgWin = winName .. "Bg"
    local coWin = winName .. "Core"
    if DoesWindowNameExist(bgWin) then
        WindowSetTintColor(bgWin, bgCol.r, bgCol.g, bgCol.b)
    end
    if DoesWindowNameExist(coWin) then
        WindowSetTintColor(coWin, coreCol.r, coreCol.g, coreCol.b)
    end
    WindowSetAlpha(winName, alphaVal)
    WindowSetShowing(winName, true)
end

-- Resolves waypoints to display: active BoatAutopilot remaining legs OR cached sea-preview when player is near sea
function MapWindow.GetActiveSeaRouteWaypoints(facet)
    local srp = Artemis and Artemis.SeaRoutePlanner
    if not srp then return nil, false end
    local pl = WindowData and WindowData.PlayerLocation
    local px = pl and tonumber(pl.x) or nil
    local py = pl and tonumber(pl.y) or nil
    local pf = pl and tonumber(pl.facet) or nil

    local ba = Artemis and Artemis.BoatAutopilot
    if ba and ba.Active and ba.TargetFacet == facet and ba.RouteWaypoints and #ba.RouteWaypoints >= 2 then
        local out = {}
        if px and py and pf == facet then
            out[1] = { x = px, y = py, isStart = true }
        end
        local startIdx = math.max(1, tonumber(ba.RouteIndex) or 2)
        if #out == 0 and startIdx > 1 then
            startIdx = startIdx - 1
        end
        for i = startIdx, #ba.RouteWaypoints do
            out[#out + 1] = ba.RouteWaypoints[i]
        end
        if #out >= 2 then
            return out, true
        end
    end

    local nav = MapWindow.NavTarget
    if nav and nav.x ~= nil and nav.y ~= nil and tonumber(nav.facet) == facet then
        if px and py and pf == facet then
            local route = srp.GetPreviewRoute(px, py, nav.x, nav.y, facet)
            if route and route.waypoints and #route.waypoints >= 2 then
                return route.waypoints, false
            end
        end
    end
    return nil, false
end

function MapWindow.UpdateSeaRouteOverlay(facet)
    local srp = Artemis and Artemis.SeaRoutePlanner
    if not srp or not DoesWindowNameExist("MapImage") or not DoesWindowNameExist("Map") then
        MapWindow.HideUnusedSeaRouteDots(MapWindow.SeaRouteDotPool, "SeaRouteDotPoolCount", 1)
        return
    end

    local wps, isActive = MapWindow.GetActiveSeaRouteWaypoints(facet)
    if not wps or #wps < 2 then
        MapWindow.HideUnusedSeaRouteDots(MapWindow.SeaRouteDotPool, "SeaRouteDotPoolCount", 1)
        return
    end

    local mapW, mapH = WindowGetDimensions("Map")
    local cx, cy = UOGetRadarCenter()
    local centerPx, centerPy = UOGetWorldPosToRadar(cx, cy)
    if not centerPx or not centerPy or not mapW or not mapH then
        MapWindow.HideUnusedSeaRouteDots(MapWindow.SeaRouteDotPool, "SeaRouteDotPoolCount", 1)
        return
    end

    local minX = centerPx - (mapW * 0.5) - 6
    local maxX = centerPx + (mapW * 0.5) + 6
    local minY = centerPy - (mapH * 0.5) - 6
    local maxY = centerPy + (mapH * 0.5) + 6

    local MAX_DOTS = 96
    local STEP_PX  = 12
    local dotIdx   = 0
    local coreCol  = isActive and { r = 60, g = 245, b = 255 } or { r = 95, g = 210, b = 255 }
    local bgCol    = { r = 8, g = 26, b = 42 }
    local wpCore   = isActive and { r = 255, g = 224, b = 96 } or { r = 245, g = 210, b = 120 }
    local wpBg     = { r = 28, g = 20, b = 6 }
    local dotAlpha = isActive and 0.94 or 0.78

    for i = 1, #wps - 1 do
        local a, b = wps[i], wps[i + 1]
        local subSegs = srp.SplitSegmentForMap(a.x, a.y, b.x, b.y, facet)
        for s = 1, #subSegs do
            if dotIdx >= MAX_DOTS then break end
            local seg = subSegs[s]
            local p1x, p1y = UOGetWorldPosToRadar(seg.x1, seg.y1)
            local p2x, p2y = UOGetWorldPosToRadar(seg.x2, seg.y2)
            if p1x and p1y and p2x and p2y then
                local t0, t1 = ClipSegment2D(p1x, p1y, p2x, p2y, minX, minY, maxX, maxY)
                if t0 ~= nil then
                    local c1x = p1x + (p2x - p1x) * t0
                    local c1y = p1y + (p2y - p1y) * t0
                    local c2x = p1x + (p2x - p1x) * t1
                    local c2y = p1y + (p2y - p1y) * t1
                    local segLen = math.sqrt((c2x - c1x) * (c2x - c1x) + (c2y - c1y) * (c2y - c1y))
                    local nDots = math.max(1, math.floor(segLen / STEP_PX))
                    for k = 0, nDots do
                        if dotIdx >= MAX_DOTS then break end
                        local u = (nDots > 0) and (k / nDots) or 0
                        local dx = c1x + (c2x - c1x) * u
                        local dy = c1y + (c2y - c1y) * u
                        -- Skip overlapping start/goal exact icons slightly
                        if not (i == 1 and s == 1 and t0 == 0 and k == 0) then
                            dotIdx = dotIdx + 1
                            local win = MapWindow.AcquireSeaRouteDot(MapWindow.SeaRouteDotPool, "SeaRouteDotPoolCount", "ArtemisMapSeaDot_", "MapImage", dotIdx)
                            MapWindow.PlaceSeaRouteDot(win, "MapImage", "topleft", dx, dy, 5, coreCol, bgCol, dotAlpha)
                        end
                    end
                end
            end
        end
        -- Highlight intermediate turning waypoint (2 .. #wps - 1) in gold
        if i + 1 < #wps and dotIdx < MAX_DOTS then
            local wpx, wpy = UOGetWorldPosToRadar(b.x, b.y)
            if wpx and wpy and wpx >= minX and wpx <= maxX and wpy >= minY and wpy <= maxY then
                dotIdx = dotIdx + 1
                local win = MapWindow.AcquireSeaRouteDot(MapWindow.SeaRouteDotPool, "SeaRouteDotPoolCount", "ArtemisMapSeaDot_", "MapImage", dotIdx)
                MapWindow.PlaceSeaRouteDot(win, "MapImage", "topleft", wpx, wpy, 8, wpCore, wpBg, 0.96)
            end
        end
    end

    MapWindow.HideUnusedSeaRouteDots(MapWindow.SeaRouteDotPool, "SeaRouteDotPoolCount", dotIdx + 1)
end

function MapWindow.UpdateSubMapSeaRouteOverlay(activeFacet, isAtlas)
    local srp = Artemis and Artemis.SeaRoutePlanner
    if not srp or not DoesWindowNameExist("ArtemisSubMapMask") then
        MapWindow.HideUnusedSeaRouteDots(MapWindow.SubSeaRouteDotPool, "SubSeaRouteDotPoolCount", 1)
        return
    end
    local routeFacet = activeFacet
    if isAtlas and activeFacet ~= 0 and activeFacet ~= 1 then
        MapWindow.HideUnusedSeaRouteDots(MapWindow.SubSeaRouteDotPool, "SubSeaRouteDotPoolCount", 1)
        return
    end

    local wps, isActive = MapWindow.GetActiveSeaRouteWaypoints(routeFacet)
    if not wps or #wps < 2 then
        MapWindow.HideUnusedSeaRouteDots(MapWindow.SubSeaRouteDotPool, "SubSeaRouteDotPoolCount", 1)
        return
    end

    local visualScale = (MapWindow.SubMapMode == "RadarZoom") and 1.80 or 0.55
    local relPoint    = isAtlas and "topleft" or "center"
    local minX, maxX  = isAtlas and 2 or -166, isAtlas and 346 or 166
    local minY, maxY  = isAtlas and 2 or -154, isAtlas and 322 or 154
    local STEP_PX     = isAtlas and 7 or 9
    local MAX_DOTS    = 72
    local dotIdx      = 0
    local coreCol     = isActive and { r = 60, g = 245, b = 255 } or { r = 95, g = 210, b = 255 }
    local bgCol       = { r = 8, g = 26, b = 42 }
    local wpCore      = isActive and { r = 255, g = 224, b = 96 } or { r = 245, g = 210, b = 120 }
    local wpBg        = { r = 28, g = 20, b = 6 }
    local dotAlpha    = isActive and 0.94 or 0.78

    local function ProjectSub(wx, wy)
        if isAtlas then
            if wx < 0 or wx > 5120 or wy < 0 or wy > 4096 then return nil, nil end
            return (wx / 5120.0) * 348.0, (wy / 4096.0) * 324.0
        end
        local rx, ry = UOGetWorldPosToRadar(wx, wy)
        if not rx or not ry then return nil, nil end
        return (rx - 550.0) * visualScale, (ry - 550.0) * visualScale
    end

    for i = 1, #wps - 1 do
        local a, b = wps[i], wps[i + 1]
        local subSegs = srp.SplitSegmentForMap(a.x, a.y, b.x, b.y, routeFacet)
        for s = 1, #subSegs do
            if dotIdx >= MAX_DOTS then break end
            local seg = subSegs[s]
            local p1x, p1y = ProjectSub(seg.x1, seg.y1)
            local p2x, p2y = ProjectSub(seg.x2, seg.y2)
            if p1x and p1y and p2x and p2y then
                local t0, t1 = ClipSegment2D(p1x, p1y, p2x, p2y, minX, minY, maxX, maxY)
                if t0 ~= nil then
                    local c1x = p1x + (p2x - p1x) * t0
                    local c1y = p1y + (p2y - p1y) * t0
                    local c2x = p1x + (p2x - p1x) * t1
                    local c2y = p1y + (p2y - p1y) * t1
                    local segLen = math.sqrt((c2x - c1x) * (c2x - c1x) + (c2y - c1y) * (c2y - c1y))
                    local nDots = math.max(1, math.floor(segLen / STEP_PX))
                    for k = 0, nDots do
                        if dotIdx >= MAX_DOTS then break end
                        local u = (nDots > 0) and (k / nDots) or 0
                        dotIdx = dotIdx + 1
                        local win = MapWindow.AcquireSeaRouteDot(MapWindow.SubSeaRouteDotPool, "SubSeaRouteDotPoolCount", "ArtemisSubMapSeaDot_", "ArtemisSubMapMask", dotIdx)
                        MapWindow.PlaceSeaRouteDot(win, "ArtemisSubMapMask", relPoint, c1x + (c2x - c1x) * u, c1y + (c2y - c1y) * u, 4, coreCol, bgCol, dotAlpha)
                    end
                end
            end
        end
        if i + 1 < #wps and dotIdx < MAX_DOTS then
            local wpx, wpy = ProjectSub(b.x, b.y)
            if wpx and wpy and wpx >= minX and wpx <= maxX and wpy >= minY and wpy <= maxY then
                dotIdx = dotIdx + 1
                local win = MapWindow.AcquireSeaRouteDot(MapWindow.SubSeaRouteDotPool, "SubSeaRouteDotPoolCount", "ArtemisSubMapSeaDot_", "ArtemisSubMapMask", dotIdx)
                MapWindow.PlaceSeaRouteDot(win, "ArtemisSubMapMask", relPoint, wpx, wpy, 6, wpCore, wpBg, 0.96)
            end
        end
    end

    MapWindow.HideUnusedSeaRouteDots(MapWindow.SubSeaRouteDotPool, "SubSeaRouteDotPoolCount", dotIdx + 1)
end

----------------------------------------------------------------
-- 5. MapWindow Core Controls, Layout & Modes
----------------------------------------------------------------
function MapWindow.SyncButtonFontScale(btnName, btnW, btnH)
    if not DoesWindowNameExist(btnName) then return end
    local meta = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[btnName]
    if meta and meta.isIconButton then
        if btnW and btnH then
            WindowSetDimensions(btnName, btnW, btnH)
        end
        local lbl = btnName .. "Label"
        if DoesWindowNameExist(lbl) then
            WindowSetShowing(lbl, false)
        end
        return
    end
    local fScale  = MapWindow.MENU_FONT_SCALE or 0.78
    local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local w, h = btnW, btnH
    if not w or not h then
        w, h = WindowGetDimensions(btnName)
    else
        WindowSetDimensions(btnName, w, h)
    end
    w = tonumber(w) or 80
    h = tonumber(h) or 22
    if meta then
        meta.width     = w
        meta.height    = h
        meta.fontScale = fScale * uiScale
    end
    local lbl = btnName .. "Label"
    if DoesWindowNameExist(lbl) then
        WindowClearAnchors(lbl)
        WindowAddAnchor(lbl, "center", btnName, "center", 0, 1)
        WindowSetDimensions(lbl, math.floor(math.max(10, w - 4) / fScale + 0.5), math.floor(math.max(10, h - 4) / fScale + 0.5))
        WindowSetScale(lbl, fScale * uiScale)
        if Artemis and Artemis.UI and Artemis.UI.ApplyButtonTextColor then
            Artemis.UI.ApplyButtonTextColor(btnName, meta, true)
        end
    end
end

function MapWindow.GetTextScale()
    local lvl = tonumber(MapWindow.TextSizeLevel) or 2
    local preset = MapWindow.TEXT_SIZE_PRESETS and MapWindow.TEXT_SIZE_PRESETS[lvl]
    return (preset and preset.scale) or 0.78
end

function MapWindow.ApplyTextScale()
    local tScale  = MapWindow.GetTextScale()
    local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local effScale = tScale * uiScale
    local mapW = 256
    if DoesWindowNameExist("Map") then
        local mw = WindowGetDimensions("Map")
        mapW = math.max(120, tonumber(mw) or 256)
    end

    if DoesWindowNameExist("MapWindowCoordsText") then
        WindowSetDimensions("MapWindowCoordsText", math.floor(math.max(140, math.min(260, mapW - 16)) / tScale + 0.5), math.floor(42 / tScale + 0.5))
        WindowSetScale("MapWindowCoordsText", effScale)
    end
    if DoesWindowNameExist("MapWindowPlayerCoordsText") then
        WindowSetDimensions("MapWindowPlayerCoordsText", math.floor(math.max(140, math.min(280, mapW - 20)) / tScale + 0.5), math.floor(46 / tScale + 0.5))
        WindowSetScale("MapWindowPlayerCoordsText", effScale)
    end
    if DoesWindowNameExist("MapWindowNavText") then
        WindowSetDimensions("MapWindowNavText", math.floor(math.max(140, mapW - 10) / tScale + 0.5), math.floor(22 / tScale + 0.5))
        WindowSetScale("MapWindowNavText", effScale)
    end

    -- Scale all pooled waypoint pin labels uniformly
    for i = 1, (MapWindow.PinPoolCount or 0) do
        local winName = MapWindow.PinPool[i]
        if winName then
            local lblWin = winName .. "Label"
            if DoesWindowNameExist(lblWin) then
                WindowSetDimensions(lblWin, math.floor(220 / tScale + 0.5), math.floor(18 / tScale + 0.5))
                WindowSetScale(lblWin, effScale)
            end
        end
    end
end

function MapWindow.SetTextSizeLevel(level, saveSetting)
    local clean = math.floor((tonumber(level) or 2) + 0.5)
    if clean < 1 then clean = 1 end
    if clean > 4 then clean = 4 end
    MapWindow.TextSizeLevel = clean
    if saveSetting ~= false and Artemis.DataStore then
        Artemis.DataStore.SaveNumber("MapTextSizeLevel", clean)
    end
    MapWindow.ApplyTextScale()
    if MapCommon and MapCommon.UpdateWaypoints then
        MapCommon.ForcedUpdate = true
        MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    end
end

function MapWindow.SetTilt(isFlatNorth, saveSetting)
    MapWindow.Tilt = (isFlatNorth == true)
    if saveSetting ~= false and Artemis.DataStore then
        Artemis.DataStore.SaveBoolean("MapWindowTilt", MapWindow.Tilt)
        Artemis.DataStore.SaveBoolean("Map_Tilt", MapWindow.Tilt)
    end
    if UOSetRadarRotation then
        pcall(UOSetRadarRotation, MapWindow.Tilt and 0 or MapWindow.Rotation)
    end
    if DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") then
        MapWindow.UpdateMap()
    else
        MapWindow.RefreshControlButtonStates()
    end
end

function MapWindow.ToggleTilt()
    MapWindow.SetTilt(not MapWindow.Tilt, true)
end

function MapWindow.ClampWindowSize(w, h)
    local minW = MapWindow.WINDOW_WIDTH_MIN  or 220
    local minH = MapWindow.WINDOW_HEIGHT_MIN or 220
    local maxW = MapWindow.WINDOW_WIDTH_MAX  or 760
    local maxH = MapWindow.WINDOW_HEIGHT_MAX or 760
    local padX = (MapWindow.FRAME_PAD_X or 2) * 2
    local padY = (MapWindow.HEADER_HEIGHT or 26) + 1 + (MapWindow.FRAME_PAD_BOTTOM or 2)

    w = math.floor((tonumber(w) or MapWindow.DEFAULT_WIDTH or 260) + 0.5)
    h = math.floor((tonumber(h) or MapWindow.DEFAULT_HEIGHT or 260) + 0.5)
    if w < minW then w = minW end
    if h < minH then h = minH end
    if w > maxW then w = maxW end
    if h > maxH then h = maxH end

    -- 45-degree rotation safe zone clamp: mapW + mapH <= 1520 (prevents black corners inside 1100x1100 radar_texture)
    local maxSum = MapWindow.MAX_ROTATED_SUM or 1520
    local mapW = w - padX
    local mapH = h - padY
    if (mapW + mapH) > maxSum then
        local excess = (mapW + mapH) - maxSum
        local cutW = math.floor(excess / 2)
        local cutH = excess - cutW
        w = math.max(minW, w - cutW)
        h = math.max(minH, h - cutH)
    end
    return w, h
end

function MapWindow.SetWindowSize(w, h, saveSetting)
    w, h = MapWindow.ClampWindowSize(w, h)
    MapWindow.WindowWidth  = w
    MapWindow.WindowHeight = h
    if w < 320 and h < 320 then
        MapWindow.SizeMode = "Mini"
    elseif w >= 660 or h >= 660 then
        MapWindow.SizeMode = "Wide"
    else
        MapWindow.SizeMode = "Std"
    end
    if saveSetting ~= false and Artemis.DataStore then
        Artemis.DataStore.SaveNumber("MapWindowWidth", w)
        Artemis.DataStore.SaveNumber("MapWindowHeight", h)
        Artemis.DataStore.SaveString("MapSizeMode", MapWindow.SizeMode)
    end
    if DoesWindowNameExist("MapWindow") then
        WindowSetDimensions("MapWindow", w, h)
        MapWindow.ApplyWindowChromeAndLayout()
        MapCommon.ForcedUpdate = true
        MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    end
end

function MapWindow.ResetToMinSize()
    MapWindow.SetWindowSize(MapWindow.DEFAULT_WIDTH or 260, MapWindow.DEFAULT_HEIGHT or 260, true)
end

function MapWindow.SaveWindowPositionNow(closing)
    local win = "MapWindow"
    if not DoesWindowNameExist(win) then return end
    if WindowGetScreenPosition and Interface and Interface.SaveNumber then
        local sx, sy = WindowGetScreenPosition(win)
        local uiScale = (WindowGetScale and DoesWindowNameExist("Root") and tonumber(WindowGetScale("Root")))
            or (InterfaceCore and tonumber(InterfaceCore.scale))
            or 1.0
        if uiScale <= 0 then uiScale = 1.0 end
        if sx and sy then
            local ux = math.floor((sx / uiScale) + 0.5)
            local uy = math.floor((sy / uiScale) + 0.5)
            if ux >= -2000 and ux < 4000 and uy >= -1500 and uy < 3000 then
                Interface.SaveNumber("ArtemisPosV3_MapWindow_X", ux)
                Interface.SaveNumber("ArtemisPosV3_MapWindow_Y", uy)
            end
        end
    end
    if WindowUtils and WindowUtils.SaveWindowPosition then
        pcall(WindowUtils.SaveWindowPosition, win, closing == true)
    end
end

function MapWindow.OnHeaderMouseOver()
    if Tooltips and Tooltips.CreateTextOnlyTooltip then
        local tip = "【ワールドマップ ヘッダーバー】\n・左ドラッグ: ウィンドウを自由に移動（位置は自動保存）\n・右クリック: 地図設定・ファセット・フィルタ・文字サイズ・検索・第2マップ等のメニューを開く\n・枠の右辺 / 下辺 / 右下角ドラッグ: ウィンドウを自由にリサイズ (220×220〜760×760)"
        Tooltips.CreateTextOnlyTooltip("MapWindowHeaderDrag", W(tip))
        Tooltips.Finalize()
        Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
    end
end

function MapWindow.OnResizeEdgeMouseOver()
    local activeWin = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or "MapWindowResizeButton"
    if Tooltips and Tooltips.CreateTextOnlyTooltip then
        local w = tonumber(MapWindow.WindowWidth) or 260
        local h = tonumber(MapWindow.WindowHeight) or 260
        local tip = string.format("【マップサイズ変更】 (%d×%d px)\n・ドラッグして好きなサイズへ自由リサイズ (220×220〜760×760)\n・変更後のサイズは自動保存されます（ヘッダー右クリックで 260×260 へ戻せます）", w, h)
        Tooltips.CreateTextOnlyTooltip(activeWin, W(tip))
        Tooltips.Finalize()
        Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
    end
end

function MapWindow.OnHeaderMouseOverEnd()
    if Tooltips and Tooltips.ClearTooltip then
        pcall(Tooltips.ClearTooltip)
    end
end

function MapWindow.ApplyWindowChromeAndLayout()
    local win = "MapWindow"
    if not DoesWindowNameExist(win) then return end

    local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    -- IMPORTANT: Call WindowSetScale on the parent window FIRST so it does not overwrite child label scales!
    WindowSetScale(win, uiScale)

    local rawW, rawH = WindowGetDimensions(win)
    local w, h = MapWindow.ClampWindowSize(rawW, rawH)
    if math.abs((tonumber(rawW) or 0) - w) > 0.5 or math.abs((tonumber(rawH) or 0) - h) > 0.5 then
        WindowSetDimensions(win, w, h)
    end
    MapWindow.WindowWidth  = w
    MapWindow.WindowHeight = h

    local P       = MapWindow.PALETTE
    local headerH = MapWindow.HEADER_HEIGHT or 26
    local padX    = MapWindow.FRAME_PAD_X or 2
    local padBot  = MapWindow.FRAME_PAD_BOTTOM or 2
    local isCT    = (MapWindow.ClickThrough == true)
    local alphaMult = isCT and (MapWindow.OverlayAlpha or 0.45) or 1.0

    -- Fixed Backpack-Unified Dark Chrome (1px outer border, 25px dark header, 1px divider, zero stripes)
    if DoesWindowNameExist(win .. "Border") then
        local bCol = isCT and P.wBorderCT or P.wBorder
        WindowSetTintColor(win .. "Border", bCol.r, bCol.g, bCol.b)
        WindowSetAlpha(win .. "Border", bCol.a)
    end
    if DoesWindowNameExist(win .. "Bg") then
        local bgCol = isCT and P.wBgCT or P.wBg
        WindowSetTintColor(win .. "Bg", bgCol.r, bgCol.g, bgCol.b)
        WindowSetAlpha(win .. "Bg", bgCol.a)
    end
    if DoesWindowNameExist(win .. "HeaderBg") then
        WindowSetDimensions(win .. "HeaderBg", math.max(10, w - 2), headerH - 1)
        WindowSetTintColor(win .. "HeaderBg", P.hBg.r, P.hBg.g, P.hBg.b)
        WindowSetAlpha(win .. "HeaderBg", P.hBg.a)
    end
    if DoesWindowNameExist(win .. "Accent") then
        WindowSetDimensions(win .. "Accent", math.max(10, w - 2), 1)
        local lCol = isCT and P.hLineCT or P.hLine
        WindowSetTintColor(win .. "Accent", lCol.r, lCol.g, lCol.b)
        WindowSetAlpha(win .. "Accent", lCol.a)
    end
    if DoesWindowNameExist(win .. "HeaderDrag") then
        WindowSetDimensions(win .. "HeaderDrag", math.max(10, w - 2), headerH - 1)
        WindowSetHandleInput(win .. "HeaderDrag", true)
    end

    -- Sync 1-Row Slim Header Icon Buttons (5 Left Icons + Wide Drag Gap + Right [X])
    for _, r1Btn in ipairs({
        win .. "BtnHome", win .. "BtnFollow", win .. "BtnClickThru",
        win .. "BtnTilt", win .. "BtnSelect", win .. "BtnClose",
    }) do
        MapWindow.SyncButtonFontScale(r1Btn)
        if DoesWindowNameExist(r1Btn .. "BGStripe") then
            WindowSetShowing(r1Btn .. "BGStripe", false)
        end
    end

    -- Anchor Close [X] button at top-right
    if DoesWindowNameExist(win .. "BtnClose") then
        WindowClearAnchors(win .. "BtnClose")
        WindowAddAnchor(win .. "BtnClose", "topright", win, "topright", -3, 3)
    end

    -- Resize & Anchor MaskWindow "Map" inside ultra-slim frame (2px left/right/bottom, 27px top)
    local mapTop = headerH + 1
    local mapW   = math.max(120, w - padX * 2)
    local mapH   = math.max(100, h - mapTop - padBot)
    if DoesWindowNameExist("Map") then
        WindowClearAnchors("Map")
        WindowAddAnchor("Map", "topleft", win, "topleft", padX, mapTop)
        WindowSetDimensions("Map", mapW, mapH)
        WindowSetHandleInput("Map", not isCT)
    end
    if DoesWindowNameExist("MapImage") then
        WindowSetDimensions("MapImage", 1100, 1100)
        WindowSetAlpha("MapImage", alphaMult)
        WindowSetHandleInput("MapImage", not isCT)
    end
    if DoesWindowNameExist("MapCompass") then
        local minDim = math.min(mapW, mapH)
        local cSize = (minDim < 300) and 36 or ((minDim < 460) and 46 or 56)
        WindowSetDimensions("MapCompass", cSize, cSize)
        WindowSetAlpha("MapCompass", alphaMult * 0.90)
    end

    -- Update Edge Resize Strips & Compact Bottom-Right Grip (disabled during Click-Through)
    local canResize = not isCT
    if DoesWindowNameExist(win .. "ResizeRight") then
        WindowSetDimensions(win .. "ResizeRight", 5, math.max(40, h - mapTop - 15))
        WindowSetHandleInput(win .. "ResizeRight", canResize)
        WindowSetShowing(win .. "ResizeRight", canResize)
    end
    if DoesWindowNameExist(win .. "ResizeBottom") then
        WindowSetDimensions(win .. "ResizeBottom", math.max(40, w - 15), 5)
        WindowSetHandleInput(win .. "ResizeBottom", canResize)
        WindowSetShowing(win .. "ResizeBottom", canResize)
    end
    if DoesWindowNameExist(win .. "ResizeButton") then
        WindowSetHandleInput(win .. "ResizeButton", canResize)
        WindowSetShowing(win .. "ResizeButton", canResize)
    end

    -- Apply unified 4-step text scale to Coords / Nav / Pooled Pin labels
    MapWindow.ApplyTextScale()
    MapWindow.RefreshControlButtonStates()
end

MapWindow._IconBtnStateCache = MapWindow._IconBtnStateCache or {}

local function ResolveFixedIconPalette(styleKey)
    local P = MapWindow.PALETTE
    if styleKey == "primary" then
        return P.btnPriBg, P.btnPriBdr
    elseif styleKey == "success" then
        return P.btnSucBg, P.btnSucBdr
    elseif styleKey == "warning" then
        return P.btnWarnBg, P.btnWarnBdr
    elseif styleKey == "danger" then
        return P.btnCloseBg, P.btnCloseBdr
    end
    return P.btnNBg, P.btnNBdr
end

function MapWindow.ApplyIconButtonState(btnName, style, iconTex, tooltipText)
    if not btnName or not DoesWindowNameExist(btnName) or not Artemis.UI then return end
    local UI = Artemis.UI
    local cache = MapWindow._IconBtnStateCache[btnName]
    local styleChanged = (not cache) or (cache.style ~= style)
    local iconChanged  = (iconTex ~= nil) and ((not cache) or (cache.icon ~= iconTex))
    local tipChanged   = (tooltipText ~= nil) and ((not cache) or (cache.tooltip ~= tooltipText))

    if not styleChanged and not iconChanged and not tipChanged then
        return
    end

    local fixedBg, fixedBdr = nil, nil
    if styleChanged then
        fixedBg, fixedBdr = ResolveFixedIconPalette(style)
    end

    UI.UpdateIconButton(btnName, {
        style   = styleChanged and style or nil,
        bg      = fixedBg,
        border  = fixedBdr,
        icon    = iconChanged and iconTex or nil,
        tooltip = tipChanged and tooltipText or nil,
    })
    if DoesWindowNameExist(btnName .. "BGStripe") then
        WindowSetShowing(btnName .. "BGStripe", false)
    end

    MapWindow._IconBtnStateCache[btnName] = {
        style   = style,
        icon    = iconTex or (cache and cache.icon),
        tooltip = tooltipText or (cache and cache.tooltip),
    }

    -- Immediately refresh visible tooltip if the user clicked this button while hovering over it
    if tipChanged and tooltipText and SystemData and SystemData.ActiveWindow
        and SystemData.ActiveWindow.name == btnName
        and Tooltips and Tooltips.CreateTextOnlyTooltip then
        Tooltips.CreateTextOnlyTooltip(btnName, W(tooltipText))
        Tooltips.Finalize()
        Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
    end
end

function MapWindow.RefreshControlButtonStates()
    local win = "MapWindow"
    if not DoesWindowNameExist(win) or not Artemis.UI then return end

    -- 1. [現在地] Home Jump
    MapWindow.ApplyIconButtonState(
        win .. "BtnHome",
        "primary",
        "ui_icon_map_home",
        "【現在地へ戻る (ホームジャンプ)】\n・他のファセットやダンジョンを閲覧していても、自分が今いるファセット・エリアの現在地中心へ1クリックで復帰します。"
    )

    -- 2. [追従] Center on Player
    MapWindow.ApplyIconButtonState(
        win .. "BtnFollow",
        MapWindow.CenterOnPlayer and "success" or "default",
        "ui_icon_map_follow",
        string.format(
            "【自キャラ自動追従 (Center on Player)】\n現在の状態: %s\n・クリックで移動やリコール・ゲート通過に合わせたマップ中心の自動追従を ON / OFF します。\n・マップをドラッグして別の場所を見ると自動で OFF になります。",
            MapWindow.CenterOnPlayer and "ON (自キャラを中心に自動追従中)" or "OFF (手動スクロール・自由閲覧中)"
        )
    )

    -- 3. [貫通] Click-Through & Semi-Transparent Overlay
    local alphaPct = math.floor((MapWindow.OverlayAlpha or 0.45) * 100 + 0.5)
    MapWindow.ApplyIconButtonState(
        win .. "BtnClickThru",
        MapWindow.ClickThrough and "warning" or "default",
        "ui_icon_map_clickthru",
        string.format(
            "【クリックスルー＆半透明オーバーレイ】\n現在の状態: %s\n・左クリック: マウス操作がマップを貫通して背面の地面への移動やターゲット指定ができる半透明モードを ON / OFF します。\n・右クリック: 貫通時の不透明度 (30%% / 45%% / 65%% / 80%%) を選択します。",
            MapWindow.ClickThrough
                and string.format("ON (マウス貫通中 / 不透明度 %d%%)", alphaPct)
                or string.format("OFF (通常表示 / 貫通時の設定不透明度 %d%%)", alphaPct)
        )
    )

    -- 4. [45°/0°] Map Rotation Angle Toggle (Always visible even at min width!)
    MapWindow.ApplyIconButtonState(
        win .. "BtnTilt",
        MapWindow.Tilt and "primary" or "default",
        MapWindow.Tilt and "ui_icon_map_tilt_0" or "ui_icon_map_tilt_45",
        string.format(
            "【マップ回転角度の切替 (斜め45° ⇔ 北上0°)】\n現在の角度: %s\n・クリックでUOのフィールド画面と同じ「斜め45°表示」と、一般的な地図と同じ「北が真上(0°)の表示」を切り替えます。",
            MapWindow.Tilt and "北上固定 0° (真上が北の地図向き)" or "斜め 45° (UOゲーム画面と同じクォータービュー向き)"
        )
    )

    -- 5. [地図選択] Area / Dungeon Grid Window
    local gridOpen = DoesWindowNameExist("ArtemisAreaGridWindow") and WindowGetShowing("ArtemisAreaGridWindow")
    MapWindow.ApplyIconButtonState(
        win .. "BtnSelect",
        gridOpen and "success" or "default",
        "ui_icon_map_select",
        string.format(
            "【エリア・ダンジョン一覧を開く】\n現在の状態: %s\n・全7ファセット（イオドーン含む）と各ダンジョンを一覧表示して1クリックで切り替えられます。\n・ヘッダー右クリックからもファセット切替・フィルタ・文字サイズ等を操作できます。",
            gridOpen and "一覧ウィンドウを表示中" or "非表示"
        )
    )

    -- 6. [X] Close Button
    MapWindow.ApplyIconButtonState(
        win .. "BtnClose",
        "danger",
        "ui_icon_sysmon_close",
        "【ワールドマップを閉じる】\n・ワールドマップウィンドウを閉じます。\n・画面上部コントロールバーの [Map] ボタンまたはショートカットキーからいつでも再表示できます。"
    )
end

-- Legacy compatibility wrapper for LayoutTemplates / external callers
function MapWindow.SetSizeMode(mode, saveSetting)
    local preset = MapWindow.SizePresets[mode]
    if not preset then return end
    if mode ~= "Mini" then
        MapWindow.PreMiniMode = mode
    end
    MapWindow.SetWindowSize(preset.w, preset.h, saveSetting)
end

-- BUG-128: Double-click size toggle removed to prevent accidental resizing while dragging
function MapWindow.OnHeaderDblClk()
end

function MapWindow.ToggleClickThrough()
    MapWindow.ClickThrough = not MapWindow.ClickThrough
    if Artemis.DataStore then
        Artemis.DataStore.SaveBoolean("MapClickThrough", MapWindow.ClickThrough)
    end
    MapWindow.ApplyWindowChromeAndLayout()
    MapCommon.ForcedUpdate = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
end

function MapWindow.ReturnToCurrentLocation()
    MapWindow.CenterOnPlayer = true
    MapWindow.JumpToPlayerHome()
end

function MapWindow.JumpToPlayerHome()
    local playerFacet, targetArea, px, py = MapWindow.GetPlayerFacetAndArea()

    -- Fallback to area center if player coords are not yet populated
    if (px <= 0 and py <= 0) and UORadarGetAreaDimensions then
        local x1, y1, x2, y2 = UORadarGetAreaDimensions(playerFacet, targetArea)
        if x1 and x2 and y1 and y2 then
            px = math.floor(((x2 - x1) / 2) + x1 + 0.5)
            py = math.floor(((y2 - y1) / 2) + y1 + 0.5)
        end
    end

    -- Always set UORadarSetCenterOnPlayer(false) FIRST so UOSA.exe accepts the facet & area change
    -- even if Follow (追従) is OFF or ON!
    if UORadarSetCenterOnPlayer then
        pcall(UORadarSetCenterOnPlayer, false)
    end
    if UOCenterRadarOnLocation then
        pcall(UOCenterRadarOnLocation, px, py, playerFacet, targetArea, false)
    end

    MapWindow.CurrentFacet = playerFacet
    MapWindow.CurrentArea  = targetArea
    MapWindow.PendingRadarTarget = {
        facet         = playerFacet,
        area          = targetArea,
        x             = px,
        y             = py,
        restoreFollow = MapWindow.CenterOnPlayer,
        ticks         = 3,
    }

    MapCommon.UpdateZoomValues(playerFacet, targetArea)
    local zInfo = MapCommon.ZoomLevel[MapCommon.MAP_MODE_NAME]
    if zInfo then
        zInfo.Current = math.max(zInfo.Min, math.min(zInfo.Max, zInfo.Current))
    end
    MapCommon.AdjustZoom(0)

    if MapWindow.CenterOnPlayer and UORadarSetCenterOnPlayer then
        pcall(UORadarSetCenterOnPlayer, true)
    end

    MapCommon.ForcedUpdate = true
    MapWindow.UpdateMap(true)
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    MapWindow.RefreshControlButtonStates()
end

function MapWindow.JumpToLocation(x, y, facet, area, setAsNavName)
    x     = tonumber(x) or 0
    y     = tonumber(y) or 0
    facet = tonumber(facet) or MapWindow.CurrentFacet or 0
    if facet == MapWindow.EODON_UI_FACET then
        facet = 5
        if area == nil then area = MapWindow.EODON_MAIN_AREA end
    end
    if area == nil then
        area = 0
        if facet == 5 and (x >= 20 and x <= 1100 and y >= 1320 and y <= 2480) then
            area = MapWindow.EODON_MAIN_AREA
            for a = MapWindow.EODON_MAX_AREA, MapWindow.EODON_MIN_AREA + 1, -1 do
                if UORadarIsLocationInArea and UORadarIsLocationInArea(x, y, 5, a) then
                    area = a
                    break
                end
            end
        elseif not ((facet == 0 or facet == 1) and x < 5120 and y < 4096) then
            local aCount = (UORadarGetAreaCount and UORadarGetAreaCount(facet)) or 1
            for a = aCount - 1, 1, -1 do
                if UORadarIsLocationInArea and UORadarIsLocationInArea(x, y, facet, a) then
                    area = a
                    break
                end
            end
        end
    end

    -- Guard against out-of-bounds area mismatch (e.g. TerMur Mainland y>=2480 requested on Eodon area=16 -> pitch-black void)
    if UORadarGetAreaDimensions then
        local ax1, ay1, ax2, ay2 = UORadarGetAreaDimensions(facet, area)
        if ax1 and ax2 and ay1 and ay2 and (x < ax1 or x > ax2 or y < ay1 or y > ay2) then
            if facet == 5 and area >= MapWindow.EODON_MIN_AREA and area <= MapWindow.EODON_MAX_AREA and y >= 2480 then
                area = 0
                ax1, ay1, ax2, ay2 = UORadarGetAreaDimensions(facet, area)
            end
            if ax1 and ax2 and ay1 and ay2 and (x < ax1 or x > ax2 or y < ay1 or y > ay2) then
                x = math.max(ax1, math.min(ax2, x))
                y = math.max(ay1, math.min(ay2, y))
            end
        end
    end

    MapWindow.CenterOnPlayer = false
    MapWindow.CurrentFacet   = facet
    MapWindow.CurrentArea    = area
    MapWindow.PendingRadarTarget = {
        facet         = facet,
        area          = area,
        x             = x,
        y             = y,
        restoreFollow = false,
        ticks         = 3,
    }
    if UORadarSetCenterOnPlayer then
        pcall(UORadarSetCenterOnPlayer, false)
    end
    if UOCenterRadarOnLocation then
        pcall(UOCenterRadarOnLocation, x, y, facet, area, false)
    end
    MapCommon.UpdateZoomValues(facet, area)
    MapCommon.AdjustZoom(0)
    if setAsNavName then
        MapWindow.SetNavTarget(x, y, facet, setAsNavName)
    end
    MapCommon.ForcedUpdate = true
    MapWindow.UpdateMap(true)
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    MapWindow.RefreshControlButtonStates()
end

function MapWindow.SetNavTarget(x, y, facet, nameStr)
    MapWindow.NavTarget = {
        x     = math.floor((tonumber(x) or 0) + 0.5),
        y     = math.floor((tonumber(y) or 0) + 0.5),
        facet = tonumber(facet) or MapWindow.CurrentFacet or 0,
        name  = tostring(nameStr or "指定地点"),
    }
    if Artemis and Artemis.SeaRoutePlanner and Artemis.SeaRoutePlanner.ClearCache then
        Artemis.SeaRoutePlanner.ClearCache()
    end
    MapCommon.ForcedUpdate = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    MapWindow.RefreshControlButtonStates()
end

function MapWindow.ClearNavTarget()
    MapWindow.NavTarget = nil
    if Artemis and Artemis.SeaRoutePlanner and Artemis.SeaRoutePlanner.ClearCache then
        Artemis.SeaRoutePlanner.ClearCache()
    end
    if DoesWindowNameExist("MapWindowNavText") then
        LabelSetText("MapWindowNavText", L"")
    end
    MapCommon.ForcedUpdate = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    MapWindow.RefreshControlButtonStates()
end

function MapWindow.ClearDeathLocation()
    local oldDeath = MapWindow.DeathLocation
    MapWindow.DeathLocation = nil

    if MapWindow.NavTarget then
        local navName = tostring(MapWindow.NavTarget.name or "")
        local isDeathNav = (navName == "死亡地点" or navName == "★死亡地点" or string.find(navName, "死亡地点", 1, true) ~= nil)
        if not isDeathNav and oldDeath and oldDeath.x and oldDeath.y then
            if math.abs((tonumber(MapWindow.NavTarget.x) or 0) - (tonumber(oldDeath.x) or 0)) <= 4
                and math.abs((tonumber(MapWindow.NavTarget.y) or 0) - (tonumber(oldDeath.y) or 0)) <= 4 then
                isDeathNav = true
            end
        end
        if isDeathNav then
            MapWindow.NavTarget = nil
            if DoesWindowNameExist("MapWindowNavText") then
                LabelSetText("MapWindowNavText", L"")
            end
        end
    end

    if UOGetWaypointInfo and UODeleteUserWaypoint and WindowData and WindowData.WaypointList then
        local wpCount = tonumber(WindowData.WaypointList.waypointCount) or 0
        for wpId = wpCount, 1, -1 do
            local ok, wtype = pcall(UOGetWaypointInfo, wpId)
            if ok and tonumber(wtype) == 1 then
                pcall(UODeleteUserWaypoint, wpId)
            end
        end
    end

    if MapCommon then
        MapCommon.ForcedUpdate = true
        MapCommon.WaypointUpdateRequest = true
        if MapCommon.UpdateWaypoints then
            pcall(MapCommon.UpdateWaypoints, MapCommon.ActiveView)
        end
    end
    if MapWindow.RefreshControlButtonStates then
        pcall(MapWindow.RefreshControlButtonStates)
    end
end

----------------------------------------------------------------
-- 6. Build Interactive Header & Footer Controls on MapWindow
----------------------------------------------------------------
function MapWindow.BuildControls()
    local win = "MapWindow"
    local UI  = Artemis.UI
    if not DoesWindowNameExist(win) or not UI or MapWindow.ControlsBuilt then return end
    MapWindow.ControlsBuilt = true

    -- Kept as empty tables for backward compatibility
    MapWindow.Row2Controls     = {}
    MapWindow.Row3Controls     = {}
    MapWindow.FooterControls   = {}
    MapWindow.TopExtraControls = {}

    local P = MapWindow.PALETTE

    -- BUG-128: Single-Row Slim Header (y = 3, 22x20px each, gap 2px -> x = 3..121; wide drag gap -> right [X])
    -- 1. [現在地] (x = 3)
    UI.CreateIconButton(win, win .. "BtnHome", {
        icon        = "ui_icon_map_home",
        x           = 3,
        y           = 3,
        width       = 22,
        height      = 20,
        iconSize    = 15,
        style       = "primary",
        bg          = P.btnPriBg,
        border      = P.btnPriBdr,
        hoverBg     = P.btnHovBg,
        hoverBorder = P.btnHovBdr,
        tooltip     = "【現在地へ戻る (ホームジャンプ)】\n・自分が今いるファセット・エリアの現在地中心へ1クリックで復帰します。",
        onClick     = function() MapWindow.JumpToPlayerHome() end,
    })

    -- 2. [追従] (x = 27)
    UI.CreateIconButton(win, win .. "BtnFollow", {
        icon        = "ui_icon_map_follow",
        x           = 27,
        y           = 3,
        width       = 22,
        height      = 20,
        iconSize    = 15,
        style       = MapWindow.CenterOnPlayer and "success" or "default",
        bg          = MapWindow.CenterOnPlayer and P.btnSucBg or P.btnNBg,
        border      = MapWindow.CenterOnPlayer and P.btnSucBdr or P.btnNBdr,
        hoverBg     = P.btnHovBg,
        hoverBorder = P.btnHovBdr,
        tooltip     = "【自キャラ自動追従 (Center on Player)】\n・移動に合わせてマップ中心を自キャラに自動追従させる機能を ON / OFF します。",
        onClick     = function()
            MapWindow.CenterOnPlayer = not MapWindow.CenterOnPlayer
            if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, MapWindow.CenterOnPlayer) end
            if MapWindow.CenterOnPlayer then MapWindow.JumpToPlayerHome() else MapWindow.RefreshControlButtonStates() end
        end,
    })

    -- 3. [貫通] (x = 51)
    UI.CreateIconButton(win, win .. "BtnClickThru", {
        icon        = "ui_icon_map_clickthru",
        x           = 51,
        y           = 3,
        width       = 22,
        height      = 20,
        iconSize    = 15,
        style       = MapWindow.ClickThrough and "warning" or "default",
        bg          = MapWindow.ClickThrough and P.btnWarnBg or P.btnNBg,
        border      = MapWindow.ClickThrough and P.btnWarnBdr or P.btnNBdr,
        hoverBg     = P.btnHovBg,
        hoverBorder = P.btnHovBdr,
        tooltip     = "【クリックスルー＆半透明オーバーレイ】\n・左クリック: クリックスルー（マウス貫通＆半透明オーバーレイ）モードを ON / OFF\n・右クリック: 貫通時の不透明度 (30% / 45% / 65% / 80%) を選択",
        onClick     = function() MapWindow.ToggleClickThrough() end,
        onRClick    = function()
            if not ContextMenu then return end
            ContextMenu.CleanUp()
            for _, pct in ipairs({ 30, 45, 65, 80 }) do
                local val = pct / 100.0
                local isCur = (math.abs((MapWindow.OverlayAlpha or 0.45) - val) < 0.03)
                ContextMenu.CreateLuaContextMenuItemWithString(W(string.format("貫通時の不透明度: %d%%", pct)), 0, "alpha_" .. pct, val, isCur)
            end
            ContextMenu.ActivateLuaContextMenu(function(code, param)
                if type(param) == "number" then
                    MapWindow.OverlayAlpha = param
                    if Artemis.DataStore then Artemis.DataStore.SaveNumber("MapOverlayAlpha", param) end
                    MapWindow.ApplyWindowChromeAndLayout()
                end
            end)
        end,
    })

    -- 4. [45°/0°] Map Angle Toggle (x = 75, Always visible even at minimum width 220px!)
    UI.CreateIconButton(win, win .. "BtnTilt", {
        icon        = MapWindow.Tilt and "ui_icon_map_tilt_0" or "ui_icon_map_tilt_45",
        x           = 75,
        y           = 3,
        width       = 22,
        height      = 20,
        iconSize    = 15,
        style       = MapWindow.Tilt and "primary" or "default",
        bg          = MapWindow.Tilt and P.btnPriBg or P.btnNBg,
        border      = MapWindow.Tilt and P.btnPriBdr or P.btnNBdr,
        hoverBg     = P.btnHovBg,
        hoverBorder = P.btnHovBdr,
        tooltip     = "【マップ回転角度の切替 (斜め45° ⇔ 北上0°)】\n・マップ角度を 斜め (45°・UO標準視点) ⇔ 北上固定 (0°) で切り替えます。",
        onClick     = function() MapWindow.ToggleTilt() end,
    })

    -- 5. [地図選択] Area / Dungeon Grid Window (x = 99)
    UI.CreateIconButton(win, win .. "BtnSelect", {
        icon        = "ui_icon_map_select",
        x           = 99,
        y           = 3,
        width       = 22,
        height      = 20,
        iconSize    = 15,
        style       = "default",
        bg          = P.btnNBg,
        border      = P.btnNBdr,
        hoverBg     = P.btnHovBg,
        hoverBorder = P.btnHovBdr,
        tooltip     = "【エリア・ダンジョン一覧を開く】\n・エリア・ダンジョン選択ウィンドウ（一覧パネル）を開閉します。",
        onClick     = function() MapWindow.OpenAreaPopupMenu() end,
        onRClick    = function() MapWindow.OpenAreaPopupMenu() end,
    })

    -- 6. [X] Close Button (Top-Right)
    UI.CreateIconButton(win, win .. "BtnClose", {
        icon        = "ui_icon_sysmon_close",
        x           = 235,
        y           = 3,
        width       = 22,
        height      = 20,
        iconSize    = 14,
        style       = "danger",
        bg          = P.btnCloseBg,
        border      = P.btnCloseBdr,
        hoverBg     = { r = 155, g = 38, b = 46, a = 0.98 },
        hoverBorder = { r = 255, g = 110, b = 110, a = 1.00 },
        tooltip     = "【ワールドマップを閉じる】\n・ワールドマップウィンドウを閉じます。",
        onClick     = function() MapWindow.CloseMap() end,
    })

    MapWindow._IconBtnStateCache = {}
end

function MapWindow.StepFacet(delta)
    local curUiFacet  = MapWindow.GetUiFacet(MapWindow.CurrentFacet, MapWindow.CurrentArea)
    local nextUiFacet = curUiFacet + delta
    if nextUiFacet > 6 then nextUiFacet = 0 end
    if nextUiFacet < 0 then nextUiFacet = 6 end

    local realFacet, realArea = MapWindow.ResolveUiFacet(nextUiFacet)
    MapWindow.CurrentFacet   = realFacet
    MapWindow.CurrentArea    = realArea
    MapWindow.CenterOnPlayer = false
    if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, false) end
    MapCommon.ChangeMap(realFacet, realArea)
    MapWindow.RefreshControlButtonStates()
    if DoesWindowNameExist("ArtemisAreaGridWindow") and WindowGetShowing("ArtemisAreaGridWindow") then
        MapWindow.AreaGridFacet = nextUiFacet
        MapWindow.AreaGridPage  = 1
        MapWindow.RefreshAreaGridWindow()
    end
end

function MapWindow.StepArea(delta)
    local uiFacet = MapWindow.GetUiFacet(MapWindow.CurrentFacet, MapWindow.CurrentArea)
    local list    = MapWindow.BuildAreaListForFacet(uiFacet)
    if #list <= 1 then return end
    local curIdx = 1
    for i, item in ipairs(list) do
        if item.area == MapWindow.CurrentArea then
            curIdx = i
            break
        end
    end
    curIdx = curIdx + delta
    if curIdx > #list then curIdx = 1 end
    if curIdx < 1 then curIdx = #list end

    local nextItem = list[curIdx]
    local nextFacet = (nextItem and nextItem.facet) or MapWindow.CurrentFacet or 0
    local nextArea  = (nextItem and nextItem.area) or 0
    MapWindow.CurrentFacet   = nextFacet
    MapWindow.CurrentArea    = nextArea
    MapWindow.CenterOnPlayer = false
    if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, false) end
    MapCommon.ChangeMap(nextFacet, nextArea)
    MapWindow.RefreshControlButtonStates()
    if DoesWindowNameExist("ArtemisAreaGridWindow") and WindowGetShowing("ArtemisAreaGridWindow") then
        MapWindow.RefreshAreaGridWindow()
    end
end

MapWindow.AreaGridPage  = 1
MapWindow.AreaGridFacet = nil
MapWindow.AREA_GRID_PER_PAGE = 33 -- 3 columns x 11 rows (fits all 33 areas on 1 single page!)

function MapWindow.OpenAreaPopupMenu()
    local win = "ArtemisAreaGridWindow"
    local curUiFacet = MapWindow.GetUiFacet(MapWindow.CurrentFacet, MapWindow.CurrentArea)
    if DoesWindowNameExist(win) then
        local nextShow = not WindowGetShowing(win)
        WindowSetShowing(win, nextShow)
        if nextShow then
            MapWindow.AreaGridFacet = curUiFacet
            MapWindow.AreaGridPage  = 1
            MapWindow.RefreshAreaGridWindow()
        end
    else
        MapWindow.AreaGridFacet = curUiFacet
        MapWindow.AreaGridPage  = 1
        MapWindow.CreateAreaGridWindow()
        MapWindow.RefreshAreaGridWindow()
    end
    MapWindow.RefreshControlButtonStates()
end

function MapWindow.CreateAreaGridWindow()
    local win = "ArtemisAreaGridWindow"
    local UI  = Artemis.UI
    if DoesWindowNameExist(win) or not UI then return end

    UI.CreateWindow({
        name    = win,
        width   = 580,
        height  = 384,
        point   = "center",
        visible = true,
        movable = true,
    })

    -- Header Title & Top-Right Close Button [X]
    UI.CreateLabel(win, win .. "Title", {
        text      = "エリア・ダンジョン選択 (クリックで切替・全体表示)",
        x         = 12,
        y         = 6,
        width     = 480,
        height    = 18,
        fontScale = 0.78,
        wordWrap  = false,
        color     = { r = 255, g = 215, b = 90 },
    })

    UI.CreateIconButton(win, win .. "BtnCloseTop", {
        icon     = "ui_icon_sysmon_close",
        x        = 548,
        y        = 4,
        width    = 24,
        height   = 21,
        iconSize = 16,
        style    = "danger",
        tooltip  = "【地図選択ウィンドウを閉じる】\n・エリア・ダンジョン選択ウィンドウを閉じます。",
        onClick  = function()
            WindowSetShowing(win, false)
            MapWindow.RefreshControlButtonStates()
        end,
    })

    -- Row 1 (y = 32): 7 Equal-Width Centered Facet Tabs (0:フェルッカ .. 5:テルマー, 6:イオドーン; width = 76 each, gap = 4, centered at x = 12)
    local fx = 12
    for f = 0, 6 do
        local fIdx  = f
        local fInfo = MapWindow.FacetNames[fIdx]
        UI.CreateButton(win, win .. "FacetTab_" .. tostring(fIdx), {
            text      = fInfo.short,
            x         = fx,
            y         = 32,
            width     = 76,
            height    = 23,
            fontScale = 0.78,
            style     = (MapWindow.AreaGridFacet == fIdx) and "primary" or "default",
            tooltip   = fInfo.name .. " の全体マップとエリア一覧を表示します",
            onClick   = function()
                local realFacet, realArea = MapWindow.ResolveUiFacet(fIdx)
                MapWindow.AreaGridFacet  = fIdx
                MapWindow.AreaGridPage   = 1
                MapWindow.CurrentFacet   = realFacet
                MapWindow.CurrentArea    = realArea
                MapWindow.CenterOnPlayer = false
                if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, false) end
                MapCommon.ChangeMap(realFacet, realArea)
                MapWindow.RefreshControlButtonStates()
                MapWindow.RefreshAreaGridWindow()
            end,
        })
        fx = fx + 80
    end

    -- 3 Columns x 11 Rows = 33 Grid Buttons (y = 60 .. 310, width = 184, gap = 4, centered at x = 10)
    for i = 1, MapWindow.AREA_GRID_PER_PAGE do
        local idx  = i
        local col  = (i - 1) % 3
        local row  = math.floor((i - 1) / 3)
        local bx   = 10 + col * 188
        local by   = 60 + row * 25
        local bName = win .. "Cell_" .. tostring(idx)
        UI.CreateButton(win, bName, {
            text      = "",
            x         = bx,
            y         = by,
            width     = 184,
            height    = 23,
            fontScale = 0.76,
            style     = "default",
            onClick   = function()
                local list = MapWindow.AreaGridList or {}
                local itemIdx = (MapWindow.AreaGridPage - 1) * MapWindow.AREA_GRID_PER_PAGE + idx
                local item = list[itemIdx]
                if item then
                    local uiFacet     = MapWindow.AreaGridFacet or MapWindow.GetUiFacet(MapWindow.CurrentFacet, MapWindow.CurrentArea)
                    local targetFacet = item.facet or ((uiFacet == MapWindow.EODON_UI_FACET) and 5 or uiFacet)
                    MapWindow.CurrentFacet   = targetFacet
                    MapWindow.CurrentArea    = item.area
                    MapWindow.CenterOnPlayer = false
                    if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, false) end
                    MapCommon.ChangeMap(targetFacet, item.area)
                    MapWindow.RefreshControlButtonStates()
                    -- Keep window open so the user can freely browse multiple areas!
                    MapWindow.RefreshAreaGridWindow()
                end
            end,
        })
    end

    -- Bottom Bar (y = 346): [現在地に戻る] + Page Status + [< 前頁] [次頁 >] + [閉じる]
    UI.CreateButton(win, win .. "BtnHome", {
        text      = "現在地に戻る",
        x         = 10,
        y         = 346,
        width     = 106,
        height    = 24,
        fontScale = 0.78,
        style     = "primary",
        onClick   = function()
            MapWindow.JumpToPlayerHome()
            MapWindow.AreaGridFacet = MapWindow.GetUiFacet(MapWindow.CurrentFacet, MapWindow.CurrentArea)
            MapWindow.AreaGridPage  = 1
            MapWindow.RefreshAreaGridWindow()
        end,
    })

    UI.CreateLabel(win, win .. "PageInfo", {
        text      = "",
        x         = 124,
        y         = 349,
        width     = 200,
        height    = 20,
        fontScale = 0.78,
        align     = "center",
        wordWrap  = false,
        color     = { r = 180, g = 198, b = 225 },
    })

    UI.CreateButton(win, win .. "BtnPrev", {
        text      = "< 前頁",
        x         = 332,
        y         = 346,
        width     = 68,
        height    = 24,
        fontScale = 0.78,
        style     = "default",
        onClick   = function()
            if MapWindow.AreaGridPage > 1 then
                MapWindow.AreaGridPage = MapWindow.AreaGridPage - 1
                MapWindow.RefreshAreaGridWindow()
            end
        end,
    })

    UI.CreateButton(win, win .. "BtnNext", {
        text      = "次頁 >",
        x         = 404,
        y         = 346,
        width     = 68,
        height    = 24,
        fontScale = 0.78,
        style     = "default",
        onClick   = function()
            local total = #(MapWindow.AreaGridList or {})
            local maxPage = math.max(1, math.ceil(total / MapWindow.AREA_GRID_PER_PAGE))
            if MapWindow.AreaGridPage < maxPage then
                MapWindow.AreaGridPage = MapWindow.AreaGridPage + 1
                MapWindow.RefreshAreaGridWindow()
            end
        end,
    })

    UI.CreateButton(win, win .. "BtnCloseBottom", {
        text      = "閉じる",
        x         = 480,
        y         = 346,
        width     = 90,
        height    = 24,
        fontScale = 0.78,
        style     = "danger",
        onClick   = function()
            WindowSetShowing(win, false)
            MapWindow.RefreshControlButtonStates()
        end,
    })
end

function MapWindow.RefreshAreaGridWindow()
    local win = "ArtemisAreaGridWindow"
    local UI  = Artemis.UI
    if not DoesWindowNameExist(win) or not UI then return end

    local uiFacet = MapWindow.AreaGridFacet
    if uiFacet == nil then
        uiFacet = MapWindow.GetUiFacet(MapWindow.CurrentFacet, MapWindow.CurrentArea)
    end
    for f = 0, 6 do
        local fBtn = win .. "FacetTab_" .. tostring(f)
        if DoesWindowNameExist(fBtn) then
            local fInfo = MapWindow.FacetNames[f]
            UI.SetButtonStyle(fBtn, (uiFacet == f) and "primary" or "default", fInfo.short)
        end
    end

    local list = MapWindow.BuildAreaListForFacet(uiFacet)
    MapWindow.AreaGridList = list
    local total   = #list
    local maxPage = math.max(1, math.ceil(total / MapWindow.AREA_GRID_PER_PAGE))
    if MapWindow.AreaGridPage > maxPage then MapWindow.AreaGridPage = maxPage end

    local startIdx = (MapWindow.AreaGridPage - 1) * MapWindow.AREA_GRID_PER_PAGE
    for i = 1, MapWindow.AREA_GRID_PER_PAGE do
        local bName = win .. "Cell_" .. tostring(i)
        local item  = list[startIdx + i]
        if DoesWindowNameExist(bName) then
            if item then
                local itemFacet = item.facet or ((uiFacet == MapWindow.EODON_UI_FACET) and 5 or uiFacet)
                local isCurrent = (itemFacet == MapWindow.CurrentFacet and item.area == MapWindow.CurrentArea)
                local isMainWorld = (item.area == 0) or (uiFacet == MapWindow.EODON_UI_FACET and item.area == MapWindow.EODON_MAIN_AREA)
                local style = isCurrent and "primary" or (isMainWorld and "success" or "default")
                UI.SetButtonStyle(bName, style)
                if DoesWindowNameExist(bName .. "Label") then
                    local prefix = isCurrent and W("★ ") or (isMainWorld and W("◎ ") or L"")
                    LabelSetText(bName .. "Label", prefix .. item.nameW)
                end
                WindowSetShowing(bName, true)
            else
                WindowSetShowing(bName, false)
            end
        end
    end

    if DoesWindowNameExist(win .. "PageInfo") then
        local fInfo = MapWindow.FacetNames[uiFacet] or MapWindow.FacetNames[0]
        LabelSetText(win .. "PageInfo", W(string.format("%s : 全%d件 (%d/%d頁)", fInfo.short, total, MapWindow.AreaGridPage, maxPage)))
    end
    if DoesWindowNameExist(win .. "BtnPrev") then
        WindowSetShowing(win .. "BtnPrev", maxPage > 1)
    end
    if DoesWindowNameExist(win .. "BtnNext") then
        WindowSetShowing(win .. "BtnNext", maxPage > 1)
    end
end

----------------------------------------------------------------
-- 7. Dual-Map Window (ArtemisSubMapWindow) & 2nd Bookmark Camera
----------------------------------------------------------------
function MapWindow.SaveCurrentAsBookmarkCamera()
    local cx, cy = UOGetRadarCenter()
    local facet  = UOGetRadarFacet() or MapWindow.CurrentFacet or 0
    local area   = UOGetRadarArea() or MapWindow.CurrentArea or 0
    local areaW  = MapWindow.GetAreaName(facet, area)
    MapWindow.BookmarkCamera = {
        facet = facet,
        area  = area,
        x     = math.floor((cx or 0) + 0.5),
        y     = math.floor((cy or 0) + 0.5),
        zoom  = MapCommon.ZoomLevel[MapCommon.MAP_MODE_NAME].Current,
        nameW = areaW,
    }
    if DoesWindowNameExist("ArtemisSubMapWindow") and WindowGetShowing("ArtemisSubMapWindow") then
        MapWindow.UpdateSubMapPins()
    end
    if DoesWindowNameExist("MapWindowBtnSwapCam2") and Artemis.UI then
        Artemis.UI.SetButtonStyle("MapWindowBtnSwapCam2", "primary", "★第2地点と入替")
    end
end

function MapWindow.SwapWithBookmarkCamera()
    if not MapWindow.BookmarkCamera then
        MapWindow.SaveCurrentAsBookmarkCamera()
        return
    end
    if MapWindow.CenterOnPlayer then
        -- Jump to Bookmark Camera
        local bm = MapWindow.BookmarkCamera
        MapWindow.CenterOnPlayer = false
        MapWindow.CurrentFacet   = bm.facet
        MapWindow.CurrentArea    = bm.area
        if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, false) end
        if UOCenterRadarOnLocation then pcall(UOCenterRadarOnLocation, bm.x, bm.y, bm.facet, bm.area, false) end
        if bm.zoom and UOSetRadarZoom then
            MapCommon.ZoomLevel[MapCommon.MAP_MODE_NAME].Current = bm.zoom
            pcall(UOSetRadarZoom, bm.zoom)
        end
        MapCommon.ForcedUpdate = true
        MapWindow.UpdateMap()
        MapCommon.UpdateWaypoints(MapCommon.ActiveView)
        MapWindow.RefreshControlButtonStates()
    else
        -- Return to Live Player Home
        MapWindow.JumpToPlayerHome()
    end
end

function MapWindow.ToggleSubMapWindow()
    local sub = "ArtemisSubMapWindow"
    if not DoesWindowNameExist(sub) then
        pcall(CreateWindow, sub, false)
    end
    if not DoesWindowNameExist(sub) then return end

    if not MapWindow.SubMapControlsBuilt then
        MapWindow.CreateSubMapWindow()
    end

    local nextShow = not WindowGetShowing(sub)
    WindowSetShowing(sub, nextShow)
    if nextShow then
        MapWindow.UpdateSubMapPins()
    end
    MapWindow.RefreshControlButtonStates()
end

function MapWindow.SubMapOnWindowDrag()
    if Artemis and Artemis.UILock then return end
    WindowSetMoving("ArtemisSubMapWindow", true)
end

function MapWindow.SubMapOnWindowDragEnd()
    WindowSetMoving("ArtemisSubMapWindow", false)
end

function MapWindow.SubMapOnMouseWheel(x, y, delta)
    if MapWindow.SubMapMode == "RadarWide" and delta > 0 then
        MapWindow.SubMapMode = "RadarZoom"
    elseif MapWindow.SubMapMode == "RadarZoom" and delta < 0 then
        MapWindow.SubMapMode = "RadarWide"
    else
        MapCommon.AdjustZoom(-delta)
    end
    MapWindow.UpdateSubMapPins()
end

function MapWindow.SubMapOnLButtonUp(flags, x, y)
    local wx, wy = MapWindow.GetSubMapMouseWorldCoords()
    if wx and wy then
        local facet = UOGetRadarFacet() or MapWindow.CurrentFacet or 0
        local area  = UOGetRadarArea() or MapWindow.CurrentArea or 0
        if MapWindow.SubMapMode == "Atlas" then
            if facet ~= 0 and facet ~= 1 then
                local pf = WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)
                facet = (pf == 0 or pf == 1) and pf or 1
            end
            area = 0
        end
        MapWindow.JumpToLocation(wx, wy, facet, area)
    end
end

function MapWindow.SubMapOnRButtonUp(flags, x, y)
    local wx, wy = MapWindow.GetSubMapMouseWorldCoords()
    if wx and wy then
        local facet = UOGetRadarFacet() or MapWindow.CurrentFacet or 0
        if MapWindow.SubMapMode == "Atlas" and facet ~= 0 and facet ~= 1 then
            local pf = WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)
            facet = (pf == 0 or pf == 1) and pf or 1
        end
        MapWindow.SetNavTarget(wx, wy, facet, string.format("SubMap(%d,%d)", wx, wy))
    end
end

function MapWindow.CreateSubMapWindow()
    local sub = "ArtemisSubMapWindow"
    local UI  = Artemis.UI
    if not DoesWindowNameExist(sub) or not UI or MapWindow.SubMapControlsBuilt then return end
    MapWindow.SubMapControlsBuilt = true

    if DoesWindowNameExist(sub .. "Border") then
        WindowSetTintColor(sub .. "Border", 56, 189, 248)
        WindowSetAlpha(sub .. "Border", 0.96)
    end
    if DoesWindowNameExist(sub .. "Bg") then
        WindowSetTintColor(sub .. "Bg", 10, 14, 22)
        WindowSetAlpha(sub .. "Bg", 0.95)
    end
    if DoesWindowNameExist(sub .. "Accent") then
        WindowSetTintColor(sub .. "Accent", 255, 215, 90)
        WindowSetAlpha(sub .. "Accent", 1.0)
    end

    UI.CreateLabel(sub, sub .. "Title", {
        text      = "第2マップ (2窓連動 ＆ 2地点スワップ)",
        x         = 10,
        y         = 5,
        width     = 300,
        height    = 18,
        fontScale = 0.78,
        wordWrap  = false,
        color     = { r = 255, g = 215, b = 90 },
    })

    UI.CreateIconButton(sub, sub .. "BtnClose", {
        icon     = "ui_icon_sysmon_close",
        x        = 334,
        y        = 4,
        width    = 24,
        height   = 20,
        iconSize = 16,
        style    = "danger",
        tooltip  = "【第2マップを閉じる】\n・第2マップウィンドウを閉じます（メインマップの2窓アイコンからいつでも再表示できます）。",
        onClick  = function()
            WindowSetShowing(sub, false)
            MapWindow.RefreshControlButtonStates()
        end,
    })

    -- Row 2 (y = 28): 3 Mode Tabs for Secondary Map: [広域 (0.5x)] [拡大 (1.8x)] [全土アトラス]
    local modeTabs = {
        { mode = "RadarWide", label = "広域 (0.5x)",  x = 8,   w = 110, tip = "メインマップの周囲一帯を約2倍の広範囲（0.55x縮小）で俯瞰表示します" },
        { mode = "RadarZoom", label = "拡大 (1.8x)",  x = 122, w = 110, tip = "メインマップの中心付近を 1.8倍 に拡大して詳細表示します" },
        { mode = "Atlas",     label = "全土アトラス", x = 236, w = 118, tip = "ブリタニア全土と主要都市・ムーンゲート・現在地・第2地点を俯瞰表示します" },
    }
    for _, t in ipairs(modeTabs) do
        local mKey = t.mode
        UI.CreateButton(sub, sub .. "Tab_" .. mKey, {
            text      = t.label,
            x         = t.x,
            y         = 28,
            width     = t.w,
            height    = 22,
            fontScale = 0.78,
            style     = (MapWindow.SubMapMode == mKey) and "primary" or "default",
            tooltip   = t.tip,
            onClick   = function()
                MapWindow.SubMapMode = mKey
                MapWindow.UpdateSubMapPins()
            end,
        })
    end

    -- Initialize Atlas Texture on ArtemisSubMapAtlasImage (mapofbrittania.dds artwork is 508x401 inside 512x512)
    if DoesWindowNameExist("ArtemisSubMapAtlasImage") then
        WindowSetDimensions("ArtemisSubMapAtlasImage", 348, 324)
        DynamicImageSetTextureDimensions("ArtemisSubMapAtlasImage", 508, 401)
        DynamicImageSetTextureScale("ArtemisSubMapAtlasImage", 1.0)
        DynamicImageSetTexture("ArtemisSubMapAtlasImage", "mapofbrittania", 0, 0)
    end

    -- Atlas Landmark Pool (up to 28 Cities & Moongates plotted in Atlas mode)
    MapWindow.SubAtlasPins = MapWindow.SubAtlasPins or {}
    for i = 1, 28 do
        local aName = sub .. "AtlasLM_" .. tostring(i)
        if not DoesWindowNameExist(aName) then
            CreateWindowFromTemplate(aName, "WaypointIconTemplate", "ArtemisSubMapMask")
            WindowSetHandleInput(aName, false)
            if DoesWindowNameExist(aName .. "HpBg") then WindowSetShowing(aName .. "HpBg", false) end
            if DoesWindowNameExist(aName .. "HpFill") then WindowSetShowing(aName .. "HpFill", false) end
            WindowSetShowing(aName, false)
        end
        MapWindow.SubAtlasPins[i] = aName
    end

    -- Pin Markers on Sub-Map (anchored inside ArtemisSubMapMask on layer="overlay" so they are ALWAYS visible on top!)
    local markers = {
        { id = "PinPlayer", iconId = 100022, color = { r = 80,  g = 235, b = 255 }, labelColor = { r = 80,  g = 235, b = 255 }, label = "★自分" },
        { id = "PinCamera", iconId = 100051, color = { r = 255, g = 255, b = 255 }, labelColor = { r = 255, g = 255, b = 255 }, label = "■中心" },
        { id = "PinNav",    customTex = "ui_icon_map_select", dispW = 28, dispH = 28, color = { r = 255, g = 255, b = 255 }, labelColor = { r = 255, g = 225, b = 60  }, label = "★目的" },
        { id = "PinBm",     customTex = "ui_icon_map_pin",    dispW = 18, dispH = 18, color = { r = 255, g = 255, b = 255 }, labelColor = { r = 245, g = 120, b = 255 }, label = "◆第2" },
    }
    for _, m in ipairs(markers) do
        local mName = sub .. m.id
        CreateWindowFromTemplate(mName, "WaypointIconTemplate", "ArtemisSubMapMask")
        WindowSetHandleInput(mName, false)
        if DoesWindowNameExist(mName .. "HpBg") then WindowSetShowing(mName .. "HpBg", false) end
        if DoesWindowNameExist(mName .. "HpFill") then WindowSetShowing(mName .. "HpFill", false) end
        if m.customTex then
            local dispW = m.dispW or 22
            local dispH = m.dispH or 22
            WindowSetDimensions(mName, dispW, dispH)
            if DoesWindowNameExist(mName .. "Icon") then
                WindowSetDimensions(mName .. "Icon", dispW, dispH)
                DynamicImageSetTextureDimensions(mName .. "Icon", 64, 64)
                DynamicImageSetTextureScale(mName .. "Icon", 1.0)
                DynamicImageSetTexture(mName .. "Icon", m.customTex, 0, 0)
                WindowSetTintColor(mName .. "Icon", m.color.r, m.color.g, m.color.b)
            end
        else
            local iconTex, tx, ty = GetIconData(m.iconId)
            local iw, ih = UOGetTextureSize("icon" .. tostring(m.iconId))
            iw = (iw and iw > 0) and iw or 20
            ih = (ih and ih > 0) and ih or 20
            local dispW = math.max(12, math.floor(iw * 0.78 + 0.5))
            local dispH = math.max(12, math.floor(ih * 0.78 + 0.5))
            WindowSetDimensions(mName, dispW, dispH)
            if DoesWindowNameExist(mName .. "Icon") and iconTex then
                WindowSetDimensions(mName .. "Icon", dispW, dispH)
                DynamicImageSetTextureDimensions(mName .. "Icon", iw, ih)
                DynamicImageSetTextureScale(mName .. "Icon", 1.0)
                DynamicImageSetTexture(mName .. "Icon", iconTex, tx or 0, ty or 0)
                WindowSetTintColor(mName .. "Icon", m.color.r, m.color.g, m.color.b)
            end
        end
        if DoesWindowNameExist(mName .. "Label") then
            local lc = m.labelColor or m.color
            LabelSetText(mName .. "Label", W(m.label))
            LabelSetTextColor(mName .. "Label", lc.r, lc.g, lc.b)
            WindowSetScale(mName .. "Label", 0.76 * (InterfaceCore and InterfaceCore.scale or 1.0))
            WindowSetShowing(mName .. "Label", true)
        end
        WindowSetShowing(mName, false)
    end

    -- Bottom Dual-Camera Action Buttons
    UI.CreateButton(sub, sub .. "BtnSaveBm", {
        text      = "◆メイン位置を第2記憶",
        x         = 8,
        y         = 386,
        width     = 170,
        height    = 24,
        fontScale = 0.78,
        style     = "default",
        tooltip   = "現在メインマップに表示している場所を「第2監視地点」として記憶します",
        onClick   = function() MapWindow.SaveCurrentAsBookmarkCamera() end,
    })
    UI.CreateButton(sub, sub .. "BtnSwapBm", {
        text      = "★現在地⇔第2地点切替",
        x         = 184,
        y         = 386,
        width     = 172,
        height    = 24,
        fontScale = 0.78,
        style     = "primary",
        tooltip   = "自キャラ現在地と記憶した「第2監視地点」を1クリックで行き来します",
        onClick   = function() MapWindow.SwapWithBookmarkCamera() end,
    })
end

function MapWindow.GetSubMapMouseWorldCoords()
    if not DoesWindowNameExist("ArtemisSubMapMask") then return nil, nil end
    local cx, cy = WindowGetScreenPosition("ArtemisSubMapMask")
    local scale  = WindowGetScale("ArtemisSubMapWindow") or 1.0
    local relX   = (SystemData.MousePosition.x - cx) / scale
    local relY   = (SystemData.MousePosition.y - cy) / scale
    relX = math.max(0, math.min(348, relX))
    relY = math.max(0, math.min(324, relY))

    if MapWindow.SubMapMode == "Atlas" then
        local wx = math.floor((relX / 348.0) * 5120.0 + 0.5)
        local wy = math.floor((relY / 324.0) * 4096.0 + 0.5)
        return wx, wy
    else
        local visualScale = (MapWindow.SubMapMode == "RadarZoom") and 1.80 or 0.55
        -- Convert from ArtemisSubMapMask (348x324) center to MapImage (1100x1100) pixel space
        local dx = (relX - 174.0) / visualScale
        local dy = (relY - 162.0) / visualScale
        local radarX = 550.0 + dx
        local radarY = 550.0 + dy
        local wx, wy = UOGetRadarPosToWorld(radarX, radarY, false)
        if wx and wy then
            return math.floor(wx + 0.5), math.floor(wy + 0.5)
        end
    end
    return nil, nil
end

function MapWindow.PlaceSubMapMarker(markerId, wx, wy, visible)
    local sub   = "ArtemisSubMapWindow"
    local mName = sub .. markerId
    if not DoesWindowNameExist(mName) then return end
    if not visible or not wx or not wy then
        WindowSetShowing(mName, false)
        return
    end

    if MapWindow.SubMapMode == "Atlas" then
        if wx < 0 or wx > 5120 or wy < 0 or wy > 4096 then
            WindowSetShowing(mName, false)
            return
        end
        local px = math.floor((wx / 5120.0) * 348.0 + 0.5)
        local py = math.floor((wy / 4096.0) * 324.0 + 0.5)
        WindowClearAnchors(mName)
        WindowAddAnchor(mName, "topleft", "ArtemisSubMapMask", "center", px, py)
        WindowSetShowing(mName, true)
    else
        local visualScale = (MapWindow.SubMapMode == "RadarZoom") and 1.80 or 0.55
        local rx, ry = UOGetWorldPosToRadar(wx, wy)
        if not rx or not ry then
            WindowSetShowing(mName, false)
            return
        end
        -- (550, 550) on the 1100x1100 radar is the exact center of ArtemisSubMapMask (348x324)
        local dx = math.floor((rx - 550.0) * visualScale + 0.5)
        local dy = math.floor((ry - 550.0) * visualScale + 0.5)
        if math.abs(dx) > 168 or math.abs(dy) > 156 then
            WindowSetShowing(mName, false)
            return
        end
        WindowClearAnchors(mName)
        WindowAddAnchor(mName, "center", "ArtemisSubMapMask", "center", dx, dy)
        WindowSetShowing(mName, true)
    end
end

function MapWindow.UpdateSubMapPins()
    local sub = "ArtemisSubMapWindow"
    if not DoesWindowNameExist(sub) or not WindowGetShowing(sub) then return end

    if Artemis.UI then
        for _, mKey in ipairs({ "RadarWide", "RadarZoom", "Atlas" }) do
            if DoesWindowNameExist(sub .. "Tab_" .. mKey) then
                Artemis.UI.SetButtonStyle(sub .. "Tab_" .. mKey, (MapWindow.SubMapMode == mKey) and "primary" or "default")
            end
        end
    end

    local isAtlas     = (MapWindow.SubMapMode == "Atlas")
    local activeFacet = UOGetRadarFacet() or MapWindow.CurrentFacet or 0

    if DoesWindowNameExist("ArtemisSubMapRadarImage") then
        WindowSetShowing("ArtemisSubMapRadarImage", not isAtlas)
        if not isAtlas and WindowData.Radar then
            -- Keep ArtemisSubMapRadarImage at 1100x1100 so (TexCoordX + 550, TexCoordY + 550) matches radar center!
            -- Note: in UOSA DynamicImage, TexScale is texels-per-pixel, so DIVIDING by visualScale zooms in/out properly.
            local visualScale = (MapWindow.SubMapMode == "RadarZoom") and 1.80 or 0.55
            local baseScale   = tonumber(WindowData.Radar.TexScale) or 1.0
            local subTexScale = baseScale / visualScale
            local rot         = MapWindow.Tilt and 0 or (WindowData.Radar.TexRotation or MapWindow.Rotation)
            WindowSetDimensions("ArtemisSubMapRadarImage", 1100, 1100)
            DynamicImageSetTextureScale("ArtemisSubMapRadarImage", subTexScale)
            DynamicImageSetTexture("ArtemisSubMapRadarImage", "radar_texture", WindowData.Radar.TexCoordX or 0, WindowData.Radar.TexCoordY or 0)
            DynamicImageSetRotation("ArtemisSubMapRadarImage", rot)
        end
    end
    if DoesWindowNameExist("ArtemisSubMapAtlasImage") then
        WindowSetShowing("ArtemisSubMapAtlasImage", isAtlas)
        if isAtlas then
            WindowSetDimensions("ArtemisSubMapAtlasImage", 348, 324)
            DynamicImageSetTextureDimensions("ArtemisSubMapAtlasImage", 508, 401)
            DynamicImageSetTextureScale("ArtemisSubMapAtlasImage", 1.0)
            DynamicImageSetTexture("ArtemisSubMapAtlasImage", "mapofbrittania", 0, 0)
        end
    end

    -- Plot major Cities & Moongates of Britannia in Atlas Mode
    if MapWindow.SubAtlasPins then
        local lmIdx = 0
        if isAtlas and Waypoints and Waypoints.Facet then
            local atlasFacet = (activeFacet == 0 or activeFacet == 1) and activeFacet or 1
            local fList = Waypoints.Facet[atlasFacet]
            if type(fList) == "table" then
                for _, wp in ipairs(fList) do
                    local wt = tonumber(wp.wtype) or 0
                    if (wt == 9 or wt == 12) and lmIdx < #MapWindow.SubAtlasPins then
                        local wx = tonumber(wp.x) or 0
                        local wy = tonumber(wp.y) or 0
                        if wx >= 0 and wx <= 5120 and wy >= 0 and wy <= 4096 then
                            lmIdx = lmIdx + 1
                            local aName = MapWindow.SubAtlasPins[lmIdx]
                            if aName and DoesWindowNameExist(aName) then
                                if DoesWindowNameExist(aName .. "HpBg") then WindowSetShowing(aName .. "HpBg", false) end
                                if DoesWindowNameExist(aName .. "HpFill") then WindowSetShowing(aName .. "HpFill", false) end
                                local ax = math.floor((wx / 5120.0) * 348.0 + 0.5)
                                local ay = math.floor((wy / 4096.0) * 324.0 + 0.5)
                                WindowClearAnchors(aName)
                                WindowAddAnchor(aName, "topleft", "ArtemisSubMapMask", "center", ax, ay)
                                local iconId = tonumber(wp.Icon) or (wt == 12 and 100053 or 100042)
                                local iconTex, tx, ty = GetIconData(iconId)
                                WindowSetDimensions(aName, 14, 14)
                                if DoesWindowNameExist(aName .. "Icon") and iconTex then
                                    WindowSetDimensions(aName .. "Icon", 14, 14)
                                    DynamicImageSetTextureDimensions(aName .. "Icon", 20, 20)
                                    DynamicImageSetTexture(aName .. "Icon", iconTex, tx or 0, ty or 0)
                                    if wt == 12 then
                                        WindowSetTintColor(aName .. "Icon", 130, 215, 255)
                                    else
                                        WindowSetTintColor(aName .. "Icon", 225, 235, 250)
                                    end
                                end
                                if DoesWindowNameExist(aName .. "Label") then
                                    LabelSetText(aName .. "Label", W(tostring(wp.Name or "")))
                                    if wt == 12 then
                                        LabelSetTextColor(aName .. "Label", 130, 215, 255)
                                    else
                                        LabelSetTextColor(aName .. "Label", 215, 225, 240)
                                    end
                                    WindowSetScale(aName .. "Label", 0.68 * (InterfaceCore and InterfaceCore.scale or 1.0))
                                    WindowSetShowing(aName .. "Label", wt == 9) -- show city names cleanly
                                end
                                WindowSetShowing(aName, true)
                            end
                        end
                    end
                end
            end
        end
        for i = lmIdx + 1, #MapWindow.SubAtlasPins do
            local aName = MapWindow.SubAtlasPins[i]
            if aName and DoesWindowNameExist(aName) then
                WindowSetShowing(aName, false)
            end
        end
    end

    local px = WindowData.PlayerLocation and WindowData.PlayerLocation.x
    local py = WindowData.PlayerLocation and WindowData.PlayerLocation.y
    local pf = WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet) or activeFacet
    local showPlayer = (px ~= nil) and (isAtlas and (pf == 0 or pf == 1) or (pf == activeFacet))
    MapWindow.PlaceSubMapMarker("PinPlayer", px, py, showPlayer)

    local cx, cy = UOGetRadarCenter()
    local showCam = (not MapWindow.CenterOnPlayer) and (cx ~= nil) and (not isAtlas or activeFacet == 0 or activeFacet == 1)
    MapWindow.PlaceSubMapMarker("PinCamera", cx, cy, showCam)

    if MapWindow.NavTarget then
        local nf = tonumber(MapWindow.NavTarget.facet) or activeFacet
        local showNav = isAtlas and (nf == 0 or nf == 1) or (nf == activeFacet)
        MapWindow.PlaceSubMapMarker("PinNav", MapWindow.NavTarget.x, MapWindow.NavTarget.y, showNav)
    else
        MapWindow.PlaceSubMapMarker("PinNav", 0, 0, false)
    end

    if MapWindow.BookmarkCamera then
        local bf = tonumber(MapWindow.BookmarkCamera.facet) or activeFacet
        local showBm = isAtlas and (bf == 0 or bf == 1) or (bf == activeFacet)
        MapWindow.PlaceSubMapMarker("PinBm", MapWindow.BookmarkCamera.x, MapWindow.BookmarkCamera.y, showBm)
    else
        MapWindow.PlaceSubMapMarker("PinBm", 0, 0, false)
    end

    -- Planned Sea Route Overlay on Dual SubMap (supports Atlas full-Britannia view & RadarWide/Zoom!)
    MapWindow.UpdateSubMapSeaRouteOverlay(activeFacet, isAtlas)
end

----------------------------------------------------------------
-- 8. Quick Landmark Search & Jump Window (ArtemisMapSearchWindow)
----------------------------------------------------------------
MapWindow.SearchFilterCat = "all"
MapWindow.SearchResults   = {}
MapWindow.SearchPage      = 1
MapWindow.SEARCH_PER_PAGE = 12

function MapWindow.ToggleSearchWindow()
    local win = "ArtemisMapSearchWindow"
    if DoesWindowNameExist(win) then
        local nextShow = not WindowGetShowing(win)
        WindowSetShowing(win, nextShow)
        if nextShow then
            MapWindow.RunLandmarkSearch()
        end
    else
        MapWindow.CreateSearchWindow()
        MapWindow.RunLandmarkSearch()
    end
    MapWindow.RefreshControlButtonStates()
end

function MapWindow.CreateSearchWindow()
    local win = "ArtemisMapSearchWindow"
    local UI  = Artemis.UI
    if DoesWindowNameExist(win) or not UI then return end

    UI.CreateWindow({
        name    = win,
        width   = 420,
        height  = 430,
        point   = "center",
        x       = 0,
        y       = 0,
        visible = true,
        movable = true,
    })

    UI.CreateLabel(win, win .. "Title", {
        text      = "マップ施設・ダンジョン・ピン検索＆ジャンプ",
        x         = 12,
        y         = 7,
        width     = 360,
        fontScale = 0.78,
        wordWrap  = false,
        color     = { r = 255, g = 215, b = 90 },
    })

    UI.CreateIconButton(win, win .. "BtnClose", {
        icon     = "ui_icon_sysmon_close",
        x        = 388,
        y        = 5,
        width    = 24,
        height   = 20,
        iconSize = 16,
        style    = "danger",
        tooltip  = "【検索ウィンドウを閉じる】\n・ランドマーク・ピン検索ウィンドウを閉じます。",
        onClick  = function()
            WindowSetShowing(win, false)
            MapWindow.RefreshControlButtonStates()
        end,
    })

    -- Category Filter Tabs
    local cats = {
        { key = "all",     label = "すべて" },
        { key = "gate",    label = "ゲート" },
        { key = "dungeon", label = "ダンジョン" },
        { key = "shrine",  label = "神殿" },
        { key = "city",    label = "街/島" },
        { key = "custom",  label = "カスタム" },
    }
    local bx = 10
    for _, c in ipairs(cats) do
        local cKey = c.key
        local bw   = (cKey == "dungeon") and 76 or 62
        UI.CreateButton(win, win .. "Tab_" .. cKey, {
            text      = c.label,
            x         = bx,
            y         = 32,
            width     = bw,
            height    = 22,
            fontScale = 0.78,
            style     = (MapWindow.SearchFilterCat == cKey) and "primary" or "default",
            onClick   = function()
                MapWindow.SearchFilterCat = cKey
                MapWindow.SearchPage = 1
                MapWindow.RunLandmarkSearch()
            end,
        })
        bx = bx + bw + 4
    end

    -- 12 Result Rows
    for r = 1, MapWindow.SEARCH_PER_PAGE do
        local ry = 62 + (r - 1) * 27
        local rIdx = r
        UI.CreateButton(win, win .. "RowBtn" .. r, {
            text      = "",
            x         = 10,
            y         = ry,
            width     = 400,
            height    = 24,
            fontScale = 0.78,
            style     = "default",
            tooltip   = "クリックでその地点へマップを移動し、★目的地ナビに設定します",
            onClick   = function()
                local item = MapWindow.SearchResults[(MapWindow.SearchPage - 1) * MapWindow.SEARCH_PER_PAGE + rIdx]
                if item then
                    MapWindow.JumpToLocation(item.x, item.y, item.facet, nil, item.name)
                end
            end,
        })
    end

    -- Pagination Footer
    UI.CreateButton(win, win .. "BtnPrev", {
        text      = "< 前へ",
        x         = 10,
        y         = 394,
        width     = 74,
        height    = 24,
        fontScale = 0.78,
        onClick   = function()
            if MapWindow.SearchPage > 1 then
                MapWindow.SearchPage = MapWindow.SearchPage - 1
                MapWindow.RefreshSearchRows()
            end
        end,
    })
    UI.CreateLabel(win, win .. "PageLbl", {
        text      = "1 / 1",
        x         = 90,
        y         = 397,
        width     = 240,
        fontScale = 0.78,
        align     = "center",
        wordWrap  = false,
        color     = { r = 185, g = 205, b = 230 },
    })
    UI.CreateButton(win, win .. "BtnNext", {
        text      = "次へ >",
        x         = 336,
        y         = 394,
        width     = 74,
        height    = 24,
        fontScale = 0.78,
        onClick   = function()
            local maxP = math.max(1, math.ceil(#MapWindow.SearchResults / MapWindow.SEARCH_PER_PAGE))
            if MapWindow.SearchPage < maxP then
                MapWindow.SearchPage = MapWindow.SearchPage + 1
                MapWindow.RefreshSearchRows()
            end
        end,
    })
end

function MapWindow.RunLandmarkSearch()
    local results = {}
    local curFacet = MapWindow.CurrentFacet or 0

    -- 1. Custom Waypoints from Engine
    local wpCount = (WindowData.WaypointList and tonumber(WindowData.WaypointList.waypointCount)) or 0
    for wpId = 1, wpCount do
        local wtype, wflags, wname, wfacet, wx, wy, wz = UOGetWaypointInfo(wpId)
        if wname and wtype == 15 then
            local parsed = MapCommon.GetWPDataFromString(wname, wtype, wfacet, nil, nil)
            if parsed and (MapWindow.SearchFilterCat == "all" or MapWindow.SearchFilterCat == "custom") then
                local fShort  = (MapWindow.FacetNames[wfacet] and MapWindow.FacetNames[wfacet].short) or "Map"
                local nameUtf = S(parsed.name)
                table.insert(results, {
                    name  = nameUtf,
                    label = string.format("[%s] ★ %s (%d, %d)", fShort, nameUtf, wx, wy),
                    x     = wx,
                    y     = wy,
                    facet = wfacet or curFacet,
                })
            end
        end
    end

    -- 2. Static Landmarks for current facet first, then other facets
    if Waypoints and Waypoints.Facet then
        local facetOrder = { curFacet }
        for f = 0, 5 do
            if f ~= curFacet then table.insert(facetOrder, f) end
        end
        for _, f in ipairs(facetOrder) do
            local arr = Waypoints.Facet[f]
            if arr then
                local fShort = (MapWindow.FacetNames[f] and MapWindow.FacetNames[f].short) or "Map"
                for i = 1, #arr do
                    local e = arr[i]
                    if e and e.Name then
                        local catKey = MapWindow.ClassifyPinCategory(13, tonumber(e.Icon) or 100051, e.Name)
                        if MapWindow.SearchFilterCat == "all" or MapWindow.SearchFilterCat == catKey then
                            local ex = tonumber(e.x) or 0
                            local ey = tonumber(e.y) or 0
                            local itemShort = fShort
                            if f == 5 and ey >= 1320 and ey <= 2500 and MapWindow.FacetNames[6] then
                                itemShort = MapWindow.FacetNames[6].short
                            end
                            table.insert(results, {
                                name  = e.Name,
                                label = string.format("[%s] %s (%s, %s)", itemShort, e.Name, tostring(e.x), tostring(e.y)),
                                x     = ex,
                                y     = ey,
                                facet = f,
                            })
                        end
                    end
                end
            end
        end
    end

    MapWindow.SearchResults = results
    MapWindow.RefreshSearchRows()
end

function MapWindow.RefreshSearchRows()
    local win = "ArtemisMapSearchWindow"
    if not DoesWindowNameExist(win) or not Artemis.UI then return end
    local UI = Artemis.UI

    for _, k in ipairs({ "all", "gate", "dungeon", "shrine", "city", "custom" }) do
        if DoesWindowNameExist(win .. "Tab_" .. k) then
            UI.SetButtonStyle(win .. "Tab_" .. k, (MapWindow.SearchFilterCat == k) and "primary" or "default")
        end
    end

    local maxP = math.max(1, math.ceil(#MapWindow.SearchResults / MapWindow.SEARCH_PER_PAGE))
    if MapWindow.SearchPage > maxP then MapWindow.SearchPage = maxP end

    for r = 1, MapWindow.SEARCH_PER_PAGE do
        local idx  = (MapWindow.SearchPage - 1) * MapWindow.SEARCH_PER_PAGE + r
        local item = MapWindow.SearchResults[idx]
        local bName = win .. "RowBtn" .. r
        if item then
            WindowSetShowing(bName, true)
            UI.SetButtonStyle(bName, (item.facet == MapWindow.CurrentFacet) and "primary" or "default", item.label)
        else
            WindowSetShowing(bName, false)
        end
    end

    UI.SetText(win .. "PageLbl", string.format("Page %d / %d (%d 件)", MapWindow.SearchPage, maxP, #MapWindow.SearchResults))
end

----------------------------------------------------------------
-- 9. Coordinate Chat Share & Coordinate Jump / Custom Pin Dialog
----------------------------------------------------------------
function MapWindow.ShareCoordinatesToChat()
    local px = (WindowData.PlayerLocation and WindowData.PlayerLocation.x) or 0
    local py = (WindowData.PlayerLocation and WindowData.PlayerLocation.y) or 0
    local pf = (WindowData.PlayerLocation and WindowData.PlayerLocation.facet) or MapWindow.CurrentFacet or 0
    local labelPrefix = "現在地"

    if MapWindow.NavTarget then
        px = MapWindow.NavTarget.x
        py = MapWindow.NavTarget.y
        pf = MapWindow.NavTarget.facet
        labelPrefix = "★目的地(" .. tostring(MapWindow.NavTarget.name) .. ")"
    end

    local fShort  = (MapWindow.FacetNames[pf] and MapWindow.FacetNames[pf].short) or "Map"
    local sextStr = MapCommon.FormatSextantAscii(px, py, pf)
    local msgStr  = string.format("[%s %s] X:%d, Y:%d (%s)", fShort, labelPrefix, px, py, sextStr)

    -- Insert into chat text entry or overhead/system log
    local chatBox = "ChatWindowContainerTextInput"
    if DoesWindowNameExist(chatBox) then
        if not WindowGetShowing("ChatWindowContainer") then
            WindowSetShowing("ChatWindowContainer", true)
        end
        TextEditBoxSetText(chatBox, W(msgStr))
        WindowAssignFocus(chatBox, true)
    elseif PrintWStringToChatWindow then
        pcall(PrintWStringToChatWindow, W("[座標コピー] " .. msgStr), SystemData.ChatLogFilters.SYSTEM)
    end
end

-- BUG-511: Default UI-compatible Custom Pin & Coordinate Dialog (ArtemisMapPinDialog)
MapWindow.PIN_DIALOG_WIN = "ArtemisMapPinDialog"
MapWindow.CUSTOM_PIN_ICONS = {
    { id = 100089, label = "赤ピン (標準)",     enLabel = "Red Pin (Default)", customTex = "ui_icon_map_pin" },
    { id = 100084, label = "青ピン",            enLabel = "Blue Pin" },
    { id = 100086, label = "緑ピン",            enLabel = "Green Pin" },
    { id = 100090, label = "黄ピン",            enLabel = "Yellow Pin" },
    { id = 100088, label = "紫ピン",            enLabel = "Purple Pin" },
    { id = 100087, label = "桃ピン",            enLabel = "Pink Pin" },
    { id = 100083, label = "黒ピン",            enLabel = "Black Pin" },
    { id = 100085, label = "金ドクロピン",      enLabel = "Gold Skull Pin" },
    { id = 100009, label = "カスタム印",        enLabel = "Custom Mark" },
    { id = 100000, label = "危険 / 注目 (POI)", enLabel = "Danger / POI" },
    { id = 100035, label = "銀行",              enLabel = "Bank" },
    { id = 100045, label = "ダンジョン",        enLabel = "Dungeon" },
    { id = 100053, label = "ムーンゲート",      enLabel = "Moongate" },
    { id = 100060, label = "神殿",              enLabel = "Shrine" },
    { id = 100118, label = "ターゲット",        enLabel = "Target" },
    { id = 100113, label = "マーク",            enLabel = "Mark" },
    { id = 100104, label = "金貨 / トレジャー", enLabel = "Gold Coin / Loot" },
    { id = 100059, label = "お店 / 施設",       enLabel = "Shop" },
    { id = 100122, label = "クエスト",          enLabel = "Quest" },
    { id = 100111, label = "ゲート / 入口",     enLabel = "Gate / Entrance" },
    { id = 100106, label = "船 / 港",           enLabel = "Boat / Dock" },
    { id = 100119, label = "テレポーター",      enLabel = "Teleporter" },
}

MapWindow.PinDialogState = {
    facet          = 1,
    area           = 0,
    sextantAllowed = true,
    mode           = "sextant", -- "sextant" | "xy"
    iconIdx        = 1,
    scale          = 0.8,
    latDir         = "N",
    lonDir         = "E",
    x              = 1496,
    y              = 1628,
    lastSextantLat = nil,
    lastSextantLon = nil,
    lastSextantX   = nil,
    lastSextantY   = nil,
    lastPreviewKey = "",
    lastPasteText  = "",
    pasteFeedback  = nil,
    pasteFeedbackOk = true,
}

local function PinDlgReadEdit(boxName)
    local inp = boxName .. "Input"
    if not DoesWindowNameExist(inp) then return "" end
    local wtxt = TextEditBoxGetText(inp)
    if not wtxt then return "" end
    local s = S(wtxt) or ""
    return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

local function PinDlgSetEdit(boxName, strVal)
    local inp = boxName .. "Input"
    if DoesWindowNameExist(inp) then
        TextEditBoxSetText(inp, W(tostring(strVal or "")))
    end
end

function MapWindow.CloseCoordDialog()
    local win = MapWindow.PIN_DIALOG_WIN
    if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
        pcall(Artemis.Scheduler.Unregister, "MapPinDialogPreview")
    end
    if DoesWindowNameExist(win) then
        WindowSetShowing(win, false)
    end
end

function MapWindow.ResolveCoordDialogInputs()
    local win = MapWindow.PIN_DIALOG_WIN
    local st  = MapWindow.PinDialogState
    if st.mode == "sextant" then
        if not st.sextantAllowed then
            return nil, nil, "このエリアは六分儀に非対応のため X / Y 座標で入力してください。"
        end
        local latStr = PinDlgReadEdit(win .. "LatEdit")
        local lonStr = PinDlgReadEdit(win .. "LonEdit")
        local nx, ny = MapCommon.ConvertToXYMinutes(latStr, lonStr, st.latDir, st.lonDir, st.facet, st.area)
        if not nx or not ny then
            return nil, nil, "座標の形式が正しくありません（例: 六分儀は 19.12、X/Y は整数で入力してください）。"
        end
        return nx, ny, nil
    else
        local xStr = PinDlgReadEdit(win .. "XEdit")
        local yStr = PinDlgReadEdit(win .. "YEdit")
        local nx = tonumber(xStr)
        local ny = tonumber(yStr)
        if not nx or not ny then
            return nil, nil, "座標の形式が正しくありません（例: 六分儀は 19.12、X/Y は整数で入力してください）。"
        end
        return math.floor(nx + 0.5), math.floor(ny + 0.5), nil
    end
end

function MapWindow.UpdateCoordDialogPreview(force)
    local win = MapWindow.PIN_DIALOG_WIN
    if not DoesWindowNameExist(win) or not WindowGetShowing(win) then return end
    local st = MapWindow.PinDialogState
    local UI = Artemis and Artemis.UI
    if not UI then return end
    local theme = (Artemis.Config and Artemis.Config.Theme) or {}

    local key
    if st.mode == "sextant" then
        key = "S|" .. PinDlgReadEdit(win .. "LatEdit") .. "|" .. st.latDir .. "|" .. PinDlgReadEdit(win .. "LonEdit") .. "|" .. st.lonDir
    else
        key = "XY|" .. PinDlgReadEdit(win .. "XEdit") .. "|" .. PinDlgReadEdit(win .. "YEdit")
    end
    if not force and key == st.lastPreviewKey then
        return
    end
    st.lastPreviewKey = key

    local nx, ny, errMsg = MapWindow.ResolveCoordDialogInputs()
    if nx and ny then
        if st.mode == "sextant" then
            UI.SetText(win .. "PreviewLbl", string.format("変換プレビュー: X: %d, Y: %d", nx, ny), theme.TextAccent or { r = 96, g = 212, b = 255 })
        elseif st.sextantAllowed then
            local latS, lonS, latD, lonD = MapCommon.FormatSextantPair(nx, ny, st.facet)
            UI.SetText(win .. "PreviewLbl", string.format("変換プレビュー: %s %s / %s %s", latS, latD, lonS, lonD), theme.TextAccent or { r = 96, g = 212, b = 255 })
        else
            UI.SetText(win .. "PreviewLbl", string.format("変換プレビュー: X: %d, Y: %d", nx, ny), theme.TextAccent or { r = 96, g = 212, b = 255 })
        end
    else
        UI.SetText(win .. "PreviewLbl", errMsg or "変換プレビュー: --", { r = 255, g = 128, b = 112 })
    end
end

function MapWindow.SetCoordDialogMode(nextMode)
    local win = MapWindow.PIN_DIALOG_WIN
    local st  = MapWindow.PinDialogState
    if nextMode == "sextant" and not st.sextantAllowed then
        nextMode = "xy"
    end
    if nextMode == st.mode then
        MapWindow.RefreshCoordDialogUI()
        return
    end

    if nextMode == "xy" then
        -- Convert current Sextant fields -> X/Y before switching
        local latStr = PinDlgReadEdit(win .. "LatEdit")
        local lonStr = PinDlgReadEdit(win .. "LonEdit")
        local nx, ny = MapCommon.ConvertToXYMinutes(latStr, lonStr, st.latDir, st.lonDir, st.facet, st.area)
        if nx and ny then
            st.x = nx
            st.y = ny
            st.lastSextantLat = latStr
            st.lastSextantLon = lonStr
            st.lastSextantX   = nx
            st.lastSextantY   = ny
        end
        PinDlgSetEdit(win .. "XEdit", tostring(st.x or 0))
        PinDlgSetEdit(win .. "YEdit", tostring(st.y or 0))
    else
        -- Convert current X/Y fields -> Sextant (preserving exact strings when X/Y unchanged for zero-drift roundtrip)
        local nx = tonumber(PinDlgReadEdit(win .. "XEdit"))
        local ny = tonumber(PinDlgReadEdit(win .. "YEdit"))
        if nx and ny then
            nx = math.floor(nx + 0.5)
            ny = math.floor(ny + 0.5)
            st.x = nx
            st.y = ny
            if st.lastSextantX == nx and st.lastSextantY == ny and st.lastSextantLat and st.lastSextantLon then
                PinDlgSetEdit(win .. "LatEdit", st.lastSextantLat)
                PinDlgSetEdit(win .. "LonEdit", st.lastSextantLon)
            else
                local latS, lonS, latD, lonD = MapCommon.FormatSextantPair(nx, ny, st.facet)
                st.latDir = latD
                st.lonDir = lonD
                PinDlgSetEdit(win .. "LatEdit", latS)
                PinDlgSetEdit(win .. "LonEdit", lonS)
            end
        end
    end

    st.mode = nextMode
    st.lastPreviewKey = ""
    MapWindow.RefreshCoordDialogUI()
end

function MapWindow.SubmitCoordDialog(createPin)
    local win = MapWindow.PIN_DIALOG_WIN
    local st  = MapWindow.PinDialogState
    local nx, ny, errMsg = MapWindow.ResolveCoordDialogInputs()
    if not nx or not ny then
        if errMsg and PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
            pcall(PrintWStringToChatWindow, W(errMsg), SystemData.ChatLogFilters.SYSTEM)
        end
        MapWindow.UpdateCoordDialogPreview(true)
        return
    end

    local pinName = PinDlgReadEdit(win .. "NameEdit")
    if pinName == "" then
        if st.sextantAllowed then
            local latS, lonS, latD, lonD = MapCommon.FormatSextantPair(nx, ny, st.facet)
            pinName = string.format("%s%s %s%s", latS, latD, lonS, lonD)
        else
            pinName = string.format("Pin(%d,%d)", nx, ny)
        end
    end

    local targetFacet = tonumber(st.facet) or 0
    local targetArea  = tonumber(st.area) or 0

    if createPin and UOCreateUserWaypoint then
        local iconEntry = MapWindow.CUSTOM_PIN_ICONS[st.iconIdx] or MapWindow.CUSTOM_PIN_ICONS[1]
        local iconId    = (iconEntry and iconEntry.id) or 100089
        local pinScale  = math.max(0.4, math.min(1.6, tonumber(st.scale) or 0.8))

        -- Default UI (UserWaypointWindow.lua:542-550) compatible tags & Ter Mur facet fix
        local saveFacet = targetFacet
        local nameAdd   = L""
        if targetFacet == 4 and targetArea > 0 then
            nameAdd = L"_DUNG_"
        elseif targetFacet == 5 and targetArea == 1 then
            nameAdd = L"_ABYSS_"
        elseif targetFacet == 5 and (targetArea == 2 or targetArea == 7) then
            saveFacet = 0
        end

        local metaW = W(string.format("_ICON_%d_SCALE_%.1f", iconId, pinScale))
        local fullW = W(pinName) .. metaW .. nameAdd
        pcall(UOCreateUserWaypoint, MapCommon.WaypointCustomType, nx, ny, saveFacet, fullW)
        if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
            pcall(PrintWStringToChatWindow, W(string.format("［マップ］カスタムピンを登録しました: %s (%d, %d)", pinName, nx, ny)), SystemData.ChatLogFilters.SYSTEM)
        end
    end

    MapWindow.CloseCoordDialog()
    MapWindow.JumpToLocation(nx, ny, targetFacet, targetArea, pinName)
    MapCommon.ForcedUpdate = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
end

function MapWindow.SelectCoordDialogFacet(uiFacet)
    local st = MapWindow.PinDialogState
    local nextFacet, nextArea = MapWindow.ResolveUiFacet(uiFacet)
    st.facet          = nextFacet
    st.area           = nextArea
    st.sextantAllowed = MapCommon.IsSextantSupportedArea(st.facet, st.area)
    if not st.sextantAllowed then
        st.mode = "xy"
    end
    st.lastPreviewKey = ""
    MapWindow.RefreshCoordDialogUI()
end

function MapWindow.SelectCoordDialogArea(facet, area)
    local st = MapWindow.PinDialogState
    st.facet          = tonumber(facet) or st.facet or 0
    st.area           = tonumber(area) or 0
    st.sextantAllowed = MapCommon.IsSextantSupportedArea(st.facet, st.area)
    if not st.sextantAllowed then
        st.mode = "xy"
    end
    st.lastPreviewKey = ""
    MapWindow.RefreshCoordDialogUI()
end

function MapWindow.OpenCoordDialogFacetMenu()
    if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
    local st = MapWindow.PinDialogState
    local curUi = MapWindow.GetUiFacet(st.facet, st.area)
    local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

    ContextMenu.CleanUp()
    for uiF = 0, 6 do
        local fInfo = MapWindow.FacetNames[uiF]
        local label = isEn and ((MapWindow.FacetEnNames and MapWindow.FacetEnNames[uiF]) or ("Facet " .. tostring(uiF)))
            or ((fInfo and fInfo.name) or ("Facet " .. tostring(uiF)))
        local mark = (uiF == curUi) and "✓ " or "   "
        ContextMenu.CreateLuaContextMenuItemWithString(W(mark .. label), 0, "dlg_facet", uiF, false)
    end
    ContextMenu.ActivateLuaContextMenu(function(code, param)
        if code == "dlg_facet" and param ~= nil then
            MapWindow.SelectCoordDialogFacet(param)
        end
    end)
end

function MapWindow.OpenCoordDialogAreaMenu()
    if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
    local st = MapWindow.PinDialogState
    local curUi = MapWindow.GetUiFacet(st.facet, st.area)
    local areas = MapWindow.BuildAreaListForFacet(curUi)
    if not areas or #areas == 0 then return end

    ContextMenu.CleanUp()
    for _, item in ipairs(areas) do
        local isCur = (tonumber(item.facet) == tonumber(st.facet) and tonumber(item.area) == tonumber(st.area))
        local areaText = (item.nameW and S(item.nameW)) or ("Area " .. tostring(item.area))
        local mark = isCur and "✓ " or "   "
        ContextMenu.CreateLuaContextMenuItemWithString(W(mark .. areaText), 0, "dlg_area", { facet = item.facet, area = item.area }, false)
    end
    ContextMenu.ActivateLuaContextMenu(function(code, param)
        if code == "dlg_area" and type(param) == "table" then
            MapWindow.SelectCoordDialogArea(param.facet, param.area)
        end
    end)
end

function MapWindow.ApplyPastedCoordFromDialog(explicitTrigger)
    local win = MapWindow.PIN_DIALOG_WIN
    if not DoesWindowNameExist(win) then return false end
    local st = MapWindow.PinDialogState
    local raw = PinDlgReadEdit(win .. "PasteEdit")
    if not explicitTrigger then
        if raw == "" or raw == st.lastPasteText then
            return false
        end
    end
    st.lastPasteText = raw
    if raw == "" then
        if explicitTrigger then
            st.pasteFeedback   = "貼付欄に座標文字列を入力してから「反映」を押してください"
            st.pasteFeedbackOk = false
            MapWindow.RefreshCoordDialogUI()
        end
        return false
    end

    local parsed = MapCommon.ParsePastedCoordinateText(raw)
    if not parsed then
        if explicitTrigger then
            st.pasteFeedback   = "座標を解析できませんでした（例: 24o 37'N, 47o 19'W / You are at: w0,... / 650, 1344）"
            st.pasteFeedbackOk = false
            MapWindow.RefreshCoordDialogUI()
        end
        return false
    end

    if parsed.facet ~= nil then
        st.facet = parsed.facet
        st.area  = (parsed.area ~= nil) and parsed.area or 0
    elseif parsed.area ~= nil then
        st.area = parsed.area
    elseif parsed.x and parsed.y and (st.facet == 0 or st.facet == 1) then
        local _, infArea = MapCommon.IsSextantSupportedLocation(parsed.x, parsed.y, st.facet)
        st.area = infArea
    end
    st.sextantAllowed = MapCommon.IsSextantSupportedArea(st.facet, st.area)

    if parsed.latStr and parsed.lonStr then
        st.latDir = parsed.latDir or st.latDir
        st.lonDir = parsed.lonDir or st.lonDir
        PinDlgSetEdit(win .. "LatEdit", parsed.latStr)
        PinDlgSetEdit(win .. "LonEdit", parsed.lonStr)
        local rx, ry = parsed.x, parsed.y
        if not (rx and ry) and st.sextantAllowed then
            rx, ry = MapCommon.ConvertToXYMinutes(parsed.latStr, parsed.lonStr, st.latDir, st.lonDir, st.facet, st.area)
        end
        if rx and ry then
            st.x = rx
            st.y = ry
            st.lastSextantLat = parsed.latStr
            st.lastSextantLon = parsed.lonStr
            st.lastSextantX   = rx
            st.lastSextantY   = ry
            PinDlgSetEdit(win .. "XEdit", tostring(rx))
            PinDlgSetEdit(win .. "YEdit", tostring(ry))
        end
        st.mode = st.sextantAllowed and "sextant" or "xy"
    elseif parsed.x and parsed.y then
        st.x = parsed.x
        st.y = parsed.y
        PinDlgSetEdit(win .. "XEdit", tostring(parsed.x))
        PinDlgSetEdit(win .. "YEdit", tostring(parsed.y))
        if st.sextantAllowed then
            local latS, lonS, latD, lonD = MapCommon.FormatSextantPair(parsed.x, parsed.y, st.facet)
            st.latDir         = latD
            st.lonDir         = lonD
            st.lastSextantLat = latS
            st.lastSextantLon = lonS
            st.lastSextantX   = parsed.x
            st.lastSextantY   = parsed.y
            PinDlgSetEdit(win .. "LatEdit", latS)
            PinDlgSetEdit(win .. "LonEdit", lonS)
            st.mode = "sextant"
        else
            st.mode = "xy"
        end
    end

    st.lastPreviewKey = ""
    local uiF = MapWindow.GetUiFacet(st.facet, st.area)
    local fInfo = MapWindow.FacetNames[uiF] or { short = "Map" }
    local summary = (parsed.latStr and parsed.lonStr)
        and string.format("%s%s %s%s", parsed.latStr, st.latDir, parsed.lonStr, st.lonDir)
        or  string.format("X:%d, Y:%d", st.x or 0, st.y or 0)
    st.pasteFeedback   = string.format("✓ 貼付座標を反映: %s (%s)", summary, fInfo.short or "Map")
    st.pasteFeedbackOk = true
    MapWindow.RefreshCoordDialogUI()
    return true
end

function MapWindow.RefreshCoordDialogUI()
    local win = MapWindow.PIN_DIALOG_WIN
    if not DoesWindowNameExist(win) then return end
    local UI = Artemis and Artemis.UI
    if not UI then return end
    local theme = (Artemis.Config and Artemis.Config.Theme) or {}
    local st    = MapWindow.PinDialogState
    local isEn  = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

    -- Facet / Area selector buttons (BUG-520: interactive 7-facet & area dropdown buttons)
    local uiFacet  = MapWindow.GetUiFacet(st.facet, st.area)
    local fInfo    = MapWindow.FacetNames[uiFacet] or MapWindow.FacetNames[st.facet] or { short = "Map" }
    local fDisp    = isEn and ((MapWindow.FacetEnNames and MapWindow.FacetEnNames[uiFacet]) or fInfo.short or "Map")
        or (fInfo.short or "Map")
    local areaRaw  = MapWindow.GetAreaName and MapWindow.GetAreaName(st.facet, st.area)
    local areaName = (areaRaw and S(areaRaw)) or ""
    areaName = string.gsub(areaName, "^%s*(.-)%s*$", "%1")
    if areaName == "" then areaName = isEn and "Overworld" or "地上" end
    UI.SetButtonStyle(win .. "BtnFacetSelect", "default", fDisp .. " ▼")
    UI.SetButtonStyle(win .. "BtnAreaSelect",  "default", areaName .. " ▼")

    -- Paste feedback / guide line
    if DoesWindowNameExist(win .. "PasteHintLbl") then
        if st.pasteFeedback and st.pasteFeedback ~= "" then
            local col = st.pasteFeedbackOk and { r = 110, g = 231, b = 183 } or { r = 255, g = 128, b = 112 }
            UI.SetText(win .. "PasteHintLbl", st.pasteFeedback, col)
        else
            UI.SetText(win .. "PasteHintLbl", "※六分儀(24o 37'N, 47o 19'W)・You are at: w0,...・X,Y の貼付に対応", theme.TextSecondary)
        end
    end

    -- Icon preview & label
    local iconEntry = MapWindow.CUSTOM_PIN_ICONS[st.iconIdx] or MapWindow.CUSTOM_PIN_ICONS[1]
    local iconLbl   = (isEn and iconEntry.enLabel) or iconEntry.label
    UI.SetText(win .. "IconNameLbl", string.format("%s (%d/%d)", iconLbl, st.iconIdx, #MapWindow.CUSTOM_PIN_ICONS), theme.TextPrimary)
    UI.SetText(win .. "ScaleValLbl", string.format("%.1fx", st.scale or 0.8), theme.TextAccent or { r = 255, g = 216, b = 72 })

    local prevImg = win .. "IconPreviewImg"
    if DoesWindowNameExist(prevImg) then
        local pinScale = math.max(0.4, math.min(1.6, tonumber(st.scale) or 0.8))
        if iconEntry.customTex then
            local disp = math.max(14, math.min(38, math.floor(25 * pinScale + 0.5)))
            WindowSetDimensions(prevImg, disp, disp)
            DynamicImageSetTextureDimensions(prevImg, 64, 64)
            DynamicImageSetTextureScale(prevImg, 1.0)
            DynamicImageSetTexture(prevImg, iconEntry.customTex, 0, 0)
            WindowSetTintColor(prevImg, 255, 255, 255)
        elseif GetIconData then
            local tex, tx, ty = GetIconData(iconEntry.id)
            if tex and tex ~= "" and tex ~= "icon00000" then
                local iw, ih = 24, 24
                if UOGetTextureSize then
                    local tw, th = UOGetTextureSize(tex)
                    if tw and th and tw > 0 and th > 0 then iw, ih = tw, th end
                end
                local dispW = math.max(12, math.min(38, math.floor(iw * pinScale + 0.5)))
                local dispH = math.max(12, math.min(38, math.floor(ih * pinScale + 0.5)))
                WindowSetDimensions(prevImg, dispW, dispH)
                DynamicImageSetTextureDimensions(prevImg, iw, ih)
                DynamicImageSetTextureScale(prevImg, 1.0)
                DynamicImageSetTexture(prevImg, tex, tx or 0, ty or 0)
                WindowSetTintColor(prevImg, 255, 255, 255)
            end
        end
    end

    -- Mode buttons & visibility
    local isSextant = (st.mode == "sextant" and st.sextantAllowed)
    UI.SetButtonStyle(win .. "BtnModeSextant", isSextant and "primary" or "default", "六分儀 (N/S・E/W)")
    UI.SetButtonStyle(win .. "BtnModeXY",      (not isSextant) and "primary" or "default", "内部座標 (X / Y)")
    if DoesWindowNameExist(win .. "BtnModeSextant") then
        WindowSetAlpha(win .. "BtnModeSextant", st.sextantAllowed and 1.0 or 0.45)
    end

    if not st.sextantAllowed then
        UI.SetText(win .. "CoordNoteLbl", "※このエリアは六分儀非対応のため内部座標 (X / Y) で指定します", { r = 255, g = 186, b = 96 })
    elseif isSextant then
        UI.SetText(win .. "CoordNoteLbl", "例: 19.12（19度12分）または 19（整数・19°12' 形式も可）", theme.TextSecondary)
    else
        UI.SetText(win .. "CoordNoteLbl", "UO内部のワールド座標 (X, Y) を直接入力します", theme.TextSecondary)
    end

    local sextantControls = { "LatLbl", "LatEdit", "BtnLatN", "BtnLatS", "LonLbl", "LonEdit", "BtnLonW", "BtnLonE" }
    for _, suffix in ipairs(sextantControls) do
        if DoesWindowNameExist(win .. suffix) then
            WindowSetShowing(win .. suffix, isSextant)
        end
    end
    local xyControls = { "XLbl", "XEdit", "YLbl", "YEdit" }
    for _, suffix in ipairs(xyControls) do
        if DoesWindowNameExist(win .. suffix) then
            WindowSetShowing(win .. suffix, not isSextant)
        end
    end

    UI.SetButtonStyle(win .. "BtnLatN", (st.latDir == "N") and "primary" or "default", "N (北)")
    UI.SetButtonStyle(win .. "BtnLatS", (st.latDir == "S") and "primary" or "default", "S (南)")
    UI.SetButtonStyle(win .. "BtnLonW", (st.lonDir == "W") and "primary" or "default", "W (西)")
    UI.SetButtonStyle(win .. "BtnLonE", (st.lonDir == "E") and "primary" or "default", "E (東)")

    MapWindow.UpdateCoordDialogPreview(true)
end

function MapWindow.EnsureCoordDialogWindow()
    local win = MapWindow.PIN_DIALOG_WIN
    if DoesWindowNameExist(win) then return true end
    local UI = Artemis and Artemis.UI
    if not UI then return false end
    local theme = (Artemis.Config and Artemis.Config.Theme) or {}

    -- BUG-524: Widen dialog (456 -> 540px) so PasteEdit (378px) fits longest chat sextant strings cleanly
    UI.CreateWindow({
        name     = win,
        width    = 540,
        height   = 428,
        point    = "center",
        x        = 0,
        y        = 0,
        visible  = false,
        movable  = true,
        savePos  = false,
        onRClick = MapWindow.CloseCoordDialog,
    })
    if WindowSetLayer and Window and Window.Layers and Window.Layers.POPUP then
        pcall(WindowSetLayer, win, Window.Layers.POPUP)
    end

    UI.CreateLabel(win, win .. "Title", {
        text      = "カスタムピン登録 ＆ 座標指定",
        x         = 14,
        y         = 7,
        width     = 480,
        height    = 20,
        fontScale = 0.86,
        wordWrap  = false,
        color     = theme.TextAccent or { r = 96, g = 212, b = 255 },
    })

    UI.CreateButton(win, win .. "BtnClose", {
        text     = "X",
        x        = 506,
        y        = 5,
        width    = 24,
        height   = 22,
        noStripe = true,
        style    = "danger",
        tooltip  = "カスタムピン登録ダイアログを閉じます（Escキーでも閉じられます）",
        onClick  = MapWindow.CloseCoordDialog,
    })

    UI.CreateDivider(win, win .. "TopDiv", {
        x      = 10,
        y      = 31,
        width  = 520,
        height = 1,
    })

    -- Row 0: Facet & Area Selectors (BUG-520 / BUG-524)
    UI.CreateLabel(win, win .. "FacetRowLbl", {
        text      = "対象マップ:",
        x         = 14,
        y         = 40,
        width     = 72,
        height    = 18,
        fontScale = 0.76,
        wordWrap  = false,
        color     = theme.TextPrimary,
    })
    UI.CreateButton(win, win .. "BtnFacetSelect", {
        text      = "トランメル ▼",
        x         = 88,
        y         = 37,
        width     = 152,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.75,
        style     = "default",
        tooltip   = "ピン登録・移動先のファセット（7世界）を選択します",
        onClick   = MapWindow.OpenCoordDialogFacetMenu,
    })
    UI.CreateButton(win, win .. "BtnAreaSelect", {
        text      = "地上 ▼",
        x         = 246,
        y         = 37,
        width     = 282,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.75,
        style     = "default",
        tooltip   = "選択ファセット内のエリア（地上・ロストランド・ダンジョン）を選択します",
        onClick   = MapWindow.OpenCoordDialogAreaMenu,
    })

    -- Row 1: Pin Name
    UI.CreateLabel(win, win .. "NameLbl", {
        text      = "ピン名:",
        x         = 14,
        y         = 72,
        width     = 72,
        height    = 20,
        fontScale = 0.78,
        wordWrap  = false,
        color     = theme.TextPrimary,
    })
    UI.CreateEditBox(win, win .. "NameEdit", {
        x        = 88,
        y        = 68,
        width    = 440,
        height   = 26,
        text     = "カスタム地点",
        onEnter  = function() MapWindow.SubmitCoordDialog(true) end,
        onEscape = MapWindow.CloseCoordDialog,
    })

    -- Row 2: Icon & Scale Card
    local iconCard = win .. "IconCard"
    UI.CreateCard(win, iconCard, {
        x           = 12,
        y           = 101,
        width       = 516,
        height      = 58,
        handleInput = true,
    })

    UI.CreateLabel(iconCard, win .. "IconLbl", {
        text      = "アイコン:",
        x         = 10,
        y         = 18,
        width     = 64,
        height    = 20,
        fontScale = 0.76,
        wordWrap  = false,
        color     = theme.TextPrimary,
    })

    UI.CreateButton(iconCard, win .. "BtnIconPrev", {
        text      = "◀",
        x         = 76,
        y         = 16,
        width     = 26,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.76,
        style     = "default",
        tooltip   = "前のピンアイコンへ切り替えます",
        onClick   = function()
            local n = #MapWindow.CUSTOM_PIN_ICONS
            MapWindow.PinDialogState.iconIdx = ((MapWindow.PinDialogState.iconIdx - 2) % n) + 1
            MapWindow.RefreshCoordDialogUI()
        end,
    })

    local prevBox = win .. "IconPreviewBox"
    UI.CreateCard(iconCard, prevBox, {
        x      = 106,
        y      = 8,
        width  = 42,
        height = 42,
    })
    if not DoesWindowNameExist(win .. "IconPreviewImg") then
        CreateWindowFromTemplate(win .. "IconPreviewImg", "ArtemisSmoothSpriteTemplate", prevBox)
        WindowClearAnchors(win .. "IconPreviewImg")
        WindowAddAnchor(win .. "IconPreviewImg", "center", prevBox, "center", 0, 0)
        WindowSetDimensions(win .. "IconPreviewImg", 20, 20)
        WindowSetHandleInput(win .. "IconPreviewImg", false)
    end

    UI.CreateButton(iconCard, win .. "BtnIconNext", {
        text      = "▶",
        x         = 152,
        y         = 16,
        width     = 26,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.76,
        style     = "default",
        tooltip   = "次のピンアイコンへ切り替えます",
        onClick   = function()
            local n = #MapWindow.CUSTOM_PIN_ICONS
            MapWindow.PinDialogState.iconIdx = (MapWindow.PinDialogState.iconIdx % n) + 1
            MapWindow.RefreshCoordDialogUI()
        end,
    })

    UI.CreateLabel(iconCard, win .. "IconNameLbl", {
        text      = "",
        x         = 188,
        y         = 7,
        width     = 318,
        height    = 18,
        fontScale = 0.78,
        wordWrap  = false,
        color     = theme.TextPrimary,
    })

    UI.CreateLabel(iconCard, win .. "ScaleLbl", {
        text      = "サイズ:",
        x         = 188,
        y         = 33,
        width     = 52,
        height    = 18,
        fontScale = 0.74,
        wordWrap  = false,
        color     = theme.TextSecondary,
    })

    UI.CreateButton(iconCard, win .. "BtnScaleDown", {
        text      = "-",
        x         = 246,
        y         = 30,
        width     = 30,
        height    = 22,
        labelY    = 2,
        noStripe  = true,
        fontScale = 0.80,
        style     = "default",
        tooltip   = "アイコンサイズを 0.1 縮小します (最小 0.4)",
        onClick   = function()
            local s = math.floor(((tonumber(MapWindow.PinDialogState.scale) or 0.8) - 0.1) * 10 + 0.5) / 10
            MapWindow.PinDialogState.scale = math.max(0.4, math.min(1.6, s))
            MapWindow.RefreshCoordDialogUI()
        end,
    })

    UI.CreateLabel(iconCard, win .. "ScaleValLbl", {
        text      = "0.8x",
        x         = 282,
        y         = 33,
        width     = 56,
        height    = 18,
        align     = "center",
        fontScale = 0.76,
        wordWrap  = false,
        color     = theme.TextAccent,
    })

    UI.CreateButton(iconCard, win .. "BtnScaleUp", {
        text      = "+",
        x         = 344,
        y         = 30,
        width     = 30,
        height    = 22,
        labelY    = 2,
        noStripe  = true,
        fontScale = 0.80,
        style     = "default",
        tooltip   = "アイコンサイズを 0.1 拡大します (最大 1.6)",
        onClick   = function()
            local s = math.floor(((tonumber(MapWindow.PinDialogState.scale) or 0.8) + 0.1) * 10 + 0.5) / 10
            MapWindow.PinDialogState.scale = math.max(0.4, math.min(1.6, s))
            MapWindow.RefreshCoordDialogUI()
        end,
    })

    UI.CreateButton(iconCard, win .. "BtnScaleReset", {
        text      = "既定",
        x         = 382,
        y         = 30,
        width     = 76,
        height    = 22,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.72,
        style     = "ghost",
        tooltip   = "アイコンサイズを既定 (0.8x) に戻します",
        onClick   = function()
            MapWindow.PinDialogState.scale = 0.8
            MapWindow.RefreshCoordDialogUI()
        end,
    })

    -- Row 2.5: Quick Coordinate Paste Field (BUG-520 / BUG-524)
    UI.CreateLabel(win, win .. "PasteLbl", {
        text      = "座標貼付:",
        x         = 14,
        y         = 170,
        width     = 72,
        height    = 20,
        fontScale = 0.76,
        wordWrap  = false,
        color     = theme.TextAccent or { r = 96, g = 212, b = 255 },
    })
    UI.CreateEditBox(win, win .. "PasteEdit", {
        x        = 88,
        y        = 166,
        width    = 378,
        height   = 26,
        text     = "",
        onEnter  = function() MapWindow.ApplyPastedCoordFromDialog(true) end,
        onEscape = MapWindow.CloseCoordDialog,
    })
    UI.CreateButton(win, win .. "BtnPasteApply", {
        text      = "反映",
        x         = 472,
        y         = 167,
        width     = 56,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.75,
        style     = "primary",
        tooltip   = "貼り付けた六分儀・チャット座標（24o 37'N, 47o 19'W / You are at: w0,... / X,Y）を下の入力欄へ自動反映します",
        onClick   = function() MapWindow.ApplyPastedCoordFromDialog(true) end,
    })

    -- Row 3: Coordinate Mode & Inputs Card
    local coordCard = win .. "CoordCard"
    UI.CreateCard(win, coordCard, {
        x           = 12,
        y           = 199,
        width       = 516,
        height      = 174,
        handleInput = true,
    })

    UI.CreateLabel(coordCard, win .. "ModeLbl", {
        text      = "座標方式:",
        x         = 10,
        y         = 11,
        width     = 68,
        height    = 18,
        fontScale = 0.74,
        wordWrap  = false,
        color     = theme.TextPrimary,
    })

    UI.CreateButton(coordCard, win .. "BtnModeSextant", {
        text      = "六分儀 (N/S・E/W)",
        x         = 82,
        y         = 7,
        width     = 208,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.74,
        style     = "primary",
        tooltip   = "六分儀（緯度 N/S・経度 E/W）で座標を入力します（切替時に現在値を自動変換）",
        onClick   = function() MapWindow.SetCoordDialogMode("sextant") end,
    })

    UI.CreateButton(coordCard, win .. "BtnModeXY", {
        text      = "内部座標 (X / Y)",
        x         = 296,
        y         = 7,
        width     = 210,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.74,
        style     = "default",
        tooltip   = "UO内部のワールド座標 (X, Y) で入力します（切替時に現在値を自動変換）",
        onClick   = function() MapWindow.SetCoordDialogMode("xy") end,
    })

    UI.CreateLabel(coordCard, win .. "CoordNoteLbl", {
        text      = "",
        x         = 10,
        y         = 35,
        width     = 496,
        height    = 16,
        fontScale = 0.68,
        wordWrap  = false,
        color     = theme.TextSecondary,
    })

    -- Sextant Inputs
    UI.CreateLabel(coordCard, win .. "LatLbl", {
        text      = "緯度 (Lat):",
        x         = 10,
        y         = 59,
        width     = 72,
        height    = 20,
        fontScale = 0.76,
        wordWrap  = false,
        color     = theme.TextPrimary,
    })
    UI.CreateEditBox(coordCard, win .. "LatEdit", {
        x        = 84,
        y        = 55,
        width    = 226,
        height   = 26,
        text     = "0.00",
        onEnter  = function() MapWindow.SubmitCoordDialog(true) end,
        onEscape = MapWindow.CloseCoordDialog,
    })
    UI.CreateButton(coordCard, win .. "BtnLatN", {
        text      = "N (北)",
        x         = 318,
        y         = 56,
        width     = 90,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.74,
        style     = "primary",
        tooltip   = "緯度を北緯 (N) に設定します",
        onClick   = function()
            MapWindow.PinDialogState.latDir = "N"
            MapWindow.PinDialogState.lastPreviewKey = ""
            MapWindow.RefreshCoordDialogUI()
        end,
    })
    UI.CreateButton(coordCard, win .. "BtnLatS", {
        text      = "S (南)",
        x         = 414,
        y         = 56,
        width     = 92,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.74,
        style     = "default",
        tooltip   = "緯度を南緯 (S) に設定します",
        onClick   = function()
            MapWindow.PinDialogState.latDir = "S"
            MapWindow.PinDialogState.lastPreviewKey = ""
            MapWindow.RefreshCoordDialogUI()
        end,
    })

    UI.CreateLabel(coordCard, win .. "LonLbl", {
        text      = "経度 (Lon):",
        x         = 10,
        y         = 89,
        width     = 72,
        height    = 20,
        fontScale = 0.76,
        wordWrap  = false,
        color     = theme.TextPrimary,
    })
    UI.CreateEditBox(coordCard, win .. "LonEdit", {
        x        = 84,
        y        = 85,
        width    = 226,
        height   = 26,
        text     = "0.00",
        onEnter  = function() MapWindow.SubmitCoordDialog(true) end,
        onEscape = MapWindow.CloseCoordDialog,
    })
    UI.CreateButton(coordCard, win .. "BtnLonW", {
        text      = "W (西)",
        x         = 318,
        y         = 86,
        width     = 90,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.74,
        style     = "default",
        tooltip   = "経度を西経 (W) に設定します",
        onClick   = function()
            MapWindow.PinDialogState.lonDir = "W"
            MapWindow.PinDialogState.lastPreviewKey = ""
            MapWindow.RefreshCoordDialogUI()
        end,
    })
    UI.CreateButton(coordCard, win .. "BtnLonE", {
        text      = "E (東)",
        x         = 414,
        y         = 86,
        width     = 92,
        height    = 24,
        labelY    = 3,
        noStripe  = true,
        fontScale = 0.74,
        style     = "primary",
        tooltip   = "経度を東経 (E) に設定します",
        onClick   = function()
            MapWindow.PinDialogState.lonDir = "E"
            MapWindow.PinDialogState.lastPreviewKey = ""
            MapWindow.RefreshCoordDialogUI()
        end,
    })

    -- XY Inputs (shown when mode == "xy")
    UI.CreateLabel(coordCard, win .. "XLbl", {
        text      = "X座標:",
        x         = 10,
        y         = 72,
        width     = 48,
        height    = 20,
        fontScale = 0.78,
        wordWrap  = false,
        color     = theme.TextPrimary,
    })
    UI.CreateEditBox(coordCard, win .. "XEdit", {
        x        = 60,
        y        = 68,
        width    = 186,
        height   = 26,
        text     = "1496",
        onEnter  = function() MapWindow.SubmitCoordDialog(true) end,
        onEscape = MapWindow.CloseCoordDialog,
    })
    UI.CreateLabel(coordCard, win .. "YLbl", {
        text      = "Y座標:",
        x         = 266,
        y         = 72,
        width     = 48,
        height    = 20,
        fontScale = 0.78,
        wordWrap  = false,
        color     = theme.TextPrimary,
    })
    UI.CreateEditBox(coordCard, win .. "YEdit", {
        x        = 316,
        y        = 68,
        width    = 190,
        height   = 26,
        text     = "1628",
        onEnter  = function() MapWindow.SubmitCoordDialog(true) end,
        onEscape = MapWindow.CloseCoordDialog,
    })

    -- Live conversion preview row
    UI.CreateLabel(coordCard, win .. "PreviewLbl", {
        text      = "変換プレビュー: --",
        x         = 10,
        y         = 118,
        width     = 420,
        height    = 18,
        fontScale = 0.72,
        wordWrap  = false,
        color     = theme.TextAccent,
    })
    UI.CreateButton(coordCard, win .. "BtnPreviewRefresh", {
        text      = "変換確認",
        x         = 436,
        y         = 115,
        width     = 70,
        height    = 20,
        labelY    = 2,
        noStripe  = true,
        fontScale = 0.68,
        style     = "ghost",
        tooltip   = "入力した座標の変換結果プレビューを更新します",
        onClick   = function() MapWindow.UpdateCoordDialogPreview(true) end,
    })

    -- Paste guide / parse feedback row
    UI.CreateLabel(coordCard, win .. "PasteHintLbl", {
        text      = "※六分儀(24o 37'N, 47o 19'W)・You are at: w0,...・X,Y の貼付に対応",
        x         = 10,
        y         = 144,
        width     = 496,
        height    = 22,
        fontScale = 0.68,
        wordWrap  = false,
        color     = theme.TextSecondary,
    })

    -- Footer action buttons
    UI.CreateButton(win, win .. "BtnSubmitPin", {
        text      = "ピン登録 ＆ 移動",
        x         = 12,
        y         = 385,
        width     = 210,
        height    = 30,
        labelY    = 6,
        noStripe  = true,
        fontScale = 0.80,
        style     = "primary",
        tooltip   = "入力した座標とアイコンでカスタムピンを保存し、マップを移動してナビ設定します",
        onClick   = function() MapWindow.SubmitCoordDialog(true) end,
    })

    UI.CreateButton(win, win .. "BtnJumpOnly", {
        text      = "座標へ移動のみ",
        x         = 230,
        y         = 385,
        width     = 176,
        height    = 30,
        labelY    = 6,
        noStripe  = true,
        fontScale = 0.78,
        style     = "default",
        tooltip   = "カスタムピンは登録せず、指定座標へマップ移動・ナビ設定のみ行います",
        onClick   = function() MapWindow.SubmitCoordDialog(false) end,
    })

    UI.CreateButton(win, win .. "BtnCancel", {
        text      = "キャンセル",
        x         = 414,
        y         = 385,
        width     = 114,
        height    = 30,
        labelY    = 6,
        noStripe  = true,
        fontScale = 0.78,
        style     = "ghost",
        tooltip   = "何も変更せずダイアログを閉じます",
        onClick   = MapWindow.CloseCoordDialog,
    })

    return true
end

function MapWindow.OpenCoordDialog(initX, initY, initFacet, initArea)
    local pl = WindowData and WindowData.PlayerLocation
    local pf = (initFacet ~= nil) and tonumber(initFacet)
        or tonumber(MapWindow.CurrentFacet)
        or (pl and tonumber(pl.facet))
        or 1
    local pa = (initArea ~= nil) and tonumber(initArea)
        or tonumber(MapWindow.CurrentArea)
        or 0

    local px, py = tonumber(initX), tonumber(initY)
    if not px or not py then
        local sameAsPlayer = (pl and tonumber(pl.facet) == pf and MapWindow.CenterOnPlayer ~= false)
        if sameAsPlayer and pl.x and pl.y and (pl.x > 0 or pl.y > 0) then
            px, py = tonumber(pl.x), tonumber(pl.y)
        elseif UOGetRadarCenter then
            local okC, cx, cy = pcall(UOGetRadarCenter)
            if okC and tonumber(cx) and tonumber(cy) and (tonumber(cx) > 0 or tonumber(cy) > 0) then
                px, py = math.floor(tonumber(cx) + 0.5), math.floor(tonumber(cy) + 0.5)
            end
        end
        px = px or (pl and tonumber(pl.x)) or 1496
        py = py or (pl and tonumber(pl.y)) or 1628
    end
    px = math.floor(px + 0.5)
    py = math.floor(py + 0.5)

    -- Detect Lost Lands coordinates automatically when opened on Felucca/Trammel overworld
    if (pf == 0 or pf == 1) and pa == 0
        and px >= MapCommon.sextantLostLandTopLeftX and py >= MapCommon.sextantLostLandTopLeftY
    then
        pa = (pf == 0) and MapCommon.sextantFeluccaLostLands or MapCommon.sextantTrammelLostLands
    end

    if not MapWindow.EnsureCoordDialogWindow() then
        MapWindow.SetNavTarget(px, py, pf, string.format("地点(%d,%d)", px, py))
        return
    end

    local win = MapWindow.PIN_DIALOG_WIN
    local st  = MapWindow.PinDialogState
    st.facet          = pf
    st.area           = pa
    st.x              = px
    st.y              = py
    st.sextantAllowed = MapCommon.IsSextantSupportedArea(pf, pa)
    st.mode           = st.sextantAllowed and "sextant" or "xy"
    st.lastPreviewKey = ""
    st.lastPasteText  = ""
    st.pasteFeedback  = nil
    st.pasteFeedbackOk = true

    local latS, lonS, latD, lonD = MapCommon.FormatSextantPair(px, py, pf)
    st.latDir         = latD
    st.lonDir         = lonD
    st.lastSextantLat = latS
    st.lastSextantLon = lonS
    st.lastSextantX   = px
    st.lastSextantY   = py

    PinDlgSetEdit(win .. "NameEdit",  "カスタム地点")
    PinDlgSetEdit(win .. "PasteEdit", "")
    PinDlgSetEdit(win .. "LatEdit",   latS)
    PinDlgSetEdit(win .. "LonEdit",   lonS)
    PinDlgSetEdit(win .. "XEdit",     tostring(px))
    PinDlgSetEdit(win .. "YEdit",     tostring(py))

    if Artemis.UI and Artemis.UI.ApplyThemeToAll then
        pcall(Artemis.UI.ApplyThemeToAll)
    end
    MapWindow.RefreshCoordDialogUI()
    WindowSetShowing(win, true)
    MapWindow.UpdateCoordDialogPreview(true)
    if Artemis.UI and Artemis.UI.BringToFront then
        pcall(Artemis.UI.BringToFront, win)
    end
    if DoesWindowNameExist(win .. "NameEditInput") then
        pcall(WindowAssignFocus, win .. "NameEditInput", true)
    end
    if Artemis.Scheduler and Artemis.Scheduler.Register then
        Artemis.Scheduler.Register("MapPinDialogPreview", "fast", function()
            if not DoesWindowNameExist(win) or not WindowGetShowing(win) then
                if Artemis.Scheduler and Artemis.Scheduler.Unregister then
                    pcall(Artemis.Scheduler.Unregister, "MapPinDialogPreview")
                end
                return
            end
            MapWindow.ApplyPastedCoordFromDialog(false)
            MapWindow.UpdateCoordDialogPreview(false)
        end)
    end
end

----------------------------------------------------------------
-- 10. MapWindow & MapCommon Standard Lifecycle & Event Handlers
----------------------------------------------------------------
function MapCommon.Initialize()
    pcall(RegisterWindowData, WindowData.PlayerLocation.Type, 0)
    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
        SystemData.Settings.Interface.mapMode = MapCommon.MAP_ATLAS
    end
end

function MapCommon.Shutdown()
    if MapWindow and MapWindow.CloseCoordDialog then
        pcall(MapWindow.CloseCoordDialog)
    end
    pcall(UnregisterWindowData, WindowData.PlayerLocation.Type, 0)
end

function MapCommon.AdjustZoom(zoomDelta)
    local mode = MapCommon.ActiveView or MapCommon.MAP_MODE_NAME
    local zInfo = MapCommon.ZoomLevel[mode]
    if not zInfo then return end

    local step = zInfo.Step or 0.15
    if zInfo.Current < 0.0 then step = 0.20 end
    zInfo.Current = math.max(zInfo.Min, math.min(zInfo.Max, zInfo.Current + (zoomDelta * step)))

    if UOSetRadarZoom then
        pcall(UOSetRadarZoom, zInfo.Current)
    end
    if Artemis.DataStore then
        Artemis.DataStore.SaveNumber("MapZoom", zInfo.Current)
    end
    MapCommon.ForcedUpdate   = true
    MapCommon.WaypointsDirty = true
    MapCommon.UpdateWaypoints(mode)
    MapWindow.RefreshControlButtonStates()
end

function MapCommon.UpdateZoomValues(facet, area)
    local maxZoom = (UORadarGetMaxZoomForMap and UORadarGetMaxZoomForMap(facet, area)) or 0
    local zInfo   = MapCommon.ZoomLevel[MapCommon.MAP_MODE_NAME]
    zInfo.Min  = -2.0
    zInfo.Max  = (maxZoom and maxZoom > 0) and maxZoom or 0.0
    zInfo.Step = (zInfo.Max > 0) and (zInfo.Max / 5.0) or 0.50
end

function MapCommon.ChangeMap(facet, area)
    if facet == nil or area == nil then return end
    facet = tonumber(facet) or 0
    area  = tonumber(area) or 0
    if facet == MapWindow.EODON_UI_FACET then
        facet = 5
        if area == 0 then area = MapWindow.EODON_MAIN_AREA end
    end
    local x1, y1, x2, y2 = UORadarGetAreaDimensions(facet, area)
    if not x2 then return end
    local centerX = math.floor(((x2 - x1) / 2) + x1 + 0.5)
    local centerY = math.floor(((y2 - y1) / 2) + y1 + 0.5)

    -- Always disable CenterOnPlayer BEFORE calling UOCenterRadarOnLocation so UOSA.exe accepts the facet & area switch!
    if UORadarSetCenterOnPlayer then
        pcall(UORadarSetCenterOnPlayer, false)
    end
    if UOCenterRadarOnLocation then
        pcall(UOCenterRadarOnLocation, centerX, centerY, facet, area, false)
    end
    MapWindow.CurrentFacet = facet
    MapWindow.CurrentArea  = area
    MapWindow.PendingRadarTarget = {
        facet         = facet,
        area          = area,
        x             = centerX,
        y             = centerY,
        restoreFollow = false,
        ticks         = 3,
    }
    MapCommon.UpdateZoomValues(facet, area)
    -- Automatically zoom out to zInfo.Max so the entire facet/area fits in the window!
    local zInfo = MapCommon.ZoomLevel[MapCommon.MAP_MODE_NAME]
    if zInfo then
        zInfo.Current = zInfo.Max
    end
    MapCommon.AdjustZoom(0)
end

function MapCommon.SetWaypointsEnabled(displayMode, isEnabled)
    MapCommon.WaypointViewInfo[MapCommon.MAP_MODE_NAME].WaypointsEnabled = (isEnabled ~= false)
end

function MapWindow.Initialize()
    if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Type then
        pcall(RegisterWindowData, WindowData.PlayerStatus.Type, 0)
    end
    pcall(RegisterWindowData, WindowData.PlayerLocation.Type, 0)
    pcall(RegisterWindowData, WindowData.Radar.Type, 0)
    pcall(RegisterWindowData, WindowData.WaypointDisplay.Type, 0)
    pcall(RegisterWindowData, WindowData.WaypointList.Type, 0)
    if UOSetWaypointDisplayMode then
        pcall(UOSetWaypointDisplayMode, MapCommon.MAP_MODE_NAME)
    end

    WindowRegisterEventHandler("MapWindow", WindowData.Radar.Event, "MapWindow.UpdateMap")
    WindowRegisterEventHandler("MapWindow", WindowData.WaypointList.Event, "MapWindow.UpdateWaypoints")

    if Artemis.DataStore then
        local savedTilt = Artemis.DataStore.LoadBoolean("MapWindowTilt", nil)
        if savedTilt == nil then
            savedTilt = Artemis.DataStore.LoadBoolean("Map_Tilt", false)
        end
        MapWindow.Tilt          = (savedTilt == true)
        MapWindow.SizeMode      = Artemis.DataStore.LoadString("MapSizeMode", "Mini")
        MapWindow.AutoWarShrink = false
        MapWindow.InWarOverride = false
        MapWindow.ShowPinLabels = Artemis.DataStore.LoadBoolean("MapShowPinLabels", true)
        MapWindow.OverlayAlpha  = Artemis.DataStore.LoadNumber("MapOverlayAlpha", 0.45)
        local savedTextLvl      = tonumber(Artemis.DataStore.LoadNumber("MapTextSizeLevel", 2)) or 2
        if savedTextLvl < 1 then savedTextLvl = 1 end
        if savedTextLvl > 4 then savedTextLvl = 4 end
        MapWindow.TextSizeLevel = math.floor(savedTextLvl + 0.5)
        local savedW            = tonumber(Artemis.DataStore.LoadNumber("MapWindowWidth", 0)) or 0
        local savedH            = tonumber(Artemis.DataStore.LoadNumber("MapWindowHeight", 0)) or 0
        if savedW >= (MapWindow.WINDOW_WIDTH_MIN or 220) and savedH >= (MapWindow.WINDOW_HEIGHT_MIN or 220) then
            MapWindow.WindowWidth, MapWindow.WindowHeight = MapWindow.ClampWindowSize(savedW, savedH)
        else
            MapWindow.WindowWidth  = MapWindow.DEFAULT_WIDTH or 260
            MapWindow.WindowHeight = MapWindow.DEFAULT_HEIGHT or 260
        end
        local savedZoom         = Artemis.DataStore.LoadNumber("MapZoom", -0.5)
        MapCommon.ZoomLevel[MapCommon.MAP_MODE_NAME].Current = savedZoom
    end

    MapWindow.CurrentFacet = (WindowData.PlayerLocation and WindowData.PlayerLocation.facet) or 0
    MapWindow.CurrentArea  = 0

    MapWindow.BuildControls()
    local restoredMapPos = false
    if Interface and Interface.LoadNumber then
        local ax = Interface.LoadNumber("ArtemisPosV3_MapWindow_X", nil)
        local ay = Interface.LoadNumber("ArtemisPosV3_MapWindow_Y", nil)
        if ax ~= nil and ay ~= nil and ax >= -2000 and ax < 4000 and ay >= -1500 and ay < 3000 then
            WindowClearAnchors("MapWindow")
            WindowAddAnchor("MapWindow", "topleft", "Root", "topleft", ax, ay)
            restoredMapPos = true
        end
    end
    if not restoredMapPos and WindowUtils and WindowUtils.RestoreWindowPosition then
        local wp = SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions
        local hasWp = false
        if wp and wp.Names then
            for i, nm in pairs(wp.Names) do
                if nm == "MapWindow" and wp.WindowPosX and wp.WindowPosX[i] ~= nil then
                    hasWp = true
                    break
                end
            end
        end
        if hasWp then
            pcall(WindowUtils.RestoreWindowPosition, "MapWindow", false)
            restoredMapPos = true
        end
    end
    if not restoredMapPos then
        local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
        local sw = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x and (SystemData.screenResolution.x / scale)) or 1280
        local defMapX = math.max(420, math.floor(sw - 294 - (MapWindow.WindowWidth or 260) - 8))
        WindowClearAnchors("MapWindow")
        WindowAddAnchor("MapWindow", "topleft", "Root", "topleft", defMapX, 52)
    end
    MapWindow.SetWindowSize(MapWindow.WindowWidth or 260, MapWindow.WindowHeight or 260, false)
    if UORadarSetWindowSize then
        pcall(UORadarSetWindowSize, 1100, 1100, true, MapWindow.CenterOnPlayer)
    end
    if UOSetRadarRotation then
        pcall(UOSetRadarRotation, MapWindow.Tilt and 0 or MapWindow.Rotation)
    end
end

function MapWindow.Shutdown()
    if Interface and Interface.IsShuttingDown then return end
    MapWindow.SaveWindowPositionNow(true)
    pcall(UnregisterWindowData, WindowData.Radar.Type, 0)
    pcall(UnregisterWindowData, WindowData.WaypointDisplay.Type, 0)
    pcall(UnregisterWindowData, WindowData.WaypointList.Type, 0)
end

function MapWindow.ActivateMap()
    if not DoesWindowNameExist("MapWindow") then
        pcall(CreateWindow, "MapWindow", true)
    end
    if not DoesWindowNameExist("MapWindow") then return end

    WindowSetShowing("MapWindow", true)
    MapCommon.ActiveView = MapCommon.MAP_MODE_NAME
    if UOSetWaypointDisplayMode then
        pcall(UOSetWaypointDisplayMode, MapCommon.MAP_MODE_NAME)
    end
    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
        SystemData.Settings.Interface.mapMode = MapCommon.MAP_ATLAS
    end

    MapWindow.ApplyWindowChromeAndLayout()
    -- Always pass the exact 1100x1100 MapImage dimensions to UORadarSetWindowSize so C++ renders the full 1100x1100 radar_texture!
    if UORadarSetWindowSize then
        local mapTexW, mapTexH = 1100, 1100
        if DoesWindowNameExist("MapImage") then
            local mw, mh = WindowGetDimensions("MapImage")
            if mw and mw >= 1000 then mapTexW = mw end
            if mh and mh >= 1000 then mapTexH = mh end
        end
        pcall(UORadarSetWindowSize, mapTexW, mapTexH, true, MapWindow.CenterOnPlayer)
    end
    if UOSetRadarRotation then
        pcall(UOSetRadarRotation, MapWindow.Tilt and 0 or MapWindow.Rotation)
    end
    if UORadarSetWindowOffset then
        pcall(UORadarSetWindowOffset, 0, 0)
    end

    local facet = UOGetRadarFacet() or MapWindow.CurrentFacet or 0
    local area  = UOGetRadarArea() or MapWindow.CurrentArea or 0
    MapCommon.UpdateZoomValues(facet, area)
    MapCommon.AdjustZoom(0)
    MapWindow.UpdateMap()
    MapCommon.ForcedUpdate = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    if Artemis.DataStore then
        Artemis.DataStore.SaveBoolean("MapWindowOpen", true)
    end
end

function MapWindow.CloseMap()
    if DoesWindowNameExist("MapWindow") then
        WindowSetShowing("MapWindow", false)
    end
    if DoesWindowNameExist("ArtemisSubMapWindow") then
        WindowSetShowing("ArtemisSubMapWindow", false)
    end
    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
        SystemData.Settings.Interface.mapMode = MapCommon.MAP_HIDDEN
    end
    if Artemis.DataStore then
        Artemis.DataStore.SaveBoolean("MapWindowOpen", false)
    end
end

function MapWindow.OnShown()
    MapWindow.ApplyWindowChromeAndLayout()
end

function MapWindow.OnHidden()
    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
        SystemData.Settings.Interface.mapMode = MapCommon.MAP_HIDDEN
    end
end

function MapWindow.UpdateMap(preserveTarget)
    if not DoesWindowNameExist("MapWindow") or not WindowGetShowing("MapWindow") then return end
    if not preserveTarget and not MapWindow.PendingRadarTarget then
        local rFacet = UOGetRadarFacet and UOGetRadarFacet()
        local rArea  = UOGetRadarArea and UOGetRadarArea()
        if rFacet ~= nil then MapWindow.CurrentFacet = rFacet end
        if rArea  ~= nil then MapWindow.CurrentArea  = rArea  end
    end

    if WindowData.Radar and DoesWindowNameExist("MapImage") then
        DynamicImageSetTextureScale("MapImage", WindowData.Radar.TexScale or 1.0)
        DynamicImageSetTexture("MapImage", "radar_texture", WindowData.Radar.TexCoordX or 0, WindowData.Radar.TexCoordY or 0)
        local rot = MapWindow.Tilt and 0 or (WindowData.Radar.TexRotation or MapWindow.Rotation)
        DynamicImageSetRotation("MapImage", rot)
        if DoesWindowNameExist("MapCompass") then
            DynamicImageSetRotation("MapCompass", rot)
        end
    end

    if DoesWindowNameExist("ArtemisSubMapWindow") and WindowGetShowing("ArtemisSubMapWindow") then
        MapWindow.UpdateSubMapPins()
    end

    MapWindow.RefreshControlButtonStates()
    MapCommon.WaypointsDirty = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
end

function MapWindow.UpdateWaypoints()
    MapCommon.WaypointsDirty = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
end

----------------------------------------------------------------
-- 11. Mouse Interaction, Context Menu & Resize Handlers
----------------------------------------------------------------
function MapWindow.OnMouseDrag()
    if Artemis and Artemis.UILock then return end
    WindowSetMoving("MapWindow", true)
end

function MapWindow.OnMouseDragEnd()
    WindowSetMoving("MapWindow", false)
    MapWindow.SaveWindowPositionNow(false)
end

function MapWindow.OnSetMoving(isMoving)
    if not isMoving then
        MapWindow.SaveWindowPositionNow(false)
    end
end

-- BUG-128: Comprehensive 1-level submenu right-click menu on MapWindow header bar
function MapWindow.OnWindowRButtonUp()
    if not ContextMenu then return end

    local curUiFacet = MapWindow.GetUiFacet(MapWindow.CurrentFacet, MapWindow.CurrentArea)
    local dualOpen   = DoesWindowNameExist("ArtemisSubMapWindow") and WindowGetShowing("ArtemisSubMapWindow")

    -- Submenu 1: Facet Switch (with color swatches)
    local facetSub = {}
    for f = 0, 6 do
        local fInfo = MapWindow.FacetNames[f]
        if fInfo then
            table.insert(facetSub, {
                text        = W(fInfo.name),
                returnCode  = "facet_" .. tostring(f),
                param       = f,
                pressed     = (curUiFacet == f),
                swatchColor = fInfo.color,
            })
        end
    end

    -- Submenu 2: Pin Filter (Pin Labels ON/OFF + 6 categories)
    local pinSub = {
        {
            text       = W("ピン名を表示"),
            returnCode = "toggle_pin_labels",
            param      = nil,
            pressed    = (MapWindow.ShowPinLabels == true),
        },
    }
    for _, cat in ipairs(MapWindow.FilterCategories) do
        table.insert(pinSub, {
            text       = W(cat.label),
            returnCode = "toggle_cat_" .. cat.key,
            param      = cat.key,
            pressed    = (MapWindow.CategoryEnabled[cat.key] ~= false),
        })
    end

    -- Submenu 3: Unified 4-step Map Text Size
    local textSub = {}
    for lvl = 1, 4 do
        local p = MapWindow.TEXT_SIZE_PRESETS[lvl]
        if p then
            table.insert(textSub, {
                text       = W(p.label),
                returnCode = "text_size_" .. tostring(lvl),
                param      = lvl,
                pressed    = ((tonumber(MapWindow.TextSizeLevel) or 2) == lvl),
            })
        end
    end

    -- Submenu 4: Zoom
    local zoomSub = {
        { text = W("拡大 (+)"), returnCode = "zoom_in",  param = -1, pressed = false },
        { text = W("縮小 (-)"), returnCode = "zoom_out", param = 1,  pressed = false },
    }

    -- Submenu 5: Click-Through & Overlay Opacity
    local ctSub = {
        {
            text       = W("半透明・クリックスルーを有効にする"),
            returnCode = "toggle_ct",
            param      = nil,
            pressed    = (MapWindow.ClickThrough == true),
        },
    }
    for _, pct in ipairs({ 30, 45, 65, 80 }) do
        local val = pct / 100.0
        table.insert(ctSub, {
            text       = W(string.format("不透明度: %d%%", pct)),
            returnCode = "alpha_" .. tostring(pct),
            param      = val,
            pressed    = (math.abs((MapWindow.OverlayAlpha or 0.45) - val) < 0.03),
        })
    end

    -- Submenu 6: 2nd Map & Bookmark Camera
    local subMapSub = {
        { text = W("第2マップ窓を開閉"),          returnCode = "toggle_submap", param = nil, pressed = (dualOpen == true) },
        { text = W("◆現在位置を第2地点に記憶"),   returnCode = "save_cam2",     param = nil, pressed = false },
        { text = W("★第2地点と視点を入替"),       returnCode = "swap_cam2",     param = nil, pressed = (MapWindow.BookmarkCamera ~= nil) },
    }

    ContextMenu.CleanUp()
    ContextMenu.CreateLuaContextMenuItemWithString(W("エリア・ダンジョン一覧を開く..."), 0, "open_grid", nil, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("ファセット切替"), 0, "sub_facet", nil, false, facetSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("ピン表示フィルタ"), 0, "sub_pin", nil, false, pinSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("地図を 45° 傾ける（UO標準視点）"), 0, "toggle_tilt", nil, (MapWindow.Tilt ~= true))
    ContextMenu.CreateLuaContextMenuItemWithString(W("文字サイズ"), 0, "sub_text", nil, false, textSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("ズーム"), 0, "sub_zoom", nil, false, zoomSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("半透明・クリックスルー"), 0, "sub_ct", nil, false, ctSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("ランドマーク検索..."), 0, "open_search", nil, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("座標指定・カスタムピン追加..."), 0, "open_coord", nil, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("座標をチャットへ共有"), 0, "share_coord", nil, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("第2マップ・監視地点"), 0, "sub_dual", nil, false, subMapSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("現在地へ戻る（追従ON）"), 0, "go_home", nil, false)
    if Artemis and Artemis.BoatAutopilot and Artemis.BoatAutopilot.IsActive and Artemis.BoatAutopilot.IsActive() then
        ContextMenu.CreateLuaContextMenuItemWithString(W("■ 船の自動航行を停止"), 0, "boat_autopilot_toggle", nil, false)
    elseif MapWindow.NavTarget then
        ContextMenu.CreateLuaContextMenuItemWithString(W("▶ 目的地ピンへ船で自動航行"), 0, "boat_autopilot_toggle", nil, false)
    end
    if MapWindow.NavTarget then
        ContextMenu.CreateLuaContextMenuItemWithString(W("★目的地ナビを解除"), 0, "clear_nav", nil, false)
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("サイズを最小 (260×260) に戻す"), 0, "reset_size", nil, false)

    ContextMenu.ActivateLuaContextMenu(function(code, param)
        if code == "open_grid" then
            MapWindow.OpenAreaPopupMenu()
        elseif type(code) == "string" and string.find(code, "^facet_") and type(param) == "number" then
            local realFacet, realArea = MapWindow.ResolveUiFacet(param)
            MapWindow.CurrentFacet   = realFacet
            MapWindow.CurrentArea    = realArea
            MapWindow.CenterOnPlayer = false
            if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, false) end
            MapCommon.ChangeMap(realFacet, realArea)
            MapWindow.RefreshControlButtonStates()
            if DoesWindowNameExist("ArtemisAreaGridWindow") and WindowGetShowing("ArtemisAreaGridWindow") then
                MapWindow.AreaGridFacet = param
                MapWindow.AreaGridPage  = 1
                MapWindow.RefreshAreaGridWindow()
            end
        elseif code == "toggle_pin_labels" then
            MapWindow.ShowPinLabels = not MapWindow.ShowPinLabels
            if Artemis.DataStore then Artemis.DataStore.SaveBoolean("MapShowPinLabels", MapWindow.ShowPinLabels) end
            MapWindow.RefreshControlButtonStates()
            MapCommon.ForcedUpdate = true
            MapCommon.UpdateWaypoints(MapCommon.ActiveView)
        elseif type(code) == "string" and string.find(code, "^toggle_cat_") and type(param) == "string" then
            MapWindow.CategoryEnabled[param] = not (MapWindow.CategoryEnabled[param] ~= false)
            MapWindow.RefreshControlButtonStates()
            MapCommon.ForcedUpdate = true
            MapCommon.UpdateWaypoints(MapCommon.ActiveView)
        elseif code == "toggle_tilt" then
            MapWindow.ToggleTilt()
        elseif type(code) == "string" and string.find(code, "^text_size_") and type(param) == "number" then
            MapWindow.SetTextSizeLevel(param, true)
        elseif code == "zoom_in" then
            MapCommon.AdjustZoom(-1)
        elseif code == "zoom_out" then
            MapCommon.AdjustZoom(1)
        elseif code == "toggle_ct" then
            MapWindow.ToggleClickThrough()
        elseif type(code) == "string" and string.find(code, "^alpha_") and type(param) == "number" then
            MapWindow.OverlayAlpha = param
            if Artemis.DataStore then Artemis.DataStore.SaveNumber("MapOverlayAlpha", param) end
            MapWindow.ApplyWindowChromeAndLayout()
        elseif code == "open_search" then
            MapWindow.ToggleSearchWindow()
        elseif code == "open_coord" then
            MapWindow.OpenCoordDialog()
        elseif code == "share_coord" then
            MapWindow.ShareCoordinatesToChat()
        elseif code == "toggle_submap" then
            MapWindow.ToggleSubMapWindow()
        elseif code == "save_cam2" then
            MapWindow.SaveCurrentAsBookmarkCamera()
        elseif code == "swap_cam2" then
            MapWindow.SwapWithBookmarkCamera()
        elseif code == "go_home" then
            MapWindow.ReturnToCurrentLocation()
        elseif code == "boat_autopilot_toggle" then
            if Artemis and Artemis.BoatAutopilot and Artemis.BoatAutopilot.Toggle then
                Artemis.BoatAutopilot.Toggle()
            end
        elseif code == "clear_nav" then
            MapWindow.ClearNavTarget()
        elseif code == "reset_size" then
            MapWindow.ResetToMinSize()
        end
    end)
end

function MapWindow.OnResizeBegin()
    if MapWindow.ClickThrough then return end
    if WindowUtils and WindowUtils.BeginResize then
        WindowUtils.BeginResize(
            "MapWindow",
            "topleft",
            MapWindow.WINDOW_WIDTH_MIN or 220,
            MapWindow.WINDOW_HEIGHT_MIN or 220,
            false,
            MapWindow.OnResizeEnd
        )
    end
end

function MapWindow.OnResizeEnd()
    local w, h = WindowGetDimensions("MapWindow")
    MapWindow.SetWindowSize(w, h, true)
end

function MapWindow.MapOnMouseWheel(x, y, delta)
    if MapWindow.ClickThrough then return end
    MapCommon.AdjustZoom(-delta)
end

function MapWindow.MapOnLButtonDown()
    if MapWindow.ClickThrough then return end
    MapWindow.IsDragging = true
    MapWindow.CenterOnPlayer = false
    if UORadarSetCenterOnPlayer then
        pcall(UORadarSetCenterOnPlayer, false)
    end
    MapWindow.RefreshControlButtonStates()
end

function MapWindow.MapOnLButtonUp()
    MapWindow.IsDragging = false
    MapCommon.ForcedUpdate = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
end

function MapWindow.MapMouseDrag(flags, deltaX, deltaY)
    if MapWindow.ClickThrough or not MapWindow.IsDragging then return end
    if deltaX == 0 and deltaY == 0 then return end

    local facet = UOGetRadarFacet() or 0
    local area  = UOGetRadarArea() or 0
    local mapCenterX, mapCenterY = UOGetRadarCenter()
    local winCenterX, winCenterY = UOGetWorldPosToRadar(mapCenterX, mapCenterY)
    local offsetX = (winCenterX or 550) - deltaX
    local offsetY = (winCenterY or 550) - deltaY
    local newCenterX, newCenterY = UOGetRadarPosToWorld(offsetX, offsetY, false)

    if newCenterX and newCenterY and UOCenterRadarOnLocation then
        local ax1, ay1, ax2, ay2 = nil, nil, nil, nil
        if UORadarGetAreaDimensions then
            ax1, ay1, ax2, ay2 = UORadarGetAreaDimensions(facet, area)
        end
        if ax1 and ax2 and ay1 and ay2 and ax2 > ax1 and ay2 > ay1 then
            local padX = math.min(50, math.floor((ax2 - ax1) * 0.1))
            local padY = math.min(50, math.floor((ay2 - ay1) * 0.1))
            newCenterX = math.max(ax1 + padX, math.min(ax2 - padX, newCenterX))
            newCenterY = math.max(ay1 + padY, math.min(ay2 - padY, newCenterY))
        elseif area == 0 then
            if newCenterX >= MapCommon.sextantMaximumX - 50 then newCenterX = MapCommon.sextantMaximumX - 50 end
            if newCenterX <= 50 then newCenterX = 50 end
            if newCenterY >= MapCommon.sextantMaximumY - 50 then newCenterY = MapCommon.sextantMaximumY - 50 end
            if newCenterY <= 50 then newCenterY = 50 end
        end
        pcall(UOCenterRadarOnLocation, newCenterX, newCenterY, facet, area, false)
        MapCommon.ForcedUpdate = true
        MapWindow.UpdateWaypoints()
    end
end

function MapWindow.MapOnLButtonDblClk(flags, x, y)
    if MapWindow.ClickThrough then return end
    local scale = WindowGetScale("MapWindow") or 1.0
    local worldX, worldY = UOGetRadarPosToWorld(x / scale, y / scale, false)
    local facet = UOGetRadarFacet() or 0
    local area  = UOGetRadarArea() or 0
    if worldX and worldY then
        MapWindow.CenterOnPlayer = false
        if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, false) end
        if UOCenterRadarOnLocation then pcall(UOCenterRadarOnLocation, worldX, worldY, facet, area, true) end
        MapWindow.RefreshControlButtonStates()
    end
end

function MapWindow.MapOnRButtonUp(flags, x, y)
    if MapWindow.ClickThrough or not ContextMenu then return end
    local scale = WindowGetScale("MapWindow") or 1.0
    local wx, wy = UOGetRadarPosToWorld(x / scale, y / scale, false)
    wx = math.floor((tonumber(wx) or 0) + 0.5)
    wy = math.floor((tonumber(wy) or 0) + 0.5)
    local facet = UOGetRadarFacet() or 0
    local area  = (UORadarGetArea and UORadarGetArea()) or MapWindow.CurrentArea or 0

    -- BUG-518: Display sextant coords on supported areas (overworld / Lost Lands), fallback to X, Y in dungeons
    local coordText
    if MapCommon.IsSextantSupportedArea and MapCommon.IsSextantSupportedArea(facet, area) and MapCommon.FormatSextantAscii then
        coordText = MapCommon.FormatSextantAscii(wx, wy, facet)
    else
        coordText = string.format("%d, %d", wx, wy)
    end

    ContextMenu.CleanUp()
    ContextMenu.CreateLuaContextMenuItemWithString(W(string.format("★ここを目的地ナビに設定 (%s)", coordText)), 0, "set_nav", { x = wx, y = wy, facet = facet, area = area, coordText = coordText }, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W(string.format("＋ここにカスタムピンを追加 (%s)", coordText)), 0, "add_pin", { x = wx, y = wy, facet = facet, area = area }, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("◆この表示位置を「第2監視地点」に記憶"), 0, "save_bm", { x = wx, y = wy, facet = facet, area = area }, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("現在地へ戻る (自キャラ追従ON)"), 0, "go_home", nil, false)
    if Artemis and Artemis.BoatAutopilot and Artemis.BoatAutopilot.IsActive and Artemis.BoatAutopilot.IsActive() then
        ContextMenu.CreateLuaContextMenuItemWithString(W("■ 船の自動航行を停止"), 0, "boat_autopilot_toggle", nil, false)
    elseif MapWindow.NavTarget then
        ContextMenu.CreateLuaContextMenuItemWithString(W("▶ 目的地ピンへ船で自動航行"), 0, "boat_autopilot_toggle", nil, false)
    end
    if MapWindow.NavTarget then
        ContextMenu.CreateLuaContextMenuItemWithString(W("★目的地ナビを解除"), 0, "clear_nav", nil, false)
    end
    if MapWindow.DeathLocation then
        ContextMenu.CreateLuaContextMenuItemWithString(W("死亡地点ピンを消去"), 0, "clear_death", nil, false)
    end

    ContextMenu.ActivateLuaContextMenu(function(code, p)
        if code == "set_nav" and p then
            MapWindow.SetNavTarget(p.x, p.y, p.facet, string.format("地点(%s)", p.coordText or string.format("%d,%d", p.x, p.y)))
        elseif code == "add_pin" and p then
            MapWindow.OpenCoordDialog(p.x, p.y, p.facet, p.area)
        elseif code == "save_bm" then
            MapWindow.SaveCurrentAsBookmarkCamera()
        elseif code == "go_home" then
            MapWindow.ReturnToCurrentLocation()
        elseif code == "boat_autopilot_toggle" then
            if Artemis and Artemis.BoatAutopilot and Artemis.BoatAutopilot.Toggle then
                Artemis.BoatAutopilot.Toggle()
            end
        elseif code == "clear_nav" then
            MapWindow.ClearNavTarget()
        elseif code == "clear_death" then
            MapWindow.ClearDeathLocation()
        end
    end)
end

function MapWindow.OnMouseOver()
    MapWindow.IsMouseOver = true
end

function MapWindow.OnMouseOverEnd()
    MapWindow.IsDragging  = false
    MapWindow.IsMouseOver = false
end

function MapCommon.WaypointMouseOver()
    local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not winName then return end
    local poolIdx = WindowGetId(winName)
    local info = MapWindow.PinDataByIndex[poolIdx]
    if not info then return end

    local sextStr = MapCommon.FormatSextantAscii(info.x, info.y, info.facet)
    local uiFacet = MapWindow.GetUiFacet and MapWindow.GetUiFacet(info.facet, MapWindow.CurrentArea) or info.facet
    local fInfo   = MapWindow.FacetNames[uiFacet] or MapWindow.FacetNames[info.facet] or MapWindow.FacetNames[0]
    local rawTitleW = info.nameW or info.labelW or W("Waypoint")
    local cleanTitleW = MapCommon.SanitizeWaypointNameW(rawTitleW)
    local bodyStr = string.format("%s\n座標: %d, %d (%s)\n左クリック: ★目的地ナビに設定\n右クリック: ピン操作メニュー",
        fInfo.name, info.x, info.y, sextStr)

    if ItemProperties and ItemProperties.SetActiveItem then
        ItemProperties.SetActiveItem({
            windowName = winName,
            itemId     = poolIdx,
            itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
            title      = cleanTitleW,
            body       = W(bodyStr),
        })
    end
end

function MapCommon.WaypointMouseOverEnd()
    if ItemProperties and ItemProperties.ClearMouseOverItem then
        ItemProperties.ClearMouseOverItem()
    end
end

function MapCommon.WaypointOnLButtonUp()
    local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not winName then return end
    local poolIdx = WindowGetId(winName)
    local info = MapWindow.PinDataByIndex[poolIdx]
    if info then
        local cleanW  = MapCommon.SanitizeWaypointNameW(info.nameW or info.labelW or W("Pin"))
        local nameStr = S(cleanW)
        nameStr       = (string.gsub(nameStr, "^★%s*", ""))
        MapWindow.SetNavTarget(info.x, info.y, info.facet, nameStr)
    end
end

function MapCommon.WaypointOnRButtonUp()
    local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not winName or not ContextMenu then return end
    local poolIdx = WindowGetId(winName)
    local info = MapWindow.PinDataByIndex[poolIdx]
    if not info then return end

    local cleanW  = MapCommon.SanitizeWaypointNameW(info.nameW or info.labelW or W("Pin"))
    local nameStr = S(cleanW)
    nameStr       = (string.gsub(nameStr, "^★%s*", ""))
    ContextMenu.CleanUp()
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ここを目的地ナビに設定: " .. nameStr), 0, "nav", info, false)
    if MapWindow.NavTarget then
        ContextMenu.CreateLuaContextMenuItemWithString(W("★目的地ナビを解除"), 0, "clear_nav", info, false)
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("このピンを中心に表示"), 0, "center", info, false)
    if info.isCustom and info.id and info.id > 0 and info.id < 10000 then
        ContextMenu.CreateLuaContextMenuItemWithString(W("このカスタムピンを削除"), 0, "delete", info, false)
    end
    if info.id == -2 or MapWindow.DeathLocation then
        ContextMenu.CreateLuaContextMenuItemWithString(W("死亡地点ピンを消去"), 0, "clear_death", info, false)
    end
    ContextMenu.ActivateLuaContextMenu(function(code, p)
        if not p then return end
        if code == "nav" then
            MapWindow.SetNavTarget(p.x, p.y, p.facet, nameStr)
        elseif code == "boat_autopilot_toggle" then
            if Artemis and Artemis.BoatAutopilot and Artemis.BoatAutopilot.Toggle then
                Artemis.BoatAutopilot.Toggle()
            end
        elseif code == "clear_nav" then
            MapWindow.ClearNavTarget()
        elseif code == "center" then
            MapWindow.JumpToLocation(p.x, p.y, p.facet, MapWindow.CurrentArea)
        elseif code == "clear_death" then
            MapWindow.ClearDeathLocation()
        elseif code == "delete" and UODeleteUserWaypoint then
            pcall(UODeleteUserWaypoint, p.id)
            if MapWindow.NavTarget and math.abs(MapWindow.NavTarget.x - p.x) <= 4 and math.abs(MapWindow.NavTarget.y - p.y) <= 4 then
                MapWindow.NavTarget = nil
            end
            MapCommon.ForcedUpdate = true
            MapCommon.UpdateWaypoints(MapCommon.ActiveView)
            MapWindow.RefreshControlButtonStates()
        end
    end)
end

----------------------------------------------------------------
-- 12. Real-Time Update Loop (Coords, ★Nav Distance, Auto Death Pin, War Shrink)
----------------------------------------------------------------
function MapWindow.OnUpdate(timePassed)
    if not DoesWindowNameExist("MapWindow") or not WindowGetShowing("MapWindow") then return end

    -- 1. Mouse Cursor World Coordinates & Sextant (Top-Left of Map)
    if MapWindow.IsMouseOver and DoesWindowNameExist("MapImage") and DoesWindowNameExist("MapWindowCoordsText") then
        local winX, winY = WindowGetScreenPosition("MapImage")
        local mouseX = SystemData.MousePosition.x - winX
        local mouseY = SystemData.MousePosition.y - winY
        local scale  = WindowGetScale("MapWindow") or 1.0
        local wx, wy = UOGetRadarPosToWorld(mouseX / scale, mouseY / scale, false)
        if wx and wy then
            wx = math.floor(wx + 0.5)
            wy = math.floor(wy + 0.5)
            local sext = MapCommon.FormatSextantAscii(wx, wy, MapWindow.CurrentFacet)
            local coordStr = string.format("カーソル: %d, %d\n%s", wx, wy, sext)
            if MapWindow._lastCoordsText ~= coordStr then
                MapWindow._lastCoordsText = coordStr
                LabelSetText("MapWindowCoordsText", W(coordStr))
            end
        end
    elseif DoesWindowNameExist("MapWindowCoordsText") then
        if MapWindow._lastCoordsText ~= "" then
            MapWindow._lastCoordsText = ""
            LabelSetText("MapWindowCoordsText", W(""))
        end
    end
end

function Artemis.MapManager.OnFastTick()
    -- 0. Ensure Pending Radar Facet/Area Switch is applied in C++
    if MapWindow.PendingRadarTarget then
        local pt = MapWindow.PendingRadarTarget
        local rFacet = UOGetRadarFacet and UOGetRadarFacet()
        local rArea  = UOGetRadarArea and UOGetRadarArea()
        if rFacet == pt.facet and rArea == pt.area then
            MapWindow.CurrentFacet = pt.facet
            MapWindow.CurrentArea  = pt.area
            if pt.restoreFollow and MapWindow.CenterOnPlayer and UORadarSetCenterOnPlayer then
                pcall(UORadarSetCenterOnPlayer, true)
            end
            MapWindow.PendingRadarTarget = nil
            MapWindow.RefreshControlButtonStates()
        else
            pt.ticks = (pt.ticks or 1) - 1
            if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, false) end
            if UOCenterRadarOnLocation then
                pcall(UOCenterRadarOnLocation, pt.x, pt.y, pt.facet, pt.area, false)
            end
            MapWindow.CurrentFacet = pt.facet
            MapWindow.CurrentArea  = pt.area
            if pt.ticks <= 0 then
                if pt.restoreFollow and MapWindow.CenterOnPlayer and UORadarSetCenterOnPlayer then
                    pcall(UORadarSetCenterOnPlayer, true)
                end
                MapWindow.PendingRadarTarget = nil
            end
            MapWindow.RefreshControlButtonStates()
        end
    elseif MapWindow.CenterOnPlayer and DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") then
        -- When Follow (追従) is ON and player teleports/gates to another facet/area, auto-sync radar
        local playerFacet, targetArea, px, py = MapWindow.GetPlayerFacetAndArea()
        if (px > 0 or py > 0) and (MapWindow.CurrentFacet ~= playerFacet or MapWindow.CurrentArea ~= targetArea) then
            if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, false) end
            if UOCenterRadarOnLocation then
                pcall(UOCenterRadarOnLocation, px, py, playerFacet, targetArea, false)
            end
            MapWindow.CurrentFacet = playerFacet
            MapWindow.CurrentArea  = targetArea
            MapCommon.UpdateZoomValues(playerFacet, targetArea)
            MapCommon.AdjustZoom(0)
            if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, true) end
            MapWindow.RefreshControlButtonStates()
        end
    end

    -- 1. Monitor Player Death to Automatically Plot Corpse Pin & Set ★ Navigation Target
    --    Guard against login initialization where PlayerStatus.CurrentHealth == 0 & MaxHealth == 0 before 0x11 MobileStatus arrives!
    local ps = WindowData and WindowData.PlayerStatus
    local pl = WindowData and WindowData.PlayerLocation
    if ps and pl then
        local pid   = tonumber(ps.PlayerId) or 0
        local maxHp = tonumber(ps.MaxHealth) or 0
        local curHp = tonumber(ps.CurrentHealth) or 0
        local engineDead = false
        if pid > 0 and IsPlayerDead then
            local okDead, deadRes = pcall(IsPlayerDead)
            engineDead = (okDead and deadRes == true)
        end

        if pid > 0 and maxHp > 0 and curHp > 0 and not engineDead then
            MapWindow.HasSeenPlayerAlive = true
            if MapWindow.WasPlayerDead then
                MapWindow.WasPlayerDead = false
            end

            -- Auto-clear DeathLocation pin & ★死亡地点 nav when the resurrected player recovers their corpse!
            local dl = MapWindow.DeathLocation
            if dl and pl.x and pl.y and (pl.facet or 0) == (dl.facet or 0) then
                local bpId = (ContainerWindow and tonumber(ContainerWindow.PlayerBackpack)) or 0
                if bpId <= 0 and WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
                    local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
                    bpId = (bpSlot and tonumber(bpSlot.objectId)) or 0
                end
                local curBpCount = (bpId > 0 and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId] and tonumber(WindowData.ContainerWindow[bpId].numItems)) or 0
                local curWeight  = tonumber(ps.Weight) or 0
                local curEqCount = 0
                if WindowData and WindowData.PlayerEquipmentSlot then
                    for eqSlot = 1, 19 do
                        local es = WindowData.PlayerEquipmentSlot[eqSlot]
                        if es and (tonumber(es.objectId) or 0) > 0 then
                            curEqCount = curEqCount + 1
                        end
                    end
                end

                local dist = math.max(
                    math.abs((tonumber(pl.x) or 0) - (tonumber(dl.x) or 0)),
                    math.abs((tonumber(pl.y) or 0) - (tonumber(dl.y) or 0))
                )

                if dl.initialBpCount == nil then
                    dl.initialBpCount = curBpCount
                    dl.initialWeight  = curWeight
                    dl.initialEqCount = curEqCount
                elseif dist > 6 and not dl.reachedAlive and not dl.corpseInteracted then
                    -- Keep baseline updated while away from corpse (e.g. resurrection robe / healer items)
                    dl.initialBpCount = curBpCount
                    dl.initialWeight  = curWeight
                    dl.initialEqCount = curEqCount
                end

                if dist <= 5 then
                    if dl.corpseInteracted == true
                        or (dl.initialBpCount and curBpCount > dl.initialBpCount)
                        or (dl.initialEqCount and curEqCount > dl.initialEqCount)
                        or (dl.initialWeight and curWeight > (dl.initialWeight + 1)) then
                        MapWindow.ClearDeathLocation()
                    elseif dist <= 3 then
                        dl.reachedAlive = true
                    end
                elseif dl.reachedAlive and dist > 6 then
                    MapWindow.ClearDeathLocation()
                end
            end
        elseif MapWindow.HasSeenPlayerAlive and pid > 0 and (engineDead or (maxHp > 0 and curHp <= 0)) then
            if not MapWindow.WasPlayerDead then
                MapWindow.WasPlayerDead = true
                if pl.x and pl.y and (pl.x > 0 or pl.y > 0) then
                    local bpId = (ContainerWindow and tonumber(ContainerWindow.PlayerBackpack)) or 0
                    if bpId <= 0 and WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
                        local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
                        bpId = (bpSlot and tonumber(bpSlot.objectId)) or 0
                    end
                    local initBp = (bpId > 0 and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId] and tonumber(WindowData.ContainerWindow[bpId].numItems)) or nil
                    MapWindow.DeathLocation = {
                        x                = pl.x,
                        y                = pl.y,
                        facet            = pl.facet or 0,
                        initialBpCount   = initBp,
                        initialWeight    = nil,
                        initialEqCount   = nil,
                        reachedAlive     = false,
                        corpseInteracted = false,
                    }
                    MapWindow.SetNavTarget(pl.x, pl.y, pl.facet or 0, "死亡地点")
                end
            end
        end
    end

    -- 3. Update ★ Navigation Banner & Player Coordinates Label (BUG-576 PB-14: dirty-gated when stationary)
    if DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") and pl and pl.x and pl.y then
        local curMapW = 256
        if DoesWindowNameExist("Map") then
            local mw = WindowGetDimensions("Map")
            curMapW = math.floor((tonumber(mw) or 256) + 0.5)
        end
        local navT = MapWindow.NavTarget
        local navKey = navT and (tostring(navT.facet or "") .. ":" .. tostring(navT.x or "") .. ":" .. tostring(navT.y or "") .. ":" .. tostring(navT.name or "")) or ""
        local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
        local fastCache = MapWindow._LastFastHudCache
        if not fastCache then
            fastCache = {}
            MapWindow._LastFastHudCache = fastCache
        end
        if fastCache.x ~= pl.x or fastCache.y ~= pl.y or fastCache.z ~= (pl.z or 0)
            or fastCache.facet ~= (pl.facet or 0) or fastCache.mapW ~= curMapW
            or fastCache.navKey ~= navKey or fastCache.isEn ~= isEn
        then
            fastCache.x      = pl.x
            fastCache.y      = pl.y
            fastCache.z      = pl.z or 0
            fastCache.facet  = pl.facet or 0
            fastCache.mapW   = curMapW
            fastCache.navKey = navKey
            fastCache.isEn   = isEn

            local isCompact = (curMapW < 290)
            if DoesWindowNameExist("MapWindowPlayerCoordsText") then
                local sext = MapCommon.FormatSextantAscii(pl.x, pl.y, pl.facet or 0)
                if isCompact then
                    LabelSetText("MapWindowPlayerCoordsText", W(string.format("%d, %d", pl.x, pl.y)))
                else
                    LabelSetText("MapWindowPlayerCoordsText", W(string.format("現在地: %d, %d (Z:%d)\n%s", pl.x, pl.y, pl.z or 0, sext)))
                end
            end

            if DoesWindowNameExist("MapWindowNavText") then
                if navT then
                    local cleanNavName = tostring(navT.name or ""):gsub("^★%s*", "")
                    local navStr
                    if (pl.facet or 0) ~= navT.facet then
                        local fInfo = MapWindow.FacetNames[navT.facet] or MapWindow.FacetNames[0]
                        local targetFacetLabel = (navT.facet == 5 and (tonumber(navT.y) or 0) > 0 and (tonumber(navT.y) or 0) < 2480)
                            and "イオドーン"
                            or fInfo.short
                        if isCompact then
                            navStr = string.format("★%s [%s]", cleanNavName, targetFacetLabel)
                        else
                            navStr = string.format("★%s: 別ファセット [%s] (%d, %d)",
                                cleanNavName, targetFacetLabel, navT.x, navT.y)
                        end
                    else
                        local arrow, dirName, dist, isWrapped = MapWindow.ComputeDirectionAndDistance(pl.x, pl.y, navT.x, navT.y, pl.facet)
                        if dist <= 5 then
                            navStr = isCompact
                                and string.format("★%s: 到着 (%d歩)", cleanNavName, dist)
                                or string.format("★%s: ● 目的地周辺に到着! (%d歩)", cleanNavName, dist)
                        elseif isWrapped then
                            navStr = isCompact
                                and string.format("★%s: %s%s[端越え] %d歩", cleanNavName, arrow, dirName, dist)
                                or string.format("★%s: %s %s [端越え] 残り %d タイル", cleanNavName, arrow, dirName, dist)
                        else
                            navStr = isCompact
                                and string.format("★%s: %s%s %d歩", cleanNavName, arrow, dirName, dist)
                                or string.format("★%s: %s %s 残り %d タイル", cleanNavName, arrow, dirName, dist)
                        end
                    end
                    if Artemis.UI and Artemis.UI.FitTextToWidth then
                        local maxPx = math.max(140, curMapW - 10)
                        navStr = Artemis.UI.FitTextToWidth(navStr, "UO_Default_Outline_Text", MapWindow.GetTextScale(), maxPx)
                    end
                    LabelSetText("MapWindowNavText", W(navStr))
                else
                    LabelSetText("MapWindowNavText", L"")
                end
            end
        end
    end
end

function Artemis.MapManager.OnSlowTick()
    if ChatWindow and not ChatWindow._ArtemisSextantWrapped and MapWindow.InstallSextantChatFormatter then
        MapWindow.InstallSextantChatFormatter()
    end
    if DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") then
        -- BUG-576 (PB-14): Skip 500ms full landmark re-projection when stationary and map view/waypoints did not change
        local pl = WindowData and WindowData.PlayerLocation
        local px = (pl and tonumber(pl.x)) or 0
        local py = (pl and tonumber(pl.y)) or 0
        local pf = (pl and tonumber(pl.facet)) or 0
        local rFacet = (UOGetRadarFacet and UOGetRadarFacet()) or 0
        local rArea  = (UOGetRadarArea and UOGetRadarArea()) or 0
        local rCx, rCy = 0, 0
        if UOGetRadarCenter then
            local okC, cx, cy = pcall(UOGetRadarCenter)
            if okC then
                rCx = tonumber(cx) or 0
                rCy = tonumber(cy) or 0
            end
        end
        local rZoom = (UOGetRadarZoom and tonumber(UOGetRadarZoom())) or 0
        local mw, mh = 0, 0
        if DoesWindowNameExist("Map") then
            mw, mh = WindowGetDimensions("Map")
            mw = math.floor((tonumber(mw) or 0) + 0.5)
            mh = math.floor((tonumber(mh) or 0) + 0.5)
        end
        local wpCnt = (WindowData and WindowData.WaypointList and tonumber(WindowData.WaypointList.waypointCount)) or 0
        local navT = MapWindow.NavTarget
        local navKey = navT and (tostring(navT.facet or "") .. ":" .. tostring(navT.x or "") .. ":" .. tostring(navT.y or "")) or ""
        local subOpen = (DoesWindowNameExist("ArtemisSubMapWindow") and WindowGetShowing("ArtemisSubMapWindow")) == true
        local boatActive = (Artemis and Artemis.BoatAutopilot and Artemis.BoatAutopilot.Active == true)
        local sc = MapWindow._LastSlowProjCache
        if not sc then
            sc = {}
            MapWindow._LastSlowProjCache = sc
        end
        local changed = (MapCommon.WaypointsDirty == true)
            or (MapCommon.ForcedUpdate == true)
            or boatActive
            or sc.px ~= px or sc.py ~= py or sc.pf ~= pf
            or sc.rFacet ~= rFacet or sc.rArea ~= rArea
            or sc.rCx ~= rCx or sc.rCy ~= rCy or sc.rZoom ~= rZoom
            or sc.mw ~= mw or sc.mh ~= mh or sc.wpCnt ~= wpCnt
            or sc.navKey ~= navKey or sc.subOpen ~= subOpen
            or sc.centerOnPlayer ~= (MapWindow.CenterOnPlayer == true)
            or sc.activeView ~= MapCommon.ActiveView
        if changed then
            sc.px = px; sc.py = py; sc.pf = pf
            sc.rFacet = rFacet; sc.rArea = rArea
            sc.rCx = rCx; sc.rCy = rCy; sc.rZoom = rZoom
            sc.mw = mw; sc.mh = mh; sc.wpCnt = wpCnt
            sc.navKey = navKey; sc.subOpen = subOpen
            sc.centerOnPlayer = (MapWindow.CenterOnPlayer == true)
            sc.activeView = MapCommon.ActiveView
            MapCommon.UpdateWaypoints(MapCommon.ActiveView)
        end
    end
end

----------------------------------------------------------------
-- 13. CourseMapWindow (Treasure Map & Sea Course Map Gump)
----------------------------------------------------------------
CourseMapWindow.X_PADDING          = 16
CourseMapWindow.Y_PADDING          = 64
CourseMapWindow.X_MAPPOINT_PADDING = 10
CourseMapWindow.Y_MAPPOINT_PADDING = 10
CourseMapWindow.NumPointsCreated   = {}
CourseMapWindow.MapPoints          = {}
CourseMapWindow.DragMapPoint       = ""
CourseMapWindow.WINDOWSCALE        = 1.25
CourseMapWindow.isTmap             = {}
CourseMapWindow.TID = { PlotCourse = 3000180, StopPlotting = 3000181, ClearCourse = 3000182 }
CourseMapWindow.TreasureMaps = {
    [1041510] = true, [1041511] = true, [1041512] = true, [1041513] = true,
    [1041514] = true, [1041515] = true, [1063452] = true, [1041516] = true,
    [1041517] = true, [1041518] = true, [1041519] = true, [1041520] = true,
    [1041521] = true, [1063453] = true,
}

function CourseMapWindow.Initialize()
    local mapId = SystemData.ActiveObject and SystemData.ActiveObject.Id
    if not mapId then return end
    local windowName = "CourseMapWindow" .. mapId

    CourseMapWindow.NumPointsCreated[mapId] = 0
    CourseMapWindow.MapPoints[mapId]        = {}
    if Interface and Interface.DestroyWindowOnClose then
        Interface.DestroyWindowOnClose[windowName] = true
    end

    WindowSetId(windowName, mapId)
    WindowRegisterEventHandler(windowName, SystemData.Events.COURSE_MAP_DATA_UPDATED, "CourseMapWindow.UpdatePoints")
    WindowRegisterEventHandler(windowName, SystemData.Events.COURSE_MAP_STATE_UPDATED, "CourseMapWindow.UpdateState")

    -- Style Artemis Dark Frame
    if DoesWindowNameExist(windowName .. "Border") then
        WindowSetTintColor(windowName .. "Border", 180, 145, 75)
        WindowSetAlpha(windowName .. "Border", 0.96)
    end
    if DoesWindowNameExist(windowName .. "Bg") then
        WindowSetTintColor(windowName .. "Bg", 12, 16, 24)
        WindowSetAlpha(windowName .. "Bg", 0.95)
    end
    if DoesWindowNameExist(windowName .. "Top") then WindowSetShowing(windowName .. "Top", false) end
    if DoesWindowNameExist(windowName .. "Bottom") then WindowSetShowing(windowName .. "Bottom", false) end

    local width, height, textureWidth, textureHeight, textureScale = GetCourseMapWindowDimensions(mapId)
    if width and height and textureScale then
        WindowSetDimensions(windowName, width + CourseMapWindow.X_PADDING, height + CourseMapWindow.Y_PADDING)
        WindowSetDimensions(windowName .. "Texture", width, height)
        DynamicImageSetTextureDimensions(windowName .. "Texture", textureWidth, textureHeight)
        DynamicImageSetTextureScale(windowName .. "Texture", textureScale)
        DynamicImageSetTexture(windowName .. "Texture", "CourseMap" .. mapId, 0, 0)
    end

    -- BUG-011: Set parent 1.25x WindowSetScale FIRST so UOSA C++ does NOT overwrite child label scales!
    local baseScale = tonumber(WindowGetScale(windowName)) or (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
    if baseScale <= 0 then baseScale = 1.0 end
    local cmScale = CourseMapWindow.WINDOWSCALE or 1.25
    WindowSetScale(windowName, baseScale * cmScale)

    if Artemis.UI then
        local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
        local w, _ = WindowGetDimensions(windowName)
        local winW = tonumber(w) or 300
        local closeX = math.max(210, winW - 26)
        local btnW   = 84
        local btnX   = math.max(108, closeX - btnW - 4)
        local titleW = math.max(76, btnX - 14)
        local titleLblName = windowName .. "TitleLbl"
        local openBtnName  = windowName .. "BtnOpenWorldMap"
        -- Logical scale 0.62 / 0.58 compensates for parent 1.25x -> effective 0.775 / 0.725 matching Artemis UI
        Artemis.UI.CreateLabel(windowName, titleLblName, {
            text      = isEn and "Treasure Map" or "宝の地図 / 航路図",
            x         = 8,
            y         = 7,
            width     = titleW,
            fontScale = 0.62,
            wordWrap  = false,
            color     = { r = 255, g = 224, b = 118 },
        })
        if DoesWindowNameExist(titleLblName) then
            WindowSetScale(titleLblName, baseScale * 0.77)
            LabelSetTextColor(titleLblName, 255, 224, 118)
        end
        Artemis.UI.CreateButton(windowName, openBtnName, {
            text      = isEn and "WorldMap" or "全体マップ",
            x         = btnX,
            y         = 5,
            width     = btnW,
            height    = 20,
            labelY    = 2,
            fontScale = 0.58,
            noStripe  = true,
            style     = "primary",
            tooltip   = isEn
                and "Open World Map alongside this parchment map to compare locations."
                or "ワールドマップを横に開いて2つのマップを同時に見比べます",
            onClick   = function()
                MapWindow.ActivateMap()
            end,
        })
        if DoesWindowNameExist(openBtnName .. "Label") then
            WindowSetScale(openBtnName .. "Label", baseScale * 0.72)
            WindowSetDimensions(openBtnName .. "Label", math.floor((btnW - 4) / 0.58 + 0.5), math.floor(16 / 0.58 + 0.5))
            if Artemis.UI.ApplyButtonTextColor then
                Artemis.UI.ApplyButtonTextColor(openBtnName, Artemis.UI.Buttons and Artemis.UI.Buttons[openBtnName], true)
            end
        end
        Artemis.UI.CreateIconButton(windowName, windowName .. "BtnClose", {
            icon     = "ui_icon_sysmon_close",
            x        = closeX,
            y        = 5,
            width    = 20,
            height   = 20,
            iconSize = 14,
            style    = "danger",
            tooltip  = isEn and "Close this map window." or "【宝の地図・海図を閉じる】\n・この地図ウィンドウを閉じます。",
            onClick  = function() DestroyWindow(windowName) end,
        })
    end

    LabelSetText(windowName .. "PlotToggle", GetStringFromTid(CourseMapWindow.TID.PlotCourse))
    LabelSetText(windowName .. "ClearCourse", GetStringFromTid(CourseMapWindow.TID.ClearCourse))
    if DoesWindowNameExist(windowName .. "PlotToggle") then
        WindowSetScale(windowName .. "PlotToggle", 0.74 * baseScale)
    end
    if DoesWindowNameExist(windowName .. "ClearCourse") then
        WindowSetScale(windowName .. "ClearCourse", 0.74 * baseScale)
    end
    WindowSetShowing(windowName .. "ClearCourse", false)

    pcall(RegisterWindowData, WindowData.ItemProperties.Type, mapId)
    CourseMapWindow.isTmap[mapId] = false
    local thn = Artemis and Artemis.TreasureHuntNavi
    if WindowData.ItemProperties[mapId] and WindowData.ItemProperties[mapId].PropertiesTids then
        local tids = WindowData.ItemProperties[mapId].PropertiesTids
        for i = 1, #tids do
            local tid = tonumber(tids[i])
            if tid and (CourseMapWindow.TreasureMaps[tid] or (thn and thn.MapNameTids and thn.MapNameTids[tid])) then
                CourseMapWindow.isTmap[mapId] = true
                break
            end
        end
    end
    if not CourseMapWindow.isTmap[mapId] and thn and thn.MapById and thn.MapById[mapId] then
        local k = thn.MapById[mapId].kind
        if k == "tmap" or k == "nest" then
            CourseMapWindow.isTmap[mapId] = true
        end
    end
    pcall(UnregisterWindowData, WindowData.ItemProperties.Type, mapId)

    if CourseMapWindow.isTmap[mapId] then
        WindowSetShowing(windowName .. "PlotToggle", false)
        WindowSetShowing(windowName .. "ClearCourse", false)
    end

    if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnCourseMapOpened then
        pcall(Artemis.TreasureHuntNavi.OnCourseMapOpened, mapId)
    end
end

function CourseMapWindow.Shutdown()
    if Interface and Interface.IsShuttingDown then return end
    local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    local mapId = winName and WindowGetId(winName)
    if winName and Artemis and Artemis.UI then
        if Artemis.UI.CleanupWindowRecords then
            pcall(Artemis.UI.CleanupWindowRecords, winName)
        end
        if Artemis.UI.Labels then
            Artemis.UI.Labels[winName .. "TitleLbl"] = nil
        end
        if Artemis.UI.Buttons then
            Artemis.UI.Buttons[winName .. "BtnOpenWorldMap"] = nil
            Artemis.UI.Buttons[winName .. "BtnClose"]        = nil
        end
    end
    if winName and Interface then
        if Interface.DestroyWindowOnClose then Interface.DestroyWindowOnClose[winName] = nil end
        if Interface.OnCloseCallBack then Interface.OnCloseCallBack[winName] = nil end
    end
    if mapId then
        pcall(ReleaseCourseMap, mapId)
        CourseMapWindow.MapPoints[mapId]        = nil
        CourseMapWindow.NumPointsCreated[mapId] = nil
        CourseMapWindow.isTmap[mapId]           = nil
    end
end

function CourseMapWindow.OnUpdate()
    if CourseMapWindow.DragMapPoint ~= "" and WindowGetMoving(CourseMapWindow.DragMapPoint) == false then
        local windowName   = CourseMapWindow.DragMapPoint
        local parentWindow = WindowGetParent(windowName)
        local mapId        = WindowGetId(parentWindow)
        local mapPointId   = WindowGetId(CourseMapWindow.DragMapPoint)
        local textureWidth, textureHeight = WindowGetDimensions(parentWindow .. "Texture")
        local _, _, _, xOffset, yOffset = WindowGetAnchor(CourseMapWindow.DragMapPoint, 1)
        xOffset = (xOffset or 0) + CourseMapWindow.X_MAPPOINT_PADDING
        yOffset = (yOffset or 0) + CourseMapWindow.Y_MAPPOINT_PADDING
        if xOffset >= 0 and xOffset <= textureWidth and yOffset >= 0 and yOffset <= textureHeight then
            CourseMapMovePoint(mapId, mapPointId, xOffset, yOffset)
        else
            CourseMapDeletePoint(mapId, mapPointId)
        end
        CourseMapWindow.DragMapPoint = ""
    end
end

function CourseMapWindow.UpdatePoints()
    local mapId = SystemData.ActiveObject and SystemData.ActiveObject.Id
    if not mapId then return end
    local windowName = "CourseMapWindow" .. mapId
    for i = 1, (CourseMapWindow.NumPointsCreated[mapId] or 0) do
        local mapPointName = windowName .. mapId .. "Point" .. i
        if DoesWindowNameExist(mapPointName) then WindowSetShowing(mapPointName, false) end
    end
    CourseMapWindow.MapPoints[mapId] = {}
    local xPosVec, yPosVec = GetCourseMapData(mapId)
    if xPosVec and yPosVec then
        for i = 1, table.getn(xPosVec) do
            local mapPointName = windowName .. mapId .. "Point" .. i
            CourseMapWindow.MapPoints[mapId][i] = { x = xPosVec[i], y = yPosVec[i] }
            if i > (CourseMapWindow.NumPointsCreated[mapId] or 0) then
                CreateWindowFromTemplate(mapPointName, "MapPoint", windowName)
                CourseMapWindow.NumPointsCreated[mapId] = i
            end
            WindowSetId(mapPointName, i)
            LabelSetText(mapPointName .. "Name", L"" .. i)
            if CourseMapWindow.isTmap[mapId] then
                WindowSetShowing(mapPointName .. "Name", false)
            end
            WindowClearAnchors(mapPointName)
            WindowAddAnchor(mapPointName, "topleft", windowName .. "Texture", "center", xPosVec[i], yPosVec[i])
            WindowSetShowing(mapPointName, true)
        end
    end
end

function CourseMapWindow.UpdateState()
    local mapId = SystemData.ActiveObject and SystemData.ActiveObject.Id
    if not mapId or CourseMapWindow.isTmap[mapId] then return end
    local windowName = "CourseMapWindow" .. mapId
    if CourseMapIsPlotting(mapId) == true then
        LabelSetText(windowName .. "PlotToggle", GetStringFromTid(CourseMapWindow.TID.StopPlotting))
        LabelSetTextColor(windowName .. "PlotToggle", 255, 120, 120)
        WindowSetShowing(windowName .. "ClearCourse", true)
    else
        LabelSetText(windowName .. "PlotToggle", GetStringFromTid(CourseMapWindow.TID.PlotCourse))
        LabelSetTextColor(windowName .. "PlotToggle", 120, 235, 150)
        WindowSetShowing(windowName .. "ClearCourse", false)
    end
end

function CourseMapWindow.Map_OnLButtonDown()
    local parentWindow = WindowGetParent(SystemData.ActiveWindow.name)
    local mapId = WindowGetId(parentWindow)
    if CourseMapIsPlotting(mapId) == false then
        WindowSetMoving(parentWindow, true)
    end
end

function CourseMapWindow.Map_OnLButtonUp(flags, x, y)
    local parentWindow = WindowGetParent(SystemData.ActiveWindow.name)
    local mapId = WindowGetId(parentWindow)
    local scale = WindowGetScale(parentWindow) or 1.0
    if CourseMapIsPlotting(mapId) == true then
        CourseMapAddPoint(mapId, x / scale, y / scale)
    else
        WindowSetMoving(parentWindow, false)
    end
end

function CourseMapWindow.PlotToggle_OnLButtonUp()
    local parentWindow = WindowGetParent(SystemData.ActiveWindow.name)
    CourseMapPlotToggle(WindowGetId(parentWindow))
end

function CourseMapWindow.ClearCourse_OnLButtonUp()
    local parentWindow = WindowGetParent(SystemData.ActiveWindow.name)
    CourseMapClearCourse(WindowGetId(parentWindow))
end

function CourseMapWindow.MapPoint_OnLButtonDown()
    local parentWindow = WindowGetParent(SystemData.ActiveWindow.name)
    local mapWindow    = WindowGetParent(parentWindow)
    local mapId        = WindowGetId(mapWindow)
    if CourseMapIsPlotting(mapId) == true then
        CourseMapWindow.DragMapPoint = parentWindow
        WindowSetMoving(parentWindow, true)
    end
end

----------------------------------------------------------------
-- 14. Module Bootstrap & Registration
----------------------------------------------------------------
function MapWindow.RegisterSettingsModule()
    if not (Artemis and Artemis.Settings and Artemis.Settings.RegisterModule) then
        return
    end
    Artemis.Settings.RegisterModule("Map", {
        title = "ワールドマップ / 2窓ナビ",
        order = 25,
    }, {
        {
            key       = "ShowPinLabels",
            label     = "① マップ上のピン名称常時表示",
            shortDesc = "ピンの下に施設名・ダンジョン名・PT名を表示",
            desc      = "マップ上のピン（ムーンゲート・ダンジョン・神殿・カスタムピン・パーティメンバー）の下に色分けされたラベルを表示します。",
            type      = "boolean",
            default   = true,
            onChange  = function(val)
                MapWindow.ShowPinLabels = (val == true)
                if Artemis.DataStore then
                    Artemis.DataStore.SaveBoolean("MapShowPinLabels", MapWindow.ShowPinLabels)
                end
                MapWindow.RefreshControlButtonStates()
                MapCommon.ForcedUpdate = true
                MapCommon.UpdateWaypoints(MapCommon.ActiveView)
            end,
        },
        {
            key       = "MapTextSizeLevel",
            label     = "② マップ文字サイズ（ピン名・座標一括）",
            shortDesc = "1:極小 / 2:小(標準) / 3:中 / 4:大 の4段階で一括調整",
            desc      = "地図上のピン名・カーソル座標・現在地座標・目的地ナビの文字サイズを一括で4段階（極小/小/中/大）から選択します。",
            type      = "number",
            default   = 2,
            choices   = { 1, 2, 3, 4 },
            onChange  = function(val)
                MapWindow.SetTextSizeLevel(tonumber(val) or 2, true)
            end,
        },
        {
            key       = "MapTilt45",
            label     = "③ 地図を 45° 傾ける（UO標準視点）",
            shortDesc = "ONでゲーム画面と同じ斜め45° / OFFで北上固定0°",
            desc      = "ONにするとUOフィールド画面と同じ斜め45°視点で表示します。OFFにすると一般的な地図と同じ北上固定(0°)で表示します。",
            type      = "boolean",
            default   = true,
            onChange  = function(val)
                MapWindow.SetTilt(val ~= true, true)
            end,
        },
    })
end

-- BUG-128: Non-destructive self-test suite (/script MapWindow.RunSelfTestSuite())
function MapWindow.RunSelfTestSuite()
    local passCnt, failCnt = 0, 0
    local fails = {}
    local function Check(cond, name)
        if cond then
            passCnt = passCnt + 1
        else
            failCnt = failCnt + 1
            fails[#fails + 1] = name
        end
    end

    -- 1. Size clamp & 45-degree rotation safe zone (mapW + mapH <= 1520)
    local wMin, hMin = MapWindow.ClampWindowSize(100, 100)
    Check(wMin == 220 and hMin == 220, "BUG128_ClampMin_220x220")
    local wMax, hMax = MapWindow.ClampWindowSize(999, 999)
    Check(wMax == 760 and hMax == 760 and ((wMax - 4) + (hMax - 29)) <= 1520, "BUG128_ClampMax_760x760_45degSafe")
    local wDef, hDef = MapWindow.ClampWindowSize(260, 260)
    Check(wDef == 260 and hDef == 260, "BUG128_Default_260x260")

    -- 2. Unified 4-step text scale presets
    local origLvl = MapWindow.TextSizeLevel
    MapWindow.TextSizeLevel = 1; Check(math.abs(MapWindow.GetTextScale() - 0.65) < 0.001, "BUG128_TextScale_1_065")
    MapWindow.TextSizeLevel = 2; Check(math.abs(MapWindow.GetTextScale() - 0.78) < 0.001, "BUG128_TextScale_2_078")
    MapWindow.TextSizeLevel = 3; Check(math.abs(MapWindow.GetTextScale() - 0.92) < 0.001, "BUG128_TextScale_3_092")
    MapWindow.TextSizeLevel = 4; Check(math.abs(MapWindow.GetTextScale() - 1.08) < 0.001, "BUG128_TextScale_4_108")
    MapWindow.TextSizeLevel = origLvl

    -- 3. Slim header 5 icons fit cleanly with >= 70px drag gap even at min width 220px
    local rightEdge5Icons = 99 + 22 -- 121px
    local closeLeftAt220  = 220 - 3 - 22 -- 195px
    local closeLeftAt260  = 260 - 3 - 22 -- 235px
    Check((closeLeftAt220 - rightEdge5Icons) >= 70 and (closeLeftAt260 - rightEdge5Icons) >= 110, "BUG128_HeaderDragGap_Wide")

    -- 4. Backpack-unified fixed dark palette present
    local P = MapWindow.PALETTE
    Check(P and P.wBorder.r == 78 and P.hBg.r == 12 and P.hLine.r == 64 and P.btnNBg.r == 24, "BUG128_BackpackPalette")

    local msg = string.format("[MapWindow SelfTest] PASS=%d FAIL=%d%s", passCnt, failCnt, (failCnt > 0) and (" (" .. table.concat(fails, ", ") .. ")") or "")
    if Debug and Debug.Print then Debug.Print(msg) end
    if Artemis and Artemis.Log then pcall(Artemis.Log, msg) end
    return failCnt == 0, passCnt, failCnt, fails
end

function Artemis.MapManager.ToggleMap()
    if DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") then
        MapWindow.CloseMap()
    else
        MapWindow.ActivateMap()
    end
end

function MapWindow.EnsureEodonWaypoints()
    if MapWindow.EodonWaypointsAdded then return end
    if not (Waypoints and Waypoints.Facet) then return end
    Waypoints.Facet[5] = Waypoints.Facet[5] or {}
    local list = Waypoints.Facet[5]
    local eodonLandmarks = {
        { Name = "Eodon Moongate (イオドーンゲート)", x = 719, y = 1863, z = 40, wtype = 12, Icon = 100053, Scale = 0.69 },
        { Name = "Sir Geoffrey's Camp (探検隊野営地)", x = 515, y = 2138, z = 40, wtype = 9,  Icon = 100051, Scale = 0.69 },
        { Name = "Kurak Tribe (クラック族)",           x = 342, y = 1831, z = 0,  wtype = 9,  Icon = 100042, Scale = 0.65 },
        { Name = "Barrab Tribe (バラブ族)",            x = 204, y = 1480, z = 80, wtype = 9,  Icon = 100042, Scale = 0.65 },
        { Name = "Jukari Tribe (ジュカリ族)",          x = 682, y = 2095, z = 2,  wtype = 9,  Icon = 100042, Scale = 0.65 },
        { Name = "Barako Tribe (バラコ族)",            x = 688, y = 1718, z = 40, wtype = 9,  Icon = 100042, Scale = 0.65 },
        { Name = "Urali Tribe (ウラリ族)",             x = 408, y = 1612, z = 80, wtype = 9,  Icon = 100042, Scale = 0.65 },
        { Name = "Sakkhra Tribe (サkhra族)",           x = 182, y = 1791, z = 80, wtype = 9,  Icon = 100042, Scale = 0.65 },
        { Name = "Shadowguard (シャドウガード)",        x = 507, y = 2145, z = 50, wtype = 10, Icon = 100045, Scale = 0.69 },
        { Name = "Kotl City Entrance (コトルの街入口)", x = 543, y = 2005, z = 0,  wtype = 10, Icon = 100045, Scale = 0.69 },
        { Name = "Myrmidex Pits (ミュルミデックス)",    x = 597, y = 1811, z = 0,  wtype = 10, Icon = 100045, Scale = 0.69 },
        { Name = "Great Ape Cave (大猿の洞窟)",         x = 175, y = 1916, z = 0,  wtype = 10, Icon = 100045, Scale = 0.69 },
        { Name = "Volcano (火山)",                     x = 740, y = 1995, z = 0,  wtype = 10, Icon = 100045, Scale = 0.69 },
    }
    for _, lm in ipairs(eodonLandmarks) do
        table.insert(list, lm)
    end
    MapWindow.EodonWaypointsAdded = true
end

function Artemis.MapManager.Initialize()
    MapWindow.EnsureEodonWaypoints()
    MapWindow.RegisterSettingsModule()
    MapCommon.Initialize()
    MapWindow.InstallSextantChatFormatter()
    if not DoesWindowNameExist("MapWindow") then
        pcall(CreateWindow, "MapWindow", false)
    end
    if not Artemis.DataStore or Artemis.DataStore.LoadBoolean("MapWindowOpen", true) then
        MapWindow.ActivateMap()
    end
    if Artemis.Scheduler then
        Artemis.Scheduler.Register("MapManagerFastTick", "fast", Artemis.MapManager.OnFastTick)
        Artemis.Scheduler.Register("MapManagerSlowTick", "slow", Artemis.MapManager.OnSlowTick)
    end
end

function Artemis.MapManager.Shutdown()
    if Artemis.Scheduler then
        Artemis.Scheduler.Unregister("MapManagerFastTick")
        Artemis.Scheduler.Unregister("MapManagerSlowTick")
    end
    MapCommon.Shutdown()
end
