----------------------------------------------------------------
-- Artemis Module: ContainerManager.lua
-- 4-Mode Per-Container Hybrid System + 2D Backpack Art Protection
--
-- Modes (stored independently per container Serial ID):
--   1. "SA_Grid"     : Modern flat dark frame + 5-col Grid sockets
--   2. "2D_Grid"     : Classic 2D Container Gump + transparent Grid
--   3. "2D_Freeform" : Classic 2D Container Gump + 1-dot Freeform (Art)
--   4. "List"        : Modern flat dark frame + scrollable Item List
--
-- Features:
--   - Art Bag Lock ([Lock:ON]): Locks bag to 2D_Freeform & blocks accidental drags
--   - Cross-UI Persistence : Syncs UIVariables & ContainerViewModes with Cepa
--   - ActionGate Auto-Loot : One-click [Loot] & R-Click fast loot on corpses
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ContainerManager = Artemis.ContainerManager or {}

ContainerWindow = ContainerWindow or {}
ContainerWindow.OpenContainers  = ContainerWindow.OpenContainers  or {}
ContainerWindow.RegisteredItems = ContainerWindow.RegisteredItems or {}
ContainerWindow.ViewModes       = ContainerWindow.ViewModes       or {} -- C++ engine view mode ("Grid" | "Freeform" | "List")
ContainerWindow.HybridModes     = ContainerWindow.HybridModes     or {} -- Artemis 3-mode ("SA_Grid" | "2D_Freeform" | "List")
ContainerWindow.ArtLocks        = ContainerWindow.ArtLocks        or {} -- [id] = boolean (Backpack display & 2D art coordinate lock)
ContainerWindow.SizeLocks       = ContainerWindow.SizeLocks       or {} -- [id] = boolean (Backpack window size / grid dimension lock)
ContainerWindow.PosLocks        = ContainerWindow.PosLocks        or {} -- [id] = boolean (Container window screen position pin lock)
ContainerWindow.RequestedArt    = ContainerWindow.RequestedArt    or {} -- [id] = texture
ContainerWindow.KnownItems      = ContainerWindow.KnownItems      or {} -- [containerId] = { [objectId] = true }
ContainerWindow.NewItems        = ContainerWindow.NewItems        or {} -- [objectId] = true (newly added while container is open)
ContainerWindow.HoveredSlot     = ContainerWindow.HoveredSlot     or nil -- { windowName, gridIndex, containerId }
ContainerWindow.SplitState      = ContainerWindow.SplitState      or {} -- [id] = 2-tier split state for Root Backpack
ContainerWindow.NormalGridState = ContainerWindow.NormalGridState or {} -- [id] = { startRow, lastOff }
ContainerWindow.ListScrollState = ContainerWindow.ListScrollState or {} -- [id] = { startRow, lastOff }

ContainerWindow.MAX_INVENTORY_SLOTS = 125
ContainerWindow.MAX_BANK_SLOTS      = 175
ContainerWindow.CHESS_GUMP          = 2330
ContainerWindow.BACKGAMMON_GUMP     = 2350
ContainerWindow.PLAGUE_BEAST_GUMP   = 10851
ContainerWindow.SUEDE_BACKPACK      = 30558
ContainerWindow.POLAR_BEAR_BACKPACK = 30560
ContainerWindow.GHOUL_SKIN_BACKPACK = 30562

ContainerWindow.PlayerBackpack = 0
ContainerWindow.PlayerBank     = 0
ContainerWindow.Cascade        = { Movement = { x = 0, y = 0 } }

ContainerWindow.Grid = {
    PaddingTop    = 65,
    PaddingLeft   = 8,
    PaddingBottom = 8,
    PaddingRight  = 18,
    SocketSize    = 44,
    Columns       = 5,
}

ContainerWindow.List = {
    PaddingTop    = 65,
    PaddingLeft   = 6,
    PaddingBottom = 8,
    PaddingRight  = 18,
    ItemHeight    = 46,
}

-- Fallback container item objectTypes by Gump ID (used when WindowData.ObjectInfo[id] is not yet loaded)
ContainerWindow.GumpToItemType = {
    [9]     = 8198, -- Coffin / Corpse
    [60]    = 3701, -- Backpack
    [40164] = 3701, -- Backpack variant
    [40165] = 3701, -- Backpack variant
    [30558] = 3701, -- Suede Backpack
    [30560] = 3701, -- Polar Bear Backpack
    [30562] = 3701, -- Ghoul Skin Backpack
    [61]    = 3702, -- Bag
    [62]    = 3703, -- Barrel / Keg
    [63]    = 2474, -- Basket
    [64]    = 3705, -- Small Basket / Pouch
    [65]    = 2475, -- Picnic Basket / Round Basket
    [40167] = 2475, -- Picnic Basket variant
    [66]    = 3708, -- Golden Metal Chest
    [67]    = 3709, -- Wooden Box
    [68]    = 3710, -- Crate
    [72]    = 3709, -- Drawer
    [73]    = 3708, -- Wooden Chest
    [74]    = 3708, -- Metal Chest
    [75]    = 3709, -- Strongbox
}

-- 2D Gump interior grid dock offsets (unscaled Gump coordinates; scaled by 1.85x in 2D_Grid mode)
ContainerWindow.LegacyGridOffsets = {
    [9]     = { x = 22, y = 78,  w = 148, h = 152, cols = 4 }, -- Coffin / Corpse
    [60]    = { x = 44, y = 60,  w = 166, h = 148, cols = 4 }, -- Backpack
    [40164] = { x = 44, y = 60,  w = 166, h = 148, cols = 4 }, -- Backpack variant
    [40165] = { x = 44, y = 60,  w = 166, h = 148, cols = 4 }, -- Backpack variant
    [30558] = { x = 44, y = 60,  w = 166, h = 148, cols = 4 }, -- Suede Backpack
    [30560] = { x = 44, y = 60,  w = 166, h = 148, cols = 4 }, -- Polar Bear Backpack
    [30562] = { x = 44, y = 60,  w = 166, h = 148, cols = 4 }, -- Ghoul Skin Backpack
    [61]    = { x = 30, y = 40,  w = 156, h = 140, cols = 4 }, -- Bag
    [62]    = { x = 32, y = 38,  w = 156, h = 140, cols = 4 }, -- Barrel / Keg
    [63]    = { x = 20, y = 38,  w = 162, h = 128, cols = 4 }, -- Basket
    [64]    = { x = 18, y = 46,  w = 156, h = 120, cols = 3 }, -- Small Basket / Pouch
    [65]    = { x = 32, y = 38,  w = 156, h = 132, cols = 4 }, -- Round Basket
    [40167] = { x = 32, y = 38,  w = 156, h = 132, cols = 4 }, -- Round Basket variant
    [66]    = { x = 20, y = 98,  w = 210, h = 126, cols = 5 }, -- Golden Metal Chest
    [67]    = { x = 20, y = 50,  w = 166, h = 120, cols = 4 }, -- Wooden Box
    [68]    = { x = 22, y = 26,  w = 166, h = 140, cols = 4 }, -- Crate
    [72]    = { x = 20, y = 26,  w = 162, h = 126, cols = 4 }, -- Drawer
    [73]    = { x = 20, y = 98,  w = 210, h = 126, cols = 5 }, -- Wooden Chest
    [74]    = { x = 20, y = 98,  w = 210, h = 126, cols = 5 }, -- Metal Chest
    [75]    = { x = 20, y = 50,  w = 166, h = 120, cols = 4 }, -- Strongbox
}

-- Always use Artemis.W (UTF-8 -> UTF-16 wstring converter)
local function W(str)
    if Artemis and Artemis.W then
        return Artemis.W(str)
    end
    return towstring(str or "")
end

----------------------------------------------------------------
-- 1. Global Actions Helper (Alt+I & ControlBar Backpack Toggle)
----------------------------------------------------------------
Actions = Actions or {}

function ContainerWindow.SetBackpackOpenState(isOpen)
    local bVal = (isOpen == true)
    if Interface then
        Interface.BackpackOpen = bVal
    end
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
        Artemis.DataStore.SaveBoolean("Artemis_BackpackOpen", bVal)
        Artemis.DataStore.SaveBoolean("BackpackOpen", bVal)
    end
end

function ContainerWindow.GetBackpackOpenState()
    if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
        local explicit = Artemis.DataStore.LoadBoolean("Artemis_BackpackOpen", nil)
        if explicit ~= nil then
            return (explicit == true)
        end
        ContainerWindow.SetBackpackOpenState(true)
        return true
    end
    return true
end

function Actions.ToggleInventoryWindow()
    if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        if not WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK] then
            RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BACKPACK)
        end
        local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        local objectId = (bpSlot and tonumber(bpSlot.objectId)) or 0
        if objectId == 0 and ContainerWindow.PlayerBackpack and ContainerWindow.PlayerBackpack ~= 0 then
            objectId = ContainerWindow.PlayerBackpack
        end
        if objectId and objectId ~= 0 then
            ContainerWindow.PlayerBackpack = objectId
            if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
                DragSlotDropObjectToObject(WindowData.PlayerStatus.PlayerId)
                return
            end
            local windowName = "ContainerWindow_" .. objectId
            if DoesWindowNameExist(windowName) and WindowGetShowing(windowName) then
                if ContainerWindow.PendingReopen then
                    ContainerWindow.PendingReopen[objectId] = nil
                end
                DestroyWindow(windowName)
                ContainerWindow.SetBackpackOpenState(false)
            else
                ContainerWindow.SetBackpackOpenState(true)
                UserActionUseItem(objectId, false)
            end
        end
    end
end

Artemis.ContainerManager.ToggleBackpack = Actions.ToggleInventoryWindow

----------------------------------------------------------------
-- 2. Per-Container Mode & Art Lock Persistence (Cross-UI Sync)
----------------------------------------------------------------
local function GetEngineModeForHybrid(hybridMode)
    if hybridMode == "2D_Freeform" then
        return "Freeform"
    elseif hybridMode == "List" then
        return "List"
    else
        return "Grid"
    end
end

local function GetHybridBadgeText(hybridMode)
    if hybridMode == "SA_Grid" then
        return "SA Grid"
    elseif hybridMode == "2D_Freeform" then
        return "2D Free"
    elseif hybridMode == "List" then
        return "List"
    end
    return "SA Grid"
end

function ContainerWindow.GetSharedVectorMode(id)
    if SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.ContainerViewModes then
        local cvm = SystemData.Settings.Interface.ContainerViewModes
        if cvm.Ids and cvm.ViewModes then
            for i, wid in ipairs(cvm.Ids) do
                if wid == id then
                    return cvm.ViewModes[i]
                end
            end
        end
    end
    return nil
end

function ContainerWindow.SetSharedVectorMode(id, engineMode)
    if not SystemData or not SystemData.Settings or not SystemData.Settings.Interface or not SystemData.Settings.Interface.ContainerViewModes then
        return
    end
    local cvm = SystemData.Settings.Interface.ContainerViewModes
    cvm.Ids       = cvm.Ids       or {}
    cvm.ViewModes = cvm.ViewModes or {}
    for i, wid in ipairs(cvm.Ids) do
        if wid == id then
            cvm.ViewModes[i] = engineMode
            return
        end
    end
    local idx = table.getn(cvm.ViewModes) + 1
    cvm.Ids[idx]       = id
    cvm.ViewModes[idx] = engineMode
end

function ContainerWindow.LoadContainerMode(id, gumpID, isCorpse)
    -- Ephemeral corpses/bones never persist per-object locks or custom view modes in UIVariables
    if isCorpse then
        ContainerWindow.PosLocks[id]  = false
        ContainerWindow.SizeLocks[id] = false
        ContainerWindow.ArtLocks[id]  = false
        local corpseMode = Artemis.DataStore.LoadString("Artemis_DefaultCorpseMode", "SA_Grid")
        if corpseMode ~= "SA_Grid" and corpseMode ~= "2D_Freeform" and corpseMode ~= "List" then
            corpseMode = "SA_Grid"
        end
        ContainerWindow.HybridModes[id] = corpseMode
        ContainerWindow.ViewModes[id]   = GetEngineModeForHybrid(corpseMode)
        return corpseMode
    end

    -- Load per-container Position Lock & Size Lock
    ContainerWindow.PosLocks[id]  = (Artemis.DataStore.LoadBoolean("Artemis_BagPosLock_" .. id, false) == true)
    ContainerWindow.SizeLocks[id] = (Artemis.DataStore.LoadBoolean("Artemis_BagSizeLock_" .. id, false) == true)

    -- Special game board gumps always use 2D_Freeform
    if gumpID == ContainerWindow.CHESS_GUMP or gumpID == ContainerWindow.BACKGAMMON_GUMP or gumpID == ContainerWindow.PLAGUE_BEAST_GUMP then
        ContainerWindow.ArtLocks[id]    = false
        ContainerWindow.HybridModes[id] = "2D_Freeform"
        ContainerWindow.ViewModes[id]   = "Freeform"
        return "2D_Freeform"
    end

    -- Check Art Bag Lock first
    local isArtLocked = Artemis.DataStore.LoadBoolean("Artemis_BagArtLock_" .. id, false)
    ContainerWindow.ArtLocks[id] = (isArtLocked == true)
    if ContainerWindow.ArtLocks[id] then
        ContainerWindow.HybridModes[id] = "2D_Freeform"
        ContainerWindow.ViewModes[id]   = "Freeform"
        ContainerWindow.SetSharedVectorMode(id, "Freeform")
        return "2D_Freeform"
    end

    -- Check saved per-container Artemis hybrid mode (migrate legacy 2D_Grid -> SA_Grid)
    local savedHybrid = Artemis.DataStore.LoadString("Artemis_BagMode_" .. id, "")
    if savedHybrid == "2D_Grid" then
        savedHybrid = "SA_Grid"
    end
    if savedHybrid == "SA_Grid" or savedHybrid == "2D_Freeform" or savedHybrid == "List" then
        ContainerWindow.HybridModes[id] = savedHybrid
        local engMode = GetEngineModeForHybrid(savedHybrid)
        ContainerWindow.ViewModes[id] = engMode
        ContainerWindow.SetSharedVectorMode(id, engMode)
        return savedHybrid
    end

    -- Check C++ / Cepa shared ContainerViewModes vector
    local sharedMode = ContainerWindow.GetSharedVectorMode(id)
    if sharedMode == "Freeform" then
        ContainerWindow.HybridModes[id] = "2D_Freeform"
        ContainerWindow.ViewModes[id]   = "Freeform"
        return "2D_Freeform"
    elseif sharedMode == "List" then
        ContainerWindow.HybridModes[id] = "List"
        ContainerWindow.ViewModes[id]   = "List"
        return "List"
    end

    -- Fallback to default mode (separate default for corpses vs normal bags)
    local defaultMode = Artemis.DataStore.LoadString("Artemis_DefaultBagMode", "SA_Grid")
    if defaultMode ~= "SA_Grid" and defaultMode ~= "2D_Freeform" and defaultMode ~= "List" then
        defaultMode = "SA_Grid"
    end

    ContainerWindow.HybridModes[id] = defaultMode
    ContainerWindow.ViewModes[id]   = GetEngineModeForHybrid(defaultMode)
    return defaultMode
end

function ContainerWindow.SaveContainerMode(id, hybridMode)
    ContainerWindow.HybridModes[id] = hybridMode
    local engMode = GetEngineModeForHybrid(hybridMode)
    ContainerWindow.ViewModes[id] = engMode

    local info = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    if info and info.isCorpse then
        Artemis.DataStore.SaveString("Artemis_DefaultCorpseMode", hybridMode)
        return
    end

    Artemis.DataStore.SaveString("Artemis_BagMode_" .. id, hybridMode)
    ContainerWindow.SetSharedVectorMode(id, engMode)
end

----------------------------------------------------------------
-- 3. Container Window Lifecycle (Initialize / Shutdown)
----------------------------------------------------------------
function ContainerWindow.EnsureObjectInfo(objectId, forceRefresh)
    if not objectId or objectId == 0 or not WindowData or not WindowData.ObjectInfo then
        return nil
    end
    if forceRefresh and WindowData.ObjectInfo[objectId] and UnregisterWindowData then
        local hadHotbarRef = (HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[objectId] ~= nil)
        for _ = 1, 8 do
            pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objectId)
            if not WindowData.ObjectInfo[objectId] then
                break
            end
        end
        if RegisterWindowData then
            pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
            if hadHotbarRef and WindowData.ObjectInfo[objectId] then
                pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
            end
        end
        if not WindowData.ObjectInfo[objectId] and UnregisterWindowData then
            pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objectId)
        end
        return WindowData.ObjectInfo[objectId]
    end
    if not WindowData.ObjectInfo[objectId] then
        if RegisterWindowData then
            pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
        end
        if not WindowData.ObjectInfo[objectId] and UnregisterWindowData then
            for _ = 1, 4 do
                pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objectId)
            end
            if RegisterWindowData then
                pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
            end
            if not WindowData.ObjectInfo[objectId] then
                pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objectId)
            end
        end
    end
    return WindowData.ObjectInfo[objectId]
end

function ContainerWindow.ForceRefreshObjectInfo(objectId)
    return ContainerWindow.EnsureObjectInfo(objectId, true)
end

function ContainerWindow.CanUnregisterObjectInfo(objectId, excludeContainerId)
    if not objectId or objectId == 0 then
        return false
    end
    if DragWindow and DragWindow.CurrentItem and DragWindow.CurrentItem.itemId == objectId then
        return false
    end
    if objectId ~= excludeContainerId and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[objectId] then
        return false
    end
    if TargetWindow and TargetWindow.HasTarget and TargetWindow.TargetId == objectId then
        return false
    end
    if HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[objectId] then
        return false
    end
    if PaperdollWindow and PaperdollWindow.RegisteredSlotObjects then
        for _, slots in pairs(PaperdollWindow.RegisteredSlotObjects) do
            if type(slots) == "table" then
                for _, eqId in pairs(slots) do
                    if eqId == objectId then
                        return false
                    end
                end
            elseif slots == objectId then
                return false
            end
        end
    end
    if ContainerWindow.RegisteredItems then
        for cid, items in pairs(ContainerWindow.RegisteredItems) do
            if cid ~= excludeContainerId and items and items[objectId] then
                return false
            end
        end
    end
    return true
end

function ContainerWindow.ReleaseRegisteredObjects(id, releaseSelf)
    if ContainerWindow.RegisteredItems[id] then
        for itemId, _ in pairs(ContainerWindow.RegisteredItems[id]) do
            ContainerWindow.RegisteredItems[id][itemId] = nil
            if ContainerWindow.CanUnregisterObjectInfo(itemId, id) and WindowData and WindowData.ObjectInfo then
                pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, itemId)
            end
        end
    end
    ContainerWindow.RegisteredItems[id] = {}
    if releaseSelf ~= false and ContainerWindow.SelfRegisteredObjInfo and ContainerWindow.SelfRegisteredObjInfo[id] then
        ContainerWindow.SelfRegisteredObjInfo[id] = nil
        if ContainerWindow.CanUnregisterObjectInfo(id, id) and WindowData and WindowData.ObjectInfo then
            pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, id)
        end
    end
end

function ContainerWindow.UpdateContainerHeaderIcon(id)
    local this = "ContainerWindow_" .. id
    local slotWin = this .. "ContainerIconSlot"
    local iconWin = slotWin .. "ContainerIcon"
    if not DoesWindowNameExist(iconWin) then
        return
    end

    ContainerWindow.SelfRegisteredObjInfo = ContainerWindow.SelfRegisteredObjInfo or {}
    if WindowData and WindowData.ObjectInfo and not WindowData.ObjectInfo[id] then
        ContainerWindow.EnsureObjectInfo(id, false)
        if WindowData.ObjectInfo[id] then
            ContainerWindow.SelfRegisteredObjInfo[id] = true
        end
    end

    local itemData = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
    local objType  = itemData and tonumber(itemData.objectType) or 0
    local hueId    = itemData and tonumber(itemData.hueId) or 0

    if (not objType or objType <= 0) and id == ContainerWindow.PlayerBackpack and WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        if bpSlot and tonumber(bpSlot.objectType) and tonumber(bpSlot.objectType) > 0 then
            itemData = bpSlot
            objType  = tonumber(bpSlot.objectType)
            hueId    = tonumber(bpSlot.hueId) or 0
        end
    end

    if (not objType or objType <= 0) then
        local info   = ContainerWindow.OpenContainers[id]
        local gumpID = (info and info.gumpID) or 60
        objType = (ContainerWindow.GumpToItemType and ContainerWindow.GumpToItemType[gumpID]) or 3701
        itemData = {
            objectType = objType,
            hueId      = hueId,
        }
    end

    if EquipmentData and EquipmentData.UpdateItemIcon and objType and objType > 0 then
        EquipmentData.UpdateItemIcon(iconWin, itemData)
        WindowClearAnchors(iconWin)
        WindowAddAnchor(iconWin, "center", slotWin, "center", 0, 0)
        WindowSetShowing(slotWin, true)
        WindowSetShowing(iconWin, true)
    end
end

function ContainerWindow.Initialize()
    local id = SystemData.DynamicWindowId
    local this = "ContainerWindow_" .. id

    if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BACKPACK)
        RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BANK)
        local bp = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        if bp and bp.objectId and bp.objectId ~= 0 then
            ContainerWindow.PlayerBackpack = bp.objectId
        end
        local bank = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BANK]
        if bank and bank.objectId and bank.objectId ~= 0 then
            ContainerWindow.PlayerBank = bank.objectId
        end
    end

    if id and id ~= 0 and ContainerWindow.IsPlayerPrimaryBackpack(id) then
        ContainerWindow.PlayerBackpack = id
        ContainerWindow.SetBackpackOpenState(true)
    end

    WindowSetId(this, id)
    WindowSetScale(this, ContainerWindow.GetContainerScale and ContainerWindow.GetContainerScale(id) or 1.0)
    ContainerWindow.OpenContainers[id] = {
        open       = true,
        slotsWide  = 5,
        slotsHigh  = 25,
        gridHeight = 220,
        dirty      = 1,
        isCorpse   = false,
        gumpID     = 60,
        openTime   = (Interface and Interface.TimeSinceLogin) or 0,
        followUp1  = false,
        followUp2  = false,
    }

    WindowRegisterEventHandler(this, WindowData.ContainerWindow.Event, "ContainerWindow.MiniModelUpdate")
    WindowRegisterEventHandler(this, WindowData.ObjectInfo.Event, "ContainerWindow.HandleUpdateObjectEvent")

    if WindowData.ContainerWindow[id] then
        pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, id)
    end
    RegisterWindowData(WindowData.ContainerWindow.Type, id)

    local cData = WindowData.ContainerWindow[id]
    local rawGump = (cData and cData.gumpNum) or 60
    local gumpID, typeName = rawGump, nil
    if ContainersInfo and ContainersInfo.GetGump then
        gumpID, typeName = ContainersInfo.GetGump(id, rawGump)
    end
    if not gumpID or gumpID == 0 then
        gumpID = 60
    end
    ContainerWindow.OpenContainers[id].gumpID = gumpID

    local isCorpse = (typeName == "corpse" or typeName == "bones")
        or (cData and cData.isCorpse == true)
        or (gumpID == 9 and typeName ~= "cauldron" and typeName ~= "sacrificial altar")
    if cData then
        cData.isCorpse = isCorpse
        cData.numCreatedSlots = 0
        cData.numGridSockets  = nil
    end
    ContainerWindow.OpenContainers[id].isCorpse = isCorpse
    if isCorpse and ObjectHandleWindow and ObjectHandleWindow.MarkCorpseOpened then
        pcall(ObjectHandleWindow.MarkCorpseOpened, id)
    end

    -- Load per-container mode & Art Lock
    local loadedMode = ContainerWindow.LoadContainerMode(id, gumpID, isCorpse)

    -- Track whether C++ created this container while LegacyContainers was true (or after a Freeform reopen)
    local legOn = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.LegacyContainers == true)
    if not legOn and SystemData and SystemData.Settings and SystemData.Settings.Interface then
        SystemData.Settings.Interface.LegacyContainers = true
        if UserSettingsChanged then
            pcall(UserSettingsChanged)
        end
    end

    ContainerWindow.FreeformReady = ContainerWindow.FreeformReady or {}
    local hasFreeform = legOn or (ContainerWindow.FreeformReady[id] == true)
    ContainerWindow.OpenContainers[id].hasFreeformTexture = hasFreeform

    if loadedMode == "2D_Freeform" and not hasFreeform then
        ContainerWindow.FreeformReady[id] = true
        ContainerWindow.PendingReopen = ContainerWindow.PendingReopen or {}
        ContainerWindow.PendingReopen[id] = {
            reopenAt   = ((Interface and Interface.TimeSinceLogin) or 0) + 0.08,
            targetMode = "2D_Freeform",
            attempts   = 0,
        }
        DestroyWindow(this)
        return
    end
    ContainerWindow.FreeformReady[id] = nil
    if ContainerWindow.PendingReopen then
        ContainerWindow.PendingReopen[id] = nil
    end

    -- Apply layout first so window dimensions & scale are finalized before smart positioning
    ContainerWindow.ApplyLayoutForMode(id)

    -- Apply 3-category smart positioning (① Sub-bags in backpack / ② House & world containers / ③ Monster corpses)
    ContainerWindow.ApplyInitialPosition(id, isCorpse)

    -- Populate contents
    ContainerWindow.UpdateContents(id, true)
end

ContainerWindow.MAX_SAVED_BAG_POS  = 48
ContainerWindow.SavedBagPosLRU     = ContainerWindow.SavedBagPosLRU or {}
ContainerWindow.ParentContainerMap = ContainerWindow.ParentContainerMap or {}
ContainerWindow.CORPSE_DEFAULT_POS = { x = 140, y = 120 }
ContainerWindow.WORLD_DEFAULT_POS  = { x = 100, y = 100 }
ContainerWindow.SUBBAG_OFFSET      = { x = 32,  y = 32  }
ContainerWindow.CASCADE_STEP       = { x = 28,  y = 28  }
ContainerWindow.MAX_CASCADE_SLOTS  = 10

