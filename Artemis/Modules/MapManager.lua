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
MapWindow.SizeMode          = "Std" -- "Mini", "Std", "Wide"
MapWindow.PreMiniMode       = "Wide"
MapWindow.ClickThrough      = false
MapWindow.OverlayAlpha      = 0.45
MapWindow.AutoWarShrink     = false
MapWindow.WarShrinkType     = "mini" -- "mini" or "ghost"
MapWindow.InWarOverride     = false
MapWindow.PreWarSizeMode    = nil
MapWindow.PreWarClickThru   = nil
MapWindow.ShowPinLabels     = true

-- Unified Menu Font Scale across all Map Windows & Menus
MapWindow.MENU_FONT_SCALE   = 0.78

-- Size Presets (Internal dimensions stay within C++ 1100x1100 radar_texture safe zone)
MapWindow.WINDOW_WIDTH_MAX  = 760
MapWindow.WINDOW_HEIGHT_MAX = 756
MapWindow.SizePresets = {
    Mini = { w = 260, h = 260, headerH = 28, footerH = 20, scale = 1.00 },
    Std  = { w = 580, h = 560, headerH = 78, footerH = 28, scale = 1.00 },
    Wide = { w = 760, h = 756, headerH = 78, footerH = 28, scale = 1.00 },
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

-- Navigation Target & Auto Death Corpse Record
MapWindow.NavTarget = nil      -- { x, y, facet, area, name }
MapWindow.DeathLocation = nil  -- { x, y, facet, area, name, time }
MapWindow.WasPlayerDead = false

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

function MapCommon.ConvertToXYMinutes(latVal, longVal, latDir, longDir, facet, area)
    local sectCenterX, sectCenterY = MapCommon.GetSextantCenterByArea(facet, area)
    local minutesX = (longVal - math.floor(longVal)) * 100
    local minutesY = (latVal - math.floor(latVal)) * 100
    local ylat  = math.floor(latVal)
    local xlong = math.floor(longVal)
    local absLat  = ylat + (minutesY / 60)
    local absLong = xlong + (minutesX / 60)

    if latDir == L"N" or latDir == "N" then absLat = 360 - absLat end
    if longDir == L"W" or longDir == "W" then absLong = 360 - absLong end

    local x = sectCenterX + ((absLong * MapCommon.sextantMaximumX) / 360)
    local y = sectCenterY + ((absLat * MapCommon.sextantMaximumY) / 360)
    if x < 0 then x = x + MapCommon.sextantMaximumX end
    if x >= MapCommon.sextantMaximumX then x = x - MapCommon.sextantMaximumX end
    if y < 0 then y = y + MapCommon.sextantMaximumY end
    if y >= MapCommon.sextantMaximumY then y = y - MapCommon.sextantMaximumY end
    return math.floor(x + 0.5), math.floor(y + 0.5)
end

function MapWindow.ComputeDirectionAndDistance(x1, y1, x2, y2)
    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
    local dist = math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
    if dist <= 1 then
        return "●", "到着", 0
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
    return d.arrow, d.name, dist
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
        local iconId  = tonumber(info.iconId) or 100022
        local scale   = tonumber(info.scale) or 0.75
        local iconTex, tx, ty = nil, 0, 0
        if GetIconData then
            iconTex, tx, ty = GetIconData(iconId)
        end
        local iw, ih = 20, 20
        if UOGetTextureSize then
            local tw, th = UOGetTextureSize("icon" .. tostring(iconId))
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

    -- 3. Pin Text Label
    local lblWin = winName .. "Label"
    if DoesWindowNameExist(lblWin) then
        local showLabel = (info.alwaysLabel == true) or (MapWindow.ShowPinLabels and MapWindow.SizeMode ~= "Mini")
        if showLabel and info.labelW and info.labelW ~= L"" then
            LabelSetText(lblWin, info.labelW)
            local c = info.labelColor or { r = 240, g = 246, b = 255 }
            LabelSetTextColor(lblWin, c.r, c.g, c.b)
            WindowSetScale(lblWin, 0.78 * (InterfaceCore and InterfaceCore.scale or 1.0))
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
                pIcon = WindowData.WaypointDisplay.displayTypes.ATLAS[MapCommon.WaypointPlayerType].iconId or 100022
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
                navMatchedPin = { x = dx, y = dy, nameW = W("💀死亡地点"), isCustom = false, id = -2 }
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
                labelW      = matchedNav and L"" or W("💀死亡地点"),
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
    for wpId = 1, wpCount do
        local wtype, wflags, wname, wfacet, wx, wy, wz = UOGetWaypointInfo(wpId)
        if wname and wx and wy and wtype ~= 10 then
            local parsed = MapCommon.GetWPDataFromString(wname, wtype, wfacet, facet, area)
            if parsed and parsed.wasMojibake and wtype == 15 and not MapWindow.RepairedWpIds[wpId] then
                MapWindow.RepairedWpIds[wpId] = true
                mojibakeToRepair = { id = wpId, x = wx, y = wy, facet = wfacet or facet, nameW = parsed.name }
            end
            if parsed and MapWindow.IsPointVisibleOnMap(wx, wy, facet, area) then
                local iconId = parsed.icon
                if not iconId and WindowData.WaypointDisplay and WindowData.WaypointDisplay.displayTypes and WindowData.WaypointDisplay.displayTypes.ATLAS and WindowData.WaypointDisplay.displayTypes.ATLAS[wtype] then
                    iconId = WindowData.WaypointDisplay.displayTypes.ATLAS[wtype].iconId
                end
                if wtype == 2 then iconId = 100114 end
                if wtype == 4 then iconId = 100122 end
                iconId = tonumber(iconId) or 100022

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
                            MapWindow.NavTarget.name = S(lblW)
                        end
                    end

                    local isCustomPin = (wtype == 15) or (iconId == 100089)
                    poolIdx = poolIdx + 1
                    MapWindow.RenderPinAt(poolIdx, {
                        id          = wpId,
                        isCustom    = (wtype == 15),
                        x           = wx,
                        y           = wy,
                        facet       = wfacet or facet,
                        type        = wtype,
                        iconId      = iconId,
                        customTex   = isCustomPin and "ui_icon_map_pin" or nil,
                        customTexW  = isCustomPin and 64 or nil,
                        customTexH  = isCustomPin and 64 or nil,
                        dispW       = isCustomPin and 20 or nil,
                        dispH       = isCustomPin and 20 or nil,
                        scale       = parsed.scale or 0.75,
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

    -- Also refresh Secondary Dual-Map if open
    if DoesWindowNameExist("ArtemisSubMapWindow") and WindowGetShowing("ArtemisSubMapWindow") then
        MapWindow.UpdateSubMapPins()
    end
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
    end
end

function MapWindow.ApplyWindowChromeAndLayout()
    local win = "MapWindow"
    if not DoesWindowNameExist(win) then return end

    local preset  = MapWindow.SizePresets[MapWindow.SizeMode] or MapWindow.SizePresets.Std
    local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local fScale  = MapWindow.MENU_FONT_SCALE or 0.78
    -- IMPORTANT: Call WindowSetScale on the parent window FIRST so it does not overwrite child label scales!
    WindowSetScale(win, (preset.scale or 1.0) * uiScale)

    local w, h = WindowGetDimensions(win)
    local isMini  = (MapWindow.SizeMode == "Mini") or (w < 360)
    local headerH = isMini and 28 or 78
    local footerH = isMini and 20 or 28

    -- Restore TitleLbl & Overlay HUD label scales after parent WindowSetScale
    if DoesWindowNameExist(win .. "TitleLbl") then
        WindowSetDimensions(win .. "TitleLbl", math.floor(32 / fScale + 0.5), math.floor(18 / fScale + 0.5))
        WindowSetScale(win .. "TitleLbl", fScale * uiScale)
    end
    for _, hudLbl in ipairs({ "MapWindowCoordsText", "MapWindowPlayerCoordsText", "MapWindowNavText" }) do
        if DoesWindowNameExist(hudLbl) then
            WindowSetScale(hudLbl, fScale * uiScale)
        end
    end

    -- Style Window Frame
    local alphaMult = MapWindow.ClickThrough and MapWindow.OverlayAlpha or 1.0
    if DoesWindowNameExist(win .. "Border") then
        if MapWindow.ClickThrough then
            WindowSetTintColor(win .. "Border", 56, 189, 248)
            WindowSetAlpha(win .. "Border", 0.35)
        else
            WindowSetTintColor(win .. "Border", 52, 72, 104)
            WindowSetAlpha(win .. "Border", 0.96)
        end
    end
    if DoesWindowNameExist(win .. "Bg") then
        WindowSetTintColor(win .. "Bg", 10, 14, 22)
        WindowSetAlpha(win .. "Bg", MapWindow.ClickThrough and 0.15 or 0.94)
    end
    if DoesWindowNameExist(win .. "HeaderBg") then
        WindowSetDimensions(win .. "HeaderBg", w - 2, headerH)
        WindowSetTintColor(win .. "HeaderBg", 16, 23, 36)
        WindowSetAlpha(win .. "HeaderBg", 0.96)
    end
    if DoesWindowNameExist(win .. "Accent") then
        WindowSetDimensions(win .. "Accent", w - 2, 2)
        if MapWindow.ClickThrough then
            WindowSetTintColor(win .. "Accent", 56, 235, 180)
        else
            local fInfo = MapWindow.FacetNames[MapWindow.CurrentFacet] or MapWindow.FacetNames[0]
            WindowSetTintColor(win .. "Accent", fInfo.color.r, fInfo.color.g, fInfo.color.b)
        end
        WindowSetAlpha(win .. "Accent", 1.0)
    end

    -- Show/Hide Row 2 (Facets + Area) & Row 3 (Category Filters) & Footer Buttons based on Mini vs Std/Wide
    local showFullControls = not isMini
    if MapWindow.Row2Controls then
        for _, cname in ipairs(MapWindow.Row2Controls) do
            if DoesWindowNameExist(cname) then WindowSetShowing(cname, showFullControls) end
        end
    end
    if MapWindow.Row3Controls then
        for _, cname in ipairs(MapWindow.Row3Controls) do
            if DoesWindowNameExist(cname) then WindowSetShowing(cname, showFullControls) end
        end
    end
    if MapWindow.FooterControls then
        for _, cname in ipairs(MapWindow.FooterControls) do
            if DoesWindowNameExist(cname) then WindowSetShowing(cname, showFullControls) end
        end
    end
    if MapWindow.TopExtraControls then
        local showExtraTop = (w >= 398)
        for _, cname in ipairs(MapWindow.TopExtraControls) do
            if DoesWindowNameExist(cname) then WindowSetShowing(cname, showExtraTop) end
        end
    end

    -- Sync Row 1 Button Scales (Icon buttons preserve hidden labels)
    for _, r1Btn in ipairs({
        win .. "BtnSizeMini", win .. "BtnSizeStd", win .. "BtnSizeWide",
        win .. "BtnHome", win .. "BtnClickThru", win .. "BtnFollow", win .. "BtnClose",
    }) do
        MapWindow.SyncButtonFontScale(r1Btn)
    end
    if MapWindow.TopExtraControls then
        for _, cname in ipairs(MapWindow.TopExtraControls) do
            MapWindow.SyncButtonFontScale(cname)
        end
    end
    if MapWindow.Row2Controls then
        for _, cname in ipairs(MapWindow.Row2Controls) do
            MapWindow.SyncButtonFontScale(cname)
        end
    end
    if MapWindow.Row3Controls then
        for _, cname in ipairs(MapWindow.Row3Controls) do
            MapWindow.SyncButtonFontScale(cname)
        end
    end

    -- Position Close [X] button at top-right
    if DoesWindowNameExist(win .. "BtnClose") then
        WindowClearAnchors(win .. "BtnClose")
        WindowAddAnchor(win .. "BtnClose", "topright", win, "topright", -4, 3)
    end

    -- Position 2-Row Selector Block (< [1段目: エリア(ファセット)] > at y=28 and < [2段目: 各場所(デシート等)] > at y=53)
    -- and dynamically layout the 4 Bottom Footer Buttons so their labels never clip!
    if showFullControls then
        local stepBtnW = (w >= 650) and 24 or 22
        local selBtnW  = (w >= 650) and 172 or 146
        local blockW   = stepBtnW * 2 + selBtnW + 4
        local rightX   = math.max(360, w - 6 - blockW)

        local function LayoutArrowSelectorRow(prevName, selName, nextName, rowY)
            if DoesWindowNameExist(prevName) then
                MapWindow.SyncButtonFontScale(prevName, stepBtnW, 22)
                WindowClearAnchors(prevName)
                WindowAddAnchor(prevName, "topleft", win, "topleft", rightX, rowY)
            end
            if DoesWindowNameExist(selName) then
                MapWindow.SyncButtonFontScale(selName, selBtnW, 22)
                WindowClearAnchors(selName)
                WindowAddAnchor(selName, "topleft", win, "topleft", rightX + stepBtnW + 2, rowY)
            end
            if DoesWindowNameExist(nextName) then
                MapWindow.SyncButtonFontScale(nextName, stepBtnW, 22)
                WindowClearAnchors(nextName)
                WindowAddAnchor(nextName, "topleft", win, "topleft", rightX + stepBtnW + 2 + selBtnW + 2, rowY)
            end
        end

        -- 1段目 (y = 28): エリア（ファセット）矢印選択
        LayoutArrowSelectorRow(win .. "BtnFacetPrev", win .. "BtnFacetSelect", win .. "BtnFacetNext", 28)
        -- 2段目 (y = 53): 各場所（ワールド・デシート等）矢印選択
        LayoutArrowSelectorRow(win .. "BtnAreaPrev",  win .. "BtnAreaSelect",  win .. "BtnAreaNext",  53)

        -- Bottom Footer Menu: Evenly distribute the 4 buttons across (w - 28) leaving room for the resize grip
        if MapWindow.FooterControls and #MapWindow.FooterControls == 4 then
            local availW = math.max(480, w - 28)
            local gap    = 4
            local fbW    = math.floor((availW - gap * 3) / 4)
            local fx     = 6
            for _, bName in ipairs(MapWindow.FooterControls) do
                if DoesWindowNameExist(bName) then
                    MapWindow.SyncButtonFontScale(bName, fbW, 22)
                    WindowClearAnchors(bName)
                    WindowAddAnchor(bName, "bottomleft", win, "bottomleft", fx, -3)
                end
                fx = fx + fbW + gap
            end
        end
    end

    -- Resize & Anchor MaskWindow "Map" inside the safe active area of the 1100x1100 MapImage
    local mapW = math.max(120, math.min(748, w - 12))
    local mapH = math.max(100, math.min(652, h - headerH - footerH - 4))
    if DoesWindowNameExist("Map") then
        WindowClearAnchors("Map")
        WindowAddAnchor("Map", "topleft", win, "topleft", 6, headerH + 2)
        WindowSetDimensions("Map", mapW, mapH)
        WindowSetHandleInput("Map", not MapWindow.ClickThrough)
    end
    if DoesWindowNameExist("MapImage") then
        WindowSetDimensions("MapImage", 1100, 1100)
        WindowSetAlpha("MapImage", alphaMult)
        WindowSetHandleInput("MapImage", not MapWindow.ClickThrough)
    end
    if DoesWindowNameExist("MapCompass") then
        local cSize = isMini and 38 or 58
        WindowSetDimensions("MapCompass", cSize, cSize)
        WindowSetAlpha("MapCompass", alphaMult * 0.90)
    end

    MapWindow.RefreshControlButtonStates()
end

MapWindow._IconBtnStateCache = MapWindow._IconBtnStateCache or {}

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

    UI.UpdateIconButton(btnName, {
        style   = styleChanged and style or nil,
        icon    = iconChanged and iconTex or nil,
        tooltip = tipChanged and tooltipText or nil,
    })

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
    local UI = Artemis.UI

    local curSizeName = "中 (標準サイズ 580x560)"
    if MapWindow.SizeMode == "Mini" then
        curSizeName = "小 (ミニレーダー 260x260)"
    elseif MapWindow.SizeMode == "Wide" then
        curSizeName = "大 (大画面ワイド 760x756)"
    end

    -- 1. Size Preset Icon Buttons: [小] [中] [大]
    MapWindow.ApplyIconButtonState(
        win .. "BtnSizeMini",
        (MapWindow.SizeMode == "Mini") and "primary" or "default",
        "ui_icon_map_size_mini",
        string.format(
            "【マップサイズ：小 (ミニレーダー)】\n現在のサイズ: %s\n・260x260 のコンパクトなミニレーダー表示に縮小します。\n・ヘッダーバーのダブルクリックでもワンタッチで切替できます。",
            (MapWindow.SizeMode == "Mini") and "選択中 (260x260)" or curSizeName
        )
    )
    MapWindow.ApplyIconButtonState(
        win .. "BtnSizeStd",
        (MapWindow.SizeMode == "Std") and "primary" or "default",
        "ui_icon_map_size_std",
        string.format(
            "【マップサイズ：中 (標準ウィンドウ)】\n現在のサイズ: %s\n・580x560 の標準サイズに切り替えます。\n・エリア切替・ピン種別フィルター・下部ナビメニューを表示します。",
            (MapWindow.SizeMode == "Std") and "選択中 (580x560)" or curSizeName
        )
    )
    MapWindow.ApplyIconButtonState(
        win .. "BtnSizeWide",
        (MapWindow.SizeMode == "Wide") and "primary" or "default",
        "ui_icon_map_size_wide",
        string.format(
            "【マップサイズ：大 (大画面ワイド)】\n現在のサイズ: %s\n・760x756 の大画面ワイドマップに拡大します。\n・広範囲の地形・ダンジョン構造・パーティ位置の確認に最適です。",
            (MapWindow.SizeMode == "Wide") and "選択中 (760x756)" or curSizeName
        )
    )

    -- 2. Home / Click-Through / Follow / Tilt Icon Buttons
    MapWindow.ApplyIconButtonState(
        win .. "BtnHome",
        "primary",
        "ui_icon_map_home",
        "【現在地へ戻る (ホームジャンプ)】\n・他のファセットやダンジョンを閲覧していても、自分が今いるファセット・エリアの現在地中心へ1クリックで復帰します。"
    )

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

    MapWindow.ApplyIconButtonState(
        win .. "BtnFollow",
        MapWindow.CenterOnPlayer and "success" or "default",
        "ui_icon_map_follow",
        string.format(
            "【自キャラ自動追従 (Center on Player)】\n現在の状態: %s\n・クリックで移動やリコール・ゲート通過に合わせたマップ中心の自動追従を ON / OFF します。\n・マップをドラッグして別の場所を見ると自動で OFF になります。",
            MapWindow.CenterOnPlayer and "ON (自キャラを中心に自動追従中)" or "OFF (手動スクロール・自由閲覧中)"
        )
    )

    MapWindow.ApplyIconButtonState(
        win .. "BtnTilt",
        MapWindow.Tilt and "primary" or "default",
        MapWindow.Tilt and "ui_icon_map_tilt_0" or "ui_icon_map_tilt_45",
        string.format(
            "【マップ回転角度の切替 (斜め45° ⇔ 北上0°)】\n現在の角度: %s\n・クリックでUOのフィールド画面と同じ「斜め45°表示」と、一般的な地図と同じ「北が真上(0°)の表示」を切り替えます。",
            MapWindow.Tilt and "北上固定 0° (真上が北の地図向き)" or "斜め 45° (UOゲーム画面と同じクォータービュー向き)"
        )
    )

    -- 3. Dual Map / War Auto-Shrink / Landmark Search / Zoom / Close Icon Buttons
    local dualOpen = DoesWindowNameExist("ArtemisSubMapWindow") and WindowGetShowing("ArtemisSubMapWindow")
    MapWindow.ApplyIconButtonState(
        win .. "BtnDualMap",
        dualOpen and "success" or "default",
        "ui_icon_map_dual",
        string.format(
            "【第2マップ表示 (2窓連動＆第2地点スワップ)】\n現在の状態: %s\n・メインマップとは別に「広域(0.5x) / 拡大(1.8x) / ブリタニア全土アトラス」を同時表示する第2マップウィンドウを開閉します。\n・記憶した第2監視地点との1クリックスワップにも対応します。",
            dualOpen and "第2マップを表示中" or "非表示"
        )
    )

    local warActionLabel = (MapWindow.WarShrinkType == "ghost") and "自動でクリックスルー透過ON" or "自動でミニサイズ(小)へ縮小"
    MapWindow.ApplyIconButtonState(
        win .. "BtnWarShrink",
        MapWindow.AutoWarShrink and "success" or "default",
        "ui_icon_map_war",
        string.format(
            "【戦時モード自動縮小・自動透過】\n現在の状態: %s (戦時動作: %s)\n・左クリック: 戦闘態勢 (WARモード) 突入時にマップを自動で邪魔にならない状態へ切り替え、平和時に元へ戻す機能を ON / OFF します。\n・右クリック: 戦闘時の動作（ミニサイズ縮小 / クリックスルー透過）を選択します。",
            MapWindow.AutoWarShrink and "ON" or "OFF",
            warActionLabel
        )
    )

    local searchOpen = DoesWindowNameExist("ArtemisMapSearchWindow") and WindowGetShowing("ArtemisMapSearchWindow")
    MapWindow.ApplyIconButtonState(
        win .. "BtnSearch",
        searchOpen and "success" or "primary",
        "ui_icon_map_search",
        string.format(
            "【ランドマーク・施設・ピン検索＆ジャンプ】\n現在の状態: %s\n・街・ダンジョン・徳の神殿・ムーンゲート・登録済みカスタムピンをキーワードや種別タブで素早く検索し、1クリックで地図表示＆★目的地ナビを設定できます。",
            searchOpen and "検索ウィンドウを表示中" or "非表示"
        )
    )

    local zInfo = MapCommon.ZoomLevel and MapCommon.ZoomLevel[MapCommon.ActiveView or MapCommon.MAP_MODE_NAME]
    local zText = zInfo and string.format(" (現在値: %.2f)", tonumber(zInfo.Current) or 0) or ""
    MapWindow.ApplyIconButtonState(
        win .. "BtnZoomIn",
        "default",
        "ui_icon_map_zoom_in",
        "【ズームイン (地図を拡大)】" .. zText .. "\n・マップの表示倍率を1段階拡大して詳細を表示します。\n・マップ上でのマウスホイール上回転でも拡大できます。"
    )
    MapWindow.ApplyIconButtonState(
        win .. "BtnZoomOut",
        "default",
        "ui_icon_map_zoom_out",
        "【ズームアウト (地図を縮小)】" .. zText .. "\n・マップの表示倍率を1段階縮小して周囲を広く俯瞰します。\n・マップ上でのマウスホイール下回転でも縮小できます。"
    )
    MapWindow.ApplyIconButtonState(
        win .. "BtnClose",
        "danger",
        "ui_icon_sysmon_close",
        "【ワールドマップを閉じる】\n・ワールドマップウィンドウを閉じます。\n・画面上部コントロールバーの [Map] ボタンまたはショートカットキーからいつでも再表示できます。"
    )

    -- [地図選択] Button State
    if DoesWindowNameExist(win .. "BtnOpenGrid") then
        local gridOpen = DoesWindowNameExist("ArtemisAreaGridWindow") and WindowGetShowing("ArtemisAreaGridWindow")
        UI.SetButtonStyle(win .. "BtnOpenGrid", gridOpen and "success" or "primary", "地図選択")
    end

    -- 1段目: Current Facet (エリア: フェルッカ..テルマー..イオドーン) Name Button
    if DoesWindowNameExist(win .. "BtnFacetSelect") then
        local uiFacet = MapWindow.GetUiFacet(MapWindow.CurrentFacet, MapWindow.CurrentArea)
        local fInfo   = MapWindow.FacetNames[uiFacet] or MapWindow.FacetNames[0]
        UI.SetButtonStyle(win .. "BtnFacetSelect", "primary", fInfo.short)
    end

    -- 2段目: Current Area/Dungeon (デシート等の各場所) Name Button
    if DoesWindowNameExist(win .. "BtnAreaSelect" .. "Label") then
        local areaW = MapWindow.GetAreaName(MapWindow.CurrentFacet, MapWindow.CurrentArea)
        LabelSetText(win .. "BtnAreaSelect" .. "Label", areaW)
    end

    -- Pin Filter Buttons
    for _, cat in ipairs(MapWindow.FilterCategories) do
        local cBtn = win .. "BtnCat_" .. cat.key
        if DoesWindowNameExist(cBtn) then
            local on = (MapWindow.CategoryEnabled[cat.key] ~= false)
            UI.SetButtonStyle(cBtn, on and "primary" or "default", cat.label)
        end
    end
    if DoesWindowNameExist(win .. "BtnPinLabels") then
        UI.SetButtonStyle(win .. "BtnPinLabels", MapWindow.ShowPinLabels and "success" or "default", "ピン名")
    end

    -- Clear Nav Button
    if DoesWindowNameExist(win .. "BtnClearNav") then
        UI.SetButtonStyle(win .. "BtnClearNav", MapWindow.NavTarget and "warning" or "default", MapWindow.NavTarget and "★ナビ解除" or "★ナビ無")
        if UI.Buttons and UI.Buttons[win .. "BtnClearNav"] then
            if MapWindow.NavTarget then
                UI.Buttons[win .. "BtnClearNav"].tooltip = string.format(
                    "【目的地ナビ解除】\n現在の目的地: ★ %s (%d, %d)\n・クリックで★目的地への方向・距離ナビゲーションを解除します。",
                    tostring(MapWindow.NavTarget.name or "指定地点"),
                    tonumber(MapWindow.NavTarget.x) or 0,
                    tonumber(MapWindow.NavTarget.y) or 0
                )
            else
                UI.Buttons[win .. "BtnClearNav"].tooltip = "【目的地ナビゲーション】\n現在の状態: 未設定\n・マップ上の任意の場所やピンを右クリック（または検索画面から選択）すると、★目的地への方角と残り距離ナビを表示できます。"
            end
        end
    end
end

function MapWindow.SetSizeMode(mode, saveSetting)
    local preset = MapWindow.SizePresets[mode]
    if not preset then return end
    if mode ~= "Mini" then
        MapWindow.PreMiniMode = mode
    end
    MapWindow.SizeMode = mode
    if saveSetting ~= false and Artemis.DataStore then
        Artemis.DataStore.SaveString("MapSizeMode", mode)
    end
    if DoesWindowNameExist("MapWindow") then
        WindowSetDimensions("MapWindow", preset.w, preset.h)
        MapWindow.ApplyWindowChromeAndLayout()
        MapCommon.ForcedUpdate = true
        MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    end
end

function MapWindow.OnHeaderDblClk()
    if MapWindow.SizeMode == "Mini" then
        MapWindow.SetSizeMode(MapWindow.PreMiniMode or "Wide", true)
    else
        MapWindow.SetSizeMode("Mini", true)
    end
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
    MapCommon.ForcedUpdate = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    MapWindow.RefreshControlButtonStates()
end

function MapWindow.ClearNavTarget()
    MapWindow.NavTarget = nil
    if DoesWindowNameExist("MapWindowNavText") then
        LabelSetText("MapWindowNavText", L"")
    end
    MapCommon.ForcedUpdate = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
    MapWindow.RefreshControlButtonStates()
end

----------------------------------------------------------------
-- 6. Build Interactive Header & Footer Controls on MapWindow
----------------------------------------------------------------
function MapWindow.BuildControls()
    local win = "MapWindow"
    local UI  = Artemis.UI
    if not DoesWindowNameExist(win) or not UI or MapWindow.ControlsBuilt then return end
    MapWindow.ControlsBuilt = true

    local fScale = MapWindow.MENU_FONT_SCALE or 0.78

    MapWindow.Row2Controls     = {}
    MapWindow.Row3Controls     = {}
    MapWindow.FooterControls   = {}
    MapWindow.TopExtraControls = {}

    -- Row 1 (y = 3, Compact 3D Icon Toolbar with State-Aware Tooltips):
    UI.CreateLabel(win, win .. "TitleLbl", {
        text      = "MAP",
        x         = 7,
        y         = 5,
        width     = 32,
        height    = 18,
        fontScale = fScale,
        wordWrap  = false,
        color     = { r = 56, g = 189, b = 248 },
    })

    -- Group 1: Size Preset 3D Icon Buttons [小] [中] [大] (x = 40..116, Always visible even in Mini 260x260)
    UI.CreateIconButton(win, win .. "BtnSizeMini", {
        icon     = "ui_icon_map_size_mini",
        x        = 40,
        y        = 3,
        width    = 24,
        height   = 21,
        iconSize = 17,
        tooltip  = "【マップサイズ：小 (ミニレーダー)】\n・260x260 のコンパクトなミニレーダー表示に縮小します。\n・ヘッダーバーのダブルクリックでも切替できます。",
        onClick  = function() MapWindow.SetSizeMode("Mini", true) end,
    })
    UI.CreateIconButton(win, win .. "BtnSizeStd", {
        icon     = "ui_icon_map_size_std",
        x        = 66,
        y        = 3,
        width    = 24,
        height   = 21,
        iconSize = 17,
        tooltip  = "【マップサイズ：中 (標準ウィンドウ)】\n・580x560 の標準サイズに切り替えます。",
        onClick  = function() MapWindow.SetSizeMode("Std", true) end,
    })
    UI.CreateIconButton(win, win .. "BtnSizeWide", {
        icon     = "ui_icon_map_size_wide",
        x        = 92,
        y        = 3,
        width    = 24,
        height   = 21,
        iconSize = 17,
        tooltip  = "【マップサイズ：大 (大画面ワイド)】\n・760x756 の大画面ワイドマップに拡大します。",
        onClick  = function() MapWindow.SetSizeMode("Wide", true) end,
    })

    UI.CreateDivider(win, win .. "HdrSep1", {
        x      = 119,
        y      = 6,
        width  = 1,
        height = 15,
        color  = { r = 68, g = 88, b = 118, a = 0.85 },
    })

    -- Group 2 (Core): [現在地] [貫通] [追従] (x = 123..199, Always visible even in Mini 260x260 without overlapping [X]!)
    UI.CreateIconButton(win, win .. "BtnHome", {
        icon     = "ui_icon_map_home",
        x        = 123,
        y        = 3,
        width    = 24,
        height   = 21,
        iconSize = 17,
        style    = "primary",
        tooltip  = "【現在地へ戻る (ホームジャンプ)】\n・自分が今いるファセット・エリアの現在地中心へ1クリックで復帰します。",
        onClick  = function() MapWindow.JumpToPlayerHome() end,
    })

    UI.CreateIconButton(win, win .. "BtnClickThru", {
        icon     = "ui_icon_map_clickthru",
        x        = 149,
        y        = 3,
        width    = 24,
        height   = 21,
        iconSize = 17,
        tooltip  = "【クリックスルー＆半透明オーバーレイ】\n・左クリック: クリックスルー（マウス貫通＆半透明オーバーレイ）モードを ON / OFF\n・右クリック: 貫通時の不透明度 (30% / 45% / 65% / 80%) を選択",
        onClick  = function() MapWindow.ToggleClickThrough() end,
        onRClick = function()
            if not ContextMenu then return end
            ContextMenu.CleanUp()
            for _, pct in ipairs({ 30, 45, 65, 80 }) do
                local val = pct / 100.0
                local mark = (math.abs((MapWindow.OverlayAlpha or 0.45) - val) < 0.03) and "★ " or "   "
                ContextMenu.CreateLuaContextMenuItemWithString(W(mark .. string.format("貫通時の不透明度: %d%%", pct)), 0, "alpha_" .. pct, val, false)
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

    UI.CreateIconButton(win, win .. "BtnFollow", {
        icon     = "ui_icon_map_follow",
        x        = 175,
        y        = 3,
        width    = 24,
        height   = 21,
        iconSize = 17,
        style    = MapWindow.CenterOnPlayer and "success" or "default",
        tooltip  = "【自キャラ自動追従 (Center on Player)】\n・移動に合わせてマップ中心を自キャラに自動追従させる機能を ON / OFF します。",
        onClick  = function()
            MapWindow.CenterOnPlayer = not MapWindow.CenterOnPlayer
            if UORadarSetCenterOnPlayer then pcall(UORadarSetCenterOnPlayer, MapWindow.CenterOnPlayer) end
            if MapWindow.CenterOnPlayer then MapWindow.JumpToPlayerHome() else MapWindow.RefreshControlButtonStates() end
        end,
    })

    -- Extra Top Row Controls (Shown when width >= 398: [斜45°/北上0°] | [2窓] [戦時] [検索] | [+] [-])
    local sep2 = UI.CreateDivider(win, win .. "HdrSep2", {
        x      = 228,
        y      = 6,
        width  = 1,
        height = 15,
        color  = { r = 68, g = 88, b = 118, a = 0.85 },
    })
    local sep3 = UI.CreateDivider(win, win .. "HdrSep3", {
        x      = 311,
        y      = 6,
        width  = 1,
        height = 15,
        color  = { r = 68, g = 88, b = 118, a = 0.85 },
    })
    table.insert(MapWindow.TopExtraControls, sep2)
    table.insert(MapWindow.TopExtraControls, sep3)

    local extraTop = {
        { id = "BtnTilt", icon = MapWindow.Tilt and "ui_icon_map_tilt_0" or "ui_icon_map_tilt_45", x = 201, style = MapWindow.Tilt and "primary" or "default",
          tip = "【マップ回転角度の切替 (斜め45° ⇔ 北上0°)】\n・マップ角度を 北上固定 (0°) ⇔ 斜め (45°) で切り替えます。",
          fn = function()
              MapWindow.Tilt = not MapWindow.Tilt
              if Artemis.DataStore then Artemis.DataStore.SaveBoolean("MapWindowTilt", MapWindow.Tilt) end
              if UOSetRadarRotation then pcall(UOSetRadarRotation, MapWindow.Tilt and 0 or MapWindow.Rotation) end
              MapWindow.UpdateMap()
              MapWindow.RefreshControlButtonStates()
          end },
        { id = "BtnDualMap", icon = "ui_icon_map_dual", x = 232, style = "default",
          tip = "【第2マップ表示 (2窓連動＆第2地点スワップ)】\n・第2マップ（広域・拡大・ブリタニア全土図＆第2監視カメラ切替ウィンドウ）を同時表示します。",
          fn = function()
              MapWindow.ToggleSubMapWindow()
          end },
        { id = "BtnWarShrink", icon = "ui_icon_map_war", x = 258, style = MapWindow.AutoWarShrink and "success" or "default",
          tip = "【戦時モード自動縮小・自動透過】\n・左クリック: 戦闘中(WARモード)に自動で縮小/透過する機能を ON / OFF\n・右クリック: 戦時動作（ミニサイズ縮小 / クリックスルー透過）を選択",
          fn = function()
              MapWindow.AutoWarShrink = not MapWindow.AutoWarShrink
              if Artemis.DataStore then Artemis.DataStore.SaveBoolean("MapAutoWarShrink", MapWindow.AutoWarShrink) end
              MapWindow.RefreshControlButtonStates()
          end,
          rfn = function()
              if not ContextMenu then return end
              ContextMenu.CleanUp()
              local mMark = (MapWindow.WarShrinkType == "mini") and "★ " or "   "
              local gMark = (MapWindow.WarShrinkType == "ghost") and "★ " or "   "
              ContextMenu.CreateLuaContextMenuItemWithString(W(mMark .. "戦闘時: 自動で Mini サイズへ縮小"), 0, "war_mini", "mini", false)
              ContextMenu.CreateLuaContextMenuItemWithString(W(gMark .. "戦闘時: 自動で クリックスルー透過ON"), 0, "war_ghost", "ghost", false)
              ContextMenu.ActivateLuaContextMenu(function(code, param)
                  if param == "mini" or param == "ghost" then
                      MapWindow.WarShrinkType = param
                      if Artemis.DataStore then Artemis.DataStore.SaveString("MapWarShrinkType", param) end
                      MapWindow.AutoWarShrink = true
                      MapWindow.RefreshControlButtonStates()
                  end
              end)
          end },
        { id = "BtnSearch", icon = "ui_icon_map_search", x = 284, style = "primary",
          tip = "【ランドマーク・施設・ピン検索＆ジャンプ】\n・街・ダンジョン・神殿・ムーンゲート・カスタムピンの検索＆ジャンプ画面を開閉します。",
          fn = function()
              MapWindow.ToggleSearchWindow()
          end },
        { id = "BtnZoomIn", icon = "ui_icon_map_zoom_in", x = 315, style = "default",
          tip = "【ズームイン (地図を拡大)】\n・マップ表示を1段階拡大します。",
          fn = function() MapCommon.AdjustZoom(-1) end },
        { id = "BtnZoomOut", icon = "ui_icon_map_zoom_out", x = 341, style = "default",
          tip = "【ズームアウト (地図を縮小)】\n・マップ表示を1段階縮小します。",
          fn = function() MapCommon.AdjustZoom(1) end },
    }
    for _, b in ipairs(extraTop) do
        UI.CreateIconButton(win, win .. b.id, {
            icon     = b.icon,
            x        = b.x,
            y        = 3,
            width    = 24,
            height   = 21,
            iconSize = 17,
            style    = b.style or "default",
            tooltip  = b.tip,
            onClick  = b.fn,
            onRClick = b.rfn,
        })
        table.insert(MapWindow.TopExtraControls, win .. b.id)
    end

    -- [X] 3D Close Icon Button
    UI.CreateIconButton(win, win .. "BtnClose", {
        icon     = "ui_icon_sysmon_close",
        x        = 552,
        y        = 3,
        width    = 24,
        height   = 21,
        iconSize = 16,
        style    = "danger",
        tooltip  = "【ワールドマップを閉じる】\n・ワールドマップウィンドウを閉じます。",
        onClick  = function() MapWindow.CloseMap() end,
    })

    -- Row 2 (y = 28):
    -- Left: [地図選択] (Opens Area Grid Window) + [ピン名] + [★ナビ無]
    -- Right (1段目): [<] [エリア(ファセット): トランメル等] [>]
    local openGridBtn = win .. "BtnOpenGrid"
    UI.CreateButton(win, openGridBtn, {
        text      = "地図選択",
        x         = 6,
        y         = 28,
        width     = 88,
        height    = 22,
        fontScale = fScale,
        style     = "primary",
        tooltip   = "エリア・ダンジョン選択ウィンドウ（一覧パネル）を開閉します",
        onClick   = function() MapWindow.OpenAreaPopupMenu() end,
        onRClick  = function() MapWindow.OpenAreaPopupMenu() end,
    })
    table.insert(MapWindow.Row2Controls, openGridBtn)

    local lblBtn = win .. "BtnPinLabels"
    UI.CreateButton(win, lblBtn, {
        text      = "ピン名",
        x         = 98,
        y         = 28,
        width     = 58,
        height    = 22,
        fontScale = fScale,
        style     = "success",
        tooltip   = "マップ上のピン名ラベルの常時表示をON/OFFします",
        onClick   = function()
            MapWindow.ShowPinLabels = not MapWindow.ShowPinLabels
            if Artemis.DataStore then Artemis.DataStore.SaveBoolean("MapShowPinLabels", MapWindow.ShowPinLabels) end
            MapWindow.RefreshControlButtonStates()
            MapCommon.ForcedUpdate = true
            MapCommon.UpdateWaypoints(MapCommon.ActiveView)
        end,
    })
    table.insert(MapWindow.Row2Controls, lblBtn)

    local navClearBtn = win .. "BtnClearNav"
    UI.CreateButton(win, navClearBtn, {
        text      = "★ナビ無",
        x         = 160,
        y         = 28,
        width     = 84,
        height    = 22,
        fontScale = fScale,
        style     = "default",
        tooltip   = "設定中の★目的地ナビを解除します（マップ上を右クリックで任意の地点を★目的地に設定可能）",
        onClick   = function() MapWindow.ClearNavTarget() end,
    })
    table.insert(MapWindow.Row2Controls, navClearBtn)

    -- 1段目 (y = 28 Right): Facet (エリア) Arrow Selector [<] [トランメル] [>]
    local facetPrevBtn = win .. "BtnFacetPrev"
    local facetSelBtn  = win .. "BtnFacetSelect"
    local facetNextBtn = win .. "BtnFacetNext"

    UI.CreateButton(win, facetPrevBtn, {
        text      = "<",
        x         = 380,
        y         = 28,
        width     = 22,
        height    = 22,
        fontScale = fScale,
        tooltip   = "前のエリア（ファセット）へ切り替え",
        onClick   = function() MapWindow.StepFacet(-1) end,
    })
    UI.CreateButton(win, facetSelBtn, {
        text      = "トランメル",
        x         = 404,
        y         = 28,
        width     = 146,
        height    = 22,
        fontScale = fScale,
        style     = "primary",
        tooltip   = "現在のエリア（ファセット）名です。クリックで地図選択ウィンドウを開きます",
        onClick   = function() MapWindow.OpenAreaPopupMenu() end,
        onRClick  = function() MapWindow.OpenAreaPopupMenu() end,
    })
    UI.CreateButton(win, facetNextBtn, {
        text      = ">",
        x         = 552,
        y         = 28,
        width     = 22,
        height    = 22,
        fontScale = fScale,
        tooltip   = "次のエリア（ファセット）へ切り替え",
        onClick   = function() MapWindow.StepFacet(1) end,
    })
    table.insert(MapWindow.Row2Controls, facetPrevBtn)
    table.insert(MapWindow.Row2Controls, facetSelBtn)
    table.insert(MapWindow.Row2Controls, facetNextBtn)

    -- Row 3 (y = 53):
    -- Left: 1-Click Pin Category Filter Bar [街][ダンジョン][ゲート][神殿][施設][カスタム]
    -- Right (2段目): [<] [各場所: ワールド / デシート等] [>]
    local cx = 6
    local catWidths = { city = 42, dungeon = 74, gate = 52, shrine = 44, shop = 44, custom = 62 }
    for _, cat in ipairs(MapWindow.FilterCategories) do
        local cBtn = win .. "BtnCat_" .. cat.key
        local cKey = cat.key
        local cw   = catWidths[cKey] or 52
        UI.CreateButton(win, cBtn, {
            text      = cat.label,
            x         = cx,
            y         = 53,
            width     = cw,
            height    = 22,
            fontScale = fScale,
            style     = MapWindow.CategoryEnabled[cKey] and "primary" or "default",
            tooltip   = cat.tooltip,
            onClick   = function()
                MapWindow.CategoryEnabled[cKey] = not MapWindow.CategoryEnabled[cKey]
                MapWindow.RefreshControlButtonStates()
                MapCommon.ForcedUpdate = true
                MapCommon.UpdateWaypoints(MapCommon.ActiveView)
            end,
        })
        cx = cx + cw + 3
        table.insert(MapWindow.Row3Controls, cBtn)
    end

    -- 2段目 (y = 53 Right): Place/Dungeon (デシートなどの各場所) Arrow Selector [<] [ワールド / デシート] [>]
    local prevBtn = win .. "BtnAreaPrev"
    local selBtn  = win .. "BtnAreaSelect"
    local nextBtn = win .. "BtnAreaNext"

    UI.CreateButton(win, prevBtn, {
        text      = "<",
        x         = 380,
        y         = 53,
        width     = 22,
        height    = 22,
        fontScale = fScale,
        tooltip   = "前の場所（ダンジョン・エリア）へ切り替え",
        onClick   = function() MapWindow.StepArea(-1) end,
    })
    UI.CreateButton(win, selBtn, {
        text      = "ワールド",
        x         = 404,
        y         = 53,
        width     = 146,
        height    = 22,
        fontScale = fScale,
        style     = "primary",
        tooltip   = "現在の場所（ワールド／デシート等）です。クリックで地図選択ウィンドウを開きます",
        onClick   = function() MapWindow.OpenAreaPopupMenu() end,
        onRClick  = function() MapWindow.OpenAreaPopupMenu() end,
    })
    UI.CreateButton(win, nextBtn, {
        text      = ">",
        x       = 552,
        y         = 53,
        width     = 22,
        height    = 22,
        fontScale = fScale,
        tooltip   = "次の場所（ダンジョン・エリア）へ切り替え",
        onClick   = function() MapWindow.StepArea(1) end,
    })
    table.insert(MapWindow.Row3Controls, prevBtn)
    table.insert(MapWindow.Row3Controls, selBtn)
    table.insert(MapWindow.Row3Controls, nextBtn)

    -- Footer Bar Controls (Anchored to bottomleft of MapWindow): [座標チャット共有] [座標指定/ピン追加] [◆第2地点を記憶] [★第2地点と入替]
    local footerDefs = {
        { id = "BtnShareCoord", text = "座標チャット共有",  x = 6,   w = 135, style = "default", tip = "現在地（または★目的地）の座標と六分儀度分秒をチャット入力欄へ挿入します", fn = function()
            MapWindow.ShareCoordinatesToChat()
        end },
        { id = "BtnCoordJump",  text = "座標指定/ピン追加", x = 145, w = 135, style = "primary", tip = "X, Y 座標や六分儀座標を入力してジャンプ、またはカスタムピンを登録します", fn = function()
            MapWindow.OpenCoordDialog()
        end },
        { id = "BtnSaveCam2",   text = "◆第2地点を記憶",   x = 284, w = 135, style = "default", tip = "現在マップに表示している場所を「第2監視地点」として記憶します", fn = function()
            MapWindow.SaveCurrentAsBookmarkCamera()
        end },
        { id = "BtnSwapCam2",   text = "★第2地点と入替",   x = 423, w = 135, style = "default", tip = "現在地と記憶した「第2監視地点」をワンクリックで交互に切り替えます", fn = function()
            MapWindow.SwapWithBookmarkCamera()
        end },
    }
    for _, fb in ipairs(footerDefs) do
        local bName = win .. fb.id
        UI.CreateButton(win, bName, {
            text      = fb.text,
            x         = fb.x,
            y         = 534,
            width     = fb.w,
            height    = 22,
            fontScale = fScale,
            style     = fb.style,
            tooltip   = fb.tip,
            onClick   = fb.fn,
        })
        WindowClearAnchors(bName)
        WindowAddAnchor(bName, "bottomleft", win, "bottomleft", fb.x, -3)
        table.insert(MapWindow.FooterControls, bName)
    end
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

function MapWindow.OpenCoordDialog(initX, initY, initFacet)
    local px = initX or (WindowData.PlayerLocation and WindowData.PlayerLocation.x) or 1496
    local py = initY or (WindowData.PlayerLocation and WindowData.PlayerLocation.y) or 1628
    local pf = initFacet or MapWindow.CurrentFacet or 0

    if not DoesWindowNameExist("RenameWindow") then
        pcall(CreateWindow, "RenameWindow", false)
    end
    if not RenameWindow or not RenameWindow.Create or not DoesWindowNameExist("RenameWindow") then
        MapWindow.SetNavTarget(px, py, pf, string.format("地点(%d,%d)", px, py))
        return
    end

    RenameWindow.Create({
        title        = W("座標指定ジャンプ ＆ カスタムピン登録"),
        subtitle     = W("「X, Y」または「X, Y, ピン名」の形式で入力してください:"),
        text         = W(string.format("%d, %d, カスタム地点", px, py)),
        id           = pf,
        callfunction = function(facetId, wtext)
            if not wtext or wtext == L"" then return end
            local inputStr = S(wtext)
            if not inputStr or inputStr == "" then return end
            local parts = {}
            for token in string.gmatch(inputStr, "[^,]+") do
                table.insert(parts, (string.gsub(token, "^%s*(.-)%s*$", "%1")))
            end
            local nx = tonumber(parts[1])
            local ny = tonumber(parts[2])
            local pName = parts[3] or string.format("Pin(%d,%d)", nx or 0, ny or 0)
            if nx and ny then
                MapWindow.JumpToLocation(nx, ny, facetId or pf, nil, pName)
                if parts[3] and UOCreateUserWaypoint then
                    local fullW = W(pName) .. L"_ICON_100089_SCALE_0.8"
                    pcall(UOCreateUserWaypoint, MapCommon.WaypointCustomType, nx, ny, facetId or pf, fullW)
                    MapCommon.ForcedUpdate = true
                    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
                end
            end
        end,
    })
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
    pcall(RegisterWindowData, WindowData.PlayerLocation.Type, 0)
    pcall(RegisterWindowData, WindowData.Radar.Type, 0)
    pcall(RegisterWindowData, WindowData.WaypointDisplay.Type, 0)
    pcall(RegisterWindowData, WindowData.WaypointList.Type, 0)

    WindowRegisterEventHandler("MapWindow", WindowData.Radar.Event, "MapWindow.UpdateMap")
    WindowRegisterEventHandler("MapWindow", WindowData.WaypointList.Event, "MapWindow.UpdateWaypoints")

    if Artemis.DataStore then
        MapWindow.Tilt          = Artemis.DataStore.LoadBoolean("MapWindowTilt", false)
        MapWindow.SizeMode      = Artemis.DataStore.LoadString("MapSizeMode", "Std")
        MapWindow.AutoWarShrink = Artemis.DataStore.LoadBoolean("MapAutoWarShrink", false)
        MapWindow.WarShrinkType = Artemis.DataStore.LoadString("MapWarShrinkType", "mini")
        MapWindow.ShowPinLabels = Artemis.DataStore.LoadBoolean("MapShowPinLabels", true)
        MapWindow.OverlayAlpha  = Artemis.DataStore.LoadNumber("MapOverlayAlpha", 0.45)
        local savedZoom         = Artemis.DataStore.LoadNumber("MapZoom", -0.5)
        MapCommon.ZoomLevel[MapCommon.MAP_MODE_NAME].Current = savedZoom
    end

    MapWindow.CurrentFacet = (WindowData.PlayerLocation and WindowData.PlayerLocation.facet) or 0
    MapWindow.CurrentArea  = 0

    MapWindow.BuildControls()
    if WindowUtils and WindowUtils.RestoreWindowPosition then
        pcall(WindowUtils.RestoreWindowPosition, "MapWindow", false)
    end
    MapWindow.SetSizeMode(MapWindow.SizeMode, false)
    if UORadarSetWindowSize then
        pcall(UORadarSetWindowSize, 1100, 1100, true, MapWindow.CenterOnPlayer)
    end
    if UOSetRadarRotation then
        pcall(UOSetRadarRotation, MapWindow.Tilt and 0 or MapWindow.Rotation)
    end
end

function MapWindow.Shutdown()
    if WindowUtils and WindowUtils.SaveWindowPosition then
        pcall(WindowUtils.SaveWindowPosition, "MapWindow")
    end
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
    if WindowUtils and WindowUtils.SaveWindowPosition then
        pcall(WindowUtils.SaveWindowPosition, "MapWindow")
    end
end

function MapWindow.OnSetMoving(isMoving)
    if not isMoving and WindowUtils and WindowUtils.SaveWindowPosition then
        pcall(WindowUtils.SaveWindowPosition, "MapWindow")
    end
end

function MapWindow.OnWindowRButtonUp()
    -- Right-clicking the header bar toggles Click-Through or closes if not on Map
end

function MapWindow.OnResizeBegin()
    if WindowUtils and WindowUtils.BeginResize then
        WindowUtils.BeginResize("MapWindow", "topleft", 220, 220, false, MapWindow.OnResizeEnd)
    end
end

function MapWindow.OnResizeEnd()
    local w, h = WindowGetDimensions("MapWindow")
    if w > MapWindow.WINDOW_WIDTH_MAX then w = MapWindow.WINDOW_WIDTH_MAX end
    if h > MapWindow.WINDOW_HEIGHT_MAX then h = MapWindow.WINDOW_HEIGHT_MAX end
    WindowSetDimensions("MapWindow", w, h)

    if w < 320 and h < 320 then
        MapWindow.SizeMode = "Mini"
    elseif w >= 660 or h >= 700 then
        MapWindow.SizeMode = "Wide"
    else
        MapWindow.SizeMode = "Std"
    end
    MapWindow.ApplyWindowChromeAndLayout()
    MapCommon.ForcedUpdate = true
    MapCommon.UpdateWaypoints(MapCommon.ActiveView)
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
        if area == 0 then
            if newCenterX >= MapCommon.sextantMaximumX - 50 then newCenterX = MapCommon.sextantMaximumX - 50 end
            if newCenterX <= 50 then newCenterX = 50 end
            if newCenterY >= MapCommon.sextantMaximumY - 50 then newCenterY = MapCommon.sextantMaximumY - 50 end
            if newCenterY <= 50 then newCenterY = 50 end
        else
            if newCenterX >= 7670 - 50 then newCenterX = 7670 - 50 end
            if newCenterX <= 0 then newCenterX = MapCommon.sextantMaximumX end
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

    ContextMenu.CleanUp()
    ContextMenu.CreateLuaContextMenuItemWithString(W(string.format("★ここを目的地ナビに設定 (%d, %d)", wx, wy)), 0, "set_nav", { x = wx, y = wy, facet = facet }, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W(string.format("＋ここにカスタムピンを追加 (%d, %d)", wx, wy)), 0, "add_pin", { x = wx, y = wy, facet = facet }, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("📌この表示位置を「第2監視地点」に記憶"), 0, "save_bm", { x = wx, y = wy, facet = facet }, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("現在地へ戻る (自キャラ追従ON)"), 0, "go_home", nil, false)
    if MapWindow.NavTarget then
        ContextMenu.CreateLuaContextMenuItemWithString(W("★目的地ナビを解除"), 0, "clear_nav", nil, false)
    end

    ContextMenu.ActivateLuaContextMenu(function(code, p)
        if code == "set_nav" and p then
            MapWindow.SetNavTarget(p.x, p.y, p.facet, string.format("地点(%d,%d)", p.x, p.y))
        elseif code == "add_pin" and p then
            MapWindow.OpenCoordDialog(p.x, p.y, p.facet)
        elseif code == "save_bm" then
            MapWindow.SaveCurrentAsBookmarkCamera()
        elseif code == "go_home" then
            MapWindow.JumpToPlayerHome()
        elseif code == "clear_nav" then
            MapWindow.ClearNavTarget()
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
    ContextMenu.ActivateLuaContextMenu(function(code, p)
        if not p then return end
        if code == "nav" then
            MapWindow.SetNavTarget(p.x, p.y, p.facet, nameStr)
        elseif code == "clear_nav" then
            MapWindow.ClearNavTarget()
        elseif code == "center" then
            MapWindow.JumpToLocation(p.x, p.y, p.facet, MapWindow.CurrentArea)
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
            LabelSetText("MapWindowCoordsText", W(string.format("カーソル: %d, %d\n%s", wx, wy, sext)))
        end
    elseif DoesWindowNameExist("MapWindowCoordsText") then
        LabelSetText("MapWindowCoordsText", W(""))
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
    local ps = WindowData and WindowData.PlayerStatus
    local pl = WindowData and WindowData.PlayerLocation
    if ps and pl then
        local curHp = tonumber(ps.CurrentHealth) or 100
        local isDead = (curHp <= 0) or (IsPlayerDead and IsPlayerDead() == true)
        if isDead and not MapWindow.WasPlayerDead then
            MapWindow.WasPlayerDead = true
            if pl.x and pl.y and (pl.x > 0 or pl.y > 0) then
                MapWindow.DeathLocation = {
                    x     = pl.x,
                    y     = pl.y,
                    facet = pl.facet or 0,
                }
                MapWindow.SetNavTarget(pl.x, pl.y, pl.facet or 0, "💀死亡地点")
            end
        elseif not isDead and MapWindow.WasPlayerDead then
            MapWindow.WasPlayerDead = false
        end

        -- 2. Combat Auto-Shrink / Auto-Ghost Mode in WAR Mode
        if MapWindow.AutoWarShrink and DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") then
            local inWar = (ps.InWarMode == true) or (ps.InWarMode == 1)
            if inWar and not MapWindow.InWarOverride then
                MapWindow.InWarOverride = true
                if MapWindow.WarShrinkType == "ghost" then
                    MapWindow.PreWarClickThru = MapWindow.ClickThrough
                    if not MapWindow.ClickThrough then
                        MapWindow.ClickThrough = true
                        MapWindow.ApplyWindowChromeAndLayout()
                    end
                else
                    MapWindow.PreWarSizeMode = MapWindow.SizeMode
                    if MapWindow.SizeMode ~= "Mini" then
                        MapWindow.SetSizeMode("Mini", false)
                    end
                end
            elseif (not inWar) and MapWindow.InWarOverride then
                MapWindow.InWarOverride = false
                if MapWindow.WarShrinkType == "ghost" then
                    if MapWindow.PreWarClickThru ~= nil then
                        MapWindow.ClickThrough = MapWindow.PreWarClickThru
                        MapWindow.PreWarClickThru = nil
                        MapWindow.ApplyWindowChromeAndLayout()
                    end
                else
                    if MapWindow.PreWarSizeMode and MapWindow.PreWarSizeMode ~= MapWindow.SizeMode then
                        MapWindow.SetSizeMode(MapWindow.PreWarSizeMode, false)
                    end
                    MapWindow.PreWarSizeMode = nil
                end
            end
        end
    end

    -- 3. Update ★ Navigation Banner & Player Coordinates Label
    if DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") and pl and pl.x and pl.y then
        if DoesWindowNameExist("MapWindowPlayerCoordsText") then
            local sext = MapCommon.FormatSextantAscii(pl.x, pl.y, pl.facet or 0)
            if MapWindow.SizeMode == "Mini" then
                LabelSetText("MapWindowPlayerCoordsText", W(string.format("%d, %d", pl.x, pl.y)))
            else
                LabelSetText("MapWindowPlayerCoordsText", W(string.format("現在地: %d, %d (Z:%d)\n%s", pl.x, pl.y, pl.z or 0, sext)))
            end
        end

        if DoesWindowNameExist("MapWindowNavText") then
            if MapWindow.NavTarget then
                if (pl.facet or 0) ~= MapWindow.NavTarget.facet then
                    local fInfo = MapWindow.FacetNames[MapWindow.NavTarget.facet] or MapWindow.FacetNames[0]
                    LabelSetText("MapWindowNavText", W(string.format("★%s: 別ファセット [%s] (%d, %d)",
                        MapWindow.NavTarget.name, fInfo.short, MapWindow.NavTarget.x, MapWindow.NavTarget.y)))
                else
                    local arrow, dirName, dist = MapWindow.ComputeDirectionAndDistance(pl.x, pl.y, MapWindow.NavTarget.x, MapWindow.NavTarget.y)
                    if dist <= 5 then
                        LabelSetText("MapWindowNavText", W(string.format("★%s: ● 目的地周辺に到着! (%d歩)", MapWindow.NavTarget.name, dist)))
                    else
                        LabelSetText("MapWindowNavText", W(string.format("★%s: %s %s 残り %d タイル",
                            MapWindow.NavTarget.name, arrow, dirName, dist)))
                    end
                end
            else
                LabelSetText("MapWindowNavText", L"")
            end
        end
    end
end

function Artemis.MapManager.OnSlowTick()
    if DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") then
        MapCommon.UpdateWaypoints(MapCommon.ActiveView)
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

    if Artemis.UI then
        local w, _ = WindowGetDimensions(windowName)
        Artemis.UI.CreateLabel(windowName, windowName .. "TitleLbl", {
            text      = "宝の地図 / 航路図 (Map)",
            x         = 10,
            y         = 7,
            width     = 180,
            fontScale = 0.80,
            wordWrap  = false,
            color     = { r = 255, g = 215, b = 90 },
        })
        Artemis.UI.CreateButton(windowName, windowName .. "BtnOpenWorldMap", {
            text    = "ワールドマップ併用",
            x       = math.max(120, (w or 300) - 146),
            y       = 5,
            width   = 114,
            height  = 22,
            style   = "primary",
            tooltip = "ワールドマップを横に開いて2つのマップを同時に見比べます",
            onClick = function()
                MapWindow.ActivateMap()
            end,
        })
        Artemis.UI.CreateIconButton(windowName, windowName .. "BtnClose", {
            icon     = "ui_icon_sysmon_close",
            x        = math.max(240, (w or 300) - 28),
            y        = 5,
            width    = 22,
            height   = 22,
            iconSize = 16,
            style    = "danger",
            tooltip  = "【宝の地図・海図を閉じる】\n・この地図ウィンドウを閉じます。",
            onClick  = function() DestroyWindow(windowName) end,
        })
    end

    LabelSetText(windowName .. "PlotToggle", GetStringFromTid(CourseMapWindow.TID.PlotCourse))
    LabelSetText(windowName .. "ClearCourse", GetStringFromTid(CourseMapWindow.TID.ClearCourse))
    WindowSetShowing(windowName .. "ClearCourse", false)

    pcall(RegisterWindowData, WindowData.ItemProperties.Type, mapId)
    CourseMapWindow.isTmap[mapId] = false
    if WindowData.ItemProperties[mapId] and WindowData.ItemProperties[mapId].PropertiesTids then
        CourseMapWindow.isTmap[mapId] = CourseMapWindow.TreasureMaps[WindowData.ItemProperties[mapId].PropertiesTids[1]] or false
    end
    pcall(UnregisterWindowData, WindowData.ItemProperties.Type, mapId)

    if CourseMapWindow.isTmap[mapId] then
        WindowSetShowing(windowName .. "PlotToggle", false)
        WindowSetShowing(windowName .. "ClearCourse", false)
    end

    local scale = WindowGetScale(windowName) or 1.0
    WindowSetScale(windowName, scale * CourseMapWindow.WINDOWSCALE)
    if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnCourseMapOpened then
        pcall(Artemis.TreasureHuntNavi.OnCourseMapOpened, mapId)
    end
end

function CourseMapWindow.Shutdown()
    local mapId = WindowGetId(SystemData.ActiveWindow.name)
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
            key       = "AutoWarShrink",
            label     = "② 戦闘中（WARモード）の自動ミニ化／透過",
            shortDesc = "WAR突入時に自動で[小:Mini]または[貫通]へ切替",
            desc      = "戦闘モード（WAR）に入った際、広いマップが視界やクリックを邪魔しないよう自動で縮小または半透明クリックスルー化し、PEACE復帰で元のサイズに戻します。",
            type      = "boolean",
            default   = false,
            onChange  = function(val)
                MapWindow.AutoWarShrink = (val == true)
                if Artemis.DataStore then
                    Artemis.DataStore.SaveBoolean("MapAutoWarShrink", MapWindow.AutoWarShrink)
                end
                MapWindow.RefreshControlButtonStates()
            end,
        },
    })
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
    if not DoesWindowNameExist("MapWindow") then
        pcall(CreateWindow, "MapWindow", false)
    end
    if Artemis.DataStore and Artemis.DataStore.LoadBoolean("MapWindowOpen", false) then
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