local function TouchSavedBagPosLRU(id)
    local sid = tostring(id)
    local lru = ContainerWindow.SavedBagPosLRU
    for i = #lru, 1, -1 do
        if lru[i] == sid then
            table.remove(lru, i)
        end
    end
    lru[#lru + 1] = sid

    local bpIdStr = nil
    if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
        local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        local bpId = bpSlot and tonumber(bpSlot.objectId) or 0
        if bpId > 0 then bpIdStr = tostring(bpId) end
    end

    while #lru > ContainerWindow.MAX_SAVED_BAG_POS do
        local evictIdx = 1
        if bpIdStr and lru[1] == bpIdStr and #lru > 1 then
            evictIdx = 2
        end
        local oldSid = table.remove(lru, evictIdx)
        if oldSid and Artemis and Artemis.DataStore and Artemis.DataStore.DeleteSetting then
            Artemis.DataStore.DeleteSetting("Artemis_BagPosV2X_" .. oldSid)
            Artemis.DataStore.DeleteSetting("Artemis_BagPosV2Y_" .. oldSid)
        end
    end
end

function ContainerWindow.ResolveParentContainerId(id)
    local numId = tonumber(id)
    if not numId or numId == 0 then return 0 end
    if numId == ContainerWindow.PlayerBackpack or numId == ContainerWindow.PlayerBank then
        return 0
    end

    if ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[numId] then
        local locParent = tonumber(ContainerWindow.ItemLocationMap[numId].containerId) or 0
        if locParent > 0 and locParent ~= numId then
            ContainerWindow.ParentContainerMap[numId] = locParent
            return locParent
        end
    end

    if GetParentContainer then
        local okP, pId = pcall(GetParentContainer, numId)
        pId = (okP and tonumber(pId)) or 0
        if pId > 0 and pId ~= numId then
            ContainerWindow.ParentContainerMap[numId] = pId
            return pId
        end
    end

    local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[numId]
    local infoParent = objInfo and tonumber(objInfo.containerId) or 0
    if infoParent > 0 and infoParent ~= numId then
        ContainerWindow.ParentContainerMap[numId] = infoParent
        return infoParent
    end

    if ContainerWindow.OpenContainers then
        for openCid, _ in pairs(ContainerWindow.OpenContainers) do
            if openCid ~= numId then
                if ContainerWindow.RegisteredItems and ContainerWindow.RegisteredItems[openCid] and ContainerWindow.RegisteredItems[openCid][numId] then
                    ContainerWindow.ParentContainerMap[numId] = openCid
                    return openCid
                end
                local openData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[openCid]
                if openData and openData.ContainedItems and openData.numItems then
                    for idx = 1, openData.numItems do
                        local cItem = openData.ContainedItems[idx]
                        if cItem and cItem.objectId == numId then
                            ContainerWindow.ParentContainerMap[numId] = openCid
                            return openCid
                        end
                    end
                end
            end
        end
    end

    return tonumber(ContainerWindow.ParentContainerMap[numId]) or 0
end

function ContainerWindow.IsInPlayerBackpackHierarchy(id)
    local numId = tonumber(id)
    if not numId or numId == 0 then return false end
    if ContainerWindow.IsPlayerPrimaryBackpack(numId) then
        return true
    end
    if IsInPlayerBackPack then
        local okB, inBp = pcall(IsInPlayerBackPack, numId)
        if okB and inBp == true then
            return true
        end
    end
    local cur = numId
    for _ = 1, 6 do
        local pId = ContainerWindow.ResolveParentContainerId(cur)
        if not pId or pId == 0 or pId == cur then
            break
        end
        if ContainerWindow.IsPlayerPrimaryBackpack(pId) then
            return true
        end
        if IsInPlayerBackPack then
            local okP, pInBp = pcall(IsInPlayerBackPack, pId)
            if okP and pInBp == true then
                return true
            end
        end
        cur = pId
    end
    return false
end

function ContainerWindow.GetWindowUIPosition(id)
    local numId = tonumber(id)
    if not numId or numId == 0 then return nil, nil end
    local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId]
    local wndName  = "ContainerWindow_" .. tostring(numId)
    if DoesWindowNameExist(wndName) then
        local sx, sy = WindowGetScreenPosition(wndName)
        if sx and sy and (sx ~= 0 or sy ~= 0) then
            local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
            local ux = math.floor((sx / scale) + 0.5)
            local uy = math.floor((sy / scale) + 0.5)
            if openInfo and openInfo.appliedX and openInfo.appliedY then
                -- If C++ layout hasn't flushed the anchor Set in this frame yet, prefer appliedX/appliedY
                if math.abs(ux - openInfo.appliedX) > 4 and ((Interface and Interface.TimeSinceLogin or 0) - (openInfo.openTime or 0)) < 0.15 then
                    return openInfo.appliedX, openInfo.appliedY
                end
            end
            return ux, uy
        end
    end
    if openInfo and openInfo.appliedX and openInfo.appliedY then
        return openInfo.appliedX, openInfo.appliedY
    end
    return nil, nil
end

function ContainerWindow.FindFreeCascadePosition(excludeId, baseX, baseY, screenW, screenH, winW, winH)
    local stepX    = (ContainerWindow.CASCADE_STEP and ContainerWindow.CASCADE_STEP.x) or 28
    local stepY    = (ContainerWindow.CASCADE_STEP and ContainerWindow.CASCADE_STEP.y) or 28
    local maxSlots = ContainerWindow.MAX_CASCADE_SLOTS or 10

    local occupied = {}
    if ContainerWindow.OpenContainers then
        for otherId, otherInfo in pairs(ContainerWindow.OpenContainers) do
            if otherId ~= excludeId and otherInfo and otherInfo.open and DoesWindowNameExist("ContainerWindow_" .. tostring(otherId)) then
                local ox, oy = ContainerWindow.GetWindowUIPosition(otherId)
                if ox and oy then
                    occupied[#occupied + 1] = { x = ox, y = oy }
                end
            end
        end
    end

    local maxX = math.max(16, math.floor(screenW - math.max(200, winW or 324) - 12))
    local maxY = math.max(16, math.floor(screenH - math.max(160, winH or 350) - 12))

    for slot = 0, maxSlots do
        local candX = math.max(8, math.min(maxX, math.floor(baseX + (slot * stepX))))
        local candY = math.max(8, math.min(maxY, math.floor(baseY + (slot * stepY))))
        local hit   = false
        for i = 1, #occupied do
            local pos = occupied[i]
            if math.abs(pos.x - candX) < 18 and math.abs(pos.y - candY) < 18 then
                hit = true
                break
            end
        end
        if not hit then
            return candX, candY, slot
        end
    end

    local fallbackSlot = (tonumber(excludeId) or 1) % (maxSlots + 1)
    local fbX = math.max(8, math.min(maxX, math.floor(baseX + (fallbackSlot * stepX))))
    local fbY = math.max(8, math.min(maxY, math.floor(baseY + (fallbackSlot * stepY))))
    return fbX, fbY, fallbackSlot
end

function ContainerWindow.ApplyInitialPosition(id, isCorpse)
    local numId = tonumber(id)
    if not numId or numId == 0 then return end
    local this = "ContainerWindow_" .. tostring(numId)
    if not DoesWindowNameExist(this) then return end

    local info    = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId]
    local scale   = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local screenW = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x) and (SystemData.screenResolution.x / scale) or 1920
    local screenH = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y) and (SystemData.screenResolution.y / scale) or 1080
    local rawW, rawH = WindowGetDimensions(this)
    local winScale   = ContainerWindow.GetContainerScale and ContainerWindow.GetContainerScale(numId) or 1.0
    local winW       = math.floor((rawW or 324) * winScale)
    local winH       = math.floor((rawH or 350) * winScale)
    local maxX       = math.max(8, math.floor(screenW - math.max(180, winW) - 8))
    local maxY       = math.max(8, math.floor(screenH - math.max(140, winH) - 8))

    local function PlaceAt(ux, uy, isCascading, slotIdx, category)
        ux = math.max(0, math.min(maxX, math.floor(ux + 0.5)))
        uy = math.max(0, math.min(maxY, math.floor(uy + 0.5)))
        WindowClearAnchors(this)
        WindowAddAnchor(this, "topleft", "Root", "topleft", ux, uy)
        if info then
            info.appliedX    = ux
            info.appliedY    = uy
            info.cascading   = (isCascading == true)
            info.cascadeSlot = slotIdx or 0
            info.posCategory = category or "default"
        end
    end

    -- ③ Monster Corpses & Bones: Use shared Corpse Base Position + automatic cascade slot
    if isCorpse then
        local baseX = Artemis.DataStore.LoadNumber("Artemis_CorpseBasePosX", ContainerWindow.CORPSE_DEFAULT_POS.x)
        local baseY = Artemis.DataStore.LoadNumber("Artemis_CorpseBasePosY", ContainerWindow.CORPSE_DEFAULT_POS.y)
        if baseX < 0 or baseX > maxX then baseX = ContainerWindow.CORPSE_DEFAULT_POS.x end
        if baseY < 0 or baseY > maxY then baseY = ContainerWindow.CORPSE_DEFAULT_POS.y end
        local cx, cy, slotIdx = ContainerWindow.FindFreeCascadePosition(numId, baseX, baseY, screenW, screenH, winW, winH)
        PlaceAt(cx, cy, true, slotIdx, "corpse")
        return
    end

    -- Check per-container saved position first
    local savedX = Artemis.DataStore.LoadNumber("Artemis_BagPosV2X_" .. tostring(numId), -9999)
    local savedY = Artemis.DataStore.LoadNumber("Artemis_BagPosV2Y_" .. tostring(numId), -9999)

    -- Primary Player Backpack: Honor saved pos, or cross-character primary backpack fallback, or bottom-right default
    if ContainerWindow.IsPlayerPrimaryBackpack(numId) then
        if savedX < 0 or savedY < 0 then
            savedX = Artemis.DataStore.LoadNumber("Artemis_PrimaryBpPosX", -9999)
            savedY = Artemis.DataStore.LoadNumber("Artemis_PrimaryBpPosY", -9999)
        end
        if savedX >= 0 and savedY >= 0 then
            TouchSavedBagPosLRU(numId)
            PlaceAt(savedX, savedY, false, 0, "primary_bp")
        else
            local defX = math.max(20, math.floor(screenW - winW - 40))
            local defY = math.max(20, math.floor(screenH - winH - 80))
            PlaceAt(defX, defY, false, 0, "primary_bp")
        end
        return
    end

    -- ① / ② Previously moved & saved sub-bag or house container: Restore exact saved coordinate
    if savedX >= 0 and savedY >= 0 then
        TouchSavedBagPosLRU(numId)
        PlaceAt(savedX, savedY, false, 0, "saved")
        return
    end

    -- ① Unsaved Sub-Container inside Player Backpack (or inside an already-open parent container):
    -- Place relative to parent container (+32, +32, or left-shifted if parent is near right screen edge) + cascade
    local parentId   = ContainerWindow.ResolveParentContainerId(numId)
    local inBackpack = ContainerWindow.IsInPlayerBackpackHierarchy(numId)
    if (parentId and parentId ~= 0 and DoesWindowNameExist("ContainerWindow_" .. tostring(parentId))) or inBackpack then
        local refId = (parentId and parentId ~= 0 and DoesWindowNameExist("ContainerWindow_" .. tostring(parentId)))
            and parentId
            or ContainerWindow.PlayerBackpack
        local px, py = ContainerWindow.GetWindowUIPosition(refId)
        local baseX, baseY = 200, 200
        if px and py then
            local offX = (ContainerWindow.SUBBAG_OFFSET and ContainerWindow.SUBBAG_OFFSET.x) or 32
            local offY = (ContainerWindow.SUBBAG_OFFSET and ContainerWindow.SUBBAG_OFFSET.y) or 32
            if (px + offX + winW) > (screenW - 24) then
                baseX = math.max(16, px - 48)
            else
                baseX = px + offX
            end
            if (py + offY + winH) > (screenH - 24) then
                baseY = math.max(16, py - 48)
            else
                baseY = py + offY
            end
        end
        local cx, cy, slotIdx = ContainerWindow.FindFreeCascadePosition(numId, baseX, baseY, screenW, screenH, winW, winH)
        PlaceAt(cx, cy, true, slotIdx, "subbag")
        return
    end

    -- ② Unsaved House / Bank / World Container:
    -- Cascade from top-left World Container Base Position (100, 100) so it never overlaps the player's main backpack
    local worldBaseX = Artemis.DataStore.LoadNumber("Artemis_WorldBagBasePosX", ContainerWindow.WORLD_DEFAULT_POS.x)
    local worldBaseY = Artemis.DataStore.LoadNumber("Artemis_WorldBagBasePosY", ContainerWindow.WORLD_DEFAULT_POS.y)
    if worldBaseX < 0 or worldBaseX > maxX then worldBaseX = ContainerWindow.WORLD_DEFAULT_POS.x end
    if worldBaseY < 0 or worldBaseY > maxY then worldBaseY = ContainerWindow.WORLD_DEFAULT_POS.y end
    local wx, wy, slotIdx = ContainerWindow.FindFreeCascadePosition(numId, worldBaseX, worldBaseY, screenW, screenH, winW, winH)
    PlaceAt(wx, wy, true, slotIdx, "world")
end

function ContainerWindow.ResetContainerPosition(id)
    local numId = tonumber(id)
    if not numId or numId == 0 then return end
    local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId]
    local isCorpse = (openInfo and openInfo.isCorpse == true)
    if isCorpse then
        Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosX", ContainerWindow.CORPSE_DEFAULT_POS.x)
        Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosY", ContainerWindow.CORPSE_DEFAULT_POS.y)
    else
        if Artemis.DataStore.DeleteSetting then
            Artemis.DataStore.DeleteSetting("Artemis_BagPosV2X_" .. tostring(numId))
            Artemis.DataStore.DeleteSetting("Artemis_BagPosV2Y_" .. tostring(numId))
        else
            Artemis.DataStore.SaveNumber("Artemis_BagPosV2X_" .. tostring(numId), -9999)
            Artemis.DataStore.SaveNumber("Artemis_BagPosV2Y_" .. tostring(numId), -9999)
        end
        local sid = tostring(numId)
        local lru = ContainerWindow.SavedBagPosLRU
        for i = #lru, 1, -1 do
            if lru[i] == sid then
                table.remove(lru, i)
            end
        end
    end
    ContainerWindow.ApplyInitialPosition(numId, isCorpse)
end

function ContainerWindow.SaveContainerPosition(id)
    if not id or id == 0 then return end
    local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    if Artemis and Artemis.UILock and not Artemis._AllowPositionSaveDuringLock then return end
    local wndName = "ContainerWindow_" .. tostring(id)
    if not DoesWindowNameExist(wndName) then return end
    local sx, sy = WindowGetScreenPosition(wndName)
    if sx and sy then
        local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
        local ux = math.floor((sx / scale) + 0.5)
        local uy = math.floor((sy / scale) + 0.5)
        if ux >= 0 and uy >= 0 and ux < 3000 and uy < 2000 then
            if openInfo then
                openInfo.appliedX = ux
                openInfo.appliedY = uy
            end
            if openInfo and openInfo.isCorpse then
                -- Moving a corpse saves the shared Corpse Base Position (zero per-corpse ID bloat!)
                Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosX", ux)
                Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosY", uy)
                return
            end
            Artemis.DataStore.SaveNumber("Artemis_BagPosV2X_" .. tostring(id), ux)
            Artemis.DataStore.SaveNumber("Artemis_BagPosV2Y_" .. tostring(id), uy)
            if ContainerWindow.IsPlayerPrimaryBackpack(id) then
                Artemis.DataStore.SaveNumber("Artemis_PrimaryBpPosX", ux)
                Artemis.DataStore.SaveNumber("Artemis_PrimaryBpPosY", uy)
            end
            TouchSavedBagPosLRU(id)
        end
    end
end

function ContainerWindow.Shutdown()
    local this = SystemData.ActiveWindow.name
    local id = WindowGetId(this)
    if not id or id == 0 then return end

    local openInfo = ContainerWindow.OpenContainers[id]
    -- Only save per-ID position on close if the container was NOT an untouched cascading container
    -- (prevents opening 50 house chests from evicting the user's pinned containers in SavedBagPosLRU!)
    if openInfo and not openInfo.isCorpse and not openInfo.cascading and not (Artemis and Artemis._SuppressTemplateCloseSave) and DoesWindowNameExist("ContainerWindow_" .. id) then
        ContainerWindow.SaveContainerPosition(id)
    end

    if GumpManagerOnCloseContainer then
        pcall(GumpManagerOnCloseContainer, id)
    end

    ContainerWindow.ReleaseRegisteredObjects(id, true)
    ContainerWindow.RegisteredItems[id] = nil

    if ContainerWindow.RequestedArt[id] then
        local prevArt = tonumber(ContainerWindow.RequestedArt[id])
        if prevArt then
            pcall(ReleaseGumpArt, prevArt)
        end
        ContainerWindow.RequestedArt[id] = nil
    end

    if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id] then
        pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, id)
    end

    ContainerWindow.OpenContainers[id] = nil
    if ContainerWindow.SplitState then
        ContainerWindow.SplitState[id] = nil
    end
    if ContainerWindow.NormalGridState then
        ContainerWindow.NormalGridState[id] = nil
    end
    if ContainerWindow.ListScrollState then
        ContainerWindow.ListScrollState[id] = nil
    end
    if ContainerWindow.KnownItems then
        ContainerWindow.KnownItems[id] = nil
    end
    if ContainerWindow.HoveredSlot and ContainerWindow.HoveredSlot.containerId == id then
        ContainerWindow.HoveredSlot = nil
    end

    if ItemProperties and ItemProperties.GetCurrentWindow and ItemProperties.GetCurrentWindow() == this then
        ItemProperties.ClearMouseOverItem()
    end
end

----------------------------------------------------------------
-- 4. Applying the 4 Hybrid Layouts (SA_Grid / 2D_Grid / 2D_Freeform / List)
----------------------------------------------------------------
function ContainerWindow.SetupLegacyGumpArt(id, gumpID, customScale)
    local this = "ContainerWindow_" .. id
    local scale = customScale or (SystemData and SystemData.FreeformInventory and SystemData.FreeformInventory.Scale) or 1.25
    local uiScale = (InterfaceCore and InterfaceCore.scale) or 1.0

    local texture, xSize, ySize = RequestGumpArt(gumpID)
    if not xSize or xSize <= 0 then xSize = 260 end
    if not ySize or ySize <= 0 then ySize = 240 end

    local textureSize = math.max(xSize, ySize)
    local yOffset = 65 -- Place 2D container gump cleanly below the 65px 2-row Artemis header bar

    local artW = math.max(64, math.floor(xSize * scale))
    local artH = math.max(64, math.floor(ySize * scale))
    local winW = math.max(324, artW)
    local winH = artH + yOffset

    WindowSetDimensions(this, winW, winH)
    WindowSetShowing(this .. "LegacyContainerArt", true)
    WindowClearAnchors(this .. "LegacyContainerArt")
    WindowAddAnchor(this .. "LegacyContainerArt", "topleft", this, "topleft", 0, yOffset)
    WindowSetDimensions(this .. "LegacyContainerArt", artW, artH)
    DynamicImageSetTexture(this .. "LegacyContainerArt", texture, 0, 0)
    DynamicImageSetTextureScale(this .. "LegacyContainerArt", scale)

    -- Bind C++ freeformcontainer_texture<id> at the exact same (0, yOffset) anchor
    DynamicImageSetTextureDimensions(this .. "FreeformView", textureSize * scale, textureSize * scale)
    WindowSetDimensions(this .. "FreeformView", textureSize * scale, textureSize * scale)
    WindowClearAnchors(this .. "FreeformView")
    WindowAddAnchor(this .. "FreeformView", "topleft", this, "topleft", 0, yOffset)
    DynamicImageSetTexture(this .. "FreeformView", "freeformcontainer_texture" .. id, 0, 0)
    DynamicImageSetTextureScale(this .. "FreeformView", uiScale * scale)

    if ContainerWindow.RequestedArt[id] and ContainerWindow.RequestedArt[id] ~= texture then
        local prevArt = tonumber(ContainerWindow.RequestedArt[id])
        if prevArt then
            pcall(ReleaseGumpArt, prevArt)
        end
    end
    ContainerWindow.RequestedArt[id] = texture

    return winW, winH, scale, yOffset
end

function ContainerWindow.StyleHeaderButton(btnName, bgCol, borderCol, labelCol, labelStr, iconTex, iconTint)
    if not DoesWindowNameExist(btnName) then return end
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
        if labelStr ~= nil then
            LabelSetText(btnName .. "Label", W(labelStr))
        end
        if labelCol then
            LabelSetTextColor(btnName .. "Label", labelCol.r, labelCol.g, labelCol.b)
        end
    end
end

function ContainerWindow.UpdateHeaderControls(id, winW)
    local this = "ContainerWindow_" .. id
    if not DoesWindowNameExist(this) then return end

    local hybridMode   = ContainerWindow.HybridModes[id] or "SA_Grid"
    local isLocked     = (ContainerWindow.ArtLocks[id] == true)
    local isSizeLocked = (ContainerWindow.SizeLocks[id] == true)
    local isPosLocked  = (ContainerWindow.PosLocks[id] == true)
    if not winW then
        local curW = WindowGetDimensions(this)
        if curW and curW > 0 then
            winW = curW
        end
    end
    winW = math.max(196, winW or 324)

    -- Apply per-container Position Lock & Size Lock state to C++ window & resize grip
    local canMove = (not isPosLocked) and not (Artemis and Artemis.UILock)
    if WindowSetMovable then
        WindowSetMovable(this, canMove)
    end
    if DoesWindowNameExist(this .. "ResizeButton") then
        local canResize = (hybridMode ~= "2D_Freeform") and (not isSizeLocked) and not (Artemis and Artemis.UILock)
        WindowSetShowing(this .. "ResizeButton", canResize)
    end

    -- 2-Row Header bar background, border & divider (65px tall: Row 1 = 38px for container icon + title, Row 2 = 27px for controls)
    local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local wBorder  = T.WindowBorder    or { r = 52, g = 68, b = 92,  a = 0.95 }
    local hBg      = T.HeaderBG        or { r = 12, g = 16, b = 24,  a = 0.95 }
    local hLine    = T.HeaderLine      or { r = 42, g = 56, b = 78,  a = 0.85 }
    local btnNBg   = T.BtnNormalBG     or { r = 24, g = 34, b = 46,  a = 0.92 }
    local btnNBdr  = T.BtnNormalBorder or { r = 74, g = 98, b = 122, a = 0.95 }
    local btnPBg   = T.BtnPrimaryBG    or { r = 22, g = 46, b = 86,  a = 0.95 }
    local btnPBdr  = T.BtnPrimaryBorder or { r = 82, g = 152, b = 248, a = 1.00 }
    if DoesWindowNameExist(this .. "HeaderBar") then
        WindowSetDimensions(this .. "HeaderBar", winW, 65)
        if DoesWindowNameExist(this .. "HeaderBarBorder") then
            WindowSetTintColor(this .. "HeaderBarBorder", wBorder.r, wBorder.g, wBorder.b)
            WindowSetAlpha(this .. "HeaderBarBorder", wBorder.a or 0.95)
        end
        if DoesWindowNameExist(this .. "HeaderBarBg") then
            WindowSetTintColor(this .. "HeaderBarBg", hBg.r, hBg.g, hBg.b)
            WindowSetAlpha(this .. "HeaderBarBg", hBg.a or 0.95)
            if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
                Artemis.Theme.ApplyStripe(this .. "HeaderBarBg", 1.0, hBg.a or 0.95)
            end
        end
        if DoesWindowNameExist(this .. "HeaderBarDivider") then
            WindowSetTintColor(this .. "HeaderBarDivider", hLine.r, hLine.g, hLine.b)
            WindowSetAlpha(this .. "HeaderBarDivider", hLine.a or 0.85)
        end
    end

    -- Row 1 Left: Container Self-Icon (CC Beta style container sprite to the left of Title)
    ContainerWindow.UpdateContainerHeaderIcon(id)
    local winScale = ContainerWindow.GetContainerScale and ContainerWindow.GetContainerScale(id) or 1.0

    -- Row 1 Right: Close button [X] (Red pill button)
    ContainerWindow.StyleHeaderButton(
        this .. "CloseButton",
        { r = 115, g = 28, b = 36, a = 0.95 },
        { r = 235, g = 85, b = 85, a = 1.00 },
        { r = 255, g = 220, b = 220 },
        "X"
    )
    if DoesWindowNameExist(this .. "CloseButtonLabel") then
        WindowSetScale(this .. "CloseButtonLabel", 0.85 * winScale)
    end

    -- Row 1 Right-Center: [減光] (Dim Unmatched) & [抽出] (Loot Filter Config) Buttons
    local cfMod     = Artemis and Artemis.ContainerFilter
    local fltActive = (cfMod and cfMod.ShouldFilterContainer and cfMod.ShouldFilterContainer(id)) == true
    local isRootHdr = ContainerWindow.IsPlayerPrimaryBackpack(id)
    local showFltBtns = (not isRootHdr) or fltActive

    if DoesWindowNameExist(this .. "FilterCfgBtn") then
        WindowSetShowing(this .. "FilterCfgBtn", showFltBtns)
        if showFltBtns then
            local hitCnt = 0
            if fltActive and cfMod and cfMod.EvalCache then
                local cDataF = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
                local nItm   = (cDataF and cDataF.numItems) or 0
                for k = 1, nItm do
                    local ent = cDataF.ContainedItems and cDataF.ContainedItems[k]
                    local ev  = ent and ent.objectId and cfMod.EvalCache[ent.objectId]
                    if ev and ev.matched then
                        hitCnt = hitCnt + 1
                    end
                end
            end
            local cfgTxt = (fltActive and hitCnt > 0) and ("抽" .. tostring(hitCnt)) or "抽出"
            if fltActive then
                ContainerWindow.StyleHeaderButton(
                    this .. "FilterCfgBtn",
                    { r = 16, g = 58, b = 82, a = 0.96 },
                    { r = 56, g = 216, b = 255, a = 1.00 },
                    { r = 176, g = 246, b = 255 },
                    cfgTxt
                )
            else
                ContainerWindow.StyleHeaderButton(
                    this .. "FilterCfgBtn",
                    btnNBg,
                    btnNBdr,
                    { r = 148, g = 162, b = 180 },
                    "抽出"
                )
            end
            if DoesWindowNameExist(this .. "FilterCfgBtnLabel") then
                WindowSetDimensions(this .. "FilterCfgBtnLabel", 34, 18)
                WindowSetScale(this .. "FilterCfgBtnLabel", 0.72 * winScale)
            end
        end
    end

    if DoesWindowNameExist(this .. "FilterDimBtn") then
        local showDim = showFltBtns and fltActive
        WindowSetShowing(this .. "FilterDimBtn", showDim)
        if showDim then
            local dimOn = (cfMod and cfMod.DimUnmatched) == true
            if dimOn then
                ContainerWindow.StyleHeaderButton(
                    this .. "FilterDimBtn",
                    { r = 84, g = 50, b = 12, a = 0.96 },
                    { r = 255, g = 192, b = 48, a = 1.00 },
                    { r = 255, g = 236, b = 142 },
                    "減光"
                )
            else
                ContainerWindow.StyleHeaderButton(
                    this .. "FilterDimBtn",
                    btnNBg,
                    btnNBdr,
                    { r = 156, g = 168, b = 184 },
                    "通常"
                )
            end
            if DoesWindowNameExist(this .. "FilterDimBtnLabel") then
                WindowSetDimensions(this .. "FilterDimBtnLabel", 34, 18)
                WindowSetScale(this .. "FilterDimBtnLabel", 0.72 * winScale)
            end
        end
    end

    -- Row 1 Center: Title + Item count (0.78x font scale matching CC Beta 11-12px glyph height)
    local isLight  = (T.IsLightTheme == true)
    local titleCol = isLight and (T.TextAccent     or { r = 118, g = 52, b = 4 })  or { r = 245, g = 196, b = 81 }
    local contCol  = isLight and (T.TextSecondary  or { r = 62,  g = 36, b = 10 }) or { r = 200, g = 215, b = 230 }
    local nrmTxt   = isLight and (T.BtnTextNormal  or { r = 42,  g = 20, b = 4 })  or { r = 195, g = 205, b = 220 }
    local priTxt   = isLight and (T.BtnTextPrimary or { r = 28,  g = 10, b = 0 })  or { r = 225, g = 235, b = 248 }
    if DoesWindowNameExist(this .. "Title") then
        local rightPad = (showFltBtns and fltActive and 152) or (showFltBtns and 112) or 72
        local titlePixelW = math.max(72, winW - rightPad)
        WindowSetDimensions(this .. "Title", math.floor(titlePixelW / 0.78), 22)
        WindowSetScale(this .. "Title", 0.78 * winScale)
        LabelSetTextColor(this .. "Title", titleCol.r, titleCol.g, titleCol.b)
    end
    if DoesWindowNameExist(this .. "Content") then
        LabelSetTextColor(this .. "Content", contCol.r, contCol.g, contCol.b)
    end

    -- Row 2: View Mode button [SA Grid / 2D Grid / 2D Free / List] (3D Grid Icon + Distinct color border per mode!)
    if DoesWindowNameExist(this .. "ViewButton") then
        WindowSetShowing(this .. "ViewButton", true)
        WindowSetDimensions(this .. "ViewButton", 28, 22)
        local badge = GetHybridBadgeText(hybridMode)
        if hybridMode == "2D_Freeform" then
            ContainerWindow.StyleHeaderButton(
                this .. "ViewButton",
                { r = 72, g = 46, b = 12, a = 0.95 },
                { r = 245, g = 185, b = 55, a = 1.00 },
                { r = 255, g = 230, b = 130 },
                badge,
                "ui_icon_view_grid",
                { r = 255, g = 230, b = 150, a = 1.0 }
            )
        elseif hybridMode == "2D_Grid" then
            ContainerWindow.StyleHeaderButton(
                this .. "ViewButton",
                { r = 18, g = 60, b = 78, a = 0.95 },
                { r = 56, g = 198, b = 248, a = 1.00 },
                { r = 180, g = 240, b = 255 },
                badge,
                "ui_icon_view_grid",
                { r = 200, g = 245, b = 255, a = 1.0 }
            )
        elseif hybridMode == "List" then
            ContainerWindow.StyleHeaderButton(
                this .. "ViewButton",
                { r = 48, g = 28, b = 76, a = 0.95 },
                { r = 168, g = 115, b = 248, a = 1.00 },
                { r = 225, g = 200, b = 255 },
                badge,
                "ui_icon_view_grid",
                { r = 235, g = 210, b = 255, a = 1.0 }
            )
        else
            ContainerWindow.StyleHeaderButton(
                this .. "ViewButton",
                btnPBg,
                btnPBdr,
                priTxt,
                badge,
                "ui_icon_view_grid",
                { r = 255, g = 255, b = 255, a = 1.0 }
            )
        end
    end

    -- Row 2: Art Lock button [LOCK / FREE] (3D Backpack Protection Icon)
    if DoesWindowNameExist(this .. "ArtLockButton") then
        WindowSetShowing(this .. "ArtLockButton", true)
        WindowSetDimensions(this .. "ArtLockButton", 28, 22)
        if isLocked then
            ContainerWindow.StyleHeaderButton(
                this .. "ArtLockButton",
                { r = 88, g = 52, b = 12, a = 0.96 },
                { r = 255, g = 196, b = 55, a = 1.00 },
                { r = 255, g = 235, b = 140 },
                "LOCK",
                "ui_icon_bag_locked",
                { r = 255, g = 255, b = 255, a = 1.0 }
            )
        else
            ContainerWindow.StyleHeaderButton(
                this .. "ArtLockButton",
                btnNBg,
                btnNBdr,
                nrmTxt,
                "FREE",
                "ui_icon_bag_unlocked",
                { r = 255, g = 255, b = 255, a = 0.95 }
            )
        end
    end

    -- Row 2: Size Lock button (3D Resize Frame Lock Icon)
    if DoesWindowNameExist(this .. "SizeLockButton") then
        WindowSetShowing(this .. "SizeLockButton", true)
        WindowSetDimensions(this .. "SizeLockButton", 28, 22)
        if isSizeLocked then
            ContainerWindow.StyleHeaderButton(
                this .. "SizeLockButton",
                { r = 88, g = 52, b = 12, a = 0.96 },
                { r = 255, g = 196, b = 55, a = 1.00 },
                { r = 255, g = 235, b = 140 },
                "SZ:LK",
                "ui_icon_size_locked",
                { r = 255, g = 255, b = 255, a = 1.0 }
            )
        else
            ContainerWindow.StyleHeaderButton(
                this .. "SizeLockButton",
                btnNBg,
                btnNBdr,
                nrmTxt,
                "SZ:FR",
                "ui_icon_size_unlocked",
                { r = 255, g = 255, b = 255, a = 0.95 }
            )
        end
    end

    -- Row 2: Position Lock button (3D Pushpin Icon)
    if DoesWindowNameExist(this .. "PosLockButton") then
        WindowSetShowing(this .. "PosLockButton", true)
        WindowSetDimensions(this .. "PosLockButton", 28, 22)
        if isPosLocked then
            ContainerWindow.StyleHeaderButton(
                this .. "PosLockButton",
                { r = 88, g = 52, b = 12, a = 0.96 },
                { r = 255, g = 196, b = 55, a = 1.00 },
                { r = 255, g = 235, b = 140 },
                "PIN",
                "ui_icon_pos_locked",
                { r = 255, g = 255, b = 255, a = 1.0 }
            )
        else
            ContainerWindow.StyleHeaderButton(
                this .. "PosLockButton",
                btnNBg,
                btnNBdr,
                nrmTxt,
                "MOVE",
                "ui_icon_pos_unlocked",
                { r = 255, g = 255, b = 255, a = 0.95 }
            )
        end
    end

    -- Row 2 Left: Root Backpack [SplitButton] + [整理] / Bank [整理][補充] / Sub-container [Loot][整理][補充]
    local isRootBp  = ContainerWindow.IsPlayerPrimaryBackpack(id)
    local isBank    = (id == ContainerWindow.PlayerBank)
    local cDataHdr  = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local isCorpse  = ((cDataHdr and cDataHdr.isCorpse == true) or (ContainerWindow.OpenContainers[id] and ContainerWindow.OpenContainers[id].isCorpse == true))
    local showSplit = (isRootBp and hybridMode == "SA_Grid")
    local gateBusy  = (Artemis and Artemis.ActionGate and Artemis.ActionGate.IsBusy and Artemis.ActionGate.IsBusy()) == true

    if DoesWindowNameExist(this .. "SplitButton") then
        WindowSetShowing(this .. "SplitButton", showSplit)
        WindowSetDimensions(this .. "SplitButton", 28, 22)
        if showSplit then
            local splitEn   = ContainerWindow.IsSplitEnabled()
            local splitRows = ContainerWindow.GetSplitTopRows()
            if splitEn then
                ContainerWindow.StyleHeaderButton(
                    this .. "SplitButton",
                    { r = 14, g = 52, b = 38, a = 0.96 },
                    { r = 46, g = 214, b = 128, a = 1.00 },
                    { r = 140, g = 250, b = 185 },
                    "2段:" .. tostring(splitRows) .. "行",
                    "ui_icon_split_grid",
                    { r = 255, g = 255, b = 255, a = 1.0 }
                )
            else
                local secCol = T.TextSecondary or { r = 124, g = 92, b = 48 }
                local splIconCol = isLight and { r = secCol.r, g = secCol.g, b = secCol.b, a = 0.85 } or { r = 175, g = 182, b = 195, a = 0.72 }
                ContainerWindow.StyleHeaderButton(
                    this .. "SplitButton",
                    btnNBg,
                    btnNBdr,
                    nrmTxt,
                    "1段(通常)",
                    "ui_icon_split_grid",
                    splIconCol
                )
            end
        end
    end

    local function PlaceRow2ActionBtn(btnSuffix, show, xPos, btnW, bgCol, bdrCol, txtCol, txtStr)
        local btn = this .. btnSuffix
        if not DoesWindowNameExist(btn) then return end
        WindowSetShowing(btn, show)
        if not show then return end
        WindowClearAnchors(btn)
        WindowAddAnchor(btn, "topleft", this .. "HeaderBar", "topleft", xPos, 41)
        WindowSetDimensions(btn, btnW, 21)
        if DoesWindowNameExist(btn .. "Label") then
            local lblScale = 0.82 * winScale
            WindowSetDimensions(btn .. "Label", math.max(14, math.floor((btnW - 4) / 0.82 + 0.5)), 18)
            WindowSetScale(btn .. "Label", lblScale)
        end
        ContainerWindow.StyleHeaderButton(btn, bgCol, bdrCol, txtCol, txtStr)
    end

    local orgBg  = gateBusy and { r = 112, g = 24,  b = 32,  a = 0.96 } or { r = 20, g = 52, b = 94,  a = 0.95 }
    local orgBdr = gateBusy and { r = 242, g = 88,  b = 88,  a = 1.00 } or { r = 68, g = 162, b = 248, a = 1.00 }
    local orgTxt = gateBusy and { r = 255, g = 220, b = 220 }           or { r = 205, g = 238, b = 255 }
    local rstBg  = { r = 78,  g = 52,  b = 14,  a = 0.95 }
    local rstBdr = { r = 242, g = 182, b = 56,  a = 1.00 }
    local rstTxt = { r = 255, g = 236, b = 165 }
    local lootBg  = { r = 18, g = 76,  b = 44,  a = 0.95 }
    local lootBdr = { r = 46, g = 214, b = 120, a = 1.00 }
    local lootTxt = { r = 175, g = 255, b = 205 }

    if isRootBp then
        PlaceRow2ActionBtn("LootAll", false, 5, 38, lootBg, lootBdr, lootTxt, "Loot")
        PlaceRow2ActionBtn(
            "AgentOrg",
            not isLocked,
            showSplit and 38 or 6,
            42,
            orgBg, orgBdr, orgTxt,
            gateBusy and "■停止" or "整理"
        )
        PlaceRow2ActionBtn("AgentRestock", false, 84, 38, rstBg, rstBdr, rstTxt, "補充")
    elseif isBank then
        PlaceRow2ActionBtn("LootAll", false, 5, 38, lootBg, lootBdr, lootTxt, "Loot")
        PlaceRow2ActionBtn(
            "AgentOrg",
            not isLocked,
            5,
            40,
            orgBg, orgBdr, orgTxt,
            gateBusy and "■停止" or "整理"
        )
        PlaceRow2ActionBtn("AgentRestock", not isLocked, 48, 40, rstBg, rstBdr, rstTxt, "補充")
    elseif isLocked then
        PlaceRow2ActionBtn("LootAll", false, 5, 38, lootBg, lootBdr, lootTxt, "Loot")
        PlaceRow2ActionBtn("AgentOrg", false, 45, 36, orgBg, orgBdr, orgTxt, "整理")
        PlaceRow2ActionBtn("AgentRestock", false, 83, 36, rstBg, rstBdr, rstTxt, "補充")
    elseif winW < 246 then
        PlaceRow2ActionBtn("LootAll", true, 5, 34, lootBg, lootBdr, lootTxt, "Loot")
        PlaceRow2ActionBtn(
            "AgentOrg",
            true,
            41,
            34,
            orgBg, orgBdr, orgTxt,
            gateBusy and "停止" or "整理"
        )
        PlaceRow2ActionBtn("AgentRestock", false, 83, 34, rstBg, rstBdr, rstTxt, "補充")
    else
        PlaceRow2ActionBtn("LootAll", true, 5, 38, lootBg, lootBdr, lootTxt, "Loot")
        PlaceRow2ActionBtn(
            "AgentOrg",
            true,
            45,
            36,
            orgBg, orgBdr, orgTxt,
            gateBusy and "停止" or "整理"
        )
        PlaceRow2ActionBtn("AgentRestock", not isCorpse, 83, 36, rstBg, rstBdr, rstTxt, "補充")
    end

    -- Freeform Shield (Active only when Art Lock is ON in 2D_Freeform mode)
    if DoesWindowNameExist(this .. "FreeformShield") then
        WindowSetShowing(this .. "FreeformShield", isLocked and hybridMode == "2D_Freeform")
    end
end

----------------------------------------------------------------
-- 4b. Root Backpack 2-Tier Split Grid & Container Scale Helpers
----------------------------------------------------------------
ContainerWindow.SCALE_MIN     = 0.70
ContainerWindow.SCALE_MAX     = 1.00
ContainerWindow.DEFAULT_SCALE = 1.00
ContainerWindow.SCALE_CHOICES = { 0.70, 0.75, 0.80, 0.85, 0.90, 0.95, 1.00 }

local function NormalizeContainerScale(val)
    local n = tonumber(val) or ContainerWindow.DEFAULT_SCALE
    n = math.floor(n * 20 + 0.5) / 20
    if n < ContainerWindow.SCALE_MIN then n = ContainerWindow.SCALE_MIN end
    if n > ContainerWindow.SCALE_MAX then n = ContainerWindow.SCALE_MAX end
    return n
end

function ContainerWindow.GetContainerScale(id)
    if id and id ~= 0 and Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
        local saved = Artemis.DataStore.LoadNumber("Artemis_BagScale_" .. tostring(id), -1)
        if saved and saved > 0 then
            return NormalizeContainerScale(saved)
        end
        local def = Artemis.DataStore.LoadNumber("Artemis_DefaultBagScale", ContainerWindow.DEFAULT_SCALE)
        return NormalizeContainerScale(def)
    end
    return ContainerWindow.DEFAULT_SCALE
end

function ContainerWindow.ApplyContainerScale(id)
    if not id or id == 0 then return end
    local this = "ContainerWindow_" .. tostring(id)
    if not DoesWindowNameExist(this) then return end

    local winScale = ContainerWindow.GetContainerScale(id)
    WindowSetScale(this, winScale)

    local data = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local maxSlots = (data and data.numGridSockets) or 125
    for i = 1, maxSlots do
        local sock = this .. "GridViewSocket" .. i
        if DoesWindowNameExist(sock .. "Quantity") then
            WindowSetScale(sock .. "Quantity", 0.82 * winScale)
        end
    end

    local winW, _ = WindowGetDimensions(this)
    ContainerWindow.UpdateHeaderControls(id, winW or 252)
end

function ContainerWindow.SetContainerScale(id, newScale)
    if not id or id == 0 then return end
    local s = NormalizeContainerScale(newScale)
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
        Artemis.DataStore.SaveNumber("Artemis_BagScale_" .. tostring(id), s)
    end
    ContainerWindow.ApplyContainerScale(id)
end

function ContainerWindow.SetAllContainersScale(newScale)
    local s = NormalizeContainerScale(newScale)
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
        Artemis.DataStore.SaveNumber("Artemis_DefaultBagScale", s)
    end
    if ContainerWindow.OpenContainers then
        for cid, _ in pairs(ContainerWindow.OpenContainers) do
            if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
                Artemis.DataStore.SaveNumber("Artemis_BagScale_" .. tostring(cid), s)
            end
            ContainerWindow.ApplyContainerScale(cid)
        end
    end
end

function ContainerWindow.IsPlayerPrimaryBackpack(id)
    local numId = tonumber(id)
    if not numId or numId == 0 then
        return false
    end
    if ContainerWindow.PlayerBackpack and ContainerWindow.PlayerBackpack ~= 0 then
        return numId == ContainerWindow.PlayerBackpack
    end
    if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BACKPACK then
        local slot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        if slot and slot.objectId and slot.objectId ~= 0 then
            ContainerWindow.PlayerBackpack = slot.objectId
            return numId == slot.objectId
        end
    end
    if IsInPlayerBackPack and GetParentContainer then
        local ok1, inBp = pcall(IsInPlayerBackPack, numId)
        local ok2, parentId = pcall(GetParentContainer, numId)
        if ok1 and inBp and ok2 and (not parentId or parentId == 0) then
            ContainerWindow.PlayerBackpack = numId
            return true
        end
    end
    return false
end

function ContainerWindow.IsSplitEnabled()
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        return Artemis.Settings.Get("Container", "BackpackSplitEnabled", true) == true
    end
    return Artemis.DataStore.LoadBoolean("BackpackSplitGrid_Enabled", true) == true
end

function ContainerWindow.GetSplitTopRows()
    local rows = 3
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        rows = tonumber(Artemis.Settings.Get("Container", "BackpackSplitTopRows", 3)) or 3
    else
        rows = tonumber(Artemis.DataStore.LoadNumber("BackpackSplitGrid_TopRows", 3)) or 3
    end
    if rows < 2 then rows = 2 end
    if rows > 4 then rows = 4 end
    return math.floor(rows)
end

function ContainerWindow.SetSplitConfig(enabled, topRows)
    if enabled ~= nil then
        local bVal = (enabled == true)
        Artemis.DataStore.SaveBoolean("BackpackSplitGrid_Enabled", bVal)
        if Artemis and Artemis.Settings and Artemis.Settings.Set then
            Artemis.Settings.Set("Container", "BackpackSplitEnabled", bVal)
        end
    end
    if topRows ~= nil then
        local rVal = math.max(2, math.min(4, math.floor(tonumber(topRows) or 3)))
        Artemis.DataStore.SaveNumber("BackpackSplitGrid_TopRows", rVal)
        if Artemis and Artemis.Settings and Artemis.Settings.Set then
            Artemis.Settings.Set("Container", "BackpackSplitTopRows", rVal)
        end
    end
    ContainerWindow.RefreshRootBackpackLayout()
end

function ContainerWindow.IsSplitActive(id)
    if not ContainerWindow.IsPlayerPrimaryBackpack(id) then
        return false
    end
    local hybridMode = ContainerWindow.HybridModes[id] or "SA_Grid"
    if hybridMode ~= "SA_Grid" then
        return false
    end
    return ContainerWindow.IsSplitEnabled()
end

function ContainerWindow.RefreshRootBackpackLayout()
    local bpId = ContainerWindow.PlayerBackpack
    if (not bpId or bpId == 0) and ContainerWindow.OpenContainers then
        for cid, _ in pairs(ContainerWindow.OpenContainers) do
            if ContainerWindow.IsPlayerPrimaryBackpack(cid) then
                bpId = cid
                break
            end
        end
    end
    if bpId and bpId ~= 0 and DoesWindowNameExist("ContainerWindow_" .. bpId) then
        ContainerWindow.ApplyLayoutForMode(bpId)
        ContainerWindow.UpdateContents(bpId, false)
    end
end

function ContainerWindow.GetSavedGridDimensions(id)
    local isRootBp = ContainerWindow.IsPlayerPrimaryBackpack(id)
    local defRows  = isRootBp and 6 or 5
    local cols     = Artemis.DataStore.LoadNumber("Artemis_BagGridCols_" .. id, 5)
    local visRows  = Artemis.DataStore.LoadNumber("Artemis_BagGridRows_" .. id, defRows)
    cols    = math.max(3, math.min(12, math.floor(cols)))
    visRows = math.max(2, math.min(14, math.floor(visRows)))
    if ContainerWindow.IsSplitActive(id) then
        local topRows = ContainerWindow.GetSplitTopRows()
        if visRows < (topRows + 2) then
            visRows = topRows + 2
        end
    end
    return cols, visRows
end

function ContainerWindow.SaveGridDimensions(id, cols, visRows)
    cols    = math.max(3, math.min(12, math.floor(cols)))
    visRows = math.max(2, math.min(14, math.floor(visRows)))
    if ContainerWindow.IsSplitActive(id) then
        local topRows = ContainerWindow.GetSplitTopRows()
        if visRows < (topRows + 2) then
            visRows = topRows + 2
        end
    end
    Artemis.DataStore.SaveNumber("Artemis_BagGridCols_" .. id, cols)
    Artemis.DataStore.SaveNumber("Artemis_BagGridRows_" .. id, visRows)
end

function ContainerWindow.GetSavedListDimensions(id)
    local isRootBp = ContainerWindow.IsPlayerPrimaryBackpack(id)
    local listW = Artemis.DataStore.LoadNumber("Artemis_BagListW_" .. id, isRootBp and 336 or 324)
    local listH = Artemis.DataStore.LoadNumber("Artemis_BagListH_" .. id, 350)
    listW = math.max(280, math.min(680, math.floor(listW)))
    listH = math.max(210, math.min(820, math.floor(listH)))
    return listW, listH
end

function ContainerWindow.SaveListDimensions(id, listW, listH)
    listW = math.max(280, math.min(680, math.floor(listW)))
    listH = math.max(210, math.min(820, math.floor(listH)))
    Artemis.DataStore.SaveNumber("Artemis_BagListW_" .. id, listW)
    Artemis.DataStore.SaveNumber("Artemis_BagListH_" .. id, listH)
end

function ContainerWindow.UpdateListRowWidths(id, rowW)
    local this = "ContainerWindow_" .. id
    if not DoesWindowNameExist(this) then return end
    local data = WindowData.ContainerWindow[id]
    local numCreated = (data and data.numCreatedSlots) or 0
    rowW = math.max(240, rowW or 292)

    local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local rowOdd  = T.RowOddBG  or { r = 24, g = 34, b = 48, a = 0.76 }
    local rowEven = T.RowEvenBG or { r = 16, g = 22, b = 32, a = 0.72 }
    local nameCol = T.IsLightTheme and (T.TextPrimary or { r = 38, g = 18, b = 4 }) or { r = 240, g = 244, b = 248 }
    local parent = this .. "ListViewScrollChild"
    for i = 1, numCreated do
        local rowName = parent .. "Item" .. i
        if DoesWindowNameExist(rowName) then
            WindowSetDimensions(rowName, rowW, 46)
            if DoesWindowNameExist(rowName .. "RowBg") then
                local rc = ((i % 2) == 1) and rowOdd or rowEven
                WindowSetTintColor(rowName .. "RowBg", rc.r, rc.g, rc.b)
                WindowSetAlpha(rowName .. "RowBg", rc.a or 0.74)
                if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
                    Artemis.Theme.ApplyStripe(rowName .. "RowBg", 0.75, rc.a or 0.74)
                end
            end
            if DoesWindowNameExist(rowName .. "Name") then
                LabelSetTextColor(rowName .. "Name", nameCol.r, nameCol.g, nameCol.b)
            end
        end
    end
end

function ContainerWindow.ApplyLayoutForMode(id)
    local this = "ContainerWindow_" .. id
    if not DoesWindowNameExist(this) then return end

    local info = ContainerWindow.OpenContainers[id]
    local gumpID = (info and info.gumpID) or 60
    local hybridMode = ContainerWindow.HybridModes[id] or "SA_Grid"
    local engineMode = GetEngineModeForHybrid(hybridMode)
    ContainerWindow.ViewModes[id] = engineMode

    local winW, winH = 324, 350

    local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local chrBorder = T.WindowBorder or { r = 52, g = 68, b = 92, a = 0.95 }
    local chrBg     = T.ChromeBG     or { r = 18, g = 24, b = 34, a = 0.94 }

    if hybridMode == "2D_Freeform" then
        -- 2D Gump Background + C++ 1-dot FreeformView
        WindowSetShowing(this .. "Chrome", false)
        local freeScale = (SystemData and SystemData.FreeformInventory and SystemData.FreeformInventory.Scale) or 1.35
        winW, winH = ContainerWindow.SetupLegacyGumpArt(id, gumpID, freeScale)
        WindowSetShowing(this .. "GridView", false)
        WindowSetShowing(this .. "ListView", false)
        WindowSetShowing(this .. "FreeformView", true)
        if DoesWindowNameExist(this .. "GridSplitDivider") then
            WindowSetShowing(this .. "GridSplitDivider", false)
        end
        if DoesWindowNameExist(this .. "ResizeButton") then
            WindowSetShowing(this .. "ResizeButton", false)
        end

    elseif hybridMode == "SA_Grid" then
        -- Modern Flat Dark Slate Frame + Resizable GridView with Right-Side Vertical Scrollbar (or 2-Tier Split for Root Backpack)
        WindowSetShowing(this .. "LegacyContainerArt", false)
        WindowSetShowing(this .. "FreeformView", false)
        WindowSetShowing(this .. "ListView", false)
        WindowSetShowing(this .. "GridView", true)
        WindowSetShowing(this .. "Chrome", true)
        if DoesWindowNameExist(this .. "ResizeButton") then
            local canResize = (not ContainerWindow.SizeLocks[id]) and not (Artemis and Artemis.UILock)
            WindowSetShowing(this .. "ResizeButton", canResize)
        end
        if DoesWindowNameExist(this .. "ChromeBorder") then
            WindowSetTintColor(this .. "ChromeBorder", chrBorder.r, chrBorder.g, chrBorder.b)
            WindowSetAlpha(this .. "ChromeBorder", chrBorder.a or 0.95)
        end
        if DoesWindowNameExist(this .. "ChromeBg") then
            WindowSetTintColor(this .. "ChromeBg", chrBg.r, chrBg.g, chrBg.b)
            WindowSetAlpha(this .. "ChromeBg", chrBg.a or 0.94)
            if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
                Artemis.Theme.ApplyStripe(this .. "ChromeBg", 1.0, chrBg.a or 0.94)
            end
        end

        local cols, visRows = ContainerWindow.GetSavedGridDimensions(id)
        local childW = cols * 44
        local gridW  = childW + 16 -- 16px inside ScrollWindow on the right for the vertical scrollbar
        local gridH  = visRows * 44
        if ContainerWindow.IsSplitActive(id) then
            local topRows    = ContainerWindow.GetSplitTopRows()
            local botVisRows = math.max(2, visRows - topRows)
            gridH = (topRows * 44) + (botVisRows * 44) -- 0px extra divider offset: divider sits inside the standard 2px row gap so 44px pitch matches Paperdoll 1:1!
        end
        winW = math.max(196, gridW + 12) -- 8px left pad + gridW + 4px right pad (7 cols = 336px, matching PaperdollWindow 1:1!)
        winH = gridH + 77                -- 69px top pad + gridH + 8px bottom pad

        WindowSetDimensions(this, winW, winH)
        WindowClearAnchors(this .. "GridView")
        WindowAddAnchor(this .. "GridView", "topleft", this, "topleft", 8, 69)
        WindowSetDimensions(this .. "GridView", gridW, gridH)
        ContainerWindow.UpdateGridViewSockets(id, cols, gridW, gridH, false)

    elseif hybridMode == "List" then
        -- Modern Flat Dark Slate Frame + Resizable Scrollable ListView with Right-Side Vertical Scrollbar
        WindowSetShowing(this .. "LegacyContainerArt", false)
        WindowSetShowing(this .. "FreeformView", false)
        WindowSetShowing(this .. "GridView", false)
        WindowSetShowing(this .. "ListView", true)
        WindowSetShowing(this .. "Chrome", true)
        if DoesWindowNameExist(this .. "GridSplitDivider") then
            WindowSetShowing(this .. "GridSplitDivider", false)
        end
        if DoesWindowNameExist(this .. "ResizeButton") then
            local canResize = (not ContainerWindow.SizeLocks[id]) and not (Artemis and Artemis.UILock)
            WindowSetShowing(this .. "ResizeButton", canResize)
        end
        if DoesWindowNameExist(this .. "ChromeBorder") then
            WindowSetTintColor(this .. "ChromeBorder", chrBorder.r, chrBorder.g, chrBorder.b)
            WindowSetAlpha(this .. "ChromeBorder", chrBorder.a or 0.95)
        end
        if DoesWindowNameExist(this .. "ChromeBg") then
            WindowSetTintColor(this .. "ChromeBg", chrBg.r, chrBg.g, chrBg.b)
            WindowSetAlpha(this .. "ChromeBg", chrBg.a or 0.94)
            if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
                Artemis.Theme.ApplyStripe(this .. "ChromeBg", 1.0, chrBg.a or 0.94)
            end
        end

        winW, winH = ContainerWindow.GetSavedListDimensions(id)
        local listViewW = math.max(268, winW - 12)      -- 8px left pad + listViewW + 4px right pad
        local rowW      = math.max(250, listViewW - 16) -- 16px inside ScrollWindow on the right for the vertical scrollbar
        local listH     = math.max(144, winH - 77)
        local visRows   = math.max(3, math.floor((listH + 8) / 48))
        listH = visRows * 48
        winH  = listH + 77

        WindowSetDimensions(this, winW, winH)
        WindowClearAnchors(this .. "ListView")
        WindowAddAnchor(this .. "ListView", "topleft", this, "topleft", 8, 69)
        WindowSetDimensions(this .. "ListView", listViewW, listH)

        if info then
            info.listWidth  = rowW
            info.listHeight = listH
        end

        local data = WindowData.ContainerWindow[id]
        local numItems = (data and data.numItems) or 0
        ContainerWindow.UpdateListRowWidths(id, rowW)
        local maxScrollRows = math.max(0, numItems - visRows)
        local scrollChildH  = listH + (maxScrollRows * 48)
        local scrollChild   = this .. "ListViewScrollChild"
        local sizerName     = scrollChild .. "SplitSizer"
        if DoesWindowNameExist(sizerName) then
            WindowClearAnchors(sizerName)
            WindowAddAnchor(sizerName, "topleft", scrollChild, "topleft", 0, 0)
            WindowSetDimensions(sizerName, 1, scrollChildH)
            WindowSetShowing(sizerName, true)
        end
        WindowSetDimensions(scrollChild, rowW, scrollChildH)
        ScrollWindowUpdateScrollRect(this .. "ListView")
        ContainerWindow.UpdateListItemSlots(id)
    end

    ContainerWindow.ApplyContainerScale(id)
end

----------------------------------------------------------------
-- 5. Grid & List Socket Management + Viewport Row Clipping
----------------------------------------------------------------
-- Read Container module setting with fallback default=true
function ContainerWindow.GetGridOption(key)
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        return Artemis.Settings.Get("Container", key, true) == true
    end
    return true
end

function ContainerWindow.RefreshAllOpenGrids()
    for cid, _ in pairs(ContainerWindow.OpenContainers) do
        local win = "ContainerWindow_" .. cid
        if DoesWindowNameExist(win) and (ContainerWindow.ViewModes[cid] or "Grid") == "Grid" then
            local data = WindowData.ContainerWindow[cid]
            local maxSlots = (data and data.numGridSockets) or 125
            for i = 1, maxSlots do
                local isHov = (ContainerWindow.HoveredSlot and ContainerWindow.HoveredSlot.windowName == win and ContainerWindow.HoveredSlot.gridIndex == i)
                ContainerWindow.RefreshSlotVisualByIndex(win, i, isHov == true)
            end
        end
    end
end

function ContainerWindow.ApplyTheme()
    local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local chrBorder = T.WindowBorder or { r = 52, g = 68, b = 92, a = 0.95 }
    local chrBg     = T.ChromeBG     or { r = 18, g = 24, b = 34, a = 0.94 }
    local hdrBg     = T.HeaderBG     or { r = 14, g = 20, b = 30, a = 0.96 }
    if not ContainerWindow.OpenContainers then return end

    for cid, info in pairs(ContainerWindow.OpenContainers) do
        local win = "ContainerWindow_" .. cid
        if DoesWindowNameExist(win) then
            local winW = WindowGetDimensions(win)
            ContainerWindow.UpdateHeaderControls(cid, winW or 324)
            if DoesWindowNameExist(win .. "ChromeBorder") then
                WindowSetTintColor(win .. "ChromeBorder", chrBorder.r, chrBorder.g, chrBorder.b)
                WindowSetAlpha(win .. "ChromeBorder", chrBorder.a or 0.95)
            end
            if DoesWindowNameExist(win .. "ChromeBg") then
                WindowSetTintColor(win .. "ChromeBg", chrBg.r, chrBg.g, chrBg.b)
                WindowSetAlpha(win .. "ChromeBg", chrBg.a or 0.94)
                if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
                    Artemis.Theme.ApplyStripe(win .. "ChromeBg", 1.0, chrBg.a or 0.94)
                end
            end
            if DoesWindowNameExist(win .. "GridSplitDividerBg") then
                WindowSetTintColor(win .. "GridSplitDividerBg", hdrBg.r, hdrBg.g, hdrBg.b)
                WindowSetAlpha(win .. "GridSplitDividerBg", 0.96)
            end
            local mode = ContainerWindow.ViewModes[cid] or "Grid"
            if mode == "List" then
                ContainerWindow.UpdateListRowWidths(cid, (info and info.listWidth) or 280)
            elseif mode == "Grid" then
                local data = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
                local maxSlots = (data and data.numGridSockets) or 125
                for i = 1, maxSlots do
                    local isHov = (ContainerWindow.HoveredSlot and ContainerWindow.HoveredSlot.windowName == win and ContainerWindow.HoveredSlot.gridIndex == i)
                    ContainerWindow.RefreshSlotVisualByIndex(win, i, isHov == true)
                end
            end
        end
    end
end

-- Categorize an item for Grid Slot Color Framing:
--   "gold"       : Currency, Gold, Checks, Gems
--   "container"  : Sub-bags, Pouches, Boxes, Chests
--   "consumable" : Potions, Bandages, Scrolls, Spellbooks/Runebooks, Reagents, Ammo
--   "magic"      : Hued / Colored / Special Equipment & Artifacts
--   "standard"   : Normal Unhued Items
function ContainerWindow.ClassifyItemVisualCategory(item, objectId)
    if not item then
        return "empty"
    end
    local objType = tonumber(item.objectType) or 0
    local hueId   = tonumber(item.hueId) or 0
    local rawName = item.name and tostring(item.name) or ""

    -- 1. Gold / Currency / Gems
    if objType == 3821 or objType == 3824 or objType == 5359 or (objType >= 3855 and objType <= 3888) then
        return "gold"
    end
    if string.find(rawName, "ゴールド", 1, true) or string.find(rawName, "小切手", 1, true)
        or string.find(rawName, "Gold", 1, true) or string.find(rawName, "Check", 1, true) then
        return "gold"
    end

    -- 2. Sub-Containers / Bags / Pouches / Boxes
    if objType == 3701 or objType == 3702 or objType == 3705 or objType == 3706
        or objType == 2472 or objType == 2473 or objType == 2474 or objType == 2475
        or objType == 2476 or objType == 2477 or objType == 3712 or objType == 9909
        or (objType >= 3648 and objType <= 3651) then
        return "container"
    end
    if string.find(rawName, "バッグ", 1, true) or string.find(rawName, "ポーチ", 1, true)
        or string.find(rawName, "バックパック", 1, true) or string.find(rawName, "袋", 1, true)
        or string.find(rawName, "チェスト", 1, true) or string.find(rawName, "Bag", 1, true)
        or string.find(rawName, "Pouch", 1, true) or string.find(rawName, "Backpack", 1, true)
        or string.find(rawName, "Box", 1, true) or string.find(rawName, "Chest", 1, true) then
        return "container"
    end

    -- 3. Consumables / Books / Scrolls / Potions / Bandages / Reagents
    if objType == 3617 or objType == 3834 or objType == 8787 or objType == 8901
        or objType == 3903 or objType == 7163
        or (objType >= 3846 and objType <= 3854)
        or (objType >= 3962 and objType <= 3985)
        or (objType >= 7981 and objType <= 8044) then
        return "consumable"
    end
    if string.find(rawName, "ポーション", 1, true) or string.find(rawName, "包帯", 1, true)
        or string.find(rawName, "スクロール", 1, true) or string.find(rawName, "ブック", 1, true)
        or string.find(rawName, "本", 1, true) or string.find(rawName, "Potion", 1, true)
        or string.find(rawName, "Bandage", 1, true) or string.find(rawName, "Scroll", 1, true)
        or string.find(rawName, "Book", 1, true) then
        return "consumable"
    end

    -- 4. Magic / Special / Hued Items
    if hueId > 0 then
        return "magic"
    end

    -- 5. Standard Occupied Item
    return "standard"
end

-- Apply the 4 Modern Grid Slot Visual Enhancements (Each individually user-toggleable via Artemis.Settings "Container" module):
--   1. GridOccupancyContrast : Recessed dark empty slots vs. raised bright occupied tiles
--   2. GridCategoryColors    : Category / Rarity Color Frames (Gold / Container Amber / Consumable Teal / Magic Purple / Standard Steel)
--   3. GridHoverSpotlight    : Bright Ice-Cyan highlight on mouseover
--   4. GridNewItemHighlight  : Neon Mint-Green frame for newly acquired items until hovered
function ContainerWindow.ApplySlotVisualState(windowName, gridIndex, item, objectId, isHovered)
    if not windowName or not gridIndex then return end
    local socketName = windowName .. "GridViewSocket" .. gridIndex
    if not DoesWindowNameExist(socketName) then return end

    local containerId = WindowGetId(windowName)
    local isTransparent2D = (ContainerWindow.HybridModes[containerId] == "2D_Grid")
    local borderWin = socketName .. "Border"
    local bgWin     = socketName .. "SlotBg"

    local optContrast  = ContainerWindow.GetGridOption("GridOccupancyContrast")
    local optCatColors = ContainerWindow.GetGridOption("GridCategoryColors")
    local optHover     = ContainerWindow.GetGridOption("GridHoverSpotlight")
    local optNew       = ContainerWindow.GetGridOption("GridNewItemHighlight")

    local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
    local empBdr = T.SlotEmptyBorder    or { r = 30,  g = 40,  b = 56,  a = 0.48 }
    local empBg  = T.SlotEmptyBG        or { r = 10,  g = 14,  b = 22,  a = 0.66 }
    local occBdr = T.SlotOccupiedBorder or { r = 88,  g = 122, b = 168, a = 0.94 }
    local occBg  = T.SlotOccupiedBG     or { r = 26,  g = 36,  b = 54,  a = 0.92 }
    local hovBdr = T.SlotHoverBorder    or { r = 125, g = 240, b = 255, a = 1.00 }
    local hovBg  = T.SlotHoverBG        or { r = 46,  g = 68,  b = 98,  a = 0.98 }
    local uniBdr = T.WindowBorder       or { r = 52,  g = 68,  b = 92,  a = 0.90 }
    local uniBg  = T.BtnNormalBG        or { r = 24,  g = 32,  b = 46,  a = 0.88 }

    local br, bg, bb, ba
    local sr, sg, sb, sa

    if isHovered and optHover then
        -- [3] Hover Spotlight Feedback
        if item and objectId and objectId ~= 0 then
            br, bg, bb, ba = hovBdr.r, hovBdr.g, hovBdr.b, 1.00
            sr, sg, sb, sa = hovBg.r, hovBg.g, hovBg.b, (isTransparent2D and 0.68 or 0.98)
        else
            br, bg, bb, ba = occBdr.r, occBdr.g, occBdr.b, 0.82
            sr, sg, sb, sa = uniBg.r, uniBg.g, uniBg.b, (isTransparent2D and 0.40 or 0.85)
        end
    elseif not item or not objectId or objectId == 0 then
        -- [1] Empty Slot (Recessed low-contrast tile when GridOccupancyContrast is ON; classic uniform slot when OFF)
        if optContrast then
            if isTransparent2D then
                br, bg, bb, ba = 64, 56, 44, 0.26
                sr, sg, sb, sa = 8, 10, 14, 0.18
            else
                br, bg, bb, ba = empBdr.r, empBdr.g, empBdr.b, empBdr.a or 0.48
                sr, sg, sb, sa = empBg.r, empBg.g, empBg.b, empBg.a or 0.66
            end
        else
            if isTransparent2D then
                br, bg, bb, ba = 190, 165, 120, 0.35
                sr, sg, sb, sa = 14, 16, 22, 0.28
            else
                br, bg, bb, ba = uniBdr.r, uniBdr.g, uniBdr.b, 0.90
                sr, sg, sb, sa = uniBg.r, uniBg.g, uniBg.b, 0.88
            end
        end
    elseif optNew and ContainerWindow.NewItems and ContainerWindow.NewItems[objectId] then
        -- [4] NEW Item Highlight (Vibrant Neon Mint/Emerald until inspected)
        if T.IsLightTheme and not isTransparent2D then
            br, bg, bb, ba = 24, 168, 86, 1.00
            sr, sg, sb, sa = 212, 242, 220, 0.96
        else
            br, bg, bb, ba = 64, 255, 158, 1.00
            sr, sg, sb, sa = 20, 62, 44, (isTransparent2D and 0.64 or 0.95)
        end
    elseif optCatColors then
        -- [2] Category / Rarity Color Frame for Occupied Tile
        local cat = ContainerWindow.ClassifyItemVisualCategory(item, objectId)
        local occBgAlpha = isTransparent2D and 0.52 or (T.IsLightTheme and 0.95 or 0.92)
        if T.IsLightTheme and not isTransparent2D then
            if cat == "gold" then
                br, bg, bb, ba = 188, 128, 16, 0.98
                sr, sg, sb, sa = 248, 232, 184, occBgAlpha
            elseif cat == "container" then
                br, bg, bb, ba = 176, 94, 24, 0.98
                sr, sg, sb, sa = 244, 222, 186, occBgAlpha
            elseif cat == "consumable" then
                br, bg, bb, ba = 28, 134, 112, 0.96
                sr, sg, sb, sa = 218, 236, 224, occBgAlpha
            elseif cat == "magic" then
                br, bg, bb, ba = 126, 58, 188, 0.96
                sr, sg, sb, sa = 234, 222, 244, occBgAlpha
            else
                br, bg, bb, ba = occBdr.r, occBdr.g, occBdr.b, occBdr.a or 0.94
                sr, sg, sb, sa = occBg.r, occBg.g, occBg.b, occBgAlpha
            end
        elseif cat == "gold" then
            br, bg, bb, ba = 245, 196, 64, 0.96
            sr, sg, sb, sa = 52, 40, 16, occBgAlpha
        elseif cat == "container" then
            br, bg, bb, ba = 230, 142, 56, 0.96
            sr, sg, sb, sa = 48, 32, 18, occBgAlpha
        elseif cat == "consumable" then
            br, bg, bb, ba = 56, 204, 176, 0.95
            sr, sg, sb, sa = 18, 46, 46, occBgAlpha
        elseif cat == "magic" then
            br, bg, bb, ba = 178, 114, 250, 0.96
            sr, sg, sb, sa = 38, 26, 58, occBgAlpha
        else
            -- Standard occupied tile (Raised Theme Card)
            br, bg, bb, ba = occBdr.r, occBdr.g, occBdr.b, occBdr.a or 0.94
            sr, sg, sb, sa = occBg.r, occBg.g, occBg.b, occBgAlpha
        end
    else
        -- Occupied tile when Category Colors is OFF (Raised Theme Card if Occupancy Contrast is ON, or classic uniform slot if OFF)
        if optContrast then
            br, bg, bb, ba = occBdr.r, occBdr.g, occBdr.b, occBdr.a or 0.94
            sr, sg, sb, sa = occBg.r, occBg.g, occBg.b, (isTransparent2D and 0.50 or 0.92)
        else
            if isTransparent2D then
                br, bg, bb, ba = 190, 165, 120, 0.35
                sr, sg, sb, sa = 14, 16, 22, 0.28
            else
                br, bg, bb, ba = uniBdr.r, uniBdr.g, uniBdr.b, 0.90
                sr, sg, sb, sa = uniBg.r, uniBg.g, uniBg.b, 0.88
            end
        end
    end

    -- [5] Container & Loot Filter Visual Layer (Matched Highlight + Badge / Unmatched Dimming)
    local cfMod  = Artemis and Artemis.ContainerFilter
    local fltRes = (item and objectId and objectId ~= 0 and cfMod and cfMod.EvaluateSlot)
        and cfMod.EvaluateSlot(containerId, objectId, item) or nil

    local showGlow  = false
    local showBadge = false
    local iconAlpha = 1.0

    if fltRes then
        if fltRes.matched then
            showGlow  = true
            showBadge = (fltRes.badgeW ~= nil and fltRes.badgeW ~= L"")
            if not isHovered then
                br, bg, bb, ba = fltRes.r, fltRes.g, fltRes.b, 1.00
                if T.IsLightTheme and not isTransparent2D then
                    sr = math.min(255, math.floor(215 + fltRes.r * 0.15))
                    sg = math.min(255, math.floor(215 + fltRes.g * 0.15))
                    sb = math.min(255, math.floor(215 + fltRes.b * 0.15))
                    sa = 0.96
                else
                    sr = math.floor(fltRes.r * 0.24)
                    sg = math.floor(fltRes.g * 0.24)
                    sb = math.floor(fltRes.b * 0.24)
                    sa = isTransparent2D and 0.68 or 0.95
                end
            end
        elseif not fltRes.pending and cfMod.DimUnmatched and not isHovered then
            iconAlpha = 0.24
            br, bg, bb, ba = empBdr.r, empBdr.g, empBdr.b, 0.26
            sr, sg, sb, sa = empBg.r, empBg.g, empBg.b, (isTransparent2D and 0.14 or 0.45)
        end
    end

    -- [5b] TreasureHuntNavi Map / Nest / SOS Slot Highlight (Active when ContainerFilter is not overriding)
    local thnMod   = Artemis and Artemis.TreasureHuntNavi
    local thnStyle = (not fltRes and item and objectId and objectId ~= 0 and thnMod and thnMod.GetContainerItemStyle)
        and thnMod.GetContainerItemStyle(objectId, item.objectType) or nil
    if thnStyle then
        if thnStyle.badge and thnStyle.badge ~= "" then
            showBadge = true
        end
        if not isHovered and thnStyle.borderColor then
            br = thnStyle.borderColor.r or br
            bg = thnStyle.borderColor.g or bg
            bb = thnStyle.borderColor.b or bb
            ba = 0.98
        end
        if not isHovered and thnStyle.bgColor and not (T.IsLightTheme and not isTransparent2D) then
            sr = thnStyle.bgColor.r or sr
            sg = thnStyle.bgColor.g or sg
            sb = thnStyle.bgColor.b or sb
            sa = isTransparent2D and 0.55 or 0.92
        end
        if thnStyle.state == "completed" then
            iconAlpha = 0.62
        end
    end

    local glowWin  = socketName .. "FilterGlow"
    local badgeWin = socketName .. "FilterBadge"
    if DoesWindowNameExist(glowWin) then
        WindowSetShowing(glowWin, showGlow)
        if showGlow and fltRes then
            local edges = { "T", "B", "L", "R" }
            for e = 1, 4 do
                local ew = glowWin .. edges[e]
                if DoesWindowNameExist(ew) then
                    WindowSetTintColor(ew, fltRes.r, fltRes.g, fltRes.b)
                    WindowSetAlpha(ew, 0.98)
                end
            end
        end
    end
    if DoesWindowNameExist(badgeWin) then
        WindowSetShowing(badgeWin, showBadge)
        if showBadge and fltRes then
            local winScale = ContainerWindow.GetContainerScale(containerId)
            WindowSetScale(badgeWin, 0.68 * winScale)
            LabelSetText(badgeWin, fltRes.badgeW)
            LabelSetTextColor(badgeWin, fltRes.r, fltRes.g, fltRes.b)
        elseif showBadge and thnStyle then
            local winScale = ContainerWindow.GetContainerScale(containerId)
            WindowSetScale(badgeWin, 0.68 * winScale)
            LabelSetText(badgeWin, W(thnStyle.badge))
            local tc = thnStyle.tint or { r = 255, g = 215, b = 75 }
            LabelSetTextColor(badgeWin, tc.r, tc.g, tc.b)
        end
    end
    if DoesWindowNameExist(socketName .. "Icon") then
        WindowSetAlpha(socketName .. "Icon", iconAlpha)
    end
    if DoesWindowNameExist(socketName .. "IconMulti") then
        WindowSetAlpha(socketName .. "IconMulti", iconAlpha)
    end
    if DoesWindowNameExist(socketName .. "Quantity") then
        WindowSetAlpha(socketName .. "Quantity", iconAlpha)
    end

    if DoesWindowNameExist(borderWin) then
        WindowSetTintColor(borderWin, br, bg, bb)
        WindowSetAlpha(borderWin, ba)
    end
    if DoesWindowNameExist(bgWin) then
        WindowSetTintColor(bgWin, sr, sg, sb)
        WindowSetAlpha(bgWin, sa)
        if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
            Artemis.Theme.ApplyStripe(bgWin, isTransparent2D and 0.0 or 0.75, sa)
        end
    end
end

function ContainerWindow.RefreshSlotVisualByIndex(windowName, gridIndex, isHovered)
    if not windowName or not DoesWindowNameExist(windowName) or not gridIndex then return end
    local containerId = WindowGetId(windowName)
    if not containerId or containerId == 0 then return end
    if (ContainerWindow.ViewModes[containerId] or "Grid") ~= "Grid" then return end

    local slotNum = ContainerWindow.GetSlotNumFromGridIndex(containerId, gridIndex)
    local cData = WindowData.ContainerWindow[containerId]
    local objectId = (slotNum and cData and cData.ContainedItems and cData.ContainedItems[slotNum]) and cData.ContainedItems[slotNum].objectId or 0
    local item = (objectId and objectId ~= 0 and WindowData.ObjectInfo) and WindowData.ObjectInfo[objectId] or nil

    ContainerWindow.ApplySlotVisualState(windowName, gridIndex, item, objectId, isHovered == true)
end

function ContainerWindow.CreateGridViewSockets(dialog, lower, upper, isTransparent2D)
    local id = WindowGetId(dialog)
    local data = WindowData.ContainerWindow[id]
    local maxSlots = (data and data.maxSlots and data.maxSlots > 0) and data.maxSlots or 125

    lower = lower or 1
    upper = upper or math.min(maxSlots, ContainerWindow.MAX_INVENTORY_SLOTS)
    local parent = dialog .. "GridViewScrollChild"
    local winScale = ContainerWindow.GetContainerScale(id)

    for i = lower, upper do
        local socketName = dialog .. "GridViewSocket" .. i
        if not DoesWindowNameExist(socketName) then
            CreateWindowFromTemplate(socketName, "GridViewSocketTemplate", parent)
        end
        WindowSetId(socketName, i)
        WindowSetScale(socketName, winScale)
        if DoesWindowNameExist(socketName .. "Quantity") then
            WindowSetScale(socketName .. "Quantity", 0.82 * winScale)
        end
        if DoesWindowNameExist(socketName .. "FilterBadge") then
            WindowSetScale(socketName .. "FilterBadge", 0.68 * winScale)
            WindowSetShowing(socketName .. "FilterBadge", false)
        end
        if DoesWindowNameExist(socketName .. "FilterGlow") then
            WindowSetShowing(socketName .. "FilterGlow", false)
        end
        ContainerWindow.ApplySlotVisualState(dialog, i, nil, 0, false)

        if DoesWindowNameExist(socketName .. "IconMulti") then
            WindowSetShowing(socketName .. "IconMulti", false)
        end
        WindowSetShowing(socketName, false)
    end
end

-- Row-Anchored Slot Layout for 2-Tier Split Grid (Root Backpack) & Normal 1-Pane SA_Grid:
-- Anchors the first visible row directly to stationary GridView (or below $parentGridSplitDivider for lower pane)
-- while $parentSplitSizer inside GridViewScrollChild provides the exact scroll height for ScrollWindowUpdateScrollRect.
-- Guarantees 0px overflow above the header or below the bottom frame at any UI scale!
function ContainerWindow.UpdateGridItemSlots(id, scrollPos, reqBotRow)
    local this = "ContainerWindow_" .. id
    if not DoesWindowNameExist(this) then return end

    local gridViewName = this .. "GridView"
    local sbName       = gridViewName .. "Scrollbar"
    local dividerName  = this .. "GridSplitDivider"
    local info = ContainerWindow.OpenContainers[id]
    local data = WindowData.ContainerWindow[id]
    local numSockets = (data and data.numGridSockets) or (info and info.numGridSockets) or 125
    local cols = (info and info.slotsWide and info.slotsWide > 0) and info.slotsWide or 5
    local gridH = (info and info.gridHeight and info.gridHeight > 0) and info.gridHeight or 280

    -- Case A: Root Backpack 2-Tier Split Grid (Upper Fixed 2..4 Rows + Lower Scrollable Rows)
    if ContainerWindow.IsSplitActive(id) then
        local state = ContainerWindow.SplitState[id]
        if not state then return end

        local topRows     = state.topRows or ContainerWindow.GetSplitTopRows()
        local topSlots    = state.topSlots or (topRows * cols)
        local botVisRows  = state.botVisRows or 3
        local botActRows  = state.botActRows or math.max(1, math.ceil((numSockets - topSlots) / cols))
        local maxBotScrollRows = math.max(0, botActRows - botVisRows)

        local scrollOff = tonumber(scrollPos)
        if scrollOff == nil then
            scrollOff = ScrollWindowGetOffset(gridViewName) or 0
        end
        if scrollOff < 0 then scrollOff = 0 end
        local maxBotOff = VerticalScrollbarGetMaxScrollPosition(sbName) or 0

        local botStartRow = reqBotRow
        if botStartRow == nil then
            if maxBotOff > 0 and maxBotScrollRows > 0 then
                botStartRow = math.floor((scrollOff / maxBotOff) * maxBotScrollRows + 0.5)
                local prevOff = state.lastBotOff or 0
                local prevRow = state.botStartRow or 0
                if botStartRow == prevRow and math.abs(scrollOff - prevOff) >= 0.5 then
                    if scrollOff > prevOff then
                        botStartRow = prevRow + 1
                    else
                        botStartRow = prevRow - 1
                    end
                end
            else
                botStartRow = state.botStartRow or 0
            end
        end
        if botStartRow < 0 then botStartRow = 0 end
        if botStartRow > maxBotScrollRows then botStartRow = maxBotScrollRows end
        state.botStartRow = botStartRow
        state.lastBotOff  = scrollOff
        Artemis.DataStore.SaveNumber("ScrollGridBotRow" .. id, botStartRow)

        -- 1. Upper Fixed Rows (0 .. topRows - 1): Anchored directly to stationary gridViewName (never scrolls!)
        local prevTopLeftSock  = nil
        local lastTopLeftSock  = nil
        local lastTopRightSock = nil
        for topRowIdx = 0, topRows - 1 do
            local rowFirstIdx = topRowIdx * cols + 1
            local rowLastIdx  = math.min(topSlots, (topRowIdx + 1) * cols)
            local firstSock   = this .. "GridViewSocket" .. rowFirstIdx
            if DoesWindowNameExist(firstSock) then
                WindowClearAnchors(firstSock)
                if not prevTopLeftSock then
                    WindowAddAnchor(firstSock, "topleft", gridViewName, "topleft", 0, 0)
                else
                    WindowAddAnchor(firstSock, "bottomleft", prevTopLeftSock, "topleft", 0, 2)
                end
                prevTopLeftSock  = firstSock
                lastTopLeftSock  = firstSock
                lastTopRightSock = this .. "GridViewSocket" .. rowLastIdx
            end
            for i = rowFirstIdx, rowLastIdx do
                local sName = this .. "GridViewSocket" .. i
                if DoesWindowNameExist(sName) then
                    WindowSetShowing(sName, true)
                end
            end
        end

        -- 2. Horizontal Divider Line between Upper Fixed Pane and Lower Scrollable Pane
        -- Placed cleanly inside the standard 2px row gap (0px extra vertical offset so every row stays on the exact 44px pitch!)
        if DoesWindowNameExist(dividerName) and lastTopLeftSock and lastTopRightSock then
            WindowClearAnchors(dividerName)
            WindowAddAnchor(dividerName, "bottomleft", lastTopLeftSock, "topleft", 0, 0)
            WindowAddAnchor(dividerName, "bottomright", lastTopRightSock, "bottomright", 0, 2)
            if DoesWindowNameExist(dividerName .. "Bg") then
                local dT = (Artemis and Artemis.Config and Artemis.Config.Theme and Artemis.Config.Theme.HeaderBG) or { r = 14, g = 20, b = 30 }
                WindowSetTintColor(dividerName .. "Bg", dT.r, dT.g, dT.b)
                WindowSetAlpha(dividerName .. "Bg", 0.96)
            end
            if DoesWindowNameExist(dividerName .. "Line") then
                WindowSetTintColor(dividerName .. "Line", 46, 204, 128)
                WindowSetAlpha(dividerName .. "Line", 0.95)
            end
            WindowSetShowing(dividerName, true)
        end

        -- 3. Lower Scrollable Rows (botRowIdx = 0 .. botActRows - 1)
        local prevVisBotLeftSock = nil
        for botRowIdx = 0, botActRows - 1 do
            local rowFirstIdx = topSlots + botRowIdx * cols + 1
            local rowLastIdx  = math.min(numSockets, topSlots + (botRowIdx + 1) * cols)
            local isVis       = (botRowIdx >= botStartRow) and (botRowIdx < botStartRow + botVisRows)
            local firstSock   = this .. "GridViewSocket" .. rowFirstIdx
            if isVis and DoesWindowNameExist(firstSock) then
                WindowClearAnchors(firstSock)
                if not prevVisBotLeftSock then
                    WindowAddAnchor(firstSock, "bottomleft", lastTopLeftSock, "topleft", 0, 2)
                else
                    WindowAddAnchor(firstSock, "bottomleft", prevVisBotLeftSock, "topleft", 0, 2)
                end
                prevVisBotLeftSock = firstSock
            end
            for i = rowFirstIdx, rowLastIdx do
                local sName = this .. "GridViewSocket" .. i
                if DoesWindowNameExist(sName) then
                    WindowSetShowing(sName, isVis)
                end
            end
        end

        -- 4. Anchor right-side vertical scrollbar exclusively to the Lower Scrollable Pane
        if DoesWindowNameExist(sbName) then
            local topOffsetForBot = topRows * 44
            WindowClearAnchors(sbName)
            WindowAddAnchor(sbName, "topright", gridViewName, "topright", 0, topOffsetForBot)
            WindowAddAnchor(sbName, "bottomright", gridViewName, "bottomright", 0, 0)
            WindowSetShowing(sbName, maxBotScrollRows > 0)
        end
        return
    end

    -- Case B: Normal 1-Pane SA_Grid (All non-split containers & Root Backpack when Split is OFF)
    if DoesWindowNameExist(dividerName) then
        WindowSetShowing(dividerName, false)
    end
    if DoesWindowNameExist(sbName) then
        WindowClearAnchors(sbName)
        WindowAddAnchor(sbName, "topright", gridViewName, "topright", 0, 0)
        WindowAddAnchor(sbName, "bottomright", gridViewName, "bottomright", 0, 0)
    end

    local visRows = math.max(1, math.floor((gridH + 8) / 44))
    local totalRows = math.max(1, math.ceil(numSockets / cols))
    local maxScrollRows = math.max(0, totalRows - visRows)

    local scrollOff = tonumber(scrollPos)
    if scrollOff == nil then
        scrollOff = ScrollWindowGetOffset(gridViewName) or 0
    end
    if scrollOff < 0 then scrollOff = 0 end
    local maxOff = VerticalScrollbarGetMaxScrollPosition(sbName) or 0

    ContainerWindow.NormalGridState[id] = ContainerWindow.NormalGridState[id] or { startRow = 0, lastOff = 0 }
    local nState = ContainerWindow.NormalGridState[id]

    local startRow = 0
    if maxScrollRows > 0 and maxOff > 0 then
        startRow = math.floor((scrollOff / maxOff) * maxScrollRows + 0.5)
        local prevOff = nState.lastOff or 0
        local prevRow = nState.startRow or 0
        if startRow == prevRow and math.abs(scrollOff - prevOff) >= 0.5 then
            if scrollOff > prevOff then
                startRow = prevRow + 1
            else
                startRow = prevRow - 1
            end
        end
        if startRow < 0 then startRow = 0 end
        if startRow > maxScrollRows then startRow = maxScrollRows end
    end
    nState.startRow = startRow
    nState.lastOff  = scrollOff

    local prevVisLeftSock = nil
    for rowIdx = 0, totalRows - 1 do
        local rowFirstIdx = rowIdx * cols + 1
        local rowLastIdx  = math.min(numSockets, (rowIdx + 1) * cols)
        local isVis       = (rowIdx >= startRow) and (rowIdx < startRow + visRows)
        local firstSock   = this .. "GridViewSocket" .. rowFirstIdx
        if isVis and DoesWindowNameExist(firstSock) then
            WindowClearAnchors(firstSock)
            if not prevVisLeftSock then
                WindowAddAnchor(firstSock, "topleft", gridViewName, "topleft", 0, 0)
            else
                WindowAddAnchor(firstSock, "bottomleft", prevVisLeftSock, "topleft", 0, 2)
            end
            prevVisLeftSock = firstSock
        end
        for i = rowFirstIdx, rowLastIdx do
            local sName = this .. "GridViewSocket" .. i
            if DoesWindowNameExist(sName) then
                WindowSetShowing(sName, isVis)
            end
        end
    end
end

-- Row-Anchored Slot Layout for List View:
-- Anchors the first visible list row directly to stationary ListView while $parentSplitSizer inside
-- ListViewScrollChild provides the exact scroll height. Guarantees zero overflow above or below ListView!
function ContainerWindow.UpdateListItemSlots(id, scrollPos)
    local this = "ContainerWindow_" .. id
    if not DoesWindowNameExist(this) then return end

    local listViewName = this .. "ListView"
    local sbName       = listViewName .. "Scrollbar"
    local parent       = listViewName .. "ScrollChild"
    local info = ContainerWindow.OpenContainers[id]
    local data = WindowData.ContainerWindow[id]
    local numItems   = (data and data.numItems) or 0
    local numCreated = (data and data.numCreatedSlots) or numItems
    local listH      = (info and info.listHeight and info.listHeight > 0) and info.listHeight or 288
    local visRows    = math.max(1, math.floor((listH + 8) / 48))
    local maxScrollRows = math.max(0, numItems - visRows)

    local scrollOff = tonumber(scrollPos)
    if scrollOff == nil then
        scrollOff = ScrollWindowGetOffset(listViewName) or 0
    end
    if scrollOff < 0 then scrollOff = 0 end
    local maxOff = VerticalScrollbarGetMaxScrollPosition(sbName) or 0

    ContainerWindow.ListScrollState[id] = ContainerWindow.ListScrollState[id] or { startRow = 0, lastOff = 0 }
    local lState = ContainerWindow.ListScrollState[id]

    local startRow = 0
    if maxScrollRows > 0 and maxOff > 0 then
        startRow = math.floor((scrollOff / maxOff) * maxScrollRows + 0.5)
        local prevOff = lState.lastOff or 0
        local prevRow = lState.startRow or 0
        if startRow == prevRow and math.abs(scrollOff - prevOff) >= 0.5 then
            if scrollOff > prevOff then
                startRow = prevRow + 1
            else
                startRow = prevRow - 1
            end
        end
        if startRow < 0 then startRow = 0 end
        if startRow > maxScrollRows then startRow = maxScrollRows end
    end
    lState.startRow = startRow
    lState.lastOff  = scrollOff

    local prevVisRow = nil
    for i = 1, numCreated do
        local rowName = parent .. "Item" .. i
        if DoesWindowNameExist(rowName) then
            local rowIdx = i - 1
            local isVis  = (i <= numItems) and (rowIdx >= startRow) and (rowIdx < startRow + visRows)
            if isVis then
                WindowClearAnchors(rowName)
                if not prevVisRow then
                    WindowAddAnchor(rowName, "topleft", listViewName, "topleft", 0, 0)
                else
                    WindowAddAnchor(rowName, "bottomleft", prevVisRow, "topleft", 0, 2)
                end
                prevVisRow = rowName
            end
            WindowSetShowing(rowName, isVis)
        end
    end
end

function ContainerWindow.UpdateGridViewSockets(id, cols, gridW, gridH, isTransparent2D)
    local windowName = "ContainerWindow_" .. id
    if not DoesWindowNameExist(windowName) then return end

    local gridViewName = windowName .. "GridView"
    local scrollChild  = gridViewName .. "ScrollChild"
    local sizerName    = scrollChild .. "SplitSizer"
    local sbName       = gridViewName .. "Scrollbar"

    local data = WindowData.ContainerWindow[id]
    cols = math.max(1, cols or 5)
    local maxSlots = math.min((data and data.maxSlots and data.maxSlots > 0) and data.maxSlots or 125, ContainerWindow.MAX_INVENTORY_SLOTS)
    local rows = math.ceil(maxSlots / cols)
    local numSockets = cols * rows
    if numSockets > ContainerWindow.MAX_INVENTORY_SLOTS then
        numSockets = ContainerWindow.MAX_INVENTORY_SLOTS
    end
    rows = math.ceil(numSockets / cols)

    ContainerWindow.CreateGridViewSockets(windowName, 1, numSockets, isTransparent2D)
    if data then
        data.numGridSockets = numSockets
    end

    -- Anchor columns 2..cols horizontally to their left neighbor
    for i = 1, numSockets do
        local socketName = windowName .. "GridViewSocket" .. i
        if DoesWindowNameExist(socketName) then
            if cols > 1 and (i % cols) ~= 1 then
                WindowClearAnchors(socketName)
                WindowAddAnchor(socketName, "topright", windowName .. "GridViewSocket" .. (i - 1), "topleft", 2, 0)
            end
        end
    end

    -- Hide any leftover sockets beyond numSockets
    for i = numSockets + 1, ContainerWindow.MAX_INVENTORY_SLOTS do
        local extraSocket = windowName .. "GridViewSocket" .. i
        if DoesWindowNameExist(extraSocket) then
            WindowSetShowing(extraSocket, false)
        end
    end

    local childW = cols * 44
    local scrollChildH = rows * 44

    if ContainerWindow.IsSplitActive(id) then
        local _, visRows = ContainerWindow.GetSavedGridDimensions(id)
        local topRows    = ContainerWindow.GetSplitTopRows()
        if topRows >= rows then
            topRows = math.max(1, rows - 1)
        end
        local topSlots = topRows * cols
        if topSlots >= numSockets then
            topSlots = math.max(cols, numSockets - cols)
            topRows  = math.ceil(topSlots / cols)
        end
        local botSlots    = numSockets - topSlots
        local botActRows  = math.max(1, math.ceil(botSlots / cols))
        local botVisRows  = math.max(2, math.min(botActRows, visRows - topRows))
        local topPaneH    = topRows * 44
        local dividerGap  = 0 -- Divider sits inside the standard 2px row gap so 44px row pitch never shifts!
        gridH = topPaneH + dividerGap + (botVisRows * 44)

        local maxBotScrollRows = math.max(0, botActRows - botVisRows)
        scrollChildH = gridH + (maxBotScrollRows * 44)

        local savedBotRow = tonumber(Artemis.DataStore.LoadNumber("ScrollGridBotRow" .. id, 0)) or 0
        if savedBotRow < 0 then savedBotRow = 0 end
        if savedBotRow > maxBotScrollRows then savedBotRow = maxBotScrollRows end

        ContainerWindow.SplitState[id] = {
            active           = true,
            inSetup          = true,
            topRows          = topRows,
            topSlots         = topSlots,
            botVisRows       = botVisRows,
            botActRows       = botActRows,
            maxBotScrollRows = maxBotScrollRows,
            botStartRow      = savedBotRow,
            lastBotOff       = 0,
        }

        WindowSetDimensions(gridViewName, gridW, gridH)
        WindowSetDimensions(scrollChild, childW, scrollChildH)
        if DoesWindowNameExist(sizerName) then
            WindowClearAnchors(sizerName)
            WindowAddAnchor(sizerName, "topleft", scrollChild, "topleft", 0, 0)
            WindowSetDimensions(sizerName, 1, scrollChildH)
            WindowSetShowing(sizerName, true)
        end

        if ContainerWindow.OpenContainers[id] then
            ContainerWindow.OpenContainers[id].slotsWide      = cols
            ContainerWindow.OpenContainers[id].slotsHigh      = rows
            ContainerWindow.OpenContainers[id].gridHeight     = gridH
            ContainerWindow.OpenContainers[id].numGridSockets = numSockets
        end

        ScrollWindowUpdateScrollRect(gridViewName)
        local maxBotOff = VerticalScrollbarGetMaxScrollPosition(sbName) or 0
        local targetOff = (maxBotScrollRows > 0) and (savedBotRow * (maxBotOff / maxBotScrollRows)) or 0
        ScrollWindowSetOffset(gridViewName, targetOff)
        ContainerWindow.SplitState[id].lastBotOff = targetOff
        ContainerWindow.UpdateGridItemSlots(id, targetOff, savedBotRow)
        ContainerWindow.SplitState[id].inSetup = false
    else
        ContainerWindow.SplitState[id] = nil
        local visRows = math.max(1, math.floor(((gridH or 220) + 8) / 44))
        local maxScrollRows = math.max(0, rows - visRows)
        scrollChildH = (visRows * 44) + (maxScrollRows * 44)

        WindowSetDimensions(scrollChild, childW, scrollChildH)
        if DoesWindowNameExist(sizerName) then
            WindowClearAnchors(sizerName)
            WindowAddAnchor(sizerName, "topleft", scrollChild, "topleft", 0, 0)
            WindowSetDimensions(sizerName, 1, scrollChildH)
            WindowSetShowing(sizerName, true)
        end

        if ContainerWindow.OpenContainers[id] then
            ContainerWindow.OpenContainers[id].slotsWide      = cols
            ContainerWindow.OpenContainers[id].slotsHigh      = rows
            ContainerWindow.OpenContainers[id].gridHeight     = gridH or 220
            ContainerWindow.OpenContainers[id].numGridSockets = numSockets
        end

        ScrollWindowUpdateScrollRect(gridViewName)
        ContainerWindow.UpdateGridItemSlots(id)
    end
end

function ContainerWindow.CreateListViewSlots(dialog, low, high)
    local id = WindowGetId(dialog)
    local winScale = ContainerWindow.GetContainerScale(id)
    local parent = dialog .. "ListViewScrollChild"
    for i = low, high do
        local slotName = parent .. "Item" .. i
        if not DoesWindowNameExist(slotName) then
            CreateWindowFromTemplate(slotName, "ContainerItemTemplate", parent)
        end
        if DoesWindowNameExist(slotName .. "FilterBar") then
            WindowSetShowing(slotName .. "FilterBar", false)
        end
        WindowSetId(slotName, i)
        WindowSetId(slotName .. "Icon", i)
        WindowSetScale(slotName, winScale)
        WindowClearAnchors(slotName)
        if i == 1 then
            WindowAddAnchor(slotName, "topleft", parent, "topleft", 0, 0)
        else
            WindowAddAnchor(slotName, "bottomleft", parent .. "Item" .. (i - 1), "topleft", 0, 2)
        end
    end
end

function ContainerWindow.HideAllContents(parent, numItems)
    if not DoesWindowNameExist(parent) then return end
    local id = WindowGetId(parent)
    local data = WindowData.ContainerWindow[id]
    local maxSlots = (data and data.numGridSockets) or 125

    for i = 1, maxSlots do
        local sock = parent .. "GridViewSocket" .. i
        if DoesWindowNameExist(sock .. "Icon") then
            DynamicImageSetTexture(sock .. "Icon", "", 0, 0)
            if DoesWindowNameExist(sock .. "IconMulti") then
                DynamicImageSetTexture(sock .. "IconMulti", "", 0, 0)
                WindowSetShowing(sock .. "IconMulti", false)
            end
            LabelSetText(sock .. "Quantity", L"")
            local isHov = (ContainerWindow.HoveredSlot and ContainerWindow.HoveredSlot.windowName == parent and ContainerWindow.HoveredSlot.gridIndex == i)
            ContainerWindow.ApplySlotVisualState(parent, i, nil, 0, isHov == true)
        end
    end
    for i = 1, (numItems or 0) do
        local row = parent .. "ListViewScrollChildItem" .. i
        if DoesWindowNameExist(row) then
            LabelSetText(row .. "Name", L"")
            DynamicImageSetTexture(row .. "Icon", "", 0, 0)
            if DoesWindowNameExist(row .. "FilterBar") then
                WindowSetShowing(row .. "FilterBar", false)
            end
            WindowSetAlpha(row, 1.0)
            WindowSetShowing(row, false)
        end
    end
end

----------------------------------------------------------------
-- 6. Populating Container Contents & Items
----------------------------------------------------------------
function ContainerWindow.UpdateContents(id, forceUpdate)
    local this = "ContainerWindow_" .. id
    if not DoesWindowNameExist(this) then return end

    local data = WindowData.ContainerWindow[id]
    if not data then return end

    local info = ContainerWindow.OpenContainers[id]
    if info then info.inUpdate = true end

    local contents = data.ContainedItems
    local numItems = data.numItems or 0
    local numCreatedSlots = data.numCreatedSlots or 0

    if numItems > numCreatedSlots then
        ContainerWindow.CreateListViewSlots(this, numCreatedSlots + 1, numItems)
        data.numCreatedSlots = numItems
    end

    local hybridMode = ContainerWindow.HybridModes[id] or "SA_Grid"
    local engineMode = GetEngineModeForHybrid(hybridMode)
    ContainerWindow.ViewModes[id] = engineMode

    ContainerWindow.HideAllContents(this, data.numCreatedSlots)

    -- Update Title, Item Count badge & Container Self-Icon cleanly using Artemis.W
    local rawCName = (data.containerName and data.containerName ~= L"" and data.containerName ~= "") and Artemis.S(data.containerName) or "Container"
    LabelSetText(this .. "Title", W(string.format("%s (%d)", rawCName, numItems)))
    ContainerWindow.UpdateContainerHeaderIcon(id)

    ContainerWindow.ReleaseRegisteredObjects(id, false)
    ContainerWindow.RegisteredItems[id] = {}

    -- Track Known vs. Newly Acquired Items for [4] NEW Item Highlight
    ContainerWindow.KnownItems      = ContainerWindow.KnownItems      or {}
    ContainerWindow.NewItems        = ContainerWindow.NewItems        or {}
    ContainerWindow.ItemLocationMap = ContainerWindow.ItemLocationMap or {}
    local isFirstSeed = (ContainerWindow.KnownItems[id] == nil)
    if isFirstSeed then
        ContainerWindow.KnownItems[id] = {}
    end
    local now = (Interface and Interface.TimeSinceLogin) or 0
    local isRecentSplit = (DragWindow and (DragWindow.PendingSplitInfo ~= nil or DragWindow.SplitDragSource ~= nil or (DragWindow.LastSplitTimestamp and (now - DragWindow.LastSplitTimestamp) < 1.5))) == true
    local isWithinInitialOpenWindow = isFirstSeed or (forceUpdate == true) or isRecentSplit or ((now - ((info and info.openTime) or 0)) < 0.75)

    for i = 1, numItems do
        local entry = contents and contents[i]
        if entry and entry.objectId and entry.objectId ~= 0 then
            local oid = entry.objectId
            ContainerWindow.ItemLocationMap[oid] = {
                containerId = id,
                gridIndex   = tonumber(entry.gridIndex) or i,
                slotNum     = i,
            }
            if not ContainerWindow.KnownItems[id][oid] then
                ContainerWindow.KnownItems[id][oid] = true
                if not isWithinInitialOpenWindow then
                    ContainerWindow.NewItems[oid] = true
                end
            end
        end
    end

    if engineMode ~= "Freeform" then
        ContainerWindow.SavedGridIndices     = ContainerWindow.SavedGridIndices     or {}
        ContainerWindow.PendingDropGridIndex = ContainerWindow.PendingDropGridIndex or {}
        ContainerWindow.SavedGridIndices[id]     = ContainerWindow.SavedGridIndices[id]     or {}
        ContainerWindow.PendingDropGridIndex[id] = ContainerWindow.PendingDropGridIndex[id] or {}
        local savedMap   = ContainerWindow.SavedGridIndices[id]
        local pendingMap = ContainerWindow.PendingDropGridIndex[id]

        -- Determine highest gridIndex needed so lower-row items are never clamped into Row 1
        local highestNeededSlot = (data and data.maxSlots and data.maxSlots > 0) and data.maxSlots or 125
        for i = 1, numItems do
            local entry = contents and contents[i]
            local oid   = entry and entry.objectId
            if oid and oid ~= 0 then
                local rawG = tonumber(entry.gridIndex) or 0
                local savG = tonumber(savedMap[oid]) or 0
                local pndG = tonumber(pendingMap[oid]) or 0
                local bestG = math.max(rawG, savG, pndG)
                if bestG > highestNeededSlot and bestG <= ContainerWindow.MAX_INVENTORY_SLOTS then
                    highestNeededSlot = bestG
                end
            end
        end
        if data and (not data.maxSlots or data.maxSlots < highestNeededSlot) then
            data.maxSlots = math.min(highestNeededSlot, ContainerWindow.MAX_INVENTORY_SLOTS)
        end

        if engineMode == "Grid" and (not data.numGridSockets or data.numGridSockets < highestNeededSlot) then
            local cols  = (info and info.slotsWide) or 5
            local gridH = (info and info.gridHeight) or 220
            ContainerWindow.UpdateGridViewSockets(id, cols, cols * 44 + 16, gridH, hybridMode == "2D_Grid")
        end

        -- Multi-pass grid slot assignment so items with invalid/duplicate gridIndex never steal occupied slots
        -- or shift existing rows upward
        local usedGridSlots = {}
        local assignedSlots = {}
        local maxGridSlots  = math.max((data and data.numGridSockets) or 125, highestNeededSlot)
        if maxGridSlots > ContainerWindow.MAX_INVENTORY_SLOTS then
            maxGridSlots = ContainerWindow.MAX_INVENTORY_SLOTS
        end

        -- Pass 0: Honor explicit user drop target slot (PendingDropGridIndex) first
        for i = 1, numItems do
            local item = contents and contents[i]
            local oid  = item and item.objectId
            if oid and oid ~= 0 then
                local pndG = tonumber(pendingMap[oid])
                pendingMap[oid] = nil
                if pndG and pndG >= 1 and pndG <= maxGridSlots and not usedGridSlots[pndG] then
                    assignedSlots[i]    = pndG
                    usedGridSlots[pndG] = true
                    savedMap[oid]       = pndG
                end
            end
        end

        -- Pass 1A: Preserve existing items whose C++ gridIndex matches their previously known slot
        for i = 1, numItems do
            if not assignedSlots[i] then
                local item = contents and contents[i]
                local oid  = item and item.objectId
                if oid and oid ~= 0 then
                    local gIdx = tonumber(item.gridIndex)
                    local savG = tonumber(savedMap[oid])
                    if gIdx and savG and gIdx == savG and gIdx >= 1 and gIdx <= maxGridSlots and not usedGridSlots[gIdx] then
                        assignedSlots[i]    = gIdx
                        usedGridSlots[gIdx] = true
                    end
                end
            end
        end

        -- Pass 1B: Reserve valid, non-colliding C++ gridIndex values
        for i = 1, numItems do
            if not assignedSlots[i] then
                local item = contents and contents[i]
                local oid  = item and item.objectId
                if oid and oid ~= 0 then
                    local gIdx = tonumber(item.gridIndex)
                    if gIdx and gIdx >= 1 and gIdx <= maxGridSlots and not usedGridSlots[gIdx] then
                        assignedSlots[i]    = gIdx
                        usedGridSlots[gIdx] = true
                        savedMap[oid]       = gIdx
                    end
                end
            end
        end

        -- Pass 2: Resolve items with invalid (<=0 or >maxGridSlots) or colliding gridIndex
        -- Prefer their previously known savedMap[oid] slot if free; otherwise pick the first free slot
        for i = 1, numItems do
            local item = contents and contents[i]
            local oid  = item and item.objectId
            if oid and oid ~= 0 then
                local gIdx = assignedSlots[i]
                if not gIdx then
                    local savG = tonumber(savedMap[oid])
                    if savG and savG >= 1 and savG <= maxGridSlots and not usedGridSlots[savG] then
                        gIdx = savG
                    else
                        for candidate = 1, maxGridSlots do
                            if not usedGridSlots[candidate] then
                                gIdx = candidate
                                break
                            end
                        end
                        gIdx = gIdx or math.min(i, maxGridSlots)
                    end
                    assignedSlots[i]    = gIdx
                    usedGridSlots[gIdx] = true
                    savedMap[oid]       = gIdx
                end

                item.gridIndex = gIdx

                ContainerWindow.ItemLocationMap[oid] = {
                    containerId = id,
                    gridIndex   = gIdx,
                    slotNum     = i,
                }

                ContainerWindow.RegisteredItems[id][oid] = true
                ContainerWindow.EnsureObjectInfo(oid, false)
                ContainerWindow.UpdateObject(this, oid)
            end
        end

        if engineMode == "List" then
            local listViewName = this .. "ListView"
            local scrollChild  = listViewName .. "ScrollChild"
            local sizerName    = scrollChild .. "SplitSizer"
            local listW        = (info and info.listWidth) or 280
            local listH        = (info and info.listHeight) or 288
            local visRows      = math.max(1, math.floor((listH + 8) / 48))
            local maxScrollRows = math.max(0, numItems - visRows)
            local scrollChildH  = listH + (maxScrollRows * 48)
            ContainerWindow.UpdateListRowWidths(id, listW)
            if DoesWindowNameExist(sizerName) then
                WindowClearAnchors(sizerName)
                WindowAddAnchor(sizerName, "topleft", scrollChild, "topleft", 0, 0)
                WindowSetDimensions(sizerName, 1, scrollChildH)
                WindowSetShowing(sizerName, true)
            end
            WindowSetDimensions(scrollChild, listW, scrollChildH)
            ScrollWindowUpdateScrollRect(listViewName)
            ContainerWindow.UpdateListItemSlots(id)
        else
            ContainerWindow.UpdateGridItemSlots(id)
        end
    end

    if info then
        info.dirty    = 0
        info.inUpdate = false
    end

    -- If this container is itself a sub-container inside another open container (e.g. backpack),
    -- immediately refresh its slot in the parent container so its bottom-left item count stays in sync!
    if ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[id] then
        local parentId = ContainerWindow.ItemLocationMap[id].containerId
        if parentId and parentId ~= 0 and parentId ~= id and DoesWindowNameExist("ContainerWindow_" .. parentId) then
            ContainerWindow.UpdateObject("ContainerWindow_" .. parentId, id)
        end
    end

    if numItems > 0 then
        local isCorpseCont = (data and data.isCorpse == true) or (info and info.isCorpse == true)
        if isCorpseCont and info and not info.autoLootTriggered then
            info.autoLootTriggered = true
            if Artemis and Artemis.Agents and Artemis.Agents.OnContainerOpened then
                pcall(Artemis.Agents.OnContainerOpened, id, true)
            end
        end
    end

    -- Notify ObjectHandleWindow so ground handles immediately hide confirmed 0-Item boxes or mark opened chests
    if ObjectHandleWindow and ObjectHandleWindow.NotifyContainerState then
        local isCorpseFlag = (data and data.isCorpse == true) or (info and info.isCorpse == true)
        ObjectHandleWindow.NotifyContainerState(id, numItems, isCorpseFlag)
    end

    local curWinW, _ = WindowGetDimensions(this)
    if curWinW and curWinW > 0 then
        ContainerWindow.UpdateHeaderControls(id, curWinW)
    end
end

-- Extract the item count of a sub-container (bag/pouch/box/chest/quiver) located inside a container grid.
-- Returns numeric item count (including 0 for empty bags), or nil if not a container / not yet loaded.
function ContainerWindow.GetSubContainerItemCount(objectId, item, containerId, forceRefresh)
    if not objectId or objectId == 0 then
        return nil
    end

    -- 1. If the sub-container is currently open, WindowData.ContainerWindow[objectId].numItems is live and authoritative
    if ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[objectId]
        and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
        and WindowData.ContainerWindow[objectId].numItems ~= nil then
        return tonumber(WindowData.ContainerWindow[objectId].numItems)
    end

    -- 2. Inspect ItemProperties for Container Contents TIDs (1072241/1073839/1073840/1073841) or Quiver Ammo (1075085)
    if WindowData and WindowData.ItemProperties then
        local isHovered = (WindowData.ItemProperties.CurrentHover == objectId)
        if forceRefresh and not isHovered and WindowData.ItemProperties[objectId] and UnregisterWindowData then
            pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
        end
        local wasRegistered = (WindowData.ItemProperties[objectId] ~= nil)
        if not wasRegistered and RegisterWindowData then
            pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
        end

        local data = WindowData.ItemProperties[objectId]
        if data and data.PropertiesTids and #data.PropertiesTids > 0 then
            local contQty = nil
            local ammoQty = nil
            local params = data.PropertiesTidsParams
            if params then
                for i = 1, #params do
                    local p = params[i]
                    local pStr = (p ~= nil) and tostring(p) or ""
                    if string.sub(pStr, 1, 1) == "@" then
                        local tidNum = tonumber(string.sub(pStr, 2))
                        if tidNum == 1072241 or tidNum == 1073839 or tidNum == 1073840 or tidNum == 1073841 then
                            local raw = string.gsub(tostring(params[i + 1] or ""), ",", "")
                            local q = tonumber(raw)
                            if q ~= nil then
                                contQty = q
                            end
                        elseif tidNum == 1075085 then
                            local raw = string.gsub(tostring(params[i + 1] or ""), ",", "")
                            local q = tonumber(raw)
                            if q ~= nil then
                                ammoQty = q
                            end
                        end
                    end
                end
            end

            if contQty == nil and ammoQty == nil and ItemProperties and ItemProperties.BuildParamsArray and ItemPropertiesInfo and ItemPropertiesInfo.QuantityTid then
                local pMap = ItemProperties.BuildParamsArray(data)
                if pMap then
                    for j = 1, #data.PropertiesTids do
                        local tid = data.PropertiesTids[j]
                        local tok = ItemPropertiesInfo.QuantityTid[tid]
                        if tok and pMap[tid] and pMap[tid][tok] then
                            local raw = string.gsub(tostring(pMap[tid][tok]), ",", "")
                            local q = tonumber(raw)
                            if q ~= nil then
                                contQty = q
                                break
                            end
                        end
                    end
                end
            end

            if not isHovered and UnregisterWindowData then
                pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
            end
            if ContainerWindow.PendingSubContProps then
                ContainerWindow.PendingSubContProps[objectId] = nil
            end

            if ammoQty ~= nil then
                return ammoQty
            elseif contQty ~= nil then
                return contQty
            end
        else
            -- PropertiesTids not yet populated by C++ engine; if this is a container item, keep registered and poll on FastTick
            if containerId and containerId ~= 0 and ContainerWindow.ClassifyItemVisualCategory(item, objectId) == "container" then
                ContainerWindow.PendingSubContProps = ContainerWindow.PendingSubContProps or {}
                if not ContainerWindow.PendingSubContProps[objectId] then
                    ContainerWindow.PendingSubContProps[objectId] = {
                        containerId = containerId,
                        attempts    = 0,
                        nextCheckAt = ((Interface and Interface.TimeSinceLogin) or 0) + 0.08,
                    }
                end
            elseif not wasRegistered and not isHovered and UnregisterWindowData then
                pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
            end
        end
    end

    -- 3. Fallback to cached WindowData.ContainerWindow[objectId] if previously opened
    if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
        and WindowData.ContainerWindow[objectId].numItems ~= nil then
        return tonumber(WindowData.ContainerWindow[objectId].numItems)
    end

    return nil
end

function ContainerWindow.UpdateObject(windowName, updateId)
    if not DoesWindowNameExist(windowName) or not updateId or updateId == 0 then
        return
    end
    local containerId = WindowGetId(windowName)
    if not containerId or containerId == 0 then
        return
    end

    local cData = WindowData.ContainerWindow[containerId]
    if not cData or not cData.ContainedItems then
        return
    end

    local viewMode = ContainerWindow.ViewModes[containerId] or "Grid"
    if viewMode == "Freeform" then
        return
    end

    -- Verify updateId belongs to this container's ContainedItems (never rely on item.containerId which can be 0 on first packet)
    local listIndex = 0
    local gridIndex = 1
    for i = 1, (cData.numItems or 0) do
        local entry = cData.ContainedItems[i]
        if entry and entry.objectId == updateId then
            listIndex = i
            gridIndex = (entry.gridIndex and entry.gridIndex >= 1) and entry.gridIndex or i
            break
        end
    end
    if listIndex == 0 then
        return
    end

    ContainerWindow.RegisteredItems[containerId] = ContainerWindow.RegisteredItems[containerId] or {}
    ContainerWindow.RegisteredItems[containerId][updateId] = true
    local item = ContainerWindow.EnsureObjectInfo(updateId, false)
    if not item then
        return
    end

    if viewMode == "List" then
        local rowName = windowName .. "ListViewScrollChildItem" .. listIndex
        if DoesWindowNameExist(rowName) then
            local dispName = item.name or L""
            if item.quantity and item.quantity > 1 then
                dispName = towstring(item.quantity) .. L" " .. dispName
            end
            local T_list  = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
            local nameCol = T_list.IsLightTheme and (T_list.TextPrimary or { r = 38, g = 18, b = 4 }) or { r = 240, g = 244, b = 248 }
            local cfMod   = Artemis and Artemis.ContainerFilter
            local fltRes  = (cfMod and cfMod.EvaluateSlot) and cfMod.EvaluateSlot(containerId, updateId, item) or nil
            local barWin  = rowName .. "FilterBar"
            if fltRes and fltRes.matched then
                if fltRes.badgeW and fltRes.badgeW ~= L"" then
                    dispName = W("[") .. fltRes.badgeW .. W("] ") .. dispName
                end
                nameCol = { r = fltRes.r, g = fltRes.g, b = fltRes.b }
                if DoesWindowNameExist(barWin) then
                    WindowSetTintColor(barWin, fltRes.r, fltRes.g, fltRes.b)
                    WindowSetAlpha(barWin, 0.98)
                    WindowSetShowing(barWin, true)
                end
                WindowSetAlpha(rowName, 1.0)
            elseif fltRes and (not fltRes.pending) and cfMod.DimUnmatched then
                if DoesWindowNameExist(barWin) then
                    WindowSetShowing(barWin, false)
                end
                WindowSetAlpha(rowName, 0.30)
            else
                if DoesWindowNameExist(barWin) then
                    WindowSetShowing(barWin, false)
                end
                WindowSetAlpha(rowName, 1.0)
            end
            LabelSetText(rowName .. "Name", dispName)
            LabelSetTextColor(rowName .. "Name", nameCol.r, nameCol.g, nameCol.b)
            WindowSetShowing(rowName .. "Name", true)
            if (item.iconName and item.iconName ~= "") or (item.objectType and item.objectType > 0) then
                item.id = updateId
                EquipmentData.UpdateItemIcon(rowName .. "Icon", item)
                WindowSetShowing(rowName .. "Icon", true)
            end
            local info = ContainerWindow.OpenContainers[containerId]
            if info and info.inUpdate then
                WindowSetShowing(rowName, true)
            else
                ContainerWindow.UpdateListItemSlots(containerId)
            end
        end
    elseif viewMode == "Grid" then
        local sockName = windowName .. "GridViewSocket" .. gridIndex
        local iconName = sockName .. "Icon"
        local isHov = (ContainerWindow.HoveredSlot and ContainerWindow.HoveredSlot.windowName == windowName and ContainerWindow.HoveredSlot.gridIndex == gridIndex)
        ContainerWindow.ApplySlotVisualState(windowName, gridIndex, item, updateId, isHov == true)

        if DoesWindowNameExist(iconName) and ((item.iconName and item.iconName ~= "") or (item.objectType and item.objectType > 0)) then
            item.id = updateId
            EquipmentData.UpdateItemIcon(iconName, item)
            if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.GetContainerItemStyle then
                local thnSt = Artemis.TreasureHuntNavi.GetContainerItemStyle(updateId, item.objectType)
                if thnSt and thnSt.tint and ((tonumber(thnSt.tint.r) or 0) > 0 or (tonumber(thnSt.tint.g) or 0) > 0 or (tonumber(thnSt.tint.b) or 0) > 0) then
                    WindowSetTintColor(iconName, thnSt.tint.r, thnSt.tint.g, thnSt.tint.b)
                end
            end

            WindowClearAnchors(iconName)
            WindowAddAnchor(iconName, "center", sockName, "center", 0, 0)
            WindowSetShowing(iconName, true)

            if item.quantity and item.quantity > 1 then
                local hasAlias = EquipmentData and EquipmentData.HasStackVisualAlias and EquipmentData.HasStackVisualAlias(item.objectType)
                if DoesWindowNameExist(iconName .. "Multi") then
                    if not hasAlias and item.objectType ~= 3821 and item.objectType ~= 3824 and item.objectType ~= 3818 then
                        EquipmentData.UpdateItemIcon(iconName .. "Multi", item)
                        WindowClearAnchors(iconName .. "Multi")
                        WindowAddAnchor(iconName .. "Multi", "center", sockName, "center", 3, 3)
                        WindowSetShowing(iconName .. "Multi", true)
                    else
                        WindowSetShowing(iconName .. "Multi", false)
                    end
                end
                LabelSetText(sockName .. "Quantity", towstring(item.quantity))
            else
                if DoesWindowNameExist(iconName .. "Multi") then
                    WindowSetShowing(iconName .. "Multi", false)
                end
                local subCnt = ContainerWindow.GetSubContainerItemCount(updateId, item, containerId)
                if subCnt ~= nil then
                    LabelSetText(sockName .. "Quantity", towstring(subCnt))
                else
                    LabelSetText(sockName .. "Quantity", L"")
                end
            end
        end
    end
end

function ContainerWindow.MiniModelUpdate()
    local id = WindowData.UpdateInstanceId
    if not id or not ContainerWindow.OpenContainers[id] then return end
    if ContainerWindow.OpenContainers[id].inUpdate then return end
    ContainerWindow.OpenContainers[id].dirty = 1
end

function ContainerWindow.HandleUpdateObjectEvent()
    local updateId = WindowData.UpdateInstanceId
    if not updateId or updateId == 0 then return end

    if ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[updateId] then
        ContainerWindow.UpdateContainerHeaderIcon(updateId)
    end

    for id, _ in pairs(ContainerWindow.OpenContainers) do
        if ContainerWindow.RegisteredItems[id] and ContainerWindow.RegisteredItems[id][updateId] then
            ContainerWindow.UpdateObject("ContainerWindow_" .. id, updateId)
        end
    end
end

----------------------------------------------------------------
-- 7. Mode Switching, Context Menu & Art Bag Lock Handlers
----------------------------------------------------------------
function ContainerWindow.SetHybridMode(id, newMode)
    if not id or id == 0 then return end
    if ContainerWindow.ArtLocks[id] and newMode ~= "2D_Freeform" then
        if Artemis.Log then
            Artemis.Log("Art Lock is active on bag " .. tostring(id) .. ". Click [Lock] before switching to Grid/List.")
        end
        return
    end

    local prevMode = ContainerWindow.HybridModes[id] or "SA_Grid"
    ContainerWindow.SaveContainerMode(id, newMode)

    -- Always keep LegacyContainers=true while Artemis is running so C++ maintains freeformcontainer_texture<id>
    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
        if not SystemData.Settings.Interface.LegacyContainers then
            SystemData.Settings.Interface.LegacyContainers = true
            if UserSettingsChanged then
                pcall(UserSettingsChanged)
            end
        end
    end

    -- Only reopen if switching into 2D_Freeform on a container that was originally opened BEFORE LegacyContainers=true took effect.
    -- If hasFreeformTexture is already true (which is true for all containers opened in Artemis), switch 100% in-place without closing!
    local info = ContainerWindow.OpenContainers[id]
    if newMode == "2D_Freeform" and prevMode ~= "2D_Freeform" and not (info and info.hasFreeformTexture) then
        local this = "ContainerWindow_" .. id
        ContainerWindow.FreeformReady = ContainerWindow.FreeformReady or {}
        ContainerWindow.FreeformReady[id] = true
        ContainerWindow.PendingReopen = ContainerWindow.PendingReopen or {}
        ContainerWindow.PendingReopen[id] = {
            reopenAt   = ((Interface and Interface.TimeSinceLogin) or 0) + 0.08,
            targetMode = "2D_Freeform",
            attempts   = 0,
        }
        if DoesWindowNameExist(this) then
            DestroyWindow(this)
        end
        return
    end

    ContainerWindow.ApplyLayoutForMode(id)
    ContainerWindow.UpdateContents(id, true)
end

function ContainerWindow.ToggleView()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if not id or id == 0 then return end

    if ContainerWindow.ArtLocks[id] then
        if Artemis.Log then
            Artemis.Log("Bag " .. tostring(id) .. " is Art-Locked (Lock:ON). Click [Lock:ON] to unlock.")
        end
        return
    end

    local cur = ContainerWindow.HybridModes[id] or "SA_Grid"
    local nextMode = "SA_Grid"
    if cur == "SA_Grid" then
        nextMode = "2D_Freeform"
    elseif cur == "2D_Freeform" then
        nextMode = "List"
    else
        nextMode = "SA_Grid"
    end

    ContainerWindow.SetHybridMode(id, nextMode)
end

function ContainerWindow.BuildScaleSubmenu(id)
    local curScale = ContainerWindow.GetContainerScale(id)
    local curPct   = math.floor(curScale * 100 + 0.5)
    local scaleSub = {
        { str = W("70%"),         flags = 0, returnCode = "bag_scale_70",  param = id, pressed = (curPct == 70)  },
        { str = W("75%"),         flags = 0, returnCode = "bag_scale_75",  param = id, pressed = (curPct == 75)  },
        { str = W("80%"),         flags = 0, returnCode = "bag_scale_80",  param = id, pressed = (curPct == 80)  },
        { str = W("85%"),         flags = 0, returnCode = "bag_scale_85",  param = id, pressed = (curPct == 85)  },
        { str = W("90%"),         flags = 0, returnCode = "bag_scale_90",  param = id, pressed = (curPct == 90)  },
        { str = W("95%"),         flags = 0, returnCode = "bag_scale_95",  param = id, pressed = (curPct == 95)  },
        { str = W("100% (標準)"), flags = 0, returnCode = "bag_scale_100", param = id, pressed = (curPct == 100) },
        { str = W("この倍率を全バッグに適用 (標準に設定)"), flags = 0, returnCode = "bag_scale_all", param = id, pressed = false },
    }
    return scaleSub, curPct
end

function ContainerWindow.OpenViewContextMenu(idOpt)
    local id = tonumber(idOpt)
    if not id or id == 0 then
        local dialog = WindowUtils.GetActiveDialog()
        id = WindowGetId(dialog)
    end
    if not id or id == 0 or not ContextMenu then return end

    local cur = ContainerWindow.HybridModes[id] or "SA_Grid"
    local isLocked     = (ContainerWindow.ArtLocks[id] == true)
    local isSizeLocked = (ContainerWindow.SizeLocks[id] == true)
    local isPosLocked  = (ContainerWindow.PosLocks[id] == true)
    local isRootBp = ContainerWindow.IsPlayerPrimaryBackpack(id)
    local scaleSub, curPct = ContainerWindow.BuildScaleSubmenu(id)

    ContextMenu.CleanUp()
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ バッグ表示倍率 (" .. tostring(curPct) .. "%)"), 0, 0, id, false, scaleSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("1. SA Grid (モダン枠 + グリッド)"), isLocked and 1 or 0, "mode_SA_Grid", id, cur == "SA_Grid")
    ContextMenu.CreateLuaContextMenuItemWithString(W("2. 2D Free (2Dカバン自由配置)"), 0, "mode_2D_Freeform", id, cur == "2D_Freeform")
    ContextMenu.CreateLuaContextMenuItemWithString(W("3. List (リスト一覧表示)"), isLocked and 1 or 0, "mode_List", id, cur == "List")
    if isRootBp and cur == "SA_Grid" then
        local splitEn   = ContainerWindow.IsSplitEnabled()
        local splitRows = ContainerWindow.GetSplitTopRows()
        ContextMenu.CreateLuaContextMenuItemWithString(W("[2段組み] ON / OFF 切替 (現在:" .. (splitEn and "ON" or "OFF") .. ")"), 0, "split_toggle", id, splitEn)
        ContextMenu.CreateLuaContextMenuItemWithString(W("  上段固定: 2行"), 0, "split_rows_2", id, splitEn and splitRows == 2)
        ContextMenu.CreateLuaContextMenuItemWithString(W("  上段固定: 3行 (標準)"), 0, "split_rows_3", id, splitEn and splitRows == 3)
        ContextMenu.CreateLuaContextMenuItemWithString(W("  上段固定: 4行"), 0, "split_rows_4", id, splitEn and splitRows == 4)
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("[位置ロック] ガンプ位置を固定"), 0, "toggle_poslock", id, isPosLocked)
    ContextMenu.CreateLuaContextMenuItemWithString(W("[サイズロック] バッグの枠サイズを固定"), 0, "toggle_sizelock", id, isSizeLocked)
    ContextMenu.CreateLuaContextMenuItemWithString(W("[表示ロック] カバンアート保護ロック"), 0, "toggle_artlock", id, isLocked)
    if not isRootBp then
        local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
        local resetLbl = (openInfo and openInfo.isCorpse)
            and "[位置リセット] 死体の基準位置を初期値に戻す"
            or "[位置リセット] 個別位置を解除して自動配置に戻す"
        ContextMenu.CreateLuaContextMenuItemWithString(W(resetLbl), 0, "reset_bag_pos", id, false)
    end
    local cfMenu = Artemis and Artemis.ContainerFilter
    if cfMenu then
        local fltNow = cfMenu.ShouldFilterContainer and cfMenu.ShouldFilterContainer(id)
        local dimNow = (cfMenu.DimUnmatched == true)
        ContextMenu.CreateLuaContextMenuItemWithString(W("★ コンテナ・戦利品フィルター設定..."), 0, "open_loot_filter", id, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("[抽出] この袋のフィルター適用 (現在:" .. (fltNow and "ON" or "OFF") .. ")"), 0, "toggle_bag_filter_override", id, fltNow == true)
        ContextMenu.CreateLuaContextMenuItemWithString(W("[減光] 条件外アイテムを暗くする"), 0, "toggle_loot_dim", id, dimNow)
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("[既定] このモードを通常袋の標準にする"), 0, "set_default_bag", id, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("バッグを閉じる (Close)"), 0, "bag_close", id, false)
    ContextMenu.ActivateLuaContextMenu(ContainerWindow.ViewContextMenuCallback)
end

function ContainerWindow.ViewContextMenuCallback(returnCode, param)
    local id = tonumber(param) or 0
    if id == 0 then return end

    if type(returnCode) == "string" and string.find(returnCode, "^bag_scale_") and returnCode ~= "bag_scale_all" then
        local pct = tonumber(string.sub(returnCode, 11))
        if pct then
            ContainerWindow.SetContainerScale(id, pct / 100.0)
        end
        return
    elseif returnCode == "bag_scale_all" then
        local curScale = ContainerWindow.GetContainerScale(id)
        ContainerWindow.SetAllContainersScale(curScale)
        return
    elseif returnCode == "bag_close" then
        if id and id ~= 0 and ContainerWindow.IsPlayerPrimaryBackpack(id) then
            if ContainerWindow.PendingReopen then
                ContainerWindow.PendingReopen[id] = nil
            end
            ContainerWindow.SetBackpackOpenState(false)
        end
        local win = "ContainerWindow_" .. tostring(id)
        if DoesWindowNameExist(win) then
            DestroyWindow(win)
        end
        return
    elseif returnCode == "mode_SA_Grid" then
        ContainerWindow.SetHybridMode(id, "SA_Grid")
    elseif returnCode == "mode_2D_Freeform" then
        ContainerWindow.SetHybridMode(id, "2D_Freeform")
    elseif returnCode == "mode_List" then
        ContainerWindow.SetHybridMode(id, "List")
    elseif returnCode == "split_toggle" then
        ContainerWindow.SetSplitConfig(not ContainerWindow.IsSplitEnabled(), nil)
    elseif returnCode == "split_rows_2" then
        ContainerWindow.SetSplitConfig(true, 2)
    elseif returnCode == "split_rows_3" then
        ContainerWindow.SetSplitConfig(true, 3)
    elseif returnCode == "split_rows_4" then
        ContainerWindow.SetSplitConfig(true, 4)
    elseif returnCode == "split_scroll_bottom" then
        ContainerWindow.ScrollBottomPaneToEnd(id)
    elseif returnCode == "split_scroll_top" then
        ContainerWindow.ScrollBottomPaneToTop(id)
    elseif returnCode == "toggle_poslock" then
        ContainerWindow.TogglePosLockById(id)
    elseif returnCode == "toggle_sizelock" then
        ContainerWindow.ToggleSizeLockById(id)
    elseif returnCode == "toggle_artlock" then
        ContainerWindow.ToggleArtLockById(id)
    elseif returnCode == "reset_bag_pos" then
        ContainerWindow.ResetContainerPosition(id)
    elseif returnCode == "open_loot_filter" then
        if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.OpenWindow then
            Artemis.ContainerFilter.OpenWindow()
        end
    elseif returnCode == "toggle_bag_filter_override" then
        if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleContainerOverride then
            Artemis.ContainerFilter.ToggleContainerOverride(id)
        end
    elseif returnCode == "toggle_loot_dim" then
        if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleDimUnmatched then
            Artemis.ContainerFilter.ToggleDimUnmatched()
        end
    elseif returnCode == "set_default_bag" then
        local cur = ContainerWindow.HybridModes[id] or "SA_Grid"
        Artemis.DataStore.SaveString("Artemis_DefaultBagMode", cur)
    end
end

----------------------------------------------------------------
-- Container Loot Filter Visual Refresh & Header Button Handlers
----------------------------------------------------------------
function ContainerWindow.RefreshContainerFilterVisuals(id)
    id = tonumber(id) or 0
    if id == 0 then return end
    local winName = "ContainerWindow_" .. id
    if not DoesWindowNameExist(winName) then return end

    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local viewMode = ContainerWindow.ViewModes[id] or "Grid"
    if cData and cData.ContainedItems then
        local nItems = cData.numItems or 0
        if viewMode == "List" then
            for i = 1, nItems do
                local ent = cData.ContainedItems[i]
                if ent and ent.objectId and ent.objectId ~= 0 then
                    ContainerWindow.UpdateObject(winName, ent.objectId)
                end
            end
        elseif viewMode == "Grid" then
            for i = 1, nItems do
                local ent = cData.ContainedItems[i]
                local oid = ent and ent.objectId
                local gIdx = ent and tonumber(ent.gridIndex)
                if oid and oid ~= 0 and gIdx and gIdx >= 1 then
                    local item = WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
                    local isHov = (ContainerWindow.HoveredSlot and ContainerWindow.HoveredSlot.windowName == winName and ContainerWindow.HoveredSlot.gridIndex == gIdx)
                    ContainerWindow.ApplySlotVisualState(winName, gIdx, item, oid, isHov == true)
                end
            end
        end
    end

    local winW, _ = WindowGetDimensions(winName)
    if winW and winW > 0 then
        ContainerWindow.UpdateHeaderControls(id, winW)
    end
end

function ContainerWindow.RefreshAllFilteredContainers()
    if not ContainerWindow.OpenContainers then return end
    for cid, _ in pairs(ContainerWindow.OpenContainers) do
        ContainerWindow.RefreshContainerFilterVisuals(cid)
    end
end

function ContainerWindow.OnFilterDimClick()
    if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleDimUnmatched then
        Artemis.ContainerFilter.ToggleDimUnmatched()
    end
end

function ContainerWindow.OnFilterDimRClick()
    if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleWindow then
        Artemis.ContainerFilter.ToggleWindow()
    end
end

function ContainerWindow.OnFilterCfgClick()
    if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleWindow then
        Artemis.ContainerFilter.ToggleWindow()
    end
end

function ContainerWindow.OnFilterCfgRClick()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if id and id ~= 0 and Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleContainerOverride then
        Artemis.ContainerFilter.ToggleContainerOverride(id)
    end
end

function ContainerWindow.FilterDimMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local btn = dialog .. "FilterDimBtn"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    local dimOn = (Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.DimUnmatched) == true
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W(dimOn and "[減光: ON] 条件外アイテムを暗転表示中" or "[減光: OFF] 全アイテム通常輝度で表示中"),
        body       = W("左クリック: 条件に一致しないアイテムの減光 (Dim) を 1クリックで ON / OFF 切替\n右クリック: コンテナ・戦利品フィルター設定ウィンドウを開く"),
    })
end

function ContainerWindow.FilterCfgMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local btn = dialog .. "FilterCfgBtn"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    local cf = Artemis and Artemis.ContainerFilter
    local active = (cf and cf.ShouldFilterContainer and cf.ShouldFilterContainer(id)) == true
    local pIdx   = (cf and cf.ActivePresetIdx) or 1
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W(string.format("[抽出] 戦利品フィルター (%s / プリセット%d)", active and "この袋で有効" or "この袋で無効", pIdx)),
        body       = W("左クリック: コンテナ・戦利品フィルター設定 (条件カスタマイズ・色・プリセット切替) を開く\n右クリック: この袋単体のフィルター適用を強制 ON / OFF 切替 (サブ袋の整理にも便利!)"),
    })
end

function ContainerWindow.OnSplitButtonClick()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if not id or id == 0 then return end
    local en = ContainerWindow.IsSplitEnabled()
    ContainerWindow.SetSplitConfig(not en, nil)
end

function ContainerWindow.OnSplitButtonRightClick()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if not id or id == 0 or not ContextMenu then return end

    local splitEn   = ContainerWindow.IsSplitEnabled()
    local splitRows = ContainerWindow.GetSplitTopRows()
    local scaleSub, curPct = ContainerWindow.BuildScaleSubmenu(id)

    ContextMenu.CleanUp()
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ バッグ表示倍率 (" .. tostring(curPct) .. "%)"), 0, 0, id, false, scaleSub)
    ContextMenu.CreateLuaContextMenuItemWithString(W("2段組み表示: " .. (splitEn and "ON -> OFF (通常1段)にする" or "OFF -> ON (2段組み)にする")), 0, "split_toggle", id, splitEn)
    ContextMenu.CreateLuaContextMenuItemWithString(W("上段の固定行数: 2行"), 0, "split_rows_2", id, splitEn and splitRows == 2)
    ContextMenu.CreateLuaContextMenuItemWithString(W("上段の固定行数: 3行 (標準)"), 0, "split_rows_3", id, splitEn and splitRows == 3)
    ContextMenu.CreateLuaContextMenuItemWithString(W("上段の固定行数: 4行"), 0, "split_rows_4", id, splitEn and splitRows == 4)
    ContextMenu.CreateLuaContextMenuItemWithString(W("下段を一番下 (末尾) へ移動"), 0, "split_scroll_bottom", id, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("下段を一番上 (先頭) へ移動"), 0, "split_scroll_top", id, false)
    ContextMenu.ActivateLuaContextMenu(ContainerWindow.ViewContextMenuCallback)
end

function ContainerWindow.ScrollBottomPaneToEnd(id)
    id = id or ContainerWindow.PlayerBackpack
    if not id or id == 0 then return end
    local gridViewName = "ContainerWindow_" .. id .. "GridView"
    local sbName       = gridViewName .. "Scrollbar"
    if not DoesWindowNameExist(gridViewName) then return end

    ScrollWindowUpdateScrollRect(gridViewName)
    local maxOff = VerticalScrollbarGetMaxScrollPosition(sbName) or 0
    local state  = ContainerWindow.SplitState[id]
    if state and state.active then
        local maxBotRows = state.maxBotScrollRows or 0
        state.inSetup = true
        ScrollWindowSetOffset(gridViewName, maxOff)
        state.inSetup = false
        Artemis.DataStore.SaveNumber("ScrollGridBotRow" .. id, maxBotRows)
        ContainerWindow.UpdateGridItemSlots(id, maxOff, maxBotRows)
    else
        ScrollWindowSetOffset(gridViewName, maxOff)
        ContainerWindow.UpdateGridItemSlots(id, maxOff)
    end
end

function ContainerWindow.ScrollBottomPaneToTop(id)
    id = id or ContainerWindow.PlayerBackpack
    if not id or id == 0 then return end
    local gridViewName = "ContainerWindow_" .. id .. "GridView"
    if not DoesWindowNameExist(gridViewName) then return end

    local state = ContainerWindow.SplitState[id]
    if state and state.active then
        state.inSetup = true
        ScrollWindowSetOffset(gridViewName, 0)
        state.inSetup = false
        Artemis.DataStore.SaveNumber("ScrollGridBotRow" .. id, 0)
        ContainerWindow.UpdateGridItemSlots(id, 0, 0)
    else
        ScrollWindowSetOffset(gridViewName, 0)
        ContainerWindow.UpdateGridItemSlots(id, 0)
    end
end

function ContainerWindow.SplitButtonMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local btn = dialog .. "SplitButton"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    local splitEn   = ContainerWindow.IsSplitEnabled()
    local splitRows = ContainerWindow.GetSplitTopRows()
    local statusStr = splitEn and ("ON (上段" .. tostring(splitRows) .. "行固定 + 下段スクロール)") or "OFF (通常1段グリッド)"
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W("バックパック 2段組みグリッド (" .. statusStr .. ")"),
        body       = W("左クリック: 2段組み表示 ON / OFF 切替\n右クリック: 上段の固定行数変更 (2行 / 3行 / 4行)・下段の先頭/末尾ジャンプ"),
    })
end

function ContainerWindow.SplitButtonMouseOverEnd()
    ContainerWindow.ViewButtonMouseOverEnd()
end

function ContainerWindow.ToggleArtLockById(id)
    if not id or id == 0 then return end
    local newLock = not (ContainerWindow.ArtLocks[id] == true)
    ContainerWindow.ArtLocks[id] = newLock
    Artemis.DataStore.SaveBoolean("Artemis_BagArtLock_" .. id, newLock)

    if newLock then
        -- Locking Art Bag automatically switches & pins it to 2D_Freeform (and reopens if needed so C++ renders freeform texture)
        ContainerWindow.SetHybridMode(id, "2D_Freeform")
    else
        local this = "ContainerWindow_" .. id
        if DoesWindowNameExist(this) then
            local w, _ = WindowGetDimensions(this)
            ContainerWindow.UpdateHeaderControls(id, w)
        end
    end
end

function ContainerWindow.ToggleArtLock()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    ContainerWindow.ToggleArtLockById(id)
end

function ContainerWindow.ToggleSizeLockById(id)
    if not id or id == 0 then return end
    local newLock = not (ContainerWindow.SizeLocks[id] == true)
    ContainerWindow.SizeLocks[id] = newLock
    Artemis.DataStore.SaveBoolean("Artemis_BagSizeLock_" .. id, newLock)

    local this = "ContainerWindow_" .. id
    if DoesWindowNameExist(this) then
        local w, _ = WindowGetDimensions(this)
        ContainerWindow.UpdateHeaderControls(id, w)
    end
end

function ContainerWindow.ToggleSizeLock()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    ContainerWindow.ToggleSizeLockById(id)
end

function ContainerWindow.TogglePosLockById(id)
    if not id or id == 0 then return end
    local newLock = not (ContainerWindow.PosLocks[id] == true)
    ContainerWindow.PosLocks[id] = newLock
    Artemis.DataStore.SaveBoolean("Artemis_BagPosLock_" .. id, newLock)

    local this = "ContainerWindow_" .. id
    if DoesWindowNameExist(this) then
        local w, _ = WindowGetDimensions(this)
        ContainerWindow.UpdateHeaderControls(id, w)
    end
end

function ContainerWindow.TogglePosLock()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    ContainerWindow.TogglePosLockById(id)
end

function ContainerWindow.OnArtShieldClick()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if Artemis.Log then
        Artemis.Log("Bag " .. tostring(id) .. " is protected by [Lock:ON]. Click [Lock:ON] in header to move items.")
    end
end

function ContainerWindow.ViewButtonMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local cur = ContainerWindow.HybridModes[id] or "SA_Grid"
    local btn = dialog .. "ViewButton"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W("表示モード切替 (" .. GetHybridBadgeText(cur) .. ")"),
        body       = W("左クリック: 3モード順送り切替 (SA Grid -> 2D Free -> List)\n右クリック: モード直接選択メニュー (袋単位で記憶・Cepaと共有)"),
    })
end

function ContainerWindow.ViewButtonMouseOverEnd()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if id and id ~= 0 and DoesWindowNameExist(dialog) then
        local w, _ = WindowGetDimensions(dialog)
        ContainerWindow.UpdateHeaderControls(id, w)
    end
    if ItemProperties and ItemProperties.ClearMouseOverItem then
        ItemProperties.ClearMouseOverItem()
    end
end

function ContainerWindow.ArtLockMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local isLocked = (ContainerWindow.ArtLocks[id] == true)
    local btn = dialog .. "ArtLockButton"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = isLocked and W("バックパック表示・中身ロック [保護中 (LOCK)]") or W("バックパック表示・中身ロック [解除中 (FREE)]"),
        body       = W("左クリック: 表示モードと中身の保護ロックを ON / OFF 切替\nONにすると『2D Freeform』に固定され、誤ドラッグやGrid移動によるカバンアート崩壊を防止します。"),
    })
end

function ContainerWindow.ArtLockMouseOverEnd()
    ContainerWindow.ViewButtonMouseOverEnd()
end

function ContainerWindow.SizeLockMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local isSizeLocked = (ContainerWindow.SizeLocks[id] == true)
    local btn = dialog .. "SizeLockButton"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = isSizeLocked and W("バックパックのサイズ固定 [固定中 (LOCK)]") or W("バックパックのサイズ固定 [変更可 (FREE)]"),
        body       = W("左クリック: バックパックのウィンドウサイズ (列数×行数) 固定を ON / OFF 切替\nONにすると右下のリサイズグリップが非表示になり、誤操作による枠サイズ変更を防ぎます。"),
    })
end

function ContainerWindow.SizeLockMouseOverEnd()
    ContainerWindow.ViewButtonMouseOverEnd()
end

function ContainerWindow.PosLockMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local isPosLocked = (ContainerWindow.PosLocks[id] == true)
    local btn = dialog .. "PosLockButton"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = isPosLocked and W("ガンプの位置固定 [ピン留め中 (LOCK)]") or W("ガンプの位置固定 [移動可 (FREE)]"),
        body       = W("左クリック: このコンテナの画面上の位置固定 (ピン留め) を ON / OFF 切替\nONにすると誤ドラッグによるウィンドウ移動を防ぎます。"),
    })
end

function ContainerWindow.PosLockMouseOverEnd()
    ContainerWindow.ViewButtonMouseOverEnd()
end

function ContainerWindow.LootAllTooltip()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local btn = dialog .. "LootAll"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W("[Loot] ActionGate 一括回収 (Loot All)"),
        body       = W("コンテナ内の全アイテムを ActionGate キューに登録し、\n0.65秒間隔で安全・確実にバックパックへ回収します。"),
    })
end

function ContainerWindow.LootAllMouseOverEnd()
    ContainerWindow.ViewButtonMouseOverEnd()
end

function ContainerWindow.AgentOrgTooltip()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local btn = dialog .. "AgentOrg"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    local busy = (Artemis and Artemis.ActionGate and Artemis.ActionGate.IsBusy and Artemis.ActionGate.IsBusy()) == true
    local pIdx = (Artemis and Artemis.Agents and Artemis.Agents.ActiveProfile and Artemis.Agents.ActiveProfile.org) or 1
    local pObj = Artemis and Artemis.Agents and Artemis.Agents.Profiles and Artemis.Agents.Profiles.org and Artemis.Agents.Profiles.org[pIdx]
    local pName = (pObj and pObj.name) or ("整理 #" .. tostring(pIdx))
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W(busy and "[■停止] ActionGate アイテム移動を緊急停止" or string.format("[整理] オーガナイザー実行 (%s)", pName)),
        body       = W(busy
            and "左クリック: 現在実行中の ActionGate アイテム移動キューを即座にすべて停止・消去します。\n右クリック: エージェントメニューを開く"
            or "左クリック: このコンテナ内のアイテムを選択中の整理プロファイルに従って仕分け・回収します。\n右クリック: 整理プロファイル切替 ／ この袋を収納先に指定 ／ 補充実行 ／ 管理画面を開く"),
    })
end

function ContainerWindow.AgentOrgMouseOverEnd()
    ContainerWindow.ViewButtonMouseOverEnd()
end

function ContainerWindow.AgentRestockTooltip()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local btn = dialog .. "AgentRestock"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    local pIdx = (Artemis and Artemis.Agents and Artemis.Agents.ActiveProfile and Artemis.Agents.ActiveProfile.res) or 1
    local pObj = Artemis and Artemis.Agents and Artemis.Agents.Profiles and Artemis.Agents.Profiles.res and Artemis.Agents.Profiles.res[pIdx]
    local pName = (pObj and pObj.name) or ("補充 #" .. tostring(pIdx))
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W(string.format("[補充] ワンクリック差分補充 (%s)", pName)),
        body       = W("左クリック: このコンテナからメインバックパックへ、目標個数に対する不足分だけを自動計算して補充します。\n右クリック: 補充プロファイル切替 ／ この箱を補充元に指定 ／ 管理画面を開く"),
    })
end

function ContainerWindow.AgentRestockMouseOverEnd()
    ContainerWindow.ViewButtonMouseOverEnd()
end

function ContainerWindow.CloseButtonMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local btn = dialog .. "CloseButton"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
end

function ContainerWindow.CloseButtonMouseOverEnd()
    ContainerWindow.ViewButtonMouseOverEnd()
end

----------------------------------------------------------------
-- 8. Item Click, Drag & Drop, and ActionGate Fast Loot
----------------------------------------------------------------
function ContainerWindow.GetSlotNumFromGridIndex(containerId, gridIndex)
    if ContainerWindow.ViewModes[containerId] == "Grid" then
        local cData = WindowData.ContainerWindow[containerId]
        if cData and cData.ContainedItems then
            for index, item in ipairs(cData.ContainedItems) do
                if item.gridIndex == gridIndex then
                    return index
                end
            end
        end
        return nil
    end
    return gridIndex
end

function ContainerWindow.OnItemClicked(flags)
    local containerId = WindowGetId(WindowUtils.GetActiveDialog())
    if ContainerWindow.ArtLocks[containerId] then
        return
    end
    local rawGridIndex = WindowGetId(SystemData.ActiveWindow.name)
    local slotNum = ContainerWindow.GetSlotNumFromGridIndex(containerId, rawGridIndex)

    if slotNum and WindowData.ContainerWindow[containerId] and WindowData.ContainerWindow[containerId].ContainedItems[slotNum] then
        local itemEntry = WindowData.ContainerWindow[containerId].ContainedItems[slotNum]
        local objectId  = itemEntry.objectId
        if WindowData.Cursor and WindowData.Cursor.target == true then
            HandleSingleLeftClkTarget(objectId)
        elseif SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE then
            local objInfo = (objectId and objectId ~= 0 and WindowData.ObjectInfo) and WindowData.ObjectInfo[objectId] or nil
            local initQty = (objInfo and tonumber(objInfo.quantity)) or 1
            local gridIdx = tonumber(itemEntry.gridIndex) or tonumber(rawGridIndex) or slotNum
            ContainerWindow.ItemLocationMap = ContainerWindow.ItemLocationMap or {}
            if objectId and objectId ~= 0 then
                ContainerWindow.ItemLocationMap[objectId] = {
                    containerId = containerId,
                    gridIndex   = gridIdx,
                    slotNum     = slotNum,
                }
            end
            ContainerWindow.LastDraggedSource = {
                containerId = containerId,
                gridIndex   = gridIdx,
                slotNum     = slotNum,
                objectId    = objectId,
                objectType  = objInfo and tonumber(objInfo.objectType) or nil,
                hueId       = objInfo and tonumber(objInfo.hueId) or 0,
                origQty     = initQty,
                dragAmount  = initQty,
                isSplit     = false,
            }
            if SystemData then
                SystemData.ActiveContainer = SystemData.ActiveContainer or {}
                local openInfo = ContainerWindow.OpenContainers[containerId]
                local cData    = WindowData.ContainerWindow and WindowData.ContainerWindow[containerId]
                local cols     = (openInfo and openInfo.slotsWide) or 5
                local maxS     = (cData and cData.numGridSockets) or 125
                local rows     = math.max(25, math.ceil(maxS / math.max(1, cols)), (openInfo and openInfo.slotsHigh) or 25)
                SystemData.ActiveContainer.SlotsWide = cols
                SystemData.ActiveContainer.SlotsHigh = rows
            end
            -- Ctrl+Drag picks up 1 item from stack
            if flags and ButtonFlags and flags == ButtonFlags.CONTROL and GenericQuantity then
                GenericQuantity.AutoPickOne = true
                DragSlotSetObjectMouseClickData(objectId, SystemData.DragSource.SOURCETYPE_CONTAINER)
            else
                DragSlotSetObjectMouseClickData(objectId, SystemData.DragSource.SOURCETYPE_CONTAINER)
            end
        end
    end
end

function ContainerWindow.OnItemDblClicked()
    local containerId = WindowGetId(WindowUtils.GetActiveDialog())
    local slotNum = WindowGetId(SystemData.ActiveWindow.name)
    slotNum = ContainerWindow.GetSlotNumFromGridIndex(containerId, slotNum)

    if slotNum and WindowData.ContainerWindow[containerId] and WindowData.ContainerWindow[containerId].ContainedItems[slotNum] then
        local objectId = WindowData.ContainerWindow[containerId].ContainedItems[slotNum].objectId
        if objectId and objectId ~= 0 then
            if Interface then
                Interface.LastItem = objectId
            end
            UserActionUseItem(objectId, false)
        end
    end
end

function ContainerWindow.OnItemRelease()
    if SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_ITEM then
        return
    end
    local containerId = WindowGetId(WindowUtils.GetActiveDialog())
    if ContainerWindow.ArtLocks[containerId] then
        return
    end
    local gridIndex = WindowGetId(SystemData.ActiveWindow.name)
    local slotNum = ContainerWindow.GetSlotNumFromGridIndex(containerId, gridIndex)
    local cData = WindowData.ContainerWindow[containerId]
    local slot = (cData and cData.ContainedItems and slotNum) and cData.ContainedItems[slotNum] or nil

    if SystemData then
        SystemData.ActiveContainer = SystemData.ActiveContainer or {}
        local openInfo = ContainerWindow.OpenContainers[containerId]
        local cols     = (openInfo and openInfo.slotsWide) or 5
        local maxS     = (cData and cData.numGridSockets) or 125
        local rows     = math.max(25, math.ceil(maxS / math.max(1, cols)), (openInfo and openInfo.slotsHigh) or 25)
        SystemData.ActiveContainer.SlotsWide = cols
        SystemData.ActiveContainer.SlotsHigh = rows
    end

    local draggedObjId = (SystemData and SystemData.DragItem and tonumber(SystemData.DragItem.itemId))
        or (ContainerWindow.LastDraggedSource and tonumber(ContainerWindow.LastDraggedSource.objectId))
        or 0

    if DragWindow then
        DragWindow.SplitDragSource  = nil
        DragWindow.PendingSplitInfo = nil
    end
    ContainerWindow.LastDraggedSource = nil

    if not slot then
        if gridIndex > ContainerWindow.MAX_BANK_SLOTS then
            gridIndex = 0
        end
        if draggedObjId > 0 and containerId and containerId ~= 0 and gridIndex >= 1 then
            ContainerWindow.PendingDropGridIndex = ContainerWindow.PendingDropGridIndex or {}
            ContainerWindow.PendingDropGridIndex[containerId] = ContainerWindow.PendingDropGridIndex[containerId] or {}
            ContainerWindow.PendingDropGridIndex[containerId][draggedObjId] = gridIndex
            ContainerWindow.SavedGridIndices = ContainerWindow.SavedGridIndices or {}
            ContainerWindow.SavedGridIndices[containerId] = ContainerWindow.SavedGridIndices[containerId] or {}
            ContainerWindow.SavedGridIndices[containerId][draggedObjId] = gridIndex
        end
        DragSlotDropObjectToContainer(containerId, gridIndex)
        return
    end

    local clickedObjId = slot.objectId
    if ContainerWindow.ViewModes[containerId] == "Grid" then
        DragSlotDropObjectToObjectAtIndex(clickedObjId, gridIndex)
    else
        DragSlotDropObjectToObjectAtIndex(clickedObjId, 0)
    end

    -- Schedule sub-container item count refresh in case an item was dropped into a closed sub-bag
    if clickedObjId and clickedObjId ~= 0 and containerId and containerId ~= 0 then
        ContainerWindow.PendingSubContProps = ContainerWindow.PendingSubContProps or {}
        ContainerWindow.PendingSubContProps[clickedObjId] = {
            containerId  = containerId,
            attempts     = 0,
            forceRefresh = true,
            nextCheckAt  = ((Interface and Interface.TimeSinceLogin) or 0) + 0.35,
        }
    end
end

function ContainerWindow.OnContainerRelease()
    if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
        local containerId = WindowGetId(WindowUtils.GetActiveDialog())
        if ContainerWindow.ArtLocks[containerId] then
            return
        end
        if DragWindow then
            DragWindow.SplitDragSource  = nil
            DragWindow.PendingSplitInfo = nil
        end
        ContainerWindow.LastDraggedSource = nil
        DragSlotDropObjectToContainer(containerId, 0)
    end
end

function ContainerWindow.ItemMouseOver()
    local this = SystemData.ActiveWindow.name
    local index = WindowGetId(this)
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    local cData = WindowData.ContainerWindow[containerId]
    local slotNum = ContainerWindow.GetSlotNumFromGridIndex(containerId, index)

    -- Clear any previous hovered slot if mouse moved directly between slots
    if ContainerWindow.HoveredSlot then
        local prevWin = ContainerWindow.HoveredSlot.windowName
        local prevIdx = ContainerWindow.HoveredSlot.gridIndex
        if prevWin ~= dialog or prevIdx ~= index then
            ContainerWindow.RefreshSlotVisualByIndex(prevWin, prevIdx, false)
        end
    end
    ContainerWindow.HoveredSlot = {
        windowName  = dialog,
        gridIndex   = index,
        containerId = containerId,
    }

    local objectId = (slotNum and cData and cData.ContainedItems and cData.ContainedItems[slotNum]) and cData.ContainedItems[slotNum].objectId or 0
    if objectId and objectId ~= 0 then
        -- Hovering over a NEW item acknowledges it and clears its NEW badge
        if ContainerWindow.NewItems and ContainerWindow.NewItems[objectId] then
            ContainerWindow.NewItems[objectId] = nil
        end
        ItemProperties.SetActiveItem({
            windowName = dialog,
            itemId     = objectId,
            itemType   = WindowData.ItemProperties.TYPE_ITEM,
            detail     = ItemProperties.DETAIL_LONG,
        })
    end

    -- Apply [3] Hover Spotlight Feedback
    ContainerWindow.RefreshSlotVisualByIndex(dialog, index, true)
end

function ContainerWindow.ItemMouseOverEnd()
    local this = SystemData.ActiveWindow.name
    local index = WindowGetId(this)
    local dialog = WindowUtils.GetActiveDialog()

    if ContainerWindow.HoveredSlot and ContainerWindow.HoveredSlot.windowName == dialog and ContainerWindow.HoveredSlot.gridIndex == index then
        ContainerWindow.HoveredSlot = nil
    end

    if dialog and index then
        ContainerWindow.RefreshSlotVisualByIndex(dialog, index, false)
    end

    if ItemProperties and ItemProperties.ClearMouseOverItem then
        ItemProperties.ClearMouseOverItem()
    end
end

function ContainerWindow.OnItemGet()
    local index = WindowGetId(SystemData.ActiveWindow.name)
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    local slotNum = ContainerWindow.GetSlotNumFromGridIndex(containerId, index)
    local cData = WindowData.ContainerWindow[containerId]

    if not (slotNum and cData and cData.ContainedItems and cData.ContainedItems[slotNum]) then
        return
    end
    local objectId = cData.ContainedItems[slotNum].objectId
    if not objectId or objectId == 0 then
        return
    end

    -- Fast Right-Click Loot on Corpses via ActionGate!
    local isCorpse = (cData.isCorpse == true) or (ContainerWindow.OpenContainers[containerId] and ContainerWindow.OpenContainers[containerId].isCorpse == true)
    if isCorpse and containerId ~= ContainerWindow.PlayerBackpack then
        local destBag = ContainerWindow.PlayerBackpack
        local itemInfo = WindowData.ObjectInfo[objectId]
        local qty = (itemInfo and itemInfo.quantity and itemInfo.quantity > 0) and itemInfo.quantity or 1

        if Artemis.ActionGate and Artemis.ActionGate.Enqueue then
            Artemis.ActionGate.Enqueue("itemMove", "LootItem_" .. tostring(objectId), function()
                if destBag and destBag ~= 0 then
                    MoveItemToContainer(objectId, qty, destBag)
                else
                    DragSlotAutoPickupObject(objectId)
                end
            end)
        else
            DragSlotAutoPickupObject(objectId)
        end
    else
        RequestContextMenu(objectId)
    end
end

function ContainerWindow.OnItemRButtonUp()
    local index = WindowGetId(SystemData.ActiveWindow.name)
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    if not containerId or containerId == 0 then return end

    local slotNum = ContainerWindow.GetSlotNumFromGridIndex(containerId, index)
    local cData = WindowData.ContainerWindow[containerId]
    local objectId = (slotNum and cData and cData.ContainedItems and cData.ContainedItems[slotNum]) and cData.ContainedItems[slotNum].objectId or 0

    -- Right-clicking an empty grid slot opens the Container Scale & View Mode Menu (just like Hotbar!)
    if not objectId or objectId == 0 then
        ContainerWindow.OpenViewContextMenu(containerId)
    end
end

function ContainerWindow.LootAllBtn()
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    if not containerId or containerId == 0 then return end
    if ContainerWindow.ArtLocks[containerId] then return end

    local cData = WindowData.ContainerWindow[containerId]
    if not cData or not cData.ContainedItems or (cData.numItems or 0) <= 0 then
        return
    end

    local destBag = ContainerWindow.PlayerBackpack
    for i = 1, cData.numItems do
        local entry = cData.ContainedItems[i]
        local objId = entry and entry.objectId or 0
        if objId ~= 0 and Artemis.ActionGate and Artemis.ActionGate.Enqueue then
            local itemInfo = WindowData.ObjectInfo[objId]
            local qty = (itemInfo and itemInfo.quantity and itemInfo.quantity > 0) and itemInfo.quantity or 1
            Artemis.ActionGate.Enqueue("itemMove", "LootAll_" .. tostring(objId), function()
                if destBag and destBag ~= 0 then
                    MoveItemToContainer(objId, qty, destBag)
                else
                    DragSlotAutoPickupObject(objId)
                end
            end)
        end
    end
end

function ContainerWindow.RefreshAllAgentHeaderButtons()
    if not ContainerWindow.OpenContainers then return end
    for cid, _ in pairs(ContainerWindow.OpenContainers) do
        if DoesWindowNameExist("ContainerWindow_" .. tostring(cid)) then
            ContainerWindow.UpdateHeaderControls(cid)
        end
    end
end

function ContainerWindow.AgentOrgBtn()
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    if not containerId or containerId == 0 then return end
    if ContainerWindow.ArtLocks[containerId] then return end

    if Artemis and Artemis.ActionGate and Artemis.ActionGate.IsBusy and Artemis.ActionGate.IsBusy() then
        Artemis.ActionGate.StopAll("container_btn_stop")
        ContainerWindow.RefreshAllAgentHeaderButtons()
        return
    end
    if Artemis and Artemis.Agents and Artemis.Agents.RunOrganizer then
        Artemis.Agents.RunOrganizer(containerId, nil, false)
    end
end

function ContainerWindow.AgentOrgRClick()
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    if not containerId or containerId == 0 or not ContextMenu or not Artemis or not Artemis.Agents then return end

    local Ag = Artemis.Agents
    ContextMenu.CleanUp()
    for p = 1, (Ag.MAX_PROFILES or 5) do
        local prof = Ag.Profiles and Ag.Profiles.org and Ag.Profiles.org[p]
        local cnt  = (prof and prof.rules and #prof.rules) or 0
        ContextMenu.CreateLuaContextMenuItemWithString(
            W(string.format("▶ 整理 #%d で実行: %s (%d件)", p, (prof and prof.name) or "", cnt)),
            0, "cw_ag_org_run_" .. tostring(p), { cid = containerId, p = p },
            (Ag.ActiveProfile and Ag.ActiveProfile.org == p)
        )
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ このコンテナを現在の整理プロファイルの収納先に指定"), 0, "cw_ag_set_dest", containerId, false)
    if not ContainerWindow.IsPlayerPrimaryBackpack(containerId) then
        ContextMenu.CreateLuaContextMenuItemWithString(W("▶ このコンテナから差分補充 [Restock] を実行"), 0, "cw_ag_run_res", containerId, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("★ このコンテナを現在の補充プロファイルの補充元に指定"), 0, "cw_ag_set_src", containerId, false)
    end
    if Artemis.ActionGate and Artemis.ActionGate.IsBusy and Artemis.ActionGate.IsBusy() then
        ContextMenu.CreateLuaContextMenuItemWithString(W("■ 実行中のアイテム移動を緊急停止"), 0, "cw_ag_stop", containerId, false)
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("◆ エージェント統合管理を開く"), 0, "cw_ag_open", containerId, false)

    ContextMenu.ActivateLuaContextMenu(function(code, param)
        if type(code) == "string" and string.find(code, "^cw_ag_org_run_") and param then
            Ag.ActiveProfile.org = param.p
            Ag.SaveActiveProfileIndex("org")
            Ag.RunOrganizer(param.cid, param.p, false)
        elseif code == "cw_ag_set_dest" then
            local prof = Ag.Profiles and Ag.Profiles.org and Ag.Profiles.org[Ag.ActiveProfile.org or 1]
            if prof then
                prof.bagId = containerId
                Ag.SaveProfile("org", Ag.ActiveProfile.org or 1)
                if DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then Ag.RefreshUI() end
            end
        elseif code == "cw_ag_run_res" then
            Ag.RunRestock(containerId, nil)
        elseif code == "cw_ag_set_src" then
            local prof = Ag.Profiles and Ag.Profiles.res and Ag.Profiles.res[Ag.ActiveProfile.res or 1]
            if prof then
                prof.bagId = containerId
                Ag.SaveProfile("res", Ag.ActiveProfile.res or 1)
                if DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then Ag.RefreshUI() end
            end
        elseif code == "cw_ag_stop" and Artemis.ActionGate then
            Artemis.ActionGate.StopAll("cw_menu_stop")
        elseif code == "cw_ag_open" then
            Ag.OpenTab("organizer")
        end
    end)
end

function ContainerWindow.AgentRestockBtn()
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    if not containerId or containerId == 0 then return end
    if ContainerWindow.ArtLocks[containerId] then return end
    if Artemis and Artemis.Agents and Artemis.Agents.RunRestock then
        Artemis.Agents.RunRestock(containerId, nil)
    end
end

function ContainerWindow.AgentRestockRClick()
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    if not containerId or containerId == 0 or not ContextMenu or not Artemis or not Artemis.Agents then return end

    local Ag = Artemis.Agents
    ContextMenu.CleanUp()
    for p = 1, (Ag.MAX_PROFILES or 5) do
        local prof = Ag.Profiles and Ag.Profiles.res and Ag.Profiles.res[p]
        local cnt  = (prof and prof.rules and #prof.rules) or 0
        ContextMenu.CreateLuaContextMenuItemWithString(
            W(string.format("▶ 補充 #%d で実行: %s (%d件)", p, (prof and prof.name) or "", cnt)),
            0, "cw_ag_res_run_" .. tostring(p), { cid = containerId, p = p },
            (Ag.ActiveProfile and Ag.ActiveProfile.res == p)
        )
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ このコンテナを現在の補充プロファイルの補充元に指定"), 0, "cw_ag_res_src", containerId, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ 今のメインバックパックの中身を補充目標として丸ごと記憶"), 0, "cw_ag_res_snap", containerId, false)
    ContextMenu.CreateLuaContextMenuItemWithString(W("◆ エージェント統合管理 (補充タブ) を開く"), 0, "cw_ag_res_open", containerId, false)

    ContextMenu.ActivateLuaContextMenu(function(code, param)
        if type(code) == "string" and string.find(code, "^cw_ag_res_run_") and param then
            Ag.ActiveProfile.res = param.p
            Ag.SaveActiveProfileIndex("res")
            Ag.RunRestock(param.cid, param.p)
        elseif code == "cw_ag_res_src" then
            local prof = Ag.Profiles and Ag.Profiles.res and Ag.Profiles.res[Ag.ActiveProfile.res or 1]
            if prof then
                prof.bagId = containerId
                Ag.SaveProfile("res", Ag.ActiveProfile.res or 1)
                if DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then Ag.RefreshUI() end
            end
        elseif code == "cw_ag_res_snap" then
            Ag.SnapshotBackpackForRestock(nil)
        elseif code == "cw_ag_res_open" then
            Ag.OpenTab("restock")
        end
    end)
end

function ContainerWindow.OnCloseButton()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if id and id ~= 0 and ContainerWindow.IsPlayerPrimaryBackpack(id) then
        if ContainerWindow.PendingReopen then
            ContainerWindow.PendingReopen[id] = nil
        end
        ContainerWindow.SetBackpackOpenState(false)
    end
    DestroyWindow(dialog)
end

function ContainerWindow.OnRightClickWindow()
    -- Right-clicking the container header or background frame opens the Container Scale & View Mode Menu
    local dialog = WindowUtils.GetActiveDialog()
    local id = dialog and WindowGetId(dialog) or 0
    if id and id ~= 0 then
        ContainerWindow.OpenViewContextMenu(id)
    end
end

function ContainerWindow.OnSetMoving(isMoving)
    local dialog = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog() or nil
    if not dialog or dialog == "" then return end
    local id = WindowGetId(dialog)
    if isMoving then
        if (Artemis and Artemis.UILock) or (id and ContainerWindow.PosLocks[id]) then
            if Artemis._RawWindowSetMoving then
                Artemis._RawWindowSetMoving(dialog, false)
            else
                WindowSetMoving(dialog, false)
            end
            if Artemis and Artemis.UILock and Artemis.ControlBar and Artemis.ControlBar.RestoreAllWindowPositions then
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
        if id and id ~= 0 then
            local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
            if openInfo and not openInfo.isCorpse then
                openInfo.cascading = false
            end
            ContainerWindow.SaveContainerPosition(id)
        end
        local openInfo = id and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
        if (not openInfo or not openInfo.isCorpse) and WindowUtils and WindowUtils.SaveWindowPosition then
            if type(WindowUtils.openWindows) == "table" then
                WindowUtils.openWindows[dialog] = true
            end
            pcall(WindowUtils.SaveWindowPosition, dialog, false, dialog)
        end
    end
end

function ContainerWindow.ResizeButtonMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if not id or id == 0 then return end
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W("ウィンドウサイズ変更 (Resize)"),
        body       = W("ドラッグしてグリッドの列数・行数、またはリストの横幅・高さを自由に変更できます。\nサイズはこのコンテナごとに自動保存されます。"),
    })
end

function ContainerWindow.ResizeButtonMouseOverEnd()
    if ItemProperties and ItemProperties.ClearMouseOverItem then
        ItemProperties.ClearMouseOverItem()
    end
end

function ContainerWindow.OnResizeBegin()
    local windowName = WindowUtils.GetActiveDialog()
    local id = WindowGetId(windowName)
    if not id or id == 0 then return end

    local hybridMode = ContainerWindow.HybridModes[id] or "SA_Grid"
    if hybridMode == "2D_Freeform" or ContainerWindow.SizeLocks[id] or (Artemis and Artemis.UILock) then
        return
    end

    local minWidth  = 196 -- 4 columns (4 * 44 + 28 = 204; 3 columns min clamp)
    local minHeight = 165 -- 2 rows (2 * 44 + 77)
    if hybridMode == "SA_Grid" and ContainerWindow.IsSplitActive(id) then
        local topRows = ContainerWindow.GetSplitTopRows()
        minHeight = 77 + ((topRows + 2) * 44)
    elseif hybridMode == "List" then
        minWidth  = 280
        minHeight = 221
    end

    if WindowUtils and WindowUtils.BeginResize then
        WindowUtils.BeginResize(windowName, "topleft", minWidth, minHeight, false, ContainerWindow.OnResizeEnd)
    end
end

function ContainerWindow.OnResizeEnd(resizedWin)
    local windowName = resizedWin or (WindowUtils and WindowUtils.resizeWindow) or WindowUtils.GetActiveDialog()
    if not windowName or not DoesWindowNameExist(windowName) then return end
    local id = WindowGetId(windowName)
    if not id or id == 0 then return end

    local rawW, rawH = WindowGetDimensions(windowName)
    local hybridMode = ContainerWindow.HybridModes[id] or "SA_Grid"

    if hybridMode == "SA_Grid" then
        local cols = math.max(4, math.min(12, math.floor((rawW - 28) / 44 + 0.5)))
        local visRows
        if ContainerWindow.IsSplitActive(id) then
            local topRows = ContainerWindow.GetSplitTopRows()
            visRows = math.max(topRows + 2, math.min(14, math.floor((rawH - 77) / 44 + 0.5)))
        else
            visRows = math.max(2, math.min(14, math.floor((rawH - 77) / 44 + 0.5)))
        end
        ContainerWindow.SaveGridDimensions(id, cols, visRows)
    elseif hybridMode == "List" then
        local listW = math.max(280, math.min(680, math.floor(rawW + 0.5)))
        local listH = math.max(221, math.min(820, math.floor(rawH + 0.5)))
        ContainerWindow.SaveListDimensions(id, listW, listH)
    end

    ContainerWindow.ApplyLayoutForMode(id)
    ContainerWindow.UpdateContents(id, false)
end

function ContainerWindow.Scrolling(pos)
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if not id or id == 0 then return end

    local state = ContainerWindow.SplitState[id]
    if state and state.inSetup then
        return
    end

    local this = "ContainerWindow_" .. id
    if WindowGetShowing(this .. "GridView") then
        ContainerWindow.UpdateGridItemSlots(id, pos)
    elseif WindowGetShowing(this .. "ListView") then
        ContainerWindow.UpdateListItemSlots(id, pos)
    end
end

----------------------------------------------------------------
-- 9. Periodic Dirty Container Refresh (Registered on FastTick)
----------------------------------------------------------------
function Artemis.ContainerManager.OnFastTick()
    local now = (Interface and Interface.TimeSinceLogin) or 0

    -- Auto-reopen player main backpack on login / UI reload if it was left open at last exit
    if Artemis.ContainerManager.CheckInitialBackpackReopen then
        local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
        local isDead = false
        if playerId ~= 0 and IsPlayerDead then
            local okDead, deadRes = pcall(IsPlayerDead)
            isDead = (okDead and deadRes == true)
        end
        if playerId ~= 0 and not isDead then
            local bpId = 0
            if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
                if not WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK] then
                    pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BACKPACK)
                end
                local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
                bpId = (bpSlot and tonumber(bpSlot.objectId)) or 0
            end
            if bpId == 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll[playerId] then
                bpId = tonumber(WindowData.Paperdoll[playerId].backpackId) or 0
            end
            if bpId ~= 0 then
                ContainerWindow.PlayerBackpack = bpId
                Artemis.ContainerManager.CheckInitialBackpackReopen = false
                if ContainerWindow.GetBackpackOpenState() then
                    if not DoesWindowNameExist("ContainerWindow_" .. bpId) then
                        ContainerWindow.PendingReopen = ContainerWindow.PendingReopen or {}
                        ContainerWindow.PendingReopen[bpId] = {
                            reopenAt    = now + 0.35,
                            attempts    = 0,
                            maxAttempts = 10,
                        }
                    end
                end
            end
        end
    end

    -- Process pending container re-opens for login auto-restore & seamless 2D_Freeform C++ engine texture initialization
    if ContainerWindow.PendingReopen then
        for id, req in pairs(ContainerWindow.PendingReopen) do
            if req then
                local maxAtt = req.maxAttempts or 4
                -- Only clear PendingReopen after at least 1 reopen attempt has been dispatched and the window is back!
                -- (Never clear on attempts == 0, because DestroyWindow is asynchronous in UOSA.exe!)
                if (req.attempts or 0) >= 1 and ContainerWindow.OpenContainers[id] and DoesWindowNameExist("ContainerWindow_" .. id) then
                    ContainerWindow.PendingReopen[id] = nil
                elseif now >= (req.reopenAt or 0) then
                    req.attempts = (req.attempts or 0) + 1
                    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
                        SystemData.Settings.Interface.LegacyContainers = true
                        if UserSettingsChanged then
                            pcall(UserSettingsChanged)
                        end
                    end
                    if UserActionUseItem then
                        pcall(UserActionUseItem, id, false)
                    end
                    if req.attempts >= maxAtt then
                        ContainerWindow.PendingReopen[id] = nil
                    else
                        -- Retry at +0.65s in case server object-use action cooldown blocked the first packet
                        req.reopenAt = now + 0.65
                    end
                end
            end
        end
    end

    for id, info in pairs(ContainerWindow.OpenContainers) do
        if info and not info.inUpdate then
            -- Schedule follow-up refreshes at +0.20s and +0.60s after opening so asynchronous server packets always populate
            if not info.followUp1 and (now - (info.openTime or 0)) >= 0.20 then
                info.followUp1 = true
                info.dirty = 1
            elseif not info.followUp2 and (now - (info.openTime or 0)) >= 0.60 then
                info.followUp2 = true
                info.dirty = 1
            end

            if info.dirty == 1 then
                ContainerWindow.UpdateContents(id, false)
            end
        end
    end

    if ContainerWindow.PendingSplitRefresh then
        local psr = ContainerWindow.PendingSplitRefresh
        if now >= (psr.nextCheckAt or 0) then
            local cid = psr.containerId
            local oid = psr.objectId
            if oid and oid ~= 0 then
                ContainerWindow.ForceRefreshObjectInfo(oid)
            end
            if cid and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[cid] then
                ContainerWindow.UpdateContents(cid, false)
                if oid and oid ~= 0 and DoesWindowNameExist("ContainerWindow_" .. cid) then
                    ContainerWindow.UpdateObject("ContainerWindow_" .. cid, oid)
                end
            end
            psr.checksLeft = (psr.checksLeft or 1) - 1
            if psr.checksLeft <= 0 then
                ContainerWindow.PendingSplitRefresh = nil
            else
                psr.nextCheckAt = now + 0.18
            end
        end
    end

    -- Refresh sub-container item counts once C++ populates asynchronous ItemProperties (or after dropping an item into a sub-bag)
    if ContainerWindow.PendingSubContProps then
        for oid, req in pairs(ContainerWindow.PendingSubContProps) do
            if not req or not req.containerId or not ContainerWindow.OpenContainers[req.containerId] or not DoesWindowNameExist("ContainerWindow_" .. req.containerId) then
                if WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid] and WindowData.ItemProperties.CurrentHover ~= oid and UnregisterWindowData then
                    pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
                end
                ContainerWindow.PendingSubContProps[oid] = nil
            elseif now >= (req.nextCheckAt or 0) then
                req.attempts = (req.attempts or 0) + 1
                if req.forceRefresh and req.attempts == 1 and WindowData and WindowData.ItemProperties then
                    if WindowData.ItemProperties[oid] and WindowData.ItemProperties.CurrentHover ~= oid and UnregisterWindowData then
                        pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
                    end
                    if RegisterWindowData then
                        pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
                    end
                end
                local pData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid]
                local hasOpenCont = (WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[oid] and WindowData.ContainerWindow[oid].numItems ~= nil)
                if (pData and pData.PropertiesTids and #pData.PropertiesTids > 0) or hasOpenCont then
                    ContainerWindow.PendingSubContProps[oid] = nil
                    ContainerWindow.UpdateObject("ContainerWindow_" .. req.containerId, oid)
                elseif req.attempts >= 12 then
                    if WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid] and WindowData.ItemProperties.CurrentHover ~= oid and UnregisterWindowData then
                        pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
                    end
                    ContainerWindow.PendingSubContProps[oid] = nil
                else
                    if WindowData and WindowData.ItemProperties and not WindowData.ItemProperties[oid] and RegisterWindowData then
                        pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
                    end
                    req.nextCheckAt = now + 0.15
                end
            end
        end
    end
end

function ContainerWindow.RegisterSettingsModule()
    if not (Artemis and Artemis.Settings and Artemis.Settings.RegisterModule) then
        return
    end
    Artemis.Settings.RegisterModule("Container", {
        title = "バックパック / コンテナ",
        order = 10,
    }, {
        {
            key       = "GridOccupancyContrast",
            label     = "① 空きマスと使用中マスの明暗差",
            shortDesc = "アイテムがあるマスを明るく浮き彫り表示",
            desc      = "空きマスのトーンを落とし、アイテムが入っているマスをタイル状に浮き上がらせて視認性を高めます。",
            type      = "boolean",
            default   = true,
            onChange  = function() ContainerWindow.RefreshAllOpenGrids() end,
        },
        {
            key       = "GridCategoryColors",
            label     = "② アイテム種別ごとの枠線カラー",
            shortDesc = "金貨・小袋・装備などの種別で枠を色分け",
            desc      = "金貨・小袋・消耗品・色付きマジック装備などの種別に応じてスロット枠線を自動で色分けします。",
            type      = "boolean",
            default   = true,
            onChange  = function() ContainerWindow.RefreshAllOpenGrids() end,
        },
        {
            key       = "GridHoverSpotlight",
            label     = "③ マウスホバー時のスポットライト",
            shortDesc = "カーソル下のグリッドマスを明るく強調",
            desc      = "マウスカーソルが乗っているグリッドマスを明るくハイライト表示します。",
            type      = "boolean",
            default   = true,
            onChange  = function() ContainerWindow.RefreshAllOpenGrids() end,
        },
        {
            key       = "GridNewItemHighlight",
            label     = "④ 新規入手アイテムの「NEW」強調",
            shortDesc = "新しく入ったアイテムを緑枠でハイライト",
            desc      = "コンテナを開いている間に新しく入ったアイテムをミントグリーン枠で強調します（マウスホバーで解除）。",
            type      = "boolean",
            default   = true,
            onChange  = function() ContainerWindow.RefreshAllOpenGrids() end,
        },
        {
            key       = "BackpackSplitEnabled",
            label     = "⑤ メインバッグの2段組み分割表示",
            shortDesc = "上段を固定し、下段のみをスクロール表示",
            desc      = "自分のメインバックパックを上段（常時固定エリア）と下段（スクロールエリア）の2段組みに分割します。",
            type      = "boolean",
            default   = true,
            onChange  = function(val)
                Artemis.DataStore.SaveBoolean("BackpackSplitGrid_Enabled", val == true)
                ContainerWindow.RefreshRootBackpackLayout()
            end,
        },
        {
            key       = "BackpackSplitTopRows",
            label     = "⑥ 2段組み表示の上段固定行数",
            shortDesc = "スクロールせず常時固定する上段の行数",
            desc      = "メインバックパックの2段組み表示時に、上段に常時固定表示する行数（2行 / 3行 / 4行）を切り替えます。",
            type      = "number",
            default   = 3,
            choices   = { 2, 3, 4 },
            onChange  = function(val)
                local rVal = math.max(2, math.min(4, math.floor(tonumber(val) or 3)))
                Artemis.DataStore.SaveNumber("BackpackSplitGrid_TopRows", rVal)
                ContainerWindow.RefreshRootBackpackLayout()
            end,
        },
    })
end

function Artemis.ContainerManager.Initialize()
    ContainerWindow.RegisterSettingsModule()

    -- Ensure LegacyContainers=true in C++ so all containers opened in Artemis get freeformcontainer_texture<id> immediately
    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
        if not SystemData.Settings.Interface.LegacyContainers then
            SystemData.Settings.Interface.LegacyContainers = true
            if UserSettingsChanged then
                pcall(UserSettingsChanged)
            end
        end
    end

    if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BACKPACK)
        local bp = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        if bp and bp.objectId and bp.objectId ~= 0 then
            ContainerWindow.PlayerBackpack = bp.objectId
        end
    end

    if Interface then
        Interface.BackpackOpen = ContainerWindow.GetBackpackOpenState()
    end
    Artemis.ContainerManager.CheckInitialBackpackReopen = true

    if Artemis.Scheduler then
        Artemis.Scheduler.Register("ContainerManagerDirtySync", "fast", Artemis.ContainerManager.OnFastTick)
    end
end

function Artemis.ContainerManager.Shutdown()
    if Artemis.Scheduler then
        Artemis.Scheduler.Unregister("ContainerManagerDirtySync")
    end
end
